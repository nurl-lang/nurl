module

public import D.Drops
public import D.Path
public import D.Tie
public import D.TieReg
public import D.Sim
public import D.Rename
public import D.Straight
public import D.Control
public import D.CallFrame
public import D.OwnFrame
public import D.OwnStep
public import D.RecoverFrame
public import D.OwnCover
public import D.RunCover
public import D.RunCov
public import D.CallWhole
public import D.CallSim
public import D.CallRes
public import D.ExitFree
public import D.CallStep
public import D.HandOver
public import D.Embed
public import D.ForceFlag
public import D.Shadow
public import D.ShadowEmb
public import D.RangeVersion
public import D.EmbDefs
public import D.EmbCheck
public import D.EmbCert
public import D.EmbSim
public import D.EmbRun
public import D.Reach
public import D.EmbAt
public import D.EmbCall
public import D.ResHand

@[expose] public section

/-! Phase D: code generation preserves the semantics, by translation validation.

- **D2 (`D/Drops.lean`)**: straight-line drop-flag path model (`D.Op`, `D.stepC`,
  `D.checkA`, `D.validated_safe`). Every accepted straight-line path runs on a
  concrete heap with no double free, no use after free on the modeled ops, and no leak.
- **D3 (`D/Path.lean`)**: full CFG + panic-journal + read/sink/borrowed path model
  (`D.JOp`, `D.stepJC`, `D.drainJ`, `D.checkCFG`, `D.checkCFGs`). `checkCFG` makes one
  pass over the blocks and their edges against witnessed block invariants, without
  enumerating paths, and is decidable in Lean's kernel (`decide +kernel`).
  `D.checkCFG_sound` / `D.checkCFGs_sound`: every path from the entry to a return
  block (`D.PathIn`) runs with no double free, no use after release on reads, sinks
  and drops, no leak at the return, and a panic journal that at every call that may
  panic releases every live block exactly once. `D.checkCFG_prefix_sound` /
  `D.checkCFGs_prefix_sound`: every finite execution (`D.PathPre`), also one that
  stops at a panicking call, ends in an `unreachable` block or never returns,
  performs no failing step.
- **D4 (`D/Tie.lean`)**: simulation tie between D's concrete frame `(D.Fr, live)` and
  A2's per-frame semantics (`D.Tie.FrameRel`), covering fresh allocations (`letv .new`),
  unowned bindings, ownership moves into a fresh slot, explicit frees, sink handovers
  (`D.Op.clr`, and D3's `sink` followed by the `off` that clears its flag), overwrites by a fresh
  allocation (`assign x (.new t)`), early exits (`A2.ExitAt` / `wrapScopes` / `UnwindN`), and panic unwinding
  through the journal (`A2.Step.scopeP` / `UnwindP` ↔ `D.drainJ`: the blocks released
  are the frame's live ones, in any order).
- **D4b (`D/TieReg.lean`, AGORA-1079 step 1)**: the extractor's register slots in the tie.
  `D.Tie.FrameRelR` relates the frame with its registers wiped (`D.Tie.scrub`) to the A2
  store; the `tie_*` lemmas stated over a run of `D.Op`s lift to it (`D.Tie.tie_lift`;
  not `D.Tie.tie_sink_jop`, whose `sink` is a `D.JOp`), and the shapes the extractor
  emits keep it: a load through a register (`D.Tie.tie_reg_read`, of a lent block
  `D.Tie.tie_reg_read_lent`), a `sink` handover through one (`D.Tie.tie_reg_sink`), a
  borrowed parameter's block (`D.Tie.tie_lent`), the release at a scope's end through
  one (`D.Tie.tie_reg_drop`, with the dead slot's flag cleared: the sequence leaves it set), and the panic journal (`D.Tie.tie_jpush`,
  `D.Tie.tie_jforget`, `D.Tie.tie_panicPt`: where every variable that owns a block is
  registered, the drain releases each live block once). The composition with
  `D.checkCFG` is the task's next step.
- **D5 (`D/Sim.lean`, AGORA-1079 step 2a)**: the relation survives what ends each A2 step.
  Every step of `A2.Steps` ends with the marking sweep and the settling of its orphans,
  and a panic no frame catches with `Mem.sweep`; the D frame runs no operation for them.
  On a store whose heap is in order (`A2.HeapOK`) a sweep from any roots keeps
  `FrameRel` and `FrameRelR` (`D.Tie.frameRel_sweepR`, `D.Tie.frameRel_sweepDR`,
  `D.Tie.frameRelR_sweepD`, `D.Tie.frameRelR_sweep`): it frees only what a removed
  block's payload owns, which no owned tree holds (`A2.HeapOK.notPay`). With no orphan
  settling is the identity (`D.Tie.settle_of_noOrphan`), so a relation a step's D
  operations leave holds at the step's end (`D.Tie.frameRelR_step_end`,
  `D.Tie.frameRelR_panic_end`). A slot past its scope's end is dead: `D.Tie.FrameRelD`
  relates the state with the dead slots wiped, every tie chains on past a scope's end
  (`D.Tie.tie_dead_lift`), and the release at a scope's end leaves the slot dead in the
  state it returns (`D.Tie.tie_dead_drop`).
- **D6 (`D/Rename.lean`, AGORA-1100 step 2b)**: a graph read through an injective slot map.
  The extractor numbers slots in IR order; A2 numbers variables as the core IR does.
  `D.SlotMap` (emitted per function in each bundle's `Drops.lean`, from nurlc's
  `--slot-names` notes) gives each slot a number: below `nv` the A2 variable the emitter
  tied it to, from `nv` up a number of its own (a register, or a slot it tied to none).
  What Lean checks is only that the map has no repeats (`D.Lowers`), which makes it
  injective (`D.SlotMap.inj`); that a number below `nv` is the right variable is the
  emitter's claim, not checked yet (steps 2c and 3 tie it to A2's frame through `D.Tie`).
  An injective renaming changes no run (`D.runJC_ren`, `D.runJCPre_ren`): the renamed
  graph's paths are the renamed paths (`D.PathIn_ren`, `D.PathPre_ren`), so what
  `D.checkCFGs` proved holds of every renamed graph (`D.checkCFGs_lowered`,
  `Cert.drops_lowered`) with no second check.
- **D7 (`D/Straight.lean`, AGORA-1100 step 2c-i)**: the simulation of a straight-line body.
  The fragment `D.Tie.SL` (`skip`, `seq`, `letv` of a fresh vector, of an expression or of a
  variable, and the run-time `scope` a `letv` opens) lowers to one list of D operations
  (`D.Tie.SL.low`), in the order A2 runs them. One A2 step consumes a prefix of it from a
  frame related to the store before into one related to the store after (`D.Tie.step_low`,
  from `tie_letv_new`, `tie_letv_unowned`, `tie_letv_move`, `D.Tie.tie_letv_copy` and
  `tie_dropSlot`; a `.var` binding is `copy x y; off y` whether the run moves an owner or
  copies a value no one owns). So a whole run that ends runs the whole lowering: without
  the sweep (`A2.Steps0`, `D.Tie.steps0_low`) and with it (`A2.Steps`, `D.Tie.steps_low`:
  after each step the marking sweep keeps the relation, on a store in order, `A2.HeapOK`,
  `D.Tie.steps_low_heap`, or on one with no block, where it changes nothing,
  `D.Tie.sweepD_of_noBlk`). Both ask only that no orphan waits (A2's `reap`, which runs a
  destructor). For a well-typed body (A2's invariant, `A2.Inv`, as every run from the empty
  store keeps), a run that reaps nothing (`D.Tie.StepsNR`) runs its whole lowering with
  no other run invariant asked: the stores the sweep sees are in order by A2's own preservation
  (`D.Tie.stepsNR_low_typed`). From a store with no block (an `Arc`, a lock or a destructor value's) no run invariant
  is left to the caller (`D.Tie.steps0_low_noBlk`, `D.Tie.steps_low_noBlk`): every step keeps
  the blocks as they are (`D.Tie.step_blk`). `D.Tie.straight_witness` runs `: 0 vec_new`
  from the empty store, with and without the sweep: its lowering `[new 0, drop 0, off 0]`
  ends with no block live. Not yet covered: control flow and calls (steps 2c-ii, 2c-iii),
  among them a destructor's run when settling reaps an orphan, and the extractor's
  witness that a graph is this lowering (2c-iv).
- **D8 (`D/Control.lean`, AGORA-1100 step 2c-ii)**: the simulation of a body with branches and
  loops. `D.Tie.SC` adds `ite` and `while` to D7's fragment; a body has a lowering per path,
  `D.Tie.Low s p` (an `ite` either arm, a `while` any number of rounds and then its exit), as
  `D.PathIn` reads a graph's paths. One A2 step runs a prefix of a path: every path of the body
  it steps to, behind that prefix, is a path of the body it stepped from (`D.Tie.stepC_low`).
  So a whole run that ends runs one whole path of its body between related frames, without the
  sweep (`D.Tie.stepsC0_low`) and with it (`D.Tie.stepsC_low`), given a run invariant that
  says no orphan waits and, for `stepsC_low`, that each step's sweep keeps `FrameRel`; from a store with no block no run invariant is left to the caller
  (`D.Tie.stepsC_low_noBlk`, with `D.Tie.stepC_blk`), and for a well-typed body a run that
  reaps nothing needs no run invariant beyond A2's own (`D.Tie.stepsNRC_low_typed`).
  `D.Tie.control_witness` runs `? 1 { : 0 vec_new } {}` from the empty store. The path is the
  one some run takes, not named by the statement; calls (2c-iii) and the extractor's witness
  (2c-iv) are still to come.
- **D9 (`D/CallFrame.lean`, AGORA-1100 step 2c-iii)**: a call's frame. A2 runs a call
  inline, its body inside `.frozen z …`. What A2's `preserve` proves of the lent-out list
  (`A2.Frz`) is kept (`D.Tie.preservation_frz`) and composed over a run: without the sweep
  (`A2.Steps0`, `D.Tie.steps0_frz`), and with the marking sweep and the reaps that settle each
  step (`A2.Steps`, `D.Tie.settle_frz`, `D.Tie.steps_frz`). Applied to a frozen body's typing,
  whose frame list is `F ++ z'` (for a call `A2.Call` builds `z' = zN`), it keeps every slot of
  `z'`. `FrameRel` reads the store only through its slots and the liveness of what they own,
  which A2's invariant keeps (`HeapOK.alloc`), so a run that keeps the slots of `S ⊆ F` keeps
  the D frame related, unchanged (`D.Tie.frameRel_frame`, `D.Tie.steps_frameRel`): no lemma
  about where the callee allocates or frees is needed. A slot a call changes in place (an
  `inout` argument, a root a closure or view changes) keeps the same D block, now standing for
  its new value, as long as it owns a value exactly when it did (`D.Tie.frameRel_reown`), which
  an owning, live entry gives (`D.Tie.owns_of_entry`). A typed run that ends owns a value at
  every binding its output context holds owning and live (`D.Tie.steps_owns_end`, through
  `D.Tie.skipT_live`); a call body's output context holds every `inout` parameter live
  (`A2.FnOK`). A2's run-time frozen node of a call records its `inout` arguments, and its
  typing holds them owning and live in the body's output (`A2.CallH.inout_end_live`), so once
  the body has ended each owns a value (`D.Tie.frozen_io_owns`). A call's first step is, on
  the caller's D frame, a `sink` and an `off` of each `sink` argument (`D.Tie.letcall_frame`).
  An owned result's move to the caller's binding is a fresh D block for it (a borrowed
  one, `fn.resOwn = false`, is copied and owns nothing) (`D.Tie.frameRel_new_owner`,
  through `D.Tie.frameRel_mk`). A frozen node's typing lends none of its `inout`
  arguments (`A2.CallA.inout_notF`), and a `recover` frame's body lends every older slot but
  its result, so no frozen node inside a `recover` frame records a slot of the frame's caller
  (`D.Tie.catchR_frozen_io`, `D/RecoverFrame.lean`): a caught panic abandons none that holds
  one. The composition of a whole call, from these pieces, is still to come.
- **A lent call result's binding (AGORA-1126, `D/CallRes.lean`)**: a call whose callee's
  result is borrowed (`fn.resOwn = false`: its summary lends an argument back whole) leaves
  its binding owning nothing (`D.Tie.XInv.end_owns`), so its drop flag is down in every related
  frame (`D.Tie.XInv.end_flag_down`), and its scope end releases nothing
  (`D.Tie.tie_dropSlot`'s borrowed case). nurl-cert reads the binary's slot for it as a view
  slot: no drop flag and no slot of the graph, so no path of the graph releases it or hands it
  on, and a release of it in the binary is refused (unsupported, or a failing step where it
  names a value the walk follows). A view of one argument names that argument's value, so a
  read through it is a read of that value (`D.Tie.tie_reg_read`), which fails once it is
  released. A view of several (a summary that lends more than one argument whole, `pick a
  b`) is the same view slot: `end_flag_down` needs only `fn.resOwn = false`, not which
  argument the result is. Which one it is the binary decides at run time, so nurl-cert reads
  it as a read of every one it may be (a `tie_reg_read` of each), and refuses it once any may
  be released. That is never weaker than the one read the run makes. A borrowed slot that
  paths give views of different blocks holds a view of each, read the same way, where the
  paths' drop states join; where they do not, nurl-cert refuses the function (`unsupported`).
  A value forwarded through a one-argument lender (`fwd q`) is a view of each of them too. The callee's side: a function whose summary lends its result whole is proved only
  if each return reads a block it borrows (`D.Tie.tie_reg_read_lent`), never hands one on.
- **D/HandOver.lean (AGORA-1100, step 2c-iv)**: a call's `sink` loads ahead of its sinks.
  `D.Tie.sinkOpsR` hands each argument over in one go; `D.Tie.loadsR` puts each argument's
  load ahead of the call and `D.Tie.sinksR` every sink at the call. A sink on a register then a
  load on other slots may swap in that direction (`D.Tie.swap_step`), so a
  run of `sinkOpsR` that succeeds is a run of the loads then the sinks, with the same result,
  when the registers are distinct and none is an argument (`D.Tie.sinkOpsR_split`).
- **D/Embed.lean (AGORA-1100, step 2c-iv)**: a body's lowering inside the extracted graph.
  `D.Tie.Walk cfg P os Q`: from a position (a block and an offset) the graph runs exactly `os`
  and stands at `Q`; a walk from a block's start is a finite execution (`D.Tie.Walk.toPathPre`),
  the paths `D.checkCFG_prefix_sound` covers. The call step's lowering `D.Tie.LowK P own rv` is
  an ideal one (loads ahead of the call, sinks at the call, an owned result through
  its register, `D.Tie.resOpsO_run`), with each binding's own bit the drop flag `own` gives
  it: `D.Tie.SK.Calls` asks that `own` agree with the body, and `D.Tie.RelK` carries
  `D.Tie.OwnAgree`, so the run takes the path `own` names. A2's invariant fixes a slot's own bit
  by its binding's mode (`D.Tie.ownBit_iff_mode`). `D.Tie.Emb` places the body in the graph,
  and `D.Tie.Emb.sound` shows every way through it is a walk from where the body starts to
  where it ends; so a run's lowering is a finite execution of the graph
  (`D.Tie.LowK.pathPre`). The positions are checked by evaluation: `D.Tie.wk` searches a walk
  within a bound (`D.Tie.wk_sound`), and `D.Tie.embB` checks positions for a body
  (`D.Tie.EA`) against the graph (`D.Tie.embB_sound`). A source statement's body
  shape is read off A2's term (`D.Tie.SK.ofStmt`, `D.Tie.SK.ofStmt_sound`), with the
  statement forms nurl-cert's `tolean.nu` builds a body from (AGORA-1127): a block, left by
  an exit or at its end, the result's assignment (`D.Tie.SK.block`, `D.Tie.SK.exit`,
  `D.Tie.SK.assignExpr`, `D.Tie.SK.assignVar`), and a loop with no condition, left by an
  exit, which is `while T` and the control flow of a for loop (`D.Tie.SK.loop`,
  `D.Tie.LowK.loopRound`, `D.Tie.LowK.loopX`, `D.Tie.loop_lowK`), and a push of an element
  that owns nothing into a `Vec` an owning slot holds, which runs no operation: the slot keeps
  its block, now holding one more element, maybe in a new buffer (AGORA-1130: `D.Tie.SK.push`,
  `D.Tie.LowK.push`, `D.Tie.push_lowK` over `D.Tie.relK_reval`). A match arm's payload, lent
  from the enum it matches, is a lent binding as a field read is (AGORA-1196: `D.Tie.Lend.getl`,
  `D.Tie.Lend.getr`, through `D.Tie.letLend_lowK`). A `vec_free` of the `Vec` an owning slot holds hands
  its block over through the register the graph loads it into, as a `sink` argument's, and
  leaves the slot as a move out does (AGORA-1196: `D.Tie.SK.free`, `D.Tie.freeOps`,
  `D.Tie.LowK.free`, `D.Tie.free_lowK` over `D.Tie.tie_reg_sink` and `D.Tie.frameRelR_alloc`). These are forms, not every
  emitted body: a for loop binds its element through a view (`.view`, `.sat`) or `withElem`,
  which `SK.ofStmt` does not read yet. `D.Tie.LowK` is indexed by how a way ends, normally or by an exit
  that leaves `n` blocks besides the innermost (`D.Tie.LowK.blockX0`, `D.Tie.LowK.blockX`).
  D/ExitFree.lean: `D.Tie.exitFree` holds of a statement with no exit outside a frozen frame,
  and every step keeps it (`D.Tie.Step.exitFree`); `D.Tie.SK.WF` asks it of a call's inside
  and a destructor frame, so no exit reaches into them, and a body that unwinds is
  `D.Tie.DeadX`, which no exit leaves. Still to come
  (step 2c-iv, AGORA-1130): relating `LowK` to the graph nurl-cert emits, which differs from it
  in order and in which operations it has, so `embB` accepts no extracted function yet; then
  nurl-cert emitting the positions and the maps.
- **D/Shadow.lean (AGORA-1130, step 2c-iv)**: the emitted order against the ideal one.
  `D.Tie.Ag J K a b`: two states agree but on the values and drop flags of the slots `K`, and
  on the journal when `J`. `D.Tie.Shadow J K Z p q K' Z'`: the emitted operations `q` shadow
  the ideal ones `p`, with `Z` the slots whose flag is off on the ideal side (`D.Tie.Off`,
  followed through each operation by `D.Tie.JOp.zs`, `D.Tie.zs_step`). An operation runs on both sides when it reads no slot of `K`, and one that
  makes its slot afresh makes it agree again (`D.Tie.both_step`). A quiet operation (`copy`,
  `off`, `put`, `read`, a panic point, a journal operation when the journal is not compared)
  runs on one side only, and its slot joins `K` (`D.Tie.quiet_step`). A registration moves
  ahead of an operation that does not touch the journal (`D.Tie.jswap_run`).
  `D.Tie.Shadow.run`: when both runs succeed from agreeing states (the checker gives the
  emitted run's success, `D.checkCFG_prefix_sound`), they end agreeing but on `K'`.
  `D.Tie.shadowB` decides a shadow in one pass (`D.Tie.shadowB_sound`).
  `D.Tie.frameRelR_shadow`: an ideal run that ends in `FrameRelR` is shadowed by an emitted
  run that ends in it once its registers are cleared (`D.Tie.regsOff`, one `off` each,
  `D.Tie.runJOps_offs`) and its dead slots wiped (`wipeSt`; a scope end's `dropForce` leaves
  the slot's flag set where the ideal run has it off, `D.Tie.frameRelR_end`,
  `D.Tie.frameRelR_wipe`), with the journal the ideal run's, or empty where the journal is
  off.
  This covers a call's sinks back to back with the registers cleared later, a panic point only
  at a call that may panic, a borrowed argument read through a register, no journal operations
  where the journal is off, and a registration ahead of the slot's `new`, each checked on the
  shapes AGORA-1130 observed. A scope end runs `dropForce` while the slot still owns and nothing
  once it has been handed on. Both are static. The checker takes `dropForce` only on a slot whose
  abstract state is `live`, whose flag its invariant sets (`D.stepAbs_dropForce_flag`), so every
  `dropForce` of a finite execution of an accepted graph runs on a set flag (`D.runJCPreF`,
  `D.checkCFG_prefix_flags`, D/ForceFlag.lean); `Shadow`'s `force` pairs the ideal `drop x` with
  the emitted `dropForce x`, which free the same block (`D.Tie.dropForce_step`;
  `D.Tie.Shadow.run` takes the emitted run's `runJCPreF`). A slot handed on had its flag cleared
  by the move (`off`) and nothing set it again, so it is in `Z`, where the ideal `drop` changes
  nothing (`D.Tie.drop_off_id`) and `Shadow`'s `gone` leaves it out of the emitted run.
  `D.Tie.stepsK_emitted`: a whole run of the body (`stepsK_low`'s), from a frame related to the
  graph's entry state, ends related to an execution of the emitted graph once its registers are
  cleared and its dead slots wiped, if the graph has an execution from its entry that shadows each lowering; that
  execution runs by the checker's verdict (`D.Tie.runJOps_of_runJCPreF`).
- **D/ShadowEmb.lean (AGORA-1130, step 2c-iv)**: the emitted shapes inside the extracted graph.
  `D.Tie.ShRun` reads `Shadow` over runs, between what two positions promise (`D.Tie.SZ`: the
  slots that may differ, and those whose flag is off on the ideal side); it composes
  (`D.Tie.ShRun.append`) and weakens at both ends (`D.Tie.ShRun.weaken`). `D.Tie.EmbE` places
  each chunk's emitted operations along a walk of the graph, shadowing its ideal chunk from what
  the position before promises to what the position after does; a loop's head makes its own
  promise, which the position it is entered from keeps and each round returns to, and a branch's
  arms promise the same at the join, an empty arm by giving up promises (`D.Tie.EmbE.skip`).
  `EmbE` carries the blocks around each point (`D.Tie.XS`): a block's end is where an exit of
  it lands (`D.Tie.EmbE.block`), and an exit's emitted operations shadow the ends of the scopes
  it leaves (`D.Tie.exitOps`) along a walk to its target (`D.Tie.EmbE.exit`,
  `D.Tie.EmbE.sound_out`, `D.Tie.embBX_sound`; AGORA-1127). A loop with no condition has a
  `while`'s head and no edge out (`D.Tie.EmbE.loop`). A scope whose body cannot end
  normally (`D.Tie.SK.noNormal`, `D.Tie.LowK.ne_none_of_noNormal`) needs no walk for its
  normal end; its exits carry its end (`D.Tie.EmbE.scopeX`). `D.Tie.EmbE.sound`: every
  lowering of the body that ends normally (`LowK … none p`) has a walk from where it starts
  to where it ends whose operations shadow it (a `ShRun`, not the indexed `Shadow` that
  `stepsK_emitted`'s `hem` names); `D.Tie.EmbE.sound_out` also covers every lowering that
  takes an exit, with a walk to the exit's recorded target. `D.Tie.embBE` checks an embedding by evaluation
  (`D.Tie.chunkB`: a walk and a shadow per chunk; `D.Tie.embBE_sound`), each promise
  carried as masks (`D.Tie.SM`, the bits of a number per set of slots): the shadow
  is `D.Tie.shadowM`, `D.Tie.shadowB` on masks (`D.Tie.shadowM_toMask`). `D.Tie.stepsK_emb`
  reaches `stepsK_emitted`'s conclusion through `ShRun`: with such an embedding from the graph's
  entry (no slot differing there, any slots promised off, as every flag starts off), the
  checker's verdict on every path from the entry (`hchk`), every slot that may differ at the end
  a register or off on the ideal side (`hKC`), and the journal compared or never registered
  (`hJ`), a whole run of the body ends related to an execution of the emitted graph once its
  registers are cleared and its dead slots wiped. `embBE` takes no register set, so `hKC` is
  checked apart from it. A scope end of a slot handed on has no emitted operation: the positions from the
  move to the scope end promise its flag off (`Shadow.gone`). `D.Tie.stepsK_cert` is
  `stepsK_emb` with every premise on the graph a boolean a certificate decides: the checker's
  verdict (`D.checkCFG`, which gives `hchk` by `D.checkCFG_prefix_flags` and the entry block by
  `D.Tie.checkCFG_entry`), `embBE` from the entry (any slots promised off there), `D.Tie.endB` (`hKC`) and `J ||
  D.Tie.noJpushB` (`hJ`). `D.Tie.stepsK_lowered` takes it through the slot map nurl-cert
  already emits (`D.SlotMap`, `D.Lowers`): the checker's verdict on the extracted graph carries
  to the graph renamed into the body's variables (`D.Tie.runJCPreF_ren`,
  `D.Tie.checkCFG_prefix_flags_ren`), the booleans are decided on that renamed graph, and the run
  found is an execution of the extracted graph, renamed.
- **D/EmbCert.lean (AGORA-1127)**: those booleans as a certificate decides them. nurl-cert's
  `Drops.lean` records, per validated function whose body `D.Tie.SK.ofStmt` reads, what the
  extractor decides and the term does not say (`D.Tie.FnEmb`: the drop flag per variable, the
  register of an owned call result, each call's registers, the positions `D.Tie.EAE`, the end
  and the registers), and decides `D.Tie.FnEmb.ok` against what a call of the term runs and
  the graph read through its slot map (`D.Tie.embCfg`) with one `decide +kernel` per function.
  What a call runs is the body inside its parameters' scopes (`D.Tie.fnRun`, A2's `wrapParams`):
  a `sink` parameter's drop at the return is that scope's end (`SK.scope`), an `in` parameter's
  the end of a borrow (`D.Tie.SK.rbind`, lowered as a borrowing slot's end, `LowK.rbind`;
  `D.Tie.rbindEnd_lowK` proves A2's `rbindSkip` against it). The body starts where the
  parameters have arrived: the record's `k0` operations open the entry block (an `in`
  parameter's `lent p`, a `sink` one's `new r; copy p r; off r`), and `D.Tie.preB` checks that
  they are a walk from the entry whose run leaves the slots promised off there off.
  An exit may land at a point alike to its target (`D.Tie.AtEq`, `D.Tie.RetEq`: in blocks
  with no successor, both returning or both not, with the same operations left; record
  `EAE.exitAt`, checked by `atEqB`): nurlc gives each early return its own block. A walk from
  either of two alike points runs the same operations (`D.Tie.Walk.atEq`), so `EmbE.sound`
  ends at a point alike to the body's end (`EOut.move`), and such a point is a returning end
  when the end is (`D.Tie.RetAt.atEq`).
  A branch whose second arm panics (a bounds check nurlc makes inside a call, with no branch
  in the graph) places its first arm from where the branch starts (`EmbE.iteP`, record
  `EAE.iteP`): no lowering runs through a panic, so the second arm needs no way of its own.
  A branch on a literal (`.ite (.lit k) a b`: nurlc prints `if T` / `if F` for a condition
  the code branches on alone, and folds the branch) places only the arm A2 takes from where
  the branch starts (`EmbE.iteL` for `k ≠ 0`, `EmbE.iteL0` for `0`; record `EAE.iteL`).
  `LowK.iteT` and `iteF` carry `Expr.mayT` / `Expr.mayF` (`Expr.mayT_of_eval`): the ideal
  lowering takes no arm a literal rules out, so the arm not placed needs no way of its own.
  `D.Tie.FnEmb.ok_sound` gives the body, that start, its embedding (`EmbE`) to its end `C`,
  the record's end (`D.Tie.FinAt`, decided by `D.Tie.finB`): with no hand-over `C` is the end
  of a returning block (`D.Tie.RetAt`: a block with no successor that returns, as
  `D.PathIn.ret` ends a path, decided by `D.Tie.retAtB`); with one (`fin = some (q, C')`, an
  owned result's, AGORA-1271) the body ends at `C` and the hand-over `q` walks on to `C'`,
  the end of a returning block. It gives the booleans `D.Tie.stepsK_lowered_at` takes:
  `stepsK_lowered` from that start, the frame related to the state the arrival leaves, the
  execution found the arrival and then the body's (`D.Tie.stepsK_emb_at`). A function whose body `SK.ofStmt`
  does not read, or that nurl-cert finds no positions for, gets no such claim. A record writes
  each position's promise as masks (`D.Tie.SM`) and the entry's and the end's sets as
  `D.Tie.ofMask` of one: one numeral for Lean to read, not a list of slots.
  The record also checks what the run theorem asks of the body's calls and bindings
  (`D.Tie.SK.callsB`, sound for `D.Tie.SK.Calls` by `D.Tie.SK.callsB_sound`): each binding's
  own bit, each call's registers one per argument, distinct, among the registers `R` (a
  register nurl-cert makes for an argument passed with no copy included), each `sink` and
  in-frame `inout` call argument drop-flagged, and each owned call result's register among
  `R` too. Heapless compound value bindings (`.pair`, `.pack`, `.inl`, `.inr`, `D.Tie.Make`,
  `D.Tie.SK.letMake`, AGORA-1194) lower to `put x` when `own` is false on the binding and its
  operands (`D.Tie.letMake_lowK`, `D.Tie.tie_letv_heapless`), and `D.Tie.startB` accepts a
  heapless owned return slot (`resOwn = true`, `own = false`), under the refined `FrameRel` /
  `JReg` / `OwnAgree` / `KOA` / `CovA` invariants.
- **D/EmbSim.lean (AGORA-1100)**: `D.Tie.FnEmb.Holds.sim` runs a record. With the
  certificate's graphs' check (`D.checkCFGs`) and maps' (`D.Lowers`) it gives the prefix of
  the entry block that is the parameters' arrival and the state it runs to; and every run of
  the function's body that ends, from a store related to that state (`FrameRelR`, `JReg`,
  `OwnAgree`) under the program's typing and an A2 invariant, matches a path prefix of the
  extracted graph from the entry whose operations, read through the map, run to a state the
  end store is related to, the registers off (`D.Tie.stepsK_lowered_at`). It is the library's:
  a certificate's `drops_embedded` is what it takes, and a certificate loads none of it.
  `D.Tie.relStart_empty`: a frame none of whose slots holds anything yet relates to the
  journal's start, with no block live. So `D.Tie.FnEmb.Holds.sim_empty`: a record with no
  arrival prefix (`k0 = 0`), run from a store in which none of its body's variables holds
  anything, needs no hypothesis on the start; the record checks that no register is a variable
  of the body, so the slots related are the body's variables (`SK.vars`, moved to
  `D/EmbDefs.lean` with `A2.Expr.vars` and `A2.Edit.vars` moved to `A2/Syntax.lean`, names
  unchanged). `D.Tie.relStart_lents` / `D.Tie.FnEmb.Holds.sim_lents` do the same for an
  arrival of borrows only (`lent p` per `in` parameter, `D.Tie.LentInv`): no slot of the body
  owns at the start, so the journal's empty register agrees with the store. A `sink`
  parameter's arrival (`new r; copy p r; off r`) registers nothing, while the store's slot
  owns. So `D.Tie.stepsK_lowered_at` and `Holds.sim` relate the store to an ideal start
  that agrees with the emitted state (`Ag J []`): where the journal is not compared it may
  register what the emitted run does not. `D.Tie.relStart_args` (`D.Tie.ArrInv`) relates a
  store whose moved-in parameters each own a value (ids allocated, no two sharing one) to
  `D.Tie.arrIdeal`, the arrival's state with each of them registered, each block's ids those
  of the value made for it (`D.Tie.ownerOf`); `D.Tie.FnEmb.Holds.sim_args` runs a record with
  any arrival of borrows and moves (`D.Tie.arrOps`), nothing moved in where the journal is
  compared. `FnEmb.ok` decides the arrival too (`D.Tie.arrB`, in `D/EmbCert.lean`): the entry
  block's first `k0` operations read as one (`D.Tie.arrOf`), each parameter once and a variable
  of the body, each moved-in one's register a register. So `D.Tie.FnEmb.ok_tied` goes from the
  booleans a certificate decides (`FnEmb.ok`, `D.checkCFGs`, `D.Lowers`) to the run, with
  nothing about the record left to assume: what is left is the program's typing, an A2
  invariant of the run, and the store a call enters with (its moved-in values owned, with ids
  allocated and no two sharing one, and no other variable of the body owning). A certificate
  states `drops_embedded` and not the run: stating the run would load A2's semantics and the
  tie modules into every certificate's check, and the library theorem says the same of every
  certificate that holds.
- **D/EmbRun.lean (AGORA-1199)**: the invariant of the run `ok_tied` takes is A2's.
  `D.Tie.RunInv` is what `A2.reach_ok` carries along a run (the statement typed, `A2.Inv`,
  `A2.Closed`, the store's and the statement's code, `A2.HZ`) with the body's variables
  below `nv`; `A2.preserve`, `A2.preservation` and `A2.codes_step` keep it over a step and its
  sweep, and `nv` only grows. A body's variables are its statement's (`D.Tie.SK.vars_sub`), so
  `A2.Inv.nvS` gives them at the start. So `D.Tie.FnEmb.ok_run`: from the three booleans a
  certificate decides, every ending run of the function's body from a store A2's soundness
  starts from (the hypotheses of `A2.soundness`) and that the call enters with (the moved-in
  values owned, as `ok_tied`) matches a path prefix of the extracted graph. No run invariant
  is assumed.
- **D/Reach.lean**: a run that need not end. `D.Tie.LowK` has a third way through a body, one
  that stops (`D.Tie.Ends.stop`) in front of a statement about to run, and `D.Tie.EmbE.sound_out`
  gives it a walk of the graph to that point. So `D.Tie.FnEmb.ok_reach`: from the booleans a
  certificate decides and a typed store, every state a run of the body reaches unwinds a panic
  (`D.Tie.Unwinds`: the run passed the step the body was lost at, `D.Tie.Lost`), or has a call,
  a destructor or a channel's making in flight since a step of the run (`D.Tie.InFlight`), or is
  at a scope's end (`D.Tie.Ending`), or has a path prefix of the extracted graph
  whose operations run to a state with the live and the borrowed blocks of the ideal run
  (`D.Tie.Placed`), whose journal releases every live block once. A run that panics reached its
  panic from such states (`D.Tie.steps_panic`).
- **D/EmbAt.lean (AGORA-1199)**: the record run at a call's frame. A2 runs a call of `fn` as
  `fnRun fn` renamed by `callRen` (`D.Tie.fnRun_callRen`): an `inout` parameter is the
  caller's argument, every other variable `v` is `base + v`. A renaming of the body is a
  renaming of its graph, and every relation the run theorem takes of the record holds renamed
  by a bijection of the slots (`D.Tie.EmbE.ren`, `D.Tie.ShRun.ren`, `D.Tie.Walk.ren`,
  `D.Tie.SK.Calls.ren`): a bijection pulls back every journal state (`D.Tie.pullSt`), which
  `ShRun`, a statement of every state, needs. A renaming injective on the body's variables is
  a bijection's there, a product of swaps (`D.Tie.swps_ext`). So `D.Tie.FnEmb.Holds.sim_ren`
  and `D.Tie.FnEmb.ok_run_at` run the record renamed by a bijection, and
  `D.Tie.FnEmb.ok_call`: where `callRen` tells the body's variables apart, every ending run of
  what A2 runs of a call, from a store A2's soundness starts from and the call enters with,
  matches a path prefix of the extracted graph, read through the map and then a bijection that
  is `callRen` on the body's variables, related on the callee's slots.
- **D/EmbCall.lean (AGORA-1199)**: the record run while its call is in flight. In a
  program the callee runs inside its caller's state, `K (frozen z io B)` (`A3.Redex`); each of
  its steps is a step of the whole state in place (`A3.Redex.step`). So the invariant of the
  callee's run is A2's of the whole state with the callee's current statement in the hole
  (`D.Tie.RunInvS`), which A2's preservation keeps; the hole's typing and `Inv` are read off
  it (`A3.Redex.typed`). `D.Tie.FnEmb.ok_inflight`: every ending run of the callee, from a
  caller state A2's invariant holds of (what `A2.reach_ok` gives of every reachable state),
  matches a path of the callee's extracted graph, related on the callee's slots.
  `D.Tie.FnEmb.ok_at_call` starts it at the call's own step: the record's frame is the body's
  variables less the caller's slots (`SK.ovars`), whose start the record's own-bit checks
  (`D.Tie.startB`) and A2's `HeapOK` give, so nothing about the start is assumed. The call's
  step reaps nothing: a store a run reaches is settled (`A2.Settled`), every block of it is
  reached from its slots (`D.Tie.settled_reached`), binding the parameters moves or lends
  each root and keeps the blocks (`D.Tie.bindParams_vals`, `D.Tie.callStart_vals`), so the
  marking sweep after the step marks nothing (`D.Tie.settled_noOrphan_of_roots`,
  `D.Tie.letcall_settle`). `D.Tie.FnEmb.ok_program` is the whole-program statement: for the
  functions a certificate embeds, each record checked (`FnEmb.ok`), from a configuration
  A2's soundness starts from at a settled store, every state the run reaches whose redex is
  a call of one of them steps to the call's inside with no reap, and every ending run of the
  callee's body from there matches a path prefix of its extracted graph.
- **D/ResHand.lean (AGORA-1271)**: an owned result handed to the caller. A record may end
  with a hand-over (`FnEmb.fin`): after the body's end, the emitted `sink res` and `off`s of
  `res` and registers (`D.Tie.handOps`), a walk to a returning block's end, with every other
  slot of the frame promised off at the body's end (`D.Tie.finB`). The live block the `sink`
  takes is then `res`'s, the one flagged slot that can hold it (`FrameRel.held`), and the
  store is related to the state the hand-over leaves with `res` out of the frame and wiped
  like a register (`D.Tie.frameRelR_handOver`, `D.Tie.stepsK_emb_hand`). `sim_ren`,
  `ok_run_at`, `ok_call`, `ok_inflight`, `ok_at_call` and `ok_program` state it for a record
  with a hand-over (`D.Tie.HandRun`); with none, their conclusions are as before.
- **D/EmbDefs.lean (AGORA-1127)**: the definitions `FnEmb.ok` and `FnEmb.Holds` reach, moved
  out of the modules that prove things of them (`D.CallStep`, `D.Embed`, `D.Shadow`,
  `D.ShadowEmb`, `D.HandOver`, `D.CallWhole`, `D.ForceFlag`, `D.TieReg`) with their names and
  text, each of which imports it. `D.EmbCert` imports it publicly and `D.EmbCheck` privately,
  so a certificate's `Drops.lean` loads these definitions and not the theorems.
- **D/EmbCheck.lean (AGORA-1127)**: the theorems `D.Tie.FnEmb.ok_sound` rests on, moved with
  their names and text out of `D.Shadow` (`D.Tie.Shadow`, `D.Tie.Shadow.run`,
  `D.Tie.shadowB_sound`), `D.Embed` (`D.Tie.wk_sound`, `D.Tie.SK.ofStmt_sound`), `D.ShadowEmb`
  (`D.Tie.ShRun.weaken`, `D.Tie.shadowM_toMask`, `D.Tie.embBE_sound`), `D.HandOver` and
  `D.TieReg`, each of which imports it. It imports `D.EmbDefs` only, and `D.EmbCert` imports it
  privately and does not import `D.ShadowEmb`. A certificate's check builds `D.EmbDefs`,
  `D.EmbCheck` and what they import (`A2.Syntax`, `D.Path`, `D.Drops`, `D.Rename`, `C.Dedup`),
  and none of the modules about A2's steps and their lowering (`D.ShadowEmb`, `D.Shadow`,
  `D.Embed`, `D.CallStep`, `D.HandOver`, `D.CallWhole`, `D.ForceFlag`, `D.TieReg`). -/
