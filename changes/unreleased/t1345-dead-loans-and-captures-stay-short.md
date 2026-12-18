### Performance

- **nurlc: the ownership engine no longer keeps O(n²) words for a function that writes one String in n arms, or makes n capturing closures** (AGORA-1345, the rest of AGORA-1331). Two causes:
  - **The set of ended loans grew with every earlier write.** A `?` whose arm assigns a binding has a value, a statement temporary that lends the binding. Its `drop` changed nothing in the engine's state when it was not owned, so the temporary held its loan until the function ended. Every later write to the binding ended that loan, and it stayed in the set of ended loans because a value still held it. Each version of the set was kept in the sequence store: O(n²) words. Such a temporary is gone at its drop now, as an arm's carried temporary already was. Its loans are then cut from the set at the arm's end (`scope_end`), and the next write to the binding finds them still on the binding's chain and ends them again, all at once. So the batch an effect ends is cut to the loans some value still holds, and those a loop walks, before it joins the set (`__dd_keep_held`). This applies only past `LHO_SMALL` (16) loans and keeps what `scope_end` would keep. A loan no value holds is read by no check: a finding is a value's use of a loan it holds.
  - **The loans closures captured were a set, copied for each closure** (`g_fc_cap_loans`). It was only asked whether a loan is in it. It is a mark on the loan now (`el_cap`, `el_cap_add`), as `g_el_rely` is, reset with the function's loans.

  The two shapes from AGORA-1331, from 2 000 to 4 000 statements:

  | shape | before | after |
  |---|---|---|
  | a String given a new value in n arms | 0.80 s / 44 MB → 2.08 s / 113 MB (×2.5) | 0.31 s / 28 MB → 0.93 s / 47 MB (×1.7) |
  | n capturing closures handed to one `sink` | 0.59 s / 70 MB → 2.00 s / 162 MB (×2.3) | 0.57 s / 56 MB → 1.81 s / 102 MB (×1.8) |

  The output is byte-identical over the corpus, the bootstrap reaches its fixed point, and the memory model and its proof are unchanged. `unsafe` is unchanged (754). Tests: `strings_reassigned_in_many_arms.nu` and `diag_view_ended_after_many_arms.nu` (a view of the String, taken after twenty such arms, is still refused after one more write).
