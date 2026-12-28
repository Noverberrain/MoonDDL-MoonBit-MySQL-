///|
pub struct HtmlReviewResult {
  html : String
  has_findings : Bool
}

///|
/// Generate a standalone HTML report without loading external resources.
pub fn review_html_result(
  schema : String,
  migration : String,
  schema_path~ : String,
  migration_path~ : String,
) -> HtmlReviewResult raise ScanError {
  let findings = analyze_sql(schema, migration, schema_path, migration_path)
  {
    html: render_html(findings, schema_path, migration_path),
    has_findings: !findings.is_empty(),
  }
}

///|
// Dynamic strings appear only in text nodes, never in JavaScript or CSS.
fn html_text(s : String) -> String {
  s
  .replace_all(old="&", new="&amp;")
  .replace_all(old="<", new="&lt;")
  .replace_all(old=">", new="&gt;")
}

///|
fn FindingRule::title(self : FindingRule) -> String {
  match self {
    Unanalyzed => "未分析 · 需人工复核"
    AddUnique => "新增唯一索引"
    RequireNotNull => "设为非空"
    RemoveColumn => "删除字段"
    RemoveTable => "删除表"
    EmptyTable => "清空表数据"
    ReviewColumnRename => "重命名字段"
    ShrinkVarchar => "缩短 VARCHAR 长度"
    NarrowInteger => "缩小整数范围"
    NarrowDecimal => "缩减 DECIMAL 精度或小数位"
    AddForeignKey => "新增外键约束"
    RemoveIndex | RemoveForeignKeyIndex => "删除普通索引"
    RemoveUniqueIndex => "删除唯一索引"
  }
}

///|
fn render_html(
  findings : Array[Finding],
  schema_path : String,
  migration_path : String,
) -> String {
  let counts = count_findings(findings)
  let total = findings.length()
  let levels : Array[(RiskLevel, Int32)] = [
    (High, counts.high),
    (Medium, counts.medium),
    (Low, counts.low),
    (Unknown, counts.unknown),
  ]
  let out = StringBuilder()
  out.write_string(
    (
      $|<!doctype html>
      $|<html lang="zh-CN"><head><meta charset="utf-8">
      $|<meta name="viewport" content="width=device-width, initial-scale=1">
      $|<title>MoonDDL · 迁移风险报告 · \{html_text(migration_path)}</title>
      $|<style>\{report_css()}</style></head><body>
      $|<header><div class="wrap">
      $|<div class="brand"><svg width="30" height="30" viewBox="0 0 32 32" aria-hidden="true"><path fill="#85efd4" d="M26 21A14 14 0 1 1 11 3 13 13 0 0 0 26 21"/><path fill="#fff" d="M22 0Q22 8 30 9Q22 10 22 18Q21 10 14 9Q21 8 22 0"/></svg>MoonDDL<span>MySQL / DDL</span>
      $|<button id="print" class="interactive">打印报告</button></div>
      $|<div class="intro"><div><h1>迁移风险报告</h1>
      $|<div class="files"><div>迁移文件</div><code>\{html_text(migration_path)}</code><div>结构基线</div><code>\{html_text(schema_path)}</code></div></div>
      $|<div class="total"><strong>\{total}</strong> 项发现<div>待核查 \{total - counts.unknown} 项　·　未分析 \{counts.unknown} 项</div></div></div>
      $|</div></header><main class="wrap">
      $|<section aria-label="风险分布" class="panel"><div class="bar" aria-hidden="true">
    ),
  )
  for entry in levels {
    let (level, count) = entry
    if count > 0 {
      out.write_string(
        "<i class=\"\{level.key()}\" style=\"flex:\{count}\"></i>",
      )
    }
  }
  out.write_string(
    (
      $|</div><div class="filters" role="group" aria-label="按风险等级筛选">
      $|<button data-filter="all" aria-pressed="true">全部 <b>\{total}</b></button>
    ),
  )
  for entry in levels {
    let (level, count) = entry
    out.write_string(
      (
        $|<button class="\{level.key()}" data-filter="\{level.key()}" aria-pressed="false"><i></i>\{level.label()} <b>\{count}</b></button>
      ),
    )
  }
  out.write_string(
    (
      $|</div></section><div class="tools"><h2>核查明细 <small id="shown" aria-live="polite">\{total} 项</small></h2>
      $|<input class="interactive" type="search" aria-label="搜索核查项" placeholder="搜索规则、表名或字段"></div>
      $|<p class="note">静态预检未执行 SQL。风险等级仅供安排审查顺序，未分析项需人工复核。</p>
    ),
  )
  if findings.is_empty() {
    out.write_string(
      "<p class=\"empty\">当前输入未发现待核查或未分析项。</p>",
    )
  } else {
    out.write_string(
      "<p hidden id=\"empty\" class=\"empty\">没有匹配项。<button id=\"reset\">清除筛选</button></p>",
    )
  }
  for item in findings {
    let risk = item.rule.risk()
    out.write_string(
      (
        $|<article class="\{risk.key()}" data-risk="\{risk.key()}">
        $|<div class="line"><span class="badge">\{risk.label()}</span><h3>\{item.rule.title()}</h3>
        $|<code class="rule">\{item.rule.code()}</code><code class="source">\{html_text(item.path)}:\{item.line}</code></div>
        $|<p>\{html_text(item.detail)}</p>
      ),
    )
    if item.query is Some(query) {
      out.write_string(
        (
          $|<details><summary>预检 SQL</summary><div class="sql"><button class="copy interactive">复制 SQL</button><pre><code>\{html_text(query)}</code></pre></div></details>
        ),
      )
    }
    out.write_string("</article>\n")
  }
  out.write_string(
    (
      $|<footer>MoonDDL　/　MySQL 迁移预检</footer></main>
      $|<script>\{report_script()}</script></body></html>
    ),
  )
  out.to_string()
}
