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
