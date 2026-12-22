// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
//
// LD_PRELOAD library for the bionic Wine of the games, needed from targetSdk 29 on. Written from AOSP's public SELinux
// policy and Wine's source; no code or behaviour taken from GameNative's proprietary libredirect.
//
// 1. exec: untrusted_app may not execve() a file in the app's data (execute_no_trans), but may run /system/bin/linker64,
//    which loads the program. Every bionic program outside /system is started that way.
//    /proc/self/exe is the linker then; wineserver looks for its nls files next to realpath("/proc/self/exe"), so that
//    one call returns the program.
// 2. execmod: a private file page that was written (PE relocations, imports) may not become executable. When mprotect()
//    fails for that reason, the range is replaced by an anonymous copy (execmem is allowed). Safety net only: no program
//    tried so far needed it.
#define _GNU_SOURCE
#include <dlfcn.h>
#include <elf.h>
#include <errno.h>
#include <fcntl.h>
#include <spawn.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/syscall.h>
#include <unistd.h>

#define LINKER "/system/bin/linker64"
#define EXPORT __attribute__((visibility("default")))
#define MAX_ARGS 4096

extern char **environ;

/* 1 = bionic program that the linker can start, 0 = leave alone */
static int needs_linker(const char *path) {
    Elf64_Ehdr eh;
    Elf64_Phdr ph;
    char interp[sizeof(LINKER)];
    int fd, ret = 0, saved = errno;

    if (path[0] != '/' || !strncmp(path, "/system/", 8) || !strncmp(path, "/apex/", 6) || !strncmp(path, "/vendor/", 8)) return 0;
    if ((fd = open(path, O_RDONLY | O_CLOEXEC)) < 0) { errno = saved; return 0; }
    if (pread(fd, &eh, sizeof(eh), 0) == sizeof(eh) && !memcmp(eh.e_ident, ELFMAG, SELFMAG) &&
        eh.e_ident[EI_CLASS] == ELFCLASS64 && eh.e_type == ET_DYN && eh.e_phentsize == sizeof(ph)) {
        for (int i = 0; i < eh.e_phnum && !ret; i++) {
            if (pread(fd, &ph, sizeof(ph), (off_t)(eh.e_phoff + (uint64_t)i * sizeof(ph))) != sizeof(ph)) break;
            if (ph.p_type == PT_INTERP && ph.p_filesz == sizeof(LINKER) &&
                pread(fd, interp, sizeof(interp), (off_t)ph.p_offset) == sizeof(interp))
                ret = !memcmp(interp, LINKER, sizeof(LINKER));
        }
    }
    close(fd);
    errno = saved;
    return ret;
}

/* linker64 <path> argv[1..]; the program sees <path> as argv[0]. No malloc: callers may be between fork and exec. */
static int linker_argv(const char *path, char *const argv[], const char **out) {
    int n = 0;
    out[n++] = LINKER;
    out[n++] = path;
    for (int i = 1; argv && argv[0] && argv[i]; i++) {
        if (n >= MAX_ARGS - 1) { errno = E2BIG; return -1; }
        out[n++] = argv[i];
    }
    out[n] = NULL;
    return 0;
}

EXPORT int execve(const char *path, char *const argv[], char *const envp[]) {
    if (needs_linker(path)) {
        const char *args[MAX_ARGS];
        if (linker_argv(path, argv, args)) return -1;
        return (int)syscall(SYS_execve, LINKER, args, envp);
    }
    return (int)syscall(SYS_execve, path, argv, envp);
}

EXPORT int execv(const char *path, char *const argv[]) { return execve(path, argv, environ); }

EXPORT int execvpe(const char *file, char *const argv[], char *const envp[]) {
    const char *dirs = getenv("PATH");
    char path[4096];
    int denied = 0;

    if (strchr(file, '/')) return execve(file, argv, envp);
    if (!dirs) dirs = "/system/bin";
    while (*dirs) {
        size_t len = strcspn(dirs, ":"), flen = strlen(file);
        if (len && len + flen + 2 <= sizeof(path)) {
            memcpy(path, dirs, len);
            path[len] = '/';
            memcpy(path + len + 1, file, flen + 1);
            if (!access(path, F_OK)) {
                execve(path, argv, envp);
                if (errno != EACCES && errno != ENOENT && errno != ENOTDIR) return -1;
                if (errno == EACCES) denied = 1;
            }
        }
        dirs += len;
        if (*dirs) dirs++;
    }
    errno = denied ? EACCES : ENOENT;
    return -1;
}

EXPORT int execvp(const char *file, char *const argv[]) { return execvpe(file, argv, environ); }

typedef int (*spawn_fn)(pid_t *, const char *, const posix_spawn_file_actions_t *, const posix_spawnattr_t *,
                        char *const[], char *const[]);

EXPORT int posix_spawn(pid_t *pid, const char *path, const posix_spawn_file_actions_t *actions,
                       const posix_spawnattr_t *attr, char *const argv[], char *const envp[]) {
    spawn_fn real = (spawn_fn)dlsym(RTLD_NEXT, "posix_spawn");
    if (!real) return ENOSYS;
    if (needs_linker(path)) {
        const char *args[MAX_ARGS];
        if (linker_argv(path, argv, args)) return errno;
        return real(pid, LINKER, actions, attr, (char *const *)args, envp);
    }
    return real(pid, path, actions, attr, argv, envp);
}

/* Program that linker64 was asked to run; empty when the kernel started the program itself. */
static char self_exe[4096];

__attribute__((constructor)) static void find_self_exe(void) {
    char buf[sizeof(self_exe) + sizeof(LINKER)];
    int fd = open("/proc/self/cmdline", O_RDONLY | O_CLOEXEC);
    ssize_t n = fd < 0 ? -1 : read(fd, buf, sizeof(buf) - 1);

    if (fd >= 0) close(fd);
    if (n <= (ssize_t)sizeof(LINKER)) return;
    buf[n] = 0;
    /* read now: Wine overwrites its command line later */
    if (!strcmp(buf, LINKER) && buf[sizeof(LINKER)] == '/' && strlen(buf + sizeof(LINKER)) < sizeof(self_exe))
        strcpy(self_exe, buf + sizeof(LINKER));
}

EXPORT char *realpath(const char *path, char *resolved) {
    static char *(*real)(const char *, char *);
    if (!real && !(real = (char *(*)(const char *, char *))dlsym(RTLD_NEXT, "realpath"))) { errno = ENOSYS; return NULL; }
    return real(path && self_exe[0] && !strcmp(path, "/proc/self/exe") ? self_exe : path, resolved);
}

/* ---- execmod ---- */

static const char *hex(const char *s, uintptr_t *v) {
    for (*v = 0;; s++) {
        if (*s >= '0' && *s <= '9') *v = *v << 4 | (uintptr_t)(*s - '0');
        else if (*s >= 'a' && *s <= 'f') *v = *v << 4 | (uintptr_t)(*s - 'a' + 10);
        else return s;
    }
}

/* Is [start,end) completely mapped, readable and private? Shared pages must stay shared. Async-signal-safe. */
static int private_readable(uintptr_t start, uintptr_t end) {
    char buf[4096], line[64];
    size_t len = 0;
    ssize_t n;
    int fd = open("/proc/self/maps", O_RDONLY | O_CLOEXEC), skip = 0, ok = 0, done = 0;

    if (fd < 0) return 0;
    while (!done && (n = read(fd, buf, sizeof(buf))) > 0) {
        for (ssize_t i = 0; i < n && !done; i++) {
            if (buf[i] != '\n') {
                if (!skip && len < sizeof(line) - 1) line[len++] = buf[i];
                else skip = 1;
                continue;
            }
            uintptr_t lo, hi;
            line[len] = 0;
            const char *p = hex(line, &lo);
            if (*p == '-') p = hex(p + 1, &hi); else hi = 0;
            len = 0;
            skip = 0;
            if (hi <= start) continue;
            if (lo > start || strlen(p) < 5 || p[1] != 'r' || p[4] != 'p') done = 1;
            else if (hi >= end) ok = done = 1;
            else start = hi;
        }
    }
    close(fd);
    return ok;
}

static int raw_mprotect(void *addr, size_t len, int prot) { return (int)syscall(SYS_mprotect, addr, len, prot); }

EXPORT int mprotect(void *addr, size_t len, int prot) {
    void *copy;
    if (!raw_mprotect(addr, len, prot)) return 0;
    if (errno != EACCES || !(prot & PROT_EXEC) || !len) return -1;
#ifdef LODOS_EXEC_TRACE
    dprintf(2, "LODOS_EXEC mprotect denied %p %zu prot %d\n", addr, len, prot);
#endif

    size_t page = (size_t)getpagesize();
    len = (len + page - 1) & ~(page - 1);
    if (!private_readable((uintptr_t)addr, (uintptr_t)addr + len)) goto denied;
    copy = mmap(NULL, len, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (copy == MAP_FAILED) goto denied;
    memcpy(copy, addr, len);
    __builtin___clear_cache((char *)copy, (char *)copy + len);
    /* Known gap: a write by another thread between memcpy and mremap is lost.
     * The finished copy replaces the old pages in one step, so other threads never see a hole. */
    if (raw_mprotect(copy, len, prot) || mremap(copy, len, len, MREMAP_MAYMOVE | MREMAP_FIXED, addr) == MAP_FAILED) {
        munmap(copy, len);
        goto denied;
    }
    __builtin___clear_cache((char *)addr, (char *)addr + len);
#ifdef LODOS_EXEC_TRACE
    dprintf(2, "LODOS_EXEC anon copy %p %zu\n", addr, len);
#endif
    return 0;
denied:
    errno = EACCES;
    return -1;
}
