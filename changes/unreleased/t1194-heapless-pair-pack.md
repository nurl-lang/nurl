### Added

- **Phase D places heapless `.pair`, `.pack`, `.inl` and `.inr` bindings**
  (AGORA-1194). `D.Tie.FrameRel.ownIff`, `D.Tie.JReg` and `D.Tie.OwnAgree`
  now distinguish a drop-flagged owning slot from a heapless owned slot
  (`sl.own = true`, `v.ids = []`, D flag down and unregistered): `OwnAgree`
  allows `own y = false` on an owned slot when any value it holds has
  `v.ids = []`; `JReg` ties journal registration and D's drop flag to
  `own y = true`; `D.Tie.KOA` and `D.Tie.CovA` keep a heapless owned slot's
  exact value across calls and destructor frames; and `D.Tie.SK.callsB`
  checks that every `sink` argument and every in-frame `inout` argument is
  drop-flagged. On that base, `D.Tie.Make` and `D.Tie.SK.letMake` read
  `.letv x (.pair y z)`, `.pack fs te ms y cs`, `.inl y b` and `.inr a y`
  when `own = false` on `x` and its operands, lowering to `put x`
  (`D.Tie.letMake_lowK`, `D.Tie.tie_letv_heapless`), and `D.Tie.startB`
  accepts a function whose owned return value is heapless (`resOwn = true`,
  `own = false` on the result slot). Top-level `D.Tie.FnEmb.ok_at_call` and
  `D.Tie.FnEmb.ok_program` keep their exact statements with no new axioms
  (`formal/check.sh`: A1–F complete).

  `nurl-cert`'s `tv_embed.nu` mirrors `SK.letMake`, `SK.callsB` and
  `startB`. Over the certify corpus, embedded functions rise from 36 to 43
  (+7: `struct_fields_read`'s `main`,
  `struct_raw_text_field_viewing_a_string`'s `main`,
  `struct_raw_text_field_handed_to_a_reader`'s `main`,
  `string_grown_by_a_field_byte`'s `main`,
  `clo_two_captures_passed_to_a_function`'s `main`,
  `clo_returned_with_a_number_capture`'s `mk_add`, and
  `option_built_and_matched`'s `pick`), with zero remaining `.pair`,
  `.pack`, `.inl` or `.inr` binding refusals.
