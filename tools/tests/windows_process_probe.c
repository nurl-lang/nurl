/* Exercise the actual shared Windows launch encoder and process APIs. */
#define NURL_PROCESS_COMMANDLINE_TEST 1
#include "../../stdlib/runtime.c"

static void check(int condition, const char *message) {
    if (!condition) { fprintf(stderr, "FAIL: %s\n", message); exit(91); }
}
static void encoder_controls(void) {
    const char *args[] = {"", "source %PATH% & !literal!.nu", "two words", "x^y", "a=b"};
    NurlProcLaunch launch = {0};
    check(nurl__proc_build_launch("C:\\tool & %PATH% !dir!\\nurl.CmD", args, 5,
          "C:\\Windows\\System32\\cmd.exe", &launch), "batch encoder failed");
    check(strstr(launch.command.data, "/D /E:ON /V:OFF /S /C") != NULL, "cmd modes");
    check(strstr(launch.command.data, "%%cd:~,%PATH%%cd:~,%") != NULL, "percent expansion guard");
    check(strstr(launch.command.data, "\"source %%cd:~,%PATH%%cd:~,% & !literal!.nu\"") != NULL, "batch argument quoting");
    nurl__proc_launch_free(&launch);
    const char *unsafe[] = {"quote\"&exit", "line\nbreak", "line\rbreak"};
    for (int i = 0; i < 3; ++i) {
        check(!nurl__proc_build_launch("safe.bat", &unsafe[i], 1, "cmd.exe", &launch), "unsafe batch argument accepted");
        nurl__proc_launch_free(&launch);
    }
    check(nurl__proc_build_launch("C:\\native %PATH% & !safe!.exe", unsafe, 3,
          "cmd.exe", &launch), "native encoder rejected arguments");
    check(!launch.application, "native executable uses shell");
    nurl__proc_launch_free(&launch);
    puts("Windows process encoder controls: ok");
}
int main(int argc, char **argv) {
#if defined(_WIN32)
    /* Preserve captured bytes; the outer probe must not translate a child's
     * CRLF a second time when testing the raw process result buffers. */
    _setmode(_fileno(stdout), _O_BINARY);
    _setmode(_fileno(stderr), _O_BINARY);
    /* Controlled linker used to test publication's file-type boundary. */
    if (argc > 1 && !strcmp(argv[1], "cc") && getenv("NURL_PROCESS_LINK_CONTROL")) {
        const char *output = NULL;
        for (int i = 2; i + 1 < argc; ++i)
            if (!strcmp(argv[i], "-o")) output = argv[i + 1];
        check(output && strlen(output) >= 4, "controlled linker output missing");
        const char *mode = getenv("NURL_PROCESS_LINK_CONTROL");
        char *pdb = strdup(output);
        check(pdb != NULL, "controlled linker allocation failed");
        memcpy(pdb + strlen(pdb) - 4, ".pdb", 5);
        if (!strcmp(mode, "output-directory")) {
            check(CreateDirectoryA(output, NULL), "cannot create controlled output directory");
        } else {
            check(!strcmp(mode, "pdb-directory") || !strcmp(mode, "regular-files"),
                  "unknown controlled linker mode");
            check(CopyFileA(argv[0], output, TRUE), "cannot copy controlled executable");
            if (!strcmp(mode, "pdb-directory")) {
                check(CreateDirectoryA(pdb, NULL), "cannot create controlled PDB directory");
            } else {
                FILE *symbols = fopen(pdb, "wb");
                check(symbols != NULL, "cannot create controlled PDB file");
                check(fwrite("controlled-pdb", 1, 14, symbols) == 14, "cannot write controlled PDB");
                check(fclose(symbols) == 0, "cannot close controlled PDB");
            }
        }
        free(pdb);
        return 0;
    }
#endif
    /* A copied probe stands in for nurlpkg solely to observe the driver's
     * upgrade argv without performing a network request or installation. */
    if (argc >= 2 && !strcmp(argv[1], "self-update")) {
        for (int i = 1; i < argc; ++i) printf("%zu:%s\n", strlen(argv[i]), argv[i]);
        return 0;
    }
    if (argc < 2 || !strcmp(argv[1], "controls")) { encoder_controls(); return 0; }
    if (!strcmp(argv[1], "echo")) {
        for (int i = 2; i < argc; ++i) printf("%zu:%s\n", strlen(argv[i]), argv[i]);
        return 0;
    }
    if (argc == 3 && !strcmp(argv[1], "exit")) return atoi(argv[2]);
    if (!strcmp(argv[1], "copy")) {
        char buffer[4096];
        size_t count;
        while ((count = fread(buffer, 1, sizeof(buffer), stdin)) != 0)
            if (fwrite(buffer, 1, count, stdout) != count) return 93;
        return ferror(stdin) ? 94 : 0;
    }
#if defined(_WIN32)
    if (argc == 3 && !strcmp(argv[1], "shell")) {
        long long raw = nurl_proc_run_shell(argv[2]);
        NurlProcResult *r = (NurlProcResult *)(uintptr_t)raw;
        check(r != NULL, "shell result missing");
        int code = r->err_kind ? 80 + (int)r->err_kind : (int)r->exit_code;
        if (r->stdout_len) fwrite(r->stdout_buf, 1, (size_t)r->stdout_len, stdout);
        if (r->stderr_len) fwrite(r->stderr_buf, 1, (size_t)r->stderr_len, stderr);
        nurl_proc_free(raw);
        return code;
    }
    /* Which spelling of a batch path survives cmd's own reading of it.
     * The encoder's line is correct -- a real cmd under wine carries the
     * whole of `tool chain %VAR% & !keep!` through intact -- and the Windows
     * runner still hands the batch a %0 with the install's directory missing.
     * Only that cmd can say which spelling it does keep, so ask it: write a
     * batch that reports its own %~dp0, launch it four ways, print what each
     * one got back. Run as `probe cmdspellings <dir-with-specials>`. */
    if (argc >= 3 && !strcmp(argv[1], "cmdspellings")) {
        char script[MAX_PATH * 2];
        snprintf(script, sizeof(script), "%s\\report.bat", argv[2]);
        FILE *f = fopen(script, "wb");
        check(f != NULL, "cannot write probe batch");
        /* Quoted: an unquoted & in the value ends the echo, and the report
         * then shows a prefix of the path as though that were all of it. */
        fputs("@echo off\r\necho DP0=\"%~dp0\"\r\n", f);
        fclose(f);
        char prompt[MAX_PATH + 16];
        UINT n = GetSystemDirectoryA(prompt, (UINT)sizeof(prompt));
        check(n && n + sizeof("\\cmd.exe") <= sizeof(prompt), "no system directory");
        memcpy(prompt + n, "\\cmd.exe", sizeof("\\cmd.exe"));
        /* 0: as encoded today. 1: the same without /S. 2: the batch named by
         * bare filename with its own directory as the working directory, so
         * no special ever reaches the command line. 3: 2 without /S. A caret
         * is not among these: inside the quotes it stays a literal ^ and the
         * path is simply not found. */
        for (int variant = 0; variant < 4; ++variant) {
            int by_name = variant >= 2;
            const char *leaf = script;
            for (const char *q = script; *q; ++q) if (*q == '\\') leaf = q + 1;
            const char *spelled = by_name ? leaf : script;
            NurlProcBuf line = {0};
            nurl__proc_buf_append(&line, prompt, strlen(prompt));
            const char *modes = (variant & 1) ? " /D /E:ON /V:OFF /C \"\""
                                              : " /D /E:ON /V:OFF /S /C \"\"";
            nurl__proc_buf_append(&line, modes, strlen(modes));
            for (const char *q = spelled; *q; ++q) {
                if (*q == '%') nurl__proc_buf_append(&line, "%%cd:~,%", 8);
                else nurl__proc_buf_append(&line, q, 1);
            }
            nurl__proc_buf_append(&line, "\"\"", 2);
            printf("variant %d (cwd=%s): %s\n", variant, by_name ? argv[2] : "(caller)", line.data);
            fflush(stdout);
            STARTUPINFOA si = {0};
            PROCESS_INFORMATION pi = {0};
            si.cb = sizeof(si);
            if (CreateProcessA(prompt, line.data, NULL, NULL, TRUE, 0, NULL,
                               by_name ? argv[2] : NULL, &si, &pi)) {
                WaitForSingleObject(pi.hProcess, 20000);
                CloseHandle(pi.hThread);
                CloseHandle(pi.hProcess);
            } else {
                printf("  CreateProcess failed: %lu\n", (unsigned long)GetLastError());
            }
            fflush(stdout);
            free(line.data);
        }
        return 0;
    }
    /* The command line as cmd.exe will receive it. A launch that goes wrong
     * inside the child leaves only the child's idea of what it was told;
     * this is the other half, and the two together say whether the encoder
     * or cmd's reading of it is at fault. */
    if (argc >= 3 && !strcmp(argv[1], "encodeshell")) {
        NurlProcLaunch launch = {0};
        char prompt[MAX_PATH + 16];
        int ok = nurl__proc_prepare_shell(argv[2], &launch, prompt, sizeof(prompt));
        printf("encoded=%d\ncommand=%s\n", ok,
               launch.command.data ? launch.command.data : "(none)");
        nurl__proc_launch_free(&launch);
        return 0;
    }
    if (argc >= 3 && !strcmp(argv[1], "encode")) {
        NurlProcLaunch launch = {0};
        char prompt[MAX_PATH + 16];
        int ok = nurl__proc_prepare_launch(argv[2], (const char *const *)(argv + 3),
                                           argc - 3, &launch, prompt, sizeof(prompt));
        printf("encoded=%d\napplication=%s\ncommand=%s\n", ok,
               launch.application ? launch.application : "(none)",
               launch.command.data ? launch.command.data : "(none)");
        nurl__proc_launch_free(&launch);
        return 0;
    }
    if (argc >= 3 && !strcmp(argv[1], "run")) {
        long long raw = nurl_proc_run(argv[2], (const char *)(argv + 3), argc - 3, "");
        NurlProcResult *r = (NurlProcResult *)(uintptr_t)raw;
        check(r != NULL, "process result missing");
        int code = r->err_kind ? 80 + (int)r->err_kind : (int)r->exit_code;
        if (r->stdout_len) fwrite(r->stdout_buf, 1, (size_t)r->stdout_len, stdout);
        if (r->stderr_len) fwrite(r->stderr_buf, 1, (size_t)r->stderr_len, stderr);
        nurl_proc_free(raw);
        return code;
    }
    if (argc >= 3 && !strcmp(argv[1], "spawn")) {
        long long raw = nurl_proc_spawn(argv[2], (const char *)(argv + 3), argc - 3);
        check(raw && !nurl_proc_spawn_err_kind(raw), "spawn failed");
        nurl_proc_spawn_close_stdin(raw);
        while (!nurl_proc_spawn_eof(raw)) {
            const char *line = nurl_proc_spawn_read_line(raw, 5000);
            if (line && nurl_proc_spawn_read_line_len(raw)) puts(line);
            check(!nurl_proc_spawn_last_io_err(raw), "spawn read failed");
        }
        int code = (int)nurl_proc_spawn_wait(raw);
        nurl_proc_spawn_free(raw);
        return code;
    }
    /* nurl_proc_spawn_try_wait: -1 while the child runs, its exit code once
     * it has ended, the same code again after, and proc_wait agrees. Run as
     * `probe trywait <this probe>`: the child is the probe itself, copying
     * stdin (it runs until stdin closes) and then exiting with a code. */
    if (argc == 3 && !strcmp(argv[1], "trywait")) {
        const char *copy[] = {"copy"};
        long long raw = nurl_proc_spawn(argv[2], (const char *)copy, 1);
        check(raw && !nurl_proc_spawn_err_kind(raw), "spawn failed");
        Sleep(200);
        check(nurl_proc_spawn_try_wait(raw) == -1, "a running child seen as ended");
        nurl_proc_spawn_close_stdin(raw);
        long long code = -1;
        for (int i = 0; i < 1000 && code < 0; ++i) {
            code = nurl_proc_spawn_try_wait(raw);
            if (code < 0) Sleep(10);
        }
        check(code == 0, "an ended child not seen, or the wrong code");
        check(nurl_proc_spawn_try_wait(raw) == 0, "a second ask lost the code");
        check(nurl_proc_spawn_wait(raw) == 0, "proc_wait disagrees");
        nurl_proc_spawn_free(raw);

        const char *exit7[] = {"exit", "7"};
        raw = nurl_proc_spawn(argv[2], (const char *)exit7, 2);
        check(raw && !nurl_proc_spawn_err_kind(raw), "spawn failed");
        nurl_proc_spawn_close_stdin(raw);
        code = -1;
        for (int i = 0; i < 1000 && code < 0; ++i) {
            code = nurl_proc_spawn_try_wait(raw);
            if (code < 0) Sleep(10);
        }
        check(code == 7, "an exit code of 7 not seen");
        check(nurl_proc_spawn_wait(raw) == 7, "proc_wait disagrees on 7");
        nurl_proc_spawn_free(raw);
        check(nurl_proc_spawn_try_wait(0) == -1, "no child is not an ended one");
        puts("try_wait: ok");
        return 0;
    }
    /* A child tied to its runner (nurl_proc_run_ex's flag 2, a kill-on-
     * close job) ends when the runner is killed. `tied <probe> <pidfile>
     * <flags>` runs `<probe> linger <pidfile>` with no timeout and waits;
     * `linger` writes its process id to <pidfile> and sleeps; `gone <pid>`
     * exits 0 once that process has ended (within 10 s), 1 if it still
     * runs (and then ends it). */
    if (argc == 5 && !strcmp(argv[1], "tied")) {
        const char *linger[] = {"linger", argv[3]};
        long long raw = nurl_proc_run_ex(argv[2], (const char *)linger, 2, "", NULL, 0,
                                         atoll(argv[4]));
        NurlProcResult *r = (NurlProcResult *)(uintptr_t)raw;
        check(r != NULL, "process result missing");
        int code = r->err_kind ? 80 + (int)r->err_kind : (int)r->exit_code;
        nurl_proc_free(raw);
        return code;
    }
    if (argc == 3 && !strcmp(argv[1], "linger")) {
        char tmp[MAX_PATH + 8];
        snprintf(tmp, sizeof tmp, "%s.tmp", argv[2]);
        FILE *f = fopen(tmp, "wb");
        check(f != NULL, "cannot write the pid file");
        fprintf(f, "%lu", (unsigned long)GetCurrentProcessId());
        check(fclose(f) == 0, "cannot close the pid file");
        check(MoveFileA(tmp, argv[2]), "cannot publish the pid file");
        for (;;) Sleep(1000);
    }
    /* A build lock held by the build itself (pfile_try_hold and
     * pfile_keep_in_children, as nurl-cert holds formal/'s around lake).
     * `hold <lock> <probe> <dir> <tag> <other> <ms> <inherit>` waits for
     * the hold on <lock> (nurl_fd_open_sole, asked every 10 ms), with
     * <inherit> 1 makes its handle inherited, and runs `<probe> fakelake
     * <dir> <tag> <other> <ms>`, tied (a kill-on-close job) when <inherit>
     * is 1. The moment the hold is had, before the build starts, it writes
     * <dir>/<tag>.start with whether the build <other> (its <dir>/<other>.pid)
     * still runs. A process killed with its job closes its handles, the
     * inherited hold among them, before its process object is signalled:
     * the hold can be had while the other build is already past its last
     * instruction and only being torn down. So "runs" waits up to 2 s for
     * that teardown to end; the control's build sleeps 60 s and is still
     * caught running.
     * `fakelake` stands in for lake: it writes its own pid to <dir>/<tag>.pid
     * and sleeps <ms>. */
    if (argc == 9 && !strcmp(argv[1], "hold")) {
        int fd;
        while ((fd = nurl_fd_open_sole(argv[2])) == -2) Sleep(10);
        check(fd >= 0, "the hold could not be had");
        {
            char path[MAX_PATH + 64];
            int running = 0;
            /* the hold had, before the wait below: <dir>/<tag>.held, so an
             * early hold is seen at once, not after the wait */
            snprintf(path, sizeof path, "%s\\%s.held", argv[4], argv[5]);
            FILE *hf = fopen(path, "wb");
            check(hf != NULL, "cannot write the held file");
            check(fclose(hf) == 0, "cannot close the held file");
            snprintf(path, sizeof path, "%s\\%s.pid", argv[4], argv[6]);
            FILE *o = fopen(path, "rb");
            if (o) {
                unsigned long pid = 0;
                if (fscanf(o, "%lu", &pid) == 1) {
                    HANDLE h = OpenProcess(SYNCHRONIZE, FALSE, (DWORD)pid);
                    if (h) {
                        running = WaitForSingleObject(h, 2000) == WAIT_TIMEOUT;
                        CloseHandle(h);
                    }
                }
                fclose(o);
            }
            snprintf(path, sizeof path, "%s\\%s.start", argv[4], argv[5]);
            FILE *st = fopen(path, "wb");
            check(st != NULL, "cannot write the start file");
            fprintf(st, "other-running=%d\n", running);
            check(fclose(st) == 0, "cannot close the start file");
        }
        if (atoi(argv[8])) check(nurl_fd_inherit(fd) == 0, "the hold's handle is not inherited");
        const char *lake[] = {"fakelake", argv[4], argv[5], argv[6], argv[7]};
        long long raw = nurl_proc_run_ex(argv[3], (const char *)lake, 5, "", NULL, 0,
                                         atoi(argv[8]) ? 2 : 0);
        NurlProcResult *r = (NurlProcResult *)(uintptr_t)raw;
        check(r != NULL, "process result missing");
        int code = r->err_kind ? 80 + (int)r->err_kind : (int)r->exit_code;
        nurl_proc_free(raw);
        return code;
    }
    if (argc == 6 && !strcmp(argv[1], "fakelake")) {
        char path[MAX_PATH + 64], tmp[MAX_PATH + 64];
        snprintf(tmp, sizeof tmp, "%s\\%s.pid.tmp", argv[2], argv[3]);
        snprintf(path, sizeof path, "%s\\%s.pid", argv[2], argv[3]);
        FILE *f = fopen(tmp, "wb");
        check(f != NULL, "cannot write the pid file");
        fprintf(f, "%lu", (unsigned long)GetCurrentProcessId());
        check(fclose(f) == 0, "cannot close the pid file");
        check(MoveFileA(tmp, path), "cannot publish the pid file");
        Sleep((DWORD)atoi(argv[5]));
        return 0;
    }
    if (argc == 3 && !strcmp(argv[1], "gone")) {
        HANDLE h = OpenProcess(SYNCHRONIZE | PROCESS_TERMINATE, FALSE, (DWORD)strtoul(argv[2], NULL, 10));
        if (!h) return 0;
        DWORD w = WaitForSingleObject(h, 10000);
        if (w != WAIT_OBJECT_0) TerminateProcess(h, 1);
        CloseHandle(h);
        return w == WAIT_OBJECT_0 ? 0 : 1;
    }
#endif
    fprintf(stderr, "unsupported mode\n");
    return 92;
}
