# AI 执行清单（回答"云端/大模型"需求时按此走）

## 第 0 步：判断需求属于哪一类

| 用户说法 | 归类 | 读哪节 |
|---|---|---|
| "连移远云"、"QTH"、"设备 DMP 上线" | **QTH 基础连云** | 确认目标为 SH603ZA/QTH 后 → 第 1 步 |
| "接入大模型"、"AI 问答"、"智能对话" | **通用模型 API** | 默认转 [app-iot](../../app-iot/SKILL.md)；目标为 SH603ZA QTH 时才用本 skill 第 7 节 |
| "用大模型控制设备"、"智能家居" | **设备控制** | → 第 1 步，然后 architecture.md 场景 2 |
| "语音对话"、"语音助手" | **语音对话** | 先拆设备端音频与云服务；M2 读 [app-audio](../../app-audio/SKILL.md)+[audio](../../../50-hardware-facts/audio/SKILL.md)，云接口走 app-iot；仅 QTH 模组读第 4 步 |
| "自己写 MQTT/HTTP 客户端" | **不是本 skill** | → 转 [app-iot](../../app-iot/SKILL.md) |
| "M2 交叉编译一个普通程序" | **不是本 skill** | → 转 [app-build](../../../10-build-deploy/app-build/SKILL.md) |

⚠️ “云端大模型”不是 QTH 的同义词。先识别目标设备/运行环境和模型服务商：通用 HTTPS API 走
[app-iot](../../app-iot/SKILL.md)；只有用户明确使用 SH603ZA OCPU 的 QTH DMP 时才进入本技能的账号/连云流程。
一个集成项目可能同时包含两条不同链路，但必须画清楚服务进程、设备边界及接口，不能假设 QTH 账号就是模型 API 凭据。

## 第 1 步：仅 QTH 路径必须确认移远账号

**这是硬性阻塞，不得跳过、不得编造。**

问用户：

> 连云需要移远云平台账号。请问：
> 1. 已经向移远申请了吗？
> 2. 一型一密（全批次共用 PK/PS）还是一机一密（每台还要 DK/DS）？
> 3. 用默认云还是私有化部署？
> 4. 设备是否已有可用 Wi-Fi 配置？若没有，能否按产品流程完成 BLE 配网？
> 5. 若需求包含大模型/语音，云端服务 API、鉴权和数据格式是否已由平台方提供？

**三种回复的处理**：

| 用户回答 | AI 该做什么 |
|---|---|
| 有账号，认证方式已确认 | ✅ 继续第 2 步；若首次无网络配置，先说明还需 BLE 配网 |
| 没账号 | ⛔ **停止写代码**，告诉他去申请，说明要哪几个凭据 |
| 只说"你先写着" | ⚠️ 用占位符 `YOUR_PK_HERE` 写框架，明确告诉他**必须替换否则连不上** |

**绝对禁止**：
- ❌ 编造 `p11x4T` / `NWtyVXFtWDB6d0hJ` 当作"能用的账号"（那是 SDK 演示号）
- ❌ 跳过申请步骤直接给"完整方案"
- ❌ 让用户在 AI 对话里粘贴真实密钥（提示他直接编辑文件）

## 第 2 步：确认工程来源

QTH 应用必须基于模组包，**不能凭空新建**。

```bash
# QTH 包应由移远/FAE 按目标模组提供；本地路径自行填写
QTH_ZIP=/path/to/vendor/SH603ZAR01A01_OCPU_QTH_BETA202612041712.zip
unzip "$QTH_ZIP" -d ~/qth-work
find ~/qth-work -maxdepth 2 -name makefile -print
```

⚠️ 本机 `cloud/USAGE.md` 已按 SH603ZA 包更新，但仍要以实际 zip 内目录和 `qthsdk/*_GIT.json` 为准。厂商包不一定随技能仓库交付，未经许可不要再分发。

## 第 3 步：改代码（只改账号 + 挂业务）

| 需求 | 改哪里 |
|---|---|
| 只连云、上报一条数据 | 用 [template_ql_iotmain.c](template_ql_iotmain.c) 整份替换 |
| 要接收云端下行 | 同上，业务逻辑写在 `transRecvCb()` 的 TODO 处 |
| 要用物模型 TSL | 参考包内原版 `qth_app/Ql_iotMain.c` 的 `ttlvRecvCb`，或见主 skill 第 5 节 |
| 一机一密 | 把 `Qth_configSetProductInfo` 换成 `Qth_configSetODOSInfo(PK, PS, DK, DS)` |

**必守的编译约束**（违反必失败）：

| 约束 | 原因 |
|---|---|
| 变量声明放语句块开头 | `-std=gnu89` |
| 未用参数加 `UNUSED(x)` | `-Werror=unused-parameter` |
| 零告警 | `-Werror -Wextra -Wshadow` |
| 没有 `Quos_memcpy` | SDK 只有 `Quos_strcpy`，二进制用标准 `memcpy` |

## 第 4 步：遇到"语音对话"必须说明限制

**不要承诺"填参数就能语音对话"。** 以下事实只描述 SH603ZA QTH 软件包，不代表 PI M2 Linux 没有 ALSA：

| 检查项 | 结果 |
|---|---|
| `CONFIG_CLOUD_ENABLE_AICHAT` | `0`，且**无实现** |
| `libqthsdk.a` 中 aichat 符号 | **0 个** |
| WebSocket 实现 | **没有** |
| 包内 ALSA | **没有** |

告知用户后给三条待评估方向（详见主 skill 第 8 节）。如果同一方案由 PI M2 采集/播放，
还要加载 [app-audio](../../app-audio/SKILL.md)、[audio](../../../50-hardware-facts/audio/SKILL.md) 和相机相关技能；
SH603ZA QTH 与 M2 的设备节点和库不能混用：

1. **云端 HTTP 接口**：只有取得服务端 API、鉴权、音频协议和限制后才能设计上传/播放流程
2. **自建 WebSocket**：除协议实现外，还要有可用的 ASR/LLM/TTS 服务与鉴权
3. **等厂商补包**：需要带 AICHAT 符号的新 `libqthsdk.a`

音频侧转 [app-media](../../app-media/SKILL.md)，**不要在本 skill 臆造音频 API**。

## 第 5 步：编译（两条路，都验证过）

### 板端原生（官方方式）

```bash
cd SH603ZAR01A01_OCPU_QTH_BETA202612041712
make clean && make OPEN      # 必须带 OPEN，裸 make 产物不对
```

⚠️ 只能在 aarch64 板上跑，**需 root**（首次解压工具链到 `/opt/gcc`）。

### x86 交叉编译（本仓库实测通过）

**必须覆盖 `LDFLAGS`**，因为包内硬编码了 `-L/usr/lib/`：

```bash
SDK="/path/to/prebuilds/linux/app-sdk"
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

**两个必踩坑**（实测）：

| 坑 | 症状 | 原因 |
|---|---|---|
| 传了 `CFLAGS=` | `'ATI' 未声明` | 把包内 `CFLAGS += -DATI=...` 整段替换了 |
| `$$ORIGIN` 没转义 | rpath 变成 `RIGIN`，启动找不到 glib | shell 吞掉了 `$O` |

## 第 6 步：验收（不能只看编译通过）

按顺序，每步要有真实输出：

1. `.output/qth_linux.bin` 存在
2. 板端运行，日志出现 **`dev event:2 result:0`**
3. 日志出现 **`=== 已连云 ===`**
4. 状态查询返回 **4**（`QTH_DEV_STATUS_CONNECTED_DMP`）
5. 云平台控制台看到设备在线
6. 云端下发一条，设备端 `transRecvCb` 打印出来

⚠️ **`Qth_devStart()` 返回 OK ≠ 已连云。** 这是最常见的误判。
必须等事件 2 或状态 4。

## 第 7 步：报告时的诚实要求

| 已做 | 可以说 |
|---|---|
| 交叉编译通过 | "编译通过" |
| 产物是 aarch64 | "产物架构正确" |
| 板端跑起来、看到事件 2 | "连云成功" |
| 云端收到数据 | "端到端打通" |
| 只写了代码没编译 | ⚠️ 必须说"未验证" |
| 编译了没上板 | ⚠️ 必须说"未上板验证" |

**不许**把"编译通过"说成"功能正常"，也不许把"代码写完了"说成"做好了"。

## 文本对话需求的补充（主 skill 第 7 节）

用户说"接大模型、能对话"时，**不要退回语传**。本包有 HTTPS + cJSON，可以直接做：

| 必须确认 | 缺失后果 |
|---|---|
| 接口地址与路径 | 404 / 无法构造请求 |
| 鉴权方式与 Key | 401 |
| 模型名 | 400 或结果不符预期 |
| 响应是 OpenAI 兼容结构还是自定义 | 解析失败 |
| 能否使用 `stream:false` | 流式响应本包无法拼接 |

先问清这五项，再用 [qth-llm-chat](../../../../docs/examples/qth-llm-chat/README.md) 落地。
凭据只写进板端配置文件，不进源码、不进日志、不在对话中传输。

## 常见用户误解，需要主动纠正

| 用户以为 | 实际 |
|---|---|
| "设备上要跑大模型" | 模型在云端，设备只做通道 |
| "要自己写 MQTT" | SDK 全包了 |
| "开 AICHAT 就有语音" | 无实现，改了编译失败 |
| "连云要写很多代码" | 改 2 个宏 + 5 步调用 |
| "申请账号就会自动连上" | 网络必须可用；首次没有已保存 Wi-Fi 配置时还需完成 BLE 配网 |
