module

public import B.Vec

@[expose] public section

/-!
# B14: `Cell`, the shared byte block (`stdlib/core/cell.nu`)

A `Cell` is `{ ( Shared RawBlock ) blk  s ptr  i bytes }`: a count block
(`rcbox`, `[ owners ][ RawBlock ]`, B3) whose value is the `RawBlock` of the
bytes, plus the block's address and size cached in the handle for the
accessors. `cell_new` / `cell_zero` / `cell_for_native` (`__cell_make`)
allocate the byte block (`raw_block`, `raw_block_zero`), then the count
block with one owner. A size `n ≤ 0` (and an unknown native name, whose
size is `-1`) makes a null cell: no block, zero bytes. `Cell_share` adds an
owner of the same blocks (`shared_clone`). `Cell_drop` (also `cell_free`)
takes one away (`Shared_drop`). The last owner moves the `RawBlock` out,
frees the count block (`rcbox_release`), and the `RawBlock`'s drop frees the
bytes. `cell_size` and `cell_is_null` read the handle's own fields (`bytes`,
and whether `ptr` is 0) and touch no block.
`cell_read_u8` / `cell_write_u8` check the offset against `bytes` and touch
one byte; out of range, the read answers 0 and the write does nothing.
`cell_zero_fill` stores 0 at every offset below `bytes`. `cell_clone` makes
a fresh cell of the same size (`__cell_make n F`) and copies the bytes
across one at a time.

The model runs that code on the provenance heap of `B/Vec.lean`, with one
cell kind for each of the count, the stored `RawBlock` and a byte. The
handles the program holds are a list of count-block ids, one entry per
`Cell` value, as in B3. `Held` ties a handle's cached `ptr` and `bytes` to
the `RawBlock` its count block stores. The invariant `CellInv` asks that
every count block a handle names is live, has its two cells, and has a
count equal to the number of handles naming it. Its `RawBlock` must name a
live block of exactly `bytes > 0` byte cells, and no two count blocks may
share a byte block. Each operation keeps it. As a result:

* a read, a write or a zero fill through a handle the program holds never
  touches a freed block, nor any byte outside its own block (each
  succeeds); an offset outside `[0, bytes)` touches nothing;
* every handle made by a share sees the same bytes: a write through one is
  read back through the other;
* the bytes are freed exactly at the drop of the last handle, together with
  the count block. No handle left names either block, so neither can be
  read, written, shared or dropped again (`cellDrop_then`): no use after
  free, no double free;
* `cell_clone`'s bytes sit in a block of their own, equal to the original's
  when it is made, so writing through either leaves the other unchanged.

The model assumes what `raw_block` now guarantees (`stdlib/core/mem.nu`):
a `RawBlock` of `n > 0` bytes is a block of `n` bytes, never a null pointer
with a size. Out of memory aborts the program first (`nurl_alloc`).
`cellMake` takes the contents of the bytes as an argument `f`: `0` for
`cell_new`, `cell_zero` and `cell_for_native`, and whatever `nurl_alloc`
left there for the cell `cell_clone` copies into.
`cell_ptr` / `cell_ptr_as` hand the address to C (FFI), which is outside
this model.
-/

namespace B

open A1 (upd)

/-- A heap cell of a `Cell`'s blocks: the owner count and the stored
    `RawBlock` (byte block `d` of `n` bytes) of the count block, or one
    byte of the byte block. -/
inductive CellC where
  | cnt (n : Nat)
  | blk (d n : Nat)
  | byte (x : Nat)

/-- A `Cell` value: its count block (`none`: a null cell), and the byte
    block's address and size cached for the accessors. -/
structure CellH where
  rc : Option Nat
  ptr : Nat
  bytes : Nat

/-- `__cell_make n` (`cell_new`, `cell_zero`: `f = 0`): for `n > 0`, the
    byte block holding `f`'s bytes (`raw_block n`), then the count block with
    one owner holding that `RawBlock` (`shared_new`). -/
def cellMake (h : Heap CellC) (n : Int) (f : Nat → Nat) : Heap CellC × CellH :=
  if n ≤ 0 then (h, ⟨none, 0, 0⟩) else
  ({ live := upd (upd h.live h.nid true) (h.nid + 1) true,
     size := upd (upd h.size h.nid n.toNat) (h.nid + 1) 2,
     cell := upd (upd h.cell h.nid (fun i => if i < n.toNat then some (.byte (f i)) else none))
               (h.nid + 1) (fun i => if i = 0 then some (.cnt 1)
                 else if i = 1 then some (.blk h.nid n.toNat) else none),
     nid := h.nid + 2 }, ⟨some (h.nid + 1), h.nid, n.toNat⟩)

/-- `Cell_share c` (`shared_clone`): one more owner of the same blocks. A
    null cell has none to count. -/
def cellShare (h : Heap CellC) (c : CellH) : Option (Heap CellC) :=
  match c.rc with
  | none => some h
  | some p =>
    match h.load p 0 with
    | some (.cnt k) => h.store p 0 (.cnt (k + 1))
    | _ => none

/-- `Cell_drop c` (and `cell_free`): one owner fewer. The last owner moves
    the `RawBlock` out, frees the count block, and the `RawBlock`'s drop
    frees the bytes it names. -/
def cellDrop (h : Heap CellC) (c : CellH) : Option (Heap CellC) :=
  match c.rc with
  | none => some h
  | some p =>
    match h.load p 0 with
    | some (.cnt k) =>
      if k = 1 then
        match h.load p 1 with
        | some (.blk d _) => (h.free p).bind fun h1 => h1.free d
        | _ => none
      else h.store p 0 (.cnt (k - 1))
    | _ => none

/-- `cell_read_u8 c off`: 0 outside `[0, bytes)`, else the byte at `off`. -/
def cellRead (h : Heap CellC) (c : CellH) (off : Int) : Option Nat :=
  if off < 0 ∨ (c.bytes : Int) ≤ off then some 0 else
  match h.load c.ptr off.toNat with
  | some (.byte x) => some x
  | _ => none

/-- `cell_write_u8 c off v`: nothing outside `[0, bytes)`, else the low
    byte of `v` (`& v 255`) stored at `off`. -/
def cellWrite (h : Heap CellC) (c : CellH) (off v : Int) : Option (Heap CellC) :=
  if off < 0 ∨ (c.bytes : Int) ≤ off then some h else
  h.store c.ptr off.toNat (.byte (v % 256).toNat)

/-- `cell_zero_fill`'s loop `~ < i n { = . p i # u 0 = i + i 1 }`, for the
    first `k` offsets. -/
def fillZ (h : Heap CellC) (d : Nat) : Nat → Option (Heap CellC)
  | 0 => some h
  | k + 1 =>
    match fillZ h d k with
    | none => none
    | some h1 => h1.store d k (.byte 0)

/-- `cell_zero_fill c`. -/
def cellZeroFill (h : Heap CellC) (c : CellH) : Option (Heap CellC) :=
  if c.bytes = 0 then some h else fillZ h c.ptr c.bytes

/-- `cell_clone`'s loop `~ < i n { = . dst i . src i  = i + i 1 }`, for the
    first `k` offsets. -/
def copyB (h : Heap CellC) (s d : Nat) : Nat → Option (Heap CellC)
  | 0 => some h
  | k + 1 =>
    match copyB h s d k with
    | none => none
    | some h1 =>
      match h1.load s k with
      | none => none
      | some x => h1.store d k x

/-- `cell_clone c`: a fresh cell of `bytes` bytes (`__cell_make n F`, its
    bytes `f` until copied over), then the bytes copied across. A cell with
    no bytes clones to a null cell. -/
def cellClone (h : Heap CellC) (c : CellH) (f : Nat → Nat) : Option (Heap CellC × CellH) :=
  if c.bytes = 0 then some (h, ⟨none, 0, 0⟩) else
  (copyB (cellMake h c.bytes f).1 c.ptr (cellMake h c.bytes f).2.ptr c.bytes).map
    fun h1 => (h1, (cellMake h c.bytes f).2)

/-- Block `d` is a live block of exactly `n > 0` bytes. -/
def BytesOK (h : Heap CellC) (d n : Nat) : Prop :=
  0 < n ∧ h.live d = true ∧ h.size d = n ∧ ∀ i, i < n → ∃ x, h.cell d i = some (.byte x)

/-- Every count block a handle in `hs` names is live, has its two cells,
    a count equal to the number of handles naming it, and a `RawBlock`
    naming a live block of its bytes; no two count blocks share one. -/
def CellInv (h : Heap CellC) (hs : List Nat) : Prop :=
  (∀ p, p ∈ hs → h.live p = true ∧ h.size p = 2 ∧ h.cell p 0 = some (.cnt (hs.count p)) ∧
    ∃ d n, h.cell p 1 = some (.blk d n) ∧ BytesOK h d n) ∧
  ∀ p q d n m, p ∈ hs → q ∈ hs → h.cell p 1 = some (.blk d n) → h.cell q 1 = some (.blk d m) → p = q

/-- `c` is a handle the program holds: a null cell has no bytes, and any
    other names a count block in `hs` whose `RawBlock` is the block and
    size `c` caches. -/
def Held (h : Heap CellC) (hs : List Nat) (c : CellH) : Prop :=
  (c.rc = none → c.bytes = 0) ∧ ∀ p, c.rc = some p → p ∈ hs ∧ h.cell p 1 = some (.blk c.ptr c.bytes)

/-- A handle stays held while its count block stays in the list and keeps
    its `RawBlock`. -/
theorem held_of {h h' : Heap CellC} {hs hs' : List Nat} {c : CellH} (hc : Held h hs c)
    (hk : ∀ p, c.rc = some p → p ∈ hs' ∧ h'.cell p 1 = h.cell p 1) : Held h' hs' c :=
  ⟨hc.1, fun p hp => ⟨(hk p hp).1, by rw [(hk p hp).2]; exact (hc.2 p hp).2⟩⟩

/-- The bytes of a handle the program holds are a live block of `bytes`
    cells, and no count block in `hs` is that block. -/
theorem held_bytes {h : Heap CellC} {hs : List Nat} {c : CellH} {p : Nat} (hi : CellInv h hs)
    (hc : Held h hs c) (hp : c.rc = some p) : BytesOK h c.ptr c.bytes ∧ c.ptr ∉ hs := by
  obtain ⟨hm, hb⟩ := hc.2 p hp
  obtain ⟨_, _, _, d, n, hdn, hok⟩ := hi.1 p hm
  rw [hb] at hdn
  cases hdn
  refine ⟨hok, fun hin => ?_⟩
  obtain ⟨_, _, h0, _⟩ := hi.1 c.ptr hin
  obtain ⟨x, hx⟩ := hok.2.2.2 0 hok.1
  rw [hx] at h0; cases h0

/-- A step that changes only the cells of a block no count block in `hs`
    is, and leaves every byte cell of it a byte, keeps the invariant. -/
theorem inv_of_bytes {h h' : Heap CellC} {hs : List Nat} {d : Nat} (hi : CellInv h hs) (hd : d ∉ hs)
    (hlive : h'.live = h.live) (hsize : h'.size = h.size) (hoth : ∀ b, b ≠ d → h'.cell b = h.cell b)
    (hby : ∀ i, i < h.size d → (∃ x, h.cell d i = some (.byte x)) → ∃ x, h'.cell d i = some (.byte x)) :
    CellInv h' hs := by
  have hne : ∀ p, p ∈ hs → p ≠ d := fun p hp e => hd (e ▸ hp)
  refine ⟨fun p hp => ?_, fun p q e n m hp hq h1 h2 => ?_⟩
  · obtain ⟨g1, g2, g3, e, n, g4, ⟨g5, g6, g7, g8⟩⟩ := hi.1 p hp
    rw [hlive, hsize, hoth p (hne p hp)]
    refine ⟨g1, g2, g3, e, n, g4, g5, by rw [hlive]; exact g6, by rw [hsize]; exact g7, fun i hin => ?_⟩
    by_cases hed : e = d
    · subst hed; exact hby i (by omega) (g8 i hin)
    · rw [hoth e hed]; exact g8 i hin
  · rw [hoth p (hne p hp)] at h1; rw [hoth q (hne q hq)] at h2
    exact hi.2 p q e n m hp hq h1 h2

/-- What `cellMake` builds for `n > 0`: the byte block at `h.nid`, the
    count block after it. -/
theorem cellMake_pos {h : Heap CellC} {n : Int} {f : Nat → Nat} (hn : ¬n ≤ 0) :
    (cellMake h n f).2 = ⟨some (h.nid + 1), h.nid, n.toNat⟩ ∧
      (∀ b, (cellMake h n f).1.live b = if b = h.nid ∨ b = h.nid + 1 then true else h.live b) ∧
      (∀ b, (cellMake h n f).1.size b =
        if b = h.nid then n.toNat else if b = h.nid + 1 then 2 else h.size b) ∧
      (∀ b, (cellMake h n f).1.cell b =
        if b = h.nid then (fun i => if i < n.toNat then some (.byte (f i)) else none)
        else if b = h.nid + 1 then (fun i => if i = 0 then some (.cnt 1)
          else if i = 1 then some (.blk h.nid n.toNat) else none)
        else h.cell b) ∧
      (cellMake h n f).1.nid = h.nid + 2 := by
  refine ⟨by simp [cellMake, hn], fun b => ?_, fun b => ?_, fun b => ?_, by simp [cellMake, hn]⟩ <;>
    simp only [cellMake, hn, ↓reduceIte, upd] <;>
    by_cases h1 : b = h.nid + 1 <;> by_cases h2 : b = h.nid <;> simp [h1, h2] <;> omega

theorem cellMake_ok {h : Heap CellC} {hs : List Nat} (n : Int) (f : Nat → Nat) (hw : h.WF)
    (hi : CellInv h hs) :
    CellInv (cellMake h n f).1 ((cellMake h n f).2.rc.toList ++ hs) ∧ (cellMake h n f).1.WF ∧
      Held (cellMake h n f).1 ((cellMake h n f).2.rc.toList ++ hs) (cellMake h n f).2 ∧
      (cellMake h n f).2.bytes = n.toNat ∧
      (∀ i, i < n.toNat → (cellMake h n f).1.cell (cellMake h n f).2.ptr i = some (.byte (f i))) ∧
      (∀ p, (cellMake h n f).2.rc = some p → p ∉ hs ∧ (cellMake h n f).2.ptr ≠ p) ∧
      (∀ b, b < h.nid → (cellMake h n f).1.cell b = h.cell b ∧ (cellMake h n f).1.live b = h.live b) ∧
      h.nid ≤ (cellMake h n f).1.nid := by
  by_cases hn : n ≤ 0
  · have e : cellMake h n f = (h, ⟨none, 0, 0⟩) := by simp [cellMake, hn]
    rw [e]
    refine ⟨?_, hw, ?_, ?_, ?_, ?_, fun b _ => ⟨rfl, rfl⟩, Nat.le_refl _⟩
    · simpa [Option.toList] using hi
    · exact ⟨fun _ => rfl, fun p hp => by simp at hp⟩
    · show 0 = n.toNat; omega
    · intro i hi; exact absurd hi (by show ¬i < n.toNat; omega)
    · intro p hp; simp at hp
  · have hlivehs : ∀ b, b ∈ hs → b < h.nid := fun b hb => Nat.lt_of_not_le fun hc => by
      have := (hi.1 b hb).1
      rw [hw b hc] at this; cases this
    have hblk : ∀ p d m, p ∈ hs → h.cell p 1 = some (.blk d m) → d < h.nid := by
      intro p d m hp e
      obtain ⟨_, _, _, d', m', g4, _, g6, _⟩ := hi.1 p hp
      rw [e] at g4; cases g4
      exact Nat.lt_of_not_le fun hc => by rw [hw d hc] at g6; cases g6
    have hn' : 0 < n.toNat := by omega
    obtain ⟨e2, eL, eS, eC, eN⟩ := cellMake_pos (h := h) (f := f) hn
    rw [e2]
    generalize (cellMake h n f).1 = H at eL eS eC eN ⊢
    rw [show (some (h.nid + 1)).toList ++ hs = (h.nid + 1) :: hs from rfl]
    have hold : ∀ b, b < h.nid → H.cell b = h.cell b ∧ H.live b = h.live b ∧ H.size b = h.size b := by
      intro b hb
      rw [eC, eL, eS, ite_eq_right (by omega), ite_eq_right (by omega), ite_eq_right (by omega),
        ite_eq_right (by omega), ite_eq_right (by omega)]
      exact ⟨rfl, rfl, rfl⟩
    have hc1 : H.cell (h.nid + 1) = fun i => if i = 0 then some (.cnt 1)
        else if i = 1 then some (.blk h.nid n.toNat) else none := by
      rw [eC, ite_eq_right (by omega), ite_eq_left rfl]
    have hc0 : H.cell h.nid = fun i => if i < n.toNat then some (.byte (f i)) else none := by
      rw [eC, ite_eq_left rfl]
    have hnin : h.nid + 1 ∉ hs := fun hm => by have := hlivehs _ hm; omega
    refine ⟨⟨fun p hp => ?_, fun p q d m k hp hq h1 h2 => ?_⟩, fun b hb => ?_,
      ⟨(fun e => by cases e), fun p hp => ?_⟩, ?_, fun i hin => ?_, fun p hp => ?_,
      fun b hb => ⟨(hold b hb).1, (hold b hb).2.1⟩, by omega⟩
    · rcases List.mem_cons.mp hp with rfl | hp
      · refine ⟨by rw [eL]; simp, by rw [eS, ite_eq_right (by omega), ite_eq_left rfl], ?_,
          h.nid, n.toNat, by rw [hc1]; simp, hn', by rw [eL]; simp, by rw [eS, ite_eq_left rfl],
          fun i hin => ⟨f i, by rw [hc0]; simp [hin]⟩⟩
        rw [hc1]; simp [List.count_eq_zero_of_not_mem hnin]
      · have hlt := hlivehs p hp
        obtain ⟨g1, g2, g3, d, m, g4, g5, g6, g7, g8⟩ := hi.1 p hp
        have hdlt := hblk p d m hp g4
        obtain ⟨c1, l1, s1⟩ := hold p hlt
        obtain ⟨c2, l2, s2⟩ := hold d hdlt
        refine ⟨by rw [l1]; exact g1, by rw [s1]; exact g2, ?_, d, m, by rw [c1]; exact g4, g5,
          by rw [l2]; exact g6, by rw [s2]; exact g7, fun i hin => by rw [c2]; exact g8 i hin⟩
        rw [c1, g3, List.count_cons]; simp; omega
    · rcases List.mem_cons.mp hp with rfl | hp <;> rcases List.mem_cons.mp hq with rfl | hq
      · rfl
      · rw [hc1] at h1; simp at h1
        have := hblk q d k hq (by rw [← (hold q (hlivehs q hq)).1]; exact h2); omega
      · rw [hc1] at h2; simp at h2
        have := hblk p d m hp (by rw [← (hold p (hlivehs p hp)).1]; exact h1); omega
      · rw [(hold p (hlivehs p hp)).1] at h1; rw [(hold q (hlivehs q hq)).1] at h2
        exact hi.2 p q d m k hp hq h1 h2
    · rw [eN] at hb; rw [eL, ite_eq_right (by omega)]; exact hw b (by omega)
    · simp at hp; subst hp
      exact ⟨by simp, by rw [hc1]; simp⟩
    · rfl
    · show H.cell h.nid i = _; rw [hc0]; simp [hin]
    · have hq' : h.nid + 1 = p := Option.some.inj hp
      subst hq'
      exact ⟨hnin, show h.nid ≠ h.nid + 1 by omega⟩

/-- A read through a handle the program holds succeeds: inside `[0,
    bytes)` it is the byte at `off` in the handle's own block, outside it
    is 0. -/
theorem cellRead_ok {h : Heap CellC} {hs : List Nat} {c : CellH} (hi : CellInv h hs) (hc : Held h hs c)
    (off : Int) :
    ∃ x, cellRead h c off = some x ∧
      (0 ≤ off ∧ off < c.bytes → h.cell c.ptr off.toNat = some (.byte x)) ∧
      (off < 0 ∨ (c.bytes : Int) ≤ off → x = 0) := by
  by_cases hr : off < 0 ∨ (c.bytes : Int) ≤ off
  · exact ⟨0, by simp [cellRead, hr], fun h1 => by omega, fun _ => rfl⟩
  · cases hp : c.rc with
    | none => have := hc.1 hp; omega
    | some p =>
      obtain ⟨⟨_, hl, hsz, hby⟩, _⟩ := held_bytes hi hc hp
      obtain ⟨x, hx⟩ := hby off.toNat (by omega)
      refine ⟨x, ?_, fun _ => hx, fun e => absurd e hr⟩
      simp only [cellRead, ite_eq_right hr, Heap.load, hl, true_and]
      rw [ite_eq_left (by omega), hx]

/-- A write through a handle the program holds succeeds. Inside `[0,
    bytes)` it stores the low byte of `v` at `off` in the handle's own
    block and changes no other block; outside it changes nothing. -/
theorem cellWrite_ok {h : Heap CellC} {hs : List Nat} {c : CellH} (hw : h.WF) (hi : CellInv h hs)
    (hc : Held h hs c) (off v : Int) :
    ∃ h', cellWrite h c off v = some h' ∧ CellInv h' hs ∧ h'.WF ∧ h'.live = h.live ∧ h'.nid = h.nid ∧
      (∀ b, b ≠ c.ptr → h'.cell b = h.cell b) ∧ (∀ p, p ∈ hs → h'.cell p = h.cell p) ∧
      (0 ≤ off ∧ off < c.bytes → h'.cell c.ptr off.toNat = some (.byte (v % 256).toNat) ∧
        ∀ i, i ≠ off.toNat → h'.cell c.ptr i = h.cell c.ptr i) ∧
      (off < 0 ∨ (c.bytes : Int) ≤ off → h' = h) := by
  by_cases hr : off < 0 ∨ (c.bytes : Int) ≤ off
  · exact ⟨h, by simp [cellWrite, hr], hi, hw, rfl, rfl, fun _ _ => rfl, fun _ _ => rfl,
      fun h1 => by omega, fun _ => rfl⟩
  · cases hp : c.rc with
    | none => have := hc.1 hp; omega
    | some p =>
      obtain ⟨⟨_, hl, hsz, hby⟩, hnin⟩ := held_bytes hi hc hp
      have hin : h.live c.ptr = true ∧ off.toNat < h.size c.ptr := ⟨hl, by omega⟩
      refine ⟨{ h with cell := upd h.cell c.ptr (upd (h.cell c.ptr) off.toNat
          (some (.byte (v % 256).toNat))) }, ?_, ?_, fun b hb => hw b hb, rfl, rfl,
        fun b hb => ?_, fun q hq => ?_, fun _ => ⟨by simp [upd], fun i hi => ?_⟩, fun e => absurd e hr⟩
      · simp only [cellWrite, ite_eq_right hr, Heap.store, hin, and_self, ↓reduceIte]
      · refine inv_of_bytes hi hnin rfl rfl (fun b hb => ?_) (fun i _ hx => ?_)
        · show (upd h.cell c.ptr _) b = h.cell b; simp only [upd, ite_eq_right hb]
        · show ∃ x, (upd h.cell c.ptr _) c.ptr i = _
          simp only [upd, ↓reduceIte]
          by_cases hio : i = off.toNat
          · rw [ite_eq_left hio]; exact ⟨_, rfl⟩
          · rw [ite_eq_right hio]; exact hx
      · show (upd h.cell c.ptr _) b = h.cell b; simp only [upd, ite_eq_right hb]
      · have hq' : q ≠ c.ptr := fun e => hnin (e ▸ hq)
        show (upd h.cell c.ptr _) q = h.cell q; simp only [upd, ite_eq_right hq']
      · show (upd h.cell c.ptr _) c.ptr i = _; simp only [upd, ↓reduceIte, ite_eq_right hi]

theorem fillZ_ok {d : Nat} : ∀ (k : Nat) (h : Heap CellC), h.live d = true → k ≤ h.size d →
    ∃ h', fillZ h d k = some h' ∧ h'.live = h.live ∧ h'.size = h.size ∧ h'.nid = h.nid ∧
      (∀ b, b ≠ d → h'.cell b = h.cell b) ∧
      ∀ i, h'.cell d i = if i < k then some (.byte 0) else h.cell d i := by
  intro k
  induction k with
  | zero =>
    intro h _ _
    exact ⟨h, rfl, rfl, rfl, rfl, fun _ _ => rfl, fun i => by rw [ite_eq_right (by omega)]⟩
  | succ k ih =>
    intro h hl hk
    obtain ⟨h1, e1, hlv, hsz, hn, hoth, hcell⟩ := ih h hl (by omega)
    have hin : h1.live d = true ∧ k < h1.size d := ⟨by rw [hlv]; exact hl, by rw [hsz]; omega⟩
    refine ⟨{ h1 with cell := upd h1.cell d (upd (h1.cell d) k (some (.byte 0))) }, ?_, hlv, hsz, hn,
      fun b hb => ?_, fun i => ?_⟩
    · simp only [fillZ, e1, Heap.store, hin, and_self, ↓reduceIte]
    · show (upd h1.cell d _) b = h.cell b; simp only [upd, ite_eq_right hb]; exact hoth b hb
    · show (upd h1.cell d _) d i = _
      simp only [upd, ↓reduceIte]
      by_cases hik : i = k
      · rw [ite_eq_left hik, ite_eq_left (by omega)]
      · rw [ite_eq_right hik, hcell i]
        by_cases hlt : i < k
        · rw [ite_eq_left hlt, ite_eq_left (by omega)]
        · rw [ite_eq_right hlt, ite_eq_right (by omega)]

/-- A zero fill through a handle the program holds succeeds. Every byte
    of the handle's own block reads 0 after it, and no other block
    changes. -/
theorem cellZeroFill_ok {h : Heap CellC} {hs : List Nat} {c : CellH} (hw : h.WF) (hi : CellInv h hs)
    (hc : Held h hs c) :
    ∃ h', cellZeroFill h c = some h' ∧ CellInv h' hs ∧ h'.WF ∧ h'.live = h.live ∧ h'.nid = h.nid ∧
      (∀ b, b ≠ c.ptr → h'.cell b = h.cell b) ∧ (∀ p, p ∈ hs → h'.cell p = h.cell p) ∧
      ∀ i, i < c.bytes → h'.cell c.ptr i = some (.byte 0) := by
  by_cases h0 : c.bytes = 0
  · exact ⟨h, by simp [cellZeroFill, h0], hi, hw, rfl, rfl, fun _ _ => rfl, fun _ _ => rfl,
      fun i hi => by omega⟩
  · cases hp : c.rc with
    | none => exact absurd (hc.1 hp) h0
    | some p =>
      obtain ⟨⟨_, hl, hsz, hby⟩, hnin⟩ := held_bytes hi hc hp
      obtain ⟨h', e, hlv, hsz', hn, hoth, hcell⟩ := fillZ_ok c.bytes h hl (by omega)
      refine ⟨h', by simp only [cellZeroFill, ite_eq_right h0]; exact e, ?_, fun b hb => by rw [hlv]; exact hw b (by
        rw [← hn]; exact hb), hlv, hn, hoth, fun q hq => hoth q (fun e => hnin (e ▸ hq)),
        fun i hin => by rw [hcell i, ite_eq_left hin]⟩
      refine inv_of_bytes hi hnin hlv hsz' hoth (fun i hi' _ => ?_)
      rw [hcell i, ite_eq_left (by omega)]; exact ⟨0, rfl⟩

/-- The byte block of a count block in `hs` is not itself a count block
    in `hs`: its first cell is a byte, theirs a count. -/
theorem blk_not_cnt {h : Heap CellC} {hs : List Nat} {p q e n : Nat} (hi : CellInv h hs) (hp : p ∈ hs)
    (hq : q ∈ hs) (he : h.cell p 1 = some (.blk e n)) : e ≠ q := by
  intro eq; subst eq
  obtain ⟨_, _, _, d, m, g4, g5, _, _, g8⟩ := hi.1 p hp
  rw [he] at g4; cases g4
  obtain ⟨x, hx⟩ := g8 0 g5
  obtain ⟨_, _, h0, _⟩ := hi.1 e hq
  rw [hx] at h0; cases h0

/-- A step that only sets the count of count block `p` keeps the
    invariant for a list that names the same blocks and counts `p`'s
    owners as the new count. -/
theorem inv_of_count {h : Heap CellC} {hs hs' : List Nat} {p k : Nat} (hi : CellInv h hs) (hp : p ∈ hs)
    (hmem : ∀ b, b ∈ hs' → b ∈ hs) (hcount : ∀ b, b ≠ p → hs'.count b = hs.count b)
    (hk : hs'.count p = k) :
    CellInv { h with cell := upd h.cell p (upd (h.cell p) 0 (some (.cnt k))) } hs' := by
  have h1 : ∀ b, (upd h.cell p (upd (h.cell p) 0 (some (CellC.cnt k)))) b 1 = h.cell b 1 := by
    intro b; by_cases hb : b = p
    · subst hb; simp [upd]
    · simp [upd, hb]
  have hb' : ∀ b, b ≠ p → (upd h.cell p (upd (h.cell p) 0 (some (CellC.cnt k)))) b = h.cell b :=
    fun b hb => by simp only [upd, ite_eq_right hb]
  refine ⟨fun b hb => ?_, fun q r e n m hq hr e1 e2 => ?_⟩
  · have hbh := hmem b hb
    obtain ⟨g1, g2, g3, e, n, g4, g5, g6, g7, g8⟩ := hi.1 b hbh
    have hep : e ≠ p := blk_not_cnt hi hbh hp g4
    refine ⟨g1, g2, ?_, e, n, by show (upd h.cell p _) b 1 = _; rw [h1]; exact g4, g5, g6, g7, fun i hin => by
      show ∃ x, (upd h.cell p _) e i = _; rw [hb' e hep]; exact g8 i hin⟩
    show (upd h.cell p _) b 0 = _
    by_cases hbp : b = p
    · subst hbp; simp [upd, hk]
    · rw [hb' b hbp, g3, hcount b hbp]
  · change (upd h.cell p _) q 1 = _ at e1; change (upd h.cell p _) r 1 = _ at e2
    rw [h1] at e1 e2; exact hi.2 q r e n m (hmem q hq) (hmem r hr) e1 e2

/-- A share through a handle the program holds succeeds. The new handle
    names the same blocks, so it reads and writes the same bytes; only the
    count changes. -/
theorem cellShare_ok {h : Heap CellC} {hs : List Nat} {c : CellH} (hw : h.WF) (hi : CellInv h hs)
    (hc : Held h hs c) :
    ∃ h', cellShare h c = some h' ∧ CellInv h' (c.rc.toList ++ hs) ∧ h'.WF ∧ h'.live = h.live ∧
      h'.nid = h.nid ∧ Held h' (c.rc.toList ++ hs) c ∧
      (∀ b, b ∉ c.rc.toList → h'.cell b = h.cell b) ∧ ∀ b, h'.cell b 1 = h.cell b 1 := by
  cases hp : c.rc with
  | none =>
    refine ⟨h, by simp [cellShare, hp], by simpa using hi, hw, rfl, rfl, ?_, fun _ _ => rfl, fun _ => rfl⟩
    exact held_of hc (fun p e => by rw [hp] at e; cases e)
  | some p =>
    have hm := (hc.2 p hp).1
    obtain ⟨hl, hsz, hcnt, -⟩ := hi.1 p hm
    have hload : h.load p 0 = some (.cnt (hs.count p)) := by
      simp only [Heap.load, hl, hsz, true_and]; rw [ite_eq_left (by omega)]; exact hcnt
    have hin : h.live p = true ∧ 0 < h.size p := ⟨hl, by omega⟩
    have h1 : ∀ b, (upd h.cell p (upd (h.cell p) 0 (some (CellC.cnt (hs.count p + 1))))) b 1 = h.cell b 1 := by
      intro b; by_cases hb : b = p
      · subst hb; simp [upd]
      · simp [upd, hb]
    refine ⟨{ h with cell := upd h.cell p (upd (h.cell p) 0 (some (.cnt (hs.count p + 1)))) }, ?_,
      ?_, fun b hb => hw b hb, rfl, rfl, ?_, fun b hb => ?_, h1⟩
    · simp only [cellShare, hp, hload, Heap.store, hin, and_self, ↓reduceIte]
    · simp only [Option.toList, List.cons_append, List.nil_append]
      exact inv_of_count hi hm (fun b hb => by simp at hb; rcases hb with rfl | hb; exact hm; exact hb)
        (fun b hb => by simp [Ne.symm hb]) (by simp)
    · exact held_of hc (fun q e => by
        rw [hp] at e; cases e
        exact ⟨by simp, h1 _⟩)
    · have hbp : b ≠ p := fun e => hb (by simp [e])
      show (upd h.cell p _) b = h.cell b; simp only [upd, ite_eq_right hbp]

/-- A drop through a handle the program holds succeeds. For the last
    handle on its blocks it frees both the count block and the bytes, and
    no handle left names either. Otherwise only the count drops. Either
    way the invariant holds for the handles left, and no cell of any block
    changes but the count. -/
theorem cellDrop_ok {h : Heap CellC} {hs : List Nat} {c : CellH} {p : Nat} (hw : h.WF) (hi : CellInv h hs)
    (hc : Held h hs c) (hp : c.rc = some p) :
    ∃ h', cellDrop h c = some h' ∧ CellInv h' (hs.erase p) ∧ h'.WF ∧ h'.nid = h.nid ∧
      (∀ b, b ≠ p → h'.cell b = h.cell b) ∧ (∀ b, h'.cell b 1 = h.cell b 1) ∧
      (∀ b, b ≠ p → b ≠ c.ptr → h'.live b = h.live b) ∧
      (hs.count p = 1 → h'.live p = false ∧ h'.live c.ptr = false ∧ p ∉ hs.erase p ∧
        ∀ q e n, q ∈ hs.erase p → h'.cell q 1 = some (.blk e n) → e ≠ c.ptr) ∧
      (hs.count p ≠ 1 → h'.live = h.live) := by
  obtain ⟨hm, hblk⟩ := hc.2 p hp
  obtain ⟨hl, hsz, hcnt, -⟩ := hi.1 p hm
  obtain ⟨⟨hn0, hdl, hdsz, hby⟩, hdnin⟩ := held_bytes hi hc hp
  have hdp : c.ptr ≠ p := fun e => hdnin (e ▸ hm)
  have hload : h.load p 0 = some (.cnt (hs.count p)) := by
    simp only [Heap.load, hl, hsz, true_and]; rw [ite_eq_left (by omega)]; exact hcnt
  by_cases h1 : hs.count p = 1
  · have hload1 : h.load p 1 = some (.blk c.ptr c.bytes) := by
      simp only [Heap.load, hl, hsz, true_and]; rw [ite_eq_left (by omega)]; exact hblk
    have hnot : p ∉ hs.erase p := by
      intro hm'
      have := List.count_pos_iff.mpr hm'
      rw [List.count_erase_self] at this; omega
    have hlv : ∀ b, (upd (upd h.live p false) c.ptr false) b = if b = p ∨ b = c.ptr then false else h.live b := by
      intro b; simp only [upd]
      by_cases hb1 : b = c.ptr
      · simp [hb1]
      · by_cases hb2 : b = p <;> simp [hb1, hb2]
    refine ⟨{ h with live := upd (upd h.live p false) c.ptr false }, ?_, ⟨fun b hb => ?_,
      fun q r e n m hq hr e1 e2 => hi.2 q r e n m (List.mem_of_mem_erase hq) (List.mem_of_mem_erase hr) e1 e2⟩,
      fun b hb => ?_, rfl, fun _ _ => rfl, fun _ => rfl, fun b hb1 hb2 => ?_, fun _ => ⟨?_, ?_, hnot, ?_⟩,
      fun e => absurd h1 e⟩
    · have hfree1 : h.free p = some { h with live := upd h.live p false } := by simp [Heap.free, hl]
      have hfree2 : ({ h with live := upd h.live p false } : Heap CellC).free c.ptr =
          some { h with live := upd (upd h.live p false) c.ptr false } := by
        simp only [Heap.free]; rw [ite_eq_left (by simp only [upd, ite_eq_right hdp]; exact hdl)]
      simp only [cellDrop, hp, hload, h1, ↓reduceIte, hload1, hfree1, Option.bind_some, hfree2]
    · have hbp : b ≠ p := fun e => hnot (e ▸ hb)
      have hb' : b ∈ hs := List.mem_of_mem_erase hb
      obtain ⟨g1, g2, g3, e, n, g4, g5, g6, g7, g8⟩ := hi.1 b hb'
      have hbd : b ≠ c.ptr := fun eq => hdnin (eq ▸ hb')
      have hep : e ≠ p := blk_not_cnt hi hb' hm g4
      have hed : e ≠ c.ptr := fun eq => hbp (hi.2 b p e n c.bytes hb' hm g4 (by rw [hblk, eq]))
      refine ⟨?_, g2, ?_, e, n, g4, g5, ?_, g7, g8⟩
      · show (upd (upd h.live p false) c.ptr false) b = true; rw [hlv b, ite_eq_right (fun hh => hh.elim hbp hbd)]; exact g1
      · rw [g3, List.count_erase_of_ne hbp]
      · show (upd (upd h.live p false) c.ptr false) e = true; rw [hlv e, ite_eq_right (fun hh => hh.elim hep hed)]; exact g6
    · show (upd (upd h.live p false) c.ptr false) b = false
      rw [hlv b]; split
      · rfl
      · exact hw b hb
    · show (upd (upd h.live p false) c.ptr false) b = h.live b; rw [hlv b, ite_eq_right (fun hh => hh.elim hb1 hb2)]
    · show (upd (upd h.live p false) c.ptr false) p = false; rw [hlv p, ite_eq_left (Or.inl rfl)]
    · show (upd (upd h.live p false) c.ptr false) c.ptr = false; rw [hlv c.ptr, ite_eq_left (Or.inr rfl)]
    · intro q e n hq e1 eq
      have hqp : q ≠ p := fun e => hnot (e ▸ hq)
      exact hqp (hi.2 q p e n c.bytes (List.mem_of_mem_erase hq) hm e1 (by rw [hblk, eq]))
  · have hin : h.live p = true ∧ 0 < h.size p := ⟨hl, by omega⟩
    have hpos : 0 < hs.count p := List.count_pos_iff.mpr hm
    have h1' : ∀ b, (upd h.cell p (upd (h.cell p) 0 (some (CellC.cnt (hs.count p - 1))))) b 1 = h.cell b 1 := by
      intro b; by_cases hb : b = p
      · subst hb; simp [upd]
      · simp [upd, hb]
    refine ⟨{ h with cell := upd h.cell p (upd (h.cell p) 0 (some (.cnt (hs.count p - 1)))) }, ?_,
      inv_of_count hi hm (fun b hb => List.mem_of_mem_erase hb) (fun b hb => List.count_erase_of_ne hb)
        (by rw [List.count_erase_self]),
      fun b hb => hw b hb, rfl, fun b hb => by show (upd h.cell p _) b = _; simp only [upd, ite_eq_right hb],
      h1', fun _ _ _ => rfl, fun e => absurd e h1, fun _ => rfl⟩
    simp only [cellDrop, hp, hload, h1, ↓reduceIte, Heap.store, hin, and_self]

/-- After the last handle's drop, neither block can be read, written,
    shared or dropped again through that handle: the heap refuses each
    step on a freed block. -/
theorem cellDrop_then {h h' : Heap CellC} {hs : List Nat} {c : CellH} {p : Nat} (hw : h.WF)
    (hi : CellInv h hs) (hc : Held h hs c) (hp : c.rc = some p) (hlast : hs.count p = 1)
    (e : cellDrop h c = some h') (off v : Int) (hoff : 0 ≤ off ∧ off < c.bytes) :
    cellRead h' c off = none ∧ cellWrite h' c off v = none ∧ cellShare h' c = none ∧ cellDrop h' c = none := by
  obtain ⟨h'', e', -, -, -, -, -, -, hl, -⟩ := cellDrop_ok hw hi hc hp
  rw [e] at e'; cases e'
  obtain ⟨hlp, hld, -⟩ := hl hlast
  have hr : ¬(off < 0 ∨ (c.bytes : Int) ≤ off) := by omega
  have l1 : h'.load c.ptr off.toNat = none := by simp [Heap.load, hld]
  have l2 : h'.load p 0 = none := by simp [Heap.load, hlp]
  refine ⟨?_, ?_, ?_, ?_⟩
  · simp [cellRead, hr, l1]
  · simp [cellWrite, hr, Heap.store, hld]
  · simp [cellShare, hp, l2]
  · simp [cellDrop, hp, l2]

theorem copyB_ok {s d : Nat} (hsd : s ≠ d) : ∀ (k : Nat) (h : Heap CellC), h.live s = true →
    h.live d = true → k ≤ h.size s → k ≤ h.size d → (∀ i, i < k → (h.cell s i).isSome) →
    ∃ h', copyB h s d k = some h' ∧ h'.live = h.live ∧ h'.size = h.size ∧ h'.nid = h.nid ∧
      (∀ b, b ≠ d → h'.cell b = h.cell b) ∧
      ∀ i, h'.cell d i = if i < k then h.cell s i else h.cell d i := by
  intro k
  induction k with
  | zero =>
    intro h _ _ _ _ _
    exact ⟨h, rfl, rfl, rfl, rfl, fun _ _ => rfl, fun i => by rw [ite_eq_right (by omega)]⟩
  | succ k ih =>
    intro h hls hld hks hkd hsome
    obtain ⟨h1, e1, hlv, hsz, hn, hoth, hcell⟩ := ih h hls hld (by omega) (by omega)
      (fun i hi => hsome i (by omega))
    obtain ⟨x, hx⟩ := Option.isSome_iff_exists.mp (hsome k (by omega))
    have hload : h1.load s k = some x := by
      simp only [Heap.load, hlv, hls, hsz, true_and]; rw [ite_eq_left (by omega), hoth s hsd]; exact hx
    have hin : h1.live d = true ∧ k < h1.size d := ⟨by rw [hlv]; exact hld, by rw [hsz]; omega⟩
    refine ⟨{ h1 with cell := upd h1.cell d (upd (h1.cell d) k (some x)) }, ?_, hlv, hsz, hn,
      fun b hb => ?_, fun i => ?_⟩
    · simp only [copyB, e1, hload, Heap.store, hin, and_self, ↓reduceIte]
    · show (upd h1.cell d _) b = h.cell b; simp only [upd, ite_eq_right hb]; exact hoth b hb
    · show (upd h1.cell d _) d i = _
      simp only [upd, ↓reduceIte]
      by_cases hik : i = k
      · subst hik; rw [ite_eq_left rfl, ite_eq_left (by omega), hx]
      · rw [ite_eq_right hik, hcell i]
        by_cases hlt : i < k
        · rw [ite_eq_left hlt, ite_eq_left (by omega)]
        · rw [ite_eq_right hlt, ite_eq_right (by omega)]

/-- A clone through a handle the program holds succeeds. The copy names
    blocks of its own, neither of them the original's, and holds the
    original's bytes; the original's blocks are unchanged. -/
theorem cellClone_ok {h : Heap CellC} {hs : List Nat} {c : CellH} (f : Nat → Nat) (hw : h.WF)
    (hi : CellInv h hs) (hc : Held h hs c) :
    ∃ h' c', cellClone h c f = some (h', c') ∧ CellInv h' (c'.rc.toList ++ hs) ∧ h'.WF ∧
      Held h' (c'.rc.toList ++ hs) c' ∧ c'.bytes = c.bytes ∧
      (∀ q, c'.rc = some q → q ∉ hs ∧ c'.ptr ≠ c.ptr ∧ c'.ptr ≠ q) ∧
      (∀ i, i < c.bytes → h'.cell c'.ptr i = h.cell c.ptr i) ∧
      ∀ b, b < h.nid → h'.cell b = h.cell b ∧ h'.live b = h.live b := by
  by_cases h0 : c.bytes = 0
  · refine ⟨h, ⟨none, 0, 0⟩, ?_, ?_, hw, ?_, ?_, ?_, ?_, fun _ _ => ⟨rfl, rfl⟩⟩
    · simp [cellClone, h0]
    · simpa [Option.toList] using hi
    · exact ⟨fun _ => rfl, fun p e => by simp at e⟩
    · exact h0.symm
    · intro q e; simp at e
    · intro i hi; omega
  · cases hp : c.rc with
    | none => exact absurd (hc.1 hp) h0
    | some p =>
      obtain ⟨⟨hn0, hdl, hdsz, hby⟩, hdnin⟩ := held_bytes hi hc hp
      have hdlt : c.ptr < h.nid := Nat.lt_of_not_le fun hcon => by
        rw [hw c.ptr hcon] at hdl; cases hdl
      have hn : ¬((c.bytes : Int) ≤ 0) := by omega
      have htn : (c.bytes : Int).toNat = c.bytes := by omega
      obtain ⟨hinv, hwf, hheld, hbytes, hfresh, hq, hrest, hnid⟩ := cellMake_ok (c.bytes : Int) f hw hi
      obtain ⟨e2', eL, eS, -, -⟩ := cellMake_pos (h := h) (f := f) hn
      have hrc : (cellMake h c.bytes f).2 = ⟨some (h.nid + 1), h.nid, c.bytes⟩ := by rw [e2', htn]
      have hl1 : (cellMake h c.bytes f).1.live c.ptr = true := by rw [(hrest c.ptr hdlt).2]; exact hdl
      have hld : (cellMake h c.bytes f).1.live h.nid = true := by rw [eL]; simp
      have hsd : (cellMake h c.bytes f).1.size h.nid = c.bytes := by rw [eS, ite_eq_left rfl, htn]
      have hss : (cellMake h c.bytes f).1.size c.ptr = c.bytes := by
        rw [eS, ite_eq_right (by omega), ite_eq_right (by omega)]; exact hdsz
      have hne : c.ptr ≠ h.nid := by omega
      obtain ⟨h2, e2, hlv, hsz, hn2, hoth, hcell⟩ := copyB_ok hne c.bytes (cellMake h c.bytes f).1 hl1 hld
        (by omega) (by omega) (fun i hin => by
          rw [(hrest c.ptr hdlt).1]; obtain ⟨x, hx⟩ := hby i hin; simp [hx])
      rw [hrc] at hinv hheld hq hfresh
      refine ⟨h2, ⟨some (h.nid + 1), h.nid, c.bytes⟩, ?_, ?_, ?_, ?_, rfl, fun q e => ?_, fun i hin => ?_,
        fun b hb => ⟨?_, ?_⟩⟩
      · simp only [cellClone, h0, ↓reduceIte, hrc, e2, Option.map_some]
      · refine inv_of_bytes hinv (fun hm => ?_) hlv hsz hoth (fun i hi' _ => ?_)
        · rcases List.mem_cons.mp (show h.nid ∈ (h.nid + 1) :: hs from hm) with hm | hm
          · omega
          · exact absurd (hi.1 _ hm).1 (by rw [hw _ (Nat.le_refl _)]; simp)
        · rw [hcell i, ite_eq_left (by rw [hsd] at hi'; exact hi'), (hrest c.ptr hdlt).1]; exact hby i (by
            rw [hsd] at hi'; exact hi')
      · intro b hb; rw [hlv]; exact hwf b (by rw [← hn2]; exact hb)
      · refine held_of hheld (fun q e => ⟨(hheld.2 q e).1, ?_⟩)
        have hq' : h.nid + 1 = q := Option.some.inj e
        rw [hoth q (by omega)]
      · have hq' : h.nid + 1 = q := Option.some.inj e
        subst hq'
        exact ⟨(hq _ rfl).1, Ne.symm hne, show h.nid ≠ h.nid + 1 by omega⟩
      · rw [hcell i, ite_eq_left hin, (hrest c.ptr hdlt).1]
      · rw [hoth b (by omega)]; exact (hrest b hb).1
      · rw [hlv]; exact (hrest b hb).2

end B
