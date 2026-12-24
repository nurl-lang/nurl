// riscv-tests' environment for a Linux user program: a test ends with the
// exit system call, 0 when it passed and its number when it failed.
#ifndef RISCV_EMULATOR_USER_ENV
#define RISCV_EMULATOR_USER_ENV

#define RVTEST_RV64U
#define RVTEST_RV64UF
#define RVTEST_CODE_BEGIN .text; .globl _start; _start: li gp, 0;
#define RVTEST_CODE_END unimp
#define TESTNUM gp
#define RVTEST_PASS li a0, 0; li a7, 93; ecall
#define RVTEST_FAIL mv a0, gp; li a7, 93; ecall
#define EXTRA_DATA
#define RVTEST_DATA_BEGIN EXTRA_DATA .align 4;
#define RVTEST_DATA_END

#endif
