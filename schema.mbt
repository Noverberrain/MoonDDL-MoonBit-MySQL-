///|
priv struct Column {
  nullable : Bool
  primary_key : Bool
  implicit_nullability : Bool
  varchar_length : Int32?
  integer : IntegerType?
  decimal : DecimalType?
  definition : Array[String]
}

///|
priv struct Table {
  columns : Map[String, Column]
  indexes : Map[String, SecondaryIndex?]
  references : Array[ForeignReference]
}

///|
fn keyword(tokens : ArrayView[Token], index : Int32, value : String) -> Bool {
  match tokens.get(index) {
    Some(token) => token.is_word(value)
    None => false
  }
}

///|
fn symbol(tokens : ArrayView[Token], index : Int32, value : String) -> Bool {
  match tokens.get(index) {
    Some(token) => token.is_symbol(value)
    None => false
  }
}

///|
fn identifier(tokens : ArrayView[Token], index : Int32) -> String? {
  guard tokens.get(index) is Some(token) else { return None }
  guard token.kind == Word || token.kind == Identifier else { return None }
  guard !token.text.is_empty() && token.text.iter().all(c => c.to_int() >= 32) else {
    return None
  }
  Some(token.text)
}

///|
fn split_items(tokens : ArrayView[Token]) -> Array[ArrayView[Token]] {
  let items = []
  let mut depth = 0
  let mut start = 0
  for i, token in tokens {
    if token.is_symbol("(") {
      depth += 1
    }
    if token.is_symbol(")") {
      depth -= 1
    }
    if token.is_symbol(",") && depth == 0 {
      items.push(tokens[start:i])
      start = i + 1
    }
  }
  items.push(tokens[start:])
  items
}

///|
fn closing_paren(tokens : ArrayView[Token], opening : Int32) -> Int32? {
  guard symbol(tokens, opening, "(") else { return None }
  let mut depth = 0
  for offset, token in tokens[opening:] {
    if token.is_symbol("(") {
      depth += 1
    }
    if token.is_symbol(")") {
      depth -= 1
      if depth == 0 {
        return Some(opening + offset)
      }
    }
  }
  None
}

///|
#derive(Eq)
priv struct IntegerType {
  name : String
  bits : Int32
  unsigned : Bool
  lower : String
  upper : String
}

///|
/// Keep exact decimal SQL literals, including values beyond Int64.
fn integer_type(tokens : ArrayView[Token]) -> IntegerType? {
  let name = if keyword(tokens, 0, "INTEGER") {
    "INT"
  } else {
    tokens[0].text.to_upper()
  }
  let (bits, lower, upper, unsigned_upper) = match name {
    "TINYINT" => (8, "-128", "127", "255")
    "SMALLINT" => (16, "-32768", "32767", "65535")
    "MEDIUMINT" => (24, "-8388608", "8388607", "16777215")
    "INT" => (32, "-2147483648", "2147483647", "4294967295")
    "BIGINT" =>
      (
        64, "-9223372036854775808", "9223372036854775807", "18446744073709551615",
      )
    _ => return None
  }
  // Display widths and ZEROFILL require separate parsing (ZEROFILL implies UNSIGNED).
  if symbol(tokens, 1, "(") || tokens.iter().any(t => t.is_word("ZEROFILL")) {
    return None
  }
  let unsigned = keyword(tokens, 1, "UNSIGNED")
  if unsigned {
    Some({
      name: name + " UNSIGNED",
      bits,
      unsigned,
      lower: "0",
      upper: unsigned_upper,
    })
  } else {
    Some({ name, bits, unsigned, lower, upper, })
  }
}

///|
fn varchar_size(tokens : ArrayView[Token]) -> Int32? {
  guard symbol(tokens, 1, "(") && symbol(tokens, 3, ")") else { return None }
  size_literal(tokens, 2, 65535)
}

///|
fn size_literal(
  tokens : ArrayView[Token],
  index : Int32,
  limit : Int32,
) -> Int32? {
  guard tokens.get(index) is Some(token) && token.kind == Word else {
    return None
  }
  let mut size = 0
  for digit in token.text {
    if digit < '0' || digit > '9' {
      return None
    }
    size = size * 10 + (digit.to_int() - '0'.to_int())
    if size > limit {
      return None
    }
  }
  Some(size)
}

///|
fn column_definition(tokens : ArrayView[Token]) -> Column? {
  guard tokens.get(0) is Some(first) else { return None }
  guard first.kind == Word else { return None }
  let varchar_length = if first.is_word("VARCHAR") {
    guard varchar_size(tokens) is Some(size) else { return None }
    Some(size)
  } else {
    None
  }
  let integer = integer_type(tokens)
  let (decimal, type_end) = if first.is_word("DECIMAL") ||
    first.is_word("NUMERIC") ||
    first.is_word("DEC") {
    guard decimal_type(tokens) is Some((spec, end)) else { return None }
    (Some(spec), end)
  } else {
    (None, 0)
  }
  let definition = []
  let mut nullable = true
  let mut primary_key = false
  let mut seen_nullability = false
  let mut default_null = false
  let mut depth = 0
  // Compare numeric types independently of the remaining attributes.
  let mut i = if integer is Some(_) {
    if keyword(tokens, 1, "SIGNED") || keyword(tokens, 1, "UNSIGNED") {
      2
    } else {
      1
    }
  } else {
    type_end
  }
  while i < tokens.length() {
    let token = tokens[i]
    if token.kind == ExecutableComment {
      return None
    }
    if token.is_symbol("(") {
      depth += 1
    }
    if token.is_symbol(")") {
      depth -= 1
    }
    if depth == 0 {
      if keyword(tokens, i, "NOT") && keyword(tokens, i + 1, "NULL") {
        if seen_nullability {
          return None
        }
        nullable = false
        seen_nullability = true
        i += 2
        continue
      }
      if keyword(tokens, i, "DEFAULT") && keyword(tokens, i + 1, "NULL") {
        if default_null {
          return None
        }
        default_null = true
        i += 2
        continue
      }
      if keyword(tokens, i, "NULL") {
        if seen_nullability {
          return None
        }
        seen_nullability = true
        i += 1
        continue
      }
      if keyword(tokens, i, "PRIMARY") && keyword(tokens, i + 1, "KEY") {
        if primary_key {
          return None
        }
        primary_key = true
        i += 2
        continue
      }
    }
    let signature = match token.kind {
      Word => "word " + token.text.to_upper()
      Identifier => "identifier " + token.text
      Quoted => "quoted " + token.text
      _ => token.text
    }
    // Compare the declared VARCHAR width separately from other attributes.
    if varchar_length is None || i != 2 {
      definition.push(signature)
    }
    i += 1
  }
  if primary_key {
    nullable = false
  }
  if default_null && !nullable {
    return None
  }
  Some({
    nullable,
    primary_key,
    implicit_nullability: !seen_nullability && !default_null,
    varchar_length,
    integer,
    decimal,
    definition,
  })
}

///|
fn parse_table(tokens : ArrayView[Token]) -> (String, Table?)? {
  guard keyword(tokens, 0, "CREATE") && keyword(tokens, 1, "TABLE") else {
    return None
  }
  let name_index = if keyword(tokens, 2, "IF") &&
    keyword(tokens, 3, "NOT") &&
    keyword(tokens, 4, "EXISTS") {
    5
  } else {
    2
  }
  guard identifier(tokens, name_index) is Some(name) else { return None }
  let invalid = Some((name, None))
  if tokens.iter().any(token => token.kind == ExecutableComment) {
    return invalid
  }
  guard closing_paren(tokens, name_index + 1) is Some(close) else {
    return invalid
  }
  for token in tokens[close + 1:] {
    if token.is_word("SELECT") || token.is_word("AS") {
      return invalid
    }
  }
  let columns = Map([])
  let primary = []
  let indexes : Map[String, SecondaryIndex?] = Map([])
  let references = []
  for item in split_items(tokens[name_index + 2:close]) {
    let constraint = if keyword(item, 0, "CONSTRAINT") {
      if keyword(item, 1, "PRIMARY") ||
        keyword(item, 1, "UNIQUE") ||
        keyword(item, 1, "FOREIGN") ||
        keyword(item, 1, "CHECK") {
        1
      } else {
        2
      }
    } else {
      0
    }
    if keyword(item, constraint, "PRIMARY") {
      guard keyword(item, constraint + 1, "KEY") else { return invalid }
      let mut opening = constraint + 2
      if keyword(item, opening, "USING") {
        opening += 2
      }
      guard closing_paren(item, opening) is Some(end) else { return invalid }
      for key in split_items(item[opening + 1:end]) {
        guard identifier(key, 0) is Some(column) else { return invalid }
        primary.push(column.to_lower())
      }
    } else if constraint > 0 ||
      keyword(item, 0, "KEY") ||
      keyword(item, 0, "INDEX") ||
      keyword(item, 0, "UNIQUE") ||
      keyword(item, 0, "FOREIGN") ||
      keyword(item, 0, "CHECK") ||
      keyword(item, 0, "FULLTEXT") ||
      keyword(item, 0, "SPATIAL") {
      if keyword(item, constraint, "FOREIGN") {
        if parse_foreign_key(item) is Some(fk) {
          references.push(fk)
        }
      } else {
        record_index(item[constraint:], indexes)
      }
      continue
    } else {
      guard identifier(item, 0) is Some(column) else { return invalid }
      guard column_definition(item[1:]) is Some(def) else { return invalid }
      let key = column.to_lower()
      if columns.contains(key) {
        return invalid
      }
      columns[key] = def
    }
  }
  for key in primary {
    guard columns.get(key) is Some(column) else { return invalid }
    columns[key] = { ..column, nullable: false, primary_key: true, }
  }
  if columns.is_empty() {
    return invalid
  }
  Some((name, Some({ columns, indexes, references, })))
}
