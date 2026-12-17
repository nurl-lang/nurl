### Changed

- **`F.Frame` states that a function keeps its store's block bounds** (AGORA-1296). Given a store whose blocks lie below its next fresh address and own only addresses below it (`F.BlkNone`, `F.BlkBelow`), a function leaves one with the same of its own. This strengthens every `F.FnRel`; no statement is weakened, and nothing is admitted or axiomatised. A caller can then use the block premises past a call, where before only its `F.BlkFrom` came back. Every loop's relation states the same of its rounds.

  `nurl-cert fmodel` proves the new clause for every body with the `bnd_frame` tactic: through literals' blocks below the next fresh address, sweeps, and the bounds each call, loop round or induction hypothesis hands back. `call_bnd` applies those, finding each hypothesis by its variable, since a second call's frame has the first's name.

  Over the whole `fmodel` corpus, 26 models and 19 equations prove (`fib` included), with 0 refused by the kernel and 26 binaries agreeing.
