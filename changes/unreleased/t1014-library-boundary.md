### Added

- **Library-boundary summary refinements & table (`formal/B/Summaries.lean`, `formal/B/SUMMARIES.md`, AGORA-1014)**:
  22 Phase B → A2/A3 refinement theorems (`B.vec_*`, `B.slice_*`, `B.string_*`, `B.chan_*`) and a machine-readable 40-row `B.summaryTable` (22 `proved`, 18 `assumed`) checked for completeness against `C.Elab` in the Lean kernel (`formal/Check.lean`) and in CI (`tools/cert_summaries.py --check`).
- **`nurl-cert` per-summary ledger rows and verification (AGORA-1014)**:
  `certify` and `verify` load `B.summaryTable` directly from `formal/B/Summaries.lean`, emit one `lib-summary:<name>` ledger row per library summary used by the program (adding `assumed`/`model` rows to `M.*` claim `premises`), and fail closed on any summary missing from the table or tampered in the manifest.
  - **Migration note**: Because `verify` checks the manifest's `ledger` and `claims.*.premises` verbatim, existing `nurl-cert/2` bundles issued before this change will fail verification and must be re-certified with `nurl-cert certify`.
