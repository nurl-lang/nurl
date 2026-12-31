/*
 * NURL runtime — stdlib/runtime_ffi.c   (stdlib FFI shims)
 *
 * Copyright (c) 2026 The NURL Project Developers
 * SPDX-License-Identifier: MIT OR Apache-2.0
 *
 * The "stdlib FFI shim" half of the runtime (A9 split). Everything here
 * is an external-world bridge that a bootstrap/`no_std` target does NOT
 * need: HTTP response ABI, process exec/spawn, crypto entropy, TCP/TLS
 * + UDP sockets, DNS, thread trampolines, signal handling, and the
 * async fiber runtime + I/O reactor.
 *
 * NOT a standalone translation unit: it is #included by stdlib/runtime.c
 * AFTER stdlib/runtime_core.c, and relies on the core's system-header
 * includes, feature macros, and internal helpers (nurl__xmalloc,
 * nurl__jrnl_*, nurl_alloc/free, …) already being in scope. The core
 * half has zero references back into this file, so runtime_core.c alone
 * defines the symbol set a `no_std` target must provide (ROADMAP D2).
 */

#include <limits.h>

/* Where the program's own image is: its first address, and the one past the
 * last of what the file holds. A string literal lies in it for as long as the
 * process runs, and never changes. 0 for both where the linker has no name for
 * them. */
#if defined(__linux__) && defined(__ELF__)
extern const char __executable_start[] __attribute__((weak, visibility("hidden")));
extern const char edata[] __attribute__((weak, visibility("hidden")));
long long nurl_static_text(long long end) {
    if (!__executable_start || !edata) return 0;
    return (long long)(intptr_t)(end ? edata : __executable_start);
}
#else
long long nurl_static_text(long long end) { (void)end; return 0; }
#endif

/* ── §14  HTTP client response ABI ────────────────────────────── */
/*
 * The HTTP client itself is now pure NURL (stdlib/ext/http_pure.nu over
 * the libc TCP socket + the pure TLS stack in stdlib/std/tls.nu) — no
 * libcurl, no WinHTTP. What remains C-side is purely the response value
 * type and its destructor:
 *
 *   NurlHttpResponse  — the heap struct hp_perform fills and http.nu's
 *                       accessors nurl_peek as 6 i64 slots.
 *   nurl_http_response_free  — frees that struct (body + headers[] + each
 *                       name/value), called once per Ok result by
 *                       stdlib/ext/http.nu's response_free.
 *
 * The nurl_http_perform_full[_to] / nurl_http_stream_* symbols below are
 * inert stubs kept only so the compiler's historical `declare`s still
 * resolve; the pure NURL path never calls them.
 */

typedef struct NurlHttpHeader {
    char *name;
    char *value;
} NurlHttpHeader;

typedef struct NurlHttpResponse {
    long long          status;
    long long          err_kind;
    long long          header_count;
    NurlHttpHeader    *headers;
    char              *body;          /* NUL-terminated; "" when empty */
    long long          body_len;
} NurlHttpResponse;

/* Pure-NURL accessors in stdlib/ext/http.nu nurl_peek this struct as
 * 6 i64 slots; NurlHttpHeader as 2 i64 slots (16-byte stride). Static-
 * assert so a future field reorder breaks the build instead of silently
 * miscompiling NURL reads. wasm32 is exempt — its stub backend always
 * returns HttpOther and NURL dispatch short-circuits before any
 * pointer-bearing slot is read. */
#if !defined(__wasi__)
_Static_assert(sizeof(NurlHttpResponse) == 48, "NurlHttpResponse layout");
_Static_assert(sizeof(NurlHttpHeader)   == 16, "NurlHttpHeader layout");
#endif

/* Tags must match `HttpErr` in stdlib/ext/http.nu. */
#define NURL_HTTP_ERR_OK         0
#define NURL_HTTP_ERR_CONNECT    1
#define NURL_HTTP_ERR_TIMEOUT    2
#define NURL_HTTP_ERR_TLS        3
#define NURL_HTTP_ERR_DNS        4
#define NURL_HTTP_ERR_INVALID    5
#define NURL_HTTP_ERR_OTHER      6
#define NURL_HTTP_ERR_TOO_LARGE  7
#define NURL_HTTP_ERR_HEADER     8

/* Inert stub — the live path is hp_perform in stdlib/ext/http_pure.nu. */
long long nurl_http_perform_full_to(const char *url, const char *method,
                                    const char *body, const char *headers_blob,
                                    long long timeout_ms,
                                    long long connect_timeout_ms) {
    (void)method; (void)body; (void)headers_blob;
    (void)timeout_ms; (void)connect_timeout_ms;
    NurlHttpResponse *r = (NurlHttpResponse*)calloc(1, sizeof(NurlHttpResponse));
    if (!r) return 0;
    r->body = strdup("");
    r->err_kind = (!url || !*url) ? NURL_HTTP_ERR_INVALID
                                  : NURL_HTTP_ERR_OTHER;
    return (long long)(uintptr_t)r;
}


/* 4-arg alias using the historical 30 s / 10 s budget. */
long long nurl_http_perform_full(const char *url, const char *method,
                                 const char *body, const char *headers_blob) {
    return nurl_http_perform_full_to(url, method, body, headers_blob,
                                     30000, 10000);
}

/* ── §14a  The operating system's TLS chain verifier (Windows) ── */
/* Verified TLS (stdlib/std/tls_verify.nu) anchors a server's chain to a
 * trusted root. Unix systems list their roots in a PEM bundle, which the
 * NURL side reads itself. Windows has no such file, and its certificate
 * store is no list either: it holds the roots this machine has needed so
 * far, and the chain engine fetches any other root of the Microsoft
 * Trusted Root Program on demand. So on Windows the anchor question goes
 * to the chain engine, as every Windows TLS client's does.
 *
 * `chain` is the server's certificates as concatenated DER, leaf first.
 * Returns 1 when the engine builds a chain from the leaf (with the other
 * certificates as intermediates) to a root it trusts for TLS server
 * authentication, with no error — trust, validity, signatures, usage,
 * an explicitly distrusted certificate — anywhere on it, and the SSL
 * policy (server authentication) accepts it; 0 when it does not; -1
 * where the system has no such verifier (everywhere but Windows). The
 * host name is not handed over: tls_verify.nu has checked it already.
 *
 * crypt32 is loaded on first use, not linked, so no link line (nurl.bat,
 * nurl.sh's MinGW target, nurlapi, the cross scripts) has to name it. */
#ifdef _WIN32
#include <wincrypt.h>

typedef HCERTSTORE (WINAPI *nurl__cs_open_fn)(LPCSTR, DWORD, HCRYPTPROV_LEGACY, DWORD, const void *);
typedef BOOL (WINAPI *nurl__cs_close_fn)(HCERTSTORE, DWORD);
typedef PCCERT_CONTEXT (WINAPI *nurl__cc_create_fn)(DWORD, const BYTE *, DWORD);
typedef BOOL (WINAPI *nurl__cc_free_fn)(PCCERT_CONTEXT);
typedef BOOL (WINAPI *nurl__cs_add_fn)(HCERTSTORE, DWORD, const BYTE *, DWORD, DWORD, PCCERT_CONTEXT *);
typedef BOOL (WINAPI *nurl__chain_get_fn)(HCERTCHAINENGINE, PCCERT_CONTEXT, LPFILETIME, HCERTSTORE,
                                          PCERT_CHAIN_PARA, DWORD, LPVOID, PCCERT_CHAIN_CONTEXT *);
typedef BOOL (WINAPI *nurl__chain_policy_fn)(LPCSTR, PCCERT_CHAIN_CONTEXT, PCERT_CHAIN_POLICY_PARA,
                                             PCERT_CHAIN_POLICY_STATUS);
typedef void (WINAPI *nurl__chain_free_fn)(PCCERT_CHAIN_CONTEXT);

/* Length of the DER element at p[0..avail), header included, or 0 when
 * it is not one whole element. */
static long long nurl__der_elem_len(const unsigned char *p, long long avail) {
    if (avail < 2) return 0;
    long long hdr = 2, len = p[1];
    if (len & 0x80) {
        int nb = (int)(len & 0x7f);
        if (nb == 0 || nb > 4 || avail < 2 + nb) return 0;
        len = 0;
        for (int i = 0; i < nb; i++) len = (len << 8) | p[2 + i];
        hdr += nb;
    }
    return hdr + len <= avail ? hdr + len : 0;
}

long long nurl_sys_chain_trusted(const void *chain, long long len) {
    static HMODULE crypt32;
    if (!crypt32) crypt32 = LoadLibraryA("crypt32.dll");
    if (!crypt32) return 0;
#define NURL__CRYPT(t, v, n) t v = (t)(void (*)(void))GetProcAddress(crypt32, #n)
    NURL__CRYPT(nurl__cs_open_fn, open_store, CertOpenStore);
    NURL__CRYPT(nurl__cs_close_fn, close_store, CertCloseStore);
    NURL__CRYPT(nurl__cc_create_fn, cert_create, CertCreateCertificateContext);
    NURL__CRYPT(nurl__cc_free_fn, cert_free, CertFreeCertificateContext);
    NURL__CRYPT(nurl__cs_add_fn, store_add, CertAddEncodedCertificateToStore);
    NURL__CRYPT(nurl__chain_get_fn, chain_get, CertGetCertificateChain);
    NURL__CRYPT(nurl__chain_policy_fn, chain_policy, CertVerifyCertificateChainPolicy);
    NURL__CRYPT(nurl__chain_free_fn, chain_free, CertFreeCertificateChain);
#undef NURL__CRYPT
    if (!open_store || !close_store || !cert_create ||
        !cert_free || !store_add ||
        !chain_get || !chain_policy ||
        !chain_free || !chain || len <= 0 || len > 0x7fffffff)
        return 0;

    const unsigned char *p = (const unsigned char *)chain;
    long long n0 = nurl__der_elem_len(p, len);
    if (n0 == 0) return 0;
    PCCERT_CONTEXT leaf = cert_create(X509_ASN_ENCODING, p, (DWORD)n0);
    if (!leaf) return 0;
    /* The server's other certificates: what the engine may use as
     * intermediates. They grant no trust by being here. */
    HCERTSTORE extra = open_store(CERT_STORE_PROV_MEMORY, 0, 0, 0, NULL);
    if (!extra) { cert_free(leaf); return 0; }
    long long off = n0;
    int ok = 1;
    while (ok && off < len) {
        long long n = nurl__der_elem_len(p + off, len - off);
        if (n == 0 || !store_add(extra, X509_ASN_ENCODING, p + off, (DWORD)n,
                                                        CERT_STORE_ADD_ALWAYS, NULL))
            ok = 0;
        off += n;
    }

    long long trusted = 0;
    if (ok) {
        LPSTR server_auth[1] = { (LPSTR)szOID_PKIX_KP_SERVER_AUTH };
        CERT_CHAIN_PARA para;
        memset(&para, 0, sizeof para);
        para.cbSize = sizeof para;
        para.RequestedUsage.dwType = USAGE_MATCH_TYPE_AND;
        para.RequestedUsage.Usage.cUsageIdentifier = 1;
        para.RequestedUsage.Usage.rgpszUsageIdentifier = server_auth;
        PCCERT_CHAIN_CONTEXT ch = NULL;
        if (chain_get(NULL, leaf, NULL, extra, &para, 0, NULL, &ch) && ch) {
            if (ch->TrustStatus.dwErrorStatus == CERT_TRUST_NO_ERROR) {
                SSL_EXTRA_CERT_CHAIN_POLICY_PARA ssl;
                memset(&ssl, 0, sizeof ssl);
                ssl.cbSize = sizeof ssl;
                ssl.dwAuthType = AUTHTYPE_SERVER;
                CERT_CHAIN_POLICY_PARA pp;
                memset(&pp, 0, sizeof pp);
                pp.cbSize = sizeof pp;
                pp.pvExtraPolicyPara = &ssl;
                CERT_CHAIN_POLICY_STATUS ps;
                memset(&ps, 0, sizeof ps);
                ps.cbSize = sizeof ps;
                if (chain_policy(CERT_CHAIN_POLICY_SSL, ch, &pp, &ps) &&
                    ps.dwError == 0)
                    trusted = 1;
            }
            chain_free(ch);
        }
    }
    close_store(extra, 0);
    cert_free(leaf);
    return trusted;
}
#else
long long nurl_sys_chain_trusted(const void *chain, long long len) {
    (void)chain; (void)len;
    return -1;
}
#endif

/* ── §14b  HTTP streaming — inert stubs ───────────────────────── */
/* The live streaming path is hp_stream_* in stdlib/ext/http_pure.nu
 * (incremental chunked decoding over the pure transport). These stubs
 * remain only so the compiler's historical `declare`s resolve. */
long long nurl_http_stream_open_to(const char *method, const char *url,
                                   const char *body, const char *headers_blob,
                                   long long timeout_ms,
                                   long long connect_timeout_ms) {
    (void)method; (void)url; (void)body; (void)headers_blob;
    (void)timeout_ms; (void)connect_timeout_ms;
    return 0;  /* signals open failure; NURL maps to HttpOther */
}

char *nurl_http_stream_next(long long handle)     { (void)handle; return NULL; }
long long nurl_http_stream_pump_headers(long long h)  { (void)h; return 0; }
void      nurl_http_stream_close(long long h)     { (void)h; }



/* The response accessors (status / err_kind / body / body_len /
 * header_count / header_name / header_value) are pure-NURL @-fns in
 * `stdlib/ext/http.nu` that read NurlHttpResponse via `nurl_peek(p, slot)`
 * over the i64-slot layout. `_free` stays C because it walks the
 * headers[] array freeing every name/value pair plus the body — the
 * pure perform path (hp_perform) allocates the struct in this exact
 * shape so this destructor frees it correctly. */
void nurl_http_response_free(long long resp) {
    NurlHttpResponse *r = (NurlHttpResponse*)(uintptr_t)resp;
    if (!r) return;
    if (r->headers) {
        for (long long i = 0; i < r->header_count; i++) {
            free(r->headers[i].name);
            free(r->headers[i].value);
        }
        free(r->headers);
    }
    free(r->body);
    free(r);
}

/* ── §16  Process execution (synchronous, Win32 only) ─────────── */
/*
 * Win32-only synchronous subprocess runner. POSIX runs through pure
 * NURL (stdlib/std/process.nu over stdlib/core/posix.nu); the C symbol
 * here is a link-time stub on those targets. ABI:
 *   nurl_proc_run(cmd, argv_buf, argc, stdin_blob) → heap NurlProcResult*
 * argv_buf is a char *const argv[argc] view of NUL-terminated entries;
 * stdin_blob is fed verbatim to the child's stdin (NULL/"" → empty).
 * Blocks until child exits and stdout+stderr have drained. Accessors
 * (exit_code / err_kind / stdout / stderr / *_len) live below.
 *
 * ProcessErr tags (must match stdlib/std/process.nu):
 *   0 ok  1 NotFound  2 ExecFailed  3 Io  4 Other
 */

#define NURL_PROC_ERR_OK            0
#define NURL_PROC_ERR_NOTFOUND      1
#define NURL_PROC_ERR_EXEC_FAILED   2
#define NURL_PROC_ERR_IO            3
#define NURL_PROC_ERR_OTHER         4

typedef struct NurlProcResult {
    long long  exit_code;
    long long  err_kind;
    char      *stdout_buf;
    long long  stdout_len;
    char      *stderr_buf;
    long long  stderr_len;
    long long  timed_out;   /* 1: killed at nurl_proc_run_ex's timeout */
} NurlProcResult;

typedef struct NurlProcBuf { char *data; size_t len; size_t cap; } NurlProcBuf;
static int nurl__proc_buf_append(NurlProcBuf *b, const char *src, size_t n) {
    if (b->len + n + 1 > b->cap) {
        size_t newcap = b->cap ? b->cap : 256;
        while (newcap < b->len + n + 1) newcap *= 2;
        char *p = (char*)realloc(b->data, newcap);
        if (!p) return 0;
        b->data = p; b->cap = newcap;
    }
    memcpy(b->data + b->len, src, n);
    b->len += n;
    b->data[b->len] = 0;
    return 1;
}


#if (defined(_WIN32) && !defined(__wasi__)) || defined(NURL_PROCESS_COMMANDLINE_TEST)
/* Quote one argv entry per CommandLineToArgvW rules (Colascione 2011). */
static int nurl__proc_quote_arg(const char *arg, NurlProcBuf *out) {
    if (!arg) arg = "";
    int needs_quote = (*arg == 0);
    for (const char *p = arg; *p && !needs_quote; p++) {
        if (*p == ' ' || *p == '\t' || *p == '\n' || *p == '\v' || *p == '"') {
            needs_quote = 1;
        }
    }
    if (!needs_quote) {
        return nurl__proc_buf_append(out, arg, strlen(arg));
    }
    if (!nurl__proc_buf_append(out, "\"", 1)) return 0;
    const char *p = arg;
    while (*p) {
        size_t bs = 0;
        while (*p == '\\') { bs++; p++; }
        if (*p == 0) {
            for (size_t i = 0; i < 2 * bs; i++)
                if (!nurl__proc_buf_append(out, "\\", 1)) return 0;
            break;
        } else if (*p == '"') {
            for (size_t i = 0; i < 2 * bs + 1; i++)
                if (!nurl__proc_buf_append(out, "\\", 1)) return 0;
            if (!nurl__proc_buf_append(out, "\"", 1)) return 0;
            p++;
        } else {
            for (size_t i = 0; i < bs; i++)
                if (!nurl__proc_buf_append(out, "\\", 1)) return 0;
            if (!nurl__proc_buf_append(out, p, 1)) return 0;
            p++;
        }
    }
    return nurl__proc_buf_append(out, "\"", 1);
}


/* Native executables consume CRT quoting. Batch files are parsed by
 * cmd.exe first and need a different encoder, with delayed expansion off.
 * A literal '%' is followed by an empty substring of cmd's built-in CD
 * variable, preventing the remainder of the argument from becoming %VAR%.
 * This is the same documented cmd substring mechanism used by Rust std's
 * Windows batch-argument encoder. Batch quotes/newlines are rejected because
 * they cannot preserve the ordinary argv contract; native argv is unaffected.
 * https://github.com/rust-lang/rust/blob/master/library/std/src/sys/args/windows.rs */
typedef struct NurlProcLaunch {
    NurlProcBuf command;
    const char *application;  /* borrowed trusted system cmd.exe, or NULL */
} NurlProcLaunch;
static int nurl__proc_ascii_lower(int c) {
    return c >= 'A' && c <= 'Z' ? c + ('a' - 'A') : c;
}
static int nurl__proc_batch_file(const char *cmd) {
    size_t n = strlen(cmd);
    if (n < 4 || cmd[n - 4] != '.') return 0;
    const char *e = cmd + n - 3;
    return (nurl__proc_ascii_lower(e[0]) == 'b' &&
            nurl__proc_ascii_lower(e[1]) == 'a' && nurl__proc_ascii_lower(e[2]) == 't') ||
           (nurl__proc_ascii_lower(e[0]) == 'c' &&
            nurl__proc_ascii_lower(e[1]) == 'm' && nurl__proc_ascii_lower(e[2]) == 'd');
}
static void nurl__proc_launch_free(NurlProcLaunch *launch) {
    free(launch->command.data);
    memset(launch, 0, sizeof(*launch));
}
static int nurl__proc_batch_quote(const char *arg, NurlProcBuf *out) {
    if (!arg) arg = "";
    if (!nurl__proc_buf_append(out, "\"", 1)) return 0;
    size_t trailing = 0;
    for (const char *p = arg; *p; ++p) {
        if (*p == '"' || *p == '\r' || *p == '\n') return 0;
        trailing = *p == '\\' ? trailing + 1 : 0;
        if (*p == '%') {
            if (!nurl__proc_buf_append(out, "%%cd:~,%", 8)) return 0;
        } else if (!nurl__proc_buf_append(out, p, 1)) return 0;
    }
    for (size_t i = 0; i < trailing; ++i)
        if (!nurl__proc_buf_append(out, "\\", 1)) return 0;
    return nurl__proc_buf_append(out, "\"", 1);
}
static int nurl__proc_build_launch(const char *cmd, const char *const *args,
                                  long long argc, const char *command_prompt,
                                  NurlProcLaunch *out) {
    int batch = nurl__proc_batch_file(cmd);
    if (batch) {
        if (!command_prompt || !*command_prompt) return 0;
        out->application = command_prompt;
        if (!nurl__proc_quote_arg(command_prompt, &out->command) ||
            !nurl__proc_buf_append(&out->command, " /D /E:ON /V:OFF /S /C \"", 24) ||
            !nurl__proc_batch_quote(cmd, &out->command)) return 0;
    } else if (!nurl__proc_quote_arg(cmd, &out->command)) return 0;
    for (long long i = 0; i < argc; ++i) {
        const char *arg = args && args[i] ? args[i] : "";
        if (!nurl__proc_buf_append(&out->command, " ", 1)) return 0;
        if (batch ? !nurl__proc_batch_quote(arg, &out->command)
                  : !nurl__proc_quote_arg(arg, &out->command)) return 0;
    }
    return !batch || nurl__proc_buf_append(&out->command, "\"", 1);
}
#endif

#if !defined(_WIN32) && !defined(__wasi__)
/* POSIX path is in pure NURL; these stubs are link-time only. */
long long nurl_proc_run(const char *cmd, const char *argv_buf,
                        long long argc, const char *stdin_blob) {
    (void)cmd; (void)argv_buf; (void)argc; (void)stdin_blob;
    return 0;
}

long long nurl_proc_run_ex(const char *cmd, const char *argv_buf,
                           long long argc, const char *stdin_blob,
                           const char *cwd, long long timeout_ms,
                           long long shell) {
    (void)cmd; (void)argv_buf; (void)argc; (void)stdin_blob;
    (void)cwd; (void)timeout_ms; (void)shell;
    return 0;
}

/* POSIX headers shared with the §16b accessors below. */
#include <unistd.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>

static void nurl__proc_close_pair(int p[2]) {
    if (p[0] >= 0) close(p[0]);
    if (p[1] >= 0) close(p[1]);
    p[0] = p[1] = -1;
}

#elif defined(_WIN32) && !defined(__wasi__)
/* ── Win32 backend (CreateProcess + reader threads) ─────────── */

#include <process.h>

typedef struct NurlProcReadCtx {
    HANDLE       h;
    NurlProcBuf  buf;
    int          io_err;
} NurlProcReadCtx;

static unsigned __stdcall nurl__proc_reader_thread(void *p) {
    NurlProcReadCtx *ctx = (NurlProcReadCtx*)p;
    char tmp[4096];
    DWORD rd = 0;
    for (;;) {
        BOOL ok = ReadFile(ctx->h, tmp, sizeof(tmp), &rd, NULL);
        if (!ok) {
            DWORD le = GetLastError();
            if (le == ERROR_BROKEN_PIPE || le == ERROR_HANDLE_EOF) break;
            ctx->io_err = 1;
            break;
        }
        if (rd == 0) break;
        if (!nurl__proc_buf_append(&ctx->buf, tmp, (size_t)rd)) {
            ctx->io_err = 1;
            break;
        }
    }
    return 0;
}

/* The child's stdin, written on a thread of its own as the output is
 * read on two: a child that does not read its input, or fills its
 * output pipe before it does, cannot then hold the caller in a write —
 * past the run's deadline, or for ever. The handle is closed here, at the
 * end of the input or when the child stops taking it. */
typedef struct NurlProcWriteCtx {
    HANDLE       h;
    const char  *p;
    size_t       n;
} NurlProcWriteCtx;

static unsigned __stdcall nurl__proc_writer_thread(void *p) {
    NurlProcWriteCtx *ctx = (NurlProcWriteCtx*)p;
    size_t off = 0;
    while (off < ctx->n) {
        DWORD chunk = (ctx->n - off) > 65536 ? 65536 : (DWORD)(ctx->n - off);
        DWORD written = 0;
        if (!WriteFile(ctx->h, ctx->p + off, chunk, &written, NULL) || written == 0) break;
        off += written;
    }
    CloseHandle(ctx->h);
    return 0;
}

/* Milliseconds left until `deadline` (GetTickCount64 time), for a wait;
 * INFINITE when there is no deadline. */
static DWORD nurl__proc_left_ms(ULONGLONG deadline) {
    if (!deadline) return INFINITE;
    ULONGLONG now = GetTickCount64();
    if (now >= deadline) return 0;
    ULONGLONG left = deadline - now;
    return left >= (ULONGLONG)INFINITE ? INFINITE - 1 : (DWORD)left;
}


static int nurl__proc_prepare_launch(const char *cmd, const char *const *args,
                                    long long argc, NurlProcLaunch *out,
                                    char *command_prompt, size_t prompt_size) {
    char *resolved = NULL;
    if (!nurl__proc_batch_file(cmd)) {
        const char *base = cmd;
        for (const char *p = cmd; *p; ++p)
            if (*p == '/' || *p == '\\') base = p + 1;
        /* CreateProcess appends .exe, but does not search for PATH batch
         * shims. Preserve native precedence, then resolve extensionless
         * tools such as the installed `nurl` -> bin\nurl.bat. */
        if (strchr(base, '.') || SearchPathA(NULL, cmd, ".exe", 0, NULL, NULL))
            return nurl__proc_build_launch(cmd, args, argc, NULL, out);
        const char *extension = ".bat";
        DWORD needed = SearchPathA(NULL, cmd, extension, 0, NULL, NULL);
        if (!needed) {
            extension = ".cmd";
            needed = SearchPathA(NULL, cmd, extension, 0, NULL, NULL);
        }
        if (!needed) return nurl__proc_build_launch(cmd, args, argc, NULL, out);
        resolved = (char *)malloc((size_t)needed + 1);
        if (!resolved) return 0;
        DWORD length = SearchPathA(NULL, cmd, extension, needed + 1, resolved, NULL);
        if (!length || length > needed) { free(resolved); return 0; }
        cmd = resolved;
    }
    UINT length = GetSystemDirectoryA(command_prompt, (UINT)prompt_size);
    if (!length || length + sizeof("\\cmd.exe") > prompt_size) {
        free(resolved);
        return 0;
    }
    memcpy(command_prompt + length, "\\cmd.exe", sizeof("\\cmd.exe"));
    int result = nurl__proc_build_launch(cmd, args, argc, command_prompt, out);
    free(resolved);
    return result;
}

static int nurl__proc_prepare_shell(const char *command, NurlProcLaunch *out,
                                    char *command_prompt, size_t prompt_size) {
    UINT length = GetSystemDirectoryA(command_prompt, (UINT)prompt_size);
    if (!length || length + sizeof("\\cmd.exe") > prompt_size) return 0;
    memcpy(command_prompt + length, "\\cmd.exe", sizeof("\\cmd.exe"));
    out->application = command_prompt;
    /* This entry point deliberately accepts shell syntax. /S strips just
     * our outer quote pair, leaving the caller's quotes/operators intact. */
    return nurl__proc_quote_arg(command_prompt, &out->command) &&
           nurl__proc_buf_append(&out->command, " /D /E:ON /V:OFF /S /C \"", 24) &&
           nurl__proc_buf_append(&out->command, command, strlen(command)) &&
           nurl__proc_buf_append(&out->command, "\"", 1);
}

/* Run `cmd` (through cmd.exe when `shell`) in `cwd` (NULL/"" = ours).
 * With `timeout_ms` > 0 or `tied` the child runs in a job object — every
 * process it starts is in it too — that is killed when its last handle
 * closes; this process holds the only one, so the job ends with the run
 * or with this process, killed or not. Once the run outlives the timeout
 * (the child still running, or gone while something it started still
 * holds the output open) the job is terminated and the result is
 * timed_out. */
static long long nurl__proc_run_mode(const char *cmd, const char *argv_buf,
                                    long long argc, const char *stdin_blob,
                                    int shell, const char *cwd,
                                    long long timeout_ms, int tied) {
    NurlProcResult *r = (NurlProcResult*)calloc(1, sizeof(NurlProcResult));
    if (!r) return 0;
    if (!cmd || (!*cmd && !shell)) {
        r->err_kind   = NURL_PROC_ERR_NOTFOUND;
        r->stdout_buf = strdup("");
        r->stderr_buf = strdup("");
        return (long long)(uintptr_t)r;
    }
    if (argc < 0) argc = 0;
    const char *const *argv_user = (const char *const *)argv_buf;

    NurlProcLaunch launch = {0};
    char command_prompt[MAX_PATH + 16];
    int build_ok = shell
        ? nurl__proc_prepare_shell(cmd, &launch, command_prompt, sizeof(command_prompt))
        : nurl__proc_prepare_launch(cmd, argv_user, argc, &launch,
                                    command_prompt, sizeof(command_prompt));
    if (!build_ok || !launch.command.data) {
        nurl__proc_launch_free(&launch);
        r->err_kind   = NURL_PROC_ERR_OTHER;
        r->stdout_buf = strdup("");
        r->stderr_buf = strdup("");
        return (long long)(uintptr_t)r;
    }

    SECURITY_ATTRIBUTES sa = {0};
    sa.nLength              = sizeof(sa);
    sa.bInheritHandle       = TRUE;
    sa.lpSecurityDescriptor = NULL;

    HANDLE in_r = NULL, in_w = NULL;
    HANDLE out_r = NULL, out_w = NULL;
    HANDLE err_r = NULL, err_w = NULL;
    if (!CreatePipe(&in_r, &in_w, &sa, 0) ||
        !CreatePipe(&out_r, &out_w, &sa, 0) ||
        !CreatePipe(&err_r, &err_w, &sa, 0)) {
        if (in_r)  CloseHandle(in_r);
        if (in_w)  CloseHandle(in_w);
        if (out_r) CloseHandle(out_r);
        if (out_w) CloseHandle(out_w);
        if (err_r) CloseHandle(err_r);
        if (err_w) CloseHandle(err_w);
        nurl__proc_launch_free(&launch);
        r->err_kind   = NURL_PROC_ERR_IO;
        r->stdout_buf = strdup("");
        r->stderr_buf = strdup("");
        return (long long)(uintptr_t)r;
    }
    /* Parent-side ends must not be inherited. */
    SetHandleInformation(in_w,  HANDLE_FLAG_INHERIT, 0);
    SetHandleInformation(out_r, HANDLE_FLAG_INHERIT, 0);
    SetHandleInformation(err_r, HANDLE_FLAG_INHERIT, 0);

    STARTUPINFOA si = {0};
    si.cb         = sizeof(si);
    si.dwFlags    = STARTF_USESTDHANDLES;
    si.hStdInput  = in_r;
    si.hStdOutput = out_w;
    si.hStdError  = err_w;
    PROCESS_INFORMATION pi = {0};
    /* Under a timeout (or tied) the child runs in a job, made before it
     * starts (it starts suspended until it is in the job), so nothing it
     * starts can escape the kill. The job's handle is not inherited: the
     * child holding one would keep the job alive past this process. */
    /* A run that cannot have its job does not run: without it the timeout
     * could kill the child alone and leave what it started, and a tied
     * child would outlive this process. */
    HANDLE job = NULL;
    int contain_failed = 0;
    if (timeout_ms > 0 || tied) {
        job = CreateJobObjectA(NULL, NULL);
        JOBOBJECT_EXTENDED_LIMIT_INFORMATION li;
        memset(&li, 0, sizeof(li));
        li.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
        if (!job || !SetInformationJobObject(job, JobObjectExtendedLimitInformation, &li, sizeof(li)))
            contain_failed = 1;
    }
    BOOL ok = !contain_failed &&
              CreateProcessA(launch.application, launch.command.data,
                             NULL, NULL, TRUE, job ? CREATE_SUSPENDED : 0,
                             NULL, (cwd && *cwd) ? cwd : NULL, &si, &pi);
    DWORD spawn_err = ok ? 0 : GetLastError();
    if (ok && job) {
        if (!AssignProcessToJobObject(job, pi.hProcess)) {
            /* never resumed: it has run no instruction of its own */
            TerminateProcess(pi.hProcess, 1);
            WaitForSingleObject(pi.hProcess, INFINITE);
            CloseHandle(pi.hProcess);
            CloseHandle(pi.hThread);
            ok = FALSE;
            contain_failed = 1;
        } else {
            ResumeThread(pi.hThread);
        }
    }
    nurl__proc_launch_free(&launch);
    /* Close inherited ends on the parent side once the child owns them. */
    CloseHandle(in_r);
    CloseHandle(out_w);
    CloseHandle(err_w);

    if (!ok) {
        DWORD le = spawn_err;
        if (job) CloseHandle(job);
        CloseHandle(in_w);
        CloseHandle(out_r);
        CloseHandle(err_r);
        /* A missing working directory is not a missing program. */
        if (contain_failed)
            r->err_kind = NURL_PROC_ERR_EXEC_FAILED;
        else if (cwd && *cwd && GetFileAttributesA(cwd) == INVALID_FILE_ATTRIBUTES)
            r->err_kind = NURL_PROC_ERR_EXEC_FAILED;
        else if (le == ERROR_FILE_NOT_FOUND || le == ERROR_PATH_NOT_FOUND)
            r->err_kind = NURL_PROC_ERR_NOTFOUND;
        else
            r->err_kind = NURL_PROC_ERR_EXEC_FAILED;
        r->stdout_buf = strdup("");
        r->stderr_buf = strdup("");
        return (long long)(uintptr_t)r;
    }

    NurlProcReadCtx out_ctx = {0}, err_ctx = {0};
    out_ctx.h = out_r;
    err_ctx.h = err_r;
    HANDLE out_th = (HANDLE)_beginthreadex(NULL, 0, nurl__proc_reader_thread, &out_ctx, 0, NULL);
    HANDLE err_th = (HANDLE)_beginthreadex(NULL, 0, nurl__proc_reader_thread, &err_ctx, 0, NULL);

    HANDLE in_th = NULL;
    NurlProcWriteCtx in_ctx = { in_w, stdin_blob, stdin_blob ? strlen(stdin_blob) : 0 };
    if (in_ctx.n > 0)
        in_th = (HANDLE)_beginthreadex(NULL, 0, nurl__proc_writer_thread, &in_ctx, 0, NULL);
    /* A thread that could not start (no resources) leaves the input
     * unsent or an output unread: the run would answer for a child that
     * did not get what it was given. It is stopped and the run fails. */
    int start_failed = !out_th || !err_th || (in_ctx.n > 0 && !in_th);
    if (!in_th) CloseHandle(in_w);  /* no input (or no thread): EOF now */

    /* One deadline for the whole run: the child, then the threads that
     * feed and drain it — a process the child started can hold a pipe
     * after the child is gone. Past it the job (all of them) is killed,
     * which breaks every pipe and so ends the threads too. */
    ULONGLONG deadline = timeout_ms > 0 ? GetTickCount64() + (ULONGLONG)timeout_ms : 0;
    HANDLE waits[4];
    DWORD nwaits = 0;
    waits[nwaits++] = pi.hProcess;
    if (in_th)  waits[nwaits++] = in_th;
    if (out_th) waits[nwaits++] = out_th;
    if (err_th) waits[nwaits++] = err_th;
    if (start_failed) {
        if (job) TerminateJobObject(job, 137);
        else TerminateProcess(pi.hProcess, 137);
        WaitForMultipleObjects(nwaits, waits, TRUE, INFINITE);
    } else if (WaitForMultipleObjects(nwaits, waits, TRUE, nurl__proc_left_ms(deadline)) == WAIT_TIMEOUT) {
        r->timed_out = 1;
        TerminateJobObject(job, 137);
        WaitForMultipleObjects(nwaits, waits, TRUE, INFINITE);
    }
    DWORD exit_code = 0;
    GetExitCodeProcess(pi.hProcess, &exit_code);

    if (in_th)  CloseHandle(in_th);
    if (out_th) CloseHandle(out_th);
    if (err_th) CloseHandle(err_th);
    if (job) CloseHandle(job);
    CloseHandle(out_r);
    CloseHandle(err_r);
    CloseHandle(pi.hProcess);
    CloseHandle(pi.hThread);

    int io_err = start_failed || out_ctx.io_err || err_ctx.io_err;
    /* A run cut off at its deadline ends as a killed one, whatever the
     * root's own status: it may have exited 0 while what it started held
     * the captures open. */
    r->exit_code  = io_err ? -1 : r->timed_out ? 137 : (long long)exit_code;
    r->err_kind   = io_err ? NURL_PROC_ERR_IO : NURL_PROC_ERR_OK;
    r->stdout_buf = out_ctx.buf.data ? out_ctx.buf.data : strdup("");
    r->stdout_len = (long long)out_ctx.buf.len;
    r->stderr_buf = err_ctx.buf.data ? err_ctx.buf.data : strdup("");
    r->stderr_len = (long long)err_ctx.buf.len;
    return (long long)(uintptr_t)r;
}

long long nurl_proc_run(const char *cmd, const char *argv_buf,
                        long long argc, const char *stdin_blob) {
    return nurl__proc_run_mode(cmd, argv_buf, argc, stdin_blob, 0, NULL, 0, 0);
}

long long nurl_proc_run_shell(const char *command) {
    return nurl__proc_run_mode(command, NULL, 0, "", 1, NULL, 0, 0);
}

/* `flags`: 1 runs `cmd` through cmd.exe; 2 ties the child to this
 * process (a kill-on-close job, with no timeout as well). */
long long nurl_proc_run_ex(const char *cmd, const char *argv_buf,
                           long long argc, const char *stdin_blob,
                           const char *cwd, long long timeout_ms,
                           long long flags) {
    return nurl__proc_run_mode(cmd, argv_buf, argc, stdin_blob,
                               (flags & 1) ? 1 : 0, cwd, timeout_ms,
                               (flags & 2) ? 1 : 0);
}

#else  /* WASI — stub */

long long nurl_proc_run(const char *cmd, const char *argv_buf,
                        long long argc, const char *stdin_blob) {
    (void)cmd; (void)argv_buf; (void)argc; (void)stdin_blob;
    NurlProcResult *r = (NurlProcResult*)calloc(1, sizeof(NurlProcResult));
    if (!r) return 0;
    r->err_kind   = NURL_PROC_ERR_OTHER;
    r->stdout_buf = strdup("");
    r->stderr_buf = strdup("");
    return (long long)(uintptr_t)r;
}

long long nurl_proc_run_ex(const char *cmd, const char *argv_buf,
                           long long argc, const char *stdin_blob,
                           const char *cwd, long long timeout_ms,
                           long long shell) {
    (void)cwd; (void)timeout_ms; (void)shell;
    return nurl_proc_run(cmd, argv_buf, argc, stdin_blob);
}

#endif

#if !defined(_WIN32) || defined(__wasi__)
/* POSIX shells use std/process.nu; unsupported runtimes retain ProcessOther. */
long long nurl_proc_run_shell(const char *command) {
    return nurl_proc_run(command, NULL, 0, "");
}
#endif

long long nurl_proc_exit_code(long long h) {
    NurlProcResult *r = (NurlProcResult*)(uintptr_t)h;
    return r ? r->exit_code : -1;
}

long long nurl_proc_timed_out(long long h) {
    NurlProcResult *r = (NurlProcResult*)(uintptr_t)h;
    return r ? r->timed_out : 0;
}

long long nurl_proc_err_kind(long long h) {
    NurlProcResult *r = (NurlProcResult*)(uintptr_t)h;
    return r ? r->err_kind : NURL_PROC_ERR_OTHER;
}

const char* nurl_proc_stdout(long long h) {
    NurlProcResult *r = (NurlProcResult*)(uintptr_t)h;
    return (r && r->stdout_buf) ? r->stdout_buf : "";
}

const char* nurl_proc_stderr(long long h) {
    NurlProcResult *r = (NurlProcResult*)(uintptr_t)h;
    return (r && r->stderr_buf) ? r->stderr_buf : "";
}

long long nurl_proc_stdout_len(long long h) {
    NurlProcResult *r = (NurlProcResult*)(uintptr_t)h;
    return r ? r->stdout_len : 0;
}

long long nurl_proc_stderr_len(long long h) {
    NurlProcResult *r = (NurlProcResult*)(uintptr_t)h;
    return r ? r->stderr_len : 0;
}

void nurl_proc_free(long long h) {
    NurlProcResult *r = (NurlProcResult*)(uintptr_t)h;
    if (!r) return;
    free(r->stdout_buf);
    free(r->stderr_buf);
    free(r);
}

/* ── §16b  Process spawn (duplex stdio, line-buffered) ───────── */
/*
 * Persistent child with live stdin/stdout pipes — backs the MCP stdio
 * client (one write-line, one read-line per JSON-RPC round-trip, many
 * round-trips per child). Stderr is INHERITED so the parent sees diags.
 *
 * Read-line returns a BORROWED pointer into the handle's reused
 * line_buf (NUL-terminated, no trailing '\n'); copy via string_from
 * before the next read. timeout_ms<=0 blocks; on timeout returns ""
 * with err_kind unchanged (caller probes _eof to distinguish from EOF);
 * on error returns "", err_kind=Io, last_io_err=errno.
 *
 * Write blocks until n bytes flushed; returns bytes written or -1.
 * SIGPIPE is locally ignored so a dead child doesn't kill the parent.
 *
 * NurlProcChild is laid out as 16 × i64 slots so the pure-NURL POSIX
 * backend (stdlib/std/process.nu) can index fields via nurl_peek/poke.
 * Win32 keeps HANDLE-typed fields at slot 6+, and its own state past
 * slot 15, because NURL never reads those slots directly: on Windows
 * every proc_* call dispatches into the C entry points below. */
typedef struct NurlProcChild {
    long long  err_kind;       /* slot 0  */
    long long  last_io_err;    /* slot 1  — errno snapshot */
    long long  exit_code;      /* slot 2  — -1 until wait() */
    long long  eof;            /* slot 3  — stdout drained 0/1 */
    long long  waited;         /* slot 4  — exit_code valid */
    long long  pid_or_0;       /* slot 5  */
#if !defined(_WIN32) && !defined(__wasi__)
    long long  pid;            /* slot 6  — pid_t widened */
    long long  fd_in;          /* slot 7  — parent→child stdin */
    long long  fd_out;         /* slot 8  — child→parent stdout */
#elif defined(_WIN32) && !defined(__wasi__)
    HANDLE     h_proc;         /* slot 6+ (Win32 layout — NURL never reads) */
    HANDLE     h_in;           /* parent→child stdin (anonymous pipe) */
    HANDLE     h_out;          /* child→parent stdout (overlapped pipe) */
#endif
    /* Read-overflow: bytes past the first '\n' become the next line's head. */
    long long  scratch;        /* slot 9  — char* widened */
    long long  scratch_len;    /* slot 10 */
    long long  scratch_cap;    /* slot 11 */
    /* Resolved line — reused across calls. */
    long long  line_buf;       /* slot 12 — char* widened */
    long long  line_len;       /* slot 13 */
    long long  line_cap;       /* slot 14 */
    long long  scanned;        /* slot 15 — bytes of scratch known to hold no '\n' */
#if defined(_WIN32) && !defined(__wasi__)
    /* Win32-only tail. It sits PAST slot 15 on purpose: the 16-slot
     * prefix above is the contract with the pure-NURL POSIX backend,
     * and nothing here is ever read from NURL. */
    HANDLE     h_ev;           /* manual-reset event for `ov` */
    OVERLAPPED ov;             /* the stdout read in flight, if any */
    long long  read_pending;   /* 1 while `ov` owns `rdbuf` */
    char       rdbuf[4096];    /* target of that read */
#endif
} NurlProcChild;

#if !defined(_WIN32) && !defined(__wasi__)
/* POSIX spawn surface lives in pure NURL; these stubs satisfy the linker. */
long long nurl_proc_spawn(const char *cmd, const char *argv_buf, long long argc) {
    (void)cmd; (void)argv_buf; (void)argc;
    return 0;
}
long long nurl_proc_spawn_write(long long h, const char *buf, long long n) {
    (void)h; (void)buf; (void)n; return -1;
}
void nurl_proc_spawn_close_stdin(long long h) { (void)h; }
const char* nurl_proc_spawn_read_line(long long h, long long t) { (void)h; (void)t; return ""; }
long long nurl_proc_spawn_wait(long long h) { (void)h; return -1; }
long long nurl_proc_spawn_try_wait(long long h) { (void)h; return -1; }
long long nurl_proc_spawn_kill(long long h, long long sig) { (void)h; (void)sig; return -1; }

#elif defined(_WIN32) && !defined(__wasi__)
/* ── Win32 duplex spawn backend ──────────────────────────────────
 *
 * The POSIX half of this API lives in pure NURL (fork + execvp +
 * poll(2) on a non-blocking stdout fd). Windows has neither fork nor
 * poll, and — the part that decides the design — an ANONYMOUS pipe
 * cannot be read with a timeout at all: ReadFile on one blocks until
 * bytes arrive, and anonymous pipes reject FILE_FLAG_OVERLAPPED. That
 * is why `proc_read_line`'s timeout contract cannot be met by the
 * reader-thread shape §16's `nurl_proc_run` uses: a thread that is
 * parked in ReadFile still has to be joined before its buffer can die.
 *
 * So the child's stdout is a NAMED pipe with a unique name, opened
 * overlapped on the parent side and inherited synchronously on the
 * child side — the standard "async anonymous pipe" construction. One
 * read is kept IN FLIGHT across calls: `read_line` issues it, waits on
 * the OVERLAPPED event for `timeout_ms`, and on WAIT_TIMEOUT returns
 * empty-handed while LEAVING the read pending. The next call waits on
 * the same read, so a timeout can never lose bytes and nothing is ever
 * cancelled on the hot path.
 *
 * stdin is a plain anonymous pipe (writes are always blocking), and
 * stderr is inherited from the parent, exactly like the POSIX backend
 * which leaves fd 2 alone.
 *
 * `proc_read_chunk` stays POSIX-only (it returns ProcessOther here, as
 * documented in stdlib/std/process.nu): it would need a new FFI entry
 * point, and every Windows caller — `nurl upgrade`, the MCP stdio
 * client — is line-oriented.
 */

/* Unique-per-call pipe name. The counter is only a tiebreaker within
 * one process; FILE_FLAG_FIRST_PIPE_INSTANCE is what actually makes a
 * collision impossible (a second creator of the same name fails with
 * ERROR_ACCESS_DENIED instead of silently joining the pipe). */
static volatile LONG nurl__proc_pipe_seq = 0;

static int nurl__proc_overlapped_pipe(HANDLE *rd_out, HANDLE *wr_out) {
    for (int attempt = 0; attempt < 64; attempt++) {
        char name[96];
        LONG seq = InterlockedIncrement(&nurl__proc_pipe_seq);
        snprintf(name, sizeof(name), "\\\\.\\pipe\\nurl-proc-%lu-%lu-%lu",
                (unsigned long)GetCurrentProcessId(),
                (unsigned long)seq,
                (unsigned long)GetTickCount());
        /* Server (parent) end: read-only, overlapped, NOT inheritable. */
        HANDLE rd = CreateNamedPipeA(
            name,
            PIPE_ACCESS_INBOUND | FILE_FLAG_OVERLAPPED |
                FILE_FLAG_FIRST_PIPE_INSTANCE,
            PIPE_TYPE_BYTE | PIPE_READMODE_BYTE | PIPE_WAIT,
            1, 4096, 4096, 0, NULL);
        if (rd == INVALID_HANDLE_VALUE) {
            if (GetLastError() == ERROR_ACCESS_DENIED) continue;  /* name taken */
            return 0;
        }
        /* Client (child) end: write-only, synchronous, inheritable.
         * Opening it is what connects the pipe — with the client
         * already waiting there is nothing for ConnectNamedPipe to do. */
        SECURITY_ATTRIBUTES sa;
        sa.nLength              = sizeof(sa);
        sa.lpSecurityDescriptor = NULL;
        sa.bInheritHandle       = TRUE;
        HANDLE wr = CreateFileA(name, GENERIC_WRITE, 0, &sa,
                                OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
        if (wr == INVALID_HANDLE_VALUE) { CloseHandle(rd); return 0; }
        *rd_out = rd;
        *wr_out = wr;
        return 1;
    }
    return 0;
}

/* scratch / line buffers — the C twins of __pc_scratch_reserve,
 * __pc_line_reserve and __pc_drain_line in stdlib/std/process.nu. The
 * slots are typed `long long` so the POSIX side can nurl_poke them;
 * here they are just widened `char *`. */
static int nurl__pc_scratch_reserve(NurlProcChild *c, long long want) {
    if (c->scratch_cap >= want) return 1;
    long long newcap = c->scratch_cap > 0 ? c->scratch_cap : 1024;
    while (newcap < want) newcap *= 2;
    char *p = (char*)realloc((void*)(uintptr_t)c->scratch, (size_t)newcap);
    if (!p) return 0;
    c->scratch     = (long long)(uintptr_t)p;
    c->scratch_cap = newcap;
    return 1;
}

static int nurl__pc_line_reserve(NurlProcChild *c, long long want) {
    if (c->line_cap >= want + 1) return 1;
    long long newcap = c->line_cap > 0 ? c->line_cap : 256;
    while (newcap < want + 1) newcap *= 2;
    char *p = (char*)realloc((void*)(uintptr_t)c->line_buf, (size_t)newcap);
    if (!p) return 0;
    c->line_buf = (long long)(uintptr_t)p;
    c->line_cap = newcap;
    return 1;
}

/* Move the first '\n'-terminated line out of scratch and into line_buf.
 * The '\n' is consumed but not copied; a '\r' before it is stripped too,
 * so a child that writes CRLF (every Windows console program does) does
 * not hand the caller a stray carriage return. */
static int nurl__pc_drain_line(NurlProcChild *c) {
    char *sp = (char*)(uintptr_t)c->scratch;
    if (!sp) return 0;
    for (long long i = c->scanned; i < c->scratch_len; i++) {
        if (sp[i] != '\n') continue;
        long long take = i;
        if (take > 0 && sp[take - 1] == '\r') take--;
        if (!nurl__pc_line_reserve(c, take)) return 0;
        char *lp = (char*)(uintptr_t)c->line_buf;
        if (take > 0) memcpy(lp, sp, (size_t)take);
        lp[take] = 0;
        c->line_len = take;
        long long rem = c->scratch_len - (i + 1);
        if (rem > 0) memmove(sp, sp + i + 1, (size_t)rem);  /* overlaps */
        c->scratch_len = rem;
        c->scanned = 0;
        return 1;
    }
    c->scanned = c->scratch_len;
    return 0;
}

/* EOF with no trailing '\n': the tail still counts as a line. */
static int nurl__pc_flush_tail(NurlProcChild *c) {
    if (c->scratch_len <= 0) return 0;
    if (!nurl__pc_line_reserve(c, c->scratch_len)) return 0;
    char *lp = (char*)(uintptr_t)c->line_buf;
    char *sp = (char*)(uintptr_t)c->scratch;
    long long take = c->scratch_len;
    if (take > 0 && sp[take - 1] == '\r') take--;
    memcpy(lp, sp, (size_t)take);
    lp[take] = 0;
    c->line_len    = take;
    c->scratch_len = 0;
    c->scanned = 0;
    return 1;
}

static void nurl__pc_out_eof(NurlProcChild *c) {
    if (c->h_out) { CloseHandle(c->h_out); c->h_out = NULL; }
    c->eof = 1;
}

long long nurl_proc_spawn(const char *cmd, const char *argv_buf, long long argc) {
    NurlProcChild *c = (NurlProcChild*)calloc(1, sizeof(NurlProcChild));
    if (!c) return 0;
    c->exit_code = -1;
    if (!cmd || !*cmd) {
        c->err_kind = NURL_PROC_ERR_NOTFOUND;
        return (long long)(uintptr_t)c;
    }
    if (argc < 0) argc = 0;
    const char *const *argv_user = (const char *const *)argv_buf;

    NurlProcLaunch launch = {0};
    char command_prompt[MAX_PATH + 16];
    int build_ok = nurl__proc_prepare_launch(cmd, argv_user, argc, &launch,
                                             command_prompt, sizeof(command_prompt));
    if (!build_ok || !launch.command.data) {
        nurl__proc_launch_free(&launch);
        c->err_kind = NURL_PROC_ERR_OTHER;
        return (long long)(uintptr_t)c;
    }

    SECURITY_ATTRIBUTES sa = {0};
    sa.nLength        = sizeof(sa);
    sa.bInheritHandle = TRUE;

    HANDLE in_r = NULL, in_w = NULL, out_r = NULL, out_w = NULL;
    if (!CreatePipe(&in_r, &in_w, &sa, 0)) {
        nurl__proc_launch_free(&launch);
        c->err_kind    = NURL_PROC_ERR_IO;
        c->last_io_err = (long long)GetLastError();
        return (long long)(uintptr_t)c;
    }
    SetHandleInformation(in_w, HANDLE_FLAG_INHERIT, 0);
    if (!nurl__proc_overlapped_pipe(&out_r, &out_w)) {
        DWORD le = GetLastError();
        CloseHandle(in_r); CloseHandle(in_w);
        nurl__proc_launch_free(&launch);
        c->err_kind    = NURL_PROC_ERR_IO;
        c->last_io_err = (long long)le;
        return (long long)(uintptr_t)c;
    }

    /* The timeout machinery: one manual-reset event, reused by every
     * read on this child. Allocated BEFORE CreateProcess so a failure
     * here does not leave an orphan running. */
    HANDLE ev = CreateEventA(NULL, TRUE, FALSE, NULL);
    if (!ev) {
        DWORD le = GetLastError();
        CloseHandle(in_r); CloseHandle(in_w);
        CloseHandle(out_r); CloseHandle(out_w);
        nurl__proc_launch_free(&launch);
        c->err_kind    = NURL_PROC_ERR_IO;
        c->last_io_err = (long long)le;
        return (long long)(uintptr_t)c;
    }

    /* stderr: hand the child an inheritable duplicate of ours, so its
     * diagnostics reach the terminal (the POSIX backend inherits fd 2
     * unchanged). A session with no stderr at all — a GUI subsystem
     * parent — falls back to NUL, because STARTF_USESTDHANDLES with a
     * NULL hStdError gives the child no stderr rather than the
     * parent's. */
    HANDLE err_dup = NULL;
    HANDLE err_own = GetStdHandle(STD_ERROR_HANDLE);
    if (err_own && err_own != INVALID_HANDLE_VALUE) {
        if (!DuplicateHandle(GetCurrentProcess(), err_own,
                             GetCurrentProcess(), &err_dup,
                             0, TRUE, DUPLICATE_SAME_ACCESS)) {
            err_dup = NULL;
        }
    }
    if (!err_dup) {
        err_dup = CreateFileA("NUL", GENERIC_WRITE,
                              FILE_SHARE_READ | FILE_SHARE_WRITE, &sa,
                              OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
        if (err_dup == INVALID_HANDLE_VALUE) err_dup = NULL;
    }

    STARTUPINFOA si = {0};
    si.cb         = sizeof(si);
    si.dwFlags    = STARTF_USESTDHANDLES;
    si.hStdInput  = in_r;
    si.hStdOutput = out_w;
    si.hStdError  = err_dup;
    PROCESS_INFORMATION pi = {0};
    BOOL ok = CreateProcessA(launch.application, launch.command.data,
                             NULL, NULL, TRUE, 0,
                             NULL, NULL, &si, &pi);
    DWORD spawn_err = ok ? 0 : GetLastError();
    nurl__proc_launch_free(&launch);
    /* The child owns its ends now; the parent must drop them or the
     * pipes never report EOF. */
    CloseHandle(in_r);
    CloseHandle(out_w);
    if (err_dup) CloseHandle(err_dup);

    if (!ok) {
        CloseHandle(in_w);
        CloseHandle(out_r);
        CloseHandle(ev);
        c->last_io_err = (long long)spawn_err;
        c->err_kind = (spawn_err == ERROR_FILE_NOT_FOUND ||
                       spawn_err == ERROR_PATH_NOT_FOUND)
                    ? NURL_PROC_ERR_NOTFOUND
                    : NURL_PROC_ERR_EXEC_FAILED;
        return (long long)(uintptr_t)c;
    }
    CloseHandle(pi.hThread);

    c->h_proc    = pi.hProcess;
    c->h_in      = in_w;
    c->h_out     = out_r;
    c->h_ev      = ev;
    c->pid_or_0  = (long long)pi.dwProcessId;
    return (long long)(uintptr_t)c;
}

long long nurl_proc_spawn_write(long long h, const char *buf, long long n) {
    NurlProcChild *c = (NurlProcChild*)(uintptr_t)h;
    if (!c) return -1;
    if (!c->h_in) return 0;          /* stdin already closed — as POSIX */
    if (n <= 0 || !buf) return 0;
    long long total = 0;
    while (total < n) {
        DWORD wrote = 0;
        if (!WriteFile(c->h_in, buf + total, (DWORD)(n - total), &wrote, NULL)) {
            c->last_io_err = (long long)GetLastError();
            return -1;
        }
        if (wrote == 0) break;
        total += (long long)wrote;
    }
    return total;
}

void nurl_proc_spawn_close_stdin(long long h) {
    NurlProcChild *c = (NurlProcChild*)(uintptr_t)h;
    if (!c || !c->h_in) return;
    CloseHandle(c->h_in);
    c->h_in = NULL;
}

const char* nurl_proc_spawn_read_line(long long h, long long timeout_ms) {
    NurlProcChild *c = (NurlProcChild*)(uintptr_t)h;
    if (!c) return "";

    /* Reset the previous line first: the caller distinguishes "no line"
     * from "a line" by read_line_len, not by the pointer. */
    c->line_len = 0;
    if (c->line_buf) ((char*)(uintptr_t)c->line_buf)[0] = 0;

    if (nurl__pc_drain_line(c)) return (const char*)(uintptr_t)c->line_buf;
    if (!c->h_out) { c->eof = 1; return ""; }

    /* One deadline for the line, however many parts it comes in, and
     * though the child writes without a pause. */
    ULONGLONG began = GetTickCount64();
    for (;;) {
        DWORD nread   = 0;
        int   hit_eof = 0;

        if (!c->read_pending) {
            memset(&c->ov, 0, sizeof(c->ov));
            c->ov.hEvent = c->h_ev;
            ResetEvent(c->h_ev);
            if (ReadFile(c->h_out, c->rdbuf, (DWORD)sizeof(c->rdbuf),
                         &nread, &c->ov)) {
                /* Completed inline — nread is already set. */
            } else {
                DWORD le = GetLastError();
                if (le == ERROR_IO_PENDING) {
                    c->read_pending = 1;
                } else if (le == ERROR_BROKEN_PIPE || le == ERROR_HANDLE_EOF) {
                    hit_eof = 1;
                } else {
                    c->err_kind    = NURL_PROC_ERR_IO;
                    c->last_io_err = (long long)le;
                    return "";
                }
            }
        }

        if (!hit_eof && c->read_pending) {
            DWORD left = INFINITE;
            if (timeout_ms > 0) {
                ULONGLONG gone = GetTickCount64() - began;
                left = gone >= (ULONGLONG)timeout_ms ? 0
                     : (ULONGLONG)timeout_ms - gone >= INFINITE ? INFINITE - 1
                     : (DWORD)((ULONGLONG)timeout_ms - gone);
            }
            DWORD w = WaitForSingleObject(c->h_ev, left);
            if (w == WAIT_TIMEOUT) return "";   /* read stays in flight */
            if (w != WAIT_OBJECT_0) {
                c->err_kind    = NURL_PROC_ERR_IO;
                c->last_io_err = (long long)GetLastError();
                return "";
            }
            if (GetOverlappedResult(c->h_out, &c->ov, &nread, FALSE)) {
                c->read_pending = 0;
            } else {
                DWORD le = GetLastError();
                c->read_pending = 0;
                if (le == ERROR_BROKEN_PIPE || le == ERROR_HANDLE_EOF ||
                    le == ERROR_OPERATION_ABORTED) {
                    hit_eof = 1;
                } else {
                    c->err_kind    = NURL_PROC_ERR_IO;
                    c->last_io_err = (long long)le;
                    return "";
                }
            }
        }

        if (!hit_eof) {
            if (nread == 0) {
                hit_eof = 1;               /* pipe closed, as read()==0 */
            } else {
                if (!nurl__pc_scratch_reserve(c, c->scratch_len + (long long)nread)) {
                    c->err_kind = NURL_PROC_ERR_OTHER;
                    return "";
                }
                memcpy((char*)(uintptr_t)c->scratch + c->scratch_len,
                       c->rdbuf, (size_t)nread);
                c->scratch_len += (long long)nread;
                if (nurl__pc_drain_line(c))
                    return (const char*)(uintptr_t)c->line_buf;
                if (timeout_ms > 0 && GetTickCount64() - began >= (ULONGLONG)timeout_ms)
                    return "";   /* what came is there for the next call */
            }
        }

        if (hit_eof) {
            nurl__pc_out_eof(c);
            if (nurl__pc_drain_line(c) || nurl__pc_flush_tail(c))
                return (const char*)(uintptr_t)c->line_buf;
            return "";
        }
        /* No '\n' yet — issue the next read. */
    }
}

long long nurl_proc_spawn_wait(long long h) {
    NurlProcChild *c = (NurlProcChild*)(uintptr_t)h;
    if (!c) return -1;
    if (c->waited) return c->exit_code;
    if (!c->h_proc) return -1;
    if (WaitForSingleObject(c->h_proc, INFINITE) != WAIT_OBJECT_0) {
        c->last_io_err = (long long)GetLastError();
        return -1;
    }
    DWORD ec = 0;
    if (!GetExitCodeProcess(c->h_proc, &ec)) {
        c->last_io_err = (long long)GetLastError();
        return -1;
    }
    c->exit_code = (long long)ec;
    c->waited    = 1;
    return c->exit_code;
}

/* proc_wait's question without the wait: the exit code once the child
 * has ended (reaped now, or by an earlier wait), -1 while it runs or when
 * it cannot be asked. -1 is no exit code: GetExitCodeProcess gives a
 * DWORD, which is never negative. */
long long nurl_proc_spawn_try_wait(long long h) {
    NurlProcChild *c = (NurlProcChild*)(uintptr_t)h;
    if (!c) return -1;
    if (c->waited) return c->exit_code;
    if (!c->h_proc) return -1;
    DWORD w = WaitForSingleObject(c->h_proc, 0);
    if (w == WAIT_TIMEOUT) return -1;
    if (w != WAIT_OBJECT_0) {
        c->last_io_err = (long long)GetLastError();
        return -1;
    }
    DWORD ec = 0;
    if (!GetExitCodeProcess(c->h_proc, &ec)) {
        c->last_io_err = (long long)GetLastError();
        return -1;
    }
    c->exit_code = (long long)ec;
    c->waited    = 1;
    return c->exit_code;
}

/* Windows has no signals. TerminateProcess is the only lever, and the
 * observable half of `kill` is the status a later `proc_wait` reports —
 * so the child is terminated with the code POSIX would report for that
 * signal (128 + sig), which keeps `proc_kill p 15` → `proc_wait` = 143
 * true on both platforms. */
long long nurl_proc_spawn_kill(long long h, long long sig) {
    NurlProcChild *c = (NurlProcChild*)(uintptr_t)h;
    if (!c || !c->h_proc) return -1;
    UINT code = (UINT)(128 + (sig > 0 ? sig : 15));
    if (TerminateProcess(c->h_proc, code)) return 0;
    DWORD le = GetLastError();
    /* Already gone: POSIX kill would say ESRCH, but the child having
     * exited on its own is not a failure of the call for any caller
     * that then waits. */
    if (WaitForSingleObject(c->h_proc, 0) == WAIT_OBJECT_0) return 0;
    c->last_io_err = (long long)le;
    return -1;
}

/* Close pipes, settle any in-flight read, and reap — the Win32 twin of
 * __proc_free_posix's close/SIGTERM/500ms/SIGKILL sequence. Order
 * matters: stdin first (that alone ends a well-behaved filter), then
 * the grace window, then the kill. Only once the child is dead is the
 * pending overlapped read guaranteed to complete, and it MUST complete
 * before `rdbuf` — which lives inside this struct — is freed. */
static void nurl__proc_child_shutdown(NurlProcChild *c) {
    if (c->h_in) { CloseHandle(c->h_in); c->h_in = NULL; }
    if (c->h_proc && !c->waited) {
        if (WaitForSingleObject(c->h_proc, 500) != WAIT_OBJECT_0) {
            TerminateProcess(c->h_proc, 1);
            WaitForSingleObject(c->h_proc, 2000);
        }
        c->waited = 1;
    }
    if (c->read_pending && c->h_out) {
        DWORD n = 0;
        CancelIo(c->h_out);
        GetOverlappedResult(c->h_out, &c->ov, &n, TRUE);
        c->read_pending = 0;
    }
    if (c->h_out)  { CloseHandle(c->h_out);  c->h_out  = NULL; }
    if (c->h_ev)   { CloseHandle(c->h_ev);   c->h_ev   = NULL; }
    if (c->h_proc) { CloseHandle(c->h_proc); c->h_proc = NULL; }
}

#else  /* WASI */
long long nurl_proc_spawn(const char *cmd, const char *argv_buf, long long argc) {
    (void)cmd; (void)argv_buf; (void)argc;
    NurlProcChild *c = (NurlProcChild*)calloc(1, sizeof(NurlProcChild));
    if (!c) return 0;
    c->err_kind = NURL_PROC_ERR_OTHER;
    c->exit_code = -1;
    return (long long)(uintptr_t)c;
}
long long nurl_proc_spawn_write(long long h, const char *buf, long long n) {
    (void)h; (void)buf; (void)n; return -1;
}
void nurl_proc_spawn_close_stdin(long long h) { (void)h; }
const char* nurl_proc_spawn_read_line(long long h, long long t) { (void)h; (void)t; return ""; }
long long nurl_proc_spawn_wait(long long h) { (void)h; return -1; }
long long nurl_proc_spawn_try_wait(long long h) { (void)h; return -1; }
long long nurl_proc_spawn_kill(long long h, long long sig) { (void)h; (void)sig; return -1; }
#endif

long long nurl_proc_spawn_err_kind(long long h) {
    NurlProcChild *c = (NurlProcChild*)(uintptr_t)h;
    return c ? c->err_kind : NURL_PROC_ERR_OTHER;
}

long long nurl_proc_spawn_pid(long long h) {
    NurlProcChild *c = (NurlProcChild*)(uintptr_t)h;
    return c ? c->pid_or_0 : 0;
}

long long nurl_proc_spawn_read_line_len(long long h) {
    NurlProcChild *c = (NurlProcChild*)(uintptr_t)h;
    return c ? (long long)c->line_len : 0;
}

long long nurl_proc_spawn_eof(long long h) {
    NurlProcChild *c = (NurlProcChild*)(uintptr_t)h;
    return c ? (long long)c->eof : 1;
}

long long nurl_proc_spawn_last_io_err(long long h) {
    NurlProcChild *c = (NurlProcChild*)(uintptr_t)h;
    return c ? c->last_io_err : 0;
}

void nurl_proc_spawn_free(long long h) {
    NurlProcChild *c = (NurlProcChild*)(uintptr_t)h;
    if (!c) return;
#if defined(_WIN32) && !defined(__wasi__)
    nurl__proc_child_shutdown(c);
    free((void*)(uintptr_t)c->scratch);
    free((void*)(uintptr_t)c->line_buf);
#endif
    /* POSIX `proc_free` does the close/reap/buffer-free in NURL. */
    free(c);
}

/* ── §17  Crypto entropy bridge ─────────────────────────────── */
/* Hash transforms (MD5/SHA-1/SHA-256/SHA-512/HMAC) live in pure NURL
 * (stdlib/std/hash_*.nu); rand_u64 / rand_hex_str in stdlib/std/random.nu.
 * What stays here is the OS-entropy bridge — three different syscall
 * APIs (getrandom / arc4random_buf / BCryptGenRandom) in three different
 * link-time libraries, with a /dev/urandom fallback. */

#ifdef _WIN32
#  include <bcrypt.h>
/* MSVC-only. The pragma emits a /DEFAULTLIB:bcrypt.lib directive into this
 * object's .drectve section, which is how the MSVC toolchain finds the
 * import lib without anyone naming it on the link line. Under MinGW
 * (`zig cc`, x86_64-w64-mingw32) that directive still reaches lld-link,
 * which mangles the name the MinGW way and tries to open libbcrypt.a — a
 * file no MinGW toolchain here produces (zig synthesises bcrypt.lib), so
 * the link dies on a file it can never find. MinGW builds name the import
 * libs on the link line instead: nurl.bat and nurlapi/main.nu both do.
 * runtime_core.c guards its copy of this pragma the same way. */
#  ifndef __MINGW32__
#    pragma comment(lib, "bcrypt.lib")
#  endif
#endif

#if defined(__linux__)
#  include <sys/random.h>
#endif
#if defined(__wasi__)
#  include <unistd.h>            /* getentropy — wasi-libc's random_get */
#endif

/* Fill buf with n cryptographically-strong bytes; return 1 on success.
 * 0 only on degraded fallback (LCG over time+clock) — shouldn't happen
 * on a modern host. */
long long nurl_rand_fill(unsigned char *buf, long long n) {
    if (!buf || n <= 0) return 0;
    size_t want = (size_t)n;
#if defined(_WIN32)
    if (BCryptGenRandom(NULL, buf, (ULONG)want, BCRYPT_USE_SYSTEM_PREFERRED_RNG) == 0)
        return 1;
#elif defined(__APPLE__)
    arc4random_buf(buf, want);
    return 1;
#elif defined(__linux__)
    size_t got = 0;
    while (got < want) {
        ssize_t r = getrandom(buf + got, want - got, 0);
        if (r < 0) {
            if (errno == EINTR) continue;
            break;
        }
        got += (size_t)r;
    }
    if (got == want) return 1;
    /* /dev/urandom for older kernels without getrandom. */
    FILE *f = fopen("/dev/urandom", "rb");
    if (f) {
        size_t r2 = fread(buf, 1, want, f);
        fclose(f);
        if (r2 == want) return 1;
    }
#elif defined(__wasi__)
    /* WASI's CSPRNG is a first-class import: wasi-libc's getentropy() is
     * wasi_snapshot_preview1's random_get, which every runtime backs with
     * the host CSPRNG. Without this the wasi build fell through to the
     * LCG below and returned 0 — and 0 means "degraded" to every caller,
     * so std/x509_gen and the pure TLS stack panicked on a wasm target
     * that in fact has perfectly good entropy. getentropy() takes at most
     * 256 bytes per call (GETENTROPY_MAX). */
    {
        size_t got = 0;
        while (got < want) {
            size_t chunk = want - got;
            if (chunk > 256) chunk = 256;
            if (getentropy(buf + got, chunk) != 0) break;
            got += chunk;
        }
        if (got == want) return 1;
    }
#else
    FILE *f = fopen("/dev/urandom", "rb");
    if (f) {
        size_t r = fread(buf, 1, want, f);
        fclose(f);
        if (r == want) return 1;
    }
#endif
    /* Degraded LCG fallback — NOT cryptographically strong. wasi-sdk
     * deprecates clock() so drop it from the mix there. */
#ifdef __wasi__
    uint64_t t = (uint64_t)time(NULL) ^ (uint64_t)(uintptr_t)buf;
#else
    uint64_t t = (uint64_t)time(NULL) ^ (uint64_t)(uintptr_t)buf ^ (uint64_t)clock();
#endif
    for (size_t i = 0; i < want; i++) {
        t = t * 6364136223846793005ULL + 1442695040888963407ULL;
        buf[i] = (uint8_t)(t >> 33);
    }
    return 0;
}


/* The same for who can do without: 0 where there is none, never the end of the
 * program. Here nurl_rand_fill does that already; runtime_bare.c's halts the
 * machine. */
long long nurl_rand_try(unsigned char *buf, long long n) { return nurl_rand_fill(buf, n); }


/* ── §18  TCP sockets + TLS (HTTP server foundation) ─────────── */
/*
 * Blocking IPv4 TCP layer over libc / Winsock, optionally with OpenSSL
 * TLS (SNI + ALPN + mTLS). Handles are heap NurlTcp* cast to i64; the
 * handle is always non-zero so the caller probes nurl_tcp_err_kind.
 *
 * ABI:
 *   tcp_listen(host, port, backlog)         → LISTEN handle. host=""/NULL
 *                                              → INADDR_ANY. backlog<=0
 *                                              → 16.
 *   tcp_connect(host, port)                 → CONN handle (IPv4 or IPv6
 *                                              via getaddrinfo).
 *   tcp_connect_ms(host, port, ms)          → same, one deadline over
 *                                              lookup + handshake (ms<=0
 *                                              none); fiber-aware — §18-r.
 *   tcp_accept(listener)                    → fresh CONN; eager peer cap.
 *   tcp_read (h, buf, n) → >0 bytes / 0 EOF / <0 err  (sets h->err_kind)
 *   tcp_write(h, buf, n) → total bytes or -1
 *   tcp_close(h)                            — call once, never twice.
 *   tcp_set_timeout(h, ms)                  — SO_RCVTIMEO + SO_SNDTIMEO.
 *   tcp_peer_addr(h)                        — borrowed "ip:port".
 *
 * NetErr tags (match stdlib/std/net.nu):
 *   0 ok 1 Bind 2 AddrInUse 3 Accept 4 Read 5 Write 6 Closed
 *   7 Timeout 8 Other
 *   9..12  TLS_CTX_INIT / TLS_CERT_LOAD / TLS_KEY_LOAD / TLS_HANDSHAKE
 */

#define NURL_NET_ERR_OK             0
#define NURL_NET_ERR_BIND           1
#define NURL_NET_ERR_ADDRINUSE      2
#define NURL_NET_ERR_ACCEPT         3
#define NURL_NET_ERR_READ           4
#define NURL_NET_ERR_WRITE          5
#define NURL_NET_ERR_CLOSED         6
#define NURL_NET_ERR_TIMEOUT        7
#define NURL_NET_ERR_OTHER          8
/* TLS error codes. TLS is pure NURL (std/tls.nu, std/tls_server.nu),
 * which reports CERT_LOAD / KEY_LOAD / HANDSHAKE itself; TLS_CTX_INIT
 * comes only from the inert libssl-era stubs below, which no .nu calls. */
#define NURL_NET_ERR_TLS_CTX_INIT   9
#define NURL_NET_ERR_TLS_CERT_LOAD  10
#define NURL_NET_ERR_TLS_KEY_LOAD   11
#define NURL_NET_ERR_TLS_HANDSHAKE  12
/* An accept on a non-blocking listener found the process or the machine out
 * of descriptors or memory: the connection waits in the queue, and so does
 * the caller (tcp_accept_async), which never passes this on. */
#define NURL_NET_ERR_ACCEPT_FULL    13
/* The connection was reset, not ended: what was read of it may be cut. */
#define NURL_NET_ERR_RESET          14


#define NURL_TCP_KIND_LISTENER  0
#define NURL_TCP_KIND_CONN      1

/* ── NurlUdpAddr text codec (pure C, every target) ──────────────────
 *
 * The 24-byte NurlUdpAddr encoding is documented at §18b-ii below. The
 * two text helpers live outside the socket guards because the wasm
 * host bridge (which only speaks "ip:port" strings) and the native
 * path both need them, and neither libc's inet_ntop nor getnameinfo is
 * available on every target this file builds for. IPv6 text follows
 * RFC 5952 (lower-case hex, longest zero run compressed, v4-mapped
 * printed as ::ffff:a.b.c.d). */

#define NURL_UDP_ADDR_LEN 24

static int nurl__udpaddr_hex(int c) {
    if (c >= '0' && c <= '9') return c - '0';
    if (c >= 'a' && c <= 'f') return c - 'a' + 10;
    if (c >= 'A' && c <= 'F') return c - 'A' + 10;
    return -1;
}

/* "a.b.c.d" → 4 bytes. Returns chars consumed, 0 on failure. */
static int nurl__udpaddr_parse_v4(const char *s, unsigned char *out) {
    int i = 0, part = 0;
    for (part = 0; part < 4; part++) {
        int v = 0, digits = 0;
        while (s[i] >= '0' && s[i] <= '9') {
            v = v * 10 + (s[i] - '0');
            if (v > 255) return 0;
            i++; digits++;
        }
        if (!digits) return 0;
        out[part] = (unsigned char)v;
        if (part < 3) {
            if (s[i] != '.') return 0;
            i++;
        }
    }
    return i;
}

/* IPv6 text (with :: compression and an optional trailing embedded
 * IPv4) → 16 bytes. `end` is the terminator ('\0' or ']'). Returns 1
 * on success. */
static int nurl__udpaddr_parse_v6(const char *s, const char *end, unsigned char *out) {
    unsigned short groups[8];
    int n = 0, gap = -1;
    const char *p = s;
    memset(out, 0, 16);
    if (p[0] == ':' ) {
        if (p[1] != ':') return 0;
        gap = 0; p += 2;
    }
    while (p < end) {
        if (n >= 8) return 0;
        /* Embedded IPv4 tail: "…:a.b.c.d" */
        const char *q = p;
        int dots = 0;
        while (q < end && ((*q >= '0' && *q <= '9') || *q == '.')) { if (*q == '.') dots++; q++; }
        if (dots == 3 && q == end) {
            unsigned char v4[4];
            if (n > 6 || nurl__udpaddr_parse_v4(p, v4) == 0) return 0;
            groups[n++] = (unsigned short)((v4[0] << 8) | v4[1]);
            groups[n++] = (unsigned short)((v4[2] << 8) | v4[3]);
            p = end;
            break;
        }
        int v = 0, digits = 0;
        while (p < end && nurl__udpaddr_hex(*p) >= 0) {
            v = (v << 4) | nurl__udpaddr_hex(*p);
            if (++digits > 4) return 0;
            p++;
        }
        if (!digits) return 0;
        groups[n++] = (unsigned short)v;
        if (p == end) break;
        if (*p != ':') return 0;
        p++;
        if (p < end && *p == ':') {
            if (gap >= 0) return 0;
            gap = n; p++;
            if (p == end) break;
        } else if (p == end) {
            return 0;
        }
    }
    if (gap < 0 && n != 8) return 0;
    if (gap >= 0 && n >= 8) return 0;
    int i, shift = (gap >= 0) ? 8 - n : 0;
    for (i = 0; i < n; i++) {
        int idx = (gap >= 0 && i >= gap) ? i + shift : i;
        out[2 * idx]     = (unsigned char)(groups[i] >> 8);
        out[2 * idx + 1] = (unsigned char)(groups[i] & 0xff);
    }
    return 1;
}

/* "ip:port" / "[ip]:port" / "ip" (port 0) → NurlUdpAddr. 0 ok, -1 bad. */
static int nurl__udpaddr_parse(const char *text, unsigned char *a) {
    memset(a, 0, NURL_UDP_ADDR_LEN);
    if (!text || !*text) return -1;
    const char *ip_start; const char *ip_end; const char *port_s = NULL;
    if (text[0] == '[') {
        ip_start = text + 1;
        ip_end = strchr(ip_start, ']');
        if (!ip_end) return -1;
        if (ip_end[1] == ':') port_s = ip_end + 2;
        else if (ip_end[1] != 0) return -1;
    } else {
        const char *first = strchr(text, ':');
        const char *last  = strrchr(text, ':');
        ip_start = text;
        if (first && first == last) { ip_end = first; port_s = first + 1; }
        else { ip_end = text + strlen(text); }   /* bare IPv6 or bare IPv4 */
    }
    unsigned port = 0;
    if (port_s) {
        if (!*port_s) return -1;
        for (const char *p = port_s; *p; p++) {
            if (*p < '0' || *p > '9') return -1;
            port = port * 10 + (unsigned)(*p - '0');
            if (port > 65535) return -1;
        }
    }
    a[2] = (unsigned char)(port >> 8);
    a[3] = (unsigned char)(port & 0xff);
    if (memchr(ip_start, ':', (size_t)(ip_end - ip_start))) {
        unsigned char v6[16];
        if (!nurl__udpaddr_parse_v6(ip_start, ip_end, v6)) return -1;
        static const unsigned char v4mapped[12] = {0,0,0,0,0,0,0,0,0,0,0xff,0xff};
        if (memcmp(v6, v4mapped, 12) == 0) { a[0] = 4; memcpy(a + 4, v6 + 12, 4); }
        else { a[0] = 6; memcpy(a + 4, v6, 16); }
        return 0;
    }
    unsigned char v4[4];
    int used = nurl__udpaddr_parse_v4(ip_start, v4);
    if (used == 0 || ip_start + used != ip_end) return -1;
    a[0] = 4; memcpy(a + 4, v4, 4);
    return 0;
}

/* NurlUdpAddr → "ip:port" / "[ip]:port" into `out` (cap ≥ 64). Empty
 * string for an empty address. */
static void nurl__udpaddr_format(const unsigned char *a, char *out, size_t cap) {
    if (cap == 0) return;
    out[0] = 0;
    if (!a || (a[0] != 4 && a[0] != 6)) return;
    unsigned port = ((unsigned)a[2] << 8) | (unsigned)a[3];
    if (a[0] == 4) {
        snprintf(out, cap, "%u.%u.%u.%u:%u", a[4], a[5], a[6], a[7], port);
        return;
    }
    char ip[48]; size_t n = 0;
    static const unsigned char v4mapped[12] = {0,0,0,0,0,0,0,0,0,0,0xff,0xff};
    if (memcmp(a + 4, v4mapped, 12) == 0) {
        snprintf(ip, sizeof(ip), "::ffff:%u.%u.%u.%u", a[16], a[17], a[18], a[19]);
    } else {
        unsigned short g[8]; int i;
        for (i = 0; i < 8; i++) g[i] = (unsigned short)((a[4 + 2*i] << 8) | a[5 + 2*i]);
        /* longest run of zero groups (length ≥ 2) gets the "::" */
        int best = -1, bestlen = 0, cur = -1, curlen = 0;
        for (i = 0; i < 8; i++) {
            if (g[i] == 0) { if (cur < 0) { cur = i; curlen = 0; } curlen++;
                             if (curlen > bestlen) { best = cur; bestlen = curlen; } }
            else cur = -1;
        }
        if (bestlen < 2) best = -1;
        for (i = 0; i < 8; ) {
            if (i == best) {
                /* "::" stands for the run; the group before it already
                 * skipped its trailing ':' and the group after adds none. */
                ip[n++] = ':'; ip[n++] = ':';
                i += bestlen;
                continue;
            }
            n += (size_t)snprintf(ip + n, sizeof(ip) - n, "%x", g[i]);
            if (i < 7 && i + 1 != best) ip[n++] = ':';
            i++;
        }
        ip[n] = 0;
    }
    snprintf(out, cap, "[%s]:%u", ip, port);
}

#if !defined(__wasi__)
#  ifdef _WIN32
#    ifndef __MINGW32__          /* MSVC-only; see the bcrypt pragma above */
#      pragma comment(lib, "ws2_32.lib")
#    endif
#    include <ws2tcpip.h>          /* getaddrinfo — client-side connect */
typedef SOCKET nurl_sockfd_t;
#    define NURL_INVALID_SOCK INVALID_SOCKET
/* Every socket close goes through the netpoller, as on Linux (below):
 * it resets the socket's slot and closes it as one step under its lock,
 * and moves the slot's generation on, so that a readiness notification
 * still queued for the old socket is not taken for the next one to get
 * the handle value. Defined in §25 (the fiber-less build: a closesocket). */
extern int nurl__np_close(nurl_sockfd_t fd);
#    define nurl_close_sock(fd) nurl__np_close(fd)
#  else
#    include <sys/socket.h>
#    include <sys/uio.h>            /* struct iovec — nurl_tcp_write2 */
#    include <netinet/in.h>
#    include <netinet/tcp.h>        /* TCP_NODELAY on accepted conns */
#    include <arpa/inet.h>
#    include <netdb.h>             /* getaddrinfo — client-side connect */
#    include <unistd.h>
#    include <fcntl.h>
#    include <sys/time.h>
#    include <poll.h>              /* connect deadline off a fiber */
#    include <sched.h>             /* sched_yield — a listener's stop */
#    include <pthread.h>           /* §18-r resolver threads */
#    if defined(__linux__)
#      include <sys/eventfd.h>     /* §18-r resolver completion signal */
#    endif
typedef int nurl_sockfd_t;
#    define NURL_INVALID_SOCK (-1)
#    if defined(__linux__) || defined(__APPLE__) || defined(__FreeBSD__)
/* Closing a socket silently drops its epoll/kqueue registration and orphans
 * its netpoller state (ready bits, parked waiters) — route every
 * socket close through the netpoller, which resets the per-fd slot and
 * closes the fd as one step under its lock, so waiters wake and no
 * registration can slip in before the fd number is reused. Defined in
 * §25. */
extern int nurl__np_close(int fd);
#      define nurl_close_sock(fd) nurl__np_close(fd)
#    else
#      define nurl_close_sock(fd) close(fd)
#    endif
#  endif

/* A socket call failed for want of descriptors: collect the context's
 * unreachable Rc cycles (they may hold some) and say whether to retry
 * once (nurl_cc_reclaim_fds). Off the success path entirely. */
int nurl_cc_reclaim_fds(void);
int nurl_cc_collect_for_fds(void);
static int nurl__fd_reclaim(void) {
#  ifdef _WIN32
    if (WSAGetLastError() == WSAEMFILE) return nurl_cc_collect_for_fds();
#  endif
    return nurl_cc_reclaim_fds();
}


/* The memo of a socket's O_NONBLOCK. Two fibers of one connection (its
 * reader and its writer), or several that accept on one listener, ask for
 * the mode at the same time, from two workers: it is read and set
 * atomically everywhere but before the handle is shared. */
#define NURL_NONBLOCK(h) __atomic_load_n(&(h)->nonblock, __ATOMIC_RELAXED)

typedef struct NurlTcp {
    nurl_sockfd_t fd;
    long long     err_kind;      /* of the last call but a write */
    long long     wr_err_kind;   /* of the last write, and whose it was (atomic): */
    void        **wr_by;         /* its fiber or thread, NULL once that one read */
    int           kind;
    char         *peer;     /* owned "ip:port" or "" */
    /* Listener-only accept wakeup. close(fd) from another thread does NOT
     * interrupt a thread blocked in accept() on Linux, so a cross-thread
     * nurl_tcp_shutdown needs an explicit wakeup: accept() polls
     * {fd, wake_rfd}; shutdown sets `shutting_down` and writes one
     * never-drained signal to wake_wfd (nurl__signal_raise) → every
     * current and future poll returns. wake_* are NURL_INVALID_SOCK on
     * conns / when the channel could not be opened (then accept falls
     * back to plain blocking accept). Every platform: Winsock's
     * closesocket would wake the accept, but frees the handle number for
     * reuse while the accept may still be entering. */
    nurl_sockfd_t wake_rfd;
    nurl_sockfd_t wake_wfd;
    volatile int  shutting_down;
    /* nurl_tcp_conn_shutdown shut the read side (Windows reads it: a
     * receive there after the shutdown fails, where POSIX reads EOF). */
    volatile int  read_shut;
    /* Windows: the signal a thread waiting for this connection to turn
     * readable (nurl_tcp_wait_io) waits on beside it, raised by the
     * read-side shutdown — which select and WSAPoll never report. Opened
     * by the first such wait; NURL_INVALID_SOCK until then. */
    nurl_sockfd_t rd_wake;
    /* Listener-only: the accepts in progress (atomic). A stop closes the
     * fd only once this is 0, so no accept ever reads a closed — or a
     * reused — descriptor; one that starts after the stop sees
     * `shutting_down` before it reads the fd (nurl__tcp_listener_stop). */
    int           accepting;
    /* Set by nurl_tcp_set_nonblock: the fiber/reactor accept path drives
     * its own readiness wait, so accept() must do ONE non-blocking accept
     * and hand EAGAIN back rather than entering the blocking poll loop. */
    int           nonblock;
    /* Content type of the record nurl_ktls_recv last read (kTLS RX). */
    int           ktls_rtype;
    /* Reference count (atomic). Created at 1; nurl_tcp_close releases that
     * ref. server_run_async takes an extra ref so a concurrent close (e.g.
     * server_stop from another thread) defers the struct free until the
     * parked accept fiber has resumed and stopped touching the handle. */
    int           refcount;
    /* What `nurl_tcp_set_timeout` was last told, in milliseconds (0 =
     * none). The socket option is the authority for a BLOCKING read;
     * this copy is for the fiber path, which cannot use SO_RCVTIMEO —
     * it parks on the reactor instead, and has to be told how long. */
    long long     timeout_ms;
    long long     write_deadline_ns; /* absolute CLOCK_MONOTONIC; 0 clears */
    /* SO_SNDTIMEO currently holds a deadline remainder, not timeout_ms.
     * Only then does clearing the deadline have to restore the idle
     * timeout: an HTTP/2 connection brackets EVERY frame read with
     * set/restore of its write deadline, and a fiber-served socket never
     * pushes SO_SNDTIMEO at all, so dirtying unconditionally made every
     * blocking read of a pool-served connection pay two setsockopt(). */
    int           sndtimeo_deadline;
    /* SO_RCVTIMEO/SO_SNDTIMEO not yet pushed to the kernel. Set by
     * nurl_tcp_set_timeout, consumed by the first BLOCKING read/write:
     * a fiber-served connection never blocks, so eagerly issuing the
     * two setsockopt() calls there was two wasted syscalls on every
     * accepted connection (the fiber path reads timeout_ms directly). */
    int           timeo_dirty;
} NurlTcp;

/* Defined next to nurl_tcp_set_timeout below; used by the blocking
 * read/write paths to apply a deferred timeout. */
static void nurl__tcp_apply_timeo(NurlTcp *h);

/* Wake the async reactor (if running) so it re-polls. Called after a fd is
 * closed: a fiber parked on that fd would otherwise never wake (poll does
 * not re-evaluate an fd closed by another thread mid-call). After the wake
 * the reactor's next poll reports POLLNVAL for the closed fd and fails the
 * wait, so the parked fiber resumes and sees EBADF. Real impl lives with
 * the reactor; a no-op stub covers WASI. */
void nurl__reactor_wake_if_started(void);

#ifdef _WIN32
/* Winsock's half of a receive-side shutdown, which no readiness interface
 * reports (see nurl_tcp_conn_shutdown): the netpoller wakes the fibers
 * waiting to read `fd`, and any that waits on it later, until the socket
 * is closed. Defined with the netpoller (§25). */
void nurl__reactor_read_shut(long long fd);
#endif


/* errno/WSAGetLastError → NetErr; call sites override when needed. */
#ifdef _WIN32
static long long nurl__net_map_wsa(int we, long long deflt) {
    switch (we) {
    /* The twin of EAGAIN/EWOULDBLOCK below, and it must land on the same
     * code: the nonblocking paths (nurl_tcp_write_nowait /
     * nurl_tcp_read_nowait) tell "the buffer is full, retry" apart from a
     * dead connection ONLY by NURL_NET_ERR_TIMEOUT. Without this case a
     * would-block fell through to the caller's default — WRITE or READ —
     * so on Windows every write that met backpressure was a terminal
     * error, and an HTTP/2 client with a small send buffer failed its
     * first big request instead of waiting for the peer to drain. */
    case WSAEWOULDBLOCK:
    case WSAETIMEDOUT:    return NURL_NET_ERR_TIMEOUT;
    case WSAEADDRINUSE:   return NURL_NET_ERR_ADDRINUSE;
    case WSAECONNRESET:
    case WSAECONNABORTED: return NURL_NET_ERR_RESET;
    case WSAESHUTDOWN:    return NURL_NET_ERR_CLOSED;
    default:              return deflt;
    }
}
#else
static long long nurl__net_map_errno(int e, long long deflt) {
    switch (e) {
    case EAGAIN:
#if defined(EWOULDBLOCK) && EWOULDBLOCK != EAGAIN
    case EWOULDBLOCK:
#endif
    case ETIMEDOUT:    return NURL_NET_ERR_TIMEOUT;
    case EADDRINUSE:   return NURL_NET_ERR_ADDRINUSE;
    case ECONNRESET:   return NURL_NET_ERR_RESET;
    case EPIPE:
    case ENOTCONN:     return NURL_NET_ERR_CLOSED;
    default:           return deflt;
    }
}
#endif

#ifdef _WIN32
/* One-time WSAStartup; idempotent across calls. */
static int nurl__net_wsa_init(void) {
    static int initialised = 0;
    if (initialised) return 1;
    WSADATA w;
    if (WSAStartup(MAKEWORD(2,2), &w) != 0) return 0;
    initialised = 1;
    return 1;
}
#endif

/* poll(2) for the resolver wait here, the fiber spin probe (§24) and the
 * reactor (§25). Winsock's WSAPoll takes the same pollfd array, but its
 * fd is a SOCKET — a pointer-sized handle — which is why the fds those
 * pass along are long long or nurl_sockfd_t, never int. */
#ifdef _WIN32
typedef WSAPOLLFD nurl_pollfd_t;
#  define nurl__poll(fds, n, ms) WSAPoll((fds), (ULONG)(n), (ms))
#else
typedef struct pollfd nurl_pollfd_t;
#  define nurl__poll(fds, n, ms) poll((fds), (nfds_t)(n), (ms))
#endif

static int nurl__poll_ms(long long left) {
    return left < 0 ? -1 : (int)(left > 0x7fffffff ? 0x7fffffff : left);
}

/* A one-shot cross-thread signal a poller can wait on: an eventfd on
 * Linux (rd == wr), a nonblocking pipe on the other POSIX hosts, and on
 * Windows — where WSAPoll waits on sockets only and pipe() is a stub — a
 * loopback UDP socket connected to itself (rd == wr). 0 on success. */
static int nurl__signal_open(nurl_sockfd_t *rd, nurl_sockfd_t *wr) {
#if defined(_WIN32)
    if (!nurl__net_wsa_init()) return -1;
    SOCKET s = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP);
    if (s == INVALID_SOCKET) return -1;
    struct sockaddr_in a;
    int alen = (int)sizeof a;
    memset(&a, 0, sizeof a);
    a.sin_family = AF_INET;
    a.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    u_long on = 1;
    if (bind(s, (struct sockaddr *)&a, alen) != 0 ||
        getsockname(s, (struct sockaddr *)&a, &alen) != 0 ||
        connect(s, (struct sockaddr *)&a, alen) != 0 ||
        ioctlsocket(s, FIONBIO, &on) != 0) {
        closesocket(s);
        return -1;
    }
    *rd = *wr = s;
#elif defined(__linux__)
    int fd = eventfd(0, EFD_CLOEXEC | EFD_NONBLOCK);
    if (fd < 0) return -1;
    *rd = *wr = fd;
#else
    int p[2];
    if (pipe(p) != 0) return -1;
    for (int i = 0; i < 2; i++) {
        fcntl(p[i], F_SETFD, FD_CLOEXEC);
        fcntl(p[i], F_SETFL, fcntl(p[i], F_GETFL, 0) | O_NONBLOCK);
    }
    *rd = p[0];
    *wr = p[1];
#endif
    return 0;
}

/* Raise the signal. Nonblocking: one pending signal is all a waiter
 * needs, so a full channel is not an error. */
static void nurl__signal_raise(nurl_sockfd_t rd, nurl_sockfd_t wr) {
#if defined(_WIN32)
    (void)rd;
    send(wr, "w", 1, 0);
#else
    unsigned long long one = 1;
    ssize_t w = write(wr, &one, wr == rd ? sizeof one : 1);  /* raw: does not block */
    (void)w;
#endif
}

/* Empty the channel so the next wait blocks until the next raise. */
static void nurl__signal_drain(nurl_sockfd_t rd) {
    char buf[64];
#if defined(_WIN32)
    while (recv(rd, buf, sizeof buf, 0) > 0) {}
#else
    while (read(rd, buf, sizeof buf) > 0) {}  /* raw: does not block */
#endif
}

static void nurl__signal_close(nurl_sockfd_t rd, nurl_sockfd_t wr) {
    if (rd != NURL_INVALID_SOCK) nurl_close_sock(rd);
    if (wr != NURL_INVALID_SOCK && wr != rd) nurl_close_sock(wr);
}

int nurl_cond_wait_ms(void *cv, void *m, long long ms);
/* A condvar that nurl_cond_wait_ms may wait on (§19): made by nothing else. */
static int nurl__cond_init(pthread_cond_t *cv);

/* AF_INET sockaddr → owned "ip:port" string. */
static char *nurl__net_format_peer(const struct sockaddr_in *sa) {
    char ip[INET_ADDRSTRLEN] = {0};
#ifdef _WIN32
    InetNtopA(AF_INET, (PVOID)&sa->sin_addr, ip, sizeof(ip));
#else
    inet_ntop(AF_INET, &sa->sin_addr, ip, sizeof(ip));
#endif
    unsigned port = (unsigned)ntohs(sa->sin_port);
    char *out = (char*)malloc(32);  /* INET_ADDRSTRLEN(16) + ":65535\0" fits */
    if (!out) return strdup("");
    snprintf(out, 32, "%s:%u", ip, port);
    return out;
}

/* Fresh handle in the "failed" state (err_kind=OTHER, fd=invalid);
 * call sites overwrite on success. NULL only on OOM. */
static NurlTcp *nurl__tcp_new_handle(int kind) {
    NurlTcp *h = (NurlTcp*)calloc(1, sizeof(NurlTcp));
    if (!h) return NULL;
    h->fd       = NURL_INVALID_SOCK;
    h->err_kind = NURL_NET_ERR_OTHER;
    h->kind     = kind;
    h->peer     = NULL;
    h->wake_rfd = NURL_INVALID_SOCK;
    h->wake_wfd = NURL_INVALID_SOCK;
    h->rd_wake  = NURL_INVALID_SOCK;
    h->shutting_down = 0;
    h->nonblock = 0;
    h->refcount = 1;
    return h;
}

/* Listener options (std/net.nu TcpListenOpts), a bit set:
 *   1  SO_REUSEPORT — several sockets bound to the same address, the
 *      kernel spreading incoming connections across them (Linux ≥ 3.9,
 *      the BSDs; on a platform without it the bit is ignored). Every
 *      socket bound to the port must ask for it, the first included. */
#define NURL_LISTEN_REUSEPORT 1LL

/* What every bound TCP socket asks for so a restarted server can bind its
 * port while the last run's connections sit in TIME_WAIT: SO_REUSEADDR
 * on POSIX. (Not a UDP socket: it has no TIME_WAIT, and there the option
 * lets sockets share a port — see nurl_udp_bind.) NOT on Windows, where the same name means something else —
 * "let a second socket bind this address while the first still has it",
 * so any process could take over a listening port — and where TIME_WAIT
 * never blocked a bind to begin with. There the default is already what
 * the POSIX option buys. */
static void nurl__sock_restart_ok(nurl_sockfd_t fd) {
#ifdef _WIN32
    (void)fd;
#else
    int on = 1;
    setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, (const char*)&on, (int)sizeof(on));
#endif
}

long long nurl_tcp_listen_opts(const char *host, long long port, long long backlog, long long flags);

long long nurl_tcp_listen(const char *host, long long port, long long backlog) {
    return nurl_tcp_listen_opts(host, port, backlog, 0);
}

long long nurl_tcp_listen_opts(const char *host, long long port, long long backlog, long long flags) {
#ifdef _WIN32
    if (!nurl__net_wsa_init()) {
        NurlTcp *h = nurl__tcp_new_handle(NURL_TCP_KIND_LISTENER);
        if (!h) return 0;
        h->err_kind = NURL_NET_ERR_OTHER;
        return (long long)(uintptr_t)h;
    }
#endif
    NurlTcp *h = nurl__tcp_new_handle(NURL_TCP_KIND_LISTENER);
    if (!h) return 0;
    /* port 0 = "kernel picks an ephemeral port", the POSIX contract, and
     * the only collision-free way for parallel tests and short-lived
     * servers to bind. Read the assigned port back with
     * nurl_tcp_local_addr. nurl_udp_bind has always accepted it; this
     * side rejected it as invalid, which made the whole pattern
     * unavailable on TCP (and reported as NetBind, a bind failure that
     * never happened). Only nurl_tcp_connect keeps `<= 0`, where a
     * destination port of 0 really is meaningless. */
    if (port < 0 || port > 65535) {
        h->err_kind = NURL_NET_ERR_BIND;
        return (long long)(uintptr_t)h;
    }
    if (backlog <= 0) backlog = 16;

    nurl_sockfd_t fd = socket(AF_INET, SOCK_STREAM, 0);
    if (fd == NURL_INVALID_SOCK && nurl__fd_reclaim()) fd = socket(AF_INET, SOCK_STREAM, 0);
    if (fd == NURL_INVALID_SOCK) {
        h->err_kind = NURL_NET_ERR_BIND;
        return (long long)(uintptr_t)h;
    }

    nurl__sock_restart_ok(fd);
    int on = 1;
#if defined(_WIN32)
    /* Windows' way for several sockets to share one port is SO_REUSEADDR
     * itself (see nurl__sock_restart_ok) — asked for here, by the caller
     * that means it, and only then. */
    if ((flags & NURL_LISTEN_REUSEPORT) &&
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, (const char*)&on, (int)sizeof(on)) != 0) {
        h->err_kind = nurl__net_map_wsa(WSAGetLastError(), NURL_NET_ERR_BIND);
        nurl_close_sock(fd);
        return (long long)(uintptr_t)h;
    }
#elif defined(SO_REUSEPORT)
    if ((flags & NURL_LISTEN_REUSEPORT) &&
        setsockopt(fd, SOL_SOCKET, SO_REUSEPORT, (const char*)&on, (int)sizeof(on)) != 0) {
        h->err_kind = nurl__net_map_errno(errno, NURL_NET_ERR_BIND);
        nurl_close_sock(fd);
        return (long long)(uintptr_t)h;
    }
#else
    (void)flags; (void)on;
#endif

    struct sockaddr_in sa;
    memset(&sa, 0, sizeof(sa));
    sa.sin_family = AF_INET;
    sa.sin_port   = htons((unsigned short)port);
    if (!host || !*host) {
        sa.sin_addr.s_addr = htonl(INADDR_ANY);
    } else {
#ifdef _WIN32
        if (InetPtonA(AF_INET, host, &sa.sin_addr) != 1) {
            nurl_close_sock(fd);
            h->err_kind = NURL_NET_ERR_BIND;
            return (long long)(uintptr_t)h;
        }
#else
        if (inet_pton(AF_INET, host, &sa.sin_addr) != 1) {
            nurl_close_sock(fd);
            h->err_kind = NURL_NET_ERR_BIND;
            return (long long)(uintptr_t)h;
        }
#endif
    }

    if (bind(fd, (struct sockaddr*)&sa, (int)sizeof(sa)) != 0) {
#ifdef _WIN32
        int we = WSAGetLastError();
        h->err_kind = nurl__net_map_wsa(we, NURL_NET_ERR_BIND);
#else
        h->err_kind = nurl__net_map_errno(errno, NURL_NET_ERR_BIND);
#endif
        nurl_close_sock(fd);
        return (long long)(uintptr_t)h;
    }

    if (listen(fd, (int)backlog) != 0) {
#ifdef _WIN32
        int we = WSAGetLastError();
        h->err_kind = nurl__net_map_wsa(we, NURL_NET_ERR_BIND);
#else
        h->err_kind = nurl__net_map_errno(errno, NURL_NET_ERR_BIND);
#endif
        nurl_close_sock(fd);
        return (long long)(uintptr_t)h;
    }

    h->fd       = fd;
    h->err_kind = NURL_NET_ERR_OK;

    /* Accept-wakeup channel (see struct comment). Best-effort: if it cannot
     * be opened we leave wake_* invalid and accept() blocks the old way —
     * only the cross-thread-shutdown path degrades, never the happy path. */
    if (nurl__signal_open(&h->wake_rfd, &h->wake_wfd) == 0) {
        /* Non-blocking listen fd: after poll reports POLLIN we accept;
         * if a sibling worker grabbed the connection first, accept
         * returns EAGAIN and we re-poll instead of blocking. */
#ifdef _WIN32
        u_long nb_on = 1;
        ioctlsocket(fd, FIONBIO, &nb_on);
#else
        int fl = fcntl(fd, F_GETFL, 0);
        if (fl != -1) fcntl(fd, F_SETFL, fl | O_NONBLOCK);
#endif
    }
    return (long long)(uintptr_t)h;
}

/* ── §18-r  Outbound name resolution and connect, fiber-aware ───────
 *
 * A fiber that blocks in the kernel blocks its whole M:N worker and
 * every fiber queued behind it. Reads and writes have long parked on
 * the netpoller instead; the two outbound calls — getaddrinfo and
 * connect(2) — did not, so one slow DNS answer or one SYN into a black
 * hole stalled a worker for the resolver's or the kernel's full
 * timeout (minutes, for an unanswered SYN).
 *
 * CONNECT. On a fiber the socket is opened non-blocking; connect(2)
 * answers EINPROGRESS and the fiber parks for writability — a pending
 * connection turns writable exactly when it is established or fails —
 * then SO_ERROR says which. Off a fiber with no timeout nothing
 * changes: one blocking connect(2) per address, as before. A connect
 * timeout is one absolute deadline over the whole call, resolution
 * included: on a fiber it rides the netpoller's timer heap, off a
 * fiber it is a poll(2) (select() on Winsock). Every address the
 * resolver returns is tried in order until one connects (sequential
 * fallback); a deadline that passes ends the call, since it budgets
 * the whole connect, not each address. The connected socket comes back
 * BLOCKING whichever path made it — what the plain path returns —
 * because raw callers (std/tls.nu's __fill, ext/http_pure.nu) issue
 * plain nurl_tcp_read on it; the async wrappers ask for O_NONBLOCK
 * themselves, through the memo.
 *
 * RESOLUTION. A numeric literal never reaches a resolver: getaddrinfo
 * with AI_NUMERICHOST answers it in-process. A name, on a fiber or
 * under a deadline, goes to a small pool of resolver threads running
 * the real getaddrinfo — /etc/hosts, nsswitch and resolv.conf mean
 * exactly what they meant before — while the fiber parks on the job's
 * completion signal (nurl__signal_open: an eventfd on Linux, a pipe on
 * the other POSIX hosts, a loopback socket on Windows) through the
 * ordinary netpoller:
 * the runtime's existing cross-thread wake, with the timer heap's
 * deadline for free. A waiter whose deadline passes abandons the job,
 * and the resolver thread frees it when getaddrinfo returns
 * (getaddrinfo cannot be cancelled). The pool grows on demand to
 * NURL_DNS_MAX_THREADS and a thread idle for NURL_DNS_IDLE_S exits, so
 * a program that resolves nothing never owns one. Off a fiber with no
 * deadline getaddrinfo runs on the caller, as before. Every outbound
 * lookup in this file goes through nurl__resolve: tcp_connect,
 * udp_connect, udp_send_to, udp_addr_resolve, dns_resolve(_port); the
 * reverse one (dns_reverse's getnameinfo) through nurl__reverse, the
 * same pool with a job kind.
 *
 * FIBER MIGRATION. A parked fiber may resume on another worker thread,
 * and errno is a thread-local whose address the compiler treats as
 * constant within a function. So the functions that park
 * (nurl_tcp_connect_ms, nurl__resolve) never read errno themselves:
 * every errno read happens in a noinline helper that does not park
 * (nurl__connect_start / nurl__connect_finish) and comes back as a
 * plain value. (runtime_core.c now re-derives errno's address on every
 * access anyway — tools/check_errno_fiber_safe.sh — so this is the
 * belt to that brace.) */

#define NURL_RESOLVE_TIMEOUT (-100000)  /* nurl__resolve: deadline passed */

extern long long nurl_monotonic_ns(void);
long long nurl_fiber_current(void);
long long nurl_reactor_wait_read(long long fd, long long timeout_ms);
long long nurl_reactor_wait_write(long long fd, long long timeout_ms);

static long long nurl__conn_now_ms(void) {
    return nurl_monotonic_ns() / 1000000LL;
}

/* Milliseconds left until `deadline` (-1 = none → -1), never below 0. */
static long long nurl__conn_left_ms(long long deadline) {
    if (deadline < 0) return -1;
    long long left = deadline - nurl__conn_now_ms();
    return left > 0 ? left : 0;
}

#  define NURL_DNS_MAX_THREADS 8
#  define NURL_DNS_IDLE_S      30
#  define NURL_DNS_LOOK_MS     10   /* between looks, where there is no condvar */

/* One lookup for the pool: a forward getaddrinfo, or a reverse
 * getnameinfo (`reverse`, reading sa/salen and writing `name`). */
typedef struct NurlDnsJob {
    struct NurlDnsJob *next;
    int                reverse;
    struct sockaddr_storage sa;
    socklen_t          salen;
    int                niflags;
    char               name[NI_MAXHOST];
    char              *host;
    char               port[16];
    int                noport;     /* service NULL, not "" */
    struct addrinfo    hints;
    struct addrinfo   *res;
    int                rc;
    int                done;       /* nurl__dns.lock */
    int                abandoned;  /* nurl__dns.lock: the waiter gave up */
    nurl_sockfd_t      rfd, wfd;   /* completion signal (nurl__signal_open) */
} NurlDnsJob;

static struct {
    pthread_mutex_t lock;
    pthread_cond_t  cv;
    NurlDnsJob     *head, *tail;
    int             queued, threads, idle;
    int             ready;              /* cv is made; without one idle threads look for work */
} nurl__dns = { .lock = PTHREAD_MUTEX_INITIALIZER };  /* cv: nurl__dns_submit */

/* Test hook (compiler/tests/net_resolve_fiber.nu): every pool lookup
 * first sleeps this many ms. A real lookup answered from /etc/hosts is
 * often finished before its fiber looks — the woken resolver thread can
 * preempt the submitting worker on a busy machine — so without it a
 * test cannot show other fibers running while one waits. 0 = off. */
static int nurl__dns_test_delay;
void nurl_dns_test_delay_ms(long long ms) {
    __atomic_store_n(&nurl__dns_test_delay, (int)(ms > 0 ? ms : 0), __ATOMIC_RELAXED);
}

static void nurl__dns_job_free(NurlDnsJob *j) {
    if (j->res) freeaddrinfo(j->res);
    /* Through the close hook: the waiter may have parked on rfd, and the
     * fd number must not reach its next owner with netpoller state. */
    nurl__signal_close(j->rfd, j->wfd);
    free(j->host);
    free(j);
}

/* Wait for a job as an idle thread, with the lock held: 0 when the idle
 * spell passed without one. Where libc could not make the condvar, look
 * for one now and then instead: a thread that ended here might not be
 * made again, and the next lookup would run on the caller's. */
static int nurl__dns_idle(void) {
    int woken = 1;
    nurl__dns.idle++;
    if (nurl__dns.ready) {
        woken = nurl_cond_wait_ms(&nurl__dns.cv, &nurl__dns.lock,
                                  NURL_DNS_IDLE_S * 1000LL);
    } else {
        long long until = nurl__conn_now_ms() + NURL_DNS_IDLE_S * 1000LL;
        while (!nurl__dns.head && !nurl__dns.ready && woken) {
            struct timespec dt = { 0, NURL_DNS_LOOK_MS * 1000000L };
            pthread_mutex_unlock(&nurl__dns.lock);
            nanosleep(&dt, NULL);
            pthread_mutex_lock(&nurl__dns.lock);
            woken = nurl__conn_now_ms() < until;
        }
    }
    nurl__dns.idle--;
    return woken || nurl__dns.head;
}

static void *nurl__dns_thread(void *arg) {
    (void)arg;
    pthread_mutex_lock(&nurl__dns.lock);
    for (;;) {
        while (!nurl__dns.head) {
            if (!nurl__dns_idle()) {
                nurl__dns.threads--;
                pthread_mutex_unlock(&nurl__dns.lock);
                return NULL;
            }
        }
        NurlDnsJob *j = nurl__dns.head;
        nurl__dns.head = j->next;
        if (!nurl__dns.head) nurl__dns.tail = NULL;
        nurl__dns.queued--;
        pthread_mutex_unlock(&nurl__dns.lock);

        int delay = __atomic_load_n(&nurl__dns_test_delay, __ATOMIC_RELAXED);
        if (delay > 0) {
            struct timespec dt = { delay / 1000, (long)(delay % 1000) * 1000000L };
            nanosleep(&dt, NULL);
        }
        struct addrinfo *res = NULL;
        int rc = j->reverse
            ? getnameinfo((struct sockaddr*)&j->sa, j->salen, j->name,
                          sizeof j->name, NULL, 0, j->niflags)
            : getaddrinfo(j->host, j->noport ? NULL : j->port, &j->hints, &res);

        pthread_mutex_lock(&nurl__dns.lock);
        j->rc   = rc;
        j->res  = res;
        j->done = 1;
        if (j->abandoned) {
            pthread_mutex_unlock(&nurl__dns.lock);
            nurl__dns_job_free(j);
            pthread_mutex_lock(&nurl__dns.lock);
        } else {
            /* Signal under the lock: once `done` is visible the waiter
             * may free the job and close wfd, so the write lands first.
             * Non-blocking, and never more than one signal deep. */
            nurl__signal_raise(j->rfd, j->wfd);
        }
    }
}

#ifndef _WIN32
/* A forked child inherits the queue but none of the threads: start it
 * from empty, or its first lookup would wait for ever. (Windows has no
 * fork.) */
static void nurl__dns_atfork_child(void) {
    pthread_mutex_init(&nurl__dns.lock, NULL);
    nurl__dns.ready = 0;                /* (made if the child ever asks) */
    nurl__dns.head = nurl__dns.tail = NULL;
    nurl__dns.queued = nurl__dns.threads = nurl__dns.idle = 0;
}
#endif

/* Queue `j`, growing the pool when every thread is busy. 0 on success;
 * -1 when no thread exists to run it (creation failed, pool empty) —
 * the caller resolves inline instead. */
static int nurl__dns_submit(NurlDnsJob *j) {
    pthread_mutex_lock(&nurl__dns.lock);
    if (!nurl__dns.ready) {
        /* No thread waits on the condvar yet. If libc cannot make one, the
         * idle threads look for work themselves; the next job asks again. */
        nurl__dns.ready = nurl__cond_init(&nurl__dns.cv) == 0;
#ifndef _WIN32
        static int atfork_done;
        if (!atfork_done) {
            atfork_done = 1;
            pthread_atfork(NULL, NULL, nurl__dns_atfork_child);
        }
#endif
    }
    if (nurl__dns.queued + 1 > nurl__dns.idle &&
        nurl__dns.threads < NURL_DNS_MAX_THREADS) {
        /* Detached: a pool thread exits on its own after an idle spell
         * and nobody joins it. */
        pthread_t tid;
        if (pthread_create(&tid, NULL, nurl__dns_thread, NULL) == 0) {
            pthread_detach(tid);
            nurl__dns.threads++;
        }
    }
    if (nurl__dns.threads == 0) {
        pthread_mutex_unlock(&nurl__dns.lock);
        return -1;
    }
    j->next = NULL;
    if (nurl__dns.tail) nurl__dns.tail->next = j;
    else                nurl__dns.head = j;
    nurl__dns.tail = j;
    nurl__dns.queued++;
    if (nurl__dns.ready) pthread_cond_signal(&nurl__dns.cv);
    pthread_mutex_unlock(&nurl__dns.lock);
    return 0;
}

/* Run `j` on the pool and wait for it — parked on the netpoller on a
 * fiber, in poll(2) off one. 0: done, the result is in `j` and the
 * caller frees it. -1: could not offload (no thread, no fd); the caller
 * frees `j` and does the lookup inline. NURL_RESOLVE_TIMEOUT: the
 * deadline passed and `j` now belongs to the resolver thread. */
static int nurl__dns_offload(NurlDnsJob *j, int on_fiber, long long deadline) {
    if (nurl__signal_open(&j->rfd, &j->wfd) != 0 || nurl__dns_submit(j) != 0) return -1;
    /* A wake is only a hint (spurious, or the deadline) — `done` under
     * the lock is the truth. */
    for (;;) {
        pthread_mutex_lock(&nurl__dns.lock);
        int done = j->done;
        if (!done && nurl__conn_left_ms(deadline) == 0) {
            j->abandoned = 1;              /* the resolver thread frees it */
            pthread_mutex_unlock(&nurl__dns.lock);
            return NURL_RESOLVE_TIMEOUT;
        }
        pthread_mutex_unlock(&nurl__dns.lock);
        if (done) return 0;
        long long left = nurl__conn_left_ms(deadline);
        if (!on_fiber || nurl_reactor_wait_read((long long)j->rfd, left) < 0) {
            nurl_pollfd_t pf;
            pf.fd = j->rfd;
            pf.events = POLLIN;
            pf.revents = 0;
            nurl__poll(&pf, 1, nurl__poll_ms(left));
        }
    }
}

/* getaddrinfo that does not hold a fiber's worker. `deadline` is an
 * absolute nurl__conn_now_ms (-1 = none). Returns getaddrinfo's code,
 * or NURL_RESOLVE_TIMEOUT when the deadline passed first. */
__attribute__((noinline))
static int nurl__resolve(const char *host, const char *port,
                         const struct addrinfo *hints,
                         struct addrinfo **res, long long deadline) {
    *res = NULL;
    int on_fiber = nurl_fiber_current() != 0;
    if (!on_fiber && deadline < 0) return getaddrinfo(host, port, hints, res);

    /* Numeric fast path: answered in-process, no resolver, no thread. A
     * name fails it (EAI_NONAME) and goes to the pool. */
    struct addrinfo nh = *hints;
    nh.ai_flags |= AI_NUMERICHOST;
    if (getaddrinfo(host, port, &nh, res) == 0) return 0;
    *res = NULL;

    NurlDnsJob *j = (NurlDnsJob*)calloc(1, sizeof *j);
    if (!j) return getaddrinfo(host, port, hints, res);
    j->rfd = j->wfd = NURL_INVALID_SOCK;
    j->host = strdup(host);
    j->hints = *hints;
    j->noport = !port;
    snprintf(j->port, sizeof j->port, "%s", port ? port : "");
    int st = j->host ? nurl__dns_offload(j, on_fiber, deadline) : -1;
    if (st == NURL_RESOLVE_TIMEOUT) return st;
    if (st != 0) {
        nurl__dns_job_free(j);
        return getaddrinfo(host, port, hints, res);
    }
    int rc = j->rc;
    *res = j->res;
    j->res = NULL;
    nurl__dns_job_free(j);
    return rc;
}

/* getnameinfo that does not hold a fiber's worker: the reverse twin
 * of nurl__resolve (no deadline — dns_reverse has none). Returns
 * getnameinfo's code; `out` gets the name. */
__attribute__((noinline))
static int nurl__reverse(const struct sockaddr *sa, socklen_t salen,
                         char *out, size_t cap, int flags) {
    int on_fiber = nurl_fiber_current() != 0;
    if (on_fiber && salen <= (socklen_t)sizeof(struct sockaddr_storage)) {
        NurlDnsJob *j = (NurlDnsJob*)calloc(1, sizeof *j);
        if (j) {
            j->rfd = j->wfd = NURL_INVALID_SOCK;
            j->reverse = 1;
            memcpy(&j->sa, sa, salen);
            j->salen = salen;
            j->niflags = flags;
            if (nurl__dns_offload(j, 1, -1) == 0) {
                int rc = j->rc;
                if (rc == 0) snprintf(out, cap, "%s", j->name);
                nurl__dns_job_free(j);
                return rc;
            }
            nurl__dns_job_free(j);
        }
    }
    return getnameinfo(sa, salen, out, (socklen_t)cap, NULL, 0, flags);
}

/* Open a socket for `ai` and start connecting. Returns 0 connected,
 * 1 in progress (only when `nb` asked for a non-blocking socket), or a
 * positive errno / WSA code; *out holds the socket on 0 and 1. Never
 * parks — see FIBER MIGRATION above. */
__attribute__((noinline))
static int nurl__connect_start(const struct addrinfo *ai, int nb,
                               nurl_sockfd_t *out) {
    int type = ai->ai_socktype;
#if defined(SOCK_NONBLOCK) && !defined(_WIN32)
    if (nb) type |= SOCK_NONBLOCK;
#endif
    nurl_sockfd_t fd = socket(ai->ai_family, type, ai->ai_protocol);
    if (fd == NURL_INVALID_SOCK && nurl__fd_reclaim())
        fd = socket(ai->ai_family, type, ai->ai_protocol);
    if (fd == NURL_INVALID_SOCK) {
#ifdef _WIN32
        int we = WSAGetLastError();
        return we ? we : WSAEMFILE;
#else
        return errno ? errno : EMFILE;
#endif
    }
    if (nb) {
#if defined(_WIN32)
        u_long on = 1;
        ioctlsocket(fd, FIONBIO, &on);
#elif !defined(SOCK_NONBLOCK)
        fcntl(fd, F_SETFL, fcntl(fd, F_GETFL, 0) | O_NONBLOCK);
#endif
    }
    if (connect(fd, ai->ai_addr, (int)ai->ai_addrlen) == 0) {
        *out = fd;
        return 0;
    }
#ifdef _WIN32
    int e = WSAGetLastError();
    if (nb && (e == WSAEWOULDBLOCK || e == WSAEINPROGRESS)) {
        *out = fd;
        return 1;
    }
    if (!e) e = WSAECONNREFUSED;
#else
    int e = errno;
    /* EINTR on a non-blocking connect: the handshake carries on in the
     * kernel — wait for it like EINPROGRESS. */
    if (nb && (e == EINPROGRESS || e == EINTR)) {
        *out = fd;
        return 1;
    }
    if (!e) e = ECONNREFUSED;
#endif
    nurl_close_sock(fd);
    return e;
}

/* The wait for a pending connect on `fd` ended: 0 established, -1 not
 * settled yet (a spurious wake — wait again), else the error code. */
__attribute__((noinline))
static int nurl__connect_finish(nurl_sockfd_t fd) {
    int soerr = 0;
#ifdef _WIN32
    int len = (int)sizeof soerr;
    if (getsockopt(fd, SOL_SOCKET, SO_ERROR, (char*)&soerr, &len) != 0) {
        int we = WSAGetLastError();
        return we ? we : WSAENOTCONN;
    }
    return soerr;
#else
    socklen_t len = (socklen_t)sizeof soerr;
    if (getsockopt(fd, SOL_SOCKET, SO_ERROR, &soerr, &len) != 0)
        return errno ? errno : ENOTCONN;
    if (soerr) return soerr;
    struct sockaddr_storage ss;
    socklen_t sl = (socklen_t)sizeof ss;
    return getpeername(fd, (struct sockaddr*)&ss, &sl) == 0 ? 0 : -1;
#endif
}

/* Wait off a fiber for a pending connect: 1 woke, 0 deadline. */
static int nurl__connect_poll(nurl_sockfd_t fd, long long left) {
#ifdef _WIN32
    fd_set wfds, efds;
    FD_ZERO(&wfds); FD_ZERO(&efds);
    FD_SET(fd, &wfds); FD_SET(fd, &efds);
    struct timeval tv, *tvp = NULL;
    if (left >= 0) {
        tv.tv_sec  = (long)(left / 1000);
        tv.tv_usec = (long)((left % 1000) * 1000);
        tvp = &tv;
    }
    return select(0, NULL, &wfds, &efds, tvp) > 0 ? 1 : 0;
#else
    struct pollfd pf = { .fd = fd, .events = POLLOUT, .revents = 0 };
    /* -1 (EINTR) counts as a wake: SO_ERROR / getpeername settle it. */
    return poll(&pf, 1, nurl__poll_ms(left)) != 0 ? 1 : 0;
#endif
}

/* Client-side connect with an optional deadline: resolve `host` (DNS
 * name or IPv4/IPv6 literal), then try each address in order until one
 * connects. timeout_ms <= 0 = no deadline. The returned CONN handle
 * consumes read/write/close identically to an accept()ed conn; a
 * deadline that passes reports NURL_NET_ERR_TIMEOUT. */
NURL_TLS_FN long long nurl_tcp_connect_ms(const char *host, long long port,
                                          long long timeout_ms) {
#ifdef _WIN32
    if (!nurl__net_wsa_init()) {
        NurlTcp *h = nurl__tcp_new_handle(NURL_TCP_KIND_CONN);
        if (!h) return 0;
        h->err_kind = NURL_NET_ERR_OTHER;
        return (long long)(uintptr_t)h;
    }
#endif
    NurlTcp *h = nurl__tcp_new_handle(NURL_TCP_KIND_CONN);
    if (!h) return 0;
    if (!host || !*host || port <= 0 || port > 65535) {
        h->err_kind = NURL_NET_ERR_OTHER;
        return (long long)(uintptr_t)h;
    }
    long long deadline = timeout_ms > 0 ? nurl__conn_now_ms() + timeout_ms : -1;
    int on_fiber = nurl_fiber_current() != 0;

    char portstr[16];
    snprintf(portstr, sizeof(portstr), "%ld", (long)port);

    struct addrinfo hints, *res = NULL, *ai;
    memset(&hints, 0, sizeof(hints));
    hints.ai_family   = AF_UNSPEC;   /* IPv4 or IPv6 */
    hints.ai_socktype = SOCK_STREAM;
    int grc = nurl__resolve(host, portstr, &hints, &res, deadline);
    if (grc != 0 || !res) {
        if (res) freeaddrinfo(res);
        h->err_kind = grc == NURL_RESOLVE_TIMEOUT ? NURL_NET_ERR_TIMEOUT
                                                  : NURL_NET_ERR_OTHER;
        return (long long)(uintptr_t)h;
    }

    /* Non-blocking only where something must wait without blocking: a
     * fiber, or a deadline. */
    int nb = on_fiber || deadline >= 0;
    nurl_sockfd_t fd = NURL_INVALID_SOCK;
    int err = 0;
    for (ai = res; ai; ai = ai->ai_next) {
        nurl_sockfd_t cfd = NURL_INVALID_SOCK;
        int st = nurl__connect_start(ai, nb, &cfd);
        if (st == 1) {
            /* In progress: park (fiber) or poll (thread) for writability
             * until established, failed, or out of time. */
            for (;;) {
                long long left = nurl__conn_left_ms(deadline);
                int woke = 0;
                if (left != 0) {
                    long long r = on_fiber
                        ? nurl_reactor_wait_write((long long)cfd, left) : -1;
                    woke = r < 0 ? nurl__connect_poll(cfd, left) : (int)r;
                }
                if (!woke) { st = -2; break; }        /* deadline */
                st = nurl__connect_finish(cfd);
                if (st != -1) break;                  /* settled */
            }
            if (st != 0) nurl_close_sock(cfd);
        }
        if (st == 0) { fd = cfd; break; }
        err = st;
        if (st == -2) break;                          /* budget spent */
    }
    freeaddrinfo(res);

    if (fd == NURL_INVALID_SOCK) {
#ifdef _WIN32
        h->err_kind = err == -2 ? NURL_NET_ERR_TIMEOUT
                                : nurl__net_map_wsa(err, NURL_NET_ERR_OTHER);
#else
        h->err_kind = err == -2 ? NURL_NET_ERR_TIMEOUT
                                : nurl__net_map_errno(err, NURL_NET_ERR_OTHER);
#endif
        return (long long)(uintptr_t)h;
    }
    if (nb) {
        /* Hand back the blocking socket the plain path returns (see the
         * section comment); h->nonblock = 0 agrees with the kernel. */
#ifdef _WIN32
        u_long off = 0;
        ioctlsocket(fd, FIONBIO, &off);
#else
        int fl = fcntl(fd, F_GETFL, 0);
        if (fl >= 0) fcntl(fd, F_SETFL, fl & ~O_NONBLOCK);
#endif
    }
    /* Disable Nagle, as the accept paths do. A client's exchanges are
     * small writes that wait for an answer — a TLS ClientHello then
     * Finished then the request, an HTTP request head then its body —
     * and with Nagle on, each write after the first waits for the ACK of
     * the one before, which the peer delays ~40 ms. tls-bench measured
     * it: 42 ms per new http-client connection, against 0.8 ms for
     * reqwest. */
    {
        int one = 1;
        setsockopt(fd, IPPROTO_TCP, TCP_NODELAY,
                   (const char*)&one, (socklen_t)sizeof(one));
    }
    h->fd       = fd;
    h->err_kind = NURL_NET_ERR_OK;
    return (long long)(uintptr_t)h;
}

long long nurl_tcp_connect(const char *host, long long port) {
    return nurl_tcp_connect_ms(host, port, 0);
}

/* nurl__fd_reclaim from inside an accept. The collection it runs may
 * drop values, and a destructor may stop this very listener, which waits
 * for the accepts in progress: step out of the count for it, and retry
 * only if the listener is still running. */
static int nurl__accept_reclaim(NurlTcp *l) {
    __atomic_sub_fetch(&l->accepting, 1, __ATOMIC_SEQ_CST);
    int r = nurl__fd_reclaim();
    __atomic_add_fetch(&l->accepting, 1, __ATOMIC_SEQ_CST);
    return r && !__atomic_load_n(&l->shutting_down, __ATOMIC_SEQ_CST);
}

/* What a failed accept(2) says. An accept loop reads an error as "the
 * listener was stopped" and ends, so an accept fails only when the listener
 * is stopped or broken:
 *   NURL_ACCEPT_NEXT  it was one connection's own (reset or refused while it
 *                     waited, its network gone): that connection is off the
 *                     queue, and the next accept is the next one's. Not
 *                     every one of these is: EPERM is a firewall's word on
 *                     one connection and a seccomp filter's on accept(2)
 *                     itself. So after NURL_ACCEPT_NEXT_MAX in a row the
 *                     accept waits as if it were full;
 *   NURL_ACCEPT_FULL  no descriptor or memory for the connection, which
 *                     stays in the queue until something is released;
 *   NURL_ACCEPT_WAIT  nothing to accept (a sibling was faster);
 *   NURL_ACCEPT_FAIL  the listener itself. */
enum { NURL_ACCEPT_FAIL, NURL_ACCEPT_NEXT, NURL_ACCEPT_FULL, NURL_ACCEPT_WAIT };
#define NURL_ACCEPT_NEXT_MAX 64

static int nurl__accept_errno_verdict(int e) {
    switch (e) {
#ifdef _WIN32
    case WSAEWOULDBLOCK:  return NURL_ACCEPT_WAIT;
    case WSAECONNRESET:
    case WSAEINTR:        return NURL_ACCEPT_NEXT;
    case WSAEMFILE:
    case WSAENOBUFS:      return NURL_ACCEPT_FULL;
#else
    case EAGAIN:
#  if defined(EWOULDBLOCK) && EWOULDBLOCK != EAGAIN
    case EWOULDBLOCK:
#  endif
                          return NURL_ACCEPT_WAIT;
    /* accept(2): Linux passes on what is pending on the new socket. */
    case EINTR:
    case ECONNABORTED:
    case ECONNRESET:
    case ETIMEDOUT:
    case EPERM:
    case EPROTO:
    case ENOPROTOOPT:
    case ENETDOWN:
    case ENETUNREACH:
    case EHOSTDOWN:
    case EHOSTUNREACH:
#  ifdef ENONET
    case ENONET:
#  endif
                          return NURL_ACCEPT_NEXT;
    case EMFILE:
    case ENFILE:
    case ENOBUFS:
    case ENOMEM:          return NURL_ACCEPT_FULL;
#endif
    default:              return NURL_ACCEPT_FAIL;
    }
}

/* The verdict on `e`; `passed` counts the connections passed over in a row. */
static int nurl__accept_verdict(int e, int *passed) {
    int v = nurl__accept_errno_verdict(e);
    if (v != NURL_ACCEPT_NEXT) return v;
    if (++*passed <= NURL_ACCEPT_NEXT_MAX) return v;
    *passed = 0;
    return NURL_ACCEPT_FULL;
}

/* The blocking path's wait while the process is full: a moment, or the
 * listener's stop. */
#define NURL_ACCEPT_FULL_MS 50
long long nurl_sleep_blocking_ms(long long ms);
static void nurl__accept_wait_full(NurlTcp *l) {
    if (l->wake_rfd != NURL_INVALID_SOCK) {
        nurl_pollfd_t p;
        p.fd = l->wake_rfd; p.events = POLLIN; p.revents = 0;
        (void)nurl__poll(&p, 1, NURL_ACCEPT_FULL_MS);
        return;
    }
    nurl_sleep_blocking_ms(NURL_ACCEPT_FULL_MS);
}

static void nurl__tcp_accept_on(NurlTcp *l, NurlTcp *c);
static void nurl__reactor_accept_done(int err);

long long nurl_tcp_accept(long long listener) {
    NurlTcp *l = (NurlTcp*)(uintptr_t)listener;
    NurlTcp *c = nurl__tcp_new_handle(NURL_TCP_KIND_CONN);
    if (!c) return 0;
    if (!l || l->kind != NURL_TCP_KIND_LISTENER) {
        c->err_kind = NURL_NET_ERR_ACCEPT;
        return (long long)(uintptr_t)c;
    }
    /* Counted in before the fd is read: a stop closes it only once no
     * accept is in progress (nurl__tcp_listener_stop). */
    __atomic_add_fetch(&l->accepting, 1, __ATOMIC_SEQ_CST);
    if (__atomic_load_n(&l->shutting_down, __ATOMIC_SEQ_CST) || l->fd == NURL_INVALID_SOCK)
        c->err_kind = NURL_NET_ERR_ACCEPT;
    else
        nurl__tcp_accept_on(l, c);
    __atomic_sub_fetch(&l->accepting, 1, __ATOMIC_SEQ_CST);
    /* (Full: it takes the connection later, once a descriptor is free.) */
    if (c->err_kind != NURL_NET_ERR_ACCEPT_FULL) nurl__reactor_accept_done(c->err_kind);
    return (long long)(uintptr_t)c;
}

static void nurl__tcp_accept_on(NurlTcp *l, NurlTcp *c) {
    struct sockaddr_in peer;
#ifdef _WIN32
    int peerlen = (int)sizeof(peer);
#else
    socklen_t peerlen = (socklen_t)sizeof(peer);
#endif
    memset(&peer, 0, sizeof(peer));
    nurl_sockfd_t fd = NURL_INVALID_SOCK;
    int passed = 0;
#ifdef _WIN32
    /* The POSIX shape below, in Winsock's words. The fiber path does ONE
     * accept on the non-blocking listener and leaves WSAEWOULDBLOCK to its
     * caller (tcp_accept_async parks on the reactor); a Winsock accept
     * hands the listener's non-blocking mode to the new socket, which the
     * memo records. The blocking path polls {fd, wake_rfd} like POSIX:
     * closesocket from another thread does wake a blocked accept, but it
     * frees the handle number for reuse while that accept may still be
     * entering — the wake channel stops it without touching the fd. */
    if (NURL_NONBLOCK(l)) {
        for (;;) {
            fd = accept(l->fd, (struct sockaddr*)&peer, &peerlen);
            if (fd == NURL_INVALID_SOCK && nurl__accept_reclaim(l)) fd = accept(l->fd, (struct sockaddr*)&peer, &peerlen);
            if (fd != NURL_INVALID_SOCK) break;
            int e = WSAGetLastError(), v = nurl__accept_verdict(e, &passed);
            if (v == NURL_ACCEPT_NEXT) continue;
            c->err_kind = v == NURL_ACCEPT_FULL ? NURL_NET_ERR_ACCEPT_FULL
                                                : nurl__net_map_wsa(e, NURL_NET_ERR_ACCEPT);
            return;
        }
        c->fd       = fd;
        c->err_kind = NURL_NET_ERR_OK;
        c->peer     = nurl__net_format_peer(&peer);
        {
            int one = 1;
            setsockopt(c->fd, IPPROTO_TCP, TCP_NODELAY, (const char*)&one, (int)sizeof(one));
        }
        c->nonblock = 1;
        return;
    }
    for (;;) {
        if (__atomic_load_n(&l->shutting_down, __ATOMIC_SEQ_CST)) {
            c->err_kind = NURL_NET_ERR_ACCEPT;
            return;
        }
        if (l->wake_rfd != NURL_INVALID_SOCK) {
            nurl_pollfd_t pfds[2];
            pfds[0].fd = l->fd;       pfds[0].events = POLLIN; pfds[0].revents = 0;
            pfds[1].fd = l->wake_rfd; pfds[1].events = POLLIN; pfds[1].revents = 0;
            if (nurl__poll(pfds, 2, -1) < 0) {
                c->err_kind = nurl__net_map_wsa(WSAGetLastError(), NURL_NET_ERR_ACCEPT);
                return;
            }
            if (__atomic_load_n(&l->shutting_down, __ATOMIC_SEQ_CST) ||
                (pfds[1].revents & (POLLIN | POLLHUP | POLLERR))) {
                c->err_kind = NURL_NET_ERR_ACCEPT;
                return;
            }
            if (!(pfds[0].revents & (POLLIN | POLLHUP | POLLERR))) continue;
        }
        fd = accept(l->fd, (struct sockaddr*)&peer, &peerlen);
        if (fd == NURL_INVALID_SOCK && nurl__accept_reclaim(l)) fd = accept(l->fd, (struct sockaddr*)&peer, &peerlen);
        if (fd == NURL_INVALID_SOCK) {
            int we = WSAGetLastError(), v = nurl__accept_verdict(we, &passed);
            if (v == NURL_ACCEPT_FULL) nurl__accept_wait_full(l);
            if (v != NURL_ACCEPT_FAIL) continue;
            c->err_kind = nurl__net_map_wsa(we, NURL_NET_ERR_ACCEPT);
            return;
        }
        break;
    }
#else
    if (NURL_NONBLOCK(l)) {
        /* Fiber/reactor accept path: ONE non-blocking accept; the caller
         * (tcp_accept_async) parks on the reactor for EAGAIN. Must not
         * enter the blocking poll loop below.
         *
         * The connection comes back NON-BLOCKING here, and the handle's
         * memo says so: every consumer of a reactor-accepted connection
         * is an async wrapper (tcp_read_chunk_async, tcp_write_all_async,
         * the TLS record layer on a fiber) that asks for O_NONBLOCK before
         * its first read or write anyway, and with the memo already set
         * that ask is free. Accepting blocking and flipping later cost
         * three fcntl(2) per connection — the F_GETFL of the normalise
         * block below plus the GET+SET of the first async wrapper — a
         * third of everything the server asked the kernel for under
         * connection churn (strace -c: 6007 fcntl / 2000 connections).
         * accept4 with SOCK_NONBLOCK folds it into the accept itself;
         * where accept4 does not exist (macOS) the flag is set once,
         * still ahead of the memo. */
        for (;;) {
#  if defined(SOCK_NONBLOCK) && defined(SOCK_CLOEXEC)
            fd = accept4(l->fd, (struct sockaddr*)&peer, &peerlen,
                         SOCK_NONBLOCK | SOCK_CLOEXEC);
            if (fd == NURL_INVALID_SOCK && nurl__accept_reclaim(l))
                fd = accept4(l->fd, (struct sockaddr*)&peer, &peerlen, SOCK_NONBLOCK | SOCK_CLOEXEC);
#  else
            fd = accept(l->fd, (struct sockaddr*)&peer, &peerlen);
            if (fd == NURL_INVALID_SOCK && nurl__accept_reclaim(l)) fd = accept(l->fd, (struct sockaddr*)&peer, &peerlen);
            if (fd != NURL_INVALID_SOCK) {
                int fl = fcntl(fd, F_GETFL, 0);
                if (fl >= 0 && !(fl & O_NONBLOCK)) fcntl(fd, F_SETFL, fl | O_NONBLOCK);
            }
#  endif
            if (fd != NURL_INVALID_SOCK) break;
            int e = errno, v = nurl__accept_verdict(e, &passed);
            if (v == NURL_ACCEPT_NEXT) continue;
            c->err_kind = v == NURL_ACCEPT_FULL ? NURL_NET_ERR_ACCEPT_FULL
                                                : nurl__net_map_errno(e, NURL_NET_ERR_ACCEPT);
            return;
        }
        c->fd       = fd;
        c->err_kind = NURL_NET_ERR_OK;
        c->peer     = nurl__net_format_peer(&peer);
        {
            int one = 1;
            setsockopt(c->fd, IPPROTO_TCP, TCP_NODELAY,
                       (const char*)&one, (socklen_t)sizeof(one));
        }
        c->nonblock = 1;
        return;
    } else
    /* Blocking accept (single-threaded + server_run_pool). If this listener
     * has no wakeup pipe (pipe() failed at listen) the loop's poll is
     * skipped and we do a plain blocking accept. Otherwise poll
     * {fd, wake_rfd} so a cross-thread nurl_tcp_shutdown reliably unblocks
     * every worker. */
    for (;;) {
        if (__atomic_load_n(&l->shutting_down, __ATOMIC_SEQ_CST)) {
            c->err_kind = NURL_NET_ERR_ACCEPT;
            return;
        }
        if (l->wake_rfd != NURL_INVALID_SOCK) {
            struct pollfd pfds[2];
            pfds[0].fd = l->fd;       pfds[0].events = POLLIN; pfds[0].revents = 0;
            pfds[1].fd = l->wake_rfd; pfds[1].events = POLLIN; pfds[1].revents = 0;
            int pr = poll(pfds, 2, -1);
            if (pr < 0) {
                if (errno == EINTR) continue;
                c->err_kind = nurl__net_map_errno(errno, NURL_NET_ERR_ACCEPT);
                return;
            }
            /* Shutdown wins: the wake byte is never drained, so this stays
             * readable for every worker, not just the first to wake. */
            if (__atomic_load_n(&l->shutting_down, __ATOMIC_SEQ_CST) ||
                (pfds[1].revents & (POLLIN | POLLHUP | POLLERR))) {
                c->err_kind = NURL_NET_ERR_ACCEPT;
                return;
            }
            if (!(pfds[0].revents & (POLLIN | POLLHUP | POLLERR))) continue;
        }
        fd = accept(l->fd, (struct sockaddr*)&peer, &peerlen);
        if (fd == NURL_INVALID_SOCK && nurl__accept_reclaim(l)) fd = accept(l->fd, (struct sockaddr*)&peer, &peerlen);
        if (fd == NURL_INVALID_SOCK) {
            /* (A blocking listener without a wakeup pipe never reports
             * EAGAIN, so polling again cannot spin there.) */
            int e = errno, v = nurl__accept_verdict(e, &passed);
            if (v == NURL_ACCEPT_FULL) nurl__accept_wait_full(l);
            if (v != NURL_ACCEPT_FAIL) continue;
            c->err_kind = nurl__net_map_errno(e, NURL_NET_ERR_ACCEPT);
            return;
        }
        break;
    }
#endif
    c->fd       = fd;
    c->err_kind = NURL_NET_ERR_OK;
    c->peer     = nurl__net_format_peer(&peer);
    /* Disable Nagle for accepted connections. HTTP/2 servers send small
     * framing-level acknowledgements (SETTINGS-ACK, PING-ACK,
     * WINDOW_UPDATE) whose latency matters for interop suites (h2spec)
     * and for normal request/response patterns where peer is waiting
     * for these specifically. Without TCP_NODELAY, Nagle can pin a 9-
     * byte ACK frame for up to 40 ms behind the previous write. */
    {
        int one = 1;
        setsockopt(c->fd, IPPROTO_TCP, TCP_NODELAY,
                   (const char*)&one, (socklen_t)sizeof(one));
    }
#ifndef _WIN32
    /* Force the accepted socket BLOCKING, whatever the listener was.
     *
     * The listener is put in O_NONBLOCK above (the accept-wakeup pipe needs
     * it), and POSIX leaves it *unspecified* whether accept() hands that
     * flag to the new socket. Linux does not; the BSDs do. So on FreeBSD
     * every accepted connection came back non-blocking, and any caller
     * doing a plain blocking read got EAGAIN instead of data.
     *
     * net.nu's tcp_read_chunk survived that (it loops on EAGAIN), but
     * tls.nu's __fill deliberately issues one raw nurl_tcp_read — see its
     * comment — so the pure TLS server failed to read the ClientHello and
     * every handshake died with TlsRead. Normalising here means every
     * caller sees the Linux behaviour, which is what the whole net stack
     * was written against. A caller that wants non-blocking still asks for
     * it explicitly through nurl_tcp_set_nonblock. */
    {
        int fl = fcntl(c->fd, F_GETFL, 0);
        if (fl >= 0 && (fl & O_NONBLOCK)) fcntl(c->fd, F_SETFL, fl & ~O_NONBLOCK);
    }
    c->nonblock = 0;
#else
    /* Winsock always hands the listener's mode on, and the listener is
     * non-blocking whenever it has a wake channel (see nurl_tcp_listen):
     * the same normalisation, for the same callers. */
    {
        u_long off = 0;
        ioctlsocket(c->fd, FIONBIO, &off);
    }
    c->nonblock = 0;
#endif
}

/* ════════════════════════════════════════════════════════════════════
 * TLS transport: INERT STUBS (§8 P4 — libssl/libcrypto removed)
 *
 * ALL TLS — client and server, handshake + record layer + X.509 + the
 * crypto — is now PURE NURL: stdlib/std/tls.nu (client), tls_server.nu
 * (server), and the primitives in stdlib/std/{x25519,p256,chacha,aesgcm,
 * sha256,hkdf,ecdsa_p256,rsa,x509,...}.nu. net.nu drives them directly
 * over plain sockets (nurl_tcp_connect/read/write below) — see
 * tcp_connect_tls / tcp_starttls / tcp_listen_tls in net.nu.
 *
 * These nurl_tcp_*_tls* C functions are no longer reached by any .nu
 * code; the compiler's runtime-FFI prelude still emits `declare`s for a
 * few of them (listen_tls, listen_tls_alpn, alpn_selected,
 * peer_cert_subject), so they survive here as inert stubs that set
 * err_kind = TLS_CTX_INIT / return empty. The OpenSSL implementations
 * (dlopen vtable + SSL_* call sites) were deleted wholesale. The
 * doc-comments below still describe the old OpenSSL semantics for
 * historical context only — the bodies do nothing.
 * ════════════════════════════════════════════════════════════════════ */

long long nurl_tcp_listen_tls(const char *host, long long port,
                              long long backlog,
                              const char *cert_path, const char *key_path) {
    (void)host; (void)port; (void)backlog;
    (void)cert_path; (void)key_path;
    NurlTcp *h = nurl__tcp_new_handle(NURL_TCP_KIND_LISTENER);
    if (!h) return 0;
    h->err_kind = NURL_NET_ERR_TLS_CTX_INIT;
    return (long long)(uintptr_t)h;
}

/* Client-side TLS connect — plain connect + client handshake. Resulting
 * CONN handle carries ssl/ssl_ctx so read/write/close dispatch via
 * libssl. verify != 0 → peer-cert + hostname verification against the
 * system trust store; verify == 0 still encrypts but skips verification
 * (the MQTT `--insecure` choice). SNI is always sent. */
long long nurl_tcp_connect_tls(const char *host, long long port,
                               long long verify) {
    (void)host; (void)port; (void)verify;
    NurlTcp *h = nurl__tcp_new_handle(NURL_TCP_KIND_CONN);
    if (!h) return 0;
    h->err_kind = NURL_NET_ERR_TLS_CTX_INIT;
    return (long long)(uintptr_t)h;
}

/* In-place TLS upgrade of an already-connected plaintext CONN handle —
 * the STARTTLS pattern (SMTP RFC 3207, IMAP, POP3, XMPP, FTP). The
 * caller has dialed plaintext with nurl_tcp_connect, exchanged the
 * protocol's pre-TLS greeting (e.g. EHLO + STARTTLS, read the 220), and
 * now drives the client handshake over the SAME fd. On success the
 * handle becomes a TLS conn (read/write dispatch via libssl from here
 * on); on failure the fd is closed and err_kind is set, exactly like a
 * failed nurl_tcp_connect_tls. Returns the same handle (as i64) so the
 * caller re-reads err_kind. `host` drives SNI + (when verify) hostname
 * verification. A no-op error if the handle is already TLS. */
long long nurl_tcp_starttls(long long conn, const char *host,
                            long long verify) {
    NurlTcp *h = (NurlTcp*)(uintptr_t)conn;
    if (!h) return conn;
    (void)host; (void)verify;
    h->err_kind = NURL_NET_ERR_TLS_CTX_INIT;
    return conn;
}

/* Client-side TLS connect WITH ALPN (RFC 7301) — required to speak
 * HTTP/2 ("h2") to real-world servers, which only switch to h2 when the
 * client offers it via ALPN (RFC 9113 §3.3). Identical to
 * nurl_tcp_connect_tls plus an SSL_set_alpn_protos before the
 * handshake. `alpn_protocols` is a space-separated preference list in
 * the same "h2 http/1.1" form the listener API accepts; it's packed to
 * ALPN wire-format (length-prefixed) via nurl__alpn_pack. After the
 * handshake the negotiated protocol is read with nurl_tcp_alpn_selected.
 * Empty/NULL list ⇒ no ALPN sent (behaves like nurl_tcp_connect_tls). */
long long nurl_tcp_connect_tls_alpn(const char *host, long long port,
                                    long long verify,
                                    const char *alpn_protocols) {
    (void)host; (void)port; (void)verify; (void)alpn_protocols;
    NurlTcp *h = nurl__tcp_new_handle(NURL_TCP_KIND_CONN);
    if (!h) return 0;
    h->err_kind = NURL_NET_ERR_TLS_CTX_INIT;
    return (long long)(uintptr_t)h;
}

/* TLS listener + ALPN. alpn_protocols is a space-separated server-
 * preference list ("h2 http/1.1"). Clients that offer no listed
 * protocol still handshake (SSL_TLSEXT_ERR_NOACK) — server treats them
 * as the default (HTTP/1.1). */
long long nurl_tcp_listen_tls_alpn(const char *host, long long port,
                                   long long backlog,
                                   const char *cert_path, const char *key_path,
                                   const char *alpn_protocols) {
    (void)host; (void)port; (void)backlog;
    (void)cert_path; (void)key_path; (void)alpn_protocols;
    NurlTcp *h = nurl__tcp_new_handle(NURL_TCP_KIND_LISTENER);
    if (!h) return 0;
    h->err_kind = NURL_NET_ERR_TLS_CTX_INIT;
    return (long long)(uintptr_t)h;
}

/* Build SSL_CTX with cert+key. NULL + sets h->err_kind on failure. */

/* Register an SNI hostname → cert/key on a TLS listener. The default
 * ctx is used on no-SNI or no-match (RFC 6066 §3 fallback). Idempotent
 * re-adds replace the matching entry; existing conns stay valid because
 * SSL_CTX is refcounted. Returns 0 / NurlNetErr. */
long long nurl_tcp_tls_add_sni(long long handle, const char *hostname,
                               const char *cert_path, const char *key_path) {
    NurlTcp *h = (NurlTcp*)(uintptr_t)handle;
    if (!h) return NURL_NET_ERR_OTHER;
    (void)hostname; (void)cert_path; (void)key_path;
    h->err_kind = NURL_NET_ERR_TLS_CTX_INIT;
    return NURL_NET_ERR_TLS_CTX_INIT;
}

/* Live cert reload. hostname NULL/"" → swap the default ctx; otherwise
 * swap the matching SNI entry (fail if no match). Old SSL_CTX is freed
 * via SSL_CTX_free; refcounting keeps in-flight conns valid. */
long long nurl_tcp_tls_reload(long long handle, const char *hostname,
                              const char *cert_path, const char *key_path) {
    NurlTcp *h = (NurlTcp*)(uintptr_t)handle;
    if (!h) return NURL_NET_ERR_OTHER;
    (void)hostname; (void)cert_path; (void)key_path;
    h->err_kind = NURL_NET_ERR_TLS_CTX_INIT;
    return NURL_NET_ERR_TLS_CTX_INIT;
}

/* Require client-cert auth (mTLS). ca_bundle_path is a PEM file with
 * the trust roots. strict != 0 → mandatory (SSL_VERIFY_FAIL_IF_NO_PEER_CERT);
 * otherwise handshake completes unauth and the app decides via
 * nurl_tcp_peer_cert_subject. */
long long nurl_tcp_tls_require_client_cert(long long handle,
                                            const char *ca_bundle_path,
                                            long long strict) {
    NurlTcp *h = (NurlTcp*)(uintptr_t)handle;
    if (!h) return NURL_NET_ERR_OTHER;
    (void)ca_bundle_path; (void)strict;
    h->err_kind = NURL_NET_ERR_TLS_CTX_INIT;
    return NURL_NET_ERR_TLS_CTX_INIT;
}

/* Peer-cert subject DN (OpenSSL one-line). Owned NUL-terminated string;
 * "" when no peer cert or non-TLS. Caller frees via nurl_free. */
const char *nurl_tcp_peer_cert_subject(long long handle) {
    NurlTcp *h = (NurlTcp*)(uintptr_t)handle;
    if (!h) return strdup("");
    return strdup("");
}

/* Negotiated ALPN protocol ("h2" / "http/1.1" / ...). Owned string,
 * "" when ALPN wasn't negotiated. Caller frees via nurl_free. */
const char *nurl_tcp_alpn_selected(long long handle) {
    NurlTcp *h = (NurlTcp*)(uintptr_t)handle;
    if (!h) return strdup("");
    return strdup("");
}

/* What went wrong is asked for after the call (nurl_tcp_err_kind), by the
 * fiber or thread that made it, while another one may write to the same
 * connection: a caller is told of its own call, as errno is a thread's. */
void **nurl__locals_home(void);
static void nurl__tcp_rd_err(NurlTcp *h, long long kind) {
    void **by = __atomic_load_n(&h->wr_by, __ATOMIC_RELAXED);
    h->err_kind = kind;
    /* (only while it is this caller's: another may write meanwhile) */
    if (by && by == nurl__locals_home())
        __atomic_compare_exchange_n(&h->wr_by, &by, NULL, 0, __ATOMIC_RELAXED, __ATOMIC_RELAXED);
}
static void nurl__tcp_wr_err(NurlTcp *h, long long kind) {
    h->wr_err_kind = kind;
    __atomic_store_n(&h->wr_by, nurl__locals_home(), __ATOMIC_RELAXED);
}

#ifdef _WIN32
/* A receive that failed because nurl_tcp_conn_shutdown shut the read side
 * — WSAESHUTDOWN for one that started after it, WSAEINTR for one its
 * CancelIoEx ended — is the EOF a POSIX receive-side shutdown reads. */
static int nurl__win_read_shut_eof(NurlTcp *h, int we) {
    if (!h->read_shut || (we != WSAESHUTDOWN && we != WSAEINTR &&
                          we != WSA_OPERATION_ABORTED)) return 0;
    nurl__tcp_rd_err(h, NURL_NET_ERR_OK);
    return 1;
}
#endif

long long nurl_tcp_read(long long handle, const char *buf, long long n) {
    NurlTcp *h = (NurlTcp*)(uintptr_t)handle;
    if (!h) return -1;
    if (h->fd == NURL_INVALID_SOCK) {
        nurl__tcp_rd_err(h, NURL_NET_ERR_CLOSED);
        return -1;
    }
    if (n <= 0) return 0;
    if (!buf) {
        nurl__tcp_rd_err(h, NURL_NET_ERR_READ);
        return -1;
    }
    if (h->timeo_dirty && !NURL_NONBLOCK(h)) nurl__tcp_apply_timeo(h);
#ifdef _WIN32
    int rd = recv(h->fd, (char*)buf, (n > 0x40000000 ? 0x40000000 : (int)n), 0);
#else
    ssize_t rd;
    do {
        rd = recv(h->fd, (void*)buf, (size_t)n, 0);
    } while (rd < 0 && errno == EINTR);
#endif
    if (rd > 0) {
        nurl__tcp_rd_err(h, NURL_NET_ERR_OK);
        return (long long)rd;
    }
    if (rd == 0) return 0;   /* clean EOF — not an error */
#ifdef _WIN32
    int we = WSAGetLastError();
    if (nurl__win_read_shut_eof(h, we)) return 0;
    nurl__tcp_rd_err(h, nurl__net_map_wsa(we, NURL_NET_ERR_READ));
#else
    nurl__tcp_rd_err(h, nurl__net_map_errno(errno, NURL_NET_ERR_READ));
#endif
    return -1;
}

/* A write budget belongs to the operation, not to each syscall or TLS
 * record. Partial progress must never extend this absolute monotonic bound. */
extern long long nurl_monotonic_ns(void);

void nurl_tcp_set_write_deadline(long long handle, long long ns) {
    NurlTcp *h = (NurlTcp*)(uintptr_t)handle;
    if (!h) return;
    h->write_deadline_ns = ns > 0 ? ns : 0;
    /* Restore the configured idle timeout once a deadline remainder has
     * actually replaced it in the kernel (see sndtimeo_deadline). */
    if (h->sndtimeo_deadline) h->timeo_dirty = 1;
}

long long nurl_tcp_write_deadline(long long handle) {
    NurlTcp *h = (NurlTcp*)(uintptr_t)handle;
    return h ? h->write_deadline_ns : 0;
}

/* Reactor vocabulary: -1 unlimited, 0 expired, positive rounded-up ms.
 * The configured idle timeout may shorten a wait, but never extend a bound. */
long long nurl_tcp_write_wait_ms(long long handle) {
    NurlTcp *h = (NurlTcp*)(uintptr_t)handle;
    if (!h) return 0;
    long long ms = h->timeout_ms > 0 ? h->timeout_ms : -1;
    if (h->write_deadline_ns > 0) {
        long long now = nurl_monotonic_ns();
        if (now <= 0 || now >= h->write_deadline_ns) {
            nurl__tcp_wr_err(h, NURL_NET_ERR_TIMEOUT);
            return 0;
        }
        long long left = (h->write_deadline_ns - now - 1) / 1000000 + 1;
        if (ms < 0 || left < ms) ms = left;
    }
    return ms;
}

/* Check and configure before EVERY blocking syscall, including EINTR
 * retries. SO_SNDTIMEO never changes the independent read timeout. */
static int nurl__tcp_prepare_write(NurlTcp *h) {
    if (h->timeo_dirty && !NURL_NONBLOCK(h)) nurl__tcp_apply_timeo(h);
    long long ms = nurl_tcp_write_wait_ms((long long)(uintptr_t)h);
    if (ms == 0) return 0;
    if (h->write_deadline_ns == 0 || NURL_NONBLOCK(h)) return 1;
#ifdef _WIN32
    DWORD timeout = (DWORD)(ms > 2147483647 ? 2147483647 : ms);
    if (setsockopt(h->fd, SOL_SOCKET, SO_SNDTIMEO,
                   (const char*)&timeout, (int)sizeof(timeout)) != 0) {
        nurl__tcp_wr_err(h, nurl__net_map_wsa(WSAGetLastError(), NURL_NET_ERR_WRITE));
        return 0;
    }
#else
    struct timeval timeout;
    timeout.tv_sec = (time_t)(ms / 1000);
    timeout.tv_usec = (suseconds_t)((ms % 1000) * 1000);
    if (setsockopt(h->fd, SOL_SOCKET, SO_SNDTIMEO,
                   &timeout, (socklen_t)sizeof(timeout)) != 0) {
        nurl__tcp_wr_err(h, nurl__net_map_errno(errno, NURL_NET_ERR_WRITE));
        return 0;
    }
#endif
    h->sndtimeo_deadline = 1;
    return 1;
}

/* No repeated SO_SNDTIMEO windows. Return every byte already sent; a
 * caller continuing a short write rechecks the same absolute deadline. */
static long long nurl__tcp_short_send(NurlTcp *h, long long wn, long long total) {
    if (wn == 0) nurl__tcp_wr_err(h, NURL_NET_ERR_WRITE);
#ifdef _WIN32
    else nurl__tcp_wr_err(h, nurl__net_map_wsa(WSAGetLastError(), NURL_NET_ERR_WRITE));
#else
    else nurl__tcp_wr_err(h, nurl__net_map_errno(errno, NURL_NET_ERR_WRITE));
#endif
    return total > 0 ? total : -1;
}

/* One nonblocking attempt, preserving the connection's normal blocking
 * mode and read timeout. A caller retains its encoded bytes after EAGAIN. */
long long nurl_tcp_write_nowait(long long handle, const char *buf, long long n) {
    NurlTcp *h = (NurlTcp*)(uintptr_t)handle;
    if (!h) return -1;
    if (h->fd == NURL_INVALID_SOCK) { nurl__tcp_wr_err(h, NURL_NET_ERR_CLOSED); return -1; }
    if (n <= 0) return 0;
    if (!buf) { nurl__tcp_wr_err(h, NURL_NET_ERR_WRITE); return -1; }
    for (;;) {
        if (nurl_tcp_write_wait_ms(handle) == 0) return -1;
#ifdef _WIN32
        u_long on = 1, restore = NURL_NONBLOCK(h) ? 1 : 0;
        if (!restore && ioctlsocket(h->fd, FIONBIO, &on) != 0) {
            nurl__tcp_wr_err(h, NURL_NET_ERR_WRITE); return -1;
        }
        int wn = send(h->fd, buf, (int)(n > 0x40000000 ? 0x40000000 : n), 0);
        int saved = WSAGetLastError();
        if (!restore && ioctlsocket(h->fd, FIONBIO, &restore) != 0) {
            nurl__tcp_wr_err(h, NURL_NET_ERR_WRITE); return wn > 0 ? wn : -1;
        }
        WSASetLastError(saved);
        if (wn < 0 && saved == WSAEINTR) continue;
#else
        int flags = 0;
# ifdef MSG_NOSIGNAL
        flags |= MSG_NOSIGNAL;
# endif
        /* The socket's own O_NONBLOCK makes the attempt nonblocking when it
         * is set; otherwise MSG_DONTWAIT does, where send honours it.
         * Darwin's does NOT (macOS 15, xnu 11417): send and sendmsg with
         * MSG_DONTWAIT on a blocking TCP socket sleep until the send
         * buffer has room, though recv honours the flag. A fiber's "try"
         * write then held its worker in the kernel: on one worker nobody
         * polled again, so the peer fiber that would have drained the
         * buffer was never woken (net_full_duplex_fibers, tunnel_tcp,
         * AGORA-1236). There, and where the flag does not exist,
         * O_NONBLOCK is set for this one call. */
        int toggle = !NURL_NONBLOCK(h);
# if defined(MSG_DONTWAIT) && !defined(__APPLE__)
        if (toggle) flags |= MSG_DONTWAIT;
        toggle = 0;
# endif
        int original = 0;
        if (toggle) {
            original = fcntl(h->fd, F_GETFL, 0);
            if (original < 0 || fcntl(h->fd, F_SETFL, original | O_NONBLOCK) != 0) {
                nurl__tcp_wr_err(h, NURL_NET_ERR_WRITE); return -1;
            }
        }
        ssize_t wn = send(h->fd, buf, (size_t)n, flags);
        int saved = errno;
        if (toggle && fcntl(h->fd, F_SETFL, original) != 0) {
            nurl__tcp_wr_err(h, NURL_NET_ERR_WRITE); return wn > 0 ? wn : -1;
        }
        errno = saved;
        if (wn < 0 && saved == EINTR) continue;
#endif
        if (wn <= 0) return nurl__tcp_short_send(h, (long long)wn, 0);
        nurl__tcp_wr_err(h, NURL_NET_ERR_OK);
        return (long long)wn;
    }
}

/* One receive attempt; EAGAIN leaves partial TLS ciphertext in the
 * source-layer buffer instead of parking with an unsent output queue. */
long long nurl_tcp_read_nowait(long long handle, const char *buf, long long n) {
    NurlTcp *h = (NurlTcp*)(uintptr_t)handle;
    if (!h) return -1;
    if (h->fd == NURL_INVALID_SOCK) { nurl__tcp_rd_err(h, NURL_NET_ERR_CLOSED); return -1; }
    if (n <= 0) return 0;
    if (!buf) { nurl__tcp_rd_err(h, NURL_NET_ERR_READ); return -1; }
    for (;;) {
#ifdef _WIN32
        u_long on = 1, restore = NURL_NONBLOCK(h) ? 1 : 0;
        if (!restore && ioctlsocket(h->fd, FIONBIO, &on) != 0) { nurl__tcp_rd_err(h, NURL_NET_ERR_READ); return -1; }
        int got = recv(h->fd, (char*)buf, (int)(n > 0x40000000 ? 0x40000000 : n), 0);
        int saved = WSAGetLastError();
        if (!restore && ioctlsocket(h->fd, FIONBIO, &restore) != 0) { nurl__tcp_rd_err(h, NURL_NET_ERR_READ); return got > 0 ? got : -1; }
        WSASetLastError(saved);
        if (got < 0 && saved == WSAEINTR) continue;
#else
        int flags = 0;
# ifdef MSG_DONTWAIT
        flags = MSG_DONTWAIT;
# else
        int original = fcntl(h->fd, F_GETFL, 0);
        if (original < 0 || fcntl(h->fd, F_SETFL, original | O_NONBLOCK) != 0) { nurl__tcp_rd_err(h, NURL_NET_ERR_READ); return -1; }
# endif
        ssize_t got = recv(h->fd, (void*)buf, (size_t)n, flags);
        int saved = errno;
# ifndef MSG_DONTWAIT
        if (fcntl(h->fd, F_SETFL, original) != 0) { nurl__tcp_rd_err(h, NURL_NET_ERR_READ); return got > 0 ? got : -1; }
# endif
        errno = saved;
        if (got < 0 && saved == EINTR) continue;
#endif
        if (got >= 0) { nurl__tcp_rd_err(h, NURL_NET_ERR_OK); return (long long)got; }
#ifdef _WIN32
        if (nurl__win_read_shut_eof(h, saved)) return 0;
        nurl__tcp_rd_err(h, nurl__net_map_wsa(saved, NURL_NET_ERR_READ));
#else
        nurl__tcp_rd_err(h, nurl__net_map_errno(saved, NURL_NET_ERR_READ));
#endif
        return -1;
    }
}

#ifdef _WIN32
/* Guards each connection's rd_wake and read_shut together, so a wait that
 * starts as the read side is shut either sees the flag or has its signal
 * raised (nurl_tcp_wait_io / nurl_tcp_conn_shutdown). Taken once per wait
 * and once per shutdown. */
static pthread_mutex_t nurl__rd_wake_lock = PTHREAD_MUTEX_INITIALIZER;
#endif

/* Wait for either read (bit 1) or write (bit 2). EINTR does not restart
 * the timeout; a pending absolute write budget additionally bounds POLLOUT. */
long long nurl_tcp_wait_io(long long handle, long long events, long long ms) {
    NurlTcp *h = (NurlTcp*)(uintptr_t)handle;
    if (!h || h->fd == NURL_INVALID_SOCK || !(events & 3)) return -1;
#ifdef _WIN32
    /* A read-side shutdown is readable (the read returns EOF), as on
     * POSIX — but Winsock does not say so, so it is asked here and, for a
     * wait already under way, signalled through rd_wake. */
    if (events & 1) {
        pthread_mutex_lock(&nurl__rd_wake_lock);
        int shut = h->read_shut;
        if (!shut && h->rd_wake == NURL_INVALID_SOCK) {
            nurl_sockfd_t wr;
            if (nurl__signal_open(&h->rd_wake, &wr) != 0) h->rd_wake = NURL_INVALID_SOCK;
        }
        pthread_mutex_unlock(&nurl__rd_wake_lock);
        if (shut) return 1;
    }
#endif
    long long start = nurl_monotonic_ns();
    for (;;) {
        long long wait_ms = ms;
        if (ms > 0) {
            long long elapsed = (nurl_monotonic_ns() - start) / 1000000;
            if (elapsed >= ms) return 0;
            wait_ms = ms - elapsed;
        }
        if (events & 2) {
            long long remaining = nurl_tcp_write_wait_ms(handle);
            if (remaining == 0) return 0;
            if (remaining >= 0 && (wait_ms < 0 || remaining < wait_ms)) wait_ms = remaining;
        }
        int bounded = wait_ms < 0 ? -1 : (int)(wait_ms > 2147483647 ? 2147483647 : wait_ms);
#ifdef _WIN32
        nurl_pollfd_t fds[2];
        int nfds = 1;
        fds[0].fd = h->fd;
        fds[0].events = (short)(((events & 1) ? POLLIN : 0) | ((events & 2) ? POLLOUT : 0));
        fds[0].revents = 0;
        if ((events & 1) && h->rd_wake != NURL_INVALID_SOCK) {
            fds[1].fd = h->rd_wake;
            fds[1].events = POLLIN;
            fds[1].revents = 0;
            nfds = 2;
        }
        int ready = nurl__poll(fds, nfds, bounded);
        if (ready < 0 && WSAGetLastError() == WSAEINTR) continue;
        if (ready > 0 && nfds == 2 && fds[1].revents) return 1;   /* read side shut */
#else
        struct pollfd fd;
        fd.fd = h->fd;
        fd.events = (short)(((events & 1) ? POLLIN : 0) | ((events & 2) ? POLLOUT : 0));
        fd.revents = 0;
        int ready = poll(&fd, 1, bounded);
        if (ready < 0 && errno == EINTR) continue;
#endif
        return ready > 0 ? 1 : ready;
    }
}

long long nurl_tcp_write(long long handle, const char *buf, long long n) {
    NurlTcp *h = (NurlTcp*)(uintptr_t)handle;
    if (!h) return -1;
    if (h->fd == NURL_INVALID_SOCK) {
        nurl__tcp_wr_err(h, NURL_NET_ERR_CLOSED);
        return -1;
    }
    if (n <= 0) return 0;
    if (!buf) {
        nurl__tcp_wr_err(h, NURL_NET_ERR_WRITE);
        return -1;
    }
    long long total = 0;
    while (total < n) {
        if (!nurl__tcp_prepare_write(h)) return total > 0 ? total : -1;
        long long want = n - total;
#ifdef _WIN32
        int chunk = (int)(want > 0x40000000 ? 0x40000000 : want);
        int wn = send(h->fd, buf + total, chunk, 0);
#else
        ssize_t wn = send(h->fd, buf + total, (size_t)want,
#  ifdef MSG_NOSIGNAL
                      MSG_NOSIGNAL);
#  else
                      0);
#  endif
        if (wn < 0 && errno == EINTR) continue;
#endif
        if (wn <= 0) return nurl__tcp_short_send(h, (long long)wn, total);
        total += (long long)wn;
    }
    nurl__tcp_wr_err(h, NURL_NET_ERR_OK);
    return total;
}

/* Two-segment write: `head` then `body` leave through ONE sendmsg(2) /
 * WSASend call, so a response head and its body do not have to be
 * concatenated into a single buffer first. That concat was the HTTP
 * server's second full copy of every response body (the first being
 * response_set_body_*) — at 1 MB per response it was ~half the CPU
 * gap to hyper, which writes its body slice by reference.
 *
 * Contract is nurl_tcp_write's, over the logical concatenation
 * head‖body: returns the number of bytes written across BOTH segments
 * (head first), which may be short; -1 with err_kind set when nothing
 * was written. Either segment may be empty — with one empty segment
 * this is exactly nurl_tcp_write (same send() call), so a caller that
 * always goes through this entry point pays nothing for the generality. */
long long nurl_tcp_write2(long long handle, const char *b1, long long n1,
                          const char *b2, long long n2) {
    NurlTcp *h = (NurlTcp*)(uintptr_t)handle;
    if (!h) return -1;
    if (n1 < 0) n1 = 0;
    if (n2 < 0) n2 = 0;
    if (n1 == 0) return nurl_tcp_write(handle, b2, n2);
    if (n2 == 0) return nurl_tcp_write(handle, b1, n1);
    if (h->fd == NURL_INVALID_SOCK) {
        nurl__tcp_wr_err(h, NURL_NET_ERR_CLOSED);
        return -1;
    }
    if (!b1 || !b2) {
        nurl__tcp_wr_err(h, NURL_NET_ERR_WRITE);
        return -1;
    }
    long long n = n1 + n2;
    long long total = 0;
    while (total < n) {
        if (!nurl__tcp_prepare_write(h)) return total > 0 ? total : -1;
        /* Re-point the vector at whatever is still unsent. */
#ifdef _WIN32
        WSABUF bufs[2];
        DWORD cnt = 0, sent = 0;
        if (total < n1) {
            long long r1 = n1 - total;
            bufs[cnt].buf = (char*)b1 + total;
            bufs[cnt].len = (ULONG)(r1 > 0x40000000 ? 0x40000000 : r1);
            cnt++;
            bufs[cnt].buf = (char*)b2;
            bufs[cnt].len = (ULONG)(n2 > 0x40000000 ? 0x40000000 : n2);
            cnt++;
        } else {
            long long r2 = n - total;
            bufs[cnt].buf = (char*)b2 + (total - n1);
            bufs[cnt].len = (ULONG)(r2 > 0x40000000 ? 0x40000000 : r2);
            cnt++;
        }
        long long wn = WSASend(h->fd, bufs, cnt, &sent, 0, NULL, NULL) == 0
                     ? (long long)sent : -1;
#else
        struct iovec iov[2];
        int cnt = 0;
        if (total < n1) {
            iov[cnt].iov_base = (void*)(b1 + total);
            iov[cnt].iov_len  = (size_t)(n1 - total);
            cnt++;
            iov[cnt].iov_base = (void*)b2;
            iov[cnt].iov_len  = (size_t)n2;
            cnt++;
        } else {
            iov[cnt].iov_base = (void*)(b2 + (total - n1));
            iov[cnt].iov_len  = (size_t)(n - total);
            cnt++;
        }
        struct msghdr msg;
        memset(&msg, 0, sizeof msg);
        msg.msg_iov    = iov;
        msg.msg_iovlen = cnt;
        ssize_t wn = sendmsg(h->fd, &msg,
#  ifdef MSG_NOSIGNAL
                         MSG_NOSIGNAL);
#  else
                         0);
#  endif
        if (wn < 0 && errno == EINTR) continue;
#endif
        if (wn <= 0) return nurl__tcp_short_send(h, (long long)wn, total);
        total += (long long)wn;
    }
    nurl__tcp_wr_err(h, NURL_NET_ERR_OK);
    return total;
}

/* ── kTLS: TLS 1.3 record protection handed to the kernel ──────────
 * std/tls.nu runs the handshake itself, then (opt-in) gives each
 * direction's traffic key to the socket: setsockopt(TCP_ULP, "tls") once,
 * then SOL_TLS / TLS_TX or TLS_RX with the TLS 1.3 crypto_info. From then
 * on application data is plain write()/recv() on the socket and the
 * kernel seals and opens the records (sendfile included); a record of
 * another content type goes out with a TLS_SET_RECORD_TYPE cmsg and
 * comes in with TLS_GET_RECORD_TYPE (docs.kernel.org/networking/tls.html).
 *
 * KeyUpdate needs the kernel to take a new key in a direction that is
 * already installed: Linux 6.14 and later (RX pauses with EKEYEXPIRED
 * after the KeyUpdate record until the new key is set). Older kernels
 * are refused here, so the connection keeps its userspace record layer
 * instead of failing on its first KeyUpdate. */
#if defined(__linux__)
#include <linux/tls.h>
#include <sys/utsname.h>
#ifndef TCP_ULP
#define TCP_ULP 31
#endif
#ifndef SOL_TLS
#define SOL_TLS 282
#endif

/* 1 when this kernel can rekey an installed direction (>= 6.14). */
long long nurl_ktls_supported(void) {
    static int cached = -1;             /* asked by several handshakes at once */
    int ok = __atomic_load_n(&cached, __ATOMIC_RELAXED);
    if (ok >= 0) return ok;
    struct utsname u;
    ok = 0;
    if (uname(&u) == 0) {
        int maj = 0, min = 0;
        if (sscanf(u.release, "%d.%d", &maj, &min) == 2)
            ok = maj > 6 || (maj == 6 && min >= 14);
    }
    __atomic_store_n(&cached, ok, __ATOMIC_RELAXED);
    return ok;
}

/* Install one direction: dir 1 = TX (records this end writes), 2 = RX.
 * cipher 1 = AES-128-GCM (16-byte key), 0 = ChaCha20-Poly1305 (32);
 * iv = the 12-byte static iv; seq = the next record's sequence number.
 * The first call attaches the "tls" ULP. 0 on success, -1 when the kernel
 * lacks the ULP (module not loaded and not loadable unprivileged) or the
 * cipher — the caller keeps its userspace record layer then. */
long long nurl_ktls_set(long long handle, long long dir, long long cipher,
                        const char *key, const char *iv, long long seq) {
    NurlTcp *h = (NurlTcp*)(uintptr_t)handle;
    if (!h || h->fd == NURL_INVALID_SOCK || !key || !iv) return -1;
    if (dir != 1 && dir != 2) return -1;
    if (!nurl_ktls_supported()) return -1;
    if (setsockopt(h->fd, SOL_TCP, TCP_ULP, "tls", 3) != 0 && errno != EEXIST)
        return -1;
    unsigned char rec_seq[8];
    for (int i = 0; i < 8; i++) rec_seq[i] = (unsigned char)((unsigned long long)seq >> (56 - 8 * i));
    int opt = dir == 1 ? TLS_TX : TLS_RX;
    int rc;
    if (cipher == 1) {
        struct tls12_crypto_info_aes_gcm_128 ci;
        memset(&ci, 0, sizeof ci);
        ci.info.version = TLS_1_3_VERSION;
        ci.info.cipher_type = TLS_CIPHER_AES_GCM_128;
        memcpy(ci.salt, iv, TLS_CIPHER_AES_GCM_128_SALT_SIZE);
        memcpy(ci.iv, iv + TLS_CIPHER_AES_GCM_128_SALT_SIZE, TLS_CIPHER_AES_GCM_128_IV_SIZE);
        memcpy(ci.key, key, TLS_CIPHER_AES_GCM_128_KEY_SIZE);
        memcpy(ci.rec_seq, rec_seq, 8);
        rc = setsockopt(h->fd, SOL_TLS, opt, &ci, sizeof ci);
        explicit_bzero(&ci, sizeof ci);
    } else if (cipher == 0) {
        struct tls12_crypto_info_chacha20_poly1305 ci;
        memset(&ci, 0, sizeof ci);
        ci.info.version = TLS_1_3_VERSION;
        ci.info.cipher_type = TLS_CIPHER_CHACHA20_POLY1305;
        memcpy(ci.iv, iv, TLS_CIPHER_CHACHA20_POLY1305_IV_SIZE);
        memcpy(ci.key, key, TLS_CIPHER_CHACHA20_POLY1305_KEY_SIZE);
        memcpy(ci.rec_seq, rec_seq, 8);
        rc = setsockopt(h->fd, SOL_TLS, opt, &ci, sizeof ci);
        explicit_bzero(&ci, sizeof ci);
    } else {
        return -1;
    }
    if (rc != 0) return -1;
    /* A kTLS socket flushes pending records outside the call that queued
     * them — in close(), say, after the peer has gone — with that call's
     * flags, which for sendfile carry no MSG_NOSIGNAL: the SIGPIPE it
     * raises then lands where no call can mask it, and its default action
     * ends the process. A process that hands TLS to the kernel therefore
     * ignores SIGPIPE (write errors come back as EPIPE, as on every
     * socket write here) — unless the program installed its own handler.
     * (Two handshakes at once may both do it.) */
    static int sigpipe_set = 0;
    if (!__atomic_load_n(&sigpipe_set, __ATOMIC_ACQUIRE)) {
        struct sigaction sa;
        if (sigaction(SIGPIPE, NULL, &sa) == 0 && sa.sa_handler == SIG_DFL) {
            sa.sa_handler = SIG_IGN;
            (void)sigaction(SIGPIPE, &sa, NULL);
        }
        __atomic_store_n(&sigpipe_set, 1, __ATOMIC_RELEASE);
    }
    if (dir == 2) {
        /* TLS 1.3 records from a peer that does not pad decrypt straight
         * into the reader's buffer; a padded one is re-read, not lost. */
        int one = 1;
        (void)setsockopt(h->fd, SOL_TLS, TLS_RX_EXPECT_NO_PAD, &one, sizeof one);
    }
    return 0;
}

/* One record of content type `rtype` (an alert, a post-handshake
 * message) through kTLS TX: sendmsg with a TLS_SET_RECORD_TYPE cmsg. The
 * bytes sent, or -1 with err_kind set (EAGAIN → would-block). */
long long nurl_ktls_send(long long handle, long long rtype, const char *buf, long long n) {
    NurlTcp *h = (NurlTcp*)(uintptr_t)handle;
    if (!h) return -1;
    if (h->fd == NURL_INVALID_SOCK) { nurl__tcp_wr_err(h, NURL_NET_ERR_CLOSED); return -1; }
    if (n < 0 || (n > 0 && !buf)) { nurl__tcp_wr_err(h, NURL_NET_ERR_WRITE); return -1; }
    char cbuf[CMSG_SPACE(sizeof(unsigned char))];
    memset(cbuf, 0, sizeof cbuf);
    struct iovec iov;
    iov.iov_base = (void*)buf;
    iov.iov_len  = (size_t)n;
    struct msghdr msg;
    memset(&msg, 0, sizeof msg);
    msg.msg_iov = &iov;
    msg.msg_iovlen = 1;
    msg.msg_control = cbuf;
    msg.msg_controllen = sizeof cbuf;
    struct cmsghdr *cm = CMSG_FIRSTHDR(&msg);
    cm->cmsg_level = SOL_TLS;
    cm->cmsg_type  = TLS_SET_RECORD_TYPE;
    cm->cmsg_len   = CMSG_LEN(sizeof(unsigned char));
    *CMSG_DATA(cm) = (unsigned char)rtype;
    ssize_t wn;
    do {
        wn = sendmsg(h->fd, &msg,
#  ifdef MSG_NOSIGNAL
                     MSG_NOSIGNAL);
#  else
                     0);
#  endif
    } while (wn < 0 && errno == EINTR);
    if (wn < 0) { nurl__tcp_wr_err(h, nurl__net_map_errno(errno, NURL_NET_ERR_WRITE)); return -1; }
    nurl__tcp_wr_err(h, NURL_NET_ERR_OK);
    return (long long)wn;
}

/* Read through kTLS RX: up to `n` plaintext bytes of ONE content type
 * (the kernel never merges records of different types into one read);
 * the type is nurl_ktls_rtype's afterwards. `nowait` makes this one
 * call non-blocking whatever the socket's mode. 0 at EOF, -1 with
 * err_kind set (EAGAIN → would-block). */
long long nurl_ktls_recv(long long handle, const char *buf, long long n, long long nowait) {
    NurlTcp *h = (NurlTcp*)(uintptr_t)handle;
    if (!h) return -1;
    if (h->fd == NURL_INVALID_SOCK) { nurl__tcp_rd_err(h, NURL_NET_ERR_CLOSED); return -1; }
    if (n <= 0) return 0;
    if (!buf) { nurl__tcp_rd_err(h, NURL_NET_ERR_READ); return -1; }
    if (h->timeo_dirty && !NURL_NONBLOCK(h)) nurl__tcp_apply_timeo(h);
    char cbuf[CMSG_SPACE(sizeof(unsigned char))];
    struct iovec iov;
    iov.iov_base = (void*)buf;
    iov.iov_len  = (size_t)n;
    struct msghdr msg;
    memset(&msg, 0, sizeof msg);
    msg.msg_iov = &iov;
    msg.msg_iovlen = 1;
    msg.msg_control = cbuf;
    msg.msg_controllen = sizeof cbuf;
    ssize_t rd;
    do {
        rd = recvmsg(h->fd, &msg, nowait ? MSG_DONTWAIT : 0);
    } while (rd < 0 && errno == EINTR);
    if (rd < 0) { nurl__tcp_rd_err(h, nurl__net_map_errno(errno, NURL_NET_ERR_READ)); return -1; }
    h->ktls_rtype = 23;
    for (struct cmsghdr *cm = CMSG_FIRSTHDR(&msg); cm; cm = CMSG_NXTHDR(&msg, cm))
        if (cm->cmsg_level == SOL_TLS && cm->cmsg_type == TLS_GET_RECORD_TYPE)
            h->ktls_rtype = *CMSG_DATA(cm);
    nurl__tcp_rd_err(h, NURL_NET_ERR_OK);
    return (long long)rd;
}
#else
long long nurl_ktls_supported(void) { return 0; }
long long nurl_ktls_set(long long handle, long long dir, long long cipher,
                        const char *key, const char *iv, long long seq) {
    (void)handle; (void)dir; (void)cipher; (void)key; (void)iv; (void)seq; return -1;
}
long long nurl_ktls_send(long long handle, long long rtype, const char *buf, long long n) {
    (void)handle; (void)rtype; (void)buf; (void)n; return -1;
}
long long nurl_ktls_recv(long long handle, const char *buf, long long n, long long nowait) {
    (void)handle; (void)buf; (void)n; (void)nowait; return -1;
}
#endif

/* Up to `n` bytes of file descriptor `fd` from offset `off` to the
 * connection, copied by the kernel from the page cache (sendfile(2)) —
 * on a kTLS socket the kernel seals the records as it sends. One call,
 * as far as the socket takes: the bytes sent (0 at the end of the
 * file), -1 with err_kind set (EAGAIN → would-block), or -2 where this
 * platform or this file cannot be sent this way — the caller reads and
 * writes instead. */
#if defined(__linux__)
#include <sys/sendfile.h>
long long nurl_tcp_sendfile(long long handle, long long fd, long long off, long long n) {
    NurlTcp *h = (NurlTcp*)(uintptr_t)handle;
    if (!h) return -1;
    if (h->fd == NURL_INVALID_SOCK) { nurl__tcp_wr_err(h, NURL_NET_ERR_CLOSED); return -1; }
    if (n <= 0) return 0;
    if (!nurl__tcp_prepare_write(h)) return -1;
    off_t o = (off_t)off;
    ssize_t wn;
    /* sendfile has no MSG_NOSIGNAL: a peer that has gone raises SIGPIPE,
     * whose default action ends the process — every other write here
     * passes MSG_NOSIGNAL. Block it for the call, and consume one the
     * call raised (only if none was pending before, so another cause's
     * signal is left alone). */
    sigset_t pipe_set, old_mask, pending;
    sigemptyset(&pipe_set);
    sigaddset(&pipe_set, SIGPIPE);
    pthread_sigmask(SIG_BLOCK, &pipe_set, &old_mask);
    sigemptyset(&pending);
    sigpending(&pending);
    int had_pipe = sigismember(&pending, SIGPIPE);
    do {
        wn = sendfile(h->fd, (int)fd, &o, (size_t)(n > 0x7ffff000 ? 0x7ffff000 : n));
    } while (wn < 0 && errno == EINTR);
    int saved = errno;
    /* Whatever the return: on a kTLS socket the signal can be raised by
     * a call that still reports bytes sent. */
    if (!had_pipe) {
        sigemptyset(&pending);
        sigpending(&pending);
        if (sigismember(&pending, SIGPIPE)) {
            struct timespec zero = { 0, 0 };
            while (sigtimedwait(&pipe_set, NULL, &zero) < 0 && errno == EINTR) {}
        }
    }
    pthread_sigmask(SIG_SETMASK, &old_mask, NULL);
    errno = saved;
    if (wn < 0) {
        if (errno == EINVAL || errno == ENOSYS || errno == EOPNOTSUPP) return -2;
        nurl__tcp_wr_err(h, nurl__net_map_errno(errno, NURL_NET_ERR_WRITE));
        return -1;
    }
    nurl__tcp_wr_err(h, NURL_NET_ERR_OK);
    return (long long)wn;
}
#else
long long nurl_tcp_sendfile(long long handle, long long fd, long long off, long long n) {
    (void)handle; (void)fd; (void)off; (void)n; return -2;
}
#endif

/* The content type of the record nurl_ktls_recv last read. */
long long nurl_ktls_rtype(long long handle) {
    NurlTcp *h = (NurlTcp*)(uintptr_t)handle;
    return h ? h->ktls_rtype : 0;
}

/* Async-runtime hooks — expose fd for reactor registration; toggle
 * O_NONBLOCK. Blocking accept/read/write keep working (NURL async
 * wrappers loop on the kernel's EAGAIN). */
long long nurl_tcp_get_fd(long long handle) {
    NurlTcp *h = (NurlTcp*)(uintptr_t)handle;
    if (!h) return -1;
    return (long long)__atomic_load_n(&h->fd, __ATOMIC_RELAXED);
}

/* May the caller use h->fd? On a listener another thread may be stopping,
 * counted in as an accept is, so that the descriptor is not closed (and its
 * number given to somebody else) before nurl__tcp_fd_done. */
static int nurl__tcp_fd_use(NurlTcp *h) {
    if (h->kind != NURL_TCP_KIND_LISTENER) return h->fd != NURL_INVALID_SOCK;
    __atomic_add_fetch(&h->accepting, 1, __ATOMIC_SEQ_CST);
    if (!__atomic_load_n(&h->shutting_down, __ATOMIC_SEQ_CST) && h->fd != NURL_INVALID_SOCK) return 1;
    __atomic_sub_fetch(&h->accepting, 1, __ATOMIC_SEQ_CST);
    return 0;
}

static void nurl__tcp_fd_done(NurlTcp *h) {
    if (h->kind == NURL_TCP_KIND_LISTENER) __atomic_sub_fetch(&h->accepting, 1, __ATOMIC_SEQ_CST);
}

void nurl_tcp_set_nonblock(long long handle, long long on) {
    NurlTcp *h = (NurlTcp*)(uintptr_t)handle;
    if (!h) return;
    /* Memoized on h->nonblock — every mutation of the fd's O_NONBLOCK
     * goes through here (or through the accept path, which normalises
     * the flag AND the cache together), so a matching cache means the
     * kernel flag already agrees. The async net wrappers call this at
     * the top of EVERY read/write; without the memo that was 2 fcntl
     * syscalls per operation = 4 per HTTP request, 46% of the async
     * server's syscall time. */
    if (NURL_NONBLOCK(h) == (on ? 1 : 0)) return;
    if (!nurl__tcp_fd_use(h)) return;
    int set = 1;
#if defined(_WIN32)
    u_long mode = on ? 1 : 0;
    ioctlsocket(h->fd, FIONBIO, &mode);
#else
    int fl = fcntl(h->fd, F_GETFL, 0);
    if (fl < 0) set = 0;
    else        fcntl(h->fd, F_SETFL, on ? fl | O_NONBLOCK : fl & ~O_NONBLOCK);
#endif
    if (set) __atomic_store_n(&h->nonblock, on ? 1 : 0, __ATOMIC_RELAXED);
    nurl__tcp_fd_done(h);
}

void nurl_tcp_conn_shutdown(long long handle, long long both);

/* Full teardown — the destructor reached when the last reference drops.
 * Conn closes run this immediately (refcount 1 → 0); listeners that an
 * async accept fiber still references defer it until that fiber's ref is
 * released (see nurl_tcp_close / nurl_tcp_ref). */
static void nurl__tcp_destroy(NurlTcp *h) {
    if (h->fd != NURL_INVALID_SOCK) {
#ifdef _WIN32
        if (h->rd_wake != NURL_INVALID_SOCK) {
            nurl__signal_close(h->rd_wake, h->rd_wake);
            h->rd_wake = NURL_INVALID_SOCK;
        }
#endif
        nurl_close_sock(h->fd);
        h->fd = NURL_INVALID_SOCK;
    }
    nurl__signal_close(h->wake_rfd, h->wake_wfd);
    h->wake_rfd = h->wake_wfd = NURL_INVALID_SOCK;
    free(h->peer);
    free(h);
}

/* Take an extra reference so the handle survives past a concurrent
 * nurl_tcp_close. server_run_async uses this: a parked accept fiber holds
 * the listener while another thread may call server_stop. */
void nurl_tcp_ref(long long handle) {
    NurlTcp *h = (NurlTcp*)(uintptr_t)handle;
    if (!h) return;
    __atomic_fetch_add(&h->refcount, 1, __ATOMIC_SEQ_CST);
}

/* Drop a reference taken with nurl_tcp_ref; the last drop destroys. */
void nurl_tcp_unref(long long handle) {
    NurlTcp *h = (NurlTcp*)(uintptr_t)handle;
    if (!h) return;
    if (__atomic_sub_fetch(&h->refcount, 1, __ATOMIC_SEQ_CST) == 0)
        nurl__tcp_destroy(h);
}

/* Stop a listener: every accept in progress returns, every later one
 * fails, and the fd is closed — but never under an accept that may still
 * read it, which would then accept on a closed or a reused descriptor.
 * The struct stays: whatever still names it (the NURL handle's copies, a
 * retaining accept fiber) reads a stopped listener, not freed memory.
 * Idempotent, from any thread.
 *
 * The wake signal (never drained) makes every current and future accept
 * poll return, so the accepts in progress leave at once; one that starts
 * now sees `shutting_down` before it reads the fd (both sides are
 * sequentially consistent: either this sees its count, or it sees the
 * flag). Then nothing reads the fd, and it is closed. Without a wake
 * channel (it could not be opened at listen) it is closed at once, as
 * before. */
static void nurl__tcp_listener_stop(NurlTcp *h) {
    __atomic_store_n(&h->shutting_down, 1, __ATOMIC_SEQ_CST);
    if (h->wake_wfd != NURL_INVALID_SOCK) {
        nurl__signal_raise(h->wake_rfd, h->wake_wfd);
        while (__atomic_load_n(&h->accepting, __ATOMIC_SEQ_CST) > 0) {
#ifdef _WIN32
            SwitchToThread();
#else
            sched_yield();
#endif
        }
    }
    nurl_sockfd_t fd = __atomic_exchange_n(&h->fd, NURL_INVALID_SOCK, __ATOMIC_SEQ_CST);
    if (fd != NURL_INVALID_SOCK) nurl_close_sock(fd);
    /* …and a fiber parked on it in the reactor wakes (its accept fails). */
    nurl__reactor_wake_if_started();
}

void nurl_tcp_close(long long handle) {
    NurlTcp *h = (NurlTcp*)(uintptr_t)handle;
    if (!h) return;
    /* A LISTENER stops now, even if the struct free is deferred (an async
     * accept fiber may still hold a ref): it resumes, sees the listener
     * stopped, and exits — at which point its ref drop runs the
     * destructor. Conns take the plain release path (refcount 1 → 0 →
     * destroy), preserving the exact SSL_shutdown-before-fd-close
     * ordering inside nurl__tcp_destroy. */
    if (h->kind == NURL_TCP_KIND_LISTENER) nurl__tcp_listener_stop(h);
    /* A CONNECTION somebody else may still shut (std/net.nu's TcpShutter holds
     * a ref) ends now for its peer; its descriptor goes with the last ref, so
     * that a shutdown under way never meets one given to somebody else. */
    else if (__atomic_load_n(&h->refcount, __ATOMIC_ACQUIRE) > 1) nurl_tcp_conn_shutdown(handle, 1);
    nurl_tcp_unref(handle);
}

/* Stop a listener (nurl__tcp_listener_stop) but KEEP the struct and this
 * handle's reference to it: server_run_pool's shutdown thread stops the
 * listener its workers are blocked accepting on, and they then read
 * h->err_kind on exit; tcp_close_listener stops one every copy of the
 * NURL handle still names. The last owner's nurl_tcp_close frees it. */
void nurl_tcp_shutdown(long long handle) {
    NurlTcp *h = (NurlTcp*)(uintptr_t)handle;
    if (!h) return;
    if (h->kind == NURL_TCP_KIND_LISTENER) { nurl__tcp_listener_stop(h); return; }
    /* A connection (packages/nwasm's guest `tcp_shutdown`): its fd closes
     * now, the struct with its owner's nurl_tcp_close. */
    nurl_sockfd_t fd = __atomic_exchange_n(&h->fd, NURL_INVALID_SOCK, __ATOMIC_SEQ_CST);
    if (fd != NURL_INVALID_SOCK) nurl_close_sock(fd);
    nurl__reactor_wake_if_started();
}

/* Say that no more bytes follow on a connection: the peer reads the end of
 * the stream, and this side goes on reading. 1 when it was said, 0 when the
 * connection is gone or this platform has no such call. */
long long nurl_tcp_finish(long long handle) {
    NurlTcp *h = (NurlTcp*)(uintptr_t)handle;
    if (!h || h->fd == NURL_INVALID_SOCK) return 0;
#ifdef _WIN32
    return shutdown(h->fd, SD_SEND) == 0;
#else
    return shutdown(h->fd, SHUT_WR) == 0;
#endif
}

/* Shut a CONNECTION down without closing its fd — its read side, or
 * (`both`) both ways: the HTTP server's graceful drain (ext/http_server.nu)
 * ends an idle keep-alive connection, or one past the drain deadline,
 * from another thread. A thread blocked in recv on it returns EOF (and
 * one in send an error, when `both`), a fiber parked on it wakes (the
 * reactor sees the hang-up), and the fd itself is still released by its
 * owner's nurl_tcp_close — closing it here would race a concurrent recv
 * and fd reuse, as for the listener above. Winsock does not reliably wake
 * a recv for a receive-only shutdown, so Windows always shuts both. */
void nurl_tcp_conn_shutdown(long long handle, long long both) {
    NurlTcp *h = (NurlTcp*)(uintptr_t)handle;
    if (!h || h->fd == NURL_INVALID_SOCK) return;
#ifdef _WIN32
    /* Measured on Winsock: a receive-side shutdown wakes neither a thread
     * blocked in recv nor one in select/WSAPoll, and a recv issued after
     * it fails with WSAESHUTDOWN. So, after shutting the side, each kind of
     * waiter is woken its own way, every one of them sticky against a wait
     * that has not started yet:
     *   - in recv: CancelIoEx ends it (the write side keeps working, which
     *     is what lets an HTTP/2 connection send its GOAWAY on the way
     *     out); a recv that starts later fails at once;
     *   - in nurl_tcp_wait_io: rd_wake is raised, and a wait that starts
     *     later sees read_shut — the two under one lock;
     *   - a parked fiber: the reactor (nurl__reactor_read_shut).
     * The reads turn those failures into the EOF POSIX gives
     * (nurl__win_read_shut_eof). CancelIoEx cancels everything pending on
     * the handle, a blocked send too: the drain shuts a connection's read
     * side only while it is idle, with nothing being sent. */
    shutdown(h->fd, both ? SD_BOTH : SD_RECEIVE);
    pthread_mutex_lock(&nurl__rd_wake_lock);
    h->read_shut = 1;
    if (h->rd_wake != NURL_INVALID_SOCK) nurl__signal_raise(h->rd_wake, h->rd_wake);
    pthread_mutex_unlock(&nurl__rd_wake_lock);
    CancelIoEx((HANDLE)h->fd, NULL);
    nurl__reactor_read_shut((long long)h->fd);
#else
    shutdown(h->fd, both ? SHUT_RDWR : SHUT_RD);
#endif
    nurl__reactor_wake_if_started();
}

long long nurl_tcp_err_kind(long long handle) {
    NurlTcp *h = (NurlTcp*)(uintptr_t)handle;
    if (!h) return NURL_NET_ERR_OTHER;
    void **by = __atomic_load_n(&h->wr_by, __ATOMIC_RELAXED);
    return by && by == nurl__locals_home() ? h->wr_err_kind : h->err_kind;
}

const char *nurl_tcp_peer_addr(long long handle) {
    NurlTcp *h = (NurlTcp*)(uintptr_t)handle;
    if (!h || !h->peer) return "";
    return h->peer;
}

/* Defined with the UDP block below (§18b) — one formatter for both
 * families and both protocols, rather than a TCP-shaped copy. */
static char *nurl__net_format_sockaddr(const struct sockaddr *sa,
                                       socklen_t salen);

/* Heap "ip:port" of the locally-bound endpoint of a listener or conn.
 * Caller frees via nurl_free; empty string on error. This is what makes
 * `nurl_tcp_listen(host, 0, …)` usable: the ephemeral port the kernel
 * chose is otherwise unknowable to the process that asked for it.
 * Mirrors nurl_udp_local_addr exactly, including the ownership rule. */
char *nurl_tcp_local_addr(long long handle) {
    NurlTcp *h = (NurlTcp*)(uintptr_t)handle;
    if (!h || !nurl__tcp_fd_use(h)) return strdup("");
    struct sockaddr_storage sa;
    memset(&sa, 0, sizeof(sa));
#ifdef _WIN32
    int salen = (int)sizeof(sa);
#else
    socklen_t salen = (socklen_t)sizeof(sa);
#endif
    int named = getsockname(h->fd, (struct sockaddr*)&sa, &salen) == 0;
    nurl__tcp_fd_done(h);
    if (!named) return strdup("");
    char *out = nurl__net_format_sockaddr((struct sockaddr*)&sa,
                                          (socklen_t)salen);
    return out ? out : strdup("");
}

/* Whether a connection waits in a listener's accept queue, taking none:
 * 1 yes, 0 not within `timeout_ms` (< 0 waits for ever, 0 answers now),
 * -1 not a running listener. POLLIN on a listening socket is exactly
 * "an accept would not block", so this is the moment a connection
 * arrives as far as the server can know. A client's connect() returning
 * is not that moment on every host: on macOS the server side of a
 * loopback handshake completes in a later kernel step, which a busy
 * server thread only lets run at its next kevent call (agora #500).
 * Counted in like an accept, and woken like one, so a concurrent stop
 * closes the fd only after this poll and does not wait for a connection
 * (nurl__tcp_listener_stop); any thread may ask while another accepts. */
long long nurl_tcp_listener_pending(long long listener, long long timeout_ms) {
    NurlTcp *l = (NurlTcp*)(uintptr_t)listener;
    if (!l || l->kind != NURL_TCP_KIND_LISTENER) return -1;
    if (!nurl__tcp_fd_use(l)) return -1;
    long long verdict = -1;
    nurl_pollfd_t p[2];
    p[0].fd = l->fd;       p[0].events = POLLIN; p[0].revents = 0;
    p[1].fd = l->wake_rfd; p[1].events = POLLIN; p[1].revents = 0;
    int n = l->wake_rfd != NURL_INVALID_SOCK ? 2 : 1;
    int ms = timeout_ms < 0 ? -1 : timeout_ms > INT_MAX ? INT_MAX : (int)timeout_ms;
    int r = nurl__poll(p, n, ms);
#ifndef _WIN32
    while (r < 0 && errno == EINTR) r = nurl__poll(p, n, ms);
#endif
    if (r >= 0 && !p[1].revents) verdict = (r > 0 && (p[0].revents & POLLIN)) ? 1 : 0;
    nurl__tcp_fd_done(l);
    return verdict;
}

/* The deadline a read on this socket should honour, in ms; 0 = wait for
 * ever. `std/net.nu`'s fiber path asks, because a parked fiber does not
 * go through SO_RCVTIMEO and would otherwise wait for ever on a socket
 * whose owner asked for 150 ms. */
long long nurl_tcp_timeout_ms(long long handle) {
    NurlTcp *h = (NurlTcp*)(uintptr_t)handle;
    return h ? h->timeout_ms : 0;
}

/* Push the stored timeout to the kernel socket options. Only a BLOCKING
 * read/write needs SO_RCVTIMEO/SO_SNDTIMEO (a non-blocking socket
 * returns EAGAIN regardless and the fiber path parks on the reactor
 * with timeout_ms), so nurl_tcp_set_timeout defers this until the first
 * blocking operation actually happens — see timeo_dirty. */
static void nurl__tcp_apply_timeo(NurlTcp *h) {
    long long ms = h->timeout_ms;
    h->timeo_dirty = 0;
    h->sndtimeo_deadline = 0;
#ifdef _WIN32
    /* Win32 SO_RCVTIMEO is a DWORD of ms (not a timeval). */
    DWORD tv = (ms > 0) ? (DWORD)ms : 0;
    setsockopt(h->fd, SOL_SOCKET, SO_RCVTIMEO,
               (const char*)&tv, (int)sizeof(tv));
    setsockopt(h->fd, SOL_SOCKET, SO_SNDTIMEO,
               (const char*)&tv, (int)sizeof(tv));
#else
    struct timeval tv;
    if (ms > 0) {
        tv.tv_sec  = (time_t)(ms / 1000);
        tv.tv_usec = (suseconds_t)((ms % 1000) * 1000);
    } else {
        tv.tv_sec  = 0;
        tv.tv_usec = 0;
    }
    setsockopt(h->fd, SOL_SOCKET, SO_RCVTIMEO, &tv, (socklen_t)sizeof(tv));
    setsockopt(h->fd, SOL_SOCKET, SO_SNDTIMEO, &tv, (socklen_t)sizeof(tv));
#endif
}

void nurl_tcp_set_timeout(long long handle, long long ms) {
    NurlTcp *h = (NurlTcp*)(uintptr_t)handle;
    if (!h || h->fd == NURL_INVALID_SOCK) return;
    h->timeout_ms = ms > 0 ? ms : 0;
    h->timeo_dirty = 1;
}

/* Return the NetErr ABI code directly (zero on success), so even a
 * provider without native socket options can report an explicit refusal.
 * The kernel may clamp or enlarge the requested buffer. Keep SOCKET,
 * int and socklen_t widths on this side of the portable NURL ABI. */
long long nurl_tcp_set_send_buffer(long long handle, long long bytes) {
    NurlTcp *h = (NurlTcp*)(uintptr_t)handle;
    if (!h || h->fd == NURL_INVALID_SOCK) return NURL_NET_ERR_CLOSED;
    if (bytes <= 0 || bytes > INT_MAX) return NURL_NET_ERR_OTHER;
    int size = (int)bytes;
    if (setsockopt(h->fd, SOL_SOCKET, SO_SNDBUF,
                   (const char*)&size, (socklen_t)sizeof(size)) != 0) {
#ifdef _WIN32
        return nurl__net_map_wsa(WSAGetLastError(), NURL_NET_ERR_OTHER);
#else
        return nurl__net_map_errno(errno, NURL_NET_ERR_OTHER);
#endif
    }
    return NURL_NET_ERR_OK;
}

/* ── §18b  UDP sockets (dual-stack IPv4/IPv6 + multicast) ──────── */
/*
 * Datagram counterpart to §18. Each NurlUdp owns one socket plus a heap
 * "ip:port" peer-address string that gets refreshed on the most recent
 * recv_from / connect. NURL_NET_ERR_* codes are shared with §18 so the
 * NURL `NetErr` enum classifies UDP failures the same way.
 *
 * Dual-stack: udp_bind("", port) creates an AF_INET6 socket with
 * IPV6_V6ONLY=0 so a single fd serves IPv4 + IPv6 traffic. Literal
 * binds honour the literal's family (so udp_bind("127.0.0.1", port)
 * is IPv4-only on purpose).
 *
 * Multicast: udp_join_group / _leave_group dispatch on the group's
 * address family. The `iface` argument is an IPv4 literal of the
 * desired interface IP (v4 path) or a numeric ifindex string (v6
 * path); empty string ⇒ the default interface (INADDR_ANY / 0). We
 * deliberately do NOT call if_nametoindex to keep Win32 builds free
 * of the -liphlpapi link dep.
 */

typedef struct NurlUdp {
    nurl_sockfd_t fd;
    long long     err_kind;
    int           family;     /* AF_INET / AF_INET6 / AF_UNSPEC */
    int           nonblock;   /* cache of the fd's O_NONBLOCK — see
                                 nurl_udp_set_nonblock's memo note */
    char         *peer;       /* owned "ip:port" of last peer; NULL if none */
} NurlUdp;

static NurlUdp *nurl__udp_new_handle(void) {
    NurlUdp *h = (NurlUdp*)calloc(1, sizeof(NurlUdp));
    if (!h) return NULL;
    h->fd       = NURL_INVALID_SOCK;
    h->err_kind = NURL_NET_ERR_OTHER;
    h->family   = AF_UNSPEC;
    h->peer     = NULL;
    return h;
}

/* sockaddr → owned "ip:port" (IPv4) or "[ip]:port" (IPv6). NULL on OOM.
 * Uses getnameinfo with NI_NUMERICHOST so no DNS lookup happens. */
static char *nurl__net_format_sockaddr(const struct sockaddr *sa,
                                       socklen_t salen) {
    char host[INET6_ADDRSTRLEN + 4] = {0};
    char port[16] = {0};
    if (!sa || salen == 0) return strdup("");
    if (getnameinfo(sa, salen, host, sizeof(host), port, sizeof(port),
                    NI_NUMERICHOST | NI_NUMERICSERV) != 0) {
        return strdup("");
    }
    size_t need = strlen(host) + strlen(port) + 8;
    char *out = (char*)malloc(need);
    if (!out) return NULL;
    if (sa->sa_family == AF_INET6) {
        snprintf(out, need, "[%s]:%s", host, port);
    } else {
        snprintf(out, need, "%s:%s", host, port);
    }
    return out;
}

/* A bound socket that shares its port (`flags` NURL_LISTEN_REUSEPORT, as
 * a listener's): SO_REUSEPORT before the bind — the kernel then spreads
 * the datagrams of different peers across the sockets of one port, one
 * peer always to the same socket (Linux hashes the 4-tuple). Every socket
 * on the port must ask, the first included. Windows has no spreading: its
 * SO_REUSEADDR lets the sockets share the port and one of them gets the
 * datagrams. 0, or -1 with the error kind in `*err`. */
static int nurl__udp_share_port(nurl_sockfd_t fd, long long flags, long long *err) {
    if (!(flags & NURL_LISTEN_REUSEPORT)) return 0;
    int on = 1;
#if defined(_WIN32)
    if (setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, (const char*)&on, (int)sizeof(on)) != 0) {
        *err = nurl__net_map_wsa(WSAGetLastError(), NURL_NET_ERR_BIND);
        return -1;
    }
#elif defined(SO_REUSEPORT)
    if (setsockopt(fd, SOL_SOCKET, SO_REUSEPORT, (const char*)&on, (int)sizeof(on)) != 0) {
        *err = nurl__net_map_errno(errno, NURL_NET_ERR_BIND);
        return -1;
    }
#else
    (void)fd; (void)on; (void)err;
#endif
    return 0;
}

long long nurl_udp_bind_opts(const char *host, long long port, long long flags);

long long nurl_udp_bind(const char *host, long long port) {
    return nurl_udp_bind_opts(host, port, 0);
}

/* nurl_udp_bind with options (std/udp.nu UdpBindOpts), the bit set a
 * listener takes: 1 SO_REUSEPORT (nurl__udp_share_port). */
long long nurl_udp_bind_opts(const char *host, long long port, long long flags) {
#ifdef _WIN32
    if (!nurl__net_wsa_init()) {
        NurlUdp *h = nurl__udp_new_handle();
        if (!h) return 0;
        h->err_kind = NURL_NET_ERR_OTHER;
        return (long long)(uintptr_t)h;
    }
#endif
    NurlUdp *h = nurl__udp_new_handle();
    if (!h) return 0;
    if (port < 0 || port > 65535) {
        h->err_kind = NURL_NET_ERR_BIND;
        return (long long)(uintptr_t)h;
    }
    char portstr[16];
    snprintf(portstr, sizeof(portstr), "%ld", (long)port);

    struct addrinfo hints, *res = NULL, *ai;
    memset(&hints, 0, sizeof(hints));
    hints.ai_family   = AF_UNSPEC;
    hints.ai_socktype = SOCK_DGRAM;
    hints.ai_protocol = IPPROTO_UDP;
    const char *node;
    if (host && *host) {
        node = host;
        /* Numeric literal? Avoid a DNS round-trip for the common case. */
        hints.ai_flags = AI_NUMERICHOST | AI_NUMERICSERV;
        if (getaddrinfo(node, portstr, &hints, &res) != 0 || !res) {
            /* Not numeric — retry as a hostname (e.g. "localhost"). */
            res = NULL;
            hints.ai_flags = 0;
            if (getaddrinfo(node, portstr, &hints, &res) != 0 || !res) {
                h->err_kind = NURL_NET_ERR_BIND;
                return (long long)(uintptr_t)h;
            }
        }
    } else {
        node = NULL;
        /* Prefer IPv6 dual-stack for the wildcard bind. */
        hints.ai_family = AF_INET6;
        hints.ai_flags  = AI_PASSIVE | AI_NUMERICSERV;
        if (getaddrinfo(node, portstr, &hints, &res) != 0 || !res) {
            /* Stack lacks IPv6 → fall back to IPv4 wildcard. */
            res = NULL;
            hints.ai_family = AF_INET;
            if (getaddrinfo(node, portstr, &hints, &res) != 0 || !res) {
                h->err_kind = NURL_NET_ERR_BIND;
                return (long long)(uintptr_t)h;
            }
        }
    }

    nurl_sockfd_t fd = NURL_INVALID_SOCK;
    int chosen_family = AF_UNSPEC;
    long long last_err = NURL_NET_ERR_BIND;
    for (ai = res; ai; ai = ai->ai_next) {
        fd = socket(ai->ai_family, ai->ai_socktype, ai->ai_protocol);
        if (fd == NURL_INVALID_SOCK && nurl__fd_reclaim()) fd = socket(ai->ai_family, ai->ai_socktype, ai->ai_protocol);
        if (fd == NURL_INVALID_SOCK) continue;
        /* No SO_REUSEADDR (nurl__sock_restart_ok): it is for TCP's
         * TIME_WAIT, which UDP does not have, and on a UDP socket it lets
         * sockets share a port — an ephemeral `udp_bind host 0` was handed
         * a port another socket held, and datagrams sent to "its" port
         * went to the other (one in five of 300 binds), and any program
         * could bind a server's port beside it. */
        /* Dual-stack wildcard: ask the kernel to also serve IPv4. */
        if (ai->ai_family == AF_INET6 && (!host || !*host)) {
            int off = 0;
            setsockopt(fd, IPPROTO_IPV6, IPV6_V6ONLY,
                       (const char*)&off, (int)sizeof(off));
        }
        if (nurl__udp_share_port(fd, flags, &last_err) != 0) {
            nurl_close_sock(fd);
            fd = NURL_INVALID_SOCK;
            continue;
        }
        if (bind(fd, ai->ai_addr, (int)ai->ai_addrlen) == 0) {
            chosen_family = ai->ai_family;
            break;
        }
#ifdef _WIN32
        last_err = nurl__net_map_wsa(WSAGetLastError(), NURL_NET_ERR_BIND);
#else
        last_err = nurl__net_map_errno(errno, NURL_NET_ERR_BIND);
#endif
        nurl_close_sock(fd);
        fd = NURL_INVALID_SOCK;
    }
    freeaddrinfo(res);

    /* A resolver can hand out the IPv6 wildcard on a host whose kernel
     * has no IPv6 at all (a container with it disabled: socket() fails
     * with EAFNOSUPPORT). The wildcard then means the IPv4 one. */
    if (fd == NURL_INVALID_SOCK && (!host || !*host) &&
        hints.ai_family == AF_INET6) {
        struct addrinfo h4;
        memset(&h4, 0, sizeof(h4));
        h4.ai_family   = AF_INET;
        h4.ai_socktype = SOCK_DGRAM;
        h4.ai_protocol = IPPROTO_UDP;
        h4.ai_flags    = AI_PASSIVE | AI_NUMERICSERV;
        res = NULL;
        if (getaddrinfo(NULL, portstr, &h4, &res) == 0 && res) {
            for (ai = res; ai; ai = ai->ai_next) {
                fd = socket(ai->ai_family, ai->ai_socktype, ai->ai_protocol);
                if (fd == NURL_INVALID_SOCK && nurl__fd_reclaim()) fd = socket(ai->ai_family, ai->ai_socktype, ai->ai_protocol);
                if (fd == NURL_INVALID_SOCK) continue;
                /* (no SO_REUSEADDR: see above) */
                if (nurl__udp_share_port(fd, flags, &last_err) != 0) {
                    nurl_close_sock(fd);
                    fd = NURL_INVALID_SOCK;
                    continue;
                }
                if (bind(fd, ai->ai_addr, (int)ai->ai_addrlen) == 0) {
                    chosen_family = ai->ai_family;
                    break;
                }
#ifdef _WIN32
                last_err = nurl__net_map_wsa(WSAGetLastError(), NURL_NET_ERR_BIND);
#else
                last_err = nurl__net_map_errno(errno, NURL_NET_ERR_BIND);
#endif
                nurl_close_sock(fd);
                fd = NURL_INVALID_SOCK;
            }
            freeaddrinfo(res);
        }
    }

    if (fd == NURL_INVALID_SOCK) {
        h->err_kind = last_err;
        return (long long)(uintptr_t)h;
    }
    h->fd       = fd;
    h->family   = chosen_family;
    h->err_kind = NURL_NET_ERR_OK;
    return (long long)(uintptr_t)h;
}

NURL_TLS_FN long long nurl_udp_connect(long long handle,
                           const char *host, long long port) {
    NurlUdp *h = (NurlUdp*)(uintptr_t)handle;
    if (!h) return -1;
    if (h->fd == NURL_INVALID_SOCK) {
        h->err_kind = NURL_NET_ERR_CLOSED;
        return -1;
    }
    if (!host || !*host || port < 0 || port > 65535) {
        h->err_kind = NURL_NET_ERR_OTHER;
        return -1;
    }
    char portstr[16];
    snprintf(portstr, sizeof(portstr), "%ld", (long)port);
    struct addrinfo hints, *res = NULL;
    memset(&hints, 0, sizeof(hints));
    hints.ai_family   = AF_UNSPEC;
    hints.ai_socktype = SOCK_DGRAM;
    if (nurl__resolve(host, portstr, &hints, &res, -1) != 0 || !res) {
        if (res) freeaddrinfo(res);
        h->err_kind = NURL_NET_ERR_OTHER;
        return -1;
    }
    int rc = connect(h->fd, res->ai_addr, (int)res->ai_addrlen);
    if (rc == 0) {
        free(h->peer);
        h->peer = nurl__net_format_sockaddr(res->ai_addr,
                                            (socklen_t)res->ai_addrlen);
    }
    freeaddrinfo(res);
    if (rc != 0) {
#ifdef _WIN32
        h->err_kind = nurl__net_map_wsa(WSAGetLastError(), NURL_NET_ERR_OTHER);
#else
        h->err_kind = nurl__net_map_errno(errno, NURL_NET_ERR_OTHER);
#endif
        return -1;
    }
    h->err_kind = NURL_NET_ERR_OK;
    return 0;
}

NURL_TLS_FN long long nurl_udp_send_to(long long handle, const char *buf, long long n,
                           const char *host, long long port) {
    NurlUdp *h = (NurlUdp*)(uintptr_t)handle;
    if (!h) return -1;
    if (h->fd == NURL_INVALID_SOCK) {
        h->err_kind = NURL_NET_ERR_CLOSED;
        return -1;
    }
    if (n < 0 || (n > 0 && !buf) || !host || !*host ||
        port < 0 || port > 65535) {
        h->err_kind = NURL_NET_ERR_WRITE;
        return -1;
    }
    char portstr[16];
    snprintf(portstr, sizeof(portstr), "%ld", (long)port);
    struct addrinfo hints, *res = NULL;
    memset(&hints, 0, sizeof(hints));
    hints.ai_family   = AF_UNSPEC;
    hints.ai_socktype = SOCK_DGRAM;
    if (nurl__resolve(host, portstr, &hints, &res, -1) != 0 || !res) {
        if (res) freeaddrinfo(res);
        h->err_kind = NURL_NET_ERR_WRITE;
        return -1;
    }
#ifdef _WIN32
    int sent = sendto(h->fd, buf, (int)n, 0,
                      res->ai_addr, (int)res->ai_addrlen);
#else
    ssize_t sent;
    do {
        sent = sendto(h->fd, buf, (size_t)n,
#  ifdef MSG_NOSIGNAL
                      MSG_NOSIGNAL,
#  else
                      0,
#  endif
                      res->ai_addr, (socklen_t)res->ai_addrlen);
    } while (sent < 0 && errno == EINTR);
#endif
    freeaddrinfo(res);
    if (sent < 0) {
#ifdef _WIN32
        h->err_kind = nurl__net_map_wsa(WSAGetLastError(), NURL_NET_ERR_WRITE);
#else
        h->err_kind = nurl__net_map_errno(errno, NURL_NET_ERR_WRITE);
#endif
        return -1;
    }
    h->err_kind = NURL_NET_ERR_OK;
    return (long long)sent;
}

/* Was the socket stopped (nurl_udp_shutdown) while a receive waited on it?
 * What the call then says is no datagram: Linux ends it with 0 bytes. */
static int nurl__udp_stopped(NurlUdp *h) {
    if (__atomic_load_n(&h->fd, __ATOMIC_ACQUIRE) != NURL_INVALID_SOCK) return 0;
    h->err_kind = NURL_NET_ERR_CLOSED;
    return 1;
}

long long nurl_udp_recv_from(long long handle, char *buf, long long n) {
    NurlUdp *h = (NurlUdp*)(uintptr_t)handle;
    if (!h) return -1;
    if (h->fd == NURL_INVALID_SOCK) {
        h->err_kind = NURL_NET_ERR_CLOSED;
        return -1;
    }
    if (n <= 0 || !buf) {
        h->err_kind = NURL_NET_ERR_READ;
        return -1;
    }
    struct sockaddr_storage src;
    memset(&src, 0, sizeof(src));
#ifdef _WIN32
    int srclen = (int)sizeof(src);
    int rd = recvfrom(h->fd, buf, (int)n, 0,
                      (struct sockaddr*)&src, &srclen);
#else
    socklen_t srclen = (socklen_t)sizeof(src);
    ssize_t rd;
    do {
        rd = recvfrom(h->fd, buf, (size_t)n, 0,
                      (struct sockaddr*)&src, &srclen);
    } while (rd < 0 && errno == EINTR);
#endif
    if (rd <= 0 && nurl__udp_stopped(h)) return -1;
    if (rd < 0) {
#ifdef _WIN32
        h->err_kind = nurl__net_map_wsa(WSAGetLastError(), NURL_NET_ERR_READ);
#else
        h->err_kind = nurl__net_map_errno(errno, NURL_NET_ERR_READ);
#endif
        return -1;
    }
    free(h->peer);
    h->peer = nurl__net_format_sockaddr((struct sockaddr*)&src,
                                        (socklen_t)srclen);
    h->err_kind = NURL_NET_ERR_OK;
    return (long long)rd;
}

long long nurl_udp_send(long long handle, const char *buf, long long n) {
    NurlUdp *h = (NurlUdp*)(uintptr_t)handle;
    if (!h) return -1;
    if (h->fd == NURL_INVALID_SOCK) {
        h->err_kind = NURL_NET_ERR_CLOSED;
        return -1;
    }
    if (n < 0 || (n > 0 && !buf)) {
        h->err_kind = NURL_NET_ERR_WRITE;
        return -1;
    }
#ifdef _WIN32
    int sent = send(h->fd, buf, (int)n, 0);
#else
    ssize_t sent;
    do {
        sent = send(h->fd, buf, (size_t)n,
#  ifdef MSG_NOSIGNAL
                    MSG_NOSIGNAL
#  else
                    0
#  endif
                    );
    } while (sent < 0 && errno == EINTR);
#endif
    if (sent < 0) {
#ifdef _WIN32
        h->err_kind = nurl__net_map_wsa(WSAGetLastError(), NURL_NET_ERR_WRITE);
#else
        h->err_kind = nurl__net_map_errno(errno, NURL_NET_ERR_WRITE);
#endif
        return -1;
    }
    h->err_kind = NURL_NET_ERR_OK;
    return (long long)sent;
}

long long nurl_udp_recv(long long handle, char *buf, long long n) {
    NurlUdp *h = (NurlUdp*)(uintptr_t)handle;
    if (!h) return -1;
    if (h->fd == NURL_INVALID_SOCK) {
        h->err_kind = NURL_NET_ERR_CLOSED;
        return -1;
    }
    if (n <= 0 || !buf) {
        h->err_kind = NURL_NET_ERR_READ;
        return -1;
    }
#ifdef _WIN32
    int rd = recv(h->fd, buf, (int)n, 0);
#else
    ssize_t rd;
    do { rd = recv(h->fd, buf, (size_t)n, 0); }
    while (rd < 0 && errno == EINTR);
#endif
    if (rd <= 0 && nurl__udp_stopped(h)) return -1;
    if (rd < 0) {
#ifdef _WIN32
        h->err_kind = nurl__net_map_wsa(WSAGetLastError(), NURL_NET_ERR_READ);
#else
        h->err_kind = nurl__net_map_errno(errno, NURL_NET_ERR_READ);
#endif
        return -1;
    }
    h->err_kind = NURL_NET_ERR_OK;
    return (long long)rd;
}

const char *nurl_udp_peer_addr(long long handle) {
    NurlUdp *h = (NurlUdp*)(uintptr_t)handle;
    if (!h || !h->peer) return "";
    return h->peer;
}

/* Heap "ip:port" of the locally-bound endpoint. Caller frees via
 * nurl_free. Empty string on error. */
char *nurl_udp_local_addr(long long handle) {
    NurlUdp *h = (NurlUdp*)(uintptr_t)handle;
    if (!h || h->fd == NURL_INVALID_SOCK) return strdup("");
    struct sockaddr_storage sa;
    memset(&sa, 0, sizeof(sa));
#ifdef _WIN32
    int salen = (int)sizeof(sa);
#else
    socklen_t salen = (socklen_t)sizeof(sa);
#endif
    if (getsockname(h->fd, (struct sockaddr*)&sa, &salen) != 0) {
        return strdup("");
    }
    char *out = nurl__net_format_sockaddr((struct sockaddr*)&sa,
                                          (socklen_t)salen);
    return out ? out : strdup("");
}

long long nurl_udp_err_kind(long long handle) {
    NurlUdp *h = (NurlUdp*)(uintptr_t)handle;
    return h ? h->err_kind : NURL_NET_ERR_OTHER;
}

long long nurl_udp_get_fd(long long handle) {
    NurlUdp *h = (NurlUdp*)(uintptr_t)handle;
    if (!h) return -1;
    return (long long)h->fd;
}

long long nurl_udp_family(long long handle) {
    NurlUdp *h = (NurlUdp*)(uintptr_t)handle;
    if (!h) return -1;
    return (long long)h->family;
}

void nurl_udp_set_nonblock(long long handle, long long on) {
    NurlUdp *h = (NurlUdp*)(uintptr_t)handle;
    if (!h || h->fd == NURL_INVALID_SOCK) return;
    /* Memoized like nurl_tcp_set_nonblock: the async wrappers call
     * this per operation; the fd's flag only ever changes through this
     * function, so a matching cache skips both fcntl syscalls. UDP
     * sockets are created blocking (nonblock=0 via calloc), matching
     * the fresh fd. */
    if (NURL_NONBLOCK(h) == (on ? 1 : 0)) return;
#ifdef _WIN32
    u_long mode = on ? 1 : 0;
    ioctlsocket(h->fd, FIONBIO, &mode);
#else
    int fl = fcntl(h->fd, F_GETFL, 0);
    if (fl < 0) return;
    if (on) fl |=  O_NONBLOCK;
    else    fl &= ~O_NONBLOCK;
    fcntl(h->fd, F_SETFL, fl);
#endif
    __atomic_store_n(&h->nonblock, on ? 1 : 0, __ATOMIC_RELAXED);
}

void nurl_udp_set_timeout(long long handle, long long ms) {
    NurlUdp *h = (NurlUdp*)(uintptr_t)handle;
    if (!h || h->fd == NURL_INVALID_SOCK) return;
#ifdef _WIN32
    DWORD tv = (ms > 0) ? (DWORD)ms : 0;
    setsockopt(h->fd, SOL_SOCKET, SO_RCVTIMEO,
               (const char*)&tv, (int)sizeof(tv));
    setsockopt(h->fd, SOL_SOCKET, SO_SNDTIMEO,
               (const char*)&tv, (int)sizeof(tv));
#else
    struct timeval tv;
    if (ms > 0) {
        tv.tv_sec  = (time_t)(ms / 1000);
        tv.tv_usec = (suseconds_t)((ms % 1000) * 1000);
    } else {
        tv.tv_sec  = 0;
        tv.tv_usec = 0;
    }
    setsockopt(h->fd, SOL_SOCKET, SO_RCVTIMEO, &tv, (socklen_t)sizeof(tv));
    setsockopt(h->fd, SOL_SOCKET, SO_SNDTIMEO, &tv, (socklen_t)sizeof(tv));
#endif
}

void nurl_udp_close(long long handle) {
    NurlUdp *h = (NurlUdp*)(uintptr_t)handle;
    if (!h) return;
    if (h->fd != NURL_INVALID_SOCK) {
        nurl_close_sock(h->fd);
        h->fd = NURL_INVALID_SOCK;
    }
    free(h->peer);
    h->peer = NULL;
    free(h);
}

/* Stop a UDP socket now (`udp_close`): close its fd and KEEP the struct.
 * Every copy of the handle still names it — reading it after the close
 * read freed memory — and its last owner releases it (nurl_udp_close, the
 * handle's drop). Idempotent; a later call on it reports NetClosed. */
void nurl_udp_shutdown(long long handle) {
    NurlUdp *h = (NurlUdp*)(uintptr_t)handle;
    if (!h) return;
    nurl_sockfd_t fd = __atomic_exchange_n(&h->fd, NURL_INVALID_SOCK, __ATOMIC_SEQ_CST);
    if (fd != NURL_INVALID_SOCK) {
#ifndef _WIN32
        /* Linux leaves a thread that is blocked in a receive asleep when the
         * descriptor is closed under it. This wakes it, on a socket with no
         * peer too, though the call answers ENOTCONN there. */
        (void)shutdown(fd, SHUT_RDWR);
#endif
        nurl_close_sock(fd);
    }
    h->err_kind = NURL_NET_ERR_CLOSED;
}

long long nurl_udp_set_broadcast(long long handle, long long on) {
    NurlUdp *h = (NurlUdp*)(uintptr_t)handle;
    if (!h || h->fd == NURL_INVALID_SOCK) {
        if (h) h->err_kind = NURL_NET_ERR_CLOSED;
        return -1;
    }
    int v = on ? 1 : 0;
    if (setsockopt(h->fd, SOL_SOCKET, SO_BROADCAST,
                   (const char*)&v, (int)sizeof(v)) != 0) {
#ifdef _WIN32
        h->err_kind = nurl__net_map_wsa(WSAGetLastError(), NURL_NET_ERR_OTHER);
#else
        h->err_kind = nurl__net_map_errno(errno, NURL_NET_ERR_OTHER);
#endif
        return -1;
    }
    h->err_kind = NURL_NET_ERR_OK;
    return 0;
}

/* Resolve a numeric IP literal into its sockaddr_storage form. Used by
 * the multicast helpers so they can branch on family without forcing
 * the caller to pass it separately. Returns 0 on success and writes
 * *out_family + *out_sa + *out_salen; -1 on error. */
static int nurl__parse_numeric_addr(const char *s, int *out_family,
                                    struct sockaddr_storage *out_sa,
                                    socklen_t *out_salen) {
    if (!s || !*s) return -1;
    struct addrinfo hints, *res = NULL;
    memset(&hints, 0, sizeof(hints));
    hints.ai_family = AF_UNSPEC;
    hints.ai_flags  = AI_NUMERICHOST;
    if (getaddrinfo(s, NULL, &hints, &res) != 0 || !res) return -1;
    if (res->ai_addrlen > sizeof(*out_sa)) {
        freeaddrinfo(res);
        return -1;
    }
    memcpy(out_sa, res->ai_addr, res->ai_addrlen);
    *out_salen  = (socklen_t)res->ai_addrlen;
    *out_family = res->ai_family;
    freeaddrinfo(res);
    return 0;
}

/* Portable non-negative decimal parser. Deliberately avoids strtoul/strtol/
 * atoi: on glibc >= 2.38 those resolve (in C23 translation mode) to the
 * versioned symbols __isoc23_strtoul / __isoc23_strtol, which are baked into
 * the shipped, LTO-distributed runtime bitcode and then fail to link against
 * an OLDER-glibc target (e.g. Raspberry Pi OS aarch64: "undefined symbol:
 * __isoc23_strtoul"). Parsing digits by hand keeps the runtime libc-only and
 * portable across every glibc/musl version and target. Leading blanks are
 * skipped; *end (if non-NULL) points past the last digit consumed, so callers
 * can detect trailing garbage exactly as strtoul's `end` did. */
static unsigned long nurl__parse_ul(const char *s, const char **end) {
    while (*s == ' ' || *s == '\t') s++;
    unsigned long v = 0;
    while (*s >= '0' && *s <= '9') { v = v * 10UL + (unsigned long)(*s - '0'); s++; }
    if (end) *end = s;
    return v;
}

/* iface argument convention (intentionally minimal — no if_nametoindex
 * to keep Win32 builds free of -liphlpapi):
 *   ""                           default interface (INADDR_ANY / 0)
 *   IPv4 literal "192.168.1.5"   that interface's IP (v4 group only)
 *   integer string "3"           interface index (v6 group only) */
static long long nurl__udp_mcast_op(long long handle, const char *group,
                                    const char *iface, int op_v4, int op_v6) {
    NurlUdp *h = (NurlUdp*)(uintptr_t)handle;
    if (!h || h->fd == NURL_INVALID_SOCK || !group || !*group) {
        if (h) h->err_kind = h ? NURL_NET_ERR_OTHER : 0;
        return -1;
    }
    int gfam = AF_UNSPEC;
    struct sockaddr_storage gsa;
    socklen_t gsalen = 0;
    if (nurl__parse_numeric_addr(group, &gfam, &gsa, &gsalen) != 0) {
        h->err_kind = NURL_NET_ERR_OTHER;
        return -1;
    }
    int rc;
    if (gfam == AF_INET) {
        struct ip_mreq mr;
        memset(&mr, 0, sizeof(mr));
        mr.imr_multiaddr = ((struct sockaddr_in*)&gsa)->sin_addr;
        if (iface && *iface) {
            int ifam = AF_UNSPEC;
            struct sockaddr_storage isa;
            socklen_t isalen = 0;
            if (nurl__parse_numeric_addr(iface, &ifam, &isa, &isalen) != 0
                || ifam != AF_INET) {
                h->err_kind = NURL_NET_ERR_OTHER;
                return -1;
            }
            mr.imr_interface = ((struct sockaddr_in*)&isa)->sin_addr;
        } else {
            mr.imr_interface.s_addr = htonl(INADDR_ANY);
        }
        rc = setsockopt(h->fd, IPPROTO_IP, op_v4,
                        (const char*)&mr, (int)sizeof(mr));
    } else if (gfam == AF_INET6) {
        struct ipv6_mreq mr;
        memset(&mr, 0, sizeof(mr));
        mr.ipv6mr_multiaddr = ((struct sockaddr_in6*)&gsa)->sin6_addr;
        unsigned ifidx = 0;
        if (iface && *iface) {
            const char *end = NULL;
            unsigned long v = nurl__parse_ul(iface, &end);
            if (!end || end == iface || *end != 0) {
                h->err_kind = NURL_NET_ERR_OTHER;
                return -1;
            }
            ifidx = (unsigned)v;
        }
        mr.ipv6mr_interface = ifidx;
        rc = setsockopt(h->fd, IPPROTO_IPV6, op_v6,
                        (const char*)&mr, (int)sizeof(mr));
    } else {
        h->err_kind = NURL_NET_ERR_OTHER;
        return -1;
    }
    if (rc != 0) {
#ifdef _WIN32
        h->err_kind = nurl__net_map_wsa(WSAGetLastError(), NURL_NET_ERR_OTHER);
#else
        h->err_kind = nurl__net_map_errno(errno, NURL_NET_ERR_OTHER);
#endif
        return -1;
    }
    h->err_kind = NURL_NET_ERR_OK;
    return 0;
}

long long nurl_udp_join_group(long long handle, const char *group,
                              const char *iface) {
    return nurl__udp_mcast_op(handle, group, iface,
                              IP_ADD_MEMBERSHIP, IPV6_JOIN_GROUP);
}

long long nurl_udp_leave_group(long long handle, const char *group,
                               const char *iface) {
    return nurl__udp_mcast_op(handle, group, iface,
                              IP_DROP_MEMBERSHIP, IPV6_LEAVE_GROUP);
}

long long nurl_udp_set_multicast_ttl(long long handle, long long ttl) {
    NurlUdp *h = (NurlUdp*)(uintptr_t)handle;
    if (!h || h->fd == NURL_INVALID_SOCK) {
        if (h) h->err_kind = NURL_NET_ERR_CLOSED;
        return -1;
    }
    if (ttl < 0 || ttl > 255) {
        h->err_kind = NURL_NET_ERR_OTHER;
        return -1;
    }
    int rc;
    if (h->family == AF_INET6) {
        int v = (int)ttl;
        rc = setsockopt(h->fd, IPPROTO_IPV6, IPV6_MULTICAST_HOPS,
                        (const char*)&v, (int)sizeof(v));
    } else {
        /* IPv4 TTL setsockopt takes an unsigned char on POSIX, int on Win32. */
#ifdef _WIN32
        DWORD v = (DWORD)ttl;
        rc = setsockopt(h->fd, IPPROTO_IP, IP_MULTICAST_TTL,
                        (const char*)&v, (int)sizeof(v));
#else
        unsigned char v = (unsigned char)ttl;
        rc = setsockopt(h->fd, IPPROTO_IP, IP_MULTICAST_TTL,
                        (const char*)&v, (int)sizeof(v));
#endif
    }
    if (rc != 0) {
#ifdef _WIN32
        h->err_kind = nurl__net_map_wsa(WSAGetLastError(), NURL_NET_ERR_OTHER);
#else
        h->err_kind = nurl__net_map_errno(errno, NURL_NET_ERR_OTHER);
#endif
        return -1;
    }
    h->err_kind = NURL_NET_ERR_OK;
    return 0;
}

long long nurl_udp_set_multicast_loop(long long handle, long long on) {
    NurlUdp *h = (NurlUdp*)(uintptr_t)handle;
    if (!h || h->fd == NURL_INVALID_SOCK) {
        if (h) h->err_kind = NURL_NET_ERR_CLOSED;
        return -1;
    }
    int rc;
    if (h->family == AF_INET6) {
        int v = on ? 1 : 0;
        rc = setsockopt(h->fd, IPPROTO_IPV6, IPV6_MULTICAST_LOOP,
                        (const char*)&v, (int)sizeof(v));
    } else {
#ifdef _WIN32
        DWORD v = on ? 1 : 0;
        rc = setsockopt(h->fd, IPPROTO_IP, IP_MULTICAST_LOOP,
                        (const char*)&v, (int)sizeof(v));
#else
        unsigned char v = on ? 1 : 0;
        rc = setsockopt(h->fd, IPPROTO_IP, IP_MULTICAST_LOOP,
                        (const char*)&v, (int)sizeof(v));
#endif
    }
    if (rc != 0) {
#ifdef _WIN32
        h->err_kind = nurl__net_map_wsa(WSAGetLastError(), NURL_NET_ERR_OTHER);
#else
        h->err_kind = nurl__net_map_errno(errno, NURL_NET_ERR_OTHER);
#endif
        return -1;
    }
    h->err_kind = NURL_NET_ERR_OK;
    return 0;
}

/* ── §18c  DNS resolution (getaddrinfo + getnameinfo) ──────────── */
/*
 * Two-shot resolvers handing back newline-separated heap strings the
 * NURL caller splits with `string_split s "\n"`. Empty return means
 * "no addresses" (host doesn't resolve, NXDOMAIN, …); the result is
 * always a heap-owned String, never NULL — NURL frees via nurl_free.
 *
 *   nurl_dns_resolve(host)         → "1.2.3.4\n2001:db8::1\n…" (no port)
 *   nurl_dns_resolve_port(h, port) → "1.2.3.4:80\n[2001:db8::1]:80\n…"
 *   nurl_dns_reverse(ip)           → "host.example.com" or ""
 *
 * Deduplicated and order-preserving: getaddrinfo's "what the kernel
 * picks first" order survives, but duplicate strings are skipped so a
 * dual-stack host doesn't list 127.0.0.1 four times.
 */

/* Append `line` + '\n' to *buf (heap, may grow). Returns 0 on success. */
static int nurl__dns_append(char **buf, size_t *len, size_t *cap,
                            const char *line) {
    size_t add = strlen(line) + 1;
    if (*len + add + 1 > *cap) {
        size_t ncap = (*cap == 0) ? 256 : (*cap * 2);
        while (ncap < *len + add + 1) ncap *= 2;
        char *nb = (char*)realloc(*buf, ncap);
        if (!nb) return -1;
        *buf = nb;
        *cap = ncap;
    }
    memcpy(*buf + *len, line, add - 1);
    (*buf)[*len + add - 1] = '\n';
    *len += add;
    (*buf)[*len] = '\0';
    return 0;
}

/* Linear "have we already emitted this exact line?" — fine for the
 * handful of A+AAAA records a host typically resolves to. */
static int nurl__dns_seen(const char *buf, size_t len, const char *line) {
    if (!buf || len == 0) return 0;
    size_t llen = strlen(line);
    if (llen == 0) return 0;
    const char *p = buf;
    const char *end = buf + len;
    while (p < end) {
        const char *nl = (const char*)memchr(p, '\n', (size_t)(end - p));
        size_t row = nl ? (size_t)(nl - p) : (size_t)(end - p);
        if (row == llen && memcmp(p, line, llen) == 0) return 1;
        if (!nl) break;
        p = nl + 1;
    }
    return 0;
}

NURL_TLS_FN char *nurl_dns_resolve(const char *host) {
#ifdef _WIN32
    if (!nurl__net_wsa_init()) return strdup("");
#endif
    if (!host || !*host) return strdup("");
    struct addrinfo hints, *res = NULL, *ai;
    memset(&hints, 0, sizeof(hints));
    hints.ai_family   = AF_UNSPEC;
    hints.ai_socktype = SOCK_STREAM;   /* dedupe across DGRAM+STREAM duplicates */
    if (nurl__resolve(host, NULL, &hints, &res, -1) != 0 || !res) {
        if (res) freeaddrinfo(res);
        return strdup("");
    }

    char  *buf = NULL;
    size_t len = 0, cap = 0;
    char ipstr[INET6_ADDRSTRLEN + 4];
    for (ai = res; ai; ai = ai->ai_next) {
        ipstr[0] = '\0';
        if (getnameinfo(ai->ai_addr, (socklen_t)ai->ai_addrlen,
                        ipstr, sizeof(ipstr), NULL, 0,
                        NI_NUMERICHOST) != 0) continue;
        if (!ipstr[0]) continue;
        if (nurl__dns_seen(buf, len, ipstr)) continue;
        if (nurl__dns_append(&buf, &len, &cap, ipstr) != 0) {
            free(buf);
            freeaddrinfo(res);
            return strdup("");
        }
    }
    freeaddrinfo(res);
    return buf ? buf : strdup("");
}

NURL_TLS_FN char *nurl_dns_resolve_port(const char *host, long long port) {
#ifdef _WIN32
    if (!nurl__net_wsa_init()) return strdup("");
#endif
    if (!host || !*host || port < 0 || port > 65535) return strdup("");
    char portstr[16];
    snprintf(portstr, sizeof(portstr), "%ld", (long)port);
    struct addrinfo hints, *res = NULL, *ai;
    memset(&hints, 0, sizeof(hints));
    hints.ai_family   = AF_UNSPEC;
    hints.ai_socktype = SOCK_STREAM;
    if (nurl__resolve(host, portstr, &hints, &res, -1) != 0 || !res) {
        if (res) freeaddrinfo(res);
        return strdup("");
    }

    char *buf = NULL;
    size_t len = 0, cap = 0;
    for (ai = res; ai; ai = ai->ai_next) {
        char *one = nurl__net_format_sockaddr(ai->ai_addr,
                                              (socklen_t)ai->ai_addrlen);
        if (!one || !*one) { free(one); continue; }
        if (!nurl__dns_seen(buf, len, one)) {
            if (nurl__dns_append(&buf, &len, &cap, one) != 0) {
                free(one);
                free(buf);
                freeaddrinfo(res);
                return strdup("");
            }
        }
        free(one);
    }
    freeaddrinfo(res);
    return buf ? buf : strdup("");
}

/* ── §18b-ii  Address-carrying UDP: recv_into / send_addr ──────────
 *
 * The §18b entry points above were shaped for request/response tools
 * (STUN, SWIM, DNS): one heap buffer + one "ip:port" string per
 * datagram in, one getaddrinfo per datagram out. A datagram-per-packet
 * transport (QUIC) cannot afford any of those three per packet, so
 * this half adds the same operations without them:
 *
 *   nurl_udp_recv_into   — recvfrom into the CALLER's buffer, peer
 *                          address written as a 24-byte NurlUdpAddr
 *                          (no malloc, no getnameinfo, h->peer untouched)
 *   nurl_udp_send_addr   — sendto a NurlUdpAddr (no getaddrinfo)
 *   nurl_udp_addr_resolve — host:port → NurlUdpAddr, once per peer
 *   nurl_udp_addr_format  — NurlUdpAddr → heap "ip:port", for logs
 *   nurl_udp_setsockopt_int — the integer setsockopt the reuseport /
 *                          GSO / ECN work needs; level+opt come from
 *                          posix_const so no Linux numbers are baked in
 *
 * NurlUdpAddr is NURL's own encoding, not the kernel's sockaddr: the
 * same 24 bytes mean the same thing on Linux, BSD, Windows, the wasm
 * host bridge and the in-process unikernel stack, so NURL code can
 * compare, hash and store peers as plain bytes.
 *
 *   [0]      family: 4 or 6 (0 = empty)
 *   [1]      reserved, 0
 *   [2..4)   port, big-endian
 *   [4..20)  address: IPv4 in [4..8) (rest 0), IPv6 all 16
 *   [20..24) IPv6 scope id, big-endian (0 for IPv4)
 *
 * An IPv4-mapped IPv6 source (::ffff:a.b.c.d — what a dual-stack
 * socket reports for an IPv4 peer) is normalised to family 4 on the
 * way in and mapped back on the way out when the socket is AF_INET6,
 * so the address a program sees never depends on which socket family
 * happened to receive it. */


static int nurl__udp_addr_from_sa(const struct sockaddr *sa, socklen_t len,
                                  unsigned char *out) {
    memset(out, 0, NURL_UDP_ADDR_LEN);
    if (!sa) return -1;
    if (sa->sa_family == AF_INET && len >= (socklen_t)sizeof(struct sockaddr_in)) {
        const struct sockaddr_in *in4 = (const struct sockaddr_in*)sa;
        out[0] = 4;
        out[2] = (unsigned char)(ntohs(in4->sin_port) >> 8);
        out[3] = (unsigned char)(ntohs(in4->sin_port) & 0xff);
        memcpy(out + 4, &in4->sin_addr, 4);
        return 0;
    }
    if (sa->sa_family == AF_INET6 && len >= (socklen_t)sizeof(struct sockaddr_in6)) {
        const struct sockaddr_in6 *in6 = (const struct sockaddr_in6*)sa;
        const unsigned char *b = (const unsigned char*)&in6->sin6_addr;
        unsigned port = ntohs(in6->sin6_port);
        out[2] = (unsigned char)(port >> 8);
        out[3] = (unsigned char)(port & 0xff);
        static const unsigned char v4mapped[12] =
            {0,0,0,0,0,0,0,0,0,0,0xff,0xff};
        if (memcmp(b, v4mapped, 12) == 0) {
            out[0] = 4;
            memcpy(out + 4, b + 12, 4);
            return 0;
        }
        out[0] = 6;
        memcpy(out + 4, b, 16);
        unsigned long sc = (unsigned long)in6->sin6_scope_id;
        out[20] = (unsigned char)(sc >> 24);
        out[21] = (unsigned char)(sc >> 16);
        out[22] = (unsigned char)(sc >> 8);
        out[23] = (unsigned char)(sc);
        return 0;
    }
    return -1;
}

/* Build the sockaddr a socket of family `sock_family` can send to.
 * Returns the sockaddr length, 0 if the address is empty/unknown or an
 * IPv6 address is handed to an IPv4-only socket. */
static socklen_t nurl__udp_addr_to_sa(const unsigned char *a, int sock_family,
                                      struct sockaddr_storage *ss) {
    memset(ss, 0, sizeof(*ss));
    unsigned port = ((unsigned)a[2] << 8) | (unsigned)a[3];
    if (a[0] == 4) {
        if (sock_family == AF_INET6) {
            struct sockaddr_in6 *in6 = (struct sockaddr_in6*)ss;
            in6->sin6_family = AF_INET6;
            in6->sin6_port   = htons((unsigned short)port);
            unsigned char *b = (unsigned char*)&in6->sin6_addr;
            b[10] = 0xff; b[11] = 0xff;
            memcpy(b + 12, a + 4, 4);
            return (socklen_t)sizeof(struct sockaddr_in6);
        }
        struct sockaddr_in *in4 = (struct sockaddr_in*)ss;
        in4->sin_family = AF_INET;
        in4->sin_port   = htons((unsigned short)port);
        memcpy(&in4->sin_addr, a + 4, 4);
        return (socklen_t)sizeof(struct sockaddr_in);
    }
    if (a[0] == 6) {
        if (sock_family == AF_INET) return 0;
        struct sockaddr_in6 *in6 = (struct sockaddr_in6*)ss;
        in6->sin6_family = AF_INET6;
        in6->sin6_port   = htons((unsigned short)port);
        memcpy(&in6->sin6_addr, a + 4, 16);
        in6->sin6_scope_id = ((unsigned long)a[20] << 24) | ((unsigned long)a[21] << 16)
                           | ((unsigned long)a[22] << 8)  |  (unsigned long)a[23];
        return (socklen_t)sizeof(struct sockaddr_in6);
    }
    return 0;
}

long long nurl_udp_recv_into(long long handle, char *buf, long long cap,
                             char *addr_out) {
    NurlUdp *h = (NurlUdp*)(uintptr_t)handle;
    if (!h) return -1;
    if (h->fd == NURL_INVALID_SOCK) {
        h->err_kind = NURL_NET_ERR_CLOSED;
        return -1;
    }
    if (cap <= 0 || !buf) {
        h->err_kind = NURL_NET_ERR_READ;
        return -1;
    }
    struct sockaddr_storage src;
    memset(&src, 0, sizeof(src));
#ifdef _WIN32
    int srclen = (int)sizeof(src);
    int rd = recvfrom(h->fd, buf, (int)cap, 0,
                      (struct sockaddr*)&src, &srclen);
#else
    socklen_t srclen = (socklen_t)sizeof(src);
    ssize_t rd;
    do {
        rd = recvfrom(h->fd, buf, (size_t)cap, 0,
                      (struct sockaddr*)&src, &srclen);
    } while (rd < 0 && errno == EINTR);
#endif
    if (rd <= 0 && nurl__udp_stopped(h)) return -1;
    if (rd < 0) {
#ifdef _WIN32
        h->err_kind = nurl__net_map_wsa(WSAGetLastError(), NURL_NET_ERR_READ);
#else
        h->err_kind = nurl__net_map_errno(errno, NURL_NET_ERR_READ);
#endif
        return -1;
    }
    if (addr_out) {
        nurl__udp_addr_from_sa((struct sockaddr*)&src, (socklen_t)srclen,
                               (unsigned char*)addr_out);
    }
    h->err_kind = NURL_NET_ERR_OK;
    return (long long)rd;
}

long long nurl_udp_send_addr(long long handle, const char *buf, long long n,
                             const char *addr) {
    NurlUdp *h = (NurlUdp*)(uintptr_t)handle;
    if (!h) return -1;
    if (h->fd == NURL_INVALID_SOCK) {
        h->err_kind = NURL_NET_ERR_CLOSED;
        return -1;
    }
    if (n < 0 || (n > 0 && !buf) || !addr) {
        h->err_kind = NURL_NET_ERR_WRITE;
        return -1;
    }
    struct sockaddr_storage dst;
    socklen_t dlen = nurl__udp_addr_to_sa((const unsigned char*)addr,
                                          h->family, &dst);
    if (dlen == 0) {
        h->err_kind = NURL_NET_ERR_WRITE;
        return -1;
    }
#ifdef _WIN32
    int sent = sendto(h->fd, buf, (int)n, 0, (struct sockaddr*)&dst, (int)dlen);
#else
    ssize_t sent;
    do {
        sent = sendto(h->fd, buf, (size_t)n,
#  ifdef MSG_NOSIGNAL
                      MSG_NOSIGNAL,
#  else
                      0,
#  endif
                      (struct sockaddr*)&dst, dlen);
    } while (sent < 0 && errno == EINTR);
#endif
    if (sent < 0) {
#ifdef _WIN32
        h->err_kind = nurl__net_map_wsa(WSAGetLastError(), NURL_NET_ERR_WRITE);
#else
        h->err_kind = nurl__net_map_errno(errno, NURL_NET_ERR_WRITE);
#endif
        return -1;
    }
    h->err_kind = NURL_NET_ERR_OK;
    return (long long)sent;
}

/* Datagrams `count` of them, back to back in `buf` (lengths in `lens`),
 * each to its own 24-byte NurlUdpAddr in `addrs`, in as few calls as the
 * kernel allows: sendmmsg on Linux, 64 at a time; one sendto each
 * elsewhere. A QUIC listener with many connections sends one batch per
 * turn of its loop instead of a syscall per packet. Returns how many went
 * (in order); the first that did not, and what follows it, did not — a
 * full socket buffer stops the batch as it stops a single send, and the
 * caller's transport resends — or -1 when none did. */
long long nurl_udp_send_batch(long long handle, const char *buf, const long long *lens,
                              const char *addrs, long long count) {
    NurlUdp *h = (NurlUdp*)(uintptr_t)handle;
    if (!h) return -1;
    if (h->fd == NURL_INVALID_SOCK) { h->err_kind = NURL_NET_ERR_CLOSED; return -1; }
    if (count <= 0) return 0;
    if (!buf || !lens || !addrs) { h->err_kind = NURL_NET_ERR_WRITE; return -1; }
#if defined(__linux__)
    enum { NB = 64 };
    struct mmsghdr msgs[NB];
    struct iovec iov[NB];
    struct sockaddr_storage sa[NB];
    long long done = 0;
    const char *p = buf;
    while (done < count) {
        int m = 0;
        while (m < NB && done + m < count) {
            long long k = done + m;
            socklen_t sl = nurl__udp_addr_to_sa((const unsigned char*)addrs + 24 * k, h->family, &sa[m]);
            if (sl == 0 || lens[k] < 0) break;
            iov[m].iov_base = (void*)p;
            iov[m].iov_len = (size_t)lens[k];
            p += lens[k];
            memset(&msgs[m], 0, sizeof msgs[m]);
            msgs[m].msg_hdr.msg_name = &sa[m];
            msgs[m].msg_hdr.msg_namelen = sl;
            msgs[m].msg_hdr.msg_iov = &iov[m];
            msgs[m].msg_hdr.msg_iovlen = 1;
            m++;
        }
        if (m == 0) { h->err_kind = NURL_NET_ERR_WRITE; return done > 0 ? done : -1; }
        int r;
        do { r = sendmmsg(h->fd, msgs, (unsigned)m, MSG_NOSIGNAL); } while (r < 0 && errno == EINTR);
        if (r < 0) {
            h->err_kind = nurl__net_map_errno(errno, NURL_NET_ERR_WRITE);
            return done > 0 ? done : -1;
        }
        done += r;
        if (r < m) return done;
    }
    return done;
#else
    long long done = 0;
    const char *p = buf;
    for (long long k = 0; k < count; k++) {
        if (nurl_udp_send_addr(handle, p, lens[k], addrs + 24 * k) < 0) return done > 0 ? done : -1;
        p += lens[k];
        done++;
    }
    return done;
#endif
}

/* host:port → NurlUdpAddr. Numeric literals never touch a resolver;
 * names do (one getaddrinfo per call — the point is to call this once
 * per peer, not per packet). 0 on success, -1 otherwise. */
NURL_TLS_FN long long nurl_udp_addr_resolve(const char *host, long long port, char *addr_out) {
    if (!addr_out) return -1;
    memset(addr_out, 0, NURL_UDP_ADDR_LEN);
    if (!host || !*host || port < 0 || port > 65535) return -1;
#ifdef _WIN32
    if (!nurl__net_wsa_init()) return -1;
#endif
    char portstr[16];
    snprintf(portstr, sizeof(portstr), "%ld", (long)port);
    struct addrinfo hints, *res = NULL;
    memset(&hints, 0, sizeof(hints));
    hints.ai_family   = AF_UNSPEC;
    hints.ai_socktype = SOCK_DGRAM;
    if (nurl__resolve(host, portstr, &hints, &res, -1) != 0 || !res) {
        if (res) freeaddrinfo(res);
        return -1;
    }
    int rc = nurl__udp_addr_from_sa(res->ai_addr, (socklen_t)res->ai_addrlen,
                                    (unsigned char*)addr_out);
    freeaddrinfo(res);
    return rc;
}

/* NurlUdpAddr → heap "ip:port" / "[ip]:port" (caller nurl_frees). Pure
 * text codec, no resolver. Empty string for an empty address. */
char *nurl_udp_addr_format(const char *addr) {
    char out[80];
    nurl__udpaddr_format((const unsigned char*)addr, out, sizeof(out));
    return strdup(out);
}

/* setsockopt with an int value. `level` / `opt` are whatever
 * posix_const answered for SOL_SOCKET / IPPROTO_* / SO_* / IP_* /
 * UDP_* — a -1 from posix_const (option unknown on this platform) is
 * refused here rather than passed to the kernel as a real number. */
long long nurl_udp_setsockopt_int(long long handle, long long level,
                                  long long opt, long long val) {
    NurlUdp *h = (NurlUdp*)(uintptr_t)handle;
    if (!h || h->fd == NURL_INVALID_SOCK) {
        if (h) h->err_kind = NURL_NET_ERR_CLOSED;
        return -1;
    }
    if (level < 0 || opt < 0) {
        h->err_kind = NURL_NET_ERR_OTHER;
        return -1;
    }
    int v = (int)val;
    int rc = setsockopt(h->fd, (int)level, (int)opt,
                        (const char*)&v, (socklen_t)sizeof(v));
    if (rc != 0) {
#ifdef _WIN32
        h->err_kind = nurl__net_map_wsa(WSAGetLastError(), NURL_NET_ERR_OTHER);
#else
        h->err_kind = nurl__net_map_errno(errno, NURL_NET_ERR_OTHER);
#endif
        return -1;
    }
    h->err_kind = NURL_NET_ERR_OK;
    return 0;
}

NURL_TLS_FN char *nurl_dns_reverse(const char *ip) {
#ifdef _WIN32
    if (!nurl__net_wsa_init()) return strdup("");
#endif
    if (!ip || !*ip) return strdup("");
    int fam = AF_UNSPEC;
    struct sockaddr_storage sa;
    socklen_t salen = 0;
    if (nurl__parse_numeric_addr(ip, &fam, &sa, &salen) != 0) return strdup("");
    /* Port doesn't matter for PTR — getnameinfo wants a non-zero sockaddr
     * to know the family + bytes. */
    char host[NI_MAXHOST] = {0};
    if (nurl__reverse((struct sockaddr*)&sa, salen, host, sizeof(host),
                      NI_NAMEREQD) != 0) return strdup("");
    return strdup(host);
}

#elif defined(NURL_WASM_NET)
/*
 * WASI has no socket layer of its own (preview1 can only accept on a
 * socket the host preopened), so the sockets come from the host as wasm
 * IMPORTS in the `nurl_net` module. Each function below is a thin
 * wrapper over one import, keeping the ABI the NURL side already
 * declares in stdlib/core/builtins.nu; the handle is the host's own
 * handle, opaque to the guest.
 *
 * Two properties make this safe to have in every build:
 *   • wasm-ld's --gc-sections drops a wrapper no one calls, and an
 *     import referenced by nothing is not emitted — so a module that
 *     never touches std/net.nu carries no `nurl_net` import at all and
 *     still runs on a plain WASI runtime.
 *   • A module that DOES open sockets now says so in its import
 *     section. That is the honest statement of what it needs; a host
 *     without sockets refuses to instantiate it instead of pretending
 *     every connect failed.
 *
 * TLS needs nothing here: stdlib's TLS 1.3 is pure NURL and runs inside
 * the guest over these plaintext sockets.
 *
 * Strings that the host produces (peer/local address, DNS answers) are
 * written into a caller-supplied buffer and the import returns the
 * length — the host cannot allocate in the guest's linear memory.
 */

#define NURL_NET_IMPORT(nm) \
    __attribute__((import_module("nurl_net"), import_name(nm)))

NURL_NET_IMPORT("tcp_listen")   extern long long nurl__ni_tcp_listen(const char*, long long, long long);
NURL_NET_IMPORT("tcp_connect")  extern long long nurl__ni_tcp_connect(const char*, long long);
NURL_NET_IMPORT("tcp_accept")   extern long long nurl__ni_tcp_accept(long long);
NURL_NET_IMPORT("tcp_read")     extern long long nurl__ni_tcp_read(long long, const char*, long long);
NURL_NET_IMPORT("tcp_write")    extern long long nurl__ni_tcp_write(long long, const char*, long long);
NURL_NET_IMPORT("tcp_close")    extern void      nurl__ni_tcp_close(long long);
NURL_NET_IMPORT("tcp_shutdown") extern void      nurl__ni_tcp_shutdown(long long);
NURL_NET_IMPORT("tcp_err_kind") extern long long nurl__ni_tcp_err_kind(long long);
NURL_NET_IMPORT("tcp_set_timeout") extern void   nurl__ni_tcp_set_timeout(long long, long long);
NURL_NET_IMPORT("tcp_set_send_buffer") extern long long nurl__ni_tcp_set_send_buffer(long long, long long);
NURL_NET_IMPORT("tcp_timeout_ms")  extern long long nurl__ni_tcp_timeout_ms(long long);
NURL_NET_IMPORT("tcp_set_write_deadline") extern void nurl__ni_tcp_set_write_deadline(long long, long long);
NURL_NET_IMPORT("tcp_write_deadline") extern long long nurl__ni_tcp_write_deadline(long long);
NURL_NET_IMPORT("tcp_write_wait_ms") extern long long nurl__ni_tcp_write_wait_ms(long long);
NURL_NET_IMPORT("tcp_write_nowait") extern long long nurl__ni_tcp_write_nowait(long long, const char*, long long);
NURL_NET_IMPORT("tcp_wait_io") extern long long nurl__ni_tcp_wait_io(long long, long long, long long);
NURL_NET_IMPORT("tcp_read_nowait") extern long long nurl__ni_tcp_read_nowait(long long, const char*, long long);
NURL_NET_IMPORT("tcp_peer_addr")   extern long long nurl__ni_tcp_peer_addr(long long, char*, long long);
NURL_NET_IMPORT("tcp_local_addr")  extern long long nurl__ni_tcp_local_addr(long long, char*, long long);
NURL_NET_IMPORT("tcp_get_fd")      extern long long nurl__ni_tcp_get_fd(long long);
NURL_NET_IMPORT("tcp_set_nonblock") extern void  nurl__ni_tcp_set_nonblock(long long, long long);
NURL_NET_IMPORT("tcp_ref")      extern void      nurl__ni_tcp_ref(long long);
NURL_NET_IMPORT("tcp_unref")    extern void      nurl__ni_tcp_unref(long long);

NURL_NET_IMPORT("udp_bind")     extern long long nurl__ni_udp_bind(const char*, long long);
NURL_NET_IMPORT("udp_connect")  extern long long nurl__ni_udp_connect(long long, const char*, long long);
NURL_NET_IMPORT("udp_send")     extern long long nurl__ni_udp_send(long long, const char*, long long);
NURL_NET_IMPORT("udp_recv")     extern long long nurl__ni_udp_recv(long long, char*, long long);
NURL_NET_IMPORT("udp_send_to")  extern long long nurl__ni_udp_send_to(long long, const char*, long long, const char*, long long);
NURL_NET_IMPORT("udp_recv_from") extern long long nurl__ni_udp_recv_from(long long, char*, long long);
NURL_NET_IMPORT("udp_close")    extern void      nurl__ni_udp_close(long long);
NURL_NET_IMPORT("udp_err_kind") extern long long nurl__ni_udp_err_kind(long long);
NURL_NET_IMPORT("udp_peer_addr")  extern long long nurl__ni_udp_peer_addr(long long, char*, long long);
NURL_NET_IMPORT("udp_local_addr") extern long long nurl__ni_udp_local_addr(long long, char*, long long);
NURL_NET_IMPORT("udp_set_timeout")  extern void   nurl__ni_udp_set_timeout(long long, long long);
NURL_NET_IMPORT("udp_set_nonblock") extern void   nurl__ni_udp_set_nonblock(long long, long long);
NURL_NET_IMPORT("udp_family")   extern long long nurl__ni_udp_family(long long);
NURL_NET_IMPORT("udp_get_fd")   extern long long nurl__ni_udp_get_fd(long long);
NURL_NET_IMPORT("udp_set_broadcast") extern long long nurl__ni_udp_set_broadcast(long long, long long);
NURL_NET_IMPORT("udp_join_group")    extern long long nurl__ni_udp_join_group(long long, const char*, const char*);
NURL_NET_IMPORT("udp_leave_group")   extern long long nurl__ni_udp_leave_group(long long, const char*, const char*);
NURL_NET_IMPORT("udp_set_multicast_ttl")  extern long long nurl__ni_udp_set_multicast_ttl(long long, long long);
NURL_NET_IMPORT("udp_set_multicast_loop") extern long long nurl__ni_udp_set_multicast_loop(long long, long long);

NURL_NET_IMPORT("dns_resolve")      extern long long nurl__ni_dns_resolve(const char*, char*, long long);
NURL_NET_IMPORT("dns_resolve_port") extern long long nurl__ni_dns_resolve_port(const char*, long long, char*, long long);
NURL_NET_IMPORT("dns_reverse")      extern long long nurl__ni_dns_reverse(const char*, char*, long long);

/* An address is at most "[<45-char v6>]:65535"; DNS answers are a
 * comma-joined list, so give those room and truncate rather than grow. */
#define NURL_NET_ADDR_CAP 128
#define NURL_NET_DNS_CAP  2048

static char *nurl__net_take(const char *buf, long long n) {
    if (n < 0) n = 0;
    char *out = (char*)malloc((size_t)n + 1);
    if (!out) return NULL;
    if (n > 0) memcpy(out, buf, (size_t)n);
    out[n] = 0;
    return out;
}

long long nurl_tcp_listen(const char *host, long long port, long long backlog) {
    return nurl__ni_tcp_listen(host ? host : "", port, backlog);
}
/* The host import takes no socket options: SO_REUSEPORT is not available. */
long long nurl_tcp_listen_opts(const char *host, long long port, long long backlog, long long flags) {
    (void)flags;
    return nurl_tcp_listen(host, port, backlog);
}
/* The TLS listener is the pure-NURL stack over a plaintext socket
 * (std/net.nu builds the handshake itself); the PEM arguments are the
 * NURL side's business, not the host's. */
long long nurl_tcp_listen_tls(const char *host, long long port, long long backlog,
                              const char *cert, const char *key) {
    (void)cert; (void)key;
    return nurl__ni_tcp_listen(host ? host : "", port, backlog);
}
long long nurl_tcp_connect(const char *host, long long port) {
    return nurl__ni_tcp_connect(host ? host : "", port);
}
/* The bridge has no deadline argument: a wasm guest is one thread, the
 * host's connect is the host's business. The timeout is accepted and
 * ignored rather than refused, so portable code links. */
long long nurl_tcp_connect_ms(const char *host, long long port, long long ms) {
    (void)ms;
    return nurl__ni_tcp_connect(host ? host : "", port);
}
long long nurl_tcp_accept(long long listener) { return nurl__ni_tcp_accept(listener); }
long long nurl_tcp_read(long long h, const char *buf, long long n) {
    return nurl__ni_tcp_read(h, buf, n);
}
long long nurl_tcp_write(long long h, const char *buf, long long n) {
    return nurl__ni_tcp_write(h, buf, n);
}
/* The bridge has no vectored write, and adding an import would refuse
 * to instantiate every module on a host that predates it. Compose it
 * from two writes under nurl_tcp_write2's contract: the count covers
 * both segments, and a short first segment is a short total. */
long long nurl_tcp_write2(long long h, const char *b1, long long n1,
                          const char *b2, long long n2) {
    if (n1 < 0) n1 = 0;
    if (n2 < 0) n2 = 0;
    if (n1 == 0) return nurl__ni_tcp_write(h, b2, n2);
    long long w1 = nurl__ni_tcp_write(h, b1, n1);
    if (w1 < n1 || n2 == 0) return w1;
    long long w2 = nurl__ni_tcp_write(h, b2, n2);
    return w2 < 0 ? w1 : w1 + w2;
}
void nurl_tcp_close(long long h)    { nurl__ni_tcp_close(h); }
void nurl_tcp_shutdown(long long h) { nurl__ni_tcp_shutdown(h); }
/* No host import shuts a connection: a drain falls back to its deadline. */
void nurl_tcp_conn_shutdown(long long h, long long both) { (void)h; (void)both; }
long long nurl_tcp_finish(long long h) { (void)h; return 0; }
long long nurl_tcp_err_kind(long long h) { return nurl__ni_tcp_err_kind(h); }
/* Borrowed, as on every other platform: valid until the next call. */
const char *nurl_tcp_peer_addr(long long h) {
    static char buf[NURL_NET_ADDR_CAP];
    long long n = nurl__ni_tcp_peer_addr(h, buf, (long long)sizeof(buf) - 1);
    if (n < 0) n = 0;
    buf[n] = 0;
    return buf;
}
char *nurl_tcp_local_addr(long long h) {
    char buf[NURL_NET_ADDR_CAP];
    long long n = nurl__ni_tcp_local_addr(h, buf, (long long)sizeof(buf));
    return nurl__net_take(buf, n);
}
/* The bridge has no call that looks into a host listener's queue: -1,
 * "cannot tell", which callers read as "no answer" rather than "no". */
long long nurl_tcp_listener_pending(long long h, long long ms) { (void)h; (void)ms; return -1; }
void nurl_tcp_set_timeout(long long h, long long ms) { nurl__ni_tcp_set_timeout(h, ms); }
long long nurl_tcp_set_send_buffer(long long h, long long bytes) { return nurl__ni_tcp_set_send_buffer(h, bytes); }
long long nurl_tcp_timeout_ms(long long h)           { return nurl__ni_tcp_timeout_ms(h); }
void nurl_tcp_set_write_deadline(long long h, long long ns) { nurl__ni_tcp_set_write_deadline(h, ns); }
long long nurl_tcp_write_deadline(long long h) { return nurl__ni_tcp_write_deadline(h); }
long long nurl_tcp_write_wait_ms(long long h) { return nurl__ni_tcp_write_wait_ms(h); }
long long nurl_tcp_write_nowait(long long h, const char *buf, long long n) { return nurl__ni_tcp_write_nowait(h, buf, n); }
long long nurl_tcp_wait_io(long long h, long long events, long long ms) { return nurl__ni_tcp_wait_io(h, events, ms); }
long long nurl_tcp_read_nowait(long long h, const char *buf, long long n) { return nurl__ni_tcp_read_nowait(h, buf, n); }
long long nurl_tcp_get_fd(long long h)                { return nurl__ni_tcp_get_fd(h); }
/* No kTLS here: std/tls.nu keeps its userspace record layer. */
long long nurl_ktls_supported(void) { return 0; }
long long nurl_ktls_set(long long h, long long dir, long long cipher,
                        const char *key, const char *iv, long long seq) {
    (void)h; (void)dir; (void)cipher; (void)key; (void)iv; (void)seq; return -1;
}
long long nurl_ktls_send(long long h, long long rtype, const char *buf, long long n) {
    (void)h; (void)rtype; (void)buf; (void)n; return -1;
}
long long nurl_ktls_recv(long long h, const char *buf, long long n, long long nowait) {
    (void)h; (void)buf; (void)n; (void)nowait; return -1;
}
long long nurl_ktls_rtype(long long h) { (void)h; return 0; }
long long nurl_tcp_sendfile(long long h, long long fd, long long off, long long n) {
    (void)h; (void)fd; (void)off; (void)n; return -2;
}
void nurl_tcp_set_nonblock(long long h, long long on) { nurl__ni_tcp_set_nonblock(h, on); }
void nurl_tcp_ref(long long h)                        { nurl__ni_tcp_ref(h); }
void nurl_tcp_unref(long long h)                      { nurl__ni_tcp_unref(h); }

long long nurl_udp_bind(const char *h, long long p) {
    return nurl__ni_udp_bind(h ? h : "", p);
}
/* The host import takes no socket options: SO_REUSEPORT is not available. */
long long nurl_udp_bind_opts(const char *h, long long p, long long flags) {
    (void)flags;
    return nurl__ni_udp_bind(h ? h : "", p);
}
long long nurl_udp_connect(long long h, const char *host, long long p) {
    return nurl__ni_udp_connect(h, host ? host : "", p);
}
long long nurl_udp_send_to(long long h, const char *b, long long n,
                           const char *host, long long p) {
    return nurl__ni_udp_send_to(h, b, n, host ? host : "", p);
}
long long nurl_udp_recv_from(long long h, char *b, long long n) {
    return nurl__ni_udp_recv_from(h, b, n);
}
long long nurl_udp_send(long long h, const char *b, long long n) {
    return nurl__ni_udp_send(h, b, n);
}
long long nurl_udp_recv(long long h, char *b, long long n) {
    return nurl__ni_udp_recv(h, b, n);
}
const char *nurl_udp_peer_addr(long long h) {
    static char buf[NURL_NET_ADDR_CAP];
    long long n = nurl__ni_udp_peer_addr(h, buf, (long long)sizeof(buf) - 1);
    if (n < 0) n = 0;
    buf[n] = 0;
    return buf;
}
char *nurl_udp_local_addr(long long h) {
    char buf[NURL_NET_ADDR_CAP];
    long long n = nurl__ni_udp_local_addr(h, buf, (long long)sizeof(buf));
    return nurl__net_take(buf, n);
}
long long nurl_udp_err_kind(long long h)               { return nurl__ni_udp_err_kind(h); }
long long nurl_udp_get_fd(long long h)                 { return nurl__ni_udp_get_fd(h); }
long long nurl_udp_family(long long h)                 { return nurl__ni_udp_family(h); }
void nurl_udp_set_nonblock(long long h, long long on)  { nurl__ni_udp_set_nonblock(h, on); }
void nurl_udp_set_timeout(long long h, long long ms)   { nurl__ni_udp_set_timeout(h, ms); }
void nurl_udp_close(long long h)                       { nurl__ni_udp_close(h); }
/* The host has no half-close: the socket stays open until its last owner
 * closes it (nurl_udp_close). */
void nurl_udp_shutdown(long long h)                    { (void)h; }
long long nurl_udp_set_broadcast(long long h, long long on) { return nurl__ni_udp_set_broadcast(h, on); }
long long nurl_udp_join_group(long long h, const char *g, const char *i) {
    return nurl__ni_udp_join_group(h, g ? g : "", i ? i : "");
}
long long nurl_udp_leave_group(long long h, const char *g, const char *i) {
    return nurl__ni_udp_leave_group(h, g ? g : "", i ? i : "");
}
long long nurl_udp_set_multicast_ttl(long long h, long long t)   { return nurl__ni_udp_set_multicast_ttl(h, t); }
long long nurl_udp_set_multicast_loop(long long h, long long on) { return nurl__ni_udp_set_multicast_loop(h, on); }

char *nurl_dns_resolve(const char *h) {
    char buf[NURL_NET_DNS_CAP];
    long long n = nurl__ni_dns_resolve(h ? h : "", buf, (long long)sizeof(buf));
    return nurl__net_take(buf, n);
}
char *nurl_dns_resolve_port(const char *h, long long p) {
    char buf[NURL_NET_DNS_CAP];
    long long n = nurl__ni_dns_resolve_port(h ? h : "", p, buf, (long long)sizeof(buf));
    return nurl__net_take(buf, n);
}
/* §18b-ii over the host bridge: the host only speaks "ip:port"
 * strings, so the address-carrying calls are the string calls plus
 * the NurlUdpAddr text codec. What they still save is the NURL-side
 * allocation per datagram; the per-packet cost of the bridge itself
 * is the host's. */
long long nurl_udp_recv_into(long long h, char *buf, long long cap, char *addr_out) {
    long long n = nurl__ni_udp_recv_from(h, buf, cap);
    if (n >= 0 && addr_out) {
        char peer[NURL_NET_ADDR_CAP];
        long long pn = nurl__ni_udp_peer_addr(h, peer, (long long)sizeof(peer) - 1);
        if (pn < 0) pn = 0;
        peer[pn] = 0;
        nurl__udpaddr_parse(peer, (unsigned char*)addr_out);
    }
    return n;
}
long long nurl_udp_send_addr(long long h, const char *b, long long n, const char *addr) {
    const unsigned char *a = (const unsigned char*)addr;
    if (!a || (a[0] != 4 && a[0] != 6)) return -1;
    char host[64];
    unsigned port = ((unsigned)a[2] << 8) | (unsigned)a[3];
    if (a[0] == 4) snprintf(host, sizeof(host), "%u.%u.%u.%u", a[4], a[5], a[6], a[7]);
    else {
        char full[80];
        nurl__udpaddr_format(a, full, sizeof(full));   /* "[ip]:port" */
        char *rb = strchr(full, ']');
        if (!rb) return -1;
        *rb = 0;
        snprintf(host, sizeof(host), "%s", full + 1);
    }
    return nurl__ni_udp_send_to(h, b, n, host, (long long)port);
}
/* The host import sends one datagram a call: the batch is a loop of them. */
long long nurl_udp_send_batch(long long h, const char *b, const long long *lens,
                              const char *addrs, long long count) {
    long long done = 0;
    for (long long k = 0; k < count; k++) {
        if (nurl_udp_send_addr(h, b, lens[k], addrs + 24 * k) < 0) return done > 0 ? done : -1;
        b += lens[k];
        done++;
    }
    return done;
}
long long nurl_udp_addr_resolve(const char *host, long long port, char *addr_out) {
    if (!addr_out) return -1;
    memset(addr_out, 0, NURL_UDP_ADDR_LEN);
    if (!host || !*host || port < 0 || port > 65535) return -1;
    unsigned char *a = (unsigned char*)addr_out;
    if (nurl__udpaddr_parse(host, a) != 0) {
        char buf[NURL_NET_DNS_CAP];
        long long n = nurl__ni_dns_resolve(host, buf, (long long)sizeof(buf) - 1);
        if (n <= 0) return -1;
        buf[n] = 0;
        char *comma = strchr(buf, ',');
        if (comma) *comma = 0;
        if (nurl__udpaddr_parse(buf, a) != 0) return -1;
    }
    a[2] = (unsigned char)(port >> 8);
    a[3] = (unsigned char)(port & 0xff);
    return 0;
}
char *nurl_udp_addr_format(const char *addr) {
    char out[80];
    nurl__udpaddr_format((const unsigned char*)addr, out, sizeof(out));
    return strdup(out);
}
long long nurl_udp_setsockopt_int(long long h, long long level, long long opt, long long val) {
    (void)h; (void)level; (void)opt; (void)val;
    return -1;   /* the bridge exposes no setsockopt; say so */
}

char *nurl_dns_reverse(const char *ip) {
    char buf[NURL_NET_ADDR_CAP];
    long long n = nurl__ni_dns_reverse(ip ? ip : "", buf, (long long)sizeof(buf));
    return nurl__net_take(buf, n);
}


#else  /* __wasi__ without the socket bridge — every call returns NetOther.
        * wasmbuilder links this variant unless the program actually uses
        * std/net.nu: a module with no socket call must not carry a
        * `nurl_net` import, or a runtime that does not provide one refuses
        * to instantiate it — which is exactly what happened to every
        * benchmark once --no-gc-sections stopped dropping the wrappers. */

long long nurl_tcp_listen(const char *host, long long port, long long backlog) {
    (void)host; (void)port; (void)backlog;
    return 0;
}
long long nurl_tcp_listen_opts(const char *host, long long port, long long backlog, long long flags) {
    (void)host; (void)port; (void)backlog; (void)flags;
    return 0;
}
long long nurl_tcp_listen_tls(const char *host, long long port, long long backlog,
                              const char *cert, const char *key) {
    (void)host; (void)port; (void)backlog; (void)cert; (void)key;
    return 0;
}
long long nurl_tcp_accept(long long listener) { (void)listener; return 0; }
long long nurl_tcp_read(long long h, const char *buf, long long n) {
    (void)h; (void)buf; (void)n; return -1;
}
long long nurl_tcp_write(long long h, const char *buf, long long n) {
    (void)h; (void)buf; (void)n; return -1;
}
long long nurl_tcp_write2(long long h, const char *b1, long long n1,
                          const char *b2, long long n2) {
    (void)h; (void)b1; (void)n1; (void)b2; (void)n2; return -1;
}
void nurl_tcp_close(long long h) { (void)h; }
void nurl_tcp_shutdown(long long h) { (void)h; }
void nurl_tcp_conn_shutdown(long long h, long long both) { (void)h; (void)both; }
long long nurl_tcp_finish(long long h) { (void)h; return 0; }
long long nurl_tcp_err_kind(long long h) { (void)h; return NURL_NET_ERR_OTHER; }
const char *nurl_tcp_peer_addr(long long h) { (void)h; return ""; }
char       *nurl_tcp_local_addr(long long h) { (void)h; return strdup(""); }
long long   nurl_tcp_listener_pending(long long h, long long ms) { (void)h; (void)ms; return -1; }
void nurl_tcp_set_timeout(long long h, long long ms) { (void)h; (void)ms; }
long long nurl_tcp_set_send_buffer(long long h, long long bytes) { (void)h; (void)bytes; return 8; }
/* Async-runtime hooks. The non-WASI variants live above the #else gate;
 * mirror them as no-ops here so wasm-ld doesn't fail with undefined
 * symbols for any example that imports the async/HTTP-server stack
 * (which references these unconditionally — they just never fire under
 * WASI because the underlying tcp_listen/_accept returned 0). */
long long nurl_tcp_get_fd(long long h)                 { (void)h; return -1; }
/* No kTLS here: std/tls.nu keeps its userspace record layer. */
long long nurl_ktls_supported(void) { return 0; }
long long nurl_ktls_set(long long h, long long dir, long long cipher,
                        const char *key, const char *iv, long long seq) {
    (void)h; (void)dir; (void)cipher; (void)key; (void)iv; (void)seq; return -1;
}
long long nurl_ktls_send(long long h, long long rtype, const char *buf, long long n) {
    (void)h; (void)rtype; (void)buf; (void)n; return -1;
}
long long nurl_ktls_recv(long long h, const char *buf, long long n, long long nowait) {
    (void)h; (void)buf; (void)n; (void)nowait; return -1;
}
long long nurl_ktls_rtype(long long h) { (void)h; return 0; }
long long nurl_tcp_sendfile(long long h, long long fd, long long off, long long n) {
    (void)h; (void)fd; (void)off; (void)n; return -2;
}
void nurl_tcp_set_nonblock(long long h, long long on)  { (void)h; (void)on; }
void nurl_tcp_ref(long long h)                         { (void)h; }
void nurl_tcp_unref(long long h)                       { (void)h; }

/* §18b / §18c WASI stubs — wasi-libc has no socket layer. */
long long nurl_udp_bind(const char *h, long long p) {
    (void)h; (void)p; return 0;
}
long long nurl_udp_bind_opts(const char *h, long long p, long long flags) {
    (void)h; (void)p; (void)flags; return 0;
}
long long nurl_udp_connect(long long h, const char *host, long long p) {
    (void)h; (void)host; (void)p; return -1;
}
long long nurl_udp_send_to(long long h, const char *b, long long n,
                           const char *host, long long p) {
    (void)h; (void)b; (void)n; (void)host; (void)p; return -1;
}
long long nurl_udp_recv_from(long long h, char *b, long long n) {
    (void)h; (void)b; (void)n; return -1;
}
long long nurl_udp_send(long long h, const char *b, long long n) {
    (void)h; (void)b; (void)n; return -1;
}
long long nurl_udp_recv(long long h, char *b, long long n) {
    (void)h; (void)b; (void)n; return -1;
}
const char *nurl_udp_peer_addr(long long h)            { (void)h; return ""; }
char       *nurl_udp_local_addr(long long h)           { (void)h; return strdup(""); }
long long nurl_udp_err_kind(long long h)               { (void)h; return NURL_NET_ERR_OTHER; }
long long nurl_udp_get_fd(long long h)                 { (void)h; return -1; }
long long nurl_udp_family(long long h)                 { (void)h; return -1; }
void nurl_udp_set_nonblock(long long h, long long on)  { (void)h; (void)on; }
void nurl_udp_set_timeout(long long h, long long ms)   { (void)h; (void)ms; }
void nurl_udp_close(long long h)                       { (void)h; }
void nurl_udp_shutdown(long long h)                    { (void)h; }
long long nurl_udp_set_broadcast(long long h, long long on)            { (void)h; (void)on; return -1; }
long long nurl_udp_join_group(long long h, const char *g, const char *i){ (void)h; (void)g; (void)i; return -1; }
long long nurl_udp_leave_group(long long h, const char *g, const char *i){ (void)h; (void)g; (void)i; return -1; }
long long nurl_udp_set_multicast_ttl(long long h, long long t)         { (void)h; (void)t; return -1; }
long long nurl_udp_set_multicast_loop(long long h, long long on)       { (void)h; (void)on; return -1; }
char *nurl_dns_resolve(const char *h)                  { (void)h; return strdup(""); }
char *nurl_dns_resolve_port(const char *h, long long p){ (void)h; (void)p; return strdup(""); }
char *nurl_dns_reverse(const char *ip)                 { (void)ip; return strdup(""); }
long long nurl_udp_recv_into(long long h, char *b, long long cap, char *addr_out) {
    (void)h; (void)b; (void)cap; (void)addr_out; return -1;
}
long long nurl_udp_send_addr(long long h, const char *b, long long n, const char *addr) {
    (void)h; (void)b; (void)n; (void)addr; return -1;
}
long long nurl_udp_send_batch(long long h, const char *b, const long long *lens,
                              const char *addrs, long long count) {
    (void)h; (void)b; (void)lens; (void)addrs; (void)count; return -1;
}
long long nurl_udp_addr_resolve(const char *host, long long port, char *addr_out) {
    (void)host; (void)port; if (addr_out) memset(addr_out, 0, NURL_UDP_ADDR_LEN); return -1;
}
char *nurl_udp_addr_format(const char *addr) {
    char out[80];
    nurl__udpaddr_format((const unsigned char*)addr, out, sizeof(out));
    return strdup(out);
}
long long nurl_udp_setsockopt_int(long long h, long long level, long long opt, long long val) {
    (void)h; (void)level; (void)opt; (void)val; return -1;
}


/* These two were missing from the original stub set, which is why they
 * leaked out as `env` imports and made even a socket-free program need a
 * host that could answer them. */
long long nurl_tcp_connect(const char *host, long long port) {
    (void)host; (void)port; return 0;
}
long long nurl_tcp_connect_ms(const char *host, long long port, long long ms) {
    (void)host; (void)port; (void)ms; return 0;
}
long long nurl_tcp_timeout_ms(long long h) { (void)h; return 0; }
void nurl_tcp_set_write_deadline(long long h, long long ns) { (void)h; (void)ns; }
long long nurl_tcp_write_deadline(long long h) { (void)h; return 0; }
long long nurl_tcp_write_wait_ms(long long h) { (void)h; return 0; }
long long nurl_tcp_write_nowait(long long h, const char *buf, long long n) { (void)h; (void)buf; (void)n; return -1; }
long long nurl_tcp_wait_io(long long h, long long events, long long ms) { (void)h; (void)events; (void)ms; return -1; }
long long nurl_tcp_read_nowait(long long h, const char *buf, long long n) { (void)h; (void)buf; (void)n; return -1; }
#endif /* __wasi__ guard for §18 */


/* The block of context-local values (runtime_context.c) of a thread
 * outside fibers. */
static __thread void *nurl__thread_locals;

/* ── §19  Thread by-value trampolines + WASI pthread stubs ────── */
/*
 * Thread/mutex/cond surface is pure NURL (stdlib/std/thread.nu) over
 * libpthread (winpthreads on mingw). What remains here:
 *
 *   • nurl_pthread_join_ptr / _detach_ptr — pthread_t passes by value;
 *     on winpthreads it's a 16-byte struct that NURL's &-FFI can't
 *     express, so these tiny trampolines deref a pointer instead.
 *   • WASI pthread shims — wasi-libc has no threads; spawn fails
 *     (NURL surfaces ThreadCreate), mutex/cond ops succeed silently.
 *
 * NURL closure → pthread_create: the closure compiles to
 * `void(*)(void *env)`; pthread expects `void *(*)(void *)`. The
 * return-value mismatch is harmless under SysV / aarch64 / riscv64
 * because join() always discards the return through a throwaway slot.
 */

#if !defined(__wasi__)

int nurl_pthread_join_ptr(pthread_t *t) {
    if (!t) return -1;
    void *rv = NULL;
    return pthread_join(*t, &rv);
}

void nurl_pthread_detach_ptr(pthread_t *t) {
    if (t) pthread_detach(*t);
}

/* A bounded wait counts time that passes, not the time of day: setting
 * the wall clock (NTP, an administrator, a virtual machine that resumes)
 * neither ends a wait nor makes one last. A POSIX condvar has its clock
 * from the attributes it is made with, and that is the wall clock unless
 * they say otherwise, so every condvar with a bounded wait on it is made
 * here. Darwin and winpthreads have a relative wait instead.
 * 0, or an error number and there is no condvar. */
static int nurl__cond_init(pthread_cond_t *cv) {
#  if defined(_WIN32) || defined(__APPLE__)
    return pthread_cond_init(cv, NULL);
#  else
    pthread_condattr_t a;
    int rc = pthread_condattr_init(&a);
    if (rc) return rc;
    rc = pthread_condattr_setclock(&a, CLOCK_MONOTONIC);
    if (!rc) rc = pthread_cond_init(cv, &a);
    pthread_condattr_destroy(&a);
    return rc;
#  endif
}

/* Wait on a condvar of nurl__cond_init's for at most `ms` milliseconds
 * (< 0: no bound). 1 = signalled (or a spurious wake — the caller
 * re-checks its predicate either way), 0 = timed out. */
int nurl_cond_wait_ms(void *cv, void *m, long long ms) {
    if (ms < 0) return pthread_cond_wait((pthread_cond_t *)cv, (pthread_mutex_t *)m) == 0;
#  ifdef NURL_WIN32_PTHREAD_SHIM
    /* The shim's condvar is a Win32 CONDITION_VARIABLE over an SRW lock,
     * whose wait already takes a relative timeout in ms (INFINITE is
     * reserved, so clamp just below it). Windows counts that in ticks of
     * up to 15.6 ms, the one under way as a whole one, so a wait can end
     * early by most of a tick: it has timed out once the time has passed. */
    if (ms >= (long long)INFINITE) ms = (long long)INFINITE - 1;
    long long end = nurl_monotonic_ns() + ms * 1000000LL;
    for (;;) {
        if (SleepConditionVariableSRW((pthread_cond_t *)cv, (pthread_mutex_t *)m, (DWORD)ms, 0)) return 1;
        if (GetLastError() != ERROR_TIMEOUT) return 1;
        long long left = end - nurl_monotonic_ns();
        if (left <= 0) return 0;
        ms = (left + 999999LL) / 1000000LL;
    }
#  elif defined(_WIN32) || defined(__APPLE__)
    struct timespec ts = { (time_t)(ms / 1000), (long)((ms % 1000) * 1000000L) };
    return pthread_cond_timedwait_relative_np((pthread_cond_t *)cv, (pthread_mutex_t *)m, &ts) != ETIMEDOUT;
#  else
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    ts.tv_sec += (time_t)(ms / 1000);
    ts.tv_nsec += (long)((ms % 1000) * 1000000L);
    if (ts.tv_nsec >= 1000000000L) { ts.tv_sec += 1; ts.tv_nsec -= 1000000000L; }
    return pthread_cond_timedwait((pthread_cond_t *)cv, (pthread_mutex_t *)m, &ts) != ETIMEDOUT;
#  endif
}

/* std/thread.nu's Cond (NurlFCond, runtime_core.c): a condition variable
 * a fiber can wait on. A fiber that waited on the pthread condvar would
 * stop its worker thread — and every fiber on that worker, the one that
 * would signal included: two fibers sharing a Locked on one worker
 * deadlocked as soon as the holder parked on I/O (agora #255). So a
 * fiber parks instead, the way the unikernel's pthread_cond_wait already
 * parks its coroutines (runtime_bare.c §9), and threads keep the pthread
 * condvar; fibers and threads may wait on one Cond.
 *
 * The parked fibers are a FIFO of nodes on their own stacks, under a
 * spinlock of the Cond's own: a waker need not hold the caller's mutex
 * (POSIX lets cond_signal run without it), so the caller's mutex cannot
 * guard the list. The park is the race-safe timed one
 * (nurl_fiber_park_with_mutex_ms): the caller's mutex is released after
 * the swap-out, a wake that comes before the park completes is not lost,
 * and a deadline and a wake race for the fiber in the runtime, which
 * makes it runnable exactly once. A waker takes a node off the list and
 * wakes its fiber with the spinlock held, and a waiter takes the spinlock
 * before it leaves, so a node — and its fiber — are alive for as long as
 * any waker can reach them. Nothing waits on a lock while holding the
 * spinlock except the runtime's own park lock inside nurl_fiber_wake,
 * which never takes this one. */
long long nurl_fiber_park_with_mutex_ms(long long mutex_h, long long timeout_ms);
long long nurl_fiber_park_io_with_mutex_ms(long long mutex_h, long long fd,
                                          long long events, long long timeout_ms);
long long nurl_fiber_wake(long long fiber_h);

typedef struct NurlFCondWaiter {
    long long               fiber;
    struct NurlFCondWaiter *next, *prev;
    int                     queued;   /* on the list; cleared by its waker */
} NurlFCondWaiter;

/* Held for a few pointer moves and a wake. Spin briefly, then give the
 * CPU back: the holder's thread may have been descheduled by the OS. */
static void nurl__fcond_lock(NurlFCond *c) {
    int spins = 0;
    while (__atomic_exchange_n(&c->lk, 1, __ATOMIC_ACQUIRE)) {
        while (__atomic_load_n(&c->lk, __ATOMIC_RELAXED)) {
            if (++spins < 64) {
#if defined(__x86_64__) || defined(__i386__)
                __builtin_ia32_pause();
#elif defined(__aarch64__)
                __asm__ __volatile__("yield");
#endif
            } else {
#ifdef _WIN32
                SwitchToThread();
#else
                sched_yield();
#endif
            }
        }
    }
}

static void nurl__fcond_unlock(NurlFCond *c) {
    __atomic_store_n(&c->lk, 0, __ATOMIC_RELEASE);
}

/* Lock held. head is also read without it (nurl__fcond_has_fibers). */
static void nurl__fcond_unlink(NurlFCond *c, NurlFCondWaiter *w) {
    if (w->prev) w->prev->next = w->next;
    else         __atomic_store_n(&c->head, (void *)w->next, __ATOMIC_RELEASE);
    if (w->next) w->next->prev = w->prev;
    else         c->tail = w->prev;
    w->next = w->prev = NULL;
    w->queued = 0;
}

/* Is a fiber waiting? Read without the lock: a waiter queues itself with
 * the caller's mutex held, so a waker that holds it too cannot miss one,
 * and one that does not is not promised to (POSIX's own rule). The
 * common signal, with no fiber waiting, costs this one load. */
static int nurl__fcond_has_fibers(NurlFCond *c) {
    return __atomic_load_n(&c->head, __ATOMIC_ACQUIRE) != NULL;
}

int nurl_fcond_init(void *cp) {
    NurlFCond *c = (NurlFCond *)cp;
    if (!c) return 22;
    c->lk = 0;
    c->head = c->tail = NULL;
    /* (libc had nothing left to make it of. A Cond or a Locked half made
     * would be waited on.) */
    if (nurl__cond_init(&c->cv) != 0) nurl__oom(sizeof c->cv);
    return 0;
}

int nurl_fcond_destroy(void *cp) {
    NurlFCond *c = (NurlFCond *)cp;
    if (!c) return 22;
    return pthread_cond_destroy(&c->cv);
}

/* Wait on `cp` with the caller's mutex `mp` held, for at most `ms`
 * milliseconds (< 0: no bound); `mp` is held again on return. 1 woken
 * (or spuriously — the caller loops on its predicate), 0 timed out. */
NURL_TLS_FN int nurl_fcond_wait_ms(void *cp, void *mp, long long ms) {
    NurlFCond *c = (NurlFCond *)cp;
    long long f = nurl_fiber_current();
    if (f) {
        NurlFCondWaiter w;
        w.fiber = f;
        w.next = NULL;
        w.queued = 1;
        nurl__fcond_lock(c);
        w.prev = (NurlFCondWaiter *)c->tail;
        if (w.prev) w.prev->next = &w;
        else        __atomic_store_n(&c->head, (void *)&w, __ATOMIC_RELEASE);
        c->tail = &w;
        nurl__fcond_unlock(c);
        long long rc = nurl_fiber_park_with_mutex_ms((long long)(uintptr_t)mp, ms);
        /* Woken: the waker took the node off. Timed out: it is still on —
         * unless a waker took it and lost the race to the deadline, in
         * which case that waker is inside this lock now, and the node
         * must outlive it. */
        nurl__fcond_lock(c);
        if (w.queued) nurl__fcond_unlink(c, &w);
        nurl__fcond_unlock(c);
        if (rc >= 0) {
            pthread_mutex_lock((pthread_mutex_t *)mp);
            return rc > 0;
        }
        /* -1: no fiber backend after all; the mutex is still held. */
    }
    return nurl_cond_wait_ms(&c->cv, mp, ms);
}

/* Wake the oldest fiber waiting, if one is; 1 when one woke. One whose
 * deadline claimed it first is on its way back anyway, and the wake goes
 * to the next. Lock held. */
static int nurl__fcond_wake_fiber(NurlFCond *c) {
    NurlFCondWaiter *w;
    while ((w = (NurlFCondWaiter *)c->head) != NULL) {
        nurl__fcond_unlink(c, w);
        if (nurl_fiber_wake(w->fiber)) return 1;
    }
    return 0;
}

int nurl_fcond_signal(void *cp) {
    NurlFCond *c = (NurlFCond *)cp;
    if (!c) return 22;
    if (nurl__fcond_has_fibers(c)) {
        nurl__fcond_lock(c);
        int woke = nurl__fcond_wake_fiber(c);
        nurl__fcond_unlock(c);
        if (woke) return 0;
    }
    return pthread_cond_signal(&c->cv);
}

int nurl_fcond_broadcast(void *cp) {
    NurlFCond *c = (NurlFCond *)cp;
    if (!c) return 22;
    if (nurl__fcond_has_fibers(c)) {
        nurl__fcond_lock(c);
        while (nurl__fcond_wake_fiber(c)) {}
        nurl__fcond_unlock(c);
    }
    return pthread_cond_broadcast(&c->cv);
}

#elif defined(__wasm_atomics__)  /* WASI + the threads proposal */
/*
 * wasi-threads, guest side. wasi-libc ships no pthread implementation
 * for this target, so the whole surface stdlib/std/thread.nu declares is
 * built here on the two things the proposal does give us: the
 * `wasi.thread-spawn` import, and atomics on shared linear memory.
 *
 * Spawning: the guest allocates the new thread's stack and start block,
 * hands the block to the host, and the host gives the thread a fresh
 * instance of this module — its own stacks and globals — over the same
 * memory, with `__stack_pointer` set from the block. That last part is
 * the host's job because C cannot assign a wasm global; everything else
 * is here.
 *
 * Mutex and condvar are the textbook futex pair over
 * memory.atomic.wait32 / notify. Join is the same futex on a done flag.
 */

#include <stdatomic.h>
#include <stdint.h>

__attribute__((import_module("wasi"), import_name("thread-spawn")))
extern int32_t __nurl_wasi_thread_spawn(void *start_arg);

/* 1 MiB per thread, matching the default the main stack gets. Keep the
 * field order: the host reads stack_top at offset 8. */
#define NURL_WASM_TSTACK (8 * 1024 * 1024)

typedef struct NurlWasmThread {
    int32_t          fn;          /* 0: void *(*)(void *) */
    int32_t          arg;         /* 4 */
    int32_t          stack_top;   /* 8: the host sets __stack_pointer here */
    int32_t          tid;         /* 12 */
    _Atomic int32_t  done;        /* 16 */
    int32_t          ret;         /* 20 */
    int32_t          stack_base;  /* 24: freed by join */
} NurlWasmThread;

static void nurl__wait32(_Atomic int32_t *addr, int32_t expected) {
    __builtin_wasm_memory_atomic_wait32((int32_t*)addr, expected, -1);
}

static void nurl__wake(_Atomic int32_t *addr, int32_t count) {
    __builtin_wasm_memory_atomic_notify((int32_t*)addr, count);
}

/*
 * The host calls this on the new thread with the block it was given.
 *
 * The entry point is called as `void (*)(void *)`, which is the shape a
 * NURL closure compiles to — and on this target that is the only thing
 * that ever reaches pthread_create (stdlib/std/thread.nu decomposes the
 * closure into fn + env). Elsewhere the mismatch with POSIX's
 * `void *(*)(void *)` is harmless because the caller discards the
 * return; wasm type-checks call_indirect exactly, so here it is not a
 * matter of taste: calling it with the POSIX shape traps with a
 * signature mismatch before the thread body runs.
 */
/* wasm-ld synthesises this when the module has thread-local data; each
 * thread gets its own block or every `__thread` variable — errno among
 * them — would be one shared word. */
extern void __wasm_init_tls(void *);
extern void nurl_eprint(const char *);

__attribute__((export_name("wasi_thread_start")))
void wasi_thread_start(int32_t tid, void *start_arg) {
    NurlWasmThread *ts = (NurlWasmThread*)start_arg;
    ts->tid = tid;
    {
        size_t tls_size = __builtin_wasm_tls_size();
        if (tls_size) {
            size_t tls_align = __builtin_wasm_tls_align();
            if (tls_align < 16) tls_align = 16;
            unsigned char *raw = (unsigned char*)malloc(tls_size + tls_align);
            if (raw) {
                uintptr_t base = ((uintptr_t)raw + tls_align - 1) & ~(uintptr_t)(tls_align - 1);
                __wasm_init_tls((void*)base);
            }
        }
    }
    void (*entry)(void*) = (void (*)(void*))(uintptr_t)ts->fn;
    entry((void*)(uintptr_t)ts->arg);
    nurl__stash_thread_flush(NULL);
    nurl_cc_context_end();
    {
        const unsigned char *guard = (const unsigned char*)(uintptr_t)ts->stack_base;
        int broken = 0;
        for (int i = 0; i < 4096; i++) if (guard[i] != 0xA5) { broken = 1; break; }
        if (broken) nurl_eprint("nurl: wasm thread stack overflow (canary broken)\n");
    }
    ts->ret = 0;
    atomic_store(&ts->done, 1);
    nurl__wake(&ts->done, -1);
}

int pthread_create(void *t, void *a, void *start, void *arg) {
    (void)a;
    if (!t || !start) return 22;  /* EINVAL */
    NurlWasmThread *ts = (NurlWasmThread*)calloc(1, sizeof *ts);
    if (!ts) return 11;  /* EAGAIN */
    /* wasm has no guard page, so a stack that runs off its end writes
     * into whatever heap block sits below it and the damage shows up
     * somewhere else entirely. A canary under the stack turns that into
     * a diagnosis instead of a mystery. */
    unsigned char *stack = (unsigned char*)malloc(NURL_WASM_TSTACK + 4096);
    if (!stack) { free(ts); return 11; }
    memset(stack, 0xA5, 4096);
    ts->fn         = (int32_t)(uintptr_t)start;
    ts->arg        = (int32_t)(uintptr_t)arg;
    ts->stack_base = (int32_t)(uintptr_t)stack;
    /* The stack grows down from the top, 16-byte aligned; the low 4 KiB
     * is the canary, so the usable stack starts above it. */
    ts->stack_top  = (int32_t)(((uintptr_t)stack + 4096 + NURL_WASM_TSTACK) & ~(uintptr_t)15);
    atomic_store(&ts->done, 0);
    if (__nurl_wasi_thread_spawn(ts) < 0) { free(stack); free(ts); return 11; }
    *(void**)t = ts;   /* pthread_t is this block's address */
    return 0;
}

int nurl_pthread_join_ptr(void *tp) {
    if (!tp) return -1;
    NurlWasmThread *ts = *(NurlWasmThread**)tp;
    if (!ts) return -1;
    while (atomic_load(&ts->done) == 0) nurl__wait32(&ts->done, 0);
    free((void*)(uintptr_t)ts->stack_base);
    free(ts);
    *(void**)tp = NULL;
    return 0;
}

/* Detach cannot free the block — the thread is still running out of it —
 * so it only forgets it. The stack is reclaimed when the process exits;
 * a thread that is never joined is a thread whose stack is live anyway. */
void nurl_pthread_detach_ptr(void *tp) { if (tp) *(void**)tp = NULL; }

/* 0 = free, 1 = held, 2 = held and someone is waiting. */
int pthread_mutex_init(void *m, void *a) {
    (void)a;
    if (m) atomic_store((_Atomic int32_t*)m, 0);
    return 0;
}

int pthread_mutex_lock(void *mp) {
    _Atomic int32_t *m = (_Atomic int32_t*)mp;
    if (!m) return 0;
    int32_t expected = 0;
    if (atomic_compare_exchange_strong(m, &expected, 1)) return 0;
    do {
        expected = 1;
        if (atomic_load(m) == 2 || atomic_compare_exchange_strong(m, &expected, 2))
            nurl__wait32(m, 2);
        expected = 0;
    } while (!atomic_compare_exchange_strong(m, &expected, 2));
    return 0;
}

int pthread_mutex_unlock(void *mp) {
    _Atomic int32_t *m = (_Atomic int32_t*)mp;
    if (!m) return 0;
    if (atomic_fetch_sub(m, 1) != 1) {
        atomic_store(m, 0);
        nurl__wake(m, 1);
    }
    return 0;
}

int pthread_mutex_destroy(void *m) { (void)m; return 0; }

/* A condvar is a sequence counter: a waiter reads it, drops the mutex,
 * and sleeps until the counter moves. */
int pthread_cond_init(void *c, void *a) {
    (void)a;
    if (c) atomic_store((_Atomic int32_t*)c, 0);
    return 0;
}

int pthread_cond_wait(void *cp, void *mp) {
    _Atomic int32_t *c = (_Atomic int32_t*)cp;
    if (!c) return 0;
    int32_t seq = atomic_load(c);
    pthread_mutex_unlock(mp);
    nurl__wait32(c, seq);
    pthread_mutex_lock(mp);
    return 0;
}

int pthread_cond_signal(void *cp) {
    _Atomic int32_t *c = (_Atomic int32_t*)cp;
    if (!c) return 0;
    atomic_fetch_add(c, 1);
    nurl__wake(c, 1);
    return 0;
}

/* The bounded wait: the same futex sleep with a timeout in ns. */
int nurl_cond_wait_ms(void *cp, void *mp, long long ms) {
    _Atomic int32_t *c = (_Atomic int32_t*)cp;
    if (!c) return 0;
    int32_t seq = atomic_load(c);
    pthread_mutex_unlock(mp);
    int r = __builtin_wasm_memory_atomic_wait32((int32_t*)c, seq,
                                                ms < 0 ? -1 : ms * 1000000LL);
    pthread_mutex_lock(mp);
    return r != 2;   /* 2 = timed out */
}

int pthread_cond_broadcast(void *cp) {
    _Atomic int32_t *c = (_Atomic int32_t*)cp;
    if (!c) return 0;
    atomic_fetch_add(c, 1);
    nurl__wake(c, -1);
    return 0;
}

int pthread_cond_destroy(void *c) { (void)c; return 0; }

/* ── the async runtime, as one thread per fiber ──────────────────
 *
 * stdlib's M:N runtime needs a stackful context switch, which wasm has
 * no way to express (the stack-switching proposal is not here yet). But
 * the API it exports does not actually require M:N — it requires that a
 * spawned body runs concurrently and that `runtime_run` returns when
 * they are all done. With wasi-threads that is a 1:1 backend: a fiber IS
 * a thread. Cheaper multiplexing can come later; correct concurrency is
 * what the relay, the HTTP server and every `spawn` in the stdlib are
 * actually asking for.
 *
 * The reactor stays stubbed on this target: sockets here are blocking,
 * so `nurl_reactor_wait_*` answering "not on a fiber" makes the async
 * paths take their blocking fallback, which is exactly right when each
 * fiber owns a thread.
 */

typedef struct NurlWasmFiber {
    void            (*fn)(void*);
    void             *env;
    int32_t           own_env;   /* free env after the body returns */
    int32_t           joinable;
    /* A joinable fiber's owners: its body and its handle (2). Detaching
     * drops the handle's; whichever is last frees the block. A join waits
     * for the thread, so it needs none. */
    _Atomic int32_t   refs;
    _Atomic int32_t   done;
    _Atomic int32_t   parked;    /* futex word for park/unpark */
    void             *tid;       /* pthread_t block, when joinable */
    struct NurlWfGroup *group;   /* the runtime_run that waits for it */
    void             *locals;    /* what it starts with (runtime_context.c) */
} NurlWasmFiber;

/* Fibers belong to the thread that started them, exactly as the M:N
 * runtime's scheduler is per worker. One PROCESS-wide counter made
 * `runtime_run` wait for every fiber anywhere — so a worker thread that
 * ran the runtime blocked on the relay's accept loop, a fiber that by
 * design never ends. Every thread parked, 1660 bytes sat unread, and the
 * node wedged. A group is created by the first spawn on a root thread
 * and inherited by the fibers it starts. */
typedef struct NurlWfGroup {
    _Atomic int32_t live;
    _Atomic int32_t gen;
} NurlWfGroup;

static __thread NurlWfGroup *nurl__wf_group = NULL;

static NurlWfGroup *nurl__wf_group_get(void) {
    if (!nurl__wf_group) {
        nurl__wf_group = (NurlWfGroup*)calloc(1, sizeof *nurl__wf_group);
    }
    return nurl__wf_group;
}

static void nurl__wf_body(void *arg) {
    NurlWasmFiber *f = (NurlWasmFiber*)arg;
    nurl__wf_group = f->group;   /* inherit, so nested spawns count here */
    nurl__thread_locals = f->locals;
    f->fn(f->env);
    /* nurl_free, NOT free: an owned closure environment came from
     * nurl_alloc, which also records the pointer in the panic-unwind
     * journal and recycles the block through the per-thread size-class
     * caches. Releasing it with libc's free leaves a dangling journal
     * entry and hands a block back to the wrong allocator — which is
     * how a relay connection fiber ended up freeing a wild pointer,
     * intermittently, depending on whether the block had come from a
     * cache. The M:N backend frees it exactly this way. */
    if (f->own_env && f->env) { nurl_closure_drop(f->env); f->env = NULL; }
    nurl__context_ended();
    atomic_store(&f->done, 1);
    nurl__wake(&f->done, -1);
    {
        NurlWfGroup *g = f->group;
        if (g) {
            atomic_fetch_sub(&g->live, 1);
            atomic_fetch_add(&g->gen, 1);
            nurl__wake(&g->gen, -1);
        }
    }
    if (!f->joinable || atomic_fetch_sub(&f->refs, 1) == 1) {
        if (f->tid) { free(f->tid); }
        free(f);
    }
}

/* `env` is the fiber's own. */
static long long nurl__wf_spawn(void *fn, void *env, int joinable) {
    void *locals = nurl__locals_for_new(env);
    NurlWasmFiber *f = (NurlWasmFiber*)calloc(1, sizeof *f);
    void **tid = (void**)calloc(1, sizeof(void*));
    if (fn && f && tid) {
        f->fn = (void (*)(void*))fn;
        f->env = env;
        f->own_env = 1;
        f->joinable = joinable;
        atomic_store(&f->refs, 2);
        f->tid = tid;
        f->locals = locals;
        NurlWfGroup *g = nurl__wf_group_get();
        f->group = g;
        if (g) atomic_fetch_add(&g->live, 1);
        if (pthread_create(tid, NULL, (void*)nurl__wf_body, f) == 0)
            return (long long)(uintptr_t)f;
        if (g) atomic_fetch_sub(&g->live, 1);
    }
    free(tid); free(f);
    nurl__unstarted_drop(locals, env);
    return 0;
}

/* Every spawn keeps its OWN copy of the closure env (docs/MEMORY.md §7.4):
 * the spawner's env stays the spawner's, whatever happens to it after the
 * call, and the fiber drops its copy when the body returns. The copy owns
 * what the env only viewed (nurl_closure_own_copy): a `??` arm's payload
 * or a borrowed parameter the spawner's frame releases before the fiber
 * reads it. */
long long nurl_fiber_spawn(void *fn, void *env)          { return nurl__wf_spawn(fn, nurl_closure_own_copy(env), 0); }
long long nurl_fiber_spawn_owned(void *fn, void *env)    { return nurl__wf_spawn(fn, nurl_closure_own_copy(env), 0); }
long long nurl_fiber_spawn_joinable(void *fn, void *env) { return nurl__wf_spawn(fn, nurl_closure_own_copy(env), 1); }

void nurl_fiber_join(long long fiber) {
    NurlWasmFiber *f = (NurlWasmFiber*)(uintptr_t)fiber;
    if (!f) return;
    while (atomic_load(&f->done) == 0) nurl__wait32(&f->done, 0);
    if (f->tid) { nurl_pthread_join_ptr(f->tid); free(f->tid); }
    free(f);
}

/* No join will come: the thread is detached, and whichever of it and this
 * handle lets go last frees the block. */
void nurl_fiber_detach(long long fiber) {
    NurlWasmFiber *f = (NurlWasmFiber*)(uintptr_t)fiber;
    if (!f || !f->joinable) return;
    if (f->tid) nurl_pthread_detach_ptr(f->tid);
    if (atomic_fetch_sub(&f->refs, 1) == 1) {
        if (f->tid) { free(f->tid); }
        free(f);
    }
}

/* Nothing to yield to: the OS is the scheduler here. */
void nurl_fiber_yield(void) {}

long long nurl_fiber_current(void)   { return 0; }
long long nurl_fiber_worker_id(void) { return -1; }

/* park/unpark are the futex pair again, on the fiber's own word. */
void nurl_fiber_park_with_mutex(long long mutex_h) {
    (void)mutex_h;
}

long long nurl_fiber_unpark(long long fiber) {
    NurlWasmFiber *f = (NurlWasmFiber*)(uintptr_t)fiber;
    if (!f) return 0;
    atomic_store(&f->parked, 0);
    nurl__wake(&f->parked, -1);
    return 1;
}

void nurl_runtime_init(long long worker_count) { (void)worker_count; }
long long nurl_runtime_worker_count(void) { return 1; }

/* Block until every spawned fiber has finished — the same contract the
 * M:N runtime has, and the reason a relay's `runtime_run` never returns:
 * its accept loop is a fiber that runs forever. */
void nurl_runtime_run(void) {
    NurlWfGroup *g = nurl__wf_group;   /* no spawn here → nothing to wait for */
    if (!g) return;
    for (;;) {
        if (atomic_load(&g->live) <= 0) return;
        int32_t gen = atomic_load(&g->gen);
        nurl__wait32(&g->gen, gen);
    }
}

void nurl_runtime_shutdown(void) {}


/* std/thread.nu's Cond (NurlFCond): no fibers here, so the front of the
 * block is the condvar and the rest stays unused. */
int nurl_fcond_init(void *cp)                        { return pthread_cond_init(cp, 0); }
int nurl_fcond_destroy(void *cp)                     { return pthread_cond_destroy(cp); }
int nurl_fcond_wait_ms(void *cp, void *mp, long long ms) { return nurl_cond_wait_ms(cp, mp, ms); }
int nurl_fcond_signal(void *cp)                      { return pthread_cond_signal(cp); }
int nurl_fcond_broadcast(void *cp)                   { return pthread_cond_broadcast(cp); }

#else  /* WASI without atomics — no threading. */

int  pthread_create(void *t, void *a, void *s, void *arg) {
    (void)t; (void)a; (void)s; (void)arg; return -1;
}
int  nurl_pthread_join_ptr  (void *t) { (void)t; return -1; }
void nurl_pthread_detach_ptr(void *t) { (void)t; }
int pthread_mutex_init(void *m, void *a)  { (void)m; (void)a; return 0; }
int pthread_mutex_lock(void *m)            { (void)m; return 0; }
int pthread_mutex_unlock(void *m)          { (void)m; return 0; }
int pthread_mutex_destroy(void *m)         { (void)m; return 0; }
int pthread_cond_init(void *c, void *a)    { (void)c; (void)a; return 0; }
int pthread_cond_wait(void *c, void *m)    { (void)c; (void)m; return 0; }
/* One thread: nothing can signal, so a bounded wait is over at once. */
int nurl_cond_wait_ms(void *c, void *m, long long ms) { (void)c; (void)m; (void)ms; return 0; }
int pthread_cond_signal(void *c)           { (void)c; return 0; }
int pthread_cond_broadcast(void *c)        { (void)c; return 0; }
int pthread_cond_destroy(void *c)          { (void)c; return 0; }
int nurl_fcond_init(void *c)               { (void)c; return 0; }
int nurl_fcond_destroy(void *c)            { (void)c; return 0; }
int nurl_fcond_wait_ms(void *c, void *m, long long ms) { (void)c; (void)m; (void)ms; return 0; }
int nurl_fcond_signal(void *c)             { (void)c; return 0; }
int nurl_fcond_broadcast(void *c)          { (void)c; return 0; }

#endif

/*
 * thread_spawn_owned (stdlib/std/thread.nu): the thread frees the
 * closure's environment once the body returns. `thread_spawn` BORROWS
 * the env, and a fire-and-forget spawner — one that detaches and moves
 * on — has no correct place to free it: too early and the running body
 * reads freed captures, and there is no "later" it will be told about.
 * The fiber runtime's spawn_owned answers the same question for fibers.
 *
 * The boot block is libc-malloc'd and freed here, before the body runs,
 * so a body that never returns leaks nothing but itself. The env came
 * from nurl_alloc and goes back through nurl_free — libc's free would
 * hand a size-class block to the wrong allocator (see nurl__wf_body).
 *
 * The trampoline has the shape a NURL closure has, `void (*)(void *)`,
 * because that is the only shape every pthread_create here is prepared
 * to call: wasm type-checks call_indirect exactly, and the SysV targets
 * discard the return through a throwaway slot on join.
 */
typedef struct { void (*fn)(void *); void *env; void *locals; } NurlThrOwned;

static void nurl__thr_owned_tramp(void *p) {
    NurlThrOwned b = *(NurlThrOwned *)p;
    free(p);
    nurl__thread_locals = b.locals;
    b.fn(b.env);
    if (b.env) nurl_closure_drop(b.env);
    nurl__context_ended();
    nurl__journal_thread_exit();
    nurl__panic_thread_exit();
}

/* The thread runs on its OWN copy of the closure env and drops it when the
 * body returns (docs/MEMORY.md §7.4); the spawner's env stays the
 * spawner's. */
int nurl_pthread_create_owned(void *t, void *fn, void *env) {
    /* (The copies first: either may run a copy hook of the program's, and
     * one that panics leaves nothing else behind.) */
    void *own = nurl_closure_own_copy(env);
    void *locals = nurl__locals_for_new(own);
    NurlThrOwned *b = (NurlThrOwned *)malloc(sizeof *b);
    int rc = 11;  /* EAGAIN */
    if (b) {
        b->fn = (void (*)(void *))fn; b->env = own; b->locals = locals;
        rc = pthread_create(t, NULL, (void *(*)(void *))nurl__thr_owned_tramp, b);
    }
    if (rc != 0) { free(b); nurl__unstarted_drop(locals, own); }
    return rc;
}

/* ── §19b  Reader-writer lock (stdlib/std/rwlock.nu) ───────────────
 *
 * Many readers or one writer. A shared release and an exclusive release
 * are separate calls because a Win32 SRWLOCK must be told which one it
 * is letting go (pthread_rwlock_unlock works it out itself). The lock is
 * a block of nurl_rwlock_size() zeroed bytes the NURL side allocates.
 *
 *   POSIX, mingw (winpthreads)   pthread_rwlock_t
 *   MSVC-target clang             SRWLOCK (the pthread shim's own type)
 *   WASI                          the mutex shim: readers exclude each
 *                                 other too — correct, with no read
 *                                 concurrency, as wasi-libc has no rwlock
 *
 * _tryrdlock / _trywrlock take the lock when they can without waiting:
 * 1 taken, 0 not.
 */
/* Each lock remembers its writer and each holder (a thread or a fiber:
 * NurlRwHolder in runtime_core.c) the locks it holds for reading, so
 *
 *   - a second read guard of a lock its holder already reads is counted,
 *     not taken again. Taken again, it waited behind a writer that was
 *     waiting for the first one: an SRWLOCK and FreeBSD's and macOS's
 *     rwlocks let a waiting writer go first (glibc happens to let the
 *     reader in), so the same program ran on Linux and hung elsewhere;
 *   - asking for a lock its holder already has — for writing, or for
 *     reading and now for writing — is a panic instead of waiting for
 *     itself (pthreads says EDEADLK for the first only, and only some of
 *     them: FreeBSD waits). A caller that went on as if it held the lock
 *     would release it twice; the guards the unwind drops let go of what
 *     the holder does hold. */
__attribute__((noinline, cold)) static void nurl__rwlock_failed(const char *how, const char *why) {
    char msg[160];
    snprintf(msg, sizeof msg, "nurl: cannot take an RwLocked for %s: %s", how, why);
    nurl_panic(msg);
}
#define NURL__RW_HAS_W "this thread already holds it for writing (it would wait for itself)"
#define NURL__RW_HAS_R "this thread already holds it for reading (it would wait for itself)"
#if defined(__wasi__)
/* The mutex shim: readers exclude each other too — correct, with no read
 * concurrency, as wasi-libc has no rwlock. */
typedef pthread_mutex_t NurlRwOs;
/* The mutex above is a word: 0 free, 1 held, 2 held with waiters (no
 * threads at all without atomics: always free). */
static int nurl__rw_wasi_try(NurlRwOs *o) {
#if defined(__wasm_atomics__)
    int expected = 0;
    return __atomic_compare_exchange_n((int *)o, &expected, 1, 0, __ATOMIC_ACQUIRE, __ATOMIC_RELAXED);
#else
    (void)o;
    return 1;
#endif
}
static void nurl__rw_os_init(NurlRwOs *o)     { pthread_mutex_init(o, NULL); }
static int  nurl__rw_os_rd(NurlRwOs *o)       { return pthread_mutex_lock(o); }
static int  nurl__rw_os_wr(NurlRwOs *o)       { return pthread_mutex_lock(o); }
static int  nurl__rw_os_tryrd(NurlRwOs *o)    { return nurl__rw_wasi_try(o); }
static int  nurl__rw_os_trywr(NurlRwOs *o)    { return nurl__rw_wasi_try(o); }
static void nurl__rw_os_rdun(NurlRwOs *o)     { pthread_mutex_unlock(o); }
static void nurl__rw_os_wrun(NurlRwOs *o)     { pthread_mutex_unlock(o); }
static void nurl__rw_os_destroy(NurlRwOs *o)  { pthread_mutex_destroy(o); }
#elif defined(_WIN32) && defined(NURL_WIN32_PTHREAD_SHIM)
typedef SRWLOCK NurlRwOs;
static void nurl__rw_os_init(NurlRwOs *o)     { InitializeSRWLock(o); }
static int  nurl__rw_os_rd(NurlRwOs *o)       { AcquireSRWLockShared(o); return 0; }
static int  nurl__rw_os_wr(NurlRwOs *o)       { AcquireSRWLockExclusive(o); return 0; }
static int  nurl__rw_os_tryrd(NurlRwOs *o)    { return TryAcquireSRWLockShared(o) ? 1 : 0; }
static int  nurl__rw_os_trywr(NurlRwOs *o)    { return TryAcquireSRWLockExclusive(o) ? 1 : 0; }
static void nurl__rw_os_rdun(NurlRwOs *o)     { ReleaseSRWLockShared(o); }
static void nurl__rw_os_wrun(NurlRwOs *o)     { ReleaseSRWLockExclusive(o); }
static void nurl__rw_os_destroy(NurlRwOs *o)  { (void)o; }
#else
typedef pthread_rwlock_t NurlRwOs;
static void nurl__rw_os_init(NurlRwOs *o)     { pthread_rwlock_init(o, NULL); }
static int  nurl__rw_os_rd(NurlRwOs *o)       { return pthread_rwlock_rdlock(o); }
static int  nurl__rw_os_wr(NurlRwOs *o)       { return pthread_rwlock_wrlock(o); }
static int  nurl__rw_os_tryrd(NurlRwOs *o)    { return pthread_rwlock_tryrdlock(o) == 0; }
static int  nurl__rw_os_trywr(NurlRwOs *o)    { return pthread_rwlock_trywrlock(o) == 0; }
static void nurl__rw_os_rdun(NurlRwOs *o)     { pthread_rwlock_unlock(o); }
static void nurl__rw_os_wrun(NurlRwOs *o)     { pthread_rwlock_unlock(o); }
static void nurl__rw_os_destroy(NurlRwOs *o)  { pthread_rwlock_destroy(o); }
#endif
typedef struct { NurlRwOs os; NurlRwHolder *writer; } NurlRw;

__attribute__((noinline, cold)) static void nurl__rwlock_os_failed(const char *how, int rc) {
    nurl__rwlock_failed(how, rc == EDEADLK ? NURL__RW_HAS_W : strerror(rc));
}
/* The running holder's record (allocated for a fiber on its first lock). */
__attribute__((noinline)) static NurlRwHolder *nurl__rw_me_first(void) {
    NurlRwHolder *h = nurl__rw_in_fiber() ? (NurlRwHolder *)calloc(1, sizeof *h) : &nurl__rw_thread_rec;
    nurl__rw_holder = h;
    return h;
}
static inline NurlRwHolder *nurl__rw_me(void) {
    NurlRwHolder *h = nurl__rw_holder;
    return __builtin_expect(h != NULL, 1) ? h : nurl__rw_me_first();
}
static NurlRwHeldEnt *nurl__rw_ent(NurlRwHolder *h, int k) {
    return k < NURL_RW_INLINE ? &h->in[k] : &h->more[k - NURL_RW_INLINE];
}
static NurlRwHeldEnt *nurl__rw_find(NurlRwHolder *h, void *l) {
    for (int k = 0; k < h->n; k++) {
        NurlRwHeldEnt *e = nurl__rw_ent(h, k);
        if (e->l == l) return e;
    }
    return NULL;
}
__attribute__((noinline)) static void nurl__rw_push(NurlRwHolder *h, void *l) {
    if (h->n >= NURL_RW_INLINE + h->cap) {
        int cap = h->cap ? h->cap * 2 : NURL_RW_INLINE;
        h->more = (NurlRwHeldEnt *)realloc(h->more, (size_t)cap * sizeof *h->more);
        h->cap = cap;
    }
    NurlRwHeldEnt *e = nurl__rw_ent(h, h->n++);
    e->l = l;
    e->c = 1;
}
static void nurl__rw_drop(NurlRwHolder *h, NurlRwHeldEnt *e) {
    *e = *nurl__rw_ent(h, --h->n);
    if (h->n <= NURL_RW_INLINE && h->more) { free(h->more); h->more = NULL; h->cap = 0; }
}
static NurlRwHolder *nurl__rw_writer(NurlRw *r) { return __atomic_load_n(&r->writer, __ATOMIC_RELAXED); }

NURL_TLS_FN long long nurl_rwlock_size(void) { return (long long)sizeof(NurlRw); }
NURL_TLS_FN void nurl_rwlock_init(void *l)   { NurlRw *r = l; nurl__rw_os_init(&r->os); r->writer = NULL; }
NURL_TLS_FN void nurl_rwlock_destroy(void *l) { nurl__rw_os_destroy(&((NurlRw *)l)->os); }
/* The paths a page latch takes on every read: a holder with no read lock
 * yet (nothing to look up), a record with room inline, and a release of
 * the lock taken last (guards go in reverse order). */
static inline void nurl__rw_add(NurlRwHolder *me, void *l) {
    int n = me->n;
    if (__builtin_expect(n < NURL_RW_INLINE, 1)) {
        me->in[n].l = l;
        me->in[n].c = 1;
        me->n = n + 1;
    } else {
        nurl__rw_push(me, l);
    }
}
NURL_TLS_FN void nurl_rwlock_rdlock(void *l) {
    NurlRw *r = l;
    NurlRwHolder *me = nurl__rw_me();
    if (__builtin_expect(me->n != 0, 0)) {
        NurlRwHeldEnt *e = nurl__rw_find(me, l);
        if (e) { e->c++; return; }
    }
    if (__builtin_expect(nurl__rw_writer(r) == me, 0)) nurl__rwlock_failed("reading", NURL__RW_HAS_W);
    int rc = nurl__rw_os_rd(&r->os);
    if (__builtin_expect(rc != 0, 0)) nurl__rwlock_os_failed("reading", rc);
    nurl__rw_add(me, l);
}
NURL_TLS_FN void nurl_rwlock_rdunlock(void *l) {
    NurlRwHolder *me = nurl__rw_me();
    int k = me->n - 1;
    if (__builtin_expect(k >= 0 && k < NURL_RW_INLINE && me->in[k].l == l, 1)) {
        if (--me->in[k].c > 0) return;
        me->n = k;
    } else {
        NurlRwHeldEnt *e = nurl__rw_find(me, l);
        if (e) {
            if (--e->c > 0) return;
            nurl__rw_drop(me, e);
        }
    }
    nurl__rw_os_rdun(&((NurlRw *)l)->os);
}
NURL_TLS_FN void nurl_rwlock_wrlock(void *l) {
    NurlRw *r = l;
    NurlRwHolder *me = nurl__rw_me();
    if (nurl__rw_writer(r) == me) nurl__rwlock_failed("writing", NURL__RW_HAS_W);
    if (__builtin_expect(me->n != 0, 0) && nurl__rw_find(me, l)) nurl__rwlock_failed("writing", NURL__RW_HAS_R);
    int rc = nurl__rw_os_wr(&r->os);
    if (__builtin_expect(rc != 0, 0)) nurl__rwlock_os_failed("writing", rc);
    __atomic_store_n(&r->writer, me, __ATOMIC_RELAXED);
}
NURL_TLS_FN void nurl_rwlock_wrunlock(void *l) {
    NurlRw *r = l;
    __atomic_store_n(&r->writer, (NurlRwHolder *)NULL, __ATOMIC_RELAXED);
    nurl__rw_os_wrun(&r->os);
}
/* Take it when that needs no waiting: 1 taken, 0 not. */
NURL_TLS_FN long long nurl_rwlock_tryrdlock(void *l) {
    NurlRw *r = l;
    NurlRwHolder *me = nurl__rw_me();
    NurlRwHeldEnt *e = nurl__rw_find(me, l);
    if (e) { e->c++; return 1; }
    if (nurl__rw_writer(r) == me || !nurl__rw_os_tryrd(&r->os)) return 0;
    nurl__rw_add(me, l);
    return 1;
}
NURL_TLS_FN long long nurl_rwlock_trywrlock(void *l) {
    NurlRw *r = l;
    NurlRwHolder *me = nurl__rw_me();
    if (nurl__rw_writer(r) == me || nurl__rw_find(me, l) || !nurl__rw_os_trywr(&r->os)) return 0;
    __atomic_store_n(&r->writer, me, __ATOMIC_RELAXED);
    return 1;
}

/* ── §21  Signal handling — generic + legacy shutdown bridge ──── */
/*
 * Two layers in one place:
 *
 *   (a) Generic per-signal NURL handler registration. NURL closure
 *       ({fn, env}) per signum; the OS handler is async-signal-safe
 *       (just a `volatile sig_atomic_t` flag + a self-pipe wake byte),
 *       and the closure runs synchronously on the main thread via
 *       `nurl_signal_dispatch()`. Self-pipe FD is exposed so callers
 *       can integrate signal wake-ups into their own select/poll
 *       loops without polling a flag.
 *
 *   (b) Legacy listener-shutdown bridge — `nurl_signal_install_shutdown`
 *       continues to register a single TCP listener whose fd gets
 *       `shutdown(RDWR)` from the OS handler on SIGINT/SIGTERM
 *       (POSIX) or CTRL_C/CTRL_BREAK/CTRL_CLOSE (Win32). The
 *       shutdown happens in the async-signal-safe handler itself
 *       because `shutdown(2)` is on SUSv4 §2.4.3's safe-functions
 *       list — this is the one place a NURL program can act on a
 *       signal without first calling dispatch().
 *
 * Async-signal-safety contract for caller-supplied NURL handlers:
 * the handler runs on the main thread between dispatch ticks, so any
 * NURL code is allowed (alloc, mutex, log, …). The handler is NOT
 * invoked from the OS signal context.
 */

#if !defined(__wasi__)

#  include <signal.h>
#  ifdef _WIN32
#    include <windows.h>
#  endif

/* Cap matches Linux's NSIG (real-time signals 32-64 included).
 * macOS NSIG is 32; Win32 CRT defines ≤ 23. Pick the union so the
 * same table fits all targets; out-of-range signums are bounce-
 * checked on register. */
#  define NURL_SIG_MAX 64

typedef struct { void *fn; void *env; } NurlSignalSlot;
static volatile NurlSignalSlot g_signal_slots[NURL_SIG_MAX];
/* Which signals came and are not taken yet. A handler on one thread sets a
 * flag that another takes, so each access is atomic; lock-free, as a
 * handler's must be. */
static int g_signal_pending[NURL_SIG_MAX];
static void nurl__signal_set(int s)  { __atomic_store_n(&g_signal_pending[s], 1, __ATOMIC_SEQ_CST); }
static int  nurl__signal_is(int s)   { return __atomic_load_n(&g_signal_pending[s], __ATOMIC_SEQ_CST); }
static int  nurl__signal_take(int s) { return __atomic_exchange_n(&g_signal_pending[s], 0, __ATOMIC_SEQ_CST); }

/* Legacy listener slot — set by nurl_signal_install_shutdown, read by
 * the OS handler in async-signal context. shutdown(2) on the fd is
 * safe to call from a handler; the struct itself is not touched. */
static NurlTcp *g_signal_listener = NULL;   /* atomic */

/* Self-pipe: read end exposed to NURL via nurl_signal_pipe_fd so the
 * caller can wake a select/poll loop from a signal. Lazy-init on
 * first register; both ends are non-blocking + CLOEXEC. write(2)
 * is async-signal-safe (SUSv4 §2.4.3). */
#  ifndef _WIN32
static int g_signal_pipe[2] = { -1, -1 };
#  endif

/* Stop the registered listener's accept loop, from anywhere — including
 * async-signal context, which is why every step here is on SUSv4
 * §2.4.3's safe list (a plain store, shutdown(2), write(2)).
 *
 * `shutdown(2)` on a LISTENING socket is a Linux extension. Linux wakes
 * a blocked accept/poll; BSD returns ENOTCONN and leaves the thread
 * parked, so on FreeBSD and macOS SIGINT could not stop a NURL server's
 * accept loop at all — the signal arrived, the flag was set, and the
 * accepting thread stayed asleep forever. It surfaced as a hung
 * signal_basic on FreeBSD the first time that test was allowed to run.
 *
 * The listener already carries the self-pipe that cross-thread
 * nurl_tcp_shutdown uses (see the wake_rfd/wake_wfd comment on NurlTcp):
 * accept polls {fd, wake_rfd}, and one never-drained byte wakes every
 * current and future poll. Use it here too, and keep the shutdown(2)
 * call as the Linux fast path and as the only lever when pipe() failed
 * at listen time. `shutting_down` is what the loop actually tests, so it
 * must be set before the wake, not after. */
static void nurl__signal_stop_listener(void) {
    NurlTcp *h = __atomic_load_n(&g_signal_listener, __ATOMIC_SEQ_CST);
    if (!h || !nurl__tcp_fd_use(h)) return;
    __atomic_store_n(&h->shutting_down, 1, __ATOMIC_SEQ_CST);  /* lock-free: fit for a handler */
#  ifdef _WIN32
    shutdown(h->fd, SD_BOTH);
#  else
    shutdown(h->fd, SHUT_RDWR);
#  endif
    if (h->wake_wfd != NURL_INVALID_SOCK)
        nurl__signal_raise(h->wake_rfd, h->wake_wfd);
    nurl__tcp_fd_done(h);
}

/* OS-level handler. Async-signal-safe: only a lock-free atomic store,
 * a non-blocking single-byte write(2), and the listener stop above
 * if SIGINT/SIGTERM fired. */
static void nurl__signal_os_handler(int sig) {
    if (sig > 0 && sig < NURL_SIG_MAX) {
        nurl__signal_set(sig);
    }
#  ifndef _WIN32
    if (g_signal_pipe[1] >= 0) {
        unsigned char b = (unsigned char)(sig & 0xFF);
        /* Pipe is non-blocking; EAGAIN means the reader hasn't
         * drained yet but the pending flag still records the
         * signal, so a missed pipe byte is harmless. */
        ssize_t r = write(g_signal_pipe[1], &b, 1);  /* raw: does not block */
        (void)r;
    }
#  endif
    if (sig == SIGINT || sig == SIGTERM) {
        nurl__signal_stop_listener();
    }
}

#  ifdef _WIN32
/* Win32 console-control bridge — translates ctrl-type into a SIGINT
 * delivery so the same dispatch path covers Ctrl+C/Ctrl+Break/Close. */
static BOOL WINAPI nurl__signal_console_bridge(DWORD ctrl_type) {
    if (ctrl_type == CTRL_C_EVENT     ||
        ctrl_type == CTRL_BREAK_EVENT ||
        ctrl_type == CTRL_CLOSE_EVENT ||
        ctrl_type == CTRL_LOGOFF_EVENT||
        ctrl_type == CTRL_SHUTDOWN_EVENT) {
        nurl__signal_os_handler(SIGINT);
        return TRUE;
    }
    return FALSE;
}
static int g_signal_console_installed = 0;
#  endif

#  ifndef _WIN32
/* Create the self-pipe once. Errors silently degrade — register
 * still arms sigaction, only the pipe-fd integration is lost. */
static void nurl__signal_pipe_lazy_init(void) {
    if (g_signal_pipe[0] >= 0) return;
    /* Non-blocking on both ends, CLOEXEC so child processes don't
     * inherit a fd that's only meaningful to us: from birth where the
     * system can, for a program started at this moment by another thread. */
#    if defined(__linux__) || defined(__FreeBSD__) || defined(__NetBSD__) || defined(__OpenBSD__)
    if (pipe2(g_signal_pipe, O_NONBLOCK | O_CLOEXEC) != 0) g_signal_pipe[0] = g_signal_pipe[1] = -1;
#    else
    if (pipe(g_signal_pipe) != 0) {
        g_signal_pipe[0] = g_signal_pipe[1] = -1;
        return;
    }
    int fl;
    fl = fcntl(g_signal_pipe[0], F_GETFL); if (fl >= 0) fcntl(g_signal_pipe[0], F_SETFL, fl | O_NONBLOCK);
    fl = fcntl(g_signal_pipe[1], F_GETFL); if (fl >= 0) fcntl(g_signal_pipe[1], F_SETFL, fl | O_NONBLOCK);
    fl = fcntl(g_signal_pipe[0], F_GETFD); if (fl >= 0) fcntl(g_signal_pipe[0], F_SETFD, fl | FD_CLOEXEC);
    fl = fcntl(g_signal_pipe[1], F_GETFD); if (fl >= 0) fcntl(g_signal_pipe[1], F_SETFD, fl | FD_CLOEXEC);
#    endif
}
#  endif

/* Arm an OS-level handler for `signum`. Idempotent. */
static int nurl__signal_arm(int signum) {
#  ifdef _WIN32
    /* Win32 CRT signal() handles SIGINT/SIGTERM/SIGABRT/SIGFPE/SIGILL/
     * SIGSEGV; other numbers (e.g. SIGUSR1) just return SIG_ERR. The
     * console-ctrl bridge below covers Ctrl+C/Break/Close → SIGINT. */
    void (*prev)(int) = signal(signum, nurl__signal_os_handler);
    if (prev == SIG_ERR) return -1;
    if (signum == SIGINT && !g_signal_console_installed) {
        SetConsoleCtrlHandler(nurl__signal_console_bridge, TRUE);
        g_signal_console_installed = 1;
    }
    return 0;
#  else
    struct sigaction sa;
    memset(&sa, 0, sizeof(sa));
    sa.sa_handler = nurl__signal_os_handler;
    sigemptyset(&sa.sa_mask);
    /* SA_RESTART: a read, write, open or wait that sleeps goes on after the
     * handler. Without it any of them failed with EINTR, in every C library
     * of the process too: stdout lost the block it was writing to a full
     * pipe, and a line being typed came as two, or as the end of the input.
     * A thread that waits for the signal itself polls the self-pipe; poll,
     * epoll and the listener's accept wake either way. */
    sa.sa_flags = SA_RESTART;
    return sigaction(signum, &sa, NULL);
#  endif
}

/* ── §21b  The end of the program (runtime_end.c) ────────────────────
 * SIGTERM, SIGINT and SIGHUP end a program that has no handler for them, and
 * nothing it registered with at_end would run. So the first at_end puts a
 * handler on each that still has the default disposition: it hands the
 * signal to a thread that waits for one, which runs the hooks and then ends
 * the program by that signal, as it would have ended without them. A handler
 * the program sets, before or after, stands instead. */
#  ifdef _WIN32
static BOOL WINAPI nurl__end_console(DWORD ctrl_type) {
    static LONG seen;
    (void)ctrl_type;
    /* (Handlers are asked the last one first: one the program set before
     * the first at_end is asked after this.) */
    if (g_signal_console_installed) return FALSE;
    /* The second event does not wait for the hooks. */
    if (InterlockedExchange(&seen, 1) == 0) nurl__end_run();
    return FALSE;
}
void nurl__end_watch(void) { SetConsoleCtrlHandler(nurl__end_console, TRUE); }
#  else
static int g_end_pipe[2] = { -1, -1 };
static volatile sig_atomic_t g_end_signalled;
static void nurl__end_die(int sig) {
    signal(sig, SIG_DFL);
    raise(sig);
}
/* The second signal does not wait for the hooks. */
static void nurl__end_on_signal(int sig) {
    if (g_end_signalled) { nurl__end_die(sig); return; }
    g_end_signalled = 1;
    unsigned char b = (unsigned char)sig;
    int was = errno;   /* the interrupted code's */
    ssize_t r;
    NURL__AGAIN(r, write(g_end_pipe[1], &b, 1));
    (void)r;
    errno = was;
}
static void *nurl__end_watcher(void *unused) {
    (void)unused;
    unsigned char sig = 0;
    ssize_t r;
    NURL__AGAIN(r, read(g_end_pipe[0], &sig, 1));
    if (r == 1) { nurl__end_run(); nurl__end_die(sig); }
    return NULL;
}
static int nurl__end_arm(int sig) {
    struct sigaction now, ours;
    if (g_end_pipe[1] < 0 || sigaction(sig, NULL, &now) != 0) return 0;
    if ((now.sa_flags & SA_SIGINFO) || now.sa_handler != SIG_DFL) return 0;
    memset(&ours, 0, sizeof ours);
    ours.sa_handler = nurl__end_on_signal;
    ours.sa_flags = SA_RESTART;
    sigemptyset(&ours.sa_mask);
    return sigaction(sig, &ours, NULL) == 0;
}
void nurl__end_watch(void) {
    pthread_t t;
    int p[2];
    if (pipe(p) != 0) return;
    fcntl(p[0], F_SETFD, FD_CLOEXEC);
    fcntl(p[1], F_SETFD, FD_CLOEXEC);
    g_end_pipe[0] = p[0];
    g_end_pipe[1] = p[1];
    if (pthread_create(&t, NULL, nurl__end_watcher, NULL) != 0) {
        g_end_pipe[0] = g_end_pipe[1] = -1;
        close(p[0]);
        close(p[1]);
        return;
    }
    pthread_detach(t);
    nurl__end_arm(SIGTERM);
    nurl__end_arm(SIGINT);
    nurl__end_arm(SIGHUP);
}
#  endif

/* Restore the default disposition for `signum`. */
static void nurl__signal_disarm(int signum) {
#  ifdef _WIN32
    signal(signum, SIG_DFL);
#  else
    struct sigaction sa;
    memset(&sa, 0, sizeof(sa));
    sa.sa_handler = SIG_DFL;
    sigemptyset(&sa.sa_mask);
    sigaction(signum, &sa, NULL);
    if (signum == SIGTERM || signum == SIGINT || signum == SIGHUP) nurl__end_arm(signum);
#  endif
}

/* ── Public C API (called from NURL) ─────────────────────────── */

/* Register a NURL closure to run on `signum`. fn is the closure's
 * compiled body — `void (*)(void *env, long long sig)`; env is its
 * captured-environment block. Pass fn=NULL to leave the OS handler
 * armed but route through `_pending`/`_poll` only (used by the
 * legacy shutdown registration, which doesn't need a NURL handler). */
long long nurl_signal_register(long long signum, void *fn, void *env) {
    if (signum <= 0 || signum >= NURL_SIG_MAX) return -1;
#  ifndef _WIN32
    nurl__signal_pipe_lazy_init();
#  endif
    /* The slot keeps its own copy of the handler's env (docs/MEMORY.md
     * §7.4) and drops the handler it replaces. */
    void *old = g_signal_slots[signum].env;
    g_signal_slots[signum].fn  = fn;
    g_signal_slots[signum].env = nurl_closure_own_copy(env);
    nurl_closure_drop(old);
    return (long long)nurl__signal_arm((int)signum);
}

/* Restore the default disposition and clear the NURL slot. */
void nurl_signal_unregister(long long signum) {
    if (signum <= 0 || signum >= NURL_SIG_MAX) return;
    void *old = g_signal_slots[signum].env;
    g_signal_slots[signum].fn  = NULL;
    g_signal_slots[signum].env = NULL;
    (void)nurl__signal_take((int)signum);
    nurl__signal_disarm((int)signum);
    nurl_closure_drop(old);
}

/* Non-destructive pending check. Returns 1 iff the signal fired
 * since the last `dispatch` or matching `_poll`. */
long long nurl_signal_pending(long long signum) {
    if (signum <= 0 || signum >= NURL_SIG_MAX) return 0;
    return nurl__signal_is((int)signum);
}

/* Destructive single-signum probe. Returns the lowest pending
 * signum and clears its flag, or -1 if none are pending. */
long long nurl_signal_poll(void) {
    for (int s = 1; s < NURL_SIG_MAX; s++) {
        if (nurl__signal_take(s)) {
            return s;
        }
    }
    return -1;
}

/* Run every pending NURL handler on the calling thread. Closure
 * call shape: `void (*)(void *env, long long sig)`. Pending flags
 * are cleared BEFORE the closure runs so a re-entrant raise of the
 * same signal inside a handler is observed on the next dispatch. */
void nurl_signal_dispatch(void) {
    for (int s = 1; s < NURL_SIG_MAX; s++) {
        if (!nurl__signal_take(s)) continue;
        NurlSignalSlot slot = g_signal_slots[s];
        if (slot.fn) {
            ((void (*)(void *, long long))slot.fn)(slot.env, (long long)s);
        }
    }
#  ifndef _WIN32
    /* Drain any queued wake bytes — the flags have been observed. */
    if (g_signal_pipe[0] >= 0) {
        char buf[64];
        while (read(g_signal_pipe[0], buf, sizeof buf) > 0) {}  /* raw: does not block */
    }
#  endif
}

/* Read end of the self-pipe; level-triggered, single-byte writes
 * per signal delivery. Caller may add this fd to select/poll/epoll
 * to wake the loop on signal. Returns -1 if unavailable
 * (Win32, allocation failure, or no register call yet). */
long long nurl_signal_pipe_fd(void) {
#  ifdef _WIN32
    return -1;
#  else
    return (long long)g_signal_pipe[0];
#  endif
}

/* Synchronous self-signal — used by tests and by callers that want
 * the same dispatch path the OS handler would trigger. raise(3) on
 * Win32 is supported for SIGINT/SIGTERM/SIGABRT/SIGFPE/SIGILL/SIGSEGV. */
long long nurl_signal_raise(long long signum) {
    if (signum <= 0 || signum >= NURL_SIG_MAX) return -1;
    return (long long)raise((int)signum);
}

/* ── Legacy shutdown bridge ─────────────────────────────────── */

/* Register a listener for soft shutdown on SIGINT/SIGTERM (POSIX) or
 * Ctrl+C/Break/Close (Win32). Pass 0 to clear. Internally arms the
 * generic handler for SIGINT + SIGTERM if not already armed; the
 * OS handler performs `shutdown(fd, RDWR)` directly so the accept()
 * loop wakes without waiting for a dispatch tick. */
void nurl_signal_install_shutdown(long long listener) {
    /* A handler may read the listener at any time, on any thread, so its
     * struct stays for good once it has been registered (its descriptor goes
     * with its owner): a ref of ours, noted once per listener. */
    static struct kept { NurlTcp *h; struct kept *next; } *kept;
    static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
    NurlTcp *h = (NurlTcp *)(uintptr_t)listener;
    pthread_mutex_lock(&lock);
    struct kept *k = kept;
    while (k && k->h != h) k = k->next;
    if (h && !k && (k = malloc(sizeof *k))) {
        nurl_tcp_ref(listener);
        k->h = h;
        k->next = kept;
        kept = k;
    }
    __atomic_store_n(&g_signal_listener, k ? h : NULL, __ATOMIC_SEQ_CST);
    pthread_mutex_unlock(&lock);
    if (listener) {
        nurl__signal_arm(SIGINT);
        nurl__signal_arm(SIGTERM);
    }
}

/* Test helper — synthesise the listener shutdown without raising
 * the signal (Win32 can't deliver SIGINT programmatically; POSIX
 * raise() is fine but the registration order in tests can be racy). */
void nurl_signal_trigger_shutdown(void) {
    nurl__signal_stop_listener();
}

#else  /* WASI — no signals at all. Every entry is a no-op stub. */
void nurl__end_watch(void) {}

long long nurl_signal_register(long long signum, void *fn, void *env) {
    (void)signum; (void)fn; (void)env; return -1;
}
void      nurl_signal_unregister(long long signum)        { (void)signum; }
long long nurl_signal_pending(long long signum)           { (void)signum; return 0; }
long long nurl_signal_poll(void)                          { return -1; }
void      nurl_signal_dispatch(void)                      {}
long long nurl_signal_pipe_fd(void)                       { return -1; }
long long nurl_signal_raise(long long signum)             { (void)signum; return -1; }
void      nurl_signal_install_shutdown(long long listener){ (void)listener; }
void      nurl_signal_trigger_shutdown(void)              {}

#endif
/* ── §21b  Sockets and files by number (stdlib/std/hostio.nu) ──── */
/*
 * What a server that is to be certified asks of the system, in calls whose
 * arguments are numbers, texts and whole buffers. A socket or a file is a
 * number: its place in the table below and how often that place was used.
 * A number that names nothing open is an error, never memory or a descriptor
 * of somebody else, so no argument a program can pass makes one of these
 * calls unsafe, and none reaches a descriptor this table did not open.
 *
 * A datagram can be answered only: nurl_host_udp_reply sends to the peers of
 * the socket's last batch, by position. There is no call that sends to an
 * address, so a program with these calls alone opens no connection.
 *
 * Buffers come with their length and are used inside it. Nothing is kept of
 * them after the call. Answers below 0: HOST_AGAIN, nothing now; HOST_ERR,
 * the call failed, or the number names nothing; opening gives -(16 + kind),
 * kind a NURL_NET_ERR_*.
 */
#define NURL_HOST_AGAIN (-1)
#define NURL_HOST_ERR   (-2)

#if !defined(__wasi__) && !defined(_WIN32)

#include <pwd.h>
#include <grp.h>
#include <poll.h>
#if defined(__linux__)
#include <sys/prctl.h>
#endif

enum { NURL_HOST_MAX = 65536, NURL_HOST_BATCH = 64 };
enum { NURL_HOST_UDP = 1, NURL_HOST_LISTEN = 2, NURL_HOST_CONN = 3, NURL_HOST_FILE = 4 };

/* The senders of a UDP socket's last batch, and the address each asked
 * (IP_PKTINFO), so that a socket on a wildcard address answers from it. */
typedef struct {
    struct sockaddr_storage peer[NURL_HOST_BATCH];
    socklen_t peer_len[NURL_HOST_BATCH];
    unsigned char ctl[NURL_HOST_BATCH][64];
    size_t ctl_len[NURL_HOST_BATCH];
    int count;
} NurlHostBatch;

typedef struct {
    long long gen;       /* how often this place was used; its number holds it (43 bits) */
    int kind;            /* 0: free, or being closed */
    int fd;              /* -1: nothing to close */
    int users;           /* calls that are using it */
    int busy;            /* a batch call is using `batch` */
    NurlHostBatch *batch;
} NurlHostEnt;

/* The table, in parts that are made when they are needed and stay. */
enum { NURL_HOST_PART = 1024 };
static NurlHostEnt *nurl__host_tab[NURL_HOST_MAX / NURL_HOST_PART];
static int nurl__host_top;                          /* places used so far */
static pthread_mutex_t nurl__host_mu = PTHREAD_MUTEX_INITIALIZER;

static NurlHostEnt *nurl__host_at(long long k) {
    NurlHostEnt *part = __atomic_load_n(&nurl__host_tab[k / NURL_HOST_PART], __ATOMIC_ACQUIRE);
    return part ? part + k % NURL_HOST_PART : NULL;
}

/* A place nothing uses, or NULL. The lock is held. */
static NurlHostEnt *nurl__host_free_place(int *at) {
    for (int k = 0; k < nurl__host_top; k++) {
        NurlHostEnt *e = nurl__host_at(k);
        if (__atomic_load_n(&e->kind, __ATOMIC_ACQUIRE) == 0 && e->fd < 0 && __atomic_load_n(&e->users, __ATOMIC_ACQUIRE) == 0) { *at = k; return e; }
    }
    if (nurl__host_top == NURL_HOST_MAX) return NULL;
    int k = nurl__host_top;
    if (!nurl__host_at(k)) {
        NurlHostEnt *part = (NurlHostEnt *)calloc(NURL_HOST_PART, sizeof *part);
        if (!part) return NULL;
        for (int j = 0; j < NURL_HOST_PART; j++) part[j].fd = -1;
        __atomic_store_n(&nurl__host_tab[k / NURL_HOST_PART], part, __ATOMIC_RELEASE);
    }
    nurl__host_top++;
    *at = k;
    return nurl__host_at(k);
}

/* The number of a new entry for `fd`, which it owns; closes fd on failure. */
static long long nurl__host_add(int fd, int kind) {
    NurlHostBatch *b = NULL;
    if (kind == NURL_HOST_UDP) {
        b = (NurlHostBatch *)calloc(1, sizeof *b);
        if (!b) { close(fd); return NURL_HOST_ERR; }
    }
    pthread_mutex_lock(&nurl__host_mu);
    int k = 0;
    NurlHostEnt *e = nurl__host_free_place(&k);
    long long id = NURL_HOST_ERR;
    if (e) {
        __atomic_store_n(&e->gen, (e->gen + 1) & 0x7ffffffffffLL, __ATOMIC_RELAXED);
        e->fd = fd;
        e->batch = b;
        e->busy = 0;
        id = (e->gen << 20) | (k + 1);
        __atomic_store_n(&e->kind, kind, __ATOMIC_RELEASE);
    }
    pthread_mutex_unlock(&nurl__host_mu);
    if (!e) { free(b); close(fd); }
    return id;
}

/* The end of a call's use of `e`. A descriptor that was closed meanwhile is
 * closed by the last call that uses it, so that its number cannot come to
 * mean another file while one still does. */
static void nurl__host_put(NurlHostEnt *e) {
    if (__atomic_sub_fetch(&e->users, 1, __ATOMIC_ACQ_REL) != 0 || __atomic_load_n(&e->kind, __ATOMIC_ACQUIRE) != 0) return;
    int fd = -1;
    NurlHostBatch *b = NULL;
    pthread_mutex_lock(&nurl__host_mu);
    if (__atomic_load_n(&e->kind, __ATOMIC_ACQUIRE) == 0 && __atomic_load_n(&e->users, __ATOMIC_ACQUIRE) == 0) {
        fd = e->fd;
        b = e->batch;
        e->fd = -1;
        e->batch = NULL;
    }
    pthread_mutex_unlock(&nurl__host_mu);
    if (fd >= 0) close(fd);
    free(b);
}

/* The entry of number `id` when it is open and of one of `kinds` (a bit
 * set, 1 << kind), else NULL. One that is not NULL goes to nurl__host_put. */
static NurlHostEnt *nurl__host_get(long long id, int kinds) {
    long long k = (id & 0xfffff) - 1;
    if (id <= 0 || k < 0 || k >= NURL_HOST_MAX) return NULL;
    NurlHostEnt *e = nurl__host_at(k);
    if (!e) return NULL;
    __atomic_add_fetch(&e->users, 1, __ATOMIC_ACQ_REL);
    int kind = __atomic_load_n(&e->kind, __ATOMIC_ACQUIRE);
    if (kind != 0 && ((kinds >> kind) & 1) && __atomic_load_n(&e->gen, __ATOMIC_RELAXED) == (id >> 20)) return e;
    nurl__host_put(e);
    return NULL;
}

/* Every address of its family? */
static int nurl__host_any(const struct sockaddr *a) {
    if (a->sa_family == AF_INET) return ((const struct sockaddr_in *)a)->sin_addr.s_addr == htonl(INADDR_ANY);
    if (a->sa_family == AF_INET6) return IN6_IS_ADDR_UNSPECIFIED(&((const struct sockaddr_in6 *)a)->sin6_addr);
    return 0;
}

/* Where the system can, a socket is born close-on-exec: a program started by
 * another thread at that moment must not inherit it. */
#if defined(SOCK_CLOEXEC) && !defined(__APPLE__)
#define NURL__HOST_CLOEXEC SOCK_CLOEXEC
#define nurl__host_accept4(fd, a, n) accept4((fd), (a), (n), SOCK_CLOEXEC)
static int nurl__host_cloexec(int fd) { (void)fd; return 0; }
#else
#define NURL__HOST_CLOEXEC 0
#define nurl__host_accept4(fd, a, n) accept((fd), (a), (n))
static int nurl__host_cloexec(int fd) { return fcntl(fd, F_SETFD, FD_CLOEXEC); }
#endif

static int nurl__host_nonblock(int fd) {
    int fl = fcntl(fd, F_GETFL);
    return fl < 0 ? -1 : fcntl(fd, F_SETFL, fl | O_NONBLOCK);
}

/* A socket bound to a numeric address ("" is every address, IPv6 and IPv4)
 * and a port. Never a name: nothing here asks a resolver. */
static int nurl__host_bind(const char *addr, long long port, int type, long long flags, long long *err) {
    *err = NURL_NET_ERR_BIND;
    if (port < 0 || port > 65535) return -1;
    char ps[8];
    snprintf(ps, sizeof ps, "%d", (int)port);
    int any = !addr || !*addr;
    const char *tries[2] = { any ? "::" : addr, any ? "0.0.0.0" : NULL };
    for (int t = 0; t < 2 && tries[t]; t++) {
        struct addrinfo h, *ai = NULL;
        memset(&h, 0, sizeof h);
        h.ai_family = AF_UNSPEC;
        h.ai_socktype = type;
        h.ai_flags = AI_NUMERICHOST | AI_NUMERICSERV | AI_PASSIVE;
        if (getaddrinfo(tries[t], ps, &h, &ai) != 0 || !ai) continue;
        int fd = socket(ai->ai_family, ai->ai_socktype | NURL__HOST_CLOEXEC, ai->ai_protocol);
        int on = 1, off = 0;
        if (fd >= 0 && nurl__host_cloexec(fd) < 0) { close(fd); fd = -1; }
        if (fd >= 0) {
            if (ai->ai_family == AF_INET6) setsockopt(fd, IPPROTO_IPV6, IPV6_V6ONLY, any ? &off : &on, sizeof on);
            if (type == SOCK_STREAM) setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &on, sizeof on);
#if defined(SO_REUSEPORT)
            if (flags & NURL_LISTEN_REUSEPORT) setsockopt(fd, SOL_SOCKET, SO_REUSEPORT, &on, sizeof on);
#endif
            if (bind(fd, ai->ai_addr, ai->ai_addrlen) == 0) {
                if (type == SOCK_DGRAM && nurl__host_any(ai->ai_addr)) {
#if defined(IPV6_RECVPKTINFO)
                    if (ai->ai_family == AF_INET6) setsockopt(fd, IPPROTO_IPV6, IPV6_RECVPKTINFO, &on, sizeof on);
#endif
#if defined(IP_PKTINFO)
                    if (ai->ai_family == AF_INET) setsockopt(fd, IPPROTO_IP, IP_PKTINFO, &on, sizeof on);
#elif defined(IP_RECVDSTADDR) && defined(IP_SENDSRCADDR)   /* FreeBSD, OpenBSD */
                    if (ai->ai_family == AF_INET) setsockopt(fd, IPPROTO_IP, IP_RECVDSTADDR, &on, sizeof on);
#endif
                }
                freeaddrinfo(ai);
                return fd;
            }
            *err = nurl__net_map_errno(errno, NURL_NET_ERR_BIND);
            close(fd);
        }
        freeaddrinfo(ai);
        if (*err == NURL_NET_ERR_ADDRINUSE) return -1;
    }
    return -1;
}

long long nurl_host_udp_open(const char *addr, long long port, long long flags) {
    long long err;
    int fd = nurl__host_bind(addr, port, SOCK_DGRAM, flags, &err);
    if (fd < 0) return -(16 + err);
    int big = 4 << 20;
    setsockopt(fd, SOL_SOCKET, SO_RCVBUF, &big, sizeof big);
    setsockopt(fd, SOL_SOCKET, SO_SNDBUF, &big, sizeof big);
#if defined(__linux__) && defined(IP_MTU_DISCOVER)
    /* A forged "fragmentation needed" must not make the kernel fragment
     * answers (RFC 9715): the path's MTU is neither learnt nor used. */
    int omit = 5;  /* IP_PMTUDISC_OMIT, IPV6_PMTUDISC_OMIT */
    setsockopt(fd, IPPROTO_IP, IP_MTU_DISCOVER, &omit, sizeof omit);
    setsockopt(fd, IPPROTO_IPV6, 23 /* IPV6_MTU_DISCOVER */, &omit, sizeof omit);
#endif
    return nurl__host_add(fd, NURL_HOST_UDP);
}

long long nurl_host_tcp_open(const char *addr, long long port, long long flags) {
    long long err;
    int fd = nurl__host_bind(addr, port, SOCK_STREAM, flags, &err);
    if (fd < 0) return -(16 + err);
    if (listen(fd, 511) != 0 || nurl__host_nonblock(fd) < 0) { close(fd); return -(16 + NURL_NET_ERR_BIND); }
    return nurl__host_add(fd, NURL_HOST_LISTEN);
}

/* The port a socket is bound to (one opened on port 0 has the kernel's). */
long long nurl_host_port(long long id) {
    NurlHostEnt *e = nurl__host_get(id, 1 << NURL_HOST_UDP | 1 << NURL_HOST_LISTEN | 1 << NURL_HOST_CONN);
    struct sockaddr_storage a;
    socklen_t n = sizeof a;
    if (!e) return NURL_HOST_ERR;
    int r = getsockname(e->fd, (struct sockaddr *)&a, &n);
    nurl__host_put(e);
    if (r != 0) return NURL_HOST_ERR;
    return ntohs(a.ss_family == AF_INET6 ? ((struct sockaddr_in6 *)&a)->sin6_port : ((struct sockaddr_in *)&a)->sin_port);
}

/* One batch call at a time on a socket: its peers belong to the call. */
static NurlHostEnt *nurl__host_batch(long long id) {
    NurlHostEnt *e = nurl__host_get(id, 1 << NURL_HOST_UDP);
    if (!e) return NULL;
    if (__atomic_exchange_n(&e->busy, 1, __ATOMIC_ACQUIRE)) { nurl__host_put(e); return NULL; }
    return e;
}
static void nurl__host_batch_end(NurlHostEnt *e) {
    __atomic_store_n(&e->busy, 0, __ATOMIC_RELEASE);
    nurl__host_put(e);
}

/* The datagrams that are there now, at most one batch: datagram k at
 * buf + k * slot, its length in lens[k], its sender in peers + 24 * k
 * (nurl__udp_addr_from_sa's form). How many. */
long long nurl_host_udp_recv(long long id, char *buf, long long n, long long slot,
                             long long *lens, long long nlens, char *peers, long long npeers) {
    if (!buf || !lens || !peers || slot <= 0) return NURL_HOST_ERR;
    long long want = n / slot;
    if (want > nlens) want = nlens;
    if (want > npeers / 24) want = npeers / 24;
    if (want > NURL_HOST_BATCH) want = NURL_HOST_BATCH;
    if (want <= 0) return NURL_HOST_ERR;
    NurlHostEnt *e = nurl__host_batch(id);
    if (!e) return NURL_HOST_ERR;
    NurlHostBatch *b = e->batch;
    struct iovec iov[NURL_HOST_BATCH];
    int got = 0;
#if defined(__linux__)
    struct mmsghdr m[NURL_HOST_BATCH];
    for (int k = 0; k < want; k++) {
        iov[k].iov_base = buf + (size_t)k * (size_t)slot;
        iov[k].iov_len = (size_t)slot;
        memset(&m[k], 0, sizeof m[k]);
        m[k].msg_hdr.msg_name = &b->peer[k];
        m[k].msg_hdr.msg_namelen = sizeof b->peer[k];
        m[k].msg_hdr.msg_iov = &iov[k];
        m[k].msg_hdr.msg_iovlen = 1;
        m[k].msg_hdr.msg_control = b->ctl[k];
        m[k].msg_hdr.msg_controllen = sizeof b->ctl[k];
    }
    NURL__AGAIN(got, recvmmsg(e->fd, m, (unsigned)want, MSG_DONTWAIT, NULL));
    int why = errno;
    for (int k = 0; k < got; k++) {
        lens[k] = m[k].msg_len;
        b->peer_len[k] = m[k].msg_hdr.msg_namelen;
        b->ctl_len[k] = m[k].msg_hdr.msg_controllen;
    }
#else
    int why = 0;
    while (got < want) {
        struct msghdr h;
        memset(&h, 0, sizeof h);
        iov[0].iov_base = buf + (size_t)got * (size_t)slot;
        iov[0].iov_len = (size_t)slot;
        h.msg_name = &b->peer[got];
        h.msg_namelen = sizeof b->peer[got];
        h.msg_iov = iov;
        h.msg_iovlen = 1;
        h.msg_control = b->ctl[got];
        h.msg_controllen = sizeof b->ctl[got];
        ssize_t r;
        NURL__AGAIN(r, recvmsg(e->fd, &h, MSG_DONTWAIT));
        if (r < 0) { why = errno; break; }
        lens[got] = r;
        b->peer_len[got] = h.msg_namelen;
        b->ctl_len[got] = h.msg_controllen;
        got++;
    }
    if (got == 0) got = -1;
#endif
    b->count = got > 0 ? got : 0;
    for (int k = 0; k < b->count; k++)
        if (nurl__udp_addr_from_sa((struct sockaddr *)&b->peer[k], b->peer_len[k], (unsigned char *)peers + 24 * k) < 0)
            memset(peers + 24 * k, 0, 24);
    nurl__host_batch_end(e);
    if (got > 0) return got;
    return why == EAGAIN || why == EWOULDBLOCK || why == ECONNREFUSED ? NURL_HOST_AGAIN : NURL_HOST_ERR;
}

/* What of a received control message goes back with the answer: the address
 * the datagram came to, as the one to send from. */
static size_t nurl__host_from(const unsigned char *in, size_t in_len, unsigned char *out, size_t cap) {
    struct msghdr r, w;
    memset(&r, 0, sizeof r);
    memset(&w, 0, sizeof w);
    r.msg_control = (void *)in;
    r.msg_controllen = in_len;
    w.msg_control = out;
    w.msg_controllen = cap;
    for (struct cmsghdr *c = CMSG_FIRSTHDR(&r); c; c = CMSG_NXTHDR(&r, c)) {
#if defined(IPV6_PKTINFO)
        if (c->cmsg_level == IPPROTO_IPV6 && c->cmsg_type == IPV6_PKTINFO && cap >= CMSG_SPACE(sizeof(struct in6_pktinfo))) {
            struct in6_pktinfo p;
            memcpy(&p, CMSG_DATA(c), sizeof p);
            struct cmsghdr *o = CMSG_FIRSTHDR(&w);
            o->cmsg_level = IPPROTO_IPV6;
            o->cmsg_type = IPV6_PKTINFO;
            o->cmsg_len = CMSG_LEN(sizeof p);
            memcpy(CMSG_DATA(o), &p, sizeof p);
            return CMSG_SPACE(sizeof p);
        }
#endif
#if defined(IP_PKTINFO)
        if (c->cmsg_level == IPPROTO_IP && c->cmsg_type == IP_PKTINFO && cap >= CMSG_SPACE(sizeof(struct in_pktinfo))) {
            struct in_pktinfo p;
            memcpy(&p, CMSG_DATA(c), sizeof p);
            p.ipi_ifindex = 0;
            struct cmsghdr *o = CMSG_FIRSTHDR(&w);
            o->cmsg_level = IPPROTO_IP;
            o->cmsg_type = IP_PKTINFO;
            o->cmsg_len = CMSG_LEN(sizeof p);
            memcpy(CMSG_DATA(o), &p, sizeof p);
            return CMSG_SPACE(sizeof p);
        }
#elif defined(IP_RECVDSTADDR) && defined(IP_SENDSRCADDR)
        if (c->cmsg_level == IPPROTO_IP && c->cmsg_type == IP_RECVDSTADDR && cap >= CMSG_SPACE(sizeof(struct in_addr))) {
            struct in_addr p;   /* ip(4): both messages are the bare address */
            memcpy(&p, CMSG_DATA(c), sizeof p);
            struct cmsghdr *o = CMSG_FIRSTHDR(&w);
            o->cmsg_level = IPPROTO_IP;
            o->cmsg_type = IP_SENDSRCADDR;
            o->cmsg_len = CMSG_LEN(sizeof p);
            memcpy(CMSG_DATA(o), &p, sizeof p);
            return CMSG_SPACE(sizeof p);
        }
#endif
    }
    return 0;
}

/* Answers to the last batch, back to back in `buf`: answer k has lens[k]
 * bytes and goes to the sender of datagram k; 0 is no answer. How many went.
 * A batch is answered once. One the kernel does not take is dropped, as the
 * network may drop any datagram. HOST_ERR for a length below 0 or more than
 * `buf` has left: then nothing went, and the batch can still be answered. */
long long nurl_host_udp_reply(long long id, const char *buf, long long n, const long long *lens, long long nlens) {
    if ((n > 0 && !buf) || (nlens > 0 && !lens)) return NURL_HOST_ERR;  /* (an empty Vec has no storage) */
    NurlHostEnt *e = nurl__host_batch(id);
    if (!e) return NURL_HOST_ERR;
    NurlHostBatch *b = e->batch;
    int count = b->count < nlens ? b->count : (int)nlens;
    long long left = n;
    for (int k = 0; k < count; k++) {
        if (lens[k] < 0 || lens[k] > left) { nurl__host_batch_end(e); return NURL_HOST_ERR; }
        left -= lens[k];
    }
    b->count = 0;
    struct iovec iov[NURL_HOST_BATCH];
    unsigned char from[NURL_HOST_BATCH][64];
    long long at = 0, sent = 0;
    int m = 0;
#if defined(__linux__)
    struct mmsghdr h[NURL_HOST_BATCH];
#else
    struct { struct msghdr msg_hdr; } h[NURL_HOST_BATCH];
#endif
    for (int k = 0; k < count; k++) {
        long long len = lens[k];
        if (len > 0) {
            iov[m].iov_base = (void *)(buf + at);
            iov[m].iov_len = (size_t)len;
            memset(&h[m], 0, sizeof h[m]);
            h[m].msg_hdr.msg_name = &b->peer[k];
            h[m].msg_hdr.msg_namelen = b->peer_len[k];
            h[m].msg_hdr.msg_iov = &iov[m];
            h[m].msg_hdr.msg_iovlen = 1;
            size_t c = nurl__host_from(b->ctl[k], b->ctl_len[k], from[m], sizeof from[m]);
            if (c) { h[m].msg_hdr.msg_control = from[m]; h[m].msg_hdr.msg_controllen = c; }
            m++;
        }
        at += len;
    }
    int done = 0;
    while (done < m) {
#if defined(__linux__)
        int r = sendmmsg(e->fd, h + done, (unsigned)(m - done), MSG_DONTWAIT | MSG_NOSIGNAL);
#else
        int r = sendmsg(e->fd, &h[done].msg_hdr, MSG_DONTWAIT) < 0 ? -1 : 1;
#endif
        if (r > 0) { sent += r; done += r; }
        else if (errno != EINTR) done++;
    }
    nurl__host_batch_end(e);
    return sent;
}

/* A connection a listener has waiting: its number, its peer's address in
 * `peer` (24 bytes). HOST_AGAIN: none now. HOST_ERR: also when the process
 * has no descriptor left. */
long long nurl_host_accept(long long id, char *peer, long long npeer) {
    if (!peer || npeer < 24) return NURL_HOST_ERR;
    NurlHostEnt *e = nurl__host_get(id, 1 << NURL_HOST_LISTEN);
    if (!e) return NURL_HOST_ERR;
    struct sockaddr_storage a;
    socklen_t n = sizeof a;
    int fd;
    NURL__AGAIN(fd, nurl__host_accept4(e->fd, (struct sockaddr *)&a, &n));
    int why = errno;
    nurl__host_put(e);
    if (fd < 0)
        return why == EAGAIN || why == EWOULDBLOCK || why == ECONNABORTED ? NURL_HOST_AGAIN : NURL_HOST_ERR;
    int on = 1;
    setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &on, sizeof on);
#if defined(SO_NOSIGPIPE)
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, sizeof on);
#endif
    if (nurl__host_cloexec(fd) < 0 || nurl__host_nonblock(fd) < 0) { close(fd); return NURL_HOST_ERR; }
    if (nurl__udp_addr_from_sa((struct sockaddr *)&a, n, (unsigned char *)peer) < 0) memset(peer, 0, 24);
    return nurl__host_add(fd, NURL_HOST_CONN);
}

/* A regular file, to be read. (O_NONBLOCK: the open of a FIFO, refused
 * below, would wait for its writer; of a file it changes nothing.) */
long long nurl_host_file_open(const char *path) {
    if (!path || !*path) return NURL_HOST_ERR;
    int fd;
    NURL__AGAIN(fd, open(path, O_RDONLY | O_NONBLOCK | O_CLOEXEC));
    if (fd < 0) return NURL_HOST_ERR;
    struct stat st;
    if (fstat(fd, &st) != 0 || !S_ISREG(st.st_mode)) { close(fd); return NURL_HOST_ERR; }
    return nurl__host_add(fd, NURL_HOST_FILE);
}

/* Bytes of a connection or a file over the `len` bytes of `buf` from `off`
 * on: how many came, 0 at the end. */
long long nurl_host_read(long long id, char *buf, long long n, long long off, long long len) {
    if (!buf || off < 0 || len <= 0 || off > n || len > n - off) return NURL_HOST_ERR;
    NurlHostEnt *e = nurl__host_get(id, 1 << NURL_HOST_CONN | 1 << NURL_HOST_FILE);
    if (!e) return NURL_HOST_ERR;
    ssize_t r;
    NURL__AGAIN(r, read(e->fd, buf + off, (size_t)len));
    int why = errno;
    nurl__host_put(e);
    if (r >= 0) return r;
    return why == EAGAIN || why == EWOULDBLOCK ? NURL_HOST_AGAIN : NURL_HOST_ERR;
}

/* `len` bytes of `buf` from `off` on to a connection: how many it took. */
long long nurl_host_write(long long id, const char *buf, long long n, long long off, long long len) {
    if (!buf || off < 0 || len <= 0 || off > n || len > n - off) return NURL_HOST_ERR;
    NurlHostEnt *e = nurl__host_get(id, 1 << NURL_HOST_CONN);
    if (!e) return NURL_HOST_ERR;
    ssize_t r;
#if defined(MSG_NOSIGNAL)
    NURL__AGAIN(r, send(e->fd, buf + off, (size_t)len, MSG_NOSIGNAL));
#else
    NURL__AGAIN(r, send(e->fd, buf + off, (size_t)len, 0));
#endif
    int why = errno;
    nurl__host_put(e);
    if (r >= 0) return r;
    return why == EAGAIN || why == EWOULDBLOCK ? NURL_HOST_AGAIN : NURL_HOST_ERR;
}

/* From here on the number names nothing. */
long long nurl_host_close(long long id) {
    NurlHostEnt *e = nurl__host_get(id, 1 << NURL_HOST_UDP | 1 << NURL_HOST_LISTEN | 1 << NURL_HOST_CONN | 1 << NURL_HOST_FILE);
    if (!e) return NURL_HOST_ERR;
    /* `gen` cannot change while this call uses the entry */
    int was = __atomic_exchange_n(&e->kind, 0, __ATOMIC_ACQ_REL);
    nurl__host_put(e);
    return was ? 0 : NURL_HOST_ERR;
}

/* Wait until one of the first `count` numbers of `ids` can go on, a signal
 * that nurl_host_catch_signals asked for came, or `ms` have passed (below 0:
 * for ever). events[k] has bits: what for (1 to read, 2 to write), and after
 * the call those that hold, and 4 when it is closed or broken or no number of
 * this table. A peer that has finished sending can be read: first what it
 * sent, then 0. How many can go on. */
long long nurl_host_poll(const long long *ids, long long nids, long long *events, long long nevents, long long count, long long ms) {
    if (count < 0 || count > nids || count > nevents || count > NURL_HOST_MAX) return NURL_HOST_ERR;
    if (count > 0 && (!ids || !events)) return NURL_HOST_ERR;  /* (an empty Vec has no storage) */
    /* Only what is open goes to poll: the kernel refuses a list longer than
     * the process may have descriptors, however few of its places are used. */
    enum { SOME = 128 };
    typedef struct { NurlHostEnt *e; int at; } Used;
    struct pollfd some[SOME + 1], *p = some;
    Used some_used[SOME], *used = some_used;
    if (count > SOME) {
        p = (struct pollfd *)malloc((size_t)(count + 1) * sizeof *p);
        used = (Used *)malloc((size_t)count * sizeof *used);
        if (!p || !used) { free(p); free(used); return NURL_HOST_ERR; }
    }
    nfds_t n = 0;
    int gone = 0;
    for (long long k = 0; k < count; k++) {
        used[k].e = nurl__host_get(ids[k], 1 << NURL_HOST_UDP | 1 << NURL_HOST_LISTEN | 1 << NURL_HOST_CONN);
        used[k].at = -1;
        if (used[k].e) {
            p[n].fd = used[k].e->fd;
            p[n].events = (short)((events[k] & 1 ? POLLIN : 0) | (events[k] & 2 ? POLLOUT : 0));
            p[n].revents = 0;
            used[k].at = (int)n++;
        } else if (ids[k] != 0) gone = 1;
    }
    if (g_signal_pipe[0] >= 0) {
        p[n].fd = g_signal_pipe[0];
        p[n].events = POLLIN;
        p[n].revents = 0;
        n++;
    }
    int wait = gone ? 0 : ms < 0 ? -1 : ms > 0x7fffffff ? 0x7fffffff : (int)ms;
    int r = poll(p, n, wait);
    int why = errno;
    long long ready = 0;
    for (long long k = 0; k < count; k++) {
        long long got = 0;
        if (used[k].e) {
            short v = r > 0 ? p[used[k].at].revents : 0;
            /* A hang-up with something to read is the read's to tell: macOS
             * reports one when the peer has only finished sending, and may
             * still take an answer. */
            int over = v & (POLLERR | POLLNVAL) || (v & POLLHUP && !(v & POLLIN));
            got = (v & POLLIN ? 1 : 0) | (v & POLLOUT ? 2 : 0) | (over ? 4 : 0);
            nurl__host_put(used[k].e);
        } else if (ids[k] != 0) got = 4;
        events[k] = got;
        ready += got != 0;
    }
    if (p != some) { free(p); free(used); }
    return r < 0 && why != EINTR ? NURL_HOST_ERR : ready;
}

/* From here on SIGINT and SIGTERM ask the program to stop and SIGHUP to read
 * its files again; nurl_host_signal tells. A write to a closed connection is
 * an error, not SIGPIPE. */
long long nurl_host_catch_signals(void) {
    nurl__signal_pipe_lazy_init();
    if (g_signal_pipe[0] < 0) return NURL_HOST_ERR;  /* no signal could wake nurl_host_poll */
    signal(SIGPIPE, SIG_IGN);
    return nurl__signal_arm(SIGINT) | nurl__signal_arm(SIGTERM) | nurl__signal_arm(SIGHUP) ? NURL_HOST_ERR : 0;
}

/* The next signal: 1 stop, 2 read again, 0 none. */
long long nurl_host_signal(void) {
    if (g_signal_pipe[0] >= 0) {
        char d[64];
        while (read(g_signal_pipe[0], d, sizeof d) > 0) {}  /* raw: does not block */
    }
    if (nurl__signal_take(SIGINT) | nurl__signal_take(SIGTERM)) return 1;
    return nurl__signal_take(SIGHUP) ? 2 : 0;
}

/* Become `user` for good: its groups, its group, its user, and on Linux no
 * way for a program started later to gain rights (of this thread and what it
 * starts: call it before other threads are). 0, or HOST_ERR when any step
 * failed or root could be had back; the caller should end then. */
long long nurl_host_run_as(const char *user) {
    if (!user || !*user) return NURL_HOST_ERR;
    struct passwd *pw = getpwnam(user);
    if (!pw || pw->pw_uid == 0) return NURL_HOST_ERR;
    uid_t uid = pw->pw_uid;
    gid_t gid = pw->pw_gid;
    if (setgroups(1, &gid) != 0 || setgid(gid) != 0 || setuid(uid) != 0) return NURL_HOST_ERR;
    if (setuid(0) == 0 || getuid() != uid || geteuid() != uid || getgid() != gid || getegid() != gid) return NURL_HOST_ERR;
#if defined(__linux__) && defined(PR_SET_NO_NEW_PRIVS)
    if (prctl(PR_SET_NO_NEW_PRIVS, 1, 0, 0, 0) != 0) return NURL_HOST_ERR;
#endif
    return 0;
}

/* 63 random bits from the system's CSPRNG, for the seed of a hash strangers
 * must not foresee; HOST_ERR when it has none. */
long long nurl_host_random(void) {
    unsigned long long r;
    return nurl_rand_fill((unsigned char *)&r, (long long)sizeof r) == 1 ? (long long)(r >> 1) : NURL_HOST_ERR;
}

#else  /* Windows, WASI: none of these calls; opening says so */

long long nurl_host_random(void) { return NURL_HOST_ERR; }

long long nurl_host_udp_open(const char *a, long long p, long long f) { (void)a; (void)p; (void)f; return -(16 + NURL_NET_ERR_OTHER); }
long long nurl_host_tcp_open(const char *a, long long p, long long f) { (void)a; (void)p; (void)f; return -(16 + NURL_NET_ERR_OTHER); }
long long nurl_host_port(long long id) { (void)id; return NURL_HOST_ERR; }
long long nurl_host_udp_recv(long long id, char *b, long long n, long long s, long long *l, long long nl, char *p, long long np) {
    (void)id; (void)b; (void)n; (void)s; (void)l; (void)nl; (void)p; (void)np; return NURL_HOST_ERR;
}
long long nurl_host_udp_reply(long long id, const char *b, long long n, const long long *l, long long nl) {
    (void)id; (void)b; (void)n; (void)l; (void)nl; return NURL_HOST_ERR;
}
long long nurl_host_accept(long long id, char *p, long long n) { (void)id; (void)p; (void)n; return NURL_HOST_ERR; }
long long nurl_host_file_open(const char *p) { (void)p; return NURL_HOST_ERR; }
long long nurl_host_read(long long id, char *b, long long n, long long o, long long l) {
    (void)id; (void)b; (void)n; (void)o; (void)l; return NURL_HOST_ERR;
}
long long nurl_host_write(long long id, const char *b, long long n, long long o, long long l) {
    (void)id; (void)b; (void)n; (void)o; (void)l; return NURL_HOST_ERR;
}
long long nurl_host_close(long long id) { (void)id; return NURL_HOST_ERR; }
long long nurl_host_poll(const long long *i, long long ni, long long *e, long long ne, long long c, long long ms) {
    (void)i; (void)ni; (void)e; (void)ne; (void)c; (void)ms; return NURL_HOST_ERR;
}
long long nurl_host_catch_signals(void) { return NURL_HOST_ERR; }
long long nurl_host_signal(void) { return 0; }
long long nurl_host_run_as(const char *u) { (void)u; return NURL_HOST_ERR; }

#endif

/* ── §22  DEFLATE / gzip / zlib ────────────────────────────────────
 *
 * Entirely pure NURL now (stdlib/std/deflate.nu — RFC 1951 inflate +
 * fixed-Huffman/LZ77 deflate, RFC 1950/1952 framing + crc32/adler32 in
 * stdlib/ext/compress.nu). No libz; nothing remains here. */


/* ── §24  Async runtime — stackful fibers, M:N work-stealing ──── */
/*
 * N worker pthreads, each with a mutex-protected FIFO local runqueue.
 * A shared global queue absorbs spawns from non-fiber contexts and
 * overflow; idle workers steal half a peer's queue, then drain global,
 * then park on idle_cv. spawn_joinable + join give a synchronous
 * completion signal; plain spawn fires-and-forgets and frees on DONE.
 *
 * mmap'd 64 KB stacks with a 4 KB guard page → SIGSEGV at a
 * deterministic page on overflow. Channel park integration in Phase 4,
 * I/O reactor in Phase 5 (see §25). Full design in docs/ASYNC.md.
 *
 * Fiber handles are long long (uintptr_t cast); 0 = error/no fiber.
 * pthreads + a stackful switch (own-ctx or ucontext; Win32 x64 on its own
 * switch and VirtualAlloc stacks); WASI is stubbed below.
 * Closure shape matches nurl_thread_spawn in §19. */
long long nurl_fiber_spawn(void *fn, void *env);
long long nurl_fiber_spawn_owned(void *fn, void *env);
long long nurl_fiber_spawn_joinable(void *fn, void *env);
void      nurl_fiber_join(long long fiber);
void      nurl_fiber_detach(long long fiber);
void      nurl_fiber_yield(void);
long long nurl_fiber_current(void);
long long nurl_fiber_worker_id(void);
void      nurl_fiber_park_with_mutex(long long mutex_h);
long long nurl_fiber_unpark(long long fiber);
void      nurl_runtime_init(long long worker_count);
void      nurl_runtime_run(void);
void      nurl_runtime_shutdown(void);

/* Fiber platform gate — NURL_HAVE_FIBERS. The runtime needs pthreads,
 * mmap and a stackful context switch; the first two are POSIX, the
 * third is the interesting one, and there are two backends:
 *
 *   NURL_FIBER_OWN_CTX — runtime_ctx.c's switch. Depends on the
 *     instruction set alone, so it works where ucontext does not
 *     (musl ships none) and skips swapcontext's sigprocmask syscall.
 *     Preferred wherever the primitive exists.
 *
 *   ucontext — everywhere else. musl omits it and has no detection
 *     macro, so we ALLOWLIST the libcs that ship a working one rather
 *     than blocklist musl: glibc, macOS, and the BSDs that keep
 *     makecontext/swapcontext (FreeBSD / NetBSD / DragonFly — NOT
 *     OpenBSD, which removed it). macOS gates it behind _XOPEN_SOURCE.
 *
 * Win32 has no ucontext but has the own-ctx switch on x64 (runtime_ctx.c,
 * NURL_CTX_WIN64), threads through winpthreads or runtime_core.c's shim,
 * and VirtualAlloc where POSIX has mmap — so it takes the own-ctx branch.
 * wasi has none of it and falls through to the stub block. §25 (reactor)
 * tests NURL_HAVE_FIBERS, so the two gates cannot drift apart the way two
 * spelled-out conditions did. */
#if !defined(__wasi__)
#  if defined(NURL_CTX_AVAILABLE)
#    define NURL_HAVE_FIBERS   1
#    define NURL_FIBER_OWN_CTX 1
#  elif !defined(_WIN32) && (defined(__GLIBC__) || defined(__APPLE__) || defined(__FreeBSD__) || defined(__NetBSD__) || defined(__DragonFly__))
#    define NURL_HAVE_FIBERS   1
#  endif
#endif

/* Netpoller gate (§25). Where the kernel has a readiness QUEUE that any
 * thread can drain — epoll on Linux, kqueue on macOS and FreeBSD, a
 * completion port fed by ProcessSocketNotifications on Windows — there is
 * no reactor thread: an idle worker blocks in the queue itself and a busy
 * one drains it every 16th dispatch, so a ready socket never waits for
 * some other OS thread to be scheduled (agora #137). The other hosts run
 * §25's poll(2) reactor thread. */
#if defined(__linux__) || defined(_WIN32) || defined(__APPLE__) || defined(__FreeBSD__)
#  define NURL_NP_HOST 1
#endif
#if defined(NURL_HAVE_FIBERS) && defined(NURL_NP_HOST)
#  define NURL_NETPOLLER 1
#  if defined(__APPLE__) || defined(__FreeBSD__)
#    define NURL_NP_KQUEUE 1
#  endif
#endif

#ifdef NURL_HAVE_FIBERS
#ifndef NURL_FIBER_OWN_CTX
#if defined(__APPLE__) && !defined(_XOPEN_SOURCE)
#  define _XOPEN_SOURCE 600
#endif
#include <ucontext.h>
#endif
#ifndef _WIN32
#include <sys/mman.h>
#include <unistd.h>
#include <pthread.h>
#endif

/* macOS deprecates ucontext_t but keeps it working — silence one warn. */
#if defined(__APPLE__)
#  pragma clang diagnostic push
#  pragma clang diagnostic ignored "-Wdeprecated-declarations"
#endif

/* A fiber's stack: address space it reserves, and memory only as far as
 * it goes. How deep a program recurses depends on how it was built — a
 * JSON document at JSON_MAX_DEPTH, walked every way json_deep_fiber walks
 * it, needs about 12 KB of stack at -O2, 256 KB at -O0 (which colours no
 * stack slot), and 196 KB under AddressSanitizer at -O0 — and the runtime
 * cannot see the program's -O level. So no fixed size fits every build
 * without paying the largest one's memory in all (agora #328): the stack
 * is a 1 MB reservation (4 MB under ASan, whose frames are several times
 * larger; the gate is exact, because runtime_san.o is only ever linked
 * with sanitized code — agora #319), of which a fiber turns into memory
 * only the pages it touches.
 *
 * - POSIX: the mapping commits on touch (MAP_NORESERVE: no swap is set
 *   aside for the untouched rest), so an idle fiber costs the few pages
 *   its frames use, as it did with a fixed 64 KB stack.
 * - Windows: the top NURL_FIBER_STACK_COMMIT bytes are committed and a
 *   PAGE_GUARD page sits under them, with the fiber's TIB StackLimit and
 *   DeallocationStack set as CreateFiberEx sets them, so the kernel
 *   commits each next page as the fiber reaches it (the thread-stack
 *   protocol). An idle fiber commits ~20 KB instead of the 68 KB the
 *   fixed stack committed up front.
 *
 * A recycled stack keeps at most its top NURL_FIBER_STACK_KEEP bytes as
 * memory (nurl__stack_recycle). Overflow past the reservation still dies
 * on the guard page at its bottom. */
#if defined(__SANITIZE_ADDRESS__)
#  define NURL_FIBER_STACK_ASAN 1
#elif defined(__has_feature)
#  if __has_feature(address_sanitizer)
#    define NURL_FIBER_STACK_ASAN 1
#  endif
#endif
#ifdef NURL_FIBER_STACK_ASAN
#  define NURL_FIBER_STACK_RESERVE (4 * 1024 * 1024)
#else
#  define NURL_FIBER_STACK_RESERVE (1024 * 1024)
#endif
#define NURL_FIBER_STACK_KEEP    (64 * 1024)  /* what a recycled stack keeps as memory */
#define NURL_FIBER_STACK_COMMIT  (16 * 1024)  /* Windows: committed when the stack is made */
#define NURL_FIBER_STACK_HDR     64           /* the stack's top: NurlStackHdr */
#define NURL_FIBER_TRIM_EVERY    64           /* POSIX: recycles between two trims */
#define NURL_FIBER_GUARD_BYTES   4096
#define NURL_MAX_WORKERS         64

/* One name for whichever backend the gate above selected. */
#ifdef NURL_FIBER_OWN_CTX
typedef nurl_ctx_t NurlFiberCtx;
#else
typedef ucontext_t NurlFiberCtx;
#endif

/* Forward decl — full struct lives in §25 (I/O reactor). */
struct NurlReactorWait;

typedef enum {
    NF_NEW = 0,
    NF_RUNNABLE,
    NF_RUNNING,
    NF_PARKED,
    NF_DONE
} NurlFiberState;

/* Per-fiber recovery state (runtime_core.c: NurlRecoverCtx, which
 * static-asserts it fits). */
#include "nurl_rctx.h"  /* NURL_RCTX_WORDS: one definition (runtime_core.c's assert) */
void nurl__rctx_swap(void *ctx);
void nurl__rctx_release(void *ctx);

typedef struct NurlFiber {
    NurlFiberCtx     ctx;
    void            *stack_base;     /* mmap origin (guard page + usable) */
    size_t           stack_total_sz;
    void            *stack_lo;       /* usable region = base + guard      */
    size_t           stack_usable;
    /* Windows: the TIB StackLimit the fiber left (the lowest page it had
     * committed), read as it finishes; NULL when it never finished. */
    void            *stack_limit_seen;
    /* ASan's per-stack fake stack, parked here across a swap-out. Only
     * the own-ctx backend touches it — ASan annotates swapcontext by
     * interception, so the ucontext backend needs nothing. */
    void            *fake_stack;
    void            *tsan;           /* ThreadSanitizer's name for this fiber */
    void           (*fn)(void*);
    void            *env;
    NurlFiberState   state;
    struct NurlFiber*next;           /* intrusive runqueue link */
    /* When this fiber last became runnable: a stamp from
     * nurl__sched.rseq_clock, taken as it joins a run queue. Workers
     * serve the oldest stamp first (see "Service order"). */
    unsigned long long rseq;
    int              joinable;       /* survives DONE for join() */
    /* Fire-and-forget spawn whose closure env the FIBER owns: freed
     * (nurl_free — envs come from nurl_malloc) right after the body
     * returns. The plain spawn BORROWS its env, which is right for a
     * long-lived closure the spawner frees later — but a per-item
     * inline closure (one fiber per accepted connection, say) leaked
     * its env per spawn with no correct place to free it. */
    int              own_env;
    /* The block of context-local values it carries (runtime_context.c),
     * NULL while it carries none. */
    void            *locals;
    int              done_taken;     /* set after join freed it */
    /* Set (under join_m) by the worker once it is through with a finished
     * fiber — after it has swapped the fiber's recovery state back out. A
     * joiner waits for THIS, not for NF_DONE: the fiber publishes NF_DONE
     * before it switches back, and a joiner that saw it early freed the
     * fiber while the worker still swapped its state (ASan: a
     * use-after-free in nurl__rctx_swap, send_closure_ok). */
    int              released;
    /* Set (under join_m) by nurl_fiber_detach: no join will come, so
     * whichever of the worker and the detach is second frees the fiber. */
    int              detached;
    /* The run of the runtime it was spawned in (NurlScheduler.run), written
     * before it is first queued. */
    unsigned long long run;
    /* Joined by a fiber: who parks until this one is through (under join_m).
     * Joined by a thread: its place among the fibers threads wait for
     * (nurl__joined, under pending_lock). */
    struct NurlFiber *joiner;
    struct NurlFiber *joined_prev, *joined_next;
    pthread_mutex_t  join_m;
    pthread_cond_t   join_c;
    /* Park-with-unlock: worker releases this mutex AFTER swap-out so
     * concurrent unparkers see a stable PARKED state. NULL = no unlock
     * (reactor-driven park). */
    pthread_mutex_t *pending_unlock;
    /* Reactor wake-up reason: 1 fd-ready, 0 timeout. */
    int              last_park_result;
    /* Woken to accept on a listener, and has not yet: its descriptor + 1,
     * else 0 (Admission, under "Service order"). */
    long long        accept_due;
    /* How long this fiber's I/O waits take, ns (an exponentially
     * weighted average, 0 until the first wait): what nurl__spin_ready
     * sizes its probe window by. */
    long long        wait_ewma_ns;
    /* Pending reactor wait — activated by worker after swap-out so the
     * reactor never matches a not-yet-suspended fiber. */
    struct NurlReactorWait *pending_reactor_wait;
    /* The wait entry of a nurl_fiber_park_with_mutex_ms park, for
     * nurl_fiber_wake to find and claim — NULL once it is claimed: by the
     * wake, or by its deadline firing. Read and cleared only under the
     * reactor's lock; set by the parking fiber before its mutex is
     * released, so a waker (which must hold that mutex to find the
     * fiber) never sees a stale value. */
    struct NurlReactorWait *timed_park;
#ifdef NURL_FIBER_STACK_ASAN
    /* (nurl__san_fiber_born: its neighbours, hidden from LeakSanitizer; and
     * the next fiber a stop abandoned.) */
    uintptr_t        san_prev, san_next;
    struct NurlFiber *san_kept;
    int              san_over;
#endif
    /* This fiber's recover-frame chain and panic journal, exchanged with
     * the worker thread's around every switch (nurl__rctx_swap in
     * runtime_core.c, which asserts the size). Zero = no extent open. */
    void            *rctx[NURL_RCTX_WORDS];
} NurlFiber;

typedef struct NurlWorker {
    pthread_t        thread;
    int              id;
    int              started;
    NurlFiberCtx     loop_ctx;
    void            *fake_stack;     /* ASan, own-ctx backend only */
    void            *tsan;           /* …and ThreadSanitizer's for this thread */
    /* `current` is read by the running fiber and written by the worker
     * loop on either side of swapcontext. `volatile` defeats the LTO
     * hoist that would otherwise reuse a stale load across the swap. */
    NurlFiber *volatile current;
    NurlFiber       *rq_head;
    NurlFiber       *rq_tail;
    pthread_mutex_t  rq_lock;
    /* Exact queue length, maintained under rq_lock but READ without it
     * by the steal path's pre-probe. Stealing only ever takes from a
     * queue holding >= 2 fibers, so a relaxed length read lets a thief
     * skip empty/singleton victims without touching their lock — under
     * an HTTP-serving load the steal loop ran ~26 attempts per request
     * with a 0.008% hit rate, i.e. ~24 futile mutex acquisitions per
     * request that this probe eliminates. A stale read is benign either
     * way: a missed just-pushed fiber is found via the global queue or
     * the next probe round; a spurious probe just falls through to the
     * locked steal, which re-checks under the lock. */
    int              rq_len;         /* accessed via __atomic_* only */
    unsigned         steal_rng;      /* xorshift victim picker */
    unsigned         tick;           /* dispatch counter (netpoller cadence) */
} NurlWorker;

typedef struct NurlScheduler {
    NurlWorker       workers[NURL_MAX_WORKERS];
    int              worker_count;
    /* Written under global_lock and read without it by a worker looking for
     * work, so the writes are atomic stores (NURL_SCHED_PUT). */
    NurlFiber       *global_head;
    NurlFiber       *global_tail;
    int              global_len;
    /* The head's rseq, 0 when the global queue is empty: written under
     * global_lock, read without it (__atomic_*) by a worker deciding
     * whether its own queue's head or the global head is older. */
    unsigned long long global_head_rseq;
    unsigned long long rseq_clock;   /* __atomic_*: last stamp handed out */
    pthread_mutex_t  global_lock;
    long long        pending;        /* live fibers of this run (spawned, not ended); as global_len, under pending_lock */
    /* Which run of the runtime this is. A stop abandons the fibers that have
     * not ended, and moves on to the next number: a fiber of an earlier one
     * is over, wherever a waker, a joiner or a timer still finds it. Written
     * under global_lock and pending_lock both, on a stop, when no worker is
     * left; read under either, or by a worker (__atomic_*). */
    unsigned long long run;
    pthread_mutex_t  pending_lock;
    pthread_cond_t   pending_zero;   /* signalled when pending → 0 */
    pthread_mutex_t  idle_lock;
    pthread_cond_t   idle_cv;        /* signalled when work appears */
    int              idle_waiters;   /* workers parked on idle_cv */
    int              initialized;    /* __atomic_*: set with everything above in place */
    int              shutdown;       /* __atomic_*: workers leave, waiters return */
} NurlScheduler;

/* The locks are made here and never destroyed: a thread that spawns while
 * another stops the runtime takes one either way. */
static NurlScheduler nurl__sched = {
    .global_lock  = PTHREAD_MUTEX_INITIALIZER,
    .pending_lock = PTHREAD_MUTEX_INITIALIZER,
    .pending_zero = PTHREAD_COND_INITIALIZER,
    .idle_lock    = PTHREAD_MUTEX_INITIALIZER,
    .idle_cv      = PTHREAD_COND_INITIALIZER,
};
/* Held by whoever starts the runtime or stops it, for as long as that takes. */
static pthread_mutex_t nurl__sched_life = PTHREAD_MUTEX_INITIALIZER;
/* A word one side writes under a lock and the other reads without it. */
#define NURL_SCHED_PUT(place, value) __atomic_store_n(&(place), (value), __ATOMIC_RELAXED)
#define NURL_SCHED_STOPPING() __atomic_load_n(&nurl__sched.shutdown, __ATOMIC_RELAXED)
static __thread NurlWorker *nurl__tls_worker = NULL;
/* An RwLocked holder is the running fiber when there is one (§19b). */
static int nurl__rw_in_fiber(void) { NurlWorker *w = nurl__tls_worker; return w && w->current; }
/* The running context's local values: the fiber's, or the thread's. */
NURL_TLS_FN void **nurl__locals_home(void) {
    NurlWorker *w = nurl__tls_worker;
    NurlFiber *f = w ? w->current : NULL;
    return f ? &f->locals : &nurl__thread_locals;
}

/* ── Context switching ───────────────────────────────────────────────
 *
 * Every switch goes through one of these two, so the ASan fiber
 * annotations exist in exactly one place per direction. Without them a
 * sanitized build reports every frame a fiber builds as an
 * out-of-bounds write — ASan knows only the thread stack, and nothing
 * intercepts our own switch the way it intercepts swapcontext.
 *
 * The worker loop's stack bounds are the awkward half: they belong to a
 * pthread, and the portable way to learn them is to ask ASan from the
 * far side of a switch. The fiber does exactly that on arrival and
 * stashes them per thread — which is also why a fiber resumed on a
 * DIFFERENT worker still names the right stack: it re-reads the bounds
 * every time it is resumed, from the thread it was resumed on.
 *
 * All of it compiles out entirely when the build is not sanitized. The
 * annotation helpers are already no-ops there, but their out-params are
 * writes to thread-local state that a plain build would still perform —
 * and this is a path that now costs ~24 ns end to end. */
#if defined(NURL_FIBER_OWN_CTX) && defined(NURL_CTX_ASAN)
#  define NURL_FIBER_ASAN 1
static __thread const void   *nurl__tls_loop_lo   = NULL;
static __thread unsigned long nurl__tls_loop_size = 0;
/* Both are named on either side of a switch only here, in functions of
 * their own. The compiler takes a function to stay on one thread, so one
 * that switches finds a thread-local address once, before it, and uses it
 * after: on another worker that is the first one's memory, gone with its
 * thread once the runtime was stopped (AGORA-2145). */
__attribute__((noinline))
static void nurl__asan_leave(void **fake_save) {
    nurl_ctx_asan_start_switch(fake_save, nurl__tls_loop_lo, nurl__tls_loop_size);
}
__attribute__((noinline))
static void nurl__asan_arrive(void *fake_save) {
    nurl_ctx_asan_finish_switch(fake_save, &nurl__tls_loop_lo, &nurl__tls_loop_size);
}
#endif

/* ThreadSanitizer keeps one clock and one shadow stack per thread, and has
 * to be told which fiber is running where: without it two fibers of one
 * worker look like one thread (a race between them is not seen), and one
 * fiber resumed on another worker looks like two (a race is reported where
 * there is none). The switch is told just before it is made. Flag 0: what
 * the worker did before the switch happened before what the fiber does
 * after it, which is so, as one thread does both. */
#ifdef NURL_TSAN
void *__tsan_get_current_fiber(void);
void *__tsan_create_fiber(unsigned flags);
void  __tsan_destroy_fiber(void *fiber);
void  __tsan_switch_to_fiber(void *fiber, unsigned flags);
#  define NURL_TSAN_SWITCH(to) __tsan_switch_to_fiber((to), 0)
void __tsan_mutex_pre_lock(void *m, unsigned flags);
void __tsan_mutex_post_lock(void *m, unsigned flags, int recursion);
int  __tsan_mutex_pre_unlock(void *m, unsigned flags);
void __tsan_mutex_post_unlock(void *m, unsigned flags);
/* A fiber that parks leaves its mutex locked, and the worker unlocks it
 * once the fiber's context is saved. For ThreadSanitizer the two are two
 * threads, and the worker cannot take the fiber's name for the unlock: from
 * the moment the mutex is free another worker may be running the fiber, and
 * one name on two threads is its end (AGORA-1961). So the fiber gives the
 * mutex up and the worker takes it, in ThreadSanitizer's books only. */
static void nurl__tsan_give_mutex(void *m) {
    if (!m) return;
    __tsan_mutex_pre_unlock(m, 0);
    __tsan_mutex_post_unlock(m, 0);
}
static void nurl__tsan_take_mutex(void *m) {
    __tsan_mutex_pre_lock(m, 0);
    __tsan_mutex_post_lock(m, 0, 0);
}
#else
#  define NURL_TSAN_SWITCH(to) ((void)0)
#endif

/* Fiber → worker loop. Returns when the fiber is resumed, which may be
 * on another worker thread entirely. */
static void nurl__swap_to_loop(NurlFiber *f, NurlWorker *w) {
#ifdef NURL_TSAN
    nurl__tsan_give_mutex(f->pending_unlock);
#endif
    NURL_TSAN_SWITCH(w->tsan);
#ifdef NURL_FIBER_OWN_CTX
#  ifdef NURL_FIBER_ASAN
    nurl__asan_leave(&f->fake_stack);
#  endif
    nurl_ctx_switch(&f->ctx, &w->loop_ctx);
#  ifdef NURL_FIBER_ASAN
    nurl__asan_arrive(f->fake_stack);
#  endif
#else
    swapcontext(&f->ctx, &w->loop_ctx);
#endif
}

/* Worker loop → fiber. Returns when the fiber yields, parks or ends. */
static void nurl__swap_to_fiber(NurlWorker *w, NurlFiber *f) {
#ifdef NURL_TSAN
    w->tsan = __tsan_get_current_fiber();
#endif
    NURL_TSAN_SWITCH(f->tsan);
#ifdef NURL_FIBER_OWN_CTX
#  ifdef NURL_FIBER_ASAN
    nurl_ctx_asan_start_switch(&w->fake_stack, f->stack_lo, f->stack_usable);
#  endif
    nurl_ctx_switch(&w->loop_ctx, &f->ctx);
#  ifdef NURL_FIBER_ASAN
    nurl_ctx_asan_finish_switch(w->fake_stack, NULL, NULL);
#  endif
#else
    swapcontext(&w->loop_ctx, &f->ctx);
#endif
}

/* ── Pending counter ──────────────────────────────────────────────── */

/* A new fiber, counted into the run that is on (or, with none on, the next). */
static void nurl__pending_inc(NurlFiber *f) {
    pthread_mutex_lock(&nurl__sched.pending_lock);
    f->run = nurl__sched.run;
    NURL_SCHED_PUT(nurl__sched.pending, nurl__sched.pending + 1);
    pthread_mutex_unlock(&nurl__sched.pending_lock);
}

/* Was `f` abandoned by a stop? Nothing runs it again, then: its run's
 * workers are gone, and it is counted in no other. Asked on a worker, or
 * with global_lock or pending_lock held, the answer holds until the caller
 * is through with it. */
static int nurl__fiber_over(const NurlFiber *f) {
    return f->run != __atomic_load_n(&nurl__sched.run, __ATOMIC_RELAXED);
}

static void nurl__pending_dec(void) {
    pthread_mutex_lock(&nurl__sched.pending_lock);
    long long now = nurl__sched.pending - 1;
    NURL_SCHED_PUT(nurl__sched.pending, now);
    if (now <= 0) pthread_cond_broadcast(&nurl__sched.pending_zero);
    pthread_mutex_unlock(&nurl__sched.pending_lock);
}

/* ── Service order ───────────────────────────────────────────────────
 *
 * A worker runs its fibers in the order they became runnable. Every
 * push onto a run queue stamps the fiber with the next value of one
 * clock (rseq), so each queue holds its fibers oldest first, and a
 * worker compares the head of its own queue with the global head and
 * takes the older (nurl__rq_pop_oldest). A yield re-stamps: the fiber
 * goes behind everything that became runnable meanwhile.
 *
 * Before this, the local queue simply came first. A fiber unparked or
 * spilled onto the global queue waited until the local queue emptied —
 * or for the 128th-dispatch starvation guard — while everything pushed
 * locally after it (a spawn, a yield, the netpoller's local share) ran
 * ahead. On a saturated worker that is service out of arrival order,
 * and it is the shape tls-bench measured: handshake p50 below rustls's,
 * p99 well above it (agora #113). Now a worker never runs a fiber
 * while an older one waits in its own queue or the global queue, on
 * any path into them, and a queue that never empties cannot starve the
 * other one. (Across workers the order is looser: a peer runs what it
 * holds or steals. Ready I/O enters the order when it is polled — see
 * the cadence poll in nurl__worker_next.)
 *
 * Stamps of different workers interleave in clock order; a steal moves
 * the victim's oldest half with their stamps, so the thief's queue stays
 * ordered too. One relaxed fetch-add per push.
 *
 * Admission. A fiber parked in an accept (nurl_reactor_wait_accept) runs
 * the moment its listener is polled ready, ahead of everything queued:
 * on Linux the netpoller hands it back to run now, and the poll(2)
 * reactor puts it at the head of the global queue with the oldest stamp
 * there is (nurl__fiber_unpark_admit). What it does is cheap — accept and
 * spawn — and it is how the connections waiting in the kernel's queue
 * enter the service order: each one's fiber is stamped when it is
 * spawned. Queued at the tail like any fiber, the accept waited a full
 * pass of the run queue first, and everything that became runnable
 * meanwhile went ahead of connections that had arrived before it: on a
 * saturated server a connection waited one pass in the kernel's queue
 * and another in the run queue, by however much work happened to be
 * queued at each, and tls-bench's handshake latency spread over twice
 * the rustls range (agora #113).
 *
 * Several fibers may wait to accept on one listener, and readiness there
 * wakes one of them: the rest would find the connection taken. The woken
 * one owes the others the next connection (NurlFiber.accept_due): its next
 * accept, however it ends, wakes one more when another connection waits
 * already (nurl__reactor_accept_done). A listener that is closed or in
 * error wakes them all.
 *
 * The poll(2) reactor is a thread of its own, though, so there the wake
 * itself still waits for that thread's time slice, tens of milliseconds
 * on a loaded FreeBSD or Windows host (agora #137). */
static unsigned long long nurl__rseq_next(void) {
    return __atomic_add_fetch(&nurl__sched.rseq_clock, 1, __ATOMIC_RELAXED);
}

/* The stamp of an admitted fiber (see Admission): older than any the
 * clock hands out once it has started, and not 0, which says "the global
 * queue is empty". */
#define NURL_RSEQ_ADMIT 1ULL

/* Publish the global head's stamp (global_lock held). */
static void nurl__global_head_publish(void) {
    NurlFiber *h = nurl__sched.global_head;
    __atomic_store_n(&nurl__sched.global_head_rseq, h ? h->rseq : 0ULL,
                     __ATOMIC_RELAXED);
}

/* ── Per-worker FIFO runqueue ────────────────────────────────────── */

static void nurl__rq_push_local(NurlWorker *w, NurlFiber *f) {
    f->next = NULL;
    f->rseq = nurl__rseq_next();
    pthread_mutex_lock(&w->rq_lock);
    if (w->rq_tail) w->rq_tail->next = f;
    else            w->rq_head = f;
    w->rq_tail = f;
    __atomic_fetch_add(&w->rq_len, 1, __ATOMIC_RELAXED);
    pthread_mutex_unlock(&w->rq_lock);
}

static NurlFiber *nurl__rq_pop_local(NurlWorker *w) {
    pthread_mutex_lock(&w->rq_lock);
    NurlFiber *f = w->rq_head;
    if (f) {
        w->rq_head = f->next;
        if (!w->rq_head) w->rq_tail = NULL;
        f->next = NULL;
        __atomic_fetch_sub(&w->rq_len, 1, __ATOMIC_RELAXED);
    }
    pthread_mutex_unlock(&w->rq_lock);
    return f;
}

/* Half-steal — take the front half of a victim's queue: one fiber to
 * run now, rest pushed onto our own local queue (relative order kept).
 * Empirically balances load faster than single-fiber stealing. */
static NurlFiber *nurl__rq_steal_from(NurlWorker *victim, NurlWorker *thief) {
    if (victim == thief) return NULL;
    /* Lock-free pre-probe: stealing only takes from a queue of >= 2, so
     * skip victims below that without touching their lock (see the
     * rq_len field note). The locked path below re-counts under the
     * lock, so a stale probe can only cost a wasted lock, never a
     * miscounted steal. */
    if (__atomic_load_n(&victim->rq_len, __ATOMIC_RELAXED) < 2) return NULL;
    NurlFiber *taken_head = NULL, *taken_tail = NULL;
    int count = 0;
    int take = 0;
    pthread_mutex_lock(&victim->rq_lock);
    NurlFiber *p = victim->rq_head;  /* runqueues are short — linear count is fine */
    while (p) { count++; p = p->next; }
    if (count >= 2) {
        take = count / 2;
        taken_head = victim->rq_head;
        p = taken_head;
        for (int i = 1; i < take; i++) p = p->next;
        taken_tail = p;
        victim->rq_head = p->next;
        if (!victim->rq_head) victim->rq_tail = NULL;
        taken_tail->next = NULL;
        __atomic_fetch_sub(&victim->rq_len, take, __ATOMIC_RELAXED);
    }
    pthread_mutex_unlock(&victim->rq_lock);
    if (!taken_head) return NULL;
    NurlFiber *next = taken_head;
    NurlFiber *rest_head = next->next;
    next->next = NULL;
    if (rest_head) {
        pthread_mutex_lock(&thief->rq_lock);
        NurlFiber *rest_tail = rest_head;
        int rest = 0;
        while (rest_tail->next) { rest++; rest_tail = rest_tail->next; }
        rest++;
        if (thief->rq_tail) thief->rq_tail->next = rest_head;
        else                thief->rq_head = rest_head;
        thief->rq_tail = rest_tail;
        __atomic_fetch_add(&thief->rq_len, rest, __ATOMIC_RELAXED);
        pthread_mutex_unlock(&thief->rq_lock);
    }
    return next;
}

/* ── Global runqueue (spawn-from-non-fiber, overflow) ──────────── */

/* Stamped under global_lock, so the global queue is in stamp order even
 * when several threads push at once. (Lock held.) */
static void nurl__global_append(NurlFiber *f) {
    f->next = NULL;
    f->rseq = nurl__rseq_next();
    if (nurl__sched.global_tail) nurl__sched.global_tail->next = f;
    else                         NURL_SCHED_PUT(nurl__sched.global_head, f);
    nurl__sched.global_tail = f;
    NURL_SCHED_PUT(nurl__sched.global_len, nurl__sched.global_len + 1);
    nurl__global_head_publish();
}

/* A fiber that waited goes back to run: 1, or 0 when a stop has abandoned
 * it since. */
static int nurl__rq_push_global(NurlFiber *f) {
    pthread_mutex_lock(&nurl__sched.global_lock);
    int over = nurl__fiber_over(f);
    if (!over) { f->state = NF_RUNNABLE; nurl__global_append(f); }
    pthread_mutex_unlock(&nurl__sched.global_lock);
    return !over;
}

/* A new one, spawned off a worker: counted and queued as one step, so that
 * a stop finds it in both or in neither. 0, and the fiber still the
 * caller's, when a stop has begun: a stop raises `shutdown` before it takes
 * the lock to end its run, so no fiber enters a run that is over. */
static int nurl__rq_push_global_new(NurlFiber *f) {
    pthread_mutex_lock(&nurl__sched.global_lock);
    int runs = !NURL_SCHED_STOPPING();
    if (runs) { nurl__pending_inc(f); nurl__global_append(f); }
    pthread_mutex_unlock(&nurl__sched.global_lock);
    return runs;
}

/* Append a pre-linked chain of n fibers in one lock acquisition — the
 * netpoller's surplus lands here as a single unit, stamped in order. */
static void nurl__rq_push_global_chain(NurlFiber *head, NurlFiber *tail, int n) {
    if (!head) return;
    tail->next = NULL;
    pthread_mutex_lock(&nurl__sched.global_lock);
    for (NurlFiber *p = head; p; p = p->next) p->rseq = nurl__rseq_next();
    if (nurl__sched.global_tail) nurl__sched.global_tail->next = head;
    else                         NURL_SCHED_PUT(nurl__sched.global_head, head);
    nurl__sched.global_tail = tail;
    NURL_SCHED_PUT(nurl__sched.global_len, nurl__sched.global_len + n);
    nurl__global_head_publish();
    pthread_mutex_unlock(&nurl__sched.global_lock);
}

/* An admitted fiber at the head of the global queue, stamped as the
 * oldest: the next worker to look runs it before anything it holds.
 * (The netpoller runs the first of a batch at once, without it.) */
static void nurl__rq_push_global_front(NurlFiber *f) {
    pthread_mutex_lock(&nurl__sched.global_lock);
    if (nurl__fiber_over(f)) { pthread_mutex_unlock(&nurl__sched.global_lock); return; }
    f->state = NF_RUNNABLE;
    f->rseq = NURL_RSEQ_ADMIT;
    f->next = nurl__sched.global_head;
    NURL_SCHED_PUT(nurl__sched.global_head, f);
    if (!nurl__sched.global_tail) nurl__sched.global_tail = f;
    NURL_SCHED_PUT(nurl__sched.global_len, nurl__sched.global_len + 1);
    nurl__global_head_publish();
    pthread_mutex_unlock(&nurl__sched.global_lock);
}

static NurlFiber *nurl__rq_pop_global(void) {
    pthread_mutex_lock(&nurl__sched.global_lock);
    NurlFiber *f = nurl__sched.global_head;
    if (f) {
        NURL_SCHED_PUT(nurl__sched.global_head, f->next);
        if (!nurl__sched.global_head) nurl__sched.global_tail = NULL;
        f->next = NULL;
        NURL_SCHED_PUT(nurl__sched.global_len, nurl__sched.global_len - 1);
        nurl__global_head_publish();
    }
    pthread_mutex_unlock(&nurl__sched.global_lock);
    return f;
}

/* Take a fair share of the global queue: the first fiber to run now,
 * up to (len / worker_count + 1, capped) more onto the local queue.
 * One global-lock acquisition either way (Go's globrunqget shape).
 * Only with w's local queue EMPTY: the share is appended, and anything
 * already queued locally may be newer than it (see "Service order"). */
static NurlFiber *nurl__rq_take_global_batch(NurlWorker *w) {
    pthread_mutex_lock(&nurl__sched.global_lock);
    int len = nurl__sched.global_len;
    if (len <= 0) {
        pthread_mutex_unlock(&nurl__sched.global_lock);
        return NULL;
    }
    int n = len / nurl__sched.worker_count + 1;
    if (n > 16) n = 16;
    /* The share formula exceeds the queue when there is ONE worker
     * (len/1 + 1 = len + 1): the walk below then steps past the last
     * fiber and dereferences NULL. That is every single-core deploy —
     * NURL_WORKERS=1 or a one-CPU container with the per-core default —
     * the first time a fiber lands on the global queue. */
    if (n > len) n = len;
    NurlFiber *head = nurl__sched.global_head;
    NurlFiber *tail = head;
    for (int i = 1; i < n; i++) tail = tail->next;
    NURL_SCHED_PUT(nurl__sched.global_head, tail->next);
    if (!nurl__sched.global_head) nurl__sched.global_tail = NULL;
    NURL_SCHED_PUT(nurl__sched.global_len, nurl__sched.global_len - n);
    nurl__global_head_publish();
    pthread_mutex_unlock(&nurl__sched.global_lock);
    tail->next = NULL;
    NurlFiber *first = head;
    NurlFiber *rest = first->next;
    first->next = NULL;
    if (rest) {
        pthread_mutex_lock(&w->rq_lock);
        int cnt = 0;
        NurlFiber *rt = rest;
        while (rt->next) { cnt++; rt = rt->next; }
        cnt++;
        if (w->rq_tail) w->rq_tail->next = rest;
        else            w->rq_head = rest;
        w->rq_tail = rt;
        __atomic_fetch_add(&w->rq_len, cnt, __ATOMIC_RELAXED);
        pthread_mutex_unlock(&w->rq_lock);
    }
    return first;
}

/* w's next fiber in service order: the head of its own queue or the
 * global head, whichever became runnable first. With its own queue
 * empty it takes a fair share of the global queue; with both non-empty
 * and the global head older, just that one fiber, so its own queue
 * stays ordered. NULL when both are empty. Only w pushes to its own
 * queue (peers only steal from it), so "empty" holds until w pushes. */
static NurlFiber *nurl__rq_pop_oldest(NurlWorker *w) {
    unsigned long long g =
        __atomic_load_n(&nurl__sched.global_head_rseq, __ATOMIC_RELAXED);
    pthread_mutex_lock(&w->rq_lock);
    NurlFiber *f = w->rq_head;
    if (f && (g == 0 || f->rseq < g)) {
        w->rq_head = f->next;
        if (!w->rq_head) w->rq_tail = NULL;
        f->next = NULL;
        __atomic_fetch_sub(&w->rq_len, 1, __ATOMIC_RELAXED);
        pthread_mutex_unlock(&w->rq_lock);
        return f;
    }
    pthread_mutex_unlock(&w->rq_lock);
    if (g == 0) return NULL;
    if (!f) return nurl__rq_take_global_batch(w);
    NurlFiber *gf = nurl__rq_pop_global();
    return gf ? gf : nurl__rq_pop_local(w);   /* a peer took it first */
}

/* Wake one parked worker (if any). Cheap when idle_waiters is 0.
 * Under the netpoller an idle worker may be parked inside the kernel's
 * readiness queue rather than on idle_cv — when nobody is on the cv,
 * poke the poller (eventfd / EVFILT_USER / completion packet) so
 * new runnable work (a spawn, a channel unpark) is picked up without
 * waiting for the next I/O event. Declared here, defined in §25. */
#if defined(NURL_NETPOLLER)
static void nurl__np_poke_if_sleeping(void);
#endif
static void nurl__wake_one(void) {
    pthread_mutex_lock(&nurl__sched.idle_lock);
    int waiters = nurl__sched.idle_waiters;
    if (waiters > 0) pthread_cond_signal(&nurl__sched.idle_cv);
    pthread_mutex_unlock(&nurl__sched.idle_lock);
#if defined(NURL_NETPOLLER)
    if (waiters == 0) nurl__np_poke_if_sleeping();
#endif
}

/* Wake up to n parked workers with one lock acquisition. */
static void nurl__wake_n(int n) {
    pthread_mutex_lock(&nurl__sched.idle_lock);
    int waiters = nurl__sched.idle_waiters;
    if (n > waiters) n = waiters;
    for (int i = 0; i < n; i++) pthread_cond_signal(&nurl__sched.idle_cv);
    pthread_mutex_unlock(&nurl__sched.idle_lock);
#if defined(NURL_NETPOLLER)
    if (waiters == 0) nurl__np_poke_if_sleeping();
#endif
}

static void nurl__wake_all(void) {
    pthread_mutex_lock(&nurl__sched.idle_lock);
    pthread_cond_broadcast(&nurl__sched.idle_cv);
    pthread_mutex_unlock(&nurl__sched.idle_lock);
}

/* ── Fiber lifecycle ─────────────────────────────────────────────── */

#ifdef NURL_FIBER_OWN_CTX
/* Fiber body, own-ctx backend: the entry takes its argument as a plain
 * pointer, so there is no splitting to undo. */
static void nurl__fiber_entry(void *arg) {
    NurlFiber *f = (NurlFiber*)arg;
#ifdef NURL_FIBER_ASAN
    /* First arrival on this stack. NULL: a fresh stack has no fake
     * stack to restore. The out-params are the point of the call — this
     * is where the worker loop's bounds are learned. */
    nurl__asan_arrive(NULL);
#endif
    if (f && f->fn) f->fn(f->env);
    if (f && f->own_env && f->env) { nurl_closure_drop(f->env); f->env = NULL; }
    nurl__context_ended();
    if (f) f->state = NF_DONE;
#if defined(_WIN32) && defined(__x86_64__)
    /* How far down this stack is committed: the kernel moved StackLimit
     * as the guard page went down (nurl__stack_recycle reads it). */
    if (f) { void *lim; __asm__ volatile("movq %%gs:0x10, %0" : "=r"(lim)); f->stack_limit_seen = lim; }
#endif
    NurlWorker *w = nurl__tls_worker;
    if (w) {
#ifdef NURL_FIBER_ASAN
        /* Leaving for good — NULL destroys the fake stack instead of
         * leaking it, which matters because the worker is about to
         * munmap the stack this frame sits on. */
        nurl__asan_leave(NULL);
#endif
        NURL_TSAN_SWITCH(w->tsan);
        /* Never returns: the loop sees NF_DONE and never resumes us. */
        nurl_ctx_switch(&f->ctx, &w->loop_ctx);
    }
    abort();  /* unreachable: a fiber runs only on a worker */
}
#else
/* makecontext on 64-bit POSIX passes args as int (32 bits) — reassemble
 * the fiber pointer from two halves on entry. */
static void nurl__fiber_entry(unsigned hi, unsigned lo) {
    uintptr_t p = ((uintptr_t)hi << 32) | (uintptr_t)lo;
    NurlFiber *f = (NurlFiber*)p;
    if (f && f->fn) f->fn(f->env);
    if (f && f->own_env && f->env) { nurl_closure_drop(f->env); f->env = NULL; }
    nurl__context_ended();
    if (f) f->state = NF_DONE;
    NurlWorker *w = nurl__tls_worker;
    if (w) { NURL_TSAN_SWITCH(w->tsan); setcontext(&w->loop_ctx); }
    pthread_exit(NULL);  /* unreachable */
}
#endif

/* ── fiber-stack cache ──────────────────────────────────────────────
 * Recycled fiber stacks. A fiber-per-connection server churns one
 * stack per accepted conn; paying mmap + mprotect on every spawn and
 * munmap on every exit is 3 syscalls plus — dominating on the free
 * side — cross-CPU TLB-shootdown IPIs for the unmap. All stacks share
 * one geometry (guard + reservation, fixed at compile time), so a plain
 * bounded LIFO of base pointers suffices; the freelist link is stored
 * in the stack's own top bytes (NurlStackHdr, in the page every fiber's
 * first frame uses anyway), so the cache costs no heap and touches no
 * page a fiber would not. The guard page of a cached stack stays
 * inaccessible — recycled stacks keep their overflow protection. Beyond
 * the cap, stacks fall through to munmap; the cap bounds address space
 * at cap × the reservation, and memory at cap × NURL_FIBER_STACK_KEEP
 * plus what the stacks trimmed least recently still hold. */
#define NURL_FIBER_STACK_CACHE_CAP 256
static pthread_mutex_t nurl__stack_cache_lock = PTHREAD_MUTEX_INITIALIZER;
static void  *nurl__stack_cache_head = NULL;
static int    nurl__stack_cache_len  = 0;

/* The top NURL_FIBER_STACK_HDR bytes of a stack, which no frame uses. */
typedef struct {
    void    *next;   /* the cache's freelist link while cached         */
    void    *limit;  /* Windows: the lowest committed byte (StackLimit) */
    unsigned uses;   /* POSIX: recycles since the stack was made        */
} NurlStackHdr;

static NurlStackHdr *nurl__stack_hdr(void *base, size_t total) {
    return (NurlStackHdr *)((char *)base + total - NURL_FIBER_STACK_HDR);
}

#ifdef _WIN32
/* runtime_ctx.c: a fresh context's TIB StackLimit and DeallocationStack. */
void nurl_ctx_set_stack_limits(nurl_ctx_t *ctx, void *limit, void *dealloc);
#endif

/* A fiber stack's memory: `total` bytes whose lowest `guard` bytes fault
 * on any access, so an overflow dies at a deterministic page instead of
 * writing into whatever lies below. NULL when either step fails. */
static long nurl__page_size(void) {
#ifdef _WIN32
    SYSTEM_INFO si;
    GetSystemInfo(&si);
    return (long)si.dwPageSize;
#else
    return sysconf(_SC_PAGESIZE);
#endif
}

static void nurl__stack_unmap(void *base, size_t total) {
#ifdef _WIN32
    (void)total;
    VirtualFree(base, 0, MEM_RELEASE);
#else
    munmap(base, total);
#endif
}

static void *nurl__stack_map(size_t total, size_t guard) {
#ifdef _WIN32
    /* Reserved whole; the top NURL_FIBER_STACK_COMMIT bytes committed, and
     * a PAGE_GUARD page under them for the kernel to grow the stack by.
     * The bottom `guard` bytes stay reserved only: an overflow past the
     * reservation faults there. */
    (void)guard;
    char *base = (char *)VirtualAlloc(NULL, total, MEM_RESERVE, PAGE_READWRITE);
    if (!base) return NULL;
    long pg = nurl__page_size();
    char *commit_lo = base + total - NURL_FIBER_STACK_COMMIT;
    if (!VirtualAlloc(commit_lo, NURL_FIBER_STACK_COMMIT, MEM_COMMIT, PAGE_READWRITE)
        || !VirtualAlloc(commit_lo - pg, (size_t)pg, MEM_COMMIT, PAGE_READWRITE | PAGE_GUARD)) {
        VirtualFree(base, 0, MEM_RELEASE);
        return NULL;
    }
    nurl__stack_hdr(base, total)->limit = commit_lo;
    return base;
#else
#if defined(MAP_ANONYMOUS)
    int mflags = MAP_PRIVATE | MAP_ANONYMOUS;
#else
    int mflags = MAP_PRIVATE | MAP_ANON;
#endif
#ifdef MAP_NORESERVE
    mflags |= MAP_NORESERVE;
#endif
    void *base = mmap(NULL, total, PROT_READ | PROT_WRITE, mflags, -1, 0);
    if (base == MAP_FAILED) return NULL;
    if (mprotect(base, guard, PROT_NONE) != 0) {
        munmap(base, total);
        return NULL;
    }
    return base;
#endif
}

#ifdef NURL_FIBER_STACK_ASAN
/* What a stop abandons, LeakSanitizer has to be told: the fiber stays where
 * it stands, and with it whatever its frames hold, but its stack is a
 * mapping LSan does not read, and nothing need point at the fiber. So a
 * sanitized build keeps a list of the fibers there are, by addresses LSan
 * does not take for any - one that is lost is still a leak - and at a stop
 * those that are over go on a plain list, their stacks named as roots. The
 * process's own end is a stop of that kind for every fiber that has not
 * ended, whoever ends it: exit's functions run before LSan looks, last
 * registered first, and ASan registered its own before main. */
void __lsan_register_root_region(const void *p, size_t size) __attribute__((weak));
void __lsan_unregister_root_region(const void *p, size_t size) __attribute__((weak));
static pthread_mutex_t nurl__san_lock = PTHREAD_MUTEX_INITIALIZER;
static uintptr_t       nurl__san_fibers = ~(uintptr_t)0;
static NurlFiber      *nurl__san_abandoned;
#define NURL_SAN_HIDE(f) (~(uintptr_t)(f))
#define NURL_SAN_SHOW(u) ((NurlFiber *)~(u))

static int             nurl__san_ending;   /* the process ends: 1 */

/* `f` stays where it stands. nurl__san_lock held. */
static void nurl__san_keep(NurlFiber *f) {
    f->san_over = 1;
    f->san_kept = nurl__san_abandoned;
    nurl__san_abandoned = f;
    if (__lsan_register_root_region) __lsan_register_root_region(f->stack_lo, f->stack_usable);
}

static void nurl__san_process_ends(void) {
    pthread_mutex_lock(&nurl__san_lock);
    nurl__san_ending = 1;
    for (NurlFiber *f = NURL_SAN_SHOW(nurl__san_fibers); f; f = NURL_SAN_SHOW(f->san_next)) {
        /* (The workers still run: one may be ending this fiber now.) */
        if (f->san_over || __atomic_load_n(&f->state, __ATOMIC_RELAXED) == NF_DONE) continue;
        nurl__san_keep(f);
    }
    pthread_mutex_unlock(&nurl__san_lock);
}

static void nurl__san_fiber_born(NurlFiber *f) {
    static int at_end;
    pthread_mutex_lock(&nurl__san_lock);
    if (!at_end) at_end = atexit(nurl__san_process_ends) == 0;
    f->san_prev = NURL_SAN_HIDE(NULL);
    f->san_next = nurl__san_fibers;
    if (NURL_SAN_SHOW(nurl__san_fibers)) NURL_SAN_SHOW(nurl__san_fibers)->san_prev = NURL_SAN_HIDE(f);
    nurl__san_fibers = NURL_SAN_HIDE(f);
    if (nurl__san_ending) nurl__san_keep(f);
    pthread_mutex_unlock(&nurl__san_lock);
}

static void nurl__san_fiber_gone(NurlFiber *f) {
    pthread_mutex_lock(&nurl__san_lock);
    NurlFiber *p = NURL_SAN_SHOW(f->san_prev), *n = NURL_SAN_SHOW(f->san_next);
    if (p) p->san_next = f->san_next;
    else   nurl__san_fibers = f->san_next;
    if (n) n->san_prev = f->san_prev;
    if (f->san_over) {
        NurlFiber **pp = &nurl__san_abandoned;
        while (*pp != f) pp = &(*pp)->san_kept;
        *pp = f->san_kept;
        if (__lsan_unregister_root_region) __lsan_unregister_root_region(f->stack_lo, f->stack_usable);
    }
    pthread_mutex_unlock(&nurl__san_lock);
}

/* The run numbered `run` has been stopped. (One that ended before is a
 * handle's to free, and no exception.) */
static void nurl__san_run_over(unsigned long long run) {
    pthread_mutex_lock(&nurl__san_lock);
    for (NurlFiber *f = NURL_SAN_SHOW(nurl__san_fibers); f; f = NURL_SAN_SHOW(f->san_next)) {
        if (f->run != run || f->san_over || f->state == NF_DONE) continue;
        nurl__san_keep(f);
    }
    pthread_mutex_unlock(&nurl__san_lock);
}
#endif

static NurlFiber *nurl__fiber_alloc(void *fn, void *env, int joinable) {
    NurlFiber *f = (NurlFiber*)calloc(1, sizeof(NurlFiber));
    if (!f) return NULL;

    long pg = nurl__page_size();
    if (pg <= 0) pg = 4096;
    size_t guard = ((size_t)NURL_FIBER_GUARD_BYTES + (size_t)pg - 1)
                 / (size_t)pg * (size_t)pg;
    size_t usable = ((size_t)NURL_FIBER_STACK_RESERVE + (size_t)pg - 1)
                  / (size_t)pg * (size_t)pg;
    size_t total = guard + usable;

    void *base = NULL;
    pthread_mutex_lock(&nurl__stack_cache_lock);
    if (nurl__stack_cache_head) {
        base = nurl__stack_cache_head;
        nurl__stack_cache_head = nurl__stack_hdr(base, total)->next;
        nurl__stack_cache_len--;
    }
    pthread_mutex_unlock(&nurl__stack_cache_lock);

    if (!base) {
        base = nurl__stack_map(total, guard);
        if (!base) { free(f); return NULL; }
    }
    f->stack_base = base;
    f->stack_total_sz = total;
    f->stack_lo = (char*)base + guard;
    f->stack_usable = usable;
    f->fake_stack = NULL;
#ifdef NURL_TSAN
    f->tsan = __tsan_create_fiber(0);
#endif
    f->fn = (void(*)(void*))fn;
    f->env = env;
    f->state = NF_RUNNABLE;
    f->joinable = joinable;
    if (joinable) {
        pthread_mutex_init(&f->join_m, NULL);
        pthread_cond_init(&f->join_c, NULL);
    }

#ifdef NURL_FIBER_OWN_CTX
    /* Frames start under the header. */
    nurl_ctx_init(&f->ctx, f->stack_lo, (unsigned long)(usable - NURL_FIBER_STACK_HDR),
                  nurl__fiber_entry, f);
#ifdef _WIN32
    nurl_ctx_set_stack_limits(&f->ctx, nurl__stack_hdr(base, total)->limit, base);
#endif
#else
    if (getcontext(&f->ctx) != 0) {
        nurl__stack_unmap(base, total);
        free(f);
        return NULL;
    }
    f->ctx.uc_stack.ss_sp   = f->stack_lo;
    f->ctx.uc_stack.ss_size = usable - NURL_FIBER_STACK_HDR;
    f->ctx.uc_link          = NULL;     /* worker sets loop_ctx at run-time */
    uintptr_t p = (uintptr_t)f;
    unsigned hi = (unsigned)((p >> 32) & 0xFFFFFFFFu);
    unsigned lo = (unsigned)(p & 0xFFFFFFFFu);
    makecontext(&f->ctx, (void(*)(void))nurl__fiber_entry, 2,
                (int)hi, (int)lo);
#endif
#ifdef NURL_FIBER_STACK_ASAN
    f->run = ~0ULL;   /* of none yet (nurl__pending_inc) */
    nurl__san_fiber_born(f);
#endif
    return f;
}

/* A finished fiber's stack, before it goes back to the cache: no more
 * than its top NURL_FIBER_STACK_KEEP bytes stay memory, so a deep fiber
 * once does not leave the cache holding its depth.
 * - Windows: exact. StackLimit, as the fiber left it, says how far down
 *   the stack is committed. A stack that went past the kept bytes (or
 *   whose fiber never finished) goes back to its fresh state: the top
 *   NURL_FIBER_STACK_COMMIT bytes and a guard page under them. One that
 *   did not costs a comparison, and keeps what it committed.
 * - POSIX: nothing says which pages a fiber touched short of a syscall
 *   (mincore, ~0.9 µs; and a canary word would itself be a page of memory
 *   in every fiber), so every NURL_FIBER_TRIM_EVERY-th recycle of a stack
 *   releases everything under the kept bytes: ~300 ns when nothing was
 *   there, ~5 ns a recycle spread out. A deep fiber's pages stay memory
 *   for at most that many more reuses of its stack. */
/* 1 when the stack may be cached, 0 when it must be unmapped. */
static int nurl__stack_recycle(NurlFiber *f) {
    char *base = (char *)f->stack_base;
    char *keep_lo = base + f->stack_total_sz - NURL_FIBER_STACK_KEEP;
    char *lo = (char *)f->stack_lo;
    NurlStackHdr *h = nurl__stack_hdr(base, f->stack_total_sz);
#ifdef _WIN32
    char *lim = (char *)f->stack_limit_seen;
    if (lim && lim >= keep_lo) { h->limit = lim; return 1; }
    long pg = nurl__page_size();
    char *commit_lo = base + f->stack_total_sz - NURL_FIBER_STACK_COMMIT;
    VirtualFree(lo, (size_t)(commit_lo - lo), MEM_DECOMMIT);
    if (!VirtualAlloc(commit_lo - pg, (size_t)pg, MEM_COMMIT, PAGE_READWRITE | PAGE_GUARD))
        return 0;
    h->limit = commit_lo;
    return 1;
#else
    if (++h->uses % NURL_FIBER_TRIM_EVERY != 0) return 1;
#  if defined(__linux__)
    madvise(lo, (size_t)(keep_lo - lo), MADV_DONTNEED);
#  elif defined(MADV_FREE)
    madvise(lo, (size_t)(keep_lo - lo), MADV_FREE);
#  else
    madvise(lo, (size_t)(keep_lo - lo), MADV_DONTNEED);
#  endif
    return 1;
#endif
}

static void nurl__fiber_free(NurlFiber *f) {
    if (!f) return;
#ifdef NURL_FIBER_STACK_ASAN
    nurl__san_fiber_gone(f);
#endif
#ifdef NURL_TSAN
    if (f->tsan) __tsan_destroy_fiber(f->tsan);
#endif
    nurl__rctx_release(f->rctx);
    if (f->joinable) {
        pthread_mutex_destroy(&f->join_m);
        pthread_cond_destroy(&f->join_c);
    }
    if (f->stack_base) {
        /* Recycle onto the stack cache (see its header note); the link
         * lives in the stack's header, at its top. */
        int cached = 0;
        int reusable = nurl__stack_recycle(f);
        pthread_mutex_lock(&nurl__stack_cache_lock);
        if (reusable && nurl__stack_cache_len < NURL_FIBER_STACK_CACHE_CAP) {
            nurl__stack_hdr(f->stack_base, f->stack_total_sz)->next = nurl__stack_cache_head;
            nurl__stack_cache_head = f->stack_base;
            nurl__stack_cache_len++;
            cached = 1;
        }
        pthread_mutex_unlock(&nurl__stack_cache_lock);
        if (!cached) nurl__stack_unmap(f->stack_base, f->stack_total_sz);
    }
    free(f);
}

/* The runtime, running: started now if no thread has, or if the last one
 * was stopped. A fiber spawns into the runtime it runs on, even one that is
 * stopping. */
static void nurl__sched_ensure(void) {
    if (__builtin_expect(__atomic_load_n(&nurl__sched.initialized, __ATOMIC_ACQUIRE) && !NURL_SCHED_STOPPING(), 1)) return;
    if (!nurl__tls_worker) nurl_runtime_init(0);
}

/* Enqueue a fresh fiber — local queue if on a worker, else global, of a
 * runtime that runs: one that another thread stops meanwhile is started
 * anew. Bumps pending and wakes one idle worker. */
static void nurl__enqueue_new(NurlFiber *f) {
    NurlWorker *w = nurl__tls_worker;
    if (w) { nurl__pending_inc(f); nurl__rq_push_local(w, f); }
    else   while (!nurl__rq_push_global_new(f)) nurl_runtime_init(0);
    nurl__wake_one();
}

/* A fiber that could not be created cannot be handed back. `spawn` in
 * stdlib/std/async.nu returns a Fiber, not a Result, so a zero here
 * becomes a handle to nothing: the body never runs and the program
 * reports whatever the missing worker's absence looks like — measured
 * on a small machine, a program that asked for 200 fibers printed the
 * count of the 11 it got and exited 0. The runtime already aborts when
 * malloc fails; a fiber stack is an allocation like any other. */
static void nurl__fiber_spawn_failed(void) {
    fprintf(stderr, "nurl: cannot create a fiber — out of memory for its "
                    "stack (or the stack could not be protected)\n");
    fflush(stderr);
    fflush(stdout);
    abort();
}

/* noinline on the whole spawn family: nurl__enqueue_new reads the
 * __thread nurl__tls_worker, and letting LTO inline a spawn into NURL
 * code mislowers that TLS access (same class as nurl_fiber_current
 * below — measured as a fiber enqueued onto a queue no worker ever
 * drains: the async HTTP test hung deterministically the moment a NEW
 * spawn entry point was added and inlined, while the existing ones
 * dodged it only by the optimizer's inlining choices). */
__attribute__((noinline))
long long nurl_fiber_spawn(void *fn, void *env) {
    if (!fn) return 0;
    nurl__sched_ensure();
    void *own = nurl_closure_own_copy(env);
    void *locals = nurl__locals_for_new(own);
    NurlFiber *f = nurl__fiber_alloc(fn, own, 0);
    if (!f) nurl__fiber_spawn_failed();
    f->own_env = 1;
    f->locals = locals;
    nurl__enqueue_new(f);
    return (long long)(uintptr_t)f;
}

/* Every spawn runs on its OWN copy of the closure env (docs/MEMORY.md
 * §7.4), dropped after the fiber body returns (see NurlFiber.own_env):
 * the spawner's env stays the spawner's, so a closure spawned a hundred
 * times — or spawned and then dropped at the end of the spawner's scope —
 * is never read after its owner released it. `_owned` is the historical
 * name for the same thing. */
__attribute__((noinline))
long long nurl_fiber_spawn_owned(void *fn, void *env) {
    return nurl_fiber_spawn(fn, env);
}

__attribute__((noinline))
long long nurl_fiber_spawn_joinable(void *fn, void *env) {
    if (!fn) return 0;
    nurl__sched_ensure();
    void *own = nurl_closure_own_copy(env);
    void *locals = nurl__locals_for_new(own);
    NurlFiber *f = nurl__fiber_alloc(fn, own, 1);
    if (!f) nurl__fiber_spawn_failed();
    f->own_env = 1;
    f->locals = locals;
    nurl__enqueue_new(f);
    return (long long)(uintptr_t)f;
}

/* noinline keeps the __thread TLS load on this side of the LTO
 * boundary — LTO across the NURL/C edge mislowered the TLS access. */
__attribute__((noinline))
void nurl_fiber_yield(void) {
    NurlWorker *w = nurl__tls_worker;
    if (!w) return;
    NurlFiber *cur = w->current;
    if (!cur) return;
    cur->state = NF_RUNNABLE;
    /* Do NOT publish to the run queue here. If we pushed before the
     * swap-out, another worker could steal this fiber, run it to
     * completion, and free it — all before the worker loop finishes
     * reading f->state after the swap returns (a heap-use-after-free).
     * The worker loop re-queues it (see the NF_RUNNABLE branch) only
     * once it is done inspecting the fiber, keeping it private until its
     * context is fully saved. */
    nurl__swap_to_loop(cur, w);
}

__attribute__((noinline))
long long nurl_fiber_current(void) {
    NurlWorker *w = nurl__tls_worker;
    if (!w) return 0;
    NurlFiber *cur = __atomic_load_n(&w->current, __ATOMIC_SEQ_CST);
    return (long long)(uintptr_t)cur;
}

__attribute__((noinline))
long long nurl_fiber_worker_id(void) {
    NurlWorker *w = nurl__tls_worker;
    return w ? (long long)w->id : -1;
}

/* Park-with-mutex from inside a fiber; caller holds `mutex_h`.
 *
 * Lost-wakeup-free handoff:
 *   1. Caller registers the fiber on the waiter list under the mutex,
 *      then calls this — pending_unlock = mutex_h, state = PARKED,
 *      swap-out into the worker loop.
 *   2. Worker observes PARKED and releases pending_unlock AFTER swap-
 *      out completes. Only now can a sender grab the mutex and see the
 *      stable PARKED state.
 *   3. Sender pops the waiter and nurl_fiber_unparks it; state goes to
 *      RUNNABLE, global queue, wake-one. Resumed fiber re-locks the
 *      mutex and re-checks its predicate. */
__attribute__((noinline))
void nurl_fiber_park_with_mutex(long long mutex_h) {
    NurlWorker *w = nurl__tls_worker;
    if (!w) return;
    NurlFiber *cur = w->current;
    if (!cur) return;
    pthread_mutex_t *m = (pthread_mutex_t *)(uintptr_t)mutex_h;
    cur->pending_unlock = m;
    cur->state = NF_PARKED;
    nurl__swap_to_loop(cur, w);
}

/* A fiber woken from a worker joins THAT worker's queue (Go's `runnext`
 * reason): the waker and the woken work on the same data — a connection's
 * loop and the stream it just handed bytes, a stream and the loop it
 * handed an answer — and the woken one runs where that data is still in
 * cache, after the waker yields. An idle peer still takes it when the
 * queue holds more (stealing takes from a queue of two or more). Woken
 * from off a worker (a plain thread, a signal), it goes to the global
 * queue as before. noinline: it reads the __thread worker (see the spawn
 * family's note).
 *
 * 1 when the fiber will run, 0 when it never will: a stop abandoned it
 * where it waits (nurl__fiber_over), and a waker with others to choose from
 * goes on to the next one. Put back on a queue, the fiber ran in the next
 * run of the runtime, which had not counted it: runtime_run returned with
 * fibers still running. */
__attribute__((noinline))
long long nurl_fiber_unpark(long long fiber_h) {
    NurlFiber *f = (NurlFiber*)(uintptr_t)fiber_h;
    if (!f) return 0;
    NurlWorker *w = nurl__tls_worker;
    if (w) {
        if (nurl__fiber_over(f)) return 0;
        f->state = NF_RUNNABLE;
        nurl__rq_push_local(w, f);
    } else if (!nurl__rq_push_global(f)) return 0;
    nurl__wake_one();
    return 1;
}

/* nurl_fiber_unpark for a fiber parked in an accept: it runs next
 * (Admission, under "Service order"). */
static void nurl__fiber_unpark_admit(NurlFiber *f) {
    if (!f) return;
    nurl__rq_push_global_front(f);
    nurl__wake_one();
}

/* The fibers a thread waits for in a join, under pending_lock: a stop that
 * abandons one of them ends its join (nurl__wake_waiting_threads). */
static NurlFiber *nurl__joined;
static void nurl__sched_finish_stop(void);

/* Wait until the target fiber is through, then free it. A handle is joined
 * or detached once (std/async.nu's Fiber is move-only). A fiber that joins
 * parks, and its worker runs others meanwhile — the target among them: a
 * worker that blocked here waited for a fiber no worker was left to run.
 * A target that a stop has abandoned never ends: the join returns, and the
 * fiber stays where it stands, for what it waits on may still name it.
 * noinline: it reads the __thread worker (see the spawn family's note). */
__attribute__((noinline))
void nurl_fiber_join(long long fiber) {
    NurlFiber *f = (NurlFiber*)(uintptr_t)fiber;
    if (!f || !f->joinable) return;
    NurlWorker *w = nurl__tls_worker;
    NurlFiber *me = w ? w->current : NULL;
    if (me) {
        /* (Over, and not released before the stop: it never will be. This
         * fiber's own run does not end while it runs.) */
        int over = nurl__fiber_over(f);
        pthread_mutex_lock(&f->join_m);
        while (!f->released) {
            if (over) { pthread_mutex_unlock(&f->join_m); return; }
            f->joiner = me;
            nurl_fiber_park_with_mutex((long long)(uintptr_t)&f->join_m);
            pthread_mutex_lock(&f->join_m);
        }
    } else {
        pthread_mutex_lock(&nurl__sched.pending_lock);
        int over = nurl__fiber_over(f);
        if (!over) {
            f->joined_prev = NULL;
            f->joined_next = nurl__joined;
            if (nurl__joined) nurl__joined->joined_prev = f;
            nurl__joined = f;
        }
        pthread_mutex_unlock(&nurl__sched.pending_lock);
        if (over) {
            /* (It may have ended before the stop.) */
            pthread_mutex_lock(&f->join_m);
            if (!f->released) { pthread_mutex_unlock(&f->join_m); return; }
        } else {
            pthread_mutex_lock(&f->join_m);
            while (!f->released && !nurl__fiber_over(f)) {
                if (!NURL_SCHED_STOPPING()) { pthread_cond_wait(&f->join_c, &f->join_m); continue; }
                pthread_mutex_unlock(&f->join_m);
                nurl__sched_finish_stop();
                pthread_mutex_lock(&f->join_m);
            }
            int released = f->released;
            pthread_mutex_unlock(&f->join_m);
            pthread_mutex_lock(&nurl__sched.pending_lock);
            if (f->joined_prev) f->joined_prev->joined_next = f->joined_next;
            else                nurl__joined = f->joined_next;
            if (f->joined_next) f->joined_next->joined_prev = f->joined_prev;
            pthread_mutex_unlock(&nurl__sched.pending_lock);
            if (!released) return;
            pthread_mutex_lock(&f->join_m);
        }
    }
    f->done_taken = 1;
    pthread_mutex_unlock(&f->join_m);
    nurl__fiber_free(f);
}

/* A joinable fiber nobody will join (its handle was dropped): free it now
 * if the worker is through with it, else let the worker free it then. */
void nurl_fiber_detach(long long fiber) {
    NurlFiber *f = (NurlFiber*)(uintptr_t)fiber;
    if (!f || !f->joinable) return;
    pthread_mutex_lock(&f->join_m);
    int done = f->released;
    if (!done) f->detached = 1;
    pthread_mutex_unlock(&f->join_m);
    if (done) nurl__fiber_free(f);
}

/* ── Worker loop ─────────────────────────────────────────────────── */

#if defined(__linux__)
#include <sched.h>   /* sched_getaffinity, CPU_COUNT (under _GNU_SOURCE) */
/* ceil(quota / period) from a cgroup cpu limit, or 0 when unlimited or
 * unreadable. v2: one file "cpu.max" = "<quota|max> <period>"; v1: two
 * files cpu.cfs_quota_us (-1 = none) and cpu.cfs_period_us. */
static long long nurl__cgroup_cpu_limit(void) {
    char buf[64];
    FILE *f = fopen("/sys/fs/cgroup/cpu.max", "r");
    if (f) {
        long long quota = 0, period = 0;
        int ok = fscanf(f, "%lld %lld", &quota, &period) == 2;
        fclose(f);
        if (ok && quota > 0 && period > 0) return (quota + period - 1) / period;
        /* "max <period>" fails the %lld on "max": unlimited */
        return 0;
    }
    f = fopen("/sys/fs/cgroup/cpu/cpu.cfs_quota_us", "r");
    if (!f) f = fopen("/sys/fs/cgroup/cpu,cpuacct/cpu.cfs_quota_us", "r");
    if (f) {
        long long quota = -1, period = 0;
        if (!fgets(buf, sizeof buf, f)) buf[0] = 0;
        fclose(f);
        quota = atoll(buf);
        if (quota <= 0) return 0;
        FILE *p = fopen("/sys/fs/cgroup/cpu/cpu.cfs_period_us", "r");
        if (!p) p = fopen("/sys/fs/cgroup/cpu,cpuacct/cpu.cfs_period_us", "r");
        if (!p) return 0;
        if (!fgets(buf, sizeof buf, p)) buf[0] = 0;
        fclose(p);
        period = atoll(buf);
        if (period <= 0) return 0;
        return (quota + period - 1) / period;
    }
    return 0;
}
#endif

/* HOSTED ONLY (this file is the half a freestanding target does not
 * have; the unikernel's cooperative runtime never sizes a pool).
 * How many threads can run at once FOR THIS PROCESS — the number the
 * fiber scheduler sizes its worker pool by. Not the machine's CPU count:
 * a process pinned with taskset/cpuset to 6 of 12 hardware threads, or
 * capped by a container's cgroup CPU quota, gets exactly that many
 * runnable threads, and every worker beyond it is a thread the kernel
 * has to time-slice against a sibling. Measured on the reference host
 * (12 hardware threads, server pinned to cores 0-5): the online count
 * gave 12 workers on 6 cores — 0.75 context switches and 0.2 CPU
 * migrations PER REQUEST at 20 connections, 124k req/s at p50 0.135 ms;
 * six workers gave 153k at p50 0.115 ms with 50x fewer migrations. This
 * is what Rust's std::thread::available_parallelism() returns, and thus
 * what the tokio peer sizes itself by. Falls back to nurl_cpu_count. */
long long nurl_available_parallelism(void) {
    long long n = nurl_cpu_count();
#if defined(__linux__)
    {
        cpu_set_t set;
        CPU_ZERO(&set);
        if (sched_getaffinity(0, sizeof set, &set) == 0) {
            long long c = (long long)CPU_COUNT(&set);
            if (c > 0 && c < n) n = c;
        }
        long long q = nurl__cgroup_cpu_limit();
        if (q > 0 && q < n) n = q;
    }
#elif defined(_WIN32)
    {
        DWORD_PTR pmask = 0, smask = 0;
        if (GetProcessAffinityMask(GetCurrentProcess(), &pmask, &smask) && pmask) {
            long long c = 0;
            while (pmask) { c += (long long)(pmask & 1); pmask >>= 1; }
            if (c > 0 && c < n) n = c;
        }
    }
#endif
    return n > 0 ? n : 1;
}

/* ── Spin-before-park ─────────────────────────────────────────────
 * Before a fiber parks on an fd, a worker with nothing else to run may
 * probe the fd for a while instead: a park and its wake cost a blocking
 * epoll_wait, a scheduler wake-up and a context switch, and on a
 * keep-alive connection the peer's next request often lands within
 * tens of microseconds. At c=1 that is the difference between ~12 k and
 * ~28 k req/s at half the latency (and, where the kernel's park path is
 * expensive, lower CPU per request too). But a probe window that does
 * NOT end in readiness is CPU burned for nothing — a client with think
 * time between requests, an idle keep-alive connection, a listener:
 * spinning a fixed 256 poll(2) calls (80 to 250 µs, by the machine's
 * syscall cost) on each of those multiplied the CPU of a lightly loaded
 * server several times over.
 *
 * So each fiber keeps an estimate of how long its waits take — every
 * wait counts, a spin that caught the fd and a park alike, measured
 * from the start of the wait to its end — and spins only when that
 * estimate is below the cap, for twice the estimate (plus a margin), or
 * for the whole cap while it has no estimate yet. A sample is clamped
 * at twice the cap: a wait that long says "do not spin" as clearly as a
 * longer one, and one stray stall must not keep a steady peer unspun
 * for long. The cap is NURL_SPIN_US (µs; 0 = never spin), else 100 µs,
 * else 0 under a cgroup CPU quota or with one usable CPU, where a burned
 * core is somebody else's time. As before only a runtime with at most
 * four live fibers spins at all: a loaded server's workers always have
 * something to run, and spinning there was measured to cost 15-20 % of
 * c=10..50 throughput.
 *
 * The reads of `pending` and the queues are racy by design: a stale
 * answer only mis-sizes a spin, never loses a wakeup — the park that
 * follows re-registers with the poller from scratch. */
static long long nurl__spin_cap_ns = -1;   /* -1 = not decided yet */

static long long nurl__spin_cap(void) {
    long long cap = __atomic_load_n(&nurl__spin_cap_ns, __ATOMIC_RELAXED);
    if (cap >= 0) return cap;
    const char *e = getenv("NURL_SPIN_US");
    if (e && *e) {
        cap = atoll(e) * 1000LL;
    } else {
        cap = 100000LL;
        if (nurl_available_parallelism() < 2) cap = 0;
#if defined(__linux__)
        if (nurl__cgroup_cpu_limit() > 0) cap = 0;
#endif
    }
    if (cap < 0) cap = 0;
    __atomic_store_n(&nurl__spin_cap_ns, cap, __ATOMIC_RELAXED);
    return cap;
}

/* Fold one observed wait into the fiber's estimate (weight 1/4). */
static void nurl__spin_observe(NurlFiber *f, long long waited, long long cap) {
    if (waited < 0) waited = 0;
    if (waited > 2 * cap) waited = 2 * cap;
    f->wait_ewma_ns += (waited - f->wait_ewma_ns) / 4;
}

/* 1 when `fd` became ready for `events` within the fiber's spin window
 * (the caller skips the park), 0 to park. `t0` is the wait's start. */
static int nurl__spin_ready(NurlWorker *w, NurlFiber *f, long long fd, short events,
                            long long t0, long long cap) {
    if (fd < 0 || cap <= 0) return 0;
    if (__atomic_load_n(&nurl__sched.pending, __ATOMIC_RELAXED) > 4) return 0;
    long long est = f->wait_ewma_ns;
    if (est >= cap) return 0;
    long long budget = est == 0 ? cap : 2 * est + 10000LL;
    if (budget > cap) budget = cap;
    for (;;) {
        /* Other work for this worker: park now and run it. */
        if (__atomic_load_n(&w->rq_len, __ATOMIC_RELAXED) > 0) return 0;
        if (__atomic_load_n(&nurl__sched.global_head, __ATOMIC_RELAXED)) return 0;
        nurl_pollfd_t probe;
        probe.fd = (nurl_sockfd_t)fd;
        probe.events = events;
        probe.revents = 0;
        int pr = nurl__poll(&probe, 1, 0);
        long long t = nurl_monotonic_ns() - t0;
        if (pr > 0) { nurl__spin_observe(f, t, cap); return 1; }
#ifdef _WIN32
        if (pr < 0) return 0;          /* WSAPoll has no EINTR */
#else
        if (pr < 0 && errno != EINTR) return 0;
#endif
        if (t >= budget) return 0;
    }
}

/* xorshift32 — branch-free victim picker. */
static unsigned nurl__rng_next(unsigned *st) {
    unsigned x = *st;
    if (x == 0) x = 0x9E3779B9u;
    x ^= x << 13;
    x ^= x >> 17;
    x ^= x << 5;
    *st = x;
    return x;
}

/* Netpoller hooks (NURL_NETPOLLER): an idle worker BECOMES the I/O
 * poller — it takes the poll lease and blocks in the kernel's readiness
 * queue (epoll_wait / kevent / GetQueuedCompletionStatusEx) itself, and a ready
 * fiber is resumed directly on that worker with no queue hop, no
 * cross-thread wake chain and no core migration. Definitions live in
 * §25; declared here because the worker loop precedes it. */
#if defined(NURL_NETPOLLER)
static NurlFiber *nurl__np_poll(NurlWorker *w, int *held);
static NurlFiber *nurl__np_poll_nowait(NurlWorker *w);
static void       nurl__np_poke_if_sleeping(void);
#endif

/* Next runnable for `w`: the oldest of its own queue and the global
 * queue → steal up to 2×worker_count peers → global → block in the
 * netpoller (NURL_NETPOLLER; one worker at a time) → park on idle_cv.
 * NULL on shutdown. */
static NurlFiber *nurl__worker_next(NurlWorker *w) {
    for (;;) {
        if (NURL_SCHED_STOPPING()) return NULL;
        unsigned tick = ++w->tick;
#if defined(NURL_NETPOLLER)
        /* Cadence poll: drain the readiness queue every 16th dispatch
         * whatever is queued. I/O that is ready but not yet polled has
         * no place in the service order at all, and everything that
         * becomes runnable meanwhile goes ahead of it; polling only once
         * the local queue emptied (or every 128th dispatch) let a busy
         * worker leave a ready connection in the epoll instance for
         * hundreds of dispatches. What the poll wakes joins the TAIL
         * (nurl__np_hand_out). A saturated pool also no longer lives in
         * feast-famine cycles, nobody polling until the queues exhaust
         * and the whole pool then stalling on one big poll. */
        if (__builtin_expect((tick & 15u) == 0, 0)) {
            NurlFiber *nf = nurl__np_poll_nowait(w);
            if (nf) return nf;
        }
#else
        (void)tick;
#endif
        NurlFiber *f = nurl__rq_pop_oldest(w);
        if (f) return f;
#if defined(NURL_NETPOLLER)
        {
            NurlFiber *nf = nurl__np_poll_nowait(w);
            if (nf) return nf;
        }
#endif
        int wc = nurl__sched.worker_count;
        for (int tries = 0; tries < wc * 2; tries++) {
            int victim_id = (int)(nurl__rng_next(&w->steal_rng) % (unsigned)wc);
            NurlWorker *victim = &nurl__sched.workers[victim_id];
            if (victim == w) continue;
            NurlFiber *st = nurl__rq_steal_from(victim, w);
            if (st) {
                /* Wake cascade: a steal takes HALF the victim's queue,
                 * so a haul that leaves fibers in our own queue means
                 * there is more parallelism to hand out — recruit the
                 * next idle peer, which steals half of ours and wakes
                 * the next in turn. One wake per doubling instead of
                 * one wake per fiber: the netpoller's batch (up to 128
                 * ready fibers pushed to one worker's queue) fans out
                 * across the pool in log2 steps without a global-queue
                 * convoy. */
                if (__atomic_load_n(&w->rq_len, __ATOMIC_RELAXED) > 0)
                    nurl__wake_one();
                return st;
            }
        }
        f = nurl__rq_take_global_batch(w);
        if (f) return f;
#if defined(NURL_NETPOLLER)
        {
            /* Try to become the poller. Held-but-empty (a wake poke, a
             * timer pass) loops back to re-check the queues; lease
             * taken by a peer falls through to the idle park, from
             * which the poller's own wake_one calls recruit us. */
            int held = 0;
            NurlFiber *nf = nurl__np_poll(w, &held);
            if (nf) return nf;
            if (held) continue;
        }
#endif
        pthread_mutex_lock(&nurl__sched.idle_lock);
        if (NURL_SCHED_STOPPING()) {
            pthread_mutex_unlock(&nurl__sched.idle_lock);
            return NULL;
        }
        nurl__sched.idle_waiters++;
        /* Re-check the queues now that we are counted as a waiter. A
         * spawn that pushed after our last look and then ran wake_one
         * BEFORE we took idle_lock saw idle_waiters == 0 and signalled
         * nobody — parking now would sleep through that fiber for good
         * (runtime_init 1 + spawn + runtime_run hung with both threads
         * on a futex, 1 run in ~12 under load). The pusher releases
         * global_lock before it takes idle_lock, so its push is visible
         * here; a push after this point finds us counted and signals. */
        if (__atomic_load_n(&nurl__sched.global_len, __ATOMIC_ACQUIRE) > 0 ||
            __atomic_load_n(&w->rq_len, __ATOMIC_ACQUIRE) > 0) {
            nurl__sched.idle_waiters--;
            pthread_mutex_unlock(&nurl__sched.idle_lock);
            continue;
        }
        pthread_cond_wait(&nurl__sched.idle_cv, &nurl__sched.idle_lock);
        nurl__sched.idle_waiters--;
        pthread_mutex_unlock(&nurl__sched.idle_lock);
    }
}

static void *nurl__worker_loop(void *arg) {
    NurlWorker *w = (NurlWorker*)arg;
    nurl__tls_worker = w;
    w->steal_rng = (unsigned)(0xC2B2AE35u ^ (unsigned)(w->id * 2654435761u));
    for (;;) {
        NurlFiber *f = nurl__worker_next(w);
        if (!f) break;     /* shutdown */
        f->state = NF_RUNNING;
        __atomic_store_n(&w->current, f, __ATOMIC_SEQ_CST);
        /* The fiber's recovery state in, the worker's out — and back
         * after it suspends or ends (see NurlFiber.rctx). */
        nurl__rctx_swap(f->rctx);
        nurl__swap_to_fiber(w, f);
        nurl__rctx_swap(f->rctx);
        __atomic_store_n(&w->current, (NurlFiber*)NULL, __ATOMIC_SEQ_CST);
        if (f->state == NF_DONE) {
            if (f->joinable) {
                pthread_mutex_lock(&f->join_m);
                f->released = 1;
                int detached = f->detached;
                NurlFiber *joiner = f->joiner;
                f->joiner = NULL;
                pthread_cond_broadcast(&f->join_c);
                pthread_mutex_unlock(&f->join_m);
                /* The joiner does the free — or, detached, nobody will. */
                if (detached) nurl__fiber_free(f);
                else if (joiner) nurl_fiber_unpark((long long)(uintptr_t)joiner);
            } else {
                nurl__fiber_free(f);
            }
            nurl__pending_dec();
        } else if (f->state == NF_PARKED) {
            /* Release pending_unlock AFTER swap-out so the waker only
             * observes the fiber once its context is fully saved. Same
             * race-closer for reactor parks (activate then poke). Capture
             * BOTH handoff fields before releasing the mutex: once pm is
             * unlocked a sender may unpark (and eventually free) the
             * fiber, so reading f->pending_reactor_wait afterward would
             * race. */
            extern void nurl__reactor_activate(struct NurlReactorWait *w);
            pthread_mutex_t *pm = f->pending_unlock;
            struct NurlReactorWait *prw = f->pending_reactor_wait;
            f->pending_unlock = NULL;
            f->pending_reactor_wait = NULL;
            if (pm) {
#ifdef NURL_TSAN
                nurl__tsan_take_mutex(pm);
#endif
                pthread_mutex_unlock(pm);
            }
            if (prw) nurl__reactor_activate(prw);
        } else {
            /* NF_RUNNABLE — the fiber yielded. Publish it to our local
             * run queue now, after all reads of f above; before this
             * point the fiber is private to this worker, which closes the
             * steal-then-free race against the f->state read. */
            nurl__rq_push_local(w, f);
        }
    }
    nurl__tls_worker = NULL;
    /* A switch between two contexts with no recover frame leaves their
     * idle journal storage where it is (nurl__rctx_swap), so the worker
     * may end holding a buffer a fiber grew: it goes with the worker. */
    nurl__journal_thread_exit();
    return NULL;
}

/* ── Runtime lifecycle ────────────────────────────────────────────── */

void nurl__reactor_rearm(void);
void nurl__reactor_shutdown(void);
void nurl__reactor_shutdown_signal(void);
void nurl__reactor_cleanup(void);

/* Worker pthreads the M:N runtime runs (0 before runtime_init). */
long long nurl_runtime_worker_count(void) {
    return __atomic_load_n(&nurl__sched.initialized, __ATOMIC_ACQUIRE) ? (long long)nurl__sched.worker_count : 0;
}

/* Start the workers. nurl__sched_life held, the runtime not running. From
 * `shutdown` on another thread may spawn into this run, so the global queue
 * and `pending`, which the last stop left empty, are not set here. */
static void nurl__sched_start(long long worker_count) {
    NURL_SCHED_PUT(nurl__sched.shutdown, 0);
    nurl__reactor_rearm();
    int wc = (int)worker_count;
    if (wc <= 0) {
        const char *env = getenv("NURL_WORKERS");
        if (env && *env) wc = (int)nurl__parse_ul(env, NULL);
        if (wc <= 0) {
            /* One worker per thread this PROCESS may run — the affinity
             * mask and the cgroup quota, not the machine's CPU count
             * (see nurl_available_parallelism in runtime_core.c for the
             * measurement that made the difference visible). */
            long long n = nurl_available_parallelism();
            wc = (n > 0) ? (int)n : 2;
        }
    }
    if (wc < 1) wc = 1;
    if (wc > NURL_MAX_WORKERS) wc = NURL_MAX_WORKERS;
    nurl__sched.worker_count = wc;

    for (int i = 0; i < wc; i++) {
        NurlWorker *w = &nurl__sched.workers[i];
        w->id = i;
        w->started = 0;
        w->current = NULL;
        w->fake_stack = NULL;
        w->rq_head = w->rq_tail = NULL;
        __atomic_store_n(&w->rq_len, 0, __ATOMIC_RELAXED);
        pthread_mutex_init(&w->rq_lock, NULL);
        w->steal_rng = (unsigned)(0xC2B2AE35u ^ (unsigned)(i * 2654435761u));
    }
    __atomic_store_n(&nurl__sched.initialized, 1, __ATOMIC_RELEASE);

    for (int i = 0; i < wc; i++) {
        NurlWorker *w = &nurl__sched.workers[i];
        if (pthread_create(&w->thread, NULL, nurl__worker_loop, w) == 0) {
            w->started = 1;
        }
    }
}

/* Every thread that waits for fibers looks again: those in runtime_run, and
 * those that join one. pending_lock held. */
static void nurl__wake_waiting_threads(void) {
    pthread_cond_broadcast(&nurl__sched.pending_zero);
    for (NurlFiber *f = nurl__joined; f; f = f->joined_next) {
        pthread_mutex_lock(&f->join_m);
        pthread_cond_broadcast(&f->join_c);
        pthread_mutex_unlock(&f->join_m);
    }
}

/* Tell the workers to leave and every runtime_run to return. */
static void nurl__sched_signal_stop(void) {
    NURL_SCHED_PUT(nurl__sched.shutdown, 1);
    nurl__wake_all();
    pthread_mutex_lock(&nurl__sched.pending_lock);
    nurl__wake_waiting_threads();
    pthread_mutex_unlock(&nurl__sched.pending_lock);
}

/* Stop the workers and take the runtime down. nurl__sched_life held, the
 * runtime running, and not on one of its workers. */
static void nurl__sched_stop(void) {
    nurl__sched_signal_stop();
    nurl__reactor_shutdown();
    /* Workers must be joined before scheduler state is torn down — ALL of
     * them before any run-queue lock goes: a worker not yet joined may
     * still be stealing from one that has been. Destroying worker i's
     * rq_lock right after joining i let a later worker lock the destroyed
     * mutex; glibc then refuses the unlock (EINVAL on __kind -1), the lock
     * stays held by a thread that has exited, and every other worker —
     * and this join — waits on it for good (async_basic, ~1 run in 100
     * under load). */
    for (int i = 0; i < nurl__sched.worker_count; i++) {
        NurlWorker *w = &nurl__sched.workers[i];
        if (w->started) pthread_join(w->thread, NULL);
        w->started = 0;
    }
    /* The poller goes when no worker is left: until then a fiber can still
     * reach it, park in it, and be the first to start it. */
    nurl__reactor_cleanup();
    for (int i = 0; i < nurl__sched.worker_count; i++) {
        NurlWorker *w = &nurl__sched.workers[i];
        w->rq_head = w->rq_tail = NULL;
        pthread_mutex_destroy(&w->rq_lock);
    }
    /* The fibers still queued are abandoned, as those that wait are: what
     * their frames and closures hold cannot be dropped from here. This run
     * is over with them (nurl__fiber_over). */
    pthread_mutex_lock(&nurl__sched.global_lock);
    NURL_SCHED_PUT(nurl__sched.global_head, NULL);
    nurl__sched.global_tail = NULL;
    NURL_SCHED_PUT(nurl__sched.global_len, 0);
    nurl__global_head_publish();
    pthread_mutex_lock(&nurl__sched.pending_lock);
    NURL_SCHED_PUT(nurl__sched.pending, 0);
#ifdef NURL_FIBER_STACK_ASAN
    nurl__san_run_over(nurl__sched.run);
#endif
    NURL_SCHED_PUT(nurl__sched.run, nurl__sched.run + 1);
    nurl__wake_waiting_threads();
    pthread_mutex_unlock(&nurl__sched.pending_lock);
    pthread_mutex_unlock(&nurl__sched.global_lock);
    __atomic_store_n(&nurl__sched.initialized, 0, __ATOMIC_RELEASE);
}

/* Any thread may be the first to need the runtime, and several may at
 * once: one starts it, the others wait until it runs. */
void nurl_runtime_init(long long worker_count) {
    if (nurl__tls_worker) return;   /* a fiber: it runs on one */
    pthread_mutex_lock(&nurl__sched_life);
    if (nurl__sched.initialized && NURL_SCHED_STOPPING()) nurl__sched_stop();
    if (!nurl__sched.initialized) nurl__sched_start(worker_count);
    pthread_mutex_unlock(&nurl__sched_life);
}

/* A fiber asked for the stop, and cannot wait for its own worker: a thread
 * that waits for fibers does it. */
static void nurl__sched_finish_stop(void) {
    pthread_mutex_lock(&nurl__sched_life);
    if (nurl__sched.initialized && NURL_SCHED_STOPPING()) nurl__sched_stop();
    pthread_mutex_unlock(&nurl__sched_life);
}

/* Block until pending fibers reach zero, or the run of the runtime this was
 * called in is stopped (another may be on by the time this thread wakes).
 * Workers stay alive between calls; only runtime_shutdown exits them. */
void nurl_runtime_run(void) {
    if (nurl__tls_worker) nurl_panic("runtime_run called inside a fiber: it waits until every fiber has ended, the caller too");
    /* A fiber asked for the stop before this was called: finished here, and
     * nothing is started. The next spawn, or runtime_init, starts anew. */
    pthread_mutex_lock(&nurl__sched_life);
    int stopped = nurl__sched.initialized && NURL_SCHED_STOPPING();
    if (stopped) nurl__sched_stop();
    else if (!nurl__sched.initialized) nurl__sched_start(0);
    unsigned long long run = nurl__sched.run;
    pthread_mutex_unlock(&nurl__sched_life);
    if (stopped) return;
    pthread_mutex_lock(&nurl__sched.pending_lock);
    while (nurl__sched.pending > 0 && nurl__sched.run == run && !NURL_SCHED_STOPPING()) {
        pthread_cond_wait(&nurl__sched.pending_zero, &nurl__sched.pending_lock);
    }
    pthread_mutex_unlock(&nurl__sched.pending_lock);
    if (NURL_SCHED_STOPPING()) nurl__sched_finish_stop();
}

void nurl_runtime_shutdown(void) {
    if (nurl__tls_worker) { nurl__sched_signal_stop(); nurl__reactor_shutdown_signal(); return; }
    pthread_mutex_lock(&nurl__sched_life);
    if (nurl__sched.initialized) nurl__sched_stop();
    pthread_mutex_unlock(&nurl__sched_life);
}

#if defined(__APPLE__)
#  pragma clang diagnostic pop
#endif

#elif !(defined(__wasi__) && defined(__wasm_atomics__))
/* no fiber backend (wasm without threads, an ISA with no switch) — stubs */

long long nurl_fiber_spawn(void *fn, void *env) {
    (void)fn; (void)env; return 0;
}
long long nurl_fiber_spawn_owned(void *fn, void *env) {
    (void)fn; (void)env; return 0;
}
long long nurl_fiber_spawn_joinable(void *fn, void *env) {
    (void)fn; (void)env; return 0;
}
void      nurl_fiber_join(long long fiber) { (void)fiber; }
void      nurl_fiber_detach(long long fiber) { (void)fiber; }
void      nurl_fiber_yield(void) {}
long long nurl_fiber_current(void) { return 0; }
long long nurl_fiber_worker_id(void) { return -1; }
void      nurl_fiber_park_with_mutex(long long mutex_h) { (void)mutex_h; }
long long nurl_fiber_unpark(long long fiber) { (void)fiber; return 0; }
void      nurl_runtime_init(long long worker_count) { (void)worker_count; }
long long nurl_runtime_worker_count(void) { return 1; }
void      nurl_runtime_run(void) {}
void      nurl_runtime_shutdown(void) {}

#endif /* fiber platform guard */
#ifndef NURL_HAVE_FIBERS
/* No fiber migrates between threads here: a lock's holder is the thread. */
static int nurl__rw_in_fiber(void) { return 0; }
NURL_TLS_FN void **nurl__locals_home(void) { return &nurl__thread_locals; }
#endif

/* Bytes from the caller's frame down to the end of the stack it runs on: the
 * fiber's own, or the thread's. 0 where that cannot be told, which a caller
 * takes for none. What generated code is measured against before it recurses
 * (packages/nwasm). The thread's bounds are looked up once per thread. */
#if !defined(_WIN32) && !defined(__wasi__)
#if defined(__GLIBC__)
#  include <sys/resource.h>
#  include <sys/syscall.h>
#  include <sys/auxv.h>
extern void *__libc_stack_end;
#elif defined(__FreeBSD__) || defined(__DragonFly__)
#  include <pthread_np.h>
#endif
static __thread char *nurl__stack_lo, *nurl__stack_hi;

static void nurl__stack_bounds(char *sp) {
    char *lo = NULL, *hi = NULL;
#if defined(__GLIBC__)
    /* The first thread's stack grows to its limit, counted from its very top,
     * above the arguments and the environment: the program's file name is the
     * last string there. pthread_getattr_np below would say the same, but
     * reads /proc/self/maps for it. */
    const char *fn = (const char *)getauxval(AT_EXECFN);
    if (fn >= (char *)__libc_stack_end && sp <= (char *)__libc_stack_end
            && getpid() == (pid_t)syscall(SYS_gettid)) {
        struct rlimit rl;
        size_t max = 8u << 20, pg = (size_t)sysconf(_SC_PAGESIZE);
        if (getrlimit(RLIMIT_STACK, &rl) == 0 && rl.rlim_cur != RLIM_INFINITY) max = (size_t)rl.rlim_cur;
        hi = (char *)(((uintptr_t)fn + strlen(fn) + 1 + sizeof(void *) + pg - 1) & ~(uintptr_t)(pg - 1));
        lo = hi - max + pg;
    }
#endif
#if defined(__APPLE__)
    hi = (char *)pthread_get_stackaddr_np(pthread_self());
    lo = hi - pthread_get_stacksize_np(pthread_self());
#elif defined(__linux__) || defined(__FreeBSD__) || defined(__DragonFly__)
    if (!lo) {
        pthread_attr_t at;
        void *base = NULL;
        size_t size = 0;
#  if defined(__linux__)
        if (pthread_getattr_np(pthread_self(), &at) == 0) {
#  else
        if (pthread_attr_init(&at) == 0) {
            if (pthread_attr_get_np(pthread_self(), &at) != 0) memset(&at, 0, sizeof at);
#  endif
            if (pthread_attr_getstack(&at, &base, &size) == 0 && base) { lo = (char *)base; hi = lo + size; }
            pthread_attr_destroy(&at);
        }
    }
#endif
    nurl__stack_lo = lo;
    nurl__stack_hi = hi;
}

NURL_TLS_FN long long nurl_stack_left(void) {
    char *sp = (char *)__builtin_frame_address(0);
#ifdef NURL_HAVE_FIBERS
    NurlWorker *w = nurl__tls_worker;
    if (w && w->current) {
        char *lo = (char *)w->current->stack_lo;
        return sp > lo && sp <= lo + w->current->stack_usable ? sp - lo : 0;
    }
#endif
    if (!nurl__stack_hi) nurl__stack_bounds(sp);
    return sp > nurl__stack_lo && sp <= nurl__stack_hi ? sp - nurl__stack_lo : 0;
}
#else
long long nurl_stack_left(void) { return 0; }
#endif

/* ── §25  I/O reactor + timer wheel ─────────────────────────────── */
/*
 * Async wrappers on EAGAIN/EWOULDBLOCK call nurl_reactor_wait_*, which
 * registers (fd, events, deadline) → current fiber and parks. On
 * readiness (or deadline) the fiber is unparked and the entry dropped.
 * sleep_ms registers without an fd — just a deadline.
 *
 * Two backends. Linux, macOS, FreeBSD and Windows run the NETPOLLER
 * (NURL_NETPOLLER): the workers themselves drain the kernel's readiness
 * queue — epoll, kqueue, or the completion port ProcessSocketNotifications
 * feeds. The other POSIX hosts run one reactor THREAD over poll(2).
 * WASI falls through to the stub block.
 *
 * ABI: nurl_reactor_wait_read(fd, timeout_ms) → 1 ready / 0 timeout /
 * -1 not on a fiber. Same shape for _write. nurl_fiber_sleep_ms always
 * returns 0. */

long long nurl_reactor_wait_read(long long fd, long long timeout_ms);
long long nurl_reactor_wait_write(long long fd, long long timeout_ms);
/* Does this runtime multiplex everything onto the caller's thread?
 * Here: no. There is an operating system underneath and the fibers ride
 * real threads, so a thread that blocks blocks only itself. The
 * freestanding twin (unikernel/runtime_bare.c) answers 1, and
 * `std/time.nu`'s `sleep_ms` is the caller that needs to know: a plain
 * sleep in the main context is harmless here and stops the whole
 * machine there. */
long long nurl_runtime_is_cooperative(void) { return 0; }

long long nurl_fiber_sleep_ms(long long ms);

/* `sleep_ms`'s blocking path (std/time.nu), on a plain OS thread: nanosleep
 * for `ms` milliseconds, retried on EINTR with the remainder the kernel
 * wrote, until the time is slept (any other failure ends it; a count <= 0
 * sleeps not at all). Numbers in, a number out: the timespecs are this
 * frame's own, so the NURL side hands C no memory (nurl-cert: a foreign
 * function of numbers alone, an `assumed` row of B.summaryTable), where the
 * loop over `nanosleep` through two `inout Timespec`s made every caller of
 * it raw. The fiber and cooperative paths stay `sleep_ms`'s own. Always 0. */
long long nurl_sleep_blocking_ms(long long ms) {
    if (ms <= 0) return 0;
    struct timespec req, rem;
    req.tv_sec = (time_t)(ms / 1000);
    req.tv_nsec = (long)(ms % 1000) * 1000000L;
    while (nanosleep(&req, &rem) != 0) {
        if (errno != EINTR) break;
        req = rem;
    }
    return 0;
}

/* The reactor is built on the fiber primitives, so it lives or dies with
 * them — one macro, not a second copy of the platform condition. */
#ifdef NURL_HAVE_FIBERS
#ifndef _WIN32
#include <poll.h>
#include <fcntl.h>
#endif
#include <errno.h>

#if defined(NURL_NETPOLLER)
/* ── The netpoller (epoll; kqueue; Windows: a completion port) ───────
 *
 * There is no reactor THREAD on Linux, macOS, FreeBSD or Windows. The
 * old design ran a dedicated poll(2) thread: every I/O park cost a pipe
 * poke to the reactor, a full O(waiters) rebuild of the pollfd array, a
 * second walk to match revents, a global-queue push and a cond-var wake of
 * some worker — measured at ~4.5 futex calls, ~1.5 wake-pipe
 * reads/writes and 0.44 CPU MIGRATIONS per HTTP request, because the
 * woken fiber resumed on whichever worker won the global queue.
 *
 * Now an IDLE WORKER becomes the poller (the Go netpoller / tokio
 * driver shape): it takes the poll lease and blocks in epoll_wait
 * itself. A ready fiber is resumed DIRECTLY on that worker — no queue,
 * no second wake, same core, warm cache. Of the surplus, the oldest
 * few go to this worker's own queue and the rest to the global queue,
 * which recruits peers (nurl__np_hand_out); the lease itself stays
 * sticky — no replacement-poller wake when it is released, a peer that
 * goes idle takes it. Registrations are per-fd and PERSISTENT — one
 * EPOLL_CTL_ADD with EPOLLIN|EPOLLOUT|EPOLLET, never re-armed (see
 * nurl__np_slot) — so the per-event cost does not scale with the
 * number of parked connections; the wake pipe is an eventfd; deadlines
 * live in a min-heap.
 *
 * Waiters on one fd chain (a read fiber and a write fiber may park on
 * the same socket); an edge wakes the waiters whose direction it
 * carries, and a direction nobody waits on is banked in the slot's
 * ready bits for the next wait's fast path. A closed or
 * unpollable fd cannot deliver an epoll event (close silently drops
 * the registration), so every close/shutdown path that could strand a
 * parked waiter calls nurl__reactor_wake_if_started(), which sets a
 * rescan flag: the poller then probes every registered fd with a
 * zero-timeout poll(2) and wakes waiters the old full-rescan loop
 * would have woken (POLLNVAL/HUP included).
 *
 * ABI (unchanged): nurl_reactor_wait_read(fd, timeout_ms) → 1 ready /
 * 0 timeout / -1 not on a fiber; same for _write; sleep_ms parks on a
 * pure deadline. Entries are registered INACTIVE by the parking fiber
 * and armed by the worker loop AFTER swap-out completes
 * (nurl__reactor_activate), which closes the unpark-before-park
 * double-execution race exactly as before — with epoll the "arm" IS
 * the activation, so an event physically cannot fire early.
 *
 * MACOS, FREEBSD. The same design over kqueue: EVFILT_READ/EVFILT_WRITE
 * with EV_CLEAR are the edge trigger, a filter per direction added the
 * first time a wait asks for it; the wake is an EVFILT_USER event; a
 * close drops the fd's filters with whatever they had pending, as with
 * epoll. Before this both ran the poll(2) reactor thread, and an accept
 * on a loaded FreeBSD VM waited 4 070 dispatches for it (agora #137).
 *
 * WINDOWS. The same design over the kernel interface Windows has for it:
 * ProcessSocketNotifications (build 20348+: Windows 11, Server 2022)
 * posts socket readiness to an I/O completion port, and a registration
 * may be PERSISTENT and EDGE-triggered — EPOLLET with one registration
 * per socket lifetime. The idle poller blocks in
 * GetQueuedCompletionStatusEx; the wake is a posted completion packet.
 * Before this the Windows runtime ran the poll(2) reactor thread over
 * WSAPoll, and a ready socket waited until the OS gave that one thread a
 * time slice: under load an accept came 36 ms (CI) to 1 673 dispatches
 * (a 16-thread laptop with 16 CPU hogs) late, where a busy worker here
 * polls within 16 (agora #137). Four things differ from epoll:
 *   - a SOCKET is a kernel handle, a multiple of 4; its slot is
 *     byfd[SOCKET / 4] (nurl__np_slot);
 *   - closesocket drops the registration, but "already-queued
 *     notifications might still be delivered" and a handle value is
 *     reused, so a notification names its slot AND the slot's
 *     generation (nurl__np_key), which a close advances: a stale one is
 *     dropped, never matched to the socket that inherited the value;
 *   - an edge registration does not report a state that is already true
 *     (epoll's ADD does; measured: bytes already queued raise nothing),
 *     so a socket's first registration is followed by one zero-timeout
 *     probe that banks it (nurl__np_register_fd). Later edges are
 *     stricter than EPOLLET too — more bytes on top of unread ones raise
 *     none, a recv re-arms — which the waits' contract already covers:
 *     every one follows an EAGAIN;
 *   - Winsock reports a receive-side shutdown to nobody, so the slot
 *     keeps it (`shut`): a reader parked on it wakes, a later one does
 *     not park (nurl__reactor_read_shut);
 *   - a socket has at most one notification in the port, and an edge
 *     that comes while it waits there to be dequeued is DROPPED, not
 *     added to its event mask (measured on Windows 11; the Server 2025
 *     CI runner stalled the same way:
 *     a writer's OUT edge, raised while the IN notification its peer's
 *     bytes raised was queued, never arrived — its fiber slept on with
 *     an empty send buffer, AGORA-1235). So a dequeued notification
 *     vouches only for the directions it carries: the slot marks the
 *     others `blind`, and the socket itself is asked about a blind
 *     direction before a fiber parks on it, or at once when one already
 *     is (nurl__np_look_blind). A direction is blind only until the next
 *     notification carries it or a look answers for it; a reader woken
 *     by IN notifications, whose writes never fill the send buffer,
 *     never looks. */
#if defined(_WIN32)
/* A SOCKET, signed so that -1 (INVALID_SOCKET) is the pure-timer mark
 * the shared code tests with `fd >= 0`. */
typedef long long nurl_np_fd_t;
#elif defined(NURL_NP_KQUEUE)
#include <sys/event.h>
typedef int nurl_np_fd_t;
#else
#include <sys/epoll.h>
#include <sys/eventfd.h>
typedef int nurl_np_fd_t;
#endif

typedef struct NurlReactorWait {
    nurl_np_fd_t            fd;          /* -1 = pure timer */
    short                   events;      /* POLLIN | POLLOUT */
    long long               deadline_ms; /* absolute; -1 = none */
    NurlFiber              *fiber;
    int                     result;      /* 1 ready, 0 timeout */
    struct NurlReactorWait *fd_next;     /* same-fd waiter chain */
    int                     heap_idx;    /* -1 = not in timer heap */
    struct NurlReactorWait *free_next;
    struct NurlReactorWait *wake_next;   /* transient wake batch */
    /* A nurl_fiber_park_io_with_mutex_ms park: the fiber's timed_park
     * points here until a wake, the deadline or (fd >= 0) the fd's
     * readiness claims it. park_state: 0 registered, not yet activated;
     * 1 activated (in the heap when it has a deadline, on its fd's chain
     * when it has one); 2 woken before its activation — the activation
     * then wakes it at once. Lock held for all. */
    int                     mutex_park;
    int                     park_state;
    /* An accept's wait: the fiber runs as soon as it is polled ready
     * (Admission, under "Service order"). */
    int                     admit;
} NurlReactorWait;

/* Per-fd netpoller slot. `ready` accumulates edge-triggered readiness
 * (POLLIN/POLLOUT spelling) that arrived while no waiter was parked —
 * the fast path consumes it and skips the park entirely. Registration
 * is PERSISTENT: one EPOLL_CTL_ADD with EPOLLIN|EPOLLOUT|EPOLLET on
 * the first wait ever, zero epoll_ctl per park afterwards (the oneshot
 * re-arm was measured at ~1 syscall per HTTP request). The
 * edge-triggered contract is safe here because every stdlib wait runs
 * only after the fd answered EAGAIN — the buffer is empty/full at park
 * time, so the next readiness transition is a fresh edge. */
typedef struct NurlNpFd {
    unsigned         ready;       /* POLLIN|POLLOUT edges not yet consumed */
    int              registered;  /* fd is in the epoll set / registered */
    int              shared;      /* fibers have waited here to accept, two at once */
    NurlReactorWait *chain;       /* parked waiters */
#if defined(_WIN32)
    unsigned         gen;         /* advanced by each close (nurl__np_key) */
    unsigned char    shut;        /* read side shut: reads never park */
    /* Directions (NURL_SN_EVENT_IN / _OUT) whose edge the last
     * notification may have swallowed: looked at before a wait for one
     * parks (nurl__np_look_blind). Fits the padding after `gen`. */
    unsigned char    blind;
#endif
} NurlNpFd;

#if defined(_WIN32)
/* ProcessSocketNotifications' ABI (winsock2.h, build 20348+), spelled out
 * here: older SDK headers do not declare it, and it is looked up at run
 * time (nurl__np_init_once_impl) so that a program that never waits on a
 * socket still starts on a Windows without it. */
typedef struct {
    SOCKET   socket;
    PVOID    completionKey;
    UINT16   eventFilter;
    UINT8    operation;
    UINT8    triggerFlags;
    DWORD    registrationResult;
} nurl__sock_notify_reg;
#define NURL_SN_EVENT_IN       0x01
#define NURL_SN_EVENT_OUT      0x02
#define NURL_SN_EVENT_HANGUP   0x04
#define NURL_SN_EVENT_ERR      0x40
#define NURL_SN_OP_ENABLE      0x01
#define NURL_SN_TRIGGER_PERSISTENT 0x02
#define NURL_SN_TRIGGER_EDGE   0x08
typedef DWORD (WSAAPI *nurl__psn_fn)(HANDLE, UINT32, nurl__sock_notify_reg *,
                                     UINT32, ULONG, OVERLAPPED_ENTRY *, UINT32 *);
/* The wake packet's completion key; no slot's key (nurl__np_key) is it. */
#define NURL_NP_KEY_WAKE (~(ULONG_PTR)0)
#endif

static struct {
#if defined(_WIN32)
    HANDLE            iocp;          /* the readiness queue */
    nurl__psn_fn      psn;           /* ProcessSocketNotifications */
    int               poked;         /* __atomic_*: a wake packet is queued */
#elif defined(NURL_NP_KQUEUE)
    int               kq;            /* kqueue; the wake is its EVFILT_USER 0 */
#else
    int               ep;            /* epoll instance */
    int               evfd;          /* wake eventfd (in the epoll set) */
#endif
    pthread_mutex_t   lock;          /* slots, heap, freelist, rescan */
    NurlNpFd         *byfd;          /* fd → slot */
    int               byfd_cap;
    NurlReactorWait **heap;          /* min-heap on deadline_ms */
    int               heap_len, heap_cap;
    NurlReactorWait  *freelist;
    int               rescan;        /* probe all fds on next pass */
    int               started;       /* __atomic_*: set with the queue and lock in place */
    int               shutdown;      /* __atomic_*: a poller does not block any more */
    int               lease;         /* __atomic_*: one poller at a time */
    int               sleeping;      /* __atomic_*: poller blocked in the queue */
    long long         sleep_deadline;/* __atomic_*: its timeout target; -1 inf */
#if defined(_WIN32)
} nurl__np = { .iocp = NULL, .lock = PTHREAD_MUTEX_INITIALIZER };
#elif defined(NURL_NP_KQUEUE)
} nurl__np = { .kq = -1, .lock = PTHREAD_MUTEX_INITIALIZER };
#else
} nurl__np = { .ep = -1, .evfd = -1, .lock = PTHREAD_MUTEX_INITIALIZER };
#endif
/* Held while the poller's queue is opened, closed or woken: a thread outside
 * the runtime may do the first or the last while a stop closes it. (Taken
 * under `lock`, never the other way round. An eventfd is never closed, and
 * its wake needs none.) */
static pthread_mutex_t nurl__np_life = PTHREAD_MUTEX_INITIALIZER;
#define NURL_NP_STARTED()  __atomic_load_n(&nurl__np.started, __ATOMIC_ACQUIRE)
#define NURL_NP_STOPPING() __atomic_load_n(&nurl__np.shutdown, __ATOMIC_RELAXED)

static long long nurl__now_ms_internal(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (long long)ts.tv_sec * 1000LL + (long long)(ts.tv_nsec / 1000000L);
}

#if defined(_WIN32)
/* One wake packet at a time, as eventfd's counter coalesces pokes: a
 * completion packet per poke would queue one for every wake_one while the
 * poller sleeps. The poller clears `poked` as it dequeues the packet, and
 * re-checks the run queues after every pass, so a poke coalesced into the
 * queued packet is never lost. */
static void nurl__np_poke(void) {
    pthread_mutex_lock(&nurl__np_life);
    if (nurl__np.iocp && !__atomic_exchange_n(&nurl__np.poked, 1, __ATOMIC_ACQ_REL) &&
        !PostQueuedCompletionStatus(nurl__np.iocp, 0, NURL_NP_KEY_WAKE, NULL))
        __atomic_store_n(&nurl__np.poked, 0, __ATOMIC_RELEASE);
    pthread_mutex_unlock(&nurl__np_life);
}
#elif defined(NURL_NP_KQUEUE)
/* EVFILT_USER with EV_CLEAR: triggers coalesce until the poller takes
 * the event, as eventfd's counter does. */
static void nurl__np_poke(void) {
    struct kevent ev;
    EV_SET(&ev, 0, EVFILT_USER, 0, NOTE_TRIGGER, 0, NULL);
    pthread_mutex_lock(&nurl__np_life);
    if (nurl__np.kq >= 0) (void)kevent(nurl__np.kq, &ev, 1, NULL, 0, NULL);
    pthread_mutex_unlock(&nurl__np_life);
}
#else
static void nurl__np_poke(void) {
    if (nurl__np.evfd >= 0) {
        unsigned long long one = 1;
        ssize_t r = write(nurl__np.evfd, &one, sizeof one);  /* raw: does not block */
        (void)r;
    }
}
#endif

/* After queueing work: the poller sleeps through it unless poked. The
 * fence orders the queue's store before this load of `sleeping`, as the
 * poller's fence orders its store of `sleeping` before its look at the
 * queues (nurl__np_poll_at, agora #538). */
static void nurl__np_poke_if_sleeping(void) {
    __atomic_thread_fence(__ATOMIC_SEQ_CST);
    if (NURL_NP_STARTED() &&
        __atomic_load_n(&nurl__np.sleeping, __ATOMIC_RELAXED))
        nurl__np_poke();
}

#if defined(_WIN32)
static void nurl__np_open(void) {
    if (!nurl__net_wsa_init()) return;
    /* A wake packet still queued when the runtime was stopped went with
     * its port: left "poked", no wake reached a port opened after it. */
    __atomic_store_n(&nurl__np.poked, 0, __ATOMIC_RELEASE);
    /* No concurrency cap: the lease lets one worker at a time dequeue, and
     * a cap at the CPU count would hold that one back whenever more
     * workers than CPUs (runtime_init N) were running. */
    nurl__np.iocp = CreateIoCompletionPort(INVALID_HANDLE_VALUE, NULL, 0, 0x7fffffff);
    if (!nurl__np.iocp) return;
    /* Absent before build 20348; only a socket wait needs it (timers and
     * mutex parks run without), and that wait says so (nurl__reactor_wait_k). */
    HMODULE ws2 = GetModuleHandleA("ws2_32.dll");
    if (ws2) nurl__np.psn = (nurl__psn_fn)(void (*)(void))GetProcAddress(ws2, "ProcessSocketNotifications");
    __atomic_store_n(&nurl__np.started, 1, __ATOMIC_RELEASE);
}
#elif defined(NURL_NP_KQUEUE)
static void nurl__np_open(void) {
    nurl__np.kq = kqueue();
    if (nurl__np.kq < 0) return;
    fcntl(nurl__np.kq, F_SETFD, FD_CLOEXEC);
    struct kevent ev;
    EV_SET(&ev, 0, EVFILT_USER, EV_ADD | EV_CLEAR, 0, 0, NULL);
    if (kevent(nurl__np.kq, &ev, 1, NULL, 0, NULL) == 0) {
        __atomic_store_n(&nurl__np.started, 1, __ATOMIC_RELEASE);
        return;
    }
    /* (not started: the next wait tries again, with a kqueue of its own) */
    close(nurl__np.kq);
    nurl__np.kq = -1;
}
#else
static void nurl__np_open(void) {
    nurl__np.ep   = epoll_create1(EPOLL_CLOEXEC);
    if (nurl__np.evfd < 0) nurl__np.evfd = eventfd(0, EFD_CLOEXEC | EFD_NONBLOCK);
    if (nurl__np.ep >= 0 && nurl__np.evfd >= 0) {
        struct epoll_event ev;
        ev.events = EPOLLIN;
        ev.data.fd = nurl__np.evfd;
        if (epoll_ctl(nurl__np.ep, EPOLL_CTL_ADD, nurl__np.evfd, &ev) == 0) {
            __atomic_store_n(&nurl__np.started, 1, __ATOMIC_RELEASE);
            return;
        }
    }
    /* (not started: the next wait tries again, with an epoll set of its own;
     * the eventfd is kept, as it is over a stop) */
    if (nurl__np.ep >= 0) close(nurl__np.ep);
    nurl__np.ep = -1;
}
#endif

/* Open, by whichever fiber waits first; again after the runtime was
 * stopped (nurl__reactor_cleanup) and started anew. */
static void nurl__np_start_if_needed(void) {
    if (__builtin_expect(NURL_NP_STARTED(), 1)) return;
    pthread_mutex_lock(&nurl__np_life);
    if (!NURL_NP_STARTED()) nurl__np_open();
    pthread_mutex_unlock(&nurl__np_life);
}

/* ── timer heap (lock held) ── */
static void nurl__np_heap_place(NurlReactorWait *w, int i) {
    nurl__np.heap[i] = w;
    w->heap_idx = i;
}

static void nurl__np_heap_up(int i) {
    while (i > 0) {
        int p = (i - 1) / 2;
        if (nurl__np.heap[p]->deadline_ms <= nurl__np.heap[i]->deadline_ms) break;
        NurlReactorWait *t = nurl__np.heap[p];
        nurl__np_heap_place(nurl__np.heap[i], p);
        nurl__np_heap_place(t, i);
        i = p;
    }
}

static void nurl__np_heap_down(int i) {
    for (;;) {
        int l = 2 * i + 1, r = l + 1, m = i;
        if (l < nurl__np.heap_len &&
            nurl__np.heap[l]->deadline_ms < nurl__np.heap[m]->deadline_ms) m = l;
        if (r < nurl__np.heap_len &&
            nurl__np.heap[r]->deadline_ms < nurl__np.heap[m]->deadline_ms) m = r;
        if (m == i) break;
        NurlReactorWait *t = nurl__np.heap[m];
        nurl__np_heap_place(nurl__np.heap[i], m);
        nurl__np_heap_place(t, i);
        i = m;
    }
}

static void nurl__np_heap_push(NurlReactorWait *w) {
    if (nurl__np.heap_len == nurl__np.heap_cap) {
        int nc = nurl__np.heap_cap ? nurl__np.heap_cap * 2 : 64;
        NurlReactorWait **nh =
            (NurlReactorWait**)realloc(nurl__np.heap, (size_t)nc * sizeof *nh);
        if (!nh) return;    /* deadline lost; wait becomes fd-only */
        nurl__np.heap = nh;
        nurl__np.heap_cap = nc;
    }
    nurl__np_heap_place(w, nurl__np.heap_len++);
    nurl__np_heap_up(w->heap_idx);
}

static void nurl__np_heap_remove(NurlReactorWait *w) {
    int i = w->heap_idx;
    if (i < 0) return;
    w->heap_idx = -1;
    int last = --nurl__np.heap_len;
    if (i == last) return;
    nurl__np_heap_place(nurl__np.heap[last], i);
    nurl__np_heap_down(i);
    nurl__np_heap_up(i);
}

/* ── fd slots (lock held) ── */
#if defined(_WIN32)
/* Does `fd` name a socket? A number that does not (agora #133) earns no
 * slot, and its waiter wakes at once, as poll(2) answers POLLNVAL. */
static int nurl__win_is_socket(nurl_np_fd_t fd) {
    int type = 0;
    int len = (int)sizeof type;
    return getsockopt((SOCKET)fd, SOL_SOCKET, SO_TYPE, (char *)&type, &len) == 0;
}

/* The fd slot `ix` serves, and a notification's key for it: the index
 * and the slot's generation, so a notification queued before a close
 * never reaches the socket that reuses the handle value. */
static nurl_np_fd_t nurl__np_fd_of(int ix) { return (nurl_np_fd_t)ix << 2; }
static ULONG_PTR nurl__np_key(int ix, unsigned gen) {
    return ((ULONG_PTR)gen << 32) | (ULONG_PTR)(unsigned)ix;
}
#else
static nurl_np_fd_t nurl__np_fd_of(int ix) { return ix; }
#endif

static NurlNpFd *nurl__np_slot(nurl_np_fd_t fd, int grow) {
    if (fd < 0) return NULL;
#if defined(_WIN32)
    /* A SOCKET is a kernel handle, a multiple of 4: byfd[fd / 4]. */
    if ((fd & 3) != 0 || fd / 4 > INT_MAX - 64) return NULL;
    int ix = (int)(fd >> 2);
#else
    int ix = fd;
#endif
    if (ix >= nurl__np.byfd_cap) {
        if (!grow) return NULL;
        /* Only an open descriptor earns a slot (agora #133): the table is
         * indexed by fd, and a number that names nothing — a handle passed
         * where its fd belonged — grew it to that number, gigabytes for one
         * wait. The caller answers an unpollable fd "ready" either way. */
#if defined(_WIN32)
        if (!nurl__win_is_socket(fd)) return NULL;
#else
        if (fcntl(fd, F_GETFD) < 0) return NULL;
#endif
        int nc = nurl__np.byfd_cap * 2;
        if (nc < ix + 64) nc = ix + 64;
        NurlNpFd *nb =
            (NurlNpFd*)realloc(nurl__np.byfd, (size_t)nc * sizeof *nb);
        if (!nb) return NULL;
        memset(nb + nurl__np.byfd_cap, 0,
               (size_t)(nc - nurl__np.byfd_cap) * sizeof *nb);
        nurl__np.byfd = nb;
        nurl__np.byfd_cap = nc;
    }
    return &nurl__np.byfd[ix];
}

/* poll(2)/WSAPoll revents in the slots' POLLIN/POLLOUT spelling: ERR and
 * HUP are both directions — the waiter's own read or write says what. */
static unsigned nurl__np_bits(unsigned revents) {
    unsigned pr = 0;
    if (revents & (POLLIN  | POLLERR | POLLHUP | POLLNVAL)) pr |= POLLIN;
    if (revents & (POLLOUT | POLLERR | POLLHUP | POLLNVAL)) pr |= POLLOUT;
    return pr;
}

/* Readiness a wait for `events` finds already there (lock held): edges
 * banked while nobody waited, which it consumes — and on Windows a shut
 * read side, which stays (it is the socket's state, not an edge). */
static int nurl__np_take_ready(NurlNpFd *s, short events) {
    if (s->ready & (unsigned)events) {
        s->ready &= (unsigned)~events;
        return 1;
    }
#if defined(_WIN32)
    if (s->shut && (events & POLLIN)) return 1;
#endif
    return 0;
}

#if defined(_WIN32)
/* A wait's events (POLLIN/POLLOUT) as notification directions. */
static unsigned nurl__np_dirs(unsigned events) {
    return ((events & POLLIN) ? NURL_SN_EVENT_IN : 0) |
           ((events & POLLOUT) ? NURL_SN_EVENT_OUT : 0);
}

/* Directions `dirs` of slot `s` that no notification vouches for
 * (`blind`, see "WINDOWS" above): ask the socket, now. Returns what is
 * ready, in the slots' POLLIN/POLLOUT spelling, for the caller to deliver
 * to a fiber parked on it or bank for one about to park. Each direction
 * asked about stops being blind: from here on a change raises a
 * notification of its own, or, swallowed by one queued meanwhile, makes
 * that one's dequeue mark it again. A socket the call cannot ask any
 * more (closed under the waiter) answers ready, as the rescan does.
 * Lock held. */
static unsigned nurl__np_look_blind(NurlNpFd *s, unsigned dirs) {
    dirs &= s->blind;
    if (!dirs) return 0;
    s->blind &= (unsigned char)~dirs;
    nurl_pollfd_t p;
    p.fd = (SOCKET)nurl__np_fd_of((int)(s - nurl__np.byfd));
    p.events = (short)(((dirs & NURL_SN_EVENT_IN) ? POLLIN : 0) |
                       ((dirs & NURL_SN_EVENT_OUT) ? POLLOUT : 0));
    p.revents = 0;
    int pr = nurl__poll(&p, 1, 0);
    if (pr < 0) p.revents = POLLNVAL;
    else if (pr == 0) return 0;
    return nurl__np_bits((unsigned)p.revents) & (unsigned)p.events;
}

/* nurl__np_take_ready for a wait about to park, once its blind
 * directions are asked about: 1 ready, no park. Lock held. */
static int nurl__np_take_looked(NurlNpFd *s, short events) {
    s->ready |= nurl__np_look_blind(s, nurl__np_dirs((unsigned)events));
    return nurl__np_take_ready(s, events);
}
#endif

static void nurl__np_chain_remove(NurlReactorWait *w) {
    NurlNpFd *s = nurl__np_slot(w->fd, 0);
    if (!s) return;
    NurlReactorWait **pp = &s->chain;
    while (*pp && *pp != w) pp = &(*pp)->fd_next;
    if (*pp) *pp = w->fd_next;
    w->fd_next = NULL;
}

/* An entry taken off its fd's chain to be woken (ready, closed, shut):
 * a wakeable park is claimed, so a later nurl_fiber_wake finds nothing
 * and leaves the fiber alone. Lock held. */
static void nurl__np_claim(NurlReactorWait *w) {
    if (w->mutex_park && w->fiber) w->fiber->timed_park = NULL;
}

/* Persistent edge-triggered registration: once per fd lifetime.
 * 0 on success; -1 when the fd cannot be polled (closed, or a plain
 * file) — the caller wakes the waiter instead, the answer poll(2)
 * gave for the same fds (POLLNVAL / always-ready). */
#if defined(_WIN32)
static int nurl__np_register_fd(NurlNpFd *s, nurl_np_fd_t fd, short events) {
    (void)events;
    if (s->registered) return 0;
    if (!nurl__np.psn) return -1;   /* the wait panicked first (wait_k) */
    int ix = (int)(s - nurl__np.byfd);
    nurl__sock_notify_reg r;
    memset(&r, 0, sizeof r);
    r.socket = (SOCKET)fd;
    r.completionKey = (PVOID)nurl__np_key(ix, s->gen);
    r.eventFilter = NURL_SN_EVENT_IN | NURL_SN_EVENT_OUT | NURL_SN_EVENT_HANGUP;
    r.operation = NURL_SN_OP_ENABLE;
    r.triggerFlags = NURL_SN_TRIGGER_PERSISTENT | NURL_SN_TRIGGER_EDGE;
    if (nurl__np.psn(nurl__np.iocp, 1, &r, 0, 0, NULL, NULL) != ERROR_SUCCESS ||
        r.registrationResult != ERROR_SUCCESS)
        return -1;
    s->registered = 1;
    /* An edge registration reports nothing that is already true, and the
     * caller's EAGAIN came before it: a byte or a connection that arrived
     * in between would raise no edge, ever. One probe banks it. */
    nurl_pollfd_t p;
    p.fd = (SOCKET)fd;
    p.events = POLLIN | POLLOUT;
    p.revents = 0;
    if (nurl__poll(&p, 1, 0) > 0) s->ready |= nurl__np_bits((unsigned)p.revents);
    return 0;
}
#elif defined(NURL_NP_KQUEUE)
/* A filter per direction, added the first time a wait asks for that
 * direction (`registered` holds POLLIN/POLLOUT bits): the read end of a
 * pipe never gets an EVFILT_WRITE it could refuse. EV_CLEAR is the edge
 * trigger; a filter added while its condition holds reports it at once,
 * as epoll's ADD does. */
static int nurl__np_register_fd(NurlNpFd *s, nurl_np_fd_t fd, short events) {
    struct kevent ch[2];
    int n = 0;
    if ((events & POLLIN) && !(s->registered & POLLIN))
        EV_SET(&ch[n++], fd, EVFILT_READ, EV_ADD | EV_CLEAR, 0, 0, NULL);
    if ((events & POLLOUT) && !(s->registered & POLLOUT))
        EV_SET(&ch[n++], fd, EVFILT_WRITE, EV_ADD | EV_CLEAR, 0, 0, NULL);
    if (n == 0) return 0;
    if (kevent(nurl__np.kq, ch, n, NULL, 0, NULL) != 0) return -1;
    s->registered |= events & (POLLIN | POLLOUT);
    return 0;
}
#else
static int nurl__np_register_fd(NurlNpFd *s, nurl_np_fd_t fd, short events) {
    (void)events;
    if (s->registered) return 0;
    struct epoll_event ev;
    ev.events = EPOLLIN | EPOLLOUT | EPOLLET;
    ev.data.fd = fd;
    if (epoll_ctl(nurl__np.ep, EPOLL_CTL_ADD, fd, &ev) != 0 &&
        errno != EEXIST)
        return -1;
    s->registered = 1;
    return 0;
}
#endif

/* Readiness `pr` (POLLIN/POLLOUT spelling) arrived on slot `s` (lock
 * held). A parked waiter for a direction consumes that edge; a
 * direction nobody waits on is banked in the ready bits for the fast
 * path (the next wait returns without parking). Of the fibers that wait to
 * accept one is woken, all of them when `gone`: the socket is in error or
 * at its end (Admission, under "Service order"). */
static NurlReactorWait *nurl__np_deliver_locked(NurlNpFd *s, unsigned pr, int gone,
                                                NurlReactorWait *batch) {
    unsigned unclaimed = pr;
    int admitted = 0;
    NurlReactorWait **pp = &s->chain;
    while (*pp) {
        NurlReactorWait *wt = *pp;
        if ((wt->events & pr) && !(wt->admit && admitted && !gone)) {
            admitted |= wt->admit;
            unclaimed &= (unsigned)~wt->events;
            *pp = wt->fd_next;
            wt->fd_next = NULL;
            nurl__np_heap_remove(wt);
            nurl__np_claim(wt);
            wt->result = 1;
            wt->wake_next = batch;
            batch = wt;
        } else {
            pp = &wt->fd_next;
        }
    }
    s->ready |= unclaimed;
    return batch;
}

/* Move expired timers onto the wake batch (lock held). */
static NurlReactorWait *nurl__np_expire_locked(long long now,
                                               NurlReactorWait *batch) {
    while (nurl__np.heap_len > 0 &&
           nurl__np.heap[0]->deadline_ms <= now) {
        NurlReactorWait *w = nurl__np.heap[0];
        nurl__np_heap_remove(w);
        if (w->fd >= 0) nurl__np_chain_remove(w);
        /* A timed mutex park is the deadline's now: a later wake finds
         * nothing to claim and leaves the fiber alone. */
        if (w->mutex_park && w->fiber) w->fiber->timed_park = NULL;
        w->result = 0;
        w->wake_next = batch;
        batch = w;
    }
    return batch;
}

/* Zero-timeout probe of every registered fd — the close/shutdown
 * rescue path (lock held). poll(2) still answers for an fd epoll has
 * silently dropped: POLLNVAL, and ERR/HUP wake everything. (WSAPoll
 * fails the call for a handle that is no socket any more: POLLNVAL.) */
static NurlReactorWait *nurl__np_probe_all_locked(NurlReactorWait *batch) {
    for (int ix = 0; ix < nurl__np.byfd_cap; ix++) {
        NurlReactorWait *head = nurl__np.byfd[ix].chain;
        if (!head) continue;
        nurl_pollfd_t p;
        p.fd = (nurl_sockfd_t)nurl__np_fd_of(ix);
        p.events = 0;
        for (NurlReactorWait *w = head; w; w = w->fd_next) p.events |= w->events;
        p.revents = 0;
        int pr = nurl__poll(&p, 1, 0);
#if defined(_WIN32)
        if (pr < 0) { p.revents = POLLNVAL; pr = 1; }
#endif
        if (pr <= 0) continue;
        NurlReactorWait **pp = &nurl__np.byfd[ix].chain;
        while (*pp) {
            NurlReactorWait *w = *pp;
            if (p.revents & (w->events | POLLERR | POLLHUP | POLLNVAL)) {
                *pp = w->fd_next;
                w->fd_next = NULL;
                nurl__np_heap_remove(w);
                nurl__np_claim(w);
                w->result = 1;
                w->wake_next = batch;
                batch = w;
            } else {
                pp = &w->fd_next;
            }
        }
    }
    return batch;
}

#define NURL_NP_LOCAL_SHARE 8

/* `f` runs next on worker `w`: the head of w's own queue, stamped the
 * oldest, so nothing queued before it goes first (Admission, under
 * "Service order"). */
static void nurl__np_run_next(NurlWorker *w, NurlFiber *f) {
    f->rseq = NURL_RSEQ_ADMIT;
    pthread_mutex_lock(&w->rq_lock);
    f->next = w->rq_head;
    w->rq_head = f;
    if (!w->rq_tail) w->rq_tail = f;
    __atomic_fetch_add(&w->rq_len, 1, __ATOMIC_RELAXED);
    pthread_mutex_unlock(&w->rq_lock);
}

/* Recycle a consumed wake batch onto the freelist and hand the fibers
 * out. On an idle worker the FIRST fiber is returned to run right now;
 * the next NP_LOCAL_SHARE (oldest first) go to this worker's OWN local
 * queue; anything beyond that is appended to the GLOBAL queue as one
 * pre-linked chain, in event order, with wakes batched under a single
 * idle_lock acquisition (wake_n). On a busy worker nothing runs at
 * once: all of them join the queues' tails.
 *
 * Both extremes of this split were measured and lost:
 *   - Everything to the global queue, one wake apiece (the first cut):
 *     a stampede — global-lock convoy, one futex per fiber, a core
 *     migration per moved connection; c=50 throughput -15%.
 *   - Everything to the poller's local queue, one wake total (the
 *     second cut): great throughput, terrible tail — under saturation
 *     stealing never fires (it needs an empty thief queue), so a
 *     100-event burst drained at ONE core's speed and the batch tail
 *     waited multiple ms (measured directly as the c=200 p99).
 * The split keeps the small-batch case (c<=50: surplus rarely exceeds
 * the share) entirely on the polling core — warm cache, no wake chain
 * — while an overload burst spills into the pool-wide FIFO that every
 * worker drains fairly (nurl__rq_take_global_batch), which is what
 * bounds the tail. Called WITHOUT the lock. */
static NurlFiber *nurl__np_hand_out(NurlWorker *w, NurlReactorWait *batch) {
    NurlFiber *direct = NULL;
    NurlFiber *admit = NULL;
    NurlReactorWait *recycle = NULL;
    NurlFiber *chain_head = NULL, *chain_tail = NULL;
    int surplus = 0;
    while (batch) {
        NurlReactorWait *next = batch->wake_next;
        NurlFiber *f = batch->fiber;
        int r = batch->result;
        int adm = batch->admit;
        batch->fiber = NULL;
        batch->wake_next = NULL;
        batch->admit = 0;
        batch->free_next = recycle;
        recycle = batch;
        if (f && adm && !admit) {
            /* An accept runs now, ahead of everything (Admission): one,
             * and those of other listeners behind it. */
            f->last_park_result = r;
            f->state = NF_RUNNABLE;
            admit = f;
        } else if (f) {
            f->last_park_result = r;
            f->state = NF_RUNNABLE;
            f->next = chain_head;          /* batch list is newest-first;   */
            chain_head = f;                /* prepend restores event order  */
            if (!chain_tail) chain_tail = f;
            surplus++;
        }
        batch = next;
    }
    /* The oldest woken fiber runs at once only on a worker with nothing
     * queued, locally or globally: then it IS the oldest runnable fiber.
     * A worker polling between dispatches (the cadence poll) has older
     * fibers waiting, and running the polled one first put fresh I/O
     * ahead of all of them (see "Service order"); there every woken
     * fiber joins the tail. */
    if (chain_head &&
        __atomic_load_n(&w->rq_len, __ATOMIC_RELAXED) == 0 &&
        __atomic_load_n(&nurl__sched.global_head_rseq, __ATOMIC_RELAXED) == 0) {
        direct = chain_head;
        chain_head = direct->next;
        direct->next = NULL;
        if (!chain_head) chain_tail = NULL;
        surplus--;
    }
    /* Split the ordered surplus: the OLDEST few stay on this worker's
     * local queue (warm cache, no wake needed; on an idle worker they
     * run next), the rest
     * go to the global FIFO in one chunk. Small batches — the c<=50
     * case — never leave the polling core; an overload batch is bounded
     * to NP_LOCAL_SHARE locally so no fiber ever sits behind a hundred
     * others in one worker's private queue (that queue drains at one
     * core's speed — measured as the p99 tail). */
    int kept = 0;
    while (chain_head && kept < NURL_NP_LOCAL_SHARE) {
        NurlFiber *f = chain_head;
        chain_head = f->next;
        f->next = NULL;
        nurl__rq_push_local(w, f);
        kept++;
    }
    int spilled = surplus - kept;
    if (chain_head) nurl__rq_push_global_chain(chain_head, chain_tail, spilled);
    if (recycle) {
        NurlReactorWait *tail = recycle;
        while (tail->free_next) tail = tail->free_next;
        pthread_mutex_lock(&nurl__np.lock);
        tail->free_next = nurl__np.freelist;
        nurl__np.freelist = recycle;
        pthread_mutex_unlock(&nurl__np.lock);
    }
    /* A peer is worth waking for kept fibers only when it can steal
     * some: stealing takes half of a queue of two or more. One kept
     * fiber runs here right after `direct` — the poller role stays on
     * this core (no replacement-poller wake, see the lease release) —
     * and waking a peer for it was a futex wake, a futex wait and two
     * context switches per request at c=10 for a peer that found
     * nothing and went back to sleep. */
    if (spilled > 0)      nurl__wake_n(spilled);
    else if (kept >= 2)   nurl__wake_one();
    if (admit) {
        /* The fiber an idle worker would have run first is the oldest
         * woken: it goes at the head of this worker's queue, to run
         * right after the accept. */
        if (direct) nurl__np_run_next(w, direct);
        return admit;
    }
    return direct;
}

/* One poller pass: take the lease, block in epoll_wait until an event,
 * a deadline or a poke, wake what completed. Returns a fiber to run
 * directly (NULL when the pass was pure bookkeeping); *held reports
 * whether the lease was ours — a caller that never held it parks on
 * idle_cv instead. */
static NurlFiber *nurl__np_poll_at(NurlWorker *w, int *held, int block) {
    *held = 0;
    if (!NURL_NP_STARTED() || NURL_NP_STOPPING() || NURL_SCHED_STOPPING())
        return NULL;
    int expect = 0;
    if (!__atomic_compare_exchange_n(&nurl__np.lease, &expect, 1, 0,
                                     __ATOMIC_ACQUIRE, __ATOMIC_RELAXED))
        return NULL;
    *held = 1;

    NurlReactorWait *batch = NULL;
    pthread_mutex_lock(&nurl__np.lock);
    long long now = nurl__now_ms_internal();
    batch = nurl__np_expire_locked(now, batch);
    long long next = (nurl__np.heap_len > 0)
                   ? nurl__np.heap[0]->deadline_ms : -1;
    /* About to sleep: say so, and until when, under the lock a timer is
     * pushed under. An activation then either came first (its deadline is
     * `next`) or sees this poller asleep with this deadline and pokes it
     * (nurl__reactor_activate). Said after the unlock, a timer pushed in
     * between found the poller awake, poked nobody, and the poller slept
     * in epoll_wait(-1) past it for good (agora #538). */
    if (block && !batch) {
        __atomic_store_n(&nurl__np.sleep_deadline, next, __ATOMIC_SEQ_CST);
        __atomic_store_n(&nurl__np.sleeping, 1, __ATOMIC_SEQ_CST);
    }
    pthread_mutex_unlock(&nurl__np.lock);

    if (!batch) {
        int timeout = -1;
        if (next >= 0) {
            long long d = next - now;
            if (d < 0) d = 0;
            if (d > 3600000LL) d = 3600000LL;
            timeout = (int)d;
        }
        if (!block) timeout = 0;   /* opportunistic pass — never sleep */
#if defined(_WIN32)
        OVERLAPPED_ENTRY evs[128];
        ULONG n = 0;
#elif defined(NURL_NP_KQUEUE)
        struct kevent evs[128];
        int n = 0;
#else
        struct epoll_event evs[128];
        int n = 0;
#endif
        /* Work queued after this worker last looked, by a waker that
         * found the poller not asleep yet (nurl__np_poke_if_sleeping):
         * run it rather than sleep. The waker stores the queue, then
         * reads `sleeping`; this stored `sleeping`, then reads the queues,
         * each behind a full fence, so one of the two sees the other. */
        if (block) {
            __atomic_thread_fence(__ATOMIC_SEQ_CST);
            if (__atomic_load_n(&nurl__sched.global_len, __ATOMIC_RELAXED) > 0 ||
                __atomic_load_n(&w->rq_len, __ATOMIC_RELAXED) > 0)
                timeout = 0;
        }
        if (!NURL_NP_STOPPING() && !NURL_SCHED_STOPPING()) {
#if defined(_WIN32)
            if (!GetQueuedCompletionStatusEx(nurl__np.iocp, evs, 128, &n,
                                             timeout < 0 ? INFINITE : (DWORD)timeout,
                                             FALSE))
                n = 0;
#elif defined(NURL_NP_KQUEUE)
            struct timespec ts;
            ts.tv_sec = timeout / 1000;
            ts.tv_nsec = (long)(timeout % 1000) * 1000000L;
            n = kevent(nurl__np.kq, NULL, 0, evs, 128, timeout < 0 ? NULL : &ts);
            if (n < 0) n = 0;   /* EINTR: the pass is empty */
#else
            n = epoll_wait(nurl__np.ep, evs, 128, timeout);
#endif
        }
        if (block)
            __atomic_store_n(&nurl__np.sleeping, 0, __ATOMIC_RELEASE);

        pthread_mutex_lock(&nurl__np.lock);
#if defined(_WIN32)
        for (ULONG i = 0; i < n; i++) {
            ULONG_PTR key = evs[i].lpCompletionKey;
            if (key == NURL_NP_KEY_WAKE) {
                /* An exchange, not a store: it reads the poke that found
                 * this packet queued, so what that poker queued is seen
                 * by the run-queue check after this pass. */
                (void)__atomic_exchange_n(&nurl__np.poked, 0, __ATOMIC_ACQ_REL);
                continue;
            }
            unsigned ix = (unsigned)(key & 0xffffffffu);
            if (ix >= (unsigned)nurl__np.byfd_cap) continue;
            NurlNpFd *s = &nurl__np.byfd[ix];
            /* Queued before its socket was closed: the slot has moved on. */
            if (!s->registered || s->gen != (unsigned)(key >> 32)) continue;
            unsigned got = (unsigned)evs[i].dwNumberOfBytesTransferred;
            unsigned pr = 0;
            if (got & (NURL_SN_EVENT_IN  | NURL_SN_EVENT_ERR | NURL_SN_EVENT_HANGUP)) pr |= POLLIN;
            if (got & (NURL_SN_EVENT_OUT | NURL_SN_EVENT_ERR | NURL_SN_EVENT_HANGUP)) pr |= POLLOUT;
            /* What this notification does not carry, an edge it swallowed
             * while it was queued may have: blind until asked. A fiber
             * already parked on such a direction is asked for now. */
            s->blind = (unsigned char)(nurl__np_dirs(~pr) &
                                       (NURL_SN_EVENT_IN | NURL_SN_EVENT_OUT));
            if (s->blind) {
                unsigned parked = 0;
                for (NurlReactorWait *wt = s->chain; wt; wt = wt->fd_next)
                    parked |= (unsigned)wt->events;
                pr |= nurl__np_look_blind(s, nurl__np_dirs(parked));
            }
            if (pr) batch = nurl__np_deliver_locked(s, pr,
                        (got & (NURL_SN_EVENT_ERR | NURL_SN_EVENT_HANGUP)) != 0, batch);
        }
#elif defined(NURL_NP_KQUEUE)
        for (int i = 0; i < n; i++) {
            /* The wake: EV_CLEAR has already reset it. */
            if (evs[i].filter == EVFILT_USER) continue;
            /* EV_EOF stays in its filter's direction: a peer that shut its
             * write side leaves this side writable, and an RST raises both
             * filters on its own. */
            unsigned pr = evs[i].filter == EVFILT_READ  ? POLLIN
                        : evs[i].filter == EVFILT_WRITE ? POLLOUT : 0;
            NurlNpFd *s = nurl__np_slot((int)evs[i].ident, 0);
            if (!s || !pr) continue;
            batch = nurl__np_deliver_locked(s, pr, (evs[i].flags & (EV_EOF | EV_ERROR)) != 0, batch);
        }
#else
        for (int i = 0; i < n; i++) {
            int fd = evs[i].data.fd;
            if (fd == nurl__np.evfd) {
                unsigned long long junk;
                while (read(nurl__np.evfd, &junk, sizeof junk) > 0) {}  /* raw: does not block */
                continue;
            }
            unsigned got = evs[i].events;
            unsigned pr = 0;
            if (got & (EPOLLIN  | EPOLLERR | EPOLLHUP)) pr |= POLLIN;
            if (got & (EPOLLOUT | EPOLLERR | EPOLLHUP)) pr |= POLLOUT;
            NurlNpFd *s = nurl__np_slot(fd, 0);
            if (!s) continue;
            /* ERR/HUP wake both directions — the waiter's own
             * read/write reports the story. */
            batch = nurl__np_deliver_locked(s, pr, (got & (EPOLLERR | EPOLLHUP)) != 0, batch);
        }
#endif
        if (nurl__np.rescan) {
            nurl__np.rescan = 0;
            batch = nurl__np_probe_all_locked(batch);
        }
        now = nurl__now_ms_internal();
        batch = nurl__np_expire_locked(now, batch);
        pthread_mutex_unlock(&nurl__np.lock);
    }

    NurlFiber *direct = nurl__np_hand_out(w, batch);
    __atomic_store_n(&nurl__np.lease, 0, __ATOMIC_RELEASE);
    /* No replacement-poller wake here: this worker runs its haul and
     * re-takes the lease when its queue drains (driver stickiness —
     * the poll pass tends to stay on one warm core). Events that
     * arrive meanwhile wait in the epoll instance; a peer that goes
     * idle takes the free lease on its own, and the opportunistic
     * zero-timeout pass below keeps the flow moving under load. */
    return direct;
}

static NurlFiber *nurl__np_poll(NurlWorker *w, int *held) {
    return nurl__np_poll_at(w, held, 1);
}

/* Opportunistic pass: called between queue checks while the worker
 * still has (or is about to look for) other work. Zero timeout, so a
 * loaded pool keeps draining the epoll instance without waiting for a
 * worker to go fully idle — the Go scheduler's non-blocking netpoll
 * check in findrunnable, same reasoning. */
static NurlFiber *nurl__np_poll_nowait(NurlWorker *w) {
    int held = 0;
    return nurl__np_poll_at(w, &held, 0);
}

/* Worker loop calls this AFTER the parking fiber's swap-out completes;
 * arming here (not at registration) closes the double-execution race —
 * with epoll the arm IS the point events can first fire. */
void nurl__reactor_activate(NurlReactorWait *wt) {
    if (!wt) return;
    NurlFiber *fb = wt->fiber;
    long long dl = wt->deadline_ms;
    int admit = wt->admit;
    int verdict = -1;   /* -1 parked; 0/1 wake now with that result */
    pthread_mutex_lock(&nurl__np.lock);
    if (wt->fd >= 0 && wt->mutex_park && wt->park_state == 2) {
        /* A wakeable I/O park woken between the mutex release and this
         * activation: it never reaches the fd's chain (verdict 2). */
        verdict = 2;
    } else if (wt->fd >= 0) {
        wt->park_state = 1;
        NurlNpFd *s = nurl__np_slot(wt->fd, 1);
        if (!s || nurl__np_register_fd(s, wt->fd, wt->events) != 0) {
            /* Unpollable fd (closed / plain file / table OOM): answer
             * "ready" now, the verdict poll(2) returned for these —
             * the caller's next read/write reports the real story. */
            verdict = 1;
        } else if (nurl__np_take_ready(s, wt->events)) {
            /* The edge already arrived (between the fiber's EAGAIN and
             * this activation, or banked from earlier) — consume it
             * and skip the park entirely. */
            verdict = 1;
#if defined(_WIN32)
        } else if (nurl__np_take_looked(s, wt->events)) {
            /* The edge a notification swallowed (`blind`): the socket
             * says it is ready now — no park. */
            verdict = 1;
#endif
        } else {
            for (NurlReactorWait *o = wt->admit && !s->shared ? s->chain : NULL; o; o = o->fd_next)
                s->shared |= o->admit;
            wt->fd_next = s->chain;
            s->chain = wt;
        }
    } else if (wt->mutex_park) {
        /* Woken between the mutex release and this activation: wake it
         * now. Otherwise it is armed, and a wake from here on takes it
         * out of the heap itself. */
        if (wt->park_state == 2) verdict = 1;
        else wt->park_state = 1;
    }
    /* A deadline earlier than the one the poller sleeps to (or one while
     * it sleeps with none): poke it. Read under the lock the poller says
     * it sleeps under (nurl__np_poll_at), so this push and that word
     * cannot cross (agora #538). */
    int poke = 0;
    if (verdict < 0 && dl >= 0) {
        nurl__np_heap_push(wt);
        if (__atomic_load_n(&nurl__np.sleeping, __ATOMIC_RELAXED)) {
            long long sd = __atomic_load_n(&nurl__np.sleep_deadline, __ATOMIC_RELAXED);
            poke = sd < 0 || dl < sd;
        }
    }
    if (verdict >= 0) {
        /* (a wakeable park answered here is claimed: no wake reaches a
         * recycled entry) */
        if (wt->mutex_park && fb) fb->timed_park = NULL;
        wt->fiber = NULL;
        wt->free_next = nurl__np.freelist;
        nurl__np.freelist = wt;
    }
    pthread_mutex_unlock(&nurl__np.lock);
    if (verdict >= 0) {
        fb->last_park_result = verdict;
        /* An accept whose listener was ready before the park took hold
         * (the edge was banked between its EAGAIN and this activation)
         * runs next, as one polled ready does (nurl__np_hand_out) — an
         * unpark stamped it the newest and queued it behind every fiber
         * already waiting: one whole pass of the run queue late (64
         * dispatches of sched_accept_admission's 64 yielders on the
         * Windows CI runner, agora #266). This runs on the worker that
         * swapped the fiber out. */
        NurlWorker *w = nurl__tls_worker;
        if (admit && w) {
            fb->state = NF_RUNNABLE;
            nurl__np_run_next(w, fb);
            return;
        }
        nurl_fiber_unpark((long long)(uintptr_t)fb);
        return;
    }
    if (poke) nurl__np_poke();
}

__attribute__((noinline))
static int nurl__reactor_wait_k(nurl_np_fd_t fd, short events, long long timeout_ms, int admit) {
    NurlWorker *w = nurl__tls_worker;
    if (!w || !w->current) return -1;  /* not on a fiber */
    nurl__np_start_if_needed();
    if (!NURL_NP_STARTED()) return -1;
#if defined(_WIN32)
    if (fd >= 0 && !nurl__np.psn)
        nurl_panic("async socket I/O needs Windows build 20348 or later (Windows 11, "
                   "Windows Server 2022): this Windows has no ProcessSocketNotifications, "
                   "which a fiber's socket wait is built on. On this Windows, fibers, "
                   "timers, sleeps and channels still work, and so does socket I/O "
                   "outside a fiber (the blocking calls, or a thread per connection)");
#endif

    /* "Is it ready now?" is asked of the socket itself. A readiness edge
     * answers once: a caller that asked, was told yes, and asked again
     * before it read was told no, and then waited for an edge that had come
     * already (an HTTP/2 client's reader, in a program with more than four
     * fibers: with fewer the wait spins, and asks the socket too). Not
     * ready: the wait goes on below, so that others run meanwhile. */
    if (timeout_ms == 0 && fd >= 0) {
        nurl_pollfd_t probe;
        probe.fd = (nurl_sockfd_t)fd;
        probe.events = events;
        probe.revents = 0;
        if (nurl__poll(&probe, 1, 0) > 0) return 1;
    }

    /* Spin-then-park (nurl__spin_ready); every way out of this wait
     * reports its length to the fiber's estimate. */
    long long spin_cap = nurl__spin_cap();
    long long t0 = spin_cap > 0 ? nurl_monotonic_ns() : 0;
    if (nurl__spin_ready(w, w->current, fd, events, t0, spin_cap)) return 1;

    pthread_mutex_lock(&nurl__np.lock);
    /* Fast path: the readiness edge already arrived (banked by the
     * poller while this fiber was busy computing the response) —
     * consume it and return without parking, no entry, no swap, no
     * wake chain. Under load this is the common case: the peer's next
     * request lands while the previous response is being written. */
    if (fd >= 0) {
        NurlNpFd *s = nurl__np_slot(fd, 0);
        if (s && nurl__np_take_ready(s, events)) {
            pthread_mutex_unlock(&nurl__np.lock);
            if (spin_cap > 0) nurl__spin_observe(w->current, nurl_monotonic_ns() - t0, spin_cap);
            return 1;
        }
    }
    NurlReactorWait *wt = nurl__np.freelist;
    if (wt) nurl__np.freelist = wt->free_next;
    pthread_mutex_unlock(&nurl__np.lock);
    if (!wt) {
        wt = (NurlReactorWait*)calloc(1, sizeof *wt);
        if (!wt) return -1;
    }
    wt->fd = fd;
    wt->events = events;
    wt->deadline_ms = (timeout_ms < 0) ? -1
                    : nurl__now_ms_internal() + timeout_ms;
    wt->fiber = w->current;
    wt->result = 0;
    wt->fd_next = NULL;
    wt->heap_idx = -1;
    wt->free_next = NULL;
    wt->wake_next = NULL;
    wt->mutex_park = 0;
    wt->park_state = 0;
    wt->admit = admit;

    NurlFiber *cur = w->current;
    cur->pending_unlock = NULL;
    cur->pending_reactor_wait = wt;
    cur->state = NF_PARKED;
    nurl__swap_to_loop(cur, w);
    /* Resumed — possibly on another worker; the fiber carries its own
     * estimate. */
    if (spin_cap > 0) nurl__spin_observe(cur, nurl_monotonic_ns() - t0, spin_cap);
    return cur->last_park_result;
}

static int nurl__reactor_wait(nurl_np_fd_t fd, short events, long long timeout_ms) {
    return nurl__reactor_wait_k(fd, events, timeout_ms, 0);
}

/* An I/O wait's fd as NURL hands it over (a `long long`), before it is
 * narrowed: a number that cannot name a descriptor — negative, which the
 * reactor would take for a pure timer and wait the whole timeout, or past
 * INT_MAX, which narrowed onto an unrelated fd (agora #133) — is
 * unpollable, and answers "ready" at once, as poll(2) does an fd it cannot
 * poll; the caller's read or write then says what the fd is. -1 off a
 * fiber, as every wait. (A Windows SOCKET is a pointer-sized handle:
 * only INVALID_SOCKET, -1 here, names nothing.) */
static int nurl__wait_fd_bad(long long fd, long long *verdict) {
#if defined(_WIN32)
    if (fd >= 0) return 0;
#else
    if (fd >= 0 && fd <= INT_MAX) return 0;
#endif
    NurlWorker *w = nurl__tls_worker;
    *verdict = (w && w->current) ? 1 : -1;
    return 1;
}

NURL_TLS_FN long long nurl_reactor_wait_read(long long fd, long long timeout_ms) {
    long long v;
    if (nurl__wait_fd_bad(fd, &v)) return v;
    return (long long)nurl__reactor_wait((nurl_np_fd_t)fd, POLLIN, timeout_ms);
}

/* nurl_reactor_wait_read for an accept on listener `fd` (Admission). */
NURL_TLS_FN long long nurl_reactor_wait_accept(long long fd, long long timeout_ms) {
    long long v;
    if (nurl__wait_fd_bad(fd, &v)) return v;
    NurlWorker *w = nurl__tls_worker;
    NurlFiber *me = w ? w->current : NULL;
    int r = nurl__reactor_wait_k((nurl_np_fd_t)fd, POLLIN, timeout_ms, 1);
    if (r == 1) me->accept_due = fd + 1;
    return (long long)r;
}

/* The fiber woken to accept on listener `fd` has done so, or could not: the
 * next connection, if one waits, is another's (Admission). The kernel is
 * asked only when somebody waits for the answer. Nobody parked on a listener
 * that several fibers accept on: one may be about to, its accept a moment too
 * early for the connection this edge brought as well, so the edge is banked
 * for it. */
static void nurl__reactor_pass_accept(long long fd) {
    NurlReactorWait *next = NULL;
    pthread_mutex_lock(&nurl__np.lock);
    NurlNpFd *s = nurl__np_slot((nurl_np_fd_t)fd, 0);
    if (s && s->shared) {
        NurlReactorWait **pp = &s->chain;
        while (*pp && !(*pp)->admit) pp = &(*pp)->fd_next;
        if (!*pp) {
            s->ready |= POLLIN;
        } else {
            nurl_pollfd_t p;
            p.fd = (nurl_sockfd_t)fd;
            p.events = POLLIN;
            p.revents = 0;
            if (nurl__poll(&p, 1, 0) != 0) {
                next = *pp;
                *pp = next->fd_next;
                next->fd_next = NULL;
                nurl__np_heap_remove(next);
            }
        }
    }
    NurlFiber *f = next ? next->fiber : NULL;
    if (next) {
        next->fiber = NULL;
        next->admit = 0;
        next->free_next = nurl__np.freelist;
        nurl__np.freelist = next;
    }
    pthread_mutex_unlock(&nurl__np.lock);
    if (f) { f->last_park_result = 1; nurl__fiber_unpark_admit(f); }
}

NURL_TLS_FN long long nurl_reactor_wait_write(long long fd, long long timeout_ms) {
    long long v;
    if (nurl__wait_fd_bad(fd, &v)) return v;
    return (long long)nurl__reactor_wait((nurl_np_fd_t)fd, POLLOUT, timeout_ms);
}

NURL_TLS_FN long long nurl_reactor_wait_io(long long fd, long long events, long long timeout_ms) {
    short mask = (short)(((events & 1) ? POLLIN : 0) | ((events & 2) ? POLLOUT : 0));
    if (!mask) return -1;
    long long v;
    if (nurl__wait_fd_bad(fd, &v)) return v;
    return (long long)nurl__reactor_wait((nurl_np_fd_t)fd, mask, timeout_ms);
}

NURL_TLS_FN long long nurl_fiber_sleep_ms(long long ms) {
    if (ms <= 0) { nurl_fiber_yield(); return 0; }
    /* (No poller could be started: this worker sleeps instead.) */
    if (nurl__reactor_wait(-1, 0, ms) < 0) return nurl_sleep_blocking_ms(ms);
    return 0;
}

/* Park the current fiber on a mutex its caller holds, as
 * nurl_fiber_park_with_mutex does, but until nurl_fiber_wake() or
 * `timeout_ms` (< 0 = no deadline): 1 woken, 0 the deadline passed,
 * -1 not on a fiber (the mutex is then still held: wait on a condvar).
 *
 * The mutex is released after the swap-out (pending_unlock) and the
 * entry activated after that (pending_reactor_wait), in that order, by
 * the worker loop. A wake and the deadline race for the entry under the
 * netpoller lock: whichever takes `timed_park` first decides, so the
 * fiber is made runnable exactly once — a plain unpark racing a timer
 * would run it twice. A waker that lost the race (the wake answers 0)
 * has lost nothing: the fiber relocks the mutex and looks again at what
 * it waited for. */
NURL_TLS_FN long long nurl_fiber_park_with_mutex_ms(long long mutex_h, long long timeout_ms) {
    return nurl_fiber_park_io_with_mutex_ms(mutex_h, -1, 0, timeout_ms);
}

/* nurl_fiber_park_with_mutex_ms that also ends when `fd` is ready for
 * `events` (1 read, 2 write; fd -1: none): 1 ready (or woken, without
 * an fd), 2 woken by nurl_fiber_wake, 0 the deadline passed — the mutex
 * released in every case — or -1 not on a fiber, the mutex still held.
 * One entry, so readiness, a wake and the deadline race for it under
 * the netpoller lock and the fiber runs exactly once. An event loop
 * waits on its socket this way while other fibers hand it work: they
 * take the mutex, queue the work and wake it. A readiness edge banked
 * before the park answers at once, without parking. */
NURL_TLS_FN long long nurl_fiber_park_io_with_mutex_ms(long long mutex_h, long long fd,
                                                       long long events, long long timeout_ms) {
    NurlWorker *w = nurl__tls_worker;
    if (!w || !w->current) return -1;
    short mask = (short)(((events & 1) ? POLLIN : 0) | ((events & 2) ? POLLOUT : 0));
    if (fd >= 0) {
        long long v;
        if (!mask || nurl__wait_fd_bad(fd, &v)) {
            /* nothing to wait for, or no descriptor it can name: "ready",
             * as nurl_reactor_wait_io answers */
            pthread_mutex_unlock((pthread_mutex_t *)(uintptr_t)mutex_h);
            return 1;
        }
    }
    nurl__np_start_if_needed();
    if (!NURL_NP_STARTED()) return -1;
#if defined(_WIN32)
    if (fd >= 0 && !nurl__np.psn)
        nurl_panic("async socket I/O needs Windows build 20348 or later (Windows 11, "
                   "Windows Server 2022): this Windows has no ProcessSocketNotifications, "
                   "which a fiber's socket wait is built on");
#endif
    pthread_mutex_lock(&nurl__np.lock);
    if (fd >= 0) {
        NurlNpFd *s = nurl__np_slot((nurl_np_fd_t)fd, 0);
        if (s && nurl__np_take_ready(s, mask)) {
            pthread_mutex_unlock(&nurl__np.lock);
            pthread_mutex_unlock((pthread_mutex_t *)(uintptr_t)mutex_h);
            return 1;
        }
    }
    NurlReactorWait *wt = nurl__np.freelist;
    if (wt) nurl__np.freelist = wt->free_next;
    pthread_mutex_unlock(&nurl__np.lock);
    if (!wt) {
        wt = (NurlReactorWait*)calloc(1, sizeof *wt);
        if (!wt) return -1;
    }
    NurlFiber *cur = w->current;
    wt->fd = fd >= 0 ? (nurl_np_fd_t)fd : -1;
    wt->events = fd >= 0 ? mask : 0;
    wt->deadline_ms = (timeout_ms < 0) ? -1
                    : nurl__now_ms_internal() + timeout_ms;
    wt->fiber = cur;
    wt->result = 0;
    wt->fd_next = NULL;
    wt->heap_idx = -1;
    wt->free_next = NULL;
    wt->wake_next = NULL;
    wt->mutex_park = 1;
    wt->park_state = 0;
    wt->admit = 0;
    cur->timed_park = wt;
    cur->pending_unlock = (pthread_mutex_t *)(uintptr_t)mutex_h;
    cur->pending_reactor_wait = wt;
    cur->state = NF_PARKED;
    nurl__swap_to_loop(cur, w);
    return cur->last_park_result;
}

/* Wake a fiber parked in nurl_fiber_park_with_mutex_ms — the caller
 * holds the mutex it parked on (that is how it found the fiber). 1: the
 * fiber was waiting and is woken (result 1); 0: its deadline claimed it
 * first, and it is already on its way back. */
long long nurl_fiber_wake(long long fiber_h) {
    NurlFiber *f = (NurlFiber*)(uintptr_t)fiber_h;
    if (!f) return 0;
    pthread_mutex_lock(&nurl__np.lock);
    NurlReactorWait *wt = f->timed_park;
    if (!wt) {
        pthread_mutex_unlock(&nurl__np.lock);
        return 0;
    }
    f->timed_park = NULL;
    if (wt->park_state == 0) {
        /* Not activated yet: the activation wakes it (verdict 1). */
        wt->park_state = 2;
        pthread_mutex_unlock(&nurl__np.lock);
        return 1;
    }
    nurl__np_heap_remove(wt);
    /* an I/O park is still on its fd's chain: off it, and woken (2) */
    int io = wt->fd >= 0;
    if (io) nurl__np_chain_remove(wt);
    wt->fiber = NULL;
    wt->free_next = nurl__np.freelist;
    nurl__np.freelist = wt;
    pthread_mutex_unlock(&nurl__np.lock);
    f->last_park_result = io ? 2 : 1;
    return nurl_fiber_unpark((long long)(uintptr_t)f);
}

void nurl__reactor_wake_if_started(void) {
    if (!NURL_NP_STARTED()) return;
    pthread_mutex_lock(&nurl__np.lock);
    nurl__np.rescan = 1;
    pthread_mutex_unlock(&nurl__np.lock);
    nurl__np_poke();
}

/* Pre-join half of shutdown: stop new blocking and kick a poller out
 * of epoll_wait. The teardown itself happens in nurl__reactor_cleanup
 * AFTER the workers are joined — a worker may still be inside the
 * netpoller here. */
void nurl__reactor_shutdown(void) {
    __atomic_store_n(&nurl__np.shutdown, 1, __ATOMIC_RELAXED);
    if (NURL_NP_STARTED()) nurl__np_poke();
}
void nurl__reactor_shutdown_signal(void) { nurl__reactor_shutdown(); }
void nurl__reactor_rearm(void) { __atomic_store_n(&nurl__np.shutdown, 0, __ATOMIC_RELAXED); }

/* Socket close (see nurl_close_sock): wake every waiter parked on this
 * fd — with the registration about to vanish no event can — reset the
 * slot so a REUSED fd number starts clean (a stale ready bit or
 * `registered` flag on a recycled fd would satisfy or starve the next
 * connection's first wait), and close the fd.
 *
 * The reset and the close(2) are ONE step under the lock. Reset first
 * and close after unlocking, and a fiber on another worker can park on
 * the still-open fd in between: its activation re-registers (EPOLL_CTL_ADD
 * answers EEXIST, the fd is still in the set) and sets `registered`
 * again, then close drops the kernel registration. The slot outlives
 * the fd claiming it is registered, and the next socket to get that fd
 * number is never added to the epoll set — its first park never wakes.
 * Observed: server_stop closing a listener from another thread while
 * its accept fiber re-parked left the next listener's accept fiber
 * asleep forever.
 *
 * On Windows the close also advances the slot's generation: a readiness
 * notification for the old socket may still sit in the completion port
 * (closesocket drops the registration, not what it already queued), and
 * the generation is what tells it from one for the socket that gets the
 * handle value next. */
static void nurl__np_wake_batch(NurlReactorWait *batch);

int nurl__np_close(nurl_sockfd_t sock) {
#if defined(_WIN32)
#  define NURL__NP_CLOSE(fd) closesocket((SOCKET)(fd))
    nurl_np_fd_t fd = (nurl_np_fd_t)sock;
#else
#  define NURL__NP_CLOSE(fd) close(fd)
    nurl_np_fd_t fd = sock;
#endif
    if (!NURL_NP_STARTED()) return NURL__NP_CLOSE(fd);
    NurlReactorWait *batch = NULL;
    pthread_mutex_lock(&nurl__np.lock);
    NurlNpFd *s = nurl__np_slot(fd, 0);
    if (s) {
        NurlReactorWait *w = s->chain;
        s->chain = NULL;
        s->ready = 0;
        s->registered = 0;
        s->shared = 0;
#if defined(_WIN32)
        s->gen++;
        s->shut = 0;
        s->blind = 0;
#endif
        while (w) {
            NurlReactorWait *n = w->fd_next;
            w->fd_next = NULL;
            nurl__np_heap_remove(w);
            nurl__np_claim(w);
            w->result = 1;
            w->wake_next = batch;
            batch = w;
            w = n;
        }
    }
    int rc = NURL__NP_CLOSE(fd);
#undef NURL__NP_CLOSE
    pthread_mutex_unlock(&nurl__np.lock);
    nurl__np_wake_batch(batch);
    return rc;
}

/* Recycle the entries of a batch taken off the slots and unpark their
 * fibers, ready (result 1). Called WITHOUT the lock. */
static void nurl__np_wake_batch(NurlReactorWait *batch) {
    while (batch) {
        NurlReactorWait *n = batch->wake_next;
        NurlFiber *f = batch->fiber;
        batch->fiber = NULL;
        batch->wake_next = NULL;
        batch->admit = 0;
        pthread_mutex_lock(&nurl__np.lock);
        batch->free_next = nurl__np.freelist;
        nurl__np.freelist = batch;
        pthread_mutex_unlock(&nurl__np.lock);
        if (f) {
            f->last_park_result = 1;
            nurl_fiber_unpark((long long)(uintptr_t)f);
        }
        batch = n;
    }
}

#if defined(_WIN32)
/* Winsock's half of a receive-side shutdown, which no readiness
 * interface reports (nurl_tcp_conn_shutdown): every fiber parked to
 * read `fd` wakes, and the slot keeps `shut`, so one whose EAGAIN came
 * just before the shutdown does not park on it after. The close resets
 * it. Started here if need be: that fiber may be about to start it. */
void nurl__reactor_read_shut(long long fd) {
    nurl__np_start_if_needed();
    if (!NURL_NP_STARTED()) return;
    NurlReactorWait *batch = NULL;
    pthread_mutex_lock(&nurl__np.lock);
    NurlNpFd *s = nurl__np_slot((nurl_np_fd_t)fd, 1);
    if (s) {
        s->shut = 1;
        NurlReactorWait **pp = &s->chain;
        while (*pp) {
            NurlReactorWait *w = *pp;
            if (w->events & POLLIN) {
                *pp = w->fd_next;
                w->fd_next = NULL;
                nurl__np_heap_remove(w);
                nurl__np_claim(w);
                w->result = 1;
                w->wake_next = batch;
                batch = w;
            } else {
                pp = &w->fd_next;
            }
        }
    }
    pthread_mutex_unlock(&nurl__np.lock);
    nurl__np_wake_batch(batch);
}
#endif

/* The wait of a fiber the stop abandons: a waker that finds the fiber later
 * finds no wait of it to claim (nurl_fiber_wake). */
static void nurl__np_abandon(NurlReactorWait *w) {
    if (w->mutex_park && w->fiber) w->fiber->timed_park = NULL;
    free(w);
}

void nurl__reactor_cleanup(void) {
    if (!NURL_NP_STARTED()) return;
    /* (Under the lock: a thread outside the runtime may be waking a fiber
     * parked here, nurl_fiber_wake, or closing a socket.) */
    pthread_mutex_lock(&nurl__np.lock);
    pthread_mutex_lock(&nurl__np_life);
    __atomic_store_n(&nurl__np.started, 0, __ATOMIC_RELAXED);
#if defined(_WIN32)
    CloseHandle(nurl__np.iocp);
    nurl__np.iocp = NULL;
#elif defined(NURL_NP_KQUEUE)
    close(nurl__np.kq);
    nurl__np.kq = -1;
#else
    close(nurl__np.ep);
    nurl__np.ep = -1;
    /* (evfd stays open: a thread outside the runtime that found the poller
     * asleep may be about to poke it, and must not write into a file that
     * was given the same number since.) */
#endif
    pthread_mutex_unlock(&nurl__np_life);
    /* A fiber still parked here at shutdown leaves its entry behind: a
     * timer-only one in the heap alone, a socket wait on its fd's chain —
     * and, with a deadline, in the heap as well. So the heap is read
     * first, while every entry is still there, and frees only the
     * timer-only ones; the chains free the rest. (Read after the chains,
     * a socket wait with a deadline was read after its free.) */
    for (int i = 0; i < nurl__np.heap_len; i++)
        if (nurl__np.heap[i]->fd < 0) nurl__np_abandon(nurl__np.heap[i]);
    for (int fd = 0; fd < nurl__np.byfd_cap; fd++) {
        NurlReactorWait *w = nurl__np.byfd[fd].chain;
        while (w) { NurlReactorWait *n = w->fd_next; nurl__np_abandon(w); w = n; }
    }
    free(nurl__np.byfd);
    nurl__np.byfd = NULL;
    nurl__np.byfd_cap = 0;
    free(nurl__np.heap);
    nurl__np.heap = NULL;
    nurl__np.heap_len = nurl__np.heap_cap = 0;
    NurlReactorWait *w = nurl__np.freelist;
    while (w) { NurlReactorWait *n = w->free_next; free(w); w = n; }
    nurl__np.freelist = NULL;
    pthread_mutex_unlock(&nurl__np.lock);
}

#else /* !NURL_NETPOLLER — the portable poll(2) reactor thread */

typedef struct NurlReactorWait {
    long long               fd;          /* -1 = pure timer */
    short                   events;      /* POLLIN | POLLOUT */
    long long               deadline_ms; /* -1 = infinite */
    NurlFiber              *fiber;
    int                     result;      /* 1 ready, 0 timeout */
    int                     active;      /* set after fiber swap-out completes;
                                          * inactive entries are skipped to
                                          * close the park/unpark race. */
    struct NurlReactorWait *next;
    /* A nurl_fiber_park_io_with_mutex_ms park, as in the Linux backend:
     * park_state 0 registered, 1 activated, 2 woken before its
     * activation. Lock held for all. */
    int                     mutex_park;
    int                     park_state;
    /* An accept's wait (Admission, under "Service order"). `held`: not
     * polled, for a fiber woken to accept on this fd has yet to. */
    int                     admit;
    int                     held;
    /* Its index in the poll round's set (0: not in it). Read only when
     * that index still holds this entry, so a stale one is harmless. */
    int                     pidx;
} NurlReactorWait;

typedef struct NurlReactor {
    pthread_t        thread;
    /* [0] = read, [1] = write (nurl__signal_open). */
    nurl_sockfd_t    wake_pipe[2];
    pthread_mutex_t  lock;           /* protects `waits` and `freelist` */
    NurlReactorWait *waits;
    /* Recycled wait entries. Every park used to calloc an entry on the
     * worker thread and free it on the reactor thread — one
     * cross-thread malloc/free pair per parked I/O operation (= per
     * HTTP request on a keep-alive connection). The freelist reuses
     * entries under the lock both sides already take; its size is
     * bounded by the peak number of concurrently parked fibers. */
    NurlReactorWait *freelist;
    int              shutdown;
    int              started;
} NurlReactor;

static NurlReactor nurl__reactor = { .lock = PTHREAD_MUTEX_INITIALIZER };


static long long nurl__now_ms_internal(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (long long)ts.tv_sec * 1000LL + (long long)(ts.tv_nsec / 1000000L);
}

/* The wake channel is nurl__signal_open's (§18-r): a pipe. Best-effort
 * pokes; several coalesce, and the loop drains them all after its poll. */
static void nurl__reactor_wake(void) {
    nurl__signal_raise(nurl__reactor.wake_pipe[0], nurl__reactor.wake_pipe[1]);
}

void nurl__reactor_wake_if_started(void) {
    /* (Under the lock a stop closes the channel under: from a thread outside
     * the runtime, the byte would go into whatever got its number next. The
     * write does not block. Acquire: the start publishes the channel with
     * `started`, under a lock of its own.) */
    pthread_mutex_lock(&nurl__reactor.lock);
    if (__atomic_load_n(&nurl__reactor.started, __ATOMIC_ACQUIRE)) nurl__reactor_wake();
    pthread_mutex_unlock(&nurl__reactor.lock);
}

/* `w` waits to accept on a listener one of the fibers in `woken` is woken for
 * already: it is not polled again until that one has accepted
 * (nurl__reactor_pass_accept). In error or closed, the listener wakes them
 * all. Lock held. */
static int nurl__reactor_hold(NurlReactorWait *w, short revents, NurlReactorWait *woken) {
    if (!w->admit || (revents & (POLLERR | POLLHUP | POLLNVAL))) return 0;
    while (woken && !(woken->admit && woken->fd == w->fd && woken->result)) woken = woken->next;
    w->held = woken != NULL;
    return w->held;
}

/* Reactor loop: build pollfd[], compute min-deadline, poll, wake
 * ready / timed-out fibers. */
static void *nurl__reactor_loop(void *arg) {
    (void)arg;
    /* One pollfd per waiting fd, grown as the waits are counted: a fixed
     * 256 left every waiter past the 255th out of the poll set — and new
     * waits join the list's head, so the oldest starved for as long as
     * 255 newer ones waited (agora #133). */
    int cap = 256;
    nurl_pollfd_t *fds = (nurl_pollfd_t *)malloc((size_t)cap * sizeof *fds);
    NurlReactorWait **batch = (NurlReactorWait **)malloc((size_t)cap * sizeof *batch);
    if (!fds || !batch) abort();
    for (;;) {
        if (__atomic_load_n(&nurl__reactor.shutdown, __ATOMIC_ACQUIRE)) break;

        pthread_mutex_lock(&nurl__reactor.lock);
        int want = 1;
        for (NurlReactorWait *w = nurl__reactor.waits; w; w = w->next)
            if (w->active && w->fd >= 0) want++;
        if (want > cap) {
            while (cap < want) cap *= 2;
            nurl_pollfd_t *nf = (nurl_pollfd_t *)realloc(fds, (size_t)cap * sizeof *fds);
            if (!nf) abort();
            fds = nf;
            NurlReactorWait **nb = (NurlReactorWait **)realloc(batch, (size_t)cap * sizeof *batch);
            if (!nb) abort();
            batch = nb;
        }
        int nfds = 1;
        fds[0].fd = nurl__reactor.wake_pipe[0];
        fds[0].events = POLLIN;
        fds[0].revents = 0;
        batch[0] = NULL;

        long long now = nurl__now_ms_internal();
        long long min_deadline = -1;
        for (NurlReactorWait *w = nurl__reactor.waits; w; w = w->next) {
            if (!w->active) continue;   /* fiber hasn't swap-completed */
            if (w->deadline_ms >= 0) {
                if (min_deadline < 0 || w->deadline_ms < min_deadline)
                    min_deadline = w->deadline_ms;
            }
            if (w->fd >= 0 && !w->held) {
                fds[nfds].fd = (nurl_sockfd_t)w->fd;
                fds[nfds].events = w->events;
                fds[nfds].revents = 0;
                batch[nfds] = w;
                w->pidx = nfds;
                nfds++;
            }
        }
        pthread_mutex_unlock(&nurl__reactor.lock);

        int timeout = -1;
        if (min_deadline >= 0) {
            long long delta = min_deadline - now;
            if (delta < 0) delta = 0;
            if (delta > 1000000000LL) delta = 1000000000LL;
            timeout = (int)delta;
        }

        int r = nurl__poll(fds, nfds, timeout);
        if (r < 0) {
            if (errno == EINTR) continue;
            /* One fd the call would not take must not end the
             * reactor — this thread is the only one that wakes a fiber
             * waiting on an fd, and every such fiber would hang. Each fd is
             * asked on its own instead, and one that cannot be polled is
             * reported as poll(2) reports it, POLLNVAL: its waiter wakes
             * and its own read or write says what is wrong (agora #133). */
            fds[0].revents = 0;
            for (int i = 1; i < nfds; i++) {
                nurl_pollfd_t one = fds[i];
                one.revents = 0;
                if (nurl__poll(&one, 1, 0) < 0) one.revents = POLLNVAL;
                fds[i].revents = one.revents;
            }
        }

        /* Drain wake-pipe if signalled. */
        if (fds[0].revents & POLLIN) nurl__signal_drain(nurl__reactor.wake_pipe[0]);

        /* Walk the wait list, decide who wakes up. We snapshot the
         * list under the lock, then process and re-attach the
         * surviving entries. */
        pthread_mutex_lock(&nurl__reactor.lock);
        NurlReactorWait *survivors = NULL, *survivors_tail = NULL;
        NurlReactorWait *to_unpark = NULL;
        now = nurl__now_ms_internal();
        for (NurlReactorWait *w = nurl__reactor.waits; w; ) {
            NurlReactorWait *next = w->next;
            int wake = 0;
            int result = 0;
            /* Inactive entries are invisible to the reactor — same
             * predicate as the poll-set build above. */
            if (!w->active) {
                /* Survives unchanged. */
                w->next = NULL;
                if (survivors_tail) survivors_tail->next = w;
                else                survivors = w;
                survivors_tail = w;
                w = next;
                continue;
            }
            if (w->fd >= 0) {
                /* This entry's place in the poll set, if it was in it. */
                int i = w->pidx;
                if (i > 0 && i < nfds && batch[i] == w &&
                    (fds[i].revents & (w->events | POLLERR | POLLHUP | POLLNVAL)) &&
                    !nurl__reactor_hold(w, fds[i].revents, to_unpark)) {
                    wake = 1; result = 1;
                    /* readiness claims a wakeable I/O park */
                    if (w->mutex_park && w->fiber) w->fiber->timed_park = NULL;
                }
            }
            if (!wake && w->deadline_ms >= 0 && now >= w->deadline_ms) {
                wake = 1; result = 0;
                /* The deadline claims a timed mutex park: a later
                 * nurl_fiber_wake finds nothing to wake. */
                if (w->mutex_park && w->fiber) w->fiber->timed_park = NULL;
            }
            if (wake) {
                w->result = result;
                w->next = to_unpark;
                to_unpark = w;
            } else {
                w->next = NULL;
                if (survivors_tail) survivors_tail->next = w;
                else                survivors = w;
                survivors_tail = w;
            }
            w = next;
        }
        nurl__reactor.waits = survivors;
        pthread_mutex_unlock(&nurl__reactor.lock);

        /* Unpark outside the lock. Write the result onto the fiber
         * BEFORE unparking — once unparked it may resume on another
         * worker and read the value. Entries are recycled onto the
         * freelist in one batch afterwards instead of free()d one by
         * one on this thread (the callocs happened on worker threads). */
        NurlReactorWait *recycle = NULL;
        for (NurlReactorWait *w = to_unpark; w; ) {
            NurlReactorWait *next = w->next;
            NurlFiber *fb = w->fiber;
            int result = w->result;
            w->fiber = NULL;
            w->next = recycle;
            recycle = w;
            if (fb) {
                fb->last_park_result = result;
                if (w->admit) nurl__fiber_unpark_admit(fb);
                else          nurl_fiber_unpark((long long)(uintptr_t)fb);
            }
            w = next;
        }
        if (recycle) {
            NurlReactorWait *rt = recycle;
            while (rt->next) rt = rt->next;
            pthread_mutex_lock(&nurl__reactor.lock);
            rt->next = nurl__reactor.freelist;
            nurl__reactor.freelist = recycle;
            pthread_mutex_unlock(&nurl__reactor.lock);
        }
    }
    free(fds);
    free(batch);
    return NULL;
}

static void nurl__reactor_init_once(void) {
    if (nurl__signal_open(&nurl__reactor.wake_pipe[0], &nurl__reactor.wake_pipe[1]) != 0) return;
    nurl__reactor.waits = NULL;
    nurl__reactor.freelist = NULL;
    nurl__reactor.shutdown = 0;
    if (pthread_create(&nurl__reactor.thread, NULL,
                       nurl__reactor_loop, NULL) == 0) {
        __atomic_store_n(&nurl__reactor.started, 1, __ATOMIC_RELEASE);
        return;
    }
    /* (not started: the next wait tries again, with a channel of its own) */
    nurl__signal_close(nurl__reactor.wake_pipe[0], nurl__reactor.wake_pipe[1]);
}

static void nurl__reactor_start_if_needed(void) {
    static pthread_mutex_t opening = PTHREAD_MUTEX_INITIALIZER;
    if (__atomic_load_n(&nurl__reactor.started, __ATOMIC_ACQUIRE)) return;
    pthread_mutex_lock(&opening);
    if (!nurl__reactor.started) nurl__reactor_init_once();
    pthread_mutex_unlock(&opening);
}

/* Called by the worker loop AFTER the parking fiber's swap-out
 * completes; only then is it safe for the reactor to match. */
void nurl__reactor_activate(NurlReactorWait *w) {
    if (!w) return;
    NurlFiber *woken = NULL;
    pthread_mutex_lock(&nurl__reactor.lock);
    int woken_io = 0;
    if (w->mutex_park && w->park_state == 2) {
        /* Woken between the mutex release and this activation: take the
         * entry back out of the list and wake the fiber now. */
        NurlReactorWait **pp = &nurl__reactor.waits;
        while (*pp && *pp != w) pp = &(*pp)->next;
        if (*pp) *pp = w->next;
        woken_io = w->fd >= 0;
        woken = w->fiber;
        w->fiber = NULL;
        w->pidx = 0;
        w->next = nurl__reactor.freelist;
        nurl__reactor.freelist = w;
    } else {
        w->active = 1;
        w->park_state = 1;
    }
    pthread_mutex_unlock(&nurl__reactor.lock);
    if (woken) {
        woken->last_park_result = woken_io ? 2 : 1;
        nurl_fiber_unpark((long long)(uintptr_t)woken);
        return;
    }
    nurl__reactor_wake();
}

/* Register (fd, events, deadline) → current fiber, park, return the
 * reactor-set result. timeout_ms < 0 = infinite. The entry is INACTIVE
 * until the worker loop activates it via nurl__reactor_activate after
 * swap-out, which closes the unpark-before-park double-execution race. */
__attribute__((noinline))
static int nurl__reactor_wait_k(long long fd, short events, long long timeout_ms, int admit) {
    NurlWorker *w = nurl__tls_worker;
    if (!w || !w->current) return -1;  /* not on a fiber */
    nurl__reactor_start_if_needed();
    if (!__atomic_load_n(&nurl__reactor.started, __ATOMIC_ACQUIRE)) return -1;

    /* Spin-then-park (nurl__spin_ready). Here a park costs two
     * cross-thread wake chains (pipe poke to the reactor, then cond-var
     * wake of a worker) — tens of microseconds per I/O wait — so a
     * short wait caught by probing the fd skips the most. */
    long long spin_cap = nurl__spin_cap();
    long long t0 = spin_cap > 0 ? nurl_monotonic_ns() : 0;
    if (nurl__spin_ready(w, w->current, fd, events, t0, spin_cap)) return 1;

    pthread_mutex_lock(&nurl__reactor.lock);
    NurlReactorWait *wt = nurl__reactor.freelist;
    if (wt) nurl__reactor.freelist = wt->next;
    else {
        pthread_mutex_unlock(&nurl__reactor.lock);
        wt = (NurlReactorWait*)calloc(1, sizeof(NurlReactorWait));
        if (!wt) return -1;
        pthread_mutex_lock(&nurl__reactor.lock);
    }
    wt->fd = fd;
    wt->events = events;
    wt->deadline_ms = (timeout_ms < 0) ? -1 :
                      (nurl__now_ms_internal() + timeout_ms);
    wt->fiber = w->current;
    wt->result = 0;
    wt->active = 0;
    wt->mutex_park = 0;
    wt->park_state = 0;
    wt->admit = admit;
    wt->held = 0;
    wt->pidx = 0;   /* a recycled entry's old poll index means nothing now */
    wt->next = nurl__reactor.waits;
    nurl__reactor.waits = wt;
    pthread_mutex_unlock(&nurl__reactor.lock);
    /* Don't wake the reactor — entry is inactive; worker loop activates
     * after swap-out completes. */

    NurlFiber *cur = w->current;
    cur->pending_unlock = NULL;
    cur->pending_reactor_wait = wt;
    cur->state = NF_PARKED;
    nurl__swap_to_loop(cur, w);
    /* Resumed — possibly on another worker; the fiber carries its own
     * estimate. */
    if (spin_cap > 0) nurl__spin_observe(cur, nurl_monotonic_ns() - t0, spin_cap);
    return cur->last_park_result;
}

static int nurl__reactor_wait(long long fd, short events, long long timeout_ms) {
    return nurl__reactor_wait_k(fd, events, timeout_ms, 0);
}

/* An I/O wait's fd that cannot name a descriptor answers "ready" at once
 * (the netpoller's nurl__wait_fd_bad, agora #133): a negative one, which
 * the reactor would take for a pure timer, and one past INT_MAX, which
 * pollfd's int would narrow onto an unrelated fd. -1 off a fiber, as
 * every wait. */
static int nurl__wait_fd_bad(long long fd, long long *verdict) {
    if (fd >= 0 && fd <= INT_MAX) return 0;
    NurlWorker *w = nurl__tls_worker;
    *verdict = (w && w->current) ? 1 : -1;
    return 1;
}

NURL_TLS_FN long long nurl_reactor_wait_read(long long fd, long long timeout_ms) {
    long long v;
    if (nurl__wait_fd_bad(fd, &v)) return v;
    return (long long)nurl__reactor_wait(fd, POLLIN, timeout_ms);
}

/* nurl_reactor_wait_read for an accept on listener `fd` (Admission). */
NURL_TLS_FN long long nurl_reactor_wait_accept(long long fd, long long timeout_ms) {
    long long v;
    if (nurl__wait_fd_bad(fd, &v)) return v;
    NurlWorker *w = nurl__tls_worker;
    NurlFiber *me = w ? w->current : NULL;
    int r = nurl__reactor_wait_k(fd, POLLIN, timeout_ms, 1);
    if (r == 1) me->accept_due = fd + 1;
    return (long long)r;
}

/* The fiber woken to accept on `fd` has done so, or could not: the others
 * that wait to accept there are polled again (Admission). */
static void nurl__reactor_pass_accept(long long fd) {
    int again = 0;
    pthread_mutex_lock(&nurl__reactor.lock);
    for (NurlReactorWait *w = nurl__reactor.waits; w; w = w->next)
        if (w->fd == fd && w->held) { w->held = 0; again = 1; }
    pthread_mutex_unlock(&nurl__reactor.lock);
    if (again) nurl__reactor_wake();
}

NURL_TLS_FN long long nurl_reactor_wait_write(long long fd, long long timeout_ms) {
    long long v;
    if (nurl__wait_fd_bad(fd, &v)) return v;
    return (long long)nurl__reactor_wait(fd, POLLOUT, timeout_ms);
}

NURL_TLS_FN long long nurl_reactor_wait_io(long long fd, long long events, long long timeout_ms) {
    short mask = (short)(((events & 1) ? POLLIN : 0) | ((events & 2) ? POLLOUT : 0));
    if (!mask) return -1;
    long long v;
    if (nurl__wait_fd_bad(fd, &v)) return v;
    return (long long)nurl__reactor_wait(fd, mask, timeout_ms);
}

NURL_TLS_FN long long nurl_fiber_sleep_ms(long long ms) {
    if (ms <= 0) { nurl_fiber_yield(); return 0; }
    /* (No poller could be started: this worker sleeps instead.) */
    if (nurl__reactor_wait(-1, 0, ms) < 0) return nurl_sleep_blocking_ms(ms);
    return 0;
}

/* nurl_fiber_park_with_mutex_ms / nurl_fiber_wake — the contract the
 * Linux backend documents, over this backend's wait list: the entry is
 * inactive until the worker loop activates it, after the mutex release. */
NURL_TLS_FN long long nurl_fiber_park_with_mutex_ms(long long mutex_h, long long timeout_ms) {
    return nurl_fiber_park_io_with_mutex_ms(mutex_h, -1, 0, timeout_ms);
}

/* The Linux backend's contract (1 ready, 2 woken, 0 the deadline; the
 * mutex released; -1 not on a fiber, the mutex held), over this
 * backend's wait list. No banked readiness here: the reactor polls the
 * fd once the entry is active. */
NURL_TLS_FN long long nurl_fiber_park_io_with_mutex_ms(long long mutex_h, long long fd,
                                                       long long events, long long timeout_ms) {
    NurlWorker *w = nurl__tls_worker;
    if (!w || !w->current) return -1;
    short mask = (short)(((events & 1) ? POLLIN : 0) | ((events & 2) ? POLLOUT : 0));
    if (fd >= 0) {
        long long v;
        if (!mask || nurl__wait_fd_bad(fd, &v)) {
            pthread_mutex_unlock((pthread_mutex_t *)(uintptr_t)mutex_h);
            return 1;
        }
    }
    nurl__reactor_start_if_needed();
    if (!__atomic_load_n(&nurl__reactor.started, __ATOMIC_ACQUIRE)) return -1;
    pthread_mutex_lock(&nurl__reactor.lock);
    NurlReactorWait *wt = nurl__reactor.freelist;
    if (wt) nurl__reactor.freelist = wt->next;
    else {
        pthread_mutex_unlock(&nurl__reactor.lock);
        wt = (NurlReactorWait*)calloc(1, sizeof(NurlReactorWait));
        if (!wt) return -1;
        pthread_mutex_lock(&nurl__reactor.lock);
    }
    NurlFiber *cur = w->current;
    wt->fd = fd >= 0 ? fd : -1;
    wt->events = fd >= 0 ? mask : 0;
    wt->deadline_ms = (timeout_ms < 0) ? -1 :
                      (nurl__now_ms_internal() + timeout_ms);
    wt->fiber = cur;
    wt->result = 0;
    wt->active = 0;
    wt->mutex_park = 1;
    wt->park_state = 0;
    wt->admit = 0;
    wt->pidx = 0;   /* a recycled entry's old poll index means nothing now */
    wt->next = nurl__reactor.waits;
    nurl__reactor.waits = wt;
    cur->timed_park = wt;
    pthread_mutex_unlock(&nurl__reactor.lock);
    cur->pending_unlock = (pthread_mutex_t *)(uintptr_t)mutex_h;
    cur->pending_reactor_wait = wt;
    cur->state = NF_PARKED;
    nurl__swap_to_loop(cur, w);
    return cur->last_park_result;
}

long long nurl_fiber_wake(long long fiber_h) {
    NurlFiber *f = (NurlFiber*)(uintptr_t)fiber_h;
    if (!f) return 0;
    pthread_mutex_lock(&nurl__reactor.lock);
    NurlReactorWait *wt = f->timed_park;
    if (!wt) {
        pthread_mutex_unlock(&nurl__reactor.lock);
        return 0;
    }
    f->timed_park = NULL;
    if (wt->park_state == 0) {
        wt->park_state = 2;
        pthread_mutex_unlock(&nurl__reactor.lock);
        return 1;
    }
    NurlReactorWait **pp = &nurl__reactor.waits;
    while (*pp && *pp != wt) pp = &(*pp)->next;
    if (*pp) *pp = wt->next;
    int io = wt->fd >= 0;
    wt->fiber = NULL;
    wt->pidx = 0;   /* a poll round may still hold it at its old index */
    wt->next = nurl__reactor.freelist;
    nurl__reactor.freelist = wt;
    pthread_mutex_unlock(&nurl__reactor.lock);
    f->last_park_result = io ? 2 : 1;
    return nurl_fiber_unpark((long long)(uintptr_t)f);
}

/* The reactor's thread serves until no worker is left, and is joined then.
 * (Joined before them, it left a worker that was parking a fiber with a
 * freed entry, and one whose fiber waited next started another thread,
 * which outlived the stop.) What it wakes meanwhile is queued, and goes
 * with the queues. */
void nurl__reactor_cleanup(void) {
    if (!nurl__reactor.started) return;
    __atomic_store_n(&nurl__reactor.shutdown, 1, __ATOMIC_RELEASE);
    nurl__reactor_wake();
    pthread_join(nurl__reactor.thread, NULL);
    /* (Under the lock: a thread outside the runtime may be waking the
     * reactor, or a fiber parked here - nurl_fiber_wake. Its entry goes, and
     * the fiber's word for it.) */
    pthread_mutex_lock(&nurl__reactor.lock);
    __atomic_store_n(&nurl__reactor.started, 0, __ATOMIC_RELEASE);
    nurl__signal_close(nurl__reactor.wake_pipe[0], nurl__reactor.wake_pipe[1]);
    NurlReactorWait *w = nurl__reactor.waits;
    while (w) {
        NurlReactorWait *n = w->next;
        if (w->mutex_park && w->fiber) w->fiber->timed_park = NULL;
        free(w);
        w = n;
    }
    nurl__reactor.waits = NULL;
    w = nurl__reactor.freelist;
    while (w) { NurlReactorWait *n = w->next; free(w); w = n; }
    nurl__reactor.freelist = NULL;
    pthread_mutex_unlock(&nurl__reactor.lock);
}

void nurl__reactor_shutdown(void) {}
void nurl__reactor_shutdown_signal(void) {}
void nurl__reactor_rearm(void) {}

#endif /* NURL_NETPOLLER */

/* An accept is over, `err` its error. The fiber that was woken for it passes
 * the wake-up on (Admission, under "Service order"). With nothing to accept
 * the netpoller has nothing to pass on, for what comes next is an edge of its
 * own; the poll(2) reactor polls the others again. */
NURL_TLS_FN static void nurl__reactor_accept_done(int err) {
    NurlWorker *w = nurl__tls_worker;
    NurlFiber *f = w ? w->current : NULL;
    if (!f || !f->accept_due) return;
    long long fd = f->accept_due - 1;
    f->accept_due = 0;
#if defined(NURL_NETPOLLER)
    if (err == NURL_NET_ERR_TIMEOUT) return;
#else
    (void)err;
#endif
    nurl__reactor_pass_accept(fd);
}

#else  /* WASI — Phase 5 stubs */

void nurl__reactor_shutdown(void) {}
void nurl__reactor_wake_if_started(void) {}
#ifdef _WIN32
/* Windows with no fiber backend (no Win64 x64 switch): nothing parks. */
void nurl__reactor_read_shut(long long fd) { (void)fd; }
int nurl__np_close(nurl_sockfd_t fd) { return closesocket(fd); }
#elif defined(__linux__) || defined(__APPLE__) || defined(__FreeBSD__)
/* nurl_close_sock's netpoller route, on a build with no fibers. */
int nurl__np_close(int fd) { return close(fd); }
#endif

static void nurl__reactor_accept_done(int err) { (void)err; }
NURL_TLS_FN long long nurl_reactor_wait_read(long long fd, long long timeout_ms) {
    (void)fd; (void)timeout_ms; return -1;
}
NURL_TLS_FN long long nurl_reactor_wait_accept(long long fd, long long timeout_ms) {
    (void)fd; (void)timeout_ms; return -1;
}
NURL_TLS_FN long long nurl_reactor_wait_write(long long fd, long long timeout_ms) {
    (void)fd; (void)timeout_ms; return -1;
}
NURL_TLS_FN long long nurl_reactor_wait_io(long long fd, long long events, long long timeout_ms) {
    (void)fd; (void)events; (void)timeout_ms; return -1;
}
NURL_TLS_FN long long nurl_fiber_sleep_ms(long long ms) {
    /* WASI fall-through; real sleep awaits port. */
    (void)ms; return 0;
}
/* No fiber to park: the caller waits on its condvar instead. */
NURL_TLS_FN long long nurl_fiber_park_with_mutex_ms(long long mutex_h, long long timeout_ms) {
    (void)mutex_h; (void)timeout_ms; return -1;
}
NURL_TLS_FN long long nurl_fiber_park_io_with_mutex_ms(long long mutex_h, long long fd,
                                                       long long events, long long timeout_ms) {
    (void)mutex_h; (void)fd; (void)events; (void)timeout_ms; return -1;
}
long long nurl_fiber_wake(long long fiber_h) { (void)fiber_h; return 0; }

#endif
