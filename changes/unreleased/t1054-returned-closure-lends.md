### Added

- **A closure returned over a parameter its function only borrows certifies (AGORA-1054, part 5)**: for example `@ mk String tag → ( @ i i ) { ^ \ i x → i { ^ + x ( string_len tag ) } }`. nurlc's environment holds such a capture as the parameter's handle and never copies or releases it (`__capture_lends`), so the closure is a view of the caller's value.
  - The translation now says so. The code reads its capture as a slice. The literal packs `.view` of the parameter. The function's result holds that view (`rholds`, from the summary's `retclo`). This is in `__lend_caps` / `__rholds` in `packages/nurl-cert/src/tolean.nu`, and `C.Elab.lendCaps` / `retHolds`.
  - Before, the translator packed the borrowed parameter itself into the environment, and the checker refused it.
  - The verified checker then treats the closure as a view: a caller that frees the argument and calls the closure afterwards is refused, as nurlc refuses it.
  - `closure_in_a_scoped_block_named_like_an_outer_closure_releases_its_env` now certifies, with `Cert.elab`. `tools/ncore/elab/clo_returned_lends_its_capture.nu` is one more program the Elab parity sweep must match.
  - The core IR's `CORE_VF_ENVOWN` flag is set on such a capture although nurlc does not copy it in. The translation decides by the capture's source, as nurlc does.
