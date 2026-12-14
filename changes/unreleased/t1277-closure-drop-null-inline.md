### Changed

- **Releasing a lent closure costs nothing** (AGORA-1277). A closure read out of a container and only called stays lent in its binding, so the binding's release at the end of its scope is of NULL. That release was a call into the runtime's `nurl_closure_drop`, 10 M times in bench/captured_closure_queue. A module now defines `nurl_closure_drop` as an inline NULL test in front of a new runtime entry, `nurl_closure_drop_nonnull`, as it does for `nurl_free`.
  - bench/captured_closure_queue: 372.4 M → 322.4 M instructions (C: 229 M), same output.
  - bench/README's note that NURL copies the closure's environment on every call was stale and is corrected.
