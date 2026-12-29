/*
 * QTH OCPU 云端大模型对话示例（HTTPS + JSON）
 *
 * 用途：替换模组包里的 qth_app/Ql_iotMain.c
 * 场景：设备通过 HTTPS 调用 OpenAI 兼容的 /v1/chat/completions 接口，
 *       在终端输入问题、打印模型回复，形成多轮对话。
 *
 * ★ 凭据全部来自运行时配置文件，源码里没有任何密钥。
 *   配置文件默认 /opt/qth/llm.conf，格式见 README。
 *
 * 依赖事实（均已核对 SH603ZA 包内头文件与 libqthsdk.a）：
 *   - Quos_httpRequest() 支持 HTTPS POST，回调 errCode 承载 HTTP 状态码
 *   - 未提供 CA 时 SDK 会把 TLS 降级为不校验，故本示例必须显式配置 CA
 *   - Quos_urlAnalyze() + Qhal_socket_gethostbyname() 负责解析域名
 *   - Quos_cjson* 提供 JSON 构造/解析
 *
 * 编译约束（SDK 强制）：
 *   -std=gnu89       变量声明必须放在语句块最前面
 *   -Werror -Wextra -Wshadow -Wcast-align   零告警
 *   未使用参数用 UNUSED(x)
 */

#include <stdio.h>
#include <string.h>

#include "qth_core.h"
#include "qth_dev.h"
#include "qhal_types.h"
#include "qhal_system.h"
#include "qhal_thread.h"
#include "qhal_mutex.h"
#include "qhal_socket.h"
#include "quos_ansic.h"
#include "quos_cjson.h"
#include "quos_http.h"
#include "quos_log.h"
#include "quos_memory.h"
#include "quos_tools.h"

#define APPS_OPEN LL_DBG

/* ---------------- 可调参数 ---------------- */

#define LLM_CFG_PATH     "/opt/qth/llm.conf"  /* 运行时配置，不含源码 */
#define LLM_BODY_MAX     (64 * 1024)          /* 响应体上限 */
#define LLM_URL_MAX      (512)
#define LLM_KEY_MAX      (256)
#define LLM_MODEL_MAX    (96)
#define LLM_CA_PATH_MAX  (256)
#define LLM_SYS_MAX      (256)
#define LLM_LINE_MAX     (1024)
#define LLM_TURN_MAX     (6)                  /* 保留最近 N 轮上下文 */
#define LLM_TIMEOUT_MS   (45000)              /* 单次请求总超时 */
#define LLM_IDLE_MS      (3000)               /* 无 Content-Length 时的空闲判据 */
#define LLM_POLL_MS      (50)

/* ---------------- 运行时配置 ---------------- */

typedef struct
{
    char url[LLM_URL_MAX];
    char key[LLM_KEY_MAX];
    char model[LLM_MODEL_MAX];
    char caPath[LLM_CA_PATH_MAX];
    char system[LLM_SYS_MAX];
} Llm_cfg_t;

/* ---------------- 单次请求状态 ---------------- */

static Qhal_mutex_t g_lock = NULL;
static char  g_body[LLM_BODY_MAX];
static quint32_t g_bodyLen = 0;
static quint32_t g_expectLen = 0;
static qbool g_haveLen = FALSE;
static qbool g_done = FALSE;
static oprt_ret g_status = 0;
static char  g_hdr[1024];
static qbool g_hdrSeen = FALSE;

/* 对话历史（仅存指针，内容由 calloc 分配） */
static char *g_userHist[LLM_TURN_MAX];
static char *g_asstHist[LLM_TURN_MAX];
static quint32_t g_histCount = 0;

/* 当前待发送的问题，供回调/日志引用 */
static char g_question[LLM_LINE_MAX];

/* ============================================================
 * 配置文件读取
 * ============================================================ */

/* 去掉行尾空白和换行 */
static void llmTrim(char *s)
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

/* 把 src 拷进 dst，超长直接失败（不静默截断关键凭据） */
static qbool llmCopyField(char *dst, quint32_t dstSize, const char *src)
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

/* 返回 TRUE 表示配置完整可用了 */
static qbool llmLoadCfg(Llm_cfg_t *cfg, char *err, quint32_t errSize)
{
    FILE *fp = NULL;
    char line[LLM_LINE_MAX];
    qbool ok = TRUE;

    if (NULL == cfg || NULL == err || 0 == errSize)
    {
        return FALSE;
    }

    (void)Quos_memset(cfg, 0, (quint32_t)sizeof(*cfg));
    err[0] = '\0';

    fp = fopen(LLM_CFG_PATH, "r");
    if (NULL == fp)
    {
        (void)snprintf(err, errSize, "打不开配置文件 %s", LLM_CFG_PATH);
        return FALSE;
    }

    while (NULL != fgets(line, (int)sizeof(line), fp))
    {
        char *eq = NULL;
        char *k = line;
        char *v = NULL;

        llmTrim(line);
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
        v = eq + 1;
        llmTrim(k);
        llmTrim(v);

        if (0 == Quos_strcmp(k, "url"))
        {
            ok = llmCopyField(cfg->url, sizeof(cfg->url), v);
        }
        else if (0 == Quos_strcmp(k, "key"))
        {
            ok = llmCopyField(cfg->key, sizeof(cfg->key), v);
        }
        else if (0 == Quos_strcmp(k, "model"))
        {
            ok = llmCopyField(cfg->model, sizeof(cfg->model), v);
        }
        else if (0 == Quos_strcmp(k, "ca"))
        {
            ok = llmCopyField(cfg->caPath, sizeof(cfg->caPath), v);
        }
        else if (0 == Quos_strcmp(k, "system"))
        {
            ok = llmCopyField(cfg->system, sizeof(cfg->system), v);
        }
        else
        {
            /* 未知键忽略，不当作错误 */
            ok = TRUE;
        }

        if (!ok)
        {
            (void)snprintf(err, errSize, "配置项 %s 过长", k);
            (void)fclose(fp);
            return FALSE;
        }
    }

    (void)fclose(fp);

    if ('\0' == cfg->url[0] || '\0' == cfg->key[0] || '\0' == cfg->model[0])
    {
        (void)snprintf(err, errSize, "url/key/model 必须都配置");
        return FALSE;
    }

    if ('\0' == cfg->caPath[0])
    {
        (void)snprintf(err, errSize, "缺少 ca（HTTPS 必须校验证书）");
        return FALSE;
    }

    return TRUE;
}

/* 读 CA 证书为 NUL 结尾字符串；SDK 内部按 strlen+1 解析 */
static char *llmReadCa(const char *path)
{
    FILE *fp = NULL;
    long size = 0;
    char *buf = NULL;
    size_t got = 0;

    if (NULL == path)
    {
        return NULL;
    }

    fp = fopen(path, "rb");
    if (NULL == fp)
    {
        return NULL;
    }

    if (0 != fseek(fp, 0, SEEK_END))
    {
        (void)fclose(fp);
        return NULL;
    }

    size = ftell(fp);
    if (size <= 0 || size > (long)(64 * 1024))
    {
        (void)fclose(fp);
        return NULL;
    }

    if (0 != fseek(fp, 0, SEEK_SET))
    {
        (void)fclose(fp);
        return NULL;
    }

    buf = (char *)QUOS_CALLOC((quint32_t)size + 1);
    if (NULL == buf)
    {
        (void)fclose(fp);
        return NULL;
    }

    got = fread(buf, 1, (size_t)size, fp);
    (void)fclose(fp);

    if (got != (size_t)size)
    {
        QUOS_FREE(buf);
        return NULL;
    }

    buf[size] = '\0';
    return buf;
}

/* ============================================================
 * HTTP 响应处理
 * ============================================================ */

/* 从响应头里取 Content-Length */
static void llmParseContentLength(const char *hdr)
{
    const char *p = NULL;

    if (NULL == hdr)
    {
        return;
    }

    p = Quos_strstr(hdr, "Content-Length:");
    if (NULL == p)
    {
        return;
    }

    p += Quos_strlen("Content-Length:");
    while (' ' == *p || '\t' == *p)
    {
        p++;
    }

    g_expectLen = (quint32_t)Quos_strtoul(p, NULL, 10);
    if (g_expectLen > 0)
    {
        g_haveLen = TRUE;
    }
}

/*
 * HTTP 回调（运行在 socket 任务上下文，不能阻塞）
 *   errCode : 成功时为 HTTP 状态码（厂商 OTA 代码按 200/206 判断）
 *   retHeader: 响应头
 *   value/valLen: 响应体分片
 */
static qbool llmHttpCb(void *httpFd, oprt_ret errCode,
                       const char *retHeader, const void *value, quint32_t valLen)
{
    UNUSED(httpFd);

    if (NULL == g_lock)
    {
        return FALSE;
    }

    (void)Qhal_mutex_lock(g_lock);

    if (g_done)
    {
        (void)Qhal_mutex_unlock(g_lock);
        return FALSE;
    }

    /* 负数才是传输/连接错误 */
    if (errCode < 0)
    {
        g_status = errCode;
        g_done = TRUE;
        (void)Qhal_mutex_unlock(g_lock);
        return FALSE;
    }

    /* 只接受 2xx；0 视为无效状态 */
    if (errCode < 200 || errCode >= 300)
    {
        g_status = errCode;
        g_done = TRUE;
        (void)Qhal_mutex_unlock(g_lock);
        return FALSE;
    }

    g_status = 200;

    if (NULL != retHeader && !g_hdrSeen)
    {
        (void)Quos_strncpy(g_hdr, retHeader, (qint32_t)sizeof(g_hdr));
        g_hdr[sizeof(g_hdr) - 1] = '\0';
        g_hdrSeen = TRUE;
        llmParseContentLength(g_hdr);
    }

    if (NULL != value && valLen > 0)
    {
        quint32_t space = LLM_BODY_MAX - g_bodyLen;

        if (valLen > space)
        {
            g_status = -1; /* 响应体超限 */
            g_done = TRUE;
            (void)Qhal_mutex_unlock(g_lock);
            return FALSE;
        }

        (void)memcpy(g_body + g_bodyLen, value, valLen);
        g_bodyLen += valLen;
    }

    if (g_haveLen && g_bodyLen >= g_expectLen)
    {
        g_done = TRUE;
    }

    (void)Qhal_mutex_unlock(g_lock);
    return TRUE;
}

/* ============================================================
 * 请求构造与发送
 * ============================================================ */

/* 把历史 + 当前问题组装成 messages 数组 */
static Quos_cjson_t *llmBuildMessages(const Llm_cfg_t *cfg)
{
    Quos_cjson_t *msgs = NULL;
    quint32_t i = 0;
    quint32_t start = 0;

    msgs = Quos_cjsonCreateArray();
    if (NULL == msgs)
    {
        return NULL;
    }

    if ('\0' != cfg->system[0])
    {
        Quos_cjson_t *sys = Quos_cjsonCreateObject();

        if (NULL != sys)
        {
            (void)Quos_cjsonAddStringToObject(sys, "role", "system");
            (void)Quos_cjsonAddStringToObject(sys, "content", cfg->system);
            (void)Quos_cjsonAddItemToArray(msgs, sys);
        }
    }

    start = (g_histCount > LLM_TURN_MAX) ? (g_histCount - LLM_TURN_MAX) : 0;

    for (i = start; i < g_histCount; i++)
    {
        Quos_cjson_t *u = Quos_cjsonCreateObject();
        Quos_cjson_t *a = Quos_cjsonCreateObject();

        if (NULL != u)
        {
            (void)Quos_cjsonAddStringToObject(u, "role", "user");
            (void)Quos_cjsonAddStringToObject(u, "content",
                                              (NULL != g_userHist[i]) ? g_userHist[i] : "");
            (void)Quos_cjsonAddItemToArray(msgs, u);
        }

        if (NULL != a && NULL != g_asstHist[i])
        {
            (void)Quos_cjsonAddStringToObject(a, "role", "assistant");
            (void)Quos_cjsonAddStringToObject(a, "content", g_asstHist[i]);
            (void)Quos_cjsonAddItemToArray(msgs, a);
        }
        else if (NULL != a)
        {
            Quos_cjsonDelete(a);
        }
    }

    {
        Quos_cjson_t *cur = Quos_cjsonCreateObject();

        if (NULL != cur)
        {
            (void)Quos_cjsonAddStringToObject(cur, "role", "user");
            (void)Quos_cjsonAddStringToObject(cur, "content", g_question);
            (void)Quos_cjsonAddItemToArray(msgs, cur);
        }
    }

    return msgs;
}

/* 发送一轮，失败时把原因写进 err */
static qbool llmRequest(const Llm_cfg_t *cfg, char *err, quint32_t errSize)
{
    Quos_cjson_t *root = NULL;
    Quos_cjson_t *msgs = NULL;
    char *payload = NULL;
    char urlCopy[LLM_URL_MAX];
    Quos_urlAnalyze_t urlA;
    char ipBuf[QUOS_IP_ADDR_MAX_LEN + 1];
    char *ipList[1];
    Quos_connectSslKey_t sslKey;
    char *caBuf = NULL;
    Quos_httpReqData_t reqData;
    static char headers[LLM_KEY_MAX + 128];
    void *httpFd = NULL;
    quint32_t waited = 0;
    quint32_t idle = 0;
    qbool started = FALSE;

    (void)Quos_memset(&urlA, 0, (quint32_t)sizeof(urlA));
    (void)Quos_memset(&sslKey, 0, (quint32_t)sizeof(sslKey));
    (void)Quos_memset(&reqData, 0, (quint32_t)sizeof(reqData));
    ipList[0] = ipBuf;

    /* 1. 重置单次请求状态 */
    (void)Qhal_mutex_lock(g_lock);
    g_bodyLen = 0;
    g_expectLen = 0;
    g_haveLen = FALSE;
    g_done = FALSE;
    g_status = 0;
    g_hdrSeen = FALSE;
    g_hdr[0] = '\0';
    g_body[0] = '\0';
    (void)Qhal_mutex_unlock(g_lock);

    /* 2. 组装请求体 */
    msgs = llmBuildMessages(cfg);
    if (NULL == msgs)
    {
        (void)snprintf(err, errSize, "messages 内存不足");
        return FALSE;
    }

    root = Quos_cjsonCreateObject();
    if (NULL == root)
    {
        Quos_cjsonDelete(msgs);
        (void)snprintf(err, errSize, "request 内存不足");
        return FALSE;
    }

    (void)Quos_cjsonAddStringToObject(root, "model", cfg->model);
    (void)Quos_cjsonAddItemToObject(root, "messages", msgs);
    /* 必须非流式：本示例不解析 SSE */
    (void)Quos_cjsonAddNumberToObject(root, "stream", 0.0);

    payload = Quos_cjsonPrintUnformatted(root);
    Quos_cjsonDelete(root);
    if (NULL == payload)
    {
        (void)snprintf(err, errSize, "JSON 序列化失败");
        return FALSE;
    }

    /* 3. 解析 URL 与域名 */
    if (Quos_strlen(cfg->url) >= sizeof(urlCopy))
    {
        QUOS_FREE(payload);
        (void)snprintf(err, errSize, "url 过长");
        return FALSE;
    }

    (void)Quos_strncpy(urlCopy, cfg->url, (qint32_t)sizeof(urlCopy));
    urlCopy[sizeof(urlCopy) - 1] = '\0';

    if (!Quos_urlAnalyze(urlCopy, &urlA))
    {
        QUOS_FREE(payload);
        (void)snprintf(err, errSize, "URL 解析失败（需 http/https 前缀）");
        return FALSE;
    }

    if (0 == urlA.port)
    {
        urlA.port = urlA.isSecure ? 443 : 80;
    }

    if (1 != Qhal_socket_gethostbyname(0, urlA.domain, ipList, 1))
    {
        QUOS_FREE(payload);
        (void)snprintf(err, errSize, "DNS 解析失败: %s", urlA.domain);
        return FALSE;
    }

    /* 4. 装载 CA（不提供会让 TLS 降级为不校验） */
    caBuf = llmReadCa(cfg->caPath);
    if (NULL == caBuf)
    {
        QUOS_FREE(payload);
        (void)snprintf(err, errSize, "读取 CA 失败: %s", cfg->caPath);
        return FALSE;
    }

    sslKey.type = QUOS_CONNECT_SSLKEY_TYPE_X509;
    sslKey.val.x509.cacert = caBuf;
    sslKey.val.x509.clicert = NULL;
    sslKey.val.x509.clientKey = NULL;

    /* 5. 组装请求头（Content-Length 由 SDK 生成） */
    (void)snprintf(headers, sizeof(headers),
                   "Content-Type: application/json\r\n"
                   "Authorization: Bearer %s\r\n",
                   cfg->key);

    reqData.rawHeaders = headers;
    reqData.payload = payload;
    reqData.payloadLen = (quint32_t)Quos_strlen(payload);

    /* 6. 发起请求 */
    started = Quos_httpRequest(&httpFd, 0, "POST", urlA, ipBuf, &sslKey,
                               llmHttpCb, &reqData, NULL);

    QUOS_FREE(payload);

    if (!started)
    {
        QUOS_FREE(caBuf);
        (void)snprintf(err, errSize, "请求发起失败（网络或参数错误）");
        return FALSE;
    }

    /* 7. 等待完成 */
    while (waited < LLM_TIMEOUT_MS)
    {
        qbool done = FALSE;
        quint32_t len = 0;

        Qhal_system_sleepMs(LLM_POLL_MS);
        waited += LLM_POLL_MS;

        (void)Qhal_mutex_lock(g_lock);
        done = g_done;
        len = g_bodyLen;
        (void)Qhal_mutex_unlock(g_lock);

        if (done)
        {
            break;
        }

        /* 没有 Content-Length 时，收到数据后长时间静默即认为结束 */
        if (!g_haveLen && len > 0)
        {
            idle += LLM_POLL_MS;
            if (idle >= LLM_IDLE_MS)
            {
                break;
            }
        }
        else
        {
            idle = 0;
        }
    }

    QUOS_FREE(caBuf);

    if (0 == g_bodyLen)
    {
        if (g_status < 0)
        {
            (void)snprintf(err, errSize, "连接/传输失败，错误码 %d", g_status);
        }
        else if (g_status > 0 && g_status != 200)
        {
            (void)snprintf(err, errSize, "服务端返回 HTTP %d", g_status);
        }
        else
        {
            (void)snprintf(err, errSize, "无响应（超时）");
        }
        return FALSE;
    }

    return TRUE;
}

/* 从响应 JSON 中取出 choices[0].message.content */
static char *llmExtractReply(void)
{
    Quos_cjson_t *root = NULL;
    Quos_cjson_t *choices = NULL;
    Quos_cjson_t *first = NULL;
    Quos_cjson_t *message = NULL;
    Quos_cjson_t *content = NULL;
    const char *text = NULL;
    char *out = NULL;

    g_body[g_bodyLen] = '\0';

    root = Quos_cjsonParse(g_body);
    if (NULL == root)
    {
        return NULL;
    }

    choices = Quos_cjsonGetObjectItemCaseSensitive(root, "choices");
    if (NULL == choices || !Quos_cjsonIsArray(choices))
    {
        Quos_cjsonDelete(root);
        return NULL;
    }

    first = Quos_cjsonGetArrayItem(choices, 0);
    if (NULL == first)
    {
        Quos_cjsonDelete(root);
        return NULL;
    }

    message = Quos_cjsonGetObjectItemCaseSensitive(first, "message");
    if (NULL == message)
    {
        Quos_cjsonDelete(root);
        return NULL;
    }

    content = Quos_cjsonGetObjectItemCaseSensitive(message, "content");
    if (NULL == content || !Quos_cjsonIsString(content))
    {
        Quos_cjsonDelete(root);
        return NULL;
    }

    text = Quos_cjsonGetStringValue(content);
    if (NULL == text)
    {
        Quos_cjsonDelete(root);
        return NULL;
    }

    out = (char *)QUOS_CALLOC((quint32_t)Quos_strlen(text) + 1);
    if (NULL != out)
    {
        (void)Quos_strncpy(out, text, (qint32_t)(Quos_strlen(text) + 1));
    }

    Quos_cjsonDelete(root);
    return out;
}

/* 记录一轮对话，超出上限时丢弃最旧的一条 */
static void llmPushHistory(const char *question, const char *answer)
{
    char *q = (char *)QUOS_CALLOC((quint32_t)Quos_strlen(question) + 1);
    char *a = (char *)QUOS_CALLOC((quint32_t)Quos_strlen(answer) + 1);

    if (NULL == q || NULL == a)
    {
        if (NULL != q)
        {
            QUOS_FREE(q);
        }
        if (NULL != a)
        {
            QUOS_FREE(a);
        }
        return;
    }

    (void)Quos_strncpy(q, question, (qint32_t)(Quos_strlen(question) + 1));
    (void)Quos_strncpy(a, answer, (qint32_t)(Quos_strlen(answer) + 1));

    if (g_histCount >= (LLM_TURN_MAX * 2))
    {
        quint32_t i = 0;

        if (NULL != g_userHist[0])
        {
            QUOS_FREE(g_userHist[0]);
        }
        if (NULL != g_asstHist[0])
        {
            QUOS_FREE(g_asstHist[0]);
        }

        for (i = 1; i < g_histCount; i++)
        {
            g_userHist[i - 1] = g_userHist[i];
            g_asstHist[i - 1] = g_asstHist[i];
        }
        g_histCount--;
    }

    g_userHist[g_histCount] = q;
    g_asstHist[g_histCount] = a;
    g_histCount++;
}

/* ============================================================
 * 主流程
 * ============================================================ */

static Qhal_threadRet_t qth_main(void *arg)
{
    Llm_cfg_t cfg;
    char err[192];
    oprt_ret ret = OPRT_OK;

    UNUSED(arg);

    /* 1. 初始化 QTH 内核（含 socket / TLS / 配置） */
    ret = Qth_devInit();
    if (OPRT_OK != ret)
    {
        Quos_logPrintf(APPS_OPEN, LL_ERR, "Qth_devInit 失败: %d", ret);
        QHAL_THREAD_END;
    }

    (void)Qhal_mutex_init(&g_lock);
    if (NULL == g_lock)
    {
        Quos_logPrintf(APPS_OPEN, LL_ERR, "互斥锁初始化失败");
        QHAL_THREAD_END;
    }

    /* 2. 读取运行时配置（凭据不进源码） */
    if (!llmLoadCfg(&cfg, err, sizeof(err)))
    {
        Quos_logPrintf(APPS_OPEN, LL_ERR, "配置错误: %s", err);
        Quos_logPrintf(APPS_OPEN, LL_ERR, "请参考 README 创建 %s", LLM_CFG_PATH);
        QHAL_THREAD_END;
    }

    Quos_logPrintf(APPS_OPEN, LL_INFO, "模型: %s", cfg.model);
    Quos_logPrintf(APPS_OPEN, LL_INFO, "接口: %s", cfg.url);
    Quos_logPrintf(APPS_OPEN, LL_INFO,
                   "输入问题后回车；Ctrl+D 退出。注意：未保存 Wi-Fi 时 Qth_devStart 才负责配网，本示例只管 HTTPS 调用。");

    /* 3. 对话循环：stdin 读问题，HTTPS 取回复 */
    for (;;)
    {
        char *reply = NULL;

        (void)printf("\n你> ");
        (void)fflush(stdout);

        if (NULL == fgets(g_question, (int)sizeof(g_question), stdin))
        {
            break;
        }

        llmTrim(g_question);
        if ('\0' == g_question[0])
        {
            continue;
        }

        if (0 == Quos_strcmp(g_question, "/exit"))
        {
            break;
        }

        if (!llmRequest(&cfg, err, sizeof(err)))
        {
            (void)printf("请求失败: %s\n", err);
            Quos_logPrintf(APPS_OPEN, LL_ERR, "请求失败: %s", err);
            continue;
        }

        reply = llmExtractReply();
        if (NULL == reply)
        {
            (void)printf("回复解析失败，原始响应:\n%s\n", g_body);
            Quos_logPrintf(APPS_OPEN, LL_WARN, "响应不是预期的 chat/completions 结构");
            continue;
        }

        (void)printf("AI> %s\n", reply);
        llmPushHistory(g_question, reply);
        QUOS_FREE(reply);
    }

    (void)printf("\n退出。\n");
    Quos_logPrintf(APPS_OPEN, LL_INFO, "对话结束");

    return NULL;
}

/* 进程入口所需的线程创建 */
void qthsdk_main(void)
{
    Qhal_thread_t thread;

    (void)Qhal_thread_create(&thread, "qth_main", 1024 * 16,
                             QHAL_THREAD_PRIO_MID, qth_main, NULL);
}
