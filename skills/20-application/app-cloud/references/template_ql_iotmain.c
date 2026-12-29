/*
 * QTH 连云 + 云端大模型交互 - 完整可编译模板
 *
 * 用途：替换模组包里的 qth_app/Ql_iotMain.c
 * 说明：本文件已在 x86 交叉编译环境下实测通过（零错误）。
 *
 * 需要填写：下面 MY_PK / MY_PS 两个宏；首次无已保存网络配置时还需完成 BLE 配网
 *
 * 编译约束（SDK 强制）：
 *   -std=gnu89  → 变量声明必须放在语句块最前面
 *   -Werror -Wextra -Wshadow -Wcast-align → 零告警
 *   未使用参数 → UNUSED(x)
 */

#include "qth_core.h"
#include "qth_config.h"
#include "qth_errorCode.h"
#include "qth_dev.h"
#include "qth_bus.h"
#include "qhal_types.h"
#include "qhal_system.h"
#include "qhal_thread.h"
#include "quos_kernel.h"
#include "quos_ansic.h"
#include "quos_log.h"

#include <string.h>

#define APPS_OPEN LL_DBG

/* ============================================================
 * ★★★ 唯一需要修改的地方 ★★★
 *
 * 向移远申请到的云平台账号：
 *   一型一密（推荐，全批次共用）：只需 PK + PS
 *   一机一密（每台唯一）：还需 DK + DS，改用 Qth_configSetODOSInfo
 *
 * ⚠️ 下面是占位符；必须替换为申请到的真实凭据才能连接。
 * ⚠️ 不要把真实账号提交到公开仓库。
 * ============================================================ */
#define MY_PK   "YOUR_PK_HERE"  /* 必须替换为申请到的产品 Key */
#define MY_PS   "YOUR_PS_HERE"  /* 必须替换为申请到的产品 Secret */

/* ============================================================
 * 业务配置
 * ============================================================ */
/* 连云成功后自动上报的第一条数据 */
#define HELLO_TEXT          "device online"

/* 状态打印周期（毫秒） */
#define STATUS_PRINT_MS     (30 * 1000)

/* 下行缓冲区大小 */
#define DOWNLINK_BUF_SIZE   1024

/* 是否启用演示：连云后立即上报一条文本 */
#define DEMO_SEND_ON_CONNECT 1

/* ------------------------------------------------------------
 * 下行数据回调（云端 → 设备）
 *
 * 云端通过透传下发的数据会进到这里。
 * 如果云端接了大模型，大模型的回复就是从这进来的。
 * ------------------------------------------------------------ */
static void transRecvCb(quint8_t *value, quint32_t valLen)
{
    char buf[DOWNLINK_BUF_SIZE];

    if (value == NULL || valLen == 0)
    {
        Quos_logPrintf(APPS_OPEN, LL_WARN, "收到空下行数据");
        return;
    }

    /* 只打印，不假设内容是文本 */
    Quos_logPrintf(APPS_OPEN, LL_INFO,
                   "=== 收到下行数据，%u 字节 ===", valLen);

    /* 如果是文本且不超长，打印内容便于调试 */
    if (valLen < DOWNLINK_BUF_SIZE)
    {
        /* 注意：SDK 没有 Quos_memcpy，只有 Quos_strcpy，二进制数据用 memcpy */
        memcpy(buf, value, valLen);
        buf[valLen] = '\0';
        Quos_logPrintf(APPS_OPEN, LL_INFO, "下行内容: %s", buf);
    }
    else
    {
        Quos_logHexDump(APPS_OPEN, LL_INFO, "下行数据", value, valLen);
    }

    /* TODO: 在这里接入业务逻辑
     *   - 如果是大模型返回的文本 → 显示 / 播报
     *   - 如果是控制指令 → 执行动作
     */
}

/* ------------------------------------------------------------
 * 连云事件回调
 *
 * ★ 最重要的判断：Qth_devStart() 返回 OK ≠ 已连云
 *   真正的上线信号是 QTH_DEV_EVENT_DMP_CONNECT + OPRT_OK
 * ------------------------------------------------------------ */
static void devEventCb(Qth_devEvent_e event, oprt_ret result)
{
    Quos_logPrintf(APPS_OPEN, LL_DBG, "dev event:%u result:%d", event, result);

    if (QTH_DEV_EVENT_DMP_CONNECT != event)
    {
        return;
    }

    if (OPRT_OK == result)
    {
        Quos_logPrintf(APPS_OPEN, LL_INFO, "=== 已连云 ===");

#if DEMO_SEND_ON_CONNECT
        {
            oprt_ret ret;

            /* 透传上行：SDK 内部完成 MQTT 打包、TLS、发送、重试 */
            ret = Qth_cmdSendTrans(QTH_SEND_AT_LEAST_ONCE,
                                   (quint8_t *)HELLO_TEXT,
                                   (quint32_t)Quos_strlen(HELLO_TEXT),
                                   NULL, NULL);
            Quos_logPrintf(APPS_OPEN, LL_INFO,
                           "上报告警文本 ret:%d", ret);
        }
#endif
    }
    else
    {
        /* 连云失败：账号错、设备未注册、网络不通都会走这里 */
        Quos_logPrintf(APPS_OPEN, LL_ERR,
                       "=== 连云失败 result:%d ===", result);
        Quos_logPrintf(APPS_OPEN, LL_ERR, "按顺序检查:");
        Quos_logPrintf(APPS_OPEN, LL_ERR, "  1. PK/PS 是否正确（逐字符核对）");
        Quos_logPrintf(APPS_OPEN, LL_ERR, "  2. 设备是否已在云平台注册");
        Quos_logPrintf(APPS_OPEN, LL_ERR, "  3. 板子能否上网（ping/DNS）");
        Quos_logPrintf(APPS_OPEN, LL_ERR, "  4. 系统时间是否正确（TLS 证书校验）");
    }
}

/* ------------------------------------------------------------
 * 应用主线程
 * ------------------------------------------------------------ */
static Qhal_threadRet_t qth_main(void *arg)
{
    oprt_ret ret = OPRT_OK;
    Qth_eventCb_t event_cb = {0};

    UNUSED(arg);

    /* ---------- 步骤 1：初始化设备管理 ---------- */
    ret = Qth_devInit();
    if (OPRT_OK != ret)
    {
        Quos_logPrintf(APPS_OPEN, LL_ERR, "Qth_devInit 失败: %d", ret);
        QHAL_THREAD_END;
    }

    /* ---------- 步骤 2：填账号（★核心） ----------
     * 一机一密改这一行：
     *   Qth_configSetODOSInfo(MY_PK, MY_PS, MY_DK, MY_DS); */
    ret = Qth_configSetProductInfo(MY_PK, MY_PS);
    if (OPRT_OK != ret)
    {
        Quos_logPrintf(APPS_OPEN, LL_ERR,
                       "填账号失败: %d，检查 PK/PS", ret);
        QHAL_THREAD_END;
    }
    Quos_logPrintf(APPS_OPEN, LL_INFO, "账号参数已设置");

    /* ---------- 步骤 3：挂回调（必须在 Start 之前） ---------- */
    event_cb.devEventCb = devEventCb;
    event_cb.transRecvCb = transRecvCb;
    ret = Qth_configSetEventCb(event_cb);
    if (OPRT_OK != ret)
    {
        Quos_logPrintf(APPS_OPEN, LL_ERR, "挂回调失败: %d", ret);
        QHAL_THREAD_END;
    }

    /* ---------- 步骤 4：启动 ----------
     * SDK 自动完成：配网 → 连路由 → DNS → TLS → MQTT → 订阅 */
    ret = Qth_devStart();
    if (OPRT_OK != ret)
    {
        Quos_logPrintf(APPS_OPEN, LL_ERR, "Qth_devStart 失败: %d", ret);
        QHAL_THREAD_END;
    }
    Quos_logPrintf(APPS_OPEN, LL_INFO,
                   "启动完成，等待连云事件（首次可能需要配网）");

    /* ---------- 步骤 5：主循环 ---------- */
    {
        quint32_t tick = 0;

        for (;;)
        {
            Qhal_system_sleepMs(1000);
            tick += 1000;

            if (tick >= STATUS_PRINT_MS)
            {
                Qth_devStatus_e status = QTH_DEV_STATUS_SLIENT;

                tick = 0;
                ret = Qth_devGetStatus(&status);
                if (OPRT_OK == ret)
                {
                    Quos_logPrintf(APPS_OPEN, LL_INFO,
                                   "云状态:%d %s", status,
                                   (QTH_DEV_STATUS_CONNECTED_DMP == status)
                                       ? "(已连云)" : "(未连云)");
                }
            }
        }
    }

    return NULL;
}

/* ------------------------------------------------------------
 * 进程入口所需的线程创建
 * ------------------------------------------------------------ */
void qthsdk_main(void)
{
    Qhal_thread_t thread;

    Qhal_thread_create(&thread, "qth_main", 1024 * 4,
                       QHAL_THREAD_PRIO_MID, qth_main, NULL);
}
