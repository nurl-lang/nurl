### Changed

- **nurl-cert translates a closure kept by a combinator** (AGORA-1319 part 2, chaotic-showcase's parser combinators).
  - **Before.** A combinator handing back a closure that keeps the closure it was handed (`p_chainl`, `twice`) was not translated: "a capture of type { … }", "a borrowed result of type { … }", and at its caller "a temporary, or a view of it, read after its drop". nurlc copies the closure (`nurl_closure_clone`, counted), so the caller's temporary may end first; A2 had no such copy.
  - **Now.**
    - The closure types the program copies whose literals capture only numbers or such closures are of A2's class `lent` (`__lent_scan`, C.Elab's `lentTysOf`), each with an interface of its own (`lent:`).
    - A literal capturing one packs its copy (`Rhs.dup`).
    - A parameter the result keeps (`retclo`) is taken `sink`, and each call hands it a copy of the argument, so the result is owned and holds what the copies hold, not the caller's temporary.
    - A closure code's interface also takes the hold pairs of the functions the code calls on its parameters (`__code_call_pairs`).
    - Two closure-code idioms are translated: an `eval scalar` naming a lent closure (any number), and a constant answer of an option of a number (`none`).
  - **A2.** A `lent` closure captures nothing by name (`Cross.Fits` asks `cs = []`; `Ty.hasFn` of it is false, `Cross.Fits.noFn`). So a code's lent environment field is called apart from its `inout` arguments. A slice in a lent environment is of a lent element type. The A3 lemmas that an `Arc`'s closure payload is never handed over cover a `lent` one (`arcNew_fn`, `callcE_not_sync`).
  - **Parity.** C.Elab mirrors each rule, and `dup` and `lent` are among `ELAB_CTORS`.
  - **Test.** `packages/nurl-cert/tests/closure_kept_by_a_combinator.nu`: every function proved, the kernel's own term. With AGORA-1334's nurlc, chaotic-showcase is accepted (35 functions, conditional on 5 library stubs).
