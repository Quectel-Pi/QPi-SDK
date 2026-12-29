# PWM 点亮板载 LED：{{PROJECT_NAME}}

在 PI M2 Debian 上进入可执行文件所在目录，确保 LED PWM 通道空闲、当前用户有权操作 PWM sysfs：

```sh
./{{PROJECT_NAME}}
```

默认按设备标识 `27330000.pwm` 自动找板载 LED，使用通道 0、1 kHz、10% 占空比。屏幕会打印 `enabled`、周期和占空时间，LED 最多点亮约 10 秒；也可按 Ctrl+C，程序会关闭并释放自己申请的通道。

没有运行时参数。要调整周期或占空比，在生成工程 `main.c` 修改 `PERIOD_NS`（纳秒）或 `DUTY_PERCENT` 后重编译。非默认通道还需核实 `PWM_CHIP`、`PWM_CHANNEL` 和实际引脚复用。**不要把此示例用于风扇或背光**；板载风扇的 PWM 控制器会被程序拒绝。遇到通道忙，不要强制解除占用。
