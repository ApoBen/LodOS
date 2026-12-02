// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
//
// Microbenchmark for measuring proot ptrace overhead vs native / bwrap / tawcroot / ld-direct.
// Measures:
//   - FORK_EXEC_US : avg microseconds per fork() + execv(/bin/true) + waitpid()
//   - STAT_US      : avg microseconds per stat(<prefix>/usr/bin/env)
//   - OPEN_US      : avg microseconds per open(<prefix>/usr/lib/os-release) + close()
//   - PY_START_MS  : median milliseconds per fork+exec of python3 -c pass
//   - MMAP_US      : avg microseconds per mmap(4096, MAP_ANON) + munmap()
//   - GETDENTS_US  : avg microseconds per getdents64() call scanning <prefix>/usr/bin
//   - FSTAT_US     : avg microseconds per fstat() on an open fd
//   - APP_START_MS : median milliseconds per fork+exec of gnome-text-editor --version (or "na")

#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <sys/ioctl.h>
#include <termios.h>
#include <time.h>
#include <unistd.h>

static uint64_t now_ns(void) {
    struct timespec ts;
    if (clock_gettime(CLOCK_MONOTONIC, &ts) != 0) {
        perror("clock_gettime");
        exit(1);
    }
    return (uint64_t)ts.tv_sec * 1000000000ULL + (uint64_t)ts.tv_nsec;
}

static int cmp_u64(const void *a, const void *b) {
    uint64_t va = *(const uint64_t *)a;
    uint64_t vb = *(const uint64_t *)b;
    return (va > vb) - (va < vb);
}

static void join_path(char *dst, size_t cap, const char *prefix, const char *rel) {
    if (strcmp(prefix, "/") == 0 || prefix[0] == '\0') {
        snprintf(dst, cap, "%s", rel);
    } else {
        size_t plen = strlen(prefix);
        while (plen > 0 && prefix[plen - 1] == '/') plen--;
        snprintf(dst, cap, "%.*s%s", (int)plen, prefix, rel);
    }
}

static int spawn_wait(char *const argv[], int devnull) {
    pid_t pid = fork();
    if (pid < 0) {
        perror("fork");
        return -1;
    }
    if (pid == 0) {
        if (devnull >= 0) {
            dup2(devnull, STDOUT_FILENO);
            dup2(devnull, STDERR_FILENO);
        }
        execv(argv[0], argv);
        _exit(127);
    }
    int status = 0;
    while (waitpid(pid, &status, 0) < 0) {
        if (errno == EINTR) continue;
        perror("waitpid");
        return -1;
    }
    if (!WIFEXITED(status) || WEXITSTATUS(status) != 0) {
        fprintf(stderr, "bench: child %s failed (status=0x%x)\n", argv[0], status);
        return -1;
    }
    return 0;
}

static int build_argv(char **out, size_t cap, const char *ld, const char *lib_path,
                      const char *prog, const char *arg1, const char *arg2) {
    size_t n = 0;
    if (ld && ld[0]) {
        if (n + 4 >= cap) return -1;
        out[n++] = (char *)ld;
        if (lib_path && lib_path[0]) {
            out[n++] = "--library-path";
            out[n++] = (char *)lib_path;
        }
    }
    if (n + 4 >= cap) return -1;
    out[n++] = (char *)prog;
    if (arg1) out[n++] = (char *)arg1;
    if (arg2) out[n++] = (char *)arg2;
    out[n] = NULL;
    return 0;
}

static double bench_fork_exec(char *const argv[], int iters, int devnull) {
    int warm = iters < 10 ? 1 : 5;
    for (int i = 0; i < warm; i++) {
        if (spawn_wait(argv, devnull) != 0) exit(2);
    }
    uint64_t t0 = now_ns();
    for (int i = 0; i < iters; i++) {
        if (spawn_wait(argv, devnull) != 0) exit(2);
    }
    uint64_t dt = now_ns() - t0;
    return (double)dt / (double)iters / 1000.0;
}

static double bench_stat(const char *path, int iters) {
    struct stat st;
    for (int i = 0; i < 200; i++) {
        if (stat(path, &st) != 0) {
            fprintf(stderr, "bench: stat(%s): %s\n", path, strerror(errno));
            exit(3);
        }
    }
    uint64_t t0 = now_ns();
    for (int i = 0; i < iters; i++) {
        if (stat(path, &st) != 0) exit(3);
    }
    uint64_t dt = now_ns() - t0;
    return (double)dt / (double)iters / 1000.0;
}

static double bench_fstat(const char *path, int iters) {
    int fd = open(path, O_RDONLY);
    if (fd < 0) {
        fprintf(stderr, "bench: open(%s) for fstat: %s\n", path, strerror(errno));
        exit(3);
    }
    struct stat st;
    for (int i = 0; i < 200; i++) {
        if (fstat(fd, &st) != 0) {
            perror("fstat");
            exit(3);
        }
    }
    uint64_t t0 = now_ns();
    for (int i = 0; i < iters; i++) {
        if (fstat(fd, &st) != 0) exit(3);
    }
    uint64_t dt = now_ns() - t0;
    close(fd);
    return (double)dt / (double)iters / 1000.0;
}

static double bench_open_close(const char *path, int iters) {
    for (int i = 0; i < 200; i++) {
        int fd = open(path, O_RDONLY);
        if (fd < 0) {
            fprintf(stderr, "bench: open(%s): %s\n", path, strerror(errno));
            exit(4);
        }
        close(fd);
    }
    uint64_t t0 = now_ns();
    for (int i = 0; i < iters; i++) {
        int fd = open(path, O_RDONLY);
        if (fd < 0) exit(4);
        close(fd);
    }
    uint64_t dt = now_ns() - t0;
    return (double)dt / (double)iters / 1000.0;
}

static double bench_mmap(int iters) {
    for (int i = 0; i < 200; i++) {
        void *p = mmap(NULL, 4096, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
        if (p == MAP_FAILED) {
            perror("mmap");
            exit(5);
        }
        munmap(p, 4096);
    }
    uint64_t t0 = now_ns();
    for (int i = 0; i < iters; i++) {
        void *p = mmap(NULL, 4096, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
        if (p == MAP_FAILED) exit(5);
        munmap(p, 4096);
    }
    uint64_t dt = now_ns() - t0;
    return (double)dt / (double)iters / 1000.0;
}

static int bench_ioctl_only(const char *runner) {
    int fds[2];
    if (pipe(fds) != 0) { perror("pipe"); return 1; }
    char byte = 'x';
    if (write(fds[1], &byte, 1) != 1) { perror("write(pipe)"); return 1; }
    int available = 0;
    for (int i = 0; i < 1000; i++)
        if (ioctl(fds[0], FIONREAD, &available) != 0 || available != 1) {
            perror("ioctl(FIONREAD)"); return 1;
        }
    uint64_t t0 = now_ns();
    for (int i = 0; i < 100000; i++)
        if (ioctl(fds[0], FIONREAD, &available) != 0 || available != 1) {
            perror("ioctl(FIONREAD)"); return 1;
        }
    double us = (double)(now_ns() - t0) / 100000.0 / 1000.0;
    close(fds[0]); close(fds[1]);

    int master = posix_openpt(O_RDWR | O_NOCTTY);
    if (master < 0 || grantpt(master) != 0 || unlockpt(master) != 0) {
        perror("open pty"); return 1;
    }
    char *slave_name = ptsname(master);
    int slave = slave_name ? open(slave_name, O_RDWR | O_NOCTTY) : -1;
    struct termios tio;
    if (slave < 0 || ioctl(slave, TCGETS, &tio) != 0) {
        perror("ioctl(TCGETS)"); return 1;
    }
    close(slave); close(master);
    printf("RUNNER=%s IOCTL_US=%.2f TCGETS=ok\n", runner, us);
    return 0;
}

static double bench_getdents(const char *dirpath, int iters) {
    static char buf[32768];
    int fd = open(dirpath, O_RDONLY | O_DIRECTORY);
    if (fd < 0) {
        fprintf(stderr, "bench: open(%s, O_DIRECTORY): %s\n", dirpath, strerror(errno));
        exit(6);
    }
    // Warm up
    for (int i = 0; i < 20; i++) {
        if (lseek(fd, 0, SEEK_SET) < 0) {
            perror("lseek(dir)");
            exit(6);
        }
        long n = syscall(SYS_getdents64, fd, buf, sizeof(buf));
        if (n <= 0) {
            fprintf(stderr, "bench: getdents64(%s) returned %ld (errno=%d)\n", dirpath, n, errno);
            exit(6);
        }
    }
    uint64_t total_calls = 0;
    uint64_t t0 = now_ns();
    for (int i = 0; i < iters; i++) {
        if (lseek(fd, 0, SEEK_SET) < 0) exit(6);
        for (;;) {
            long n = syscall(SYS_getdents64, fd, buf, sizeof(buf));
            if (n < 0) {
                perror("getdents64");
                exit(6);
            }
            total_calls++;
            if (n == 0) break;
        }
    }
    uint64_t dt = now_ns() - t0;
    close(fd);
    return (double)dt / (double)total_calls / 1000.0;
}

static double bench_app_median_ms(char *const argv[], int runs, int devnull) {
    if (runs < 1) runs = 1;
    if (runs > 64) runs = 64;
    // 1 warmup run
    if (spawn_wait(argv, devnull) != 0) return -1.0;
    uint64_t samples[64];
    for (int i = 0; i < runs; i++) {
        uint64_t t0 = now_ns();
        if (spawn_wait(argv, devnull) != 0) return -1.0;
        samples[i] = now_ns() - t0;
    }
    qsort(samples, (size_t)runs, sizeof(samples[0]), cmp_u64);
    return (double)samples[runs / 2] / 1000000.0;
}

int main(int argc, char **argv) {
    const char *runner = "native";
    const char *prefix = "/";
    const char *ld = NULL;
    const char *lib_path = NULL;
    const char *true_bin_override = NULL;
    const char *python_bin_override = NULL;
    const char *app_bin_override = NULL;
    const char *app_arg = "--version";
    int fork_n = 150;
    int stat_n = 10000;
    int fstat_n = 10000;
    int open_n = 10000;
    int mmap_n = 10000;
    int getdents_n = 500;
    int app_runs = 5;
    int ioctl_only = 0;

    for (int i = 1; i < argc; i++) {
        if (strcmp(argv[i], "--runner") == 0 && i + 1 < argc) runner = argv[++i];
        else if (strcmp(argv[i], "--prefix") == 0 && i + 1 < argc) prefix = argv[++i];
        else if (strcmp(argv[i], "--ld") == 0 && i + 1 < argc) ld = argv[++i];
        else if (strcmp(argv[i], "--lib-path") == 0 && i + 1 < argc) lib_path = argv[++i];
        else if (strcmp(argv[i], "--true-bin") == 0 && i + 1 < argc) true_bin_override = argv[++i];
        else if (strcmp(argv[i], "--python") == 0 && i + 1 < argc) python_bin_override = argv[++i];
        else if (strcmp(argv[i], "--app") == 0 && i + 1 < argc) app_bin_override = argv[++i];
        else if (strcmp(argv[i], "--app-arg") == 0 && i + 1 < argc) app_arg = argv[++i];
        else if (strcmp(argv[i], "--fork-n") == 0 && i + 1 < argc) fork_n = atoi(argv[++i]);
        else if (strcmp(argv[i], "--stat-n") == 0 && i + 1 < argc) stat_n = atoi(argv[++i]);
        else if (strcmp(argv[i], "--fstat-n") == 0 && i + 1 < argc) fstat_n = atoi(argv[++i]);
        else if (strcmp(argv[i], "--open-n") == 0 && i + 1 < argc) open_n = atoi(argv[++i]);
        else if (strcmp(argv[i], "--mmap-n") == 0 && i + 1 < argc) mmap_n = atoi(argv[++i]);
        else if (strcmp(argv[i], "--getdents-n") == 0 && i + 1 < argc) getdents_n = atoi(argv[++i]);
        else if (strcmp(argv[i], "--app-runs") == 0 && i + 1 < argc) app_runs = atoi(argv[++i]);
        else if (strcmp(argv[i], "--ioctl-only") == 0) ioctl_only = 1;
        else {
            fprintf(stderr, "unknown arg: %s\n", argv[i]);
            return 2;
        }
    }

    if (ioctl_only) return bench_ioctl_only(runner);

    char stat_path[4096], open_path[4096], dir_path[4096];
    char true_path[4096], py_path[4096], app_path[4096];

    join_path(stat_path, sizeof(stat_path), prefix, "/usr/bin/env");
    join_path(open_path, sizeof(open_path), prefix, "/usr/lib/os-release");
    join_path(dir_path, sizeof(dir_path), prefix, "/usr/bin");

    if (true_bin_override) snprintf(true_path, sizeof(true_path), "%s", true_bin_override);
    else join_path(true_path, sizeof(true_path), prefix, "/bin/true");

    if (python_bin_override) snprintf(py_path, sizeof(py_path), "%s", python_bin_override);
    else join_path(py_path, sizeof(py_path), prefix, "/usr/bin/python3");

    if (app_bin_override) snprintf(app_path, sizeof(app_path), "%s", app_bin_override);
    else join_path(app_path, sizeof(app_path), prefix, "/usr/bin/gnome-text-editor");

    int devnull = open("/dev/null", O_WRONLY);

    char *true_argv[8];
    build_argv(true_argv, 8, ld, lib_path, true_path, NULL, NULL);
    double fork_exec_us = bench_fork_exec(true_argv, fork_n, devnull);

    double stat_us = bench_stat(stat_path, stat_n);
    double fstat_us = bench_fstat(open_path, fstat_n);
    double open_us = bench_open_close(open_path, open_n);
    double mmap_us = bench_mmap(mmap_n);
    double getdents_us = bench_getdents(dir_path, getdents_n);

    char *py_argv[8];
    build_argv(py_argv, 8, ld, lib_path, py_path, "-c", "pass");
    double py_ms = bench_app_median_ms(py_argv, app_runs, devnull);
    if (py_ms < 0.0) {
        fprintf(stderr, "bench: python3 -c pass failed for runner=%s\n", runner);
        return 7;
    }

    double app_ms = -1.0;
    if (app_path[0] && strcmp(app_path, "none") != 0 && access(app_path, X_OK) == 0) {
        char *app_argv[8];
        build_argv(app_argv, 8, ld, lib_path, app_path, app_arg, NULL);
        app_ms = bench_app_median_ms(app_argv, app_runs, devnull);
    }

    if (devnull >= 0) close(devnull);

    printf("RUNNER=%s FORK_EXEC_US=%.2f STAT_US=%.2f OPEN_US=%.2f PY_START_MS=%.2f "
           "FSTAT_US=%.2f MMAP_US=%.2f GETDENTS_US=%.2f APP_START_MS=",
           runner, fork_exec_us, stat_us, open_us, py_ms, fstat_us, mmap_us, getdents_us);
    if (app_ms >= 0.0) {
        printf("%.2f\n", app_ms);
    } else {
        printf("na\n");
    }
    return 0;
}
