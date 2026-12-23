///|
fn review_decimal(source : String, target : String) -> String raise ScanError {
  review_migration(
    "ALTER TABLE orders MODIFY COLUMN `a``b` " + target + ";",
    schema="CREATE TABLE orders (`a``b` " + source + ");",
  )
}

///|
test "decimal checks integer capacity even if total precision grows" {
  for target in ["DECIMAL(5,2)", "DECIMAL(9,6)"] {
    let report = review_decimal("DECIMAL(8,2)", target)
    assert_true(report.contains("DDL009"))
    assert_true(report.contains("ABS(`a``b`) >= 1000"))
    assert_false(report.contains("rounded_count"))
  }
}

///|
test "decimal scale reduction with room for carry only checks rounding" {
  let report = review_decimal("NUMERIC(9,4) DEFAULT NULL", "dec(8,2)")
  assert_true(report.contains("DDL009"))
  assert_true(report.contains("`a``b` <> TRUNCATE(`a``b`, 2)"))
  assert_false(report.contains("out_of_range_count"))
}

///|
test "decimal exact half-unit thresholds include zero scale and no integer digits" {
  for
    entry in [
      ("DECIMAL(6,3)", "DECIMAL(5,2)", "999.995"),
      ("DECIMAL(4,4)", "DECIMAL(2,2)", "0.995"),
      ("DECIMAL(4,1)", "DECIMAL(3)", "999.5"),
      ("DECIMAL(11,1)", "DECIMAL", "9999999999.5"),
    ] {
    let (source, target, limit) = entry
    let report = review_decimal(source, target)
    assert_true(report.contains("ABS(`a``b`) >= " + limit + " THEN"))
    assert_true(report.contains("ABS(`a``b`) < " + limit + " AND"))
  }
}

///|
test "equivalent decimal spellings preserve null checks" {
  let report = review_decimal("DECIMAL", "NUMERIC(10,0) NOT NULL")
  assert_true(report.contains("DDL002"))
  assert_false(report.contains("DDL009"))
}

///|
test "unsupported decimal changes return no partial query" {
  for
    target in [
      "DECIMAL(0)", "DECIMAL(66,2)", "DECIMAL(38,31)", "DECIMAL(3,4)", "DECIMAL(5,)",
      "DECIMAL(5,-1)", "DECIMAL(999999999999999999999)", "DECIMAL(11,4)", "DECIMAL(5,2) UNSIGNED",
      "DECIMAL(5,2) DEFAULT 0 NOT NULL", "DOUBLE",
    ] {
    let report = review_decimal("DECIMAL(9,4)", target)
    assert_true(report.contains("DDL000"))
    assert_false(report.contains("SELECT"))
  }
  let conflict = review_migration(
    "ALTER TABLE orders MODIFY a DECIMAL(5,2), DROP a;",
    schema="CREATE TABLE orders (a DECIMAL(9,4));",
  )
  assert_true(conflict.contains("DDL000"))
  assert_false(conflict.contains("SELECT"))
}
