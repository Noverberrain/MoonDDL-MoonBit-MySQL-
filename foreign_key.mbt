///|
priv struct ForeignReference {
  name : String?
  columns : Array[String]
  parent : String
  targets : Array[String]
}

///|
fn parse_foreign_key(tokens : ArrayView[Token]) -> Change? {
  let mut i = 1
  let mut name = None
  if keyword(tokens, i, "CONSTRAINT") {
    i += 1
    if !keyword(tokens, i, "FOREIGN") {
      guard identifier(tokens, i) is Some(label) else { return None }
      name = Some(label)
      i += 1
    }
  }
  guard keyword(tokens, i, "FOREIGN") && keyword(tokens, i + 1, "KEY") else {
    return None
  }
  i += 2
  guard closing_paren(tokens, i) is Some(end_col) &&
    parse_index_columns(tokens[:end_col + 1], i) is Some(columns) &&
    keyword(tokens, end_col + 1, "REFERENCES") &&
    identifier(tokens, end_col + 2) is Some(parent) &&
    closing_paren(tokens, end_col + 3) is Some(end_ref) &&
    parse_index_columns(tokens[:end_ref + 1], end_col + 3) is Some(targets) &&
    columns.length() == targets.length() else {
    return None
  }
  // Referential actions do not change which existing rows are orphans.
  i = end_ref + 1
  let mut on_delete = false
  let mut on_update = false
  while i < tokens.length() {
    guard keyword(tokens, i, "ON") else { return None }
    if !on_delete && keyword(tokens, i + 1, "DELETE") {
      on_delete = true
    } else if !on_update && keyword(tokens, i + 1, "UPDATE") {
      on_update = true
    } else {
      return None
    }
    i += 2
    if keyword(tokens, i, "CASCADE") || keyword(tokens, i, "RESTRICT") {
      i += 1
    } else if (keyword(tokens, i, "SET") && keyword(tokens, i + 1, "NULL")) ||
      (keyword(tokens, i, "NO") && keyword(tokens, i + 1, "ACTION")) {
      i += 2
    } else {
      return None
    }
  }
  Some(ForeignKey({ name, columns, parent, targets, }))
}

///|
fn check_foreign_key(
  fk : ForeignReference,
  child : String,
  table : Table,
  location : Finding,
  tables : Map[String, Table?],
  changed : Map[String, Int32],
) -> Finding {
  if changed.get(fk.parent.to_lower()) is Some(line) {
    return {
      ..location,
      detail: "父表 \{fk.parent} 已在第 \{line} 行变更，请人工复核。",
    }
  }
  guard tables.get(fk.parent) is Some(Some(parent)) else {
    return {
      ..location,
      detail: "缺少父表 \{fk.parent} 的可靠表结构。",
    }
  }
  let present = []
  let matches = []
  for i, column in fk.columns {
    let target = fk.targets[i]
    if !table.columns.contains(column.to_lower()) {
      return {
        ..location,
        detail: "基线中缺少外键字段 \{child}.\{column}。",
      }
    }
    if !parent.columns.contains(target.to_lower()) {
      return {
        ..location,
        detail: "基线中缺少引用字段 \{fk.parent}.\{target}。",
      }
    }
    let source = "c." + quoted_identifier(column)
    present.push(source + " IS NOT NULL")
    matches.push("p." + quoted_identifier(target) + " = " + source)
  }
  let cols = fk.columns.join(", ")
  let refs = fk.targets.join(", ")
  {
    ..location,
    rule: AddForeignKey,
    detail: "\{child} (\{cols}) 新增外键引用 \{fk.parent} (\{refs})。请核对外键各列均非空但没有匹配父记录的行，并复核类型与索引。",
    query: Some(
      "SELECT COUNT(*) AS orphan_count\nFROM " +
      quoted_identifier(child) +
      " AS c\nWHERE " +
      present.join(" AND ") +
      "\n  AND NOT EXISTS (\n    SELECT 1 FROM " +
      quoted_identifier(fk.parent) +
      " AS p\n    WHERE " +
      matches.join(" AND ") +
      "\n  );",
    ),
  }
}
