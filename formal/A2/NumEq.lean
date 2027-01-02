module

public import A2.Values
public import A2.Repl

@[expose] public section

/-! A2 — trees that differ in numbers alone (AGORA-2105).

A number written over a number in a `Vec` moves no buffer, releases nothing
and stores no handle, no view and no name. What the invariant says of memory
(`MInv`) speaks of a number nowhere, so it holds after the write as it held
before, for the same context: no view and no borrow ends. `Val.noNum` forgets
a tree's numbers; two trees are similar when it makes them one, and two
stores when their slots hold similar values and all else is the same
(`MemSim`). Every part of the invariant is carried from a store to a similar
one (`MInv.sim`). -/

namespace A2

mutual
/-- A tree without its numbers. (An `arc` share's payload is the block's,
    which no write changes: it is left as it is.) -/
def Val.noNum : Val → Val
  | .int _ => .int 0
  | .node t c d es => .node t c d (noNumL es)
  | .pair v w => .pair v.noNum w.noNum
  | .inl v => .inl v.noNum
  | .inr v => .inr v.noNum
  | .pkg fs te ms v cs => .pkg fs te ms v.noNum cs
  | v => v
def noNumL : List Val → List Val
  | [] => []
  | e :: es => e.noNum :: noNumL es
end

theorem noNumL_map (es : List Val) : noNumL es = es.map Val.noNum := by
  induction es with
  | nil => rfl
  | cons _ _ ih => simp [noNumL, ih]

/-- The two trees differ in numbers alone. -/
def NumEq (v w : Val) : Prop := v.noNum = w.noNum

theorem NumEq.refl (v : Val) : NumEq v v := Eq.refl v.noNum
theorem NumEq.symm {v w : Val} (h : NumEq v w) : NumEq w v := Eq.symm h
theorem NumEq.trans {u v w : Val} (h : NumEq u v) (h' : NumEq v w) : NumEq u w := Eq.trans h h'

theorem NumEq.int_l {n : Nat} {w : Val} (h : NumEq (.int n) w) : ∃ k, w = .int k := by
  cases w <;> simp_all [NumEq, Val.noNum]
theorem NumEq.node_l {t : Ty} {c d : Nat} {es : List Val} {w : Val} (h : NumEq (.node t c d es) w) :
    ∃ es', w = .node t c d es' ∧ es.map Val.noNum = es'.map Val.noNum := by
  cases w <;> simp_all [NumEq, Val.noNum, noNumL_map]
theorem NumEq.pair_l {a b w : Val} (h : NumEq (.pair a b) w) : ∃ a' b', w = .pair a' b' ∧ NumEq a a' ∧ NumEq b b' := by
  cases w with
  | pair a' b' =>
    simp only [NumEq, Val.noNum, Val.pair.injEq] at h
    exact ⟨a', b', rfl, h.1, h.2⟩
  | _ => simp [NumEq, Val.noNum] at h
theorem NumEq.inl_l {a w : Val} (h : NumEq (.inl a) w) : ∃ a', w = .inl a' ∧ NumEq a a' := by
  cases w <;> simp_all [NumEq, Val.noNum]
theorem NumEq.inr_l {a w : Val} (h : NumEq (.inr a) w) : ∃ a', w = .inr a' ∧ NumEq a a' := by
  cases w <;> simp_all [NumEq, Val.noNum]
theorem NumEq.pkg_l {fs : List Nat} {te : Ty} {ms : List Nat} {a w : Val} {cs : List (Var × PMode × Ty)}
    (h : NumEq (.pkg fs te ms a cs) w) : ∃ a', w = .pkg fs te ms a' cs ∧ NumEq a a' := by
  cases w <;> simp_all [NumEq, Val.noNum]
theorem NumEq.view_l {d o l : Nat} {w : Val} (h : NumEq (.view d o l) w) : w = .view d o l := by
  cases w <;> simp_all [NumEq, Val.noNum]
theorem NumEq.href_l {c : Nat} {w : Val} (h : NumEq (.href c) w) : w = .href c := by
  cases w <;> simp_all [NumEq, Val.noNum]
theorem NumEq.arc_l {k : Nat} {p w : Val} (h : NumEq (.arc k p) w) : w = .arc k p := by
  cases w <;> simp_all [NumEq, Val.noNum]
theorem NumEq.lk_l {k : Nat} {w : Val} (h : NumEq (.lk k) w) : w = .lk k := by
  cases w <;> simp_all [NumEq, Val.noNum]
theorem NumEq.cell_l {k : Nat} {w : Val} (h : NumEq (.cell k) w) : w = .cell k := by
  cases w <;> simp_all [NumEq, Val.noNum]
theorem NumEq.share_l {k : Nat} {q : Option Val} {w : Val} (h : NumEq (Val.share k q) w) : w = Val.share k q := by
  cases q with
  | some => exact h.arc_l
  | none => exact h.lk_l

/-- An element of a node has a similar one at its place in a similar node. -/
theorem numEq_getElem? {es es' : List Val} (h : es.map Val.noNum = es'.map Val.noNum) {i : Nat} {e : Val}
    (he : es[i]? = some e) : ∃ e', es'[i]? = some e' ∧ NumEq e e' := by
  have h1 := congrArg (fun l => l[i]?) h
  simp only [List.getElem?_map, he, Option.map_some] at h1
  cases h2 : es'[i]? with
  | none => rw [h2] at h1; cases h1
  | some e' => rw [h2] at h1; exact ⟨e', rfl, Option.some.inj h1⟩

theorem numEq_mem {es es' : List Val} (h : es.map Val.noNum = es'.map Val.noNum) {e : Val} (he : e ∈ es) :
    ∃ e' ∈ es', NumEq e e' := by
  obtain ⟨i, hi⟩ := List.mem_iff_getElem?.mp he
  obtain ⟨e', h1, h2⟩ := numEq_getElem? h hi
  exact ⟨e', List.mem_iff_getElem?.mpr ⟨i, h1⟩, h2⟩

theorem numEq_length {es es' : List Val} (h : es.map Val.noNum = es'.map Val.noNum) : es.length = es'.length := by
  simpa using congrArg List.length h

mutual
theorem Val.noNum_ids : ∀ v : Val, v.noNum.ids = v.ids
  | .int _ => rfl
  | .node t c d es => by simp [Val.noNum, Val.ids, noNumL_ids es]
  | .pair v w => by simp [Val.noNum, Val.ids, v.noNum_ids, w.noNum_ids]
  | .inl v => by simp [Val.noNum, Val.ids, v.noNum_ids]
  | .inr v => by simp [Val.noNum, Val.ids, v.noNum_ids]
  | .pkg _ _ _ v _ => by simp [Val.noNum, Val.ids, v.noNum_ids]
  | .href _ => rfl
  | .view _ _ _ => rfl
  | .arc _ _ => rfl
  | .lk _ => rfl
  | .cell _ => rfl
theorem noNumL_ids : ∀ es : List Val, idsL (noNumL es) = idsL es
  | [] => rfl
  | e :: es => by simp [noNumL, idsL, e.noNum_ids, noNumL_ids es]
end

mutual
theorem Val.noNum_names : ∀ v : Val, v.noNum.names = v.names
  | .int _ => rfl
  | .node t c d es => by simp [Val.noNum, Val.names, noNumL_names es]
  | .pair v w => by simp [Val.noNum, Val.names, v.noNum_names, w.noNum_names]
  | .inl v => by simp [Val.noNum, Val.names, v.noNum_names]
  | .inr v => by simp [Val.noNum, Val.names, v.noNum_names]
  | .pkg _ _ _ v _ => by simp [Val.noNum, Val.names, v.noNum_names]
  | .href _ => rfl
  | .view _ _ _ => rfl
  | .arc _ _ => rfl
  | .lk _ => rfl
  | .cell _ => rfl
theorem noNumL_names : ∀ es : List Val, namesL (noNumL es) = namesL es
  | [] => rfl
  | e :: es => by simp [noNumL, namesL, e.noNum_names, noNumL_names es]
end

theorem NumEq.ids {v w : Val} (h : NumEq v w) : v.ids = w.ids := by
  rw [← v.noNum_ids, ← w.noNum_ids, h]
theorem NumEq.names {v w : Val} (h : NumEq v w) : v.names = w.names := by
  rw [← v.noNum_names, ← w.noNum_names, h]

/-- A part of a tree has a similar part in a similar tree. -/
theorem Sub.sim {v T : Val} (h : Sub v T) : ∀ {T' : Val}, NumEq T T' → ∃ v', Sub v' T' ∧ NumEq v v' := by
  induction h with
  | refl => exact fun h => ⟨_, .refl _, h⟩
  | child he _ ih =>
    intro T' h
    obtain ⟨es', rfl, hes⟩ := h.node_l
    obtain ⟨e', he', hee⟩ := numEq_mem hes he
    obtain ⟨v', h1, h2⟩ := ih hee
    exact ⟨v', .child he' h1, h2⟩
  | fst _ ih =>
    intro T' h; obtain ⟨a', b', rfl, ha, _⟩ := h.pair_l
    obtain ⟨v', h1, h2⟩ := ih ha; exact ⟨v', .fst h1, h2⟩
  | snd _ ih =>
    intro T' h; obtain ⟨a', b', rfl, _, hb⟩ := h.pair_l
    obtain ⟨v', h1, h2⟩ := ih hb; exact ⟨v', .snd h1, h2⟩
  | inl _ ih =>
    intro T' h; obtain ⟨a', rfl, ha⟩ := h.inl_l
    obtain ⟨v', h1, h2⟩ := ih ha; exact ⟨v', .inl h1, h2⟩
  | inr _ ih =>
    intro T' h; obtain ⟨a', rfl, ha⟩ := h.inr_l
    obtain ⟨v', h1, h2⟩ := ih ha; exact ⟨v', .inr h1, h2⟩
  | pkg _ ih =>
    intro T' h; obtain ⟨a', rfl, ha⟩ := h.pkg_l
    obtain ⟨v', h1, h2⟩ := ih ha; exact ⟨v', .pkg h1, h2⟩

theorem Top.sim {v T : Val} (h : Top v T) : ∀ {T' : Val}, NumEq T T' → ∃ v', Top v' T' ∧ NumEq v v' := by
  induction h with
  | refl => exact fun h => ⟨_, .refl _, h⟩
  | fst _ ih =>
    intro T' h; obtain ⟨a', b', rfl, ha, _⟩ := h.pair_l
    obtain ⟨v', h1, h2⟩ := ih ha; exact ⟨v', .fst h1, h2⟩
  | snd _ ih =>
    intro T' h; obtain ⟨a', b', rfl, _, hb⟩ := h.pair_l
    obtain ⟨v', h1, h2⟩ := ih hb; exact ⟨v', .snd h1, h2⟩
  | inl _ ih =>
    intro T' h; obtain ⟨a', rfl, ha⟩ := h.inl_l
    obtain ⟨v', h1, h2⟩ := ih ha; exact ⟨v', .inl h1, h2⟩
  | inr _ ih =>
    intro T' h; obtain ⟨a', rfl, ha⟩ := h.inr_l
    obtain ⟨v', h1, h2⟩ := ih ha; exact ⟨v', .inr h1, h2⟩
  | pkg _ ih =>
    intro T' h; obtain ⟨a', rfl, ha⟩ := h.pkg_l
    obtain ⟨v', h1, h2⟩ := ih ha; exact ⟨v', .pkg h1, h2⟩

theorem Bare.sim {v T : Val} (h : Bare v T) : ∀ {T' : Val}, NumEq T T' → ∃ v', Bare v' T' ∧ NumEq v v' := by
  induction h with
  | refl => exact fun h => ⟨_, .refl _, h⟩
  | fst _ ih =>
    intro T' h; obtain ⟨a', b', rfl, ha, _⟩ := h.pair_l
    obtain ⟨v', h1, h2⟩ := ih ha; exact ⟨v', .fst h1, h2⟩
  | snd _ ih =>
    intro T' h; obtain ⟨a', b', rfl, _, hb⟩ := h.pair_l
    obtain ⟨v', h1, h2⟩ := ih hb; exact ⟨v', .snd h1, h2⟩
  | inl _ ih =>
    intro T' h; obtain ⟨a', rfl, ha⟩ := h.inl_l
    obtain ⟨v', h1, h2⟩ := ih ha; exact ⟨v', .inl h1, h2⟩
  | inr _ ih =>
    intro T' h; obtain ⟨a', rfl, ha⟩ := h.inr_l
    obtain ⟨v', h1, h2⟩ := ih ha; exact ⟨v', .inr h1, h2⟩

theorem Child.sim {e T T' : Val} (h : Child e T) (hT : NumEq T T') : ∃ e', Child e' T' ∧ NumEq e e' := by
  cases h with
  | elem he =>
    obtain ⟨es', rfl, hes⟩ := hT.node_l
    obtain ⟨e', he', hee⟩ := numEq_mem hes he; exact ⟨e', .elem he', hee⟩
  | fst => obtain ⟨a', b', rfl, ha, _⟩ := hT.pair_l; exact ⟨a', .fst, ha⟩
  | snd => obtain ⟨a', b', rfl, _, hb⟩ := hT.pair_l; exact ⟨b', .snd, hb⟩
  | inl => obtain ⟨a', rfl, ha⟩ := hT.inl_l; exact ⟨a', .inl, ha⟩
  | inr => obtain ⟨a', rfl, ha⟩ := hT.inr_l; exact ⟨a', .inr, ha⟩
  | pkg => obtain ⟨a', rfl, ha⟩ := hT.pkg_l; exact ⟨a', .pkg, ha⟩

theorem Below.sim {n T T' : Val} (h : Below n T) (hT : NumEq T T') : ∃ n', Below n' T' ∧ NumEq n n' := by
  obtain ⟨e, hc, hs⟩ := h
  obtain ⟨e', hc', hee⟩ := hc.sim hT
  obtain ⟨n', hs', hn⟩ := hs.sim hee
  exact ⟨n', ⟨e', hc', hs'⟩, hn⟩

theorem BelowAt.sim {i : Nat} {n T T' : Val} (h : BelowAt i n T) (hT : NumEq T T') :
    ∃ n', BelowAt i n' T' ∧ NumEq n n' := by
  obtain ⟨ty, c, d, es, e, rfl, he, hs⟩ := h
  obtain ⟨es', rfl, hes⟩ := hT.node_l
  obtain ⟨e', he', hee⟩ := numEq_getElem? hes he
  obtain ⟨n', hs', hn⟩ := hs.sim hee
  exact ⟨n', ⟨ty, c, d, es', e', rfl, he', hs'⟩, hn⟩

/-- AGORA-2256: a field stays at its path. -/
theorem fieldAt_sim (p : List Bool) {t t' v : Val} (h : fieldAt p t = some v) (ht : NumEq t t') :
    ∃ v', fieldAt p t' = some v' ∧ NumEq v v' := by
  induction p generalizing t t' with
  | nil => cases h; exact ⟨_, rfl, ht⟩
  | cons b p ih =>
    cases t <;> cases b <;> first | (cases h; done) | skip
    · obtain ⟨a', b', rfl, ha, _⟩ := ht.pair_l
      exact ih (t := _) h ha
    · obtain ⟨a', b', rfl, _, hb⟩ := ht.pair_l
      exact ih (t := _) h hb

theorem Lands.sim {k : Kind} {n n0 n0' : Val} (h : Lands k n n0) (hT : NumEq n0 n0') :
    ∃ n', Lands k n' n0' ∧ NumEq n n' := by
  rcases h with ⟨hk, rfl⟩ | ⟨hk, rfl⟩ | ⟨hk, h⟩ | ⟨i, hk, h⟩ | ⟨hk, h⟩ | ⟨p, v, hk, hp, hv, hs⟩
  · exact ⟨n0', .inl ⟨hk, rfl⟩, hT⟩
  · exact ⟨n0', .inr (.inl ⟨hk, rfl⟩), hT⟩
  · obtain ⟨n', h1, h2⟩ := h.sim hT; exact ⟨n', .inr (.inr (.inl ⟨hk, h1⟩)), h2⟩
  · obtain ⟨n', h1, h2⟩ := h.sim hT; exact ⟨n', .inr (.inr (.inr (.inl ⟨i, hk, h1⟩))), h2⟩
  · obtain ⟨n', h1, h2⟩ := h.sim hT; exact ⟨n', .inr (.inr (.inr (.inr (.inl ⟨hk, h1⟩)))), h2⟩
  · obtain ⟨v', h1, h2⟩ := fieldAt_sim p hv hT
    obtain ⟨n', h3, h4⟩ := hs.sim h2
    exact ⟨n', .inr (.inr (.inr (.inr (.inr ⟨p, v', hk, hp, h1, h3⟩)))), h4⟩

theorem ShareIn.sim {k : Nat} {v v' : Val} (h : ShareIn k v) (hv : NumEq v v') : ShareIn k v' := by
  rcases h with ⟨p, h⟩ | h
  · obtain ⟨w, h1, h2⟩ := h.sim hv; rw [h2.share_l] at h1; exact .inl ⟨p, h1⟩
  · obtain ⟨w, h1, h2⟩ := h.sim hv; rw [h2.cell_l] at h1; exact .inr h1

/-- A similar tree is of the same types. -/
theorem WFv.sim {τ : Ty} {v : Val} (h : WFv τ v) : ∀ {v' : Val}, NumEq v v' → WFv τ v' := by
  induction h with
  | int => intro v' h; obtain ⟨k, rfl⟩ := h.int_l; exact .int
  | view => intro v' h; rw [h.view_l]; exact .view
  | node _ ih =>
    intro v' h; obtain ⟨es', rfl, hes⟩ := h.node_l
    exact .node fun e he => by
      obtain ⟨e0, h0, h1⟩ := numEq_mem hes.symm he; exact ih e0 h0 h1.symm
  | pair _ _ iha ihb => intro v' h; obtain ⟨a', b', rfl, ha, hb⟩ := h.pair_l; exact .pair (iha ha) (ihb hb)
  | inl _ ih => intro v' h; obtain ⟨a', rfl, ha⟩ := h.inl_l; exact .inl (ih ha)
  | inr _ ih => intro v' h; obtain ⟨a', rfl, ha⟩ := h.inr_l; exact .inr (ih ha)
  | pkg _ hq ih => intro v' h; obtain ⟨a', rfl, ha⟩ := h.pkg_l; exact .pkg (ih ha) hq
  | arc hp ht => intro v' h; rw [h.arc_l]; exact .arc hp ht
  | lk => intro v' h; rw [h.lk_l]; exact .lk
  | cell => intro v' h; rw [h.cell_l]; exact .cell
  | dtor hs _ ih => intro v' h; exact .dtor hs (ih h)
  | rguard hp hv => intro v' h; rw [h.arc_l]; exact .rguard hp hv
  | mus _ ih => intro v' h; exact .mus (ih h)
  | mup _ ih => intro v' h; exact .mup (ih h)

/-- ... stores the same views, at the same types. -/
theorem ViewIn.sim {τ s : Ty} {T v : Val} (h : ViewIn τ T s v) : ∀ {T' : Val}, NumEq T T' → ViewIn τ T' s v := by
  induction h with
  | here => intro T' h; rw [h.view_l]; exact .here
  | child he _ ih =>
    intro T' h; obtain ⟨es', rfl, hes⟩ := h.node_l
    obtain ⟨e', he', hee⟩ := numEq_mem hes he; exact .child he' (ih hee)
  | fst _ ih => intro T' h; obtain ⟨a', b', rfl, ha, _⟩ := h.pair_l; exact .fst (ih ha)
  | snd _ ih => intro T' h; obtain ⟨a', b', rfl, _, hb⟩ := h.pair_l; exact .snd (ih hb)
  | inl _ ih => intro T' h; obtain ⟨a', rfl, ha⟩ := h.inl_l; exact .inl (ih ha)
  | inr _ ih => intro T' h; obtain ⟨a', rfl, ha⟩ := h.inr_l; exact .inr (ih ha)
  | pkg _ hq ih => intro T' h; obtain ⟨a', rfl, ha⟩ := h.pkg_l; exact .pkg (ih ha) hq
  | dtor _ ih => intro T' h; exact .dtor (ih h)
  | mus _ ih => intro T' h; exact .mus (ih h)
  | mup _ ih => intro T' h; exact .mup (ih h)

/-- ... and holds the same shares. -/
theorem ArcIn.sim {τ u : Ty} {T : Val} {k : Nat} {p : Option Val} (h : ArcIn τ T u k p) :
    ∀ {T' : Val}, NumEq T T' → ArcIn τ T' u k p := by
  induction h with
  | here => intro T' h; rw [h.arc_l]; exact .here
  | lk => intro T' h; rw [h.lk_l]; exact .lk
  | cell => intro T' h; rw [h.cell_l]; exact .cell
  | child he _ ih =>
    intro T' h; obtain ⟨es', rfl, hes⟩ := h.node_l
    obtain ⟨e', he', hee⟩ := numEq_mem hes he; exact .child he' (ih hee)
  | fst _ ih => intro T' h; obtain ⟨a', b', rfl, ha, _⟩ := h.pair_l; exact .fst (ih ha)
  | snd _ ih => intro T' h; obtain ⟨a', b', rfl, _, hb⟩ := h.pair_l; exact .snd (ih hb)
  | inl _ ih => intro T' h; obtain ⟨a', rfl, ha⟩ := h.inl_l; exact .inl (ih ha)
  | inr _ ih => intro T' h; obtain ⟨a', rfl, ha⟩ := h.inr_l; exact .inr (ih ha)
  | pkg _ hq ih => intro T' h; obtain ⟨a', rfl, ha⟩ := h.pkg_l; exact .pkg (ih ha) hq
  | dtor _ ih => intro T' h; exact .dtor (ih h)
  | rguard => intro T' h; rw [h.arc_l]; exact .rguard
  | mus _ ih => intro T' h; exact .mus (ih h)
  | mup _ ih => intro T' h; exact .mup (ih h)

/-- A tree rewritten at a place by a similar part is similar. -/
theorem NumEq.repl {n n' T T' : Val} (h : NumEq n n') (hr : Repl n n' T T') : NumEq T T' := by
  induction hr with
  | here => exact h
  | elem _ ih =>
    simp only [NumEq] at ih
    simp [NumEq, Val.noNum, noNumL_map, ih]
  | fst _ ih => simp only [NumEq] at ih; simp [NumEq, Val.noNum, ih]
  | snd _ ih => simp only [NumEq] at ih; simp [NumEq, Val.noNum, ih]
  | inl _ ih => simp only [NumEq] at ih; simp [NumEq, Val.noNum, ih]
  | inr _ ih => simp only [NumEq] at ih; simp [NumEq, Val.noNum, ih]
  | pkg _ ih => simp only [NumEq] at ih; simp [NumEq, Val.noNum, ih]

/-- A number written over a number leaves a node similar. -/
theorem numEq_set {t : Ty} {c d n a b : Nat} {es : List Val} (hn : n < es.length) (ha : es[n] = .int a) :
    NumEq (.node t c d es) (.node t c d (es.set n (.int b))) := by
  have h : (es.set n (.int b)).map Val.noNum = es.map Val.noNum := by
    rw [List.map_set]
    have h1 : (es.map Val.noNum)[n]'(by simpa using hn) = Val.noNum (.int b) := by simp [ha, Val.noNum]
    rw [← h1, List.set_getElem_self]
  simp [NumEq, Val.noNum, noNumL_map, h]

/-! ### Similar stores -/

/-- Two stores that differ in numbers alone, in their slots. -/
structure MemSim (m m' : Mem) : Prop where
  alloc : m'.alloc = m.alloc
  nid   : m'.nid = m.nid
  nv    : m'.nv = m.nv
  blk   : m'.blk = m.blk
  st    : ∀ v, (m.st v = none ∧ m'.st v = none) ∨ (∃ o, m.st v = some ⟨o, none⟩ ∧ m'.st v = some ⟨o, none⟩) ∨
            ∃ o a a', m.st v = some ⟨o, some a⟩ ∧ m'.st v = some ⟨o, some a'⟩ ∧ NumEq a a'

section
variable {m m' : Mem} (h : MemSim m m')
include h

theorem MemSim.symm : MemSim m' m where
  alloc := h.alloc.symm
  nid := h.nid.symm
  nv := h.nv.symm
  blk := h.blk.symm
  st v := by
    rcases h.st v with ⟨a, b⟩ | ⟨o, a, b⟩ | ⟨o, a, a', h1, h2, h3⟩
    · exact .inl ⟨b, a⟩
    · exact .inr (.inl ⟨o, b, a⟩)
    · exact .inr (.inr ⟨o, a', a, h2, h1, h3.symm⟩)

theorem MemSim.val {v : Var} {o : Bool} {a : Val} (hv : m.st v = some ⟨o, some a⟩) :
    ∃ a', m'.st v = some ⟨o, some a'⟩ ∧ NumEq a a' := by
  rcases h.st v with ⟨h1, _⟩ | ⟨o1, h1, _⟩ | ⟨o1, a1, a', h1, h2, h3⟩
  · rw [hv] at h1; cases h1
  · rw [hv] at h1; cases h1
  · rw [hv] at h1; cases h1; exact ⟨a', h2, h3⟩

theorem MemSim.slot {v : Var} {sl : Slot} (hv : m.st v = some sl) :
    ∃ sl', m'.st v = some sl' ∧ sl'.own = sl.own ∧
      (∀ a', sl'.val = some a' → ∃ a, sl.val = some a ∧ NumEq a a') ∧
      (∀ a, sl.val = some a → ∃ a', sl'.val = some a' ∧ NumEq a a') := by
  rcases h.st v with ⟨h1, _⟩ | ⟨o1, h1, h2⟩ | ⟨o1, a1, a', h1, h2, h3⟩
  · rw [hv] at h1; cases h1
  · rw [hv] at h1; cases h1
    exact ⟨_, h2, rfl, fun _ h => (by cases h), fun _ h => (by cases h)⟩
  · rw [hv] at h1; cases h1
    exact ⟨_, h2, rfl, fun _ h => by cases h; exact ⟨_, rfl, h3⟩, fun _ h => by cases h; exact ⟨_, rfl, h3⟩⟩

theorem MemSim.dataAtM {d : Nat} {n : Val} (hn : DataAtM m d n) : ∃ n', DataAtM m' d n' ∧ NumEq n n' := by
  rcases hn with ⟨x, t, hx, hs, ty, c, es, rfl⟩ | ⟨k, bl, hk, hs, hr⟩
  · obtain ⟨t', hx', ht⟩ := h.val hx
    obtain ⟨n', hs', hn⟩ := hs.sim ht
    obtain ⟨es', rfl, _⟩ := hn.node_l
    exact ⟨_, .inl ⟨x, t', hx', hs', ty, c, es', rfl⟩, hn⟩
  · exact ⟨n, .inr ⟨k, bl, by rw [h.blk]; exact hk, hs, hr⟩, .refl _⟩

theorem MemSim.nodeAt {c : Nat} {n : Val} (hn : NodeAt m c n) : ∃ n', NodeAt m' c n' ∧ NumEq n n' := by
  rcases hn with ⟨x, t, hx, hs, ty, d, es, rfl⟩ | ⟨k, bl, hk, hs, hr⟩
  · obtain ⟨t', hx', ht⟩ := h.val hx
    obtain ⟨n', hs', hn⟩ := hs.sim ht
    obtain ⟨es', rfl, _⟩ := hn.node_l
    exact ⟨_, .inl ⟨x, t', hx', hs', ty, d, es', rfl⟩, hn⟩
  · exact ⟨n, .inr ⟨k, bl, by rw [h.blk]; exact hk, hs, hr⟩, .refl _⟩

theorem MemSim.rootNode {r : Var} {n : Val} (hn : RootNode m r n) : ∃ n', RootNode m' r n' ∧ NumEq n n' := by
  rcases hn with ⟨T, hT, ht⟩ | ⟨v, c, hv, ht, hc⟩ | ⟨v, d, o, l, hv, ht, hd⟩ | ⟨v, k, q, hv, ht, rfl⟩ | ⟨v, k, hv, ht, rfl⟩
  · obtain ⟨T', hT', hs⟩ := h.val hT
    obtain ⟨n', h1, h2⟩ := ht.sim hs; exact ⟨n', .inl ⟨T', hT', h1⟩, h2⟩
  · obtain ⟨v', hv', hs⟩ := h.val hv
    obtain ⟨w, h1, h2⟩ := ht.sim hs; rw [h2.href_l] at h1
    obtain ⟨n', h3, h4⟩ := h.nodeAt hc; exact ⟨n', .inr (.inl ⟨v', c, hv', h1, h3⟩), h4⟩
  · obtain ⟨v', hv', hs⟩ := h.val hv
    obtain ⟨w, h1, h2⟩ := ht.sim hs; rw [h2.view_l] at h1
    obtain ⟨n', h3, h4⟩ := h.dataAtM hd; exact ⟨n', .inr (.inr (.inl ⟨v', d, o, l, hv', h1, h3⟩)), h4⟩
  · obtain ⟨v', hv', hs⟩ := h.val hv
    obtain ⟨w, h1, h2⟩ := ht.sim hs; rw [h2.share_l] at h1
    exact ⟨_, .inr (.inr (.inr (.inl ⟨v', k, q, hv', h1, rfl⟩))), .refl _⟩
  · obtain ⟨v', hv', hs⟩ := h.val hv
    obtain ⟨w, h1, h2⟩ := ht.sim hs; rw [h2.cell_l] at h1
    exact ⟨_, .inr (.inr (.inr (.inr ⟨v', k, hv', h1, rfl⟩))), .refl _⟩

theorem MemSim.rootAt {dep : Dep} {n : Val} (hn : RootAt m dep n) : ∃ n', RootAt m' dep n' ∧ NumEq n n' := by
  obtain ⟨r, k⟩ := dep
  cases k <;> first
    | exact h.rootNode hn
    | (obtain ⟨T', hT', hs⟩ := h.val hn; exact ⟨T', hT', hs⟩)

theorem MemSim.rootMem {r : Var} (hr : RootMem m r) : RootMem m' r := by
  rcases hr with ⟨o, ho⟩ | ⟨n0, hn⟩
  · obtain ⟨sl', h1, h2, _⟩ := h.slot ho
    cases sl' with | mk o' v' => cases h2; exact .inl ⟨v', h1⟩
  · obtain ⟨n', h1, _⟩ := h.rootNode hn; exact .inr ⟨n', h1⟩

theorem MemSim.shReach {r : Var} {k : Nat} (hr : ShReach m r k) : ShReach m' r k := by
  induction hr with
  | node hn hs => obtain ⟨n', h1, h2⟩ := h.rootNode hn; exact .node h1 (hs.sim h2)
  | pay _ hk hs ih => exact .pay ih (by rw [h.blk]; exact hk) hs

theorem MemSim.landed {dep : Dep} {n : Val} (hl : Landed m dep n) : ∃ n', Landed m' dep n' ∧ NumEq n n' := by
  rcases hl with ⟨n0, hr, hl⟩ | ⟨hk, hr, k, bl, hb, hs, hsh⟩
  · obtain ⟨n0', h1, h2⟩ := h.rootAt hr
    obtain ⟨n', h3, h4⟩ := hl.sim h2; exact ⟨n', .inl ⟨n0', h1, h3⟩, h4⟩
  · exact ⟨n, .inr ⟨hk, h.rootMem hr, k, bl, by rw [h.blk]; exact hb, hs, h.shReach hsh⟩, .refl _⟩

/-- A share lands where it landed: it is the same share. -/
theorem MemSim.arcLanded {dep : Dep} {n : Val} (hl : ArcLanded m dep n) (hn : ∀ {w}, NumEq n w → w = n) :
    ArcLanded m' dep n := by
  rcases hl with ⟨n0, hr, hl⟩ | ⟨hk, hr, hs⟩
  · obtain ⟨n0', h1, h2⟩ := h.rootAt hr
    obtain ⟨n', h3, h4⟩ := hl.sim h2; rw [hn h4] at h3; exact .inl ⟨n0', h1, h3⟩
  · exact .inr ⟨hk, h.rootMem hr, fun k hk => h.shReach (hs k hk)⟩

theorem MemSim.cellLanded {dep : Dep} {k : Nat} (hl : CellLanded m dep k) : CellLanded m' dep k := by
  obtain ⟨n0, hr, hl⟩ := hl
  obtain ⟨n0', h1, h2⟩ := h.rootAt hr
  obtain ⟨n', h3, h4⟩ := hl.sim h2; rw [h4.cell_l] at h3; exact ⟨n0', h1, h3⟩

theorem MemSim.viewAt {dep : Dep} {d o l : Nat} {t : Ty} (hv : ViewAt m dep d o l t) : ViewAt m' dep d o l t := by
  obtain ⟨c, es, hk, hl, hlen, hw⟩ := hv
  obtain ⟨n', h1, h2⟩ := h.landed hl
  obtain ⟨es', rfl, hes⟩ := h2.node_l
  exact ⟨c, es', hk, h1, numEq_length hes ▸ hlen, hw.sim h2⟩

/-- What a tree stores of views is valid of a similar one, in a similar store. -/
theorem MemSim.viewsOK {τ : Ty} {T T' : Val} {H : List Dep} (hv : ViewsOK m τ T H) (hT : NumEq T T') :
    ViewsOK m' τ T' H := fun s v hin => by
  obtain ⟨d, o, l, rfl, hd⟩ := hv s v (hin.sim hT.symm)
  exact ⟨d, o, l, rfl, hd.imp (fun ⟨dep, h1, h2⟩ => ⟨dep, h1, h.viewAt h2⟩) (·.of_blk h.blk)⟩

theorem MemSim.sharesOK {τ : Ty} {T T' : Val} (hs : SharesOK m τ T) (hT : NumEq T T') : SharesOK m' τ T' :=
  fun u k p ha => by rw [h.blk]; exact hs u k p (ha.sim hT.symm)

theorem MemSim.hrefAt {dep : Dep} {c : Nat} {t : Ty} {H : List Dep} (hh : HrefAt m dep c t H) : HrefAt m' dep c t H := by
  obtain ⟨d, es, hl, hw, hv, hn, hs⟩ := hh
  obtain ⟨n', h1, h2⟩ := h.landed hl
  obtain ⟨es', rfl, _⟩ := h2.node_l
  exact ⟨d, es', h1, hw.sim h2, h.viewsOK hv h2, fun x hx => hn x (h2.names ▸ hx), h.sharesOK hs h2⟩

theorem MemSim.elemViews {P H : List Dep} {d : Nat} {t : Ty} (he : ElemViews m P d t H) : ElemViews m' P d t H :=
  fun ht => by
    obtain ⟨dep, hd, c, es, hl, hw, hv⟩ := he ht
    obtain ⟨n', h1, h2⟩ := h.landed hl
    obtain ⟨es', rfl, _⟩ := h2.node_l
    exact ⟨dep, hd, c, es', h1, hw.sim h2, h.viewsOK hv h2⟩

theorem MemSim.valOK {τ : Ty} {v : Val} {P H : List Dep} (hv : ValOK m τ v P H) :
    ∀ {v' : Val}, NumEq v v' → ValOK m' τ v' P H := by
  induction hv with
  | int => intro v' e; obtain ⟨k, rfl⟩ := e.int_l; exact .int
  | href hd => intro v' e; rw [e.href_l]; obtain ⟨dep, h1, h2⟩ := hd; exact .href ⟨dep, h1, h.hrefAt h2⟩
  | view hd he => intro v' e; rw [e.view_l]; obtain ⟨dep, h1, h2⟩ := hd; exact .view ⟨dep, h1, h.viewAt h2⟩ (h.elemViews he)
  | sview hs => intro v' e; rw [e.view_l]; exact .sview (hs.of_blk h.blk)
  | pair _ _ iha ihb => intro v' e; obtain ⟨a', b', rfl, ha, hb⟩ := e.pair_l; exact .pair (iha ha) (ihb hb)
  | inl _ ih => intro v' e; obtain ⟨a', rfl, ha⟩ := e.inl_l; exact .inl (ih ha)
  | inr _ ih => intro v' e; obtain ⟨a', rfl, ha⟩ := e.inr_l; exact .inr (ih ha)
  | pkg _ hq ih => intro v' e; obtain ⟨a', rfl, ha⟩ := e.pkg_l; exact .pkg (ih ha) hq
  | arc hb hw ht hd =>
    intro v' e; rw [e.arc_l]; obtain ⟨dep, h1, h2⟩ := hd
    exact .arc (by rw [h.blk]; exact hb) hw ht ⟨dep, h1, h.arcLanded h2 (·.arc_l)⟩
  | rguard hb hw ht hd =>
    intro v' e; rw [e.arc_l]; obtain ⟨dep, h1, h2⟩ := hd
    exact .rguard (by rw [h.blk]; exact hb) hw ht ⟨dep, h1, h.arcLanded h2 (·.arc_l)⟩
  | lk hb hd =>
    intro v' e; rw [e.lk_l]; obtain ⟨dep, h1, h2⟩ := hd
    exact .lk (by rw [h.blk]; exact hb) ⟨dep, h1, h.arcLanded h2 (·.lk_l)⟩
  | cell hb hd =>
    intro v' e; rw [e.cell_l]; obtain ⟨dep, h1, h2⟩ := hd
    exact .cell (by rw [h.blk]; exact hb) ⟨dep, h1, h.cellLanded h2⟩
  | dtor _ ih => intro v' e; exact .dtor (ih e)
  | mus _ ih => intro v' e; exact .mus (ih e)
  | mup _ ih => intro v' e; exact .mup (ih e)

theorem MemSim.ownedAt {x : Var} {T : Val} (hT : OwnedAt m x T) : ∃ T', OwnedAt m' x T' ∧ NumEq T T' := h.val hT

theorem MemSim.heapOK (hh : HeapOK m) : HeapOK m' where
  nodup x t ht := by obtain ⟨t0, h1, h2⟩ := h.symm.ownedAt ht; rw [h2.ids]; exact hh.nodup x t0 h1
  disj x y t u hne ht hu := by
    obtain ⟨t0, h1, h2⟩ := h.symm.ownedAt ht; obtain ⟨u0, h3, h4⟩ := h.symm.ownedAt hu
    rw [h2.ids, h4.ids]; exact hh.disj x y t0 u0 hne h1 h3
  alloc x t ht := by
    obtain ⟨t0, h1, h2⟩ := h.symm.ownedAt ht; rw [h2.ids, h.alloc, h.nid]; exact hh.alloc x t0 h1
  blk := hh.blk.frame h.blk (Nat.le_of_eq h.nid.symm) (fun i _ => by rw [h.alloc]) fun x T hT i hi => by
    obtain ⟨t0, h1, h2⟩ := h.symm.ownedAt hT; exact hh.notPay h1 (h2.ids ▸ hi)
  views := by rw [h.blk]; exact hh.views

theorem MemSim.pkgFreeId {i : Nat} (hp : PkgFreeId m i) : PkgFreeId m' i := fun r T hT fs te ms ev cs hs t c d es hn => by
  obtain ⟨T0, h1, h2⟩ := h.symm.val hT
  obtain ⟨p, h3, h4⟩ := hs.sim h2
  obtain ⟨ev0, rfl, h5⟩ := h4.pkg_l
  obtain ⟨n0, h6, h7⟩ := hn.sim h5
  obtain ⟨es0, rfl, _⟩ := h7.node_l
  exact hp r T0 h1 fs te ms ev0 cs h3 t c d es0 h6

theorem MemSim.pkgNames {Γ : Ctx} {E : Entry} {v v' : Val} {i : Nat} (hn : PkgNames m Γ E v i) (hv : NumEq v v') :
    PkgNames m' Γ E v' i := by
  rcases hn with ⟨hm, hc, hx⟩ | ⟨hm, hc, o, l, hx⟩ | ⟨hm, hc, c, r, T, t, d, es, hx, hT, hs, o, l, hw⟩ | ⟨hm, hc, o, l, hx⟩
  · refine .inl ⟨hm, hc, hx.imp ?_ ?_⟩
    · rintro ⟨c, hb, rfl⟩; obtain ⟨w, h1, h2⟩ := hb.sim hv; rw [h2.href_l] at h1; exact ⟨_, h1, rfl⟩
    · rintro ⟨o, l, rfl⟩; exact ⟨o, l, hv.view_l⟩
  · obtain ⟨w, h1, h2⟩ := hx.sim hv; rw [h2.view_l] at h1; exact .inr (.inl ⟨hm, hc, o, l, h1⟩)
  · obtain ⟨T', hT', hTT⟩ := h.val hT
    obtain ⟨n', h1, h2⟩ := hs.sim hTT
    obtain ⟨es', rfl, _⟩ := h2.node_l
    obtain ⟨w, h3, h4⟩ := hw.sim h2; rw [h4.view_l] at h3
    refine .inr (.inr (.inl ⟨hm, hc, c, r, T', t, d, es', hx.imp ?_ ?_, hT', h1, o, l, h3⟩))
    · intro hb; obtain ⟨w, h1, h2⟩ := hb.sim hv; rw [h2.href_l] at h1; exact h1
    · rintro ⟨o', l', rfl⟩; exact ⟨o', l', hv.view_l⟩
  · obtain ⟨w, h1, h2⟩ := hx.sim hv; rw [h2.view_l] at h1; exact .inr (.inr (.inr ⟨hm, hc, o, l, h1⟩))

/-- **A change of numbers keeps the invariant**, for the same context: a
    store that differs from a valid one in numbers alone is valid. -/
theorem MInv.sim {Γ : Ctx} (hi : MInv m Γ) : MInv m' Γ where
  dom v := by
    rw [hi.dom v]
    rcases h.st v with ⟨a, b⟩ | ⟨o, a, b⟩ | ⟨o, a, a', h1, h2, _⟩
    · rw [a, b]
    · rw [a, b]
    · rw [h1, h2]; rfl
  slot v E hE := by
    obtain ⟨sl, hsl, hok, h1, h2, h3⟩ := hi.slot v E hE
    obtain ⟨sl', hsl', ho, hb, hf⟩ := h.slot hsl
    refine ⟨sl', hsl', hok, fun hd => ho.trans (h1 hd), fun hw => ?_, fun hw hl => ?_⟩
    · obtain ⟨h4, h5, h6⟩ := h2 (ho ▸ hw)
      refine ⟨h4, fun T hT => ?_, fun hl => ?_⟩
      · obtain ⟨T0, h7, h8⟩ := hb T hT; exact (h5 T0 h7).sim h8
      · obtain ⟨T, h7, h8⟩ := h6 hl
        obtain ⟨T', h9, h10⟩ := hf T h7; exact ⟨T', h9, h.viewsOK h8 h10⟩
    · obtain ⟨v0, h4, h5⟩ := h3 (ho ▸ hw) hl
      obtain ⟨v', h6, h7⟩ := hf v0 h4; exact ⟨v', h6, h.valOK h5 h7⟩
  heap := h.heapOK hi.heap
  nvSt v hv := by
    rw [h.nv]; refine hi.nvSt v ?_
    cases hs : m.st v with
    | some _ => rfl
    | none =>
      rcases h.st v with ⟨_, b⟩ | ⟨o, a, _⟩ | ⟨o, a, a', h1, _⟩
      · rw [b] at hv; cases hv
      · rw [hs] at a; cases a
      · rw [hs] at h1; cases h1
  noInout := hi.noInout
  noRegion := hi.noRegion
  noDyn := hi.noDyn
  wf := hi.wf
  noSelf := hi.noSelf
  rootbLive := hi.rootbLive
  rootbLt := hi.rootbLt
  names := hi.names
  fresh := hi.fresh
  held v E sl T hE hl hs hT := by
    obtain ⟨sl0, h1, _, _, hf⟩ := h.symm.slot hs
    obtain ⟨T0, h2, h3⟩ := hf T hT
    exact fun c hc => hi.held v E sl0 T0 hE hl h1 h2 c (h3.names ▸ hc)
  pkgs v sl T hs hT fs te ms e cs hsub := by
    obtain ⟨sl0, h1, _, _, hf⟩ := h.symm.slot hs
    obtain ⟨T0, h2, h3⟩ := hf T hT
    obtain ⟨p, h4, h5⟩ := hsub.sim h3
    obtain ⟨e0, rfl, h6⟩ := h5.pkg_l
    have := hi.pkgs v sl0 T0 h1 h2 fs te ms e0 cs h4
    rw [← h6.names] at this; exact this
  noPkg v E sl T hE hs hT hf fs te ms e cs hsub := by
    obtain ⟨sl0, h1, _, _, hf'⟩ := h.symm.slot hs
    obtain ⟨T0, h2, h3⟩ := hf' T hT
    obtain ⟨p, h4, h5⟩ := hsub.sim h3
    obtain ⟨e0, rfl, h6⟩ := h5.pkg_l
    exact hi.noPkg v E sl0 T0 hE h1 h2 hf fs te ms e0 cs h4
  armed v E sl hE hs hd hm T hT := by
    obtain ⟨sl0, h1, _, _, hf⟩ := h.symm.slot hs
    obtain ⟨T0, h2, h3⟩ := hf T hT
    obtain ⟨h4, h5⟩ := hi.armed v E sl0 hE h1 hd hm T0 h2
    exact ⟨h4, h.viewsOK h5 h3.symm⟩
  shares v E sl T hE hs ho hT := by
    obtain ⟨sl0, h1, ho', _, hf⟩ := h.symm.slot hs
    obtain ⟨T0, h2, h3⟩ := hf T hT
    exact h.sharesOK (hi.shares v E sl0 T0 hE h1 (ho'.trans ho) h2) h3.symm
  blocks k bl hk := by
    rw [h.blk] at hk
    obtain ⟨h1, h2, h3, h4⟩ := hi.blocks k bl hk
    exact ⟨h1, h2.of_blk h.blk, fun p hp => ⟨(h3 p hp).1, h.sharesOK (h3 p hp).2 (.refl _)⟩, h4⟩
  pkgFree x Ex o v hx ha hs i hn := by
    obtain ⟨v0, h1, h2⟩ := h.symm.val hs
    exact h.pkgFreeId (hi.pkgFree x Ex o v0 hx ha h1 i (h.symm.pkgNames hn h2))
  selfOwn v E T hE hs hor := by
    obtain ⟨T0, h1, h2⟩ := h.symm.val hs
    have hsf := hi.selfOwn v E T0 hE h1 hor
    intro d o l hd u c es hn
    obtain ⟨w, h3, h4⟩ := hd.sim h2; rw [h4.view_l] at h3
    obtain ⟨n0, h5, h6⟩ := hn.sim h2; obtain ⟨es0, rfl, _⟩ := h6.node_l
    exact hsf d o l h3 u c es0 h5
end

end A2
