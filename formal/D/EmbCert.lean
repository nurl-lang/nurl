module

public import D.EmbDefs
import D.EmbCheck
import D.EmbBack

@[expose] public section

/-!
# A function's embedding, as a certificate states it (AGORA-1127)

nurl-cert's `Drops.lean` states, for each validated function whose body
`SK.ofStmt` reads and that nurl-cert finds positions for, the premises
`D.Tie.stepsK_lowered` takes on the graph: the body sits in the extracted graph
read through its slot map (`EmbE`, decided by `embBE`), every slot that may
differ at the end is a register or off on the ideal side (`endB`), and the
journal is compared or no block registers anything (`J || noJpushB`). It also
states where the record ends (`finB`): with no hand-over, the body ends at the
end of a returning block (`retAtB`: one with no successor, as `D.PathIn.ret`
ends a path); with one (`fin = some (q, C')`, an owned result handed to the
caller, AGORA-1271), the body ends at `C` and the hand-over `q` walks on from
there to `C'`, the end of a returning block (`FinAt`). Either way the walk it
embeds in is a whole run of the graph, not a prefix of one.

A function's record (`FnEmb`) carries what the extractor decides and the term
does not say: the drop flag per variable (`own`), the register an owned call
result is made on (`rv`), each call's registers (`regs`, read off the graph's
loads), each free's register (`fregs`), the positions (`EAE`), the slots promised off at the entry (`z0`), the
end and the registers (`R`). One boolean checks it against what a call of the
term runs, its body inside its parameters' scopes (`fnRun`: a `sink`
parameter's drop at the return is that scope's end), and graph `ix`
(`FnEmb.ok`); `FnEmb.ok_sound` gives the body read off the term and its
embedding.

A certificate decides one `ok` per function with `decide +kernel` and states
`Holds` through `FnEmb.ok_sound`. A record's positions carry each promise as
masks (`SM`), which the check reads as they are; its entry's and end's sets it
writes as `ofMask` of a mask. Either is one numeral for Lean to read, not a list
of slots.

The definitions `ok` and `Holds` reach are in `D.EmbDefs`, which this module
imports publicly; the theorems `ok_sound` rests on are in `D.EmbCheck`, which it
imports privately. A certificate loads the definitions and not the theorems.
Its check builds `D.EmbDefs`, `D.EmbCheck` and what they import (`A2.Syntax`,
`D.Path`, `D.Drops`, `D.Rename`, `C.Dedup`), and none of the modules about A2's
steps and their lowering (`D.ShadowEmb`, `D.Shadow`, `D.Embed`, `D.CallStep`,
`D.HandOver`, `D.CallWhole`, `D.ForceFlag`, `D.TieReg`).
-/

namespace D.Tie

open A2

example : ofMask 0 = [] := by decide
example : ofMask 0x16 = [1, 2, 4] := by decide

/-- The variables whose drop flag is set: a variable owns exactly when it is
    listed. -/
def ownOf (l : List Var) : Var → Bool := fun x => l.contains x

/-- The register a call's owned result is made on, per result binding. -/
def rvOf (l : List (Var × Var)) : Var → Option Var := fun x => l.lookup x

/-- A call's registers, per result binding; none listed is none. -/
def regsOf (l : List (Var × List Var)) : Var → List Var := fun x => (l.lookup x).getD []

/-- A free's register, per slot it frees; none listed reads no free. -/
def fregOf (l : List (Var × Var)) : Var → Option Var := fun x => l.lookup x

/-- Graph `i` of a certificate read through map `i`: the graph in the body's
    variables. No graph or no map is the empty graph, which embeds nothing. -/
def embCfg (cfgs : List D.FnCFG) (maps : List D.SlotMap) (i : Nat) : D.CFG :=
  match cfgs[i]?, maps[i]? with
  | some f, some m => f.cfg.ren m.φ
  | _, _ => []

/-- `C` is the end of a returning block of `cfg`: a block with no successor
    that returns, as `D.PathIn.ret` ends a path (one with successors returns
    nothing there, whatever its `isRet`). -/
def retAtB (cfg : D.CFG) (C : Nat × Nat) : Bool :=
  match cfg[C.1]? with
  | some b => b.succs.isEmpty && b.isRet && C.2 == b.ops.length
  | none => false

/-- `C` is the end of a block `D.PathIn.ret` ends a path in. -/
def RetAt (cfg : D.CFG) (C : Nat × Nat) : Prop :=
  ∃ b, cfg[C.1]? = some b ∧ b.succs = [] ∧ b.isRet = true ∧ C.2 = b.ops.length

theorem retAtB_sound {cfg : D.CFG} {C : Nat × Nat} (h : retAtB cfg C = true) :
    RetAt cfg C := by
  unfold retAtB at h
  split at h
  · rename_i b hb
    simp only [Bool.and_eq_true, List.isEmpty_iff, beq_iff_eq] at h
    exact ⟨b, hb, h.1.1, h.1.2, h.2⟩
  · cases h

/-- A point alike to the end of a returning block is the end of a returning
    block: nothing is left at the one, so nothing at the other, and alike
    blocks agree on returning. An exit that lands at a copy of the end (an
    early return, `EmbE.exit`) ends where a path does. -/
theorem RetAt.atEq {cfg : D.CFG} {C C' : Nat × Nat} (h : RetAt cfg C) (he : AtEq cfg C C') :
    RetAt cfg C' := by
  rcases he with rfl | ⟨a, b, ha, hb, -, h2, h0, -, h4, h5⟩
  · exact h
  · obtain ⟨c, hc, -, hr, hl⟩ := h
    rw [hc] at ha; cases ha
    refine ⟨b, hb, h2, h0 ▸ hr, ?_⟩
    rw [hl, List.drop_length] at h5
    have := List.drop_eq_nil_iff.mp h5.symm
    omega

/-- What a certificate records of one function's embedding. -/
structure FnEmb where
  /-- the journal compared -/
  J : Bool
  own : List Var
  rv : List (Var × Var)
  regs : List (Var × List Var)
  /-- the moves allowed per walk and per shadow -/
  n : Nat
  e : EAE
  /-- the slots promised off where the body starts -/
  z0 : List D.Slot
  C : Nat × Nat
  KC : SZ
  /-- the registers -/
  R : List D.Slot
  /-- the operations of the entry block ahead of the body: its parameters'
      arrival (an `in` one's `lent p`, a `sink` one's `new r; copy p r;
      off r`), none by default -/
  k0 : Nat := 0
  /-- each free's register, per slot it frees; none by default -/
  fregs : List (Var × Var) := []
  /-- an owned result's hand-over (AGORA-1271): the operations after the
      body's end `C`, `sink` of the result then `off`s, and the end of the
      returning block they reach; none by default, the body ending there -/
  fin : Option (List D.JOp × (Nat × Nat)) := none
deriving Repr

/-- The emitted hand-over of an owned result `res` to the caller (AGORA-1271):
    `sink res`, then `off`s (of `res` and of registers). -/
def handOps (res : D.Slot) (offs : List D.Slot) : List D.JOp := .sink res :: offs.map .off

/-- An `off` of `res` or of a register of `R`. -/
def offOfB (res : D.Slot) (R : List D.Slot) : D.JOp → Bool
  | .off x => x == res || R.contains x
  | _ => false

/-- `q` is a hand-over of `res`, checked: `sink res`, then `off`s each of
    `res` or a register of `R`. -/
def handB (res : D.Slot) (R : List D.Slot) : List D.JOp → Bool
  | .sink r :: os => r == res && os.all (offOfB res R)
  | _ => false

theorem offs_sound {res : D.Slot} {R : List D.Slot} :
    ∀ {os : List D.JOp}, os.all (offOfB res R) = true →
      ∃ offs : List D.Slot, os = offs.map .off ∧ ∀ r ∈ offs, r = res ∨ r ∈ R
  | [], _ => ⟨[], rfl, by simp⟩
  | o :: os, h => by
    simp only [List.all_cons, Bool.and_eq_true] at h
    obtain ⟨offs, rfl, ho⟩ := offs_sound h.2
    cases o with
    | off x =>
      have hx : x = res ∨ x ∈ R := by simpa [offOfB] using h.1
      refine ⟨x :: offs, rfl, fun r hr => ?_⟩
      rcases List.mem_cons.mp hr with rfl | hr
      · exact hx
      · exact ho r hr
    | _ => simp [offOfB] at h

theorem handB_sound {res : D.Slot} {R : List D.Slot} {q : List D.JOp}
    (h : handB res R q = true) : ∃ offs : List D.Slot, q = handOps res offs ∧ ∀ r ∈ offs, r = res ∨ r ∈ R := by
  unfold handB at h
  split at h
  · rename_i r os
    simp only [Bool.and_eq_true, beq_iff_eq] at h
    obtain ⟨rfl, h⟩ := h
    obtain ⟨offs, rfl, ho⟩ := offs_sound h
    exact ⟨offs, rfl, ho⟩
  · cases h

/-- What a call of `fn` runs of it, in its own variables: its body inside its
    parameters' scopes (`wrapParams`), so that a `sink` parameter's drop at
    the return is the end of a scope the body is in, and an `in`
    parameter's a borrow's. -/
def fnRun (fn : Fn) : Stmt := wrapParams fn.wps 0 0 fn.body

/-- The first `k0` operations of the entry block, its parameters' arrival:
    a walk of the graph from the entry, with `n` moves, whose run from the
    entry state leaves each slot of `z0` off. -/
def preB (cfg : D.CFG) (n k0 : Nat) (z0 : List D.Slot) : Bool :=
  match cfg[0]? with
  | none => false
  | some b =>
    wk cfg n (0, 0) (b.ops.take k0) (0, k0) &&
      match runJOps (b.ops.take k0) D.JState.init with
      | some st => z0.all (fun x => !st.fr.flg x)
      | none => false

/-- One parameter's arrival: `lent p` for an `in` one (`none`), its value
    made in register `r` and moved in for a `sink` one (`some r`). -/
def arrOps : Var × Option Var → List D.JOp
  | (p, none) => [.lent p]
  | (p, some r) => [.new r, .copy p r, .off r]

/-- The parameters an arrival moves a value into. -/
def sinksOf (as : List (Var × Option Var)) : List Var :=
  as.filterMap (fun a => a.2.map (fun _ => a.1))

theorem mem_sinksOf {as : List (Var × Option Var)} {p : Var} :
    p ∈ sinksOf as ↔ ∃ r, (p, some r) ∈ as := by
  simp only [sinksOf, List.mem_filterMap, Option.map_eq_some_iff]
  constructor
  · rintro ⟨⟨q, o⟩, h, r, ho, rfl⟩
    cases ho; exact ⟨r, h⟩
  · rintro ⟨r, h⟩
    exact ⟨(p, some r), h, r, rfl, rfl⟩

/-- The parameters' arrival read off the operations that open the entry
    block: `lent p` per `in` parameter, `new r; copy p r; off r` per `sink`
    one; `none` where they are anything else. -/
def arrOf : List D.JOp → Option (List (Var × Option Var))
  | [] => some []
  | .lent p :: os => (arrOf os).map ((p, none) :: ·)
  | .new r :: .copy p r' :: .off r'' :: os =>
    if r' = r ∧ r'' = r then (arrOf os).map ((p, some r) :: ·) else none
  | _ => none

theorem arrOf_sound : ∀ {os : List D.JOp} {as : List (Var × Option Var)},
    arrOf os = some as → as.flatMap arrOps = os
  | [], as, h => by simp [arrOf] at h; subst h; rfl
  | .lent p :: os, as, h => by
    simp only [arrOf, Option.map_eq_some_iff] at h
    obtain ⟨as', h', rfl⟩ := h
    simp [arrOps, arrOf_sound h']
  | .new r :: .copy p r' :: .off r'' :: os, as, h => by
    simp only [arrOf] at h
    split at h
    · rename_i hr
      obtain ⟨rfl, rfl⟩ := hr
      simp only [Option.map_eq_some_iff] at h
      obtain ⟨as', h', rfl⟩ := h
      simp [arrOps, arrOf_sound h']
    · cases h
  | .new _ :: [], _, h | .new _ :: .new _ :: _, _, h | .new _ :: .put _ :: _, _, h
  | .new _ :: .lent _ :: _, _, h | .new _ :: .clr _ :: _, _, h | .new _ :: .sink _ :: _, _, h
  | .new _ :: .off _ :: _, _, h | .new _ :: .drop _ :: _, _, h
  | .new _ :: .dropForce _ :: _, _, h | .new _ :: .read _ :: _, _, h
  | .new _ :: .jpush _ _ :: _, _, h | .new _ :: .jforget _ :: _, _, h
  | .new _ :: .panicPt :: _, _, h | .new _ :: .copy _ _ :: [], _, h
  | .new _ :: .copy _ _ :: .new _ :: _, _, h | .new _ :: .copy _ _ :: .put _ :: _, _, h
  | .new _ :: .copy _ _ :: .lent _ :: _, _, h | .new _ :: .copy _ _ :: .clr _ :: _, _, h
  | .new _ :: .copy _ _ :: .sink _ :: _, _, h | .new _ :: .copy _ _ :: .copy _ _ :: _, _, h
  | .new _ :: .copy _ _ :: .drop _ :: _, _, h | .new _ :: .copy _ _ :: .dropForce _ :: _, _, h
  | .new _ :: .copy _ _ :: .read _ :: _, _, h | .new _ :: .copy _ _ :: .jpush _ _ :: _, _, h
  | .new _ :: .copy _ _ :: .jforget _ :: _, _, h | .new _ :: .copy _ _ :: .panicPt :: _, _, h
  | .put _ :: _, _, h | .clr _ :: _, _, h | .sink _ :: _, _, h | .copy _ _ :: _, _, h
  | .off _ :: _, _, h | .drop _ :: _, _, h | .dropForce _ :: _, _, h | .read _ :: _, _, h
  | .jpush _ _ :: _, _, h | .jforget _ :: _, _, h | .panicPt :: _, _, h => by
    simp [arrOf] at h

/-- No slot twice. -/
def nodupB : List Var → Bool
  | [] => true
  | x :: xs => !xs.contains x && nodupB xs

theorem nodupB_sound : ∀ {l : List Var}, nodupB l = true → l.Nodup
  | [], _ => List.nodup_nil
  | x :: xs, h => by
    simp only [nodupB, Bool.and_eq_true, Bool.not_eq_true'] at h
    refine List.nodup_cons.mpr ⟨fun hm => ?_, nodupB_sound h.2⟩
    have := h.1
    rw [List.contains_iff_mem.mpr hm] at this
    cases this

/-- AGORA-1199: what a call's start needs of a record, against the function's
    parameters: the parameters moved in (`sinksOf as`) are exactly its `sink`
    ones, which `own` drops; an `in` parameter is not owned; an `inout` one,
    the caller's own slot, which the caller's frame holds over the call, is
    none of the slots the body's frame must hold (`ov`, `SK.ovars`); the
    result slot, owning and empty when the callee starts, has the own bit
    `own` gives it, and is not owned where the journal is compared (that
    start registers nothing). -/
def startB (fn : Fn) (own : Var → Bool) (J : Bool) (ov : List Var)
    (as : List (Var × Option Var)) : Bool :=
  (sinksOf as).all (fun p => decide (p < fn.params.length)) &&
    (List.range fn.params.length).all (fun i =>
      match fn.params[i]? with
      | some (.sink, _) => (sinksOf as).contains i && own i
      | some (.inp, _) => !(sinksOf as).contains i && !own i
      | some (.inout _, _) => !(sinksOf as).contains i && !ov.contains i
      | none => true) &&
    (!ov.contains fn.params.length || !own fn.params.length || fn.resOwn) &&
    (!J || !own fn.params.length)

/-- The parameters' arrival, checked: the first `k0` operations of the
    entry block read as one (`arrOf`), each parameter once and a slot the
    body's frame holds (`vs`), each moved-in one's register a register (`R`),
    no parameter moved in where the journal is compared (`J`): the run
    theorem relates such a store to the arrival's state with the moved-in
    parameters registered, which only an uncompared journal allows; and the
    arrival agrees with the function's parameters (`startB`). -/
def arrB (cfg : D.CFG) (k0 : Nat) (J : Bool) (vs R : List Var) (fn : Fn) (own : Var → Bool) :
    Bool :=
  match cfg[0]? with
  | none => false
  | some b =>
    match arrOf (b.ops.take k0) with
    | none => false
    | some as =>
      nodupB (as.map Prod.fst) &&
        as.all (fun a => vs.contains a.1 &&
          (match a.2 with
           | some r => R.contains r
           | none => true)) &&
        (!J || (sinksOf as).isEmpty) && startB fn own J vs as

theorem arrB_sound {cfg : D.CFG} {k0 : Nat} {J : Bool} {vs R : List Var} {fn : Fn}
    {own : Var → Bool} (h : arrB cfg k0 J vs R fn own = true) :
    ∃ b as, cfg[0]? = some b ∧ b.ops.take k0 = as.flatMap arrOps ∧ (as.map Prod.fst).Nodup ∧
      (∀ a ∈ as, a.1 ∈ vs) ∧ (∀ a ∈ as, ∀ r, a.2 = some r → r ∈ R) ∧
      (J = false ∨ sinksOf as = []) ∧ startB fn own J vs as = true := by
  unfold arrB at h
  split at h
  · cases h
  · rename_i b hb
    split at h
    · cases h
    · rename_i as has
      simp only [Bool.and_eq_true, List.all_eq_true, Bool.or_eq_true, Bool.not_eq_true',
        List.isEmpty_iff] at h
      obtain ⟨⟨⟨hn, ha⟩, hJ⟩, hst⟩ := h
      refine ⟨b, as, hb, (arrOf_sound has).symm, nodupB_sound hn, fun a hm => ?_,
        fun a hm r hr => ?_, hJ, hst⟩
      · simpa using (ha a hm).1
      · have := (ha a hm).2
        rw [hr] at this
        simpa using this

/-- The record's end, checked (AGORA-1271). With no hand-over, the body's end
    `C` is the end of a returning block. With one, `fin = (q, C')`: the
    function's result `res` (its slot `fn.params.length`) owns its value
    (`fn.resOwn`, its drop flag set, the journal not compared), `q` hands it
    over (`handB`: `sink res`, then `off`s of `res` and registers), a walk
    runs `q` from `C` to `C'`, the end of a returning block, `res` is a slot
    of the body's frame, and each other one is promised off at `C` (`KC.2`):
    the block `sink res` takes is then `res`'s, the only flagged slot. -/
def finB (E : FnEmb) (P : Prog) (cfg : D.CFG) (fn : Fn) (s : SK) : Bool :=
  match E.fin with
  | none => retAtB cfg E.C
  | some (q, C') =>
    fn.resOwn && ownOf E.own fn.params.length && !E.J && handB fn.params.length E.R q &&
      wk cfg E.n E.C q C' && retAtB cfg C' && (s.ovars P).contains fn.params.length &&
      (s.ovars P).all (fun x => x == fn.params.length || E.KC.2.contains x)

/-- What `finB` states. -/
def FinAt (E : FnEmb) (P : Prog) (cfg : D.CFG) (fn : Fn) (s : SK) : Prop :=
  match E.fin with
  | none => RetAt cfg E.C
  | some (q, C') =>
    fn.resOwn = true ∧ ownOf E.own fn.params.length = true ∧ E.J = false ∧
      (∃ offs, q = handOps fn.params.length offs ∧
        ∀ r ∈ offs, r = fn.params.length ∨ r ∈ E.R) ∧
      Walk cfg E.C q C' ∧ RetAt cfg C' ∧ fn.params.length ∈ s.ovars P ∧
      -- (a slot that owns nothing is off all along)
      ∀ x ∈ s.ovars P, x ≠ fn.params.length → x ∈ E.KC.2 ∨ ownOf E.own x = false

theorem finB_sound {E : FnEmb} {P : Prog} {cfg : D.CFG} {fn : Fn} {s : SK}
    (h : finB E P cfg fn s = true) : FinAt E P cfg fn s := by
  unfold finB at h
  unfold FinAt
  split at h
  · exact retAtB_sound h
  · rename_i q C' hf
    simp only [Bool.and_eq_true, Bool.not_eq_true', List.all_eq_true, Bool.or_eq_true,
      beq_iff_eq, List.contains_iff_mem] at h
    obtain ⟨⟨⟨⟨⟨⟨⟨h1, h2⟩, h3⟩, h4⟩, h5⟩, h6⟩, h7⟩, h8⟩ := h
    exact ⟨h1, h2, h3, handB_sound h4, wk_sound h5, retAtB_sound h6, h7,
      fun x hx hne => .inl ((h8 x hx).resolve_left hne)⟩

/-- Either way the record ends at the end of a returning block. -/
theorem FinAt.retAt {E : FnEmb} {P : Prog} {cfg : D.CFG} {fn : Fn} {s : SK}
    (h : FinAt E P cfg fn s) : ∃ C, RetAt cfg C := by
  unfold FinAt at h
  split at h
  · exact ⟨_, h⟩
  · exact ⟨_, h.2.2.2.2.2.1⟩

/-- The checks of one function, against its term `fn` and graph `ix`: what a
    call runs of it (`fnRun`) is read (`SK.ofStmt`), embedded from where its
    parameters have arrived (`preB`, `embBE`) to a returning block's end
    (`retAtB`), ends with every slot that may differ a register or off
    (`endB`), and the journal is compared or never registered; its calls and
    bindings are as `SK.Calls` asks (`SK.callsB`), each owned call result is
    made on a register, and no register is a variable of the body. -/
def FnEmb.ok (E : FnEmb) (P : Prog) (cfgs : List D.FnCFG) (maps : List D.SlotMap) (ix : Nat)
    (fn : Fn) : Bool :=
  match SK.ofStmt (regsOf E.regs) (fregOf E.fregs) (fnRun fn) with
  | some s =>
    preB (embCfg cfgs maps ix) E.n E.k0 E.z0 &&
      embBE E.J P (embCfg cfgs maps ix) (ownOf E.own) (rvOf E.rv) E.n s E.e (0, E.k0) ([], E.z0)
        E.C E.KC &&
      finB E P (embCfg cfgs maps ix) fn s && endB E.R E.KC &&
        (E.J || noJpushB (embCfg cfgs maps ix)) &&
      s.callsB P (s.ovars P) E.R (ownOf E.own) && E.rv.all (fun p => E.R.contains p.2) &&
      s.vars.all (fun v => !E.R.contains v) &&
      arrB (embCfg cfgs maps ix) E.k0 E.J (s.ovars P) E.R fn (ownOf E.own) &&
      -- (AGORA-1528: a parameter written back is no channel the body makes)
      fn.thruBk.all (fun p => !s.hlVars.contains p)
  | none => false

/-- The first of the slots the simulation gives the arguments the callee's
    part parameters are written back to (AGORA-1528, `A2.backS`): above the
    body's variables and the record's registers. The check does not compute
    it. -/
def FnEmb.gb (E : FnEmb) (fn : Fn) : Nat :=
  (E.R ++ E.own ++ (fn.params.length + fn.nvars) ::
    ((SK.ofStmt (regsOf E.regs) (fregOf E.fregs) (fnRun fn)).elim [] SK.vars)).foldl max 0 + 1

/-- What a direct call of `fn` runs of it, in slots of its own: `fnRun` with
    the write-back of the part parameters after the body, argument `p` a slot
    `E.gb fn + p`. For a function with none it is `fnRun`. -/
def FnEmb.run (E : FnEmb) (fn : Fn) : Stmt :=
  wrapParams fn.wps 0 0 (backS (fn.thruBk.map fun p => (E.gb fn + p, p)) fn.body)

theorem FnEmb.nvars_lt_gb (E : FnEmb) (fn : Fn) : fn.params.length + fn.nvars < E.gb fn :=
  Nat.lt_succ_of_le ((lt_foldl_max _ 0).2 _ (by simp))

/-- No slot of the write-back is one the record drops. -/
theorem FnEmb.own_gb (E : FnEmb) (fn : Fn) (p : Nat) : ownOf E.own (E.gb fn + p) = false := by
  cases ho : ownOf E.own (E.gb fn + p)
  · rfl
  · have h1 : E.gb fn + p ∈ E.own := by simpa [ownOf, List.contains_iff_mem] using ho
    have h2 : E.gb fn + p < E.gb fn := Nat.lt_succ_of_le ((lt_foldl_max _ 0).2 _ (by simp [h1]))
    omega

theorem preB_sound {cfg : D.CFG} {n k0 : Nat} {z0 : List D.Slot} (h : preB cfg n k0 z0 = true) :
    ∃ b st0, cfg[0]? = some b ∧ Walk cfg (0, 0) (b.ops.take k0) (0, k0) ∧
      runJOps (b.ops.take k0) D.JState.init = some st0 ∧ Off z0 st0 := by
  unfold preB at h
  split at h
  · cases h
  · rename_i b hb
    simp only [Bool.and_eq_true] at h
    obtain ⟨hw, h⟩ := h
    split at h
    · rename_i st hst
      refine ⟨b, st, hb, wk_sound hw, hst, fun x hx => ?_⟩
      have := List.all_eq_true.mp h x hx
      simpa using this
    · cases h

/-- What one function's record states: the body read off what a call of its
    term runs (`FnEmb.run`: `fnRun`, and the write-back of its part
    parameters), which is that with nothing in flight, embedded in
    graph `ix` from where its parameters have arrived (the entry block's first
    `k0` operations, a walk from the entry whose run leaves the slots
    promised off there off) to a returning
    block's end, its end, the journal, its calls and bindings, and the registers of
    owned call results as `stepsK_lowered_at` asks, apart from the body's
    variables. -/
def FnEmb.Holds (E : FnEmb) (P : Prog) (cfgs : List D.FnCFG) (maps : List D.SlotMap) (ix : Nat)
    (fn : Fn) : Prop :=
  ∃ s, SK.ofStmt (regsOf E.regs) (fregOf E.fregs) (E.run fn) = some s ∧ s.stmt = E.run fn ∧ s.noMid ∧
    (∃ b st0, (embCfg cfgs maps ix)[0]? = some b ∧
      Walk (embCfg cfgs maps ix) (0, 0) (b.ops.take E.k0) (0, E.k0) ∧
      runJOps (b.ops.take E.k0) D.JState.init = some st0 ∧ Off E.z0 st0) ∧
    EmbE E.J P (embCfg cfgs maps ix) (ownOf E.own) (rvOf E.rv) [] s (0, E.k0) ([], E.z0) E.C E.KC ∧
    FinAt E P (embCfg cfgs maps ix) fn s ∧ endB E.R E.KC = true ∧
    (E.J || noJpushB (embCfg cfgs maps ix)) = true ∧
    s.callsB P (s.ovars P) E.R (ownOf E.own) = true ∧ (∀ x v, rvOf E.rv x = some v → v ∈ E.R) ∧
    (∀ r ∈ E.R, r ∉ s.vars) ∧
    (∃ b as, (embCfg cfgs maps ix)[0]? = some b ∧ b.ops.take E.k0 = as.flatMap arrOps ∧
      (as.map Prod.fst).Nodup ∧ (∀ a ∈ as, a.1 ∈ s.ovars P) ∧
      (∀ a ∈ as, ∀ r, a.2 = some r → r ∈ E.R) ∧ (E.J = false ∨ sinksOf as = []) ∧
      startB fn (ownOf E.own) E.J (s.ovars P) as = true)

/-- **The record's check is sound.** The check reads the body as it is
    (`fnRun`); what it accepts holds of the body with the write-back too, for
    which no operation runs (`emb_back`). -/
theorem FnEmb.ok_sound {E : FnEmb} {P : Prog} {cfgs : List D.FnCFG} {maps : List D.SlotMap}
    {ix : Nat} {fn : Fn} (h : E.ok P cfgs maps ix fn = true) :
    E.Holds P cfgs maps ix fn := by
  unfold FnEmb.ok at h
  split at h
  · rename_i s hs
    simp only [Bool.and_eq_true] at h
    obtain ⟨⟨⟨⟨⟨⟨⟨⟨⟨hp, he⟩, hret⟩, hend⟩, hJ⟩, hc⟩, hrv⟩, hR⟩, ha⟩, hhl⟩ := h
    obtain ⟨hst, hmid⟩ := SK.ofStmt_sound hs
    -- the body, and the body with the write-back
    have hs' := hs
    rw [fnRun, ofStmt_wrap] at hs'
    obtain ⟨k, hk, rfl⟩ := Option.map_eq_some_iff.mp hs'
    let l := fn.thruBk.map fun p => (E.gb fn + p, p)
    have hs2 : SK.ofStmt (regsOf E.regs) (fregOf E.fregs) (E.run fn) = some (SK.wrapK fn.wps 0 0 (SK.backK l k)) := by
      rw [FnEmb.run, ofStmt_wrap, ofStmt_back l hk]; rfl
    obtain ⟨hst2, hmid2⟩ := SK.ofStmt_sound hs2
    obtain ⟨b, as, hb0, hpre, hn, has, hr, hJa, hsb⟩ := arrB_sound ha
    -- a slot of the write-back: past everything the record names, and a
    -- borrowed parameter's
    have hgb : ∀ x ∈ E.R ++ E.own ++ (fn.params.length + fn.nvars) :: (SK.wrapK fn.wps 0 0 k).vars, x < E.gb fn := fun x hx => by
      unfold FnEmb.gb; rw [hs]; exact Nat.lt_succ_of_le ((lt_foldl_max _ 0).2 x hx)
    have hgn : ∀ p, E.gb fn + p ∉ E.R ++ E.own ++ (fn.params.length + fn.nvars) :: (SK.wrapK fn.wps 0 0 k).vars := fun p h =>
      Nat.not_lt.mpr (Nat.le_add_right _ p) (hgb _ h)
    have hl : ∀ q ∈ l, ∃ p t, q = (E.gb fn + p, p) ∧ p ∈ fn.thruBk ∧ fn.params[p]? = some (.inp, t) ∧
        ownOf E.own p = false := by
      intro q hq
      obtain ⟨p, hp, rfl⟩ := List.mem_map.mp hq
      obtain ⟨t, ht⟩ := Fn.mem_thruOn (Fn.mem_thruBk.mp hp).1
      refine ⟨p, t, rfl, hp, ht, ?_⟩
      have h1 := hsb
      simp only [startB, Bool.and_eq_true, List.all_eq_true, List.mem_range] at h1
      have h2 := h1.1.1.2 p (List.getElem?_eq_some_iff.mp ht).1
      rw [ht] at h2
      simpa using (by simpa using h2 : _ ∧ _).2
    have hgown := E.own_gb fn
    have hgv : ∀ p, E.gb fn + p ∉ (SK.wrapK fn.wps 0 0 k).vars := fun p hv =>
      hgn p (by simp [hv])
    have hpv : ∀ q ∈ l, q.2 ∈ (SK.wrapK fn.wps 0 0 k).ovars P := by
      intro q hq
      obtain ⟨p, t, rfl, hp, ht, -⟩ := hl q hq
      rw [wrapK_ovars]
      refine List.mem_append_left _ ?_
      have hw : ∃ md, fn.wps[p]? = some (md, t) ∧ ∀ e, md ≠ .inout e := by
        simp only [Fn.wps, List.getElem?_mapIdx, ht, Option.map_some]
        split <;> exact ⟨_, rfl, fun _ h => by cases h⟩
      obtain ⟨md, hw, hmd⟩ := hw
      simpa using mem_wrapV fn.wps 0 0 p hw hmd
    have hov : ∀ v, v ∈ (SK.wrapK fn.wps 0 0 (SK.backK l k)).ovars P ↔
        v ∈ (SK.wrapK fn.wps 0 0 k).ovars P ∨ ∃ q ∈ l, v = q.1 := by
      intro v
      rw [wrapK_ovars, List.mem_append, backK_ovars, wrapK_ovars, List.mem_append]
      constructor
      · rintro (h | h | ⟨q, hq, rfl | rfl⟩)
        · exact .inl (.inl h)
        · exact .inl (.inr h)
        · exact .inr ⟨q, hq, rfl⟩
        · have := hpv q hq; rw [wrapK_ovars, List.mem_append] at this; exact .inl this
      · rintro ((h | h) | ⟨q, hq, rfl⟩)
        · exact .inl h
        · exact .inr (.inl h)
        · exact .inr (.inr ⟨q, hq, .inl rfl⟩)
    have hvv : ∀ v, v ∈ (SK.wrapK fn.wps 0 0 (SK.backK l k)).vars → v ∈ (SK.wrapK fn.wps 0 0 k).vars ∨ ∃ q ∈ l, v = q.1 := by
      intro v
      rw [wrapK_vars, List.mem_append, backK_vars]
      rintro (h | h | ⟨q, hq, rfl | rfl⟩)
      · rw [wrapK_vars]; exact .inl (List.mem_append_left _ h)
      · rw [wrapK_vars]; exact .inl (List.mem_append_right _ h)
      · exact .inr ⟨q, hq, rfl⟩
      · exact .inl (SK.ovars_sub P _ _ (hpv q hq))
    refine ⟨_, hs2, hst2, hmid2, preB_sound hp,
      emb_wrap (backK_noNormal l) (emb_back l fun q hq => by obtain ⟨p, _, rfl, _⟩ := hl q hq; exact hgown p) _ _ _ (embBE_sound he),
      ?_, hend, hJ, ?_, fun x v hx => ?_, fun r hr hv => ?_, b, as, hb0, hpre, hn,
      fun a h => (hov _).mpr (.inl (has a h)), hr, hJa, ?_⟩
    · -- the end
      have hf := finB_sound hret
      unfold FinAt at hf ⊢
      split
      · rename_i he0; rw [he0] at hf; exact hf
      · rename_i he0; rw [he0] at hf
        obtain ⟨h1, h2, h3, h4, h5, h6, h7, h8⟩ := hf
        refine ⟨h1, h2, h3, h4, h5, h6, (hov _).mpr (.inl h7), fun x hx hne => ?_⟩
        rcases (hov x).mp hx with hx | ⟨q, hq, rfl⟩
        · exact h8 x hx hne
        · obtain ⟨p, _, rfl, _⟩ := hl q hq
          exact .inr (hgown p)
    · -- the calls
      have hck : k.callsHlB P ((SK.wrapK fn.wps 0 0 (SK.backK l k)).ovars P) E.R (ownOf E.own) [] = true := by
        rw [SK.callsB, wrapK_calls] at hc
        refine calls_congrS ((wrapK_noMid k fn.wps 0 0).mp hmid) (fun v hv hv' => ?_) hc
        rcases (hov v).mp hv' with h | ⟨q, hq, rfl⟩
        · exact h
        · obtain ⟨p, _, rfl, _⟩ := hl q hq
          exact absurd (by rw [wrapK_vars]; exact List.mem_append_right _ hv) (hgv p)
      rw [SK.callsB, wrapK_calls]
      refine backK_calls l hck fun q hq => ?_
      obtain ⟨p, t, rfl, hpb, ht, ho⟩ := hl q hq
      refine ⟨fun e => ?_, by rw [hgown, ho], fun h => ?_, fun h => ?_⟩
      · have h1 : fn.params.length < E.gb fn :=
        Nat.lt_of_le_of_lt (Nat.le_add_right _ _) (hgb (fn.params.length + fn.nvars) (by simp))
        have h2 : p < fn.params.length := (List.getElem?_eq_some_iff.mp ht).1
        have e' : E.gb fn + p = p := e
        omega
      · exact hgv p (by rw [wrapK_vars]; exact List.mem_append_right _ (hlVars_vars _ _ h))
      · have := List.all_eq_true.mp hhl p hpb
        rw [wrapK_hlVars] at this
        simp [h] at this
    · have hm : ∀ l : List (Var × Var), l.lookup x = some v → (x, v) ∈ l := by
        intro l
        induction l with
        | nil => intro h; cases h
        | cons p l ih =>
          intro h
          rcases p with ⟨a, b⟩
          by_cases hxa : x = a
          · subst hxa; simp [List.lookup] at h; simp [h]
          · have : (x == a) = false := by simpa using hxa
            simp [List.lookup, this] at h
            exact List.mem_cons_of_mem _ (ih h)
      simpa using List.all_eq_true.mp hrv _ (hm E.rv hx)
    · rcases hvv r hv with hv | ⟨q, hq, rfl⟩
      · have := List.all_eq_true.mp hR r hv
        simp [hr] at this
      · obtain ⟨p, _, rfl, _⟩ := hl q hq
        exact (hgn p (by simp at hr; simp [hr])).elim
    · -- the start
      have h1 : fn.params.length < E.gb fn :=
        Nat.lt_of_le_of_lt (Nat.le_add_right _ _) (hgb (fn.params.length + fn.nvars) (by simp))
      have hiff : ∀ i ≤ fn.params.length, ((SK.wrapK fn.wps 0 0 (SK.backK l k)).ovars P).contains i =
          ((SK.wrapK fn.wps 0 0 k).ovars P).contains i := by
        intro i hi
        rw [Bool.eq_iff_iff, List.contains_iff_mem, List.contains_iff_mem, hov]
        refine ⟨fun h => h.elim id fun ⟨q, hq, e⟩ => ?_, .inl⟩
        obtain ⟨p, _, rfl, _⟩ := hl q hq
        have e' : i = E.gb fn + p := e
        omega
      simp only [startB, Bool.and_eq_true, List.all_eq_true, List.mem_range] at hsb ⊢
      refine ⟨⟨⟨hsb.1.1.1, fun i hi => ?_⟩, ?_⟩, hsb.2⟩
      · have := hsb.1.1.2 i hi
        revert this
        split <;> first | exact id | (rw [hiff i (Nat.le_of_lt hi)]; exact id)
      · rw [hiff _ (Nat.le_refl _)]; exact hsb.1.2
  · cases h

/-! ## Checks -/

/-- A function of a `sink` parameter (0) and an `in` one (1), for the checks below. -/
private def sinkInFn : Fn :=
  { params := [(.sink, .vec .int), (.inp, .int)], resTy := .int, resOwn := false, lends := [],
    rholds := [], outHolds := [], body := .skip, nvars := 3 }

/-- A function of one `inout` parameter, for the checks below. -/
private def inoutFn : Fn :=
  { params := [(.inout .replace, .vec .int)], resTy := .int, resOwn := false, lends := [],
    rholds := [], outHolds := [], body := .skip, nvars := 2 }

/-- The arrival check: a `sink` parameter moved in on a register, an `in`
    one borrowed, accepted; a parameter arriving twice, or moved in where
    the journal is compared, refused. -/
example : arrB [⟨[.new 4, .copy 0 4, .off 4, .lent 1, .read 0], [], true⟩] 4 false [0, 1] [4]
    (sinkInFn) (ownOf [0]) = true := by decide
example : arrB [⟨[.lent 0, .lent 0], [], true⟩] 2 false [0] [] (sinkInFn) (ownOf []) = false := by
  decide
example : arrB [⟨[.new 4, .copy 0 4, .off 4], [], true⟩] 3 true [0] [4] (sinkInFn) (ownOf [0]) =
    false := by decide
/-- AGORA-1199: an arrival that moves the `in` parameter in, or leaves the
    `sink` one out, or a `sink` one not dropped, refused. -/
example : arrB [⟨[.new 4, .copy 1 4, .off 4, .lent 0], [], true⟩] 4 false [0, 1] [4]
    (sinkInFn) (ownOf [1]) = false := by decide
example : arrB [⟨[.lent 1], [], true⟩] 1 false [0, 1] [4] (sinkInFn) (ownOf [0]) = false := by
  decide
example : arrB [⟨[.new 4, .copy 0 4, .off 4, .lent 1], [], true⟩] 4 false [0, 1] [4]
    (sinkInFn) (ownOf []) = false := by decide
/-- ... and an `inout` parameter among the slots the frame holds. -/
example : arrB [⟨[], [], true⟩] 0 false [0] [] (inoutFn) (ownOf []) = false := by decide
example : arrB [⟨[], [], true⟩] 0 false [1] [] (inoutFn) (ownOf []) = true := by decide

/-- A function with no parameters and the body `s`, for the checks below. -/
private def bodyFn (s : Stmt) : Fn :=
  { params := [], resTy := .int, resOwn := false, lends := [], rholds := [], outHolds := [],
    body := s, nvars := 3 }

/-- A whole function as nurl-cert emits it: `{ let x = 0; r = x; ^ }` on a
    graph of one block with no operation, through a map with no slot. The
    binding's `put` runs on the ideal side only, so `1` may differ from there
    on, its flag off; the exit leaves its scope, whose `drop` finds the flag
    off and needs no emitted operation. -/
example : FnEmb.ok
    { J := false, own := [], rv := [], regs := [], n := 4,
      e := .block (.bind [] (0, 0) (2, 2)
        (.scope (0, 0) (2, 2) []
          (.seq (0, 0) (2, 2) (.assign []) (.exit [])))),
      z0 := [], C := (0, 0), KC := ([1], [1]), R := [] }
    [] [⟨0, [⟨[], [], true⟩], [⟨[], [], 0⟩]⟩] [⟨3, []⟩] 0
    (bodyFn <| .block (.letv 1 (.expr (.lit 0)) (.seq (.assign 2 (.var 1)) (.exit 0)))) = true := by
  decide

/-- The same record on a block that loops back to itself is refused: its
    `isRet` is set, but a block with a successor ends no returning path
    (`D.PathIn.ret`). -/
example : FnEmb.ok
    { J := false, own := [], rv := [], regs := [], n := 4,
      e := .block (.bind [] (0, 0) (2, 2)
        (.scope (0, 0) (2, 2) []
          (.seq (0, 0) (2, 2) (.assign []) (.exit [])))),
      z0 := [], C := (0, 0), KC := ([1], [1]), R := [] }
    [] [⟨0, [⟨[], [0], true⟩], [⟨[], [], 0⟩]⟩] [⟨3, []⟩] 0
    (bodyFn <| .block (.letv 1 (.expr (.lit 0)) (.seq (.assign 2 (.var 1)) (.exit 0)))) = false := by
  decide

/-- The same record with the end placed past the block's last operation is
    refused: no walk reaches it. -/
example : FnEmb.ok
    { J := false, own := [], rv := [], regs := [], n := 4,
      e := .block (.bind [] (0, 0) (2, 2)
        (.scope (0, 0) (2, 2) []
          (.seq (0, 0) (2, 2) (.assign []) (.exit [])))),
      z0 := [], C := (0, 1), KC := ([1], [1]), R := [] }
    [] [⟨0, [⟨[], [], true⟩], [⟨[], [], 0⟩]⟩] [⟨3, []⟩] 0
    (bodyFn <| .block (.letv 1 (.expr (.lit 0)) (.seq (.assign 2 (.var 1)) (.exit 0)))) = false := by
  decide

/-- A binding to a view of a vector's elements (`slice_from_vec`): `{ v = s[..];
    r = 0; ^ }`. Like an expression's, it owns nothing and has no emitted
    operation; its `put` runs on the ideal side only. -/
example : FnEmb.ok
    { J := false, own := [], rv := [], regs := [], n := 4,
      e := .block (.bind [] (0, 0) (2, 2)
        (.scope (0, 0) (2, 2) []
          (.seq (0, 0) (2, 2) (.assign []) (.exit [])))),
      z0 := [], C := (0, 0), KC := ([1], [1]), R := [] }
    [] [⟨0, [⟨[], [], true⟩], [⟨[], [], 0⟩]⟩] [⟨3, []⟩] 0
    (bodyFn <| .block (.letv 1 (.view 0) (.seq (.assign 2 (.expr (.lit 0))) (.exit 0)))) = true := by
  decide

/-- A binding to an element of a view (`.sat`) is a lent binding too
    (AGORA-1130): the same record is accepted. -/
example : FnEmb.ok
    { J := false, own := [], rv := [], regs := [], n := 4,
      e := .block (.bind [] (0, 0) (2, 2)
        (.scope (0, 0) (2, 2) []
          (.seq (0, 0) (2, 2) (.assign []) (.exit [])))),
      z0 := [], C := (0, 0), KC := ([1], [1]), R := [] }
    [] [⟨0, [⟨[], [], true⟩], [⟨[], [], 0⟩]⟩] [⟨3, []⟩] 0
    (bodyFn <| .block (.letv 1 (.sat 0 (.lit 0)) (.seq (.assign 2 (.expr (.lit 0))) (.exit 0)))) =
      true := by
  decide

/-- An element popped (`.pop`) moves out: a form `SK.ofStmt` does not read,
    so the same record is refused. -/
example : FnEmb.ok
    { J := false, own := [], rv := [], regs := [], n := 4,
      e := .block (.bind [] (0, 0) (2, 2)
        (.scope (0, 0) (2, 2) []
          (.seq (0, 0) (2, 2) (.assign []) (.exit [])))),
      z0 := [], C := (0, 0), KC := ([1], [1]), R := [] }
    [] [⟨0, [⟨[], [], true⟩], [⟨[], [], 0⟩]⟩] [⟨3, []⟩] 0
    (bodyFn <| .block (.letv 1 (.pop 0) (.seq (.assign 2 (.expr (.lit 0))) (.exit 0)))) =
      false := by
  decide

/-- The view's record with its binding placed past the block's last
    operation is refused: no walk reaches it. -/
example : FnEmb.ok
    { J := false, own := [], rv := [], regs := [], n := 4,
      e := .block (.bind [] (0, 1) (2, 2)
        (.scope (0, 1) (2, 2) []
          (.seq (0, 1) (2, 2) (.assign []) (.exit [])))),
      z0 := [], C := (0, 0), KC := ([1], [1]), R := [] }
    [] [⟨0, [⟨[], [], true⟩], [⟨[], [], 0⟩]⟩] [⟨3, []⟩] 0
    (bodyFn <| .block (.letv 1 (.view 0) (.seq (.assign 2 (.expr (.lit 0))) (.exit 0)))) = false := by
  decide

/-- A `sink` parameter (`eat`, from the certify corpus: `@ eat sink (Vec i) v
    → i { ^ (vec_len v) }`): the graph opens with its arrival, the value made
    in register `4` and moved in (`new 4; copy 0 4; off 4`, `k0 := 3`), and
    ends with its drop, the end of the parameter's scope (`dropForce 0`). The
    body is embedded between the two. -/
example : FnEmb.ok
  { J := false, own := [0], rv := [], regs := [], n := 5,
    e := (.scope (0, 6) (nat_lit 0x24, nat_lit 0x36) [.dropForce 0, .off 5] (.block (.seq (0, 6) (nat_lit 0x24, nat_lit 0x36) (.bind [.read 0, .copy 5 0, .read 5] (0, 6) (nat_lit 0x24, nat_lit 0x36) (.scope (0, 6) (nat_lit 0x24, nat_lit 0x36) [] (.assign []))) (.exit [])))),
    z0 := D.Tie.ofMask (nat_lit 0x36), C := (0, 8), KC := (D.Tie.ofMask (nat_lit 0x25), D.Tie.ofMask (nat_lit 0x37)), R := D.Tie.ofMask (nat_lit 0x30), k0 := 3 }
    [] [⟨3, [⟨[.new 1, .copy 0 1, .off 1, .read 0, .copy 2 0, .read 2, .dropForce 0, .off 2], [],
      true⟩], [⟨[.empty, .empty, .empty], [], 0⟩]⟩] [⟨4, [0, 4, 5]⟩] 0
    { params := [(.sink, (.vec .int))], resTy := .int, resOwn := false, lends := [], rholds := [],
      outHolds := [], nvars := 4,
      body := .block (.seq (.letv 2 (.expr (.len 0)) (.assign 1 (.expr .any))) (.exit 0)) } =
      true := by
  decide

/-- The same record promising the parameter's slot off where the body starts
    is refused: its arrival leaves the flag set (`preB`). -/
example : FnEmb.ok
  { J := false, own := [0], rv := [], regs := [], n := 5,
    e := (.scope (0, 6) (nat_lit 0x24, nat_lit 0x36) [.dropForce 0, .off 5] (.block (.seq (0, 6) (nat_lit 0x24, nat_lit 0x36) (.bind [.read 0, .copy 5 0, .read 5] (0, 6) (nat_lit 0x24, nat_lit 0x36) (.scope (0, 6) (nat_lit 0x24, nat_lit 0x36) [] (.assign []))) (.exit [])))),
    z0 := D.Tie.ofMask (nat_lit 0x37), C := (0, 8), KC := (D.Tie.ofMask (nat_lit 0x25), D.Tie.ofMask (nat_lit 0x37)), R := D.Tie.ofMask (nat_lit 0x30), k0 := 3 }
    [] [⟨3, [⟨[.new 1, .copy 0 1, .off 1, .read 0, .copy 2 0, .read 2, .dropForce 0, .off 2], [],
      true⟩], [⟨[.empty, .empty, .empty], [], 0⟩]⟩] [⟨4, [0, 4, 5]⟩] 0
    { params := [(.sink, (.vec .int))], resTy := .int, resOwn := false, lends := [], rholds := [],
      outHolds := [], nvars := 4,
      body := .block (.seq (.letv 2 (.expr (.len 0)) (.assign 1 (.expr .any))) (.exit 0)) } =
      false := by
  decide


/-- An early return (`@ f i n → i { ? < n 2 { ^ n } {} ^ 0 }`, AGORA-1130):
    the compiler gives each return its own block, `1` and `3`, both with no
    operation and no successor. The function's block ends at the first,
    where the early exit lands; the last exit lands at the second, a point
    the body ends at alike (`AtEq`), so its record is `.exitAt [] (3, 0)`. -/
example : FnEmb.ok
  { J := false, own := [], rv := [], regs := [], n := 5,
    e := (.scope (1, 0) (nat_lit 0xc, nat_lit 0xf) [] (.block (.seq (3, 0) (nat_lit 0xc, nat_lit 0xf) (.bind [] (0, 0) (nat_lit 0x8, nat_lit 0xf) (.scope (3, 0) (nat_lit 0xc, nat_lit 0xf) [] (.bind [] (0, 0) (nat_lit 0xc, nat_lit 0xf) (.scope (3, 0) (nat_lit 0xc, nat_lit 0xf) [] (.seq (3, 0) (nat_lit 0xc, nat_lit 0xf) (.ite (1, 0) (3, 0) (.seq (1, 0) (nat_lit 0xc, nat_lit 0xf) (.assign []) (.exit [])) .skip) (.assign [])))))) (.exitAt [] (3, 0))))),
    z0 := D.Tie.ofMask (nat_lit 0xf), C := (1, 0), KC := (D.Tie.ofMask (nat_lit 0xd), D.Tie.ofMask (nat_lit 0xf)), R := [] }
    [] [⟨0, [⟨[], [1, 2], false⟩, ⟨[], [], true⟩, ⟨[], [3], false⟩, ⟨[], [], true⟩],
      [⟨[], [], 0⟩, ⟨[], [], 0⟩, ⟨[], [], 0⟩, ⟨[], [], 0⟩]⟩] [⟨5, []⟩] 0
    { params := [(.inp, .int)], resTy := .int, resOwn := false, lends := [], rholds := [],
      outHolds := [], nvars := 5,
      body := .block (.seq (.letv 3 (.expr (.add .any (.lt (.add (.add (.lit 0) (.var 0)) .any) (.lit 0))))
        (.letv 2 (.expr .any) (.seq (.ite .any (.seq (.assign 1 (.expr (.var 0))) (.exit 0)) .skip)
          (.assign 1 (.expr .any))))) (.exit 0)) } =
      true := by
  decide

/-- The same record with the last exit landing at block `2`, which goes on
    to block `3`, is refused: a block with a successor is not an end. -/
example : FnEmb.ok
  { J := false, own := [], rv := [], regs := [], n := 5,
    e := (.scope (1, 0) (nat_lit 0xc, nat_lit 0xf) [] (.block (.seq (3, 0) (nat_lit 0xc, nat_lit 0xf) (.bind [] (0, 0) (nat_lit 0x8, nat_lit 0xf) (.scope (3, 0) (nat_lit 0xc, nat_lit 0xf) [] (.bind [] (0, 0) (nat_lit 0xc, nat_lit 0xf) (.scope (3, 0) (nat_lit 0xc, nat_lit 0xf) [] (.seq (3, 0) (nat_lit 0xc, nat_lit 0xf) (.ite (1, 0) (3, 0) (.seq (1, 0) (nat_lit 0xc, nat_lit 0xf) (.assign []) (.exit [])) .skip) (.assign [])))))) (.exitAt [] (2, 0))))),
    z0 := D.Tie.ofMask (nat_lit 0xf), C := (1, 0), KC := (D.Tie.ofMask (nat_lit 0xd), D.Tie.ofMask (nat_lit 0xf)), R := [] }
    [] [⟨0, [⟨[], [1, 2], false⟩, ⟨[], [], true⟩, ⟨[], [3], false⟩, ⟨[], [], true⟩],
      [⟨[], [], 0⟩, ⟨[], [], 0⟩, ⟨[], [], 0⟩, ⟨[], [], 0⟩]⟩] [⟨5, []⟩] 0
    { params := [(.inp, .int)], resTy := .int, resOwn := false, lends := [], rholds := [],
      outHolds := [], nvars := 5,
      body := .block (.seq (.letv 3 (.expr (.add .any (.lt (.add (.add (.lit 0) (.var 0)) .any) (.lit 0))))
        (.letv 2 (.expr .any) (.seq (.ite .any (.seq (.assign 1 (.expr (.var 0))) (.exit 0)) .skip)
          (.assign 1 (.expr .any))))) (.exit 0)) } =
      false := by
  decide

/-- A bounds check inside a call (AGORA-1130): nurlc's `vec_put` checks its
    index and panics past the end, and A2 reads it as a branch whose second
    arm panics. The graph has no branch for it: no run that ends normally or
    takes an exit goes through a panic. So its first arm is placed from where
    the branch starts (`.iteP`), inside the one block. -/
example : FnEmb.ok
  { J := false, own := [], rv := [], regs := [], n := 5,
    e := (.scope (0, 0) (nat_lit 0xc, nat_lit 0xf) [] (.block (.seq (0, 0) (nat_lit 0xc, nat_lit 0xf) (.bind [] (0, 0) (nat_lit 0x8, nat_lit 0xf) (.scope (0, 0) (nat_lit 0xc, nat_lit 0xf) [] (.bind [] (0, 0) (nat_lit 0xc, nat_lit 0xf) (.scope (0, 0) (nat_lit 0xc, nat_lit 0xf) [] (.seq (0, 0) (nat_lit 0xc, nat_lit 0xf) (.iteP (.assign [])) (.assign [])))))) (.exit [])))),
    z0 := D.Tie.ofMask (nat_lit 0xf), C := (0, 0), KC := (D.Tie.ofMask (nat_lit 0xd), D.Tie.ofMask (nat_lit 0xf)), R := [] }
    [] [⟨0, [⟨[], [], true⟩], [⟨[], [], 0⟩]⟩] [⟨5, []⟩] 0
    { params := [(.inp, .int)], resTy := .int, resOwn := false, lends := [], rholds := [],
      outHolds := [], nvars := 5,
      body := .block (.seq (.letv 3 (.expr (.var 0))
        (.letv 2 (.expr .any) (.seq (.ite .any (.assign 1 (.expr (.var 0))) .panic)
          (.assign 1 (.expr .any))))) (.exit 0)) } =
      true := by
  decide

/-- The same record for a branch whose second arm goes on (`.skip`) is
    refused: that arm needs its own way through the graph. -/
example : FnEmb.ok
  { J := false, own := [], rv := [], regs := [], n := 5,
    e := (.scope (0, 0) (nat_lit 0xc, nat_lit 0xf) [] (.block (.seq (0, 0) (nat_lit 0xc, nat_lit 0xf) (.bind [] (0, 0) (nat_lit 0x8, nat_lit 0xf) (.scope (0, 0) (nat_lit 0xc, nat_lit 0xf) [] (.bind [] (0, 0) (nat_lit 0xc, nat_lit 0xf) (.scope (0, 0) (nat_lit 0xc, nat_lit 0xf) [] (.seq (0, 0) (nat_lit 0xc, nat_lit 0xf) (.iteP (.assign [])) (.assign [])))))) (.exit [])))),
    z0 := D.Tie.ofMask (nat_lit 0xf), C := (0, 0), KC := (D.Tie.ofMask (nat_lit 0xd), D.Tie.ofMask (nat_lit 0xf)), R := [] }
    [] [⟨0, [⟨[], [], true⟩], [⟨[], [], 0⟩]⟩] [⟨5, []⟩] 0
    { params := [(.inp, .int)], resTy := .int, resOwn := false, lends := [], rholds := [],
      outHolds := [], nvars := 5,
      body := .block (.seq (.letv 3 (.expr (.var 0))
        (.letv 2 (.expr .any) (.seq (.ite .any (.assign 1 (.expr (.var 0))) .skip)
          (.assign 1 (.expr .any))))) (.exit 0)) } =
      false := by
  decide

/-- AGORA-1194: a heapless compound value binding (`.pair`, `.pack`, `.inl`,
    `.inr` with `own = false` on result and operands) runs `put x` on the
    ideal side and needs no emitted operation; returning it as a heapless
    owned result (`resOwn = true`, `own` false on the result slot) is
    accepted by `startB`, even when `J = true`. -/
example : FnEmb.ok
    { J := true, own := [], rv := [], regs := [], n := 4,
      e := .block (.bind [] (0, 0) (nat_lit 0x4, nat_lit 0x7)
        (.scope (0, 0) (nat_lit 0x4, nat_lit 0x7) []
          (.seq (0, 0) (nat_lit 0x4, nat_lit 0x7) (.assign []) (.exit [])))),
      z0 := D.Tie.ofMask (nat_lit 0x7), C := (0, 0),
      KC := (D.Tie.ofMask (nat_lit 0x4), D.Tie.ofMask (nat_lit 0x7)), R := [] }
    [] [⟨0, [⟨[], [], true⟩], [⟨[], [], 0⟩]⟩] [⟨3, []⟩] 0
    { params := [], resTy := .prod .int .int, resOwn := true, lends := [], rholds := [],
      outHolds := [], nvars := 3,
      body := .block (.letv 2 (.pair 1 1) (.seq (.assign 0 (.var 2)) (.exit 0))) } = true := by
  decide

/-- A `.pair` whose operand has a drop flag (`own 1 = true`) is refused by
    `SK.callsB`: heapful compound bindings are not placed as `SK.letMake`. -/
example : FnEmb.ok
    { J := false, own := [1], rv := [], regs := [], n := 4,
      e := .block (.bind [] (0, 0) (nat_lit 0x4, nat_lit 0x7)
        (.scope (0, 0) (nat_lit 0x4, nat_lit 0x7) []
          (.seq (0, 0) (nat_lit 0x4, nat_lit 0x7) (.assign []) (.exit [])))),
      z0 := D.Tie.ofMask (nat_lit 0x7), C := (0, 0),
      KC := (D.Tie.ofMask (nat_lit 0x4), D.Tie.ofMask (nat_lit 0x7)), R := [] }
    [] [⟨0, [⟨[], [], true⟩], [⟨[], [], 0⟩]⟩] [⟨3, []⟩] 0
    { params := [], resTy := .prod .int .int, resOwn := true, lends := [], rholds := [],
      outHolds := [], nvars := 3,
      body := .block (.letv 2 (.pair 1 1) (.seq (.assign 0 (.var 2)) (.exit 0))) } = false := by
  decide

/-- Heapless `.pack`, `.inl`, and `.inr` bindings are placed the same way. -/
example : FnEmb.ok
    { J := false, own := [], rv := [], regs := [], n := 4,
      e := .block (.bind [] (0, 0) (nat_lit 0x4, nat_lit 0x7)
        (.scope (0, 0) (nat_lit 0x4, nat_lit 0x7) []
          (.seq (0, 0) (nat_lit 0x4, nat_lit 0x7) (.assign []) (.exit [])))),
      z0 := D.Tie.ofMask (nat_lit 0x7), C := (0, 0),
      KC := (D.Tie.ofMask (nat_lit 0x4), D.Tie.ofMask (nat_lit 0x7)), R := [] }
    [] [⟨0, [⟨[], [], true⟩], [⟨[], [], 0⟩]⟩] [⟨3, []⟩] 0
    { params := [], resTy := .sum .int .int, resOwn := true, lends := [], rholds := [],
      outHolds := [], nvars := 3,
      body := .block (.letv 2 (.inl 1 .int) (.seq (.assign 0 (.var 2)) (.exit 0))) } = true := by
  decide

example : FnEmb.ok
    { J := false, own := [], rv := [], regs := [], n := 4,
      e := .block (.bind [] (0, 0) (nat_lit 0x4, nat_lit 0x7)
        (.scope (0, 0) (nat_lit 0x4, nat_lit 0x7) []
          (.seq (0, 0) (nat_lit 0x4, nat_lit 0x7) (.assign []) (.exit [])))),
      z0 := D.Tie.ofMask (nat_lit 0x7), C := (0, 0),
      KC := (D.Tie.ofMask (nat_lit 0x4), D.Tie.ofMask (nat_lit 0x7)), R := [] }
    [] [⟨0, [⟨[], [], true⟩], [⟨[], [], 0⟩]⟩] [⟨3, []⟩] 0
    { params := [], resTy := .fn [3] .any, resOwn := true, lends := [], rholds := [],
      outHolds := [], nvars := 3,
      body := .block (.letv 2 (.pack [] .int [] 1 []) (.seq (.assign 0 (.var 2)) (.exit 0))) } =
      true := by
  decide

/-! ### An owned result handed over (AGORA-1271) -/

/-- A function returning an owned vector it makes, `{ w = new; r = w; ^ }`
    (`res` is `0`, `w` is `1`). -/
private def newRetFn (resOwn : Bool) : Fn :=
  { params := [], resTy := .vec .int, resOwn := resOwn, lends := [], rholds := [],
    outHolds := [], nvars := 2,
    body := .block (.seq (.letv 1 (.new .int) (.assign 0 (.var 1))) (.exit 0)) }

/-- Its graph as tv emits it: one returning block, `w`'s block made in slot
    `0` and moved to `RES` (slot `1`) where nurlc clears `w`'s flag, then the
    `ret`'s hand-over `sink RES; off RES`. The map ties slot `0` to `w` and
    `RES` to the result. -/
private def newRetCfg : List D.FnCFG :=
  [⟨2, [⟨[.new 0, .copy 1 0, .off 0, .sink 1, .off 1], [], true⟩], [⟨[.empty, .empty], [], 0⟩]⟩]

/-- Its record: the body from the entry to `(0, 3)`, where `w` may differ and
    is off (the ideal's scope end drops and clears it, which the binary need
    not), then the hand-over `[.sink 0, .off 0]` to the block's end. -/
private def newRetEmb (fin : Option (List D.JOp × (Nat × Nat))) : FnEmb :=
  { J := false, own := [0, 1], rv := [], regs := [], n := 6,
    e := .block (.seq (0, 3) (nat_lit 2, nat_lit 2) (.bind [.new 1] (0, 1) (nat_lit 0, nat_lit 1)
      (.scope (0, 3) (nat_lit 0, nat_lit 2) [] (.assign [.copy 0 1, .off 1]))) (.exit [])),
    z0 := ofMask 1, C := (0, 3), KC := (ofMask 2, ofMask 2), R := [], fin := fin }

/-- The record with its hand-over is accepted. -/
example : (newRetEmb (some ([.sink 0, .off 0], (0, 5)))).ok [] newRetCfg [⟨2, [1, 0]⟩] 0
    (newRetFn true) = true := by
  decide

/-- Without it the body does not end where the function returns: refused. -/
example : (newRetEmb none).ok [] newRetCfg [⟨2, [1, 0]⟩] 0 (newRetFn true) = false := by
  decide

/-- A graph whose `ret` sinks `w`'s slot instead of `RES` (`sink 0`): the
    walk runs `[.sink 1, .off 0]`, a `sink` of `w`, not of the result, and
    the record is refused (`handB`). -/
example : (newRetEmb (some ([.sink 1, .off 0], (0, 5)))).ok []
    [⟨2, [⟨[.new 0, .copy 1 0, .off 0, .sink 0, .off 1], [], true⟩], [⟨[.empty, .empty], [], 0⟩]⟩]
    [⟨2, [1, 0]⟩] 0 (newRetFn true) = false := by
  decide

/-- A hand-over in a function whose result is not owned is refused. -/
example : (newRetEmb (some ([.sink 0, .off 0], (0, 5)))).ok [] newRetCfg [⟨2, [1, 0]⟩] 0
    (newRetFn false) = false := by
  decide

end D.Tie
