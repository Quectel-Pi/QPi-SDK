# M2-Linux 350V01 增量定制

- 本目录为 M2-Linux 专用输入，与同级 `overlay-debian/` 隔离；脚本不会扫描父目录或自动合并另一系统的文件。
- 目录结构对应 rootfs 根目录。普通文件或符号链接在打包时新增/覆盖到相应位置，例如 `etc/hello.txt` → `/etc/hello.txt`。
- `buildm2linux` 编译仓库内核及配套模块，再应用本目录；`buildm2linux rootfs` 仅定制基线 rootfs，保留基线 boot 和模块。
- `REMOVE.txt` 每行写一个 rootfs 绝对路径；支持 `#` 注释，只删除文件或空目录。配套模块先安装，用户覆盖其次，删除清单最后执行；README 和 REMOVE 清单本身不写入 rootfs。
- 可用 `QPI_M2_LINUX_OVERLAY_DIR` 指定自定义目录。旧默认路径已迁移，不要继续往 `overlays/m2-linux/` 添加文件。
- U-Boot、recovery 和用户态软件包版本复用基线，不提供其源码构建；新增用户态 ABI 依赖需另外提供。
- 下载输入保留在 `prebuilds/`；最终固件平铺输出到 `build/m2-linux/firmware/`。

## 软链接与删除示例

在 SDK 根目录执行（示例链接路径应尚不存在）：

```bash
source build.sh
mkdir -p overlay/overlay-linux/opt/myapp
ln -s releases/v1 overlay/overlay-linux/opt/myapp/current
```

将待删除的 rootfs 绝对路径写入本目录 `REMOVE.txt`，例如：

```text
# 文件、软链接或空目录；不存在则记录并跳过
/opt/myapp/old.conf
/opt/myapp/old-link
```

不支持通配符和非空目录递归删除；拒绝根目录、含 `..`、双引号、反斜线或换行的路径。清单本身不能是软链接，不要删除启动或硬件运行必需文件。

```bash
buildm2linux rootfs
debugfs -R 'stat /opt/myapp/current' build/m2-linux/firmware/rootfs.img
debugfs -R 'stat /opt/myapp/old.conf' build/m2-linux/firmware/rootfs.img
```

有内核/模块变化时改用 `buildm2linux`。链接目标按板端解释（支持相对、绝对及悬空链接），镜像内父目录软链接也在镜像内解析，不访问宿主机目标。第一项应为软链接且目标正确，第二项应不存在。普通文件用 dump/cmp 另验，镜像验证不代替上板测试。