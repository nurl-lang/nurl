### Performance

- ML-DSA signs in 0.6 of the time and verifies in 0.8 of it where a program is compiled in one pass (AGORA-2126). Its number-theoretic transform and the inverse are marked `simd`, as ML-KEM's are, so the wide clones of signing, verifying and making a key call wide code. LLVM had only inlined them there when it optimised again at the link.
