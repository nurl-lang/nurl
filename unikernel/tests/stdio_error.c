/*
 * NURL nolibc — unikernel/tests/stdio_error.c
 *
 * Copyright (c) 2026 The NURL Project Developers
 * SPDX-License-Identifier: MIT OR Apache-2.0
 *
 * A write that failed leaves the stream's error mark, whichever way its
 * bytes went (AGORA-1567).
 *
 * The runtime asks ferror at the program's end whether stdout took
 * everything, and file_close asks it of a file. A block of a buffer's size or
 * more goes past the buffer, straight to the kernel, and that path forgot to
 * leave the mark: the failure was the caller's to notice or nobody's.
 * /dev/full takes nothing, so each write below fails; -nostdlib, like
 * malloc_fuzz. */
#include "../nolibc/nolibc.h"

int ferror(FILE *f);   /* (nolibc.h leaves it to stdio.h) */

static char big[3 * NL_BUFSZ + 1];

static int one(const char *what, int by_fputs, nl_size_t n) {
    FILE *f = fopen("/dev/full", "w");
    int bad;
    if (!f) { printf("%s of %d bytes: /dev/full does not open\n", what, (int)n); return 1; }
    big[n] = 0;
    if (by_fputs) (void)fputs(big, f);
    else (void)fwrite(big, 1, n, f);
    big[n] = 'x';
    fflush(f);
    bad = !ferror(f);
    fclose(f);
    if (bad) printf("%s of %d bytes: failed, and no mark\n", what, (int)n);
    return bad;
}

int main(void) {
    int bad = 0;
    memset(big, 'x', sizeof big);
    bad += one("fputs", 1, 10);
    bad += one("fwrite", 0, 10);
    bad += one("fputs", 1, NL_BUFSZ);
    bad += one("fwrite", 0, NL_BUFSZ);
    bad += one("fputs", 1, 3 * NL_BUFSZ);
    bad += one("fwrite", 0, 3 * NL_BUFSZ);
    if (!bad) printf("6 failed writes, 6 marks\n");
    return bad != 0;
}
