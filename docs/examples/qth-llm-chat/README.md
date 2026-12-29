# QTH 云端大模型对话示例（HTTPS + JSON）

在 SH603ZA OCPU 模组上，通过 QTH SDK 内置的 **HTTPS 客户端 + cJSON**，
调用 OpenAI 兼容的 `/v1/chat/completions` 接口，实现终端多轮对话。

> 本示例是**设备端应用代码**，不是"打开某个开关"。
> 大模型服务在云端；设备只负责发 HTTP 请求、收 JSON 回复。

## 你只需要准备三件事

| # | 准备项 | 说明 |
|---|---|---|
| 1 | **可用的 HTTPS 对话接口** | 形如 `https://<host>/v1/chat/completions`，OpenAI 兼容格式 |
| 2 | **API Key** | 由平台方提供；不要写进源码，也不要贴到 AI 对话里 |
| 3 | **CA 证书文件** | 用于校验证书；Linux 上通常是 `/etc/ssl/certs/ca-certificates.crt` |

设备侧还需要**已连通网络**（见文末"网络前置条件"）。

## 快速开始

### 步骤 1：拿到模组包

本示例不附带厂商 SDK。向移远/FAE 索取与你的模组匹配、允许使用的
`SH603ZAR01A01_OCPU_QTH` 包，核对包内 `qthsdk/*_GIT.json`：

```bash
QTH_ZIP=/path/to/vendor/SH603ZAR01A01_OCPU_QTH_BETA202612041712.zip
unzip "$QTH_ZIP" -d ~/qth-work
QTH=/path/to/unpacked/SH603ZAR01A01_OCPU_QTH_BETA202612041712
```

### 步骤 2：替换应用文件

```bash
DEMO=/path/to/QPi-SDK/docs/examples/qth-llm-chat
cp "$DEMO/qth_app/Ql_iotMain.c" "$QTH/qth_app/Ql_iotMain.c"
cp "$DEMO/main_oc.c"             "$QTH/main_oc.c"
```

> 如果原工程改了源文件清单，确认 `qth_app/makefile.mk` 里有
> `SOURCE_FILES += qth_app/Ql_iotMain.c`（包默认已有）。

### 步骤 3：在板端写配置文件

配置文件**不在源码里**，放在板端 `/opt/qth/llm.conf`：

```bash
mkdir -p /opt/qth
cat > /opt/qth/llm.conf <<'EOF'
url=https://your-llm-host/v1/chat/completions
key=请填入平台方提供的Key
model=请填入平台方提供的模型名
ca=/etc/ssl/certs/ca-certificates.crt
system=你是一个简洁的中文助手，回答不超过三句话。
EOF
chmod 600 /opt/qth/llm.conf
```

| 键 | 必填 | 说明 |
|---|---|---|
| `url` | ✅ | 完整 HTTPS 地址，必须带 `https://` |
| `key` | ✅ | API Key，作为 `Authorization: Bearer` 发送 |
| `model` | ✅ | 平台方给的模型标识 |
| `ca` | ✅ | CA 证书文件路径。**不配会被拒绝启动** |
| `system` | ❌ | 系统提示词，可省略 |

> ⚠️ 源码中没有默认 Key。缺任何必填项，程序会打印"配置错误"并退出，
> 不会带着占位符去请求服务端。

### 步骤 4：编译

**板端原生（官方方式）**

```bash
cd "$QTH"
make clean && make OPEN      # 必须带 OPEN
```

**主机交叉编译（已实测）**

```bash
SDK_ROOT=/path/to/QPi-SDK
SDK="$SDK_ROOT/prebuilds/linux/app-sdk"
SYS="$SDK/aarch64-buildroot-linux-gnu/sysroot"
cd "$QTH"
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

两个坑（实测）：

1. **不要传 `CFLAGS=`**，否则覆盖包内 `-DATI=... -DV=...`，报 `'ATI' 未声明`。
2. **`$ORIGIN` 必须写 `\$\$ORIGIN`**，否则 rpath 被 shell 吃成 `RIGIN`。

### 步骤 5：部署

rpath 是 `$ORIGIN/../qthsdk/extdeps/...`，因此程序放 `bin/`、依赖放 `qthsdk/`：

```bash
ssh root@<板子IP> 'mkdir -p /opt/qth/bin /opt/qth/qthsdk'
scp .output/qth_linux.bin root@<板子IP>:/opt/qth/bin/
scp -r qthsdk/extdeps root@<板子IP>:/opt/qth/qthsdk/
scp /path/to/llm.conf root@<板子IP>:/opt/qth/llm.conf
ssh root@<板子IP> 'chmod +x /opt/qth/bin/qth_linux.bin && /opt/qth/bin/qth_linux.bin'
```

### 步骤 6：对话

```
模型: your-model
接口: https://your-llm-host/v1/chat/completions
你> 用一句话解释什么是 MQTT
AI> MQTT 是一种轻量级发布/订阅消息协议...
你> /exit
```

- 输入问题回车发送；`/exit` 或 `Ctrl+D` 退出
- 程序保留最近 6 轮上下文随请求一起发送

## 这个示例做了什么

```
stdin 读问题
   → cJSON 组装 {model, messages[], stream:false}
   → Quos_urlAnalyze + Qhal_socket_gethostbyname 解析域名
   → 读取 CA PEM，填入 Quos_connectSslKey_t(X509)
   → Quos_httpRequest("POST", https://...)  ← SDK 内部完成 TLS/MQTT 之外的 HTTP
   → 回调按 HTTP 状态码 + Content-Length 收敛响应体
   → cJSON 取 choices[0].message.content
   → 打印并压入历史
```

## 关键实现点（改代码前必读）

| 事项 | 事实 |
|---|---|
| **TLS 必须给 CA** | SDK 在未提供 CA 时把 `authmode` 设为不校验。示例强制要求 `ca` 配置 |
| **`errCode` 是 HTTP 状态码** | 厂商 OTA 代码按 `200/206` 判断，本示例只接受 `200` |
| **必须 `stream:false`** | 示例不解析 SSE；`stream:true` 会拿到无法解析的分片 |
| **响应体上限 64 KB** | 超出直接失败，不会静默截断 |
| **无 Content-Length 时** | 收到数据后静默 3 s 视为结束；长回复建议服务端返回 Content-Length |
| **回调不能阻塞** | 回调运行在 socket 任务上下文，只做内存拼接 |
| **`cid` 参数** | Linux 平台实现里被忽略，传 0 即可 |
| **`payload` 生命周期** | 请求发起后可释放；SDK 内部会复制 path |

## 常见失败

| 现象 | 原因 |
|---|---|
| `打不开配置文件 /opt/qth/llm.conf` | 未部署配置，或路径不对 |
| `缺少 ca（HTTPS 必须校验证书）` | 配置里没写 `ca` |
| `DNS 解析失败` | 设备无网络 / DNS 不可用 |
| `服务端返回 HTTP 401` | `key` 错误或过期 |
| `服务端返回 HTTP 404` | `url` 路径不对（常见是漏了 `/v1`） |
| `连接/传输失败，错误码 -19211` | 网络不可达/TLS 握手失败 |
| `回复解析失败` | 服务端返回的不是 OpenAI 兼容结构，或开了流式 |
| `无响应（超时）` | 服务端慢或网络中断（默认 45 s） |

## 网络前置条件

本示例**直接发起 HTTPS**，不再调用 `Qth_devStart()` 的配网流程。因此：

- 设备必须已有可用网络（已有 Wi-Fi 配置并已连接，或有线网络）
- 首次使用若没有保存的 Wi-Fi 凭据，需要先用其他示例/产品配网流程完成 BLE 配网
- 只想连云（不用大模型）请参考 [qth-cloud-demo](../qth-cloud-demo/README.md)

## 我验证了什么

| 项 | 状态 |
|---|---|
| 用 M2 应用 SDK 交叉编译 | ✅ 通过，零错误零警告（`-Werror`） |
| 产物架构 | ✅ `ELF 64-bit LSB, ARM aarch64` |
| RPATH 写入 | ✅ `$ORIGIN/../qthsdk/extdeps/usr/lib/aarch64-linux-gnu` |
| HTTP/JSON/DNS 代码进入产物 | ✅ `Quos_httpRequest`、`Quos_cjsonParse`、`Quos_urlAnalyze`、`Qhal_socket_gethostbyname` |
| 源码无硬编码密钥 | ✅ 已扫描 |
| 配置缺失时拒绝启动 | ✅ 代码路径存在 |
| **实板对话** | ❌ **未验证**：需要真实接口、Key 与已联网设备 |

编译通过只证明代码能用真实 SDK 构建，**不代表已接通任何大模型服务**。
