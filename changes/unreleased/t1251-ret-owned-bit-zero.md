### Fixed

- **tv reads the run-time ownership bit a callee publishes** (AGORA-1251, part 1). A call whose raw result nurlc hands over per call is followed by `nurl_ret_owned_get()` and a `select` between the result and `null`. tv took that `select` as a run-time hand-over whose owner it could not know. It now reads the callee's own body. If the callee publishes "not owned" (0) as the last call before each of its returns (`__nurl_ret_owned_pub(i1 true, 0)`, or a load of a slot of its own that is only ever stored 0), the bit read right after the call is 0. The `select` then picks `null`, and a shuttle `alloca` carries that null on.
  - `raw_strings_held_in_a_vec`'s `vec_at` result no longer makes an owner slot that A2's term does not have.
  - 18 false "value leaks" mismatches in the example bundles (`vec_with_cap_packed__Json`, `vec_split_off_packed__Json`) are gone: their callee, `__vec_pack_new`, publishes 0 on every return. Validated: 50,891 → 50,910 over the bundles, 50,949 → 50,968 over the examples. No function validated before is lost.
  - New probes `tv_ret_owned_bit_published_zero.llir` (validated) and `tv_ret_owned_bit_published_one.llir` (a hand-over, as before).
