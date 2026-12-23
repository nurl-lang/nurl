module

public import D.OwnFrame

@[expose] public section

/-!
# A step keeps a caller slot's ownership (AGORA-1100, step 2c-iii)

`Step.keepOwn`, adapted from `A3.Step.keepSlot`: a step leaves a slot its
statement does not name as it was, or, when the slot is the owner of a `Vec`
changed in place through a borrow (`A2.NodeOf`), still owning a value (`KO`);
and names it no more after. A call through a package is asked to pass the
slot only to `in` parameters (`CapY`: not `inout`, nor `sink`, which would
clear the slot): one that passes it `inout`, a capture
by name, opens a frozen node whose `io` records it, which the run-level
composition handles.
-/

namespace D.Tie

open A2 A3

/-- The slot is as it was, or still owns a value; when `any = false`, the
    original tree had live heap addresses (`T.ids ≠ []`), as every `Vec` edit
    in place does (so a heapless slot is left unchanged). -/
def KOA (any : Bool) (a b : Option A2.Slot) : Prop :=
  b = a ∨ ∃ T T', a = some ⟨true, some T⟩ ∧ b = some ⟨true, some T'⟩ ∧ (any = true ∨ T.ids ≠ [])

/-- The slot is unchanged, or remains owned while its original value `T` had
    nonempty heap IDs (`T.ids ≠ []`). -/
abbrev KO := KOA false

theorem KOA.to_any {any : Bool} {a b : Option A2.Slot} (h : KO a b) : KOA any a b :=
  h.imp id (fun ⟨T, T', h1, h2, h3⟩ => ⟨T, T', h1, h2, h3.elim (fun e => by cases e) .inr⟩)

theorem mem_idsL_of_mem {e : Val} {es : List Val} (he : e ∈ es) {i : Nat} (hi : i ∈ e.ids) :
    i ∈ A2.idsL es := by
  induction es with
  | nil => cases he
  | cons x xs ih =>
    simp only [A2.idsL, List.mem_append]
    rcases List.mem_cons.mp he with rfl | he
    · exact .inl hi
    · exact .inr (ih he)

theorem sub_mem_ids {v T : Val} (h : Sub v T) {i : Nat} (hi : i ∈ v.ids) : i ∈ T.ids := by
  induction h with
  | refl => exact hi
  | child he _ ih =>
    simp only [Val.ids, List.mem_cons]
    exact .inr (.inr (mem_idsL_of_mem he ih))
  | fst _ ih => simp only [Val.ids, List.mem_append]; exact .inl ih
  | snd _ ih => simp only [Val.ids, List.mem_append]; exact .inr ih
  | inl _ ih => simpa [Val.ids] using ih
  | inr _ ih => simpa [Val.ids] using ih
  | pkg _ ih => simpa [Val.ids] using ih

theorem NodeOf.ids_ne_nil {m : Mem} {x ow : Var} {T : Val} {t : Ty} {c d : Nat} {es : List Val}
    (h : NodeOf m x ow T t c d es) : T.ids ≠ [] := by
  have hc : c ∈ T.ids := by
    rcases h.2.2.2 with ⟨_, rfl⟩ | ⟨_, hsub⟩
    · simp [Val.ids]
    · exact sub_mem_ids hsub (by simp [Val.ids])
  intro he; rw [he] at hc; cases hc

/-- A call through a package passes the slot `y` only to `in` parameters. -/
def CapY (P : Prog) (st : Var → Option A2.Slot) (nv : Nat) (y : Var) : Stmt → Prop
  | .seq a _ => CapY P st nv y a
  | .scope _ s => CapY P st nv y s
  | .scopeD _ _ s => CapY P st nv y s
  | .rbind _ s => CapY P st nv y s
  | .frozen _ _ s => CapY P st nv y s
  | .catchR _ _ s => CapY P st nv y s
  | .scopeL _ _ _ s => CapY P st nv y s
  | .block s => CapY P st nv y s
  | .give _ _ _ s => CapY P st nv y s
  | .callc _ c j _σ zs _ => ∀ o fs te ms env cs f fn, st c = some ⟨o, some (.pkg fs te ms env cs)⟩ →
      fs[j]? = some f → P[f]? = some fn →
      -- (AGORA-1528: nor does its code write a capture back)
      fn.thruBk = [] ∧ ∀ p ∈ fn.params.zip (nv :: zs ++ cs.map (·.1)),
      p.1.1 ≠ .inp → p.2 ∈ nv :: zs ∨ p.2 ≠ y
  | _ => True

local macro "nm_close" : tactic => `(tactic| simp_all only [Stmt.nm, Rhs.vars, Expr.vars, Edit.vars,
  List.mem_cons, List.mem_append, List.not_mem_nil, List.mem_singleton, or_false, false_or, not_or,
  not_false_eq_true, and_true, true_and, and_self, ne_eq, List.cons_append, List.nil_append,
  List.mem_map, List.map_nil])

/-- An owner set to a tree, from a heap-bearing owner: still owning. -/
theorem ko_set {m m1 : Mem} {y ow : Var} {T T' : Val} (h1 : m1.st y = m.st y)
    (hn : m1.st ow = some ⟨true, some T⟩) (hids : T.ids ≠ []) :
    KO (m.st y) ((m1.set ow ⟨true, some T'⟩).st y) := by
  by_cases hyo : y = ow
  · subst hyo
    refine Or.inr ⟨T, T', by rw [← h1, hn], by simp [Mem.set], .inr hids⟩
  · left; simp only [Mem.set_st]; rw [upd_ne _ _ hyo]; exact h1

theorem Step.keepOwn {P : Prog} {m : Mem} {s : Stmt} {r : Res} (h : Step P m s r) :
    ∀ {y : Var}, CapY P m.st m.nv y s →
      y ∉ s.nm → y < m.nv → KO (m.st y) (r.mem.st y) ∧ ∀ m' s', r = .ok m' s' → y ∉ s'.nm := by
  induction h with
  | seqSkip =>
    intro y _ hyn _
    exact ⟨Or.inl rfl, fun _ _ he => by cases he; nm_close⟩
  | seqL _ ih =>
    intro y hck hyn hlt
    have hyn' : y ∉ _ := fun h => hyn (List.mem_append_left _ h)
    obtain ⟨h1, h2⟩ := ih hck hyn' hlt
    exact ⟨h1, fun _ _ he => by cases he; have := h2 _ _ rfl; nm_close⟩
  | seqP _ ih =>
    intro y hck hyn hlt
    exact ⟨(ih hck (fun h => hyn (List.mem_append_left _ h)) hlt).1, fun _ _ he => by cases he⟩
  | @letv m' x r s v o0 hx he =>
    intro y _ hyn _
    simp only [Stmt.nm, List.cons_append, List.mem_cons, List.mem_append, not_or] at hyn
    refine ⟨?_, fun _ _ he' => by cases he'; nm_close⟩
    show KO _ ((m'.set x _).st y); refine Or.inl ?_
    rw [Mem.set_st, upd_ne _ _ hyn.1, EvalR.st_ne he hyn.2.1]
  | letvP _ => intro _ _ _ _; exact ⟨Or.inl rfl, fun _ _ he => by cases he⟩
  | @letvU x t s hx =>
    intro y _ hyn _
    simp only [Stmt.nm, List.cons_append, List.mem_cons, List.mem_append, not_or] at hyn
    refine ⟨?_, fun _ _ he' => by cases he'; nm_close⟩
    show KO _ ((Mem.set _ x _).st y); refine Or.inl ?_
    rw [Mem.set_st, upd_ne _ _ hyn.1]
  | @letcall m' x f args s fn hf hx hb =>
    intro y _ hyn hlt
    simp only [Stmt.nm, List.cons_append, List.mem_cons, List.mem_append, not_or] at hyn
    obtain ⟨hyx, hya, hys⟩ := hyn
    refine ⟨?_, fun _ _ he => ?_⟩
    · show KO _ ((({ (m'.set x _).set (m.nv + fn.params.length) _ with nv := _ } : Mem)).st y); refine Or.inl ?_
      simp only [Mem.set_st]
      rw [upd_ne _ _ (ne_add_of_lt hlt _), upd_ne _ _ hyx]
      exact BindParams.keep hb (Nat.lt_of_lt_of_le hlt (Nat.le_add_right _ 0))
        (fun p hp e => absurd (e ▸ (List.of_mem_zip hp).2) hya)
    · cases he
      simp only [callStmt, Stmt.nm, List.mem_cons, List.mem_append, not_or]
      refine ⟨hyx, fun hm => ?_, hys⟩
      rcases nm_callIn hm with h | h | ⟨i, b, t, hi, he⟩ | ⟨p, hp, he⟩
      · exact Nat.lt_irrefl _ (Nat.lt_of_lt_of_le hlt h)
      · exact hyx h
      rotate_left
      · obtain ⟨t, ht⟩ := Fn.mem_thruOn (Fn.mem_thruBk.mp hp).1
        have hil : p < args.length := by
          rw [← BindParams.len hb]; exact (List.getElem?_eq_some_iff.mp ht).1
        exact hya (he ▸ getD_mem hil 0)
      · have hil : i < args.length := by
          rw [← BindParams.len hb]; exact (List.getElem?_eq_some_iff.mp hi).1
        exact hya (he ▸ getD_mem hil 0)
  | @scopeSkip x sl a' hx hd =>
    intro y _ hyn _
    simp only [Stmt.nm, List.mem_cons, not_or] at hyn
    exact ⟨Or.inl <| by show (({ m with alloc := a' } : Mem).remove x).st y = _; simp [upd_ne _ _ hyn.1],
      fun _ _ he => by cases he; nm_close⟩
  | scopeIn _ ih =>
    intro y hck hyn hlt
    simp only [Stmt.nm, List.mem_cons, not_or] at hyn
    obtain ⟨h1, h2⟩ := ih hck hyn.2 hlt
    exact ⟨h1, fun _ _ he => by cases he; have := h2 _ _ rfl; nm_close⟩
  | @scopeP m1 x s sl a' _ hx hd ih =>
    intro y hck hyn hlt
    simp only [Stmt.nm, List.mem_cons, not_or] at hyn
    refine ⟨?_, fun _ _ he => by cases he⟩
    show KO _ ((({ m1 with alloc := a' } : Mem).remove x).st y)
    simp only [Mem.remove_st]; rw [upd_ne _ _ hyn.1]; exact (ih hck hyn.2 hlt).1
  | @rbindSkip p w0 hp =>
    intro y _ hyn _
    simp only [Stmt.nm, List.mem_cons, not_or] at hyn
    exact ⟨Or.inl <| by show (m.remove p).st y = _; simp [upd_ne _ _ hyn.1], fun _ _ he => by cases he; nm_close⟩
  | rbindIn _ ih =>
    intro y hck hyn hlt
    simp only [Stmt.nm, List.mem_cons, not_or] at hyn
    obtain ⟨h1, h2⟩ := ih hck hyn.2 hlt
    exact ⟨h1, fun _ _ he => by cases he; have := h2 _ _ rfl; nm_close⟩
  | @rbindP m1 p s w0 _ hp ih =>
    intro y hck hyn hlt
    simp only [Stmt.nm, List.mem_cons, not_or] at hyn
    refine ⟨?_, fun _ _ he => by cases he⟩
    show KO _ ((m1.remove p).st y)
    simp only [Mem.remove_st]; rw [upd_ne _ _ hyn.1]; exact (ih hck hyn.2 hlt).1
  | frozenSkip => intro _ _ _ _; exact ⟨Or.inl rfl, fun _ _ he => by cases he; nm_close⟩
  | blockSkip => intro _ _ _ _; exact ⟨Or.inl rfl, fun _ _ he => by cases he; nm_close⟩
  | blockExit hx =>
    intro y _ hyn _
    exact ⟨Or.inl rfl, fun _ _ he => by cases he; exact fun h => hyn (hx.nm h)⟩
  | loop => intro _ y hyn _; exact ⟨Or.inl rfl, fun _ _ he => by cases he; simp_all [Stmt.nm]⟩
  | frozenIn _ ih | blockIn _ ih =>
    intro y hck hyn hlt
    obtain ⟨h1, h2⟩ := ih hck hyn hlt
    exact ⟨h1, fun _ _ he => by cases he; have := h2 _ _ rfl; exact this⟩
  | frozenP _ ih | blockP _ ih =>
    intro y hck hyn hlt
    exact ⟨(ih hck hyn hlt).1, fun _ _ he => by cases he⟩
  | giveIn _ ih =>
    intro y hck hyn hlt
    simp only [Stmt.nm, List.mem_cons, not_or] at hyn
    obtain ⟨h1, h2⟩ := ih hck hyn.2.2 hlt
    exact ⟨h1, fun _ _ he => by cases he; have := h2 _ _ rfl; nm_close⟩
  | giveP _ ih =>
    intro y hck hyn hlt
    simp only [Stmt.nm, List.mem_cons, not_or] at hyn
    exact ⟨(ih hck hyn.2.2 hlt).1, fun _ _ he => by cases he⟩
  | giveSkip => intro _ y hyn _; exact ⟨Or.inl rfl, fun _ _ he => by cases he; nm_close⟩
  | @assign m1 x r v o0 sl a' _ he hx hd =>
    intro y _ hyn _
    simp only [Stmt.nm, List.mem_cons, not_or] at hyn
    refine ⟨?_, fun _ _ he' => by cases he'; nm_close⟩
    show KO _ ((({ m1 with alloc := a' } : Mem).set x _).st y); refine Or.inl ?_
    simp only [Mem.set_st]; rw [upd_ne _ _ hyn.1]; exact EvalR.st_ne he hyn.2
  | assignP _ => intro _ _ _ _; exact ⟨Or.inl rfl, fun _ _ he => by cases he⟩
  | iteT _ _ => intro _ _ _ _; exact ⟨Or.inl rfl, fun _ _ he => by cases he; nm_close⟩
  | iteF _ => intro _ _ _ _; exact ⟨Or.inl rfl, fun _ _ he => by cases he; nm_close⟩
  | «while» => intro _ _ _ _; exact ⟨Or.inl rfl, fun _ _ he => by cases he; nm_close⟩
  | @push m1 x y' v t c d es ht _ _ _ =>
    intro y _ hyn _
    simp only [Stmt.nm, List.mem_cons, List.not_mem_nil, or_false, not_or] at hyn
    refine ⟨?_, fun _ _ he => by cases he; nm_close⟩
    show KO _ ((m1.set x _).st y); refine Or.inl ?_
    simp only [Mem.set_st]; rw [upd_ne _ _ hyn.1]; exact TakeVal.st_ne ht hyn.2
  | @pushRealloc m1 x y' v t c d es ht _ _ _ =>
    intro y _ hyn _
    simp only [Stmt.nm, List.mem_cons, List.not_mem_nil, or_false, not_or] at hyn
    refine ⟨?_, fun _ _ he => by cases he; nm_close⟩
    show KO _ ((({ m1 with alloc := _, nid := _ } : Mem).set x _).st y); refine Or.inl ?_
    simp only [Mem.set_st]; rw [upd_ne _ _ hyn.1]; exact TakeVal.st_ne ht hyn.2
  | @editPush m1 b x y' ow v T T' t c d es ht hn _ =>
    intro y _ hyn _
    simp only [Stmt.nm, Edit.vars, List.mem_cons, List.not_mem_nil, or_false, not_or] at hyn
    refine ⟨?_, fun _ _ he => by cases he; nm_close⟩
    have h1 := TakeVal.st_ne ht hyn.2
    show KO _ ((m1.set ow _).st y)
    exact ko_set h1 hn.2.2.1 (NodeOf.ids_ne_nil hn)
  | @editPushRealloc m1 b x y' ow v T T' t c d es ht hn _ =>
    intro y _ hyn _
    simp only [Stmt.nm, Edit.vars, List.mem_cons, List.not_mem_nil, or_false, not_or] at hyn
    refine ⟨?_, fun _ _ he => by cases he; nm_close⟩
    have h1 := TakeVal.st_ne ht hyn.2
    show KO _ ((({ m1 with alloc := _, nid := _ } : Mem).set ow _).st y)
    exact ko_set (m1 := { m1 with alloc := _, nid := _ }) h1 hn.2.2.1 (NodeOf.ids_ne_nil hn)
  | @editTrunc b x ow i n T T' t c d es a' _ hn _ _ =>
    intro y _ hyn _
    simp only [Stmt.nm, List.mem_cons, not_or] at hyn
    refine ⟨?_, fun _ _ he => by cases he; nm_close⟩
    show KO _ ((({ m with alloc := a' } : Mem).set ow _).st y)
    exact ko_set (m1 := { m with alloc := a' }) rfl hn.2.2.1 (NodeOf.ids_ne_nil hn)
  | @editSet m1 b x y' ow i n v T T' t c d es a' _ _ ht hn _ _ =>
    intro y _ hyn _
    simp only [Stmt.nm, Edit.vars, List.mem_cons, List.mem_append, List.not_mem_nil, or_false,
      not_or] at hyn
    refine ⟨?_, fun _ _ he => by cases he; nm_close⟩
    have h1 := TakeVal.st_ne ht hyn.2.2
    show KO _ ((({ m1 with alloc := a' } : Mem).set ow _).st y)
    exact ko_set (m1 := { m1 with alloc := a' }) h1 hn.2.2.1 (NodeOf.ids_ne_nil hn)
  | @editSetOOB m1 b x y' ow i n v T t c d es a' _ ht _ _ _ =>
    intro y _ hyn _
    simp only [Stmt.nm, Edit.vars, List.mem_cons, List.mem_append, List.not_mem_nil, or_false,
      not_or] at hyn
    exact ⟨Or.inl (TakeVal.st_ne ht hyn.2.2), fun _ _ he => by cases he; nm_close⟩
  | @insert m1 x y' i n v t c d es _ ht _ _ _ =>
    intro y _ hyn _
    simp only [Stmt.nm, List.mem_cons, not_or] at hyn
    refine ⟨?_, fun _ _ he => by cases he; nm_close⟩
    show KO _ ((m1.set x _).st y); refine Or.inl ?_
    simp only [Mem.set_st]; rw [upd_ne _ _ hyn.1]; exact TakeVal.st_ne ht hyn.2.1
  | @withElem v x i s t c d n es _ _ _ _ _ hx =>
    intro y _ hyn _
    simp only [Stmt.nm, List.cons_append, List.mem_cons, List.mem_append, not_or] at hyn
    refine ⟨?_, fun _ _ he => by cases he; nm_close⟩
    show KO _ (((m.set v _).set x _).st y); refine Or.inl ?_
    simp only [Mem.set_st]; rw [upd_ne _ _ hyn.1, upd_ne _ _ hyn.2.1]
  | withElemOOB _ _ _ _ | takeBOOB _ _ _ => intro _ _ _ _; exact ⟨Or.inl rfl, fun _ _ he => by cases he⟩
  | @takeB x y' ow i s0 n T T' t c d es _ _ hn _ _ =>
    intro y _ hyn _
    simp only [Stmt.nm, List.cons_append, List.mem_cons, List.mem_append, not_or] at hyn
    refine ⟨?_, fun _ _ he => by cases he; nm_close⟩
    show KO _ (((m.set ow _).set y' _).st y)
    rw [Mem.set_st, upd_ne _ _ hyn.1]; exact ko_set (m1 := m) rfl hn.2.2.1 (NodeOf.ids_ne_nil hn)
  | @free x t a' _ _ =>
    intro y _ hyn _
    simp only [Stmt.nm, List.mem_cons, List.not_mem_nil, or_false] at hyn
    exact ⟨Or.inl <| by show (({ m with alloc := a' } : Mem).set x _).st y = _; simp [upd_ne _ _ hyn],
      fun _ _ he => by cases he; nm_close⟩
  | panic => intro _ _ _ _; exact ⟨Or.inl rfl, fun _ _ he => by cases he⟩
  | waitPanic _ => intro _ _ _ _; exact ⟨Or.inl rfl, fun _ _ he => by cases he⟩
  | @letrec x f s fn hf hps hx =>
    intro y _ hyn hlt
    simp only [Stmt.nm, List.mem_cons, not_or] at hyn
    refine ⟨?_, fun _ _ he => ?_⟩
    · show KO _ ((({ (m.set x _).set (m.nv + fn.params.length) _ with nv := _ } : Mem)).st y); refine Or.inl ?_
      simp only [Mem.set_st]
      rw [upd_ne _ _ (ne_add_of_lt hlt _), upd_ne _ _ hyn.1]
    · cases he
      have hci : y ∉ (callIn fn [] m.nv x).nm := fun hm => by
        rcases nm_callIn hm with h | h | ⟨i, b, t, hi, _⟩ | ⟨p, hp, _⟩
        · exact Nat.lt_irrefl _ (Nat.lt_of_lt_of_le hlt h)
        · exact hyn.1 h
        · rw [hps] at hi; cases hi
        · rw [Fn.thruBk_nil (Fn.thruOn_nil (by simp [hps]))] at hp; cases hp
      simp only [recStmt]; nm_close
  | catchIn _ ih =>
    intro y hck hyn hlt
    simp only [Stmt.nm, List.mem_cons, not_or] at hyn
    obtain ⟨h1, h2⟩ := ih hck hyn.2 hlt
    exact ⟨h1, fun _ _ he => by cases he; have := h2 _ _ rfl; nm_close⟩
  | catchSkip => intro _ _ _ _; exact ⟨Or.inl rfl, fun _ _ he => by cases he; nm_close⟩
  | @unpair y0 x z s v w0 _ _ _ _ =>
    intro y _ hyn _
    simp only [Stmt.nm, List.mem_cons, not_or] at hyn
    refine ⟨?_, fun _ _ he => by cases he; nm_close⟩
    show KO _ ((((m.set y0 _).set x _).set z _).st y); refine Or.inl ?_
    simp only [Mem.set_st]; rw [upd_ne _ _ hyn.2.2.1, upd_ne _ _ hyn.2.1, upd_ne _ _ hyn.1]
  | @callc m1 x c j σc zs k o0 fs te ms env cs f fn hc hfs hf hx hb =>
    intro y hck hyn hlt
    simp only [Stmt.nm, List.cons_append, List.mem_cons, List.mem_append, not_or] at hyn
    obtain ⟨hyx, hyc, hyz, hyk⟩ := hyn
    have hyv : y ≠ m.nv := Nat.ne_of_lt hlt
    -- every argument equal to `y` is an `in` one
    have hinp : ∀ p ∈ fn.params.zip (m.nv :: zs ++ cs.map (·.1)), p.2 = y → p.1.1 = .inp := by
      intro p hp e
      refine Classical.byContradiction fun hne => ?_
      rcases (hck o0 fs te ms env cs f fn hc hfs hf).2 p hp hne with h | h
      · rw [e] at h
        rcases List.mem_cons.mp h with h | h
        · exact hyv h
        · exact hyz h
      · exact h e
    refine ⟨?_, fun _ _ he => ?_⟩
    · show KO _ ((({ (m1.set x _).set (m.nv + 1 + fn.params.length) _ with nv := _ } : Mem)).st y); refine Or.inl ?_
      simp only [Mem.set_st]
      rw [upd_ne _ _ (ne_add_of_lt (Nat.lt_succ_of_lt hlt) _), upd_ne _ _ hyx,
        BindParams.keep hb (Nat.lt_succ_of_lt hlt) hinp]
      show A2.upd m.st m.nv _ y = _
      rw [upd_ne _ _ hyv]
    · cases he
      have hci : y ∉ (callIn fn (m.nv :: zs ++ cs.map (·.1)) (m.nv + 1) x).nm := fun hm => by
        rcases nm_callIn hm with h | h | ⟨i, b, t, hi, he⟩ | ⟨p, hp, _⟩
        · exact Nat.lt_irrefl _ (Nat.lt_of_lt_of_le (Nat.lt_succ_of_lt hlt) h)
        · exact hyx h
        rotate_left
        · rw [(hck o0 fs te ms env cs f fn hc hfs hf).1] at hp; cases hp
        · have hz := mem_zip_of_getElem? (BindParams.len hb) hi
          rw [he] at hz
          have := hinp _ hz rfl
          cases this
      nm_close
  | @callcE x c j zs k fs te ms env f fn _ _ _ hx _ =>
    intro y _ hyn hlt
    simp only [Stmt.nm, List.cons_append, List.mem_cons, List.mem_append, not_or] at hyn
    have hyv : y ≠ m.nv := Nat.ne_of_lt hlt
    have hyv1 : y ≠ m.nv + 1 := ne_add_of_lt hlt 1
    refine ⟨?_, fun _ _ he => by cases he; simp only [handStmt]; nm_close⟩
    show KO _ ((({ ((m.set c _).set m.nv _).set x _ with nv := _ } : Mem)).st y); refine Or.inl ?_
    simp only [Mem.set_st]; rw [upd_ne _ _ hyn.1, upd_ne _ _ hyv, upd_ne _ _ hyn.2.1]
  | @callcD x c j zs k fs te ms env f fn pt _ _ _ hx _ =>
    intro y _ hyn hlt
    simp only [Stmt.nm, List.cons_append, List.mem_cons, List.mem_append, not_or] at hyn
    have hyv : y ≠ m.nv := Nat.ne_of_lt hlt
    have hyv1 : y ≠ m.nv + 1 := ne_add_of_lt hlt 1
    refine ⟨?_, fun _ _ he => by cases he; simp only [handStmtD]; nm_close⟩
    show KO _ ((({ ((m.set c _).set m.nv _).set x _ with nv := _ } : Mem)).st y); refine Or.inl ?_
    simp only [Mem.set_st]; rw [upd_ne _ _ hyn.1, upd_ne _ _ hyv, upd_ne _ _ hyn.2.1]
  | @catchP m1 x m0 s _ _ ih =>
    intro y hck hyn hlt
    simp only [Stmt.nm, List.mem_cons, not_or] at hyn
    refine ⟨?_, fun _ _ he => by cases he; nm_close⟩
    show KO _ ((m1.set x _).st y)
    simp only [Mem.set_st]; rw [upd_ne _ _ hyn.1]; exact (ih hck hyn.2 hlt).1
  | @letd m' x f r s v o0 hx he =>
    intro y _ hyn _
    simp only [Stmt.nm, List.cons_append, List.mem_cons, List.mem_append, not_or] at hyn
    refine ⟨?_, fun _ _ he' => by cases he'; nm_close⟩
    show KO _ ((m'.set x _).st y); refine Or.inl ?_
    rw [Mem.set_st, upd_ne _ _ hyn.1, EvalR.st_ne he hyn.2.1]
  | letdP _ => intro _ _ _ _; exact ⟨Or.inl rfl, fun _ _ he => by cases he⟩
  | scopeDIn _ ih =>
    intro y hck hyn hlt
    simp only [Stmt.nm, List.mem_cons, not_or] at hyn
    obtain ⟨h1, h2⟩ := ih hck hyn.2 hlt
    exact ⟨h1, fun _ _ he => by cases he; have := h2 _ _ rfl; nm_close⟩
  | scopeDEnd _ _ =>
    intro y _ hyn hlt
    have hyv : y ≠ _ := Nat.ne_of_lt hlt
    exact ⟨Or.inl rfl, fun _ _ he => by cases he; nm_close⟩
  | @scopeDMoved x f _ =>
    intro y _ hyn _
    simp only [Stmt.nm, List.mem_cons, not_or] at hyn
    exact ⟨Or.inl <| by show (m.remove x).st y = _; simp [upd_ne _ _ hyn.1], fun _ _ he => by cases he; nm_close⟩
  | scopeDDrain _ =>
    intro y _ hyn hlt
    have hyv : y ≠ _ := Nat.ne_of_lt hlt
    exact ⟨Or.inl rfl, fun _ _ he => by cases he; nm_close⟩
  | scopeDEmpty _ => intro _ _ _ _; exact ⟨Or.inl rfl, fun _ _ he => by cases he; nm_close⟩
  | scopeDP _ _ _ ih =>
    intro y hck hyn hlt
    simp only [Stmt.nm, List.mem_cons, not_or] at hyn
    exact ⟨(ih hck hyn.2 hlt).1, fun _ _ he => by cases he; nm_close⟩
  | scopeDPDrain _ _ ih | scopeLPD _ _ _ _ _ ih =>
    intro y hck hyn hlt
    simp only [Stmt.nm, List.mem_cons, not_or] at hyn
    exact ⟨(ih hck hyn.2 hlt).1, fun _ _ he => by cases he; nm_close⟩
  | @scopeDPMoved m1 x f s _ _ ih =>
    intro y hck hyn hlt
    simp only [Stmt.nm, List.mem_cons, not_or] at hyn
    refine ⟨?_, fun _ _ he => by cases he⟩
    show KO _ ((m1.remove x).st y)
    simp only [Mem.remove_st]; rw [upd_ne _ _ hyn.1]; exact (ih hck hyn.2 hlt).1
  | @withLock a x s k t v _ _ hx _ =>
    intro y _ hyn _
    simp only [Stmt.nm, List.mem_cons, not_or] at hyn
    refine ⟨?_, fun _ _ he => by cases he; nm_close⟩
    show KO _ ((({ m with blk := _, taken := _ } : Mem).set x _).st y); refine Or.inl ?_
    simp only [Mem.set_st]; rw [upd_ne _ _ hyn.1]
  | scopeLIn _ ih =>
    intro y hck hyn hlt
    simp only [Stmt.nm, List.mem_cons, not_or] at hyn
    obtain ⟨h1, h2⟩ := ih hck hyn.2 hlt
    exact ⟨h1, fun _ _ he => by cases he; have := h2 _ _ rfl; nm_close⟩
  | scopeLSkip hr _ =>
    intro y _ hyn _
    simp only [Stmt.nm, List.mem_cons, not_or] at hyn
    exact ⟨Or.inl <| by show _ = _; rw [Res.mem, Release.st_eq hr, upd_ne _ _ hyn.1],
      fun _ _ he => by cases he; nm_close⟩
  | scopeLFail _ _ => intro _ _ _ _; exact ⟨Or.inl rfl, fun _ _ he => by cases he; nm_close⟩
  | scopeLP _ hr ih =>
    intro y hck hyn hlt
    simp only [Stmt.nm, List.mem_cons, not_or] at hyn
    refine ⟨?_, fun _ _ he => by cases he⟩
    rw [Res.mem, Release.st_eq hr, upd_ne _ _ hyn.1]; exact (ih hck hyn.2 hlt).1
  | reap _ _ _ =>
    intro y _ hyn hlt
    have hyv : y ≠ _ := Nat.ne_of_lt hlt
    refine ⟨?_, fun _ _ he => by cases he; nm_close⟩
    show KO _ (A2.upd _ _ _ y); refine Or.inl ?_
    rw [upd_ne _ _ hyv]


/-- `KOA` composes. -/
theorem KOA.trans {any : Bool} {a b c : Option A2.Slot} (h1 : KOA any a b) (h2 : KOA any b c) :
    KOA any a c := by
  rcases h1 with rfl | ⟨T, T', rfl, rfl, hT⟩
  · exact h2
  · rcases h2 with rfl | ⟨U, U', hU, rfl, _⟩
    · exact Or.inr ⟨T, T', rfl, rfl, hT⟩
    · exact Or.inr ⟨T, U', rfl, rfl, hT⟩

/-- `KO` composes. -/
theorem KO.trans {a b c : Option A2.Slot} (h1 : KO a b) (h2 : KO b c) : KO a c :=
  KOA.trans h1 h2

/-- **A run keeps the ownership of a slot it never names** (`Step.keepOwn`,
    composed over `A2.Steps0`): given an invariant of the run's
    configurations that keeps every closure call from passing the slot to
    any parameter but an `in` one, `inout` or `sink` (`CapY`; a `sink` one
    would clear the slot, `A2.BindParams.sink`), and the slot below the next
    fresh variable, a run from
    a statement that does not name the slot leaves it as it was or still
    owning a value, and names it no more. -/
theorem steps0_keepOwn {P : Prog} {y : Var} {Q : Mem → Stmt → Prop}
    (hQ : ∀ {m s m' s'}, Q m s → Step P m s (.ok m' s') → Q m' s')
    (hC : ∀ {m s}, Q m s → CapY P m.st m.nv y s ∧ y < m.nv) :
    ∀ {m s m' s'}, Steps0 P m s (.ok m' s') → Q m s → y ∉ s.nm → KO (m.st y) (m'.st y) ∧ y ∉ s'.nm := by
  intro m s m' s' hs
  generalize hr : (Res.ok m' s') = r at hs
  induction hs with
  | refl => cases hr; exact fun _ hn => ⟨Or.inl rfl, hn⟩
  | step hst _ ih =>
    intro hq hn
    obtain ⟨hc, hlt⟩ := hC hq
    obtain ⟨h1, h2⟩ := Step.keepOwn hst hc hn hlt
    obtain ⟨h3, h4⟩ := ih hr (hQ hq hst) (h2 _ _ rfl)
    exact ⟨h1.trans h3, h4⟩
  | panic _ => cases hr

/-- The typing of a statement types its redex (`A3.Redex`, through the
    typing of each frame around it). -/
theorem TypedAt.redex {P : Prog} {m : Mem} :
    ∀ {s r : Stmt} {K : Stmt → Stmt}, Redex s K r → TypedAt P m s → TypedAt P m r := by
  intro s r K h
  induction h with
  | here => exact id
  | seq _ ih => exact fun h => ih h.seq
  | scope _ ih => exact fun h => ih h.scope
  | rbind _ ih => exact fun h => ih h.rbind
  | frozen _ ih => exact fun h => ih h.frozen
  | catchR _ ih => exact fun h => ih h.catchR
  | scopeD _ ih => exact fun h => ih h.scopeD
  | scopeL _ ih => exact fun h => ih h.scopeL
  | block _ ih => exact fun h => ih h.block
  | give _ ih => exact fun h => ih h.give

/-- **A typed state whose next step ends a call's frozen node owns that
    call's `inout` arguments.** -/
theorem owns_at_frozen_end {P : Prog} {m : Mem} {s : Stmt} {K : Stmt → Stmt} {z io : List Var}
    (ht : TypedAt P m s) (hr : Redex s K (.frozen z io .skip)) : ∀ v ∈ io, Owns m v := by
  obtain ⟨_, Γ, F, Δ, ht', hi⟩ := TypedAt.redex hr ht
  exact frozen_io_owns' ht' hi

/-- The names a statement holds, counting what each frozen node records as
    its call's `inout` arguments (`io`): a slot recorded there may be moved
    and given back inside the node. If the node then finishes normally, the
    slot is owned again at its end (`owns_at_frozen_end`), so the node holds
    it from the call that records it to its end. -/
def _root_.A2.Stmt.nmio : Stmt → List Var
  | .skip => []
  | .seq a b => a.nmio ++ b.nmio
  | .letv x r s => x :: r.vars ++ s.nmio
  | .letcall x _ args s => x :: args ++ s.nmio
  | .assign x r => x :: r.vars
  | .ite c a b => c.vars ++ a.nmio ++ b.nmio
  | .while c s => c.vars ++ s.nmio
  | .push x y => [x, y]
  | .free x => [x]
  | .scope x s => x :: s.nmio
  | .rbind p s => p :: s.nmio
  | .frozen _ io s => io ++ s.nmio
  | .panic => []
  | .letrec x _ s => x :: s.nmio
  | .catchR x _ s => x :: s.nmio
  | .unpair y x z s => y :: x :: z :: s.nmio
  | .callc x c _ _ zs s => x :: c :: zs ++ s.nmio
  | .letd x _ r s => x :: r.vars ++ s.nmio
  | .scopeD x _ s => x :: s.nmio
  | .edit _ x op => x :: op.vars
  | .withLock a x s => x :: a :: s.nmio
  | .scopeL _ _ x s => x :: s.nmio
  | .insert x i y => x :: y :: i.vars
  | .withElem v i x s => x :: v :: i.vars ++ s.nmio
  | .callcE x c _ zs s => x :: c :: zs ++ s.nmio
  | .block s => s.nmio
  | .give v _ x s => x :: v :: s.nmio
  | .exit _ => []
  | .loop s => s.nmio
  | .takeB x i y s => y :: x :: i.vars ++ s.nmio

/-- What a statement names it holds. -/
theorem nm_sub_nmio (s : Stmt) : ∀ v, v ∈ s.nm → v ∈ s.nmio := by
  induction s <;> intro v hv <;> simp_all [Stmt.nm, Stmt.nmio] <;> grind

theorem _root_.A2.ExitAt.nmio {s e : Stmt} {n : Nat} (h : ExitAt s n e) {v : Var} (hv : v ∈ e.nmio) :
    v ∈ s.nmio := by
  induction h with
  | exit => simp [Stmt.nmio] at hv
  | seq _ ih => exact List.mem_append_left _ (ih hv)
  | scope _ ih =>
    simp only [Stmt.nmio, List.mem_cons] at hv ⊢
    exact hv.imp_right ih
  | scopeD _ ih =>
    simp only [Stmt.nmio, List.mem_cons] at hv ⊢
    exact hv.imp_right ih
  | block _ ih => exact ih hv
  | give _ ih =>
    simp only [Stmt.nmio, List.mem_cons] at hv ⊢
    exact hv.imp_right (fun h => h.imp_right ih)

theorem nmio_rename (ρ : Var → Var) (s : Stmt) : (s.rename ρ).nmio = s.nmio.map ρ := by
  induction s <;> simp_all [Stmt.rename, Stmt.nmio, Rhs.vars_rename, Expr.vars_rename, Edit.vars_rename]

theorem nmio_wrap (s : Stmt) : ∀ (ps : List (PMode × Ty)) (base i : Nat) (v : Var),
    v ∈ (wrapParams ps base i s).nmio → base + i ≤ v ∨ v ∈ s.nmio := by
  intro ps
  induction ps with
  | nil => intro _ _ v h; exact .inr h
  | cons p ps ih =>
    intro base i v h
    obtain ⟨pm, t⟩ := p
    cases pm with
    | inp | sink =>
      simp only [wrapParams, Stmt.nmio, List.mem_cons] at h
      rcases h with h | h
      · exact .inl (Nat.le_of_eq h.symm)
      · rcases ih base (i + 1) v h with h | h
        · exact .inl (by omega)
        · exact .inr h
    | inout b =>
      rcases ih base (i + 1) v h with h | h
      · exact .inl (by omega)
      · exact .inr h

theorem nmio_backS : ∀ (l : List (Var × Var)) (s : Stmt),
    ∀ v ∈ (backS l s).nmio, v ∈ s.nmio ∨ ∃ q ∈ l, v = q.1 ∨ v = q.2
  | [], _, _, h => .inl h
  | (a, p) :: l, s, v, h => by
    rcases nmio_backS l _ v h with h | ⟨q, hq, h⟩
    · simp only [Stmt.nmio, Rhs.vars, List.mem_append, List.mem_cons, List.not_mem_nil, or_false] at h
      rcases h with h | rfl | rfl
      · exact .inl h
      · exact .inr ⟨_, List.mem_cons_self, .inl rfl⟩
      · exact .inr ⟨_, List.mem_cons_self, .inr rfl⟩
    · exact .inr ⟨q, List.mem_cons_of_mem _ hq, h⟩

/-- A call's inside names, counting what its frozen node records, its
    result's binding, fresh bindings from `base` on, its `inout` arguments,
    and those it writes back (AGORA-1528). -/
theorem nmio_callIn {fn : Fn} {args : List Var} {base : Nat} {x v : Var}
    (h : v ∈ (callIn fn args base x).nmio) :
    base ≤ v ∨ v = x ∨ (∃ i b t, fn.params[i]? = some (.inout b, t) ∧ args.getD i 0 = v) ∨
      ∃ p ∈ fn.thruBk, args.getD p 0 = v := by
  have key : v ∈ (Stmt.seq (.frozen ((List.range base).filter
      (fun v => !(fn.ownArgs args).contains v)) (inoutArgs fn.params args)
      (wrapParams fn.wps base 0 (fn.inB args base)))
      (.assign x (.var (base + fn.params.length)))).nmio → base ≤ v ∨ v = x ∨
      (∃ i b t, fn.params[i]? = some (.inout b, t) ∧ args.getD i 0 = v) ∨
      ∃ p ∈ fn.thruBk, args.getD p 0 = v := by
    intro h
    simp only [Stmt.nmio, List.mem_append, List.mem_cons, Rhs.vars, List.not_mem_nil, or_false] at h
    rcases h with (h | h) | h | h
    · obtain ⟨i, b, t, h1, h2⟩ := inoutArgs_mem h
      exact .inr (.inr (.inl ⟨i, b, t, h1, h2⟩))
    · rcases nmio_wrap _ _ _ _ _ h with h | h
      · exact .inl (by omega)
      · rcases nmio_backS _ _ _ h with h | ⟨q, hq, h⟩
        · rw [nmio_rename] at h
          obtain ⟨u, _, rfl⟩ := List.mem_map.mp h
          rcases A3.callRen_cases fn.params args base u with h | ⟨b, t, h1, h2⟩
          · exact .inl h
          · exact .inr (.inr (.inl ⟨u, b, t, h1, h2⟩))
        · obtain ⟨p, hp, rfl⟩ := Fn.mem_bks.mp hq
          rcases h with rfl | rfl
          · exact .inr (.inr (.inr ⟨p, hp, rfl⟩))
          · exact .inl (Nat.le_add_right _ _)
    · exact .inr (.inl h)
    · exact .inl (h ▸ Nat.le_add_right _ _)
  unfold callIn resFrame at h
  split at h
  · simp only [Stmt.nmio, List.mem_cons] at h
    rcases h with h | h
    · exact .inl (h ▸ Nat.le_add_right _ _)
    · exact key h
  · simp only [Stmt.nmio, List.mem_cons] at h
    rcases h with h | h
    · exact .inl (h ▸ Nat.le_add_right _ _)
    · exact key h

local macro "nmio_close" : tactic => `(tactic| simp_all only [Stmt.nmio, Rhs.vars, Expr.vars, Edit.vars,
  List.mem_cons, List.mem_append, List.not_mem_nil, List.mem_singleton, or_false, false_or, not_or,
  not_false_eq_true, and_true, true_and, and_self, ne_eq, List.cons_append, List.nil_append,
  List.mem_map, List.map_nil])

/-- The names a statement holds outside every frozen node that records
    them as its call's `inout` arguments. -/
def _root_.A2.Stmt.nmx : Stmt → List Var
  | .skip => []
  | .seq a b => a.nmx ++ b.nmx
  | .letv x r s => x :: r.vars ++ s.nmx
  | .letcall x _ args s => x :: args ++ s.nmx
  | .assign x r => x :: r.vars
  | .ite c a b => c.vars ++ a.nmx ++ b.nmx
  | .while c s => c.vars ++ s.nmx
  | .push x y => [x, y]
  | .free x => [x]
  | .scope x s => x :: s.nmx
  | .rbind p s => p :: s.nmx
  | .frozen _ io s => s.nmx.filter (fun v => !io.contains v)
  | .panic => []
  | .letrec x _ s => x :: s.nmx
  | .catchR x _ s => x :: s.nmx
  | .unpair y x z s => y :: x :: z :: s.nmx
  | .callc x c _ _ zs s => x :: c :: zs ++ s.nmx
  | .letd x _ r s => x :: r.vars ++ s.nmx
  | .scopeD x _ s => x :: s.nmx
  | .edit _ x op => x :: op.vars
  | .withLock a x s => x :: a :: s.nmx
  | .scopeL _ _ x s => x :: s.nmx
  | .insert x i y => x :: y :: i.vars
  | .withElem v i x s => x :: v :: i.vars ++ s.nmx
  | .callcE x c _ zs s => x :: c :: zs ++ s.nmx
  | .block s => s.nmx
  | .give v _ x s => x :: v :: s.nmx
  | .exit _ => []
  | .loop s => s.nmx
  | .takeB x i y s => y :: x :: i.vars ++ s.nmx

/-- What a statement holds outside its records, it names. -/
theorem nmx_sub_nm (s : Stmt) : ∀ v, v ∈ s.nmx → v ∈ s.nm := by
  induction s <;> intro v hv <;> simp_all [Stmt.nm, Stmt.nmx] <;> grind

/-- No frozen node on the statement's spine records `y`. -/
def NoRec (y : Var) : Stmt → Prop
  | .seq a _ => NoRec y a
  | .scope _ s => NoRec y s
  | .scopeD _ _ s => NoRec y s
  | .rbind _ s => NoRec y s
  | .frozen _ io s => y ∉ io ∧ NoRec y s
  | .catchR _ _ s => NoRec y s
  | .scopeL _ _ _ s => NoRec y s
  | .block s => NoRec y s
  | .give _ _ _ s => NoRec y s
  | _ => True

/-- A slot named nowhere, not even in a record, is held nowhere outside
    one, and no record on the spine holds it. -/
theorem nmx_noRec_of_nmio {y : Var} {s : Stmt} (h : y ∉ s.nmio) : y ∉ s.nmx ∧ NoRec y s := by
  refine ⟨fun hm => h (nm_sub_nmio _ _ (nmx_sub_nm _ _ hm)), ?_⟩
  induction s <;> simp_all [Stmt.nmio, NoRec]

/-- A call through a package passes the slot `y` to no `sink` parameter
    as a capture (`CapY` weakened: an `inout` pairing is allowed, its frozen
    node records the slot). A `sink` pairing with one of the call's own
    arguments (`nv :: zs`) is allowed even when it is `y`: there `y` is named
    outside a record, which `Step.koKeep` rules out by `y ∉ s.nmx`. -/
def CapS (P : Prog) (st : Var → Option A2.Slot) (nv : Nat) (y : Var) : Stmt → Prop
  | .seq a _ => CapS P st nv y a
  | .scope _ s => CapS P st nv y s
  | .scopeD _ _ s => CapS P st nv y s
  | .rbind _ s => CapS P st nv y s
  | .frozen _ _ s => CapS P st nv y s
  | .catchR _ _ s => CapS P st nv y s
  | .scopeL _ _ _ s => CapS P st nv y s
  | .block s => CapS P st nv y s
  | .give _ _ _ s => CapS P st nv y s
  | .callc _ c j _σ zs _ => ∀ o fs te ms env cs f fn, st c = some ⟨o, some (.pkg fs te ms env cs)⟩ →
      fs[j]? = some f → P[f]? = some fn →
      fn.thruBk = [] ∧ ∀ p ∈ fn.params.zip (nv :: zs ++ cs.map (·.1)),
      p.1.1 = .sink → p.2 ∈ nv :: zs ∨ p.2 ≠ y
  | _ => True

/-- Passing `y` only to `in` parameters passes it to no `sink` one. -/
theorem CapY.toS {P : Prog} {st : Var → Option A2.Slot} {nv : Nat} {y : Var} {s : Stmt}
    (h : CapY P st nv y s) : CapS P st nv y s := by
  induction s <;> simp only [CapY, CapS] at h ⊢ <;> try trivial
  all_goals first
    | (intro o fs te ms env cs f fn hc hf hfn
       refine ⟨(h o fs te ms env cs f fn hc hf hfn).1, fun p hp hs => ?_⟩
       exact (h o fs te ms env cs f fn hc hf hfn).2 p hp (fun e => by rw [hs] at e; cases e))
    | (expose_names; solve_by_elim)

/-- **A step keeps a slot its statement holds nowhere outside a frozen
    node's record, and that no record on its spine holds, owned** (`KO`), if a
    call through a package passes it to no `sink` parameter (`CapS`). -/
theorem Step.koKeep {P : Prog} {m : Mem} {s : Stmt} {r : Res} (h : Step P m s r) :
    ∀ {y : Var}, CapS P m.st m.nv y s → y ∉ s.nmx → NoRec y s → y < m.nv → KO (m.st y) (r.mem.st y) := by
  induction h with
  | seqL _ ih | seqP _ ih =>
    intro y hck hyn hr hlt
    exact ih hck (fun h => hyn (List.mem_append_left _ h)) hr hlt
  | @letv m' x r s v o0 hx he =>
    intro y _ hyn _ _
    simp only [Stmt.nmx, List.cons_append, List.mem_cons, List.mem_append, not_or] at hyn
    show KO _ ((m'.set x _).st y); refine Or.inl ?_
    rw [Mem.set_st, upd_ne _ _ hyn.1, EvalR.st_ne he hyn.2.1]
  | @letvU x t s hx =>
    intro y _ hyn _ _
    simp only [Stmt.nmx, List.cons_append, List.mem_cons, List.mem_append, not_or] at hyn
    show KO _ ((Mem.set _ x _).st y); refine Or.inl ?_
    rw [Mem.set_st, upd_ne _ _ hyn.1]
  | @letcall m' x f args s fn hf hx hb =>
    intro y _ hyn _ hlt
    simp only [Stmt.nmx, List.cons_append, List.mem_cons, List.mem_append, not_or] at hyn
    obtain ⟨hyx, hya, -⟩ := hyn
    show KO _ ((({ (m'.set x _).set (m.nv + fn.params.length) _ with nv := _ } : Mem)).st y); refine Or.inl ?_
    simp only [Mem.set_st]
    rw [upd_ne _ _ (ne_add_of_lt hlt _), upd_ne _ _ hyx]
    exact BindParams.keep hb (Nat.lt_of_lt_of_le hlt (Nat.le_add_right _ 0))
      (fun p hp e => absurd (e ▸ (List.of_mem_zip hp).2) hya)
  | @scopeSkip x sl a' hx hd =>
    intro y _ hyn _ _
    simp only [Stmt.nmx, List.mem_cons, not_or] at hyn
    exact Or.inl <| by show (({ m with alloc := a' } : Mem).remove x).st y = _; simp [upd_ne _ _ hyn.1]
  | scopeIn _ ih | rbindIn _ ih | catchIn _ ih | scopeDIn _ ih | scopeLIn _ ih | scopeDP _ _ _ ih
  | scopeDPDrain _ _ ih | scopeLPD _ _ _ _ _ ih =>
    intro y hck hyn hr hlt
    simp only [Stmt.nmx, List.mem_cons, not_or] at hyn
    exact ih hck hyn.2 hr hlt
  | @scopeP m1 x s sl a' _ hx hd ih =>
    intro y hck hyn hr hlt
    simp only [Stmt.nmx, List.mem_cons, not_or] at hyn
    show KO _ ((({ m1 with alloc := a' } : Mem).remove x).st y)
    simp only [Mem.remove_st]; rw [upd_ne _ _ hyn.1]; exact ih hck hyn.2 hr hlt
  | @rbindSkip p w0 hp =>
    intro y _ hyn _ _
    simp only [Stmt.nmx, List.mem_cons, not_or] at hyn
    exact Or.inl <| by show (m.remove p).st y = _; simp [upd_ne _ _ hyn.1]
  | @rbindP m1 p s w0 _ hp ih =>
    intro y hck hyn hr hlt
    simp only [Stmt.nmx, List.mem_cons, not_or] at hyn
    show KO _ ((m1.remove p).st y)
    simp only [Mem.remove_st]; rw [upd_ne _ _ hyn.1]; exact ih hck hyn.2 hr hlt
  | frozenIn _ ih | frozenP _ ih =>
    intro y hck hyn hr hlt
    exact ih hck (fun h => hyn (List.mem_filter.mpr ⟨h, by simpa using hr.1⟩)) hr.2 hlt
  | blockIn _ ih | blockP _ ih => intro y hck hyn hr hlt; exact ih hck hyn hr hlt
  | giveIn _ ih | giveP _ ih =>
    intro y hck hyn hr hlt
    simp only [Stmt.nmx, List.mem_cons, not_or] at hyn
    exact ih hck hyn.2.2 hr hlt
  | @assign m1 x r v o0 sl a' _ he hx hd =>
    intro y _ hyn _ _
    simp only [Stmt.nmx, List.mem_cons, not_or] at hyn
    show KO _ ((({ m1 with alloc := a' } : Mem).set x _).st y); refine Or.inl ?_
    simp only [Mem.set_st]; rw [upd_ne _ _ hyn.1]; exact EvalR.st_ne he hyn.2
  | @push m1 x y' v t c d es ht _ _ _ =>
    intro y _ hyn _ _
    simp only [Stmt.nmx, List.mem_cons, List.not_mem_nil, or_false, not_or] at hyn
    show KO _ ((m1.set x _).st y); refine Or.inl ?_
    simp only [Mem.set_st]; rw [upd_ne _ _ hyn.1]; exact TakeVal.st_ne ht hyn.2
  | @pushRealloc m1 x y' v t c d es ht _ _ _ =>
    intro y _ hyn _ _
    simp only [Stmt.nmx, List.mem_cons, List.not_mem_nil, or_false, not_or] at hyn
    show KO _ ((({ m1 with alloc := _, nid := _ } : Mem).set x _).st y); refine Or.inl ?_
    simp only [Mem.set_st]; rw [upd_ne _ _ hyn.1]; exact TakeVal.st_ne ht hyn.2
  | @editPush m1 b x y' ow v T T' t c d es ht hn _ =>
    intro y _ hyn _ _
    simp only [Stmt.nmx, Edit.vars, List.mem_cons, List.not_mem_nil, or_false, not_or] at hyn
    show KO _ ((m1.set ow _).st y)
    exact ko_set (TakeVal.st_ne ht hyn.2) hn.2.2.1 (NodeOf.ids_ne_nil hn)
  | @editPushRealloc m1 b x y' ow v T T' t c d es ht hn _ =>
    intro y _ hyn _ _
    simp only [Stmt.nmx, Edit.vars, List.mem_cons, List.not_mem_nil, or_false, not_or] at hyn
    show KO _ ((({ m1 with alloc := _, nid := _ } : Mem).set ow _).st y)
    exact ko_set (m1 := { m1 with alloc := _, nid := _ }) (TakeVal.st_ne ht hyn.2) hn.2.2.1 (NodeOf.ids_ne_nil hn)
  | @editTrunc b x ow i n T T' t c d es a' _ hn _ _ =>
    intro y _ _ _ _
    show KO _ ((({ m with alloc := a' } : Mem).set ow _).st y)
    exact ko_set (m1 := { m with alloc := a' }) rfl hn.2.2.1 (NodeOf.ids_ne_nil hn)
  | @editSet m1 b x y' ow i n v T T' t c d es a' _ _ ht hn _ _ =>
    intro y _ hyn _ _
    simp only [Stmt.nmx, Edit.vars, List.mem_cons, List.mem_append, List.not_mem_nil, or_false,
      not_or] at hyn
    show KO _ ((({ m1 with alloc := a' } : Mem).set ow _).st y)
    exact ko_set (m1 := { m1 with alloc := a' }) (TakeVal.st_ne ht hyn.2.2) hn.2.2.1 (NodeOf.ids_ne_nil hn)
  | @editSetOOB m1 b x y' ow i n v T t c d es a' _ ht _ _ _ =>
    intro y _ hyn _ _
    simp only [Stmt.nmx, Edit.vars, List.mem_cons, List.mem_append, List.not_mem_nil, or_false,
      not_or] at hyn
    exact Or.inl (TakeVal.st_ne ht hyn.2.2)
  | @insert m1 x y' i n v t c d es _ ht _ _ _ =>
    intro y _ hyn _ _
    simp only [Stmt.nmx, List.mem_cons, not_or] at hyn
    show KO _ ((m1.set x _).st y); refine Or.inl ?_
    simp only [Mem.set_st]; rw [upd_ne _ _ hyn.1]; exact TakeVal.st_ne ht hyn.2.1
  | @withElem v x i s t c d n es _ _ _ _ _ hx =>
    intro y _ hyn _ _
    simp only [Stmt.nmx, List.cons_append, List.mem_cons, List.mem_append, not_or] at hyn
    show KO _ (((m.set v _).set x _).st y); refine Or.inl ?_
    simp only [Mem.set_st]; rw [upd_ne _ _ hyn.1, upd_ne _ _ hyn.2.1]
  | @takeB x y' ow i s0 n T T' t c d es _ _ hn _ _ =>
    intro y _ hyn _ _
    simp only [Stmt.nmx, List.cons_append, List.mem_cons, List.mem_append, not_or] at hyn
    show KO _ (((m.set ow _).set y' _).st y)
    rw [Mem.set_st, upd_ne _ _ hyn.1]; exact ko_set (m1 := m) rfl hn.2.2.1 (NodeOf.ids_ne_nil hn)
  | @free x t a' _ _ =>
    intro y _ hyn _ _
    simp only [Stmt.nmx, List.mem_cons, List.not_mem_nil, or_false] at hyn
    exact Or.inl <| by show (({ m with alloc := a' } : Mem).set x _).st y = _; simp [upd_ne _ _ hyn]
  | @letrec x f s fn hf hps hx =>
    intro y _ hyn _ hlt
    simp only [Stmt.nmx, List.mem_cons, not_or] at hyn
    show KO _ ((({ (m.set x _).set (m.nv + fn.params.length) _ with nv := _ } : Mem)).st y); refine Or.inl ?_
    simp only [Mem.set_st]
    rw [upd_ne _ _ (ne_add_of_lt hlt _), upd_ne _ _ hyn.1]
  | @unpair y0 x z s v w0 _ _ _ _ =>
    intro y _ hyn _ _
    simp only [Stmt.nmx, List.mem_cons, not_or] at hyn
    show KO _ ((((m.set y0 _).set x _).set z _).st y); refine Or.inl ?_
    simp only [Mem.set_st]; rw [upd_ne _ _ hyn.2.2.1, upd_ne _ _ hyn.2.1, upd_ne _ _ hyn.1]
  | @callc m1 x c j σc zs k o0 fs te ms env cs f fn hc hfs hf hx hb =>
    intro y hck hyn hr hlt
    simp only [Stmt.nmx, List.cons_append, List.mem_cons, List.mem_append, not_or] at hyn
    obtain ⟨hyx, -, hyz, -⟩ := hyn
    have hyv : y ≠ m.nv := Nat.ne_of_lt hlt
    -- no argument equal to `y` is a `sink` one
    have hns : ∀ p ∈ fn.params.zip (m.nv :: zs ++ cs.map (·.1)), p.2 = y → p.1.1 ≠ .sink := by
      intro p hp e hs
      rcases (hck o0 fs te ms env cs f fn hc hfs hf).2 p hp hs with h | h
      · rw [e] at h
        rcases List.mem_cons.mp h with h | h
        · exact hyv h
        · exact hyz h
      · exact h e
    show KO _ ((({ (m1.set x _).set (m.nv + 1 + fn.params.length) _ with nv := _ } : Mem)).st y); refine Or.inl ?_
    simp only [Mem.set_st]
    rw [upd_ne _ _ (ne_add_of_lt (Nat.lt_succ_of_lt hlt) _), upd_ne _ _ hyx,
      BindParams.keepNoSink hb (Nat.lt_succ_of_lt hlt) hns]
    show A2.upd m.st m.nv _ y = _
    rw [upd_ne _ _ hyv]
  | @callcE x c j zs k fs te ms env f fn _ _ _ hx _ | @callcD x c j zs k fs te ms env f fn _ _ _ _ hx _ =>
    intro y _ hyn _ hlt
    simp only [Stmt.nmx, List.cons_append, List.mem_cons, List.mem_append, not_or] at hyn
    have hyv : y ≠ m.nv := Nat.ne_of_lt hlt
    show KO _ ((({ ((m.set c _).set m.nv _).set x _ with nv := _ } : Mem)).st y); refine Or.inl ?_
    simp only [Mem.set_st]; rw [upd_ne _ _ hyn.1, upd_ne _ _ hyv, upd_ne _ _ hyn.2.1]
  | @catchP m1 x m0 s _ _ ih =>
    intro y hck hyn hr hlt
    simp only [Stmt.nmx, List.mem_cons, not_or] at hyn
    show KO _ ((m1.set x _).st y)
    simp only [Mem.set_st]; rw [upd_ne _ _ hyn.1]; exact ih hck hyn.2 hr hlt
  | @letd m' x f r s v o0 hx he =>
    intro y _ hyn _ _
    simp only [Stmt.nmx, List.cons_append, List.mem_cons, List.mem_append, not_or] at hyn
    show KO _ ((m'.set x _).st y); refine Or.inl ?_
    rw [Mem.set_st, upd_ne _ _ hyn.1, EvalR.st_ne he hyn.2.1]
  | @scopeDMoved x f _ =>
    intro y _ hyn _ _
    simp only [Stmt.nmx, List.mem_cons, not_or] at hyn
    exact Or.inl <| by show (m.remove x).st y = _; simp [upd_ne _ _ hyn.1]
  | @scopeDPMoved m1 x f s _ _ ih =>
    intro y hck hyn hr hlt
    simp only [Stmt.nmx, List.mem_cons, not_or] at hyn
    show KO _ ((m1.remove x).st y)
    simp only [Mem.remove_st]; rw [upd_ne _ _ hyn.1]; exact ih hck hyn.2 hr hlt
  | @withLock a x s k t v _ _ hx _ =>
    intro y _ hyn _ _
    simp only [Stmt.nmx, List.mem_cons, not_or] at hyn
    show KO _ ((({ m with blk := _, taken := _ } : Mem).set x _).st y); refine Or.inl ?_
    simp only [Mem.set_st]; rw [upd_ne _ _ hyn.1]
  | scopeLSkip hr _ =>
    intro y _ hyn _ _
    simp only [Stmt.nmx, List.mem_cons, not_or] at hyn
    exact Or.inl <| by show _ = _; rw [Res.mem, Release.st_eq hr, upd_ne _ _ hyn.1]
  | scopeLP _ hrl ih =>
    intro y hck hyn hr hlt
    simp only [Stmt.nmx, List.mem_cons, not_or] at hyn
    rw [Res.mem, Release.st_eq hrl, upd_ne _ _ hyn.1]; exact ih hck hyn.2 hr hlt
  | reap _ _ _ =>
    intro y _ _ _ hlt
    have hyv : y ≠ _ := Nat.ne_of_lt hlt
    show KO _ (A2.upd _ _ _ y); refine Or.inl ?_
    rw [upd_ne _ _ hyv]
  | _ => intro _ _ _ _ _; exact Or.inl rfl

/-- **A step keeps a slot its statement names nowhere, not even as a frozen
    node's `inout` argument, so after**, if a call through a package passes
    it only to `in` parameters (`CapY`). -/
theorem Step.nmioKeep {P : Prog} {m : Mem} {s : Stmt} {r : Res} (h : Step P m s r) :
    ∀ {y : Var}, CapY P m.st m.nv y s → y ∉ s.nmio → y < m.nv →
      ∀ m' s', r = .ok m' s' → y ∉ s'.nmio := by
  induction h with
  | seqL _ ih | scopeIn _ ih | rbindIn _ ih | catchIn _ ih | scopeDIn _ ih | scopeLIn _ ih
  | frozenIn _ ih | giveIn _ ih =>
    intro y hck hyn hlt _ _ he; cases he
    have := ih hck (by nmio_close) hlt _ _ rfl; nmio_close
  | blockIn _ ih =>
    intro y hck hyn hlt _ _ he; cases he; have := ih hck hyn hlt _ _ rfl; exact this
  | blockExit hx =>
    intro y _ hyn _ _ _ he; cases he; exact fun h => hyn (hx.nmio h)
  | loop => intro y _ hyn _ _ _ he; cases he; simp_all [Stmt.nmio]
  | @letcall m' x f args s fn hf hx hb =>
    intro y _ hyn hlt _ _ he; cases he
    simp only [Stmt.nmio, List.cons_append, List.mem_cons, List.mem_append, not_or] at hyn
    obtain ⟨hyx, hya, hys⟩ := hyn
    simp only [callStmt, Stmt.nmio, List.mem_cons, List.mem_append, not_or]
    refine ⟨hyx, fun hm => ?_, hys⟩
    rcases nmio_callIn hm with h | h | ⟨i, b, t, hi, he⟩ | ⟨p, hp, he⟩
    · exact Nat.lt_irrefl _ (Nat.lt_of_lt_of_le hlt h)
    · exact hyx h
    rotate_left
    · obtain ⟨t, ht⟩ := Fn.mem_thruOn (Fn.mem_thruBk.mp hp).1
      have hil : p < args.length := by
        rw [← BindParams.len hb]; exact (List.getElem?_eq_some_iff.mp ht).1
      exact hya (he ▸ getD_mem hil 0)
    · have hil : i < args.length := by
        rw [← BindParams.len hb]; exact (List.getElem?_eq_some_iff.mp hi).1
      exact hya (he ▸ getD_mem hil 0)
  | @letrec x f s fn hf hps hx =>
    intro y _ hyn hlt _ _ he; cases he
    simp only [Stmt.nmio, List.mem_cons, not_or] at hyn
    have hci : y ∉ (callIn fn [] m.nv x).nmio := fun hm => by
      rcases nmio_callIn hm with h | h | ⟨i, b, t, hi, _⟩ | ⟨p, hp, _⟩
      · exact Nat.lt_irrefl _ (Nat.lt_of_lt_of_le hlt h)
      · exact hyn.1 h
      · rw [hps] at hi; cases hi
      · rw [Fn.thruBk_nil (Fn.thruOn_nil (by simp [hps]))] at hp; cases hp
    simp only [recStmt]; nmio_close
  | @callc m1 x c j σc zs k o0 fs te ms env cs f fn hc hfs hf hx hb =>
    intro y hck hyn hlt _ _ he; cases he
    simp only [Stmt.nmio, List.cons_append, List.mem_cons, List.mem_append, not_or] at hyn
    obtain ⟨hyx, hyc, hyz, hyk⟩ := hyn
    have hyv : y ≠ m.nv := Nat.ne_of_lt hlt
    have hci : y ∉ (callIn fn (m.nv :: zs ++ cs.map (·.1)) (m.nv + 1) x).nmio := fun hm => by
      rcases nmio_callIn hm with h | h | ⟨i, b, t, hi, he⟩ | ⟨p, hp, _⟩
      · exact Nat.lt_irrefl _ (Nat.lt_of_lt_of_le (Nat.lt_succ_of_lt hlt) h)
      · exact hyx h
      rotate_left
      · rw [(hck o0 fs te ms env cs f fn hc hfs hf).1] at hp; cases hp
      · have hz := mem_zip_of_getElem? (BindParams.len hb) hi
        rw [he] at hz
        rcases (hck o0 fs te ms env cs f fn hc hfs hf).2 _ hz (fun e => by cases e) with h | h
        · rcases List.mem_cons.mp h with h | h
          · exact hyv h
          · exact hyz h
        · exact h rfl
    nmio_close
  | callcE _ _ _ _ _ | callcD _ _ _ _ _ =>
    intro y _ hyn hlt _ _ he; cases he
    have hyv : y ≠ _ := Nat.ne_of_lt hlt
    have hyv1 : y ≠ _ + 1 := ne_add_of_lt hlt 1
    simp only [handStmt, handStmtD]; nmio_close
  | reap _ _ _ | scopeDEnd _ _ | scopeDDrain _ =>
    intro y _ hyn hlt _ _ he; cases he
    have hyv : y ≠ _ := Nat.ne_of_lt hlt
    nmio_close
  | _ => intro y _ hyn _ _ _ he; cases he <;> nmio_close

/-- **`Step.keepOwn`, counting what frozen nodes record**: a step that
    names the slot nowhere, not even as a frozen node's `inout` argument,
    keeps it as `Step.keepOwn` does and names it nowhere after. -/
theorem Step.keepOwnIO {P : Prog} {m : Mem} {s : Stmt} {r : Res} (h : Step P m s r) :
    ∀ {y : Var}, CapY P m.st m.nv y s →
      y ∉ s.nmio → y < m.nv → KO (m.st y) (r.mem.st y) ∧ ∀ m' s', r = .ok m' s' → y ∉ s'.nmio :=
  fun hck hyn hlt => ⟨Step.koKeep h hck.toS (nmx_noRec_of_nmio hyn).1 (nmx_noRec_of_nmio hyn).2 hlt,
    Step.nmioKeep h hck hyn hlt⟩

/-- A statement whose redex is a frozen node is no source statement, and no
    `skip`. -/
theorem redex_frozen_src {z io : List Var} {b : Stmt} {s : Stmt} {K : Stmt → Stmt}
    (h : Redex s K (.frozen z io b)) : s.src = false ∧ s ≠ .skip := by
  generalize hr : Stmt.frozen z io b = r at h
  induction h with
  | here => subst hr; exact ⟨rfl, fun h => by cases h⟩
  | seq _ ih => exact ⟨by simp [Stmt.src, (ih hr).1], fun h => by cases h⟩
  | block _ ih => exact ⟨by simp [Stmt.src, (ih hr).1], fun h => by cases h⟩
  | _ => exact ⟨rfl, fun h => by cases h⟩

/-- A panic of a statement whose redex is a frozen node is a panic of the
    node's body, or the thread's waiting turned into one (`Step.waitPanic`). -/
theorem frozen_panic_inv {P : Prog} {m : Mem} {z io : List Var} {b : Stmt} {s : Stmt}
    {K : Stmt → Stmt} (h : Redex s K (.frozen z io b)) : ∀ {m1 : Mem},
      Step P m s (.panic m1) → (∃ m2, Step P m b (.panic m2)) ∨ ∃ s0, Waits m s0 := by
  generalize hr : Stmt.frozen z io b = r at h
  induction h with
  | here =>
    subst hr
    intro m1 hst
    cases hst with
    | frozenP h' => exact .inl ⟨_, h'⟩
    | waitPanic hw => exact .inr ⟨_, hw⟩
  | seq hR ih | scope hR ih | rbind hR ih | frozen hR ih | catchR hR ih | scopeD hR ih
    | scopeL hR ih | block hR ih | give hR ih =>
    subst hr
    intro m1 hst
    have hsrc := redex_frozen_src hR
    cases hst <;> first
      | (rename_i h'; exact ih rfl h')
      | (rename_i h' _; exact ih rfl h')
      | (rename_i _ h'; exact ih rfl h')
      | (rename_i hw; exact .inr ⟨_, hw⟩)
      | simp_all [Stmt.src]
      | skip

/-- No exit passes a frozen node: a statement whose redex is one is at no
    exit. -/
theorem exitAt_redex_frozen {z io : List Var} {b : Stmt} {s e : Stmt} {n : Nat}
    (hx : ExitAt s n e) : ∀ {K : Stmt → Stmt}, Redex s K (.frozen z io b) → False := by
  induction hx with
  | exit => intro K h; cases h
  | seq _ ih => intro K h; cases h; next h' => exact ih h'
  | scope _ ih => intro K h; cases h; next h' => exact ih h'
  | scopeD _ ih => intro K h; cases h; next h' => exact ih h'
  | block _ ih => intro K h; cases h; next h' => exact ih h'
  | give _ ih => intro K h; cases h; next h' => exact ih h'

/-- **A step of a statement whose redex is a frozen node** is a step of the
    node's body, in place; or the node's end, when its body is done; or a
    frame around it handling a panic of the body (or of the thread's
    waiting) with a normal step (`catchP`, `scopeDP`, `scopeLPD`). -/
theorem frozen_step_inv {P : Prog} {m m' : Mem} {z io : List Var} {b : Stmt} {s : Stmt}
    {K : Stmt → Stmt} (h : Redex s K (.frozen z io b)) : ∀ {s' : Stmt},
      Step P m s (.ok m' s') →
      (∃ b', Step P m b (.ok m' b') ∧ s' = K (.frozen z io b')) ∨ (b = .skip ∧ m' = m ∧ s' = K .skip) ∨
      ((∃ m2, Step P m b (.panic m2)) ∨ ∃ s0, Waits m s0) := by
  generalize hr : Stmt.frozen z io b = r at h
  induction h with
  | here =>
    subst hr
    intro s' hst
    cases hst with
    | reap hrs _ _ => simp [Stmt.src] at hrs
    | frozenSkip => exact .inr (.inl ⟨rfl, rfl, rfl⟩)
    | frozenIn h' => exact .inl ⟨_, h', rfl⟩
  | seq hR ih | scope hR ih | rbind hR ih | frozen hR ih | catchR hR ih | scopeD hR ih
    | scopeL hR ih | block hR ih | give hR ih =>
    subst hr
    intro s' hst
    have hsrc := redex_frozen_src hR
    cases hst <;> first
      | (rename_i h'; rcases ih rfl h' with ⟨b', h1, rfl⟩ | ⟨h1, h2, rfl⟩ | h3
         · exact .inl ⟨b', h1, rfl⟩
         · exact .inr (.inl ⟨h1, h2, rfl⟩)
         · exact .inr (.inr h3))
      | (rename_i h'; exact .inr (.inr (frozen_panic_inv hR h')))
      | (rename_i _ h'; exact .inr (.inr (frozen_panic_inv hR h')))
      | (rename_i _ _ h'; exact .inr (.inr (frozen_panic_inv hR h')))
      | (rename_i h' _; exact .inr (.inr (frozen_panic_inv hR h')))
      | (rename_i h' _ _; exact .inr (.inr (frozen_panic_inv hR h')))
      | (rename_i h' _ _ _; exact .inr (.inr (frozen_panic_inv hR h')))
      | (rename_i _ _ h' _ _; exact .inr (.inr (frozen_panic_inv hR h')))
      | (rename_i h' _ _ _ _; exact .inr (.inr (frozen_panic_inv hR h')))
      | (rename_i hx; exact (exitAt_redex_frozen hx hR).elim)
      | simp_all [Stmt.src]
      | exact absurd rfl hsrc.2
      | skip

end D.Tie
