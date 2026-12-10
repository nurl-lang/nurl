### Added

- **A slice handed back that views a parameter is certified as a lent
  result** (AGORA-1193). `slice_of_str` and `string_bytes` hand back a
  `Slice` that views their argument. The translation used to refuse such a
  result: it could only read it as owned, which no checked body has. A
  function that called either one went unsupported (find's `print_match`,
  jira_manager's `__jira_ieq__fp45`, transport's `frame`, wordcount's
  `count_stats`, distributed_map's `str_bytes`). Such a result is now a
  borrow when nurlc's summary marks it lent (`retlend` and `lkind`, as
  `slice_of_str`'s) or pointing into parameters (`retptr`, as
  `string_bytes`'s): `resOwn` false, and each named parameter's handle and
  buffer lent. A caller holds the result as a view of the argument, and
  the checker tracks it. C.Elab's `lentSig` is the same rule
  (`elab_parity`). A `retptr` word that names no parameter is refused, whatever the other words name, and
  a slice marked neither way is refused as before. Callers change nothing.
  The drop checks read the same lend, every lender at once (those `lkind`
  names and those `retptr` names): a drop of an argument the `Slice`
  borrows ends the `Slice` too (`sliceLent` in `lentEdges` and
  `lentHolds`; the translator's `__slice_lent_hit` in `__views_of` and
  `__lent_holds`).

### Fixed

- **Drops.lean pairs each graph with its own function** (AGORA-1193).
  The slot maps numbered the program without the library functions the
  translation takes in (AGORA-1187), so a library stub ahead of the
  program's own functions shifted every index after it. Each graph was
  then checked against the next function's term, and the result was
  reported under the wrong name. The numbering is now the translation's
  own (`tolean_mod_settled`, one code path with `__emit`). The `embview`
  test now has a library stub ahead of its functions.
