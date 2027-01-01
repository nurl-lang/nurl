/* Copyright (c) 2026 The NURL Project Developers
 * SPDX-License-Identifier: MIT OR Apache-2.0
 *
 * A name server that takes its time, for tests/net_sim.nu: looking up
 * `slow.test` takes three seconds and finds nothing, looking up `late.test` one
 * second and finds this host. Linked into the program, this comes before the C
 * library's own. */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <netdb.h>
#include <string.h>
#include <unistd.h>

int getaddrinfo(const char *host, const char *port, const struct addrinfo *hints, struct addrinfo **res) {
    if (host && !strcmp(host, "slow.test")) { sleep(3); return EAI_NONAME; }
    if (host && !strcmp(host, "late.test")) { sleep(1); host = "127.0.0.1"; }
    int (*real)(const char *, const char *, const struct addrinfo *, struct addrinfo **);
    *(void **)&real = dlsym(RTLD_NEXT, "getaddrinfo");
    return real(host, port, hints, res);
}
