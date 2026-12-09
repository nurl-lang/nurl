### Added

- **The certificate translates data enums** (AGORA-1187). An enum whose variants carry values, such as `Text String`, `Pair String i` or `Node ( Vec Tree )`, becomes A2's sums: its variants' payloads nested to the right, `sum P0 (sum P1 …)`. A payload of no value is a number, a payload of one value is its type, and a payload of several values is their pairs, as a struct's fields are.
  - A literal is its payload, then `inl` into the variants after it, then an `inr` past each variant before it.
  - A match tests the tag down the chain of sums (`isl`, then `getr` lent past it). A variant with no arm of its own runs the `_` arm, through a flag set at the chain's end.
  - A payload is lent from the chain where its arm matched (`getl`, or `getr` for the last variant). A payload of several values is read through the pairs (`fst`, `snd`).
- **A recursive enum, one holding itself under a `Vec`, is A2's `mus`** (`__enum_rv`), and its literal is rolled into it by `fold`. One that holds itself outside a `Vec`, or through another enum, is refused.
- C's checker now decides `fold` (`inferRhs2`), proved sound in `inferRhs2_sound` and `inferRhs2_supported`. No theorem statement changed and no axiom was added.
- C.Elab builds the same terms for data enums that are not recursive (`enumVars`, `tyR`, `parseArms`, the match in `go`, `aggS`, `rhsS`). The two new parity programs, `enum_variants_matched_with_a_default` and `enum_vec_payload_lent_in_each_arm`, match the translator by `decide +kernel`.
- C.Elab is stricter than the translator in two places:
  - It refuses a recursive enum, because its `Vec` holds numbers only.
  - It refuses a match that repeats an arm's name.

### Known issues

- An enum whose payloads are all numbers is still a number, its tag (`__scalar_enum`). Matching one with more than two arms is not translated yet.
