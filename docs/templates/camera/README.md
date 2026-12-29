# 摄像头抓图：{{PROJECT_NAME}}

在 PI M2 Debian 上进入可执行文件所在目录。先查看完整参数，再确认采集节点：

```sh
./{{PROJECT_NAME}} --help
v4l2-ctl --list-devices
```

MIPI 摄像头应选择已确认链路的 ISP 主采集节点 `rkisp_mainpath`，不能把统计节点当作图像节点。下面以已确认支持 1920×1080、NM12 的 `/dev/video33` 为例；实际节点和格式需要根据 `v4l2-ctl -d /dev/video33 --list-formats-ext` 的结果调整：

```sh
out=$(mktemp -d /tmp/camera-demo.XXXXXXXX)
./{{PROJECT_NAME}} --device /dev/video33 --format nv12m --width 1920 --height 1080 \
  --frames 1 --output-dir "$out"
ls "$out"
```

预期生成 `frame0.png` 和 `frame0.txt`，打印 `Done: captured=1`。用 `--output nv12` 改存原始帧；`--format` 仅选择 V4L2 采集格式。输出目录须已存在，不覆盖旧文件。想在电脑查看图片，从电脑执行 `adb pull` 并传入板端文件的实际路径。本示例不实时预览。
