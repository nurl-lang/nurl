### Changed

- **`nurl-cert tv`: O(N + E) worklists for AGORA-1206 closures and scoped bare `ret_owned=str`** (AGORA-1218): replaces the quadratic whole-function fixpoint rescan loops (`raw_alias`, `jf_regs`, `raw_owncp`, `raw_mem_ld`) in `packages/nurl-cert/src/tv.nu` with a single-pass integer def-use graph and worklist propagation, and restricts bare-symbol `ret_owned=str` matching in `tv_core.nu`/`tv.nu` to declared external/runtime callees (not functions defined in the LLVM module).
