module

public import A2.Semantics

@[expose] public section

/-
  A2 — the ownership rules as a type system.

  A context gives each binding in scope an entry: its type, how it holds its
  value (`Mode`), whether it may be used (`live`), and what its value
  depends on.  `path` says how a borrow reaches memory another binding owns;
  `held` says what the views inside the value (a `Vec` of views, §2.10)
  depend on.  Every dependency names a *root*: an owner, an `inout`
  parameter, or a borrowed (`in`) parameter — a borrow of a borrow
  borrows from the original owner (§6.2).

  The rules are flow-sensitive: a statement takes a context to a context.
  An effect on a root ends (makes not live) every entry that depends on it
  in a way that effect ends (`kill`): a move ends everything borrowed from
  the value (§2.1), a reallocation ends views (§2.10), dropping elements
  ends borrows of them (§6.2).  A binding moved on only some paths is
  simply not live afterwards (§2.1, maybe-moved); its drop flag decides at
  run time whether its scope's end releases it (§7.6).

  The bindings an enclosing call lent to a borrowed parameter are `frozen`
  (the list `F`): nothing in the callee can change them.
-/

namespace A2

inductive Mode where
  | own
  | inout (b : Eff)
  | rootb
  | bor
  /-- AGORA-937: a parameter's region, what the views a view-holding
      parameter holds point into: the caller's memory. A root, which the
      frame does not own; no rule makes one yet. -/
  | region
  /-- AGORA-1197: a call's result owned or lent per call (`Fn.resDyn`): a
      borrow of what the callee lends whose slot may own its value besides,
      as the callee's return chose.  A root (what is borrowed from it
      depends on it, which may own it) that is not an owner (it is never
      moved as one, and depends on its lenders as a borrow does). -/
  | dyn
deriving DecidableEq, Repr

/-- Owners, `inout` parameters and borrowed parameters are roots: what is
    borrowed from them depends on them directly. -/
def Mode.isRoot : Mode → Bool
  | .bor => false
  | _ => true

structure Entry where
  ty   : Ty
  mode : Mode
  live : Bool
  path : List Dep
  held : List Dep
  /-- A2-drop.2: the binding may own a value whose destructor will run (it
      is armed), so what it holds views of must outlive it. A move disarms
      it. -/
  dtor : Bool
  /-- A2-drop.2: the binding was made by `letd`, of a type that holds
      views: it runs a destructor whenever it owns a value, and the
      destructor reads what the value views.  (One of a type that holds no
      views reads only what the binding owns: it needs no care.)  It never
      changes. -/
  dbind : Bool
  /-- Agora #909: the binding is a borrow that reaches only blocks the
      frame owns: its path is structural (`.self` / `.inner`) and rooted at
      bindings of the frame's own (an owner or an `inout` parameter), never
      at a borrowed parameter, whose holdings the frame cannot see. A call
      lifting such a borrow adds nothing the arguments hold to its path
      (`RSetup.liftE`). `false` unless a rule says so. -/
  fresh : Bool
  /-- Agora #916: the binding is a borrow, and what it holds in memory is
      only blocks of the frame's own bindings: each memory dependency of
      `held` is structural
      (`.self` / `.inner`) and rooted at an owner or an `inout` parameter,
      never at a borrowed parameter or a share, whose memory may be an
      argument's. A call lifting such an entry adds nothing the arguments
      hold in memory to its `held` (`RSetup.liftE`). `false` unless a rule
      says so. -/
  heldFresh : Bool
deriving DecidableEq, Repr

abbrev Ctx := Var → Option Entry

def Entry.deps (E : Entry) : List Dep := E.path ++ E.held

def Mode.ownSlot : Mode → Bool
  | .own => true
  | .inout _ => true
  | _ => false

/-- The dependencies that matter: an owner is reached through its own slot,
    so only what it holds counts. -/
def Entry.vdeps (E : Entry) : List Dep := (if E.mode.ownSlot then [] else E.path) ++ E.held

/-- AGORA-937: a root whose memory is one node, so what is reached `.inner`
    lies strictly inside its elements (`Edit.inEff`): a `Vec`, or a region,
    whose memory is the nodes its argument views (`RegionNode`, a `DataAt`
    node). A region that stands for one root of its own type (AGORA-1316,
    `thru`, not of `.int`) is as that root. -/
def Entry.rvec (E : Entry) : Bool := E.ty.isVec || (E.mode == .region && E.ty == .int)

theorem Entry.rvec_of_ne {E : Entry} (h : E.mode ≠ .region) : E.rvec = E.ty.isVec := by
  unfold Entry.rvec; cases hm : E.mode <;> simp_all

/-- ... and so is one not of `.int`. -/
theorem Entry.rvec_of_nint {E : Entry} (h : E.ty ≠ .int) : E.rvec = E.ty.isVec := by
  unfold Entry.rvec; simp [h]

/-- A2-drop.2: the binding `letd` makes. It is armed, and remembered as
    `letd`'s, when its type holds views: its destructor reads them. (A
    destructor of a type that holds no views reads only what its binding
    owns, so such a binding needs no care.)  A2-drop.3a: both flags are read
    off the binding's type, a destructor type (`Ty.dtorViews`): `letd` binds
    every owned value of one, wherever it came from (`StmtT.letd`).  AGORA-1179:
    it is not held-fresh (it records what `letd` holds, `HeldUp`). -/
def Entry.arm (E : Entry) : Entry :=
  { E with dtor := E.ty.dtorViews, dbind := E.ty.dtorViews, heldFresh := false }

def roots (ds : List Dep) : List Var := ds.map (·.root)

/-- A2-drop.2: what `letd` may record its binding as viewing: what the
    value views, and perhaps more memory, of roots bound in `Γ`.  (Where a
    call places a callee's body, its bindings are read as viewing anything
    the arguments held; the checker records exactly what the value views.) -/
def HeldUp (Γ : Ctx) (E : Entry) (H : List Dep) : Prop :=
  E.held ⊆ H ∧ ∀ d ∈ H, d ∈ E.held ∨
    (d.kind.isName = false ∧ ∃ Er, Γ d.root = some Er ∧ Er.mode.isRoot = true)

theorem HeldUp.refl (Γ : Ctx) (E : Entry) : HeldUp Γ E E.held :=
  ⟨List.Subset.refl _, fun _ h => Or.inl h⟩

/-- ... so an owner records only roots its value's views have, or bound ones. -/
theorem HeldUp.root {Γ : Ctx} {E : Entry} {H : List Dep} (hH : HeldUp Γ E H) (hmo : E.mode = .own)
    (hr : ∀ r ∈ roots E.vdeps, ∃ Er, Γ r = some Er ∧ Er.mode.isRoot = true) :
    ∀ d ∈ H, ∃ Er, Γ d.root = some Er ∧ Er.mode.isRoot = true := by
  have hos : E.mode.ownSlot = true := by rw [hmo]; rfl
  intro d hd
  rcases hH.2 d hd with hd | ⟨_, hex⟩
  · exact hr d.root (by simp only [Entry.vdeps, hos, ↓reduceIte, List.nil_append]; exact List.mem_map_of_mem hd)
  · exact hex

/-- Composing a dependency (how `p` reaches a root, `a`) with how a value
    reaches `p` (`b`). -/
def comp : Kind → Kind → Kind
  | .self, k => k
  | k, .self => k
  | .view, .view => .view
  | .name b t, _ => .name b t
  | _, .name b t => .name b t
  | .share, _ => .share   -- A3.1: what is reached inside a payload stays inside it
  | _, .share => .share
  -- AGORA-1180: what is reached inside a holder's own tree, or a payload
  -- that tree reaches through its shares, stays there
  | .own, _ => .own
  | _, .own => .own
  -- AGORA-374: what is reached inside element `i` stays inside element `i`;
  -- element `i` lies in the element buffer, as it does through the handle
  | .innerAt i, _ => .innerAt i
  | .view, .innerAt i => .innerAt i
  -- AGORA-2256: ... and what is reached inside a field stays inside it
  | .fld p, _ => .fld p
  | _, _ => .inner

theorem comp_self_r (a : Kind) : comp a .self = a := by cases a <;> rfl

/-- Composing kinds is associative. -/
theorem comp_assoc (a b c : Kind) : comp (comp a b) c = comp a (comp b c) := by
  cases a <;> cases b <;> cases c <;> rfl

/-- The handle of a borrowed slice parameter is a view. -/
def rootKind (t : Ty) (k : Kind) : Kind :=
  match t, k with
  | .slice _, .self => .view
  | .prod _ _, .self => .view
  | .sum _ _, .self => .view
  | .fn _ _, .self => .view
  | .dtor _ _, .self => .view   -- A2-drop.3: a destructor value is lent as a struct is
  | .mus _ _, .self => .view   -- AGORA-1187: so is a recursive enum's or struct's
  | .mup _ _, .self => .view
  | .rv, .self => .view
  | _, k => k

/-- A root lends in the way asked, or (a whole struct, view or closure) as a view. -/
theorem rootKind_cases (t : Ty) (k : Kind) : rootKind t k = k ∨ (k = .self ∧ rootKind t k = .view) := by
  cases t <;> cases k <;> simp [rootKind]

/-- What a value borrowed from `y` (whose entry is `E`) in way `k` depends
    on: a root lends directly, a borrow passes on what it borrows from. -/
def derive (y : Var) (E : Entry) (k : Kind) : List Dep :=
  if E.mode.isRoot then [⟨y, rootKind E.ty k⟩] else E.path.map (fun d => ⟨d.root, comp d.kind k⟩)

/-- AGORA-1197: what a borrow from `y` depends on is `y` itself (a root),
    or something `y` borrows, composed (a borrow). -/
theorem mem_derive {y : Var} {E : Entry} {k : Kind} {d : Dep} (h : d ∈ derive y E k) :
    (E.mode.isRoot = true ∧ d = ⟨y, rootKind E.ty k⟩) ∨
      (E.mode.ownSlot = false ∧ ∃ e ∈ E.path, d = ⟨e.root, comp e.kind k⟩) := by
  unfold derive at h; split at h
  · rename_i hr
    exact Or.inl ⟨hr, List.mem_singleton.mp h⟩
  · rename_i hnr; obtain ⟨e, he, rfl⟩ := List.mem_map.mp h
    refine Or.inr ⟨?_, e, he, rfl⟩
    revert hnr; cases E.mode <;> simp [Mode.isRoot, Mode.ownSlot]

/-- AGORA-1197: the roots of what a borrow from `y` depends on: `y` (a
    root), or a root of `y`'s path (a borrow). -/
theorem roots_derive {y : Var} {E : Entry} {k : Kind} {r : Var} (h : r ∈ roots (derive y E k)) :
    (E.mode.isRoot = true ∧ r = y) ∨ (E.mode.ownSlot = false ∧ r ∈ roots E.path) := by
  obtain ⟨d, hd, rfl⟩ := List.mem_map.mp h
  rcases mem_derive hd with ⟨hr, rfl⟩ | ⟨ho, e, he, rfl⟩
  · exact Or.inl ⟨hr, rfl⟩
  · exact Or.inr ⟨ho, List.mem_map.mpr ⟨e, he, rfl⟩⟩

/-- AGORA-1197: a root that is not `.dyn` lends directly, and only. -/
theorem derive_root {y : Var} {E : Entry} {k : Kind} (hr : E.mode.isRoot = true) (_hd : E.mode ≠ .dyn) :
    derive y E k = [⟨y, rootKind E.ty k⟩] := by
  simp [derive, hr]

/-- ... and so does every owner (or `inout` parameter). -/
theorem derive_ownSlot {y : Var} {E : Entry} {k : Kind} (h : E.mode.ownSlot = true) :
    derive y E k = [⟨y, rootKind E.ty k⟩] := by
  apply derive_root
  · revert h; cases E.mode <;> simp [Mode.ownSlot, Mode.isRoot]
  · intro hd; rw [hd] at h; cases h

/-- AGORA-1037: what is borrowed from an owned `Vec` depends on it alone,
    at the way it is borrowed. -/
theorem derive_own_vec {y : Var} {E : Entry} {t : Ty} (hm : E.mode = .own) (ht : E.ty = .vec t) (k : Kind) :
    derive y E k = [⟨y, k⟩] := by
  simp [derive, hm, Mode.isRoot, ht, rootKind]

def setE (Γ : Ctx) (x : Var) (E : Entry) : Ctx := upd Γ x (some E)

/-- Does effect `e` on `x` (element type holding views: `hv`) end `E`?  An
    integer binding holds no memory, so nothing ends it. -/
def hits (e : Eff) (hv : Bool) (x : Var) (E : Entry) : Bool :=
  (E.ty != .int || E.mode == .rootb) && E.vdeps.any (fun d => d.root == x && e.kills hv d.kind)

/-- Agora #909/#916: a kill does not read the freshness bits: a fresh (or
    held-fresh) dependency is hit wherever one that is not would be. -/
@[simp] theorem hits_fresh_irrel (e : Eff) (hv : Bool) (x : Var) (E : Entry) (f g : Bool) :
    hits e hv x { E with fresh := f, heldFresh := g } = hits e hv x E := rfl

def killE (e : Eff) (hv : Bool) (x : Var) (E : Entry) : Entry :=
  if hits e hv x E then { E with live := false } else E

def kill (e : Eff) (hv : Bool) (x : Var) (Γ : Ctx) : Ctx :=
  fun v => (Γ v).map (killE e hv x)

/-- `hits`, of what an entry depends on in memory: its views, not the
    names of closures it holds. A destructor reads views; a binding that
    runs one holds no closure (A2-drop.2). -/
def hitsMem (e : Eff) (hv : Bool) (x : Var) (E : Entry) : Bool :=
  (E.ty != .int || E.mode == .rootb) &&
    E.vdeps.any (fun d => d.root == x && !d.kind.isName && e.kills hv d.kind)

theorem hitsMem_of_hits {e : Eff} {hv : Bool} {x : Var} {E : Entry} (h : hits e hv x E = false) :
    hitsMem e hv x E = false := by
  unfold hits at h; unfold hitsMem
  simp only [Bool.and_eq_false_iff, List.any_eq_false, Bool.and_eq_true, beq_iff_eq, not_and,
    Bool.not_eq_true'] at h ⊢
  rcases h with h | h
  · exact Or.inl h
  · exact Or.inr fun d hd hr => h d hd hr.1

/-- AGORA-374: an entry that is live, or armed with a destructor, depends on
    `x` with kind `k`: only for such a kind does a change of `x` owe that its
    dependencies keep (`MInv.change`'s `hkeep`). -/
def KindUsed (Γ : Ctx) (x : Var) (k : Kind) : Prop :=
  ∃ v E, Γ v = some E ∧ (E.ty ≠ .int ∨ E.mode = .rootb) ∧
    (E.live = true ∨ (E.dtor = true ∧ E.mode.ownSlot = true)) ∧ (⟨x, k⟩ : Dep) ∈ E.vdeps

/-- AGORA-374: no entry that is live or armed depends on `x` inside one
    element by its index (`Kind.innerAt`): what a reordering of `x`'s
    elements (`MInv.perm`) needs, since it moves elements between indices. -/
def NoIdx (Γ : Ctx) (x : Var) : Prop := ∀ k, KindUsed Γ x k → ∀ i, k ≠ .innerAt i

/-- A2-drop.2: effect `e` on `x` ends no view a binding that may run a
    destructor holds, live or not. A rule that kills through dependencies
    takes it, so a destructor never reads a view whose source ended
    (github#1380's rule, with the maybe-moved join). -/
def DtorSafe (Γ : Ctx) (e : Eff) (hv : Bool) (x : Var) : Prop :=
  ∀ v E, Γ v = some E → E.dtor = true → E.mode.ownSlot = true → hitsMem e hv x E = false

/-- What `replace` asks: no owner that may run a destructor views `x` in
    memory at all. -/
theorem DtorSafe.root_ne {Γ : Ctx} {hv : Bool} {x : Var} (h : DtorSafe Γ .replace hv x) {v : Var}
    {E : Entry} (hE : Γ v = some E) (hd : E.dtor = true) (hos : E.mode.ownSlot = true)
    (hn : E.ty ≠ .int ∨ E.mode = .rootb) {d : Dep} (hdd : d ∈ E.vdeps) (hnm : d.kind.isName = false) :
    d.root ≠ x := by
  intro hrx
  have h1 := h v E hE hd hos
  unfold hitsMem at h1
  have hg : (E.ty != .int || E.mode == .rootb) = true := by
    rcases hn with h | h <;> simp [h]
  rw [hg, Bool.true_and, List.any_eq_false] at h1
  have := h1 d hdd
  rw [hrx, hnm] at this
  cases hk : d.kind <;> simp_all [Eff.kills]

/-- AGORA-1158: what an effect that may drop a share asks: no owner that
    may run a destructor views memory through a share of `x`. -/
theorem DtorSafe.no_share {Γ : Ctx} {e : Eff} {hv : Bool} {x : Var} (h : DtorSafe Γ e hv x)
    (hk : e.kills hv .share = true) {v : Var} {E : Entry} (hE : Γ v = some E) (hd : E.dtor = true)
    (hos : E.mode.ownSlot = true) (hn : E.ty ≠ .int ∨ E.mode = .rootb) :
    (⟨x, .share⟩ : Dep) ∉ E.vdeps := by
  intro hm
  have h1 := h v E hE hd hos
  unfold hitsMem at h1
  have hg : (E.ty != .int || E.mode == .rootb) = true := by
    rcases hn with h | h <;> simp [h]
  rw [hg, Bool.true_and, List.any_eq_false] at h1
  have := h1 _ hm
  simp [Kind.isName, hk] at this

/-- AGORA-1180: ... nor one of `x`'s own tree, which every change ends. -/
theorem DtorSafe.no_own {Γ : Ctx} {e : Eff} {hv : Bool} {x : Var} (h : DtorSafe Γ e hv x)
    (he : e ≠ .none) {v : Var} {E : Entry} (hE : Γ v = some E) (hd : E.dtor = true)
    (hos : E.mode.ownSlot = true) (hn : E.ty ≠ .int ∨ E.mode = .rootb) :
    (⟨x, .own⟩ : Dep) ∉ E.vdeps := by
  intro hm
  have h1 := h v E hE hd hos
  unfold hitsMem at h1
  have hg : (E.ty != .int || E.mode == .rootb) = true := by
    rcases hn with h | h <;> simp [h]
  rw [hg, Bool.true_and, List.any_eq_false] at h1
  have := h1 _ hm
  simp [Kind.isName, Eff.kills_own he] at this

/-- A memory view of `r` that `hitsMem` does not hit is one `e` spares. -/
theorem hitsMem_kills {e : Eff} {hv : Bool} {r : Var} {E : Entry} (h : hitsMem e hv r E = false)
    (hg : E.ty ≠ .int ∨ E.mode = .rootb) {d : Dep} (hd : d ∈ E.vdeps) (hr : d.root = r)
    (hnm : d.kind.isName = false) : e.kills hv d.kind = false := by
  unfold hitsMem at h
  have hg' : (E.ty != .int || E.mode == .rootb) = true := by rcases hg with h' | h' <;> simp [h']
  rw [hg', Bool.true_and, List.any_eq_false] at h
  have := h d hd
  cases hk : e.kills hv d.kind
  · rfl
  · exact absurd (by simp [hr, hnm, hk]) this

/-- A2-drop.2: no binding `letd` made, armed or not, views `x` in memory:
    what a scope's end asks, so that a moved-out destructor binding keeps
    no view of a binding that is gone (a join may arm it again). -/
def DbindSafe (Γ : Ctx) (x : Var) : Prop :=
  ∀ v E, Γ v = some E → E.dbind = true → E.mode.ownSlot = true → (E.ty ≠ .int ∨ E.mode = .rootb) →
    ∀ d ∈ E.vdeps, d.kind.isName = false → d.root ≠ x

theorem DbindSafe.of_none {Γ : Ctx} (h : ∀ v E, Γ v = some E → E.dbind = false) (x : Var) :
    DbindSafe Γ x :=
  fun v E hE hd => by rw [h v E hE] at hd; cases hd

/-- Agora #633: `x`, if `letd` made it, views nothing of its own in memory:
    what `DbindSafe Γ x` asks of `x` itself.  A destructor frame keeps it for
    its binding (`StmtT.scopeD`): the glue its end calls takes the binding as
    a `sink` argument, which reaches nothing of itself (`CallT`). -/
def DSelf (Γ : Ctx) (x : Var) : Prop :=
  ∀ E, Γ x = some E → E.dbind = true → E.mode.ownSlot = true → (E.ty ≠ .int ∨ E.mode = .rootb) →
    ∀ d ∈ E.vdeps, d.kind.isName = false → d.root ≠ x

theorem DbindSafe.self {Γ : Ctx} {x : Var} (h : DbindSafe Γ x) : DSelf Γ x :=
  fun E hE => h x E hE

theorem DSelf.of_dbind {Γ : Ctx} {x : Var} (h : ∀ E, Γ x = some E → E.dbind = false) : DSelf Γ x :=
  fun E hE hd => by rw [h E hE] at hd; cases hd

/-- A2-drop.2: ... and every one in `Γ`, outside `sp`, is one in `Γ'`: a
    binding never stops being `letd`'s. -/
def DStay (Γ Γ' : Ctx) (sp : List Var) : Prop :=
  ∀ v E, Γ v = some E → E.dbind = true → E.mode.ownSlot = true → v ∉ sp →
    ∃ E', Γ' v = some E' ∧ E'.dbind = true ∧ E'.mode.ownSlot = true

theorem DStay.refl (Γ : Ctx) (sp : List Var) : DStay Γ Γ sp :=
  fun _ E hv hd hos _ => ⟨E, hv, hd, hos⟩

theorem DStay.trans {Γ1 Γ2 Γ3 : Ctx} {sp sp' : List Var} (h1 : DStay Γ1 Γ2 sp) (h2 : DStay Γ2 Γ3 sp')
    (hsp : ∀ v, v ∉ sp → v ∉ sp') : DStay Γ1 Γ3 sp := fun v E hv hd hos hvs => by
  obtain ⟨E2, h2v, hd2, hos2⟩ := h1 v E hv hd hos hvs
  exact h2 v E2 h2v hd2 hos2 (hsp v hvs)

theorem DStay.mono {Γ Γ' : Ctx} {sp sp' : List Var} (h : DStay Γ Γ' sp) (hsp : ∀ v, v ∉ sp' → v ∉ sp) :
    DStay Γ Γ' sp' := fun v E hv hd hos hvs => h v E hv hd hos (hsp v hvs)

/-- A2-drop.2: every binding `letd` made in `Γ'`, outside `sp`, was one in
    `Γ`, and views no more in memory: a destructor binding gains no view. -/
def DKeep (Γ Γ' : Ctx) (sp : List Var) : Prop :=
  ∀ v E', Γ' v = some E' → E'.dbind = true → E'.mode.ownSlot = true → (E'.ty ≠ .int ∨ E'.mode = .rootb) →
    v ∉ sp → ∃ E, Γ v = some E ∧ E.dbind = true ∧ E.mode.ownSlot = true ∧
      (E.ty ≠ .int ∨ E.mode = .rootb) ∧ ∀ d ∈ E'.vdeps, d.kind.isName = false → d ∈ E.vdeps

theorem DKeep.refl (Γ : Ctx) (sp : List Var) : DKeep Γ Γ sp :=
  fun _ E hv hd hos hn _ => ⟨E, hv, hd, hos, hn, fun _ h _ => h⟩

theorem DKeep.trans {Γ1 Γ2 Γ3 : Ctx} {sp sp' : List Var} (h1 : DKeep Γ1 Γ2 sp) (h2 : DKeep Γ2 Γ3 sp')
    (hsp : ∀ v, v ∉ sp' → v ∉ sp) : DKeep Γ1 Γ3 sp' := by
  intro v E3 hv hd hos hn hvs
  obtain ⟨E2, h2', hd2, hos2, hn2, hs2⟩ := h2 v E3 hv hd hos hn hvs
  obtain ⟨E1, h1', hd1, hos1, hn1, hs1⟩ := h1 v E2 h2' hd2 hos2 hn2 (hsp v hvs)
  exact ⟨E1, h1', hd1, hos1, hn1, fun d hdd hnm => hs1 d (hs2 d hdd hnm) hnm⟩

theorem DKeep.mono {Γ Γ' : Ctx} {sp sp' : List Var} (h : DKeep Γ Γ' sp) (hsp : ∀ v, v ∉ sp' → v ∉ sp) :
    DKeep Γ Γ' sp' := fun v E hv hd hos hn hvs => h v E hv hd hos hn (hsp v hvs)

/-- With no binding that runs a destructor, every effect is safe. -/
theorem DtorSafe.of_none {Γ : Ctx} (h : ∀ v E, Γ v = some E → E.dtor = false)
    (e : Eff) (hv : Bool) (x : Var) : DtorSafe Γ e hv x :=
  fun v E hE hd _ => by rw [h v E hE] at hd; cases hd

/-- The end of `x`'s scope: what borrows from it ends, and it is gone. -/
def exitScope (x : Var) (Γ : Ctx) : Ctx := upd (kill .replace false x Γ) x none

/-- At the end of a borrowed parameter `p`'s scope, what depends on `p`
    depends on what `p` borrowed (`D`). -/
def reroot (p : Var) (D : List Dep) (ds : List Dep) : List Dep :=
  ds.flatMap (fun d => if d.root = p then D.map (fun d' => ⟨d'.root, comp d'.kind d.kind⟩) else [d])

def rerootE (p : Var) (D : List Dep) (E : Entry) : Entry :=
  { E with path := reroot p D E.path, held := reroot p D E.held }

@[simp] theorem rerootE_dtor (p : Var) (D : List Dep) (E : Entry) : (rerootE p D E).dtor = E.dtor := rfl
@[simp] theorem rerootE_dbind (p : Var) (D : List Dep) (E : Entry) : (rerootE p D E).dbind = E.dbind := rfl

def exitRoot (p : Var) (D : List Dep) (Γ : Ctx) : Ctx :=
  upd (fun v => (Γ v).map (rerootE p D)) p none

/-- An entry that stays as it is for the whole scope of its binding: a
    borrowed parameter, or an `inout` one that holds no views and is never
    replaced (nothing the body may do to it changes what it depends on, and
    it lives as long as the call). -/
def Entry.fixed (E : Entry) : Prop :=
  E.mode = .rootb ∨ ∃ b, E.mode = .inout b ∧ b ≠ .replace ∧ E.ty.holdsView = false

@[simp] theorem Entry.fixed_def (E : Entry) :
    E.fixed ↔ (E.mode = .rootb ∨ ∃ b, E.mode = .inout b ∧ b ≠ .replace ∧ E.ty.holdsView = false) := Iff.rfl

/-- The dependencies on memory among `ds`, and those by name. -/
def memDeps (ds : List Dep) : List Dep := ds.filter (fun d => !d.kind.isName)
def nameDeps (ds : List Dep) : List Dep := ds.filter (fun d => d.kind.isName)

/-- AGORA-374: a dependency with its index forgotten (`Kind.coarse`). -/
def Dep.coarse (d : Dep) : Dep := ⟨d.root, d.kind.coarse⟩

@[simp] theorem Dep.coarse_root (d : Dep) : d.coarse.root = d.root := rfl
@[simp] theorem Dep.coarse_kind (d : Dep) : d.coarse.kind = d.kind.coarse := rfl

/-- AGORA-374: what a list holds in memory, in the four memory ways: what a
    call hands over of its arguments (`argMem`), which the callee and the
    caller's frame speak of without element indices. -/
def coarseMem (ds : List Dep) : List Dep := (memDeps ds).map Dep.coarse

theorem mem_coarseMem {ds : List Dep} {d : Dep} : d ∈ coarseMem ds ↔ ∃ d0 ∈ memDeps ds, d = d0.coarse := by
  unfold coarseMem; simp only [List.mem_map]; constructor
  · rintro ⟨d0, h, rfl⟩; exact ⟨d0, h, rfl⟩
  · rintro ⟨d0, h, rfl⟩; exact ⟨d0, h, rfl⟩

theorem coarseMem_notName {ds : List Dep} {d : Dep} (h : d ∈ coarseMem ds) : d.kind.isName = false := by
  obtain ⟨d0, h0, rfl⟩ := mem_coarseMem.mp h
  simpa using (List.mem_filter.mp h0).2

theorem coarseMem_notIdx {ds : List Dep} {d : Dep} (h : d ∈ coarseMem ds) : d.kind.isIdx = false := by
  obtain ⟨d0, _, rfl⟩ := mem_coarseMem.mp h; simp

theorem coarseMem_root {ds : List Dep} {d : Dep} (h : d ∈ coarseMem ds) : ∃ d0 ∈ ds, d0.root = d.root ∧
    d0.kind.isName = false := by
  obtain ⟨d0, h0, rfl⟩ := mem_coarseMem.mp h
  obtain ⟨h1, h2⟩ := List.mem_filter.mp h0
  exact ⟨d0, h1, rfl, by simpa using h2⟩

theorem coarseMem_roots {ds : List Dep} {d : Dep} (h : d ∈ coarseMem ds) : d.root ∈ roots (memDeps ds) := by
  obtain ⟨d0, h0, rfl⟩ := mem_coarseMem.mp h
  show d0.root ∈ (memDeps ds).map (·.root)
  exact List.mem_map_of_mem h0

@[simp] theorem memDeps_map_coarse (L : List Dep) : memDeps (L.map Dep.coarse) = coarseMem L := by
  induction L with
  | nil => rfl
  | cons d L ih =>
    simp only [List.map_cons, memDeps, coarseMem, List.filter_cons, Dep.coarse_kind, Kind.coarse_isName] at ih ⊢
    split <;> simp_all

@[simp] theorem nameDeps_map_coarse (L : List Dep) : nameDeps (L.map Dep.coarse) = nameDeps L := by
  induction L with
  | nil => rfl
  | cons d L ih =>
    simp only [List.map_cons, nameDeps, List.filter_cons, Dep.coarse_kind, Kind.coarse_isName] at ih ⊢
    split
    · rename_i hn; rw [ih]; congr 1; obtain ⟨r, k⟩ := d; cases k <;> simp_all [Dep.coarse, Kind.coarse, Kind.isName]
    · exact ih

@[simp] theorem roots_map_coarse (L : List Dep) : roots (L.map Dep.coarse) = roots L := by
  simp [roots, Function.comp_def]

/-- AGORA-374: where nothing names an index, forgetting indices changes nothing. -/
theorem coarseMem_eq {L : List Dep} (h : ∀ e ∈ memDeps L, e.kind.isIdx = false) : coarseMem L = memDeps L := by
  unfold coarseMem
  conv => rhs; rw [← List.map_id (memDeps L)]
  apply List.map_congr_left
  intro e he; obtain ⟨r, k⟩ := e
  simp [Dep.coarse, Kind.coarse_of_not_idx (h _ he)]

theorem Kind.notIdx_of_name {k : Kind} (h : k.isName = true) : k.isIdx = false := by
  cases k <;> simp_all [Kind.isName, Kind.isIdx]

@[simp] theorem Kind.coarse_bound (k : Kind) : k.coarse.bound = k.bound := by cases k <;> rfl

theorem Dep.coarse_eq {d : Dep} (h : d.kind.isIdx = false) : d.coarse = d := by
  cases d; simp [Dep.coarse, Kind.coarse_of_not_idx h]

/-- A name is its own coarse image. -/
theorem Dep.eq_of_coarse_name {d d0 : Dep} (h : d = d0.coarse) (hn : d.kind.isName = true) : d = d0 := by
  subst h; obtain ⟨r, k⟩ := d0; cases k <;> simp_all [Dep.coarse, Kind.coarse, Kind.isName]

theorem coarseMem_mono {a b : List Dep} (h : a ⊆ b) : coarseMem a ⊆ coarseMem b := fun d hd => by
  obtain ⟨d0, h0, rfl⟩ := mem_coarseMem.mp hd
  exact mem_coarseMem.mpr ⟨d0, List.mem_filter.mpr ⟨h (List.mem_filter.mp h0).1, (List.mem_filter.mp h0).2⟩, rfl⟩

theorem mem_roots_of_map_coarse {L : List Dep} {d : Dep} (h : d ∈ L.map Dep.coarse) : d.root ∈ roots L := by
  rw [← roots_map_coarse]; exact List.mem_map_of_mem h

theorem coarseMem_of_notIdx {ds : List Dep} {d : Dep} (h : d ∈ memDeps ds) (hi : d.kind.isIdx = false) :
    d ∈ coarseMem ds :=
  mem_coarseMem.mpr ⟨d, h, by cases d; simp [Dep.coarse, Kind.coarse_of_not_idx hi]⟩

/-- `E'` says no more than `E`: it may be dead where `E` is live, and depend
    on more.  A fixed entry stays as it is; an owner's `path` says nothing
    (an owner is reached through its own slot). -/
structure EntryWeaker (E E' : Entry) : Prop where
  ty    : E'.ty = E.ty
  mode  : E'.mode = E.mode
  fixed : E.fixed → E' = E
  live  : E'.live = true → E.live = true ∧ (E.mode.ownSlot = false → E.path ⊆ E'.path) ∧
            E.held ⊆ E'.held
  /-- A2-drop.2: a binding that may run a destructor stays one and keeps
      what it views, live or not: after a join where one path moved it,
      its slot may still own its value on the other. -/
  dtor  : E.dtor = true → E'.dtor = true ∧ E.held ⊆ E'.held
  /-- ... it is the same binding, made by `letd` or not; only one made by
      `letd` may be armed again (the maybe-moved join), and what it views in
      memory is what the value `letd` gave it views, so no weakening adds to
      it. -/
  dbind : E'.dbind = E.dbind
  raise : E'.dtor = true → E.dtor = true ∨ E.dbind = true
  dheld : E.dbind = true → E.mode.ownSlot = true → (E.ty ≠ .int ∨ E.mode = .rootb) →
            ∀ d, d.kind.isName = false → (d ∈ E'.held ↔ d ∈ E.held)
  /-- Agora #909: a fresh entry stays fresh only as it was: a weakening that
      makes it fresh, or widens a fresh entry's path, would let it reach
      what the frame does not own. (A join of a fresh and a non-fresh
      borrow is not fresh.) Only a live borrow that holds memory matters:
      `FreshOK` asks nothing of the others (an owner's lift adds nothing
      the arguments hold already). -/
  fresh : E'.live = true → E'.ty ≠ .int → E'.mode = .bor → E'.fresh = true →
    E.fresh = true ∧ E'.path ⊆ E.path
  /-- Agora #916: no weakening sets the held-freshness bit of a borrow that
      holds memory: a call lifts such a borrow's `held` without what the
      arguments hold in memory (`RSetup.liftE`), so the stronger entry must
      be lifted so too. AGORA-1179: nor the bit of an owner whose type holds
      views, which says every view its tree holds is one its `held` records
      (`letks`'s literal); an owner of any other type holds nothing in
      memory (`ownHeld`), and its bit says nothing. -/
  heldFresh : E'.ty ≠ .int → (E'.mode = .bor ∨ E'.mode.ownSlot = true ∧ E'.dbind = false ∧ E'.ty.holdsView = true) → E'.heldFresh = true →
    E.heldFresh = true

/-- Closes `EntryWeaker.heldFresh` where the weaker entry's bit is not set
    (a literal, a lift): the hypothesis `hhf` is false. -/
syntax "heldfresh_ew" : tactic
set_option hygiene false in
macro_rules
  | `(tactic| heldfresh_ew) => `(tactic| first
      | (exact absurd hhf Bool.false_ne_true)
      | (cases hhf; done)
      | (simp at hhf; done)
      | (simp [Entry.arm] at hhf; done)
      | (simp_all; done))

/-- Closes `EntryWeaker.fresh` where the weaker entry is not fresh (a literal,
    a lift, an armed or held entry): the hypothesis `hfr` is false. -/
syntax "fresh_ew" : tactic
set_option hygiene false in
macro_rules
  | `(tactic| fresh_ew) => `(tactic| first
      | (exact absurd hfr Bool.false_ne_true)
      | (cases hfr; done)
      | (simp at hfr; done)
      | (simp [Entry.arm] at hfr; done)
      | (simp_all; done))

/-- Agora #909: an own root of a fresh borrow: an owner, or an `inout`
    parameter (whose block is the caller's argument's own). -/
def Mode.frame (m : Mode) : Prop := m = .own ∨ ∃ b, m = .inout b

/-- Agora #909: a fresh binding is a live borrow, holding memory, whose
    path is structural (`.self` / `.inner`, or of a field, `.fld`) and rooted at the frame's own
    bindings (`Mode.frame`), never at a borrowed parameter: a frame cannot
    see what a borrowed parameter views. So nothing the call's arguments
    hold is reached through it (`RSetup.liftE`). AGORA-1180: or a share of
    a frame binding (`arc_new`, `Entry.arcTo`): what lands through it is in
    a block the binding's own tree holds a count of, which no argument's
    change reaches. -/
def FreshE (Γ : Ctx) (E : Entry) : Prop :=
  E.live = true → E.ty ≠ .int → E.mode = .bor → E.fresh = true →
    E.path ≠ [] ∧ ∀ d ∈ E.path, (d.kind = .self ∨ d.kind = .inner ∨ d.kind = .view ∨ d.kind = .share ∨ d.kind.isFld = true) ∧
      ∃ Er, Γ d.root = some Er ∧ Er.mode.frame

def FreshOK (Γ : Ctx) : Prop := ∀ v E, Γ v = some E → FreshE Γ E

/-- Agora #909: what a fresh borrow may be taken from: a frame's own
    binding, or a live fresh borrow (its structural steps stay fresh). -/
def FreshSrc (Γ : Ctx) (y : Var) : Prop :=
  ∃ E, Γ y = some E ∧ (E.mode.frame ∨ (E.mode = .bor ∧ E.fresh = true ∧ E.live = true ∧ E.ty ≠ .int))

/-- Agora #916: what a held-fresh borrow may be taken from: an owner (or an
    `inout` parameter) of a type that holds no views, which holds no memory
    an argument could, or a live held-fresh borrow. Never a borrowed
    parameter: what it holds is its caller's. -/
def HeldSrc (Γ : Ctx) (y : Var) : Prop :=
  ∃ E, Γ y = some E ∧ ((E.mode.ownSlot = true ∧ E.ty.holdsView = false) ∨
    (E.mode = .bor ∧ E.heldFresh = true ∧ E.live = true))

/-- AGORA-937: a parameter's region is no frame binding. Every fresh-bit
    rule relies on this once regions are real (agora #4147). -/
theorem Mode.region_not_frame : ¬ Mode.frame .region := by
  rintro (h | ⟨_, h⟩) <;> cases h

/-- AGORA-937: a parameter's region has no slot of its own. -/
theorem Mode.region_not_ownSlot : Mode.ownSlot .region = false := rfl

/-- AGORA-1197: a mode whose slot owns is not `.dyn` (whose own flag the
    run sets: statically it owns no slot). -/
theorem Mode.ne_dyn_of_ownSlot {m : Mode} (h : m.ownSlot = true) : m ≠ .dyn := by
  rintro rfl; cases h

/-- AGORA-937: a region is never a fresh source: what it stands for is the
    caller's memory. -/
theorem pi_not_fresh {Γ : Ctx} {y : Var} {E : Entry} (hE : Γ y = some E) (hr : E.mode = .region) :
    ¬ FreshSrc Γ y := by
  rintro ⟨E', h', hf⟩; rw [hE] at h'; cases h'; rw [hr] at hf
  rcases hf with hf | ⟨hf, _⟩
  · exact Mode.region_not_frame hf
  · cases hf

/-- AGORA-937: a region is never a held-fresh source either. -/
theorem pi_not_heldSrc {Γ : Ctx} {y : Var} {E : Entry} (hE : Γ y = some E) (hr : E.mode = .region) :
    ¬ HeldSrc Γ y := by
  rintro ⟨E', h', hf⟩; rw [hE] at h'; cases h'; rw [hr] at hf
  rcases hf with ⟨hf, _⟩ | ⟨hf, _⟩ <;> cases hf

@[simp] theorem Entry.fresh_vdeps (E : Entry) (f : Bool) : ({ E with fresh := f } : Entry).vdeps = E.vdeps := rfl

theorem Entry.with_fresh_eq {E : Entry} (h : E.fresh = false) : ({ E with fresh := false } : Entry) = E := by
  cases E; simp_all

theorem Entry.with_fresh_held_eq {E : Entry} (h : E.fresh = false) (h' : E.heldFresh = false) :
    ({ E with fresh := false, heldFresh := false } : Entry) = E := by
  cases E; simp_all

/-- Closes a rule's `f = true → …` premise where the bit is not set. -/
syntax "fresh_src" : tactic
macro_rules
  | `(tactic| fresh_src) => `(tactic| first
      | (intro h; exact absurd h Bool.false_ne_true)
      | (intro h; cases h))

/-- AGORA-1408: closes a literal's `sliceFlat` premise where its types are
    known (a slice of view-holding elements is no field). -/
syntax "slice_flat" : tactic
macro_rules
  | `(tactic| slice_flat) => `(tactic| first
      | exact ⟨rfl, rfl⟩
      | (constructor <;> first | rfl | simp_all [Ty.sliceFlat]))

theorem FreshE.of_fresh {Γ : Ctx} {E : Entry} (h : E.fresh = false) : FreshE Γ E :=
  fun _ _ _ hf => absurd (h ▸ hf) Bool.false_ne_true

theorem FreshE.of_live {Γ : Ctx} {E : Entry} (h : E.live = false) : FreshE Γ E :=
  fun hl => absurd (h ▸ hl) Bool.false_ne_true

/-- A context of entries none of which is fresh. -/
theorem FreshOK.of_none {Γ : Ctx} (h : ∀ v E, Γ v = some E → E.fresh = false) : FreshOK Γ :=
  fun v E hv => FreshE.of_fresh (h v E hv)

/-- An entry's freshness survives a context whose roots keep their modes. -/
theorem FreshE.mono {Γ Γ' : Ctx} {E : Entry} (h : FreshE Γ E)
    (hr : ∀ r Er, Γ r = some Er → Er.mode.frame → ∃ Er', Γ' r = some Er' ∧ Er'.mode.frame) :
    FreshE Γ' E := fun hl hn hb hf => by
  obtain ⟨hne, hd⟩ := h hl hn hb hf
  refine ⟨hne, fun d hdd => ?_⟩
  obtain ⟨hk, Er, hEr, hm⟩ := hd d hdd
  exact ⟨hk, hr d.root Er hEr hm⟩

theorem killE_live_le {e : Eff} {hv : Bool} {x : Var} {E : Entry} (h : (killE e hv x E).live = true) :
    E.live = true := by
  unfold killE at h; split at h
  · simp at h
  · exact h

theorem FreshOK.kill {Γ : Ctx} (h : FreshOK Γ) (e : Eff) (hv : Bool) (x : Var) : FreshOK (kill e hv x Γ) := by
  intro v E' hv'
  simp only [A2.kill] at hv'
  obtain ⟨E, hE, rfl⟩ := Option.map_eq_some_iff.mp hv'
  have hk : ∀ E0 : Entry, (killE e hv x E0).ty = E0.ty ∧ (killE e hv x E0).mode = E0.mode ∧
      (killE e hv x E0).fresh = E0.fresh ∧ (killE e hv x E0).path = E0.path := by
    intro E0; unfold killE; split <;> simp
  intro hl hn hb hf
  rw [(hk E).1] at hn; rw [(hk E).2.1] at hb; rw [(hk E).2.2.1] at hf; rw [(hk E).2.2.2]
  obtain ⟨hne, hd⟩ := h v E hE (killE_live_le hl) hn hb hf
  refine ⟨hne, fun d hdd => ?_⟩
  obtain ⟨hkd, Er, hEr, hm⟩ := hd d hdd
  exact ⟨hkd, killE e hv x Er, by simp [A2.kill, hEr], by rw [(hk Er).2.1]; exact hm⟩

/-- Binding `x` to `E`: `E` is fresh in the new context, and `x` keeps a
    frame mode if it had one (a fresh borrow may be rooted at it). -/
theorem FreshOK.setE {Γ : Ctx} (h : FreshOK Γ) {x : Var} {E : Entry} (hE : FreshE (A2.setE Γ x E) E)
    (hx : ∀ Ex, Γ x = some Ex → Ex.mode.frame → E.mode.frame) : FreshOK (A2.setE Γ x E) := by
  have hr : ∀ r Er, Γ r = some Er → Er.mode.frame → ∃ Er', A2.setE Γ x E r = some Er' ∧ Er'.mode.frame := by
    intro r Er hEr hm
    by_cases hrx : r = x
    · subst hrx; exact ⟨E, by simp [A2.setE, upd], hx Er hEr hm⟩
    · exact ⟨Er, by simp [A2.setE, upd, hrx, hEr], hm⟩
  intro v E' hv'
  by_cases hvx : v = x
  · subst hvx; simp only [A2.setE, upd, ite_true, Option.some.injEq] at hv'; subst hv'; exact hE
  · simp only [A2.setE, upd, hvx, ite_false] at hv'
    exact (h v E' hv').mono hr

/-- ... in particular an entry that is not fresh, where `x` keeps its mode. -/
theorem FreshOK.setE_same {Γ : Ctx} (h : FreshOK Γ) {x : Var} {E : Entry}
    (hE : E.fresh = false ∨ E.live = false) (hx : ∀ Ex, Γ x = some Ex → Ex.mode = E.mode) :
    FreshOK (A2.setE Γ x E) :=
  h.setE (by rcases hE with hE | hE; exact FreshE.of_fresh hE; exact FreshE.of_live hE)
    (fun Ex hEx hm => by rw [← hx Ex hEx]; exact hm)

/-- A slot emptied by a replace: a fresh borrow rooted at it ends with it. -/
theorem FreshOK.remove {Γ : Ctx} (h : FreshOK Γ) (hv : Bool) (x : Var) :
    FreshOK (upd (A2.kill .replace hv x Γ) x none) := by
  have hk := FreshOK.kill h .replace hv x
  intro v E' hv' hl hn hb hf
  by_cases hvx : v = x
  · subst hvx; simp [upd] at hv'
  simp only [upd, hvx, ite_false] at hv'
  obtain ⟨hne, hd⟩ := hk v E' hv' hl hn hb hf
  refine ⟨hne, fun d hdd => ?_⟩
  obtain ⟨hkd, Er, hEr, hm⟩ := hd d hdd
  refine ⟨hkd, Er, ?_, hm⟩
  have hdx : d.root ≠ x := by
    intro hdx
    simp only [A2.kill] at hv'
    obtain ⟨E, hE, rfl⟩ := Option.map_eq_some_iff.mp hv'
    have hp : (killE .replace hv x E).path = E.path := by unfold killE; split <;> rfl
    have hmo : (killE .replace hv x E).mode = E.mode := by unfold killE; split <;> rfl
    have hty : (killE .replace hv x E).ty = E.ty := by unfold killE; split <;> rfl
    rw [hp] at hdd; rw [hmo] at hb; rw [hty] at hn
    have hhit : hits .replace hv x E = true := by
      unfold hits
      simp only [Bool.and_eq_true, Bool.or_eq_true, bne_iff_ne, ne_eq, List.any_eq_true, beq_iff_eq]
      refine ⟨Or.inl hn, d, ?_, hdx, by cases d.kind <;> rfl⟩
      simp [Entry.vdeps, hb, Mode.ownSlot, hdd]
    unfold killE at hl; rw [ite_eq_left hhit] at hl; cases hl
  simpa [upd, hdx] using hEr

/-- Ending `x`'s scope: a fresh borrow rooted at `x` is ended with it
    (`FreshOK.remove` at `hv = false`). -/
theorem FreshOK.exitScope {Γ : Ctx} (h : FreshOK Γ) (x : Var) : FreshOK (A2.exitScope x Γ) :=
  h.remove false x

/-- AGORA-1077: `v` reaches `r` in memory: one of `v`'s memory
    dependencies is rooted at `r`, or at a live borrowed parameter that
    reaches `r` (a borrowed parameter's dependencies are its own, and its
    scope's end hands them to what depended on it, `exitRoot`). -/
inductive Reaches (Γ : Ctx) : Var → Var → Prop
  | dir {v : Var} {E : Entry} {d : Dep} : Γ v = some E → d ∈ E.vdeps → d.kind.isName = false →
      (d.kind = .own → d.root ≠ v) → Reaches Γ v d.root
  | thru {v p r : Var} {Ep : Entry} : Reaches Γ v p → Γ p = some Ep → Ep.mode = .rootb → Ep.live = true →
      Reaches Γ p r → Reaches Γ v r

/-- AGORA-1077: what a context relates of reach, a smaller one relates
    too: each entry depends in memory on no more, is of the same mode, and
    lives only where it lived. -/
def ReachLe (Γ' Γ : Ctx) : Prop :=
  ∀ w E', Γ' w = some E' → ∃ E, Γ w = some E ∧ E'.mode = E.mode ∧ (E'.live = true → E.live = true) ∧
    ∀ d ∈ E'.vdeps, d.kind.isName = false → d ∈ E.vdeps

theorem ReachLe.reaches {Γ' Γ : Ctx} (hle : ReachLe Γ' Γ) {v r : Var} (h : Reaches Γ' v r) :
    Reaches Γ v r := by
  induction h with
  | dir hv hd hn ho =>
    obtain ⟨E, hE, _, _, hsub⟩ := hle _ _ hv
    exact .dir hE (hsub _ hd hn) hn ho
  | thru _ hp hm hl _ ih1 ih2 =>
    obtain ⟨E, hE, hmo, hli, _⟩ := hle _ _ hp
    exact .thru ih1 hE (hmo ▸ hm) (hli hl) ih2

theorem ReachLe.refl (Γ : Ctx) : ReachLe Γ Γ := fun _ E h => ⟨E, h, rfl, id, fun _ hd _ => hd⟩

theorem ReachLe.trans {Γ1 Γ2 Γ3 : Ctx} (h1 : ReachLe Γ1 Γ2) (h2 : ReachLe Γ2 Γ3) : ReachLe Γ1 Γ3 :=
  fun w E1 hw => by
    obtain ⟨E2, h2w, hm1, hl1, hs1⟩ := h1 w E1 hw
    obtain ⟨E3, h3w, hm2, hl2, hs2⟩ := h2 w E2 h2w
    exact ⟨E3, h3w, hm1.trans hm2, hl2 ∘ hl1, fun d hd hn => hs2 d (hs1 d hd hn) hn⟩

/-- A kill only ends entries. -/
theorem ReachLe.kill (e : Eff) (hv : Bool) (x : Var) (Γ : Ctx) : ReachLe (A2.kill e hv x Γ) Γ := by
  intro w E' hw
  simp only [A2.kill] at hw
  cases hE : Γ w with
  | none => rw [hE] at hw; cases hw
  | some E =>
    rw [hE] at hw; cases hw
    unfold A2.killE; split
    · exact ⟨E, rfl, rfl, fun h => by simp at h, fun d hd _ => by simpa [Entry.vdeps] using hd⟩
    · exact ⟨E, rfl, rfl, id, fun d hd _ => hd⟩

/-- Removing a binding. -/
theorem ReachLe.remove (Γ' Γ : Ctx) (h : ReachLe Γ' Γ) (x : Var) : ReachLe (upd Γ' x none) Γ := by
  intro w E' hw
  by_cases hwx : w = x
  · subst hwx; simp [upd] at hw
  · exact h w E' (by simpa [upd, hwx] using hw)

/-- What a binding `x` may depend on without reaching itself: not `x`, nor
    a live borrowed parameter that reaches `x`. -/
def NoReachX (Γ : Ctx) (x : Var) (d : Dep) : Prop :=
  d.root ≠ x ∧ ∀ Ep, Γ d.root = some Ep → Ep.mode = .rootb → Ep.live = true → ¬ Reaches Γ d.root x

theorem NoReachX.le {Γ' Γ : Ctx} (hle : ReachLe Γ' Γ) {x : Var} {d : Dep} (h : NoReachX Γ x d) :
    NoReachX Γ' x d := by
  refine ⟨h.1, fun Ep hp hm hl hr => ?_⟩
  obtain ⟨E, hE, hmo, hli, _⟩ := hle _ _ hp
  exact h.2 E hE (hmo ▸ hm) (hli hl) (hle.reaches hr)

/-- Setting `x` to an entry that is no live borrowed parameter: a reach
    from another binding never passes through `x`. -/
theorem Reaches.setE_ne {Γ : Ctx} {x : Var} {E' : Entry} (hx : E'.mode = .rootb → E'.live = false)
    {v r : Var} (h : Reaches (upd Γ x (some E')) v r) (hv : v ≠ x) : Reaches Γ v r := by
  induction h with
  | dir hw hd hn ho =>
    rename_i w Ew d
    exact .dir (by simpa [upd, hv] using hw) hd hn ho
  | @thru w p r' Ep h1 hp hm hl h2 ih1 ih2 =>
    have hpx : p ≠ x := fun h => by
      subst h; simp [upd] at hp; subst hp; rw [hx hm] at hl; cases hl
    exact .thru (ih1 hv) (by simpa [upd, hpx] using hp) hm hl (ih2 hpx)

/-- ... and one from `x` takes a first step through its new entry. -/
theorem Reaches.setE_self {Γ : Ctx} {x : Var} {E' : Entry} (hx : E'.mode = .rootb → E'.live = false)
    {v r : Var} (h : Reaches (upd Γ x (some E')) v r) (hvx : v = x) :
    ∃ d ∈ E'.vdeps, d.kind.isName = false ∧ (d.kind = .own → d.root ≠ x) ∧ (d.root = r ∨
      ∃ Ep, d.root ≠ x ∧ Γ d.root = some Ep ∧ Ep.mode = .rootb ∧ Ep.live = true ∧ Reaches Γ d.root r) := by
  induction h with
  | dir hw hd hn ho =>
    subst hvx; simp [upd] at hw; subst hw
    exact ⟨_, hd, hn, ho, Or.inl rfl⟩
  | @thru w p r' Ep h1 hp hm hl h2 ih1 _ =>
    have hpx : p ≠ x := fun h => by
      subst h; simp [upd] at hp; subst hp; rw [hx hm] at hl; cases hl
    have hp' : Γ p = some Ep := by simpa [upd, hpx] using hp
    have h2' := Reaches.setE_ne hx h2 hpx
    obtain ⟨d, hd, hn, ho, hr⟩ := ih1 hvx
    refine ⟨d, hd, hn, ho, Or.inr ?_⟩
    rcases hr with hr | ⟨Eq, hqx, hq, hqm, hql, hqr⟩
    · rw [hr]; exact ⟨Ep, hpx, hp', hm, hl, h2'⟩
    · exact ⟨Eq, hqx, hq, hqm, hql, .thru hqr hp' hm hl h2'⟩

/-- A context's live entries depend only on roots it has.  (An integer's
    dependencies say nothing: it holds no memory.)  A2-drop.2: so does, in
    memory, an owner that may run a destructor, live or not: its views are
    what the destructor will read. -/
structure CtxWF (Γ : Ctx) : Prop where
  live : ∀ v E, Γ v = some E → E.live = true → (E.ty ≠ .int ∨ E.mode = .rootb) → ∀ r ∈ roots E.vdeps,
    ∃ Er, Γ r = some Er ∧ Er.mode.isRoot = true
  dtor : ∀ v E, Γ v = some E → E.dbind = true → E.mode.ownSlot = true → (E.ty ≠ .int ∨ E.mode = .rootb) →
    ∀ d ∈ E.vdeps, d.kind.isName = false → ∃ Er, Γ d.root = some Er ∧ Er.mode.isRoot = true
  /-- ... and only a binding `letd` made may run one ... -/
  arm  : ∀ v E, Γ v = some E → E.dtor = true → E.dbind = true
  /-- ... of a type that holds views. -/
  view : ∀ v E, Γ v = some E → E.dbind = true → E.ty.holdsView = true

/-- AGORA-1077: no live binding depends in memory on itself, directly or
    through live borrowed parameters (a tree that held a view through a
    share of its own owner would keep that view valid only while the share
    stays, which an edit of the tree may drop).  Meant as a field of the
    memory invariant, which has the borrowed parameters' anchors that keep
    it at their scopes' ends (`A2/COUNT_DESIGN.md`). -/
def NoSelf (Γ : Ctx) : Prop :=
  ∀ v E, Γ v = some E → E.live = true → (E.ty ≠ .int ∨ E.mode = .rootb) → ¬ Reaches Γ v v

/-- ... so no live binding holds a dependency rooted at itself. -/
theorem NoSelf.dir {Γ : Ctx} (h : NoSelf Γ) {v : Var} {E : Entry} (hv : Γ v = some E) (hl : E.live = true)
    (hn : E.ty ≠ .int ∨ E.mode = .rootb) {d : Dep} (hd : d ∈ E.vdeps) (hnm : d.kind.isName = false)
    (ho : d.kind ≠ .own) : d.root ≠ v := fun he => by
  have := Reaches.dir hv hd hnm (fun hk => absurd hk ho); rw [he] at this; exact h v E hv hl hn this

/-- A context whose entries are another's, with no more memory
    dependencies, the same modes and types, and live only where they were. -/
theorem NoSelf.le {Γ' Γ : Ctx} (h0 : NoSelf Γ) (hle : ReachLe Γ' Γ)
    (hty : ∀ w E', Γ' w = some E' → ∃ E, Γ w = some E ∧ E'.ty = E.ty) : NoSelf Γ' := by
  intro v E hv hl hn hr
  obtain ⟨E0, h0v, hm, hl0, _⟩ := hle v E hv
  obtain ⟨E1, h1v, ht⟩ := hty v E hv
  rw [h0v] at h1v; cases h1v
  exact h0 v E0 h0v (hl0 hl) (by rw [← ht, ← hm]; exact hn) (hle.reaches hr)

theorem kill_ty_eq {Γ : Ctx} {e : Eff} {hv : Bool} {x : Var} :
    ∀ w E', A2.kill e hv x Γ w = some E' → ∃ E, Γ w = some E ∧ E'.ty = E.ty := by
  intro w E' hw
  simp only [A2.kill] at hw
  cases hE : Γ w with
  | none => rw [hE] at hw; cases hw
  | some E => rw [hE] at hw; cases hw; exact ⟨E, rfl, by unfold A2.killE; split <;> rfl⟩

theorem NoSelf.kill {Γ : Ctx} (h : NoSelf Γ) (e : Eff) (hv : Bool) (x : Var) : NoSelf (A2.kill e hv x Γ) :=
  h.le (ReachLe.kill e hv x Γ) kill_ty_eq

theorem NoSelf.exitScope {Γ : Ctx} (h : NoSelf Γ) (x : Var) : NoSelf (A2.exitScope x Γ) :=
  h.le (ReachLe.remove _ _ (ReachLe.kill _ _ _ _) x) fun w E' hw' => by
    have hwx : w ≠ x := fun h => by subst h; simp [A2.exitScope, upd] at hw'
    exact kill_ty_eq w E' (by simpa [A2.exitScope, upd, hwx] using hw')

/-- AGORA-1159: no live binding holds a memory dependency rooted at itself:
    `NoSelf`'s first step, a fact of the typing alone (the reach through
    borrowed parameters needs the memory invariant's anchors, `NoSelf`).
    The renaming of a callee's body asks it of the callee's contexts: a
    binding's lift is what its rule binds there but for what it held
    rooted at itself (`A2/Rename.lean`). -/
def NoSelfDep (Γ : Ctx) : Prop :=
  ∀ v E, Γ v = some E → E.live = true → (E.ty ≠ .int ∨ E.mode = .rootb) →
    ∀ d ∈ E.vdeps, d.kind.isName = false → d.kind ≠ .own → d.root ≠ v

theorem NoSelf.noSelfDep {Γ : Ctx} (h : NoSelf Γ) : NoSelfDep Γ :=
  fun _ _ hv hl hn _ hd hnm ho => h.dir hv hl hn hd hnm ho

theorem NoSelfDep.le {Γ' Γ : Ctx} (h0 : NoSelfDep Γ) (hle : ReachLe Γ' Γ)
    (hty : ∀ w E', Γ' w = some E' → ∃ E, Γ w = some E ∧ E'.ty = E.ty) : NoSelfDep Γ' := by
  intro v E hv hl hn d hd hnm
  obtain ⟨E0, h0v, hm, hl0, hsub⟩ := hle v E hv
  obtain ⟨E1, h1v, ht⟩ := hty v E hv
  rw [h0v] at h1v; cases h1v
  exact h0 v E0 h0v (hl0 hl) (by rw [← ht, ← hm]; exact hn) d (hsub d hd hnm) hnm

theorem NoSelfDep.kill {Γ : Ctx} (h : NoSelfDep Γ) (e : Eff) (hv : Bool) (x : Var) :
    NoSelfDep (A2.kill e hv x Γ) :=
  h.le (ReachLe.kill e hv x Γ) kill_ty_eq

theorem NoSelfDep.exitScope {Γ : Ctx} (h : NoSelfDep Γ) (x : Var) : NoSelfDep (A2.exitScope x Γ) :=
  h.le (ReachLe.remove _ _ (ReachLe.kill _ _ _ _) x) fun w E' hw' => by
    have hwx : w ≠ x := fun h => by subst h; simp [A2.exitScope, upd] at hw'
    exact kill_ty_eq w E' (by simpa [A2.exitScope, upd, hwx] using hw')

/-- Setting `x` to an entry that holds nothing in memory rooted at `x`. -/
theorem NoSelfDep.updSome {Γ : Ctx} (h : NoSelfDep Γ) {x : Var} {E' : Entry}
    (hE : E'.live = true → (E'.ty ≠ .int ∨ E'.mode = .rootb) → ∀ d ∈ E'.vdeps, d.kind.isName = false →
      d.kind ≠ .own → d.root ≠ x) : NoSelfDep (upd Γ x (some E')) := by
  intro v E hv hl hn d hd hnm ho
  by_cases hvx : v = x
  · subst hvx; simp [upd] at hv; subst hv; exact hE hl hn d hd hnm ho
  · exact h v E (by simpa [upd, hvx] using hv) hl hn d hd hnm ho

theorem NoSelfDep.setE {Γ : Ctx} (h : NoSelfDep Γ) {x : Var} {E' : Entry}
    (hE : E'.live = true → (E'.ty ≠ .int ∨ E'.mode = .rootb) → ∀ d ∈ E'.vdeps, d.kind.isName = false → d.kind ≠ .own →
      d.root ≠ x) : NoSelfDep (A2.setE Γ x E') :=
  h.updSome hE

/-- ... so an entry that is bound where nothing was, depending on bound
    roots only. -/
theorem NoSelfDep.add {Γ : Ctx} (h : NoSelfDep Γ) {x : Var} (hx : Γ x = none) {E : Entry}
    (hE : E.live = true → (E.ty ≠ .int ∨ E.mode = .rootb) → ∀ r ∈ roots E.vdeps,
      ∃ Er, Γ r = some Er ∧ Er.mode.isRoot = true) : NoSelfDep (A2.setE Γ x E) :=
  h.setE fun hl hn d hd _ _ he => by
    obtain ⟨Er, hEr, _⟩ := hE hl hn d.root (List.mem_map_of_mem hd)
    rw [he, hx] at hEr; cases hEr

/-- AGORA-1077: setting `x` to an entry that is no live borrowed
    parameter keeps no binding reaching itself, if what the entry depends
    on is not `x` and reaches `x` through no borrowed parameter. -/
theorem noSelf_upd {Γ : Ctx} {x : Var} {E' : Entry}
    (h0 : NoSelf Γ)
    (hx : E'.mode = .rootb → E'.live = false)
    (hS : E'.live = true → (E'.ty ≠ .int ∨ E'.mode = .rootb) → ∀ d ∈ E'.vdeps, d.kind.isName = false → (d.kind = .own → d.root ≠ x) →
      NoReachX Γ x d) :
    NoSelf (upd Γ x (some E')) := by
  intro v E hv hl hn hr
  by_cases hvx : v = x
  · subst hvx; simp [upd] at hv; subst hv
    obtain ⟨d, hd, hnm, ho, hdr⟩ := Reaches.setE_self hx hr rfl
    obtain ⟨hne, hnr⟩ := hS hl hn d hd hnm ho
    rcases hdr with hdr | ⟨Ep, _, hp, hm, hpl, hpr⟩
    · exact hne hdr
    · exact hnr Ep hp hm hpl hpr
  · exact h0 v E (by simpa [upd, hvx] using hv) hl hn (Reaches.setE_ne hx hr hvx)

/-- ... and what `x`'s old entry depended on reaches `x` through no
    borrowed parameter. -/
theorem noSelf_old {Γ : Ctx} {x : Var} {E : Entry}
    (h0 : NoSelf Γ)
    (hx : Γ x = some E) (hl : E.live = true) (hn : E.ty ≠ .int ∨ E.mode = .rootb) {d : Dep} (hd : d ∈ E.vdeps)
    (hnm : d.kind.isName = false) (ho : d.kind = .own → d.root ≠ x) : NoReachX Γ x d :=
  ⟨fun he => by have := Reaches.dir hx hd hnm ho; rw [he] at this; exact h0 x E hx hl hn this,
   fun _ hp hm hpl hr => h0 x E hx hl hn (.thru (.dir hx hd hnm ho) hp hm hpl hr)⟩

/-- What a live borrowed parameter reaches is a root (`CtxWF.live`). -/
theorem CtxWF.reach_root {Γ : Ctx} (h : CtxWF Γ) {p r : Var} (hr : Reaches Γ p r) :
    ∀ Ep, Γ p = some Ep → Ep.mode = .rootb → Ep.live = true → ∃ Er, Γ r = some Er ∧ Er.mode.isRoot = true := by
  induction hr with
  | @dir v E d hv hd _ =>
    intro Ep hp hm hl
    rw [hv] at hp; cases hp
    exact h.live v E hv hl (Or.inr hm) d.root (List.mem_map_of_mem hd)
  | thru _ hp hm hl _ _ ih2 => intro _ _ _ _; exact ih2 _ hp hm hl

/-- AGORA-1077: binding a fresh `x`, whose live entry depends on bound
    roots only: a reach from a live binding never lands on `x`... -/
theorem Reaches.add_ne {Γ : Ctx} (h : CtxWF Γ) {x : Var} (hx : Γ x = none) {E : Entry}
    (hE : E.live = true → (E.ty ≠ .int ∨ E.mode = .rootb) → ∀ r ∈ roots E.vdeps,
      ∃ Er, Γ r = some Er ∧ Er.mode.isRoot = true)
    {a b : Var} (hr : Reaches (upd Γ x (some E)) a b) :
    (∀ Ea, upd Γ x (some E) a = some Ea → Ea.live = true ∧ (Ea.ty ≠ .int ∨ Ea.mode = .rootb)) → b ≠ x := by
  induction hr with
  | @dir v Ev d hv hd _ =>
    intro hs he
    obtain ⟨hl, hn⟩ := hs Ev hv
    have hrt : d.root ∈ roots Ev.vdeps := List.mem_map_of_mem hd
    by_cases hvx : v = x
    · have hv2 : E = Ev := by simpa [upd, hvx] using hv
      subst hv2
      obtain ⟨Er, hEr, _⟩ := hE hl hn _ hrt
      rw [he, hx] at hEr; cases hEr
    · have hv2 : Γ v = some Ev := by simpa [upd, hvx] using hv
      obtain ⟨Er, hEr, _⟩ := h.live v Ev hv2 hl hn _ hrt
      rw [he, hx] at hEr; cases hEr
  | thru _ hp hm hl _ _ ih2 =>
    intro _; exact ih2 (fun Ea h' => by rw [hp] at h'; cases h'; exact ⟨hl, Or.inr hm⟩)

/-- ... so a reach from another live binding is one of before. -/
theorem Reaches.add_back {Γ : Ctx} (h : CtxWF Γ) {x : Var} (hx : Γ x = none) {E : Entry}
    (hE : E.live = true → (E.ty ≠ .int ∨ E.mode = .rootb) → ∀ r ∈ roots E.vdeps,
      ∃ Er, Γ r = some Er ∧ Er.mode.isRoot = true)
    {a b : Var} (hr : Reaches (upd Γ x (some E)) a b) : a ≠ x →
    (∀ Ea, upd Γ x (some E) a = some Ea → Ea.live = true ∧ (Ea.ty ≠ .int ∨ Ea.mode = .rootb)) →
    Reaches Γ a b := by
  induction hr with
  | dir hv hd hnm ho => intro hvx _; exact .dir (by simpa [upd, hvx] using hv) hd hnm ho
  | @thru v p r Ep h1 hp hm hl _ ih1 ih2 =>
    intro hvx hs
    have hpx : p ≠ x := Reaches.add_ne h hx hE h1 hs
    have hs2 : ∀ Ea, upd Γ x (some E) p = some Ea → Ea.live = true ∧ (Ea.ty ≠ .int ∨ Ea.mode = .rootb) :=
      fun Ea h' => by rw [hp] at h'; cases h'; exact ⟨hl, Or.inr hm⟩
    have hp' : Γ p = some Ep := by simpa [upd, hpx] using hp
    exact .thru (ih1 hvx hs) hp' hm hl (ih2 hpx hs2)

theorem noSelf_add {Γ : Ctx} (h : CtxWF Γ) (h0 : NoSelf Γ) {x : Var} (hx : Γ x = none) {E : Entry}
    (hE : E.live = true → (E.ty ≠ .int ∨ E.mode = .rootb) → ∀ r ∈ roots E.vdeps,
      ∃ Er, Γ r = some Er ∧ Er.mode.isRoot = true) :
    NoSelf (upd Γ x (some E)) := by
  intro v Ev hv hl hn hr
  have hs : ∀ Ea, upd Γ x (some E) v = some Ea → Ea.live = true ∧ (Ea.ty ≠ .int ∨ Ea.mode = .rootb) :=
    fun Ea h' => by rw [hv] at h'; cases h'; exact ⟨hl, hn⟩
  have hvx : v ≠ x := Reaches.add_ne h hx hE hr hs
  have hv' : Γ v = some Ev := by simpa [upd, hvx] using hv
  exact h0 v Ev hv' hl hn (Reaches.add_back h hx hE hr hvx hs)

/-- A reach from a live borrowed parameter ends with a step out of a live
    borrowed parameter. -/
theorem Reaches.last {Γ : Ctx} {p r : Var} (hr : Reaches Γ p r) :
    ∀ Ep, Γ p = some Ep → Ep.mode = .rootb → Ep.live = true → ∃ q Eq, Γ q = some Eq ∧ Eq.mode = .rootb ∧
      Eq.live = true ∧ ∃ d ∈ Eq.vdeps, d.kind.isName = false ∧ d.root = r := by
  induction hr with
  | @dir v E d hv hd hnm =>
    intro Ep hp hm hl
    rw [hv] at hp; cases hp
    exact ⟨v, E, hv, hm, hl, d, hd, hnm, rfl⟩
  | thru _ hp hm hl _ _ ih2 => intro _ _ _ _; exact ih2 _ hp hm hl

/-- So a borrow (no root) is reached from no live borrowed parameter. -/
theorem CtxWF.noReachX_nonroot {Γ : Ctx} (h : CtxWF Γ) {x : Var} {E : Entry} (hx : Γ x = some E)
    (hm : E.mode.isRoot = false) {d : Dep} (hd : d.root ≠ x) : NoReachX Γ x d :=
  ⟨hd, fun Ep hp hpm hpl hr => by
    obtain ⟨Er, hEr, hro⟩ := h.reach_root hr Ep hp hpm hpl
    rw [hx] at hEr; cases hEr; rw [hm] at hro; cases hro⟩

/-- What a live borrowed parameter reaches is bound. -/
theorem CtxWF.reach_bound {Γ : Ctx} (h : CtxWF Γ) {p r : Var} (hr : Reaches Γ p r) :
    ∀ Ep, Γ p = some Ep → Ep.mode = .rootb → Ep.live = true → ∃ Er, Γ r = some Er := by
  induction hr with
  | @dir v E d hv hd _ =>
    intro Ep hp hm hl
    rw [hv] at hp; cases hp
    obtain ⟨Er, hEr, _⟩ := h.live v E hv hl (Or.inr hm) d.root (List.mem_map_of_mem hd)
    exact ⟨Er, hEr⟩
  | thru _ hp hm hl _ _ ih2 => intro _ _ _ _; exact ih2 _ hp hm hl

instance {Γ : Ctx} : CoeFun (CtxWF Γ) (fun _ => ∀ v E, Γ v = some E → E.live = true →
    (E.ty ≠ .int ∨ E.mode = .rootb) → ∀ r ∈ roots E.vdeps, ∃ Er, Γ r = some Er ∧ Er.mode.isRoot = true) :=
  ⟨CtxWF.live⟩

/-- May a binding in this mode undergo effect `e`? -/
def canDo (m : Mode) (e : Eff) : Prop :=
  m = .own ∨ ∃ b, m = .inout b ∧ e.le b

/-- A binding that may undergo an effect owns its slot. -/
theorem canDo.ownSlot {m : Mode} {e : Eff} (h : canDo m e) : m.ownSlot = true := by
  rcases h with h | ⟨b, h, _⟩ <;> rw [h] <;> rfl

/-- ... so it is no borrowed parameter. -/
theorem canDo.not_rootb {m : Mode} {e : Eff} (h : canDo m e) : m ≠ .rootb := fun h' => by
  have := h.ownSlot; rw [h'] at this; cases this

theorem canDo_replace_cases {m : Mode} (h : canDo m .replace) : m = .own ∨ m = .inout .replace := by
  rcases h with h | ⟨b, h, hle⟩
  · exact Or.inl h
  · right; rw [h]; cases b <;> simp_all [Eff.le, Eff.leb]

theorem Mode.isRoot_of_ownSlot {m : Mode} (h : m.ownSlot = true) : m.isRoot = true := by
  cases m <;> simp_all [Mode.ownSlot, Mode.isRoot]

/-- What `D` holds by name names bindings that are still bound and live
    (a binding replaced, moved or gone ends what holds it by name), of the
    type the capturing closure's code expects (one that holds no views: a
    binding that holds views is captured by handle), that own their slot,
    and that allow what the closure may do to them.  Such a binding holds
    nothing (its type holds no views), so no change to another binding
    ends it. -/
def DepsNamed (Γ : Ctx) (D : List Dep) : Prop :=
  ∀ d ∈ D, ∀ b t, d.kind = .name b t →
    ∃ Er, Γ d.root = some Er ∧ Er.live = true ∧ Er.held = [] ∧ Er.ty = t ∧ Er.mode.ownSlot = true ∧
      (b = .none ∨ canDo Er.mode b) ∧ t.holdsView = false

def NameOK (Γ : Ctx) (E : Entry) : Prop := DepsNamed Γ E.vdeps

/-- AGORA-374: forgetting indices keeps every name. -/
theorem DepsNamed.map_coarse {Γ : Ctx} {D : List Dep} (h : DepsNamed Γ D) : DepsNamed Γ (D.map Dep.coarse) := by
  intro d hd b t hk
  obtain ⟨d0, h0, rfl⟩ := List.mem_map.mp hd
  have : d0.kind = .name b t := by obtain ⟨r, k⟩ := d0; cases k <;> simp_all [Dep.coarse, Kind.coarse]
  exact h d0 h0 b t this

def NameWF (Γ : Ctx) : Prop :=
  ∀ v E, Γ v = some E → E.live = true → (E.ty ≠ .int ∨ E.mode = .rootb) → NameOK Γ E

/-- What `letd` may add to what its binding records views no closure by name. -/
theorem NameOK.widen {Γ : Ctx} {E : Entry} {H : List Dep} (h : NameOK Γ E) (hmo : E.mode = .own)
    (hH : HeldUp Γ E H) : NameOK Γ { E with held := H } := by
  have hos : E.mode.ownSlot = true := by rw [hmo]; rfl
  intro d hd b t hk
  have hd' : d ∈ H := by simpa [Entry.vdeps, hos] using hd
  rcases hH.2 d hd' with hd | ⟨hnm, _⟩
  · exact h d (by simp [Entry.vdeps, hos, hd]) b t hk
  · rw [hk] at hnm; simp [Kind.isName] at hnm

/-- AGORA-1077: what `Γ'` holds in memory beyond what `Γ` holds reaches no
    binding back: such a dependency of a live binding `v` is rooted neither
    at `v` nor at a live borrowed parameter that reaches `v` (`NoReachX`).
    A join holds what either path held; what a path held beyond the other
    reached nothing back on that path, whose borrowed parameters are the
    join's.  `Weaker`'s fourth part (AGORA-1159): with the borrowed
    parameters kept, a weaker context then reaches no binding from itself
    where the stronger reaches none (`NoSelf.of_new`). -/
def NewNoReach (Γ Γ' : Ctx) : Prop :=
  ∀ v E', Γ' v = some E' → E'.live = true → (E'.ty ≠ .int ∨ E'.mode = .rootb) →
    ∀ d ∈ E'.vdeps, d.kind.isName = false → (d.kind = .own → d.root ≠ v) → (∃ E, Γ v = some E ∧ d ∈ E.vdeps) ∨ NoReachX Γ' v d

/-- A context that holds in memory no more than another holds nothing new. -/
theorem NewNoReach.of_le {Γ Γ' : Ctx}
    (h : ∀ v E', Γ' v = some E' → ∃ E, Γ v = some E ∧ ∀ d ∈ E'.vdeps, d ∈ E.vdeps) : NewNoReach Γ Γ' :=
  fun v E' hv _ _ d hd _ _ => by
    obtain ⟨E, hE, hs⟩ := h v E' hv
    exact Or.inl ⟨E, hE, hs d hd⟩

/-- `Γ'` may stand for `Γ`: every binding as weak or weaker, `Γ'`
    well-formed, and (AGORA-1077) what it holds beyond `Γ` reaching no
    binding back (`NewNoReach`), so that it reaches no binding from itself
    where `Γ` reaches none (`Weaker.noSelf`). -/
def Weaker (Γ Γ' : Ctx) : Prop :=
  (∀ v, (Γ v = none ↔ Γ' v = none) ∧
    ∀ E E', Γ v = some E → Γ' v = some E' → EntryWeaker E E') ∧ CtxWF Γ' ∧ NameWF Γ' ∧
    NewNoReach Γ Γ'

/-- AGORA-1077: a reach from `v` takes a first step through one of `v`'s
    memory dependencies: to the reach's end, or to a live borrowed
    parameter that reaches it. -/
theorem Reaches.first {Γ : Ctx} {v r : Var} (h : Reaches Γ v r) :
    ∃ E d, Γ v = some E ∧ d ∈ E.vdeps ∧ d.kind.isName = false ∧ (d.kind = .own → d.root ≠ v) ∧ (d.root = r ∨
      ∃ Ep, Γ d.root = some Ep ∧ Ep.mode = .rootb ∧ Ep.live = true ∧ Reaches Γ d.root r) := by
  induction h with
  | dir hv hd hn ho => exact ⟨_, _, hv, hd, hn, ho, Or.inl rfl⟩
  | thru _ hp hm hl h2 ih1 _ =>
    obtain ⟨E, d, hv, hd, hn, ho, hr⟩ := ih1
    refine ⟨E, d, hv, hd, hn, ho, Or.inr ?_⟩
    rcases hr with hr | ⟨Eq, hq, hqm, hql, hqr⟩
    · rw [hr]; exact ⟨_, hp, hm, hl, h2⟩
    · exact ⟨Eq, hq, hqm, hql, .thru hqr hp hm hl h2⟩

/-- AGORA-1159: with no borrowed parameter, a reach is one step, so a
    context that depends on no binding of its own reaches none from itself. -/
theorem NoSelfDep.noSelf_of_noRootb {Γ : Ctx} (h : NoSelfDep Γ)
    (hrb : ∀ p E, Γ p = some E → E.mode ≠ .rootb) : NoSelf Γ := by
  intro v Ev hv hl hn hr
  obtain ⟨E, d, hv', hd, hnm, ho, hr'⟩ := hr.first
  rw [hv] at hv'; cases hv'
  rcases hr' with he | ⟨Ep, hp, hm, -⟩
  · exact h v Ev hv hl hn d hd hnm (fun hk => ho hk he) he
  · exact hrb _ Ep hp hm

/-- ... and one from a borrowed parameter passes through borrowed
    parameters only: it is a reach of any context with the same borrowed
    parameters. -/
theorem Reaches.of_rootb {Γ Γ' : Ctx} (hfix : ∀ p Ep, Γ' p = some Ep → Ep.mode = .rootb → Γ p = some Ep)
    {q r : Var} (h : Reaches Γ' q r) : ∀ Eq, Γ' q = some Eq → Eq.mode = .rootb → Reaches Γ q r := by
  induction h with
  | dir hv hd hn ho =>
    intro Eq hq hm
    rw [hv] at hq; cases hq
    exact .dir (hfix _ _ hv hm) hd hn ho
  | thru _ hp hm hl _ ih1 ih2 =>
    intro Eq hq hqm
    exact .thru (ih1 Eq hq hqm) (hfix _ _ hp hm) hm hl (ih2 _ hp hm)

/-- What reaches nothing back, with the same borrowed parameters. -/
theorem NoReachX.of_rootb {Γ Γ' : Ctx} (hfix : ∀ p Ep, Γ' p = some Ep → Ep.mode = .rootb → Γ p = some Ep)
    {x : Var} {d : Dep} (h : NoReachX Γ x d) : NoReachX Γ' x d :=
  ⟨h.1, fun Ep hp hm hl hr => h.2 Ep (hfix _ _ hp hm) hm hl (hr.of_rootb hfix Ep hp hm)⟩

/-- A context that reaches no binding from itself reaches none back from
    what any binding holds. -/
theorem NoSelf.newNoReach {Γ Γ' : Ctx} (h : NoSelf Γ') : NewNoReach Γ Γ' :=
  fun v E' hv hl hn d hd hnm ho => Or.inr ⟨fun he => by
      by_cases hk : d.kind = .own
      · exact ho hk he
      · exact h.dir hv hl hn hd hnm hk he, fun Ep hp hm hpl hr =>
    h v E' hv hl hn (.thru (.dir hv hd hnm ho) hp hm hpl hr)⟩

/-- **A weaker context reaches no binding from itself** where the stronger
    reaches none, given the same borrowed parameters and live entries of
    the same modes and types: a self-reach's first step is through a
    dependency the stronger held (and so a self-reach of it), or through
    one that reaches nothing back. -/
theorem NoSelf.of_new {Γ Γ' : Ctx} (h : NoSelf Γ)
    (hfix : ∀ p Ep, Γ' p = some Ep → Ep.mode = .rootb → Γ p = some Ep)
    (hent : ∀ v E', Γ' v = some E' → E'.live = true →
      ∃ E, Γ v = some E ∧ E.live = true ∧ E.ty = E'.ty ∧ E.mode = E'.mode)
    (hN : NewNoReach Γ Γ') : NoSelf Γ' := by
  intro v E' hv hl hn hr
  obtain ⟨E1, d, hv1, hd, hnm, ho, hrd⟩ := hr.first
  have he1 : E1 = E' := by rw [hv] at hv1; exact (Option.some.inj hv1).symm
  rw [he1] at hd
  rcases hN v E' hv hl hn d hd hnm ho with ⟨E, hE, hdE⟩ | hX
  · obtain ⟨E0, h0, hl0, ht0, hm0⟩ := hent v E' hv hl
    have he0 : E0 = E := by rw [hE] at h0; exact (Option.some.inj h0).symm
    rw [he0] at hl0 ht0 hm0
    have hn0 : E.ty ≠ .int ∨ E.mode = .rootb := by rw [ht0, hm0]; exact hn
    rcases hrd with hrd | ⟨Ep, hp, hm, hpl, hpr⟩
    · have := Reaches.dir hE hdE hnm ho; rw [hrd] at this; exact h v E hE hl0 hn0 this
    · exact h v E hE hl0 hn0 (.thru (.dir hE hdE hnm ho) (hfix _ _ hp hm) hm hpl (hpr.of_rootb hfix Ep hp hm))
  · rcases hrd with hrd | ⟨Ep, hp, hm, hpl, hpr⟩
    · exact hX.1 hrd
    · exact hX.2 Ep hp hm hpl hpr

/-- AGORA-1179: `E`, the entry of `y`, holds no view of `y`'s own tree
    (`Kind.own`). A rule that moves `y` out, or changes it and keeps its
    entry, asks it: A2 keeps such a view where a literal makes it
    (`StmtT.letks`) and through reads of the holder, not across a move of the
    holder, but into an `Arc` (`RhsT.arcNewS`), or a change of it. -/
def OwnFree (y : Var) (E : Entry) : Prop := ∀ d ∈ E.held, d.kind = .own → d.root ≠ y

theorem OwnFree.of_noOwn {y : Var} {E : Entry} (h : ∀ d ∈ E.held, d.kind ≠ .own) : OwnFree y E :=
  fun d hd hk => absurd hk (h d hd)

/-- AGORA-1179: `E`, the entry of `y`, holds in memory only views of `y`'s
    own tree (`⟨y, .own⟩`), and it is held-fresh and no `letd` binding's, so
    a call lifts it with no more than names (`RSetup.heldA`): `y`'s tree
    views only itself, or a static literal's text. `RhsT.arcNewS` moves such
    a tree into an `Arc`, whose payload then views only itself (`PaySelf`). -/
def ArcSelf (y : Var) (E : Entry) : Prop :=
  E.heldFresh = true ∧ E.dbind = false ∧ ∀ d ∈ E.held, d.kind.isName = true ∨ d = ⟨y, .own⟩

/-- `OwnFree`, computed (the checkers' test before a move out of `y`). -/
def ownFreeB (y : Var) (E : Entry) : Bool := E.held.all fun d => decide (d.kind = .own → d.root ≠ y)

theorem ownFreeB_sound {y : Var} {E : Entry} (h : ownFreeB y E = true) : OwnFree y E :=
  fun d hd => of_decide_eq_true (List.all_eq_true.mp h d hd)

theorem ownFreeB_complete {y : Var} {E : Entry} (h : OwnFree y E) : ownFreeB y E = true :=
  List.all_eq_true.mpr fun d hd => decide_eq_true (h d hd)

syntax "own_free" : tactic
macro_rules
  | `(tactic| own_free) => `(tactic| first
      | (intro d hd hk; cases hd; done)
      | (unfold OwnFree; decide +zetaReduce)
      | (intro d hd hk; simp_all; done)
      | (apply OwnFree.of_noOwn; intro d hd; simp_all; done))

/-- `x` is not pinned: no borrowed parameter holds a closure that may
    change `x` by name.  A rule that replaces `x` (moves it, assigns it,
    frees it, ends its scope) requires it: such a closure would otherwise
    keep changing a binding that is gone. -/
def NoPin (Γ : Ctx) (x : Var) : Prop :=
  ∀ p E, Γ p = some E → E.mode = .rootb → ∀ d ∈ E.vdeps, d.kind.bound ≠ .none → d.root ≠ x

/-- What ending or replacing `x` asks of the context it happens in: no
    borrowed parameter changes `x` by name (`NoPin`), and no binding that
    may run a destructor views it (`DtorSafe`, A2-drop.2). -/
def EndOK (Γ : Ctx) (x : Var) : Prop := NoPin Γ x ∧ DtorSafe Γ .replace false x ∧ DbindSafe Γ x

def intE : Entry := ⟨.int, .bor, true, [], [], false, false, false, false⟩

inductive ExprT (Γ : Ctx) : Expr → Prop
  | lit {n : Nat} : ExprT Γ (.lit n)
  | var {x : Var} {E : Entry} : Γ x = some E → E.live = true → E.ty = .int → ExprT Γ (.var x)
  | add {a b : Expr} : ExprT Γ a → ExprT Γ b → ExprT Γ (.add a b)
  | lt {a b : Expr} : ExprT Γ a → ExprT Γ b → ExprT Γ (.lt a b)
  | dec {a : Expr} : ExprT Γ a → ExprT Γ (.dec a)
  | len {x : Var} {E : Entry} {t : Ty} :
      Γ x = some E → E.live = true → E.ty = .vec t → ExprT Γ (.len x)
  | slen {x : Var} {E : Entry} {t : Ty} :
      Γ x = some E → E.live = true → E.ty = .slice t → ExprT Γ (.slen x)
  | isl {x : Var} {E : Entry} {a b : Ty} :
      -- (Agora #632: through a destructor type too, as `getl` / `getr` lend)
      Γ x = some E → E.live = true → E.ty.undtor = .sum a b → ExprT Γ (.isl x)
  /-- AGORA-1030: an untracked number is a number. -/
  | any : ExprT Γ .any

/-- An element read out of `y` (entry `E`), of type `t`: an integer is
    copied, a stored view is copied with what it depends on, an element
    `Vec` is lent. -/
def elemE (y : Var) (E : Entry) : Ty → Entry
  | .int => intE
  | .slice s => ⟨.slice s, .bor, true, E.held, E.held, false, false, false, false⟩
  | .vec s => ⟨.vec s, .bor, true, derive y E .inner, E.held, false, false, false, false⟩
  | .prod a b => ⟨.prod a b, .bor, true, derive y E .inner, E.held, false, false, false, false⟩
  | .sum a b => ⟨.sum a b, .bor, true, derive y E .inner, E.held, false, false, false, false⟩
  | .fn ms q => ⟨.fn ms q, .bor, true, derive y E .inner, E.held, false, false, false, false⟩
  | .arc t => ⟨.arc t, .bor, true, derive y E .inner, E.held, false, false, false, false⟩
  | .lk t => ⟨.lk t, .bor, true, derive y E .inner, E.held, false, false, false, false⟩
  | .cell t => ⟨.cell t, .bor, true, derive y E .inner, E.held, false, false, false, false⟩
  | .dtor f t => ⟨.dtor f t, .bor, true, derive y E .inner, E.held, false, false, false, false⟩
  | .rguard t => ⟨.rguard t, .bor, true, derive y E .inner, E.held, false, false, false, false⟩
  | .mus a b => ⟨.mus a b, .bor, true, derive y E .inner, E.held, false, false, false, false⟩
  | .mup a b => ⟨.mup a b, .bor, true, derive y E .inner, E.held, false, false, false, false⟩
  | .rv => ⟨.rv, .bor, true, derive y E .inner, E.held, false, false, false, false⟩

/-- An element moved out of `y` by `vec_pop`: an element `Vec` or struct is
    owned. -/
def popE (y : Var) (E : Entry) : Ty → Entry
  | .vec s => ⟨.vec s, .own, true, [], E.held, false, false, false, false⟩
  | .prod a b => ⟨.prod a b, .own, true, [], E.held, false, false, false, false⟩
  | .sum a b => ⟨.sum a b, .own, true, [], E.held, false, false, false, false⟩
  | .fn ms q => ⟨.fn ms q, .own, true, [], E.held, false, false, false, false⟩
  | .arc t => ⟨.arc t, .own, true, [], E.held, false, false, false, false⟩
  | .lk t => ⟨.lk t, .own, true, [], E.held, false, false, false, false⟩
  | .cell t => ⟨.cell t, .own, true, [], E.held, false, false, false, false⟩
  | .dtor f t => ⟨.dtor f t, .own, true, [], E.held, false, false, false, false⟩
  | .rguard t => ⟨.rguard t, .own, true, [], E.held, false, false, false, false⟩
  | .mus a b => ⟨.mus a b, .own, true, [], E.held, false, false, false, false⟩
  | .mup a b => ⟨.mup a b, .own, true, [], E.held, false, false, false, false⟩
  | .rv => ⟨.rv, .own, true, [], E.held, false, false, false, false⟩
  | t => elemE y E t

/-- Agora #607: what moves out of a drained `Vec` is owned, at its own type. -/
@[simp] theorem popE_nest (y : Var) (E : Entry) (n f : Nat) (t : Ty) :
    popE y E (Ty.nest n (.dtor f t)) = ⟨Ty.nest n (.dtor f t), .own, true, [], E.held, false, false, false, false⟩ := by
  cases n <;> rfl

/-- What a field of the struct `y` (entry `E`) lends: what is inside an
    owned struct depends on its owner, what is inside a borrowed one on
    what that borrows. (AGORA-2256: `k` is the way in, `.inner`, or `.fld p`
    for the field at path `p`, read in one step: what is in an owned struct's
    field depends on that field, and a change of one apart from it leaves the
    borrow.) -/
def projDeps (y : Var) (E : Entry) (k : Kind := .inner) : List Dep :=
  if E.mode.ownSlot then [⟨y, k⟩] else if E.mode = .rootb then [⟨y, .view⟩] else E.path

/-- What a part of type `t` of a struct or an enum holding `H` depends on,
    past what the whole does. A stored view is copied with what it depends
    on, which the whole holds. Any other part is where the whole is, and the
    views it stores in turn are its own parts': a sibling field's are no part
    of it, and no root a change through it edits (AGORA-937, AGORA-1644). -/
def projHeld (t : Ty) (H : List Dep) : List Dep :=
  match t.undtor with
  | .slice _ => H
  | _ => []

@[simp] theorem projHeld_nil (t : Ty) : projHeld t [] = [] := by
  unfold projHeld; split <;> rfl

theorem projHeld_cases (t : Ty) : (∀ H, projHeld t H = H) ∨ (∀ H, projHeld t H = []) := by
  unfold projHeld; split
  · exact .inl fun _ => rfl
  · exact .inr fun _ => rfl

theorem projHeld_sub (t : Ty) (H : List Dep) : projHeld t H ⊆ H := by
  rcases projHeld_cases t with h | h <;> rw [h]
  · exact List.Subset.refl _
  · exact List.nil_subset _

theorem projHeld_mono (t : Ty) {H H' : List Dep} (hs : H ⊆ H') : projHeld t H ⊆ projHeld t H' := by
  rcases projHeld_cases t with h | h <;> rw [h, h]
  · exact hs
  · exact List.nil_subset _

/-- A change of a list that leaves the empty one empty may be made of what a
    part depends on or of what the whole holds. -/
theorem projHeld_comm (t : Ty) {F : List Dep → List Dep} (hF : F [] = []) (H : List Dep) :
    projHeld t (F H) = F (projHeld t H) := by
  rcases projHeld_cases t with h | h <;> rw [h, h]; exact hF.symm

theorem projHeld_map (t : Ty) (f : Dep → Dep) (H : List Dep) : projHeld t (H.map f) = (projHeld t H).map f := by
  rcases projHeld_cases t with h | h <;> rw [h, h]; rfl

theorem projHeld_memDeps (t : Ty) (H : List Dep) : projHeld t (memDeps H) = memDeps (projHeld t H) := by
  rcases projHeld_cases t with h | h <;> rw [h, h]; rfl

/-- What holds of all a whole depends on and holds does of a part's. -/
theorem projHeld_all {A : Dep → Prop} {t : Ty} {P H : List Dep} (hp : ∀ d ∈ P, A d) (hh : ∀ d ∈ H, A d) :
    ∀ d ∈ P ++ projHeld t H, A d := fun d hd =>
  (List.mem_append.mp hd).elim (hp d) fun h => hh d (projHeld_sub _ _ h)

/-- A part that is no view depends on nothing more than the whole does. -/
theorem projHeld_noSlice {t : Ty} (h : ∀ s, t.undtor ≠ .slice s) (H : List Dep) : projHeld t H = [] := by
  unfold projHeld; split
  · rename_i s hs; exact absurd hs (h s)
  · rfl

theorem projHeld_slice {s : Ty} {H : List Dep} : projHeld (.slice s) H = H := rfl

@[simp] theorem projHeld_undtor (t : Ty) (H : List Dep) : projHeld t.undtor H = projHeld t H := by
  have h : t.undtor.undtor = t.undtor := by
    induction t with
    | dtor _ _ ih => exact ih
    | _ => rfl
  unfold projHeld; rw [h]

/-- A field read: an integer is copied, anything else is lent (a stored view
    is copied with what it depends on). -/
def projE (y : Var) (E : Entry) (t : Ty) (k : Kind := .inner) : Entry :=
  match t with
  | .int => intE
  | t => ⟨t, .bor, true, projDeps y E k ++ projHeld t E.held, E.held, false, false, false, false⟩

/-- A field read is lent (A2-drop.3a: so `letv` binds it, whatever its type). -/
@[simp] theorem projE_mode (y : Var) (E : Entry) (t : Ty) (k : Kind) : (projE y E t k).mode = .bor := by
  cases t <;> rfl

/-- A3.1: `arc_get y`'s payload, lent: a borrow through a share
    (`Kind.share`) of `y`, which a borrowed share passes on (`derive`). It
    ends with `y` like any borrow, and a change through a borrow refuses
    it (`ThruOK`): what it reaches lies in a block's payload, which nothing
    writes. -/
def getE (y : Var) (E : Entry) : Ty → Entry
  | .int => intE
  | t => ⟨t, .bor, true, derive y E .share, E.held, false, false, false, false⟩

/-- A3.3: `rguard_get g` of a read guard `g` (`rw_read`'s owned share, of
    type `rguard t` (Agora #837; before, `arc (prod (lk t) t)`), holding
    nothing) is `arcGet g` and then its
    second field: what it lends of the payload depends on `g` through a
    share, and on nothing else.  So `ThruOK` and `canDo` refuse every change
    through it (a copy of it is a borrow too, which `paramOK` refuses as an
    `inout` argument), and the guard's scope ends it (`exitScope g`). -/
theorem rguard_get_path {t : Ty} (ht : t ≠ .int) (g y : Var) :
    (projE y (getE g ⟨.rguard t, .own, true, [], [], false, false, false, false⟩ (.prod (.lk t) t)) t).path =
      [⟨g, .share⟩] := by
  cases t <;> simp_all [projE, getE, derive, projDeps, rootKind, Mode.isRoot, Mode.ownSlot]

/-- A3.2/A3.5: `E` holds a share of a lock block whose payload is a `t`, which
    `withLock` checks out: a lock share, or a cell share (A3.5's third cut:
    an owner's, or a borrowed root's, a library's `in` handle parameter; a
    lent cell share is the share, `lendOf`).  `withLock` asks a root. -/
def Entry.lockOf (E : Entry) (t : Ty) : Prop :=
  E.ty = .lk t ∨ E.ty = .cell t

/-- A3.2: the binding a lock's payload is checked out to (`withLock`): owned,
    holding nothing (a payload views nothing); an integer is a plain integer
    binding, as `unpair` binds an integer field. -/
def lockE (t : Ty) : Entry := if t = .int then intE else ⟨t, .own, true, [], [], false, false, false, false⟩

@[simp] theorem lockE_dtor (t : Ty) : (lockE t).dtor = false := by unfold lockE; split <;> rfl
@[simp] theorem lockE_dbind (t : Ty) : (lockE t).dbind = false := by unfold lockE; split <;> rfl
@[simp] theorem lockE_ty (t : Ty) : (lockE t).ty = t := by unfold lockE; split <;> simp_all [intE]
@[simp] theorem lockE_live (t : Ty) : (lockE t).live = true := by unfold lockE; split <;> rfl
@[simp] theorem lockE_path (t : Ty) : (lockE t).path = [] := by unfold lockE; split <;> rfl
@[simp] theorem lockE_held (t : Ty) : (lockE t).held = [] := by unfold lockE; split <;> rfl
@[simp] theorem lockE_vdeps (t : Ty) : (lockE t).vdeps = [] := by
  unfold lockE; split <;> simp [Entry.vdeps, intE, Mode.ownSlot]

/-- What an owned value holds: nothing, if its type holds no views (no view
    and no closure lies inside it, so what it was made from says nothing). -/
def ownHeld (o : Bool) (t : Ty) (H : List Dep) : List Dep := if o && !t.holdsView then [] else H

/-- A field moved out of a struct that is taken apart. -/
def compE (E : Entry) : Ty → Entry
  | .int => intE
  | .slice s => ⟨.slice s, .bor, true, E.held, E.held, false, false, false, false⟩
  | t => ⟨t, .own, true, [], ownHeld true t E.held, false, false, false, false⟩

theorem compE_held_sub {E : Entry} {t : Ty} {d : Dep} (h : d ∈ (compE E t).held) : d ∈ E.held := by
  unfold compE at h; split at h
  · simp [intE] at h
  · exact h
  · unfold ownHeld at h; split at h
    · simp at h
    · exact h

@[simp] theorem compE_heldFresh (E : Entry) (t : Ty) : (compE E t).heldFresh = false := by
  unfold compE; split <;> rfl

/-- What `takel` / `taker` take a payload out of is an enum under its
    destructor type, if any. -/
theorem take_undtor {τ a b : Ty} {G : Nat → Prop} (h : τ = .sum a b ∨ ∃ f, τ = .dtor f (.sum a b) ∧ G f) :
    τ.undtor = .sum a b := by
  rcases h with h | ⟨f, h, _⟩ <;> subst h <;> rfl

theorem take_ne_int {τ a b : Ty} {G : Nat → Prop} (h : τ = .sum a b ∨ ∃ f, τ = .dtor f (.sum a b) ∧ G f) :
    τ ≠ .int := by
  rcases h with h | ⟨f, h, _⟩ <;> subst h <;> simp

/-! The entries the rules build run no destructor (A2-drop.2: only `letd`
    makes one that does). -/
@[simp] theorem intE_dtor : intE.dtor = false := rfl
@[simp] theorem elemE_dtor (y : Var) (E : Entry) (t : Ty) : (elemE y E t).dtor = false := by
  cases t <;> rfl
@[simp] theorem popE_dtor (y : Var) (E : Entry) (t : Ty) : (popE y E t).dtor = false := by
  cases t <;> simp [popE]
@[simp] theorem projE_dtor (y : Var) (E : Entry) (t : Ty) (k : Kind) : (projE y E t k).dtor = false := by
  cases t <;> rfl
@[simp] theorem compE_dtor (E : Entry) (t : Ty) : (compE E t).dtor = false := by
  cases t <;> rfl
@[simp] theorem getE_dtor (y : Var) (E : Entry) (t : Ty) : (getE y E t).dtor = false := by
  cases t <;> rfl
@[simp] theorem intE_dbind : intE.dbind = false := rfl
@[simp] theorem elemE_dbind (y : Var) (E : Entry) (t : Ty) : (elemE y E t).dbind = false := by
  cases t <;> rfl
@[simp] theorem popE_dbind (y : Var) (E : Entry) (t : Ty) : (popE y E t).dbind = false := by
  cases t <;> simp [popE]
@[simp] theorem projE_dbind (y : Var) (E : Entry) (t : Ty) (k : Kind) : (projE y E t k).dbind = false := by
  cases t <;> rfl
@[simp] theorem compE_dbind (E : Entry) (t : Ty) : (compE E t).dbind = false := by
  cases t <;> rfl
@[simp] theorem getE_dbind (y : Var) (E : Entry) (t : Ty) : (getE y E t).dbind = false := by
  cases t <;> rfl

/-- The element type of a `Vec`. -/
def Ty.elem : Ty → Ty
  | .vec t => t
  | t => t

/-- Handing `y` to `vec_push`: an element `Vec` moves, anything else is
    copied with what it depends on (`D`, which the container then holds). -/
inductive PushArg (Γ : Ctx) (F : List Var) (y : Var) (E : Entry) : Ty → List Dep → Ctx → Prop
  | move {t : Ty} :
      t.owning = true → E.mode = .own → y ∉ F → NoPin Γ y → DtorSafe Γ .replace false y →
      (hof : OwnFree y E := by own_free) →
      PushArg Γ F y E t E.held (setE (kill .replace false y Γ) y { E with live := false, dtor := false })
  | int : PushArg Γ F y E .int [] Γ
  | slice {s : Ty} :
      (E.mode = .bor ∨ E.mode = .rootb) →
      PushArg Γ F y E (.slice s) (derive y E .self ++ E.held) Γ

/-- What a view pushed as an argument adds: its own dependencies. -/
theorem PushArg.slice_inv {Γ Γ1 : Ctx} {F : List Var} {y : Var} {E : Entry} {s : Ty} {D : List Dep}
    (h : PushArg Γ F y E (.slice s) D Γ1) : D = derive y E .self ++ E.held ∧ (E.mode = .bor ∨ E.mode = .rootb) := by
  cases h with
  | move ho => cases ho
  | slice hm => exact ⟨rfl, hm⟩

def argE (Γ : Ctx) (a : Var) : Entry := (Γ a).getD intE

/-- What a closure literal's captures by name add to what it holds: each
    binding, by name.  (What such a binding holds needs no tracking: it
    holds no views, and it is read only through its own slot.) -/
def capDeps (cs : List (Var × PMode × Ty)) : List Dep :=
  cs.map (fun c => ⟨c.1, .name c.2.1.bound c.2.2⟩)

/-- A closure literal's captures by name: distinct live bindings that own
    their slot (a borrowed parameter is captured by handle instead: it
    stays as it is for its whole scope), of the recorded types, each read
    (`inp`) or changed (`inout b`), of a type that holds no views.  One it
    only reads is at most read by name by what its environment holds.  One
    it may change is owned (or an `inout` parameter that allows `b`), not
    lent out, a `Vec` whose elements hold no views, changed at most by
    dropping elements, and reached from nothing else the closure holds
    (§2.11). -/
def CapsOK (Γ : Ctx) (F : List Var) (D : List Dep) (cs : List (Var × PMode × Ty)) : Prop :=
  -- (AGORA-1095: the environment holds no closure that may replace a binding:
  -- only a package's own capture is replaced by name, `ownWriter`)
  ((cs.map (·.1)).Nodup ∧ ∀ d ∈ D, d.kind.bound ≠ .replace) ∧
  ∀ c ∈ cs, ∃ Ev, Γ c.1 = some Ev ∧ Ev.live = true ∧ Ev.held = [] ∧ Ev.ty = c.2.2 ∧ Ev.mode.ownSlot = true ∧
    c.2.2.holdsView = false ∧
    (c.2.1 = .inp ∧ (∀ d ∈ D, d.root = c.1 → d.kind.isName = true → d.kind.bound = .none) ∨
      ∃ b s, c.2.1 = .inout b ∧ b ≠ .none ∧ canDo Ev.mode b ∧ c.1 ∉ F ∧
       c.2.2 = .vec s ∧ s.holdsView = false ∧ (∀ d ∈ D, d.root ≠ c.1) ∧
       ∀ c' ∈ cs, ∀ d ∈ (argE Γ c'.1).held, d.root ≠ c.1)

/-- AGORA-1644: what a part of entry `E` brings into a literal of lent parts
    (`RhsT.lent`), of `D` (its path, or what it holds): a number nothing. -/
def Entry.lends (E : Entry) (D : List Dep) : List Dep := if E.ty = .int then [] else D

theorem Entry.lends_sub (E : Entry) (D : List Dep) : E.lends D ⊆ D := by
  unfold Entry.lends; split
  · exact List.nil_subset _
  · exact List.Subset.refl _

/-- AGORA-1644: the entry of a literal of lent parts. -/
def lentE (k : Shape) (Ey Ez : Entry) : Entry :=
  ⟨k.ty Ey.ty Ez.ty, .bor, true, Ey.lends Ey.path ++ k.snd (Ez.lends Ez.path),
    Ey.lends Ey.held ++ k.snd (Ez.lends Ez.held),
    false, false, false, false⟩

inductive RhsT (Γ : Ctx) (F : List Var) : Rhs → Entry → Ctx → Prop
  | expr {e : Expr} : ExprT Γ e → RhsT Γ F (.expr e) intE Γ
  | new {t : Ty} : (Ty.vec t).ok = true →  -- (A2-drop.3b: its elements hold no destructor value)
      RhsT Γ F (.new t) ⟨.vec t, .own, true, [], [], false, false, false, false⟩ Γ
  /-- An owner moves out (AGORA-1095: or an `inout .replace` parameter, the
      caller's own binding: `= o p` in a callee, or in a closure's code of a
      binding it captures by name; its slot is dead until it is given a value
      again, which `FnOK` asks of every `inout` parameter at the end). -/
  | moveOwn {y : Var} {E : Entry} :
      Γ y = some E → E.live = true → canDo E.mode .replace → y ∉ F → NoPin Γ y → DtorSafe Γ .replace false y →
      (hof : OwnFree y E := by own_free) →
      RhsT Γ F (.var y) ⟨E.ty, .own, true, [], E.held, false, false, false, false⟩
        (setE (kill .replace false y Γ) y { E with live := false, dtor := false })
  /-- AGORA-1187: an owner moves into a binding of a recursive type that
      unfolds to its own (the fold; what unfolds needs no rule: every
      elimination reads a type under its wrappers, `Ty.undtor`). -/
  | fold {y : Var} {E : Entry} {σ : Ty} :
      Γ y = some E → E.live = true → canDo E.mode .replace → y ∉ F → NoPin Γ y → DtorSafe Γ .replace false y →
      σ.isMu = true → σ.ok = true → σ.undtor = E.ty → (hof : OwnFree y E := by own_free) →
      RhsT Γ F (.fold y σ) ⟨σ, .own, true, [], E.held, false, false, false, false⟩
        (setE (kill .replace false y Γ) y { E with live := false, dtor := false })
  | copyRoot {y : Var} {E : Entry} :
      Γ y = some E → E.live = true → E.mode = .rootb →
      RhsT Γ F (.var y) ⟨E.ty, .bor, true, derive y E .self, E.held, false, false, false, false⟩ Γ
  | copyBor {y : Var} {E : Entry} :
      Γ y = some E → E.live = true → E.mode = .bor →
      RhsT Γ F (.var y) { E with dtor := false, dbind := false } Γ
  /-- A3.5b, subsumption: an owned closure moved as one of a class above its
      own (`Cross.Le`): a `sync` one where a `send` or an `any` one is
      declared.  The step is `moveOwn`'s; only the type forgets where the
      closure may cross. -/
  | moveUp {y : Var} {E : Entry} {ms : List Nat} {q q' : Cross} :
      Γ y = some E → E.live = true → E.mode = .own → y ∉ F → NoPin Γ y → DtorSafe Γ .replace false y →
      E.ty = .fn ms q → q.Le q' → (hof : OwnFree y E := by own_free) →
      RhsT Γ F (.var y) ⟨.fn ms q', .own, true, [], E.held, false, false, false, false⟩
        (setE (kill .replace false y Γ) y { E with live := false, dtor := false })
  /-- ... and a borrowed closure copied as one of a class above its own (the
      step is `copyBor`'s). -/
  | copyUp {y : Var} {E : Entry} {ms : List Nat} {q q' : Cross} :
      Γ y = some E → E.live = true → E.mode = .bor → E.ty = .fn ms q → q.Le q' →
      RhsT Γ F (.var y) { E with ty := .fn ms q', dtor := false, dbind := false } Γ
  | borrow {y : Var} {E : Entry} {f : Bool} :
      Γ y = some E → E.live = true → E.ty.lendWhole = true →
      -- Agora #909: the borrow may be fresh if `y` is the frame's own `Vec`
      (hf : f = true → FreshSrc Γ y ∧ ∃ t, E.ty = .vec t := by fresh_src) →
      RhsT Γ F (.borrow y) ⟨E.ty, .bor, true, derive y E .self, E.held, false, false, f, false⟩ Γ
  | at {y : Var} {i : Expr} {E : Entry} {t : Ty} {f : Bool} :
      Γ y = some E → E.live = true → E.ty = .vec t → ExprT Γ i →
      -- Agora #909: an element (not a slice: that one borrows what `y`
      -- holds) borrowed from the frame's own memory may be fresh
      (hf : f = true → FreshSrc Γ y ∧ ∀ s, t ≠ .slice s := by fresh_src) →
      RhsT Γ F (.at y i) { elemE y E t with fresh := f } Γ
  /-- AGORA-1037: element `n` of an owned `Vec` of `Vec`s, at a number,
      borrowed as lying inside element `n` (`Kind.innerAt n`): a change
      inside another element leaves it (`Eff.dropInAt`). The same step as
      `at` (`EvalR.at`); a typing chooses this one or that one. -/
  | atIdx {y : Var} {n : Nat} {E : Entry} {s : Ty} :
      Γ y = some E → E.live = true → E.ty = .vec (.vec s) → E.mode = .own →
      RhsT Γ F (.at y (.lit n)) ⟨.vec s, .bor, true, [⟨y, .innerAt n⟩], E.held, false, false, false, false⟩ Γ
  | view {y : Var} {E : Entry} {t : Ty} {f h : Bool} :
      Γ y = some E → E.live = true → E.ty = .vec t →
      -- (AGORA-1408: its elements may hold views, held as the `Vec` holds
      -- them, `ElemViews`; a closure among them captures nothing by name)
      t.hasFn = false →
      -- (A3.1's slices of shares: its elements may be shares, lent as
      -- `vec_at` lends them)
      -- Agora #916: the view may be fresh if `y` is an owner or an `inout`
      -- parameter: it then reaches only that binding's buffer, a block of the
      -- frame's own (never a borrow's: what that reaches the frame may not own)
      (hf : f = true → ∃ Ey, Γ y = some Ey ∧ Ey.mode.frame := by fresh_src) →
      -- ... and held-fresh if what `y` holds is
      (hh : h = true → HeldSrc Γ y := by fresh_src) →
      RhsT Γ F (.view y) ⟨.slice t, .bor, true, derive y E .view, E.held, false, false, f, h⟩ Γ
  /-- AGORA-1644: a literal of lent parts: a borrow of all that its two parts
      borrow, holding what they hold. A part that owns is borrowed first
      (`borrow`), so a change of it ends the literal as it ends any borrow. -/
  | lent {k : Shape} {y z : Var} {Ey Ez : Entry} :
      Γ y = some Ey → Ey.live = true → Ey.mode = .bor →
      Γ z = some Ez → Ez.live = true → Ez.mode = .bor →
      Ey.ty.sliceFlat = true ∧ Ez.ty.sliceFlat = true → k.okB Ey.ty = true →
      RhsT Γ F (.lent k y z) (lentE k Ey Ez) Γ
  /-- AGORA-980: a literal's text handed back as a view: a fresh static
      block's, valid with no dependency and holding nothing (`ValOK.sview`). -/
  | slit {bs : List Nat} :
      RhsT Γ F (.slit bs) ⟨.slice .int, .bor, true, [], [], false, false, false, false⟩ Γ
  -- (AGORA-909: an element read through a slice may be fresh, as one read
  -- through a `Vec` (`RhsT.at`) may: the slice is the frame's own, or a fresh
  -- view of a binding of the frame's own. Not a slice element.)
  | sat {y : Var} {i : Expr} {E : Entry} {t : Ty} {f : Bool} :
      Γ y = some E → E.live = true → E.ty = .slice t → ExprT Γ i →
      (hf : f = true → FreshSrc Γ y ∧ ∀ s, t ≠ .slice s := by fresh_src) →
      RhsT Γ F (.sat y i) { elemE y E t with fresh := f } Γ
  | pop {y : Var} {E : Entry} {t : Ty} :
      Γ y = some E → E.live = true → E.ty = .vec t → canDo E.mode .drop → y ∉ F →
      DtorSafe Γ .drop t.holdsView y → (hof : OwnFree y E := by own_free) →
      RhsT Γ F (.pop y) (popE y E t) (kill .drop t.holdsView y Γ)
  /-- `vec_remove y i`, typed as `vec_pop` (the element moves out; which
      one is no part of the typing, `MInv.perm`). A2-drop.3b: the drain's
      `vec_remove y 0`; Agora #607: any index. -/
  | remove {y : Var} {i : Expr} {E : Entry} {t : Ty} :
      Γ y = some E → E.live = true → E.ty = .vec t → canDo E.mode .drop → y ∉ F →
      DtorSafe Γ .drop t.holdsView y → ExprT Γ i → (hof : OwnFree y E := by own_free) →
      RhsT Γ F (.remove y i) (popE y E t) (kill .drop t.holdsView y Γ)
  | pair {y z : Var} {Ey Ez : Entry} {Γ1 Γ2 : Ctx} {Dy Dz : List Dep} :
      Γ y = some Ey → Ey.live = true → PushArg Γ F y Ey Ey.ty Dy Γ1 →
      Γ1 z = some Ez → Ez.live = true → PushArg Γ1 F z Ez Ez.ty Dz Γ2 →
      (Ez.mode.ownSlot = true → z ∉ roots Dy) →
      -- (AGORA-1408: a field is of a flat type, `Ty.ok_flat`)
      (hsf : Ey.ty.sliceFlat = true ∧ Ez.ty.sliceFlat = true := by slice_flat) →
      RhsT Γ F (.pair y z) ⟨.prod Ey.ty Ez.ty, .own, true, [], Dy ++ Dz, false, false, false, false⟩ Γ2
  -- (AGORA-909: a field read of the frame's own memory may be fresh, as an
  -- element borrow (`RhsT.at`) may, and held-fresh, as a view (`RhsT.view`)
  -- may: its path, `projDeps`, is structural and rooted at the frame, when
  -- the source is a binding of the frame's own (an owner or an `inout`
  -- parameter) or a fresh borrow. Not a slice field: its view reaches what
  -- the struct holds, not the frame, and its path says so (`projHeld`).
  -- AGORA-1644: any other field's path names none of that, whatever a sibling
  -- views. The field is held-fresh too where the source is of a type that
  -- holds no views and holds nothing: a call lifts such a source to one that
  -- holds nothing still (`heldA`: a type that holds no views holds no closure
  -- by name), so a nested read `. . b x items` is where each step is.)
  | fst {y : Var} {E : Entry} {a b : Ty} {f g : Bool} :
      Γ y = some E → E.live = true → E.ty.undtor = .prod a b →
      (hf : f = true → FreshSrc Γ y ∧ ∀ s, a.undtor ≠ .slice s := by fresh_src) →
      (hg : g = true → f = true ∧ (E.mode.frame ∨ (E.mode = .bor ∧ E.heldFresh = true)) ∧
        E.ty.holdsView = false ∧ E.held = [] := by fresh_src) →
      RhsT Γ F (.fst y) { projE y E a with fresh := f, heldFresh := g } Γ
  | snd {y : Var} {E : Entry} {a b : Ty} {f g : Bool} :
      Γ y = some E → E.live = true → E.ty.undtor = .prod a b →
      (hf : f = true → FreshSrc Γ y ∧ ∀ s, b.undtor ≠ .slice s := by fresh_src) →
      (hg : g = true → f = true ∧ (E.mode.frame ∨ (E.mode = .bor ∧ E.heldFresh = true)) ∧
        E.ty.holdsView = false ∧ E.held = [] := by fresh_src) →
      RhsT Γ F (.snd y) { projE y E b with fresh := f, heldFresh := g } Γ
  -- (AGORA-2256: a field at a path, in one step)
  | field {p : List Bool} {y : Var} {E : Entry} {t : Ty} {f g : Bool} :
      Γ y = some E → E.live = true → p ≠ [] → Ty.fieldAt p E.ty = some t →
      (hf : f = true → FreshSrc Γ y ∧ ∀ s, t.undtor ≠ .slice s := by fresh_src) →
      (hg : g = true → f = true ∧ (E.mode.frame ∨ (E.mode = .bor ∧ E.heldFresh = true)) ∧
        E.ty.holdsView = false ∧ E.held = [] := by fresh_src) →
      RhsT Γ F (.field p y) { projE y E t (.fld p) with fresh := f, heldFresh := g } Γ
  | inl {y : Var} {b : Ty} {Ey : Entry} {Γ1 : Ctx} {D : List Dep} :
      Γ y = some Ey → Ey.live = true → PushArg Γ F y Ey Ey.ty D Γ1 → b.ok = true →
      -- (AGORA-1408: a payload is of a flat type, `Ty.ok_flat`)
      (hsf : Ey.ty.sliceFlat = true ∧ b.sliceFlat = true := by slice_flat) →
      RhsT Γ F (.inl y b) ⟨.sum Ey.ty b, .own, true, [], D, false, false, false, false⟩ Γ1
  | inr {a : Ty} {y : Var} {Ey : Entry} {Γ1 : Ctx} {D : List Dep} :
      Γ y = some Ey → Ey.live = true → PushArg Γ F y Ey Ey.ty D Γ1 → a.ok = true →
      (hsf : Ey.ty.sliceFlat = true ∧ a.sliceFlat = true := by slice_flat) →
      RhsT Γ F (.inr a y) ⟨.sum a Ey.ty, .own, true, [], D, false, false, false, false⟩ Γ1
  -- (A2-drop.3a: a payload of a destructor enum is lent through the type,
  -- as a field of a destructor struct is; the destructor stays with the
  -- whole value.  Taking one out, `takel` / `taker`, stays refused there:
  -- the enum's destructor would never run.)
  -- (AGORA-909: a payload read in place may be fresh on the premise a
  -- field read's is, `fst`)
  | getl {y : Var} {E : Entry} {a b : Ty} {f g : Bool} :
      Γ y = some E → E.live = true → E.ty.undtor = .sum a b →
      (hf : f = true → FreshSrc Γ y ∧ ∀ s, a.undtor ≠ .slice s := by fresh_src) →
      (hg : g = true → f = true ∧ (E.mode.frame ∨ (E.mode = .bor ∧ E.heldFresh = true)) ∧
        E.ty.holdsView = false ∧ E.held = [] := by fresh_src) →
      RhsT Γ F (.getl y) { projE y E a with fresh := f, heldFresh := g } Γ
  | getr {y : Var} {E : Entry} {a b : Ty} {f g : Bool} :
      Γ y = some E → E.live = true → E.ty.undtor = .sum a b →
      (hf : f = true → FreshSrc Γ y ∧ ∀ s, b.undtor ≠ .slice s := by fresh_src) →
      (hg : g = true → f = true ∧ (E.mode.frame ∨ (E.mode = .bor ∧ E.heldFresh = true)) ∧
        E.ty.holdsView = false ∧ E.held = [] := by fresh_src) →
      RhsT Γ F (.getr y) { projE y E b with fresh := f, heldFresh := g } Γ
  | takel {y : Var} {E : Entry} {a b : Ty} :
      Γ y = some E → E.live = true → E.mode = .own →
      -- (Agora #632: or an enum under its destructor type, the payload one
      -- that holds a destructor value: the statement that binds it, `letd` or
      -- `assign`, asks that the enum's destructor is its glue, `TakeOK`)
      (E.ty = .sum a b ∨ ∃ f, E.ty = .dtor f (.sum a b) ∧ a.holdsDtor = true) → y ∉ F → NoPin Γ y →
      DtorSafe Γ .replace false y → (hof : OwnFree y E := by own_free) →
      RhsT Γ F (.takel y) (compE E a) (setE (kill .replace false y Γ) y { E with live := false, dtor := false })
  | taker {y : Var} {E : Entry} {a b : Ty} :
      Γ y = some E → E.live = true → E.mode = .own →
      (E.ty = .sum a b ∨ ∃ f, E.ty = .dtor f (.sum a b) ∧ b.holdsDtor = true) → y ∉ F → NoPin Γ y →
      DtorSafe Γ .replace false y → (hof : OwnFree y E := by own_free) →
      RhsT Γ F (.taker y) (compE E b) (setE (kill .replace false y Γ) y { E with live := false, dtor := false })
  /-- A closure literal.  A3.5b: its type says what its environment may hold
      (`q`), from the environment's type and the captures by name
      (`Cross.Fits`): one that holds no view and captures nothing by name is
      Send (a spawn's, and since A3.5's second cut a lock's or a channel's),
      one that also holds no cell share Sync (an `Arc`'s), one that holds no
      share at all bare. -/
  | pack {fs : List Nat} {te : Ty} {ms : List Nat} {q : Cross} {y : Var} {cs : List (Var × PMode × Ty)}
      {Ey : Entry} {Γ1 : Ctx} {D : List Dep} :
      Γ y = some Ey → Ey.live = true → Ey.ty = te → PushArg Γ F y Ey te D Γ1 → CapsOK Γ1 F D cs →
      q.Fits te cs →
      -- (a closure the environment holds that may change a binding by name:
      -- running this package changes it, its name is among what it holds)
      RhsT Γ F (.pack fs te ms y cs) ⟨.fn ms q, .own, true, [], D ++ capDeps cs, false, false, false, false⟩ Γ1
  /-- A3.1: `y`'s value, of a type that holds no view and no closure, moves
      into a fresh block (an owner moves its tree, which becomes the block's
      payload; an integer is copied); the result is an owned share, which
      holds nothing (the payload views nothing). -/
  | arcNew {t : Ty} {y : Var} {Ey : Entry} {Γ1 : Ctx} {D : List Dep} :
      Γ y = some Ey → Ey.live = true → Ey.ty = t →
      -- (A2-drop.3d: a block's payload owns no destructor value, or (Agora
      -- #610) is one at its top, which the sweep hands to a destructor frame
      -- of the thread whose step leaves its block unreached, `Mem.sweepD`, or
      -- (Agora #755) a drained `Vec` of them at any depth, `Ty.dnest`, which
      -- that frame drains)
      (t.dtorFree = true ∨ t.dnest = true) → t.holdsView = false ∧ t.hasFn = false →
      -- A3.5: an `Arc`'s payload is reached from every thread that holds a
      -- share, so it holds no library handle (a cell share is not Sync)
      t.hasCell = false →
      -- Agora #837: nor a read guard (`% NotSend`, nurlc's `RGuard`)
      t.hasGuard = false →
      PushArg Γ F y Ey t D Γ1 →
      RhsT Γ F (.arcNew t y) ⟨.arc t, .own, true, [], [], false, false, false, false⟩ Γ1
  /-- AGORA-1179: `arc_new` of an owner whose tree views itself (`ArcSelf`):
      it moves as `PushArg.move` moves it, but for `OwnFree`, into a fresh
      block of a type that holds no closure and no destructor value, whose
      payload then views only itself or a static literal's text
      (`Blk.ViewsOK`, `PaySelf`). -/
  | arcNewS {t : Ty} {y : Var} {Ey : Entry} :
      Γ y = some Ey → Ey.live = true → Ey.ty = t → Ey.mode = .own → t.owning = true → y ∉ F →
      NoPin Γ y → DtorSafe Γ .replace false y →
      t.dtorFree = true → t.hasFn = false → t.hasCell = false → t.hasGuard = false → t.hasArc = false →
      ArcSelf y Ey →
      RhsT Γ F (.arcNew t y) ⟨.arc t, .own, true, [], [], false, false, false, false⟩
        (setE (kill .replace false y Γ) y { Ey with live := false, dtor := false })
  /-- A3.1: a new share of the block `a` shares: owned, holding nothing. -/
  | arcClone {a : Var} {E : Entry} {t : Ty} :
      Γ a = some E → E.live = true → E.ty = .arc t →
      RhsT Γ F (.arcClone a) ⟨.arc t, .own, true, [], [], false, false, false, false⟩ Γ
  /-- AGORA-1319: a copy of an owned `lent` package (nurlc's
      `nurl_closure_clone`: a closure handed to a parameter the result keeps,
      or captured by another closure): an owner of nothing (`Ty.lentEnv`), so a
      second owner of no address, which holds what `y` holds, never `y`
      itself. So the copy outlives `y`: a caller's temporary closure handed to
      a combinator may end before the combinator's result does, as nurlc's
      counted environment lets it. -/
  | dup {y : Var} {E : Entry} {ms : List Nat} :
      Γ y = some E → E.live = true → E.ty = .fn ms .lent → E.mode = .own →
      RhsT Γ F (.dup y) ⟨.fn ms .lent, .own, true, [], E.held, false, false, false, false⟩ Γ
  /-- A3.1: the payload, lent through a share of `a` (`getE`), so it ends
      with `a` like any borrow. A handle into the payload lands through that
      share (`Landed`), so it is valid while the block lives. The payload
      holds no view and no closure. -/
  | arcGet {a : Var} {E : Entry} {t : Ty} :
      Γ a = some E → E.live = true → E.ty.Lends t → t.holdsView = false → t.hasFn = false →
      RhsT Γ F (.arcGet a) (getE a E t) Γ
  /-- A3.2: `locked_new`: `y`'s value, of a type that holds no view and no
      closure that holds bindings by name (it is Send) — `arc`, lock and
      (A3.5's second cut) cell shares it may hold, which the lock's block
      keeps alive, a cell share past the crossing check (`EvalR.lockNew`) —
      moves into a fresh lock block; the result is an owned lock share, which
      holds nothing. -/
  | lockNew {t : Ty} {y : Var} {Ey : Entry} {Γ1 : Ctx} {D : List Dep} :
      Γ y = some Ey → Ey.live = true → Ey.ty = t →
      -- (A2-drop.3d: the value owns no destructor value, or, Agora #755, is
      -- one at its top holding no cell share: `Locked D`, `Ty.lkPay`;
      -- Agora #803: `arc` and lock shares allowed)
      t.lkPay = true → t.holdsView = false ∧ t.hasFn = false →
      -- Agora #837: no read guard goes into a lock (`% NotSend`: the lock
      -- may hand it to another thread)
      t.hasGuard = false →
      PushArg Γ F y Ey t D Γ1 →
      RhsT Γ F (.lockNew t y) ⟨.lk t, .own, true, [], [], false, false, false, false⟩ Γ1
  /-- A3.2: `Locked_share`: a new share of the lock block `a` shares: owned,
      holding nothing. -/
  | lockClone {a : Var} {E : Entry} {t : Ty} :
      Γ a = some E → E.live = true → E.ty = .lk t →
      RhsT Γ F (.lockClone a) ⟨.lk t, .own, true, [], [], false, false, false, false⟩ Γ
  /-- A3.3: `rw_read a`: a read guard of the lock (an `RwLocked`) `a` (a
      live share) shares: an owned `arc` share of a new view of its payload,
      holding nothing.  What `arcGet` lends through it is frozen (`getE`'s
      `share` dependency, which `ThruOK` and `canDo` refuse every change
      through) and ends with the guard. -/
  | rwRead {a : Var} {E : Entry} {t : Ty} :
      Γ a = some E → E.live = true → E.ty = .lk t →
      -- A3.5's second cut: read guards lend the value to several threads at
      -- once, so it faces the Sync question, as an `Arc`'s payload does (h357)
      -- (Agora #804: and it may own a destructor value, `RwLocked D`: the
      -- view reads the lock's payload in place and owns none of it, so no
      -- sweep and no reap of the view drops it; the lock block's last share
      -- does, once, `Ty.rview`)
      t.hasCell = false →
      RhsT Γ F (.rwRead a) ⟨.rguard t, .own, true, [], [], false, false, false, false⟩ Γ
  /-- A3.3: `rw_try_read a`: `rw_read`'s guard as an owned option
      (`Option` is `sum int _`), holding nothing; matched by value
      (`taker`), its `some` is `rw_read`'s entry.  A read guard lends the
      payload to every reader at once, so the payload holds no library handle
      (a cell share is not Sync, A3.5). -/
  | rwTryRead {a : Var} {E : Entry} {t : Ty} :
      Γ a = some E → E.live = true → E.ty = .lk t → t.hasCell = false →
      RhsT Γ F (.rwTryRead a) ⟨.sum .int (.rguard t), .own, true, [], [], false, false, false, false⟩ Γ
  /-- A3.3: `rw_try_write a`'s answer: an owned option of an integer, holding
      nothing; the write itself is `withLock`'s check-out (`Stmt.withTryWrite`). -/
  | rwTryWrite {a : Var} {E : Entry} {t : Ty} :
      Γ a = some E → E.live = true → E.ty = .lk t →
      RhsT Γ F (.rwTryWrite a) ⟨.sum .int .int, .own, true, [], [], false, false, false, false⟩ Γ
  /-- A3.4: an `Atomic`'s operation, through a live share of an integer lock
      block (`Atomic` is `lk int`): an integer. -/
  | atomic {op : AOp} {a : Var} {e1 e2 : Expr} {E : Entry} :
      Γ a = some E → E.live = true → E.ty = .lk .int → ExprT Γ e1 → ExprT Γ e2 →
      RhsT Γ F (.atomic op a e1 e2) intE Γ
  /-- A3.4: `chan_send a y`, through a live share of a channel of `s`:
      `y`'s value, an `s` (which holds no view: `Ty.ok`, as a lock's payload;
      A3.5's second cut: a cell share it may hold, past the crossing check,
      `EvalR.chanSend`), is handed over as `vec_push` takes it (`PushArg`: an
      owner moves, an integer is copied); the answer is an integer. -/
  | chanSend {a y : Var} {Ea Ey : Entry} {s : Ty} {Γ1 : Ctx} {D : List Dep} :
      Γ a = some Ea → Ea.live = true → Ea.ty.ChanOf s →
      Γ y = some Ey → Ey.live = true → Ey.ty = s → PushArg Γ F y Ey s D Γ1 →
      RhsT Γ F (.chanSend a y) intE Γ1
  /-- A3.4: `chan_recv` / `chan_try_recv`, through a live share of a channel
      (`Channel s` is `lk (prod (vec s) int)`: its queue and its flag, or,
      Agora #755, that struct under its glue, `Ty.ChanOf`): an
      owned `Option s` (`sum int s`), holding nothing (`s` holds no view:
      `Ty.ok`; the shares it holds the queue's block kept alive). -/
  | chanRecv {w : Bool} {a : Var} {E : Entry} {s : Ty} :
      Γ a = some E → E.live = true → E.ty.ChanOf s →
      RhsT Γ F (.chanRecv w a) ⟨.sum .int s, .own, true, [], [], false, false, false, false⟩ Γ
  /-- A3.4: `chan_close`, through a live share of a channel. -/
  | chanClose {a : Var} {E : Entry} {s : Ty} :
      Γ a = some E → E.live = true → E.ty.ChanOf s →
      RhsT Γ F (.chanClose a) intE Γ
  /-- A3.5: a library handle's constructor: `y`'s value, of a type that holds
      no view and no closure that holds bindings by name (a lock's payload:
      A3.5's second cut, shares it may hold, a cell share past the crossing
      check, `EvalR.cellNew`), moves into a fresh lock block; the result is an
      owned cell share, which holds nothing. -/
  | cellNew {t : Ty} {y : Var} {Ey : Entry} {Γ1 : Ctx} {D : List Dep} :
      Γ y = some Ey → Ey.live = true → Ey.ty = t →
      t.lkPay = true → t.holdsView = false ∧ t.hasFn = false → t.hasGuard = false →
      PushArg Γ F y Ey t D Γ1 →
      RhsT Γ F (.cellNew t y) ⟨.cell t, .own, true, [], [], false, false, false, false⟩ Γ1
  /-- A3.5: a copy of a library handle (`PNCounter_share`): a new owned cell
      share, from one a live binding holds — an owner's, or (A3.5's third
      cut) a borrow's: a lent cell share is the share (`lendOf`), as the
      runtime's `PNCounter_share` copies a handle it was lent. -/
  | cellClone {a : Var} {E : Entry} {t : Ty} :
      Γ a = some E → E.live = true → E.ty = .cell t →
      RhsT Γ F (.cellClone a) ⟨.cell t, .own, true, [], [], false, false, false, false⟩ Γ
  /-- A3.6: a read of a module global set at start: an owned share of its
      block, holding nothing (a clone of the global's handle, which the global
      keeps).  Its type synchronises itself (`Ty.sync`: a lock share, or an
      `Arc` of no library handle), so a global is never a `Vec` (h263), a
      cell share or any owned tree; and no rule writes a global. -/
  | glob {g : Nat} {t : Ty} :
      t.sync = true → t.ok = true →
      RhsT Γ F (.glob g t) ⟨t, .own, true, [], [], false, false, false, false⟩ Γ
  /-- A3.2's second cut: `locked_take a`, through a live lock share of a
      `Locked t`: the payload, owned, of its type, holding nothing (it views
      nothing; its shares the block kept alive) — `withLock`'s `lockE t`
      (an integer is a plain integer). -/
  | lockTake {a : Var} {E : Entry} {t : Ty} :
      Γ a = some E → E.live = true → E.ty = .lk t →
      RhsT Γ F (.lockTake a) (lockE t) Γ
  /-- ... `locked_restore a y`: `y`'s value, a `t`, is handed back as
      `vec_push` takes it (`PushArg`: an owner moves and its entry dies, an
      integer is copied), as `chan_send` hands its value over; the answer is
      an integer.  Of any payload, as nurlc's (Agora #810: the restore fills
      only a block `locked_take` emptied, `EvalR.lockRestore`, never one a
      `withLock` has checked out, so a destructor value restored is never
      dropped with no code by the check-out's give-back; until then the rule
      asked `t.dtorFree`, Agora #755). -/
  | lockRestore {a y : Var} {Ea Ey : Entry} {t : Ty} {Γ1 : Ctx} {D : List Dep} :
      Γ a = some Ea → Ea.live = true → Ea.ty = .lk t →
      Γ y = some Ey → Ey.live = true → Ey.ty = t → PushArg Γ F y Ey t D Γ1 →
      RhsT Γ F (.lockRestore a y) intE Γ1
  /-- Agora #826: a take out of `y`'s place, a `Vec` that may be replaced
      (an owner, or an `inout .replace` parameter): the value moves out, as
      `moveOwn`'s does, to an owned binding that holds what `y` held; `y` is
      killed as a replace kills it (`kill .replace false y`, with
      `moveOwn`'s `NoPin` and `DtorSafe`) and keeps a fresh empty `Vec`:
      its entry stays live and holds nothing.  Its elements hold no view
      (a String is a `Vec` of bytes), so what `y` holds is empty wherever
      a call places it. -/
  | take {y : Var} {E : Entry} {t : Ty} :
      Γ y = some E → E.live = true → E.ty = .vec t → t.holdsView = false → canDo E.mode .replace →
      -- (no `letd` binding: one is of a type that holds views, `CtxWF.view`)
      E.dbind = false → y ∉ F → NoPin Γ y → DtorSafe Γ .replace false y → (hof : OwnFree y E := by own_free) →
      RhsT Γ F (.take y) ⟨E.ty, .own, true, [], E.held, false, false, false, false⟩
        (setE (kill .replace false y Γ) y ⟨E.ty, E.mode, true, [], [], false, false, false, false⟩)
  /-- AGORA-1054: a take out of `y`'s place, an option (`.sum .int b`) that
      may be replaced (an owner, or an `inout .replace` parameter: a run-once
      closure's environment, handed to its code): the payload moves out, as
      `taker`'s does, to what `compE` makes of it; `y` is killed as a replace
      kills it, with `take`'s `NoPin` and `DtorSafe`, and keeps `none`: its
      entry stays live and holds nothing.  The payload holds no view, so
      what `y` held is empty wherever a call places it. -/
  | takeS {y : Var} {E : Entry} {b : Ty} :
      Γ y = some E → E.live = true → E.ty = .sum .int b → b.holdsView = false → canDo E.mode .replace →
      E.dbind = false → y ∉ F → NoPin Γ y → DtorSafe Γ .replace false y → (hof : OwnFree y E := by own_free) →
      RhsT Γ F (.take y) (compE E b)
        (setE (kill .replace false y Γ) y ⟨E.ty, E.mode, true, [], [], false, false, false, false⟩)
  /-- AGORA-1365: `vec_split_off y i`: the elements from index `i` on move
      out, owned, into a fresh `Vec`; `y` keeps the first `i` elements and
      stays live. Typed as `vec_remove` (`canDo .drop`, `DtorSafe .drop`,
      context `kill .drop`): the suffix leaves `y`'s tree, so what depended
      on `y`'s buffer is killed. Out of range the result is an empty `Vec`
      and `y` is unchanged (stdlib/core/vec.nu:1012). -/
  | splitOff {y : Var} {i : Expr} {E : Entry} {t : Ty} :
      Γ y = some E → E.live = true → E.ty = .vec t → canDo E.mode .drop → y ∉ F →
      DtorSafe Γ .drop t.holdsView y → ExprT Γ i → (hof : OwnFree y E := by own_free) →
      RhsT Γ F (.splitOff y i) (popE y E (.vec t)) (kill .drop t.holdsView y Γ)

/-! ### Calls -/

/-- A field read with the fresh bit clear: `projE` itself. -/
theorem RhsT.fst_unfresh {Γ : Ctx} {F : List Var} {y : Var} {E : Entry} {a b : Ty}
    (hy : Γ y = some E) (hl : E.live = true) (ht : E.ty.undtor = .prod a b) :
    RhsT Γ F (.fst y) (projE y E a) Γ := by
  have h := RhsT.fst (F := F) (f := false) hy hl ht
  rwa [Entry.with_fresh_held_eq (by cases a <;> rfl) (by cases a <;> rfl)] at h

/-- A field read with the fresh bit clear: `projE` itself. -/
theorem RhsT.snd_unfresh {Γ : Ctx} {F : List Var} {y : Var} {E : Entry} {a b : Ty}
    (hy : Γ y = some E) (hl : E.live = true) (ht : E.ty.undtor = .prod a b) :
    RhsT Γ F (.snd y) (projE y E b) Γ := by
  have h := RhsT.snd (F := F) (f := false) hy hl ht
  rwa [Entry.with_fresh_held_eq (by cases b <;> rfl) (by cases b <;> rfl)] at h

/-- A payload read with the fresh bit clear: `projE` itself. -/
theorem RhsT.getl_unfresh {Γ : Ctx} {F : List Var} {y : Var} {E : Entry} {a b : Ty}
    (hy : Γ y = some E) (hl : E.live = true) (ht : E.ty.undtor = .sum a b) :
    RhsT Γ F (.getl y) (projE y E a) Γ := by
  have h := RhsT.getl (F := F) (f := false) hy hl ht
  rwa [Entry.with_fresh_held_eq (by cases a <;> rfl) (by cases a <;> rfl)] at h

/-- A payload read with the fresh bit clear: `projE` itself. -/
theorem RhsT.getr_unfresh {Γ : Ctx} {F : List Var} {y : Var} {E : Entry} {a b : Ty}
    (hy : Γ y = some E) (hl : E.live = true) (ht : E.ty.undtor = .sum a b) :
    RhsT Γ F (.getr y) (projE y E b) Γ := by
  have h := RhsT.getr (F := F) (f := false) hy hl ht
  rwa [Entry.with_fresh_held_eq (by cases b <;> rfl) (by cases b <;> rfl)] at h

/-- A2-drop.2: a right-hand side makes a value no binding has made its own
    yet: it runs no destructor (only `letd` arms a binding). -/
theorem RhsT.dtor_false {Γ Γ1 : Ctx} {F : List Var} {r : Rhs} {E : Entry} (h : RhsT Γ F r E Γ1) :
    E.dtor = false ∧ E.dbind = false := by
  cases h <;> simp [lentE]

theorem bor_vdeps (E : Entry) (h : E.mode = .bor) : E.vdeps = E.path ++ E.held := by
  simp [Entry.vdeps, h, Mode.ownSlot]

theorem lentE_vdeps {k : Shape} {Ey Ez : Entry} :
    (lentE k Ey Ez).vdeps =
      (Ey.lends Ey.path ++ k.snd (Ez.lends Ez.path)) ++ (Ey.lends Ey.held ++ k.snd (Ez.lends Ez.held)) :=
  bor_vdeps _ rfl

/-- What a part lends, of what it depends on, is of a type that is no number. -/
theorem Entry.mem_lends {E : Entry} {D : List Dep} {d : Dep} (h : d ∈ E.lends D) : E.ty ≠ .int ∧ d ∈ D := by
  unfold Entry.lends at h
  by_cases ht : E.ty = .int
  · rw [ite_eq_left ht] at h; cases h
  · rw [ite_eq_right ht] at h; exact ⟨ht, h⟩

theorem Entry.lends_eq {E : Entry} {D : List Dep} (ht : E.ty ≠ .int) : E.lends D = D := ite_eq_right ht

/-- A dependency of the literal is one of a part of it that is no number. -/
theorem mem_lentE_vdeps {k : Shape} {Ey Ez : Entry} (hy : Ey.mode = .bor) (hz : Ez.mode = .bor) {d : Dep}
    (h : d ∈ (lentE k Ey Ez).vdeps) :
    (Ey.ty ≠ .int ∧ d ∈ Ey.vdeps) ∨ (Ez.ty ≠ .int ∧ d ∈ Ez.vdeps) := by
  rw [lentE_vdeps] at h; rw [bor_vdeps _ hy, bor_vdeps _ hz]
  rcases List.mem_append.mp h with h | h <;> rcases List.mem_append.mp h with h | h
  · exact Or.inl ⟨(Entry.mem_lends h).1, List.mem_append_left _ (Entry.mem_lends h).2⟩
  · have h := k.snd_sub _ h
    exact Or.inr ⟨(Entry.mem_lends h).1, List.mem_append_left _ (Entry.mem_lends h).2⟩
  · exact Or.inl ⟨(Entry.mem_lends h).1, List.mem_append_right _ (Entry.mem_lends h).2⟩
  · have h := k.snd_sub _ h
    exact Or.inr ⟨(Entry.mem_lends h).1, List.mem_append_right _ (Entry.mem_lends h).2⟩

theorem RhsT.out {Γ Γ1 : Ctx} {F : List Var} {r : Rhs} {E : Entry} (hr : RhsT Γ F r E Γ1) :
    (E.mode = .own ∨ E.mode = .bor) ∧ E.live = true := by
  cases hr with
  | expr => exact ⟨Or.inr rfl, rfl⟩
  | new => exact ⟨Or.inl rfl, rfl⟩
  | moveOwn => exact ⟨Or.inl rfl, rfl⟩
  | fold => exact ⟨Or.inl rfl, rfl⟩
  | copyRoot => exact ⟨Or.inr rfl, rfl⟩
  | copyBor _ hl hm => exact ⟨Or.inr hm, hl⟩
  | moveUp => exact ⟨Or.inl rfl, rfl⟩
  | copyUp _ hl hm => exact ⟨Or.inr hm, hl⟩
  | borrow => exact ⟨Or.inr rfl, rfl⟩
  | @«at» _ _ _ t => cases t <;> exact ⟨Or.inr rfl, rfl⟩
  | atIdx => exact ⟨Or.inr rfl, rfl⟩
  | view => exact ⟨Or.inr rfl, rfl⟩
  | slit => exact ⟨Or.inr rfl, rfl⟩
  | lent => exact ⟨Or.inr rfl, rfl⟩
  | @sat _ _ _ t => cases t <;> exact ⟨Or.inr rfl, rfl⟩
  | @pop _ _ t => cases t <;> first | exact ⟨Or.inl rfl, rfl⟩ | exact ⟨Or.inr rfl, rfl⟩
  | @remove _ _ _ t => cases t <;> first | exact ⟨Or.inl rfl, rfl⟩ | exact ⟨Or.inr rfl, rfl⟩
  | pair => exact ⟨Or.inl rfl, rfl⟩
  | @fst _ _ a => cases a <;> exact ⟨Or.inr rfl, rfl⟩
  | @snd _ _ _ b => cases b <;> exact ⟨Or.inr rfl, rfl⟩
  | @field _ _ _ t => cases t <;> exact ⟨Or.inr rfl, rfl⟩
  | inl => exact ⟨Or.inl rfl, rfl⟩
  | inr => exact ⟨Or.inl rfl, rfl⟩
  | pack => exact ⟨Or.inl rfl, rfl⟩
  | @getl _ _ a => cases a <;> exact ⟨Or.inr rfl, rfl⟩
  | @getr _ _ _ b => cases b <;> exact ⟨Or.inr rfl, rfl⟩
  | @takel _ _ a => cases a <;> first | exact ⟨Or.inl rfl, rfl⟩ | exact ⟨Or.inr rfl, rfl⟩
  | @taker _ _ _ b => cases b <;> first | exact ⟨Or.inl rfl, rfl⟩ | exact ⟨Or.inr rfl, rfl⟩
  | arcNew => exact ⟨Or.inl rfl, rfl⟩
  | arcNewS => exact ⟨Or.inl rfl, rfl⟩
  | arcClone => exact ⟨Or.inl rfl, rfl⟩
  | dup => exact ⟨Or.inl rfl, rfl⟩
  | @arcGet _ _ t => cases t <;> exact ⟨Or.inr rfl, rfl⟩
  | lockNew => exact ⟨Or.inl rfl, rfl⟩
  | lockClone => exact ⟨Or.inl rfl, rfl⟩
  | rwRead => exact ⟨Or.inl rfl, rfl⟩
  | rwTryRead => exact ⟨Or.inl rfl, rfl⟩
  | rwTryWrite => exact ⟨Or.inl rfl, rfl⟩
  | atomic => exact ⟨Or.inr rfl, rfl⟩
  | chanSend => exact ⟨Or.inr rfl, rfl⟩
  | chanRecv => exact ⟨Or.inl rfl, rfl⟩
  | chanClose => exact ⟨Or.inr rfl, rfl⟩
  | cellNew => exact ⟨Or.inl rfl, rfl⟩
  | cellClone => exact ⟨Or.inl rfl, rfl⟩
  | glob => exact ⟨Or.inl rfl, rfl⟩
  | @lockTake _ _ t => unfold lockE; split <;> first | exact ⟨Or.inl rfl, rfl⟩ | exact ⟨Or.inr rfl, rfl⟩
  | lockRestore => exact ⟨Or.inr rfl, rfl⟩
  | take => exact ⟨Or.inl rfl, rfl⟩
  | @takeS _ _ b => cases b <;> first | exact ⟨Or.inl rfl, rfl⟩ | exact ⟨Or.inr rfl, rfl⟩
  | @splitOff _ _ _ t => exact ⟨Or.inl rfl, rfl⟩

/-! ### S2a (AGORA-1077): a moved value's dependencies on its old owner

When an owned value moves out of `y` into a new binding `x`, what it holds
that is rooted at `y` in memory is rooted at `x`: `x` owns the tree now (and
`y` is empty), so a view stored in the value that is valid through a share
`y` held is valid through the same share, which `x` holds.  What the value
holds by name stays as it is: a closure's capture names the binding it
captured (`NamesIn`), and a live owner holds no name of itself
(`DepsNamed`). -/

/-- One dependency, moved from `y` to `x`. -/
def Dep.moveTo (y x : Var) (d : Dep) : Dep :=
  if d.root = y ∧ d.kind.isName = false then ⟨x, d.kind⟩ else d

/-- S2a: dependencies rooted at `y` in memory, rooted at `x` instead. -/
def rootTo (y x : Var) (ds : List Dep) : List Dep := ds.map (Dep.moveTo y x)

/-- ... in what an entry holds. -/
def Entry.rootTo (y x : Var) (E : Entry) : Entry := { E with held := A2.rootTo y x E.held }

/-- S2b (AGORA-1077): the binding a right-hand side moves an owned value out
    of, emptying its owned slot: `y` itself (`RhsT.moveOwn`, `RhsT.moveUp`),
    or an enum's payload out of `y` (`RhsT.takel`, `RhsT.taker`). -/
@[simp] def Rhs.movesFrom : Rhs → Option Var
  | .var y => some y
  | .takel y => some y
  | .taker y => some y
  | .fold y _ => some y
  | _ => none

/-- AGORA-1177: the literal `letk`, `letdk` and `assignk` type: the moved
    owner `y` as its first field, or (`sw`) as its second, behind the field
    `z` copied in. -/
def Rhs.kpair (sw : Bool) (y z : Var) : Rhs := .pair (cond sw z y) (cond sw y z)

/-- ... and its type. -/
def Ty.kprod (sw : Bool) (a b : Ty) : Ty := .prod (cond sw b a) (cond sw a b)

@[simp] theorem Rhs.kpair_false (y z : Var) : Rhs.kpair false y z = .pair y z := rfl
@[simp] theorem Rhs.kpair_true (y z : Var) : Rhs.kpair true y z = .pair z y := rfl
@[simp] theorem Ty.kprod_false (a b : Ty) : Ty.kprod false a b = .prod a b := rfl
@[simp] theorem Ty.kprod_true (a b : Ty) : Ty.kprod true a b = .prod b a := rfl

/-- AGORA-1180: an enum literal of `y` (`letki`): its first variant
    (`b = false`), beside the type `a` of its second, or its second. -/
def Rhs.kinj (b : Bool) (y : Var) (a : Ty) : Rhs := cond b (.inr a y) (.inl y a)

/-- ... and its type. -/
def Ty.ksum (b : Bool) (t a : Ty) : Ty := cond b (.sum a t) (.sum t a)

@[simp] theorem Rhs.kinj_false (y : Var) (a : Ty) : Rhs.kinj false y a = .inl y a := rfl
@[simp] theorem Rhs.kinj_true (y : Var) (a : Ty) : Rhs.kinj true y a = .inr a y := rfl
@[simp] theorem Ty.ksum_false (t a : Ty) : Ty.ksum false t a = .sum t a := rfl
@[simp] theorem Ty.ksum_true (t a : Ty) : Ty.ksum true t a = .sum a t := rfl

theorem ownHeld_kprod (o sw : Bool) (a b : Ty) (H : List Dep) :
    ownHeld o (Ty.kprod sw a b) H = ownHeld o (.prod a b) H := by
  cases sw <;> simp [ownHeld, Ty.kprod, Ty.holdsView, Bool.or_comm]

/-- S2a: the entry the binding `x` takes from the right-hand side `r`, typed
    `E`: an owner moved out of `y` (`RhsT.moveOwn`, `RhsT.moveUp`; S2b: or a
    payload taken out of `y`, `RhsT.takel`, `RhsT.taker`) holds what was
    rooted at `y` as rooted at `x`; anything else as it is. -/
def Rhs.bindE (r : Rhs) (x : Var) (E : Entry) : Entry :=
  match r.movesFrom with
  | some y => if E.mode = .own then E.rootTo y x else E
  | none => E

@[simp] theorem Rhs.kinj_rename (b : Bool) (y : Var) (a : Ty) (ρ : Var → Var) :
    (Rhs.kinj b y a).rename ρ = Rhs.kinj b (ρ y) a := by
  cases b <;> rfl

@[simp] theorem Rhs.kpair_rename (sw : Bool) (y z : Var) (ρ : Var → Var) :
    (Rhs.kpair sw y z).rename ρ = Rhs.kpair sw (ρ y) (ρ z) := by
  cases sw <;> rfl

@[simp] theorem Rhs.kpair_bindE (sw : Bool) (y z x : Var) (E : Entry) : (Rhs.kpair sw y z).bindE x E = E := by
  cases sw <;> rfl

@[simp] theorem Rhs.kinj_bindE (b : Bool) (y : Var) (a : Ty) (x : Var) (E : Entry) :
    (Rhs.kinj b y a).bindE x E = E := by
  cases b <;> rfl

@[simp] theorem Ty.kprod_isStruct (sw : Bool) (a b : Ty) : (Ty.kprod sw a b).isStruct = true := by
  cases sw <;> rfl


theorem Dep.moveTo_kind (y x : Var) (d : Dep) : (d.moveTo y x).kind = d.kind := by
  unfold Dep.moveTo; split <;> rfl

theorem Dep.moveTo_cases (y x : Var) (d : Dep) :
    (d.moveTo y x = d ∧ ¬ (d.root = y ∧ d.kind.isName = false)) ∨
      (d.moveTo y x = ⟨x, d.kind⟩ ∧ d.root = y ∧ d.kind.isName = false) := by
  unfold Dep.moveTo; split
  · rename_i h; exact Or.inr ⟨rfl, h⟩
  · rename_i h; exact Or.inl ⟨rfl, h⟩

theorem Dep.moveTo_name {y x : Var} {d : Dep} (h : d.kind.isName = true) : d.moveTo y x = d := by
  unfold Dep.moveTo; rw [ite_eq_right (by rw [h]; simp)]

theorem mem_rootTo {y x : Var} {ds : List Dep} {d : Dep} :
    d ∈ rootTo y x ds ↔ ∃ d0 ∈ ds, d0.moveTo y x = d := by
  simp [rootTo]

/-- What a moved entry holds: what it held, or a memory dependency on `x`
    that it held on `y`. -/
theorem rootTo_mem_cases {y x : Var} {ds : List Dep} {d : Dep} (h : d ∈ rootTo y x ds) :
    (d ∈ ds ∧ ¬ (d.root = y ∧ d.kind.isName = false)) ∨
      (d.root = x ∧ d.kind.isName = false ∧ (⟨y, d.kind⟩ : Dep) ∈ ds) := by
  obtain ⟨d0, h0, rfl⟩ := mem_rootTo.mp h
  rcases Dep.moveTo_cases y x d0 with ⟨he, hn⟩ | ⟨he, hr, hnm⟩
  · rw [he]; exact Or.inl ⟨h0, hn⟩
  · rw [he]; refine Or.inr ⟨rfl, hnm, ?_⟩
    obtain ⟨r, k⟩ := d0; simp only at hr; subst hr; exact h0

theorem mem_rootTo_of {y x : Var} {ds : List Dep} {d : Dep} (h : d ∈ ds) : d.moveTo y x ∈ rootTo y x ds :=
  mem_rootTo.mpr ⟨d, h, rfl⟩

/-- A name is held after a move as before. -/
theorem rootTo_name_iff {y x : Var} {ds : List Dep} {d : Dep} (hn : d.kind.isName = true) :
    d ∈ rootTo y x ds ↔ d ∈ ds := by
  constructor
  · intro h
    rcases rootTo_mem_cases h with ⟨h, _⟩ | ⟨_, hnm, _⟩
    · exact h
    · rw [hn] at hnm; cases hnm
  · intro h; have := mem_rootTo_of (y := y) (x := x) h; rwa [Dep.moveTo_name hn] at this

theorem rootTo_nil_iff {y x : Var} {ds : List Dep} : rootTo y x ds = [] ↔ ds = [] := by
  simp [rootTo]

theorem rootTo_subset {y x : Var} {a b : List Dep} (h : a ⊆ b) : rootTo y x a ⊆ rootTo y x b :=
  fun d hd => by obtain ⟨d0, h0, rfl⟩ := mem_rootTo.mp hd; exact mem_rootTo_of (h h0)

theorem rootTo_append (y x : Var) (a b : List Dep) : rootTo y x (a ++ b) = rootTo y x a ++ rootTo y x b := by
  simp [rootTo]

/-- Where nothing is rooted at `y`, nothing moves. -/
theorem rootTo_of_not {y x : Var} {ds : List Dep} (h : ∀ d ∈ ds, d.root ≠ y) : rootTo y x ds = ds := by
  unfold rootTo
  conv => rhs; rw [← List.map_id ds]
  apply List.map_congr_left
  intro d hd; unfold Dep.moveTo; rw [ite_eq_right (fun hc => h d hd hc.1)]; rfl

/-- ... and where nothing there is a memory dependency on `y`. -/
theorem rootTo_of_not' {y x : Var} {ds : List Dep} (h : ∀ d ∈ ds, ¬ (d.root = y ∧ d.kind.isName = false)) :
    rootTo y x ds = ds := by
  unfold rootTo
  conv => rhs; rw [← List.map_id ds]
  apply List.map_congr_left
  intro d hd; unfold Dep.moveTo; rw [ite_eq_right (h d hd)]; rfl

/-- The roots after a move: those before, or `x`. -/
theorem roots_rootTo {y x r : Var} {ds : List Dep} (h : r ∈ roots (rootTo y x ds)) : r ∈ roots ds ∨ r = x := by
  obtain ⟨d, hd, rfl⟩ := List.mem_map.mp h
  rcases rootTo_mem_cases hd with ⟨h, _⟩ | ⟨h, _, _⟩
  · exact Or.inl (List.mem_map_of_mem h)
  · exact Or.inr h

@[simp] theorem Entry.rootTo_ty (y x : Var) (E : Entry) : (E.rootTo y x).ty = E.ty := rfl
@[simp] theorem Entry.rootTo_mode (y x : Var) (E : Entry) : (E.rootTo y x).mode = E.mode := rfl
@[simp] theorem Entry.rootTo_live (y x : Var) (E : Entry) : (E.rootTo y x).live = E.live := rfl
@[simp] theorem Entry.rootTo_path (y x : Var) (E : Entry) : (E.rootTo y x).path = E.path := rfl
@[simp] theorem Entry.rootTo_held (y x : Var) (E : Entry) : (E.rootTo y x).held = A2.rootTo y x E.held := rfl
@[simp] theorem Entry.rootTo_dtor (y x : Var) (E : Entry) : (E.rootTo y x).dtor = E.dtor := rfl
@[simp] theorem Entry.rootTo_dbind (y x : Var) (E : Entry) : (E.rootTo y x).dbind = E.dbind := rfl
@[simp] theorem Entry.rootTo_fresh (y x : Var) (E : Entry) : (E.rootTo y x).fresh = E.fresh := rfl
@[simp] theorem Entry.rootTo_heldFresh (y x : Var) (E : Entry) : (E.rootTo y x).heldFresh = E.heldFresh := rfl

/-- AGORA-1173: an entry with its memory dependencies rooted at `y` rooted
    at `x` instead, in its path and in what it holds. -/
def Entry.moveAll (y x : Var) (E : Entry) : Entry :=
  { E with path := A2.rootTo y x E.path, held := A2.rootTo y x E.held }

@[simp] theorem Entry.moveAll_ty (y x : Var) (E : Entry) : (E.moveAll y x).ty = E.ty := rfl
@[simp] theorem Entry.moveAll_mode (y x : Var) (E : Entry) : (E.moveAll y x).mode = E.mode := rfl
@[simp] theorem Entry.moveAll_live (y x : Var) (E : Entry) : (E.moveAll y x).live = E.live := rfl
@[simp] theorem Entry.moveAll_path (y x : Var) (E : Entry) : (E.moveAll y x).path = A2.rootTo y x E.path := rfl
@[simp] theorem Entry.moveAll_held (y x : Var) (E : Entry) : (E.moveAll y x).held = A2.rootTo y x E.held := rfl
@[simp] theorem Entry.moveAll_dtor (y x : Var) (E : Entry) : (E.moveAll y x).dtor = E.dtor := rfl
@[simp] theorem Entry.moveAll_dbind (y x : Var) (E : Entry) : (E.moveAll y x).dbind = E.dbind := rfl
@[simp] theorem Entry.moveAll_fresh (y x : Var) (E : Entry) : (E.moveAll y x).fresh = E.fresh := rfl

theorem Entry.moveAll_vdeps (y x : Var) (E : Entry) : (E.moveAll y x).vdeps = A2.rootTo y x E.vdeps := by
  unfold Entry.vdeps; simp only [moveAll_mode, moveAll_path, moveAll_held, rootTo_append]
  by_cases h : E.mode.ownSlot = true <;> simp [h, A2.rootTo]

/-- AGORA-1173: every entry's memory dependencies rooted at `y`, rooted at `x`. -/
def moveCtx (y x : Var) (Γ : Ctx) : Ctx := fun v => (Γ v).map (Entry.moveAll y x)


/-- AGORA-1173: the binding a literal `pair y z` binds to `x`, of the type
    `t`, the owned `y` moved into its first field and `z` copied into its
    second: an integer, or (AGORA-1174) a view, whose dependencies `H` the
    literal holds too, or another moved owner. `t` is the literal's type,
    `prod Ey.ty Ez.ty` (`letk`), or (AGORA-1174) a destructor type over it
    (`letdk`): then the binding is armed as `letd` arms it (`Entry.arm`). -/
def keepE (Ey : Entry) (t : Ty) (H : List Dep) : Entry :=
  ⟨t, .own, true, [], Ey.held ++ H, t.dtorViews, t.dtorViews, false, false⟩

/-- AGORA-1179: `keepE`, held-fresh as `hf` says (`selfCtx`). -/
def keepEB (Ey : Entry) (t : Ty) (H : List Dep) (hf : Bool) : Entry :=
  ⟨t, .own, true, [], Ey.held ++ H, t.dtorViews, t.dtorViews, false, hf⟩

/-- `letk`'s literal is armed by nothing. -/
@[simp] theorem Ty.dtorViews_prod (a b : Ty) : (Ty.prod a b).dtorViews = false := by
  simp [Ty.dtorViews, Ty.dnest]

@[simp] theorem Ty.dtorViews_kprod (sw : Bool) (a b : Ty) : (Ty.kprod sw a b).dtorViews = false := by
  cases sw <;> simp [Ty.kprod]

/-- AGORA-1174: one dependency, moved from any of the owners `ys` to `x`. -/
def Dep.moveToL (ys : List Var) (x : Var) (d : Dep) : Dep :=
  if d.root ∈ ys ∧ d.kind.isName = false then ⟨x, d.kind.moved⟩ else d

/-- ... in a list of them. -/
def rootToL (ys : List Var) (x : Var) (ds : List Dep) : List Dep := ds.map (Dep.moveToL ys x)

/-- ... in an entry's path and in what it holds. -/
def Entry.moveAllL (ys : List Var) (x : Var) (E : Entry) : Entry :=
  { E with path := A2.rootToL ys x E.path, held := A2.rootToL ys x E.held }

@[simp] theorem Entry.moveAllL_ty (ys : List Var) (x : Var) (E : Entry) : (E.moveAllL ys x).ty = E.ty := rfl
@[simp] theorem Entry.moveAllL_mode (ys : List Var) (x : Var) (E : Entry) : (E.moveAllL ys x).mode = E.mode := rfl
@[simp] theorem Entry.moveAllL_live (ys : List Var) (x : Var) (E : Entry) : (E.moveAllL ys x).live = E.live := rfl
@[simp] theorem Entry.moveAllL_path (ys : List Var) (x : Var) (E : Entry) :
    (E.moveAllL ys x).path = A2.rootToL ys x E.path := rfl
@[simp] theorem Entry.moveAllL_held (ys : List Var) (x : Var) (E : Entry) :
    (E.moveAllL ys x).held = A2.rootToL ys x E.held := rfl
@[simp] theorem Entry.moveAllL_dtor (ys : List Var) (x : Var) (E : Entry) : (E.moveAllL ys x).dtor = E.dtor := rfl
@[simp] theorem Entry.moveAllL_dbind (ys : List Var) (x : Var) (E : Entry) :
    (E.moveAllL ys x).dbind = E.dbind := rfl
@[simp] theorem Entry.moveAllL_fresh (ys : List Var) (x : Var) (E : Entry) :
    (E.moveAllL ys x).fresh = E.fresh := rfl
@[simp] theorem Entry.moveAllL_heldFresh (ys : List Var) (x : Var) (E : Entry) :
    (E.moveAllL ys x).heldFresh = E.heldFresh := rfl

theorem Dep.moveToL_cases (ys : List Var) (x : Var) (d : Dep) :
    (d.moveToL ys x = d ∧ ¬ (d.root ∈ ys ∧ d.kind.isName = false)) ∨
      (d.moveToL ys x = ⟨x, d.kind.moved⟩ ∧ d.root ∈ ys ∧ d.kind.isName = false) := by
  unfold Dep.moveToL; split
  · rename_i h; exact Or.inr ⟨rfl, h⟩
  · rename_i h; exact Or.inl ⟨rfl, h⟩

theorem Dep.moveToL_name {ys : List Var} {x : Var} {d : Dep} (h : d.kind.isName = true) : d.moveToL ys x = d := by
  unfold Dep.moveToL; rw [ite_eq_right (by rw [h]; simp)]

theorem Dep.moveToL_of_notName {ys : List Var} {x : Var} {d : Dep} (h : d.kind.isName = false) :
    d.moveToL ys x = ⟨if d.root ∈ ys then x else d.root, if d.root ∈ ys then d.kind.moved else d.kind⟩ := by
  unfold Dep.moveToL
  by_cases hr : d.root ∈ ys <;> simp [hr, h]

/-- Moving from `y :: ys` is moving from `y`, then from `ys`. -/
theorem Dep.moveToL_cons (y : Var) (ys : List Var) (x : Var) (d : Dep) :
    d.moveToL (y :: ys) x = (d.moveToL [y] x).moveToL ys x := by
  by_cases hnm : d.kind.isName = false
  · by_cases hry : d.root = y <;> by_cases hx : x ∈ ys <;> simp [Dep.moveToL, hnm, hry, hx]
  · have h : d.kind.isName = true := by cases h : d.kind.isName <;> simp_all
    rw [Dep.moveToL_name h, Dep.moveToL_name h, Dep.moveToL_name h]

theorem mem_rootToL {ys : List Var} {x : Var} {ds : List Dep} {d : Dep} :
    d ∈ rootToL ys x ds ↔ ∃ d0 ∈ ds, d0.moveToL ys x = d := by
  simp [rootToL]

theorem mem_rootToL_of {ys : List Var} {x : Var} {ds : List Dep} {d : Dep} (h : d ∈ ds) :
    d.moveToL ys x ∈ rootToL ys x ds :=
  mem_rootToL.mpr ⟨d, h, rfl⟩

/-- What a moved entry holds: what it held, or a memory dependency on `x`
    that it held on one of the moved owners (AGORA-2256: in the way it did,
    or, of a field, strictly inside, `Kind.moved`). -/
theorem rootToL_mem_cases {ys : List Var} {x : Var} {ds : List Dep} {d : Dep} (h : d ∈ rootToL ys x ds) :
    (d ∈ ds ∧ ¬ (d.root ∈ ys ∧ d.kind.isName = false)) ∨
      (d.root = x ∧ d.kind.isName = false ∧ ∃ y ∈ ys, ∃ k, d.kind = k.moved ∧ (⟨y, k⟩ : Dep) ∈ ds) := by
  obtain ⟨d0, h0, rfl⟩ := mem_rootToL.mp h
  rcases Dep.moveToL_cases ys x d0 with ⟨he, hn⟩ | ⟨he, hr, hnm⟩
  · rw [he]; exact Or.inl ⟨h0, hn⟩
  · rw [he]; exact Or.inr ⟨rfl, by simpa using hnm, d0.root, hr, d0.kind, rfl, h0⟩

theorem rootToL_name_iff {ys : List Var} {x : Var} {ds : List Dep} {d : Dep} (hn : d.kind.isName = true) :
    d ∈ rootToL ys x ds ↔ d ∈ ds := by
  constructor
  · intro h
    rcases rootToL_mem_cases h with ⟨h, _⟩ | ⟨_, hnm, _⟩
    · exact h
    · rw [hn] at hnm; cases hnm
  · intro h; have := mem_rootToL_of (ys := ys) (x := x) h; rwa [Dep.moveToL_name hn] at this

theorem rootToL_subset {ys : List Var} {x : Var} {a b : List Dep} (h : a ⊆ b) : rootToL ys x a ⊆ rootToL ys x b :=
  fun d hd => by obtain ⟨d0, h0, rfl⟩ := mem_rootToL.mp hd; exact mem_rootToL_of (h h0)

theorem rootToL_append (ys : List Var) (x : Var) (a b : List Dep) :
    rootToL ys x (a ++ b) = rootToL ys x a ++ rootToL ys x b := by
  simp [rootToL]

theorem rootToL_nil (ys : List Var) (x : Var) : rootToL ys x [] = [] := rfl

/-- Where nothing is rooted at a moved owner, nothing moves. -/
theorem rootToL_of_not {ys : List Var} {x : Var} {ds : List Dep} (h : ∀ d ∈ ds, d.root ∉ ys) :
    rootToL ys x ds = ds := by
  unfold rootToL
  conv => rhs; rw [← List.map_id ds]
  apply List.map_congr_left
  intro d hd; unfold Dep.moveToL; rw [ite_eq_right (fun hc => h d hd hc.1)]; rfl

/-- ... and where nothing there is a memory dependency on one. -/
theorem rootToL_of_not' {ys : List Var} {x : Var} {ds : List Dep}
    (h : ∀ d ∈ ds, ¬ (d.root ∈ ys ∧ d.kind.isName = false)) : rootToL ys x ds = ds := by
  unfold rootToL
  conv => rhs; rw [← List.map_id ds]
  apply List.map_congr_left
  intro d hd; unfold Dep.moveToL; rw [ite_eq_right (h d hd)]; rfl

/-- The roots after a move: those before, or `x`. -/
theorem roots_rootToL {ys : List Var} {x r : Var} {ds : List Dep} (h : r ∈ roots (rootToL ys x ds)) :
    r ∈ roots ds ∨ r = x := by
  obtain ⟨d, hd, rfl⟩ := List.mem_map.mp h
  rcases rootToL_mem_cases hd with ⟨h, _⟩ | ⟨h, _, _⟩
  · exact Or.inl (List.mem_map_of_mem h)
  · exact Or.inr h

theorem rootToL_cons (y : Var) (ys : List Var) (x : Var) (ds : List Dep) :
    rootToL (y :: ys) x ds = rootToL ys x (rootToL [y] x ds) := by
  simp only [rootToL, List.map_map]
  exact List.map_congr_left fun d _ => Dep.moveToL_cons y ys x d

theorem Entry.moveAllL_vdeps (ys : List Var) (x : Var) (E : Entry) :
    (E.moveAllL ys x).vdeps = A2.rootToL ys x E.vdeps := by
  unfold Entry.vdeps; simp only [moveAllL_mode, moveAllL_path, moveAllL_held, rootToL_append]
  by_cases h : E.mode.ownSlot = true <;> simp [h, A2.rootToL]

theorem Entry.moveAllL_cons (y : Var) (ys : List Var) (x : Var) (E : Entry) :
    E.moveAllL (y :: ys) x = (E.moveAllL [y] x).moveAllL ys x := by
  simp only [Entry.moveAllL, rootToL_cons y ys]

theorem rootToL_nilL (x : Var) (ds : List Dep) : rootToL [] x ds = ds :=
  rootToL_of_not (fun _ _ h => by cases h)

theorem Entry.moveAllL_nil (x : Var) (E : Entry) : E.moveAllL [] x = E := by
  simp only [Entry.moveAllL, rootToL_nilL]

/-- AGORA-1173: the context after `letv x (pair y z)` keeps what viewed the
    moved owners `ys` (`y`, and, AGORA-1174, `z` where it is one too): each
    is dead, and every dependency rooted at one is rooted at `x`, which now
    owns its value as a field. -/
def keepPre (ys : List Var) (x : Var) (Γ : Ctx) : Ctx := fun v =>
  if v ∈ ys then (Γ v).map (fun E => { E with live := false, dtor := false })
  else (Γ v).map (Entry.moveAllL ys x)

/-- ... `x` bound to the literal (`keepPre` is the context before it is). -/
def keepCtx (ys : List Var) (x : Var) (Γ : Ctx) (Ey : Entry) (tz : Ty) (H : List Dep) : Ctx :=
  setE (keepPre ys x Γ) x (keepE Ey tz H)

/-- AGORA-1179: `keepCtx`, its literal `keepEB`. -/
def keepCtxB (ys : List Var) (x : Var) (Γ : Ctx) (Ey : Entry) (tz : Ty) (H : List Dep) (hf : Bool) : Ctx :=
  setE (keepPre ys x Γ) x (keepEB Ey tz H hf)

theorem keepEB_false (Ey : Entry) (t : Ty) (H : List Dep) : keepEB Ey t H false = keepE Ey t H := rfl

theorem keepCtxB_false (ys : List Var) (x : Var) (Γ : Ctx) (Ey : Entry) (tz : Ty) (H : List Dep) :
    keepCtxB ys x Γ Ey tz H false = keepCtx ys x Γ Ey tz H := rfl

/-- AGORA-1179: `letks`'s context, `keepCtx`'s with the literal recording
    the view of its own tree (`⟨x, .own⟩`). The literal is held-fresh when
    the moved owner's type holds no view: every view its tree holds is then
    the one of its own tree, which its `held` records, so a call lifts it
    with no view of what the arguments hold (`RSetup.heldA`). -/
def selfCtx (y x : Var) (Γ : Ctx) (Ey : Entry) (tz : Ty) : Ctx :=
  keepCtxB [y] x Γ Ey tz [⟨x, .own⟩] (!Ey.ty.holdsView)

/-! ### AGORA-1177: `arc_new` keeps the moved owner's views

`arc_new y` moves `y`'s tree into a fresh `Arc` block whose share `x` owns.
What viewed `y` views the tree in the block's payload now, through `x`'s
share: a dependency `⟨x, .share⟩`, as a view `arc_get` lends of the
payload has it (`getE`). Nothing writes through it (`ThruOK.noShare`), and
it ends with `x`. A borrow so re-rooted is fresh no more: it reaches a
block, not the frame's own trees. -/

/-- A dependency in memory rooted at the moved owner `y`, a share of `x`. -/
def Dep.arcTo (y x : Var) (d : Dep) : Dep :=
  if d.root = y ∧ d.kind.isName = false then ⟨x, .share⟩ else d

/-- An entry depends in memory on something rooted at `y`. -/
def Entry.hitsMem (y : Var) (E : Entry) : Bool :=
  (E.path ++ E.held).any (fun d => d.root == y && !d.kind.isName)

/-- ... re-rooted, and fresh no more; an entry that depends on nothing
    rooted at `y` is as it was. (AGORA-1179: an owner keeps its held-fresh
    bit: what its tree views it still records, re-rooted.) -/
def Entry.arcTo (y x : Var) (E : Entry) : Entry :=
  if E.hitsMem y then
    { E with path := E.path.map (Dep.arcTo y x), held := E.held.map (Dep.arcTo y x) }
  else E

/-- The owned share `arc_new` makes (`RhsT.arcNew`). -/
def arcOwnE (t : Ty) : Entry := ⟨.arc t, .own, true, [], [], false, false, false, false⟩

/-- Before `x` is bound: `y` moved (dead, disarmed), every other entry
    re-rooted. -/
def arcPre (y x : Var) (Γ : Ctx) : Ctx := fun v =>
  if v = y then (Γ v).map (fun E => { E with live := false, dtor := false })
  else (Γ v).map (Entry.arcTo y x)

/-- The context after `arc_new y` bound to `x` keeps `y`'s views. -/
def arcKeepCtx (y x : Var) (Γ : Ctx) (t : Ty) : Ctx :=
  setE (arcPre y x Γ) x (arcOwnE t)

@[simp] theorem Dep.arcTo_root_ne {y x : Var} {d : Dep} (h : d.root ≠ y) : d.arcTo y x = d := by
  unfold Dep.arcTo; exact ite_eq_right (fun h' => h h'.1)

theorem Dep.arcTo_name {y x : Var} {d : Dep} (h : d.kind.isName = true) : d.arcTo y x = d := by
  unfold Dep.arcTo; exact ite_eq_right (fun h' => by rw [h'.2] at h; cases h)

theorem Dep.arcTo_cases (y x : Var) (d : Dep) :
    (d.arcTo y x = d ∧ ¬ (d.root = y ∧ d.kind.isName = false)) ∨
      (d.root = y ∧ d.kind.isName = false ∧ d.arcTo y x = ⟨x, .share⟩) := by
  unfold Dep.arcTo
  by_cases h : d.root = y ∧ d.kind.isName = false
  · exact Or.inr ⟨h.1, h.2, ite_eq_left h⟩
  · exact Or.inl ⟨ite_eq_right h, h⟩

@[simp] theorem Dep.arcTo_isName (y x : Var) (d : Dep) : (d.arcTo y x).kind.isName = d.kind.isName := by
  rcases Dep.arcTo_cases y x d with ⟨h, _⟩ | ⟨_, h2, h⟩ <;> rw [h]; rw [h2]; rfl

/-- What a re-rooted list holds: one of the list not rooted at `y` in
    memory, or `x`'s share for one that is. -/
theorem arcTo_mem_cases {y x : Var} {L : List Dep} {d : Dep} (h : d ∈ L.map (Dep.arcTo y x)) :
    (d ∈ L ∧ ¬ (d.root = y ∧ d.kind.isName = false)) ∨
      (d = ⟨x, .share⟩ ∧ ∃ e ∈ L, e.root = y ∧ e.kind.isName = false) := by
  obtain ⟨e, he, rfl⟩ := List.mem_map.mp h
  rcases Dep.arcTo_cases y x e with ⟨h1, h2⟩ | ⟨h1, h2, h3⟩
  · rw [h1]; exact Or.inl ⟨he, h2⟩
  · exact Or.inr ⟨h3, e, he, h1, h2⟩

/-- A name stays itself. -/
theorem arcTo_name_iff {y x : Var} {L : List Dep} {d : Dep} (hd : d.kind.isName = true) :
    d ∈ L.map (Dep.arcTo y x) ↔ d ∈ L := by
  constructor
  · intro h
    rcases arcTo_mem_cases h with ⟨h, _⟩ | ⟨rfl, _⟩
    · exact h
    · cases hd
  · intro h; exact List.mem_map.mpr ⟨d, h, Dep.arcTo_name hd⟩

theorem mem_arcTo_of {y x : Var} {L : List Dep} {d : Dep} (h : d ∈ L) : d.arcTo y x ∈ L.map (Dep.arcTo y x) :=
  List.mem_map_of_mem h

theorem Entry.arcTo_of_not {y x : Var} {E : Entry} (h : E.hitsMem y = false) : E.arcTo y x = E := by
  simp [Entry.arcTo, h]

/-- An entry that depends in memory on nothing rooted at `y` is not hit. -/
theorem Entry.hitsMem_false {y : Var} {E : Entry}
    (h : ∀ d ∈ E.path ++ E.held, d.root = y → d.kind.isName = true) : E.hitsMem y = false := by
  unfold Entry.hitsMem
  rw [List.any_eq_false]
  intro d hd
  by_cases hr : d.root = y
  · simp [hr, h d hd hr]
  · simp [hr]

@[simp] theorem Entry.arcTo_ty (y x : Var) (E : Entry) : (E.arcTo y x).ty = E.ty := by
  unfold Entry.arcTo; split <;> rfl
@[simp] theorem Entry.arcTo_mode (y x : Var) (E : Entry) : (E.arcTo y x).mode = E.mode := by
  unfold Entry.arcTo; split <;> rfl
@[simp] theorem Entry.arcTo_live (y x : Var) (E : Entry) : (E.arcTo y x).live = E.live := by
  unfold Entry.arcTo; split <;> rfl
@[simp] theorem Entry.arcTo_dtor (y x : Var) (E : Entry) : (E.arcTo y x).dtor = E.dtor := by
  unfold Entry.arcTo; split <;> rfl
@[simp] theorem Entry.arcTo_dbind (y x : Var) (E : Entry) : (E.arcTo y x).dbind = E.dbind := by
  unfold Entry.arcTo; split <;> rfl

/-- The path and what the entry holds, re-rooted (an entry not hit has
    nothing to re-root). -/
theorem Entry.arcTo_path (y x : Var) (E : Entry) : (E.arcTo y x).path = E.path.map (Dep.arcTo y x) := by
  unfold Entry.arcTo
  split
  · rfl
  · rename_i h
    have h' : E.hitsMem y = false := by simpa using h
    unfold Entry.hitsMem at h'
    rw [List.any_eq_false] at h'
    conv => lhs; rw [← List.map_id E.path]
    refine List.map_congr_left fun d hd => ?_
    have := h' d (List.mem_append_left _ hd)
    unfold Dep.arcTo
    rw [ite_eq_right]; · rfl
    intro ⟨h1, h2⟩; apply this; simp [h1, h2]

theorem Entry.arcTo_held (y x : Var) (E : Entry) : (E.arcTo y x).held = E.held.map (Dep.arcTo y x) := by
  unfold Entry.arcTo
  split
  · rfl
  · rename_i h
    have h' : E.hitsMem y = false := by simpa using h
    unfold Entry.hitsMem at h'
    rw [List.any_eq_false] at h'
    conv => lhs; rw [← List.map_id E.held]
    refine List.map_congr_left fun d hd => ?_
    have := h' d (List.mem_append_right _ hd)
    unfold Dep.arcTo
    rw [ite_eq_right]; · rfl
    intro ⟨h1, h2⟩; apply this; simp [h1, h2]

theorem Entry.arcTo_vdeps (y x : Var) (E : Entry) : (E.arcTo y x).vdeps = E.vdeps.map (Dep.arcTo y x) := by
  simp only [Entry.vdeps, Entry.arcTo_mode, Entry.arcTo_path, Entry.arcTo_held, List.map_append]
  by_cases h : E.mode.ownSlot = true <;> simp [h]

/-- AGORA-1180: a re-rooted entry keeps its freshness bits: what it was
    re-rooted to is a share of the frame's new binding (`FreshE`). -/
@[simp] theorem Entry.arcTo_fresh (y x : Var) (E : Entry) : (E.arcTo y x).fresh = E.fresh := by
  unfold Entry.arcTo; split <;> rfl
@[simp] theorem Entry.arcTo_heldFresh (y x : Var) (E : Entry) : (E.arcTo y x).heldFresh = E.heldFresh := by
  unfold Entry.arcTo; split <;> rfl

/-- AGORA-1174: the literal's second field `z`, beside the moved owner `y`:
    an integer, copied, or a view (a slice, borrowed or a borrowed
    parameter) of nothing rooted at `y`, copied as `RhsT.pair` copies one
    (`PushArg.slice`), whose dependencies `H` the literal holds. -/
inductive KeepZ (y z : Var) (Ez : Entry) : List Dep → List Var → Prop
  | int : Ez.ty = .int → Ez.mode = .bor → KeepZ y z Ez [] []
  | slice {s : Ty} : Ez.ty = .slice s → (Ez.mode = .bor ∨ Ez.mode = .rootb) →
      (∀ d ∈ Ez.vdeps, d.root ≠ y) →
      -- (AGORA-1408: a field is flat, `RhsT.pair`)
      s.holdsView = false → KeepZ y z Ez (derive z Ez .self ++ Ez.held) []
  /-- ... or (AGORA-1174) an owner other than `y`, moved in too, whose views
      follow it as `y`'s do, and what it holds the literal holds. -/
  | own : Ez.mode = .own → z ≠ y → KeepZ y z Ez Ez.held [z]

/-- AGORA-1177: the owner is the second field only beside a field copied in
    (no other owner moved), and only if it holds nothing, of a type that
    holds no views (so it holds nothing where a call places it either): the
    literal then holds what the first field does, as `keepE` records it. -/
def SwapOK (sw : Bool) (zs : List Var) (Ey : Entry) : Prop :=
  sw = true → zs = [] ∧ Ey.held = [] ∧ Ey.ty.holdsView = false

theorem SwapOK.false (zs : List Var) (Ey : Entry) : SwapOK false zs Ey := fun h => absurd h (by decide)

/-- AGORA-1179: what `letks` asks of its second field `z`: a live view of
    element type `u` into the tree of the owner `y` the literal moves, and
    nothing else: each memory dependency of its path is rooted at `y`, and
    it holds nothing, a fresh view of a frame's own buffer (`RhsT.view`), so
    it is that wherever a call places it. Moved into the literal beside
    `y`'s tree, the view is of the literal's own tree (`Kind.own`).
    AGORA-1180: or, by shares of `y` only, of a payload `y`'s tree reaches
    through its shares (a view of a buffer moved into an `Arc` the owner
    holds), which the literal's tree then reaches. -/
def SelfView (y : Var) (Ez : Entry) (u : Ty) : Prop :=
  Ez.ty = .slice u ∧ Ez.mode = .bor ∧ Ez.held = [] ∧ Ez.fresh = true ∧ Ez.heldFresh = true ∧
    u.holdsView = false ∧ (∀ d ∈ Ez.path, d.root = y ∧ d.kind.isName = false) ∧
    ((∀ d ∈ Ez.path, d.kind ≠ .share) ∨ ∀ d ∈ Ez.path, d.kind = .share)

/-- AGORA-1174: what the literal holds, `D`: dependencies named as a
    closure's capture may be named (`DepsNamed`), each rooted at a root of
    `Γ` other than the moved owners `ys`, and not at a live borrowed
    parameter that reaches one of them (`NoReachX`): their dependents follow
    them into the literal, which must not then reach itself. -/
def KeepH (Γ : Ctx) (ys : List Var) (D : List Dep) : Prop :=
  DepsNamed Γ D ∧ ∀ d ∈ D, (∀ w ∈ ys, NoReachX Γ w d) ∧ ∃ Er, Γ d.root = some Er ∧ Er.mode.isRoot = true

/-- AGORA-1174: what `letk` asks of each owner it moves into the literal:
    as `RhsT.pair` asks of a moved owner (`PushArg.move`): a live owner of
    a type that holds memory and no destructor, no borrowed parameter's, no
    destructor binding's view of it (`EndOK`), no live binding names it,
    and (AGORA-1179) it holds no view of its own tree (`OwnFree`). -/
def MoveOK (Γ : Ctx) (F : List Var) (ys : List Var) : Prop :=
  ∀ w ∈ ys, ∃ Ew, Γ w = some Ew ∧ Ew.live = true ∧ Ew.mode = .own ∧ Ew.ty.owning = true ∧
    Ew.ty.holdsDtor = false ∧ w ∉ F ∧ EndOK Γ w ∧
    (∀ v E, Γ v = some E → E.live = true → ∀ d ∈ E.vdeps, d.kind.isName = true → d.root ≠ w) ∧
    OwnFree w Ew

/-- AGORA-1174: what `letdk` asks of each owner it moves: `MoveOK`'s
    conditions but the type's. The literal is bound by `letd`, under its
    own destructor or its glue, so an owner whose type holds destructor
    values may move in: its binding is disarmed (`keepPre`), and the
    literal's drop runs their destructors. -/
def MoveOKd (Γ : Ctx) (F : List Var) (ys : List Var) : Prop :=
  ∀ w ∈ ys, ∃ Ew, Γ w = some Ew ∧ Ew.live = true ∧ Ew.mode = .own ∧ Ew.ty.owning = true ∧
    w ∉ F ∧ EndOK Γ w ∧
    (∀ v E, Γ v = some E → E.live = true → ∀ d ∈ E.vdeps, d.kind.isName = true → d.root ≠ w) ∧
    OwnFree w Ew

theorem MoveOK.d {Γ : Ctx} {F ys : List Var} (h : MoveOK Γ F ys) : MoveOKd Γ F ys := fun w hw => by
  obtain ⟨Ew, h1, h2, h3, h4, _, h6, h7, h8⟩ := h w hw
  exact ⟨Ew, h1, h2, h3, h4, h6, h7, h8⟩

/-- AGORA-1179: what `letak` asks of the owner it moves into an `Arc`:
    `MoveOK`'s conditions but `OwnFree`, which `ArcPay` asks where the
    payload must view nothing. -/
def MoveOKs (Γ : Ctx) (F : List Var) (ys : List Var) : Prop :=
  ∀ w ∈ ys, ∃ Ew, Γ w = some Ew ∧ Ew.live = true ∧ Ew.mode = .own ∧ Ew.ty.owning = true ∧
    Ew.ty.holdsDtor = false ∧ w ∉ F ∧ EndOK Γ w ∧
    (∀ v E, Γ v = some E → E.live = true → ∀ d ∈ E.vdeps, d.kind.isName = true → d.root ≠ w)

theorem MoveOK.s {Γ : Ctx} {F ys : List Var} (h : MoveOK Γ F ys) : MoveOKs Γ F ys := fun w hw => by
  obtain ⟨Ew, h1, h2, h3, h4, h5, h6, h7, h8, _⟩ := h w hw
  exact ⟨Ew, h1, h2, h3, h4, h5, h6, h7, h8⟩

/-- AGORA-1179: what `arc_new` asks of the payload's type `t` and the owner
    `y` it moves: no closure, and either no view, `y` holding none of its own
    tree (`RhsT.arcNew`), or no destructor value and no share (AGORA-1180:
    a view of the owner's own tree may then lie in no payload), `y` holding
    in memory only views of its own tree (`ArcSelf`, `RhsT.arcNewS`): the
    payload then views only itself. -/
def ArcPay (y : Var) (Ey : Entry) (t : Ty) : Prop :=
  t.hasFn = false ∧ (t.holdsView = false ∧ OwnFree y Ey ∨ t.dtorFree = true ∧ t.hasArc = false ∧ ArcSelf y Ey)

theorem KeepH.nil (Γ : Ctx) (ys : List Var) : KeepH Γ ys [] := ⟨fun _ h => (by cases h), fun _ h => (by cases h)⟩

/-- ... and of any part of it. -/
theorem KeepH.mono {Γ : Ctx} {ys : List Var} {D D' : List Dep} (h : KeepH Γ ys D) (hs : D' ⊆ D) :
    KeepH Γ ys D' := ⟨fun d hd => h.1 d (hs hd), fun d hd => h.2 d (hs hd)⟩

/-- AGORA-1174: what `letdk` records its literal as holding, `H`, beside
    what the copied second field holds, `Hz` (`KeepZ`): that, and perhaps
    more memory (as `letd` may record, `HeldUp`), whose roots `KeepH` asks
    to be bound. A call that places the body reads the literal as holding
    what the arguments held as well, and records it so. -/
def KeepUp (Hz H : List Dep) : Prop := Hz ⊆ H ∧ ∀ d ∈ H, d ∈ Hz ∨ d.kind.isName = false

theorem KeepUp.refl (H : List Dep) : KeepUp H H := ⟨List.Subset.refl _, fun _ h => Or.inl h⟩

/-- ... so what the fields hold alone is covered as the record is. -/
theorem KeepH.ofUp {Γ : Ctx} {ys : List Var} {D Hz H : List Dep} (h : KeepH Γ ys (D ++ H)) (hup : KeepUp Hz H) :
    KeepH Γ ys (D ++ Hz) :=
  h.mono fun d hd => by
    rcases List.mem_append.mp hd with h | h
    · exact List.mem_append_left _ h
    · exact List.mem_append_right _ (hup.1 h)

/-- An owner's dependencies are what it holds. -/
theorem Entry.rootTo_vdeps {y x : Var} {E : Entry} (h : E.mode.ownSlot = true) :
    (E.rootTo y x).vdeps = A2.rootTo y x E.vdeps := by
  simp [Entry.vdeps, h]

/-- Anything that moves nothing out is bound as it is. -/
@[simp] theorem Rhs.bindE_of_ne {r : Rhs} (h : r.movesFrom = none) (x : Var) (E : Entry) : r.bindE x E = E := by
  unfold Rhs.bindE; rw [h]

/-- ... as `simp` finds it, from the right-hand side's form. -/
@[simp] theorem Rhs.bindE_of_noMove {r : Rhs} (h : ∀ y, r ≠ .var y ∧ r ≠ .takel y ∧ r ≠ .taker y ∧ ∀ σ, r ≠ .fold y σ) (x : Var)
    (E : Entry) : r.bindE x E = E :=
  Rhs.bindE_of_ne (by cases r <;> simp_all) x E

/-- An owner moved out of `y` holds what it held rooted at `y` as rooted at `x`. -/
theorem Rhs.bindE_some_own {r : Rhs} {y x : Var} {E : Entry} (hr : r.movesFrom = some y) (h : E.mode = .own) :
    r.bindE x E = E.rootTo y x := by
  unfold Rhs.bindE; rw [hr]; simp [h]

/-- Anything not an owner is bound as it is. -/
theorem Rhs.bindE_not_own {r : Rhs} {x : Var} {E : Entry} (h : E.mode ≠ .own) : r.bindE x E = E := by
  unfold Rhs.bindE; split
  · simp [h]
  · rfl

/-- `bindE` is the entry itself, or (an owner moved out of some `y`) it with
    what it holds moved. -/
theorem Rhs.bindE_cases (r : Rhs) (x : Var) (E : Entry) :
    r.bindE x E = E ∨ ∃ y, r.movesFrom = some y ∧ E.mode = .own ∧ r.bindE x E = E.rootTo y x := by
  cases hr : r.movesFrom with
  | none => exact Or.inl (Rhs.bindE_of_ne hr x E)
  | some y =>
    by_cases h : E.mode = .own
    · exact Or.inr ⟨y, rfl, h, Rhs.bindE_some_own hr h⟩
    · exact Or.inl (Rhs.bindE_not_own h)

@[simp] theorem Rhs.bindE_var_own {y x : Var} {E : Entry} (h : E.mode = .own) :
    (Rhs.var y).bindE x E = E.rootTo y x := Rhs.bindE_some_own rfl h

theorem Rhs.bindE_var_not {y x : Var} {E : Entry} (h : E.mode ≠ .own) :
    (Rhs.var y).bindE x E = E := Rhs.bindE_not_own h

@[simp] theorem Rhs.bindE_ty (r : Rhs) (x : Var) (E : Entry) : (r.bindE x E).ty = E.ty := by
  rcases r.bindE_cases x E with h | ⟨_, _, _, h⟩ <;> rw [h]; rfl
@[simp] theorem Rhs.bindE_mode (r : Rhs) (x : Var) (E : Entry) : (r.bindE x E).mode = E.mode := by
  rcases r.bindE_cases x E with h | ⟨_, _, _, h⟩ <;> rw [h]; rfl
@[simp] theorem Rhs.bindE_live (r : Rhs) (x : Var) (E : Entry) : (r.bindE x E).live = E.live := by
  rcases r.bindE_cases x E with h | ⟨_, _, _, h⟩ <;> rw [h]; rfl
@[simp] theorem Rhs.bindE_path (r : Rhs) (x : Var) (E : Entry) : (r.bindE x E).path = E.path := by
  rcases r.bindE_cases x E with h | ⟨_, _, _, h⟩ <;> rw [h]; rfl
@[simp] theorem Rhs.bindE_dtor (r : Rhs) (x : Var) (E : Entry) : (r.bindE x E).dtor = E.dtor := by
  rcases r.bindE_cases x E with h | ⟨_, _, _, h⟩ <;> rw [h]; rfl
@[simp] theorem Rhs.bindE_dbind (r : Rhs) (x : Var) (E : Entry) : (r.bindE x E).dbind = E.dbind := by
  rcases r.bindE_cases x E with h | ⟨_, _, _, h⟩ <;> rw [h]; rfl
@[simp] theorem Rhs.bindE_fresh (r : Rhs) (x : Var) (E : Entry) : (r.bindE x E).fresh = E.fresh := by
  rcases r.bindE_cases x E with h | ⟨_, _, _, h⟩ <;> rw [h]; rfl
@[simp] theorem Rhs.bindE_heldFresh (r : Rhs) (x : Var) (E : Entry) :
    (r.bindE x E).heldFresh = E.heldFresh := by
  rcases r.bindE_cases x E with h | ⟨_, _, _, h⟩ <;> rw [h]; rfl

/-- A right-hand side with no root at `y` in what it holds is bound as it is. -/
theorem Rhs.bindE_of_not {y x : Var} {E : Entry} (h : ∀ d ∈ E.held, d.root ≠ y) :
    (Rhs.var y).bindE x E = E := by
  by_cases hmo : E.mode = .own
  · rw [Rhs.bindE_var_own hmo]
    show { E with held := A2.rootTo y x E.held } = E
    rw [rootTo_of_not h]
  · exact Rhs.bindE_var_not hmo

/-- The held list of a bound entry: what it held, or a memory dependency on
    `x` (the binding itself). -/
theorem Rhs.bindE_held_mem {r : Rhs} {x : Var} {E : Entry} {d : Dep} (h : d ∈ (r.bindE x E).held) :
    d ∈ E.held ∨ (d.root = x ∧ d.kind.isName = false) := by
  rcases r.bindE_cases x E with he | ⟨y, _, _, he⟩ <;> rw [he] at h
  · exact Or.inl h
  · rcases rootTo_mem_cases h with ⟨h, _⟩ | ⟨h1, h2, _⟩
    · exact Or.inl h
    · exact Or.inr ⟨h1, h2⟩

/-- ... and names it holds as before. -/
theorem Rhs.bindE_name_iff {r : Rhs} {x : Var} {E : Entry} {d : Dep} (hn : d.kind.isName = true) :
    d ∈ (r.bindE x E).held ↔ d ∈ E.held := by
  rcases r.bindE_cases x E with he | ⟨y, _, _, he⟩ <;> rw [he]
  exact rootTo_name_iff hn

theorem Rhs.bindE_vdeps_mem {r : Rhs} {x : Var} {E : Entry} {d : Dep} (h : d ∈ (r.bindE x E).vdeps) :
    d ∈ E.vdeps ∨ (d.root = x ∧ d.kind.isName = false) := by
  simp only [Entry.vdeps, Rhs.bindE_mode, Rhs.bindE_path, List.mem_append] at h ⊢
  rcases h with h | h
  · exact Or.inl (Or.inl h)
  · rcases Rhs.bindE_held_mem h with h | h
    · exact Or.inl (Or.inr h)
    · exact Or.inr h

theorem Rhs.bindE_vdeps_name {r : Rhs} {x : Var} {E : Entry} {d : Dep} (hn : d.kind.isName = true) :
    d ∈ (r.bindE x E).vdeps ↔ d ∈ E.vdeps := by
  simp only [Entry.vdeps, Rhs.bindE_mode, Rhs.bindE_path, List.mem_append, Rhs.bindE_name_iff hn]

/-- S2a: a moved owner bound where it was keeps a context well-formed: its
    new root is itself, an owner. -/
theorem CtxWF.rootTo {Γ : Ctx} {x : Var} {E : Entry} (h : CtxWF (A2.setE Γ x E)) (hos : E.mode.ownSlot = true)
    (y : Var) : CtxWF (A2.setE Γ x (E.rootTo y x)) := by
  have hroot : ∀ q, (∃ Er, A2.setE Γ x E q = some Er ∧ Er.mode.isRoot = true) →
      ∃ Er, A2.setE Γ x (E.rootTo y x) q = some Er ∧ Er.mode.isRoot = true := by
    rintro q ⟨Er, hq, hro⟩
    by_cases hqx : q = x
    · subst hqx; simp only [A2.setE, upd, ↓reduceIte, Option.some.injEq] at hq ⊢; subst hq
      exact ⟨_, rfl, hro⟩
    · simp only [A2.setE, upd, ite_eq_right hqx] at hq ⊢; exact ⟨Er, hq, hro⟩
  have hxr : ∃ Er, A2.setE Γ x (E.rootTo y x) x = some Er ∧ Er.mode.isRoot = true :=
    ⟨E.rootTo y x, by simp [A2.setE, upd], by
      rw [Entry.rootTo_mode]; revert hos; cases E.mode <;> simp [Mode.ownSlot, Mode.isRoot]⟩
  have hEx : ∀ v Ev, A2.setE Γ x (E.rootTo y x) v = some Ev → v ≠ x → A2.setE Γ x E v = some Ev :=
    fun v Ev hv hvx => by simp only [A2.setE, upd, ite_eq_right hvx] at hv ⊢; exact hv
  have hE : A2.setE Γ x E x = some E := by simp [A2.setE, upd]
  refine ⟨fun v Ev hv hl hn q hq => ?_, fun v Ev hv hd hos' hn d hdd hnm => ?_,
    fun v Ev hv ha => ?_, fun v Ev hv hd => ?_⟩
  · by_cases hvx : v = x
    · subst hvx; simp only [A2.setE, upd, ↓reduceIte, Option.some.injEq] at hv; subst hv
      rw [Entry.rootTo_vdeps hos] at hq
      rcases roots_rootTo hq with hq | rfl
      · exact hroot _ (h.live v E hE hl hn _ hq)
      · exact hxr
    · exact hroot q (h.live v Ev (hEx v Ev hv hvx) hl hn q hq)
  · by_cases hvx : v = x
    · subst hvx; simp only [A2.setE, upd, ↓reduceIte, Option.some.injEq] at hv; subst hv
      rw [Entry.rootTo_vdeps hos] at hdd
      rcases rootTo_mem_cases hdd with ⟨hd', _⟩ | ⟨hdx, _, _⟩
      · exact hroot _ (h.dtor v E hE hd hos' hn d hd' hnm)
      · rw [hdx]; exact hxr
    · exact hroot _ (h.dtor v Ev (hEx v Ev hv hvx) hd hos' hn d hdd hnm)
  · by_cases hvx : v = x
    · subst hvx; simp only [A2.setE, upd, ↓reduceIte, Option.some.injEq] at hv; subst hv
      exact h.arm v E hE ha
    · exact h.arm v Ev (hEx v Ev hv hvx) ha
  · by_cases hvx : v = x
    · subst hvx; simp only [A2.setE, upd, ↓reduceIte, Option.some.injEq] at hv; subst hv
      exact h.view v E hE hd
    · exact h.view v Ev (hEx v Ev hv hvx) hd

/-- S2a: a weaker entry, moved, is weaker than the entry moved. -/
theorem EntryWeaker.rootTo {E E' : Entry} (hw : EntryWeaker E E') (y x : Var) :
    EntryWeaker (E.rootTo y x) (E'.rootTo y x) := by
  have hiff : ∀ {A B : List Dep}, (∀ d, d.kind.isName = false → (d ∈ A ↔ d ∈ B)) →
      ∀ d, d.kind.isName = false → (d ∈ A2.rootTo y x A ↔ d ∈ A2.rootTo y x B) := by
    intro A B hAB d hd
    simp only [mem_rootTo]
    constructor
    · rintro ⟨d0, h0, rfl⟩
      exact ⟨d0, (hAB d0 (by rw [← Dep.moveTo_kind y x d0]; exact hd)).mp h0, rfl⟩
    · rintro ⟨d0, h0, rfl⟩
      exact ⟨d0, (hAB d0 (by rw [← Dep.moveTo_kind y x d0]; exact hd)).mpr h0, rfl⟩
  exact
    { ty := hw.ty
      mode := hw.mode
      fixed := fun hf => by rw [hw.fixed hf]
      live := fun hl => by
        obtain ⟨h1, h2, h3⟩ := hw.live hl
        exact ⟨h1, h2, rootTo_subset h3⟩
      dtor := fun hd => ⟨(hw.dtor hd).1, rootTo_subset (hw.dtor hd).2⟩
      dbind := hw.dbind
      raise := hw.raise
      dheld := fun hd ho hn => hiff (hw.dheld hd ho hn)
      fresh := hw.fresh
      heldFresh := hw.heldFresh }

theorem CtxWF.bindE {Γ : Ctx} {x : Var} {E : Entry} (h : CtxWF (A2.setE Γ x E)) (r : Rhs) :
    CtxWF (A2.setE Γ x (r.bindE x E)) := by
  rcases r.bindE_cases x E with he | ⟨y, _, hmo, he⟩ <;> rw [he]
  · exact h
  · exact h.rootTo (by rw [hmo]; rfl) y

/-- S2a: ... and keeps what it holds by name well-formed: names are kept,
    and a root's entry holds nothing after the move iff it did before. -/
theorem NameWF.rootTo {Γ : Ctx} {x : Var} {E : Entry} (h : NameWF (A2.setE Γ x E)) (y : Var) :
    NameWF (A2.setE Γ x (E.rootTo y x)) := by
  have hroot : ∀ q Er, A2.setE Γ x E q = some Er → ∃ Er', A2.setE Γ x (E.rootTo y x) q = some Er' ∧
      Er'.live = Er.live ∧ (Er'.held = [] ↔ Er.held = []) ∧ Er'.ty = Er.ty ∧ Er'.mode = Er.mode := by
    intro q Er hq
    by_cases hqx : q = x
    · subst hqx; simp only [A2.setE, upd, ↓reduceIte, Option.some.injEq] at hq ⊢; subst hq
      exact ⟨_, rfl, rfl, by simp [rootTo_nil_iff], rfl, rfl⟩
    · simp only [A2.setE, upd, ite_eq_right hqx] at hq ⊢; exact ⟨Er, hq, rfl, Iff.rfl, rfl, rfl⟩
  intro v Ev hv hl hn d hd b t hk
  have hnm : d.kind.isName = true := by rw [hk]; rfl
  have hd0 : ∃ Ev0, A2.setE Γ x E v = some Ev0 ∧ Ev0.live = true ∧ (Ev0.ty ≠ .int ∨ Ev0.mode = .rootb) ∧
      d ∈ Ev0.vdeps := by
    by_cases hvx : v = x
    · subst hvx; simp only [A2.setE, upd, ↓reduceIte, Option.some.injEq] at hv; subst hv
      refine ⟨E, by simp [A2.setE, upd], hl, hn, ?_⟩
      simp only [Entry.vdeps, Entry.rootTo_mode, Entry.rootTo_path, Entry.rootTo_held, List.mem_append] at hd ⊢
      rcases hd with hd | hd
      · exact Or.inl hd
      · exact Or.inr ((rootTo_name_iff hnm).mp hd)
    · simp only [A2.setE, upd, ite_eq_right hvx] at hv ⊢; exact ⟨Ev, hv, hl, hn, hd⟩
  obtain ⟨Ev0, hv0, hl0, hn0, hdd⟩ := hd0
  obtain ⟨Er, hEr, hlr, hhr, htr, hor, hcr, hvr⟩ := h v Ev0 hv0 hl0 hn0 d hdd b t hk
  obtain ⟨Er', hEr', hl', hh', ht', hm'⟩ := hroot _ _ hEr
  exact ⟨Er', hEr', by rw [hl']; exact hlr, hh'.mpr hhr, by rw [ht']; exact htr, by rw [hm']; exact hor,
    by rw [hm']; exact hcr, hvr⟩

theorem NameWF.bindE {Γ : Ctx} {x : Var} {E : Entry} (h : NameWF (A2.setE Γ x E)) (r : Rhs) :
    NameWF (A2.setE Γ x (r.bindE x E)) := by
  rcases r.bindE_cases x E with he | ⟨y, _, _, he⟩ <;> rw [he]
  · exact h
  · exact h.rootTo y

/-- S2a: ... and keeps it fresh: freshness reads the roots' modes and a
    borrow's path, which a move keeps. -/
theorem FreshOK.rootTo {Γ : Ctx} {x : Var} {E : Entry} (h : FreshOK (A2.setE Γ x E)) (y : Var) :
    FreshOK (A2.setE Γ x (E.rootTo y x)) := by
  have hmode : ∀ q Er, A2.setE Γ x E q = some Er → ∃ Er', A2.setE Γ x (E.rootTo y x) q = some Er' ∧
      Er'.mode = Er.mode := by
    intro q Er hq
    by_cases hqx : q = x
    · subst hqx; simp only [A2.setE, upd, ↓reduceIte, Option.some.injEq] at hq ⊢; subst hq; exact ⟨_, rfl, rfl⟩
    · simp only [A2.setE, upd, ite_eq_right hqx] at hq ⊢; exact ⟨Er, hq, rfl⟩
  intro v Ev hv hl hn hm hf
  have hv0 : ∃ Ev0, A2.setE Γ x E v = some Ev0 ∧ Ev0.live = Ev.live ∧ Ev0.ty = Ev.ty ∧ Ev0.mode = Ev.mode ∧
      Ev0.fresh = Ev.fresh ∧ Ev0.path = Ev.path := by
    by_cases hvx : v = x
    · subst hvx; simp only [A2.setE, upd, ↓reduceIte, Option.some.injEq] at hv; subst hv
      exact ⟨E, by simp [A2.setE, upd], rfl, rfl, rfl, rfl, rfl⟩
    · simp only [A2.setE, upd, ite_eq_right hvx] at hv ⊢; exact ⟨Ev, hv, rfl, rfl, rfl, rfl, rfl⟩
  obtain ⟨Ev0, hv0, h1, h2, h3, h4, h5⟩ := hv0
  obtain ⟨hne, hall⟩ := h v Ev0 hv0 (h1 ▸ hl) (h2 ▸ hn) (h3 ▸ hm) (h4 ▸ hf)
  refine ⟨h5 ▸ hne, fun d hd => ?_⟩
  obtain ⟨hk, Er, hEr, hfr⟩ := hall d (h5 ▸ hd)
  obtain ⟨Er', hEr', hm'⟩ := hmode _ _ hEr
  exact ⟨hk, Er', hEr', hm' ▸ hfr⟩

theorem FreshOK.bindE {Γ : Ctx} {x : Var} {E : Entry} (h : FreshOK (A2.setE Γ x E)) (r : Rhs) :
    FreshOK (A2.setE Γ x (r.bindE x E)) := by
  rcases r.bindE_cases x E with he | ⟨y, _, _, he⟩ <;> rw [he]
  · exact h
  · exact h.rootTo y

/-! S2b (AGORA-1077): an assignment `= x r` gives `x` the entry `letv` would
bind, in `x`'s mode (`{ r.bindE x E with mode := M }`): an owner moved out of
`y` into `x` (an owner or an `inout` parameter, an owned slot either way)
holds what was rooted at `y` as rooted at `x`. -/

/-- Where nothing moves, nothing changes. -/
theorem Dep.moveTo_self (x : Var) (d : Dep) : d.moveTo x x = d := by
  unfold Dep.moveTo; split
  · rename_i h; obtain ⟨r, k⟩ := d; simp only at h; rw [h.1]
  · rfl

theorem rootTo_self (x : Var) (ds : List Dep) : rootTo x x ds = ds := by
  unfold rootTo; conv => rhs; rw [← List.map_id ds]
  exact List.map_congr_left fun d _ => Dep.moveTo_self x d

theorem Entry.rootTo_self (x : Var) (E : Entry) : E.rootTo x x = E := by
  simp only [Entry.rootTo, A2.rootTo_self]

/-- A moved entry in another mode is the entry in that mode, moved. -/
theorem Entry.rootTo_remode (y x : Var) (E : Entry) (M : Mode) :
    ({ E.rootTo y x with mode := M } : Entry) = ({ E with mode := M } : Entry).rootTo y x := rfl

/-- `bindE`, in a mode `M`: the entry in `M`, or (an owner moved out of some
    `y`) it, moved. -/
theorem Rhs.bindE_casesM (r : Rhs) (x : Var) (E : Entry) (M : Mode) :
    ({ r.bindE x E with mode := M } : Entry) = { E with mode := M } ∨
      ∃ y, r.movesFrom = some y ∧ E.mode = .own ∧
        ({ r.bindE x E with mode := M } : Entry) = ({ E with mode := M } : Entry).rootTo y x := by
  rcases r.bindE_cases x E with he | ⟨y, hy, hmo, he⟩
  · exact Or.inl (by rw [he])
  · exact Or.inr ⟨y, hy, hmo, by rw [he]; rfl⟩

/-! S2b (AGORA-1077): `unpair y x z` moves a struct out of `y` into its
fields `x` and `z`: each field, an owner, holds what was rooted at `y` as
rooted at itself (`(Rhs.var y).bindE`, as `letv` binds a value moved out of
`y`). -/

theorem setE_comm {Γ : Ctx} {x z : Var} (hxz : x ≠ z) (A B : Entry) :
    A2.setE (A2.setE Γ x A) z B = A2.setE (A2.setE Γ z B) x A := funext fun v => by
  by_cases hvx : v = x
  · subst hvx; simp [A2.setE, upd, hxz]
  · by_cases hvz : v = z
    · subst hvz; simp [A2.setE, upd, hvx]
    · simp [A2.setE, upd, hvx, hvz]

theorem CtxWF.bindE2 {Γ : Ctx} {x z : Var} {A B : Entry} (h : CtxWF (A2.setE (A2.setE Γ x A) z B))
    (hxz : x ≠ z) (y : Var) :
    CtxWF (A2.setE (A2.setE Γ x ((Rhs.var y).bindE x A)) z ((Rhs.var y).bindE z B)) := by
  have h1 := h.bindE (Rhs.var y)
  rw [setE_comm hxz] at h1 ⊢
  exact h1.bindE (Rhs.var y)

theorem NameWF.bindE2 {Γ : Ctx} {x z : Var} {A B : Entry} (h : NameWF (A2.setE (A2.setE Γ x A) z B))
    (hxz : x ≠ z) (y : Var) :
    NameWF (A2.setE (A2.setE Γ x ((Rhs.var y).bindE x A)) z ((Rhs.var y).bindE z B)) := by
  have h1 := h.bindE (Rhs.var y)
  rw [setE_comm hxz] at h1 ⊢
  exact h1.bindE (Rhs.var y)

theorem FreshOK.bindE2 {Γ : Ctx} {x z : Var} {A B : Entry} (h : FreshOK (A2.setE (A2.setE Γ x A) z B))
    (hxz : x ≠ z) (y : Var) :
    FreshOK (A2.setE (A2.setE Γ x ((Rhs.var y).bindE x A)) z ((Rhs.var y).bindE z B)) := by
  have h1 := h.bindE (Rhs.var y)
  rw [setE_comm hxz] at h1 ⊢
  exact h1.bindE (Rhs.var y)

/-! S2b (AGORA-1077): a push moves an element out of `y` into the
container `x` when the element's type owns memory (`PushArg.move`: an
integer or a slice is copied).  The container then holds what was rooted at
`y` as rooted at `x` (`pushE`): `x` owns the element's tree now.  A
container `letd` made (`dbind`) is left as it is: it gains no view
(`DKeep`), and a view of itself it may not have (`DSelf`, its glue's
`sink` argument). -/

/-- The container's entry after a push of `y`'s value (typed `Ey`). -/
def pushE (y x : Var) (Ey E : Entry) : Entry :=
  if Ey.ty.owning = true ∧ E.dbind = false then E.rootTo y x else E

theorem pushE_cases (y x : Var) (Ey E : Entry) :
    pushE y x Ey E = E ∨ (Ey.ty.owning = true ∧ E.dbind = false ∧ pushE y x Ey E = E.rootTo y x) := by
  unfold pushE; split
  · rename_i h; exact Or.inr ⟨h.1, h.2, rfl⟩
  · exact Or.inl rfl

@[simp] theorem pushE_of_not {y x : Var} {Ey E : Entry} (h : Ey.ty.owning = false) : pushE y x Ey E = E := by
  unfold pushE; rw [ite_eq_right (by rw [h]; simp)]

@[simp] theorem pushE_of_dbind {y x : Var} {Ey E : Entry} (h : E.dbind = true) : pushE y x Ey E = E := by
  unfold pushE; rw [ite_eq_right (by rw [h]; simp)]

/-- Where `y` roots nothing the entry holds, a push moves nothing. -/
@[simp] theorem pushE_of_noRoot {y x : Var} {Ey E : Entry} (h : ∀ d ∈ E.held, d.root ≠ y) : pushE y x Ey E = E := by
  rcases pushE_cases y x Ey E with he | ⟨_, _, he⟩
  · exact he
  · rw [he]; show { E with held := A2.rootTo y x E.held } = E; rw [rootTo_of_not h]

/-- ... nor where the entry holds nothing. -/
@[simp] theorem pushE_of_nil {y x : Var} {Ey E : Entry} (h : E.held = []) : pushE y x Ey E = E :=
  pushE_of_noRoot (by rw [h]; simp)

@[simp] theorem pushE_ty (y x : Var) (Ey E : Entry) : (pushE y x Ey E).ty = E.ty := by
  rcases pushE_cases y x Ey E with h | ⟨_, _, h⟩ <;> rw [h]; rfl
@[simp] theorem pushE_mode (y x : Var) (Ey E : Entry) : (pushE y x Ey E).mode = E.mode := by
  rcases pushE_cases y x Ey E with h | ⟨_, _, h⟩ <;> rw [h]; rfl
@[simp] theorem pushE_live (y x : Var) (Ey E : Entry) : (pushE y x Ey E).live = E.live := by
  rcases pushE_cases y x Ey E with h | ⟨_, _, h⟩ <;> rw [h]; rfl
@[simp] theorem pushE_path (y x : Var) (Ey E : Entry) : (pushE y x Ey E).path = E.path := by
  rcases pushE_cases y x Ey E with h | ⟨_, _, h⟩ <;> rw [h]; rfl
@[simp] theorem pushE_dtor (y x : Var) (Ey E : Entry) : (pushE y x Ey E).dtor = E.dtor := by
  rcases pushE_cases y x Ey E with h | ⟨_, _, h⟩ <;> rw [h]; rfl
@[simp] theorem pushE_dbind (y x : Var) (Ey E : Entry) : (pushE y x Ey E).dbind = E.dbind := by
  rcases pushE_cases y x Ey E with h | ⟨_, _, h⟩ <;> rw [h]; rfl
@[simp] theorem pushE_fresh (y x : Var) (Ey E : Entry) : (pushE y x Ey E).fresh = E.fresh := by
  rcases pushE_cases y x Ey E with h | ⟨_, _, h⟩ <;> rw [h]; rfl
@[simp] theorem pushE_heldFresh (y x : Var) (Ey E : Entry) : (pushE y x Ey E).heldFresh = E.heldFresh := by
  rcases pushE_cases y x Ey E with h | ⟨_, _, h⟩ <;> rw [h]; rfl

theorem CtxWF.pushE {Γ : Ctx} {x : Var} {E : Entry} (h : CtxWF (A2.setE Γ x E)) (hos : E.mode.ownSlot = true)
    (y : Var) (Ey : Entry) : CtxWF (A2.setE Γ x (A2.pushE y x Ey E)) := by
  rcases pushE_cases y x Ey E with he | ⟨_, _, he⟩ <;> rw [he]
  · exact h
  · exact h.rootTo hos y

theorem NameWF.pushE {Γ : Ctx} {x : Var} {E : Entry} (h : NameWF (A2.setE Γ x E)) (y : Var) (Ey : Entry) :
    NameWF (A2.setE Γ x (A2.pushE y x Ey E)) := by
  rcases pushE_cases y x Ey E with he | ⟨_, _, he⟩ <;> rw [he]
  · exact h
  · exact h.rootTo y

theorem FreshOK.pushE {Γ : Ctx} {x : Var} {E : Entry} (h : FreshOK (A2.setE Γ x E)) (y : Var) (Ey : Entry) :
    FreshOK (A2.setE Γ x (A2.pushE y x Ey E)) := by
  rcases pushE_cases y x Ey E with he | ⟨_, _, he⟩ <;> rw [he]
  · exact h
  · exact h.rootTo y

/-- What an entry holds that is not rooted at the moved owner's old binding,
    it holds after the move. -/
theorem Rhs.bindE_held_of {r : Rhs} {x : Var} {E : Entry} {d : Dep} (h : d ∈ E.held)
    (hd : ∀ y, r.movesFrom = some y → d.root ≠ y) : d ∈ (r.bindE x E).held := by
  rcases r.bindE_cases x E with he | ⟨y, hy, _, he⟩ <;> rw [he]
  · exact h
  · have := mem_rootTo_of (y := y) (x := x) h
    unfold Dep.moveTo at this; rwa [ite_eq_right (fun hc => hd y hy hc.1)] at this

theorem CtxWF.bindEM {Γ : Ctx} {x : Var} {E : Entry} {M : Mode} (h : CtxWF (A2.setE Γ x { E with mode := M }))
    (hos : E.mode = .own → M.ownSlot = true) (r : Rhs) :
    CtxWF (A2.setE Γ x { r.bindE x E with mode := M }) := by
  rcases r.bindE_casesM x E M with he | ⟨y, _, hmo, he⟩ <;> rw [he]
  · exact h
  · exact h.rootTo (hos hmo) y

/-! #### AGORA-1077: the moves keep `NoSelf` -/

/-- A moved owner bound where it was: what it held rooted at its old
    binding `y` it holds rooted at itself, and it held nothing rooted at
    `y` (`hy`), so it reaches itself through nothing new. -/
theorem NoSelf.rootTo {Γ : Ctx} {x : Var} {E : Entry} (h : NoSelf (A2.setE Γ x E)) (hos : E.mode.ownSlot = true)
    (y : Var) (hy : E.live = true → (E.ty ≠ .int ∨ E.mode = .rootb) → ∀ d ∈ E.held, d.kind.isName = false → d.kind ≠ .own → d.root ≠ y) :
    NoSelf (A2.setE Γ x (E.rootTo y x)) := by
  have hE : A2.setE Γ x E x = some E := by simp [A2.setE, upd]
  have hup : A2.setE Γ x (E.rootTo y x) = upd (A2.setE Γ x E) x (some (E.rootTo y x)) := by
    funext v; by_cases hvx : v = x <;> simp [A2.setE, upd, hvx]
  rw [hup]
  refine noSelf_upd (x := x) (E' := E.rootTo y x) h
    (fun hm => by rw [Entry.rootTo_mode] at hm; rw [hm] at hos; cases hos)
    fun hl hn d hdd hnm ho => ?_
  rw [Entry.rootTo_vdeps hos] at hdd
  rcases rootTo_mem_cases hdd with ⟨hd', _⟩ | ⟨hdx, _, hy'⟩
  · exact noSelf_old h hE hl hn hd' hnm ho
  · by_cases hk : d.kind = .own
    · exact absurd hdx (ho hk)
    · exact absurd rfl (hy hl hn ⟨y, d.kind⟩ (by simpa [Entry.vdeps, hos] using hy') hnm hk)

theorem NoSelf.bindE {Γ : Ctx} {x : Var} {E : Entry} (h : NoSelf (A2.setE Γ x E)) (r : Rhs)
    (hy : ∀ y, r.movesFrom = some y → E.live = true → (E.ty ≠ .int ∨ E.mode = .rootb) → ∀ d ∈ E.held,
      d.kind.isName = false → d.kind ≠ .own → d.root ≠ y) :
    NoSelf (A2.setE Γ x (r.bindE x E)) := by
  rcases r.bindE_cases x E with he | ⟨y, hmf, hmo, he⟩ <;> rw [he]
  · exact h
  · exact h.rootTo (by rw [hmo]; rfl) y (hy y hmf)

theorem NoSelf.bindEM {Γ : Ctx} {x : Var} {E : Entry} {M : Mode} (h : NoSelf (A2.setE Γ x { E with mode := M }))
    (hos : E.mode = .own → M.ownSlot = true) (r : Rhs)
    (hy : ∀ y, r.movesFrom = some y → E.live = true → (E.ty ≠ .int ∨ M = .rootb) →
      ∀ d ∈ E.held, d.kind.isName = false → d.kind ≠ .own → d.root ≠ y) :
    NoSelf (A2.setE Γ x { r.bindE x E with mode := M }) := by
  rcases r.bindE_casesM x E M with he | ⟨y, hmf, hmo, he⟩ <;> rw [he]
  · exact h
  · exact h.rootTo (hos hmo) y (hy y hmf)

theorem NoSelf.pushE {Γ : Ctx} {x : Var} {E : Entry} (h : NoSelf (A2.setE Γ x E)) (hos : E.mode.ownSlot = true)
    (y : Var) (Ey : Entry) (hy : Ey.ty.owning = true → E.live = true → (E.ty ≠ .int ∨ E.mode = .rootb) →
      ∀ d ∈ E.held, d.kind.isName = false → d.kind ≠ .own → d.root ≠ y) :
    NoSelf (A2.setE Γ x (A2.pushE y x Ey E)) := by
  rcases pushE_cases y x Ey E with he | ⟨ho, _, he⟩ <;> rw [he]
  · exact h
  · exact h.rootTo hos y (hy ho)

/-- AGORA-1159: the moves keep `NoSelfDep`, as `NoSelf` (`NoSelf.rootTo`). -/
theorem NoSelfDep.rootTo {Γ : Ctx} {x : Var} {E : Entry} (h : NoSelfDep (A2.setE Γ x E))
    (hos : E.mode.ownSlot = true) (y : Var)
    (hy : E.live = true → (E.ty ≠ .int ∨ E.mode = .rootb) → ∀ d ∈ E.held, d.kind.isName = false → d.kind ≠ .own → d.root ≠ y) :
    NoSelfDep (A2.setE Γ x (E.rootTo y x)) := by
  have hE : A2.setE Γ x E x = some E := by simp [A2.setE, upd]
  have hup : A2.setE Γ x (E.rootTo y x) = A2.setE (A2.setE Γ x E) x (E.rootTo y x) := by
    funext v; by_cases hvx : v = x <;> simp [A2.setE, upd, hvx]
  rw [hup]
  refine h.setE fun hl hn d hdd hnm ho => ?_
  rw [Entry.rootTo_vdeps hos] at hdd
  rcases rootTo_mem_cases hdd with ⟨hd', _⟩ | ⟨_, _, hy'⟩
  · exact h x E hE hl hn d hd' hnm ho
  · exact absurd rfl (hy hl hn ⟨y, d.kind⟩ (by simpa [Entry.vdeps, hos] using hy') hnm ho)

theorem NoSelfDep.bindE {Γ : Ctx} {x : Var} {E : Entry} (h : NoSelfDep (A2.setE Γ x E)) (r : Rhs)
    (hy : ∀ y, r.movesFrom = some y → E.live = true → (E.ty ≠ .int ∨ E.mode = .rootb) → ∀ d ∈ E.held,
      d.kind.isName = false → d.kind ≠ .own → d.root ≠ y) :
    NoSelfDep (A2.setE Γ x (r.bindE x E)) := by
  rcases r.bindE_cases x E with he | ⟨y, hmf, hmo, he⟩ <;> rw [he]
  · exact h
  · exact h.rootTo (by rw [hmo]; rfl) y (hy y hmf)

theorem NoSelfDep.bindEM {Γ : Ctx} {x : Var} {E : Entry} {M : Mode}
    (h : NoSelfDep (A2.setE Γ x { E with mode := M }))
    (hos : E.mode = .own → M.ownSlot = true) (r : Rhs)
    (hy : ∀ y, r.movesFrom = some y → E.live = true → (E.ty ≠ .int ∨ M = .rootb) →
      ∀ d ∈ E.held, d.kind.isName = false → d.kind ≠ .own → d.root ≠ y) :
    NoSelfDep (A2.setE Γ x { r.bindE x E with mode := M }) := by
  rcases r.bindE_casesM x E M with he | ⟨y, hmf, hmo, he⟩ <;> rw [he]
  · exact h
  · exact h.rootTo (hos hmo) y (hy y hmf)

theorem NoSelfDep.pushE {Γ : Ctx} {x : Var} {E : Entry} (h : NoSelfDep (A2.setE Γ x E))
    (hos : E.mode.ownSlot = true) (y : Var) (Ey : Entry)
    (hy : Ey.ty.owning = true → E.live = true → (E.ty ≠ .int ∨ E.mode = .rootb) →
      ∀ d ∈ E.held, d.kind.isName = false → d.kind ≠ .own → d.root ≠ y) :
    NoSelfDep (A2.setE Γ x (A2.pushE y x Ey E)) := by
  rcases pushE_cases y x Ey E with he | ⟨ho, _, he⟩ <;> rw [he]
  · exact h
  · exact h.rootTo hos y (hy ho)

/-- AGORA-1077: what a right-hand side moves out of `y` holds nothing
    rooted at `y` in memory (`NoSelf` at `y`). -/
theorem RhsT.noRootFrom {Γ Γ1 : Ctx} {F : List Var} {r : Rhs} {E : Entry} (hw : NoSelfDep Γ)
    (hr : RhsT Γ F r E Γ1) {y : Var} (hmf : r.movesFrom = some y) (hl : E.live = true)
    (hn : E.ty ≠ .int ∨ E.mode = .rootb) : ∀ d ∈ E.held, d.kind.isName = false → d.kind ≠ .own → d.root ≠ y := by
  intro d hd hnm ho
  have hv : ∀ {Ey : Entry}, Γ y = some Ey → Ey.live = true → (Ey.ty ≠ .int ∨ Ey.mode = .rootb) →
      d ∈ Ey.held → d.root ≠ y := fun {Ey} hy hly hny hdy =>
    hw y Ey hy hly hny d (List.mem_append_right _ hdy) hnm ho
  cases hr <;> simp only [Rhs.movesFrom, Option.some.injEq, reduceCtorEq] at hmf <;> subst hmf
  · rename_i Ey hy hly _ _ _ _ _; exact hv hy hly (by first | simpa using hn | exact Or.inl (by simpa using hn)) hd
  · -- AGORA-1187: the fold's owner is of the type `σ` unfolds to, a sum or
    -- a product
    rename_i Ey σ hy hly _ _ _ _ hmu _ hu _
    have hne : Ey.ty ≠ .int := by
      rw [← hu]; cases σ <;> simp [Ty.isMu] at hmu <;> simp [Ty.undtor]
    exact hv hy hly (Or.inl hne) hd
  · rename_i Ey hy hly _; exact hv hy hly (by first | simpa using hn | exact Or.inl (by simpa using hn)) hd
  · rename_i Ey hy hly _; exact hv hy hly (by first | simpa using hn | exact Or.inl (by simpa using hn)) hd
  · rename_i Ey _ _ _ hy hly _ _ _ _ hty _ _; exact hv hy hly (Or.inl (by rw [hty]; simp)) hd
  · rename_i Ey _ _ _ hy hly _ hty _; exact hv hy hly (Or.inl (by rw [hty]; simp)) hd
  all_goals
    rename_i Ey a b hy hly _ hty _ _ _ _
    have hne : Ey.ty ≠ .int := by rcases hty with h | ⟨_, h, _⟩ <;> rw [h] <;> simp
    exact hv hy hly (Or.inl hne) (compE_held_sub hd)

theorem NameWF.bindEM {Γ : Ctx} {x : Var} {E : Entry} {M : Mode} (h : NameWF (A2.setE Γ x { E with mode := M }))
    (r : Rhs) : NameWF (A2.setE Γ x { r.bindE x E with mode := M }) := by
  rcases r.bindE_casesM x E M with he | ⟨y, _, _, he⟩ <;> rw [he]
  · exact h
  · exact h.rootTo y

theorem FreshOK.bindEM {Γ : Ctx} {x : Var} {E : Entry} {M : Mode} (h : FreshOK (A2.setE Γ x { E with mode := M }))
    (r : Rhs) : FreshOK (A2.setE Γ x { r.bindE x E with mode := M }) := by
  rcases r.bindE_casesM x E M with he | ⟨y, _, _, he⟩ <;> rw [he]
  · exact h
  · exact h.rootTo y

/-- What the summary pair `(j, k)` means at this call.  An integer argument
    lends nothing.  (AGORA-374: a call speaks of what it lends in the four
    memory ways, as the callee sees its arguments: an index is forgotten,
    `Dep.coarse`.) -/
def argDeps (Γ : Ctx) (args : List Var) (jk : Nat × Kind) : List Dep :=
  if (argE Γ (args.getD jk.1 0)).ty = .int then []
  else (derive (args.getD jk.1 0) (argE Γ (args.getD jk.1 0)) jk.2).map Dep.coarse

/-- Every dependency of every kind on the given roots. -/
def allKinds (rs : List Var) : List Dep :=
  rs.flatMap (fun r => [⟨r, .self⟩, ⟨r, .inner⟩, ⟨r, .view⟩, ⟨r, .share⟩, ⟨r, .own⟩])


/-- What the arguments hold by name: the bindings the closures among them
    (or inside them) read or change each time they run.  An integer holds
    nothing. -/
def argNames (Γ : Ctx) (args : List Var) : List Dep :=
  args.flatMap (fun a => if (argE Γ a).ty = .int then [] else nameDeps (argE Γ a).vdeps)

/-- ... those a closure may change. -/
def mutNames (Γ : Ctx) (args : List Var) : List Dep :=
  (argNames Γ args).filter (fun d => d.kind.bound != .none)

/-- AGORA-1095: no argument holds a name that may replace its binding. A
    closure that replaces a binding it captures by name is called only where
    it is (`callc`): it is not handed to a call, so a callee never sees such
    a name (its symbolic names, `paramE`, are of bindings that are not
    replaced). -/
def NoRepl (Γ : Ctx) (args : List Var) : Prop := ∀ d ∈ mutNames Γ args, d.kind.bound ≠ .replace

theorem NoRepl.nil (Γ : Ctx) : NoRepl Γ [] := fun d hd => by simp [mutNames, argNames] at hd

/-- ... where no argument holds a name at all. -/
theorem NoRepl.of_noNames {Γ : Ctx} {args : List Var}
    (h : ∀ a ∈ args, ∀ d ∈ (argE Γ a).vdeps, d.kind.isName = false) : NoRepl Γ args := by
  intro d hd
  obtain ⟨hdn, _⟩ := List.mem_filter.mp hd
  simp only [argNames, List.mem_flatMap] at hdn
  obtain ⟨a, ha, hda⟩ := hdn
  split at hda
  · simp at hda
  · obtain ⟨hdv, hnm⟩ := List.mem_filter.mp hda
    rw [h a ha d hdv] at hnm; cases hnm

/-- What a list of dependencies holds but by a name that may change its
    binding: views, and names that only read. -/
def readers (H : List Dep) : List Dep := H.filter (fun d => d.kind.bound == .none)

theorem mem_readers {H : List Dep} {d : Dep} : d ∈ readers H ↔ d ∈ H ∧ d.kind.bound = .none := by
  simp [readers]

theorem readers_sub (H : List Dep) : readers H ⊆ H := fun _ hd => (mem_readers.mp hd).1

theorem readers_mono {H H' : List Dep} (h : H ⊆ H') : readers H ⊆ readers H' := fun _ hd =>
  mem_readers.mpr ⟨h (mem_readers.mp hd).1, (mem_readers.mp hd).2⟩

/-- AGORA-1095: a composed kind's bound is one of its parts'. -/
theorem comp_bound_cases (k k' : Kind) : (comp k k').bound = k.bound ∨ (comp k k').bound = k'.bound := by
  cases k <;> cases k' <;> simp [comp, Kind.bound]

theorem comp_bound_none {k k' : Kind} (h1 : k.bound = .none) (h2 : k'.bound = .none) :
    (comp k k').bound = .none := by
  cases k <;> cases k' <;> simp_all [comp, Kind.bound]

/-- Dropping a borrowed binding that changes nothing by name keeps what only
    reads among what only reads. -/
theorem reroot_readers {p : Var} {D H : List Dep} (hD : ∀ d ∈ D, d.kind.bound = .none) :
    reroot p D (readers H) ⊆ readers (reroot p D H) := by
  intro d hd
  unfold reroot at hd
  obtain ⟨d0, hd0, hdd⟩ := List.mem_flatMap.mp hd
  obtain ⟨hd0H, hb0⟩ := mem_readers.mp hd0
  refine mem_readers.mpr ⟨List.mem_flatMap.mpr ⟨d0, hd0H, hdd⟩, ?_⟩
  split at hdd
  · obtain ⟨d', hd', rfl⟩ := List.mem_map.mp hdd
    exact comp_bound_none (hD d' hd') hb0
  · simp only [List.mem_singleton] at hdd; rw [hdd]; exact hb0

/-- A package's own writer captures: what its code may change by name, and
    what it is handed as `inout` arguments of their own when it is called. -/
def capRootsW (cs : List (Var × PMode × Ty)) : List Var :=
  (cs.filter (fun c => c.2.1 != .inp)).map (·.1)

/-- The package's own change of a capture, by name. AGORA-1095: or any
    name that may replace its binding. Only a package's own capture is
    replaced by name (`CapsOK`: its environment holds no closure that
    replaces a binding), so the environment holds none of them; one its
    entry holds beside its own is of another closure the entry may stand
    for, which this package is not. -/
def ownWriter (cs : List (Var × PMode × Ty)) (d : Dep) : Bool :=
  d.kind.bound != .none && ((capRootsW cs).contains d.root || d.kind.bound == .replace)

/-- What a package's environment is valid through: everything the package
    holds but its own writer captures' names (those are its arguments of
    their own when it is called).  A closure the environment holds that may
    change some other binding by name stays: running the package changes it
    (A2-6a (I)).  Memory it reaches at one of its own captures stays too, as
    in (II) for `readers`: such a package ends when it runs. -/
def envDeps (cs : List (Var × PMode × Ty)) (H : List Dep) : List Dep :=
  H.filter (fun d => !ownWriter cs d)

theorem mem_envDeps {cs : List (Var × PMode × Ty)} {H : List Dep} {d : Dep} :
    d ∈ envDeps cs H ↔ d ∈ H ∧ ownWriter cs d = false := by
  simp [envDeps]

theorem envDeps_sub (cs : List (Var × PMode × Ty)) (H : List Dep) : envDeps cs H ⊆ H :=
  fun _ hd => (mem_envDeps.mp hd).1

theorem envDeps_mono {cs : List (Var × PMode × Ty)} {H H' : List Dep} (h : H ⊆ H') :
    envDeps cs H ⊆ envDeps cs H' := fun _ hd =>
  mem_envDeps.mpr ⟨h (mem_envDeps.mp hd).1, (mem_envDeps.mp hd).2⟩

theorem ownWriter_of_bound {cs : List (Var × PMode × Ty)} {d : Dep} (hb : d.kind.bound = .none) :
    ownWriter cs d = false := by simp [ownWriter, hb]

/-- What only reads is among what the environment is valid through. -/
theorem readers_sub_envDeps (cs : List (Var × PMode × Ty)) (H : List Dep) : readers H ⊆ envDeps cs H :=
  fun _ hd => mem_envDeps.mpr ⟨(mem_readers.mp hd).1, ownWriter_of_bound (mem_readers.mp hd).2⟩

theorem mem_envDeps_of_mem {cs : List (Var × PMode × Ty)} {H : List Dep} {d : Dep} (hd : d ∈ H)
    (hb : d.kind.bound = .none) : d ∈ envDeps cs H :=
  mem_envDeps.mpr ⟨hd, ownWriter_of_bound hb⟩

/-- Rerooting keeps what the environment is valid through: what the exiting
    parameter held by name is no change of one of the package's own
    captures, and the package reached the parameter not by name. -/
theorem reroot_envDeps {p : Var} {D H : List Dep} {cs : List (Var × PMode × Ty)}
    (hD : ∀ d ∈ D, ownWriter cs d = false) (hH : ∀ d ∈ H, d.root = p → d.kind.bound = .none) :
    reroot p D (envDeps cs H) ⊆ envDeps cs (reroot p D H) := by
  intro d hd
  unfold reroot at hd
  obtain ⟨d0, hd0, hdd⟩ := List.mem_flatMap.mp hd
  obtain ⟨hd0H, hb0⟩ := mem_envDeps.mp hd0
  refine mem_envDeps.mpr ⟨List.mem_flatMap.mpr ⟨d0, hd0H, hdd⟩, ?_⟩
  split at hdd
  · rename_i hp0
    obtain ⟨d', hd', rfl⟩ := List.mem_map.mp hdd
    have hb' := hD d' hd'
    have h0 := hH d0 hd0H hp0
    simp only [ownWriter, Bool.and_eq_false_iff, bne_eq_false_iff_eq] at hb' ⊢
    rcases hb' with hb' | hb'
    · left; exact comp_bound_none hb' h0
    · -- (a composed kind's bound is the name's, or none)
      rcases comp_bound_cases d'.kind d0.kind with hc | hc
      · right; rw [hc]; exact hb'
      · left; rw [hc]; exact h0
  · simp only [List.mem_singleton] at hdd; rw [hdd]; exact hb0

/-- The arguments hold no closure that may change a binding by name.  (Kept
    for the closure call's own arguments, A2-6a (I): nurlc's route rule.) -/
def NoWriters (Γ : Ctx) (args : List Var) : Prop :=
  ∀ a ∈ args, ((argE Γ a).ty ≠ .int ∨ (argE Γ a).mode = .rootb) →
    ∀ d ∈ (argE Γ a).vdeps, d.kind.bound = .none

theorem NoWriters.names {Γ : Ctx} {args : List Var} (h : NoWriters Γ args) :
    ∀ d ∈ argNames Γ args, d.kind.bound = .none := by
  intro d hd
  simp only [argNames, List.mem_flatMap] at hd
  obtain ⟨a, ha, hda⟩ := hd
  split at hda
  · simp at hda
  · rename_i hn; exact h a ha (Or.inl hn) d (List.mem_filter.mp hda).1

/-- AGORA-937 (3d): each dependency of a list, composed with every way of
    reaching inside it. -/
def compAll (D : List Dep) : List Dep :=
  D.flatMap fun d => [Kind.self, .inner, .view, .share, .own].map fun k => ⟨d.root, comp d.kind k⟩

theorem mem_compAll {D : List Dep} {d : Dep} :
    d ∈ compAll D ↔ ∃ d0 ∈ D, ∃ k, (k = .self ∨ k = .inner ∨ k = .view ∨ k = .share ∨ k = .own) ∧
      d = ⟨d0.root, comp d0.kind k⟩ := by
  unfold compAll
  simp only [List.mem_flatMap, List.mem_map, List.mem_cons, List.mem_nil_iff, or_false]
  constructor
  · rintro ⟨d0, hd0, k, hk, rfl⟩; exact ⟨d0, hd0, k, hk, rfl⟩
  · rintro ⟨d0, hd0, k, hk, rfl⟩; exact ⟨d0, hd0, k, hk, rfl⟩

theorem compAll_mono {A B : List Dep} (h : A ⊆ B) : compAll A ⊆ compAll B := fun _ hd => by
  obtain ⟨d0, hd0, k, hk, rfl⟩ := mem_compAll.mp hd
  exact mem_compAll.mpr ⟨d0, h hd0, k, hk, rfl⟩

/-- ... each on a root of the list. -/
theorem compAll_root {D : List Dep} {d : Dep} (hd : d ∈ compAll D) : ∃ d0 ∈ D, d0.root = d.root := by
  obtain ⟨d0, hd0, k, _, rfl⟩ := mem_compAll.mp hd; exact ⟨d0, hd0, rfl⟩

theorem roots_compAll {D : List Dep} {r : Var} (hr : r ∈ roots (compAll D)) : r ∈ roots D := by
  obtain ⟨d, hd, rfl⟩ := List.mem_map.mp hr
  obtain ⟨d0, hd0, he⟩ := compAll_root hd
  exact List.mem_map.mpr ⟨d0, hd0, he⟩

/-- What the arguments hold in memory, each of their own dependencies. -/
def argMem (Γ : Ctx) (args : List Var) : List Dep :=
  args.flatMap (fun a => if (argE Γ a).ty = .int then [] else coarseMem (argE Γ a).held)

theorem mem_argMem {Γ : Ctx} {args : List Var} {d : Dep} :
    d ∈ argMem Γ args ↔ ∃ a ∈ args, (argE Γ a).ty ≠ .int ∧ d ∈ coarseMem (argE Γ a).held := by
  unfold argMem; simp only [List.mem_flatMap]
  constructor
  · rintro ⟨a, ha, hd⟩; split at hd
    · cases hd
    · rename_i hn; exact ⟨a, ha, hn, hd⟩
  · rintro ⟨a, ha, hn, hd⟩; exact ⟨a, ha, by rw [ite_eq_right hn]; exact hd⟩

/-- ... in memory, composed: no name. -/
theorem compAll_argMem_notName {Γ : Ctx} {args : List Var} {d : Dep} (hd : d ∈ compAll (argMem Γ args)) :
    d.kind.isName = false := by
  obtain ⟨d0, hd0, k, hk, rfl⟩ := mem_compAll.mp hd
  obtain ⟨_, _, _, hm⟩ := mem_argMem.mp hd0
  have hn : d0.kind.isName = false := coarseMem_notName hm
  obtain ⟨r, a⟩ := d0
  simp only at hn ⊢
  rcases hk with rfl | rfl | rfl | rfl | rfl <;> cases a <;> simp_all [comp, Kind.isName]

/-- What the arguments hold: views, each of the arguments' own composed with
    every way a callee may come to depend on it (AGORA-937 3d: precise, as
    `recvDeps`; it was every kind of each root), and closures, by name. -/
def heldOfArgs (Γ : Ctx) (args : List Var) : List Dep :=
  compAll (argMem Γ args) ++ argNames Γ args

def resMode (fn : Fn) : Mode := if fn.resOwn then .own else .bor

/-- The roots what a package's environment depends on: the package (or what
    it borrows from), and what it holds. -/
def recvRoots (c : Var) (Ec : Entry) : List Var :=
  roots (memDeps (derive c Ec .self)) ++ roots (memDeps Ec.held)

/-- What a package's environment reaches: each dependency in memory of the
    package (or what it borrows from) and of what it holds, composed with
    every way of reaching inside it (AGORA-937 3d: precise, so a call's lift
    gives it back exactly, `comp_assoc`; it was every kind of each root). -/
def recvDeps (c : Var) (Ec : Entry) : List Dep :=
  (memDeps (derive c Ec .self) ++ memDeps Ec.held).flatMap fun d =>
    [Kind.self, .inner, .view, .share, .own].map fun k => ⟨d.root, comp d.kind k⟩

/-- What a call through a package returns: what its interface says, and, as
    the method may lend part of the receiver, anything the package reaches. -/
def recvRes (c : Var) (Ec : Entry) (E : Entry) : Entry :=
  { E with path := E.path ++ recvDeps c Ec,
           held := ownHeld E.mode.ownSlot E.ty (E.held ++ recvDeps c Ec), heldFresh := false }

theorem mem_recvDeps {c : Var} {Ec : Entry} {d : Dep} :
    d ∈ recvDeps c Ec ↔ ∃ d0 ∈ memDeps (derive c Ec .self) ++ memDeps Ec.held,
      ∃ k, (k = .self ∨ k = .inner ∨ k = .view ∨ k = .share ∨ k = .own) ∧ d = ⟨d0.root, comp d0.kind k⟩ := by
  unfold recvDeps
  simp only [List.mem_flatMap, List.mem_map, List.mem_cons, List.mem_nil_iff, or_false]
  constructor
  · rintro ⟨d0, hd0, k, hk, rfl⟩; exact ⟨d0, hd0, k, hk, rfl⟩
  · rintro ⟨d0, hd0, k, hk, rfl⟩; exact ⟨d0, hd0, k, hk, rfl⟩

/-- ... each on a root the package reaches, in memory. -/
theorem recvDeps_root {c : Var} {Ec : Entry} {d : Dep} (hd : d ∈ recvDeps c Ec) :
    d.root ∈ recvRoots c Ec ∧ d.kind.isName = false := by
  obtain ⟨d0, hd0, k, hk, rfl⟩ := mem_recvDeps.mp hd
  have hn : d0.kind.isName = false := by
    rcases List.mem_append.mp hd0 with h | h <;> simpa using (List.mem_filter.mp h).2
  refine ⟨?_, ?_⟩
  · unfold recvRoots
    rcases List.mem_append.mp hd0 with h | h
    · exact List.mem_append_left _ (List.mem_map.mpr ⟨d0, h, rfl⟩)
    · exact List.mem_append_right _ (List.mem_map.mpr ⟨d0, h, rfl⟩)
  · obtain ⟨r, a⟩ := d0
    simp only at hn ⊢
    rcases hk with rfl | rfl | rfl | rfl | rfl <;> cases a <;> simp_all [comp, Kind.isName]

/-- AGORA-1316 (stage 4c): a text: a view of numbers alone. No value with
    memory of its own that holds no view lies in what it reaches. -/
def Ty.isText : Ty → Bool
  | .slice .int => true
  | _ => false

/-- A closure is no text. -/
theorem Ty.isText_of_undtor_fn {t : Ty} {ms : List Nat} {q : Cross} (h : t.undtor = .fn ms q) : t.isText = false := by
  unfold Ty.isText; split
  · cases h
  · rfl

/-- AGORA-1316 (stage 4c): a function's result is a borrow of a value with
    memory that holds no view (a `Json`, a `Vec` of numbers). A number is none:
    it may be read out of a text. (An owned one needs no rule: it borrows
    nothing, and holds nothing, `ownHeld`.) -/
def Fn.resFree (fn : Fn) : Bool := !fn.resOwn && match fn.resTy with | .int => false | t => !t.holdsView

/-- Does the summary lend the result out of parameter `i`? -/
def Fn.lendsAt (fn : Fn) (i : Nat) : Bool := (fn.lends ++ fn.rholds).any fun jk => jk.1 == i

theorem Fn.lendsAt_of {fn : Fn} {jk : Nat × Kind} (h : jk ∈ fn.lends ++ fn.rholds) : fn.lendsAt jk.1 = true :=
  List.any_eq_true.mpr ⟨jk, h, by simp⟩

/-- Is parameter `i` a text (`Ty.isText`)? -/
def Fn.textAt (fn : Fn) (i : Nat) : Bool := (fn.params[i]?.map (·.2.isText)).getD false

/-- AGORA-1316 (stage 4c): the arguments whose memory a call's result may
    reach: every one, but for a borrowed result that holds no view
    (`Fn.resFree`), which is no part of what a text views, unless the summary
    lends it out of that very one. Which are texts is read off the signature
    (an argument is of its parameter's type), so no argument is looked up. -/
def resArgsAux (fn : Fn) : Nat → List (PMode × Ty) → List Var → List Var
  | _, _, [] => []
  | _, [], as => as
  | i, pt :: ps, a :: as => if pt.2.isText && !fn.lendsAt i then resArgsAux fn (i + 1) ps as
      else a :: resArgsAux fn (i + 1) ps as

def resArgs (fn : Fn) (args : List Var) : List Var :=
  if fn.resFree then resArgsAux fn 0 fn.params args else args

theorem resArgsAux_congr {fn fn' : Fn} (hl : fn'.lendsAt = fn.lendsAt) :
    ∀ (ps : List (PMode × Ty)) (as : List Var) (i : Nat), resArgsAux fn' i ps as = resArgsAux fn i ps as
  | _, [], _ => by simp only [resArgsAux]
  | [], _ :: _, _ => by simp only [resArgsAux]
  | _ :: ps, _ :: as, i => by simp only [resArgsAux]; rw [hl, resArgsAux_congr hl ps as (i + 1)]

theorem resArgsAux_map (fn : Fn) (ρ : Var → Var) :
    ∀ (ps : List (PMode × Ty)) (as : List Var) (i : Nat), resArgsAux fn i ps (as.map ρ) = (resArgsAux fn i ps as).map ρ
  | _, [], _ => by simp only [resArgsAux, List.map_nil]
  | [], _ :: _, _ => by simp only [resArgsAux, List.map_cons]
  | _ :: ps, _ :: as, i => by
    simp only [resArgsAux, List.map_cons]; rw [resArgsAux_map fn ρ ps as (i + 1)]; split <;> rfl

theorem resArgs_map (fn : Fn) (ρ : Var → Var) (as : List Var) : resArgs fn (as.map ρ) = (resArgs fn as).map ρ := by
  unfold resArgs; split
  · exact resArgsAux_map ..
  · rfl

theorem mem_resArgsAux {fn : Fn} {a : Var} : ∀ {ps : List (PMode × Ty)} {as : List Var} {i : Nat},
    a ∈ resArgsAux fn i ps as ↔
      ∃ j, as[j]? = some a ∧ ((ps[j]?.map (·.2.isText)).getD false && !fn.lendsAt (i + j)) = false
  | _, [], i => by simp [resArgsAux]
  | [], b :: as, i => by simp [resArgsAux, List.mem_iff_getElem?]
  | pt :: ps, b :: as, i => by
    have ih := mem_resArgsAux (fn := fn) (a := a) (ps := ps) (as := as) (i := i + 1)
    have hsh : ∀ j, i + 1 + j = i + (j + 1) := fun j => by omega
    unfold resArgsAux
    split
    · rename_i hb
      rw [ih]
      constructor
      · rintro ⟨j, h1, h2⟩
        exact ⟨j + 1, by simpa using h1, by rw [← hsh, List.getElem?_cons_succ]; exact h2⟩
      · rintro ⟨j, h1, h2⟩
        cases j with
        | zero => simp only [List.getElem?_cons_zero, Option.map_some, Option.getD_some, Nat.add_zero, hb] at h2; cases h2
        | succ j => exact ⟨j, by simpa using h1, by rw [hsh]; rw [List.getElem?_cons_succ] at h2; exact h2⟩
    · rename_i hb
      rw [List.mem_cons, ih]
      constructor
      · rintro (rfl | ⟨j, h1, h2⟩)
        · exact ⟨0, rfl, by simpa using hb⟩
        · exact ⟨j + 1, by simpa using h1, by rw [← hsh, List.getElem?_cons_succ]; exact h2⟩
      · rintro ⟨j, h1, h2⟩
        cases j with
        | zero => simp only [List.getElem?_cons_zero, Option.some.injEq] at h1; exact Or.inl h1.symm
        | succ j => exact Or.inr ⟨j, by simpa using h1, by rw [hsh]; rw [List.getElem?_cons_succ] at h2; exact h2⟩

theorem mem_resArgs_iff {fn : Fn} {args : List Var} {a : Var} : a ∈ resArgs fn args ↔
    ∃ j, args[j]? = some a ∧ (fn.textAt j && (fn.resFree && !fn.lendsAt j)) = false := by
  unfold resArgs Fn.textAt
  split
  · rename_i h; rw [mem_resArgsAux, h]; simp only [Nat.zero_add, Bool.true_and]
  · rename_i h
    rw [Bool.not_eq_true] at h
    simp only [h, Bool.false_and, Bool.and_false, and_true]
    exact List.mem_iff_getElem?

theorem resArgs_sub (fn : Fn) (args : List Var) : resArgs fn args ⊆ args := fun _ h => by
  obtain ⟨j, hj, _⟩ := mem_resArgs_iff.mp h; exact List.mem_of_getElem? hj

/-- What the arguments held that the result may reach: `heldOfArgs`, of the
    memory of `resArgs` (`heldOfRes_eq`). Where the rule leaves no argument out
    it is `heldOfArgs` itself, which the checker has evaluated for the call's
    `inout` arguments. -/
def heldOfRes (Γ : Ctx) (fn : Fn) (args : List Var) : List Dep :=
  if fn.resFree then compAll (argMem Γ (resArgsAux fn 0 fn.params args)) ++ argNames Γ args else heldOfArgs Γ args

theorem heldOfRes_eq (Γ : Ctx) (fn : Fn) (args : List Var) :
    heldOfRes Γ fn args = compAll (argMem Γ (resArgs fn args)) ++ argNames Γ args := by
  unfold heldOfRes resArgs heldOfArgs
  cases fn.resFree <;> rfl

theorem heldOfRes_sub {Γ : Ctx} {fn : Fn} {args : List Var} : heldOfRes Γ fn args ⊆ heldOfArgs Γ args := by
  intro d hd
  rw [heldOfRes_eq] at hd; unfold heldOfArgs
  rcases List.mem_append.mp hd with hd | hd
  · refine List.mem_append_left _ (compAll_mono (fun e he => ?_) hd)
    obtain ⟨a, ha, he⟩ := List.mem_flatMap.mp he
    exact List.mem_flatMap.mpr ⟨a, resArgs_sub _ _ ha, he⟩
  · exact List.mem_append_right _ hd

theorem heldOfRes_nil {Γ : Ctx} {fn : Fn} {args : List Var} (h : heldOfArgs Γ args = []) :
    heldOfRes Γ fn args = [] := List.eq_nil_of_subset_nil (h ▸ heldOfRes_sub)

/-- The call's result: it borrows what the summary says it borrows, and
    may hold whatever the arguments held that it may reach (`heldOfRes`). -/
def callRes (Γ : Ctx) (fn : Fn) (args : List Var) : Entry :=
  ⟨fn.resTy, resMode fn, true,
   fn.lends.flatMap (argDeps Γ args) ++ heldOfRes Γ fn args,
   ownHeld fn.resOwn fn.resTy (fn.rholds.flatMap (argDeps Γ args) ++ heldOfRes Γ fn args), false, false, false, false⟩

@[simp] theorem callRes_dtor (Γ : Ctx) (fn : Fn) (args : List Var) : (callRes Γ fn args).dtor = false := rfl
@[simp] theorem recvRes_dtor (c : Var) (Ec E : Entry) : (recvRes c Ec E).dtor = E.dtor := rfl
@[simp] theorem callRes_dbind (Γ : Ctx) (fn : Fn) (args : List Var) : (callRes Γ fn args).dbind = false := rfl
@[simp] theorem recvRes_dbind (c : Var) (Ec E : Entry) : (recvRes c Ec E).dbind = E.dbind := rfl

/-- What `inout` parameter `i` holds views of after the call. -/
def outHeld (Γ : Ctx) (fn : Fn) (args : List Var) (i : Nat) : List Dep :=
  (fn.outHolds.filter (fun o => o.1 == i)).flatMap (fun o => argDeps Γ args (o.2.1, o.2.2))

/-- AGORA-1316 (stage 4a): the binding whose tree a `thru` argument hands
    the callee: the argument itself, or, for a borrow of the whole of a
    binding (`⟨r, .self⟩` its only dependency in memory), that binding. -/
def argRootOf (Γ : Ctx) (a : Var) : Var :=
  if (argE Γ a).mode = .bor then
    match memDeps (argE Γ a).path with
    | [d] => d.root
    | _ => a
  else a

/-- ... and the way the borrow reaches it (`.self` for the whole of it, stage
    4a; `.inner` for a part lent out of it, stage 4b). -/
def argKindOf (Γ : Ctx) (a : Var) : Kind :=
  if (argE Γ a).mode = .bor then
    match memDeps (argE Γ a).path with
    | [d] => d.kind
    | _ => .self
  else .self

theorem argKindOf_of_ne {Γ : Ctx} {a : Var} (h : (argE Γ a).mode ≠ .bor) : argKindOf Γ a = .self := by
  unfold argKindOf; rw [ite_eq_right h]

/-- AGORA-1316 stage 4b: an argument at a `thru` parameter that the callee's
    changes may end, where the call places the body: a part-lend, or a
    `thru` parameter handed on (its root a `thru` region, which may stand for
    a part). -/
def argPart (Γ : Ctx) (a : Var) : Prop :=
  argKindOf Γ a ≠ .self ∨
    ((argE Γ (argRootOf Γ a)).mode = .region ∧ (argE Γ (argRootOf Γ a)).ty ≠ .int)

instance (Γ : Ctx) (a : Var) : Decidable (argPart Γ a) := by unfold argPart; infer_instance

/-- ... it is bound. -/
theorem argPart_some {Γ : Ctx} {a : Var} (h : argPart Γ a) : ∃ E, Γ a = some E := by
  cases ha : Γ a with
  | some E => exact ⟨E, rfl⟩
  | none =>
    exfalso
    have he : argE Γ a = intE := by unfold argE; rw [ha]; rfl
    have hk : argKindOf Γ a = .self := by unfold argKindOf; rw [he]; simp [intE, memDeps]
    have hr : argRootOf Γ a = a := by unfold argRootOf; rw [he]; simp [intE, memDeps]
    rcases h with h | ⟨hm, _⟩
    · exact h hk
    · rw [hr, he] at hm; cases hm

/-- An argument reached otherwise than whole is a borrow. -/
theorem argKindOf_bor {Γ : Ctx} {a : Var} (h : argKindOf Γ a ≠ .self) : (argE Γ a).mode = .bor :=
  Classical.byContradiction fun hb => h (argKindOf_of_ne hb)

theorem argKindOf_congr {Γ Γ' : Ctx} {a : Var} (h : argE Γ a = argE Γ' a) : argKindOf Γ a = argKindOf Γ' a := by
  unfold argKindOf; rw [h]

/-- An argument that is no borrow is its own root. -/
theorem argRootOf_of_ne {Γ : Ctx} {a : Var} (h : (argE Γ a).mode ≠ .bor) : argRootOf Γ a = a := by
  unfold argRootOf; rw [ite_eq_right h]

/-- ... it owns no slot: a borrow, or a region. -/
theorem argPart_mode {Γ : Ctx} {a : Var} (h : argPart Γ a) :
    (argE Γ a).mode = .bor ∨ (argE Γ a).mode = .region := by
  by_cases hb : (argE Γ a).mode = .bor
  · exact Or.inl hb
  · rcases h with h | ⟨hm, _⟩
    · exact absurd (argKindOf_of_ne hb) h
    · rw [argRootOf_of_ne hb] at hm; exact Or.inr hm

theorem argPart_ownSlot {Γ : Ctx} {a : Var} (h : argPart Γ a) : (argE Γ a).mode.ownSlot = false := by
  rcases argPart_mode h with hm | hm <;> rw [hm] <;> rfl

theorem argPart_not_rootb {Γ : Ctx} {a : Var} (h : argPart Γ a) : (argE Γ a).mode ≠ .rootb := by
  rcases argPart_mode h with hm | hm <;> rw [hm] <;> simp

theorem argPart_not_fixed {Γ : Ctx} {a : Var} (h : argPart Γ a) : ¬ (argE Γ a).fixed := by
  rcases argPart_mode h with hm | hm <;> simp [Entry.fixed, hm]

/-- The root depends on the context only through the argument's entry. -/
theorem argRootOf_congr {Γ Γ' : Ctx} {a : Var} (h : argE Γ a = argE Γ' a) : argRootOf Γ a = argRootOf Γ' a := by
  unfold argRootOf; rw [h]

/-- A borrow reaching one binding, in one way, has it as its root. -/
theorem argRootOf_eq_of {Γ : Ctx} {a r : Var} {k : Kind} (hb : (argE Γ a).mode = .bor)
    (hm : memDeps (argE Γ a).path = [⟨r, k⟩]) : argRootOf Γ a = r := by
  unfold argRootOf; rw [ite_eq_left hb, hm]

theorem argKindOf_eq_of {Γ : Ctx} {a r : Var} {k : Kind} (hb : (argE Γ a).mode = .bor)
    (hm : memDeps (argE Γ a).path = [⟨r, k⟩]) : argKindOf Γ a = k := by
  unfold argKindOf; rw [ite_eq_left hb, hm]

/-- A borrow's root is its one dependency in memory, reached its way, or
    the argument is its own root. -/
theorem argRootOf_cases (Γ : Ctx) (a : Var) :
    (argRootOf Γ a = a ∧ argKindOf Γ a = .self) ∨
      ((argE Γ a).mode = .bor ∧ memDeps (argE Γ a).path = [⟨argRootOf Γ a, argKindOf Γ a⟩]) := by
  unfold argRootOf argKindOf
  by_cases hb : (argE Γ a).mode = .bor
  · rw [ite_eq_left hb, ite_eq_left hb]
    split
    · rename_i d h; exact Or.inr ⟨hb, by rw [h]⟩
    · exact Or.inl ⟨rfl, rfl⟩
  · rw [ite_eq_right hb, ite_eq_right hb]; exact Or.inl ⟨rfl, rfl⟩

/-- AGORA-1316 (stage 4): the effect a change through a borrow has at a
    root: at a `thru` parameter's region (a region of an owning type), every
    dependency on it ends, as the caller's change at the argument's roots,
    seeing kinds coarse, will end them; elsewhere its effect there. -/
def thruEff (Γ : Ctx) (r : Var) (e : Eff) : Eff :=
  if (argE Γ r).mode = .region ∧ (argE Γ r).ty ≠ .int then .replace else e

theorem argE_noRegion {Γ : Ctx} (hnr : ∀ v E, Γ v = some E → E.mode ≠ .region) {r : Var} :
    ¬ ((argE Γ r).mode = .region ∧ (argE Γ r).ty ≠ .int) := fun ⟨hm, _⟩ => by
  unfold argE at hm
  cases h : Γ r with
  | none => rw [h] at hm; cases hm
  | some E => rw [h] at hm; exact hnr r E h hm

theorem thruEff_cases (Γ : Ctx) (r : Var) (e : Eff) :
    thruEff Γ r e = e ∨ (thruEff Γ r e = .replace ∧ (argE Γ r).mode = .region ∧ (argE Γ r).ty ≠ .int) := by
  unfold thruEff
  by_cases h : (argE Γ r).mode = .region ∧ (argE Γ r).ty ≠ .int
  · exact Or.inr ⟨by rw [ite_eq_left h], h⟩
  · exact Or.inl (by rw [ite_eq_right h])

theorem thruEff_of {Γ : Ctx} {r : Var} {e : Eff} (h : ¬ ((argE Γ r).mode = .region ∧ (argE Γ r).ty ≠ .int)) :
    thruEff Γ r e = e := by
  unfold thruEff; rw [ite_eq_right h]

/-- The context after the call, parameter by parameter (from index `i`):
    a `sink` argument is moved, an `inout` argument is changed as the
    summary allows, and holds what the callee stored into it; a part lent
    out of a root, at a `thru` parameter, ends (stage 4b). -/
def callPostAux (Γ0 : Ctx) (fn : Fn) (args : List Var) :
    List (PMode × Ty) → List Var → Nat → Ctx → Ctx
  | (.sink, _) :: ps, a :: as, i, Γ =>
      callPostAux Γ0 fn args ps as (i + 1)
        (setE (kill .replace false a Γ) a { argE Γ0 a with live := false, dtor := false })
  | (.inout b, t) :: ps, a :: as, i, Γ =>
      callPostAux Γ0 fn args ps as (i + 1)
        (setE (kill b t.elem.holdsView a Γ) a
          { argE Γ0 a with heldFresh := (if t.holdsView then false else (argE Γ0 a).heldFresh), held := if t.holdsView then
              (argE Γ0 a).held ++ outHeld Γ0 fn args i ++ heldOfArgs Γ0 args else (argE Γ0 a).held })
  -- (AGORA-1316 stage 4b: at a part parameter, what the callee's change at
  -- the argument's root ends where the call places the body ends: the
  -- argument, when it is a part-lend or a `thru` parameter handed on;
  -- nothing else live, `ThruArgsOK`)
  | (.inp, _) :: ps, a :: as, i, Γ =>
      callPostAux Γ0 fn args ps as (i + 1)
        (if fn.thruOn.contains i ∧ fn.thruPart.contains i then
            kill (thruEff Γ0 (argRootOf Γ0 a) .drop) false (argRootOf Γ0 a) Γ
          else Γ)
  | _, _, _, Γ => Γ

/-- Running the closures handed to a call ends what their changes end (a
    binding changed by name holds no views). -/
def killNames (ds : List Dep) (Γ : Ctx) : Ctx :=
  ds.foldr (fun d Γ => kill d.kind.bound false d.root Γ) Γ

theorem ReachLe.killNames (ds : List Dep) (Γ : Ctx) : ReachLe (A2.killNames ds Γ) Γ := by
  induction ds with
  | nil => exact ReachLe.refl Γ
  | cons d ds ih => exact (ReachLe.kill _ _ _ _).trans ih

def callPost (Γ : Ctx) (fn : Fn) (args : List Var) : Ctx :=
  killNames (mutNames Γ args) (callPostAux Γ fn args fn.params args 0 Γ)

/-- AGORA-937 (3d, route U): a lent `Vec`'s view of memory it holds (not
    of what it borrows from): its node lands through its path
    (`bor_lands_vec`), so this one may be anchored by an unfrozen root that
    is changed only strictly inside its elements. -/
def HeldAnch (E : Entry) (d : Dep) : Prop :=
  d ∉ E.path ∧ d ∈ E.held ∧ (∃ t, E.ty = .vec t) ∧ (d.kind = .view ∨ d.kind = .self)

/-- A binding a closure handed to a call may change is changed by the call:
    it allows the change, is a `Vec` whose elements hold no views, is not
    lent out, not passed beside the closure but as an `inout` argument of
    that very bound (the callee's code is checked against the change), and
    reached from no argument but by a closure that may change it the same
    way (§2.11: not a view, a borrow, nor a closure that reads it; the
    callee tells no two of them apart). -/
def NamesFree (Γ : Ctx) (F : List Var) (ps : List (PMode × Ty)) (args : List Var) : Prop :=
  ∀ d ∈ mutNames Γ args, canDo (argE Γ d.root).mode d.kind.bound ∧
    (∃ s, (argE Γ d.root).ty = .vec s ∧ s.holdsView = false) ∧ d.root ∉ F ∧
    (d.root ∉ args ∨ ∃ (i : Nat) (t : Ty), args[i]? = some d.root ∧
      ps[i]? = some (PMode.inout d.kind.bound, t)) ∧
    (∀ a ∈ args, ((argE Γ a).ty ≠ .int ∨ (argE Γ a).mode = .rootb) →
      ∀ d' ∈ (argE Γ a).vdeps, d'.root = d.root → d'.kind.bound = d.kind.bound) ∧
    -- AGORA-937 (B3): ... and the change by name ends no borrowed
    -- parameter's held view (`HeldAnch`, as `HeldSpared` reads it). Where
    -- every anchor is in `F` this follows from `d.root ∉ F`; a held anchor
    -- outside `F` (route U) is the case it is asked for, as `CallThruOK`'s
    -- `w ∉ roots (mutNames Γ args)`.
    (∀ p Ep, Γ p = some Ep → Ep.mode = .rootb → ∀ d' ∈ Ep.vdeps, d'.root = d.root → HeldAnch Ep d' →
      d.kind.bound.kills false d'.kind = false) ∧
    -- AGORA-1095: a name that may replace its binding (a closure that
    -- replaces a capture, called where it is) asks what a replace asks: no
    -- borrowed parameter changes the binding by name
    (d.kind.bound = .replace → NoPin Γ d.root)

def PMode.moves : PMode → Bool
  | .inp => false
  | _ => true

def paramOK : PMode → Ty → Entry → Prop
  | .inp, t, E => E.ty = t
  | .sink, t, E => E.ty = t ∧ E.mode = .own ∧ t.owning = true
  | .inout b, t, E => E.ty = t ∧ canDo E.mode b ∧ t.owning = true

/-- A2-drop.2: what a call moves (a `sink` argument), changes (an `inout`
    one, by its bound) and kills by name (`killNames`) ends no view a
    binding that may run a destructor holds: `DtorSafe` for each of
    `callPost`'s kills. -/
def CallDtorSafe (Γ : Ctx) (ps : List (PMode × Ty)) (args : List Var) : Prop :=
  (∀ i (h : i < ps.length),
    (ps[i].1 = .sink → DtorSafe Γ .replace false (args.getD i 0)) ∧
    (∀ b, ps[i].1 = .inout b → DtorSafe Γ b ps[i].2.elem.holdsView (args.getD i 0))) ∧
  (∀ d ∈ mutNames Γ args, DtorSafe Γ d.kind.bound false d.root) ∧
  -- a binding `letd` made is not handed over `inout`: the call's renaming
  -- gives an argument the callee's parameter entry back, which is no such
  -- binding (A2-drop.2; a gap of the claim, nurlc allows it)
  (∀ i (h : i < ps.length) b, ps[i].1 = .inout b → ∀ Ea, Γ (args.getD i 0) = some Ea →
    Ea.dbind = false)

/-- With no binding that runs a destructor, every call is safe. -/
theorem CallDtorSafe.of_none {Γ : Ctx} (h : ∀ v E, Γ v = some E → E.dtor = false ∧ E.dbind = false)
    (ps : List (PMode × Ty)) (args : List Var) : CallDtorSafe Γ ps args :=
  ⟨fun _ _ => ⟨fun _ => DtorSafe.of_none (fun v E hE => (h v E hE).1) _ _ _,
      fun _ _ => DtorSafe.of_none (fun v E hE => (h v E hE).1) _ _ _⟩,
    fun _ _ => DtorSafe.of_none (fun v E hE => (h v E hE).1) _ _ _,
    fun _ _ _ _ Ea hEa => (h _ Ea hEa).2⟩

/-- A call that only borrows, and kills nothing by name, is safe. -/
theorem CallDtorSafe.of_inp {Γ : Ctx} {ps : List (PMode × Ty)} {args : List Var}
    (hp : ∀ q ∈ ps, q.1 = .inp) (hn : mutNames Γ args = []) : CallDtorSafe Γ ps args := by
  refine ⟨fun i hi => ⟨fun hs => ?_, fun b hb => ?_⟩, fun d hd => ?_, fun i hi b hb => ?_⟩
  · have := hp _ (List.getElem_mem hi); rw [hs] at this; cases this
  · have := hp _ (List.getElem_mem hi); rw [hb] at this; cases this
  · rw [hn] at hd; cases hd
  · have := hp _ (List.getElem_mem hi); rw [hb] at this; cases this

/-- The roots of what the arguments hold views of. -/
def callR (Γ : Ctx) (args : List Var) : List Var :=
  args.flatMap (fun a => if (argE Γ a).ty = .int then [] else roots (memDeps (argE Γ a).held))

theorem mem_callR {Γ : Ctx} {args : List Var} {r : Var} :
    r ∈ callR Γ args ↔ ∃ a ∈ args, (argE Γ a).ty ≠ .int ∧ r ∈ roots (memDeps (argE Γ a).held) := by
  unfold callR
  simp only [List.mem_flatMap]
  constructor
  · rintro ⟨a, ha, hr⟩; split at hr
    · simp at hr
    · exact ⟨a, ha, by assumption, hr⟩
  · rintro ⟨a, ha, hn, hr⟩; exact ⟨a, ha, by rw [ite_eq_right hn]; exact hr⟩

/-! ### Changes of elements through a borrow (Agora #295) -/

/-- What a change of elements through a borrow does to a root it reaches,
    by the kind of the borrow's dependency on it: a push through a copy of
    the root's own handle (`.self`), the root of the borrow's own type
    (`sameTy`), is the root's own push (the borrowed `Vec` is the root's
    whole tree): `.realloc`. Anything else (a truncation, an element set)
    may change the elements of any node of the root's tree, `.drop`, except
    when the root is a `Vec` (`rvec`) and the borrow reaches it `.inner`:
    the change is then strictly inside the root's elements, and the root's
    own buffer keeps its address and length, `.dropIn` (`Edit.inEff`;
    AGORA-937). A struct's field is lent `.inner` too (`projDeps`) but lies
    at the struct's top, so a root of any other type gets `.drop`. -/
def Edit.inEff (k : Kind) (rvec : Bool) : Eff :=
  if k = .inner ∧ rvec = true then .dropIn else
  -- AGORA-1037: through a borrow inside element `i` of a `Vec` root, the
  -- change is strictly inside element `i`
  match k, rvec with
  | .innerAt i, true => .dropInAt i
  -- AGORA-2256: through a borrow inside the field at path `p`, inside it
  | .fld p, _ => .dropFld [p]
  | _, _ => .drop

def Edit.effAt : Edit → Kind → Bool → Bool → Eff
  | .push _, k, sameTy, rvec => if k = .self ∧ sameTy = true then .realloc else Edit.inEff k rvec
  | .trunc _, k, _, rvec => Edit.inEff k rvec
  | .set _ _, k, _, rvec => Edit.inEff k rvec

/-- The binding whose value a change of elements stores: what `push` and
    `set` are handed. -/
def Edit.stored : Edit → Option Var
  | .push y => some y
  | .trunc _ => none
  | .set _ y => some y

theorem Edit.inEff_cases (k : Kind) (rv : Bool) :
    Edit.inEff k rv = .drop ∨ (Edit.inEff k rv = .dropIn ∧ k = .inner ∧ rv = true) ∨
      (∃ i, Edit.inEff k rv = .dropInAt i ∧ k = .innerAt i ∧ rv = true) ∨
      (∃ p, Edit.inEff k rv = .dropFld [p] ∧ k = .fld p) := by
  unfold Edit.inEff; split
  · rename_i h; exact Or.inr (Or.inl ⟨rfl, h⟩)
  · cases k <;> cases rv <;> simp

theorem Edit.effAt_cases (op : Edit) (k : Kind) (s rv : Bool) :
    op.effAt k s rv = .realloc ∨ op.effAt k s rv = .drop ∨
      (op.effAt k s rv = .dropIn ∧ k = .inner ∧ rv = true) ∨
      (∃ i, op.effAt k s rv = .dropInAt i ∧ k = .innerAt i ∧ rv = true) ∨
      (∃ p, op.effAt k s rv = .dropFld [p] ∧ k = .fld p) := by
  cases op with
  | push =>
    simp only [Edit.effAt]; split
    · exact Or.inl rfl
    · exact Or.inr (Edit.inEff_cases k rv)
  | trunc => exact Or.inr (Edit.inEff_cases k rv)
  | set => exact Or.inr (Edit.inEff_cases k rv)

theorem Edit.effAt_ne_replace (op : Edit) (k : Kind) (s rv : Bool) : op.effAt k s rv ≠ .replace := by
  rcases Edit.effAt_cases op k s rv with h | h | ⟨h, _⟩ | ⟨_, h, _⟩ | ⟨_, h, _⟩ <;> rw [h] <;> simp

theorem Edit.effAt_ne_none (op : Edit) (k : Kind) (s rv : Bool) : op.effAt k s rv ≠ .none := by
  rcases Edit.effAt_cases op k s rv with h | h | ⟨h, _⟩ | ⟨_, h, _⟩ | ⟨_, h, _⟩ <;> rw [h] <;> simp

theorem canDo_of_le {m : Mode} {e e' : Eff} (h : canDo m e') (hle : e.le e') : canDo m e := by
  rcases h with h | ⟨b, h, hb⟩
  · exact Or.inl h
  · exact Or.inr ⟨b, h, Eff.le_trans hle hb⟩

/-- AGORA-1316: where a change is no change inside one element that spares
    the others, it is the same at the dependency taken coarse. -/
theorem Edit.effAt_coarse {op : Edit} {k : Kind} {s rv : Bool} (h : (op.effAt k s rv).isAt = false) :
    op.effAt k.coarse s rv = op.effAt k s rv := by
  cases k with
  | innerAt i =>
    cases op <;> cases rv <;> simp_all [Edit.effAt, Edit.inEff, Kind.coarse, Eff.isAt]
  | fld p => cases op <;> simp_all [Edit.effAt, Edit.inEff, Eff.isAt]
  | _ => rfl

/-- ... and what it ends at a dependency taken coarse, it ends at the
    dependency. -/
theorem Eff.kills_coarse {e : Eff} {hv : Bool} {k : Kind} (he : e.isAt = false)
    (h : e.kills hv k.coarse = true) : e.kills hv k = true := by
  cases k <;> cases e <;> simp_all [Eff.kills, Kind.coarse, Eff.isAt]

/-- What a change up to `.drop` ends, a `.drop` ends. -/
theorem Eff.kills_drop {e : Eff} {hv : Bool} {k : Kind} (he : e.le .drop) (h : e.kills hv k = true) :
    Eff.drop.kills hv k = true := by
  cases e <;> cases k <;> simp_all [Eff.kills, Eff.le, Eff.leb]

/-- A kill hits what a narrower one hits. -/
theorem hits_monoE {e e' : Eff} {hv : Bool} {x : Var} {E : Entry} (hk : ∀ k, e.kills hv k = true → e'.kills hv k = true)
    (h : hits e hv x E = true) : hits e' hv x E = true := by
  unfold hits at h ⊢
  simp only [Bool.and_eq_true, List.any_eq_true, beq_iff_eq] at h ⊢
  obtain ⟨hg, d, hd, hr, hke⟩ := h
  exact ⟨hg, d, hd, hr, hk _ hke⟩

/-- `.replace` ends every kind. -/
theorem Eff.kills_replace (hv : Bool) (k : Kind) : Eff.replace.kills hv k = true := by
  cases k <;> rfl

/-- What a `.drop` hits not, a change up to `.drop` hits not. -/
theorem hits_of_drop {e : Eff} {hv : Bool} {x : Var} {E : Entry} (he : e.le .drop)
    (h : hits .drop hv x E = false) : hits e hv x E = false := by
  unfold hits at h ⊢
  simp only [Bool.and_eq_false_iff, List.any_eq_false, Bool.and_eq_true, beq_iff_eq, not_and] at h ⊢
  rcases h with h | h
  · exact Or.inl h
  · exact Or.inr fun d hd hr hk => h d hd hr (Eff.kills_drop he hk)

theorem Edit.effAt_le_drop (op : Edit) (k : Kind) (s rv : Bool) : (op.effAt k s rv).le .drop := by
  rcases Edit.effAt_cases op k s rv with h | h | ⟨h, _⟩ | ⟨_, h, _⟩ | ⟨_, h, _⟩ <;> rw [h] <;> simp [Eff.le, Eff.leb]

/-- What a change does to a root does not depend on what it is handed. -/
@[simp] theorem Edit.effAt_rename (ρ : Var → Var) (op : Edit) (k : Kind) (s rv : Bool) :
    (op.rename ρ).effAt k s rv = op.effAt k s rv := by
  cases op <;> rfl

/-- `.realloc` is a push through a copy of a same-typed root's handle. -/
theorem Edit.effAt_realloc {op : Edit} {k : Kind} {s rv : Bool} (h : op.effAt k s rv = .realloc) :
    (∃ y, op = .push y) ∧ k = .self ∧ s = true := by
  cases op with
  | push y =>
    simp only [Edit.effAt] at h
    split at h
    · rename_i hk; exact ⟨⟨y, rfl⟩, hk.1, hk.2⟩
    · rcases Edit.inEff_cases k rv with h' | ⟨h', _⟩ | ⟨_, h', _⟩ | ⟨_, h', _⟩ <;> rw [h'] at h <;> cases h
  | trunc _ => rcases Edit.inEff_cases k rv with h' | ⟨h', _⟩ | ⟨_, h', _⟩ | ⟨_, h', _⟩ <;> simp [Edit.effAt, h'] at h
  | set _ _ => rcases Edit.inEff_cases k rv with h' | ⟨h', _⟩ | ⟨_, h', _⟩ | ⟨_, h', _⟩ <;> simp [Edit.effAt, h'] at h

/-- Only a push reallocates. -/
theorem Edit.effAt_ne_realloc {op : Edit} (h : ∀ y, op ≠ .push y) (k : Kind) (s rv : Bool) :
    op.effAt k s rv ≠ .realloc := fun he => by
  obtain ⟨⟨y, rfl⟩, _⟩ := Edit.effAt_realloc he
  exact h y rfl

/-- Not a `.realloc`: a `.drop`, a `.dropIn` through an `.inner` borrow
    of a `Vec` root, or (AGORA-1037) a `.dropInAt i` through an `.innerAt i`
    one. -/
theorem Edit.effAt_not_realloc {op : Edit} {k : Kind} {s rv : Bool} (h : op.effAt k s rv ≠ .realloc) :
    op.effAt k s rv = .drop ∨ (op.effAt k s rv = .dropIn ∧ k = .inner ∧ rv = true) ∨
      (∃ i, op.effAt k s rv = .dropInAt i ∧ k = .innerAt i ∧ rv = true) ∨
      (∃ p, op.effAt k s rv = .dropFld [p] ∧ k = .fld p) := by
  rcases Edit.effAt_cases op k s rv with h' | h' | h' | h' | h'
  · exact absurd h' h
  · exact Or.inl h'
  · exact Or.inr (Or.inl h')
  · exact Or.inr (Or.inr (Or.inl h'))
  · exact Or.inr (Or.inr (Or.inr h'))

/-- A renamed change stores what it stored, renamed. -/
@[simp] theorem Edit.drops_rename (ρ : Var → Var) (op : Edit) : (op.rename ρ).drops = op.drops := by
  cases op <;> rfl

@[simp] theorem Edit.stored_rename (ρ : Var → Var) (op : Edit) :
    (op.rename ρ).stored = op.stored.map ρ := by
  cases op <;> rfl

/-- AGORA-2105: is the change a number written over a number, an element set
    of a `Vec` of numbers? It moves no buffer, releases nothing and stores
    no handle, no view and no name, and the invariant speaks of no number
    (`MInv.sim`): it ends nothing. -/
def Edit.numSet : Edit → Ty → Bool
  | .set _ _, .vec .int => true
  | _, _ => false

@[simp] theorem Edit.numSet_push {y : Var} {tx : Ty} : (Edit.push y).numSet tx = false := rfl
@[simp] theorem Edit.numSet_trunc {i : Expr} {tx : Ty} : (Edit.trunc i).numSet tx = false := rfl
@[simp] theorem Edit.numSet_rename (ρ : Var → Var) (op : Edit) (tx : Ty) :
    (op.rename ρ).numSet tx = op.numSet tx := by
  cases op <;> cases tx <;> try rfl
  rename_i u; cases u <;> rfl

theorem Edit.numSet_ty {op : Edit} {tx : Ty} (h : op.numSet tx = true) : tx = .vec .int := by
  unfold Edit.numSet at h; split at h
  · rfl
  · cases h

/-- The per-root effects of a change through a borrow whose path is `P`, of
    type `tx`: each memory root of `P`, with `Edit.effAt` of its kind, as a
    dependency by name of that bound (the `.int` is only a tag). `killNames`
    reads a dependency `⟨r, .name e _⟩` as `kill e false r`: the effect `e`
    on `r`, whose changed node's elements hold no views. So the kills of a
    change through a borrow are `killNames`, and its lemmas apply. A number
    written over a number (`Edit.numSet`, AGORA-2105) ends nothing. -/
def thruDeps (op : Edit) (Γ : Ctx) (tx : Ty) (P : List Dep) : List Dep :=
  if op.numSet tx then [] else
  (memDeps P).map fun d => ⟨d.root, .name (thruEff Γ d.root (op.effAt d.kind (decide ((argE Γ d.root).ty = tx)) (argE Γ d.root).rvec)) .int⟩

/-- What a change through a borrow (of type `tx`, path `P`) ends: on each
    memory root, what its effect there ends. -/
def killThru (op : Edit) (tx : Ty) (P : List Dep) (Γ : Ctx) : Ctx :=
  killNames (thruDeps op Γ tx P) Γ

theorem thruDeps_numSet {op : Edit} {Γ : Ctx} {tx : Ty} {P : List Dep} (h : op.numSet tx = true) :
    thruDeps op Γ tx P = [] := by simp [thruDeps, h]

theorem killThru_numSet {op : Edit} {Γ : Ctx} {tx : Ty} {P : List Dep} (h : op.numSet tx = true) :
    killThru op tx P Γ = Γ := by simp [killThru, thruDeps_numSet h, killNames]

/-- A binding set to the entry it has. -/
theorem setE_same {Γ : Ctx} {x : Var} {E : Entry} (h : Γ x = some E) : setE Γ x E = Γ := by
  funext v
  by_cases hv : v = x
  · subst hv; simp [setE, upd, h]
  · simp [setE, upd, hv]

theorem mem_thruDeps {op : Edit} {Γ : Ctx} {tx : Ty} {P : List Dep} {d : Dep} (h : d ∈ thruDeps op Γ tx P) :
    ∃ d0 ∈ memDeps P, d = ⟨d0.root,
      .name (thruEff Γ d0.root (op.effAt d0.kind (decide ((argE Γ d0.root).ty = tx)) (argE Γ d0.root).rvec)) .int⟩ := by
  unfold thruDeps at h
  split at h
  · cases h
  obtain ⟨d0, hd0, rfl⟩ := List.mem_map.mp h
  exact ⟨d0, hd0, rfl⟩

theorem mem_thruDeps_iff {op : Edit} {Γ : Ctx} {tx : Ty} {P : List Dep} {d : Dep} (h : op.numSet tx = false) :
    d ∈ thruDeps op Γ tx P ↔ ∃ d0 ∈ memDeps P, d = ⟨d0.root,
      .name (thruEff Γ d0.root (op.effAt d0.kind (decide ((argE Γ d0.root).ty = tx)) (argE Γ d0.root).rvec)) .int⟩ := by
  simp only [thruDeps, h, Bool.false_eq_true, ite_false, List.mem_map]
  constructor
  · rintro ⟨d0, hd0, rfl⟩; exact ⟨d0, hd0, rfl⟩
  · rintro ⟨d0, hd0, rfl⟩; exact ⟨d0, hd0, rfl⟩

/-- The kills of a change through a borrow are effects below `.replace`,
    with no views among the elements. -/
theorem thruDeps_bound {op : Edit} {Γ : Ctx} {tx : Ty} {P : List Dep} {d : Dep}
    (hnr : ∀ v E, Γ v = some E → E.mode ≠ .region)
    (hd : d ∈ thruDeps op Γ tx P) : d.kind.bound ≠ .replace ∧ d.kind.bound ≠ .none ∧
      d.kind.bound.le .drop ∧ d.kind.isName = true := by
  obtain ⟨d0, _, rfl⟩ := mem_thruDeps hd
  rw [thruEff_of (argE_noRegion hnr)]
  exact ⟨Edit.effAt_ne_replace _ _ _ _, Edit.effAt_ne_none _ _ _ _, Edit.effAt_le_drop _ _ _ _, rfl⟩

/-- Where no root of the path is a `thru` region, a change through a
    borrow has its effect at every root. -/
theorem thruDeps_eq {op : Edit} {Γ : Ctx} {tx : Ty} {P : List Dep} (hns : op.numSet tx = false)
    (h : ∀ d ∈ memDeps P, ¬((argE Γ d.root).mode = .region ∧ (argE Γ d.root).ty ≠ .int)) :
    thruDeps op Γ tx P = (memDeps P).map fun d =>
      ⟨d.root, .name (op.effAt d.kind (decide ((argE Γ d.root).ty = tx)) (argE Γ d.root).rvec) .int⟩ := by
  simp only [thruDeps, hns, Bool.false_eq_true, ite_false]
  exact List.map_congr_left fun d hd => by rw [thruEff_of (h d hd)]

/-- Where no binding is a region (a store's context, `MInv.noRegion`), a
    change through a borrow has its effect at every root. -/
theorem thruDeps_noRegion {op : Edit} {Γ : Ctx} {tx : Ty} {P : List Dep} (hns : op.numSet tx = false)
    (hnr : ∀ v E, Γ v = some E → E.mode ≠ .region) :
    thruDeps op Γ tx P = (memDeps P).map fun d =>
      ⟨d.root, .name (op.effAt d.kind (decide ((argE Γ d.root).ty = tx)) (argE Γ d.root).rvec) .int⟩ := by
  simp only [thruDeps, hns, Bool.false_eq_true, ite_false]
  refine List.map_congr_left fun d _ => ?_
  rw [thruEff_of (argE_noRegion hnr)]

/-- AGORA-937 (item 3): a root a change may reach: a live binding, or a
    region (`regionE`, never live: it has no slot of its own). -/
def ThruLive (Er : Entry) : Prop := Er.live = true ∨ Er.mode = .region

/-- ... that allows the change's effect there: an owner (`canDo`), or a
    region, whose effect ends no view of it. A lent parameter's view of its
    region (`regionP`) is always live (`MInv.rootbLive`), so only a change
    strictly inside the region's nodes (`.dropIn`, `Entry.rvec`) reaches
    one. (AGORA-1037: exactly `.dropIn`: a region is reached in the four
    memory ways, so never inside one element by index, `.dropInAt`.) -/
def ThruCanDo (Er : Entry) (e : Eff) : Prop :=
  -- (AGORA-1316, stage 4c: a sealed region, `regionS`, is changed by nothing)
  canDo Er.mode e ∨ (Er.mode = .region ∧ Er.ty = .int ∧ e = .dropIn) ∨
    -- (AGORA-1316, A2/THRU_PARAM_DESIGN.md) the region of a lent parameter
    -- the callee changes through (`Fn.thru`): of the parameter's own type,
    -- which is owning, where an ordinary region is `regionE`, of `.int`;
    -- not a change inside one element that spares the others (`dropInAt`),
    -- which the caller, seeing that element's index no more (`subD` takes
    -- kinds coarse), would count as one inside every element
    (Er.mode = .region ∧ Er.ty.owning = true ∧ e.le .drop ∧ e.isAt = false)

theorem ThruLive.live {Er : Entry} (h : ThruLive Er) (hnr : Er.mode ≠ .region) : Er.live = true :=
  h.resolve_right hnr

theorem ThruCanDo.toCanDo {Er : Entry} {e : Eff} (h : ThruCanDo Er e) (hnr : Er.mode ≠ .region) :
    canDo Er.mode e :=
  h.resolve_right fun h' => h'.elim (fun ⟨hr, _⟩ => hnr hr) (fun ⟨hr, _⟩ => hnr hr)

/-- AGORA-1316 (stage 4c): a region of no owning type that a change reaches
    is an ordinary one, of `.int` (`regionE`): a sealed one is reached by none. -/
theorem ThruCanDo.ordinary {Er : Entry} {e : Eff} (h : ThruCanDo Er e) (hr : Er.mode = .region)
    (ho : Er.ty.owning = false) : Er.ty = .int := by
  rcases h with h | ⟨_, hi, _⟩ | ⟨_, h', _⟩
  · have := h.ownSlot; rw [hr] at this; cases this
  · exact hi
  · rw [ho] at h'; cases h'

theorem ThruCanDo.of_canDo {Er : Entry} {e : Eff} (h : canDo Er.mode e) : ThruCanDo Er e := Or.inl h

/-- ... read off the entry's path, held and type alone. -/
theorem HeldAnch.of_eq {E E' : Entry} {d : Dep} (hp : E'.path = E.path) (hh : E'.held = E.held)
    (ht : E'.ty = E.ty) (h : HeldAnch E d) : HeldAnch E' d := by
  obtain ⟨h1, h2, h3, h4⟩ := h
  exact ⟨hp ▸ h1, hh ▸ h2, ht ▸ h3, h4⟩

/-- AGORA-1316 (stage 4): no borrowed parameter depends on `r` at all. -/
def NoRootbOn (Γ : Ctx) (r : Var) : Prop :=
  ∀ p E, Γ p = some E → E.mode = .rootb → ∀ d ∈ E.vdeps, d.root ≠ r

/-- AGORA-1316 (stage 4): what ending every dependency on `r` asks: no
    borrowed parameter depends on it, and no binding that may run a
    destructor views it in memory. -/
def ThruFree (Γ : Ctx) (r : Var) : Prop := NoRootbOn Γ r ∧ DtorSafe Γ .replace false r

theorem NoRootbOn.noPin {Γ : Ctx} {r : Var} (h : NoRootbOn Γ r) : NoPin Γ r :=
  fun p E hp hm d hd _ => h p E hp hm d hd

/-- AGORA-937 (3d, route U): a change at `r` by effect `e` (`hv = false`)
    ends no lent `Vec`'s held anchor there. -/
def HeldOK (Γ : Ctx) (e : Eff) (r : Var) : Prop :=
  ∀ p E, Γ p = some E → E.mode = .rootb → ∀ d ∈ E.held, d.root = r → (d.kind = .view ∨ d.kind = .self) →
    e.kills false d.kind = false

/-- A change that ends no view and no handle is one. -/
theorem NoRootbOn.heldOK {Γ : Ctx} {r : Var} (h : NoRootbOn Γ r) (e : Eff) : HeldOK Γ e r :=
  fun p E hp hm d hd hr _ => absurd hr (h p E hp hm d (by simp [Entry.vdeps, hd]))

theorem HeldOK.of_kills {Γ : Ctx} {e : Eff} (r : Var) (hk : e.kills false .view = false)
    (hks : e.kills false .self = false) : HeldOK Γ e r := by
  intro _ _ _ _ d _ _ h; rcases h with h | h <;> rw [h] <;> assumption

/-- With no borrowed parameter bound, every change is one. -/
theorem HeldOK.of_noRootb {Γ : Ctx} (h : ∀ v E, Γ v = some E → E.mode ≠ .rootb) (e : Eff) (r : Var) :
    HeldOK Γ e r := fun p E hp hm => absurd hm (h p E hp)

/-- What a change through a borrow of type `tx`, whose path is `P`, asks of
    each root `d.root` it reaches in memory, in the context after its
    argument is handed over: the root is not lent out, is not the value
    stored (`Edit.stored`), is live, allows its effect (`Edit.effAt`; so it
    owns its slot), and that effect ends no view a destructor will read.
    A3.1: no dependency is through a share (`Kind.share`), or (AGORA-1180) a
    view of an owner's own tree (`Kind.own`): what such a borrow reaches may
    lie in a block's payload, which nothing writes (`Kind.viaPay`).
    AGORA-1179: the root holds no view of its own tree (`OwnFree`), so that
    tree views none of itself (`MInv.selfOwn`) and the change ends no view
    the borrow holds of it. -/
def ThruOK (Γ1 : Ctx) (F : List Var) (op : Edit) (tx : Ty) (P : List Dep) : Prop :=
  ∀ d ∈ memDeps P, d.root ∉ F ∧ (∀ y, op.stored = some y → d.root ≠ y) ∧
    ∃ Er, Γ1 d.root = some Er ∧ Er.live = true ∧
      canDo Er.mode (op.effAt d.kind (decide (Er.ty = tx)) Er.rvec) ∧
      DtorSafe Γ1 (op.effAt d.kind (decide (Er.ty = tx)) Er.rvec) false d.root ∧
      d.kind.viaPay ≠ true ∧ HeldOK Γ1 (op.effAt d.kind (decide (Er.ty = tx)) Er.rvec) d.root ∧
      OwnFree d.root Er

theorem ThruOK.noShare {Γ1 : Ctx} {F : List Var} {op : Edit} {tx : Ty} {P : List Dep}
    (h : ThruOK Γ1 F op tx P) : ∀ d ∈ memDeps P, d.kind.viaPay ≠ true := fun d hd => by
  obtain ⟨_, _, _, _, _, _, _, h⟩ := h d hd
  exact h.1

/-- AGORA-937 (item 3): `ThruOK` where a root may also be a region
    (`ThruLive`, `ThruCanDo`): what a change through a borrow that stores no
    view asks (`StmtT.editB`, `StmtT.takeB`). A change storing a view
    (`editBV`) adds what it stores to each root's held (`holdThru`), which a
    region has not, so it keeps `ThruOK`. -/
def ThruOKR (Γ1 : Ctx) (F : List Var) (op : Edit) (tx : Ty) (P : List Dep) : Prop :=
  ∀ d ∈ memDeps P, d.root ∉ F ∧ (∀ y, op.stored = some y → d.root ≠ y) ∧
    ∃ Er, Γ1 d.root = some Er ∧ ThruLive Er ∧
      ThruCanDo Er (op.effAt d.kind (decide (Er.ty = tx)) Er.rvec) ∧
      DtorSafe Γ1 (op.effAt d.kind (decide (Er.ty = tx)) Er.rvec) false d.root ∧
      d.kind.viaPay ≠ true ∧ HeldOK Γ1 (op.effAt d.kind (decide (Er.ty = tx)) Er.rvec) d.root ∧
      OwnFree d.root Er ∧
      -- AGORA-1316 (stage 4): a change through a `thru` parameter ends every
      -- dependency on its region (`thruEff`), which no borrowed parameter
      -- holds and no binding that may run a destructor views (`ThruFree`)
      (Er.mode = .region → Er.ty ≠ .int → ThruFree Γ1 d.root)

theorem ThruOK.toR {Γ1 : Ctx} {F : List Var} {op : Edit} {tx : Ty} {P : List Dep}
    (h : ThruOK Γ1 F op tx P) : ThruOKR Γ1 F op tx P := fun d hd => by
  obtain ⟨h1, h2, Er, hEr, hl, hc, hds, hvp, hho, hof⟩ := h d hd
  exact ⟨h1, h2, Er, hEr, Or.inl hl, Or.inl hc, hds, hvp, hho, hof,
    fun hm => absurd hc.ownSlot (by rw [hm]; simp [Mode.ownSlot])⟩

/-- With no region bound, the two agree. -/
theorem ThruOKR.toOK {Γ1 : Ctx} {F : List Var} {op : Edit} {tx : Ty} {P : List Dep}
    (h : ThruOKR Γ1 F op tx P) (hnr : ∀ v E, Γ1 v = some E → E.mode ≠ .region) : ThruOK Γ1 F op tx P :=
  fun d hd => by
    obtain ⟨h1, h2, Er, hEr, hl, hc, hds, hvp, hho, hof, _⟩ := h d hd
    exact ⟨h1, h2, Er, hEr, hl.live (hnr _ _ hEr), hc.toCanDo (hnr _ _ hEr), hds, hvp, hho, hof⟩

theorem ThruOKR.noShare {Γ1 : Ctx} {F : List Var} {op : Edit} {tx : Ty} {P : List Dep}
    (h : ThruOKR Γ1 F op tx P) : ∀ d ∈ memDeps P, d.kind.viaPay ≠ true := fun d hd => by
  obtain ⟨_, _, _, _, _, _, _, h⟩ := h d hd
  exact h.1

/-- AGORA-1179: each root a change through a borrow reaches holds no view of
    its own tree. -/
theorem ThruOK.ownFree {Γ1 : Ctx} {F : List Var} {op : Edit} {tx : Ty} {P : List Dep}
    (h : ThruOK Γ1 F op tx P) : ∀ d ∈ memDeps P, ∃ Er, Γ1 d.root = some Er ∧ Er.live = true ∧
      OwnFree d.root Er := fun d hd => by
  obtain ⟨_, _, Er, hEr, hl, _, _, _, _, hof⟩ := h d hd
  exact ⟨Er, hEr, hl, hof⟩

theorem ThruOKR.ownFree {Γ1 : Ctx} {F : List Var} {op : Edit} {tx : Ty} {P : List Dep}
    (h : ThruOKR Γ1 F op tx P) : ∀ d ∈ memDeps P, ∃ Er, Γ1 d.root = some Er ∧ ThruLive Er ∧
      OwnFree d.root Er := fun d hd => by
  obtain ⟨_, _, Er, hEr, hl, _, _, _, _, hof, _⟩ := h d hd
  exact ⟨Er, hEr, hl, hof⟩

/-! #### A view stored through a borrow (Agora #295, `StmtT.editBV`) -/

/-- Effects run in turn, each on a binding, with whether that binding's
    elements hold views (`kill`'s `hv`). -/
def killHv : List (Eff × Bool × Var) → Ctx → Ctx
  | [], Γ => Γ
  | (e, hv, r) :: ks, Γ => kill e hv r (killHv ks Γ)

theorem ReachLe.killHv : ∀ (ks : List (Eff × Bool × Var)) (Γ : Ctx), ReachLe (A2.killHv ks Γ) Γ
  | [], Γ => ReachLe.refl Γ
  | (_, _, _) :: ks, Γ => (ReachLe.kill _ _ _ _).trans (ReachLe.killHv ks Γ)

/-- The per-root effects of a change through a borrow (those of
    `thruDeps`), each with whether the root's type holds views. -/
def thruKills (op : Edit) (Γ : Ctx) (tx : Ty) (P : List Dep) : List (Eff × Bool × Var) :=
  (memDeps P).map fun d =>
    (op.effAt d.kind (decide ((argE Γ d.root).ty = tx)) (argE Γ d.root).rvec, (argE Γ d.root).ty.holdsView, d.root)

/-- What a change through a borrow that may store a view ends: on each
    memory root, what its effect there ends, the root's elements holding
    views if its type does, as the owner's own `push` does (`kill .realloc
    t.holdsView`): a root that may hold the view also ends the borrows of its
    whole handle, which do not hold what the view depends on. -/
def killThruV (op : Edit) (tx : Ty) (P : List Dep) (Γ : Ctx) : Ctx :=
  killHv (thruKills op Γ tx P) Γ

theorem mem_thruKills {op : Edit} {Γ : Ctx} {tx : Ty} {P : List Dep} {k : Eff × Bool × Var} :
    k ∈ thruKills op Γ tx P ↔ ∃ d ∈ memDeps P,
      k = (op.effAt d.kind (decide ((argE Γ d.root).ty = tx)) (argE Γ d.root).rvec, (argE Γ d.root).ty.holdsView, d.root) := by
  unfold thruKills
  simp only [List.mem_map]
  constructor
  · rintro ⟨d, hd, rfl⟩; exact ⟨d, hd, rfl⟩
  · rintro ⟨d, hd, rfl⟩; exact ⟨d, hd, rfl⟩

theorem killHv_entry {Γ : Ctx} : ∀ (ks : List (Eff × Bool × Var)) {v : Var} {E : Entry}, Γ v = some E →
    ∃ E', killHv ks Γ v = some E' ∧ (E' = E ∨ E' = { E with live := false })
  | [], _, E, hv => ⟨E, hv, Or.inl rfl⟩
  | (e, b, r) :: ks, v, E, hv => by
    obtain ⟨E1, h1, hE1⟩ := killHv_entry ks hv
    refine ⟨killE e b r E1, by show (killHv ks Γ v).map _ = _; rw [h1]; rfl, ?_⟩
    unfold killE
    split
    · rcases hE1 with rfl | rfl <;> exact Or.inr rfl
    · exact hE1

theorem killHv_isSome (ks : List (Eff × Bool × Var)) (Γ : Ctx) (v : Var) :
    (killHv ks Γ v).isSome = (Γ v).isSome := by
  induction ks with
  | nil => rfl
  | cons k ks ih =>
    obtain ⟨e, b, r⟩ := k
    show ((killHv ks Γ v).map _).isSome = _
    rw [Option.isSome_map]; exact ih

/-- What the kills leave of a binding: its mode, type, path, held and flags. -/
theorem killHv_same {Γ : Ctx} {ks : List (Eff × Bool × Var)} {v : Var} {E' : Entry}
    (h : killHv ks Γ v = some E') : ∃ E, Γ v = some E ∧ E'.mode = E.mode ∧ E'.ty = E.ty ∧
      E'.vdeps = E.vdeps ∧ E'.held = E.held ∧ E'.dtor = E.dtor ∧ E'.dbind = E.dbind ∧
      (E'.live = true → E.live = true) := by
  cases hE : Γ v with
  | none =>
    have := killHv_isSome ks Γ v
    rw [h, hE] at this; cases this
  | some E =>
    obtain ⟨E1, h1, hE1⟩ := killHv_entry ks hE
    rw [h] at h1; cases h1
    rcases hE1 with rfl | rfl
    · exact ⟨_, rfl, rfl, rfl, rfl, rfl, rfl, rfl, id⟩
    · exact ⟨_, rfl, rfl, rfl, rfl, rfl, rfl, rfl, fun h => by cases h⟩

/-- An entry that also holds `D`, if its type holds views (`ownHeld`: a
    value of a type that holds no views holds nothing). AGORA-1179: an
    owner of a type that holds views loses its held-fresh bit: what it
    gains may hold views its `held` does not record (a moved value that is
    not held-fresh holds nothing it records). -/
def Entry.hold (D : List Dep) (E : Entry) : Entry :=
  { E with held := E.held ++ ownHeld true E.ty D, heldFresh := E.heldFresh && !E.ty.holdsView }

/-- The bindings of `rs` also hold `D`. -/
def holdOn (rs : List Var) (D : List Dep) (Γ : Ctx) : Ctx := fun v =>
  (Γ v).map fun E => if v ∈ rs then E.hold D else E

/-- What a change through a borrow whose path is `P` that stores a value
    depending on `D` leaves its memory roots holding: `D` too. The change
    lands in the tree of one of them, which the typing cannot tell apart
    (`MInv.thru_owner`), so each holds it, as the owner of a `push` does. -/
def holdThru (D P : List Dep) (Γ : Ctx) : Ctx := holdOn (roots (memDeps P)) D Γ

@[simp] theorem Entry.hold_ty (D : List Dep) (E : Entry) : (E.hold D).ty = E.ty := rfl
@[simp] theorem Entry.hold_mode (D : List Dep) (E : Entry) : (E.hold D).mode = E.mode := rfl
@[simp] theorem Entry.hold_live (D : List Dep) (E : Entry) : (E.hold D).live = E.live := rfl
@[simp] theorem Entry.hold_path (D : List Dep) (E : Entry) : (E.hold D).path = E.path := rfl
@[simp] theorem Entry.hold_held (D : List Dep) (E : Entry) :
    (E.hold D).held = E.held ++ ownHeld true E.ty D := rfl
@[simp] theorem Entry.hold_heldFresh (D : List Dep) (E : Entry) :
    (E.hold D).heldFresh = (E.heldFresh && !E.ty.holdsView) := rfl
@[simp] theorem Entry.hold_dtor (D : List Dep) (E : Entry) : (E.hold D).dtor = E.dtor := rfl
@[simp] theorem Entry.hold_dbind (D : List Dep) (E : Entry) : (E.hold D).dbind = E.dbind := rfl

theorem Entry.hold_vdeps (D : List Dep) (E : Entry) :
    (E.hold D).vdeps = E.vdeps ++ ownHeld true E.ty D := by
  show (if E.mode.ownSlot then [] else E.path) ++ (E.held ++ ownHeld true E.ty D) = _
  unfold Entry.vdeps; rw [List.append_assoc]

/-- A binding of a type that holds no views holds nothing more. -/
theorem Entry.hold_noView {E : Entry} (h : E.ty.holdsView = false) (D : List Dep) : E.hold D = E := by
  cases E; simp_all [Entry.hold, ownHeld]

theorem holdOn_some {rs : List Var} {D : List Dep} {Γ : Ctx} {v : Var} {E : Entry} (h : Γ v = some E) :
    holdOn rs D Γ v = some (if v ∈ rs then E.hold D else E) := by
  simp [holdOn, h]

theorem holdOn_none {rs : List Var} {D : List Dep} {Γ : Ctx} {v : Var} (h : Γ v = none) :
    holdOn rs D Γ v = none := by
  simp [holdOn, h]

/-- What a binding is after `holdOn`: what it was, perhaps holding more. -/
theorem holdOn_get {rs : List Var} {D : List Dep} {Γ : Ctx} {v : Var} {E' : Entry}
    (h : holdOn rs D Γ v = some E') : ∃ E, Γ v = some E ∧ (E' = if v ∈ rs then E.hold D else E) := by
  cases hE : Γ v with
  | none => rw [holdOn_none hE] at h; cases h
  | some E => rw [holdOn_some hE] at h; exact ⟨E, rfl, (Option.some.inj h).symm⟩

theorem holdOn_isSome (rs : List Var) (D : List Dep) (Γ : Ctx) (v : Var) :
    (holdOn rs D Γ v).isSome = (Γ v).isSome := by
  cases hE : Γ v with
  | none => rw [holdOn_none hE]
  | some E => rw [holdOn_some hE]; rfl

/-- What a change through a borrow that may store a view asks of each memory
    root `d.root` of the borrow's path `P`, beyond `ThruOK`, `D` being what
    the stored value depends on in memory: its effect, the root's elements
    holding views if its type does, ends no view a destructor will read
    (`killThruV`); it was not made by `letd` (a destructor binding gains no
    view, as `StmtT.push` asks); and what is stored depends on no root of
    the path (no tree views itself).  AGORA-1158: the rules pass, with what
    is stored, what the borrow itself holds in memory: no view of its node
    is through a root the change may drop a share of. -/
def ThruV (Γ1 : Ctx) (op : Edit) (tx : Ty) (P D : List Dep) : Prop :=
  ∀ d ∈ memDeps P,
    DtorSafe Γ1 (op.effAt d.kind (decide ((argE Γ1 d.root).ty = tx)) (argE Γ1 d.root).rvec) (argE Γ1 d.root).ty.holdsView d.root ∧
    (argE Γ1 d.root).dbind = false ∧ d.root ∉ roots D

/-- ... asked of more, it holds of less. -/
theorem ThruV.mono {Γ1 : Ctx} {op : Edit} {tx : Ty} {P D D' : List Dep} (h : ThruV Γ1 op tx P D')
    (hs : D ⊆ D') : ThruV Γ1 op tx P D := fun d hd => by
  obtain ⟨h1, h2, h3⟩ := h d hd
  refine ⟨h1, h2, fun hm => h3 ?_⟩
  obtain ⟨e, he, hr⟩ := List.mem_map.mp hm
  exact List.mem_map.mpr ⟨e, hs he, hr⟩

/-- A memory root of a change through a borrow owns its slot and is not lent
    out. -/
theorem ThruOK.root {Γ1 : Ctx} {F : List Var} {op : Edit} {tx : Ty} {P : List Dep}
    (h : ThruOK Γ1 F op tx P) {r : Var} (hr : r ∈ roots (memDeps P)) :
    ∃ Er, Γ1 r = some Er ∧ Er.mode.ownSlot = true ∧ r ∉ F := by
  obtain ⟨d, hd, rfl⟩ := List.mem_map.mp hr
  obtain ⟨hF, _, Er, hEr, _, hcan, _⟩ := h d hd
  exact ⟨Er, hEr, hcan.ownSlot, hF⟩

/-- ... so no borrow is one. -/
theorem ThruOK.not_root {Γ1 : Ctx} {F : List Var} {op : Edit} {tx : Ty} {P : List Dep}
    (h : ThruOK Γ1 F op tx P) {x : Var} {Ex : Entry} (hx : Γ1 x = some Ex) (hos : Ex.mode.ownSlot = false) :
    x ∉ roots (memDeps P) := fun hr => by
  obtain ⟨Er, hEr, ho, _⟩ := h.root hr
  rw [hx] at hEr; cases hEr; rw [hos] at ho; cases ho

theorem ThruV.dbind {Γ1 : Ctx} {op : Edit} {tx : Ty} {P D : List Dep} (h : ThruV Γ1 op tx P D) {r : Var}
    (hr : r ∈ roots (memDeps P)) {E : Entry} (hE : Γ1 r = some E) : E.dbind = false := by
  obtain ⟨d, hd, rfl⟩ := List.mem_map.mp hr
  have := (h d hd).2.1
  simpa [argE, hE] using this

theorem ThruV.notD {Γ1 : Ctx} {op : Edit} {tx : Ty} {P D : List Dep} (h : ThruV Γ1 op tx P D) {r : Var}
    (hr : r ∈ roots (memDeps P)) : r ∉ roots D := by
  obtain ⟨d, hd, rfl⟩ := List.mem_map.mp hr
  exact (h d hd).2.2

/-- What a change kills is on a root none of whose memory `D` depends on. -/
theorem ThruV.kills {Γ1 : Ctx} {op : Edit} {tx : Ty} {P D : List Dep} (h : ThruV Γ1 op tx P D) :
    ∀ k ∈ thruKills op Γ1 tx P, k.2.2 ∉ roots D := by
  intro k hk
  obtain ⟨d, hd, rfl⟩ := mem_thruKills.mp hk
  exact (h d hd).2.2

/-- Memory dependencies are none by name. -/
theorem memDeps_noName {D : List Dep} : ∀ d ∈ memDeps D, d.kind.isName = false := fun d hd => by
  simpa [memDeps] using (List.mem_filter.mp hd).2

/-- What a change of elements is handed: the value `vec_push` stores (as
    `PushArg` takes it; an element `Vec` moves), the integer expression a
    truncation evaluates, which only reads, or both, for `vec_set`: the
    index it reads and the value it stores (as `vec_push` does). -/
inductive EditArg (Γ : Ctx) (F : List Var) : Edit → Ty → List Dep → Ctx → Prop
  | push {y : Var} {Ey : Entry} {t : Ty} {D : List Dep} {Γ1 : Ctx} :
      Γ y = some Ey → Ey.live = true → Ey.ty = t → PushArg Γ F y Ey t D Γ1 →
      EditArg Γ F (.push y) t D Γ1
  | trunc {i : Expr} {t : Ty} : ExprT Γ i → EditArg Γ F (.trunc i) t [] Γ
  | set {i : Expr} {y : Var} {Ey : Entry} {t : Ty} {D : List Dep} {Γ1 : Ctx} :
      ExprT Γ i → Γ y = some Ey → Ey.live = true → Ey.ty = t → PushArg Γ F y Ey t D Γ1 →
      EditArg Γ F (.set i y) t D Γ1

/-- Does a statement change a `Vec`'s elements through a borrow
    (`.edit true`, Agora #295)? The step ignores the flag, so the guard
    rests on it: no rule may type `.edit false` through a borrow. An owner
    rule for `.edit false` must ask `canDo` of the target itself. -/
def Stmt.hasThru : Stmt → Bool
  | .seq a b => a.hasThru || b.hasThru
  | .ite _ a b => a.hasThru || b.hasThru
  | .letv _ _ s => s.hasThru
  | .letcall _ _ _ s => s.hasThru
  | .while _ s => s.hasThru
  | .scope _ s => s.hasThru
  | .rbind _ s => s.hasThru
  | .frozen _ _ s => s.hasThru
  | .letrec _ _ s => s.hasThru
  | .catchR _ _ s => s.hasThru
  | .unpair _ _ _ s => s.hasThru
  | .callc _ _ _ _ _ s => s.hasThru
  | .letd _ _ _ s => s.hasThru
  | .scopeD _ _ s => s.hasThru
  | .edit b _ _ => b
  | .withLock _ _ s => s.hasThru
  | .scopeL _ _ _ s => s.hasThru
  | .withElem _ _ _ s => s.hasThru
  | .callcE _ _ _ _ s => s.hasThru
  | .block s => s.hasThru
  | .give _ _ _ s => s.hasThru
  | .loop s => s.hasThru
  -- (AGORA-889: a move-out through a borrow is a change through it)
  | .takeB _ _ _ _ => true
  | .skip | .assign _ _ | .push _ _ | .free _ | .panic | .insert _ _ _ | .exit _ => false

/-- The functions a statement calls by index: a call, a `recover` body, a
    destructor (Agora #295). A call through a package is not listed: the
    code it runs is a `ThruFn` only where its interface is (`Implements`),
    and a call through one lists the interface (AGORA-395). -/
def Stmt.calls : Stmt → List Nat
  | .seq a b => a.calls ++ b.calls
  | .ite _ a b => a.calls ++ b.calls
  | .letv _ _ s => s.calls
  | .letcall _ f _ s => f :: s.calls
  | .while _ s => s.calls
  | .scope _ s => s.calls
  | .rbind _ s => s.calls
  | .frozen _ _ s => s.calls
  | .letrec _ f s => f :: s.calls
  | .catchR _ _ s => s.calls
  | .unpair _ _ _ s => s.calls
  -- (AGORA-395: and the interface it calls through, so a function calling
  -- one that changes elements through a borrow is such a function too)
  | .callc _ _ _ σ _ s => σ :: s.calls
  | .letd _ f _ s => f :: s.calls
  | .scopeD _ f s => f :: s.calls
  | .withLock _ _ s => s.calls
  | .scopeL _ _ _ s => s.calls
  | .withElem _ _ _ s => s.calls
  | .callcE _ _ _ _ s => s.calls
  | .block s => s.calls
  | .give _ _ _ s => s.calls
  | .loop s => s.calls
  | .takeB _ _ _ s => s.calls
  | .skip | .assign _ _ | .push _ _ | .free _ | .panic | .edit _ _ _ | .insert _ _ _ | .exit _ => []

/-- A function that changes elements through a borrow, or calls one that
    does (Agora #295). A call into one passes views only of regions, or (route U,
    `CallThruOK`) of real memory it changes only inside its elements
    (`CallT`): inside it, every borrow's memory roots are the callee's own
    or a parameter's, which is what keeps a change through a borrow sound
    when the body is lifted into its caller's frame (`Rename`). -/
inductive ThruFn (P : Prog) : Nat → Prop
  | here {f : Nat} {fn : Fn} : P[f]? = some fn → fn.body.hasThru = true → ThruFn P f
  | call {f g : Nat} {fn : Fn} : P[f]? = some fn → g ∈ fn.body.calls → ThruFn P g → ThruFn P f

/-- A statement changes elements through a borrow, or calls a function that
    may (Agora #295). -/
def Stmt.Thru (P : Prog) (s : Stmt) : Prop := s.hasThru = true ∨ ∃ g ∈ s.calls, ThruFn P g

theorem ThruFn.of_body {P : Prog} {f : Nat} {fn : Fn} (hf : P[f]? = some fn) :
    fn.body.Thru P → ThruFn P f
  | .inl h => .here hf h
  | .inr ⟨_, hg, ht⟩ => .call hf hg ht

/-- AGORA-937 (turn-on 2): a statement that calls a through-changing
    function is through-changing (`ThruFn.call`, for a function's body), so
    a call that runs it by the regions-only branch was handed no argument
    holding views (`CallH.thru`), and the call's regions stand for nothing
    (`CallH.σ_nil_of_thru`). -/
theorem thru_call {P : Prog} {s : Stmt} {g : Nat} (hg : g ∈ s.calls) (ht : ThruFn P g) : s.Thru P :=
  .inr ⟨g, hg, ht⟩

namespace Stmt.Thru
variable {P : Prog}

/-- What a part of a statement does through a borrow, or calls, the
    statement does. -/
theorem mono {s t : Stmt} (hh : s.hasThru = true → t.hasThru = true)
    (hc : ∀ g ∈ s.calls, g ∈ t.calls) : s.Thru P → t.Thru P
  | .inl h => .inl (hh h)
  | .inr ⟨g, hg, ht⟩ => .inr ⟨g, hc g hg, ht⟩

theorem seq_l {a b : Stmt} (h : a.Thru P) : (Stmt.seq a b).Thru P :=
  h.mono (fun h => by simp [hasThru, h]) (fun g hg => by simp [calls, hg])
theorem seq_r {a b : Stmt} (h : b.Thru P) : (Stmt.seq a b).Thru P :=
  h.mono (fun h => by simp [hasThru, h]) (fun g hg => by simp [calls, hg])
theorem ite_l {c : Expr} {a b : Stmt} (h : a.Thru P) : (Stmt.ite c a b).Thru P :=
  h.mono (fun h => by simp [hasThru, h]) (fun g hg => by simp [calls, hg])
theorem ite_r {c : Expr} {a b : Stmt} (h : b.Thru P) : (Stmt.ite c a b).Thru P :=
  h.mono (fun h => by simp [hasThru, h]) (fun g hg => by simp [calls, hg])
theorem wh {c : Expr} {k : Stmt} (h : k.Thru P) : (Stmt.while c k).Thru P :=
  h.mono (fun h => by simp [hasThru, h]) (fun g hg => by simp [calls, hg])
theorem letv {x : Var} {r : Rhs} {k : Stmt} (h : k.Thru P) : (Stmt.letv x r k).Thru P :=
  h.mono (fun h => by simp [hasThru, h]) (fun g hg => by simp [calls, hg])
theorem withLock {a x : Var} {k : Stmt} (h : k.Thru P) : (Stmt.withLock a x k).Thru P :=
  h.mono (fun h => by simp [hasThru, h]) (fun g hg => by simp [calls, hg])
theorem letcall {x : Var} {f : Nat} {args : List Var} {k : Stmt} (h : k.Thru P) :
    (Stmt.letcall x f args k).Thru P :=
  h.mono (fun h => by simp [hasThru, h]) (fun g hg => by simp [calls, hg])
theorem letrec {x : Var} {f : Nat} {k : Stmt} (h : k.Thru P) : (Stmt.letrec x f k).Thru P :=
  h.mono (fun h => by simp [hasThru, h]) (fun g hg => by simp [calls, hg])
theorem unpair {y x z : Var} {k : Stmt} (h : k.Thru P) : (Stmt.unpair y x z k).Thru P :=
  h.mono (fun h => by simp [hasThru, h]) (fun g hg => by simp [calls, hg])
theorem callc {x c : Var} {j σ : Nat} {zs : List Var} {k : Stmt} (h : k.Thru P) :
    (Stmt.callc x c j σ zs k).Thru P :=
  h.mono (fun h => by simp [hasThru, h]) (fun g hg => by simp [calls, hg])
theorem letd {x : Var} {f : Nat} {r : Rhs} {k : Stmt} (h : k.Thru P) : (Stmt.letd x f r k).Thru P :=
  h.mono (fun h => by simp [hasThru, h]) (fun g hg => by simp [calls, hg])
theorem withElem {v x : Var} {i : Expr} {k : Stmt} (h : k.Thru P) : (Stmt.withElem v i x k).Thru P :=
  h.mono (fun h => by simp [hasThru, h]) (fun g hg => by simp [calls, hg])
theorem callcE {x c : Var} {j : Nat} {zs : List Var} {k : Stmt} (h : k.Thru P) :
    (Stmt.callcE x c j zs k).Thru P :=
  h.mono (fun h => by simp [hasThru, h]) (fun g hg => by simp [calls, hg])

end Stmt.Thru

/-- AGORA-937 (3d, route U): what a call into code that changes elements
    through a borrow (`ThruFn`) asks of its caller when it passes views of
    real memory, not only of regions (AGORA-933's `( f1 vv )`, `vv` a `Vec`
    of slices of the caller's `w`). The callee changes only inside `w`'s
    elements, through its regions (`Eff.dropIn`), so:
    - its own calls change nothing through a borrow (the change is placed
      one call deep, `ThruOrReady`);
    - an argument to a parameter with no region holds no memory (the call
      freezes nothing, `ThruReady`'s `Rf = []`);
    - what a regioned argument holds in memory is views or handles of roots,
      no two regioned arguments on one root;
    - at each such root `w`: every argument reaches it at a view or a handle
      (a name would anchor it, which would freeze it), in what it holds (not
      on its path), and none is `w`; a lent
      parameter it reaches is a `Vec` (its view is then a held anchor,
      `HeldAnch`).
    - Before the call: no live binding of the context is ended by a change
      inside `w`'s elements (a binding that is, `s2`, is ended before the
      call by weakening, as nurlc ends it), and no armed owner reads inside
      them. An `inout` parameter holds no views, so the call adds no
      dependency: what is live after it was live before, and depended on
      what it did then (`callPost_base`).
    - After the call: `w` is not lent out (`F`), and it is a live owned
      `Vec` whose elements hold no views.
    - What a closure may change by name is not part of this premise: the
      frame-relative capture clause keeps it (`HeldZ`, `callZ`).
    - No argument is a closure: so a call through a package (whose receiver
      is one) passes views of a region only, as before route U. Route U for
      closure arguments is later work; A2 then types fewer such calls than
      nurlc accepts, which is no hole. -/
def CallThruOK (P : Prog) (Γ : Ctx) (F : List Var) (fn : Fn) (args : List Var) : Prop :=
  (∀ g ∈ fn.body.calls, ¬ ThruFn P g) ∧
  (∀ a ∈ args, ∀ ms q, (argE Γ a).ty.undtor ≠ .fn ms q) ∧
  (∀ i (h : i < fn.params.length), fn.params[i].2.holdsView = false →
    (argE Γ (args.getD i 0)).ty = .int ∨ memDeps (argE Γ (args.getD i 0)).held = []) ∧
  (∀ i (h : i < fn.params.length), fn.params[i].2.holdsView = true → (argE Γ (args.getD i 0)).ty ≠ .int →
    ∀ e ∈ memDeps (argE Γ (args.getD i 0)).held, (e.kind = .view ∨ e.kind = .self) ∧
      ∀ j (hj : j < fn.params.length), j ≠ i → fn.params[j].2.holdsView = true →
        (argE Γ (args.getD j 0)).ty ≠ .int →
        ∀ e' ∈ memDeps (argE Γ (args.getD j 0)).held, e'.root ≠ e.root) ∧
  -- (AGORA-937 B4: an `inout` parameter holds no view, so the call adds no
  -- dependency to what it leaves: what is live after it was live before, with
  -- what it depended on)
  (∀ (i : Nat) (b : Eff) (t : Ty), fn.params[i]? = some (PMode.inout b, t) → t.holdsView = false) ∧
  (∀ w ∈ callR Γ args,
    w ∉ args ∧
    (∀ a ∈ args, ∀ d ∈ (argE Γ a).vdeps, d.root = w → d.kind = .view ∨ d.kind = .self) ∧
    (∀ a ∈ args, ∀ d ∈ (argE Γ a).path, d.root ≠ w) ∧
    (∀ i (h : i < fn.params.length), fn.params[i].1 = .inp →
      w ∈ roots (memDeps (argE Γ (args.getD i 0)).held) → ∃ t, fn.params[i].2 = .vec t) ∧
    (∀ y E, Γ y = some E → E.live = true → hits .dropIn false w E = false) ∧
    (∀ y E, Γ y = some E → E.dtor = true → E.mode.ownSlot = true →
      hitsMem .dropIn false w E = false) ∧
    w ∉ F ∧
    (∃ Er t, callPost Γ fn args w = some Er ∧ Er.live = true ∧ Er.mode = .own ∧
      Er.ty = .vec t ∧ t.holdsView = false ∧
      -- AGORA-1179: the change inside its elements may free what its tree
      -- views of itself, so it holds no such view (`OwnFree`)
      OwnFree w Er)) ∧
  -- (AGORA-1316, first cut: route U for a callee with no `thru` parameter)
  fn.thruOn = []

/-- AGORA-1316 (A2/THRU_PARAM_DESIGN.md): what a function's `thru` list
    may name: lent parameters of owning types that hold no views and no
    closures (stage 4a: a borrow handed to one is valid through its root
    alone, `ValOK.memDeps`). -/
def thruOK (fn : Fn) : Prop :=
  (∀ p ∈ fn.thru, ∃ t, fn.params[p]? = some (.inp, t) ∧ t.owning = true ∧ t.holdsView = false ∧
    t.hasFn = false) ∧
  -- (the callee stores no view of a `thru` parameter into an `inout` one,
  -- nor returns one: stage 3)
  (∀ o ∈ fn.outHolds, o.2.1 ∉ fn.thru) ∧
  ∀ jk ∈ fn.lends ++ fn.rholds, jk.1 ∉ fn.thru

/-- AGORA-1316 (stage 4a): a root a `thru` argument hands over: an owner
    (or an `inout` binding) that may undergo `.drop` and holds nothing, or,
    where a `thru` callee is typed, a `thru` region (of an owning type): a
    `thru` parameter passed on, which the lift places at its caller's root. -/
def ThruRootDo (Ea : Entry) : Prop :=
  (canDo Ea.mode .drop ∧ Ea.held = [] ∧ Ea.ty.holdsView = false ∧ Ea.ty ≠ .int) ∨
    (Ea.mode = .region ∧ Ea.ty.owning = true)

/-- AGORA-1316 (stage 4b): a `.drop` ends every way of reaching a root but
    its handle, by name, or through a share. -/
theorem Eff.drop_kills_of {k : Kind} (h1 : k ≠ .self) (h2 : k.isName = false) (h3 : k.viaPay ≠ true) :
    Eff.drop.kills false k = true := by
  cases k <;> simp_all [Eff.kills, Kind.isName, Kind.viaPay]

/-- AGORA-1316 (A2/THRU_PARAM_DESIGN.md, stages 3 and 4a): what a call asks
    of the argument at each `thru` parameter of the callee, and of its root
    `r` (`argRootOf`): the argument itself, or the binding a borrow of the
    whole of it reaches. The root is an owner (or an `inout` binding) that
    may undergo `.drop`, not lent out, unarmed, no destructor's view of it,
    no live binding a `.drop` of it ends (what depends on it by name, or on
    its handle alone, stays: the caller ends the rest first, by weakening, as
    nurlc ends them), on which no other argument depends, and which no other
    argument is: the callee changes its tree in place, up to `.drop`, through
    the parameter's region, which the call substitutes by the root
    (`callS`'s `σ`). What the call does to the other arguments, and what the
    closures handed to it change by name, end it not (`callPost`'s kills).
    A borrowed argument is of its root's type; the slot the callee gets
    holds it, an `href` to the root's node (`lendSlot`). -/
def ThruArgsOK (Γ : Ctx) (F : List Var) (fn : Fn) (args : List Var) : Prop :=
  ∀ p ∈ fn.thruOn, ∃ Ea, Γ (argRootOf Γ (args.getD p 0)) = some Ea ∧ ThruLive Ea ∧ ThruRootDo Ea ∧
    argRootOf Γ (args.getD p 0) ∉ F ∧ Ea.dbind = false ∧
    DtorSafe Γ (thruEff Γ (argRootOf Γ (args.getD p 0)) .drop) false (argRootOf Γ (args.getD p 0)) ∧
    -- (no live binding is hit by a `.drop` of it: what depends on it by
    -- name, or on its handle alone, stays; no other argument depends on it)
    (∀ v E, Γ v = some E → E.live = true → (v ≠ args.getD p 0 ∨ ¬ argPart Γ (args.getD p 0)) →
      hits (thruEff Γ (argRootOf Γ (args.getD p 0)) .drop) false (argRootOf Γ (args.getD p 0)) E = false) ∧
    (∀ j < args.length, j ≠ p → ∀ Eb, Γ (args.getD j 0) = some Eb →
      argRootOf Γ (args.getD p 0) ∉ roots Eb.vdeps) ∧
    (∀ j < args.length, j ≠ p → args.getD j 0 ≠ argRootOf Γ (args.getD p 0) ∧
      args.getD j 0 ≠ args.getD p 0) ∧
    -- (what the call does to the other arguments, and what the closures
    -- handed to it change, ends it not: `callPost`'s kills hit it not)
    (∀ i (hi : i < fn.params.length),
      (fn.params[i].1 = .sink → hits .replace false (args.getD i 0) Ea = false) ∧
      ∀ b, fn.params[i].1 = .inout b → hits b fn.params[i].2.elem.holdsView (args.getD i 0) Ea = false) ∧
    (∀ d ∈ mutNames Γ args, hits d.kind.bound false d.root Ea = false) ∧
    -- (stage 4a) the argument: the root itself, or a live borrow of the
    -- whole of it, of its type, depending on it by its path alone
    argRootOf Γ (args.getD p 0) ∉ roots (argE Γ (args.getD p 0)).held ∧
    (∀ d ∈ (argE Γ (args.getD p 0)).path, d.root = argRootOf Γ (args.getD p 0) → d.kind.isName = false) ∧
    ((argRootOf Γ (args.getD p 0) = args.getD p 0 ∧ argKindOf Γ (args.getD p 0) = .self) ∨
      ∃ Eb, Γ (args.getD p 0) = some Eb ∧ Eb.live = true ∧
        (argKindOf Γ (args.getD p 0) = .self → Eb.ty = Ea.ty) ∧ memDeps Eb.held = [] ∧
        Eb.ty ≠ .int ∧ (argKindOf Γ (args.getD p 0)).viaPay ≠ true) ∧
    -- (stage 4b) a part-lend only at a part parameter
    (argKindOf Γ (args.getD p 0) ≠ .self → p ∈ fn.thruPart) ∧
    -- ... and a `thru` parameter handed on, on whose region no borrowed
    -- parameter depends (the call's end at a part parameter ends every
    -- dependency on it, as step 1's change does: `ThruFree`)
    (Ea.mode = .region → NoRootbOn Γ (argRootOf Γ (args.getD p 0)))

theorem ThruArgsOK.nil {Γ : Ctx} {F : List Var} {fn : Fn} {args : List Var} (h : fn.thruOn = []) :
    ThruArgsOK Γ F fn args := fun p hp => by rw [h] at hp; cases hp

/-- AGORA-1316 (stage 4b): ... and every live fixed binding (a borrowed or an
    `inout` parameter): none is the argument. -/
theorem ThruArgsOK.fixed {Γ : Ctx} {F : List Var} {fn : Fn} {args : List Var} (h : ThruArgsOK Γ F fn args)
    {p : Var} {Ep : Entry} (hp : Γ p = some Ep) (hf : Ep.fixed) (hl : Ep.live = true)
    {j : Nat} (hj : j ∈ fn.thruOn) :
    hits (thruEff Γ (argRootOf Γ (args.getD j 0)) .drop) false (argRootOf Γ (args.getD j 0)) Ep = false := by
  obtain ⟨_, _, _, _, _, _, _, hno, _⟩ := h j hj
  refine hno p Ep hp hl ?_
  by_cases hpa : argPart Γ (args.getD j 0)
  · refine Or.inl fun he => ?_
    have hm := argPart_mode hpa
    rw [← he] at hm; unfold argE at hm; rw [hp] at hm; simp only [Option.getD_some] at hm
    rcases hf with h' | ⟨_, h', _⟩ <;> rw [h'] at hm <;> simp at hm
  · exact Or.inr hpa

/-- AGORA-1316 (stage 4b): the end at a part parameter's argument's root
    spares every live borrowed parameter: none is the argument (a borrow or
    a region), so none is hit (`ThruArgsOK`'s frame clause). -/
theorem ThruArgsOK.rootb {Γ : Ctx} {F : List Var} {fn : Fn} {args : List Var} (h : ThruArgsOK Γ F fn args)
    {p : Var} {Ep : Entry} (hp : Γ p = some Ep) (hrb : Ep.mode = .rootb) (hl : Ep.live = true)
    {j : Nat} (hj : j ∈ fn.thruOn) :
    hits (thruEff Γ (argRootOf Γ (args.getD j 0)) .drop) false (argRootOf Γ (args.getD j 0)) Ep = false := by
  obtain ⟨_, _, _, _, _, _, _, hno, _⟩ := h j hj
  refine hno p Ep hp hl ?_
  by_cases hpa : argPart Γ (args.getD j 0)
  · refine Or.inl fun he => argPart_not_rootb hpa ?_
    rw [← he]; unfold argE; rw [hp]; exact hrb
  · exact Or.inr hpa

/-- AGORA-937: a parameter with a region: one of a type that holds views, lent
    (item 2) or owning its slot (`sink`, `inout`). What those views point into is its
    caller's memory, which the callee sees as the region `π p`
    (`fn.nvars + p`, past every body variable). -/
def regioned (pt : PMode × Ty) : Bool :=
  pt.2.holdsView

/-- AGORA-937 (3d): what the arguments to parameters with no region hold
    in memory: the memory a call freezes (the callee does not track it;
    a region's comes back through the substitution). -/
def argMemF (Γ : Ctx) (ps : List (PMode × Ty)) (args : List Var) : List Dep :=
  (List.range args.length).flatMap fun i =>
    if (ps[i]?.map regioned).getD false then []
    else if (argE Γ (args.getD i 0)).ty = .int then [] else coarseMem (argE Γ (args.getD i 0)).held

theorem mem_argMemF {Γ : Ctx} {ps : List (PMode × Ty)} {args : List Var} {d : Dep} :
    d ∈ argMemF Γ ps args ↔ ∃ i < args.length, (ps[i]?.map regioned).getD false = false ∧
      (argE Γ (args.getD i 0)).ty ≠ .int ∧ d ∈ coarseMem (argE Γ (args.getD i 0)).held := by
  unfold argMemF; simp only [List.mem_flatMap, List.mem_range]
  constructor
  · rintro ⟨i, hi, hd⟩
    split at hd
    · cases hd
    · rename_i hr; split at hd
      · cases hd
      · rename_i hn; exact ⟨i, hi, by simpa using hr, hn, hd⟩
  · rintro ⟨i, hi, hr, hn, hd⟩
    exact ⟨i, hi, by rw [ite_eq_right (by simp [hr]), ite_eq_right hn]; exact hd⟩

/-- A call whose arguments hold no views freezes nothing. -/
theorem argMemF_nil {Γ : Ctx} {ps : List (PMode × Ty)} {args : List Var} (h : callR Γ args = []) :
    argMemF Γ ps args = [] := List.eq_nil_iff_forall_not_mem.mpr fun d hd => by
  obtain ⟨i, hi, _, hn, hd⟩ := mem_argMemF.mp hd
  obtain ⟨d0, hd0, rfl⟩ := List.mem_map.mp hd
  have : d0.root ∈ callR Γ args := mem_callR.mpr ⟨_, by simp [List.getD, hi], hn, List.mem_map_of_mem hd0⟩
  rw [h] at this; cases this

theorem argMemF_sub {Γ : Ctx} {ps : List (PMode × Ty)} {args : List Var} : argMemF Γ ps args ⊆ argMem Γ args := by
  intro d hd
  obtain ⟨i, hi, _, hn, hd⟩ := mem_argMemF.mp hd
  exact mem_argMem.mpr ⟨_, by simp [List.getD, hi], hn, hd⟩

/-- AGORA-1316 (stage 3b): what a call asks of a callee with `thru`
    parameters: its `thru` list well formed (`thruOK`), its body making no
    call into through-changing code (where the call changes roots through
    `thru` regions, the lift places no inner call of a `ThruFn`,
    `RSetup.ThruOrReady`), keeping no view of an argument it takes
    (`keeps`: stage 3 sets up no kept view beside a `thru` region), changing
    something through a borrow or calling what does (`Stmt.Thru`: a `thru`
    callee is through-changing, `ThruFn`, so the lift of a call into it adds
    no memory to a borrowed argument, stage 4a), handed views only at the
    parameters of types that hold them, whose regions are sealed in the callee
    (`regionS`, stage 4c: a text; nothing is frozen, `argMemF`), and each
    argument at a `thru` parameter fit (`ThruArgsOK`). -/
def ThruCallOK (P : Prog) (Γ : Ctx) (F : List Var) (fn : Fn) (args : List Var) : Prop :=
  (fn.thruOn ≠ [] → thruOK fn ∧
    (∀ g ∈ fn.body.calls, ThruFn P g → ∃ fg, P[g]? = some fg ∧ fg.thruOn ≠ [] ∧
      (fn.thruPart ≠ [] → fg.thruPart = fg.thruOn)) ∧ fn.keeps = [] ∧ fn.thruPart ⊆ fn.thruOn ∧
    fn.body.Thru P ∧ argMemF Γ fn.params args = []) ∧
    ThruArgsOK Γ F fn args

/-- A callee with no `thru` parameter asks nothing more. -/
theorem ThruCallOK.nil {P : Prog} {Γ : Ctx} {F : List Var} {fn : Fn} {args : List Var}
    (h : fn.thruOn = []) : ThruCallOK P Γ F fn args :=
  ⟨fun hne => absurd h hne, ThruArgsOK.nil h⟩

/-- A call, checked against the callee's summary.  Each argument is live
    and of its parameter's type; one that moves or may change is not frozen
    and reaches the callee through no other argument (§2.1, §2.4). -/
def CallT (P : Prog) (Γ : Ctx) (F : List Var) (f : Nat) (args : List Var) (E : Entry)
    (Γ' : Ctx) : Prop :=
  ∃ fn, P[f]? = some fn ∧ args.length = fn.params.length ∧
    (∀ i (h : i < fn.params.length), ∃ Ea, Γ (args.getD i 0) = some Ea ∧ Ea.live = true ∧
        paramOK fn.params[i].1 fn.params[i].2 Ea ∧
        -- an argument moved or changed is reached by no other argument in
        -- memory; a `sink` by nothing at all; an `inout` argument only by a
        -- name of the parameter's own bound: a closure that changes it as
        -- the callee's own code may (the callee may run it, and its code is
        -- checked against that: §2.11, A2-6a (I))
        (fn.params[i].1.moves = true →
          args.getD i 0 ∉ F ∧ args.getD i 0 ∉ roots (memDeps Ea.vdeps) ∧
          (fn.params[i].1 = .sink → args.getD i 0 ∉ roots Ea.vdeps) ∧
          (∀ b, fn.params[i].1 = .inout b → ∀ d ∈ Ea.vdeps,
            d.root = args.getD i 0 → d.kind.bound = b ∧ b ≠ .none) ∧
          ∀ j < fn.params.length, j ≠ i →
            args.getD j 0 ≠ args.getD i 0 ∧
            args.getD i 0 ∉ roots (memDeps (argE Γ (args.getD j 0)).vdeps) ∧
            (fn.params[i].1 = .sink → args.getD i 0 ∉ roots (argE Γ (args.getD j 0)).vdeps) ∧
            (∀ b, fn.params[i].1 = .inout b → ∀ d ∈ (argE Γ (args.getD j 0)).vdeps,
              d.root = args.getD i 0 → d.kind.bound = b ∧ b ≠ .none)) ∧
        (fn.params[i].1 = .sink ∨ fn.params[i].1 = .inout .replace → NoPin Γ (args.getD i 0))) ∧
    NamesFree Γ F fn.params args ∧ CallDtorSafe Γ fn.params args ∧
    E = callRes Γ fn args ∧ Γ' = callPost Γ fn args ∧
    -- a call into a function that changes elements through a borrow passes
    -- no argument that holds views of memory (Agora #295: `ThruFn`): what
    -- the arguments hold views of is at most a region of the caller's own
    -- signature (AGORA-937), which stands for what the caller's caller
    -- passed, and that is nothing, as this very premise says of that call
    -- (AGORA-937, route U: or it passes views of real memory, changed only
    -- inside its elements, `CallThruOK`)
    (ThruFn P f → (∀ r ∈ callR Γ args, ∃ E, Γ r = some E ∧ E.mode = .region) ∨
      CallThruOK P Γ F fn args ∨
      -- (AGORA-1316, stage 4c: or it changes nothing through what they view,
      -- whose regions are sealed in it, `ThruCallOK`)
      fn.thruOn ≠ []) ∧
    -- AGORA-1316 (A2/THRU_PARAM_DESIGN.md): a callee with `thru`
    -- parameters, and the owners handed to them
    ThruCallOK P Γ F fn args

/-! #### What a direct call writes back (AGORA-1528) -/

/-- The entry of an argument at a part parameter after the call that wrote it
    back (`backS`): a borrow of the root it reached, the way it reached it
    (its index forgotten, as the callee saw it), and what the arguments hold
    by name, which a call's lift gives every borrow of the callee. -/
def backE (Γ : Ctx) (args : List Var) (a : Var) : Entry :=
  ⟨(argE Γ a).ty, .bor, true, ⟨argRootOf Γ a, (argKindOf Γ a).coarse⟩ :: argNames Γ args, argNames Γ args,
    false, false, false, false⟩

/-- The context `Γ1` with each of the bindings `l` set as `e` says. -/
def setAll (e : Var → Entry) : List Var → Ctx → Ctx
  | [], Γ1 => Γ1
  | a :: l, Γ1 => setAll e l (setE Γ1 a (e a))

theorem setAll_of_not {e : Var → Entry} {v : Var} : ∀ {l : List Var} {Γ1 : Ctx}, v ∉ l → setAll e l Γ1 v = Γ1 v
  | [], _, _ => rfl
  | a :: l, Γ1, h => by
    rw [List.mem_cons, not_or] at h
    rw [setAll, setAll_of_not h.2]; simp [setE, upd, h.1]

theorem setAll_of_mem {e : Var → Entry} {v : Var} : ∀ {l : List Var} {Γ1 : Ctx}, v ∈ l →
    setAll e l Γ1 v = some (e v)
  | a :: l, Γ1, h => by
    rw [setAll]
    by_cases hl : v ∈ l
    · exact setAll_of_mem hl
    · rw [setAll_of_not hl]
      rcases List.mem_cons.mp h with rfl | h
      · simp [setE, upd]
      · exact absurd h hl

/-- What holds of a context, and stays where a binding is set, holds after. -/
theorem setAll_ind {e : Var → Entry} {Q : Ctx → Prop} : ∀ {l : List Var} {Γ1 : Ctx}, Q Γ1 →
    (∀ a ∈ l, ∀ Γ2, Q Γ2 → Q (setE Γ2 a (e a))) → Q (setAll e l Γ1)
  | [], _, h, _ => h
  | a :: l, Γ1, h, hs => by
    rw [setAll]
    exact setAll_ind (l := l) (hs a List.mem_cons_self Γ1 h) fun b hb => hs b (List.mem_cons_of_mem _ hb)

/-- The context `Γ1` with each of the arguments `l` written back. -/
def backC (Γ : Ctx) (args : List Var) : List Var → Ctx → Ctx := setAll (backE Γ args)

/-- The arguments a call writes back. -/
def Fn.bkArgs (fn : Fn) (args : List Var) : List Var := fn.thruBk.map fun p => args.getD p 0

theorem Fn.bkArgs_nil {fn : Fn} (h : fn.thruOn = []) (args : List Var) : fn.bkArgs args = [] := by
  simp [Fn.bkArgs, Fn.thruBk_nil h]

theorem backC_of_not {Γ : Ctx} {args : List Var} {v : Var} {l : List Var} {Γ1 : Ctx} (h : v ∉ l) :
    backC Γ args l Γ1 v = Γ1 v := setAll_of_not h

theorem backC_of_mem {Γ : Ctx} {args : List Var} {v : Var} {l : List Var} {Γ1 : Ctx} (h : v ∈ l) :
    backC Γ args l Γ1 v = some (backE Γ args v) := setAll_of_mem h

/-- What holds of a context, and stays where an argument is written back,
    holds after the write-back. -/
theorem backC_ind {Γ : Ctx} {args : List Var} {Q : Ctx → Prop} {l : List Var} {Γ1 : Ctx} (h : Q Γ1)
    (hs : ∀ a ∈ l, ∀ Γ2, Q Γ2 → Q (setE Γ2 a (backE Γ args a))) : Q (backC Γ args l Γ1) := setAll_ind h hs

/-- What a call asks of an argument it writes back: a borrow (an owner is
    lent first), not frozen. (Nothing depends on a borrow: what is reached
    through it depends on its roots, `CtxWF`.) -/
def BackOK (Γ : Ctx) (F : List Var) (fn : Fn) (args : List Var) : Prop :=
  ∀ a ∈ fn.bkArgs args, (argE Γ a).mode = .bor ∧ a ∉ F

theorem BackOK.nil {Γ : Ctx} {F : List Var} {fn : Fn} {args : List Var} (h : fn.thruOn = []) :
    BackOK Γ F fn args := by
  intro a ha; rw [Fn.bkArgs_nil h] at ha; cases ha

/-- A direct call: `CallT`, and the arguments it writes back live again. -/
def CallBT (P : Prog) (Γ : Ctx) (F : List Var) (f : Nat) (args : List Var) (E : Entry) (Γ' : Ctx) : Prop :=
  ∃ fn Γ1, P[f]? = some fn ∧ CallT P Γ F f args E Γ1 ∧ BackOK Γ F fn args ∧
    Γ' = backC Γ args (fn.bkArgs args) Γ1

/-- What is known of an argument a call writes back: a live borrow at a lent
    parameter of its type, which owns memory and holds no view and no
    closure, of a root that is another binding. -/
theorem CallT.bk {P : Prog} {Γ Γ1 : Ctx} {F : List Var} {f : Nat} {args : List Var} {E : Entry} {fn : Fn}
    (hf : P[f]? = some fn) (h : CallT P Γ F f args E Γ1) (hb : BackOK Γ F fn args) {a : Var}
    (ha : a ∈ fn.bkArgs args) :
    ∃ p t Ea Er, p ∈ fn.thruBk ∧ p < fn.params.length ∧ a = args.getD p 0 ∧ a ∈ args ∧ fn.params[p]? = some (.inp, t) ∧
      Γ a = some Ea ∧ Ea.live = true ∧ Ea.mode = .bor ∧ Ea.ty = t ∧ t.owning = true ∧
      t.holdsView = false ∧ t.hasFn = false ∧ Γ (argRootOf Γ a) = some Er ∧ Er.mode.isRoot = true ∧
      argRootOf Γ a ≠ a := by
  obtain ⟨p, hp, rfl⟩ := List.mem_map.mp ha
  obtain ⟨hon, hpt⟩ := Fn.mem_thruBk.mp hp
  obtain ⟨t, ht⟩ := Fn.mem_thruOn hon
  obtain ⟨hlt, hget⟩ := List.getElem?_eq_some_iff.mp ht
  obtain ⟨fn', hf', hlen, hargs, _, _, _, _, _, hthr⟩ := h
  rw [hf] at hf'; cases hf'
  obtain ⟨Ea, hEa, hl, hok, _⟩ := hargs p hlt
  rw [hget] at hok
  have hm : Ea.mode = .bor := by have := (hb _ ha).1; rwa [show argE Γ (args.getD p 0) = Ea by unfold argE; rw [hEa]; rfl] at this
  obtain ⟨hthru, _⟩ := (hthr.1 (List.ne_nil_of_mem hon)).1
  obtain ⟨t', ht', ho, hv, hfn⟩ := hthru p (List.mem_filter.mp hon).1
  rw [ht] at ht'; cases ht'
  obtain ⟨Er, hEr, _, hdo, _⟩ := hthr.2 p hon
  have hrt : Er.mode.isRoot = true := by
    rcases hdo with ⟨hc, _⟩ | ⟨hc, _⟩
    · rcases hc with hc | ⟨b, hc, _⟩ <;> rw [hc] <;> rfl
    · rw [hc]; rfl
  refine ⟨p, t, Ea, Er, hp, hlt, rfl, ?_, ht, hEa, hl, hm, hok, ho, hv, hfn, hEr, hrt, fun he => ?_⟩
  · simp [List.getD, List.getElem?_eq_getElem (hlen ▸ hlt : p < args.length)]
  · rw [he, hEa] at hEr; cases hEr; rw [hm] at hrt; cases hrt

/-- What the arguments hold by name is a dependency by name of one of them. -/
theorem argNames_mem {Γ : Ctx} {args : List Var} {d : Dep} (h : d ∈ argNames Γ args) :
    ∃ a ∈ args, (argE Γ a).ty ≠ .int ∧ d ∈ (argE Γ a).vdeps ∧ d.kind.isName = true := by
  obtain ⟨a, ha, hd⟩ := List.mem_flatMap.mp h
  split at hd
  · cases hd
  · exact ⟨a, ha, by assumption, List.mem_filter.mp hd⟩

/-- Without a part parameter, a direct call is a call. -/
theorem CallT.back {P : Prog} {Γ Γ1 : Ctx} {F : List Var} {f : Nat} {args : List Var} {E : Entry}
    (h : CallT P Γ F f args E Γ1) (hn : ∀ fn, P[f]? = some fn → fn.thruOn = [] := by
      intro _ h; cases h; rfl) : CallBT P Γ F f args E Γ1 := by
  obtain ⟨fn, hf, _⟩ := id h
  exact ⟨fn, Γ1, hf, h, BackOK.nil (hn fn hf), by rw [Fn.bkArgs_nil (hn fn hf)]; rfl⟩

/-- ... nor where no `thru` parameter is a part one. -/
theorem CallT.backWhole {P : Prog} {Γ Γ1 : Ctx} {F : List Var} {f : Nat} {args : List Var} {E : Entry}
    (h : CallT P Γ F f args E Γ1) (hn : ∀ fn, P[f]? = some fn → fn.thruBk = [] := by
      intro _ h; cases h; rfl) : CallBT P Γ F f args E Γ1 := by
  obtain ⟨fn, hf, _⟩ := id h
  have hb : fn.bkArgs args = [] := by simp [Fn.bkArgs, hn fn hf]
  exact ⟨fn, Γ1, hf, h, (fun a ha => by rw [hb] at ha; cases ha), by rw [hb]; rfl⟩

/-- AGORA-937: a call whose arguments hold no views meets `CallT`'s `ThruFn`
    premise, as before regions. -/
theorem callR_regions_of_nil {Γ : Ctx} {args : List Var} (h : callR Γ args = []) :
    ∀ r ∈ callR Γ args, ∃ E, Γ r = some E ∧ E.mode = .region := by
  rw [h]; intro r hr; cases hr

/-- AGORA-937: ... and where no binding is a region (a runtime context,
    `MInv.noRegion`), the premise is the old one: the arguments hold no
    views. -/
theorem callR_nil_of_regions {Γ : Ctx} {args : List Var} (hnr : ∀ v E, Γ v = some E → E.mode ≠ .region)
    (h : ∀ r ∈ callR Γ args, ∃ E, Γ r = some E ∧ E.mode = .region) : callR Γ args = [] :=
  List.eq_nil_of_subset_nil fun r hr => by
    obtain ⟨E, hE, hm⟩ := h r hr
    exact absurd hm (hnr r E hE)

/-! ### Statements -/

/-- A2-drop.3a: the bindings a statement moves before anything else of it
    runs: a head of `letd y f (.var w)`s, which may end in a move into
    another binding, `assign y (.var w)`. A binder that may hold an owned
    value of a destructor type but runs no destructor itself (a call's
    result, `unpair`'s fields, a `sink` parameter) hands the value over this
    way. Nothing runs in between, so nothing can panic or end the value
    first. A `letd`'s scope ends where the binder's does, and runs the
    destructor (`scopeD`) where the binder would (an `unpair` hands its
    fields on in turn, Agora #616); a binding the value is
    assigned to is of the same type, whose own binder answers for it. -/
def Stmt.movedFirst : Stmt → List Var
  | .letd _ _ (.var w) s => w :: s.movedFirst
  | .assign _ (.var w) => [w]
  | .unpair y _ _ _ => [y]   -- (Agora #616: taken apart, its fields handed on in turn)
  | _ => []

/-- Agora #616: a drop glue's tail does nothing but hand values on: each
    to a `letd` (whose frame runs its destructor), or taken apart in turn,
    and at the end the integer result is set.  So taking a struct apart by
    hand (`unpair`) skips no work its glue would do. -/
def Stmt.pureGlue : Stmt → Bool
  | .letd _ _ (.var _) s => s.pureGlue
  | .letd _ _ (.takel _) s => s.pureGlue
  | .letd _ _ (.taker _) s => s.pureGlue
  | .unpair _ _ _ s => s.pureGlue
  | .assign _ (.expr _) => true
  | .skip => true
  | _ => false

/-- A2-drop.3a: the bindings a statement may give a new value (`assign`),
    anywhere in it.  A binding that may own a value of a destructor type
    (or of a struct or an enum holding one) is given none: the old value's
    drop would run no destructor (`DropSlot`).  Its binder says so of its
    scope (`letd`, a call's result, `unpair`'s fields, a `sink` or `inout`
    parameter: `FnOK`); a program replaces such a value by moving it to a
    `letd`, whose scope runs the destructor, and binding the new one. -/
def Stmt.assigns : Stmt → List Var
  | .assign y _ => [y]
  | .seq a b => a.assigns ++ b.assigns
  | .ite _ a b => a.assigns ++ b.assigns
  | .while _ s => s.assigns
  | .letv _ _ s => s.assigns
  | .letcall _ _ _ s => s.assigns
  | .scope _ s => s.assigns
  | .rbind _ s => s.assigns
  | .frozen _ _ s => s.assigns
  | .letrec _ _ s => s.assigns
  | .catchR _ _ s => s.assigns
  | .unpair _ _ _ s => s.assigns
  | .callc _ _ _ _ _ s => s.assigns
  | .letd _ _ _ s => s.assigns
  | .scopeD _ _ s => s.assigns
  | .withLock _ _ s => s.assigns
  | .scopeL _ _ _ s => s.assigns
  | .withElem _ _ _ s => s.assigns
  | .takeB _ _ _ s => s.assigns
  | .callcE _ _ _ _ s => s.assigns
  | .block s => s.assigns
  | .give _ _ _ s => s.assigns
  | .loop s => s.assigns
  | .skip | .push _ _ | .free _ | .panic | .edit _ _ _ | .insert _ _ _ | .exit _ => []

/-- A2-drop.3a: how many times a statement may give `x` a new value on one
    path: a sequence adds, a branch takes the larger, a loop may repeat.  A
    function's result of a destructor type is set at most once (`FnOK`), so
    no value of it is dropped by a second assignment. -/
def Stmt.asgMax (x : Var) : Stmt → Nat
  | .assign y _ => if y = x then 1 else 0
  | .seq a b => a.asgMax x + b.asgMax x
  | .ite _ a b => max (a.asgMax x) (b.asgMax x)
  | .while _ s => 2 * s.asgMax x
  | .letv _ _ s => s.asgMax x
  | .letcall _ _ _ s => s.asgMax x
  | .scope _ s => s.asgMax x
  | .rbind _ s => s.asgMax x
  | .frozen _ _ s => s.asgMax x
  | .letrec _ _ s => s.asgMax x
  | .catchR _ _ s => s.asgMax x
  | .unpair _ _ _ s => s.asgMax x
  | .callc _ _ _ _ _ s => s.asgMax x
  | .letd _ _ _ s => s.asgMax x
  | .scopeD _ _ s => s.asgMax x
  | .withLock _ _ s => s.asgMax x
  | .scopeL _ _ _ s => s.asgMax x
  | .withElem _ _ _ s => s.asgMax x
  | .takeB _ _ _ s => s.asgMax x
  | .callcE _ _ _ _ s => s.asgMax x
  | .block s => s.asgMax x
  | .give _ _ _ s => s.asgMax x
  | .loop s => 2 * s.asgMax x
  | .skip | .push _ _ | .free _ | .panic | .edit _ _ _ | .insert _ _ _ | .exit _ => 0

/-! ### Functions -/

/-- What a closure a function is handed may change by name, as far as the
    function can tell: any of its own view-free `inout` parameters (a
    closure captures a binding `inout` only when it holds no views,
    `CapsOK`; the caller may hand it one of them captured).  A closure-typed
    borrowed parameter holds them all by name, so running it, or handing it
    on, ends their views and is checked against them (A2-6a (I), the h285
    rule in the calculus); the call replaces these symbolic names by the
    closure's own. -/
def symNames (ps : List (PMode × Ty)) : List Dep :=
  (List.range ps.length).filterMap fun i =>
    match (ps[i]? : Option (PMode × Ty)) with
    | some (PMode.inout b, t) =>
      if t.holdsView = false ∧ b ≠ .none ∧ b ≠ .replace then some ⟨i, Kind.name b t⟩ else none
    | _ => none

theorem mem_symNames {ps : List (PMode × Ty)} {w : Var} {b : Eff} {t : Ty} :
    (⟨w, .name b t⟩ : Dep) ∈ symNames ps ↔
      ps[w]? = some (.inout b, t) ∧ t.holdsView = false ∧ b ≠ .none ∧ b ≠ .replace := by
  unfold symNames
  simp only [List.mem_filterMap, List.mem_range]
  constructor
  · rintro ⟨i, hi, hf⟩
    split at hf
    · rename_i b' t' hp
      split at hf
      · simp only [Option.some.injEq, Dep.mk.injEq, Kind.name.injEq] at hf
        obtain ⟨rfl, rfl, rfl⟩ := hf
        exact ⟨hp, by assumption⟩
      · cases hf
    · cases hf
  · rintro ⟨hp, hc⟩
    refine ⟨w, (List.getElem?_eq_some_iff.mp hp).1, ?_⟩
    rw [hp]; simp [hc]

theorem mem_symNames' {ps : List (PMode × Ty)} {d : Dep} (hd : d ∈ symNames ps) :
    ∃ w b t, d = ⟨w, .name b t⟩ ∧ ps[w]? = some (.inout b, t) ∧ t.holdsView = false ∧
      b ≠ .none ∧ b ≠ .replace := by
  unfold symNames at hd
  simp only [List.mem_filterMap, List.mem_range] at hd
  obtain ⟨i, _, hf⟩ := hd
  split at hf
  · rename_i b t hp
    split at hf
    · simp only [Option.some.injEq] at hf; subst hf
      exact ⟨i, b, t, rfl, hp, by assumption⟩
    · cases hf
  · cases hf

theorem elem_holdsView (t : Ty) : t.elem.holdsView = t.holdsView := by
  cases t <;> rfl

theorem hasFn_holdsView {t : Ty} (h : t.hasFn = true) : t.holdsView = true := by
  induction t with
  | int => cases h
  | vec t ih => exact ih h
  | slice _ _ => rfl
  | prod a b iha ihb =>
    simp only [Ty.hasFn, Bool.or_eq_true] at h
    simp only [Ty.holdsView, Bool.or_eq_true]
    exact h.imp iha ihb
  | sum a b iha ihb =>
    simp only [Ty.hasFn, Bool.or_eq_true] at h
    simp only [Ty.holdsView, Bool.or_eq_true]
    exact h.imp iha ihb
  | fn _ q => cases q <;> simp_all [Ty.hasFn, Ty.holdsView]
  | arc t _ => cases h
  | lk t ih => exact ih h
  | cell t ih => exact ih h
  | dtor _ t ih => exact ih h
  | rguard t ih => exact ih h
  | mus a b iha ihb =>
    simp only [Ty.hasFn, Bool.or_eq_true] at h
    simp only [Ty.holdsView, Bool.or_eq_true]
    exact h.imp iha ihb
  | mup a b iha ihb =>
    simp only [Ty.hasFn, Bool.or_eq_true] at h
    simp only [Ty.holdsView, Bool.or_eq_true]
    exact h.imp iha ihb
  | rv => cases h

/-- A3.5b: the environment of a Send closure (its type's `q` is not `any`)
    holds no view, so no closure that holds bindings by name, and the closure
    captures nothing by name. -/
theorem Cross.Fits.send {q : Cross} {te : Ty} {cs : List (Var × PMode × Ty)} (h : q.Fits te cs)
    (hq : q.views = false) : te.holdsView = false ∧ te.hasFn = false ∧ cs = [] := by
  obtain ⟨hv, hc⟩ := h.1 hq
  refine ⟨hv, ?_, hc⟩
  cases hf : te.hasFn
  · rfl
  · rw [hasFn_holdsView hf] at hv; cases hv

/-- AGORA-1319: a `lent` environment holds no closure that captures by name. -/
theorem Ty.lentEnv_noFn {t : Ty} (h : t.lentEnv = true) : t.hasFn = false := by
  induction t with
  | prod a b iha ihb =>
    simp only [Ty.lentEnv, Bool.and_eq_true] at h
    simp only [Ty.hasFn, iha h.1, ihb h.2, Bool.or_self]
  | sum a b iha ihb =>
    simp only [Ty.lentEnv, Bool.and_eq_true] at h
    simp only [Ty.hasFn, iha h.1, ihb h.2, Bool.or_self]
  | slice t ih => simp only [Ty.lentEnv] at h; simp only [Ty.hasFn]; exact ih h
  | fn _ q => cases q <;> simp_all [Ty.lentEnv, Ty.hasFn]
  | _ => simp_all [Ty.lentEnv, Ty.hasFn]

/-- A3.5b, AGORA-1319: a closure whose type holds no closure that captures
    by name (a Send one's, or a `lent` one's) captures nothing by name, and
    its environment holds no such closure. -/
theorem Cross.Fits.noFn {q : Cross} {te : Ty} {cs : List (Var × PMode × Ty)} {ms : List Nat}
    (h : q.Fits te cs) (hf : (Ty.fn ms q).hasFn = false) : te.hasFn = false ∧ cs = [] := by
  cases q with
  | any => simp [Ty.hasFn] at hf
  | lent => exact ⟨Ty.lentEnv_noFn h.lent, h.lent_cs⟩
  | _ => obtain ⟨_, h2, h3⟩ := h.send rfl; exact ⟨h2, h3⟩

/-- A3.5b: an environment that may hold views is a closure's whose type says
    it may. -/
theorem Cross.Fits.holdsView {q : Cross} {te : Ty} {cs : List (Var × PMode × Ty)} {ms : List Nat}
    (h : q.Fits te cs) (hv : te.holdsView = true) : (Ty.fn ms q).holdsView = true := by
  cases q with
  | any => rfl
  | lent => rfl
  | _ => rw [(h.1 rfl).1] at hv; cases hv

/-- What the environment is valid through keeps every memory dependency:
    it leaves out names only (AGORA-1095: a package that captures nothing by
    name may still leave out a name that replaces its binding). -/
@[simp] theorem envDeps_memDeps (cs : List (Var × PMode × Ty)) (H : List Dep) :
    envDeps cs (memDeps H) = memDeps H := by
  unfold envDeps memDeps
  rw [List.filter_filter]
  congr 1; funext d
  cases hk : d.kind <;> simp [ownWriter, Kind.bound, Kind.isName, hk]

@[simp] theorem memDeps_envDeps (cs : List (Var × PMode × Ty)) (H : List Dep) :
    memDeps (envDeps cs H) = memDeps H := by
  unfold envDeps memDeps
  rw [List.filter_filter]
  congr 1; funext d
  cases hk : d.kind <;> simp [ownWriter, Kind.bound, Kind.isName, hk]

/-- A parameter's entry: a borrowed one depends on nothing the callee can
    see; every parameter whose type may hold a closure holds the symbolic
    names (what it was handed may change any `inout` parameter). -/
def paramE (ps : List (PMode × Ty)) : PMode × Ty → Entry
  | (.inp, t) => ⟨t, .rootb, true, [], if t.hasFn then symNames ps else [], false, false, false, false⟩
  | (.inout b, t) => ⟨t, .inout b, true, [], if t.hasFn then symNames ps else [], false, false, false, false⟩
  | (.sink, t) => ⟨t, .own, true, [], if t.hasFn then symNames ps else [], false, false, false, false⟩

/-- A lent (`.inp`) parameter. -/
def PMode.isInp : PMode → Bool
  | .inp => true
  | _ => false

/-- AGORA-937 (turn-on 3): `r` is a region's index: `π p = fn.nvars + p` of
    a regioned parameter `p` (the call's `isPi`, `callS_isPi`). -/
def isRegionIdx (fn : Fn) (r : Nat) : Bool :=
  decide (fn.nvars ≤ r) &&
    (if h : r - fn.nvars < fn.params.length then
      -- (AGORA-1316: or a `thru` parameter's, A2/THRU_PARAM_DESIGN.md)
      regioned fn.params[r - fn.nvars] || fn.thruOn.contains (r - fn.nvars) else false)

/-- AGORA-1316 (stage 3): a region a view may leave the call through, in
    the callee's result or an `inout` parameter: a parameter's that is no
    `thru` one (a `thru` region stands for the argument itself, which the
    caller's view of the result, `callRes`, does not record). -/
def isOutRegion (fn : Fn) (r : Nat) : Bool :=
  isRegionIdx fn r && !fn.thruOn.contains (r - fn.nvars)

/-- AGORA-1316 (stage 4c): a region a view may leave the call through in the
    result: a text's only for a result that may reach one (`resArgs`). -/
def isResRegion (fn : Fn) (r : Nat) : Bool :=
  isOutRegion fn r && !(fn.textAt (r - fn.nvars) &&
    (fn.resFree && !fn.lendsAt (r - fn.nvars)))

theorem isResRegion.out {fn : Fn} {r : Nat} (h : isResRegion fn r = true) : isOutRegion fn r = true := by
  unfold isResRegion at h; simp only [Bool.and_eq_true] at h; exact h.1

/-- ... every region there is, where the result may reach a text's. -/
theorem isResRegion_eq {fn : Fn} (hf : fn.resFree = false) (r : Nat) : isResRegion fn r = isOutRegion fn r := by
  simp [isResRegion, hf]

theorem isOutRegion.of_nil {fn : Fn} {r : Nat} {Q : Prop} (h : fn.thruOn = []) :
    isRegionIdx fn r = true ∨ Q → isOutRegion fn r = true ∨ Q := by
  unfold isOutRegion; rw [h]; simp

theorem isOutRegion.reg {fn : Fn} {r : Nat} (h : isOutRegion fn r = true) : isRegionIdx fn r = true := by
  unfold isOutRegion at h; simp only [Bool.and_eq_true] at h; exact h.1

theorem isOutRegion_nil {fn : Fn} (h : fn.thruOn = []) (r : Nat) : isOutRegion fn r = isRegionIdx fn r := by
  simp [isOutRegion, h]

theorem isRegionIdx_iff {fn : Fn} {r : Nat} :
    isRegionIdx fn r = true ↔
      fn.nvars ≤ r ∧ ∃ h : r - fn.nvars < fn.params.length,
        regioned fn.params[r - fn.nvars] = true ∨ r - fn.nvars ∈ fn.thruOn := by
  unfold isRegionIdx
  by_cases h : r - fn.nvars < fn.params.length
  · simp [h]
  · simp [h]

/-- Without `thru` parameters, the regions of view-holding parameters. -/
theorem isRegionIdx_iff_nil {fn : Fn} {r : Nat} (ht : fn.thruOn = []) :
    isRegionIdx fn r = true ↔
      fn.nvars ≤ r ∧ ∃ h : r - fn.nvars < fn.params.length, regioned fn.params[r - fn.nvars] = true := by
  rw [isRegionIdx_iff, ht]; simp

/-- ... so a region's index is past every parameter's (`fn.params.length <
    fn.nvars`, `FnOK`). -/
theorem isRegionIdx_ge {fn : Fn} {r : Nat} (h : isRegionIdx fn r = true) : fn.nvars ≤ r :=
  (isRegionIdx_iff.mp h).1

theorem isRegionIdx_lt {fn : Fn} {r : Nat} (h : isRegionIdx fn r = true) : r - fn.nvars < fn.params.length :=
  (isRegionIdx_iff.mp h).2.1

/-- ... its entry: a root of the callee's typing only, holding nothing, never
    live and never named by the body. -/
def regionE : Entry := ⟨.int, .region, false, [], [], false, false, false, false⟩

/-- AGORA-1316 (stage 4c): ... sealed: an ordinary region in a function with
    `thru` parameters. Of a type that is no `.int` (an ordinary region's) and
    not owning (a `thru` one's), so no change goes through it (`ThruCanDo`):
    the call may hand the parameter views of memory it does not let the
    callee change. -/
def regionS : Entry := ⟨.slice .int, .region, false, [], [], false, false, false, false⟩

/-- ... and its parameter holds it, by its handle (AGORA-937 3d: `.self`,
    so that the lift, composing kinds, gives back each dependency of the
    argument's in its own way, `comp a .self = a`; a `.view` here turned
    an argument's `.self` into a `.view`). A kill spares a handle where it
    spares a view (`Eff.kills_self_of_view`). -/
def regionP (fn : Fn) (v : Nat) (E : Entry) : Entry :=
  if h : v < fn.params.length then
    (if regioned fn.params[v] then { E with held := ⟨fn.nvars + v, .self⟩ :: E.held } else E)
  else E

@[simp] theorem regionP_ty (fn : Fn) (v : Nat) (E : Entry) : (regionP fn v E).ty = E.ty := by
  unfold regionP; split <;> (try split) <;> rfl
@[simp] theorem regionP_mode (fn : Fn) (v : Nat) (E : Entry) : (regionP fn v E).mode = E.mode := by
  unfold regionP; split <;> (try split) <;> rfl
@[simp] theorem regionP_live (fn : Fn) (v : Nat) (E : Entry) : (regionP fn v E).live = E.live := by
  unfold regionP; split <;> (try split) <;> rfl
@[simp] theorem regionP_path (fn : Fn) (v : Nat) (E : Entry) : (regionP fn v E).path = E.path := by
  unfold regionP; split <;> (try split) <;> rfl
@[simp] theorem regionP_dtor (fn : Fn) (v : Nat) (E : Entry) : (regionP fn v E).dtor = E.dtor := by
  unfold regionP; split <;> (try split) <;> rfl
@[simp] theorem regionP_dbind (fn : Fn) (v : Nat) (E : Entry) : (regionP fn v E).dbind = E.dbind := by
  unfold regionP; split <;> (try split) <;> rfl
@[simp] theorem regionP_fresh (fn : Fn) (v : Nat) (E : Entry) : (regionP fn v E).fresh = E.fresh := by
  unfold regionP; split <;> (try split) <;> rfl
@[simp] theorem regionP_heldFresh (fn : Fn) (v : Nat) (E : Entry) :
    (regionP fn v E).heldFresh = E.heldFresh := by
  unfold regionP; split <;> (try split) <;> rfl

/-- The callee's own view of its parameters: they depend on nothing it can
    see, but a closure it is handed, which may change its `inout`
    parameters.  The result slot starts empty. -/
def sigCtx (fn : Fn) : Ctx := fun v =>
  if h : v < fn.params.length then some (regionP fn v (paramE fn.params fn.params[v]))
  else if v = fn.params.length then some ⟨fn.resTy, resMode fn, false, [], [], false, false, false, false⟩
  else if isRegionIdx fn v then some regionE
  else none

/-- AGORA-1316: the callee's view of its parameters, with each `thru`
    parameter a live borrow of its region by its handle, and that region an
    entry of the parameter's own type. An ordinary region is sealed there
    (`regionS`). Without `thru` parameters, `sigCtx`. -/
def sigCtxT (fn : Fn) : Ctx :=
  if fn.thruOn = [] then sigCtx fn else fun v =>
  if h : v < fn.params.length then
    (if fn.thruOn.contains v then
      some ⟨fn.params[v].2, .bor, true, [⟨fn.nvars + v, .self⟩], [], false, false, false, false⟩
    else sigCtx fn v)
  else if h' : fn.nvars ≤ v ∧ v - fn.nvars < fn.params.length then
    (if fn.thruOn.contains (v - fn.nvars) then
      some ⟨(fn.params[v - fn.nvars]'h'.2).2, .region, false, [], [], false, false, false, false⟩
    else if isRegionIdx fn v then some regionS else none)
  else sigCtx fn v

theorem sigCtxT_nil {fn : Fn} (h : fn.thruOn = []) : sigCtxT fn = sigCtx fn := by
  unfold sigCtxT; simp [h]

/-- AGORA-1174: the index of the ghost view of a kept parameter `j`: above
    every body variable (`fn.nvars`) and every parameter's region. -/
def keepIdx (fn : Fn) (j : Nat) : Var := fn.nvars + fn.params.length + j

/-- ... the ghost: a live view of the parameter's buffer, as a caller's
    `slice_from_vec` view of the argument is (`RhsT.view`), fresh and
    held-fresh: it reaches only the buffer the parameter owns, so a call's
    lift adds nothing the arguments hold (`RSetup.liftE`). -/
def ghostE (u : Ty) (j : Var) : Entry := ⟨.slice u, .bor, true, [⟨j, .view⟩], [], false, false, true, true⟩

/-- ... and the callee's view of its parameters with the ghost beside them.
    The body never names it; only the typing's kills and re-roots move it. -/
def sigCtxK (fn : Fn) (j : Nat) (u : Ty) : Ctx := upd (sigCtx fn) (keepIdx fn j) (some (ghostE u j))

/-- AGORA-937: a signature with no regioned parameter binds what it bound
    before regions: its parameters, plainly, and its result slot. -/
theorem sigCtx_noRegion {fn : Fn} (hpl : fn.params.all (fun pt => !regioned pt) = true)
    (ht : fn.thruOn = []) :
    sigCtx fn = fun v => if h : v < fn.params.length then some (paramE fn.params fn.params[v])
      else if v = fn.params.length then some ⟨fn.resTy, resMode fn, false, [], [], false, false, false, false⟩
      else none := by
  funext v
  have hr : ∀ (i : Nat) (h : i < fn.params.length), regioned fn.params[i] = false := fun i h => by
    have := List.all_eq_true.mp hpl _ (List.getElem_mem h)
    simpa using this
  unfold sigCtx
  by_cases h1 : v < fn.params.length
  · simp [h1, regionP, hr]
  · by_cases h2 : v = fn.params.length
    · simp [h2]
    · have h3 : isRegionIdx fn v = false := by
        unfold isRegionIdx
        by_cases h4 : v - fn.nvars < fn.params.length
        · simp [h4, hr, ht]
        · simp [h4]
      simp [h1, h2, h3]

/-- Agora #909: a function's signature binds nothing fresh. -/
theorem sigCtx_freshOK (fn : Fn) : FreshOK (sigCtx fn) := by
  refine FreshOK.of_none fun v E hv => ?_
  unfold sigCtx at hv
  split at hv
  · simp only [Option.some.injEq] at hv; subst hv
    rw [regionP_fresh]; unfold paramE; split <;> (try split) <;> rfl
  · split at hv
    · simp only [Option.some.injEq] at hv; subst hv; rfl
    · split at hv
      · simp only [Option.some.injEq] at hv; subst hv; rfl
      · cases hv

/-- A summary pair names a parameter the caller still has after the call. -/
def lendable (fn : Fn) (j : Nat) : Prop :=
  ∃ h : j < fn.params.length, fn.params[j].1 = .inp ∨ ∃ b, fn.params[j].1 = .inout b

/-- An `inout` argument is the binding that owns the value — an owner, or
    an `inout` parameter of the caller's — of any owning type (a `Vec`, a
    struct, an enum, a closure).  A borrow of it, or a second name for a
    parameter (`: ~ c p`, a borrow in the calculus), is never passed: the
    callee may replace what is there (h295: a copy of a parameter passed
    `inout` to a function that replaced one of its fields). -/
theorem paramOK_inout {b : Eff} {t : Ty} {E : Entry} (h : paramOK (.inout b) t E) :
    (E.mode = .own ∨ ∃ b', E.mode = .inout b' ∧ b.le b') ∧ t.owning = true := by
  obtain ⟨_, hc, ho⟩ := h
  exact ⟨hc, ho⟩

/-- A summary pair names a kind its parameter's type can carry: what depends
    on an `inout` parameter that has no handle of its own (a struct, an enum,
    a closure: its value is inline) depends on it inside, never on a handle
    (`derive` makes a `.self` dependency on such a root a view). -/
def kindFits (fn : Fn) (j : Nat) (k : Kind) : Prop :=
  (∀ b t, fn.params[j]? = some (.inout b, t) → rootKind t k = k) ∧
  -- AGORA-374: a summary names no element index (a parameter is no owned
  -- root, which is what such a dependency is on)
  k.isIdx = false

/-- Every variable a statement names (binders included). -/

def Rhs.vars : Rhs → List Var
  | .expr e => e.vars
  | .new _ => []
  | .slit _ => []
  | .lent _ y z => [y, z]
  | .undef _ => []
  | .var y => [y]
  | .borrow y => [y]
  | .at y i => y :: i.vars
  | .view y => [y]
  | .sat y i => y :: i.vars
  | .pop y => [y]
  | .remove y i => y :: i.vars
  | .pair y z => [y, z]
  | .fst y => [y]
  | .snd y => [y]
  | .field _ y => [y]
  | .inl y _ => [y]
  | .inr _ y => [y]
  | .getl y => [y]
  | .getr y => [y]
  | .takel y => [y]
  | .taker y => [y]
  | .fold y _ => [y]
  | .pack _ _ _ y cs => y :: cs.map (·.1)
  | .arcNew _ y => [y]
  | .arcClone a => [a]
  | .dup y => [y]
  | .arcGet a => [a]
  | .lockNew _ y => [y]
  | .lockClone a => [a]
  | .rwRead a => [a]
  | .rwTryRead a => [a]
  | .rwTryWrite a => [a]
  | .atomic _ a e1 e2 => a :: e1.vars ++ e2.vars
  | .chanSend a y => [a, y]
  | .chanRecv _ a => [a]
  | .chanClose a => [a]
  | .cellNew _ y => [y]
  | .cellClone a => [a]
  | .glob _ _ => []
  | .lockTake a => [a]
  | .lockRestore a y => [a, y]
  | .take y => [y]
  | .splitOff y i => y :: i.vars

@[simp] theorem Rhs.mem_kpair_vars {w y z : Var} {sw : Bool} :
    w ∈ (Rhs.kpair sw y z).vars ↔ w = y ∨ w = z := by
  cases sw <;> simp [Rhs.kpair, Rhs.vars, or_comm]

theorem Rhs.movesFrom_vars {r : Rhs} {y : Var} (h : r.movesFrom = some y) : y ∈ r.vars := by
  cases r <;> simp [Rhs.movesFrom] at h <;> subst h <;> simp [Rhs.vars]

def Stmt.vars : Stmt → List Var
  | .skip => []
  | .seq a b => a.vars ++ b.vars
  | .letv x r s => x :: r.vars ++ s.vars
  | .letcall x _ args s => x :: args ++ s.vars
  | .assign x r => x :: r.vars
  | .ite c a b => c.vars ++ a.vars ++ b.vars
  | .while c s => c.vars ++ s.vars
  | .push x y => [x, y]
  | .free x => [x]
  | .scope x s => x :: s.vars
  | .rbind p s => p :: s.vars
  | .frozen z _ s => z ++ s.vars
  | .panic => []
  | .letrec x _ s => x :: s.vars
  | .catchR x _ s => x :: s.vars
  | .unpair y x z s => y :: x :: z :: s.vars
  | .callc x c _ _ zs s => x :: c :: zs ++ s.vars
  | .letd x _ r s => x :: r.vars ++ s.vars
  | .scopeD x _ s => x :: s.vars
  | .edit _ x op => x :: op.vars
  | .withLock a x s => x :: a :: s.vars
  | .scopeL _ _ x s => x :: s.vars
  | .insert x i y => x :: y :: i.vars
  | .withElem v i x s => x :: v :: i.vars ++ s.vars
  | .callcE x c _ zs s => x :: c :: zs ++ s.vars
  | .block s => s.vars
  | .give v _ x s => x :: v :: s.vars
  | .exit _ => []
  | .loop s => s.vars
  | .takeB x i y s => y :: x :: i.vars ++ s.vars

theorem Expr.vars_rename (ρ : Var → Var) (e : Expr) : (e.rename ρ).vars = e.vars.map ρ := by
  induction e <;> simp_all [Expr.rename, Expr.vars]

theorem Rhs.vars_rename (ρ : Var → Var) (r : Rhs) : (r.rename ρ).vars = r.vars.map ρ := by
  cases r <;> simp [Rhs.rename, Rhs.vars, Expr.vars_rename]

theorem Edit.vars_rename (ρ : Var → Var) (op : Edit) : (op.rename ρ).vars = op.vars.map ρ := by
  cases op <;> simp [Edit.rename, Edit.vars, Expr.vars_rename]

theorem Stmt.vars_rename (ρ : Var → Var) (s : Stmt) : (s.rename ρ).vars = s.vars.map ρ := by
  induction s <;> simp_all [Stmt.rename, Stmt.vars, Rhs.vars_rename, Expr.vars_rename, Edit.vars_rename]



end A2
