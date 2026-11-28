// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
/* Unit tests for ahb_wsi_proto (byte-for-byte mirror of Rust lodos-wl ahb_proto).
 *
 * Build & run:
 *   cc -std=c11 -Wall -Wextra -Werror -Inative/vk-bridge/icd native/vk-bridge/tests/test_ahb_wsi_proto.c native/vk-bridge/icd/ahb_wsi_proto.c -o /tmp/t && /tmp/t
 */
#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include "ahb_wsi_proto.h"

#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/syscall.h>
#include <unistd.h>

static int g_passed = 0;

#define TEST_ASSERT(cond) do { \
    if (!(cond)) { \
        fprintf(stderr, "FAIL %s:%d: %s\n", __func__, __LINE__, #cond); \
        exit(1); \
    } \
} while (0)

static int make_memfd(size_t sz) {
    int fd = (int)syscall(SYS_memfd_create, "ahb_wsi_test", MFD_CLOEXEC);
    TEST_ASSERT(fd >= 0);
    TEST_ASSERT(ftruncate(fd, (off_t)sz) == 0);
    return fd;
}

static void test_roundtrip_all_opcodes(void) {
    struct lodos_ahb_msg cases[6];
    memset(cases, 0, sizeof(cases));

    cases[0] = ahb_wsi_msg_init(AHB_OP_HELLO, 1u);
    cases[0].slot_id = AHB_WSI_DEFAULT_MAX_SLOTS;
    cases[0].drm_fourcc = AHB_WSI_DRM_FORMAT_ABGR8888;
    cases[0].drm_modifier = AHB_WSI_DRM_FORMAT_MOD_LINEAR;

    cases[1] = ahb_wsi_msg_init(AHB_OP_ALLOC_SLOT, 2u);
    cases[1].surface_id = 42u;
    cases[1].width = 1080u;
    cases[1].height = 2400u;
    cases[1].drm_fourcc = AHB_WSI_DRM_FORMAT_XBGR8888;

    cases[2] = ahb_wsi_msg_init(AHB_OP_ALLOC_REPLY, 2u);
    cases[2].surface_id = 42u;
    cases[2].slot_id = 1u;
    cases[2].width = 1080u;
    cases[2].height = 2400u;
    cases[2].stride_bytes = 4352u;
    cases[2].drm_fourcc = AHB_WSI_DRM_FORMAT_ABGR8888;
    cases[2].flags = AHB_WSI_FLAG_HAS_FD;

    cases[3] = ahb_wsi_msg_init(AHB_OP_PRESENT, 3u);
    cases[3].surface_id = 42u;
    cases[3].slot_id = 1u;
    cases[3].width = 1080u;
    cases[3].height = 2400u;
    cases[3].stride_bytes = 4352u;
    cases[3].drm_fourcc = AHB_WSI_DRM_FORMAT_ABGR8888;
    cases[3].flags = AHB_WSI_FLAG_HAS_FD | AHB_WSI_FLAG_Y_INVERTED;

    cases[4] = ahb_wsi_msg_init(AHB_OP_RELEASE, 4u);
    cases[4].surface_id = 42u;
    cases[4].slot_id = 1u;
    cases[4].status = -EBUSY;

    cases[5] = ahb_wsi_msg_init(AHB_OP_FREE_SLOT, 5u);
    cases[5].surface_id = 42u;
    cases[5].slot_id = 1u;

    for (size_t i = 0; i < 6; i++) {
        uint8_t wire[AHB_WSI_WIRE_SIZE];
        TEST_ASSERT(ahb_wsi_msg_encode(&cases[i], wire) == 0);
        TEST_ASSERT(memcmp(wire, "LAHB", 4) == 0);
        struct lodos_ahb_msg dec;
        TEST_ASSERT(ahb_wsi_msg_decode(wire, sizeof(wire), &dec) == 0);
        TEST_ASSERT(memcmp(&cases[i], &dec, sizeof(dec)) == 0);
    }
    g_passed++;
}

static void test_rust_wire_layout_parity(void) {
    struct lodos_ahb_msg m = ahb_wsi_msg_init(AHB_OP_PRESENT, 0x11223344u);
    m.surface_id = 0x55667788u;
    m.slot_id = 2u;
    m.width = 720u;
    m.height = 1600u;
    m.stride_bytes = 2880u;
    m.drm_fourcc = AHB_WSI_DRM_FORMAT_ABGR8888;
    m.reserved = 0xDEADu; /* encoder must canonicalize padding bytes 36..40 to 0 */
    m.drm_modifier = 0x0102030405060708ull;
    m.status = -5;
    m.flags = AHB_WSI_FLAG_HAS_FD | AHB_WSI_FLAG_Y_INVERTED;

    uint8_t wire[AHB_WSI_WIRE_SIZE];
    TEST_ASSERT(ahb_wsi_msg_encode(&m, wire) == 0);
    /* magic 'LAHB' LE, version 1 LE, opcode 4 LE */
    const uint8_t head[8] = { 'L', 'A', 'H', 'B', 1, 0, 4, 0 };
    TEST_ASSERT(memcmp(wire, head, 8) == 0);
    /* pad bytes 36..40 must be 0 */
    const uint8_t zero4[4] = { 0, 0, 0, 0 };
    TEST_ASSERT(memcmp(wire + 36, zero4, 4) == 0);
    /* modifier LE at offset 40 */
    const uint8_t mod[8] = { 8, 7, 6, 5, 4, 3, 2, 1 };
    TEST_ASSERT(memcmp(wire + 40, mod, 8) == 0);
    /* status -5 LE = 0xFFFFFFFB at offset 48, flags = 3 at offset 52 */
    const uint8_t tail[8] = { 0xFB, 0xFF, 0xFF, 0xFF, 3, 0, 0, 0 };
    TEST_ASSERT(memcmp(wire + 48, tail, 8) == 0);
    g_passed++;
}

static void test_reject_malformed_inputs(void) {
    struct lodos_ahb_msg m = ahb_wsi_msg_init(AHB_OP_HELLO, 1u);
    uint8_t valid[AHB_WSI_WIRE_SIZE];
    TEST_ASSERT(ahb_wsi_msg_encode(&m, valid) == 0);

    struct lodos_ahb_msg out;
    /* short / long */
    TEST_ASSERT(ahb_wsi_msg_decode(valid, 55u, &out) < 0);
    TEST_ASSERT(ahb_wsi_msg_decode(valid, 0u, &out) < 0);

    /* bad magic */
    uint8_t bad[AHB_WSI_WIRE_SIZE];
    memcpy(bad, valid, sizeof(bad));
    bad[0] = 'X';
    TEST_ASSERT(ahb_wsi_msg_decode(bad, sizeof(bad), &out) == -EPROTO);

    /* bad version */
    memcpy(bad, valid, sizeof(bad));
    bad[4] = 99u;
    TEST_ASSERT(ahb_wsi_msg_decode(bad, sizeof(bad), &out) == -EPROTONOSUPPORT);

    /* unknown opcode */
    memcpy(bad, valid, sizeof(bad));
    bad[6] = 77u;
    TEST_ASSERT(ahb_wsi_msg_decode(bad, sizeof(bad), &out) == -EPROTO);
    g_passed++;
}

static void test_reject_wrong_fd_counts_and_closes_fds(void) {
    struct lodos_ahb_msg hello = ahb_wsi_msg_init(AHB_OP_HELLO, 1u);
    TEST_ASSERT(ahb_wsi_validate_fds(&hello, 1) < 0);

    struct lodos_ahb_msg alloc_ok = ahb_wsi_msg_init(AHB_OP_ALLOC_REPLY, 2u);
    alloc_ok.flags = AHB_WSI_FLAG_HAS_FD;
    TEST_ASSERT(ahb_wsi_validate_fds(&alloc_ok, 0) < 0);

    struct lodos_ahb_msg present_mismatch = ahb_wsi_msg_init(AHB_OP_PRESENT, 3u);
    present_mismatch.flags = AHB_WSI_FLAG_HAS_FD;
    TEST_ASSERT(ahb_wsi_validate_fds(&present_mismatch, 0) < 0);

    /* Verify receiver rejects wrong fd count on wire and closes received fds without leak */
    int sv[2];
    TEST_ASSERT(ahb_wsi_seqpacket_pair(sv) == 0);
    int pfd[2];
    TEST_ASSERT(pipe2(pfd, O_CLOEXEC) == 0);

    uint8_t wire[AHB_WSI_WIRE_SIZE];
    TEST_ASSERT(ahb_wsi_msg_encode(&hello, wire) == 0);
    TEST_ASSERT(ahb_wsi_send_raw(sv[0], wire, sizeof(wire), &pfd[0], 1) == 0);
    close(pfd[0]);
    close(pfd[1]);

    struct lodos_ahb_msg rx_msg;
    int rx_fds[AHB_WSI_MAX_FDS];
    int rx_nfds = -1;
    TEST_ASSERT(ahb_wsi_recv_msg(sv[1], &rx_msg, rx_fds, AHB_WSI_MAX_FDS, &rx_nfds) == -EINVAL);
    TEST_ASSERT(rx_nfds == 0);

    close(sv[0]);
    close(sv[1]);
    g_passed++;
}

static void test_socketpair_typed_memfd_and_pipe(void) {
    int sv[2];
    TEST_ASSERT(ahb_wsi_seqpacket_pair(sv) == 0);

    /* Hello without fd */
    struct lodos_ahb_msg hello = ahb_wsi_msg_init(AHB_OP_HELLO, 10u);
    TEST_ASSERT(ahb_wsi_send_msg(sv[0], &hello, NULL, 0) == 0);
    struct lodos_ahb_msg got_hello;
    int got_fds[AHB_WSI_MAX_FDS];
    int nfds = -1;
    TEST_ASSERT(ahb_wsi_recv_msg(sv[1], &got_hello, got_fds, AHB_WSI_MAX_FDS, &nfds) == 1);
    TEST_ASSERT(nfds == 0);
    TEST_ASSERT(memcmp(&hello, &got_hello, sizeof(hello)) == 0);

    /* AllocReply with memfd */
    int mfd = make_memfd(4096);
    struct lodos_ahb_msg reply = ahb_wsi_msg_init(AHB_OP_ALLOC_REPLY, 11u);
    reply.surface_id = 7u;
    reply.slot_id = 0u;
    reply.width = 64u;
    reply.height = 64u;
    reply.stride_bytes = 256u;
    reply.drm_fourcc = AHB_WSI_DRM_FORMAT_ABGR8888;
    reply.flags = AHB_WSI_FLAG_HAS_FD;
    TEST_ASSERT(ahb_wsi_send_msg(sv[1], &reply, &mfd, 1) == 0);

    struct lodos_ahb_msg got_reply;
    TEST_ASSERT(ahb_wsi_recv_msg(sv[0], &got_reply, got_fds, AHB_WSI_MAX_FDS, &nfds) == 1);
    TEST_ASSERT(nfds == 1);
    TEST_ASSERT(memcmp(&reply, &got_reply, sizeof(reply)) == 0);

    const char msg[] = "C-MEMFD-PASS-OK";
    TEST_ASSERT(write(mfd, msg, sizeof(msg)) == (ssize_t)sizeof(msg));
    char rbuf[32] = {0};
    TEST_ASSERT(lseek(got_fds[0], 0, SEEK_SET) == 0);
    TEST_ASSERT(read(got_fds[0], rbuf, sizeof(msg)) == (ssize_t)sizeof(msg));
    TEST_ASSERT(strcmp(rbuf, msg) == 0);

    close(mfd);
    close(got_fds[0]);
    close(sv[0]);
    close(sv[1]);
    g_passed++;
}

static void test_socketpair_raw_two_fds_same_files(void) {
    int sv[2];
    TEST_ASSERT(ahb_wsi_seqpacket_pair(sv) == 0);

    int mfd = make_memfd(256);
    int pfd[2];
    TEST_ASSERT(pipe2(pfd, O_CLOEXEC) == 0);

    struct lodos_ahb_msg m = ahb_wsi_msg_init(AHB_OP_PRESENT, 99u);
    uint8_t wire[AHB_WSI_WIRE_SIZE];
    TEST_ASSERT(ahb_wsi_msg_encode(&m, wire) == 0);
    int send_fds[2] = { mfd, pfd[0] };
    TEST_ASSERT(ahb_wsi_send_raw(sv[0], wire, sizeof(wire), send_fds, 2) == 0);
    close(pfd[0]);

    uint8_t rwire[AHB_WSI_WIRE_SIZE];
    int rx_fds[AHB_WSI_MAX_FDS];
    int nfds = -1;
    ssize_t n = ahb_wsi_recv_raw(sv[1], rwire, sizeof(rwire), rx_fds, AHB_WSI_MAX_FDS, &nfds);
    TEST_ASSERT(n == (ssize_t)AHB_WSI_WIRE_SIZE);
    TEST_ASSERT(nfds == 2);

    const char mtxt[] = "TWO-FD-MEMFD";
    TEST_ASSERT(write(mfd, mtxt, sizeof(mtxt)) == (ssize_t)sizeof(mtxt));
    char mrbuf[32] = {0};
    TEST_ASSERT(lseek(rx_fds[0], 0, SEEK_SET) == 0);
    TEST_ASSERT(read(rx_fds[0], mrbuf, sizeof(mtxt)) == (ssize_t)sizeof(mtxt));
    TEST_ASSERT(strcmp(mrbuf, mtxt) == 0);

    const char ptxt[] = "TWO-FD-PIPE";
    TEST_ASSERT(write(pfd[1], ptxt, sizeof(ptxt)) == (ssize_t)sizeof(ptxt));
    char prbuf[32] = {0};
    TEST_ASSERT(read(rx_fds[1], prbuf, sizeof(ptxt)) == (ssize_t)sizeof(ptxt));
    TEST_ASSERT(strcmp(prbuf, ptxt) == 0);

    close(mfd);
    close(pfd[1]);
    close(rx_fds[0]);
    close(rx_fds[1]);
    close(sv[0]);
    close(sv[1]);
    g_passed++;
}

static void test_recv_eof_clean(void) {
    int sv[2];
    TEST_ASSERT(ahb_wsi_seqpacket_pair(sv) == 0);
    close(sv[0]);

    struct lodos_ahb_msg msg;
    int rx_fds[AHB_WSI_MAX_FDS];
    int nfds = -1;
    TEST_ASSERT(ahb_wsi_recv_msg(sv[1], &msg, rx_fds, AHB_WSI_MAX_FDS, &nfds) == 0);
    TEST_ASSERT(nfds == 0);
    close(sv[1]);
    g_passed++;
}

static const char *resolve_fixture_dir(const char *arg_dir) {
    if (arg_dir && access(arg_dir, R_OK | X_OK) == 0) return arg_dir;
    if (access("tests/fixtures/ahb-wsi", R_OK | X_OK) == 0) return "tests/fixtures/ahb-wsi";
    if (access("../../tests/fixtures/ahb-wsi", R_OK | X_OK) == 0) return "../../tests/fixtures/ahb-wsi";
    return NULL;
}

static int parse_hex_file(const char *path, char *hdr, size_t hdr_cap, uint8_t *bytes,
                          size_t bytes_cap, size_t *out_len) {
    FILE *fp = fopen(path, "r");
    if (!fp) return -1;
    if (!fgets(hdr, (int)hdr_cap, fp)) {
        fclose(fp);
        return -1;
    }
    size_t len = 0;
    unsigned int val = 0;
    while (fscanf(fp, "%x", &val) == 1) {
        TEST_ASSERT(len < bytes_cap);
        TEST_ASSERT(val <= 0xffu);
        bytes[len++] = (uint8_t)val;
    }
    fclose(fp);
    *out_len = len;
    return 0;
}

static struct lodos_ahb_msg parse_header_msg(const char *hdr_line) {
    char buf[512];
    snprintf(buf, sizeof(buf), "%s", hdr_line);
    char *save = NULL;
    char *tok = strtok_r(buf, " \t\r\n", &save);
    TEST_ASSERT(tok && tok[0] == '#');
    tok = (tok[1] != '\0') ? (tok + 1) : strtok_r(NULL, " \t\r\n", &save);
    TEST_ASSERT(tok != NULL);

    uint16_t op = 0;
    if (strcmp(tok, "HELLO") == 0) op = AHB_OP_HELLO;
    else if (strcmp(tok, "ALLOC_SLOT") == 0) op = AHB_OP_ALLOC_SLOT;
    else if (strcmp(tok, "ALLOC_REPLY") == 0) op = AHB_OP_ALLOC_REPLY;
    else if (strcmp(tok, "PRESENT") == 0) op = AHB_OP_PRESENT;
    else if (strcmp(tok, "RELEASE") == 0) op = AHB_OP_RELEASE;
    else if (strcmp(tok, "FREE_SLOT") == 0) op = AHB_OP_FREE_SLOT;
    else TEST_ASSERT(0 && "unknown op token in header");

    struct lodos_ahb_msg msg = ahb_wsi_msg_init(op, 0u);
    while ((tok = strtok_r(NULL, " \t\r\n", &save)) != NULL) {
        char *eq = strchr(tok, '=');
        TEST_ASSERT(eq != NULL);
        *eq = '\0';
        const char *k = tok;
        const char *v = eq + 1;
        if (strcmp(k, "req_id") == 0) msg.req_id = (uint32_t)strtoul(v, NULL, 0);
        else if (strcmp(k, "surface_id") == 0) msg.surface_id = (uint32_t)strtoul(v, NULL, 0);
        else if (strcmp(k, "slot_id") == 0) msg.slot_id = (uint32_t)strtoul(v, NULL, 0);
        else if (strcmp(k, "width") == 0) msg.width = (uint32_t)strtoul(v, NULL, 0);
        else if (strcmp(k, "height") == 0) msg.height = (uint32_t)strtoul(v, NULL, 0);
        else if (strcmp(k, "stride_bytes") == 0) msg.stride_bytes = (uint32_t)strtoul(v, NULL, 0);
        else if (strcmp(k, "drm_fourcc") == 0) msg.drm_fourcc = (uint32_t)strtoul(v, NULL, 0);
        else if (strcmp(k, "drm_modifier") == 0) msg.drm_modifier = (uint64_t)strtoull(v, NULL, 0);
        else if (strcmp(k, "status") == 0) msg.status = (int32_t)strtol(v, NULL, 0);
        else if (strcmp(k, "flags") == 0) msg.flags = (uint32_t)strtoul(v, NULL, 0);
        else TEST_ASSERT(0 && "unknown key in header");
    }
    return msg;
}

static int ends_with_hex(const char *name) {
    size_t n = strlen(name);
    return n >= 4 && strcmp(name + n - 4, ".hex") == 0;
}

static void test_golden_valid_vectors(const char *dir) {
    DIR *dp = opendir(dir);
    TEST_ASSERT(dp != NULL);
    int valid_cnt = 0;
    struct dirent *ent;
    while ((ent = readdir(dp)) != NULL) {
        if (!ends_with_hex(ent->d_name) || strncmp(ent->d_name, "invalid-", 8) == 0) continue;
        char path[512];
        snprintf(path, sizeof(path), "%s/%s", dir, ent->d_name);
        char hdr[512];
        uint8_t bytes[128];
        size_t len = 0;
        TEST_ASSERT(parse_hex_file(path, hdr, sizeof(hdr), bytes, sizeof(bytes), &len) == 0);
        TEST_ASSERT(len == AHB_WSI_WIRE_SIZE);

        struct lodos_ahb_msg expected = parse_header_msg(hdr);
        uint8_t encoded[AHB_WSI_WIRE_SIZE];
        TEST_ASSERT(ahb_wsi_msg_encode(&expected, encoded) == 0);
        TEST_ASSERT(memcmp(encoded, bytes, AHB_WSI_WIRE_SIZE) == 0);

        struct lodos_ahb_msg decoded;
        TEST_ASSERT(ahb_wsi_msg_decode(bytes, len, &decoded) == 0);
        TEST_ASSERT(memcmp(&decoded, &expected, sizeof(decoded)) == 0);
        valid_cnt++;
    }
    closedir(dp);
    TEST_ASSERT(valid_cnt >= 6);
    g_passed++;
}

static void test_golden_invalid_vectors(const char *dir) {
    DIR *dp = opendir(dir);
    TEST_ASSERT(dp != NULL);
    int invalid_cnt = 0;
    struct dirent *ent;
    while ((ent = readdir(dp)) != NULL) {
        if (!ends_with_hex(ent->d_name) || strncmp(ent->d_name, "invalid-", 8) != 0) continue;
        char path[512];
        snprintf(path, sizeof(path), "%s/%s", dir, ent->d_name);
        char hdr[512];
        uint8_t bytes[128];
        size_t len = 0;
        TEST_ASSERT(parse_hex_file(path, hdr, sizeof(hdr), bytes, sizeof(bytes), &len) == 0);

        struct lodos_ahb_msg decoded;
        TEST_ASSERT(ahb_wsi_msg_decode(bytes, len, &decoded) < 0);
        invalid_cnt++;
    }
    closedir(dp);
    TEST_ASSERT(invalid_cnt >= 3);
    g_passed++;
}

static void test_alloc_reply_error_and_invalid_encode(void) {
    struct lodos_ahb_msg err_reply = ahb_wsi_msg_init(AHB_OP_ALLOC_REPLY, 9u);
    err_reply.status = -ENOMEM;
    TEST_ASSERT(ahb_wsi_validate_fds(&err_reply, 0) == 0);
    TEST_ASSERT(ahb_wsi_validate_fds(&err_reply, 1) < 0);

    struct lodos_ahb_msg bad_op = ahb_wsi_msg_init(99u, 1u);
    uint8_t wire[AHB_WSI_WIRE_SIZE];
    TEST_ASSERT(ahb_wsi_msg_encode(&bad_op, wire) == -EPROTO);
    g_passed++;
}

int main(int argc, char **argv) {
    const char *dir = resolve_fixture_dir(argc > 1 ? argv[1] : NULL);
    TEST_ASSERT(dir != NULL);
    test_roundtrip_all_opcodes();
    test_rust_wire_layout_parity();
    test_reject_malformed_inputs();
    test_reject_wrong_fd_counts_and_closes_fds();
    test_socketpair_typed_memfd_and_pipe();
    test_socketpair_raw_two_fds_same_files();
    test_recv_eof_clean();
    test_golden_valid_vectors(dir);
    test_golden_invalid_vectors(dir);
    test_alloc_reply_error_and_invalid_encode();
    printf("AHB_WSI_PROTO_TESTS OK %d\n", g_passed);
    return 0;
}
