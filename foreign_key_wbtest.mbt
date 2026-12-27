///|
test "foreign key quotes both sides and preserves clause lines" {
  let r = review_migration(
    "ALTER TABLE orders DROP COLUMN payment_no,\n ADD CONSTRAINT fk FOREIGN KEY (id) REFERENCES `u``ser` (`key`) ON UPDATE CASCADE ON DELETE NO ACTION;",
    schema="CREATE TABLE orders(id INT, payment_no INT); CREATE TABLE `u``ser` (`key` INT PRIMARY KEY);",
  )
  assert_true(r.contains("DDL003"))
  assert_true(r.contains("migration.sql:2 · DDL010"))
  assert_true(r.contains("SELECT 1 FROM `u``ser` AS p"))
  assert_true(r.contains("p.`key` = c.`id`"))
}

///|
test "single self reference uses two aliases" {
  let r = review_migration(
    "ALTER TABLE staff ADD FOREIGN KEY (manager) REFERENCES staff(id) ON DELETE SET NULL;",
    schema="CREATE TABLE staff(id INT PRIMARY KEY, manager INT);",
  )
  assert_true(r.contains("DDL010"))
  assert_true(r.contains("c.`manager` IS NOT NULL"))
  assert_true(r.contains("p.`id` = c.`manager`"))
}

///|
test "unreliable references never produce partial checks" {
  let schema = "CREATE TABLE t(a INT,b INT); CREATE TABLE u(id INT PRIMARY KEY);"
  for
    clause in [
      "FOREIGN KEY(a) REFERENCES missing(id)", "FOREIGN KEY(a) REFERENCES u(missing)",
      "FOREIGN KEY(missing) REFERENCES u(id)", "FOREIGN KEY(a,b) REFERENCES u(id)",
      "FOREIGN KEY(a,a) REFERENCES u(id,id)", "FOREIGN KEY(a) REFERENCES db.u(id)",
      "FOREIGN KEY(a) REFERENCES u(id) ON DELETE CASCADE ON DELETE RESTRICT", "FOREIGN KEY(a) REFERENCES u(id), DROP COLUMN a",
      "FOREIGN KEY(a) REFERENCES missing(id), DROP COLUMN b", "CONSTRAINT fk FOREIGN KEY(a) REFERENCES u(id), ADD CONSTRAINT FK FOREIGN KEY(b) REFERENCES u(id)",
    ] {
    let r = review_migration("ALTER TABLE t ADD " + clause + ";", schema~)
    assert_true(r.contains("待核查 0 项，未分析 1 项"))
    assert_true(r.contains("DDL000"))
    assert_false(r.contains("```sql"))
  }
}

///|
test "earlier parent change invalidates the reference" {
  let r = review_migration(
    "DROP TABLE u; ALTER TABLE t ADD FOREIGN KEY(a) REFERENCES u(id);",
    schema="CREATE TABLE t(a INT); CREATE TABLE u(id INT PRIMARY KEY);",
  )
  assert_true(r.contains("DDL004"))
  assert_true(r.contains("DDL000"))
  assert_false(r.contains("DDL010"))
}
