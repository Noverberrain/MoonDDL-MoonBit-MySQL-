///|
priv struct SecondaryIndex {
  unique : Bool
  columns : Array[String]
}

///|
// Do not infer generated names from the first column or a constraint symbol.
fn record_index(
  tokens : ArrayView[Token],
  indexes : Map[String, SecondaryIndex?],
) -> Unit {
  let unique = keyword(tokens, 0, "UNIQUE")
  let mut i = if unique { 1 } else { 0 }
  if keyword(tokens, i, "INDEX") || keyword(tokens, i, "KEY") {
    i += 1
  } else if !unique {
    return
  }
  guard identifier(tokens, i) is Some(name) else { return }
  let key = name.to_lower()
  let ambiguous = indexes.contains(key)
  indexes[key] = None
  guard !ambiguous &&
    key != "primary" &&
    parse_index_columns(tokens, i + 1) is Some(columns) else {
    return
  }
  indexes[key] = Some({ unique, columns, })
}

///|
fn index_starts_with(index : SecondaryIndex, fields : Array[String]) -> Bool {
  if fields.length() > index.columns.length() {
    return false
  }
  for i, field in fields {
    if index.columns[i].to_lower() != field.to_lower() {
      return false
    }
  }
  true
}

///|
fn check_drop_index(
  name : String,
  table_name : String,
  table : Table,
  tables : Map[String, Table?],
  location : Finding,
) -> Finding {
  guard table.indexes.get(name.to_lower()) is Some(Some(index)) &&
    index.columns.iter().all(c => table.columns.contains(c.to_lower())) else {
    return {
      ..location,
      detail: "基线中缺少可靠的索引定义 \{table_name}.\{name}，请核对索引名、类型和列。",
    }
  }
  let kind = if index.unique { "唯一索引" } else { "普通索引" }
  let fields = index.columns.join(", ")
  let mut detail = "将删除\{kind} \{table_name}.\{name} (\{fields})。"
  if index.unique {
    detail += "该索引不再保证唯一性，请确认是否允许重复写入，并核对其他唯一约束。"
  }
  let dependencies = []
  for child, entry in tables {
    guard entry is Some(def) else { continue }
    for fk in def.references {
      if (child == table_name && index_starts_with(index, fk.columns)) ||
        (fk.parent == table_name && index_starts_with(index, fk.targets)) {
        let label = match fk.name {
          Some(n) => n + " "
          None => ""
        }
        dependencies.push(
          label +
          child +
          " (" +
          fk.columns.join(", ") +
          ") → " +
          fk.parent +
          " (" +
          fk.targets.join(", ") +
          ")",
        )
      }
    }
  }
  if !dependencies.is_empty() {
    dependencies.sort()
    detail += "基线中可能依赖该索引的外键：" +
      dependencies.join("、") +
      "。"
  }
  detail += "请核对外键依赖及替代索引，并用 EXPLAIN 比较关键查询的执行计划，防止性能下降。"
  let rule : FindingRule = if index.unique {
    RemoveUniqueIndex
  } else if !dependencies.is_empty() {
    RemoveForeignKeyIndex
  } else {
    RemoveIndex
  }
  { ..location, rule, detail, }
}
