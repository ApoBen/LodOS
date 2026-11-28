// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
#define _GNU_SOURCE
#include "ring.h"
#include <errno.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/resource.h>
#include <time.h>
#include <unistd.h>

#define BURST_ROUNDS 200000u
#define SPARSE_ROUNDS 1000u

typedef struct {
    ring *requests;
    ring *responses;
    uint32_t rounds;
} server_args;

static void *server_main(void *opaque) {
    server_args *a = opaque;
    uint32_t value;
    for (uint32_t i = 0; i < a->rounds; i++) {
        if (ring_pop(a->requests, &value, sizeof(value)) != (int64_t)sizeof(value)) abort();
        if (ring_push(a->responses, &value, sizeof(value))) abort();
    }
    return NULL;
}

static double now_seconds(void) {
    struct timespec ts;
    if (clock_gettime(CLOCK_MONOTONIC, &ts)) abort();
    return (double)ts.tv_sec + (double)ts.tv_nsec / 1e9;
}

static double cpu_seconds(void) {
    struct rusage ru;
    if (getrusage(RUSAGE_SELF, &ru)) abort();
    return (double)ru.ru_utime.tv_sec + (double)ru.ru_utime.tv_usec / 1e6 +
           (double)ru.ru_stime.tv_sec + (double)ru.ru_stime.tv_usec / 1e6;
}

static int compare_double(const void *a, const void *b) {
    double x = *(const double *)a, y = *(const double *)b;
    return (x > y) - (x < y);
}

static void run_mode(const char *name, uint32_t rounds, int sparse) {
    ring requests = {0}, responses = {0};
    if (ring_create(&requests, 4096) || ring_create(&responses, 4096)) abort();
    server_args args = {&requests, &responses, rounds};
    pthread_t server;
    if (pthread_create(&server, NULL, server_main, &args)) abort();
    double *latencies = malloc((size_t)rounds * sizeof(*latencies));
    if (!latencies) abort();
    uint32_t value = 1, reply;
    double cpu_start = cpu_seconds();
    for (uint32_t i = 0; i < rounds; i++) {
        if (sparse && i) {
            struct timespec delay = {0, 2000000};
            while (nanosleep(&delay, &delay) && errno == EINTR) {}
        }
        double start = now_seconds();
        if (ring_push(&requests, &value, sizeof(value))) abort();
        if (ring_pop(&responses, &reply, sizeof(reply)) != (int64_t)sizeof(reply)) abort();
        latencies[i] = (now_seconds() - start) * 1e6;
        value++;
    }
    double cpu_ms = (cpu_seconds() - cpu_start) * 1000.0;
    if (pthread_join(server, NULL)) abort();
    qsort(latencies, rounds, sizeof(*latencies), compare_double);
    if (sparse)
        printf("RINGBENCH %s p50_us=%.3f cpu_ms=%.3f\n", name, latencies[rounds / 2], cpu_ms);
    else
        printf("RINGBENCH %s p50_us=%.3f p99_us=%.3f cpu_ms=%.3f\n", name,
               latencies[rounds / 2], latencies[(rounds * 99u) / 100u], cpu_ms);
    free(latencies);
    ring_destroy(&requests);
    ring_destroy(&responses);
}

int main(void) {
    run_mode("burst", BURST_ROUNDS, 0);
    run_mode("sparse", SPARSE_ROUNDS, 1);
    return 0;
}
