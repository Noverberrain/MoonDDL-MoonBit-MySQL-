///|
test "drop index supports all three forms and resolves quoted names" {
  let schema = "CREATE TABLE t (a INT, b INT, INDEX `By Name` (a,b));"
  for
    sql in [
      "DROP INDEX `by name` ON t;", "ALTER TABLE t DROP INDEX `BY NAME`;", "ALTER TABLE t DROP KEY `By Name`;",
    ] {
    let r = review_migration(sql, schema~)
    assert_true(r.contains("DDL011"))
    assert_true(r.contains("普通索引"))
    assert_true(r.contains("(a, b)"))
    assert_false(r.contains("重复写入"))
    assert_false(r.contains("```sql"))
  }
}

///|
test "unique drop and independent changes preserve line numbers" {
  let r = review_migration(
    "ALTER TABLE t\n DROP KEY uq,\n DROP COLUMN c;",
    schema="CREATE TABLE t(a INT,b INT,c INT, UNIQUE uq(a,b));",
  )
  assert_true(r.contains("migration.sql:2 · DDL011"))
  assert_true(r.contains("重复写入"))
  assert_true(r.contains("migration.sql:3 · DDL003"))
}

///|
test "ambiguous index drops and conflicts fall back as a whole" {
  let schema = "CREATE TABLE t(a VARCHAR(50), b INT, KEY ix(a), INDEX pref(a(5)), UNIQUE KEY bad(missing), KEY dup(b), KEY DUP(a));"
  for
    sql in [
      "DROP INDEX missing ON t;", "DROP INDEX pref ON t;", "DROP INDEX bad ON t;",
      "DROP INDEX dup ON t;", "DROP INDEX ix ON db.t;", "ALTER TABLE t DROP PRIMARY KEY;",
      "ALTER TABLE t DROP INDEX ix, DROP COLUMN a;", "ALTER TABLE t DROP KEY ix, ADD UNIQUE KEY IX(b);",
      "ALTER TABLE t DROP KEY ix, DROP INDEX ix;", "DROP INDEX ix ON t LOCK=NONE;",
    ] {
    let r = review_migration(sql, schema~)
    assert_true(r.contains("待核查 0 项，未分析 1 项"))
    assert_true(r.contains("DDL000"))
  }
}

///|
test "foreign key candidates require ordered leading columns on either side" {
  let schema = "CREATE TABLE p(a INT,b INT, UNIQUE KEY uq(a,b)); CREATE TABLE t(x INT,y INT,z INT,KEY ix(x,y,z), KEY rev(y,x), CONSTRAINT fk_pair FOREIGN KEY (x,y) REFERENCES p(a,b));"
  for sql in ["DROP INDEX uq ON p;", "ALTER TABLE t DROP KEY ix;"] {
    let r = review_migration(sql, schema~)
    assert_true(r.contains("fk\\_pair"))
    assert_true(r.contains("DDL011"))
  }
  let r = review_migration(
    "DROP INDEX rev ON t; ALTER TABLE t DROP KEY ix;",
    schema~,
  )
  assert_false(r.contains("fk\\_pair"))
  assert_true(r.contains("DDL011"))
  assert_true(r.contains("DDL000"))
}
