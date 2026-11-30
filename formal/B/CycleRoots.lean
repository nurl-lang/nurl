module

public import B.Cycle

@[expose] public section

/-!
# B7, the candidates: the root buffer holds all garbage (AGORA-1080)

`B/Cycle.lean` proves the criterion: a collection over candidates `S`
frees only what is safe (`B.collect_safe`), and it frees a garbage block
when the candidates hold that block and every block a chain of handles
leads to it from (`B.garbage_white`). This file proves the second premise
for an abstract machine of the mutator and the runtime's buffer: with no
release in progress, every garbage block is reached from a filed root
(not that it is itself buffered), so the candidates, the buffered roots
and what they reach, hold it. That the runtime's C files the roots this
machine files and computes the candidates and colours it is given is
phase D's.

The runtime (`stdlib/std/rc.nu`'s `Rc_drop`, `stdlib/runtime_core.c`'s
`nurl_cc_possible_root`, `nurl__cc_run`, `nurl_cc_collect_now` and
`nurl_cc_context_end`, docs/MEMORY.md §7.7) does this:

* a drop that leaves a block's strong count above zero files the block
  in the context's buffer. It does so only when the block's payload type
  can form a cycle (`mem_cyclic`: the compiler's edge graph leads from the
  type back to itself, or to a closure, which may capture anything) and
  the collector has not released the block (`DEAD`);
* a drop that takes the count to zero releases the block. Its value is
  dropped, and each handle the value held is dropped in turn. Those drops
  are the same two steps, so a release cascades;
* a collection runs over a set of roots taken out of the buffer: the
  whole buffer (`nurl__cc_run`, at a threshold and at context end, until
  the buffer is empty), or one block that must not wait
  (`nurl_cc_collect_now`). It never runs while a release is in progress:
  the runtime defers it to where the outermost release ends
  (`s->depth`, `s->urgent`).

The model is the heap as `B.RcGraph` (each strong handle an edge or an
outside handle), plus each block's payload type, the collector's `DEAD`
mark and the buffer. The mutator's steps are `CcStep`: a new handle
(clone, a `Weak`'s upgrade, an allocation), a handle cloned into a value,
a handle moved into or out of a value, the two drops, and a collection.
A handle is cloned into a value only where the mutator reaches the value
or the handle (`link`: `Live a ∨ Live n`; a destination no outside handle
reaches is allowed when the cloned handle is live, which makes no
garbage). A handle is moved into a value the mutator still reaches
without the moved handle (`moveIn`). A collection is one step: the white blocks' values
are dropped and the blocks marked `DEAD`. The release while destructors
run is `B/CycleRelease.lean`'s.

Proven, on the standard axioms:

* `CcSt.Inv`, an inductive invariant (`CcStep.inv`, `CcRun.inv`, from the
  empty heap `CcSt.init_inv`): every block that holds a handle on it but
  that no outside handle reaches is reached from a filed root, or from a
  block whose release is in progress (strong count zero). The typing
  facts behind it: an edge goes along the type graph, and a `DEAD` block
  holds no handle. So a block on a cycle has a cyclic type and is not
  `DEAD`, and a drop that the runtime does not file leaves no new garbage
  of its own;
* `garbage_filed`: with no release in progress, every garbage block is
  reached from a filed root;
* `collect_frees_garbage`: a collection whose roots are the whole buffer
  finds every garbage block white (`B.garbage_white`), and
  `collect_leaves_none`: after it, every block that holds a handle on it
  is reached from an outside handle. This holds at context end too;
* `collect_keeps_live` and `collect_quiet`: a collection, of any roots,
  keeps every live block live and leaves no release in progress;
  `CcStep.inv` covers a collection of some roots only
  (`nurl_cc_collect_now`), which leaves the other roots buffered;
* `closure_exists` and `colour_exists`: a collection step always exists.
  The candidates are a finite list and the colouring a function.

Not here: that the runtime's C takes exactly these steps (that `Rc_drop`
files under the condition `Files` states, that a release finishes before
a collection runs, and that the walks compute `S` and the colours). That
is phase D's obligation against this model, as for `B/Cycle.lean`'s
criterion.
-/

namespace B

/-! ### Chains of handles -/

theorem reach_mono {g g' : RcGraph} (hs : ∀ e, e ∈ g.edges → e ∈ g'.edges) {a n : Nat}
    (h : Reach g a n) : Reach g' a n := by
  induction h with
  | refl => exact .refl
  | step _ hm ih => exact .step ih (hs _ hm)

theorem reach_eq_edges {g g' : RcGraph} (he : g.edges = g'.edges) {a n : Nat} (h : Reach g a n) :
    Reach g' a n :=
  reach_mono (fun _ h' => he ▸ h') h

theorem Reach.trans {g : RcGraph} {a m n : Nat} (h1 : Reach g a m) (h2 : Reach g m n) : Reach g a n := by
  induction h2 with
  | refl => exact h1
  | step _ he ih => exact .step ih he

theorem Reach.head_cases {g : RcGraph} {a n : Nat} (h : Reach g a n) :
    a = n ∨ ∃ t, (a, t) ∈ g.edges ∧ Reach g t n := by
  induction h with
  | refl => exact .inl rfl
  | @step m k _ he ih =>
    rcases ih with e | ⟨t, ht, hr⟩
    · subst e; exact .inr ⟨k, he, .refl⟩
    · exact .inr ⟨t, ht, .step hr he⟩

theorem Live.reach {g : RcGraph} {a n : Nat} (hl : Live g a) (hr : Reach g a n) : Live g n :=
  let ⟨x, hx, hxa⟩ := hl; ⟨x, hx, hxa.trans hr⟩

theorem count_pos_of_edge {g : RcGraph} {m n : Nat} (he : (m, n) ∈ g.edges) : 0 < g.count n := by
  unfold RcGraph.count
  have : 0 < g.edges.countP (fun e => e.2 = n) := List.countP_pos_iff.mpr ⟨(m, n), he, by simp⟩
  omega

theorem live_count {g : RcGraph} {n : Nat} (hl : Live g n) : 0 < g.count n := by
  obtain ⟨x, hx, hr⟩ := hl
  cases hr with
  | refl => unfold RcGraph.count; omega
  | step _ he => exact count_pos_of_edge he

/-- A block that holds a handle on it with no outside handle is held by
    another block. -/
theorem in_edge {g : RcGraph} {n : Nat} (hc : 0 < g.count n) (he : g.ext n = 0) :
    ∃ q, (q, n) ∈ g.edges := by
  unfold RcGraph.count at hc
  obtain ⟨e, hm, hp⟩ := List.countP_pos_iff.mp (by omega : 0 < g.edges.countP (fun e => e.2 = n))
  have : e.2 = n := by simpa using hp
  exact ⟨e.1, by rw [← this]; exact hm⟩

/-- A chain in a heap with one handle `(a, n)` less: a chain of the old
    heap is a chain of the new one, or its part after its last use of the
    handle is. -/
theorem reach_erase {g g' : RcGraph} {a n : Nat}
    (hs : ∀ e, e ∈ g.edges → e ≠ (a, n) → e ∈ g'.edges) {x m : Nat} (h : Reach g x m) :
    Reach g' x m ∨ Reach g' n m := by
  induction h with
  | refl => exact .inl .refl
  | @step y z _ he ih =>
    by_cases hyz : (y, z) = (a, n)
    · have : z = n := (Prod.mk.inj hyz).2
      subst this; exact .inr .refl
    · have he' := hs _ he hyz
      rcases ih with h | h
      · exact .inl (.step h he')
      · exact .inr (.step h he')

/-! ### Types: what can form a cycle -/

/-- A path in the compiler's edge graph between payload types. -/
inductive TPath {T : Type} (TE : T → T → Prop) : T → T → Prop
  | one {a b : T} : TE a b → TPath TE a b
  | step {a b c : T} : TPath TE a b → TE b c → TPath TE a c

/-- `mem_cyclic`: an `Rc` of this payload type can be part of a cycle. -/
def Cyclic {T : Type} (TE : T → T → Prop) (t : T) : Prop := TPath TE t t

/-! ### The machine -/

/-- The collector's view of one context: the heap, each block's payload
    type, the blocks the collector released (`DEAD`), and the buffer of
    possible roots. -/
structure CcSt (T : Type) where
  g    : RcGraph
  ty   : Nat → T
  dead : Nat → Prop
  buf  : List Nat

variable {T : Type} {TE : T → T → Prop}

/-- One more outside handle on `n`. -/
def bumpExt (g : RcGraph) (n : Nat) : RcGraph :=
  { edges := g.edges, ext := fun m => if m = n then g.ext n + 1 else g.ext m }

/-- What a drop on `n` that leaves `g'` does to the buffer. It keeps what
    the buffer held, but `n`'s own entry when the drop took its count to
    zero (`nurl__rc_finish` takes a released block off the buffer; during
    a collection it keeps it, which this allows too), and it files `n` when
    the count stays above zero, the type can form a cycle, and the block is
    not `DEAD` (`Rc_drop`'s `mem_cyclic` test, `nurl_cc_possible_root`'s
    `DEAD` test). A block already filed (purple) is in the buffer already. -/
def Files (TE : T → T → Prop) (s : CcSt T) (g' : RcGraph) (n : Nat) (buf' : List Nat) : Prop :=
  (∀ r, r ∈ s.buf → (r ≠ n ∨ 0 < g'.count n) → r ∈ buf') ∧
    (Cyclic TE (s.ty n) → ¬ s.dead n → 0 < g'.count n → n ∈ buf')

/-- No release in progress: every block that holds a handle has a strong
    count above zero. -/
def Quiet (g : RcGraph) : Prop := ∀ d t, (d, t) ∈ g.edges → 0 < g.count d

/-- The state after a collection: the white blocks' values are dropped
    (every handle they hold goes) and they are `DEAD`. `col` is the
    colouring the walks leave (`true`: white). -/
def CcSt.collected (s : CcSt T) (col : Nat → Bool) (buf' : List Nat) : CcSt T :=
  { g := { edges := s.g.edges.filter (fun e => !col e.1), ext := s.g.ext },
    ty := s.ty, dead := fun m => s.dead m ∨ col m = true, buf := buf' }

/-- The steps of the mutator and the collector. -/
inductive CcStep (TE : T → T → Prop) : CcSt T → CcSt T → Prop
  /-- A new outside handle on `n`: a clone, or a `Weak`'s upgrade. -/
  | clone (s : CcSt T) (n : Nat) :
      CcStep TE s { s with g := bumpExt s.g n }
  /-- A new block `n` of payload type `t`, held by one outside handle. -/
  | alloc (s : CcSt T) (n : Nat) (t : T) (hc : s.g.count n = 0) (ho : ∀ m, (n, m) ∉ s.g.edges) :
      CcStep TE s { g := bumpExt s.g n,
                    ty := fun m => if m = n then t else s.ty m,
                    dead := fun m => m ≠ n ∧ s.dead m, buf := s.buf }
  /-- A handle on `n` cloned into the value of `a`: the mutator reaches
      `a`, or holds the handle it clones (`Live a ∨ Live n`). -/
  | link (s : CcSt T) (a n : Nat) (ht : TE (s.ty a) (s.ty n)) (hd : ¬ s.dead a)
      (hl : Live s.g a ∨ Live s.g n) :
      CcStep TE s { s with g := { s.g with edges := (a, n) :: s.g.edges } }
  /-- An outside handle on `n` moved into the value of `a`, which the
      mutator still reaches without it: it writes `a` through another
      handle, since a borrow through the moved one ends before the move
      (nurlc refuses a move of a borrowed binding). -/
  | moveIn (s : CcSt T) (a n : Nat) (ht : TE (s.ty a) (s.ty n)) (hd : ¬ s.dead a) (hx : 0 < s.g.ext n)
      (hl : Live { s.g with ext := fun m => if m = n then s.g.ext n - 1 else s.g.ext m } a) :
      CcStep TE s { s with g := { edges := (a, n) :: s.g.edges,
                                  ext := fun m => if m = n then s.g.ext n - 1 else s.g.ext m } }
  /-- A handle on `n` moved out of the value of `a` into an outside place
      (`rc_take`, `rc_replace`, a field taken). -/
  | moveOut (s : CcSt T) (a n : Nat) (he : (a, n) ∈ s.g.edges) :
      CcStep TE s { s with g := { edges := s.g.edges.erase (a, n),
                                  ext := fun m => if m = n then s.g.ext n + 1 else s.g.ext m } }
  /-- An outside handle on `n` dropped. -/
  | dropExt (s : CcSt T) (n : Nat) (buf' : List Nat) (hx : 0 < s.g.ext n)
      (hf : Files TE s { s.g with ext := fun m => if m = n then s.g.ext n - 1 else s.g.ext m } n buf') :
      CcStep TE s { s with g := { s.g with ext := fun m => if m = n then s.g.ext n - 1 else s.g.ext m },
                           buf := buf' }
  /-- A handle on `n` that the value of `a` holds dropped: the mutator
      overwrites it, or `a`'s release drops its value. -/
  | dropEdge (s : CcSt T) (a n : Nat) (buf' : List Nat) (he : (a, n) ∈ s.g.edges)
      (hf : Files TE s { s.g with edges := s.g.edges.erase (a, n) } n buf') :
      CcStep TE s { s with g := { s.g with edges := s.g.edges.erase (a, n) }, buf := buf' }
  /-- A collection over the roots `R`, taken out of the buffer, with no
      release in progress. `S` is what the roots reach (mark gray), `col`
      the colouring (scan). The roots not taken stay buffered, and the
      release may file more. -/
  | collect (s : CcSt T) (R S : List Nat) (col : Nat → Bool) (buf' : List Nat) (hq : Quiet s.g)
      (hS : ∀ x, x ∈ S ↔ ∃ r, r ∈ R ∧ Reach s.g r x) (hc : ∀ x, col x = true ↔ White s.g S x)
      (hb : ∀ r, r ∈ s.buf → r ∉ R → r ∈ buf') :
      CcStep TE s (s.collected col buf')

/-- Runs of the machine. -/
inductive CcRun (TE : T → T → Prop) : CcSt T → CcSt T → Prop
  | refl (s : CcSt T) : CcRun TE s s
  | step {s t u : CcSt T} : CcStep TE s t → CcRun TE t u → CcRun TE s u

/-- The invariant. Every edge goes along the type graph, a `DEAD` block
    holds no handle, and every block that holds a handle on it but that no
    outside handle reaches is reached from a filed root or from a block
    whose release is in progress. -/
structure CcSt.Inv (TE : T → T → Prop) (s : CcSt T) : Prop where
  typed : ∀ a b, (a, b) ∈ s.g.edges → TE (s.ty a) (s.ty b)
  deadEmpty : ∀ a b, (a, b) ∈ s.g.edges → ¬ s.dead a
  filed : ∀ m, 0 < s.g.count m → ¬ Live s.g m → ∃ r, (r ∈ s.buf ∨ s.g.count r = 0) ∧ Reach s.g r m

/-- The empty heap. -/
theorem CcSt.init_inv (ty : Nat → T) (dead : Nat → Prop) :
    CcSt.Inv TE { g := { edges := [], ext := fun _ => 0 }, ty := ty, dead := dead, buf := [] } := by
  refine ⟨fun _ _ h => by simp at h, fun _ _ h => by simp at h, fun m hc _ => ?_⟩
  simp [RcGraph.count] at hc

/-- A chain along typed edges is a path of the type graph. -/
theorem reach_tpath {g : RcGraph} {ty : Nat → T} (ht : ∀ a b, (a, b) ∈ g.edges → TE (ty a) (ty b))
    {a n : Nat} (h : Reach g a n) : a = n ∨ TPath TE (ty a) (ty n) := by
  induction h with
  | refl => exact .inl rfl
  | @step m k _ he ih =>
    rcases ih with e | p
    · subst e; exact .inr (.one (ht _ _ he))
    · exact .inr (.step p (ht _ _ he))

/-- A block on a cycle of handles has a cyclic type and is not `DEAD`: the
    runtime files it when a drop leaves it held. -/
theorem loop_files {g : RcGraph} {ty : Nat → T} {dead : Nat → Prop}
    (ht : ∀ a b, (a, b) ∈ g.edges → TE (ty a) (ty b)) (hd : ∀ a b, (a, b) ∈ g.edges → ¬ dead a)
    {q n : Nat} (he : (q, n) ∈ g.edges) (hr : Reach g n q) : Cyclic TE (ty n) ∧ ¬ dead n := by
  rcases reach_tpath ht hr with e | p
  · subst e; exact ⟨.one (ht _ _ he), hd _ _ he⟩
  · refine ⟨.step p (ht _ _ he), ?_⟩
    rcases hr.head_cases with e | ⟨t, ht', _⟩
    · subst e; exact hd _ _ he
    · exact hd _ _ ht'

/-! ### The two drops -/

/-- The core of both drops. The drop of a handle on `n` takes the heap
    `s.g` to `g'` (no count goes up; a chain of the old heap is one of the
    new, or starts at `n`), and the buffer to `buf'` by `Files`. Then every
    new garbage block has a root. -/
theorem drop_filed {s : CcSt T} {g' : RcGraph} {n : Nat} {buf' : List Nat}
    (hi : s.Inv TE) (hf : Files TE s g' n buf')
    (ht' : ∀ a b, (a, b) ∈ g'.edges → TE (s.ty a) (s.ty b))
    (hd' : ∀ a b, (a, b) ∈ g'.edges → ¬ s.dead a)
    (hle : ∀ x, g'.count x ≤ s.g.count x)
    (htr : ∀ x m, Reach s.g x m → Reach g' x m ∨ Reach g' n m)
    (hlive : ∀ m, Live s.g m → Live g' m ∨ Reach g' n m) :
    ∀ m, 0 < g'.count m → ¬ Live g' m → ∃ r, (r ∈ buf' ∨ g'.count r = 0) ∧ Reach g' r m := by
  -- an old root is a root still
  have old : ∀ r, (r ∈ s.buf ∨ s.g.count r = 0) → (r ∈ buf' ∨ g'.count r = 0) := by
    intro r h
    rcases h with h | h
    · by_cases hk : r ≠ n ∨ 0 < g'.count n
      · exact .inl (hf.1 r h hk)
      · -- `n`'s own entry, gone with its count
        have hrn : r = n := Classical.byContradiction fun e => hk (.inl e)
        exact .inr (by subst hrn; omega)
    · exact .inr (by have := hle r; omega)
  -- `n`, if no outside handle reaches it now, has a root
  have hn : ¬ Live g' n → ∃ r, (r ∈ buf' ∨ g'.count r = 0) ∧ Reach g' r n := by
    intro hnl
    by_cases hc : g'.count n = 0
    · exact ⟨n, .inr hc, .refl⟩
    by_cases hcd : Cyclic TE (s.ty n) ∧ ¬ s.dead n
    · exact ⟨n, .inl (hf.2 hcd.1 hcd.2 (by omega)), .refl⟩
    -- not filed: held by a block `q` that is not on a cycle with `n`
    have hx : g'.ext n = 0 := by
      apply Classical.byContradiction; intro hx
      exact hnl ⟨n, by omega, .refl⟩
    obtain ⟨q, hq⟩ := in_edge (by omega) hx
    have hnq : ¬ Reach g' n q := fun hr => hcd (loop_files ht' hd' hq hr)
    have hql : ¬ Live g' q := fun hl => hnl (hl.reach (.step .refl hq))
    by_cases hc0 : s.g.count q = 0
    · exact ⟨q, .inr (by have := hle q; omega), .step .refl hq⟩
    have hqo : ¬ Live s.g q := by
      intro hl
      rcases hlive q hl with h | h
      · exact hql h
      · exact hnq h
    obtain ⟨r, hr, hrq⟩ := hi.filed q (by omega) hqo
    rcases htr r q hrq with h | h
    · exact ⟨r, old r hr, .step h hq⟩
    · exact absurd h hnq
  intro m hc hml
  have via_n : Reach g' n m → ∃ r, (r ∈ buf' ∨ g'.count r = 0) ∧ Reach g' r m := by
    intro hr
    obtain ⟨r, h1, h2⟩ := hn (fun hl => hml (hl.reach hr))
    exact ⟨r, h1, h2.trans hr⟩
  by_cases hlo : Live s.g m
  · rcases hlive m hlo with h | h
    · exact absurd h hml
    · exact via_n h
  · obtain ⟨r, hr, hrm⟩ := hi.filed m (by have := hle m; omega) hlo
    rcases htr r m hrm with h | h
    · exact ⟨r, old r hr, h⟩
    · exact via_n h

/-! ### A collection -/

section Collect

variable {g : RcGraph} {R S : List Nat} {col : Nat → Bool}

/-- What the candidates hold on is a candidate. -/
theorem cand_step (hS : ∀ x, x ∈ S ↔ ∃ r, r ∈ R ∧ Reach g r x) {x y : Nat} (hx : x ∈ S)
    (he : (x, y) ∈ g.edges) : y ∈ S := by
  obtain ⟨r, hr, hrx⟩ := (hS x).mp hx
  exact (hS y).mpr ⟨r, hr, .step hrx he⟩

theorem cand_reach (hS : ∀ x, x ∈ S ↔ ∃ r, r ∈ R ∧ Reach g r x) {x y : Nat} (hx : x ∈ S)
    (hr : Reach g x y) : y ∈ S := by
  induction hr with
  | refl => exact hx
  | step _ he ih => exact cand_step hS ih he

theorem Anchored.reach {S : List Nat} {x m : Nat} (ha : Anchored g S x) (hr : Reach g x m) :
    Anchored g S m := by
  induction hr with
  | refl => exact ha
  | step _ he ih => exact .step ih he

/-- An anchored block is reached from an outside handle or from a block
    that is no candidate. -/
theorem Anchored.source {S : List Nat} {x : Nat} (ha : Anchored g S x) :
    ∃ a, Reach g a x ∧ (0 < g.ext a ∨ a ∉ S) := by
  induction ha with
  | ext he => exact ⟨_, .refl, .inl he⟩
  | out ho => exact ⟨_, .refl, .inr ho⟩
  | step _ he ih =>
    obtain ⟨a, hr, h⟩ := ih
    exact ⟨a, .step hr he, h⟩

/-- The heap after a collection. -/
def collectedG (g : RcGraph) (col : Nat → Bool) : RcGraph :=
  { edges := g.edges.filter (fun e => !col e.1), ext := g.ext }

theorem collected_g (s : CcSt T) (buf' : List Nat) : (s.collected col buf').g = collectedG s.g col := rfl

theorem mem_collectedG {e : Nat × Nat} : e ∈ (collectedG g col).edges ↔ e ∈ g.edges ∧ col e.1 = false := by
  simp [collectedG, List.mem_filter]

/-- A chain from an anchored block survives the collection: no block on
    it is white. -/
theorem anchored_keep (hc : ∀ x, col x = true ↔ White g S x) {x m : Nat} (ha : Anchored g S x)
    (hr : Reach g x m) : Reach (collectedG g col) x m := by
  induction hr with
  | refl => exact .refl
  | @step y z hxy he ih =>
    have hy : col y = false := by
      cases h : col y
      · rfl
      · exact absurd ((hc y).mp h) (anchored_not_white (ha.reach hxy))
    exact .step ih (mem_collectedG.mpr ⟨he, hy⟩)

/-- A collection keeps every live block live. -/
theorem collect_keeps_live (hc : ∀ x, col x = true ↔ White g S x) {m : Nat} (hl : Live g m) :
    Live (collectedG g col) m := by
  obtain ⟨a, ha, hr⟩ := hl
  exact ⟨a, ha, anchored_keep hc (.ext ha) hr⟩

theorem collected_count_le (x : Nat) : (collectedG g col).count x ≤ g.count x := by
  simp only [collectedG, RcGraph.count]
  have := (List.filter_sublist (p := fun e : Nat × Nat => !col e.1) (l := g.edges)).countP_le
    (p := fun e : Nat × Nat => decide (e.2 = x))
  omega

/-- A white block holds no handle on it after the collection. -/
theorem white_count_zero (hc : ∀ x, col x = true ↔ White g S x) {m : Nat} (hw : White g S m) :
    (collectedG g col).count m = 0 := by
  obtain ⟨hx, hin⟩ := white_closed hw
  simp only [collectedG, RcGraph.count, hx, Nat.zero_add]
  refine List.countP_eq_zero.mpr fun e he hp => ?_
  have hp' : e.2 = m := by simpa using hp
  obtain ⟨he, hcol⟩ := List.mem_filter.mp he
  have : (e.1, m) ∈ g.edges := by rw [← hp']; exact he
  have := (hc e.1).mpr (hin e.1 this)
  simp [this] at hcol

/-- A block that is not white and holds a handle on it still does after
    the collection. -/
theorem collected_count_pos (hS : ∀ x, x ∈ S ↔ ∃ r, r ∈ R ∧ Reach g r x)
    (hc : ∀ x, col x = true ↔ White g S x) {d : Nat} (hd : 0 < g.count d) (hw : ¬ White g S d) :
    0 < (collectedG g col).count d := by
  have kept : ∀ y, (y, d) ∈ g.edges → ¬ White g S y → 0 < (collectedG g col).count d := by
    intro y he hy
    have hy' : col y = false := by
      cases h : col y
      · rfl
      · exact absurd ((hc y).mp h) hy
    exact count_pos_of_edge (mem_collectedG.mpr ⟨he, hy'⟩)
  have hext : 0 < g.ext d → 0 < (collectedG g col).count d := by
    intro h; simp only [collectedG, RcGraph.count]; omega
  by_cases hdS : d ∈ S
  · have ha : Anchored g S d := Classical.byContradiction fun h => hw ((white_iff hdS).mpr h)
    cases ha with
    | ext he => exact hext he
    | out ho => exact absurd hdS ho
    | step hy he => exact kept _ he (anchored_not_white hy)
  · by_cases he0 : 0 < g.ext d
    · exact hext he0
    · obtain ⟨y, hy⟩ := in_edge hd (by omega)
      exact kept y hy fun hwy => hdS (cand_step hS hwy.1 hy)

/-- With no release in progress, every garbage block is reached from a
    filed root. -/
theorem garbage_filed {s : CcSt T} (hi : s.Inv TE) (hq : Quiet s.g) {m : Nat} (hc : 0 < s.g.count m)
    (hl : ¬ Live s.g m) : ∃ r, r ∈ s.buf ∧ Reach s.g r m := by
  obtain ⟨r, hr, hrm⟩ := hi.filed m hc hl
  rcases hr with h | h
  · exact ⟨r, h, hrm⟩
  · rcases hrm.head_cases with e | ⟨t, ht, _⟩
    · subst e; omega
    · have := hq r t ht; omega

/-- With no release in progress, what a chain leads to garbage from is
    garbage. -/
theorem garbage_ancestor {g : RcGraph} (hq : Quiet g) {a m : Nat} (hc : 0 < g.count m) (hl : ¬ Live g m)
    (hr : Reach g a m) : 0 < g.count a ∧ ¬ Live g a := by
  refine ⟨?_, fun h => hl (h.reach hr)⟩
  rcases hr.head_cases with e | ⟨t, ht, _⟩
  · subst e; exact hc
  · exact hq a t ht

/-- A collection whose roots are the whole buffer, run with no release in
    progress, finds every garbage block white: the candidates hold it and
    every block a chain leads to it from (`B.garbage_white`). -/
theorem collect_frees_garbage {s : CcSt T} (hi : s.Inv TE) (hq : Quiet s.g)
    (hS : ∀ x, x ∈ S ↔ ∃ r, r ∈ R ∧ Reach s.g r x) (hR : ∀ r, r ∈ s.buf → r ∈ R)
    {m : Nat} (hc : 0 < s.g.count m) (hl : ¬ Live s.g m) : White s.g S m := by
  have inS : ∀ x, 0 < s.g.count x → ¬ Live s.g x → x ∈ S := by
    intro x hx hxl
    obtain ⟨r, hr, hrx⟩ := garbage_filed hi hq hx hxl
    exact (hS x).mpr ⟨r, hR r hr, hrx⟩
  refine garbage_white (inS m hc hl) (fun a hra => ?_) hl
  obtain ⟨h1, h2⟩ := garbage_ancestor hq hc hl hra
  exact inS a h1 h2

/-- After such a collection no garbage is left: every block that holds a
    handle on it is reached from an outside handle. The runtime collects
    this way when the buffer passes its threshold, and at context end
    (`nurl_cc_context_end`, until the buffer is empty). -/
theorem collect_leaves_none {s : CcSt T} (hi : s.Inv TE) (hq : Quiet s.g)
    (hS : ∀ x, x ∈ S ↔ ∃ r, r ∈ R ∧ Reach s.g r x) (hc : ∀ x, col x = true ↔ White s.g S x)
    (hR : ∀ r, r ∈ s.buf → r ∈ R) (buf' : List Nat) {m : Nat}
    (hm : 0 < (s.collected col buf').g.count m) : Live (s.collected col buf').g m := by
  rw [collected_g] at hm ⊢
  apply Classical.byContradiction
  intro hml
  have hl : ¬ Live s.g m := fun h => hml (collect_keeps_live hc h)
  have := collected_count_le (g := s.g) (col := col) m
  have hw := collect_frees_garbage hi hq hS hR (by omega) hl
  rw [white_count_zero hc hw] at hm
  omega

/-- A collection leaves no release in progress. -/
theorem collect_quiet {s : CcSt T} (hq : Quiet s.g) (hS : ∀ x, x ∈ S ↔ ∃ r, r ∈ R ∧ Reach s.g r x)
    (hc : ∀ x, col x = true ↔ White s.g S x) (buf' : List Nat) : Quiet (s.collected col buf').g := by
  rw [collected_g]
  intro d t he
  obtain ⟨he, hd⟩ := mem_collectedG.mp he
  refine collected_count_pos hS hc (hq d t he) fun hw => ?_
  rw [(hc d).mpr hw] at hd
  cases hd

/-- A collection of any roots keeps the invariant. A garbage block it
    leaves is reached from a root it did not take. -/
theorem collect_inv {s : CcSt T} {buf' : List Nat} (hi : s.Inv TE) (hq : Quiet s.g)
    (hS : ∀ x, x ∈ S ↔ ∃ r, r ∈ R ∧ Reach s.g r x) (hc : ∀ x, col x = true ↔ White s.g S x)
    (hb : ∀ r, r ∈ s.buf → r ∉ R → r ∈ buf') : (s.collected col buf').Inv TE := by
  refine ⟨fun a b h => hi.typed a b (mem_collectedG.mp h).1, fun a b h => ?_, fun m hm hml => ?_⟩
  · obtain ⟨he, hcol⟩ := mem_collectedG.mp h
    rintro (hd | hd)
    · exact hi.deadEmpty a b he hd
    · rw [hd] at hcol; cases hcol
  · change 0 < (collectedG s.g col).count m at hm
    change ¬ Live (collectedG s.g col) m at hml
    have hl : ¬ Live s.g m := fun h => hml (collect_keeps_live hc h)
    have hcm : 0 < s.g.count m := by have := collected_count_le (g := s.g) (col := col) m; omega
    have hw : ¬ White s.g S m := fun hw => by rw [white_count_zero hc hw] at hm; omega
    -- a buffered root that is no candidate reaches `m`
    obtain ⟨r, hr, hrS, hrm⟩ : ∃ r, r ∈ s.buf ∧ r ∉ S ∧ Reach s.g r m := by
      obtain ⟨r0, hr0, hr0m⟩ := garbage_filed hi hq hcm hl
      by_cases h0 : r0 ∈ S
      · have hmS : m ∈ S := cand_reach hS h0 hr0m
        have ha : Anchored s.g S m := Classical.byContradiction fun h => hw ((white_iff hmS).mpr h)
        obtain ⟨a, hra, ha'⟩ := ha.source
        rcases ha' with he | haS
        · exact absurd ⟨a, he, hra⟩ hl
        obtain ⟨h1, h2⟩ := garbage_ancestor hq hcm hl hra
        obtain ⟨r1, hr1, hr1a⟩ := garbage_filed hi hq h1 h2
        exact ⟨r1, hr1, fun h => haS (cand_reach hS h hr1a), hr1a.trans hra⟩
      · exact ⟨r0, hr0, h0, hr0m⟩
    have hrR : r ∉ R := fun h => hrS ((hS r).mpr ⟨r, h, .refl⟩)
    exact ⟨r, .inl (hb r hr hrR), anchored_keep hc (.out hrS) hrm⟩

/-- The candidates exist: what a finite set of roots reaches is a finite
    list. -/
theorem closure_exists (g : RcGraph) (R : List Nat) :
    ∃ S : List Nat, ∀ x, x ∈ S ↔ ∃ r, r ∈ R ∧ Reach g r x := by
  classical
  refine ⟨(R ++ g.edges.map Prod.snd).filter (fun x => decide (∃ r, r ∈ R ∧ Reach g r x)), fun x => ?_⟩
  simp only [List.mem_filter, decide_eq_true_eq, List.mem_append, List.mem_map]
  refine ⟨fun h => h.2, fun h => ⟨?_, h⟩⟩
  obtain ⟨r, hr, hrx⟩ := h
  cases hrx with
  | refl => exact .inl hr
  | @step m _ _ he => exact .inr ⟨(m, x), he, rfl⟩

/-- The colouring exists. -/
theorem colour_exists (g : RcGraph) (S : List Nat) : ∃ col : Nat → Bool, ∀ x, col x = true ↔ White g S x := by
  classical
  exact ⟨fun x => decide (White g S x), fun x => by simp⟩

end Collect

/-- A new outside handle makes no garbage. -/
theorem bump_filed {g : RcGraph} {buf : List Nat} {n : Nat}
    (hf : ∀ m, 0 < g.count m → ¬ Live g m → ∃ r, (r ∈ buf ∨ g.count r = 0) ∧ Reach g r m) :
    ∀ m, 0 < (bumpExt g n).count m → ¬ Live (bumpExt g n) m →
      ∃ r, (r ∈ buf ∨ (bumpExt g n).count r = 0) ∧ Reach (bumpExt g n) r m := by
  have same : ∀ {a b}, Reach g a b → Reach (bumpExt g n) a b := fun h => reach_eq_edges (g := g) (g' := bumpExt g n) rfl h
  have hcnt : ∀ x, x ≠ n → (bumpExt g n).count x = g.count x := by
    intro x hx; simp [bumpExt, RcGraph.count, hx]
  have mono : ∀ x, Live g x → Live (bumpExt g n) x := by
    intro x ⟨y, hy, hr⟩
    refine ⟨y, ?_, same hr⟩
    show 0 < (if y = n then _ else _); split <;> (try subst_vars) <;> omega
  have hnl : ∀ x, Reach g n x → Live (bumpExt g n) x :=
    fun x hr => ⟨n, by simp [bumpExt], same hr⟩
  intro m hc hml
  have hmn : m ≠ n := fun e => hml (hnl m (e ▸ .refl))
  obtain ⟨r, hr, hrm⟩ := hf m (by rw [← hcnt m hmn]; exact hc) (fun h => hml (mono m h))
  refine ⟨r, ?_, same hrm⟩
  rcases hr with h | h
  · exact .inl h
  · by_cases hrn : r = n
    · subst hrn; exact absurd (hnl m hrm) hml
    · exact .inr (by rw [hcnt r hrn]; exact h)

/-! ### Each step keeps the invariant -/

theorem CcStep.inv {s t : CcSt T} (hi : s.Inv TE) (st : CcStep TE s t) : t.Inv TE := by
  cases st with
  | clone n => exact ⟨hi.typed, hi.deadEmpty, bump_filed hi.filed⟩
  | alloc n t hc0 ho =>
    refine ⟨fun a b hab => ?_, fun a b hab => ?_, bump_filed hi.filed⟩
    · have han : a ≠ n := fun e => ho b (e ▸ hab)
      have hbn : b ≠ n := fun e => by have := count_pos_of_edge (e ▸ hab : (a, n) ∈ s.g.edges); omega
      simp only [han, hbn, ↓reduceIte]; exact hi.typed a b hab
    · exact fun h => hi.deadEmpty a b hab h.2
  | link a n ht hd hl =>
    let g' : RcGraph := { s.g with edges := (a, n) :: s.g.edges }
    show CcSt.Inv TE { s with g := g' }
    have sub : ∀ e, e ∈ s.g.edges → e ∈ g'.edges := fun e h => List.mem_cons_of_mem _ h
    have mono : ∀ x, Live s.g x → Live g' x := fun x ⟨y, hy, hr⟩ => ⟨y, hy, reach_mono sub hr⟩
    have hln : Live g' n := by
      rcases hl with h | h
      · exact (mono a h).reach (.step .refl (List.mem_cons_self))
      · exact mono n h
    refine ⟨fun x y hxy => ?_, fun x y hxy => ?_, fun m hc hml => ?_⟩
    · rcases List.mem_cons.mp hxy with e | e
      · cases e; exact ht
      · exact hi.typed x y e
    · rcases List.mem_cons.mp hxy with e | e
      · cases e; exact hd
      · exact hi.deadEmpty x y e
    · have hmn : m ≠ n := fun e => hml (e ▸ hln)
      have hcnt : ∀ x, x ≠ n → g'.count x = s.g.count x := by
        intro x hx
        simp only [g', RcGraph.count, List.countP_cons]
        simp [Ne.symm hx]
      obtain ⟨r, hr, hrm⟩ := hi.filed m (by rw [← hcnt m hmn]; exact hc) (fun h => hml (mono m h))
      refine ⟨r, ?_, reach_mono sub hrm⟩
      rcases hr with h | h
      · exact .inl h
      · by_cases hrn : r = n
        · subst hrn; exact absurd (hln.reach (reach_mono sub hrm)) hml
        · exact .inr (by rw [hcnt r hrn]; exact h)
  | moveIn a n ht hd hx hl =>
    let g' : RcGraph := { edges := (a, n) :: s.g.edges, ext := fun m => if m = n then s.g.ext n - 1 else s.g.ext m }
    show CcSt.Inv TE { s with g := g' }
    have sub : ∀ e, e ∈ s.g.edges → e ∈ g'.edges := fun e h => List.mem_cons_of_mem _ h
    let g₁ : RcGraph := { edges := s.g.edges, ext := fun m => if m = n then s.g.ext n - 1 else s.g.ext m }
    have hla : Live g' a := by
      obtain ⟨y, hy, hr⟩ := (hl : Live g₁ a)
      exact ⟨y, hy, reach_mono (g := g₁) (g' := g') (fun e h => List.mem_cons_of_mem _ h) hr⟩
    have hln : Live g' n := hla.reach (.step .refl List.mem_cons_self)
    have mono : ∀ x, Live s.g x → Live g' x := by
      intro x ⟨y, hy, hr⟩
      by_cases hyn : y = n
      · subst hyn; exact hln.reach (reach_mono sub hr)
      · exact ⟨y, by show 0 < (if y = n then _ else _); simp [hyn]; exact hy, reach_mono sub hr⟩
    have hcnt : ∀ x, g'.count x = s.g.count x := by
      intro x
      simp only [g', RcGraph.count, List.countP_cons]
      by_cases hxn : x = n
      · subst hxn; simp; omega
      · simp [hxn, Ne.symm hxn]
    refine ⟨fun x y hxy => ?_, fun x y hxy => ?_, fun m hc hml => ?_⟩
    · rcases List.mem_cons.mp hxy with e | e
      · cases e; exact ht
      · exact hi.typed x y e
    · rcases List.mem_cons.mp hxy with e | e
      · cases e; exact hd
      · exact hi.deadEmpty x y e
    · obtain ⟨r, hr, hrm⟩ := hi.filed m (by rw [← hcnt m]; exact hc) (fun h => hml (mono m h))
      exact ⟨r, by rcases hr with h | h; exact .inl h; exact .inr (by rw [hcnt r]; exact h), reach_mono sub hrm⟩
  | moveOut a n he =>
    let g' : RcGraph := { edges := s.g.edges.erase (a, n), ext := fun m => if m = n then s.g.ext n + 1 else s.g.ext m }
    show CcSt.Inv TE { s with g := g' }
    have sub : ∀ e, e ∈ g'.edges → e ∈ s.g.edges := fun e h => List.mem_of_mem_erase h
    have hs : ∀ e, e ∈ s.g.edges → e ≠ (a, n) → e ∈ g'.edges := fun e h hne => (List.mem_erase_of_ne hne).mpr h
    have hext : ∀ y, s.g.ext y ≤ g'.ext y := by
      intro y; show _ ≤ (if y = n then _ else _); split <;> (try subst_vars) <;> omega
    have hln : ∀ x, Reach g' n x → Live g' x := fun x hr => ⟨n, by show 0 < (if n = n then _ else _); simp, hr⟩
    have mono : ∀ x, Live s.g x → Live g' x := by
      intro x ⟨y, hy, hr⟩
      rcases reach_erase hs hr with h | h
      · exact ⟨y, by have := hext y; omega, h⟩
      · exact hln x h
    have hcnt : ∀ x, g'.count x = s.g.count x := by
      intro x
      have hc := List.countP_cons (p := fun e : Nat × Nat => decide (e.2 = x)) (a := (a, n)) (l := s.g.edges.erase (a, n))
      have hperm : ((a, n) :: s.g.edges.erase (a, n)).Perm s.g.edges := (List.perm_cons_erase he).symm
      rw [hperm.countP_eq] at hc
      simp only [g', RcGraph.count]
      by_cases hxn : x = n
      · subst hxn; simp at hc ⊢; omega
      · simp [hxn, Ne.symm hxn] at hc ⊢; omega
    refine ⟨fun x y h => hi.typed x y (sub _ h), fun x y h => hi.deadEmpty x y (sub _ h), fun m hc hml => ?_⟩
    obtain ⟨r, hr, hrm⟩ := hi.filed m (by rw [← hcnt m]; exact hc) (fun h => hml (mono m h))
    rcases reach_erase hs hrm with h | h
    · exact ⟨r, by rcases hr with h | h; exact .inl h; exact .inr (by rw [hcnt r]; exact h), h⟩
    · exact absurd (hln m h) hml
  | dropExt n buf' hx hf =>
    let g' : RcGraph := { s.g with ext := fun m => if m = n then s.g.ext n - 1 else s.g.ext m }
    show CcSt.Inv TE { s with g := g', buf := buf' }
    refine ⟨hi.typed, hi.deadEmpty, ?_⟩
    have same : ∀ {x m}, Reach s.g x m → Reach g' x m := fun h => reach_eq_edges (g := s.g) (g' := g') rfl h
    refine drop_filed (g' := g') hi hf hi.typed hi.deadEmpty (fun x => ?_) (fun x m h => .inl (same h))
      (fun m ⟨y, hy, hr⟩ => ?_)
    · simp only [g', RcGraph.count]
      by_cases hxn : x = n
      · subst hxn; simp <;> omega
      · simp [hxn]
    · by_cases hyn : y = n
      · subst hyn; exact .inr (same hr)
      · exact .inl ⟨y, by show 0 < (if y = n then _ else _); simp [hyn]; exact hy, same hr⟩
  | dropEdge a n buf' he hf =>
    let g' : RcGraph := { s.g with edges := s.g.edges.erase (a, n) }
    show CcSt.Inv TE { s with g := g', buf := buf' }
    have sub : ∀ e, e ∈ g'.edges → e ∈ s.g.edges := fun e h => List.mem_of_mem_erase h
    have hs : ∀ e, e ∈ s.g.edges → e ≠ (a, n) → e ∈ g'.edges := fun e h hne => (List.mem_erase_of_ne hne).mpr h
    have ht' : ∀ x y, (x, y) ∈ g'.edges → TE (s.ty x) (s.ty y) := fun x y h => hi.typed x y (sub _ h)
    have hd' : ∀ x y, (x, y) ∈ g'.edges → ¬ s.dead x := fun x y h => hi.deadEmpty x y (sub _ h)
    refine ⟨ht', hd', ?_⟩
    refine drop_filed (g' := g') hi hf ht' hd' (fun x => ?_) (fun x m h => reach_erase hs h) (fun m ⟨y, hy, hr⟩ => ?_)
    · simp only [g', RcGraph.count]
      have := (List.erase_sublist (a := (a, n)) (l := s.g.edges)).countP_le (p := fun e : Nat × Nat => decide (e.2 = x))
      omega
    · rcases reach_erase hs hr with h | h
      · exact .inl ⟨y, hy, h⟩
      · exact .inr h
  | collect R S col buf' hq hS hc hb =>
    exact collect_inv hi hq hS hc hb

theorem CcRun.inv {s t : CcSt T} (hi : s.Inv TE) (r : CcRun TE s t) : t.Inv TE := by
  induction r with
  | refl => exact hi
  | step st _ ih => exact ih (st.inv hi)

/-- From the empty heap: whatever the program did, a collection of the
    whole buffer with no release in progress (a threshold run, or
    context end) leaves no garbage. -/
theorem run_collect_leaves_none {ty : Nat → T} {dead : Nat → Prop} {s : CcSt T}
    (r : CcRun TE { g := { edges := [], ext := fun _ => 0 }, ty := ty, dead := dead, buf := [] } s)
    (hq : Quiet s.g) {R S : List Nat} {col : Nat → Bool}
    (hS : ∀ x, x ∈ S ↔ ∃ r, r ∈ R ∧ Reach s.g r x) (hc : ∀ x, col x = true ↔ White s.g S x)
    (hR : ∀ r, r ∈ s.buf → r ∈ R) (buf' : List Nat) {m : Nat}
    (hm : 0 < (s.collected col buf').g.count m) : Live (s.collected col buf').g m :=
  collect_leaves_none (r.inv (CcSt.init_inv ty dead)) hq hS hc hR buf' hm

end B
