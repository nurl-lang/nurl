### Changed

- **The ownership engine closes most of its gap to the borrow walk** (AGORA-877, AGORA-869). With the walk's refusals off, the engine accepted 71 of the hole probes the walk refuses; it accepts 19 now, and 3 of those fault under ASan. Each fix is a rule the walk already enforces, made in the engine and in the reference checker (`tools/ncore`), with a row in `formal/rules/t877-engine-parity.md`:
  - a `~` loop that moves its elements out owns the container it walks (AGORA-1073);
  - an `inout` parameter goes back to its caller whole (AGORA-929, AGORA-939), and a call through a closure value may unwind;
  - a `sink` may not take a field that the struct's destructor reads;
  - releasing an `Rc` or `Arc`, a result or an enum runs the destructors of its payloads;
  - an `inout` parameter consumed whole leaves its caller's slot empty, as codegen does (it had been modelled as a copy). The same holds for a by-pointer capture a callee empties, and for a local's field taken through a binding that reads it;
  - a parameter that codegen compiles as an inferred `sink` is consumed in the summary;
  - a closure may not hand back a borrowed value that has no copy, and an unknown closure's result may view its arguments;
  - a `dyn` value owns its box;
  - a join binding that lends a local's field is copied in when it is handed outward;
  - a view inside an option parameter is the caller's lend;
  - an `inout` owned slice may not be given a slice it does not own;
  - a `sink` parameter handed back whole is the caller's value, not a lend (a false refusal fixed);
  - `arc_free_with`, `rc_free_with`, `arc_downgrade` and `rc_downgrade` have declared summaries, so the engine no longer refuses programs that use them correctly.

  The default compile is unchanged: the walk still decides. The reference checker's false accepts over all probes fell from 44 to 24.
- **The core IR drops a temporary where codegen releases it**: right after a number field is read out of it (`. ( mk ) n`), instead of at the end of the statement (AGORA-877).
- **`nurlc --engine-only`**: the engine alone decides, the walk's ownership refusals are skipped, and the program is still compiled. This shows mode B's verdict with today's walk, so a probe the engine accepts can be run under a sanitizer (AGORA-877).
- **`nurlc --walk-raw-only`** (development flag; it turns the engine's decision on with it): the borrow walk records rows only in bodies that may use raw memory, and the engine decides and answers everywhere else. This is mode B of the move to the ownership engine. The compiler's self-compile emits identical LLVM in this mode, 7% faster. The engine now also answers which calls lend a slice result (AGORA-877).
- **The ownership engine follows a path below a shared payload at most `PATH_MAX` deep**, as it follows every place: through a recursive type it had taken 96 s on one test (AGORA-877).
- **The ownership engine keeps its module IR in half the memory.** Core IR strings are referred to by small ids instead of addresses, so every IR word fits 32 bits, and the engine stores two to a slot. Internal only: the `--emit-core` text is unchanged, and tools/ncore reads it as before (AGORA-877).
- **Mode B is a preview, not a safe mode.** `--engine-answers --walk-raw-only` lets the engine decide in safe code, and the engine still accepts at least one program the walk refuses and that can race: a view lent from deep inside a parameter into an `Arc`'s payload, then written through (`diag_frozen_arc_twelve_structs_down`, AGORA-1122). The default build, where the walk decides, is unaffected (AGORA-877).
