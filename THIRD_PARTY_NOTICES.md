# 第三方内容与许可

本仓库整体按 MIT 分发（见 [`LICENSE`](LICENSE)）。`apt-de/references/` 下的规范基线是上游原文的本地副本，**按各自许可证分发，不适用 MIT**：

| 路径 | 上游来源 | 许可证 | 版权 |
|---|---|---|---|
| `apt-de/references/python.md` | PEP 8 – Style Guide for Python Code | Public domain | Python Software Foundation |
| `apt-de/references/java.md` | Google Java Style Guide | CC BY 3.0 Unported | Google LLC |
| `apt-de/references/javascript.md` | Airbnb JavaScript Style Guide | MIT | Airbnb |
| `apt-de/references/typescript.md` | Google TypeScript Style Guide | CC BY 3.0 Unported | Google LLC |
| `apt-de/references/cpp.md` | Google C++ Style Guide | CC BY 3.0 Unported | Google LLC |

每个文件头部保留来源 URL、获取日期与许可证；正文只去除 HTML 包装与非 http(s) 链接，条文未改动。CC BY 3.0 要求署名，再分发时请保留文件头与本清单；MIT 内容保留其原始许可证文本。`references/` 下其余文件见各文件头。

来源索引与抓取方式见 [`apt-de/references/README.md`](apt-de/references/README.md) 与 [`scripts/fetch-style-baselines.sh`](scripts/fetch-style-baselines.sh)。

> 2026-12-14：原随仓分发的 `reverse-engineer-anything/`（REA 配套技能，[morluto/rea](https://github.com/morluto/rea) `519547d`，MIT）已按用户裁定彻底移除；其目录、契约登记、安装链与门/测试引用一并删除，apt-ae 不再依赖 REA。
