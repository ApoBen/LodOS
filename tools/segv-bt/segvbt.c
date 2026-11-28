// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
#define _GNU_SOURCE
#include <dlfcn.h>
#include <execinfo.h>
#include <fcntl.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

static void capture(int sig, siginfo_t *info, void *context)
{
    (void)context;
    const char *path = "/tmp/lodos-gpu/t091-bt.txt";
    int fd = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0644);
    if (fd >= 0) {
        dprintf(fd, "signal %d fault address %p\n", sig,
                info ? info->si_addr : NULL);
        void *frames[128];
        int count = backtrace(frames, 128);
        for (int i = 0; i < count; ++i) {
            Dl_info d;
            uintptr_t addr = (uintptr_t)frames[i];
            if (dladdr(frames[i], &d) && d.dli_fname) {
                uintptr_t base = (uintptr_t)d.dli_fbase;
                dprintf(fd, "#%d %p in %s (%s+0x%lx)\n", i, frames[i],
                        d.dli_sname ? d.dli_sname : "??", d.dli_fname,
                        (unsigned long)(addr - base));
            } else {
                dprintf(fd, "#%d %p in ?? (??+0x0)\n", i, frames[i]);
            }
        }
        fsync(fd);
        close(fd);
    }
    signal(sig, SIG_DFL);
    raise(sig);
    _exit(128 + sig);
}

__attribute__((constructor)) static void install_handlers(void)
{
    struct sigaction action;
    action.sa_sigaction = capture;
    sigemptyset(&action.sa_mask);
    action.sa_flags = SA_SIGINFO | SA_RESETHAND;
    sigaction(SIGSEGV, &action, NULL);
    sigaction(SIGABRT, &action, NULL);
}
