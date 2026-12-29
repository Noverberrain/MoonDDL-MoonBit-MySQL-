# MoonDDL v0.4.0 最终验收说明

**本次提交验收的版本为 v0.4.0。** MoonDDL 是用 MoonBit 编写的 MySQL 迁移预检工具。它对照迁移前的表结构分析变更，标出文件、行号和风险等级，并为可通过数据验证的风险生成只读 SQL。工具离线运行，由审查人员决定是否在目标环境执行查询。

## 一、验收版本与初审申报的关系

原申报书记录的是 [v0.3.1 初审版本](https://github.com/Noverberrain/MoonDDL-MoonBit-MySQL-/releases/tag/v0.3.1)，对应 DDL001 至 DDL009。原申报书、源码标签和发行包保留供追溯。本说明补充初审后的开发成果，**复现最终交付请使用下表中的 v0.4.0**。

| 验收入口 | 对应内容 |
| --- | --- |
| [GitHub 源码标签](https://github.com/Noverberrain/MoonDDL-MoonBit-MySQL-/tree/v0.4.0) | 发布提交 [b9b5eef](https://github.com/Noverberrain/MoonDDL-MoonBit-MySQL-/commit/b9b5eefe086a71371588acb46522163ec3c40d71)，可固定复现 |
| [Windows x64 发行页](https://github.com/Noverberrain/MoonDDL-MoonBit-MySQL-/releases/tag/v0.4.0) | [压缩包](https://github.com/Noverberrain/MoonDDL-MoonBit-MySQL-/releases/download/v0.4.0/MoonDDL-0.4.0-windows-x64.zip) 和 [SHA-256 文件](https://github.com/Noverberrain/MoonDDL-MoonBit-MySQL-/releases/download/v0.4.0/MoonDDL-0.4.0-windows-x64.zip.sha256) |
| [Mooncakes](https://mooncakes.io/docs/Noverberrain/moon-ddl) | `Noverberrain/moon-ddl@0.4.0`，可在独立项目中引用 |

初审的九项检查全部保留，覆盖唯一索引、非空约束、删除字段、删除表、清空表、重命名字段，以及 VARCHAR、整数和 DECIMAL 的范围或精度缩减。初审后新增了以下能力。

| 开发记录 | 可核查的变化 |
| --- | --- |
| [86dc891 新增外键](https://github.com/Noverberrain/MoonDDL-MoonBit-MySQL-/commit/86dc891) | DDL010 按列顺序匹配父子表。联合外键任一列为空时跳过该行，统计其余行中没有匹配父记录的行数。 |
| [ac8bd40 删除索引](https://github.com/Noverberrain/MoonDDL-MoonBit-MySQL-/commit/ac8bd40) | DDL011 区分普通索引与唯一索引，提示查询性能、唯一性及潜在外键依赖。 |
| [6780021 风险分级](https://github.com/Noverberrain/MoonDDL-MoonBit-MySQL-/commit/6780021) | Markdown 和 JSON 均显示高、中、低风险及汇总。DDL000 单独标为风险未知，交由人工复核。 |

v0.4.0 提供 Markdown 和 JSON 两种报告。开发分支的 HTML 报告不在本次验收范围内。

## 二、通过 Windows 发行包复现

下载两个附件，在下载目录使用 PowerShell 7 核对校验值。两者不符时停止解压。

```powershell
$zip = 'MoonDDL-0.4.0-windows-x64.zip'
$expected = ((Get-Content "$zip.sha256" -Raw) -split '\s+')[0]
if ((Get-FileHash $zip -Algorithm SHA256).Hash -ne $expected) { throw 'SHA-256 mismatch' }
Expand-Archive $zip -DestinationPath ./MoonDDL-0.4.0
Set-Location ./MoonDDL-0.4.0
```

发布包 SHA-256 为 `45a6cb2c85da9ac791b1131f64c995f0947bcb620a5366976a54c5ec9177ed2e`。

以下命令按顺序运行，无需安装 MySQL 或 MoonBit。

```powershell
.\moon-ddl.exe check --schema examples/orders/schema.sql --migration examples/orders/combined-alter.sql
.\moon-ddl.exe check --schema examples/foreign-key/schema.sql --migration examples/foreign-key/add-foreign-key.sql
.\moon-ddl.exe check --schema examples/drop-index/schema.sql --migration examples/drop-index/foreign-key.sql --format json --fail-on-findings
$LASTEXITCODE
```

| 案例 | 预期结果 |
| --- | --- |
| 订单表组合变更 | 第 2、3、4 行依次报告 DDL001、DDL002、DDL003。高风险 1 项，中风险 2 项，未分析 0 项。 |
| 新增联合外键 | DDL010，中风险。查询包含 `NOT EXISTS`，执行查询后可得到 `orphan_count`。 |
| 删除外键可能依赖的索引 | DDL011，`risk_level` 为 `medium`，提示复核 `fk_merchant`。开启门禁后退出码为 1，完整 JSON 仍会输出。 |

默认生成报告后返回 0。启用门禁后，存在待核查项或未分析项时返回 1。参数、文件读取或 SQL 切分错误返回 2。

## 三、从源码和 Mooncakes 复核

下载 [v0.4.0 源码](https://github.com/Noverberrain/MoonDDL-MoonBit-MySQL-/archive/refs/tags/v0.4.0.zip)，按[构建说明](https://github.com/Noverberrain/MoonDDL-MoonBit-MySQL-/blob/v0.4.0/README.md)准备 Native 工具链，在源码根目录运行以下命令。

```powershell
moon update
moon check --target native --deny-warn
moon test --target native --deny-warn
moon build --release --target native --deny-warn cmd/moon-ddl
python tests/cli_integration.py
```

在另一个 MoonBit 项目中运行 `moon add Noverberrain/moon-ddl@0.4.0`，在包的 `moon.pkg` 中导入 `"Noverberrain/moon-ddl" @ddl`。已用空缓存安装并调用 `review`、`review_result` 和 `review_json_result`，验证整数缩减、外键孤立记录查询生成、删除索引风险和空迁移。注册表包的 `moon.mod` 比发布标签多一项 GitHub 仓库地址，核心实现一致。

| v0.4.0 复核项目 | 实测结果 |
| --- | --- |
| MoonBit 单元测试 | 58 项通过 |
| 命令行集成测试 | 15 项通过 |
| MySQL 8.4.13 集成测试 | 18 项通过 |
| 发行包与源码构建对照 | 18 个样例的 JSON 结果一致，覆盖 11 项规则 |

前三项共 91 项测试。样例对照单独统计。可查阅 [GitHub Actions 第 26 次运行](https://github.com/Noverberrain/MoonDDL-MoonBit-MySQL-/actions/runs/52295231033) 和 [MySQL 测试脚本](https://github.com/Noverberrain/MoonDDL-MoonBit-MySQL-/blob/v0.4.0/tests/mysql_integration.py)。数据库复测仅使用专用的 `moonddl_test` 库，脚本会创建和清理测试表，请勿连接业务库。

## 四、开源许可与适用范围

项目采用 [Apache-2.0](https://github.com/Noverberrain/MoonDDL-MoonBit-MySQL-/blob/v0.4.0/LICENSE)。源码、Windows 包与 Mooncakes 包均包含完整的 [NOTICE](https://github.com/Noverberrain/MoonDDL-MoonBit-MySQL-/blob/v0.4.0/NOTICE)、[第三方依赖清单](https://github.com/Noverberrain/MoonDDL-MoonBit-MySQL-/blob/v0.4.0/THIRD_PARTY_NOTICES.md) 和 `licenses/` 下的 core、simdutf 许可原文。NOTICE 保留 International Digital Economy Academy 署名，已与构建所用 moonbitlang/core 上游文件逐字节核对。

工具面向 MySQL 8.4 InnoDB 单库，要求基线与迁移文件中的表名大小写一致。跨库引用、同一表的后续变更和不支持的子句需人工复核。风险等级用于安排审查顺序，无法据此断定迁移必定成功或预测锁表时长。
