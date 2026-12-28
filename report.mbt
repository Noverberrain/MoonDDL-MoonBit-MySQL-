///|
fn escape_markdown(text : String) -> String {
  let escaped = StringBuilder()
  for c in text {
    match c {
      '\r' | '\n' => escaped.write_char(' ')
      '<' => escaped.write_string("&lt;")
      '>' => escaped.write_string("&gt;")
      '&' => escaped.write_string("&amp;")
      '\\' | '\u0060' | '*' | '_' | '[' | ']' | '|' => {
        escaped.write_char('\\')
        escaped.write_char(c)
      }
      _ => escaped.write_char(c)
    }
  }
  escaped.to_string()
}

///|
fn FindingRule::code(self : FindingRule) -> String {
  match self {
    Unanalyzed => "DDL000"
    AddUnique => "DDL001"
    RequireNotNull => "DDL002"
    RemoveColumn => "DDL003"
    RemoveTable => "DDL004"
    EmptyTable => "DDL005"
    ReviewColumnRename => "DDL006"
    ShrinkVarchar => "DDL007"
    NarrowInteger => "DDL008"
    NarrowDecimal => "DDL009"
    AddForeignKey => "DDL010"
    RemoveIndex | RemoveUniqueIndex | RemoveForeignKeyIndex => "DDL011"
  }
}

///|
priv enum RiskLevel {
  High
  Medium
  Low
  Unknown
}

///|
fn FindingRule::risk(self : FindingRule) -> RiskLevel {
  match self {
    RemoveColumn
    | RemoveTable
    | EmptyTable
    | ShrinkVarchar
    | NarrowInteger
    | NarrowDecimal
    | RemoveUniqueIndex => High
    AddUnique
    | RequireNotNull
    | ReviewColumnRename
    | AddForeignKey
    | RemoveForeignKeyIndex => Medium
    RemoveIndex => Low
    Unanalyzed => Unknown
  }
}

///|
fn RiskLevel::label(self : RiskLevel) -> String {
  match self {
    High => "高风险"
    Medium => "中风险"
    Low => "低风险"
    Unknown => "风险未知"
  }
}

///|
fn RiskLevel::key(self : RiskLevel) -> String {
  match self {
    High => "high"
    Medium => "medium"
    Low => "low"
    Unknown => "unknown"
  }
}

///|
fn render_report(findings : Array[Finding]) -> String {
  let counts = count_findings(findings)
  let verify = findings.length() - counts.unknown
  let output = StringBuilder()
  output.write_string(
    "# MoonDDL 迁移预检\n\n待核查 \{verify} 项，未分析 \{counts.unknown} 项。\n\n高风险 \{counts.high} 项，中风险 \{counts.medium} 项，低风险 \{counts.low} 项，风险未知 \{counts.unknown} 项。\n",
  )
  for finding in findings {
    let path = escape_markdown(finding.path)
    let detail = escape_markdown(finding.detail)
    let label = if finding.rule == Unanalyzed {
      "未分析"
    } else {
      "待核查"
    }
    let code = finding.rule.code()
    output.write_string(
      "\n### \{label} · \{path}:\{finding.line} · \{code}\n\n**\{finding.rule.risk().label()}** · \{detail}\n",
    )
    if finding.query is Some(query) {
      output.write_string(
        "\n\u0060\u0060\u0060sql\n\{query}\n\u0060\u0060\u0060\n",
      )
    }
  }
  output.to_string()
}

///|
priv struct RiskCounts {
  mut high : Int32
  mut medium : Int32
  mut low : Int32
  mut unknown : Int32
}

///|
fn count_findings(findings : Array[Finding]) -> RiskCounts {
  let counts : RiskCounts = { high: 0, medium: 0, low: 0, unknown: 0, }
  for finding in findings {
    match finding.rule.risk() {
      High => counts.high += 1
      Medium => counts.medium += 1
      Low => counts.low += 1
      Unknown => counts.unknown += 1
    }
  }
  counts
}

///|
fn render_json_report(findings : Array[Finding]) -> Json {
  let counts = count_findings(findings)
  let verify = findings.length() - counts.unknown
  Json::object({
    "schema_version": Json(1),
    "summary": Json::object({
      "needs_review": Json(verify),
      "unanalyzed": Json(counts.unknown),
    }),
    "risk_counts": Json::object({
      "high": Json(counts.high),
      "medium": Json(counts.medium),
      "low": Json(counts.low),
      "unknown": Json(counts.unknown),
    }),
    "findings": Json::array(
      findings.map(finding => {
        let status = if finding.rule == Unanalyzed {
          "unanalyzed"
        } else {
          "needs_review"
        }
        let query = match finding.query {
          Some(sql) => Json::string(sql)
          None => Json::null()
        }
        Json::object({
          "status": Json::string(status),
          "code": Json::string(finding.rule.code()),
          "risk_level": Json::string(finding.rule.risk().key()),
          "path": Json::string(finding.path),
          "line": Json(finding.line),
          "message": Json::string(finding.detail),
          "query": query,
        })
      }),
    ),
  })
}
