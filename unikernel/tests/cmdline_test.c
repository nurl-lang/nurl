/*
 * NURL unikernel — unikernel/tests/cmdline_test.c
 *
 * Copyright (c) 2026 The NURL Project Developers
 * SPDX-License-Identifier: MIT OR Apache-2.0
 *
 * The kernel command line's grammar (boot/cmdenv.c), on the host.
 *
 * Every platform file hands the hypervisor's string to the same two
 * functions, so this is the one place the grammar is pinned: the
 * spellings QEMU, GRUB and Firecracker pass through untouched, and the
 * one Unikraft Cloud composes itself — `netdev.ip=`, `env.vars=` and a
 * `--` before the program's arguments — byte for byte as an instance
 * there printed it.
 */
#include <stdio.h>
#include <string.h>

int nl_env_from_cmdline(const char *cl, char *buf, unsigned long bufsz,
                        char **envv, int envmax);
int nl_argv_from_cmdline(const char *cl, char *buf, unsigned long bufsz,
                         char **argv, int argmax);
unsigned long nl_parse_addr(const char *s);

static int fails, checks;

static void expect_list(const char *what, char **got, int n, const char *const *want)
{
    int wn = 0;
    while (want[wn]) wn++;
    checks++;
    int ok = n == wn && got[n] == 0;
    for (int i = 0; ok && i < n; i++)
        if (strcmp(got[i], want[i]) != 0) ok = 0;
    if (ok) return;
    fails++;
    printf("FAIL %s\n  got  (%d):", what, n);
    for (int i = 0; i < n; i++) printf(" [%s]", got[i]);
    printf("\n  want (%d):", wn);
    for (int i = 0; i < wn; i++) printf(" [%s]", want[i]);
    printf("\n");
}

static void env_case(const char *what, const char *cl, const char *const *want)
{
    char buf[2048];
    char *envv[33];
    int n = nl_env_from_cmdline(cl, buf, sizeof buf, envv, 32);
    expect_list(what, envv, n, want);
}

static void argv_case(const char *what, const char *cl, const char *const *want)
{
    char buf[1024];
    char *argv[33];
    int n = nl_argv_from_cmdline(cl, buf, sizeof buf, argv, 32);
    expect_list(what, argv, n, want);
}

#define L(...) ((const char *const[]){__VA_ARGS__, 0})
#define NONE ((const char *const[]){0})

/* What a Unikraft Cloud instance was handed (fra metro, 2026-12-13),
 * created with env {FOO: bar, NPROXY_CONFIG: /x.toml} and args
 * [arg1, arg2]. */
static const char UKC[] =
    "unikraft netdev.ip=\"10.0.10.125/30:10.0.10.126:10.0.10.126::nurl-probe:internal\" "
    "env.vars=FOO=bar env.vars=NPROXY_CONFIG=/x.toml pci=off "
    "ukp.boottimer_addr=0xd0000000 virtio_mmio.device=4K@0xc0001000:5 "
    "virtio_mmio.device=4K@0xc0002000:6 virtio_mmio.device=4K@0xc0003000:7 "
    "-- arg1 arg2";

int main(void)
{
    /* ── the grammar every loader already used ──────────────────── */
    env_case("null line", 0, NONE);
    env_case("plain keys", "tsc_khz=1000 wallclock=17 quiet",
             L("tsc_khz=1000", "wallclock=17"));
    env_case("quoted value keeps its spaces", "msg=\"a b\" k=v",
             L("msg=a b", "k=v"));
    env_case("GRUB's re-quoting reads the same", "\"msg=a b\" k=v",
             L("msg=a b", "k=v"));
    env_case("args= is argv's", "args=\"x y\" k=v", L("k=v"));
    {
        /* QEMU's AArch64 virt board: 32 virtio-mmio transports, each a
         * `virtio_mmio.device=` token, plus the host's keys. The device
         * list is not configuration and must not crowd the keys out. */
        char line[4096];
        unsigned long n = 0;
        n += (unsigned long)snprintf(line + n, sizeof line - n, "wallclock=17 k=v");
        for (int i = 0; i < 32; i++)
            n += (unsigned long)snprintf(line + n, sizeof line - n,
                                         " virtio_mmio.device=512@0x%x:%d", 0xa000000 + 0x200 * i, 48 + i);
        env_case("the device list is not environment", line, L("wallclock=17", "k=v"));
    }

    argv_case("null line", 0, L("nurl"));
    argv_case("args= quoted", "k=v args=\"alpha beta\" z=1",
              L("nurl", "alpha", "beta"));
    argv_case("args= GRUB-quoted", "k=v \"args=alpha beta\" z=1",
              L("nurl", "alpha", "beta"));
    argv_case("args= unquoted", "args=solo k=v", L("nurl", "solo"));
    argv_case("myargs= is not the key", "myargs=\"no\"", L("nurl"));
    /* QEMU microvm appends its device list AFTER -append: a program
     * reading "the rest of the line" would get it as arguments. */
    argv_case("args= inside another token's value is that value",
              "msg=\"args=wrong\" args=\"right\"", L("nurl", "right"));
    argv_case("args= after -- is an argument, not the key",
              "-- args=x y", L("nurl", "args=x", "y"));
    argv_case("no args, devices appended",
              "k=v virtio_mmio.device=512@0xfeb00000:12", L("nurl"));

    /* ── Unikraft's boot parameters ─────────────────────────────── */
    env_case("env.vars= is the variable itself",
             "env.vars=FOO=bar env.vars=B=\"x y\"",
             L("FOO=bar", "B=x y"));
    env_case("env.vars= without an assignment is nothing",
             "env.vars=FOO env.vars==x k=v", L("k=v"));
    env_case("netdev.ip= states ip, gw and dns",
             "netdev.ip=10.0.0.5/24:10.0.0.1:10.0.0.53::host:dom",
             L("netdev.ip=10.0.0.5/24:10.0.0.1:10.0.0.53::host:dom",
               "ip=10.0.0.5/24", "gw=10.0.0.1", "dns=10.0.0.53"));
    env_case("netdev.ip= with only an address",
             "netdev.ip=10.0.0.5/24", L("netdev.ip=10.0.0.5/24", "ip=10.0.0.5/24"));
    env_case("netdev.ip= second resolver when the first is empty",
             "netdev.ip=10.0.0.5/24:::10.0.0.54",
             L("netdev.ip=10.0.0.5/24:::10.0.0.54", "ip=10.0.0.5/24", "dns=10.0.0.54"));
    env_case("an explicit ip=/gw=/dns= wins over netdev.ip=",
             "ip=192.168.1.2/24 netdev.ip=10.0.0.5/24:10.0.0.1:10.0.0.53 dns=9.9.9.9",
             L("ip=192.168.1.2/24", "netdev.ip=10.0.0.5/24:10.0.0.1:10.0.0.53",
               "dns=9.9.9.9", "gw=10.0.0.1"));
    env_case("only the first netdev.ip= (one interface)",
             "netdev.ip=10.0.0.5/24 netdev.ip=10.9.9.9/8",
             L("netdev.ip=10.0.0.5/24", "netdev.ip=10.9.9.9/8", "ip=10.0.0.5/24"));
    env_case("nothing after -- is configuration",
             "k=v -- a=b c", L("k=v"));
    env_case("Unikraft Cloud's line", UKC,
             L("netdev.ip=10.0.10.125/30:10.0.10.126:10.0.10.126::nurl-probe:internal",
               "FOO=bar", "NPROXY_CONFIG=/x.toml", "pci=off",
               "ukp.boottimer_addr=0xd0000000",
               "ip=10.0.10.125/30", "gw=10.0.10.126", "dns=10.0.10.126"));

    argv_case("-- passes the rest through", "k=v -- a b  c", L("nurl", "a", "b", "c"));
    argv_case("-- with a quoted argument", "-- \"a b\" c", L("nurl", "a b", "c"));
    argv_case("args= wins over --", "args=\"x\" -- a b", L("nurl", "x"));
    argv_case("-- at the end is no arguments", "k=v --", L("nurl"));
    argv_case("--x is not the separator", "--x a", L("nurl"));
    argv_case("Unikraft Cloud's line", UKC, L("nurl", "arg1", "arg2"));

    /* ── capacity: never past the buffer, never past the list ─────
     * The environment is configuration, and configuration that does not
     * fit is an error (-1, and the platform stops the boot), never a
     * quietly shorter list. */
    {
        char small[16];
        char *envv[9];
        int n;
        checks++;
        n = nl_env_from_cmdline("a=1 bbbbbbbbbbbbbbbbbbbb=2 c=3", small, sizeof small, envv, 8);
        if (n != -1 || envv[0] != 0) { fails++; printf("FAIL a token that does not fit: %d\n", n); }
        checks++;
        n = nl_env_from_cmdline("a=1 b=2 c=3", small, sizeof small, envv, 2);
        if (n != -1 || envv[0] != 0) { fails++; printf("FAIL more settings than the list: %d\n", n); }
        char big[256];
        checks++;
        n = nl_env_from_cmdline("a=1 b=2 netdev.ip=10.0.0.5/24:10.0.0.1", big, sizeof big, envv, 4);
        if (n != -1) { fails++; printf("FAIL netdev.ip's derived keys do not fit: %d, want -1\n", n); }
        n = nl_env_from_cmdline("a=1 netdev.ip=10.0.0.5/24:10.0.0.1", big, sizeof big, envv, 4);
        expect_list("netdev.ip's derived keys exactly fit", envv, n,
                    L("a=1", "netdev.ip=10.0.0.5/24:10.0.0.1", "ip=10.0.0.5/24", "gw=10.0.0.1"));
        n = nl_env_from_cmdline("ip=1.2.3.4/8 gw=1.0.0.1 dns=1.0.0.2 netdev.ip=10.0.0.5/24:10.0.0.1:10.0.0.53",
                                big, sizeof big, envv, 4);
        expect_list("explicit keys need no room for derived ones", envv, n,
                    L("ip=1.2.3.4/8", "gw=1.0.0.1", "dns=1.0.0.2",
                      "netdev.ip=10.0.0.5/24:10.0.0.1:10.0.0.53"));
        char *argv[3];
        n = nl_argv_from_cmdline("-- a b c d", small, sizeof small, argv, 2);
        expect_list("argmax is a cap", argv, n, L("nurl", "a"));
    }

    /* ── an address a key states ────────────────────────────────── */
    {
        static const struct { const char *s; unsigned long v; } A[] = {
            {"0xd0000000", 0xd0000000UL}, {"0XD0000000", 0xd0000000UL},
            {"0xffffffffffffffff", ~0UL}, {0, 0}, {"", 0}, {"0x", 0},
            {"3489660928", 0}, {"0xd000000g", 0}, {"0x10000000000000000", 0},
            {"d0000000", 0}, {"0xd0000000 ", 0},
        };
        for (unsigned i = 0; i < sizeof A / sizeof A[0]; i++) {
            checks++;
            unsigned long got = nl_parse_addr(A[i].s);
            if (got != A[i].v) {
                fails++;
                printf("FAIL nl_parse_addr(%s) = %#lx, want %#lx\n",
                       A[i].s ? A[i].s : "NULL", got, A[i].v);
            }
        }
    }

    if (fails) { printf("%d of %d cases failed\n", fails, checks); return 1; }
    printf("%d cases\n", checks);
    return 0;
}
