### Added

- **`examples/find.nu` certifies, conditionally** (for AGORA-1187). Before, it was unsupported. Each step below is a rule of the translator and of C.Elab, and `elab_parity` reports 0 differences:
  - **A helper that changes only its own buffers changes nothing through a borrow** (`edit false`). That covers a String parameter the translation takes `inout` because its summary says it is changed, and a buffer given a new value only by a move of another fresh one, such as a call's own fresh String (`__own_fresh`/`ownFreshCore`, three moves deep, `__owned_call`/`ownedCallB`). find's push_ansi, print_match and join_path are then no through-changing functions, and their callers may hand them views of their own memory.
  - **Raw text is never changed through.** A change a summary names on an `i8*` parameter comes from what holds the view (regex_compile's parser grows its own Vecs). The parameter is read only (`__mode`/`modeOf`), still a view parameter (`__view_param`/`viewParamB`), and no change through a borrow (`__lib_nothru`/`libNoThruB`).
  - **A library handle's share that a match lends, pushed into a Vec, is pushed as a share of its own** (`.cellClone`). nurlc's `__nurl_cloneif_T` copies it or moves it; where it moves it, the enum's drop releases the share the model left there, so the count is the same.
  - The verified checker now decides `Rhs.cellClone` (`C.chanRhs`, with its soundness case), which A2's `RhsT.cellClone` already typed.
  - **`nurl_path_type` and `nurl_path_type_follow` are foreign functions of a text** (`__ffi_text_ar`, `ffiTextB`), with assumed rows: lstat/stat of a path, read up to its NUL, a number out.
  - **The standard library's element read of a `Vec` of handle shares** (`vec_get`/`vec_at` of a `Vec Regex`) gets a stub: its result lends an element, the share itself (`__share_elem_read`/`kVecFile`).
  - A closure may capture a `Vec` of such shares (`__cap_ty`'s `(.vec (.cell .int))`).
  - make_literal_matcher and make_regex_matcher stay assumed: their lending captures of a `Vec` are a separate step.
