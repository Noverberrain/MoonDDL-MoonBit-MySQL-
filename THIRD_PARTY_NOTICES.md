# MoonDDL v0.3.1 第三方依赖与署名

This product includes software developed at
International Digital Economy Academy (https://www.idea.edu.cn/).

本清单列出 Windows x64 发行构建所用的组件和随附许可。请同时保留 [NOTICE](NOTICE) 中的上游完整声明及第三方许可原文。

| 组件和来源 | 本次版本或来源标识 | 用途 | 许可文件 |
| --- | --- | --- | --- |
| [moonbitlang/core](https://github.com/moonbitlang/core) | 1.0.0-rc1+3c0520448 | 标准库、集合、JSON、UTF-8、环境参数 | Apache-2.0，[上游 LICENSE](licenses/moonbitlang-core-LICENSE) 和 [完整 NOTICE](NOTICE) |
| [moonbitlang/x](https://github.com/moonbitlang/x) | 0.5.5 | fs、sys 及其依赖，用于文件与系统操作 | [Apache-2.0](LICENSE) |
| [MoonBit Native Runtime](https://www.moonbitlang.com/download/) | 随 moonc 1.0.0-rc1+3c0520448 提供，lib/runtime | 原生程序运行时 | [Apache-2.0](LICENSE) |
| [simdutf](https://github.com/simdutf/simdutf) | 同版工具链 CREDITS.md 所列组件，未标独立版本号 | 工具链提供的可选 UTF 编解码加速组件，随包保留许可 | [MIT](licenses/simdutf-LICENSE) |

moonbitlang/x 的 fs 和 sys 源文件保留 Copyright 2025 International Digital Economy Academy。运行时 runtime.c 标注 Copyright 2026 International Digital Economy Academy。simdutf 的许可文本保留 Copyright 2021 The simdutf authors。

上游 core 所列的衍生代码及其许可见根目录 NOTICE。构建和测试所用的 Visual Studio、Python、MySQL 服务及客户端不随 Windows ZIP 分发。构建环境与核验方法见 [README](README.md)。
