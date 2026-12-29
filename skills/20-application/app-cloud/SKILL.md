---
name: app-cloud
description: "Quectel SH603ZA OpenCPU（QTH SDK）设备连移远云：向移远申请账号（PK/PS，或 PK/PS/DK/DS），由 SDK 托管 MQTT/TLS/重连/配网，并核实 DMP 上线。仅在目标运行环境明确为 SH603ZA/QTH 时使用；该模组的模型 HTTPS API 也需平台接口与鉴权。WHEN: 移远云, QTH, qthsdk, OpenCPU, SH603ZA, Qth_configSetProductInfo, 一型一密, 一机一密, ODOS, TSL, 透传, DMP, SH603ZA 调用大模型 API. DO NOT USE FOR: 通用 MQTT/HTTP 或第三方大模型 API（app-iot）、M2 板载音视频应用（app-audio/app-media + audio/camera）、M2 普通交叉编译（app-build）、Wi-Fi 连通性（app-net）。"
license: MIT
metadata:
  author: GitHub Copilot
  version: "2.0.0"
  project: M2-RK3576
  module: SH603ZA OCPU
---

# 设备连云与云端大模型（QTH OpenCPU）

## 适用范围（先确认目标）

本技能针对 **SH603ZA OCPU 的 QTH SDK 进程**。它不是 PI M2 RK3576 Linux 上的声卡/相机应用技能；
通用云端模型 API 使用 [app-iot](../app-iot/SKILL.md)，M2 本地音频使用
[app-audio](../app-audio/SKILL.md) + [audio](../../50-hardware-facts/audio/SKILL.md)，相机使用
[app-media](../app-media/SKILL.md) + [camera](../../50-hardware-facts/camera/SKILL.md)。

若用户需求把 SH603ZA QTH 与 M2 的麦克风/摄像头组合起来，先确认运行拓扑、物理互连和实际数据接口；
不要把 QTH 包的库、设备节点或进程直接当成 M2 Linux 的一部分。

## 核心结论（先看这三条）

**1. 基础连云 = 申请匹配的云账号 + 填认证参数 + 已有可用网络。** 底层连接由 `libqthsdk.a` 托管，用户不写 socket、MQTT、TLS、重连；首次使用仍可能需要 BLE 配网。

```c
#define MY_PK   "申请到的产品Key"
#define MY_PS   "申请到的产品Secret"
```

**2. QTH 只提供设备到移远云的通道，不会自动开通大模型服务。** 若要大模型对话，还要确认云端已有相应服务、接口、鉴权和数据格式；设备端负责采集 → 上报 → 接收结果。**不要在设备上找本包未提供的大模型 SDK。**

**3. 账号必须人工申请，AI 不能编造。** 账号、首次网络配网，以及用户要求的大模型/语音云服务开通情况，都必须分别确认；不能把“拿到 PK/PS”说成端到端对话已就绪。

## ⛔ 硬性阻塞：先问账号

用户明确要用 **QTH/移远云** 时，第一步必须问：

> 连云需要移远云平台账号。请问申请了吗？一型一密还是一机一密？用默认云还是私有化？设备是否已保存可用的 Wi-Fi 配置，还是需要首次 BLE 配网？如果目标是大模型/语音对话，云端服务接口是否已经由平台方开通？

| 用户回答 | 你的动作 |
|---|---|
| 有账号，认证方式与网络条件已确认 | ✅ 继续，填进 `MY_PK`/`MY_PS`；首次无 Wi-Fi 配置时还需完成 BLE 配网 |
| 没账号 | ⛔ **停止写代码**，说明如何申请，列出需要的凭据 |
| "你先写着" | ⚠️ 用 `YOUR_PK_HERE` 占位，明确告知**必须替换** |

**禁止**：
- ❌ 把 SDK 演示号 `p11x4T` / `NWtyVXFtWDB6d0hJ` 当成可用账号
- ❌ 跳过申请直接给"完整方案"
- ❌ 要求用户在 AI 对话里粘贴真实密钥（让他直接编辑文件）

## 完整执行流程

详细步骤见 **[AI 执行清单](references/ai-checklist.md)**，这里是索引：

| 步骤 | 内容 | 详见 |
|---|---|---|
| 0 | 判断需求类型（基础连云 / 文本对话 / 设备控制 / 语音） | [checklist 第 0 步](references/ai-checklist.md) |
| 1 | ⛔ 问账号（阻塞） | [checklist 第 1 步](references/ai-checklist.md) |
| 2 | 确认工程来自模组包 | [checklist 第 2 步](references/ai-checklist.md) |
| 3 | 改代码（整份模板替换） | [模板](references/template_ql_iotmain.c) |
| 4 | 语音需求说明限制 | [checklist 第 4 步](references/ai-checklist.md) |
| 5 | 编译（实测命令） | 本文第 3 节 |
| 6 | 验收（不能只看编译） | 本文第 6 节 |
| 7 | 诚实报告 | [checklist 第 7 步](references/ai-checklist.md) |

**理解大模型在架构里的位置，读** [架构认知](references/architecture.md)。

## 1. 适用边界

| 项 | 事实 |
|---|---|
| 模组 | **SH603ZA OCPU**，aarch64 Linux |
| 项目名 | M2-RK3576（代码通用于 M2 与 SH603ZA 载板） |
| 编译 | 板端原生 **或** x86 交叉（两条都实测过，见第 3 节） |
| 包内依赖 | `mbedtls`（TLS）、`extdeps`（glib/gio/bluez） |
| 产物 | `.output/qth_linux.bin` |

⚠️ **本机资料中的包名有旧模板残留，按实际交付包和元数据操作**：

- `cloud/USAGE.md` 曾有旧包名，现已按本机包元数据修订
- 本机 zip / 目录名为 `SH603ZAR01A01_OCPU_QTH_BETA202612041712`；最终以包内 `_GIT.json` 为准
- 仓库 `tools/VERSION.txt` 的 M2 固件号是 `QSM610ZAPWFRD1A01...`

```bash
sed -n '1,20p' qthsdk/*_GIT.json    # 以真实 ATI / PW / SDK_CFG 为准
```

## 2. 账号与参数映射

| 认证方式 | 凭据 | 函数 |
|---|---|---|
| **一型一密**（推荐，全批次共用） | `PK` 产品Key、`PS` 产品Secret | `Qth_configSetProductInfo(pk, ps)` |
| **一机一密**（每台唯一） | `PK`、`PS`、`DK` 设备Key、`DS` 设备Secret | `Qth_configSetODOSInfo(pk, ps, dk, ds)` |
| OTOS 下补充设备信息（需按平台认证配置确认） | `DK`、`DS`；不要默认视为独立认证方式 | `Qth_configSetDeviceInfo(dk, ds)` |

头文件注明 `Qth_configSetDeviceInfo()` 用于 OTOS，`Qth_configSetODOSInfo()` 用于 ODOS。不要仅凭函数名推断认证流程；由移远提供的认证配置决定是否需要同时设置产品信息。新手优先使用已确认的 OTOS（PK/PS）或 ODOS（PK/PS/DK/DS）流程。

**凭据安全**：PK/PS 明文编译进二进制。交付前确认可接受；不要提交到公开仓库，不要在 AI 对话中传输。

## 3. 编译

### 板端原生（官方方式）

```bash
cd SH603ZAR01A01_OCPU_QTH_BETA202612041712
make clean && make OPEN      # 必须带 OPEN
```

- **裸 `make` 走 AT 目标**（`main_at.c`），产物不是应用固件
- 需 aarch64 板 + **root**（首次解压工具链到 `/opt/gcc`）

### x86 交叉编译（本仓库实测通过）

包内 `makefile.mk` 硬编码 `-L/usr/lib/`，aarch64 gcc 会拒绝，**必须覆盖 `LDFLAGS`**：

```bash
SDK_ROOT="/path/to/QPi-SDK"
SDK="$SDK_ROOT/prebuilds/linux/app-sdk"
SYS="$SDK/aarch64-buildroot-linux-gnu/sysroot"

make clean
make OPEN \
  CC="$SDK/bin/aarch64-buildroot-linux-gnu-gcc" \
  LDFLAGS="-Werror -lm -lpthread -Wl,--gc-sections \
    -Wl,-Map,\$(TARGET_NAME).map -Lqthsdk -lqthsdk \
    -Lqthsdk/extdeps/usr/lib/aarch64-linux-gnu -L$SYS/usr/lib \
    -lgio-2.0 -lgobject-2.0 -lglib-2.0 -lbluetooth -lgmodule-2.0 \
    -l:libpcre2-8.so.0 -l:libmount.so.1 -l:libselinux.so.1 \
    -l:libz.so.1 -l:libffi.so.8 -l:libblkid.so.1 \
    -Wl,--disable-new-dtags \
    -Wl,-rpath,'\$\$ORIGIN/../qthsdk/extdeps/usr/lib/aarch64-linux-gnu'"
```

### ⚠️ 两个必踩的坑（实测）

| 坑 | 症状 | 原因与解法 |
|---|---|---|
| **传了 `CFLAGS=`** | `qhal_system.c: 'ATI' 未声明` | 把包内 `CFLAGS += -DATI=... -DV=...` 整段替换了。**只传 `CC` 和 `LDFLAGS`** |
| **`$$ORIGIN` 未转义** | rpath 变 `RIGIN`，启动报找不到 glib | 必须写 `\$\$ORIGIN` |

### 代码编译约束

```makefile
CFLAGS += -std=gnu89 -Werror -Wextra -Wshadow -Wpointer-arith -Wcast-align
CFLAGS += -Werror=unused-parameter -Werror=implicit-function-declaration
```

| 约束 | 说明 |
|---|---|
| 变量声明必须在语句块**开头** | `-std=gnu89` |
| 未用参数用 `UNUSED(x)` | `-Werror=unused-parameter` |
| 零告警 | `-Werror -Wextra -Wshadow` |
| **没有 `Quos_memcpy`** | SDK 只有 `Quos_strcpy`；二进制数据用标准 `memcpy`（需 `#include <string.h>`） |

### 部署

产物要与 `qthsdk/extdeps` **保持相对位置**。交叉编译写入的 rpath 是 `$ORIGIN/../qthsdk/extdeps/...`，因此部署时把程序放在 `/opt/qth/bin/`、依赖放在 `/opt/qth/qthsdk/`：

```bash
ssh root@<板子IP> 'mkdir -p /opt/qth/bin /opt/qth/qthsdk'
scp .output/qth_linux.bin root@<板子IP>:/opt/qth/bin/
scp -r qthsdk/extdeps root@<板子IP>:/opt/qth/qthsdk/
ssh root@<板子IP> 'chmod +x /opt/qth/bin/qth_linux.bin && /opt/qth/bin/qth_linux.bin'
```

## 4. 连云最小闭环

整份可编译模板：**[template_ql_iotmain.c](references/template_ql_iotmain.c)**（已实测编译通过）

核心五步：

```c
Qth_devInit();                              /* 1. 初始化 */
Qth_configSetProductInfo(MY_PK, MY_PS);     /* 2. ★填账号 */
Qth_configSetEventCb(event_cb);             /* 3. 挂回调（必须在 Start 前） */
Qth_devStart();                             /* 4. 启动，SDK 自己连 */
/* 5. 主循环，等事件 */
```

**不要自己写**：socket、MQTT 报文、心跳、TLS 握手、断线重连、网络切换。

### 判定"真的连上了"

```c
void devEventCb(Qth_devEvent_e event, oprt_ret result)
{
    if (QTH_DEV_EVENT_DMP_CONNECT == event && OPRT_OK == result)
    {
        /* 已连云 */
    }
}
```

或轮询：

```c
Qth_devStatus_e status;
Qth_devGetStatus(&status);
if (QTH_DEV_STATUS_CONNECTED_DMP == status) { /* 已连云 */ }
```

状态值：`0` 配网中、`2` 配网完成、`3` 已连路由、**`4` 已连 DMP**、`5` 静默。

> ⚠️ **`Qth_devStart()` 返回 OK ≠ 已连云。** 这是最常见的误判点。

### 切换服务器（仅私有化）

```c
Qth_configSetServer("mqtts://iot-south.quectelcn.com:8886", NULL);
```

默认就是此地址，**正常不用改**。非 TLS 端口 `mqtt://iot-south.quectelcn.com:1883`。

## 5. 上行 / 下行

| 方式 | 函数 | 适用 |
|---|---|---|
| **透传 Trans** | `Qth_cmdSendTrans(mode, buf, len, &pkgId, cb)` | 文本/JSON/二进制；载荷大小、分包和平台限制须按当前 SDK/平台确认，不能据此承诺实时音频流 |
| **TSL 物模型** | `Qth_cmdSendTsl(mode, ttlvHead, &pkgId, cb)` | 平台有物模型、要可视化/规则引擎 |

```c
/* 透传上行 */
Qth_cmdSendTrans(QTH_SEND_AT_LEAST_ONCE, (quint8_t *)"hello", 5, NULL, NULL);
```

发送模式：`QTH_SEND_AT_MOST_ONCE`(0) / `QTH_SEND_AT_LEAST_ONCE`(1) / `QTH_SEND_EXACTLY_ONCE`(2)

**下行**在 `Qth_eventCb_t` 里挂，**必须在 `Qth_configSetEventCb()` 之前赋值**：

```c
static void transRecvCb(quint8_t *value, quint32_t valLen) { /* 云端下行 */ }
static void ttlvRecvCb(void *ttlvHead) { /* 物模型下行 */ }

event_cb.transRecvCb = transRecvCb;
event_cb.ttlvRecvCb  = ttlvRecvCb;
```

## 6. 验收（不能只看编译通过）

按顺序，**每步要有真实输出**：

1. `.output/qth_linux.bin` 存在
2. 板端日志出现 **`dev event:2 result:0`**
3. 状态查询返回 **`4`**
4. 云平台控制台看到设备在线
5. 云端下发一条，设备端回调打印出来

**常见失败**：

| 现象 | 优先检查 |
|---|---|
| 编译报未定义符号 | 漏 `-Lqthsdk -lqthsdk`；误开 `CONFIG_CLOUD_ENABLE_AICHAT` |
| 编译报 `'ATI' 未声明` | 传了 `CFLAGS=`，见第 3 节 |
| 一直不到状态 4 | PK/PS 错、设备未注册、网络不通、系统时间错 |
| 启动找不到 glib | rpath 被转义破坏，见第 3 节 |
| Wi-Fi 连不上 | `wpa_supplicant` 未运行、SSID/密码、频段 |

## 7. 云端大模型对话（文本，可落地）

用户说"接入大模型、能正常对话"时，**不是只能语传**。本包内有可用的
HTTPS 客户端与 JSON 库，可以直接调 OpenAI 兼容接口。

| 能力 | 符号（已核对 `libqthsdk.a`） |
|---|---|
| HTTPS 请求 | `Quos_httpRequest()` / `Quos_httpPost()` |
| URL 解析 | `Quos_urlAnalyze()` |
| DNS | `Qhal_socket_gethostbyname()` |
| JSON | `Quos_cjsonParse()` / `Quos_cjsonCreateObject()` / `Quos_cjsonPrintUnformatted()` |

**完整可编译示例**：[qth-llm-chat](../../../docs/examples/qth-llm-chat/README.md)
（交叉编译已验证，实板对话需自备接口与 Key）

### 必须遵守的四条

1. **必须显式提供 CA**。SDK 在 `sslKey` 未给 `cacert` 时把 `mbedtls` 的
   `authmode` 设为不校验（反汇编确认），所以"能连但没验证书"是危险默认。
2. **`Quos_httpEventCb_f` 的 `errCode` 是 HTTP 状态码**，不是纯错误码。
   厂商 OTA 代码按 `200/206` 判断，非 2xx 要按失败处理。
3. **请求必须 `stream:false`**。本包没有 SSE 解析，流式响应无法拼接。
4. **凭据放运行时配置**，不进源码、不进日志、不在 AI 对话里传输。

### 三条前置条件（缺一不可）

| 条件 | 说明 |
|---|---|
| 云端接口 | 地址、路径（常见 `/v1/chat/completions`）、请求/响应格式 |
| 鉴权 | API Key 或等价令牌，由平台方提供 |
| 设备网络 | 已连通；首次无 Wi-Fi 配置时仍需配网 |

> ⚠️ 拿到这些之前不要写"完整方案"。缺接口协议就只写骨架和错误分支，
> 并明确告知用户当前不可联调。

## 8. 语音对话：必须说明限制

⚠️ **本包没有语音对话能力，不要承诺"开个开关就行"。**

| 检查 | 结果 |
|---|---|
| `CONFIG_CLOUD_ENABLE_AICHAT` | `0` |
| `aichat` 头文件 | **不存在** |
| `libqthsdk.a` 中 aichat 符号 | **0 个** |
| WebSocket 实现 | **没有** |
| SH603ZA QTH 包内 ALSA / 本地 PCM 设备 | **没有**；这是 QTH 运行环境限制，不代表 PI M2 Linux 没有 ALSA |

`qth_errorCode.h` 里的 `OPRT_QTH_AICHAT_*` 只是预留错误码，改宏会因符号未定义**编译失败**。

以下是需要进一步核实的实现方向，不代表本包已具备端到端语音能力：

| 路线 | 做法 | 代价 |
|---|---|---|
| **A. 云端 HTTP 接口** | 录音 → 上传 → 云端返回文本/TTS → 本地播放 | 必须先拿到云端 API、鉴权、音频格式/大小限制；本包不提供现成对话服务 |
| **B. 自建 WebSocket** | 评估 TCP/TLS 能力后自行实现协议与业务 | 还需自行具备 ASR/LLM/TTS 服务、鉴权和协议；不是只补一个 WebSocket 握手 |
| **C. 等厂商补包** | 需带 AICHAT 符号的新 `libqthsdk.a` | 当前**不可用** |

音频采集/播放**不在本包**，转 [app-media](../app-media/SKILL.md)，不要臆造音频 API。

## 9. 配网 / 绑定 / OTA

| 能力 | 接口 |
|---|---|
| Wi-Fi 配网 | `Qth_wifiOpenNetcfg()`、`Qth_wifiConnect(ssid, pwd, mcc)`、`Qth_wifiGetCfgStatus()` |
| BLE 配网 | `Qth_bleInit()`、`Qth_bleStartAdv()`、`Qth_bleGetConnStatus()` |
| 设备绑定 | `Qth_dmpBindInit()`、`Qth_bindStartReport()` |
| 手动连接 | `Qth_dmpConnect()`、`Qth_dmpDisconnect()`、`Qth_dmpConnGetStatus()` |
| OTA | `Qth_otaEventCb_t`（`planCb`/`downloadCb`/`resultCb`）挂在 `Qth_configSetEventCb` |

`Qth_devStart()` 会统一启动网络连接：若已有 Wi-Fi 配置则尝试连接；若没有保存的 SSID/密码，SDK 会开启 BLE 配网广播。BLE 广播不等于已自动完成配网，首次使用仍需按产品配网流程提供网络凭据。网络就绪后才继续连路由和 DMP；正常不用手动调 `Qth_dmpConnect()`。

## 10. 板端前置条件

| 项 | 要求 |
|---|---|
| 系统 | aarch64 Linux，**root** |
| 蓝牙 | BlueZ 5.x（BLE 配网） |
| 无线 | `wpa_supplicant`、DHCP 客户端 |
| 磁盘 | 首次编译额外数百 MB（`/opt/gcc`） |

## 11. 参考文件

| 文件 | 用途 |
|---|---|
| [ai-checklist.md](references/ai-checklist.md) | **AI 执行清单**，含阻塞点与验收标准 |
| [architecture.md](references/architecture.md) | **架构认知**，大模型在哪、三种场景、常见误解 |
| [template_ql_iotmain.c](references/template_ql_iotmain.c) | **完整可编译模板**（已实测） |
| [qth-cloud-demo](../../../docs/examples/qth-cloud-demo/README.md) | 连云示例（DMP 上线 + 透传） |
| [qth-llm-chat](../../../docs/examples/qth-llm-chat/README.md) | **云端大模型对话示例**（HTTPS + JSON，已交叉编译验证） |

## 相关 skill

- [app-iot](../app-iot/SKILL.md) — 自建 MQTT/HTTP 客户端、调第三方大模型 API
- [app-media](../app-media/SKILL.md) — 录音放音、声卡设备节点
- [app-build](../../10-build-deploy/app-build/SKILL.md) — M2 普通应用交叉编译（与本包不同）
- [app-runtime](../app-runtime/SKILL.md) — 板端依赖盘点

原始资料：本机 `cloud/USAGE.md` 和厂商包。`cloud/` 当前资料不保证随技能副本或 Git 提交交付；其他使用者须向移远/FAE 获取与设备匹配、获准使用的 QTH 包，并核对包内 `_GIT.json` 的 ATI/PW/SDK_CFG。不要假定厂商二进制包可再分发。
