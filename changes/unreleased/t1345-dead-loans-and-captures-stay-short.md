### Performance

- **nurlc: the ownership engine no longer keeps O(n²) words for a function that writes one String in n arms, or makes n capturing closures** (AGORA-1345, the rest of AGORA-1331). Two causes:
  - **The set of ended loans grew with every earlier write.** A `?` whose arm assigns a binding has a value, a statement temporary that lends the binding. Its `drop` changed nothing in the engine's state when it was not owned, so the temporary held its loan until the function ended. Every later write to the binding ended that loan, and it stayed in the set of ended loans because a value still held it. Each version of the set was kept in the sequence store: O(n²) words. Such a temporary is gone at its drop now, as an arm's carried temporary already was. Its loans are then cut from the set at the arm's end (`scope_end`), and the next write to the binding finds them still on the binding's chain and ends them again, all at once. So the batch an effect ends is cut to the loans some value still holds, and those a loop walks, before it joins the set (`__dd_keep_held`). This applies only past `DD_KEEP_MIN` (64) loans, where the walk over every value costs less than the words it saves, and keeps what `scope_end` would keep. A loan no value holds is read by no check: a finding is a value's use of a loan it holds.
  - **The loans closures captured were a set, copied for each closure** (`g_fc_cap_loans`). It was only asked whether a loan is in it. It is a mark on the loan now (`el_cap`, `el_cap_add`), as `g_el_rely` is, reset with the function's loans. The marks are as long as the last loan marked, so a function that makes no closure grows none.

  The two shapes from AGORA-1331, from 2 000 to 4 000 statements:

  | shape | before (2 000 → 4 000) | after (2 000 → 4 000) |
  |---|---|---|
  | a String given a new value in n arms | 0.60 s / 44 MB → 2.28 s / 113 MB (×2.5) | 0.37 s / 27 MB → 1.09 s / 47 MB (×1.7) |
  | n capturing closures handed to one `sink` | 0.75 s / 70 MB → 2.32 s / 162 MB (×2.3) | 0.71 s / 55 MB → 2.00 s / 101 MB (×1.8) |

  The output is byte-identical over the corpus (7 950 files), the bootstrap reaches its fixed point, and the memory model and its proof are unchanged. `unsafe` is unchanged (754). Instructions: self-compile −0.081 %, bench/http_server.nu −0.002 %, examples/async_http_server.nu +0.001 % (+54 K, of which +37 K is libc's `strstr`/`strchr` on data at other addresses). Peak heap on the self-compile is the same to the byte (massif, exact peak: 204 899 406 B); peak RSS is equal within noise. Tests: `strings_reassigned_in_many_arms.nu` and `diag_view_ended_after_many_arms.nu` (a view of the String, taken after eighty such arms, is still refused after one more write: that batch is cut).
