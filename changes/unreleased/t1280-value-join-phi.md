### Added

- **Phase D follows a value join of owned values** (AGORA-1280). When a value-producing `?` joins two arms' fresh owned values, nurlc's code joins them with a `phi`. That `phi` is the core IR's join temporary, the owner declared before its value (AGORA-1257). tv refused such a function ("returns an owned value that the walk does not track").
  - nurlc, under `--slot-names`, notes the `phi` as the join's temporary: `; nurl.slot %rN #<id> <line>`. It is a comment, so the code does not change.
  - tv reads a noted owning `phi` whose values are all fresh call results as the join's slot. Each arm's value moves into it on its edge (`copy`, then `off` of the arm's value), as the arm's `assign` does. A conditional branch into such a `phi` is refused. Any other `phi` is read as before.
  - tv now tracks a call's owned result (not raw text) from the call on: a raw free, copy or destructor call on it before anything takes it up is refused. Before, tv validated a function that freed such a result raw and then handed it back.
  - `owner_declared_before_its_value`'s `pick` is now proved-path-model. Over the examples compiled by this nurlc, 8 more functions validate, and none is lost. Over the examples' bundles, every answer and reason is the same.
