///|
fn review_migration(
  migration : String,
  schema~ : String = "CREATE TABLE orders (id BIGINT, payment_no VARCHAR(64) DEFAULT NULL, PRIMARY KEY (id));",
) -> String raise ScanError {
  review(
    schema,
    migration,
    schema_path="schema.sql",
    migration_path="migration.sql",
  )
}

///|
test "unique index yields a read-only query with the statement line" {
  let report = review_migration(
    "# header\r\n\r\nALTER TABLE orders\n ADD UNIQUE KEY uk_pay (payment_no);",
  )
  assert_true(report.contains("待核查 1 项，未分析 0 项"))
  assert_true(report.contains("migration.sql:3"))
  assert_true(report.contains("WHERE \u0060payment_no\u0060 IS NOT NULL"))
  assert_true(
    report.contains("GROUP BY \u0060payment_no\u0060\nHAVING COUNT(*) > 1;"),
  )
}

///|
test "NOT NULL detects nullable columns even in SHOW CREATE TABLE style" {
  let report = review_migration(
    "ALTER TABLE orders MODIFY COLUMN payment_no VARCHAR(64) NOT NULL;",
  )
  assert_true(report.contains("待核查 1 项，未分析 0 项"))
  assert_true(report.contains("WHERE \u0060payment_no\u0060 IS NULL;"))
}

///|
test "already required fields including primary-key columns need no null check" {
  let report = review_migration("ALTER TABLE orders MODIFY id BIGINT NOT NULL;")
  assert_true(report.contains("待核查 0 项，未分析 0 项"))
  let explicit = review_migration(
    "ALTER TABLE orders MODIFY id BIGINT NOT NULL;",
    schema="CREATE TABLE orders (id BIGINT NOT NULL);",
  )
  assert_true(explicit.contains("待核查 0 项，未分析 0 项"))
}

///|
test "changed type and collation are not evaluated against the old column" {
  for
    migration in [
      "ALTER TABLE orders MODIFY payment_no CHAR(32) NOT NULL;", "ALTER TABLE orders MODIFY payment_no VARCHAR(64) COLLATE utf8mb4_bin NOT NULL;",
    ] {
    let report = review_migration(migration)
    assert_true(report.contains("待核查 0 项，未分析 1 项"))
    assert_false(report.contains("SELECT"))
  }
}

///|
test "integer primary keys remain non-null when MODIFY omits NOT NULL" {
  for
    schema in [
      "CREATE TABLE orders (id BIGINT NOT NULL, PRIMARY KEY (id));", "CREATE TABLE orders (id BIGINT PRIMARY KEY);",
      "CREATE TABLE orders (id BIGINT, tenant INT, CONSTRAINT pk PRIMARY KEY (tenant,id));",
    ] {
    let report = review_migration("ALTER TABLE orders MODIFY id INT;", schema~)
    assert_true(report.contains("migration.sql:1 · DDL008"))
    assert_true(
      report.contains("WHERE `id` < -2147483648 OR `id` > 2147483647;"),
    )
    assert_false(report.contains("DDL002"))
  }
}

///|
test "primary key inference excludes explicit NULL and other attribute changes" {
  for
    target in [
      "INT NULL", "INT DEFAULT NULL", "INT PRIMARY KEY", "INT DEFAULT 0",
    ] {
    let report = review_migration(
      "ALTER TABLE orders MODIFY id " + target + ";",
    )
    assert_true(report.contains("DDL000"))
    assert_false(report.contains("SELECT"))
  }
  for
    schema in [
      "CREATE TABLE orders (id BIGINT NOT NULL);", "CREATE TABLE orders (id BIGINT AUTO_INCREMENT PRIMARY KEY);",
    ] {
    let report = review_migration("ALTER TABLE orders MODIFY id INT;", schema~)
    assert_true(report.contains("DDL000"))
  }
}

///|
test "integer narrowing preserves the exact target bounds and quoted names" {
  let report = review_migration(
    "ALTER TABLE orders MODIFY COLUMN `a``b` integer SIGNED COMMENT 'ref';",
    schema="CREATE TABLE orders (`a``b` BIGINT COMMENT 'ref');",
  )
  assert_true(report.contains("migration.sql:1 · DDL008"))
  assert_true(
    report.contains("WHERE `a``b` < -2147483648 OR `a``b` > 2147483647;"),
  )
}

///|
test "sign changes check only the side that loses values" {
  for
    entry in [
      ("BIGINT UNSIGNED", "BIGINT", "> 9223372036854775807"),
      ("INT", "BIGINT UNSIGNED", "< 0"),
      ("INT UNSIGNED", "MEDIUMINT", "> 8388607"),
      ("SMALLINT UNSIGNED", "TINYINT UNSIGNED", "> 255"),
    ] {
    let (source, target, predicate) = entry
    let report = review_migration(
      "ALTER TABLE orders MODIFY n " + target + ";",
      schema="CREATE TABLE orders (n " + source + ");",
    )
    assert_true(report.contains("DDL008"))
    assert_true(report.contains("WHERE `n` " + predicate + ";"))
  }
}

///|
test "integer narrowing and null checks keep clause lines and suppress conflicts" {
  let schema = "CREATE TABLE orders (n BIGINT DEFAULT NULL, old INT);"
  let report = review_migration(
    "ALTER TABLE orders DROP old,\n MODIFY n SMALLINT UNSIGNED NOT NULL;",
    schema~,
  )
  assert_true(report.contains("待核查 3 项，未分析 0 项"))
  assert_true(report.contains("migration.sql:2 · DDL008"))
  assert_true(report.contains("migration.sql:2 · DDL002"))
  assert_true(report.contains("WHERE `n` < 0 OR `n` > 65535;"))
  let conflict = review_migration(
    "ALTER TABLE orders MODIFY n INT, ADD UNIQUE(n);",
    schema~,
  )
  assert_true(conflict.contains("DDL000"))
  assert_false(conflict.contains("SELECT"))
}

///|
test "unsupported integer attributes never produce a partial range check" {
  for
    entry in [
      ("BIGINT", "INT DEFAULT 1"),
      ("BIGINT NOT NULL", "INT NULL"),
      ("BIGINT", "INT(11)"),
      ("BIGINT ZEROFILL", "INT ZEROFILL"),
      ("BIGINT", "DECIMAL(9,0)"),
      ("INT", "BIGINT"),
      ("INT UNSIGNED", "BIGINT"),
    ] {
    let (source, target) = entry
    let report = review_migration(
      "ALTER TABLE orders MODIFY n " + target + ";",
      schema="CREATE TABLE orders (n " + source + ");",
    )
    assert_true(report.contains("DDL000"))
    assert_false(report.contains("SELECT"))
  }
}

///|
test "integer aliases preserve nullability checks" {
  let report = review_migration(
    "ALTER TABLE orders MODIFY n INT NOT NULL;",
    schema="CREATE TABLE orders (n INTEGER SIGNED);",
  )
  assert_true(report.contains("DDL002"))
  assert_false(report.contains("DDL008"))
}

///|
test "varchar shrink checks character length with the target width" {
  let report = review_migration(
    "ALTER TABLE orders MODIFY COLUMN payment_no varchar(008) NULL;",
  )
  assert_true(report.contains("migration.sql:1 · DDL007"))
  assert_true(report.contains("VARCHAR(64) 缩短为 VARCHAR(8)"))
  assert_true(report.contains("WHERE CHAR_LENGTH(`payment_no`) > 8;"))
}

///|
test "varchar shrink works with independent clauses and non-null columns" {
  let report = review_migration(
    "ALTER TABLE orders DROP COLUMN old,\n MODIFY `pay``no` VARCHAR(9) NOT NULL COMMENT 'id';",
    schema="CREATE TABLE orders (old INT, `pay``no` VARCHAR(10) NOT NULL COMMENT 'id');",
  )
  assert_true(report.contains("migration.sql:2 · DDL007"))
  assert_true(report.contains("CHAR_LENGTH(`pay``no`) > 9"))
  assert_true(report.contains("待核查 2 项，未分析 0 项"))
}

///|
test "one MODIFY can require both length and null checks" {
  let report = review_migration(
    "ALTER TABLE orders MODIFY payment_no VARCHAR(8) NOT NULL;",
  )
  assert_true(report.contains("待核查 2 项，未分析 0 项"))
  assert_true(report.contains("migration.sql:1 · DDL007"))
  assert_true(report.contains("migration.sql:1 · DDL002"))
  assert_true(report.contains("CHAR_LENGTH(`payment_no`) > 8"))
  assert_true(report.contains("WHERE `payment_no` IS NULL"))
}

///|
test "unsupported changes discard both probes" {
  let report = review_migration(
    "ALTER TABLE orders MODIFY payment_no VARCHAR(8) NOT NULL, DROP COLUMN missing;",
  )
  assert_true(report.contains("待核查 0 项，未分析 1 项"))
  assert_false(report.contains("SELECT"))
  let relaxed = review_migration(
    "ALTER TABLE orders MODIFY payment_no VARCHAR(8) NULL;",
    schema="CREATE TABLE orders (payment_no VARCHAR(64) NOT NULL);",
  )
  assert_true(relaxed.contains("DDL000"))
  assert_false(relaxed.contains("SELECT"))
}

///|
test "reject invalid widths and mixed attribute changes without partial probes" {
  for
    definition in [
      "VARCHAR(8) NOT NULL COLLATE utf8mb4_bin", "VARCHAR(8) COLLATE utf8mb4_bin",
      "VARCHAR(8) DEFAULT 'abc'", "VARCHAR(999999999999999)", "VARCHAR(8x)", "CHAR(8)",
    ] {
    let report = review_migration(
      "ALTER TABLE orders MODIFY payment_no " + definition + ";",
    )
    assert_true(report.contains("DDL000"))
    assert_false(report.contains("SELECT"))
  }
}

///|
test "unchanged width and widening never trigger the shrink rule" {
  for size in ["64", "128"] {
    let report = review_migration(
      "ALTER TABLE orders MODIFY payment_no VARCHAR(" + size + ");",
    )
    assert_false(report.contains("DDL007"))
    assert_false(report.contains("CHAR_LENGTH"))
  }
}

///|
test "drop column names the field and asks for manual review" {
  for clause in ["DROP COLUMN `legacy_note`", "DROP legacy_note"] {
    let report = review_migration(
      "# old field\nALTER TABLE orders " + clause + ";",
      schema="CREATE TABLE orders (id BIGINT, legacy_note VARCHAR(255));",
    )
    assert_true(report.contains("待核查 1 项，未分析 0 项"))
    assert_true(report.contains("migration.sql:2"))
    assert_true(report.contains("orders.legacy\\_note"))
    assert_true(report.contains("MyBatis XML"))
    assert_false(report.contains("SELECT"))
  }
}

///|
test "drop missing fields and index drops require manual analysis" {
  for clause in ["DROP COLUMN missing", "DROP INDEX payment_no"] {
    let report = review_migration("ALTER TABLE orders " + clause + ";")
    assert_true(report.contains("待核查 0 项，未分析 1 项"))
    assert_false(report.contains("将被删除"))
  }
}

///|
test "a dropped column cannot be checked using the old table definition" {
  let report = review_migration(
    "ALTER TABLE orders DROP COLUMN payment_no;\nALTER TABLE orders ADD UNIQUE (payment_no);",
  )
  assert_true(report.contains("待核查 1 项，未分析 1 项"))
  assert_true(report.contains("migration.sql:2"))
  assert_false(report.contains("SELECT"))
}

///|
test "drop table with or without IF EXISTS flags permanent table removal" {
  for statement in ["DROP TABLE orders;", "DROP TABLE IF EXISTS `orders`;"] {
    let report = review_migration("-- cleanup\n" + statement)
    assert_true(report.contains("待核查 1 项，未分析 0 项"))
    assert_true(report.contains("migration.sql:2"))
    assert_true(report.contains("表 orders 及其数据将被删除"))
    assert_true(report.contains("数据保留要求"))
    assert_false(report.contains("SELECT"))
  }
}

///|
test "drop table only invalidates the named baseline" {
  let report = review_migration(
    "DROP TABLE orders;\nCREATE UNIQUE INDEX idx ON orders (ref);\nCREATE UNIQUE INDEX other_idx ON other (ref);",
    schema="CREATE TABLE orders (ref INT); CREATE TABLE other (ref INT);",
  )
  assert_true(report.contains("待核查 2 项，未分析 1 项"))
  assert_true(report.contains("orders 已在第 1 行发生前序变更"))
  assert_false(report.contains("FROM `orders`"))
  assert_true(report.contains("FROM `other`"))
}

///|
test "drop table outside the known single-table baseline requires manual analysis" {
  for
    statement in [
      "DROP TABLE IF EXISTS missing;", "DROP TABLE orders, other;", "DROP TABLE shop.orders;",
      "DROP TEMPORARY TABLE orders;",
    ] {
    let report = review_migration(statement)
    assert_true(report.contains("待核查 0 项，未分析 1 项"))
    assert_false(report.contains("及其数据将被删除"))
  }
}

///|
test "truncate reports data removal and retains the table definition" {
  for statement in ["TRUNCATE TABLE orders;", "TRUNCATE `orders`;"] {
    let report = review_migration("-- cleanup\n" + statement)
    assert_true(report.contains("待核查 1 项，未分析 0 项"))
    assert_true(report.contains("migration.sql:2"))
    assert_true(
      report.contains(
        "表 orders 的全部数据将被清空，表定义保留",
      ),
    )
    assert_true(report.contains("自增序列重置"))
    assert_false(report.contains("SELECT"))
  }
}

///|
test "truncate suppresses later probes that would query the old data" {
  let report = review_migration(
    "TRUNCATE TABLE orders;\nCREATE UNIQUE INDEX idx ON orders (ref);\nCREATE UNIQUE INDEX other_idx ON other (ref);",
    schema="CREATE TABLE orders (ref INT); CREATE TABLE other (ref INT);",
  )
  assert_true(report.contains("待核查 2 项，未分析 1 项"))
  assert_true(report.contains("orders 已在第 1 行发生前序变更"))
  assert_false(report.contains("FROM `orders`"))
  assert_true(report.contains("FROM `other`"))
}

///|
test "truncate of an unknown or qualified table requires manual analysis" {
  for statement in ["TRUNCATE TABLE missing;", "TRUNCATE TABLE shop.orders;"] {
    let report = review_migration(statement)
    assert_true(report.contains("待核查 0 项，未分析 1 项"))
    assert_false(report.contains("的全部数据将被清空"))
  }
}

///|
test "rename a column independently of an index on another field" {
  let report = review_migration(
    "ALTER TABLE orders ADD UNIQUE (id),\n RENAME COLUMN `payment_no` TO `transaction_no`;",
  )
  assert_true(report.contains("待核查 2 项，未分析 0 项"))
  assert_true(report.contains("migration.sql:2 · DDL006"))
  assert_true(
    report.contains("orders.payment\\_no 将重命名为 transaction\\_no"),
  )
}

///|
test "ambiguous and conflicting renames suppress partial checks" {
  for
    clause in [
      "RENAME COLUMN missing TO ref", "RENAME COLUMN payment_no TO ID", "RENAME COLUMN payment_no TO PAYMENT_NO",
      "RENAME COLUMN payment_no TO ref, ADD UNIQUE (payment_no)", "ADD UNIQUE (REF), RENAME COLUMN payment_no TO ref",
      "RENAME COLUMN id TO ref, RENAME COLUMN payment_no TO ref", "RENAME INDEX idx TO other",
    ] {
    let report = review_migration("ALTER TABLE orders " + clause + ";")
    assert_true(report.contains("待核查 0 项，未分析 1 项"))
    assert_false(report.contains("SELECT"))
  }
}

///|
test "rename invalidates subsequent probes on the same table" {
  let report = review_migration(
    "ALTER TABLE orders RENAME COLUMN payment_no TO ref;\nALTER TABLE orders ADD UNIQUE (payment_no);",
  )
  assert_true(report.contains("待核查 1 项，未分析 1 项"))
  assert_true(report.contains("migration.sql:2 · DDL000"))
  assert_false(report.contains("SELECT"))
}

///|
test "quoted semicolons, comments, and nested commas are not split points" {
  let report = review_migration(
    "/* DROP COLUMN fake;\n   ALTER TABLE fake; */\nALTER TABLE orders ADD UNIQUE (code);",
    schema="CREATE TABLE orders (code ENUM('a,b', 'x;NOT NULL', 'it''s') COMMENT 'semi; and \\'quoted\\'');",
  )
  assert_true(report.contains("migration.sql:3"))
  assert_true(report.contains("待核查 1 项，未分析 0 项"))
}

///|
test "backtick escapes round trip in generated SQL" {
  let report = review_migration(
    "ALTER TABLE \u0060order\u0060 ADD UNIQUE (\u0060pay\u0060\u0060ment\u0060);",
    schema="CREATE TABLE \u0060order\u0060 (\u0060pay\u0060\u0060ment\u0060 VARCHAR(64));",
  )
  assert_true(
    report.contains("SELECT \u0060pay\u0060\u0060ment\u0060, COUNT(*)"),
  )
  assert_true(report.contains("FROM \u0060order\u0060"))
}

///|
test "compound, expression, prefix, and repeated index columns require manual analysis" {
  for
    migration in [
      "ALTER TABLE orders ADD UNIQUE (payment_no, PAYMENT_NO);", "ALTER TABLE orders ADD UNIQUE (payment_no(4));",
      "ALTER TABLE orders ADD UNIQUE ((LOWER(payment_no)));", "ALTER TABLE orders ADD UNIQUE (id, payment_no(4));",
      "ALTER TABLE orders ADD UNIQUE (payment_no), DROP COLUMN payment_no;",
    ] {
    let report = review_migration(migration)
    assert_true(report.contains("待核查 0 项，未分析 1 项"))
    assert_false(report.contains("SELECT"))
  }
}

///|
test "composite unique index groups in index order and excludes any null key part" {
  let report = review_migration(
    "ALTER TABLE orders ADD UNIQUE KEY uk_merchant_payment (\u0060merchant_id\u0060, payment_no);",
    schema="CREATE TABLE orders (payment_no VARCHAR(64), merchant_id BIGINT);",
  )
  assert_true(report.contains("待核查 1 项，未分析 0 项"))
  assert_true(report.contains("新增联合唯一索引"))
  assert_true(
    report.contains(
      "SELECT \u0060merchant_id\u0060, \u0060payment_no\u0060, COUNT(*)",
    ),
  )
  assert_true(
    report.contains(
      "WHERE \u0060merchant_id\u0060 IS NOT NULL AND \u0060payment_no\u0060 IS NOT NULL",
    ),
  )
  assert_true(
    report.contains("GROUP BY \u0060merchant_id\u0060, \u0060payment_no\u0060"),
  )
}

///|
test "composite unique index requires every column in the baseline" {
  let report = review_migration(
    "ALTER TABLE orders ADD UNIQUE (payment_no, unknown);",
  )
  assert_true(report.contains("待核查 0 项，未分析 1 项"))
  assert_true(report.contains("基线中缺少字段 orders.unknown"))
  assert_false(report.contains("SELECT"))
}

///|
test "standalone unique indexes use the same checks as ALTER TABLE" {
  for columns in ["payment_no", "id, `payment_no`"] {
    let standalone = review_migration(
      "-- header\nCREATE UNIQUE INDEX `uk_pay`\nON `orders` (" + columns + ");",
    )
    let alter = review_migration(
      "-- header\nALTER TABLE orders ADD UNIQUE (" + columns + ");",
    )
    assert_true(standalone.contains("migration.sql:2"))
    assert_true(standalone.contains("待核查 1 项，未分析 0 项"))
    assert_eq(standalone, alter)
  }
}

///|
test "standalone index statements outside the supported grammar are reported" {
  for
    migration in [
      "CREATE INDEX idx ON orders (payment_no);", "CREATE UNIQUE INDEX idx ON shop.orders (payment_no);",
      "CREATE UNIQUE INDEX idx ON orders (payment_no(10));", "CREATE UNIQUE INDEX idx ON orders (payment_no) INVISIBLE;",
    ] {
    let report = review_migration(migration)
    assert_true(report.contains("待核查 0 项，未分析 1 项"))
    assert_false(report.contains("SELECT"))
  }
}

///|
test "standalone index statements share baseline and statement order checks" {
  let report = review_migration(
    "CREATE UNIQUE INDEX idx ON orders (missing);\nCREATE UNIQUE INDEX idx2 ON orders (payment_no);",
  )
  assert_true(report.contains("待核查 0 项，未分析 2 项"))
  assert_true(report.contains("基线中缺少字段 orders.missing"))
  assert_true(report.contains("已在第 1 行发生前序变更"))
  assert_false(report.contains("SELECT"))
}

///|
test "combined ALTER checks independent clauses against one baseline" {
  let report = review_migration(
    "ALTER TABLE orders\n ADD UNIQUE KEY uk_pay (payment_no),\n MODIFY id BIGINT NOT NULL,\n DROP COLUMN legacy_note;",
    schema="CREATE TABLE orders (id BIGINT, payment_no VARCHAR(64), legacy_note TEXT);",
  )
  assert_true(report.contains("待核查 3 项，未分析 0 项"))
  assert_true(report.contains("migration.sql:2 · DDL001"))
  assert_true(report.contains("migration.sql:3 · DDL002"))
  assert_true(report.contains("migration.sql:4 · DDL003"))
}

///|
test "combined ALTER rejects shared columns and repeated explicit index names" {
  let report = review_migration(
    "ALTER TABLE orders ADD UNIQUE (id, payment_no),\n MODIFY `PAYMENT_NO` VARCHAR(64) NOT NULL;",
  )
  assert_true(report.contains("待核查 0 项，未分析 1 项"))
  assert_true(report.contains("同一字段 PAYMENT"))
  assert_false(report.contains("SELECT"))
  let report = review_migration(
    "ALTER TABLE orders ADD UNIQUE KEY uk_value (id),\n ADD UNIQUE INDEX `UK_value` (payment_no);",
  )
  assert_true(report.contains("migration.sql:2 · DDL000"))
  assert_true(report.contains("同名索引 UK"))
  assert_false(report.contains("SELECT"))
}

///|
test "combined ALTER suppresses partial results for unsupported or unknown changes" {
  for
    statement in [
      "ALTER TABLE orders ADD UNIQUE (payment_no), ADD COLUMN notes VARCHAR(32);",
      "ALTER TABLE orders ADD UNIQUE (payment_no), DROP COLUMN missing;", "ALTER TABLE orders ADD UNIQUE (id), MODIFY payment_no CHAR(32) NOT NULL;",
    ] {
    let report = review_migration(statement)
    assert_true(report.contains("待核查 0 项，未分析 1 项"))
    assert_false(report.contains("SELECT"))
  }
}

///|
test "combined ALTER invalidates only the affected table for following statements" {
  let report = review_migration(
    "ALTER TABLE orders ADD UNIQUE (payment_no), DROP COLUMN legacy_note;\nALTER TABLE orders ADD UNIQUE (id);\nALTER TABLE other ADD UNIQUE (ref);",
    schema="CREATE TABLE orders (id INT, payment_no VARCHAR(64), legacy_note TEXT); CREATE TABLE other (ref INT);",
  )
  assert_true(report.contains("待核查 3 项，未分析 1 项"))
  assert_true(report.contains("migration.sql:2 · DDL000"))
  assert_true(report.contains("orders 已在第 1 行发生前序变更"))
  assert_true(report.contains("FROM `other`"))
}

///|
test "the next statement on a changed table cannot reuse the old baseline" {
  let report = review_migration(
    "ALTER TABLE orders ADD UNIQUE (id);\nALTER TABLE orders ADD UNIQUE (payment_no);\nALTER TABLE other ADD UNIQUE (ref);",
    schema="CREATE TABLE orders (id BIGINT, payment_no VARCHAR(64)); CREATE TABLE other (ref INT);",
  )
  assert_true(report.contains("待核查 2 项，未分析 1 项"))
  assert_eq(report.split("FROM \u0060orders\u0060").count(), 2)
  assert_true(report.contains("FROM \u0060other\u0060"))
}

///|
test "unknown effects invalidate later baseline-dependent checks" {
  let report = review_migration(
    "/*!80400 ALTER TABLE orders DROP COLUMN id */;\nALTER TABLE orders ADD UNIQUE (payment_no);",
  )
  assert_true(report.contains("待核查 0 项，未分析 2 项"))
  assert_true(report.contains("migration.sql:1"))
  assert_true(report.contains("migration.sql:2"))
  assert_false(report.contains("SELECT"))
}

///|
test "unknown and ambiguous baseline entries are visible" {
  let report = review_migration(
    "ALTER TABLE orders ADD UNIQUE (payment_no);\nALTER TABLE missing ADD UNIQUE (id);",
    schema="CREATE TABLE orders (payment_no INT); CREATE TABLE orders (payment_no VARCHAR(64));",
  )
  assert_true(report.contains("待核查 0 项，未分析 3 项"))
}

///|
test "lexical failures identify the path and line" {
  for
    sql in [
      "/* unclosed", "ALTER TABLE t ADD UNIQUE (col;", "DELIMITER $$", "ALTER TABLE t ADD UNIQUE (\u0060unfinished",
    ] {
    let failed = try review_migration("\n" + sql) catch {
      InvalidSql(path, line, _) => {
        assert_eq(path, "migration.sql")
        assert_eq(line, 2)
        true
      }
    } noraise {
      _ => false
    }
    assert_true(failed)
  }
}
