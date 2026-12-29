---
name: app-ai
description: "Quectel PI M2 NPU / RKNN AI 推理开发：核实 librknnrt、模型和开发依赖，区分本地推理与 rknn_server 远程调试，验证 YOLO demo、rknn_benchmark、onnx 转 rknn、C/Python 推理及摄像头识别。WHEN: NPU, RKNN, rknn_server, librknnrt, rknn_api.h, rknn_yolov5_demo, rknn_benchmark, onnx to rknn, YOLO, AI 推理, 模型转换, 目标检测, 人脸识别, AI 摄像头, 推理慢, 精度不对. DO NOT USE FOR: 仅拍照显示（app-media）、推流（app-video）、普通交叉编译（app-build）。"
license: MIT
metadata:
  author: GitHub Copilot
  version: "2.1.0"
  board: Quectel PI M2 (RK3576 / QSM610ZAP-WF)
---

# NPU / RKNN：先核实依赖，再逐级验证

## 1. 事实边界与只读发现

- 先确认 Debian 或 M2-Linux、板端内核/NPU 驱动及 runtime 版本；两套 sysroot 不混用。
- 当前 Debian sysroot **有**运行库和 demo，**没有 rknn_api.h**。有动态库不等于能编译 RKNN 应用；Python binding、模型转换工具也不能假定已安装。
- 当前 sysroot 存在 RK3576 模型资源（包括 YOLOv5 和 MobileNet），但不保证每版板端镜像都带。先枚举，不下载到猜测的路径。
- 本地 C 应用直接通过 librknnrt 调驱动，不以 rknn_server 为必要前提。rknn_server 用于 toolkit 的远程连接/调试；不要为本地推理失败盲目启动后台循环。

板端只读检查（节点不存在或权限不足应记录，不自动挂载 debugfs）：

```bash
uname -a
dmesg | grep -i rknpu
cat /sys/kernel/debug/rknpu/version
cat /sys/kernel/debug/rknpu/load
find /usr/lib /lib -name 'librknnrt.so*' 2>/dev/null
command -v rknn_yolov5_demo rknn_benchmark rknn_common_test rknn_server
find /usr/share/model -type f -name '*.rknn' 2>/dev/null
```

主机只读检查：检查所选 sysroot 中的运行库、头文件、模型及 ELF 架构；不要执行 sysroot 内的 ARM demo 来读取帮助。

## 2. 已有 demo 的验证顺序

1. 在目标板查看该版本 demo 的帮助，确认模型、图片、预处理选项和输出路径。
2. 当前 sysroot 的 rknn_yolov5_demo 内嵌 usage 是四个参数：模型、输入图片、resize/letterbox、输出图片；**不是通用的两个参数调用**。选项具体取值仍以该版本帮助/对应源码为准。
3. 选择面向 RK3576、与 demo 输出解码逻辑相配套的模型和标签。模型路径、测试图片及可写输出目录逐项核实。
4. 用户要求运行后才做单张图验证；先检查返回码和输出，再测多次预热后的耗时。rknn_benchmark 也先核实实际 usage，不保证只接受一个参数。
5. 报告工具/runtime/driver 版本、模型来源、输入输出张量、耗时统计和结果，不把“文件存在”写成“上板通过”。

## 3. 自己的模型与程序

### 模型转换（开发主机）

- 先取得官方匹配版本的 RKNN-Toolkit2，确认其支持的主机架构、Python 版本及 RK3576 target；在**独立虚拟环境**安装匹配 wheel/锁定依赖。禁止裸 pip 或绕过系统包保护。
- 依据官方兼容矩阵检查 toolkit/runtime/driver；不是凭版本字符串必须完全相同来判断兼容。
- 明确 ONNX opset、输入 shape/layout、RGB/BGR、归一化由谁执行、校准数据及量化方式。每一步 load/config/build/export 都检查返回值，失败即停止并释放 RKNN 对象。
- RK3576 target 不代表任意 YOLO 模型都可套同一后处理。转换后先对相同输入比较 PC 基线与板端输出。

### C / Python 应用

- C 开发需要与 runtime 配套的官方 rknn_api.h 和其他开发文件，放在工程依赖目录并记录来源/版本；不伪称 sysroot 已具备。按 [应用编译](../../10-build-deploy/app-build/SKILL.md) 使用所选环境的编译器/wrapper。
- 先用 rknn_query 查询输入输出数量和属性，再按真实尺寸、数据类型、量化参数分配缓冲区；禁止固定一个输入、三个输出的“通用示例”。
- 检查模型读取、rknn_init/query/inputs_set/run/outputs_get 每一步错误；只释放成功取得的输出，所有失败分支释放内存并销毁已建立的 context。
- Python 板端推理先核实官方 Lite runtime wheel 是否支持该板端 Python/架构；没有匹配 wheel 时报告缺依赖，不承诺系统 Python 一定可装。

## 4. 摄像头与性能

先按 [媒体采集](../app-media/SKILL.md) 区分 MIPI ISP、USB UVC 与网络视频。枚举节点/格式 → 得到单帧 → 验证 resize、stride、色彩和布局 → 推理 → 后处理 → 显示或 [推流](../app-video/SKILL.md)。

- io-mode=4 是 V4L2 DMABUF 模式，**不能保证采集、转换、RKNN、显示全链路零拷贝**；需核对 buffer 导入能力、同步和实际内存路径。
- NPU core mask 使用所取得版本头文件提供的接口（如 rknn_set_core_mask），不能说 rknn_init 普遍可指定核；核数/可用 mask 按实际驱动与 API。
- 量化收益取决于模型，不承诺固定倍数。分别测采集、预处理、推理、后处理、传输耗时，并记录温度/频率。
- init 失败还可能是模型损坏、版本、内存或权限问题，不能仅凭一个错误码断言 target 错误。

## 依据与交付

- 历史主机 sysroot 观察到 usr/lib/librknnrt.so、usr/bin/start_rknn.sh、usr/share/model；应在当前 `$SYSROOT` 下重新核实。这些是自动提取资源，不是 Git 交付文件，也不是板端存在性证明。路径规则见 [目录规范](../../../docs/directory-layout.md)。
- 交付需列已取得/缺失的开发文件、模型与许可证、实际编译日志、部署方式及未验证项；没有实板结果就明确标“未上板验证”。
- 相关：[应用编译](../../10-build-deploy/app-build/SKILL.md)、[摄像头硬件](../../50-hardware-facts/camera/SKILL.md)、[性能](../../30-advanced-quality/performance/SKILL.md)。
