# QTH 连云示例（认证参数 → DMP 上线）

最小闭环：填认证参数 → `Qth_devStart()` → 等待上线事件 → 发一条透传数据。

> 只连云、不用大模型。要接大模型对话，看 [qth-llm-chat](../qth-llm-chat/README.md)。

## 前置条件

| # | 条件 | 说明 |
|---|---|---|
| 1 | 移远云账号 | 向移远/FAE 申请，拿到 PK/PS（一型一密）或 PK/PS/DK/DS（一机一密） |
| 2 | 模组包 | 索取匹配的 `SH603ZAR01A01_OCPU_QTH` 包，核对 `_GIT.json` |
| 3 | 设备网络 | 已有可用 Wi-Fi；首次使用需按产品流程完成 BLE 配网 |

## 步骤

### 1. 准备工程

```bash
QTH_ZIP=/path/to/vendor/SH603ZAR01A01_OCPU_QTH_BETA202612041712.zip
unzip "$QTH_ZIP" -d ~/qth-work
QTH=~/qth-work/SH603ZAR01A01_OCPU_QTH_BETA202612041712
DEMO=/path/to/QPi-SDK/docs/examples/qth-cloud-demo
cp "$DEMO/qth_app/Ql_iotMain.c" "$QTH/qth_app/Ql_iotMain.c"
cp "$DEMO/main_oc.c"             "$QTH/main_oc.c"
```

### 2. 板端写配置

```bash
mkdir -p /opt/qth
cat > /opt/qth/qth.conf <<'EOF'
# 一型一密（默认）
mode=otos
pk=填入产品Key
ps=填入产品Secret
EOF
chmod 600 /opt/qth/qth.conf
```

一机一密改成：

```
mode=odos
pk=...
ps=...
dk=...
ds=...
```

> ⚠️ 源码里没有默认账号。缺项时程序会打印"配置错误"并退出。

### 3. 编译

板端原生：

```bash
cd "$QTH"
make clean && make OPEN      # 必须带 OPEN
```

主机交叉编译（已实测）：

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

### 4. 部署与运行

```bash
ssh root@<板子IP> 'mkdir -p /opt/qth/bin /opt/qth/qthsdk'
scp .output/qth_linux.bin root@<板子IP>:/opt/qth/bin/
scp -r qthsdk/extdeps root@<板子IP>:/opt/qth/qthsdk/
scp /path/to/qth.conf root@<板子IP>:/opt/qth/qth.conf
ssh root@<板子IP> 'chmod +x /opt/qth/bin/qth_linux.bin && /opt/qth/bin/qth_linux.bin'
```

## 怎么确认真的连上了

`Qth_devStart()` 返回成功 **不等于** 已连云。看到这两行才算：

```
dev event:2 result:0
=== 已连云 ===
```

- `event:2` = `QTH_DEV_EVENT_DMP_CONNECT`
- `result:0` = `OPRT_OK`
- 状态码 `4` = `QTH_DEV_STATUS_CONNECTED_DMP`

## 常见失败

| 现象 | 原因 |
|---|---|
| `打不开配置文件 /opt/qth/qth.conf` | 未部署配置 |
| `pk/ps 必须配置` | 配置缺项 |
| `=== 连云失败 result:-xxxx` | 凭据错、设备未注册、无网络、系统时间错 |
| 状态一直是 0 | 没有 Wi-Fi 配置，处于 BLE 配网广播中 |
| 启动找不到 glib | rpath 被破坏，检查 `\$\$ORIGIN` 转义 |

## 我验证了什么

| 项 | 状态 |
|---|---|
| 交叉编译 | ✅ 通过（零错误） |
| 产物架构 | ✅ ARM aarch64 |
| 源码无硬编码账号 | ✅ 已扫描 |
| **实板连云** | ❌ **未验证**：需要真实账号与联网设备 |
