module

public import B.StdRc

@[expose] public section

/-!
# B9 with the collector's buffer (AGORA-1080)

`B/StdRc.lean` proves `std/rc.nu`'s `Rc` and `Weak` for a block that is not
in the cycle collector's buffer. This file adds the buffer
(`stdlib/runtime_core.c`, docs/MEMORY.md §7.7). A block whose payload can
form a cycle is filed there when a drop leaves its strong count above zero.
The buffer then names the block, and so the block may not be freed under
it:

* the last strong drop of a buffered block (`nurl__rc_finish`) takes it
  off the buffer and releases it as `rcDrop` does. During a collection,
  though, the buffer is the collector's: the block stays in it (`FREED`),
  the strong handles' share of `weak` goes, and nothing is freed there
  (`rcDropKeep`);
* `Weak_drop` frees the block at the last `Weak` only when the buffer does
  not name it (`nurl_cc_buffered`);
* the collector takes each entry off its buffer (`MarkRoots`,
  `CollectRoots`) and frees one whose counts are both zero then
  (`nurl__cc_free_block`).

`SRcInvB` is B9's invariant (`B.SRcInv`) with the buffer: an entry at most
once, and every block the buffer names allocated, with its counts the
handles' (`srcInvB_nil`: with no entry it is `SRcInv`). Every operation
keeps it: `rcDropC_ok` (and the filing: a drop that leaves the count above
zero files a block `file` says to), `rcWeakDropC_ok`, `ccUnbuffer_ok`, and
the operations that leave the buffer alone (`rcGetB_ok`, `rcTakeB_ok`,
`rcRestoreB_ok`, `rcUpgradeB_ok`). A block is freed exactly when no strong
handle, no `Weak` and no buffer entry is left. So the collector never reads
a freed block through its buffer, and no block outlives its last holder.

What `file` is (`mem_cyclic`, the block not `DEAD`), and that a block the
compiler does not take to be cyclic is never buffered, are
`B/CycleRoots.lean`'s model and the compiler's (`__cc_cyclic` asks for an
edge, so a cyclic payload is also a nested one, which `Rc_drop` releases
through `nurl_rc_drop_value`). The walks of a collection are
`B/Cycle.lean`'s and `B/CycleRelease.lean`'s.
-/

namespace B

open A1 (upd)

variable {V : Type}

/-- Only block `p` changed: the next id and the sizes are the same, and so
    is every other block's liveness and cells. -/
def Frame (h h' : Heap (SCell V)) (p : Nat) : Prop :=
  h'.nid = h.nid ∧ h'.size = h.size ∧ ∀ b, b ≠ p → h'.live b = h.live b ∧ h'.cell b = h.cell b

theorem Frame.refl (h : Heap (SCell V)) (p : Nat) : Frame h h p := ⟨rfl, rfl, fun _ _ => ⟨rfl, rfl⟩⟩

theorem Frame.trans {h h1 h2 : Heap (SCell V)} {p : Nat} (f1 : Frame h h1 p) (f2 : Frame h1 h2 p) :
    Frame h h2 p :=
  ⟨f2.1.trans f1.1, f2.2.1.trans f1.2.1, fun b hb =>
    ⟨(f2.2.2 b hb).1.trans (f1.2.2 b hb).1, (f2.2.2 b hb).2.trans (f1.2.2 b hb).2⟩⟩

theorem store_frame {h h' : Heap (SCell V)} {p i : Nat} {c : SCell V} (hs : h.store p i c = some h') :
    Frame h h' p := by
  unfold Heap.store at hs
  split at hs
  · cases hs; exact ⟨rfl, rfl, fun b hb => ⟨rfl, by simp [upd, hb]⟩⟩
  · cases hs

theorem free_frame {h h' : Heap (SCell V)} {p : Nat} (hf : h.free p = some h') : Frame h h' p := by
  unfold Heap.free at hf
  split at hf
  · cases hf; exact ⟨rfl, rfl, fun b hb => ⟨by simp [upd, hb], rfl⟩⟩
  · cases hf

theorem cell_frame (h : Heap (SCell V)) (p : Nat) (f : Nat → Option (SCell V)) :
    Frame h { h with cell := upd h.cell p f } p :=
  ⟨rfl, rfl, fun b hb => ⟨rfl, by simp [upd, hb]⟩⟩

theorem rcDrop_frame {h h' : Heap (SCell V)} {p : Nat} {dv : Option V} (hr : rcDrop h p = some (h', dv)) :
    Frame h h' p := by
  unfold rcDrop at hr
  split at hr
  · rename_i c w t x _ _ _ _
    split at hr
    · cases hr
    · rename_i h1 hs1
      have f1 := store_frame hs1
      dsimp only at hr
      split at hr
      · have f2 : Frame h (if t = 0 then ({ h1 with cell := upd h1.cell p (upd (h1.cell p) 3 (some .hole)) } : Heap (SCell V)) else h1) p := by
          split
          · exact f1.trans (cell_frame _ _ _)
          · exact f1
        split at hr
        · obtain ⟨h3, e3, e⟩ := Option.map_eq_some_iff.mp hr
          cases e; exact f2.trans (free_frame e3)
        · obtain ⟨h3, e3, e⟩ := Option.map_eq_some_iff.mp hr
          cases e; exact f2.trans (store_frame e3)
      · cases hr; exact f1
  · cases hr

theorem rcWeakDrop_frame {h h' : Heap (SCell V)} {p : Nat} {fr : Bool} (hr : rcWeakDrop h p = some (h', fr)) :
    Frame h h' p := by
  unfold rcWeakDrop at hr
  split at hr
  · split at hr
    · cases hr
    · rename_i h1 hs1
      split at hr
      · obtain ⟨h3, e3, e⟩ := Option.map_eq_some_iff.mp hr
        cases e; exact (store_frame hs1).trans (free_frame e3)
      · cases hr; exact store_frame hs1
  · cases hr

theorem rcTake_frame {h h' : Heap (SCell V)} {p : Nat} {v : V} (hr : rcTake h p = some (.ok (h', v))) :
    Frame h h' p := by
  unfold rcTake at hr
  split at hr
  · split at hr
    · cases hr
    · split at hr
      · split at hr
        · cases hr
        · rename_i h1 hs1
          obtain ⟨h3, e3, e⟩ := Option.map_eq_some_iff.mp hr
          cases e; exact (store_frame hs1).trans (store_frame e3)
      · cases hr
  · cases hr

theorem rcRestore_frame {h h' : Heap (SCell V)} {p : Nat} {x : V} (hr : rcRestore h p x = some (.ok h')) :
    Frame h h' p := by
  unfold rcRestore at hr
  split at hr
  · split at hr
    · cases hr
    · split at hr
      · cases hr
      · rename_i h1 hs1
        obtain ⟨h3, e3, e⟩ := Option.map_eq_some_iff.mp hr
        cases e; exact (store_frame hs1).trans (store_frame e3)
  · cases hr

theorem rcUpgrade_frame {h h' : Heap (SCell V)} {p : Nat} {ok : Bool} (hr : rcUpgrade h p = some (h', ok)) :
    Frame h h' p := by
  unfold rcUpgrade at hr
  split at hr
  · split at hr
    · cases hr; exact Frame.refl _ _
    · obtain ⟨h3, e3, e⟩ := Option.map_eq_some_iff.mp hr
      cases e; exact store_frame e3
  · cases hr

/-! ### The invariant with the buffer -/

/-- What the invariant asks of a block the collector's buffer names: it is
    live, has its four cells, and its counts are the handles'. -/
def BufBlock (h : Heap (SCell V)) (hs ws : List Nat) (b : Nat) : Prop :=
  h.live b = true ∧ h.size b = 4 ∧ h.cell b 0 = some (.n (hs.count b)) ∧
    h.cell b 1 = some (.n (ws.count b + (if b ∈ hs then 1 else 0)))

/-- B9's invariant with the collector's buffer `bs`. A block is buffered at
    most once (the `BUFFERED` bit), and every block the buffer names is
    allocated with its counts the handles', zero when only the buffer names
    it: a block whose last strong handle went during a collection
    (`FREED`), which the collector frees. -/
def SRcInvB (h : Heap (SCell V)) (hs ws bs : List Nat) : Prop :=
  SRcInv h hs ws ∧ bs.Nodup ∧ ∀ b, b ∈ bs → BufBlock h hs ws b

/-- With an empty buffer it is B9's invariant. -/
theorem srcInvB_nil {h : Heap (SCell V)} {hs ws : List Nat} : SRcInvB h hs ws [] ↔ SRcInv h hs ws :=
  ⟨fun h => h.1, fun h => ⟨h, List.nodup_nil, fun _ hb => by cases hb⟩⟩

/-- A block that a handle names meets the buffer's clause. -/
theorem bufBlock_of_inv {h : Heap (SCell V)} {hs ws : List Nat} {b : Nat} (hi : SRcInv h hs ws)
    (hb : b ∈ hs ∨ b ∈ ws) : BufBlock h hs ws b :=
  let ⟨g1, g2, g3, g4, _⟩ := hi b hb; ⟨g1, g2, g3, g4⟩

/-- An operation on block `p` keeps the clause of every other buffered
    block whose handles are the same. -/
theorem bufBlock_other {h h' : Heap (SCell V)} {hs ws hs' ws' : List Nat} {p b : Nat}
    (f : Frame h h' p) (hbp : b ≠ p) (hhs : hs'.count b = hs.count b) (hws : ws'.count b = ws.count b)
    (hb : BufBlock h hs ws b) : BufBlock h' hs' ws' b := by
  obtain ⟨g1, g2, g3, g4⟩ := hb
  obtain ⟨fl, fc⟩ := f.2.2 b hbp
  have e1 : b ∈ hs' ↔ b ∈ hs := by rw [← List.count_pos_iff, ← List.count_pos_iff, hhs]
  refine ⟨by rw [fl]; exact g1, by rw [f.2.1]; exact g2, by rw [fc, g3, hhs], by rw [fc, g4, hws]; simp only [e1]⟩

/-- The buffer's clauses after an operation on `p` that keeps B9's
    invariant: a block a handle names has them from the invariant, any
    other from the frame. -/
theorem bufBlocks_after {h h' : Heap (SCell V)} {hs ws hs' ws' bs bs' : List Nat} {p : Nat}
    (hi : SRcInvB h hs ws bs) (hi' : SRcInv h' hs' ws') (f : Frame h h' p)
    (hhs : ∀ b, b ≠ p → hs'.count b = hs.count b) (hws : ∀ b, b ≠ p → ws'.count b = ws.count b)
    (hsub : ∀ b, b ∈ bs' → b ∈ bs ∨ b = p) (hp : p ∈ bs' → p ∈ hs' ∨ p ∈ ws') :
    ∀ b, b ∈ bs' → BufBlock h' hs' ws' b := by
  intro b hb
  by_cases hn : b ∈ hs' ∨ b ∈ ws'
  · exact bufBlock_of_inv hi' hn
  · have hbp : b ≠ p := by rintro rfl; exact hn (hp hb)
    rcases hsub b hb with hb' | e
    · exact bufBlock_other f hbp (hhs b hbp) (hws b hbp) (hi.2.2 b hb')
    · exact absurd e hbp

theorem frame_wf {h h' : Heap (SCell V)} {p : Nat} (hw : h.WF) (f : Frame h h' p)
    (hp : h'.live p = h.live p ∨ h'.live p = false) : h'.WF := by
  intro b hb
  rw [f.1] at hb
  by_cases hbp : b = p
  · subst hbp; rcases hp with e | e
    · rw [e]; exact hw b hb
    · exact e
  · rw [(f.2.2 b hbp).1]; exact hw b hb

/-! ### Read, take, restore and upgrade: the buffer is untouched -/

theorem rcGetB_ok {h : Heap (SCell V)} {hs ws bs : List Nat} {p : Nat} (hi : SRcInvB h hs ws bs) (hp : p ∈ hs) :
    (taken h p → rcGet h p = some .panic) ∧
      (¬ taken h p → ∃ v, rcGet h p = some (.ok v) ∧ h.cell p 3 = some (.val v)) :=
  rcGet_ok hi.1 hp

theorem rcTakeB_ok {h : Heap (SCell V)} {hs ws bs : List Nat} {p : Nat} (hw : h.WF) (hi : SRcInvB h hs ws bs)
    (hp : p ∈ hs) :
    (taken h p → rcTake h p = some .panic) ∧
    (¬ taken h p → ∃ h' v, rcTake h p = some (.ok (h', v)) ∧ h.cell p 3 = some (.val v) ∧
      SRcInvB h' hs ws bs ∧ h'.WF ∧ taken h' p) := by
  obtain ⟨a1, a2⟩ := rcTake_ok hw hi.1 hp
  refine ⟨a1, fun ht => ?_⟩
  obtain ⟨h', v, e, hv, hi', hw', ht'⟩ := a2 ht
  exact ⟨h', v, e, hv, ⟨hi', hi.2.1, bufBlocks_after hi hi' (rcTake_frame e) (fun _ _ => rfl) (fun _ _ => rfl)
    (fun b hb => .inl hb) (fun _ => .inl hp)⟩, hw', ht'⟩

theorem rcRestoreB_ok {h : Heap (SCell V)} {hs ws bs : List Nat} {p : Nat} (x : V) (hw : h.WF)
    (hi : SRcInvB h hs ws bs) (hp : p ∈ hs) :
    (¬ taken h p → rcRestore h p x = some .panic) ∧
    (taken h p → ∃ h', rcRestore h p x = some (.ok h') ∧ SRcInvB h' hs ws bs ∧ h'.WF ∧ ¬ taken h' p ∧
      h'.cell p 3 = some (.val x)) := by
  obtain ⟨a1, a2⟩ := rcRestore_ok x hw hi.1 hp
  refine ⟨a1, fun ht => ?_⟩
  obtain ⟨h', e, hi', hw', ht', hv⟩ := a2 ht
  exact ⟨h', e, ⟨hi', hi.2.1, bufBlocks_after hi hi' (rcRestore_frame e) (fun _ _ => rfl) (fun _ _ => rfl)
    (fun b hb => .inl hb) (fun _ => .inl hp)⟩, hw', ht', hv⟩

/-- An upgrade succeeds exactly while a strong handle is left: never on a
    block whose last strong handle went while it was buffered. -/
theorem rcUpgradeB_ok {h : Heap (SCell V)} {hs ws bs : List Nat} {p : Nat} (hw : h.WF) (hi : SRcInvB h hs ws bs)
    (hp : p ∈ ws) :
    ∃ h' ok, rcUpgrade h p = some (h', ok) ∧ (ok = true ↔ p ∈ hs) ∧
      SRcInvB h' (if ok then p :: hs else hs) ws bs ∧ h'.WF := by
  obtain ⟨h', ok, e, hok, hi', hw'⟩ := rcUpgrade_ok hw hi.1 hp
  refine ⟨h', ok, e, hok, ⟨hi', hi.2.1, bufBlocks_after hi hi' (rcUpgrade_frame e) (fun b hb => ?_)
    (fun _ _ => rfl) (fun b hb => .inl hb) (fun _ => .inr hp)⟩, hw'⟩
  cases ok
  · rfl
  · exact List.count_cons_of_ne (Ne.symm hb)

/-! ### The drops and the collector's take -/

/-- The last strong handle of a block the buffer names while a collection
    runs (`nurl__rc_finish`'s `FREED` path): the value is dropped when it is
    there, the strong handles' share of `weak` goes, and the block is left
    to the collector, never freed here. -/
def rcDropKeep (h : Heap (SCell V)) (p : Nat) : Option (Heap (SCell V) × Option V) :=
  match h.load p 0, h.load p 1, h.load p 2, h.load p 3 with
  | some (.n c), some (.n w), some (.n t), some x =>
    match h.store p 0 (.n (c - 1)) with
    | none => none
    | some h1 =>
      let dv : Option V := if t = 0 then (match x with | .val v => some v | _ => none) else none
      let h2 : Heap (SCell V) := if t = 0 then { h1 with cell := upd h1.cell p (upd (h1.cell p) 3 (some .hole)) } else h1
      (h2.store p 1 (.n (w - 1))).map fun h3 => (h3, dv)
  | _, _, _, _ => none

/-- `Rc_drop` with the collector's buffer `bs`. `coll`: a collection is
    running. `file`: the drop's filing test (`mem_cyclic`, and the block
    not `DEAD`). A drop that leaves the count above zero files the block
    unless it is buffered already (purple). The last drop of a buffered
    block takes it off the buffer and releases it as `rcDrop` does, except
    during a collection, when the collector keeps it (`rcDropKeep`). -/
def rcDropC (h : Heap (SCell V)) (bs : List Nat) (coll file : Bool) (p : Nat) :
    Option (Heap (SCell V) × List Nat × Option V) :=
  match h.load p 0 with
  | some (.n c) =>
    if c - 1 = 0 then
      if p ∈ bs ∧ coll = true then (rcDropKeep h p).map fun r => (r.1, bs, r.2)
      else (rcDrop h p).map fun r => (r.1, bs.erase p, r.2)
    else (rcDrop h p).map fun r => (r.1, if file = true ∧ p ∉ bs then p :: bs else bs, r.2)
  | _ => none

theorem rcDropKeep_ok {h : Heap (SCell V)} {hs ws : List Nat} {p : Nat} (hw : h.WF) (hi : SRcInv h hs ws)
    (hp : p ∈ hs) (hlast : hs.count p = 1) :
    ∃ h' dv, rcDropKeep h p = some (h', dv) ∧ SRcInv h' (hs.erase p) ws ∧ h'.WF ∧ Frame h h' p ∧
      h'.live p = true ∧ h'.size p = 4 ∧ h'.cell p 0 = some (.n 0) ∧
      h'.cell p 1 = some (.n (ws.count p)) ∧
      (dv.isSome ↔ ¬ taken h p) ∧ (∀ v, dv = some v → h.cell p 3 = some (.val v)) := by
  obtain ⟨hl, hsz, hc0, hc1, hv⟩ := hi p (Or.inl hp)
  have hc1' : h.cell p 1 = some (.n (ws.count p + 1)) := by rw [hc1]; simp [hp]
  have hs0 := sstore (c := SCell.n (hs.count p - 1)) hl hsz (by omega : 0 < 4)
  have hpe : p ∉ hs.erase p := by
    intro hm; have := List.count_pos_iff.mpr hm; rw [List.count_erase_self] at this; omega
  let h1 : Heap (SCell V) := { h with cell := upd h.cell p (upd (h.cell p) 0 (some (.n (hs.count p - 1)))) }
  obtain ⟨g2, dv, f2, g2l, g2s, g2p0, g2p1, hdv1, hdv2, hk⟩ : ∃ (g2 : Heap (SCell V)) (dv : Option V),
      Frame h g2 p ∧ g2.live = h.live ∧ g2.size = h.size ∧ g2.cell p 0 = some (.n 0) ∧
      g2.cell p 1 = some (.n (ws.count p + 1)) ∧
      (dv.isSome ↔ ¬ taken h p) ∧ (∀ v, dv = some v → h.cell p 3 = some (.val v)) ∧
      rcDropKeep h p = (g2.store p 1 (.n (ws.count p))).map (fun g3 => (g3, dv)) := by
    rcases hv hp with ⟨h2, v, h3⟩ | ⟨h2, h3⟩
    · refine ⟨{ h1 with cell := upd h1.cell p (upd (h1.cell p) 3 (some .hole)) }, some v,
        (cell_frame h p _).trans (cell_frame _ p _), rfl, rfl, ?_, ?_, ?_,
        fun w e => by injection e with e; subst e; exact h3, ?_⟩
      · show (upd h1.cell p _) p 0 = _; simp [h1, upd, hlast]
      · show (upd h1.cell p _) p 1 = _; simp [h1, upd, hc1']
      · unfold taken; rw [h2]; simp
      · simp only [rcDropKeep, sload hl hsz (by omega) hc0, sload hl hsz (by omega) hc1', sload hl hsz (by omega) h2,
          sload hl hsz (by omega) h3, hs0, ↓reduceIte]
        simp only [Nat.add_sub_cancel]
        rfl
    · refine ⟨h1, none, cell_frame h p _, rfl, rfl, ?_, ?_, ?_, fun w e => (by cases e), ?_⟩
      · show (upd h.cell p _) p 0 = _; simp [upd, hlast]
      · show (upd h.cell p _) p 1 = _; simp [upd, hc1']
      · unfold taken; rw [h2]; simp
      · simp only [rcDropKeep, sload hl hsz (by omega) hc0, sload hl hsz (by omega) hc1', sload hl hsz (by omega) h2,
          sload hl hsz (by omega) h3, hs0]
        simp only [Nat.add_sub_cancel]
        rfl
  have hlv2 : g2.live p = true := by rw [g2l]; exact hl
  have hsz2 : g2.size p = 4 := by rw [g2s]; exact hsz
  have hs1 := sstore (h := g2) (c := SCell.n (ws.count p)) hlv2 hsz2 (by omega : 1 < 4)
  let g3 : Heap (SCell V) := { g2 with cell := upd g2.cell p (upd (g2.cell p) 1 (some (.n (ws.count p)))) }
  have f3 : Frame h g3 p := f2.trans (cell_frame g2 p _)
  have g3p0 : g3.cell p 0 = some (.n 0) := by show (upd g2.cell p _) p 0 = _; simp [upd, g2p0]
  have g3p1 : g3.cell p 1 = some (.n (ws.count p)) := by show (upd g2.cell p _) p 1 = _; simp [upd]
  refine ⟨g3, dv, by rw [hk, hs1]; rfl, fun b hb => ?_, frame_wf hw f3 (.inl (by show g2.live p = _; rw [g2l])),
    f3, hlv2, hsz2, g3p0, g3p1, hdv1, hdv2⟩
  by_cases hbp : b = p
  · subst hbp
    refine ⟨hlv2, hsz2, by rw [g3p0, List.count_erase_self, hlast], by rw [g3p1]; simp [hpe],
      fun hm => absurd hm hpe⟩
  · exact srcInv_other hi (fun b hb => (f3.2.2 b hb).1) (fun b _ => by rw [f3.2.1])
      (fun b hb => (f3.2.2 b hb).2) (fun b hb => List.count_erase_of_ne hb) (fun _ _ => rfl) b hbp hb

/-- `Rc_drop` through a held strong handle, the buffer beside it. The
    drop succeeds; the value is dropped exactly when it was the last strong
    handle and the value was not checked out. The block is freed exactly
    when that was the last handle of either kind and the collector does not
    keep it (buffered while a collection runs): every block the buffer
    names stays allocated. A drop that leaves the count above zero files the
    block when `file` says so; the last drop takes it off the buffer, but
    during a collection. -/
theorem rcDropC_ok {h : Heap (SCell V)} {hs ws bs : List Nat} {p : Nat} (hw : h.WF) (hi : SRcInvB h hs ws bs)
    (hp : p ∈ hs) (coll file : Bool) :
    ∃ h' bs' dv, rcDropC h bs coll file p = some (h', bs', dv) ∧ SRcInvB h' (hs.erase p) ws bs' ∧ h'.WF ∧
      (dv.isSome ↔ hs.count p = 1 ∧ ¬ taken h p) ∧ (∀ v, dv = some v → h.cell p 3 = some (.val v)) ∧
      (h'.live p = false ↔ hs.count p = 1 ∧ ws.count p = 0 ∧ ¬ (p ∈ bs ∧ coll = true)) ∧
      (∀ b, b ∈ bs → b ≠ p → b ∈ bs') ∧ (∀ b, b ∈ bs' → b ∈ bs ∨ b = p) ∧
      (1 < hs.count p → file = true → p ∈ bs') ∧
      (hs.count p = 1 → (p ∈ bs' ↔ p ∈ bs ∧ coll = true)) := by
  obtain ⟨hl, hsz, hc0, _, _⟩ := hi.1 p (Or.inl hp)
  have hpos : 0 < hs.count p := List.count_pos_iff.mpr hp
  have hload : h.load p 0 = some (.n (hs.count p)) := sload hl hsz (by omega) hc0
  have herase : ∀ b, b ≠ p → (hs.erase p).count b = hs.count b := fun b hb => List.count_erase_of_ne hb
  obtain ⟨h', dv, e, hi', hw', hdv1, hdv2, hlive⟩ := rcDrop_ok hw hi.1 hp
  have f := rcDrop_frame e
  by_cases hlast : hs.count p = 1
  · have hz : hs.count p - 1 = 0 := by omega
    have hpe : p ∉ hs.erase p := by
      intro hm; have := List.count_pos_iff.mpr hm; rw [List.count_erase_self] at this; omega
    by_cases hk : p ∈ bs ∧ coll = true
    · obtain ⟨k, dk, ek, hik, hwk, fk, hlk, hsk, hk0, hk1, hdk1, hdk2⟩ := rcDropKeep_ok hw hi.1 hp hlast
      -- `p` stays buffered, with its `Weak`s only, or with no handle at all
      have hbk : ∀ b, b ∈ bs → BufBlock k (hs.erase p) ws b := by
        intro b hb
        by_cases hbp : b = p
        · subst hbp
          exact ⟨hlk, hsk, by rw [hk0, List.count_erase_self, hlast], by rw [hk1]; simp [hpe]⟩
        · exact bufBlock_other fk hbp (herase b hbp) rfl (hi.2.2 b hb)
      refine ⟨k, bs, dk, ?_, ⟨hik, hi.2.1, hbk⟩, hwk, by simp [hlast, hdk1], hdk2, by simp [hlk, hk],
        fun b hb _ => hb, fun b hb => .inl hb, fun h1 => absurd hlast (by omega), fun _ => by simp [hk]⟩
      simp only [rcDropC, hload, hz, ↓reduceIte, hk, and_self, ek, Option.map_some]
    · refine ⟨h', bs.erase p, dv, ?_, ⟨hi', hi.2.1.erase p, bufBlocks_after hi hi' f herase (fun _ _ => rfl)
        (fun b hb => .inl (List.mem_of_mem_erase hb)) (fun hm => absurd hm (hi.2.1.not_mem_erase))⟩, hw',
        hdv1, hdv2, by rw [hlive]; simp [hk], fun b hb hbp => (List.mem_erase_of_ne hbp).mpr hb,
        fun b hb => .inl (List.mem_of_mem_erase hb), fun h1 => absurd hlast (by omega),
        fun _ => ⟨fun hm => absurd hm hi.2.1.not_mem_erase, fun hm => absurd hm hk⟩⟩
      simp only [rcDropC, hload, hz, ↓reduceIte, hk, e, Option.map_some]
  · have hnz : hs.count p - 1 ≠ 0 := by omega
    have hpe : p ∈ hs.erase p := by
      apply List.count_pos_iff.mp; rw [List.count_erase_self]; omega
    let bs' := if file = true ∧ p ∉ bs then p :: bs else bs
    have hyes : file = true ∧ p ∉ bs → bs' = p :: bs := fun hc => ite_eq_left hc
    have hno : ¬ (file = true ∧ p ∉ bs) → bs' = bs := fun hc => ite_eq_right hc
    have hnd : bs'.Nodup := by
      by_cases hc : file = true ∧ p ∉ bs
      · rw [hyes hc]; exact List.nodup_cons.mpr ⟨hc.2, hi.2.1⟩
      · rw [hno hc]; exact hi.2.1
    have hsub : ∀ b, b ∈ bs' → b ∈ bs ∨ b = p := by
      intro b hb
      by_cases hc : file = true ∧ p ∉ bs
      · rw [hyes hc, List.mem_cons] at hb; rcases hb with hq | hq; exact .inr hq; exact .inl hq
      · rw [hno hc] at hb; exact .inl hb
    refine ⟨h', bs', dv, ?_, ⟨hi', hnd, bufBlocks_after hi hi' f herase (fun _ _ => rfl) hsub (fun _ => .inl hpe)⟩,
      hw', hdv1, hdv2, by rw [hlive]; simp [hlast], fun b hb _ => ?_, hsub, fun _ hf => ?_, fun h1 => absurd h1 hlast⟩
    · simp only [rcDropC, hload, hnz, ↓reduceIte, e, Option.map_some, bs']
    · by_cases hc : file = true ∧ p ∉ bs
      · rw [hyes hc]; exact List.mem_cons_of_mem _ hb
      · rw [hno hc]; exact hb
    · by_cases hc : p ∈ bs
      · rw [hno fun h => h.2 hc]; exact hc
      · rw [hyes ⟨hf, hc⟩]; exact List.mem_cons_self

/-- `Weak_drop` with the collector's buffer: weak down by one; at zero the
    block is freed, unless the buffer still names it (the collector frees
    it then, `nurl_cc_buffered`). -/
def rcWeakDropC (h : Heap (SCell V)) (bs : List Nat) (p : Nat) : Option (Heap (SCell V) × Bool) :=
  if p ∈ bs then
    match h.load p 1 with
    | some (.n w) => (h.store p 1 (.n (w - 1))).map fun h1 => (h1, false)
    | _ => none
  else rcWeakDrop h p

/-- `Weak_drop` through a held `Weak`, the buffer beside it: the last
    handle of either kind frees the block exactly when the buffer does not
    name it. -/
theorem rcWeakDropC_ok {h : Heap (SCell V)} {hs ws bs : List Nat} {p : Nat} (hw : h.WF)
    (hi : SRcInvB h hs ws bs) (hp : p ∈ ws) :
    ∃ h' fr, rcWeakDropC h bs p = some (h', fr) ∧ SRcInvB h' hs (ws.erase p) bs ∧ h'.WF ∧
      (fr = true ↔ p ∉ hs ∧ p ∉ ws.erase p ∧ p ∉ bs) := by
  have herase : ∀ b, b ≠ p → (ws.erase p).count b = ws.count b := fun b hb => List.count_erase_of_ne hb
  by_cases hb : p ∈ bs
  · obtain ⟨hl, hsz, hc0, hc1, hv⟩ := hi.1 p (Or.inr hp)
    have hpos : 0 < ws.count p := List.count_pos_iff.mpr hp
    have hce : (ws.erase p).count p = ws.count p - 1 := List.count_erase_self
    obtain ⟨w, hwd⟩ : ∃ w, w = ws.count p + (if p ∈ hs then 1 else 0) := ⟨_, rfl⟩
    have hc1w : h.cell p 1 = some (.n w) := by rw [hc1, hwd]
    have hw1 : w - 1 = (ws.erase p).count p + (if p ∈ hs then 1 else 0) := by
      rw [hwd, hce]; split <;> omega
    have hs1 := sstore (c := SCell.n (w - 1)) hl hsz (by omega : 1 < 4)
    let h1 : Heap (SCell V) := { h with cell := upd h.cell p (upd (h.cell p) 1 (some (.n (w - 1)))) }
    have f1 : Frame h h1 p := cell_frame h p _
    have e : ∀ i, i ≠ 1 → h1.cell p i = h.cell p i := fun i hi => by
      show (upd h.cell p _) p i = _; simp [upd, hi]
    have hp1 : h1.cell p 1 = some (.n (w - 1)) := by show (upd h.cell p _) p 1 = _; simp [upd]
    have hi1 : SRcInv h1 hs (ws.erase p) := by
      intro b hb'
      by_cases hbp : b = p
      · subst hbp
        refine ⟨hl, hsz, by rw [e 0 (by omega)]; exact hc0, by rw [hp1, hw1], fun hm => ?_⟩
        rw [e 2 (by omega), e 3 (by omega)]; exact hv hm
      · exact srcInv_other (h' := h1) hi.1 (fun _ _ => rfl) (fun _ _ => rfl) (fun b hb => (f1.2.2 b hb).2)
          (fun _ _ => rfl) herase b hbp hb'
    refine ⟨h1, false, ?_, ⟨hi1, hi.2.1, fun b hb' => ?_⟩, frame_wf hw f1 (.inl rfl), by simp [hb]⟩
    · simp only [rcWeakDropC, hb, ↓reduceIte, sload hl hsz (by omega) hc1w, hs1, Option.map_some]
      rfl
    · by_cases hbp : b = p
      · subst hbp
        exact ⟨hl, hsz, by rw [e 0 (by omega)]; exact hc0, by rw [hp1, hw1]⟩
      · exact bufBlock_other f1 hbp rfl (herase b hbp) (hi.2.2 b hb')
  · obtain ⟨h', fr, e, hi', hw', hfr⟩ := rcWeakDrop_ok hw hi.1 hp
    refine ⟨h', fr, by simp only [rcWeakDropC, hb, ↓reduceIte, e], ⟨hi', hi.2.1,
      bufBlocks_after hi hi' (rcWeakDrop_frame e) (fun _ _ => rfl) herase (fun b hb => .inl hb)
        (fun hm => absurd hm hb)⟩, hw', by rw [hfr]; simp [hb]⟩

/-- The collector takes `p` off its buffer (`MarkRoots` and
    `CollectRoots`, whatever the walk then does with it). A block whose last
    strong handle went while it was buffered (count zero: `FREED`) is freed
    there when no `Weak` is left (`nurl__cc_free_block`). -/
def ccUnbuffer (h : Heap (SCell V)) (bs : List Nat) (p : Nat) : Option (Heap (SCell V) × List Nat × Bool) :=
  match h.load p 0, h.load p 1 with
  | some (.n c), some (.n w) =>
    if c = 0 ∧ w = 0 then (h.free p).map fun h1 => (h1, bs.erase p, true) else some (h, bs.erase p, false)
  | _, _ => none

/-- The collector's take of a buffered block succeeds, and frees the block
    exactly when no handle of either kind names it. -/
theorem ccUnbuffer_ok {h : Heap (SCell V)} {hs ws bs : List Nat} {p : Nat} (hw : h.WF)
    (hi : SRcInvB h hs ws bs) (hp : p ∈ bs) :
    ∃ h' fr, ccUnbuffer h bs p = some (h', bs.erase p, fr) ∧ SRcInvB h' hs ws (bs.erase p) ∧ h'.WF ∧
      (fr = true ↔ p ∉ hs ∧ p ∉ ws) := by
  obtain ⟨hl, hsz, hc0, hc1⟩ := hi.2.2 p hp
  have l0 := sload hl hsz (by omega : 0 < 4) hc0
  have l1 := sload hl hsz (by omega : 1 < 4) hc1
  have hmem : ∀ l : List Nat, p ∉ l ↔ l.count p = 0 := fun l => by
    constructor
    · exact List.count_eq_zero_of_not_mem
    · intro e hm; have := List.count_pos_iff.mpr hm; omega
  have hsubE : ∀ b, b ∈ bs.erase p → b ∈ bs ∨ b = p := fun b hb => .inl (List.mem_of_mem_erase hb)
  have hnot : p ∉ bs.erase p := hi.2.1.not_mem_erase
  by_cases hz : hs.count p = 0 ∧ ws.count p + (if p ∈ hs then 1 else 0) = 0
  · have hph : p ∉ hs := (hmem hs).mpr hz.1
    have hpw : p ∉ ws := (hmem ws).mpr (by omega)
    let h1 : Heap (SCell V) := { h with live := upd h.live p false }
    have f1 : Frame h h1 p := free_frame (by simp [Heap.free, hl]; rfl)
    have hi1 : SRcInv h1 hs ws := by
      intro b hb
      have hbp : b ≠ p := by rintro rfl; rcases hb with hb | hb; exact hph hb; exact hpw hb
      exact srcInv_other hi.1 (fun b hb => (f1.2.2 b hb).1) (fun b _ => by rw [f1.2.1])
        (fun b hb => (f1.2.2 b hb).2) (fun _ _ => rfl) (fun _ _ => rfl) b hbp hb
    refine ⟨h1, true, ?_, ⟨hi1, hi.2.1.erase p, bufBlocks_after hi hi1 f1 (fun _ _ => rfl) (fun _ _ => rfl) hsubE
      (fun hm => absurd hm hnot)⟩, frame_wf hw f1 (.inr (by simp [h1, upd])), by simp [hph, hpw]⟩
    simp only [ccUnbuffer, l0, l1, hz, and_self, ↓reduceIte, Heap.free, hl, Option.map_some]
    rfl
  · refine ⟨h, false, ?_, ⟨hi.1, hi.2.1.erase p, fun b hb => hi.2.2 b (List.mem_of_mem_erase hb)⟩, hw, ?_⟩
    · simp only [ccUnbuffer, l0, l1, hz, ↓reduceIte]
    · simp only [Bool.false_eq_true, false_iff, not_and]
      intro hph hpw
      exact hz ⟨(hmem hs).mp hph, by simp [hph, (hmem ws).mp hpw]⟩

end B
