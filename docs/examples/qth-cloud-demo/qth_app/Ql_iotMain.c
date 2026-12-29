/*
 * QTH 连云示例 - 最小闭环
 *
 * 用途：替换模组包里的 qth_app/Ql_iotMain.c
 * 场景：填认证参数 → Qth_devStart() → 等待 DMP 上线事件 → 发一条透传数据
 *
 * ★ 凭据来自运行时配置，源码无密钥。
 *   默认配置文件 /opt/qth/qth.conf，格式见 README。
 *
 * 编译约束（SDK 强制）：
 *   -std=gnu89       变量声明必须放在语句块最前面
 *   -Werror -Wextra -Wshadow       零告警
 *   未使用参数用 UNUSED(x)
 */

#include <stdio.h>
#include <string.h>

#include "qth_core.h"
#include "qth_config.h"
#include "qth_dev.h"
#include "qth_bus.h"
#include "qth_errorCode.h"
#include "qhal_types.h"
#include "qhal_system.h"
#include "qhal_thread.h"
#include "quos_ansic.h"
#include "quos_log.h"

#define APPS_OPEN LL_DBG

/* ---------------- 可调参数 ---------------- */

#define QTH_CFG_PATH        "/opt/qth/qth.conf"
#define QTH_STATUS_PRINT_MS (30 * 1000)
#define QTH_HELLO_TEXT      "device online"
#define QTH_LINE_MAX        (512)

/* ---------------- 运行时配置 ---------------- */

typedef struct
{
    char pk[128];
    char ps[256];
    char dk[128];
    char ds[256];
    qbool useOdos;
} Qth_appCfg_t;

/* ============================================================
 * 配置读取
 * ============================================================ */

static void qthTrim(char *s)
{
    quint32_t len = 0;

    if (NULL == s)
    {
        return;
    }

    len = Quos_strlen(s);
    while (len > 0)
    {
        char c = s[len - 1];

        if ('\r' == c || '\n' == c || ' ' == c || '\t' == c)
        {
            s[len - 1] = '\0';
            len--;
        }
        else
        {
            break;
        }
    }
}

static qbool qthCopyField(char *dst, quint32_t dstSize, const char *src)
{
    quint32_t len = 0;

    if (NULL == dst || NULL == src || 0 == dstSize)
    {
        return FALSE;
    }

    len = Quos_strlen(src);
    if (len >= dstSize)
    {
        return FALSE;
    }

    (void)Quos_strncpy(dst, src, (qint32_t)dstSize);
    dst[dstSize - 1] = '\0';
    return TRUE;
}

static qbool qthLoadCfg(Qth_appCfg_t *cfg, char *err, quint32_t errSize)
{
    FILE *fp = NULL;
    char line[QTH_LINE_MAX];
    qbool ok = TRUE;

    (void)Quos_memset(cfg, 0, (quint32_t)sizeof(*cfg));
    err[0] = '\0';

    fp = fopen(QTH_CFG_PATH, "r");
    if (NULL == fp)
    {
        (void)snprintf(err, errSize, "打不开配置文件 %s", QTH_CFG_PATH);
        return FALSE;
    }

    while (NULL != fgets(line, (int)sizeof(line), fp))
    {
        char *eq = NULL;

        qthTrim(line);
        if ('\0' == line[0] || '#' == line[0])
        {
            continue;
        }

        eq = Quos_strchr(line, '=');
        if (NULL == eq)
        {
            continue;
        }

        *eq = '\0';
        qthTrim(line);
        qthTrim(eq + 1);

        if (0 == Quos_strcmp(line, "pk"))
        {
            ok = qthCopyField(cfg->pk, sizeof(cfg->pk), eq + 1);
        }
        else if (0 == Quos_strcmp(line, "ps"))
        {
            ok = qthCopyField(cfg->ps, sizeof(cfg->ps), eq + 1);
        }
        else if (0 == Quos_strcmp(line, "dk"))
        {
            ok = qthCopyField(cfg->dk, sizeof(cfg->dk), eq + 1);
        }
        else if (0 == Quos_strcmp(line, "ds"))
        {
            ok = qthCopyField(cfg->ds, sizeof(cfg->ds), eq + 1);
        }
        else if (0 == Quos_strcmp(line, "mode"))
        {
            cfg->useOdos = (0 == Quos_strcmp(eq + 1, "odos")) ? TRUE : FALSE;
            ok = TRUE;
        }
        else
        {
            ok = TRUE;
        }

        if (!ok)
        {
            (void)snprintf(err, errSize, "配置项 %s 过长", line);
            (void)fclose(fp);
            return FALSE;
        }
    }

    (void)fclose(fp);

    if ('\0' == cfg->pk[0] || '\0' == cfg->ps[0])
    {
        (void)snprintf(err, errSize, "pk/ps 必须配置");
        return FALSE;
    }

    if (cfg->useOdos && ('\0' == cfg->dk[0] || '\0' == cfg->ds[0]))
    {
        (void)snprintf(err, errSize, "mode=odos 时必须配置 dk/ds");
        return FALSE;
    }

    return TRUE;
}

/* ============================================================
 * 事件回调
 * ============================================================ */

static void devEventCb(Qth_devEvent_e event, oprt_ret result)
{
    Quos_logPrintf(APPS_OPEN, LL_DBG, "dev event:%u result:%d", event, result);

    if (QTH_DEV_EVENT_DMP_CONNECT != event)
    {
        return;
    }

    if (OPRT_OK == result)
    {
        oprt_ret ret = OPRT_OK;

        Quos_logPrintf(APPS_OPEN, LL_INFO, "=== 已连云 ===");

        ret = Qth_cmdSendTrans(QTH_SEND_AT_LEAST_ONCE,
                               (quint8_t *)QTH_HELLO_TEXT,
                               (quint32_t)Quos_strlen(QTH_HELLO_TEXT),
                               NULL, NULL);
        Quos_logPrintf(APPS_OPEN, LL_INFO, "透传上报 ret:%d", ret);
    }
    else
    {
        Quos_logPrintf(APPS_OPEN, LL_ERR, "=== 连云失败 result:%d ===", result);
        Quos_logPrintf(APPS_OPEN, LL_ERR, "检查: 1) pk/ps 2) 设备是否已注册 3) 网络 4) 系统时间");
    }
}

/* ============================================================
 * 主流程
 * ============================================================ */

static Qhal_threadRet_t qth_main(void *arg)
{
    Qth_appCfg_t cfg;
    Qth_eventCb_t eventCb;
    char err[160];
    oprt_ret ret = OPRT_OK;
    quint32_t tick = 0;

    UNUSED(arg);

    (void)Quos_memset(&eventCb, 0, (quint32_t)sizeof(eventCb));

    ret = Qth_devInit();
    if (OPRT_OK != ret)
    {
        Quos_logPrintf(APPS_OPEN, LL_ERR, "Qth_devInit 失败: %d", ret);
        QHAL_THREAD_END;
    }

    if (!qthLoadCfg(&cfg, err, sizeof(err)))
    {
        Quos_logPrintf(APPS_OPEN, LL_ERR, "配置错误: %s", err);
        Quos_logPrintf(APPS_OPEN, LL_ERR, "请按 README 创建 %s", QTH_CFG_PATH);
        QHAL_THREAD_END;
    }

    if (cfg.useOdos)
    {
        ret = Qth_configSetODOSInfo(cfg.pk, cfg.ps, cfg.dk, cfg.ds);
    }
    else
    {
        ret = Qth_configSetProductInfo(cfg.pk, cfg.ps);
    }

    if (OPRT_OK != ret)
    {
        Quos_logPrintf(APPS_OPEN, LL_ERR, "设置认证参数失败: %d", ret);
        QHAL_THREAD_END;
    }

    Quos_logPrintf(APPS_OPEN, LL_INFO,
                   "认证参数已设置（%s）", cfg.useOdos ? "ODOS" : "OTOS");

    eventCb.devEventCb = devEventCb;
    ret = Qth_configSetEventCb(eventCb);
    if (OPRT_OK != ret)
    {
        Quos_logPrintf(APPS_OPEN, LL_ERR, "注册回调失败: %d", ret);
        QHAL_THREAD_END;
    }

    ret = Qth_devStart();
    if (OPRT_OK != ret)
    {
        Quos_logPrintf(APPS_OPEN, LL_ERR, "Qth_devStart 失败: %d", ret);
        QHAL_THREAD_END;
    }

    Quos_logPrintf(APPS_OPEN, LL_INFO,
                   "启动完成，等待 DMP 事件；首次无 Wi-Fi 配置时会开启 BLE 配网");

    for (;;)
    {
        Qhal_system_sleepMs(1000);
        tick += 1000;

        if (tick >= QTH_STATUS_PRINT_MS)
        {
            Qth_devStatus_e status = QTH_DEV_STATUS_SLIENT;

            tick = 0;
            ret = Qth_devGetStatus(&status);
            if (OPRT_OK == ret)
            {
                Quos_logPrintf(APPS_OPEN, LL_INFO, "云状态:%d %s",
                               status,
                               (QTH_DEV_STATUS_CONNECTED_DMP == status)
                                   ? "(已连云)" : "(未连云)");
            }
        }
    }

    return NULL;
}

void qthsdk_main(void)
{
    Qhal_thread_t thread;

    (void)Qhal_thread_create(&thread, "qth_main", 1024 * 4,
                             QHAL_THREAD_PRIO_MID, qth_main, NULL);
}
