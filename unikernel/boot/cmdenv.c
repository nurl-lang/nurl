/*
 * NURL unikernel — unikernel/boot/cmdenv.c
 *
 * Copyright (c) 2026 The NURL Project Developers
 * SPDX-License-Identifier: MIT OR Apache-2.0
 *
 * The kernel command line IS the environment and the argument vector.
 * Plan B7 promised "getenv + CLI args from kernel cmdline (key=value
 * pairs plus a passthrough for argv)", and this file is both halves,
 * for all three platform files the way boot/fdt.c is: the same cmdline
 * grammar exists on every board, and three copies of a token scanner
 * is how the AArch64 walker got its hard-coded depth (and how two of
 * the three argv scanners missed GRUB's quoting).
 *
 * ENVIRONMENT. Every `key=value` token becomes one environ entry,
 * except `args="…"` (that token is argv's) and `virtio_mmio.device=…`
 * (the hypervisor's device list, which hal/virtio.nu reads off the raw
 * line). A value may be quoted to
 * carry spaces — GRUB re-quotes the whole line, so quotes appear
 * around values that never had them under QEMU; they are dropped,
 * which makes the two spellings read identically.
 *
 * ARGUMENTS. `args="…"`, split on spaces. Without that key, whatever
 * follows a bare `--` token — the Linux convention, and how Unikraft
 * Cloud passes an instance's `args`. Never "the rest of the line"
 * otherwise: QEMU microvm APPENDS its `virtio_mmio.device=` entries
 * after -append, so a program taking the tail would receive the
 * hypervisor's device list as arguments. (Under QEMU, then, a `--` you
 * write is followed by QEMU's own entries too: use `args="…"` there.)
 *
 * UNIKRAFT'S BOOT PARAMETERS. Unikraft Cloud composes the command line
 * itself, in Unikraft's library-parameter spelling, and the image has
 * no say in it. Read as of 2026-12-13 from a running instance:
 *
 *   unikraft netdev.ip="A/P:GW:DNS0:DNS1:HOST:DOMAIN" env.vars=K=V …
 *     pci=off ukp.boottimer_addr=… virtio_mmio.device=… -- ARGS…
 *
 * so two of its keys are translated here, once, rather than taught to
 * every reader:
 *
 *   env.vars=K=V  is the variable K=V itself (repeated per variable).
 *   netdev.ip=…   states the address, the gateway and the resolver:
 *                 `ip=A/P`, `gw=GW`, `dns=DNS0` (DNS1 if DNS0 is
 *                 empty) are appended for the keys the line does not
 *                 state explicitly — an explicit key is the more
 *                 specific statement and wins. The first netdev.ip=
 *                 only: this guest drives one interface. The fields
 *                 are passed through unvalidated; the network layer
 *                 validates `ip=`/`gw=`/`dns=` and refuses a malformed
 *                 one with exit 127, exactly as if typed by hand. So a
 *                 told address is still told: no DHCP runs.
 *
 * Nothing after `--` is configuration: those tokens are arguments.
 *
 * FULL IS AN ERROR. A line with more settings than the platform's list
 * holds, or more bytes than its buffer, answers -1 and the platform file
 * stops the boot saying so. Dropping the tail quietly would drop what
 * the host stated — a `netdev.ip=` whose derived `ip=` no longer fits
 * becomes a guest that runs DHCP on a network that has none.
 */

/* Everything here runs once, at boot, over a line of a few hundred
 * bytes: `cold` has the compiler optimise it for size (the byte loops
 * are not unrolled or vectorised), which is what an image wants from it. */
#define BOOT_ONCE __attribute__((cold))

BOOT_ONCE int nl_env_from_cmdline(const char *cl, char *buf, unsigned long bufsz,
                                  char **envv, int envmax);
BOOT_ONCE int nl_argv_from_cmdline(const char *cl, char *buf, unsigned long bufsz,
                                   char **argv, int argmax);

static int has_prefix(const char *s, const char *pre)
{
    while (*pre)
        if (*s++ != *pre++) return 0;
    return 1;
}

/* Copy one space-delimited token starting at *pp into buf at *w,
 * dropping quotes (a quoted run keeps its spaces). Returns the token's
 * start in buf, or -1 when it does not fit (nothing is kept then).
 * *has_eq reports whether the token held an '='. */
BOOT_ONCE static long take_token(const char **pp, char *buf, unsigned long bufsz,
                       unsigned long *w, int *has_eq)
{
    const char *p = *pp;
    unsigned long tok = *w, at = *w;
    int in_quote = 0;
    *has_eq = 0;
    while (*p) {
        char c = *p;
        if (c == ' ' && !in_quote) break;
        if (c == '"') { in_quote = !in_quote; p++; continue; }
        if (c == '=') *has_eq = 1;
        if (at + 2 >= bufsz) return -1;
        buf[at++] = c;
        p++;
    }
    buf[at] = 0;
    *w = at + 1;
    *pp = p;
    return (long)tok;
}

static int is_separator(const char *p)
{
    return p[0] == '-' && p[1] == '-' && (p[2] == ' ' || p[2] == 0);
}

/* Is `key` already set in the list? */
static int env_has_key(char **envv, int n, const char *key)
{
    for (int i = 0; i < n; i++) {
        const char *e = envv[i];
        const char *k = key;
        while (*k && *e == *k) { e++; k++; }
        if (!*k && *e == '=') return 1;
    }
    return 0;
}

/* Append "key=value" built from val[0..len) unless the value is empty or
 * the key is already set (an explicit key wins): 1 appended, 0 not
 * needed, -1 no room. */
BOOT_ONCE static int env_derive(char *buf, unsigned long bufsz, unsigned long *w,
                      char **envv, int *n, int envmax,
                      const char *key, const char *val, unsigned long len)
{
    if (len == 0 || env_has_key(envv, *n, key)) return 0;
    unsigned long kl = 0;
    while (key[kl]) kl++;
    if (*n >= envmax || *w + kl + 1 + len + 1 > bufsz) return -1;   /* full */
    char *d = &buf[*w];
    for (unsigned long i = 0; i < kl; i++) d[i] = key[i];
    d[kl] = '=';
    for (unsigned long i = 0; i < len; i++) d[kl + 1 + i] = val[i];
    d[kl + 1 + len] = 0;
    envv[(*n)++] = d;
    *w += kl + 1 + len + 1;
    return 1;
}

int nl_env_from_cmdline(const char *cl, char *buf, unsigned long bufsz,
                        char **envv, int envmax)
{
    int n = 0;
    unsigned long w = 0;
    const char *p = cl;
    const char *netdev = 0;          /* the first netdev.ip= value, in buf */

    if (cl) {
        while (*p) {
            while (*p == ' ') p++;
            if (!*p || is_separator(p)) break;

            unsigned long before = w;
            int has_eq;
            long tok = take_token(&p, buf, bufsz, &w, &has_eq);
            if (tok < 0) { envv[0] = 0; return -1; }
            char *t = &buf[tok];

            /* A bare word, argv's token, or the hypervisor's device list —
             * none is configuration. The devices are read off the raw
             * line by hal/virtio.nu; as environment they were only a
             * crowd (QEMU's AArch64 `virt` board alone states 32 of
             * them, which used to push a program's own keys off the end
             * of the list). */
            if (!has_eq || has_prefix(t, "args=") || has_prefix(t, "virtio_mmio.device=")) {
                w = before;
                continue;
            }
            if (has_prefix(t, "env.vars=")) {
                char *v = t + 9;     /* the variable itself: K=V, K non-empty */
                const char *q = v;
                while (*q && *q != '=') q++;
                if (q == v || *q != '=') { w = before; continue; }
                if (n >= envmax) { envv[0] = 0; return -1; }
                envv[n++] = v;
                continue;
            }
            if (!netdev && has_prefix(t, "netdev.ip=")) netdev = t + 10;
            if (n >= envmax) { envv[0] = 0; return -1; }
            envv[n++] = t;
        }
    }

    if (netdev) {
        /* A/P:GW:DNS0:DNS1:HOST:DOMAIN — empty fields are absent. */
        const char *f[4] = {0, 0, 0, 0};
        unsigned long fl[4] = {0, 0, 0, 0};
        const char *q = netdev;
        for (int i = 0; i < 4; i++) {
            f[i] = q;
            while (*q && *q != ':') q++;
            fl[i] = (unsigned long)(q - f[i]);
            if (*q != ':') { for (int j = i + 1; j < 4; j++) { f[j] = q; fl[j] = 0; } break; }
            q++;
        }
        if (env_derive(buf, bufsz, &w, envv, &n, envmax, "ip", f[0], fl[0]) < 0 ||
            env_derive(buf, bufsz, &w, envv, &n, envmax, "gw", f[1], fl[1]) < 0 ||
            (fl[2] ? env_derive(buf, bufsz, &w, envv, &n, envmax, "dns", f[2], fl[2])
                   : env_derive(buf, bufsz, &w, envv, &n, envmax, "dns", f[3], fl[3])) < 0) {
            envv[0] = 0;
            return -1;
        }
    }
    envv[n] = 0;
    return n;
}

/* Where the value of `args=` starts and what ends it.
 *
 * Two loaders write this key and they do not agree on where the quotes
 * go. QEMU passes `-append` through untouched, so the guest sees
 * exactly what was typed: args="alpha beta". GRUB's script parser
 * consumes the quotes while tokenising and puts them back around the
 * WHOLE token when it builds the Multiboot2 command line, so the guest
 * sees "args=alpha beta" — the same information, a quote earlier.
 * So: find the key, then let the QUOTING decide the end. Opening quote
 * after the '=' or before the 'a', either way the value ends at the
 * next quote; unquoted, it ends at the next space, which also makes
 * `args=solo` mean what it looks like. */
static const char *args_value(const char *cl, const char *p, char *endc)
{
    const char *v = p + 5;                 /* past "args="            */
    if (*v == '"')      { *endc = '"'; return v + 1; }
    if (p > cl && p[-1] == '"') { *endc = '"'; return v; }
    *endc = ' ';
    return v;
}

int nl_argv_from_cmdline(const char *cl, char *buf, unsigned long bufsz,
                         char **argv, int argmax)
{
    int argc = 1;
    argv[0] = (char *)"nurl";
    if (!cl || bufsz == 0) { argv[argc] = 0; return argc; }

    /* args= first, at the START of a token only — `msg="args=x"` is
     * msg's value, not the key. A token begins after a space (or at the
     * line's start); GRUB re-quotes a whole token, so a token may also
     * begin with the quote that opens "args=alpha beta". Tokens are
     * walked with their quotes, so a space inside a quoted value does
     * not start one. Nothing after a bare `--` is a key. */
    for (const char *p = cl; *p;) {
        while (*p == ' ') p++;
        if (!*p || is_separator(p)) break;
        const char *k = (*p == '"') ? p + 1 : p;
        if (has_prefix(k, "args=")) {
            char end;
            const char *q = args_value(cl, k, &end);
            unsigned long n = 0;
            while (*q && *q != end && n < bufsz - 1) buf[n++] = *q++;
            buf[n] = 0;
            /* Split in place: every run of non-spaces is one argument,
             * and the terminator goes where the space was. */
            unsigned long i = 0;
            while (i < n && argc < argmax) {
                while (i < n && buf[i] == ' ') buf[i++] = 0;
                if (i >= n) break;
                argv[argc++] = &buf[i];
                while (i < n && buf[i] != ' ') i++;
            }
            argv[argc] = 0;
            return argc;
        }
        int in_quote = 0;
        while (*p && (in_quote || *p != ' ')) { if (*p == '"') in_quote = !in_quote; p++; }
    }

    /* Otherwise the tokens after a bare `--`. */
    const char *p = cl;
    for (;;) {
        while (*p == ' ') p++;
        if (!*p) { argv[argc] = 0; return argc; }
        if (is_separator(p)) { p += 2; break; }
        int in_quote = 0;
        while (*p && (in_quote || *p != ' ')) { if (*p == '"') in_quote = !in_quote; p++; }
    }
    unsigned long w = 0;
    while (argc < argmax) {
        while (*p == ' ') p++;
        if (!*p) break;
        int has_eq;
        long tok = take_token(&p, buf, bufsz, &w, &has_eq);
        if (tok < 0) break;
        argv[argc++] = &buf[tok];
    }
    argv[argc] = 0;
    return argc;
}

/* An address a command-line key states, e.g. `ukp.boottimer_addr=`:
 * `0x` and one to sixteen hex digits, nothing else. Anything malformed
 * — absent, empty, decimal, trailing junk, too long — is 0, which no
 * caller treats as an address. */
BOOT_ONCE unsigned long nl_parse_addr(const char *s);

unsigned long nl_parse_addr(const char *s)
{
    if (!s || s[0] != '0' || (s[1] != 'x' && s[1] != 'X')) return 0;
    unsigned long v = 0;
    int digits = 0;
    for (const char *p = s + 2; *p; p++) {
        char c = *p;
        unsigned d;
        if (c >= '0' && c <= '9')      d = (unsigned)(c - '0');
        else if (c >= 'a' && c <= 'f') d = (unsigned)(c - 'a' + 10);
        else if (c >= 'A' && c <= 'F') d = (unsigned)(c - 'A' + 10);
        else return 0;
        if (++digits > 16) return 0;
        v = (v << 4) | d;
    }
    return digits ? v : 0;
}
