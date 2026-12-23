module

public import D.RecoverFrame

@[expose] public section

/-!
# The names a statement holds outside its frozen nodes' records (AGORA-1100, step 2c-iii)

A call's callee names a slot of its caller only as one of the call's `inout`
arguments, which the call's frozen node records (`A2.callRen`). `Stmt.nmx`
counts the names a statement holds outside every frozen node that records
them: a frozen node drops from its body's names the ones its `io` lists.

A call's inside holds, outside that record, only its result's binding and
fresh bindings (`nmx_callIn`). So a caller slot below the call's base,
other than the result's slot `x` (which the result's binding names), is, in
the callee's run, either named nowhere or covered by a frozen node that
records it, which hands it back owned when the node ends
(`D.Tie.owns_at_frozen_end`).

`Step.keepCover`: a step keeps such a slot so (`Step.nmx_keep`), and keeps
it owned while no record names it either (`Step.koKeep`): a typed call
through a package passes a slot to a `sink` parameter only as one of its own
arguments, since a package captures only `in` or `inout` (`TypedAt.capS`).
-/

namespace D.Tie

open A2 A3

/-- A statement that names no frozen node's record holds no more than it
    names. -/
theorem nm_sub_nmx_of_src {s : Stmt} (hs : s.src = true) : ∀ v, v ∈ s.nm → v ∈ s.nmx := by
  induction s <;> intro v hv <;> simp_all [Stmt.nm, Stmt.nmx, Stmt.src] <;> grind

/-- An `inout` parameter's argument is one of the call's `inout` arguments. -/
theorem mem_inoutArgs {ps : List (PMode × Ty)} {args : List Var} {i : Nat} {b : Eff} {t : Ty}
    (h : ps[i]? = some (.inout b, t)) : args.getD i 0 ∈ inoutArgs ps args := by
  simp only [inoutArgs, List.mem_map, List.mem_filter, List.mem_range]
  refine ⟨i, ⟨?_, ?_⟩, rfl⟩
  · exact (List.getElem?_eq_some_iff.mp h).1
  · simp [h]

/-- **A call's inside holds, outside its frozen node's record, only its
    result's binding, fresh bindings from `base` on, and (AGORA-1528) the
    arguments it writes back.** -/
theorem nmx_callIn {fn : Fn} {args : List Var} {base : Nat} {x v : Var}
    (h : v ∈ (callIn fn args base x).nmx) : base ≤ v ∨ v = x ∨ ∃ p ∈ fn.thruBk, args.getD p 0 = v := by
  have key : v ∈ (Stmt.seq (.frozen ((List.range base).filter
      (fun v => !(fn.ownArgs args).contains v)) (inoutArgs fn.params args)
      (wrapParams fn.wps base 0 (fn.inB args base)))
      (.assign x (.var (base + fn.params.length)))).nmx → base ≤ v ∨ v = x ∨ ∃ p ∈ fn.thruBk, args.getD p 0 = v := by
    intro h
    simp only [Stmt.nmx, List.mem_append, List.mem_cons, Rhs.vars, List.not_mem_nil, or_false,
      List.mem_filter, Bool.not_eq_true'] at h
    rcases h with ⟨h, hio⟩ | h | h
    · rcases nm_wrap _ _ _ _ _ (nmx_sub_nm _ _ h) with h | h
      · exact .inl (by omega)
      · rcases nm_backS _ _ _ h with h | ⟨q, hq, h⟩
        · rw [nm_rename] at h
          obtain ⟨u, _, rfl⟩ := List.mem_map.mp h
          rcases A3.callRen_cases fn.params args base u with h | ⟨b, t, h1, h2⟩
          · exact .inl h
          · have hm := h2 ▸ mem_inoutArgs (args := args) h1
            simp at hio; exact absurd hm hio
        · obtain ⟨p, hp, rfl⟩ := Fn.mem_bks.mp hq
          rcases h with rfl | rfl
          · exact .inr (.inr ⟨p, hp, rfl⟩)
          · exact .inl (Nat.le_add_right _ _)
    · exact .inr (.inl h)
    · exact .inl (h ▸ Nat.le_add_right _ _)
  unfold callIn resFrame at h
  split at h
  · simp only [Stmt.nmx, List.mem_cons] at h
    rcases h with h | h
    · exact .inl (h ▸ Nat.le_add_right _ _)
    · exact key h
  · simp only [Stmt.nmx, List.mem_cons] at h
    rcases h with h | h
    · exact .inl (h ▸ Nat.le_add_right _ _)
    · exact key h

local macro "nmx_close" : tactic => `(tactic| simp_all only [Stmt.nmx, Rhs.vars, Expr.vars, Edit.vars,
  List.mem_cons, List.mem_append, List.not_mem_nil, List.mem_singleton, or_false, false_or, not_or,
  not_false_eq_true, and_true, true_and, and_self, ne_eq, List.cons_append, List.nil_append,
  List.mem_map, List.map_nil, List.mem_filter, Bool.not_eq_true'])

theorem _root_.A2.ExitAt.nmx {s e : Stmt} {n : Nat} (h : ExitAt s n e) {v : Var} (hv : v ∈ e.nmx) :
    v ∈ s.nmx := by
  induction h with
  | exit => simp [Stmt.nmx] at hv
  | seq _ ih => exact List.mem_append_left _ (ih hv)
  | scope _ ih =>
    simp only [Stmt.nmx, List.mem_cons] at hv ⊢
    exact hv.imp_right ih
  | scopeD _ ih =>
    simp only [Stmt.nmx, List.mem_cons] at hv ⊢
    exact hv.imp_right ih
  | block _ ih => exact ih hv
  | give _ ih =>
    simp only [Stmt.nmx, List.mem_cons] at hv ⊢
    exact hv.imp_right (fun h => h.imp_right ih)

/-- **A step keeps a slot below the next fresh variable out of what its
    statement holds outside frozen records.** A frozen node whose `io`
    records the slot covers it whatever its body does; a call's inside holds
    outside its record only fresh names and its result (`nmx_callIn`). -/
theorem Step.nmx_keep {P : Prog} {m : Mem} {s : Stmt} {r : Res} (h : Step P m s r) :
    ∀ {y : Var} {m' : Mem} {s' : Stmt}, r = .ok m' s' → CapS P m.st m.nv y s → y ∉ s.nmx → y < m.nv → y ∉ s'.nmx := by
  induction h with
  | seqL _ ih | scopeIn _ ih | rbindIn _ ih | catchIn _ ih | scopeDIn _ ih | scopeLIn _ ih =>
    intro y m' s' he hck hy hlt; cases he
    have := ih rfl hck (by nmx_close) hlt; nmx_close
  | blockIn _ ih =>
    intro y m' s' he hck hy hlt; cases he; have := ih rfl hck hy hlt; exact this
  | giveIn _ ih =>
    intro y m' s' he hck hy hlt; cases he
    have := ih rfl hck (by nmx_close) hlt; nmx_close
  | frozenIn _ ih =>
    intro y m' s' he hck hy hlt; cases he
    simp only [Stmt.nmx, List.mem_filter] at hy ⊢
    rintro ⟨hb, hc⟩
    exact hy ⟨Classical.byContradiction fun hn => ih rfl hck hn hlt hb, hc⟩
  | blockExit hx =>
    intro y m' s' he hck hy hlt; cases he; exact fun h => hy (hx.nmx h)
  | @letcall m1 x f args k fn hf hx hb =>
    intro y m' s' he hck hy hlt; cases he
    simp only [Stmt.nmx, List.cons_append, List.mem_cons, List.mem_append, not_or] at hy
    simp only [callStmt, Stmt.nmx, List.mem_cons, List.mem_append, not_or]
    refine ⟨hy.1, fun hm => ?_, hy.2.2⟩
    rcases nmx_callIn hm with h | h | ⟨p, hp, he⟩
    · exact Nat.lt_irrefl _ (Nat.lt_of_lt_of_le hlt h)
    · exact hy.1 h
    · obtain ⟨t, ht⟩ := Fn.mem_thruOn (Fn.mem_thruBk.mp hp).1
      have hil : p < args.length := by
        rw [← BindParams.len hb]; exact (List.getElem?_eq_some_iff.mp ht).1
      exact hy.2.1 (he ▸ getD_mem hil 0)
  | @letrec x f k fn hf hps hx =>
    intro y m' s' he hck hy hlt; cases he
    simp only [Stmt.nmx, List.mem_cons, not_or] at hy
    simp only [recStmt, Stmt.nmx, List.mem_cons, List.mem_append, not_or]
    refine ⟨hy.1, ⟨hy.1, fun hm => ?_⟩, hy.2⟩
    rcases nmx_callIn hm with h | h | ⟨p, hp, _⟩
    · exact Nat.lt_irrefl _ (Nat.lt_of_lt_of_le hlt h)
    · exact hy.1 h
    · rw [Fn.thruBk_nil (Fn.thruOn_nil (by simp [hps]))] at hp; cases hp
  | @callc m1 x c j σc zs k o0 fs te ms env cs f fn hc hfs hf hx hb =>
    intro y m' s' he hck hy hlt; cases he
    have hyv : y ≠ m.nv := Nat.ne_of_lt hlt
    have hyx : y ≠ x := fun h => hy (by simp [Stmt.nmx, h])
    have hci : y ∉ (callIn fn (m.nv :: zs ++ cs.map (·.1)) (m.nv + 1) x).nmx := fun hm => by
      rcases nmx_callIn hm with h | h | ⟨p, hp, _⟩
      · exact Nat.lt_irrefl _ (Nat.lt_of_lt_of_le (Nat.lt_succ_of_lt hlt) h)
      · exact hyx h
      · rw [(hck o0 fs te ms env cs f fn hc hfs hf).1] at hp; cases hp
    nmx_close; simp
  | callcE | callcD =>
    intro y m' s' he hck hy hlt; cases he
    have hyv : y ≠ _ := Nat.ne_of_lt hlt
    have hyv1 : y ≠ _ + 1 := ne_add_of_lt hlt 1
    simp only [handStmt, handStmtD]; nmx_close
  | reap _ _ _ | scopeDEnd _ _ | scopeDDrain _ =>
    intro y m' s' he hck hy hlt; cases he
    have hyv : y ≠ _ := Nat.ne_of_lt hlt
    nmx_close
  | _ => intro y m' s' he hck hy hlt; cases he <;> nmx_close

/-! ### `CapS` from the typing -/

/-- A typed call through a package passes no slot to a `sink` parameter but
    the environment's binding and the arguments it names: a package captures
    only `in` or, by name, `inout` (`A2.PkgsOK`). -/
theorem capS_callc {P : Prog} {m : Mem} {Γ Γ1 : Ctx} {F : List Var} (hi : MInv m Γ)
    (hcd : MemCodes P m) {c : Var} {j : Nat} {zs : List Var} {Ec E : Entry} {ms : List Nat} {q : Cross}
    {σ : Nat} {sig : Fn} (hc : Γ c = some Ec) (htc : Ec.ty.undtor = .fn ms q) (hj : ms[j]? = some σ)
    (hσ : P[σ]? = some sig) (hhd : sig.params.head? = some (.inp, Ec.ty))
    (hcT : CallT P Γ F σ (c :: zs) E Γ1) (x : Var) (k : Stmt) (y : Var) :
    CapS P m.st m.nv y (.callc x c j σ zs k) := by
  intro o fs te ms' env cs f fn hslot hfs hf
  have hlc := callT_recv_live hcT hc
  obtain ⟨o0, fs0, te0, env0, cs0, hslot0⟩ := pkg_slot hi hc hlc htc
  rw [hslot] at hslot0; cases hslot0
  obtain ⟨f', fn', hfs', hf', hps, _, _, _, _, _, _, hton⟩ := pkg_code hcd hslot hj hσ hhd
  rw [hfs] at hfs'; cases hfs'; rw [hf] at hf'; cases hf'
  refine ⟨Fn.thruBk_nil hton, fun p hp hsk => ?_⟩
  obtain ⟨sig', hσ', hlen, _⟩ := hcT
  rw [hσ] at hσ'; cases hσ'
  have hzl : ((PMode.inp, te) :: sig.params.tail).length = (m.nv :: zs).length := by
    cases h : sig.params with
    | nil => rw [h] at hhd; cases hhd
    | cons p0 rest => rw [h] at hlen; simp only [List.length_cons] at hlen; simp [hlen]
  rw [hps, List.zip_append hzl] at hp
  rcases List.mem_append.mp hp with hp | hp
  · exact .inl (List.of_mem_zip hp).2
  · obtain ⟨ci, hci, rfl⟩ := mem_zip_map hp
    exfalso
    rcases (hi.pkgs c _ _ hslot rfl fs te ms env cs (Sub.refl _)).2.1 ci hci with h | ⟨b, _, _⟩
    · exact absurd (h.symm.trans hsk) (by nofun)
    · exact absurd (‹ci.2.1 = .inout b›.symm.trans hsk) (by nofun)

/-- **A typed statement's spine passes no slot to a `sink` parameter of a
    call through a package but the call's own arguments.** -/
theorem TypedAt.capS {P : Prog} {m : Mem} (hcd : MemCodes P m) (y : Var) :
    ∀ {s : Stmt}, TypedAt P m s → CapS P m.st m.nv y s := by
  intro s
  induction s with
  | seq _ _ ih _ => exact fun h => ih h.seq
  | scope _ _ ih => exact fun h => ih h.scope
  | scopeD _ _ _ ih => exact fun h => ih h.scopeD
  | rbind _ _ ih => exact fun h => ih h.rbind
  | frozen _ _ _ ih => exact fun h => ih h.frozen
  | catchR _ _ _ ih => exact fun h => ih h.catchR
  | scopeL _ _ _ _ ih => exact fun h => ih h.scopeL
  | block _ ih => exact fun h => ih h.block
  | give _ _ _ _ ih => exact fun h => ih h.give
  | callc x c j σ zs k _ =>
    intro h
    obtain ⟨_, Γ, F, Δ, ht, hi⟩ := h
    generalize hs : Stmt.callc x c j σ zs k = s0 at ht
    induction ht with
    | callc _ _ _ h4 h5 h6 h7 h8 _ h10 => cases hs; exact capS_callc hi hcd h4 h5 h6 h7 h8 h10 _ _ _
    | sub hw _ _ ih => exact ih (hi.weaker hw) hs
    | _ => cases hs
  | _ => exact fun _ => trivial

/-- **A step keeps a caller slot covered**: one held nowhere outside a frozen
    node's record stays so, and stays owned (`KO`) while no record on the
    spine holds it. -/
theorem Step.keepCover {P : Prog} {m : Mem} {s : Stmt} {r : Res} (h : Step P m s r)
    (hcd : MemCodes P m) (ht : TypedAt P m s) {y : Var} (hy : y ∉ s.nmx) (hlt : y < m.nv) :
    (NoRec y s → KO (m.st y) (r.mem.st y)) ∧ ∀ m' s', r = .ok m' s' → y ∉ s'.nmx :=
  ⟨fun hn => Step.koKeep h (TypedAt.capS hcd y ht) hy hn hlt, fun _ _ he => Step.nmx_keep h he (TypedAt.capS hcd y ht) hy hlt⟩

end D.Tie
