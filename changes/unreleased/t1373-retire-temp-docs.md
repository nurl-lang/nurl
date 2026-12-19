### Removed

- **Plan, handoff and audit documents** (AGORA-1373).
  `docs/HARDENING_PLAN.md`, `docs/SOUND_COMPLETE_PLAN.md`,
  `docs/improvements_for_v1.md`, `docs/dev/V1_HARDENING.md`,
  `docs/dev/V1_HARDENING_HANDOFF.md`, `docs/dev/ENGINE_AUTHORITY_BLOCKED.md`,
  `docs/dev/PROPOSAL_CORE_IR.md`, `docs/dev/ELABORATION.md`,
  `bench/genacc/RESULTS_old.md`, `bench/genacc/primers/nurl_old.md` and
  `tooling/vscode-nurl/vsc-extension-quickstart.md` are deleted. The
  ownership guarantee they planned is stated in `docs/MEMORY.md`; the core
  IR and ownership engine design is ADR 0004 (`docs/adr/0004-ownership-engine-over-core-ir.md`),
  the decision not to emit stack-lifetime markers is
  ADR 0005 (`docs/adr/0005-no-lexical-stack-lifetimes.md`), and the open
  release work, the elaboration design and the engine's remaining stages
  are in `ROADMAP.md` ("Release readiness", "Compiler architecture").
