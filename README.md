# MoonDDL

MoonDDL 是一个用 MoonBit 编写的 MySQL 迁移预检 CLI。把迁移前的表结构和这次 PR 里的 SQL 交给它，就能得到一份 Markdown 报告，定位需要复核的变更，并提供可手动执行的只读查询。CLI 本身离线运行。

## 版本与验收

**最终验收使用 [v0.4.0](https://github.com/Noverberrain/MoonDDL-MoonBit-MySQL-/releases/tag/v0.4.0)**。请用 [v0.4.0 标签源码](https://github.com/Noverberrain/MoonDDL-MoonBit-MySQL-/tree/v0.4.0)、同版 Windows x64 发行包或 [Mooncakes 模块](https://mooncakes.io/docs/Noverberrain/moon-ddl) 复现。仓库根目录的 `MoonDDL-v0.4.0-最终验收说明.md` 列出了验收步骤、预期结果和校验值。

[初审版本 v0.3.1](https://github.com/Noverberrain/MoonDDL-MoonBit-MySQL-/releases/tag/v0.3.1) 保留原申报书对应的九项检查。v0.4.0 保留全部九项，新增外键预检（DDL010）、删除索引预检（DDL011）和风险分级。报告支持 Markdown 和 JSON。

## 第三方署名

MoonDDL 使用 [moonbitlang/core](https://github.com/moonbitlang/core) 和 moonbitlang/x（fs、sys）。Windows v0.4.0 构建使用的 core 版本为 `1.0.0-rc1+3c0520448`，x 版本为 `0.5.5`。随包保留以下上游署名。

> This product includes software developed at
> International Digital Economy Academy (https://www.idea.edu.cn/).

[第三方依赖清单](THIRD_PARTY_NOTICES.md) 列明来源、版本、用途与许可证。请随程序保留根目录的 [NOTICE](NOTICE)（core 上游完整声明）、[LICENSE](LICENSE) 以及 [core 许可证](licenses/moonbitlang-core-LICENSE) 和 [simdutf 许可文本](licenses/simdutf-LICENSE)。

## 快速开始

### Windows x64 二进制

从 [v0.4.0 发行页](https://github.com/Noverberrain/MoonDDL-MoonBit-MySQL-/releases/tag/v0.4.0) 下载压缩包和同名 .sha256 文件。核对 SHA-256 后，将 `MoonDDL-0.4.0-windows-x64.zip` 解压到任意目录，在 PowerShell 7 中进入解压后的目录。压缩包包含 `moon-ddl.exe`、README、许可证、第三方声明和订单样例。

```powershell
.\moon-ddl.exe --help
.\moon-ddl.exe check --schema examples/orders/schema.sql --migration examples/orders/add-unique.sql
```

示例报告应显示 **待核查 1 项，未分析 0 项**，并在迁移文件第 2 行给出 `DDL001` 和查重 SQL。可以对照[预期报告](examples/orders/expected-report.md)。将输出重定向到文件即可保存报告：

```powershell
.\moon-ddl.exe check --schema examples/orders/schema.sql --migration examples/orders/add-unique.sql > report.md
```

v0.4.0 支持十一项规则，新增外键预检、删除索引风险提示和风险等级。解压后可直接运行以下四个样例，无需安装 MoonBit 或 MySQL。

```powershell
.\moon-ddl.exe check --schema examples/orders/schema.sql --migration examples/orders/rename-column.sql
.\moon-ddl.exe check --schema examples/orders/schema.sql --migration examples/orders/shrink-required.sql
.\moon-ddl.exe check --schema examples/orders/schema.sql --migration examples/orders/narrow-integer.sql
.\moon-ddl.exe check --schema examples/orders/schema.sql --migration examples/orders/narrow-decimal.sql
```

第一个样例报告 `DDL006`，提示检查旧列名的引用。第二个样例在同一行给出 `DDL007` 和 `DDL002`，分别提供超长记录和空值的计数查询。第三个样例报告 `DDL008`，核查整数越界。第四个样例报告 `DDL009`，区分越界和仅发生舍入的记录。工具只生成 SQL，实际计数需要在数据库中执行查询获得。

### 从 Mooncakes 引用

在独立的 MoonBit 项目根目录运行 `moon add Noverberrain/moon-ddl@0.4.0`。在调用方的 `moon.pkg` 中加入以下导入项。

```moonbit
import {
  "Noverberrain/moon-ddl" @ddl,
}
```

在同一包的 `.mbt` 文件中加入以下测试，执行 `moon test --target native`。示例使用内存中的 SQL 字符串，两个路径参数用于标注报告来源。

```moonbit
test "review primary key narrowing" {
  let result = @ddl.review_result(
    "CREATE TABLE t(id BIGINT PRIMARY KEY);",
    "ALTER TABLE t MODIFY id INT;",
    schema_path="schema.sql",
    migration_path="migration.sql",
  )
  assert_true(result.has_findings)
  assert_true(result.markdown.contains("DDL008"))
  assert_true(result.markdown.contains("高风险"))
}
```

只需要 Markdown 文本时可调用 `@ddl.review`。需要结构化结果时可调用 `@ddl.review_json_result`，读取 `report` 和 `has_findings`。

### 从源码运行

Windows x64 实测使用 PowerShell 7、[MoonBit 工具链](https://www.moonbitlang.com/download/)（moon 0.1.20261126，moonc 1.0.0-rc1+3c0520448）、Visual Studio 2022 的“使用 C++ 的桌面开发”工作负载（MSVC 14.41、Windows SDK 10.0.22621.0）。运行已编译的 CLI 无需这些工具。

构建前确认 moon 在 PATH 中，MOON_HOME 指向本次使用的工具链根目录。以下命令在源码根目录执行。首次获取 moonbitlang/x 0.5.5 需联网，已有缓存时可跳过 moon update。

```powershell
if (-not $env:MOON_HOME) { $env:MOON_HOME = Split-Path (Split-Path (Get-Command moon).Source) }
moon version --all
moon update
moon check --target native --deny-warn
moon test --target native --deny-warn
moon build --release --target native --deny-warn cmd/moon-ddl
```

用源码直接运行示例：

```sh
moon run --target native cmd/moon-ddl -- check --schema examples/orders/schema.sql --migration examples/orders/add-unique.sql
```

需要编译独立程序时，执行 `moon build --release --target native cmd/moon-ddl`，以构建输出中的路径为准。

### 检查自己的迁移

准备两个 UTF-8 SQL 文件。`schema.sql` 包含**迁移前**的 `CREATE TABLE` 定义，`migration.sql` 包含本次 PR 待审查的语句。把命令中的样例路径替换为实际路径，路径含空格时用引号包起来。检查过程只读取文件，报告中的查询可以在测试库或预发布环境手动执行。

```text
moon-ddl check --schema schema.sql --migration migration.sql
```

默认模式下，只要成功生成报告就返回 `0`。CI 可以添加 `--fail-on-findings`，有「待核查」或「未分析」项时返回 `1`，报告仍完整写到 stdout。报告没有这两类项时返回 `0`。两种模式下，无效参数、文件读取失败或 SQL 无法可靠切分时都返回 `2`，诊断写到 stderr。

```sh
moon-ddl check --schema schema.sql --migration migration.sql --fail-on-findings > report.md
```

门禁根据静态报告判定是否需要人工复核。出现「待核查」时，可以运行报告中的 SQL 确认历史数据。

## JSON 报告

CI 和脚本可以通过 `--format json` 获取结构化报告。显式指定 `--format markdown` 可生成默认的 Markdown 报告。

```sh
moon-ddl check --schema schema.sql --migration migration.sql --format json > report.json
```

JSON 当前的 `schema_version` 为 `1`。`summary` 含 `needs_review` 和 `unanalyzed` 两个计数。`findings` 按发现顺序输出，每项包含 `status`、`code`、`risk_level`、`path`、从 1 开始的 `line`、`message` 和 `query`。状态值为 `needs_review` 或 `unanalyzed`，无需运行查询时 `query` 为 `null`。没有发现项时 `findings` 是空数组。JSON 同样支持 `--fail-on-findings`。Markdown 标题显示相同的规则编号，编号含义见下表。

## 风险等级

风险等级用于安排人工审查顺序。仅依据 SQL 和输入的表结构判断潜在影响，不代表已经发现脏数据或实际性能下降。

| Markdown | JSON `risk_level` | 规则和判断依据 |
| --- | --- | --- |
| 高风险 | `high` | DDL003–005 删除字段、删除表或清空数据，DDL007–009 缩减字段范围或精度，DDL011 删除唯一索引。优先核对数据损失、值变化和唯一性保障。 |
| 中风险 | `medium` | DDL001、DDL002、DDL010 新增约束，DDL006 重命名字段，DDL011 删除可能支撑外键的普通索引。核对已有数据及应用依赖。 |
| 低风险 | `low` | DDL011 删除普通索引且基线未识别到相关外键。仍需检查执行计划和基线遗漏的依赖。 |
| 风险未知 | `unknown` | DDL000 缺乏可靠分析结果，需人工复核。 |

删除唯一索引时，即使同时匹配外键依赖，仍标为高风险。每条核查项独立计数。例如 `shrink-required.sql` 会产生一条高风险的长度缩减和一条中风险的非空约束检查。

JSON 在原有字段上增加 `findings[].risk_level` 和顶层 `risk_counts`，保留 `schema_version: 1` 和原有 `summary`。使用严格字段白名单的脚本需允许新增字段。报告按原语句和子句顺序输出。启用 `--fail-on-findings` 后，低风险和风险未知也会触发退出码 1。

## 支持范围

v0.4.0 面向 MySQL 8.4 InnoDB 单库。`schema.sql` 放迁移前的 `CREATE TABLE` 定义，表名大小写与迁移文件保持一致。迁移文件使用 MySQL 默认的引号和反斜杠规则，以分号切分，`ALTER TABLE` 可以包含多个受支持的变更子句。

| 编号 | 迁移变更 | 输出 |
| --- | --- | --- |
| `DDL001` | `ALTER TABLE … ADD UNIQUE [INDEX/KEY]` 或 `CREATE UNIQUE INDEX … ON …`，单列或多列完整索引 | 按索引列组合分组查重，排除任一索引列为 `NULL` 的记录 |
| `DDL002` | `MODIFY [COLUMN]`，可空列改为 `NOT NULL` | 查询该列当前的空值数量 |
| `DDL003` | `ALTER TABLE … DROP [COLUMN]` | 列出被删字段，并提示核查 Java 实体、MyBatis XML 和其他读写方 |
| `DDL004` | `DROP TABLE [IF EXISTS]`，单张表 | 提示复核应用引用、外键依赖、数据保留要求及恢复方案 |
| `DDL005` | `TRUNCATE [TABLE]` | 提示清空表数据，复核外键依赖、恢复方案及自增序列重置的影响 |
| `DDL006` | `RENAME COLUMN old_name TO new_name` | 列出新旧列名，提示复核应用 SQL、MyBatis 映射、视图和存储程序 |
| `DDL007` | `MODIFY [COLUMN]` 缩短 `VARCHAR` | 统计字符数超过新上限的记录 |
| `DDL008` | `MODIFY [COLUMN]` 缩小整数取值范围或改变符号导致部分值越界 | 统计目标类型无法容纳的非空记录 |
| `DDL009` | `MODIFY [COLUMN]` 缩减 `DECIMAL` 整数位或小数位 | 分别统计越界和仅因舍入改变数值的记录 |
| `DDL010` | 新增单列或联合外键 | 统计外键各列均非空但找不到父记录的行 |
| `DDL011` | 删除具名普通索引或唯一索引 | 提示查询性能、唯一性和潜在外键依赖风险 |
| `DDL000` | 未分析 | 标出需要人工复核的位置和原因 |

超出上述规则的类型转换、排序规则变化或其他列属性变化转为人工复核。多表删除、跨库表名、临时表删除、前缀索引、表达式索引、带额外选项的建索引语句和缺少可靠基线的表或字段均显示为「未分析」。同一张表的前序变更可能改变结构或数据，后续对该表的检查转为人工复核。前序语句影响范围未知时，后续检查统一转为人工复核。

报告基于文件内容提出核查任务。查询结果取决于执行时数据库里的数据。CI 可以把报告追加到 `$GITHUB_STEP_SUMMARY`，供审查迁移 PR 时查看。

## 演示 · 唯一索引迁移

1. 执行快速开始命令，对照[预期报告](examples/orders/expected-report.md)，查看 `add-unique.sql` 第 2 行和查重 SQL。
2. 在专用测试库执行 `schema.sql` 和 `duplicates.sql`。运行报告里的查询，结果为 `PAY-1001` 共两条。执行 `add-unique.sql` 会得到 MySQL 错误 `1062`。
3. 把样例里第二笔订单的流水号改为 `PAY-1002`。再次执行查询应返回零行，此时重跑 `add-unique.sql` 应成功。两笔 `NULL` 订单仍保留。

[联合唯一索引样例](examples/orders/add-merchant-payment-unique.sql)按商户 ID 和支付流水号查重。不同商户可以使用相同流水号。[独立建索引样例](examples/orders/create-unique-index.sql)用 `CREATE UNIQUE INDEX` 表达同一约束，生成相同的查重 SQL。

也可以把迁移参数改为 `examples/orders/require-payment.sql`。报告会生成 `WHERE payment_no IS NULL` 的计数查询。已声明 `NOT NULL` 或由主键约束为非空的列没有空值核查项。

[删除列样例](examples/orders/drop-legacy-note.sql)会显示待删除字段及应用引用的复核提示。代码引用由开发者核对。

[删除整表样例](examples/orders/drop-orders.sql)会标出表名、行号和数据删除风险。后续针对该表的检查会转为人工复核。

[清空订单表样例](examples/orders/truncate-orders.sql)会提示数据清空风险。执行该迁移后，表仍可继续使用，旧订单数据已清空。

[重命名列样例](examples/orders/rename-column.sql)将 `legacy_note` 改名为 `order_note`。源列缺失、目标列名已占用、仅更改大小写或同一语句中其他子句引用新旧列名时，报告标为 `DDL000`。应用代码和数据库对象中的引用需要人工核对。

[缩短字段样例](examples/orders/shrink-varchar.sql)将订单备注从 `VARCHAR(255)` 缩短到 `VARCHAR(8)`。核查 SQL 使用 `CHAR_LENGTH` 统计超过 8 个字符的记录，中文按字符计数，恰好 8 个字符和 `NULL` 均排除。

[缩短并设为非空](examples/orders/shrink-required.sql)在同一个 `MODIFY` 中将可空列缩短为 `VARCHAR(8) NOT NULL`。同一位置会依次列出 `DDL007`（超长）和 `DDL002`（空值），请分别核查两项计数。缩短时同时放宽非空约束、修改排序规则或其他属性仍标为 `DDL000`。

## 主键整数缩减

[主键样例](examples/orders/narrow-primary-key.sql) 对订单表执行 `ALTER TABLE orders MODIFY id INT;`。在解压目录运行：

```powershell
.\moon-ddl.exe check --schema examples/orders/schema.sql --migration examples/orders/narrow-primary-key.sql
```

基线中 id 为 BIGINT 主键。保留主键时，即使省略 NOT NULL，报告仍给出 DDL008，查询小于 -2147483648 或大于 2147483647 的记录。适用于列内、表级和复合主键的整数列。显式指定 NULL、DEFAULT NULL 或同时移除 AUTO_INCREMENT 等属性会转为 DDL000。普通非空列不会自动继承此规则。

## 整数范围预检

`DDL008` 的[整数缩减样例](examples/orders/narrow-integer.sql)将订单表的 `merchant_id` 从 `BIGINT` 改为 `INT`。在仓库根目录运行以下命令。

```sh
moon run --target native cmd/moon-ddl -- check --schema examples/orders/schema.sql --migration examples/orders/narrow-integer.sql
```

报告生成以下只读查询，恰好等于上下界的值和 `NULL` 均不计入。如果同一子句还将可空列改为 `NOT NULL`，报告另列 `DDL002`。

```sql
SELECT COUNT(*) AS out_of_range_count
FROM `orders`
WHERE `merchant_id` < -2147483648 OR `merchant_id` > 2147483647;
```

支持 [MySQL 8.4 整数类型](https://dev.mysql.com/doc/refman/8.4/en/integer-types.html)中的 `TINYINT`、`SMALLINT`、`MEDIUMINT`、`INT`（含 `INTEGER`）和 `BIGINT`，区分有符号和无符号。只检查源类型可能越过的边界。例如 `INT` 改为 `BIGINT UNSIGNED` 只查负数。`INT(11)` 等显示宽度、`ZEROFILL`、纯扩容以及缩减时同时放宽非空约束或改变其他属性，仍按 `DDL000` 人工复核。

## DECIMAL 精度和小数位预检

`DDL009` 的[订单金额样例](examples/orders/narrow-decimal.sql)把 `amount` 从 `DECIMAL(9,4)` 改为 `DECIMAL(5,2)`。在仓库根目录运行以下命令。

```sh
moon run --target native cmd/moon-ddl -- check --schema examples/orders/schema.sql --migration examples/orders/narrow-decimal.sql
```

对于 `DECIMAL(M,D)`，整数部分最多占 `M-D` 位。报告按实际缩减的位数生成一条只读查询，只返回可能受影响的计数列。

| 计数列 | 统计范围 | 样例中的金额 |
| --- | --- | --- |
| `out_of_range_count` | 目标类型无法容纳，含舍入进位后越界 | `1000.0000`、`999.9950`、`-999.9950` |
| `rounded_count` | 能存入目标类型，但数值会改变 | `999.9949` 变为 `999.99`，`-1.2350` 变为 `-1.24` |

两项计数互不重叠，`999.9900` 和 `NULL` 均不计入。即使越界数为零，仍需确认业务能否接受舍入。若同时改为 `NOT NULL`，另列 `DDL002`。

支持 `DECIMAL`、`DEC` 和 `NUMERIC`，省略参数时按 `(10,0)` 处理，只写精度时小数位默认为 0。精度为 1 至 65，小数位为 0 至 30 且不能超过精度。跨类型转换、纯扩容、缩减时同时更改符号或其他属性、放宽非空约束仍按 `DDL000` 复核。参见 MySQL 8.4 的[定点数定义](https://dev.mysql.com/doc/refman/8.4/en/precision-math-decimal-characteristics.html)和[舍入规则](https://dev.mysql.com/doc/refman/8.4/en/precision-math-rounding.html)。

## 新增外键预检

在 Windows 解压目录中运行以下命令。

```powershell
.\moon-ddl.exe check --schema examples/foreign-key/schema.sql --migration examples/foreign-key/add-foreign-key.sql
```

样例按租户编号和客户编号一起匹配订单与客户。报告提供只读的 NOT EXISTS 查询，执行后得到孤立行数 orphan_count。任一外键列为 NULL 时跳过该行，多条订单引用同一个缺失客户时逐行计数。

支持单库 ALTER TABLE ADD [CONSTRAINT [名称]] FOREIGN KEY (...) REFERENCES 父表 (...)，可带 ON DELETE 或 ON UPDATE 的 CASCADE、RESTRICT、SET NULL、NO ACTION。请在基线中提供两张表的定义。单独添加自引用外键也可检查。缺失表或列、父表已经变更、列数不等、跨库引用和复合变更中的自引用外键均转为 DDL000。

计数为零只说明没有查到孤立行。仍需人工核对列类型、排序规则、父表唯一键、索引和引用动作是否符合约束要求。

## 删除索引预检

在 Windows 解压目录中运行以下命令，每个样例都以同一份原始表结构为基线。

```powershell
.\moon-ddl.exe check --schema examples/drop-index/schema.sql --migration examples/drop-index/foreign-key.sql
```

| 迁移文件 | 预检重点 |
| --- | --- |
| [ordinary.sql](examples/drop-index/ordinary.sql) | `DROP INDEX idx_status ON di_orders` 可能影响按状态查询的执行计划 |
| [unique.sql](examples/drop-index/unique.sql) | `ALTER TABLE di_orders DROP INDEX uq_payment` 将取消该索引对支付流水号的唯一性保证 |
| [foreign-key.sql](examples/drop-index/foreign-key.sql) | `ALTER TABLE di_orders DROP KEY idx_merchant` 可能影响外键 `fk_merchant`，应先核对替代索引 |

DDL011 读取 CREATE TABLE 中显式命名、由普通列组成的 KEY、INDEX 和 UNIQUE 索引。若基线中能识别的外键列或引用列按顺序匹配索引最左侧的列，报告列出可能相关的父子表和字段。依赖提示只依据输入的基线，无法覆盖缺失的表或迁移中新建的外键，也不会断言删除一定失败。请在测试环境核对最新表定义和替代索引，用 EXPLAIN 比较业务查询的执行计划。此规则只输出风险提示，不生成查询。

主键、匿名索引、前缀索引、表达式索引、含额外索引选项的定义，以及无法定位的索引均转入 DDL000。复合变更中，删除索引所涉及的列也参与冲突检查。

## 多子句迁移

[组合变更样例](examples/orders/combined-alter.sql)在一条 `ALTER TABLE` 中新增唯一索引、将另一列改为 `NOT NULL`、删除旧列。报告按子句顺序给出规则编号和各子句的起始行。

子句涉及同一列、使用相同的显式索引名、包含未支持的变更或缺少可靠基线时，整条语句标为「未分析」。工具检查显式的列和索引名冲突，生成列和外键等依赖仍需人工复核。

## 验证

```sh
moon check --target native --deny-warn
moon test --target native --deny-warn
```

测试和打包脚本使用 Python 3.9 及以上版本的标准库（实测 3.13.9）。命令行测试运行 `python tests/cli_integration.py`。数据库测试还需要 MySQL 8.4 服务及 mysql 客户端，实测版本为 8.4.13。

GitHub Actions 使用 MySQL 8.4 服务执行 `python tests/mysql_integration.py`。本地复跑时，先准备一个专用的 `moonddl_test` 库和拥有该库权限的测试账户。脚本会在该库创建和清理 `orders`、`fk_orders`、`fk_customers`、`di_orders` 和 `di_merchants` 表。

测试读取 `MYSQL_BIN`、`MYSQL_HOST`、`MYSQL_PORT`、`MYSQL_USER` 和 `MYSQL_PWD`。默认连接 `moonddl@127.0.0.1:3306`，可用 `MOONDDL_BIN` 指定已经编译的 CLI。测试从实际生成的 Markdown 报告提取查询，再与 MySQL 执行迁移的结果比对。

在隔离环境中准备好专用库和测试账号后，按实际情况修改以下变量。账号需能在该库建表、建索引、修改和删除表及读写样例数据。密码由测试环境注入 MYSQL_PWD，切勿提交凭据。不要在业务库执行。

```powershell
$env:MYSQL_BIN = (Get-Command mysql).Source
$env:MYSQL_HOST = '127.0.0.1'
$env:MYSQL_PORT = '3306'
$env:MYSQL_USER = 'moonddl'
$env:MOONDDL_BIN = (Resolve-Path '_build/native/release/build/cmd/moon-ddl/moon-ddl.exe').Path
python tests/mysql_integration.py
```

## Windows 发行包署名检查

在源码根目录中设置好 MOON_HOME，使用 Python 3.9+ 和 PowerShell 构建并核对发行包。压缩包包含程序、文档、订单样例和完整署名。打包前请将 dist 中的同名旧包和校验文件另存。若工具链附带的 core 原文与仓库不同，署名检查会停止打包。

```powershell
moon build --release --target native --deny-warn cmd/moon-ddl
python tools/package_windows.py
python tools/windows_notices.py dist/MoonDDL-0.4.0-windows-x64.zip --core "$env:MOON_HOME/lib/core"
Get-FileHash dist/MoonDDL-0.4.0-windows-x64.zip -Algorithm SHA256
Get-Content dist/MoonDDL-0.4.0-windows-x64.zip.sha256
```

升级工具链后，若上游 NOTICE 或 LICENSE 有变化，先核对对应版本，更新仓库中的原文和 README 署名，再重新打包。检查依据见 [Apache License 2.0 第 4 条](https://www.apache.org/licenses/LICENSE-2.0)。
