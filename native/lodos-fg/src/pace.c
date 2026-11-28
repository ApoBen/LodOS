// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
#define _POSIX_C_SOURCE 200809L
#include "pace.h"

#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>

static int target_fps;
static int initialized;
static char file_path[4096];
static time_t checked_at;
static struct timespec file_mtime;
static int have_mtime;
static int file_fps;
static struct timespec deadline;
static struct timespec last_frame;
static int have_last_frame;
static int paced_target;
static double elapsed;
static unsigned int measured_count, log_count;
static int stats_on;

static int valid_fps(const char *text) {
  if (!text || !*text)
    return 0;
  char *end = NULL;
  long value = strtol(text, &end, 10);
  while (end && (*end == ' ' || *end == '\t' || *end == '\r' || *end == '\n'))
    end++;
  return end && end != text && !*end && value >= 5 && value <= 240
             ? (int)value
             : 0;
}

static int read_file_fps(void) {
  const char *path = getenv("LODOS_FG_FPS_FILE");
  if (!path || !*path || strlen(path) >= sizeof(file_path)) {
    file_path[0] = '\0';
    have_mtime = 0;
    return 0;
  }
  if (strcmp(path, file_path)) {
    strcpy(file_path, path);
    have_mtime = 0;
  }
  struct stat st;
  if (stat(file_path, &st) != 0) {
    have_mtime = 0;
    file_fps = 0;
    return 0;
  }
  struct timespec mt = st.st_mtim;
  if (have_mtime && mt.tv_sec == file_mtime.tv_sec && mt.tv_nsec == file_mtime.tv_nsec)
    return file_fps;
  file_mtime = mt;
  have_mtime = 1;
  FILE *f = fopen(file_path, "r");
  if (!f) {
    file_fps = 0;
    return 0;
  }
  char buf[64];
  size_t n = fread(buf, 1, sizeof(buf) - 1, f);
  fclose(f);
  buf[n] = '\0';
  file_fps = valid_fps(buf);
  return file_fps;
}

static struct timespec add_ns(struct timespec t, long ns) {
  t.tv_sec += ns / 1000000000L;
  t.tv_nsec += ns % 1000000000L;
  if (t.tv_nsec >= 1000000000L) {
    t.tv_sec++;
    t.tv_nsec -= 1000000000L;
  }
  return t;
}

static int at_or_after(struct timespec a, struct timespec b) {
  return a.tv_sec > b.tv_sec || (a.tv_sec == b.tv_sec && a.tv_nsec >= b.tv_nsec);
}

void lodos_fg_pace(void) {
  struct timespec now;
  clock_gettime(CLOCK_MONOTONIC, &now);
  if (!initialized) {
    target_fps = valid_fps(getenv("LODOS_FG_FPS_CAP"));
    stats_on = getenv("LODOS_FG_STATS") && !strcmp(getenv("LODOS_FG_STATS"), "1");
    checked_at = now.tv_sec;
    int from_file = read_file_fps();
    if (from_file)
      target_fps = from_file;
    deadline = now;
    paced_target = target_fps;
    initialized = 1;
  } else {
    if (now.tv_sec != checked_at) {
      checked_at = now.tv_sec;
      int from_file = read_file_fps();
      if (from_file)
        target_fps = from_file;
      else {
        int cap = valid_fps(getenv("LODOS_FG_FPS_CAP"));
        target_fps = cap;
      }
    }
  }

  if (target_fps > 0) {
    long period = 1000000000L / target_fps;
    /* Keep the absolute cadence across small overruns. If at least one full
     * period was missed, restart from now so we do not try to catch up. */
    struct timespec stale = add_ns(deadline, period);
    if (target_fps != paced_target || at_or_after(now, stale))
      deadline = now;
    deadline = add_ns(deadline, period);
    paced_target = target_fps;
    int rc;
    do {
      rc = clock_nanosleep(CLOCK_MONOTONIC, TIMER_ABSTIME, &deadline, NULL);
    } while (rc == EINTR);
  } else {
    deadline = now;
    paced_target = 0;
  }

  /* Measure the application frame interval at the point that will proceed
   * to the real present, after any pacing sleep. */
  clock_gettime(CLOCK_MONOTONIC, &now);
  if (have_last_frame) {
    double dt = (double)(now.tv_sec - last_frame.tv_sec) +
                (double)(now.tv_nsec - last_frame.tv_nsec) / 1e9;
    if (dt > 0.0) {
      elapsed += dt;
      measured_count++;
    }
  }
  last_frame = now;
  have_last_frame = 1;

  if (stats_on && ++log_count % 30 == 0) {
    double fps = measured_count && elapsed > 0.0 ? measured_count / elapsed : 0.0;
    fprintf(stderr, "LODOS_FG pace target=%d fps=%.2f\n", target_fps, fps);
    elapsed = 0.0;
    measured_count = 0;
  }
}
