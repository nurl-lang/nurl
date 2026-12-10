### Changed

- **A raw runtime text's binding is released through `__nurl_rawstr_release`, last bound first** (AGORA-1206). A raw text bound to a variable (`: s d ( nurl_str_int 42 )`) used to be released by an inline `load` and `nurl_free` of its slot: on reassignment, at the scope's end, and at a loop's back-edge. The scope's texts were released in the order they were bound. nurl-cert's drop check reads releases only through `__dropif_T(flag, %slot)`, so it never saw these slots, and Phase D placed no such body in its graph ("variable N is bound to a new value no slot of the graph makes").
  - Codegen now releases each through `@__nurl_rawstr_release(i1 true, ptr %slot)`, an inlined load, `store null`, then the free of the loaded value. A scope's raw texts are released last first within their own list, as A2's scope end orders them; their order relative to owners of other kinds is unchanged.
  - The order of the frees changes nothing a program computes, except a result that depends on allocation addresses (a text's address kept as an integer and compared with a later one's).
  - tv treats a raw text's slot as an owner only where `__nurl_rawstr_release` releases it, not every `i8*` alloca: a view is one too. A `null` stored into it leaves it empty; one stored over a value it owns is refused. A release whose flag is `true` is no operation only where that very slot is known to hold null (a `false` flag makes it one whatever the slot holds): given `null` in the entry block and not set since, `null` stored, released by its own `__nurl_rawstr_release`, or emptied by a `sink` hand-over (`__nurl_argxfen` with its flag constant true, on the value loaded from the slot).
  - The slot owns only a value the caller owns: a call whose summary says `ret_owned=str`, a fresh temporary, or a `sink` `i8*` parameter. Each is taken once: storing it into a second raw slot copies the owner, and releasing both is refused; a register defined again (a loop's next round) is a new value. A borrowed parameter, a global's address, or any other untracked value stored there is refused. Any store into the slot of a value not known to be null (the value it held included) ends its known nullness; a store of `null`, or of a copy of a value known null, keeps it.
  - A raw text handed to a callee that `keeps=` it, with the hand-over flag constant false, stays its slot's: the callee keeps a view, and the slot still releases it.
  - tools/ncore/certify/runtime_fresh_text_from_a_number's main is now placed in its graph (`Cert.drops_embedded`). Over the certify corpus, embedded functions go from 35 to 36. Three functions change verdict: raw_string_given_to_a_sink's `eat` and main now validate (refused before), and raw_strings_held_in_a_vec's main is now unsupported (validated before; see below); no other verdict or claim changes.
  - The bootstrap snapshot is refreshed: nurlc's own raw texts are released the new way.
  - Cost against main, in cachegrind instructions:

    | Measure | Change |
    |---|---|
    | nurlc compiling itself | −0.32 % (27.03 G to 26.94 G), max RSS 182.4 to 181.5 MB |
    | http_basic | −0.05 % |
    | csv_demo | −0.01 % |
    | json_basic | +0.06 % |
    | the program above, at run time | 308,820 to 308,804 |

  - 447 compiler tests that use raw texts run clean under ASan, UBSan and LSan with outputs unchanged.
  - raw_strings_held_in_a_vec's main is now listed as unsupported (`a raw text slot given a value not known to be fresh`): it was validated only because tv did not see raw-text releases. Its text comes from `vec_at_loc`'s run-time hand-over (`select` on `nurl_ret_owned_get`), which tv does not model yet.
  - Still open: a literal raw text, a raw text in a struct field or a Vec, and a sink's body end (the other raw-text certify programs).
