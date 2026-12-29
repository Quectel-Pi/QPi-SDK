# TCP 请求/响应：{{PROJECT_NAME}}

在 PI M2 Debian 上进入可执行文件所在目录。运行参数依次是服务端的 **IPv4 地址和端口**；服务端必须回包，不能只监听端口。

没有服务器时，可用板端 Python 3 在一个终端启动一次性本地回环服务（端口 8080 须空闲）：

```sh
python3 - <<'PY'
import socket

with socket.socket() as server:
    server.bind(("127.0.0.1", 8080))
    server.listen(1)
    server.settimeout(30)
    with server.accept()[0] as client:
        client.settimeout(3)
        if client.recv(1024):
            client.sendall(b"QPI_DEMO_OK")
PY
```

在另一个板端终端进入可执行文件所在目录，执行：

```sh
./{{PROJECT_NAME}} 127.0.0.1 8080
```

预期打印 `Server reply (11 bytes): QPI_DEMO_OK`。无响应或超时会报错退出。默认没有服务器地址，无参数运行会报用法。连接远端时换成明确获准的测试端点，不要用这个明文示例传密码或令牌。
