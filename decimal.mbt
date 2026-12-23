///|
#derive(Eq)
priv struct DecimalType {
  precision : Int32
  scale : Int32
}

///|
/// Return the normalized type and the first token after it.
fn decimal_type(tokens : ArrayView[Token]) -> (DecimalType, Int32)? {
  if !symbol(tokens, 1, "(") {
    return Some(({ precision: 10, scale: 0, }, 1))
  }
  guard size_literal(tokens, 2, 65) is Some(precision) && precision > 0 else {
    return None
  }
  if symbol(tokens, 3, ")") {
    return Some(({ precision, scale: 0, }, 4))
  }
  guard symbol(tokens, 3, ",") &&
    size_literal(tokens, 4, 30) is Some(scale) &&
    scale <= precision &&
    symbol(tokens, 5, ")") else {
    return None
  }
  Some(({ precision, scale, }, 6))
}

///|
/// Use exact literals: rounding the source in SQL can itself overflow at 65 digits.
/// A carry can overflow even when the integer capacity stays unchanged.
fn decimal_check(
  source : DecimalType,
  target : DecimalType,
  table : String,
  column : String,
) -> (String, String)? {
  let old_digits = source.precision - source.scale
  let digits = target.precision - target.scale
  let scale = target.scale
  let rounds = scale < source.scale
  let overflow = digits < old_digits || (digits == old_digits && rounds)
  if !overflow && !rounds {
    return None
  }
  let counts = []
  let mut fits = ""
  if overflow {
    let limit = if rounds {
      let whole = if digits == 0 { "0" } else { "9".repeat(digits) }
      whole + "." + "9".repeat(scale) + "5"
    } else {
      "1" + "0".repeat(digits)
    }
    counts.push(
      "COUNT(CASE WHEN ABS(\{column}) >= \{limit} THEN 1 END) AS out_of_range_count",
    )
    fits = "ABS(\{column}) < \{limit} AND "
  }
  if rounds {
    counts.push(
      "COUNT(CASE WHEN \{fits}\{column} <> TRUNCATE(\{column}, \{scale}) THEN 1 END) AS rounded_count",
    )
  }
  let risk = if overflow && rounds {
    "越界记录（含舍入进位）和仅因舍入改变数值的记录"
  } else if overflow {
    "超出目标取值范围的记录"
  } else {
    "因舍入改变数值的记录"
  }
  Some((risk, "SELECT " + counts.join(",\n       ") + "\nFROM \{table};"))
}
