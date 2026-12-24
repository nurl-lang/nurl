/* Copyright (c) 2026 The NURL Project Developers
 * SPDX-License-Identifier: MIT OR Apache-2.0
 *
 * stdlib/nurl_find.h — the first place of a needle in some bytes, in time
 * linear in both, with no allocation. For the runtime's own searches and for
 * the memmem of a target whose C library has none (Windows, unikernel/nolibc).
 *
 * It starts as the plain search does, which is the fastest on nearly every
 * input: a first byte that fits, then memcmp. Each memcmp is charged with the
 * needle's whole length, and once that comes to more than sixteen times the
 * bytes passed over the rest goes to the Two-Way algorithm (Crochemore and
 * Perrin, 1991), which compares less than twice as many bytes as there are.
 *
 * Needs memcmp and memchr declared before it.
 */
#ifndef NURL_FIND_H
#define NURL_FIND_H

typedef unsigned long long nurl_find_size;

/* Where the largest suffix of n[0..len) begins, by the order of the bytes or,
 * with `down`, by the opposite one; its period goes to *period. */
static nurl_find_size nurl__largest_suffix(const unsigned char *n, nurl_find_size len,
                                           int down, nurl_find_size *period) {
    nurl_find_size best = 0, at = 1, k = 0, p = 1;
    while (at + k < len) {
        unsigned char a = n[at + k], b = n[best + k];
        if (a == b) {
            if (k + 1 == p) { at += p; k = 0; } else k++;
        } else if (down ? a > b : a < b) {
            at += k + 1; k = 0; p = at - best;
        } else {
            best = at; at = best + 1; k = 0; p = 1;
        }
    }
    *period = p;
    return best;
}

static long long nurl__find_two_way(const unsigned char *h, nurl_find_size hlen,
                                    const unsigned char *n, nurl_find_size nlen) {
    /* The needle is cut in two where no shorter shift than its period fits
     * around the cut: what follows it is compared first, left to right. */
    nurl_find_size p_up, p_down;
    nurl_find_size up = nurl__largest_suffix(n, nlen, 0, &p_up);
    nurl_find_size down = nurl__largest_suffix(n, nlen, 1, &p_down);
    nurl_find_size cut = up > down ? up : down;
    nurl_find_size period = up > down ? p_up : p_down;
    nurl_find_size at = 0, k;
    if (cut + period <= nlen && memcmp(n, n + period, (__SIZE_TYPE__)cut) == 0) {
        /* The whole needle repeats with `period`: after a shift by it the
         * first `known` bytes are known to fit. */
        nurl_find_size known = 0;
        while (at + nlen <= hlen) {
            k = cut > known ? cut : known;
            while (k < nlen && n[k] == h[at + k]) k++;
            if (k < nlen) { at += k - cut + 1; known = 0; continue; }
            k = cut;
            while (k > known && n[k - 1] == h[at + k - 1]) k--;
            if (k <= known) return (long long)at;
            at += period;
            known = nlen - period;
        }
        return -1;
    }
    period = (cut > nlen - cut ? cut : nlen - cut) + 1;
    while (at + nlen <= hlen) {
        k = cut;
        while (k < nlen && n[k] == h[at + k]) k++;
        if (k < nlen) { at += k - cut + 1; continue; }
        k = cut;
        while (k > 0 && n[k - 1] == h[at + k - 1]) k--;
        if (k == 0) return (long long)at;
        at += period;
    }
    return -1;
}

/* The offset of n[0..nlen) in h[0..hlen), or -1. An empty needle is at 0. */
static long long nurl__find(const unsigned char *h, nurl_find_size hlen,
                            const unsigned char *n, nurl_find_size nlen) {
    nurl_find_size at = 0, spent = 0;
    if (nlen == 0) return 0;
    while (at + nlen <= hlen) {
        const unsigned char *q =
            (const unsigned char *)memchr(h + at, n[0], (__SIZE_TYPE__)(hlen - nlen - at + 1));
        if (!q) return -1;
        at = (nurl_find_size)(q - h);
        if (nlen == 1 || memcmp(q, n, (__SIZE_TYPE__)nlen) == 0) return (long long)at;
        at++;
        spent += nlen;
        if (spent > 16 * at + 1024) {
            long long rest = nurl__find_two_way(h + at, hlen - at, n, nlen);
            return rest < 0 ? -1 : (long long)at + rest;
        }
    }
    return -1;
}

#endif
