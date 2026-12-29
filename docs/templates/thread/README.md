# pthread 多线程：{{PROJECT_NAME}}

在 PI M2 Debian 上进入可执行文件所在目录，无需外接硬件或命令行参数：

```sh
./{{PROJECT_NAME}}
```

默认启动 2 个工作线程，各循环 5 次。日志中线程执行顺序可能每次不同；工作线程全部成功回收后打印 `All threads joined. Done!`。

想调整线程数或循环次数，在生成工程 `main.c` 修改 `THREADS` 或 `LOOPS` 后重新编译。
