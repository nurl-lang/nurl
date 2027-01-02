module

public import A2.Typing

@[expose] public section

/-
  A2 — what a well-typed configuration guarantees about memory.

  * Every owned tree is well-formed at its binding's type, its addresses are
    allocated, appear once in it and in no other owner's tree (one owner per
    allocation).
  * Every live borrow reaches, through one of its dependencies, a node of
    its type inside memory that dependency's root holds; every live view
    lies inside the buffer it names.  The views stored inside a value are
    valid through what it holds (`held`).
  * A borrowed parameter's dependencies are frozen at the point of
    execution, so nothing that runs can change what it reaches. There is
    one exception, AGORA-937 route U: a held anchor outside `F`, as
    `StmtT.rbind`'s `AnchoredS` allows. It is a lent `Vec`'s view of memory
    the parameter holds, at a root that the running statement does not kill.
    The proof keeps the anchor while what runs changes the root strictly
    inside its elements.
-/

namespace A2

-- `WFv`, an owned tree of a given type, is in `Semantics.lean` (A3.3: a lock
-- scope gives back only a well-formed payload, `Giveable`).

/-- `v`, a view of element type `s`, is stored in tree `T` of type `τ`. -/
inductive ViewIn : Ty → Val → Ty → Val → Prop
  | here {s : Ty} {d o l : Nat} : ViewIn (.slice s) (.view d o l) s (.view d o l)
  | child {t t' : Ty} {c d : Nat} {es : List Val} {e : Val} {s : Ty} {v : Val} :
      e ∈ es → ViewIn t e s v → ViewIn (.vec t) (.node t' c d es) s v
  | fst {a b : Ty} {x y : Val} {s : Ty} {v : Val} : ViewIn a x s v → ViewIn (.prod a b) (.pair x y) s v
  | snd {a b : Ty} {x y : Val} {s : Ty} {v : Val} : ViewIn b y s v → ViewIn (.prod a b) (.pair x y) s v
  | inl {a b : Ty} {x : Val} {s : Ty} {v : Val} : ViewIn a x s v → ViewIn (.sum a b) (.inl x) s v
  | inr {a b : Ty} {x : Val} {s : Ty} {v : Val} : ViewIn b x s v → ViewIn (.sum a b) (.inr x) s v
  /-- (A3.5b: only a closure whose type may hold views has one in its
      environment; another's holds none, `WFv.pkg`.) -/
  | pkg {fs : List Nat} {te : Ty} {ms : List Nat} {q : Cross} {x : Val} {cs : List (Var × PMode × Ty)} {s : Ty}
      {v : Val} : ViewIn te x s v → q.views = true → ViewIn (.fn ms q) (.pkg fs te ms x cs) s v
  /-- A2-drop.3: a destructor type's values are its inner type's. -/
  | dtor {f : Nat} {t : Ty} {x : Val} {s : Ty} {v : Val} : ViewIn t x s v → ViewIn (.dtor f t) x s v
  /-- AGORA-1187: a recursive type's values are its unfolding's. -/
  | mus {a b : Ty} {x : Val} {s : Ty} {v : Val} : ViewIn (Ty.mus a b).undtor x s v → ViewIn (.mus a b) x s v
  | mup {a b : Ty} {x : Val} {s : Ty} {v : Val} : ViewIn (Ty.mup a b).undtor x s v → ViewIn (.mup a b) x s v

-- `ArcIn`, `ArcBlk`, `ShareFits` and `SharesIn` are in `Semantics.lean` (A3.2's
-- second cut: a lock scope gives back only a payload whose shares fit, `Giveable`).

/-- `SharesIn` over a memory's blocks. -/
def SharesOK (m : Mem) (τ : Ty) (T : Val) : Prop := SharesIn m.blk τ T

/-- A3.2: what a later store keeps of a block, as its holders see it: an
    `arc` block as it was, a `lock` block as a lock block of the same type
    (its payload, which no one reads, may have been checked out or back in).
    Agora #610: a `dead` block as a dead block of the same type (its
    payload, which no one reads either, may have been moved out to its
    destructor's frame, `Step.reap`). -/
def BlkKeep (bl bl' : Blk) : Prop :=
  bl'.ty = bl.ty ∧ bl'.kind = bl.kind ∧ (bl.kind ≠ .lock → bl.kind ≠ .dead → bl' = bl)

theorem BlkKeep.refl (bl : Blk) : BlkKeep bl bl := ⟨rfl, rfl, fun _ _ => rfl⟩

theorem BlkKeep.trans {b1 b2 b3 : Blk} (h1 : BlkKeep b1 b2) (h2 : BlkKeep b2 b3) : BlkKeep b1 b3 :=
  ⟨h2.1.trans h1.1, h2.2.1.trans h1.2.1, fun h h' =>
    (h2.2.2 (by rw [h1.2.1]; exact h) (by rw [h1.2.1]; exact h')).trans (h1.2.2 h h')⟩

/-- What a kept block's holders read is what they read before. -/
theorem BlkKeep.rd {bl bl' : Blk} (h : BlkKeep bl bl') : bl'.rd = bl.rd := by
  obtain ⟨_, hk, ha⟩ := h
  cases hkd : bl.kind with
  | arc => rw [ha (by rw [hkd]; simp) (by rw [hkd]; simp)]
  | view => rw [ha (by rw [hkd]; simp) (by rw [hkd]; simp)]
  | static => rw [ha (by rw [hkd]; simp) (by rw [hkd]; simp)]
  | lock =>
    rw [hkd] at hk
    obtain ⟨t, k, p⟩ := bl; obtain ⟨t', k', p'⟩ := bl'
    simp only at hk hkd; subst hk; subst hkd; rfl
  | dead =>
    rw [hkd] at hk
    obtain ⟨t, k, p⟩ := bl; obtain ⟨t', k', p'⟩ := bl'
    simp only at hk hkd; subst hk; subst hkd; rfl

/-- A3.1: the blocks `B'` keep every block of `B`: a step's blocks only grow
    (`arcNew` adds one); only the sweep at its end removes one.  (A3.2: a
    lock block is kept as a lock block of its type, `BlkKeep`: acquiring
    and releasing it change its payload.) -/
def BlkLe (B B' : Nat → Option Blk) : Prop := ∀ k bl, B k = some bl → ∃ bl', B' k = some bl' ∧ BlkKeep bl bl'

/-- Blocks kept exactly are kept. -/
theorem BlkLe.of_le {B B' : Nat → Option Blk} (h : ∀ k bl, B k = some bl → B' k = some bl) : BlkLe B B' :=
  fun k bl hk => ⟨bl, h k bl hk, BlkKeep.refl bl⟩

theorem BlkLe.refl (B : Nat → Option Blk) : BlkLe B B := BlkLe.of_le fun _ _ h => h

theorem BlkLe.trans {B1 B2 B3 : Nat → Option Blk} (h1 : BlkLe B1 B2) (h2 : BlkLe B2 B3) : BlkLe B1 B3 :=
  fun k bl h => by
    obtain ⟨b2, h2', hk2⟩ := h1 k bl h
    obtain ⟨b3, h3', hk3⟩ := h2 k b2 h2'
    exact ⟨b3, h3', hk2.trans hk3⟩

theorem BlkLe.of_eq {B B' : Nat → Option Blk} (h : B' = B) : BlkLe B B' :=
  BlkLe.of_le fun _ _ hk => by rw [h]; exact hk

/-- A new block at a fresh key keeps every other. -/
theorem BlkLe.fresh {B : Nat → Option Blk} {n : Nat} (h : B n = none) (b : Blk) : BlkLe B (upd B n (some b)) :=
  BlkLe.of_le fun k bl hk => by
    have hne : k ≠ n := fun e => by rw [e, h] at hk; cases hk
    simpa [upd, hne] using hk

/-- An `arc` block is kept as it was ... -/
theorem BlkLe.arc {B B' : Nat → Option Blk} (hb : BlkLe B B') {k : Nat} {t : Ty} {p : Option Val}
    (h : B k = some ⟨t, .arc, p⟩) : B' k = some ⟨t, .arc, p⟩ := by
  obtain ⟨bl', h', hk⟩ := hb k _ h
  rw [h', hk.2.2 (by simp) (by simp)]

/-- ... (A3.3) and so is a view ... -/
theorem BlkLe.view {B B' : Nat → Option Blk} (hb : BlkLe B B') {k : Nat} {t : Ty} {p : Option Val}
    (h : B k = some ⟨t, .view, p⟩) : B' k = some ⟨t, .view, p⟩ := by
  obtain ⟨bl', h', hk⟩ := hb k _ h
  rw [h', hk.2.2 (by simp) (by simp)]

theorem ArcBlk.grow {B B' : Nat → Option Blk} (hb : BlkLe B B') {k : Nat} {t : Ty} {p : Val}
    (h : ArcBlk (B k) t p) : ArcBlk (B' k) t p := by
  rcases h with ⟨hg, h⟩ | ⟨w, k0, p0, hu, hp, h⟩
  · exact Or.inl ⟨hg, hb.arc h⟩
  · exact Or.inr ⟨w, k0, p0, hu, hp, hb.view h⟩

/-- What the holders of a share read of its block is the payload it carries. -/
theorem ArcBlk.rd {b : Option Blk} {t : Ty} {p : Val} (h : ArcBlk b t p) : ∃ bl, b = some bl ∧ bl.rd = p := by
  rcases h with ⟨_, h⟩ | ⟨_, _, _, _, _, h⟩
  · exact ⟨_, h, rfl⟩
  · exact ⟨_, h, rfl⟩

/-- Agora #837: a share that is no read guard's names an `arc` block. -/
theorem ArcBlk.arc {b : Option Blk} {t : Ty} {p : Val} (h : ArcBlk b t p) (ht : t.isGuard = false) :
    b = some ⟨t, .arc, some p⟩ := by
  rcases h with ⟨_, h⟩ | ⟨w, _, _, rfl, _, _⟩
  · exact h
  · cases ht

/-- ... and so does one whose payload is a tree of its type (a view's
    payload is a pair, no tree of a guard's type). -/
theorem ArcBlk.arc_of_wfv {b : Option Blk} {t : Ty} {p : Val} (h : ArcBlk b t p) (hw : WFv t p) :
    b = some ⟨t, .arc, some p⟩ := by
  rcases h with ⟨_, h⟩ | ⟨w, _, _, rfl, rfl, _⟩
  · exact h
  · cases hw

/-- Agora #837: a read guard names a view of its view type, whose payload is
    a share of the lock block and that block's payload; only a guard does. -/
theorem ArcBlk.guard {b : Option Blk} {w : Ty} {p : Val} (h : ArcBlk b (.rguard w) p) :
    b = some ⟨.prod (.lk w) w, .view, some p⟩ ∧ ∃ k0 p0, p = .pair (.lk k0) p0 := by
  rcases h with ⟨h, _⟩ | ⟨w', k0, p0, hu, hp, h⟩
  · cases h
  · cases hu; exact ⟨h, k0, p0, hp⟩

/-- An `arc` block of a type that is no guard's is an `ArcBlk`. -/
theorem ArcBlk.of_arc {b : Option Blk} {t : Ty} {p : Val} (ht : t.isGuard = false)
    (h : b = some ⟨t, .arc, some p⟩) : ArcBlk b t p := Or.inl ⟨ht, h⟩

/-- A view block is named only by a guard's share. -/
theorem ArcBlk.view {b : Option Blk} {t u : Ty} {p : Val} (h : ArcBlk b t p) (hb : b = some ⟨u, .view, some p⟩) :
    ∃ w, t = .rguard w ∧ u = .prod (.lk w) w := by
  rcases h with ⟨_, h⟩ | ⟨w, _, _, rfl, _, h⟩
  · rw [hb] at h; cases h
  · rw [hb] at h; cases h; exact ⟨w, rfl, rfl⟩

/-- ... a lock block as a lock block of its type ... -/
theorem BlkLe.lock {B B' : Nat → Option Blk} (hb : BlkLe B B') {k : Nat} {t : Ty} {o : Option Val}
    (h : B k = some ⟨t, .lock, o⟩) : ∃ o', B' k = some ⟨t, .lock, o'⟩ := by
  obtain ⟨⟨t', k', o'⟩, h', hty, hkd, _⟩ := hb k _ h
  simp only at hty hkd; subst hty; subst hkd
  exact ⟨o', h'⟩

/-- ... and what holders read of a block is kept. -/
theorem BlkLe.rd {B B' : Nat → Option Blk} (hb : BlkLe B B') {k : Nat} {bl : Blk} (h : B k = some bl) :
    ∃ bl', B' k = some bl' ∧ bl'.rd = bl.rd := by
  obtain ⟨bl', h', hk⟩ := hb k bl h
  exact ⟨bl', h', hk.rd⟩

theorem ShareFits.grow {B B' : Nat → Option Blk} (hb : BlkLe B B') {k : Nat} {u : Ty} {p : Option Val}
    (h : ShareFits (B k) u p) : ShareFits (B' k) u p := by
  cases p with
  | some p => exact ArcBlk.grow hb h
  | none => obtain ⟨o, h⟩ := h; exact hb.lock h

theorem SharesIn.grow {B B' : Nat → Option Blk} {τ : Ty} {T : Val} (h : SharesIn B τ T) (hb : BlkLe B B') :
    SharesIn B' τ T := fun u k p ha => (h u k p ha).grow hb

theorem SharesOK.grow {m m' : Mem} {τ : Ty} {T : Val} (h : SharesOK m τ T) (hb : BlkLe m.blk m'.blk) :
    SharesOK m' τ T := SharesIn.grow h hb

theorem SharesOK.of_blk {m m' : Mem} {τ : Ty} {T : Val} (h : SharesOK m τ T) (hb : m'.blk = m.blk) :
    SharesOK m' τ T := fun u k p ha => by rw [hb]; exact h u k p ha

theorem SharesOK.fst {m : Mem} {a b : Ty} {x y : Val} (h : SharesOK m (.prod a b) (.pair x y)) :
    SharesOK m a x := fun u k p ha => h u k p (.fst ha)
theorem SharesOK.snd {m : Mem} {a b : Ty} {x y : Val} (h : SharesOK m (.prod a b) (.pair x y)) :
    SharesOK m b y := fun u k p ha => h u k p (.snd ha)
theorem SharesOK.inl {m : Mem} {a b : Ty} {x : Val} (h : SharesOK m (.sum a b) (.inl x)) :
    SharesOK m a x := fun u k p ha => h u k p (.inl ha)
theorem SharesOK.inr {m : Mem} {a b : Ty} {x : Val} (h : SharesOK m (.sum a b) (.inr x)) :
    SharesOK m b x := fun u k p ha => h u k p (.inr ha)
theorem SharesOK.elem {m : Mem} {t t' : Ty} {c d : Nat} {es : List Val} {e : Val}
    (h : SharesOK m (.vec t) (.node t' c d es)) (he : e ∈ es) : SharesOK m t e :=
  fun u k p ha => h u k p (.child he ha)
theorem SharesOK.pkg {m : Mem} {fs : List Nat} {te : Ty} {ms : List Nat} {q : Cross} {x : Val}
    {cs : List (Var × PMode × Ty)} (h : SharesOK m (.fn ms q) (.pkg fs te ms x cs)) (hq : q.shares = true) :
    SharesOK m te x :=
  fun u k p ha => h u k p (.pkg ha hq)
theorem SharesOK.here {m : Mem} {t : Ty} {k : Nat} {p : Val} (h : SharesOK m (.arc t) (.arc k p)) :
    ArcBlk (m.blk k) t p := h t k (some p) .here
/-- A3.3, Agora #837: a read guard names a view of its type (`ArcBlk`). -/
theorem SharesOK.guard {m : Mem} {u : Ty} {k : Nat} {p : Val} (h : SharesOK m (.rguard u) (.arc k p)) :
    ArcBlk (m.blk k) (.rguard u) p := h _ k (some p) .rguard
/-- A3.2: a lock share names a lock block of its type. -/
theorem SharesOK.lk {m : Mem} {t : Ty} {k : Nat} (h : SharesOK m (.lk t) (.lk k)) :
    ∃ o, m.blk k = some ⟨t, .lock, o⟩ := h t k none .lk
/-- A3.5: so does a cell share. -/
theorem SharesOK.cell {m : Mem} {t : Ty} {k : Nat} (h : SharesOK m (.cell t) (.cell k)) :
    ∃ o, m.blk k = some ⟨t, .lock, o⟩ := h t k none .cell

theorem ArcIn.hasArc {τ : Ty} {T : Val} {u : Ty} {k : Nat} {p : Option Val} (h : ArcIn τ T u k p) :
    τ.hasArc = true := by
  induction h with
  | here => rfl
  | lk => rfl
  | cell => rfl
  | rguard => rfl
  | child _ _ ih => exact ih
  | fst _ ih => simp [Ty.hasArc, ih]
  | snd _ ih => simp [Ty.hasArc, ih]
  | inl _ ih => simp [Ty.hasArc, ih]
  | inr _ ih => simp [Ty.hasArc, ih]
  | pkg _ hq _ => exact hq
  | dtor _ ih => exact ih
  | mus _ ih =>
    simp only [Ty.undtor, Ty.hasArc, Ty.hasArc_inst] at ih ⊢
    rw [← Ty.unfold_or (ra := Ty.hasRv _) (rb := Ty.hasRv _)]; exact ih
  | mup _ ih =>
    simp only [Ty.undtor, Ty.hasArc, Ty.hasArc_inst] at ih ⊢
    rw [← Ty.unfold_or (ra := Ty.hasRv _) (rb := Ty.hasRv _)]; exact ih

/-- A node whose elements are among another's, where the blocks are as
    they were (a `Vec` that shrank, or that was copied). -/
theorem SharesOK.node_sub {m m' : Mem} {t t1 t2 : Ty} {c d c' d' : Nat} {es es' : List Val}
    (h : SharesOK m (.vec t) (.node t1 c d es)) (hsub : ∀ e ∈ es', e ∈ es) (hb : m'.blk = m.blk) :
    SharesOK m' (.vec t) (.node t2 c' d' es') := fun u k p ha => by
  cases ha with
  | child he ha' => rw [hb]; exact h u k p (.child (hsub _ he) ha')

/-- ... and a `Vec` with one element more (`vec_push`). -/
theorem SharesOK.node_push {m m' : Mem} {t t1 t2 : Ty} {c d c' d' : Nat} {es : List Val} {v : Val}
    (h : SharesOK m (.vec t) (.node t1 c d es)) (hv : SharesOK m t v) (hb : m'.blk = m.blk) :
    SharesOK m' (.vec t) (.node t2 c' d' (es ++ [v])) := fun u k p ha => by
  cases ha with
  | child he ha' =>
    rw [hb]
    rcases List.mem_append.mp he with he | he
    · exact h u k p (.child he ha')
    · rw [List.mem_singleton] at he; subst he; exact hv u k p ha'

theorem SharesOK.mk_pair {m : Mem} {a b : Ty} {x y : Val} (hx : SharesOK m a x) (hy : SharesOK m b y) :
    SharesOK m (.prod a b) (.pair x y) := fun u k p ha => by
  cases ha with
  | fst h => exact hx u k p h
  | snd h => exact hy u k p h
theorem SharesOK.mk_inl {m : Mem} {a b : Ty} {x : Val} (hx : SharesOK m a x) :
    SharesOK m (.sum a b) (.inl x) := fun u k p ha => by cases ha with | inl h => exact hx u k p h
theorem SharesOK.mk_inr {m : Mem} {a b : Ty} {x : Val} (hx : SharesOK m b x) :
    SharesOK m (.sum a b) (.inr x) := fun u k p ha => by cases ha with | inr h => exact hx u k p h
theorem SharesOK.mk_pkg {m : Mem} {fs : List Nat} {te : Ty} {ms : List Nat} {q : Cross} {x : Val}
    {cs : List (Var × PMode × Ty)} (hx : SharesOK m te x) : SharesOK m (.fn ms q) (.pkg fs te ms x cs) :=
  fun u k p ha => by cases ha with | pkg h => exact hx u k p h
theorem SharesOK.nil_node {m : Mem} {t t1 : Ty} {c d : Nat} : SharesOK m (.vec t) (.node t1 c d []) :=
  fun u k p ha => by cases ha with | child he _ => cases he

/-- A tree of a type that holds no share holds none to check. -/
theorem SharesOK.of_noArc {m : Mem} {τ : Ty} {T : Val} (h : τ.hasArc = false) : SharesOK m τ T :=
  fun _ _ _ ha => by rw [ha.hasArc] at h; cases h

/-- A3.5b: the shares a package's environment holds are the package's (a bare
    one's holds none). -/
theorem SharesOK.pkg' {m : Mem} {fs : List Nat} {te : Ty} {ms : List Nat} {q : Cross} {x : Val}
    {cs : List (Var × PMode × Ty)} (h : SharesOK m (.fn ms q) (.pkg fs te ms x cs)) (hq : q.Fits te cs) :
    SharesOK m te x := by
  cases hs : q.shares
  · exact SharesOK.of_noArc (hq.2.2.1 hs)
  · exact h.pkg hs

/-- A3.1's slices of shares: a part of a well-formed tree holds, at its own
    type, the shares the tree holds (a share is a leaf, typed where it lies). -/
theorem SharesIn.sub {B : Nat → Option Blk} {n T : Val} (hs : Sub n T) :
    ∀ {τ : Ty}, WFv τ T → SharesIn B τ T → ∃ σ, WFv σ n ∧ SharesIn B σ n := by
  induction hs with
  | refl => exact fun hw hsh => ⟨_, hw, hsh⟩
  | child he _ ih =>
    intro τ hw hsh
    peel_dtor τ τ' hnd hw
    cases hw with
    | node hes => exact ih (hes _ he) (fun u k p ha => hsh u k p (.child he ha))
    | dtor => exact absurd rfl (hnd _ _)
    | mus => peel_mu
    | mup => peel_mu
  | fst _ ih =>
    intro τ hw hsh
    peel_dtor τ τ' hnd hw
    cases hw with
    | pair ha _ => exact ih ha (fun u k p h => hsh u k p (.fst h))
    | dtor => exact absurd rfl (hnd _ _)
    | mus => peel_mu
    | mup => peel_mu
  | snd _ ih =>
    intro τ hw hsh
    peel_dtor τ τ' hnd hw
    cases hw with
    | pair _ hb => exact ih hb (fun u k p h => hsh u k p (.snd h))
    | dtor => exact absurd rfl (hnd _ _)
    | mus => peel_mu
    | mup => peel_mu
  | inl _ ih =>
    intro τ hw hsh
    peel_dtor τ τ' hnd hw
    cases hw with
    | inl ha => exact ih ha (fun u k p h => hsh u k p (.inl h))
    | dtor => exact absurd rfl (hnd _ _)
    | mus => peel_mu
    | mup => peel_mu
  | inr _ ih =>
    intro τ hw hsh
    peel_dtor τ τ' hnd hw
    cases hw with
    | inr hb => exact ih hb (fun u k p h => hsh u k p (.inr h))
    | dtor => exact absurd rfl (hnd _ _)
    | mus => peel_mu
    | mup => peel_mu
  | pkg _ ih =>
    intro τ hw hsh
    peel_dtor τ τ' hnd hw
    cases hw with
    | @pkg _ _ _ q _ _ hwe hq =>
      cases hqs : q.shares
      · exact ih hwe (fun _ _ _ ha => by have h := ha.hasArc; rw [hq.2.2.1 hqs] at h; cases h)
      · exact ih hwe (fun u k p h => hsh u k p (.pkg h hqs))
    | dtor => exact absurd rfl (hnd _ _)
    | mus => peel_mu
    | mup => peel_mu

/-- AGORA-1077: a share inside a well-formed tree sits at a typed position
    of it (`ArcIn`), and the tree's type may hold shares (`Ty.hasArc`).
    (A share is a leaf: `Sub` does not enter an `arc` share's payload.) -/
theorem WFv.arcIn {τ : Ty} {v : Val} (hw : WFv τ v) {k : Nat} :
    ∀ {n : Val}, ((∃ q, n = Val.share k q) ∨ n = .cell k) → Sub n v →
      τ.hasArc = true ∧ ∃ u p, ArcIn τ v u k p := by
  induction hw with
  | int => intro n hn h; cases h; rcases hn with ⟨q, hq⟩ | hq <;> (try cases q) <;> cases hq
  | view => intro n hn h; cases h; rcases hn with ⟨q, hq⟩ | hq <;> (try cases q) <;> cases hq
  | @arc t k' p' _ _ =>
    intro n hn h; cases h
    rcases hn with ⟨q, hq⟩ | hq
    · cases q with
      | none => cases hq
      | some p => cases hq; exact ⟨rfl, _, _, .here⟩
    · cases hq
  | @lk t k' =>
    intro n hn h; cases h
    rcases hn with ⟨q, hq⟩ | hq
    · cases q with
      | none => cases hq; exact ⟨rfl, _, _, .lk⟩
      | some p => cases hq
    · cases hq
  | @cell t k' =>
    intro n hn h; cases h
    rcases hn with ⟨q, hq⟩ | hq
    · cases q <;> cases hq
    · cases hq; exact ⟨rfl, _, _, .cell⟩
  | @rguard u k' p' _ _ =>
    intro n hn h; cases h
    rcases hn with ⟨q, hq⟩ | hq
    · cases q with
      | none => cases hq
      | some p => cases hq; exact ⟨rfl, _, _, .rguard⟩
    · cases hq
  | node _ ih =>
    intro n hn h
    cases h with
    | refl => rcases hn with ⟨q, hq⟩ | hq <;> (try cases q) <;> cases hq
    | child he hs =>
      obtain ⟨ha, u, p, hin⟩ := ih _ he hn hs
      exact ⟨by simpa [Ty.hasArc] using ha, u, p, .child he hin⟩
  | pair _ _ iha ihb =>
    intro n hn h
    cases h with
    | refl => rcases hn with ⟨q, hq⟩ | hq <;> (try cases q) <;> cases hq
    | fst h =>
      obtain ⟨ha, u, p, hin⟩ := iha hn h
      exact ⟨by simp [Ty.hasArc, ha], u, p, .fst hin⟩
    | snd h =>
      obtain ⟨ha, u, p, hin⟩ := ihb hn h
      exact ⟨by simp [Ty.hasArc, ha], u, p, .snd hin⟩
  | inl _ ih =>
    intro n hn h
    cases h with
    | refl => rcases hn with ⟨q, hq⟩ | hq <;> (try cases q) <;> cases hq
    | inl h =>
      obtain ⟨ha, u, p, hin⟩ := ih hn h
      exact ⟨by simp [Ty.hasArc, ha], u, p, .inl hin⟩
  | inr _ ih =>
    intro n hn h
    cases h with
    | refl => rcases hn with ⟨q, hq⟩ | hq <;> (try cases q) <;> cases hq
    | inr h =>
      obtain ⟨ha, u, p, hin⟩ := ih hn h
      exact ⟨by simp [Ty.hasArc, ha], u, p, .inr hin⟩
  | @pkg fs te ms q0 x cs _ hq ih =>
    intro n hn h
    cases h with
    | refl => rcases hn with ⟨q, hq'⟩ | hq' <;> (try cases q) <;> cases hq'
    | pkg h =>
      obtain ⟨ha, u, p, hin⟩ := ih hn h
      cases hqs : q0.shares with
      | false => rw [hq.2.2.1 hqs] at ha; cases ha
      | true => exact ⟨by simpa [Ty.hasArc] using hqs, u, p, .pkg hin hqs⟩
  | dtor _ _ ih =>
    intro n hn h
    obtain ⟨ha, u, p, hin⟩ := ih hn h
    exact ⟨by simpa [Ty.hasArc] using ha, u, p, .dtor hin⟩
  | mus _ ih =>
    intro n hn h
    obtain ⟨ha, u, p, hin⟩ := ih hn h
    exact ⟨by rw [← Ty.hasArc_undtor]; exact ha, u, p, .mus hin⟩
  | mup _ ih =>
    intro n hn h
    obtain ⟨ha, u, p, hin⟩ := ih hn h
    exact ⟨by rw [← Ty.hasArc_undtor]; exact ha, u, p, .mup hin⟩

/-- AGORA-1077: a share a well-formed tree holds names a block of the store
    whose shares the tree's are (`SharesOK`): an owned share's block is
    there.  The easy half of "a block is in the store exactly when its count
    is above zero". -/
theorem SharesOK.blk_of_shareIn {m : Mem} {τ : Ty} {T : Val} (hsh : SharesOK m τ T) (hw : WFv τ T)
    {k : Nat} (hs : ShareIn k T) : ∃ bl, m.blk k = some bl := by
  have hn : ∃ n, ((∃ q, n = Val.share k q) ∨ n = .cell k) ∧ Sub n T := by
    rcases hs with ⟨q, hq⟩ | hc
    · exact ⟨_, Or.inl ⟨q, rfl⟩, hq⟩
    · exact ⟨_, Or.inr rfl, hc⟩
  obtain ⟨n, hn, hsub⟩ := hn
  obtain ⟨_, u, p, hin⟩ := hw.arcIn hn hsub
  have hf := hsh u k p hin
  cases p with
  | none => obtain ⟨o, ho⟩ := hf; exact ⟨_, ho⟩
  | some p =>
    rcases hf with ⟨_, hb⟩ | ⟨_, _, _, _, _, hb⟩
    · exact ⟨_, hb⟩
    · exact ⟨_, hb⟩

/-- A tree of a type that holds no cell share holds none. -/
theorem WFv.noCell_hasCell {τ : Ty} {v : Val} (hw : WFv τ v) (hnc : τ.hasCell = false) {k : Nat} :
    ¬ Sub (.cell k) v := by
  induction hw with
  | int => intro h; cases h
  | view => intro h; cases h
  | arc => intro h; cases h
  | lk => intro h; cases h
  | cell => simp [Ty.hasCell] at hnc
  | rguard => intro h; cases h
  | pkg _ hq ih => intro h; cases h with | pkg h => exact ih (hq.2.1 hnc) h
  | node _ ih =>
    intro h
    cases h with
    | child he hs => exact ih _ he (by simpa [Ty.hasCell] using hnc) hs
  | pair _ _ iha ihb =>
    simp only [Ty.hasCell, Bool.or_eq_false_iff] at hnc
    intro h
    cases h with
    | fst h => exact iha hnc.1 h
    | snd h => exact ihb hnc.2 h
  | inl _ ih =>
    simp only [Ty.hasCell, Bool.or_eq_false_iff] at hnc
    intro h; cases h with | inl h => exact ih hnc.1 h
  | inr _ ih =>
    simp only [Ty.hasCell, Bool.or_eq_false_iff] at hnc
    intro h; cases h with | inr h => exact ih hnc.2 h
  | dtor _ _ ih => exact ih hnc
  | mus _ ih => mu_ih; exact ih hnc
  | mup _ ih => mu_ih; exact ih hnc

/-- ... so a node found in a well-formed tree holds the shares the tree's type
    says, at its own type `vec t`. -/
theorem SharesOK.sub_node {m : Mem} {τ : Ty} {T : Val} (hw : WFv τ T) (hsh : SharesOK m τ T)
    {t : Ty} {c d : Nat} {es : List Val} (hs : Sub (.node t c d es) T) :
    SharesOK m (.vec t) (.node t c d es) := by
  obtain ⟨σ, hwσ, hshσ⟩ := SharesIn.sub hs hw hsh
  peel_dtor σ σ' hnd hwσ
  cases hwσ
  · exact hshσ
  · exact absurd rfl (hnd _ _)
  · peel_mu
  · peel_mu

/-- A3.1 (with #295): a node whose elements are the old node's or hold
    shares that name blocks, where the blocks are as they were. -/
theorem SharesOK.node_mem {m m' : Mem} {t t1 t2 : Ty} {c d c' d' : Nat} {es es' : List Val}
    (h : SharesOK m (.vec t) (.node t1 c d es)) (hes : ∀ e ∈ es', e ∈ es ∨ SharesOK m t e)
    (hb : m'.blk = m.blk) : SharesOK m' (.vec t) (.node t2 c' d' es') := fun u k p ha => by
  cases ha with
  | child he ha' =>
    rw [hb]
    rcases hes _ he with he | he
    · exact h u k p (.child he ha')
    · exact he u k p ha'

/-- `e` is a part of `t` one level down: an element of a `Vec`, or a field
    of a struct. -/
inductive Child : Val → Val → Prop
  | elem {e : Val} {ty : Ty} {c d : Nat} {es : List Val} : e ∈ es → Child e (.node ty c d es)
  | fst {v w : Val} : Child v (.pair v w)
  | snd {v w : Val} : Child w (.pair v w)
  | inl {v : Val} : Child v (.inl v)
  | inr {v : Val} : Child v (.inr v)
  | pkg {v : Val} {fs : List Nat} {te : Ty} {ms : List Nat} {cs : List (Var × PMode × Ty)} :
      Child v (.pkg fs te ms v cs)

/-- `n` lies strictly inside `t`. -/
def Below (n t : Val) : Prop := ∃ e, Child e t ∧ Sub n e

/-- AGORA-374: `n` lies inside element `i` of the `Vec` node `t`. -/
def BelowAt (i : Nat) (n t : Val) : Prop :=
  ∃ ty c d es e, t = .node ty c d es ∧ es[i]? = some e ∧ Sub n e

/-- …which is inside `t`. -/
theorem BelowAt.below {i : Nat} {n t : Val} (h : BelowAt i n t) : Below n t := by
  obtain ⟨ty, c, d, es, e, rfl, he, hs⟩ := h
  exact ⟨e, .elem (List.mem_of_getElem? he), hs⟩

/-- `n` is `v` or one of its parts through struct fields and enum payloads
    (never through a `Vec`'s elements): what a binding holds directly. -/
inductive Top : Val → Val → Prop
  | refl (v : Val) : Top v v
  | fst {n a b : Val} : Top n a → Top n (.pair a b)
  | snd {n a b : Val} : Top n b → Top n (.pair a b)
  | inl {n a : Val} : Top n a → Top n (.inl a)
  | inr {n a : Val} : Top n a → Top n (.inr a)
  | pkg {n a : Val} {fs : List Nat} {te : Ty} {ms : List Nat} {cs : List (Var × PMode × Ty)} :
      Top n a → Top n (.pkg fs te ms a cs)

/-- AGORA-980: the node whose element buffer is `d`, found in an owned tree
    or a payload other than a static literal's.  A static literal's text is
    no memory a dependency tracks: nothing changes it, and a view of it is
    valid with no dependency (`ValOK.sview`). -/
def DataAtM (m : Mem) (d : Nat) (n : Val) : Prop :=
  (∃ x t, m.st x = some ⟨true, some t⟩ ∧ Sub n t ∧ ∃ ty c es, n = .node ty c d es) ∨
  (∃ k bl, m.blk k = some bl ∧ Sub n bl.rd ∧ ∃ ty c es, n = .node ty c d es ∧ (bl.kind ≠ .static ∨ ty ≠ .int))

theorem DataAtM.dataAt {m : Mem} {d : Nat} {n : Val} (h : DataAtM m d n) : DataAt m d n := by
  rcases h with h | ⟨k, bl, hk, hs, ty, c, es, he, _⟩
  · exact .inl h
  · exact .inr ⟨k, bl, hk, hs, ty, c, es, he⟩

/-- A node a root's slot reaches directly: one at the top of its own tree, or
    one a handle it holds names (a borrowed struct is a bundle of handles),
    or (A3.1) a share at the top of a borrowed slot's value: through it the
    slot reaches its block's payload (AGORA-1077: a lock share too, which a
    lent lock share lands on).  A3.5's third cut: or a cell share at
    the top of a borrowed slot's value (a library's `in` handle), which a
    copy of the slot, or a field read out of it, lands on.  (AGORA-980: a
    view's node is one of memory, `DataAtM`: not a static literal's text.) -/
def RootNode (m : Mem) (r : Var) (n : Val) : Prop :=
  (∃ T, m.st r = some ⟨true, some T⟩ ∧ Top n T) ∨
  (∃ v c, m.st r = some ⟨false, some v⟩ ∧ Top (.href c) v ∧ NodeAt m c n) ∨
  (∃ v d o l, m.st r = some ⟨false, some v⟩ ∧ Top (.view d o l) v ∧ DataAtM m d n) ∨
  (∃ v k q, m.st r = some ⟨false, some v⟩ ∧ Top (Val.share k q) v ∧ n = Val.share k q) ∨
  (∃ v k, m.st r = some ⟨false, some v⟩ ∧ Top (.cell k) v ∧ n = .cell k)

/-- A3.1: a root that reaches memory: an owned slot (its tree, if it still
    has one), or a borrowed one whose value holds a handle or a share at its
    top. A borrowed integer reaches none. -/
def RootMem (m : Mem) (r : Var) : Prop :=
  (∃ o, m.st r = some ⟨true, o⟩) ∨ ∃ n0, RootNode m r n0

/-- Where a value reached through a dependency of a given kind lies: the
    root's node itself, or strictly inside it. (AGORA-2256: or anywhere in the
    field at a path, which is a part of it, `p ≠ []`.) -/
def Lands (k : Kind) (n n0 : Val) : Prop :=
  k = .self ∧ n = n0 ∨ k = .view ∧ n = n0 ∨ k = .inner ∧ Below n n0 ∨
    (∃ i, k = .innerAt i ∧ BelowAt i n n0) ∨ k = .own ∧ Below n n0 ∨
    (∃ p v, k = .fld p ∧ p ≠ [] ∧ fieldAt p n0 = some v ∧ Sub n v)

/-- AGORA-2256: the node a dependency's root puts it by: a node the root
    reaches (`RootNode`), and, for one inside a field, the owner's whole tree:
    a path tells which field only from there. -/
def RootAt (m : Mem) (dep : Dep) (n0 : Val) : Prop :=
  match dep.kind with
  | .fld _ => m.st dep.root = some ⟨true, some n0⟩
  | _ => RootNode m dep.root n0

theorem RootAt.node {m : Mem} {dep : Dep} {n0 : Val} (h : RootAt m dep n0) : RootNode m dep.root n0 := by
  obtain ⟨r, k⟩ := dep
  cases k <;> first | exact h | exact Or.inl ⟨_, h, Top.refl _⟩

theorem RootAt.of_ne {m : Mem} {dep : Dep} {n0 : Val} (h : RootNode m dep.root n0)
    (hk : ∀ p, dep.kind ≠ .fld p) : RootAt m dep n0 := by
  obtain ⟨r, k⟩ := dep
  cases k <;> first | exact h | exact absurd rfl (hk _)

theorem RootAt.fld {m : Mem} {dep : Dep} {n0 : Val} {p : List Bool} (h : RootAt m dep n0)
    (hk : dep.kind = .fld p) : m.st dep.root = some ⟨true, some n0⟩ := by
  obtain ⟨r, k⟩ := dep
  cases hk; exact h

/-- An owner's whole tree puts a dependency of every kind. -/
theorem RootAt.own {m : Mem} {r : Var} {T : Val} (h : m.st r = some ⟨true, some T⟩) (k : Kind) :
    RootAt m ⟨r, k⟩ T := by
  cases k <;> first | exact h | exact Or.inl ⟨_, h, Top.refl _⟩

/-- A borrowed slot has no tree of its own, so no field of it is depended on. -/
theorem RootAt.ne_fld {m : Mem} {r : Var} {k : Kind} {n0 : Val} {w : Option Val} (h : RootAt m ⟨r, k⟩ n0)
    (hr : m.st r = some ⟨false, w⟩) : ∀ p, k ≠ .fld p := by
  rintro p rfl
  have h' : m.st r = some ⟨true, some n0⟩ := h
  rw [hr] at h'; cases h'

instance {m : Mem} {dep : Dep} {n0 : Val} : CoeOut (RootAt m dep n0) (RootNode m dep.root n0) := ⟨RootAt.node⟩

/-- A3.1: a value inside a live block's payload. -/
def InPay (m : Mem) (n : Val) : Prop := ∃ k bl, m.blk k = some bl ∧ Sub n bl.rd

/-- What lies in a payload holders read stays there while the blocks are
    kept (A3.2: a lock block's payload is read by no one). -/
theorem InPay.grow {m m' : Mem} (hb : BlkLe m.blk m'.blk) {n : Val} (h : InPay m n) : InPay m' n := by
  obtain ⟨k, bl, hk, hs⟩ := h
  obtain ⟨bl', hk', hrd⟩ := hb.rd hk
  exact ⟨k, bl', hk', hrd ▸ hs⟩

/-- AGORA-1158 (S2a): the blocks the root `r` reaches through shares: one a
    node it reaches holds a share of, and one the payload of a block so
    reached holds a share of, as its holders read it (`Blk.rd`).  Shares
    only, which the runtime counts: a handle or a view into a payload is no
    reach of its block. -/
inductive ShReach (m : Mem) (r : Var) : Nat → Prop
  | node {n0 : Val} {k : Nat} : RootNode m r n0 → ShareIn k n0 → ShReach m r k
  | pay {k k' : Nat} {bl : Blk} : ShReach m r k' → m.blk k' = some bl → ShareIn k bl.rd → ShReach m r k

/-- AGORA-1158 (S2a): a value inside the payload of a block `r` reaches
    through shares. -/
def InPayOf (m : Mem) (r : Var) (n : Val) : Prop :=
  ∃ k bl, m.blk k = some bl ∧ Sub n bl.rd ∧ ShReach m r k

theorem InPayOf.inPay {m : Mem} {r : Var} {n : Val} (h : InPayOf m r n) : InPay m n := by
  obtain ⟨k, bl, hk, hs, _⟩ := h
  exact ⟨k, bl, hk, hs⟩

theorem ShareIn.sub {k : Nat} {n v : Val} (h : ShareIn k n) (hs : Sub n v) : ShareIn k v := by
  induction hs with
  | refl => exact h
  | child he _ ih => exact ih.elim (fun ⟨p, hp⟩ => Or.inl ⟨p, .child he hp⟩) (fun hc => Or.inr (.child he hc))
  | fst _ ih => exact ih.elim (fun ⟨p, hp⟩ => Or.inl ⟨p, .fst hp⟩) (fun hc => Or.inr (.fst hc))
  | snd _ ih => exact ih.elim (fun ⟨p, hp⟩ => Or.inl ⟨p, .snd hp⟩) (fun hc => Or.inr (.snd hc))
  | inl _ ih => exact ih.elim (fun ⟨p, hp⟩ => Or.inl ⟨p, .inl hp⟩) (fun hc => Or.inr (.inl hc))
  | inr _ ih => exact ih.elim (fun ⟨p, hp⟩ => Or.inl ⟨p, .inr hp⟩) (fun hc => Or.inr (.inr hc))
  | pkg _ ih => exact ih.elim (fun ⟨p, hp⟩ => Or.inl ⟨p, .pkg hp⟩) (fun hc => Or.inr (.pkg hc))

/-- A share inside a value in a reached payload is of a reached block. -/
theorem InPayOf.share {m : Mem} {r : Var} {n : Val} (h : InPayOf m r n) {k : Nat} (hs : ShareIn k n) :
    ShReach m r k := by
  obtain ⟨kb, bl, hk, hsub, hr⟩ := h
  exact .pay hr hk (hs.sub hsub)

/-- Where a value reached through `dep` lies: where the node its root
    reaches puts it (`Lands`), or (A3.1), through a share, anywhere in a
    live block's payload, which nothing writes: valid while the block
    lives (the sweep keeps a block a handle reaches), whatever its root
    holds, as long as the root reaches memory (`RootMem`): a borrowed
    parameter's share dependency then has one of the parameter's own to
    pass on to when its scope ends. -/
def Landed (m : Mem) (dep : Dep) (n : Val) : Prop :=
  (∃ n0, RootAt m dep n0 ∧ Lands dep.kind n n0) ∨
    (dep.kind.viaPay = true ∧ RootMem m dep.root ∧ InPayOf m dep.root n)

/-- A3.1: where a share reached through `dep` lies: where the node its root
    reaches puts it, or, through a share, anywhere, as long as the root
    reaches memory. A share carries its block, which lives while the share
    does (the sweep reaches it from the share), so where the share itself
    lies does not matter: only the dependency does, which a borrowed
    parameter's end passes on (`reroot`). -/
def ArcLanded (m : Mem) (dep : Dep) (n : Val) : Prop :=
  (∃ n0, RootAt m dep n0 ∧ Lands dep.kind n n0) ∨
    (dep.kind.viaPay = true ∧ RootMem m dep.root ∧ ∀ k, ShareIn k n → ShReach m dep.root k)

/-- A3.5's third cut: where a cell share reached through `dep` lies: where
    the node its root reaches puts it, never in a payload (no payload its
    holders read holds one).  So a borrow of a library handle has, through
    its dependencies, an owner of the handle in the store
    (`MInv.cell_owned`). -/
def CellLanded (m : Mem) (dep : Dep) (k : Nat) : Prop :=
  ∃ n0, RootAt m dep n0 ∧ Lands dep.kind (.cell k) n0

theorem CellLanded.landed {m : Mem} {dep : Dep} {k : Nat} (h : CellLanded m dep k) : Landed m dep (.cell k) :=
  Or.inl h

theorem CellLanded.bound {m : Mem} {dep : Dep} {k : Nat} (h : CellLanded m dep k) : dep.kind.bound = .none := by
  obtain ⟨_, _, hk⟩ := h
  rcases hk with ⟨hk, _⟩ | ⟨hk, _⟩ | ⟨hk, _⟩ | ⟨_, hk, _⟩ | ⟨hk, _⟩ | ⟨_, _, hk, _⟩ <;> rw [hk] <;> rfl

theorem CellLanded.notName {m : Mem} {dep : Dep} {k : Nat} (h : CellLanded m dep k) :
    dep.kind.isName = false := by
  obtain ⟨_, _, hk⟩ := h
  rcases hk with ⟨hk, _⟩ | ⟨hk, _⟩ | ⟨hk, _⟩ | ⟨_, hk, _⟩ | ⟨hk, _⟩ | ⟨_, _, hk, _⟩ <;> rw [hk] <;> rfl

/-- A cell share that lands off a payload lands where its root's node puts it. -/
theorem CellLanded.of_landed {m : Mem} {dep : Dep} {k : Nat} (h : Landed m dep (.cell k))
    (hp : ¬ InPay m (.cell k)) : CellLanded m dep k := by
  rcases h with h | ⟨_, _, hin⟩
  · exact h
  · exact absurd hin.inPay hp

theorem Landed.arc {m : Mem} {dep : Dep} {n : Val} (h : Landed m dep n) : ArcLanded m dep n := by
  rcases h with h | ⟨hk, hro, hin⟩
  · exact Or.inl h
  · exact Or.inr ⟨hk, hro, fun _ hs => hin.share hs⟩

/-- The view `(d, o, l)` of element type `t` is valid through `dep` (a
    dependency on a whole handle is no view's: a `push` moves the buffer
    and keeps the handle). -/
def ViewAt (m : Mem) (dep : Dep) (d o l : Nat) (t : Ty) : Prop :=
  ∃ c es, dep.kind ≠ .self ∧ Landed m dep (.node t c d es) ∧
    o + l ≤ es.length ∧ WFv (.vec t) (.node t c d es)

/-- AGORA-980: the view `(d, o, l)` of element type `t` is of a static
    literal's text, a node of integers in the payload of a `static` block, which no step changes
    (`BlkKeep`) and which the sweep keeps while a view of it is held. -/
def SViewAt (m : Mem) (d o l : Nat) (t : Ty) : Prop :=
  t = .int ∧ ∃ k bl c es, m.blk k = some bl ∧ bl.kind = .static ∧ Sub (.node .int c d es) bl.rd ∧
    o + l ≤ es.length ∧ WFv (.vec .int) (.node .int c d es)

/-- A static literal's view stays valid while its blocks are kept. -/
theorem SViewAt.blkLe {m m' : Mem} {d o l : Nat} {t : Ty} (h : SViewAt m d o l t)
    (hb : BlkLe m.blk m'.blk) : SViewAt m' d o l t := by
  obtain ⟨ht, k, bl, c, es, hk, hks, hs, hl, hw⟩ := h
  obtain ⟨bl', hk', hkp⟩ := hb k _ hk
  rw [hkp.2.2 (by rw [hks]; exact fun h => by cases h) (by rw [hks]; exact fun h => by cases h)] at hk'
  exact ⟨ht, k, bl, c, es, hk', hks, hs, hl, hw⟩

theorem SViewAt.of_blk {m m' : Mem} {d o l : Nat} {t : Ty} (h : SViewAt m d o l t)
    (hb : m'.blk = m.blk) : SViewAt m' d o l t :=
  h.blkLe (by rw [hb]; exact BlkLe.refl _)

/-- AGORA-980: a static literal's view carried over a step: the same blocks,
    or blocks that are kept (`BlkLe`, a hypothesis in scope). -/
syntax "sview_keep " term : tactic
macro_rules
  | `(tactic| sview_keep $h) => `(tactic| first
      | exact $h
      | exact SViewAt.of_blk $h rfl
      | exact SViewAt.blkLe $h (by assumption)
      | exact SViewAt.blkLe $h (BlkLe.of_eq (by assumption))
      | exact SViewAt.of_blk $h (by assumption))

/-- Every view stored in `T` is valid through some dependency in `H`, or
    (AGORA-980) is of a static literal's text. -/
def ViewsOK (m : Mem) (τ : Ty) (T : Val) (H : List Dep) : Prop :=
  ∀ s v, ViewIn τ T s v → ∃ d o l, v = .view d o l ∧
    ((∃ dep ∈ H, ViewAt m dep d o l s) ∨ SViewAt m d o l s)

/-- What a value captured by name (the closures in it) is held, by name,
    in `H`. -/
def NamesIn (T : Val) (H : List Dep) : Prop :=
  ∀ c ∈ T.names, (⟨c.1, .name c.2.1.bound c.2.2⟩ : Dep) ∈ H

/-- A closure's captures by name are distinct, each read or changed (Agora
    #808: one it changes a `Vec`, as `CapsOK` asks), and one captured again
    inside its environment is only read, by both. -/
def PkgsOK (T : Val) : Prop :=
  ∀ fs te ms e cs, Sub (.pkg fs te ms e cs) T →
    (cs.map (·.1)).Nodup ∧
    (∀ c ∈ cs, c.2.1 = .inp ∨ ∃ b, c.2.1 = .inout b ∧ b ≠ .none ∧ ∃ s, c.2.2 = .vec s) ∧
    (∀ c ∈ cs, ∀ c' ∈ e.names, c.1 = c'.1 → c.2.1 = .inp ∧ c'.2.1 = .inp) ∧
    -- AGORA-1095: no closure inside the environment replaces a binding
    (∀ c' ∈ e.names, c'.2.1.bound ≠ .replace)

/-- AGORA-1408: a view's elements hold their views through `H`: where its
    element type holds views (a slice of raw strings), some dependency of
    `P` lands the viewed buffer and that buffer's elements are `ViewsOK`
    against `H`, as a borrowed `Vec`'s are (`HrefAt`). Elements that hold no
    views ask nothing (`ElemViews.of_noView`). -/
def ElemViews (m : Mem) (P : List Dep) (d : Nat) (t : Ty) (H : List Dep) : Prop :=
  t.holdsView = true → ∃ dep ∈ P, ∃ c es, Landed m dep (.node t c d es) ∧ WFv (.vec t) (.node t c d es) ∧
    ViewsOK m (.vec t) (.node t c d es) H

theorem ElemViews.of_noView {m : Mem} {P : List Dep} {d : Nat} {t : Ty} {H : List Dep}
    (ht : t.holdsView = false) : ElemViews m P d t H :=
  fun h => absurd h (by simp [ht])

/-- The borrowed `Vec` `c` of element type `t` is valid through `dep`. -/
def HrefAt (m : Mem) (dep : Dep) (c : Nat) (t : Ty) (H : List Dep) : Prop :=
  ∃ d es, Landed m dep (.node t c d es) ∧
    WFv (.vec t) (.node t c d es) ∧ ViewsOK m (.vec t) (.node t c d es) H ∧
    NamesIn (.node t c d es) H ∧ SharesOK m (.vec t) (.node t c d es)

/-- A borrowed value of type `τ`, depending on `P` and holding `H`.  The parts
    of a borrowed struct are valid through what it depends on or holds. -/
inductive ValOK (m : Mem) : Ty → Val → List Dep → List Dep → Prop
  | int {n : Nat} {P H : List Dep} : ValOK m .int (.int n) P H
  | href {t : Ty} {c : Nat} {P H : List Dep} :
      (∃ dep ∈ P, HrefAt m dep c t H) → ValOK m (.vec t) (.href c) P H
  | view {t : Ty} {d o l : Nat} {P H : List Dep} :
      (∃ dep ∈ P, ViewAt m dep d o l t) → ElemViews m P d t H → ValOK m (.slice t) (.view d o l) P H
  /-- AGORA-980: a view of a static literal's text, which needs no dependency. -/
  | sview {t : Ty} {d o l : Nat} {P H : List Dep} :
      SViewAt m d o l t → ValOK m (.slice t) (.view d o l) P H
  | pair {a b : Ty} {x y : Val} {P H : List Dep} :
      ValOK m a x (P ++ projHeld a H) H → ValOK m b y (P ++ projHeld b H) H → ValOK m (.prod a b) (.pair x y) P H
  | inl {a b : Ty} {x : Val} {P H : List Dep} : ValOK m a x (P ++ projHeld a H) H → ValOK m (.sum a b) (.inl x) P H
  | inr {a b : Ty} {x : Val} {P H : List Dep} : ValOK m b x (P ++ projHeld b H) H → ValOK m (.sum a b) (.inr x) P H
  -- a package's environment is valid through what the package depends on and
  -- holds but its own writer captures, which are no part of it (they are its
  -- arguments of their own when it is called); a closure it holds that may
  -- change some other binding by name is part of it
  -- (A3.5b: and holds no more than the closure's type says, `Cross.Fits`)
  | pkg {fs : List Nat} {te : Ty} {ms : List Nat} {q : Cross} {x : Val} {cs : List (Var × PMode × Ty)}
      {P H : List Dep} :
      ValOK m te x (P ++ envDeps cs H) (envDeps cs H) → q.Fits te cs →
      ValOK m (.fn ms q) (.pkg fs te ms x cs) P H
  /-- A3.1: a share lent: its block holds the payload it carries, of its
      type (one that holds no view, or AGORA-1179 only its own), and the share lands through a
      dependency, as a `Vec` handle does. -/
  | arc {t : Ty} {k : Nat} {p : Val} {P H : List Dep} :
      ArcBlk (m.blk k) t p → WFv t p → t.PayViews →
      (∃ dep ∈ P, ArcLanded m dep (.arc k p)) →
      ValOK m (.arc t) (.arc k p) P H
  /-- A3.3, Agora #837: a read guard lent: as an `arc` share, its block (a
      view) holds the payload it carries, of the view's type, and the share
      lands through a dependency. -/
  | rguard {u : Ty} {k : Nat} {p : Val} {P H : List Dep} :
      ArcBlk (m.blk k) (.rguard u) p → WFv (.prod (.lk u) u) p → (Ty.prod (.lk u) u).holdsView = false →
      (∃ dep ∈ P, ArcLanded m dep (.arc k p)) →
      ValOK m (.rguard u) (.arc k p) P H
  /-- A3.2: a lock share lent: its block is a lock block of its type, and
      (AGORA-1077) the share lands through a dependency, as an `arc` share
      does: in a tree its root reaches, or in a payload through a share.  No
      one borrows into a lock's payload, but the share itself is lent out of
      an owner, which the landing names: a live borrow of a lock has an owned
      share behind it, so the runtime's count of the block is above zero. -/
  | lk {t : Ty} {k : Nat} {P H : List Dep} :
      (∃ o, m.blk k = some ⟨t, .lock, o⟩) → (∃ dep ∈ P, ArcLanded m dep (.lk k)) →
      ValOK m (.lk t) (.lk k) P H
  /-- A3.5: a cell share lent: as a lock share, its block is a lock block of
      its type (A3.5's third cut: a lent cell share is the share, `lendOf`;
      the sweep keeps the block while a slot holds it), and it lands through
      a dependency, as a `Vec` handle does: in a tree its root reaches, so a
      live borrow of a library handle has an owner of it in the store
      (`MInv.cell_owned`). -/
  | cell {t : Ty} {k : Nat} {P H : List Dep} :
      (∃ o, m.blk k = some ⟨t, .lock, o⟩) → (∃ dep ∈ P, CellLanded m dep k) →
      ValOK m (.cell t) (.cell k) P H
  /-- A2-drop.3: a destructor type's values are its inner type's. -/
  | dtor {f : Nat} {t : Ty} {v : Val} {P H : List Dep} : ValOK m t v P H → ValOK m (.dtor f t) v P H
  /-- AGORA-1187: a recursive type's values are its unfolding's. -/
  | mus {a b : Ty} {v : Val} {P H : List Dep} : ValOK m (Ty.mus a b).undtor v P H → ValOK m (.mus a b) v P H
  | mup {a b : Ty} {v : Val} {P H : List Dep} : ValOK m (Ty.mup a b).undtor v P H → ValOK m (.mup a b) v P H

section ValOK
variable {m : Mem} {v : Val} {P H : List Dep}

/-! A2-drop.3: a destructor type's values are its inner type's. -/
theorem ViewIn.dtor_iff {f : Nat} {t : Ty} {x : Val} {s : Ty} {w : Val} :
    ViewIn (.dtor f t) x s w ↔ ViewIn t x s w :=
  ⟨fun h => by cases h; assumption, .dtor⟩
theorem ViewIn.undtor_iff {τ : Ty} {x : Val} {s : Ty} {w : Val} :
    ViewIn τ.undtor x s w ↔ ViewIn τ x s w := by
  induction τ with
  | dtor _ _ ih => rw [Ty.undtor_dtor, ih, ViewIn.dtor_iff]
  | mus a b => exact ⟨.mus, fun h => by cases h; assumption⟩
  | mup a b => exact ⟨.mup, fun h => by cases h; assumption⟩
  | _ => exact Iff.rfl
theorem ViewsOK.dtor_iff {f : Nat} {t : Ty} {T : Val} :
    ViewsOK m (.dtor f t) T H ↔ ViewsOK m t T H := by
  simp only [ViewsOK, ViewIn.dtor_iff]
theorem ViewsOK.undtor_iff {τ : Ty} {T : Val} : ViewsOK m τ.undtor T H ↔ ViewsOK m τ T H := by
  simp only [ViewsOK, ViewIn.undtor_iff]
theorem SharesOK.dtor_iff {f : Nat} {t : Ty} {T : Val} : SharesOK m (.dtor f t) T ↔ SharesOK m t T :=
  SharesIn.dtor_iff
theorem SharesOK.undtor_iff {τ : Ty} {T : Val} : SharesOK m τ.undtor T ↔ SharesOK m τ T :=
  SharesIn.undtor_iff
theorem valOK_dtor {f : Nat} {t : Ty} : ValOK m (.dtor f t) v P H ↔ ValOK m t v P H :=
  ⟨fun h => by cases h; assumption, .dtor⟩
theorem valOK_undtor {τ : Ty} : ValOK m τ.undtor v P H ↔ ValOK m τ v P H := by
  induction τ with
  | dtor _ _ ih => rw [Ty.undtor_dtor, ih, valOK_dtor]
  | mus a b => exact ⟨.mus, fun h => by cases h; assumption⟩
  | mup a b => exact ⟨.mup, fun h => by cases h; assumption⟩
  | _ => exact Iff.rfl

theorem valOK_int : ValOK m .int v P H ↔ ∃ n, v = .int n := by
  constructor
  · intro h; cases h; exact ⟨_, rfl⟩
  · rintro ⟨n, rfl⟩; exact .int

theorem valOK_vec {t : Ty} : ValOK m (.vec t) v P H ↔ ∃ c, v = .href c ∧ ∃ dep ∈ P, HrefAt m dep c t H := by
  constructor
  · intro h; cases h with | href h => exact ⟨_, rfl, h⟩
  · rintro ⟨c, rfl, h⟩; exact .href h

theorem valOK_slice {t : Ty} :
    ValOK m (.slice t) v P H ↔ ∃ d o l, v = .view d o l ∧
      ((∃ dep ∈ P, ViewAt m dep d o l t) ∧ ElemViews m P d t H ∨ SViewAt m d o l t) := by
  constructor
  · intro h
    cases h with
    | view h he => exact ⟨_, _, _, rfl, .inl ⟨h, he⟩⟩
    | sview h => exact ⟨_, _, _, rfl, .inr h⟩
  · rintro ⟨d, o, l, rfl, ⟨h, he⟩ | h⟩
    · exact .view h he
    · exact .sview h

/-- A view valid through a dependency, its elements' views through what it
    holds, or of a static literal's text. -/
theorem ValOK.of_viewOr {d o l : Nat} {t : Ty}
    (h : (∃ dep ∈ P, ViewAt m dep d o l t) ∧ ElemViews m P d t H ∨ SViewAt m d o l t) :
    ValOK m (.slice t) (.view d o l) P H :=
  h.elim (fun h => .view h.1 h.2) .sview

theorem valOK_prod {a b : Ty} :
    ValOK m (.prod a b) v P H ↔ ∃ x y, v = .pair x y ∧ ValOK m a x (P ++ projHeld a H) H ∧ ValOK m b y (P ++ projHeld b H) H := by
  constructor
  · intro h; cases h with | pair hx hy => exact ⟨_, _, rfl, hx, hy⟩
  · rintro ⟨x, y, rfl, hx, hy⟩; exact .pair hx hy

theorem valOK_sum {a b : Ty} :
    ValOK m (.sum a b) v P H ↔
      (∃ x, v = .inl x ∧ ValOK m a x (P ++ projHeld a H) H) ∨ (∃ x, v = .inr x ∧ ValOK m b x (P ++ projHeld b H) H) := by
  constructor
  · intro h
    cases h with
    | inl hx => exact Or.inl ⟨_, rfl, hx⟩
    | inr hx => exact Or.inr ⟨_, rfl, hx⟩
  · rintro (⟨x, rfl, hx⟩ | ⟨x, rfl, hx⟩)
    · exact .inl hx
    · exact .inr hx

theorem valOK_fn {ms : List Nat} {q : Cross} :
    ValOK m (.fn ms q) v P H ↔
      ∃ fs te x cs, v = .pkg fs te ms x cs ∧ ValOK m te x (P ++ envDeps cs H) (envDeps cs H) ∧
        q.Fits te cs := by
  constructor
  · intro h; cases h with | pkg hx hq => exact ⟨_, _, _, _, rfl, hx, hq⟩
  · rintro ⟨f, te, x, cs, rfl, hx, hq⟩; exact .pkg hx hq

/-- An integer depends on nothing. -/
theorem ValOK.int_any {m' : Mem} {P' H' : List Dep} (h : ValOK m .int v P H) : ValOK m' .int v P' H' := by
  cases h; exact .int

end ValOK

/-- A2-drop.3: `peel_dtor` (`Semantics.lean`), now over the validity
    predicates too.  (Its names resolve where the rule is written.) -/
macro_rules
  | `(tactic| peel_dtor $τ $σ $hnd $hw) => do
    let hm := Lean.mkIdentFrom hnd (hnd.getId.appendAfter "_mu")
    `(tactic| (
      have $hnd := Ty.undtor_ne $τ
      have $hm := Ty.undtor_notMu $τ
      replace $hw := WFv.undtor $hw
      try simp only [← ArcIn.undtor_iff (τ := $τ)] at *
      try simp only [← SharesIn.undtor_iff (τ := $τ)] at *
      try simp only [← SharesOK.undtor_iff (τ := $τ)] at *
      try simp only [← ViewIn.undtor_iff (τ := $τ)] at *
      try simp only [← ViewsOK.undtor_iff (τ := $τ)] at *
      try simp only [← valOK_undtor (τ := $τ)] at *
      generalize ($τ).undtor = $σ at *))


def OwnedAt (m : Mem) (x : Var) (t : Val) : Prop := m.st x = some ⟨true, some t⟩

/-- No view stored in a tree points into that same tree's buffers (a struct
    never views its own field). -/
def SelfFree (T : Val) : Prop :=
  ∀ d o l, Sub (.view d o l) T → ∀ u c es, ¬ Sub (.node u c d es) T

/-- AGORA-1179: the view `(d, o, l)` of element type `s` a payload `p`
    stores: of a node of `p` itself, in bounds (a struct moved whole into an
    `Arc` with a view of its own buffer: the view lives as long as the block,
    and no step changes an `arc` payload, `BlkKeep`), or (AGORA-980) of a
    static literal's text among the blocks `B`, as `SViewAt` says of a slot's. -/
def PayView (B : Nat → Option Blk) (p : Val) (d o l : Nat) (s : Ty) : Prop :=
  (∃ c es, Sub (.node s c d es) p ∧ o + l ≤ es.length ∧ WFv (.vec s) (.node s c d es)) ∨
    (s = .int ∧ ∃ k bl c es, B k = some bl ∧ bl.kind = .static ∧ Sub (.node .int c d es) bl.rd ∧
      o + l ≤ es.length ∧ WFv (.vec .int) (.node .int c d es))

/-- AGORA-1179: every view a payload `p` of type `t` stores is a `PayView`. -/
def PaySelf (B : Nat → Option Blk) (t : Ty) (p : Val) : Prop :=
  ∀ s v, ViewIn t p s v → ∃ d o l, v = .view d o l ∧ PayView B p d o l s

/-- AGORA-1179: what a block may hold of views: none, or, an `arc` block of
    a type that holds no closure and no destructor value, only views of its
    own payload or of static text (`PaySelf`). -/
def Blk.ViewsOK (B : Nat → Option Blk) (bl : Blk) : Prop :=
  bl.ty.holdsView = false ∨
    bl.kind = .arc ∧ bl.ty.hasFn = false ∧ bl.ty.dtorFree = true ∧ ∀ p, bl.pay = some p → PaySelf B bl.ty p

/-- A payload's view stays one while the blocks are kept. -/
theorem PayView.blkLe {B B' : Nat → Option Blk} {p : Val} {d o l : Nat} {s : Ty} (h : PayView B p d o l s)
    (hb : BlkLe B B') : PayView B' p d o l s := by
  rcases h with h | ⟨ht, k, bl, c, es, hk, hks, hs, hl, hw⟩
  · exact Or.inl h
  · obtain ⟨bl', hk', hkp⟩ := hb k _ hk
    rw [hkp.2.2 (by rw [hks]; exact fun h => by cases h) (by rw [hks]; exact fun h => by cases h)] at hk'
    exact Or.inr ⟨ht, k, bl, c, es, hk', hks, hs, hl, hw⟩

theorem PaySelf.blkLe {B B' : Nat → Option Blk} {t : Ty} {p : Val} (h : PaySelf B t p) (hb : BlkLe B B') :
    PaySelf B' t p := fun s v hv => by
  obtain ⟨d, o, l, he, hp⟩ := h s v hv
  exact ⟨d, o, l, he, hp.blkLe hb⟩

theorem Blk.ViewsOK.blkLe {B B' : Nat → Option Blk} {bl : Blk} (h : bl.ViewsOK B) (hb : BlkLe B B') :
    bl.ViewsOK B' := by
  rcases h with h | ⟨ha, h1, h2, h3⟩
  · exact Or.inl h
  · exact Or.inr ⟨ha, h1, h2, fun p hp => (h3 p hp).blkLe hb⟩

theorem Blk.ViewsOK.of_blk {B B' : Nat → Option Blk} {bl : Blk} (h : bl.ViewsOK B) (hb : B' = B) :
    bl.ViewsOK B' := hb ▸ h

/-- A block that is no `arc` block holds no views. -/
theorem Blk.ViewsOK.noView {B : Nat → Option Blk} {bl : Blk} (h : bl.ViewsOK B) (hk : bl.kind ≠ .arc) : bl.ty.holdsView = false := by
  rcases h with h | ⟨h, _⟩
  · exact h
  · exact absurd h hk

/-- A block's type holds no closure that holds views. -/
theorem Blk.ViewsOK.noFnView {B : Nat → Option Blk} {bl : Blk} (h : bl.ViewsOK B) : bl.ty.holdsView = false ∨ bl.ty.hasFn = false := by
  rcases h with h | ⟨_, h, _⟩
  · exact Or.inl h
  · exact Or.inr h

/-- ... so its type is one an `Arc`'s payload may be of (`Ty.PayViews`). -/
theorem Blk.ViewsOK.payViews {B : Nat → Option Blk} {bl : Blk} (h : bl.ViewsOK B) : bl.ty.PayViews := by
  rcases h with h | ⟨_, h1, h2, _⟩
  · exact .of_noView h
  · exact ⟨h1, Or.inr h2⟩

/-- The facts are of the block's type, kind and payload. -/
theorem Blk.ViewsOK.of_eq {B : Nat → Option Blk} {bl bl' : Blk} (h : bl.ViewsOK B) (ht : bl'.ty = bl.ty)
    (hk : bl'.kind = bl.kind) (hp : bl'.kind = .arc → bl'.pay = bl.pay) : bl'.ViewsOK B := by
  rcases h with h | ⟨ha, h1, h2, h3⟩
  · exact Or.inl (ht ▸ h)
  · exact Or.inr ⟨hk.trans ha, ht ▸ h1, ht ▸ h2, fun p hq => ht ▸ h3 p ((hp (hk.trans ha)) ▸ hq)⟩

/-- A3.1: every block owns its payload tree, as a slot owns its tree: the
    tree's addresses appear once in it, in no owned tree and in no other
    block's payload, and are live and below `nid`.  The block's key was taken
    from `nid` too (a key is never an address), so a new one is fresh. -/
def BlkOwn (m : Mem) : Prop :=
  ∀ k bl, m.blk k = some bl → k < m.nid ∧ bl.tree.ids.Nodup ∧
    ∀ i ∈ bl.tree.ids, m.alloc i = true ∧ i < m.nid ∧ (∀ x T, OwnedAt m x T → i ∉ T.ids) ∧
      ∀ k' bl', k' ≠ k → m.blk k' = some bl' → i ∉ bl'.tree.ids

/-- A3.3: every view of a lock block (`rw_read`'s guard) reads the payload
    its lock block holds now: its payload is a share of that block and the
    block's payload, at the type `prod (lk t) t`.  (So the block's payload
    is in, and no writer has it checked out, while a view of it lives.) -/
def ViewsAt (B : Nat → Option Blk) : Prop :=
  ∀ k' bl, B k' = some bl → bl.kind = .view →
    ∃ k t p, bl = ⟨.prod (.lk t) t, .view, some (.pair (.lk k) p)⟩ ∧ B k = some ⟨t, .lock, some p⟩

/-- No view is left of the blocks of a store with no view. -/
theorem ViewsAt.of_none {B : Nat → Option Blk} (h : ∀ k bl, B k = some bl → bl.kind ≠ .view) : ViewsAt B :=
  fun k bl hk hv => absurd hv (h k bl hk)

/-- One owner per allocation, every owned address is live, and no owned tree
    views itself. -/
structure HeapOK (m : Mem) : Prop where
  nodup : ∀ x t, OwnedAt m x t → t.ids.Nodup
  disj  : ∀ x y t u, x ≠ y → OwnedAt m x t → OwnedAt m y u → ∀ i ∈ t.ids, i ∉ u.ids
  alloc : ∀ x t, OwnedAt m x t → ∀ i ∈ t.ids, m.alloc i = true ∧ i < m.nid
  /-- A3.1: the blocks own their payloads (`BlkOwn`). -/
  blk   : BlkOwn m
  /-- A3.3: every view reads its lock block's payload (`ViewsAt`). -/
  views : ViewsAt m.blk

/-- A3.1: a block's key was taken from `nid`, so a new one is fresh. -/
theorem HeapOK.bkey {m : Mem} (hh : HeapOK m) : ∀ k bl, m.blk k = some bl → k < m.nid :=
  fun k bl hk => (hh.blk k bl hk).1

/-- A3.1: an address a block's payload owns. -/
def PayAddr (m : Mem) (i : Nat) : Prop := ∃ k bl, m.blk k = some bl ∧ i ∈ bl.tree.ids

/-- No owned tree holds a payload's address. -/
theorem HeapOK.notPay {m : Mem} (hh : HeapOK m) {x : Var} {T : Val} (hT : OwnedAt m x T) {i : Nat}
    (hi : i ∈ T.ids) : ¬ PayAddr m i := fun ⟨k, bl, hk, hik⟩ =>
  ((hh.blk k bl hk).2.2 i hik).2.2.1 x T hT hi

/-- A payload's address is live and below `nid`. -/
theorem HeapOK.payAlloc {m : Mem} (hh : HeapOK m) {i : Nat} (hi : PayAddr m i) :
    m.alloc i = true ∧ i < m.nid := by
  obtain ⟨k, bl, hk, hik⟩ := hi
  exact ⟨((hh.blk k bl hk).2.2 i hik).1, ((hh.blk k bl hk).2.2 i hik).2.1⟩

/-- Blocks whose payloads own no address own them trivially. -/
theorem BlkOwn.of_none {m : Mem} (h : ∀ k bl, m.blk k = some bl → bl.tree.ids = [] ∧ k < m.nid) :
    BlkOwn m := fun k bl hk => by
  obtain ⟨h1, h2⟩ := h k bl hk
  rw [h1]; exact ⟨h2, List.nodup_nil, fun _ h => nomatch h⟩

/-- **The blocks' frame**: blocks as they were, `nid` later, their payloads'
    addresses as live as they were, and every owned tree holding no payload's
    address keep `BlkOwn`. -/
theorem BlkOwn.frame {m m' : Mem} (h : BlkOwn m) (hb : m'.blk = m.blk) (hn : m.nid ≤ m'.nid)
    (ha : ∀ i, PayAddr m i → m'.alloc i = m.alloc i)
    (hown : ∀ x T, OwnedAt m' x T → ∀ i ∈ T.ids, ¬ PayAddr m i) : BlkOwn m' := by
  intro k bl hk
  rw [hb] at hk
  obtain ⟨hkey, hnd, hall⟩ := h k bl hk
  refine ⟨Nat.lt_of_lt_of_le hkey hn, hnd, fun i hi => ?_⟩
  obtain ⟨ha1, hlt, _, hoth⟩ := hall i hi
  refine ⟨by rw [ha i ⟨k, bl, hk, hi⟩]; exact ha1, Nat.lt_of_lt_of_le hlt hn,
    fun x T hT hiT => hown x T hT i hiT ⟨k, bl, hk, hi⟩, fun k' bl' hk' hk'' => ?_⟩
  rw [hb] at hk''; exact hoth k' bl' hk' hk''

/-- A binding's slot agrees with its entry. -/
def SlotOK (m : Mem) (E : Entry) (sl : Slot) : Prop :=
  (E.mode ≠ .dyn → sl.own = E.mode.ownSlot) ∧
  (sl.own = true →
    E.ty.owning = true ∧ (∀ T, sl.val = some T → WFv E.ty T) ∧
    (E.live = true → ∃ T, sl.val = some T ∧ ViewsOK m E.ty T E.held)) ∧
  (sl.own = false →
    (E.live = true → ∃ v, sl.val = some v ∧ ValOK m E.ty v E.path E.held))

/-- AGORA-1197: a slot that does not own is a lend's, also for a `.dyn` entry
    (whose mode owns no slot statically). -/
theorem SlotOK.ownSlot_false {E : Entry} {sl : Slot} (ho : E.mode ≠ .dyn → sl.own = E.mode.ownSlot)
    (h : sl.own = false) : E.mode.ownSlot = false := by
  by_cases hd : E.mode = .dyn
  · rw [hd]; rfl
  · rw [← ho hd]; exact h

/-- …and a slot that owns is an owner's, unless the entry is `.dyn`. -/
theorem SlotOK.ownSlot_true {E : Entry} {sl : Slot} (ho : E.mode ≠ .dyn → sl.own = E.mode.ownSlot)
    (hd : E.mode ≠ .dyn) (h : sl.own = true) : E.mode.ownSlot = true := by
  rw [← ho hd]; exact h

/-- A slot whose entry statically owns is an owning slot: an owner is never
    `.dyn`. -/
theorem SlotOK.own_of_ownSlot {E : Entry} {sl : Slot} (ho : E.mode ≠ .dyn → sl.own = E.mode.ownSlot)
    (h : E.mode.ownSlot = true) : sl.own = true := by
  rw [ho (fun hd => by rw [hd] at h; cases h)]; exact h

/-- A2-drop.2: a binding `letd` made whose slot owns a value is armed, and
    the value's views are valid, whether its entry is live or not: the
    destructor reads them where the scope ends (after a join on which one
    path moved it, the entry is dead but the slot may own). -/
def ArmOK (m : Mem) (E : Entry) (sl : Slot) : Prop :=
  E.dbind = true → E.mode.ownSlot = true → ∀ T, sl.val = some T → E.dtor = true ∧ ViewsOK m E.ty T E.held

/-- The bindings of the run-time scopes a statement is inside of, innermost
    last: they are bound for as long as the statement runs. -/
def Stmt.spine : Stmt → List Var
  | .seq a _ => a.spine
  | .scope x s => x :: s.spine
  | .scopeD x _ s => x :: s.spine
  | .rbind p s => p :: s.spine
  | .frozen _ _ s => s.spine
  | .catchR _ _ s => s.spine
  | .scopeL _ _ x s => x :: s.spine
  | .block s => s.spine
  | .give _ _ _ s => s.spine
  | _ => []

/-- AGORA-937 (3d, route U, PR B2): the names a statement may kill. A
    `frozen` frame's list is no kill site: what it freezes is lent out inside,
    and a call frame's list holds every older binding (`zOf`). -/
def Stmt.killVars : Stmt → List Var
  | .skip => []
  | .seq a b => a.killVars ++ b.killVars
  | .letv x r s => x :: r.vars ++ s.killVars
  | .letcall x _ args s => x :: args ++ s.killVars
  | .assign x r => x :: r.vars
  | .ite c a b => c.vars ++ a.killVars ++ b.killVars
  | .while c s => c.vars ++ s.killVars
  | .push x y => [x, y]
  | .free x => [x]
  | .scope x s => x :: s.killVars
  | .rbind p s => p :: s.killVars
  | .frozen _ _ s => s.killVars
  | .panic => []
  | .letrec x _ s => x :: s.killVars
  | .catchR x _ s => x :: s.killVars
  | .unpair y x z s => y :: x :: z :: s.killVars
  | .callc x c _ _ zs s => x :: c :: zs ++ s.killVars
  | .letd x _ r s => x :: r.vars ++ s.killVars
  | .scopeD x _ s => x :: s.killVars
  | .edit _ x op => x :: op.vars
  | .withLock a x s => x :: a :: s.killVars
  | .scopeL _ _ x s => x :: s.killVars
  | .insert x i y => x :: y :: i.vars
  | .withElem v i x s => x :: v :: i.vars ++ s.killVars
  | .callcE x c _ zs s => x :: c :: zs ++ s.killVars
  | .block s => s.killVars
  | .give v _ x s => v :: x :: s.killVars
  | .exit _ => []
  | .loop s => s.killVars
  | .takeB x i y s => y :: x :: i.vars ++ s.killVars

/-- A running scope's binding is a variable of the statement. -/
theorem Stmt.spine_sub_vars (s : Stmt) : ∀ v ∈ s.spine, v ∈ s.vars := by
  induction s <;> intro v h <;> simp only [Stmt.spine, Stmt.vars, List.mem_cons, List.mem_append] at h ⊢
  all_goals first
    | (rcases h with h | h <;> simp_all)
    | simp_all

/-- ... and a name the statement may kill. -/
theorem Stmt.spine_sub_killVars (s : Stmt) : ∀ v ∈ s.spine, v ∈ s.killVars := by
  induction s <;> intro v h <;> simp only [Stmt.spine, Stmt.killVars, List.mem_cons, List.mem_append] at h ⊢
  all_goals first
    | (rcases h with h | h <;> simp_all)
    | simp_all

/-- An address is covered: a tree some binding owns holds it, or (A3.1) a
    live block's payload owns it. -/
def Covered (m : Mem) (i : Nat) : Prop := (∃ x t, OwnedAt m x t ∧ i ∈ t.ids) ∨ PayAddr m i

/-- Nothing leaks: every live address is covered. -/
def Covers (m : Mem) : Prop := ∀ i, m.alloc i = true → Covered m i

/-- A3.1: the roots (`Slot.Root`, AGORA-1158) a `recover` frame's store
    `m0` holds outside the scopes `sp` the frame has opened, and its result
    `x`. -/
def OutVals (m0 : Mem) (x : Var) (sp : List Var) (v : Val) : Prop :=
  ∃ y sl, y ∉ sp ∧ y ≠ x ∧ m0.st y = some sl ∧ sl.Root v

/-- A `recover` frame returns to its caller's store: every binding outside
    the frames it has opened (and its result `x`) is as the caller left it,
    and (A3.1) so is every block those bindings reach (the sweep keeps
    them).  A3.2's second cut: reach through payloads that are read
    (`rdBlk`), which is what the bindings' facts read; a lock's payload, and
    so what it reaches, may change inside the frame. -/
def CatchOK (m : Mem) : Stmt → Prop
  | .seq a _ => CatchOK m a
  | .scope _ s => CatchOK m s
  | .scopeD _ _ s => CatchOK m s
  | .rbind _ s => CatchOK m s
  | .frozen _ _ s => CatchOK m s
  | .catchR x m0 s => (∀ v, v ∉ s.spine → v ≠ x → m.st v = m0.st v) ∧
      x ∉ s.spine ∧ m0.nv ≤ m.nv ∧
      (∀ k bl, m0.blk k = some bl → Reached (OutVals m0 x s.spine) (rdBlk m0.blk) k →
        ∃ bl', m.blk k = some bl' ∧ BlkKeep bl bl') ∧
      CatchOK m s
  | .scopeL _ _ _ s => CatchOK m s
  | .block s => CatchOK m s
  | .give _ _ _ s => CatchOK m s
  | _ => True

/-- A borrowed parameter depends only on what was bound before its call: on
    no binding of a run-time scope the call's body has opened. A panic that
    unwinds those scopes therefore leaves its dependencies bound. -/
def PinOK (Γ : Ctx) : Stmt → Prop
  | .seq a _ => PinOK Γ a
  | .scope _ s => PinOK Γ s
  | .scopeD _ _ s => PinOK Γ s
  | .rbind p s => (∀ E, Γ p = some E → E.mode = .rootb → ∀ r ∈ roots E.vdeps, r ∉ s.spine) ∧ PinOK Γ s
  | .frozen _ _ s => PinOK Γ s
  | .catchR _ _ s => PinOK Γ s
  | .scopeL _ _ _ s => PinOK Γ s
  | .block s => PinOK Γ s
  | .give _ _ _ s => PinOK Γ s
  | _ => True

/-- A2-drop.2: a binding `letd` made depends, in memory, on no binding of
    a run-time scope opened inside its own frame, so a panic that unwinds
    those scopes leaves its views bound (nurlc #254). -/
def DtorIn (Γ : Ctx) (x : Var) (s : Stmt) : Prop :=
  ∀ E, Γ x = some E → E.dbind = true → E.mode.ownSlot = true → (E.ty ≠ .int ∨ E.mode = .rootb) →
    ∀ d ∈ E.vdeps, d.kind.isName = false → d.root ∉ s.spine

def DtorPinOK (Γ : Ctx) : Stmt → Prop
  | .seq a _ => DtorPinOK Γ a
  | .scope x s => DtorIn Γ x s ∧ DtorPinOK Γ s
  | .scopeD x _ s => DtorIn Γ x s ∧ DtorPinOK Γ s
  | .rbind p s => DtorIn Γ p s ∧ DtorPinOK Γ s
  | .frozen _ _ s => DtorPinOK Γ s
  | .catchR _ _ s => DtorPinOK Γ s
  | .scopeL _ _ x s => DtorIn Γ x s ∧ DtorPinOK Γ s
  | .block s => DtorPinOK Γ s
  | .give _ _ _ s => DtorPinOK Γ s
  | _ => True

/-- A statement inside no run-time scope pins nothing. -/
theorem DtorPinOK.of_spine_nil {Γ : Ctx} {s : Stmt} (h : s.spine = []) : DtorPinOK Γ s := by
  induction s with
  | seq a _ iha _ => exact iha h
  | frozen _ _ k ih => exact ih h
  | block k ih => exact ih h
  | give _ _ _ k ih => exact ih h
  | catchR _ _ k ih => exact ih h
  | scope _ _ _ => simp [Stmt.spine] at h
  | scopeD _ _ _ _ => simp [Stmt.spine] at h
  | rbind _ _ _ => simp [Stmt.spine] at h
  | scopeL _ _ _ _ _ => simp [Stmt.spine] at h
  | _ => trivial

/-- `DtorPinOK` reads only what the `letd` bindings view: a context that
    keeps them, or views less, keeps it. -/
theorem DtorPinOK.of_dbind {Γ Γ' : Ctx}
    (h : ∀ v E', Γ' v = some E' → E'.dbind = true → E'.mode.ownSlot = true →
      (E'.ty ≠ .int ∨ E'.mode = .rootb) → ∃ E, Γ v = some E ∧ E.dbind = true ∧ E.mode.ownSlot = true ∧
        (E.ty ≠ .int ∨ E.mode = .rootb) ∧ ∀ d ∈ E'.vdeps, d.kind.isName = false → d ∈ E.vdeps)
    {s : Stmt} (hp : DtorPinOK Γ s) : DtorPinOK Γ' s := by
  have hin : ∀ x k, DtorIn Γ x k → DtorIn Γ' x k := by
    intro x k hx E' hE' hd hos hn d hdd hnm
    obtain ⟨E, hE, hd0, hos0, hn0, hsub⟩ := h x E' hE' hd hos hn
    exact hx E hE hd0 hos0 hn0 d (hsub d hdd hnm) hnm
  induction s with
  | seq a _ iha _ => exact iha hp
  | scope x k ih => exact ⟨hin x k hp.1, ih hp.2⟩
  | scopeD x _ k ih => exact ⟨hin x k hp.1, ih hp.2⟩
  | rbind p k ih => exact ⟨hin p k hp.1, ih hp.2⟩
  | frozen _ _ k ih => exact ih hp
  | block k ih => exact ih hp
  | give _ _ _ k ih => exact ih hp
  | catchR _ _ k ih => exact ih hp
  | scopeL _ _ x k ih => exact ⟨hin x k hp.1, ih hp.2⟩
  | _ => trivial

theorem dtorOut_nil {Γ : Ctx} {s : Stmt} (h : s.spine = []) :
    ∀ v E, Γ v = some E → E.dbind = true → E.mode.ownSlot = true → (E.ty ≠ .int ∨ E.mode = .rootb) →
      v ∉ s.spine → ∀ d ∈ E.vdeps, d.kind.isName = false → d.root ∉ s.spine :=
  fun _ _ _ _ _ _ _ _ _ _ hr => by rw [h] at hr; cases hr

/-- `PinOK` reads only borrowed parameters: a context that keeps them keeps it. -/
theorem PinOK.of_rootb {Γ Γ' : Ctx} (h : ∀ p E, Γ' p = some E → E.mode = .rootb → Γ p = some E)
    {s : Stmt} (hp : PinOK Γ s) : PinOK Γ' s := by
  induction s with
  | seq a _ iha _ => exact iha hp
  | scope _ k ih => exact ih hp
  | scopeD _ _ k ih => exact ih hp
  | rbind p k ih => exact ⟨fun E hE hm => hp.1 E (h p E hE hm) hm, ih hp.2⟩
  | frozen _ _ k ih => exact ih hp
  | block k ih => exact ih hp
  | give _ _ _ k ih => exact ih hp
  | catchR _ _ k ih => exact ih hp
  | scopeL _ _ _ k ih => exact ih hp
  | _ => trivial

/-- A statement inside no run-time scope is inside no call either. -/
theorem PinOK.of_spine_nil {Γ : Ctx} {s : Stmt} (h : s.spine = []) : PinOK Γ s := by
  induction s with
  | seq a _ iha _ => exact iha h
  | frozen _ _ k ih => exact ih h
  | block k ih => exact ih h
  | give _ _ _ k ih => exact ih h
  | catchR _ _ k ih => exact ih h
  | scope _ _ _ => simp [Stmt.spine] at h
  | scopeD _ _ _ _ => simp [Stmt.spine] at h
  | rbind _ _ _ => simp [Stmt.spine] at h
  | scopeL _ _ _ _ _ => simp [Stmt.spine] at h
  | _ => trivial

theorem pinOut_nil {Γ : Ctx} {s : Stmt} (h : s.spine = []) :
    ∀ p E, Γ p = some E → E.mode = .rootb → p ∉ s.spine → ∀ r ∈ roots E.vdeps, r ∉ s.spine :=
  fun _ _ _ _ _ _ _ hr => by rw [h] at hr; cases hr

/-! ### Agora #871: what an exit leaves behind

The frames an exit leaves (`ExitAt`) are the run-time scopes the statement
is inside of, each around nothing left to run: the same spine, so what the
invariant says of the frames it says of them. -/

theorem ExitAt.spine {s e : Stmt} {n : Nat} (h : ExitAt s n e) : e.spine = s.spine := by
  induction h with
  | exit => rfl
  | seq _ ih => exact ih
  | scope _ ih => simp [Stmt.spine, ih]
  | scopeD _ ih => simp [Stmt.spine, ih]
  | block _ ih => exact ih
  | give _ ih => exact ih

theorem ExitAt.vars {s e : Stmt} {n : Nat} (h : ExitAt s n e) : ∀ v ∈ e.vars, v ∈ s.vars := by
  induction h with
  | exit => intro v hv; simp [Stmt.vars] at hv
  | seq _ ih => intro v hv; exact List.mem_append_left _ (ih v hv)
  | scope _ ih =>
    intro v hv
    simp only [Stmt.vars, List.mem_cons] at hv ⊢
    rcases hv with h | h
    · exact Or.inl h
    · exact Or.inr (ih v h)
  | scopeD _ ih =>
    intro v hv
    simp only [Stmt.vars, List.mem_cons] at hv ⊢
    rcases hv with h | h
    · exact Or.inl h
    · exact Or.inr (ih v h)
  | block _ ih => exact ih
  | give _ ih =>
    intro v hv
    simp only [Stmt.vars, List.mem_cons] at hv ⊢
    rcases hv with h | h | h
    · exact Or.inl h
    · exact Or.inr (Or.inl h)
    · exact Or.inr (Or.inr (ih v h))

theorem ExitAt.killVars {s e : Stmt} {n : Nat} (h : ExitAt s n e) : ∀ v ∈ e.killVars, v ∈ s.killVars := by
  induction h with
  | exit => intro v hv; simp [Stmt.killVars] at hv
  | seq _ ih => intro v hv; exact List.mem_append_left _ (ih v hv)
  | scope _ ih =>
    intro v hv
    simp only [Stmt.killVars, List.mem_cons] at hv ⊢
    rcases hv with h | h
    · exact Or.inl h
    · exact Or.inr (ih v h)
  | scopeD _ ih =>
    intro v hv
    simp only [Stmt.killVars, List.mem_cons] at hv ⊢
    rcases hv with h | h
    · exact Or.inl h
    · exact Or.inr (ih v h)
  | block _ ih => exact ih
  | give _ ih =>
    intro v hv
    simp only [Stmt.killVars, List.mem_cons] at hv ⊢
    rcases hv with h | h | h
    · exact Or.inl h
    · exact Or.inr (Or.inl h)
    · exact Or.inr (Or.inr (ih v h))

theorem ExitAt.catchOK {m : Mem} {s e : Stmt} {n : Nat} (h : ExitAt s n e) (hc : CatchOK m s) :
    CatchOK m e := by
  induction h with
  | exit => trivial
  | seq _ ih => exact ih hc
  | scope _ ih => exact ih hc
  | scopeD _ ih => exact ih hc
  | block _ ih => exact ih hc
  | give _ ih => exact ih hc

theorem ExitAt.pinOK {Γ : Ctx} {s e : Stmt} {n : Nat} (h : ExitAt s n e) (hc : PinOK Γ s) :
    PinOK Γ e := by
  induction h with
  | exit => trivial
  | seq _ ih => exact ih hc
  | scope _ ih => exact ih hc
  | scopeD _ ih => exact ih hc
  | block _ ih => exact ih hc
  | give _ ih => exact ih hc

theorem ExitAt.dtorPinOK {Γ : Ctx} {s e : Stmt} {n : Nat} (h : ExitAt s n e) (hc : DtorPinOK Γ s) :
    DtorPinOK Γ e := by
  induction h with
  | exit => trivial
  | seq _ ih => exact ih hc
  | scope he ih =>
    exact ⟨fun E hE hd hos hn d hdd hnm => by rw [he.spine]; exact hc.1 E hE hd hos hn d hdd hnm, ih hc.2⟩
  | scopeD he ih =>
    exact ⟨fun E hE hd hos hn d hdd hnm => by rw [he.spine]; exact hc.1 E hE hd hos hn d hdd hnm, ih hc.2⟩
  | block _ ih => exact ih hc
  | give _ ih => exact ih hc

/-- A borrowed parameter is anchored: what it borrows from, and what the
    closures it holds only read, are lent out (`F`) for as long as it is
    bound.  (What those closures may change is pinned: no rule replaces it,
    `NoPin`.) -/
def Anchored (E : Entry) (F : List Var) : Prop :=
  ∀ d ∈ E.vdeps, d.kind.bound = .none → d.root ∈ F

/-- AGORA-937 (3d, route U): anchored in `F`, or (a lent `Vec`'s view of
    memory it holds) by a root changed only strictly inside its elements
    (`HeldAnch`). What the memory lemmas assume (`RootbAnch`); where the
    statement runs, `Inv.anch` asks the stricter `Anchored`. -/
def AnchoredH (E : Entry) (F : List Var) : Prop :=
  ∀ d ∈ E.vdeps, d.kind.bound = .none → d.root ∈ F ∨ HeldAnch E d

theorem Anchored.toH {E : Entry} {F : List Var} (h : Anchored E F) : AnchoredH E F :=
  fun d hd hb => Or.inl (h d hd hb)

/-- The borrowed parameters' anchors. -/
def RootbAnch (Γ : Ctx) (F : List Var) : Prop :=
  ∀ p E, Γ p = some E → E.mode = .rootb → AnchoredH E F

/-- AGORA-937 (3d, route U): the borrowed parameters' anchors where the
    statement runs (`Inv.anch` at a leaf, `StmtT.catchR`): every one in `F`. -/
def RootbAnchF (Γ : Ctx) (F : List Var) : Prop :=
  ∀ p E, Γ p = some E → E.mode = .rootb → Anchored E F

theorem RootbAnchF.toH {Γ : Ctx} {F : List Var} (h : RootbAnchF Γ F) : RootbAnch Γ F :=
  fun p E hp hm => (h p E hp hm).toH

/-- AGORA-937 (3d, route U, PR B2): anchored in `F`, or by a lent `Vec`'s
    held anchor (`HeldAnch`) at a root that is none of `V` - the variables
    of the statement that runs (`Inv.anch`) - and whose elements hold no
    views. A binding the statement names is so no held anchor's root, and
    a kill of it spares them (`NoHeld.of_anchS`); so is a root a change
    through a borrow kills at `.view` (`editBV`, whose root's type holds
    views: `NoHeldV.of_anchS`). -/
def AnchoredS (Γ : Ctx) (E : Entry) (F V : List Var) : Prop :=
  ∀ d ∈ E.vdeps, d.kind.bound = .none → d.root ∈ F ∨
    (HeldAnch E d ∧ d.root ∉ V ∧ ∃ Er, Γ d.root = some Er ∧ Er.ty.holdsView = false)

theorem Anchored.toS {E : Entry} {F : List Var} (h : Anchored E F) (Γ : Ctx) (V : List Var) :
    AnchoredS Γ E F V :=
  fun d hd hb => Or.inl (h d hd hb)

theorem AnchoredS.toH {Γ : Ctx} {E : Entry} {F V : List Var} (h : AnchoredS Γ E F V) : AnchoredH E F :=
  fun d hd hb => (h d hd hb).imp id And.left

theorem AnchoredS.mono {Γ : Ctx} {E : Entry} {F F' V : List Var} (h : AnchoredS Γ E F V)
    (hF : ∀ v ∈ F, v ∈ F') : AnchoredS Γ E F' V :=
  fun d hd hb => (h d hd hb).imp (hF _) id

/-- ... for fewer variables. -/
theorem AnchoredS.anti {Γ : Ctx} {E : Entry} {F V V' : List Var} (h : AnchoredS Γ E F V)
    (hV : ∀ v ∈ V', v ∈ V) : AnchoredS Γ E F V' :=
  fun d hd hb => (h d hd hb).imp id fun ⟨ha, hn, hr⟩ => ⟨ha, fun h' => hn (hV _ h'), hr⟩

/-- Two of them for one entry, the first through `Γ`: anchored for both sets
    of variables at once. -/
theorem AnchoredS.union {Γ Γ0 : Ctx} {E : Entry} {F V1 V2 : List Var} (h1 : AnchoredS Γ E F V1)
    (h2 : AnchoredS Γ0 E F V2) : AnchoredS Γ E F (V1 ++ V2) := fun d hd hb => by
  rcases h1 d hd hb with h | ⟨ha, hn1, hr⟩
  · exact Or.inl h
  rcases h2 d hd hb with h | ⟨_, hn2, _⟩
  · exact Or.inl h
  exact Or.inr ⟨ha, fun h => (List.mem_append.mp h).elim hn1 hn2, hr⟩

/-- ... the first anchored where `Z` is lent out too (a `frozen` scope's
    inner invariant), `Z` among the second's variables. -/
theorem AnchoredS.union' {Γ Γ0 : Ctx} {E : Entry} {F Z V1 V2 : List Var} (h1 : AnchoredS Γ E (F ++ Z) V1)
    (h2 : AnchoredS Γ0 E F V2) (hZ : ∀ v ∈ Z, v ∈ V2) : AnchoredS Γ E F (V1 ++ V2) := fun d hd hb => by
  rcases h2 d hd hb with h | ⟨_, hn2, _⟩
  · exact Or.inl h
  rcases h1 d hd hb with h | ⟨ha, hn1, hr⟩
  · rcases List.mem_append.mp h with h | h
    · exact Or.inl h
    · exact absurd (hZ _ h) hn2
  exact Or.inr ⟨ha, fun h => (List.mem_append.mp h).elim hn1 hn2, hr⟩

/-- ... in a context that keeps the type of each binding outside `V` (a
    held anchor's root is none of `V`). -/
theorem AnchoredS.of_tyV {Γ Γ' : Ctx} {E : Entry} {F V : List Var} (h : AnchoredS Γ E F V)
    (hty : ∀ r Er, Γ r = some Er → r ∉ V → ∃ Er', Γ' r = some Er' ∧ Er'.ty = Er.ty) : AnchoredS Γ' E F V :=
  fun d hd hb => (h d hd hb).imp id fun ⟨ha, hn, Er, hEr, hv⟩ => by
    obtain ⟨Er', h', ht⟩ := hty _ _ hEr hn
    exact ⟨ha, hn, Er', h', ht ▸ hv⟩

/-- ... for more variables, each an old one or bound nowhere in `Γ` (a fresh
    one): a held anchor's root is bound. -/
theorem AnchoredS.extend {Γ : Ctx} {E : Entry} {F V V' : List Var} (h : AnchoredS Γ E F V)
    (hV : ∀ v ∈ V', v ∈ V ∨ Γ v = none) : AnchoredS Γ E F V' :=
  fun d hd hb => (h d hd hb).imp id fun ⟨ha, hn, Er, hEr, hr⟩ =>
    ⟨ha, (fun h' => by
      rcases hV _ h' with h' | h'
      · exact hn h'
      · rw [hEr] at h'; cases h'), Er, hEr, hr⟩

/-- ... in a context that keeps each binding's type. -/
theorem AnchoredS.of_ty {Γ Γ' : Ctx} {E : Entry} {F V : List Var} (h : AnchoredS Γ E F V)
    (hty : ∀ r Er, Γ r = some Er → ∃ Er', Γ' r = some Er' ∧ Er'.ty = Er.ty) : AnchoredS Γ' E F V :=
  fun d hd hb => (h d hd hb).imp id fun ⟨ha, hn, Er, hEr, hv⟩ => by
    obtain ⟨Er', h', ht⟩ := hty _ _ hEr
    exact ⟨ha, hn, Er', h', ht ▸ hv⟩

/-- ... where a fresh binding is added: a held anchor's root is bound. -/
theorem AnchoredS.setE_none {Γ : Ctx} {E : Entry} {F V : List Var} (h : AnchoredS Γ E F V) {z : Var}
    (hz : Γ z = none) (Ez : Entry) : AnchoredS (setE Γ z Ez) E F V :=
  h.of_ty fun r Er hr => by
    have hrz : r ≠ z := fun e => by subst e; rw [hz] at hr; cases hr
    exact ⟨Er, by simp [setE, upd, hrz, hr], rfl⟩

/-- The borrowed parameters' anchors where a statement of variables `V`
    runs (`Inv.leafAnchS`). -/
def RootbAnchS (Γ : Ctx) (F V : List Var) : Prop :=
  ∀ p E, Γ p = some E → E.mode = .rootb → AnchoredS Γ E F V

theorem RootbAnchS.toH {Γ : Ctx} {F V : List Var} (h : RootbAnchS Γ F V) : RootbAnch Γ F :=
  fun p E hp hm => (h p E hp hm).toH

theorem RootbAnchF.toS {Γ : Ctx} {F : List Var} (h : RootbAnchF Γ F) (V : List Var) : RootbAnchS Γ F V :=
  fun p E hp hm => (h p E hp hm).toS Γ V

theorem RootbAnchS.anti {Γ : Ctx} {F V V' : List Var} (h : RootbAnchS Γ F V) (hV : ∀ v ∈ V', v ∈ V) :
    RootbAnchS Γ F V' :=
  fun p E hp hm => (h p E hp hm).anti hV

theorem RootbAnchS.mono {Γ : Ctx} {F F' V : List Var} (h : RootbAnchS Γ F V) (hF : ∀ v ∈ F, v ∈ F') :
    RootbAnchS Γ F' V :=
  fun p E hp hm => (h p E hp hm).mono hF

/-- ... kept where the borrowed parameters keep their entries, every binding
    its mode and type, and the domain is the same. -/
theorem RootbAnchS.of_rel {Γ Γ1 : Ctx} {F V : List Var} (h : RootbAnchS Γ F V)
    (hdom : ∀ x, (Γ1 x).isSome = (Γ x).isSome)
    (hcm : ∀ x E1, Γ1 x = some E1 → ∃ E0, Γ x = some E0 ∧ E1.mode = E0.mode ∧ E1.ty = E0.ty)
    (hrb : ∀ p Ep, Γ p = some Ep → Ep.mode = .rootb → Γ1 p = some Ep) : RootbAnchS Γ1 F V := by
  have hty : ∀ r Er, Γ r = some Er → ∃ Er', Γ1 r = some Er' ∧ Er'.ty = Er.ty := by
    intro r Er hr
    cases h1 : Γ1 r with
    | none => have := hdom r; rw [h1, hr] at this; cases this
    | some Er' =>
      obtain ⟨E0, h0, _, ht⟩ := hcm r Er' h1
      rw [hr] at h0; cases h0; exact ⟨Er', rfl, ht⟩
  intro p E hp hm
  obtain ⟨E0, h0, hm0, _⟩ := hcm p E hp
  rw [hm] at hm0
  have := hrb p E0 h0 hm0.symm
  rw [hp] at this; cases this
  exact (h p _ h0 hm0.symm).of_ty hty


theorem Anchored.mono {E : Entry} {F F' : List Var} (h : Anchored E F) (hF : ∀ v ∈ F, v ∈ F') :
    Anchored E F' :=
  fun d hd hb => hF _ (h d hd hb)

theorem AnchoredH.mono {E : Entry} {F F' : List Var} (h : AnchoredH E F) (hF : ∀ v ∈ F, v ∈ F') :
    AnchoredH E F' :=
  fun d hd hb => (h d hd hb).imp (hF _) id

/-! #### AGORA-937: anchoring with regions

A callee's lent parameter that holds views holds them of its region
(`regionP`), past its frame. Where the callee's body is typed
(`StmtT.ctxRel`), such a dependency is anchored by the region: no rule
kills a region at `.view` (`RegionSpared`). A frame binds no region
(`MInv.noRegion`), so there `RootbAnch` is all that is asked. -/

/-- A dependency on a region by its handle (what a lent parameter holding
    views holds of its region, `regionP`): an ordinary one, or a sealed one,
    of no owning type (AGORA-1316). -/
def RegionView (Γ : Ctx) (d : Dep) : Prop :=
  d.kind = .self ∧ ∃ Er, Γ d.root = some Er ∧ Er.mode = .region ∧ Er.ty.owning = false

/-- Anchored in `F`, or through a view of a region. -/
def AnchoredIn (Γ : Ctx) (E : Entry) (F : List Var) : Prop :=
  ∀ d ∈ E.vdeps, d.kind.bound = .none → d.root ∈ F ∨ RegionView Γ d

/-- The borrowed parameters' anchors, regions allowed. -/
def RootbAnchR (Γ : Ctx) (F : List Var) : Prop :=
  ∀ p E, Γ p = some E → E.mode = .rootb → AnchoredIn Γ E F

theorem RootbAnch.toR {Γ : Ctx} {F : List Var} (h : ∀ p E, Γ p = some E → E.mode = .rootb → Anchored E F) :
    RootbAnchR Γ F :=
  fun p E hp hm d hd hb => Or.inl (h p E hp hm d hd hb)

theorem AnchoredIn.mono {Γ : Ctx} {E : Entry} {F F' : List Var} (h : AnchoredIn Γ E F)
    (hF : ∀ v ∈ F, v ∈ F') : AnchoredIn Γ E F' :=
  fun d hd hb => (h d hd hb).imp (hF _) id

/-- With no region bound, the two agree. -/
theorem RootbAnchR.toAnch {Γ : Ctx} {F : List Var} (h : RootbAnchR Γ F)
    (hnr : ∀ v E, Γ v = some E → E.mode ≠ .region) : RootbAnch Γ F := fun p E hp hm d hd hb => by
  rcases h p E hp hm d hd hb with h | ⟨_, Er, hEr, hr⟩
  · exact Or.inl h
  · exact absurd hr.1 (hnr _ _ hEr)

/-- ... in `F` itself. -/
theorem RootbAnchR.toAnchF {Γ : Ctx} {F : List Var} (h : RootbAnchR Γ F)
    (hnr : ∀ v E, Γ v = some E → E.mode ≠ .region) : RootbAnchF Γ F := fun p E hp hm d hd hb => by
  rcases h p E hp hm d hd hb with h | ⟨_, Er, hEr, hr⟩
  · exact h
  · exact absurd hr.1 (hnr _ _ hEr)

/-- An anchoring through `Γ` holds through `Γ'` where every region of `Γ`
    is still one. -/
theorem AnchoredIn.of_regions {Γ Γ' : Ctx} {E : Entry} {F : List Var} (h : AnchoredIn Γ E F)
    (hreg : ∀ v Er, Γ v = some Er → Er.mode = .region → Er.ty.owning = false →
      ∃ Er', Γ' v = some Er' ∧ Er'.mode = .region ∧ Er'.ty.owning = false) :
    AnchoredIn Γ' E F := fun d hd hb =>
  (h d hd hb).imp id fun ⟨hk, _, hEr, hr, ht⟩ => ⟨hk, hreg _ _ hEr hr ht⟩

/-- AGORA-937 (3d, route U, PR B2): the borrowed parameters' anchors where a
    kill's context is typed at a leaf: in `F`, a view of a region, or a lent
    `Vec`'s held anchor (`HeldAnch`), which a kill spares where it is told so
    (`HeldSpared`, `killE_rootbRH`). -/
def RootbAnchRH (Γ : Ctx) (F : List Var) : Prop :=
  ∀ p E, Γ p = some E → E.mode = .rootb → ∀ d ∈ E.vdeps, d.kind.bound = .none →
    d.root ∈ F ∨ RegionView Γ d ∨ HeldAnch E d

theorem RootbAnchR.toRH {Γ : Ctx} {F : List Var} (h : RootbAnchR Γ F) : RootbAnchRH Γ F :=
  fun p E hp hm d hd hb => (h p E hp hm d hd hb).imp id Or.inl

theorem RootbAnchS.toRH {Γ : Ctx} {F V : List Var} (h : RootbAnchS Γ F V) : RootbAnchRH Γ F :=
  fun p E hp hm d hd hb => (h p E hp hm d hd hb).imp id fun h' => Or.inr h'.1

/-- AGORA-937 (B3): the borrowed parameters' anchors at a call (`CallA`):
    in `F`, through a region (a callee's body), or held of a root that is
    none of `V` (the call's arguments) and holds no views. -/
def RootbAnchRS (Γ : Ctx) (F V : List Var) : Prop :=
  ∀ p E, Γ p = some E → E.mode = .rootb → ∀ d ∈ E.vdeps, d.kind.bound = .none →
    d.root ∈ F ∨ RegionView Γ d ∨
    (HeldAnch E d ∧ d.root ∉ V ∧ ∃ Er, Γ d.root = some Er ∧ Er.ty.holdsView = false)

theorem RootbAnchR.toRS {Γ : Ctx} {F : List Var} (h : RootbAnchR Γ F) (V : List Var) : RootbAnchRS Γ F V :=
  fun p E hp hm d hd hb => (h p E hp hm d hd hb).imp id Or.inl

theorem RootbAnchS.toRS {Γ : Ctx} {F V : List Var} (h : RootbAnchS Γ F V) : RootbAnchRS Γ F V :=
  fun p E hp hm d hd hb => (h p E hp hm d hd hb).imp id Or.inr

theorem RootbAnchRS.mono {Γ : Ctx} {F F' V : List Var} (h : RootbAnchRS Γ F V) (hF : ∀ v ∈ F, v ∈ F') :
    RootbAnchRS Γ F' V :=
  fun p E hp hm d hd hb => (h p E hp hm d hd hb).imp (hF _) id

theorem RootbAnchRS.anti {Γ : Ctx} {F V V' : List Var} (h : RootbAnchRS Γ F V) (hV : ∀ v ∈ V', v ∈ V) :
    RootbAnchRS Γ F V' :=
  fun p E hp hm d hd hb => (h p E hp hm d hd hb).imp id
    (Or.imp id fun ⟨ha, hn, hr⟩ => ⟨ha, fun h' => hn (hV _ h'), hr⟩)

/-- A fresh binding with an entry other than a borrowed parameter's keeps
    the anchors. -/
theorem RootbAnchRS.setE {Γ : Ctx} {F V : List Var} (h : RootbAnchRS Γ F V) {x : Var} {E : Entry}
    (hE : E.mode ≠ .rootb) (hx : Γ x = none) : RootbAnchRS (A2.setE Γ x E) F V := fun p Ep hp hm d hd hb => by
  by_cases hpx : p = x
  · subst hpx; simp [A2.setE, upd] at hp; subst hp; exact absurd hm hE
  · have hp' : Γ p = some Ep := by simpa [A2.setE, upd, hpx] using hp
    rcases h p Ep hp' hm d hd hb with h1 | ⟨hk, Er, hEr, hr⟩ | ⟨ha, hn, Er, hEr, hv⟩
    · exact Or.inl h1
    · have hdx : d.root ≠ x := fun e => by rw [e, hx] at hEr; cases hEr
      exact Or.inr (Or.inl ⟨hk, Er, by simp [A2.setE, upd, hdx, hEr], hr⟩)
    · have hdx : d.root ≠ x := fun e => by rw [e, hx] at hEr; cases hEr
      exact Or.inr (Or.inr ⟨ha, hn, Er, by simp [A2.setE, upd, hdx, hEr], hv⟩)

/-- ... where no binding is a region (a run-time context), the region
    disjunct is void. -/
theorem RootbAnchRS.toS {Γ : Ctx} {F V : List Var} (h : RootbAnchRS Γ F V)
    (hnr : ∀ v E, Γ v = some E → E.mode ≠ .region) : RootbAnchS Γ F V := fun p E hp hm d hd hb => by
  rcases h p E hp hm d hd hb with h | ⟨_, Er, hEr, hr⟩ | h
  · exact Or.inl h
  · exact absurd hr.1 (hnr _ _ hEr)
  · exact Or.inr h


/-- A2-drop.3d, Agora #610: what the invariant asks of a block's destructor
    values.  A view owns nothing (its tree is empty, `Blk.tree_view`; Agora
    #804: its payload, its lock block's read in place, is of a read guard's
    view type, `Ty.rview`, or owns no destructor value); a lock block's owns none or
    (Agora #755, `Locked D`) is a destructor value at its top that holds no
    share (`Ty.lkPay`: the check-out binding is given no other value,
    `StmtT.withLock`'s `hna`, and gives it back).  An `arc` block's may be a destructor value at
    its top (`Ty.ok`'s `arc` case, `RhsT.arcNew`), and a `dead` block's (an
    orphan whose payload awaits its destructor, which the sweep marks from
    such an `arc` block or such a lock block, `Mem.sweepD`) is one.  A block of a type that owns
    one is of a destructor type that holds no closure, or (Agora #755) a
    drained `Vec` of such values at any depth: what a destructor frame's
    binding may be (`StmtT.scopeD`, `ScopeDTy`), so `Step.reap` can hand its
    payload to one.  (That its destructor is one the program checked is
    `MemCodes`'s, which knows the program: `DeadCodes`.) -/
def Blk.DtorOK (bl : Blk) : Prop :=
  (bl.kind ≠ .dead → bl.kind ≠ .arc → bl.ty.dtorFree = true ∨ (bl.kind = .lock ∧ bl.ty.lkPay = true) ∨
    (bl.kind = .view ∧ bl.ty.rview = true)) ∧
  (bl.kind = .dead → bl.ty.dtorFree = false) ∧
  (bl.ty.dtorFree = false → bl.kind ≠ .view → ∃ n f u, bl.ty = Ty.nest n (.dtor f u) ∧ u.hasFn = false)

/-- A `dead` block is of a destructor type that holds no closure, or (Agora
    #755) of a drained `Vec` of such values, at any depth. -/
theorem Blk.DtorOK.dead {bl : Blk} (h : bl.DtorOK) (hd : bl.kind = .dead) :
    ∃ n f u, bl.ty = Ty.nest n (.dtor f u) ∧ u.hasFn = false :=
  h.2.2 (h.2.1 hd) (by rw [hd]; simp)

/-- A block that is no view, of a type that owns a destructor value, is of a
    destructor type that holds no closure, or of a drained `Vec` of them. -/
theorem Blk.DtorOK.nest {bl : Blk} (h : bl.DtorOK) (hd : bl.ty.dtorFree = false) (hv : bl.kind ≠ .view) :
    ∃ n f u, bl.ty = Ty.nest n (.dtor f u) ∧ u.hasFn = false :=
  h.2.2 hd hv

/-- **Agora #804, the block-level fact behind an `Arc`'s type**: an `arc`
    block (made by `arc_new`, shared by its clones, or a global's) is of a
    type that owns no destructor value, or is one at its top, or a drained
    `Vec` of them: never a read guard's view type, which only a view is
    (`Ty.ok_arc_dtor` reads this off a share's type, which a read guard's
    widens). -/
theorem Blk.DtorOK.arc {bl : Blk} (h : bl.DtorOK) (ha : bl.kind = .arc) :
    bl.ty.dtorFree = true ∨ bl.ty.dnest = true := by
  cases hd : bl.ty.dtorFree with
  | true => exact Or.inl rfl
  | false =>
    obtain ⟨n, f, u, he, _⟩ := h.2.2 hd (by rw [ha]; simp)
    refine Or.inr ?_
    rw [he]; simp

/-- The facts are of the block's type and kind: a block of the same type and
    kind has them. -/
theorem Blk.DtorOK.of_eq {bl bl' : Blk} (h : bl.DtorOK) (ht : bl'.ty = bl.ty) (hk : bl'.kind = bl.kind) :
    bl'.DtorOK := by
  obtain ⟨h1, h2, h3⟩ := h
  refine ⟨fun a b => ?_, fun a => ?_, fun a => ?_⟩
  · rw [ht, hk]; exact h1 (hk ▸ a) (hk ▸ b)
  · rw [ht]; exact h2 (hk ▸ a)
  · rw [ht, hk] at *; exact h3 a

/-- AGORA-901: no package of `T` holds, in its environment, a node whose
    handle or buffer address is `i`. -/
def PkgFreeIn (T : Val) (i : Nat) : Prop :=
  ∀ fs te ms ev cs, Sub (.pkg fs te ms ev cs) T → ∀ t c d es, Sub (.node t c d es) ev → i ≠ c ∧ i ≠ d

/-- AGORA-901: ... nor does any package of an owned tree. -/
def PkgFreeId (m : Mem) (i : Nat) : Prop :=
  ∀ r T, m.st r = some ⟨true, some T⟩ → PkgFreeIn T i

/-- AGORA-901: `n` is `v` or one of its parts through struct fields and enum
    payloads, never through a package's environment: a handle a borrowed
    value holds directly, which a field of it lends. -/
inductive Bare : Val → Val → Prop
  | refl (v : Val) : Bare v v
  | fst {n a b : Val} : Bare n a → Bare n (.pair a b)
  | snd {n a b : Val} : Bare n b → Bare n (.pair a b)
  | inl {n a : Val} : Bare n a → Bare n (.inl a)
  | inr {n a : Val} : Bare n a → Bare n (.inr a)

theorem Bare.of_leaf {n v : Val} (h : Bare n v) (hp : ∀ a b, v ≠ .pair a b) (hl : ∀ a, v ≠ .inl a)
    (hr : ∀ a, v ≠ .inr a) : n = v := by
  cases h with
  | refl => rfl
  | fst => exact absurd rfl (hp _ _)
  | snd => exact absurd rfl (hp _ _)
  | inl => exact absurd rfl (hl _)
  | inr => exact absurd rfl (hr _)

theorem Bare.trans {a b c : Val} (h1 : Bare a b) (h2 : Bare b c) : Bare a c := by
  induction h2 with
  | refl => exact h1
  | fst _ ih => exact .fst ih
  | snd _ ih => exact .snd ih
  | inl _ ih => exact .inl ih
  | inr _ ih => exact .inr ih

theorem Bare.sub {a b : Val} (h : Bare a b) : Sub a b := by
  induction h with
  | refl => exact Sub.refl _
  | fst _ ih => exact Sub.fst ih
  | snd _ ih => exact Sub.snd ih
  | inl _ ih => exact Sub.inl ih
  | inr _ ih => exact Sub.inr ih

theorem Bare.href_eq {c c' : Nat} (h : Bare (.href c) (.href c')) : c = c' := by
  have := h.of_leaf (fun _ _ h => by cases h) (fun _ h => by cases h) (fun _ h => by cases h)
  cases this; rfl

theorem PkgFreeId.of_st {m m' : Mem} (h : m'.st = m.st) {i : Nat} (hc : PkgFreeId m i) :
    PkgFreeId m' i := fun r T hT => hc r T (by rw [← h]; exact hT)

/-- AGORA-901: a borrowed parameter that reaches no memory: each root it
    depends on in memory is one too (so none at the bottom: a borrowed value
    is valid through what it depends on and holds, and every handle, view or
    share it holds lands through a dependency on memory). -/
inductive Hollow (Γ : Ctx) : Var → Prop
  | rootb {p : Var} {Ep : Entry} : Γ p = some Ep → Ep.mode = .rootb →
      (∀ d ∈ memDeps (Ep.path ++ Ep.held), Hollow Γ d.root) → Hollow Γ p

/-- AGORA-901: a dependency that marks nothing as inside a package: no
    share, or a share of a root that reaches no memory. -/
def ShareOK (Γ : Ctx) (d : Dep) : Prop := d.kind ≠ .share ∨ Hollow Γ d.root

theorem ShareOK.of_kind {Γ : Ctx} {d : Dep} (h : d.kind ≠ .share) : ShareOK Γ d := Or.inl h

/-- **Hollow roots are stable** (AGORA-901): a context whose borrowed
    parameters depend on and hold in memory at most what the other's do
    keeps the other's hollow roots. A borrowed parameter's entry is fixed
    for its scope (`Entry.fixed`: kills, weakenings, cleaning and the end of
    another parameter's scope leave it as it is), so every step keeps them. -/
theorem Hollow.mono {Γ Γ' : Ctx}
    (h : ∀ v E', Γ' v = some E' → E'.mode = .rootb →
      ∃ E, Γ v = some E ∧ E.mode = .rootb ∧ ∀ d ∈ memDeps (E.path ++ E.held), d ∈ memDeps (E'.path ++ E'.held))
    {r : Var} (hc : Hollow Γ' r) : Hollow Γ r := by
  induction hc with
  | rootb hp hm _ ih =>
    obtain ⟨E, hE, hm', hsub⟩ := h _ _ hp hm
    exact .rootb hE hm' (fun d hd => ih d (hsub d hd))

/-- AGORA-901: a root through which a borrow reaches only memory outside
    every closure's environment: an owner, or a borrowed parameter each of
    whose memory dependencies marks nothing as inside a package (`ShareOK`)
    and is on such a root.  A call's environment (`envE`) carries a share
    of each root the package reaches memory by, so it is none: what is lent
    from it lies inside a package. -/
inductive Clean (Γ : Ctx) : Var → Prop
  | own {r : Var} {Er : Entry} : Γ r = some Er → Er.mode.ownSlot = true → Clean Γ r
  | rootb {p : Var} {Ep : Entry} : Γ p = some Ep → Ep.mode = .rootb →
      (∀ d ∈ memDeps Ep.path, ShareOK Γ d) → (∀ d ∈ memDeps Ep.path, Clean Γ d.root) → Clean Γ p

/-- AGORA-901: what is clean, or hollow, in one context is in another. -/
structure CleanLe (Γ' Γ : Ctx) : Prop where
  clean  : ∀ r, Clean Γ' r → Clean Γ r
  hollow : ∀ r, Hollow Γ' r → Hollow Γ r

theorem ShareOK.mono {Γ Γ' : Ctx} (h : CleanLe Γ' Γ) {d : Dep} (hs : ShareOK Γ' d) : ShareOK Γ d :=
  hs.imp id (h.hollow _)

/-- A context whose entries keep their modes, and whose borrowed parameters
    their paths and what they hold, keeps the clean and hollow roots of the
    other. -/
theorem CleanLe.of_entries' {Γ Γ' : Ctx}
    (h : ∀ v E', Γ' v = some E' → ∃ E, Γ v = some E ∧ E'.mode = E.mode ∧
      (E.mode = .rootb → E'.path = E.path ∧ ∀ d ∈ memDeps E.held, d ∈ E'.held)) :
    CleanLe Γ' Γ := by
  have hh : ∀ r, Hollow Γ' r → Hollow Γ r := fun r hc => hc.mono fun v E' hv hm => by
    obtain ⟨E, hE, hm', hfix⟩ := h _ _ hv
    have hm0 : E.mode = .rootb := by rw [← hm']; exact hm
    obtain ⟨hpe, hhe⟩ := hfix hm0
    refine ⟨E, hE, hm0, fun d hd => ?_⟩
    obtain ⟨hd1, hd2⟩ := List.mem_filter.mp hd
    rcases List.mem_append.mp hd1 with hd1 | hd1
    · exact List.mem_filter.mpr ⟨List.mem_append_left _ (hpe ▸ hd1), hd2⟩
    · exact List.mem_filter.mpr ⟨List.mem_append_right _ (hhe d (List.mem_filter.mpr ⟨hd1, hd2⟩)), hd2⟩
  refine ⟨fun r hc => ?_, hh⟩
  induction hc with
  | own hr ho =>
    obtain ⟨E, hE, hm, _⟩ := h _ _ hr
    exact .own hE (by rw [← hm]; exact ho)
  | rootb hp hm hns _ ih =>
    obtain ⟨E, hE, hm', hfix⟩ := h _ _ hp
    have hm0 : E.mode = .rootb := by rw [← hm']; exact hm
    have hpe := (hfix hm0).1
    exact .rootb hE hm0 (fun d hd => (hns d (hpe ▸ hd)).imp id (hh _)) (fun d hd => ih d (hpe ▸ hd))

theorem CleanLe.of_entries {Γ Γ' : Ctx}
    (h : ∀ v E', Γ' v = some E' → ∃ E, Γ v = some E ∧ E'.mode = E.mode ∧
      (E.mode = .rootb → E'.path = E.path ∧ E'.held = E.held)) :
    CleanLe Γ' Γ :=
  CleanLe.of_entries' fun v E' hv => by
    obtain ⟨E, hE, hm, hf⟩ := h v E' hv
    exact ⟨E, hE, hm, fun hr => ⟨(hf hr).1, fun d hd => by rw [(hf hr).2]; exact (List.mem_filter.mp hd).1⟩⟩

theorem CleanLe.refl (Γ : Ctx) : CleanLe Γ Γ := ⟨fun _ h => h, fun _ h => h⟩

/-- A clean borrowed parameter's memory dependencies are clean, and none
    marks anything as inside a package. -/
theorem Clean.rootb_inv {Γ : Ctx} {p : Var} {Ep : Entry} (h : Clean Γ p) (hp : Γ p = some Ep)
    (hm : Ep.mode = .rootb) : ∀ d ∈ memDeps Ep.path, ShareOK Γ d ∧ Clean Γ d.root := by
  cases h with
  | own hr ho => rw [hp] at hr; cases hr; rw [hm] at ho; cases ho
  | rootb hr _ hns hcl => rw [hp] at hr; cases hr; exact fun d hd => ⟨hns d hd, hcl d hd⟩

/-- AGORA-901: dependencies that reach memory through clean roots only, and
    mark nothing as inside a package. -/
def CleanDeps (Γ : Ctx) (D : List Dep) : Prop := ∀ d ∈ memDeps D, ShareOK Γ d ∧ Clean Γ d.root

theorem CleanDeps.mono {Γ Γ' : Ctx} (h : CleanLe Γ' Γ) {D : List Dep}
    (hc : CleanDeps Γ' D) : CleanDeps Γ D := fun d hd => ⟨(hc d hd).1.mono h, h.clean _ (hc d hd).2⟩

/-- AGORA-374: what is clean reads roots and shares, which forgetting an index keeps. -/
theorem CleanDeps.of_map_coarse {Γ : Ctx} {D : List Dep} (h : CleanDeps Γ (D.map Dep.coarse)) : CleanDeps Γ D := by
  intro d hd
  obtain ⟨hs, hc⟩ := h d.coarse (List.mem_filter.mpr ⟨List.mem_map_of_mem (List.mem_filter.mp hd).1,
    by simpa using (List.mem_filter.mp hd).2⟩)
  refine ⟨?_, hc⟩
  rcases hs with hs | hs
  · exact Or.inl fun e => hs (by simp [e, Kind.coarse])
  · exact Or.inr hs

theorem CleanDeps.sub {Γ : Ctx} {D D' : List Dep} (hs : D ⊆ D') (hc : CleanDeps Γ D') : CleanDeps Γ D :=
  fun d hd => hc d (List.mem_filter.mpr ⟨hs (List.mem_filter.mp hd).1, (List.mem_filter.mp hd).2⟩)

theorem CleanDeps.append {Γ : Ctx} {a b : List Dep} (ha : CleanDeps Γ a) (hb : CleanDeps Γ b) :
    CleanDeps Γ (a ++ b) := fun d hd => by
  obtain ⟨hd, hn⟩ := List.mem_filter.mp hd
  rcases List.mem_append.mp hd with hd | hd
  · exact ha d (List.mem_filter.mpr ⟨hd, hn⟩)
  · exact hb d (List.mem_filter.mpr ⟨hd, hn⟩)

theorem CleanDeps.left {Γ : Ctx} {a b : List Dep} (h : CleanDeps Γ (a ++ b)) : CleanDeps Γ a :=
  h.sub (List.subset_append_left _ _)

theorem CleanDeps.right {Γ : Ctx} {a b : List Dep} (h : CleanDeps Γ (a ++ b)) : CleanDeps Γ b :=
  h.sub (List.subset_append_right _ _)

/-- AGORA-901: an address a live binding of entry `E` and value `v` names,
    and that no package of an owned tree may hold.  Each view and handle is
    taken through the dependencies it is valid through (`ValOK`, `HrefAt`,
    `ViewsOK`), when all of those reach memory through clean roots only and
    no share:
    * a borrow's handles held directly (`Bare`) and the view it is, through
      its path;
    * the views a borrow holds directly, through its path and what it holds;
    * the views stored in the nodes a borrow's handles name, or (AGORA-1408)
      the node it views, through what it holds (in an owned tree: no
      payload holds a view);
    * the views an owner's tree stores, through what it holds. -/
def PkgNames (m : Mem) (Γ : Ctx) (E : Entry) (v : Val) (i : Nat) : Prop :=
  ((E.mode = .bor ∨ E.mode = .rootb) ∧ CleanDeps Γ E.path ∧
    ((∃ c, Bare (.href c) v ∧ i = c) ∨ ∃ o l, v = .view i o l)) ∨
  ((E.mode = .bor ∨ E.mode = .rootb) ∧ CleanDeps Γ (E.path ++ E.held) ∧ ∃ o l, Bare (.view i o l) v) ∨
  ((E.mode = .bor ∨ E.mode = .rootb) ∧ CleanDeps Γ E.held ∧
    ∃ c r T t d es, (Bare (.href c) v ∨ ∃ o' l', v = .view d o' l') ∧ m.st r = some ⟨true, some T⟩ ∧
      Sub (.node t c d es) T ∧ ∃ o l, Sub (.view i o l) (.node t c d es)) ∨
  (E.mode.ownSlot = true ∧ CleanDeps Γ E.held ∧ ∃ o l, Sub (.view i o l) v)

theorem PkgNames.mono {m : Mem} {Γ Γ' : Ctx} (h : CleanLe Γ' Γ) {E : Entry} {v : Val}
    {i : Nat} (hn : PkgNames m Γ' E v i) : PkgNames m Γ E v i := by
  rcases hn with ⟨hm, hc, hv⟩ | ⟨hm, hc, hv⟩ | ⟨hm, hc, hv⟩ | ⟨hm, hc, hv⟩
  · exact Or.inl ⟨hm, hc.mono h, hv⟩
  · exact Or.inr (Or.inl ⟨hm, hc.mono h, hv⟩)
  · exact Or.inr (Or.inr (Or.inl ⟨hm, hc.mono h, hv⟩))
  · exact Or.inr (Or.inr (Or.inr ⟨hm, hc.mono h, hv⟩))

theorem PkgNames.href {m : Mem} {Γ : Ctx} {E : Entry} (hm : E.mode = .bor ∨ E.mode = .rootb)
    (hc : CleanDeps Γ E.path) (c : Nat) : PkgNames m Γ E (.href c) c :=
  Or.inl ⟨hm, hc, Or.inl ⟨c, .refl _, rfl⟩⟩

theorem PkgNames.view {m : Mem} {Γ : Ctx} {E : Entry} (hm : E.mode = .bor ∨ E.mode = .rootb)
    (hc : CleanDeps Γ E.path) (d o l : Nat) : PkgNames m Γ E (.view d o l) d :=
  Or.inl ⟨hm, hc, Or.inr ⟨o, l, rfl⟩⟩

/-- What an entry names it names under a weaker entry of the same mode that
    depends on at least what it does. -/
theorem CleanDeps.subMem {Γ : Ctx} {D D' : List Dep} (hs : ∀ d ∈ memDeps D, d ∈ D') (hc : CleanDeps Γ D') :
    CleanDeps Γ D := fun d hd => hc d (List.mem_filter.mpr ⟨hs d hd, (List.mem_filter.mp hd).2⟩)

theorem PkgNames.weaken {m : Mem} {Γ : Ctx} {E E' : Entry} {v : Val} {i : Nat} (hm : E'.mode = E.mode)
    (hp : E.mode.ownSlot = false → E.path ⊆ E'.path) (hh : ∀ d ∈ memDeps E.held, d ∈ E'.held)
    (h : PkgNames m Γ E' v i) : PkgNames m Γ E v i := by
  have hos : E.mode = .bor ∨ E.mode = .rootb → E.mode.ownSlot = false := by
    rintro (h | h) <;> rw [h] <;> rfl
  have hph : E.mode.ownSlot = false → ∀ d ∈ memDeps (E.path ++ E.held), d ∈ E'.path ++ E'.held := fun ho d hd => by
    obtain ⟨hd', hn⟩ := List.mem_filter.mp hd
    rcases List.mem_append.mp hd' with h | h
    · exact List.mem_append_left _ (hp ho h)
    · exact List.mem_append_right _ (hh d (List.mem_filter.mpr ⟨h, hn⟩))
  rcases h with ⟨hm', hc, hv⟩ | ⟨hm', hc, hv⟩ | ⟨hm', hc, hv⟩ | ⟨hm', hc, hv⟩ <;> rw [hm] at hm'
  · exact Or.inl ⟨hm', hc.sub (hp (hos hm')), hv⟩
  · exact Or.inr (Or.inl ⟨hm', hc.subMem (hph (hos hm')), hv⟩)
  · exact Or.inr (Or.inr (Or.inl ⟨hm', hc.subMem hh, hv⟩))
  · exact Or.inr (Or.inr (Or.inr ⟨hm', hc.subMem hh, hv⟩))

/-- What an entry names it names in a store of the same slots. -/
theorem PkgNames.ofSt {m m' : Mem} (h : m'.st = m.st) {Γ : Ctx} {E : Entry} {v : Val} {i : Nat}
    (hn : PkgNames m' Γ E v i) : PkgNames m Γ E v i := by
  rcases hn with h1 | h2 | ⟨hm, hc, c, r, T, t, d, es, hb, hT, hs, hv⟩ | h4
  · exact Or.inl h1
  · exact Or.inr (Or.inl h2)
  · exact Or.inr (Or.inr (Or.inl ⟨hm, hc, c, r, T, t, d, es, hb, by rw [← h]; exact hT, hs, hv⟩))
  · exact Or.inr (Or.inr (Or.inr h4))

/-- What an owner names: the views its tree stores, through what it holds. -/
theorem PkgNames.own {m : Mem} {Γ : Ctx} {E : Entry} {v : Val} {i : Nat} (hos : E.mode.ownSlot = true)
    (hn : PkgNames m Γ E v i) : CleanDeps Γ E.held ∧ ∃ o l, Sub (.view i o l) v := by
  have hnb : ¬ (E.mode = .bor ∨ E.mode = .rootb) := by rintro (h | h) <;> rw [h] at hos <;> cases hos
  rcases hn with ⟨h, _⟩ | ⟨h, _⟩ | ⟨h, _⟩ | ⟨_, hc, hv⟩
  · exact absurd h hnb
  · exact absurd h hnb
  · exact absurd h hnb
  · exact ⟨hc, hv⟩

/-- What an owner, or a borrow depending on what it holds only, names of a
    value holding no handle: the views it holds, through what it holds. -/
theorem PkgNames.views_of {m : Mem} {Γ : Ctx} {E : Entry} {v : Val} {i : Nat}
    (hp : E.mode.ownSlot = true ∨ E.path = E.held) (hnh : ∀ c, ¬ Sub (.href c) v)
    -- (AGORA-1408: a view whose buffer's elements hold no views)
    (hnv : ∀ d o' l', v = .view d o' l' → ∀ r T t c es, m.st r = some ⟨true, some T⟩ →
      Sub (.node t c d es) T → ∀ i o l, ¬ Sub (.view i o l) (.node t c d es))
    (hn : PkgNames m Γ E v i) : CleanDeps Γ E.held ∧ ∃ o l, Sub (.view i o l) v := by
  have hos : E.mode = .bor ∨ E.mode = .rootb → E.mode.ownSlot = false := by
    rintro (h | h) <;> rw [h] <;> rfl
  rcases hn with ⟨hm, hc, ⟨c, hb, _⟩ | ⟨o, l, hv⟩⟩ | ⟨_, hc, o, l, hb⟩ |
      ⟨_, _, c, r, T, t, d, es, hb | ⟨o', l', hvv⟩, hT, hs, o, l, hsv⟩ | ⟨_, hc, hv⟩
  · exact absurd hb.sub (hnh c)
  · rcases hp with hp | hp
    · rw [hos hm] at hp; cases hp
    · rw [hp] at hc; exact ⟨hc, o, l, hv ▸ Sub.refl _⟩
  · exact ⟨hc.right, o, l, hb.sub⟩
  · exact absurd hb.sub (hnh c)
  · exact absurd hsv (hnv d o' l' hvv r T t c es hT hs i o l)
  · exact ⟨hc, hv⟩

/-- What an entry names depends on its mode only through whether it is a
    borrow and whether it owns its slot. -/
theorem PkgNames.remode {m : Mem} {Γ : Ctx} {E E' : Entry} {v : Val} {i : Nat}
    (hp : E'.path = E.path) (hh : E'.held = E.held) (hos : E'.mode.ownSlot = E.mode.ownSlot)
    (hb : (E'.mode = .bor ∨ E'.mode = .rootb) → (E.mode = .bor ∨ E.mode = .rootb))
    (hn : PkgNames m Γ E' v i) : PkgNames m Γ E v i := by
  rcases hn with ⟨hm, hc, hv⟩ | ⟨hm, hc, hv⟩ | ⟨hm, hc, hv⟩ | ⟨hm, hc, hv⟩
  · exact Or.inl ⟨hb hm, hp ▸ hc, hv⟩
  · exact Or.inr (Or.inl ⟨hb hm, hp ▸ hh ▸ hc, hv⟩)
  · exact Or.inr (Or.inr (Or.inl ⟨hb hm, hh ▸ hc, hv⟩))
  · exact Or.inr (Or.inr (Or.inr ⟨hos ▸ hm, hh ▸ hc, hv⟩))

/-- What an entry names under one context it names under another entry and
    context whose clean dependencies its own clean dependencies give. -/
theorem PkgNames.mapClean {m : Mem} {Γ Γ' : Ctx} {E E' : Entry} {v : Val} {i : Nat}
    (hb : (E'.mode = .bor ∨ E'.mode = .rootb) → (E.mode = .bor ∨ E.mode = .rootb))
    (hos : E'.mode.ownSlot = true → E.mode.ownSlot = true)
    (hp : CleanDeps Γ' E'.path → CleanDeps Γ E.path)
    (hph : CleanDeps Γ' (E'.path ++ E'.held) → CleanDeps Γ (E.path ++ E.held))
    (hh : CleanDeps Γ' E'.held → CleanDeps Γ E.held)
    (hn : PkgNames m Γ' E' v i) : PkgNames m Γ E v i := by
  rcases hn with ⟨hm, hc, hv⟩ | ⟨hm, hc, hv⟩ | ⟨hm, hc, hv⟩ | ⟨hm, hc, hv⟩
  · exact Or.inl ⟨hb hm, hp hc, hv⟩
  · exact Or.inr (Or.inl ⟨hb hm, hph hc, hv⟩)
  · exact Or.inr (Or.inr (Or.inl ⟨hb hm, hh hc, hv⟩))
  · exact Or.inr (Or.inr (Or.inr ⟨hos hm, hh hc, hv⟩))

/-- A value holding no handle and no view names nothing. -/
theorem PkgNames.none {m : Mem} {Γ : Ctx} {E : Entry} {v : Val} {i : Nat}
    (hb : ∀ n, Bare n v → n = v) (hs : ∀ n, Sub n v → n = v)
    (hh : ∀ c, v ≠ .href c) (hw : ∀ d o l, v ≠ .view d o l) : ¬ PkgNames m Γ E v i := by
  rintro (⟨_, _, ⟨c, hb', _⟩ | ⟨o, l, h⟩⟩ | ⟨_, _, o, l, hb'⟩ |
    ⟨_, _, c, _, _, _, d, _, hb' | ⟨o', l', h'⟩, _⟩ | ⟨_, _, o, l, hs'⟩)
  · exact hh c (hb _ hb').symm
  · exact hw i o l h
  · exact hw i o l (hb _ hb').symm
  · exact hh c (hb _ hb').symm
  · exact hw d o' l' h'
  · exact hw i o l (hs _ hs').symm

theorem PkgNames.none_int {m : Mem} {Γ : Ctx} {E : Entry} {n i : Nat} : ¬ PkgNames m Γ E (.int n) i :=
  PkgNames.none (fun _ h => by cases h; rfl) (fun _ h => by cases h; rfl) (fun _ h => by cases h)
    (fun _ _ _ h => by cases h)
theorem PkgNames.none_arc {m : Mem} {Γ : Ctx} {E : Entry} {k : Nat} {p : Val} {i : Nat} :
    ¬ PkgNames m Γ E (.arc k p) i :=
  PkgNames.none (fun _ h => by cases h; rfl) (fun _ h => by cases h; rfl) (fun _ h => by cases h)
    (fun _ _ _ h => by cases h)
theorem PkgNames.none_lk {m : Mem} {Γ : Ctx} {E : Entry} {k i : Nat} : ¬ PkgNames m Γ E (.lk k) i :=
  PkgNames.none (fun _ h => by cases h; rfl) (fun _ h => by cases h; rfl) (fun _ h => by cases h)
    (fun _ _ _ h => by cases h)
theorem PkgNames.none_cell {m : Mem} {Γ : Ctx} {E : Entry} {k i : Nat} : ¬ PkgNames m Γ E (.cell k) i :=
  PkgNames.none (fun _ h => by cases h; rfl) (fun _ h => by cases h; rfl) (fun _ h => by cases h)
    (fun _ _ _ h => by cases h)

/-- AGORA-901: a binding whose value the invariant speaks of: a live one, or
    an owner made by `letd`, whose views stay valid dead or alive
    (`MInv.armed`), for its destructor to read. -/
def Alive (E : Entry) : Prop := E.live = true ∨ (E.dbind = true ∧ E.mode.ownSlot = true)

theorem Alive.live_of_bor {E : Entry} (h : Alive E) (hm : E.mode = .bor ∨ E.mode = .rootb) :
    E.live = true := by
  rcases h with h | ⟨_, ho⟩
  · exact h
  · rcases hm with hm | hm <;> rw [hm] at ho <;> cases ho

/-- What memory and context guarantee, whatever is running. -/
structure MInv (m : Mem) (Γ : Ctx) : Prop where
  dom       : ∀ v, (Γ v).isSome = (m.st v).isSome
  slot      : ∀ v E, Γ v = some E → ∃ sl, m.st v = some sl ∧ E.ty.ok = true ∧ SlotOK m E sl
  heap      : HeapOK m
  nvSt      : ∀ v, (m.st v).isSome → v < m.nv
  noInout   : ∀ v E b, Γ v = some E → E.mode ≠ .inout b
  /-- AGORA-937 (stage 1a): no binding is a parameter's region yet. -/
  noRegion  : ∀ v E, Γ v = some E → E.mode ≠ .region
  /-- AGORA-1197 (stage 1a): no binding is a per-call result yet. -/
  noDyn     : ∀ v E, Γ v = some E → E.mode ≠ .dyn
  wf        : CtxWF Γ
  /-- AGORA-1077: no live binding reaches itself in memory (`NoSelf`). -/
  noSelf    : NoSelf Γ
  rootbLive : ∀ p E, Γ p = some E → E.mode = .rootb → E.live = true
  rootbLt   : ∀ p E, Γ p = some E → E.mode = .rootb → ∀ r ∈ roots E.vdeps, r < p
  names     : NameWF Γ
  /-- Agora #909: a fresh borrow reaches only the frame's own blocks. -/
  fresh     : FreshOK Γ
  held      : ∀ v E sl T, Γ v = some E → E.live = true → m.st v = some sl → sl.val = some T →
                NamesIn T E.held
  pkgs      : ∀ v sl T, m.st v = some sl → sl.val = some T → PkgsOK T
  /-- AGORA-937 B4: a binding whose type holds no closure that captures by
      name holds, in its slot, live or dead, only packages that capture
      nothing by name (a dead slot keeps what was written while it was live,
      and its entry keeps its type). So no package there captures a binding
      `inout` (`ValCapsInp`). -/
  noPkg     : ∀ v E sl T, Γ v = some E → m.st v = some sl → sl.val = some T →
                E.ty.hasFn = false → ∀ fs te ms e cs, Sub (.pkg fs te ms e cs) T → cs = []
  armed     : ∀ v E sl, Γ v = some E → m.st v = some sl → ArmOK m E sl
  /-- A3.1: every share an owned tree holds names a live block of its type. -/
  shares    : ∀ v E sl T, Γ v = some E → m.st v = some sl → sl.own = true → sl.val = some T →
                SharesOK m E.ty T
  /-- A3.1: a block's payload is a well-formed tree of a type that holds no
      views (AGORA-1179: or, an `arc` block's, only views of itself,
      `Blk.ViewsOK`), and the shares it holds name blocks too (A3.2: while it is in
      the block).  A3.2's second cut: a lock block's may hold `arc` and lock
      shares, which keep their blocks alive (`Blk.keeps`); A3.5's second cut:
      and cell shares, whose owners are then the payload (A3's `CellInv`).
      A3.5's third cut: a block that is no lock block (an `arc` block, a
      view) is of a type that holds no cell share (`RhsT.arcNew`'s and
      `RhsT.rwRead`'s premise, the Sync question): what its holders are lent
      (a lent cell share being the share) brings no library handle. -/
  blocks    : ∀ k bl, m.blk k = some bl → bl.ty.ok = true ∧ bl.ViewsOK m.blk ∧
                (∀ p, bl.pay = some p → WFv bl.ty p ∧ SharesOK m bl.ty p) ∧
                (bl.kind = .lock ∨ bl.ty.hasCell = false) ∧
                -- A2-drop.3d, Agora #610: a view owns nothing (Agora #804:
                -- its payload, its lock block's, is of a read guard's view
                -- type or owns no destructor value), a lock's none or (Agora #755) one at its
                -- top holding no cell share (Agora #803; before, no share);
                -- an `arc` block's may be one at its
                -- top or (Agora #755) a drained `Vec` of them, and a `dead`
                -- block's is (`Blk.DtorOK`)
                bl.DtorOK ∧
                -- Agora #837: and no block's type holds a read guard (an
                -- `Arc`'s, a lock's and a cell's payload asks it, `Ty.ok`,
                -- and a view's type is `prod (lk u) u` of a lock's `u`): a
                -- guard is `% NotSend`
                bl.ty.hasGuard = false
  /-- AGORA-901: no package of an owned tree holds what a live binding
      names (`PkgNames`) through clean roots only and through no share
      (`Clean`).  A closure is opaque: the one lend into
      a package, a call's environment (`envE`), carries a share. -/
  pkgFree   : ∀ x Ex o v, Γ x = some Ex → Alive Ex → m.st x = some ⟨o, some v⟩ →
                ∀ i, PkgNames m Γ Ex v i → PkgFreeId m i
  /-- AGORA-1179: a live binding's owned tree views itself (`SelfFree`
      fails) only where the binding holds a view of its own tree
      (`Kind.own`; `OwnFree` fails), as a literal of an owner and a view of
      it does; a destructor binding's never does. An edit of the tree ends
      such an entry (`Eff.kills_own`), and a move asks `OwnFree`. A dead
      binding's tree is never read again but by its destructor. -/
  selfOwn   : ∀ v E T, Γ v = some E → m.st v = some ⟨true, some T⟩ →
                (E.live = true ∧ OwnFree v E ∨ E.dbind = true) → SelfFree T

/-- AGORA-1197: `SlotOK` for an entry that is not `.dyn`, in the shape keyed
    by the entry's mode: its slot owns exactly where the mode does. -/
def SlotOK0 (m : Mem) (E : Entry) (sl : Slot) : Prop :=
  sl.own = E.mode.ownSlot ∧
  (E.mode.ownSlot = true →
    E.ty.owning = true ∧ (∀ T, sl.val = some T → WFv E.ty T) ∧
    (E.live = true → ∃ T, sl.val = some T ∧ ViewsOK m E.ty T E.held)) ∧
  (E.mode.ownSlot = false →
    (E.live = true → ∃ v, sl.val = some v ∧ ValOK m E.ty v E.path E.held))

theorem SlotOK.old {m : Mem} {E : Entry} {sl : Slot} (h : SlotOK m E sl) (hd : E.mode ≠ .dyn) :
    SlotOK0 m E sl := by
  obtain ⟨ho, h2, h3⟩ := h
  have ho := ho hd
  exact ⟨ho, fun hos => h2 (ho.trans hos), fun hos => h3 (ho.trans hos)⟩

theorem SlotOK0.slotOK {m : Mem} {E : Entry} {sl : Slot} (h : SlotOK0 m E sl) : SlotOK m E sl := by
  obtain ⟨ho, h2, h3⟩ := h
  exact ⟨fun _ => ho, fun hos => h2 (ho.symm.trans hos), fun hos => h3 (ho.symm.trans hos)⟩

/-- A slot read through the invariant, for an entry that is not `.dyn`. -/
theorem MInv.slotS {m : Mem} {Γ : Ctx} (hi : MInv m Γ) (v : Var) (E : Entry) (hv : Γ v = some E)
    (hd : E.mode ≠ .dyn) : ∃ sl, m.st v = some sl ∧ E.ty.ok = true ∧ SlotOK0 m E sl := by
  obtain ⟨sl, h1, h2, h3⟩ := hi.slot v E hv
  exact ⟨sl, h1, h2, SlotOK.old h3 hd⟩

/-- AGORA-1197: a slot read for a `.dyn` entry. Its slot's own flag,
    which the callee set, says which it is: a lend's slot, read as the
    entry itself is (`.dyn` owns no slot statically), or an owner's, read
    as the same entry with mode `.own`, which has the same type, liveness
    and holds. A site that read a binding's slot through `slotS` takes
    both branches, each with the proof it already has for that mode. -/
theorem MInv.slotDyn {m : Mem} {Γ : Ctx} (hi : MInv m Γ) (v : Var) (E : Entry) (hv : Γ v = some E)
    (hd : E.mode = .dyn) : ∃ sl, m.st v = some sl ∧ E.ty.ok = true ∧
      ((sl.own = false ∧ SlotOK0 m E sl) ∨ (sl.own = true ∧ SlotOK0 m { E with mode := .own } sl)) := by
  obtain ⟨sl, h1, h2, _, hown, hlend⟩ := hi.slot v E hv
  refine ⟨sl, h1, h2, ?_⟩
  cases ho : sl.own with
  | false =>
    have hos : E.mode.ownSlot = false := by rw [hd]; rfl
    exact .inl ⟨rfl, by rw [ho, hos], fun h => absurd (hos ▸ h) (by simp),
      fun _ => hlend ho⟩
  | true =>
    exact .inr ⟨rfl, by rw [ho]; rfl, fun _ => hown ho, fun h => absurd h (by simp [Mode.ownSlot])⟩

/-- The packages in `V` capture `w` only `.inp`. -/
def ValCapsInp (V : Val) (w : Var) : Prop :=
  ∀ fs te ms e cs, Sub (.pkg fs te ms e cs) V → ∀ q ∈ cs, q.1 = w → q.2.1 = .inp

/-- ... in the store: every slot's value and every block's payload (a
    package in an `Arc`, lock or cell comes back to a slot by `arcGet` /
    `lockTake`, as `MemCodes` reads the blocks too). -/
def CapsInpAt (m : Mem) (w : Var) : Prop :=
  (∀ x o V, m.st x = some ⟨o, some V⟩ → ValCapsInp V w) ∧
  (∀ k bl V, m.blk k = some bl → bl.pay = some V → ValCapsInp V w)

/-- The clause over the live bindings: a live slot's value, and the nodes
    the handles in it reach in the slots, hold no package that captures `w`
    but read-only. (A node in a block holds none anyway, `MInv.rdCapsInp`;
    what a view reaches is of a type that holds no closure with names, read
    off the viewing binding's type where it is read.) -/
def LiveCaps (m : Mem) (Γ : Ctx) (w : Var) : Prop :=
  ∀ v E o V, Γ v = some E → E.live = true → m.st v = some ⟨o, some V⟩ →
    ValCapsInp V w ∧
    (∀ c, Sub (.href c) V → ∀ x t n, m.st x = some ⟨true, some t⟩ → Sub n t →
      (∃ ty d es, n = .node ty c d es) → ValCapsInp n w)

/-- `Γ1` ends bindings of `Γ` at most: a live binding of `Γ1` is a live one
    of `Γ`. -/
def LiveBack (Γ Γ1 : Ctx) : Prop :=
  ∀ v E1, Γ1 v = some E1 → E1.live = true → ∃ E, Γ v = some E ∧ E.live = true

theorem LiveBack.refl (Γ : Ctx) : LiveBack Γ Γ := fun _ E h hl => ⟨E, h, hl⟩

theorem LiveBack.trans {Γ1 Γ2 Γ3 : Ctx} (h1 : LiveBack Γ1 Γ2) (h2 : LiveBack Γ2 Γ3) : LiveBack Γ1 Γ3 :=
  fun v E3 h3 hl3 => by
    obtain ⟨E2, h2', hl2⟩ := h2 v E3 h3 hl3
    exact h1 v E2 h2' hl2

theorem LiveBack.kill (Γ : Ctx) (e : Eff) (hv : Bool) (x : Var) : LiveBack Γ (A2.kill e hv x Γ) :=
  fun v E1 h hl => by
    simp only [A2.kill] at h
    obtain ⟨E, hE, rfl⟩ := Option.map_eq_some_iff.mp h
    refine ⟨E, hE, ?_⟩
    unfold killE at hl; split at hl
    · simp at hl
    · exact hl

theorem LiveBack.setDead {Γ Γ1 : Ctx} (h : LiveBack Γ Γ1) (y : Var) (E : Entry) (hd : E.live = false) :
    LiveBack Γ (setE Γ1 y E) := fun v E1 hv hl => by
  by_cases hvy : v = y
  · subst hvy; simp [setE, upd] at hv; subst hv; rw [hd] at hl; cases hl
  · simp [setE, upd, hvy] at hv; exact h v E1 hv hl

theorem LiveBack.setLive {Γ Γ1 : Ctx} (h : LiveBack Γ Γ1) {y : Var} {Ey : Entry} (hy : Γ y = some Ey)
    (hl : Ey.live = true) (E : Entry) : LiveBack Γ (setE Γ1 y E) := fun v E1 hv hl1 => by
  by_cases hvy : v = y
  · subst hvy; exact ⟨Ey, hy, hl⟩
  · simp [setE, upd, hvy] at hv; exact h v E1 hv hl1

/-- Ending bindings keeps the clause: it speaks of the live ones only. -/
theorem LiveCaps.of_back {m : Mem} {Γ Γ' : Ctx} {w : Var} (h : LiveCaps m Γ w) (hb : LiveBack Γ Γ') :
    LiveCaps m Γ' w := fun v E o V hv hl hs => by
  obtain ⟨E0, h0, hl0⟩ := hb v E hv hl
  exact h v E0 o V h0 hl0 hs

/-- ... and so does a store with the same slots. -/
theorem LiveCaps.of_st {m m' : Mem} {Γ : Ctx} {w : Var} (h : LiveCaps m Γ w) (hst : m'.st = m.st) :
    LiveCaps m' Γ w := fun v E o V hv hl hs => by
  rw [hst] at hs
  obtain ⟨h1, h2⟩ := h v E o V hv hl hs
  exact ⟨h1, fun c hc x t n hx => h2 c hc x t n (hst ▸ hx)⟩


/-- Removing a slot, where the context ends bindings at most, keeps the
    clause: the slot is gone, and its tree with it. -/
theorem LiveCaps.remove {m : Mem} {Γ Γ' : Ctx} {w : Var} (h : LiveCaps m Γ w) (hb : LiveBack Γ Γ')
    (x : Var) : LiveCaps (m.remove x) Γ' w := by
  have h' := h.of_back hb
  intro v E o V hv hl hs
  have hrm : ∀ y sl, (m.remove x).st y = some sl → m.st y = some sl := by
    intro y sl hy
    by_cases hyx : y = x
    · subst hyx; simp [Mem.remove, upd] at hy
    · simpa [Mem.remove, upd, hyx] using hy
  obtain ⟨h1, h2⟩ := h' v E o V hv hl (hrm _ _ hs)
  exact ⟨h1, fun c hc x' t n hx' => h2 c hc x' t n (hrm _ _ hx')⟩

/-- AGORA-937 B2 (AGORA-963): the closure-capture clause. A held anchor's
    root is captured by no live binding's package but read-only (`.inp`),
    so no call through a package hands it to an `inout` parameter of the
    code (`CapInout.not_held`, `CapClause.lean`). AGORA-937 B4: a root in
    the frame too (`F`), which no package captures `inout` (`CapsOK`): a
    wrapper that grows the frame (`frozen`, `catchR`) keeps the clause. -/
def HeldCapsInp (m : Mem) (Γ : Ctx) (s : Stmt) : Prop :=
  ∀ p E, Γ p = some E → E.mode = .rootb → p ∉ s.spine →
  ∀ d ∈ E.vdeps, d.kind.bound = .none → HeldAnch E d → LiveCaps m Γ d.root

/-- ... read off the slots, the blocks, the borrowed parameters and the
    running scopes. -/
theorem CapsInpAt.of_st {m m' : Mem} {w : Var} (h : CapsInpAt m w) (hst : m'.st = m.st)
    (hb : m'.blk = m.blk := by rfl) : CapsInpAt m' w :=
  ⟨fun x o V hx => h.1 x o V (hst ▸ hx), fun k bl V hk hp => h.2 k bl V (hb ▸ hk) hp⟩

theorem HeldCapsInp.of_st {m m' : Mem} {Γ : Ctx} {s : Stmt} (h : HeldCapsInp m Γ s)
    (hst : m'.st = m.st) : HeldCapsInp m' Γ s :=
  fun p E hp hm hps d hd hb' hh => (h p E hp hm hps d hd hb' hh).of_st hst

theorem HeldCapsInp.respine {m : Mem} {Γ : Ctx} {s s' : Stmt} (h : HeldCapsInp m Γ s)
    (hsp : ∀ v ∈ s.spine, v ∈ s'.spine) : HeldCapsInp m Γ s' :=
  fun p E hp hm hps => h p E hp hm fun h' => hps (hsp _ h')

theorem HeldCapsInp.of_rootb {m : Mem} {Γ Γ' : Ctx} {s : Stmt} (h : HeldCapsInp m Γ s)
    (hrb : ∀ p E, Γ' p = some E → E.mode = .rootb → Γ p = some E) (hlb : LiveBack Γ Γ') :
    HeldCapsInp m Γ' s :=
  fun p E hp hm hps d hd hb hh => (h p E (hrb p E hp hm) hm hps d hd hb hh).of_back hlb

/-- The invariant of a configuration running `s` in context `Γ`, with `F`
    lent out. -/
structure Inv (m : Mem) (Γ : Ctx) (F : List Var) (s : Stmt) : Prop extends MInv m Γ where
  nvS       : ∀ v ∈ s.vars, v < m.nv
  nvF       : ∀ v ∈ F, v < m.nv
  /-- AGORA-937 (3d, route U, PR B2): a held anchor's root is none of the
      statement's variables (`AnchoredS`). -/
  anch      : ∀ p E, Γ p = some E → E.mode = .rootb → p ∉ s.spine → AnchoredS Γ E F s.killVars
  spineNd   : s.spine.Nodup
  spineDom  : ∀ v ∈ s.spine, ∃ E, Γ v = some E
  catchOK   : CatchOK m s
  cover     : Covers m
  /-- A borrowed parameter bound outside the running scopes depends on none
      of their bindings, and each one bound inside depends on none of the
      scopes opened inside its call (`PinOK`). -/
  pinOut    : ∀ p E, Γ p = some E → E.mode = .rootb → p ∉ s.spine → ∀ r ∈ roots E.vdeps, r ∉ s.spine
  pinIn     : PinOK Γ s
  /-- A2-drop.2: so for a binding `letd` made, in memory (the panic path,
      nurlc #254). -/
  dtorOut   : ∀ v E, Γ v = some E → E.dbind = true → E.mode.ownSlot = true →
                (E.ty ≠ .int ∨ E.mode = .rootb) → v ∉ s.spine → ∀ d ∈ E.vdeps,
                d.kind.isName = false → d.root ∉ s.spine
  dtorIn    : DtorPinOK Γ s

/-- The invariant from its fields. (AGORA-937 B4: the closure-capture clause
    is `HeldZ`, threaded beside it, `FrameClause.lean`.) -/
theorem Inv.mk₀ {m : Mem} {Γ : Ctx} {F : List Var} {s : Stmt}
    (toMInv : MInv m Γ) (nvS : ∀ v ∈ s.vars, v < m.nv) (nvF : ∀ v ∈ F, v < m.nv)
    (anch : ∀ p E, Γ p = some E → E.mode = .rootb → p ∉ s.spine → AnchoredS Γ E F s.killVars)
    (spineNd : s.spine.Nodup) (spineDom : ∀ v ∈ s.spine, ∃ E, Γ v = some E) (catchOK : CatchOK m s)
    (cover : Covers m)
    (pinOut : ∀ p E, Γ p = some E → E.mode = .rootb → p ∉ s.spine → ∀ r ∈ roots E.vdeps, r ∉ s.spine)
    (pinIn : PinOK Γ s)
    (dtorOut : ∀ v E, Γ v = some E → E.dbind = true → E.mode.ownSlot = true →
                (E.ty ≠ .int ∨ E.mode = .rootb) → v ∉ s.spine → ∀ d ∈ E.vdeps,
                d.kind.isName = false → d.root ∉ s.spine)
    (dtorIn : DtorPinOK Γ s) : Inv m Γ F s :=
  ⟨toMInv, nvS, nvF, anch, spineNd, spineDom, catchOK, cover, pinOut, pinIn, dtorOut, dtorIn⟩

/-- Agora #755: `StmtT.withLock`'s `hna` where the payload owns no destructor
    value (its type is known) or the body assigns nothing to the binding. -/
syntax "lock_na" : tactic
macro_rules
  | `(tactic| lock_na) =>
    `(tactic| first
      | (intro h; simp [Ty.holdsDtor] at h; done)
      | (intro _; simp [Stmt.assigns]; done))

/-! ### Typing of statements

Here, after the invariant, because the run-time form of a `recover` frame
is typed by the store it will return to. -/

/-- The bindings outside `sp` are those of `Δ`, with their modes and types,
    and a borrowed parameter's entry unchanged. -/
def KeepOut (Γ Δ : Ctx) (sp : List Var) : Prop :=
  (∀ v E, Γ v = some E → v ∉ sp →
    ∃ E', Δ v = some E' ∧ E'.mode = E.mode ∧ E'.ty = E.ty ∧ (E.mode = .rootb → E' = E)) ∧
  (∀ v E', Δ v = some E' → v ∉ sp ∧ ∃ E, Γ v = some E)

/-! ### The call's result frame (`resFrame`): a scope's, or a destructor frame's -/

/-- Agora #607: the shapes a call's owned result of a destructor frame has:
    a destructor type, or a nest of `Vec`s around one. -/
def ResDTy (g : Nat) (t τ : Ty) : Prop :=
  τ = .dtor g t ∨ ∃ n, τ = .vec (Ty.nest n (.dtor g t))

theorem ResDTy.of_dhead {τ : Ty} {g : Nat} (h : τ.dhead = some g) : ∃ t, ResDTy g t τ := by
  obtain ⟨n, t, rfl⟩ := Ty.dhead_some h
  cases n with
  | zero => exact ⟨t, Or.inl rfl⟩
  | succ n => exact ⟨t, Or.inr ⟨n, rfl⟩⟩

theorem ResDTy.dhead {τ : Ty} {g : Nat} {t : Ty} (h : ResDTy g t τ) : τ.dhead = some g := by
  rcases h with rfl | ⟨n, rfl⟩
  · rfl
  · simp [Ty.dhead]

theorem ResDTy.holdsDtor {τ : Ty} {g : Nat} {t : Ty} (h : ResDTy g t τ) : τ.holdsDtor = true := by
  rcases h with rfl | ⟨n, rfl⟩ <;> simp [Ty.holdsDtor]

theorem ResDTy.inj {τ : Ty} {g g' : Nat} {t t' : Ty} (h : ResDTy g t τ) (h' : ResDTy g' t' τ) :
    g = g' ∧ t = t' := by
  have key : ∀ n n' : Nat, Ty.nest n (.dtor g t) = Ty.nest n' (.dtor g' t') → g = g' ∧ t = t' := by
    intro n; induction n with
    | zero => intro n' e; cases n' with
      | zero => cases e; exact ⟨rfl, rfl⟩
      | succ n' => cases e
    | succ n ih => intro n' e; cases n' with
      | zero => cases e
      | succ n' => exact ih n' (by simpa using e)
  rcases h with rfl | ⟨n, rfl⟩ <;> rcases h' with e | ⟨n', e⟩
  · cases e; exact ⟨rfl, rfl⟩
  · cases e
  · cases e
  · exact key n n' (Ty.vec.inj e)

theorem resFrame_cases (fn : Fn) (r : Var) (s : Stmt) :
    resFrame fn r s = .scope r s ∨
      ∃ g t, fn.resOwn = true ∧ ResDTy g t fn.resTy ∧
        resFrame fn r s = .scopeD r g s := by
  unfold resFrame; split
  · rename_i g ho hg
    obtain ⟨t, ht⟩ := ResDTy.of_dhead hg
    exact Or.inr ⟨g, t, ho, ht, rfl⟩
  · exact Or.inl rfl

@[simp] theorem resFrame_spine (fn : Fn) (r : Var) (s : Stmt) : (resFrame fn r s).spine = r :: s.spine := by
  unfold resFrame; split <;> rfl

@[simp] theorem resFrame_vars (fn : Fn) (r : Var) (s : Stmt) : (resFrame fn r s).vars = r :: s.vars := by
  unfold resFrame; split <;> rfl

@[simp] theorem resFrame_hasThru (fn : Fn) (r : Var) (s : Stmt) : (resFrame fn r s).hasThru = s.hasThru := by
  unfold resFrame; split <;> rfl

@[simp] theorem resFrame_assigns (fn : Fn) (r : Var) (s : Stmt) : (resFrame fn r s).assigns = s.assigns := by
  unfold resFrame; split <;> rfl

@[simp] theorem resFrame_catchOK (m : Mem) (fn : Fn) (r : Var) (s : Stmt) :
    CatchOK m (resFrame fn r s) = CatchOK m s := by
  unfold resFrame; split <;> rfl

@[simp] theorem resFrame_pinOK (Γ : Ctx) (fn : Fn) (r : Var) (s : Stmt) :
    PinOK Γ (resFrame fn r s) = PinOK Γ s := by
  unfold resFrame; split <;> rfl

@[simp] theorem resFrame_dtorPinOK (Γ : Ctx) (fn : Fn) (r : Var) (s : Stmt) :
    DtorPinOK Γ (resFrame fn r s) = (DtorIn Γ r s ∧ DtorPinOK Γ s) := by
  unfold resFrame; split <;> rfl

/-- A2-drop.3b: the type of a destructor frame's binding (`scopeD x f`):
    the destructor type `Ty.dtor f t` itself, or a `Vec` of such values,
    which the frame's end drains (`Step.scopeDDrain`), or (Agora #607) a
    `Vec` of such `Vec`s at any depth (`Ty.nest`), whose drain binds each
    inner `Vec` by a `letd` frame of the same `f`, which drains it in turn.
    (Agora #782: the drained `Vec`'s elements may hold views, of bindings
    older than the `Vec`'s: its binding is armed, `Ty.dtorViews`, and each
    element moved out to its own `letd` is armed with them.) -/
def ScopeDTy (f : Nat) (t τ : Ty) : Prop :=
  τ = .dtor f t ∨ (∃ n, τ = .vec (Ty.nest n (.dtor f t)))

/-- What `letd x f r s` binds, at the type `τ`, from a value of type `a`: a
    destructor value (a `t` made here, or one of a destructor type over `t`
    moved in: that type, or another where `LetdFn` allows), or a `Vec` of
    destructor values, or of such `Vec`s (Agora #607). -/
def LetdTy (f : Nat) (t a τ : Ty) : Prop :=
  (τ = .dtor f t ∧ (a = t ∨ ∃ g, a = .dtor g t)) ∨
    (∃ n, τ = .vec (Ty.nest n (.dtor f t)) ∧ a = τ)

theorem LetdTy.scopeD {f : Nat} {t a τ : Ty} (h : LetdTy f t a τ) : ScopeDTy f t τ := by
  rcases h with ⟨h, _⟩ | ⟨n, h, _⟩
  · exact Or.inl h
  · exact Or.inr ⟨n, h⟩

/-- Agora #607: an element of a drained `Vec`, moved out to a `letd` of its
    own frame, is bound at its own type: a destructor value, or a drained
    `Vec` in turn. -/
theorem LetdTy.elem {f n : Nat} {t : Ty} :
    LetdTy f t (Ty.nest n (.dtor f t)) (Ty.nest n (.dtor f t)) := by
  cases n with
  | zero => exact Or.inl ⟨rfl, Or.inr ⟨f, rfl⟩⟩
  | succ n => exact Or.inr ⟨n, rfl, rfl⟩

/-- What `letd` binds is no integer: a struct or an enum, or its destructor
    type, or a `Vec`. -/
theorem LetdTy.ne_int {f : Nat} {t a τ : Ty} (h : LetdTy f t a τ) (hst : t.isStruct = true) :
    a ≠ .int := by
  rcases h with ⟨_, h' | ⟨g, h'⟩⟩ | ⟨_, h1, h'⟩
  · rw [h']; cases t <;> simp_all [Ty.isStruct]
  · rw [h']; simp
  · rw [h', h1]; simp

theorem ScopeDTy.hasFn {f : Nat} {t τ : Ty} (h : ScopeDTy f t τ) (hf : t.hasFn = false) :
    τ.hasFn = false := by
  rcases h with rfl | ⟨_, rfl⟩ <;> simpa [Ty.hasFn] using hf

theorem ScopeDTy.holdsView {f : Nat} {t τ : Ty} (h : ScopeDTy f t τ) : τ.holdsView = t.holdsView := by
  rcases h with rfl | ⟨n, rfl⟩
  · simp [Ty.holdsView]
  · simp [Ty.holdsView]

/-- The binding is armed exactly when its type holds views. -/
theorem ScopeDTy.dtorViews {f : Nat} {t τ : Ty} (h : ScopeDTy f t τ) : τ.dtorViews = τ.holdsView := by
  rcases h with rfl | ⟨n, rfl⟩
  · simp [Ty.dtorViews, Ty.holdsView]
  · simp [Ty.holdsView]

theorem ScopeDTy.ne_int {f : Nat} {t τ : Ty} (h : ScopeDTy f t τ) : τ ≠ .int := by
  rcases h with rfl | ⟨_, rfl⟩ <;> simp

/-- Agora #755: a nest of `Vec`s around a destructor type, at any depth, is
    a destructor frame's binding's type (what `Step.reap` binds an orphan's
    payload at). -/
theorem ScopeDTy.nest (n f : Nat) (t : Ty) : ScopeDTy f t (Ty.nest n (.dtor f t)) := by
  cases n with
  | zero => exact Or.inl rfl
  | succ n => exact Or.inr ⟨n, rfl⟩

/-- `f` is a destructor for values of type `t`: it takes one borrowed `t`,
    returns an integer and lends, holds and stores nothing. -/
def DtorOK (P : Prog) (f : Nat) (t : Ty) : Prop :=
  ∃ fn, P[f]? = some fn ∧ fn.params = [(.inp, t)] ∧ fn.resTy = .int ∧ fn.resOwn = false ∧
    fn.lends = [] ∧ fn.rholds = [] ∧ fn.outHolds = [] ∧
    -- a destructor that changes elements through a borrow (Agora #295) is
    -- handed a value that holds no views, as any call into such code must
    -- be (`CallT`'s `ThruFn` premise): the value it runs on passes none
    (ThruFn P f → t.holdsView = false) ∧
    -- (AGORA-1316: it changes nothing through its lent value, `Fn.thru`)
    fn.thruOn = []

/-- Agora #616: `f` is the drop glue of the struct `t`: a function that
    takes one value of the destructor type `Ty.dtor f t` *owned* (`sink`)
    and takes it apart first thing (`unpair`), so each field is a binding of
    its own: a field that holds a destructor value goes to its `letd`
    (`StmtT.unpair`'s `hdx` / `hdz`), whose frame runs its destructor, on a
    panic in another field's too.  Its tail does nothing else (`Stmt.pureGlue`),
    so `unpair` of such a struct anywhere does what its drop does.  (Agora
    #633: the struct may hold views, of the caller's bindings: the frame's end
    moves it into the glue as any `sink` argument, `glueCall_typed`.) -/
def GlueOK (P : Prog) (f : Nat) (t : Ty) : Prop :=
  ∃ fn a b, P[f]? = some fn ∧ t = .prod a b ∧ fn.params = [(.sink, .dtor f t)] ∧ fn.resTy = .int ∧
    fn.resOwn = false ∧ fn.lends = [] ∧ fn.rholds = [] ∧ fn.outHolds = [] ∧ (ThruFn P f → t.holdsView = false) ∧
    ∃ x z s, fn.body = .unpair 0 x z s ∧ s.pureGlue = true

/-- Agora #632: `f` is the drop glue of the enum `t`: a function that takes
    one value of the destructor type `Ty.dtor f t` owned and matches on its
    tag; in the arm of a variant whose payload holds a destructor value the
    payload moves out to a `letd` first thing (`takel` / `taker`), whose
    frame runs its destructor; the arms do nothing else (`Stmt.pureGlue`).
    (Agora #750: the enum may hold views, a payload of its own, as a
    struct's field may since #633: the frame's end moves it into the glue
    as any `sink` argument; witness `A2.DtorWitness.main12_safe`.) -/
def EnumGlueOK (P : Prog) (f : Nat) (t : Ty) : Prop :=
  ∃ fn a b sa sb, P[f]? = some fn ∧ t = .sum a b ∧
    fn.params = [(.sink, .dtor f t)] ∧ fn.resTy = .int ∧
    fn.resOwn = false ∧ fn.lends = [] ∧ fn.rholds = [] ∧ fn.outHolds = [] ∧ (ThruFn P f → t.holdsView = false) ∧
    fn.body = .ite (.isl 0) sa sb ∧ sa.pureGlue = true ∧ sb.pureGlue = true ∧
    (a.holdsDtor = true → ∃ y g k, sa = .letd y g (.takel 0) k) ∧
    (b.holdsDtor = true → ∃ z g k, sb = .letd z g (.taker 0) k)

/-- Agora #616, #632: `f` is the drop glue of a struct or an enum `t` that
    has a `% Drop` of its own (`i`, which takes the value lent) beside fields
    or a payload that hold destructor values: `f` takes the value owned,
    rebinds it under the fields' (or the payload's) glue `h` (a `letd` at
    `Ty.dtor h t`: from there on a panic takes it apart, a frame per part),
    runs the impl on it lent, and sets its result.  nurlc's order: the impl,
    then the parts.  (Agora #633, #750: a struct's or an enum's may hold views;
    witness `A2.DtorWitness.main13_safe`.) -/
def ImplGlueOK (P : Prog) (f : Nat) (t : Ty) (h i : Nat) : Prop :=
  ∃ fn w r e, P[f]? = some fn ∧ t.isStruct = true ∧
    fn.params = [(.sink, .dtor f t)] ∧ fn.resTy = .int ∧
    fn.resOwn = false ∧ fn.lends = [] ∧ fn.rholds = [] ∧ fn.outHolds = [] ∧ (ThruFn P f → t.holdsView = false) ∧
    (GlueOK P h t ∨ EnumGlueOK P h t) ∧ DtorOK P i (.dtor h t) ∧
    fn.body = .letd w h (.var 0) (.letcall r i [w] (.assign 1 (.expr e)))

/-- Agora #609: `f` is the drop glue of the closure type `t` (class
    `dropd`: its environment holds destructor values): `f` takes the closure
    owned and calls its drop method `j` first thing, whose interface takes
    the receiver owned too (`StmtT.callcE`'s second case): the environment
    is handed to the method's code for good (`Step.callcD`), which binds what
    it holds under `letd`s (`DtorParamsOK`), so each destructor runs, on a
    panic in another's too.  Then the integer result is set and nothing else
    runs. -/
def ClosureGlueOK (P : Prog) (f : Nat) (t : Ty) : Prop :=
  ∃ fn ms j σ sig r e, P[f]? = some fn ∧ t = .fn ms .dropd ∧
    fn.params = [(.sink, .dtor f t)] ∧ fn.resTy = .int ∧
    fn.resOwn = false ∧ fn.lends = [] ∧ fn.rholds = [] ∧ fn.outHolds = [] ∧ (ThruFn P f → t.holdsView = false) ∧
    ms[j]? = some σ ∧ P[σ]? = some sig ∧ sig.params = [(.sink, .dtor f t)] ∧
    fn.body = .callcE r 0 j [] (.assign 1 (.expr e))

/-- What `unpair` takes apart is a struct under its destructor type, if any. -/
theorem unpair_undtor {τ a b : Ty} {G : Nat → Prop} (h : τ = .prod a b ∨ ∃ f, τ = .dtor f (.prod a b) ∧ G f) :
    τ.undtor = .prod a b := by
  rcases h with h | ⟨f, h, _⟩ <;> subst h <;> rfl

theorem unpair_ne_int {τ a b : Ty} {G : Nat → Prop} (h : τ = .prod a b ∨ ∃ f, τ = .dtor f (.prod a b) ∧ G f) :
    τ ≠ .int := by
  rcases h with h | ⟨f, h, _⟩ <;> subst h <;> simp

/-- What runs when a value of the destructor type `Ty.dtor f t` is dropped:
    a destructor that takes it lent (`DtorOK`; then the tree is freed with
    no code, so a struct `t` holds no destructor value), or a struct's
    glue, which takes it apart (`GlueOK`), or first runs the value's own
    impl on it (`ImplGlueOK`), or an enum's glue (`EnumGlueOK`), or (Agora
    #609) a closure's, which calls its drop method (`ClosureGlueOK`). -/
def DropFnOK (P : Prog) (f : Nat) (t : Ty) : Prop :=
  (DtorOK P f (.dtor f t) ∧ t.holdsDtor = false) ∨ GlueOK P f t ∨
    (∃ h i, ImplGlueOK P f t h i) ∨ EnumGlueOK P f t ∨ ClosureGlueOK P f t

/-- A glue of any kind takes its value owned. -/
theorem sinkOf {P : Prog} {f : Nat} {t : Ty}
    (hg : GlueOK P f t ∨ (∃ h i, ImplGlueOK P f t h i) ∨ EnumGlueOK P f t ∨ ClosureGlueOK P f t) :
    ∃ fn, P[f]? = some fn ∧ fn.params = [(.sink, .dtor f t)] ∧
      fn.resOwn = false ∧ (ThruFn P f → t.holdsView = false) := by
  rcases hg with ⟨fn, _, _, hfn, _, hps, _, hro, _, _, _, hnt, _⟩ |
    ⟨_, _, fn, _, _, _, hfn, _, hps, _, hro, _, _, _, hnt, _⟩ |
    ⟨fn, _, _, _, _, hfn, _, hps, _, hro, _, _, _, hnt, _⟩ |
    ⟨fn, _, _, _, _, _, _, hfn, _, hps, _, hro, _, _, _, hnt, _⟩
  · exact ⟨fn, hfn, hps, hro, hnt⟩
  · exact ⟨fn, hfn, hps, hro, hnt⟩
  · exact ⟨fn, hfn, hps, hro, hnt⟩
  · exact ⟨fn, hfn, hps, hro, hnt⟩

/-- What `letd x f r s` asks of `f`, binding a value of type `a`: `f` is the
    destructor of `Ty.dtor f t` (`DropFnOK`); and a value of ANOTHER
    destructor type `Ty.dtor g t` moves in only where that is `g`'s drop
    (Agora #616): `g` is a struct's glue with an impl, `f` its fields' glue,
    and the scope starts with the impl's call on the new binding. -/
def LetdFn (P : Prog) (f : Nat) (t a : Ty) (x : Var) (s : Stmt) : Prop :=
  DropFnOK P f t ∧ ∀ g, a = .dtor g t → g ≠ f → ∃ i r k, ImplGlueOK P g t f i ∧ s = .letcall r i [x] k

theorem LetdFn.of {P : Prog} {f : Nat} {t a : Ty} {x : Var} {s : Stmt} (h : DropFnOK P f t)
    (hn : ∀ g, a = .dtor g t → g = f) : LetdFn P f t a x s :=
  ⟨h, fun g hg hne => absurd (hn g hg) hne⟩

/-- Agora #632: a payload is taken out of an enum under a destructor type
    (`RhsT.takel` / `taker`) only where the enum's destructor is its glue:
    taking the payload out is then what its drop does. -/
def TakeOK (P : Prog) (Γ : Ctx) (r : Rhs) : Prop :=
  ∀ y Ey g u, (r = .takel y ∨ r = .taker y) → Γ y = some Ey → Ey.ty = .dtor g u → EnumGlueOK P g u

theorem TakeOK.triv {P : Prog} {Γ : Ctx} {r : Rhs} (h : ∀ y, r ≠ .takel y ∧ r ≠ .taker y) : TakeOK P Γ r :=
  fun y _ _ _ hr _ _ => by
    rcases hr with hr | hr
    · exact absurd hr (h y).1
    · exact absurd hr (h y).2

/-- `TakeOK` for a right-hand side that is no `takel` / `taker`. -/
syntax "take_triv" : tactic
macro_rules
  | `(tactic| take_triv) =>
    `(tactic| exact TakeOK.triv (fun y => ⟨(by intro h; cases h), (by intro h; cases h)⟩))

/-- `LetdFn` where the value bound is of no other destructor type, and is
    no payload taken out. -/
macro "letd_fn" h:term : term =>
  `(And.intro (LetdFn.of $h (fun g hg => by
      first
        | exact (Ty.dtor.inj hg).1.symm
        | exact Ty.noConfusion hg
        | (cases hg; rfl)
        | (injection hg with h1 _; exact h1.symm)
        | (simp_all; done)
        | (exfalso; revert hg; simp_all [popE, compE]; done)))
      (TakeOK.triv (fun y => ⟨(by intro h; cases h), (by intro h; cases h)⟩)))

/-- A2-drop.3a: `letv`'s side condition, that the value it binds owned is of
    no destructor type, for an entry the rules build (none but `letd`'s is of
    one): its type is no destructor type, or its mode no owner. -/
syntax "no_dtor" : tactic
macro_rules
  | `(tactic| no_dtor) => `(tactic| first
      | (intro _; rfl)
      | (intro h; simp_all [Ty.hasDtor, Ty.holdsDtor]; done)
      | (intro h; exfalso; revert h; simp_all; done)
      | (intro h; exfalso; revert h; simp_all [getE, projE, intE]; done))

/-- ... and that an owned value of a destructor type is handed to its
    `letd` first thing (`Stmt.movedFirst`), where a type is concrete: it is no
    destructor type, or the value is not owned. -/
syntax "dtor_head" : tactic
macro_rules
  | `(tactic| dtor_head) => `(tactic| first
      | (intro _ h; simp_all [Ty.hasDtor, Ty.holdsDtor])
      | (intro h; exfalso; revert h; simp_all)
      | (intro _ h; exfalso; revert h; simp_all [Ty.hasDtor, Ty.holdsDtor])
      | (intro _ _ _ h; simp_all [Ty.hasDtor, Ty.holdsDtor])
      | (intro fn hf ho; simp_all [Ty.hasDtor, Ty.holdsDtor]))

/-- AGORA-1095: `NoRepl` where the arguments hold no name that may change
    its binding (every program but one whose closure replaces a capture). -/
syntax "no_repl" : tactic
macro_rules
  | `(tactic| no_repl) => `(tactic| first
      | exact NoRepl.nil _
      | (unfold NoRepl; decide)
      | (intro d hd; exfalso; simp_all [mutNames, argNames, argE, nameDeps, Entry.vdeps, Mode.ownSlot]; done)
      | (intro d hd; simp_all [mutNames, argNames, argE, nameDeps, Entry.vdeps, Mode.ownSlot]; done))

/-! ### Agora #871: early exits

A `block` is left by an `exit 0` of it, and an `exit (n + 1)` leaves it
for the block around it (`Stmt.block`, `Stmt.exit`): nurlc's `break`,
`continue` and early `^`.  The typing says, of every statement, where its
exits may be taken: `ξ n Γ` holds of a context `Γ` an `exit n` may be
taken from.  A scope's body's exits end the scope first (`Exits.under`):
the frame's end runs then, as at the body's end (`Step.scopeExit`).  A
block's body's `exit 0` reaches the block's end (`Exits.blk`).  The
bodies the calculus runs as code — a call's, a closure's, a lock's
check-out, a `recover` — are left by no exit (`Exits.none`). -/

/-- Where the exits of a statement may be taken from: `ξ n Γ`, an `exit n`
    from the context `Γ`. -/
abbrev Exits := Nat → Ctx → Prop

/-- No exit leaves. -/
protected def Exits.none : Exits := fun _ _ => False

/-- An exit may also be taken from a context stronger than one it may be
    taken from (`Weaker`): the typing's `sub`. -/
def Exits.up (ξ : Exits) (n : Nat) (Γ : Ctx) : Prop := ξ n Γ ∨ ∃ Γ0, Weaker Γ Γ0 ∧ ξ n Γ0

/-- The exits of a scope's body (`letv`, a call's result, `unpair`'s
    fields, `scope`): the scope of `x` ends there (`EndOK`, as at its
    body's end), and the exit goes on from the context it leaves. -/
def Exits.under (ξ : Exits) (x : Var) : Exits := fun n Γ =>
  EndOK Γ x ∧ ξ n (exitScope x Γ)

/-- The exits of a destructor frame's body (`letd`, `scopeD`): as a
    scope's, and the binding (an owner, no borrowed parameter), of a type
    that holds views, is `letd`'s (its destructor reads them), as at the
    frame's end. -/
def Exits.underD (ξ : Exits) (x : Var) : Exits := fun n Γ =>
  EndOK Γ x ∧ (∀ E, Γ x = some E → E.mode ≠ .rootb ∧ (E.ty.holdsView = true → E.dbind = true)) ∧
    ξ n (exitScope x Γ)

/-- The exits of a block's body that ends at `Δ`: an `exit 0` reaches
    the block's end from a context weaker than `Δ`'s or equal to it; an
    `exit (n + 1)` is the block's own `exit n`. -/
def Exits.blk (ξ : Exits) (Δ : Ctx) : Exits
  | 0, Γ => Γ = Δ ∨ Weaker Γ Δ
  | n + 1, Γ => ξ n Γ

/-- AGORA-1058: `vec_push x y` is typed from `Γ` to `Δ`: `StmtT.push`'s
    premises, as a proposition of their own, so that an exits context can
    say that an element goes back (`Exits.give`; `PushT.stmt`). -/
def PushT (Γ : Ctx) (F : List Var) (x y : Var) (Δ : Ctx) : Prop :=
  ∃ (Γ1 : Ctx) (Ex Ey Ex1 : Entry) (t : Ty) (D : List Dep),
    Γ x = some Ex ∧ Ex.live = true ∧ Ex.ty = .vec t ∧ canDo Ex.mode .realloc ∧ x ∉ F ∧
    Γ y = some Ey ∧ Ey.live = true ∧ Ey.ty = t ∧ y ≠ x ∧
    PushArg Γ F y Ey t D Γ1 ∧ x ∉ roots D ∧
    Γ1 x = some Ex1 ∧ Ex1.live = true ∧ DtorSafe Γ1 .realloc t.holdsView x ∧
    (Ex1.dbind = true → ownHeld true t D ⊆ Ex1.held) ∧ OwnFree x Ex ∧
    Δ = setE (kill .realloc t.holdsView x Γ1) x (pushE y x Ey { Ex1 with held := Ex1.held ++ ownHeld true t D, heldFresh := Ex1.heldFresh && !t.holdsView })

/-- AGORA-1058: the exits of an element frame's body (`give`, `withElem`):
    the element `x` goes back into `v` first, typed as the give-back at the
    body's end is (the push `vec_push v x`, weakened as a typing may be,
    `StmtT.sub`, after which nothing depends on `v` inside an element by
    index, `NoIdx`), and the exit goes on from the context that leaves. -/
def Exits.give (ξ : Exits) (F : List Var) (v x : Var) : Exits := fun n Γ =>
  ∃ Δ0 Δ, PushT Γ F v x Δ0 ∧ (Δ0 = Δ ∨ Weaker Δ0 Δ) ∧ NoIdx Δ v ∧ ξ.up n Δ

/-- AGORA-1174 (item 3): the call of `f` keeps the caller's view `sv` of
    its `sink` argument at `j`: `f` keeps that parameter (`Fn.keeps`, so
    `KeepOK`: its body moves the parameter's buffer whole into its owned
    result), and `sv` is exactly the view the callee's ghost stands for
    (`ghostE`: a fresh slice of the argument), lent to nothing, not the
    result's binding nor an argument, and depended on by no binding. The
    result holds no destructor value and the elements no closure. -/
def KeptCall (P : Prog) (Γ : Ctx) (F : List Var) (x : Var) (f : Nat) (args : List Var) (j : Nat) (u : Ty)
    (sv : Var) : Prop :=
  ∃ fn, P[f]? = some fn ∧ fn.resOwn = true ∧ fn.resTy.holdsDtor = false ∧ u.hasFn = false ∧
    j ∈ fn.keeps ∧ fn.params[j]? = some (.sink, .vec u) ∧
    Γ sv = some (ghostE u (args.getD j 0)) ∧ sv ∉ F ∧ sv ≠ x ∧ sv ∉ args ∧
    ∀ v E, Γ v = some E → sv ∉ roots E.vdeps

theorem KeptCall.get {P : Prog} {Γ : Ctx} {F : List Var} {x : Var} {f : Nat} {args : List Var} {j : Nat}
    {u : Ty} {sv : Var} (h : KeptCall P Γ F x f args j u sv) :
    sv ∉ F ∧ sv ≠ x ∧ sv ∉ args ∧ Γ sv = some (ghostE u (args.getD j 0)) ∧
      ∀ v E, Γ v = some E → sv ∉ roots E.vdeps := by
  obtain ⟨_, _, _, _, _, _, _, h1, h2, h3, h4, h5⟩ := h
  exact ⟨h2, h3, h4, h1, h5⟩

inductive StmtT (P : Prog) : Exits → Ctx → List Var → Stmt → Ctx → Prop
  | skip {Γ : Ctx} {F : List Var} : StmtT P ξ Γ F .skip Γ
  | seq {Γ Γ1 Δ : Ctx} {F : List Var} {a b : Stmt} :
      b.src = true → StmtT P ξ Γ F a Γ1 → StmtT P ξ Γ1 F b Δ → StmtT P ξ Γ F (.seq a b) Δ
  | letv {Γ Γ1 Δ : Ctx} {F : List Var} {x : Var} {r : Rhs} {s : Stmt} {E : Entry}
      (hs : s.src = true) (hx : Γ x = none) (hxF : x ∉ F) (hr : RhsT Γ F r E Γ1)
      -- S2a (AGORA-1077): an owner moved out of `y` holds what was rooted
      -- at `y` in memory as rooted at `x`, its owner now (`Rhs.bindE`)
      (hb : StmtT P (ξ.under x) (setE Γ1 x (r.bindE x E)) F s Δ) (he : EndOK Δ x)
      -- A2-drop.3a: an owned value of a destructor type, or of a struct or
      -- an enum holding one, is bound by `letd` (its scope runs the
      -- destructor, a struct's glue), wherever it came from
      (hnd : E.mode = .own → E.ty.holdsDtor = false := by no_dtor) :
      StmtT P ξ Γ F (.letv x r s) (exitScope x Δ)
  /-- AGORA-1257: an owner declared before its value (`Rhs.undef`, nurlc's
      `let x none` of an owned type at the join of a value-producing `?` or
      `??`): its entry is dead and holds nothing, its slot owns nothing
      (`Step.letvU`), and the first `assign` gives it a value (`assign`
      revives a dead owner). No `RhsT` types it: every right-hand side makes
      a live entry (`RhsT.out`). Of a type that holds no view: a call that
      places it keeps its entry as it is (`S.liftE`). -/
  | letu {Γ Δ : Ctx} {F : List Var} {x : Var} {t : Ty} {s : Stmt}
      (hs : s.src = true) (hx : Γ x = none) (hxF : x ∉ F)
      (hok : t.ok = true) (how : t.owning = true ∧ t.holdsView = false) (hnd : t.holdsDtor = false)
      (hb : StmtT P (ξ.under x) (setE Γ x ⟨t, .own, false, [], [], false, false, false, false⟩) F s Δ)
      (he : EndOK Δ x) :
      StmtT P ξ Γ F (.letv x (.undef t) s) (exitScope x Δ)
  /-- AGORA-1173 (Agora #799): a literal of an owner `y`, moved into its
      first field, keeps what viewed `y`: it views it in `x`, which owns
      `y`'s value now (`keepCtx`), as nurlc keeps it. The second field `z`
      (AGORA-1174, `KeepZ`) is an integer, a view, or another owner moved
      in too, whose views are kept the same way: the moved owners are
      `y :: zs`. Each move asks what `RhsT.pair` asks of a moved owner
      (`MoveOK`), and the literal holds what the moved owners and the view
      held, which reaches none of them back (`KeepH`). -/
  | letk {Γ Δ : Ctx} {F : List Var} {x y z : Var} {s : Stmt} {Ey Ez : Entry} {H : List Dep}
      {zs : List Var} {sw : Bool}
      (hs : s.src = true) (hx : Γ x = none) (hxF : x ∉ F)
      (hy : Γ y = some Ey) (hys : MoveOK Γ F (y :: zs))
      (hz : Γ z = some Ez) (hzl : Ez.live = true) (hzk : KeepZ y z Ez H zs)
      (hH : KeepH Γ (y :: zs) (Ey.held ++ H)) (hsw : SwapOK sw zs Ey)
      (hb : StmtT P (ξ.under x) (keepCtx (y :: zs) x Γ Ey (Ty.kprod sw Ey.ty Ez.ty) H) F s Δ) (he : EndOK Δ x) :
      StmtT P ξ Γ F (.letv x (Rhs.kpair sw y z) s) (exitScope x Δ)
  /-- AGORA-1179: a literal of an owner `y` and a view `z` of `y`'s own
      tree (`SelfView`): `x` owns `y`'s tree and, beside it, a view of it.
      What viewed `y` views it in `x` (`keepCtx`), `z` too, and `x`'s entry
      records the view of its own tree (`⟨x, .own⟩`), which ends whatever
      would edit, move or free the tree (`OwnFree`, `Eff.kills_own`); it is
      held-fresh when `y`'s type holds no view (`selfCtx`). -/
  | letks {Γ Δ : Ctx} {F : List Var} {x y z : Var} {s : Stmt} {Ey Ez : Entry} {u : Ty} {sw : Bool}
      (hs : s.src = true) (hx : Γ x = none) (hxF : x ∉ F)
      (hy : Γ y = some Ey) (hys : MoveOK Γ F [y])
      (hz : Γ z = some Ez) (hzl : Ez.live = true) (hzv : SelfView y Ez u) (hH : KeepH Γ [y] Ey.held)
      (hb : StmtT P (ξ.under x) (selfCtx y x Γ Ey (Ty.kprod sw Ey.ty (.slice u))) F s Δ)
      (he : EndOK Δ x) :
      StmtT P ξ Γ F (.letv x (Rhs.kpair sw y z) s) (exitScope x Δ)
  /-- AGORA-1180: an enum literal of an owner `y` (`Rhs.kinj`) keeps what
      viewed `y`, as `letk` keeps it: it views it in `x`, which owns `y`'s
      value now, under the variant (`keepCtx`), as nurlc keeps it. The move
      asks what `RhsT.inl` / `RhsT.inr` ask of a moved owner (`MoveOK`), the
      other variant's type holds no destructor value (`letv`'s `hnd`), and
      the literal holds what `y` held, which reaches `y` back in nothing
      (`KeepH`). -/
  | letki {Γ Δ : Ctx} {F : List Var} {x y : Var} {s : Stmt} {Ey : Entry} {a : Ty} {b : Bool}
      (hs : s.src = true) (hx : Γ x = none) (hxF : x ∉ F)
      (hy : Γ y = some Ey) (hys : MoveOK Γ F [y]) (ha : a.ok = true) (had : a.holdsDtor = false)
      -- (AGORA-1408: the other variant is flat, `RhsT.inl`)
      (haf : a.sliceFlat = true)
      (hH : KeepH Γ [y] Ey.held)
      (hb : StmtT P (ξ.under x) (keepCtx [y] x Γ Ey (Ty.ksum b Ey.ty a) []) F s Δ) (he : EndOK Δ x) :
      StmtT P ξ Γ F (.letv x (Rhs.kinj b y a) s) (exitScope x Δ)
  /-- AGORA-1177: `arc_new` of an owner `y` keeps what viewed `y`: it views
      the tree in the new block's payload through `x`'s share now
      (`arcKeepCtx`), as a view `arc_get` lends of the payload does, as
      nurlc keeps it. The move asks what `RhsT.pair` asks of a moved owner
      (`MoveOK`), and what `RhsT.arcNew` asks of a payload: a type that
      holds no view, no closure, no library handle and no read guard. The
      owner holds nothing, as the share does. -/
  | letak {Γ Δ : Ctx} {F : List Var} {x y : Var} {s : Stmt} {Ey : Entry} {t : Ty}
      (hs : s.src = true) (hx : Γ x = none) (hxF : x ∉ F)
      (hy : Γ y = some Ey) (hys : MoveOKs Γ F [y]) (hty : Ey.ty = t)
      (hpl : ArcPay y Ey t) (hnc : t.hasCell = false) (hng : t.hasGuard = false)
      (hb : StmtT P (ξ.under x) (arcKeepCtx y x Γ t) F s Δ) (he : EndOK Δ x) :
      StmtT P ξ Γ F (.letv x (.arcNew t y) s) (exitScope x Δ)
  | letcall {Γ Γ1 Δ : Ctx} {F : List Var} {x : Var} {f : Nat} {args : List Var} {s : Stmt}
      {E : Entry}
      -- (AGORA-1528: with the arguments the call writes back live again)
      (h1 : s.src = true) (h2 : Γ x = none) (h3 : x ∉ F) (h4 : CallBT P Γ F f args E Γ1)
      (h5 : StmtT P (ξ.under x) (setE Γ1 x E) F s Δ) (h6 : EndOK Δ x)
      -- A2-drop.3a: an owned result of a destructor type goes to its `letd`
      -- first thing, whose scope runs the destructor where `x`'s ends
      -- (and is given no other value in it: its drop would run none, `Stmt.assigns`)
      (hdk : ∀ fn, P[f]? = some fn → fn.resOwn = true → fn.resTy.holdsDtor = true →
        x ∈ s.movedFirst ∧ x ∉ s.assigns := by dtor_head)
      -- AGORA-1095: no argument holds a name that may replace its binding
      (hnr : NoRepl Γ args := by no_repl) :
      StmtT P ξ Γ F (.letcall x f args s) (exitScope x Δ)
  /-- AGORA-1174 (item 3): a call that keeps a view of a `sink` argument
      (`KeptCall`): the callee moves the parameter's buffer whole into its
      result (`KeepOK`), so the caller's view `sv` of the argument at `j`,
      dead after a plain call, stays live as a view of the result, `x`. -/
  | letcallk {Γ Γ1 Δ : Ctx} {F : List Var} {x : Var} {f : Nat} {args : List Var} {s : Stmt}
      {E : Entry} {j : Nat} {u : Ty} {sv : Var}
      (h1 : s.src = true) (h2 : Γ x = none) (h3 : x ∉ F) (h4 : CallT P Γ F f args E Γ1)
      (hkc : KeptCall P Γ F x f args j u sv)
      (h5 : StmtT P (ξ.under x) (upd (setE Γ1 x E) sv (some (ghostE u x))) F s Δ) (h6 : EndOK Δ x)
      (hnr : NoRepl Γ args := by no_repl) :
      StmtT P ξ Γ F (.letcall x f args s) (exitScope x Δ)
  | scope {Γ Δ : Ctx} {F : List Var} {x : Var} {s : Stmt} :
      (∃ E, Γ x = some E ∧ E.mode ≠ .rootb) → x ∉ F → StmtT P (ξ.under x) Γ F s Δ → EndOK Δ x →
      StmtT P ξ Γ F (.scope x s) (exitScope x Δ)
  | rbind {Γ Δ : Ctx} {F : List Var} {p : Var} {s : Stmt} {E : Entry} :
      -- (AGORA-937, route U: a lent `Vec`'s held view may be anchored by a
      -- root changed only inside its elements, none of the body's killable
      -- names, `AnchoredS`)
      Γ p = some E → E.mode = .rootb → E.live = true → AnchoredS Γ E F (p :: s.killVars) → p ∉ F →
      StmtT P .none Γ F s Δ →
      -- what the borrowed binding may change by name is not lent, but stays
      -- bound for its scope: it is the caller's
      (∀ d ∈ E.vdeps, d.kind.bound ≠ .none → d.root ≠ p ∧ ∃ Er, Δ d.root = some Er ∧ Er.mode.isRoot = true) →
      StmtT P ξ Γ F (.rbind p s) (exitRoot p (E.path ++ E.held) Δ)
  | frozen {Γ Δ : Ctx} {F z z' io : List Var} {s : Stmt} :
      -- `z` bounds what is lent: the typing lends a part of it; AGORA-1100:
      -- the call's `inout` arguments `io` end owning and live (`A2.FnOK`),
      -- so the store fact a caller's frame needs of them is read off the
      -- frozen node's own typing
      StmtT P .none Γ (F ++ z') s Δ → (∀ v ∈ z', v ∈ z) →
      (∀ v ∈ io, ∃ E, Δ v = some E ∧ E.mode.ownSlot = true ∧ E.live = true) →
      -- and none of them is lent (`CallT`: an argument moved or changed is
      -- not frozen), so no frozen node inside a `recover` frame, whose body
      -- lends every older slot, records one of the frame's caller's slots
      (∀ v ∈ io, v ∉ F) →
      StmtT P ξ Γ F (.frozen z io s) Δ
  | assign {Γ Γ1 : Ctx} {F : List Var} {x : Var} {r : Rhs} {Ex E : Entry} :
      Γ x = some Ex → x ∉ F →
      (Ex.mode = .own ∧ E.mode = .own ∨ Ex.mode = .inout .replace ∧ E.mode = .own ∨
        Ex.mode = .bor ∧ E.mode = .bor) →
      RhsT Γ F r E Γ1 → E.ty = Ex.ty → x ∉ roots E.vdeps → (Γ1 x).isSome → NoPin Γ x →
      DtorSafe Γ1 .replace false x →
      -- A2-drop.2: a binding `letd` made gains no view (nurlc #254; its rule,
      -- views of older bindings only, needs an age the calculus lacks)
      Ex.dbind = false →
      -- (Agora #632: a payload taken out of an enum of a destructor type, as `letd`'s)
      (htk : TakeOK P Γ r := by take_triv) →
      -- S2b (AGORA-1077): an owner moved out of `y` into `x` holds what was
      -- rooted at `y` in memory as rooted at `x` (`Rhs.bindE`, as `letv`'s);
      -- `x ∉ roots E.vdeps` is asked of the value as it was
      StmtT P ξ Γ F (.assign x r) (setE (kill .replace false x Γ1) x { r.bindE x E with mode := Ex.mode })
  /-- AGORA-1174 (item 3): a literal of moved owners assigned to an owned
      binding that holds nothing and that nothing depends on (a callee's
      result slot, `^ @ W { v 1 }`) keeps the owners' views as `letk` does:
      they are rooted at the binding (`keepCtx`). No live binding depends on
      it, and ending it is fine (`EndOK`, as `letk`'s end asks). -/
  | assignk {Γ : Ctx} {F : List Var} {x y z : Var} {Ex Ey Ez : Entry} {H : List Dep} {zs : List Var}
      {sw : Bool}
      (hx : Γ x = some Ex) (hxl : Ex.live = false) (hxm : Ex.mode = .own) (hxF : x ∉ F)
      (hxt : Ex.ty = Ty.kprod sw Ey.ty Ez.ty) (hxd : Ex.dtor = false) (hxb : Ex.dbind = false)
      (hxn : ∀ v E, Γ v = some E → E.live = true → x ∉ roots E.vdeps) (hxe : EndOK Γ x)
      (hy : Γ y = some Ey) (hys : MoveOK Γ F (y :: zs))
      (hz : Γ z = some Ez) (hzl : Ez.live = true) (hzk : KeepZ y z Ez H zs)
      (hH : KeepH Γ (y :: zs) (Ey.held ++ H)) (hsw : SwapOK sw zs Ey) :
      StmtT P ξ Γ F (.assign x (Rhs.kpair sw y z)) (keepCtx (y :: zs) x Γ Ey (Ty.kprod sw Ey.ty Ez.ty) H)
  /-- AGORA-1174 (item 3): an owner moved whole into an owned binding that
      holds nothing and that nothing depends on keeps the owner's views, as
      `assignk` keeps a literal's: they are rooted at the binding
      (`keepCtx`). A call that keeps a view of its `sink` argument moves its
      result slot so (`callIn`). -/
  | assignm {Γ : Ctx} {F : List Var} {x y : Var} {Ex Ey : Entry}
      (hx : Γ x = some Ex) (hxl : Ex.live = false) (hxm : Ex.mode = .own) (hxF : x ∉ F)
      (hxt : Ex.ty = Ey.ty) (hxd : Ex.dtor = false) (hxb : Ex.dbind = false)
      (hxn : ∀ v E, Γ v = some E → E.live = true → x ∉ roots E.vdeps) (hxe : EndOK Γ x)
      (hy : Γ y = some Ey) (hys : MoveOK Γ F [y]) (hH : KeepH Γ [y] Ey.held) :
      StmtT P ξ Γ F (.assign x (.var y)) (keepCtx [y] x Γ Ey Ey.ty [])
  | ite {Γ Δ : Ctx} {F : List Var} {c : Expr} {a b : Stmt} :
      a.src = true → b.src = true → ExprT Γ c → StmtT P ξ Γ F a Δ → StmtT P ξ Γ F b Δ →
      StmtT P ξ Γ F (.ite c a b) Δ
  | while {Γ : Ctx} {F : List Var} {c : Expr} {s : Stmt} :
      s.src = true → ExprT Γ c → StmtT P ξ Γ F s Γ → StmtT P ξ Γ F (.while c s) Γ
  | push {Γ Γ1 : Ctx} {F : List Var} {x y : Var} {Ex Ey Ex1 : Entry} {t : Ty} {D : List Dep} :
      Γ x = some Ex → Ex.live = true → Ex.ty = .vec t → canDo Ex.mode .realloc → x ∉ F →
      Γ y = some Ey → Ey.live = true → Ey.ty = t → y ≠ x →
      PushArg Γ F y Ey t D Γ1 → x ∉ roots D →
      Γ1 x = some Ex1 → Ex1.live = true → DtorSafe Γ1 .realloc t.holdsView x →
      -- A2-drop.2: a destructor binding gains no view: (Agora #782) what the
      -- value pushed into one holds, it records as viewing already (`letd`
      -- may record views of older bindings up front, `HeldUp`)
      (Ex1.dbind = true → ownHeld true t D ⊆ Ex1.held) →
      -- AGORA-1179: a reallocation moves the buffer, so the `Vec` holds no
      -- view of its own tree (`OwnFree`), as a move out of it asks
      (hof : OwnFree x Ex := by own_free) →
      -- S2b (AGORA-1077): an element moved out of `y` (of a type that owns
      -- memory) leaves the container holding what was rooted at `y` as
      -- rooted at `x` (`pushE`; a container `letd` made, as it was)
      StmtT P ξ Γ F (.push x y)
        (setE (kill .realloc t.holdsView x Γ1) x (pushE y x Ey { Ex1 with held := Ex1.held ++ ownHeld true t D, heldFresh := Ex1.heldFresh && !t.holdsView }))
  | free {Γ : Ctx} {F : List Var} {x : Var} {E : Entry} {t : Ty} :
      Γ x = some E → E.live = true → E.mode = .own → E.ty = .vec t → x ∉ F → EndOK Γ x →
      -- (A2-drop.3b: the elements it releases own no destructor value: a `Vec`
      -- of destructor values is drained at its binding's end, not freed)
      t.dtorFree = true →
      StmtT P ξ Γ F (.free x) (setE (kill .replace false x Γ) x { E with live := false, dtor := false })
  | sub {Γ Γ0 Δ0 Δ : Ctx} {F : List Var} {s : Stmt} :
      Weaker Γ Γ0 → StmtT P ξ Γ0 F s Δ0 → (Δ0 = Δ ∨ Weaker Δ0 Δ) → StmtT P ξ Γ F s Δ
  | panic {Γ Δ : Ctx} {F : List Var} :
      -- a panic never ends normally: what follows it may assume any context
      -- with the same bindings, modes and types, fixed entries as they were
      CtxWF Δ → NameWF Δ → (∀ v, (Γ v).isSome = (Δ v).isSome) →
      (∀ v E, Δ v = some E → ∃ E0, Γ v = some E0 ∧ E.mode = E0.mode ∧ E.ty = E0.ty ∧
        (E0.fixed → E = E0)) →
      -- A2-drop.2: ... and no binding `letd` made viewing more than it did,
      -- nor any no longer `letd`'s
      DKeep Γ Δ [] → DStay Γ Δ [] →
      -- Agora #909: ... and its fresh borrows reach only the frame's own
      -- blocks, if `Γ`'s do (a caller's frame, seen from a call, may not)
      (FreshOK Γ → FreshOK Δ) →
      -- AGORA-1159: ... and no binding of it depends in memory on itself,
      -- if none of `Γ`'s does (`NoSelfDep`)
      (NoSelfDep Γ → NoSelfDep Δ) →
      StmtT P ξ Γ F .panic Δ
  | letrec {Γ Γ1 Δ : Ctx} {F : List Var} {x : Var} {f : Nat} {s : Stmt} {E : Entry} {fn : Fn} :
      s.src = true → Γ x = none → x ∉ F → P[f]? = some fn → fn.params = [] → fn.resTy = .int →
      fn.resOwn = false → CallT P Γ F f [] E Γ1 → StmtT P (ξ.under x) (setE Γ1 x E) F s Δ →
      EndOK Δ x → StmtT P ξ Γ F (.letrec x f s) (exitScope x Δ)
  | unpair {Γ Δ : Ctx} {F : List Var} {y x z : Var} {s : Stmt} {E : Entry} {a b : Ty}
      -- (an `inout` struct that may be replaced is taken apart too: a field
      -- replaced in place is the struct taken apart and assigned again)
      (h1 : s.src = true) (h2 : Γ y = some E) (h3 : E.live = true) (h4 : canDo E.mode .replace)
      -- (Agora #616: a struct, or a destructor type whose destructor is the
      -- struct's glue: taking it apart is what its drop does)
      (h5 : E.ty = .prod a b ∨ ∃ f, E.ty = .dtor f (.prod a b) ∧ GlueOK P f (.prod a b)) (h6 : y ∉ F)
      (h7 : Γ x = none) (h8 : Γ z = none) (h9 : x ≠ z) (h10 : x ∉ F) (h11 : z ∉ F)
      -- S2b (AGORA-1077): each field, an owner moved out of `y`, holds what
      -- was rooted at `y` in memory as rooted at itself (`Rhs.bindE`)
      (h12 : StmtT P ((ξ.under x).under z) (setE (setE (setE (kill .replace false y Γ) y { E with live := false, dtor := false }) x
        ((Rhs.var y).bindE x (compE E a))) z ((Rhs.var y).bindE z (compE E b))) F s Δ)
      -- `y` is replaced, not ended: what borrows it by name, and a destructor
      -- that views it, are what replacing it ends
      (h13 : NoPin Γ y) (h14 : DtorSafe Γ .replace false y) (h15 : EndOK Δ z) (h16 : EndOK (exitScope z Δ) x)
      -- A2-drop.3a: a field of a destructor type goes to its `letd` first
      -- thing, whose scope runs the destructor where the field's binding ends
      (hdx : a.holdsDtor = true → x ∈ s.movedFirst ∧ x ∉ s.assigns := by dtor_head)
      (hdz : b.holdsDtor = true → z ∈ s.movedFirst ∧ z ∉ s.assigns := by dtor_head)
      -- AGORA-1179: `y` views no part of its own tree (a field viewing its
      -- sibling would be taken apart from what it views)
      (hof : OwnFree y E := by own_free) :
      StmtT P ξ Γ F (.unpair y x z s) (exitScope x (exitScope z Δ))
  | callc {Γ Γ1 Δ : Ctx} {F : List Var} {x c : Var} {j : Nat} {zs : List Var} {k : Stmt}
      {Ec E : Entry} {ms : List Nat} {q : Cross} {σ : Nat} {sig : Fn}
      (h1 : k.src = true) (h2 : Γ x = none) (h3 : x ∉ F) (h4 : Γ c = some Ec)
      -- (Agora #651: the receiver may be of a destructor type over the
      -- closure type; a well-formed such type is over a closure of the
      -- dropping class, `ok_undtor_fn`; the interface takes the receiver at
      -- the binding's type)
      (h5 : Ec.ty.undtor = .fn ms q)
      (h6 : ms[j]? = some σ) (h7 : P[σ]? = some sig) (h8 : sig.params.head? = some (.inp, Ec.ty))
      (h9 : ∀ o ∈ sig.outHolds, o.2.1 ≠ 0)
      (h10 : CallT P Γ F σ (c :: zs) E Γ1)
      -- no argument is a binding the package may change by name (it is
      -- handed to the code as an `inout` argument of its own)
      (h11 : ∀ z ∈ zs, ∀ d ∈ Ec.vdeps, d.kind.bound ≠ .none → d.root ≠ z)
      (h12 : StmtT P (ξ.under x) (setE Γ1 x (recvRes c Ec E)) F k Δ)
      (h13 : EndOK Δ x)
      -- (an interface that is code changing elements through a borrow is
      -- called by `CallT`'s `ThruFn` premise on `c :: zs`: views of regions
      -- only, or route U's `CallThruOK`; the code that runs is so only where
      -- its interface is, and its environment holds no views, `te.holdsView =
      -- false`, `Implements`; AGORA-395)
      -- (A2-drop.3a: as `letcall`'s)
      (hdk : sig.resOwn = true → sig.resTy.holdsDtor = true → x ∈ k.movedFirst ∧ x ∉ k.assigns :=
        by dtor_head)
      -- AGORA-1095: no argument beside the receiver holds a name that may
      -- replace its binding (the code is called with them, `letcall`'s rule)
      (hnr : NoRepl Γ zs := by no_repl) :
      StmtT P ξ Γ F (.callc x c j σ zs k) (exitScope x Δ)
  | catchR {Γ Δ : Ctx} {F : List Var} {x : Var} {m0 : Mem} {s : Stmt} :
      x ∉ F → StmtT P .none Γ (F ++ (List.range m0.nv).filter (· ≠ x)) s Δ →
      MInv (m0.set x ⟨false, some (.int 1)⟩) Δ →
      -- (AGORA-937 B2: at the frame's end the statement is `catchR x m0 skip`,
      -- whose one killable name is `x`: an anchor in `F`, or held of a root
      -- other than `x` that holds no views)
      (RootbAnchS Δ F [x]) →
      KeepOut Γ Δ s.spine → DStay Γ Δ s.spine →
      StmtT P ξ Γ F (.catchR x m0 s) Δ
  /-- A2-drop: a binding that runs a destructor at its end: of a destructor
      type (armed when the type holds views, A2-drop.2), or of a `Vec` of
      destructor values, drained there (A2-drop.3b). -/
  | letd {Γ Γ1 Δ : Ctx} {F : List Var} {x : Var} {f : Nat} {r : Rhs} {s : Stmt} {E : Entry}
      {t : Ty} {H : List Dep} {τ : Ty} :
      s.src = true → Γ x = none → x ∉ F → RhsT Γ F r E Γ1 → E.mode = .own →
      -- A2-drop.3a: the binding is of the destructor type `Ty.dtor f t`, of a
      -- struct or an enum `t`: the value is a `t` made here, or a value of that
      -- destructor type moved in (whose old binding's scope then runs nothing),
      -- or (Agora #616, `LetdFn`) of the type of a struct's glue with an impl,
      -- rebound under its fields' glue with the impl's call next.
      -- A2-drop.3b: or it is a `Vec` of such values, drained at its end (Agora
      -- #782: whose elements may hold views, of roots bound before it: armed,
      -- `Ty.dtorViews`, it may record them up front, `HeldUp`, and takes no
      -- element that views more, `StmtT.push`)
      LetdTy f t E.ty τ → t.isStruct = true →
      t.hasFn = false → LetdFn P f t E.ty x s ∧ TakeOK P Γ r →
      -- A2-drop.2: the binding, armed, views what the value does, or more
      HeldUp Γ1 E H → StmtT P (ξ.underD x) (setE Γ1 x (Entry.arm { E with ty := τ, held := H })) F s Δ →
      EndOK Δ x →
      -- A2-drop.3a: and is given no other value in its scope (`Stmt.assigns`):
      -- the old value's drop would run no destructor
      (hna : x ∉ s.assigns := by simp [Stmt.assigns]) →
      StmtT P ξ Γ F (.letd x f r s) (exitScope x Δ)
  /-- AGORA-1174: `letd x f (pair y z) s`, a struct of a destructor type
      built of the owners `y :: zs` moved in (and `z` copied, if it is not
      one of them), keeps their views as `letk` does: they are rooted at
      `x` (`keepCtx`) instead of ended. The binding is `letd`'s, of the
      destructor type over the literal's, and given no other value in its
      scope. -/
  | letdk {Γ Δ : Ctx} {F : List Var} {x y z : Var} {f : Nat} {s : Stmt} {Ey Ez : Entry} {H : List Dep}
      {zs : List Var} {Hz : List Dep} {sw : Bool}
      (hs : s.src = true) (hx : Γ x = none) (hxF : x ∉ F)
      (hy : Γ y = some Ey) (hys : MoveOKd Γ F (y :: zs))
      (hz : Γ z = some Ez) (hzl : Ez.live = true) (hzk : KeepZ y z Ez Hz zs)
      (hH : KeepH Γ (y :: zs) (Ey.held ++ H)) (hsw : SwapOK sw zs Ey)
      (hfn : (Ty.kprod sw Ey.ty Ez.ty).hasFn = false)
      -- (what the literal is recorded as holding: what its fields hold, and
      -- perhaps more memory, of roots bound before it; armed if its type
      -- holds views, `keepE`)
      (hup : KeepUp Hz H)
      (hdf : LetdFn P f (Ty.kprod sw Ey.ty Ez.ty) (Ty.kprod sw Ey.ty Ez.ty) x s)
      (hb : StmtT P (ξ.underD x) (keepCtx (y :: zs) x Γ Ey (.dtor f (Ty.kprod sw Ey.ty Ez.ty)) H) F s Δ)
      (he : EndOK Δ x) (hna : x ∉ s.assigns := by simp [Stmt.assigns]) :
      StmtT P ξ Γ F (.letd x f (Rhs.kpair sw y z) s) (exitScope x Δ)
  /-- A3.2: `locked_update a f`: the lock `a` (a live lock share) shares is
      taken, and its payload, a `t`, is checked out to `x` for the body:
      owned (an integer is a plain integer binding), holding nothing (the
      payload views nothing). `x`'s scope ends as a `letv`'s does; its value
      goes back into the block (`scopeL`).  The runtime runs the update in
      place, in the lock's own memory, so two more premises keep the model
      faithful to it: the body leaves `a`'s slot alone (it does not name
      `a`, and `a` is an owner or a borrowed parameter, whose share outlives
      the body; no closure changes a lock share by name, `NamesFree`), so the
      lock outlives the body; and `x` holds a `t` again at its end (it may
      be replaced, not left moved out), so it is what goes back.  A3.5: the
      same rule is a library's in-place change of its state (`withCell`), on
      a cell share a root holds (`Entry.lockOf`): an owner, or (A3.5's third
      cut) a borrowed parameter, a library's `in` handle.
      Agora #755 (`Locked D`): the payload may be a destructor value
      (`Ty.lkPay`).  Then `x` owns a destructor value no `letd` made, so, as
      `letd`'s `hna`, it is given no other value in the body (`hna`: the old
      value's drop, `DropSlot`, would run no destructor); it is not left
      moved out at the end (above), and on a panic in the body the scope's
      unwinding gives it back (`Step.scopeLP`, `Release.put`), as nurlc's
      `locked_update` leaves the value in the lock's memory; or (Agora #803),
      when it fails the give-back's crossing check, the frame becomes its
      destructor frame (`Step.scopeLPD`). -/
  | withLock {Γ Δ : Ctx} {F : List Var} {a x : Var} {s : Stmt} {Ea : Entry} {t : Ty} :
      s.src = true → Γ x = none → x ∉ F → Γ a = some Ea → Ea.live = true → Ea.lockOf t →
      StmtT P .none (setE Γ x (lockE t)) F s Δ → EndOK Δ x →
      Ea.mode.isRoot = true → a ∉ s.vars → (∃ E, Δ x = some E ∧ E.live = true) →
      (hna : t.holdsDtor = true → x ∉ s.assigns := by lock_na) →
      StmtT P ξ Γ F (.withLock a x s) (exitScope x Δ)
  /-- A3.2: run time: `x`'s lock scope, typed as a `scope`.  `x` is bound
      as `withLock` binds it (`lockE`): an owner, or, for an integer payload,
      a plain integer binding; and (Agora #825, for every payload type) it is
      live where the body ends, as `withLock` asks.  So its check-out's end
      gives a `t` back (`A3.LockDtorWitness.scopeL_end_owns`; Agora #805 had
      this for a payload that holds a destructor value only).  Agora #803:
      the body keeps the bindings outside it (`KeepOut`) and ends in a
      well-formed context, as a destructor frame's does (`StmtT.scopeD`): a
      destructor payload that fails the give-back's check turns the frame
      into one (`Step.scopeLPD`), whose panic is typed to the body's end. -/
  | scopeL {Γ Δ : Ctx} {F : List Var} {k : Nat} {t : Ty} {x : Var} {s : Stmt} :
      (∃ E, Γ x = some E ∧ E.mode ≠ .rootb ∧ E.ty = t ∧ (t ≠ .int → E.mode = .own) ∧
        ∃ E', Δ x = some E' ∧ E'.live = true) →
      x ∉ F → StmtT P .none Γ F s Δ → EndOK Δ x →
      KeepOut Γ Δ s.spine → CtxWF Δ → NameWF Δ → FreshOK Δ →
      -- AGORA-1159: (what its unwind's panic is typed to holds no
      -- dependency rooted at its own binding, `NoSelfDep`)
      NoSelfDep Δ →
      StmtT P ξ Γ F (.scopeL k t x s) (exitScope x Δ)
  /-- A2-elem (Agora #391): `y`'s value moves into `x` at index `i`: a push
      whose element then moves to index `i`.  The invariant does not see the
      order of an owner's elements (`MInv.perm`), so it is typed as the push
      `vec_push x y` is.  It is the give-back of an element handed over
      (`withElem`). -/
  | insert {Γ Δ : Ctx} {F : List Var} {x y : Var} {i : Expr} :
      ExprT Γ i → x ∉ F → StmtT P .none Γ F (.push x y) Δ →
      -- (AGORA-374: what the push leaves depends on `x` inside no element by
      -- index, `NoIdx`: moving the pushed element to index `i` moves every
      -- element after it up one, and the push's `.realloc` ends such a
      -- dependency, which a weakening could not bring back)
      NoIdx Δ x → StmtT P ξ Γ F (.insert x i y) Δ
  /-- A2-elem (Agora #391): element `i` of `v` handed over, as a call hands
      an element to a parameter it changes (`( f ( vec_at v i ) )`, read as
      `withElem v i x (call f x)`).  Element `i` moves out to `x`, which
      takes it as `vec_pop v` hands it over (`popE`: owned, holding what `v`
      holds); the body runs in `x`'s scope; then `x`'s value goes back in at
      index `i`, typed as `vec_push v x`, so `v` holds what was stored into
      the element (`ownHeld`).  The runtime passes a pointer to the element
      in place; the premises keep the model faithful to it:
      * `v` is an owner, not lent out (`RhsT.pop`), and what depends on it
        ends first (`kill .replace false v`): a borrow of `v`, its buffer or
        an element could read the element the body changes through `x`, and
        a closure that holds `v` by name could reach it; so no borrowed
        parameter may change it by name (`NoPin`), no destructor views it
        (`DtorSafe`), and `v` itself stays live (it depends on itself in no
        way).  (An `inout` parameter is no such root: its caller's frame may
        hold its argument by name, which `kill .replace` would end too.);
      * the body does not name `v` (`v ∉ s.vars`), so nothing in it reaches
        `v`, and the element goes back where it was;
      * `x` holds a `t` at the body's end (the push's premises), and
        wherever an exit leaves the body (AGORA-1058: nurlc's `break` out of
        a loop over `v` leaves the element in its slot; `Exits.give`). -/
  | withElem {Γ Γ1 Δ1 Δ : Ctx} {F : List Var} {v x : Var} {i : Expr} {s : Stmt} {Ev E : Entry} :
      s.src = true → Γ x = none → x ∉ F → Γ v = some Ev → Ev.mode = .own → ExprT Γ i →
      NoPin Γ v → DtorSafe Γ .replace false v →
      RhsT (kill .replace false v Γ) F (.pop v) E Γ1 →
      -- (AGORA-1058: an exit that leaves the body gives the element back
      -- first, then ends `x`'s scope: `Exits.give`, `Exits.under`)
      StmtT P ((ξ.under x).give F v x) (setE Γ1 x E) F s Δ1 →
      StmtT P .none Δ1 F (.push v x) Δ →
      -- (AGORA-374: the give-back is an `insert`, which asks it, `NoIdx`)
      NoIdx Δ v → EndOK Δ x → v ∉ s.vars →
      -- (A2-drop.3b: the element checked out owns no destructor value: its
      -- binding is no `letd`'s)
      E.ty.dtorFree = true →
      StmtT P ξ Γ F (.withElem v i x s) (exitScope x Δ)
  /-- A2-envhand: a call through the package `c` of a method whose interface
      `σ` takes the receiver `inout` (at the bound `b`, and nothing else): the
      environment is handed over to the code (`Step.callcE`), which may change
      it as `σ` says (`Implements`).  It is typed as a call of the interface
      with `c` its `inout` argument, after what depends on `c` has ended, and
      with it ended again after (the environment moves out of `c` and back,
      as `withElem` takes an element: `kill .replace`).  The runtime passes
      the code a pointer to the environment in place; the premises keep the
      model faithful to it: `c` is an owner that may be replaced (`canDo`: an
      owner, or an `inout` parameter of that bound — never a borrow, so never
      what an `Arc` or a read guard lends), not lent out (`CallT`), changed by
      name by no borrowed parameter (`NoPin`) and viewed by no destructor
      (`DtorSafe`).  The receiver's class is at least `send`: a closure whose
      code changes its environment is not Sync, so no `Arc` holds one
      (`RhsT.arcNew`), and the one thread that owns it calls it.  First cut:
      the interface takes only the receiver, and its result borrows and holds
      nothing of it.
      Agora #609, the second case (`h10`): the interface takes the receiver
      OWNED, and the environment is handed over for good (`Step.callcD`): a
      consuming call, on an owned, live closure of the dropping class
      (`q.drops`; so of no class a share or a thread takes, which keeps
      `callcE_not_sync`) that holds nothing (`Ec.vdeps = []`).  It is what a
      closure's glue runs on its parameter (`ClosureGlueOK`), and any owner of
      such a closure may: the binding is moved out after (`CallT`'s `sink`
      argument), so its frame runs nothing.  The method returns no owned value
      (a choice of this cut, not a need of the proof). -/
  | callcE {Γ Γ1 Δ : Ctx} {F : List Var} {x c : Var} {j : Nat} {zs : List Var} {k : Stmt}
      {Ec E : Entry} {ms : List Nat} {q : Cross} {σ : Nat} {sig : Fn} {b : Eff}
      (h1 : k.src = true) (h2 : Γ x = none) (h3 : x ∉ F) (h4 : Γ c = some Ec)
      (h5 : Ec.ty.undtor = .fn ms q)
      (h6 : canDo Ec.mode .replace) (h7 : Cross.send.Le q ∨ q.drops = true) (h8 : ms[j]? = some σ)
      (h9 : P[σ]? = some sig)
      -- the interface takes the receiver `inout` (A2-envhand: the environment
      -- is handed over, and back), or (Agora #609) OWNED: the drop method of a
      -- closure whose environment holds destructor values, called on a closure
      -- that holds nothing the code cannot see (its glue's own parameter); the
      -- environment goes to the code for good
      -- (AGORA-927: the `inout` interface may take parameters beside the
      -- receiver, `zs`, each of whose dependencies is a binding's, an integer's
      -- too: the run-time form passes them beside the fresh binding the
      -- environment is handed to, which none of them may name. An integer
      -- argument with stale dependencies is not typed through `callcE`; no
      -- nurlc program produces one. The owned interface takes none)
      (h10 : (∃ ps, sig.params = (.inout b, .fn ms q) :: ps ∧ Ec.ty = .fn ms q ∧ Cross.send.Le q ∧
          ∀ z ∈ zs, ∀ d ∈ (argE Γ z).vdeps, (Γ d.root).isSome) ∨
        (sig.params = [(.sink, Ec.ty)] ∧ zs = [] ∧ Ec.vdeps = [] ∧ Ec.mode = .own ∧ Ec.live = true ∧
          q.drops = true ∧ sig.resOwn = false))
      (h11 : sig.lends = []) (h12 : sig.rholds = [])
      (h13 : sig.outHolds = []) (h14 : NoPin Γ c) (h15 : DtorSafe Γ .replace false c)
      (h16 : CallT P (kill .replace false c Γ) F σ (c :: zs) E Γ1)
      (h17 : StmtT P (ξ.under x) (kill .replace false c (setE Γ1 x E)) F k Δ)
      (h18 : EndOK Δ x) (h19 : ¬ ThruFn P σ)
      -- (A2-drop.3a: as `letcall`'s)
      (hdk : sig.resOwn = true → sig.resTy.holdsDtor = true → x ∈ k.movedFirst ∧ x ∉ k.assigns :=
        by dtor_head)
      -- AGORA-1095: a closure handed its own environment replaces no binding
      -- by name, nor do the arguments beside it (a cut: `callc`'s proof covers
      -- the receiver's own replaced captures)
      (hnr : NoRepl (kill .replace false c Γ) (c :: zs) := by no_repl)
      -- AGORA-1179: the environment moves out of `c` and back, so `c` holds
      -- no view of its own tree (`OwnFree`, as every move's)
      (hofc : OwnFree c Ec := by own_free) :
      StmtT P ξ Γ F (.callcE x c j zs k) (exitScope x Δ)
  | scopeD {Γ Δ : Ctx} {F : List Var} {x : Var} {f : Nat} {s : Stmt} :
      -- (A2-drop.3a: of the destructor type `Ty.dtor f t`, whose destructor `f` is)
      -- (A2-drop.3b: or a `Vec` of such values; Agora #782: whose elements may
      -- hold views, the binding then `letd`'s and armed with them)
      (∃ E t, Γ x = some E ∧ E.mode = .own ∧ ScopeDTy f t E.ty ∧ E.ty.hasFn = false ∧
        DropFnOK P f t ∧ t.isStruct = true) → x ∉ F →
      StmtT P (ξ.underD x) Γ F s Δ → EndOK Δ x →
      KeepOut Γ Δ s.spine → CtxWF Δ → NameWF Δ →
      -- A2-drop.2: the binding is `letd`'s when its type holds views (its
      -- destructor reads them)
      (∀ E, Δ x = some E → E.ty.holdsView = true → E.dbind = true) →
      -- Agora #633: ... and views nothing of its own (a panic's unwind moves
      -- it into its glue, a `sink` argument)
      DSelf Γ x → FreshOK Δ → NoSelfDep Δ →
      StmtT P ξ Γ F (.scopeD x f s) (exitScope x Δ)
  /-- Agora #295: a change of a `Vec`'s elements through a borrow `x` (a
      push, a truncation or an element set), of an element type that holds
      no views. The change lands in the tree of one of the roots `x` reaches
      in memory, which the typing cannot tell apart: each of them undergoes
      `Edit.effAt` of its dependency (`.drop`, or `.realloc` for a push
      through a copy of a same-typed root's handle), and must allow it, not
      be lent out, not be what is stored, and end no view a destructor will
      read (`killThru`). `x` itself stays live: its node is changed in
      place. A number written over a number (`Edit.numSet`, AGORA-2105)
      asks the same and ends nothing. -/
  | editB {Γ Γ1 : Ctx} {F : List Var} {x : Var} {op : Edit} {Ex Ex1 : Entry} {t : Ty}
      {D : List Dep} {b : Bool} :
      Γ x = some Ex → Ex.mode = .bor → Ex.live = true → Ex.ty = .vec t → t.holdsView = false →
      x ∉ F → EditArg Γ F op t D Γ1 → (∀ y, op.stored = some y → y ≠ x) →
      Γ1 x = some Ex1 → Ex1.live = true →
      -- (AGORA-937, item 3: its path may reach no root in memory, when the
      -- call places a change through a region that stands for nothing)
      ThruOKR Γ1 F op Ex.ty Ex1.path →
      -- (A2-drop.3b: a change that drops elements drops no destructor value)
      (op.drops = true → t.dtorFree = true) →
      -- Agora #909: an `edit false` is one through a fresh borrow, and does
      -- not count as through-changing (`Stmt.hasThru`). It reaches only
      -- blocks of the frame's own bindings: an owner's, or an `inout`
      -- parameter's, which the call already treats as changed. It never
      -- reaches memory an argument views.
      (hbf : b = false → Ex.fresh = true := by intro h; cases h) →
      StmtT P ξ Γ F (.edit b x op) (setE (killThru op Ex.ty Ex1.path Γ1) x Ex1)
  /-- Agora #295: the same change through a borrow `x`, of an element type
      that holds views (and no closure): a push or an element set may store
      a view, valid through what the stored value depends on in memory
      (`memDeps D`, as `PushArg` takes it). The value lands in the tree of
      one of the memory roots of `x`'s path, which the typing cannot tell
      apart, so each of them holds that too, if its type holds views, as
      the owner of a `push` does (`holdThru`), and so does `x`, whose node
      holds the value. Each root ends what its effect ends, with views
      among its elements if its type holds views (`killThruV`: also the
      borrows of its whole handle, which do not hold what was stored), and
      must allow it as for `editB` (`ThruOK`), end no view a destructor
      will read by it, not be made by `letd` (a destructor binding gains no
      view), and not be a root of what is stored, nor (AGORA-1158) of what
      `x` holds in memory (`ThruV`): a view in the node through a share of
      the root would no longer land in a block the root reaches. -/
  | editBV {Γ Γ1 : Ctx} {F : List Var} {x : Var} {op : Edit} {Ex Ex1 : Entry} {t : Ty}
      {D : List Dep} {b : Bool} :
      Γ x = some Ex → Ex.mode = .bor → Ex.live = true → Ex.ty = .vec t → t.holdsView = true →
      -- AGORA-901: what the stored value captures by name, the borrow and
      -- every owner it may land in (one whose type holds views) hold already
      (t.hasFn = false ∨ ∀ d ∈ D, d.kind.isName = true →
        d ∈ Ex1.held ∧ ∀ r ∈ roots (memDeps Ex1.path), (argE Γ1 r).ty.holdsView = true →
          d ∈ (argE Γ1 r).held) →
      x ∉ F → EditArg Γ F op t D Γ1 → (∀ y, op.stored = some y → y ≠ x) →
      Γ1 x = some Ex1 → Ex1.live = true → memDeps Ex1.path ≠ [] →
      ThruOK Γ1 F op Ex.ty Ex1.path → ThruV Γ1 op Ex.ty Ex1.path (memDeps D ++ memDeps Ex1.held) →
      (op.drops = true → t.dtorFree = true) →
      -- Agora #916: an `edit false` is one through a fresh borrow, as for
      -- `editB`, of a value the frame's own in path and in what it holds
      -- (`FreshSrc`, `HeldSrc`): what it stores holds no memory an argument
      -- views, so the call need not treat it as a change of the caller's.
      (hbf : b = false → Ex.fresh = true := by intro h; cases h) →
      -- (Agora #909's own example: a borrow that is not held-fresh may store
      -- anything, a view of a borrowed parameter too: the call lifts every
      -- holder that is not held-fresh with all its arguments hold)
      (hbs : b = false → Ex.heldFresh = false ∨ ∀ y, op.stored = some y → FreshSrc Γ y ∧ HeldSrc Γ y := by
        intro h; cases h) →
      StmtT P ξ Γ F (.edit b x op)
        (setE (holdThru (memDeps D) Ex1.path (killThruV op Ex.ty Ex1.path Γ1)) x
          { Ex1 with held := Ex1.held ++ memDeps D })
  /-- AGORA-889: an element moved out through a borrow `x` (`: y ( vec_remove
      x i )`, a `vec_pop` its last index), of an element type that holds no
      views.  The element leaves the tree of one of the roots `x` reaches in
      memory, which the typing cannot tell apart: each of them undergoes the
      effect of a truncation there (`.drop`: the borrows of its elements end;
      `killThru`), and must allow it, not be lent out and end no view a
      destructor will read (`ThruOK`), as `editB`'s truncation asks.  `x`
      stays live: its node is changed in place.  The element moves out to
      `y`, which owns it as a field taken out of a struct is owned (`compE`:
      an element of a type that holds no views captures nothing by name, so
      it holds nothing), and the body runs in `y`'s scope, as `letv`'s does.  What moves out
      may own a destructor value (AGORA-900): `y` then hands it to its
      `letd` first thing, whose frame runs the destructor. -/
  | takeB {Γ Δ : Ctx} {F : List Var} {x y : Var} {i : Expr} {s : Stmt} {Ex : Entry} {t : Ty} :
      s.src = true → Γ y = none → y ∉ F →
      Γ x = some Ex → Ex.mode = .bor → Ex.live = true → Ex.ty = .vec t → t.holdsView = false →
      x ∉ F → ExprT Γ i → ThruOKR Γ F (.trunc i) Ex.ty Ex.path →
      -- (AGORA-900: what moves out may own a destructor value: then `y`
      -- hands it to its `letd` first thing, and is assigned nothing, as a
      -- call's owned result does, A2-drop.3a)
      (t.holdsDtor = true → y ∈ s.movedFirst ∧ y ∉ s.assigns) →
      StmtT P (ξ.under y) (setE (setE (killThru (.trunc i) Ex.ty Ex.path Γ) x Ex) y (compE Ex t)) F s Δ →
      EndOK Δ y →
      StmtT P ξ Γ F (.takeB x i y s) (exitScope y Δ)
  /-- AGORA-897: the same move-out through a borrow `x`, of an element type
      that holds views (AGORA-898: closures among them too): `: [s y
      ( vec_pop x )` where `x` borrows a `Vec` of slices.  The owner's change is `editBV`'s
      truncation (`ThruOK`, and `ThruV` with nothing stored but what `x`
      holds in memory, AGORA-1158: the element's views through a share of
      the owner would no longer land in a block it reaches): each memory
      root `x` reaches ends what a truncation there ends, with the views
      among its elements if its type holds views (`killThruV`), and `x`
      stays live.  The element moves out to `y`, which owns it and holds
      what `x` holds (`compE`: an element's views are valid through what its
      `Vec`'s borrow holds, `HrefAt`), or borrows it through that if it is a
      slice itself, and what it captures by name it holds.  A destructor
      value that moves out goes to its `letd` first thing, as for `takeB`.
      AGORA-1179: the roots it goes through hold nothing more, but lose
      their held-fresh bit as `editBV`'s do (`holdThru []`, `Entry.hold`). -/
  | takeBV {Γ Δ : Ctx} {F : List Var} {x y : Var} {i : Expr} {s : Stmt} {Ex : Entry} {t : Ty} :
      s.src = true → Γ y = none → y ∉ F →
      Γ x = some Ex → Ex.mode = .bor → Ex.live = true → Ex.ty = .vec t → t.holdsView = true →
      x ∉ F → ExprT Γ i → memDeps Ex.path ≠ [] →
      ThruOK Γ F (.trunc i) Ex.ty Ex.path → ThruV Γ (.trunc i) Ex.ty Ex.path (memDeps Ex.held) →
      (t.holdsDtor = true → y ∈ s.movedFirst ∧ y ∉ s.assigns) →
      StmtT P (ξ.under y) (setE (setE (holdThru [] Ex.path (killThruV (.trunc i) Ex.ty Ex.path Γ)) x Ex) y (compE Ex t)) F s Δ →
      EndOK Δ y →
      StmtT P ξ Γ F (.takeB x i y s) (exitScope y Δ)
  /-- AGORA-1058: run time: the frame of an element handed over (`withElem`,
      inside `x`'s scope).  Its end gives `x`'s value back into `v`, typed
      as the push `vec_push v x` (`insert`), and so does every exit that
      leaves its body (`Exits.give`; `ExitAt.give` leaves the frame). -/
  | give {Γ Δ1 Δ : Ctx} {F : List Var} {v x : Var} {n : Nat} {s : Stmt} :
      v ∉ F → StmtT P (ξ.give F v x) Γ F s Δ1 → StmtT P .none Δ1 F (.push v x) Δ → NoIdx Δ v →
      StmtT P ξ Γ F (.give v n x s) Δ
  /-- Agora #871: an exit (`break`, `continue`, an early `^`) ends its path
      as a panic does — what follows it may assume any context with the
      same bindings, modes and types (the panic rule's premises) — and it
      is taken only where its target allows it (`Exits.up`): every scope it
      leaves may end there, and the block it leaves to is reached. -/
  | exit {Γ Δ : Ctx} {F : List Var} {n : Nat} :
      ξ.up n Γ →
      CtxWF Δ → NameWF Δ → (∀ v, (Γ v).isSome = (Δ v).isSome) →
      (∀ v E, Δ v = some E → ∃ E0, Γ v = some E0 ∧ E.mode = E0.mode ∧ E.ty = E0.ty ∧
        (E0.fixed → E = E0)) →
      DKeep Γ Δ [] → DStay Γ Δ [] →
      -- Agora #909: ... and its fresh borrows reach only the frame's own
      -- blocks, if `Γ`'s do (a caller's frame, seen from a call, may not)
      (FreshOK Γ → FreshOK Δ) → (NoSelfDep Γ → NoSelfDep Δ) →
      StmtT P ξ Γ F (.exit n) Δ
  /-- Agora #871: a block ends where its body does, or where an `exit 0` of
      it is taken (`Exits.blk`: from a context weaker than its end's). -/
  | block {Γ Δ : Ctx} {F : List Var} {s : Stmt} :
      StmtT P (ξ.blk Δ) Γ F s Δ → StmtT P ξ Γ F (.block s) Δ
  /-- Agora #871: `while T`: the body keeps the loop's context (an
      invariant, as `while`'s), and the loop never ends normally: what
      follows it may assume any context, as after a panic (it is left by
      an exit, to a block around it, whose end the exit reaches). -/
  | loop {Γ Δ : Ctx} {F : List Var} {s : Stmt} :
      s.src = true → StmtT P ξ Γ F s Γ →
      CtxWF Δ → NameWF Δ → (∀ v, (Γ v).isSome = (Δ v).isSome) →
      (∀ v E, Δ v = some E → ∃ E0, Γ v = some E0 ∧ E.mode = E0.mode ∧ E.ty = E0.ty ∧
        (E0.fixed → E = E0)) →
      DKeep Γ Δ [] → DStay Γ Δ [] →
      -- Agora #909: ... and its fresh borrows reach only the frame's own
      -- blocks, if `Γ`'s do (a caller's frame, seen from a call, may not)
      (FreshOK Γ → FreshOK Δ) → (NoSelfDep Γ → NoSelfDep Δ) →
      StmtT P ξ Γ F (.loop s) Δ

/-- A2-drop.3a: a function's parameters and result of a type that holds a
    destructor value (`Ty.holdsDtor`).  A `sink` one goes to its `letd`
    first thing, whose scope runs the destructor where the parameter's
    ends; neither it nor an `inout` one (its caller's value) is given
    another value (`Stmt.assigns`), whose drop would run none; and an owned
    result is set at most once on any path (`Stmt.asgMax`), so no earlier
    result is dropped.   A2-drop (Agora #611): an owned result of
    such a type is of a destructor type itself, or a `Vec` of such values,
    or (Agora #607) of such `Vec`s at any depth, with no views and no closure: the call's result frame (`resFrame`) runs
    its destructor, or drains it, on a panic in the callee. -/
def DtorParamsOK (P : Prog) (fn : Fn) : Prop :=
  (∀ i (h : i < fn.params.length), fn.params[i].1 = .sink → fn.params[i].2.holdsDtor = true →
    -- (Agora #632: or the function is an enum's glue, which matches on it)
    -- (Agora #609: or a closure's, which hands it to its drop method)
    (i ∈ fn.body.movedFirst ∨ ∃ f u, P[f]? = some fn ∧ (EnumGlueOK P f u ∨ ClosureGlueOK P f u)) ∧
      i ∉ fn.body.assigns) ∧
  (∀ i (h : i < fn.params.length) b, fn.params[i].1 = .inout b → fn.params[i].2.holdsDtor = true →
    i ∉ fn.body.assigns) ∧
  (fn.resOwn = true → fn.resTy.holdsDtor = true → fn.body.asgMax fn.params.length ≤ 1 ∧
    -- (the result's frame runs its destructor on a panic in the callee,
    -- `resFrame`: the result is of a destructor type itself, a struct holding
    -- one being one with its glue, or a `Vec` of such values, which the frame
    -- drains; it holds no views and no closure, so the frame is never armed)
    -- (Agora #607: or a `Vec` of such `Vec`s, at any depth)
    ∃ g t, ResDTy g t fn.resTy ∧ t.holdsView = false ∧
      t.hasFn = false ∧ DropFnOK P g t)

/-- AGORA-1174: a kept parameter `j` is a `sink` one of a `Vec` type whose
    buffer the result holds whole, at its top, on every return: the body,
    typed once more beside a ghost view of `j` (`sigCtxK`), ends as `FnOK`
    asks and leaves the ghost as it was, but viewing the result slot. -/
def KeepOK (P : Prog) (fn : Fn) (j : Nat) : Prop :=
  ∃ (hj : j < fn.params.length) (u : Ty), fn.params[j] = (.sink, .vec u) ∧
  ∃ Δ, StmtT P .none (sigCtxK fn j u) [] fn.body Δ ∧
    (∀ v E, Δ v = some E → E.dtor = false ∧ E.dbind = false) ∧
    (∃ Er, Δ fn.params.length = some Er ∧ Er.live = true ∧ Er.ty = fn.resTy ∧
      Er.mode = resMode fn ∧
      (∀ d ∈ Er.path, isResRegion fn d.root ∨ (d.root, d.kind) ∈ fn.lends) ∧
      (∀ d ∈ Er.held, isResRegion fn d.root ∨ (d.root, d.kind) ∈ fn.rholds) ∧
      (fn.resOwn = true → fn.resTy.holdsView = false → Er.held = [])) ∧
    (∀ i (h : i < fn.params.length) b, fn.params[i].1 = .inout b →
      ∃ Ei, Δ i = some Ei ∧ Ei.live = true ∧ (∀ d ∈ Ei.held, isRegionIdx fn d.root ∨ (i, d.root, d.kind) ∈ fn.outHolds) ∧
        (fn.params[i].2.holdsView = false → Ei.held = [])) ∧
    Δ (keepIdx fn j) = some (ghostE u fn.params.length)

/-- A function that keeps no parameter asks nothing more. -/
theorem KeepOK.nil {P : Prog} {fn : Fn} (h : fn.keeps = []) : ∀ j ∈ fn.keeps, KeepOK P fn j := by
  rw [h]; intro j hj; cases hj

/-- AGORA-1528: a part parameter is, at the end, the borrow of its region it
    was at the start: the call stores it back to its argument (`backS`). -/
def PartEnd (fn : Fn) (Δ : Ctx) (p : Nat) : Prop :=
  Δ p = sigCtxT fn p

/-- A function is well-typed when its body is, from its own view of the
    parameters, and ends as its summary says: the result is set and borrows
    and holds only what `lends` and `rholds` name, every `inout` parameter
    is set again and holds only what `outHolds` names (an owned result or
    an `inout` parameter whose type holds no views holds nothing).
    AGORA-937 (turn-on 3): what the result or an `inout` parameter holds may
    also be views of a parameter's region (`isRegionIdx`): the call
    substitutes what the argument holds views of, which the caller's result
    and `inout` argument hold already (`heldOfArgs`). Turn-on 4: so may
    what the result borrows - a borrow of a value the region's views point
    into, or an integer result of a call whose argument held them - which
    the caller's result borrows already (`callRes`'s path, `heldOfArgs`). -/
def FnOK (P : Prog) (fn : Fn) : Prop :=
  fn.body.src = true ∧ fn.params.length < fn.nvars ∧ (∀ v ∈ fn.body.vars, v < fn.nvars) ∧
  fn.resTy.ok = true ∧ (∀ j ∈ fn.keeps, KeepOK P fn j) ∧ (fn.resOwn = true → fn.resTy.owning = true) ∧
  (∀ pt ∈ fn.params, pt.2.ok = true ∧
    (pt.1 = .sink → pt.2.owning = true) ∧ (∀ b, pt.1 = .inout b → pt.2.owning = true)) ∧
  (∀ jk ∈ fn.lends, lendable fn jk.1 ∧ jk.2.isName = false) ∧
  (∀ jk ∈ fn.rholds, lendable fn jk.1 ∧ jk.2.isName = false) ∧
  -- AGORA-1159: ... and an `inout` parameter holds no view of itself
  (∀ o ∈ fn.outHolds, lendable fn o.2.1 ∧ o.2.2.isName = false ∧ o.2.1 ≠ o.1) ∧
  (∀ jk ∈ fn.lends ++ fn.rholds, kindFits fn jk.1 jk.2) ∧ (∀ o ∈ fn.outHolds, kindFits fn o.2.1 o.2.2) ∧
  -- A2-drop.3a: parameters and a result of a type holding a destructor
  DtorParamsOK P fn ∧
  -- (AGORA-1316: the callee's view, its `thru` parameters' regions set up)
  ∃ Δ, StmtT P .none (sigCtxT fn) [] fn.body Δ ∧
    -- A2-drop.2: the body's own destructor bindings have ended, and no
    -- parameter or result runs a destructor
    (∀ v E, Δ v = some E → E.dtor = false ∧ E.dbind = false) ∧
    (∃ Er, Δ fn.params.length = some Er ∧ Er.live = true ∧ Er.ty = fn.resTy ∧
      Er.mode = resMode fn ∧
      (∀ d ∈ Er.path, isResRegion fn d.root ∨ (d.root, d.kind) ∈ fn.lends) ∧
      (∀ d ∈ Er.held, isResRegion fn d.root ∨ (d.root, d.kind) ∈ fn.rholds) ∧
      (fn.resOwn = true → fn.resTy.holdsView = false → Er.held = [])) ∧
    (∀ i (h : i < fn.params.length) b, fn.params[i].1 = .inout b →
      ∃ Ei, Δ i = some Ei ∧ Ei.live = true ∧ (∀ d ∈ Ei.held, isOutRegion fn d.root ∨ (i, d.root, d.kind) ∈ fn.outHolds) ∧
        (fn.params[i].2.holdsView = false → Ei.held = [])) ∧
    ∀ p ∈ fn.thruBk, PartEnd fn Δ p

/-- AGORA-937 (turn-on 3): `FnOK` as it was before regions were on, its end
    checks holding no region: only `fnOK_mono`'s premise, which lets a proof
    of `FnOK` be given in the old form. -/
def FnOK0 (P : Prog) (fn : Fn) : Prop :=
  fn.body.src = true ∧ fn.params.length < fn.nvars ∧ (∀ v ∈ fn.body.vars, v < fn.nvars) ∧
  fn.resTy.ok = true ∧ (∀ j ∈ fn.keeps, KeepOK P fn j) ∧ (fn.resOwn = true → fn.resTy.owning = true) ∧
  (∀ pt ∈ fn.params, pt.2.ok = true ∧
    (pt.1 = .sink → pt.2.owning = true) ∧ (∀ b, pt.1 = .inout b → pt.2.owning = true)) ∧
  (∀ jk ∈ fn.lends, lendable fn jk.1 ∧ jk.2.isName = false) ∧
  (∀ jk ∈ fn.rholds, lendable fn jk.1 ∧ jk.2.isName = false) ∧
  -- AGORA-1159: ... and an `inout` parameter holds no view of itself
  (∀ o ∈ fn.outHolds, lendable fn o.2.1 ∧ o.2.2.isName = false ∧ o.2.1 ≠ o.1) ∧
  (∀ jk ∈ fn.lends ++ fn.rholds, kindFits fn jk.1 jk.2) ∧ (∀ o ∈ fn.outHolds, kindFits fn o.2.1 o.2.2) ∧
  -- A2-drop.3a: parameters and a result of a type holding a destructor
  DtorParamsOK P fn ∧
  -- (AGORA-1316: the callee's view, its `thru` parameters' regions set up)
  ∃ Δ, StmtT P .none (sigCtxT fn) [] fn.body Δ ∧
    -- A2-drop.2: the body's own destructor bindings have ended, and no
    -- parameter or result runs a destructor
    (∀ v E, Δ v = some E → E.dtor = false ∧ E.dbind = false) ∧
    (∃ Er, Δ fn.params.length = some Er ∧ Er.live = true ∧ Er.ty = fn.resTy ∧
      Er.mode = resMode fn ∧
      (∀ d ∈ Er.path, (d.root, d.kind) ∈ fn.lends) ∧
      (∀ d ∈ Er.held, (d.root, d.kind) ∈ fn.rholds) ∧
      (fn.resOwn = true → fn.resTy.holdsView = false → Er.held = [])) ∧
    (∀ i (h : i < fn.params.length) b, fn.params[i].1 = .inout b →
      ∃ Ei, Δ i = some Ei ∧ Ei.live = true ∧ (∀ d ∈ Ei.held, (i, d.root, d.kind) ∈ fn.outHolds) ∧
        (fn.params[i].2.holdsView = false → Ei.held = []))


/-- AGORA-937 (turn-on 3): `FnOK`'s end checks only relax: a function that was
    well-typed is. -/
theorem fnOK_mono {P : Prog} {fn : Fn} (h : FnOK0 P fn) (hbk : fn.thruBk = [] := by first | rfl | simp [Fn.thruBk, Fn.thruOn]) :
    FnOK P fn := by
  obtain ⟨h1, h2, h3, h4, hk, h5, h6, h7, h8, h9, h10, h11, h12, Δ, hb, hΔ,
    ⟨Er, hEr, hl, ht, hm, hp, hh, h0⟩, hio⟩ := h
  refine ⟨h1, h2, h3, h4, hk, h5, h6, h7, h8, h9, h10, h11, h12, Δ, hb, hΔ,
    ⟨Er, hEr, hl, ht, hm, fun d hd => Or.inr (hp d hd), fun d hd => Or.inr (hh d hd), h0⟩,
    fun i hi b hb => ?_, by rw [hbk]; intro p hp; cases hp⟩
  obtain ⟨Ei, hEi, hEl, hEh, hE0⟩ := hio i hi b hb
  exact ⟨Ei, hEi, hEl, fun d hd => Or.inr (hEh d hd), hE0⟩

def ProgOK (P : Prog) : Prop := ∀ fn ∈ P, FnOK P fn

/-- S2b (AGORA-1077): **a call's result holds nothing rooted at an argument
    the call moves**: no argument's entry reaches a `sink` argument at all
    (`CallT`), and what the result holds views of by its summary (`rholds`)
    is of parameters lent, not moved (`FnOK`). So a `letcall` binding that
    re-rooted at `x` what its value held on a moved argument (as `letv`
    does, `Rhs.bindE`) would move nothing: `letcall` binds `callRes` as it
    is (`CallT.res_rootTo`). -/
theorem CallT.res_sink_free {P : Prog} {Γ : Ctx} {F : List Var} {f : Nat} {args : List Var} {E : Entry}
    {Γ' : Ctx} (hc : CallT P Γ F f args E Γ') {fn : Fn} (hf : P[f]? = some fn)
    (hrh : ∀ jk ∈ fn.rholds, lendable fn jk.1)
    {i : Nat} (hi : i < fn.params.length) (hs : fn.params[i].1 = .sink) :
    ∀ d ∈ E.held, d.root ≠ args.getD i 0 := by
  obtain ⟨fn', hf', hlen, hargs, _, _, rfl, _, _⟩ := hc
  rw [hf] at hf'; cases hf'
  obtain ⟨Ea, hEa, _, _, hmv, _⟩ := hargs i hi
  obtain ⟨_, _, hself, _, hj⟩ := hmv (by rw [hs]; rfl)
  -- no argument's entry has a root at the moved one
  have hno : ∀ j < fn.params.length, args.getD i 0 ∉ roots (argE Γ (args.getD j 0)).vdeps := by
    intro j hj'
    by_cases hji : j = i
    · subst hji; simp only [argE, hEa, Option.getD_some]; exact hself hs
    · exact (hj j hj' hji).2.2.1 hs
  have hmemA : ∀ a ∈ args, ∃ j < fn.params.length, args.getD j 0 = a := by
    intro a ha
    obtain ⟨j, hjl, rfl⟩ := List.mem_iff_getElem.mp ha
    exact ⟨j, hlen ▸ hjl, by simp [List.getD, hjl]⟩
  intro d hd
  have hd' : d ∈ fn.rholds.flatMap (argDeps Γ args) ++ heldOfArgs Γ args := by
    simp only [callRes] at hd; unfold ownHeld at hd; split at hd
    · cases hd
    · exact (List.mem_append.mp hd).elim (List.mem_append_left _) fun h => List.mem_append_right _ (heldOfRes_sub h)
  rcases List.mem_append.mp hd' with hd | hd
  · obtain ⟨jk, hjk, hd⟩ := List.mem_flatMap.mp hd
    obtain ⟨hlt, hmode⟩ := hrh jk hjk
    have hne : jk.1 ≠ i := fun e => by
      subst e; rcases hmode with h | ⟨b, h⟩ <;> rw [hs] at h <;> cases h
    unfold argDeps at hd; split at hd
    · cases hd
    obtain ⟨d0, hd0, rfl⟩ := List.mem_map.mp hd
    rw [Dep.coarse_root]
    rcases mem_derive hd0 with ⟨_, rfl⟩ | ⟨hos, e, he, rfl⟩
    · exact (hj jk.1 hlt hne).1
    · intro hc; apply hno jk.1 hlt
      exact List.mem_map.mpr ⟨e, by
        simp only [Entry.vdeps, hos, Bool.false_eq_true, ↓reduceIte]; exact List.mem_append_left _ he, hc⟩
  · rcases List.mem_append.mp hd with hd | hd
    · obtain ⟨d0, hd0, hr⟩ := compAll_root hd
      obtain ⟨a, ha, _, hm⟩ := mem_argMem.mp hd0
      obtain ⟨d1, hd1, hr1, _⟩ := coarseMem_root hm
      obtain ⟨j, hjl, rfl⟩ := hmemA a ha
      intro hc; apply hno j hjl
      exact List.mem_map.mpr ⟨d1, by unfold Entry.vdeps; exact List.mem_append_right _ hd1, by rw [hr1, hr, hc]⟩
    · simp only [argNames, List.mem_flatMap] at hd
      obtain ⟨a, ha, hd⟩ := hd
      split at hd
      · cases hd
      obtain ⟨j, hjl, rfl⟩ := hmemA a ha
      intro hc; apply hno j hjl
      exact List.mem_map.mpr ⟨d, (List.mem_filter.mp hd).1, hc⟩

/-- S2b: ... so moving what the result holds on a moved argument to the
    result's binding `x` changes nothing. -/
theorem CallT.res_rootTo {P : Prog} (hP : ProgOK P) {Γ : Ctx} {F : List Var} {f : Nat} {args : List Var}
    {E : Entry} {Γ' : Ctx} (hc : CallT P Γ F f args E Γ') {fn : Fn} (hf : P[f]? = some fn)
    {i : Nat} (hi : i < fn.params.length) (hs : fn.params[i].1 = .sink) (x : Var) :
    E.rootTo (args.getD i 0) x = E := by
  have hok := hP fn (List.mem_of_getElem? hf)
  have h := hc.res_sink_free hf (fun jk hjk => (hok.2.2.2.2.2.2.2.2.1 jk hjk).1) hi hs
  show { E with held := A2.rootTo (args.getD i 0) x E.held } = E
  rw [rootTo_of_not h]

/-- A2-drop.3a: `FnOK`'s clause for a signature none of whose `sink` or
    `inout` parameters, nor its owned result, holds a destructor value. -/
theorem dtorParamsOK_of {P : Prog} {fn : Fn} (h : ∀ pt ∈ fn.params, pt.2.holdsDtor = false)
    (hr : fn.resOwn = true → fn.resTy.holdsDtor = false) : DtorParamsOK P fn := by
  refine ⟨fun i hi _ hd => ?_, fun i hi _ _ hd => ?_, fun ho hd => ?_⟩
  · rw [h _ (List.getElem_mem hi)] at hd; cases hd
  · rw [h _ (List.getElem_mem hi)] at hd; cases hd
  · rw [hr ho] at hd; cases hd

/-! ### Packages name code of their signature -/

/-- The mode an interface takes its receiver in: `inout` (A2-envhand: a call
    of it hands the environment over, `StmtT.callcE`), owned (Agora #609: a
    dropping closure's drop method, the environment handed over for good), or
    lent (any other first parameter: `StmtT.callc` asks `inp`). -/
def Fn.recvMode (sig : Fn) : PMode :=
  match sig.params.head? with
  | some (.inout b, _) => .inout b
  | some (.sink, _) => .sink   -- Agora #609: a drop method takes the environment owned
  | _ => .inp

theorem Fn.recvMode_of_head {sig : Fn} {pm : PMode} {t : Ty} (h : sig.params.head? = some (pm, t))
    (_hs : pm ≠ .sink := by simp) : sig.recvMode = pm := by
  unfold Fn.recvMode; rw [h]; cases pm <;> simp_all

/-- Code `f`, on an environment of type `te`, implements the interface `σ`:
    it takes the environment where the interface takes the receiver, in the
    interface's mode (lent, or, A2-envhand, `inout` at the interface's
    bound: the environment handed over, which the code may change as the
    interface says, and hold afterwards what its `outHolds` says the
    receiver holds), and the interface's other parameters as the interface
    does; it returns what the interface returns, and lends, holds and stores
    no more than the interface says.  A package with a method that changes
    its environment captures nothing by name.  (Agora #609: an interface that
    takes the receiver OWNED is implemented by code that takes the
    environment owned, `Fn.recvMode`; `StmtT.callcE`'s second case types a
    call of one, in the closure's glue.) -/
def Implements (P : Prog) (f : Nat) (te : Ty) (cs : List (Var × PMode × Ty)) (σ : Nat) : Prop :=
  ∃ fn sig, P[f]? = some fn ∧ P[σ]? = some sig ∧
    fn.params = (sig.recvMode, te) :: sig.params.tail ++ cs.map (·.2) ∧
    (sig.recvMode ≠ .inp → cs = []) ∧
    fn.resTy = sig.resTy ∧ fn.resOwn = sig.resOwn ∧ fn.lends ⊆ sig.lends ∧ fn.rholds ⊆ sig.rholds ∧
    fn.outHolds ⊆ sig.outHolds ∧
    -- a closure's code changes elements through a borrow (Agora #295) only
    -- where the interface is code that does so too — a call through it then
    -- meets `CallT`'s `ThruFn` premise on its explicit arguments — its environment holds no
    -- views, and it takes it lent (AGORA-395; an environment handed over,
    -- `StmtT.callcE`, goes to no such code); what it captures by name holds nothing
    -- (`CapsOK`), so every borrow its body changes through is rooted in its
    -- own frame or in what the call passed; and the interface has no `thru`
    -- parameter, whose call may pass views (AGORA-1316, stage 4c)
    (ThruFn P f → ThruFn P σ ∧ te.holdsView = false ∧ sig.recvMode = .inp ∧ sig.thruOn = []) ∧
    -- (AGORA-1316, stage 2: it changes no lent parameter through, as no call
    -- may hand one an argument, `CallT`)
    fn.thruOn = []

/-- A package's code implements its interfaces, method by method. -/
def CodeOK (P : Prog) (fs : List Nat) (te : Ty) (ms : List Nat) (cs : List (Var × PMode × Ty)) : Prop :=
  fs.length = ms.length ∧ ∀ (j f σ : Nat), fs[j]? = some f → ms[j]? = some σ → Implements P f te cs σ

/-- Agora #755: the destructors a block of type `t` may hand to a reap's
    frame (`Step.reap`) or to the reap of a value it drops: its own, when it
    is a destructor type or a drained `Vec` of them (`Ty.nest n (.dtor f
    u)`), and, for a channel's payload (`prod (vec s) int`, or that struct
    under its glue), its queue's elements' (`s`'s: the value a closed
    channel's `chan_send` drops goes to a block of type `s`,
    `EvalR.chanSendClosed`). -/
inductive Ty.Reaps : Ty → Nat → Ty → Prop
  | nest {n f : Nat} {u : Ty} : Ty.Reaps (Ty.nest n (.dtor f u)) f u
  | chan {t s : Ty} {f : Nat} {u : Ty} :
      t.undtor = .prod (.vec s) .int → Ty.Reaps s f u → Ty.Reaps t f u

/-- A type with a destructor to hand over owns a destructor value. -/
theorem Ty.Reaps.dtorFree {t : Ty} {f : Nat} {u : Ty} (h : t.Reaps f u) : t.dtorFree = false := by
  induction h with
  | nest => simp
  | @chan t s _ _ h _ ih =>
    cases t with
    | dtor => rfl
    | prod a b => simp [Ty.undtor] at h; obtain ⟨rfl, rfl⟩ := h; simp [ih]
    | mup a b =>
      simp only [Ty.undtor, Ty.prod.injEq] at h
      have ha := Ty.dtorFree_inst_le a (.mup a b) (by rw [h.1]; simpa using ih)
      simp only [Ty.dtorFree, Bool.and_eq_false_iff] at ha ⊢
      rcases ha with ha | ha <;> simp_all
    | _ => simp [Ty.undtor] at h

/-- Its shapes: a destructor type or a drained `Vec` of them, or a channel's
    payload. -/
theorem Ty.Reaps.shape {t : Ty} {f : Nat} {u : Ty} (h : t.Reaps f u) :
    (∃ n, t = Ty.nest n (.dtor f u)) ∨ ∃ s, t.undtor = .prod (.vec s) .int := by
  cases h with
  | nest => exact .inl ⟨_, rfl⟩
  | chan he _ => exact .inr ⟨_, he⟩

/-- `Ty.Reaps` of a type of neither shape: there is none (the default of
    `BlkCodes.upd`'s premise). -/
syntax "reaps_none" : tactic
macro_rules
  | `(tactic| reaps_none) =>
    `(tactic| (intro _ _ hr; rcases Ty.Reaps.shape hr with ⟨n, h⟩ | ⟨_, h⟩ <;>
      first
        | (cases n <;> cases h; done)
        | (simp [Ty.undtor] at h; done)
        | (have := hr.dtorFree; simp_all [Ty.dtorFree]; done)))

/-- Agora #610: the destructor of an `arc` or a `dead` block's destructor
    type is one the program checked: a destructor that takes the value lent,
    or a glue (`DropFnOK`).  The sweep marks such an `arc` block `dead`
    (`Mem.sweepD`), and `Step.reap` hands a `dead` block's payload to a frame
    that runs it.  `arc_new` of such a value asks it of its type
    (`Rhs.codeOK`), and (Agora #755) so do `locked_new` and a cell's
    constructor of one.  The check is asked of every block of such a type,
    whatever its kind (a view is of no destructor type: its own is a read
    guard's view type, `prod (lk u) u`, `Blk.DtorOK`, and it owns nothing). -/
def DeadCodes (P : Prog) (B : Nat → Option Blk) : Prop :=
  ∀ k bl, B k = some bl → ∀ f u, bl.ty.Reaps f u → DropFnOK P f u

/-- No block of a destructor type: nothing to check. -/
theorem DeadCodes.of_none {P : Prog} {B : Nat → Option Blk}
    (h : ∀ k bl, B k = some bl → bl.ty.dtorFree = true) :
    DeadCodes P B := fun k bl hk _ _ hr => absurd (h k _ hk) (by simp [hr.dtorFree])

/-- The check reads the blocks' types only. -/
theorem DeadCodes.of_types {P : Prog} {B B' : Nat → Option Blk} (h : DeadCodes P B)
    (hb : ∀ k bl', B' k = some bl' → bl'.ty.dtorFree = false → ∃ bl, B k = some bl ∧ bl.ty = bl'.ty) :
    DeadCodes P B' := fun k bl' hk f u hr => by
  obtain ⟨bl, h1, h2⟩ := hb k _ hk hr.dtorFree
  exact h k bl h1 f u (h2 ▸ hr)

/-- Agora #755: a block whose type is an old block's keeps its destructor's
    check (a lock block's payload checked out, given back, changed). -/
theorem DeadCodes.upd_same {P : Prog} {B : Nat → Option Blk} (h : DeadCodes P B) {k : Nat} {bl0 bl : Blk}
    (hk : B k = some bl0) (hty : bl.ty = bl0.ty) :
    ∀ f u, bl.ty.Reaps f u → DropFnOK P f u := fun f u hr => h k bl0 hk f u (hty ▸ hr)

/-- A block of a destructor type, or of a drained `Vec` of them, names its
    destructor's check. -/
theorem DeadCodes.nest {P : Prog} {B : Nat → Option Blk} (h : DeadCodes P B) {k n f : Nat} {u : Ty}
    {kd : BKind} {o : Option Val} (hk : B k = some ⟨Ty.nest n (.dtor f u), kd, o⟩) : DropFnOK P f u :=
  h k _ hk f u .nest

/-- Every package in memory names code that implements its interfaces: the
    ones the slots hold, and (A3.5b) the ones the blocks hold, which may be
    closures (a Sync one in an `Arc`'s payload, a Send one in a lock's or a
    channel's), in what a block owns and in what its holders read. -/
def MemCodes (P : Prog) (m : Mem) : Prop :=
  (∀ x o V fs te ms e cs, m.st x = some ⟨o, some V⟩ → Sub (.pkg fs te ms e cs) V → CodeOK P fs te ms cs) ∧
  (∀ k bl fs te ms e cs, m.blk k = some bl →
    (Sub (.pkg fs te ms e cs) bl.tree ∨ Sub (.pkg fs te ms e cs) bl.rd) → CodeOK P fs te ms cs) ∧
  -- Agora #610: and the destructor of every block's destructor type is one
  -- the program checked (`DropFnOK`, what `StmtT.scopeD` asks of a
  -- destructor frame's): the sweep marks such an `arc` block `dead`, and
  -- `Step.reap` hands the payload to a frame that runs it.
  DeadCodes P m.blk

theorem MemCodes.dead {P : Prog} {m : Mem} (h : MemCodes P m) : DeadCodes P m.blk := h.2.2

def Rhs.codeOK (P : Prog) : Rhs → Prop
  | .pack fs te ms _ cs => CodeOK P fs te ms cs
  -- Agora #610: an `Arc` of a destructor value names a destructor the program
  -- checked; Agora #755: so does one of a drained `Vec` of them
  | .arcNew t _ => ∀ f u, t.Reaps f u → DropFnOK P f u
  -- Agora #755: so does a lock or a cell of one (`Locked D`)
  -- (and, of a channel of them, its elements' destructor: `Ty.Reaps`)
  | .lockNew t _ => ∀ f u, t.Reaps f u → DropFnOK P f u
  | .cellNew t _ => ∀ f u, t.Reaps f u → DropFnOK P f u
  | _ => True

/-- Agora #755: `arc_new` (or `locked_new`) of a destructor value, or of a
    drained `Vec` of them, whose type is no channel's payload under its glue
    (`hc`, by `decide` for a closed type), names the destructor the program
    checked. -/
theorem arcNew_codeOK {P : Prog} {n f : Nat} {u : Ty} (h : DropFnOK P f u)
    (hc : (Ty.nest n (.dtor f u)).undtor.isChan = false := by decide) :
    ∀ f' u', (Ty.nest n (.dtor f u)).Reaps f' u' → DropFnOK P f' u' := by
  intro f' u' hr
  generalize ht : Ty.nest n (.dtor f u) = t at hr hc
  cases hr with
  | nest => obtain ⟨-, rfl, rfl⟩ := Ty.nest_dtor_inj ht; exact h
  | chan he => rw [he] at hc; simp [Ty.isChan] at hc

/-- Agora #755: `locked_new` of a channel's payload under its glue `g`, whose
    queue's elements are destructor values or drained `Vec`s of them (of no
    channel's payload type, `hc`), names the glue's check and the elements'
    destructor's. -/
theorem chanNew_codeOK {P : Prog} {g n f : Nat} {u : Ty}
    (hg : DropFnOK P g (.prod (.vec (Ty.nest n (.dtor f u))) .int)) (hf : DropFnOK P f u)
    (hc : (Ty.nest n (.dtor f u)).undtor.isChan = false := by decide) :
    ∀ f' u', (Ty.dtor g (.prod (.vec (Ty.nest n (.dtor f u))) .int)).Reaps f' u' → DropFnOK P f' u' := by
  intro f' u' hr
  generalize ht : Ty.dtor g (.prod (.vec (Ty.nest n (.dtor f u))) .int) = t at hr
  cases hr with
  | @nest n' _ _ =>
    cases n' with
    | zero => cases ht; exact hg
    | succ => cases ht
  | chan he hs =>
    subst ht
    simp only [Ty.undtor, Ty.prod.injEq, Ty.vec.injEq, and_true] at he
    subst he
    exact arcNew_codeOK hf hc f' u' hs

/-- Every package a statement makes names code of its signature (a closure
    literal's body is its code, checked with it). -/
def Stmt.codesOK (P : Prog) : Stmt → Prop
  | .seq a b => a.codesOK P ∧ b.codesOK P
  | .letv _ r s => r.codeOK P ∧ s.codesOK P
  | .letcall _ _ _ s => s.codesOK P
  | .assign _ r => r.codeOK P
  | .ite _ a b => a.codesOK P ∧ b.codesOK P
  | .while _ s => s.codesOK P
  | .scope _ s => s.codesOK P
  | .rbind _ s => s.codesOK P
  | .frozen _ _ s => s.codesOK P
  | .letrec _ _ s => s.codesOK P
  | .catchR _ _ s => s.codesOK P
  | .unpair _ _ _ s => s.codesOK P
  | .callc _ _ _ _ _ s => s.codesOK P
  | .letd _ _ r s => r.codeOK P ∧ s.codesOK P
  | .scopeD _ _ s => s.codesOK P
  | .withLock _ _ s => s.codesOK P
  | .scopeL _ _ _ s => s.codesOK P
  | .withElem _ _ _ s => s.codesOK P
  | .callcE _ _ _ _ s => s.codesOK P
  | .block s => s.codesOK P
  | .give _ _ _ s => s.codesOK P
  | .loop s => s.codesOK P
  | .takeB _ _ _ s => s.codesOK P
  | .skip | .push _ _ | .free _ | .panic | .edit _ _ _ | .insert _ _ _ | .exit _ => True

def ProgCodes (P : Prog) : Prop := ∀ fn ∈ P, fn.body.codesOK P

end A2
