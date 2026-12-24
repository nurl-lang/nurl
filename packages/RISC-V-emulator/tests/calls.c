// Thousands of system calls with arguments of every kind, right and wrong, and
// what each answers. Built for RV64 it runs on the emulator; built for x86-64
// it asks the kernel itself, and that is where tests/golden/calls.txt is from
// (tests/calls.sh). The two ABIs differ in the calls' numbers and in the
// layout of two structures, no more.
//
//     calls GROUP SEED COUNT     what is asked, and the answers
//
// It runs in a directory where calls.sh has made `dir`. Left out is what
// depends on the kernel's state or its configuration: whether two neighbouring
// private mappings have become one, a second view of shared memory, and clocks
// that take hardware to wake up. ENOTDIR is taken for ENOENT, for the emulator
// does not say what stands in the way.
//
// Every random number is drawn in a statement of its own, so that no compiler
// can draw them in another order.
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>

typedef long L;

#ifdef __riscv
enum { SA_MASK = 2, ST_MODE = 16 };
static L ask(L n, L a, L b, L c, L d, L e, L f) {
    register L a7 __asm__("a7") = n, a0 __asm__("a0") = a, a1 __asm__("a1") = b, a2 __asm__("a2") = c;
    register L a3 __asm__("a3") = d, a4 __asm__("a4") = e, a5 __asm__("a5") = f;
    __asm__ volatile("ecall" : "+r"(a0) : "r"(a7), "r"(a1), "r"(a2), "r"(a3), "r"(a4), "r"(a5) : "memory");
    return a0;
}
#else
enum { SA_MASK = 3, ST_MODE = 24 };
static L ask(L n, L a, L b, L c, L d, L e, L f) {
    static const short theirs[][2] = {{29, 16},   {56, 257},  {57, 3},    {62, 8},    {63, 0},    {64, 1},    {65, 19},   {66, 20},
                                      {67, 17},   {78, 267},  {79, 262},  {80, 5},    {98, 202},  {101, 35},  {113, 228}, {114, 229},
                                      {115, 230}, {123, 204}, {129, 62},  {130, 200}, {131, 234}, {134, 13},  {135, 14},  {169, 96},
                                      {215, 11},  {216, 25},  {222, 9},   {226, 10},  {233, 28},  {261, 302}, {278, 318}};
    unsigned k = 0;
    while (theirs[k][0] != n)
        if (++k == sizeof theirs / sizeof *theirs) abort();
    L r;
    register L r10 __asm__("r10") = d, r8 __asm__("r8") = e, r9 __asm__("r9") = f;
    __asm__ volatile("syscall" : "=a"(r) : "a"((L)theirs[k][1]), "D"(a), "S"(b), "d"(c), "r"(r10), "r"(r8), "r"(r9) : "rcx", "r11", "memory");
    return r;
}
#endif

static uint64_t state;
static uint64_t rnd(void) {
    state ^= state << 13;
    state ^= state >> 7;
    return state ^= state << 17;
}
#define PICK(...) ({ static const L list[] = {__VA_ARGS__}; list[rnd() % (sizeof list / sizeof *list)]; })

// at the same addresses in both builds, and inside the smallest address space
// the emulator has, 2^28 bytes
#define ARENA 0x8000000L  // where the memory calls play
#define PAGES 32
#define BUF 0x9000000L  // what the others read and write
#define mem ((unsigned char *)BUF)
#define word ((L *)BUF)
#define NOWHERE PICK(0, 1, 8, -1, -8, 1L << 48, ARENA, ARENA + 4096, ARENA + 1, 0xa000000L)
static L place(L off) { return rnd() % 8 ? BUF + off : NOWHERE; }
static int often(int n) { return rnd() % n != 0; }

static L call(const char *name, L n, int args, L a, L b, L c, L d, L e, L f) {
    L v[] = {a, b, c, d, e, f}, r = ask(n, a, b, c, d, e, f);
    printf("%s", name);
    for (int k = 0; k < args; k++) printf(" %lx", v[k]);
    printf(" = %ld\n", r == -20 ? -2L : r);
    return r;
}

static void futexes(void) {
    *(int *)mem = 7;
    word[8] = 0;
    word[9] = PICK(0, 5, -1, 1000000000, 999999999);
    L kind = PICK(0, 1, 2, 3, 4, 9, 10, 14, 15, 99), flags = PICK(0, 128, 128, 256, 384, 1024);
    L off = PICK(0, 0, 1, 2, 4), at = often(6) ? BUF : NOWHERE, val = PICK(7, 7, 8, 0, -1, 1);
    L time = often(3) ? BUF + 64 : NOWHERE, off2 = PICK(0, 4, 2), other = place(16), last = PICK(7, 7, 0, 1, -1, 8);
    if (kind == 3 || kind == 4) time = PICK(0, 1, -1, 5);
    // without a time it would wait for good
    if ((kind == 0 || kind == 9) && time == 0) time = 1;
    if (kind != 2) call("futex", 98, 6, at + off, kind | flags, val, time, other + off2, last);
}

static void signals(void) {
    L new = often(3) ? BUF : NOWHERE, old = often(3) ? BUF + 256 : NOWHERE, size = PICK(8, 8, 8, 8, 16, 4, 0);
    word[2] = 0;
    word[1] = PICK(0, 0x10000000, 4);
    word[SA_MASK] = PICK(-1, 0, 0x40100, 5);
    word[0] = PICK(0, 1, 0x20000);
    memset(mem + 256, 0xee, 64);
    if (rnd() % 2) {
        call("rt_sigaction", 134, 4, PICK(0, 1, 2, 9, 19, 17, 33, 63, 64, 65, -1), new, old, size, 0, 0);
    } else {
        word[0] = PICK(-1, 0, 0x40100, 5);
        call("rt_sigprocmask", 135, 4, PICK(0, 1, 2, 3, -1), new, old, size, 0, 0);
    }
    printf("  %lx %lx %lx\n", word[32], word[33], word[32 + SA_MASK]);
}

static void kills(void) {
    // never one that would arrive
    L pid = PICK(0, 1234567, 1L << 40), sig = PICK(0, 65, -1, 1000);
    switch (rnd() % 3) {
    case 0: call("kill", 129, 2, pid, sig, 0, 0, 0, 0); break;
    case 1: call("tkill", 130, 2, pid, sig, 0, 0, 0, 0); break;
    default: call("tgkill", 131, 3, pid, pid, sig, 0, 0, 0);
    }
}

static void clocks(void) {
    L clock = PICK(0, 1, 2, 3, 4, 5, 6, 7, 10, 11, 12, -1, -2, -6, 100), at = often(3) ? BUF : NOWHERE, out = place(1024), pid, n, flags;
    word[0] = PICK(0, 0, -1);
    word[1] = PICK(0, 5, -1, 1000000000, 999);
    switch (rnd() % 9) {
    case 0: call("clock_gettime", 113, 2, clock, at, 0, 0, 0, 0); break;
    case 1: call("clock_getres", 114, 2, clock, at, 0, 0, 0, 0); break;
    case 2:
        // nobody spends the time these two would wait for
        if (clock != 2 && clock >= 0) call("clock_nanosleep", 115, 4, clock, PICK(0, 1, 2, -1), at, BUF + 64, 0, 0);
        break;
    case 3: call("nanosleep", 101, 2, at, BUF + 64, 0, 0, 0, 0); break;
    case 4: call("gettimeofday", 169, 2, at, PICK(0, BUF + 128, BUF + 128, 1), 0, 0, 0, 0); break;
    case 5:
        pid = PICK(0, 0, 1234567, -1);
        n = PICK(3, 16, -1);
        call("prlimit64", 261, 4, pid, n, 0, out, 0, 0);
        break;
    case 6:
        n = PICK(0, 1, 256, 5000, -1);
        flags = PICK(0, 1, 2, 4, 6, 3, 5, 8, -1);
        call("getrandom", 278, 3, out, n, flags, 0, 0, 0);
        break;
    case 7:
        pid = PICK(0, 1234567);
        n = PICK(0, 1, 4, 7);
        call("sched_getaffinity", 123, 3, pid, n, out, 0, 0, 0);
        break;
    default:
        pid = PICK(-1, 1000, 77, 1L << 32 | 1000);
        n = PICK(0x5413, 0x5401, 0, -1);
        call("ioctl", 29, 3, pid, n, out, 0, 0, 0);
    }
}

// What may be done with each page of the arena, and its first word: ask
// rt_sigprocmask to read it, then to write it.
static void pages(void) {
    for (int k = 0; k < PAGES; k++) {
        L at = ARENA + 4096 * k, was = 0;
        if (ask(135, 0, at, 0, 8, 0, 0)) {
            putchar('.');
            continue;
        }
        was = *(L *)at;
        int shut = ask(135, 0, 0, at, 8, 0, 0) != 0;
        if (!shut) *(L *)at = was;
        printf("%c%lx ", shut ? 'r' : 'w', was);
    }
    putchar('\n');
}

static void memory(int round, int shared) {
    int what = rnd() % 6;
    L page = rnd() % PAGES, at = ARENA + 4096 * page + PICK(0, 0, 0, 0, 0, 0, 1, 2048), len = PICK(4096, 8192, 12288, 1, 5000, 4096 * 5, 0, 4096, 8192);
    if (!often(40) && what != 4) len = PICK(-1, -4096, 1L << 62);
    if (what < 2) {
        L flags = PICK(0x32, 0x32, 0x32, 0x31, 0x100032, 0x30, 0x33, 0x34, 0x10, 0x8032), prot = PICK(0, 1, 3, 3, 3, 5, 7, 2, 8, 16, 0x1000003);
        if (!shared && flags & 1) flags ^= 3;
        L r = call("mmap", 222, 6, at, len, prot, flags, -1, PICK(0, 0, 0, 4096, 1, -4096));
        if (r > 0 && prot & 2) *(L *)r = round;
    } else if (what == 2) {
        call("munmap", 215, 2, at, len, 0, 0, 0, 0);
    } else if (what == 3) {
        call("mprotect", 226, 3, at, len, PICK(0, 1, 3, 3, 5, 7, 2, 8, 16), 0, 0, 0);
    } else if (what == 4) {
        call("madvise", 233, 3, at, len, PICK(0, 1, 2, 3, 4, 4, 4, 9, 10, 11, 16, 17, 99, -1, 20, 18), 0, 0, 0);
    } else {
        L to = PICK(4096, 8192, 12288, 0, 1, 5000, 4096 * 5);
        if (len <= 0) len = 1;
        if (to > len) {
            if (shared) return;
            // over several pages only when one of them is missing
            if (len > 4096 && ask(233, at & -4096, len, 0, 0, 0, 0) == 0) len = 1;
        }
        // of the same number of pages: some kernels do not look at them
        if ((to + 4095) / 4096 != (len + 4095) / 4096) call("mremap", 216, 4, at, len, to, PICK(0, 0, 0, 4, 8), 0, 0);
    }
    pages();
}

// Mappings of a file of three pages, the last one not full, and of what would
// be behind it.
static void mapped(void) {
    static L file = -1;
    if (file < 0) file = ask(56, -100, (L)strcpy((char *)mem, "dir/big"), 0, 0, 0, 0);
    int what = rnd() % 4;
    L page = rnd() % PAGES, at = ARENA + 4096 * page + PICK(0, 0, 0, 0, 0, 0, 1), off = PICK(0, 0, 4096, 8192, 1, 4097, 12288, -4096, 0x7ffffffffffff000L, 0x7fffffffffffd000L);
    L len = 4096 * (rnd() % 5) + PICK(1, 100, 1500, 4096);
    if (what < 2) {
        L flags = PICK(1, 2, 2, 3, 3, 0, 4, 8), more = PICK(0, 0, 0, 0x20000, 0x80000000L, 0x80000, 0x100000, 0x800), prot = PICK(0, 1, 1, 1, 3, 5, 2);
        L from = often(12) ? file : PICK(-1, 0x100000000L | 77, 1000);
        call("mmap", 222, 6, at, len, prot, flags | more | 16, from, off);
    } else if (what == 2) {
        call("munmap", 215, 2, at, len, 0, 0, 0, 0);
    } else {
        call("mprotect", 226, 3, at, len, PICK(0, 1, 3, 3, 2, 5), 0, 0, 0);
    }
    pages();
}

static void files(void) {
    static const char *names[] = {"dir/f.txt", "dir/big", "dir/none", "", "dir/f.txt/x", "dir/f.txt/", "dir/sub/../f.txt", "dir/./big", "dir//big", "dir/none/x", "dir", "dir/sub", "dir/sub/"};
    enum { DIRS = 10, NAMES = 13 };
    static L open[4] = {-1, -1, -1, -1};
    int slot = rnd() % 4, name = rnd() % NAMES;
    L fd = often(8) ? open[slot] : PICK(-1, 1000, 77, 1L << 32 | 1000), len = PICK(0, 1, 5, 100, 9999, 57000, -1, 1L << 62, 1L << 31);
    L at = place(8192), off = PICK(0, 3, 24, 25, 100, -1, 4096, 1L << 62), path = often(10) ? (L)names[name] : NOWHERE;
    // nothing is mapped behind the buffer: some reads get as far as its end
    if (!often(5)) at = BUF + 65536 - PICK(1, 8, 100, 4096, 5000);
    switch (rnd() % 11) {
    case 0:
    case 1:
        // the emulator opens no directory
        if (name >= DIRS) return;
        if (open[slot] >= 0) ask(57, open[slot], 0, 0, 0, 0, 0);
        L flags = PICK(0, 0, 0, 0x80000, 0x10000, 0x20000, 0x800, 0x400);
        L got = ask(56, -100, path, flags, 0, 0, 0);
        printf("openat %s %lx = %ld\n", names[name], flags, got == -20 ? -2L : got);
        open[slot] = got < 0 ? -1 : got;
        break;
    case 2:
        if (open[slot] >= 0) call("close", 57, 1, open[slot], 0, 0, 0, 0, 0);
        open[slot] = -1;
        break;
    case 3: call("read", 63, 3, fd, at, len, 0, 0, 0); break;
    case 4: call("pread64", 67, 4, fd, at, len, off, 0, 0); break;
    case 5: call("lseek", 62, 3, fd, off >> 1, PICK(0, 1, 2, 3, 4, 5, -1), 0, 0, 0); break;
    case 6: {
        memset(mem + 1024, 0, 144);
        call("fstat", 80, 2, fd, place(1024), 0, 0, 0, 0);
        int kind = *(int *)(mem + 1024 + ST_MODE) & 0170000;
        printf("  %o %ld\n", kind, word[134]);
        break;
    }
    case 7: {
        L flags = PICK(0, 0, 0x1000, 0x800, 0x1900, 0x200, 1), from = often(4) ? -100 : fd, out = place(1024);
        // the working directory is not one the emulator was given
        if ((name == 3 || path == 0) && from == -100) return;
        memset(mem + 1024, 0, 144);
        printf("%s ", names[name]);
        call("fstatat", 79, 4, from, path == (L)names[name] ? (L)strcpy((char *)mem, names[name]) : path, out, flags, 0, 0);
        printf("  %o\n", *(int *)(mem + 1024 + ST_MODE) & 0170000);
        break;
    }
    case 8:
    case 9: {
        L *piece = word + 256, pieces = PICK(0, 1, 2, 3, 3, 1024, 1025, -1), table = often(8) ? (L)piece : NOWHERE;
        memset(piece, 0, 6144);
        memset(mem + 8192, 0, 10240);
        for (int k = 0; k < 3; k++) {
            piece[2 * k] = place(8192 + 900 * k);
            piece[2 * k + 1] = PICK(0, 3, 10, 10, 7, -1, 1L << 62);
            printf("[%lx %lx]", piece[2 * k], piece[2 * k + 1]);
        }
        // the wrong way: from standard output, or to a file that is for reading
        L way = PICK(0, 0, 0, 1, 2);
        if (way == 2)
            call("writev", 66, 3, fd, table, pieces, 0, 0, 0);
        else
            call("readv", 65, 3, way ? 1 : fd, table, pieces, 0, 0, 0);
        break;
    }
    default: call("readlinkat", 78, 4, -100, (L)strcpy((char *)mem, names[name]), BUF + 512, PICK(64, 0, -1), 0, 0);
    }
    // what came into the buffer, and where each file stands
    uint32_t sum = 0;
    for (int k = 2048; k < 65536; k++) sum = sum * 31 + mem[k];
    printf("  %x", sum);
    for (int k = 0; k < 4; k++) printf(" %ld", open[k] < 0 ? -1L : ask(62, open[k], 0, 1, 0, 0, 0));
    putchar('\n');
}

int main(int argc, char **argv) {
    if (argc != 4) return 2;
    int group = argv[1][0], seed = atoi(argv[2]), count = atoi(argv[3]);
    state = 88172645463325252u ^ (uint64_t)seed * 0x9E3779B97F4A7C15u;
    if (mmap(mem, 65536, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED, -1, 0) != mem) return 1;
    setvbuf(stdout, NULL, _IOFBF, 65536);
    for (int k = 1; k <= count; k++) switch (group) {
        case 'w': futexes(); break;
        case 's': signals(); break;
        case 'k': kills(); break;
        case 'c': clocks(); break;
        case 'm': memory(k, seed & 1); break;
        case 'b': mapped(); break;
        case 'f': files(); break;
        default: return 2;
        }
    return 0;
}
