---
name: app-build
description: "Quectel PI M2 C/C++ 应用创建与交叉编译：12 个内置模板 newapp、buildapp/buildm2linuxapp、任意用户路径工程审计、构建文件与遗漏源文件分析、sysroot 和 pkg-config 链接、部署及链接错误定位。WHEN: new app, newapp, buildapp, cross compile, CMakeLists, Makefile, undefined reference, pkg-config, link library, deploy app, 新建应用, 写个程序, 编译我的代码, 编译这个文件夹, 补全源文件, 找不到头文件, 链接失败, 交叉编译, 模板有哪些. DO NOT USE FOR: 内核固件（sdk-build）、文件预置（sdk-rootfs）、烧录（sdk-flash）。"
license: MIT
metadata:
  author: GitHub Copilot
  version: "3.2.0"
  board: Quectel PI M2 (RK3576 / QSM610ZAP-WF)
---

# 应用创建与交叉编译

## 0. 锁定工程根目录和目标系统

1. **用户给的任意路径就是工程根目录**，可以在 SDK 外；不预设为 app_demo，不复制到固定目录再编。
2. 记录当前改动、已有产物和用户构建说明；确认目标是 Debian 还是 M2-Linux。不清理用户 build 目录、不覆盖已有构建缓存。
3. 递归查看该工程的 CMakeLists、Makefile、构建脚本和源码；排除 .git、生成目录、第三方/vendor 和缓存。按工程实际入口构建，不擅自执行未知脚本。

## 1. 实际入口与环境

依据 [build.sh](../../../build.sh)、[Debian CMake 工具链](../../../tools/cmake/aarch64-m2-debian-toolchain.cmake)、[M2-Linux 应用构建器](../../../tools/build-m2-linux-app.sh)：

| 系统 | 入口 | 输出与限制 |
|---|---|---|
| Debian | SDK 根目录 source build.sh，然后 buildapp 用户路径 | 优先 CMake（build/debian/apps/工程名-路径摘要），否则 Makefile（由其决定输出）；不是自动识别所有构建系统 |
| M2-Linux | source build.sh 后 buildm2linuxapp 用户路径 | 子进程加载独立环境；默认产物 build/m2-linux/app_demo，可用 QPI_M2_LINUX_APP_OUTPUT_DIR 指定；Makefile 必须支持 OUT_DIR |

- Debian 应用优先使用 rootfs GCC 14 wrapper；核实 CC/CXX、SYSROOT、CMAKE_TOOLCHAIN_FILE 及实际缓存。**不要硬编码内核用的 aarch64-none-linux-gnu-gcc 绕过 wrapper**。
- source build.sh 不会安装缺失的工具链或补齐开发包；缺依赖转 [环境准备](../../00-start-here/sdk-env/SKILL.md)。
- 发布版 M2-Linux SDK 的主机工具链另经验证支持 CMake/Ninja、Meson、Autotools/Libtool；但当前 `buildapp` / `buildm2linuxapp` 自动识别流程只覆盖 CMake 与 Makefile。Meson/Autotools 工程须按实际 SDK cross file / `environment-setup` 手动配置交叉构建，不能直接把宿主默认配置当 AArch64 构建。
- Makefile 应真正使用传入的 CC/CXX、CPPFLAGS/CFLAGS/CXXFLAGS、LDFLAGS/LDLIBS，检查实际编译日志；CC ?= gcc 不保证能覆盖 GNU make 的内建 CC=cc。
- 已有 CMake 缓存若来自宿主或另一系统，改用新的独立构建目录并显式传所选 toolchain；不靠删除旧目录解决。

## 2. 模板：真实是 12 个

[模板目录](../../../docs/templates) 当前有 hello、gpio、pwm、i2c、serial、camera、network、nvme、pcie、rtc、sysinfo、thread；camera_demo 是示例工程，**不是第 13 个模板**。

在 SDK 根目录初始化 Debian 环境后，newapp mydemo hello 会创建 projects/mydemo，再用 buildapp 指向该目录；生成工程的 README.md 随模板复制并替换为实际项目名，部署与各模板说明见 [Demo 使用指南](../../../docs/templates/README.md)。docs/examples 只放已整理的参考实例。旧示例工程不会自动搬动，仍可用原路径编译。新建前检查目标未存在；工具依赖也先确认。不得直接编带占位符的模板目录。

模板仅是起点，不代表每种接线和模式均已上板验证。GPIO 需显式指定已核实的 gpiochip 和行偏移；camera 必须指定实际采集节点，默认输出 PNG，可选原始 NV12，构建需要 Debian sysroot 中的 libpng 和 libswscale 开发文件；旧 camera_demo 仍是 RAW10/P5 参考。PWM 默认定位板载 LED，RTC 默认只读，NVMe 模板不挂载或写盘。首次安全冒烟可选 [hello_demo](../../../projects/hello_demo/Makefile) 或 [M2-Linux smoke](../../../docs/examples/m2-linux-smoke/CMakeLists.txt)。

组合工程复用模板前还要审查超时、取消、错误传播和资源释放。I2C 默认不发事务，只有提供已确认的总线、地址和寄存器才单次读取；UART 和 TCP 默认不选择物理设备或远端地址。相机帧采集与画质分开验收。禁止默认扫描内部总线、驱动执行器或将失败计为成功。

## 3. 源文件/链接审计

1. 对照 target、add_subdirectory、条件编译、生成源码、对象库/静态库和 Makefile 规则，定位缺失符号的定义与归属。
2. 文件清单的差集仅是候选，**不是“所有文件都应加入同一目标”**；测试程序、另一个 main、平台替代实现和第三方源码不能盲加。
3. 只把已确认属于目标的源文件加入正确 target；保留原工程组织。CMake 普通 GLOB 不递归，src/**/*.c 也不是可靠的任意深度递归方式；优先显式列文件或正确 add_subdirectory。
4. 头文件通常不需编译；检查 include 路径和声明定义一致性。undefined reference 还可能是漏库、链接顺序、ABI、C/C++ name mangling，而非漏源文件。
5. 修复后只构建用户要求的目标，保存第一处错误及完整命令，不默认重编整套 SDK。

用户明确要求“每模块一个源码文件”时：按模块职责建立 `src/<module>.c`（或 `.cpp`）及配套公开头文件；每个实现文件只实现一个模块，`main.c` 只做应用编排。CMake 显式将模块源文件归属到 library/target，并用接口依赖连接；不要因文件少而把云传输、音频 I/O、会话状态和配置解析合并，也不要把一个模块拆成一堆碎片文件。头文件只放接口/类型，不代替模块实现文件。

## 4. 第三方开发依赖

- 使用选定系统导出的 pkg-config 环境或 wrapper，不能从宿主 /usr/include、/usr/lib 偷用 x86 开发文件。
- Debian 的 pkg-config 搜索包含 sysroot 的 usr/lib/aarch64-linux-gnu/pkgconfig、usr/share/pkgconfig、usr/lib/pkgconfig，见真实工具链文件；不要简化掉 multiarch 路径。
- 分别核对目标架构库、链接名、头文件、.pc/CMake package 和传递依赖。OpenCV、GStreamer、Qt、MPP 都不能只凭运行时存在推断开发包完整。
- **RKNN 当前只有 librknnrt，未提供 rknn_api.h**；先取得配套官方开发头文件，见 [AI](../../20-application/app-ai/SKILL.md)。
- 动态链接通常保持镜像既有 ABI；静态链接需匹配的 .a 及依赖，不能承诺加 -static 就单文件通用运行。

## 5. 验证与部署

1. 用 file/readelf（或环境提供的 READELF）检查目标为 AArch64、ELF interpreter、NEEDED、RPATH/RUNPATH、版本化符号；不对异构可执行文件运行宿主 ldd。
2. “No such file”还可能是动态加载器路径不存在；“Exec format”也要排查架构。以证据区分缺库、缺解释器与 ABI 不匹配。
3. 用户要求上板后，按 [部署验证](../sdk-board-test/SKILL.md) 推到已确认的临时目录，记录启动命令、返回码和输出；非 GUI/外设程序先做最小冒烟。
4. 缺库时优先安装匹配系统包；应用私有依赖放应用自己的 lib 目录，通过受控启动环境/RUNPATH 加载，**不得直接覆盖板端 /usr/lib 或 /lib**，尤其 glibc、GPU/NPU 运行库。
5. 永久预置用 [rootfs](../sdk-rootfs/SKILL.md)，Debian 与 M2-Linux overlay 分开。

交付：明确用户工程路径、系统、实际 target/工具链、改了哪些构建文件、产物真实位置、验证命令与结果；编译成功不等于硬件运行成功。
