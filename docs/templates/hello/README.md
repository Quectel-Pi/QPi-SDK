# Hello World：{{PROJECT_NAME}}

在 PI M2 Debian 上进入可执行文件所在目录，无需外接硬件：

```sh
./{{PROJECT_NAME}}
```

默认先打印 `Hello from {{PROJECT_NAME}}`，再显示系统内核版本、架构和项目名，最后打印 `Done!`。没有运行时参数；要改问候语，请修改生成工程 `main.c` 中的消息后重新用 `buildapp` 编译。
