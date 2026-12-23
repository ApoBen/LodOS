// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
#include <jni.h>
#include <errno.h>
#include <fcntl.h>
#include <linux/dma-heap.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/wait.h>
#include <unistd.h>
#include <linux/futex.h>
#include <sys/syscall.h>
#include <stdint.h>
#include <dlfcn.h>
#include <vulkan/vulkan.h>

JNIEXPORT jstring JNICALL
Java_org_lodos_app_MainActivity_stringFromJNI(JNIEnv *env, jobject thiz) {
    (void)thiz;
    return (*env)->NewStringUTF(env, "LodOS native OK");
}

JNIEXPORT jstring JNICALL
Java_org_lodos_app_ProbeActivity_probeDmaHeapNative(JNIEnv *env, jobject thiz) {
    (void)thiz;
    char buf[256];
    const char *path = "/dev/dma_heap/system";
    int fd = open(path, O_RDONLY | O_CLOEXEC);
    if (fd < 0) {
        int err = errno;
        snprintf(buf, sizeof(buf), "fail open(%s) errno=%d (%s)", path, err, strerror(err));
        return (*env)->NewStringUTF(env, buf);
    }

    struct dma_heap_allocation_data req;
    memset(&req, 0, sizeof(req));
    req.len = 4096;
    req.fd_flags = O_RDWR | O_CLOEXEC;
    int rc = ioctl(fd, DMA_HEAP_IOCTL_ALLOC, &req);
    int err = errno;
    close(fd);
    if (rc == 0) {
        if (req.fd >= 0) close((int)req.fd);
        snprintf(buf, sizeof(buf), "ok open+alloc(4096) %s", path);
    } else {
        snprintf(buf, sizeof(buf), "ok open_only alloc_fail errno=%d (%s) %s", err, strerror(err), path);
    }
    return (*env)->NewStringUTF(env, buf);
}

JNIEXPORT void JNICALL
Java_org_lodos_app_DisplayActivity_wakeGamepad(JNIEnv *env, jobject thiz, jobject buffer) {
    (void)thiz;
    uint32_t *seq = (uint32_t *)(*env)->GetDirectBufferAddress(env, buffer);
    if (seq != NULL) syscall(SYS_futex, seq, FUTEX_WAKE, INT32_MAX, NULL, NULL, 0);
}

static char **copy_string_array(JNIEnv *env, jobjectArray jarr) {
    if (jarr == NULL) return NULL;
    jsize len = (*env)->GetArrayLength(env, jarr);
    char **out = calloc((size_t)len + 1, sizeof(char *));
    if (out == NULL) return NULL;
    for (jsize i = 0; i < len; i++) {
        jstring jstr = (jstring)(*env)->GetObjectArrayElement(env, jarr, i);
        if (jstr == NULL) {
            out[i] = strdup("");
        } else {
            const char *utf = (*env)->GetStringUTFChars(env, jstr, NULL);
            out[i] = utf ? strdup(utf) : strdup("");
            if (utf) (*env)->ReleaseStringUTFChars(env, jstr, utf);
            (*env)->DeleteLocalRef(env, jstr);
        }
        if (out[i] == NULL) {
            for (jsize j = 0; j < i; j++) free(out[j]);
            free(out);
            return NULL;
        }
    }
    return out;
}

static void free_string_array(char **arr) {
    if (arr == NULL) return;
    for (size_t i = 0; arr[i] != NULL; i++) free(arr[i]);
    free(arr);
}

JNIEXPORT jint JNICALL
Java_org_lodos_app_guest_RootExecNative_spawnWithStdio(
        JNIEnv *env, jclass cls,
        jobjectArray jargv, jobjectArray jenvp,
        jint stdinFd, jint stdoutFd, jint stderrFd) {
    (void)cls;
    if (stdinFd < 0 || stdoutFd < 0 || stderrFd < 0) return -EINVAL;
    char **argv = copy_string_array(env, jargv);
    char **envp = copy_string_array(env, jenvp);
    if (argv == NULL || argv[0] == NULL || envp == NULL) {
        free_string_array(argv);
        free_string_array(envp);
        return -ENOMEM;
    }

    pid_t pid = fork();
    if (pid < 0) {
        int err = errno;
        free_string_array(argv);
        free_string_array(envp);
        return -err;
    }
    if (pid == 0) {
        setpgid(0, 0);
        sigset_t empty;
        sigemptyset(&empty);
        sigprocmask(SIG_SETMASK, &empty, NULL);
        struct sigaction sa;
        memset(&sa, 0, sizeof sa);
        sa.sa_handler = SIG_DFL;
        static const int reset_sigs[] = {
            SIGHUP, SIGINT, SIGQUIT, SIGPIPE, SIGALRM,
            SIGTERM, SIGCHLD, SIGTSTP, SIGTTIN, SIGTTOU, SIGWINCH
        };
        for (size_t i = 0; i < sizeof(reset_sigs) / sizeof(reset_sigs[0]); i++) {
            sigaction(reset_sigs[i], &sa, NULL);
        }

        int fds[3] = { stdinFd, stdoutFd, stderrFd };
        int tmp[3] = { -1, -1, -1 };
        for (int i = 0; i < 3; i++) {
            tmp[i] = fcntl(fds[i], F_DUPFD, 3);
            if (tmp[i] < 0) _exit(126);
        }
        for (int i = 0; i < 3; i++) {
            if (dup2(tmp[i], i) < 0) _exit(126);
        }

#ifndef __NR_close_range
#define __NR_close_range 436
#endif
        if (syscall(__NR_close_range, 3U, ~0U, 0U) < 0) {
            long maxfd = sysconf(_SC_OPEN_MAX);
            if (maxfd <= 0 || maxfd > 8192) maxfd = 4096;
            for (int fd = 3; fd < (int)maxfd; fd++) close(fd);
        }

        execve(argv[0], argv, envp);
        _exit(127);
    }

    free_string_array(argv);
    free_string_array(envp);
    return (jint)pid;
}

JNIEXPORT jint JNICALL
Java_org_lodos_app_guest_RootExecNative_waitPid(JNIEnv *env, jclass cls, jint pid) {
    (void)env;
    (void)cls;
    if (pid <= 0) return -1;
    int status = 0;
    pid_t rc;
    do {
        rc = waitpid((pid_t)pid, &status, 0);
    } while (rc < 0 && errno == EINTR);
    if (rc < 0) return -1;
    if (WIFEXITED(status)) return WEXITSTATUS(status);
    if (WIFSIGNALED(status)) return 128 + WTERMSIG(status);
    return 1;
}

JNIEXPORT jint JNICALL
Java_org_lodos_app_guest_RootExecNative_killProcessGroup(JNIEnv *env, jclass cls, jint pid, jint sig) {
    (void)env;
    (void)cls;
    if (pid <= 0 || sig <= 0) return -EINVAL;
    return kill(-(pid_t)pid, sig) == 0 ? 0 : -errno;
}

/* What the phone's own Vulkan driver allows, not what the games' wrapper claims; 0 = could not ask. */
JNIEXPORT jint JNICALL
Java_org_lodos_app_game_GameViewportLayer_maxViewports(JNIEnv *env, jobject thiz) {
    (void)env; (void)thiz;
    void *lib = dlopen("libvulkan.so", RTLD_NOW);
    if (lib == NULL) return 0;
    PFN_vkCreateInstance create = (PFN_vkCreateInstance)dlsym(lib, "vkCreateInstance");
    PFN_vkGetInstanceProcAddr get = (PFN_vkGetInstanceProcAddr)dlsym(lib, "vkGetInstanceProcAddr");
    VkInstanceCreateInfo info = { .sType = VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO };
    VkInstance instance;
    if (create == NULL || get == NULL || create(&info, NULL, &instance) != VK_SUCCESS) return 0;
    PFN_vkEnumeratePhysicalDevices list = (PFN_vkEnumeratePhysicalDevices)get(instance, "vkEnumeratePhysicalDevices");
    PFN_vkGetPhysicalDeviceProperties props = (PFN_vkGetPhysicalDeviceProperties)get(instance, "vkGetPhysicalDeviceProperties");
    PFN_vkDestroyInstance destroy = (PFN_vkDestroyInstance)get(instance, "vkDestroyInstance");
    uint32_t count = 1;
    VkPhysicalDevice device;
    VkPhysicalDeviceProperties p;
    jint result = 0;
    VkResult r = list(instance, &count, &device);
    if ((r == VK_SUCCESS || r == VK_INCOMPLETE) && count > 0) {
        props(device, &p);
        result = (jint)p.limits.maxViewports;
    }
    destroy(instance, NULL);
    return result;
}
