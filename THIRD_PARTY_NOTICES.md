# 第三方内容与许可

本仓库整体按 MIT 分发（见 [`LICENSE`](LICENSE)）。`apt-devreviewer/references/` 下的规范基线是上游原文的本地副本，**按各自许可证分发，不适用 MIT**：

| 路径 | 上游来源 | 许可证 | 版权 |
|---|---|---|---|
| `apt-devreviewer/references/python.md` | PEP 8 – Style Guide for Python Code | Public domain | Python Software Foundation |
| `apt-devreviewer/references/java.md` | Google Java Style Guide | CC BY 3.0 Unported | Google LLC |
| `apt-devreviewer/references/javascript.md` | Airbnb JavaScript Style Guide | MIT | Airbnb |
| `apt-devreviewer/references/typescript.md` | Google TypeScript Style Guide | CC BY 3.0 Unported | Google LLC |
| `apt-devreviewer/references/cpp.md` | Google C++ Style Guide | CC BY 3.0 Unported | Google LLC |
| `reverse-engineer-anything/`（`SKILL.md` + `references/`） | [morluto/rea](https://github.com/morluto/rea) `519547d`（metadata v63 · rea-agents 6.9.0，抓取 2026-11-19） | MIT | © 2026 morluto |

每个文件头部保留来源 URL、获取日期与许可证；正文只去除 HTML 包装与非 http(s) 链接，条文未改动。CC BY 3.0 要求署名，再分发时请保留文件头与本清单；MIT 内容保留其原始许可证文本。

`reverse-engineer-anything/` 是上游技能目录的**逐字副本**（`SKILL.md` + `references/` 八份专题），原 MIT 许可证文本存在该目录 `LICENSE`，按契约 `third_party_skills.vendored` 随仓分发；它不是 apt 角色，不参与角色 frontmatter 与版本同号校验。

来源索引与抓取方式见 [`apt-devreviewer/references/README.md`](apt-devreviewer/references/README.md) 与 [`scripts/fetch-style-baselines.sh`](scripts/fetch-style-baselines.sh)。
