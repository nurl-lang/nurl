module

@[expose] public section

/-!
# A table by name

A program's functions and their summaries are looked up by name, a word of
the core IR as a number (`C/Elab.lean`). A list is walked from its start
for each name, so that a program's elaboration took steps in proportion to
the square of its functions. `NTree` is a search tree over such numbers:
each node holds one name, and the names below it go left or right by the
next bit of their remainder by a prime (`nameKey`), one step of the
kernel's arithmetic. Names of one remainder follow each other down one
path, so that the table is right for any names, and short for real ones.

`NTree.get_ins` is what a table is: a name just put in is found, and every
other name is found as before.
-/

namespace C

/-- A search tree of the values of names. -/
inductive NTree (α : Type) where
  | nil
  | node (n : Nat) (v : α) (l r : NTree α)

namespace NTree

variable {α : Type}

/-- What a name goes down by: the bits of this number, the lowest first. -/
def nameKey (n : Nat) : Nat := n % 65521

/-- `t` with the value `v` at name `n` (`k`: what is left of its key). Each
    match on the tree below has the kernel make that tree before this one,
    so that no chain of trees not made yet grows. -/
def ins (n : Nat) (v : α) : NTree α → Nat → NTree α
  | .nil, _ => .node n v .nil .nil
  | .node m w l r, k => match Nat.beq m n with
    | true => .node m v l r
    | false => match Nat.beq (k % 2) 1 with
      | true => match ins n v l (k / 2) with
        | .nil => .node m w .nil r
        | .node a b c d => .node m w (.node a b c d) r
      | false => match ins n v r (k / 2) with
        | .nil => .node m w l .nil
        | .node a b c d => .node m w l (.node a b c d)

/-- The value at name `n`. -/
def get (n : Nat) : NTree α → Nat → Option α
  | .nil, _ => none
  | .node m w l r, k => match Nat.beq m n with
    | true => some w
    | false => match Nat.beq (k % 2) 1 with
      | true => get n l (k / 2)
      | false => get n r (k / 2)

theorem ins_node (n : Nat) (v : α) (m : Nat) (w : α) (l r : NTree α) (k : Nat) :
    ins n v (.node m w l r) k = match Nat.beq m n with
      | true => .node m v l r
      | false => match Nat.beq (k % 2) 1 with
        | true => .node m w (ins n v l (k / 2)) r
        | false => .node m w l (ins n v r (k / 2)) := by
  rw [ins]
  cases Nat.beq m n with
  | true => rfl
  | false =>
    cases Nat.beq (k % 2) 1 with
    | true => simp only; cases ins n v l (k / 2) <;> rfl
    | false => simp only; cases ins n v r (k / 2) <;> rfl

theorem get_ins (n : Nat) (v : α) (n' : Nat) : ∀ (t : NTree α) (k k' : Nat), (n' = n → k' = k) →
    get n' (ins n v t k) k' = if n' = n then some v else get n' t k'
  | .nil, k, k', _ => by
    simp only [ins, get]
    by_cases h : n' = n
    · subst h; simp
    · have : Nat.beq n n' = false := by
        rw [Bool.eq_false_iff]; exact fun e => h (Nat.eq_of_beq_eq_true e).symm
      simp only [this, h, ite_false]
      cases Nat.beq (k' % 2) 1 <;> rfl
  | .node m w l r, k, k', hk => by
    rw [ins_node]
    cases hmn : Nat.beq m n with
    | true =>
      have e := Nat.eq_of_beq_eq_true hmn; subst e
      simp only [get]
      by_cases h : n' = m
      · subst h; simp
      · have : Nat.beq m n' = false := by
          rw [Bool.eq_false_iff]; exact fun e => h (Nat.eq_of_beq_eq_true e).symm
        simp only [this, h, ite_false]
    | false =>
      have hne : m ≠ n := fun e => by subst e; simp at hmn
      cases hmn' : Nat.beq m n' with
      | true =>
        have e := Nat.eq_of_beq_eq_true hmn'; subst e
        cases Nat.beq (k % 2) 1 <;> simp [get, hne]
      | false =>
        by_cases h : n' = n
        · have hk' := hk h
          subst hk'; subst h
          have ihl := get_ins n' v n' l (k' / 2) (k' / 2) (fun _ => rfl)
          have ihr := get_ins n' v n' r (k' / 2) (k' / 2) (fun _ => rfl)
          cases hb : Nat.beq (k' % 2) 1 <;> simp only [get, hmn', hb, ihl, ihr]
        · have ihl := get_ins n v n' l (k / 2) (k' / 2) (fun e => absurd e h)
          have ihr := get_ins n v n' r (k / 2) (k' / 2) (fun e => absurd e h)
          simp only [h, ite_false] at ihl ihr ⊢
          cases hb : Nat.beq (k % 2) 1 <;> cases hb' : Nat.beq (k' % 2) 1 <;>
            simp only [get, hmn', hb', ihl, ihr]

/-- `t` with `v` at `n`, by the name's own key. -/
def put (t : NTree α) (n : Nat) (v : α) : NTree α := ins n v t (nameKey n)

/-- The value at `n`, by the name's own key. -/
def find (t : NTree α) (n : Nat) : Option α := get n t (nameKey n)

theorem find_nil (n : Nat) : find (.nil : NTree α) n = none := rfl

theorem find_put (t : NTree α) (n : Nat) (v : α) (n' : Nat) :
    find (put t n v) n' = if n' = n then some v else find t n' :=
  get_ins n v n' t _ _ fun e => by rw [e]

end NTree

/-! ### The last line of a name

Each reader below asks the lines of a program for the last one of a name
that says something (`rd`: the line's name and what it says, none for a
line of another kind). -/

/-- `t` with what the lines say, by name, the last of a name kept. (The
    match on each tree has the kernel make it before the next.) -/
def lastTab {β : Type} (rd : List Nat → Option (Nat × β)) : List (List Nat) → NTree β → NTree β
  | [], t => t
  | l :: ls, t => match rd l with
    | some (name, v) => match t.put name v with
      | .nil => lastTab rd ls .nil
      | .node a b c d => lastTab rd ls (.node a b c d)
    | none => lastTab rd ls t

/-- What the last line of name `n` says. (The match on the lines hands the
    table their first cell, whatever path they were reached by, so that the
    kernel makes one table for a program and a reader.) -/
def lastOfName {β : Type} (rd : List Nat → Option (Nat × β)) (lines : List (List Nat)) (n : Nat) : Option β :=
  match lines with
  | [] => none
  | l :: ls => (lastTab rd (l :: ls) .nil).find n

theorem lastTab_find {β : Type} (rd : List Nat → Option (Nat × β)) (n : Nat) :
    ∀ (ls : List (List Nat)) (t : NTree β),
      (lastTab rd ls t).find n = ls.foldl (fun acc l => match rd l with
        | some (name, v) => bif Nat.beq name n then some v else acc
        | none => acc) (t.find n)
  | [], _ => rfl
  | l :: ls, t => by
    rw [lastTab, List.foldl_cons]
    cases rd l with
    | none => exact lastTab_find rd n ls t
    | some e =>
      obtain ⟨name, v⟩ := e
      have hs : ∀ u : NTree β, (match u with
          | .nil => lastTab rd ls .nil
          | .node a b c d => lastTab rd ls (.node a b c d)) = lastTab rd ls u := fun u => by cases u <;> rfl
      simp only [hs, lastTab_find rd n ls, NTree.find_put]
      congr 1
      by_cases h : n = name
      · subst h; simp
      · have : Nat.beq name n = false := by
          rw [Bool.eq_false_iff]; exact fun e => h (Nat.eq_of_beq_eq_true e).symm
        simp [h, this]

/-- It is the walk over all the lines that keeps the last one's answer. -/
theorem lastOfName_eq {β : Type} (rd : List Nat → Option (Nat × β)) (ls : List (List Nat)) (n : Nat) :
    lastOfName rd ls n = ls.foldl (fun acc l => match rd l with
      | some (name, v) => bif Nat.beq name n then some v else acc
      | none => acc) none := by
  cases ls with
  | nil => rfl
  | cons l ls => rw [lastOfName, lastTab_find, NTree.find_nil]

end C
