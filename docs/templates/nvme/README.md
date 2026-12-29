# NVMe 检测：{{PROJECT_NAME}}

在 PI M2 Debian 上进入可执行文件所在目录：

```sh
./{{PROJECT_NAME}}
```

无需参数。已识别 SSD 时，预期输出类似 `nvme0n1: 型号, 容量 GB (... 512-byte sectors)`；未枚举到命名空间时打印 `No NVMe namespace detected` 并返回非零。未识别时可先用 `lsblk` 查看，再跑 PCIe 枚举 Demo。

程序只读 sysfs，不挂载、不格式化、不写盘。M2 的 PCIe 接口由 NVMe SSD 和 5G 模组二选一；使用 NVMe 演示前先确认已正确安装 SSD。
