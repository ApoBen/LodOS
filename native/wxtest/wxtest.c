// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
// T279: which W^X mappings an app domain may make executable. One "CASE x=..." line per case.
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <unistd.h>

typedef int (*fn_t)(void);
#define PAGE 4096
// aarch64: mov w0,#42 ; ret
static const unsigned int code[2] = {0x52800540u, 0xd65f03c0u};

static const char *en(int e) {
  switch (e) {
    case EACCES: return "EACCES";
    case EPERM: return "EPERM";
    case ENOMEM: return "ENOMEM";
    case EINVAL: return "EINVAL";
    default: return "EOTHER";
  }
}
static void line(char c, int err, int ret) {
  if (err) printf("CASE %c=%s\n", c, en(err));
  else printf("CASE %c=ok ret=%d\n", c, ret);
  fflush(stdout);
}
static int make_file(const char *path) {
  int fd = open(path, O_CREAT | O_RDWR | O_TRUNC, 0700);
  if (fd < 0) return -1;
  if (ftruncate(fd, PAGE) || pwrite(fd, code, sizeof code, 0) != sizeof code) { close(fd); return -1; }
  return fd;
}
// file-backed MAP_PRIVATE, written (COW, like a relocated PE image), then mprotect to RX
static int file_cow(int fd, int *ret) {
  void *p = mmap(NULL, PAGE, PROT_READ | PROT_WRITE, MAP_PRIVATE, fd, 0);
  if (p == MAP_FAILED) return errno;
  memcpy(p, code, sizeof code);
  __builtin___clear_cache((char *)p, (char *)p + PAGE);  // icache sync before running new code
  if (mprotect(p, PAGE, PROT_READ | PROT_EXEC)) return errno;
  *ret = ((fn_t)p)();
  return 0;
}
// file-backed PROT_READ|PROT_EXEC mapping, no writes
static int file_exec(const char *path, int *ret) {
  int fd = open(path, O_RDONLY);
  if (fd < 0) return errno;
  void *p = mmap(NULL, PAGE, PROT_READ | PROT_EXEC, MAP_PRIVATE, fd, 0);
  close(fd);
  if (p == MAP_FAILED) return errno;
  *ret = ((fn_t)p)();
  return 0;
}
// anonymous; rwx=1 maps RWX directly, rwx=0 maps RW then mprotect RX
static int anon(int rwx, int *ret) {
  int prot = rwx ? PROT_READ | PROT_WRITE | PROT_EXEC : PROT_READ | PROT_WRITE;
  void *p = mmap(NULL, PAGE, prot, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
  if (p == MAP_FAILED) return errno;
  memcpy(p, code, sizeof code);
  __builtin___clear_cache((char *)p, (char *)p + PAGE);
  if (!rwx && mprotect(p, PAGE, PROT_READ | PROT_EXEC)) return errno;
  *ret = ((fn_t)p)();
  return 0;
}

int main(void) {
  int ret = 0, err;
  printf("UID %d\n", (int)getuid());
  const char *path = "wx_a.bin";
  int fd = make_file(path);
  if (fd < 0) { printf("setup failed errno=%d\n", errno); return 1; }
  err = file_cow(fd, &ret); line('a', err, ret);
  close(fd);
  err = file_exec(path, &ret); line('b', err, ret);
  err = anon(1, &ret); line('c', err, ret);
  err = anon(0, &ret); line('d', err, ret);
  int mfd = syscall(SYS_memfd_create, "wxtest", 1U /* MFD_CLOEXEC */);
  if (mfd < 0 || ftruncate(mfd, PAGE) || pwrite(mfd, code, sizeof code, 0) != sizeof code)
    err = errno;
  else
    err = file_cow(mfd, &ret);
  line('e', err, ret);
  return 0;
}
