// Writes until a write fails; the exit status is the error's number.
static long write1(const char *b, long n) {
    register long a7 __asm__("a7") = 64, a0 __asm__("a0") = 1, a1 __asm__("a1") = (long)b, a2 __asm__("a2") = n;
    __asm__ volatile("ecall" : "+r"(a0) : "r"(a7), "r"(a1), "r"(a2) : "memory");
    return a0;
}
int main(void) {
    long r;
    do { r = write1("y\n", 2); } while (r > 0);
    return (int)-r;
}
