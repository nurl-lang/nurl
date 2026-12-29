module
public import C.Fast

@[expose] public section

/-!
# What `K.Pass` puts in place of Lean's own list functions

`C/Fast.lean` has the walks `C/Elab.lean` names itself (`List.anyK` …), one
reduction an element. These are the same for the functions it reaches without
naming them (`l[n]?`, `++` and `==` of lists, `length` …), and the folds whose
value is brought to a constructor at every step. Each is proved equal to
Lean's own.
-/

universe u v w

namespace List

noncomputable def lengthK {α : Type u} (l : List α) : Nat :=
  List.rec (motive := fun _ => Nat) 0 (fun _ _ ih => Nat.add ih 1) l

theorem lengthK_eq : @lengthK = @List.length := by
  funext α l
  induction l with
  | nil => rfl
  | cons a l ih => rw [List.length_cons, ← ih]; rfl

noncomputable def filterMapK {α : Type u} {β : Type v} (f : α → Option β) (l : List α) : List β :=
  List.rec (motive := fun _ => List β) []
    (fun a _ ih => Option.rec (motive := fun _ => List β) ih (fun b => b :: ih) (f a)) l

theorem filterMapK_eq : @filterMapK = @List.filterMap := by
  funext α β f l
  induction l with
  | nil => rfl
  | cons a l ih =>
    rw [List.filterMap_cons, ← ih]
    show Option.rec (motive := fun _ => List β) (filterMapK f l) (fun b => b :: filterMapK f l) (f a) = _
    cases f a <;> rfl

noncomputable def beqK {α : Type u} [BEq α] (l r : List α) : Bool :=
  List.rec (motive := fun _ => List α → Bool)
    (fun r => List.rec (motive := fun _ => Bool) true (fun _ _ _ => false) r)
    (fun a _ ih r => List.rec (motive := fun _ => Bool) false
      (fun b r _ => Bool.rec (motive := fun _ => Bool) false (ih r) (a == b)) r) l r

theorem beqK_eq : @beqK = @List.beq := by
  funext α _ l
  induction l with
  | nil => funext r; cases r <;> rfl
  | cons a l ih =>
    funext r
    cases r with
    | nil => rfl
    | cons b r =>
      show Bool.rec (motive := fun _ => Bool) false (beqK l r) (a == b) = (a == b && List.beq l r)
      rw [ih]; cases a == b <;> rfl

noncomputable def getK {α : Type u} (l : List α) (n : Nat) : Option α :=
  List.rec (motive := fun _ => Nat → Option α) (fun _ => none)
    (fun a _ ih n => Nat.rec (motive := fun _ => Option α) (some a) (fun n _ => ih n) n) l n

theorem getK_eq : @getK = @List.get?Internal := by
  funext α l
  induction l with
  | nil => rfl
  | cons a l ih =>
    funext n
    cases n with
    | zero => rfl
    | succ n => exact congrFun ih n

noncomputable def dropK {α : Type u} (n : Nat) (l : List α) : List α :=
  List.rec (motive := fun _ => Nat → List α) (fun _ => [])
    (fun a t ih n => Nat.rec (motive := fun _ => List α) (a :: t) (fun n _ => ih n) n) l n

theorem dropK_eq : @dropK = @List.drop := by
  funext α n l
  induction l generalizing n with
  | nil => cases n <;> rfl
  | cons a l ih =>
    cases n with
    | zero => rfl
    | succ n => exact ih n

noncomputable def takeK {α : Type u} (n : Nat) (l : List α) : List α :=
  List.rec (motive := fun _ => Nat → List α) (fun _ => [])
    (fun a _ ih n => Nat.rec (motive := fun _ => List α) [] (fun n _ => a :: ih n) n) l n

theorem takeK_eq : @takeK = @List.take := by
  funext α n l
  induction l generalizing n with
  | nil => cases n <;> rfl
  | cons a l ih =>
    cases n with
    | zero => rfl
    | succ n => exact congrArg (a :: ·) (ih n)

noncomputable def reverseAuxK {α : Type u} (l r : List α) : List α :=
  List.rec (motive := fun _ => List α → List α) (fun r => r) (fun a _ ih r => ih (a :: r)) l r

theorem reverseAuxK_eq : @reverseAuxK = @List.reverseAux := by
  funext α l r; exact reverseK_aux l r

/-! ## Folds whose value is known at every step

The kernel does not reduce an argument before it is asked for, and it remembers
an expression's normal form only for the expression it was asked about, not for
those on the way. So `foldl f b l` carries `f (f (f b a₁) a₂) a₃` along as it
is written, and each step that looks at the value goes back through the steps
since the last one that did. `foldlS` hands the next step a constructor. -/

noncomputable def foldlS {α : Type u} {β : Type v} (force : α → (α → α) → α) (f : α → β → α) (b : α) (l : List β) : α :=
  List.rec (motive := fun _ => α → α) (fun b => b) (fun a _ ih b => force (f b a) ih) l b

theorem foldlS_eq {α : Type u} {β : Type v} (force : α → (α → α) → α) (h : ∀ b k, force b k = k b) :
    @foldlS α β force = @foldlK α β := by
  funext f b l
  induction l generalizing b with
  | nil => rfl
  | cons a l ih => exact (h _ _).trans (ih (f b a))

noncomputable def forceK {α : Type u} {γ : Type v} (b : List α) (k : List α → γ) : γ :=
  List.rec (motive := fun _ => γ) (k []) (fun a t _ => k (a :: t)) b

theorem forceK_eq {α : Type u} {γ : Type v} (b : List α) (k : List α → γ) : forceK b k = k b := by
  cases b <;> rfl

end List

noncomputable def Bool.forceK {γ : Type v} (b : Bool) (k : Bool → γ) : γ :=
  Bool.rec (motive := fun _ => γ) (k false) (k true) b

theorem Bool.forceK_eq {γ : Type v} (b : Bool) (k : Bool → γ) : Bool.forceK b k = k b := by
  cases b <;> rfl

/-- (`fa` brings what is in it to a constructor too.) -/
noncomputable def Option.forceK {α : Type u} {γ : Type v} (fa : α → (α → γ) → γ) (b : Option α) (k : Option α → γ) : γ :=
  Option.rec (motive := fun _ => γ) (k none) (fun a => fa a fun a => k (some a)) b

theorem Option.forceK_eq {α : Type u} {γ : Type v} (fa : α → (α → γ) → γ) (h : ∀ b k, fa b k = k b)
    (b : Option α) (k : Option α → γ) : Option.forceK fa b k = k b := by
  cases b with
  | none => rfl
  | some a => exact h a _

noncomputable def Prod.forceK {α β : Type u} {γ : Type v} (fa : α → (α → γ) → γ) (fb : β → (β → γ) → γ)
    (b : α × β) (k : α × β → γ) : γ :=
  Prod.rec (motive := fun _ => γ) (fun a c => fa a fun a => fb c fun c => k (a, c)) b

theorem Prod.forceK_eq {α β : Type u} {γ : Type v} (fa : α → (α → γ) → γ) (fb : β → (β → γ) → γ)
    (ha : ∀ b k, fa b k = k b) (hb : ∀ b k, fb b k = k b) (b : α × β) (k : α × β → γ) :
    Prod.forceK fa fb b k = k b := by
  cases b with
  | mk a c => exact (ha _ _).trans (hb _ _)

/-- A value of any other type is carried as it is. -/
def K.carry {α : Type u} {γ : Type v} (b : α) (k : α → γ) : γ := k b

theorem K.carry_eq {α : Type u} {γ : Type v} (b : α) (k : α → γ) : K.carry b k = k b := rfl

/-! ## A recursion's own answer for the rest

Lean compiles a structural recursion through `brecOn`, which hands each step
the pair of what it made for the rest and of all it made before that. The step
is then asked for by its first part, and takes the list apart once more to see
that it is not empty. Here the recursor's answer for the rest is handed to the
step as it is; what was made before that is there for the few recursions that
look further back, and is reduced only by them. -/

noncomputable def List.recB {α : Type u} {motive : List α → Sort w} (t : List α)
    (F : (t : List α) → List.below (motive := motive) t → motive t) : motive t :=
  List.rec (F [] PUnit.unit) (fun a t ih => F (a :: t) ⟨ih, (List.brecOn.go t F).2⟩) t

theorem List.recB_eq : @List.recB.{u, w} = @List.brecOn.{w, u} := by
  funext α motive t F
  induction t with
  | nil => rfl
  | cons a t ih =>
    show F (a :: t) ⟨List.recB t F, (List.brecOn.go t F).2⟩ = F (a :: t) (List.brecOn.go t F)
    rw [ih]

noncomputable def Nat.recB {motive : Nat → Sort w} (t : Nat)
    (F : (t : Nat) → Nat.below (motive := motive) t → motive t) : motive t :=
  Nat.rec (F Nat.zero PUnit.unit) (fun n ih => F (Nat.succ n) ⟨ih, (Nat.brecOn.go n F).2⟩) t

theorem Nat.recB_eq : @Nat.recB.{w} = @Nat.brecOn.{w} := by
  funext motive t F
  induction t with
  | zero => rfl
  | succ n ih =>
    show F (Nat.succ n) ⟨Nat.recB n F, (Nat.brecOn.go n F).2⟩ = F (Nat.succ n) (Nat.brecOn.go n F)
    rw [ih]
