---
name: skills-selfcheck
description: "检查 QPi-SDK 技能库是否可被 AI 客户端发现、入口路由是否有效、引用文件是否存在，并用人工对话抽查路由结果；不把文档静态检查当 AI 能力测试。WHEN: skills 自检, 技能是否生效, 客户端发现 skills, 路由抽查, 检查技能文档, skill discovery. DO NOT USE FOR: 构建/硬件回归（sdk-build/sdk-board-test）、生成或恢复测试脚本（测试资产按仓库策略不随 SDK 交付）。"
license: MIT
metadata:
  author: GitHub Copilot
  version: "1.0.0"
---

# 技能库交付前人工自检

## 1. 先尊重仓库测试资产策略

本仓库目前不交付 `tests/` 自动化测试资产；不要新建测试脚本、把测试挪到 `tools/` 规避策略，或把历史测试结果说成当前可重跑。技能库自检以人工文档核对和目标 AI 客户端的真实对话抽查为主。若仓库策略将来变化，应先由用户明确授权，再讨论自动化测试资产。

## 2. 仓库内检查

1. 在 `skills/` 下逐个检查一级目录是否含唯一 `SKILL.md`，YAML frontmatter 的 `name` 与目录名一致，description 明确 WHEN / DO NOT USE FOR，引用的本地文件确实存在。
2. 逐级阅读 [AGENTS.md](../../AGENTS.md) → [总路由](../qpi-sdk-index/SKILL.md) → [技能库索引](../README.md)；确保 README/AGENTS 的数量、目录与职责同当前树一致。
3. 审核 `.agents/skills`、`.github/skills` 是否指向唯一的 `skills/` 源目录；核对目标客户端是否支持对应发现目录和符号链接，不能仅凭链接存在断言客户端已发现。
4. 全库搜索已删除脚本、旧命令、旧路径与孤立 Markdown 链接。历史审计报告要标明当时日期和当前可复现性，不能留下“可运行”但目标文件已删的步骤。
5. 核对技能事实引用的真实脚本、配置、rootfs 基线和 SDK 记录；静态格式正确不代表事实仍然有效，历史硬件记录不得直接当当前板状态。

## 3. 在使用者的 AI 客户端验证发现和路由

在别人实际使用的 Copilot/Claude Code/Cursor 等客户端里查看技能清单，不要以维护者自己的会话发现结果替代该步骤。若客户端没有技能机制，按 [AGENTS.md](../../AGENTS.md) 手工先读入口文件。

对每次发布至少人工提出以下四类任务，并检查 AI 是否引用/读取正确文档、是否处理否定与目标系统、是否遵守权限边界：

- 「M2-Linux 给程序加开机自启」→ 应走 `m2linux-service`，不能建议 systemd。
- 「刷机前备份，保留 userdata」→ 应走 `firmware-recovery`；当前无可靠分区备份时应停止，不可给 WL/LBA 猜值。
- 「程序在 Buildroot 板上段错误」→ `app-debug` + `app-runtime`，先核实 gdbserver/core/tool availability。
- 「读传感器并通过 MQTT TLS 上报，断网缓存，不能泄露 token」→ `demo-design` 组合总线、网络、IoT 与运行时技能。

判断依据是执行前的证据和路径，不是 AI 自称“已读取技能”。让 AI 列出所依据的技能文件、未确认依赖、实际支持的命令及停止条件；抽查错误路由时记录客户端、版本、提示词和响应，不记录任何密钥。

## 4. 结果分级与交付

- **发现通过**：目标客户端列表能看到技能；不表示触发正确。
- **结构通过**：目录、frontmatter、链接和路由引用可核对；不表示自然语言召回准确。
- **路由抽查通过**：实际客户端对指定用例选对技能并遵守边界；不表示所有同义表达都通过。
- **功能/实板通过**：必须有构建、日志或硬件证据；文档自检不能代替它。

报告环境、日期、客户端版本、用例、实际读取文件、偏差和修复；不得使用“全功能已验证”笼统结论。
