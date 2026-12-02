### Fixed

- **The LLVM drop validation (Phase D) proves a clone helper's result fresh from the helper's body** (AGORA-1110). A clone helper nurlc emits (`__nurl_clone_T`) has no core-IR summary. A function that returned a clone, or handed one on, was refused with "returns an owned value that the walk does not track", the most common refusal in the larger programs. Trusting a helper by its name would let a module define a "clone" as the identity, so the body is read instead. It must have one block and one parameter `%v`. It must either hand `%v` to a function whose result is fresh and return that, or replace fields of `%v`, each once, with a fresh clone of the field: another helper proved so, or `nurl_vec_clone` of a control block. Every field it leaves must be scalars only. The helpers are read to a fixpoint. Enum and closure clones, and the `*_share` delegations whose summaries do not call their result fresh, stay unproved. Selftest fixture: tools/ncore/tv/struct_of_owners_cloned_and_returned.nu. Three negatives must be refused: a clone that keeps an owning field shared, a field cloned through a function not known fresh, and the identity. `rw_get__Vec__u8` now validates (net_sim_nurldb_crash, dst_flagship). Over the tv corpus, 11,322 more functions validate in 2,759 programs, with no mismatch and no verdict worse. On nurl-cert's own module, 95 more functions validate (timings under Performance).
- **Phase D's helper panic analysis no longer counts a drop that cannot panic as a panic point** (AGORA-1110). github#2534 left five packages (agora, anomaly, nurllama, whisper, yoloe-demo) certifying `error` at a destructor panic point. It had counted three drops as ones that may panic:
  - a `Vec` with a direct element dropper `@F`: the runtime calls only F on each element, so the call is now F's;
  - `nurl_vec_drop_dtor`: it is `nurl_vec_drop` with the same arguments;
  - a helper in a cycle, such as a recursive type's drop glue (`Json`): the analysis is now the greatest fixpoint, so a helper may panic only where a call that may, or one not known, is reachable from it.

  Packages with verdict `error` go 5 → 1. The one left is anomaly's `mlp_fit`, older than github#2534. Selftest 2j's element-dropper negatives now name a dropper that may panic.

### Performance

- **`nurl-cert tv` runs faster and in less memory, with more functions validated** (AGORA-1110). On nurl-cert's own module, `tv` runs 13.42 G instructions at a 40.0 MB peak RSS, against 14.62 G and 44.1 MB before. With `--journal` it runs 15.04 G at 81.2 MB, against 16.22 G and 87.5 MB. Four changes:
  - The LLVM module is parsed from the file a line at a time (`ll_parse_file`), so its 9.2 MB of text is never held whole beside the module. `--journal` reads it once more for the panic sets, after the parse, and releases it before the summaries are read.
  - The parser's end no longer deep-copies every function's lines. It takes its state by `sink`, so the module's vectors and maps move into the result. `certify`'s in-memory parse (`ll_parse_module`) gains this too.
  - The owning-slot fixpoint walks the stores collected once per function, instead of re-parsing every line of the function each round.
  - The named-type keys the parser kept twice are kept once.
