module

public import B.Arc

@[expose] public section

/-!
# B17: `MappedFile`, a file's bytes mapped read-only (`stdlib/std/mmap.nu`)

A `MappedFile` is `{ ( Arc MappedFileImpl ) a }`, and a `MappedFileImpl` is
`{ ( Slice u ) map  b mapped  ( Vec u ) owned }`: the mapping the runtime
made (`nurl_file_map`), whether there is one, and the `Vec` that owns the
bytes when they were read into memory instead. The model's `p` and `n` are
the address and length of the bytes, `map`'s or `owned`'s. The
handle is B5's `Arc` (`B/Arc.lean`), so its count block, `arc_new`,
`arc_clone` (`MappedFile_share`) and `Arc_drop` (`MappedFile_drop`) are B5's
`arcNew`, `cntInc` and `arcDrop`, theorems included. No `ArcWeak` is ever
made of one, so the weak list is empty. The last owner's drop moves the
`MappedFileImpl` out. The impl's drop unmaps the bytes when `mapped`
(`nurl_file_unmap`), then its `owned` field's drop frees the `Vec`'s buffer
if it has one.

The bytes are made in one of two ways:

* `__file_map`'s `n > 0` case maps the file: a fresh block of `n` bytes,
  `mapped` set and `owned` the empty `vec_new`, which has no buffer
  (`mfMap`). `file_map` and `file_map_stream` are `__file_map` with its
  read-ahead hint off and on, which changes how the pages come in, not
  which block they are. `file_map_stat` maps the same
  way (`nurl_file_map_stat`: the same fresh block, and the file's stat);
* `__mf_of_vec v` (the empty file, a platform that maps no files, and
  `mapped_of_bytes`) takes a `Vec` the call is handed
  and moves it into `owned`; `p` is its data pointer (`vec_data`) and `n`
  its length. The move copies
  the control triple and leaves the buffer where it is, so `p` still points
  at it (`mfAdopt` of `impl p n false (some p)`, or of `impl 0 0 false none`
  for a `Vec` with no buffer).

`mapped_len` reads `n` (`mfLen`). `mapped_bytes` is the slice `(p, n)` and
`slice_at` checks its index against `n` before it loads `p + i`
(`mfRead`; an index past the end is the bounds panic, `some none`).

The invariant `MfInv` is B5's `ArcInv`, plus a condition on the impl each
held block stores (`ImplOK`): a mapping is a live block of exactly
`n > 0` bytes with no `Vec` beside it, and bytes read into memory are the
first `n` cells of the `Vec`'s live buffer, or nothing at all when
`n = 0`. Each impl has at most one block to release (`MfV.rel`). That
block is no handle's count block, and no two count blocks release the same
block. Each operation keeps the invariant. As a result:

* a read through a held handle succeeds: inside `[0, n)` it is a byte of a
  live block, and outside it is the bounds panic. No handle reads freed
  bytes or bytes past its block (`mfRead_ok`);
* a share keeps the bytes. Both handles read the same bytes
  (`mfShare_ok`);
* the drop that is not the last frees nothing. The last frees the impl's
  one block, unmapped or freed by the `Vec` but never both, and frees no
  block another handle reads; every handle left still reads its bytes
  (`mfDrop_ok`, `mfDrop_then`).

`mapped_willneed` and `mapped_dontneed` are hints to the kernel about a
range of the mapping (madvise `MADV_WILLNEED`, `MADV_DONTNEED`), in pages
(`__mf_page`: the machine's page size, or 64 KiB): the first rounds its
start down to one, the second takes the whole pages inside the range, and
the last, short one where the range ends with the mapping. The mapping is
private and read-only and nothing writes it, so neither changes
a byte any later read returns: a page dropped is read back from the same
file. In the model they leave the heap as it is (`mfAdvise`), and a read
after one returns what it returned before (`mfAdvise_read`).

That a `Slice` from `mapped_bytes` is used only while `m` is held is
the borrow checker's rule (the view lives no longer than its source), not
this file's. This file shows what holding `m` guarantees. `mapped_ptr` is
`raw`: its caller keeps `m` alive, outside this model. The model takes
what `nurl_file_map` promises, a fresh block of `n` bytes for `n > 0`, as
it takes `malloc`'s.
-/

namespace B

open A1 (upd)

/-- A value in a `MappedFile`'s blocks: the impl the `Arc` holds (`p`, `n`,
    `mapped`, and `owned`'s buffer block, `none` for a `Vec` without one),
    or one byte of the bytes. -/
inductive MfV where
  | impl (p n : Nat) (mapped : Bool) (own : Option Nat)
  | byte (x : Nat)

/-- The block an impl's drop releases: the mapping, or `owned`'s buffer. -/
def MfV.rel : MfV → List Nat
  | .impl p _ true _ => [p]
  | .impl _ _ false own => own.toList
  | .byte _ => []

/-- The first `n` cells of block `p` are bytes of a live block that has
    them. -/
def MfBytes (h : Heap (RcCell MfV)) (p n : Nat) : Prop :=
  h.live p = true ∧ n ≤ h.size p ∧ ∀ i, i < n → ∃ x, h.cell p i = some (.val (.byte x))

/-- What a held block's impl must be: a mapping of exactly `n > 0` bytes
    and no buffer beside it; the first `n` bytes of `owned`'s live buffer,
    `p` its address; or no bytes and no buffer. -/
def ImplOK (h : Heap (RcCell MfV)) : MfV → Prop
  | .impl p n true own => own = none ∧ 0 < n ∧ h.size p = n ∧ MfBytes h p n
  | .impl p n false (some d) => d = p ∧ MfBytes h p n
  | .impl _ n false none => n = 0
  | .byte _ => False

/-- `ArcInv` with no `Weak`; each held block stores an `ImplOK` impl whose
    block is no handle's count block; no two count blocks release the same
    block. -/
def MfInv (h : Heap (RcCell MfV)) (hs : List Nat) : Prop :=
  ArcInv h hs [] ∧
  (∀ b, b ∈ hs → ∃ v, h.cell b 2 = some (.val v) ∧ ImplOK h v ∧ ∀ d, d ∈ v.rel → d ∉ hs) ∧
  (∀ b c v w d, b ∈ hs → c ∈ hs → h.cell b 2 = some (.val v) → h.cell c 2 = some (.val w) →
    d ∈ v.rel → d ∈ w.rel → b = c)

/-- `mapped_len m`: `n`, read out of the impl (`arc_get`). -/
def mfLen (h : Heap (RcCell MfV)) (b : Nat) : Option Nat :=
  match h.load b 2 with
  | some (.val (.impl _ n _ _)) => some n
  | _ => none

/-- `slice_at ( mapped_bytes m ) i`: the impl's `p` and `n`, the bounds
    check (`some none`: the panic), then the byte at `p + i`. `none` is a
    load outside a live block. -/
def mfRead (h : Heap (RcCell MfV)) (b i : Nat) : Option (Option Nat) :=
  match h.load b 2 with
  | some (.val (.impl p n _ _)) =>
    if i < n then
      match h.load p i with
      | some (.val (.byte x)) => some (some x)
      | _ => none
    else some none
  | _ => none

/-- `MappedFileImpl`'s drop, then its fields': `nurl_file_unmap` when
    `mapped`, then `owned`'s buffer freed if it has one. -/
def implDrop (h : Heap (RcCell MfV)) : MfV → Option (Heap (RcCell MfV))
  | .impl p _ mapped own =>
    (if mapped then h.free p else some h).bind fun h1 =>
      match own with
      | none => some h1
      | some d => h1.free d
  | .byte _ => none

/-- `MappedFile_drop`: `Arc_drop`, and the impl's drop when it was the
    last. -/
def mfDrop (h : Heap (RcCell MfV)) (b : Nat) : Option (Heap (RcCell MfV)) :=
  match arcDrop h b with
  | some (h1, none) => some h1
  | some (h1, some v) => implDrop h1 v
  | none => none

/-- `nurl_file_map` of a file of `n > 0` bytes `f`: a fresh block. -/
def mapBytes (h : Heap (RcCell MfV)) (n : Nat) (f : Nat → Nat) : Heap (RcCell MfV) × Nat :=
  ({ live := upd h.live h.nid true, size := upd h.size h.nid n,
     cell := upd h.cell h.nid (fun i => if i < n then some (.val (.byte (f i))) else none),
     nid := h.nid + 1 }, h.nid)

/-- `__file_map`'s `n > 0` case: the mapping, then `arc_new` of
    `MappedFileImpl { ( slice_from_raw [u] m n ) T ( vec_new [u] ) }`. -/
def mfMap (h : Heap (RcCell MfV)) (n : Nat) (f : Nat → Nat) : Heap (RcCell MfV) × Nat :=
  arcNew (mapBytes h n f).1 (.impl (mapBytes h n f).2 n true none)

/-! ### What the operations change -/

theorem mfFree_frame {α : Type} {h h' : Heap α} {p : Nat} (e : h.free p = some h') :
    h.live p = true ∧ h'.live p = false ∧ (∀ q, q ≠ p → h'.live q = h.live q) ∧
      h'.size = h.size ∧ h'.cell = h.cell ∧ h'.nid = h.nid := by
  unfold Heap.free at e
  split at e
  · cases e; exact ⟨by assumption, by simp [upd], fun q hq => by simp [upd, hq], rfl, rfl, rfl⟩
  · cases e

theorem mfStore_frame {α : Type} {h h' : Heap α} {p i : Nat} {x : α} (e : h.store p i x = some h') :
    h'.live = h.live ∧ h'.size = h.size ∧ (∀ q, q ≠ p → h'.cell q = h.cell q) ∧
      (∀ j, j ≠ i → h'.cell p j = h.cell p j) ∧ h'.nid = h.nid := by
  unfold Heap.store at e
  split at e
  · cases e; exact ⟨rfl, rfl, fun q hq => by simp [upd, hq], fun j hj => by simp [upd, hj], rfl⟩
  · cases e

theorem cntInc_frame {h h' : Heap (RcCell MfV)} {p c : Nat} (e : cntInc h p c = some h') :
    h'.live = h.live ∧ h'.size = h.size ∧ (∀ q, q ≠ p → h'.cell q = h.cell q) ∧
      (∀ j, j ≠ c → h'.cell p j = h.cell p j) ∧ h'.nid = h.nid := by
  unfold cntInc at e
  split at e
  · exact mfStore_frame e
  · cases e

theorem weakRelease_frame {h h' : Heap (RcCell MfV)} {p : Nat} {k : Bool}
    (e : weakRelease h p = some (h', k)) :
    (∀ q, q ≠ p → h'.live q = h.live q) ∧ h'.size = h.size ∧ (∀ q, q ≠ p → h'.cell q = h.cell q) ∧
      h'.nid = h.nid := by
  unfold weakRelease at e
  split at e
  · split at e
    · cases hf : h.free p with
      | none => rw [hf] at e; cases e
      | some h1 =>
        rw [hf] at e; cases e
        obtain ⟨-, -, g1, g2, g3, g4⟩ := mfFree_frame hf
        exact ⟨g1, g2, fun q _ => by rw [g3], g4⟩
    · cases hs : h.store p 1 _ with
      | none => rw [hs] at e; cases e
      | some h1 =>
        rw [hs] at e; cases e
        obtain ⟨g1, g2, g3, -, g4⟩ := mfStore_frame hs
        exact ⟨fun q _ => by rw [g1], g2, g3, g4⟩
  · cases e

/-- `Arc_drop` changes block `p` only, keeps every size, and when it hands
    no value out it frees nothing and keeps `p`'s value cell. -/
theorem arcDrop_frame {h h' : Heap (RcCell MfV)} {p : Nat} {r : Option MfV}
    (e : arcDrop h p = some (h', r)) :
    (∀ q, q ≠ p → h'.live q = h.live q ∧ h'.cell q = h.cell q) ∧ h'.size = h.size ∧
      h'.nid = h.nid ∧ (r = none → h'.live = h.live ∧ h'.cell p 2 = h.cell p 2) := by
  unfold arcDrop at e
  split at e
  · split at e
    · split at e
      · rename_i v w _ _
        cases h01 : ((h.store p 0 (.cnt 0)).bind fun h0 => h0.store p 2 .gone) with
        | none => rw [h01] at e; cases e
        | some h1 =>
          rw [h01] at e
          have f1 : (∀ q, q ≠ p → h1.live q = h.live q ∧ h1.cell q = h.cell q) ∧ h1.size = h.size ∧
              h1.nid = h.nid := by
            cases h0e : h.store p 0 (.cnt 0) with
            | none => rw [h0e] at h01; cases h01
            | some h0 =>
              rw [h0e, Option.bind_some] at h01
              obtain ⟨a1, a2, a3, -, a5⟩ := mfStore_frame h0e
              obtain ⟨b1, b2, b3, -, b5⟩ := mfStore_frame h01
              exact ⟨fun q hq => ⟨by rw [b1, a1], by rw [b3 q hq, a3 q hq]⟩, by rw [b2, a2], by rw [b5, a5]⟩
          dsimp only at e
          split at e
          · cases hf : h1.free p with
            | none => rw [hf] at e; cases e
            | some h2 =>
              rw [hf] at e; cases e
              obtain ⟨-, -, g1, g2, g3, g4⟩ := mfFree_frame hf
              refine ⟨fun q hq => ⟨by rw [g1 q hq, (f1.1 q hq).1], by rw [g3, (f1.1 q hq).2]⟩,
                by rw [g2, f1.2.1], by rw [g4, f1.2.2], fun hr => by cases hr⟩
          · cases hw : weakRelease h1 p with
            | none => rw [hw] at e; cases e
            | some r2 =>
              rw [hw] at e; cases e
              obtain ⟨g1, g2, g3, g4⟩ := weakRelease_frame (k := r2.2) (by rw [hw])
              refine ⟨fun q hq => ⟨by rw [g1 q hq, (f1.1 q hq).1], by rw [g3 q hq, (f1.1 q hq).2]⟩,
                by rw [g2, f1.2.1], by rw [g4, f1.2.2], fun hr => by cases hr⟩
      · cases e
    · cases hs : h.store p 0 _ with
      | none => rw [hs] at e; cases e
      | some h1 =>
        rw [hs] at e; cases e
        obtain ⟨g1, g2, g3, g4, g5⟩ := mfStore_frame hs
        exact ⟨fun q hq => ⟨by rw [g1], g3 q hq⟩, g2, g5, fun _ => ⟨g1, g4 2 (by omega)⟩⟩
  · cases e

/-! ### The invariant -/

/-- Every block an `ImplOK` impl releases is live. -/
theorem implOK_rel {h : Heap (RcCell MfV)} {v : MfV} (hv : ImplOK h v) : ∀ d, d ∈ v.rel → h.live d = true := by
  intro d hd
  match v, hv with
  | .impl p n true own, ⟨_, _, _, hl, _⟩ => simp [MfV.rel] at hd; subst hd; exact hl
  | .impl p n false (some d'), ⟨e, hl, _⟩ => simp [MfV.rel] at hd; subst hd; subst e; exact hl
  | .impl _ n false none, _ => simp [MfV.rel] at hd

/-- A nonempty `ImplOK` impl's bytes are the block it releases. -/
theorem implOK_pos_rel {h : Heap (RcCell MfV)} {p n : Nat} {m : Bool} {o : Option Nat}
    (hv : ImplOK h (.impl p n m o)) (hn : 0 < n) : p ∈ (MfV.impl p n m o).rel := by
  match m, o, hv with
  | true, _, _ => simp [MfV.rel]
  | false, some _, ⟨e, _⟩ => subst e; simp [MfV.rel]
  | false, none, hz => exact absurd hn (by rw [show n = 0 from hz]; omega)

/-- An impl stays `ImplOK` while the blocks it releases stay as they
    were. -/
theorem implOK_frame {h h' : Heap (RcCell MfV)} {v : MfV} (hv : ImplOK h v)
    (hk : ∀ d, d ∈ v.rel → h'.live d = h.live d ∧ h'.size d = h.size d ∧ h'.cell d = h.cell d) :
    ImplOK h' v := by
  match v, hv with
  | .impl p n true own, ⟨g1, g2, g3, g4, g5, g6⟩ =>
    obtain ⟨k1, k2, k3⟩ := hk p (by simp [MfV.rel])
    exact ⟨g1, g2, by rw [k2]; exact g3, by rw [k1]; exact g4, by rw [k2]; exact g5,
      fun i hi => by rw [k3]; exact g6 i hi⟩
  | .impl p n false (some d), ⟨e, g4, g5, g6⟩ =>
    subst e
    obtain ⟨k1, k2, k3⟩ := hk d (by simp [MfV.rel])
    exact ⟨rfl, by rw [k1]; exact g4, by rw [k2]; exact g5, fun i hi => by rw [k3]; exact g6 i hi⟩
  | .impl _ n false none, hn => exact hn

/-- The bytes of an `ImplOK` impl: each of the first `n` cells of `p` is a
    byte of a live block. -/
theorem implOK_bytes {h : Heap (RcCell MfV)} {p n : Nat} {m : Bool} {o : Option Nat}
    (hv : ImplOK h (.impl p n m o)) : ∀ i, i < n → h.live p = true ∧ i < h.size p ∧
      ∃ x, h.cell p i = some (.val (.byte x)) := by
  intro i hi
  match m, o, hv with
  | true, _, ⟨_, _, _, g4, g5, g6⟩ => exact ⟨g4, by omega, g6 i hi⟩
  | false, some _, ⟨_, g4, g5, g6⟩ => exact ⟨g4, by omega, g6 i hi⟩
  | false, none, hn => exact absurd hi (by rw [show n = 0 from hn]; omega)

/-- The invariant carries over to a heap `h'` and fewer handles `hs'`
    (as a set), when the count blocks left are as `ArcInv` asks, their
    value cells are unchanged, and so is every block their impls
    release. -/
theorem mfInv_mono {h h' : Heap (RcCell MfV)} {hs hs' : List Nat} (hi : MfInv h hs)
    (ha : ArcInv h' hs' []) (hsub : ∀ b, b ∈ hs' → b ∈ hs) (hc : ∀ b, b ∈ hs' → h'.cell b 2 = h.cell b 2)
    (hk : ∀ b v, b ∈ hs' → h.cell b 2 = some (.val v) → ∀ d, d ∈ v.rel →
      h'.live d = h.live d ∧ h'.size d = h.size d ∧ h'.cell d = h.cell d) :
    MfInv h' hs' := by
  refine ⟨ha, fun b hb => ?_, fun b c v w d hb hc' e1 e2 h1 h2 => ?_⟩
  · obtain ⟨v, e, hv, hn⟩ := hi.2.1 b (hsub b hb)
    exact ⟨v, by rw [hc b hb]; exact e, implOK_frame hv (hk b v hb e), fun d hd hm => hn d hd (hsub d hm)⟩
  · rw [hc b hb] at e1; rw [hc c hc'] at e2
    exact hi.2.2 b c v w d (hsub b hb) (hsub c hc') e1 e2 h1 h2

/-! ### Making one -/

/-- `arc_new` of an `ImplOK` impl whose block no held handle has (a `Vec`
    moved in by `__mf_of_vec`, or a fresh mapping) keeps the invariant with
    the new handle. -/
theorem mfAdopt_ok {h : Heap (RcCell MfV)} {hs : List Nat} {v : MfV} (hw : h.WF) (hi : MfInv h hs)
    (hv : ImplOK h v)
    (hd : ∀ d, d ∈ v.rel → d ∉ hs ∧ ∀ b w, b ∈ hs → h.cell b 2 = some (.val w) → d ∉ w.rel) :
    MfInv (arcNew h v).1 ((arcNew h v).2 :: hs) ∧ (arcNew h v).1.WF ∧ (arcNew h v).2 = h.nid ∧
      (arcNew h v).1.cell h.nid 2 = some (.val v) := by
  obtain ⟨ha, hw', hid⟩ := arcNew_ok (ws := []) v hw hi.1
  have hlt : ∀ b, h.live b = true → b < h.nid := fun b hb => Nat.lt_of_not_le fun hc => by
    rw [hw b hc] at hb; cases hb
  have hhs : ∀ b, b ∈ hs → b < h.nid := fun b hb => hlt b (hi.1 b (Or.inl hb)).1
  have hrel : ∀ b w, b ∈ hs → h.cell b 2 = some (.val w) → ∀ d, d ∈ w.rel → d < h.nid := by
    intro b w hb e d hdw
    obtain ⟨w', e', hw2, -⟩ := hi.2.1 b hb
    rw [e] at e'; cases e'
    exact hlt d (implOK_rel hw2 d hdw)
  have hvrel : ∀ d, d ∈ v.rel → d < h.nid := fun d hdv => hlt d (implOK_rel hv d hdv)
  -- below `h.nid` the heap is as it was
  have hold : ∀ b, b < h.nid → (arcNew h v).1.live b = h.live b ∧ (arcNew h v).1.size b = h.size b ∧
      (arcNew h v).1.cell b = h.cell b := fun b hb => by
    simp only [arcNew, upd, show b ≠ h.nid by omega, ↓reduceIte, and_self]
  have hnew : (arcNew h v).1.cell h.nid 2 = some (.val v) := by simp [arcNew, upd]
  rw [hid] at ha ⊢
  refine ⟨⟨ha, fun b hb => ?_, fun b c v1 w d hb hc e1 e2 h1 h2 => ?_⟩, hw', rfl, hnew⟩
  · rcases List.mem_cons.mp hb with rfl | hb
    · refine ⟨v, hnew, implOK_frame hv fun d hdv => hold d (hvrel d hdv), fun d hdv hm => ?_⟩
      rcases List.mem_cons.mp hm with e | hm
      · have := hvrel d hdv; omega
      · exact (hd d hdv).1 hm
    · obtain ⟨w, e, hw2, hn⟩ := hi.2.1 b hb
      have hbl := hhs b hb
      refine ⟨w, by rw [(hold b hbl).2.2]; exact e,
        implOK_frame hw2 fun d hdw => hold d (hrel b w hb e d hdw), fun d hdw hm => ?_⟩
      rcases List.mem_cons.mp hm with e2 | hm
      · have := hrel b w hb e d hdw; omega
      · exact hn d hdw hm
  · rcases List.mem_cons.mp hb with rfl | hb <;> rcases List.mem_cons.mp hc with rfl | hc
    · rfl
    · rw [hnew] at e1; cases e1
      rw [(hold c (hhs c hc)).2.2] at e2
      exact absurd h2 ((hd d h1).2 c w hc e2)
    · rw [hnew] at e2; cases e2
      rw [(hold b (hhs b hb)).2.2] at e1
      exact absurd h1 ((hd d h2).2 b v1 hb e1)
    · rw [(hold b (hhs b hb)).2.2] at e1; rw [(hold c (hhs c hc)).2.2] at e2
      exact hi.2.2 b c v1 w d hb hc e1 e2 h1 h2

/-- `__mf_of_vec v` over a `Vec` whose buffer `d` holds `n` bytes, which no
    held handle has (the `Vec` is the caller's, moved in). -/
theorem mfOfVec_ok {h : Heap (RcCell MfV)} {hs : List Nat} {d n : Nat} (hw : h.WF) (hi : MfInv h hs)
    (hb : MfBytes h d n) (hd : d ∉ hs) (hn : ∀ b w, b ∈ hs → h.cell b 2 = some (.val w) → d ∉ w.rel) :
    MfInv (arcNew h (.impl d n false (some d))).1 ((arcNew h (.impl d n false (some d))).2 :: hs) ∧
      (arcNew h (.impl d n false (some d))).1.WF :=
  let r := mfAdopt_ok (v := .impl d n false (some d)) hw hi ⟨rfl, hb⟩
    (fun d' hd' => by simp [MfV.rel] at hd'; subst hd'; exact ⟨hd, hn⟩)
  ⟨r.1, r.2.1⟩

/-- `__mf_of_vec ( vec_new [u] )`, a `Vec` with no buffer: no bytes. -/
theorem mfOfEmpty_ok {h : Heap (RcCell MfV)} {hs : List Nat} (hw : h.WF) (hi : MfInv h hs) :
    MfInv (arcNew h (.impl 0 0 false none)).1 ((arcNew h (.impl 0 0 false none)).2 :: hs) ∧
      (arcNew h (.impl 0 0 false none)).1.WF :=
  let r := mfAdopt_ok (v := .impl 0 0 false none) hw hi rfl (fun d hd => by simp [MfV.rel] at hd)
  ⟨r.1, r.2.1⟩

/-- `__file_map` of a file of `n > 0` bytes `f`: the invariant holds with
    the new handle, and it reads the file's bytes. -/
theorem mfMap_ok {h : Heap (RcCell MfV)} {hs : List Nat} {n : Nat} (f : Nat → Nat) (hw : h.WF)
    (hi : MfInv h hs) (hn : 0 < n) :
    MfInv (mfMap h n f).1 ((mfMap h n f).2 :: hs) ∧ (mfMap h n f).1.WF ∧
      ∀ i, i < n → mfRead (mfMap h n f).1 (mfMap h n f).2 i = some (some (f i)) := by
  -- the mapping first: a fresh block, every other block as it was
  have hlt : ∀ b, h.live b = true → b < h.nid := fun b hb => Nat.lt_of_not_le fun hc => by
    rw [hw b hc] at hb; cases hb
  have hhs : ∀ b, b ∈ hs → b < h.nid := fun b hb => hlt b (hi.1 b (Or.inl hb)).1
  have hold : ∀ b, b < h.nid → (mapBytes h n f).1.live b = h.live b ∧ (mapBytes h n f).1.size b = h.size b ∧
      (mapBytes h n f).1.cell b = h.cell b := fun b hb => by
    simp only [mapBytes, upd, show b ≠ h.nid by omega, ↓reduceIte, and_self]
  have hw1 : (mapBytes h n f).1.WF := fun b hb => by
    simp only [mapBytes, upd] at hb ⊢; rw [ite_eq_right (by omega)]; exact hw b (by omega)
  have hrel : ∀ b w, b ∈ hs → h.cell b 2 = some (.val w) → ∀ d, d ∈ w.rel → d < h.nid := by
    intro b w hb e d hdw
    obtain ⟨w', e', hw2, -⟩ := hi.2.1 b hb
    rw [e] at e'; cases e'
    exact hlt d (implOK_rel hw2 d hdw)
  have hi1 : MfInv (mapBytes h n f).1 hs := by
    refine mfInv_mono hi (fun b hb => ?_) (fun b hb => hb) (fun b hb => by rw [(hold b (hhs b hb)).2.2])
      (fun b w hb e d hdw => hold d (hrel b w hb e d hdw))
    obtain ⟨g1, g2, g3, g4, g5, g6⟩ := hi.1 b hb
    have hb' : b ∈ hs := by simpa using hb
    obtain ⟨l1, l2, l3⟩ := hold b (hhs b hb')
    exact ⟨by rw [l1]; exact g1, by rw [l2]; exact g2, by rw [l3]; exact g3, by rw [l3]; exact g4,
      fun hm => by rw [l3]; exact g5 hm, fun hm => by rw [l3]; exact g6 hm⟩
  have hm2 : (mapBytes h n f).2 = h.nid := rfl
  have hv : ImplOK (mapBytes h n f).1 (.impl h.nid n true none) :=
    ⟨rfl, hn, by simp [mapBytes, upd], by simp [mapBytes, upd], by simp [mapBytes, upd],
      fun i hi => ⟨f i, by simp [mapBytes, upd, hi]⟩⟩
  obtain ⟨r1, r2, r3, r4⟩ := mfAdopt_ok (v := .impl h.nid n true none) hw1 hi1 hv (fun d hd => by
    simp [MfV.rel] at hd; subst hd
    refine ⟨fun hm => by have := hhs _ hm; omega, fun b w hb e hdw => ?_⟩
    rw [(hold b (hhs b hb)).2.2] at e
    have := hrel b w hb e _ hdw; omega)
  refine ⟨by unfold mfMap; rw [hm2]; exact r1, by unfold mfMap; rw [hm2]; exact r2, fun i hi => ?_⟩
  unfold mfMap mfRead; rw [hm2, r3]
  have hnid : (mapBytes h n f).1.nid = h.nid + 1 := rfl
  simp [Heap.load, arcNew, upd, mapBytes, hi]

/-! ### Using one -/

/-- A read through a held handle succeeds: inside `[0, n)` it is a byte of
    the handle's live block, outside it the bounds panic. -/
theorem mfRead_ok {h : Heap (RcCell MfV)} {hs : List Nat} {b : Nat} (hi : MfInv h hs) (hb : b ∈ hs) :
    ∃ p n m o, h.cell b 2 = some (.val (.impl p n m o)) ∧ mfLen h b = some n ∧ ∀ i, ∃ r, mfRead h b i = some r ∧
      (i < n → h.live p = true ∧ i < h.size p ∧ ∃ x, r = some x ∧ h.cell p i = some (.val (.byte x))) ∧
      (n ≤ i → r = none) := by
  obtain ⟨hl, hz, -⟩ := hi.1 b (Or.inl hb)
  obtain ⟨v, e, hv, -⟩ := hi.2.1 b hb
  have hld : h.load b 2 = some (.val v) := load_of hl hz (by omega) e
  match v, hv with
  | .impl p n m o, hv =>
    refine ⟨p, n, m, o, e, by simp [mfLen, hld], fun i => ?_⟩
    by_cases hin : i < n
    · obtain ⟨g1, g2, x, g3⟩ := implOK_bytes hv i hin
      refine ⟨some x, ?_, fun _ => ⟨g1, g2, x, rfl, g3⟩, fun h2 => absurd hin (by omega)⟩
      have hlp : h.load p i = some (.val (.byte x)) := by simp only [Heap.load, g1, g2, true_and, ↓reduceIte, g3]
      simp only [mfRead, hld, hin, ↓reduceIte, hlp]
    · exact ⟨none, by simp [mfRead, hld, hin], fun h2 => absurd h2 hin, fun _ => rfl⟩

/-- `MappedFile_share` through a held handle: the invariant with one more
    handle, and the new handle reads what the old one did (it is the same
    block). -/
theorem mfShare_ok {h : Heap (RcCell MfV)} {hs : List Nat} {b : Nat} (hw : h.WF) (hi : MfInv h hs)
    (hb : b ∈ hs) :
    ∃ h', cntInc h b 0 = some h' ∧ MfInv h' (b :: hs) ∧ h'.WF ∧ ∀ c i, c ∈ hs → mfRead h' c i = mfRead h c i := by
  obtain ⟨h', e, ha, hw', -⟩ := arcClone_ok hw hi.1 hb
  obtain ⟨f1, f2, f3, f4, -⟩ := cntInc_frame e
  have hc2 : ∀ c, h'.cell c 2 = h.cell c 2 := fun c => by
    by_cases hcb : c = b
    · subst hcb; exact f4 2 (by omega)
    · rw [f3 c hcb]
  have hsub : ∀ c, c ∈ b :: hs → c ∈ hs := fun c hc => by
    rcases List.mem_cons.mp hc with rfl | hc
    · exact hb
    · exact hc
  have hk : ∀ c v, c ∈ b :: hs → h.cell c 2 = some (.val v) → ∀ d, d ∈ v.rel →
      h'.live d = h.live d ∧ h'.size d = h.size d ∧ h'.cell d = h.cell d := by
    intro c v hc ev d hd
    obtain ⟨v', ev', -, hn⟩ := hi.2.1 c (hsub c hc)
    rw [ev] at ev'; cases ev'
    have hdb : d ≠ b := fun e2 => hn d hd (e2 ▸ hb)
    exact ⟨by rw [f1], by rw [f2], f3 d hdb⟩
  refine ⟨h', e, mfInv_mono hi ha hsub (fun c _ => hc2 c) hk, hw', fun c i hc => ?_⟩
  obtain ⟨v, ev, -, hn⟩ := hi.2.1 c hc
  have hl : h'.load c 2 = h.load c 2 := by simp only [Heap.load, f1, f2, hc2]
  unfold mfRead; rw [hl]
  cases hlc : h.load c 2 with
  | none => rfl
  | some x =>
    match x, hlc with
    | .cnt _, _ => rfl
    | .gone, _ => rfl
    | .val (.byte _), _ => rfl
    | .val (.impl p n m o), hlc =>
      dsimp only
      by_cases hin : i < n
      · have hv : h.cell c 2 = some (.val (.impl p n m o)) := by
          unfold Heap.load at hlc; split at hlc
          · exact hlc
          · cases hlc
        rw [ev] at hv; cases hv
        have hpb : p ≠ b := fun e2 => by
          obtain ⟨v', ev', hv', hn'⟩ := hi.2.1 c hc
          rw [ev] at ev'; cases ev'
          exact hn' p (implOK_pos_rel hv' (by omega)) (e2 ▸ hb)
        simp only [hin, ↓reduceIte, Heap.load, f1, f2, f3 p hpb]
      · simp [hin]

/-! ### Dropping one -/

/-- The impl's drop frees exactly the block it releases, once, and nothing
    else; it changes no cell. -/
theorem implDrop_ok {h : Heap (RcCell MfV)} {v : MfV} (hv : ImplOK h v) :
    ∃ h', implDrop h v = some h' ∧ (∀ q, q ∉ v.rel → h'.live q = h.live q) ∧
      (∀ q, q ∈ v.rel → h'.live q = false) ∧ h'.size = h.size ∧ h'.cell = h.cell ∧ h'.nid = h.nid := by
  match v, hv with
  | .impl p n true own, ⟨g1, _, _, g4, _⟩ =>
    subst g1
    have hf : h.free p = some { h with live := upd h.live p false } := by simp [Heap.free, g4]
    refine ⟨{ h with live := upd h.live p false }, by simp [implDrop, hf], fun q hq => ?_,
      fun q hq => ?_, rfl, rfl, rfl⟩
    · have : q ≠ p := fun e => hq (by simp [MfV.rel, e])
      simp [upd, this]
    · simp [MfV.rel] at hq; subst hq; simp [upd]
  | .impl p n false (some d), ⟨e, g4, _⟩ =>
    subst e
    have hf : h.free d = some { h with live := upd h.live d false } := by simp [Heap.free, g4]
    refine ⟨{ h with live := upd h.live d false }, by simp [implDrop, hf], fun q hq => ?_,
      fun q hq => ?_, rfl, rfl, rfl⟩
    · have : q ≠ d := fun e => hq (by simp [MfV.rel, e])
      simp [upd, this]
    · simp [MfV.rel] at hq; subst hq; simp [upd]
  | .impl _ n false none, _ =>
    exact ⟨h, by simp [implDrop], fun _ _ => rfl, fun q hq => by simp [MfV.rel] at hq, rfl, rfl, rfl⟩

/-- `MappedFile_drop` through a held handle succeeds and keeps the
    invariant for the handles left. A drop that is not the last frees no
    block. The last frees the impl's one block (it was live) and the count
    block, and no other block: every handle left reads its own bytes as
    before (`mfDrop_then`). -/
theorem mfDrop_ok {h : Heap (RcCell MfV)} {hs : List Nat} {b : Nat} (hw : h.WF) (hi : MfInv h hs)
    (hb : b ∈ hs) :
    ∃ v h', h.cell b 2 = some (.val v) ∧ mfDrop h b = some h' ∧ MfInv h' (hs.erase b) ∧ h'.WF ∧
      (hs.count b = 1 → ∀ d, d ∈ v.rel → h.live d = true ∧ h'.live d = false) ∧
      (hs.count b ≠ 1 → h'.live = h.live) ∧
      (h'.live b = false ↔ b ∉ hs.erase b) ∧
      (∀ d, d ∉ v.rel → d ≠ b → h'.live d = h.live d) := by
  obtain ⟨v, ev, hv, hn⟩ := hi.2.1 b hb
  obtain ⟨h1, r, e, ha, hw1, ⟨-, hfree, hlast, hnot⟩⟩ := arcDrop_ok hw hi.1 hb
  obtain ⟨fr1, fsz, fnid, fnone⟩ := arcDrop_frame e
  have hsub : ∀ c, c ∈ hs.erase b → c ∈ hs := fun c hc => List.mem_of_mem_erase hc
  have hfree' : h1.live b = false ↔ b ∉ hs.erase b := by
    rw [hfree]; simp
  by_cases hc : hs.count b = 1
  · obtain ⟨v', hr, ev'⟩ := hlast hc
    rw [ev] at ev'; cases ev'
    have hbe : b ∉ hs.erase b := by
      intro hm; have := List.count_pos_iff.mpr hm; rw [List.count_erase_self] at this; omega
    have hrb : ∀ d, d ∈ v.rel → d ≠ b := fun d hd e2 => hn d hd (e2 ▸ hb)
    have hv1 : ImplOK h1 v := implOK_frame hv fun d hd =>
      ⟨(fr1 d (hrb d hd)).1, by rw [fsz], (fr1 d (hrb d hd)).2⟩
    obtain ⟨h2, e2, l1, l2, s2, c2, n2⟩ := implDrop_ok hv1
    have hnr : ∀ c, c ∈ hs.erase b → c ∉ v.rel := fun c hc hm => hn c hm (hsub c hc)
    have ha2 : ArcInv h2 (hs.erase b) [] := by
      intro c hc'
      have hc1 : c ∈ hs.erase b := by simpa using hc'
      obtain ⟨g1, g2, g3, g4, g5, g6⟩ := ha c hc'
      rw [l1 c (hnr c hc1), s2, c2]
      exact ⟨g1, g2, g3, g4, g5, g6⟩
    refine ⟨v, h2, ev, by simp only [mfDrop, e, hr]; exact e2, ?_, ?_, fun _ d hd => ⟨implOK_rel hv d hd, l2 d hd⟩,
      fun h3 => absurd hc h3, ?_, fun d hd hdb => by rw [l1 d hd, (fr1 d hdb).1]⟩
    · refine mfInv_mono hi ha2 hsub (fun c hc' => ?_) (fun c w hc' ew d hd => ?_)
      · have hcb : c ≠ b := fun e3 => hbe (e3 ▸ hc')
        rw [c2, (fr1 c hcb).2]
      · obtain ⟨w', ew', -, hn'⟩ := hi.2.1 c (hsub c hc')
        rw [ew] at ew'; cases ew'
        have hdb : d ≠ b := fun e3 => hn' d hd (e3 ▸ hb)
        have hdv : d ∉ v.rel := fun hm => by
          have := hi.2.2 b c v w d hb (hsub c hc') ev ew hm hd
          exact hbe (this ▸ hc')
        exact ⟨by rw [l1 d hdv, (fr1 d hdb).1], by rw [s2, fsz], by rw [c2, (fr1 d hdb).2]⟩
    · intro q hq
      by_cases hqr : q ∈ v.rel
      · exact l2 q hqr
      · rw [l1 q hqr]; exact hw1 q (by rw [← n2]; exact hq)
    · have hbr : b ∉ v.rel := fun hm => hrb b hm rfl
      rw [l1 b hbr]; exact hfree'
  · have hr := hnot hc
    subst hr
    obtain ⟨fl, fc⟩ := fnone rfl
    refine ⟨v, h1, ev, by simp only [mfDrop, e], ?_, hw1, fun h3 => absurd h3 hc, fun _ => fl, hfree',
      fun d _ _ => by rw [fl]⟩
    refine mfInv_mono hi ha hsub (fun c _ => ?_) (fun c w hc' ew d hd => ?_)
    · by_cases hcb : c = b
      · subst hcb; exact fc
      · rw [(fr1 c hcb).2]
    · obtain ⟨w', ew', -, hn'⟩ := hi.2.1 c (hsub c hc')
      rw [ew] at ew'; cases ew'
      have hdb : d ≠ b := fun e3 => hn' d hd (e3 ▸ hb)
      exact ⟨(fr1 d hdb).1, by rw [fsz], (fr1 d hdb).2⟩

/-- After a drop, every handle left reads its bytes: no handle reaches a
    block the drop freed. -/
theorem mfDrop_then {h' : Heap (RcCell MfV)} {hs : List Nat} {b : Nat} (hi' : MfInv h' (hs.erase b)) :
    ∀ c, c ∈ hs.erase b → ∀ i, ∃ r, mfRead h' c i = some r := fun c hc i => by
  obtain ⟨p, n, m, o, -, -, hr⟩ := mfRead_ok hi' hc
  obtain ⟨r, e, -⟩ := hr i
  exact ⟨r, e⟩

/-- `mapped_willneed` / `mapped_dontneed`: a hint about where the bytes
    live, not what they are — the heap the model reads is unchanged. -/
def mfAdvise (h : Heap (RcCell MfV)) : Heap (RcCell MfV) := h

/-- A read after a hint returns what it returned before. -/
theorem mfAdvise_read (h : Heap (RcCell MfV)) (b i : Nat) :
    mfRead (mfAdvise h) b i = mfRead h b i := rfl

end B
