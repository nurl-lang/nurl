module

public import A2.Preservation

@[expose] public section

/-! A2 — progress: a well-typed configuration has finished, or it steps (or
panics, which is a defined way to stop). -/

namespace A2

/-- A live enum binding holds an enum. AGORA-1197: read by the slot's own
    flag `o`, which is the mode's unless the entry is `.dyn` (whose flag the
    callee set): an owner's slot holds a tree of the type, a lend's a value
    valid at it. -/
theorem sum_slot {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {y : Var} {E : Entry} (hy : Γ y = some E)
    (hl : E.live = true) {a b : Ty} (ht : E.ty = .sum a b) :
    ∃ o v, ((m.st y = some ⟨o, some (.inl v)⟩) ∨ (m.st y = some ⟨o, some (.inr v)⟩)) ∧
      (E.mode ≠ .dyn → o = E.mode.ownSlot) := by
  obtain ⟨sl, hsl, _, hmo, hown, hlend⟩ := hi.slot y E hy
  obtain ⟨o, val⟩ := sl
  cases o
  · obtain ⟨v, hv, hok⟩ := hlend rfl hl
    simp only at hv; subst hv
    rw [ht] at hok
    rcases valOK_sum.mp hok with ⟨x, rfl, _⟩ | ⟨x, rfl, _⟩
    · exact ⟨false, _, Or.inl hsl, hmo⟩
    · exact ⟨false, _, Or.inr hsl, hmo⟩
  · obtain ⟨_, hwf, hlv⟩ := hown rfl
    obtain ⟨T, hT, _⟩ := hlv hl
    simp only at hT; subst hT
    have hw := hwf _ rfl
    rw [ht] at hw
    cases hw with
    | inl _ => exact ⟨true, _, Or.inl hsl, hmo⟩
    | inr _ => exact ⟨true, _, Or.inr hsl, hmo⟩

/-- …through a destructor type (A2-drop.3a: `getl` / `getr` lend a payload of
    a destructor enum). -/
theorem sum_slot_undtor {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {y : Var} {E : Entry} (hy : Γ y = some E)
    (hl : E.live = true) {a b : Ty} (ht : E.ty.undtor = .sum a b) :
    ∃ o v, ((m.st y = some ⟨o, some (.inl v)⟩) ∨ (m.st y = some ⟨o, some (.inr v)⟩)) ∧
      (E.mode ≠ .dyn → o = E.mode.ownSlot) := by
  obtain ⟨sl, hsl, _, hmo, hown, hlend⟩ := hi.slot y E hy
  obtain ⟨o, val⟩ := sl
  cases o
  · obtain ⟨v, hv, hok⟩ := hlend rfl hl
    simp only at hv; subst hv
    rw [← valOK_undtor, ht] at hok
    rcases valOK_sum.mp hok with ⟨x, rfl, _⟩ | ⟨x, rfl, _⟩
    · exact ⟨false, _, Or.inl hsl, hmo⟩
    · exact ⟨false, _, Or.inr hsl, hmo⟩
  · obtain ⟨_, hwf, hlv⟩ := hown rfl
    obtain ⟨T, hT, _⟩ := hlv hl
    simp only at hT; subst hT
    have hw' := (hwf _ rfl).undtor
    rw [ht] at hw'
    cases hw' with
    | inl _ => exact ⟨true, _, Or.inl hsl, hmo⟩
    | inr _ => exact ⟨true, _, Or.inr hsl, hmo⟩

theorem eval_exists {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {e : Expr} (he : ExprT Γ e) :
    ∃ n, Eval m e n := by
  induction he with
  | lit => exact ⟨_, Eval.lit⟩
  | var hx hl ht =>
    rename_i x E
    have hos : E.mode.ownSlot = false := by
      cases h : E.mode.ownSlot with
      | false => rfl
      | true =>
        obtain ⟨_, _, _, _, hown, _⟩ := hi.slotS x E hx (hi.noDyn x E hx)
        obtain ⟨h', _⟩ := hown h
        rw [ht] at h'; cases h'
    obtain ⟨v, hv, hok⟩ := hi.bor_val hx hl hos (hi.noDyn _ _ hx)
    rw [ht] at hok
    obtain ⟨n, rfl⟩ := valOK_int.mp hok
    exact ⟨n, Eval.var hv⟩
  | add _ _ iha ihb =>
    obtain ⟨p, hp⟩ := iha; obtain ⟨q, hq⟩ := ihb; exact ⟨_, Eval.add hp hq⟩
  | lt _ _ iha ihb =>
    obtain ⟨p, hp⟩ := iha; obtain ⟨q, hq⟩ := ihb; exact ⟨_, Eval.lt hp hq⟩
  | dec _ iha =>
    obtain ⟨p, hp⟩ := iha; exact ⟨_, Eval.dec hp⟩
  | len hx hl ht =>
    obtain ⟨c, d, es, hvec, _⟩ := hi.vec_node hx hl ht
    exact ⟨_, Eval.len hvec⟩
  | slen hx hl ht =>
    obtain ⟨d, o, l, _, _, hs, _⟩ := hi.slice_node hx hl ht
    exact ⟨_, Eval.slen hs⟩
  | isl hx hl ht =>
    obtain ⟨_, v, hv | hv, _⟩ := sum_slot_undtor hi hx hl ht
    · exact ⟨_, Eval.isl hv⟩
    · exact ⟨_, Eval.isr hv⟩
  | any => exact ⟨0, Eval.any⟩

theorem frees_owned {m : Mem} (hh : HeapOK m) {x : Var} {τ : Ty} {t : Val}
    (hx : m.st x = some ⟨true, some t⟩) (hw : WFv τ t) : ∃ a', Frees m.alloc t a' :=
  frees_exists hw m.alloc (hh.nodup x t hx) (fun i hi => (hh.alloc x t hx i hi).1)

theorem dropSlot_exists {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {x : Var} {E : Entry}
    (hx : Γ x = some E) : ∃ sl a', m.st x = some sl ∧ DropSlot m.alloc sl a' := by
  obtain ⟨sl, hsl, _, hso, hown, _⟩ := hi.slotS x E hx (hi.noDyn x E hx)
  obtain ⟨o, val⟩ := sl
  cases o with
  | false => exact ⟨_, m.alloc, hsl, DropSlot.borrowed⟩
  | true =>
    cases val with
    | none => exact ⟨_, m.alloc, hsl, DropSlot.moved⟩
    | some t =>
      have hos : E.mode.ownSlot = true := by simp at hso; exact hso
      obtain ⟨_, hwf, _⟩ := hown hos
      obtain ⟨a', ha⟩ := frees_owned hi.heap hsl (hwf t rfl)
      exact ⟨_, a', hsl, DropSlot.owned ha⟩

/-- A3.5's third cut: what a hand-over takes from a borrowed binding is an
    integer or a slice (`PushArg`), which holds no library handle. -/
theorem PushArg.bor_noCell {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {F : List Var} {y : Var} {E : Entry}
    {t : Ty} {D : List Dep} {Γ1 : Ctx} (hpa : PushArg Γ F y E t D Γ1) (hy : Γ y = some E)
    (hl : E.live = true) (hty : E.ty = t) {v : Val} (hv : m.st y = some ⟨false, some v⟩) :
    ∀ k, ¬ Sub (.cell k) v := by
  -- (AGORA-1197: a slot that does not own is a lend's, for every mode,
  -- `.dyn` too, `SlotOK.ownSlot_false`.)
  obtain ⟨sl, hsl, _, hmo, _, hbor⟩ := hi.slot y E hy
  rw [hv] at hsl; cases hsl
  have hos : E.mode.ownSlot = false := SlotOK.ownSlot_false hmo rfl
  obtain ⟨w, hw, hok⟩ := hbor rfl hl
  cases hw
  intro k hs
  cases hpa with
  | move _ hm _ _ _ => rw [hm] at hos; cases hos
  | int => rw [hty] at hok; obtain ⟨n, rfl⟩ := valOK_int.mp hok; cases hs
  | slice => rw [hty] at hok; obtain ⟨d, o, l, rfl, _⟩ := valOK_slice.mp hok; cases hs

/-- A live binding has a value to hand on. -/
theorem takeVal_exists {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {y : Var} {E : Entry} (hy : Γ y = some E)
    (hl : E.live = true) {F : List Var} {t : Ty} {D : List Dep} {Γ1 : Ctx} (hpa : PushArg Γ F y E t D Γ1)
    (hty : E.ty = t) : ∃ v m1, TakeVal m y v m1 := by
  -- (AGORA-1197: by the slot's own flag, for every mode: an owner's tree
  -- is taken, a lend's value handed on.)
  obtain ⟨sl0, hsl0, _, _, hown0, hlend0⟩ := hi.slot y E hy
  obtain ⟨o0, val0⟩ := sl0
  cases o0
  case true =>
    obtain ⟨T, hT0, _⟩ := (hown0 rfl).2.2 hl
    simp only at hT0; subst hT0
    exact ⟨T, _, TakeVal.own hsl0⟩
  case false =>
    obtain ⟨v, hv0, _⟩ := hlend0 rfl hl
    simp only at hv0; subst hv0
    exact ⟨v, m, TakeVal.bor hsl0 (hpa.bor_noCell hi hy hl hty hsl0)⟩

/-- A live struct binding holds a struct. -/
theorem pair_slot {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {y : Var} {E : Entry} (hy : Γ y = some E)
    (hl : E.live = true) {a b : Ty} (ht : E.ty.undtor = .prod a b) :
    ∃ o v w, m.st y = some ⟨o, some (.pair v w)⟩ := by
  -- (AGORA-1197: by the slot's own flag, for every mode.)
  obtain ⟨sl0, hsl0, _, _, hown0, hlend0⟩ := hi.slot y E hy
  obtain ⟨o0, val0⟩ := sl0
  cases o0
  case true =>
    obtain ⟨_, hwf, hlv⟩ := hown0 rfl
    obtain ⟨T, hT0, _⟩ := hlv hl
    simp only at hT0; subst hT0
    have hw' := (hwf _ rfl).undtor
    rw [ht] at hw'; cases hw'
    exact ⟨_, _, _, hsl0⟩
  case false =>
    obtain ⟨v, hv0, hok⟩ := hlend0 rfl hl
    simp only at hv0; subst hv0
    rw [← valOK_undtor, ht] at hok; obtain ⟨x, z, rfl, _⟩ := valOK_prod.mp hok
    exact ⟨_, _, _, hsl0⟩

/-- AGORA-2256: a field at a path a type has is there in a value of it. -/
theorem fieldAt_exists_own : ∀ {p : List Bool} {τ t : Ty} {T : Val}, Ty.fieldAt p τ = some t → WFv τ T →
    ∃ x, fieldAt p T = some x
  | [], _, _, T, _, _ => ⟨T, rfl⟩
  | b :: p, τ, t, T, ht, hw => by
    obtain ⟨a, c, hty, ht'⟩ := Ty.fieldAt_undtor ht
    have hw' := hw.undtor
    rw [hty] at hw'
    cases hw' with
    | pair ha hb =>
      cases b
      · exact fieldAt_exists_own (p := p) ht' ha
      · exact fieldAt_exists_own (p := p) ht' hb

theorem fieldAt_exists_bor {m : Mem} {H : List Dep} : ∀ {p : List Bool} {τ t : Ty} {T : Val} {P : List Dep},
    Ty.fieldAt p τ = some t → ValOK m τ T P H → ∃ x, fieldAt p T = some x
  | [], _, _, T, _, _, _ => ⟨T, rfl⟩
  | b :: p, τ, t, T, P, ht, hok => by
    obtain ⟨a, c, hty, ht'⟩ := Ty.fieldAt_undtor ht
    rw [← valOK_undtor, hty] at hok
    obtain ⟨u, w, rfl, hu, hw⟩ := valOK_prod.mp hok
    cases b
    · exact fieldAt_exists_bor (p := p) ht' hu
    · exact fieldAt_exists_bor (p := p) ht' hw

theorem field_slot {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {y : Var} {E : Entry} (hy : Γ y = some E)
    (hl : E.live = true) {p : List Bool} (_hp : p ≠ []) {t : Ty} (ht : Ty.fieldAt p E.ty = some t) :
    ∃ o T x, m.st y = some ⟨o, some T⟩ ∧ fieldAt p T = some x := by
  cases hos : E.mode.ownSlot with
  | true =>
    obtain ⟨T, hT, hwT, _⟩ := hi.own_val hy hl hos
    obtain ⟨x, hx⟩ := fieldAt_exists_own ht hwT
    exact ⟨_, T, x, hT, hx⟩
  | false =>
    obtain ⟨T, hT, hok⟩ := hi.bor_val hy hl hos (hi.noDyn _ _ hy)
    obtain ⟨x, hx⟩ := fieldAt_exists_bor ht hok
    exact ⟨_, T, x, hT, hx⟩

theorem evalR_exists {m : Mem} {Γ Γ1 : Ctx} {F V : List Var} {r : Rhs} {E : Entry} (hi : MInv m Γ)
    (hanchS : RootbAnchS Γ F V) (hV : ∀ y ∈ r.vars, y ∈ V)
    (hr : RhsT Γ F r E Γ1) (hnb : ¬ RBlocked m r) : ∃ res, EvalR m r res := by
  have hanch : RootbAnch Γ F := hanchS.toH
  cases hr with
  | expr he =>
    obtain ⟨n, hn⟩ := eval_exists hi he; exact ⟨_, EvalR.expr hn⟩
  | new _ => exact ⟨_, EvalR.new (es := []) (Or.inl rfl)⟩
  | take hy hl ht _ hcan =>
    -- Agora #826: `y` owns its `Vec` (a run-time context has no `inout` binding)
    obtain ⟨T, hT, hw, _⟩ := hi.own_val hy hl hcan.ownSlot
    rw [ht] at hw; cases hw
    exact ⟨_, EvalR.take hT⟩
  | takeS hy hl ht _ hcan =>
    -- AGORA-1054: `y` owns its option: `some` takes, `none` panics
    obtain ⟨T, hT, hw, _⟩ := hi.own_val hy hl hcan.ownSlot
    rw [ht] at hw
    cases hw with
    | inl _ => exact ⟨_, EvalR.takeSP hT⟩
    | inr _ => exact ⟨_, EvalR.takeS hT⟩
  | moveOwn hy hl hm _ _ =>
    obtain ⟨T, hT, _⟩ := hi.own_val hy hl hm.ownSlot
    exact ⟨_, EvalR.moveOwn hT⟩
  | fold hy hl hm _ _ =>
    obtain ⟨T, hT, _⟩ := hi.own_val hy hl hm.ownSlot
    exact ⟨_, EvalR.fold hT⟩
  | copyRoot hy hl hm =>
    obtain ⟨v, hv, _⟩ := hi.bor_val hy hl (by rw [hm]; rfl) (by rw [hm]; decide)
    exact ⟨_, EvalR.copy hv⟩
  | copyBor hy hl hm =>
    obtain ⟨v, hv, _⟩ := hi.bor_val hy hl (by rw [hm]; rfl) (by rw [hm]; decide)
    exact ⟨_, EvalR.copy hv⟩
  | lent hy hly hmy hz hlz hmz =>
    obtain ⟨v, hv, _⟩ := hi.bor_val hy hly (by rw [hmy]; rfl) (by rw [hmy]; decide)
    obtain ⟨w, hw, _⟩ := hi.bor_val hz hlz (by rw [hmz]; rfl) (by rw [hmz]; decide)
    exact ⟨_, EvalR.lent hv hw⟩
  | moveUp hy hl hm =>
    obtain ⟨T, hT, _⟩ := hi.own_val hy hl (by rw [hm]; rfl)
    exact ⟨_, EvalR.moveOwn hT⟩
  | copyUp hy hl hm =>
    obtain ⟨v, hv, _⟩ := hi.bor_val hy hl (by rw [hm]; rfl) (by rw [hm]; decide)
    exact ⟨_, EvalR.copy hv⟩
  | @borrow y E _ hy hl ht =>
    by_cases hos : E.mode.ownSlot = true
    · obtain ⟨T, hT, _⟩ := hi.own_val hy hl hos
      exact ⟨_, EvalR.borrowOwn hT⟩
    · obtain ⟨v, hv, _⟩ := hi.bor_val hy hl (by simpa using hos) (hi.noDyn _ _ hy)
      exact ⟨_, EvalR.borrowBor hv⟩
  | «at» hy hl ht hi' =>
    obtain ⟨c, d, es, hvec, _⟩ := hi.vec_node hy hl ht
    obtain ⟨n, hn⟩ := eval_exists hi hi'
    by_cases hlt : n < es.length
    · exact ⟨_, EvalR.at hlt hvec hn⟩
    · exact ⟨_, EvalR.atOOB hvec hn (by omega)⟩
  | @atIdx _ n _ _ hy hl ht _ =>
    obtain ⟨c, d, es, hvec, _⟩ := hi.vec_node hy hl ht
    by_cases hlt : n < es.length
    · exact ⟨_, EvalR.at hlt hvec Eval.lit⟩
    · exact ⟨_, EvalR.atOOB hvec Eval.lit (by omega)⟩
  | view hy hl ht _ =>
    obtain ⟨c, d, es, hvec, _⟩ := hi.vec_node hy hl ht
    exact ⟨_, EvalR.view hvec⟩
  | slit =>
    -- AGORA-980: a block's key is below `nid`, so `nid + 2` is free
    refine ⟨_, EvalR.slit (bs := _) ?_⟩
    cases hk : m.blk (m.nid + 2) with
    | none => rfl
    | some bl => have := hi.heap.bkey _ bl hk; omega
  | sat hy hl ht hi' =>
    obtain ⟨d, o, l, c, es, hs, hda, had, hlen, _⟩ := hi.slice_node hy hl ht
    obtain ⟨n, hn⟩ := eval_exists hi hi'
    by_cases hlt : n < l
    · exact ⟨_, EvalR.sat (by omega) hs hn hlt had hda⟩
    · exact ⟨_, EvalR.satOOB hs hn (by omega)⟩
  | @pop y E' t hy hl ht hcan _ =>
    have hm : E'.mode = .own := by
      rcases hcan with h | ⟨b, h, _⟩
      · exact h
      · exact absurd h (hi.noInout y E' b hy)
    obtain ⟨c, d, es, ⟨hac, had, hvec⟩, _⟩ := hi.vec_node hy hl ht
    rcases hvec with h | ⟨h, _⟩
    · rcases List.eq_nil_or_concat es with rfl | ⟨es', e, rfl⟩
      · exact ⟨_, EvalR.popEmpty h⟩
      · rw [List.concat_eq_append] at h; exact ⟨_, EvalR.pop h hac had⟩
    · obtain ⟨T, hT, _⟩ := hi.own_val hy hl (by rw [hm]; rfl)
      rw [hT] at h; cases h
  | @remove y ix E' t hy hl ht hcan _ _ hix =>
    have hm : E'.mode = .own := by
      rcases hcan with h | ⟨b, h, _⟩
      · exact h
      · exact absurd h (hi.noInout y E' b hy)
    obtain ⟨c, d, es, ⟨hac, had, hvec⟩, _⟩ := hi.vec_node hy hl ht
    obtain ⟨n, hn⟩ := eval_exists hi hix
    rcases hvec with h | ⟨h, _⟩
    · by_cases hlt : n < es.length
      · exact ⟨_, EvalR.remove hlt h hac had hn⟩
      · exact ⟨_, EvalR.removeOOB h hn (by omega)⟩
    · obtain ⟨T, hT, _⟩ := hi.own_val hy hl (by rw [hm]; rfl)
      rw [hT] at h; cases h
  | @splitOff y i E t hy hl ht hcan hyF hds hi_expr hof =>
    have hm : E.mode = .own := by
      rcases hcan with h | ⟨b, h, _⟩
      · exact h
      · exact absurd h (hi.noInout y E b hy)
    obtain ⟨c, d, es, ⟨hac, had, hvec⟩, _⟩ := hi.vec_node hy hl ht
    obtain ⟨n, hn⟩ := eval_exists hi hi_expr
    rcases hvec with h | ⟨h, _⟩
    · exact ⟨_, EvalR.splitOff h hac had hn⟩
    · obtain ⟨T, hT, _⟩ := hi.own_val hy hl (by rw [hm]; rfl)
      rw [hT] at h; cases h
  | @pair y z Ey Ez Γ1 Γ2 Dy Dz hy hly hpa1 hz hlz hpa2 _ =>
    obtain ⟨v, m1, htk1⟩ := takeVal_exists hi hy hly hpa1 rfl
    obtain ⟨post1, _⟩ := push_take hi hanch hy hly rfl (fun h => NoHeld.of_anchS hanchS (hV _ (by simp [Rhs.vars])) h) hpa1 htk1
    obtain ⟨w, m2, htk2⟩ := takeVal_exists post1.inv hz hlz hpa2 rfl
    exact ⟨_, EvalR.pair htk1 htk2⟩
  | fst hy hl ht =>
    obtain ⟨o, v, w, hv⟩ := pair_slot hi hy hl ht
    exact ⟨_, EvalR.fst hv⟩
  | snd hy hl ht =>
    obtain ⟨o, v, w, hv⟩ := pair_slot hi hy hl ht
    exact ⟨_, EvalR.snd hv⟩
  | field hy hl hp ht =>
    obtain ⟨o, T, x, hv, hx⟩ := field_slot hi hy hl hp ht
    exact ⟨_, EvalR.field hv hp hx⟩
  | inl hy hly hpa _ =>
    obtain ⟨v, m1, htk⟩ := takeVal_exists hi hy hly hpa rfl
    exact ⟨_, EvalR.inl htk⟩
  | inr hy hly hpa _ =>
    obtain ⟨v, m1, htk⟩ := takeVal_exists hi hy hly hpa rfl
    exact ⟨_, EvalR.inr htk⟩
  | pack hy hly hte hpa _ _ =>
    obtain ⟨v, m1, htk⟩ := takeVal_exists hi hy hly hpa hte
    exact ⟨_, EvalR.pack htk⟩
  | getl hy hl ht =>
    obtain ⟨_, v, hv | hv, _⟩ := sum_slot_undtor hi hy hl ht
    · exact ⟨_, EvalR.getl hv⟩
    · exact ⟨_, EvalR.getlP hv⟩
  | getr hy hl ht =>
    obtain ⟨_, v, hv | hv, _⟩ := sum_slot_undtor hi hy hl ht
    · exact ⟨_, EvalR.getrP hv⟩
    · exact ⟨_, EvalR.getr hv⟩
  | takel hy hl hm ht _ _ =>
    obtain ⟨o, v, hv | hv, ho⟩ := sum_slot_undtor hi hy hl (take_undtor ht) <;>
      rw [ho (by rw [hm]; decide), hm] at hv
    · exact ⟨_, EvalR.takel hv⟩
    · exact ⟨_, EvalR.takelP hv⟩
  | taker hy hl hm ht _ _ =>
    obtain ⟨o, v, hv | hv, ho⟩ := sum_slot_undtor hi hy hl (take_undtor ht) <;>
      rw [ho (by rw [hm]; decide), hm] at hv
    · exact ⟨_, EvalR.takerP hv⟩
    · exact ⟨_, EvalR.taker hv⟩
  | arcNew hy hly hty _ _ _ _ hpa =>
    obtain ⟨v, m1, htk⟩ := takeVal_exists hi hy hly hpa hty
    -- the key `nid` is fresh: every block's key is below it
    have hfr : m1.blk m1.nid = none := by
      have hb := TakeVal.blk htk
      have hn : m1.nid = m.nid := by cases htk <;> rfl
      rw [hb, hn]
      cases h : m.blk m.nid with
      | none => rfl
      | some bl => exact absurd (hi.heap.bkey _ bl h) (Nat.lt_irrefl _)
    exact ⟨_, EvalR.arcNew htk hfr⟩
  | @arcNewS _ y _ hy hly _ hym =>
    obtain ⟨v, hv, _⟩ := hi.own_val hy hly (by rw [hym]; rfl)
    have htk := TakeVal.own hv
    have hfr : (m.set y ⟨true, none⟩).blk (m.set y ⟨true, none⟩).nid = none := by
      show m.blk m.nid = none
      cases h : m.blk m.nid with
      | none => rfl
      | some bl => exact absurd (hi.heap.bkey _ bl h) (Nat.lt_irrefl _)
    exact ⟨_, EvalR.arcNew htk hfr⟩
  | lockNew hy hly hty _ _ _ hpa =>
    obtain ⟨v, m1, htk⟩ := takeVal_exists hi hy hly hpa hty
    -- the key `nid` is fresh: every block's key is below it
    have hfr : m1.blk m1.nid = none := by
      have hb := TakeVal.blk htk
      have hn : m1.nid = m.nid := by cases htk <;> rfl
      rw [hb, hn]
      cases h : m.blk m.nid with
      | none => rfl
      | some bl => exact absurd (hi.heap.bkey _ bl h) (Nat.lt_irrefl _)
    by_cases hck : SendCheck m1.blk [v] m1.st
    · exact ⟨_, EvalR.lockNew htk hfr hck⟩
    · exact ⟨_, EvalR.lockNewFail htk hck⟩
  | arcClone ha hl hty =>
    obtain ⟨o, k, p, hv⟩ := hi.arc_slot ha hl hty
    exact ⟨_, EvalR.arcClone hv⟩
  | dup hy hl hty hm =>
    obtain ⟨T, hT, hw, _⟩ := hi.own_val hy hl (by rw [hm]; rfl)
    rw [hty] at hw
    cases hw with
    | pkg _ _ => exact ⟨_, EvalR.dup hT⟩
  | lockClone ha hl hty =>
    obtain ⟨o, k, hv⟩ := hi.lk_slot ha hl hty
    exact ⟨_, EvalR.lockClone hv⟩
  | cellNew hy hly hty _ _ _ hpa =>
    obtain ⟨v, m1, htk⟩ := takeVal_exists hi hy hly hpa hty
    -- the key `nid` is fresh: every block's key is below it
    have hfr : m1.blk m1.nid = none := by
      have hb := TakeVal.blk htk
      have hn : m1.nid = m.nid := by cases htk <;> rfl
      rw [hb, hn]
      cases h : m.blk m.nid with
      | none => rfl
      | some bl => exact absurd (hi.heap.bkey _ bl h) (Nat.lt_irrefl _)
    by_cases hck : SendCheck m1.blk [v] m1.st
    · exact ⟨_, EvalR.cellNew htk hfr hck⟩
    · exact ⟨_, EvalR.cellNewFail htk hck⟩
  | cellClone ha hl hty =>
    obtain ⟨o, k, hv⟩ := hi.cell_slot ha hl hty
    exact ⟨_, EvalR.cellClone hv (hi.cell_owned ha hl hv (Sub.refl _))⟩
  | @glob g t _ _ =>
    -- A3.6: the global's share, or a panic if the store holds none of that type
    by_cases h : ∃ v, m.gl g = some v ∧ GlobFits m.blk t v
    · obtain ⟨v, hv, hf⟩ := h
      exact ⟨_, EvalR.glob hv hf⟩
    · exact ⟨_, EvalR.globP h⟩
  | rwRead ha hl hty =>
    -- A3.3: a new view of the payload, unless a writer has it checked out
    obtain ⟨o, k, hv⟩ := hi.lk_slot ha hl hty
    obtain ⟨ob, hk⟩ := hi.lk_val ha hl hty hv
    have hfr : m.blk m.nid = none := by
      cases h : m.blk m.nid with
      | none => rfl
      | some bl => exact absurd (hi.heap.bkey _ bl h) (Nat.lt_irrefl _)
    cases ob with
    | none => exact absurd ⟨o, k, _, hv, hk⟩ hnb
    | some p => exact ⟨_, EvalR.rwRead hv hk hfr⟩
  | rwTryRead ha hl hty =>
    -- A3.3: a new view and its guard, or `none` where `rw_read` would wait
    obtain ⟨o, k, hv⟩ := hi.lk_slot ha hl hty
    obtain ⟨ob, hk⟩ := hi.lk_val ha hl hty hv
    have hfr : m.blk m.nid = none := by
      cases h : m.blk m.nid with
      | none => rfl
      | some bl => exact absurd (hi.heap.bkey _ bl h) (Nat.lt_irrefl _)
    cases ob with
    | none => exact ⟨_, EvalR.rwTryReadNone hv hk⟩
    | some p => exact ⟨_, EvalR.rwTryRead hv hk hfr⟩
  | rwTryWrite ha hl hty =>
    -- A3.3: `some` where a write's check-out would not wait, `none` where it would
    obtain ⟨o, k, hv⟩ := hi.lk_slot ha hl hty
    obtain ⟨ob, hk⟩ := hi.lk_val ha hl hty hv
    by_cases hnv : HasView m.blk k
    · exact ⟨_, EvalR.rwTryWriteNone hv (.inr hnv)⟩
    cases ob with
    | none => exact ⟨_, EvalR.rwTryWriteNone hv (.inl ⟨_, hk⟩)⟩
    | some p => exact ⟨_, EvalR.rwTryWrite hv hk hnv⟩
  | atomic ha hl hty he1 he2 =>
    -- A3.4: the word is there unless a `withLock` has it checked out
    obtain ⟨o, k, hv⟩ := hi.lk_slot ha hl hty
    obtain ⟨ob, hk⟩ := hi.lk_val ha hl hty hv
    have hnv : ¬ HasView m.blk k := fun h => hnb ⟨o, k, hv, Or.inr h⟩
    cases ob with
    | none => exact absurd ⟨o, k, hv, Or.inl hk⟩ hnb
    | some p =>
      obtain ⟨_, _, hpay, _⟩ := hi.blocks k _ hk
      obtain ⟨hw, _⟩ := hpay p rfl
      cases hw with
      | int =>
        obtain ⟨n1, h1⟩ := eval_exists hi he1
        obtain ⟨n2, h2⟩ := eval_exists hi he2
        exact ⟨_, EvalR.atomic (w := 0) hv hk h1 h2 hnv⟩
  | chanSend ha hl hty0 hy hly htyy hpa =>
    -- A3.4: into the queue, or (closed) dropped, unless the channel's payload
    -- is checked out
    obtain ⟨t, hty, ht⟩ := hty0
    obtain ⟨o, k, hv⟩ := hi.lk_slot ha hl hty
    obtain ⟨ob, hk⟩ := hi.lk_val ha hl hty hv
    have hnv : ¬ HasView m.blk k := fun h => hnb ⟨o, k, .int, hv, Or.inr h⟩
    cases ob with
    | none => exact absurd ⟨o, k, _, hv, Or.inl hk⟩ hnb
    | some p =>
      obtain ⟨_, _, hpay, _⟩ := hi.blocks k _ hk
      obtain ⟨hw0, _⟩ := hpay p rfl
      have hw := hw0.undtor; rw [ht] at hw
      obtain ⟨_, _, hall⟩ := hi.heap.blk k _ hk
      obtain ⟨v, m1, htk⟩ := takeVal_exists hi hy hly hpa htyy
      have hb1 : m1.blk = m.blk := by cases htk <;> rfl
      have ha1 : m1.alloc = m.alloc := by cases htk <;> rfl
      have hfr : m1.blk m1.nid = none := by
        have hn : m1.nid = m.nid := by cases htk <;> rfl
        rw [hb1, hn]
        cases h : m.blk m.nid with
        | none => rfl
        | some bl => exact absurd (hi.heap.bkey _ bl h) (Nat.lt_irrefl _)
      -- A3.5's second cut: the crossing check first
      by_cases hck : SendCheck m1.blk [v] m1.st
      case neg => exact ⟨_, EvalR.chanSendFail htk hck⟩
      cases hw with
      | pair hq hf =>
        cases hq with
        | @node _ c d es _ =>
          cases hf with
          | @int f =>
            cases f with
            | zero =>
              exact ⟨_, EvalR.chanSend hv htk (by rw [hb1]; exact hk)
                (by rw [ha1]; exact (hall c (by simp [Blk.tree])).1)
                (by rw [ha1]; exact (hall d (by simp [Blk.tree])).1) (by rw [hb1]; exact hnv) hck⟩
            | succ f =>
              exact ⟨_, EvalR.chanSendClosed hv htk (by rw [hb1]; exact hk) ht hfr hck⟩
  | @chanRecv w a E s ha hl hty0 =>
    -- A3.4: the queue's head, or none, unless the channel's payload is
    -- checked out or (`chan_recv`) its queue is empty and open
    obtain ⟨t, hty, ht⟩ := hty0
    obtain ⟨o, k, hv⟩ := hi.lk_slot ha hl hty
    obtain ⟨ob, hk⟩ := hi.lk_val ha hl hty hv
    have hnv : ¬ HasView m.blk k := fun h => hnb ⟨o, k, .int, hv, Or.inr (Or.inr h)⟩
    cases ob with
    | none => exact absurd ⟨o, k, _, hv, Or.inl hk⟩ hnb
    | some p =>
      obtain ⟨_, _, hpay, _⟩ := hi.blocks k _ hk
      obtain ⟨hw0, _⟩ := hpay p rfl
      have hw := hw0.undtor; rw [ht] at hw
      obtain ⟨_, _, hall⟩ := hi.heap.blk k _ hk
      cases hw with
      | pair hq hf =>
        cases hq with
        | @node _ c d es _ =>
          cases hf with
          | @int f =>
            have hc : m.alloc c = true := (hall c (by simp [Blk.tree])).1
            cases es with
            | cons v es =>
              have hd : m.alloc d = true := (hall d (by simp [Blk.tree])).1
              by_cases hck : RecvCheck v es
              · exact ⟨_, EvalR.chanRecv hv hk hc hd hnv hck⟩
              · exact ⟨_, EvalR.chanRecvFail hv hk hck⟩
            | nil =>
              by_cases hb : w = true ∧ f = 0
              · obtain ⟨rfl, rfl⟩ := hb
                exact absurd ⟨o, k, _, hv, Or.inr (Or.inl ⟨rfl, _, _, _, hk⟩)⟩ hnb
              · exact ⟨_, EvalR.chanRecvNone hv hk hc (by cases w <;> simp_all)⟩
  | chanClose ha hl hty0 =>
    obtain ⟨t, hty, ht⟩ := hty0
    obtain ⟨o, k, hv⟩ := hi.lk_slot ha hl hty
    obtain ⟨ob, hk⟩ := hi.lk_val ha hl hty hv
    have hnv : ¬ HasView m.blk k := fun h => hnb ⟨o, k, .int, hv, Or.inr h⟩
    cases ob with
    | none => exact absurd ⟨o, k, _, hv, Or.inl hk⟩ hnb
    | some p =>
      obtain ⟨_, _, hpay, _⟩ := hi.blocks k _ hk
      obtain ⟨hw0, _⟩ := hpay p rfl
      have hw := hw0.undtor; rw [ht] at hw
      cases hw with
      | pair _ hf =>
        cases hf with
        | int => exact ⟨_, EvalR.chanClose hv hk hnv⟩
  | lockTake ha hl hty =>
    -- A3.2's second cut: the payload, unless it is out or read
    obtain ⟨o, k, hv⟩ := hi.lk_slot ha hl hty
    obtain ⟨ob, hk⟩ := hi.lk_val ha hl hty hv
    have hnv : ¬ HasView m.blk k := fun h => hnb ⟨o, k, .int, hv, Or.inr h⟩
    cases ob with
    | none => exact absurd ⟨o, k, _, hv, Or.inl hk⟩ hnb
    | some p => exact ⟨_, EvalR.lockTake hv hk hnv⟩
  | lockRestore ha hl hty hy hly htyy hpa =>
    -- ... a restore puts the value back, or panics: it never waits
    obtain ⟨o, k, hv⟩ := hi.lk_slot ha hl hty
    obtain ⟨ob, hk⟩ := hi.lk_val ha hl hty hv
    cases ob with
    | none =>
      -- Agora #810: a block a `withLock` checked out is not restored: a panic
      cases htk0 : m.taken k with
      | false => exact ⟨_, EvalR.lockRestoreHeld hv hk htk0⟩
      | true =>
        obtain ⟨v, m1, htk⟩ := takeVal_exists hi hy hly hpa htyy
        have hb1 : m1.blk = m.blk := by cases htk <;> rfl
        have ht1 : m1.taken = m.taken := by cases htk <;> rfl
        by_cases hck : SendCheck m1.blk [v] m1.st
        · exact ⟨_, EvalR.lockRestore hv htk (by rw [hb1]; exact hk) (by rw [ht1]; exact htk0) hck⟩
        · exact ⟨_, EvalR.lockRestoreFail htk hck⟩
    | some p => exact ⟨_, EvalR.lockRestoreP hv hk⟩
  | arcGet ha hl hty _ _ =>
    obtain ⟨o, k, p, hv⟩ := hi.lends_slot ha hl hty
    obtain ⟨bl, hbl, _⟩ := (hi.lends_val ha hl hty hv).1
    exact ⟨_, EvalR.arcGet hv hbl⟩

/-- Well-formed elements whose addresses are distinct and live can be freed. -/
theorem freesL_exists {τ : Ty} : ∀ {l : List Val}, (∀ e ∈ l, WFv τ e) → ∀ a : Nat → Bool,
    (idsL l).Nodup → (∀ i ∈ idsL l, a i = true) → ∃ a', FreesL a l a'
  | [], _, a, _, _ => ⟨a, FreesL.nil⟩
  | e :: l, hw, a, hnd, ha => by
    simp only [idsL_cons, List.nodup_append] at hnd
    obtain ⟨a1, h1⟩ := frees_exists (hw e (by simp)) a hnd.1 (fun i hi => ha i (by simp [hi]))
    obtain ⟨a2, h2⟩ := freesL_exists (fun x hx => hw x (by simp [hx])) a1 hnd.2.1 (by
      intro i hi
      have hne : i ∉ e.ids := fun h => hnd.2.2 i h i hi rfl
      rw [h1.other hne]; exact ha i (by simp [hi]))
    exact ⟨a2, FreesL.cons h1 h2⟩

/-- Agora #295: a change through a borrow finds the node in its owner's tree
    (`MInv.thru_owner`), and steps. -/
theorem progress_editB {P : Prog} {m : Mem} {Γ Γ1 : Ctx} {F : List Var} (hi : MInv m Γ)
    {V : List Var} (hanchS : RootbAnchS Γ F V) {x : Var} {op : Edit}
    (hV : ∀ y, op.stored = some y → y ∈ V) {Ex Ex1 : Entry} {t : Ty} {D : List Dep}
    (hx : Γ x = some Ex) (hmx : Ex.mode = .bor) (hl : Ex.live = true) (hty : Ex.ty = .vec t)
    (harg : EditArg Γ F op t D Γ1) (hyx : ∀ y, op.stored = some y → y ≠ x) (hx1 : Γ1 x = some Ex1)
    (hl1 : Ex1.live = true) (hthru : ThruOK Γ1 F op Ex.ty Ex1.path) {b : Bool} :
    ∃ r, Step P m (.edit b x op) r := by
  have hanch : RootbAnch Γ F := hanchS.toH
  have hE1 : Ex1 = Ex := harg.at_ne hyx hx hx1 hl1
  rw [hE1] at hx1 hthru
  have hro : ∀ d ∈ memDeps Ex.path, ∃ Er, Γ1 d.root = some Er ∧ Er.mode.ownSlot = true :=
    fun d hd => by
      obtain ⟨_, _, Er, hEr, _, hcan, _⟩ := hthru d hd
      exact ⟨Er, hEr, hcan.ownSlot⟩
  cases harg with
  | push hy hly htyy hpa =>
    obtain ⟨v, m1, htk⟩ := takeVal_exists hi hy hly hpa htyy
    obtain ⟨post, _⟩ := push_take hi hanch hy hly htyy (fun h => NoHeld.of_anchS hanchS (hV _ rfl) h) hpa htk
    obtain ⟨_, _, _, _, c, d, es, _, _, _, _, _, _, hno, _⟩ := post.inv.thru_owner hx1 hmx hl hty hro hthru.noShare
    obtain ⟨T', hr⟩ := Repl.exists hno.sub (.node t c d (es ++ [v]))
    exact ⟨_, Step.editPush htk hno hr⟩
  | trunc hie =>
    obtain ⟨n, hev⟩ := eval_exists hi hie
    obtain ⟨dep, _, T, _, c, d, es, _, hT, _, _, _, hw, hno, _⟩ := hi.thru_owner hx1 hmx hl hty hro hthru.noShare
    have hsub := hno.sub
    have hndT : (Val.node t c d es).ids.Nodup := hsub.nodup (hi.heap.nodup _ _ hT)
    have hnd : (idsL (es.drop n)).Nodup := by
      simp only [ids_node, List.nodup_cons] at hndT
      have h2 := hndT.2.2
      rw [← List.take_append_drop n es, idsL_append] at h2
      exact (List.nodup_append.mp h2).2.1
    have hal : ∀ i ∈ idsL (es.drop n), m.alloc i = true := fun i hi' =>
      (hi.heap.alloc _ _ hT i (hsub.ids i (ids_drop_sub hi'))).1
    have hwe : ∀ e ∈ es.drop n, WFv t e := by
      cases hw with
      | node hes => exact fun e he => hes e (List.mem_of_mem_drop he)
    obtain ⟨a', hfr⟩ := freesL_exists hwe m.alloc hnd hal
    obtain ⟨T', hr⟩ := Repl.exists hsub (.node t c d (es.take n))
    exact ⟨_, Step.editTrunc hev hno hfr hr⟩
  | set hie hy hly htyy hpa =>
    obtain ⟨n, hev⟩ := eval_exists hi hie
    obtain ⟨v, m1, htk⟩ := takeVal_exists hi hy hly hpa htyy
    obtain ⟨post, hp⟩ := push_take hi hanch hy hly htyy (fun h => NoHeld.of_anchS hanchS (hV _ rfl) h) hpa htk
    obtain ⟨_, _, T, _, c, d, es, _, hT, _, _, _, hw, hno, _⟩ := post.inv.thru_owner hx1 hmx hl hty hro hthru.noShare
    by_cases hn : n < es.length
    · -- the old element is freed
      have hsn : Sub es[n] T := (Sub.child (List.getElem_mem hn) (Sub.refl _)).trans hno.sub
      have hwe : WFv t es[n] := by
        cases hw with
        | node hes => exact hes _ (List.getElem_mem hn)
      obtain ⟨a', hfr⟩ := frees_exists hwe m1.alloc (hsn.nodup (post.inv.heap.nodup _ _ hT))
        (fun i hi' => (post.inv.heap.alloc _ _ hT i (hsn.ids i hi')).1)
      obtain ⟨T', hr⟩ := Repl.exists hno.sub (.node t c d (es.set n v))
      exact ⟨_, Step.editSet hn hev htk hno hfr hr⟩
    · -- out of range: the value is freed
      obtain ⟨a', hfr⟩ := frees_exists hp.wf m1.alloc hp.nd (fun i hi' => (hp.al i hi').1)
      exact ⟨_, Step.editSetOOB hev htk hno (by omega) hfr⟩

/-- Agora #871: no exit is about to leave a statement typed under no exit. -/
theorem exitAt_none {P : Prog} (hsk : SrcCase P) {Γ : Ctx} {F : List Var} {s : Stmt} {Δ : Ctx} {m : Mem}
    (ht : StmtT P .none Γ F s Δ) {n : Nat} {e : Stmt} (he : ExitAt s n e) (hi : Inv m Γ F s) : False := by
  obtain ⟨_, _, h2, -⟩ := ExitAt.typed hsk ht he hi.wf hi.names hi.toMInv.fresh hi.noSelf.noSelfDep hi.anch
    (fun _ E h => ⟨E, h, rfl⟩) (fun v hv => hv) .none
  exact Exits.none_up h2

/-- AGORA-889: `takeB` steps: the node `x` names is found as for `editB`; in
    range, the element moves out, and out of range it panics (for an element
    type that holds views or not, AGORA-897). -/
theorem progress_takeB {P : Prog} {m : Mem} {Γ : Ctx} {F : List Var} (hi : MInv m Γ) {x y : Var}
    {i : Expr} {k : Stmt} {Ex : Entry} {t : Ty} (hy : Γ y = none) (hx : Γ x = some Ex)
    (hmx : Ex.mode = .bor) (hl : Ex.live = true) (hty : Ex.ty = .vec t) (hie : ExprT Γ i)
    (hthru : ThruOK Γ F (.trunc i) Ex.ty Ex.path) :
    ∃ r, Step P m (.takeB x i y k) r := by
  have hmy : m.st y = none := by
    have := hi.dom y; rw [hy] at this; cases h : m.st y <;> simp_all
  have hro : ∀ d ∈ memDeps Ex.path, ∃ Er, Γ d.root = some Er ∧ Er.mode.ownSlot = true :=
    fun d hd => by
      obtain ⟨_, _, Er, hEr, _, hcan, _⟩ := hthru d hd
      exact ⟨Er, hEr, hcan.ownSlot⟩
  obtain ⟨n, hev⟩ := eval_exists hi hie
  obtain ⟨_, _, T, _, c, d, es, _, _, _, _, _, _, hno, _⟩ := hi.thru_owner hx hmx hl hty hro hthru.noShare
  by_cases hn : n < es.length
  · obtain ⟨T', hr⟩ := Repl.exists hno.sub (.node t c d (es.eraseIdx n))
    exact ⟨_, Step.takeB hn hev hno hmy hr⟩
  · exact ⟨_, Step.takeBOOB hev hno (by omega)⟩

/-- A binding the context does not have holds no slot. -/
theorem MInv.st_none {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {x : Var} (hx : Γ x = none) : m.st x = none := by
  have := hi.dom x; rw [hx] at this; cases h : m.st x <;> simp_all

/-- Progress for every statement but a call, given the call case: it has
    finished, waits, is about to take an exit (Agora #871: inside a block,
    which takes it), or steps. -/
theorem progress {P : Prog} (hsk : SrcCase P)
    (hcall : ∀ {Γ : Ctx} {F : List Var} {x : Var} {f : Nat} {args : List Var} {k : Stmt}
      {E : Entry} {Γ1 : Ctx} {m : Mem}, Γ x = none → CallT P Γ F f args E Γ1 → MInv m Γ →
      ∃ r, Step P m (.letcall x f args k) r)
    (hclo : ∀ {Γ Γ1 : Ctx} {F : List Var} {x c : Var} {j : Nat} {zs : List Var} {k : Stmt}
      {Ec E : Entry} {ms : List Nat} {q : Cross} {σ : Nat} {sig : Fn} {m : Mem},
      Γ x = none → x ∉ F → Γ c = some Ec → Ec.ty.undtor = .fn ms q → ms[j]? = some σ → P[σ]? = some sig →
      sig.params.head? = some (.inp, Ec.ty) → CallT P Γ F σ (c :: zs) E Γ1 →
      (∀ z ∈ zs, ∀ d ∈ Ec.vdeps, d.kind.bound ≠ .none → d.root ≠ z) →
      MemCodes P m → Inv m Γ F (.callc x c j σ zs k) → ∃ r, Step P m (.callc x c j σ zs k) r)
    (hhand : ∀ {Γ Γ1 : Ctx} {F : List Var} {x c : Var} {j : Nat} {zs : List Var} {k : Stmt} {Ec E : Entry}
      {ms : List Nat} {q : Cross} {σ : Nat} {sig : Fn} {b : Eff} {m : Mem},
      Γ x = none → Γ c = some Ec → Ec.ty.undtor = .fn ms q → canDo Ec.mode .replace → ms[j]? = some σ →
      P[σ]? = some sig →
      ((∃ ps, sig.params = (.inout b, .fn ms q) :: ps ∧ Ec.ty = .fn ms q ∧ Cross.send.Le q ∧
          ∀ z ∈ zs, ∀ d ∈ (argE Γ z).vdeps, (Γ d.root).isSome) ∨
      (sig.params = [(.sink, Ec.ty)] ∧ zs = [] ∧ Ec.vdeps = [] ∧ Ec.mode = .own ∧ Ec.live = true ∧
        q.drops = true ∧ sig.resOwn = false)) → CallT P (kill .replace false c Γ) F σ (c :: zs) E Γ1 →
      MemCodes P m → Inv m Γ F (.callcE x c j zs k) → ∃ r, Step P m (.callcE x c j zs k) r)
    {Γ : Ctx} {F : List Var} {s : Stmt} {Δ : Ctx} (ht : StmtT P ξ Γ F s Δ) :
    ∀ {m : Mem}, MemCodes P m → Inv m Γ F s → s = .skip ∨ Blocked m s ∨ (∃ n e, ExitAt s n e) ∨ ∃ r, Step P m s r := by
  induction ht with
  | skip => exact fun _ _ => Or.inl rfl
  | exit _ _ _ _ _ _ _ => exact fun _ _ => Or.inr (Or.inr (Or.inl ⟨_, _, ExitAt.exit⟩))
  | loop _ _ _ _ _ _ _ _ _ => exact fun _ _ => Or.inr <| Or.inr <| Or.inr ⟨_, Step.loop⟩
  | @block _ Γ Δ F k _ ih =>
    intro m hcd hi
    have hik : Inv m Γ F k := hi.respine rfl (fun v hv => hv) hi.catchOK hi.pinIn hi.dtorIn
    rcases ih hcd hik with rfl | hbl | ⟨n, e, hex⟩ | ⟨r, hr⟩
    · exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.blockSkip⟩
    · exact Or.inr (Or.inl hbl)
    · cases n with
      | zero => exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.blockExit hex⟩
      | succ n => exact Or.inr (Or.inr (Or.inl ⟨n, e, ExitAt.block hex⟩))
    · cases r with
      | ok m' k' => exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.blockIn hr⟩
      | panic => exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.blockP hr⟩
  | @give _ Γ Δ1 Δ F w x n k _ _ _ _ ih _ =>
    -- AGORA-1058: an element's frame: at its body's end the give-back runs
    intro m hcd hi
    have hik : Inv m Γ F k := hi.respine rfl (fun v hv => by simp [Stmt.vars, hv]) hi.catchOK hi.pinIn hi.dtorIn
    rcases ih hcd hik with rfl | hbl | ⟨n', e, hex⟩ | ⟨r, hr⟩
    · exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.giveSkip⟩
    · exact Or.inr (Or.inl hbl)
    · exact Or.inr (Or.inr (Or.inl ⟨n', _, ExitAt.give hex⟩))
    · cases r with
      | ok m' k' => exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.giveIn hr⟩
      | panic => exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.giveP hr⟩
  | sub hw _ _ ih => exact fun hcd hi => ih hcd (hi.weaker hw)
  | seq _ _ _ iha _ =>
    intro m hcd hi
    rcases iha hcd hi.seqIn with rfl | hbl | ⟨n, e, hex⟩ | ⟨r, hr⟩
    · exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.seqSkip⟩
    · exact Or.inr (Or.inl hbl)
    · exact Or.inr (Or.inr (Or.inl ⟨n, e, ExitAt.seq hex⟩))
    · cases r with
      | ok m' a' => exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.seqL hr⟩
      | panic => exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.seqP hr⟩
  | @letv _ Γ Γ1 Δ F x r k E _ hx _ hr _ _ _ =>
    intro m hcd hi
    have hmx : m.st x = none := by
      have := hi.dom x; rw [hx] at this; cases h : m.st x <;> simp_all
    by_cases hrb : RBlocked m r
    · exact Or.inr (Or.inl hrb)
    obtain ⟨res, hres⟩ := evalR_exists hi.toMInv (hi.leafAnchS rfl) (fun y hy => by simp [Stmt.killVars, hy]) hr hrb
    cases res with
    | ok v o m1 => exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.letv hmx hres⟩
    | panic => exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.letvP hres⟩
  | @letu _ Γ Δ F x t k _ hx _ _ _ _ _ _ =>
    exact fun _ hi => Or.inr <| Or.inr <| Or.inr ⟨_, Step.letvU (hi.toMInv.st_none hx)⟩
  | @letk _ Γ Δ F x y z k Ey Ez H zs sw _ hx _ hy hys hzz hzl hzk hH hsw _ _ _ =>
    intro m hcd hi
    obtain ⟨_, hr, _⟩ := RhsT.keepPair (F := F) hy hys.d hzz hzl hzk hH hsw
    have hmx : m.st x = none := by
      have h1 := hi.dom x; rw [hx] at h1; exact Option.isSome_eq_false_iff.mp h1.symm |> fun h => by simpa using h
    by_cases hrb : RBlocked m (Rhs.kpair sw y z)
    · exact Or.inr (Or.inl hrb)
    obtain ⟨res, hres⟩ := evalR_exists hi.toMInv (hi.leafAnchS rfl) (fun y hy => by simp [Stmt.killVars, hy]) hr hrb
    cases res with
    | ok v o m1 => exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.letv hmx hres⟩
    | panic => exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.letvP hres⟩
  | @letki _ Γ Δ F x y k Ey a b _ hx _ hy hys ha had haf _ _ _ _ =>
    intro m hcd hi
    obtain ⟨_, hr, _⟩ := RhsT.keepInj (F := F) (b := b) hy hys ha had haf
    have hmx : m.st x = none := by
      have h1 := hi.dom x; rw [hx] at h1; exact Option.isSome_eq_false_iff.mp h1.symm |> fun h => by simpa using h
    by_cases hrb : RBlocked m (Rhs.kinj b y a)
    · exact Or.inr (Or.inl hrb)
    obtain ⟨res, hres⟩ := evalR_exists hi.toMInv (hi.leafAnchS rfl) (fun y hy => by simp [Stmt.killVars, hy]) hr hrb
    cases res with
    | ok v o m1 => exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.letv hmx hres⟩
    | panic => exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.letvP hres⟩
  | @letks _ Γ Δ F x y z k Ey Ez u sw _ hx _ hy hys hzz hzl hzv _ _ _ =>
    intro m hcd hi
    have hmx : m.st x = none := by
      have h1 := hi.dom x; rw [hx] at h1; exact Option.isSome_eq_false_iff.mp h1.symm |> fun h => by simpa using h
    obtain ⟨v, m1, hres⟩ := MInv.kpairSelf_eval sw hi.toMInv hy hys hzz hzl hzv
    exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.letv hmx hres⟩
  | @letak _ Γ Δ F x y k Ey t _ hx _ hy hys hty hpl hnc hng _ _ _ =>
    intro m hcd hi
    obtain ⟨_, hr, _⟩ := RhsT.keepArc (F := F) hy hys hty hpl hnc hng
    have hmx : m.st x = none := by
      have h1 := hi.dom x; rw [hx] at h1; exact Option.isSome_eq_false_iff.mp h1.symm |> fun h => by simpa using h
    by_cases hrb : RBlocked m (Rhs.arcNew t y)
    · exact Or.inr (Or.inl hrb)
    obtain ⟨res, hres⟩ := evalR_exists hi.toMInv (hi.leafAnchS rfl) (fun y hy => by simp [Stmt.killVars, hy]) hr hrb
    cases res with
    | ok v o m1 => exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.letv hmx hres⟩
    | panic => exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.letvP hres⟩
  | @letdk _ Γ Δ F x y z f k Ey Ez H zs Hz sw _ hx _ hy hys hzz hzl hzk hH hsw _ hup _ _ _ _ _ =>
    intro m hcd hi
    obtain ⟨_, hr, _⟩ := RhsT.keepPair (F := F) hy hys hzz hzl hzk (hH.ofUp hup) hsw
    have hmx : m.st x = none := by
      have h1 := hi.dom x; rw [hx] at h1; exact Option.isSome_eq_false_iff.mp h1.symm |> fun h => by simpa using h
    by_cases hrb : RBlocked m (Rhs.kpair sw y z)
    · exact Or.inr (Or.inl hrb)
    obtain ⟨res, hres⟩ := evalR_exists hi.toMInv (hi.leafAnchS rfl) (fun y hy => by simp [Stmt.killVars, hy]) hr hrb
    cases res with
    | ok v o m1 => exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.letd hmx hres⟩
    | panic => exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.letdP hres⟩
  | @letcall _ Γ Γ1 Δ F x f args k E _ hx _ hc _ _ _ _ _ =>
    intro m hcd hi
    obtain ⟨_, _, _, hc, _⟩ := hc
    exact Or.inr <| Or.inr <| Or.inr (hcall (k := k) hx hc hi.toMInv)
  | @letcallk _ Γ Γ1 Δ F x f args k E _ _ _ _ hx _ hc _ _ _ _ _ =>
    intro m hcd hi
    exact Or.inr <| Or.inr <| Or.inr (hcall (k := k) hx hc hi.toMInv)
  | @scope _ Γ Δ1 F x k hxE _ _ _ ih =>
    intro m hcd hi
    obtain ⟨Ex, hx, hnrb⟩ := hxE
    have hi0 : Inv m Γ F k := hi.scopeIn hx hnrb
    rcases ih hcd hi0 with rfl | hbl | ⟨n, e, hex⟩ | ⟨r, hr⟩
    · obtain ⟨sl, a', hsl, hd⟩ := dropSlot_exists hi.toMInv hx
      exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.scopeSkip hsl hd⟩
    · exact Or.inr (Or.inl hbl)
    · exact Or.inr (Or.inr (Or.inl ⟨n, _, ExitAt.scope hex⟩))
    · cases r with
      | ok m' k' => exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.scopeIn hr⟩
      | panic m1 =>
        obtain ⟨hout, _, hh1, _⟩ := panic_unwind hr hi.heap hi.cover hi0.spineNd
        have hxs : x ∉ k.spine := by
          have := hi.spineNd; simp only [Stmt.spine, List.nodup_cons] at this; exact this.1
        obtain ⟨sl, hsl, _, hso, hown, _⟩ := hi.slotS x Ex hx (hi.noDyn x Ex hx)
        have hsl1 : m1.st x = some sl := by rw [hout x hxs]; exact hsl
        obtain ⟨a', hd⟩ : ∃ a', DropSlot m1.alloc sl a' := by
          obtain ⟨o, val⟩ := sl
          cases o with
          | false => exact ⟨_, DropSlot.borrowed⟩
          | true =>
            cases val with
            | none => exact ⟨_, DropSlot.moved⟩
            | some t =>
              obtain ⟨_, hwf, _⟩ := hown (by simp at hso; exact hso)
              obtain ⟨a', ha⟩ := frees_owned hh1 hsl1 (hwf t rfl)
              exact ⟨a', DropSlot.owned ha⟩
        exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.scopeP hr hsl1 hd⟩
  | @withLock _ Γ Δ F a x k Ea t _ hx _ ha hla hta _ _ _ _ _ _ =>
    intro m hcd hi
    have hmx : m.st x = none := by
      have := hi.dom x; rw [hx] at this; cases h : m.st x <;> simp_all
    obtain ⟨kk, hv⟩ := hi.lockOf_slot ha hla hta
    obtain ⟨ob, hk⟩ := hi.lockOf_val ha hla hta hv
    -- A3.3: a writer also waits while a view of the block lives
    by_cases hnv : HasView m.blk kk
    · exact Or.inr (Or.inl ⟨kk, t, hv, Or.inr hnv⟩)
    cases ob with
    | none => exact Or.inr (Or.inl ⟨kk, t, hv, Or.inl hk⟩)
    | some w => exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.withLock hv hk hmx hnv⟩
  | @scopeL _ Γ Δ1 F kk t x k hxE _ hsB _ _ _ _ _ _ ih =>
    intro m hcd hi
    obtain ⟨Ex, hx, hnrb, _⟩ := hxE
    have hi0 : Inv m Γ F k := hi.scopeLIn hx hnrb
    rcases ih hcd hi0 with rfl | hbl | ⟨n, e, hex⟩ | ⟨r, hr⟩
    · obtain ⟨sl, a', hsl, hd⟩ := dropSlot_exists hi.toMInv hx
      -- the payload goes back into its block, or `x`'s slot is dropped
      -- A3.5's second cut: unless it fails the crossing check, which panics
      by_cases hck : GiveCheck m x sl
      · obtain ⟨m', hrl⟩ := Release.exists (k := kk) (t := t) hsl hd fun _ _ _ _ _ => hck
        exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.scopeLSkip hrl fun sl' h => by rw [hsl] at h; cases h; exact hck⟩
      · exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.scopeLFail hsl hck⟩
    · exact Or.inr (Or.inl hbl)
    · exact (exitAt_none hsk hsB hex hi0).elim
    · cases r with
      | ok m' k' => exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.scopeLIn hr⟩
      | panic m1 =>
        obtain ⟨hout, _, hh1, _⟩ := panic_unwind hr hi.heap hi.cover hi0.spineNd
        have hxs : x ∉ k.spine := by
          have := hi.spineNd; simp only [Stmt.spine, List.nodup_cons] at this; exact this.1
        obtain ⟨sl, hsl, _, hso, hown, _⟩ := hi.slotS x Ex hx (hi.noDyn x Ex hx)
        have hsl1 : m1.st x = some sl := by rw [hout x hxs]; exact hsl
        obtain ⟨a', hd⟩ : ∃ a', DropSlot m1.alloc sl a' := by
          obtain ⟨o, val⟩ := sl
          cases o with
          | false => exact ⟨_, DropSlot.borrowed⟩
          | true =>
            cases val with
            | none => exact ⟨_, DropSlot.moved⟩
            | some t =>
              obtain ⟨_, hwf, _⟩ := hown (by simp at hso; exact hso)
              obtain ⟨a', ha⟩ := frees_owned hh1 hsl1 (hwf t rfl)
              exact ⟨a', DropSlot.owned ha⟩
        -- Agora #803: a destructor payload that fails the check goes to a
        -- destructor frame
        by_cases hpd : CheckedOut m1 kk t ∧ ∃ n f u, t = Ty.nest n (.dtor f u) ∧ ¬ GiveCheck m1 x sl
        · obtain ⟨hco, n, f, u, ht, hng⟩ := hpd
          exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.scopeLPD hr hco ht hsl1 hng⟩
        -- A3.3: on the way out too
        obtain ⟨m2, hrl⟩ := Release.exists (k := kk) (t := t) hsl1 hd fun hco n f u ht =>
          Classical.byContradiction fun hng => hpd ⟨hco, n, f, u, ht, hng⟩
        exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.scopeLP hr hrl⟩
  | @letd _ Γ Γ1 Δ F x f r k E _ _ _ _ hx _ hr _ _ _ _ _ _ _ _ =>
    intro m hcd hi
    have hmx : m.st x = none := by
      have := hi.dom x; rw [hx] at this; cases h : m.st x <;> simp_all
    by_cases hrb : RBlocked m r
    · exact Or.inr (Or.inl hrb)
    obtain ⟨res, hres⟩ := evalR_exists hi.toMInv (hi.leafAnchS rfl) (fun y hy => by simp [Stmt.killVars, hy]) hr hrb
    cases res with
    | ok v o m1 => exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.letd hmx hres⟩
    | panic => exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.letdP hres⟩
  | @scopeD _ Γ Δ1 F x f k hxE _ _ _ _ _ _ _ _ _ _ ih =>
    intro m hcd hi
    obtain ⟨Ex, _, hx, hmo, _, _, _⟩ := hxE
    have hnrb : Ex.mode ≠ .rootb := by rw [hmo]; simp
    have hiS : Inv m Γ F (.scope x k) := Inv.scopeD_iff.mp hi
    have hi0 : Inv m Γ F k := hiS.scopeIn hx hnrb
    -- `x` owns its slot: a value, or none once moved
    have hown : ∀ m' : Mem, m'.st x = m.st x → ∃ val, m'.st x = some ⟨true, val⟩ := by
      intro m' he
      obtain ⟨⟨o, val⟩, hsl, _, hso, _⟩ := hi.slotS x Ex hx (hi.noDyn x Ex hx)
      rw [hmo] at hso; simp [Mode.ownSlot] at hso; subst hso; exact ⟨val, by rw [he, hsl]⟩
    rcases ih hcd hi0 with rfl | hbl | ⟨n, e, hex⟩ | ⟨r, hr⟩
    · obtain ⟨val, hsl⟩ := hown m rfl
      cases val with
      | none => exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.scopeDMoved hsl⟩
      | some v =>
        -- (A2-drop.3b: a `Vec`'s node is drained, element by element)
        cases v with
        | node t c d es =>
          cases es with
          | nil => exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.scopeDEmpty hsl⟩
          | cons e es => exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.scopeDDrain hsl⟩
        | _ => exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.scopeDEnd hsl rfl⟩
    · exact Or.inr (Or.inl hbl)
    · exact Or.inr (Or.inr (Or.inl ⟨n, _, ExitAt.scopeD hex⟩))
    · cases r with
      | ok m' k' => exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.scopeDIn hr⟩
      | panic m1 =>
        obtain ⟨hout, _⟩ := panic_unwind hr hi.heap hi.cover hi0.spineNd
        have hxs : x ∉ k.spine := by
          have := hiS.spineNd; simp only [Stmt.spine, List.nodup_cons] at this; exact this.1
        obtain ⟨val, hsl⟩ := hown m1 (hout x hxs)
        cases val with
        | none => exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.scopeDPMoved hr hsl⟩
        | some v =>
          cases v with
          | node t c d es => exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.scopeDPDrain hr hsl⟩
          | _ => exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.scopeDP hr hsl rfl⟩
  | @rbind _ Γ Δ1 F p k Ep hp hm hl hroots _ hsB _ ih =>
    intro m hcd hi
    have hi0 : Inv m Γ F k := hi.rbindIn hp hroots
    obtain ⟨w, hpb⟩ : ∃ w, m.st p = some ⟨false, w⟩ := by
      obtain ⟨⟨o, w⟩, hsl, _, hso, _⟩ := hi.slotS p Ep hp (hi.noDyn p Ep hp)
      rw [hm] at hso; simp [Mode.ownSlot] at hso; subst hso; exact ⟨w, hsl⟩
    rcases ih hcd hi0 with rfl | hbl | ⟨n, e, hex⟩ | ⟨r, hr⟩
    · exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.rbindSkip hpb⟩
    · exact Or.inr (Or.inl hbl)
    · exact (exitAt_none hsk hsB hex hi0).elim
    · cases r with
      | ok m' k' => exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.rbindIn hr⟩
      | panic m1 =>
        obtain ⟨hout, _⟩ := panic_unwind hr hi.heap hi.cover hi0.spineNd
        have hps : p ∉ k.spine := by
          have := hi.spineNd; simp only [Stmt.spine, List.nodup_cons] at this; exact this.1
        exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.rbindP hr (by rw [hout p hps]; exact hpb)⟩
  | frozen hsB hz _ _ ih =>
    intro m hcd hi
    rcases ih hcd (hi.frozenIn hz) with h | hbl | ⟨n, e, hex⟩ | ⟨r, hr⟩
    · subst h; exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.frozenSkip⟩
    · exact Or.inr (Or.inl hbl)
    · exact (exitAt_none hsk hsB hex (hi.frozenIn hz)).elim
    · cases r with
      | ok m' k' => exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.frozenIn hr⟩
      | panic => exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.frozenP hr⟩
  | @assign _ Γ Γ1 F x r Ex E hx _ _ hr _ _ _ _ =>
    intro m hcd hi
    by_cases hrb : RBlocked m r
    · exact Or.inr (Or.inl hrb)
    obtain ⟨res, hres⟩ := evalR_exists hi.toMInv (hi.leafAnchS rfl) (fun y hy => by simp [Stmt.killVars, hy]) hr hrb
    cases res with
    | panic => exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.assignP hres⟩
    | ok v o m1 =>
      obtain ⟨post, _⟩ := rhs_pres hi.toMInv (hi.leafAnch rfl) hr hres (fun _ hy hyF => NoHeld.of_anchS (hi.leafAnchS rfl) (by simp [Stmt.killVars, hy]) hyF)
      have hx1 : (Γ1 x).isSome := by rw [post.cdom, hx]; rfl
      obtain ⟨Ex1, hEx1⟩ := Option.isSome_iff_exists.mp hx1
      obtain ⟨sl, a', hsl, hd⟩ := dropSlot_exists post.inv hEx1
      exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.assign (by rw [← hi.dom x, hx]; rfl) hres hsl hd⟩
  | @assignk _ Γ F x y z Ex Ey Ez H zs sw hx _ _ _ _ _ _ _ _ hy hys hzz hzl hzk hH hsw =>
    intro m hcd hi
    obtain ⟨K, hr, _⟩ := RhsT.keepPair (F := F) hy hys.d hzz hzl hzk hH hsw
    by_cases hrb : RBlocked m (Rhs.kpair sw y z)
    · exact Or.inr (Or.inl hrb)
    obtain ⟨res, hres⟩ := evalR_exists hi.toMInv (hi.leafAnchS rfl) (fun y hy => by simp [Stmt.killVars, hy]) hr hrb
    cases res with
    | panic => exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.assignP hres⟩
    | ok v o m1 =>
      obtain ⟨post, _⟩ := rhs_pres hi.toMInv (hi.leafAnch rfl) hr hres (fun _ hy hyF => NoHeld.of_anchS (hi.leafAnchS rfl) (by simp [Stmt.killVars, hy]) hyF)
      have hx1 : (K x).isSome := by rw [post.cdom, hx]; rfl
      obtain ⟨Ex1, hEx1⟩ := Option.isSome_iff_exists.mp hx1
      obtain ⟨sl, a', hsl, hd⟩ := dropSlot_exists post.inv hEx1
      exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.assign (by rw [← hi.dom x, hx]; rfl) hres hsl hd⟩
  | @assignm _ Γ F x y Ex Ey hx _ _ _ _ _ _ _ _ hy hys hH =>
    intro m hcd hi
    obtain ⟨K, hr, _⟩ := RhsT.keepVar (F := F) hy hys
    by_cases hrb : RBlocked m (.var y)
    · exact Or.inr (Or.inl hrb)
    obtain ⟨res, hres⟩ := evalR_exists hi.toMInv (hi.leafAnchS rfl) (fun y hy => by simp [Stmt.killVars, hy]) hr hrb
    cases res with
    | panic => exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.assignP hres⟩
    | ok v o m1 =>
      obtain ⟨post, _⟩ := rhs_pres hi.toMInv (hi.leafAnch rfl) hr hres (fun _ hy hyF => NoHeld.of_anchS (hi.leafAnchS rfl) (by simp [Stmt.killVars, hy]) hyF)
      have hx1 : (K x).isSome := by rw [post.cdom, hx]; rfl
      obtain ⟨Ex1, hEx1⟩ := Option.isSome_iff_exists.mp hx1
      obtain ⟨sl, a', hsl, hd⟩ := dropSlot_exists post.inv hEx1
      exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.assign (by rw [← hi.dom x, hx]; rfl) hres hsl hd⟩
  | ite _ _ hc _ _ _ _ =>
    intro m hcd hi
    obtain ⟨n, hn⟩ := eval_exists hi.toMInv hc
    by_cases h0 : n = 0
    · subst h0; exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.iteF hn⟩
    · exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.iteT hn h0⟩
  | «while» _ _ _ _ => exact fun _ _ => Or.inr <| Or.inr <| Or.inr ⟨_, Step.while⟩
  | @push _ Γ Γ1 F x y Ex Ey Ex1 t D hx hl hty hcan hxF hy hly htyy hyx hpa _ _ _ =>
    intro m hcd hi
    have hmx : Ex.mode = .own := by
      rcases hcan with h | ⟨b, h, _⟩
      · exact h
      · exact absurd h (hi.noInout x Ex b hx)
    obtain ⟨c, d, es, ⟨hac, had, hvec⟩, _⟩ := hi.vec_node hx hl hty
    have hT : m.st x = some ⟨true, some (.node t c d es)⟩ := by
      rcases hvec with h | ⟨h, _⟩
      · exact h
      · obtain ⟨T, hT, _⟩ := hi.own_val hx hl (by rw [hmx]; rfl); rw [hT] at h; cases h
    -- the value to push
    have htake : ∃ v m1, TakeVal m y v m1 ∧ m1.st x = m.st x ∧ m1.alloc = m.alloc := by
      -- (By the slot's own flag, for every mode, `.dyn` too: an owner's
      -- tree is taken, a lend's value handed on.)
      obtain ⟨⟨o0, val0⟩, hsl0, _, _, hown0, hlend0⟩ := hi.toMInv.slot y Ey hy
      cases o0
      case true =>
        obtain ⟨T, hT0, _⟩ := (hown0 rfl).2.2 hly
        simp only at hT0; subst hT0
        exact ⟨T, _, TakeVal.own hsl0, by simp [upd_ne _ _ (Ne.symm hyx)], rfl⟩
      case false =>
        obtain ⟨v, hv0, _⟩ := hlend0 rfl hly
        simp only at hv0; subst hv0
        exact ⟨v, m, TakeVal.bor hsl0 (hpa.bor_noCell hi.toMInv hy hly htyy hsl0), rfl, rfl⟩
    obtain ⟨v, m1, htk, hst, hal⟩ := htake
    exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.push htk (by rw [hst]; exact hT) (by rw [hal]; exact hac)
      (by rw [hal]; exact had)⟩
  | @withElem _ Γ Γ1 Δ1 Δ F y x i k Ey' E _ hx _ _ _ he _ _ hr _ _ _ _ _ _ _ _ =>
    -- `y` owns a `Vec`: element `i` moves out, or the index is out of range
    intro m hcd hi
    have hmx : m.st x = none := by
      have := hi.dom x; rw [hx] at this; cases h : m.st x <;> simp_all
    cases hr with
    | @pop _ E0 t hy0 hl0 hty0 hcan _ _ =>
    obtain ⟨Ey, hy, rfl⟩ : ∃ Ey, Γ y = some Ey ∧ E0 = killE .replace false y Ey := by
      simp only [A2.kill] at hy0
      cases h : Γ y with
      | none => rw [h] at hy0; cases hy0
      | some Ey => rw [h] at hy0; cases hy0; exact ⟨Ey, rfl, rfl⟩
    have hl : Ey.live = true := by
      unfold killE at hl0; split at hl0
      · cases hl0
      · exact hl0
    rw [killE_ty] at hty0
    rw [killE_mode] at hcan
    have hmy : Ey.mode = .own := by
      rcases hcan with h | ⟨b, h, _⟩
      · exact h
      · exact absurd h (hi.noInout y Ey b hy)
    obtain ⟨c, d, es, ⟨hac, had, hvec⟩, _⟩ := hi.vec_node hy hl hty0
    have hT : m.st y = some ⟨true, some (.node t c d es)⟩ := by
      rcases hvec with h | ⟨h, _⟩
      · exact h
      · obtain ⟨T, hT, _⟩ := hi.own_val hy hl (by rw [hmy]; rfl); rw [hT] at h; cases h
    obtain ⟨n, hn⟩ := eval_exists hi.toMInv he
    by_cases hlt : n < es.length
    · exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.withElem hlt hT hac had hn hmx⟩
    · exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.withElemOOB hT hac hn (by omega)⟩
  | @insert _ Γ Δ F x y i he _ _ _ ih =>
    -- the push it is typed as has a step, so it has one
    intro m hcd hi
    have hi0 : Inv m Γ F (.push x y) :=
      hi.respine rfl (fun v hv => by
        rcases List.mem_cons.mp hv with h | h
        · simp [Stmt.vars, h]
        · simp only [List.mem_singleton] at h; simp [Stmt.vars, h]) trivial trivial trivial
    obtain ⟨n, hn⟩ := eval_exists hi.toMInv he
    rcases ih hcd hi0 with h | h | ⟨n, e, hex⟩ | ⟨r, hr⟩
    · cases h
    · exact absurd h (by simp [Blocked])
    · cases hex
    · cases hr with
      | push htk hT hc hd => exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.insert hn htk hT hc hd⟩
      | pushRealloc htk hT hc hd => exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.insert hn htk hT hc hd⟩
      | waitPanic hw => exact absurd hw (by simp [Waits])
      | reap _ hk hnc => exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.reap rfl hk hnc⟩
  | @free _ Γ F x E t hx hl hm hty _ _ =>
    intro m hcd hi
    obtain ⟨T, hT, hwf, _⟩ := hi.own_val hx hl (by rw [hm]; rfl)
    obtain ⟨a', ha⟩ := frees_owned hi.heap hT hwf
    exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.free hT ha⟩
  | editB hx hmx hl hty _ _ harg hyx hx1 hl1 hthru =>
    intro m hcd hi
    -- AGORA-937 (item 3): a frame binds no region
    have hthru := hthru.toOK fun v E h hr => by
      obtain ⟨E0, h0, hm, _⟩ := (harg.ctxRelH (hi.leafAnchS rfl).toRH (fun y hy hyF _ => NoHeld.of_anchS (hi.leafAnchS rfl) (Edit.stored_vars hy) hyF)).mode v E h
      exact hi.toMInv.noRegion v E0 h0 (hm ▸ hr)
    exact Or.inr <| Or.inr <| Or.inr (progress_editB hi.toMInv (hi.leafAnchS rfl) (fun y hy => Edit.stored_vars hy) hx hmx hl hty harg hyx hx1 hl1 hthru)
  | editBV hx hmx hl hty _ _ _ harg hyx hx1 hl1 _ hthru _ =>
    intro m hcd hi
    exact Or.inr <| Or.inr <| Or.inr (progress_editB hi.toMInv (hi.leafAnchS rfl) (fun y hy => Edit.stored_vars hy) hx hmx hl hty harg hyx hx1 hl1 hthru)

  | @takeB _ Γ Δ F x y i k Ex t _ hy _ hx hmx hl hty _ _ hie hthru _ _ _ _ =>
    exact fun _ hi => Or.inr <| Or.inr <| Or.inr
      (progress_takeB hi.toMInv hy hx hmx hl hty hie (hthru.toOK hi.toMInv.noRegion))
  | @takeBV _ Γ Δ F x y i k Ex t _ hy _ hx hmx hl hty _ _ hie _ hthru _ _ _ _ _ =>
    exact fun _ hi => Or.inr <| Or.inr <| Or.inr (progress_takeB hi.toMInv hy hx hmx hl hty hie hthru)

  | panic => exact fun _ _ => Or.inr <| Or.inr <| Or.inr ⟨_, Step.panic⟩
  | @letrec _ Γ Γ1 Δ F x f k E fn _ hx _ hf hp _ _ _ _ _ _ =>
    intro m hcd hi
    have hmx : m.st x = none := by
      have := hi.dom x; rw [hx] at this; cases h : m.st x <;> simp_all
    exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.letrec hf hp hmx⟩
  | callc _ hx hxF hc htc hj hσ hhd _ hcT hnz _ _ _ =>
    intro m hcd hi
    exact Or.inr <| Or.inr <| Or.inr (hclo hx hxF hc htc hj hσ hhd hcT hnz hcd hi)
  | callcE _ hx _ hc htc hcan _ hj hσ hsp _ _ _ _ _ hcT _ _ _ _ _ =>
    intro m hcd hi
    exact Or.inr <| Or.inr <| Or.inr (hhand hx hc htc hcan hj hσ hsp hcT hcd hi)
  | @catchR _ Γ Δ F x m0 s _ hsB hM _ hKO _ ih =>
    intro m hcd hi
    rcases ih hcd hi.catchIn with rfl | hbl | ⟨n, e, hex⟩ | ⟨r, hr⟩
    · exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.catchSkip⟩
    · exact Or.inr (Or.inl hbl)
    · exact (exitAt_none hsk hsB hex hi.catchIn).elim
    · cases r with
      | ok m' s' => exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.catchIn hr⟩
      | panic m1 =>
        obtain ⟨hout, _⟩ := panic_unwind hr hi.heap hi.cover hi.spineNd
        have hxs : x ∉ s.spine := hi.catchOK.2.1
        obtain ⟨Ex, hEx⟩ : ∃ Ex, Δ x = some Ex := by
          have := hM.dom x; simp at this; exact Option.isSome_iff_exists.mp this
        obtain ⟨_, E0, h0⟩ := hKO.2 x Ex hEx
        exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.catchP hr (by rw [hout x hxs, ← hi.dom x, h0]; rfl)⟩

  | @unpair _ Γ Δ F y x z k E a b _ hy hl hm hty _ hx hz hxz _ _ _ _ _ _ _ _ _ _ =>
    intro m hcd hi
    obtain ⟨o, v, w, hv⟩ := pair_slot hi.toMInv hy hl (unpair_undtor hty)
    obtain ⟨T, hT, _⟩ := hi.own_val hy hl (by rcases hm with h | ⟨b, h, _⟩ <;> rw [h] <;> rfl)
    rw [hT] at hv; cases hv
    have hmx : m.st x = none := by
      have := hi.dom x; rw [hx] at this
      cases h : m.st x with
      | none => rfl
      | some _ => rw [h] at this; simp at this
    have hmz : m.st z = none := by
      have := hi.dom z; rw [hz] at this
      cases h : m.st z with
      | none => rfl
      | some _ => rw [h] at this; simp at this
    exact Or.inr <| Or.inr <| Or.inr ⟨_, Step.unpair hT hmx hmz hxz⟩

end A2
