// SPDX-License-Identifier: GPL-3.0-or-later
// T434 diagnostic: test anonymous executable memory under the LodOS app uid.
#include <errno.h>
#include <stdio.h>
#include <string.h>
#include <sys/mman.h>
#include <fcntl.h>
#include <unistd.h>

int main(int argc, char **argv) {
    long page = sysconf(_SC_PAGESIZE);
    void *p = mmap(NULL, (size_t)page, PROT_READ | PROT_WRITE,
                   MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (p == MAP_FAILED) {
        printf("MMAP_RW=FAIL errno=%d (%s)\n", errno, strerror(errno));
        return 1;
    }
    errno = 0;
    if (mprotect(p, (size_t)page, PROT_READ | PROT_EXEC) != 0) {
        int e = errno;
        printf("MPROTECT_RX=FAIL errno=%d (%s)\n", e, strerror(e));
        munmap(p, (size_t)page);
        return 2;
    }
    puts("MPROTECT_RX=OK");
    munmap(p, (size_t)page);

    p = mmap(NULL, (size_t)page, PROT_READ | PROT_WRITE | PROT_EXEC,
             MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (p == MAP_FAILED) {
        printf("MMAP_RWX=FAIL errno=%d (%s)\n", errno, strerror(errno));
        return 3;
    }
    errno = 0;
    if (mprotect(p, (size_t)page, PROT_READ | PROT_EXEC) != 0) {
        int e = errno;
        printf("RWX_TO_RX=FAIL errno=%d (%s)\n", e, strerror(e));
        munmap(p, (size_t)page);
        return 4;
    }
    puts("RWX_TO_RX=OK");
    munmap(p, (size_t)page);
    if (argc > 1) {
        int fd = open(argv[1], O_RDONLY);
        if (fd < 0) {
            printf("OPEN_FILE=FAIL errno=%d (%s)\n", errno, strerror(errno));
            return 5;
        }
        p = mmap(NULL, (size_t)page, PROT_READ, MAP_PRIVATE, fd, 0);
        if (p == MAP_FAILED) {
            printf("MMAP_FILE_R=FAIL errno=%d (%s)\n", errno, strerror(errno));
            close(fd);
            return 6;
        }
        errno = 0;
        if (mprotect(p, (size_t)page, PROT_READ | PROT_EXEC) != 0) {
            int e = errno;
            printf("FILE_R_TO_RX=FAIL errno=%d (%s)\n", e, strerror(e));
            munmap(p, (size_t)page);
            close(fd);
            return 7;
        }
        puts("FILE_R_TO_RX=OK");
        munmap(p, (size_t)page);
        close(fd);
    }
    return 0;
}
