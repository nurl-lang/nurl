module

public import B.Vec

@[expose] public section

/-!
# The drops `main` ends with

When `main` returns, the process gives all its memory back. A drop there that
can do nothing but release memory leaves the elements of a `Vec` to that (the
runtime's `nurl__vec_drop_elems`; nurlc marks the drops, "The drops main ends
with"): the blocks the elements own are not freed, nor are the buffer and the
control block of a `Vec` whose elements own any. Below, `elems` are the
blocks a drop leaves and `own` those it frees.

So the binary of an accepted program can end with blocks live that the
program's drops, as A2 runs them, release (`A2.no_leak_end`). What this file
says is that nothing else is different. If the drop in full goes through, so
does the one that leaves the elements (`exitDrop_ok`), and after it every
block that is live after the full one is live, with the same cells: what is
left of the run, the other drops of `main` among them, reads the same and can
free and store all it could (`exitDrop_load`, `exitDrop_later`). The blocks
left are exactly `elems` (`exitDrop_left`).

That a drop is one of those (that it releases memory and does nothing else a
program can see) is nurlc's reading of the module it wrote. It is not proved
here, and the mark is not there under a sanitizer, `-g` or Valgrind, where a
block left live is what is looked for.
-/

namespace B

open A1 (upd)

variable {α : Type}

/-- The blocks `bs` freed one after the other; `none` where one is not live
    (freed twice, or never allocated). -/
def releaseAll (h : Heap α) : List Nat → Option (Heap α)
  | [] => some h
  | b :: bs => (h.free b).bind fun h1 => releaseAll h1 bs

/-- A container's drop: the blocks `elems`, which `main`'s last drop leaves, then
    the others. -/
def fullDrop (h : Heap α) (elems own : List Nat) : Option (Heap α) :=
  releaseAll h (elems ++ own)

/-- The drop `main` ends with: the others only. -/
def exitDrop (h : Heap α) (own : List Nat) : Option (Heap α) := releaseAll h own

/-- `h2` is `h1` with, maybe, more blocks live: the same cells, sizes and
    next id. -/
def More (h1 h2 : Heap α) : Prop :=
  h2.cell = h1.cell ∧ h2.size = h1.size ∧ h2.nid = h1.nid ∧
  ∀ b, h1.live b = true → h2.live b = true

theorem More.free {h1 h2 h1' : Heap α} {b : Nat} (hm : More h1 h2) (hf : h1.free b = some h1') :
    ∃ h2', h2.free b = some h2' ∧ More h1' h2' := by
  obtain ⟨hc, hs, hn, hl⟩ := hm
  unfold Heap.free at hf
  by_cases hb : h1.live b = true
  · rw [ite_eq_left hb] at hf
    injection hf with hf; subst hf
    refine ⟨{ h2 with live := upd h2.live b false },
      by unfold Heap.free; rw [ite_eq_left (hl b hb)], hc, hs, hn, fun c hc' => ?_⟩
    simp only [upd] at hc' ⊢
    by_cases e : c = b
    · rw [ite_eq_left e] at hc'; cases hc'
    · rw [ite_eq_right e] at hc' ⊢; exact hl c hc'
  · rw [ite_eq_right hb] at hf; cases hf

theorem More.releaseAll {h1 h2 h1' : Heap α} : ∀ (bs : List Nat) (_ : More h1 h2),
    releaseAll h1 bs = some h1' → ∃ h2', releaseAll h2 bs = some h2' ∧ More h1' h2'
  | [], hm, he => by simp only [B.releaseAll] at he; injection he with he; subst he; exact ⟨h2, rfl, hm⟩
  | b :: bs, hm, he => by
    simp only [B.releaseAll] at he ⊢
    cases hf : h1.free b with
    | none => rw [hf] at he; cases he
    | some h3 =>
      rw [hf] at he
      obtain ⟨h4, hf4, hm4⟩ := hm.free hf
      rw [hf4]
      exact More.releaseAll bs hm4 he

/-- What a run of frees leaves: those blocks not live, every other as it was,
    and no cell or size changed. Each was live. -/
theorem releaseAll_ok {h h' : Heap α} : ∀ (bs : List Nat), releaseAll h bs = some h' →
    h'.cell = h.cell ∧ h'.size = h.size ∧ h'.nid = h.nid ∧
    (∀ b, b ∈ bs → h.live b = true ∧ h'.live b = false) ∧ ∀ b, b ∉ bs → h'.live b = h.live b
  | [], he => by simp only [releaseAll] at he; injection he with he; subst he; simp
  | b :: bs, he => by
    simp only [releaseAll] at he
    cases hf : h.free b with
    | none => rw [hf] at he; cases he
    | some h1 =>
      rw [hf] at he
      obtain ⟨hc, hs, hn, hin, hout⟩ := releaseAll_ok (h := h1) bs he
      unfold Heap.free at hf
      by_cases hb : h.live b = true
      · rw [ite_eq_left hb] at hf
        injection hf with hf; subst hf
        have hl1 : ∀ c, (upd h.live b false) c = true → c ≠ b ∧ h.live c = true := fun c hc' => by
          simp only [upd] at hc'
          by_cases e : c = b
          · rw [ite_eq_left e] at hc'; cases hc'
          · rw [ite_eq_right e] at hc'; exact ⟨e, hc'⟩
        have hbn : b ∉ bs := fun hm => (hl1 b (hin b hm).1).1 rfl
        refine ⟨hc, hs, hn, fun c hm => ?_, fun c hm => ?_⟩
        · rcases List.mem_cons.mp hm with e | hm
          · subst e; exact ⟨hb, by rw [hout c hbn]; simp [upd]⟩
          · exact ⟨(hl1 c (hin c hm).1).2, (hin c hm).2⟩
        · have h1 : c ≠ b := fun e => hm (by rw [e]; exact List.mem_cons_self)
          rw [hout c fun h2 => hm (List.mem_cons_of_mem _ h2)]
          show (upd h.live b false) c = h.live c
          simp only [upd, ite_eq_right h1]
      · rw [ite_eq_right hb] at hf; cases hf

theorem releaseAll_append (h : Heap α) : ∀ (a b : List Nat),
    releaseAll h (a ++ b) = (releaseAll h a).bind fun h1 => releaseAll h1 b
  | [], _ => rfl
  | x :: a, b => by
    simp only [List.cons_append, releaseAll]
    cases h.free x with
    | none => rfl
    | some h1 => exact releaseAll_append h1 a b

/-- Where the full drop goes through, the one that leaves the elements does,
    and its heap is the full one's with, at the most, more blocks live. -/
theorem exitDrop_ok {h h1 : Heap α} {elems own : List Nat} (hf : fullDrop h elems own = some h1) :
    ∃ h2, exitDrop h own = some h2 ∧ More h1 h2 := by
  unfold fullDrop at hf
  rw [releaseAll_append] at hf
  cases he : releaseAll h elems with
  | none => rw [he] at hf; cases hf
  | some h0 =>
    rw [he] at hf
    obtain ⟨hc, hs, hn, hin, hout⟩ := releaseAll_ok elems he
    have hm : More h0 h := ⟨hc.symm, hs.symm, hn.symm, fun b hb => by
      by_cases e : b ∈ elems
      · rw [(hin b e).2] at hb; cases hb
      · rw [← hout b e]; exact hb⟩
    exact hm.releaseAll own hf

/-- Whatever is read after the full drop is read the same after the other. -/
theorem exitDrop_load {h h1 h2 : Heap α} {elems own : List Nat} (hf : fullDrop h elems own = some h1)
    (he : exitDrop h own = some h2) {b i : Nat} {x : α} (hx : h1.load b i = some x) :
    h2.load b i = some x := by
  obtain ⟨h2', he', hc, hs, _, hl⟩ := exitDrop_ok hf
  rw [he] at he'; injection he' with he'; subst he'
  unfold Heap.load at hx ⊢
  by_cases hb : h1.live b = true ∧ i < h1.size b
  · rw [ite_eq_left hb] at hx
    rw [ite_eq_left ⟨hl b hb.1, by rw [hs]; exact hb.2⟩, hc]; exact hx
  · rw [ite_eq_right hb] at hx; cases hx

/-- And every release that goes through after the full drop goes through after
    the other: the drops of `main` still to come. -/
theorem exitDrop_later {h h1 h2 h1' : Heap α} {elems own later : List Nat}
    (hf : fullDrop h elems own = some h1) (he : exitDrop h own = some h2)
    (hg : releaseAll h1 later = some h1') : ∃ h2', releaseAll h2 later = some h2' ∧ More h1' h2' := by
  obtain ⟨h2', he', hm⟩ := exitDrop_ok hf
  rw [he] at he'; injection he' with he'; subst he'
  exact hm.releaseAll later hg

/-- What the process is left to give back: the elements' blocks, and no
    other. -/
theorem exitDrop_left {h h1 h2 : Heap α} {elems own : List Nat} (hf : fullDrop h elems own = some h1)
    (he : exitDrop h own = some h2) (b : Nat) :
    (h2.live b = true ∧ h1.live b = false) ↔ b ∈ elems := by
  obtain ⟨_, _, _, h1in, h1out⟩ := releaseAll_ok _ hf
  obtain ⟨_, _, _, h2in, h2out⟩ := releaseAll_ok _ he
  have hdis : b ∈ elems → b ∉ own := fun hb ho => by
    unfold fullDrop at hf
    rw [releaseAll_append] at hf
    cases hq : releaseAll h elems with
    | none => rw [hq] at hf; cases hf
    | some h0 =>
      rw [hq] at hf
      have e1 := ((releaseAll_ok _ hq).2.2.2.1 b hb).2
      have e2 := ((releaseAll_ok _ hf).2.2.2.1 b ho).1
      rw [e1] at e2; cases e2
  constructor
  · intro ⟨h2l, h1l⟩
    apply Classical.byContradiction
    intro hb
    by_cases ho : b ∈ own
    · rw [(h2in b ho).2] at h2l; cases h2l
    · rw [h1out b (by simp [hb, ho])] at h1l
      rw [h2out b ho, h1l] at h2l; cases h2l
  · intro hb
    refine ⟨?_, (h1in b (by simp [hb])).2⟩
    rw [h2out b (hdis hb)]; exact (h1in b (by simp [hb])).1

end B
