# M2-Linux 350V01 增量定制

- 本目录为 M2-Linux 专用输入，与同级 `overlay-debian/` 隔离；脚本不会扫描父目录或自动合并另一系统的文件。
- 目录结构对应 rootfs 根目录。普通文件或符号链接在打包时新增/覆盖到相应位置，例如 `etc/hello.txt` → `/etc/hello.txt`。
- `buildm2linux` 编译仓库内核及配套模块，再应用本目录；`buildm2linux rootfs`（兼容参数 `all`）仅定制基线 rootfs，保留基线 boot 和模块。
- `REMOVE.txt` 每行写一个 rootfs 绝对路径；支持 `#` 注释，只删除文件或空目录。配套模块先安装，用户覆盖其次，删除清单最后执行；README 和 REMOVE 清单本身不写入 rootfs。
- 可用 `QPI_M2_LINUX_OVERLAY_DIR` 指定自定义目录。旧默认路径已迁移，不要继续往 `overlays/m2-linux/` 添加文件。
- U-Boot、recovery 和用户态软件包版本复用基线，不提供其源码构建；新增用户态 ABI 依赖需另外提供。
- 下载输入保留在 `prebuilds/`；最终固件平铺输出到 `build/m2-linux/firmware/`。