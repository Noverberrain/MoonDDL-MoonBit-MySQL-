///|
priv enum Change {
  ForeignKey(ForeignReference)
  Unique(Array[String], String?)
  Modify(String, Column)
  DropColumn(String)
  DropIndex(String)
  RenameColumn(String, String)
  DropTable
  TruncateTable
}

///|
#derive(Eq)
priv enum FindingRule {
  Unanalyzed
  AddUnique
  RequireNotNull
  RemoveColumn
  RemoveTable
  EmptyTable
  ReviewColumnRename
  ShrinkVarchar
  NarrowInteger
  NarrowDecimal
  AddForeignKey
  RemoveIndex
  RemoveUniqueIndex
  RemoveForeignKeyIndex
}

///|
priv struct Finding {
  path : String
  line : Int32
  rule : FindingRule
  detail : String
  query : String?
}

///|
fn parse_index_columns(
  tokens : ArrayView[Token],
  opening : Int32,
) -> Array[String]? {
  guard closing_paren(tokens, opening) is Some(close) &&
    close == tokens.length() - 1 else {
    return None
  }
  let columns = []
  let seen : Map[String, Unit] = Map([])
  for part in split_items(tokens[opening + 1:close]) {
    guard part.length() == 1 && identifier(part, 0) is Some(column) else {
      return None
    }
    let key = column.to_lower()
    if seen.contains(key) {
      return None
    }
    seen[key] = ()
    columns.push(column)
  }
  Some(columns)
}

///|
fn parse_change(tokens : ArrayView[Token]) -> Change? {
  if keyword(tokens, 0, "ADD") && keyword(tokens, 1, "UNIQUE") {
    let mut i = 2
    if keyword(tokens, i, "INDEX") || keyword(tokens, i, "KEY") {
      i += 1
    }
    let index_name = if symbol(tokens, i, "(") {
      None
    } else {
      guard identifier(tokens, i) is Some(name) else { return None }
      i += 1
      Some(name)
    }
    return parse_index_columns(tokens, i).map(columns => {
      Unique(columns, index_name)
    })
  }
  if keyword(tokens, 0, "ADD") {
    return parse_foreign_key(tokens[1:]).map(fk => ForeignKey(fk))
  }
  if keyword(tokens, 0, "RENAME") && keyword(tokens, 1, "COLUMN") {
    guard tokens.length() == 5 &&
      identifier(tokens, 2) is Some(source) &&
      keyword(tokens, 3, "TO") &&
      identifier(tokens, 4) is Some(target) else {
      return None
    }
    return Some(RenameColumn(source, target))
  }
  if keyword(tokens, 0, "MODIFY") {
    let i = if keyword(tokens, 1, "COLUMN") { 2 } else { 1 }
    guard identifier(tokens, i) is Some(column) else { return None }
    guard column_definition(tokens[i + 1:]) is Some(def) else { return None }
    return Some(Modify(column, def))
  }
  if keyword(tokens, 0, "DROP") {
    if keyword(tokens, 1, "INDEX") || keyword(tokens, 1, "KEY") {
      guard tokens.length() == 3 && identifier(tokens, 2) is Some(name) else {
        return None
      }
      return Some(DropIndex(name))
    }
    let i = if keyword(tokens, 1, "COLUMN") { 2 } else { 1 }
    guard tokens.length() == i + 1 else { return None }
    guard identifier(tokens, i) is Some(column) else { return None }
    return Some(DropColumn(column))
  }
  None
}

///|
fn parse_migration_changes(
  tokens : ArrayView[Token],
) -> (String, Array[(Int32, Change)])? {
  let statement_line = tokens[0].line
  if keyword(tokens, 0, "ALTER") && keyword(tokens, 1, "TABLE") {
    guard identifier(tokens, 2) is Some(table) && !symbol(tokens, 3, ".") else {
      return None
    }
    let clauses = split_items(tokens[3:])
    let changes = []
    for clause in clauses {
      guard parse_change(clause) is Some(change) else { return None }
      let line = if clauses.length() == 1 {
        statement_line
      } else {
        clause[0].line
      }
      changes.push((line, change))
    }
    return Some((table, changes))
  }
  if keyword(tokens, 0, "DROP") && keyword(tokens, 1, "INDEX") {
    guard tokens.length() == 5 &&
      identifier(tokens, 2) is Some(index) &&
      keyword(tokens, 3, "ON") &&
      identifier(tokens, 4) is Some(table) else {
      return None
    }
    return Some((table, [(statement_line, DropIndex(index))]))
  }
  if keyword(tokens, 0, "DROP") && keyword(tokens, 1, "TABLE") {
    let name_index = if keyword(tokens, 2, "IF") && keyword(tokens, 3, "EXISTS") {
      4
    } else {
      2
    }
    guard tokens.length() == name_index + 1 &&
      identifier(tokens, name_index) is Some(table) else {
      return None
    }
    return Some((table, [(statement_line, DropTable)]))
  }
  if keyword(tokens, 0, "TRUNCATE") {
    let name_index = if keyword(tokens, 1, "TABLE") { 2 } else { 1 }
    guard tokens.length() == name_index + 1 &&
      identifier(tokens, name_index) is Some(table) else {
      return None
    }
    return Some((table, [(statement_line, TruncateTable)]))
  }
  guard keyword(tokens, 0, "CREATE") &&
    keyword(tokens, 1, "UNIQUE") &&
    keyword(tokens, 2, "INDEX") &&
    identifier(tokens, 3) is Some(index_name) &&
    keyword(tokens, 4, "ON") &&
    identifier(tokens, 5) is Some(table) &&
    parse_index_columns(tokens, 6) is Some(columns) else {
    return None
  }
  Some((table, [(statement_line, Unique(columns, Some(index_name)))]))
}

///|
fn quoted_identifier(name : String) -> String {
  "\u0060" + name.replace_all(old="\u0060", new="\u0060\u0060") + "\u0060"
}

///|
fn check_unique(
  columns : Array[String],
  table_name : String,
  table : Table,
  location : Finding,
) -> Finding {
  for column in columns {
    if !table.columns.contains(column.to_lower()) {
      return {
        ..location,
        detail: "基线中缺少字段 " + table_name + "." + column + "。",
      }
    }
  }
  let table_sql = quoted_identifier(table_name)
  let column_sql = columns.map(quoted_identifier)
  let key_sql = column_sql.join(", ")
  let non_null = column_sql.map(column => column + " IS NOT NULL").join(" AND ")
  let detail = if columns.length() == 1 {
    "\{table_name}.\{columns[0]} 新增唯一索引。请核对历史数据中的重复非空值。"
  } else {
    let key = columns.join(", ")
    "\{table_name} (\{key}) 新增联合唯一索引。请核对各列均非空的重复组合。"
  }
  {
    ..location,
    rule: AddUnique,
    detail,
    query: Some(
      "SELECT \{key_sql}, COUNT(*) AS duplicate_count\n" +
      "FROM \{table_sql}\nWHERE \{non_null}\n" +
      "GROUP BY \{key_sql}\nHAVING COUNT(*) > 1;",
    ),
  }
}

///|
fn integer_overflow_condition(
  before : IntegerType,
  after : IntegerType,
  column : String,
) -> String? {
  let conditions = []
  if !before.unsigned && (after.unsigned || after.bits < before.bits) {
    conditions.push(column + " < " + after.lower)
  }
  if after.bits < before.bits ||
    (after.bits == before.bits && before.unsigned && !after.unsigned) {
    conditions.push(column + " > " + after.upper)
  }
  if conditions.is_empty() {
    None
  } else {
    Some(conditions.join(" OR "))
  }
}

///|
fn check_change(
  change : Change,
  table_name : String,
  table : Table,
  location : Finding,
  tables : Map[String, Table?],
  changed : Map[String, Int32],
) -> Array[Finding] {
  let column = match change {
    DropIndex(name) =>
      return [check_drop_index(name, table_name, table, tables, location)]
    ForeignKey(fk) =>
      return [
        check_foreign_key(fk, table_name, table, location, tables, changed),
      ]
    Unique(columns, _) =>
      return [check_unique(columns, table_name, table, location)]
    DropTable =>
      return [
        {
          ..location,
          rule: RemoveTable,
          detail: "表 \{table_name} 及其数据将被删除。请核对应用引用、外键依赖、数据保留要求及恢复方案。",
        },
      ]
    TruncateTable =>
      return [
        {
          ..location,
          rule: EmptyTable,
          detail: "表 " +
          table_name +
          " 的全部数据将被清空，表定义保留。请核对外键依赖、数据恢复方案及自增序列重置的影响（如适用）。",
        },
      ]
    Modify(column, _) | DropColumn(column) | RenameColumn(column, _) => column
  }
  let field = table_name + "." + column
  guard table.columns.get(column.to_lower()) is Some(before) else {
    return [{ ..location, detail: "基线中缺少字段 " + field + "。", }]
  }
  if change is RenameColumn(_, target) {
    if table.columns.contains(target.to_lower()) {
      return [
        {
          ..location,
          detail: "目标列名 " +
          target +
          " 已存在或与原名仅大小写不同，请人工复核。",
        },
      ]
    }
    return [
      {
        ..location,
        rule: ReviewColumnRename,
        detail: field +
        " 将重命名为 " +
        target +
        "。请核对应用 SQL、MyBatis 映射、视图和存储程序中的旧列名。",
      },
    ]
  }
  if change is Modify(_, after) {
    if after.primary_key {
      return [
        {
          ..location,
          detail: field +
          " 的 MODIFY 子句显式声明主键，请人工复核。",
        },
      ]
    }
    let findings = []
    let table_sql = quoted_identifier(table_name)
    let column_sql = quoted_identifier(column)
    if before.varchar_length is Some(old_size) &&
      after.varchar_length is Some(new_size) &&
      new_size < old_size &&
      (before.nullable || !after.nullable) &&
      before.definition == after.definition {
      findings.push({
        ..location,
        rule: ShrinkVarchar,
        detail: field +
        " 从 VARCHAR(\{old_size}) 缩短为 VARCHAR(\{new_size})。请核对超过新字符上限的历史数据。",
        query: Some(
          "SELECT COUNT(*) AS over_limit_count\nFROM \{table_sql}\nWHERE CHAR_LENGTH(\{column_sql}) > \{new_size};",
        ),
      })
    } else if before.integer is Some(source) &&
      after.integer is Some(target) &&
      before.definition == after.definition &&
      // A retained PRIMARY KEY implies NOT NULL even when MODIFY omits it.
      (
        before.nullable ||
        !after.nullable ||
        (before.primary_key && after.implicit_nullability)
      ) &&
      integer_overflow_condition(source, target, column_sql) is Some(condition) {
      findings.push({
        ..location,
        rule: NarrowInteger,
        detail: field +
        " 从 \{source.name} 改为 \{target.name}。请核对超出目标范围 [\{target.lower}, \{target.upper}] 的历史数据。",
        query: Some(
          "SELECT COUNT(*) AS out_of_range_count\nFROM \{table_sql}\nWHERE \{condition};",
        ),
      })
    } else if before.decimal is Some(source) &&
      after.decimal is Some(target) &&
      before.definition == after.definition &&
      (before.nullable || !after.nullable) &&
      decimal_check(source, target, table_sql, column_sql)
      is Some((risk, query)) {
      findings.push({
        ..location,
        rule: NarrowDecimal,
        detail: field +
        " 从 DECIMAL(\{source.precision},\{source.scale}) 改为 DECIMAL(\{target.precision},\{target.scale})。请核对\{risk}。",
        query: Some(query),
      })
    } else if before.decimal != after.decimal ||
      before.integer != after.integer ||
      before.definition != after.definition ||
      before.varchar_length != after.varchar_length {
      return [
        {
          ..location,
          detail: field + " 的列定义包含空值约束以外的变化。",
        },
      ]
    }
    if before.nullable && !after.nullable {
      findings.push({
        ..location,
        rule: RequireNotNull,
        detail: field +
        " 改为 NOT NULL。请核对历史数据中的空值。",
        query: Some(
          "SELECT COUNT(*) AS null_count\nFROM \{table_sql}\nWHERE \{column_sql} IS NULL;",
        ),
      })
    }
    findings
  } else {
    [
      {
        ..location,
        rule: RemoveColumn,
        detail: field +
        " 将被删除。请核对 Java 实体、MyBatis XML 和其他读写方。",
      },
    ]
  }
}

///|
fn alter_conflict(
  table : Table,
  table_name : String,
  changes : Array[(Int32, Change)],
) -> (Int32, String)? {
  let used_columns : Map[String, Unit] = Map([])
  let constraints : Map[String, Unit] = Map([])
  let index_names : Map[String, Unit] = Map([])
  for entry in changes {
    let (line, change) = entry
    let columns = match change {
      ForeignKey(fk) => {
        if fk.name is Some(name) {
          let key = name.to_lower()
          if constraints.contains(key) {
            return Some(
              (line, "多个子句使用同名外键约束 " + name + "。"),
            )
          }
          constraints[key] = ()
        }
        if fk.parent.to_lower() == table_name.to_lower() {
          return Some((line, "复合变更包含自引用外键。"))
        }
        fk.columns
      }
      DropIndex(name) => {
        let key = name.to_lower()
        if index_names.contains(key) {
          return Some((line, "多个子句使用同名索引 " + name + "。"))
        }
        index_names[key] = ()
        guard table.indexes.get(key) is Some(Some(index)) else {
          return Some((line, "缺少可靠的索引定义 " + name + "。"))
        }
        index.columns
      }
      Unique(columns, name) => {
        if name is Some(index_name) {
          let key = index_name.to_lower()
          if index_names.contains(key) {
            return Some(
              (line, "多个子句使用同名索引 " + index_name + "。"),
            )
          }
          index_names[key] = ()
        }
        columns
      }
      RenameColumn(source, target) => [source, target]
      Modify(column, _) | DropColumn(column) => [column]
      DropTable | TruncateTable => []
    }
    for column in columns {
      let key = column.to_lower()
      if used_columns.contains(key) {
        return Some((line, "多个子句涉及同一字段 " + column + "。"))
      }
      used_columns[key] = ()
    }
  }
  None
}

///|
fn check_statement(
  changes : Array[(Int32, Change)],
  table_name : String,
  table : Table,
  location : Finding,
  tables : Map[String, Table?],
  changed : Map[String, Int32],
) -> Array[Finding] {
  let combined = changes.length() > 1
  if combined &&
    alter_conflict(table, table_name, changes) is Some((line, reason)) {
    return [
      { ..location, line, detail: "复合变更需人工复核。" + reason, },
    ]
  }
  let findings = []
  for entry in changes {
    let (line, change) = entry
    for
      finding in check_change(
        change,
        table_name,
        table,
        { ..location, line, },
        tables,
        changed,
      ) {
      if combined && finding.rule == Unanalyzed {
        return [
          {
            ..finding,
            detail: "复合变更需人工复核。" + finding.detail,
          },
        ]
      }
      findings.push(finding)
    }
  }
  findings
}

///|
fn collect_findings(
  schema : Array[Array[Token]],
  migration : Array[Array[Token]],
  schema_path : String,
  migration_path : String,
) -> Array[Finding] {
  let findings = []
  let tables : Map[String, Table?] = Map([])
  // Preserve table-name case because MySQL accepts case-sensitive table names.
  // Track invalidation case-insensitively to stay conservative across servers.
  let changed : Map[String, Int32] = Map([])
  let mut unknown_change = None
  for statement in schema {
    let location = {
      path: schema_path,
      line: statement[0].line,
      rule: Unanalyzed,
      detail: "",
      query: None,
    }
    match parse_table(statement[:]) {
      Some((name, table)) =>
        if tables.contains(name) || table is None {
          findings.push({
            ..location,
            detail: "无法读取可靠的表定义 " + name + "。",
          })
          tables[name] = None
        } else {
          tables[name] = table
        }
      None => {
        findings.push({
          ..location,
          detail: "基线包含未支持的语句。",
        })
        if unknown_change is None {
          unknown_change = Some((schema_path, location.line))
        }
      }
    }
  }
  for statement in migration {
    let tokens = statement[:]
    let location = {
      path: migration_path,
      line: statement[0].line,
      rule: Unanalyzed,
      detail: "",
      query: None,
    }
    if parse_migration_changes(tokens) is Some((name, changes)) {
      let key = name.to_lower()
      if unknown_change is Some((path, line)) {
        findings.push({
          ..location,
          detail: "\{name} 的基线需人工复核（\{path}:\{line} 的语句影响未知）。",
        })
      } else if changed.get(key) is Some(line) {
        findings.push({
          ..location,
          detail: "\{name} 已在第 \{line} 行发生前序变更，请人工复核。",
        })
      } else if tables.get(name) is Some(Some(table)) {
        for
          finding in check_statement(
            changes, name, table, location, tables, changed,
          ) {
          findings.push(finding)
        }
      } else {
        findings.push({
          ..location,
          detail: "缺少 \{name} 的可靠表结构。",
        })
      }
      if !changed.contains(key) {
        changed[key] = location.line
      }
      continue
    }
    if keyword(tokens, 0, "ALTER") && keyword(tokens, 1, "TABLE") {
      if identifier(tokens, 2) is Some(name) && !symbol(tokens, 3, ".") {
        let key = name.to_lower()
        let clauses = split_items(tokens[3:])
        // Ordinary ADD operations affect only the named table. Other unsupported
        // clauses may also rename a table or change the meaning of later statements.
        if clauses.length() == 1 &&
          keyword(clauses[0], 0, "ADD") &&
          !clauses[0]
          .iter()
          .any(token => {
            token.kind == ExecutableComment || token.is_word("RENAME")
          }) {
          findings.push({
            ..location,
            detail: "\{name} 的 ADD 子句超出支持范围。",
          })
          if !changed.contains(key) {
            changed[key] = location.line
          }
          continue
        }
      }
    }
    findings.push({
      ..location,
      detail: "语句超出支持范围，请人工复核。",
    })
    if unknown_change is None {
      unknown_change = Some((migration_path, location.line))
    }
  }
  findings
}

///|
/// A review report and whether it contains items requiring human review.
pub struct ReviewResult {
  markdown : String
  has_findings : Bool
}

///|
/// Generate the Markdown review report for a baseline and an ordered migration.
pub fn review(
  schema : String,
  migration : String,
  schema_path~ : String,
  migration_path~ : String,
) -> String raise ScanError {
  review_result(schema, migration, schema_path~, migration_path~).markdown
}

///|
/// Review SQL and expose whether the report contains a finding.
pub fn review_result(
  schema : String,
  migration : String,
  schema_path~ : String,
  migration_path~ : String,
) -> ReviewResult raise ScanError {
  let findings = analyze_sql(schema, migration, schema_path, migration_path)
  { markdown: render_report(findings), has_findings: !findings.is_empty(), }
}

///|
/// A JSON report and whether it contains items requiring human review.
pub struct JsonReviewResult {
  report : Json
  has_findings : Bool
}

///|
/// Review SQL and return the versioned machine-readable report.
pub fn review_json_result(
  schema : String,
  migration : String,
  schema_path~ : String,
  migration_path~ : String,
) -> JsonReviewResult raise ScanError {
  let findings = analyze_sql(schema, migration, schema_path, migration_path)
  { report: render_json_report(findings), has_findings: !findings.is_empty(), }
}

///|
fn analyze_sql(
  schema : String,
  migration : String,
  schema_path : String,
  migration_path : String,
) -> Array[Finding] raise ScanError {
  collect_findings(
    scan(schema, schema_path),
    scan(migration, migration_path),
    schema_path,
    migration_path,
  )
}
