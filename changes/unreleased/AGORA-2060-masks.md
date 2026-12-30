### Performance

- **A mask over a counter says which bits are left** (AGORA-2060). `= g & + g 16 63` keeps a multiple of 16 one, and nurlc emits the mask as 48: LLVM does not find out what `g` is, and kept an addition and a mask for each `& + g lane 63` in the loop. The benchmark hash_join is back at the 299 M instructions of v0.106.0, 332 M in v0.107.0 (30.6 against 26.9 ms). It holds for every integer variable whose address is not handed on.
