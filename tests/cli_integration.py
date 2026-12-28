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

    def test_drop_index_json_and_gate(self):
        examples = ROOT / "examples" / "drop-index"
        for case, detail, level in [("ordinary", "普通索引", "low"), ("unique", "唯一索引", "high"),
                                    ("foreign-key", "fk_merchant", "medium")]:
            result = self.run_cli(
                "check", "--schema", examples / "schema.sql",
                "--migration", examples / (case + ".sql"), "--format", "json", "--fail-on-findings",
            )
            self.assertEqual(result.returncode, 1)
            finding, = json.loads(result.stdout)["findings"]
            self.assertEqual(finding["code"], "DDL011")
            self.assertEqual(finding["risk_level"], level)
            self.assertEqual(finding["status"], "needs_review")
            self.assertIn(detail, finding["message"])
            self.assertIsNone(finding["query"])

    def test_foreign_key_json_and_gate(self):
        examples = ROOT / "examples" / "foreign-key"
        result = self.run_cli(
            "check", "--schema", examples / "schema.sql",
            "--migration", examples / "add-foreign-key.sql", "--format", "json", "--fail-on-findings",
        )
        self.assertEqual(result.returncode, 1)
        finding, = json.loads(result.stdout)["findings"]
        self.assertEqual(finding["code"], "DDL010")
        self.assertEqual(finding["risk_level"], "medium")
        self.assertEqual(finding["line"], 1)
        self.assertIn("NOT EXISTS", finding["query"])
        self.assertIn("p.`id` = c.`customer_id`", finding["query"])

    def test_mixed_risk_counts_and_order(self):
        examples = ROOT / "examples" / "drop-index"
        with tempfile.TemporaryDirectory() as directory:
            migration = Path(directory) / "migration.sql"
            migration.write_text(
                "ALTER TABLE di_orders DROP INDEX idx_status, DROP INDEX uq_payment, "
                "RENAME COLUMN merchant_id TO seller_id;\nDROP TABLE missing;", encoding="utf-8",
            )
            args = ("check", "--schema", examples / "schema.sql", "--migration", migration)
            md = self.run_cli(*args)
            gated = self.run_cli(*args, "--format", "json", "--fail-on-findings")
        self.assertEqual((md.returncode, gated.returncode), (0, 1))
        self.assertIn("高风险 1 项，中风险 1 项，低风险 1 项，风险未知 1 项", md.stdout)
        self.assertIn("**低风险**", md.stdout)
        report = json.loads(gated.stdout)
        self.assertEqual(report["summary"], {"needs_review": 3, "unanalyzed": 1})
        self.assertEqual(report["risk_counts"], {"high": 1, "medium": 1, "low": 1, "unknown": 1})
        self.assertEqual([f["risk_level"] for f in report["findings"]],
                         ["low", "high", "medium", "unknown"])

    def test_html_matches_json_across_examples(self):
        from html import escape

        for migration in sorted((ROOT / "examples").glob("*/*.sql")):
            if migration.name in ("schema.sql", "duplicates.sql"):
                continue
            with self.subTest(migration=migration):
                args = ("check", "--schema", migration.with_name("schema.sql"), "--migration", migration)
                result = self.run_cli(*args, "--format", "html", "--fail-on-findings")
                self.assertEqual(result.returncode, 1)
                self.assertTrue(result.stdout.startswith("<!doctype html>"))
                self.assertTrue(result.stdout.rstrip().endswith("</html>"))
                report = json.loads(self.run_cli(*args, "--format", "json").stdout)
                self.assertEqual(result.stdout.count("<article "), len(report["findings"]))
                for level, count in report["risk_counts"].items():
                    self.assertEqual(result.stdout.count(f'data-risk="{level}"'), count)
                for finding in report["findings"]:
                    self.assertIn(finding["code"], result.stdout)
                    self.assertIn(escape(finding["message"], quote=False), result.stdout)
                    if finding["query"]:
                        self.assertIn(escape(finding["query"], quote=False), result.stdout)

    def test_html_exit_status(self):
        clean = self.check_sql("", "--format", "html", "--fail-on-findings")
        self.assertEqual(clean.returncode, 0)
        self.assertIn("当前输入未发现", clean.stdout)
        sql = "ALTER TABLE orders ADD INDEX (payment_no);"
        self.assertEqual(self.check_sql(sql, "--format", "html").returncode, 0)
        unknown = self.check_sql(sql, "--format", "html", "--fail-on-findings")
        self.assertEqual(unknown.returncode, 1)
        self.assertIn('data-risk="unknown"', unknown.stdout)
        invalid = self.check_sql("ALTER TABLE orders ADD UNIQUE (", "--format", "html")
        self.assertEqual(invalid.returncode, 2)
        self.assertEqual(invalid.stdout, "")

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
        self.assertEqual(report["risk_counts"], {"high": 0, "medium": 0, "low": 0, "unknown": 0})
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
            ("ALTER TABLE orders MODIFY merchant_id INT;", "DDL008"),
            ("ALTER TABLE orders MODIFY id INT;", "DDL008"),
            ("ALTER TABLE orders MODIFY amount DECIMAL(5,2);", "DDL009"),
            ("ALTER TABLE orders RENAME COLUMN legacy_note TO order_note;", "DDL006"),
            ("ALTER TABLE orders ADD INDEX (payment_no);", "DDL000"),
            ("DROP TABLE IF EXISTS missing;", "DDL000"),
        )
        levels = {
            "DDL000": ("unknown", "风险未知"), "DDL001": ("medium", "中风险"),
            "DDL002": ("medium", "中风险"), "DDL003": ("high", "高风险"),
            "DDL004": ("high", "高风险"), "DDL005": ("high", "高风险"),
            "DDL006": ("medium", "中风险"), "DDL007": ("high", "高风险"),
            "DDL008": ("high", "高风险"), "DDL009": ("high", "高风险"),
        }
        for sql, code in cases:
            with self.subTest(sql=sql):
                markdown = self.check_sql(sql)
                structured = self.check_sql(sql, "--format", "json")
                self.assertEqual(markdown.returncode, 0)
                self.assertEqual(structured.returncode, 0)
                finding, = json.loads(structured.stdout)["findings"]
                self.assertEqual(finding["code"], code)
                level, label = levels[code]
                self.assertEqual(finding["risk_level"], level)
                self.assertIn(f"**{label}**", markdown.stdout)
                self.assertIn(f":1 · {code}\n", markdown.stdout)


    def test_decimal_rounding_and_not_null_share_the_modify_line(self):
        result = self.check_sql(
            "ALTER TABLE orders\n MODIFY amount DECIMAL(5,2) NOT NULL,\n DROP legacy_note;",
            "--format", "json", "--fail-on-findings",
        )
        self.assertEqual(result.returncode, 1)
        findings = json.loads(result.stdout)["findings"]
        self.assertEqual([(f["line"], f["code"]) for f in findings],
                         [(2, "DDL009"), (2, "DDL002"), (3, "DDL003")])
        self.assertIn("out_of_range_count", findings[0]["query"])
        self.assertIn("rounded_count", findings[0]["query"])
        self.assertIn("IS NULL", findings[1]["query"])

    def test_integer_range_matrix(self):
        ranges = {}
        for name, bits in [("TINYINT", 8), ("SMALLINT", 16), ("MEDIUMINT", 24),
                           ("INT", 32), ("BIGINT", 64)]:
            ranges[name] = (-(1 << (bits - 1)), (1 << (bits - 1)) - 1)
            ranges[name + " UNSIGNED"] = (0, (1 << bits) - 1)
        with tempfile.TemporaryDirectory() as directory:
            schema = Path(directory) / "schema.sql"
            migration = Path(directory) / "migration.sql"
            tables, changes, expected = [], [], []
            for source, (low, high) in ranges.items():
                for target, (lower, upper) in ranges.items():
                    table = f"t{len(tables)}"
                    tables.append(f"CREATE TABLE {table} (n {source});")
                    changes.append(f"ALTER TABLE {table} MODIFY n {target};")
                    terms = []
                    if low < lower:
                        terms.append(f"`n` < {lower}")
                    if high > upper:
                        terms.append(f"`n` > {upper}")
                    if terms:
                        query = (f"SELECT COUNT(*) AS out_of_range_count\nFROM `{table}`\n"
                                 "WHERE " + " OR ".join(terms) + ";")
                        expected.append((len(changes), query))
            schema.write_text("\n".join(tables), encoding="utf-8")
            migration.write_text("\n".join(changes), encoding="utf-8")
            result = self.run_cli("check", "--schema", schema, "--migration", migration,
                                  "--format", "json", "--fail-on-findings")
            self.assertEqual(result.returncode, 1)
            findings = json.loads(result.stdout)["findings"]
            actual = [(f["line"], f["query"]) for f in findings if f["code"] == "DDL008"]
            self.assertEqual(actual, expected)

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
