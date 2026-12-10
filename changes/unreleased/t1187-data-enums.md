### Added

- **The certificate translates data enums** (AGORA-1187). An enum whose variants carry values, such as `Text String`, `Pair String i` or `Node ( Vec Tree )`, becomes A2's sums: its variants' payloads nested to the right, `sum P0 (sum P1 …)`. A payload of no value is a number, a payload of one value is its type, and a payload of several values is their pairs, as a struct's fields are.
  - A literal is its payload, then `inl` into the variants after it, then an `inr` past each variant before it.
  - A match tests the tag down the chain of sums (`isl`, then `getr` lent past it). A variant with no arm of its own runs the `_` arm, through a flag set at the chain's end.
  - A payload is lent from the chain where its arm matched (`getl`, or `getr` for the last variant). A payload of several values is read through the pairs (`fst`, `snd`).
- **A recursive enum, one holding itself under a `Vec`, is A2's `mus`** (`__enum_rv`), and its literal is rolled into it by `fold`. One that holds itself outside a `Vec`, or through another enum, is refused.
- C's checker now decides `fold` (`inferRhs2`), proved sound in `inferRhs2_sound` and `inferRhs2_supported`. No theorem statement changed and no axiom was added.
- C.Elab builds the same terms for data enums that are not recursive (`enumVars`, `tyR`, `parseArms`, the match in `go`, `aggS`, `rhsS`). The two new parity programs, `enum_variants_matched_with_a_default` and `enum_vec_payload_lent_in_each_arm`, match the translator by `decide +kernel`.
- A variant literal is read by its destination's type first, and a payload by the type of the enum variable it is read from, in the translator and C.Elab alike: a data enum's variant named `T` or `F` is its own, not an option's. A struct literal (`-`) of a data enum is refused. A payload is read only in the arm of its own variant, and one of no variant of the enum is refused before its fields are read. A payload that is not a number is a view of the enum it is read from, so a drop of the enum before the payload's last read is refused, for an option's payload too.
- C.Elab is stricter than the translator in two places:
  - It refuses a recursive enum, because its `Vec` holds numbers only.
  - It refuses a match that repeats an arm's name.

### Known issues

- A match arm with a guard or a literal pattern (nurlc writes `arm X ?`), or with more than one pattern (`arm A B`), is refused, in the translator and C.Elab alike: the core IR does not show what else decides the arm, so the arm cannot be read as a plain test of the tag.
- A match whose `_` arm is not its last arm is refused: nurlc's `_` is "everything not matched above", and an arm after it has no meaning the lowerers could give it.
- A payload read that its arm reaches after a statement other than a payload read names the matched value, or that a loop of the arm holds, is refused (`payloadFresh`, `__payload_fresh`): a write in between could leave the matched value another variant. nurlc binds an arm's payloads first, so no program of its is refused for it.
- A match whose `_` arm frees what a named arm also frees is refused. The tag paths are joined before the `_` arm runs, at the flag that marks a missing variant, so the checker sees the value both freed and live there. Each concrete path frees it once, as the same match with an arm per variant does, which is checked.
- An enum whose payloads are all numbers is still a number, its tag (`__scalar_enum`). A match on one is translated only when its arms are `T` and `F`, a bool's; one with other arms, such as `Red` and `Blue`, is not translated yet.
