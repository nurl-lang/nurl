### Changed

- **C.Elab builds chaotic-showcase's term itself; its certificate no longer rests on the translation** (AGORA-1338, for AGORA-1187).
  - **Before.** C.Elab built no term for chaotic-showcase, so `Cert.elab` failed and M.safe kept the `translation` premise (the translator trusted). It read narrower than the translator in three places:
    - a closure type whose result is a nested type with no closure in it (an option, `{ i1, i64 }`), or one with a `Vec` of an enum among its arguments;
    - a `vec_at` of an enum with payloads, which nurlc hands back in place (`rviews`, `retptr`): `letCallOk` refused a call whose result is lent;
    - an interface of class `lent` (AGORA-1319): its codes' union was looked up under `lent:` + the type, found none, and took every argument `inp`.
  - **Now.** C.Elab reads these as the translator does:
    - `cloTysB` takes a nested result (no `(`, no pointer but `i8*`) and a `Vec` argument through `tyR`;
    - `vecAtNumB`: a `vec_at` whose element is a number by the program's types is read out as it is, its result a view (`viewVars`);
    - the `lent:` prefix is dropped before the union is looked up.
  - chaotic-showcase's term is `Cert.elab`, and M.safe rests on the core IR's words and the encodings, not on the translator.
  - **Test.** `packages/nurl-cert/tests/closure_over_an_arena_of_enums.nu`: every function proved, the kernel's own term.
- **Fixed, from review of #3020.**
  - A closure of class `lent` handed to a library function that runs it (`vec_each`) made a stub that did not name the call. The translator now refuses that stub, as C.Elab does (`tyHoldsClo`), and the caller is assumed instead. Test: `packages/nurl-cert/tests/lent_closure_handed_to_a_library_callback.nu`.
  - A closure code's hold pairs taken from its calls (`__code_call_pairs`, `codeCallPairs`) name its parameters by position. Its captures are numbered first, so a raw id compared with the parameter count dropped them. Test: `tools/ncore/elab/clo_capture_before_params_hold_pair.nu`.
  - C.Elab's `goRet` builds an option closure's constant `none` as `goRetnx` does, as the translator does for both.
