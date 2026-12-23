module

public import A2.CapsLive
public import A2.CapClause

@[expose] public section

namespace A2

/-! AGORA-937 B4: the frame-relative closure-capture clause, threaded beside
`Inv` (`THRU_STAGE3_DESIGN.md`, "`HeldZ`, settled"). `Z p` is the frozen list
of borrowed parameter `p`'s frame, set when the call makes `p`. -/

/-- A running statement's call through a package reads its receiver: a
    killable name. -/
theorem Stmt.headCallc_killVars : ∀ (s : Stmt), ∀ c ∈ s.headCallc, c ∈ s.killVars
  | .seq a _, c, h => by simp only [Stmt.headCallc] at h; simp [Stmt.killVars, Stmt.headCallc_killVars a c h]
  | .scope _ s, c, h => by simp only [Stmt.headCallc] at h; simp [Stmt.killVars, Stmt.headCallc_killVars s c h]
  | .rbind _ s, c, h => by simp only [Stmt.headCallc] at h; simp [Stmt.killVars, Stmt.headCallc_killVars s c h]
  | .scopeD _ _ s, c, h => by simp only [Stmt.headCallc] at h; simp [Stmt.killVars, Stmt.headCallc_killVars s c h]
  | .scopeL _ _ _ s, c, h => by simp only [Stmt.headCallc] at h; simp [Stmt.killVars, Stmt.headCallc_killVars s c h]
  | .catchR _ _ s, c, h => by simp only [Stmt.headCallc] at h; simp [Stmt.killVars, Stmt.headCallc_killVars s c h]
  | .frozen _ _ s, c, h => by simp only [Stmt.headCallc] at h; simp [Stmt.killVars, Stmt.headCallc_killVars s c h]
  | .block s, c, h => by simp only [Stmt.headCallc] at h; simp [Stmt.killVars, Stmt.headCallc_killVars s c h]
  | .give _ _ _ s, c, h => by simp only [Stmt.headCallc] at h; simp [Stmt.killVars, Stmt.headCallc_killVars s c h]
  | .callc _ c' _ _ _ _, c, h => by simp [Stmt.headCallc] at h; simp [Stmt.killVars, h]
  | .callcE _ c' _ _ _, c, h => by simp [Stmt.headCallc] at h; simp [Stmt.killVars, h]
  | .skip, c, h | .letv .., c, h | .letcall .., c, h | .assign .., c, h | .ite .., c, h | .while .., c, h
  | .push .., c, h | .free _, c, h | .panic, c, h | .letrec .., c, h | .unpair .., c, h | .letd .., c, h
  | .edit .., c, h | .withLock .., c, h | .insert .., c, h | .withElem .., c, h | .exit _, c, h
  | .loop _, c, h | .takeB .., c, h => by simp [Stmt.headCallc] at h


/-- The running `catchR` frames on a statement's spine: each one's binding,
    remembered store and body. -/
def Stmt.catchFrames : Stmt → List (Var × Mem × Stmt)
  | .seq a _ => a.catchFrames
  | .scope _ s => s.catchFrames
  | .rbind _ s => s.catchFrames
  | .scopeD _ _ s => s.catchFrames
  | .scopeL _ _ _ s => s.catchFrames
  | .catchR x m0 s => (x, m0, s) :: s.catchFrames
  | .frozen _ _ s => s.catchFrames
  | .block s => s.catchFrames
  | .give _ _ _ s => s.catchFrames
  | _ => []

/-- AGORA-937 B4: the roots a borrowed parameter's frame clause watches: its
    held anchors' roots, and the names of its frame list. A package outside the
    list capturing a listed name `inout` would let the frame's code change a
    binding the frame freezes (a call through it names its captures, which the
    statement does not); the clause at that name says it captures it `inp`. -/
def Watch (E : Entry) (Zp : List Var) (w : Var) : Prop :=
  w ∈ Zp ∨ ∃ d ∈ E.vdeps, d.kind.bound = .none ∧ HeldAnch E d ∧ d.root = w

theorem Watch.anch {E : Entry} {Zp : List Var} {d : Dep} (hd : d ∈ E.vdeps) (hb : d.kind.bound = .none)
    (hh : HeldAnch E d) : Watch E Zp d.root := Or.inr ⟨d, hd, hb, hh, rfl⟩

/-- The part of a running statement under borrowed parameter `p`'s `rbind`,
    on the spine; the statement itself where `p` is off the spine. -/
def Stmt.under (p : Var) : Stmt → Stmt
  | .seq a b => if p ∈ a.spine then a.under p else .seq a b
  | .scope x k => if p ∈ k.spine then k.under p else .scope x k
  | .scopeD x f k => if p ∈ k.spine then k.under p else .scopeD x f k
  | .rbind q k => if q = p then k else if p ∈ k.spine then k.under p else .rbind q k
  | .frozen z io k => if p ∈ k.spine then k.under p else .frozen z io k
  | .catchR x m0 k => if p ∈ k.spine then k.under p else .catchR x m0 k
  | .scopeL kk t x k => if p ∈ k.spine then k.under p else .scopeL kk t x k
  | .block k => if p ∈ k.spine then k.under p else .block k
  | .give v n x k => if p ∈ k.spine then k.under p else .give v n x k
  | s => s

theorem Stmt.under_off {p : Var} : ∀ {s : Stmt}, p ∉ s.spine → s.under p = s := by
  intro s hp
  cases s <;> simp_all [Stmt.under, Stmt.spine] <;> (try intro h; exact absurd h.symm hp.1)

/-- **The frame-relative closure-capture clause** (AGORA-937 B4):
    1. the frame clause at the parameter's frame list `Z p` (`FrameCaps`), at
       every root the parameter watches (`Watch`). These are the roots of its
       held anchors, and every name `w ∈ Z p`, even one the parameter holds
       no anchor on. The second set is what keeps a call through a package
       from killing a name of an older frame's list: the package, outside the
       list, captures every listed name `.inp`, so none of its `inout`
       captures is listed;
    2. the running statement under the parameter's `rbind` names nothing in
       that list: `reach` reads the killable names of `s.under p`, not of all
       of `s`;
    3. each frame list names only bindings made already;
    4. each running catch frame's remembered store meets the clause, for the
       parameters older than it. -/
structure HeldZ (m : Mem) (Γ : Ctx) (Z : Var → List Var) (s : Stmt) : Prop where
  caps  : ∀ p E, Γ p = some E → E.mode = .rootb → ∀ w, Watch E (Z p) w → FrameCaps m (Z p) w
  reach : ∀ p E, Γ p = some E → E.mode = .rootb → ∀ v ∈ (s.under p).killVars, v ∉ Z p
  bound : ∀ p E, Γ p = some E → E.mode = .rootb → ∀ v ∈ Z p, v < m.nv
  frames : ∀ x m0 b, (x, m0, b) ∈ s.catchFrames → ∀ p E, Γ p = some E → E.mode = .rootb → p ∉ b.spine →
            p < m0.nv →
            ∀ w, Watch E (Z p) w → FrameCaps (m0.set x ⟨false, some (.int 1)⟩) (Z p) w

/-- **No call through a package hands a held anchor's root to an `inout`
    parameter**: the receiver is a running name, inside the anchor's frame,
    so its package captures the root read-only (the frame clause). -/
theorem CapInoutH.not_watch {P : Prog} {m : Mem} {Γ : Ctx} {Z : Var → List Var} {s : Stmt}
    (hz : HeldZ m Γ Z s) (hcodes : MemCodes P m)
    {p : Var} {E : Entry} {w : Var} (hp : Γ p = some E) (hm : E.mode = .rootb) (hps : p ∉ s.spine)
    (hW : Watch E (Z p) w) : ¬ CapInoutH P m s w := by
  rintro ⟨c, hcs, o, fs, te, ms, env, cs, j, f, fn, zs, i, hc, hj, hf, hl, hi, hai, hpi⟩
  have hcZ : c ∉ Z p := hz.reach p E hp hm c (by rw [Stmt.under_off hps]; exact Stmt.headCallc_killVars s c hcs)
  have hcode := hcodes.1 c o _ fs te ms env cs hc (Sub.refl _)
  obtain ⟨hlen, himpl⟩ := hcode
  have hjl : j < ms.length := by
    rw [← hlen]
    rcases Nat.lt_or_ge j fs.length with h | h
    · exact h
    · rw [List.getElem?_eq_none h] at hj; cases hj
  obtain ⟨fn', sig, hf', hsig, hpar, hrest⟩ := himpl j f ms[j] hj (List.getElem?_eq_getElem hjl)
  rw [hf] at hf'; cases hf'
  -- (a closure's code has no `thru` parameter, so writes none back)
  obtain ⟨b, t, hpi⟩ := hpi.resolve_right (by rw [Fn.thruBk_nil hrest.2.2.2.2.2.2.2]; simp)
  rw [hpar] at hpi hl
  have hlen' : sig.params.tail.length = zs.length := by
    simp only [List.length_cons, List.length_append, List.length_map] at hl; omega
  obtain ⟨q, hq, hq1, hq2⟩ := capPos hlen' hi hai hpi
  have := (hz.caps p E hp hm w hW c o _ hcZ hc).1 fs te ms env cs (Sub.refl _) q hq hq1
  rw [hq2] at this; cases this

theorem CapInoutH.not_heldZ {P : Prog} {m : Mem} {Γ : Ctx} {Z : Var → List Var} {s : Stmt}
    (hz : HeldZ m Γ Z s) (hcodes : MemCodes P m)
    {p : Var} {E : Entry} {d : Dep} (hp : Γ p = some E) (hm : E.mode = .rootb) (hps : p ∉ s.spine)
    (hd : d ∈ E.vdeps) (hb : d.kind.bound = .none) (hh : HeldAnch E d) :
    ¬ CapInoutH P m s d.root :=
  CapInoutH.not_watch hz hcodes hp hm hps (Watch.anch hd hb hh)

theorem Step.held_not_killVarsZ {P : Prog} {m m' : Mem} {Γ : Ctx} {Z : Var → List Var} {s s' : Stmt}
    (hstep : Step P m s (.ok m' s')) (hz : HeldZ m Γ Z s) (hcodes : MemCodes P m)
    {p : Var} {E : Entry} {d : Dep} (hp : Γ p = some E) (hm : E.mode = .rootb) (hps : p ∉ s.spine)
    (hd : d ∈ E.vdeps) (hb : d.kind.bound = .none) (hh : HeldAnch E d)
    (hkv : d.root ∉ s.killVars) (hlt : d.root < m.nv) : d.root ∉ s'.killVars := by
  intro hin
  rcases hstep.killVars_subH m' s' rfl d.root hin with h | h | h
  · exact hkv h
  · exact absurd h (Nat.not_le.mpr hlt)
  · exact CapInoutH.not_heldZ hz hcodes hp hm hps hd hb hh h


/-! ### The frame clause across slot changes -/

/-- **The frame clause across slot changes**: a changed slot outside `D`
    holds a clean value. A slot inside `D` is not checked as a whole, but a
    node it holds that a handle from outside `D` reaches is: such a node is
    clean, or is what an old node at the same handle became, clean if that
    one was. -/
theorem FrameCaps.of_changeR {m m' : Mem} {D : List Var} {w : Var} (h : FrameCaps m D w)
    (hval : ∀ x o V', x ∉ D → m'.st x = some ⟨o, some V'⟩ → m'.st x ≠ m.st x →
      ValCapsInp V' w ∧ ∀ c, Sub (.href c) V' → False)
    (hnode : ∀ x t' n', m'.st x = some ⟨true, some t'⟩ → m'.st x ≠ m.st x → Sub n' t' →
      ∀ ty c d es, n' = .node ty c d es → ValCapsInp n' w ∨
        ∃ x0 t n, m.st x0 = some ⟨true, some t⟩ ∧ Sub n t ∧ (∃ ty d es, n = .node ty c d es) ∧
          (ValCapsInp n w → ValCapsInp n' w)) :
    FrameCaps m' D w := by
  intro v o V hvD hs
  by_cases heq : m'.st v = m.st v
  · rw [heq] at hs
    obtain ⟨h1, h2⟩ := h v o V hvD hs
    refine ⟨h1, fun c hc x t n hx hsn hnd => ?_⟩
    by_cases hxe : m'.st x = m.st x
    · rw [hxe] at hx; exact h2 c hc x t n hx hsn hnd
    · obtain ⟨ty, d, es, rfl⟩ := hnd
      rcases hnode x t _ hx hxe hsn ty c d es rfl with hn | ⟨x0, t0, n0, hx0, hs0, hnd0, himp⟩
      · exact hn
      · exact himp (h2 c hc x0 t0 n0 hx0 hs0 hnd0)
  · obtain ⟨hcl, hnh⟩ := hval v o V hvD hs heq
    exact ⟨hcl, fun c hc => (hnh c hc).elim⟩

/-- **A change through a borrow keeps the frame clause**: the owner `r`'s
    tree `T` becomes `T'`, one node `n` in it replaced by `n'`. Where the
    owner is outside `D`, its tree was clean and stays so. A node of the new
    tree is proved clean directly, or is at an old node's address, clean if
    that one was. -/
theorem FrameCaps.repl {m m' : Mem} {D : List Var} {w r : Var} {T T' n n' : Val}
    (h : FrameCaps m D w) (hT : m.st r = some ⟨true, some T⟩)
    (hrp : Repl n n' T T') (hr' : m'.st r = some ⟨true, some T'⟩) (hne : ∀ x, x ≠ r → m'.st x = m.st x)
    (hcl : ValCapsInp n w → ValCapsInp n' w) (hn' : ∀ x, Sub x n' → NodeBack w n x)
    (hnoh : ∀ c, Sub (.href c) T' → False) :
    FrameCaps m' D w := by
  have hnb := hrp.nodesBack hcl hn'
  refine h.of_changeR (fun x o V' hxD hs hch => ?_) (fun x t' n2 hx hch hs ty c d es hn2 => ?_)
  · have hxr : x = r := by
      by_cases e : x = r
      · exact e
      · exact absurd (hne x e) hch
    subst hxr
    rw [hr'] at hs; cases hs
    have hTc := (h x true T hxD hT).1
    exact ⟨hrp.capsInp hTc (hcl (hTc.sub hrp.old_sub)), hnoh⟩
  · have hxr : x = r := by
      by_cases e : x = r
      · exact e
      · exact absurd (hne x e) hch
    subst hxr
    rw [hr'] at hx; cases hx
    rcases hnb n2 hs ty c d es hn2 with hc | ⟨y, hy, hnd, himp⟩
    · exact Or.inl hc
    · exact Or.inr ⟨x, T, y, hT, hy, hnd, himp⟩

/-- **An edit of a `Vec` node through its owner keeps the frame clause.** -/
theorem FrameCaps.editNode {m1 m' : Mem} {D : List Var} {w x o : Var} {T T' : Val} {t : Ty}
    {c d d' : Nat} {es es' : List Val}
    (h : FrameCaps m1 D w) (hno : NodeOf m1 x o T t c d es)
    (hrp : Repl (.node t c d es) (.node t c d' es') T T')
    (hr' : m'.st o = some ⟨true, some T'⟩) (hne : ∀ z, z ≠ o → m'.st z = m1.st z)
    (hcl : ValCapsInp (.node t c d es) w → ValCapsInp (.node t c d' es') w)
    (hel : ∀ e ∈ es', e ∈ es ∨ ∀ z, Sub z e → ValCapsInp z w) (hnoh : ∀ c, Sub (.href c) T' → False) :
    FrameCaps m' D w := by
  obtain ⟨_, _, ho, _⟩ := hno
  refine h.repl ho hrp hr' hne hcl (fun z hz => ?_) hnoh
  cases hz with
  | refl =>
    intro ty c2 d2 es2 heq
    cases heq
    exact Or.inr ⟨_, Sub.refl _, ⟨t, d, es, rfl⟩, hcl⟩
  | child hm hs =>
    rcases hel _ hm with he | hc
    · exact NodeBack.of_sub (Sub.child he hs)
    · exact fun _ _ _ _ _ => Or.inl (hc _ hs)

/-- **A step that only ends slots keeps the frame clause.** -/
theorem FrameCaps.of_shrink {m m' : Mem} {D : List Var} {w : Var} (h : FrameCaps m D w)
    (hp : ∀ y sl, m'.st y = some sl → m.st y = some sl) : FrameCaps m' D w := by
  intro v o V hv hs
  obtain ⟨h1, h2⟩ := h v o V hv (hp v _ hs)
  exact ⟨h1, fun c hc x' t n hx' hsn hnd => h2 c hc x' t n (hp x' _ hx') hsn hnd⟩

/-- **Splitting a pair into two fresh slots keeps the frame clause**, where
    the pair's slot is outside `D`. -/
theorem FrameCaps.unpair {m : Mem} {D : List Var} {w y x z : Var} {o oa ob : Bool} {a b : Val}
    (h : FrameCaps m D w) (hyD : y ∉ D)
    (hvy : m.st y = some ⟨o, some (.pair a b)⟩) (hxy : x ≠ y) (hzy : z ≠ y) (hxz : x ≠ z) :
    FrameCaps (((m.set y ⟨true, none⟩).set x ⟨oa, some a⟩).set z ⟨ob, some b⟩) D w := by
  obtain ⟨hP, hPt⟩ := h y o _ hyD hvy
  have hgood : ∀ u, Sub u (.pair a b) → ∀ m1 : Mem, (∀ x' t, m1.st x' = some ⟨true, some t⟩ →
      m.st x' = some ⟨true, some t⟩ ∨ Sub t (.pair a b)) → LiveGood m1 w u := by
    intro u hu m1 hob
    refine ⟨hP.sub hu, fun c hc x' t n hx' hsn hnd => ?_⟩
    rcases hob x' t hx' with hx'' | hst
    · exact hPt c (Sub.trans hc hu) x' t n hx'' hsn hnd
    · exact hP.sub (Sub.trans hsn hst)
  have hob : ∀ x' t, (((m.set y ⟨true, none⟩).set x ⟨oa, some a⟩).set z ⟨ob, some b⟩).st x' =
      some ⟨true, some t⟩ → m.st x' = some ⟨true, some t⟩ ∨ Sub t (.pair a b) := by
    intro x' t hx'
    by_cases e1 : x' = z
    · subst e1; simp [Mem.set, upd] at hx'; obtain ⟨-, rfl⟩ := hx'; exact Or.inr (Sub.snd (Sub.refl _))
    by_cases e2 : x' = x
    · subst e2; simp [Mem.set, upd, e1] at hx'; obtain ⟨-, rfl⟩ := hx'; exact Or.inr (Sub.fst (Sub.refl _))
    by_cases e3 : x' = y
    · subst e3; simp [Mem.set, upd, e1, e2] at hx'
    · simp [Mem.set, upd, e1, e2, e3] at hx'; exact Or.inl hx'
  intro v o1 V hvD hs
  by_cases e1 : v = z
  · subst e1; simp [Mem.set, upd] at hs; obtain ⟨-, rfl⟩ := hs
    exact hgood _ (Sub.snd (Sub.refl _)) _ hob
  by_cases e2 : v = x
  · subst e2; simp [Mem.set, upd, e1] at hs; obtain ⟨-, rfl⟩ := hs
    exact hgood _ (Sub.fst (Sub.refl _)) _ hob
  by_cases e3 : v = y
  · subst e3; simp [Mem.set, upd, e1, e2] at hs
  simp [Mem.set, upd, e1, e2, e3] at hs
  obtain ⟨h1, h2⟩ := h v o1 V hvD hs
  refine ⟨h1, fun c hc x' t n hx' hsn hnd => ?_⟩
  rcases hob x' t hx' with hx'' | hst
  · exact h2 c hc x' t n hx'' hsn hnd
  · exact hP.sub (Sub.trans hsn hst)


/-- **A leaf step keeps `HeldZ`**: its borrowed parameters are old ones, the
    new statement's running scopes bind fresh names, its killable names are
    the old statement's or fresh, it opens no catch frame, and the store keeps
    the frame clause wherever the statement names nothing of the domain. -/
theorem HeldZ.leaf {m m' : Mem} {Γ Γ' : Ctx} {Z : Var → List Var} {s s' : Stmt}
    (hz : HeldZ m Γ Z s) (hsp : s.spine = []) (hcf : s'.catchFrames = [])
    (hnv : m.nv ≤ m'.nv)
    (hrb : ∀ p E, Γ' p = some E → E.mode = .rootb → Γ p = some E)
    (hsp' : ∀ v ∈ s'.spine, Γ v = none)
    (hkv : ∀ v ∈ s'.killVars, v ∈ s.killVars ∨ m.nv ≤ v)
    (hc : ∀ p E w, Γ p = some E → E.mode = .rootb → Watch E (Z p) w →
      (∀ v ∈ s.killVars, v ∉ Z p) → FrameCaps m (Z p) w → FrameCaps m' (Z p) w) :
    HeldZ m' Γ' Z s' where
  caps p E hp hm w hW := by
    have h0 := hrb p E hp hm
    exact hc p E w h0 hm hW (fun v hv => hz.reach p E h0 hm v (by rw [Stmt.under_off (by simp [hsp])]; exact hv))
      (hz.caps p E h0 hm w hW)
  reach p E hp hm v hv hvZ := by
    have h0 := hrb p E hp hm
    have hps : p ∉ s'.spine := fun h => by rw [hsp' p h] at h0; cases h0
    rw [Stmt.under_off hps] at hv
    rcases hkv v hv with h | h
    · exact hz.reach p E h0 hm v (by rw [Stmt.under_off (by simp [hsp])]; exact h) hvZ
    · exact Nat.lt_irrefl _ (Nat.lt_of_le_of_lt h (hz.bound p E h0 hm v hvZ))
  bound p E hp hm v hv := Nat.lt_of_lt_of_le (hz.bound p E (hrb p E hp hm) hm v hv) hnv
  frames x m0 b h := by rw [hcf] at h; cases h


/-- The frame lists a step keeps: every old borrowed parameter's. -/
def ZKeep (Γ : Ctx) (Z Z' : Var → List Var) : Prop :=
  ∀ p E, Γ p = some E → E.mode = .rootb → Z' p = Z p

theorem ZKeep.refl (Γ : Ctx) (Z : Var → List Var) : ZKeep Γ Z Z := fun _ _ _ _ => rfl


/-- `HeldZ` in a context whose borrowed parameters are old ones (a weaker
    context, a cleaned one). -/
theorem HeldZ.of_rootb {m : Mem} {Γ Γ' : Ctx} {Z : Var → List Var} {s : Stmt} (hz : HeldZ m Γ Z s)
    (hrb : ∀ p E, Γ' p = some E → E.mode = .rootb → Γ p = some E) : HeldZ m Γ' Z s where
  caps p E hp hm := hz.caps p E (hrb p E hp hm) hm
  reach p E hp hm := hz.reach p E (hrb p E hp hm) hm
  bound p E hp hm := hz.bound p E (hrb p E hp hm) hm
  frames x m0 b hx p E hp hm := hz.frames x m0 b hx p E (hrb p E hp hm) hm

/-- ... and the frame lists kept, read back. -/
theorem ZKeep.back {Γ Γ0 : Ctx} {Z Z' : Var → List Var} (h : ZKeep Γ0 Z Z')
    (hrb : ∀ p E, Γ p = some E → E.mode = .rootb → ∃ E', Γ0 p = some E' ∧ E'.mode = .rootb) :
    ZKeep Γ Z Z' := fun p E hp hm => by
  obtain ⟨E', h', hm'⟩ := hrb p E hp hm
  exact h p E' h' hm'

/-- `HeldZ` at another statement with no running scope, whose killable
    names and catch frames are among the first one's. -/
theorem HeldZ.restmt {m : Mem} {Γ : Ctx} {Z : Var → List Var} {s s' : Stmt} (hz : HeldZ m Γ Z s)
    (hsp : s.spine = []) (hsp' : s'.spine = [])
    (hkv : ∀ v ∈ s'.killVars, v ∈ s.killVars)
    (hcf : ∀ c ∈ s'.catchFrames, c ∈ s.catchFrames) : HeldZ m Γ Z s' where
  caps := hz.caps
  reach p E hp hm v hv := by
    rw [Stmt.under_off (by simp [hsp'])] at hv
    exact hz.reach p E hp hm v (by rw [Stmt.under_off (by simp [hsp])]; exact hkv v hv)
  bound := hz.bound
  frames x m0 b hx := hz.frames x m0 b (hcf _ hx)


/-- A source statement runs no catch frame. -/
theorem Stmt.catchFrames_src {s : Stmt} (hs : s.src = true) : s.catchFrames = [] := by
  induction s <;> simp_all [Stmt.src, Stmt.catchFrames]


/-- `HeldZ` at `a ; b` from `a`'s, where `b`'s names avoid the frame lists
    of the parameters off `a`'s spine. -/
theorem HeldZ.seqOut {m : Mem} {Γ : Ctx} {Z : Var → List Var} {a b : Stmt} (hz : HeldZ m Γ Z a)
    (hb : ∀ p E, Γ p = some E → E.mode = .rootb → p ∉ a.spine → ∀ v ∈ b.killVars, v ∉ Z p) :
    HeldZ m Γ Z (.seq a b) where
  caps := hz.caps
  reach p E hp hm v hv := by
    by_cases hpa : p ∈ a.spine
    · simp only [Stmt.under, hpa, ↓reduceIte] at hv
      exact hz.reach p E hp hm v hv
    · simp only [Stmt.under, hpa, ↓reduceIte, Stmt.killVars, List.mem_append] at hv
      rcases hv with hv | hv
      · exact hz.reach p E hp hm v (by rw [Stmt.under_off hpa]; exact hv)
      · exact hb p E hp hm hpa v hv
  bound := hz.bound
  frames x m0 b hx := hz.frames x m0 b (by simpa [Stmt.catchFrames] using hx)


/-- **The node a binding of the frame reaches** (itself, or through its
    handle) is clean. -/
theorem FrameCaps.nodeOf {m : Mem} {D : List Var} {w x o : Var} {T : Val} {t : Ty} {c d : Nat}
    {es : List Val} (h : FrameCaps m D w) (hxD : x ∉ D) (hno : NodeOf m x o T t c d es) :
    ValCapsInp (.node t c d es) w := by
  obtain ⟨_, _, ho, hor⟩ := hno
  rcases hor with ⟨rfl, rfl⟩ | ⟨hsx, hs⟩
  · exact (h _ true _ hxD ho).1
  · exact (h x false _ hxD hsx).2 c (Sub.refl _) o T _ ho hs ⟨t, d, es, rfl⟩


/-- `HeldZ` across a store change that keeps the frame clause everywhere. -/
theorem HeldZ.mapCaps {m m' : Mem} {Γ : Ctx} {Z : Var → List Var} {s : Stmt} (hz : HeldZ m Γ Z s)
    (hc : ∀ D w, FrameCaps m D w → FrameCaps m' D w) (hnv : m.nv ≤ m'.nv) : HeldZ m' Γ Z s where
  caps p E hp hm w hW := hc _ _ (hz.caps p E hp hm w hW)
  reach := hz.reach
  bound p E hp hm v hv := Nat.lt_of_lt_of_le (hz.bound p E hp hm v hv) hnv
  frames := hz.frames


/-- `HeldZ` at the end of a statement (`skip`): the clause, carried by the
    store change, at old borrowed parameters. -/
theorem HeldZ.toSkip {m m' : Mem} {Γ Γ' : Ctx} {Z : Var → List Var} {s : Stmt} (hz : HeldZ m Γ Z s)
    (hrb : ∀ p E, Γ' p = some E → E.mode = .rootb → Γ p = some E)
    (hc : ∀ D w, FrameCaps m D w → FrameCaps m' D w) (hnv : m.nv ≤ m'.nv) : HeldZ m' Γ' Z .skip where
  caps p E hp hm w hW := hc _ _ (hz.caps p E (hrb p E hp hm) hm w hW)
  reach _ _ _ _ v hv := by simp [Stmt.under, Stmt.killVars] at hv
  bound p E hp hm v hv := Nat.lt_of_lt_of_le (hz.bound p E (hrb p E hp hm) hm v hv) hnv
  frames x m0 b h := by simp [Stmt.catchFrames] at h



/-- `HeldZ` at `a` from `a ; b`'s. -/
theorem HeldZ.seqIn {m : Mem} {Γ : Ctx} {Z : Var → List Var} {a b : Stmt} (hz : HeldZ m Γ Z (.seq a b)) :
    HeldZ m Γ Z a where
  caps := hz.caps
  reach p E hp hm v hv := by
    by_cases hpa : p ∈ a.spine
    · exact hz.reach p E hp hm v (by simp only [Stmt.under, hpa, ↓reduceIte]; exact hv)
    · rw [Stmt.under_off hpa] at hv
      exact hz.reach p E hp hm v (by simp [Stmt.under, hpa, Stmt.killVars, hv])
  bound := hz.bound
  frames x m0 b hx := hz.frames x m0 b (by simpa [Stmt.catchFrames] using hx)


theorem HeldZ.scopeIn {m : Mem} {Γ : Ctx} {Z : Var → List Var} {k : Stmt} {x : Var}
    (hz : HeldZ m Γ Z (.scope x k)) : HeldZ m Γ Z k where
  caps := hz.caps
  reach p E hp hm v hv := by
    by_cases hpk : p ∈ k.spine
    · exact hz.reach p E hp hm v (by simp only [Stmt.under, hpk, ↓reduceIte]; exact hv)
    · rw [Stmt.under_off hpk] at hv
      exact hz.reach p E hp hm v (by simp [Stmt.under, hpk, Stmt.killVars, hv])
  bound := hz.bound
  frames x m0 b hx := hz.frames x m0 b (by simp [Stmt.catchFrames, hx])

theorem HeldZ.scopeDIn {m : Mem} {Γ : Ctx} {Z : Var → List Var} {k : Stmt} {x : Var} {f : Nat}
    (hz : HeldZ m Γ Z (.scopeD x f k)) : HeldZ m Γ Z k where
  caps := hz.caps
  reach p E hp hm v hv := by
    by_cases hpk : p ∈ k.spine
    · exact hz.reach p E hp hm v (by simp only [Stmt.under, hpk, ↓reduceIte]; exact hv)
    · rw [Stmt.under_off hpk] at hv
      exact hz.reach p E hp hm v (by simp [Stmt.under, hpk, Stmt.killVars, hv])
  bound := hz.bound
  frames x m0 b hx := hz.frames x m0 b (by simp [Stmt.catchFrames, hx])

theorem HeldZ.scopeLIn {m : Mem} {Γ : Ctx} {Z : Var → List Var} {k : Stmt} {kk : Nat} {t : Ty} {x : Var}
    (hz : HeldZ m Γ Z (.scopeL kk t x k)) : HeldZ m Γ Z k where
  caps := hz.caps
  reach p E hp hm v hv := by
    by_cases hpk : p ∈ k.spine
    · exact hz.reach p E hp hm v (by simp only [Stmt.under, hpk, ↓reduceIte]; exact hv)
    · rw [Stmt.under_off hpk] at hv
      exact hz.reach p E hp hm v (by simp [Stmt.under, hpk, Stmt.killVars, hv])
  bound := hz.bound
  frames x m0 b hx := hz.frames x m0 b (by simp [Stmt.catchFrames, hx])

theorem HeldZ.frozenIn {m : Mem} {Γ : Ctx} {Z : Var → List Var} {k : Stmt} {z io : List Var}
    (hz : HeldZ m Γ Z (.frozen z io k)) : HeldZ m Γ Z k where
  caps := hz.caps
  reach p E hp hm v hv := by
    by_cases hpk : p ∈ k.spine
    · exact hz.reach p E hp hm v (by simp only [Stmt.under, hpk, ↓reduceIte]; exact hv)
    · rw [Stmt.under_off hpk] at hv
      exact hz.reach p E hp hm v (by simp [Stmt.under, hpk, Stmt.killVars, hv])
  bound := hz.bound
  frames x m0 b hx := hz.frames x m0 b (by simp [Stmt.catchFrames, hx])

theorem HeldZ.blockIn {m : Mem} {Γ : Ctx} {Z : Var → List Var} {k : Stmt} 
    (hz : HeldZ m Γ Z (.block k)) : HeldZ m Γ Z k where
  caps := hz.caps
  reach p E hp hm v hv := by
    by_cases hpk : p ∈ k.spine
    · exact hz.reach p E hp hm v (by simp only [Stmt.under, hpk, ↓reduceIte]; exact hv)
    · rw [Stmt.under_off hpk] at hv
      exact hz.reach p E hp hm v (by simp [Stmt.under, hpk, Stmt.killVars, hv])
  bound := hz.bound
  frames x m0 b hx := hz.frames x m0 b (by simp [Stmt.catchFrames, hx])

/-- AGORA-1058: `HeldZ` inside an element's frame. -/
theorem HeldZ.giveIn {m : Mem} {Γ : Ctx} {Z : Var → List Var} {k : Stmt} {w x : Var} {n : Nat}
    (hz : HeldZ m Γ Z (.give w n x k)) : HeldZ m Γ Z k where
  caps := hz.caps
  reach p E hp hm v hv := by
    by_cases hpk : p ∈ k.spine
    · exact hz.reach p E hp hm v (by simp only [Stmt.under, hpk, ↓reduceIte]; exact hv)
    · rw [Stmt.under_off hpk] at hv
      exact hz.reach p E hp hm v (by simp [Stmt.under, hpk, Stmt.killVars, hv])
  bound := hz.bound
  frames x m0 b hx := hz.frames x m0 b (by simp [Stmt.catchFrames, hx])

theorem HeldZ.catchRIn {m : Mem} {Γ : Ctx} {Z : Var → List Var} {k : Stmt} {x : Var} {m0 : Mem}
    (hz : HeldZ m Γ Z (.catchR x m0 k)) : HeldZ m Γ Z k where
  caps := hz.caps
  reach p E hp hm v hv := by
    by_cases hpk : p ∈ k.spine
    · exact hz.reach p E hp hm v (by simp only [Stmt.under, hpk, ↓reduceIte]; exact hv)
    · rw [Stmt.under_off hpk] at hv
      exact hz.reach p E hp hm v (by simp [Stmt.under, hpk, Stmt.killVars, hv])
  bound := hz.bound
  frames x m0 b hx := hz.frames x m0 b (by simp [Stmt.catchFrames, hx])


theorem HeldZ.scopeOut {m : Mem} {Γ : Ctx} {Z : Var → List Var} {k : Stmt} {x : Var}
    (hz : HeldZ m Γ Z k)
    (hx : ∀ p E, Γ p = some E → E.mode = .rootb → p ∉ k.spine → x ∉ Z p) : HeldZ m Γ Z (.scope x k) where
  caps := hz.caps
  reach p E hp hm v hv := by
    by_cases hpk : p ∈ k.spine
    · simp only [Stmt.under, hpk, ↓reduceIte] at hv
      exact hz.reach p E hp hm v hv
    · simp only [Stmt.under, hpk, ↓reduceIte, Stmt.killVars, List.mem_cons] at hv
      rcases hv with rfl | hv
      · exact hx p E hp hm hpk
      · exact hz.reach p E hp hm v (by rw [Stmt.under_off hpk]; exact hv)
  bound := hz.bound
  frames x0 m1 b0 hx0 := hz.frames x0 m1 b0 (by simpa [Stmt.catchFrames] using hx0)

theorem HeldZ.scopeDOut {m : Mem} {Γ : Ctx} {Z : Var → List Var} {k : Stmt} {x : Var} {f : Nat}
    (hz : HeldZ m Γ Z k)
    (hx : ∀ p E, Γ p = some E → E.mode = .rootb → p ∉ k.spine → x ∉ Z p) : HeldZ m Γ Z (.scopeD x f k) where
  caps := hz.caps
  reach p E hp hm v hv := by
    by_cases hpk : p ∈ k.spine
    · simp only [Stmt.under, hpk, ↓reduceIte] at hv
      exact hz.reach p E hp hm v hv
    · simp only [Stmt.under, hpk, ↓reduceIte, Stmt.killVars, List.mem_cons] at hv
      rcases hv with rfl | hv
      · exact hx p E hp hm hpk
      · exact hz.reach p E hp hm v (by rw [Stmt.under_off hpk]; exact hv)
  bound := hz.bound
  frames x0 m1 b0 hx0 := hz.frames x0 m1 b0 (by simpa [Stmt.catchFrames] using hx0)

theorem HeldZ.scopeLOut {m : Mem} {Γ : Ctx} {Z : Var → List Var} {k : Stmt} {kk : Nat} {t : Ty} {x : Var}
    (hz : HeldZ m Γ Z k)
    (hx : ∀ p E, Γ p = some E → E.mode = .rootb → p ∉ k.spine → x ∉ Z p) : HeldZ m Γ Z (.scopeL kk t x k) where
  caps := hz.caps
  reach p E hp hm v hv := by
    by_cases hpk : p ∈ k.spine
    · simp only [Stmt.under, hpk, ↓reduceIte] at hv
      exact hz.reach p E hp hm v hv
    · simp only [Stmt.under, hpk, ↓reduceIte, Stmt.killVars, List.mem_cons] at hv
      rcases hv with rfl | hv
      · exact hx p E hp hm hpk
      · exact hz.reach p E hp hm v (by rw [Stmt.under_off hpk]; exact hv)
  bound := hz.bound
  frames x0 m1 b0 hx0 := hz.frames x0 m1 b0 (by simpa [Stmt.catchFrames] using hx0)

theorem HeldZ.frozenOut {m : Mem} {Γ : Ctx} {Z : Var → List Var} {k : Stmt} {z io : List Var}
    (hz : HeldZ m Γ Z k) : HeldZ m Γ Z (.frozen z io k) where
  caps := hz.caps
  reach p E hp hm v hv := by
    by_cases hpk : p ∈ k.spine
    · simp only [Stmt.under, hpk, ↓reduceIte] at hv
      exact hz.reach p E hp hm v hv
    · simp only [Stmt.under, hpk, ↓reduceIte, Stmt.killVars] at hv
      exact hz.reach p E hp hm v (by rw [Stmt.under_off hpk]; exact hv)
  bound := hz.bound
  frames x0 m1 b0 hx0 := hz.frames x0 m1 b0 (by simpa [Stmt.catchFrames] using hx0)

theorem HeldZ.blockOut {m : Mem} {Γ : Ctx} {Z : Var → List Var} {k : Stmt} 
    (hz : HeldZ m Γ Z k) : HeldZ m Γ Z (.block k) where
  caps := hz.caps
  reach p E hp hm v hv := by
    by_cases hpk : p ∈ k.spine
    · simp only [Stmt.under, hpk, ↓reduceIte] at hv
      exact hz.reach p E hp hm v hv
    · simp only [Stmt.under, hpk, ↓reduceIte, Stmt.killVars] at hv
      exact hz.reach p E hp hm v (by rw [Stmt.under_off hpk]; exact hv)
  bound := hz.bound
  frames x0 m1 b0 hx0 := hz.frames x0 m1 b0 (by simpa [Stmt.catchFrames] using hx0)

/-- AGORA-1058: `HeldZ` at an element's frame from its body's, where the
    frame's two names avoid the frame lists of the parameters off the
    body's spine (as `seqOut` asks of what follows). -/
theorem HeldZ.giveOut {m : Mem} {Γ : Ctx} {Z : Var → List Var} {k : Stmt} {w x : Var} {n : Nat}
    (hz : HeldZ m Γ Z k)
    (hx : ∀ p E, Γ p = some E → E.mode = .rootb → p ∉ k.spine → w ∉ Z p ∧ x ∉ Z p) :
    HeldZ m Γ Z (.give w n x k) where
  caps := hz.caps
  reach p E hp hm v hv := by
    by_cases hpk : p ∈ k.spine
    · simp only [Stmt.under, hpk, ↓reduceIte] at hv
      exact hz.reach p E hp hm v hv
    · simp only [Stmt.under, hpk, ↓reduceIte, Stmt.killVars, List.mem_cons] at hv
      rcases hv with rfl | rfl | hv
      · exact (hx p E hp hm hpk).1
      · exact (hx p E hp hm hpk).2
      · exact hz.reach p E hp hm v (by rw [Stmt.under_off hpk]; exact hv)
  bound := hz.bound
  frames x0 m1 b0 hx0 := hz.frames x0 m1 b0 (by simpa [Stmt.catchFrames] using hx0)

theorem HeldZ.catchROut {m : Mem} {Γ : Ctx} {Z : Var → List Var} {k : Stmt} {x : Var} {m0 : Mem}
    (hz : HeldZ m Γ Z k)
    (hx : ∀ p E, Γ p = some E → E.mode = .rootb → p ∉ k.spine → x ∉ Z p)
    (hfr : ∀ p E, Γ p = some E → E.mode = .rootb → p ∉ k.spine → p < m0.nv → ∀ w, Watch E (Z p) w →
      FrameCaps (m0.set x ⟨false, some (.int 1)⟩) (Z p) w) : HeldZ m Γ Z (.catchR x m0 k) where
  caps := hz.caps
  reach p E hp hm v hv := by
    by_cases hpk : p ∈ k.spine
    · simp only [Stmt.under, hpk, ↓reduceIte] at hv
      exact hz.reach p E hp hm v hv
    · simp only [Stmt.under, hpk, ↓reduceIte, Stmt.killVars, List.mem_cons] at hv
      rcases hv with rfl | hv
      · exact hx p E hp hm hpk
      · exact hz.reach p E hp hm v (by rw [Stmt.under_off hpk]; exact hv)
  bound := hz.bound
  frames x0 m1 b0 hx0 := by
    simp only [Stmt.catchFrames, List.mem_cons] at hx0
    rcases hx0 with h | h
    · cases h; exact hfr
    · exact hz.frames x0 m1 b0 h


theorem HeldZ.rbindIn {m : Mem} {Γ : Ctx} {Z : Var → List Var} {k : Stmt} {q : Var}
    (hz : HeldZ m Γ Z (.rbind q k)) (hq : q ∉ k.spine) : HeldZ m Γ Z k where
  caps := hz.caps
  reach p E hp hm v hv := by
    by_cases hpq : q = p
    · subst hpq
      rw [Stmt.under_off hq] at hv
      exact hz.reach q E hp hm v (by simp only [Stmt.under, ↓reduceIte]; exact hv)
    · by_cases hpk : p ∈ k.spine
      · exact hz.reach p E hp hm v (by simp only [Stmt.under, hpq, hpk, ↓reduceIte]; exact hv)
      · rw [Stmt.under_off hpk] at hv
        exact hz.reach p E hp hm v (by simp [Stmt.under, hpq, hpk, Stmt.killVars, hv])
  bound := hz.bound
  frames x m0 b hx := hz.frames x m0 b (by simp [Stmt.catchFrames, hx])

theorem HeldZ.rbindOut {m : Mem} {Γ : Ctx} {Z : Var → List Var} {k : Stmt} {q : Var}
    (hz : HeldZ m Γ Z k) (hq : q ∉ k.spine)
    (hx : ∀ p E, Γ p = some E → E.mode = .rootb → p ≠ q → p ∉ k.spine → q ∉ Z p) :
    HeldZ m Γ Z (.rbind q k) where
  caps := hz.caps
  reach p E hp hm v hv := by
    by_cases hpq : q = p
    · subst hpq
      simp only [Stmt.under, ↓reduceIte] at hv
      exact hz.reach q E hp hm v (by rw [Stmt.under_off hq]; exact hv)
    · by_cases hpk : p ∈ k.spine
      · simp only [Stmt.under, hpq, hpk, ↓reduceIte] at hv
        exact hz.reach p E hp hm v hv
      · simp only [Stmt.under, hpq, hpk, ↓reduceIte, Stmt.killVars, List.mem_cons] at hv
        rcases hv with rfl | hv
        · exact hx p E hp hm (Ne.symm hpq) hpk
        · exact hz.reach p E hp hm v (by rw [Stmt.under_off hpk]; exact hv)
  bound := hz.bound
  frames x m0 b hx := hz.frames x m0 b (by simpa [Stmt.catchFrames] using hx)


/-- ... where the spines, if any, bind no borrowed parameter. -/
theorem HeldZ.leafR {m m' : Mem} {Γ Γ' : Ctx} {Z : Var → List Var} {s s' : Stmt}
    (hz : HeldZ m Γ Z s) (hsp : ∀ p E, Γ p = some E → E.mode = .rootb → p ∉ s.spine)
    (hcf : s'.catchFrames = []) (hnv : m.nv ≤ m'.nv)
    (hrb : ∀ p E, Γ' p = some E → E.mode = .rootb → Γ p = some E)
    (hsp' : ∀ p E, Γ p = some E → E.mode = .rootb → p ∉ s'.spine)
    (hkv : ∀ v ∈ s'.killVars, v ∈ s.killVars ∨ m.nv ≤ v)
    (hc : ∀ D w, FrameCaps m D w → FrameCaps m' D w) : HeldZ m' Γ' Z s' where
  caps p E hp hm w hW := hc _ _ (hz.caps p E (hrb p E hp hm) hm w hW)
  reach p E hp hm v hv hvZ := by
    have h0 := hrb p E hp hm
    rw [Stmt.under_off (hsp' p E h0 hm)] at hv
    rcases hkv v hv with h | h
    · exact hz.reach p E h0 hm v (by rw [Stmt.under_off (hsp p E h0 hm)]; exact h) hvZ
    · exact Nat.lt_irrefl _ (Nat.lt_of_le_of_lt h (hz.bound p E h0 hm v hvZ))
  bound p E hp hm v hv := Nat.lt_of_lt_of_le (hz.bound p E (hrb p E hp hm) hm v hv) hnv
  frames x m0 b h := by rw [hcf] at h; cases h


/-- An exit taken keeps `HeldZ`: what runs then is part of what ran. -/
theorem ExitAt.under_kv {s e : Stmt} {n : Nat} (he : ExitAt s n e) :
    ∀ p, ∀ v ∈ (e.under p).killVars, v ∈ (s.under p).killVars := by
  induction he with
  | exit => intro p v hv; simp [Stmt.under, Stmt.killVars] at hv
  | @seq a b e n h ih =>
    intro p v hv
    by_cases hpa : p ∈ a.spine
    · simp only [Stmt.under, hpa, ↓reduceIte]; exact ih p v hv
    · have := ih p v hv
      rw [Stmt.under_off hpa] at this
      simp [Stmt.under, hpa, Stmt.killVars, this]
  | @scope x s e n h ih =>
    intro p v hv
    have hsp := h.spine
    by_cases hps : p ∈ s.spine
    · have hpe : p ∈ e.spine := hsp ▸ hps
      simp only [Stmt.under, hpe, hps, ↓reduceIte] at hv ⊢; exact ih p v hv
    · have hpe : p ∉ e.spine := hsp ▸ hps
      simp only [Stmt.under, hpe, hps, ↓reduceIte, Stmt.killVars, List.mem_cons] at hv ⊢
      rcases hv with h1 | h1
      · exact Or.inl h1
      · exact Or.inr (h.killVars v h1)
  | @scopeD x f s e n h ih =>
    intro p v hv
    have hsp := h.spine
    by_cases hps : p ∈ s.spine
    · have hpe : p ∈ e.spine := hsp ▸ hps
      simp only [Stmt.under, hpe, hps, ↓reduceIte] at hv ⊢; exact ih p v hv
    · have hpe : p ∉ e.spine := hsp ▸ hps
      simp only [Stmt.under, hpe, hps, ↓reduceIte, Stmt.killVars, List.mem_cons] at hv ⊢
      rcases hv with h1 | h1
      · exact Or.inl h1
      · exact Or.inr (h.killVars v h1)
  | @block s e n h ih =>
    intro p v hv
    by_cases hps : p ∈ s.spine
    · simp only [Stmt.under, hps, ↓reduceIte]; exact ih p v hv
    · have := ih p v hv
      rw [Stmt.under_off hps] at this
      simp [Stmt.under, hps, Stmt.killVars, this]
  | @give w x k s e n h ih =>
    intro p v hv
    have hsp := h.spine
    by_cases hps : p ∈ s.spine
    · have hpe : p ∈ e.spine := hsp ▸ hps
      simp only [Stmt.under, hpe, hps, ↓reduceIte] at hv ⊢; exact ih p v hv
    · have hpe : p ∉ e.spine := hsp ▸ hps
      simp only [Stmt.under, hpe, hps, ↓reduceIte, Stmt.killVars, List.mem_cons] at hv ⊢
      rcases hv with h1 | h1 | h1
      · exact Or.inl h1
      · exact Or.inr (Or.inl h1)
      · exact Or.inr (Or.inr (h.killVars v h1))

theorem ExitAt.catchFrames_sub {s e : Stmt} {n : Nat} (he : ExitAt s n e) :
    ∀ c ∈ e.catchFrames, c ∈ s.catchFrames := by
  induction he with
  | exit => intro c hc; simp [Stmt.catchFrames] at hc
  | seq _ ih => intro c hc; simpa [Stmt.catchFrames] using ih c hc
  | scope _ ih => intro c hc; simpa [Stmt.catchFrames] using ih c (by simpa [Stmt.catchFrames] using hc)
  | scopeD _ ih => intro c hc; simpa [Stmt.catchFrames] using ih c (by simpa [Stmt.catchFrames] using hc)
  | block _ ih => intro c hc; simpa [Stmt.catchFrames] using ih c hc
  | give _ ih => intro c hc; simpa [Stmt.catchFrames] using ih c (by simpa [Stmt.catchFrames] using hc)

theorem HeldZ.exitAt {m : Mem} {Γ : Ctx} {Z : Var → List Var} {s e : Stmt} {n : Nat} (hz : HeldZ m Γ Z s)
    (he : ExitAt s n e) : HeldZ m Γ Z e where
  caps := hz.caps
  reach p E hp hm v hv := hz.reach p E hp hm v (he.under_kv p v hv)
  bound := hz.bound
  frames x m0 b hx := hz.frames x m0 b (he.catchFrames_sub _ hx)


/-- What runs under a parameter's `rbind` is part of the statement: its
    killable names are the statement's. -/
theorem Stmt.under_kv_sub (p : Var) : ∀ (s : Stmt), ∀ v ∈ (s.under p).killVars, v ∈ s.killVars := by
  intro s
  induction s with
  | seq a b iha _ =>
    intro v hv; simp only [Stmt.under] at hv; split at hv
    · simp [Stmt.killVars, iha v hv]
    · exact hv
  | scope x k ih =>
    intro v hv; simp only [Stmt.under] at hv; split at hv
    · simp [Stmt.killVars, ih v hv]
    · exact hv
  | scopeD x f k ih =>
    intro v hv; simp only [Stmt.under] at hv; split at hv
    · simp [Stmt.killVars, ih v hv]
    · exact hv
  | rbind q k ih =>
    intro v hv; simp only [Stmt.under] at hv; split at hv
    · simp [Stmt.killVars, hv]
    · split at hv
      · simp [Stmt.killVars, ih v hv]
      · exact hv
  | frozen z io k ih =>
    intro v hv; simp only [Stmt.under] at hv; split at hv
    · simp [Stmt.killVars, ih v hv]
    · exact hv
  | catchR x m0 k ih =>
    intro v hv; simp only [Stmt.under] at hv; split at hv
    · simp [Stmt.killVars, ih v hv]
    · exact hv
  | scopeL kk t x k ih =>
    intro v hv; simp only [Stmt.under] at hv; split at hv
    · simp [Stmt.killVars, ih v hv]
    · exact hv
  | block k ih =>
    intro v hv; simp only [Stmt.under] at hv; split at hv
    · simp [Stmt.killVars, ih v hv]
    · exact hv
  | give _ _ _ k ih =>
    intro v hv; simp only [Stmt.under] at hv; split at hv
    · simp [Stmt.killVars, ih v hv]
    · exact hv
  | _ => intro v hv; simpa [Stmt.under] using hv


/-- `HeldZ` at a call through a package's run-time form, from the call's:
    the environment's binding `e`, `rbind` around the body and watching
    nothing, inside the frozen frame of what the call lends. -/
theorem HeldZ.frozenRbind {m : Mem} {Γ : Ctx} {Z : Var → List Var} {x e : Var} {H0 : List Var} {b k : Stmt}
    (hz : HeldZ m Γ Z (.scope x (.seq b k))) (hZe : Z e = []) (heb : e ∉ b.spine)
    (he : ∀ p E, Γ p = some E → E.mode = .rootb → p ∉ b.spine → e ∉ Z p) :
    HeldZ m Γ Z (.scope x (.seq (.frozen H0 [] (.rbind e b)) k)) where
  caps := hz.caps
  reach p E hp hm v hv := by
    by_cases hpb : p ∈ b.spine
    · have hpe : e ≠ p := fun h => heb (h ▸ hpb)
      have h1 : (Stmt.scope x (.seq (.frozen H0 [] (.rbind e b)) k)).under p = b.under p := by
        simp [Stmt.under, Stmt.spine, hpb, hpe]
      have h2 : (Stmt.scope x (.seq b k)).under p = b.under p := by
        simp [Stmt.under, Stmt.spine, hpb]
      rw [h1] at hv
      exact hz.reach p E hp hm v (by rw [h2]; exact hv)
    · by_cases hpe : e = p
      · subst hpe; rw [hZe]; exact fun h => by cases h
      · have h1 : (Stmt.scope x (.seq (.frozen H0 [] (.rbind e b)) k)).under p =
            .scope x (.seq (.frozen H0 [] (.rbind e b)) k) := by
          simp [Stmt.under, Stmt.spine, hpb, Ne.symm hpe]
        have h2 : (Stmt.scope x (.seq b k)).under p = .scope x (.seq b k) := by
          simp [Stmt.under, Stmt.spine, hpb]
        rw [h1] at hv
        simp only [Stmt.killVars, List.mem_cons, List.mem_append] at hv
        rcases hv with rfl | (rfl | hv) | hv
        · exact hz.reach p E hp hm _ (by rw [h2]; simp [Stmt.killVars])
        · exact he p E hp hm hpb
        · exact hz.reach p E hp hm v (by rw [h2]; simp [Stmt.killVars, hv])
        · exact hz.reach p E hp hm v (by rw [h2]; simp [Stmt.killVars, hv])
  bound := hz.bound
  frames x0 m0 b0 hx := hz.frames x0 m0 b0 (by simpa [Stmt.catchFrames] using hx)


/-- AGORA-937 B4: the frame clause holds at some frame lists. -/
def HZ (m : Mem) (Γ : Ctx) (s : Stmt) : Prop := ∃ Z, HeldZ m Γ Z s

/-- ... at a store with the same slots (a sweep's). -/
theorem HZ.of_st {m m' : Mem} {Γ : Ctx} {s : Stmt} (h : HZ m Γ s) (hst : m'.st = m.st) (hnv : m.nv ≤ m'.nv) :
    HZ m' Γ s := by
  obtain ⟨Z, hz⟩ := h
  exact ⟨Z, hz.mapCaps (fun _ _ hc => hc.of_st hst) hnv⟩

theorem HZ.sweepD {m : Mem} {Γ : Ctx} {s : Stmt} (h : HZ m Γ s) : HZ m.sweepD Γ s :=
  h.of_st rfl (Nat.le_refl _)

theorem HZ.sweep {m : Mem} {Γ : Ctx} {s : Stmt} (h : HZ m Γ s) : HZ m.sweep Γ s :=
  h.of_st rfl (Nat.le_refl _)

/-- ... and at a source statement in the empty context: there is no borrowed
    parameter, and no catch frame runs. -/
theorem HZ.empty {m : Mem} {s : Stmt} (hs : s.src = true) : HZ m (fun _ => none) s :=
  ⟨fun _ => [],
    { caps := fun _ _ h => by cases h
      reach := fun _ _ h => by cases h
      bound := fun _ _ h => by cases h
      frames := fun _ _ _ h => by rw [Stmt.catchFrames_src hs] at h; cases h }⟩

end A2
