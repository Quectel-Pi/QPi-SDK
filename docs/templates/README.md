# Quectel PI M2 Demo 使用指南

以下示例以 PI M2 Debian 为目标。按表选模板，在 SDK 根目录生成并交叉编译，不能直接编译带占位符的模板目录：

```bash
source build.sh
newapp my_demo hello
buildapp projects/my_demo
```

以构建日志中的「Debian 应用构建目录」为准，产物名等于 `newapp` 的项目名（这里是 `my_demo`）。生成的 `projects/my_demo/README.md` 也会使用这个名字，包含板端运行方法。

先用 `adb devices -l` 确认只有一台在线的目标板，再在电脑端部署。将 `BUILD_DIR` 中的值替换成日志中的实际目录：

```bash
BUILD_DIR='/实际的构建目录'
adb shell 'tr "\000" "\n" < /proc/device-tree/compatible'
# 输出须包含 quectel,pi-m2-rk3576，再继续：
OUT=$(adb shell mktemp -d /tmp/qpi-demo.XXXXXXXX) &&
  printf '板端目录: %s\n' "$OUT" &&
  adb push "$BUILD_DIR/my_demo" "$OUT/my_demo" &&
  adb shell "cd '$OUT' && chmod +x ./my_demo && ./my_demo"
```

最后一条以 Hello World 为例；其他模板要按各自说明给 `./my_demo` 加参数。需要交互操作或按 Ctrl+C 时，可用 `adb shell` 进入板端，再切换到上面打印或记录的 `$OUT` 目录运行。需要设备访问权限时，先确认当前用户、设备节点及权限；不要为了示例修改系统权限。只发布二进制时，建议把生成工程的 README 一并交付。

| 模板 | 如何运行 | 用途 |
|---|---|---|
| [hello](hello/README.md) | 无参数 | 验证交叉编译和部署 |
| [gpio](gpio/README.md) | GPIO chip 与行偏移 | 默认读取一次输入 |
| [pwm](pwm/README.md) | 无参数 | 限时点亮板载 LED |
| [i2c](i2c/README.md) | 总线号、7 位地址、8 位寄存器 | 读取已确认的外接器件 |
| [serial](serial/README.md) | UART 设备路径 | 原样回显串口数据 |
| [camera](camera/README.md) | 采集节点及可选尺寸、格式 | 默认保存 PNG，支持 `--help` |
| [network](network/README.md) | IPv4 地址和端口 | TCP 请求/响应 |
| [nvme](nvme/README.md) | 无参数 | 只读查看 SSD 型号和容量 |
| [pcie](pcie/README.md) | 无参数 | 枚举 PCIe 设备 |
| [rtc](rtc/README.md) | 无参数 | 默认读取 RTC |
| [sysinfo](sysinfo/README.md) | 无参数 | 显示系统状态 |
| [thread](thread/README.md) | 无参数 | 展示线程创建和回收 |
