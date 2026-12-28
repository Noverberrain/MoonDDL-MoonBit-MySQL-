///|
test "HTML keeps untrusted identifiers, paths and generated SQL in text nodes" {
  let r = review_html_result(
    "CREATE TABLE t (`a<&>b` INT);",
    "ALTER TABLE t ADD UNIQUE (`a<&>b`);",
    schema_path="</code><img src=x>",
    migration_path="</title><script>bad()</script>",
  )
  assert_true(r.has_findings)
  assert_false(r.html.contains("<script>bad()"))
  assert_false(r.html.contains("<img src=x>"))
  assert_true(r.html.contains("&lt;/title&gt;&lt;script&gt;"))
  assert_true(r.html.contains("SELECT `a&lt;&amp;&gt;b`"))
  assert_true(r.html.contains("DDL001"))
}

///|
test "HTML distinguishes a clean report from an unsupported change" {
  let schema = "CREATE TABLE t (id INT);"
  let schema_path = "t.sql"
  let migration_path = "m.sql"
  let clean = review_html_result(schema, "", schema_path~, migration_path~)
  assert_false(clean.has_findings)
  assert_true(clean.html.contains("当前输入未发现"))
  let unknown = review_html_result(
    schema,
    "ALTER TABLE t ADD INDEX (id);",
    schema_path~,
    migration_path~,
  )
  assert_true(unknown.has_findings)
  assert_true(unknown.html.contains("DDL000"))
  assert_true(unknown.html.contains("待核查 0 项"))
  assert_false(unknown.html.contains("<pre>"))
}
