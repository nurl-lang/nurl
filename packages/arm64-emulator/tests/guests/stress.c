// tests/guests/stress.c — freestanding stress guest for the arm64-emulator.
// No libc, no runtime: _start lives in stress_start.s, calls stress_main,
// and exits with its return value, so tests/expected/stress.code pins the
// whole computation.
//
// The guest does real work across the instruction table: function calls
// (bl/ret), loops, recursion (fib), integer division and remainder
// (udiv/sdiv/msub), pair loads and stores over an array (ldp/stp, spelled
// out in inline asm so clang cannot pick another form), conditional
// selects (cmp + csel, also inline asm), and a folding checksum over it
// all. It writes a short message with the write syscall through an inline
// svc. All arithmetic is wrapping 64-bit, so the same algorithm in Python
// reproduces the checksum exactly (verified by hand during development).

typedef unsigned long u64;
typedef long i64;

// ── recursion ────────────────────────────────────────────────────

static u64 fib(i64 n) {
    if (n < 2) {
        return (u64)n;
    }
    return fib(n - 1) + fib(n - 2);
}

// ── loops and multiplication ─────────────────────────────────────

static u64 factorial(i64 n) {
    u64 r = 1;
    i64 i = 2;
    while (i <= n) {
        r = r * (u64)i;
        i = i + 1;
    }
    return r;
}

// a real cmp + csel: signed a < b ? c : d
static u64 csel_lt(u64 a, u64 b, u64 c, u64 d) {
    u64 r;
    __asm__("cmp %1, %2\n\tcsel %0, %3, %4, lt"
            : "=r"(r)
            : "r"((i64)a), "r"((i64)b), "r"(c), "r"(d)
            : "cc");
    return r;
}

// ── division, remainder, conditional select ──────────────────────

static u64 mix(u64 a, u64 b) {
    u64 q = a / b;              // udiv
    u64 r = a - q * b;          // msub (the % lowering)
    u64 s = csel_lt(a, b, q, r); // cmp + csel lt: a < b (signed) ? q : r
    u64 t = csel_lt(b, a, r, q); // cmp + csel lt: b < a (signed) ? r : q
    return (q + r) ^ (s + t);   // eor
}

// signed division, for sdiv
static i64 smix(i64 a, i64 b) {
    i64 q = a / b;              // sdiv
    i64 r = a - q * b;          // msub
    return q + r;
}

// ── an array worked over with pair loads and stores ──────────────

static u64 arr[8] = {
    0x0123456789abcdefUL, 0xfedcba9876543210UL,
    0x0f0f0f0f0f0f0f0fUL, 0x3033343536373839UL,
    0x8000000000000000UL, 0x0000000000000001UL,
    0xdeadbeefcafebabeUL, 0x1122334455667788UL,
};

static u64 arr_work(void) {
    u64 sum = 0;
    i64 i = 0;
    while (i < 8) {
        u64 lo = 0;
        u64 hi = 0;
        u64 s = 0;
        __asm__("ldp %0, %1, [%2]" : "=r"(lo), "=r"(hi) : "r"(&arr[i]));
        s = lo + hi;
        sum = sum * 0x100000001b3UL + s;          // fnv-style fold (madd)
        __asm__("stp %0, %1, [%2]" :: "r"(lo + sum), "r"(hi - sum), "r"(&arr[i]) : "memory");
        i = i + 2;
    }
    i = 0;
    while (i < 8) {
        sum = sum + arr[i] + (arr[i] >> 7);       // plain loads, ubfm (lsr)
        i = i + 1;
    }
    return sum;
}

// ── the message, written with an inline svc ──────────────────────

static const char msg[] = "stress: ok\n";

static void say(void) {
    register u64 x0 __asm__("x0") = 1;            // stdout
    register u64 x1 __asm__("x1") = (u64)msg;
    register u64 x2 __asm__("x2") = sizeof(msg) - 1;
    register u64 x8 __asm__("x8") = 64;           // write
    __asm__("svc #0" :: "r"(x0), "r"(x1), "r"(x2), "r"(x8) : "memory");
}

// ── the entry the assembly _start calls ──────────────────────────

u64 stress_main(void) {
    u64 sum = 0;
    sum = sum + fib(10);          // 55
    sum = sum + factorial(6);     // 720
    sum = mix(sum, 97);
    sum = sum + (u64)smix((i64)sum, 13);
    sum = sum + arr_work();
    say();
    return sum;
}
