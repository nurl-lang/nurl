### Fixed

- **The LLVM drop validation (Phase D) follows three more shapes nurlc emits. It refused them with a mismatch, which ended the program's certificate in verdict `error`** (AGORA-1106).
  - *An owner given another by name, the source then given a new value* (`= o other` then `= other …`). The clear of `other`'s flag was deferred to a load of its slot still to come in the block. The slot's new value was checked before that clear landed, so the check saw `other` still owning what `o` now held. The clear now lands before the store.
  - *A value a `defer` body keeps, released in fn_cleanup* under a guard of its own beside the slot's drop flag. The paths that meet at the cleanup differ in the guard, and the walk's state at the join could not say which slot state goes with which guard value. When the walk refuses a function, the same paths are walked again with each guarded join's region copied once per predecessor: the same program, with the copied blocks renamed. That graph is the one certified where it validates. A function the first walk validates is never copied.
  - *A value block whose `phi` nothing reads* (`? c { = o other } { = o … }`). Its operands no longer stay live past their arms, so an arm that moved a value leaves no second name of it at the join. A `phi` whose result is read is refused as before.

  Each shape has a selftest control whose `Drops.lean` the kernel checks, and negatives the validator must refuse (each with a kernel-checked failing run): the guarded release deleted, the guard never set, a release doubled, a source's clear deleted, an arm's flag copy deleted. No theorem changed. Over the hole sweep and compiler/tests (3210 programs nurlc compiles), the mismatches left after AGORA-1104 go 43 → 15, with no function newly refused.

### Performance

- **`nurl-cert tv` uses 15 % less memory and runs 3 % fewer instructions** (AGORA-1106). The LLVM text is released once the module is parsed, unless the panic journal still reads it. Each load is parsed once where it was parsed twice. A summary's lent parameters are kept only for the functions that lend one. Measured on nurl-cert's own module: peak RSS 52.4 → 44.2 MB, 14.77 G → 14.34 G instructions, `Drops.lean` byte for byte the same.
