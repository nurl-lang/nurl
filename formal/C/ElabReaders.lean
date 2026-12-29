module

public import C.Elab
import all C.Elab
import all C.Names

/-! The reader's lookups by name (AGORA-1632): each finds in a table made once
    (`C/Names.lean`) what the fold over every line it stands in for finds. The
    folds are the definitions the readers had, word for word. -/

@[expose] public section

namespace C.Elab

theorem beq_name (a b : W) : Nat.beq a b = (a == b) := by
  rw [Bool.eq_iff_iff]; simp [Nat.beq_eq]

/-- A fold over lines that carries, as `g`, what the last line of name `n`
    says is that `g` of the table's answer. -/
theorem foldl_lastOfName {β γ : Type} (rd : List W → Option (W × β)) (f : γ → List W → γ) (g : Option β → γ) (n : W)
    (hn : ∀ o l, rd l = none → f (g o) l = g o)
    (hs : ∀ o l name v, rd l = some (name, v) → f (g o) l = bif name == n then g (some v) else g o)
    (ls : List (List W)) : ls.foldl f (g none) = g (lastOfName rd ls n) := by
  rw [lastOfName_eq]
  generalize (none : Option β) = o
  induction ls generalizing o with
  | nil => rfl
  | cons l ls ih =>
    simp only [List.foldl]
    match h : rd l with
    | none => rw [hn o l h]; exact ih o
    | some (name, v) =>
      rw [hs o l name v h]
      simp only [beq_name]
      cases name == n
      · exact ih o
      · exact ih (some v)

theorem sumOf_eq (tops : List (List W)) (f : W) :
    sumOf tops f = tops.foldl (fun acc l => match l with
      | kSum :: name :: rest => if name == f then rest.drop 1 else acc
      | _ => acc) [] := by
  refine (foldl_lastOfName sumLine _ (fun o => o.getD []) f ?_ ?_ tops).symm
  · intro o l h
    unfold sumLine at h
    split at h
    · cases h
    · rename_i hl; dsimp only; split
      · exact (hl _ _ rfl).elim
      · rfl
  · intro o l name v h
    unfold sumLine at h
    split at h
    · cases h; dsimp only; split
      · rename_i e; cases e; cases (name == f) <;> rfl
      · rename_i hl; exact (hl _ _ rfl).elim
    · cases h

theorem lastTyLine_eq (tyls : List (List W)) (t : W) :
    lastTyLine tyls t = tyls.foldl (fun acc l => match l with
      | kTy :: name :: _ => if name == t then some l else acc
      | _ => acc) none := by
  refine (foldl_lastOfName tyLine _ (id) t ?_ ?_ tyls).symm
  · intro o l h
    unfold tyLine at h
    split at h
    · cases h
    · rename_i hl; dsimp only; split
      · exact (hl _ _ rfl).elim
      · rfl
  · intro o l name v h
    unfold tyLine at h
    split at h
    · cases h; dsimp only; split
      · rename_i e; cases e; cases (name == t) <;> rfl
      · rename_i hl; exact (hl _ _ rfl).elim
    · cases h

theorem dropsOf_eq (tyls : List (List W)) (t : W) :
    dropsOf tyls t = tyls.foldl (fun acc l => match l with
      | kTy :: name :: _ :: drops :: _ => if name == t then some drops else acc
      | _ => acc) none := by
  refine (foldl_lastOfName tyDropsLine _ (id) t ?_ ?_ tyls).symm
  · intro o l h
    unfold tyDropsLine at h
    split at h
    · cases h
    · rename_i hl; dsimp only; split
      · exact (hl _ _ _ _ rfl).elim
      · rfl
  · intro o l name v h
    unfold tyDropsLine at h
    split at h
    · cases h; dsimp only; split
      · rename_i e; cases e; cases (name == t) <;> rfl
      · rename_i hl; exact (hl _ _ _ _ rfl).elim
    · cases h

theorem fieldsOf_eq (tyls : List (List W)) (t : W) :
    fieldsOf tyls t = tyls.foldl (fun acc l => match l with
      | kTy :: name :: _ :: _ :: _ :: rest => if name == t then some (tyFieldsW rest) else acc
      | _ => acc) none := by
  refine (foldl_lastOfName tyFieldLine _ (id) t ?_ ?_ tyls).symm
  · intro o l h
    unfold tyFieldLine at h
    split at h
    · cases h
    · rename_i hl; dsimp only; split
      · exact (hl _ _ _ _ _ rfl).elim
      · rfl
  · intro o l name v h
    unfold tyFieldLine at h
    split at h
    · cases h; dsimp only; split
      · rename_i e; cases e; cases (name == t) <;> rfl
      · rename_i hl; exact (hl _ _ _ _ _ rfl).elim
    · cases h

theorem sharedPay_eq (tyls : List (List W)) (t : W) :
    sharedPay tyls t = if !prefixN sharedPfxB (wordOf t) then none else
      tyls.foldl (fun acc l => match l with
        | kTy :: name :: _ :: drops :: base :: kA :: na :: targ :: _ =>
            if name == t then
              (if base == kSharedW && natOf na == some 1 && (wordOf drops).contains 108 then some targ else none)
            else acc
        | kTy :: name :: _ => if name == t then none else acc
        | _ => acc) none := by
  unfold sharedPay
  cases !prefixN sharedPfxB (wordOf t) with
  | true => rfl
  | false =>
    refine (foldl_lastOfName tyLine _ (fun o => match o with
      | some (_ :: _ :: _ :: drops :: base :: kA :: na :: targ :: _) =>
        if base == kSharedW && natOf na == some 1 && (wordOf drops).containsK 108 then some targ else none
      | _ => none) t ?_ ?_ tyls).symm
    · intro o l h
      unfold tyLine at h
      split at h
      · cases h
      · rename_i hl; dsimp only; split
        · exact (hl _ _ rfl).elim
        · exact (hl _ _ rfl).elim
        · rfl
    · intro o l name v h
      unfold tyLine at h
      split at h
      · cases h; dsimp only; split
        · rename_i e; cases e; rw [← List.containsK_eq]; cases (name == t) <;> rfl
        · rename_i hl e; cases e
          cases (name == t)
          · rfl
          · dsimp only [Bool.cond_true]
            split
            · rename_i e; cases e; exact (hl _ _ _ _ _ _ rfl).elim
            · rfl
        · rename_i hl; exact (hl _ _ rfl).elim
      · cases h

theorem boxStdB_eq (tyls : List (List W)) (t : W) :
    boxStdB tyls t = (prefixN boxPfxB (wordOf t) &&
      tyls.foldl (fun acc l => match l with
        | kTy :: name :: _ :: drops :: base :: kA :: na :: _ =>
            if name == t then base == kBoxW && natOf na == some 1 && (wordOf drops).contains 108 else acc
        | kTy :: name :: _ => if name == t then false else acc
        | _ => acc) false) := by
  unfold boxStdB
  refine congrArg (prefixN boxPfxB (wordOf t) && ·) ?_
  refine (foldl_lastOfName tyLine _ (fun o => match o with
    | some (_ :: _ :: _ :: drops :: base :: kA :: na :: _) =>
      base == kBoxW && natOf na == some 1 && (wordOf drops).containsK 108
    | _ => false) t ?_ ?_ tyls).symm
  · intro o l h
    unfold tyLine at h
    split at h
    · cases h
    · rename_i hl; dsimp only; split
      · exact (hl _ _ rfl).elim
      · exact (hl _ _ rfl).elim
      · rfl
  · intro o l name v h
    unfold tyLine at h
    split at h
    · cases h; dsimp only; split
      · rename_i e; cases e; rw [← List.containsK_eq]; cases (name == t) <;> rfl
      · rename_i hl e; cases e
        cases (name == t)
        · rfl
        · dsimp only [Bool.cond_true]
          split
          · rename_i e; cases e; exact (hl _ _ _ _ _ rfl).elim
          · rfl
      · rename_i hl; exact (hl _ _ rfl).elim
    · cases h

theorem arcPay_eq (tyls : List (List W)) (t : W) :
    arcPay tyls t = if !prefixN arcPfxB (wordOf t) then none else
      match tyls.foldl (fun acc l => match l with
        | kTy :: name :: _ :: drops :: base :: kA :: na :: targ :: _ =>
            if name == t then
              (let d := wordOf drops
               if base == kArcW && natOf na == some 1 && byteInB 108 d && byteInB 104 d && byteInB 116 d && !byteInB 107 d then
                 some targ else none)
            else acc
        | kTy :: name :: _ => if name == t then none else acc
        | _ => acc) none with
      | some pay =>
        if (findB i8pB (wordOf pay) 0).isSome || pay == kStrW || pay == kPctStrW || pay == kSW then none else some pay
      | none => none := by
  unfold arcPay
  cases !prefixN arcPfxB (wordOf t) with
  | true => rfl
  | false =>
    have h := foldl_lastOfName arcLine (fun acc l => match l with
        | kTy :: name :: _ :: drops :: base :: kA :: na :: targ :: _ =>
            if name == t then
              (let d := wordOf drops
               if base == kArcW && natOf na == some 1 && byteInB 108 d && byteInB 104 d && byteInB 116 d && !byteInB 107 d then
                 some targ else none)
            else acc
        | kTy :: name :: _ => if name == t then none else acc
        | _ => acc) (fun o => o.getD none) t ?_ ?_ tyls
    · refine ((congrArg (fun o : Option W => match o with
        | some pay =>
          if (findB i8pB (wordOf pay) 0).isSome || pay == kStrW || pay == kPctStrW || pay == kSW then none else some pay
        | none => none) h).trans ?_).symm
      dsimp only
      match lastOfName arcLine tyls t with
      | none => rfl
      | some none => rfl
      | some (some _) => rfl
    · intro o l h
      unfold arcLine at h
      split at h
      · cases h
      · cases h
      · rename_i hl; dsimp only; split
        · exact (hl _ _ rfl).elim
        · exact (hl _ _ rfl).elim
        · rfl
    · intro o l name v h
      unfold arcLine at h
      split at h
      · cases h; dsimp only; split
        · rename_i e; cases e; cases (name == t) <;> rfl
        · rename_i hl e; cases e; exact (hl _ _ _ _ _ _ rfl).elim
        · rename_i hl; exact (hl _ _ rfl).elim
      · rename_i hl; cases h; dsimp only; split
        · rename_i e; cases e; exact (hl _ _ _ _ _ _ rfl).elim
        · rename_i e; cases e; cases (name == t) <;> rfl
        · rename_i hl; exact (hl _ _ rfl).elim
      · cases h

theorem arcPay0_eq (tyls : List (List W)) (t : W) :
    arcPay0 tyls t = (prefixN arcPfxB (wordOf t) &&
      tyls.foldl (fun acc l => match l with
        | kTy :: name :: _ :: drops :: base :: kA :: na :: _ =>
            if name == t then
              (let d := wordOf drops
               base == kArcW && natOf na == some 1 && byteInB 108 d && byteInB 104 d && byteInB 116 d && !byteInB 107 d)
            else acc
        | kTy :: name :: _ => if name == t then false else acc
        | _ => acc) false) := by
  unfold arcPay0
  refine congrArg (prefixN arcPfxB (wordOf t) && ·) ?_
  refine (foldl_lastOfName arcLine0 _ (fun o => match o with | some b => b | none => false) t ?_ ?_ tyls).symm
  · intro o l h
    unfold arcLine0 at h
    split at h
    · cases h
    · cases h
    · rename_i hl; dsimp only; split
      · exact (hl _ _ rfl).elim
      · exact (hl _ _ rfl).elim
      · rfl
  · intro o l name v h
    unfold arcLine0 at h
    split at h
    · cases h; dsimp only; split
      · rename_i e; cases e; cases (name == t) <;> rfl
      · rename_i hl e; cases e; exact (hl _ _ _ _ _ rfl).elim
      · rename_i hl; exact (hl _ _ rfl).elim
    · rename_i hl; cases h; dsimp only; split
      · rename_i e; cases e; exact (hl _ _ _ _ _ rfl).elim
      · rename_i e; cases e; cases (name == t) <;> rfl
      · rename_i hl; exact (hl _ _ rfl).elim
    · cases h

end C.Elab
