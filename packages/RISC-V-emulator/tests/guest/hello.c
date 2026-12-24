// The first program: prints its arguments and a number, computes in between.
typedef unsigned long u64;
static long sys3(long n, long a, long b, long c) {
    register long a7 __asm__("a7") = n, a0 __asm__("a0") = a, a1 __asm__("a1") = b, a2 __asm__("a2") = c;
    __asm__ volatile("ecall" : "+r"(a0) : "r"(a7), "r"(a1), "r"(a2) : "memory");
    return a0;
}
static u64 len(const char *s) { u64 n = 0; while (s[n]) n++; return n; }
static void put(const char *s) { sys3(64, 1, (long)s, (long)len(s)); }
static void put_num(u64 x) {
    char buf[24], *p = buf + 23;
    static const u64 pow[] = {10000000000000000000ul,1000000000000000000ul,100000000000000000ul,10000000000000000ul,1000000000000000ul,100000000000000ul,10000000000000ul,1000000000000ul,100000000000ul,10000000000ul,1000000000ul,100000000ul,10000000ul,1000000ul,100000ul,10000ul,1000ul,100ul,10ul,1ul};
    int k, seen = 0; char *q = buf;
    for (k = 0; k < 20; k++) {
        int d = 0;
        while (x >= pow[k]) { x -= pow[k]; d++; }
        if (d || seen || k == 19) { *q++ = '0' + d; seen = 1; }
    }
    *q = 0; (void)p;
    put(buf);
}
static u64 fib(u64 n) { return n < 2 ? n : fib(n - 1) + fib(n - 2); }
int main(int argc, char **argv) {
    put("hello from RV64I\n");
    for (int k = 1; k < argc; k++) { put(argv[k]); put("\n"); }
    put("fib(24) = "); put_num(fib(24)); put("\n");
    u64 h = 14695981039346656037ul;
    for (int k = 0; k < 1000; k++) { h ^= (u64)k; h = (h << 13) | (h >> 51); h += 0x9e3779b97f4a7c15ul; }
    put("mix = "); put_num(h); put("\n");
    return 7;
}
