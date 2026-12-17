### Changed

- **nurlc follows a closure a combinator hands back to the literal it is** (AGORA-1334, for AGORA-1319).
  - **Before.** A call's result of a closure type was a closure nobody here follows (`*`, agora #686's node). A call through it was taken to leave every argument keeping a view of every other, so the caller's summary said `vholds=:0>1`. chaotic-showcase's parser state was taken to keep a view of its expression arena through p_atom, p_term and p_expr.
  - **Now.** Each function records the closures it hands back (`retclom##f`): the literal written there, or a binding's node. A call of one that has compiled, and hands back only such closures, binds its result to them, so a call through the result asks what they may run. One that may hand back a closure nobody here follows still gives `*`.
  - **Still as strict.** A closure cannot give its own `inout` parameter a view (the rule is unchanged), so a closure's code leaves none; a combinator handing back one that tries is still refused.
  - **A call that answers no `retclom`.** A keyword call, or an intrinsic, leaves `gen_call` before its callee's `retclom` answer. Its result is `*`, never the answer of the call compiled just before it.
  - **Tests.** `compiler/tests/combinator_closure_called_on_inout_args.nu` and `compiler/tests/keyword_call_takes_no_earlier_calls_closure.nu`, with their summaries checked by `core_ir.sh`.
  - Compile time is unchanged (nurlc self-compile, 4 rounds: 5.83 s → 5.84 s, within noise).
