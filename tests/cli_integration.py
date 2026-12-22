"""Test the native CLI's report and exit status together."""

import json
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
SCHEMA = ROOT / "examples" / "orders" / "schema.sql"
MIGRATION = ROOT / "examples" / "orders" / "add-unique.sql"


class CliIntegration(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        result = subprocess.check_output(
            ["moon", "build", "--target", "native", "--output-json", "cmd/moon-ddl"],
            cwd=ROOT, encoding="utf-8",
        )
        artifacts = (json.loads(line) for line in result.splitlines() if line.strip())
        cls.executable = next(
            item["path"] for item in artifacts if item.get("$message_type") == "artifact"
        )

    def run_cli(self, *args):
        return subprocess.run(
            [self.executable, *args], cwd=ROOT, text=True, encoding="utf-8",
            stdout=subprocess.PIPE, stderr=subprocess.PIPE, check=False,
        )

    def check_sql(self, sql, *options):
        with tempfile.TemporaryDirectory() as directory:
            migration = Path(directory) / "migration.sql"
            migration.write_text(sql, encoding="utf-8")
            return self.run_cli("check", "--schema", SCHEMA, "--migration", migration, *options)

    def test_gate_keeps_the_full_report(self):
        plain = self.run_cli("check", "--schema", SCHEMA, "--migration", MIGRATION)
        gated = self.run_cli(
            "check", "--fail-on-findings", "--migration", MIGRATION, "--schema", SCHEMA
        )
        self.assertEqual(plain.returncode, 0)
        self.assertEqual(gated.returncode, 1)
        self.assertEqual(gated.stdout, plain.stdout)
        self.assertIn("待核查 1 项，未分析 0 项", gated.stdout)
        self.assertEqual(gated.stderr, "")

    def test_unanalyzed_statement_fails_the_gate(self):
        result = self.check_sql("ALTER TABLE orders ADD INDEX (payment_no);", "--fail-on-findings")
        self.assertEqual(result.returncode, 1)
        self.assertIn("待核查 0 项，未分析 1 项", result.stdout)

    def test_empty_report_passes_the_gate(self):
        result = self.check_sql("ALTER TABLE orders MODIFY id BIGINT NOT NULL;", "--fail-on-findings")
        self.assertEqual(result.returncode, 0)
        self.assertIn("待核查 0 项，未分析 0 项", result.stdout)

    def test_input_and_argument_errors_keep_exit_code_two(self):
        invalid = self.check_sql("ALTER TABLE orders ADD UNIQUE (", "--fail-on-findings")
        missing = self.run_cli("check", "--schema", SCHEMA, "--migration", "missing.sql", "--fail-on-findings")
        args = self.run_cli("check", "--fail-on-findings", "--migration", MIGRATION, "--schema")
        for result in (invalid, missing, args):
            self.assertEqual(result.returncode, 2)
            self.assertEqual(result.stdout, "")
            self.assertTrue(result.stderr)


    def test_json_report_exposes_findings_and_preserves_gate(self):
        result = self.check_sql(
            "-- first check\nALTER TABLE orders ADD UNIQUE (payment_no);\n"
            "ALTER TABLE orders ADD INDEX (payment_no);",
            "--format", "json", "--fail-on-findings",
        )
        self.assertEqual(result.returncode, 1)
        self.assertEqual(result.stderr, "")
        report = json.loads(result.stdout)
        self.assertEqual(report["schema_version"], 1)
        self.assertEqual(report["summary"], {"needs_review": 1, "unanalyzed": 1})
        review, unanalyzed = report["findings"]
        self.assertEqual(review["status"], "needs_review")
        self.assertEqual(Path(review["path"]).name, "migration.sql")
        self.assertEqual(review["line"], 2)
        self.assertIn("orders.payment_no", review["message"])
        self.assertIn("WHERE `payment_no` IS NOT NULL\n", review["query"])
        self.assertEqual(unanalyzed["status"], "unanalyzed")
        self.assertEqual(unanalyzed["line"], 3)
        self.assertIsNone(unanalyzed["query"])

    def test_json_empty_report_and_scan_error(self):
        result = self.check_sql(
            "ALTER TABLE orders MODIFY id BIGINT NOT NULL;",
            "--format", "json", "--fail-on-findings",
        )
        self.assertEqual(result.returncode, 0)
        report = json.loads(result.stdout)
        self.assertEqual(report["summary"], {"needs_review": 0, "unanalyzed": 0})
        self.assertEqual(report["findings"], [])
        invalid = self.check_sql("ALTER TABLE orders ADD UNIQUE (", "--format", "json")
        self.assertEqual(invalid.returncode, 2)
        self.assertEqual(invalid.stdout, "")
        self.assertTrue(invalid.stderr)

    def test_default_and_explicit_markdown_match(self):
        args = ("check", "--schema", SCHEMA, "--migration", MIGRATION)
        default = self.run_cli(*args)
        explicit = self.run_cli(*args, "--format", "markdown")
        self.assertEqual(explicit.returncode, 0)
        self.assertEqual(default.stdout, explicit.stdout)
        for options in (("--format", "yaml"), ("--format",), ("--format", "json", "--format", "markdown")):
            result = self.run_cli(*args, *options)
            self.assertEqual(result.returncode, 2)
            self.assertEqual(result.stdout, "")


    def test_rule_codes_match_in_json_and_markdown(self):
        cases = (
            ("ALTER TABLE orders ADD UNIQUE (payment_no);", "DDL001"),
            ("CREATE UNIQUE INDEX idx ON orders (merchant_id, payment_no);", "DDL001"),
            ("ALTER TABLE orders MODIFY payment_no VARCHAR(64) NOT NULL;", "DDL002"),
            ("ALTER TABLE orders DROP COLUMN legacy_note;", "DDL003"),
            ("DROP TABLE orders;", "DDL004"),
            ("TRUNCATE TABLE orders;", "DDL005"),
            ("ALTER TABLE orders MODIFY legacy_note VARCHAR(8);", "DDL007"),
            ("ALTER TABLE orders RENAME COLUMN legacy_note TO order_note;", "DDL006"),
            ("ALTER TABLE orders ADD INDEX (payment_no);", "DDL000"),
            ("DROP TABLE IF EXISTS missing;", "DDL000"),
        )
        for sql, code in cases:
            with self.subTest(sql=sql):
                markdown = self.check_sql(sql)
                structured = self.check_sql(sql, "--format", "json")
                self.assertEqual(markdown.returncode, 0)
                self.assertEqual(structured.returncode, 0)
                finding, = json.loads(structured.stdout)["findings"]
                self.assertEqual(finding["code"], code)
                self.assertIn(f":1 · {code}\n", markdown.stdout)


    def test_two_checks_share_the_modify_line(self):
        result = self.check_sql(
            "ALTER TABLE orders\n MODIFY legacy_note VARCHAR(8) NOT NULL,\n ADD UNIQUE (payment_no);",
            "--format", "json", "--fail-on-findings",
        )
        self.assertEqual(result.returncode, 1)
        report = json.loads(result.stdout)
        self.assertEqual(report["summary"], {"needs_review": 3, "unanalyzed": 0})
        self.assertEqual([(f["line"], f["code"]) for f in report["findings"]],
                         [(2, "DDL007"), (2, "DDL002"), (3, "DDL001")])

    def test_combined_alter_gate_keeps_clause_locations(self):
        result = self.check_sql(
            "ALTER TABLE orders\n ADD UNIQUE (payment_no),\n DROP COLUMN legacy_note;",
            "--format", "json", "--fail-on-findings",
        )
        self.assertEqual(result.returncode, 1)
        report = json.loads(result.stdout)
        self.assertEqual(report["summary"], {"needs_review": 2, "unanalyzed": 0})
        findings = report["findings"]
        self.assertEqual([(f["line"], f["code"]) for f in findings], [(2, "DDL001"), (3, "DDL003")])
        self.assertIn("HAVING COUNT(*) > 1", findings[0]["query"])
        self.assertIsNone(findings[1]["query"])


if __name__ == "__main__":
    unittest.main(verbosity=2)
