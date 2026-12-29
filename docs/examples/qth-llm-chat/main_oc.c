/*
 * QTH 云端大模型对话示例 - 进程入口
 *
 * 只负责信号处理和创建业务线程，业务在 qth_app/Ql_iotMain.c。
 * 本文件通常不需要修改。
 */

#include <stdio.h>
#include <unistd.h>
#include <signal.h>

#include "qhal_sdk_config.h"

extern void qthsdk_main(void);

int main(void)
{
    /* 网络写失败时不要让进程被 SIGPIPE 杀掉 */
    signal(SIGPIPE, SIG_IGN);

    qthsdk_main();

    /* qthsdk_main 只负责起线程，主线程在此常驻 */
    while (1)
    {
        sleep(100);
    }

    return 0;
}
