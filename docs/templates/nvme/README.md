# NVMe 检测：{{PROJECT_NAME}}

在 PI M2 Debian 上进入可执行文件所在目录：

```sh
./{{PROJECT_NAME}}
```

无需参数。已识别 SSD 时，预期输出类似 `nvme0n1: 型号, 容量 GB (... 512-byte sectors)`，不单独列出分区。可用 `lsblk -bd -o NAME,TYPE,SIZE,MODEL` 按字节核对容量；Demo 用十进制 GB。未枚举到命名空间时打印 `No NVMe namespace detected` 并返回非零；无法读取 sysfs 目录、型号或容量时同样返回非零，并单独指出错误。

程序只读 sysfs，不挂载、不格式化、不写盘。M2 的 PCIe 接口由 NVMe SSD 和 5G 模组二选一；使用 NVMe 演示前先确认已正确安装 SSD。
