module

public import D.Path

@[expose] public section

/-!
# D6: renaming a graph's slots (AGORA-1100, step 2b)

The extractor numbers a function's slots in the order it meets them in the
LLVM IR; A2 numbers its variables as the translation's term in Program.lean
does, not as the core IR does: a parameter keeps its core-IR id, the result
is variable `np`, any other variable is its id + 1 (`k < np ? k : k + 1`), a
closure's code is numbered afresh, and the term has `nvars` variables in all.
The simulation relates a slot to the A2 variable of the same number
(`D.Tie.FrameRel`), so a graph is read through a map `φ` from its slots
toward A2's variables (the emitter's claim, made with that numbering: a slot
tied to no variable gets a number of its own at or past `nvars`; only `φ`'s
injectivity is checked here).

An injective `φ` changes nothing a run can tell: every operation of a path
renamed by `φ` succeeds or fails exactly as the original does, and the run
ends with the same live blocks and an empty journal exactly when the original
does (`runJC_ren`, `runJCPre_ren`). So the paths of the renamed graph
(`CFG.ren`) are the renamed paths of the original (`PathIn_ren`,
`PathPre_ren`), and what `D.checkCFGs` proved of the original holds of the
renamed graph (`safe_ren`), with no second check in the kernel.
-/

namespace D

/-- `φ` maps distinct slots to distinct slots. -/
def SlotInj (φ : Slot → Slot) : Prop := ∀ a b, φ a = φ b → a = b

def JOp.ren (φ : Slot → Slot) : JOp → JOp
  | .new s => .new (φ s)
  | .put s => .put (φ s)
  | .lent s => .lent (φ s)
  | .clr s => .clr (φ s)
  | .sink s => .sink (φ s)
  | .copy d s => .copy (φ d) (φ s)
  | .off s => .off (φ s)
  | .drop s => .drop (φ s)
  | .dropForce s => .dropForce (φ s)
  | .read s => .read (φ s)
  | .jpush s f => .jpush (φ s) (φ f)
  | .jforget s => .jforget (φ s)
  | .panicPt => .panicPt

/-- A journal entry renamed. -/
def renP (φ : Slot → Slot) (p : Slot × Slot) : Slot × Slot := (φ p.1, φ p.2)

/-- `st'` is `st` with its slots renamed by `φ`: each slot's block and flag
    are those of its image, the blocks are the same, and the journal is
    renamed. (A slot outside `φ`'s image is never named by a renamed run.) -/
structure RenSt (φ : Slot → Slot) (st st' : JState) : Prop where
  val : ∀ x, st'.fr.val (φ x) = st.fr.val x
  flg : ∀ x, st'.fr.flg (φ x) = st.fr.flg x
  next : st'.fr.next = st.fr.next
  live : st'.live = st.live
  lentB : st'.lentB = st.lentB
  jr : st'.jr = st.jr.map (renP φ)

theorem renSt_init (φ : Slot → Slot) : RenSt φ JState.init JState.init :=
  ⟨fun _ => rfl, fun _ => rfl, rfl, rfl, rfl, rfl⟩

theorem upd_ren {α : Type} {φ : Slot → Slot} (hφ : SlotInj φ) {f f' : Slot → α}
    (hf : ∀ x, f' (φ x) = f x) (s : Slot) (a : α) (x : Slot) :
    upd f' (φ s) a (φ x) = upd f s a x := by
  unfold upd
  by_cases h : x = s
  · subst h; simp
  · have : φ x ≠ φ s := fun e => h (hφ _ _ e)
    simp [h, this, hf]

theorem drainGo_ren {φ : Slot → Slot} {fr fr' : Fr}
    (hv : ∀ x, fr'.val (φ x) = fr.val x) (hg : ∀ x, fr'.flg (φ x) = fr.flg x) :
    ∀ (jr : List (Slot × Slot)) (live : List Nat),
      drainGo fr' (jr.map (renP φ)) live = drainGo fr jr live
  | [], _ => rfl
  | (s, f) :: rest, live => by
    simp only [List.map, renP, drainGo, hv, hg]
    split
    · split
      · split
        · exact drainGo_ren hv hg rest _
        · rfl
      · rfl
    · exact drainGo_ren hv hg rest live

theorem beq_ren {φ : Slot → Slot} (hφ : SlotInj φ) (a b : Slot) : (φ a == φ b) = (a == b) := by
  by_cases h : a = b
  · subst h; simp
  · have : φ a ≠ φ b := fun e => h (hφ _ _ e)
    rw [beq_false_of_ne this, beq_false_of_ne h]

/-- One step: both fail, or both succeed into renamed states. -/
def StepRen (φ : Slot → Slot) : Option JState → Option JState → Prop
  | none, none => True
  | some t, some t' => RenSt φ t t'
  | _, _ => False

theorem stepJC_ren {φ : Slot → Slot} (hφ : SlotInj φ) {st st' : JState}
    (h : RenSt φ st st') (o : JOp) :
    StepRen φ (stepJC st o) (stepJC st' (o.ren φ)) := by
  obtain ⟨hv, hg, hn, hl, hb, hj⟩ := h
  have uv := upd_ren hφ hv
  have ug := upd_ren hφ hg
  cases o with
  | new s =>
    simp only [stepJC, JOp.ren, StepRen]
    exact ⟨fun x => by rw [hn]; exact uv s _ x, fun x => ug s true x, by rw [hn], by rw [hn, hl],
      hb, hj⟩
  | put s =>
    simp only [stepJC, JOp.ren, StepRen]
    exact ⟨fun x => uv s none x, fun x => ug s false x, hn, hl, hb, hj⟩
  | lent s =>
    simp only [stepJC, JOp.ren, StepRen]
    exact ⟨fun x => by rw [hn]; exact uv s _ x, fun x => ug s false x, by rw [hn], hl,
      by rw [hb, hn], hj⟩
  | clr s =>
    simp only [stepJC, JOp.ren, hg, hv, hl]
    split
    · split
      · split
        · exact ⟨hv, fun x => ug s false x, hn, rfl, hb, hj⟩
        · trivial
      · trivial
    · exact ⟨hv, hg, hn, hl, hb, hj⟩
  | sink s =>
    simp only [stepJC, JOp.ren, hv, hl]
    split
    · split
      · exact ⟨hv, hg, hn, rfl, hb, hj⟩
      · trivial
    · trivial
  | copy d s =>
    simp only [stepJC, JOp.ren, StepRen]
    refine ⟨fun x => ?_, fun x => ?_, hn, hl, hb, hj⟩
    · show upd st'.fr.val (φ d) (st'.fr.val (φ s)) (φ x) = upd st.fr.val d (st.fr.val s) x
      rw [hv s]; exact uv d _ x
    · show upd st'.fr.flg (φ d) (st'.fr.flg (φ s)) (φ x) = upd st.fr.flg d (st.fr.flg s) x
      rw [hg s]; exact ug d _ x
  | off s =>
    simp only [stepJC, JOp.ren, StepRen]
    exact ⟨hv, fun x => ug s false x, hn, hl, hb, hj⟩
  | drop s =>
    simp only [stepJC, JOp.ren, hg, hv, hl]
    split
    · split
      · split
        · exact ⟨hv, hg, hn, rfl, hb, hj⟩
        · trivial
      · trivial
    · exact ⟨hv, hg, hn, hl, hb, hj⟩
  | dropForce s =>
    simp only [stepJC, JOp.ren, hv, hl]
    split
    · split
      · exact ⟨hv, hg, hn, rfl, hb, hj⟩
      · trivial
    · trivial
  | read s =>
    simp only [stepJC, JOp.ren, hv, hl, hb]
    split
    · split
      · exact ⟨hv, hg, hn, hl, hb, hj⟩
      · trivial
    · exact ⟨hv, hg, hn, hl, hb, hj⟩
  | jpush s f =>
    simp only [stepJC, JOp.ren]
    have hany : (st'.jr.any fun p => p.1 == φ s) = (st.jr.any fun p => p.1 == s) := by
      rw [hj, List.any_map]
      congr 1
      funext p
      exact beq_ren hφ p.1 s
    rw [hany]
    split
    · trivial
    · exact ⟨hv, hg, hn, hl, hb, by simp [hj, renP]⟩
  | jforget s =>
    simp only [stepJC, JOp.ren, StepRen]
    refine ⟨hv, hg, hn, hl, hb, ?_⟩
    show (st'.jr.filter fun p => p.1 != φ s) = (st.jr.filter fun p => p.1 != s).map (renP φ)
    rw [hj, List.filter_map]
    congr 1
    apply List.filter_congr
    intro p _
    simp only [Function.comp, renP, bne, beq_ren hφ]
  | panicPt =>
    have hd : drainJ st'.fr st'.jr st'.live = drainJ st.fr st.jr st.live := by
      unfold drainJ; rw [hj, drainGo_ren hv hg, hl]
    simp only [stepJC, JOp.ren, hd]
    split
    · exact ⟨hv, hg, hn, hl, hb, hj⟩
    · trivial

theorem runJC_ren {φ : Slot → Slot} (hφ : SlotInj φ) :
    ∀ (os : List JOp) {st st' : JState}, RenSt φ st st' →
      runJC (os.map (JOp.ren φ)) st' = runJC os st
  | [], st, st', h => by
    simp only [List.map, runJC, h.live, h.jr, List.isEmpty_map]
  | o :: os, st, st', h => by
    have hs := stepJC_ren hφ h o
    simp only [List.map, runJC]
    revert hs
    cases stepJC st o <;> cases stepJC st' (o.ren φ) <;> intro hs
    all_goals first | rfl | exact runJC_ren hφ os hs | (simp [StepRen] at hs)

theorem runJCPre_ren {φ : Slot → Slot} (hφ : SlotInj φ) :
    ∀ (os : List JOp) {st st' : JState}, RenSt φ st st' →
      runJCPre (os.map (JOp.ren φ)) st' = runJCPre os st
  | [], _, _, _ => rfl
  | o :: os, st, st', h => by
    have hs := stepJC_ren hφ h o
    simp only [List.map, runJCPre]
    revert hs
    cases stepJC st o <;> cases stepJC st' (o.ren φ) <;> intro hs
    all_goals first | rfl | exact runJCPre_ren hφ os hs | (simp [StepRen] at hs)

/-! ## Graphs -/

def Block.ren (φ : Slot → Slot) (b : Block) : Block :=
  ⟨b.ops.map (JOp.ren φ), b.succs, b.isRet⟩

def CFG.ren (φ : Slot → Slot) (cfg : CFG) : CFG := cfg.map (Block.ren φ)

theorem CFG.ren_get {φ : Slot → Slot} {cfg : CFG} {i : Nat} {blk : Block}
    (h : (cfg.ren φ)[i]? = some blk) : ∃ b, cfg[i]? = some b ∧ blk = b.ren φ := by
  unfold CFG.ren at h
  rw [List.getElem?_map] at h
  cases hb : cfg[i]? with
  | none => simp [hb] at h
  | some b => simp only [hb, Option.map_some, Option.some.injEq] at h; exact ⟨b, rfl, h.symm⟩

/-- A path of the renamed graph is a path of the original, renamed. -/
theorem PathIn_ren {φ : Slot → Slot} {cfg : CFG} {i : Nat} {ops : List JOp}
    (h : PathIn (cfg.ren φ) i ops) : ∃ o, PathIn cfg i o ∧ ops = o.map (JOp.ren φ) := by
  induction h with
  | ret hg hs hr =>
    obtain ⟨b, hb, rfl⟩ := CFG.ren_get hg
    exact ⟨b.ops, .ret hb hs hr, rfl⟩
  | edge hg hj _ ih =>
    obtain ⟨b, hb, rfl⟩ := CFG.ren_get hg
    obtain ⟨o, ho, rfl⟩ := ih
    exact ⟨b.ops ++ o, .edge hb hj ho, by simp [Block.ren]⟩

theorem PathPre_ren {φ : Slot → Slot} {cfg : CFG} {i : Nat} {ops : List JOp}
    (h : PathPre (cfg.ren φ) i ops) : ∃ o, PathPre cfg i o ∧ ops = o.map (JOp.ren φ) := by
  induction h with
  | stop hg hp =>
    obtain ⟨b, hb, rfl⟩ := CFG.ren_get hg
    obtain ⟨t, ht⟩ := hp
    simp only [Block.ren] at ht
    obtain ⟨o1, o2, h12, rfl, rfl⟩ := List.map_eq_append_iff.mp ht.symm
    exact ⟨o1, .stop hb ⟨o2, h12.symm⟩, rfl⟩
  | edge hg hj _ ih =>
    obtain ⟨b, hb, rfl⟩ := CFG.ren_get hg
    obtain ⟨o, ho, rfl⟩ := ih
    exact ⟨b.ops ++ o, .edge hb hj ho, by simp [Block.ren]⟩

/-- What `checkCFGs` proved of a graph holds of it with its slots renamed by
    an injective map: every path of the renamed graph to a return runs safely
    and leak-free, and no finite execution of it takes a failing step. -/
theorem safe_ren {φ : Slot → Slot} (hφ : SlotInj φ) {cfg : CFG}
    (hs : ∀ ops, PathIn cfg 0 ops → runJC ops JState.init = true)
    (hp : ∀ ops, PathPre cfg 0 ops → runJCPre ops JState.init = true) :
    (∀ ops, PathIn (cfg.ren φ) 0 ops → runJC ops JState.init = true) ∧
    (∀ ops, PathPre (cfg.ren φ) 0 ops → runJCPre ops JState.init = true) := by
  refine ⟨fun ops h => ?_, fun ops h => ?_⟩
  · obtain ⟨o, ho, rfl⟩ := PathIn_ren h
    rw [runJC_ren hφ o (renSt_init φ)]
    exact hs o ho
  · obtain ⟨o, ho, rfl⟩ := PathPre_ren h
    rw [runJCPre_ren hφ o (renSt_init φ)]
    exact hp o ho

/-! ## The map nurl-cert emits (`D.Lowers`)

Per function, the slot map is a list: slot `i < m.length` is A2 variable
`m[i]` when `m[i] < nv`, the function's variable count; the extractor's
register slots and any slot it could not tie to a variable get numbers `≥ nv`,
outside the variables. `Lowers` checks only that the list has no repeats,
which makes the map injective (`SlotMap.inj`). That a number below `nv` is
the variable the slot stands for is the emitter's claim; nothing here reads
`nv` or checks the tie (the simulation, AGORA-1100 steps 2c and 3, does). -/

structure SlotMap where
  nv : Nat
  m : List Nat
deriving DecidableEq, Repr

def Lowers (sm : SlotMap) : Bool := decide sm.m.Nodup

theorem le_foldl_max : ∀ (l : List Nat) (a : Nat), a ≤ l.foldl max a
  | [], _ => Nat.le_refl _
  | x :: t, a => Nat.le_trans (Nat.le_max_left a x) (le_foldl_max t (max a x))

theorem mem_le_foldl_max : ∀ (l : List Nat) (a : Nat), ∀ x ∈ l, x ≤ l.foldl max a
  | [], _, _, h => nomatch h
  | y :: t, a, x, h => by
    rcases List.mem_cons.mp h with rfl | h
    · exact Nat.le_trans (Nat.le_max_right a x) (le_foldl_max t (max a x))
    · exact mem_le_foldl_max t (max a y) x h

theorem nodup_getElem_inj : ∀ (l : List Nat), l.Nodup → ∀ (i j : Nat) (hi : i < l.length)
    (hj : j < l.length), l[i] = l[j] → i = j
  | [], _, _, _, hi, _, _ => nomatch hi
  | a :: t, hl, i, j, hi, hj, he => by
    obtain ⟨ha, ht⟩ := List.nodup_cons.mp hl
    match i, j, hi, hj, he with
    | 0, 0, _, _, _ => rfl
    | 0, j + 1, _, hj, he =>
      have e : a = t[j]'(Nat.lt_of_succ_lt_succ hj) := he
      exact absurd (e ▸ List.getElem_mem (Nat.lt_of_succ_lt_succ hj)) ha
    | i + 1, 0, hi, _, he =>
      have e : a = t[i]'(Nat.lt_of_succ_lt_succ hi) := he.symm
      exact absurd (e ▸ List.getElem_mem (Nat.lt_of_succ_lt_succ hi)) ha
    | i + 1, j + 1, hi, hj, he =>
      exact congrArg (· + 1) (nodup_getElem_inj t ht i j (Nat.lt_of_succ_lt_succ hi)
        (Nat.lt_of_succ_lt_succ hj) he)

/-- The map: past the list, a slot goes above every number in it. -/
def SlotMap.φ (sm : SlotMap) (i : Nat) : Nat :=
  if h : i < sm.m.length then sm.m[i] else sm.m.foldl max 0 + 1 + i

theorem SlotMap.inj {sm : SlotMap} (h : Lowers sm = true) : SlotInj sm.φ := by
  have hn : sm.m.Nodup := of_decide_eq_true h
  intro a b he
  unfold SlotMap.φ at he
  by_cases ha : a < sm.m.length <;> by_cases hb : b < sm.m.length
  · simp only [ha, hb, ↓reduceDIte] at he
    exact nodup_getElem_inj sm.m hn a b ha hb he
  · simp only [ha, hb, ↓reduceDIte] at he
    have := mem_le_foldl_max sm.m 0 _ (List.getElem_mem ha)
    exact absurd (he ▸ this) (Nat.not_le.mpr (Nat.lt_of_lt_of_le (Nat.lt_succ_self _)
      (Nat.le_add_right _ _)))
  · simp only [ha, hb, ↓reduceDIte] at he
    have := mem_le_foldl_max sm.m 0 _ (List.getElem_mem hb)
    exact absurd (he.symm ▸ this) (Nat.not_le.mpr (Nat.lt_of_lt_of_le (Nat.lt_succ_self _)
      (Nat.le_add_right _ _)))
  · simp only [ha, hb, ↓reduceDIte] at he
    exact Nat.add_left_cancel he

/-- A checked graph read through a checked map: what `checkCFGs` proved of
    the graph holds of the graph renamed by the map. (Only the map's
    injectivity is checked; that a number below `nv` is the slot's A2
    variable is the emitter's claim, not this theorem's.) -/
theorem safe_lowers {sm : SlotMap} (hl : Lowers sm = true) {cfg : CFG}
    (hs : ∀ ops, PathIn cfg 0 ops → runJC ops JState.init = true)
    (hp : ∀ ops, PathPre cfg 0 ops → runJCPre ops JState.init = true) :
    (∀ ops, PathIn (cfg.ren sm.φ) 0 ops → runJC ops JState.init = true) ∧
    (∀ ops, PathPre (cfg.ren sm.φ) 0 ops → runJCPre ops JState.init = true) :=
  safe_ren (SlotMap.inj hl) hs hp

/-- A program's checked graphs, each read through its checked map
    (`Drops.lean`'s `dropMaps`, in `dropCFGs`' order). -/
theorem checkCFGs_lowered (fns : List FnCFG) (ms : List SlotMap) (h : checkCFGs fns = true)
    (hm : ms.all Lowers = true) :
    ∀ p ∈ fns.zip ms,
      (∀ ops, PathIn (p.1.cfg.ren p.2.φ) 0 ops → runJC ops JState.init = true) ∧
      (∀ ops, PathPre (p.1.cfg.ren p.2.φ) 0 ops → runJCPre ops JState.init = true) := by
  intro ⟨f, sm⟩ hp
  obtain ⟨hf, hsm⟩ := List.of_mem_zip hp
  exact safe_lowers (List.all_eq_true.mp hm sm hsm) (checkCFGs_sound fns h f hf)
    (checkCFGs_prefix_sound fns h f hf)

end D
