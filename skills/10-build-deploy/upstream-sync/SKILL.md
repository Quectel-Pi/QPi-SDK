---
name: upstream-sync
description: "把 QPi-SDK 内核与 RK3576 Linux 源码仓库保持增量同步：先确认远端最新提交，再保留 SDK 自有差异、合并并编译验证，成功后记录基线。WHEN: 用户说‘同步最新数据’、‘同步上游最新源码’或要求保持内核与源码仓库同步时使用。DO NOT USE FOR: 仅编译应用/固件、下载底包、烧录或 rootfs 定制（使用对应 app-build/sdk-build/sdk-env/sdk-flash/sdk-rootfs）。"
license: MIT
metadata: { author: "GitHub Copilot", version: "1.1.0", board: "Quectel PI M2 (RK3576 / QSM610ZAP-WF)" }
---

# 上游内核源码增量同步与验证

## 目标与范围

- 此流程仅用于维护者工作区。`local-upstream/` 被 Git 忽略，不随公开 SDK 分发；缺少该目录时请从可信的维护者备份恢复整套脚本、基线和定制快照。不要从公开 SDK 猜测基线或自动生成替代脚本。
- 上游 Git 仓库需由使用者另行取得并明确指定。将其实际绝对路径导出为 `UPSTREAM_SRC`；不依赖同步脚本内置的历史默认值。未取得上游访问权限时不能执行同步。
- 默认上游分支为 `SMARC_SH603ZA_buildroot`，远端为 `origin`；以实际仓库配置为准，分支/远端不一致时先核对，不得猜测。
- 上游目录 `kernel-6.1/` 映射到本仓库 `kernel/`。
- 同步基准保存在 `local-upstream/upstream/base.txt` 的 `commit=` 字段；它是唯一进度记忆。成功同步后必须核对该字段已更新到本次固定目标提交，后续只同步该基准之后的提交，不重新从历史起点导入。
- SDK 的功能可能有意不同于上游。目标不是让整个 `kernel/` 与上游字节级相同，而是以远端最新提交为共同基线，保留并审阅 SDK 自有差异，再做三方合并。`local-upstream/upstream/local/` 是这些差异的快照，不是可随意覆盖的临时目录。
- 必须使用 `local-upstream/sync-upstream.sh`，不要手工复制、覆盖或编写另一套同步逻辑。
- 不同步上游未提交或未跟踪的文件，也不把“最新数据”解释为整个上游仓库。`sources/`、`prebuilds/`、`build/`、overlay、工具链、Debian 包和 U-Boot 等不在此同步范围内。

## 最新源码与最新固件输入不是一回事

- 内核“最新”以本次成功 `git fetch` 得到的上游目标分支提交 SHA 为准；不以本机 SDK 时间戳或旧构建产物判断。
- Debian 底包、M2-Linux 分区包、Debian sysroot、M2-Linux 应用 SDK 和内核交叉工具链是不同输入。不能推断它们都来自同一个“最新固件包”：Debian 应用工具链从 rootfs/sysroot 补齐，M2-Linux 应用 SDK 是独立归档，内核工具链是 SDK 配套的独立工具链。
- 供应商当前脚本中的静态下载 URL 不等同于有版本号的 latest API；某些包没有可核验的官方 SHA256/发行清单。**不得只因重新下载成功就声称得到最新或兼容版本。** 用户要求刷新固件/工具链输入时，先从官方发布记录确认具体版本、板型/系统适用范围、URL 和校验值；没有可核验版本/完整性信息时停止并报告，不覆盖当前可用基线。
- 使用 `bash tools/sdk-validation.sh inputs` 可盘点本机已有输入及 SHA256，但它不联网、不下载，也不判定该文件是否为最新版本。
- 若已从官方发布记录取得最新版本号、HTTPS 下载地址和官方 SHA256，可准备 TSV 发布清单并运行 `bash tools/sdk-validation.sh refresh-inputs <官方发布清单.tsv>`。格式为四个非空 TAB 分隔字段：`组件名<TAB>版本号<TAB>HTTPS URL<TAB>官方SHA256`；组件名限 `debian-base`、`m2-linux-base`、`m2-linux-sdk`、`kernel-toolchain`，按需列出子集，每组件仅一条。先完整校验清单（空清单失败），再输入 `DOWNLOAD`，之后才建目录下载。Debian 候选写入 `prebuilds/debian/downloads/candidates/STAMP`；M2-Linux 分区包与应用 SDK 写入 `prebuilds/linux/downloads/candidates/STAMP`；**内核工具链是两系统共享宿主资源例外**，写入 `toolchains/downloads/candidates/STAMP`，不放进 Debian/Linux 底包目录。候选目录/文件不可覆盖，核验官方哈希及支持的归档结构，不自动解压、激活或替换现有基线。没有官方哈希/来源证据时不可伪造清单。
- 更新输入后必须保留原始基线/工具链备份，再由维护者核对候选版本和板型/系统配套关系；Debian 底包变化需重建匹配 sysroot。内核工具链、Debian 应用工具链和 M2-Linux 应用 SDK 各自独立，不能从一个固件包一概“反解压”替代。

## 用户触发后的固定流程

当用户明确说“同步最新数据”或同义要求时，执行以下步骤。不要因为同步涉及源码就把该明确请求再次当作未授权；但遇到本节所列停止条件时必须先报告，不得绕过保护。

1. 在 SDK 仓库根目录确认 `local-upstream/sync-upstream.sh`、`local-upstream/upstream/base.txt` 与 `kernel/` 存在。先按实际环境设置并导出 `UPSTREAM_SRC`；确认该目录是 Git 仓库且包含 `kernel-6.1/`。读取状态文件中的旧基准。
2. 确认上游分支及其跟踪远端，然后从远端刷新该分支，避免把本地陈旧的 `HEAD` 当成“最新”：

   ```bash
    git -C "${UPSTREAM_SRC:?Set UPSTREAM_SRC to the upstream checkout}" \
       fetch origin refs/heads/SMARC_SH603ZA_buildroot &&
    target_sha=$(git -C "$UPSTREAM_SRC" rev-parse --verify 'FETCH_HEAD^{commit}')
   ```

   将本次 fetch 得到的完整提交 SHA 固定为目标，并记录检查时间。若远端不可达、fetch 失败、分支不存在或目标提交无法解析，停止同步并明确说明无法证明远端最新；不得退回使用旧本地 `HEAD` 冒充最新。后续所有报告、预演、应用和验证都使用同一个 SHA。
3. 只检查上游 `kernel-6.1/` 下的工作区状态。该目录存在未提交或未跟踪内容时，说明这些内容不会随 commit 同步，先审阅并停止；其他目录（例如上游仓库里的文档草稿）不属于同步范围，不因此误报为内核内容。
4. 运行同步报告：

   ```bash
   ./local-upstream/sync-upstream.sh report --to "${target_sha:?Fetch and verify the target commit first}"
   ```

   报告应明确旧基准、远端固定目标、提交数量、删除/重命名、SDK 定制冲突风险及本地快照一致性。
5. 审阅 SDK 自有功能差异。若 `kernel/` 有未登记改动，先逐项与上游旧基线、SDK 目标行为及忽略的生成物区分；确认是需要保留的 SDK 定制后，才运行 `snapshot` 登记。无法判断的差异、意外删除或配置变化必须停止并询问，不得为了让检查通过而盲目刷新快照。
6. 若目标是基准的后继提交且定制快照一致，运行预演：

   ```bash
   ./local-upstream/sync-upstream.sh apply --dry-run --to "${target_sha:?Fetch and verify the target commit first}"
   ```

   记录新增/修改/删除/重命名数量、受影响目录和定制合并结果。预演通过后，检查同步状态文件、同步脚本和相关本地定制没有未审阅的工作区修改。为本次同步建立可恢复的仓库外备份，并确认包含内核源码、`.config`（若存在）、整个 `local-upstream/` 及必要工作区补丁；不要依赖历史报告中的备份。无法确认备份则停止 apply。同步脚本的多文件写入不是事务，不能把 dry-run 通过当作回滚保障。
7. 预检及备份均满足后，应用同一目标 SHA：

   ```bash
   ./local-upstream/sync-upstream.sh apply --to "${target_sha:?Fetch and verify the target commit first}"
   ```

8. 同步完成后核验：
   - `local-upstream/upstream/base.txt` 的 `commit=` 与目标 SHA 完全一致。
   - 再用同一个 `target_sha` 运行步骤 4；应显示已是最新且本地快照一致。
   - 检查 `git status --short -- kernel`，另将本地同步状态与同步前备份比较（该目录不由 Git 跟踪）。同步脚本会把旧 `kernel/.config` 归档到 `local-upstream/config-backups/`，不得把旧配置当作已验证的新配置。
9. 运行主机侧语法与工具链检查（不运行自动回归套件）：

   ```bash
   bash tools/sdk-validation.sh host
   ```

   此阶段仅检查 SDK Shell 语法和已安装编译器版本，不编译、不需要 Python、不联网，不称回归，也不替代构建或板端验证。
10. 取得本次构建授权后用正式入口分别完整构建并检查 Debian 和 M2-Linux 产物：

   ```bash
   source build.sh
   buildall
   buildm2linux
   ```

   构建可能替换 `build/` 下已有结果；先备份需保留的镜像。缺少任一系统底包时，该系统标记为未构建，不能写成通过。构建脚本只证明已覆盖的编译/打包链通过，不表示每个外设功能通过。
11. 如本次需要上板，按 [sdk-board-test](../sdk-board-test/SKILL.md) 核对唯一设备、板型、系统和实际帮助，再按接线与对应硬件技能逐项有界验收，保存证据。缺少条件必须保持未测，不恢复独立测试套件，也不得在 tools 中隐藏回归。
12. 用户明确要求本次刷机，并提供已核验镜像、系统及唯一设备后，按 [sdk-flash](../sdk-flash/SKILL.md) 使用现有 [安全整包工具](../../../tools/flash/qpi-flash.sh)，不扩展烧录流程。先核对数据覆盖风险与安全条件，不执行裸写、不猜分区。刷机后身份核验和应用部署/运行仍按 sdk-board-test 单独执行；不能把系统级核验写成应用功能通过。

   任一构建或测试失败即记录失败阶段和日志，停止后续自动烧录；同步已经应用时说明“同步已应用，但验证失败”，不得声称同步无问题。内核编译、板端通用自检和单个应用自测都不能替代所有外设的实机验收。

## 必须停止并向用户说明的情况

- 远端无法访问/刷新、上游路径或 SDK 状态缺失、基准提交不存在、目标不是基准的后继提交或目标不能固定为完整 SHA。
- 上游 `kernel-6.1/` 有未提交修改或未跟踪文件：不纳入同步，也不得擅自 stash、提交或复制进 SDK。
- SDK `kernel/` 有未登记差异且尚未确认其用途，或 `report` / `dry-run` 发现文件类型/权限变化、上游删除 SDK 定制、三方合并冲突。先审阅和解决差异；不得用 `--force` 绕过。
- 无法创建或确认仓库外备份，磁盘空间不足，或应用中途失败。不要重试覆盖；先检查当前基准、工作区差异和备份状态，报告可能的部分写入。
- 同步目标包含大量删除/重命名、影响板级 DTS/配置/构建链的显著变化，或 dry-run 输出与预期不符。先把报告和影响范围交给用户确认。

## 验证结论与安全边界

- 只有从远端刷新并固定 SHA 后，才可称“同步到远端截至该次 fetch 的最新提交”；如果无法联系远端，只能称“同步到本地已有提交”，不得称最新。
- `report` 与 `apply --dry-run` 是检查步骤；只有在差异审阅、预检、备份和合并风险都正常时才运行 `apply`。
- 不使用 `--force`，不改写或手动设置 `local-upstream/upstream/base.txt`；由同步脚本在成功时更新基线。
- [sdk-validation.sh](../../../tools/sdk-validation.sh) 只保留 `host`、`inputs`、`refresh-inputs` 和帮助，严格拒绝无关参数（如 `--system` / `--image`）。旧 `build`、`board`、`flash`、应用自测及设备轮询已移除；构建使用 `buildall` / `buildm2linux`，板端使用 sdk-board-test，烧录使用现有安全工具。历史报告仅存于维护者本地，不作为流程入口。
- 不能绝对保证没有缺陷。完成汇报必须分层说明：远端最新性（fetch SHA/时间）、三方合并与本地定制核查、主机语法与工具链检查、Debian/M2-Linux 构建、板端检查、逐项外设回归。仅在实际构建通过且未上板时写“构建通过，实机功能尚未验证”；未构建、未测功能明确列为未完成，不得笼统写“全部功能没问题”。
- 完成时报告：上游路径/分支、旧基准 SHA、新基准 SHA、fetch 时间、提交数及文件变更概况、SDK 差异保留情况、测试/构建结果和板端验证状态。

## 仓库实现依据

- 主工具：`local-upstream/sync-upstream.sh`
- 进度状态：`local-upstream/upstream/base.txt`
- 本地定制快照：`local-upstream/upstream/local/`
- 同步说明与历史记录：`local-upstream/upstream-sync.md` 和 `local-upstream/records/`