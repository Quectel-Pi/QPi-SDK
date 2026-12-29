/*
 * ============================================================
 *  Quectel M2 (RK3576) 多线程示例 (pthread)
 * ------------------------------------------------------------
 *  功能: 创建多个工作线程并发运行, 主线程等待回收
 *  预期现象: 各线程打印执行进度（顺序不固定），全部回收成功后主线程打印完成信息
 * ============================================================
 * 编译链接: CMake 配置 Threads::Threads
 */

#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define THREADS {{THREADS}}
#define LOOPS   {{LOOPS}}

struct arg_t {
    int id;
};

static void *worker(void *p)
{
    struct arg_t *a = (struct arg_t *)p;
    for (int i = 0; i < LOOPS; i++) {
        printf("[thread %d] loop %d (tid=%lu)\n", a->id, i,
               (unsigned long)pthread_self());
        usleep((a->id + 1) * 100 * 1000);  /* 交错打印 */
    }
    printf("[thread %d] finished\n", a->id);
    return NULL;
}

int main(void)
{
    pthread_t tids[THREADS];
    struct arg_t args[THREADS];

    printf("Creating %d threads, each loops %d times...\n", THREADS, LOOPS);

    int created = 0, status = 0;
    for (int i = 0; i < THREADS; i++) {
        args[i].id = i;
        int rc = pthread_create(&tids[i], NULL, worker, &args[i]);
        if (rc != 0) {
            fprintf(stderr, "pthread_create: %s\n", strerror(rc));
            status = 1;
            break;
        }
        ++created;
    }

    for (int i = 0; i < created; i++) {
        int rc = pthread_join(tids[i], NULL);
        if (rc != 0) {
            fprintf(stderr, "pthread_join: %s\n", strerror(rc));
            status = 1;
        }
    }

    if (!status) printf("All threads joined. Done!\n");
    return status;
}
