"""Compare MoonDDL's report to real MySQL 8.4 behavior in a test database."""
import os
from pathlib import Path
import re
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
EXAMPLES = ROOT / "examples" / "orders"
DATABASE = "moonddl_test"


def read_sql(name):
    return (EXAMPLES / name).read_text(encoding="utf-8")


def mysql(sql, expected_error=None):
    command = [
        os.environ.get("MYSQL_BIN", "mysql"),
        "--protocol=TCP",
        "--host=" + os.environ.get("MYSQL_HOST", "127.0.0.1"),
        "--port=" + os.environ.get("MYSQL_PORT", "3306"),
        "--user=" + os.environ.get("MYSQL_USER", "moonddl"),
        "--default-character-set=utf8mb4",
        "--batch",
        "--skip-column-names",
        DATABASE,
    ]
    # Give mysql a complete, seekable UTF-8 batch. On Windows its stdin
    # pipe occasionally yielded no output for a COUNT query despite exit 0.
    with tempfile.TemporaryFile() as batch:
        batch.write(sql.encode("utf-8") + b"\n")
        batch.seek(0)
        result = subprocess.run(
            command, stdin=batch, text=True, encoding="utf-8", capture_output=True, check=False
        )
    if expected_error is None:
        if result.returncode:
            raise AssertionError(result.stderr)
    elif not result.returncode or f"ERROR {expected_error} " not in result.stderr:
        raise AssertionError(f"Expected MySQL error {expected_error}, got {result.stderr!r}")
    return result.stdout.strip()


def report(migration, examples=Path("examples/orders")):
    command = [os.environ["MOONDDL_BIN"]] if "MOONDDL_BIN" in os.environ else [
        "moon", "run", "--target", "native", "cmd/moon-ddl", "--"
    ]
    return subprocess.check_output(
        command + [
            "check", "--schema", (examples / "schema.sql").as_posix(),
            "--migration", (examples / migration).as_posix(),
        ],
        cwd=ROOT, encoding="utf-8",
    )


def report_queries(output):
    return re.findall(r"^```sql\n(.*?)\n^```$", output, re.M | re.S)


def query_for(migration):
    queries = report_queries(report(migration))
    if len(queries) != 1:
        raise AssertionError(f"Expected one query for {migration}, got {len(queries)}")
    return queries[0]


class MySQLIntegration(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        version = mysql("SELECT VERSION();")
        if not version.startswith("8.4."):
            raise AssertionError(f"Expected MySQL 8.4, got {version}")

    def setUp(self):
        mysql("DROP TABLE IF EXISTS orders;\n" + read_sql("schema.sql"))
        self.addCleanup(mysql, "DROP TABLE IF EXISTS orders;")

    def test_drop_index_risks(self):
        examples = Path("examples/drop-index")
        def sql(file):
            return (ROOT / examples / file).read_text(encoding="utf-8")

        mysql(sql("schema.sql"))
        self.addCleanup(mysql, "DROP TABLE IF EXISTS di_orders; DROP TABLE IF EXISTS di_merchants;")
        mysql("INSERT INTO di_merchants VALUES (1); INSERT INTO di_orders VALUES (1,1,'PAY',1);")
        self.assertIn("普通索引", report("ordinary.sql", examples))
        mysql(sql("ordinary.sql"))
        self.assertEqual(mysql("SHOW INDEX FROM di_orders WHERE Key_name='idx_status';"), "")
        self.assertEqual(mysql("SELECT COUNT(*) FROM di_orders;"), "1")

        self.assertIn("唯一索引", report("unique.sql", examples))
        duplicate = "INSERT INTO di_orders VALUES (2,1,'PAY',2);"
        mysql(duplicate, expected_error=1062)
        mysql(sql("unique.sql"))
        mysql(duplicate)
        self.assertEqual(mysql("SELECT COUNT(*) FROM di_orders WHERE payment_no='PAY';"), "2")

        self.assertIn(r"fk\_merchant", report("foreign-key.sql", examples))
        mysql(sql("foreign-key.sql"), expected_error=1553)
        mysql("ALTER TABLE di_orders ADD INDEX replacement (merchant_id);")
        mysql(sql("foreign-key.sql"))
        mysql("INSERT INTO di_orders VALUES (3,99,'OTHER',1);", expected_error=1452)

    def test_foreign_key_orphans_and_partial_nulls(self):
        examples = Path("examples/foreign-key")
        output = report("add-foreign-key.sql", examples)
        self.assertIn("DDL010", output)
        query, = report_queries(output)
        self.addCleanup(mysql, "DROP TABLE IF EXISTS fk_orders; DROP TABLE IF EXISTS fk_customers;")
        mysql((ROOT / examples / "schema.sql").read_text(encoding="utf-8"))
        alter = (ROOT / examples / "add-foreign-key.sql").read_text(encoding="utf-8")
        mysql("INSERT INTO fk_customers VALUES (1,10), (2,20);"
              "INSERT INTO fk_orders VALUES (1,1,10), (2,1,20), (3,NULL,90), "
              "(4,2,NULL), (5,NULL,NULL), (6,1,20);")
        self.assertEqual(mysql(query), "2")
        mysql(alter, expected_error=1452)
        mysql("INSERT INTO fk_customers VALUES (1,20);")
        self.assertEqual(mysql(query), "0")
        mysql(alter)
        mysql("INSERT INTO fk_orders VALUES (7,2,10);", expected_error=1452)

    def test_decimal_carry_and_rounding_are_disjoint(self):
        migration = "narrow-decimal.sql"
        query = query_for(migration)
        self.assertEqual(mysql(query), "0\t0")
        mysql("INSERT INTO orders (id, amount) VALUES "
              "(1, 999.9949), (2, -999.9949), (3, 999.9950), (4, -999.9950), "
              "(5, 1000.0000), (6, 999.9900), (7, NULL), (8, 0), "
              "(9, 1.2350), (10, -1.2350);")
        self.assertEqual(mysql(query), "3\t4")
        alter = "SET SESSION sql_mode = 'STRICT_ALL_TABLES';\n" + read_sql(migration)
        mysql(alter, expected_error=1264)
        mysql("DELETE FROM orders WHERE id IN (3, 4, 5);")
        self.assertEqual(mysql(query), "0\t4")
        mysql(alter)
        self.assertEqual(mysql("SELECT amount FROM orders ORDER BY id;").splitlines(),
                         ["999.99", "-999.99", "999.99", "NULL", "0.00", "1.24", "-1.24"])

    def test_decimal_boundaries_at_maximum_precision(self):
        schema = "CREATE TABLE orders (amount DECIMAL(65,30));"
        alter = "ALTER TABLE orders MODIFY amount DECIMAL(64,29);"
        with tempfile.TemporaryDirectory() as tmp:
            examples = Path(tmp)
            (examples / "schema.sql").write_text(schema, encoding="utf-8")
            (examples / "decimal.sql").write_text(alter, encoding="utf-8")
            query, = report_queries(report("decimal.sql", examples))
        mysql("DROP TABLE orders;\n" + schema)
        prefix = "9" * 35 + "." + "9" * 29
        mysql(f"INSERT INTO orders VALUES ({prefix}0), ({prefix}4), (-{prefix}5);")
        self.assertEqual(mysql(query), "1\t1")
        mysql("SET SESSION sql_mode = 'STRICT_ALL_TABLES';\n" + alter, expected_error=1264)

    def test_primary_key_narrowing_inherits_not_null(self):
        migration = "narrow-primary-key.sql"
        query = query_for(migration)
        mysql("INSERT INTO orders (id) VALUES (-2147483649), (-2147483648), (2147483647), (2147483648);")
        alter = "SET SESSION sql_mode = 'STRICT_ALL_TABLES';\n" + read_sql(migration)
        self.assertEqual(mysql(query), "2")
        mysql(alter, expected_error=1264)
        mysql("DELETE FROM orders WHERE id IN (-2147483649, 2147483648);")
        self.assertEqual(mysql(query), "0")
        mysql(alter)
        self.assertEqual(mysql("SELECT DATA_TYPE, IS_NULLABLE, COLUMN_KEY FROM information_schema.COLUMNS "
                               "WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'orders' AND COLUMN_NAME = 'id';"),
                         "int\tNO\tPRI")
        self.assertEqual(mysql("SELECT MIN(id), MAX(id) FROM orders;"), "-2147483648\t2147483647")

    def test_integer_narrowing_matches_strict_mysql(self):
        migration = "narrow-integer.sql"
        query = query_for(migration)
        mysql("INSERT INTO orders (id, merchant_id) VALUES "
              "(1, -2147483649), (2, -2147483648), (3, 2147483647), "
              "(4, 2147483648), (5, NULL), (6, 0);")
        alter = "SET SESSION sql_mode = 'STRICT_ALL_TABLES';\n" + read_sql(migration)
        self.assertEqual(mysql(query), "2")
        mysql(alter, expected_error=1264)
        mysql("UPDATE orders SET merchant_id = 0 WHERE id = 1;")
        self.assertEqual(mysql(query), "1")
        mysql(alter, expected_error=1264)
        mysql("UPDATE orders SET merchant_id = 0 WHERE id = 4;")
        self.assertEqual(mysql(query), "0")
        mysql(alter)
        self.assertEqual(mysql("SELECT MIN(merchant_id), MAX(merchant_id), "
                               "SUM(merchant_id IS NULL) FROM orders;"),
                         "-2147483648\t2147483647\t1")

    def test_unsigned_bigint_to_signed_keeps_exact_boundary(self):
        schema = read_sql("schema.sql").replace("merchant_id BIGINT", "merchant_id BIGINT UNSIGNED")
        alter = "ALTER TABLE orders MODIFY merchant_id BIGINT;"
        with tempfile.TemporaryDirectory() as tmp:
            examples = Path(tmp)
            (examples / "schema.sql").write_text(schema, encoding="utf-8")
            (examples / "signed.sql").write_text(alter, encoding="utf-8")
            query, = report_queries(report("signed.sql", examples))
        mysql("DROP TABLE orders;\n" + schema)
        mysql("INSERT INTO orders (id, merchant_id) VALUES "
              "(1, 9223372036854775807), (2, 9223372036854775808), "
              "(3, 18446744073709551615), (4, NULL);")
        strict = "SET SESSION sql_mode = 'STRICT_ALL_TABLES';\n" + alter
        self.assertEqual(mysql(query), "2")
        mysql(strict, expected_error=1264)
        mysql("UPDATE orders SET merchant_id = 0 WHERE id IN (2, 3);")
        self.assertEqual(mysql(query), "0")
        mysql(strict)
        self.assertEqual(mysql("SELECT MAX(merchant_id) FROM orders;"), "9223372036854775807")

    def test_shrink_and_require_checks_both_failure_modes(self):
        migration = "shrink-required.sql"
        length, nulls = report_queries(report(migration))
        mysql("INSERT INTO orders (id, legacy_note) VALUES (1, '123456789'), (2, NULL), (3, '12345678');")
        self.assertEqual((mysql(length), mysql(nulls)), ("1", "1"))
        alter = "SET SESSION sql_mode = 'STRICT_ALL_TABLES';\n" + read_sql(migration)
        mysql("UPDATE orders SET legacy_note = 'fixed' WHERE id = 1;")
        self.assertEqual((mysql(length), mysql(nulls)), ("0", "1"))
        mysql(alter, expected_error=1265)
        mysql("UPDATE orders SET legacy_note = 'ok' WHERE id = 2;")
        mysql("UPDATE orders SET legacy_note = '123456789' WHERE id = 1;")
        self.assertEqual((mysql(length), mysql(nulls)), ("1", "0"))
        mysql(alter, expected_error=1406)
        mysql("UPDATE orders SET legacy_note = 'fixed' WHERE id = 1;")
        self.assertEqual((mysql(length), mysql(nulls)), ("0", "0"))
        mysql(alter)

    def test_varchar_shrink_checks_characters_before_migration(self):
        migration = "shrink-varchar.sql"
        query = query_for(migration)
        mysql(
            "INSERT INTO orders (id, legacy_note) VALUES "
            "(1, '一二三四五六七八'), (2, '一二三四五六七八九'), "
            "(3, NULL), (4, '123456789'), (5, 'short');"
        )
        self.assertEqual(mysql(query), "2")
        alter = "SET SESSION sql_mode = 'STRICT_ALL_TABLES';\n" + read_sql(migration)
        mysql(alter, expected_error=1406)
        mysql("UPDATE orders SET legacy_note = 'fixed' WHERE id IN (2, 4);")
        self.assertEqual(mysql(query), "0")
        mysql(alter)
        self.assertEqual(mysql("SELECT legacy_note FROM orders WHERE id = 1;"), "一二三四五六七八")

    def test_duplicate_detection_and_repaired_data(self):
        mysql(read_sql("duplicates.sql"))
        query = query_for("add-unique.sql")
        self.assertEqual(mysql(query), "PAY-1001\t2")
        mysql(read_sql("add-unique.sql"), expected_error=1062)
        mysql("UPDATE orders SET payment_no = 'PAY-1002' WHERE id = 2;")
        self.assertEqual(mysql(query), "")
        mysql(read_sql("add-unique.sql"))

    def test_unique_allows_multiple_nulls(self):
        mysql("INSERT INTO orders (id, payment_no) VALUES (1, NULL), (2, NULL), (3, 'PAY-1');")
        self.assertEqual(mysql(query_for("add-unique.sql")), "")
        mysql(read_sql("add-unique.sql"))


    def test_composite_unique_detects_only_duplicate_nonnull_pairs(self):
        mysql(
            "INSERT INTO orders (id, merchant_id, payment_no) VALUES "
            "(1, 10, 'PAY-1'), (2, 10, 'PAY-1'), (3, 20, 'PAY-1'), "
            "(4, NULL, 'PAY-1'), (5, NULL, 'PAY-1'), "
            "(6, 10, NULL), (7, 10, NULL), (8, NULL, NULL), (9, NULL, NULL);"
        )
        query = query_for("add-merchant-payment-unique.sql")
        self.assertEqual(mysql(query), "10\tPAY-1\t2")
        mysql(read_sql("add-merchant-payment-unique.sql"), expected_error=1062)
        mysql("UPDATE orders SET payment_no = 'PAY-2' WHERE id = 2;")
        self.assertEqual(mysql(query), "")
        mysql(read_sql("add-merchant-payment-unique.sql"))

    def test_create_unique_index_reuses_composite_check(self):
        mysql(
            "INSERT INTO orders (id, merchant_id, payment_no) VALUES "
            "(1, 10, 'PAY-1'), (2, 10, 'PAY-1'), (3, 20, 'PAY-1'), "
            "(4, 10, NULL), (5, 10, NULL);"
        )
        migration = "create-unique-index.sql"
        query = query_for(migration)
        self.assertEqual(query, query_for("add-merchant-payment-unique.sql"))
        self.assertEqual(mysql(query), "10\tPAY-1\t2")
        mysql(read_sql(migration), expected_error=1062)
        mysql("UPDATE orders SET payment_no = 'PAY-2' WHERE id = 2;")
        self.assertEqual(mysql(query), "")
        mysql(read_sql(migration))

    def test_nullability_query_matches_strict_mysql(self):
        mysql("INSERT INTO orders (id, payment_no) VALUES (1, NULL), (2, 'PAY-1');")
        self.assertEqual(mysql(query_for("require-payment.sql")), "1")
        mysql(
            "SET SESSION sql_mode = 'STRICT_ALL_TABLES';\n" + read_sql("require-payment.sql"),
            expected_error=1138,
        )
        mysql("UPDATE orders SET payment_no = 'PAY-2' WHERE id = 1;")
        self.assertEqual(mysql(query_for("require-payment.sql")), "0")
        mysql("SET SESSION sql_mode = 'STRICT_ALL_TABLES';\n" + read_sql("require-payment.sql"))


    def test_drop_column_reports_manual_review(self):
        output = report("drop-legacy-note.sql")
        self.assertIn("待核查 1 项，未分析 0 项", output)
        self.assertIn("examples/orders/drop-legacy-note.sql:1", output)
        self.assertIn("orders.legacy\\_note", output)
        self.assertIn("MyBatis XML", output)
        self.assertNotIn("```sql", output)
        mysql("INSERT INTO orders (id, payment_no, legacy_note) VALUES (1, 'PAY-1', 'old value');")
        mysql(read_sql("drop-legacy-note.sql"))
        columns = mysql(
            "SELECT COLUMN_NAME FROM information_schema.COLUMNS "
            "WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'orders' ORDER BY ORDINAL_POSITION;"
        )
        self.assertEqual(columns.splitlines(), ["id", "merchant_id", "amount", "payment_no"])
        self.assertEqual(mysql("SELECT payment_no FROM orders WHERE id = 1;"), "PAY-1")


    def test_drop_table_reports_data_removal(self):
        output = report("drop-orders.sql")
        self.assertIn("待核查 1 项，未分析 0 项", output)
        self.assertIn("examples/orders/drop-orders.sql:2", output)
        self.assertIn("表 orders 及其数据将被删除", output)
        self.assertNotIn("```sql", output)
        mysql("INSERT INTO orders (id, payment_no) VALUES (1, 'PAY-1');")
        mysql(read_sql("drop-orders.sql"))
        self.assertEqual(
            mysql("SELECT COUNT(*) FROM information_schema.TABLES "
                  "WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'orders';"),
            "0",
        )


    def test_truncate_reports_row_removal_and_preserves_table(self):
        output = report("truncate-orders.sql")
        self.assertIn("待核查 1 项，未分析 0 项", output)
        self.assertIn("examples/orders/truncate-orders.sql:2", output)
        self.assertIn("表 orders 的全部数据将被清空，表定义保留", output)
        self.assertNotIn("```sql", output)
        mysql("INSERT INTO orders (id, payment_no) VALUES (1, 'PAY-1');")
        self.assertEqual(mysql("SELECT COUNT(*) FROM orders;"), "1")
        definition = mysql("SHOW CREATE TABLE orders;")
        mysql(read_sql("truncate-orders.sql"))
        self.assertEqual(mysql("SELECT COUNT(*) FROM orders;"), "0")
        self.assertEqual(mysql("SHOW CREATE TABLE orders;"), definition)
        mysql("INSERT INTO orders (id, payment_no) VALUES (2, 'PAY-2');")
        self.assertEqual(mysql("SELECT payment_no FROM orders WHERE id = 2;"), "PAY-2")


    def test_combined_alter_prechecks_then_applies_all_three_changes(self):
        migration = "combined-alter.sql"
        output = report(migration)
        self.assertIn("待核查 3 项，未分析 0 项", output)
        for line, code in ((2, "DDL001"), (3, "DDL002"), (4, "DDL003")):
            self.assertIn(f"examples/orders/{migration}:{line} · {code}", output)
        duplicate_sql, null_sql = report_queries(output)
        mysql(
            "INSERT INTO orders (id, merchant_id, payment_no, legacy_note) VALUES "
            "(1, 10, 'PAY-1', 'old data'), (2, NULL, 'PAY-1', 'old data');"
        )
        self.assertEqual(mysql(duplicate_sql), "PAY-1\t2")
        self.assertEqual(mysql(null_sql), "1")
        mysql("UPDATE orders SET merchant_id = 20, payment_no = 'PAY-2' WHERE id = 2;")
        self.assertEqual(mysql(duplicate_sql), "")
        self.assertEqual(mysql(null_sql), "0")
        mysql(read_sql(migration))
        self.assertEqual(
            mysql("SELECT IS_NULLABLE FROM information_schema.COLUMNS "
                  "WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'orders' "
                  "AND COLUMN_NAME = 'merchant_id';"),
            "NO",
        )
        self.assertEqual(
            mysql("SELECT COUNT(*) FROM information_schema.COLUMNS "
                  "WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'orders' "
                  "AND COLUMN_NAME = 'legacy_note';"),
            "0",
        )
        mysql("INSERT INTO orders (id, merchant_id, payment_no) VALUES (3, 30, 'PAY-1');",
              expected_error=1062)


if __name__ == "__main__":
    unittest.main(verbosity=2)
