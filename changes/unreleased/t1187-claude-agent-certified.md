### Added

- **`examples/claude_agent.nu` certifies, conditionally** (for AGORA-1187). Before, it was unsupported. Each step below is a translator rule, checked by the verified checker:
  - **A recursive value a library function changes in place is its caller's owner, taken `inout`**, as a `Vec` is (`__mode`). That covers json_arr_push's and json_obj_set's `Json`. The change is no change through a borrow (`__lib_nothru`, `__rec_enum`), so the stdlib's Json builders and the program's run_tool are no through-changing functions, and a caller may hand them lends of its own memory. A caller that hands such a parameter only a lend is refused, as before.
  - **Raw text a translated body hands back pointing into its parameters** (`retptr`, e.g. input_str's `json_str_data` of a payload): a view of each, at every kind a call's result composes (`.view`, `.self`, `.inner`, `.share`, `.own`). Before, only a stub stated such a view. More dependencies make each caller more conservative, and the checker verifies the body's result against them (`resEndB`). A library body handing back such text (json_str_data) is now checked rather than stubbed, so a program that assumes nothing else has every function proved. Before, it was accepted conditionally.
  - **A parameter taken over (`sink`) handed back is a move, not a lend** (`__lends_sink_only`): truncate_for_model's `^ src` beside a fresh String is an owned result on every call.
  - C.Elab stays stricter on each of these. It takes no recursive type and no retptr body, so it answers no term, and `elab_parity` reports 0 differences.

### Changed

- **The translator finds the functions that may call a closure in one pass** (`__clo_callers`, AGORA-1293's least set). It reads each call once, groups the callers by callee and marks callers from a worklist. Before, it rescanned every word of every unmarked function on each round. The answer is the same: the translation of each of the 71 examples is byte-identical. Instructions to translate: jira_manager −10.4 %, claude_agent −8.7 %, find −2.1 %, json_basic −1.2 %.
