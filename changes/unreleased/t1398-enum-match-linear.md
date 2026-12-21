### Performance

- **An enum with many variants, and a match over it, compile in time linear
  in the variants** (AGORA-1398). The compiler kept an enum's variants, and
  the variants a match's arms cover, as space-separated strings. It rebuilt
  each one by concatenation at every variant and searched it word by word
  at every arm, and again for each variant in the exhaustiveness check.
  Now:
  - a declaration's duplicate test and a match's covered variants are hash
    sets;
  - an enum's variant list is a set made once per list (`sym_word_set`) when
    it is long;
  - the lists that grow item by item (`__variants`, a type's parts in
    `__ty_kids`) are built in place;
  - the walks over a type's parts (`__rc_reach`, `__ty_lend_frozen`,
    `__enum_needs_drop`, `emit_auto_drop`) read their lists with a cursor
    and queue a part met once, where they copied the rest of the list at
    every item and queued an enum's payload type once per variant.

  For `: | E { V0 i … }` with n variants, nurlc's instructions for the
  declaration alone at n = 4 000 / 8 000 / 16 000 go from 448 / 1 633 /
  6 251 M to 118 / 234 / 472 M, and its time at n = 16 000 from 0.37 s to
  0.07 s. A match of n returning arms over it goes from 2.0 / 7.0 / 25.6 G
  to 1.0 / 2.7 / 8.1 G instructions; what remains super-linear there is the
  engine's drops at each way out (AGORA-1401). The output is byte-identical,
  and self-compile and the large examples are unchanged (within ±0.02 % of
  their instructions).
