// Guest programs for the gates (tests/gate/gate.py): one kernel per class of
// instructions, and one per thing that may grow without an instruction
// getting dearer.
//
//   kernels NAME N [SIZE]
//
// A class kernel goes round N times over 32 instructions of its class. A
// growth kernel does work in proportion to SIZE, N times over.

typedef unsigned long u64;

static long sys(long n, long a, long b, long c, long d, long e, long f) {
    register long a7 __asm__("a7") = n, a0 __asm__("a0") = a, a1 __asm__("a1") = b, a2 __asm__("a2") = c;
    register long a3 __asm__("a3") = d, a4 __asm__("a4") = e, a5 __asm__("a5") = f;
    __asm__ volatile("ecall" : "+r"(a0) : "r"(a7), "r"(a1), "r"(a2), "r"(a3), "r"(a4), "r"(a5) : "memory");
    return a0;
}
static int same(const char *a, const char *b) { while (*a && *a == *b) a++, b++; return *a == *b; }
static u64 number(const char *s) { u64 n = 0; while (*s) n = n * 10 + (u64)(*s++ - '0'); return n; }

static u64 cells[1024] __attribute__((aligned(4096)));

#define R4(x) x x x x
#define R8(x) R4(x) R4(x)
#define KERNEL(name, body) \
    __attribute__((noinline)) static void name(u64 n) { \
        register u64 *p __asm__("s0") = cells; \
        register u64 a __asm__("a1") = 3, b __asm__("a2") = 5, c __asm__("a3") = 7, d __asm__("a4") = 11; \
        do { __asm__ volatile(body : "+r"(a), "+r"(b), "+r"(c), "+r"(d), "+r"(p) : : "memory", "a5", "t0", "ft0", "ft1", "ft2", "ft3", "ra"); } while (--n); \
    }

KERNEL(alu, R8("add a1,a1,a2\n xor a2,a2,a3\n sub a3,a3,a4\n or a4,a4,a1\n"))
KERNEL(alu_imm, R8("addi a1,a1,3\n xori a2,a2,9\n andi a3,a3,255\n addiw a4,a4,1\n"))
KERNEL(shift, R8("slli a1,a1,3\n srli a2,a2,5\n srai a3,a3,1\n sllw a4,a4,a1\n"))
KERNEL(index, R8("slli a5,a1,3\n add a5,a5,a2\n slli a3,a4,32\n srli a3,a3,32\n"))
KERNEL(mul, R8("mul a1,a1,a2\n mulhu a2,a2,a3\n mulw a3,a3,a4\n mul a4,a4,a1\n"))
KERNEL(div, R8("divu a5,a1,a2\n remu a3,a1,a2\n divw a4,a1,a2\n addi a1,a1,7\n"))
KERNEL(compare, R8("slt a1,a2,a3\n sltu a2,a3,a4\n seqz a3,a4\n snez a4,a1\n"))
KERNEL(load, R8("ld a1,0(s0)\n lw a2,8(s0)\n lbu a3,16(s0)\n lhu a4,24(s0)\n"))
KERNEL(store, R8("sd a1,0(s0)\n sw a2,8(s0)\n sb a3,16(s0)\n sh a4,24(s0)\n"))
KERNEL(walk, "li t0,0\n" R8("add a5,s0,t0\n ld a1,0(a5)\n sd a1,8(a5)\n addi t0,t0,16\n"))
KERNEL(branch_not, R8("beq a1,a2,1f\n bltu a2,a1,1f\n blt a2,a1,1f\n bne a3,a3,1f\n") "1:\n")
KERNEL(branch_taken, R8("bne a1,a2,1f\n nop\n 1: bgeu a2,a1,2f\n nop\n 2: beq a3,a3,3f\n nop\n 3: bge a2,a1,4f\n nop\n 4:\n"))
KERNEL(atomic, R8("amoadd.d a1,a2,(s0)\n amoswap.w a3,a4,(s0)\n lr.d a1,(s0)\n sc.d a2,a1,(s0)\n"))
KERNEL(fp_add, R8("fadd.d ft0,ft0,ft1\n fsub.d ft1,ft1,ft2\n fadd.d ft2,ft2,ft3\n fsub.d ft3,ft3,ft2\n"))
KERNEL(fp_single, "fmv.w.x ft0,a1\n fmv.w.x ft1,a2\n" R8("fadd.s ft0,ft0,ft1\n fsub.s ft1,ft1,ft0\n fmul.s ft0,ft0,ft1\n fmadd.s ft1,ft0,ft1,ft1\n"))
KERNEL(fp_mul, R8("fmul.d ft0,ft0,ft1\n fmadd.d ft1,ft0,ft1,ft2\n fmul.d ft2,ft2,ft1\n fmsub.d ft3,ft0,ft1,ft2\n"))
KERNEL(fp_move, R8("fld ft0,0(s0)\n fcvt.d.l ft1,a1\n fcvt.l.d a2,ft1,rtz\n fsd ft0,8(s0)\n"))

__attribute__((noinline)) static u64 leaf(u64 x) { __asm__ volatile("" : "+r"(x)); return x + 1; }
__attribute__((noinline)) static u64 leaf2(u64 x) { __asm__ volatile("" : "+r"(x)); return x + 2; }
static u64 (*volatile table[2])(u64) = {leaf, leaf2};
__attribute__((noinline)) static void call(u64 n) { u64 x = 0; do { x = leaf(x); x = leaf(x); x = leaf(x); x = leaf(x); } while (--n); cells[0] = x; }
__attribute__((noinline)) static void call_through(u64 n) { u64 x = 0; do { x = table[x & 1](x); x = table[n & 1](x); } while (--n); cells[0] = x; }

// ── what may grow ───────────────────────────────────────────────

// 4096 functions of a page's eighth each: the first SIZE are called in turn
__asm__(".text\n .balign 64\n many:\n .rept 4096\n"
        " addi a0,a0,1\n xor a1,a1,a0\n beqz a1,1f\n addi a1,a1,3\n 1: ret\n .balign 512\n .endr\n");
extern char many[];
__attribute__((noinline)) static void code(u64 n, u64 size) {
    do { for (u64 k = 0; k < size; k++) ((void (*)(u64))(many + 512 * k))(k); } while (--n);
}

// one function of 4096 blocks, run from the one SIZE before its end
__asm__(".text\n .balign 64\n chain:\n .rept 4096\n"
        " addi a0,a0,1\n andi a1,a0,7\n bnez a1,1f\n addi a2,a2,1\n 1:\n .endr\n ret\n .balign 4\n chain_end:\n");
extern char chain[];
extern char chain_end[];
__attribute__((noinline)) static void blocks(u64 n, u64 size) {
    u64 each = (u64)(chain_end - chain) / 4096;
    do { ((void (*)(u64, u64, u64))(chain + each * (4096 - size)))(0, 0, 0); } while (--n);
}

// SIZE pages, a word of each
__attribute__((noinline)) static void memory(u64 n, u64 size) {
    char *at = (char *)sys(222, 0, (long)(size * 4096), 3, 34, -1, 0);
    do { for (u64 k = 0; k < size; k++) *(volatile u64 *)(at + 4096 * k) += k; } while (--n);
}

// SIZE mappings with a hole between each two, made, used and taken away
__attribute__((noinline)) static void mappings(u64 n, u64 size) {
    char *at = (char *)sys(222, 0, (long)(size * 8192), 0, 34, -1, 0);
    do {
        for (u64 k = 0; k < size; k++) sys(226, (long)(at + 8192 * k), 4096, 3, 0, 0, 0);
        for (u64 k = 0; k < size; k++) *(volatile u64 *)(at + 8192 * k) += k;
        for (u64 k = 0; k < size; k++) sys(226, (long)(at + 8192 * k), 4096, 0, 0, 0, 0);
    } while (--n);
}

// SIZE rounds of the same
__attribute__((noinline)) static void run(u64 n, u64 size) { alu(n * size); }

#define CLASS(k) if (same(name, #k)) { k(n); return 0; }
#define GROWS(k) if (same(name, #k)) { k(n, size); return 0; }

int main(int argc, char **argv) {
    if (argc < 3) return 2;
    const char *name = argv[1];
    u64 n = number(argv[2]), size = argc > 3 ? number(argv[3]) : 1;
    CLASS(alu) CLASS(alu_imm) CLASS(shift) CLASS(index) CLASS(mul) CLASS(div) CLASS(compare)
    CLASS(load) CLASS(store) CLASS(walk) CLASS(branch_not) CLASS(branch_taken) CLASS(atomic)
    CLASS(fp_add) CLASS(fp_single) CLASS(fp_mul) CLASS(fp_move) CLASS(call) CLASS(call_through)
    GROWS(code) GROWS(blocks) GROWS(memory) GROWS(mappings) GROWS(run)
    return 2;
}
