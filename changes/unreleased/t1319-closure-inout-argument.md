### Changed

- **nurl-cert reads a closure that takes a struct `inout`** (AGORA-1319, first part).
  - **Before.** A closure type whose argument is passed by its address, `{ R (i8*, %P addrspace(0)*)*, i8* }` (one the closure takes `inout`), was refused as "a nested or pointer type". So was every program holding one.
  - **Now.** Such an argument is a value of `%P`. The closure type's interface and each of its codes take it as a function's `inout` parameter is taken, `.inout .replace`, so A2's `Implements` sees equal parameters and its checker tracks what the code may replace. A caller hands it a binding of its own.
  - **Where.** In the translator, `__clo_sig2` reports which arguments are passed by address, and `__code_addrs` and `__code_modes` use it. In `C.Elab`, `cloArgB`, `cloAddrsB`, `ifaceFn` and `cloSigElab` do the same, in parity.
  - **Still out.** A number or a view taken `inout`, a type A2 owns no place of, stays out ("a number or a view taken inout").
  - **Test.** `packages/nurl-cert/tests/closure_takes_inout.nu`.
  - **Remaining.** A closure capturing another closure (chaotic-showcase's parser combinators) is the next step.
