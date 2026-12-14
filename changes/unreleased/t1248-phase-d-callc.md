### Added

- **Phase D embedding covers calls through a closure package (`D.Tie.SK.callc`)** (AGORA-1248). `.callc x c j σ zs s` is read by `SK.ofStmt` and lowered on its interface `P[σ]` (the `sink` arguments among `zs` per `sig.params.tail`, the result per `sig.resOwn`, `LowK.callc`), and A2's `Step.callc` (the code's inside under the environment's binding in a frozen node) is simulated by `stepK_low_hl` (`callc_lowK`): the package is opened with `A2.open_pkg`, its code implements the interface, and the call's start is related to the journal with registers padded at the receiver and the captures (never `sink`). The returned call's wrapper closes as `SK.wrapEnd`. `EmbE.callc`, `embBX`'s `callc` clause and its soundness; `formal/check.sh` complete, `[propext, Classical.choice, Quot.sound]` only. `tv_embed.nu` reads `.callc` (`.callcE`, an environment handed over, stays unread). The mains of `clo_called_in_a_loop`, `clo_changes_a_captured_vec`, `clo_no_captures_two_arguments`, `clo_number_capture_called` and `clo_string_captured_and_read_after`, and `clo_two_captures_passed_to_a_function`'s `twice`, now kernel-check `Cert.drops_embedded`.

### Changed

- **`D.Tie.SK.CallsHl` of a closure call in flight (`mid`) and its wrapper's closing (`wrapEnd`) no longer asks the receiver slot to be no register** (AGORA-1248): removing the binding needs only that it is no caller slot (`FrameRelR.remove`), and registers are not bounded by the store. `SK.callsHlB` drops the check with it.

### Fixed

- **Windows process probe: a killed build's teardown is not a running build.** A process killed with its job closes its handles, the inherited build hold among them, before its process object is signalled, so `test_a_held_build_lock_outlives_a_killed_runner` could see the first build as running (`other-running=1`) during that teardown; the probe waits up to 2 s for it to end.
