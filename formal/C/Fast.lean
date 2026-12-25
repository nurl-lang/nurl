module

@[expose] public section

universe u v

/-!
# List functions in few kernel steps

The kernel evaluates `C/Elab.lean` for every certificate. Lean compiles a
recursion over a list (`List.any`, `List.foldl`, …) through `List.brecOn`,
which costs the kernel about ten reductions an element, each kept in its
cache. The functions here are the same ones written on `List.rec`, one
reduction an element and one for the function given: a walk takes about a
third of the time and of the memory. Each is proved equal to Lean's own
(`anyK_eq` …), which compiled code runs in its place (`csimp`).
-/

namespace List



noncomputable def anyK {α : Type u} (l : List α) (p : α → Bool) : Bool :=
  List.rec (motive := fun _ => Bool) false
    (fun a _ ih => Bool.rec (motive := fun _ => Bool) ih true (p a)) l

noncomputable def allK {α : Type u} (l : List α) (p : α → Bool) : Bool :=
  List.rec (motive := fun _ => Bool) true
    (fun a _ ih => Bool.rec (motive := fun _ => Bool) false ih (p a)) l

noncomputable def foldlK {α : Type u} {β : Type v} (f : α → β → α) (b : α) (l : List β) : α :=
  List.rec (motive := fun _ => α → α) (fun b => b) (fun a _ ih b => ih (f b a)) l b

noncomputable def foldrK {α : Type u} {β : Type v} (f : α → β → β) (b : β) (l : List α) : β :=
  List.rec (motive := fun _ => β) b (fun a _ ih => f a ih) l

noncomputable def containsK {α : Type u} [BEq α] (l : List α) (x : α) : Bool :=
  List.rec (motive := fun _ => Bool) false
    (fun a _ ih => Bool.rec (motive := fun _ => Bool) ih true (x == a)) l

noncomputable def filterK {α : Type u} (p : α → Bool) (l : List α) : List α :=
  List.rec (motive := fun _ => List α) []
    (fun a _ ih => Bool.rec (motive := fun _ => List α) ih (a :: ih) (p a)) l

noncomputable def mapK {α : Type u} {β : Type v} (f : α → β) (l : List α) : List β :=
  List.rec (motive := fun _ => List β) [] (fun a _ ih => f a :: ih) l

noncomputable def findK? {α : Type u} (p : α → Bool) (l : List α) : Option α :=
  List.rec (motive := fun _ => Option α) none
    (fun a _ ih => Bool.rec (motive := fun _ => Option α) ih (some a) (p a)) l

noncomputable def appendK {α : Type u} (l r : List α) : List α :=
  List.rec (motive := fun _ => List α) r (fun a _ ih => a :: ih) l

noncomputable def reverseK {α : Type u} (l : List α) : List α :=
  List.rec (motive := fun _ => List α → List α) (fun r => r) (fun a _ ih r => ih (a :: r)) l []

@[csimp] theorem anyK_eq : @anyK = @List.any := by
  funext α l p
  induction l with
  | nil => rfl
  | cons a l ih => rw [List.any_cons, ← ih]; show Bool.rec (motive := fun _ => Bool) (anyK l p) true (p a) = _; cases p a <;> rfl

@[csimp] theorem allK_eq : @allK = @List.all := by
  funext α l p
  induction l with
  | nil => rfl
  | cons a l ih => rw [List.all_cons, ← ih]; show Bool.rec (motive := fun _ => Bool) false (allK l p) (p a) = _; cases p a <;> rfl

@[csimp] theorem foldlK_eq : @foldlK = @List.foldl := by
  funext α β f b l
  induction l generalizing b with
  | nil => rfl
  | cons a l ih => rw [List.foldl_cons, ← ih]; rfl

@[csimp] theorem foldrK_eq : @foldrK = @List.foldr := by
  funext α β f b l
  induction l with
  | nil => rfl
  | cons a l ih => rw [List.foldr_cons, ← ih]; rfl

@[csimp] theorem containsK_eq : @containsK = @List.contains := by
  funext α _ l x
  induction l with
  | nil => rfl
  | cons a l ih => rw [List.contains_cons, ← ih]; show Bool.rec (motive := fun _ => Bool) (containsK l x) true (x == a) = _; cases x == a <;> rfl

@[csimp] theorem filterK_eq : @filterK = @List.filter := by
  funext α p l
  induction l with
  | nil => rfl
  | cons a l ih => rw [List.filter_cons, ← ih]; show Bool.rec (motive := fun _ => List α) (filterK p l) (a :: filterK p l) (p a) = _; cases p a <;> rfl

@[csimp] theorem mapK_eq : @mapK = @List.map := by
  funext α β f l
  induction l with
  | nil => rfl
  | cons a l ih => rw [List.map_cons, ← ih]; rfl

@[csimp] theorem findK?_eq : @findK? = @List.find? := by
  funext α p l
  induction l with
  | nil => rfl
  | cons a l ih => rw [List.find?_cons, ← ih]; show Bool.rec (motive := fun _ => Option α) (findK? p l) (some a) (p a) = _; cases p a <;> rfl

@[csimp] theorem appendK_eq : @appendK = @List.append := by
  funext α l r
  induction l with
  | nil => rfl
  | cons a l ih => show a :: appendK l r = _; rw [ih]; rfl

theorem reverseK_aux {α : Type u} (l r : List α) :
    List.rec (motive := fun _ => List α → List α) (fun r => r) (fun a _ ih r => ih (a :: r)) l r =
      List.reverseAux l r := by
  induction l generalizing r with
  | nil => rfl
  | cons a l ih => exact ih (a :: r)

@[csimp] theorem reverseK_eq : @reverseK = @List.reverse := by
  funext α l; exact reverseK_aux l []

end List

/-- `Option.map` in one reduction. -/
noncomputable def Option.mapK {α : Type u} {β : Type v} (f : α → β) (o : Option α) : Option β :=
  Option.rec (motive := fun _ => Option β) none (fun a => some (f a)) o

@[csimp] theorem Option.mapK_eq : @Option.mapK = @Option.map := by
  funext α β f o; cases o <;> rfl
