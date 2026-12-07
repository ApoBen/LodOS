/* SPDX-License-Identifier: GPL-3.0-or-later */
/* Bionic API 21 does not export the API 23 stderr data symbol. */
#include <stdio.h>
#undef stderr
static inline FILE *lodos_android_stderr(void) {
    static FILE *stream;
    if (stream == NULL)
        stream = fdopen(2, "w");
    return stream;
}
#define stderr (lodos_android_stderr())
