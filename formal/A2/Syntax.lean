module

@[expose] public section

/-
  A2 — the core calculus of NURL's ownership model: syntax.

  The calculus keeps exactly what docs/MEMORY.md §1–§2 reason about in
  single-threaded code without panics: owned `Vec`s whose buffers move when
  they grow (§2.10), moves and drop flags (§2.1, §7.6), borrows and views
  (§2.2, §2.10, §6.2), and the three parameter conventions `in`, `inout`
  and `sink` (§1).  A `String` is a `Vec` of bytes and `string_data` is a
  view of it, so strings need no constructs of their own.
-/

namespace A2

/-- Variables (bindings).  A function's own variables are renamed apart
    from its caller's when it is called (`Semantics.lean`). -/
abbrev Var := Nat

/-- A3.5b: what a closure's type says its environment may hold, and so where
    the closure may cross (docs/MEMORY.md §6.5).  The environment's type is
    not part of a closure's type, so the type carries this instead; `pack`
    gives it from the captures' type (`Cross.Fits`), and a call through the
    closure does not read it.  The four are ordered, each holding less, and a
    closure may be taken at a class above its own (`Cross.Le`, `RhsT.moveUp`):

  * `any`  — anything: views, and bindings captured by name (what A2's
             closures are);
  * `send` — no view and no binding by name: an owned environment that
             depends on nothing of the thread that made it, so the closure
             may move to another thread (Send; a cell share in it crosses
             only by the crossing check, `SendCheck`): a spawn's argument,
             and (A3.5's second cut) a lock's payload or a channel's
             element, every value going into which faces the check;
  * `sync` — also no cell share (a library handle is not Sync), so several
             threads may hold it at once: an `Arc`'s payload.  Its code
             changes nothing it captured: a call through it hands its code
             the environment lent (`Implements`: `inp`, and no change through
             a borrow), and the one call whose code changes the environment
             (A2-envhand, `StmtT.callcE`: handed over) types only at `send`
             or `any`, through an owner; what else it may change is a binding
             captured by name, which `send` already excludes;
  * `bare` — also no share at all.  A3.1's first cut asked it of a
             slice's element (`Ty.ok (slice t)`); since A3.2's second cut a
             lock or a channel no longer needs it, and since A3.1's slices of
             shares a slice does not either: no rule asks for it now. -/
inductive Cross where
  | any
  | send
  | sync
  | bare
  | dropd  -- Agora #609: the environment may hold destructor values; it holds no views and no
           -- cell shares (as `sync`'s), and crosses nowhere: no subsumption reaches it
           -- (`Cross.Le`), and what crosses owns no destructor value
  | lent   -- AGORA-1319: the environment may hold views and bindings by name, as `any`'s,
           -- but owns nothing (`Ty.lentEnv`: numbers, views and such packages only), so a
           -- copy of the package (`Rhs.dup`, nurlc's `nurl_closure_clone`) is a second owner
           -- of no memory; it crosses nowhere, and no subsumption reaches it or leaves it
deriving DecidableEq, Repr

/-- The environment may hold views and bindings by name. -/
@[simp] def Cross.views : Cross → Bool
  | .any => true
  | .lent => true
  | _ => false

/-- The environment may hold a cell share (a library handle). -/
@[simp] def Cross.cells : Cross → Bool
  | .any => true
  | .send => true
  | _ => false

/-- The environment may hold a share (an `Arc`, a lock, a cell). -/
@[simp] def Cross.shares : Cross → Bool
  | .bare => false
  | .lent => false
  | _ => true

/-- Agora #609: the environment may hold destructor values: the closure's
    drop runs code (its drop method), so it is a destructor value itself. -/
@[simp] def Cross.drops : Cross → Bool
  | .dropd => true
  | _ => false

/-- Types.  `vec t` is an owned, growable buffer of `t` (a `Vec`, or a
    `String` when `t` is a byte).  `slice t` is a view of such a buffer
    (`slice_from_vec`, `string_data`, a raw `s` that does not own its
    text). -/
inductive Ty where
  | int
  | vec (t : Ty)
  | slice (t : Ty)
  | prod (a b : Ty)   -- a struct value: its fields, nested in pairs (inline, no allocation)
  | sum (a b : Ty)    -- an enum value: one of two payloads, tagged (inline); `Option t` is `sum int t`
  | fn (ms : List Nat) (q : Cross)
                        -- a closure or a trait object: code with an environment it owns; method `j`
                        -- has the interface `ms[j]` (a function of the program whose first parameter
                        -- is the receiver); the environment's type is not part of the type, what it
                        -- may hold is (A3.5b: `q`, where the closure may cross)
  | arc (t : Ty)      -- A3.1: a share of a counted block whose payload, a `t`, is frozen
  | lk (t : Ty)       -- A3.2: a share of a lock block (`Locked`) whose payload is a `t`
  | cell (t : Ty)     -- A3.5: a share of a library handle's state (a `PNCounter`, a `TcpConn`, a
                      -- `Cell`): a lock block whose payload, a `t`, the library changes in place
                      -- through any share; Send, not Sync
  | dtor (f : Nat) (t : Ty)  -- A2-drop.3: a `t` whose drop first runs the program's function `f`
                             -- (its `% Drop`, DtorOK); the destructor is on the type, so every
                             -- drop of such a value runs it, wherever the value went
  | rguard (u : Ty)  -- A3.3, Agora #837: a read guard of an `RwLocked` whose payload is a `u`
                     -- (`rw_read`'s, nurlc's `RGuard`): an `arc` share (`Val.arc`) of a view
                     -- block of type `prod (lk u) u` (`ArcBlk`), which lends the lock's payload
                     -- in place; `% NotSend`, so no value that crosses or is shared holds one
                     -- (`Ty.hasGuard`)
  /-- AGORA-1187: a recursive enum (`mus`) or struct (`mup`): `sum a b` or
      `prod a b` in which `rv` stands for the type itself.  A value of it is
      a value of its unfolding (`Ty.undtor`: each `rv` replaced by the type),
      so it is a transparent wrapper, as a destructor type is.  `Ty.ok`
      admits one only of plain data (numbers, `Vec`s, structs and enums of
      them) whose `rv` lies under a `Vec`, so every unfolding is one heap
      node deeper and a value of it is a finite tree (nurlc's `% Json`). -/
  | mus (a b : Ty)
  | mup (a b : Ty)
  /-- AGORA-1187: the recursive type around it (`mus`, `mup`); no value has
      this type of its own. -/
  | rv
deriving DecidableEq, Repr

/-- AGORA-1187: `rv` replaced by `s` (not under an inner recursive type,
    whose `rv` is its own). -/
def Ty.inst : Ty → Ty → Ty
  | .int, _ => .int
  | .vec t, s => .vec (t.inst s)
  | .slice t, s => .slice (t.inst s)
  | .prod a b, s => .prod (a.inst s) (b.inst s)
  | .sum a b, s => .sum (a.inst s) (b.inst s)
  | .fn ms q, _ => .fn ms q
  | .arc t, s => .arc (t.inst s)
  | .lk t, s => .lk (t.inst s)
  | .cell t, s => .cell (t.inst s)
  | .dtor f t, s => .dtor f (t.inst s)
  | .rguard t, s => .rguard (t.inst s)
  | .mus a b, _ => .mus a b
  | .mup a b, _ => .mup a b
  | .rv, s => s

/-- AGORA-1187: every `rv` lies under a `Vec` (a heap node). -/
def Ty.guardR : Ty → Bool
  | .rv => false
  | .vec _ => true
  | .prod a b => a.guardR && b.guardR
  | .sum a b => a.guardR && b.guardR
  | _ => true

/-- AGORA-1187: plain data of a recursive type's body: numbers, `Vec`s,
    structs and enums of them, and `rv`. -/
def Ty.plainR : Ty → Bool
  | .int => true
  | .rv => true
  | .vec t => t.plainR
  | .prod a b => a.plainR && b.plainR
  | .sum a b => a.plainR && b.plainR
  -- (another recursive type inside, of plain data, its `rv` its own)
  | .mus a b => a.plainR && b.plainR && a.guardR && b.guardR
  | .mup a b => a.plainR && b.plainR && a.guardR && b.guardR
  | _ => false

/-- A `Vec` type: a value of it is one node, so a root of it has no part at
    its top but that node, and what is reached `.inner` lies strictly inside
    the node's elements (`Edit.inEff`). -/
def Ty.isVec : Ty → Bool
  | .vec _ => true
  | _ => false

theorem Ty.isVec_eq {t : Ty} (h : t.isVec = true) : ∃ u, t = .vec u := by
  cases t <;> simp [Ty.isVec] at h ⊢

/-- AGORA-1319: an environment of a `lent` package (`Cross.lent`): it owns no
    memory, holding only numbers, views (slices) and other `lent` packages,
    in structs and enums of them; no buffer (`vec`), no share, no destructor
    value, no read guard. A value of it has no address of its own
    (`WFv.ids_nil_of_lentEnv`), so a copy of it owns nothing twice. -/
def Ty.lentEnv : Ty → Bool
  | .int => true
  | .slice t => t.lentEnv
  | .prod a b => a.lentEnv && b.lentEnv
  | .sum a b => a.lentEnv && b.lentEnv
  | .fn _ q => q == .lent
  | _ => false

/-- Does a value of this type hold views (so that storing one into a
    container makes the container depend on what is viewed)? -/
def Ty.holdsView : Ty → Bool
  | .int => false
  | .vec t => t.holdsView
  | .slice _ => true
  | .prod a b => a.holdsView || b.holdsView
  | .sum a b => a.holdsView || b.holdsView
  | .fn _ q => q.views  -- what the environment holds is not part of the type; A3.5b: what
                         -- it may hold is
  -- AGORA-1179: a share views nothing outside its block: its payload holds
  -- no view, or only views of itself (`Ty.ok`, `MInv.blocks`)
  | .arc _ => false
  | .lk t => t.holdsView
  | .cell t => t.holdsView
  | .dtor _ t => t.holdsView
  | .rguard t => t.holdsView
  | .mus a b => a.holdsView || b.holdsView
  | .mup a b => a.holdsView || b.holdsView
  | .rv => false

/-- May a value of this type hold a closure that holds bindings by name (or
    views)?  A3.5b: a Send closure (`fn ms q`, `q` not `any`) holds neither, so
    a value of a type that answers `false` may still hold one. -/
def Ty.hasFn : Ty → Bool
  | .int => false
  | .vec t => t.hasFn
  | .slice t => t.hasFn
  | .prod a b => a.hasFn || b.hasFn
  | .sum a b => a.hasFn || b.hasFn
  -- (AGORA-1319: a `lent` closure holds views but captures nothing by name)
  | .fn _ q => q == .any
  | .arc _ => false  -- AGORA-1179: an `Arc`'s payload holds no such closure (`Ty.ok`)
  | .lk t => t.hasFn
  | .cell t => t.hasFn
  | .dtor _ t => t.hasFn
  | .rguard t => t.hasFn
  | .mus a b => a.hasFn || b.hasFn
  | .mup a b => a.hasFn || b.hasFn
  | .rv => false

/-- A3.1: may a value of this type hold a share (an `Arc`)?  A closure's
    environment may, unless its type says it holds none (A3.5b: `bare`). -/
def Ty.hasArc : Ty → Bool
  | .int => false
  | .vec t => t.hasArc
  | .slice t => t.hasArc
  | .prod a b => a.hasArc || b.hasArc
  | .sum a b => a.hasArc || b.hasArc
  | .fn _ q => q.shares
  | .arc _ => true
  | .lk _ => true
  | .cell _ => true
  | .dtor _ t => t.hasArc
  | .rguard _ => true
  | .mus a b => a.hasArc || b.hasArc
  | .mup a b => a.hasArc || b.hasArc
  | .rv => false

/-- A3.5: may a value of this type hold a cell share (a library handle whose
    copies are one state)?  A closure's environment may, unless its type says
    it holds none (A3.5b: `sync`, `bare`).  This is the Sync question: such a
    handle is not Sync, so no `Arc` payload holds one.  A3.5's second cut: a
    lock share answers `false` whatever its payload holds.  A lock's payload
    is the lock's, reached by one thread at a time, and every value going
    into it faces the crossing check, so `Locked T` is Sync when `T` is Send
    (docs/MEMORY.md §6.5: a Sync marker vouches for the container, and its
    value faces the Send question, h358). -/
def Ty.hasCell : Ty → Bool
  | .int => false
  | .vec t => t.hasCell
  | .slice t => t.hasCell
  | .prod a b => a.hasCell || b.hasCell
  | .sum a b => a.hasCell || b.hasCell
  | .fn _ q => q.cells
  | .arc t => t.hasCell
  | .lk _ => false
  | .cell _ => true
  | .dtor _ t => t.hasCell
  | .rguard t => t.hasCell
  | .mus a b => a.hasCell || b.hasCell
  | .mup a b => a.hasCell || b.hasCell
  | .rv => false

/-- A3.3, Agora #837: a read guard's type (`ArcBlk`: its share, and no
    other, names a view). -/
def Ty.isGuard : Ty → Bool
  | .rguard _ => true
  | _ => false

/-- A3.3, Agora #837: may a value of this type hold a read guard (`Ty.rguard`),
    at any depth: in a field, an element, a payload of a share it holds
    (an `Arc`'s, a lock's, a cell's), or a closure's environment?  A guard is
    `% NotSend` (nurlc's `RGuard`, `stdlib/std/rwlock.nu`), so no value that
    crosses or is shared holds one: a lock's, a cell's or a channel's payload
    (`Ty.ok`'s `lk` and `cell` cases), an `Arc`'s (its `arc` case), a module
    global (`Ty.ok` of its type, which `GlobsOK` asks) and a closure's
    environment of every class but `any` (`Cross.Fits`: a closure that may
    hold one is of class `any`, which crosses nowhere and goes into no
    lock or `Arc`; a `dropd` one holds none either, so a closure of the
    dropping class may go into a lock or an `Arc`, as nurlc lets a closure
    holding a `% Drop` value).  A local binding may hold one.  (The model
    is stricter than nurlc, which asks `% NotSend` only where a value
    crosses: a spawn, a channel's send; here no lock's, cell's or `Arc`'s
    payload and no global holds a guard, even one kept on its thread.) -/
def Ty.hasGuard : Ty → Bool
  | .int => false
  | .vec t => t.hasGuard
  | .slice t => t.hasGuard
  | .prod a b => a.hasGuard || b.hasGuard
  | .sum a b => a.hasGuard || b.hasGuard
  | .fn _ q => q.views
  | .arc t => t.hasGuard
  | .lk t => t.hasGuard
  | .cell t => t.hasGuard
  | .dtor _ t => t.hasGuard
  | .rguard _ => true
  | .mus a b => a.hasGuard || b.hasGuard
  | .mup a b => a.hasGuard || b.hasGuard
  | .rv => false

theorem Ty.isGuard_of_hasGuard {t : Ty} (h : t.hasGuard = false) : t.isGuard = false := by
  cases t <;> simp_all [Ty.hasGuard, Ty.isGuard]

/-- A2-drop.3: the type under every destructor wrapper; a destructor
    type's values are those of the type it wraps. -/
def Ty.undtor : Ty → Ty
  | .dtor _ t => t.undtor
  -- (AGORA-1187: a recursive type's values are its unfolding's)
  | .mus a b => .sum (a.inst (.mus a b)) (b.inst (.mus a b))
  | .mup a b => .prod (a.inst (.mup a b)) (b.inst (.mup a b))
  | t => t

/-- AGORA-2256: the type of the field at a path: `false` the first of a
    pair, `true` the second (a struct of three fields is a pair of the first
    and a pair of the rest). -/
def Ty.fieldAt : List Bool → Ty → Option Ty
  | [], t => some t
  | b :: p, t => match t.undtor with
    | .prod a c => Ty.fieldAt p (if b then c else a)
    | _ => none

theorem Ty.fieldAt_undtor {b : Bool} {p : List Bool} {τ t : Ty} (h : Ty.fieldAt (b :: p) τ = some t) :
    ∃ a c, τ.undtor = .prod a c ∧ Ty.fieldAt p (if b then c else a) = some t := by
  unfold Ty.fieldAt at h
  split at h
  · rename_i a c hp; exact ⟨a, c, hp, h⟩
  · cases h

theorem Ty.undtor_ne (τ : Ty) (f : Nat) (t : Ty) : τ.undtor ≠ .dtor f t := by
  induction τ with
  | dtor _ _ ih => exact ih
  | _ => intro h; cases h

@[simp] theorem Ty.undtor_dtor (f : Nat) (t : Ty) : (Ty.dtor f t).undtor = t.undtor := rfl

/-- AGORA-1187: under its wrappers a type is no recursive type (one unfolds). -/
theorem Ty.undtor_ne_mus (τ : Ty) (a b : Ty) : τ.undtor ≠ .mus a b := by
  induction τ with
  | dtor _ _ ih => exact ih
  | _ => intro h; cases h
theorem Ty.undtor_ne_mup (τ : Ty) (a b : Ty) : τ.undtor ≠ .mup a b := by
  induction τ with
  | dtor _ _ ih => exact ih
  | _ => intro h; cases h

/-- A3.4, Agora #755: `τ` is a channel share of `s`: a lock share whose
    payload is the queue and the closed flag, `prod (vec s) int`, or that
    struct under a destructor type of its own (`Ty.dtor g (prod (vec s)
    int)`, `g` its glue: nurlc's `ChImpl A`, a struct whose drop glue drops
    the queue), the form a channel of destructor values takes (a lock's
    payload is no struct holding a drained `Vec` with no glue, `Ty.lkPay`). -/
def Ty.ChanOf (τ s : Ty) : Prop := ∃ t, τ = .lk t ∧ t.undtor = .prod (.vec s) .int

theorem Ty.chanOf_plain (s : Ty) : (Ty.lk (.prod (.vec s) .int)).ChanOf s := ⟨_, rfl, rfl⟩

/-- Agora #755: a type of a channel's payload's shape (`prod (vec s) int`). -/
def Ty.isChan : Ty → Bool
  | .prod (.vec _) .int => true
  | _ => false

/-- AGORA-1187: does `rv` occur (not under an inner recursive type)? -/
def Ty.hasRv : Ty → Bool
  | .rv => true
  | .vec t => t.hasRv
  | .slice t => t.hasRv
  | .prod a b => a.hasRv || b.hasRv
  | .sum a b => a.hasRv || b.hasRv
  | .arc t => t.hasRv
  | .lk t => t.hasRv
  | .cell t => t.hasRv
  | .dtor _ t => t.hasRv
  | .rguard t => t.hasRv
  | _ => false

/-- AGORA-1187: `rv` where it counts for what a type views or holds of
    closures: not inside a share, whose payload views nothing outside its
    block (AGORA-1179: `Ty.holdsView` and `Ty.hasFn` of `.arc _`). -/
def Ty.hasRvV : Ty → Bool
  | .rv => true
  | .vec t => t.hasRvV
  | .slice t => t.hasRvV
  | .prod a b => a.hasRvV || b.hasRvV
  | .sum a b => a.hasRvV || b.hasRvV
  | .arc _ => false
  | .lk t => t.hasRvV
  | .cell t => t.hasRvV
  | .dtor _ t => t.hasRvV
  | .rguard t => t.hasRvV
  | _ => false

/-! AGORA-1187: what a type may hold, through `rv` replaced by `s`: what it
    holds of its own, and what `s` holds where `rv` was. -/
theorem Ty.holdsView_inst (t s : Ty) : (t.inst s).holdsView = (t.holdsView || (t.hasRvV && s.holdsView)) := by
  induction t <;> simp_all [Ty.inst, Ty.holdsView, Ty.hasRvV] <;> grind
theorem Ty.hasFn_inst (t s : Ty) : (t.inst s).hasFn = (t.hasFn || (t.hasRvV && s.hasFn)) := by
  induction t <;> simp_all [Ty.inst, Ty.hasFn, Ty.hasRvV] <;> grind
theorem Ty.hasArc_inst (t s : Ty) : (t.inst s).hasArc = (t.hasArc || (t.hasRv && s.hasArc)) := by
  induction t <;> simp_all [Ty.inst, Ty.hasArc, Ty.hasRv] <;> grind
-- (a cell share's: a lock's payload is not asked, so only one way round)
theorem Ty.hasCell_inst_le (t s : Ty) (h : (t.inst s).hasCell = true) : t.hasCell = true ∨ s.hasCell = true := by
  induction t <;> simp_all [Ty.inst, Ty.hasCell] <;> grind
theorem Ty.hasCell_inst_ge (t s : Ty) (h : t.hasCell = true) : (t.inst s).hasCell = true := by
  induction t <;> simp_all [Ty.inst, Ty.hasCell] <;> grind
theorem Ty.hasGuard_inst (t s : Ty) : (t.inst s).hasGuard = (t.hasGuard || (t.hasRv && s.hasGuard)) := by
  induction t <;> simp_all [Ty.inst, Ty.hasGuard, Ty.hasRv] <;> grind

/-- What an unfolding holds is what the recursive type holds: `a` and `b`
    hold it, or the type, where `rv` was, holds it, which is `a` and `b`
    again. -/
theorem Ty.unfold_or {pa pb ra rb : Bool} :
    ((pa || (ra && (pa || pb))) || (pb || (rb && (pa || pb)))) = (pa || pb) := by
  cases pa <;> cases pb <;> cases ra <;> cases rb <;> rfl

theorem Ty.holdsView_undtor (τ : Ty) : τ.undtor.holdsView = τ.holdsView := by
  induction τ with
  | dtor _ _ ih => exact ih
  | mus a b => simp only [Ty.undtor, Ty.holdsView, Ty.holdsView_inst]; exact Ty.unfold_or
  | mup a b => simp only [Ty.undtor, Ty.holdsView, Ty.holdsView_inst]; exact Ty.unfold_or
  | _ => rfl

/-- A field of a type that holds no views holds none. -/
theorem Ty.fieldAt_noView : ∀ {p : List Bool} {τ t : Ty}, Ty.fieldAt p τ = some t → τ.holdsView = false →
    t.holdsView = false
  | [], _, _, h, hv => by cases h; exact hv
  | b :: p, τ, t, h, hv => by
    obtain ⟨a, c, hty, h'⟩ := Ty.fieldAt_undtor h
    rw [← Ty.holdsView_undtor, hty] at hv
    simp only [Ty.holdsView, Bool.or_eq_false_iff] at hv
    cases b
    · exact Ty.fieldAt_noView (p := p) h' hv.1
    · exact Ty.fieldAt_noView (p := p) h' hv.2

theorem Ty.hasGuard_undtor (τ : Ty) : τ.undtor.hasGuard = τ.hasGuard := by
  induction τ with
  | dtor _ _ ih => exact ih
  | mus a b => simp only [Ty.undtor, Ty.hasGuard, Ty.hasGuard_inst]; exact Ty.unfold_or
  | mup a b => simp only [Ty.undtor, Ty.hasGuard, Ty.hasGuard_inst]; exact Ty.unfold_or
  | _ => rfl

theorem Ty.hasArc_undtor (τ : Ty) : τ.undtor.hasArc = τ.hasArc := by
  induction τ with
  | dtor _ _ ih => exact ih
  | mus a b => simp only [Ty.undtor, Ty.hasArc, Ty.hasArc_inst]; exact Ty.unfold_or
  | mup a b => simp only [Ty.undtor, Ty.hasArc, Ty.hasArc_inst]; exact Ty.unfold_or
  | _ => rfl

theorem Ty.hasFn_undtor (τ : Ty) : τ.undtor.hasFn = τ.hasFn := by
  induction τ with
  | dtor _ _ ih => exact ih
  | mus a b => simp only [Ty.undtor, Ty.hasFn, Ty.hasFn_inst]; exact Ty.unfold_or
  | mup a b => simp only [Ty.undtor, Ty.hasFn, Ty.hasFn_inst]; exact Ty.unfold_or
  | _ => rfl

theorem Ty.unfold_cell {pa pb qa qb : Bool} (h1 : qa = true → pa = true ∨ (pa || pb) = true)
    (h2 : qb = true → pb = true ∨ (pa || pb) = true) (h3 : pa = true → qa = true)
    (h4 : pb = true → qb = true) : (qa || qb) = (pa || pb) := by
  cases pa <;> cases pb <;> cases qa <;> cases qb <;> simp_all

theorem Ty.hasCell_undtor (τ : Ty) : τ.undtor.hasCell = τ.hasCell := by
  induction τ with
  | dtor _ _ ih => exact ih
  | mus a b =>
    simp only [Ty.undtor, Ty.hasCell]
    exact Ty.unfold_cell (Ty.hasCell_inst_le a _) (Ty.hasCell_inst_le b _)
      (Ty.hasCell_inst_ge a _) (Ty.hasCell_inst_ge b _)
  | mup a b =>
    simp only [Ty.undtor, Ty.hasCell]
    exact Ty.unfold_cell (Ty.hasCell_inst_le a _) (Ty.hasCell_inst_le b _)
      (Ty.hasCell_inst_ge a _) (Ty.hasCell_inst_ge b _)
  | _ => rfl

/-- AGORA-1187: in a recursive type's case of an induction over a value
    (`WFv.mus`, `ValOK.mus`, ...), the hypothesis is of the type's unfolding:
    what it may hold is the type's (`Ty.holdsView_undtor`, ...). -/
macro "mu_ih" : tactic => `(tactic| try simp only [Ty.holdsView_undtor, Ty.hasFn_undtor,
  Ty.hasArc_undtor, Ty.hasCell_undtor, Ty.hasGuard_undtor] at *)

/-- A type that holds no share holds no cell share. -/
theorem Ty.hasCell_of_hasArc {t : Ty} (h : t.hasArc = false) : t.hasCell = false := by
  induction t with
  | int => rfl
  | vec t ih => exact ih h
  | slice t ih => exact ih h
  | prod a b iha ihb =>
    simp only [Ty.hasArc, Bool.or_eq_false_iff] at h
    simp [Ty.hasCell, iha h.1, ihb h.2]
  | sum a b iha ihb =>
    simp only [Ty.hasArc, Bool.or_eq_false_iff] at h
    simp [Ty.hasCell, iha h.1, ihb h.2]
  | fn _ q => cases q <;> first | rfl | cases h
  | arc _ _ => cases h
  | lk _ _ => cases h
  | cell _ _ => cases h
  | dtor _ t ih => exact ih h
  | rguard _ _ => cases h
  | mus a b iha ihb =>
    simp only [Ty.hasArc, Bool.or_eq_false_iff] at h
    simp [Ty.hasCell, iha h.1, ihb h.2]
  | mup a b iha ihb =>
    simp only [Ty.hasArc, Bool.or_eq_false_iff] at h
    simp [Ty.hasCell, iha h.1, ihb h.2]
  | rv => rfl

/-- A3.6: does a value of this type synchronise itself, so that a module
    global set at start may hold it and every thread reach it?  A lock share
    does (`Locked`, `RwLocked`, `Mutex`, `Atomic` and `Channel` are all
    `lk _`), and so does an `Arc` whose payload holds no library handle (a
    cell share is not Sync, A3.5).  A cell share does not, nor does an owned
    tree (a `Vec` pushed from two threads through a global races: h263), nor
    (Agora #837) a read guard (`Ty.rguard`, `% NotSend`: its view is its
    thread's), and no share's payload holds one (`Ty.ok`'s `lk` and `arc`
    cases ask `!hasGuard`).  Until Agora #837 the guard's type was
    `arc (prod (lk u) u)`, which this admitted. -/
def Ty.sync : Ty → Bool
  | .lk _ => true
  | .arc t => !t.hasCell
  | _ => false

/-- A2-drop.3: a struct or an enum, what `% Drop` is on, or (Agora #609) a
    closure of the dropping class (a destructor type wraps one of these). -/
def Ty.isStruct : Ty → Bool
  | .prod _ _ => true
  | .sum _ _ => true
  | .fn _ q => q.drops   -- Agora #609: a closure whose drop runs code (its drop method)
  | _ => false

/-- A2-drop.3a: a value of this type runs a destructor when it is dropped:
    the type is, at its top, a destructor type.  (A struct holding one in a
    field runs it inside its drop glue, `Ty.holdsDtor`.) -/
def Ty.hasDtor : Ty → Bool
  | .dtor _ _ => true
  | _ => false

/-- A2-drop.3a: a value of this type, dropped whole, owns a destructor
    value: it is one (`hasDtor`), or a struct or an enum holding one in a
    field or a payload at any depth (A2-drop.3b: a destructor value two
    levels down, in a struct that is no destructor type of its own, is one
    too; and a `Vec` of them, which `Ty.ok` admits as a binding's own type,
    drained at its end, `Step.scopeDDrain`, or as a field or a payload,
    Agora #607).  Such a struct runs its
    fields' destructors in its drop glue, so it is bound as a destructor
    type itself, its glue its destructor (`letd`, which binds the `Vec`
    too): `letv` and `assign` take no owned value of such a type. -/
def Ty.holdsDtor : Ty → Bool
  | .dtor _ _ => true
  | .prod a b => a.holdsDtor || b.holdsDtor
  | .sum a b => a.holdsDtor || b.holdsDtor
  | .vec t => t.holdsDtor
  | .fn _ q => q.drops   -- Agora #609: a closure whose environment may hold one
  | .mus a b => a.holdsDtor || b.holdsDtor
  | .mup a b => a.holdsDtor || b.holdsDtor
  | _ => false

theorem Ty.hasDtor_of_holdsDtor {t : Ty} (h : t.holdsDtor = false) : t.hasDtor = false := by
  cases t <;> simp_all [Ty.holdsDtor, Ty.hasDtor]

@[simp] theorem Ty.hasDtor_dtor (f : Nat) (t : Ty) : (Ty.dtor f t).hasDtor = true := rfl

/-- A module global's type (`Ty.sync`: a lock or an `Arc` share) is no
    destructor type. -/
theorem Ty.hasDtor_of_sync {t : Ty} (h : t.sync = true) : t.hasDtor = false := by
  cases t <;> simp_all [Ty.sync, Ty.hasDtor]

theorem Ty.holdsDtor_of_sync {t : Ty} (h : t.sync = true) : t.holdsDtor = false := by
  cases t <;> simp_all [Ty.sync, Ty.holdsDtor]

theorem Ty.hasDtor_of_isStruct {t : Ty} (h : t.isStruct = true) : t.hasDtor = false := by
  cases t <;> simp_all [Ty.isStruct, Ty.hasDtor]

/-- A2-drop.3b: a value of this type owns no destructor value in its
    tree.  A view owns nothing; a share's payload lives in its block, not in
    the tree of what holds the share (A2-drop.3d), and a closure's
    environment holds none (A2-drop.3c, `Cross.Fits`) unless the closure is
    of the dropping class, which is a destructor value itself (Agora #609). -/
def Ty.dtorFree : Ty → Bool
  | .dtor _ _ => false
  | .vec t => t.dtorFree
  | .prod a b => a.dtorFree && b.dtorFree
  | .sum a b => a.dtorFree && b.dtorFree
  | .fn _ q => !q.drops
  | .mus a b => a.dtorFree && b.dtorFree
  | .mup a b => a.dtorFree && b.dtorFree
  | _ => true

/-- A2-drop.3b's drain: a `Vec` whose elements hold a destructor value
    (`.vec (.dtor f u)`, or since Agora #607 `.vec (Ty.nest n (.dtor f u))`,
    `Ty.dnest`). It is a binding's own type, or (`Ty.ok` admits it too as a
    struct's field or an enum's payload, which the struct's or the enum's
    glue hands to a `letd`, and as another such `Vec`'s element or a view's
    element, Agora #607, and (Agora #755) as an `Arc`'s, a lock's or a
    cell's payload, which the reap of the orphaned block hands to a
    destructor frame at its own type, `Step.reap`; a lock's check-out
    binding of one is given no other value, `StmtT.withLock`'s `hna`, and
    goes back into the block.  A channel's queue of them is a struct's field
    under the struct's glue, `Ty.ChanOf`). -/
def Ty.vecD : Ty → Bool
  | .vec t => !t.dtorFree
  | _ => false

@[simp] theorem Ty.vecD_int : Ty.int.vecD = false := rfl
@[simp] theorem Ty.vecD_vec (t : Ty) : (Ty.vec t).vecD = !t.dtorFree := rfl
@[simp] theorem Ty.vecD_slice (t : Ty) : (Ty.slice t).vecD = false := rfl
@[simp] theorem Ty.vecD_prod (a b : Ty) : (Ty.prod a b).vecD = false := rfl
@[simp] theorem Ty.vecD_sum (a b : Ty) : (Ty.sum a b).vecD = false := rfl
@[simp] theorem Ty.vecD_fn (ms : List Nat) (q : Cross) : (Ty.fn ms q).vecD = false := rfl
@[simp] theorem Ty.vecD_arc (t : Ty) : (Ty.arc t).vecD = false := rfl
@[simp] theorem Ty.vecD_lk (t : Ty) : (Ty.lk t).vecD = false := rfl
@[simp] theorem Ty.vecD_cell (t : Ty) : (Ty.cell t).vecD = false := rfl
@[simp] theorem Ty.vecD_dtor (f : Nat) (t : Ty) : (Ty.dtor f t).vecD = false := rfl

/-- Agora #607: the types a drained `Vec`'s elements may be: a destructor
    type, or a `Vec` of them in turn (a `Vec (Vec D)`, drained element by
    element, each inner `Vec` by a `letd` frame of its own). -/
def Ty.dnest : Ty → Bool
  | .dtor _ _ => true
  | .vec t => t.dnest
  | _ => false

/-- `n` `Vec`s around `u`: `Ty.nest 0 u = u`, `Ty.nest (n+1) u = vec (nest n u)`. -/
def Ty.nest : Nat → Ty → Ty
  | 0, u => u
  | n + 1, u => .vec (Ty.nest n u)

@[simp] theorem Ty.nest_zero (u : Ty) : Ty.nest 0 u = u := rfl
@[simp] theorem Ty.nest_succ (n : Nat) (u : Ty) : Ty.nest (n + 1) u = .vec (Ty.nest n u) := rfl
@[simp] theorem Ty.dnest_dtor (f : Nat) (t : Ty) : (Ty.dtor f t).dnest = true := rfl
@[simp] theorem Ty.dnest_vec (t : Ty) : (Ty.vec t).dnest = t.dnest := rfl

/-- A2-drop.3a: the destructor such a value runs reads views: a binding of
    this type must keep what its value views alive to its end (`Entry.arm`).
    Agora #782: so must one of a drained `Vec` of such values (`Ty.dnest`),
    whose elements' destructors read them where its frame drains it. -/
def Ty.dtorViews (t : Ty) : Bool := t.dnest && t.holdsView

/-- A type that holds no destructor value is armed by nothing. -/
theorem Ty.dtorViews_of_holdsDtor {t : Ty} (h : t.holdsDtor = false) : t.dtorViews = false := by
  have hn : ∀ t : Ty, t.holdsDtor = false → t.dnest = false := by
    intro t; induction t <;> simp_all [Ty.holdsDtor, Ty.dnest]
  simp [Ty.dtorViews, hn t h]

@[simp] theorem Ty.dtorViews_dtor (f : Nat) (t : Ty) : (Ty.dtor f t).dtorViews = t.holdsView := by
  simp [Ty.dtorViews, Ty.holdsView]

@[simp] theorem Ty.dtorViews_vec (t : Ty) : (Ty.vec t).dtorViews = t.dtorViews := by
  simp [Ty.dtorViews, Ty.holdsView]

/-- Agora #755 (`Locked D`): what a lock's or a cell's payload may own of
    destructor values: none, or it is one at its top (a `% Drop` struct or
    enum, or one with glue: `Ty.dtor f u`), or (`Locked (Vec D)`) a drained
    `Vec` of them at any depth (`Ty.dnest`, which contains the destructor
    type itself), that holds no cell share.  The cell rule keeps the reap's
    no-cell premise true of every value of the type, so an orphaned block of
    it is always reaped, at its own type (a `Vec` drained by the reap's
    frame).  Agora #803: it may hold `arc` and lock shares (nurlc's `Locked
    Conn`, `% Drop Conn` holding an `Arc Pool`).  Its give-back's crossing
    check (`GiveCheck`) could fail only if the value reached a read guard
    (nurlc's check, counting handle blocks only, never fails there, and
    nurlc refuses a guard only where it crosses, `% NotSend RGuard`); since
    Agora #837 `Ty.ok` refuses a guard in every lock's payload (it asks
    `!hasGuard`, stricter than nurlc for a guard kept on its thread): a typed
    check-out's give-back passes it (`A3.LockDtorWitness.giveCheck_typed`),
    and the defensive `Step.scopeLPD`, which hands a value failing it to a
    destructor frame, never fires from a typed reachable configuration
    (`A3.reach_no_scopeLPD`).  Until Agora #803 it
    asked `!t.hasArc`, which kept that check unfailable. -/
def Ty.lkPay (t : Ty) : Bool := t.dtorFree || (t.dnest && !t.hasCell)

/-- Agora #804 (`RwLocked D`): a read guard's view type, `prod (lk u) u`: the
    type of a view block, a share of the lock block and its payload, which
    the view reads in place and owns none of (`Blk.tree_view`: a view's tree
    is empty, so no sweep frees anything of it, and it is never an orphan to
    be, `Cand`).  Its payload `u` is a lock's (`Ty.lkPay`) that holds no cell
    share (the Sync question, A3.5).  The read guard, a share of the view, is
    of type `Ty.rguard u` (Agora #837; before, `arc (prod (lk u) u)`, which
    a genuine `Arc` of a pair of a lock and its payload's type shares), and
    `Ty.ok` admits it even where `u` is a destructor value. -/
def Ty.rview : Ty → Bool
  | .prod (.lk u) u' => decide (u = u') && u.lkPay && !u.hasCell
  | _ => false

/-- A read guard's view type is `prod (lk u) u`, of a lock payload holding no
    cell share. -/
theorem Ty.rview_shape {t : Ty} (h : t.rview = true) :
    ∃ u, t = .prod (.lk u) u ∧ u.lkPay = true ∧ u.hasCell = false := by
  unfold Ty.rview at h
  split at h
  · rename_i u u'
    simp only [Bool.and_eq_true, decide_eq_true_eq, Bool.not_eq_true'] at h
    obtain ⟨⟨rfl, h1⟩, h2⟩ := h
    exact ⟨u, rfl, h1, h2⟩
  · cases h

theorem Ty.rview_mk {u : Ty} (h1 : u.lkPay = true) (h2 : u.hasCell = false) :
    (Ty.prod (.lk u) u).rview = true := by
  simp [Ty.rview, h1, h2]

/-- A3.1, A3.3: a share of type `τ` lends a `t` (`arc_get`, `RhsT.arcGet`):
    an `Arc`'s payload, or (Agora #837) a read guard's view, `prod (lk u) u`
    (the lock's share and its payload, which `rguard_get` reads the second
    field of). -/
def Ty.Lends (τ t : Ty) : Prop := τ = .arc t ∨ ∃ u, τ = .rguard u ∧ t = .prod (.lk u) u

theorem Ty.Lends.ne_int {τ t : Ty} (h : τ.Lends t) : τ ≠ .int := by
  rcases h with rfl | ⟨_, rfl, _⟩ <;> simp

theorem Ty.Lends.ne_dtor {τ t : Ty} (h : τ.Lends t) (f : Nat) (u : Ty) : τ ≠ .dtor f u := by
  rcases h with rfl | ⟨_, rfl, _⟩ <;> simp

/-- AGORA-1408: the views a value of this type stores are all of elements
    that hold no views (a raw string, a slice of numbers): one level, so a
    slice of them, read element by element, lends views whose own elements
    need no dependency. A closure's environment is flat whatever its class
    (`Cross.Fits`), so a closure type is flat. -/
def Ty.viewsFlat : Ty → Bool
  | .int => true
  | .vec t => t.viewsFlat
  | .slice t => !t.holdsView
  | .prod a b => a.viewsFlat && b.viewsFlat
  | .sum a b => a.viewsFlat && b.viewsFlat
  | .fn _ _ => true
  | .arc _ => true
  | .lk t => t.viewsFlat
  | .cell t => t.viewsFlat
  | .dtor _ t => t.viewsFlat
  | .rguard t => t.viewsFlat
  -- (a recursive type is flat where it holds no views: its unfolding,
  -- read through `rv`, is the type again)
  | .mus a b => !(a.holdsView || b.holdsView)
  | .mup a b => !(a.holdsView || b.holdsView)
  | .rv => true

attribute [simp] Ty.viewsFlat

/-- A type that holds no views is flat. -/
theorem Ty.viewsFlat_of_noView : ∀ {t : Ty}, t.holdsView = false → t.viewsFlat = true
  | .int, _ => rfl
  | .vec t, h => Ty.viewsFlat_of_noView (t := t) h
  | .slice _, h => by simp [Ty.holdsView] at h
  | .prod a b, h => by
    simp only [Ty.holdsView, Bool.or_eq_false_iff] at h
    simp [Ty.viewsFlat, Ty.viewsFlat_of_noView h.1, Ty.viewsFlat_of_noView h.2]
  | .sum a b, h => by
    simp only [Ty.holdsView, Bool.or_eq_false_iff] at h
    simp [Ty.viewsFlat, Ty.viewsFlat_of_noView h.1, Ty.viewsFlat_of_noView h.2]
  | .fn _ _, _ => rfl
  | .arc _, _ => rfl
  | .lk t, h => Ty.viewsFlat_of_noView (t := t) h
  | .cell t, h => Ty.viewsFlat_of_noView (t := t) h
  | .dtor _ t, h => Ty.viewsFlat_of_noView (t := t) h
  | .rguard t, h => Ty.viewsFlat_of_noView (t := t) h
  | .mus a b, h => by simpa [Ty.viewsFlat, Ty.holdsView] using h
  | .mup a b, h => by simpa [Ty.viewsFlat, Ty.holdsView] using h
  | .rv, _ => rfl

/-- Plain data holds no view. -/
theorem Ty.noView_of_plainR : ∀ {t : Ty}, t.plainR = true → t.holdsView = false
  | .int, _ => rfl
  | .rv, _ => rfl
  | .vec t, h => Ty.noView_of_plainR (t := t) (by simpa [Ty.plainR] using h)
  | .prod a b, h => by
    simp only [Ty.plainR, Bool.and_eq_true] at h
    simp [Ty.holdsView, Ty.noView_of_plainR h.1, Ty.noView_of_plainR h.2]
  | .sum a b, h => by
    simp only [Ty.plainR, Bool.and_eq_true] at h
    simp [Ty.holdsView, Ty.noView_of_plainR h.1, Ty.noView_of_plainR h.2]
  | .mus a b, h => by
    simp only [Ty.plainR, Bool.and_eq_true] at h
    simp [Ty.holdsView, Ty.noView_of_plainR h.1.1.1, Ty.noView_of_plainR h.1.1.2]
  | .mup a b, h => by
    simp only [Ty.plainR, Bool.and_eq_true] at h
    simp [Ty.holdsView, Ty.noView_of_plainR h.1.1.1, Ty.noView_of_plainR h.1.1.2]
  | .slice _, h => by simp [Ty.plainR] at h
  | .fn _ _, h => by simp [Ty.plainR] at h
  | .arc _, h => by simp [Ty.plainR] at h
  | .lk _, h => by simp [Ty.plainR] at h
  | .cell _, h => by simp [Ty.plainR] at h
  | .dtor _ _, h => by simp [Ty.plainR] at h
  | .rguard _, h => by simp [Ty.plainR] at h

/-- Plain data holds no view, so it is flat. -/
theorem Ty.viewsFlat_of_plainR {t : Ty} (h : t.plainR = true) : t.viewsFlat = true :=
  Ty.viewsFlat_of_noView (Ty.noView_of_plainR h)

/-- AGORA-1408: a type that is no slice of view-holding elements, the one
    well-formed type that is not flat (`Ty.ok_viewsFlat`): what a struct or
    enum literal asks of its fields. -/
def Ty.sliceFlat : Ty → Bool
  | .slice s => !s.holdsView
  | _ => true

@[simp] theorem Ty.sliceFlat_slice (t : Ty) : (Ty.slice t).sliceFlat = !t.holdsView := rfl
@[simp] theorem Ty.sliceFlat_int : Ty.int.sliceFlat = true := rfl
@[simp] theorem Ty.sliceFlat_vec (t : Ty) : (Ty.vec t).sliceFlat = true := rfl
@[simp] theorem Ty.sliceFlat_prod (a b : Ty) : (Ty.prod a b).sliceFlat = true := rfl
@[simp] theorem Ty.sliceFlat_sum (a b : Ty) : (Ty.sum a b).sliceFlat = true := rfl
@[simp] theorem Ty.sliceFlat_fn (ms : List Nat) (q : Cross) : (Ty.fn ms q).sliceFlat = true := rfl
@[simp] theorem Ty.sliceFlat_arc (t : Ty) : (Ty.arc t).sliceFlat = true := rfl
@[simp] theorem Ty.sliceFlat_lk (t : Ty) : (Ty.lk t).sliceFlat = true := rfl
@[simp] theorem Ty.sliceFlat_cell (t : Ty) : (Ty.cell t).sliceFlat = true := rfl
@[simp] theorem Ty.sliceFlat_dtor (f : Nat) (t : Ty) : (Ty.dtor f t).sliceFlat = true := rfl
@[simp] theorem Ty.sliceFlat_rguard (t : Ty) : (Ty.rguard t).sliceFlat = true := rfl
@[simp] theorem Ty.sliceFlat_mus (a b : Ty) : (Ty.mus a b).sliceFlat = true := rfl
@[simp] theorem Ty.sliceFlat_mup (a b : Ty) : (Ty.mup a b).sliceFlat = true := rfl
@[simp] theorem Ty.sliceFlat_rv : Ty.rv.sliceFlat = true := rfl

/-- A2 types: a view's element type holds views only one level deep
    (`Ty.viewsFlat`, AGORA-1408: a slice of raw strings; a view of a
    container of views of views is left to A2, with the other aggregates
    that carry views).  (A3.1's first cut also asked it to hold no shares; A3.1's
    slices of shares lift that: a slice of `Arc`s, of locks, of library
    handles is typed, its elements lent as `vec_at` lends them.) -/
def Ty.ok : Ty → Bool
  | .int => true
  -- (A2-drop.3b: a `Vec`'s elements hold no destructor value, or are of a
  -- destructor type themselves, or (Agora #607) drained `Vec`s in turn,
  -- `Ty.dnest`: a drained `Vec`, `Ty.vecD`, which a binding's own type may
  -- be, or (Agora #607) a struct's field or an enum's payload, which glue
  -- hands to such a binding: it is drained at its end, element by element, each
  -- running its destructor, `Step.scopeDDrain`; any other `Vec`'s drop
  -- releases its elements, which runs no code and releases no destructor
  -- value: a share's payload lives in its block, not in the tree of what
  -- holds the share, and the environment of a closure that does not drop
  -- holds none, 3c, 3d)
  -- (AGORA-1408: a part is no slice of view-holding elements, `Ty.sliceFlat`,
  -- so a part, itself well formed, is flat, `Ty.ok_flat`)
  | .vec t => t.ok && (t.dtorFree || t.dnest) && t.sliceFlat
  | .slice t => t.ok && t.sliceFlat && !t.hasFn
  | .prod a b => a.ok && b.ok && a.sliceFlat && b.sliceFlat
  | .sum a b => a.ok && b.ok && a.sliceFlat && b.sliceFlat
  | .fn _ _ => true
  -- (A2-drop.3d: a lock's or a cell's payload owns no destructor value, or
  -- (Agora #755, `Ty.lkPay`) is one at its top, or a drained `Vec` of them,
  -- that holds no cell share (Agora #803; before, no share) (a channel of
  -- them: its state under its glue): the
  -- check-out binding is given no other value in the body and goes back on a
  -- panic, and the orphaned block is reaped as an `Arc`'s.  Agora #610: an `Arc`'s payload may be a
  -- destructor value itself: the sweep that finds its block unreached marks
  -- it `dead` and the thread whose step it ends reaps it, `Mem.sweepD`,
  -- `Settle`; Agora #755: or a drained `Vec` of them, at any depth
  -- (`Ty.dnest`), which the reap hands to a destructor frame at its own type
  -- that drains it; a payload holding one in a field is still refused)
  -- (Agora #837: no payload of a share holds a read guard, `Ty.hasGuard`:
  -- a guard is `% NotSend`, nurlc's `RGuard`)
  -- A3.1: a payload holds no views and no closure that may; AGORA-1179: or,
  -- of a type that holds no destructor value, only views of itself
  -- (`MInv.blocks` carries which: `arc_new` of an owner whose views are its
  -- own)
  | .arc t => t.ok && !t.hasFn && (!t.holdsView || t.dtorFree) && !t.hasGuard && (t.dtorFree || t.dnest) &&
      t.sliceFlat
  | .lk t => t.ok && !t.holdsView && !t.hasGuard && t.lkPay  -- A3.2: nor does a lock's (it is Send); A3.2's
                                   -- second cut: it may hold `arc` and lock shares; A3.5's second cut:
                                   -- and cell shares, each value going in past the crossing check
  | .cell t => t.ok && !t.holdsView && !t.hasGuard && t.lkPay  -- A3.5: a cell's payload is a lock's (A3.5's
                                     -- second cut: shares in it too, each going in past the crossing check)
  | .dtor _ t => t.isStruct && t.ok  -- A2-drop.3: `% Drop` is on a struct or an enum
  -- (A3.3, Agora #804, #837: a read guard of a lock's payload, `(lk u).ok`,
  -- that holds no cell share, Sync's question, as readers read it at once;
  -- it may be a destructor value, which the view reads in place: `Ty.rview`
  -- of the view's type `prod (lk u) u`)
  | .rguard u => u.ok && !u.holdsView && !u.hasGuard && u.lkPay && !u.hasCell
  -- (AGORA-1187: a recursive type of plain data, its `rv` under a `Vec`)
  | .mus a b => a.plainR && b.plainR && a.guardR && b.guardR
  | .mup a b => a.plainR && b.plainR && a.guardR && b.guardR
  | .rv => false

/-- AGORA-1408: a well-formed type that is no slice of view-holding
    elements is flat: what `Ty.ok` asks of each part (`Ty.sliceFlat`) is
    flatness, the part being well formed. -/
theorem Ty.ok_flat : ∀ {t : Ty}, t.ok = true → t.sliceFlat = true → t.viewsFlat = true
  | .int, _, _ => rfl
  | .vec t, h, _ => by
    simp only [Ty.ok, Bool.and_eq_true] at h; simp only [Ty.viewsFlat]; exact Ty.ok_flat h.1.1 h.2
  | .slice s, _, hs => by simpa [Ty.sliceFlat, Ty.viewsFlat] using hs
  | .prod a b, h, _ => by
    simp only [Ty.ok, Bool.and_eq_true] at h
    simp only [Ty.viewsFlat, Bool.and_eq_true]; exact ⟨Ty.ok_flat h.1.1.1 h.1.2, Ty.ok_flat h.1.1.2 h.2⟩
  | .sum a b, h, _ => by
    simp only [Ty.ok, Bool.and_eq_true] at h
    simp only [Ty.viewsFlat, Bool.and_eq_true]; exact ⟨Ty.ok_flat h.1.1.1 h.1.2, Ty.ok_flat h.1.1.2 h.2⟩
  | .fn _ _, _, _ => rfl
  | .arc _, _, _ => rfl
  | .lk t, h, _ => by
    simp only [Ty.ok, Bool.and_eq_true, Bool.not_eq_true'] at h
    simp only [Ty.viewsFlat]; exact Ty.viewsFlat_of_noView h.1.1.2
  | .cell t, h, _ => by
    simp only [Ty.ok, Bool.and_eq_true, Bool.not_eq_true'] at h
    simp only [Ty.viewsFlat]; exact Ty.viewsFlat_of_noView h.1.1.2
  | .dtor _ t, h, _ => by
    simp only [Ty.ok, Bool.and_eq_true] at h
    simp only [Ty.viewsFlat]
    refine Ty.ok_flat h.2 ?_
    have := h.1; cases t <;> simp_all [Ty.isStruct, Ty.sliceFlat]
  | .rguard u, h, _ => by
    simp only [Ty.ok, Bool.and_eq_true, Bool.not_eq_true'] at h
    simp only [Ty.viewsFlat]; exact Ty.viewsFlat_of_noView h.1.1.1.2
  | .mus a b, h, _ => by
    have hp : (Ty.mus a b).plainR = true := by simpa [Ty.ok, Ty.plainR] using h
    exact Ty.viewsFlat_of_plainR hp
  | .mup a b, h, _ => by
    have hp : (Ty.mup a b).plainR = true := by simpa [Ty.ok, Ty.plainR] using h
    exact Ty.viewsFlat_of_plainR hp
  | .rv, h, _ => by simp [Ty.ok] at h

/-- ... and a flat type is no slice of view-holding elements. -/
theorem Ty.sliceFlat_of_flat {t : Ty} (h : t.viewsFlat = true) : t.sliceFlat = true := by
  cases t <;> simp_all [Ty.sliceFlat, Ty.viewsFlat]

@[simp] theorem Ty.dtorFree_int : Ty.int.dtorFree = true := rfl
@[simp] theorem Ty.dtorFree_slice (t : Ty) : (Ty.slice t).dtorFree = true := rfl
@[simp] theorem Ty.dtorFree_fn (ms : List Nat) (q : Cross) : (Ty.fn ms q).dtorFree = !q.drops := rfl
@[simp] theorem Ty.dtorFree_arc (t : Ty) : (Ty.arc t).dtorFree = true := rfl
@[simp] theorem Ty.dtorFree_lk (t : Ty) : (Ty.lk t).dtorFree = true := rfl
@[simp] theorem Ty.dtorFree_cell (t : Ty) : (Ty.cell t).dtorFree = true := rfl
@[simp] theorem Ty.dtorFree_dtor (f : Nat) (t : Ty) : (Ty.dtor f t).dtorFree = false := rfl
@[simp] theorem Ty.dtorFree_vec (t : Ty) : (Ty.vec t).dtorFree = t.dtorFree := rfl
@[simp] theorem Ty.dtorFree_prod (a b : Ty) : (Ty.prod a b).dtorFree = (a.dtorFree && b.dtorFree) := rfl
@[simp] theorem Ty.dtorFree_sum (a b : Ty) : (Ty.sum a b).dtorFree = (a.dtorFree && b.dtorFree) := rfl
/-- A type holds a destructor value exactly when it is not free of one. -/
theorem Ty.holdsDtor_eq_not_free (t : Ty) : t.holdsDtor = !t.dtorFree := by
  induction t with
  | prod a b iha ihb => simp [Ty.holdsDtor, iha, ihb, Bool.not_and]
  | sum a b iha ihb => simp [Ty.holdsDtor, iha, ihb, Bool.not_and]
  | vec t ih => simp [Ty.holdsDtor, ih]
  | fn _ q => simp [Ty.holdsDtor, Ty.dtorFree]
  | mus a b iha ihb => simp [Ty.holdsDtor, Ty.dtorFree, iha, ihb, Bool.not_and]
  | mup a b iha ihb => simp [Ty.holdsDtor, Ty.dtorFree, iha, ihb, Bool.not_and]
  | _ => rfl

/-- AGORA-1187: what `rv` replaced owns a destructor value only where the
    type or what replaced `rv` owns one. -/
theorem Ty.dtorFree_inst_le (t s : Ty) (h : (t.inst s).dtorFree = false) :
    t.dtorFree = false ∨ s.dtorFree = false := by
  induction t <;> simp_all [Ty.inst, Ty.dtorFree] <;> grind

/-- AGORA-1187: a type that owns no destructor value unfolds to one that owns
    none either. -/
theorem Ty.dtorFree_undtor {t : Ty} (h : t.dtorFree = true) : t.undtor.dtorFree = true := by
  cases t with
  | mus a b | mup a b =>
    simp only [Ty.undtor, Ty.dtorFree, Bool.and_eq_true] at h ⊢
    constructor <;>
    · refine (Bool.eq_false_or_eq_true _).elim id fun hf => ?_
      rcases Ty.dtorFree_inst_le _ _ hf with hf | hf <;> simp_all [Ty.dtorFree]
  | _ => simp_all [Ty.undtor, Ty.dtorFree]

/-- AGORA-1187: plain data owns no destructor value. -/
theorem Ty.dtorFree_of_plainR {t : Ty} (h : t.plainR = true) : t.dtorFree = true := by
  induction t <;> simp_all [Ty.plainR, Ty.dtorFree]

/-- AGORA-1187: plain data with `rv` replaced by a well-formed type that owns
    no destructor value is well formed and owns none. -/
theorem Ty.inst_plain_ok {t s : Ty} (hp : t.plainR = true) (hs : s.ok = true) (hsd : s.dtorFree = true)
    (hsf : s.viewsFlat = true) :
    (t.inst s).ok = true ∧ (t.inst s).dtorFree = true ∧ (t.inst s).viewsFlat = true := by
  induction t with
  | int => exact ⟨rfl, rfl, rfl⟩
  | rv => exact ⟨hs, hsd, hsf⟩
  | vec t ih =>
    obtain ⟨h1, h2, h3⟩ := ih (by simpa [Ty.plainR] using hp)
    simp [Ty.inst, Ty.ok, Ty.viewsFlat, h1, h2, h3, Ty.sliceFlat_of_flat h3]
  | prod a b iha ihb =>
    simp only [Ty.plainR, Bool.and_eq_true] at hp
    obtain ⟨h1, h2, h5⟩ := iha hp.1; obtain ⟨h3, h4, h6⟩ := ihb hp.2
    simp [Ty.inst, Ty.ok, Ty.viewsFlat, h1, h2, h3, h4, h5, h6, Ty.sliceFlat_of_flat h5,
      Ty.sliceFlat_of_flat h6]
  | sum a b iha ihb =>
    simp only [Ty.plainR, Bool.and_eq_true] at hp
    obtain ⟨h1, h2, h5⟩ := iha hp.1; obtain ⟨h3, h4, h6⟩ := ihb hp.2
    simp [Ty.inst, Ty.ok, Ty.viewsFlat, h1, h2, h3, h4, h5, h6, Ty.sliceFlat_of_flat h5,
      Ty.sliceFlat_of_flat h6]
  | mus a b =>
    refine ⟨by simpa [Ty.inst, Ty.ok, Ty.plainR] using hp, Ty.dtorFree_of_plainR hp,
      by simpa [Ty.inst] using Ty.viewsFlat_of_plainR hp⟩
  | mup a b =>
    refine ⟨by simpa [Ty.inst, Ty.ok, Ty.plainR] using hp, Ty.dtorFree_of_plainR hp,
      by simpa [Ty.inst] using Ty.viewsFlat_of_plainR hp⟩
  | _ => simp [Ty.plainR] at hp

theorem Ty.ok_prod {a b : Ty} (h : (Ty.prod a b).ok = true) : a.ok = true ∧ b.ok = true := by
  simp only [Ty.ok, Bool.and_eq_true] at h; exact h.1.1
theorem Ty.ok_sum {a b : Ty} (h : (Ty.sum a b).ok = true) : a.ok = true ∧ b.ok = true := by
  simp only [Ty.ok, Bool.and_eq_true] at h; exact h.1.1
/-- A struct or enum of well-formed parts, none a slice of view-holding
    elements, is well formed. -/
theorem Ty.ok_prod_mk {a b : Ty} (ha : a.ok = true) (hb : b.ok = true) (hfa : a.sliceFlat = true)
    (hfb : b.sliceFlat = true) : (Ty.prod a b).ok = true := by
  simp only [Ty.ok, ha, hb, hfa, hfb, Bool.and_self]
theorem Ty.ok_sum_mk {a b : Ty} (ha : a.ok = true) (hb : b.ok = true) (hfa : a.sliceFlat = true)
    (hfb : b.sliceFlat = true) : (Ty.sum a b).ok = true := by
  simp only [Ty.ok, ha, hb, hfa, hfb, Bool.and_self]
/-- AGORA-1408: a struct's fields, an enum's payloads, are of flat types. -/
theorem Ty.ok_prod_flat {a b : Ty} (h : (Ty.prod a b).ok = true) : a.viewsFlat = true ∧ b.viewsFlat = true := by
  simp only [Ty.ok, Bool.and_eq_true] at h; exact ⟨Ty.ok_flat h.1.1.1 h.1.2, Ty.ok_flat h.1.1.2 h.2⟩
theorem Ty.ok_sum_flat {a b : Ty} (h : (Ty.sum a b).ok = true) : a.viewsFlat = true ∧ b.viewsFlat = true := by
  simp only [Ty.ok, Bool.and_eq_true] at h; exact ⟨Ty.ok_flat h.1.1.1 h.1.2, Ty.ok_flat h.1.1.2 h.2⟩
theorem Ty.ok_slice {t : Ty} (h : (Ty.slice t).ok = true) : t.ok = true ∧ t.viewsFlat = true := by
  simp only [Ty.ok, Bool.and_eq_true] at h; exact ⟨h.1.1, Ty.ok_flat h.1.1 h.1.2⟩
/-- AGORA-1408: a slice's elements hold no closure that captures by name
    (what its elements hold is held through what the slice holds, which
    names no binding). -/
theorem Ty.ok_slice_noFn {t : Ty} (h : (Ty.slice t).ok = true) : t.hasFn = false := by
  simp only [Ty.ok, Bool.and_eq_true, Bool.not_eq_true'] at h; exact h.2
/-- AGORA-1179: the views an `Arc` payload of type `t` may hold: none, or,
    of a type that holds no closure and no destructor value, its own. -/
def Ty.PayViews (t : Ty) : Prop := t.hasFn = false ∧ (t.holdsView = false ∨ t.dtorFree = true)

/-- A type that holds no view holds no closure that may. -/
theorem Ty.noFn_of_noView {t : Ty} (h : t.holdsView = false) : t.hasFn = false := by
  induction t with
  | prod a b iha ihb =>
    simp only [Ty.holdsView, Bool.or_eq_false_iff] at h
    simp only [Ty.hasFn, iha h.1, ihb h.2, Bool.or_self]
  | sum a b iha ihb =>
    simp only [Ty.holdsView, Bool.or_eq_false_iff] at h
    simp only [Ty.hasFn, iha h.1, ihb h.2, Bool.or_self]
  | vec t ih => exact ih h
  | slice _ => cases h
  | fn _ q => cases q <;> simp_all [Ty.holdsView, Ty.hasFn]
  | lk t ih => exact ih h
  | cell t ih => exact ih h
  | dtor _ t ih => exact ih h
  | rguard t ih => exact ih h
  | mus a b iha ihb =>
    simp only [Ty.holdsView, Bool.or_eq_false_iff] at h
    simp only [Ty.hasFn, iha h.1, ihb h.2, Bool.or_self]
  | mup a b iha ihb =>
    simp only [Ty.holdsView, Bool.or_eq_false_iff] at h
    simp only [Ty.hasFn, iha h.1, ihb h.2, Bool.or_self]
  | _ => rfl

theorem Ty.PayViews.of_noView {t : Ty} (h : t.holdsView = false) : t.PayViews :=
  ⟨Ty.noFn_of_noView h, Or.inl h⟩

/-- AGORA-1408: an `Arc`'s payload is of a flat type. -/
theorem Ty.ok_arc_flat {t : Ty} (h : (Ty.arc t).ok = true) : t.viewsFlat = true := by
  simp only [Ty.ok, Bool.and_eq_true] at h; exact Ty.ok_flat h.1.1.1.1.1 h.2
theorem Ty.ok_arc {t : Ty} (h : (Ty.arc t).ok = true) : t.ok = true ∧ t.PayViews := by
  simp only [Ty.ok, Bool.and_eq_true, Bool.or_eq_true, Bool.not_eq_true'] at h
  exact ⟨h.1.1.1.1.1, h.1.1.1.1.2, h.1.1.1.2⟩
/-- A2-drop.3d, Agora #610: an `Arc`'s payload owns no destructor value, or
    is one at its top, or (Agora #755) a drained `Vec` of them at any depth
    (`Ty.dnest`).  (Agora #804 added a third case, a read guard's view
    `prod (lk u) u`, `Ty.rview`, while the guard was an `arc` share; since
    Agora #837 it is a type of its own, `Ty.rguard`.) -/
theorem Ty.ok_arc_dtor {t : Ty} (h : (Ty.arc t).ok = true) :
    t.dtorFree = true ∨ t.dnest = true := by
  simp only [Ty.ok, Bool.and_eq_true, Bool.not_eq_true', Bool.or_eq_true] at h
  exact h.1.2
/-- Agora #837: an `Arc`'s payload holds no read guard (`% NotSend`). -/
theorem Ty.ok_arc_guard {t : Ty} (h : (Ty.arc t).ok = true) : t.hasGuard = false := by
  simp only [Ty.ok, Bool.and_eq_true, Bool.not_eq_true'] at h; exact h.1.1.2
theorem Ty.ok_lk {t : Ty} (h : (Ty.lk t).ok = true) : t.ok = true ∧ t.holdsView = false := by
  simp only [Ty.ok, Bool.and_eq_true, Bool.not_eq_true'] at h; exact h.1.1
/-- A2-drop.3d: a lock's payload owns no destructor value, or (Agora #755)
    is one at its top that holds no cell share (Agora #803). -/
theorem Ty.ok_lk_pay {t : Ty} (h : (Ty.lk t).ok = true) : t.lkPay = true := by
  simp only [Ty.ok, Bool.and_eq_true, Bool.not_eq_true'] at h; exact h.2
/-- Agora #837: a lock's payload holds no read guard (`% NotSend`: a value
    going into a lock may go to another thread). -/
theorem Ty.ok_lk_guard {t : Ty} (h : (Ty.lk t).ok = true) : t.hasGuard = false := by
  simp only [Ty.ok, Bool.and_eq_true, Bool.not_eq_true'] at h; exact h.1.2
theorem Ty.ok_cell {t : Ty} (h : (Ty.cell t).ok = true) : t.ok = true ∧ t.holdsView = false := by
  simp only [Ty.ok, Bool.and_eq_true, Bool.not_eq_true'] at h; exact h.1.1
/-- ... and so for a cell's. -/
theorem Ty.ok_cell_pay {t : Ty} (h : (Ty.cell t).ok = true) : t.lkPay = true := by
  simp only [Ty.ok, Bool.and_eq_true, Bool.not_eq_true'] at h; exact h.2
theorem Ty.ok_cell_guard {t : Ty} (h : (Ty.cell t).ok = true) : t.hasGuard = false := by
  simp only [Ty.ok, Bool.and_eq_true, Bool.not_eq_true'] at h; exact h.1.2
/-- A3.3, Agora #837: a read guard's payload type is a lock's (`(lk u).ok`)
    that holds no cell share. -/
theorem Ty.ok_rguard {u : Ty} (h : (Ty.rguard u).ok = true) :
    (Ty.lk u).ok = true ∧ u.hasCell = false := by
  simp only [Ty.ok, Bool.and_eq_true, Bool.not_eq_true'] at h ⊢
  exact ⟨h.1, h.2⟩
theorem Ty.ok_rguard_mk {u : Ty} (h : (Ty.lk u).ok = true) (hc : u.hasCell = false) :
    (Ty.rguard u).ok = true := by
  simp only [Ty.ok, Bool.and_eq_true, Bool.not_eq_true'] at h ⊢
  exact ⟨h, hc⟩
/-- A read guard's view type (`prod (lk u) u`) is well formed and a read
    view's (`Ty.rview`). -/
theorem Ty.ok_rguard_view {u : Ty} (h : (Ty.rguard u).ok = true) :
    (Ty.prod (.lk u) u).ok = true ∧ (Ty.prod (.lk u) u).rview = true := by
  obtain ⟨hl, hc⟩ := Ty.ok_rguard h
  refine ⟨?_, Ty.rview_mk (Ty.ok_lk_pay hl) hc⟩
  have h1 := (Ty.ok_lk hl).1
  have hv := (Ty.ok_lk hl).2
  have hf := Ty.sliceFlat_of_flat (Ty.viewsFlat_of_noView hv)
  simp only [Ty.ok, Bool.and_eq_true] at hl h1 ⊢
  exact ⟨⟨⟨hl, h1⟩, rfl⟩, hf⟩

/-- Agora #755: a lock's payload that owns a destructor value is one at its
    top or a drained `Vec` of them, and (Agora #803) holds no cell share. -/
theorem Ty.lkPay_dtor {t : Ty} (h : t.lkPay = true) (hd : t.dtorFree = false) :
    t.dnest = true ∧ t.hasCell = false := by
  simp only [Ty.lkPay, hd, Bool.false_or, Bool.and_eq_true, Bool.not_eq_true'] at h; exact h

theorem Ty.lkPay_of_free {t : Ty} (h : t.dtorFree = true) : t.lkPay = true := by
  simp [Ty.lkPay, h]

theorem Ty.lkPay_free_or_dnest {t : Ty} (h : t.lkPay = true) : t.dtorFree = true ∨ t.dnest = true := by
  simp only [Ty.lkPay, Bool.or_eq_true, Bool.and_eq_true] at h
  exact h.imp id (fun h => h.1)

/-- A type that owns no destructor value is no `Vec` of destructor values. -/
theorem Ty.vecD_of_dtorFree {t : Ty} (h : t.dtorFree = true) : t.vecD = false := by
  cases t <;> simp_all [Ty.vecD, Ty.dtorFree]

theorem Ty.ok_vec_elem {t : Ty} (h : (Ty.vec t).ok = true) : t.ok = true := by
  simp only [Ty.ok, Bool.and_eq_true] at h; exact h.1.1
/-- AGORA-1408: a `Vec`'s elements are of a flat type. -/
theorem Ty.ok_vec_flat {t : Ty} (h : (Ty.vec t).ok = true) : t.viewsFlat = true := by
  simp only [Ty.ok, Bool.and_eq_true] at h; exact Ty.ok_flat h.1.1 h.2
/-- A2-drop.3b's drain: a `Vec`'s elements own no destructor value, or are of
    a destructor type, or (Agora #607) are drained `Vec`s in turn
    (`Ty.dnest`). -/
theorem Ty.ok_vec_free {t : Ty} (h : (Ty.vec t).ok = true) : t.dtorFree = true ∨ t.dnest = true := by
  simp only [Ty.ok, Bool.and_eq_true, Bool.or_eq_true] at h; exact h.1.2
/-- A destructor type, or a `Vec` of them at any depth, owns a destructor value. -/
theorem Ty.dtorFree_of_dnest {t : Ty} (h : t.dnest = true) : t.dtorFree = false := by
  induction t with
  | vec t ih => simpa [Ty.dnest, Ty.dtorFree] using ih (by simpa [Ty.dnest] using h)
  | dtor => rfl
  | _ => simp [Ty.dnest] at h
/-- A `Vec` whose element type is no destructor type and no drained `Vec`
    has elements that own none (A2-drop.3b part 1's reading). -/
theorem Ty.ok_vec_free_of {t : Ty} (h : (Ty.vec t).ok = true) (hd : t.dnest = false) : t.dtorFree = true := by
  rcases Ty.ok_vec_free h with h' | h'
  · exact h'
  · rw [hd] at h'; cases h'
theorem Ty.ok_vec_mk {t : Ty} (h : t.ok = true) (hf : t.dtorFree = true) (hv : t.viewsFlat = true) :
    (Ty.vec t).ok = true := by
  simp [Ty.ok, h, hf, Ty.sliceFlat_of_flat hv]
/-- Agora #607: a `Vec` of drained elements is well formed. -/
theorem Ty.ok_vec_mkD {t : Ty} (h : t.ok = true) (hd : t.dnest = true) (hv : t.viewsFlat = true) :
    (Ty.vec t).ok = true := by
  simp [Ty.ok, h, hd, Ty.sliceFlat_of_flat hv]
/-- A drained element type (`Ty.dnest`) of a well-formed `Vec` is a nest of
    `Vec`s around one destructor type. -/
theorem Ty.dnest_shape {t : Ty} (h : t.dnest = true) : ∃ n f u, t = Ty.nest n (.dtor f u) := by
  induction t with
  | vec t ih =>
    obtain ⟨n, f, u, rfl⟩ := ih (by simpa [Ty.dnest] using h)
    exact ⟨n + 1, f, u, rfl⟩
  | dtor f u => exact ⟨0, f, u, rfl⟩
  | _ => simp [Ty.dnest] at h
@[simp] theorem Ty.dnest_nest (n f : Nat) (u : Ty) : (Ty.nest n (.dtor f u)).dnest = true := by
  induction n with
  | zero => rfl
  | succ n ih => simpa using ih
@[simp] theorem Ty.holdsView_nest (n : Nat) (u : Ty) : (Ty.nest n u).holdsView = u.holdsView := by
  induction n with
  | zero => rfl
  | succ n ih => simpa [Ty.holdsView] using ih
@[simp] theorem Ty.dtorViews_nest (n f : Nat) (t : Ty) :
    (Ty.nest n (.dtor f t)).dtorViews = t.holdsView := by
  simp [Ty.dtorViews, Ty.holdsView]

@[simp] theorem Ty.dtorFree_nest (n : Nat) (u : Ty) : (Ty.nest n u).dtorFree = u.dtorFree := by
  induction n with
  | zero => rfl
  | succ n ih => simpa using ih
@[simp] theorem Ty.holdsDtor_nest (n : Nat) (u : Ty) : (Ty.nest n u).holdsDtor = u.holdsDtor := by
  induction n with
  | zero => rfl
  | succ n ih => simpa [Ty.holdsDtor] using ih
@[simp] theorem Ty.hasFn_nest (n : Nat) (u : Ty) : (Ty.nest n u).hasFn = u.hasFn := by
  induction n with
  | zero => rfl
  | succ n ih => simpa [Ty.hasFn] using ih
@[simp] theorem Ty.vecD_nest_succ (n f : Nat) (u : Ty) : (Ty.nest (n + 1) (.dtor f u)).vecD = true := by
  simp [Ty.vecD]
/-- A nest of `Vec`s around `dtor f t` that is a destructor type is that one. -/
theorem Ty.nest_eq_dtor {n f g : Nat} {t u : Ty} (h : Ty.nest n (.dtor f t) = .dtor g u) : g = f := by
  cases n with
  | zero => cases h; rfl
  | succ n => cases h
@[simp] theorem Ty.hasCell_nest (n : Nat) (u : Ty) : (Ty.nest n u).hasCell = u.hasCell := by
  induction n with
  | zero => rfl
  | succ n ih => simpa [Ty.hasCell] using ih
@[simp] theorem Ty.hasArc_nest (n : Nat) (u : Ty) : (Ty.nest n u).hasArc = u.hasArc := by
  induction n with
  | zero => rfl
  | succ n ih => simpa [Ty.hasArc] using ih
/-- Agora #755: a nest of `Vec`s around a destructor type determines its
    depth, its destructor and the type under it. -/
theorem Ty.nest_dtor_inj {n n' f f' : Nat} {u u' : Ty}
    (h : Ty.nest n (.dtor f u) = Ty.nest n' (.dtor f' u')) : n = n' ∧ f = f' ∧ u = u' := by
  induction n generalizing n' with
  | zero => cases n' with
    | zero => cases h; exact ⟨rfl, rfl, rfl⟩
    | succ n' => cases h
  | succ n ih => cases n' with
    | zero => cases h
    | succ n' =>
      obtain ⟨h1, h2, h3⟩ := ih (Ty.vec.inj h)
      exact ⟨by rw [h1], h2, h3⟩
theorem Ty.nest_dtor_ne_int (n f : Nat) (u : Ty) : Ty.nest n (.dtor f u) ≠ .int := by
  cases n <;> simp
/-- Agora #755: a drained element type is exactly a nest of `Vec`s around a
    destructor type. -/
theorem Ty.dnest_iff {t : Ty} : t.dnest = true ↔ ∃ n f u, t = Ty.nest n (.dtor f u) :=
  ⟨Ty.dnest_shape, fun ⟨n, f, u, h⟩ => by rw [h]; exact Ty.dnest_nest n f u⟩

/-- Agora #607: the destructor at the core of a destructor type or of a nest
    of `Vec`s around one (`Ty.nest n (.dtor g t)`): what a call's result frame
    (`resFrame`) runs or drains with. -/
def Ty.dhead : Ty → Option Nat
  | .dtor g _ => some g
  | .vec t => t.dhead
  | _ => none

@[simp] theorem Ty.dhead_nest (n g : Nat) (t : Ty) : (Ty.nest n (.dtor g t)).dhead = some g := by
  induction n with
  | zero => rfl
  | succ n ih => simpa [Ty.dhead] using ih

theorem Ty.dhead_some {τ : Ty} {g : Nat} (h : τ.dhead = some g) : ∃ n t, τ = Ty.nest n (.dtor g t) := by
  induction τ with
  | vec t ih =>
    obtain ⟨n, u, rfl⟩ := ih (by simpa [Ty.dhead] using h)
    exact ⟨n + 1, u, rfl⟩
  | dtor g' u => simp [Ty.dhead] at h; subst h; exact ⟨0, u, rfl⟩
  | _ => simp [Ty.dhead] at h

/-- What a well-formed nest of `Vec`s holds at its core is well formed. -/
theorem Ty.ok_of_nest {n : Nat} {u : Ty} (h : (Ty.nest n u).ok = true) : u.ok = true := by
  induction n with
  | zero => exact h
  | succ n ih => exact ih (Ty.ok_vec_elem h)
/-- AGORA-1408: a well-formed type is flat, but for a slice itself: a slice
    whose elements hold views is a binding's own type, never a part of
    another value (`Ty.ok` asks each part to be flat). -/
theorem Ty.ok_viewsFlat {t : Ty} (h : t.ok = true) (hn : ∀ s, t ≠ .slice s) : t.viewsFlat = true :=
  Ty.ok_flat h (by cases t <;> first | rfl | exact absurd rfl (hn _))

/-- A nest of `Vec`s around a well-formed destructor type is well formed. -/
theorem Ty.ok_nest {n f : Nat} {u : Ty} (h : (Ty.dtor f u).ok = true) (hf : u.viewsFlat = true) :
    (Ty.nest n (.dtor f u)).ok = true := by
  induction n with
  | zero => exact h
  | succ n ih =>
    refine Ty.ok_vec_mkD ih (Ty.dnest_nest n f u) ?_
    clear ih; induction n with
    | zero => simpa [Ty.viewsFlat] using hf
    | succ n ih => simpa [Ty.viewsFlat] using ih

/-- A2-drop.3a: the type under a destructor is well formed when the
    destructor type is. -/
theorem Ty.ok_undtor {τ : Ty} (h : τ.ok = true) : τ.undtor.ok = true := by
  induction τ with
  | dtor _ _ ih => simp only [Ty.ok, Bool.and_eq_true] at h; exact ih h.2
  | mus a b =>
    have hp : (Ty.mus a b).plainR = true := by simpa [Ty.ok, Ty.plainR] using h
    have hd := Ty.dtorFree_of_plainR hp
    simp only [Ty.ok, Bool.and_eq_true] at h
    have hf := Ty.viewsFlat_of_plainR hp
    have h1 := Ty.inst_plain_ok h.1.1.1 (by simpa [Ty.ok] using h) hd hf
    have h2 := Ty.inst_plain_ok h.1.1.2 (by simpa [Ty.ok] using h) hd hf
    simp [Ty.undtor, Ty.ok, h1.1, h2.1, Ty.sliceFlat_of_flat h1.2.2, Ty.sliceFlat_of_flat h2.2.2]
  | mup a b =>
    have hp : (Ty.mup a b).plainR = true := by simpa [Ty.ok, Ty.plainR] using h
    have hd := Ty.dtorFree_of_plainR hp
    simp only [Ty.ok, Bool.and_eq_true] at h
    have hf := Ty.viewsFlat_of_plainR hp
    have h1 := Ty.inst_plain_ok h.1.1.1 (by simpa [Ty.ok] using h) hd hf
    have h2 := Ty.inst_plain_ok h.1.1.2 (by simpa [Ty.ok] using h) hd hf
    simp [Ty.undtor, Ty.ok, h1.1, h2.1, Ty.sliceFlat_of_flat h1.2.2, Ty.sliceFlat_of_flat h2.2.2]
  | _ => exact h

theorem Ty.undtor_ne_int_of {τ : Ty} {a b : Ty} (h : τ.undtor = .prod a b) : τ ≠ .int := by
  rintro rfl; cases h

theorem Ty.fieldAt_ne_int {p : List Bool} {τ t : Ty} (hp : p ≠ []) (h : Ty.fieldAt p τ = some t) : τ ≠ .int := by
  obtain ⟨b, p', rfl⟩ := List.exists_cons_of_ne_nil hp
  obtain ⟨_, _, h, _⟩ := Ty.fieldAt_undtor h
  exact Ty.undtor_ne_int_of h

theorem Ty.undtor_ne_int_of_sum {τ : Ty} {a b : Ty} (h : τ.undtor = .sum a b) : τ ≠ .int := by
  rintro rfl; cases h

/-- A type whose values own what they hold: a `Vec` or a struct.  Its
    binding is an owner (or borrows one). -/
def Ty.owning : Ty → Bool
  | .vec _ => true
  | .prod _ _ => true
  | .sum _ _ => true
  | .fn _ _ => true
  | .arc _ => true
  | .lk _ => true
  | .cell _ => true
  | .dtor _ _ => true
  | .rguard _ => true
  | .mus _ _ => true
  | .mup _ _ => true
  | .rv => true
  | _ => false

/-- AGORA-1528: a type whose value a whole borrow (`Rhs.borrow`) may lend: a
    `Vec`, or any owning type that holds no view and no closure. -/
def Ty.lendWhole : Ty → Bool
  | .vec _ => true
  | t => t.owning && !t.holdsView && !t.hasFn

theorem Ty.owning_of_lendWhole {t : Ty} (h : t.lendWhole = true) : t.owning = true := by
  cases t <;> simp_all [Ty.lendWhole, Ty.owning]

/-- ... and one that is no `Vec` holds no view. -/
theorem Ty.lendWhole_cases {t : Ty} (h : t.lendWhole = true) :
    (∃ u, t = .vec u) ∨ (t.owning = true ∧ t.holdsView = false ∧ t.hasFn = false) := by
  cases t <;> simp_all [Ty.lendWhole]

/-- An owning type is no slice. -/
theorem Ty.sliceFlat_of_owning {t : Ty} (h : t.owning = true) : t.sliceFlat = true := by
  cases t <;> simp_all [Ty.owning, Ty.sliceFlat]

theorem Ty.owning_of_isStruct {t : Ty} (h : t.isStruct = true) : t.owning = true := by
  cases t <;> simp_all [Ty.isStruct, Ty.owning]

/-- What an operation does to a container, ordered by what it ends.

  * `none`    — reads it;
  * `realloc` — may move its buffer (`vec_push`): ends views;
  * `dropIn`  — may change memory strictly inside its elements, its own
                buffer keeping its address and length (a change through
                `vec_at` of a `Vec` of `Vec`s): ends borrows of elements,
                and, when its elements hold views, what `drop` ends
                (AGORA-937);
  * `drop`    — may drop elements (`vec_pop`): ends views and borrows of
                elements;
  * `replace` — releases or replaces it (a move, `vec_free`, `=`, the end
                of its scope): ends everything. -/
inductive Eff where
  | none
  | realloc
  | dropIn
  | drop
  | replace
  /-- AGORA-374: a change strictly inside element `i` of a `Vec` root,
      through a borrow of that element (`Kind.innerAt i`): what `dropIn`
      ends, but a dependency strictly inside another element `j ≠ i`. -/
  | dropInAt (i : Nat)
  /-- AGORA-2256: a change inside the fields at the paths `ps` of a struct
      root (`false` the first of a pair, `true` the second): of one, through a
      borrow of that field (`Kind.fld p`), or (AGORA-2282) of several, the
      most a function does to an `inout` parameter: what `drop` ends, but a
      dependency inside a field apart from each of them (`apart`). -/
  | dropFld (ps : List (List Bool))
deriving DecidableEq, Repr

/-- AGORA-2256: two paths of fields part somewhere: neither field lies in the
    other. -/
def apart : List Bool → List Bool → Bool
  | a :: p, b :: q => a != b || apart p q
  | _, _ => false

theorem apart_self : ∀ p, apart p p = false
  | [] => rfl
  | a :: p => by simp [apart, apart_self p]

theorem apart_comm : ∀ p q, apart p q = apart q p
  | [], [] => rfl
  | [], _ :: _ => rfl
  | _ :: _, [] => rfl
  | a :: p, b :: q => by simp only [apart, apart_comm p q]; cases a <;> cases b <;> rfl

/-- Is the change inside one part that spares the others: an element by its
    index, or a field by its path (AGORA-2256)? -/
def Eff.isAt : Eff → Bool
  | .dropInAt _ => true
  | .dropFld _ => true
  | _ => false

@[simp] theorem Eff.isAt_none : Eff.none.isAt = false := rfl
@[simp] theorem Eff.isAt_realloc : Eff.realloc.isAt = false := rfl
@[simp] theorem Eff.isAt_dropIn : Eff.dropIn.isAt = false := rfl
@[simp] theorem Eff.isAt_drop : Eff.drop.isAt = false := rfl
@[simp] theorem Eff.isAt_replace : Eff.replace.isAt = false := rfl

/-- AGORA-2282: does each of the fields at `ps` lie in one of those at `qs`:
    does a path of `qs` start it? -/
def fldsIn (ps qs : List (List Bool)) : Bool := ps.all fun p => qs.any fun q => q.isPrefixOf p

theorem isPrefixOf_self : ∀ p : List Bool, p.isPrefixOf p = true
  | [] => rfl
  | a :: p => by simp [List.isPrefixOf, isPrefixOf_self p]

theorem isPrefixOf_trans : ∀ {p q r : List Bool}, p.isPrefixOf q = true → q.isPrefixOf r = true →
    p.isPrefixOf r = true
  | [], _, _, _, _ => by simp [List.isPrefixOf]
  | _ :: _, [], _, h, _ => by simp [List.isPrefixOf] at h
  | _ :: _, _ :: _, [], _, h => by simp [List.isPrefixOf] at h
  | a :: p, b :: q, c :: r, h1, h2 => by
    simp only [List.isPrefixOf, Bool.and_eq_true, beq_iff_eq] at h1 h2 ⊢
    exact ⟨h1.1.trans h2.1, isPrefixOf_trans h1.2 h2.2⟩

theorem fldsIn_refl (ps : List (List Bool)) : fldsIn ps ps = true := by
  simp only [fldsIn, List.all_eq_true, List.any_eq_true]
  exact fun p hp => ⟨p, hp, isPrefixOf_self p⟩

theorem fldsIn_trans {ps qs rs : List (List Bool)} (h1 : fldsIn ps qs = true) (h2 : fldsIn qs rs = true) :
    fldsIn ps rs = true := by
  simp only [fldsIn, List.all_eq_true, List.any_eq_true] at h1 h2 ⊢
  intro p hp
  obtain ⟨q, hq, hqp⟩ := h1 p hp
  obtain ⟨r, hr, hrq⟩ := h2 q hq
  exact ⟨r, hr, isPrefixOf_trans hrq hqp⟩

/-- A field apart from one that holds another is apart from that other. -/
theorem apart_of_prefix : ∀ {q p r : List Bool}, q.isPrefixOf p = true → apart q r = true → apart p r = true
  | [], _, _, _, h => by simp [apart] at h
  | _ :: _, [], _, h, _ => by simp [List.isPrefixOf] at h
  | _ :: _, _ :: _, [], _, h => by simp [apart] at h
  | a :: q, b :: p, c :: r, h1, h2 => by
    simp only [List.isPrefixOf, Bool.and_eq_true, beq_iff_eq] at h1
    simp only [apart, Bool.or_eq_true] at h2 ⊢
    exact h2.imp (fun h => h1.1 ▸ h) (apart_of_prefix h1.2)

/-- The order on effects: `a` ends no borrow `b` does not (`Eff.kills_mono`).
    `realloc` and `dropIn` are apart: one moves the buffer, the other
    changes what is inside its elements. -/
@[simp] def Eff.leb : Eff → Eff → Bool
  | .none, _ => true
  | _, .replace => true
  | .realloc, .realloc => true
  | .realloc, .drop => true
  | .dropIn, .dropIn => true
  | .dropIn, .drop => true
  | .drop, .drop => true
  | .dropInAt i, .dropInAt j => i == j
  | .dropInAt _, .dropIn => true
  | .dropInAt _, .drop => true
  | .dropFld ps, .dropFld qs => fldsIn ps qs
  | .dropFld _, .drop => true
  | _, _ => false

def Eff.le (a b : Eff) : Prop := a.leb b = true

instance (a b : Eff) : Decidable (Eff.le a b) := inferInstanceAs (Decidable (_ = true))

theorem Eff.le_refl (a : Eff) : a.le a := by cases a <;> simp [Eff.le, Eff.leb, fldsIn_refl]

theorem Eff.le_trans {a b c : Eff} (h1 : a.le b) (h2 : b.le c) : a.le c := by
  cases a <;> cases b <;> cases c <;> first
    | exact fldsIn_trans h1 h2
    | simp_all [Eff.le, Eff.leb]

theorem Eff.none_le (a : Eff) : Eff.none.le a := rfl

theorem Eff.le_replace (a : Eff) : a.le .replace := by cases a <;> rfl

/-- How a borrow reaches the memory of the binding it depends on.

  * `self`  — the binding's own handle (a cursor, a borrowed argument);
  * `inner` — something strictly inside its elements (`vec_at` of a
              `Vec` of `Vec`s, and every borrow taken from that);
  * `innerAt i` — AGORA-374: something strictly inside its element `i`
              (`vec_at` of an owned `Vec` at the number `i`, and every
              borrow taken from that): `inner`, but a change strictly
              inside another element leaves it (`Eff.dropInAt`);
  * `view`  — its own element buffer (`slice_from_vec`, `string_data`);
  * `name b t` — the binding itself, by name: a closure that captured it,
              as a binding of type `t`, and reads it (`b = none`) or
              changes it, at most by `b`, each time it runs.  It reaches no
              memory of its own;
  * `share`  — A3.1: memory inside the payload of a share the binding holds
              (`arc_get`, and every borrow taken from that).  A payload is
              frozen, so it ends as `inner` does: when elements are dropped
              or the binding is replaced.  No change through a borrow of
              this kind is allowed (`StmtT.editB`). -/
inductive Kind where
  | self
  | inner
  | innerAt (i : Nat)
  /-- AGORA-2256: in the field at path `p` of a struct root, its handle, its
      buffer or something inside. -/
  | fld (p : List Bool)
  | view
  | name (b : Eff) (t : Ty)
  | share
  | own
deriving DecidableEq, Repr

def Kind.isName : Kind → Bool
  | .name _ _ => true
  | _ => false

/-- AGORA-1180: a dependency whose value may lie in a payload its root
    reaches through shares (`Landed`): one through a share (`share`), or a
    view an owner's tree holds of itself (`own`), which a share inside the
    tree may carry into a payload (a literal whose own field is the `Arc`
    the view's buffer went into). -/
@[simp] def Kind.viaPay : Kind → Bool
  | .share => true
  | .own => true
  | _ => false

theorem Kind.viaPay_cases {k : Kind} (h : k.viaPay = true) : k = .share ∨ k = .own := by
  cases k <;> simp_all [Kind.viaPay]

theorem Kind.ne_share_of_viaPay {k : Kind} (h : k.viaPay ≠ true) : k ≠ .share := fun e => h (by rw [e]; rfl)

/-- AGORA-374: a dependency inside one element by its index. -/
def Kind.isIdx : Kind → Bool
  | .innerAt _ => true
  | .fld _ => true
  | _ => false

/-- AGORA-374: a kind with its index forgotten: inside an element, at
    whatever index (what a renaming puts in the caller's frame, which speaks
    of its roots in four memory ways: `allKinds`). -/
def Kind.coarse : Kind → Kind
  | .innerAt _ => .inner
  | .fld _ => .inner
  | k => k

/-- AGORA-2256: the way a dependency on an owner reaches it where the owner has
    become a part of another (a literal's field): a field of it is not at that
    path there, but strictly inside the new owner. Any other way is as it was. -/
def Kind.moved : Kind → Kind
  | .fld _ => .inner
  | k => k

@[simp] theorem Kind.moved_moved (k : Kind) : k.moved.moved = k.moved := by cases k <;> rfl
@[simp] theorem Kind.moved_isName (k : Kind) : k.moved.isName = k.isName := by cases k <;> rfl

theorem Kind.moved_viaPay' (k : Kind) : (k = .share ∨ k = .own) → k.moved = k := by
  rintro (rfl | rfl) <;> rfl

/-- AGORA-2256: a dependency on one field of its root, by its path. -/
def Kind.isFld : Kind → Bool
  | .fld _ => true
  | _ => false

@[simp] theorem Kind.isFld_fld (p : List Bool) : (Kind.fld p).isFld = true := rfl

theorem Kind.isFld_iff {k : Kind} (h : k.isFld = true) : ∃ p, k = .fld p := by
  cases k <;> first | exact ⟨_, rfl⟩ | cases h

@[simp] theorem Kind.moved_self : Kind.self.moved = .self := rfl
@[simp] theorem Kind.moved_inner : Kind.inner.moved = .inner := rfl
@[simp] theorem Kind.moved_view : Kind.view.moved = .view := rfl
@[simp] theorem Kind.moved_share : Kind.share.moved = .share := rfl
@[simp] theorem Kind.moved_own : Kind.own.moved = .own := rfl
@[simp] theorem Kind.moved_innerAt (i : Nat) : (Kind.innerAt i).moved = .innerAt i := rfl
@[simp] theorem Kind.moved_fld (p : List Bool) : (Kind.fld p).moved = .inner := rfl

theorem Kind.moved_ne_self {k : Kind} (h : k ≠ .self) : k.moved ≠ .self := by
  cases k <;> simp_all [Kind.moved]

@[simp] theorem Kind.moved_bound (k : Kind) : (match k.moved with | .name b _ => b | _ => Eff.none) =
    (match k with | .name b _ => b | _ => Eff.none) := by cases k <;> rfl

@[simp] theorem Kind.coarse_isName (k : Kind) : k.coarse.isName = k.isName := by cases k <;> rfl
@[simp] theorem Kind.coarse_isIdx (k : Kind) : k.coarse.isIdx = false := by cases k <;> rfl
@[simp] theorem Kind.coarse_coarse (k : Kind) : k.coarse.coarse = k.coarse := by cases k <;> rfl
theorem Kind.coarse_of_not_idx {k : Kind} (h : k.isIdx = false) : k.coarse = k := by cases k <;> simp_all [Kind.isIdx, Kind.coarse]

/-- What a dependency by name lets the closure holding it do to its binding. -/
def Kind.bound : Kind → Eff
  | .name b _ => b
  | _ => .none

/-- A dependency: the value is valid only while `root` is not changed in a
    way that ends borrows of this kind. -/
structure Dep where
  root : Var
  kind : Kind
deriving DecidableEq, Repr

/-- Does effect `e` on a container of element type with `hv` (holds views)
    end a borrow of kind `k`?  A container that holds views and gains or
    loses elements also ends borrows of its whole handle: what such a
    borrow may read out of it has changed (§2.10). -/
def Eff.kills (e : Eff) (hv : Bool) (k : Kind) : Bool :=
  match e, k with
  | .none, _ => false
  | .realloc, .view => true
  | .realloc, .inner => false
  | .realloc, .innerAt _ => true   -- AGORA-374: a push may be an insert's first step (`StmtT.insert`), which moves elements up one index; so may a callee's push through an `inout` bound
  | .realloc, .fld _ => true
  | .realloc, .share => false
  | .realloc, .own => true
  | .realloc, .self => hv
  | .dropIn, .self => hv
  | .dropIn, .view => hv
  | .dropInAt _, .self => hv
  | .dropInAt _, .view => hv
  | .dropInAt i, .innerAt j => hv || i == j   -- AGORA-1037: where elements hold views, as `.dropIn`
  | .dropFld _, .self => hv
  | .dropFld ps, .fld q => ps.any fun p => !apart p q   -- AGORA-2256: whatever the elements hold: a field apart is the value it was
  | .drop, .self => hv
  | .replace, _ => true
  | _, .name _ _ => false
  | .dropIn, _ => true
  | .dropInAt _, _ => true
  | .dropFld _, _ => true
  | .drop, _ => true

/-- AGORA-1179: a view of the holder's own tree (`.own`) ends at every
    change of the holder. -/
theorem Eff.kills_own {e : Eff} (h : e ≠ .none) (hv : Bool) : e.kills hv .own = true := by
  cases e <;> simp_all [Eff.kills]

/-- ... so whatever ends what lies inside it ends it too. -/
theorem Eff.kills_own_of_inner {e : Eff} {hv : Bool} (h : e.kills hv .inner = true) :
    e.kills hv .own = true :=
  Eff.kills_own (by rintro rfl; simp [Eff.kills] at h) hv

/-- Integer expressions.  They read but never move. -/
inductive Expr where
  | lit (n : Nat)
  | var (x : Var)
  | add (a b : Expr)
  | lt (a b : Expr)
  | dec (a : Expr)   -- `- a 1`, at least 0: a length's last index (AGORA-888)
  | len (x : Var)    -- `vec_len`
  | slen (x : Var)   -- `slice_len`
  | isl (x : Var)    -- an enum's tag: 1 for the first variant
  | any              -- AGORA-1030: a number the program computes and the model does
                     -- not track (the core IR's `c`): any value, so the model's runs
                     -- include every run of the program whatever its numbers
deriving DecidableEq, Repr

/-- Parameter conventions (§1).  An `inout` parameter carries the most the
    function may do to it — its summary. -/
inductive PMode where
  | inp
  | inout (b : Eff)
  | sink
deriving DecidableEq, Repr

/-- What a parameter lets the callee do to its argument: nothing, or what
    an `inout` bound allows (a `sink` takes it, which is not a change). -/
def PMode.bound : PMode → Eff
  | .inout b => b
  | _ => .none

/-- A3.5b: an environment of type `te`, with the bindings `cs` captured by
    name, holds no more than a closure's type says (`Cross`): a Send one holds
    no view and captures nothing by name, a Sync one also no cell share, a
    bare one no share at all.  A2-drop.3c: and, of any class but the
    dropping one (Agora #609), no destructor value: such a package's drop
    releases its environment running no code.  A package of the dropping
    class is a destructor value itself, dropped by its glue.  Agora #837: a
    package of every class but `any` holds no read guard (`Ty.hasGuard`;
    nurlc's `RGuard` is `% NotSend`, and so is a closure that captures one):
    a closure that holds one is of class `any`, which crosses nowhere (so a
    closure holding both a guard and a destructor value has no class and is
    refused, stricter than nurlc). -/
def Cross.Fits (q : Cross) (te : Ty) (cs : List (Var × PMode × Ty)) : Prop :=
  (q.views = false → te.holdsView = false ∧ cs = []) ∧
  (q.cells = false → te.hasCell = false) ∧
  (q.shares = false → te.hasArc = false) ∧
  (q.drops = false → te.holdsDtor = false) ∧
  (q.views = false → te.hasGuard = false) ∧
  -- AGORA-1319: a `lent` package's environment owns nothing, and it
  -- captures nothing by name
  (q = .lent → te.lentEnv = true ∧ cs = []) ∧
  -- AGORA-1408: what the environment views is of elements that hold no
  -- views, so a closure stays flat (`Ty.viewsFlat`) wherever it is held
  te.viewsFlat = true

/-- What fits reads of the captures is whether there are any, not their names. -/
theorem Cross.Fits.map {q : Cross} {te : Ty} {cs : List (Var × PMode × Ty)} (h : q.Fits te cs)
    (f : Var × PMode × Ty → Var × PMode × Ty) : q.Fits te (cs.map f) :=
  ⟨fun hq => ⟨(h.1 hq).1, by rw [(h.1 hq).2]; rfl⟩, h.2.1, h.2.2.1, h.2.2.2.1, h.2.2.2.2.1,
    fun hl => ⟨(h.2.2.2.2.2.1 hl).1, by rw [(h.2.2.2.2.2.1 hl).2]; rfl⟩, h.2.2.2.2.2.2⟩

/-- AGORA-1408: a package's environment is flat. -/
theorem Cross.Fits.flat {q : Cross} {te : Ty} {cs : List (Var × PMode × Ty)} (h : q.Fits te cs) :
    te.viewsFlat = true := h.2.2.2.2.2.2

/-- Agora #837: the environment of a package of a class that crosses holds
    no read guard. -/
theorem Cross.Fits.guard {q : Cross} {te : Ty} {cs : List (Var × PMode × Ty)} (h : q.Fits te cs)
    (hv : q.views = false) : te.hasGuard = false := h.2.2.2.2.1 hv

/-- AGORA-1319: a `lent` package's environment owns nothing. -/
theorem Cross.Fits.lent {te : Ty} {cs : List (Var × PMode × Ty)} (h : Cross.lent.Fits te cs) :
    te.lentEnv = true := (h.2.2.2.2.2.1 rfl).1

/-- AGORA-1319: ... and captures nothing by name. -/
theorem Cross.Fits.lent_cs {te : Ty} {cs : List (Var × PMode × Ty)} (h : Cross.lent.Fits te cs) :
    cs = [] := (h.2.2.2.2.2.1 rfl).2

theorem Cross.fits_any (te : Ty) (cs : List (Var × PMode × Ty)) (hd : te.holdsDtor = false)
    (hf : te.viewsFlat = true) : Cross.any.Fits te cs :=
  ⟨fun h => absurd h (by decide), fun h => absurd h (by decide), fun h => absurd h (by decide), fun _ => hd,
    fun h => absurd h (by decide), fun h => absurd h (by decide), hf⟩

/-- A3.5b's order on classes, by what an environment may hold: `bare`, `sync`,
    `send`, `any`, each holding more than the one before.  (`dropd`'s rank is
    not used: `Cross.Le` relates it to itself only.) -/
def Cross.rank : Cross → Nat
  | .bare => 0
  | .sync => 1
  | .send => 2
  | .any => 3
  | .dropd => 4
  | .lent => 5

/-- The classes `Cross.Le` relates only among themselves: `dropd` (Agora
    #609) and `lent` (AGORA-1319) each to itself, the four others in their
    order. -/
def Cross.tag : Cross → Nat
  | .dropd => 1
  | .lent => 2
  | _ => 0

theorem Cross.drops_eq_of_tag {q q' : Cross} (h : q.tag = q'.tag) : q.drops = q'.drops := by
  cases q <;> cases q' <;> simp_all [Cross.tag]

/-- A3.5b, subsumption: a closure of class `q` may be taken as one of class `q'`
    (`bare ≤ sync ≤ send ≤ any`; Agora #609: and of the same `drops`, so `dropd`
    is comparable to itself only).  Its environment then holds no more than `q'`
    says (`Cross.Fits.mono`), so the class only forgets where it may cross. -/
def Cross.Le (q q' : Cross) : Prop := q.rank ≤ q'.rank ∧ q.tag = q'.tag

instance (q q' : Cross) : Decidable (Cross.Le q q') := inferInstanceAs (Decidable (_ ∧ _))

theorem Cross.Le.refl (q : Cross) : q.Le q := ⟨Nat.le_refl _, rfl⟩

theorem Cross.Le.trans {q q' q'' : Cross} (h : q.Le q') (h' : q'.Le q'') : q.Le q'' :=
  ⟨Nat.le_trans h.1 h'.1, h.2.trans h'.2⟩

theorem Cross.le_any (q : Cross) (hd : q.drops = false) (hl : q ≠ .lent) : q.Le .any := by
  cases q <;> first | decide | exact absurd rfl hl | cases hd

theorem Cross.bare_le (q : Cross) (hd : q.drops = false) (hl : q ≠ .lent) : Cross.bare.Le q := by
  cases q <;> first | decide | exact absurd rfl hl | cases hd

/-- AGORA-1319: only `lent` is related to `lent`, either way. -/
theorem Cross.Le.lent_eq {q q' : Cross} (h : q.Le q') (hl : q = .lent ∨ q' = .lent) : q = q' := by
  cases q <;> cases q' <;> first | rfl | exact absurd h (by decide) | (rcases hl with hl | hl <;> cases hl)

/-- Only `any` is above `any`. -/
theorem Cross.Le.any_eq {q : Cross} (h : Cross.any.Le q) : q = .any := by
  cases q <;> first | rfl | exact absurd h (by decide)

/-- What a class says its environment holds none of, a class below it holds
    none of either. -/
theorem Cross.Le.views {q q' : Cross} (h : q.Le q') (h' : q'.views = false) : q.views = false := by
  cases q <;> cases q' <;> first | rfl | exact absurd h (by decide) | exact absurd h' (by decide)

theorem Cross.Le.cells {q q' : Cross} (h : q.Le q') (h' : q'.cells = false) : q.cells = false := by
  cases q <;> cases q' <;> first | rfl | exact absurd h (by decide) | exact absurd h' (by decide)

theorem Cross.Le.shares {q q' : Cross} (h : q.Le q') (h' : q'.shares = false) : q.shares = false := by
  cases q <;> cases q' <;> first | rfl | exact absurd h (by decide) | exact absurd h' (by decide)

/-- **Subsumption is sound for what a package holds**: an environment that fits
    a class fits every class above it. -/
theorem Cross.Fits.mono {q q' : Cross} {te : Ty} {cs : List (Var × PMode × Ty)} (h : q.Fits te cs)
    (hle : q.Le q') : q'.Fits te cs :=
  ⟨fun hv => h.1 (hle.views hv), fun hc => h.2.1 (hle.cells hc), fun hs => h.2.2.1 (hle.shares hs),
    fun hd => h.2.2.2.1 (by rw [Cross.drops_eq_of_tag hle.2]; exact hd),
    fun hv => h.2.2.2.2.1 (hle.views hv),
    fun hl => h.2.2.2.2.2.1 ((hle.lent_eq (.inr hl)).trans hl), h.2.2.2.2.2.2⟩

/-- A3.4: an `Atomic`'s operations (`stdlib/std/atomic.nu`), each one
    `nurl_atomic_i64_*` (`__ATOMIC_SEQ_CST`) on the word. -/
inductive AOp where
  | load   -- `atomic_load a`
  | store  -- `atomic_store a x`
  | add    -- `atomic_add a d`: the old value
  | sub    -- `atomic_sub a d`: the old value
  | swap   -- `atomic_swap a x`: the old value
  | max    -- `atomic_max a x`: the old value
  | cas    -- `atomic_cas a expect desired`: whether it was `expect`
deriving DecidableEq, Repr

/-- What an operation answers, and the word it leaves, from the word `n`
    and its arguments.  (The calculus's integers are `Nat`s, as `Expr`'s
    are: `sub` saturates where the runtime's `i64` wraps; no memory fact
    reads the number.) -/
def AOp.run : AOp → Nat → Nat → Nat → Nat × Nat
  | .load, n, _, _ => (n, n)
  | .store, _, x, _ => (0, x)
  | .add, n, d, _ => (n, n + d)
  | .sub, n, d, _ => (n, n - d)
  | .swap, n, x, _ => (n, x)
  | .max, n, x, _ => (n, Nat.max n x)
  | .cas, n, e, d => if n = e then (1, d) else (0, n)

/-- AGORA-1644: the shape of a literal of lent parts (`Rhs.lent`): a struct of
    two, or, around the first alone (which its syntax names twice), an enum's
    variant or a recursive type rolled up (`Rhs.fold`'s). -/
inductive Shape where
  | pair
  | roll (σ : Ty)
  | inl (b : Ty)
  | inr (a : Ty)
deriving DecidableEq, Repr

/-- The type of a literal of this shape. -/
@[simp] def Shape.ty : Shape → Ty → Ty → Ty
  | .pair, a, b => .prod a b
  | .roll σ, _, _ => σ
  | .inl b, a, _ => .sum a b
  | .inr a, b, _ => .sum a b

/-- What the second part a literal of this shape names brings into it, of `D`:
    all of it into a struct of two, nothing into a shape around the first part
    alone, whose syntax names that part twice (its dependencies would double
    with each literal around another). -/
@[simp] def Shape.snd {α : Type} : Shape → List α → List α
  | .pair, D => D
  | _, _ => []

theorem Shape.snd_sub {α : Type} (k : Shape) (D : List α) : k.snd D ⊆ D := by
  cases k <;> simp

/-- Right-hand sides of a binding or an assignment. -/
inductive Rhs where
  | expr (e : Expr)
  | new (t : Ty)               -- `vec_new [t]`
  | var (y : Var)              -- an owner moves, anything else is copied
  | borrow (y : Var)           -- a cursor `: ~ cur y` / a borrowed argument
  | at (y : Var) (i : Expr)    -- `vec_at`: bounds-checked, lends the element
  | view (y : Var)             -- `slice_from_vec` / `string_data`
  | sat (y : Var) (i : Expr)   -- `slice_at`: bounds-checked
  | pop (y : Var)              -- `vec_pop`: the element moves out
  | remove (y : Var) (i : Expr) -- `vec_remove y i`: bounds-checked, element `i` moves out
                               -- (A2-drop.3b: the drain takes element 0, in index order;
                               -- Agora #607: `vec_set` over a destructor value is a remove
                               -- into a `letd` and an `insert`, A2/DropCode.lean)
  | pair (y z : Var)           -- a struct literal: owners move in, the rest is copied
  | fst (y : Var)              -- a field read: lends what the field holds
  | snd (y : Var)
  | field (p : List Bool) (y : Var) -- AGORA-2256: the field at a path, read in one step: `. . p a b`, and a
                               -- struct's field past the first two (`snd`s, then `fst`)
  | inl (y : Var) (b : Ty)     -- an enum's first variant, its payload taken from `y`
  | inr (a : Ty) (y : Var)
  | getl (y : Var)             -- a match on a borrowed or owned enum: lends the payload
  | getr (y : Var)
  | takel (y : Var)            -- a match by value: the payload moves out, the enum is consumed
  | taker (y : Var)
  | fold (y : Var) (σ : Ty)   -- AGORA-1187: an owner moves into a binding of recursive type `σ`, which unfolds to its type
  | pack (fs : List Nat) (te : Ty) (ms : List Nat) (y : Var) (cs : List (Var × PMode × Ty))
                                            -- a closure literal or `dyn`: the methods' code `fs`,
                                            -- the environment `y` (of type `te`) moved in, the
                                            -- interfaces `ms`, and the bindings it captures by
                                            -- name: read (`inp`) or changed (`inout b`)
  | arcNew (t : Ty) (y : Var)  -- A3.1: `arc_new`: `y`'s value (a `t`) moves into a fresh block
  | arcClone (a : Var)         -- A3.1: `arc_clone`: a new share of the block `a` shares
  | dup (y : Var)              -- AGORA-1319: a copy of the `lent` package `y` (nurlc's
                               -- `nurl_closure_clone`, a captured closure): an owner of
                               -- nothing, holding what `y` holds, `y` left as it is
  | arcGet (a : Var)           -- A3.1: `arc_get`: the payload of `a`'s block, lent
  | lockNew (t : Ty) (y : Var) -- A3.2: `locked_new`: `y`'s value (a `t`) moves into a fresh lock block
  | lockClone (a : Var)        -- A3.2: `Locked_share`: a new share of the lock block `a` shares
  | atomic (op : AOp) (a : Var) (e1 e2 : Expr)
                               -- A3.4: an `Atomic`'s operation on the word of the integer
                               -- lock block `a` shares, in one step (`atomic_new` is
                               -- `lockNew .int`, `Atomic_share` is `lockClone`)
  -- A3.4: a `Channel A` is a lock block whose payload is its queue and its
  -- closed flag, a `prod (vec A) int` (`chan_new` is `lockNew` of a new
  -- `Vec` and a 0, `Channel_share` is `lockClone`); each operation is one
  -- step on the payload, under the channel's mutex
  | chanSend (a y : Var)       -- `chan_send a y`: `y`'s value moves to the back of the queue
                               -- (answer 1); on a closed channel it is dropped (answer 0)
  | chanRecv (w : Bool) (a : Var)
                               -- `chan_recv a` (`w`) / `chan_try_recv a`: the queue's head
                               -- moves out, as `some` (`inr`); `none` (`inl 0`) when it is
                               -- empty and closed (or, `chan_try_recv`, just empty)
  | chanClose (a : Var)        -- `chan_close a`: the closed flag is set
  -- A3.3: an `RwLocked A` is a `Locked A` (`rw_new` is `lockNew`, `RwLocked_share`
  -- `lockClone`, `rw_update` / `wguard_update` / `rw_set` a `withLock`, which waits
  -- while a reader lives); a reader's guard is an `arc` share of a view of it
  | rwRead (a : Var)           -- `rw_read a`: a read guard of the lock `a` shares, a new view
                               -- of its payload, which lends it in place and owns none of it
                               -- (frozen while the view lives; Agora #804: a destructor value
                               -- too); `rguard_get g` is `arcGet g` (the payload is the second
                               -- field it lends)
  | rwTryRead (a : Var)        -- `rw_try_read a`: `rw_read`'s guard as an owned `some` (`inr`),
                               -- or `none` (`inl 0`) where `rw_read` would wait, with no wait
  | rwTryWrite (a : Var)       -- `rw_try_write a`'s answer: `some` (`inr 0`) when a write's
                               -- check-out (`withLock a`) would not wait, `none` (`inl 0`) where
                               -- it would; the check-out itself is `withLock` (`Stmt.withTryWrite`)
  -- A3.5: a library handle whose copies are one state (a `PNCounter`, a
  -- `TcpConn`, a `Cell`) is a cell: a lock block whose shares are not Sync;
  -- the library's in-place change is a `withLock` on a cell share (`withCell`)
  | cellNew (t : Ty) (y : Var) -- the handle's constructor: `y`'s value (a `t`) moves into a
                               -- fresh lock block, whose one share is a cell share
  | cellClone (a : Var)        -- `PNCounter_share a` (and any copy the library makes): a new
                               -- cell share of the block `a` (an owner, or a borrow: A3.5's
                               -- third cut) shares
  -- A3.6: a module global set at start (`: ( Locked T ) g ( make )`) holds a
  -- share of a block that synchronises itself; the store holds it (`Mem.gl`),
  -- every thread reaches it, and nothing writes it
  | glob (g : Nat) (t : Ty)    -- a read of global `g`, of type `t`: a new share of its block
                               -- (`: ( Locked T ) h g` clones the handle; passing `g` to a
                               -- function lends the clone)
  -- A3.2's second cut: a `Locked`'s value checked out to the caller and back
  -- (`stdlib/std/thread.nu`; the `taken` flag is the payload being out)
  | lockTake (a : Var)         -- `locked_take a`: the payload of the lock block `a` shares moves
                               -- out, owned; the block holds nothing until a restore (it is taken,
                               -- `Mem.taken`), and every other operation on it waits
  | lockRestore (a y : Var)    -- `locked_restore a y`: `y`'s value moves back in, to a block whose
                               -- payload was taken (answer 0); with the payload in, or checked out
                               -- by a `withLock` (Agora #810), a panic
  -- Agora #826: a hand-over out of an `inout .replace` place (nurlc's
  -- `( eat p )` of an `inout` handle parameter, which empties the caller's
  -- slot to the type's empty value)
  | take (y : Var)             -- `y`'s `Vec` moves out, owned; `y` keeps a fresh empty `Vec` of
                               -- its element type, and stays live
  | splitOff (y : Var) (i : Expr) -- AGORA-1365: `vec_split_off y i`: the elements from index `i`
                               -- on move out, owned, into a fresh `Vec`; `y` keeps the first `i`
                               -- elements and stays live. Out of range, the result is an empty
                               -- `Vec` and `y` is unchanged (stdlib/core/vec.nu:1012).
  | slit (bs : List Nat)      -- AGORA-980, AGORA-1117: a string literal of bytes bs, handed out as a
                               -- view of the program's static text (a block of kind `static`, kept while a
                               -- slot reaches it)
  | lent (k : Shape) (y z : Var) -- AGORA-1644: a literal of parts that are lent (nurlc's
                               -- `^ @ Res { 200 body }` of a parameter it does not take): the
                               -- values of the borrows `y` and `z` under a struct or a variant,
                               -- itself a borrow of what they borrow; nothing moves
  | undef (t : Ty)            -- AGORA-1257: an owner declared before its value (nurlc's `let x none` of an
                               -- owned type at the join of a value-producing `?`/`??`): its slot owns
                               -- nothing and holds nothing (`Step.letvU`), its entry is dead, and the first
                               -- `assign` gives it its value (StmtT.assign revives a dead owner)
deriving DecidableEq, Repr

/-! ### Memory (here because a run-time form records a snapshot of it) -/

inductive Val where
  | int (n : Nat)
  | node (t : Ty) (c d : Nat) (es : List Val)   -- `t`: the element type (ghost)
  | href (c : Nat)
  | view (d off len : Nat)
  | pair (v w : Val)                              -- a struct value, inline
  | inl (v : Val)                                 -- an enum value, inline
  | inr (v : Val)
  | pkg (fs : List Nat) (te : Ty) (ms : List Nat) (env : Val) (cs : List (Var × PMode × Ty))
                                               -- a package: its methods' code, its environment
                                               -- (of the ghost type `te`) inline, its interfaces,
                                               -- and the bindings it captured by name
  | arc (k : Nat) (p : Val)                      -- A3.1: a share of block `k`, carrying the block's
                                               -- payload `p` as ghost data (a borrow reaches it
                                               -- through the share; the block owns its addresses)
  | lk (k : Nat)                                 -- A3.2: a share of the lock block `k` (it carries
                                               -- nothing: the payload changes, and no one reads it)
  | cell (k : Nat)                               -- A3.5: a cell share of the lock block `k` (a
                                               -- library handle's state); lent, it is itself
                                               -- (`lendOf`), a borrow the library changes the
                                               -- state through (A3.5's third cut)
deriving Inhabited

/-- AGORA-1644: the value of a literal of this shape (`Rhs.lent`). -/
@[simp] def Shape.val : Shape → Val → Val → Val
  | .pair, v, w => .pair v w
  | .roll _, v, _ => v
  | .inl _, v, _ => .inl v
  | .inr _, v, _ => .inr v

/-- Is the value a `Vec`'s node?  (A2-drop.3b: a destructor frame's end
    drains a node element by element; any other value runs the frame's
    destructor on itself.) -/
def Val.isNode : Val → Bool
  | .node _ _ _ _ => true
  | _ => false

/-- A binding's storage: whether it owns its value (it is dropped at the end
    of the scope), and the value, if it holds one (the drop flag). -/
structure Slot where
  own : Bool
  val : Option Val

/-- A3.2: what a shared block is.  An `arc` block (A3.1's `Arc`) holds a
    frozen payload that every holder of a share reads; a `lock` block
    (A3.2's `Locked`) holds a payload that no one reads while it is in the
    block, and that one thread at a time checks out. -/
inductive BKind where
  | arc
  | lock
  /-- A3.3: a read view of a lock block (`rw_read`'s guard, `RwLocked`): its
      payload is a share of the lock block and that block's payload, read in
      place (`ViewsAt`: the very value the lock block holds, not a copy the
      view owns); the view owns nothing (`Blk.tree`), so no sweep frees and
      no reap drops anything of it (Agora #804: the payload may be a
      destructor value, which the lock block alone drops).  Its holders read
      the payload, frozen, while the view lives.  A writer waits until no
      view of the block is left. -/
  | view
  /-- Agora #610: an orphan whose payload awaits its destructor.  The block
      has no share left; its payload, a destructor value (Agora #755: or a
      drained `Vec` of them, at any depth), is still in it
      (the block owns it, `Blk.tree`, and it keeps the blocks it reaches,
      `Blk.keeps`), and no one reads it (`Blk.rd`), as no one reads a lock
      block's.  `Step.reap` moves the payload out to a destructor frame of
      the thread that takes the step, and leaves the block empty.  Only
      the marking sweep makes a block `dead` (`Mem.sweepD`: an unreached
      `arc` block whose payload is a destructor value or a drained `Vec` of
      them, or, Agora #755, an unreached lock block whose payload, a
      destructor value, is in it), and the thread whose
      step it ended reaps it next (`Settle`). -/
  | dead
  /-- AGORA-980: a block of the program's static text, a string literal's
      bytes (`Rhs.slit`): no share of it exists, so no step writes it, and a
      view of its node needs no dependency. The sweep keeps it while a slot
      reaches it (a view of it, `SViewAt.sweep`) and frees it otherwise. -/
  | static
deriving DecidableEq, Repr

/-- A shared block: its kind, and its payload, a tree of type `ty`.  How
    many shares it has is the number of leaves naming it (ghost, so nothing
    stores it).  The payload's addresses are the block's (`BlkOwn`).  An
    `arc` block's payload is always there and never changes; a `lock`
    block's is `none` while a thread has it checked out (by a `withLock`) or
    taken (by `locked_take`), which the store tells apart (`Mem.taken`, Agora
    #810); a `dead` block's
    (Agora #610) is there until `Step.reap` moves it out.  No step removes a
    block (`arcNew` adds one, `BlkLe`); the sweep at a step's end removes
    those nothing reaches and frees their payloads (`Mem.sweep`). -/
structure Blk where
  ty   : Ty
  kind : BKind
  pay  : Option Val

structure Mem where
  alloc : Nat → Bool
  nid   : Nat                 -- next fresh address
  nv    : Nat                 -- next fresh variable
  st    : Var → Option Slot
  blk   : Nat → Option Blk    -- A3.1: the counted blocks
  gl    : Nat → Option Val    -- A3.6: the module globals set at start: global `g`'s share, made
                              -- before `main`; no step writes it
  /-- Agora #810: which lock blocks' payloads `locked_take` took out.  A lock
      block whose payload is out (`⟨t, .lock, none⟩`) is **taken** when this
      says so (`EvalR.lockTake` sets it; only `locked_restore` puts a payload
      back, `EvalR.lockRestore`), and otherwise **checked out** by a
      `withLock` (`Step.withLock` clears it; only the scope's end gives the
      payload back, `Release.put`), as the runtime's lock word is `TAKEN` or
      `HELD` (`stdlib/runtime_locked.c`).  It is read only of a lock block
      whose payload is out: every step that takes a payload out sets it. -/
  taken : Nat → Bool

def upd {α : Type} (f : Nat → α) (k : Nat) (v : α) : Nat → α :=
  fun i => if i = k then v else f i

def Mem.set (m : Mem) (x : Var) (s : Slot) : Mem :=
  { m with st := upd m.st x (some s) }

def Mem.remove (m : Mem) (x : Var) : Mem :=
  { m with st := upd m.st x none }

/-- A change of a `Vec`'s elements that A2-thru adds (Agora #295): a value
    moved in at the end, the elements from the `i`-th on dropped
    (`vec_clear` is `trunc 0`, `vec_truncate` `trunc i`), or the `i`-th
    element replaced by a value moved in, the old one dropped (`vec_set`;
    out of range, the value is dropped and nothing is stored). -/
inductive Edit where
  | push (y : Var)
  | trunc (i : Expr)
  | set (i : Expr) (y : Var)

/-- The variables an expression reads. -/
def Expr.vars : Expr → List Var
  | .lit _ => []
  | .var x => [x]
  | .add a b => a.vars ++ b.vars
  | .lt a b => a.vars ++ b.vars
  | .dec a => a.vars
  | .len x => [x]
  | .slen x => [x]
  | .isl x => [x]
  | .any => []

/-- The variables a change of a `Vec`'s elements names. -/
def Edit.vars : Edit → List Var
  | .push y => [y]
  | .trunc i => i.vars
  | .set i y => i.vars ++ [y]

/-- Does the change drop elements?  `vec_truncate` drops those past the new
    length, `vec_set` the one it overwrites; `vec_push` drops none. -/
def Edit.drops : Edit → Bool
  | .push _ => false
  | .trunc _ => true
  | .set _ _ => true

/-- Statements.  `scope`, `rbind`, `frozen` and `catchR` are run-time forms:
    they appear when a binding is made or a function is called, never in
    source. -/
inductive Stmt where
  | skip
  | seq (a b : Stmt)
  | letv (x : Var) (r : Rhs) (body : Stmt)                -- `: x r` scoped over `body`
  | letcall (x : Var) (f : Nat) (args : List Var) (body : Stmt)
  | assign (x : Var) (r : Rhs)                            -- `= x r`
  | ite (c : Expr) (a b : Stmt)
  | while (c : Expr) (body : Stmt)
  | push (x y : Var)                                      -- `vec_push x y`
  | free (x : Var)                                        -- `vec_free x`
  | scope (x : Var) (body : Stmt)                         -- run time: `x` is bound
  | rbind (p : Var) (body : Stmt)                         -- run time: `in` parameter `p`
  | frozen (z io : List Var) (body : Stmt)                -- run time: `z` is lent out; `io` (a
                                                          -- call's `inout` arguments) end owning-live
  | panic                                                 -- `( panic … )`
  | letrec (x : Var) (f : Nat) (body : Stmt)              -- `: !v PanicInfo x ( recover f )`
  | catchR (x : Var) (m0 : Mem) (body : Stmt)             -- run time: a `recover` frame; `m0`
                                                          -- is the caller's store (a ghost)
  | unpair (y x z : Var) (body : Stmt)                    -- a struct moved apart into its fields
  | callc (x c : Var) (j σ : Nat) (zs : List Var) (body : Stmt)  -- `: x ( m c zs… )`: a call of
                                                          -- method `j` of the package `c`, of
                                                          -- interface `σ` (its type's, known
                                                          -- statically; AGORA-395)
  | letd (x : Var) (f : Nat) (r : Rhs) (body : Stmt)      -- `: x r` with the destructor `f`
                                                          -- of its type (`% Drop`, A2-drop)
  | scopeD (x : Var) (f : Nat) (body : Stmt)              -- run time: `x` is bound, and its
                                                          -- destructor runs at the end
  | edit (thru : Bool) (x : Var) (op : Edit)             -- a change of `x`'s elements (#295):
                                                          -- `thru` marks one made through a
                                                          -- borrow; the step ignores it
  | withLock (a x : Var) (body : Stmt)                    -- A3.2: `locked_update a f`: the lock
                                                          -- `a` shares is taken and its payload
                                                          -- is checked out to `x` for `body`
  | scopeL (k : Nat) (t : Ty) (x : Var) (body : Stmt)     -- run time: `x` holds lock block `k`'s
                                                          -- payload (a `t`); it goes back at
                                                          -- the end, and on a panic's unwinding
                                                          -- (`Step.scopeLP`: dropped only if it
                                                          -- cannot go back)
  | insert (x : Var) (i : Expr) (y : Var)                 -- A2-elem (#391): `y`'s value moves into
                                                          -- `x` at index `i` (at its end if `x` is
                                                          -- shorter): an element handed over goes
                                                          -- back (`withElem`)
  | withElem (v : Var) (i : Expr) (x : Var) (body : Stmt) -- A2-elem (#391): element `i` of the
                                                          -- `Vec` `v` is handed over: it moves
                                                          -- out to `x` for `body`, and back after
  | callcE (x c : Var) (j : Nat) (zs : List Var) (body : Stmt)
                                                          -- A2-envhand: `: x ( m c zs… )`, a call
                                                          -- of method `j` of the package `c` that
                                                          -- takes its receiver `inout`: the
                                                          -- environment is handed over to the
                                                          -- code, and back into `c` after
  | block (s : Stmt)                                     -- Agora #871: a block that an `exit 0`
                                                          -- in `s` leaves (a loop, a loop
                                                          -- round, a function body)
  | exit (n : Nat)                                        -- Agora #871: leave `n + 1` blocks
                                                          -- (`break`, `continue`, an early `^`)
  | loop (s : Stmt)                                       -- Agora #871: `while T`: run `s` again
                                                          -- and again; left only by an exit
  | takeB (x : Var) (i : Expr) (y : Var) (body : Stmt)   -- AGORA-889: `: y ( vec_remove x i )`
                                                          -- through a borrow `x`: element `i`
                                                          -- of the node `x` names moves out of
                                                          -- its owner's tree to the new owner
                                                          -- `y`, for `body`
  | give (v : Var) (n : Nat) (x : Var) (body : Stmt)      -- run time, AGORA-1058: the frame of an
                                                          -- element handed over (`withElem`): at
                                                          -- `body`'s end, and on an exit through
                                                          -- it, `x`'s value goes back into `v` at
                                                          -- index `n` (`insert`)


/-- A3.5: a library's in-place change of its state (`pncounter_inc a …`,
    with the change as `body` on the state `x`): a `withLock` on a cell
    share, an owner's or (A3.5's third cut) a borrowed root's, a library's
    `in` handle.  Its check-out is the lock's (A3.2), with the lock's faithfulness
    premises; what differs is who may hold the share — one thread's
    bindings only (A3's confinement), since there is no mutex.  A second
    check-out while one is out (a library re-entering its own state) waits
    or panics (`Blocked`, `Step.waitPanic`), as `RefCell`'s borrow error. -/
def Stmt.withCell (a x : Var) (s : Stmt) : Stmt := .withLock a x s

/-- A3.3: the read scope under a guard `g` already bound: `rguard_get g` lent
    to `x` (through `y`, a share of the lock and the payload) for `s`. -/
def Stmt.readWith (g y x : Var) (s : Stmt) : Stmt :=
  .letv y (.arcGet g) (.letv x (.snd y) s)

/-- A3.3: a read scope of an `RwLocked` (`: ( RGuard A ) g ( rw_read a )`,
    then `rguard_get g`), as the calculus spells it: the guard `g`, what
    `arcGet` lends through it (`y`, a share of the lock and the payload), and
    the payload, lent frozen (`x`, the second field), for `s`.  The scopes
    are `letv`'s: `g`'s end (on a panic's unwinding too) ends every borrow
    of the payload, and the view `g` holds lives until nothing reaches it;
    a writer waits until then. -/
def Stmt.withRead (a g y x : Var) (s : Stmt) : Stmt :=
  .letv g (.rwRead a) (Stmt.readWith g y x s)

/-- A3.3: `rw_try_read a`, matched (`?? ( rw_try_read a ) { T g → s } { F → e }`):
    the option `o`; on `none` (the tag `isl` is 1), `e`; on `some`, the guard
    moves out of the option into `g` (a match by value, `taker`), and the read
    scope runs under it as `withRead`'s does. -/
def Stmt.withTryRead (a o g y x : Var) (s e : Stmt) : Stmt :=
  .letv o (.rwTryRead a) (.ite (.isl o) e (.letv g (.taker o) (Stmt.readWith g y x s)))

/-- A3.3: `rw_try_write a`, matched: the answer `o`; on `none`, `e`; on `some`,
    the write's check-out, A3.2's `withLock` (`wguard_update` / `rw_set` in
    its body, `wguard_get` a borrow of `x`, `StmtT.wguardGet`).  The answer
    and the check-out are two steps: another thread may take the lock
    between them, and the check-out then waits (or panics, `Step.waitPanic`),
    where the runtime's `pthread_rwlock_trywrlock` takes it at once — more
    runs than the runtime has, every one of the runtime's among them (the
    two steps back to back). -/
def Stmt.withTryWrite (a o x : Var) (s e : Stmt) : Stmt :=
  .letv o (.rwTryWrite a) (.ite (.isl o) e (.withLock a x s))

/-- A3.2/A3.3: a call of `f` on `x` whose result `c` moves out to `z`, a
    binding of the caller's: the tail of `rw_get`, `locked_get`,
    `locked_apply` and `wguard_apply`, where `x` is the payload (lent or
    checked out) and the result is handed back once the lock is let go. -/
def Stmt.callOut (x c z : Var) (f : Nat) : Stmt := .letcall c f [x] (.assign z (.var c))

/-- A3.3: `rw_get a`, the payload copied out under a read (`stdlib/std/rwlock.nu`:
    `rw_read`, then `mem_dup ( rguard_get g )`): the read scope's body hands
    the payload `x`, lent, to the copy `f` (`mem_dup` at the payload's type,
    a function of the program, `DupFn`), and the copy `c` moves out to `z`,
    a binding of the caller's, before the guard goes. -/
def Stmt.rwGet (a g y x c z : Var) (f : Nat) : Stmt :=
  Stmt.withRead a g y x (Stmt.callOut x c z f)

/-- A3.2: `locked_apply a f` (and `rw_apply`, an `RwLocked`'s write scope being
    a `withLock`): the payload checked out to `x`, the closure `f` (a function
    of the program, `ApplyFn`) run on it `inout`, and its result `c` moved out
    to `z`, a binding of the caller's, before the lock is let go.  Inside a
    write scope already open, the tail alone (`Stmt.callOut`) is
    `wguard_apply`. -/
def Stmt.lockedApply (a x c z : Var) (f : Nat) : Stmt := .withLock a x (Stmt.callOut x c z f)

/-- A3.2: `locked_get a`, a copy taken under the lock (`stdlib/std/thread.nu`:
    `mem_dup . p val` with the mutex held): `locked_apply`'s form, `f` being
    `mem_dup` at the payload's type (`DupFn`), which takes the payload lent.
    The payload is checked out for the copy, as the runtime holds the mutex for
    it. -/
def Stmt.lockedGet (a x c z : Var) (f : Nat) : Stmt := Stmt.lockedApply a x c z f

/-- A3.2: `locked_set a y`, the value replaced under the lock
    (`stdlib/std/thread.nu`: `mem_send_check x`, then `= . p val x` with the
    mutex held, the old value dropped).  The new value faces the crossing check
    before the lock is touched, as the runtime's: it moves into a fresh lock
    block `b`, a box no other binding reaches (`locked_new`'s check, which
    panics with the store as it was).  Then `a`'s payload is checked out to
    `x` (waiting while it is out, as the runtime waits on `taken`), replaced by
    the box's value (`assign` drops the old one), and given back at the scope's
    end.  The box, empty, goes with its scope. -/
def Stmt.lockedSet (t : Ty) (a b x y : Var) : Stmt :=
  .letv b (.lockNew t y) (.withLock a x (.assign x (.lockTake b)))

/-- A3.2: `locked_await a f`, a monitor's wait, as rounds of check-outs: while
    the answer `q` (a caller's option, `none` to start) is `none`, a round is
    `locked_apply`'s form, `f` run on the checked-out payload and its answer
    (an `Option`) moved into `q`.  Each round lets the lock go, as the
    runtime's `cond_wait` lets the mutex go between runs; a round waits at its
    check-out while another thread holds the lock (`Blocked`).  The loop ends on
    a `some`, whose payload the caller takes (`taker q`). -/
def Stmt.lockedAwait (a x c q : Var) (f : Nat) : Stmt := .while (.isl q) (Stmt.lockedApply a x c q f)

/-! A3.2: a `Mutex` (`stdlib/std/thread.nu`) guards nothing in memory: it is a
lock of an integer, `lk int`, whose payload no one reads.  `mutex_new` is
`locked_new` of an integer, `Mutex_share` is `lockClone`, its drop a share's;
`mutex_lock` takes the integer out (`lockTake`: every other `mutex_lock`
waits until it is back), `mutex_unlock` puts one back (`lockRestore`), and
`mutex_with` is A3.2's `withLock`.  What the data beside a `Mutex` is allowed
is its own type's business. -/

/-- `mutex_new`, its word taken from the integer binding `y`. -/
def Rhs.mutexNew (y : Var) : Rhs := .lockNew .int y

/-- `mutex_lock m`, the integer taken out to `u` for what follows (`s`). -/
def Stmt.mutexLock (u m : Var) (s : Stmt) : Stmt := .letv u (.lockTake m) s

/-- `mutex_unlock m`, the integer `u` put back, its answer in `r`. -/
def Stmt.mutexUnlock (r m u : Var) (s : Stmt) : Stmt := .letv r (.lockRestore m u) s

/-- `mutex_with m body`: lock, run, unlock. -/
def Stmt.mutexWith (m x : Var) (s : Stmt) : Stmt := .withLock m x s

/-- A3.2: `locked_update ( vec_at v i ) f`, a lock reached as an element of the
    `Vec` `v`: element `i` handed over to `e` (A2-elem's `withElem`: it moves
    out, and back at index `i` after), and `withLock` on `e`, an owner the body
    names neither (`withLock`'s premise) nor reaches through `v` (`withElem`'s:
    the body does not name `v`). -/
def Stmt.withLockElem (v : Var) (i : Expr) (e x : Var) (s : Stmt) : Stmt :=
  .withElem v i e (.withLock e x s)

/-- A3.2: `locked_update . y l f`, a lock reached as a field of the struct `y`:
    `y` taken apart into the lock `l` and the rest `w` (`unpair`, as a field
    replaced in place is), `withLock` on `l`, an owner the body does not name,
    and the struct put back together (`= y @ { l w }`). -/
def Stmt.withLockField (y l w x : Var) (s : Stmt) : Stmt :=
  .unpair y l w (.seq (.withLock l x s) (.assign y (.pair l w)))

/-- A3.6: an update of a `Locked` global set at start (`locked_update g f`,
    with `f`'s body as `s` and its argument as `x`): the global's handle,
    cloned into `h`, and A3.2's `withLock` on it — `h` is an owner, a root,
    which `s` does not name. -/
def Stmt.lockGlobal (h x : Var) (g : Nat) (t : Ty) (s : Stmt) : Stmt :=
  .letv h (.glob g (.lk t)) (.withLock h x s)

/-- A3.6: a scalar module global (an integer, bool, float or `s` global, which
    the runtime reads and writes with relaxed atomics) is an `Atomic` set at
    start, a global of type `lk int`.  A read `: i x g` is an atomic load of
    its word, through a clone `h` of its handle ... -/
def Stmt.loadGlobal (h x : Var) (g : Nat) (s : Stmt) : Stmt :=
  .letv h (.glob g (.lk .int)) (.letv x (.atomic .load h (.lit 0) (.lit 0)) s)

/-- ... and a write `= g e` an atomic store (its answer, 0, in `x`).  What is
    stored is an integer expression, which moves no owner: safe code cannot
    hand a scalar global a value to own (h273, h202). -/
def Stmt.storeGlobal (h x : Var) (g : Nat) (e : Expr) (s : Stmt) : Stmt :=
  .letv h (.glob g (.lk .int)) (.letv x (.atomic .store h e (.lit 0)) s)

/-- A function.  Its parameters are variables `0 … n-1`, its result slot is
    variable `n`, and every variable of its body is below `nvars`.

    The summary says what a caller may rely on: which parameters the
    result borrows from (`lends`) and holds views of (`rholds`), and what
    each `inout` parameter holds views of afterwards (`outHolds`), as pairs
    (parameter index, kind).  AGORA-1174: `keeps` names the `sink`
    parameters whose value the result holds whole, at its top, on every
    return: a caller's view of such an argument is kept, rooted at the
    result (`KeepOK`).

    AGORA-1197: `resDyn` says the result is owned or lent PER CALL (nurlc's
    `retdyn`): a fresh value on some paths, a lend of what `lends` names on
    others.  The caller's binding is then a `.dyn` one (`resMode`): it
    borrows the arguments, and its slot's own flag, which the callee's last
    assignment to its result set, says whether it owns its value too. -/
structure Fn where
  params   : List (PMode × Ty)
  resTy    : Ty
  resOwn   : Bool
  lends    : List (Nat × Kind)
  rholds   : List (Nat × Kind)
  outHolds : List (Nat × Nat × Kind)
  body     : Stmt
  nvars    : Nat
  keeps    : List Nat := []
  resDyn   : Bool := false
  /-- AGORA-1316 (A2/THRU_PARAM_DESIGN.md): the lent parameters the callee
      changes through, up to `.drop` (NURL's plain handle parameter changed
      in place). Each is reached through its region, `π p = nvars + p`,
      of the parameter's own type (`sigCtxT`). -/
  thru     : List Nat := []
  /-- AGORA-1316 stage 4b: the `thru` parameters that may take a part of a
      root (a part-lend, `⟨t, .inner⟩`): the argument ends at the call, and
      the callee hands its parameters on only to such parameters. -/
  thruPart : List Nat := []

abbrev Prog := List Fn

/-- The callee's body inside its parameters' scopes: an `in` parameter is a
    borrow bound for the call, a `sink` parameter an owner it drops. (Stated
    with the syntax, not the steps, so that a Phase D certificate's check
    reads it without them.) -/
def wrapParams : List (PMode × Ty) → Nat → Nat → Stmt → Stmt
  | [], _, _, s => s
  | (.inp, _) :: ps, base, i, s => .rbind (base + i) (wrapParams ps base (i + 1) s)
  | (.sink, _) :: ps, base, i, s => .scope (base + i) (wrapParams ps base (i + 1) s)
  | (.inout _, _) :: ps, base, i, s => wrapParams ps base (i + 1) s

/-- AGORA-1316: the `thru` entries that name a lent parameter, the ones the
    callee's view sets up (`sigCtxT`); with `thruOK`, all of them. -/
def Fn.thruOn (fn : Fn) : List Nat :=
  fn.thru.filter fun p => match fn.params[p]? with
    | some (.inp, _) => true
    | _ => false

/-- An index `thruOn` names is a lent parameter's. -/
theorem Fn.mem_thruOn {fn : Fn} {p : Nat} (h : p ∈ fn.thruOn) : ∃ t, fn.params[p]? = some (.inp, t) := by
  unfold Fn.thruOn at h
  obtain ⟨_, hm⟩ := List.mem_filter.mp h
  revert hm
  cases hp : fn.params[p]? with
  | none => simp
  | some pt =>
    obtain ⟨pm, t⟩ := pt
    cases pm <;> simp

/-- AGORA-1528: the part parameters among them (`Fn.thruPart`), whose
    arguments a call writes back (`backS`). -/
def Fn.thruBk (fn : Fn) : List Nat := fn.thruOn.filter fn.thruPart.contains

theorem Fn.thruBk_nil {fn : Fn} (h : fn.thruOn = []) : fn.thruBk = [] := by simp [Fn.thruBk, h]

theorem Fn.mem_thruBk {fn : Fn} {p : Nat} : p ∈ fn.thruBk ↔ p ∈ fn.thruOn ∧ p ∈ fn.thruPart := by
  simp [Fn.thruBk, List.contains_eq_mem]

/-- A function none of whose parameters is lent sets none up. -/
theorem Fn.thruOn_nil {fn : Fn} (hn : ∀ pt ∈ fn.params, pt.1 ≠ .inp) : fn.thruOn = [] := by
  unfold Fn.thruOn
  refine List.filter_eq_nil_iff.mpr fun p _ => ?_
  cases h : fn.params[p]? with
  | none => simp
  | some pt =>
    obtain ⟨pm, t⟩ := pt
    have := hn _ (List.mem_of_getElem? h)
    cases pm <;> simp_all

/-- AGORA-1316: the parameters as the call scopes their slots (`callIn`): a
    `thru` parameter's slot is a borrow of its argument's tree, which the
    callee changes through, no borrowed parameter's view, so it ends as a
    plain scope (`.scope`, of a slot that owns nothing) where a borrowed
    parameter's ends as `.rbind`. -/
def Fn.wps (fn : Fn) : List (PMode × Ty) :=
  fn.params.mapIdx fun i p => match p with
    | (.inp, t) => if fn.thruOn.contains i then (.sink, t) else p
    | _ => p

@[simp] theorem Fn.length_wps (fn : Fn) : fn.wps.length = fn.params.length := by
  simp [Fn.wps]

theorem Fn.getElem?_wps (fn : Fn) (i : Nat) :
    fn.wps[i]? = fn.params[i]?.map fun p => match p with
      | (.inp, t) => if fn.thruOn.contains i then (.sink, t) else p
      | _ => p := by
  simp [Fn.wps, List.getElem?_mapIdx]

/-- At a parameter that is no `thru` one, as it is ... -/
theorem Fn.wps_not {fn : Fn} {i : Nat} (h : i ∉ fn.thruOn) : fn.wps[i]? = fn.params[i]? := by
  rw [Fn.getElem?_wps]
  cases hp : fn.params[i]? with
  | none => rfl
  | some p =>
    obtain ⟨pm, t⟩ := p
    cases pm <;> simp [List.contains_eq_mem, h]

/-- ... and at a `thru` one, a scope. -/
theorem Fn.wps_thru {fn : Fn} {i : Nat} {t : Ty} (h : i ∈ fn.thruOn) (ht : fn.params[i]? = some (.inp, t)) :
    fn.wps[i]? = some (.sink, t) := by
  rw [Fn.getElem?_wps, ht]
  simp [List.contains_eq_mem, h]

/-- With no `thru` parameter, the call scopes its parameters as they are. -/
theorem Fn.wps_nil {fn : Fn} (h : fn.thruOn = []) : fn.wps = fn.params :=
  List.ext_getElem? fun _ => Fn.wps_not (by rw [h]; simp)

/-- The call's scopes change no parameter's mode but a `thru` one's, from
    lent to a plain scope: one that is `inout` stays, and only it. -/
theorem Fn.wps_inout {fn : Fn} {i : Nat} {b : Eff} {t : Ty} :
    fn.wps[i]? = some (.inout b, t) ↔ fn.params[i]? = some (.inout b, t) := by
  rw [Fn.getElem?_wps]
  cases hp : fn.params[i]? with
  | none => simp
  | some p =>
    obtain ⟨pm, u⟩ := p
    cases pm <;> simp <;> split <;> simp

/-- AGORA-1528: after `s`, each slot `p` of the pairs `(a, p)` written back
    to its argument `a`. At a part parameter (`Fn.thruPart`) the slot holds
    the handle the argument does, a borrow, all through the body, so the
    store writes the value that is there. What it says is for the typing:
    the callee's change ended every dependency on the root the argument is a
    part of, the argument with them, and its own view of the part lives. -/
def backS : List (Var × Var) → Stmt → Stmt
  | [], s => s
  | (a, p) :: l, s => backS l (.seq s (.assign a (.var p)))

end A2
