### Added

- **nurl-cert translates a struct's field of any type handed to a parameter the callee only reads** (AGORA-1187).
  - "Only reads" means no `sink`, no `inout`, and no change in the callee's summary: `__mode`'s `.inp`.
  - The field is lent through the pairs (`.fst`, `.snd`), as a read of it is, and bound around the call (`__field_temp`). To a raw-text parameter, an owned String field is viewed, as a whole variable is.
  - Still left out ("a field as an argument"):
    - a field the callee takes over or changes (a part moved out or changed alone, which A2 does only by `unpair`);
    - a field of a payload a match lends (`let k payload`), since the checker does not yet read an owner out of a payload that a per-call answer lends (`vec_get`'s).
  - C.Elab stays stricter, so such programs carry the translator's term.
