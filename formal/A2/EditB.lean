module

public import A2.TypingFacts
public import A2.NumEq

@[expose] public section

/-! A2 — a change of elements through a borrow (Agora #295, `StmtT.editB`).

The step rewrites the node a borrow `x` names in place, at any depth of its
owner's tree (`NodeOf`, `Repl`). The owner is the root of one of `x`'s memory
dependencies (`MInv.thru_owner`); the typing cannot tell which, so it changes
every memory root of `x`'s path (`killThru`). The proof here follows that:

* the owner's change of memory, by its effect: `.realloc` for a push through a
  copy of a same-typed root's handle, which is the root's own push
  (`MInv.edit_grow`, from `push_grow`), `.drop` otherwise (`MInv.edit_drop`,
  from `MInv.change` with `HeapOK.editPush` / `HeapOK.editTrunc` /
  `HeapOK.editSet`, `NewSlot.edit` and `deep_self_hkeep`; an element set
  out of range rewrites the node to itself and frees what it was handed,
  `HeapOK.freeV`);
* every other root of the path only ends what depends on it
  (`MInv.kill_more`), and kills are absorbed (`killNames_absorb`);
* `x` itself is set back live: its node keeps its cell where it was
  (`editB_hrefAt`, `MInv.reset`; `MInv.editB_rest` puts these together);
* A3.1: the blocks are as they were, and the new node's shares are the old
  node's (`MInv.thru_owner`) or the value's moved in (`Pushed.sh`), so the
  owner's rewritten tree keeps its shares naming blocks (`SharesIn.repl`).

* a number written over a number (`Edit.numSet`, AGORA-2105) ends nothing at
  any root: the store after it differs from the one before in numbers alone,
  and is valid for the same context (`MInv.sim`, `NumEq.lean`).

## View-holding elements (`StmtT.editBV`, `EditBV.lean`)

`editB` takes elements that hold no views. Its sibling `StmtT.editBV` takes
elements that hold views but no closure (`t.holdsView`, `t.hasFn = false`):
a slice, a struct or enum holding one, a `Vec` of them. A push or an element
set through `x` may then store a view, valid through what the stored value
depends on in memory (`memDeps D`, as `PushArg` takes it); a truncation
stores nothing and is typed too.

* What the rule does. Each memory root of `x`'s path holds `memDeps D` too,
  if its type holds views (`holdThru`, by `ownHeld`), and so does `x`. Each
  root ends what its effect ends with views among its elements if its type
  holds them (`killThruV`; `killThru`'s kills plus the borrows of the root's
  whole handle, as `StmtT.push`'s `kill .realloc t.holdsView`). Beyond
  `ThruOK`, `ThruV` asks of each root that this effect ends no view a
  destructor reads (`DtorSafe` with views), that `letd` did not make it (a
  destructor binding gains no view, as `push` asks), and that it is no root
  of what is stored (no tree views itself, `SelfFree`).
* Why the roots get the deps. The invariant asks every live owner's tree to
  have each of its views valid through what the owner holds (`SlotOK`'s
  `ViewsOK _ E.ty T E.held`; `ArmOK` for a `letd` binding), and a borrow's
  node through what the borrow holds (`HrefAt`). The changed node lies in
  the tree of one memory root of the path (`MInv.thru_owner`), which the
  typing cannot tell apart, so every root holds the view's source, as
  nurlc's `__bck_store_owners` does (`rules/t292.md`, `rules/t414.md`). A
  root that holds no views cannot own the node (`WFv.node_holdsView`), so
  `ownHeld` leaves it alone, and a binding held by name, which holds no
  views, stays as it was. The borrows of a root's whole handle do not hold
  the new view, so they end; the borrow `x` holds it and stays live.
* What is still not typed. A closure stored through a borrow (`t.hasFn`: a
  package enclosing the node would capture by name what the closure does,
  `PkgsOK`); a pop or remove through a borrow of such an element (one
  that owns memory and holds no views is `Stmt.takeB`, `A2/TakeB.lean`);
  a change through a borrow inside a closure's or a destructor's code (`Implements`, `DtorOK`) or in a callee handed
  views (`StmtT.ren`'s `S.R = []`), as for `editB`; and a root that is a
  `letd` binding, a borrowed parameter or reached through a share.
* Probes. The five probes mapped to `StmtT.editB` (`field_arg_*_then_set`,
  `element_or_whole_copy_by_arm_after_clear`,
  `field_viewer_of_an_element_after_clear_through_a_borrow`) store no view:
  `editB` types them as before. The agora #292 / #414 probes mapped to
  `PushArg | A1` whose container is a borrow (an element borrow, a field
  viewer, a field viewer of an element, an identity copy, a binding of a
  join of names, a loop's element borrow) are the shape `editBV` types: the
  owner holds the view, so a read through it after the source ends is
  rejected; their `// map:` lines (outside `formal/`) can now name it.
  Open holes #395 (a store through a borrow #292 does not follow to its
  owner) and #454 (a callee storing a view through an element of its
  parameter) are therefore nurlc bugs where A2 types the shape: the
  container bound to a name first (an element borrow, an option payload
  cursor), or a callee's parameter that allows the change (`inout`, whose
  summary then holds the view, `FnOK`'s `outHolds`). Their closure forms
  (inside a closure, `vec_each`) stay outside A2.

## A view stored into a plain parameter's elements (Agora #391, #454)

* Typed: #454's plain-parameter form. A function that changes the elements
  of a plain parameter's elements through an element borrow reads as an
  `inout drop` parameter (RULES.md's first reading: `drop` is
  `Edit.effAt`'s effect on a root reached `.inner`). `fill`'s
  `~ e vv { ( vec_push [s] e x ) }` is then `editBV` rooted at `vv`, its
  summary holds `(vv, x, .view)` (`FnOK`'s `outHolds`), and the caller's
  `vv`, handed over `inout`, holds the view (`callPostAux`'s `outHeld`),
  so a read of it after `loc` ends is refused. As for every `ThruFn`
  callee, the call passes no argument that already holds views (`CallT`).
* Why a change rooted at a borrowed parameter (`.rootb`) is not typed. #391
  hands an element (`( vec_at vv 0 )`, or a local bound from it) to `f`'s
  changed `Vec` parameter. Inside a call, what a borrowed parameter reaches
  is frozen: its entry depends on its argument's owners (`callPe`), each
  lent out for the call (`pe_Fc`, `WrapCond`, `Inv.rbindIn`), and every step
  keeps a lent-out slot as it was (`Frz`, which `recover`'s `CatchOK` relies
  on; `rootb_anchor` and `rootKeep_frame` follow the same owners). A change
  through the parameter rewrites one of those owners' trees. Reading the
  parameter as `inout` does not help either: the call renames an `inout`
  parameter to its argument (`callRen`) and lifts it as an owner
  (`RSetup.liftE`), but a borrow's slot is a borrowed one.
* Typed (A2-elem): #391, read as handing the element over
  (`StmtT.withElem`, `A2/Elem.lean`). A call that hands a changed plain or
  `inout` parameter an element, `( f … ( vec_at vv i ) … )`, reads as
  `withElem vv i x (call f … x …)`: element `i` moves out of `vv` into the
  owner `x`, the call takes `x` `inout` (a plain parameter it changes reads
  as `inout b`, RULES.md's first reading: `realloc` for #391's push), and
  `x`'s value goes back in at `i` after it. (RULES.md's table of readings
  gains this row when nurlc reads the call so.)
  - The semantics. `Step.withElem` moves element `n` out of `vv`'s tree
    into `x` (`es.take n ++ es.drop (n + 1)`; out of range it panics, as
    `vec_at` does), and the body runs as `scope x (s; insert vv n x)`.
    `Stmt.insert` puts `x`'s value back at index `n`. A panic in the body
    drops `x` with its scope (`scopeP`), not back into `vv`: `panic_unwind`
    keeps every slot outside the frames it leaves, and nothing reads `vv`
    again before its own frame drops it (no `recover` frame lies between,
    since `vv` is not lent out, and no destructor views it), so the
    element is freed either way, as the runtime frees it with `vv`.
  - The typing. `x` gets the entry `vec_pop vv` hands over (`RhsT.pop`'s
    `popE`: owned, holding what `vv` holds). The give-back is typed as
    `vec_push vv x` (`StmtT.insert` from `StmtT.push`): `vv` holds what `x`
    holds at the body's end (`ownHeld`). For #391, `f`'s push of
    `( string_data src )` into its `inout` parameter makes `x` hold `src`
    (`callPostAux`'s `outHeld`), and the give-back makes `vv` hold it, so a
    read of `vv`'s element after `src` ends is refused.
  - The proof. The invariant does not see the order of an owner's
    elements (`MInv.perm`, `HeapOK.perm`, `Covers.perm`): the check-out is
    the pop of the element moved to the end (`elem_pres`), and the
    give-back the push moved to its index (preservation's `insert` case,
    from the push's).
  - Faithful to the runtime, which passes a pointer to the element in
    place (A3.2's check-out premises, for an element): `vv` is an owner
    that is not lent out; what depends on it ends at the check-out
    (`kill .replace false vv`: a borrow of `vv`, of its buffer or of an
    element could read the element the body changes through `x`, and a
    closure that holds `vv` by name could reach it), so no borrowed
    parameter may change it by name (`NoPin`) and no destructor views it
    (`DtorSafe`); the body does not name `vv` (`vv ∉ s.vars`); and `x`
    holds a `t` again at the body's end (the push's premises).
  - nurlc's reading. A local bound from the element (`: e ( vec_at vv i )`,
    then `( f … e … )`) reads the same way: `e` ends at the hand-over, and
    a use after the call is a new `vec_at vv i`. A call whose result is
    kept reads with the result moved out to a binding made before it, and a
    result that borrows the element ends with it. nurlc must then record
    that `vv` holds what the callee stores into its parameter (its
    `outHolds`), which is #391's fix.
* Still not typed:
  - an element of an `inout` parameter (a callee handing on its
    parameter's element): `withElem` takes an owner, since the caller's
    frame may hold the argument by name, which `kill .replace` would end
    too (`Allowed`); an element of a borrowed parameter, or one reached
    through a borrow (a nested element is typed by nesting, on the owner
    `x`);
  - a call that names `vv` in another argument (`( f vv ( vec_at vv 0 ) )`):
    the runtime aliases the two;
  - a borrow other than an element handed to the changed parameter (#391's
    "or a borrow": a cursor of a whole `Vec`, a field viewer), and a struct
    field handed over;
  - as for A3.2's `put`, that the give-back finds `vv` as the check-out
    left it is argued, not proven: `insert` puts the element at index `n`
    of whatever `vv` holds (at its end if it is shorter). -/

namespace A2

/-! ### Kills only end entries, in any order, once -/

/-- `killNames` only ends entries. -/
theorem killNames_entry {Γ : Ctx} : ∀ (ds : List Dep) {v : Var} {E : Entry}, Γ v = some E →
    ∃ E', A2.killNames ds Γ v = some E' ∧ (E' = E ∨ E' = { E with live := false })
  | [], _, E, hv => ⟨E, hv, Or.inl rfl⟩
  | d :: ds, v, E, hv => by
    obtain ⟨E1, h1, hE1⟩ := killNames_entry ds hv
    refine ⟨killE d.kind.bound false d.root E1, by
      show (A2.killNames ds Γ v).map _ = _; rw [h1]; rfl, ?_⟩
    unfold killE
    split
    · rcases hE1 with rfl | rfl <;> exact Or.inr rfl
    · exact hE1

/-- An entry that depends on nothing no kill ends. -/
theorem killNames_nil' {Γ : Ctx} {v : Var} {E : Entry} (hv : Γ v = some E) (h : E.vdeps = []) :
    ∀ ds, A2.killNames ds Γ v = some E
  | [] => hv
  | d :: ds => by
    show (A2.killNames ds Γ v).map _ = _
    rw [killNames_nil' hv h ds]; simp [killE_nil h]

theorem killE_comm (a : Eff) (ha : Bool) (x : Var) (b : Eff) (hb : Bool) (y : Var) (E : Entry) :
    killE a ha x (killE b hb y E) = killE b hb y (killE a ha x E) := by
  have h1 : ∀ (E : Entry) (l : Bool), hits a ha x { E with live := l } = hits a ha x E := fun _ _ => rfl
  have h2 : ∀ (E : Entry) (l : Bool), hits b hb y { E with live := l } = hits b hb y E := fun _ _ => rfl
  unfold killE
  by_cases hA : hits a ha x E = true <;> by_cases hB : hits b hb y E = true <;> simp [hA, hB, h1, h2]

-- (`killE_idem`: A2/Steps.lean)

theorem kill_comm (a : Eff) (ha : Bool) (x : Var) (b : Eff) (hb : Bool) (y : Var) (Γ : Ctx) :
    A2.kill a ha x (A2.kill b hb y Γ) = A2.kill b hb y (A2.kill a ha x Γ) := by
  funext v
  simp only [A2.kill, Option.map_map, Function.comp_def, killE_comm]

theorem kill_idem (a : Eff) (ha : Bool) (x : Var) (Γ : Ctx) :
    A2.kill a ha x (A2.kill a ha x Γ) = A2.kill a ha x Γ := by
  funext v
  simp only [A2.kill, Option.map_map, Function.comp_def, killE_idem]

theorem killNames_kill (e : Eff) (hv : Bool) (r : Var) (Γ : Ctx) :
    ∀ ds, A2.killNames ds (A2.kill e hv r Γ) = A2.kill e hv r (A2.killNames ds Γ)
  | [] => rfl
  | d :: ds => by
    show A2.kill _ _ _ (A2.killNames ds (A2.kill e hv r Γ)) = A2.kill e hv r (A2.kill _ _ _ (A2.killNames ds Γ))
    rw [killNames_kill e hv r Γ ds, kill_comm]

/-- A kill among `killNames`'s, done again, changes nothing. -/
theorem kill_killNames_mem {Γ : Ctx} : ∀ {ds : List Dep} {d : Dep}, d ∈ ds →
    A2.kill d.kind.bound false d.root (A2.killNames ds Γ) = A2.killNames ds Γ
  | d' :: ds, d, hd => by
    show A2.kill _ _ _ (A2.kill _ _ _ (A2.killNames ds Γ)) = A2.kill _ _ _ (A2.killNames ds Γ)
    rcases List.mem_cons.mp hd with rfl | hd
    · exact kill_idem _ _ _ _
    · rw [kill_comm, kill_killNames_mem hd]

/-- ... so a kill already done is absorbed by `killNames`. -/
theorem killNames_absorb {Γ : Ctx} {ds : List Dep} {d : Dep} (hd : d ∈ ds) :
    A2.killNames ds (A2.kill d.kind.bound false d.root Γ) = A2.killNames ds Γ := by
  rw [killNames_kill, kill_killNames_mem hd]

/-! ### Kills that change no memory -/

theorem RootbAnch.kill {Γ : Ctx} {F : List Var} (h : RootbAnch Γ F) (e : Eff) (hv : Bool) (x : Var) :
    RootbAnch (A2.kill e hv x Γ) F := fun p E hp hm => by
  simp only [A2.kill] at hp
  obtain ⟨E0, h0, rfl⟩ := Option.map_eq_some_iff.mp hp
  rw [killE_mode] at hm
  intro d hd hb
  rw [killE_vdeps] at hd
  exact (h p E0 h0 hm d hd hb).imp id (HeldAnch.of_eq (killE_path ..) (killE_held ..) (killE_ty ..))

theorem RootbAnch.killNames {Γ : Ctx} {F : List Var} (h : RootbAnch Γ F) :
    ∀ ds, RootbAnch (A2.killNames ds Γ) F
  | [] => h
  | _ :: ds => show RootbAnch (A2.kill _ _ _ (A2.killNames ds Γ)) F from (RootbAnch.killNames h ds).kill _ _ _

theorem SlotOK.killE {m : Mem} {E : Entry} {sl : Slot} (h : SlotOK m E sl) (e : Eff) (hv : Bool)
    (x : Var) : SlotOK m (A2.killE e hv x E) sl := by
  unfold A2.killE; split
  · exact ⟨h.1, fun hos => ⟨(h.2.1 hos).1, (h.2.1 hos).2.1, fun hl => by cases hl⟩, fun _ hl => by cases hl⟩
  · exact h

/-- Ending entries at a root that is not lent out changes no memory and
    keeps the invariant, as long as no borrowed parameter ends: none holds
    by name, and may change, what the kill ends (`killE_rootb`; `NoPin` for
    a `replace`). -/
theorem MInv.kill_pin {m : Mem} {Γ : Ctx} {F : List Var} (hi : MInv m Γ) (hanch : RootbAnch Γ F)
    {r : Var} (hrF : r ∉ F) {e : Eff} {hv : Bool}
    (hmn : ∀ p E, Γ p = some E → E.mode = .rootb → ∀ d ∈ E.vdeps, d.kind.bound ≠ .none →
      e.kills hv d.kind = true → d.root ≠ r) (hhs : HeldSpared Γ e hv r) : MInv m (A2.kill e hv r Γ) where
  dom v := by rw [kill_dom]; exact hi.dom v
  selfOwn := hi.selfOwn_kill e hv r
  slot v E' h := by
    simp only [A2.kill] at h
    obtain ⟨E, hE, rfl⟩ := Option.map_eq_some_iff.mp h
    obtain ⟨sl, hsl, hok, hs⟩ := hi.slot v E hE
    exact ⟨sl, hsl, by rw [killE_ty]; exact hok, hs.killE e hv r⟩
  heap := hi.heap
  nvSt := hi.nvSt
  noInout v E' b h := by
    simp only [A2.kill] at h
    obtain ⟨E, hE, rfl⟩ := Option.map_eq_some_iff.mp h
    rw [killE_mode]; exact hi.noInout v E b hE
  noRegion v E' h := by
    simp only [A2.kill] at h
    obtain ⟨E, hE, rfl⟩ := Option.map_eq_some_iff.mp h
    rw [killE_mode]; exact hi.noRegion v E hE
  noDyn v E' h := by
    simp only [A2.kill] at h
    obtain ⟨E, hE, rfl⟩ := Option.map_eq_some_iff.mp h
    rw [killE_mode]; exact hi.noDyn v E hE
  wf := hi.wf.kill e hv r
  noSelf := hi.noSelf.kill e hv r
  rootbLive p E' h hm := by
    simp only [A2.kill] at h
    obtain ⟨E, hE, rfl⟩ := Option.map_eq_some_iff.mp h
    rw [killE_mode] at hm
    rw [killE_rootb hanch hrF e hv hmn hhs hE hm]
    exact hi.rootbLive p E hE hm
  rootbLt p E' h hm := by
    simp only [A2.kill] at h
    obtain ⟨E, hE, rfl⟩ := Option.map_eq_some_iff.mp h
    rw [killE_mode] at hm; rw [killE_vdeps]
    exact hi.rootbLt p E hE hm
  names := hi.names.kill e hv r
  fresh := hi.fresh.kill e hv r
  held v E' sl T h hl hsl hT := by
    simp only [A2.kill] at h
    obtain ⟨E, hE, rfl⟩ := Option.map_eq_some_iff.mp h
    rw [killE_live] at hl; rw [killE_held]
    exact hi.held v E sl T hE (by simp only [Bool.and_eq_true] at hl; exact hl.1) hsl hT
  pkgs := hi.pkgs
  noPkg v E' sl T h hsl hT hfn := by
    simp only [A2.kill] at h
    obtain ⟨E, hE, rfl⟩ := Option.map_eq_some_iff.mp h
    exact hi.noPkg v E sl T hE hsl hT (by rw [killE_ty] at hfn; exact hfn)
  armed v E' sl h hsl := by
    simp only [A2.kill] at h
    obtain ⟨E, hE, rfl⟩ := Option.map_eq_some_iff.mp h
    intro hd hos T hT
    rw [killE_dbind] at hd; rw [killE_mode] at hos
    obtain ⟨h1, h2⟩ := hi.armed v E sl hE hsl hd hos T hT
    exact ⟨by rw [killE_dtor]; exact h1, by rw [killE_ty, killE_held]; exact h2⟩
  shares v E' sl T h hsl hown hT := by
    simp only [A2.kill] at h
    obtain ⟨E, hE, rfl⟩ := Option.map_eq_some_iff.mp h
    rw [killE_ty]; exact hi.shares v E sl T hE hsl hown hT
  blocks := hi.blocks
  pkgFree y Ey' o v hy hl hs i hn := by
    simp only [A2.kill] at hy
    obtain ⟨Ey, hEy, rfl⟩ := Option.map_eq_some_iff.mp hy
    exact hi.pkgFree y Ey o v hEy hl.of_killE hs i (hn.of_killE.mono (Clean.of_kill hanch hrF hmn))

/-- AGORA-937 (3d): ending entries at any root, frozen or not, keeps the
    invariant when no borrowed parameter is hit: the kill changes no memory,
    and every borrowed parameter keeps its entry (what `kill_pin` gets from
    the root's being unfrozen, `killE_rootb`, said outright). -/
theorem MInv.kill_norootb {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {r : Var} {e : Eff} {hv : Bool}
    (hnr : ∀ p E, Γ p = some E → E.mode = .rootb → hits e hv r E = false) : MInv m (A2.kill e hv r Γ) where
  dom v := by rw [kill_dom]; exact hi.dom v
  selfOwn := hi.selfOwn_kill e hv r
  slot v E' h := by
    simp only [A2.kill] at h
    obtain ⟨E, hE, rfl⟩ := Option.map_eq_some_iff.mp h
    obtain ⟨sl, hsl, hok, hs⟩ := hi.slot v E hE
    exact ⟨sl, hsl, by rw [killE_ty]; exact hok, hs.killE e hv r⟩
  heap := hi.heap
  nvSt := hi.nvSt
  noInout v E' b h := by
    simp only [A2.kill] at h
    obtain ⟨E, hE, rfl⟩ := Option.map_eq_some_iff.mp h
    rw [killE_mode]; exact hi.noInout v E b hE
  noRegion v E' h := by
    simp only [A2.kill] at h
    obtain ⟨E, hE, rfl⟩ := Option.map_eq_some_iff.mp h
    rw [killE_mode]; exact hi.noRegion v E hE
  noDyn v E' h := by
    simp only [A2.kill] at h
    obtain ⟨E, hE, rfl⟩ := Option.map_eq_some_iff.mp h
    rw [killE_mode]; exact hi.noDyn v E hE
  wf := hi.wf.kill e hv r
  noSelf := hi.noSelf.kill e hv r
  rootbLive p E' h hm := by
    simp only [A2.kill] at h
    obtain ⟨E, hE, rfl⟩ := Option.map_eq_some_iff.mp h
    rw [killE_mode] at hm
    rw [show killE e hv r E = E by unfold killE; rw [hnr p E hE hm]; rfl]
    exact hi.rootbLive p E hE hm
  rootbLt p E' h hm := by
    simp only [A2.kill] at h
    obtain ⟨E, hE, rfl⟩ := Option.map_eq_some_iff.mp h
    rw [killE_mode] at hm; rw [killE_vdeps]
    exact hi.rootbLt p E hE hm
  names := hi.names.kill e hv r
  fresh := hi.fresh.kill e hv r
  held v E' sl T h hl hsl hT := by
    simp only [A2.kill] at h
    obtain ⟨E, hE, rfl⟩ := Option.map_eq_some_iff.mp h
    rw [killE_live] at hl; rw [killE_held]
    exact hi.held v E sl T hE (by simp only [Bool.and_eq_true] at hl; exact hl.1) hsl hT
  pkgs := hi.pkgs
  noPkg v E' sl T h hsl hT hfn := by
    simp only [A2.kill] at h
    obtain ⟨E, hE, rfl⟩ := Option.map_eq_some_iff.mp h
    exact hi.noPkg v E sl T hE hsl hT (by rw [killE_ty] at hfn; exact hfn)
  armed v E' sl h hsl := by
    simp only [A2.kill] at h
    obtain ⟨E, hE, rfl⟩ := Option.map_eq_some_iff.mp h
    intro hd hos T hT
    rw [killE_dbind] at hd; rw [killE_mode] at hos
    obtain ⟨h1, h2⟩ := hi.armed v E sl hE hsl hd hos T hT
    exact ⟨by rw [killE_dtor]; exact h1, by rw [killE_ty, killE_held]; exact h2⟩
  shares v E' sl T h hsl hown hT := by
    simp only [A2.kill] at h
    obtain ⟨E, hE, rfl⟩ := Option.map_eq_some_iff.mp h
    rw [killE_ty]; exact hi.shares v E sl T hE hsl hown hT
  blocks := hi.blocks
  pkgFree y Ey' o v hy hl hs i hn := by
    simp only [A2.kill] at hy
    obtain ⟨Ey, hEy, rfl⟩ := Option.map_eq_some_iff.mp hy
    refine hi.pkgFree y Ey o v hEy hl.of_killE hs i (hn.of_killE.mono ?_)
    exact CleanLe.of_entries fun v E' hv' => by
      unfold A2.kill at hv'
      cases hE : Γ v with
      | none => rw [hE] at hv'; cases hv'
      | some E =>
        rw [hE] at hv'; cases hv'
        exact ⟨E, rfl, killE_mode .., fun _ => ⟨killE_path .., killE_held ..⟩⟩

/-- A run of kills keeps a binding's mode, back to where it came from. -/
theorem killNames_mode_back {Γ : Ctx} {p : Var} :
    ∀ (ds : List Dep) {E' : Entry}, A2.killNames ds Γ p = some E' → ∃ E0, Γ p = some E0 ∧ E0.mode = E'.mode
  | [], E', h => ⟨E', h, rfl⟩
  | d :: ds, E', h => by
    change (A2.kill _ _ _ (A2.killNames ds Γ)) p = some E' at h
    simp only [A2.kill] at h
    obtain ⟨E1, h1, rfl⟩ := Option.map_eq_some_iff.mp h
    obtain ⟨E0, h0, hm⟩ := killNames_mode_back ds h1
    exact ⟨E0, h0, by rw [hm, killE_mode]⟩

/-- ... and a borrowed parameter none of the kills hits keeps its entry. -/
theorem killNames_rootb_keep {Γ : Ctx} :
    ∀ (ds : List Dep), (∀ d ∈ ds, ∀ p E, Γ p = some E → E.mode = .rootb →
      hits d.kind.bound false d.root E = false) →
      ∀ p E, Γ p = some E → E.mode = .rootb → A2.killNames ds Γ p = some E
  | [], _, _, _, hp, _ => hp
  | d :: ds, h, p, E, hp, hm => by
    change (A2.kill _ _ _ (A2.killNames ds Γ)) p = some E
    simp only [A2.kill]
    rw [killNames_rootb_keep ds (fun d' hd' => h d' (List.mem_cons_of_mem _ hd')) p E hp hm,
      Option.map_some]
    unfold killE; rw [h d (by simp) p E hp hm]; rfl

/-- ... and a run of such kills, each sparing every borrowed parameter
    (a kill keeps the borrowed parameters' entries, so the next one sees
    the same). -/
theorem MInv.killNames_norootb {m : Mem} {Γ : Ctx} (hi : MInv m Γ) :
    ∀ ds : List Dep, (∀ d ∈ ds, ∀ p E, Γ p = some E → E.mode = .rootb →
      hits d.kind.bound false d.root E = false) → MInv m (A2.killNames ds Γ)
  | [], _ => hi
  | d :: ds, h => by
    have ih := MInv.killNames_norootb hi ds (fun d' hd' => h d' (List.mem_cons_of_mem _ hd'))
    refine ih.kill_norootb fun p E hp hm => ?_
    obtain ⟨E0, hE0, hm0⟩ := killNames_mode_back ds hp
    rw [← hm0] at hm
    have hk := killNames_rootb_keep ds (fun d' hd' => h d' (List.mem_cons_of_mem _ hd')) p E0 hE0 hm
    rw [hk] at hp; cases hp
    exact h d (by simp) p _ hE0 hm

/-- ... which an effect below `replace` never ends. -/
theorem MInv.kill_more {m : Mem} {Γ : Ctx} {F : List Var} (hi : MInv m Γ) (hanch : RootbAnch Γ F)
    {r : Var} (hrF : r ∉ F) {e : Eff} (he : e ≠ .replace) (hv : Bool) (hhs : HeldSpared Γ e hv r) : MInv m (A2.kill e hv r Γ) :=
  hi.kill_pin hanch hrF (hmn_of_ne_replace hv he r) hhs

theorem MInv.killNames_more {m : Mem} {Γ : Ctx} {F : List Var} (hi : MInv m Γ) (hanch : RootbAnch Γ F) :
    ∀ ds : List Dep, (∀ d ∈ ds, d.root ∉ F ∧ d.kind.bound ≠ .replace ∧ HeldSpared Γ d.kind.bound false d.root) →
      MInv m (A2.killNames ds Γ)
  | [], _ => hi
  | d :: ds, h => by
    have ih := MInv.killNames_more hi hanch ds (fun d' hd' => h d' (List.mem_cons_of_mem _ hd'))
    exact ih.kill_more (hanch.killNames ds) (h d (by simp)).1 (h d (by simp)).2.1 false
      ((h d (by simp)).2.2.of_killNames ds)


/-- AGORA-937 (3d, route F): a run of kills, each at an unfrozen root below
    `replace` or sparing every borrowed parameter, keeps every borrowed
    parameter's entry ... -/
theorem killNames_mixed_keep {Γ : Ctx} {F : List Var} (hanch : RootbAnch Γ F) :
    ∀ (ds : List Dep), (∀ d ∈ ds, (d.root ∉ F ∧ d.kind.bound ≠ .replace) ∨
      ∀ p E, Γ p = some E → E.mode = .rootb → hits d.kind.bound false d.root E = false) →
      (∀ d ∈ ds, HeldSpared Γ d.kind.bound false d.root) →
      ∀ p E, Γ p = some E → E.mode = .rootb → A2.killNames ds Γ p = some E
  | [], _, _, _, _, hp, _ => hp
  | d :: ds, h, hs, p, E, hp, hm => by
    change (A2.kill _ _ _ (A2.killNames ds Γ)) p = some E
    simp only [A2.kill]
    rw [killNames_mixed_keep hanch ds (fun d' hd' => h d' (List.mem_cons_of_mem _ hd'))
      (fun d' hd' => hs d' (List.mem_cons_of_mem _ hd')) p E hp hm, Option.map_some]
    rcases h d (by simp) with ⟨hrF, hb⟩ | hn
    · rw [killE_rootb hanch hrF _ false (hmn_of_ne_replace false hb d.root) (hs d (by simp)) hp hm]
    · unfold killE; rw [hn p E hp hm]; rfl

/-- ... and the invariant. -/
theorem MInv.killNames_mixed {m : Mem} {Γ : Ctx} {F : List Var} (hi : MInv m Γ) (hanch : RootbAnch Γ F) :
    ∀ ds : List Dep, (∀ d ∈ ds, (d.root ∉ F ∧ d.kind.bound ≠ .replace) ∨
      ∀ p E, Γ p = some E → E.mode = .rootb → hits d.kind.bound false d.root E = false) →
      (∀ d ∈ ds, HeldSpared Γ d.kind.bound false d.root) →
      MInv m (A2.killNames ds Γ)
  | [], _, _ => hi
  | d :: ds, h, hs => by
    have h' := fun d' hd' => h d' (List.mem_cons_of_mem _ hd')
    have hs' := fun d' hd' => hs d' (List.mem_cons_of_mem _ hd')
    have ih := MInv.killNames_mixed hi hanch ds h' hs'
    rcases h d (by simp) with ⟨hrF, hb⟩ | hn
    · exact ih.kill_more (hanch.killNames ds) hrF hb false ((hs d (by simp)).of_killNames ds)
    · refine ih.kill_norootb fun p E hp hm => ?_
      obtain ⟨E0, hE0, hm0⟩ := killNames_mode_back ds hp
      rw [← hm0] at hm
      have hk := killNames_mixed_keep hanch ds h' hs' p E0 hE0 hm
      rw [hk] at hp; cases hp
      exact hn p _ hE0 hm

/-- ... and so is one written out as such. -/
theorem killNames_absorb' {Γ : Ctx} {ds : List Dep} {r : Var} {e : Eff} {k : Ty}
    (hd : (⟨r, .name e k⟩ : Dep) ∈ ds) : A2.killNames ds (A2.kill e false r Γ) = A2.killNames ds Γ :=
  killNames_absorb hd

/-! ### A borrow made live again -/

/-- A borrow made live again, with the mode, type and flags it had (and,
    #295 with a view stored through it, perhaps holding more): it holds no
    binding anything depends on. -/
theorem CtxWF.reset {Γ : Ctx} (h : CtxWF Γ) {x : Var} {Ex E0 : Entry} (hE0 : Γ x = some E0)
    (hm0 : E0.mode = Ex.mode) (ht0 : E0.ty = Ex.ty) (hd0 : E0.dtor = Ex.dtor) (hb0 : E0.dbind = Ex.dbind)
    (hos : Ex.mode.ownSlot = false)
    (hroots : (Ex.ty ≠ .int ∨ Ex.mode = .rootb) → ∀ r ∈ roots Ex.vdeps,
      ∃ Er, Γ r = some Er ∧ Er.mode.isRoot = true) : CtxWF (A2.setE Γ x Ex) := by
  have hroot : ∀ r, (∃ Er, Γ r = some Er ∧ Er.mode.isRoot = true) →
      ∃ Er, A2.setE Γ x Ex r = some Er ∧ Er.mode.isRoot = true := by
    intro r ⟨Er, hEr, hro⟩
    by_cases hrx : r = x
    · subst hrx; rw [hE0] at hEr; cases hEr; exact ⟨Ex, by simp [A2.setE], by rw [← hm0]; exact hro⟩
    · exact ⟨Er, by simp [A2.setE, upd_ne _ _ hrx, hEr], hro⟩
  refine ⟨fun v E' hv hl hn r hr => ?_, fun v E' hv hd hos' hn d hdd hnm => ?_, fun v E' hv ha => ?_,
    fun v E' hv hd => ?_⟩
  · by_cases hvx : v = x
    · subst hvx; simp only [A2.setE, upd_same, Option.some.injEq] at hv; subst hv
      exact hroot r (hroots hn r hr)
    · simp only [A2.setE, upd_ne _ _ hvx] at hv; exact hroot r (h v E' hv hl hn r hr)
  · by_cases hvx : v = x
    · subst hvx; simp only [A2.setE, upd_same, Option.some.injEq] at hv; subst hv
      rw [hos] at hos'; cases hos'
    · simp only [A2.setE, upd_ne _ _ hvx] at hv; exact hroot d.root (h.dtor v E' hv hd hos' hn d hdd hnm)
  · by_cases hvx : v = x
    · subst hvx; simp only [A2.setE, upd_same, Option.some.injEq] at hv; subst hv
      rw [← hb0]; exact h.arm v E0 hE0 (by rw [hd0]; exact ha)
    · simp only [A2.setE, upd_ne _ _ hvx] at hv; exact h.arm v E' hv ha
  · by_cases hvx : v = x
    · subst hvx; simp only [A2.setE, upd_same, Option.some.injEq] at hv; subst hv
      rw [← ht0]; exact h.view v E0 hE0 (by rw [hb0]; exact hd)
    · simp only [A2.setE, upd_ne _ _ hvx] at hv; exact h.view v E' hv hd

theorem NameWF.reset {Γ : Ctx} (h : NameWF Γ) {x : Var} {Ex E0 : Entry} (hx : Γ x = some E0)
    (hm0 : E0.mode = Ex.mode) (hos : Ex.mode.ownSlot = false)
    (hN : Ex.live = true → (Ex.ty ≠ .int ∨ Ex.mode = .rootb) → NameOK Γ Ex) : NameWF (A2.setE Γ x Ex) := by
  -- a binding held by name owns its slot, so it is not `x`
  have tr : ∀ D, DepsNamed Γ D → DepsNamed (A2.setE Γ x Ex) D := by
    intro D hD d hd b t hk
    obtain ⟨Er, hEr, hl, hh, ht, ho, hc⟩ := hD d hd b t hk
    have hrx : d.root ≠ x := by
      intro e; rw [e, hx] at hEr; cases hEr; rw [hm0, hos] at ho; cases ho
    exact ⟨Er, by simp [A2.setE, upd_ne _ _ hrx, hEr], hl, hh, ht, ho, hc⟩
  intro v Ev hv hl hn
  by_cases hvx : v = x
  · subst hvx; simp only [A2.setE, upd_same, Option.some.injEq] at hv; subst hv
    exact tr _ (hN hl hn)
  · simp only [A2.setE, upd_ne _ _ hvx] at hv; exact tr _ (h v Ev hv hl hn)

/-- A borrow whose slot is valid for its entry may be made live again with
    it (Agora #295: a change through `x` leaves `x`'s node in place). -/
theorem MInv.reset {m : Mem} {Γ : Ctx} (hi : MInv m Γ) {x : Var} {Ex E0 : Entry}
    (hx : Γ x = some E0) (hm0 : E0.mode = Ex.mode) (ht0 : E0.ty = Ex.ty) (hd0 : E0.dtor = Ex.dtor)
    (hb0 : E0.dbind = Ex.dbind) (hmx : Ex.mode = .bor)
    {w : Val} (hw : m.st x = some ⟨false, some w⟩) (hok : ValOK m Ex.ty w Ex.path Ex.held)
    (hroots : (Ex.ty ≠ .int ∨ Ex.mode = .rootb) → ∀ r ∈ roots Ex.vdeps,
      ∃ Er, Γ r = some Er ∧ Er.mode.isRoot = true)
    (hN : Ex.live = true → (Ex.ty ≠ .int ∨ Ex.mode = .rootb) → NameOK Γ Ex)
    (hnm : NamesIn w Ex.held)
    (hpf : ∀ i, PkgNames m Γ Ex w i → PkgFreeId m i)
    (hS : Ex.live = true → (Ex.ty ≠ .int ∨ Ex.mode = .rootb) → ∀ d ∈ Ex.vdeps, d.kind.isName = false → (d.kind = .own → d.root ≠ x) →
      NoReachX Γ x d) (hfe : FreshE Γ Ex := by fresh_e) :
    MInv m (A2.setE Γ x Ex) where
  dom v := by
    by_cases hvx : v = x
    · subst hvx; simp [A2.setE, hw]
    · simp only [A2.setE, upd_ne _ _ hvx]; exact hi.dom v
  selfOwn v E T hv hT ho := by
    by_cases hvx : v = x
    · subst hvx; rw [hw] at hT; cases hT
    · simp only [A2.setE, upd_ne _ _ hvx] at hv; exact hi.selfOwn v E T hv hT ho
  slot v E' h := by
    by_cases hvx : v = x
    · subst hvx; simp only [A2.setE, upd_same, Option.some.injEq] at h; subst h
      have hok0 : Ex.ty.ok = true := by
        obtain ⟨_, _, h0, _⟩ := hi.slot v _ hx; rw [← ht0]; exact h0
      refine ⟨_, hw, hok0, ?_⟩
      show SlotOK m Ex ⟨false, some w⟩
      exact SlotOK0.slotOK ⟨by rw [hmx]; rfl, fun hos => (by rw [hmx] at hos; cases hos), fun _ _ => ⟨w, rfl, hok⟩⟩
    · simp only [A2.setE, upd_ne _ _ hvx] at h; exact hi.slot v E' h
  heap := hi.heap
  nvSt := hi.nvSt
  noInout v E' b h := by
    by_cases hvx : v = x
    · subst hvx; simp only [A2.setE, upd_same, Option.some.injEq] at h; subst h; rw [hmx]; simp
    · simp only [A2.setE, upd_ne _ _ hvx] at h; exact hi.noInout v E' b h
  noRegion v E' h := by
    by_cases hvx : v = x
    · subst hvx; simp only [A2.setE, upd_same, Option.some.injEq] at h; subst h; rw [hmx]; simp
    · simp only [A2.setE, upd_ne _ _ hvx] at h; exact hi.noRegion v E' h
  noDyn v E' h := by
    by_cases hvx : v = x
    · subst hvx; simp only [A2.setE, upd_same, Option.some.injEq] at h; subst h; rw [hmx]; simp
    · simp only [A2.setE, upd_ne _ _ hvx] at h; exact hi.noDyn v E' h
  wf := hi.wf.reset hx hm0 ht0 hd0 hb0 (by rw [hmx]; rfl) hroots
  noSelf := noSelf_upd hi.noSelf (fun hm => by rw [hmx] at hm; cases hm) hS
  rootbLive p E' h hm := by
    by_cases hpx : p = x
    · subst hpx; simp only [A2.setE, upd_same, Option.some.injEq] at h; subst h; rw [hmx] at hm; cases hm
    · simp only [A2.setE, upd_ne _ _ hpx] at h; exact hi.rootbLive p E' h hm
  rootbLt p E' h hm := by
    by_cases hpx : p = x
    · subst hpx; simp only [A2.setE, upd_same, Option.some.injEq] at h; subst h; rw [hmx] at hm; cases hm
    · simp only [A2.setE, upd_ne _ _ hpx] at h; exact hi.rootbLt p E' h hm
  names := hi.names.reset hx hm0 (by rw [hmx]; rfl) hN
  fresh := hi.fresh.setE (hfe.mono (KeepsFrame.setE (fun Ek hEk hm => by
    rw [hx] at hEk; cases hEk; rw [← hm0]; exact hm))) (fun Ek hEk hm => by
    rw [hx] at hEk; cases hEk; rw [← hm0]; exact hm)
  held v E' sl T h hl hsl hT := by
    by_cases hvx : v = x
    · subst hvx; simp only [A2.setE, upd_same, Option.some.injEq] at h; subst h
      rw [hw] at hsl; cases hsl; cases hT; exact hnm
    · simp only [A2.setE, upd_ne _ _ hvx] at h; exact hi.held v E' sl T h hl hsl hT
  pkgs := hi.pkgs
  noPkg v E' sl T h hsl hT hfn := by
    by_cases hvx : v = x
    · subst hvx; simp only [A2.setE, upd_same, Option.some.injEq] at h; subst h
      exact hi.noPkg v E0 sl T hx hsl hT (by rw [ht0]; exact hfn)
    · simp only [A2.setE, upd_ne _ _ hvx] at h; exact hi.noPkg v E' sl T h hsl hT hfn
  armed v E' sl h hsl := by
    by_cases hvx : v = x
    · subst hvx; simp only [A2.setE, upd_same, Option.some.injEq] at h; subst h
      intro _ hos; rw [hmx] at hos; cases hos
    · simp only [A2.setE, upd_ne _ _ hvx] at h; exact hi.armed v E' sl h hsl
  shares v E' sl T h hsl hown hT := by
    by_cases hvx : v = x
    · subst hvx; rw [hw] at hsl; cases hsl; cases hown
    · simp only [A2.setE, upd_ne _ _ hvx] at h; exact hi.shares v E' sl T h hsl hown hT
  blocks := hi.blocks
  pkgFree y Ey o v hy hl hs i hn := by
    have hcl : CleanLe (A2.setE Γ x Ex) Γ := CleanLe.of_entries fun v E' hv => by
      by_cases hvx : v = x
      · subst hvx
        simp only [A2.setE, upd_same, Option.some.injEq] at hv; subst hv
        exact ⟨E0, hx, hm0.symm, fun h => by rw [hm0, hmx] at h; cases h⟩
      · rw [A2.setE, upd_ne _ _ hvx] at hv; exact ⟨E', hv, rfl, fun _ => ⟨rfl, rfl⟩⟩
    by_cases hyx : y = x
    · subst hyx
      simp only [A2.setE, upd_same, Option.some.injEq] at hy; subst hy
      rw [hw] at hs; cases hs
      exact hpf i (hn.mono hcl)
    · rw [A2.setE, upd_ne _ _ hyx] at hy
      exact hi.pkgFree y Ey o v hy hl hs i (hn.mono hcl)

/-- The rest of a change through a borrow, once its owner's tree is changed
    (`hown`): every memory root of `x`'s path ends what its effect ends
    (`MInv.kill_more`; the owner's own kill is absorbed), and `x` is live
    again, valid through the dependency that reached the changed node. -/
theorem MInv.editB_rest {m' : Mem} {Γ1 : Ctx} {F : List Var} (hw : CtxWF Γ1) (hns : NoSelf Γ1) (hn : NameWF Γ1)
    (hfr : FreshOK Γ1) {op : Edit}
    (hanch : RootbAnch Γ1 F) {x : Var} {Ex : Entry} {t : Ty} (hns' : op.numSet Ex.ty = false)
    (hx : Γ1 x = some Ex) (hmx : Ex.mode = .bor) (hl : Ex.live = true) (hty : Ex.ty = .vec t)
    (hthru : ThruOK Γ1 F op Ex.ty Ex.path) (hts : ThruSpared Γ1 op Ex.ty Ex.path) {dep : Dep} (hdep : dep ∈ memDeps Ex.path)
    (hown : MInv m' (A2.kill (op.effAt dep.kind (decide ((argE Γ1 dep.root).ty = Ex.ty)) (argE Γ1 dep.root).rvec) false
      dep.root Γ1))
    {c : Nat} (hxs : m'.st x = some ⟨false, some (.href c)⟩) (hhref : HrefAt m' dep c t Ex.held)
    (hpf : ∀ i, PkgNames m' Γ1 Ex (.href c) i → PkgFreeId m' i) :
    MInv m' (A2.setE (killThru op Ex.ty Ex.path Γ1) x Ex) := by
  -- (a store's context binds no region: a change has its effect at each root)
  have hnr : ∀ v E, Γ1 v = some E → E.mode ≠ .region := fun v E hv hm =>
    hown.noRegion v (killE (op.effAt dep.kind (decide ((argE Γ1 dep.root).ty = Ex.ty)) (argE Γ1 dep.root).rvec)
      false dep.root E) (by simp [A2.kill, hv]) (by rw [killE_mode]; exact hm)
  have hd0 : (⟨dep.root, .name (op.effAt dep.kind (decide ((argE Γ1 dep.root).ty = Ex.ty)) (argE Γ1 dep.root).rvec) .int⟩ : Dep) ∈
      thruDeps op Γ1 Ex.ty Ex.path := by
    rw [thruDeps_noRegion hns' hnr]; exact List.mem_map.mpr ⟨dep, hdep, rfl⟩
  have hall : ∀ d ∈ thruDeps op Γ1 Ex.ty Ex.path, d.root ∉ F ∧ d.kind.bound ≠ .replace ∧
      HeldSpared (A2.kill (op.effAt dep.kind (decide ((argE Γ1 dep.root).ty = Ex.ty)) (argE Γ1 dep.root).rvec) false
        dep.root Γ1) d.kind.bound false d.root := by
    intro d hd
    refine ⟨?_, (thruDeps_bound hnr hd).1, ?_⟩
    · rw [thruDeps_noRegion hns' hnr] at hd
      obtain ⟨d0, hd0', rfl⟩ := List.mem_map.mp hd
      exact (hthru d0 hd0').1
    · rw [thruDeps_noRegion hns' hnr] at hd
      obtain ⟨d0, hd0', rfl⟩ := List.mem_map.mp hd
      exact (hts d0 hd0').of_kill _ _ _
  have h1 := hown.killNames_more (hanch.kill _ _ _) _ hall
  rw [killNames_absorb' hd0] at h1
  obtain ⟨E', hE', hE'c⟩ := killNames_entry (thruDeps op Γ1 Ex.ty Ex.path) hx
  refine h1.reset (x := x) (Ex := Ex) hE' (by rcases hE'c with rfl | rfl <;> rfl)
    (by rcases hE'c with rfl | rfl <;> rfl) (by rcases hE'c with rfl | rfl <;> rfl)
    (by rcases hE'c with rfl | rfl <;> rfl) hmx hxs (by rw [hty]; exact .href ⟨dep, (List.mem_filter.mp hdep).1, hhref⟩) (fun hn' r hr => ?_)
    (fun _ hn' => ?_) (fun c' hc' => by simp [Val.names] at hc')
    (fun i hn' => hpf i (hn'.mono (Clean.of_same fun v E' hv => by
      obtain ⟨E, hE, hm, hp, hh⟩ := killNames_back _ hv; exact ⟨E, hE, hm, hp, fun _ => hh⟩)))
    (fun hl' hn' _ hd hnm hko => (noSelf_old hns hx hl' hn' hd hnm hko).le (ReachLe.killNames _ _))
    ((hfr x Ex hx).mono ((KeepsFrame.refl Γ1).killNames _))
  · obtain ⟨Er, hEr, hro⟩ := hw x Ex hx hl hn' r hr
    obtain ⟨Er', hEr', hEr'c⟩ := killNames_entry (thruDeps op Γ1 Ex.ty Ex.path) hEr
    exact ⟨Er', hEr', by rcases hEr'c with rfl | rfl <;> exact hro⟩
  · intro d hd b t' hk
    obtain ⟨Er, hEr, hlr, hh, ht, ho, hc⟩ := hn x Ex hx hl hn' d hd b t' hk
    exact ⟨Er, killNames_nil' hEr (root_vdeps ho hh) _, hlr, hh, ht, ho, hc⟩

/-! ### The owner's tree, rewritten in place: the proof obligations

`n = node t c d es` is the node the change finds, `n'` what it becomes: of
the same type and cell, with elements that hold no views (`t.holdsView =
false`), so it holds no view, captures nothing by name and has no package. -/

/-- A list of distinct addresses keeps them distinct when its middle is
    replaced by distinct addresses, each of the old middle or new to the
    list. -/
theorem HP_nodup_mid {A X X' B : List Nat} (h : (A ++ X ++ B).Nodup) (h' : X'.Nodup)
    (hX : ∀ i ∈ X', i ∈ X ∨ i ∉ A ++ X ++ B) : (A ++ X' ++ B).Nodup := by
  rw [List.nodup_append, List.nodup_append] at h ⊢
  obtain ⟨⟨hA, _, hAX⟩, hB, hAXB⟩ := h
  refine ⟨⟨hA, h', fun a ha b hb => ?_⟩, hB, fun a ha b hb => ?_⟩
  · rcases hX b hb with hbX | hbn
    · exact hAX a ha b hbX
    · intro hab; subst hab; exact hbn (List.mem_append_left _ (List.mem_append_left _ ha))
  · rcases List.mem_append.mp ha with haA | haX'
    · exact hAXB a (List.mem_append_left _ haA) b hb
    · rcases hX a haX' with haX | han
      · exact hAXB a (List.mem_append_right _ haX) b hb
      · intro hab; subst hab; exact han (List.mem_append_right _ hb)

/-- The hole of a tree with distinct addresses has distinct addresses. -/
theorem HP_nodup_hole {n n' T T' : Val} (hr : Repl n n' T T') (hnd : T.ids.Nodup) : n.ids.Nodup := by
  obtain ⟨A, B, h1, _⟩ := hr.ids_split
  rw [h1, List.nodup_append, List.nodup_append] at hnd
  exact hnd.1.2.1

/-- An address of the rewritten tree is the replacement's, or one of the
    old tree's outside the hole (`Repl.mem_ids`, sharpened by `Nodup`). -/
theorem HP_mem_ids {n n' T T' : Val} (hr : Repl n n' T T') (hnd : T.ids.Nodup) {i : Nat}
    (hi : i ∈ T'.ids) : i ∈ n'.ids ∨ (i ∈ T.ids ∧ i ∉ n.ids) := by
  obtain ⟨A, B, h1, h2⟩ := hr.ids_split
  rw [h1] at hnd ⊢
  rw [h2] at hi
  rw [List.nodup_append, List.nodup_append] at hnd
  obtain ⟨⟨_, _, hAX⟩, _, hAXB⟩ := hnd
  rcases List.mem_append.mp hi with hi | hiB
  · rcases List.mem_append.mp hi with hiA | hiX
    · exact Or.inr ⟨List.mem_append_left _ (List.mem_append_left _ hiA), fun hX => hAX i hiA i hX rfl⟩
    · exact Or.inl hiX
  · exact Or.inr ⟨List.mem_append_right _ hiB, fun hX => hAXB i (List.mem_append_right _ hX) i hiB rfl⟩

/-- A part of the rewritten tree lies in the replacement, lies in the old
    tree, or holds the hole: it is the rewrite of a part of the old tree. -/
theorem HP_sub_repl {n n' T T' w : Val} (hr : Repl n n' T T') (hw : Sub w T') :
    Sub w n' ∨ Sub w T ∨ ∃ w0, Sub w0 T ∧ Repl n n' w0 w := by
  induction hr with
  | here => exact Or.inl hw
  | @elem t c d pre post e e' hr' ih =>
    rcases hw.cases' with rfl | ⟨e2, hc, hs⟩
    · exact Or.inr (Or.inr ⟨_, Sub.refl _, Repl.elem hr'⟩)
    · cases hc with
      | elem he =>
        rcases List.mem_append.mp he with h | h
        · exact Or.inr (Or.inl (Sub.child (List.mem_append_left _ h) hs))
        · rcases List.mem_cons.mp h with rfl | h
          · rcases ih hs with h1 | h1 | ⟨w0, h0, hw0⟩
            · exact Or.inl h1
            · exact Or.inr (Or.inl (Sub.child (List.mem_append_right _ List.mem_cons_self) h1))
            · exact Or.inr (Or.inr ⟨w0, Sub.child (List.mem_append_right _ List.mem_cons_self) h0, hw0⟩)
          · exact Or.inr (Or.inl (Sub.child (List.mem_append_right _ (List.mem_cons_of_mem _ h)) hs))
  | @fst a a' b hr' ih =>
    rcases hw.cases' with rfl | ⟨e2, hc, hs⟩
    · exact Or.inr (Or.inr ⟨_, Sub.refl _, Repl.fst hr'⟩)
    · cases hc with
      | fst =>
        rcases ih hs with h1 | h1 | ⟨w0, h0, hw0⟩
        · exact Or.inl h1
        · exact Or.inr (Or.inl (Sub.fst h1))
        · exact Or.inr (Or.inr ⟨w0, Sub.fst h0, hw0⟩)
      | snd => exact Or.inr (Or.inl (Sub.snd hs))
  | @snd a b b' hr' ih =>
    rcases hw.cases' with rfl | ⟨e2, hc, hs⟩
    · exact Or.inr (Or.inr ⟨_, Sub.refl _, Repl.snd hr'⟩)
    · cases hc with
      | fst => exact Or.inr (Or.inl (Sub.fst hs))
      | snd =>
        rcases ih hs with h1 | h1 | ⟨w0, h0, hw0⟩
        · exact Or.inl h1
        · exact Or.inr (Or.inl (Sub.snd h1))
        · exact Or.inr (Or.inr ⟨w0, Sub.snd h0, hw0⟩)
  | @inl a a' hr' ih =>
    rcases hw.cases' with rfl | ⟨e2, hc, hs⟩
    · exact Or.inr (Or.inr ⟨_, Sub.refl _, Repl.inl hr'⟩)
    · cases hc with
      | inl =>
        rcases ih hs with h1 | h1 | ⟨w0, h0, hw0⟩
        · exact Or.inl h1
        · exact Or.inr (Or.inl (Sub.inl h1))
        · exact Or.inr (Or.inr ⟨w0, Sub.inl h0, hw0⟩)
  | @inr a a' hr' ih =>
    rcases hw.cases' with rfl | ⟨e2, hc, hs⟩
    · exact Or.inr (Or.inr ⟨_, Sub.refl _, Repl.inr hr'⟩)
    · cases hc with
      | inr =>
        rcases ih hs with h1 | h1 | ⟨w0, h0, hw0⟩
        · exact Or.inl h1
        · exact Or.inr (Or.inl (Sub.inr h1))
        · exact Or.inr (Or.inr ⟨w0, Sub.inr h0, hw0⟩)
  | @pkg fs te ms cs a a' hr' ih =>
    rcases hw.cases' with rfl | ⟨e2, hc, hs⟩
    · exact Or.inr (Or.inr ⟨_, Sub.refl _, Repl.pkg hr'⟩)
    · cases hc with
      | pkg =>
        rcases ih hs with h1 | h1 | ⟨w0, h0, hw0⟩
        · exact Or.inl h1
        · exact Or.inr (Or.inl (Sub.pkg h1))
        · exact Or.inr (Or.inr ⟨w0, Sub.pkg h0, hw0⟩)

/-- A view of the rewritten tree lies in the replacement or in the old
    tree: no part that holds the hole is a view. -/
theorem HP_view_repl {n n' T T' : Val} {d0 o0 l0 : Nat} (hr : Repl n n' T T')
    (hv : Sub (.view d0 o0 l0) T') : Sub (.view d0 o0 l0) n' ∨ Sub (.view d0 o0 l0) T := by
  rcases HP_sub_repl hr hv with h | h | ⟨w0, _, hw0⟩
  · exact Or.inl h
  · exact Or.inr h
  · cases hw0 with
    | here => exact Or.inl (Sub.refl _)

/-- A node of the rewritten tree lies in the replacement, or the old tree
    has a node of the same type, cell and buffer (a node that holds the
    hole keeps them, `Repl.node_shape`). -/
theorem HP_node_repl {n n' T T' : Val} {u : Ty} {c0 d0 : Nat} {es0 : List Val}
    (hr : Repl n n' T T') (hn : Sub (.node u c0 d0 es0) T') :
    Sub (.node u c0 d0 es0) n' ∨ ∃ es1, Sub (.node u c0 d0 es1) T := by
  rcases HP_sub_repl hr hn with h | h | ⟨w0, h0, hw0⟩
  · exact Or.inl h
  · exact Or.inr ⟨_, h⟩
  · cases hw0 with
    | here => exact Or.inl (Sub.refl _)
    | elem _ => exact Or.inr ⟨_, h0⟩

/-- A part of a node grown by `v` is the node itself, a part of the node
    before (whatever its buffer was), or a part of `v`. -/
theorem HP_sub_push {w v : Val} {t : Ty} {c d d' : Nat} {es : List Val}
    (h : Sub w (.node t c d' (es ++ [v]))) :
    w = .node t c d' (es ++ [v]) ∨ Sub w (.node t c d es) ∨ Sub w v := by
  rcases h.cases' with h | ⟨e, hc, hs⟩
  · exact Or.inl h
  · cases hc with
    | elem he =>
      rcases List.mem_append.mp he with h | h
      · exact Or.inr (Or.inl (Sub.child h hs))
      · rw [List.mem_singleton] at h; subst h; exact Or.inr (Or.inr hs)

/-- AGORA-1179: the change leaves a tree that views none of itself where
    `T` viewed none of itself (`MInv.selfOwn`): every view of the new tree is
    one of `T`'s, so its buffer is owned in `m`, or one of the stored
    value's, whose buffer is none of `T`'s (#295). -/
theorem SelfFree.editPush {m : Mem} (hh : HeapOK m) {o : Var} {T T' : Val} {t : Ty} {c d : Nat}
    {es : List Val} (_hT : m.st o = some ⟨true, some T⟩) {v : Val} (_hnd : v.ids.Nodup)
    (_hal : ∀ i ∈ v.ids, m.alloc i = true ∧ i < m.nid)
    (hdis : ∀ o' U, OwnedAt m o' U → ∀ i ∈ v.ids, i ∉ U.ids) (hnp : ∀ i ∈ v.ids, ¬ PayAddr m i)
    (hvv : ∀ d0 o0 l0, Sub (.view d0 o0 l0) v → (∀ u c es, ¬ Sub (.node u c d0 es) T) ∧ d0 < m.nid)
    (hsfv : SelfFree v)
    (hvT : ∀ d0 o0 l0, Sub (.view d0 o0 l0) T → (∃ o' U, OwnedAt m o' U ∧ d0 ∈ U.ids) ∨ PayAddr m d0)
    {d' : Nat} {A' : Nat → Bool} {N' : Nat}
    (hre : (d' = d ∧ A' = m.alloc ∧ N' = m.nid) ∨
      (d' = m.nid ∧ A' = upd (upd m.alloc d false) m.nid true ∧ N' = m.nid + 1))
    (hr : Repl (.node t c d es) (.node t c d' (es ++ [v])) T T')
    (hsfT : SelfFree T) : SelfFree T' := by
  have hsT : Sub (.node t c d es) T := hr.sub
  have hd'c : d' = d ∨ d' = m.nid := by
    rcases hre with ⟨h, _⟩ | ⟨h, _⟩
    · exact Or.inl h
    · exact Or.inr h
  have hfresh : ∀ o1 U, OwnedAt m o1 U → m.nid ∉ U.ids := fun o1 U hU hi => by
    have := (hh.alloc o1 U hU _ hi).2; omega
  intro d0 o0 l0 hv u c0 es0 hn
  have hvT0 : Sub (.view d0 o0 l0) T ∨ Sub (.view d0 o0 l0) v := by
    rcases HP_view_repl hr hv with h | h
    · rcases HP_sub_push (d := d) h with h | h | h
      · cases h
      · exact Or.inl (h.trans hsT)
      · exact Or.inr h
    · exact Or.inl h
  rcases hvT0 with hvT0 | hvv0
  rotate_left
  · obtain ⟨hnT0, hlt0⟩ := hvv _ _ _ hvv0
    rcases HP_node_repl hr hn with h | ⟨es1, h⟩
    · rcases HP_sub_push (d := d) h with h | h | h
      · injection h with _ _ hd0
        rcases hd'c with h' | h'
        · exact hnT0 t c es (by rw [hd0, h']; exact hsT)
        · omega
      · exact hnT0 u c0 es0 (h.trans hsT)
      · exact hsfv d0 o0 l0 hvv0 u c0 es0 h
    · exact hnT0 u c0 es1 h
  have hsf := hsfT d0 o0 l0 hvT0
  -- so its buffer is no node's of `T`, not a fresh one and none of `v`'s
  rcases HP_node_repl hr hn with h | ⟨es1, h⟩
  · rcases HP_sub_push (d := d) h with h | h | h
    · injection h with _ _ hd0
      rcases hd'c with h' | h'
      · exact hsf t c es (by rw [hd0, h']; exact hsT)
      · rcases hvT d0 o0 l0 hvT0 with ⟨o', U', hU', hdU⟩ | hpa
        · exact hfresh o' U' hU' (by rw [← h', ← hd0]; exact hdU)
        · have := (hh.payAlloc hpa).2; omega
    · exact hsf u c0 es0 (h.trans hsT)
    · rcases hvT d0 o0 l0 hvT0 with ⟨o', U', hU', hdU⟩ | hpa
      · exact hdis o' U' hU' d0 (h.ids d0 (by simp)) hdU
      · exact hnp d0 (h.ids d0 (by simp)) hpa
  · exact hsf u c0 es1 h

/-- A push into a node of an owned tree, its buffer kept or moved to a
    fresh one: addresses stay distinct, owned once, live and below `nid`, and
    no owned tree views itself (what `T` views is owned in `m`, so it is
    neither `v`, which no owner holds, nor a fresh buffer). -/
theorem HeapOK.editPush {m : Mem} (hh : HeapOK m) {o : Var} {T T' : Val} {t : Ty} {c d : Nat}
    {es : List Val} (hT : m.st o = some ⟨true, some T⟩) {v : Val} (hnd : v.ids.Nodup)
    (hal : ∀ i ∈ v.ids, m.alloc i = true ∧ i < m.nid)
    (hdis : ∀ o' U, OwnedAt m o' U → ∀ i ∈ v.ids, i ∉ U.ids) (hnp : ∀ i ∈ v.ids, ¬ PayAddr m i)
    (_hvv : ∀ d0 o0 l0, Sub (.view d0 o0 l0) v → (∀ u c es, ¬ Sub (.node u c d0 es) T) ∧ d0 < m.nid)
    (_hsfv : SelfFree v)
    (_hvT : ∀ d0 o0 l0, Sub (.view d0 o0 l0) T → (∃ o' U, OwnedAt m o' U ∧ d0 ∈ U.ids) ∨ PayAddr m d0)
    {d' : Nat} {A' : Nat → Bool} {N' : Nat}
    (hre : (d' = d ∧ A' = m.alloc ∧ N' = m.nid) ∨
      (d' = m.nid ∧ A' = upd (upd m.alloc d false) m.nid true ∧ N' = m.nid + 1))
    (hr : Repl (.node t c d es) (.node t c d' (es ++ [v])) T T') :
    HeapOK ({ m with alloc := A', nid := N' }.set o ⟨true, some T'⟩) := by
  have hnT := hh.nodup o T hT
  have halT := hh.alloc o T hT
  have hvT' : ∀ i ∈ v.ids, i ∉ T.ids := hdis o T hT
  have hsT : Sub (.node t c d es) T := hr.sub
  have hdT : d ∈ T.ids := hsT.ids d (by simp)
  have hcT : c ∈ T.ids := hsT.ids c (by simp)
  have hesT : ∀ i ∈ idsL es, i ∈ T.ids := fun i hi => hsT.ids i (by simp [hi])
  have hNle : m.nid ≤ N' := by rcases hre with ⟨_, _, rfl⟩ | ⟨_, _, rfl⟩ <;> omega
  -- addresses other than the moved buffer keep their liveness
  have hA : ∀ i, i ≠ d → i ≠ m.nid → A' i = m.alloc i := by
    intro i h1 h2
    rcases hre with ⟨_, rfl, _⟩ | ⟨_, rfl, _⟩
    · rfl
    · rw [upd_ne _ _ h2, upd_ne _ _ h1]
  have hd'c : d' = d ∨ d' = m.nid := by
    rcases hre with ⟨h, _⟩ | ⟨h, _⟩
    · exact Or.inl h
    · exact Or.inr h
  have hfresh : ∀ o1 U, OwnedAt m o1 U → m.nid ∉ U.ids := fun o1 U hU hi => by
    have := (hh.alloc o1 U hU _ hi).2; omega
  -- the hole's addresses are distinct
  have hnn := HP_nodup_hole hr hnT
  simp only [ids_node, List.nodup_cons, List.mem_cons, not_or] at hnn
  -- an address of the new tree is one of the old tree's other than the
  -- hole's buffer, the new buffer, or one of `v`'s
  have hmem : ∀ i ∈ T'.ids, (i ∈ T.ids ∧ i ≠ d) ∨ i = d' ∨ i ∈ v.ids := by
    intro i hi
    rcases HP_mem_ids hr hnT hi with hi | ⟨hiT, hin⟩
    · simp only [ids_node, idsL_append, idsL_cons, idsL_nil, List.append_nil, List.mem_cons,
        List.mem_append] at hi
      rcases hi with rfl | rfl | hi | hi
      · exact Or.inl ⟨hcT, hnn.1.1⟩
      · exact Or.inr (Or.inl rfl)
      · exact Or.inl ⟨hesT i hi, fun h => hnn.2.1 (h ▸ hi)⟩
      · exact Or.inr (Or.inr hi)
    · exact Or.inl ⟨hiT, fun h => hin (by rw [h]; simp)⟩
  have hown : ∀ o1 U, OwnedAt ({ m with alloc := A', nid := N' }.set o ⟨true, some T'⟩) o1 U →
      (o1 = o ∧ U = T') ∨ (o1 ≠ o ∧ OwnedAt m o1 U) := by
    intro o1 U hU
    rcases ownedAt_set.mp hU with ⟨h1, h2⟩ | h
    · cases h2; exact Or.inl ⟨h1, rfl⟩
    · exact Or.inr h
  have hblk : BlkOwn ({ m with alloc := A', nid := N' }.set o ⟨true, some T'⟩) :=
    hh.blk.frame rfl hNle
      (fun i hi => hA i (fun h => hh.notPay hT (by rw [h]; exact hdT) hi)
        (fun h => by have := (hh.payAlloc hi).2; omega))
      (fun o1 U hU i hi hp => by
        rcases hown o1 U hU with ⟨_, rfl⟩ | ⟨_, h⟩
        · rcases hmem i hi with ⟨hiT, _⟩ | h | h
          · exact hh.notPay hT hiT hp
          · rcases hd'c with h' | h' <;> rw [h'] at h
            · exact hh.notPay hT (by rw [h]; exact hdT) hp
            · have := (hh.payAlloc hp).2; omega
          · exact hnp i h hp
        · exact hh.notPay h hi hp)
  refine ⟨fun o1 U hU => ?_, fun o1 o2 U1 U2 hne h1 h2 => ?_, fun o1 U hU i hi => ?_,
    hblk, hh.views⟩
  · -- nodup: the hole's addresses give way to the new node's
    rcases hown o1 U hU with ⟨_, hUT⟩ | ⟨_, h⟩
    · rw [hUT]
      obtain ⟨A, B, h1, h2⟩ := hr.ids_split
      rw [h2]
      have hnT1 := hnT
      rw [h1] at hnT1
      refine HP_nodup_mid hnT1 ?_ ?_
      · -- the new node's addresses are distinct (`HeapOK.grow`)
        simp only [ids_node, idsL_append, idsL_cons, idsL_nil, List.append_nil, List.nodup_cons,
          List.mem_cons, List.mem_append, not_or, List.nodup_append]
        refine ⟨⟨?_, hnn.1.2, fun h => hvT' c h hcT⟩, ⟨?_, ?_⟩, hnn.2.2, hnd, fun a ha b hb hab => ?_⟩
        · rcases hd'c with h | h
          · rw [h]; exact hnn.1.1
          · have := (halT c hcT).2; omega
        · rcases hd'c with h | h
          · rw [h]; exact hnn.2.1
          · exact fun h' => by have := (halT _ (hesT _ h')).2; omega
        · rcases hd'c with h | h
          · rw [h]; exact fun h' => hvT' d h' hdT
          · exact fun h' => by have := (hal _ h').2; omega
        · subst hab; exact hvT' a hb (hesT a ha)
      · -- each is the hole's, or new to the old tree
        intro i hi
        rw [← h1]
        simp only [ids_node, idsL_append, idsL_cons, idsL_nil, List.append_nil, List.mem_cons,
          List.mem_append] at hi ⊢
        rcases hi with hi | hi | hi | hi
        · exact Or.inl (Or.inl hi)
        · rcases hd'c with h | h
          · exact Or.inl (Or.inr (Or.inl (hi.trans h)))
          · exact Or.inr (fun hT0 => by have := (halT _ hT0).2; omega)
        · exact Or.inl (Or.inr (Or.inr hi))
        · exact Or.inr (hvT' i hi)
    · exact hh.nodup o1 U h
  · -- disj: the new tree's addresses are the old tree's, a fresh one, or `v`'s
    have key : ∀ o2 U, o2 ≠ o → OwnedAt m o2 U → ∀ i ∈ T'.ids, i ∉ U.ids := by
      intro o2 U ho2 hU i hi hiU
      rcases hmem i hi with ⟨hiT, _⟩ | hid' | hiv
      · exact hh.disj o o2 T U (Ne.symm ho2) hT hU i hiT hiU
      · rcases hd'c with h | h
        · exact hh.disj o o2 T U (Ne.symm ho2) hT hU i (by rw [hid', h]; exact hdT) hiU
        · exact hfresh o2 U hU (by rw [← h, ← hid']; exact hiU)
      · exact hdis o2 U hU i hiv hiU
    rcases hown o1 U1 h1 with ⟨ho1, hU1⟩ | ⟨ho1, h1'⟩ <;>
      rcases hown o2 U2 h2 with ⟨ho2, hU2⟩ | ⟨ho2, h2'⟩
    · exact absurd (ho1.trans ho2.symm) hne
    · rw [hU1]; exact key o2 U2 ho2 h2'
    · rw [hU2]; exact fun i hi hi' => key o1 U1 ho1 h1' i hi' hi
    · exact hh.disj o1 o2 U1 U2 hne h1' h2'
  · -- alloc: only the hole's buffer may be freed, and it occurs only there
    show A' i = true ∧ i < N'
    rcases hown o1 U hU with ⟨_, hUT⟩ | ⟨ho1, h⟩
    · rw [hUT] at hi
      rcases hmem i hi with ⟨hiT, hid⟩ | hid' | hiv
      · obtain ⟨ha, hlt⟩ := halT i hiT
        exact ⟨by rw [hA i hid (by omega)]; exact ha, by omega⟩
      · rw [hid']
        rcases hre with ⟨rfl, rfl, rfl⟩ | ⟨rfl, rfl, rfl⟩
        · exact halT _ hdT
        · exact ⟨by simp, by omega⟩
      · obtain ⟨ha, hlt⟩ := hal i hiv
        have hid : i ≠ d := fun h' => hvT' i hiv (h' ▸ hdT)
        exact ⟨by rw [hA i hid (by omega)]; exact ha, by omega⟩
    · obtain ⟨ha, hlt⟩ := hh.alloc o1 U h i hi
      have hid : i ≠ d := fun h' => hh.disj o o1 T U (Ne.symm ho1) hT h d hdT (h' ▸ hi)
      exact ⟨by rw [hA i hid (by omega)]; exact ha, by omega⟩

/-- A view in a tree whose hole kept some of its elements (and its type,
    cell and buffer) was in the old tree. -/
theorem HT_view_sub {t : Ty} {c d : Nat} {es es' : List Val} (hes : ∀ e ∈ es', e ∈ es)
    {T T' : Val} (hr : Repl (.node t c d es) (.node t c d es') T T') {d0 o0 l0 : Nat}
    (hv : Sub (.view d0 o0 l0) T') : Sub (.view d0 o0 l0) T := by
  induction hr with
  | here =>
    rcases hv.cases' with h | ⟨e, hc, hs⟩
    · cases h
    · cases hc with | elem he => exact Sub.child (hes _ he) hs
  | elem _ ih =>
    rcases hv.cases' with h | ⟨e, hc, hs⟩
    · cases h
    · cases hc with
      | elem he =>
        rcases List.mem_append.mp he with h | h
        · exact Sub.child (List.mem_append_left _ h) hs
        · rcases List.mem_cons.mp h with rfl | h
          · exact Sub.child (List.mem_append_right _ List.mem_cons_self) (ih hs)
          · exact Sub.child (List.mem_append_right _ (List.mem_cons_of_mem _ h)) hs
  | fst _ ih =>
    rcases hv.cases' with h | ⟨e, hc, hs⟩
    · cases h
    · cases hc with
      | fst => exact Sub.fst (ih hs)
      | snd => exact Sub.snd hs
  | snd _ ih =>
    rcases hv.cases' with h | ⟨e, hc, hs⟩
    · cases h
    · cases hc with
      | fst => exact Sub.fst hs
      | snd => exact Sub.snd (ih hs)
  | inl _ ih =>
    rcases hv.cases' with h | ⟨e, hc, hs⟩
    · cases h
    · cases hc with | inl => exact Sub.inl (ih hs)
  | inr _ ih =>
    rcases hv.cases' with h | ⟨e, hc, hs⟩
    · cases h
    · cases hc with | inr => exact Sub.inr (ih hs)
  | pkg _ ih =>
    rcases hv.cases' with h | ⟨e, hc, hs⟩
    · cases h
    · cases hc with | pkg => exact Sub.pkg (ih hs)

/-- ... and so was a node with the same buffer: a node of the new tree is
    one of the old tree, or the old one at its place with the hole changed in
    it (which keeps its buffer). -/
theorem HT_node_sub {t : Ty} {c d : Nat} {es es' : List Val} (hes : ∀ e ∈ es', e ∈ es)
    {T T' : Val} (hr : Repl (.node t c d es) (.node t c d es') T T') {u : Ty} {c0 d0 : Nat}
    {es0 : List Val} (hn : Sub (.node u c0 d0 es0) T') :
    ∃ u' c0' es0', Sub (.node u' c0' d0 es0') T := by
  induction hr with
  | here =>
    rcases hn.cases' with h | ⟨e, hc, hs⟩
    · cases h; exact ⟨_, _, _, Sub.refl _⟩
    · cases hc with | elem he => exact ⟨_, _, _, Sub.child (hes _ he) hs⟩
  | elem _ ih =>
    rcases hn.cases' with h | ⟨e, hc, hs⟩
    · cases h; exact ⟨_, _, _, Sub.refl _⟩
    · cases hc with
      | elem he =>
        rcases List.mem_append.mp he with h | h
        · exact ⟨_, _, _, Sub.child (List.mem_append_left _ h) hs⟩
        · rcases List.mem_cons.mp h with rfl | h
          · obtain ⟨u', c0', es0', h'⟩ := ih hs
            exact ⟨u', c0', es0', Sub.child (List.mem_append_right _ List.mem_cons_self) h'⟩
          · exact ⟨_, _, _, Sub.child (List.mem_append_right _ (List.mem_cons_of_mem _ h)) hs⟩
  | fst _ ih =>
    rcases hn.cases' with h | ⟨e, hc, hs⟩
    · cases h
    · cases hc with
      | fst => obtain ⟨u', c0', es0', h'⟩ := ih hs; exact ⟨u', c0', es0', Sub.fst h'⟩
      | snd => exact ⟨_, _, _, Sub.snd hs⟩
  | snd _ ih =>
    rcases hn.cases' with h | ⟨e, hc, hs⟩
    · cases h
    · cases hc with
      | fst => exact ⟨_, _, _, Sub.fst hs⟩
      | snd => obtain ⟨u', c0', es0', h'⟩ := ih hs; exact ⟨u', c0', es0', Sub.snd h'⟩
  | inl _ ih =>
    rcases hn.cases' with h | ⟨e, hc, hs⟩
    · cases h
    · cases hc with
      | inl => obtain ⟨u', c0', es0', h'⟩ := ih hs; exact ⟨u', c0', es0', Sub.inl h'⟩
  | inr _ ih =>
    rcases hn.cases' with h | ⟨e, hc, hs⟩
    · cases h
    · cases hc with
      | inr => obtain ⟨u', c0', es0', h'⟩ := ih hs; exact ⟨u', c0', es0', Sub.inr h'⟩
  | pkg _ ih =>
    rcases hn.cases' with h | ⟨e, hc, hs⟩
    · cases h
    · cases hc with
      | pkg => obtain ⟨u', c0', es0', h'⟩ := ih hs; exact ⟨u', c0', es0', Sub.pkg h'⟩

/-- A tree whose hole kept some of its elements views itself no more than
    the old tree did (as `SelfFree.shrink`, at any depth). -/
theorem HT_selfFree {t : Ty} {c d : Nat} {es es' : List Val} (hes : ∀ e ∈ es', e ∈ es)
    {T T' : Val} (hr : Repl (.node t c d es) (.node t c d es') T T') (hs : SelfFree T) :
    SelfFree T' := fun d0 o0 l0 hv u c0 es0 hn => by
  obtain ⟨u', c0', es0', h⟩ := HT_node_sub hes hr hn
  exact hs d0 o0 l0 (HT_view_sub hes hr hv) u' c0' es0' h

/-- The addresses of a truncated tree: those it kept, then those it dropped,
    are the old tree's (`Repl.ids_split`). -/
theorem HT_ids_perm {T T' : Val} {t : Ty} {c d n : Nat} {es : List Val}
    (hr : Repl (.node t c d es) (.node t c d (es.take n)) T T') :
    List.Perm T.ids (T'.ids ++ idsL (es.drop n)) := by
  obtain ⟨A, B, h1, h2⟩ := hr.ids_split
  have hes : idsL es = idsL (es.take n) ++ idsL (es.drop n) := by
    rw [← idsL_append, List.take_append_drop]
  rw [h1, h2]
  simp only [ids_node, hes, List.append_assoc, List.cons_append]
  exact List.Perm.append_left A (List.Perm.cons c (List.Perm.cons d
    (List.Perm.append_left _ List.perm_append_comm)))

/-- A truncation of a node of an owned tree, what it drops freed. -/
theorem HeapOK.editTrunc {m : Mem} (hh : HeapOK m) {o : Var} {T T' : Val} {t : Ty} {c d n : Nat}
    {es : List Val} (hT : m.st o = some ⟨true, some T⟩) {a' : Nat → Bool}
    (hf : FreesL m.alloc (es.drop n) a')
    (hr : Repl (.node t c d es) (.node t c d (es.take n)) T T') :
    HeapOK ({ m with alloc := a' }.set o ⟨true, some T'⟩) := by
  have hperm := HT_ids_perm hr
  -- the new tree's addresses are distinct, the old tree's, and none dropped
  obtain ⟨hnT', -, hdisj⟩ := List.nodup_append.mp (hperm.nodup_iff.mp (hh.nodup o T hT))
  have hsub : ∀ i ∈ T'.ids, i ∈ T.ids := fun i hi => hperm.symm.subset (List.mem_append_left _ hi)
  -- what is dropped is the old tree's, so no other owner's
  have hdrop : ∀ i ∈ idsL (es.drop n), i ∈ T.ids := fun i hi => hr.sub.ids i (ids_drop_sub hi)
  have hown : ∀ x U, OwnedAt ({ m with alloc := a' }.set o ⟨true, some T'⟩) x U →
      (x = o ∧ U = T') ∨ (x ≠ o ∧ OwnedAt m x U) := by
    intro x U hU
    rcases ownedAt_set.mp hU with ⟨h1, h2⟩ | h
    · cases h2; exact Or.inl ⟨h1, rfl⟩
    · exact Or.inr h
  have hblk : BlkOwn ({ m with alloc := a' }.set o ⟨true, some T'⟩) :=
    hh.blk.frame rfl (Nat.le_refl _)
      (fun i hi => hf.other (fun h => hh.notPay hT (hdrop i h) hi))
      (fun x U hU i hi hp => by
        rcases hown x U hU with ⟨_, rfl⟩ | ⟨_, h⟩
        · exact hh.notPay hT (hsub i hi) hp
        · exact hh.notPay h hi hp)
  refine ⟨fun x U hU => ?_, fun x y U V hne hx hy => ?_, fun x U hU i hi => ?_,
    hblk, hh.views⟩
  · rcases hown x U hU with ⟨_, rfl⟩ | ⟨_, h⟩
    · exact hnT'
    · exact hh.nodup x U h
  · rcases hown x U hx with ⟨hxo, hU⟩ | ⟨hxo, hx'⟩ <;>
      rcases hown y V hy with ⟨hyo, hV⟩ | ⟨hyo, hy'⟩
    · exact absurd (hxo.trans hyo.symm) hne
    · subst hxo hU
      exact fun i hi => hh.disj _ y T V hne hT hy' i (hsub i hi)
    · subst hyo hV
      exact fun i hi hi' => hh.disj _ x T U (Ne.symm hne) hT hx' i (hsub i hi') hi
    · exact hh.disj x y U V hne hx' hy'
  · show a' i = true ∧ i < m.nid
    rcases hown x U hU with ⟨_, rfl⟩ | ⟨hxo, h⟩
    · have hni : i ∉ idsL (es.drop n) := fun h => hdisj i hi i h rfl
      obtain ⟨ha, hlt⟩ := hh.alloc o T hT i (hsub i hi)
      exact ⟨by rw [hf.other hni]; exact ha, hlt⟩
    · have hni : i ∉ idsL (es.drop n) := fun h' =>
        hh.disj o x T U (Ne.symm hxo) hT h i (hdrop i h') hi
      obtain ⟨ha, hlt⟩ := hh.alloc x U h i hi
      exact ⟨by rw [hf.other hni]; exact ha, hlt⟩

/-- Two values, each a part of the other, are the same. -/
theorem DSH_sub_antisymm {a b : Val} (h1 : Sub a b) (h2 : Sub b a) : a = b := by
  rcases h1.cases' with h | ⟨e, hc, hs⟩
  · exact h
  · exact (Below.not_self (Sub.of_below_sub ⟨e, hc, hs⟩ h2)).elim

/-- A node at the top of a tree with distinct addresses that lies in the
    hole of a rewrite is the hole itself, and the replacement is at the top
    of the new tree: the rewrite goes down the node's own path (a hole in a
    sibling part would hold a second copy of the node's address `i`) to the
    node, which holds the hole and lies in it. -/
theorem DSH_top_hole {t : Ty} {c d : Nat} {es : List Val} {n' N : Val} {i : Nat} (hi : i ∈ N.ids) :
    ∀ {T T' : Val}, Top N T → Repl (.node t c d es) n' T T' → T.ids.Nodup →
      Sub N (.node t c d es) → N = .node t c d es ∧ Top n' T' := by
  intro T T' htop
  induction htop generalizing T' with
  | refl =>
    intro hr _ hs
    have heq := DSH_sub_antisymm hs hr.sub
    subst heq
    exact ⟨rfl, by rw [hr.here_inv]; exact Top.refl _⟩
  | @fst a b h ih =>
    intro hr hnd hs
    simp only [ids_pair, List.nodup_append] at hnd
    cases hr with
    | fst hr' =>
      obtain ⟨h1, h2⟩ := ih hr' hnd.1 hs
      exact ⟨h1, Top.fst h2⟩
    | snd hr' => exact (hnd.2.2 i (h.sub.ids i hi) i ((hs.trans hr'.sub).ids i hi) rfl).elim
  | @snd a b h ih =>
    intro hr hnd hs
    simp only [ids_pair, List.nodup_append] at hnd
    cases hr with
    | fst hr' => exact (hnd.2.2 i ((hs.trans hr'.sub).ids i hi) i (h.sub.ids i hi) rfl).elim
    | snd hr' =>
      obtain ⟨h1, h2⟩ := ih hr' hnd.2.1 hs
      exact ⟨h1, Top.snd h2⟩
  | inl _ ih =>
    intro hr hnd hs
    cases hr with
    | inl hr' =>
      obtain ⟨h1, h2⟩ := ih hr' (by simpa using hnd) hs
      exact ⟨h1, Top.inl h2⟩
  | inr _ ih =>
    intro hr hnd hs
    cases hr with
    | inr hr' =>
      obtain ⟨h1, h2⟩ := ih hr' (by simpa using hnd) hs
      exact ⟨h1, Top.inr h2⟩
  | pkg _ ih =>
    intro hr hnd hs
    cases hr with
    | pkg hr' =>
      obtain ⟨h1, h2⟩ := ih hr' (by simpa using hnd) hs
      exact ⟨h1, Top.pkg h2⟩

/-- A rewrite keeps a tree well-formed at its type when the replacement is
    well-formed at every type the hole is. -/
theorem DSH_repl_wf {n n' : Val} (hn : ∀ σ, WFv σ n → WFv σ n') {T T' : Val} (hr : Repl n n' T T') :
    ∀ {τ : Ty}, WFv τ T → WFv τ T' := by
  induction hr with
  | here => exact fun h => hn _ h
  | @elem t c d pre post e e' _ ih =>
    intro τ h
    refine WFv.rewrap h ?_
    peel_dtor τ τ' hnd h
    cases h with
    | node hes =>
      refine WFv.node fun x hx => ?_
      rcases List.mem_append.mp hx with hx | hx
      · exact hes x (List.mem_append_left _ hx)
      · rcases List.mem_cons.mp hx with rfl | hx
        · exact ih (hes e (List.mem_append_right _ (List.mem_cons_self ..)))
        · exact hes x (List.mem_append_right _ (List.mem_cons_of_mem _ hx))
    | dtor => exact absurd rfl (hnd _ _)
    | mus => peel_mu
    | mup => peel_mu
  | fst _ ih =>
    intro τ h
    refine WFv.rewrap h ?_
    peel_dtor τ τ' hnd h
    cases h with
    | pair ha hb => exact WFv.pair (ih ha) hb
    | dtor => exact absurd rfl (hnd _ _)
    | mus => peel_mu
    | mup => peel_mu
  | snd _ ih =>
    intro τ h
    refine WFv.rewrap h ?_
    peel_dtor τ τ' hnd h
    cases h with
    | pair ha hb => exact WFv.pair ha (ih hb)
    | dtor => exact absurd rfl (hnd _ _)
    | mus => peel_mu
    | mup => peel_mu
  | inl _ ih =>
    intro τ h
    refine WFv.rewrap h ?_
    peel_dtor τ τ' hnd h
    cases h with
    | inl ha => exact WFv.inl (ih ha)
    | dtor => exact absurd rfl (hnd _ _)
    | mus => peel_mu
    | mup => peel_mu
  | inr _ ih =>
    intro τ h
    refine WFv.rewrap h ?_
    peel_dtor τ τ' hnd h
    cases h with
    | inr ha => exact WFv.inr (ih ha)
    | dtor => exact absurd rfl (hnd _ _)
    | mus => peel_mu
    | mup => peel_mu
  | pkg _ ih =>
    intro τ h
    refine WFv.rewrap h ?_
    peel_dtor τ τ' hnd h
    cases h with
    | pkg ha hq => exact WFv.pkg (ih ha) hq
    | dtor => exact absurd rfl (hnd _ _)
    | mus => peel_mu
    | mup => peel_mu

/-- A view stored in the new tree is stored in the old one, when the
    replacement stores it at no type the hole is well-formed at. -/
theorem DSH_viewIn {n n' : Val} {s : Ty} {v : Val} (hn : ∀ σ, WFv σ n → ¬ ViewIn σ n' s v)
    {T T' : Val} (hr : Repl n n' T T') : ∀ {τ : Ty}, WFv τ T → ViewIn τ T' s v → ViewIn τ T s v := by
  induction hr with
  | here => exact fun hw hv => (hn _ hw hv).elim
  | @elem t c d pre post e e' _ ih =>
    intro τ hw hv
    peel_dtor τ τ' hnd hw
    cases hw with
    | node hes =>
      cases hv with
      | child hx hv' =>
        rcases List.mem_append.mp hx with hx | hx
        · exact ViewIn.child (List.mem_append_left _ hx) hv'
        · rcases List.mem_cons.mp hx with rfl | hx
          · exact ViewIn.child (List.mem_append_right _ (List.mem_cons_self ..))
              (ih (hes e (List.mem_append_right _ (List.mem_cons_self ..))) hv')
          · exact ViewIn.child (List.mem_append_right _ (List.mem_cons_of_mem _ hx)) hv'
    | dtor => exact absurd rfl (hnd _ _)
    | mus => peel_mu
    | mup => peel_mu
  | fst _ ih =>
    intro τ hw hv
    peel_dtor τ τ' hnd hw
    cases hw with
    | pair ha _ =>
      cases hv with
      | fst hv' => exact ViewIn.fst (ih ha hv')
      | snd hv' => exact ViewIn.snd hv'
    | dtor => exact absurd rfl (hnd _ _)
    | mus => peel_mu
    | mup => peel_mu
  | snd _ ih =>
    intro τ hw hv
    peel_dtor τ τ' hnd hw
    cases hw with
    | pair _ hb =>
      cases hv with
      | fst hv' => exact ViewIn.fst hv'
      | snd hv' => exact ViewIn.snd (ih hb hv')
    | dtor => exact absurd rfl (hnd _ _)
    | mus => peel_mu
    | mup => peel_mu
  | inl _ ih =>
    intro τ hw hv
    peel_dtor τ τ' hnd hw
    cases hw with
    | inl ha => cases hv with | inl hv' => exact ViewIn.inl (ih ha hv')
    | dtor => exact absurd rfl (hnd _ _)
    | mus => peel_mu
    | mup => peel_mu
  | inr _ ih =>
    intro τ hw hv
    peel_dtor τ τ' hnd hw
    cases hw with
    | inr ha => cases hv with | inr hv' => exact ViewIn.inr (ih ha hv')
    | dtor => exact absurd rfl (hnd _ _)
    | mus => peel_mu
    | mup => peel_mu
  | pkg _ ih =>
    intro τ hw hv
    peel_dtor τ τ' hnd hw
    cases hw with
    | pkg ha => cases hv with | pkg hv' hqv => exact ViewIn.pkg (ih ha hv') hqv
    | dtor => exact absurd rfl (hnd _ _)
    | mus => peel_mu
    | mup => peel_mu

/-- A replacement that captures nothing by name adds nothing to what the
    tree captures by name (`Repl.names_split`). -/
theorem DSH_namesIn {n n' T T' : Val} (hr : Repl n n' T T') (hn' : n'.names = []) {H : List Dep}
    (h : NamesIn T H) : NamesIn T' H := by
  obtain ⟨A, B, h1, h2⟩ := hr.names_split
  intro c hc
  apply h c
  rw [h2, hn'] at hc
  rw [h1]
  simp only [List.append_nil, List.mem_append] at hc ⊢
  rcases hc with hc | hc
  · exact Or.inl (Or.inl hc)
  · exact Or.inr hc

/-! ### AGORA-2256: a change inside one field of a struct leaves the others

A node in the field at path `p` of an owner's tree is rewritten: that field holds
the new node, and a field apart from it (`apart`) is the tree it was. So whatever
a dependency on such a field lands, it lands still. -/

theorem repl_fieldAt {n n' : Val} {a : Nat} (ha : a ∈ n.ids) : ∀ {p : List Bool} {T T' v : Val},
    Repl n n' T T' → T.ids.Nodup → fieldAt p T = some v → Sub n v →
      (∃ v', fieldAt p T' = some v' ∧ Repl n n' v v') ∧
      ∀ q, apart p q = true → fieldAt q T' = fieldAt q T := by
  intro p
  induction p with
  | nil => intro T T' v hr _ hf _; cases hf; exact ⟨⟨_, rfl, hr⟩, fun q h => by cases h⟩
  | cons b p ih =>
    intro T T' v hr hnd hf hs
    have hbel : Below n T := fieldAt_below (by simp) hf hs
    cases T <;> first | (cases b <;> cases hf; done) | skip
    rename_i A B
    have hnd' := hnd
    rw [ids_pair, List.nodup_append] at hnd'
    obtain ⟨hA, hB, hdisj⟩ := hnd'
    cases b with
    | false =>
      have hf' : fieldAt p A = some v := hf
      cases hr with
      | here => exact (Below.not_self hbel).elim
      | fst hr' =>
        obtain ⟨h1, h2⟩ := ih hr' hA hf' hs
        refine ⟨h1, fun q hq => ?_⟩
        cases q with
        | nil => cases hq
        | cons c q => cases c with
          | false => exact h2 q (by simpa [apart] using hq)
          | true => rfl
      | snd hr' =>
        exact (hdisj a ((hs.trans (fieldAt_sub hf')).ids a ha) a (hr'.sub.ids a ha) rfl).elim
    | true =>
      have hf' : fieldAt p B = some v := hf
      cases hr with
      | here => exact (Below.not_self hbel).elim
      | snd hr' =>
        obtain ⟨h1, h2⟩ := ih hr' hB hf' hs
        refine ⟨h1, fun q hq => ?_⟩
        cases q with
        | nil => cases hq
        | cons c q => cases c with
          | true => exact h2 q (by simpa [apart] using hq)
          | false => rfl
      | fst hr' =>
        exact (hdisj a (hr'.sub.ids a ha) a ((hs.trans (fieldAt_sub hf')).ids a ha) rfl).elim

section KeepFld
variable {m m' : Mem} {o : Var} {T T' : Val} {q : List Bool}

theorem landsFld_keep (hq : fieldAt q T' = fieldAt q T) {N : Val} (h : Lands (.fld q) N T) :
    Lands (.fld q) N T' := by
  rcases h with ⟨h, _⟩ | ⟨h, _⟩ | ⟨h, _⟩ | ⟨_, h, _⟩ | ⟨h, _⟩ | ⟨p, v, hk, hp, hv, hs⟩ <;> try (exact nomatch h)
  cases hk
  exact Or.inr (Or.inr (Or.inr (Or.inr (Or.inr ⟨q, v, rfl, hp, by rw [hq]; exact hv, hs⟩))))

theorem rootFld (hT : m.st o = some ⟨true, some T⟩) {n0 : Val} (h : RootAt m ⟨o, .fld q⟩ n0) : n0 = T := by
  have h' : m.st o = some ⟨true, some n0⟩ := h
  rw [hT] at h'; cases h'; rfl

theorem landedFld_keep (hT : m.st o = some ⟨true, some T⟩) (hT' : m'.st o = some ⟨true, some T'⟩)
    (hq : fieldAt q T' = fieldAt q T) {N : Val} (h : Landed m ⟨o, .fld q⟩ N) : Landed m' ⟨o, .fld q⟩ N := by
  rcases h with ⟨n0, hr, hl⟩ | ⟨hk, _⟩
  · cases rootFld hT hr; exact Or.inl ⟨_, .own hT' _, landsFld_keep hq hl⟩
  · cases hk

theorem vkeepFld (hT : m.st o = some ⟨true, some T⟩) (hT' : m'.st o = some ⟨true, some T'⟩)
    (hq : fieldAt q T' = fieldAt q T) : VKeep m m' ⟨o, .fld q⟩ := by
  intro dd o' l s ⟨c', es2, hks, hla, hl, hw⟩
  exact ⟨c', es2, hks, landedFld_keep hT hT' hq hla, hl, hw⟩

theorem hkeepFld (hT : m.st o = some ⟨true, some T⟩) (hT' : m'.st o = some ⟨true, some T'⟩)
    (hq : fieldAt q T' = fieldAt q T) : HKeep m m' ⟨o, .fld q⟩ := by
  refine ⟨fun c2 t2 H hH hb ⟨d2, es2, hla, hw, hv, hn, hsh⟩ => ?_, fun k2 p2 _ hla => ?_,
    fun k2 hla => ?_, elemKeep_same fun _ _ _ _ _ _ hla => landedFld_keep hT hT' hq hla⟩
  · exact ⟨d2, es2, landedFld_keep hT hT' hq hla, hw, hv.keep hH (BlkLe.of_eq hb), hn, hsh.of_blk hb⟩
  · rcases hla with ⟨n0, hr, hl⟩ | ⟨hk, _⟩
    · cases rootFld hT hr; exact Or.inl ⟨_, .own hT' _, landsFld_keep hq hl⟩
    · cases hk
  · obtain ⟨n0, hr, hl⟩ := hla
    cases rootFld hT hr; exact ⟨_, .own hT' _, landsFld_keep hq hl⟩

end KeepFld

/-- A borrow of a node at the top of `o`'s tree (`⟨o, .self⟩`) stays valid:
    the borrowed node is the rewritten one (now `n'`, which holds no view),
    holds it (it keeps its cell and type, and holds fewer views), or is apart
    from it. Distinct addresses (`hnd`) make the hole the only occurrence. -/
theorem deep_self_hkeep {m m' : Mem} {o : Var} {T T' : Val} {t : Ty} {c d d' : Nat}
    {es es' : List Val} (hT : m.st o = some ⟨true, some T⟩) (hT' : m'.st o = some ⟨true, some T'⟩)
    (hnd : T.ids.Nodup) (hr : Repl (.node t c d es) (.node t c d' es') T T')
    (hw' : WFv (.vec t) (.node t c d' es')) (hhv : t.holdsView = false)
    (hsh' : SharesOK m' (.vec t) (.node t c d' es')) : HKeep m m' ⟨o, .self⟩ := by
  refine ⟨fun c2 t2 H hH hb ⟨d2, es2, hlan, hw, hv, hnm, hsh⟩ => ?_, fun k p _ hla => ?_, fun k hla => ?_,
    fun s3 d3 H3 hsv hH3 hb3 ⟨c3, es3, hla3, hw3, hvs3⟩ => ?_⟩
  rotate_left
  · -- a share at the top of the tree stays at its top
    obtain ⟨n0, hrn, hl⟩ := hla.root (by intro h; cases h)
    have htop := rootNode_own hT hrn
    rcases hl with ⟨_, rfl⟩ | ⟨h, _⟩ | ⟨h, _⟩ | ⟨_, h, _⟩ | ⟨h_o, _⟩ | ⟨_, _, h_f, _⟩
    · exact Or.inl ⟨_, Or.inl ⟨T', hT', Repl.top_share hr htop⟩, Or.inl ⟨rfl, rfl⟩⟩
    · cases h
    · cases h
    · cases h
    · cases h_o
    · cases h_f
  · -- A3.5's third cut: so does a cell share
    obtain ⟨n0, hrn, hl⟩ := hla
    have htop := rootNode_own hT hrn
    rcases hl with ⟨_, rfl⟩ | ⟨h, _⟩ | ⟨h, _⟩ | ⟨_, h, _⟩ | ⟨h_o, _⟩ | ⟨_, _, h_f, _⟩
    · exact ⟨_, Or.inl ⟨T', hT', hr.top_cell htop⟩, Or.inl ⟨rfl, rfl⟩⟩
    · cases h
    · cases h
    · cases h
    · cases h_o
    · cases h_f
  · -- AGORA-1408: a buffer of view-holding elements at the top: apart from
    -- the hole, or holding it, its elements' views as before (the hole
    -- holds none)
    obtain ⟨n0, hrn, hl3⟩ := hla3.root (by intro h; cases h)
    have htop := rootNode_own hT hrn
    have hN : Val.node s3 c3 d3 es3 = n0 := by
      rcases hl3 with ⟨_, h⟩ | ⟨h, _⟩ | ⟨h, _⟩ | ⟨_, h, _⟩ | ⟨h_o, _⟩ | ⟨_, _, h_f, _⟩
      · exact h
      · cases h
      · cases h
      · cases h
      · cases h_o
      · cases h_f
    subst hN
    rcases hr.top htop with hs | ⟨N', ht', rfl | hr'⟩
    · obtain ⟨heq, _⟩ := DSH_top_hole (i := c3) (by simp) htop hr hnd hs
      cases heq; rw [hhv] at hsv; cases hsv
    · exact ⟨c3, es3, Or.inl ⟨_, Or.inl ⟨T', hT', ht'⟩, Or.inl ⟨rfl, rfl⟩⟩, hw3, hvs3.keep hH3 (BlkLe.of_eq hb3)⟩
    · rcases hr'.node_shape with ⟨heq, rfl⟩ | ⟨es2', rfl⟩
      · cases heq; rw [hhv] at hsv; cases hsv
      · refine ⟨c3, es2', Or.inl ⟨_, Or.inl ⟨T', hT', ht'⟩, Or.inl ⟨rfl, rfl⟩⟩,
          DSH_repl_wf (fun σ h => h.node_hole hw') hr' hw3, fun s v hin => ?_⟩
        have hin0 := DSH_viewIn (fun σ h hin' => by
          have := hin'.holdsView
          rw [← Ty.holdsView_undtor, h.node_ty] at this
          simp [Ty.holdsView, hhv] at this) hr' hw3 hin
        obtain ⟨d0, o0, l0, rfl, ⟨dep, hd, ha⟩ | hsv'⟩ := hvs3 s v hin0
        · exact ⟨d0, o0, l0, rfl, .inl ⟨dep, hd, hH3 dep hd _ _ _ _ ha⟩⟩
        · exact ⟨d0, o0, l0, rfl, .inr (by sview_keep hsv')⟩
  obtain ⟨n0, hrn, hla⟩ := hlan.root (by intro h; cases h)
  have htop := rootNode_own hT hrn
  have hN : Val.node t2 c2 d2 es2 = n0 := by
    rcases hla with ⟨_, h⟩ | ⟨h, _⟩ | ⟨h, _⟩ | ⟨_, h, _⟩ | ⟨h_o, _⟩ | ⟨_, _, h_f, _⟩
    · exact h
    · cases h
    · cases h
    · cases h
    · cases h_o
    · cases h_f
  subst hN
  -- the rewritten node itself: now `n'`, where the hole was, holding no view
  have hself : Top (.node t c d' es') T' → HrefAt m' ⟨o, .self⟩ c t H := fun ht' =>
    ⟨d', es', Or.inl ⟨_, Or.inl ⟨T', hT', ht'⟩, Or.inl ⟨rfl, rfl⟩⟩, hw', no_views hhv _ _ _,
      no_names hw' hhv _, hsh'⟩
  rcases hr.top htop with hs | ⟨N', ht', rfl | hr'⟩
  · -- inside the hole: the hole itself, its addresses being distinct
    obtain ⟨heq, ht'⟩ := DSH_top_hole (i := c2) (by simp) htop hr hnd hs
    cases heq
    exact hself ht'
  · -- apart from the hole: unchanged, its views valid as before
    exact ⟨d2, es2, Or.inl ⟨_, Or.inl ⟨T', hT', ht'⟩, Or.inl ⟨rfl, rfl⟩⟩, hw, hv.keep hH (BlkLe.of_eq hb), hnm, hsh.of_blk hb⟩
  · rcases hr'.node_shape with ⟨heq, rfl⟩ | ⟨es2', rfl⟩
    · cases heq
      exact hself ht'
    · -- holding the hole: same type and cell, the hole's views gone
      refine ⟨d2, es2', Or.inl ⟨_, Or.inl ⟨T', hT', ht'⟩, Or.inl ⟨rfl, rfl⟩⟩, ?_, ?_, ?_, ?_⟩
      · exact DSH_repl_wf (fun σ h => h.node_hole hw') hr' hw
      · intro s v hin
        have hin0 := DSH_viewIn (fun σ h hin' => by
          have := hin'.holdsView
          rw [← Ty.holdsView_undtor, h.node_ty] at this
          simp [Ty.holdsView, hhv] at this) hr' hw hin
        obtain ⟨d0, o0, l0, rfl, ⟨dep, hd, ha⟩ | hsv⟩ := hv s v hin0
        · exact ⟨d0, o0, l0, rfl, .inl ⟨dep, hd, hH dep hd _ _ _ _ ha⟩⟩
        · exact ⟨d0, o0, l0, rfl, .inr (by sview_keep hsv)⟩
      · exact DSH_namesIn hr' (hw'.names_nil (by simpa [Ty.holdsView] using hhv)) hnm
      · exact SharesOK.repl hsh' hr' hw (hsh.of_blk hb)

/-- A hole strictly inside a tree is rewritten strictly inside it: the
    rewrite is not at the top (`Below.not_self`), so it is in a part. -/
theorem EHA_repl_below {n n' T T' : Val} (hr : Repl n n' T T') (hb : Below n T) : Below n' T' := by
  cases hr with
  | here => exact (Below.not_self hb).elim
  | elem hr' => exact ⟨_, Child.elem (List.mem_append_right _ (List.mem_cons_self ..)), hr'.sub'⟩
  | fst hr' => exact ⟨_, Child.fst, hr'.sub'⟩
  | snd hr' => exact ⟨_, Child.snd, hr'.sub'⟩
  | inl hr' => exact ⟨_, Child.inl, hr'.sub'⟩
  | inr hr' => exact ⟨_, Child.inr, hr'.sub'⟩
  | pkg hr' => exact ⟨_, Child.pkg, hr'.sub'⟩

/-- AGORA-374: …and a hole inside element `j` of a node whose addresses
    are distinct is rewritten inside element `j`: a hole that holds an
    address (`ha`) lies in that element alone, so the rewrite is there. -/
theorem EHA_repl_belowAt {n n' T T' : Val} (hr : Repl n n' T T') {j : Nat} (hb : BelowAt j n T)
    (hnd : T.ids.Nodup) {a : Nat} (ha : a ∈ n.ids) : BelowAt j n' T' := by
  obtain ⟨ty, c, d, es, e, rfl, he, hs⟩ := hb
  cases hr with
  | here => exact (Below.not_self (BelowAt.below ⟨ty, c, d, es, e, rfl, he, hs⟩)).elim
  | @elem _ _ _ pre post e0 e0' hr' =>
    simp only [ids_node, List.nodup_cons] at hnd
    have hk : (pre ++ e0 :: post)[pre.length]? = some e0 := by simp
    have hj := nodup_idsL_index hnd.2.2 he hk (hs.ids a ha) (hr'.sub.ids a ha)
    subst hj
    exact ⟨_, _, _, _, e0', rfl, by simp, hr'.sub'⟩

/-- AGORA-374: a hole inside element `j` of a node at the top of a tree
    whose addresses are distinct is rewritten inside element `j` of that
    node's counterpart, at the top of the new tree. -/
theorem EHA_belowAt_hole {n n' n0 T T' : Val} (ht : Top n0 T) {j : Nat} (hb : BelowAt j n n0)
    (hr : Repl n n' T T') (hnd : T.ids.Nodup) {i : Nat} (hi : i ∈ n.ids) :
    ∃ n0', Top n0' T' ∧ BelowAt j n' n0' := by
  induction ht generalizing T' with
  | refl => exact ⟨T', Top.refl _, EHA_repl_belowAt hr hb hnd hi⟩
  | @fst a b h ih =>
    cases hr with
    | here => exact (Below.not_self (Sub.of_below_sub hb.below (Sub.fst h.sub))).elim
    | fst hr' =>
      simp only [ids_pair, List.nodup_append] at hnd
      obtain ⟨n0', h1, h2⟩ := ih hr' hnd.1
      exact ⟨n0', Top.fst h1, h2⟩
    | snd hr' =>
      simp only [ids_pair, List.nodup_append] at hnd
      exact (hnd.2.2 i ((hb.below.sub.trans h.sub).ids i hi) i (hr'.sub.ids i hi) rfl).elim
  | @snd a b h ih =>
    cases hr with
    | here => exact (Below.not_self (Sub.of_below_sub hb.below (Sub.snd h.sub))).elim
    | fst hr' =>
      simp only [ids_pair, List.nodup_append] at hnd
      exact (hnd.2.2 i (hr'.sub.ids i hi) i ((hb.below.sub.trans h.sub).ids i hi) rfl).elim
    | snd hr' =>
      simp only [ids_pair, List.nodup_append] at hnd
      obtain ⟨n0', h1, h2⟩ := ih hr' hnd.2.1
      exact ⟨n0', Top.snd h1, h2⟩
  | @inl a h ih =>
    cases hr with
    | here => exact (Below.not_self (Sub.of_below_sub hb.below (Sub.inl h.sub))).elim
    | inl hr' =>
      obtain ⟨n0', h1, h2⟩ := ih hr' (by simpa using hnd)
      exact ⟨n0', Top.inl h1, h2⟩
  | @inr a h ih =>
    cases hr with
    | here => exact (Below.not_self (Sub.of_below_sub hb.below (Sub.inr h.sub))).elim
    | inr hr' =>
      obtain ⟨n0', h1, h2⟩ := ih hr' (by simpa using hnd)
      exact ⟨n0', Top.inr h1, h2⟩
  | @pkg a fs te ms cs h ih =>
    cases hr with
    | here => exact (Below.not_self (Sub.of_below_sub hb.below (Sub.pkg h.sub))).elim
    | pkg hr' =>
      obtain ⟨n0', h1, h2⟩ := ih hr' (by simpa using hnd)
      exact ⟨n0', Top.pkg h1, h2⟩

/-- A hole at the top of a tree whose addresses are distinct is rewritten
    at the top of the new one: a hole that holds an address (`hi`) occurs
    once, so the rewrite follows the same fields and payloads. -/
theorem EHA_top_hole {n n' T T' : Val} (ht : Top n T) (hr : Repl n n' T T') (hnd : T.ids.Nodup)
    {i : Nat} (hi : i ∈ n.ids) : Top n' T' := by
  induction ht generalizing T' with
  | refl => rw [hr.here_inv]; exact Top.refl _
  | @fst a b h ih =>
    cases hr with
    | here => exact (Below.not_self ⟨a, Child.fst, h.sub⟩).elim
    | fst hr' =>
      simp only [ids_pair, List.nodup_append] at hnd
      exact Top.fst (ih hr' hnd.1)
    | snd hr' =>
      simp only [ids_pair, List.nodup_append] at hnd
      exact (hnd.2.2 i (h.sub.ids i hi) i (hr'.sub.ids i hi) rfl).elim
  | @snd a b h ih =>
    cases hr with
    | here => exact (Below.not_self ⟨b, Child.snd, h.sub⟩).elim
    | fst hr' =>
      simp only [ids_pair, List.nodup_append] at hnd
      exact (hnd.2.2 i (hr'.sub.ids i hi) i (h.sub.ids i hi) rfl).elim
    | snd hr' =>
      simp only [ids_pair, List.nodup_append] at hnd
      exact Top.snd (ih hr' hnd.2.1)
  | @inl a h ih =>
    cases hr with
    | here => exact (Below.not_self ⟨a, Child.inl, h.sub⟩).elim
    | inl hr' => exact Top.inl (ih hr' (by simpa using hnd))
  | @inr a h ih =>
    cases hr with
    | here => exact (Below.not_self ⟨a, Child.inr, h.sub⟩).elim
    | inr hr' => exact Top.inr (ih hr' (by simpa using hnd))
  | @pkg a fs te ms cs h ih =>
    cases hr with
    | here => exact (Below.not_self ⟨a, Child.pkg, h.sub⟩).elim
    | pkg hr' => exact Top.pkg (ih hr' (by simpa using hnd))

/-- A hole strictly inside a node `n0` at the top of a tree whose addresses
    are distinct is rewritten strictly inside `n0`'s counterpart, at the top
    of the new tree: the rewrite cannot go past `n0` into another field, where
    the hole would occur a second time. -/
theorem EHA_below_hole {n n' n0 T T' : Val} (ht : Top n0 T) (hb : Below n n0) (hr : Repl n n' T T')
    (hnd : T.ids.Nodup) {i : Nat} (hi : i ∈ n.ids) : ∃ n0', Top n0' T' ∧ Below n' n0' := by
  induction ht generalizing T' with
  | refl => exact ⟨T', Top.refl _, EHA_repl_below hr hb⟩
  | @fst a b h ih =>
    cases hr with
    | here => exact (Below.not_self (Sub.of_below_sub hb (Sub.fst h.sub))).elim
    | fst hr' =>
      simp only [ids_pair, List.nodup_append] at hnd
      obtain ⟨n0', h1, h2⟩ := ih hr' hnd.1
      exact ⟨n0', Top.fst h1, h2⟩
    | snd hr' =>
      simp only [ids_pair, List.nodup_append] at hnd
      exact (hnd.2.2 i ((hb.sub.trans h.sub).ids i hi) i (hr'.sub.ids i hi) rfl).elim
  | @snd a b h ih =>
    cases hr with
    | here => exact (Below.not_self (Sub.of_below_sub hb (Sub.snd h.sub))).elim
    | fst hr' =>
      simp only [ids_pair, List.nodup_append] at hnd
      exact (hnd.2.2 i (hr'.sub.ids i hi) i ((hb.sub.trans h.sub).ids i hi) rfl).elim
    | snd hr' =>
      simp only [ids_pair, List.nodup_append] at hnd
      obtain ⟨n0', h1, h2⟩ := ih hr' hnd.2.1
      exact ⟨n0', Top.snd h1, h2⟩
  | @inl a h ih =>
    cases hr with
    | here => exact (Below.not_self (Sub.of_below_sub hb (Sub.inl h.sub))).elim
    | inl hr' =>
      obtain ⟨n0', h1, h2⟩ := ih hr' (by simpa using hnd)
      exact ⟨n0', Top.inl h1, h2⟩
  | @inr a h ih =>
    cases hr with
    | here => exact (Below.not_self (Sub.of_below_sub hb (Sub.inr h.sub))).elim
    | inr hr' =>
      obtain ⟨n0', h1, h2⟩ := ih hr' (by simpa using hnd)
      exact ⟨n0', Top.inr h1, h2⟩
  | @pkg a fs te ms cs h ih =>
    cases hr with
    | here => exact (Below.not_self (Sub.of_below_sub hb (Sub.pkg h.sub))).elim
    | pkg hr' =>
      obtain ⟨n0', h1, h2⟩ := ih hr' (by simpa using hnd)
      exact ⟨n0', Top.pkg h1, h2⟩

/-- Where the change lands: a borrow that reached the node in `o`'s tree
    through a dependency of kind `k` (`Lands`, from a node at the top of the
    tree) reaches the rewritten one at the same cell. -/
theorem editB_hrefAt' {m' : Mem} {o : Var} {T T' n0 : Val} {t : Ty} {c d d' : Nat}
    {es es' : List Val} {k : Kind} {H : List Dep} (hT' : m'.st o = some ⟨true, some T'⟩)
    (hnd : T.ids.Nodup) (htop : Top n0 T) (hfl : ∀ p, k = .fld p → n0 = T) (hla : Lands k (.node t c d es) n0)
    (hr : Repl (.node t c d es) (.node t c d' es') T T') (hw' : WFv (.vec t) (.node t c d' es'))
    (hV : ViewsOK m' (.vec t) (.node t c d' es') H) (hN : NamesIn (.node t c d' es') H)
    (hsh' : SharesOK m' (.vec t) (.node t c d' es')) :
    HrefAt m' ⟨o, k⟩ c t H := by
  have hc : c ∈ (Val.node t c d es).ids := by simp
  rcases hla with ⟨rfl, hn⟩ | ⟨rfl, hn⟩ | ⟨rfl, hb⟩ | ⟨j, rfl, hba⟩ | ⟨rfl, hb⟩ | ⟨p, v, rfl, hp, hv, hs⟩
  rotate_left 3
  · -- AGORA-374: inside element `j` of a node at the top: inside element `j` of its counterpart
    obtain ⟨n0', ht', hb'⟩ := EHA_belowAt_hole htop hba hr hnd hc
    exact ⟨d', es', Or.inl ⟨n0', Or.inl ⟨T', hT', ht'⟩, Or.inr (Or.inr (Or.inr (Or.inl ⟨j, rfl, hb'⟩)))⟩, hw', hV, hN, hsh'⟩
  · -- AGORA-1179: strictly inside the holder's own tree: strictly inside its counterpart
    obtain ⟨n0', ht', hb'⟩ := EHA_below_hole htop hb hr hnd hc
    exact ⟨d', es', Or.inl ⟨n0', Or.inl ⟨T', hT', ht'⟩, Or.inr (Or.inr (Or.inr (Or.inr (Or.inl ⟨rfl, hb'⟩))))⟩, hw', hV, hN, hsh'⟩
  · -- AGORA-2256: in the field at `p`: in what that field is now
    obtain rfl := hfl p rfl
    obtain ⟨⟨v', hv', hr'⟩, _⟩ := repl_fieldAt hc hr hnd hv hs
    exact ⟨d', es', Or.inl ⟨T', hT', Or.inr (Or.inr (Or.inr (Or.inr (Or.inr ⟨p, v', rfl, hp, hv', hr'.sub'⟩))))⟩,
      hw', hV, hN, hsh'⟩
  · -- the borrowed node is at the top: so is the new one
    subst hn
    exact ⟨d', es', Or.inl ⟨.node t c d' es', Or.inl ⟨T', hT', EHA_top_hole htop hr hnd hc⟩,
      Or.inl ⟨rfl, rfl⟩⟩, hw', hV, hN, hsh'⟩
  · subst hn
    exact ⟨d', es', Or.inl ⟨.node t c d' es', Or.inl ⟨T', hT', EHA_top_hole htop hr hnd hc⟩,
      Or.inr (Or.inl ⟨rfl, rfl⟩)⟩, hw', hV, hN, hsh'⟩
  · -- strictly inside a node at the top: strictly inside its counterpart
    obtain ⟨n0', ht', hb'⟩ := EHA_below_hole htop hb hr hnd hc
    exact ⟨d', es', Or.inl ⟨n0', Or.inl ⟨T', hT', ht'⟩, Or.inr (Or.inr (Or.inl ⟨rfl, hb'⟩))⟩, hw', hV, hN, hsh'⟩

theorem editB_hrefAt {m' : Mem} {o : Var} {T T' n0 : Val} {t : Ty} {c d d' : Nat}
    {es es' : List Val} {k : Kind} {H : List Dep} (hT' : m'.st o = some ⟨true, some T'⟩)
    (hnd : T.ids.Nodup) (htop : Top n0 T) (hfl : ∀ p, k = .fld p → n0 = T) (hla : Lands k (.node t c d es) n0)
    (hr : Repl (.node t c d es) (.node t c d' es') T T') (hw' : WFv (.vec t) (.node t c d' es'))
    (hhv : t.holdsView = false) (hsh' : SharesOK m' (.vec t) (.node t c d' es')) :
    HrefAt m' ⟨o, k⟩ c t H :=
  -- the new node holds no view and captures nothing by name
  editB_hrefAt' hT' hnd htop hfl hla hr hw' (no_views hhv m' _ H) (no_names hw' hhv H) hsh'

/-- `Repl` keeps a tree well-formed, when the replacement is well-formed at
    every type the hole is. -/
theorem NSE_wf {n n' T T' : Val} (hr : Repl n n' T T') :
    ∀ {τ : Ty}, WFv τ T → (∀ τ0, WFv τ0 n → WFv τ0 n') → WFv τ T' := by
  induction hr with
  | here => intro τ hw h; exact h τ hw
  | @elem t c d pre post e e' _ ih =>
    intro τ hw h
    refine WFv.rewrap hw ?_
    peel_dtor τ τ' hnd hw
    cases hw with
    | node hes =>
      refine WFv.node fun x hx => ?_
      rcases List.mem_append.mp hx with hx | hx
      · exact hes x (List.mem_append_left _ hx)
      · rcases List.mem_cons.mp hx with rfl | hx
        · exact ih (hes e (List.mem_append_right _ (List.mem_cons_self ..))) h
        · exact hes x (List.mem_append_right _ (List.mem_cons_of_mem _ hx))
    | dtor => exact absurd rfl (hnd _ _)
    | mus => peel_mu
    | mup => peel_mu
  | fst _ ih =>
    intro τ hw h
    refine WFv.rewrap hw ?_
    peel_dtor τ τ' hnd hw
    cases hw with
    | pair ha hb => exact WFv.pair (ih ha h) hb
    | dtor => exact absurd rfl (hnd _ _)
    | mus => peel_mu
    | mup => peel_mu
  | snd _ ih =>
    intro τ hw h
    refine WFv.rewrap hw ?_
    peel_dtor τ τ' hnd hw
    cases hw with
    | pair ha hb => exact WFv.pair ha (ih hb h)
    | dtor => exact absurd rfl (hnd _ _)
    | mus => peel_mu
    | mup => peel_mu
  | inl _ ih =>
    intro τ hw h
    refine WFv.rewrap hw ?_
    peel_dtor τ τ' hnd hw
    cases hw with
    | inl ha => exact WFv.inl (ih ha h)
    | dtor => exact absurd rfl (hnd _ _)
    | mus => peel_mu
    | mup => peel_mu
  | inr _ ih =>
    intro τ hw h
    refine WFv.rewrap hw ?_
    peel_dtor τ τ' hnd hw
    cases hw with
    | inr ha => exact WFv.inr (ih ha h)
    | dtor => exact absurd rfl (hnd _ _)
    | mus => peel_mu
    | mup => peel_mu
  | pkg _ ih =>
    intro τ hw h
    refine WFv.rewrap hw ?_
    peel_dtor τ τ' hnd hw
    cases hw with
    | pkg ha hq => exact WFv.pkg (ih ha h) hq
    | dtor => exact absurd rfl (hnd _ _)
    | mus => peel_mu
    | mup => peel_mu

/-- A view the rewritten tree stores is one the old tree stored, when the
    replacement stores none at the hole's type. -/
theorem NSE_viewIn {n n' T T' : Val} (hr : Repl n n' T T') :
    ∀ {τ s : Ty} {v : Val}, WFv τ T → (∀ τ0, WFv τ0 n → ∀ s v, ¬ ViewIn τ0 n' s v) →
      ViewIn τ T' s v → ViewIn τ T s v := by
  induction hr with
  | here => intro τ s v hw h hin; exact absurd hin (h τ hw s v)
  | @elem t c d pre post e e' _ ih =>
    intro τ s v hw h hin
    peel_dtor τ τ' hnd hw
    cases hw with
    | node hes =>
      cases hin with
      | child hx hin' =>
        rcases List.mem_append.mp hx with hx | hx
        · exact ViewIn.child (List.mem_append_left _ hx) hin'
        · rcases List.mem_cons.mp hx with rfl | hx
          · exact ViewIn.child (List.mem_append_right _ (List.mem_cons_self ..))
              (ih (hes e (List.mem_append_right _ (List.mem_cons_self ..))) h hin')
          · exact ViewIn.child (List.mem_append_right _ (List.mem_cons_of_mem _ hx)) hin'
    | dtor => exact absurd rfl (hnd _ _)
    | mus => peel_mu
    | mup => peel_mu
  | fst _ ih =>
    intro τ s v hw h hin
    peel_dtor τ τ' hnd hw
    cases hw with
    | pair ha hb =>
      cases hin with
      | fst hin' => exact ViewIn.fst (ih ha h hin')
      | snd hin' => exact ViewIn.snd hin'
    | dtor => exact absurd rfl (hnd _ _)
    | mus => peel_mu
    | mup => peel_mu
  | snd _ ih =>
    intro τ s v hw h hin
    peel_dtor τ τ' hnd hw
    cases hw with
    | pair ha hb =>
      cases hin with
      | fst hin' => exact ViewIn.fst hin'
      | snd hin' => exact ViewIn.snd (ih hb h hin')
    | dtor => exact absurd rfl (hnd _ _)
    | mus => peel_mu
    | mup => peel_mu
  | inl _ ih =>
    intro τ s v hw h hin
    peel_dtor τ τ' hnd hw
    cases hw with
    | inl ha => cases hin with | inl hin' => exact ViewIn.inl (ih ha h hin')
    | dtor => exact absurd rfl (hnd _ _)
    | mus => peel_mu
    | mup => peel_mu
  | inr _ ih =>
    intro τ s v hw h hin
    peel_dtor τ τ' hnd hw
    cases hw with
    | inr ha => cases hin with | inr hin' => exact ViewIn.inr (ih ha h hin')
    | dtor => exact absurd rfl (hnd _ _)
    | mus => peel_mu
    | mup => peel_mu
  | pkg _ ih =>
    intro τ s v hw h hin
    peel_dtor τ τ' hnd hw
    cases hw with
    | pkg ha => cases hin with | pkg hin' hqv => exact ViewIn.pkg (ih ha h hin') hqv
    | dtor => exact absurd rfl (hnd _ _)
    | mus => peel_mu
    | mup => peel_mu

/-- A part of the rewritten tree lies in the replacement, or is a part of
    the old tree, or is the counterpart of a part of the old tree with the
    hole rewritten in it (an ancestor of the hole). -/
theorem NSE_sub {n n' T T' : Val} (hr : Repl n n' T T') :
    ∀ {P : Val}, Sub P T' → Sub P n' ∨ Sub P T ∨ ∃ P0, Sub P0 T ∧ Repl n n' P0 P := by
  induction hr with
  | here => intro P hs; exact Or.inl hs
  | @elem t c d pre post e e' hr' ih =>
    intro P hs
    rcases hs.cases' with rfl | ⟨x, hc, hsx⟩
    · exact Or.inr (Or.inr ⟨_, Sub.refl _, Repl.elem hr'⟩)
    · cases hc with
      | elem hx =>
        rcases List.mem_append.mp hx with hx | hx
        · exact Or.inr (Or.inl (Sub.child (List.mem_append_left _ hx) hsx))
        · rcases List.mem_cons.mp hx with rfl | hx
          · have hme : e ∈ pre ++ e :: post := List.mem_append_right _ (List.mem_cons_self ..)
            rcases ih hsx with h | h | ⟨P0, h0, h1⟩
            · exact Or.inl h
            · exact Or.inr (Or.inl (Sub.child hme h))
            · exact Or.inr (Or.inr ⟨P0, Sub.child hme h0, h1⟩)
          · exact Or.inr (Or.inl (Sub.child (List.mem_append_right _ (List.mem_cons_of_mem _ hx)) hsx))
  | fst hr' ih =>
    intro P hs
    rcases hs.cases' with rfl | ⟨x, hc, hsx⟩
    · exact Or.inr (Or.inr ⟨_, Sub.refl _, Repl.fst hr'⟩)
    · cases hc with
      | fst =>
        rcases ih hsx with h | h | ⟨P0, h0, h1⟩
        · exact Or.inl h
        · exact Or.inr (Or.inl (Sub.fst h))
        · exact Or.inr (Or.inr ⟨P0, Sub.fst h0, h1⟩)
      | snd => exact Or.inr (Or.inl (Sub.snd hsx))
  | snd hr' ih =>
    intro P hs
    rcases hs.cases' with rfl | ⟨x, hc, hsx⟩
    · exact Or.inr (Or.inr ⟨_, Sub.refl _, Repl.snd hr'⟩)
    · cases hc with
      | fst => exact Or.inr (Or.inl (Sub.fst hsx))
      | snd =>
        rcases ih hsx with h | h | ⟨P0, h0, h1⟩
        · exact Or.inl h
        · exact Or.inr (Or.inl (Sub.snd h))
        · exact Or.inr (Or.inr ⟨P0, Sub.snd h0, h1⟩)
  | inl hr' ih =>
    intro P hs
    rcases hs.cases' with rfl | ⟨x, hc, hsx⟩
    · exact Or.inr (Or.inr ⟨_, Sub.refl _, Repl.inl hr'⟩)
    · cases hc with
      | inl =>
        rcases ih hsx with h | h | ⟨P0, h0, h1⟩
        · exact Or.inl h
        · exact Or.inr (Or.inl (Sub.inl h))
        · exact Or.inr (Or.inr ⟨P0, Sub.inl h0, h1⟩)
  | inr hr' ih =>
    intro P hs
    rcases hs.cases' with rfl | ⟨x, hc, hsx⟩
    · exact Or.inr (Or.inr ⟨_, Sub.refl _, Repl.inr hr'⟩)
    · cases hc with
      | inr =>
        rcases ih hsx with h | h | ⟨P0, h0, h1⟩
        · exact Or.inl h
        · exact Or.inr (Or.inl (Sub.inr h))
        · exact Or.inr (Or.inr ⟨P0, Sub.inr h0, h1⟩)
  | pkg hr' ih =>
    intro P hs
    rcases hs.cases' with rfl | ⟨x, hc, hsx⟩
    · exact Or.inr (Or.inr ⟨_, Sub.refl _, Repl.pkg hr'⟩)
    · cases hc with
      | pkg =>
        rcases ih hsx with h | h | ⟨P0, h0, h1⟩
        · exact Or.inl h
        · exact Or.inr (Or.inl (Sub.pkg h))
        · exact Or.inr (Or.inr ⟨P0, Sub.pkg h0, h1⟩)

/-- The owner's new slot, when the change lands in its tree by `.drop`: the
    tree is well-formed at its type (`Repl` keeps the hole's type), its views
    are valid (the rewritten node holds none; every other view points out of
    the tree, `SelfFree`, into memory no slot but `o`'s changed:
    `keep_notx`), what it captures by name are as before or fewer
    (`Repl.names_split`), so are its packages, and an armed owner's views
    stay valid. -/
theorem NewSlot.edit {m1 m' : Mem} {Γ1 : Ctx} {F : List Var} {e : Eff} (hi : MInv m1 Γ1)
    (hanch : RootbAnch Γ1 F) {o : Var} {Eo : Entry} (ho : Γ1 o = some Eo) (hoF : o ∉ F)
    (hmo : Eo.mode = .own) {T T' : Val} {t : Ty} {c d d' : Nat} {es es' : List Val}
    (hT : m1.st o = some ⟨true, some T⟩) (hT' : m'.st o = some ⟨true, some T'⟩)
    (hst : ∀ v, v ≠ o → m'.st v = m1.st v) (hhv : t.holdsView = false)
    (hr : Repl (.node t c d es) (.node t c d' es') T T') (hw' : WFv (.vec t) (.node t c d' es'))
    (hblk : m'.blk = m1.blk) (hsh' : SharesOK m' (.vec t) (.node t c d' es'))
    (hnsh : Eo.dtor = true → Eo.ty ≠ .int → (⟨o, .share⟩ : Dep) ∉ Eo.vdeps) (hen : e ≠ .none)
    (hnown : Eo.dtor = true → Eo.ty ≠ .int → (⟨o, .own⟩ : Dep) ∉ Eo.vdeps) :
    NewSlot m' (A2.kill e false o Γ1) o Eo (some (killE e false o Eo)) := by
  have hos : Eo.mode.ownSlot = true := by rw [hmo]; rfl
  obtain ⟨sl0, hsl0, hok0, hs0⟩ := hi.slot o Eo ho
  rw [hT] at hsl0; cases hsl0
  obtain ⟨_, hown0, _⟩ := hs0
  obtain ⟨howning, hwf0, hlv0⟩ := hown0 rfl
  have hwT : WFv Eo.ty T := hwf0 T rfl
  have hnint : Eo.ty ≠ .int := fun h => by rw [h] at howning; cases howning
  -- AGORA-1179: an armed owner's tree views none of itself (`MInv.selfOwn`)
  have hsf : Eo.dtor = true → SelfFree T := fun hdt => hi.selfOwn o Eo T ho hT (Or.inr (hi.wf.arm o Eo ho hdt))
  have hvd : Eo.vdeps = Eo.held := by simp [Entry.vdeps, hos]
  -- the rewritten tree: well-formed, and its views are the old tree's
  have hwT' : WFv Eo.ty T' := NSE_wf hr hwT (fun τ0 h0 => h0.node_hole hw')
  have hvin : ∀ s v, ViewIn Eo.ty T' s v → ViewIn Eo.ty T s v := fun s v hin =>
    NSE_viewIn hr hwT (fun τ0 h0 s v hin => by
      have := hin.holdsView
      rw [← Ty.holdsView_undtor, h0.node_ty] at this
      simp [Ty.holdsView, hhv] at this) hin
  have hn' : (Val.node t c d' es').names = [] := hw'.names_nil (by simpa [Ty.holdsView] using hhv)
  -- a view valid through a bound root other than `o` stays valid (`keep_notx`)
  have hkeep : (∀ dep ∈ Eo.held, dep.kind.isName = false →
      ∃ Er, Γ1 dep.root = some Er ∧ Er.mode.isRoot = true) →
      ∀ dep ∈ Eo.held, dep.root ≠ o → VKeep m1 m' dep := by
    intro h dep hd hne
    obtain ⟨r, k⟩ := dep
    cases k with
    | name b t0 => exact vkeep_name _ _ _ _ _
    | self => exact (keep_notx hi hanch hoF hst (h _ hd rfl) hne (BlkLe.of_eq hblk)).1
    | inner => exact (keep_notx hi hanch hoF hst (h _ hd rfl) hne (BlkLe.of_eq hblk)).1
    | innerAt _ => exact (keep_notx hi hanch hoF hst (h _ hd rfl) hne (BlkLe.of_eq hblk)).1
    | fld _ => exact (keep_notx hi hanch hoF hst (h _ hd rfl) hne (BlkLe.of_eq hblk)).1
    | view => exact (keep_notx hi hanch hoF hst (h _ hd rfl) hne (BlkLe.of_eq hblk)).1
    | share => exact (keep_notx hi hanch hoF hst (h _ hd rfl) hne (BlkLe.of_eq hblk)).1
    | own => exact (keep_notx hi hanch hoF hst (h _ hd rfl) hne (BlkLe.of_eq hblk)).1
  -- ... and none is valid through `o` (`SelfFree`, `ViewsOK.keep_except`; AGORA-1158:
  -- an armed owner views nothing through a share of `o`, which the edit may drop)
  have hviews : Eo.dtor = true → ViewsOK m1 Eo.ty T Eo.held → (∀ dep ∈ Eo.held, dep.kind.isName = false →
      ∃ Er, Γ1 dep.root = some Er ∧ Er.mode.isRoot = true) → ViewsOK m' Eo.ty T' Eo.held :=
    fun hdt hv h => ViewsOK.keep_except hT (hsf hdt) hvin (hkeep h) hv ⟨_, hT'⟩
      (fun hm => absurd (hvd ▸ hm) (hnsh hdt hnint)) (BlkLe.of_eq hblk)
      (fun hm => absurd (hvd ▸ hm) (hnown hdt hnint))
  have hlive : (killE e false o Eo).live = true → Eo.live = true := fun h => by
    rw [killE_live] at h; simp only [Bool.and_eq_true] at h; exact h.1
  refine ⟨⟨true, some T'⟩, hT', by rw [killE_ty]; exact hok0,
    SlotOK0.slotOK ⟨by rw [killE_mode, hmo]; rfl, fun _ => ⟨by rw [killE_ty]; exact howning,
      fun U hU => by cases hU; rw [killE_ty]; exact hwT', fun hl' => ⟨T', rfl, ?_⟩⟩,
      fun h => by rw [killE_mode, hmo] at h; cases h⟩,
    killE_mode .., fun hl' _ r hr' => ?_, killE_ty .., fun hl' _ => ?_, fun hl' U hU => ?_,
    fun U hU => ?_, fun hdb _ _ dd hdd hnm => ?_,
    fun h => by rw [killE_dtor] at h; rw [killE_dbind]; exact hi.wf.arm o Eo ho h,
    fun h => by rw [killE_dbind] at h; rw [killE_ty]; exact hi.wf.view o Eo ho h, ?_, ?_,
    FreshE.of_ownSlot (by rw [killE_mode]; exact hos),
    NoPkgS.of_wfv fun U hU => by cases hU; rw [killE_ty]; exact hwT',
    fun hl hn d hd hnm hko => by
      rw [killE_vdeps] at hd; rw [killE_ty] at hn
      exact (noSelf_old hi.noSelf ho (hlive hl) (Or.inl hn) hd hnm hko).le (ReachLe.kill _ _ _ _)⟩
  · -- the views of the live owner
    have hl := hlive hl'
    obtain ⟨T1, hT1, hv1⟩ := hlv0 hl
    cases hT1
    rw [killE_ty, killE_held]
    -- (AGORA-1159: none of its views is through `o`, `MInv.noSelf`)
    exact ViewsOK.keep_noSelf hvin (hi.held_ne ho hl hnint (killE_live_own_held hl' hen (Or.inl hnint)))
      (hkeep fun dep hd _ => wf_held hi ho hl hnint dep.root (List.mem_map_of_mem hd)) hv1 (BlkLe.of_eq hblk)
  · -- its roots are bound
    rw [killE_vdeps] at hr'
    obtain ⟨Er, hEr, hro⟩ := hi.wf o Eo ho (hlive hl') (Or.inl hnint) r hr'
    by_cases hrx : r = o
    · exact Or.inl ⟨hrx, by rw [killE_mode, hmo]; rfl⟩
    · exact Or.inr ⟨hrx, kill_root hEr hro⟩
  · -- what it holds by name: not itself, which would then hold nothing
    have hl := hlive hl'
    have hN := hi.names o Eo ho hl (Or.inl hnint)
    intro dd hdd b t0 hk
    rw [killE_vdeps] at hdd
    obtain ⟨Er, hEr, hlr, hhr, htr, hor, hcr⟩ := hN dd hdd b t0 hk
    by_cases hro : dd.root = o
    · rw [hro, ho] at hEr; cases hEr
      rw [hvd, hhr] at hdd; cases hdd
    · exact ⟨Er, by rw [upd_ne _ _ hro]; simp [A2.kill, hEr, killE_nil (root_vdeps hor hhr)],
        hlr, hhr, htr, hor, hcr⟩
  · -- what the new tree captures by name, the old one did (`Repl.names_split`)
    cases hU
    have hN0 := hi.held o Eo ⟨true, some T⟩ T ho (hlive hl') hT rfl
    obtain ⟨A, B, h1, h2⟩ := hr.names_split
    rw [killE_held]
    intro cc hcc
    rw [h2, hn'] at hcc
    apply hN0 cc
    rw [h1]
    simp only [List.append_nil, List.mem_append] at hcc ⊢
    rcases hcc with h | h
    · exact Or.inl (Or.inl h)
    · exact Or.inr h
  · -- its packages: the old tree's, or an ancestor of the hole, capturing fewer names
    cases hU
    have hpk := hi.pkgs o ⟨true, some T⟩ T hT rfl
    intro fs te ms e cs hs
    rcases NSE_sub hr hs with h | h | ⟨P0, h0, h1⟩
    · -- A3.5b: a package the new node holds is a Send one, which captures nothing
      exact hw'.pkgsOK_noView (by simpa [Ty.holdsView] using hhv) fs te ms e cs h
    · exact hpk fs te ms e cs h
    · cases h1 with
      | pkg hr1 =>
        rename_i a
        obtain ⟨hnd, hmd, hcap, hrep⟩ := hpk fs te ms a cs h0
        refine ⟨hnd, hmd, fun cc hcc c' hc' heq => hcap cc hcc c' ?_ heq, fun c' hc' => hrep c' ?_⟩
        all_goals
          obtain ⟨A, B, h1, h2⟩ := hr1.names_split
          rw [h2, hn'] at hc'
          rw [h1]
          simp only [List.append_nil, List.mem_append] at hc' ⊢
          rcases hc' with h | h
          · exact Or.inl (Or.inl h)
          · exact Or.inr h
  · -- an armed owner's views are bound
    rw [killE_dbind] at hdb; rw [killE_vdeps] at hdd
    obtain ⟨Er, hEr, hro⟩ := hi.wf.dtor o Eo ho hdb hos (Or.inl hnint) dd hdd hnm
    by_cases hrx : dd.root = o
    · exact Or.inl ⟨hrx, by rw [killE_mode, hmo]; rfl⟩
    · exact Or.inr ⟨hrx, kill_root hEr hro⟩
  · -- ... and stay valid, live or not
    intro hdb _ U hU
    cases hU
    rw [killE_dbind] at hdb
    obtain ⟨hdt, hv⟩ := hi.armed o Eo ⟨true, some T⟩ ho hT hdb hos T rfl
    refine ⟨by rw [killE_dtor]; exact hdt, ?_⟩
    rw [killE_ty, killE_held]
    exact hviews hdt hv fun dep hd hnm =>
      hi.wf.dtor o Eo ho hdb hos (Or.inl hnint) dep (by rw [hvd]; exact hd) hnm
  · -- A3.1: its shares are the old tree's or the new node's, and the blocks are as they were
    intro _ U hU
    cases hU
    rw [killE_ty]
    exact SharesOK.repl hsh' hr hwT ((hi.shares o Eo ⟨true, some T⟩ T ho hT rfl rfl).of_blk hblk)


/-- AGORA-937 (3d, route F): `NewSlot.edit` where the owner may be frozen. -/
theorem NewSlot.edit_ne {m1 m' : Mem} {Γ1 : Ctx} {F : List Var} {e : Eff} (hi : MInv m1 Γ1)
    (hanch : RootbAnch Γ1 F) {o : Var} {Eo : Entry} (ho : Γ1 o = some Eo)
    (hxa : ∀ p E, Γ1 p = some E → E.mode = .rootb →
      (∀ d ∈ E.path, d.root = o → d.kind.bound ≠ .none) ∧
      ((∀ t, E.ty ≠ .vec t) → ∀ d ∈ E.held, d.root = o → d.kind.bound ≠ .none))
    (hmo : Eo.mode = .own) {T T' : Val} {t : Ty} {c d d' : Nat} {es es' : List Val}
    (hT : m1.st o = some ⟨true, some T⟩) (hT' : m'.st o = some ⟨true, some T'⟩)
    (hst : ∀ v, v ≠ o → m'.st v = m1.st v) (hhv : t.holdsView = false)
    (hr : Repl (.node t c d es) (.node t c d' es') T T') (hw' : WFv (.vec t) (.node t c d' es'))
    (hblk : m'.blk = m1.blk) (hsh' : SharesOK m' (.vec t) (.node t c d' es'))
    (hnsh : Eo.dtor = true → Eo.ty ≠ .int → (⟨o, .share⟩ : Dep) ∉ Eo.vdeps) (hen : e ≠ .none)
    (hnown : Eo.dtor = true → Eo.ty ≠ .int → (⟨o, .own⟩ : Dep) ∉ Eo.vdeps) :
    NewSlot m' (A2.kill e false o Γ1) o Eo (some (killE e false o Eo)) := by
  have hos : Eo.mode.ownSlot = true := by rw [hmo]; rfl
  obtain ⟨sl0, hsl0, hok0, hs0⟩ := hi.slot o Eo ho
  rw [hT] at hsl0; cases hsl0
  obtain ⟨_, hown0, _⟩ := hs0
  obtain ⟨howning, hwf0, hlv0⟩ := hown0 rfl
  have hwT : WFv Eo.ty T := hwf0 T rfl
  have hnint : Eo.ty ≠ .int := fun h => by rw [h] at howning; cases howning
  -- AGORA-1179: an armed owner's tree views none of itself (`MInv.selfOwn`)
  have hsf : Eo.dtor = true → SelfFree T := fun hdt => hi.selfOwn o Eo T ho hT (Or.inr (hi.wf.arm o Eo ho hdt))
  have hvd : Eo.vdeps = Eo.held := by simp [Entry.vdeps, hos]
  -- the rewritten tree: well-formed, and its views are the old tree's
  have hwT' : WFv Eo.ty T' := NSE_wf hr hwT (fun τ0 h0 => h0.node_hole hw')
  have hvin : ∀ s v, ViewIn Eo.ty T' s v → ViewIn Eo.ty T s v := fun s v hin =>
    NSE_viewIn hr hwT (fun τ0 h0 s v hin => by
      have := hin.holdsView
      rw [← Ty.holdsView_undtor, h0.node_ty] at this
      simp [Ty.holdsView, hhv] at this) hin
  have hn' : (Val.node t c d' es').names = [] := hw'.names_nil (by simpa [Ty.holdsView] using hhv)
  -- a view valid through a bound root other than `o` stays valid (`keep_notx`)
  have hkeep : (∀ dep ∈ Eo.held, dep.kind.isName = false →
      ∃ Er, Γ1 dep.root = some Er ∧ Er.mode.isRoot = true) →
      ∀ dep ∈ Eo.held, dep.root ≠ o → VKeep m1 m' dep := by
    intro h dep hd hne
    obtain ⟨r, k⟩ := dep
    cases k with
    | name b t0 => exact vkeep_name _ _ _ _ _
    | self => exact (keep_notx_ne hi hanch hxa hst (h _ hd rfl) hne (BlkLe.of_eq hblk)).1
    | inner => exact (keep_notx_ne hi hanch hxa hst (h _ hd rfl) hne (BlkLe.of_eq hblk)).1
    | innerAt _ => exact (keep_notx_ne hi hanch hxa hst (h _ hd rfl) hne (BlkLe.of_eq hblk)).1
    | fld _ => exact (keep_notx_ne hi hanch hxa hst (h _ hd rfl) hne (BlkLe.of_eq hblk)).1
    | view => exact (keep_notx_ne hi hanch hxa hst (h _ hd rfl) hne (BlkLe.of_eq hblk)).1
    | share => exact (keep_notx_ne hi hanch hxa hst (h _ hd rfl) hne (BlkLe.of_eq hblk)).1
    | own => exact (keep_notx_ne hi hanch hxa hst (h _ hd rfl) hne (BlkLe.of_eq hblk)).1
  -- ... and none is valid through `o` (`SelfFree`, `ViewsOK.keep_except`; AGORA-1158:
  -- an armed owner views nothing through a share of `o`, which the edit may drop)
  have hviews : Eo.dtor = true → ViewsOK m1 Eo.ty T Eo.held → (∀ dep ∈ Eo.held, dep.kind.isName = false →
      ∃ Er, Γ1 dep.root = some Er ∧ Er.mode.isRoot = true) → ViewsOK m' Eo.ty T' Eo.held :=
    fun hdt hv h => ViewsOK.keep_except hT (hsf hdt) hvin (hkeep h) hv ⟨_, hT'⟩
      (fun hm => absurd (hvd ▸ hm) (hnsh hdt hnint)) (BlkLe.of_eq hblk)
      (fun hm => absurd (hvd ▸ hm) (hnown hdt hnint))
  have hlive : (killE e false o Eo).live = true → Eo.live = true := fun h => by
    rw [killE_live] at h; simp only [Bool.and_eq_true] at h; exact h.1
  refine ⟨⟨true, some T'⟩, hT', by rw [killE_ty]; exact hok0,
    SlotOK0.slotOK ⟨by rw [killE_mode, hmo]; rfl, fun _ => ⟨by rw [killE_ty]; exact howning,
      fun U hU => by cases hU; rw [killE_ty]; exact hwT', fun hl' => ⟨T', rfl, ?_⟩⟩,
      fun h => by rw [killE_mode, hmo] at h; cases h⟩,
    killE_mode .., fun hl' _ r hr' => ?_, killE_ty .., fun hl' _ => ?_, fun hl' U hU => ?_,
    fun U hU => ?_, fun hdb _ _ dd hdd hnm => ?_,
    fun h => by rw [killE_dtor] at h; rw [killE_dbind]; exact hi.wf.arm o Eo ho h,
    fun h => by rw [killE_dbind] at h; rw [killE_ty]; exact hi.wf.view o Eo ho h, ?_, ?_,
    FreshE.of_ownSlot (by rw [killE_mode]; exact hos),
    NoPkgS.of_wfv fun U hU => by cases hU; rw [killE_ty]; exact hwT',
    fun hl hn d hd hnm hko => by
      rw [killE_vdeps] at hd; rw [killE_ty] at hn
      exact (noSelf_old hi.noSelf ho (hlive hl) (Or.inl hn) hd hnm hko).le (ReachLe.kill _ _ _ _)⟩
  · -- the views of the live owner
    have hl := hlive hl'
    obtain ⟨T1, hT1, hv1⟩ := hlv0 hl
    cases hT1
    rw [killE_ty, killE_held]
    -- (AGORA-1159: none of its views is through `o`, `MInv.noSelf`)
    exact ViewsOK.keep_noSelf hvin (hi.held_ne ho hl hnint (killE_live_own_held hl' hen (Or.inl hnint)))
      (hkeep fun dep hd _ => wf_held hi ho hl hnint dep.root (List.mem_map_of_mem hd)) hv1 (BlkLe.of_eq hblk)
  · -- its roots are bound
    rw [killE_vdeps] at hr'
    obtain ⟨Er, hEr, hro⟩ := hi.wf o Eo ho (hlive hl') (Or.inl hnint) r hr'
    by_cases hrx : r = o
    · exact Or.inl ⟨hrx, by rw [killE_mode, hmo]; rfl⟩
    · exact Or.inr ⟨hrx, kill_root hEr hro⟩
  · -- what it holds by name: not itself, which would then hold nothing
    have hl := hlive hl'
    have hN := hi.names o Eo ho hl (Or.inl hnint)
    intro dd hdd b t0 hk
    rw [killE_vdeps] at hdd
    obtain ⟨Er, hEr, hlr, hhr, htr, hor, hcr⟩ := hN dd hdd b t0 hk
    by_cases hro : dd.root = o
    · rw [hro, ho] at hEr; cases hEr
      rw [hvd, hhr] at hdd; cases hdd
    · exact ⟨Er, by rw [upd_ne _ _ hro]; simp [A2.kill, hEr, killE_nil (root_vdeps hor hhr)],
        hlr, hhr, htr, hor, hcr⟩
  · -- what the new tree captures by name, the old one did (`Repl.names_split`)
    cases hU
    have hN0 := hi.held o Eo ⟨true, some T⟩ T ho (hlive hl') hT rfl
    obtain ⟨A, B, h1, h2⟩ := hr.names_split
    rw [killE_held]
    intro cc hcc
    rw [h2, hn'] at hcc
    apply hN0 cc
    rw [h1]
    simp only [List.append_nil, List.mem_append] at hcc ⊢
    rcases hcc with h | h
    · exact Or.inl (Or.inl h)
    · exact Or.inr h
  · -- its packages: the old tree's, or an ancestor of the hole, capturing fewer names
    cases hU
    have hpk := hi.pkgs o ⟨true, some T⟩ T hT rfl
    intro fs te ms e cs hs
    rcases NSE_sub hr hs with h | h | ⟨P0, h0, h1⟩
    · -- A3.5b: a package the new node holds is a Send one, which captures nothing
      exact hw'.pkgsOK_noView (by simpa [Ty.holdsView] using hhv) fs te ms e cs h
    · exact hpk fs te ms e cs h
    · cases h1 with
      | pkg hr1 =>
        rename_i a
        obtain ⟨hnd, hmd, hcap, hrep⟩ := hpk fs te ms a cs h0
        refine ⟨hnd, hmd, fun cc hcc c' hc' heq => hcap cc hcc c' ?_ heq, fun c' hc' => hrep c' ?_⟩
        all_goals
          obtain ⟨A, B, h1, h2⟩ := hr1.names_split
          rw [h2, hn'] at hc'
          rw [h1]
          simp only [List.append_nil, List.mem_append] at hc' ⊢
          rcases hc' with h | h
          · exact Or.inl (Or.inl h)
          · exact Or.inr h
  · -- an armed owner's views are bound
    rw [killE_dbind] at hdb; rw [killE_vdeps] at hdd
    obtain ⟨Er, hEr, hro⟩ := hi.wf.dtor o Eo ho hdb hos (Or.inl hnint) dd hdd hnm
    by_cases hrx : dd.root = o
    · exact Or.inl ⟨hrx, by rw [killE_mode, hmo]; rfl⟩
    · exact Or.inr ⟨hrx, kill_root hEr hro⟩
  · -- ... and stay valid, live or not
    intro hdb _ U hU
    cases hU
    rw [killE_dbind] at hdb
    obtain ⟨hdt, hv⟩ := hi.armed o Eo ⟨true, some T⟩ ho hT hdb hos T rfl
    refine ⟨by rw [killE_dtor]; exact hdt, ?_⟩
    rw [killE_ty, killE_held]
    exact hviews hdt hv fun dep hd hnm =>
      hi.wf.dtor o Eo ho hdb hos (Or.inl hnint) dep (by rw [hvd]; exact hd) hnm
  · -- A3.1: its shares are the old tree's or the new node's, and the blocks are as they were
    intro _ U hU
    cases hU
    rw [killE_ty]
    exact SharesOK.repl hsh' hr hwT ((hi.shares o Eo ⟨true, some T⟩ T ho hT rfl rfl).of_blk hblk)

/-! ### AGORA-901: what the owner's change keeps free of packages -/

/-- A package with the hole rewritten in it is one with the hole in its
    environment (the replacement, a node, is no package). -/
theorem Repl.pkg_inv {t : Ty} {c d d' : Nat} {es es' : List Val} {P0 : Val} {fs : List Nat} {te : Ty}
    {ms : List Nat} {ev : Val} {cs : List (Var × PMode × Ty)}
    (h : Repl (.node t c d es) (.node t c d' es') P0 (.pkg fs te ms ev cs)) :
    ∃ ev0, P0 = .pkg fs te ms ev0 cs ∧ Sub (.node t c d es) ev0 := by
  cases h with
  | pkg h' => exact ⟨_, rfl, h'.sub⟩

/-- AGORA-1408: ... the node the rewrite changes, or one above it at its
    own buffer. -/
theorem Repl.node_inv' {t : Ty} {c d d' : Nat} {es es' : List Val} {P0 : Val} {t1 : Ty} {c1 d1 : Nat}
    {es1 : List Val} (h : Repl (.node t c d es) (.node t c d' es') P0 (.node t1 c1 d1 es1)) :
    (∃ t0 es0, P0 = .node t0 c1 d1 es0) ∨
      (P0 = .node t c d es ∧ Val.node t1 c1 d1 es1 = .node t c d' es') := by
  cases h with
  | here => exact Or.inr ⟨rfl, rfl⟩
  | elem _ => exact Or.inl ⟨_, _, rfl⟩

/-- A node with the hole rewritten in it is at the address of the node it
    was. -/
theorem Repl.node_inv {t : Ty} {c d d' : Nat} {es es' : List Val} {P0 : Val} {t1 : Ty} {c1 d1 : Nat}
    {es1 : List Val} (h : Repl (.node t c d es) (.node t c d' es') P0 (.node t1 c1 d1 es1)) :
    ∃ t0 d0 es0, P0 = .node t0 c1 d0 es0 := by
  cases h with
  | here => exact ⟨t, d, es, rfl⟩
  | elem _ => exact ⟨_, _, _, rfl⟩

/-- The views of a part with the hole rewritten in it are the old part's or
    the replacement's. -/
theorem Repl.views {n n' P0 P : Val} (h : Repl n n' P0 P) (hn' : ∀ d o l, n' ≠ .view d o l)
    {d o l : Nat} (hv : Sub (.view d o l) P) : Sub (.view d o l) P0 ∨ Sub (.view d o l) n' := by
  rcases NSE_sub h hv with h1 | h1 | ⟨Q, hQ, hr⟩
  · exact Or.inr h1
  · exact Or.inl h1
  · cases hr with
    | here => exact absurd rfl (hn' d o l)

/-- AGORA-2256: a node that holds another, whose address is in no field at `p`,
    has none of its own there: it lies beside that field. -/
theorem fieldAt_beside : ∀ {p : List Bool} {T v0 N : Val} {t : Ty} {c d : Nat} {es : List Val} {a : Nat},
    fieldAt p T = some v0 → T.ids.Nodup → Sub (.node t c d es) T → Sub N (.node t c d es) → a ∈ N.ids →
      a ∉ v0.ids → c ∉ v0.ids ∧ d ∉ v0.ids
  | [], T, v0, N, t, c, d, es, a, h, _, hP, hN, ha, hav => by
    cases h; exact absurd (hP.ids a (hN.ids a ha)) hav
  | b :: p, T, v0, N, t, c, d, es, a, h, hnd, hP, hN, ha, hav => by
    obtain ⟨u, w, rfl, h'⟩ := fieldAt_cons h
    rw [ids_pair, List.nodup_append] at hnd
    obtain ⟨hu, hw, hdis⟩ := hnd
    cases b
    · cases hP with
      | fst hP => exact fieldAt_beside (p := p) h' hu hP hN ha hav
      | snd hP =>
        exact ⟨fun hc => hdis c ((fieldAt_sub h').ids c hc) c (hP.ids c (by simp [Val.ids])) rfl,
          fun hc => hdis d ((fieldAt_sub h').ids d hc) d (hP.ids d (by simp [Val.ids])) rfl⟩
    · cases hP with
      | snd hP => exact fieldAt_beside (p := p) h' hw hP hN ha hav
      | fst hP =>
        exact ⟨fun hc => hdis c (hP.ids c (by simp [Val.ids])) c ((fieldAt_sub h').ids c hc) rfl,
          fun hc => hdis d (hP.ids d (by simp [Val.ids])) d ((fieldAt_sub h').ids d hc) rfl⟩

/-- **The owner's change of one node keeps `MInv.pkgFree`** (`PkgKeep.of_edit`):
    no package held the node (`hfree`, the borrow's own `MInv.pkgFree`), so
    none is rewritten with it; its new elements are old or fresh; and its
    views are none, or the change ends every borrow into the owner. -/
theorem PkgKeep.of_repl {m m' : Mem} {Γ : Ctx} {F : List Var} (hi : MInv m Γ) (hanch : RootbAnch Γ F)
    {e : Eff} {hv : Bool} {x : Var} {Ex : Entry} {ox : Option Entry} (hx : Γ x = some Ex) (hxF : x ∉ F)
    {T T' : Val} {t : Ty} {c d d' : Nat} {es es' : List Val}
    (hT : m.st x = some ⟨true, some T⟩) (hT' : m'.st x = some ⟨true, some T'⟩)
    (hst : ∀ o, o ≠ x → m'.st o = m.st o) (hr : Repl (.node t c d es) (.node t c d' es') T T')
    (hfree : PkgFreeIn T c) (hes : ∀ e ∈ es', e ∈ es ∨ ∀ i ∈ e.ids, FreshAddr m i)
    (hvw : (∀ i o l, ¬ Sub (.view i o l) (.node t c d' es')) ∨
      ((e.kills hv .self = true ∧ e.kills hv .view = true ∧ e.kills hv .inner = true ∧
        (∀ j, e.kills hv (.innerAt j) = true) ∧
        ∀ p v0, e.kills hv (.fld p) = false → fieldAt p T = some v0 → c ∉ v0.ids) ∧
        -- (AGORA-1408: its buffer kept, or a fresh one)
        (d' = d ∨ FreshAddr m d')))
    (hself : ∀ Ex' o v, ox = some Ex' → Alive Ex' → m'.st x = some ⟨o, some v⟩ →
      ∀ i, PkgNames m' Γ Ex' v i → PkgFreeId m i ∧ ¬ FreshAddr m i) :
    PkgKeep m m' Γ e hv x ox := by
  have hnv' : ∀ i o l, (Val.node t c d' es') ≠ .view i o l := fun _ _ _ h => by cases h
  -- (AGORA-2256: nor does a node around the changed one lie in a field whose loans live on)
  have hbes : (∀ p v0, e.kills hv (.fld p) = false → fieldAt p T = some v0 → c ∉ v0.ids) →
      ∀ {t0 : Ty} {c1 d1 : Nat} {es0 : List Val}, Sub (.node t0 c1 d1 es0) T →
        Sub (.node t c d es) (.node t0 c1 d1 es0) →
        ∀ p v0, e.kills hv (.fld p) = false → fieldAt p T = some v0 → c1 ∉ v0.ids ∧ d1 ∉ v0.ids :=
    fun hno _ _ _ _ hP hN p v0 h1 h2 =>
      fieldAt_beside h2 (hi.heap.nodup x T hT) hP hN (a := c) (by simp [Val.ids]) (hno p v0 h1 h2)
  have hd'n : (∀ p v0, e.kills hv (.fld p) = false → fieldAt p T = some v0 → c ∉ v0.ids) → (d' = d ∨ FreshAddr m d') →
      ∀ p v0, e.kills hv (.fld p) = false → fieldAt p T = some v0 → c ∉ v0.ids ∧ (d' ∈ T.ids → d' ∉ v0.ids) :=
    fun hno hd' p v0 h1 h2 => ⟨hno p v0 h1 h2, fun hin => by
      rcases hd' with h | h
      · rw [h]; exact (hbes hno hr.sub (.refl _) p v0 h1 h2).2
      · exact absurd hin (h.1 x T hT)⟩
  refine PkgKeep.of_edit hi hanch hx hxF hT hst (fun T'' hT'' fs te ms ev cs hP => ?_)
    (fun T'' hT'' t1 c1 d1 es1 hs => ?_) hself
  · rw [hT'] at hT''; cases hT''
    rcases NSE_sub hr hP with h | h | ⟨P0, hP0, hrP⟩
    · rcases h.cases' with h | ⟨e', hc', hs'⟩
      · cases h
      · cases hc' with
        | elem he =>
          rcases hes _ he with hold | hfr
          · exact Or.inl ((Sub.child hold hs').trans hr.sub)
          · exact Or.inr fun i hi' => hfr i (hs'.ids i hi')
    · exact Or.inl h
    · obtain ⟨ev0, rfl, hsub⟩ := hrP.pkg_inv
      exact ((hfree fs te ms ev0 cs hP0 t c d es hsub).1 rfl).elim
  · rw [hT'] at hT''; cases hT''
    rcases NSE_sub hr hs with h | h | ⟨P0, hP0, hrP⟩
    · rcases h.cases' with h | ⟨e', hc', hs'⟩
      · cases h
        rcases hvw with hnv | ⟨hk, hd'⟩
        · exact Or.inl ⟨t, d, es, hr.sub, Or.inr hnv, fun i o l hv' => absurd hv' (hnv i o l)⟩
        · refine Or.inr (Or.inr (Or.inr ⟨hr.sub.ids c (by simp [Val.ids]), ?_, hk.1, hk.2.1, hk.2.2.1, hk.2.2.2.1, hd'n hk.2.2.2.2 hd'⟩))
          rcases hd' with rfl | hf
          · exact Or.inl (hr.sub.ids _ (by simp [Val.ids]))
          · exact Or.inr hf
      · cases hc' with
        | elem he =>
          rcases hes _ he with hold | hfr
          · exact Or.inl ⟨t1, d1, es1, (Sub.child hold hs').trans hr.sub, Or.inl rfl, fun _ _ _ h => h⟩
          · exact Or.inr (Or.inl ⟨hfr c1 (hs'.ids c1 (by simp [Val.ids])), hfr d1 (hs'.ids d1 (by simp [Val.ids]))⟩)
    · exact Or.inl ⟨t1, d1, es1, h, Or.inl rfl, fun _ _ _ h' => h'⟩
    · rcases hrP.node_inv' with ⟨t0, es0, rfl⟩ | ⟨rfl, heq⟩
      · rcases hvw with hnv | ⟨hk, _⟩
        · exact Or.inl ⟨t0, d1, es0, hP0, Or.inl rfl, fun i o l hv' => by
            rcases hrP.views hnv' hv' with h' | h'
            · exact h'
            · exact absurd h' (hnv i o l)⟩
        · exact Or.inr (Or.inr (Or.inr ⟨hP0.ids c1 (by simp [Val.ids]), Or.inl (hP0.ids d1 (by simp [Val.ids])), hk.1, hk.2.1, hk.2.2.1, hk.2.2.2.1,
            fun p v0 h1 h2 => (hbes hk.2.2.2.2 hP0 hrP.sub p v0 h1 h2).imp id fun h _ => h⟩))
      · cases heq
        rcases hvw with hnv | ⟨hk, hd'⟩
        · exact Or.inl ⟨t, d, es, hP0, Or.inr hnv, fun i o l hv' => absurd hv' (hnv i o l)⟩
        · refine Or.inr (Or.inr (Or.inr ⟨hP0.ids c (by simp [Val.ids]), ?_, hk.1, hk.2.1, hk.2.2.1, hk.2.2.2.1, hd'n hk.2.2.2.2 hd'⟩))
          rcases hd' with rfl | hf
          · exact Or.inl (hP0.ids _ (by simp [Val.ids]))
          · exact Or.inr hf


/-- AGORA-937 (3d, route F): `PkgKeep.of_repl` where `x` may be frozen. -/
theorem PkgKeep.of_repl_ne {m m' : Mem} {Γ : Ctx} {F : List Var} (hi : MInv m Γ) (hanch : RootbAnch Γ F)
    {e : Eff} {hv : Bool} {x : Var} {Ex : Entry} {ox : Option Entry} (hx : Γ x = some Ex)
    (hxa : ∀ p E, Γ p = some E → E.mode = .rootb →
      (∀ d ∈ E.path, d.root = x → d.kind.bound ≠ .none) ∧
      ((∀ t, E.ty ≠ .vec t) → ∀ d ∈ E.held, d.root = x → d.kind.bound ≠ .none))
    {T T' : Val} {t : Ty} {c d d' : Nat} {es es' : List Val}
    (hT : m.st x = some ⟨true, some T⟩) (hT' : m'.st x = some ⟨true, some T'⟩)
    (hst : ∀ o, o ≠ x → m'.st o = m.st o) (hr : Repl (.node t c d es) (.node t c d' es') T T')
    (hfree : PkgFreeIn T c) (hes : ∀ e ∈ es', e ∈ es ∨ ∀ i ∈ e.ids, FreshAddr m i)
    (hvw : (∀ i o l, ¬ Sub (.view i o l) (.node t c d' es')) ∨
      ((e.kills hv .self = true ∧ e.kills hv .view = true ∧ e.kills hv .inner = true ∧
        (∀ j, e.kills hv (.innerAt j) = true) ∧
        ∀ p v0, e.kills hv (.fld p) = false → fieldAt p T = some v0 → c ∉ v0.ids) ∧
        -- (AGORA-1408: its buffer kept, or a fresh one)
        (d' = d ∨ FreshAddr m d')))
    (hself : ∀ Ex' o v, ox = some Ex' → Alive Ex' → m'.st x = some ⟨o, some v⟩ →
      ∀ i, PkgNames m' Γ Ex' v i → PkgFreeId m i ∧ ¬ FreshAddr m i) :
    PkgKeep m m' Γ e hv x ox := by
  have hnv' : ∀ i o l, (Val.node t c d' es') ≠ .view i o l := fun _ _ _ h => by cases h
  -- (AGORA-2256: nor does a node around the changed one lie in a field whose loans live on)
  have hbes : (∀ p v0, e.kills hv (.fld p) = false → fieldAt p T = some v0 → c ∉ v0.ids) →
      ∀ {t0 : Ty} {c1 d1 : Nat} {es0 : List Val}, Sub (.node t0 c1 d1 es0) T →
        Sub (.node t c d es) (.node t0 c1 d1 es0) →
        ∀ p v0, e.kills hv (.fld p) = false → fieldAt p T = some v0 → c1 ∉ v0.ids ∧ d1 ∉ v0.ids :=
    fun hno _ _ _ _ hP hN p v0 h1 h2 =>
      fieldAt_beside h2 (hi.heap.nodup x T hT) hP hN (a := c) (by simp [Val.ids]) (hno p v0 h1 h2)
  have hd'n : (∀ p v0, e.kills hv (.fld p) = false → fieldAt p T = some v0 → c ∉ v0.ids) → (d' = d ∨ FreshAddr m d') →
      ∀ p v0, e.kills hv (.fld p) = false → fieldAt p T = some v0 → c ∉ v0.ids ∧ (d' ∈ T.ids → d' ∉ v0.ids) :=
    fun hno hd' p v0 h1 h2 => ⟨hno p v0 h1 h2, fun hin => by
      rcases hd' with h | h
      · rw [h]; exact (hbes hno hr.sub (.refl _) p v0 h1 h2).2
      · exact absurd hin (h.1 x T hT)⟩
  refine PkgKeep.of_edit_ne hi hanch hx hxa hT hst (fun T'' hT'' fs te ms ev cs hP => ?_)
    (fun T'' hT'' t1 c1 d1 es1 hs => ?_) hself
  · rw [hT'] at hT''; cases hT''
    rcases NSE_sub hr hP with h | h | ⟨P0, hP0, hrP⟩
    · rcases h.cases' with h | ⟨e', hc', hs'⟩
      · cases h
      · cases hc' with
        | elem he =>
          rcases hes _ he with hold | hfr
          · exact Or.inl ((Sub.child hold hs').trans hr.sub)
          · exact Or.inr fun i hi' => hfr i (hs'.ids i hi')
    · exact Or.inl h
    · obtain ⟨ev0, rfl, hsub⟩ := hrP.pkg_inv
      exact ((hfree fs te ms ev0 cs hP0 t c d es hsub).1 rfl).elim
  · rw [hT'] at hT''; cases hT''
    rcases NSE_sub hr hs with h | h | ⟨P0, hP0, hrP⟩
    · rcases h.cases' with h | ⟨e', hc', hs'⟩
      · cases h
        rcases hvw with hnv | ⟨hk, hd'⟩
        · exact Or.inl ⟨t, d, es, hr.sub, Or.inr hnv, fun i o l hv' => absurd hv' (hnv i o l)⟩
        · refine Or.inr (Or.inr (Or.inr ⟨hr.sub.ids c (by simp [Val.ids]), ?_, hk.1, hk.2.1, hk.2.2.1, hk.2.2.2.1, hd'n hk.2.2.2.2 hd'⟩))
          rcases hd' with rfl | hf
          · exact Or.inl (hr.sub.ids _ (by simp [Val.ids]))
          · exact Or.inr hf
      · cases hc' with
        | elem he =>
          rcases hes _ he with hold | hfr
          · exact Or.inl ⟨t1, d1, es1, (Sub.child hold hs').trans hr.sub, Or.inl rfl, fun _ _ _ h => h⟩
          · exact Or.inr (Or.inl ⟨hfr c1 (hs'.ids c1 (by simp [Val.ids])), hfr d1 (hs'.ids d1 (by simp [Val.ids]))⟩)
    · exact Or.inl ⟨t1, d1, es1, h, Or.inl rfl, fun _ _ _ h' => h'⟩
    · rcases hrP.node_inv' with ⟨t0, es0, rfl⟩ | ⟨rfl, heq⟩
      · rcases hvw with hnv | ⟨hk, _⟩
        · exact Or.inl ⟨t0, d1, es0, hP0, Or.inl rfl, fun i o l hv' => by
            rcases hrP.views hnv' hv' with h' | h'
            · exact h'
            · exact absurd h' (hnv i o l)⟩
        · exact Or.inr (Or.inr (Or.inr ⟨hP0.ids c1 (by simp [Val.ids]), Or.inl (hP0.ids d1 (by simp [Val.ids])), hk.1, hk.2.1, hk.2.2.1, hk.2.2.2.1,
            fun p v0 h1 h2 => (hbes hk.2.2.2.2 hP0 hrP.sub p v0 h1 h2).imp id fun h _ => h⟩))
      · cases heq
        rcases hvw with hnv | ⟨hk, hd'⟩
        · exact Or.inl ⟨t, d, es, hP0, Or.inr hnv, fun i o l hv' => absurd hv' (hnv i o l)⟩
        · refine Or.inr (Or.inr (Or.inr ⟨hP0.ids c (by simp [Val.ids]), ?_, hk.1, hk.2.1, hk.2.2.1, hk.2.2.2.1, hd'n hk.2.2.2.2 hd'⟩))
          rcases hd' with rfl | hf
          · exact Or.inl (hP0.ids _ (by simp [Val.ids]))
          · exact Or.inr hf

/-- AGORA-901: **what a change through a borrow writes no package holds**:
    every memory root of its path is an owner (`canDo`), clean, and none is a
    share (`ThruOK`), so the borrow's own `MInv.pkgFree` applies. -/
theorem MInv.thru_free {m : Mem} {Γ : Ctx} {F : List Var} (hi : MInv m Γ) {x : Var} {Ex : Entry}
    (hx : Γ x = some Ex) (hmx : Ex.mode = .bor) (hl : Ex.live = true) {op : Edit}
    (hthru : ThruOK Γ F op Ex.ty Ex.path) {c : Nat} (hxs : m.st x = some ⟨false, some (.href c)⟩) :
    PkgFreeId m c := by
  refine hi.pkgFree x Ex false _ hx (Or.inl hl) hxs c (PkgNames.href (Or.inl hmx) (fun d hd => ?_) c)
  obtain ⟨_, _, Er, hEr, _, hcan, _, hns, _⟩ := hthru d hd
  exact ⟨.of_kind (Kind.ne_share_of_viaPay hns), .own hEr hcan.ownSlot⟩

/-- AGORA-901: an address of memory no package held stays so when one node of
    an owner's tree is rewritten, no package having held it, with old or
    fresh elements. -/
theorem PkgFreeId.of_repl {m m' : Mem} {x : Var} (hst : ∀ o, o ≠ x → m'.st o = m.st o)
    {T T' : Val} {t : Ty} {c d d' : Nat} {es es' : List Val}
    (hT : m.st x = some ⟨true, some T⟩) (hT' : m'.st x = some ⟨true, some T'⟩)
    (hr : Repl (.node t c d es) (.node t c d' es') T T') (hfree : PkgFreeIn T c)
    (hes : ∀ e ∈ es', e ∈ es ∨ ∀ i ∈ e.ids, FreshAddr m i)
    {i : Nat} (hnf : ¬ FreshAddr m i) (h : PkgFreeId m i) : PkgFreeId m' i := by
  intro r U hU fs te ms ev cs hP t1 c1 d1 es1 hN
  by_cases hrx : r = x
  · subst hrx
    rw [hT'] at hU; cases hU
    rcases NSE_sub hr hP with h1 | h1 | ⟨P0, hP0, hrP⟩
    · rcases h1.cases' with h2 | ⟨e', hc', hs'⟩
      · cases h2
      · cases hc' with
        | elem he =>
          rcases hes _ he with hold | hfr
          · exact h r T hT fs te ms ev cs ((Sub.child hold hs').trans hr.sub) t1 c1 d1 es1 hN
          · have hsN : ∀ j ∈ (Val.node t1 c1 d1 es1).ids, FreshAddr m j := fun j hj =>
              hfr j (hs'.ids j (Child.ids Child.pkg j (hN.ids j hj)))
            exact ⟨fun h1 => hnf (h1 ▸ hsN c1 (by simp [Val.ids])),
              fun h2 => hnf (h2 ▸ hsN d1 (by simp [Val.ids]))⟩
    · exact h r T hT fs te ms ev cs h1 t1 c1 d1 es1 hN
    · obtain ⟨ev0, rfl, hsub⟩ := hrP.pkg_inv
      exact ((hfree fs te ms ev0 cs hP0 t c d es hsub).1 rfl).elim
  · rw [hst r hrx] at hU; exact h r U hU fs te ms ev cs hP t1 c1 d1 es1 hN

/-- AGORA-901: **what the borrow names after a change through it** no
    package holds: its node, which no package held before and none holds now
    (`PkgFreeId.of_repl`), and that node's views, none. -/
theorem MInv.editB_names {m1 m' : Mem} {Γ1 : Ctx} {F : List Var} (hi : MInv m1 Γ1) {x : Var} {Ex : Entry}
    (hx : Γ1 x = some Ex) (hmx : Ex.mode = .bor) (hl : Ex.live = true) {op : Edit}
    (hthru : ThruOK Γ1 F op Ex.ty Ex.path) {c : Nat} (hxs : m1.st x = some ⟨false, some (.href c)⟩)
    {o : Var} {T T' : Val} {t : Ty} {d d' : Nat} {es es' : List Val}
    (hT0 : m1.st o = some ⟨true, some T⟩) (hst : ∀ w, w ≠ o → m'.st w = m1.st w)
    (hT' : m'.st o = some ⟨true, some T'⟩) (hr : Repl (.node t c d es) (.node t c d' es') T T')
    (hes : ∀ e ∈ es', e ∈ es ∨ ∀ i ∈ e.ids, FreshAddr m1 i)
    (hnv : ∀ i o l, ¬ Sub (.view i o l) (.node t c d' es'))
    (hnv0 : ∀ i o l, ¬ Sub (.view i o l) (.node t c d es)) :
    PkgFreeIn T c ∧ ∀ i, PkgNames m' Γ1 Ex (.href c) i → PkgFreeId m' i := by
  have hf0 := hi.thru_free hx hmx hl hthru hxs
  have hfree : PkgFreeIn T c := hf0 o T hT0
  have hcT : c ∈ T.ids := hr.sub.ids c (by simp [Val.ids])
  have hnf : ¬ FreshAddr m1 c := fun ⟨h1, _⟩ => h1 o T hT0 hcT
  refine ⟨hfree, fun i hn => ?_⟩
  rcases hn with ⟨_, _, ⟨c', hb, rfl⟩ | ⟨o', l, h⟩⟩ | ⟨_, _, o', l, hb⟩ |
      ⟨_, _, c', r, U, t1, d1, es1, hb | ⟨_, _, hb⟩, hU, hsU, o', l, hv⟩ | ⟨h, _⟩
  · obtain rfl := hb.href_eq
    exact PkgFreeId.of_repl hst hT0 hT' hr hfree hes hnf hf0
  · cases h
  · cases hb
  rotate_left
  · cases hb
  · rw [hmx] at h; cases h
  · obtain rfl := hb.href_eq
    by_cases hro : r = o
    · subst hro
      rw [hT'] at hU; cases hU
      have hnd := hi.heap.nodup r T hT0
      have hn0 : ∀ {N : Val}, Sub N T → c' ∈ N.head → N = .node t c' d es := fun hN hh =>
        sub_unique hnd hN hr.sub hh (by simp [Val.head])
      rcases NSE_sub hr hsU with h1 | h1 | ⟨P0, hP0, hrP⟩
      · rcases h1.cases' with h2 | ⟨e', hc', hs'⟩
        · cases h2; exact absurd hv (hnv _ _ _)
        · cases hc' with
          | elem he =>
            rcases hes _ he with hold | hfr
            · exact (head_not_below (hr.sub.nodup hnd) (Child.elem hold) hs' (i := c')
                (by simp [Val.head]) (by simp [Val.head])).elim
            · exact (hnf (hfr c' (hs'.ids c' (by simp [Val.ids])))).elim
      · rw [hn0 h1 (by simp [Val.head])] at hv; exact absurd hv (hnv0 _ _ _)
      · obtain ⟨t0, d0, es0, rfl⟩ := hrP.node_inv
        rw [hn0 hP0 (by simp [Val.head])] at hrP
        rcases hrP.views (fun _ _ _ h => by cases h) hv with h2 | h2
        · exact absurd h2 (hnv0 _ _ _)
        · exact absurd h2 (hnv _ _ _)
    · rw [hst r hro] at hU
      exact (hi.heap.disj r o U T hro hU hT0 c' (hsU.ids c' (by simp [Val.ids])) hcT).elim

/-! ### AGORA-937: a change strictly inside a `Vec` root's elements -/

/-- A dependency on a root's view and one on its handle land at the same
    node: the root's (`Lands`). -/
theorem lands_view_iff_self {n n0 : Val} : Lands .view n n0 ↔ Lands .self n n0 := by
  simp [Lands]

theorem landed_view_iff_self {m : Mem} {r : Var} {n : Val} :
    Landed m ⟨r, .view⟩ n ↔ Landed m ⟨r, .self⟩ n := by
  unfold Landed
  simp only [lands_view_iff_self]
  constructor <;> rintro (h | ⟨h, _⟩)
  · exact Or.inl h
  · cases h
  · exact Or.inl h
  · cases h

/-- What a root's view keeps is what its handle keeps: both reach the
    root's own node (`landed_view_iff_self`). -/
theorem HKeep.view_of_self {m m' : Mem} {r : Var} (h : HKeep m m' ⟨r, .self⟩) : HKeep m m' ⟨r, .view⟩ := by
  obtain ⟨h1, h2, h3, h4⟩ := h
  refine ⟨fun c t H hH hb ⟨d, es, hl, hw, hv, hn, hs⟩ => ?_, fun k p hb hl => ?_, fun k hl => ?_,
    fun s d H hsv hH hb ⟨c, es, hl, hw, hv⟩ => ?_⟩
  · obtain ⟨d', es', hl', hw', hv', hn', hs'⟩ := h1 c t H hH hb ⟨d, es, landed_view_iff_self.mp hl, hw, hv, hn, hs⟩
    exact ⟨d', es', landed_view_iff_self.mpr hl', hw', hv', hn', hs'⟩
  · have hl0 : ArcLanded m ⟨r, .self⟩ (Val.share k p) := by
      rcases hl with ⟨n0, hr, hla⟩ | ⟨h, _⟩
      · exact Or.inl ⟨n0, hr, lands_view_iff_self.mp hla⟩
      · cases h
    rcases h2 k p hb hl0 with ⟨n0, hr, hla⟩ | ⟨h, _⟩
    · exact Or.inl ⟨n0, hr, lands_view_iff_self.mpr hla⟩
    · cases h
  · obtain ⟨n1, hr1, hla1⟩ := hl
    obtain ⟨n0, hr, hla⟩ := h3 k ⟨n1, hr1, lands_view_iff_self.mp hla1⟩
    exact ⟨n0, hr, lands_view_iff_self.mpr hla⟩
  · obtain ⟨c', es', hl', hw', hv'⟩ := h4 s d H hsv hH hb ⟨c, es, landed_view_iff_self.mp hl, hw, hv⟩
    exact ⟨c', es', landed_view_iff_self.mpr hl', hw', hv'⟩

/-- **A view of a `Vec` root's own buffer stays valid through a change
    strictly inside the root's elements** (`.dropIn`): the root's node keeps
    its address and its length, and its new elements are well-formed. -/
theorem vkeep_view_below {m m' : Mem} {o : Var} {T T' n n' : Val}
    (hT : m.st o = some ⟨true, some T⟩) (hT' : m'.st o = some ⟨true, some T'⟩)
    (hTn : ∃ u c d es, T = .node u c d es) (hr : Repl n n' T T') (hb : Below n T)
    (hn : ∀ τ0, WFv τ0 n → WFv τ0 n') : VKeep m m' ⟨o, .view⟩ := by
  intro d o' l s ⟨c, es, hk, hla, hle, hw⟩
  obtain ⟨u, cT, dT, esT, rfl⟩ := hTn
  rcases hla with ⟨n0, hrn, hl⟩ | ⟨hks, _⟩
  · have hn0 : n0 = .node u cT dT esT := by
      rcases hrn with ⟨T0, h0, htop⟩ | ⟨_, _, h0, _⟩ | ⟨_, _, _, _, h0, _⟩ | ⟨_, _, _, h0, _⟩ | ⟨_, _, h0, _⟩
      · rw [hT] at h0; cases h0; cases htop; rfl
      all_goals (rw [hT] at h0; cases h0)
    subst hn0
    have heq : Val.node s c d es = .node u cT dT esT := by
      rcases hl with ⟨h1, _⟩ | ⟨_, h2⟩ | ⟨h1, _⟩ | ⟨_, h1, _⟩ | ⟨h1_o, _⟩ | ⟨_, _, h1_f, _⟩
      · simp at h1
      · exact h2
      · simp at h1
      · simp at h1
      · simp at h1_o
      · simp at h1_f
    cases heq
    cases hr with
    | here => exact (Below.not_self hb).elim
    | @elem _ _ _ pre post e e' hr' =>
      refine ⟨c, pre ++ e' :: post, hk, Or.inl ⟨_, Or.inl ⟨_, hT', Top.refl _⟩, Or.inr (Or.inl ⟨rfl, rfl⟩)⟩,
        by simpa using hle, NSE_wf (Repl.elem hr') hw hn⟩
  · simp [Kind.viaPay] at hks

/-- AGORA-1037: a rewrite of a node inside element `j` of a root node
    whose addresses are distinct is a rewrite of element `j`: the root
    node keeps its other elements, at their indices. -/
theorem repl_belowAt_mid {n n' T T' : Val} (hr : Repl n n' T T') {j : Nat} (hb : BelowAt j n T)
    (hnd : T.ids.Nodup) {a : Nat} (ha : a ∈ n.ids) :
    ∃ u c d pre post e0 e0', T = .node u c d (pre ++ e0 :: post) ∧
      T' = .node u c d (pre ++ e0' :: post) ∧ j = pre.length := by
  obtain ⟨ty, c, d, es, e, rfl, he, hs⟩ := hb
  cases hr with
  | here => exact (Below.not_self (BelowAt.below ⟨ty, c, d, es, e, rfl, he, hs⟩)).elim
  | @elem _ _ _ pre post e0 e0' hr' =>
    simp only [ids_node, List.nodup_cons] at hnd
    have hk : (pre ++ e0 :: post)[pre.length]? = some e0 := by simp
    exact ⟨_, _, _, pre, post, e0, e0', rfl, rfl,
      nodup_idsL_index hnd.2.2 he hk (hs.ids a ha) (hr'.sub.ids a ha)⟩

/-- What a change that does not reallocate does to the root it reaches
    `k`: a `.drop`, or a `.dropIn` with the root a node and the change's
    node strictly inside its elements (`Lands .inner`, the root's node its
    only top part). -/
theorem effAt_dropE {op : Edit} {k : Kind} {s : Bool} {Eo : Entry} {T n0 n : Val}
    (hre : op.effAt k s Eo.rvec ≠ .realloc) (hnr : Eo.mode ≠ .region) (hwT : WFv Eo.ty T) (htop : Top n0 T)
    (hfl : ∀ p, k = .fld p → n0 = T) (hla : Lands k n n0) :
    op.effAt k s Eo.rvec = .drop ∨
      (op.effAt k s Eo.rvec = .dropIn ∧ (∃ u c d es, T = .node u c d es) ∧ Below n T) ∨
      (∃ j, op.effAt k s Eo.rvec = .dropInAt j ∧ (∃ u c d es, T = .node u c d es) ∧ BelowAt j n T) ∨
      (∃ p v, op.effAt k s Eo.rvec = .dropFld [p] ∧ fieldAt p T = some v ∧ Sub n v) := by
  rcases Edit.effAt_not_realloc hre with h | ⟨h, hk, hv⟩ | ⟨j, h, hk, hv⟩ | ⟨p, h, hk⟩
  · exact Or.inl h
  · refine Or.inr (Or.inl ⟨h, ?_⟩)
    obtain ⟨u, hu⟩ := Ty.isVec_eq (by rwa [Entry.rvec_of_ne hnr] at hv)
    rw [hu] at hwT
    subst hk
    cases hwT with
    | node _ =>
      cases htop
      rcases hla with ⟨h1, _⟩ | ⟨h1, _⟩ | ⟨_, hb⟩ | ⟨_, h1, _⟩ | ⟨_, hb_o⟩ | ⟨_, _, h1, _⟩
      · cases h1
      · cases h1
      · exact ⟨⟨_, _, _, _, rfl⟩, hb⟩
      · cases h1
      · exact ⟨⟨_, _, _, _, rfl⟩, hb_o⟩
      · cases h1
  · -- AGORA-1037: through a borrow inside element `j`, strictly inside element `j`
    refine Or.inr (Or.inr (Or.inl ⟨j, h, ?_⟩))
    obtain ⟨u, hu⟩ := Ty.isVec_eq (by rwa [Entry.rvec_of_ne hnr] at hv)
    rw [hu] at hwT
    subst hk
    cases hwT with
    | node _ =>
      cases htop
      rcases hla with ⟨h1, _⟩ | ⟨h1, _⟩ | ⟨h1, _⟩ | ⟨j', h1, hb⟩ | ⟨h1_o, _⟩ | ⟨_, _, h1_f, _⟩
      · cases h1
      · cases h1
      · cases h1
      · cases h1; exact ⟨⟨_, _, _, _, rfl⟩, hb⟩
      · cases h1_o
      · cases h1_f
  · -- AGORA-2256: through a borrow in the field at `p`, in that field
    obtain rfl := hfl p hk
    rcases hla with ⟨h1, _⟩ | ⟨h1, _⟩ | ⟨h1, _⟩ | ⟨_, h1, _⟩ | ⟨h1, _⟩ | ⟨p', v, h1, _, hv, hs⟩ <;>
      rw [hk] at h1 <;> cases h1
    exact Or.inr (Or.inr (Or.inr ⟨p, v, h, hv, hs⟩))

/-! ### The owner's change -/

/-- The owner's change by `.drop`: one node of its tree rewritten in place
    (`MInv.change`, with `NewSlot.edit` and `deep_self_hkeep`; a `.drop`
    spares only borrows of the root's handle, when its elements hold no
    views, and what holds it by name). By `.dropIn` (AGORA-937), the root a
    node and the rewrite strictly inside its elements, it spares the root's
    views too (`vkeep_view_below`, `HKeep.view_of_self`). -/
theorem MInv.edit_dropE {m1 m' : Mem} {Γ1 : Ctx} {F : List Var} {e : Eff} (hi : MInv m1 Γ1)
    (hanch : RootbAnch Γ1 F) {o : Var} {Eo : Entry} (ho : Γ1 o = some Eo) (hoF : o ∉ F)
    (hcan : canDo Eo.mode e) (hds : DtorSafe Γ1 e false o) (hhs : HeldSpared Γ1 e false o)
    {T T' : Val} {t : Ty} {c d d' : Nat} {es es' : List Val}
    (hT : m1.st o = some ⟨true, some T⟩) (hT' : m'.st o = some ⟨true, some T'⟩)
    (hst : ∀ v, v ≠ o → m'.st v = m1.st v) (hheap : HeapOK m') (hsfT' : SelfFree T → SelfFree T')
    (hnv : m'.nv = m1.nv)
    (hhv : t.holdsView = false) (hr : Repl (.node t c d es) (.node t c d' es') T T')
    (hw' : WFv (.vec t) (.node t c d' es')) (hblk : m'.blk = m1.blk)
    (hsh' : SharesOK m' (.vec t) (.node t c d' es'))
    (hfree : PkgFreeIn T c) (hes : ∀ e ∈ es', e ∈ es ∨ ∀ i ∈ e.ids, FreshAddr m1 i)
    (he : e = .drop ∨ (e = .dropIn ∧ (∃ u c d es, T = .node u c d es) ∧ Below (.node t c d es) T) ∨
      (∃ j, e = .dropInAt j ∧ (∃ u c d es, T = .node u c d es) ∧ BelowAt j (.node t c d es) T) ∨
      (∃ p v, e = .dropFld [p] ∧ fieldAt p T = some v ∧ Sub (.node t c d es) v)) :
    MInv m' (A2.kill e false o Γ1) := by
  have hmo : Eo.mode = .own := by
    rcases hcan with h | ⟨b, h, _⟩
    · exact h
    · exact absurd h (hi.noInout o Eo b ho)
  have hkeep : ∀ k, Eff.kills e false k = false → VKeep m1 m' ⟨o, k⟩ ∧ HKeep m1 m' ⟨o, k⟩ := by
    intro k hk
    have hself : HKeep m1 m' ⟨o, .self⟩ := deep_self_hkeep hT hT' (hi.heap.nodup o T hT) hr hw' hhv hsh'
    cases k with
    | self =>
      refine ⟨?_, hself⟩
      intro _ _ _ _ ⟨_, _, hks, _⟩
      exact absurd rfl hks
    | inner => rcases he with rfl | ⟨rfl, _⟩ | ⟨_, rfl, _⟩ | ⟨_, _, rfl, _⟩ <;> simp [Eff.kills] at hk
    | innerAt i =>
      rcases he with rfl | ⟨rfl, _⟩ | ⟨j, rfl, _, hb⟩ | ⟨_, _, rfl, _⟩
      · simp [Eff.kills] at hk
      · simp [Eff.kills] at hk
      · -- AGORA-1037: a change inside element `j` keeps what lies inside element `i ≠ j`
        have hij : i ≠ j := by intro h; subst h; simp [Eff.kills] at hk
        obtain ⟨u, cT, dT, pre, post, e0, e0', rfl, rfl, rfl⟩ :=
          repl_belowAt_mid hr hb (hi.heap.nodup o _ hT) (a := c) (by simp [ids_node])
        exact ⟨vkeepAt hT hT' (getElem?_mid_ne pre post e0 e0' hij),
          hkeepAt hT hT' (getElem?_mid_ne pre post e0 e0' hij)⟩
      · simp [Eff.kills] at hk
    | fld q =>
      rcases he with rfl | ⟨rfl, _⟩ | ⟨_, rfl, _⟩ | ⟨p, v, rfl, hv, hs⟩
      · simp [Eff.kills] at hk
      · simp [Eff.kills] at hk
      · simp [Eff.kills] at hk
      · -- AGORA-2256: a change in the field at `p` keeps what lies in a field apart from it
        have hpq : apart p q = true := by simpa [Eff.kills] using hk
        have hq := (repl_fieldAt (a := c) (by simp) hr (hi.heap.nodup o T hT) hv hs).2 q hpq
        exact ⟨vkeepFld hT hT' hq, hkeepFld hT hT' hq⟩
    | view =>
      rcases he with rfl | ⟨rfl, hTn, hb⟩ | ⟨_, rfl, hTn, hb⟩ | ⟨_, _, rfl, _⟩
      · simp [Eff.kills] at hk
      · exact ⟨vkeep_view_below hT hT' hTn hr hb (fun τ0 h0 => h0.node_hole hw'), hself.view_of_self⟩
      · exact ⟨vkeep_view_below hT hT' hTn hr hb.below (fun τ0 h0 => h0.node_hole hw'), hself.view_of_self⟩
      · simp [Eff.kills] at hk
    | share => rcases he with rfl | ⟨rfl, _⟩ | ⟨_, rfl, _⟩ | ⟨_, _, rfl, _⟩ <;> simp [Eff.kills] at hk
    | own => rcases he with rfl | ⟨rfl, _⟩ | ⟨_, rfl, _⟩ | ⟨_, _, rfl, _⟩ <;> simp [Eff.kills] at hk
    | name b t => exact ⟨vkeep_name _ _ _ _ _, hkeep_name _ _ _ _ _⟩
  have hnew : e ≠ .replace → ∀ Ex', some (killE e false o Eo) = some Ex' → Eo.live = true →
      Eo.held = [] → Eo.ty.holdsView = false → Ex'.live = true ∧ Ex'.held = [] := by
    intro _ Ex' hx' hl0 hh0 _
    simp only [Option.some.injEq] at hx'; subst hx'
    rw [killE_nil (root_vdeps (by rw [hmo]; rfl) hh0)]; exact ⟨hl0, hh0⟩
  have hne : e ≠ .replace := by rcases he with rfl | ⟨rfl, _⟩ | ⟨_, rfl, _⟩ | ⟨_, _, rfl, _⟩ <;> simp
  have h := hi.change hanch ho hoF (hmn_of_ne_replace false hne o) hhs (by rw [hmo]; simp) hst hheap
    hnv (fun k hk _ => hkeep k hk) (NewSlot.edit hi hanch ho hoF hmo hT hT' hst hhv hr hw' hblk hsh'
      (fun hdt hn => hds.no_share (by rcases he with rfl | ⟨rfl, _⟩ | ⟨_, rfl, _⟩ | ⟨_, _, rfl, _⟩ <;> rfl) ho hdt
        (by rw [hmo]; rfl) (Or.inl hn)) (by rcases he with rfl | ⟨rfl, _⟩ | ⟨_, rfl, _⟩ | ⟨_, _, rfl, _⟩ <;> simp)
      (fun hdt hn => hds.no_own (by rcases he with rfl | ⟨rfl, _⟩ | ⟨_, rfl, _⟩ | ⟨_, _, rfl, _⟩ <;> simp) ho hdt
        (by rw [hmo]; rfl) (Or.inl hn))) hds (fun h => by cases h)
    (fun h => by cases h) hnew
    (PkgKeep.of_repl hi hanch ho hoF hT hT' hst hr hfree hes
      (Or.inl fun i o l hv => hw'.noView (by simpa [Ty.holdsView] using hhv) hv)
      (fun Ex' o' w hx' hl' hs i hn => by
        simp only [Option.some.injEq] at hx'; subst hx'
        rw [hT'] at hs; cases hs
        have hos : Eo.mode.ownSlot = true := by rw [hmo]; rfl
        obtain ⟨hc, o2, l, hv⟩ := PkgNames.own (E := killE e false o Eo) (by rw [killE_mode]; exact hos) hn
        rw [killE_held] at hc
        have hl0 : Alive Eo := hl'.of_killE
        have hv0 : Sub (.view i o2 l) T := by
          rcases hr.views (fun _ _ _ h => by cases h) hv with h | h
          · exact h
          · exact absurd h (hw'.noView (by simpa [Ty.holdsView] using hhv))
        have hn0 : PkgNames m1 Γ1 Eo T i := Or.inr (Or.inr (Or.inr ⟨hos, hc, o2, l, hv0⟩))
        refine ⟨hi.pkgFree o Eo true T ho hl0 hT i hn0, fun ⟨h1, h2⟩ => ?_⟩
        rcases hi.named_home ho hl0 hT hn0 with ⟨r, U, hU, hiU⟩ | hp
        · exact h1 r U hU hiU
        · exact h2 hp))
    (fun T0 hT0 ho' => by
      rw [hT'] at hT0; cases hT0
      exact hsfT' (hi.selfOwn_killE ho hT (by rcases he with rfl | ⟨rfl, _⟩ | ⟨_, rfl, _⟩ | ⟨_, _, rfl, _⟩ <;> simp)
        (ho'.imp And.left fun h => by rwa [killE_dbind] at h)))
    hblk
  have heq : upd (A2.kill e false o Γ1) o (some (killE e false o Eo)) = A2.kill e false o Γ1 := by
    funext v
    by_cases hv : v = o
    · subst hv; simp [upd, A2.kill, ho]
    · rw [upd_ne _ _ hv]
  rw [heq] at h; exact h



/-- AGORA-937 (3d, route F): `MInv.edit_dropE` where the owner may be frozen:
    the change ends no borrowed parameter (`hnr`), and none's memory lies in
    the owner's tree (`hxa`). -/
theorem MInv.edit_dropE_ne {m1 m' : Mem} {Γ1 : Ctx} {F : List Var} {e : Eff} (hi : MInv m1 Γ1)
    (hanch : RootbAnch Γ1 F) {o : Var} {Eo : Entry} (ho : Γ1 o = some Eo)
    (hxa : ∀ p E, Γ1 p = some E → E.mode = .rootb →
      (∀ d ∈ E.path, d.root = o → d.kind.bound ≠ .none) ∧
      ((∀ t, E.ty ≠ .vec t) → ∀ d ∈ E.held, d.root = o → d.kind.bound ≠ .none))
    (hnr : ∀ p E, Γ1 p = some E → E.mode = .rootb → hits e false o E = false)
    (hcan : canDo Eo.mode e) (hds : DtorSafe Γ1 e false o)
    {T T' : Val} {t : Ty} {c d d' : Nat} {es es' : List Val}
    (hT : m1.st o = some ⟨true, some T⟩) (hT' : m'.st o = some ⟨true, some T'⟩)
    (hst : ∀ v, v ≠ o → m'.st v = m1.st v) (hheap : HeapOK m') (hsfT' : SelfFree T → SelfFree T')
    (hnv : m'.nv = m1.nv)
    (hhv : t.holdsView = false) (hr : Repl (.node t c d es) (.node t c d' es') T T')
    (hw' : WFv (.vec t) (.node t c d' es')) (hblk : m'.blk = m1.blk)
    (hsh' : SharesOK m' (.vec t) (.node t c d' es'))
    (hfree : PkgFreeIn T c) (hes : ∀ e ∈ es', e ∈ es ∨ ∀ i ∈ e.ids, FreshAddr m1 i)
    (he : e = .drop ∨ (e = .dropIn ∧ (∃ u c d es, T = .node u c d es) ∧ Below (.node t c d es) T) ∨
      (∃ j, e = .dropInAt j ∧ (∃ u c d es, T = .node u c d es) ∧ BelowAt j (.node t c d es) T) ∨
      (∃ p v, e = .dropFld [p] ∧ fieldAt p T = some v ∧ Sub (.node t c d es) v)) :
    MInv m' (A2.kill e false o Γ1) := by
  have hmo : Eo.mode = .own := by
    rcases hcan with h | ⟨b, h, _⟩
    · exact h
    · exact absurd h (hi.noInout o Eo b ho)
  have hkeep : ∀ k, Eff.kills e false k = false → VKeep m1 m' ⟨o, k⟩ ∧ HKeep m1 m' ⟨o, k⟩ := by
    intro k hk
    have hself : HKeep m1 m' ⟨o, .self⟩ := deep_self_hkeep hT hT' (hi.heap.nodup o T hT) hr hw' hhv hsh'
    cases k with
    | self =>
      refine ⟨?_, hself⟩
      intro _ _ _ _ ⟨_, _, hks, _⟩
      exact absurd rfl hks
    | inner => rcases he with rfl | ⟨rfl, _⟩ | ⟨_, rfl, _⟩ | ⟨_, _, rfl, _⟩ <;> simp [Eff.kills] at hk
    | innerAt i =>
      rcases he with rfl | ⟨rfl, _⟩ | ⟨j, rfl, _, hb⟩ | ⟨_, _, rfl, _⟩
      · simp [Eff.kills] at hk
      · simp [Eff.kills] at hk
      · -- AGORA-1037: a change inside element `j` keeps what lies inside element `i ≠ j`
        have hij : i ≠ j := by intro h; subst h; simp [Eff.kills] at hk
        obtain ⟨u, cT, dT, pre, post, e0, e0', rfl, rfl, rfl⟩ :=
          repl_belowAt_mid hr hb (hi.heap.nodup o _ hT) (a := c) (by simp [ids_node])
        exact ⟨vkeepAt hT hT' (getElem?_mid_ne pre post e0 e0' hij),
          hkeepAt hT hT' (getElem?_mid_ne pre post e0 e0' hij)⟩
      · simp [Eff.kills] at hk
    | fld q =>
      rcases he with rfl | ⟨rfl, _⟩ | ⟨_, rfl, _⟩ | ⟨p, v, rfl, hv, hs⟩
      · simp [Eff.kills] at hk
      · simp [Eff.kills] at hk
      · simp [Eff.kills] at hk
      · -- AGORA-2256: a change in the field at `p` keeps what lies in a field apart from it
        have hpq : apart p q = true := by simpa [Eff.kills] using hk
        have hq := (repl_fieldAt (a := c) (by simp) hr (hi.heap.nodup o T hT) hv hs).2 q hpq
        exact ⟨vkeepFld hT hT' hq, hkeepFld hT hT' hq⟩
    | view =>
      rcases he with rfl | ⟨rfl, hTn, hb⟩ | ⟨_, rfl, hTn, hb⟩ | ⟨_, _, rfl, _⟩
      · simp [Eff.kills] at hk
      · exact ⟨vkeep_view_below hT hT' hTn hr hb (fun τ0 h0 => h0.node_hole hw'), hself.view_of_self⟩
      · exact ⟨vkeep_view_below hT hT' hTn hr hb.below (fun τ0 h0 => h0.node_hole hw'), hself.view_of_self⟩
      · simp [Eff.kills] at hk
    | share => rcases he with rfl | ⟨rfl, _⟩ | ⟨_, rfl, _⟩ | ⟨_, _, rfl, _⟩ <;> simp [Eff.kills] at hk
    | own => rcases he with rfl | ⟨rfl, _⟩ | ⟨_, rfl, _⟩ | ⟨_, _, rfl, _⟩ <;> simp [Eff.kills] at hk
    | name b t => exact ⟨vkeep_name _ _ _ _ _, hkeep_name _ _ _ _ _⟩
  have hnew : e ≠ .replace → ∀ Ex', some (killE e false o Eo) = some Ex' → Eo.live = true →
      Eo.held = [] → Eo.ty.holdsView = false → Ex'.live = true ∧ Ex'.held = [] := by
    intro _ Ex' hx' hl0 hh0 _
    simp only [Option.some.injEq] at hx'; subst hx'
    rw [killE_nil (root_vdeps (by rw [hmo]; rfl) hh0)]; exact ⟨hl0, hh0⟩
  have hne : e ≠ .replace := by rcases he with rfl | ⟨rfl, _⟩ | ⟨_, rfl, _⟩ | ⟨_, _, rfl, _⟩ <;> simp
  have h := hi.change_ne hanch ho hxa hnr (by rw [hmo]; simp) hst hheap
    hnv (fun k hk _ => hkeep k hk) (NewSlot.edit_ne hi hanch ho hxa hmo hT hT' hst hhv hr hw' hblk hsh'
      (fun hdt hn => hds.no_share (by rcases he with rfl | ⟨rfl, _⟩ | ⟨_, rfl, _⟩ | ⟨_, _, rfl, _⟩ <;> rfl) ho hdt
        (by rw [hmo]; rfl) (Or.inl hn)) (by rcases he with rfl | ⟨rfl, _⟩ | ⟨_, rfl, _⟩ | ⟨_, _, rfl, _⟩ <;> simp)
      (fun hdt hn => hds.no_own (by rcases he with rfl | ⟨rfl, _⟩ | ⟨_, rfl, _⟩ | ⟨_, _, rfl, _⟩ <;> simp) ho hdt
        (by rw [hmo]; rfl) (Or.inl hn))) hds (fun h => by cases h)
    (fun h => by cases h) hnew
    (PkgKeep.of_repl_ne hi hanch ho hxa hT hT' hst hr hfree hes
      (Or.inl fun i o l hv => hw'.noView (by simpa [Ty.holdsView] using hhv) hv)
      (fun Ex' o' w hx' hl' hs i hn => by
        simp only [Option.some.injEq] at hx'; subst hx'
        rw [hT'] at hs; cases hs
        have hos : Eo.mode.ownSlot = true := by rw [hmo]; rfl
        obtain ⟨hc, o2, l, hv⟩ := PkgNames.own (E := killE e false o Eo) (by rw [killE_mode]; exact hos) hn
        rw [killE_held] at hc
        have hl0 : Alive Eo := hl'.of_killE
        have hv0 : Sub (.view i o2 l) T := by
          rcases hr.views (fun _ _ _ h => by cases h) hv with h | h
          · exact h
          · exact absurd h (hw'.noView (by simpa [Ty.holdsView] using hhv))
        have hn0 : PkgNames m1 Γ1 Eo T i := Or.inr (Or.inr (Or.inr ⟨hos, hc, o2, l, hv0⟩))
        refine ⟨hi.pkgFree o Eo true T ho hl0 hT i hn0, fun ⟨h1, h2⟩ => ?_⟩
        rcases hi.named_home ho hl0 hT hn0 with ⟨r, U, hU, hiU⟩ | hp
        · exact h1 r U hU hiU
        · exact h2 hp))
    (fun T0 hT0 ho' => by
      rw [hT'] at hT0; cases hT0
      exact hsfT' (hi.selfOwn_killE ho hT (by rcases he with rfl | ⟨rfl, _⟩ | ⟨_, rfl, _⟩ | ⟨_, _, rfl, _⟩ <;> simp)
        (ho'.imp And.left fun h => by rwa [killE_dbind] at h)))
    hblk
  have heq : upd (A2.kill e false o Γ1) o (some (killE e false o Eo)) = A2.kill e false o Γ1 := by
    funext v
    by_cases hv : v = o
    · subst hv; simp [upd, A2.kill, ho]
    · rw [upd_ne _ _ hv]
  rw [heq] at h; exact h

theorem MInv.edit_drop {m1 m' : Mem} {Γ1 : Ctx} {F : List Var} (hi : MInv m1 Γ1)
    (hanch : RootbAnch Γ1 F) {o : Var} {Eo : Entry} (ho : Γ1 o = some Eo) (hoF : o ∉ F)
    (hcan : canDo Eo.mode .drop) (hds : DtorSafe Γ1 .drop false o) (hhs : HeldSpared Γ1 .drop false o)
    {T T' : Val} {t : Ty} {c d d' : Nat} {es es' : List Val}
    (hT : m1.st o = some ⟨true, some T⟩) (hT' : m'.st o = some ⟨true, some T'⟩)
    (hst : ∀ v, v ≠ o → m'.st v = m1.st v) (hheap : HeapOK m') (hsfT' : SelfFree T → SelfFree T')
    (hnv : m'.nv = m1.nv)
    (hhv : t.holdsView = false) (hr : Repl (.node t c d es) (.node t c d' es') T T')
    (hw' : WFv (.vec t) (.node t c d' es')) (hblk : m'.blk = m1.blk)
    (hsh' : SharesOK m' (.vec t) (.node t c d' es'))
    (hfree : PkgFreeIn T c) (hes : ∀ e ∈ es', e ∈ es ∨ ∀ i ∈ e.ids, FreshAddr m1 i) :
    MInv m' (A2.kill .drop false o Γ1) :=
  hi.edit_dropE hanch ho hoF hcan hds hhs hT hT' hst hheap hsfT' hnv hhv hr hw' hblk hsh' hfree hes (Or.inl rfl)

/-- The owner's change by `.realloc`: a push through a copy of the handle of
    a root of the borrow's own type is the root's own push (`push_grow`). -/
theorem MInv.edit_grow {m1 : Mem} {Γ1 : Ctx} {F : List Var} (hi : MInv m1 Γ1)
    (hanch : RootbAnch Γ1 F) {o : Var} {Eo : Entry} (ho : Γ1 o = some Eo) (hl : Eo.live = true)
    (hoF : o ∉ F) (hcan : canDo Eo.mode .realloc) (hds : DtorSafe Γ1 .realloc false o) (hhs : HeldSpared Γ1 .realloc false o)
    {t : Ty} (hty : Eo.ty = .vec t) (hhv : t.holdsView = false)
    {t' : Ty} {c d : Nat} {es : List Val} (hT : m1.st o = some ⟨true, some (.node t' c d es)⟩)
    {v : Val} {D : List Dep} (hp : Pushed m1 Γ1 t v D) {d' : Nat} {A' : Nat → Bool} {N' : Nat}
    (hre : (d' = d ∧ A' = m1.alloc ∧ N' = m1.nid) ∨
      (d' = m1.nid ∧ A' = upd (upd m1.alloc d false) m1.nid true ∧ N' = m1.nid + 1))
    (hof : OwnFree o Eo) :
    MInv ({ m1 with alloc := A', nid := N' }.set o ⟨true, some (.node t' c d' (es ++ [v]))⟩)
      (A2.kill .realloc false o Γ1) := by
  have hmo : Eo.mode = .own := by
    rcases hcan with h | ⟨b, h, _⟩
    · exact h
    · exact absurd h (hi.noInout o Eo b ho)
  have hD : ownHeld true t D = [] := by simp [ownHeld, hhv]
  have h := push_grow hi hanch ho hl hcan hoF hty hT hp.ownHeld (by rw [hD]; simp [roots])
    (fun _ => hD) hre (by rw [hhv]; exact hds) (by rw [hhv]; exact hhs) hof (hf := Eo.heldFresh)
  rw [hD, hhv] at h
  have hanch2 : RootbAnch (A2.setE (A2.kill .realloc false o Γ1) o { Eo with held := Eo.held ++ [] }) F :=
    fun p Ep hp hm => by
      by_cases hpo : p = o
      · subst hpo; simp only [A2.setE, upd_same, Option.some.injEq] at hp; subst hp
        rw [hmo] at hm; cases hm
      · simp only [A2.setE, upd_ne _ _ hpo] at hp; exact hanch.kill _ _ _ p Ep hp hm
  have h2 := h.kill_more hanch2 hoF (by decide : Eff.realloc ≠ .replace) false
    ((hhs.of_kill _ _ _).of_setE (by rw [hmo]; simp))
  have heq : A2.kill .realloc false o (A2.setE (A2.kill .realloc false o Γ1) o { Eo with held := Eo.held ++ [] }) =
      A2.kill .realloc false o Γ1 := by
    funext w
    by_cases hw : w = o
    · subst hw; simp [A2.setE, A2.kill, ho]
    · simp only [A2.kill, A2.setE, upd_ne _ _ hw, Option.map_map, Function.comp_def, killE_idem]
  rw [heq] at h2; exact h2

/-! ### The steps -/

/-- `editPush`: a value moves in at the end of the node, its buffer kept. -/
theorem MInv.editB_push {m1 : Mem} {Γ1 : Ctx} {F : List Var} (hi : MInv m1 Γ1)
    (hanch : RootbAnch Γ1 F) {x y : Var} {Ex : Entry} {t : Ty} (hx : Γ1 x = some Ex)
    (hmx : Ex.mode = .bor) (hl : Ex.live = true) (hty : Ex.ty = .vec t) (hhv : t.holdsView = false)
    (_hxF : x ∉ F) (_hyx : y ≠ x) (hthru : ThruOK Γ1 F (.push y) Ex.ty Ex.path) (hts : ThruSpared Γ1 (.push y) Ex.ty Ex.path)
    {v : Val} {D : List Dep} (hp : Pushed m1 Γ1 t v D)
    {o : Var} {T T' : Val} {t' : Ty} {c d : Nat} {es : List Val}
    (hno : NodeOf m1 x o T t' c d es)
    (hr : Repl (.node t' c d es) (.node t' c d (es ++ [v])) T T') :
    MInv (m1.set o ⟨true, some T'⟩) (A2.setE (killThru (.push y) Ex.ty Ex.path Γ1) x Ex) := by
  have hro : ∀ d ∈ memDeps Ex.path, ∃ Er, Γ1 d.root = some Er ∧ Er.mode.ownSlot = true :=
    fun d hd => by
      obtain ⟨_, _, Er, hEr, _, hcan, _⟩ := hthru d hd
      exact ⟨Er, hEr, hcan.ownSlot⟩
  obtain ⟨dep, hdm, T0, n0, c0, d0, es0, hxs, hT0, htop, hla, _, hw0, _, huniq, hsh0, hfl⟩ :=
    hi.thru_owner hx hmx hl hty hro hthru.noShare
  obtain ⟨rfl, rfl, ht', rfl, rfl, rfl⟩ := huniq _ _ _ _ _ _ hno
  subst t'
  obtain ⟨hoF, _, Eo, hEo, hlo, hcan, hds, _, _, hofo⟩ := hthru dep hdm
  have hargE : argE Γ1 dep.root = Eo := by unfold argE; rw [hEo]; rfl
  have hhs0 := hts dep hdm
  rw [hargE] at hhs0
  have hxo : x ≠ dep.root := fun e => by rw [e, hT0] at hxs; cases hxs
  have hst : ∀ w, w ≠ dep.root → (m1.set dep.root ⟨true, some T'⟩).st w = m1.st w :=
    fun w hw => by simp [upd_ne _ _ hw]
  have hT' : (m1.set dep.root ⟨true, some T'⟩).st dep.root = some ⟨true, some T'⟩ := by simp
  have hw' : WFv (.vec t) (.node t c d (es ++ [v])) := by
    cases hw0 with
    | node hes =>
      refine WFv.node fun e he => ?_
      rcases List.mem_append.mp he with h | h
      · exact hes e h
      · simp only [List.mem_singleton] at h; subst h; exact hp.wf
  have hsh' : SharesOK (m1.set dep.root ⟨true, some T'⟩) (.vec t) (.node t c d (es ++ [v])) :=
    hsh0.node_push hp.sh rfl
  have hhref := editB_hrefAt (H := Ex.held) hT' (hi.heap.nodup _ _ hT0) htop hfl hla hr hw' hhv hsh'
  -- AGORA-901: the new element moved in, fresh; the borrow's node no package holds
  have hes : ∀ e ∈ es ++ [v], e ∈ es ∨ ∀ i ∈ e.ids, FreshAddr m1 i := fun e he => by
    rcases List.mem_append.mp he with h | h
    · exact Or.inl h
    · simp only [List.mem_singleton] at h; subst h
      exact Or.inr fun i hi' => ⟨fun r U hU hiU => hp.dis r U hU i hi' hiU, hp.np i hi'⟩
  obtain ⟨hfree, hpfx⟩ := hi.editB_names hx hmx hl hthru hxs hT0 hst hT' hr hes
    (fun _ _ _ h => hw'.noView (by simpa [Ty.holdsView] using hhv) h)
    (fun _ _ _ h => hw0.noView (by simpa [Ty.holdsView] using hhv) h)
  have hown : MInv (m1.set dep.root ⟨true, some T'⟩)
      (A2.kill ((Edit.push y).effAt dep.kind (decide (Eo.ty = Ex.ty)) Eo.rvec) false dep.root Γ1) := by
    by_cases hre : (Edit.push y).effAt dep.kind (decide (Eo.ty = Ex.ty)) Eo.rvec = .realloc
    · -- through a copy of the owner's handle, of its type: the owner's whole tree
      obtain ⟨_, hk, hs⟩ := Edit.effAt_realloc hre
      have htyo : Eo.ty = .vec t := by rw [of_decide_eq_true hs, hty]
      have hwT : WFv (.vec t) T := by
        obtain ⟨T1, h1, h2, _⟩ := hi.own_val hEo hlo hcan.ownSlot
        rw [hT0] at h1; cases h1; rw [htyo] at h2; exact h2
      obtain ⟨cT, dT, esT, hTe⟩ : ∃ cT dT esT, T = .node t cT dT esT := by
        cases hwT with | node _ => exact ⟨_, _, _, rfl⟩
      have hTn : T = .node t c d es := by
        rcases hla with ⟨_, hnn⟩ | ⟨hkv, _⟩ | ⟨hki, _⟩ | ⟨_, hki, _⟩ | ⟨hki_o, _⟩ | ⟨_, _, hki_f, _⟩
        · rw [hnn]; rw [hTe] at htop ⊢; exact htop.node.symm
        · rw [hk] at hkv; cases hkv
        · rw [hk] at hki; cases hki
        · rw [hk] at hki; cases hki
        · rw [hk] at hki_o; cases hki_o
        · rw [hk] at hki_f; cases hki_f
      subst hTn
      have hT'n : T' = .node t c d (es ++ [v]) := hr.here_inv
      subst hT'n
      rw [hre]; rw [hre] at hcan hds
      exact MInv.edit_grow hi hanch hEo hlo hoF hcan hds (by rw [hre] at hhs0; exact hhs0) htyo hhv hT0 hp (Or.inl ⟨rfl, rfl, rfl⟩) hofo
    · have hwT : WFv Eo.ty T := by
        obtain ⟨T1, h1, h2, _⟩ := hi.own_val hEo hlo hcan.ownSlot
        rw [hT0] at h1; cases h1; exact h2
      have hed := effAt_dropE hre (fun h => by have := hcan.ownSlot; rw [h] at this; cases this) hwT htop hfl hla
      generalize (Edit.push y).effAt dep.kind (decide (Eo.ty = Ex.ty)) Eo.rvec = e at hcan hds hed hhs0 ⊢
      have hvv : ∀ d0 o0 l0, ¬ Sub (.view d0 o0 l0) v := fun d0 o0 l0 hs => by
        obtain ⟨s, hin⟩ := hp.wf.sub_view hs
        have := hin.holdsView; rw [hhv] at this; cases this
      have hvT : ∀ d0 o0 l0, Sub (.view d0 o0 l0) T →
          (∃ o' U, OwnedAt m1 o' U ∧ d0 ∈ U.ids) ∨ PayAddr m1 d0 := by
        intro d0 o0 l0 hs
        obtain ⟨T1, h1, hwT, hvsT⟩ := hi.own_val hEo hlo hcan.ownSlot
        rw [hT0] at h1; cases h1
        obtain ⟨s, hin⟩ := hwT.sub_view hs
        obtain ⟨_, _, _, hv1, hvo⟩ := hvsT s _ hin
        cases hv1
        exact hvo.elim (fun ⟨_, _, ha⟩ => ha.owned hi.heap) (fun hsv => .inr hsv.payAddr)
      exact MInv.edit_dropE hi hanch hEo hoF hcan hds hhs0 hT0 hT' hst
        (HeapOK.editPush hi.heap hT0 hp.nd hp.al hp.dis hp.np (fun _ _ _ h => absurd h (hvv _ _ _)) hp.sf
          hvT (Or.inl ⟨rfl, rfl, rfl⟩) hr)
        (SelfFree.editPush hi.heap hT0 hp.nd hp.al hp.dis hp.np (fun _ _ _ h => absurd h (hvv _ _ _)) hp.sf
          hvT (Or.inl ⟨rfl, rfl, rfl⟩) hr) (by simp)
        hhv hr hw' rfl hsh' hfree hes hed
  exact MInv.editB_rest hi.wf hi.noSelf hi.names hi.fresh hanch rfl hx hmx hl hty hthru hts hdm (by rw [hargE]; exact hown)
    (by rw [hst x hxo]; exact hxs) hhref hpfx

/-- `editPushRealloc`: the same, the node's buffer moving to a fresh one. -/
theorem MInv.editB_pushRealloc {m1 : Mem} {Γ1 : Ctx} {F : List Var} (hi : MInv m1 Γ1)
    (hanch : RootbAnch Γ1 F) {x y : Var} {Ex : Entry} {t : Ty} (hx : Γ1 x = some Ex)
    (hmx : Ex.mode = .bor) (hl : Ex.live = true) (hty : Ex.ty = .vec t) (hhv : t.holdsView = false)
    (_hxF : x ∉ F) (_hyx : y ≠ x) (hthru : ThruOK Γ1 F (.push y) Ex.ty Ex.path) (hts : ThruSpared Γ1 (.push y) Ex.ty Ex.path)
    {v : Val} {D : List Dep} (hp : Pushed m1 Γ1 t v D)
    {o : Var} {T T' : Val} {t' : Ty} {c d : Nat} {es : List Val}
    (hno : NodeOf m1 x o T t' c d es)
    (hr : Repl (.node t' c d es) (.node t' c m1.nid (es ++ [v])) T T') :
    MInv ({ m1 with alloc := upd (upd m1.alloc d false) m1.nid true, nid := m1.nid + 1 }.set o
      ⟨true, some T'⟩) (A2.setE (killThru (.push y) Ex.ty Ex.path Γ1) x Ex) := by
  have hro : ∀ d ∈ memDeps Ex.path, ∃ Er, Γ1 d.root = some Er ∧ Er.mode.ownSlot = true :=
    fun d hd => by
      obtain ⟨_, _, Er, hEr, _, hcan, _⟩ := hthru d hd
      exact ⟨Er, hEr, hcan.ownSlot⟩
  obtain ⟨dep, hdm, T0, n0, c0, d0, es0, hxs, hT0, htop, hla, _, hw0, _, huniq, hsh0, hfl⟩ :=
    hi.thru_owner hx hmx hl hty hro hthru.noShare
  obtain ⟨rfl, rfl, ht', rfl, rfl, rfl⟩ := huniq _ _ _ _ _ _ hno
  subst t'
  obtain ⟨hoF, _, Eo, hEo, hlo, hcan, hds, _, _, hofo⟩ := hthru dep hdm
  have hargE : argE Γ1 dep.root = Eo := by unfold argE; rw [hEo]; rfl
  have hhs0 := hts dep hdm
  rw [hargE] at hhs0
  have hxo : x ≠ dep.root := fun e => by rw [e, hT0] at hxs; cases hxs
  have hst : ∀ w, w ≠ dep.root →
      ({ m1 with alloc := upd (upd m1.alloc d false) m1.nid true, nid := m1.nid + 1 }.set dep.root ⟨true, some T'⟩).st w = m1.st w :=
    fun w hw => by simp [upd_ne _ _ hw]
  have hT' :
      ({ m1 with alloc := upd (upd m1.alloc d false) m1.nid true, nid := m1.nid + 1 }.set dep.root ⟨true, some T'⟩).st dep.root = some ⟨true, some T'⟩ := by
    simp
  have hw' : WFv (.vec t) (.node t c m1.nid (es ++ [v])) := by
    cases hw0 with
    | node hes =>
      refine WFv.node fun e he => ?_
      rcases List.mem_append.mp he with h | h
      · exact hes e h
      · simp only [List.mem_singleton] at h; subst h; exact hp.wf
  have hsh' : SharesOK ({ m1 with alloc := upd (upd m1.alloc d false) m1.nid true, nid := m1.nid + 1 }.set
      dep.root ⟨true, some T'⟩) (.vec t) (.node t c m1.nid (es ++ [v])) :=
    hsh0.node_push hp.sh rfl
  have hhref := editB_hrefAt (H := Ex.held) hT' (hi.heap.nodup _ _ hT0) htop hfl hla hr hw' hhv hsh'
  -- AGORA-901: the new element moved in, fresh; the borrow's node no package holds
  have hes : ∀ e ∈ es ++ [v], e ∈ es ∨ ∀ i ∈ e.ids, FreshAddr m1 i := fun e he => by
    rcases List.mem_append.mp he with h | h
    · exact Or.inl h
    · simp only [List.mem_singleton] at h; subst h
      exact Or.inr fun i hi' => ⟨fun r U hU hiU => hp.dis r U hU i hi' hiU, hp.np i hi'⟩
  obtain ⟨hfree, hpfx⟩ := hi.editB_names hx hmx hl hthru hxs hT0 hst hT' hr hes
    (fun _ _ _ h => hw'.noView (by simpa [Ty.holdsView] using hhv) h)
    (fun _ _ _ h => hw0.noView (by simpa [Ty.holdsView] using hhv) h)
  have hown :
      MInv ({ m1 with alloc := upd (upd m1.alloc d false) m1.nid true, nid := m1.nid + 1 }.set dep.root ⟨true, some T'⟩)
        (A2.kill ((Edit.push y).effAt dep.kind (decide (Eo.ty = Ex.ty)) Eo.rvec) false dep.root Γ1) := by
    by_cases hre : (Edit.push y).effAt dep.kind (decide (Eo.ty = Ex.ty)) Eo.rvec = .realloc
    · obtain ⟨_, hk, hs⟩ := Edit.effAt_realloc hre
      have htyo : Eo.ty = .vec t := by rw [of_decide_eq_true hs, hty]
      have hwT : WFv (.vec t) T := by
        obtain ⟨T1, h1, h2, _⟩ := hi.own_val hEo hlo hcan.ownSlot
        rw [hT0] at h1; cases h1; rw [htyo] at h2; exact h2
      obtain ⟨cT, dT, esT, hTe⟩ : ∃ cT dT esT, T = .node t cT dT esT := by
        cases hwT with | node _ => exact ⟨_, _, _, rfl⟩
      have hTn : T = .node t c d es := by
        rcases hla with ⟨_, hnn⟩ | ⟨hkv, _⟩ | ⟨hki, _⟩ | ⟨_, hki, _⟩ | ⟨hki_o, _⟩ | ⟨_, _, hki_f, _⟩
        · rw [hnn]; rw [hTe] at htop ⊢; exact htop.node.symm
        · rw [hk] at hkv; cases hkv
        · rw [hk] at hki; cases hki
        · rw [hk] at hki; cases hki
        · rw [hk] at hki_o; cases hki_o
        · rw [hk] at hki_f; cases hki_f
      subst hTn
      have hT'n : T' = .node t c m1.nid (es ++ [v]) := hr.here_inv
      subst hT'n
      rw [hre]; rw [hre] at hcan hds
      exact MInv.edit_grow hi hanch hEo hlo hoF hcan hds (by rw [hre] at hhs0; exact hhs0) htyo hhv hT0 hp (Or.inr ⟨rfl, rfl, rfl⟩) hofo
    · have hwT : WFv Eo.ty T := by
        obtain ⟨T1, h1, h2, _⟩ := hi.own_val hEo hlo hcan.ownSlot
        rw [hT0] at h1; cases h1; exact h2
      have hed := effAt_dropE hre (fun h => by have := hcan.ownSlot; rw [h] at this; cases this) hwT htop hfl hla
      generalize (Edit.push y).effAt dep.kind (decide (Eo.ty = Ex.ty)) Eo.rvec = e at hcan hds hed hhs0 ⊢
      have hvv : ∀ d0 o0 l0, ¬ Sub (.view d0 o0 l0) v := fun d0 o0 l0 hs => by
        obtain ⟨s, hin⟩ := hp.wf.sub_view hs
        have := hin.holdsView; rw [hhv] at this; cases this
      have hvT : ∀ d0 o0 l0, Sub (.view d0 o0 l0) T →
          (∃ o' U, OwnedAt m1 o' U ∧ d0 ∈ U.ids) ∨ PayAddr m1 d0 := by
        intro d0 o0 l0 hs
        obtain ⟨T1, h1, hwT, hvsT⟩ := hi.own_val hEo hlo hcan.ownSlot
        rw [hT0] at h1; cases h1
        obtain ⟨s, hin⟩ := hwT.sub_view hs
        obtain ⟨_, _, _, hv1, hvo⟩ := hvsT s _ hin
        cases hv1
        exact hvo.elim (fun ⟨_, _, ha⟩ => ha.owned hi.heap) (fun hsv => .inr hsv.payAddr)
      exact MInv.edit_dropE hi hanch hEo hoF hcan hds hhs0 hT0 hT' hst
        (HeapOK.editPush hi.heap hT0 hp.nd hp.al hp.dis hp.np (fun _ _ _ h => absurd h (hvv _ _ _)) hp.sf
          hvT (Or.inr ⟨rfl, rfl, rfl⟩) hr)
        (SelfFree.editPush hi.heap hT0 hp.nd hp.al hp.dis hp.np (fun _ _ _ h => absurd h (hvv _ _ _)) hp.sf
          hvT (Or.inr ⟨rfl, rfl, rfl⟩) hr) (by simp)
        hhv hr hw' rfl hsh' hfree hes hed
  exact MInv.editB_rest hi.wf hi.noSelf hi.names hi.fresh hanch rfl hx hmx hl hty hthru hts hdm (by rw [hargE]; exact hown)
    (by rw [hst x hxo]; exact hxs) hhref hpfx

/-- `editTrunc`: the node's elements from the `n`-th on are freed. -/
theorem MInv.editB_trunc {m : Mem} {Γ : Ctx} {F : List Var} (hi : MInv m Γ)
    (hanch : RootbAnch Γ F) {x : Var} {i : Expr} {Ex : Entry} {t : Ty} (hx : Γ x = some Ex)
    (hmx : Ex.mode = .bor) (hl : Ex.live = true) (hty : Ex.ty = .vec t) (hhv : t.holdsView = false)
    (_hxF : x ∉ F) (hthru : ThruOK Γ F (.trunc i) Ex.ty Ex.path) (hts : ThruSpared Γ (.trunc i) Ex.ty Ex.path)
    {o : Var} {T T' : Val} {t' : Ty} {c d n : Nat} {es : List Val} {a' : Nat → Bool}
    (hno : NodeOf m x o T t' c d es) (hf : FreesL m.alloc (es.drop n) a')
    (hr : Repl (.node t' c d es) (.node t' c d (es.take n)) T T') :
    MInv ({ m with alloc := a' }.set o ⟨true, some T'⟩) (A2.setE (killThru (.trunc i) Ex.ty Ex.path Γ) x Ex) := by
  have hro : ∀ d ∈ memDeps Ex.path, ∃ Er, Γ d.root = some Er ∧ Er.mode.ownSlot = true :=
    fun d hd => by
      obtain ⟨_, _, Er, hEr, _, hcan, _⟩ := hthru d hd
      exact ⟨Er, hEr, hcan.ownSlot⟩
  obtain ⟨dep, hdm, T0, n0, c0, d0, es0, hxs, hT0, htop, hla, _, hw0, _, huniq, hsh0, hfl⟩ :=
    hi.thru_owner hx hmx hl hty hro hthru.noShare
  obtain ⟨rfl, rfl, ht', rfl, rfl, rfl⟩ := huniq _ _ _ _ _ _ hno
  subst t'
  obtain ⟨hoF, _, Eo, hEo, hlo, hcan, hds, _⟩ := hthru dep hdm
  have hargE : argE Γ dep.root = Eo := by unfold argE; rw [hEo]; rfl
  have hhs0 := hts dep hdm
  rw [hargE] at hhs0
  have hxo : x ≠ dep.root := fun e => by rw [e, hT0] at hxs; cases hxs
  have hst : ∀ w, w ≠ dep.root → ({ m with alloc := a' }.set dep.root ⟨true, some T'⟩).st w = m.st w :=
    fun w hw => by simp [upd_ne _ _ hw]
  have hT' : ({ m with alloc := a' }.set dep.root ⟨true, some T'⟩).st dep.root = some ⟨true, some T'⟩ := by
    simp
  have hw' : WFv (.vec t) (.node t c d (es.take n)) := by
    cases hw0 with
    | node hes => exact WFv.node fun e he => hes e (List.mem_of_mem_take he)
  have hsh' : SharesOK ({ m with alloc := a' }.set dep.root ⟨true, some T'⟩) (.vec t)
      (.node t c d (es.take n)) :=
    hsh0.node_sub (fun e he => List.mem_of_mem_take he) rfl
  have hhref := editB_hrefAt (H := Ex.held) hT' (hi.heap.nodup _ _ hT0) htop hfl hla hr hw' hhv hsh'
  have hes : ∀ e ∈ es.take n, e ∈ es ∨ ∀ i ∈ e.ids, FreshAddr m i := fun e he => Or.inl (List.mem_of_mem_take he)
  obtain ⟨hfree, hpfx⟩ := hi.editB_names hx hmx hl hthru hxs hT0 hst hT' hr hes
    (fun _ _ _ h => hw'.noView (by simpa [Ty.holdsView] using hhv) h)
    (fun _ _ _ h => hw0.noView (by simpa [Ty.holdsView] using hhv) h)
  have hown : MInv ({ m with alloc := a' }.set dep.root ⟨true, some T'⟩)
      (A2.kill ((Edit.trunc i).effAt dep.kind (decide (Eo.ty = Ex.ty)) Eo.rvec) false dep.root Γ) := by
    have hwT : WFv Eo.ty T := by
      obtain ⟨T1, h1, h2, _⟩ := hi.own_val hEo hlo hcan.ownSlot
      rw [hT0] at h1; cases h1; exact h2
    have hed := effAt_dropE (Edit.effAt_ne_realloc (op := .trunc i) (fun _ h => Edit.noConfusion h) dep.kind (decide (Eo.ty = Ex.ty)) Eo.rvec) (fun h => by have := hcan.ownSlot; rw [h] at this; cases this) hwT htop hfl hla
    generalize (Edit.trunc i).effAt dep.kind (decide (Eo.ty = Ex.ty)) Eo.rvec = e at hcan hds hed hhs0 ⊢
    exact MInv.edit_dropE hi hanch hEo hoF hcan hds hhs0 hT0 hT' hst (HeapOK.editTrunc hi.heap hT0 hf hr)
      (HT_selfFree (fun e he => List.mem_of_mem_take he) hr) (by simp) hhv hr hw' rfl hsh' hfree hes hed
  exact MInv.editB_rest hi.wf hi.noSelf hi.names hi.fresh hanch rfl hx hmx hl hty hthru hts hdm (by rw [hargE]; exact hown)
    (by rw [hst x hxo]; exact hxs) hhref hpfx

/-! ### An element set (`vec_set`) -/

/-- A part of a node whose `n`-th element is set to `v` is the node itself,
    a part of the node before, or a part of `v`. -/
theorem HP_sub_set {w v : Val} {t : Ty} {c d n : Nat} {es : List Val}
    (h : Sub w (.node t c d (es.set n v))) :
    w = .node t c d (es.set n v) ∨ Sub w (.node t c d es) ∨ Sub w v := by
  rcases h.cases' with h | ⟨e, hc, hs⟩
  · exact Or.inl h
  · cases hc with
    | elem he =>
      rcases List.mem_or_eq_of_mem_set he with h | h
      · exact Or.inr (Or.inl (Sub.child h hs))
      · subst h; exact Or.inr (Or.inr hs)

/-- An address of a list of distinct ones whose middle is replaced is the
    new middle's, or one of the old list's outside its middle. -/
theorem HS_mem_mid {A X X' B : List Nat} (h : (A ++ X ++ B).Nodup) {i : Nat}
    (hi : i ∈ A ++ X' ++ B) : i ∈ X' ∨ (i ∈ A ++ X ++ B ∧ i ∉ X) := by
  rw [List.nodup_append, List.nodup_append] at h
  obtain ⟨⟨_, _, hAX⟩, _, hAXB⟩ := h
  rcases List.mem_append.mp hi with hi | hiB
  · rcases List.mem_append.mp hi with hiA | hiX
    · exact Or.inr ⟨List.mem_append_left _ (List.mem_append_left _ hiA), fun hX => hAX i hiA i hX rfl⟩
    · exact Or.inl hiX
  · exact Or.inr ⟨List.mem_append_right _ hiB,
      fun hX => hAXB i (List.mem_append_right _ hX) i hiB rfl⟩

/-- AGORA-1179: the change leaves a tree that views none of itself where
    `T` viewed none of itself (`MInv.selfOwn`): every view of the new tree is
    one of `T`'s, so its buffer is owned in `m`, or one of the stored
    value's, whose buffer is none of `T`'s (#295). -/
theorem SelfFree.editSet {m : Mem} (_hh : HeapOK m) {o : Var} {T T' : Val} {t : Ty} {c d n : Nat}
    {es : List Val} (_hT : m.st o = some ⟨true, some T⟩) {v : Val} (_hnd : v.ids.Nodup)
    (_hal : ∀ i ∈ v.ids, m.alloc i = true ∧ i < m.nid)
    (hdis : ∀ o' U, OwnedAt m o' U → ∀ i ∈ v.ids, i ∉ U.ids) (hnp : ∀ i ∈ v.ids, ¬ PayAddr m i)
    (hvv : ∀ d0 o0 l0, Sub (.view d0 o0 l0) v → ∀ u c es, ¬ Sub (.node u c d0 es) T)
    (hsfv : SelfFree v)
    (hvT : ∀ d0 o0 l0, Sub (.view d0 o0 l0) T → (∃ o' U, OwnedAt m o' U ∧ d0 ∈ U.ids) ∨ PayAddr m d0)
    (hn : n < es.length) {a' : Nat → Bool} (_hf : Frees m.alloc es[n] a')
    (hr : Repl (.node t c d es) (.node t c d (es.set n v)) T T')
    (hsfT : SelfFree T) : SelfFree T' := by
  have hsT : Sub (.node t c d es) T := hr.sub
  intro d0 o0 l0 hv u c0 es0 hnode
  have hvT0 : Sub (.view d0 o0 l0) T ∨ Sub (.view d0 o0 l0) v := by
    rcases HP_view_repl hr hv with h | h
    · rcases HP_sub_set h with h | h | h
      · cases h
      · exact Or.inl (h.trans hsT)
      · exact Or.inr h
    · exact Or.inl h
  rcases hvT0 with hvT0 | hvv0
  rotate_left
  · -- a view of `v` (#295): its buffer is none of `T`'s and none of `v`'s
    have hnT0 := hvv _ _ _ hvv0
    rcases HP_node_repl hr hnode with h | ⟨es1, h⟩
    · rcases HP_sub_set h with h | h | h
      · injection h with _ _ hd0
        exact hnT0 t c es (by rw [hd0]; exact hsT)
      · exact hnT0 u c0 es0 (h.trans hsT)
      · exact hsfv d0 o0 l0 hvv0 u c0 es0 h
    · exact hnT0 u c0 es1 h
  have hsf := hsfT d0 o0 l0 hvT0
  rcases HP_node_repl hr hnode with h | ⟨es1, h⟩
  · rcases HP_sub_set h with h | h | h
    · injection h with _ _ hd0
      exact hsf t c es (by rw [hd0]; exact hsT)
    · exact hsf u c0 es0 (h.trans hsT)
    · rcases hvT d0 o0 l0 hvT0 with ⟨o', U', hU', hdU⟩ | hpa
      · exact hdis o' U' hU' d0 (h.ids d0 (by simp)) hdU
      · exact hnp d0 (h.ids d0 (by simp)) hpa
  · exact hsf u c0 es1 h

/-- An element of a node of an owned tree set to a value that no owner
    holds, the old element freed: addresses stay distinct, owned once, live
    and below `nid` (the new tree's are the old one's but the old element's,
    and `v`'s), and no owned tree views itself (what `T` views is owned in
    `m`, so it is none of `v`'s). -/
theorem HeapOK.editSet {m : Mem} (hh : HeapOK m) {o : Var} {T T' : Val} {t : Ty} {c d n : Nat}
    {es : List Val} (hT : m.st o = some ⟨true, some T⟩) {v : Val} (hnd : v.ids.Nodup)
    (hal : ∀ i ∈ v.ids, m.alloc i = true ∧ i < m.nid)
    (hdis : ∀ o' U, OwnedAt m o' U → ∀ i ∈ v.ids, i ∉ U.ids) (hnp : ∀ i ∈ v.ids, ¬ PayAddr m i)
    (_hvv : ∀ d0 o0 l0, Sub (.view d0 o0 l0) v → ∀ u c es, ¬ Sub (.node u c d0 es) T)
    (_hsfv : SelfFree v)
    (_hvT : ∀ d0 o0 l0, Sub (.view d0 o0 l0) T → (∃ o' U, OwnedAt m o' U ∧ d0 ∈ U.ids) ∨ PayAddr m d0)
    (hn : n < es.length) {a' : Nat → Bool} (hf : Frees m.alloc es[n] a')
    (hr : Repl (.node t c d es) (.node t c d (es.set n v)) T T') :
    HeapOK ({ m with alloc := a' }.set o ⟨true, some T'⟩) := by
  have hnT := hh.nodup o T hT
  have hvT' : ∀ i ∈ v.ids, i ∉ T.ids := hdis o T hT
  have hsT : Sub (.node t c d es) T := hr.sub
  have hfT : ∀ i ∈ es[n].ids, i ∈ T.ids := fun i hi => hsT.ids i (ids_get_sub hn hi)
  -- the old tree is `P ++ es[n].ids ++ Q`, the new one `P ++ v.ids ++ Q`
  obtain ⟨A, B, h1, h2⟩ := hr.ids_split
  obtain ⟨he, he'⟩ := idsL_set hn v
  have hTs : T.ids = (A ++ c :: d :: idsL (es.take n)) ++ es[n].ids ++
      (idsL (es.drop (n + 1)) ++ B) := by
    rw [h1, ids_node, he]; simp only [List.append_assoc, List.cons_append]
  have hT's : T'.ids = (A ++ c :: d :: idsL (es.take n)) ++ v.ids ++
      (idsL (es.drop (n + 1)) ++ B) := by
    rw [h2, ids_node, he']; simp only [List.append_assoc, List.cons_append]
  have hnT1 := hnT
  rw [hTs] at hnT1
  -- an address of the new tree is `v`'s, or the old tree's but not the old element's
  have hmem : ∀ i ∈ T'.ids, i ∈ v.ids ∨ (i ∈ T.ids ∧ i ∉ es[n].ids) := by
    intro i hi
    rw [hT's] at hi
    rcases HS_mem_mid hnT1 hi with h | ⟨h, h'⟩
    · exact Or.inl h
    · exact Or.inr ⟨by rw [hTs]; exact h, h'⟩
  -- the freed addresses are the old element's, which no other owner has
  have hA : ∀ i, i ∉ es[n].ids → a' i = m.alloc i := fun i h => hf.other h
  have hown : ∀ o1 U, OwnedAt ({ m with alloc := a' }.set o ⟨true, some T'⟩) o1 U →
      (o1 = o ∧ U = T') ∨ (o1 ≠ o ∧ OwnedAt m o1 U) := by
    intro o1 U hU
    rcases ownedAt_set.mp hU with ⟨h1, h2⟩ | h
    · cases h2; exact Or.inl ⟨h1, rfl⟩
    · exact Or.inr h
  have hblk : BlkOwn ({ m with alloc := a' }.set o ⟨true, some T'⟩) :=
    hh.blk.frame rfl (Nat.le_refl _)
      (fun i hi => hA i (fun h => hh.notPay hT (hfT i h) hi))
      (fun o1 U hU i hi hp => by
        rcases hown o1 U hU with ⟨_, rfl⟩ | ⟨_, h⟩
        · rcases hmem i hi with h | ⟨h, _⟩
          · exact hnp i h hp
          · exact hh.notPay hT h hp
        · exact hh.notPay h hi hp)
  refine ⟨fun o1 U hU => ?_, fun o1 o2 U1 U2 hne h1 h2 => ?_, fun o1 U hU i hi => ?_,
    hblk, hh.views⟩
  · -- nodup: the old element's addresses give way to `v`'s
    rcases hown o1 U hU with ⟨_, hUT⟩ | ⟨_, h⟩
    · rw [hUT, hT's]
      exact HP_nodup_mid hnT1 hnd fun i hi => Or.inr (by rw [← hTs]; exact hvT' i hi)
    · exact hh.nodup o1 U h
  · -- disj: the new tree's addresses are the old tree's, or `v`'s
    have key : ∀ o2 U, o2 ≠ o → OwnedAt m o2 U → ∀ i ∈ T'.ids, i ∉ U.ids := by
      intro o2 U ho2 hU i hi hiU
      rcases hmem i hi with hiv | ⟨hiT, _⟩
      · exact hdis o2 U hU i hiv hiU
      · exact hh.disj o o2 T U (Ne.symm ho2) hT hU i hiT hiU
    rcases hown o1 U1 h1 with ⟨ho1, hU1⟩ | ⟨ho1, h1'⟩ <;>
      rcases hown o2 U2 h2 with ⟨ho2, hU2⟩ | ⟨ho2, h2'⟩
    · exact absurd (ho1.trans ho2.symm) hne
    · rw [hU1]; exact key o2 U2 ho2 h2'
    · rw [hU2]; exact fun i hi hi' => key o1 U1 ho1 h1' i hi' hi
    · exact hh.disj o1 o2 U1 U2 hne h1' h2'
  · -- alloc: only the old element's addresses are freed, and it occurs only there
    show a' i = true ∧ i < m.nid
    rcases hown o1 U hU with ⟨_, hUT⟩ | ⟨ho1, h⟩
    · rw [hUT] at hi
      rcases hmem i hi with hiv | ⟨hiT, hin⟩
      · obtain ⟨ha, hlt⟩ := hal i hiv
        exact ⟨by rw [hA i (fun h' => hvT' i hiv (hfT i h'))]; exact ha, hlt⟩
      · obtain ⟨ha, hlt⟩ := hh.alloc o T hT i hiT
        exact ⟨by rw [hA i hin]; exact ha, hlt⟩
    · obtain ⟨ha, hlt⟩ := hh.alloc o1 U h i hi
      have hin : i ∉ es[n].ids := fun h' => hh.disj o o1 T U (Ne.symm ho1) hT h i (hfT i h') hi
      exact ⟨by rw [hA i hin]; exact ha, hlt⟩

/-- Freeing a value no owner holds (an element set out of range) keeps the
    heap's invariant: no owned address is freed. -/
theorem HeapOK.freeV {m : Mem} (hh : HeapOK m) {v : Val}
    (hdis : ∀ o U, OwnedAt m o U → ∀ i ∈ v.ids, i ∉ U.ids) (hnp : ∀ i ∈ v.ids, ¬ PayAddr m i)
    {a' : Nat → Bool} (hf : Frees m.alloc v a') : HeapOK { m with alloc := a' } where
  nodup o U hU := hh.nodup o U hU
  disj o1 o2 U1 U2 hne h1 h2 := hh.disj o1 o2 U1 U2 hne h1 h2
  alloc o U hU i hi := by
    obtain ⟨ha, hlt⟩ := hh.alloc o U hU i hi
    exact ⟨by show a' i = true; rw [hf.other (fun h => hdis o U hU i h hi)]; exact ha, hlt⟩
  blk := hh.blk.frame rfl (Nat.le_refl _) (fun i hi => hf.other (fun h => hnp i h hi))
    (fun o U hU i hi => hh.notPay hU hi)
  views := hh.views

/-- A slot set to what it holds. -/
theorem Mem.set_same {m : Mem} {x : Var} {s : Slot} (h : m.st x = some s) : m.set x s = m := by
  have hu : upd m.st x (some s) = m.st := by
    funext v
    by_cases hv : v = x
    · subst hv; simp [upd, h]
    · simp [upd, hv]
  show { m with st := upd m.st x (some s) } = m
  rw [hu]

/-- A change whose effect on every root is `.drop` (a truncation, or an
    element set but of a number: `hns'`, AGORA-2105), its node rewritten in place to one of the same cell and buffer,
    its elements the old ones or well-formed (`hwe`), in a store whose heap
    stays valid (`hheap`): as `MInv.editB_trunc`. -/
theorem MInv.editB_drops {m1 : Mem} {Γ1 : Ctx} {F : List Var} (hi : MInv m1 Γ1)
    (hanch : RootbAnch Γ1 F) {x : Var} {op : Edit} {Ex : Entry} {t : Ty} (hx : Γ1 x = some Ex)
    (hmx : Ex.mode = .bor) (hl : Ex.live = true) (hty : Ex.ty = .vec t) (hhv : t.holdsView = false)
    (hdrop : ∀ y, op ≠ .push y) (hns' : op.numSet Ex.ty = false) (hthru : ThruOK Γ1 F op Ex.ty Ex.path) (hts : ThruSpared Γ1 op Ex.ty Ex.path)
    {o : Var} {T T' : Val} {t' : Ty} {c d : Nat} {es es' : List Val} {a' : Nat → Bool}
    (hno : NodeOf m1 x o T t' c d es)
    (hheap : HeapOK ({ m1 with alloc := a' }.set o ⟨true, some T'⟩)) (hsfT' : SelfFree T → SelfFree T')
    (hwe : ∀ e ∈ es', e ∈ es ∨ WFv t' e) (hse : ∀ e ∈ es', e ∈ es ∨ SharesOK m1 t' e)
    (hr : Repl (.node t' c d es) (.node t' c d es') T T')
    (hfe : ∀ e ∈ es', e ∈ es ∨ ∀ i ∈ e.ids, FreshAddr m1 i) :
    MInv ({ m1 with alloc := a' }.set o ⟨true, some T'⟩)
      (A2.setE (killThru op Ex.ty Ex.path Γ1) x Ex) := by
  have hro : ∀ d ∈ memDeps Ex.path, ∃ Er, Γ1 d.root = some Er ∧ Er.mode.ownSlot = true :=
    fun d hd => by
      obtain ⟨_, _, Er, hEr, _, hcan, _⟩ := hthru d hd
      exact ⟨Er, hEr, hcan.ownSlot⟩
  obtain ⟨dep, hdm, T0, n0, c0, d0, es0, hxs, hT0, htop, hla, _, hw0, _, huniq, hsh0, hfl⟩ :=
    hi.thru_owner hx hmx hl hty hro hthru.noShare
  obtain ⟨rfl, rfl, ht', rfl, rfl, rfl⟩ := huniq _ _ _ _ _ _ hno
  subst t'
  obtain ⟨hoF, _, Eo, hEo, hlo, hcan, hds, _⟩ := hthru dep hdm
  have hargE : argE Γ1 dep.root = Eo := by unfold argE; rw [hEo]; rfl
  have hhs0 := hts dep hdm
  rw [hargE] at hhs0
  have hxo : x ≠ dep.root := fun e => by rw [e, hT0] at hxs; cases hxs
  have hst : ∀ w, w ≠ dep.root → ({ m1 with alloc := a' }.set dep.root ⟨true, some T'⟩).st w = m1.st w :=
    fun w hw => by simp [upd_ne _ _ hw]
  have hT' : ({ m1 with alloc := a' }.set dep.root ⟨true, some T'⟩).st dep.root = some ⟨true, some T'⟩ := by
    simp
  have hw' : WFv (.vec t) (.node t c d es') := by
    cases hw0 with
    | node hes => exact WFv.node fun e he => (hwe e he).elim (hes e) id
  have hsh' : SharesOK ({ m1 with alloc := a' }.set dep.root ⟨true, some T'⟩) (.vec t) (.node t c d es') :=
    hsh0.node_mem hse rfl
  have hhref := editB_hrefAt (H := Ex.held) hT' (hi.heap.nodup _ _ hT0) htop hfl hla hr hw' hhv hsh'
  obtain ⟨hfree, hpfx⟩ := hi.editB_names hx hmx hl hthru hxs hT0 hst hT' hr hfe
    (fun _ _ _ h => hw'.noView (by simpa [Ty.holdsView] using hhv) h)
    (fun _ _ _ h => hw0.noView (by simpa [Ty.holdsView] using hhv) h)
  have hown : MInv ({ m1 with alloc := a' }.set dep.root ⟨true, some T'⟩)
      (A2.kill (op.effAt dep.kind (decide (Eo.ty = Ex.ty)) Eo.rvec) false dep.root Γ1) := by
    have hwT : WFv Eo.ty T := by
      obtain ⟨T1, h1, h2, _⟩ := hi.own_val hEo hlo hcan.ownSlot
      rw [hT0] at h1; cases h1; exact h2
    have hed := effAt_dropE (Edit.effAt_ne_realloc hdrop dep.kind (decide (Eo.ty = Ex.ty)) Eo.rvec) (fun h => by have := hcan.ownSlot; rw [h] at this; cases this) hwT htop hfl hla
    generalize op.effAt dep.kind (decide (Eo.ty = Ex.ty)) Eo.rvec = e at hcan hds hed hhs0 ⊢
    exact MInv.edit_dropE hi hanch hEo hoF hcan hds hhs0 hT0 hT' hst hheap hsfT' (by simp) hhv hr hw' rfl hsh' hfree hfe hed
  exact MInv.editB_rest hi.wf hi.noSelf hi.names hi.fresh hanch hns' hx hmx hl hty hthru hts hdm (by rw [hargE]; exact hown)
    (by rw [hst x hxo]; exact hxs) hhref hpfx

/-- `editSet`: the node's `n`-th element is replaced by the value taken in,
    the old one freed. -/
theorem MInv.editB_set {m1 : Mem} {Γ1 : Ctx} {F : List Var} (hi : MInv m1 Γ1)
    (hanch : RootbAnch Γ1 F) {x y : Var} {i : Expr} {Ex : Entry} {t : Ty} (hx : Γ1 x = some Ex)
    (hmx : Ex.mode = .bor) (hl : Ex.live = true) (hty : Ex.ty = .vec t) (hhv : t.holdsView = false)
    (hthru : ThruOK Γ1 F (.set i y) Ex.ty Ex.path) (hts : ThruSpared Γ1 (.set i y) Ex.ty Ex.path)
    {v : Val} {D : List Dep} (hp : Pushed m1 Γ1 t v D)
    {o : Var} {T T' : Val} {t' : Ty} {c d n : Nat} {es : List Val} {a' : Nat → Bool}
    (hn : n < es.length) (hno : NodeOf m1 x o T t' c d es) (hf : Frees m1.alloc es[n] a')
    (hr : Repl (.node t' c d es) (.node t' c d (es.set n v)) T T') :
    MInv ({ m1 with alloc := a' }.set o ⟨true, some T'⟩)
      (A2.setE (killThru (.set i y) Ex.ty Ex.path Γ1) x Ex) := by
  have hro : ∀ d ∈ memDeps Ex.path, ∃ Er, Γ1 d.root = some Er ∧ Er.mode.ownSlot = true :=
    fun d hd => by
      obtain ⟨_, _, Er, hEr, _, hcan, _⟩ := hthru d hd
      exact ⟨Er, hEr, hcan.ownSlot⟩
  obtain ⟨dep, hdm, T0, n0, c0, d0, es0, hxs, hT0, htop, hla, _, hw0, _, huniq, hsh0, hfl⟩ :=
    hi.thru_owner hx hmx hl hty hro hthru.noShare
  obtain ⟨rfl, rfl, ht', rfl, rfl, rfl⟩ := huniq _ _ _ _ _ _ hno
  subst t'
  by_cases hnum : (Edit.set i y).numSet Ex.ty = true
  · -- (AGORA-2105) a number over a number: the store is as it was, up to it
    have hti : t = .int := by have := Edit.numSet_ty hnum; rw [hty] at this; cases this; rfl
    subst hti
    obtain ⟨a, ha⟩ : ∃ a, es[n] = .int a := by
      cases hw0 with
      | node hes => have := hes es[n] (List.getElem_mem hn); cases h : es[n] <;> rw [h] at this <;> cases this; exact ⟨_, rfl⟩
    obtain ⟨b, rfl⟩ : ∃ b, v = .int b := by
      have := hp.wf; cases v <;> cases this; exact ⟨_, rfl⟩
    have hal : a' = m1.alloc := funext fun i => hf.other (by simp [ha])
    have hsm : MemSim m1 ({ m1 with alloc := a' }.set dep.root ⟨true, some T'⟩) := by
      refine ⟨hal, rfl, rfl, rfl, fun w => ?_⟩
      by_cases hw : w = dep.root
      · subst hw
        exact .inr (.inr ⟨true, T, T', hT0, by simp, (numEq_set hn ha).repl hr⟩)
      · have h1 : ({ m1 with alloc := a' }.set dep.root ⟨true, some T'⟩).st w = m1.st w := by simp [upd_ne _ _ hw]
        rw [h1]
        cases h2 : m1.st w with
        | none => exact .inl ⟨rfl, rfl⟩
        | some sl =>
          obtain ⟨o', v'⟩ := sl
          cases v' with
          | none => exact .inr (.inl ⟨o', rfl, rfl⟩)
          | some v' => exact .inr (.inr ⟨o', v', v', rfl, rfl, .refl _⟩)
    rw [killThru_numSet hnum, setE_same hx]
    exact hi.sim hsm
  have hnum : (Edit.set i y).numSet Ex.ty = false := by simpa using hnum
  obtain ⟨_, _, Eo, hEo, hlo, hcan, _⟩ := hthru dep hdm
  have hvv : ∀ d0 o0 l0, ¬ Sub (.view d0 o0 l0) v := fun d0 o0 l0 hs => by
    obtain ⟨s, hin⟩ := hp.wf.sub_view hs
    have := hin.holdsView; rw [hhv] at this; cases this
  have hvT : ∀ d0 o0 l0, Sub (.view d0 o0 l0) T →
          (∃ o' U, OwnedAt m1 o' U ∧ d0 ∈ U.ids) ∨ PayAddr m1 d0 := by
    intro d0 o0 l0 hs
    obtain ⟨T1, h1, hwT, hvsT⟩ := hi.own_val hEo hlo hcan.ownSlot
    rw [hT0] at h1; cases h1
    obtain ⟨s, hin⟩ := hwT.sub_view hs
    obtain ⟨_, _, _, hv1, hvo⟩ := hvsT s _ hin
    cases hv1
    exact hvo.elim (fun ⟨_, _, ha⟩ => ha.owned hi.heap) (fun hsv => .inr hsv.payAddr)
  exact MInv.editB_drops hi hanch hx hmx hl hty hhv (fun _ h => Edit.noConfusion h) hnum hthru hts hno
    (HeapOK.editSet hi.heap hT0 hp.nd hp.al hp.dis hp.np (fun _ _ _ h => absurd h (hvv _ _ _)) hp.sf hvT hn
      hf hr)
    (SelfFree.editSet hi.heap hT0 hp.nd hp.al hp.dis hp.np (fun _ _ _ h => absurd h (hvv _ _ _)) hp.sf hvT hn
      hf hr)
    (fun e he => (List.mem_or_eq_of_mem_set he).elim Or.inl fun h => Or.inr (h ▸ hp.wf))
    (fun e he => (List.mem_or_eq_of_mem_set he).elim Or.inl fun h => Or.inr (h ▸ hp.sh)) hr
    (fun e he => (List.mem_or_eq_of_mem_set he).elim Or.inl fun h => Or.inr fun i hi' =>
      ⟨fun r U hU hiU => hp.dis r U hU i (h ▸ hi') hiU, hp.np i (h ▸ hi')⟩)

/-- `editSetOOB`: out of range nothing is stored, and the value taken in,
    which no owner holds, is freed; the node is as it was. -/
theorem MInv.editB_setOOB {m1 : Mem} {Γ1 : Ctx} {F : List Var} (hi : MInv m1 Γ1)
    (hanch : RootbAnch Γ1 F) {x y : Var} {i : Expr} {Ex : Entry} {t : Ty} (hx : Γ1 x = some Ex)
    (hmx : Ex.mode = .bor) (hl : Ex.live = true) (hty : Ex.ty = .vec t) (hhv : t.holdsView = false)
    (hthru : ThruOK Γ1 F (.set i y) Ex.ty Ex.path) (hts : ThruSpared Γ1 (.set i y) Ex.ty Ex.path)
    {v : Val} {D : List Dep} (hp : Pushed m1 Γ1 t v D)
    {o : Var} {T : Val} {t' : Ty} {c d : Nat} {es : List Val} {a' : Nat → Bool}
    (hno : NodeOf m1 x o T t' c d es) (hf : Frees m1.alloc v a') :
    MInv { m1 with alloc := a' } (A2.setE (killThru (.set i y) Ex.ty Ex.path Γ1) x Ex) := by
  by_cases hnum : (Edit.set i y).numSet Ex.ty = true
  · have hti : t = .int := by have := Edit.numSet_ty hnum; rw [hty] at this; cases this; rfl
    subst hti
    obtain ⟨b, rfl⟩ : ∃ b, v = .int b := by
      have := hp.wf; cases v <;> cases this; exact ⟨_, rfl⟩
    have hal : a' = m1.alloc := funext fun i => hf.other (by simp)
    rw [killThru_numSet hnum, setE_same hx, hal]
    exact hi
  have hnum : (Edit.set i y).numSet Ex.ty = false := by simpa using hnum
  have heq : ({ m1 with alloc := a' } : Mem).set o ⟨true, some T⟩ = { m1 with alloc := a' } :=
    Mem.set_same (m := { m1 with alloc := a' }) hno.2.2.1
  have hh : HeapOK (({ m1 with alloc := a' } : Mem).set o ⟨true, some T⟩) := by
    rw [heq]; exact HeapOK.freeV hi.heap hp.dis hp.np hf
  rw [← heq]
  exact MInv.editB_drops hi hanch hx hmx hl hty hhv (fun _ h => Edit.noConfusion h) hnum hthru hts hno hh id
    (fun e he => Or.inl he) (fun e he => Or.inl he) (Repl.self hno.sub) (fun e he => Or.inl he)

end A2
