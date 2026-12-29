# PI M2 Debian QTH AI Chat 示例入口

此目录是 PI M2 Debian/AArch64 QTH AI Chat 的示例入口。当前没有应用 adapter 或端到端示例，不是可直接运行的 Demo。

## SDK 依赖

本仓库不提供移远 Linux QTH SDK。需要时请联系移远或 FAE 咨询适用版本、获取方式、授权、头文件、库和云服务接口。

取得后核实 SDK 对 Debian、AArch64、工具链和 sysroot 的支持，以及 API、库的 ABI、网络、证书和服务端合同。不得与 M2-Linux/Buildroot sysroot 或 SH603ZA OCPU SDK 混用。

## 当前状态

| 项目 | 状态 |
|---|---|
| QTH Linux SDK 交付状态 | ❌ 不提供，需向移远咨询 |
| 应用 adapter / 完整聊天示例 | ⏳ 尚未在本目录实现 |
| PI M2 Debian 目标交叉构建 | ⏳ 尚未在本目录验证 |
| 板端运行与真实云端往返 | ⏳ 未验证 |

现有 [QTH 连云示例](../qth-cloud-demo/README.md) 和 [OCPU 大模型示例](../qth-llm-chat/README.md) 面向 SH603ZA OCPU，不是本目录的 Linux 示例。
