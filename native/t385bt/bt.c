// SPDX-License-Identifier: GPL-3.0-or-later
// T385 diag: LD_PRELOAD helper. After $T385_BT_DELAY s (default 20) every thread dumps backtrace() to $T385_BT_OUT.
// ptrace/gdb is unusable under proot, so threads are signalled with tgkill and unwind themselves.
#define _GNU_SOURCE
#include <execinfo.h>
#include <fcntl.h>
#include <pthread.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <dirent.h>
#include <sys/syscall.h>
#include <unistd.h>

static int out_fd = 2;
static volatile int done;

static void handler(int sig) {
  (void)sig;
  void *bt[48];
  char hdr[64];
  int n = backtrace(bt, 48);
  int l = snprintf(hdr, sizeof hdr, "TID %ld\n", (long)syscall(SYS_gettid));
  write(out_fd, hdr, l);
  backtrace_symbols_fd(bt, n, out_fd);
  done = 1;
}

static void *watcher(void *arg) {
  (void)arg;
  const char *d = getenv("T385_BT_DELAY");
  sleep(d ? atoi(d) : 20);
  pid_t pid = getpid(), self = syscall(SYS_gettid);
  DIR *dir = opendir("/proc/self/task");
  struct dirent *e;
  while (dir && (e = readdir(dir))) {
    int tid = atoi(e->d_name);
    if (tid <= 0 || tid == self) continue;
    done = 0;
    syscall(SYS_tgkill, pid, tid, SIGUSR2);
    for (int i = 0; i < 100 && !done; i++) usleep(10000);
  }
  return NULL;
}

__attribute__((constructor)) static void init(void) {
  const char *o = getenv("T385_BT_OUT");
  if (!o) return; /* only the process that was asked to (glmark2 sets it) */
  out_fd = open(o, O_WRONLY | O_CREAT | O_APPEND, 0644);
  if (out_fd < 0) return;
  unsetenv("T385_BT_OUT");
  struct sigaction sa = {.sa_handler = handler};
  sigaction(SIGUSR2, &sa, NULL);
  pthread_t t;
  pthread_create(&t, NULL, watcher, NULL);
  pthread_detach(t);
}
