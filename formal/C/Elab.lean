module

public import C.A2Prog
public import C.Names
public import C.Fast

@[expose] public section

/-!
# The core IR as words, read in the kernel (AGORA-1029, steps 1, 2 and 4–9)

docs/dev/TRANSLATION_TRUST.md: a certificate holds nurlc's core IR
as plain Lean data, one entry per line and each line its words (header
lines `fn`, `v`, `ty` and `sum` split at tabs, statements at spaces), and
Lean builds the calculus term from it, so the translation is no longer a
trusted step. This file is the data and its reader (step 1), and the term
of a program of the subset built from it (`elabIR`: numbers, step 2;
buffers of numbers, step 4; views, slices and changes through a borrow,
step 5; closures, step 6; structs and options, step 7; destructor frames,
step 8; channels, step 9).

Each word is a number (docs/dev/TRANSLATION_TRUST.md, "The words"): `0x1` and then
the word's bytes from its last to its first, two hex digits each, so
256^k + Σ bᵢ·256^i for a word of k bytes b₀ … b_{k−1}. The kernel holds
such a number as one GMP integer and reads it back into its bytes
(`wordOf`) by `% 256` and `/ 256`, a step a byte. A string literal costs it
far more: Lean 4.35's `String` is a UTF-8 `ByteArray`, which the kernel
builds from a literal by one `push` a byte, quadratic in its length (40
distinct words: 0.15 s at 8 bytes, 1.24 s at 32, 17 s at 128).

Everything here reduces in the kernel (`decide +kernel`): numbers are read
by structural recursion over a word's bytes, since Lean's own
`String.toNat?` and `String.splitOn` do not reduce there (measured,
`tools/ncore/trust/measure.sh`).
-/

namespace C.Elab

/-- The core IR as `nurl-cert words` prints it: its lines, each its words,
    each word a number (`0x1` then its bytes, last to first). -/
abbrev IR := List (List Nat)

/-- A word, as its number: compared with a keyword's number at once (one
    GMP comparison), read into its bytes (`wordOf`) where its text is
    needed, which the kernel does once for each number (it keeps what it
    reduced). -/
abbrev W := Nat

/-- The core IR's lines, each its words. -/
abbrev Lines := List (List W)

/-- Numbers compared by `Nat.beq`, a step the kernel takes at once on two
    literals. Lean's own `BEq Nat` goes through `DecidableEq` (`Nat.decEq`:
    a match on `Nat.beq`, then `decide`), several steps a comparison, and
    the reader compares a word with a keyword at nearly every word of the
    program. -/
@[instance_reducible] def natBeq : BEq Nat := ⟨Nat.beq⟩

scoped instance (priority := high) : BEq Nat := natBeq

instance : @LawfulBEq Nat natBeq where
  eq_of_beq h := Nat.eq_of_beq_eq_true h
  rfl := Nat.beq_refl _

/-- A choice on a condition is `cond` on its `Bool` (a decidable
    proposition's `decide`): the kernel takes it in one step where `ite`
    asks the condition's `Decidable` instance first. -/
scoped macro_rules
  | `(if $c then $t else $e) => `(Bool.casesOn (motive := fun _ => _) $c $e $t)

/-- The bytes of a word number, first to last: the remainders by 256 until
    the leading 1 is left (fuel: the number itself, more than its bytes).
    Each byte is the head of a cons whose tail is not yet read, so a
    comparison that stops early (a prefix, `==` with another word's bytes)
    reads only the bytes it needs, in the kernel too: a file path's word,
    asked whether it starts `stdlib/`, is read 7 bytes deep, not decoded
    whole and reversed. -/
def wordGo : Nat → Nat → List Nat
  | 0, _ => []
  | f + 1, n => if n < 256 then [] else n % 256 :: wordGo f (n / 256)

def wordOf (n : Nat) : List Nat := wordGo n n

/-- A text's UTF-8 bytes, as numbers: for the texts written here (each
    keyword is written as its bytes and checked against its text), and the
    witnesses' IRs, which are written as text (`encIR`, `strs`). -/
def bytesOf (w : String) : List Nat := w.toByteArray.data.toList.mapK UInt8.toNat

/-- A word's number, as `nurl-cert words` prints it (`0x1`, then the bytes
    last to first). -/
def encB (bs : List Nat) : Nat := bs.foldrK (fun b acc => acc * 256 + b) 1

/-- Witnesses' IRs, written as text, as numbers (`encIR`, `strs`). -/
def enc (w : String) : Nat := encB (bytesOf w)
def encIR (l : List (List String)) : IR := l.mapK (·.mapK enc)
def strs (l : List (List String)) : Lines := encIR l

/-- Reading a word back gives its bytes: `wordOf` inverts the printer's
    encoding for every list of bytes. -/
theorem wordGo_encB (bs : List Nat) (f : Nat) (hb : ∀ b ∈ bs, b < 256) (hf : bs.length < f) :
    wordGo f (encB bs) = bs := by
  induction bs generalizing f with
  | nil =>
    cases f with
    | zero => simp at hf
    | succ f => simp [wordGo, encB, List.foldrK_eq]
  | cons b bs ih =>
    cases f with
    | zero => simp at hf
    | succ f =>
      have hb0 : b < 256 := hb b (by simp)
      have hr : ∀ c ∈ bs, c < 256 := fun c hc => hb c (by simp [hc])
      have hge : 1 ≤ encB bs := by
        clear ih hr hb hf
        induction bs with
        | nil => simp [encB, List.foldrK_eq]
        | cons c cs ihc => simp only [encB, List.foldrK_eq, List.foldr] at ihc ⊢; omega
      have he : encB (b :: bs) = encB bs * 256 + b := rfl
      have hn : ¬ encB (b :: bs) < 256 := by rw [he]; omega
      simp only [wordGo, hn, decide_false]
      rw [he, show (encB bs * 256 + b) / 256 = encB bs by omega,
        show (encB bs * 256 + b) % 256 = b by omega]
      rw [ih f hr (by simp at hf; omega)]

theorem wordOf_encB (bs : List Nat) (hb : ∀ b ∈ bs, b < 256) : wordOf (encB bs) = bs := by
  have hlen : bs.length < encB bs := by
    clear hb
    induction bs with
    | nil => simp [encB, List.foldrK_eq]
    | cons c cs ih => simp only [encB, List.foldrK_eq, List.foldr, List.length_cons] at ih ⊢; omega
  simpa [wordOf] using wordGo_encB bs (encB bs) hb hlen

example : wordOf 0x16e66 = bytesOf "fn" ∧ wordOf 0x1 = [] ∧ encB (bytesOf "fn") = 0x16e66 ∧
    wordOf (encB (bytesOf "a\"\u00e9\n")) = bytesOf "a\"\u00e9\n" := by decide +kernel

@[match_pattern] def kFn : W := 0x16e66
@[match_pattern] def kEndfn : W := 0x16e66646e65
@[match_pattern] def kV : W := 0x176
@[match_pattern] def kSum : W := 0x16d7573
@[match_pattern] def kTy : W := 0x17974
@[match_pattern] def kScope : W := 0x165706f6373
@[match_pattern] def kIf : W := 0x16669
@[match_pattern] def kElse : W := 0x165736c65
@[match_pattern] def kEnd : W := 0x1646e65
@[match_pattern] def kLoop : W := 0x1706f6f6c
@[match_pattern] def kLoopcond : W := 0x1646e6f63706f6f6c
@[match_pattern] def kForeach : W := 0x168636165726f66
@[match_pattern] def kMatch : W := 0x1686374616d
@[match_pattern] def kDefer : W := 0x17265666564
@[match_pattern] def kArm : W := 0x16d7261
@[match_pattern] def kLine : W := 0x1656e696c
@[match_pattern] def kDrop : W := 0x1706f7264
@[match_pattern] def kBreak : W := 0x16b61657262
@[match_pattern] def kContinue : W := 0x165756e69746e6f63
@[match_pattern] def kRet : W := 0x1746572
def kRetnx : W := 0x1786e746572
@[match_pattern] def kLet : W := 0x174656c
@[match_pattern] def kEval : W := 0x16c617665
@[match_pattern] def kAssign : W := 0x16e6769737361
@[match_pattern] def kCall : W := 0x16c6c6163
@[match_pattern] def kClosure : W := 0x1657275736f6c63
@[match_pattern] def kCallind : W := 0x1646e696c6c6163
@[match_pattern] def kUse : W := 0x1657375
@[match_pattern] def kNone : W := 0x1656e6f6e
@[match_pattern] def kScalar : W := 0x172616c616373
@[match_pattern] def kAgg : W := 0x1676761
@[match_pattern] def kC : W := 0x163
@[match_pattern] def kT : W := 0x154
@[match_pattern] def kOne : W := 0x131
@[match_pattern] def kVoid : W := 0x164696f76
@[match_pattern] def kA : W := 0x141
@[match_pattern] def kF : W := 0x146
@[match_pattern] def kVV : W := 0x156
@[match_pattern] def kDash : W := 0x12d
@[match_pattern] def kPayload : W := 0x164616f6c796170
@[match_pattern] def kZero : W := 0x130
/-- `_`, a match's default arm (AGORA-1187). -/
def kUnder : W := 0x15f
@[match_pattern] def kInit : W := 0x174696e69
example : kInit = enc "init" := by decide +kernel
/-- (AGORA-1339) nurlc's marks after a match arm's patterns, where more
    than the variant decides the arm: ` ?` a guard, ` =` a literal in its
    payload. -/
def kQmark : W := 0x13f
def kEqmark : W := 0x13d
example : [kQmark, kEqmark] = ["?", "="].map enc := by decide +kernel
example : [kFn, kEndfn, kV, kSum, kTy, kScope, kIf, kElse, kEnd, kLoop, kLoopcond, kForeach, kMatch, kDefer,
    kArm, kLine, kDrop, kBreak, kContinue, kRet, kLet, kEval, kAssign, kCall, kClosure, kCallind, kUse, kNone,
    kScalar, kAgg, kC, kT, kOne, kVoid, kA, kF, kVV, kDash, kPayload, kZero] =
    ["fn", "endfn", "v", "sum", "ty", "scope", "if", "else", "end", "loop", "loopcond", "foreach", "match",
     "defer", "arm", "line", "drop", "break", "continue", "ret", "let", "eval", "assign", "call", "closure",
     "callind", "use", "none", "scalar", "agg", "c", "T", "1", "void", "A", "F", "V", "-", "payload", "0"].map enc := by
  decide +kernel

/-- Other texts the subset compares words with: a type, `main`, and the
    keys of a `sum` line it reads. -/
def kI64 : W := 0x1343669
/-- The empty word (a name a `v` line leaves out), and the raw-text and
    `String` types. -/
def kEmpty : W := 0x1
def kI8p : W := 0x12a3869
def kString : W := 0x1676e6972745325
def kMain : W := 0x16e69616d
def kOpen : W := 0x16e65706f
def kThreads : W := 0x173646165726874
def kSink : List Nat := [115, 105, 110, 107]
def kKeeps : List Nat := [107, 101, 101, 112, 115]
def kRetOwned : List Nat := [114, 101, 116, 95, 111, 119, 110, 101, 100]
/-- `textw` (AGORA-2212). -/
def kTextw : List Nat := [116, 101, 120, 116, 119]
def kSharew : List Nat := [115, 104, 97, 114, 101, 119]
/-- `ret_text` (AGORA-2170). -/
def kRetText : List Nat := [114, 101, 116, 95, 116, 101, 120, 116]
def kRetUnowned : List Nat := [114, 101, 116, 95, 117, 110, 111, 119, 110, 101, 100]
def kRviews : List Nat := [114, 118, 105, 101, 119, 115]
def kDrops : List Nat := [100, 114, 111, 112, 115]
def kReallocs : List Nat := [114, 101, 97, 108, 108, 111, 99, 115]
def kIreallocs : List Nat := [105, 114, 101, 97, 108, 108, 111, 99, 115]
def kMutates : List Nat := [109, 117, 116, 97, 116, 101, 115]
def kEscapes : List Nat := [101, 115, 99, 97, 112, 101, 115]
def kStores : List Nat := [115, 116, 111, 114, 101, 115]
/-- (AGORA-1303) `invoke_only`: a closure parameter the function only runs. -/
def kInvokeOnly : List Nat := [105, 110, 118, 111, 107, 101, 95, 111, 110, 108, 121]
example : kInvokeOnly = bytesOf "invoke_only" := by decide +kernel
def kRetdyn : List Nat := [114, 101, 116, 100, 121, 110]
def kRetAlias : List Nat := [114, 101, 116, 95, 97, 108, 105, 97, 115]
def kVholds : List Nat := [118, 104, 111, 108, 100, 115]
/-- `vkeeps`, `retclomut`: the views a function leaves in a parameter, and the
    parameters a run of the closure it hands back may change. -/
def kVkeeps : List Nat := [118, 107, 101, 101, 112, 115]
def kRetclomut : List Nat := [114, 101, 116, 99, 108, 111, 109, 117, 116]
example : [kVkeeps, kRetclomut] = ["vkeeps", "retclomut"].map bytesOf := by decide +kernel
def kRetclo : List Nat := [114, 101, 116, 99, 108, 111]
def kBodyDone : List Nat := [98, 111, 100, 121, 95, 100, 111, 110, 101]
def kRetcap : List Nat := [114, 101, 116, 99, 97, 112]
example : kRetcap = bytesOf "retcap" := by decide +kernel
def kRetlend : List Nat := [114, 101, 116, 108, 101, 110, 100]
/-- AGORA-1197: `retost`, an owned answer of a per-call result may hand over storage. -/
def kRetost : List Nat := [114, 101, 116, 111, 115, 116]
def kLkind : List Nat := [108, 107, 105, 110, 100]
def kRetptr : List Nat := [114, 101, 116, 112, 116, 114]
example : [kRetlend, kLkind, kRetptr] = ["retlend", "lkind", "retptr"].map bytesOf := by decide +kernel
/-- `ret_borrow`: `1` where a function's result is a borrow on every call. -/
def kRetBorrow : List Nat := [114, 101, 116, 95, 98, 111, 114, 114, 111, 119]
example : kRetBorrow = bytesOf "ret_borrow" := by decide +kernel
example : [kI64, kMain, kEmpty, kI8p, kString] = ["i64", "main", "", "i8*", "%String"].map enc ∧ [kSink, kKeeps, kRetOwned, kRetUnowned, kRviews, kDrops,
    kReallocs, kIreallocs, kMutates, kRetdyn, kRetAlias, kVholds, kRetclo] = ["sink", "keeps", "ret_owned", "ret_unowned", "rviews",
    "drops", "reallocs", "ireallocs", "mutates", "retdyn", "ret_alias", "vholds", "retclo"].map bytesOf := by decide +kernel

/-- A decimal number's digits (ASCII bytes), most significant first. -/
def digitsN : List Nat → Nat → Option Nat
  | [], acc => some acc
  | c :: r, acc => if 48 ≤ c && c ≤ 57 then digitsN r (acc * 10 + (c - 48)) else none

/-- A word that is a number: one digit at least, nothing else. -/
def natOf (w : W) : Option Nat :=
  match wordOf w with
  | [] => none
  | cs => digitsN cs 0

/-- A variable operand `v<id>` (no field path). -/
def varOf (w : W) : Option Nat :=
  match wordOf w with
  | 118 :: cs@(_ :: _) => digitsN cs 0   -- 'v'
  | _ => none

/-- A variable's record, as a `v` line gives it: (id, kind, flags, type). -/
abbrev VRec := Nat × Nat × Nat × W

/-- A function's variables by id (AGORA-1356): a binary trie, the root id
    0, an odd id `k` in the left subtree as `k / 2`, an even one in the
    right as `k / 2 - 1`. A lookup takes as many steps as the id has bits,
    where a scan of the variables took one a variable: the kernel's check of
    a long function's elaboration looks variables up at nearly every line. -/
inductive VTrie where
  | nil
  | node (v : Option VRec) (l r : VTrie)
deriving DecidableEq, Repr

/-- The record at id `k` (structural on the trie). -/
def VTrie.get : VTrie → Nat → Option VRec
  | .nil, _ => none
  | .node v l r, k => match Nat.beq k 0 with
    | true => v
    | false => match Nat.beq (k % 2) 1 with
      | true => VTrie.get l (k / 2)
      | false => VTrie.get r (k / 2 - 1)

/-- The trie with `x` at id `k`, in place of what was there (fuel `f`: the
    depth, at most the id's bits; 64 covers every id up to `idMax`, and
    `fnElab` refuses a function with a variable past it). -/
def VTrie.set : Nat → VTrie → Nat → VRec → VTrie
  | 0, t, _, _ => t
  | f + 1, .nil, k, x => match Nat.beq k 0 with
    | true => .node (some x) .nil .nil
    | false => match Nat.beq (k % 2) 1 with
      | true => .node none (VTrie.set f .nil (k / 2) x) .nil
      | false => .node none .nil (VTrie.set f .nil (k / 2 - 1) x)
  | f + 1, .node v l r, k, x => match Nat.beq k 0 with
    | true => .node (some x) l r
    | false => match Nat.beq (k % 2) 1 with
      | true => .node v (VTrie.set f l (k / 2) x) r
      | false => .node v l (VTrie.set f r (k / 2 - 1) x)

/-- A function's variables: `list` last to first, as the reader gathers
    them (what a walk over them reads), and `tab`, each id's last `v` line
    (what a lookup reads, `lastVar`). -/
structure VTab where
  list : List VRec
  tab : VTrie
deriving DecidableEq, Repr

/-- The table of variables gathered last to first: the first of an id's
    records is set last, so it is the one kept. -/
def VTab.of (vs : List VRec) : VTab :=
  ⟨vs, vs.foldrK (fun x t => VTrie.set 64 t x.1 x) .nil⟩

/-- No variables. -/
def VTab.nil : VTab := ⟨[], .nil⟩

/-- Variable `k`'s last `v` line (`CoreFn.rvars`). Every lookup of a
    function's variables (`tyD`, `vlOf`, `fieldAt`, `baseFlags`, `varTy`,
    `viewEdges`) reads it. -/
def lastVar (rvs : VTab) (k : Nat) : Option VRec := rvs.tab.get k

/-- A list, the same, as its first cell (AGORA-1400). The kernel looks a
    reduction up in its cache only for the term it was asked about: a value
    stored in a structure, reached through a projection, is reduced again
    from its definition by every path that reaches it that way (a context a
    match arm rebuilds, a table a setup returns). Stored as `headNF v`,
    every path reaches `v` as the major premise of a case split, whose
    reduction the kernel caches: the value is computed once. -/
def headNF {α : Type} (l : List α) : List α :=
  match l with
  | [] => []
  | a :: r => a :: r

theorem headNF_eq {α : Type} (l : List α) : headNF l = l := by cases l <;> rfl

/-- A trie, the same, as its root (`headNF`'s reason). -/
def VTrie.nf (t : VTrie) : VTrie :=
  match t with
  | .nil => .nil
  | .node v l r => .node v l r

theorem VTrie.nf_eq (t : VTrie) : t.nf = t := by cases t <;> rfl

/-- A table of variables, the same, its fields each as its first cell
    (`headNF`'s reason). -/
def VTab.nf (t : VTab) : VTab :=
  match t with
  | ⟨l, tr⟩ => ⟨headNF l, tr.nf⟩

theorem VTab.nf_eq (t : VTab) : t.nf = t := by
  cases t; simp [VTab.nf, headNF_eq, VTrie.nf_eq]

/-- A function of the core IR: its header, its variables (id, kind, flags,
    type) and its statements, each its words. -/
structure CoreFn where
  name : W
  ret : W
  np : Nat
  file : W
  vars : List (Nat × Nat × Nat × W)
  body : List (List W)
  /-- `vars` by id, and last to first as the reader gathers them: what a
      variable's lookup (`lastVar`) and a walk over them read. -/
  rvars : VTab
  /-- The header's flags, as their word (bit 0 of the number: the body may
      use raw memory, an `unsafe` function where the file is the program's
      own; `fnUnsafe`), `0` where the header has none. AGORA-1068. -/
  flags : W
deriving DecidableEq, Repr

/-- A function's record, the same, its fields each as its first cell
    (`headNF`'s reason): its body and variables are read by every pass. -/
def CoreFn.nf (f : CoreFn) : CoreFn :=
  match f with
  | ⟨n, r, np, file, vars, body, rv, fl⟩ => ⟨n, r, np, file, headNF vars, headNF body, rv.nf, fl⟩

theorem CoreFn.nf_eq (f : CoreFn) : f.nf = f := by
  cases f; simp [CoreFn.nf, headNF_eq, VTab.nf_eq]

/-- A list's last element, from the head that comes before the rest. -/
def lastGo {α : Type} : α → List α → α
  | a, [] => a
  | _, b :: r => lastGo b r

/-- A list's last element (`List.getLast?`'s answer, by plain recursion:
    the kernel's run of it carries no proof of non-emptiness along). -/
def lastOf {α : Type} : List α → Option α
  | [] => none
  | a :: r => some (lastGo a r)

/-- A `v` line: `v id kind depth flags line value-block name type` (the
    name may be empty, so the type is the line's last word). -/
def readVar : List W → Option (Nat × Nat × Nat × W)
  | kV :: id :: kind :: _depth :: flags :: rest =>
    match natOf id, natOf kind, natOf flags, lastOf rest with
    -- a kind is one of 0–3 (parameter, binding, temporary, capture), as the
    -- translator's reader requires
    | some i, some k, some f, some ty => if k ≤ 3 then some (i, k, f, ty) else none
    | _, _, _, _ => none
  | _ => none

/-- An `fn` header's flags, the column after the file, as the word it is;
    a header with none (an older IR's, a witness's) has the flags `0`. They
    are read as a number where they are asked for, of the program's own
    functions (`fnUnsafe`): every header's flags read here cost the kernel
    a number a function, the library's too, for nothing. (The column after
    them, the generic an instance was made from, is not read.) -/
def fnFlags : List W → W
  | [] => 0x130
  | fl :: _ => fl
example : (0x130 : W) = enc "0" := by decide +kernel

/-- Is the function's body one that may use raw memory (bit 0 of its
    header's flags)? `none` where the flags are no number: refused, never
    read as 0 (stricter than the translator's reader, which notes them and
    reads 0: an `unsafe` function is told by this column). -/
def fnUnsafe (flags : W) : Option Bool :=
  match Nat.beq flags 0x130 with
  | true => some false      -- the flags `0`, nearly every function's: one comparison
  | false => (natOf flags).mapK (· % 2 == 1)

/-- No function of the program's own from index `i` on is `unsafe`, but the
    assumed ones (`A`); and each one's flags are a number. -/
def unsafeOk : Nat → List CoreFn → List Nat → Bool
  | _, [], _ => true
  | i, f :: fs, A =>
    match fnUnsafe f.flags with
    | some false => unsafeOk (i + 1) fs A
    | some true => A.containsK i && unsafeOk (i + 1) fs A
    | none => false

/-- What `readFns` hands a line: itself, for the lines after it. -/
abbrev RF := Option CoreFn → List (Nat × Nat × Nat × W) → List (List W) → List CoreFn →
    Option (List CoreFn)

/-- A line outside a function (`readFns`): a header opens one (a header
    cut short, and an `endfn` with none open, are refused); any other
    line is passed over. -/
def readOut (r : RF) (l : List W) (acc : List CoreFn) : Option (List CoreFn) :=
  match l with
  | w :: t =>
    if w == kFn then
      match t with
      | name :: ret :: np :: _line :: file :: tail =>
        match natOf np with
        | some n => r (some ⟨name, ret, n, file, [], [], VTab.nil, fnFlags tail⟩) [] [] acc
        | none => none
      | _ => none
    else if w == kEndfn then none
    else r none [] [] acc
  | [] => r none [] [] acc

/-- A line inside function `h` (`readFns`): `endfn` completes its record,
    a `v` line is a variable, any other line a statement of its body. -/
def readIn (r : RF) (l : List W) (h : CoreFn) (vs : List (Nat × Nat × Nat × W)) (body : List (List W))
    (acc : List CoreFn) : Option (List CoreFn) :=
  match l with
  | w :: _ =>
    if w == kEndfn then
      r none [] [] ({ h with vars := vs.reverseK, body := body.reverseK, rvars := VTab.of vs } :: acc)
    else if w == kFn then none
    else if w == kV then
      match readVar l with
      | some v => r (some h) (v :: vs) body acc
      | none => none
    else r (some h) vs (l :: body) acc
  | [] => r (some h) vs (l :: body) acc

/-- The functions of the IR, in order: each `fn` header, its `v` lines and
    its statements up to its `endfn`. Fails (`none`) on a function left
    open, an `endfn` with none open, or a malformed header or `v` line, as
    the translator does (fail closed). Lines outside a function (`ty`,
    `sum`, `virt`) are passed over here.

    The open function is its header's record, with no variable and no
    statement yet: those are gathered in two lists of their own, last
    first, and the record is completed once, at its `endfn`. A record
    rebuilt at every line had the kernel build, and keep, one record a
    line (AGORA-1068). -/
def readFns : Lines → Option CoreFn → List (Nat × Nat × Nat × W) → List (List W) → List CoreFn →
    Option (List CoreFn)
  | [], none, _, _, acc => some acc.reverseK
  | [], some _, _, _, _ => none
  | l :: ls, none, _, _, acc => readOut (readFns ls) l acc
  | l :: ls, some h, vs, body, acc => readIn (readFns ls) l h vs body acc

/-- The IR's functions, its words read once. -/
def fnsOfL (ls : Lines) : Option (List CoreFn) := readFns ls none [] [] []

def fnsOf (ir : IR) : Option (List CoreFn) := fnsOfL ir

/-! ### Witnesses -/

example : natOf (enc "123") = some 123 := by decide +kernel
example : natOf (enc "12a") = none := by decide +kernel
example : varOf (enc "v42") = some 42 := by decide +kernel
example : varOf (enc "v") = none := by decide +kernel

/-- A two-function IR read back (its words as numbers): names, parameter
    counts, variables and the statements, in order. -/
example : (fnsOf (encIR [["fn", "f", "i64", "1", "1", "a.nu", "0"],
    ["v", "0", "0", "0", "0", "1", "-1", "n", "i64"],
    ["scope"], ["ret", "v0"], ["end"], ["endfn"],
    ["fn", "main", "i64", "0", "3", "a.nu", "0"], ["scope"], ["ret", "c"], ["end"], ["endfn"],
    ["sum", "f", "1", "safe=1"]])).map (·.map (fun f => (f.name, f.np, f.vars.length, f.body.length)))
    = some [(enc "f", 1, 1, 3), (enc "main", 0, 0, 3)] := by decide +kernel

/-- A function left open, and an `endfn` with none open, are refused. -/
example : fnsOfL (strs [["fn", "f", "i64", "0", "1", "a.nu", "0"], ["scope"]]) = none := by decide +kernel
example : fnsOfL (strs [["endfn"]]) = none := by decide +kernel
/-- A header cut short, and a kind outside 0–3, are refused too. -/
example : fnsOfL (strs [["fn", "broken"]]) = none := by decide +kernel
example : fnsOfL (strs [["fn", "f", "i64", "0", "1", "a.nu", "0"],
    ["v", "0", "4", "0", "0", "1", "-1", "", "i64"], ["endfn"]]) = none := by decide +kernel

/-! ## Steps 2 and 4–9: the term of a program of numbers, buffers, views, closures, structs, options, destructor frames and channels (AGORA-1029)

`elabIR ir` (`elab` is a keyword of Lean) builds the A2 program and its
entry statement from the words of a core IR, for the **subset**: every
function of the program (the ones whose file is not the standard
library's, as the translator selects them) has only variables and
parameters of a type `tyOf` takes: a number (step 2); a buffer of numbers
(step 4: raw text `i8*`, a `String`, a `Vec` of a number type; A2's `.vec
.int`); a `Vec` of raw text (`%Vec__str`, `.vec (.slice .int)`) or a
`Slice` of a number type (`.slice .int`, step 5), or a slice literal of
numbers, or of structs of numbers, and its binding where only element
reads and loops reach its buffer (an owned `.vec`, `sliceLits`,
AGORA-1187); a closure type of the
program's (`.fn [σ] .any`, step 6); an option of such a type (`.sum .int
T`) or a struct of such fields (`.prod`, nested to the right; step 7); a
struct with a `% Drop` of the program's own (`.dtor f u`, step 8); a
channel of a number, a `String` or a `Vec` of numbers (`.lk (.prod (.vec
T) .int)`, step 9: its calls `.lockNew`, `.lockClone`, `.chanSend`,
`.chanRecv`, `.chanClose`). Raw text bound from a
view (`string_data`, an element of a `Vec` of raw text, a copy of such a
view) is a slice too (`viewVars`, the translator's `__view_vars`). A
result is a number, or a buffer or `Vec` handed over (owned), never a
slice. Its statements are among
`scope`/`if`/`else`/`loop`/`loopcond`/`foreach`/`end`, `line`, `drop`,
`break`, `continue`, `let k use|none|scalar …`, `let k call f …`,
`eval scalar|use|none …`, `eval call f …`, `assign vK use|none|scalar …`,
`ret c|-|vK`, (step 6) `let k closure f n caps…` and `let k|eval
callind n c args…`, and (step 7) `let k|assign vK agg -|T|F n ops…`
(a struct's or an option's literal), `payload vK T 0` (an option's
payload), `use vK/f` (a number field) and `match vK` with arms `T` and
`F` (AGORA-1187: or, on a number, `vK` or `c`, integer literals then
`_`, `goImatch`), where every call is of a function of the program or one
of the library calls `intrS` lowers (`vec_new`, `vec_push`, `vec_len`,
`vec_at`, `vec_free`, `string_from`, `string_len`, `string_free`,
`nurl_str_cat`, `nurl_str_len`; step 5: `string_data`, `slice_from_vec`,
`slice_len`, `nurl_println`, `vec_clear`, `vec_truncate`, `vec_reserve`,
`vec_shrink_to_fit`, `string_push_str`; step 6: `nurl_println_int`;
AGORA-1059, the runtime's calls that only read: `nurl_print`,
`nurl_eprint`, `nurl_eprintln` (as `nurl_println`), `nurl_print_int`,
`nurl_eprint_int`, `nurl_eprintln_int` (as `nurl_println_int`),
`nurl_str_eq`, `nurl_str_cmp`, `nurl_str_starts`, `nurl_str_ends`,
`nurl_str_find`, `nurl_str_to_int` (each text argument's read, the answer a
number the model does not track), `nurl_free_count`, `nurl_alloc_count`
(such a number), and the ones that answer fresh text: `nurl_str_int`,
`nurl_str_cat3`, `nurl_str_cat4`, `nurl_strdup`). A
closure's code (`__closure_…`) is a function of its environment, its
parameters and its captures by name; a literal packs the code with its
captures by value (`.pack`), a call through a closure value is `.callc` of
its type's interface, one function per closure type after the program's
own. A struct's literal is its fields' values nested in pairs (`.pair`),
a field read through the pairs into a temporary (`.fst`, `.snd`) where an
operand or a library call's argument names it; an option's literal is
`.inl`/`.inr`, its match a test of its tag (`.isl`) and its `T` arm's
payload lent (`.getr`). A buffer or a view moves
(`.var`), is borrowed by a cursor (`.borrow`), a Vec is copied into an
`inout` parameter, and a `drop` is the end of a scope. A view is a
`.view` of a buffer, a `foreach` a loop over a view of its Vec lending
each element (`.sat`), and a change of a Vec's elements in place an
`.edit` through a borrow of it. A value of a destructor type is bound by
`.letd x f r` (step 8): its scope's end runs the destructor `f`, the
program's `drop__X`, on it. Anything else is `none` (fail closed).

It is `packages/nurl-cert/src/tolean.nu`'s translation of that subset,
rule for rule, meant to make exactly the term it prints:
`tools/ncore/elab_parity.sh` compares the two over every certify program
and hole probe. The order the translator takes things in is kept,
because it numbers its fresh temporaries in that order: a `let` or an
`eval` translates the rest of its list before its own right-hand side; a
loop its body before its condition.

Where the translator reads a core IR nurlc does not print as if it were
well formed, `elabIR` refuses it (stricter, never laxer): a count or an id
that is not plain digits, two functions of one name, a function of the
program named as a library call the translator makes a construct of, a
`Vec` of anything but numbers and raw text, a slice of anything but
numbers, a slice handed back, a `let x` of a library call the translator
lowers by falling through to a call (`vec_push`, `vec_free`,
`vec_reserve`, `nurl_println`, …), a call whose result the summary says
is lent (but `string_data`'s), a change in place of a `foreach`'s element.
The checks the translator makes on what it translates are made here too,
the ones on code it then passes over included (a buffer, or a view of it,
named after its `drop`, `__views_of`; raw text that holds a view,
`__view_vars`, over the whole body). It does not read the IR's `ty`,
`virt` and `sum` lines past what the subset needs (a `d` drop flag: a
destructor type, which a value of is refused unless the program has its
`drop__`, steps 8 and 9; a `sum` line's keys). Step 6 adds, stricter: a
literal of a function not named as a closure's code, a closure type's
arguments spelled other than nurlc prints them, a closure's code naming a
variable it does not declare, variables not in id order in a program with
closures, a closure copied from another binding where its value is handed
back at once, a `let x` of `nurl_println_int`. Step 7 adds, stricter: a
struct whose fields' names repeat, a type nested deeper than `tyFuel`, a
field of a type that is no struct of the subset (a `Vec`'s handle), a
field of a struct of one field named other than its field, a struct named
like a number type behind its `%`, a `match` of other than two arms. Step 8
adds, stricter: a destructor `drop__X` whose `%X` is no struct's name of
the subset, a destructor type inside another type, a closure in a
destructor struct's field, a destructor value bound from a call through a
closure, a closure's code with a variable of a destructor type. Step 9
adds, stricter: a channel inside another type or a closure type, a
channel's element named by one letter (`i`, `u`, `b`), a `d` drop flag
on a type named other than `%` and a name.

Everything is total and reduces in the kernel: recursion is structural
(over a fuel bound by the body's length where a list is rebuilt), and
words are compared as numbers (with the keywords' numbers, `kLet` …) and
read as bytes (`wordOf`) where their text is needed: a variable, a count,
a type, a callee's name. -/

open A2

/-! ### Words -/

/-- `p` is a prefix of `a`. -/
def prefixN : List Nat → List Nat → Bool
  | [], _ => true
  | _ :: _, [] => false
  | p :: ps, a :: as => p == a && prefixN ps as

def startsB (w : W) (p : List Nat) : Bool := prefixN p (wordOf w)

def stdlibB : List Nat := [115, 116, 100, 108, 105, 98, 47]
def dropB : List Nat := [100, 114, 111, 112, 95, 95]
def closureB : List Nat := [95, 95, 99, 108, 111, 115, 117, 114, 101, 95]
example : stdlibB = bytesOf "stdlib/" ∧ dropB = bytesOf "drop__" ∧
    closureB = bytesOf "__closure_" := by decide +kernel

/-- The bound the core IR keeps its variable ids to (2^62, `core_id_max`). -/
def idMax : Nat := 4611686018427387904

/-- An id word (`let <k>`, `drop <k>`): digits, within the bound. -/
def idOf (w : W) : Option Nat :=
  match natOf w with
  | some k => if k ≤ idMax then some k else none
  | none => none

/-- A whole variable `v<k>` (no field path), within the bound. -/
def vref (w : W) : Option Nat :=
  match varOf w with
  | some k => if k ≤ idMax then some k else none
  | none => none

/-- The number types as bytes, for a type inside a name (`%Vec__i64`,
    `vec_push__i64`). -/
def intNamesB : List (List Nat) := [
  [105, 54, 52], [105, 49], [105, 51, 50], [105, 49, 54], [105, 56], [118, 111, 105, 100],
  [117, 54, 52], [117, 51, 50], [117, 49, 54], [117, 56], [102, 54, 52], [102, 51, 50],
  [100, 111, 117, 98, 108, 101], [102, 108, 111, 97, 116],
  -- (AGORA-2234) a SIMD vector, a value of numbers, by the language's name and
  -- by LLVM's
  [118, 49, 50, 56], [118, 50, 53, 54], [118, 53, 49, 50],
  [60, 52, 32, 120, 32, 105, 51, 50, 62], [60, 52, 32, 120, 32, 105, 54, 52, 62],
  [60, 56, 32, 120, 32, 105, 54, 52, 62]]

def intTyB (cs : List Nat) : Bool := intNamesB.anyK (· == cs)

/-- The number types as words, compared at once. -/
def intCodes : List W := [0x1343669, 0x13169, 0x1323369, 0x1363169, 0x13869, 0x164696f76, 0x1343675, 0x1323375, 0x1363175, 0x13875, 0x1343666, 0x1323366, 0x1656c62756f64, 0x174616f6c66]

/-- …a SIMD vector's (AGORA-2234), apart: few programs have one. -/
def vecCodes : List W := [0x138323176, 0x136353276, 0x132313576, 0x13e323369207820343c, 0x13e343669207820343c, 0x13e343669207820383c]

example : intCodes ++ vecCodes = intNamesB.map encB := by decide +kernel

/-- The IR's number types (`__int_ty`): each is A2's `int`. (A word of more than
    six bytes, as most types that are none are, is asked of the vectors' names
    alone: one comparison the kernel makes at once for the list's fourteen.) -/
def intTy (t : W) : Bool :=
  if Nat.ble t 0x1ffffffffffff then intCodes.containsK t || vecCodes.containsK t else vecCodes.containsK t

example : intCodes.all (Nat.ble · 0x1ffffffffffff) = true := by decide +kernel

example : intNamesB = ["i64", "i1", "i32", "i16", "i8", "void", "u64", "u32", "u16", "u8",
    "f64", "f32", "double", "float", "v128", "v256", "v512", "<4 x i32>", "<4 x i64>", "<8 x i64>"].map bytesOf := by decide +kernel

def vecTyB : List Nat := [37, 86, 101, 99, 95, 95]
example : vecTyB = bytesOf "%Vec__" := by decide +kernel

def sliceTyB : List Nat := [37, 83, 108, 105, 99, 101, 95, 95]
def strB : List Nat := [115, 116, 114]
example : sliceTyB = bytesOf "%Slice__" ∧ strB = bytesOf "str" := by decide +kernel

/-- An element type of a `Vec` of the subset, as A2's (`__lean_ty` of the
    name's last part): a number, or `str`, raw text held in a value, a view
    (`(.slice .int)`). -/
def elemTy (cs : List Nat) : Option Ty :=
  if intTyB cs then some .int else if cs == strB then some (.slice .int) else none

def i8pB : List Nat := [105, 56, 42]
def stringTyB : List Nat := [37, 83, 116, 114, 105, 110, 103]
example : i8pB = bytesOf "i8*" ∧ stringTyB = bytesOf "%String" := by decide +kernel

/-- `tyOf` below, of a type given as its bytes (an argument or the result
    of a closure type, step 6): the same answer on the same text. -/
def tyOfB (cs : List Nat) : Option Ty :=
  if intTyB cs then some .int
  else if cs == i8pB || cs == stringTyB then some (.vec .int)
  else if prefixN vecTyB cs then (elemTy (cs.drop 6)).mapK .vec
  else if prefixN sliceTyB cs && intTyB (cs.drop 8) then some (.slice .int)
  else none

/-! #### Closure types (step 6)

A closure type is `{ R (i8*, A1, A2…)*, i8* }`: code taking the
environment (`i8*`) and the arguments, and the environment (`__clo_sig`).
The translator makes it A2's `.fn [σ] .any`, where `σ` is the program's
interface for that type: one per closure type, after the program's own
functions, in the order the translator first meets the type
(`__clo_index`). -/

def cloHeadB : List Nat := [123, 32]
def cloTailRevB : List Nat := [125, 32, 42, 56, 105, 32, 44]
def cloRecvB : List Nat := [32, 40, 105, 56, 42]
example : cloHeadB = bytesOf "{ " ∧ cloTailRevB = (bytesOf ", i8* }").reverse ∧
    cloRecvB = bytesOf " (i8*" := by decide +kernel

/-- The first place `p` starts at in a text, counted from `i`. -/
def findB (p : List Nat) : List Nat → Nat → Option Nat
  | [], _ => none
  | c :: cs, i => if prefixN p (c :: cs) then some i else findB p cs (i + 1)

/-- The pieces of a text between its bytes `sep`. -/
def piecesAt (sep : Nat) : List Nat → List Nat → List (List Nat)
  | [], cur => [cur.reverseK]
  | ch :: r, cur => if ch == sep then cur.reverseK :: piecesAt sep r [] else piecesAt sep r (ch :: cur)

/-- ASCII whitespace, as the reader splits a summary's words. -/
def isWs (c : Nat) : Bool :=
  c == 32 || (9 ≤ c && c ≤ 13) || (28 ≤ c && c ≤ 31)

/-- ` addrspace(0)*`, the end of an argument passed by its address. -/
def addrSpaceB : List Nat := [32, 97, 100, 100, 114, 115, 112, 97, 99, 101, 40, 48, 41, 42]
example : addrSpaceB = bytesOf " addrspace(0)*" := by decide +kernel

/-- An argument of a closure type, after its `,`: one space, then a word
    with no whitespace. -/
def cloArgB : List Nat → Option (List Nat)
  | 32 :: a@(_ :: _) =>
    if !a.anyK isWs then some a
    -- (AGORA-1319, the translator's same) an argument the closure takes
    -- `inout`, passed by its address (`%P addrspace(0)*`): a value of `%P`
    else
      let n := a.length - 14
      if 14 < a.length && a.drop n == addrSpaceB && a.head? == some 37 &&
        !((a.take n).anyK fun b => isWs b || b == 42 || b == 123 || b == 40) then some (a.take n)
      else none
  | _ => none

/-- A closure type's result and arguments, as text (`__clo_sig`): the type
    starts `{ ` and ends `, i8* }`; the result is what comes before the
    first ` (i8*`, the arguments the pieces between it and `)*`. The
    translator splits them at each `,`, drops the whitespace around a piece
    and skips an empty one; here each argument must be written `, A` (one
    space, a word with no whitespace), as nurlc prints it (stricter). -/
def cloSigB (cs : List Nat) : Option (List (List Nat)) :=
  if !(prefixN cloHeadB cs && prefixN cloTailRevB cs.reverseK) then none
  else
    let head := (cs.drop 2).take (cs.length - 9)
    match findB cloRecvB head 0 with
    | none => none
    | some k =>
      let rest := head.drop (k + 5)
      if !prefixN [42, 41] rest.reverseK then none        -- ends ")*"
      else match piecesAt 44 (rest.take (rest.length - 2)) [] with
        | [] :: ps => (ps.mapM cloArgB).mapK (head.take k :: ·)
        | _ => none

/-- (AGORA-1319, the translator's `__clo_sig2`) Which of a closure type's
    result and arguments, in `cloSigB`'s order, are an argument passed by
    its address (`%P addrspace(0)*`: one the closure takes `inout`); none
    where `cloSigB` takes no argument that way. -/
def cloAddrsB (cs : List Nat) : List Bool :=
  if !(prefixN cloHeadB cs && prefixN cloTailRevB cs.reverseK) then []
  else
    let head := (cs.drop 2).take (cs.length - 9)
    match findB cloRecvB head 0 with
    | none => []
    | some k =>
      let rest := head.drop (k + 5)
      match piecesAt 44 (rest.take (rest.length - 2)) [] with
      | [] :: ps => false :: ps.mapK fun p =>
          match p with
          | 32 :: a => (cloArgB p).isSome && a.anyK isWs
          | _ => false
      | _ => []

/-- The program's closure types, in the order the translator first meets
    them, each as its bytes: closure type `k` is A2's `.fn [base + k] .any`,
    its interface the program's function `base + k` (after the program's
    own functions, `base` of them). -/
structure CloTab where
  base : Nat
  tys : List (List Nat)
  /-- The IR's top-level lines (step 7: a struct's fields are read off its
      last `ty` line). -/
  tyls : List (List W)
  /-- The program's destructor types (step 8): each `%X` with a `drop__X`
      of the program's own, and that function's index (`dtorsOf`); and
      (step 9) each other type whose `ty` line's drops say `d`, with none
      (`dOnlyOf`: a destructor the translation does not see). -/
  dts : List (W × Option Nat)
  /-- (step 10) Does the program spawn (`threaded`: `thread_spawn_owned` in
      a function of its own)? Then threads, results and spawned closures
      are read as A3's. -/
  thr : Bool
  /-- (step 10) The closure codes a spawn runs, by name, in the order the
      translator first meets them (`spawned`): wrapper `j` runs code `j`. -/
  spawned : List W
  /-- (AGORA-1054) The run-once closures' codes, by name (`takec`,
      `takeCodeB`): each takes its environment `inout .replace`, in which a
      capture it takes over is an option. -/
  tk : List W := []
  /-- (AGORA-1054) Each closure code's type (its first literal's binding's,
      `__clo_unions`), and per type the union over its codes of what they
      do to each parameter and of their `vholds` pairs (`cuTab`). -/
  cc : List (W × W) := []
  cu : List (W × List Nat × List Nat) := []
  /-- (AGORA-1054) Each closure code's lending captures (`lendCaps`):
      held by its environment as a view of the literal's parameter. -/
  lc : List (W × List Nat) := []
  /-- (AGORA-1187) Each closure code's static captures (`statCaps`): raw
      text held by its environment as a view of a literal's static text. -/
  sc : List (W × List Nat) := []
  /-- (AGORA-1676) Does a function of the program's own store into a field of
      a struct (`fieldStoredB`)? Then A2 tracks no number a struct's field
      holds, as it tracks none a buffer holds: every read of one is a number
      the model does not know (`.any`, `fieldTemp`), so a store of one
      changes nothing A2 sees (`fstoreS`). -/
  nst : Bool := false
  /-- (AGORA-2136) Does a library function write numbers through a view
      (`numWritesB`)? Its stub does not say so, so a loop's element is any
      number (`goEach`). -/
  nwr : Bool := false
  /-- (AGORA-2136) And does a function of the program's own read an element of
      a slice as the model holds it (`eltReadB`)? Then the stub says it. -/
  ner : Bool := false
  /-- (AGORA-2151) The parameters, `Vec`s of numbers or (AGORA-2258) structs
      with such fields, that a function of the program's own changes only by writing numbers over numbers
      (`numsWritten`), by function: read only, as A2 sees them. -/
  nsp : List (W × Nat) := []
  /-- (AGORA-1644) The parameters taken `inout` that change as a whole, or may
      (`keepsInout`), by function: A2's `inout`, whatever the summary says of
      the numbers in their fields. -/
  kio : List (W × Nat) := []
  /-- (AGORA-1625) The slice parameters of numbers that a function of the
      program's own takes as views and only reads, itself or by handing them
      on (`sliceHands`), by function. -/
  slh : List (W × Nat) := []
  /-- (AGORA-2103) The parameters whose elements' buffers alone may move, by
      their function's summary, that it hands on whole to one that takes a
      parameter `inout .drop` (`raiseOf`), by function: `.drop` too. -/
  rz : List (W × Nat) := []
  /-- (AGORA-2282) The parameters, structs, of which a function of the
      program's own changes some fields and no more (`fieldsChanged`), by
      function, with the paths of those fields. -/
  cfs : List (W × Nat × List (List Bool)) := []

def indexOfB (xs : List (List Nat)) (x : List Nat) : Option Nat :=
  match xs with
  | [] => none
  | y :: ys => if y == x then some 0 else (indexOfB ys x).mapK (· + 1)

/-- (AGORA-1319) `lent:`: a closure type's interface at class `lent`. -/
def lentB : List Nat := [108, 101, 110, 116, 58]

/-- (AGORA-1319) Is closure type `t` of class `lent` (`__lent_ty`)? The
    translation meets such a type at its `lent:` interface only. -/
def CloTab.lentTy (cl : CloTab) (t : W) : Bool := (indexOfB cl.tys (lentB ++ wordOf t)).isSome

/-! #### Options and structs (step 7)

An option is `{ i1, T }` (`__lean_ty`): A2's `.sum .int T`, `None` the
first variant. A struct is a type named `%S` with a `ty` line of fields:
its fields' types nested in pairs to the right (`_struct_ty`), one field
its field's type (A2 has no one-element tuple). -/

def optHeadB : List Nat := [123, 32, 105, 49, 44, 32]
def optTailRevB : List Nat := [125, 32]
def chanTyB : List Nat := [37, 67, 104, 97, 110, 110, 101, 108, 95, 95]
def strTyB : List Nat := [37, 115, 116, 114]
example : optHeadB = bytesOf "{ i1, " ∧ optTailRevB = (bytesOf " }").reverse ∧
    chanTyB = bytesOf "%Channel__" ∧ strTyB = bytesOf "%str" := by decide +kernel

/-- A type the translator reads as a closure type, well formed or not
    (`__clo_sig`: it starts `{ `, ends `, i8* }` and holds ` (i8*`). -/
def cloShaped (cs : List Nat) : Bool :=
  prefixN cloHeadB cs && prefixN cloTailRevB cs.reverseK && (findB cloRecvB cs 0).isSome

/-- An option type: `{ i1, ` … ` }`, and not closure-shaped (the translator
    asks `__clo_sig` first). -/
def optB (cs : List Nat) : Bool :=
  prefixN optHeadB cs && prefixN optTailRevB cs.reverseK && !cloShaped cs

/-- An option's payload type, the text between `{ i1, ` and ` }`. -/
def optInner (cs : List Nat) : List Nat := (cs.drop 6).take (cs.length - 8)

/-- A name `__lean_ty` reads as a struct's (its `ty` line's fields): it
    starts `%` and is none of the types the translator takes before it
    (`%Vec__…`, `%Channel__…`, `%str`, `%Slice__…`, `%String`), nor a
    number type behind its `%`s (the translator takes `%i64` for a number;
    `elabIR` refuses it, stricter). `%String` is no struct here either,
    though the IR has a `ty` line for it (`ctl i8*`): a place `v/ctl` of a
    String, which the translator would read as the whole String (one field,
    read without its name), is refused (stricter, as a `Vec`'s handle). -/
def structNameB (cs : List Nat) : Bool :=
  match cs with
  | 37 :: _ =>
    !prefixN vecTyB cs && !prefixN sliceTyB cs && !prefixN chanTyB cs && cs != strTyB &&
    cs != stringTyB && !intTyB (cs.dropWhile (· == 37))
  | _ => false

/-- `n` name–type pairs. -/
def pairsN : Nat → List W → List (W × W)
  | 0, _ => []
  | k + 1, a :: b :: r => (a, b) :: pairsN k r
  | _ + 1, _ => []

/-- A `ty` line's fields, as the reader reads them (`__cr_ty`): after the
    type arguments (`A n` and `n` words), `F n` and `n` pairs. (`topOk` has
    checked every `ty` line's shape.) -/
def tyFieldsW (rest : List W) : List (W × W) :=
  let fs := match rest with
    | kA :: na :: more => more.drop ((natOf na).getD 0)
    | _ => rest
  match fs with
  | kF :: nf :: r => pairsN ((natOf nf).getD 0) r
  | _ => []

/-- The type a `ty` line is of, and the line. -/
def tyLine : List W → Option (W × List W)
  | kTy :: name :: rest => some (name, kTy :: name :: rest)
  | _ => none

/-- The last `ty` line of type `t`. -/
def lastTyLine (tyls : List (List W)) (t : W) : Option (List W) := lastOfName tyLine tyls t

/-- The type a `ty` line is of, and its drops. -/
def tyDropsLine : List W → Option (W × W)
  | kTy :: name :: _ :: drops :: _ => some (name, drops)
  | _ => none

/-- The drops of type `t`'s last `ty` line. -/
def dropsOf (tyls : List (List W)) (t : W) : Option W := lastOfName tyDropsLine tyls t

/-- The type a `ty` line is of, and its fields. -/
def tyFieldLine : List W → Option (W × List (W × W))
  | kTy :: name :: _ :: _ :: _ :: rest => some (name, tyFieldsW rest)
  | _ => none

/-- The fields of type `t` (name, type): its last `ty` line's (the reader's
    `ty_of`, `core_ty_index`), none without one. -/
def fieldsOf (tyls : List (List W)) (t : W) : Option (List (W × W)) :=
  lastOfName tyFieldLine tyls t

/-- Does byte `c` occur in `cs`? (`Nat.beq` a byte, as `dkB`.) -/
def byteInB (c : Nat) : List Nat → Bool
  | [] => false
  | d :: ds => Nat.beq d c || byteInB c ds

/-- (AGORA-1304) Do a `ty` line's drops say `s` (nurlc's `__core_lib_state`:
    a share of a standard library handle's state that holds and runs nothing
    of the program's own) and `l`, and not `k` (`__lib_state_drops`)? -/
def libStateDropsB (cs : List Nat) : Bool :=
  byteInB 115 cs && byteInB 108 cs && !byteInB 107 cs

/-- (AGORA-1304) The drops of `t`'s last `ty` line, where `t` is such a
    share (`__lib_state`; none without a line). `%Thread` is not taken (the
    translator reads it as a number where the program spawns, and `tyR` does
    not know whether it does). -/
def libStateD (tyls : List (List W)) (t : W) : Option (List Nat) :=
  if t == 0x164616572685425 then none
  else match dropsOf tyls t with
  | some d => let b := wordOf d; if libStateDropsB b then some b else none
  | none => none

/-- Is it one? -/
def libStateB (tyls : List (List W)) (t : W) : Bool := (libStateD tyls t).isSome

/-- (AGORA-1644, the translator's `__lib_opaque`) Do a `ty` line's drops say
    `o` (nurlc's `__core_lib_opaque`: a library handle that holds values of
    the program's own and runs none of its code where it is copied or
    released), or `p` (AGORA-2235: none but their destructors, where its last
    share ends), and `l`, and not `k`? -/
def opaqueDropsB (cs : List Nat) : Bool :=
  (byteInB 111 cs || byteInB 112 cs) && byteInB 108 cs && !byteInB 107 cs

/-- `%Shared__`. -/
def sharedTyB : List Nat := [37, 83, 104, 97, 114, 101, 100, 95, 95]
example : sharedTyB = bytesOf "%Shared__" := by decide +kernel

/-- The A2 type of a library handle whose state the term does not see, by
    its last `ty` line's drops: (AGORA-1639, `__lib_share_ty`) a lock
    block's share where two threads may use the shares at once (`t`: a
    `Mutex`, a `Locked T`, an `Arc T`), a type that synchronises itself
    (`Ty.sync`); else a cell's (a `Regex`, a `File`). (AGORA-1644,
    `__lib_opaque_ty`) One that holds the program's values, not `Shared T`
    itself (`sharedPay`), the same, or, where a copy is no share (`h`: a
    `HashMap`), an owned buffer of such shares. -/
def libShareTy (tyls : List (List W)) (t : W) : Option Ty :=
  if t == 0x164616572685425 then none
  else match dropsOf tyls t with
  | some d =>
    let b := wordOf d
    if libStateDropsB b || (opaqueDropsB b && !prefixN sharedTyB (wordOf t)) then
      if libStateDropsB b || byteInB 104 b then some (if byteInB 116 b then .lk .int else .cell .int)
      else some (.vec (.cell .int))
    else none
  | none => none

example : libStateB [["ty", "%T", "0", "1c-h---ls", "T", "A", "0", "F", "1", "ctl", "%Shared__I", "V", "0"].map enc] (enc "%T") = true ∧
    libStateB [["ty", "%T", "0", "1cdh---ls", "T", "A", "0", "F", "1", "ctl", "%Shared__I", "V", "0"].map enc] (enc "%T") = true ∧
    libStateB [["ty", "%T", "0", "1c-h---l-", "T", "A", "0", "F", "1", "ctl", "%Shared__I", "V", "0"].map enc] (enc "%T") = false ∧
    libStateB [["ty", "%T", "0", "1c-h--k-s", "T", "A", "0", "F", "1", "ctl", "%Shared__I", "V", "0"].map enc] (enc "%T") = false ∧
    libStateB [["ty", "%Thread", "0", "1c-h---ls", "Thread", "A", "0", "F", "1", "ctl", "%Shared__I", "V", "0"].map enc] (enc "%Thread") = false ∧
    libStateB [] (enc "%T") = false ∧ (0x164616572685425 : W) = enc "%Thread" := by decide +kernel

/-- (AGORA-1187) `Shared`, `s`, `str`, `%str`, and `%Shared__`. -/
def kSharedW : W := 0x1646572616853
def kSW : W := enc "s"
def kStrW : W := enc "str"
def kPctStrW : W := enc "%str"
def sharedPfxB : List Nat := bytesOf "%Shared__"
example : kSharedW = enc "Shared" := by decide +kernel

/-- (AGORA-1187) The payload of the standard library's `Shared T`
    (`__lean_ty`'s `%Shared__` case): a type named `%Shared__…` whose last
    `ty` line has base `Shared`, one type argument, and a library drop
    (`l`); none for any other. -/
def sharedPay (tyls : List (List W)) (t : W) : Option W :=
  if !prefixN sharedPfxB (wordOf t) then none else
  match lastTyLine tyls t with
  | some (_ :: _ :: _ :: drops :: base :: kA :: na :: targ :: _) =>
    if base == kSharedW && natOf na == some 1 && (wordOf drops).containsK 108 then some targ else none
  | _ => none

/-- (AGORA-1738) `Arc`, `%Arc__`, and the word `[arc` that marks, in the types
    being expanded, that an `Arc`'s payload is written out. -/
def kArcW : W := enc "Arc"
def arcPfxB : List Nat := [37, 65, 114, 99, 95, 95]
def kArcM : W := 0x16372615b
example : arcPfxB = bytesOf "%Arc__" ∧ kArcM = enc "[arc" := by decide +kernel

/-- (AGORA-1738) The type a `ty` line is of, and whether that is a standard
    library's `Arc T`: base `Arc`, one type argument, drops with `l`, `h` and
    `t` and without `k`. -/
def arcLine0 : List W → Option (W × Bool)
  | kTy :: name :: _ :: drops :: base :: kA :: na :: _ =>
      let d := wordOf drops
      some (name, base == kArcW && natOf na == some 1 && byteInB 108 d && byteInB 104 d && byteInB 116 d && !byteInB 107 d)
  | kTy :: name :: _ => some (name, false)
  | _ => none

/-- …and the word of that `T`. -/
def arcLine : List W → Option (W × Option W)
  | kTy :: name :: _ :: drops :: base :: kA :: na :: targ :: _ =>
      let d := wordOf drops
      some (name, if base == kArcW && natOf na == some 1 && byteInB 108 d && byteInB 104 d && byteInB 116 d && !byteInB 107 d then
        some targ else none)
  | kTy :: name :: _ => some (name, none)
  | _ => none

/-- (AGORA-1738) The payload of the standard library's `Arc T` (`__arc_pay`):
    a type named `%Arc__…` whose last `ty` line has base `Arc`, one type
    argument, drops with `l`, `h` and `t` and without `k`; none for any
    other, nor for raw text. -/
def arcPay (tyls : List (List W)) (t : W) : Option W :=
  if !prefixN arcPfxB (wordOf t) then none else
  match lastOfName arcLine tyls t with
  | some (some pay) =>
    if (findB i8pB (wordOf pay) 0).isSome || pay == kStrW || pay == kPctStrW || pay == kSW then none else some pay
  | _ => none

/-- Is `t` such an `Arc` (`arcPay`), its payload raw text or not? -/
def arcPay0 (tyls : List (List W)) (t : W) : Bool :=
  prefixN arcPfxB (wordOf t) && (match lastOfName arcLine0 tyls t with | some b => b | none => false)

-- (a line that is no `ty` line says nothing of a type, whatever its name; and
-- a field's count is no type argument's)
example :
    let arc := ["ty", "%Arc__i64", "0", "1c-ht--l--", "Arc", "A", "1", "i64", "F", "1", "ctl", "i8*", "V", "0"].map enc
    let sum := ["sum", "%Arc__i64", "0"].map enc
    let plain := ["ty", "%Arc__i64", "0", "1c-ht--l--", "Arc", "F", "1", "x", "i64", "V", "0"].map enc
    arcPay [arc, sum] (enc "%Arc__i64") = some (enc "i64") ∧ arcPay0 [arc, sum] (enc "%Arc__i64") = true ∧
    arcPay [plain] (enc "%Arc__i64") = none ∧ arcPay0 [plain] (enc "%Arc__i64") = false := by decide +kernel

/-- (AGORA-1738, `__arc_pay_ok`) Is the type one an `Arc`'s payload may be:
    built of numbers, buffers, pairs, sums, lock and `Arc` shares (no cell
    share, which two threads may not use at once)? -/
def arcPayB : Ty → Bool
  | .int => true
  | .lk t => arcPayB t
  | .arc t => arcPayB t
  | .vec t => arcPayB t
  | .prod a b => arcPayB a && arcPayB b
  | .sum a b => arcPayB a && arcPayB b
  | _ => false

/-- (AGORA-1299) `Box` and `%Box__`. -/
def kBoxW : W := enc "Box"
def boxPfxB : List Nat := bytesOf "%Box__"

/-- (AGORA-1299, the translator's `__std_box`) Is `t` the standard library's
    `Box T`: a type named `%Box__…` whose last `ty` line has base `Box`, one
    type argument, and a library drop (`l`)? -/
def boxStdB (tyls : List (List W)) (t : W) : Bool :=
  prefixN boxPfxB (wordOf t) &&
  match lastTyLine tyls t with
  | some (_ :: _ :: _ :: drops :: base :: kA :: na :: _) =>
    base == kBoxW && natOf na == some 1 && (wordOf drops).containsK 108
  | _ => false

example : boxStdB [["ty", "%Box__E", "0", "1c-----l", "Box", "A", "1", "%E", "F", "1", "ptr", "i8*", "V", "0"].map enc] (enc "%Box__E") = true ∧
    boxStdB [["ty", "%Box__E", "0", "1c------", "Box", "A", "1", "%E", "F", "1", "ptr", "i8*", "V", "0"].map enc] (enc "%Box__E") = false ∧
    boxStdB [["ty", "%Box__E", "0", "1c-----l", "Box", "A", "1", "%E", "F", "1", "ptr", "i8*", "V", "0"].map enc] (enc "%E") = false ∧
    boxStdB [["ty", "%Box__E", "0", "1c-----l", "Box", "F", "1", "x", "i64", "V", "0"].map enc] (enc "%Box__E") = false := by decide +kernel

/-- (AGORA-1187) A payload a cell may hold, as `__cell_pay_ok` reads its
    text: built of numbers, buffers, pairs, sums, lock and cell shares
    (no view, no closure, no guard, no destructor value: `Ty.ok` of
    `.cell`). -/
def cellPayB : Ty → Bool
  | .int => true
  | .vec t => cellPayB t
  | .prod a b => cellPayB a && cellPayB b
  | .sum a b => cellPayB a && cellPayB b
  | .lk t => cellPayB t
  | .cell t => cellPayB t
  | .arc t => cellPayB t
  | _ => false

example : sharedPay [["ty", "%Shared__R", "0", "1c-h---l", "Shared", "A", "1", "%R", "F", "1", "ctl", "i8*", "V", "0"].map enc] (enc "%Shared__R") = some (enc "%R") ∧
    sharedPay [["ty", "%Shared__R", "0", "1c-h----", "Shared", "A", "1", "%R", "F", "1", "ctl", "i8*", "V", "0"].map enc] (enc "%Shared__R") = none ∧
    sharedPay [["ty", "%Shared__R", "0", "1c-h---l", "Shared", "A", "1", "%R", "F", "1", "ctl", "i8*", "V", "0"].map enc] (enc "%R") = none := by decide +kernel

/-- AGORA-1101: does type `t`'s `ty` line say `l` (a type the standard
    library defines, whose raw pointers the library manages), or has `t` no
    `ty` line (fail closed)? (`__lib_ty`; its last line, as `fieldsOf` and
    the reader's `core_ty_index`.) -/
def libTyB (tyls : List (List W)) (t : W) : Bool :=
  match dropsOf tyls t with
  | some d => (wordOf d).containsK 108
  | none => true

example : libTyB [["ty", "%S", "2", "0-------", "S", "A", "0", "F", "1", "x", "i8*", "V", "0"].map enc] (enc "%S") = false ∧
    libTyB [["ty", "%String", "0", "1c-----l", "String", "A", "0", "F", "1", "ctl", "i8*", "V", "0"].map enc] (enc "%String") = true ∧
    libTyB [] (enc "%S") = true := by decide +kernel

/-- A closure's environment of captures of types `tys` (`__env_ty`), and a
    struct of two fields or more (`_struct_ty`): a number for none, the one,
    or pairs nested to the right. -/
def envTy : List Ty → Ty
  | [] => .int
  | [t] => t
  | t :: ts => .prod t (envTy ts)

/-- No word twice. -/
def nodupB : List W → Bool
  | [] => true
  | x :: xs => !xs.containsK x && nodupB xs

/-- A result's members (`__result_split`): the place of the comma between
    them at the top level, followed by a space; none for an option's one
    member. The depth is the translator's signed one, `up - down`: the
    brackets opened and closed so far, two numbers (an `Int` would bring
    `Classical.choice` into every proof that reads a type). -/
def resultSplitGo : List Nat → Nat → Nat → Nat → Option Nat
  | [], _, _, _ => none
  | c :: rest, up, down, k =>
    let up' := if c == 123 || c == 40 then up + 1 else up
    let down' := if c == 125 || c == 41 then down + 1 else down
    if up' == down' && c == 44 && (match rest with | 32 :: _ => true | _ => false) then some k
    else resultSplitGo rest up' down' (k + 1)

/-- A result type (`__is_result`): `{ i1, T, E }`. -/
def isResultB (cs : List Nat) : Bool :=
  prefixN optHeadB cs && prefixN optTailRevB cs.reverseK && (resultSplitGo (optInner cs) 0 0 0).isSome

/-- `n` variants' payload types (each a name, a count and that many types). -/
def varTysGo : Nat → List W → Option (List W)
  | 0, _ => some []
  | n + 1, _ :: kc :: rest => do
    let k ← natOf kc
    if rest.length < k then none
    let more ← varTysGo n (rest.drop k)
    pure (rest.take k ++ more)
  | _ + 1, _ => none

/-- An enum such as `%ThreadErr` or `%ParseErr` (`__scalar_enum`): one of
    no fields whose variants carry only numbers, at least one (stricter: the
    translator also takes the one-letter names, and a type of no fields and
    no variants, which is no enum, AGORA-1187). -/
def scalarEnumB (tyls : List (List W)) (t : W) : Bool :=
  match lastTyLine tyls t with
  | some (kTy :: _ :: _ :: _ :: _ :: rest) =>
    let fs := match rest with
      | kA :: na :: more => more.drop ((natOf na).getD 0)
      | _ => rest
    match fs with
    | kF :: nf :: r =>
      if natOf nf != some 0 then false
      else match r with
        | kVV :: nv :: vs => match natOf nv with
          | some (k + 1) => match varTysGo (k + 1) vs with
            | some ts => ts.allK intTy
            | none => false
          | _ => false
        | _ => false
    | _ => false
  | _ => false

/-- (AGORA-2252, the translator's `__nums_copy`) Is a value of type `t` numbers
    alone, so that a copy of one holds nothing of where it was read: a number,
    an enum of numbers, or a struct of such, `n` deep? -/
def plainB (tyls : List (List W)) : Nat → W → Bool
  | 0, _ => false
  | n + 1, t => intTy t || scalarEnumB tyls t || match fieldsOf tyls t with
    | some (f :: fs) => (wordOf t).head? == some 37 && (f :: fs).allK fun e => plainB tyls n e.2
    | _ => false

/-- `n` variants, each its name and its payload types (AGORA-1187). -/
def enumVarsGo : Nat → List W → Option (List (W × List W))
  | 0, _ => some []
  | n + 1, nm :: kc :: rest => do
    let k ← natOf kc
    if rest.length < k then none
    let more ← enumVarsGo n (rest.drop k)
    pure ((nm, rest.take k) :: more)
  | _ + 1, _ => none

/-- (AGORA-1187) A data enum (`__denum`): a type of no fields and two
    variants or more, not `scalarEnumB`'s; its variants, each its name and
    its payload types. -/
def enumVars (tyls : List (List W)) (t : W) : Option (List (W × List W)) :=
  if scalarEnumB tyls t then none
  else match lastTyLine tyls t with
  | some (kTy :: _ :: _ :: _ :: _ :: rest) =>
    let fs := match rest with
      | kA :: na :: more => more.drop ((natOf na).getD 0)
      | _ => rest
    match fs with
    | _ :: nf :: _ :: nv :: vs =>
      if natOf nf != some 0 then none
      else match natOf nv with
        | some (k + 2) => enumVarsGo (k + 2) vs
        | _ => none
    | _ => none
  | _ => none

/-- (AGORA-1305, the translator's `__plain_enum`) An enum whose variants
    carry nothing, two or more of them, and no field: its variants' names.
    (AGORA-1317) …or carry numbers alone (`intTy`), which the model does not
    track either (`rhsPayload`). -/
def plainVars (tyls : List (List W)) (t : W) : Option (List W) :=
  match lastTyLine tyls t with
  | some (kTy :: _ :: _ :: _ :: _ :: rest) =>
    let fs := match rest with
      | kA :: na :: more => more.drop ((natOf na).getD 0)
      | _ => rest
    match fs with
    | _ :: nf :: _ :: nv :: vs =>
      if natOf nf != some 0 then none
      else match natOf nv with
        | some (k + 2) => (enumVarsGo (k + 2) vs).bind fun v =>
          if v.allK (·.2.allK intTy) then some (v.mapK (·.1)) else none
        | _ => none
    | _ => none
  | _ => none

/-- (AGORA-1317) The variants of a `plainVars` enum, each its name and its
    payload types; none for any other type. -/
def enumVarsOfPlain (tyls : List (List W)) (t : W) : Option (List (W × List W)) :=
  match plainVars tyls t, lastTyLine tyls t with
  | some _, some (kTy :: _ :: _ :: _ :: _ :: rest) =>
    let fs := match rest with
      | kA :: na :: more => more.drop ((natOf na).getD 0)
      | _ => rest
    match fs with
    | _ :: _ :: _ :: nv :: vs => (natOf nv).bind fun k => enumVarsGo k vs
    | _ => none
  | _, _ => none

/-- Types nested in sums to the right (`__enum_ty`): the one, or
    `sum t (sumR ts)`. -/
def sumR : List Ty → Ty
  | [] => .int
  | [t] => t
  | t :: ts => .sum t (sumR ts)

/-- The members of `n + 1` sums nested to the right (the inverse of
    `sumR` on `n + 1` members). -/
def sumParts : Nat → Ty → Option (List Ty)
  | 0, t => some [t]
  | n + 1, .sum a b => (sumParts n b).mapK (a :: ·)
  | _ + 1, _ => none

/-- The place of word `x` in `xs`, its first. -/
def indexOfW : List W → W → Option Nat
  | [], _ => none
  | y :: ys, x => if y == x then some 0 else (indexOfW ys x).mapK (· + 1)

/-- The type a `ty` line is of, and its one type argument. -/
def tyArgLine : List W → Option (W × W)
  | kTy :: name :: _ :: _ :: _ :: kA :: na :: a :: _ => if natOf na == some 1 then some (name, a) else none
  | _ => none

/-- `%Vec__`'s and `%Box__`'s elements that have no type of their mangled
    name: an option's (`opt_`) and a result's (`rs_`). -/
def sumNameB (nm : List Nat) : Bool := prefixN (bytesOf "opt_") nm || prefixN (bytesOf "rs_") nm

/-- (AGORA-2244, the translator's `__elem_name`) The element type that the
    last part `nm` of an instance's name names: the type of that name, and of
    an option or a result what the `ty` line of `%Vec__nm`, else of
    `%Box__nm`, has for its type argument. -/
def elemW (tyls : List (List W)) (nm : List Nat) : W :=
  if sumNameB nm then
    let arg (pfx : List Nat) := (lastOfName tyArgLine tyls (encB (pfx ++ nm))).bind fun a =>
      if prefixN optHeadB (wordOf a) then some a else none
    match arg vecTyB with
    | some a => a
    | none => (arg boxPfxB).getD (encB (37 :: nm))
  else encB (37 :: nm)

example :
    let ls := [["ty", "%Vec__opt_String", "0", "1c-----l--", "Vec", "A", "1", "{ i1, %String }", "F", "1", "ctl", "i8*", "V", "0"],
      ["ty", "%Vec__String", "0", "1c-----l--", "Vec", "A", "1", "%String", "F", "1", "ctl", "i8*", "V", "0"]].map (·.map enc)
    elemW ls (bytesOf "opt_String") = enc "{ i1, %String }" ∧ elemW ls (bytesOf "String") = enc "%String" ∧
      elemW ls (bytesOf "opt_i64") = enc "%opt_i64" := by decide +kernel

/-- How deep `tyR` follows types inside types (an option's payload, a
    struct's field): deeper is refused (stricter than the translator, which
    follows any depth; fail closed). Every type `tyR` reads counts, the
    innermost one too: a number inside 31 options is read (32 types), inside
    32 it is refused (`nestOpt` below). -/
def tyFuel : Nat := 32

/-- (AGORA-1187) Is IR type text `cs` a slice of numbers, `{ T*, i64 }`, T
    a number or an enum of numbers with no destructor (`__num_slice_ty`;
    `numSliceB`'s rule, read with the types `tyR` has: an enum of numbers is
    one of the program's structs' names, stricter)? As a struct's field it
    is the struct's own buffer, a copy (`__dtor_field_ty`): `.vec .int`. -/
def numSliceFldB (tyls : List (List W)) (dts : List (W × Option Nat)) (cs : List Nat) : Bool :=
  match cs with
  | 123 :: 32 :: r =>
    let sfx : List Nat := [42, 44, 32, 105, 54, 52, 32, 125]
    r.length ≥ sfx.length && r.drop (r.length - sfx.length) == sfx &&
      (let el := r.take (r.length - sfx.length)
       intTyB el || match el with
         | 37 :: _ => structNameB el && scalarEnumB tyls (encB el) && !(dts.anyK (·.1 == encB el))
         | _ => false)
  | _ => false

example : numSliceFldB [] [] (bytesOf "{ i64*, i64 }") = true ∧
    numSliceFldB [] [] (bytesOf "{ i8**, i64 }") = false := by decide +kernel

/-- (AGORA-1625) Is `cs`, an option's or a result's payload, a slice of numbers
    (`{ T*, i64 }`, `__num_slice_ty`)? The enum owns its buffer: A2's
    `.vec .int` (`__payload_ty`). -/
def paySliceB (tyls : List (List W)) (dts : List (W × Option Nat)) (cs : List Nat) : Bool :=
  match cs with
  | 123 :: 32 :: r =>
    let sfx : List Nat := [42, 44, 32, 105, 54, 52, 32, 125]
    let el := r.take (r.length - sfx.length)
    r.length ≥ sfx.length && r.drop (r.length - sfx.length) == sfx && (intTyB el || match el with
      | 37 :: _ => scalarEnumB tyls (encB el) && !dts.anyK (·.1 == encB el)
      | _ => false)
  | _ => false

/-- A type of the subset as A2's (`__lean_ty`), types inside it included:
    a number; a buffer of numbers (`i8*`, `%String`, a `Vec` of numbers);
    a `Vec` of raw text; a `Slice` of numbers; an option of such a type
    (`.sum .int T`); a result of such types (`.sum E T`) and an enum whose
    variants carry only numbers (`.int`, AGORA-1187); a struct of such fields (`.prod`, nested to the right;
    one field: its type); a raw text field (`i8*`) of a struct of the
    program's own is a view, `.slice .int` (AGORA-1101). As the translator:
    a struct the standard library defines holding raw text (`libTyB`), an
    option of raw text (`{ i1, i8* }`), a struct of no fields, a struct inside itself (`exp`, the
    structs being expanded) and a closure inside a value (`__no_clo`) are
    refused. Stricter: a struct whose fields' names are not distinct (the
    translator reads a field by its first name in one place and its last in
    another), and a nesting deeper than `tyFuel`. Step 8, stricter: a
    destructor type of the program's (`dts`) inside another type (the
    translator takes one inside an option, a struct or a `Vec`, and refuses
    it only as a destructor struct's field); `tyOf` takes one as a
    variable's own type only. -/
def tyR (tyls : List (List W)) (dts : List (W × Option Nat)) : Nat → List W → W → Option Ty
  | 0, _, _ => none
  | f + 1, exp, t =>
    if intTy t then some .int
    else if t == kI8p || t == kString then some (.vec .int)
    else
      let cs := wordOf t
      if prefixN vecTyB cs then
        match elemTy (cs.drop 6) with
        | some e => some (.vec e)
        | none =>
          -- (AGORA-1187) any other element: the type its name names, `%`
          -- before it (`__lean_ty` of the type argument: `%Vec__String`'s
          -- `.vec (.vec .int)`, a `Vec` of structs)
          if (cs.drop 6).isEmpty then none
          else (tyR tyls dts f exp (elemW tyls (cs.drop 6))).mapK .vec
      -- (AGORA-1299) the standard library's `Box T`: a block of one `T`,
      -- A2's `Vec` of one element (`B.box_new_refines`), its element read
      -- as a `Vec`'s
      else if boxStdB tyls t then
        match elemTy (cs.drop 6) with
        | some e => some (.vec e)
        | none =>
          if (cs.drop 6).isEmpty then none
          else (tyR tyls dts f exp (elemW tyls (cs.drop 6))).mapK .vec
      else if prefixN sliceTyB cs && intTyB (cs.drop 8) then some (.slice .int)
      else match cs with
        | 123 :: _ =>
          -- (AGORA-1187) a result `{ i1, T, E }`: `.sum E T`, the error the
          -- first variant, as an option's `None` (`__lean_ty`); one holding
          -- raw text anywhere in a member is refused, as the translator
          -- refuses it (a view held in a value)
          if !cloShaped cs && isResultB cs then
            let inner := optInner cs
            match resultSplitGo inner 0 0 0 with
            | some k =>
              let a := inner.take k
              let e := inner.drop (k + 2)
              -- (a slice of numbers of a byte, `{ i8*, i64 }`, is no raw text)
              let sa := paySliceB tyls dts a
              let se := paySliceB tyls dts e
              if (!sa && (findB i8pB a 0).isSome) || (!se && (findB i8pB e 0).isSome) then none
              else match (if se then some (.vec .int) else tyR tyls dts f exp (encB e)),
                  (if sa then some (.vec .int) else tyR tyls dts f exp (encB a)) with
                | some x, some y => some (.sum x y)
                | _, _ => none
            | none => none
          -- (an option of raw text is refused, as the translator refuses it:
          -- raw text held in a value is a view, AGORA-1045)
          else if optB cs && encB (optInner cs) != kI8p then
            (if paySliceB tyls dts (optInner cs) then some (.vec .int)
              else tyR tyls dts f exp (encB (optInner cs))).mapK (.sum .int)
          else none
        | 37 :: _ =>
          if !structNameB cs || exp.containsK t || dts.anyK (·.1 == t) then none
          -- (AGORA-1738) the standard library's `Arc T` where all of T is
          -- written out: A3.1's share of a frozen payload, a question of T
          -- only (`__arc_pay`); one inside another's payload that is not is
          -- refused, which makes the outer one no such type either
          else if let some x := (arcPay tyls t).bind fun pay =>
              (tyR tyls dts f (kArcM :: t :: exp.filterK fun e => prefixN arcPfxB (wordOf e)) pay).bind fun x =>
                if arcPayB x then some (Ty.arc x) else none then some x
          else if exp.containsK kArcM && (arcPay0 tyls t) then none
          -- (AGORA-1304) a share of a standard library handle's state that
          -- holds and runs nothing of the program's own (`libStateB`): a cell
          -- share whose payload the program does not see, `.cell .int`, or
          -- (AGORA-1639) a lock block's, `.lk .int`, by its `t`
          -- (`__lean_ty`'s `__lib_state` case)
          else if let some x := libShareTy tyls t then some x
          -- (AGORA-1187) the standard library's `Shared T`: A3.5's cell
          -- share, `.cell T`, of a payload a cell may hold (`cellPayB`) and
          -- whose name holds no raw text (`__lean_ty`'s `%Shared__` case)
          else if let some pay := sharedPay tyls t then
            if (findB i8pB (wordOf pay) 0).isSome || pay == kStrW || pay == kPctStrW || pay == kSW then none
            else (tyR tyls dts f (t :: exp) pay).bind fun x => if cellPayB x then some (.cell x) else none
          -- (AGORA-1187) an enum whose variants carry only numbers, with no
          -- destructor: a number, its tag (`__scalar_enum`)
          else if scalarEnumB tyls t then some .int
          -- (AGORA-1187) a data enum: its variants' payloads nested in sums
          -- to the right, a payload of no value a number, of more their
          -- pairs (`__enum_ty`); raw text in a payload is refused, as the
          -- translator refuses it. Stricter: a recursive one (`mus`; the
          -- enum met again inside itself is `exp`'s, refused above)
          else match enumVars tyls t with
          | some vs =>
            (vs.mapM fun (v : W × List W) => if v.2.anyK (fun ft => (findB i8pB (wordOf ft) 0).isSome) then none
              else (v.2.mapM (tyR tyls dts f (t :: exp))).mapK envTy).mapK sumR
          | none =>
          match fieldsOf tyls t with
            -- (AGORA-1101: a raw text field is a view of the text it was made
            -- from in a struct of the program's own, `.slice .int`; in one the
            -- standard library defines, a pointer it manages, refused)
            | some [(_, ft)] =>
              if ft == kI8p then (if libTyB tyls t then none else some (.slice .int))
              else tyR tyls dts f (t :: exp) ft
            -- (AGORA-1187: a slice of numbers in a struct of the program's
            -- own is the struct's own buffer, `.vec .int`, `numSliceFldB`)
            | some fs@(_ :: _ :: _) =>
              if (fs.anyK (·.2 == kI8p) && libTyB tyls t) || !nodupB (fs.mapK (·.1)) then none
              else (fs.mapM fun p => if p.2 == kI8p then some (.slice .int)
                else if !libTyB tyls t && numSliceFldB tyls dts (wordOf p.2) then some (.vec .int)
                -- (AGORA-1644: a field that views values holding views is of
                -- no type A2 has, `Ty.ok`)
                else (tyR tyls dts f (t :: exp) p.2).bind fun u => if u.sliceFlat then some u else none).mapK envTy
            | _ => none
        | _ => none

/-! #### Destructor types (step 8)

A type with a `% Drop` of the program's own (a `drop__X` of the program,
`%X` its type) is A2's `.dtor f u` (`__lean_ty`, `__dtor_of`): `f` the index
of `drop__X` among the program's functions, `u` its struct, the fields
nested in pairs to the right as a struct's, but a field of raw text is a
view of the text it was made from (`.slice .int`, `__dtor_field_ty`), and a
struct of one field is padded with a number (`.prod u .int`): A2's
destructor types are of a struct. Its values are bound by `.letd x f r`,
whose scope's end runs `f` on them (the IR's `drop` lines are that end). -/

/-- The index of type `t`'s destructor, if it is one of the program's
    destructor types (`__is_dtor`; exactly the translator's answer on every
    type `tyOf` takes, `dtorsOf`). -/
def CloTab.dtorF (cl : CloTab) (t : W) : Option Nat := (cl.dts.findK? (·.1 == t)).bind (·.2)

/-- A destructor type's struct (`__dtor_of`'s `u`): its fields as a
    struct's (`tyR`, the type itself being expanded), a field of raw text a
    view; one field padded with a number. As the translator: no `ty` line,
    or no fields, is refused, and so is a field of a destructor type.
    Stricter: a closure in a field (the translator takes one in a struct of
    one field), a field of `%str`, fields whose names repeat. -/
def dtorU (tyls : List (List W)) (dts : List (W × Option Nat)) (t : W) : Option Ty :=
  let fld (ft : W) : Option Ty := if ft == kI8p then some (.slice .int)
    else if numSliceFldB tyls dts (wordOf ft) then some (.vec .int) else tyR tyls dts tyFuel [t] ft
  match fieldsOf tyls t with
  | some [(_, ft)] => (fld ft).mapK (.prod · .int)
  | some fs@(_ :: _ :: _) =>
    if !nodupB (fs.mapK (·.1)) then none else (fs.mapM fun p => fld p.2).mapK envTy
  | _ => none

def stringB : List Nat := [83, 116, 114, 105, 110, 103]
def vecNB : List Nat := [86, 101, 99, 95, 95]
example : stringB = bytesOf "String" ∧ vecNB = bytesOf "Vec__" := by decide +kernel

/-- A channel's element type (`__chan_elem`): a number, a `String`, or a
    `Vec` of numbers (named with or without its `%`s); none holds a
    destructor value. (Stricter: the translator also takes the one-letter
    names `i`, `u`, `b`, which nurlc does not print there.) -/
def chanElemB (cs : List Nat) : Option Ty :=
  if intTyB cs then some .int
  else if cs == stringB || cs == stringTyB then some (.vec .int)
  else
    let st := cs.dropWhile (· == 37)
    if prefixN vecNB st && intTyB (st.drop 5) then some (.vec .int) else none

example : chanElemB (bytesOf "i64") = some .int ∧ chanElemB (bytesOf "String") = some (.vec .int) ∧
    chanElemB (bytesOf "%String") = some (.vec .int) ∧ chanElemB (bytesOf "Vec__u8") = some (.vec .int) ∧
    chanElemB (bytesOf "%Vec__i64") = some (.vec .int) ∧ chanElemB (bytesOf "Vec__str") = none ∧
    chanElemB (bytesOf "%W") = none ∧ chanElemB (bytesOf "%i64") = none := by decide +kernel

/-- (AGORA-1644, `__chan_elem`) …or any named type built of numbers,
    buffers, structs, enums and shares alone (`cellPayB`: no view, no
    closure). -/
def chanElemTy (tyls : List (List W)) (dts : List (W × Option Nat)) (cs : List Nat) : Option Ty :=
  match chanElemB cs with
  | some t => some t
  | none =>
    match tyR tyls dts tyFuel [] (encB (37 :: cs.dropWhile (· == 37))) with
    | some t => if cellPayB t then some t else none
    | none => none

/-! #### Threads (step 10)

A program that spawns (`thread_spawn_owned` in a function of its own) is
A3's (`C.certOK3B P spawns entry 1`): a thread's handle and its error are
numbers, a result `{ i1, T, E }` is `.sum E T` (the error the first variant,
as an option's `None`), a spawned closure is of class `send`. -/

def kSpawnW : W := 0x164656e776f5f6e776170735f646165726874
def kJoinW : W := 0x16e696f6a5f646165726874
def kThreadW : W := 0x164616572685425
def kThreadErrW : W := 0x172724564616572685425
/-- A spawned closure's interface key (`__clo_index_send`: `send:` and the
    closure type). -/
def sendB : List Nat := [115, 101, 110, 100, 58]

/-- (AGORA-1054) `take:`: a run-once closure's interface key. -/
def takeB : List Nat := [116, 97, 107, 101, 58]

/-- (AGORA-1368) `send:take:`: a run-once closure's interface key that is
    also spawned — the receiver `inout .replace` at class `send`
    (`__clo_index_stake`). -/
def stakeB : List Nat := [115, 101, 110, 100, 58, 116, 97, 107, 101, 58]
example : kSpawnW = enc "thread_spawn_owned" ∧ kJoinW = enc "thread_join" ∧ kThreadW = enc "%Thread" ∧
    kThreadErrW = enc "%ThreadErr" ∧ sendB = bytesOf "send:" ∧ stakeB = bytesOf "send:take:" := by decide +kernel

/-- A type of the subset as A2's (`__lean_ty`): `tyR`'s, a closure type of
    the program's (`.fn [σ] .any`, step 6), a destructor type of the
    program's (`.dtor f u`, step 8), and a channel (`.lk (.prod (.vec T)
    .int)`, step 9). A destructor type and a channel are a variable's,
    parameter's or result's own type only (stricter: the translator nests
    them; `tyR` refuses both inside another type). (Raw text that holds a
    view is a slice too, `Ctx.vl`: that is the variable's, not its type's.) -/
def tyOf (cl : CloTab) (t : W) : Option Ty :=
  if intTy t || t == kI8p || t == kString then tyR cl.tyls cl.dts tyFuel [] t
  else match wordOf t with
    | cs@(123 :: _) =>
      -- (step 10) a result, where the program spawns: `.sum E T`, each
      -- member a thread's handle or error, or a type `tyR` takes
      if cl.thr && !cloShaped cs && isResultB cs then
        match resultSplitGo (optInner cs) 0 0 0 with
        | some k =>
          let inner := optInner cs
          let mem : List Nat → Option Ty := fun m =>
            let w := encB m
            if w == kThreadW then some .int
            else if w == kThreadErrW then (if scalarEnumB cl.tyls w then some .int else none)
            else if paySliceB cl.tyls cl.dts m then some (.vec .int)
            else tyR cl.tyls cl.dts tyFuel [] w
          match mem (inner.drop (k + 2)), mem (inner.take k) with
          | some e, some a => some (.sum e a)
          | _, _ => none
        | none => none
      else if optB cs then tyR cl.tyls cl.dts tyFuel [] t
      -- (AGORA-1319: a type of class `lent`, its own interface)
      else if (indexOfB cl.tys (lentB ++ cs)).isSome then (indexOfB cl.tys (lentB ++ cs)).mapK fun k => .fn [cl.base + k] .lent
      else (indexOfB cl.tys cs).mapK fun k => .fn [cl.base + k] .any
    | cs =>
      if cl.thr && t == kThreadW then some .int
      else if cl.thr && t == kThreadErrW then (if scalarEnumB cl.tyls t then some .int else none)
      else if prefixN chanTyB cs then (chanElemTy cl.tyls cl.dts (cs.drop 10)).mapK fun el => .lk (.prod (.vec el) .int)
      else match cl.dtorF t with
      | some f => (dtorU cl.tyls cl.dts t).mapK (.dtor f)
      | none => tyR cl.tyls cl.dts tyFuel [] t

example : tyOf ⟨0, [], [], [], false, [], [], [], [], [], [], false, false, false, [], [], [], [], []⟩ (enc "%Vec__str") = some (.vec (.slice .int)) ∧
    tyOf ⟨0, [], [], [], false, [], [], [], [], [], [], false, false, false, [], [], [], [], []⟩ (enc "%Slice__u8") = some (.slice .int) ∧
    tyOf ⟨0, [], [], [], false, [], [], [], [], [], [], false, false, false, [], [], [], [], []⟩ (enc "%Slice__str") = none ∧ tyOf ⟨0, [], [], [], false, [], [], [], [], [], [], false, false, false, [], [], [], [], []⟩ (enc "%Vec__String") = some (.vec (.vec .int)) := by decide +kernel

/-- (step 9) A channel of numbers, of `String`s, of `Vec`s of numbers; none
    of raw text, of a struct, of a channel; none inside an option. -/
example : tyOf ⟨0, [], [], [], false, [], [], [], [], [], [], false, false, false, [], [], [], [], []⟩ (enc "%Channel__i64") = some (.lk (.prod (.vec .int) .int)) ∧
    tyOf ⟨0, [], [], [], false, [], [], [], [], [], [], false, false, false, [], [], [], [], []⟩ (enc "%Channel__String") = some (.lk (.prod (.vec (.vec .int)) .int)) ∧
    tyOf ⟨0, [], [], [], false, [], [], [], [], [], [], false, false, false, [], [], [], [], []⟩ (enc "%Channel__Vec__i64") = some (.lk (.prod (.vec (.vec .int)) .int)) ∧
    tyOf ⟨0, [], [], [], false, [], [], [], [], [], [], false, false, false, [], [], [], [], []⟩ (enc "%Channel__str") = none ∧ tyOf ⟨0, [], [], [], false, [], [], [], [], [], [], false, false, false, [], [], [], [], []⟩ (enc "%Channel__W") = none ∧
    tyOf ⟨0, [], [], [], false, [], [], [], [], [], [], false, false, false, [], [], [], [], []⟩ (enc "%Channel__Channel__i64") = none ∧
    tyOf ⟨0, [], [], [], false, [], [], [], [], [], [], false, false, false, [], [], [], [], []⟩ (enc "{ i1, %Channel__i64 }") = none := by decide +kernel

/-- `i64` inside `n` options, as its bytes (`{ i1, ` … ` }` `n` times; built
    from the bytes, no string literal for the kernel to build). -/
def nestOpt : Nat → List Nat
  | 0 => [105, 54, 52]
  | n + 1 => optHeadB ++ nestOpt n ++ optTailRevB.reverseK

/-- `tyFuel`'s bound: a number inside 31 options is read, inside 32 it is
    refused (fail closed; the translator follows any depth). -/
example : (tyOf ⟨0, [], [], [], false, [], [], [], [], [], [], false, false, false, [], [], [], [], []⟩ (encB (nestOpt 31))).isSome = true ∧
    tyOf ⟨0, [], [], [], false, [], [], [], [], [], [], false, false, false, [], [], [], [], []⟩ (encB (nestOpt 32)) = none ∧
    tyOf ⟨0, [], [], [], false, [], [], [], [], [], [], false, false, false, [], [], [], [], []⟩ (encB (nestOpt 2)) = some (.sum .int (.sum .int .int)) := by decide +kernel

/-- `%String` is no struct (a place `v/ctl` of a String is refused), though
    a struct may hold one. -/
example : structNameB stringTyB = false ∧ structNameB (bytesOf "%P") = true ∧
    tyOf ⟨0, [], strs [["ty", "%P", "1", "0-----", "P", "A", "0", "F", "2", "x", "i64", "s", "%String", "V", "0"]], [], false, [], [], [], [], [], [], false, false, false, [], [], [], [], []⟩
      (enc "%P") = some (.prod .int (.vec .int)) := by decide +kernel

/-- A closure type's result or argument as A2's type: `tyOfB`'s, or a
    struct of the subset's (`tyR`, through the program's `ty` lines, as the
    translator's `__lean_ty` reads it). -/
def cloArgTy (tyls : List (List W)) (dts : List (W × Option Nat)) (b : List Nat) : Option Ty :=
  match tyOfB b with
  | some t => some t
  | none => if structNameB b then tyR tyls dts tyFuel [] (encB b) else none

/-- A nested or pointer type in a closure type (`__clo_sig`): one that
    holds a `{` or a `(`, or a `*` and is not `i8*`. -/
def nestedOrPtrB (x : List Nat) : Bool :=
  x.containsK 123 || x.containsK 40 || (x.containsK 42 && x != i8pB)

/-- A closure type's result and arguments as A2's types: no raw string
    result (the translator refuses one: owned text or a view by its use,
    which a closure type does not say), a raw string argument lent text, a
    view (AGORA-1260), no nested or pointer type (the
    translator refuses one, before it reads a type: so a `%P*` is no struct
    here even where the IR has a `ty %P*` line), each a type `cloArgTy`
    takes. -/
def cloTysB (tyls : List (List W)) (dts : List (W × Option Nat)) (cs : List Nat) : Option (List Ty) := do
  let sig ← cloSigB cs
  match sig with
  | [] => none
  | r :: args =>
    -- (AGORA-1338, the translator's `__clo_sig2`) the result, cut at the
    -- first ` (i8*`, may be a nested type with no closure in it (an
    -- option, `{ i1, i64 }`); an argument may not. Neither may be a pointer
    -- but `i8*`.
    if args.anyK nestedOrPtrB || r.containsK 40 || (r.containsK 42 && r != i8pB) then none
    -- (AGORA-1187) a result that is a `Vec` of another element (`%Vec__String`,
    -- a `Vec` of enums: `structNameB` refuses a `Vec`'s name) is `tyR`'s, as
    -- the translator's `__lean_ty` reads it; (AGORA-1338) so is a nested one
    -- (raw text handed back: a view, its interface's (`ifaceFn`),
    -- which nurlc's caller copies (`callindS`); AGORA-1187)
    let rt ← if r == i8pB then some (.slice .int) else (match cloArgTy tyls dts r with
      | some t => some t
      | none => if prefixN vecTyB r || r.head? == some 123 then tyR tyls dts tyFuel [] (encB r) else none)
    -- (AGORA-1260) a raw string argument: lent text, a view; (AGORA-1338)
    -- a `Vec` of another element, `tyR`'s, as the result's
    let ats ← args.mapM (fun a => if a == i8pB then some (.slice .int) else match cloArgTy tyls dts a with
      | some t => some t
      | none => if prefixN vecTyB a then tyR tyls dts tyFuel [] (encB a) else none)
    pure (rt :: ats)

/-- The closure types `t` adds, met as a variable's or a result's type: a
    well-formed one not met before. (Any other type that starts `{` is
    none of `tyOf`'s.) -/
def cloAdd (tyls : List (List W)) (dts : List (W × Option Nat)) (acc : List (List Nat)) (t : W) : List (List Nat) :=
  if intTy t then acc
  else
    let cs := wordOf t
    match cs with
    | 123 :: _ => if acc.containsK cs || (cloTysB tyls dts cs).isNone then acc else acc ++ [cs]
    | _ => acc

/-- (AGORA-1319) `cloAdd`, a type of class `lent` (`lt`) met at its
    interface of that class (`lent:` + the type, `__clo_index_lent`). -/
def cloAddL (tyls : List (List W)) (dts : List (W × Option Nat)) (lt : List W) (acc : List (List Nat)) (t : W) :
    List (List Nat) :=
  if intTy t then acc
  else
    let cs := wordOf t
    match cs with
    | 123 :: _ =>
      let k := if lt.containsK t then lentB ++ cs else cs
      if acc.containsK k || (cloTysB tyls dts cs).isNone then acc else acc ++ [k]
    | _ => acc

/-- The program's closure types, in the order the translator meets them:
    it reads each function's variables' types, then its result's, in the
    program's order, before it translates the function's body, and it reads
    no other closure type on a program it translates (`__fn_init`). (In the
    order of the `v` lines, where the translator reads them by id, in the
    order an id first appears: `elabIR` requires the ids increasing.) -/
def cloScan (tyls : List (List W)) (dts : List (W × Option Nat)) (prog : List CoreFn) : List (List Nat) :=
  prog.foldlK (fun acc f => cloAdd tyls dts (f.vars.foldlK (fun a v => cloAdd tyls dts a v.2.2.2) acc) f.ret) []

/-- (step 10) The closure types with the interfaces of class `send` of a
    program that spawns: after each function's own (`cloScan`'s), the one
    its spawned closure values are of (`elabL` takes at most one a
    function), as the translator meets it while it translates the body. -/
def cloScan3 (tyls : List (List W)) (dts : List (W × Option Nat)) :
    List (CoreFn × List (Nat × W)) → List (List Nat) → List (List Nat)
  | [], acc => acc
  | (f, sv) :: r, acc =>
    let a := cloAdd tyls dts (f.vars.foldlK (fun a v => cloAdd tyls dts a v.2.2.2) acc) f.ret
    let a' := match sv.head? with
      | some (k, _) => match lastVar f.rvars k with
        | some (_, _, _, t) =>
          let cs := wordOf t
          if cloShaped cs && !a.containsK (sendB ++ cs) && (cloTysB tyls dts cs).isSome then a ++ [sendB ++ cs] else a
        | none => a
      | none => a
    cloScan3 tyls dts r a'

example : cloSigB (bytesOf "{ i64 (i8*, i64, %Vec__i64)*, i8* }") =
      some (["i64", "i64", "%Vec__i64"].map bytesOf) ∧
    cloSigB (bytesOf "{ void (i8*)*, i8* }") = some [bytesOf "void"] ∧
    cloTysB [] [] (bytesOf "{ i64 (i8*, i64, %Vec__i64)*, i8* }") = some [.int, .int, .vec .int] := by
  decide +kernel
/-- Refused: an argument list spelled other than nurlc prints it (stricter:
    the translator splits it at its commas); no ` (i8*` in the head (the
    translator refuses it). A raw string argument is lent text, a view
    (AGORA-1260); (AGORA-1187) so is a raw string result. -/
example : cloTysB [] [] (bytesOf "{ i64 (i8*, i8*)*, i8* }") = some [.int, .slice .int] ∧
    cloTysB [] [] (bytesOf "{ i8* (i8*, i64)*, i8* }") = some [.slice .int, .int] ∧
    cloSigB (bytesOf "{ i64 (i8*,i64)*, i8* }") = none ∧
    cloSigB (bytesOf "{ i64 (i8*, , i64)*, i8* }") = none ∧
    cloSigB (bytesOf "{ (i8*)*, i8* }") = none := by decide +kernel

/-- The library calls of the subset (`__intrinsic_`), by name or prefix. -/
def strCatB : List Nat := [110, 117, 114, 108, 95, 115, 116, 114, 95, 99, 97, 116]
def strLenB : List Nat := [110, 117, 114, 108, 95, 115, 116, 114, 95, 108, 101, 110]
def stringFromB : List Nat := [115, 116, 114, 105, 110, 103, 95, 102, 114, 111, 109]
def stringLenB : List Nat := [115, 116, 114, 105, 110, 103, 95, 108, 101, 110]
def stringFreeB : List Nat := [115, 116, 114, 105, 110, 103, 95, 102, 114, 101, 101]
def vecNewB : List Nat := [118, 101, 99, 95, 110, 101, 119, 95, 95]
/-- (AGORA-1329) `vec_get__`. -/
def vecGetB : List Nat := [118, 101, 99, 95, 103, 101, 116, 95, 95]
/-- (AGORA-1187) `vec_with_cap__`. -/
def vecWithCapB : List Nat := [118, 101, 99, 95, 119, 105, 116, 104, 95, 99, 97, 112, 95, 95]
def vecPushB : List Nat := [118, 101, 99, 95, 112, 117, 115, 104, 95, 95]
/-- (AGORA-1299) `box_new__`, `box_get__`: the standard library's `Box T`. -/
def boxNewB : List Nat := [98, 111, 120, 95, 110, 101, 119, 95, 95]
def boxGetB : List Nat := [98, 111, 120, 95, 103, 101, 116, 95, 95]
/-- (AGORA-1299) `box_null__`, `box_zero__`: no stub (`boxUnvaluedB`). -/
def boxNullB : List Nat := [98, 111, 120, 95, 110, 117, 108, 108, 95, 95]
def boxZeroB : List Nat := [98, 111, 120, 95, 122, 101, 114, 111, 95, 95]
example : boxNewB = bytesOf "box_new__" ∧ boxGetB = bytesOf "box_get__" ∧
    boxNullB = bytesOf "box_null__" ∧ boxZeroB = bytesOf "box_zero__" := by decide +kernel
/-- (AGORA-1738) `arc_new__`, `arc_clone__`, `arc_get__`: the standard
    library's `Arc T`. -/
def arcNewB : List Nat := [97, 114, 99, 95, 110, 101, 119, 95, 95]
def arcCloneB : List Nat := [97, 114, 99, 95, 99, 108, 111, 110, 101, 95, 95]
def arcGetB : List Nat := [97, 114, 99, 95, 103, 101, 116, 95, 95]
example : arcNewB = bytesOf "arc_new__" ∧ arcCloneB = bytesOf "arc_clone__" ∧
    arcGetB = bytesOf "arc_get__" := by decide +kernel
def vecLenB : List Nat := [118, 101, 99, 95, 108, 101, 110, 95, 95]
def vecFreeB : List Nat := [118, 101, 99, 95, 102, 114, 101, 101, 95, 95]
def vecAtB : List Nat := [118, 101, 99, 95, 97, 116, 95, 95]
-- (Each name here and below is its text's bytes: checked once, where the names
-- are listed by family, `intrinsicExact = […].map bytesOf` and
-- `intrinsicPrefix = […].map bytesOf`, which name every one of them.)

/-- The library calls of views and of changes through a borrow (step 5). -/
def stringDataB : List Nat := [115, 116, 114, 105, 110, 103, 95, 100, 97, 116, 97]
def stringPushStrB : List Nat := [115, 116, 114, 105, 110, 103, 95, 112, 117, 115, 104, 95, 115, 116, 114]
def stringPushCharB : List Nat := [115, 116, 114, 105, 110, 103, 95, 112, 117, 115, 104, 95, 99, 104, 97, 114]
/-- (AGORA-1306) `string_new`, `string_with_cap`, `string_eq`, `string_push_int`. -/
def stringNewB : List Nat := [115, 116, 114, 105, 110, 103, 95, 110, 101, 119]
def stringWithCapB : List Nat := [115, 116, 114, 105, 110, 103, 95, 119, 105, 116, 104, 95, 99, 97, 112]
def stringEqB : List Nat := [115, 116, 114, 105, 110, 103, 95, 101, 113]
def stringPushIntB : List Nat := [115, 116, 114, 105, 110, 103, 95, 112, 117, 115, 104, 95, 105, 110, 116]
example : stringEqB = bytesOf "string_eq" ∧ stringPushIntB = bytesOf "string_push_int" := by decide +kernel
/-- (AGORA-1187) `string_substr`. -/
def stringSubstrB : List Nat := [115, 116, 114, 105, 110, 103, 95, 115, 117, 98, 115, 116, 114]
example : stringSubstrB = bytesOf "string_substr" := by decide +kernel
/-- (AGORA-1312) `string_from_slice`. -/
def stringFromSliceB : List Nat := [115, 116, 114, 105, 110, 103, 95, 102, 114, 111, 109, 95, 115, 108, 105, 99, 101]
example : stringFromSliceB = bytesOf "string_from_slice" := by decide +kernel
/-- (AGORA-1187) `string_to_lower`, `string_to_upper`. -/
def stringToLowerB : List Nat := [115, 116, 114, 105, 110, 103, 95, 116, 111, 95, 108, 111, 119, 101, 114]
def stringToUpperB : List Nat := [115, 116, 114, 105, 110, 103, 95, 116, 111, 95, 117, 112, 112, 101, 114]
example : stringToLowerB = bytesOf "string_to_lower" ∧ stringToUpperB = bytesOf "string_to_upper" := by
  decide +kernel
/-- (AGORA-1327) `string_get`. -/
def stringGetB : List Nat := [115, 116, 114, 105, 110, 103, 95, 103, 101, 116]
example : stringGetB = bytesOf "string_get" := by decide +kernel
/-- (AGORA-1327) `rand_hex_str`. -/
def randHexStrB : List Nat := [114, 97, 110, 100, 95, 104, 101, 120, 95, 115, 116, 114]
example : randHexStrB = bytesOf "rand_hex_str" := by decide +kernel
def printlnB : List Nat := [110, 117, 114, 108, 95, 112, 114, 105, 110, 116, 108, 110]
def sliceFromVecB : List Nat := [115, 108, 105, 99, 101, 95, 102, 114, 111, 109, 95, 118, 101, 99, 95, 95]
def sliceLenB : List Nat := [115, 108, 105, 99, 101, 95, 108, 101, 110, 95, 95]
def sliceByteB : List Nat := [115, 108, 105, 99, 101, 95, 98, 121, 116, 101]
/-- (AGORA-1312) `slice_index_unquoted`. -/
def sliceIndexUnquotedB : List Nat := [115, 108, 105, 99, 101, 95, 105, 110, 100, 101, 120, 95, 117, 110,
  113, 117, 111, 116, 101, 100]
example : sliceIndexUnquotedB = bytesOf "slice_index_unquoted" := by decide +kernel
/-- (AGORA-1187) `slice_of_str`. -/
def sliceOfStrB : List Nat := [115, 108, 105, 99, 101, 95, 111, 102, 95, 115, 116, 114]
example : sliceOfStrB = bytesOf "slice_of_str" := by decide +kernel
def vecClearB : List Nat := [118, 101, 99, 95, 99, 108, 101, 97, 114, 95, 95]
def vecTruncB : List Nat := [118, 101, 99, 95, 116, 114, 117, 110, 99, 97, 116, 101, 95, 95]
def vecReserveB : List Nat := [118, 101, 99, 95, 114, 101, 115, 101, 114, 118, 101, 95, 95]
def vecSetB : List Nat := [118, 101, 99, 95, 115, 101, 116, 95, 95]
def vecPutB : List Nat := [118, 101, 99, 95, 112, 117, 116, 95, 95]
def vecShrinkB : List Nat :=
  [118, 101, 99, 95, 115, 104, 114, 105, 110, 107, 95, 116, 111, 95, 102, 105, 116, 95, 95]
/-- `vec_at__str` (exact): its result is raw text held in the Vec, a view
    (`__view_vars`). -/
def vecAtStrB : List Nat := vecAtB ++ strB
example : vecAtStrB = bytesOf "vec_at__str" := by decide +kernel

/-- `nurl_println_int` (step 6). -/
def printlnIntB : List Nat := [110, 117, 114, 108, 95, 112, 114, 105, 110, 116, 108, 110, 95, 105, 110, 116]

/-- The runtime's calls that only read (AGORA-1059; `__rt_text_out`,
    `__rt_num_out`, `__rt_text_cmp`): a text or a number written out, two
    texts compared or searched, a text parsed, the allocation counters;
    and the ones that answer fresh text (`nurl_str_int`, `nurl_str_cat3`,
    `nurl_str_cat4`, `nurl_strdup`). -/
def printB : List Nat := [110, 117, 114, 108, 95, 112, 114, 105, 110, 116]
def eprintB : List Nat := [110, 117, 114, 108, 95, 101, 112, 114, 105, 110, 116]
def eprintlnB : List Nat := [110, 117, 114, 108, 95, 101, 112, 114, 105, 110, 116, 108, 110]
def printIntB : List Nat := [110, 117, 114, 108, 95, 112, 114, 105, 110, 116, 95, 105, 110, 116]
def eprintIntB : List Nat := [110, 117, 114, 108, 95, 101, 112, 114, 105, 110, 116, 95, 105, 110, 116]
def eprintlnIntB : List Nat := [110, 117, 114, 108, 95, 101, 112, 114, 105, 110, 116, 108, 110, 95, 105, 110, 116]
def strEqB : List Nat := [110, 117, 114, 108, 95, 115, 116, 114, 95, 101, 113]
def strCmpB : List Nat := [110, 117, 114, 108, 95, 115, 116, 114, 95, 99, 109, 112]
def strStartsB : List Nat := [110, 117, 114, 108, 95, 115, 116, 114, 95, 115, 116, 97, 114, 116, 115]
def strEndsB : List Nat := [110, 117, 114, 108, 95, 115, 116, 114, 95, 101, 110, 100, 115]
def strFindB : List Nat := [110, 117, 114, 108, 95, 115, 116, 114, 95, 102, 105, 110, 100]
def strToIntB : List Nat := [110, 117, 114, 108, 95, 115, 116, 114, 95, 116, 111, 95, 105, 110, 116]
def freeCountB : List Nat := [110, 117, 114, 108, 95, 102, 114, 101, 101, 95, 99, 111, 117, 110, 116]
def allocCountB : List Nat := [110, 117, 114, 108, 95, 97, 108, 108, 111, 99, 95, 99, 111, 117, 110, 116]
def strIntB : List Nat := [110, 117, 114, 108, 95, 115, 116, 114, 95, 105, 110, 116]
/-- (AGORA-1187) `nurl_str_float`. -/
def strFloatB : List Nat := [110, 117, 114, 108, 95, 115, 116, 114, 95, 102, 108, 111, 97, 116]
example : strFloatB = bytesOf "nurl_str_float" := by decide +kernel
/-- (AGORA-1187) `nurl_argv_get`. -/
def argvGetB : List Nat := [110, 117, 114, 108, 95, 97, 114, 103, 118, 95, 103, 101, 116]
example : argvGetB = bytesOf "nurl_argv_get" := by decide +kernel
/-- (AGORA-1187) `nurl_argv_count`. -/
def argvCountB : List Nat := [110, 117, 114, 108, 95, 97, 114, 103, 118, 95, 99, 111, 117, 110, 116]
example : argvCountB = bytesOf "nurl_argv_count" := by decide +kernel
/-- (AGORA-1310) `nurl_is_nan`, `nurl_is_inf`: the runtime's class of a
    double. -/
def isNanB : List Nat := [110, 117, 114, 108, 95, 105, 115, 95, 110, 97, 110]
def isInfB : List Nat := [110, 117, 114, 108, 95, 105, 115, 95, 105, 110, 102]
example : isNanB = bytesOf "nurl_is_nan" ∧ isInfB = bytesOf "nurl_is_inf" := by decide +kernel
/-- (AGORA-1337) `nurl_str_get`: the byte at an index of a text, or 0. -/
def strGetB : List Nat := [110, 117, 114, 108, 95, 115, 116, 114, 95, 103, 101, 116]
example : strGetB = bytesOf "nurl_str_get" := by decide +kernel
/-- (AGORA-1187) `nurl_read_file`. -/
def readFileB : List Nat := [110, 117, 114, 108, 95, 114, 101, 97, 100, 95, 102, 105, 108, 101]
example : readFileB = bytesOf "nurl_read_file" := by decide +kernel
/-- (AGORA-1187) `nurl_read_line`. -/
def readLineB : List Nat := [110, 117, 114, 108, 95, 114, 101, 97, 100, 95, 108, 105, 110, 101]
example : readLineB = bytesOf "nurl_read_line" := by decide +kernel
/-- (AGORA-1187) libc's `puts`: a text and a newline on stdout, as `nurl_println`. -/
def putsB : List Nat := [112, 117, 116, 115]
example : putsB = bytesOf "puts" := by decide +kernel
def strCat3B : List Nat := [110, 117, 114, 108, 95, 115, 116, 114, 95, 99, 97, 116, 51]
def strCat4B : List Nat := [110, 117, 114, 108, 95, 115, 116, 114, 95, 99, 97, 116, 52]
def strdupB : List Nat := [110, 117, 114, 108, 95, 115, 116, 114, 100, 117, 112]
def textCmpB : List (List Nat) := [strEqB, strCmpB, strStartsB, strEndsB, strFindB]

/-! #### The host's canvas and audio calls (AGORA-1187)

`stdlib/ext/canvas.nu`, `audio.nu` and `audio_out.nu` over their hosts (the
canvas: SDL2 natively, the playground's `<canvas>` in wasm; the audio calls:
the playground's Web Audio, wasm only) (`__host_num`, `__host_vec_read` in the
translator). Numbers in, a number or nothing out: the reads of its numbers,
then a number the model does not track (`hostNumB`). `canvas_open`: a fresh
`Vec` of numbers, after a panic it may make before anything changes.
`canvas_present`, `audio_out_push`: the `Vec` handed for the call alone,
its length read (`textOutP`). -/

def canvasOpenB : List Nat := [99, 97, 110, 118, 97, 115, 95, 111, 112, 101, 110]
def canvasPresentB : List Nat := [99, 97, 110, 118, 97, 115, 95, 112, 114, 101, 115, 101, 110, 116]
def canvasSleepB : List Nat := [99, 97, 110, 118, 97, 115, 95, 115, 108, 101, 101, 112]
def canvasShouldCloseB : List Nat := [99, 97, 110, 118, 97, 115, 95, 115, 104, 111, 117, 108, 100, 95, 99, 108, 111, 115, 101]
def canvasCloseB : List Nat := [99, 97, 110, 118, 97, 115, 95, 99, 108, 111, 115, 101]
def canvasMouseXB : List Nat := [99, 97, 110, 118, 97, 115, 95, 109, 111, 117, 115, 101, 95, 120]
def canvasMouseYB : List Nat := [99, 97, 110, 118, 97, 115, 95, 109, 111, 117, 115, 101, 95, 121]
def canvasMouseBtnB : List Nat := [99, 97, 110, 118, 97, 115, 95, 109, 111, 117, 115, 101, 95, 98, 116, 110]
def audioLevelB : List Nat := [97, 117, 100, 105, 111, 95, 108, 101, 118, 101, 108]
def audioBinB : List Nat := [97, 117, 100, 105, 111, 95, 98, 105, 110]
def audioBinCountB : List Nat := [97, 117, 100, 105, 111, 95, 98, 105, 110, 95, 99, 111, 117, 110, 116]
def audioPeakBinB : List Nat := [97, 117, 100, 105, 111, 95, 112, 101, 97, 107, 95, 98, 105, 110]
def audioCentroidB : List Nat := [97, 117, 100, 105, 111, 95, 99, 101, 110, 116, 114, 111, 105, 100]
def audioFreqOfB : List Nat := [97, 117, 100, 105, 111, 95, 102, 114, 101, 113, 95, 111, 102]
def audioSampleRateB : List Nat := [97, 117, 100, 105, 111, 95, 115, 97, 109, 112, 108, 101, 95, 114, 97, 116, 101]
def audioIsSilentB : List Nat := [97, 117, 100, 105, 111, 95, 105, 115, 95, 115, 105, 108, 101, 110, 116]
def audioReadyB : List Nat := [97, 117, 100, 105, 111, 95, 114, 101, 97, 100, 121]
def audioOutOpenB : List Nat := [97, 117, 100, 105, 111, 95, 111, 117, 116, 95, 111, 112, 101, 110]
def audioOutPushB : List Nat := [97, 117, 100, 105, 111, 95, 111, 117, 116, 95, 112, 117, 115, 104]
/-- The numeric host calls and their operand counts (a call of one with
    another count is no construct). -/
def hostNumB : List (List Nat × Nat) := [(canvasSleepB, 1), (canvasShouldCloseB, 0),
  (canvasCloseB, 0), (canvasMouseXB, 0), (canvasMouseYB, 0), (canvasMouseBtnB, 0),
  (audioLevelB, 0), (audioBinB, 1), (audioBinCountB, 0), (audioPeakBinB, 0), (audioCentroidB, 0),
  (audioFreqOfB, 1), (audioSampleRateB, 0), (audioIsSilentB, 1), (audioReadyB, 0),
  (audioOutOpenB, 2)]

/-! #### The host by number (AGORA-1615)

`stdlib/std/hostio.nu` over the C runtime's table of sockets and files
(`__host_call` in the translator). A row names the call and what each operand
is; `hostArgsS` makes the term from that, so another call of the kind is
another row here, in the translator and in `B.summaryTable`. The host reads
or writes over what it is handed for the call alone and keeps nothing. -/

/-- An operand of a host call: a number; a text it reads; a `Vec` of numbers
    it reads; one whose elements it writes over, its length unchanged. -/
inductive HostArg where
  | num | text | vec | fill
  deriving DecidableEq

def hostUdpOpenB : List Nat := [104, 111, 115, 116, 95, 117, 100, 112, 95, 111, 112, 101, 110]
def hostTcpOpenB : List Nat := [104, 111, 115, 116, 95, 116, 99, 112, 95, 111, 112, 101, 110]
def hostPortB : List Nat := [104, 111, 115, 116, 95, 112, 111, 114, 116]
def hostUdpRecvB : List Nat := [104, 111, 115, 116, 95, 117, 100, 112, 95, 114, 101, 99, 118]
def hostUdpReplyB : List Nat := [104, 111, 115, 116, 95, 117, 100, 112, 95, 114, 101, 112, 108, 121]
def hostAcceptB : List Nat := [104, 111, 115, 116, 95, 97, 99, 99, 101, 112, 116]
def hostFileOpenB : List Nat := [104, 111, 115, 116, 95, 102, 105, 108, 101, 95, 111, 112, 101, 110]
def hostReadB : List Nat := [104, 111, 115, 116, 95, 114, 101, 97, 100]
def hostWriteB : List Nat := [104, 111, 115, 116, 95, 119, 114, 105, 116, 101]
def hostCloseB : List Nat := [104, 111, 115, 116, 95, 99, 108, 111, 115, 101]
def hostPollB : List Nat := [104, 111, 115, 116, 95, 112, 111, 108, 108]
def hostCatchSignalsB : List Nat := [104, 111, 115, 116, 95, 99, 97, 116, 99, 104, 95, 115, 105, 103, 110, 97, 108, 115]
def hostSignalB : List Nat := [104, 111, 115, 116, 95, 115, 105, 103, 110, 97, 108]
def hostRunAsB : List Nat := [104, 111, 115, 116, 95, 114, 117, 110, 95, 97, 115]
def hostRandomB : List Nat := [104, 111, 115, 116, 95, 114, 97, 110, 100, 111, 109]
/-- The calls and their operands (a call of one with another count is no
    construct). -/
def hostCallB : List (List Nat × List HostArg) := [
  (hostUdpOpenB, [.text, .num, .num]),
  (hostTcpOpenB, [.text, .num, .num]),
  (hostPortB, [.num]),
  (hostUdpRecvB, [.num, .fill, .num, .fill, .fill]),
  (hostUdpReplyB, [.num, .vec, .vec]),
  (hostAcceptB, [.num, .fill]),
  (hostFileOpenB, [.text]),
  (hostReadB, [.num, .fill, .num, .num]),
  (hostWriteB, [.num, .vec, .num, .num]),
  (hostCloseB, [.num]),
  (hostPollB, [.vec, .fill, .num, .num]),
  (hostCatchSignalsB, []),
  (hostSignalB, []),
  (hostRunAsB, [.text]),
  (hostRandomB, [])]
example : hostCallB.map (·.1) = ["host_udp_open", "host_tcp_open", "host_port", "host_udp_recv", "host_udp_reply", "host_accept", "host_file_open", "host_read", "host_write", "host_close", "host_poll", "host_catch_signals", "host_signal", "host_run_as", "host_random"].map bytesOf := by decide +kernel

/-- Does the host write over a `Vec` of the call's (`__host_fills`)? -/
def hostFillsB (f : List Nat) : Bool :=
  hostCallB.anyK fun e => e.1 == f && e.2.containsK .fill

/-! #### Channels (step 9)

A `Channel T` (`%Channel__T`) is A2's lock share whose payload is its queue
and its closed flag, `.lk (.prod (.vec T) .int)` (`__lean_ty`, A3.4); its
calls are A2's constructs (`__intrinsic_`): `chan_new` a `lockNew` of a
fresh queue and a 0 flag, `Channel_share` a `lockClone`, `chan_send` a
`chanSend` (the value moves to the back of the queue), `chan_recv` and
`chan_try_recv` a `chanRecv` (the head moves out, an owned option),
`chan_close` a `chanClose`. -/

def chanNewB : List Nat := [99, 104, 97, 110, 95, 110, 101, 119, 95, 95]
def chanShareB : List Nat := [67, 104, 97, 110, 110, 101, 108, 95, 115, 104, 97, 114, 101, 95, 95]
def chanSendB : List Nat := [99, 104, 97, 110, 95, 115, 101, 110, 100, 95, 95]
def chanRecvB : List Nat := [99, 104, 97, 110, 95, 114, 101, 99, 118, 95, 95]
def chanTryRecvB : List Nat := [99, 104, 97, 110, 95, 116, 114, 121, 95, 114, 101, 99, 118, 95, 95]
def chanCloseB : List Nat := [99, 104, 97, 110, 95, 99, 108, 111, 115, 101, 95, 95]

/-- `thread_join`, `thread_spawn_owned` (step 10; `kJoinW`, `kSpawnW` as words). -/
def threadJoinB : List Nat := [116, 104, 114, 101, 97, 100, 95, 106, 111, 105, 110]
def threadSpawnB : List Nat :=
  [116, 104, 114, 101, 97, 100, 95, 115, 112, 97, 119, 110, 95, 111, 119, 110, 101, 100]

/-! #### The library calls, by family

Standard-library calls the translator makes A2 constructs of
(`__intrinsic_`): a function of the program of such a name, or with such a
prefix, is refused. The names are kept by family: the first four bytes of
a family's names, as the number they are in a word (its low 32 bits;
`vec_`, `nurl`, `stri`, `slic`, `chan`, `Chan`, `thre`, `canv`, `audi`), then the family's
exact names and its prefixes. A call's name is asked for its family first,
by one remainder and at most nine comparisons of numbers, and its bytes
are read only against that family's names: a call of a function of the
program's own, which most calls are, reads no byte, and a `vec_…` call
none of the `nurl_…` names. Inside a family the names the list had before
AGORA-1059 come first, in the order a program calls them most, so the
runtime's read-only calls that task added cost those nothing
(`intrinsicName_eq`: the family test is the test of the bytes against
every name). -/

def intrinsicFam : List (Nat × List (List Nat) × List (List Nat)) := [
  (0x5f636576, [], [vecPushB, vecLenB, vecAtB, vecNewB, vecFreeB, vecClearB, vecTruncB,
    vecReserveB, vecShrinkB, vecSetB, vecPutB, vecWithCapB, vecGetB]),
  (0x6c72756e, [printlnB, printlnIntB, strCatB, strLenB, printB, strEqB, strIntB, eprintlnB,
    eprintB, printIntB, strToIntB, strCmpB, strStartsB, strEndsB, strFindB, strCat3B, strCat4B,
    strdupB, eprintIntB, eprintlnIntB, freeCountB, allocCountB, strFloatB, argvGetB, argvCountB, readFileB, readLineB,
    isNanB, isInfB, strGetB], []),
  (0x69727473, [stringDataB, stringFromB, stringLenB, stringPushStrB, stringPushCharB, stringFreeB,
    stringNewB, stringWithCapB, stringEqB, stringPushIntB, stringGetB, stringSubstrB, stringFromSliceB,
    stringToLowerB, stringToUpperB], []),
  (0x63696c73, [sliceByteB, sliceOfStrB, sliceIndexUnquotedB], [sliceFromVecB, sliceLenB]),
  (0x6e616863, [], [chanSendB, chanRecvB, chanNewB, chanTryRecvB, chanCloseB]),
  (0x6e616843, [], [chanShareB]),
  (0x65726874, [threadJoinB, threadSpawnB], []),
  (0x766e6163, [canvasOpenB, canvasPresentB, canvasSleepB, canvasShouldCloseB, canvasCloseB,
    canvasMouseXB, canvasMouseYB, canvasMouseBtnB], []),
  (0x69647561, [audioLevelB, audioBinB, audioBinCountB, audioPeakBinB, audioCentroidB,
    audioFreqOfB, audioSampleRateB, audioIsSilentB, audioReadyB, audioOutOpenB, audioOutPushB], []),
  (0x73747570, [putsB], []),
  (0x5f786f62, [], [boxNewB, boxGetB]),
  (0x5f637261, [], [arcNewB, arcCloneB, arcGetB]),
  (0x646e6172, [randHexStrB], []),
  (0x74736f68, [hostUdpOpenB, hostTcpOpenB, hostPortB, hostUdpRecvB, hostUdpReplyB, hostAcceptB, hostFileOpenB, hostReadB, hostWriteB, hostCloseB, hostPollB, hostCatchSignalsB, hostSignalB, hostRunAsB, hostRandomB], [])]

/-- The exact names, and the prefixes, of every family. -/
def intrinsicExact : List (List Nat) := intrinsicFam.flatMap (·.2.1)
def intrinsicPrefix : List (List Nat) := intrinsicFam.flatMap (·.2.2)

/-- The low 32 bits four bytes are in a word. -/
def lo4 : List Nat → Nat
  | [a, b, c, d] => a + 256 * b + 65536 * c + 16777216 * d
  | _ => 0

/-- The families' keys are their names' first four bytes, and the two
    lists are the names `__intrinsic_` tests. -/
example : intrinsicFam.map (·.1) = ["vec_", "nurl", "stri", "slic", "chan", "Chan", "thre", "canv", "audi", "puts", "box_", "arc_", "rand", "host"].map
    (fun w => lo4 (bytesOf w)) := by decide +kernel
example : intrinsicExact = [
    "nurl_println", "nurl_println_int", "nurl_str_cat", "nurl_str_len", "nurl_print",
    "nurl_str_eq", "nurl_str_int", "nurl_eprintln", "nurl_eprint", "nurl_print_int",
    "nurl_str_to_int", "nurl_str_cmp", "nurl_str_starts", "nurl_str_ends", "nurl_str_find",
    "nurl_str_cat3", "nurl_str_cat4", "nurl_strdup", "nurl_eprint_int", "nurl_eprintln_int",
    "nurl_free_count", "nurl_alloc_count", "nurl_str_float", "nurl_argv_get", "nurl_argv_count", "nurl_read_file", "nurl_read_line", "nurl_is_nan", "nurl_is_inf", "nurl_str_get", "string_data", "string_from", "string_len",
    "string_push_str", "string_push_char", "string_free", "string_new", "string_with_cap", "string_eq",
    "string_push_int", "string_get", "string_substr", "string_from_slice", "string_to_lower",
    "string_to_upper", "slice_byte", "slice_of_str", "slice_index_unquoted", "thread_join", "thread_spawn_owned",
    "canvas_open", "canvas_present", "canvas_sleep", "canvas_should_close", "canvas_close",
    "canvas_mouse_x", "canvas_mouse_y", "canvas_mouse_btn", "audio_level", "audio_bin",
    "audio_bin_count", "audio_peak_bin", "audio_centroid", "audio_freq_of", "audio_sample_rate",
    "audio_is_silent", "audio_ready", "audio_out_open", "audio_out_push", "puts", "rand_hex_str",
    "host_udp_open", "host_tcp_open", "host_port", "host_udp_recv", "host_udp_reply", "host_accept", "host_file_open", "host_read", "host_write", "host_close", "host_poll", "host_catch_signals", "host_signal", "host_run_as", "host_random"].map bytesOf := by
  decide +kernel
example : intrinsicPrefix = [
    "vec_push__", "vec_len__", "vec_at__", "vec_new__", "vec_free__", "vec_clear__",
    "vec_truncate__", "vec_reserve__", "vec_shrink_to_fit__", "vec_set__", "vec_put__",
    "vec_with_cap__", "vec_get__", "slice_from_vec__", "slice_len__",
    "chan_send__", "chan_recv__", "chan_new__", "chan_try_recv__", "chan_close__",
    "Channel_share__", "box_new__", "box_get__", "arc_new__", "arc_clone__", "arc_get__"].map bytesOf := by decide +kernel

/-- Is `f` a library call the translator makes a construct of, by its
    name's bytes against every name (`intrinsicName_eq`: this is the test
    `intrinsicName` makes)? -/
def intrinsicNameL0 (f : W) : Bool :=
  intrinsicExact.anyK (· == wordOf f) || intrinsicPrefix.anyK (prefixN · (wordOf f))

/-- The family of key `k`: its exact names and its prefixes. -/
def famOf (k : Nat) : List (Nat × List (List Nat) × List (List Nat)) →
    Option (List (List Nat) × List (List Nat))
  | [] => none
  | e :: es => if e.1 == k then some e.2 else famOf k es

/-- Is `f` a library call the translator makes a construct of? Its family
    first, by number; then its bytes against that family's names. -/
def intrinsicName0 (f : W) : Bool :=
  match famOf (f % 4294967296) intrinsicFam with
  | none => false
  | some x => x.1.anyK (· == wordOf f) || x.2.anyK (prefixN · (wordOf f))

/-- A word whose bytes start `p :: ps`, read with fuel `f`: its last byte
    is `p`, and the rest start `ps`. -/
theorem prefixN_wordGo_cons (p : Nat) (ps : List Nat) (f n : Nat)
    (h : prefixN (p :: ps) (wordGo f n) = true) :
    n % 256 = p ∧ prefixN ps (wordGo (f - 1) (n / 256)) = true := by
  cases f with
  | zero => simp [wordGo, prefixN] at h
  | succ f =>
    by_cases hn : n < 256
    · simp [wordGo, hn, prefixN] at h
    · simp only [wordGo, hn, decide_false, prefixN, Bool.and_eq_true, beq_iff_eq] at h
      exact ⟨h.1.symm, by simpa using h.2⟩

/-- A number's four last base-256 digits are its low 32 bits. -/
theorem lo4_of_digits (a b c d f : Nat) (h1 : f % 256 = a) (h2 : f / 256 % 256 = b)
    (h3 : f / 256 / 256 % 256 = c) (h4 : f / 256 / 256 / 256 % 256 = d) :
    f % 4294967296 = a + 256 * b + 65536 * c + 16777216 * d := by
  have d1 := Nat.div_add_mod f 256
  have d2 := Nat.div_add_mod (f / 256) 256
  have d3 := Nat.div_add_mod (f / 256 / 256) 256
  have d4 := Nat.div_add_mod (f / 256 / 256 / 256) 256
  have hlt : a + 256 * b + 65536 * c + 16777216 * d < 4294967296 := by omega
  generalize f / 256 / 256 / 256 / 256 = q4 at *
  generalize f / 256 / 256 / 256 = q3 at *
  generalize f / 256 / 256 = q2 at *
  generalize f / 256 = q1 at *
  have hf : f = (a + 256 * b + 65536 * c + 16777216 * d) + 4294967296 * q4 := by omega
  rw [hf, Nat.add_mul_mod_self_left, Nat.mod_eq_of_lt hlt]

/-- Four bytes a word starts with are its low 32 bits. -/
theorem prefixN_lo4 (q : List Nat) (hq : q.length = 4) (f : W)
    (h : prefixN q (wordOf f) = true) : f % 4294967296 = lo4 q := by
  match q, hq with
  | [a, b, c, d], _ =>
    unfold wordOf at h
    obtain ⟨h1, h⟩ := prefixN_wordGo_cons _ _ _ _ h
    obtain ⟨h2, h⟩ := prefixN_wordGo_cons _ _ _ _ h
    obtain ⟨h3, h⟩ := prefixN_wordGo_cons _ _ _ _ h
    obtain ⟨h4, _⟩ := prefixN_wordGo_cons _ _ _ _ h
    simp only [lo4]
    exact lo4_of_digits a b c d f h1 h2 h3 h4

/-- A prefix's first bytes are a prefix. -/
theorem prefixN_take (n : Nat) (p cs : List Nat) (h : prefixN p cs = true) :
    prefixN (p.take n) cs = true := by
  induction p generalizing n cs with
  | nil => simp [prefixN]
  | cons a as ih =>
    cases n with
    | zero => simp [prefixN]
    | succ n =>
      cases cs with
      | nil => simp [prefixN] at h
      | cons c cs =>
        simp only [prefixN, Bool.and_eq_true] at h
        simp only [List.take_succ_cons, prefixN, Bool.and_eq_true]
        exact ⟨h.1, ih n cs h.2⟩

/-- Equal bytes are a prefix. -/
theorem prefixN_of_beq (p cs : List Nat) (h : (p == cs) = true) : prefixN p cs = true := by
  have he : p = cs := by simpa using h
  subst he
  induction p with
  | nil => simp [prefixN]
  | cons a as ih => simp [prefixN, ih]

/-- A family found is one of the table's. -/
theorem famOf_mem (k : Nat) : ∀ (l : List (Nat × List (List Nat) × List (List Nat))) x,
    famOf k l = some x → ∃ e ∈ l, e.2 = x := by
  intro l
  induction l with
  | nil => intro x h; simp [famOf] at h
  | cons e es ih =>
    intro x h
    simp only [famOf] at h
    cases hk : (e.fst == k) <;> simp only [hk] at h
    · obtain ⟨e', he', hx⟩ := ih x h
      exact ⟨e', by simp [he'], hx⟩
    · exact ⟨e, by simp, by simpa using h⟩

/-- Each family is the one its key finds, and every name of it is at least
    four bytes, the first four the family's key. -/
theorem intrinsicFam_keys : intrinsicFam.all (fun e =>
    decide (famOf e.1 intrinsicFam = some e.2) &&
    (e.2.1 ++ e.2.2).all (fun p => (p.take 4).length == 4 && lo4 (p.take 4) == e.1)) = true := by
  decide +kernel

/-- The family test changes no answer: `intrinsicName` is the test of the
    name's bytes against every name of the two lists, for every word. -/
theorem intrinsicName0_eq (f : W) : intrinsicName0 f = intrinsicNameL0 f := by
  have hall := intrinsicFam_keys
  rw [List.all_eq_true] at hall
  have key : ∀ e ∈ intrinsicFam, ∀ p ∈ e.2.1 ++ e.2.2, prefixN p (wordOf f) = true →
      famOf (f % 4294967296) intrinsicFam = some e.2 := by
    intro e he p hp hpre
    have h := hall e he
    simp only [Bool.and_eq_true, decide_eq_true_eq, List.all_eq_true, beq_iff_eq] at h
    have hp' := h.2 p hp
    rw [prefixN_lo4 (p.take 4) hp'.1 f (prefixN_take 4 p _ hpre), hp'.2]
    exact h.1
  cases hL : intrinsicNameL0 f with
  | true =>
    simp only [intrinsicNameL0, List.anyK_eq, intrinsicExact, intrinsicPrefix, Bool.or_eq_true, List.any_eq_true,
      List.mem_flatMap] at hL
    simp only [intrinsicName0, List.anyK_eq]
    rcases hL with ⟨p, ⟨e, he, hp⟩, hb⟩ | ⟨p, ⟨e, he, hp⟩, hb⟩
    · rw [key e he p (List.mem_append_left _ hp) (prefixN_of_beq p _ hb)]
      simp only [Bool.or_eq_true, List.any_eq_true]
      exact Or.inl ⟨p, hp, hb⟩
    · rw [key e he p (List.mem_append_right _ hp) hb]
      simp only [Bool.or_eq_true, List.any_eq_true]
      exact Or.inr ⟨p, hp, hb⟩
  | false =>
    simp only [intrinsicName0, List.anyK_eq]
    cases hf : famOf (f % 4294967296) intrinsicFam with
    | none => rfl
    | some x =>
      obtain ⟨e, he, hx⟩ := famOf_mem _ _ _ hf
      subst hx
      cases hc : (e.2.1.any (· == wordOf f) || e.2.2.any (prefixN · (wordOf f))) with
      | false => simpa using hc
      | true =>
        exfalso
        have : intrinsicNameL0 f = true := by
          simp only [Bool.or_eq_true, List.any_eq_true] at hc
          simp only [intrinsicNameL0, List.anyK_eq, intrinsicExact, intrinsicPrefix, Bool.or_eq_true,
            List.any_eq_true, List.mem_flatMap]
          rcases hc with ⟨p, hp, hb⟩ | ⟨p, hp, hb⟩
          · exact Or.inl ⟨p, ⟨e, he, hp⟩, hb⟩
          · exact Or.inr ⟨p, ⟨e, he, hp⟩, hb⟩
        rw [hL] at this
        cases this

/-- (AGORA-1187) `vec_with_cap` of an element other than a number: no
    construct of the translation's (`withCapS` grows a `Vec` of numbers), a
    library function like any other, assumed by a stub. -/
def vwcOtherB (f : W) : Bool := prefixN vecWithCapB (wordOf f) && !intTyB ((wordOf f).drop 14)

/-- (AGORA-1329) `vec_get` of an element other than a number: no construct
    of the translation's (its row, `B.vec_get_refines`, is of numbers), a
    library function like any other, assumed by a stub. -/
def vgOtherB (f : W) : Bool := prefixN vecGetB (wordOf f) && !intTyB ((wordOf f).drop 9)

/-- `vwcOtherB f || vgOtherB f`, the name's bytes read once (`wordOf` of
    every `vec_…` call is the elaboration's cost). -/
def vecOtherB (f : W) : Bool :=
  let w := wordOf f
  (prefixN vecWithCapB w && !intTyB (w.drop 14)) || (prefixN vecGetB w && !intTyB (w.drop 9))

theorem vecOtherB_eq (f : W) : vecOtherB f = (vwcOtherB f || vgOtherB f) := rfl

/-- Is `f` a library call the translator makes a construct of (by its
    family, `intrinsicName0`), not a `vec_with_cap` nor a `vec_get` of other
    than numbers? -/
def intrinsicName (f : W) : Bool := intrinsicName0 f && !vecOtherB f

/-- …by its bytes against every name (`intrinsicNameL0`). -/
def intrinsicNameL (f : W) : Bool := intrinsicNameL0 f && !vecOtherB f

/-- The family test changes no answer (`intrinsicName0_eq`). -/
theorem intrinsicName_eq (f : W) : intrinsicName f = intrinsicNameL f := by
  simp only [intrinsicName, intrinsicNameL, intrinsicName0_eq]


-- (Each name `intrP` tests is a name `intrinsicName` takes, since the two
-- lists are made of these very constants (`intrinsicFam`): no function of the
-- program is named like one, and a call is the library's or the program's,
-- never both.)

/-- The calls whose result the translator takes for a view of an argument
    (`__views_of`, `__view_vars`): `string_data…`, `slice_from_vec__…`,
    `vec_at__…`, `slice_at__…` (prefixes). -/
def viewCallB : List (List Nat) := [
  [115, 116, 114, 105, 110, 103, 95, 100, 97, 116, 97],
  [115, 108, 105, 99, 101, 95, 102, 114, 111, 109, 95, 118, 101, 99, 95, 95],
  [118, 101, 99, 95, 97, 116, 95, 95],
  [115, 108, 105, 99, 101, 95, 97, 116, 95, 95]]
example : viewCallB = ["string_data", "slice_from_vec__", "vec_at__", "slice_at__"].map bytesOf := by
  decide +kernel

/-- Of those, the ones `letCallOk` refuses a `let` of: all but `vec_at__…`
    (an element lent out of the Vec, `.at`), and of these all but
    `slice_from_vec__…` and `string_data` itself (`.view`). -/
def viewOutB : List (List Nat) := viewCallB.filterK (· != [118, 101, 99, 95, 97, 116, 95, 95])
example : viewOutB = ["string_data", "slice_from_vec__", "slice_at__"].map bytesOf := by decide +kernel

def indexOf (xs : List W) (x : W) : Option Nat :=
  match xs with
  | [] => none
  | y :: ys => if y == x then some 0 else (indexOf ys x).mapK (· + 1)

def nth? {α : Type} : List α → Nat → Option α
  | [], _ => none
  | a :: _, 0 => some a
  | _ :: as, n + 1 => nth? as n

/-! ### The `sum` lines -/

/-- `key=value`: the text before the first `=`, and after it. -/
def splitKV : List Nat → List Nat → Option (List Nat × List Nat)
  | [], _ => none
  | ch :: r, acc => if ch == 61 then some (acc.reverseK, r) else splitKV r (ch :: acc)

/-- Each top-level line of the IR (outside every function), as the reader
    takes it: lines inside a function are its own. -/
def topLines : Lines → Bool → List (List W)
  | [], _ => []
  | l :: ls, inFn =>
    match l with
    | w :: _ =>
      if w == kFn then topLines ls true
      else if w == kEndfn then topLines ls false
      else if inFn then topLines ls inFn else l :: topLines ls inFn
    | [] => if inFn then topLines ls inFn else l :: topLines ls inFn

/-- A function's summary: the `key=value` words of its last `sum` line,
    as their numbers, looked up by key (`Summary.val`). -/
abbrev Summary := List W

/-- The function a `sum` line is of, and its pairs. -/
def sumLine : List W → Option (W × Summary)
  | kSum :: name :: rest => some (name, rest.drop 1)
  | _ => none

/-- The summary of function `f`: its last `sum` line's (`lastOfName_eq`),
    no pair where it has no line. -/
def sumOf (tops : List (List W)) (f : W) : Summary := (lastOfName sumLine tops f).getD []

/-- The bytes `bs` as the digits of a number, the first the lowest (a
    word's number without its leading 1: `encB bs = 256 ^ bs.length + loB bs`). -/
def loB (bs : List Nat) : Nat := bs.foldrK (fun b acc => acc * 256 + b) 0

/-- The value of `key` in a summary: the text after the `=` of its last
    word that starts `key=` (`key` holds no `=`). The word's number tells
    that at once: its low `key.length + 1` bytes are those of `key=` (one
    GMP remainder), and it holds more bytes than those (a word of no more
    has its leading 1 among them); the value is the number above them.
    It is the answer of the pairs read whole (each word's bytes split at
    their first `=`, `splitKV`, a word without one passed over) without
    reading any word's bytes but the value's. -/
def Summary.val (sm : Summary) (key : List Nat) : Option (List Nat) :=
  let m := 256 ^ (key.length + 1)
  let c := loB (key ++ [61])
  sm.foldlK (fun acc w => if w % m == c && 0 < w / m then some (wordOf (w / m)) else acc) none

example : Summary.val [enc "sink=1 2", enc "sinks=3", enc "sink", enc "keeps=0", enc "sink=4"]
    (bytesOf "sink") = some (bytesOf "4") := by decide +kernel
example : Summary.val [enc "sink=", enc "keeps=0"] (bytesOf "sink") = some [] := by decide +kernel
example : Summary.val [enc "sinkx=1", enc "sin=1", enc "=1"] (bytesOf "sink") = none := by decide +kernel

/-- The value of `key` in function `f`'s summary. -/
def sumVal (tops : List (List W)) (f : W) (key : List Nat) : Option (List Nat) := (sumOf tops f).val key

/-- The words of a text. -/
def wordsOf : List Nat → List Nat → List (List Nat)
  | [], cur => if cur.isEmpty then [] else [cur.reverseK]
  | ch :: r, cur =>
    if isWs ch then (if cur.isEmpty then wordsOf r [] else cur.reverseK :: wordsOf r [])
    else wordsOf r (ch :: cur)

/-- Is `j` one of the numbers among the words of a summary value? -/
def numIn (v : Option (List Nat)) (j : Nat) : Bool :=
  match v with
  | none => false
  | some cs => (wordsOf cs []).anyK fun w =>
      match w with
      | [] => false
      | _ => digitsN w 0 == some j

/-- The summary's answers that say how a function's result may come from a
    parameter: handed back as it was given (`ret_alias`, `retpass`,
    `retptr`), lent from one (`lsrc`, `lkind`, `retlend`, `retpart`,
    `retread`, `ret_borrow`), a closure or capture of one (`retclo`,
    `retcap`, `retcloeff`), per call (`retdyn`), or a copy of its views
    (`vcopies`). -/
def staticDepKeys : List (List Nat) :=
  [kRetAlias, [108, 115, 114, 99], kLkind, kRetlend, [114, 101, 116, 112, 97, 114, 116], kRetptr,
   [114, 101, 116, 112, 97, 115, 115], [114, 101, 116, 114, 101, 97, 100], kRetdyn, kRetclo, [114, 101, 116, 99, 97, 112],
   [114, 101, 116, 99, 108, 111, 101, 102, 102], [114, 101, 116, 95, 98, 111, 114, 114, 111, 119], [118, 99, 111, 112, 105, 101, 115]]

/-- (AGORA-1284, the translator's `__lends_any`) Does the summary record no
    way the result may come from a parameter (`staticDepKeys` but
    `retdyn`)? A per-call result whose owned answer may hand over storage
    (`retost`) is then the owned one it is: each other answer holds nothing. -/
def dynOwnedB (sm : Summary) : Bool :=
  (staticDepKeys.filterK (· != kRetdyn)).allK fun k => (sm.val k).isNone

/-- (AGORA-1270, the translator's `__static_view`) Does the result view
    nothing the function was handed: `ret_unowned=1`, no `ret_owned`, the
    walk answered `rviews=:`, no parameter, and the summary records no way
    the result may come from a parameter (`staticDepKeys`: a raw text
    handed back as given has `rviews=:` too)? (A global is a constant from
    a literal: such a result is static text.) -/
def staticViewB (sm : Summary) : Bool :=
  (sm.val kRetOwned).isNone && sm.val kRetUnowned == some [49] && sm.val kRviews == some [58]
    && staticDepKeys.allK fun k => (sm.val k).isNone

-- a literal handed back (`parse_err_msg`) is static text; a raw text
-- handed back as given (`@ ident s x → s { ^ x }`) or lent from a
-- parameter (`string_data`'s caller) is not, though its `rviews` is `:`
example : staticViewB [enc "safe=1", enc "rviews=:", enc "ret_unowned=1", enc "body_done=1"] = true := by
  decide +kernel
example : staticViewB [enc "rviews=:", enc "ret_alias=0", enc "lsrc=0", enc "retptr=0",
    enc "retpass=0", enc "ret_unowned=1", enc "lkind=1"] = false := by decide +kernel
example : staticViewB [enc "rviews=:", enc "lsrc=0", enc "retlend=0", enc "ret_unowned=1"] = false := by
  decide +kernel

/-- Does `f` hand back a value that views what it was handed
    (`__borrowed`)? -/
def borrowedB (sm : Summary) : Bool :=
  match sm.val kRetOwned with
  | some _ => false
  | none =>
    if sm.val kRetUnowned == some [49] then true      -- "1"
    else match sm.val kRviews with
      | none => false
      | some v => !(v == [58] || v == [])                     -- ":"

/-- A word that is the decimal text of `j` (`__ns j`: no leading zero). -/
def decIs (w : List Nat) (j : Nat) : Bool :=
  match w with
  | [] => false
  | [48] => j == 0
  | 48 :: _ => false
  | _ => digitsN w 0 == some j

/-- Is the word `j` among the words of `key` in `f`'s summary
    (`__sum_has_word`: the words compared as text)? -/
def sumHasWord (sm : Summary) (key : List Nat) (j : Nat) : Bool :=
  match sm.val key with
  | none => false
  | some cs => (wordsOf cs []).anyK (decIs · j)

/-- (the translator's `__sum_drops`) Does the summary say that the function
    releases what its parameter `j` holds, or a part of it (AGORA-1716: a
    word `0.p.rows`, the place from the parameter's number on)? -/
def dropsB (sm : Summary) (j : Nat) : Bool :=
  match sm.val kDrops with
  | none => false
  | some cs => (wordsOf cs []).anyK fun w => decIs w j || (w.containsK 46 && decIs (w.takeWhile (· != 46)) j)

/-- (AGORA-1187, the translator's `__cs_rv_named`) The parameters a
    summary's `rviews` names (after the `:`, between commas or blanks, one
    at least), each once: `k`, its own buffer or handle, and (AGORA-1758)
    `%k`, what it views itself; none where any word is another (`^k`), or
    longer than 18 digits (a number past what an index is read as). -/
def rvNamed (sm : Summary) : List Nat :=
  match sm.val kRviews with
  | none => []
  | some v =>
    let ps := ((piecesAt 44 (v.dropWhile (· == 58)) []).flatMap (piecesAt 32 · [])).filterK (!·.isEmpty)
    let ds := ps.mapK fun tk => match tk with
      | 37 :: r => r
      | _ => tk
    if ds.allK (fun tk => !tk.isEmpty && tk.length ≤ 18 && (digitsN tk 0).isSome) then
      (ds.filterMap (digitsN · 0)).foldlK (fun a k => if a.containsK k then a else a ++ [k]) []
    else []

/-- (AGORA-1187, the translator's `__svr_keep`) Does a function keep its
    parameter `j` only in the value it hands back, as a view: its summary's
    `keeps` names it, `sink` and `escapes` do not, its `rviews` (each a
    parameter's own buffer) names it, and no answer aliases, copies, is
    lent or per call, owned or a closure (no `ret_alias`, `retdyn`,
    `ret_owned`, `ret_unowned=1`, `retclo`)? Such a parameter is a view,
    not a `sink` (`sinkP`, `viewParamB`), and the result holds it
    (`svrKs`). -/
def svrKeepB (sm : Summary) (j : Nat) : Bool :=
  sumHasWord sm kKeeps j && !sumHasWord sm kSink j && !sumHasWord sm kEscapes j &&
    (sm.val kRetAlias).isNone && (sm.val kRetOwned).isNone && (sm.val kRetclo).isNone &&
    sm.val kRetdyn != some [49] && sm.val kRetUnowned != some [49] && (rvNamed sm).containsK j

/-- The parameters the walk inferred consumed (`sink=`) or kept (`keeps=`):
    the callee owns them (`__flags`). (AGORA-1187) Not one kept only in the
    value handed back, a view the result holds (`svrKeepB`). -/
def sinkP (sm : Summary) (j : Nat) : Bool :=
  numIn (sm.val kSink) j || (numIn (sm.val kKeeps) j && !svrKeepB sm j)

/-- AGORA-1076: does `f` keep its parameter `j` or let it escape, not as a
    `sink` (`__kept`: the summary's `keeps` / `escapes` without its `sink`)? -/
def keptB (sm : Summary) (j : Nat) : Bool :=
  (sumHasWord sm kKeeps j || sumHasWord sm kEscapes j) && !sumHasWord sm kSink j

/-- What `f` does to its parameter `j` through the handle, from the walk's
    summary (`__summary_change`): A2's bound of it, or nothing. -/
def changeOf (sm : Summary) (j : Nat) : Option Eff :=
  let d := dropsB sm j
  let r := sumHasWord sm kReallocs j
  let ir := sumHasWord sm kIreallocs j
  let mu := sumHasWord sm kMutates j
  if d || mu || (r && ir) then some .drop
  else if r then some .realloc
  else if ir then some .dropIn
  else none

/-- (AGORA-1830) `thru`: the summary key of a parameter that is not `inout`
    and whose function changes something the caller lends through it. -/
def kThruP : List Nat := [116, 104, 114, 117]
example : kThruP = bytesOf "thru" := by decide +kernel

/-- Does the summary say the function changes what parameter `j` is handed,
    its own buffer or, through what the caller lends, something in it
    (`__changed_by`)? -/
def changedB (sm : Summary) (j : Nat) : Bool := (changeOf sm j).isSome || sumHasWord sm kThruP j

/-- (AGORA-1830) `rlend`: the summary key of the parameters the result views,
    or holds a view of, that nothing else in the summary names. -/
def kRlend : List Nat := [114, 108, 101, 110, 100]
example : kRlend = bytesOf "rlend" := by decide +kernel

/-- `replaces`: the summary key of a parameter given another value. -/
def kReplaces : List Nat := [114, 101, 112, 108, 97, 99, 101, 115]
example : kReplaces = bytesOf "replaces" := by decide +kernel

/-- (AGORA-1676, the translator's `__nums_changed`) Does the summary of a
    function that takes parameter `j` `inout` say no more of it: none of its
    buffers dropped, moved, written or replaced, the value given no other,
    and no view left in a parameter? Then numbers in fields are all that
    changes. -/
def numsChangedB (sm : Summary) (j : Nat) : Bool :=
  (changeOf sm j).isNone && !sumHasWord sm kReplaces j && sm.val kVkeeps == some [58]

/-- A word's leading decimal digits: their number, how many, and the rest. -/
def digitsSplit : List Nat → Nat → Nat → Nat × Nat × List Nat
  | c :: cs, v, n => if 48 ≤ c && c ≤ 57 then digitsSplit cs (v * 10 + (c - 48)) (n + 1) else (v, n, c :: cs)
  | [], v, n => (v, n, [])

/-- A `vholds` word `h>k`: digits, `>`, digits, nothing after. -/
def holdPair (w : List Nat) : Option (Nat × Nat) :=
  match digitsSplit w 0 0 with
  | (h, hn, 62 :: rest) =>
    match digitsSplit rest 0 0 with
    | (q, qn, []) => if hn > 0 && qn > 0 then some (h, q) else none
    | _ => none
  | _ => none

/-- Insert into an ascending list. -/
def insertKey (x : Nat) : List Nat → List Nat
  | [] => [x]
  | y :: ys => if x ≤ y then x :: y :: ys else y :: insertKey x ys

/-- (AGORA-1054) A function's `vholds` pairs (`__hold_pairs`): each word
    `h>k`, `h ≠ k`, both below `np`, as `h * 65536 + k`, in order, each
    once; a word of another form names no pair. -/
def holdPairsOf (sm : Summary) (np : Nat) : List Nat :=
  match sm.val kVholds with
  | some (58 :: rest) =>
    (wordsOf rest []).foldlK (fun acc w =>
      match holdPair w with
      | some (h, q) =>
        let k := h * 65536 + q
        if h != q && h < np && q < np && !acc.containsK k then acc ++ [k] else acc
      | none => acc) []
  | _ => []

/-- `Fn.outHolds` from pairs and the parameters' modes (`__holds_of`):
    each pair whose `h` is `inout` and `k` read only or `inout`, as
    `(h + shift, k + shift, .view)`, ascending, each once. The checker
    verifies a body against it (`FnOK`). -/
def holdsOf (ps : List Nat) (modes : List PMode) (shift : Nat) : List (Nat × Nat × Kind) :=
  let keys := ps.foldlK (fun acc k =>
    let okH := match modes[k / 65536]? with
      | some (.inout _) => true
      | _ => false
    let okQ := match modes[k % 65536]? with
      | some .inp => true
      | some (.inout _) => true
      | _ => false
    if okH && okQ && !acc.containsK k then acc ++ [k] else acc) []
  (keys.foldlK (fun a x => insertKey x a) []).mapK fun k => (k / 65536 + shift, k % 65536 + shift, .view)

/-- A function's own `outHolds` (`__out_holds`). -/
def outHoldsOf (sm : Summary) (ps : List (PMode × Ty)) (shift : Nat) : List (Nat × Nat × Kind) :=
  holdsOf (holdPairsOf sm ps.length) (ps.mapK (·.1)) shift

/-- (AGORA-1644, the translator's `__keeps_said`) Does `oh`, a function's
    `outHolds`, name every view its summary says it leaves in a parameter
    (`vkeeps`, a word `h>k`: a view of parameter `k` in `h`; `h>%k`: what
    `k` holds, too; `k`: in one of them)? Any other word (`h>.s`, a view of
    a field stored beside it) it cannot say. A word of an `h` whose type
    holds no view (`ps`, the parameters) says nothing, it is given a copy;
    nor does one of an `h` the function takes over. -/
def keepsSaid (sm : Summary) (ps : List (PMode × Ty)) (oh : List (Nat × Nat × Kind)) : Bool :=
  match sm.val kVkeeps with
  | some (58 :: rest) =>
    (wordsOf rest []).allK fun w =>
      let (h, d, r) := digitsSplit w 0 0
      d != 0 && match r with
        | [] => oh.anyK fun e => e.2.1 == h
        | 62 :: r1 =>
          -- (…of a type that holds no view: what it is given is a copy; or
          -- taken over: nothing of it is left with the caller)
          (match ps[h]? with
            | some p => !p.2.holdsView || p.1 == .sink
            | none => false) ||
          let r2 := match r1 with
            | 37 :: r3 => r3
            | _ => r1
          let (k, d2, r4) := digitsSplit r2 0 0
          d2 != 0 && r4.isEmpty && oh.anyK fun e => e.1 == h && e.2.1 == k
        | _ => false
  | _ => true

/-- What a result of type `rt` holds, `hs` what its summary says it lends:
    a borrowed one of a type that holds no view holds none (`A2.Fn.resFree`,
    `__free_holds`; AGORA-1351): what it borrows, its path says. -/
def freeHolds (own : Bool) (rt : Ty) (hs : List (Nat × Kind)) : List (Nat × Kind) :=
  match hs with
  | [] => []
  -- (AGORA-1676) nor does a slice of numbers, or raw text: it is a view, and
  -- what it points into its lends say; its elements hold nothing
  | hs => if !own && (match rt with | .int => false | .slice .int => true | t => !t.holdsView) then [] else hs

/-- What a code's summary says it does to its parameter `j`
    (`__clo_unions`): 1 drops, 2 reallocs, 4 ireallocs, 8 mutates. -/
def codeBits (sm : Summary) (j : Nat) : Nat :=
  (if dropsB sm j then 1 else 0) + (if sumHasWord sm kReallocs j then 2 else 0) +
    (if sumHasWord sm kIreallocs j then 4 else 0) + (if sumHasWord sm kMutates j then 8 else 0)

/-- Two masks or'd, element by element (the shorter one padded with 0). -/
def orMasks : List Nat → List Nat → List Nat
  | [], b => b
  | a, [] => a
  | x :: xs, y :: ys => (x ||| y) :: orMasks xs ys

/-- The mode a closure code's parameter `j` of type `vl` takes from its
    type's union of changes `mk` (`__cu_mode`: `__summary_change`'s rule, for
    a `Vec`, a struct or an enum, as a function's parameter, `modeOf`). -/
def cuMode (mk : List Nat) (j : Nat) (vl : Ty) : PMode :=
  match vl with
  | .vec _ | .prod _ _ | .sum _ _ =>
    let b := mk.getD j 0
    if b % 2 == 1 || (b / 8) % 2 == 1 || (b / 2) % 4 == 3 then .inout .drop
    else if (b / 2) % 2 == 1 then .inout .realloc
    else if (b / 4) % 2 == 1 then .inout .dropIn
    else .inp
  | _ => .inp

/-! ### A function's statements, as a tree -/

/-- A statement of a body with its blocks closed: a simple statement (its
    words), a `ret` that ends its list (`retnx`: the translator's), a
    `drop` with the body's lines after it (`after`: what its check reads),
    and the blocks of the subset. -/
inductive Item where
  | st (ws : List W)
  | retnx (ws : List W)
  | dropAt (ws : List W) (after : List (List W))
  | scope (b : List Item)
  | ite (c : W) (a b : List Item)
  | loop (cond : List Item) (c : W) (body : List Item)
  | each (x xs : W) (body : List Item)
  | mat (c : W) (arms : List (List W × List Item))

/-- How a list of statements ended. -/
inductive Close where
  | eof
  | fin
  | els
  | lc (c : W)
  | arm (a : List W)

/-- What `parseB` hands a line: itself at the fuel left, for the lines
    after it (`PB`), and `parseArms` (`PA`). -/
abbrev PB := List (List W) → List Item → Option (List Item × Close × List (List W))
abbrev PA := List W → List (List W) → List (List W × List Item) →
  Option (List (List W × List Item) × List (List W))

/-- A block's opener (`scope`, `if`, `loop`, `foreach`, `match`), its
    words after the first `ws`: the block read, then the lines after it
    (`parseB`'s). -/
def parseOpen (pb : PB) (pa : PA) (w : W) (ws : List W) (ls : List (List W)) (acc : List Item) :
    Option (List Item × Close × List (List W)) :=
  if w == kScope then
    match pb ls [] with
    | some (b, .fin, ls') => pb ls' (.scope b :: acc)
    | _ => none
  else if w == kIf then
    match ws with
    | c :: _ =>
      match pb ls [] with
      | some (a, .fin, ls') => pb ls' (.ite c a [] :: acc)
      | some (a, .els, ls') =>
        match pb ls' [] with
        | some (b, .fin, ls'') => pb ls'' (.ite c a b :: acc)
        | _ => none
      | _ => none
    | [] => none
  else if w == kLoop then
    match pb ls [] with
    | some (cnd, .lc c, ls') =>
      match pb ls' [] with
      | some (b, .fin, ls'') => pb ls'' (.loop cnd c b :: acc)
      | _ => none
    | _ => none
  else if w == kForeach then
    match ws with
    | x :: xs :: _ =>
      match pb ls [] with
      | some (b, .fin, ls') => pb ls' (.each x xs b :: acc)
      | _ => none
    | _ => none
  else if w == kMatch then
    match ws with
    | c :: _ =>
      match ls with
      -- (AGORA-1339) an arm's words: its patterns (an or-pattern's
      -- several), then nurlc's mark where more decides the arm (`armPats`)
      | (a0 :: a1 :: a1s) :: ls1 =>
        if a0 == kArm then
          match pa (a1 :: a1s) ls1 [] with
          | some (arms, ls3) => pb ls3 (.mat c arms :: acc)
          | none => none
        else none
      | _ => none
    | [] => none
  else none

/-- A line `l` = `w :: ws` (`parseB`'s step): a closer ends the list, a
    `drop` and a statement are items, an opener is a block (`parseOpen`);
    `defer` is outside the subset. -/
def parseLine (pb : PB) (pa : PA) (w : W) (ws : List W) (l : List W) (ls : List (List W))
    (acc : List Item) : Option (List Item × Close × List (List W)) :=
  if w == kEnd then some (acc.reverseK, .fin, ls)
  else if w == kElse then some (acc.reverseK, .els, ls)
  else if w == kLoopcond then
    match ws with
    | c :: _ => some (acc.reverseK, .lc c, ls)
    | [] => none
  else if w == kArm then
    match ws with
    | [] => none
    | a => some (acc.reverseK, .arm a, ls)
  else if w == kDrop then pb ls (.dropAt l ls :: acc)
  else if w == kScope || w == kIf || w == kLoop || w == kForeach || w == kMatch then
    parseOpen pb pa w ws ls acc
  else if w == kDefer then none
  else pb ls (.st l :: acc)

mutual
/-- The statements up to the closer of their block, read into a tree, and
    the lines after it. A closer out of place, a block not closed, or an
    opener outside the subset (`defer`) is `none`. A `foreach x v` (step 5)
    is a block up to its `end`. A `match v` (step 7) is its arms, each `arm
    a …` (its words) and the statements up to the next `arm` or the match's
    `end`. -/
def parseB : Nat → List (List W) → List Item → Option (List Item × Close × List (List W))
  | 0, _, _ => none
  | _ + 1, [], acc => some (acc.reverseK, .eof, [])
  | f + 1, l :: ls, acc =>
    match l with
    | w :: ws => parseLine (parseB f) (parseArms f) w ws l ls acc
    | [] => none

/-- (AGORA-1187) A match's arms from the one whose words are `a`: each its
    words and its statements, up to the match's `end`. -/
def parseArms : Nat → List W → List (List W) → List (List W × List Item) →
    Option (List (List W × List Item) × List (List W))
  | 0, _, _, _ => none
  | f + 1, a, ls, acc =>
    match parseB f ls [] with
    | some (b, .arm a2, ls2) => parseArms f a2 ls2 ((a, b) :: acc)
    | some (b, .fin, ls2) => some (((a, b) :: acc).reverseK, ls2)
    | _ => none
end

/-- A `line` or a `drop`. -/
def isLD : Item → Bool
  | .st (kLine :: _) => true
  | .dropAt _ _ => true
  | _ => false

/-- A list whose last statement but `line`s and `drop`s is a `ret`: the
    statements before it, then the `ret` as the list's end (`retnx`; the
    `line`s and `drop`s after it are dropped, as the translator drops them). -/
def retSplit (items : List Item) : Option (List Item) :=
  match items.reverse.dropWhile isLD with
  | .st (kRet :: ws) :: before => some (before.reverseK ++ [.retnx (kRet :: ws)])
  | _ => none

/-- `let x r` followed (past `line`s and `drop`s) by `ret vx`: the
    statements after the `ret`. -/
def retAt (h1 : W) : List Item → Option (List Item)
  | .st [kRet, w] :: r => if wordOf w == 118 :: wordOf h1 then some r else none  -- 'v'
  | _ => none

/-! ### The translation -/

/-- What the translation changes as it goes: the next fresh variable, the
    temporaries of untracked numbers not yet bound (newest first), and the
    blocks open around the statement (an `exit` leaves `depth + 1`). -/
structure St where
  next : Nat
  lits : List (Nat × Rhs)
  depth : Nat
  /-- (step 10) Each spawn translated: its wrapper's place among the
      spawned codes and the interface its closure is of (`wsig`). -/
  wsig : List (Nat × Nat)
  /-- (AGORA-1346) The depth of the innermost loop's body, 0 outside every
      loop (a body is inside two blocks, so its depth is at least 2): a
      `continue` leaves the blocks open inside the body and the body's own,
      a `break` the loop's block too, as many as the blocks between them
      (a data enum's match whose default runs after its chain opens two). -/
  ld : Nat

def M (α : Type) : Type := St → Option (α × St)

instance : Monad M where
  pure a := fun s => some (a, s)
  bind m k := fun s => match m s with
    | some (a, s') => k a s'
    | none => none

def M.fail {α : Type} : M α := fun _ => none

def M.lift {α : Type} (o : Option α) : M α := fun s => o.mapK (·, s)

/-! Each step takes the state apart with one match: a field it does not
change is then the same term in the state it hands on, which the kernel has
reduced already. (`{ s with … }` keeps such a field as a projection of the
state before: a chain as long as the function, for every field.) -/

def M.fresh : M Nat := fun ⟨n, ls, d, w, b⟩ => some (n, ⟨n + 1, ls, d, w, b⟩)

/-- A temporary for an untracked number, bound around the statement that
    consumes it. -/
def M.temp (r : Rhs) : M Nat := fun ⟨n, ls, d, w, b⟩ => some (n, ⟨n + 1, (n, r) :: ls, d, w, b⟩)

def M.litTemp : M Nat := M.temp (.expr .any)

def M.depth : M Nat := fun s => some (s.depth, s)

def M.ld : M Nat := fun s => some (s.ld, s)

def M.setLd (l : Nat) : M Unit := fun ⟨n, ls, d, w, _⟩ => some ((), ⟨n, ls, d, w, l⟩)

/-- (AGORA-1346) The exit of a `continue` (`brk` false) or a `break`: the
    blocks open inside the innermost loop's body, then the body's own (and
    the loop's). None outside a loop. -/
def M.loopExit (brk : Bool) : M Stmt := do
  let d ← M.depth
  let l ← M.ld
  if l == 0 || d < l then M.fail
  pure (.exit (d - l + (if brk then 1 else 0)))

def M.spawnAt (j σ : Nat) : M Unit := fun ⟨n, ls, d, w, b⟩ => some ((), ⟨n, ls, d, (j, σ) :: w, b⟩)

def M.addDepth (k : Nat) : M Unit := fun ⟨n, ls, d, w, b⟩ => some ((), ⟨n, ls, d + k, w, b⟩)

def M.subDepth (k : Nat) : M Unit := fun ⟨n, ls, d, w, b⟩ => some ((), ⟨n, ls, d - k, w, b⟩)

/-- The temporaries not yet bound, set aside while a statement runs: it
    starts with none (`M.wrapLits` gives them back). -/
def M.saveLits : M (List (Nat × Rhs)) := fun ⟨n, ls, d, w, b⟩ =>
  some (ls, ⟨n, [], d, w, b⟩)

/-- The temporaries the statement made (all there are, since `M.saveLits`),
    each `(.letv q r …)` around `st` (the first made outermost; `r` is
    `.expr .any`, or a read of a global, `globTemp`),
    and the ones set aside back. (Not a count and a `take`/`drop` of one
    list: the kernel keeps a state's fields as terms, so each `drop` was
    one more step every later read of the list took again, quadratic in a
    function's statements; 65 000 steps of `List.drop` for
    `joins_each_freeing_a_different_vec`.) -/
def M.wrapLits (saved : List (Nat × Rhs)) (st : Stmt) : M Stmt := fun ⟨n, ls, d, w, b⟩ =>
  some (ls.foldlK (fun acc q => .letv q.1 q.2 acc) st, ⟨n, saved, d, w, b⟩)

/-- `(.seq a b)`, or `a` when `b` is `.skip` (`__seq`). -/
def seqS (a b : Stmt) : Stmt :=
  match b with
  | .skip => a
  | _ => .seq a b

/-! ### Where a variable is named -/

/-- The pieces of a word between its `/`s (a place `v3/a`: `v3`, `a`). -/
def slashPieces : List Nat → List Nat → List (List Nat)
  | [], cur => [cur.reverseK]
  | ch :: r, cur => if ch == 47 then cur.reverseK :: slashPieces r [] else slashPieces r (ch :: cur)

/-- A piece that is the text `v<k>` (`__is_v`: `k`'s decimal, no leading
    zero): `k`. -/
def vIdOf : List Nat → Option Nat
  | 118 :: ds => match ds with
    | [] => none
    | [48] => some 0
    | 48 :: _ => none
    | _ => digitsN ds 0
  | _ => none

/-- The variables a line names: every piece of every word (the
    translator's token scan after a `drop`). -/
def lineIds (l : List W) : List Nat :=
  l.foldrK (fun w acc => (slashPieces (wordOf w) []).filterMap vIdOf ++ acc) []

/-- A drop's check (`go`) reads the variables up to `maskB` as bits of one
    number: bit `i` of `maskAfter ls` is 1 exactly when a line of `ls` names
    `i` (`lineIds`), so the lines after a drop name a variable of its set
    exactly when the two numbers share a bit, when every variable of the set
    is up to `maskB` (a line's larger ones are none of them); otherwise the
    check reads the lines. The kernel computes `|||`, `&&&` and `2 ^ i` as
    numbers, at once, and keeps `maskAfter` of each suffix of a body: one
    pass for every drop of a function, not one a drop (on
    `joins_each_freeing_a_different_vec`, 44 drops in 470 lines: 2.26 →
    1.83 s of kernel for the whole Elab.lean part). -/
def maskB : Nat := 4096

def idBit (i : Nat) : Nat := if i ≤ maskB then 2 ^ i else 0

/-- A line's variables up to `maskB`, as bits. -/
def lineMask (l : List W) : Nat := (lineIds l).foldlK (fun m i => m ||| idBit i) 0

/-- The variables up to `maskB` the lines name, as bits. -/
def maskAfter : List (List W) → Nat
  | [] => 0
  | l :: ls => lineMask l ||| maskAfter ls

example : maskAfter (strs [["eval", "scalar", "2", "v3/a", "v5"], ["line", "x/v4000/v5000"]]) =
    2 ^ 3 ||| 2 ^ 5 ||| 2 ^ 4000 := by decide +kernel

/-- The root of a place (`v3/a`: `v3`) as a variable. -/
def rootId (w : List Nat) : Option Nat := vIdOf (w.takeWhile (· != 47))

/-- The body's `let j use vM` lines, in order, each as `(M, j)`: the
    steps a `let … use` chain passes a value along (`litAliasStep`). A body
    is read for them once (AGORA-1400): `__lit_aliases` asks them of every
    binding the views' passes look at, each pass a fixpoint. -/
def aliasEdges (body : List (List W)) : List (Nat × Nat) :=
  body.filterMap fun l => match l with
    | w0 :: j :: w2 :: op :: _ =>
      if w0 == kLet && w2 == kUse then
        match idOf j, varOf op with
        | some jj, some q => some (q, jj)
        | _, _ => none
      else none
    | _ => none

/-- One pass of `__lit_aliases` over the body's steps (`aliasEdges`): a
    `let j use vM` of an `M` of `s` adds `j`. -/
def litAliasStep (es : List (Nat × Nat)) (s : List Nat) : List Nat :=
  es.foldlK (fun acc e => if acc.containsK e.1 && !acc.containsK e.2 then e.2 :: acc else acc) s

/-- The pass is the translator's, which reads the body's lines one by one. -/
theorem litAliasStep_lines (body : List (List W)) (s : List Nat) :
    litAliasStep (aliasEdges body) s = body.foldl (fun acc l => match l with
      | w0 :: j :: w2 :: op :: _ =>
        if w0 == kLet && w2 == kUse then
          match idOf j, varOf op with
          | some jj, some q => if acc.contains q && !acc.contains jj then jj :: acc else acc
          | _, _ => acc
        else acc
      | _ => acc) s := by
  simp only [litAliasStep, List.foldlK_eq, List.containsK_eq]
  induction body generalizing s with
  | nil => rfl
  | cons l ls ih =>
    simp only [aliasEdges, List.filterMap_cons, List.foldl_cons] at ih ⊢
    rcases l with _ | ⟨w0, _ | ⟨j, _ | ⟨w2, _ | ⟨op, rest⟩⟩⟩⟩ <;> try exact ih s
    cases h : (w0 == kLet && w2 == kUse) <;> simp only [h]
    · exact ih s
    · cases idOf j <;> cases varOf op <;> first | exact ih _ | exact ih s

/-- (`__lit_aliases`) `s` and the bindings a `let … use` chain gives their
    value (`aliasEdges`), passes until one adds nothing. -/
def litAliases (es : List (Nat × Nat)) : Nat → List Nat → List Nat
  | 0, s => s
  | n + 1, s =>
    let s' := litAliasStep es s
    if s'.length == s.length then s else litAliases es n s'

/-- The body's closure literals (`let k closure f n v…`), each as its code
    and its captures, in order (AGORA-1400: read once a body). -/
def cloLits (body : List (List W)) : List (W × List W) :=
  body.filterMap fun l => match l with
    | w0 :: _ :: w2 :: code :: _ :: caps => if w0 == kLet && w2 == kClosure then some (code, caps) else none
    | _ => none

/-- (the translator's `__lit_captured`) Does a closure literal of the body
    (`cloLits`) capture variable `k`, or a binding a `let … use` chain gives
    `k`'s value (which shares its classification as a view,
    `viewVarStep`)? -/
def litCapturedB (body : List (List W)) (k : Nat) : Bool :=
  let al := litAliases (aliasEdges body) (body.length + 1) [k]
  (cloLits body).anyK fun e => e.2.anyK (fun w => match varOf w with | some v => al.containsK v | none => false)

/-- …which is the translator's question of the body's lines one by one. -/
theorem cloLits_any (body : List (List W)) (p : List W → Bool) :
    (cloLits body).any (fun e => p e.2) = body.any fun l => match l with
      | w0 :: _ :: w2 :: _ :: _ :: caps => w0 == kLet && w2 == kClosure && p caps
      | _ => false := by
  induction body with
  | nil => rfl
  | cons l ls ih =>
    unfold cloLits at ih ⊢
    rcases l with _ | ⟨w0, _ | ⟨x, _ | ⟨w2, _ | ⟨code, _ | ⟨y, caps⟩⟩⟩⟩⟩ <;>
      simp only [List.filterMap_cons, List.any_cons, Bool.false_or] <;> try exact ih
    cases h : (w0 == kLet && w2 == kClosure) <;>
      simp only [Bool.false_and, Bool.false_or, Bool.true_and, List.any_cons] <;>
      rw [ih]

/-- Code `name`'s lending captures (`__lends_cap`). -/
def lendCapsOf (lc : List (W × List Nat)) (name : W) : List Nat :=
  match lc.findK? (·.1 == name) with
  | some e => e.2
  | none => []

/-- Code `name`'s static captures (`__stat_cap`). -/
def statCapsOf (sc : List (W × List Nat)) (name : W) : List Nat :=
  match sc.findK? (·.1 == name) with
  | some e => e.2
  | none => []

/-- (AGORA-1187, the translator's `__lit_capt_static`) Does every closure
    literal of the body that captures `k`, or a binding a `let … use` chain
    gives `k`'s value, capture `k` itself as a static capture of its code
    (`scAt code a`: the code's capture at position `a` is static)? -/
def litCaptStaticB (body : List (List W)) (k : Nat) (scAt : W → Nat → Bool) : Bool :=
  let al := litAliases (aliasEdges body) (body.length + 1) [k]
  (cloLits body).allK fun e => e.2.zipIdx.allK (fun c => match varOf c.1 with
    | some v => !al.containsK v || (v == k && scAt e.1 c.2)
    | none => true)

/-- …which is the translator's question of the body's lines one by one. -/
theorem cloLits_all (body : List (List W)) (p : W → List W → Bool) :
    (cloLits body).all (fun e => p e.1 e.2) = body.all fun l => match l with
      | w0 :: _ :: w2 :: code :: _ :: caps => !(w0 == kLet && w2 == kClosure) || p code caps
      | _ => true := by
  induction body with
  | nil => rfl
  | cons l ls ih =>
    unfold cloLits at ih ⊢
    rcases l with _ | ⟨w0, _ | ⟨x, _ | ⟨w2, _ | ⟨code, _ | ⟨y, caps⟩⟩⟩⟩⟩ <;>
      simp only [List.filterMap_cons, List.all_cons, Bool.true_and] <;> try exact ih
    cases h : (w0 == kLet && w2 == kClosure) <;>
      simp only [Bool.not_false, Bool.not_true, Bool.true_or, Bool.false_or,
        Bool.true_and, List.all_cons] <;>
      rw [ih]

/-- AGORA-1243 (the translator's `__lit_view`): is variable `k` raw text
    nurlc binds a literal's constant to, untracked: a named binding (kind 1)
    of `i8*`, not mutable (bit 0: nurlc gives a mutable one an
    `nurl_strdup` copy of a literal) and not one codegen copied (CPCOPY,
    bit 9), that no closure literal captures but as a static capture
    (AGORA-1187, `litCaptStaticB`: any other capture is no view,
    `C.capOKB`: a binding captured so keeps its owned buffer)? -/
def litViewB (rvs : VTab) (body : List (List W)) (k : Nat)
    (scAt : W → Nat → Bool := fun _ _ => false) : Bool :=
  -- (its last `v` line, `lastVar` below; bits 0 and 9, `bitB` below)
  match lastVar rvs k with
  | some (_, kd, fl, t) => kd == 1 && t == kI8p && fl % 2 == 0 && fl / 2 ^ 9 % 2 == 0 && litCaptStaticB body k scAt
  | none => false

/-- AGORA-1253 (the translator's `__raw_alias`): is `let j use vY` an alias
    nurlc binds as a view of Y's raw text: `j` a named immutable `i8*`
    binding codegen gave no copy of its own, no closure captures (as
    `litViewB` asks), `Y` a named binding or a parameter of `i8*`, not
    `inout` (bit 1)? A temporary's value moves into its binding instead. -/
def rawAliasB (rvs : VTab) (body : List (List W)) (j y : Nat) : Bool :=
  match lastVar rvs j, lastVar rvs y with
  | some (_, kj, fj, tj), some (_, ky, fy, ty) =>
    kj == 1 && tj == kI8p && fj % 2 == 0 && fj / 2 ^ 9 % 2 == 0 && !litCapturedB body j &&
      ty == kI8p && (ky == 0 || ky == 1) && fy / 2 % 2 == 0
  | _, _ => false

/-- (AGORA-1187, the translator's `__lit_join`) Is variable `k` the join of
    a `?` / `??` of raw text whose every arm is a literal: `i8*`, bound by
    one `let k none`, given a value by `assign vK use c` lines alone (one at
    least), and captured by no closure literal (`litCapturedB`)? nurlc joins
    the literals' constants (a phi of their addresses) and copies none: the
    join is a view of static text, as an immutable binding of a literal is
    (`litViewB`). -/
def litJoinWith (ok : W → Bool) (rvs : VTab) (body : List (List W)) (k : Nat) :
    Bool :=
  let step := fun (acc : Option (Bool × Nat)) (l : List W) => acc.bind fun (decl, n) =>
    match l with
    | w0 :: w1 :: rest =>
      if w0 == kLet && idOf w1 == some k then
        match rest with
        | w2 :: _ => if decl || w2 != kNone then none else some (true, n)
        | [] => none
      else if w0 == kAssign && varOf w1 == some k then
        match rest with
        | w2 :: w3 :: _ => if w2 == kUse && ok w3 then some (decl, n + 1) else none
        | _ => none
      else some (decl, n)
    | _ => some (decl, n)
  (lastVar rvs k).mapK (·.2.2.2) == some kI8p &&
    match body.foldlK step (some (false, 0)) with
    | some (true, n) => n > 0 && !litCapturedB body k
    | _ => false

/-- (AGORA-1187, the translator's `__lit_join_cands`) The variables a
    join of literals may be: named raw text a `let k none` declares. -/
def litJoinCands (rvs : VTab) (body : List (List W)) : List Nat :=
  body.foldlK (fun acc l => match l with
    | w0 :: j :: w2 :: _ =>
      if w0 == kLet && w2 == kNone then
        match idOf j with
        | some k => if acc.containsK k || (lastVar rvs k).mapK (·.2.2.2) != some kI8p then acc else acc ++ [k]
        | none => acc
      else acc
    | _ => acc) []

/-- (AGORA-1187, the translator's `__lit_join_d`) The joins of literals of
    depth `e`, among `cands`: each a set from the one below, a pass of the
    body a candidate (a recursion into each arm's join would check one
    again for every path that reached it). -/
def litJoinLevel (rvs : VTab) (body : List (List W)) (cands : List Nat) :
    Nat → List Nat
  | 0 => cands.filterK (litJoinWith (· == kC) rvs body)
  | e + 1 =>
    let prev := litJoinLevel rvs body cands e
    cands.filterK fun k => litJoinWith (fun w => w == kC || match varOf w with
      | some j => j != k && prev.containsK j
      | none => false) rvs body k

/-- (AGORA-1187) …whose arms may give it, besides a literal, another join of
    literals (a nested `?` of literals), to a depth of `d` (the translator's
    `__lit_join_d`). -/
def litJoinD (d : Nat) (rvs : VTab) (body : List (List W)) (k : Nat) : Bool :=
  (litJoinLevel rvs body (litJoinCands rvs body) d).containsK k

/-- (AGORA-1187, the translator's `__view_join`) A join of views: raw text
    a `let k none` declares once, whose every arm gives it a literal or a
    binding that is a view (`views`), and no closure captures. Not static
    text, as a join of literals is (`litJoinB`). -/
def viewJoinB (rvs : VTab) (body : List (List W)) (views : List Nat) (k : Nat) : Bool :=
  litJoinWith (fun w => w == kC || match varOf w with
    | some j => j != k && views.containsK j
    | none => false) rvs body k

def litJoinB (rvs : VTab) (body : List (List W)) (k : Nat) : Bool :=
  litJoinD 4 rvs body k

/-- (AGORA-1187, the translator's `__static_join_ref`) Does operand `w` name
    a join of literals (`litJoinB`), or a binding that a `let … use` chain
    of immutable views (`rawAliasB`) gives one's value? The chain is
    followed at most once a line, as the translator follows it: at each
    binding, the last `let k use vY` line of the body gives its source. -/
def staticJoinRefB (rvs : VTab) (body : List (List W)) (w : W) : Bool :=
  let src := fun (k : Nat) => body.foldlK (fun (acc : Option Nat) l => match l with
    | w0 :: j :: w2 :: op :: _ =>
      if w0 == kLet && w2 == kUse && idOf j == some k then
        match vref op with
        | some y => some y
        | none => acc
      else acc
    | _ => acc) none
  let rec go : Nat → Nat → Bool
    | 0, _ => false
    | n + 1, k =>
      if litJoinB rvs body k then true
      else match src k with
        | none => false
        | some y =>
          match lastVar rvs k with
          | some (_, kd, fk, tk) =>
            if kd == 1 && tk == kI8p && fk % 2 == 0 && fk / 2 ^ 9 % 2 == 0 && !litCapturedB body k &&
                (rawAliasB rvs body k y || litJoinB rvs body y) then go n y
            else false
          | none => false
  match vref w with
  | some k => go body.length k
  | none => false

/-- (AGORA-980, AGORA-1187: the translator's `lit_only`) Does the body hand
    back only static text: a `ret` or `retnx` at least, each of a literal
    (`c`) or of a join of literals (`staticJoinRefB`)? -/
def litOnlyB (rvs : VTab) (body : List (List W)) : Bool :=
  let rets := body.filterK fun l => match l with
    | w0 :: _ => w0 == kRet || w0 == kRetnx
    | [] => false
  !rets.isEmpty && rets.allK fun l => match l with
    | _ :: w1 :: _ => w1 == kC || staticJoinRefB rvs body w1
    | _ => false

/-- Is a line a `let`? -/
def isLet (l : List W) : Bool :=
  match l with
  | w :: _ => w == kLet
  | [] => false

/-- The body's `let` lines, in order (AGORA-1400): the passes over the
    bindings (`viewVarStep`, `lentHolds`) read no other line, and each pass
    of a fixpoint read them all again. -/
def letLines (body : List (List W)) : List (List W) := body.filterK isLet

/-- A fold whose step passes over every line but a `let` folds the
    `letLines` alone to the same answer. -/
theorem foldl_letLines {α : Type} (f : α → List W → α) (hf : ∀ a l, isLet l = false → f a l = a)
    (body : List (List W)) (a : α) : (letLines body).foldl f a = body.foldl f a := by
  simp only [letLines, List.filterK_eq]
  induction body generalizing a with
  | nil => rfl
  | cons l ls ih =>
    cases h : isLet l
    · rw [List.filter_cons_of_neg (by simp [h]), List.foldl_cons, hf a l h, ih]
    · rw [List.filter_cons_of_pos h, List.foldl_cons, List.foldl_cons, ih]

/-- One pass of `__view_vars`: raw text that holds a view, not its own text.
    A `let j call string_data …` or `let j call vec_at__str …` adds `j`; so
    does a `let j use vK` of such a `k`, and (AGORA-1243) a `let j use c`
    of a literal into an immutable binding (`litViewB`): the literal's
    static text. (The translator adds `j` too for a
    call whose summary says its result is lent, `__borrowed`; the subset
    has no other such call, `letCallOk`, but `string_data`'s and
    `vec_at__str`'s, and (AGORA-1270) one whose summary says it hands back
    static text, `stat`: `staticViewB` of the callee's summary.) -/
def vvStep (rvs : VTab) (body : List (List W)) (stat : W → Bool) (scAt : W → Nat → Bool)
    (acc : List Nat) (l : List W) : List Nat :=
  match l with
    -- (AGORA-1187) the join of raw text whose arms are literals (`litJoinB`)
    | w0 :: j :: w2 :: [] =>
      if w0 == kLet && w2 == kNone then
        match idOf j with
        | some jj => if !acc.containsK jj && (litJoinB rvs body jj || viewJoinB rvs body acc jj) then jj :: acc else acc
        | none => acc
      else acc
    | w0 :: j :: w2 :: op :: _ =>
      if w0 != kLet then acc
      else if w2 == kNone then
        match idOf j with
        | some jj => if !acc.containsK jj && (litJoinB rvs body jj || viewJoinB rvs body acc jj) then jj :: acc else acc
        | none => acc
      else if w2 == kCall then
        match idOf j with
        | some jj =>
          let fb := wordOf op
          if !acc.containsK jj && (fb == stringDataB || fb == vecAtStrB || stat op) then jj :: acc else acc
        | none => acc
      else if w2 == kUse then
        match idOf j, varOf op with
        | some jj, some q => if !acc.containsK jj && (acc.containsK q || rawAliasB rvs body jj q) then jj :: acc else acc
        | some jj, none => if op == kC && !acc.containsK jj && litViewB rvs body jj scAt then jj :: acc else acc
        | _, _ => acc
      else acc
    | _ => acc

/-- A line `vvStep` passes over: every line but a `let`. -/
theorem vvStep_skip (rvs : VTab) (body : List (List W)) (stat : W → Bool) (scAt : W → Nat → Bool)
    (acc : List Nat) (l : List W) (h : isLet l = false) : vvStep rvs body stat scAt acc l = acc := by
  rcases l with _ | ⟨w0, _ | ⟨j, _ | ⟨w2, _ | ⟨op, rest⟩⟩⟩⟩ <;> try rfl
  all_goals simp only [isLet] at h
  all_goals simp only [vvStep, h, bne, Bool.not_false, Bool.false_and]

/-- One pass of `__view_vars` over the body's `let` lines (`lets`, AGORA-1400:
    `letLines` of the body, the only ones a pass reads; `viewVarStep_lines`). -/
def viewVarStep (rvs : VTab) (body lets : List (List W)) (stat : W → Bool)
    (out : List Nat) (scAt : W → Nat → Bool := fun _ _ => false) : List Nat :=
  lets.foldlK (vvStep rvs body stat scAt) out

/-- …which is the translator's pass over all the body's lines. -/
theorem viewVarStep_lines (rvs : VTab) (body : List (List W)) (stat : W → Bool) (out : List Nat)
    (scAt : W → Nat → Bool) :
    viewVarStep rvs body (letLines body) stat out scAt = body.foldl (vvStep rvs body stat scAt) out := by
  rw [viewVarStep, List.foldlK_eq]; exact foldl_letLines _ (vvStep_skip rvs body stat scAt) body out

/-- `__view_vars`: passes over the `let` lines `lets` until one adds nothing. -/
def viewVarsL (rvs : VTab) (body lets : List (List W)) (stat : W → Bool) :
    Nat → List Nat → (W → Nat → Bool) → List Nat
  | 0, out, _ => out
  | n + 1, out, scAt =>
    let o' := viewVarStep rvs body lets stat out scAt
    if o'.length == out.length then out else viewVarsL rvs body lets stat n o' scAt

/-- `__view_vars`: the body's `let` lines read once (`letLines`), then the
    passes. -/
def viewVars (rvs : VTab) (body : List (List W)) (stat : W → Bool) (n : Nat) (out : List Nat)
    (scAt : W → Nat → Bool := fun _ _ => false) : List Nat :=
  viewVarsL rvs body (letLines body) stat n out scAt

/-- (the translator's `__lends_whole`, AGORA-1105) Does a function with
    summary `sm` hand back, on every call, a parameter or a part of one as
    a value of its own owning type (`ret_alias` with `retlend` and `lkind`,
    no `retdyn`, not `__borrowed`; AGORA-1664: or `ret_borrow=1` for
    `ret_alias`)? Its result is a borrow in A2 (`fnElab`). -/
def lendsWholeB (sm : Summary) : Bool :=
  ((sm.val kRetAlias).isSome || sm.val kRetBorrow == some [49]) && !borrowedB sm && sm.val kRetdyn != some [49] &&
    ((sm.val kRetlend).isSome || sm.val kRetBorrow == some [49]) && !((sm.val kLkind).getD []).isEmpty

/-- (AGORA-2267, the translator's `__lends_dyn`) Is variable `x`, the result of
    a call of a function with summary `sm`, raw text that is out of an argument
    on some calls (`retdyn`, with `lkind`), whoever owns it on the others? It
    views what `lkind` names, as where the function lends on every call
    (`lendsWholeB`): text takes nothing over. (A `String`, a `Vec`, … takes the
    argument over on the calls that lend, where nurlc does not release it.) -/
def lendsDynB (vs : VTab) (x : Nat) (sm : Summary) : Bool :=
  (match lastVar vs x with | some (_, _, _, t) => t == kI8p | none => false) && sm.val kRetdyn == some [49] && !borrowedB sm && !((sm.val kLkind).getD []).isEmpty

/-- The lines of the body that may add a variable to `__views_of`'s set,
    in order, each as the variable it adds and the variables its words name
    by their roots (from the fourth word on): a `let j call f …` whose `f`
    hands back a view of what it is handed (`viewCallB`), or a `let j use …`
    of a temporary `j` that is raw text holding a view (`views`,
    `__view_vars`), or of a cursor: a named `j` without the owning flag
    over a variable that is not a temporary nor a lent binding (`lh`,
    whose `use`s are `lentEdges`'), which borrows it (AGORA-1129).
    (The translator adds a call whose summary says it lends its result
    too, `__borrowed`; the subset has no other but `lent`'s, `letCallOk`. A result lent
    whole is `lentEdges`'.) Read once per function: every `drop` of it runs
    the passes below over these lines only. -/
def viewEdges (body : List (List W)) (vs : VTab) (views : List Nat)
    (lh : List Nat) (lent : W → Bool := fun _ => false) (plain : W → Bool := intTy) : List (Nat × List Nat × Bool) :=
  let roots (ws : List W) : List Nat := ws.filterMap fun w => rootId (wordOf w)
  body.filterMap fun l => match l with
    | kLet :: j :: kCall :: f :: more =>
      match idOf j with
      -- (AGORA-1187: or a callee whose borrowed result the subset takes,
      -- `lent`: `vcopyCalleeB`, a view of the arguments it is handed, as the
      -- translator's `__views_of` adds a borrowed callee's)
      | some jj => if viewCallB.anyK (prefixN · (wordOf f)) || lent f then some (jj, roots (f :: more), false) else none
      | none => none
    | kLet :: j :: kUse :: more =>
      match idOf j with
      | some jj =>
        -- (`views` first: it is short, mostly empty)
        if views.containsK jj && (lastVar vs jj).mapK (·.2.1) == some 2 then some (jj, roots more, false)
        else
          let cursor := (lastVar vs jj).mapK (·.2.1) == some 1 &&
            ((lastVar vs jj).mapK (·.2.2.1) |>.getD 0) / 4096 % 2 == 0 &&
            (match more.head?.bind vref with
              | some y => (lastVar vs y).mapK (·.2.1) != some 2 && !lh.containsK y
              -- (or a name for a field, AGORA-2252, whoever holds the struct; a
              -- copy of numbers views nothing, `plainB`)
              | none => (more.head?.mapK fun w => (wordOf w).containsK 47).getD false &&
                  !plain (((lastVar vs jj).mapK (·.2.2.2)).getD kEmpty))
          if cursor then some (jj, roots more, false)
          -- (AGORA-1101: any other copy is an edge through a member other
          -- than the root, below; a number copied holds no view)
          else if intTy (((lastVar vs jj).mapK (·.2.2.2)).getD kEmpty) then none
          else some (jj, roots more, true)
      | none => none
    -- (AGORA-1187: a join of views given a value, `assign vJ use …` of a
    -- view `J`: a copy, a view of what the value views, through a variable
    -- other than the root, as the translator's `__views_of` reads it)
    | kAssign :: jw :: kUse :: more =>
      match vref jw with
      | some jj => if views.containsK jj then some (jj, roots more, true) else none
      | none => none
    -- (AGORA-1187: an enum's or an option's payload, lent where its arm
    -- matched, unless a number, which is copied out: a view of the matched
    -- variable, as the translator's `__views_of` reads it)
    | kLet :: j :: kPayload :: w :: _ =>
      match idOf j with
      | some jj => if intTy (((lastVar vs jj).mapK (·.2.2.2)).getD kEmpty) then none else some (jj, roots [w], false)
      | none => none
    -- (AGORA-1101: a literal holding a view of the root, or of a value
    -- holding one: a struct with a raw-text field; CodeRabbit on #2572)
    | kLet :: j :: kAgg :: more =>
      match idOf j with
      | some jj => if intTy (((lastVar vs jj).mapK (·.2.2.2)).getD kEmpty) then none else some (jj, roots more, true)
      | none => none
    | _ => none

/-- (the translator's `__slice_lent_at`, AGORA-1193) The arguments, of `n`,
    that a call binding `jj` to a `Slice` of numbers borrows, as `lentSig`
    reads the callee's summary `sm`: each `lkind` names (with `retlend` or
    `ret_alias`), and each `retptr` names. None where `jj` is no such
    `Slice`. -/
def sliceLent (vs : VTab) (jj : Nat) (sm : Summary) (n : Nat) : List Nat :=
  let cs := wordOf (((lastVar vs jj).mapK (·.2.2.2)).getD kEmpty)
  if !(prefixN sliceTyB cs && intTyB (cs.drop 8)) then [] else
  let viaLk := (sm.val kRetlend).isSome || (sm.val kRetAlias).isSome
  let lk := (sm.val kLkind).getD []
  (List.range n).filterK fun i => numIn (sm.val kRetptr) i || (viaLk && lk.getD i 48 != 48)

/-- One line of a pass of `lentHolds` (below). -/
def lhStep (tops : List (List W)) (vs : VTab) (acc : List Nat) (l : List W) : List Nat :=
  match l with
  | w0 :: j :: h2 :: op :: _ =>
    if w0 != kLet then acc else
    match idOf j with
    | some jj =>
      if acc.containsK jj then acc
      else if h2 == kCall && (lendsWholeB (sumOf tops op) || lendsDynB vs jj (sumOf tops op) ||
          !(sliceLent vs jj (sumOf tops op) (l.drop 5).length).isEmpty) then acc ++ [jj]
      else if h2 == kUse && (match vref op with | some y => acc.containsK y | none => false) then acc ++ [jj]
      else acc
    | none => acc
  | _ => acc

/-- A line `lhStep` passes over: every line but a `let`. -/
theorem lhStep_skip (tops : List (List W)) (vs : VTab) (acc : List Nat) (l : List W)
    (h : isLet l = false) : lhStep tops vs acc l = acc := by
  rcases l with _ | ⟨w0, _ | ⟨j, _ | ⟨w2, _ | ⟨op, rest⟩⟩⟩⟩ <;> try rfl
  simp only [isLet] at h
  simp only [lhStep, h, bne, Bool.not_false]

/-- (the translator's `__lent_holds`, AGORA-1129) The variables holding the
    result of a call that lends an argument whole (`lendsWholeB`), or a
    `Slice` that borrows one (`sliceLent`, AGORA-1193), and every one a
    `let … use` binds it to, in the lines `ls`: each a borrow of the
    arguments. Passes until one adds nothing (`n` of them). -/
def lentHoldsL (tops : List (List W)) (vs : VTab) (ls : List (List W)) :
    Nat → List Nat → List Nat
  | 0, out => out
  | n + 1, out =>
    let o' := ls.foldlK (lhStep tops vs) out
    if o'.length == out.length then out else lentHoldsL tops vs ls n o'

/-- …over the body's `let` lines alone (`letLines`, AGORA-1400), which is
    the translator's answer over all of them (`lentHolds_lines`). -/
def lentHolds (tops : List (List W)) (vs : VTab) (body : List (List W)) (n : Nat) (out : List Nat) :
    List Nat :=
  lentHoldsL tops vs (letLines body) n out

theorem lentHolds_lines (tops : List (List W)) (vs : VTab) (body : List (List W)) (n : Nat)
    (out : List Nat) : lentHolds tops vs body n out = lentHoldsL tops vs body n out := by
  unfold lentHolds
  induction n generalizing out with
  | zero => rfl
  | succ n ih =>
    simp only [lentHoldsL, List.foldlK_eq, foldl_letLines _ (lhStep_skip tops vs), ih]

/-- (AGORA-1129) The lines that make a lent result, as `viewEdges`' lines:
    a `let j call f n a₀ …` whose `f` lends an argument whole
    (`lendsWholeB`), naming the arguments its `lkind` says it lends, and a
    `let j use …` binding a lent result on (`lh`, from `lentHolds`). A drop
    of what the result lends ends them too. (Not a drop of a lent binding
    itself, which releases nothing: the translator's `__views_of` leaves
    them out then.) -/
def lentEdges (tops : List (List W)) (vs : VTab) (lh : List Nat)
    (body : List (List W)) : List (Nat × List Nat × Bool) :=
  let roots (ws : List W) : List Nat := ws.filterMap fun w => rootId (wordOf w)
  body.filterMap fun l => match l with
    | kLet :: j :: kCall :: f :: _ :: args =>
      match idOf j with
      | some jj =>
        let sm := sumOf tops f
        let lk := (sm.val kLkind).getD []
        -- the arguments lent whole (`lkind`), and (AGORA-1193) those a
        -- `Slice` handed back borrows as the signature reads them
        -- (`sliceLent`: `retptr` too): every lender, both ways at once
        let wh := if lendsWholeB sm || lendsDynB vs jj sm then (List.range args.length).filterK (fun i => lk.getD i 48 != 48) else []
        let ix := wh ++ sliceLent vs jj sm args.length
        if ix.isEmpty then none
        else some (jj, roots (((List.range args.length).zip args).filterMap fun (i, a) => if ix.containsK i then some a else none), false)
      | none => none
    | kLet :: j :: kUse :: more =>
      match idOf j with
      | some jj => if lh.containsK jj then some (jj, roots more, false) else none
      | none => none
    | _ => none

/-- One pass of `__views_of` over the lines: one not yet in the set that
    names a variable of it adds its own; an edge that asks for it (a
    literal, a copy: AGORA-1101) only through a variable other than the
    root `k` - a `use` of `k` itself is a move, not a view. -/
def viewsStep (k : Nat) (es : List (Nat × List Nat × Bool)) (out : List Nat) : List Nat :=
  es.foldlK (fun acc e => if !acc.containsK e.1 && e.2.1.anyK (fun v => acc.containsK v && (!e.2.2 || v != k))
    then e.1 :: acc else acc) out

/-- `out` and every variable that may view one of it (`__views_of`): passes
    until one adds nothing (each adds one at least, of the lines' variables,
    so `es.length + 1` passes suffice). -/
def viewsOf (k : Nat) (es : List (Nat × List Nat × Bool)) : Nat → List Nat → List Nat
  | 0, out => out
  | n + 1, out =>
    let o' := viewsStep k es out
    if o'.length == out.length then out else viewsOf k es n o'

/-- The elements a `foreach` lends (`foreach x v`: `x`), in the whole body.
    The translator changes such an element in place without a borrow of it
    (`__edit_through`); the subset refuses that change instead (`intrS`). -/
def eachIds (body : List (List W)) : List Nat :=
  body.filterMap fun l => match l with
    | kForeach :: x :: _ => idOf x
    | _ => none

/-- What every statement of the function reads: its parameter count, its
    `v` lines (id, kind, flags, type), the program's functions, its
    summary, the body, its raw text that holds a view (`viewVars`), the elements
    its `foreach`es lend (`eachIds`) and the lines that may add a view
    (`viewEdges`); the program's closure types (`cl`), the result slot
    (`rslot`), a closure's code's numbering of its variables (`vmap`,
    step 6), and the IR's top-level lines (the callees' summaries). -/
structure Ctx where
  np : Nat
  /-- The function's variables last to first (`CoreFn.rvars`), as
      `lastVar` reads them. -/
  rvars : VTab
  prog : List CoreFn
  sum : Summary
  body : List (List W)
  views : List Nat
  elems : List Nat
  edges : List (Nat × List Nat × Bool)
  cl : CloTab
  rslot : Nat
  vmap : Option (List (Nat × Nat))
  tops : List (List W)
  /-- (step 10) The closure values the function's spawns take, each with
      the spawned code's name (`sendv`, `sendc`). -/
  sv : List (Nat × W)
  /-- (AGORA-1054) The closure values that hold a run-once closure
      (`takev`, `takeValsOf`). -/
  tv : List Nat := []
  /-- (AGORA-1054) A closure code's lending captures (`CloTab.lc`): each a
      view of its literal's parameter, a `.slice`. -/
  lv : List Nat := []
  /-- (AGORA-1116) The function's result is not its own (`resOwn` false:
      a number, or a lend of its parameters): a value lent by a call may be
      handed back (`lentTakenOk`). -/
  resLent : Bool := false
  /-- (AGORA-1129) The function's bindings of a lent result (`lentHolds`),
      and the lines making one (`lentEdges`). -/
  lh : List Nat := []
  ledges : List (Nat × List Nat × Bool) := []
  /-- (AGORA-1187) The data enum matches open around the statement, the
      innermost first: each the matched variable's id and its chain, `v0`
      (the variable's own) then `v1 … v(n-2)` (`TlSt.mch`), and the variant
      whose arm is being walked (none in the default arm). -/
  mch : List (Nat × List Nat × Option Nat) := []
  /-- (AGORA-1190) The temporaries a call's fresh value only passes
      through (`mvOf`), as A2 numbers: nurlc's codegen makes the value in
      its binding's slot, so the term binds it there too (`newS`). -/
  mv : List Nat := []
  /-- (AGORA-980, AGORA-1187) The function hands back only static text
      (`litOnlyB`): its result is a view lending nothing, and a literal it
      hands back is a static block's (`Rhs.slit`). -/
  resSlit : Bool := false
  /-- (AGORA-1187) The function's slice literals of numbers and their
      bindings, each an owner of its buffer (`sliceLits`). -/
  slo : List Nat := []
  /-- (AGORA-1187) The function's slice parameters of numbers it only reads
      (`sliceParamOkB`): views. -/
  slp : List Nat := []
  /-- (AGORA-1319) A closure's code whose result is an option of a number:
      its `ret c` (nurlc's zeroed value) is `none`. -/
  resOpt : Bool := false
  /-- (AGORA-1644) The function is a closure's code. -/
  clo : Bool := false
  /-- (AGORA-1674) The copies of its own the body makes of the numbers it takes
      `inout`: each parameter with the A2 variable that stands for it. -/
  nio : List (Nat × Nat) := []
  /-- (AGORA-1286) The function answers through an owner cell (`dynCellB`), its
      parameter `np`; the result slot and the locals are one further on. -/
  dc : Bool := false
  /-- (AGORA-2038) The variables that hold the environment of a closure the
      function only calls, each with its literal's words (`directVals`). -/
  dv : List (Nat × List W) := []
  /-- (AGORA-2030) The body declares a join of raw text (`textJoinB`), whose
      arms may make temporaries that outlive them (`armTempAt`). -/
  tj : Bool := false
  /-- (AGORA-2151) The function's parameters in `CloTab.nsp`. -/
  nw : List Nat := []
  /-- (AGORA-2201) The names that hold a borrow on some paths and a value of
      their own on others (`ownNames`): each with the A2 variable of the owner
      beside it, which the name is a borrow of there. -/
  ow : List (Nat × Nat) := []
  /-- (AGORA-2244) The parameters that the function's result is lent from
      inside of (`.inner`, `elemLends`). -/
  inl : List Nat := []

/-- Variable `k`'s type, or `d` where it has no `v` line (`__vtyd`). -/
def tyD (vs : VTab) (k : Nat) (d : W) : W :=
  match lastVar vs k with
  | some (_, _, _, t) => t
  | none => d

/-- The value of `k` in a list of pairs (its first). -/
def lookupN (m : List (Nat × Nat)) (k : Nat) : Option Nat :=
  match m with
  | [] => none
  | p :: ps => if p.1 == k then some p.2 else lookupN ps k

/-- A2's numbering (`__var`): the parameters, then the result slot (`np`),
    then the rest; in a closure's code, its own (`vmap`). (`fnElab` checks
    that a closure's code names no variable it does not declare, where the
    translator stops: so the 0 is never taken.) -/
def Ctx.var (c : Ctx) (k : Nat) : Nat :=
  match c.vmap with
  | none => if k < c.np then (match c.nio with
      | [] => k
      | m => (lookupN m k).getD k) else if c.dc then k + 2 else k + 1
  | some m => (lookupN m k).getD 0

/-- Bit `k` of a flag word. -/
def bitB (n k : Nat) : Bool := n / 2 ^ k % 2 == 1

/-- Variable `k`'s kind (`__vkind`; none without a `v` line). -/
def Ctx.kind (c : Ctx) (k : Nat) : Option Nat := (lastVar c.rvars k).mapK (·.2.1)

/-- (AGORA-1190) The temporaries a call's fresh value only passes through,
    as A2 numbers: `let t call …`, then `let x use vt`, then `drop t`, with
    `t` a temporary (kind 2). nurlc's codegen makes such a call's value in
    `x`'s slot and never gives `t` one; the term binds the value at `x`
    (`newS`), so its variables are the program's. -/
def mvOf (c : Ctx) : List (List W) → List Nat
  | [] => []
  | l1 :: tl =>
    let r := mvOf c tl
    match l1, tl with
    | kLet :: t :: kCall :: _, [kLet, _, kUse, w] :: [kDrop, h] :: _ =>
      match idOf t, vref w, idOf h with
      | some a, some b, some d =>
        if a == b && a == d && c.kind a == some 2 then c.var a :: r else r
      | _, _, _ => r
    | _, _ => r

/-- A fresh value `r` bound at `x` around `rest` (`.letv x r rest`), or,
    `x` a temporary the value only passes through (`mvOf`) and `rest` its
    move into a binding `y`, bound at `y` (`.letv y r s`). -/
def letvS (c : Ctx) (x : Nat) (r : Rhs) (rest : Stmt) : Stmt :=
  match rest with
  | .letv y (.var z) s => if z == x && c.mv.containsK x then .letv y r s else .letv x r rest
  | _ => .letv x r rest

/-- A fresh `Vec` bound at `x` around `rest` (`.letv x (.new el) rest`), or
    folded into its immediate move binding `y` via `letvS`. -/
def newS (c : Ctx) (x : Nat) (el : Ty) (rest : Stmt) : Stmt :=
  letvS c x (.new el) rest

/-- (AGORA-1187) `vec_with_cap` of numbers (`B.vec_with_cap_refines`): the
    size check's panic, or a fresh `Vec` bound as `newS` binds one (at `x`,
    or folded into its immediate move binding `y`), grown at once through a
    borrow of it (`vec_reserve`'s regrow: a push of the number `cc` holds
    and a cut back to the length `k` read): a borrow of a binding `.new`
    just made, so fresh (`edit false`). -/
def withCapS (c : Ctx) (x b k cc : Nat) (el : Ty) (rest : Stmt) : Stmt :=
  let (y, s) : Nat × Stmt := match rest with
    | .letv y (.var z) s => if z == x && c.mv.containsK x then (y, s) else (x, rest)
    | _ => (x, rest)
  .ite .any (.letv y (.new el) (seqS (.letv b (.borrow y) (.letv k (.expr (.len b))
    (.seq (.edit false b (.push cc)) (.edit false b (.trunc (.var k)))))) s)) .panic

/-- Variable `k`'s flags (`__vflags`): its `v` line's, with `sink` (4) for
    a parameter the walk inferred taken over and not `inout` (2). -/
def flagsCore (np : Nat) (sum : Summary) (rvars : VTab) (k : Nat) : Nat :=
  let base := match lastVar rvars k with
    | some (_, _, fl, _) => fl
    | none => 0
  if k < np && sinkP sum k && !bitB base 1 && !bitB base 2 then base + 4 else base

def Ctx.flags (c : Ctx) (k : Nat) : Nat := flagsCore c.np c.sum c.rvars k

/-- (AGORA-1187) A type of numbers only: `.int`, or pairs of them (a struct
    of numbers, its fields nested to the right). -/
def numTree : Ty → Bool
  | .int => true
  | .prod a b => numTree a && numTree b
  | _ => false

/-- (AGORA-1343) An element a slice of numbers may have (`__num_el`): a
    number type, or an enum whose variants carry only numbers
    (`scalarEnumB`) that A2 takes for a number, its tag (`tyOf`: no
    destructor). -/
def numElB (cl : CloTab) (cs : List Nat) : Bool :=
  intTyB cs || match cs with
    | 37 :: _ => scalarEnumB cl.tyls (encB cs) && tyOf cl (encB cs) == some .int
    | _ => false

/-- (AGORA-1187) The element type of a slice literal's type `{ T*, i64 }`
    (`__lit_slice_el`): a number (AGORA-1343: or an enum of numbers,
    `numElB`), or a struct of numbers only; none for any other. -/
def sliceElTy (cl : CloTab) (t : W) : Option Ty :=
  match wordOf t with
  | 123 :: 32 :: r =>
    let sfx : List Nat := [42, 44, 32, 105, 54, 52, 32, 125]
    if !(r.length ≥ sfx.length && r.drop (r.length - sfx.length) == sfx) then none else
    let el := r.take (r.length - sfx.length)
    if numElB cl el then some .int
    else match el with
      | 37 :: _ =>
        if (fieldsOf cl.tyls (encB el)).isNone then none
        else match tyOf cl (encB el) with
          | some u => if numTree u then some u else none
          | none => none
      | _ => none
  | _ => none

/-- Variable `k`'s type as A2's (`__lean_ty` of its `v` line's; none
    without one). -/
def Ctx.ty (c : Ctx) (k : Nat) : Option Ty :=
  if c.slo.containsK k then (sliceElTy c.cl (tyD c.rvars k kEmpty)).mapK .vec else
  if c.slp.containsK k then some (.slice .int) else
  match lastVar c.rvars k with
  | some (_, _, _, t) => tyOf c.cl t
  | none => none

/-- Variable `k`'s A2 type where it is read (`__vlean`): raw text that
    holds a view (`views`) is a slice. -/
def vlOf (cl : CloTab) (vs : VTab) (views : List Nat) (sv : List Nat) (k : Nat)
    (tv : List Nat := []) : Option Ty :=
  match lastVar vs k with
  | some (_, _, _, t) =>
    if t == kI8p && views.containsK k then some (.slice .int)
    -- (AGORA-1054) a run-once closure's value: its own interface
    -- (`__vlean`, `__clo_index_take`)
    else if tv.containsK k && cloShaped (wordOf t) then
      -- (AGORA-1368: run-once and spawned: the one interface that says
      -- both, at class `send` — `send:take:`, `__clo_index_stake`)
      if sv.containsK k then
        (indexOfB cl.tys (stakeB ++ wordOf t)).mapK fun j => .fn [cl.base + j] .send
      else
        (indexOfB cl.tys (takeB ++ wordOf t)).mapK fun j => .fn [cl.base + j] .any
    -- (step 10) a closure value a spawn takes: of class `send`, its own
    -- interface (`__vlean`, `__clo_index_send`)
    else if cl.thr && sv.containsK k && cloShaped (wordOf t) then
      (indexOfB cl.tys (sendB ++ wordOf t)).mapK fun j => .fn [cl.base + j] .send
    else tyOf cl t
  | none => none

def Ctx.vl (c : Ctx) (k : Nat) : Option Ty :=
  if c.slo.containsK k then (sliceElTy c.cl (tyD c.rvars k kEmpty)).mapK .vec else
  if c.slp.containsK k then some (.slice .int) else
  if c.lv.containsK k then some (.slice .int) else vlOf c.cl c.rvars c.views (c.sv.mapK (·.1)) k c.tv

/-- Is variable `k` a number (`__int_ty` of its type, `i64` without a `v`
    line)? -/
def Ctx.int (c : Ctx) (k : Nat) : Bool := intTy (tyD c.rvars k kI64)

/-- Is variable `k` declared, of a type of the subset, and no number by its
    IR type (a buffer, a `Vec` of views, a slice, a closure; step 7: a
    struct or an option)? The translator moves it where it is used
    (`__is_int` reads the IR type: a struct of one number field, A2's
    `.int`, moves too). -/
def Ctx.obj (c : Ctx) (k : Nat) : Bool := (c.ty k).isSome && !c.int k

/-- AGORA-1076: is operand `o` a fresh raw string the function owns
    (`__fresh_text`): a temporary (kind 2) of raw text that a call made
    (`let <t> call …`, no `use` copy of a binding) and that the translation
    holds as a buffer of its own, not a view? A callee that keeps it leaves it
    released by nothing: nurlc refuses the program, and so does the
    translation. -/
def freshTextB (c : Ctx) (o : W) : Bool :=
  match vref o with
  | some id => (lastVar c.rvars id).mapK (·.2.1) == some 2 && tyD c.rvars id kEmpty == kI8p &&
      c.vl id == some (.vec .int) &&
      c.body.anyK fun l => match l with
        | k0 :: x :: k2 :: _ => k0 == kLet && k2 == kCall && idOf x == some id
        | _ => false
  | none => false

/-- AGORA-1101: is operand `o` a variable bound from a string literal (`let
    x use c`, `__lit_text`): static text, of which a view stays good? -/
def litTextB (c : Ctx) (o : W) : Bool :=
  match vref o with
  | some id => c.body.anyK fun l => match l with
      | [k0, x, k2, k3] => k0 == kLet && k2 == kUse && k3 == kC && idOf x == some id
      | _ => false
  | none => false

/-- AGORA-1120: `c<n>`, the literal number an element read's index
    argument is (IR version 3), read as `c`: any number (`__is_cnum`). The
    word's first byte is its lowest one (`wordOf`), so most words are told
    apart without being read. -/
def cnumB (w : W) : Bool :=
  w % 256 == 99 &&
    match wordOf w with
    | 99 :: d :: ds => (digitsN (d :: ds) 0).isSome
    | _ => false

example : cnumB (enc "c0") = true ∧ cnumB (enc "c17") = true ∧ cnumB kC = false ∧
    cnumB (enc "call") = false ∧ cnumB (enc "v3") = false := by decide +kernel

/-- (AGORA-1644) Numbers alone, at any depth, and no choice. -/
def numsFlatB : Ty → Bool
  | .int => true
  | .prod a b => numsFlatB a && numsFlatB b
  | _ => false

/-- (AGORA-1644, the translator's `__nums_views`) Numbers and views of
    numbers alone, at any depth, and no choice: a reader over bytes. -/
def numsViewsB : Ty → Bool
  | .int => true
  | .slice .int => true
  | .prod a b => numsViewsB a && numsViewsB b
  | _ => false

example : numsViewsB (.prod (.slice .int) (.prod .int .int)) = true ∧
    numsViewsB (.prod (.vec .int) .int) = false ∧ numsViewsB (.slice (.slice .int)) = false := by decide

/-- (AGORA-1644, the translator's `__nums_prod`) A struct of numbers alone. -/
def numsProdB : Ty → Bool
  | .prod a b => numsFlatB a && numsFlatB b
  | _ => false

/-- (AGORA-1187, the translator's `__nums_only`) A type of numbers alone:
    a number, and pairs and sums of such. -/
def numsOnlyB : Ty → Bool
  | .int => true
  | .prod a b => numsOnlyB a && numsOnlyB b
  | .sum a b => numsOnlyB a && numsOnlyB b
  | _ => false

/-- (AGORA-1187) A variable as an operand (`__operand`): a number itself;
    where nurlc computes with a view or a buffer (a slice's bounds check,
    `slice_byte`'s `scalar 1 vS`), its length, read live; a value of numbers
    alone (`numsOnlyB`), any number; none for any other value. -/
def varOperand (c : Ctx) (k : Nat) : Option Expr :=
  if c.int k then some (.var (c.var k))
  else match c.vl k with
    | some .int => some (.var (c.var k))
    | some (.slice _) => some (.slen (c.var k))
    | some (.vec _) => some (.len (c.var k))
    -- (AGORA-1187) a value of numbers alone that nurlc computes with: it
    -- holds no memory, its numbers any numbers (the translator's
    -- `__nums_only`)
    -- (AGORA-1319) a closure of class `lent` an argument's `eval scalar`
    -- names (no operation): no memory read, any number
    | some (.fn [_] .lent) => some .any
    | some t => if numsOnlyB t then some .any else none
    | none => none

/-- An operand (`__operand`): an untracked number (`c`, or `c<n>`) is any
    number. -/
def operandE (c : Ctx) (w : W) : Option Expr :=
  if w == kC || cnumB w then some .any
  else (vref w).bind fun k => varOperand c k



/-! #### Fields (step 7) -/

/-- A place `v<k>/<f>` (`__field_temp`): the variable and the field's name,
    as bytes, cut at the first `/`. A nested path (a second `/`) is none, as
    the translator refuses it; so is a root that is not `v` and digits
    (stricter: the translator reads `int()` of what follows its first
    character). -/
def fieldRef (w : W) : Option (Nat × List Nat) :=
  let cs := wordOf w
  let b := cs.takeWhile (· != 47)
  let fb := cs.drop (b.length + 1)
  if b.length == cs.length || fb.containsK 47 then none
  else match b with
    | 118 :: ds@(_ :: _) => match digitsN ds 0 with
      | some k => if k ≤ idMax then some (k, fb) else none
      | none => none
    | _ => none

/-- A place's root, the field's index, the number of its struct's fields,
    the struct's A2 type and the field's IR type. The
    root's type a struct's of the subset (`structNameB`; stricter: the
    translator reads the fields of any type with a `ty` line, a `Vec`'s
    handle included), the field one of its names (stricter for a struct of
    one field, which the translator reads without its name). Step 8: of a
    destructor type, its struct (`u` of `.dtor f u`), and a struct of one
    field there is two, the field and its padding (`__field_temp`'s
    `padded`; the translator's name for the padding, `(padding)`, is no
    field's here, stricter). -/
def fieldAt (c : CloTab) (vs : VTab) (w : W) :
    Option (Nat × Nat × Nat × Ty × W) := do
  let (b, fb) ← fieldRef w
  let bt ← (lastVar vs b).mapK (·.2.2.2)
  if !structNameB (wordOf bt) then none
  let fs ← fieldsOf c.tyls bt
  let i ← indexOf (fs.mapK (·.1)) (encB fb)
  let t ← tyOf c bt
  let ft ← nth? fs i
  match t with
  | .dtor _ u => pure (b, i, (if fs.length == 1 then 2 else fs.length), u, ft.2)
  | _ => pure (b, i, fs.length, t, ft.2)

/-- A place of a String (`v0/ctl`, its handle: the IR's `ty %String` line
    has one field) is refused; the same place of a struct of one number
    field is read. -/
example : fieldAt ⟨0, [], strs [["ty", "%String", "1", "0-----", "String", "A", "0", "F", "1", "ctl", "i8*", "V", "0"]], [], false, [], [], [], [], [], [], false, false, false, [], [], [], [], []⟩
      (VTab.of [(0, 0, 0, enc "%String")]) (enc "v0/ctl") = none ∧
    (fieldAt ⟨0, [], strs [["ty", "%S", "1", "0-----", "S", "A", "0", "F", "1", "ctl", "i64", "V", "0"]], [], false, [], [], [], [], [], [], false, false, false, [], [], [], [], []⟩
      (VTab.of [(0, 0, 0, enc "%S")]) (enc "v0/ctl")).isSome = true := by decide +kernel

/-- Field `i` of a struct of `n` fields, of A2 type `t` (its fields nested
    in pairs to the right): its own A2 type (`__flean`: `__lean_ty` of the
    field's type, the same type `_struct_ty` put in the pairs). -/
def fieldTy : Ty → Nat → Nat → Option Ty
  | t, 0, 1 => some t
  | .prod a _, 0, _ + 2 => some a
  | .prod _ b, i + 1, n + 1 => fieldTy b i n
  | _, _, _ => none

/-- `__field_temp`'s `.snd` steps: `q` of them from `cur`, each a fresh
    variable. -/
def sndChain : Nat → Nat → M (List (Nat × Rhs) × Nat)
  | 0, cur => pure ([], cur)
  | q + 1, cur => do
    let x ← M.fresh
    let (pre, y) ← sndChain q x
    pure ((x, .snd cur) :: pre, y)

/-- (AGORA-2256) The path of field `i` of a struct of `n`, through the pairs it
    is: the second of a pair `i` times, then the first of one unless it is the
    last. None for a struct of one field, which is its field. -/
def pathOf : Nat → Nat → List Bool
  | 0, n => if Nat.blt 1 n then [false] else []
  | i + 1, n => true :: pathOf i (n - 1)

/-- The field at path `p` of what the variable `cur` holds, read in one step
    into a fresh variable (`Rhs.field`): a loan of that field and of no other
    (`Kind.fld`). -/
def readPath (p : List Bool) (cur : Nat) : M (List (Nat × Rhs) × Nat) :=
  match p with
  | [] => pure ([], cur)
  | p => do
    let x ← M.fresh
    pure ([(x, .field p cur)], x)

/-- A word's bytes cut at each `/`. -/
def splitSlGo : List Nat → List Nat → List (List Nat)
  | [], acc => [acc.reverseK]
  | b :: r, acc => if b == 47 then acc.reverseK :: splitSlGo r [] else splitSlGo r (b :: acc)

def splitSl (cs : List Nat) : List (List Nat) := splitSlGo cs []

example : splitSl [118, 48, 47, 97, 47, 98] = [[118, 48], [97], [98]] := by decide +kernel

/-- The field `f` of a struct of type `bt`: its path through the struct's
    pairs, and its type. Stricter than the translator: the struct is one of the
    program's of two fields or more, its field read by name, of no destructor
    type. -/
def fieldStep (cl : CloTab) (bt : W) (f : List Nat) : Option (List Bool × W) := do
  if !structNameB (wordOf bt) || cl.dts.anyK (·.1 == bt) then none
  let fs ← fieldsOf cl.tyls bt
  if fs.length < 2 then none
  let i ← indexOf (fs.mapK (·.1)) (encB f)
  let ft ← nth? fs i
  pure (pathOf i fs.length, ft.2)

/-- (AGORA-1187) The path of a nested place's fields, from a struct of type
    `bt` (`__field_temp`'s walk): each through its own struct's pairs, and the
    whole read in one step (AGORA-2256, `readPath`). -/
def fieldWalk (cl : CloTab) : W → List (List Nat) → Option (List Bool)
  | _, [] => some []
  | bt, f :: rest => do
    let (p, t) ← fieldStep cl bt f
    let q ← fieldWalk cl t rest
    pure (p ++ q)

/-- (AGORA-2282) The path of the fields at the front of a place, as far as they
    are a struct's (a slice's length or an element past them is in the last). -/
def fieldPre (cl : CloTab) : W → List (List Nat) → List Bool
  | _, [] => []
  | bt, f :: rest => match fieldStep cl bt f with
    | some (p, t) => p ++ fieldPre cl t rest
    | none => []

/-- (AGORA-1187) A nested place `v<k>/f/g…` read into a temporary
    (`__field_temp`, `fieldWalk`). -/
def fieldPathTemp (c : Ctx) (w : W) : M (List (Nat × Rhs) × Nat) :=
  match splitSl (wordOf w) with
  | (118 :: ds@(_ :: _)) :: fs@(_ :: _ :: _) => do
    let k ← M.lift (digitsN ds 0)
    if idMax < k then M.fail
    let bt ← M.lift ((lastVar c.rvars k).mapK (·.2.2.2))
    let p ← M.lift (fieldWalk c.cl bt fs)
    readPath p (c.var k)
  | _ => M.fail

/-- (AGORA-1187) `{ T*, i64 }` with `T` a number type (AGORA-1343: or an
    enum of numbers, `numElB`): a slice of numbers (`__num_slice_ty`). -/
def numSliceB (cl : CloTab) (cs : List Nat) : Bool :=
  match cs with
  | 123 :: 32 :: r =>
    let sfx : List Nat := [42, 44, 32, 105, 54, 52, 32, 125]
    r.length ≥ sfx.length && r.drop (r.length - sfx.length) == sfx &&
      numElB cl (r.take (r.length - sfx.length))
  | _ => false

/-- (AGORA-1573) `numSliceB` of a type's word, its first byte (the lowest,
    `encB`) looked at before the kernel decodes the rest. -/
def numSliceW (cl : CloTab) (t : W) : Bool :=
  bif Nat.beq (Nat.mod t 256) 123 then numSliceB cl (wordOf t) else false

/-- (AGORA-1573) Is the path `f` past a slice's `/` an element's: `*`, or a
    literal index `#k`, digits to its end (`__slice_elt`)? -/
def eltPathB (f : List Nat) : Bool :=
  match f with
  | [42] => true
  | 35 :: d :: ds => (digitsN (d :: ds) 0).isSome
  | _ => false

/-- (AGORA-1625) Is the last part `f` of a place a number of the slice of
    numbers it lies under: its length or an element (`__slice_num_part`)? -/
def sliceNumPart (f : List Nat) : Bool := f == [108, 101, 110, 103, 116, 104] || eltPathB f

/-- (AGORA-1187) The IR type of a place (`__vty_place`): a variable's, or
    its fields', each looked up by name in its struct's `ty` line. -/
def placeTy (c : Ctx) (w : W) : Option W :=
  match splitSl (wordOf w) with
  | (118 :: ds@(_ :: _)) :: fs => do
    let k ← digitsN ds 0
    if idMax < k then none
    let bt ← (lastVar c.rvars k).mapK (·.2.2.2)
    -- (AGORA-1625: a slice of numbers' length or element is a number)
    fs.foldlM (fun t f => if sliceNumPart f && numSliceW c.cl t then some kI64 else do
      let flds ← fieldsOf c.cl.tyls t
      let i ← indexOf (flds.mapK (·.1)) (encB f)
      (nth? flds i).mapK (·.2)) bt
  | _ => none

/-- (AGORA-1676) A number a field holds, where none is tracked
    (`CloTab.nst`): the field read all the same, then any number. -/
def anyAfter (pre : List (Nat × Rhs)) : M (List (Nat × Rhs) × Nat) := do
  let x ← M.fresh
  pure (pre ++ [(x, .expr .any)], x)

/-- A field read into a temporary through the pairs (`__field_temp`), in one
    step (AGORA-2256, `readPath`): the bindings it needs (each fresh), and the variable holding the field (a
    struct of one field is its field: its variable). (AGORA-1187) A nested
    place: `fieldPathTemp`. -/
def fieldTemp0 (c : Ctx) (w : W) : M (List (Nat × Rhs) × Nat) := do
  if ((wordOf w).filterK (· == 47)).length ≥ 2 then do
    let (pre, x) ← fieldPathTemp c w
    if c.cl.nst && ((placeTy c w).bind (tyOf c.cl)) == some .int then anyAfter pre else pure (pre, x) else
  let (b, i, n, t, _) ← M.lift (fieldAt c.cl c.rvars w)
  if n == 1 then pure ([], c.var b)
  else do
    let (pre, x) ← readPath (pathOf i n) (c.var b)
    if c.cl.nst && fieldTy t i n == some .int then anyAfter pre else pure (pre, x)

/-- (AGORA-1644) A slice's own number of elements, `v<k>/len` or
    `v<k>/f…/len` (nurlc's `Slice` has the fields `data` and `len`): the place
    of the slice, whose type is one; none for any other place. -/
def sliceLenAt (c : Ctx) (w : W) : Option W :=
  match (splitSl (wordOf w)).reverseK with
  | [108, 101, 110] :: f :: fs =>
    let base := match fs with
      | [] => encB f
      | _ => encB (fs.foldlK (fun acc g => g ++ 47 :: acc) f)
    match placeTy c base with
    | some t => if startsB t sliceTyB then some base else none
    | none => none
  | _ => none

/-- (AGORA-1625) A number of a slice of numbers that a struct holds, a buffer
    of the struct's own, `v<k>/f…/length` or `v<k>/f…/*`: the place of the
    slice, and whether it is the length; none for any other place. -/
def sliceFieldNumAt (c : Ctx) (w : W) : Option (W × Bool) :=
  match (splitSl (wordOf w)).reverseK with
  | p :: f :: g :: fs =>
    if !sliceNumPart p then none else
    let base := encB (fs.foldlK (fun acc h => h ++ 47 :: acc) (g ++ 47 :: f))
    match placeTy c base with
    | some t => if numSliceW c.cl t then some (base, !eltPathB p) else none
    | none => none
  | _ => none

/-- A field read into a temporary (`__field_temp`): `fieldTemp0`'s, and
    (AGORA-1644) a slice's own length, A2's of the view, or of the buffer
    where the slice is one the function owns (`Ctx.slo`). -/
def fieldTemp (c : Ctx) (w : W) : M (List (Nat × Rhs) × Nat) :=
  match sliceLenAt c w with
  | none => match sliceFieldNumAt c w with
    | none => fieldTemp0 c w
    | some (base, len) => do
      let (pre, y) ← fieldTemp0 c base
      let x ← M.fresh
      let pre := pre ++ [(x, if len then .expr (.len y) else .at y .any)]
      if c.cl.nst then anyAfter pre else pure (pre, x)
  | some base => do
    let (pre, y, own) ← (match vref base with
      | some k => pure ([], c.var k, c.slo.containsK k)
      | none => do
        let (pre, y) ← fieldTemp0 c base
        pure (pre, y, false))
    let x ← M.fresh
    let pre := pre ++ [(x, .expr (if own then .len y else .slen y))]
    if c.cl.nst then anyAfter pre else pure (pre, x)

/-- Does a word hold a `/` (a place with a field, `__has op "/"`)? A whole
    variable, as most operands are, holds none; its reading (`vref`) is
    needed anyway, so the kernel has it, and scans no such word. -/
def hasSlash (w : W) : Bool := (vref w).isNone && (wordOf w).containsK 47

/-- (AGORA-1573) The number the digits `ds` write: one digit at least, no
    leading zero but in `0` alone, as nurlc prints an id. -/
def canonId (ds : List Nat) : Option Nat :=
  match ds with
  | [] => none
  | [48] => some 0
  | 48 :: _ => none
  | _ => digitsN ds 0

example : canonId [] = none ∧ canonId [48] = some 0 ∧ canonId [48, 48] = none ∧ canonId [49, 50] = some 12 ∧
    canonId [49, 120] = none := by decide

/-- (AGORA-1187, AGORA-1573) The right-hand side that reads the number `w`
    out of a slice of numbers (`__slice_num_rhs`): the length of an owned
    one's buffer (`Ctx.slo`) or of the view a parameter is (`Ctx.slp`), or an
    element, bounds-checked at any index; none for any other word (`v/…`,
    `v00/…`: `canonId`). -/
def sliceNumR (c : Ctx) (w : W) : Option Rhs :=
  if c.slo.isEmpty && c.slp.isEmpty then none else
  let cs := wordOf w
  match cs.dropWhile (· != 47), cs with
  | _ :: f, 118 :: ds => match canonId (ds.takeWhile (· != 47)) with
    | some k =>
      let own := c.slo.containsK k
      if !(own || c.slp.containsK k) then none
      else if f == [108, 101, 110, 103, 116, 104] then some (.expr (if own then .len (c.var k) else .slen (c.var k)))
      else if eltPathB f then some (if own then .at (c.var k) .any else .sat (c.var k) .any)
      else none
    | none => none
  | _, _ => none

/-- (AGORA-1644) A field's value `x`, read into a temporary, as an operand
    (`varOperand`'s rules, the translator's `__operand`): a number itself;
    where nurlc computes with a slice, a text or a buffer that a struct holds
    (the bounds check of `. ( row ) spans k`), its length; of numbers alone,
    any number. -/
def fieldOperand (c : Ctx) (w : W) (x : Nat) : Expr :=
  match placeTy c w with
  | none => .var x
  | some ft =>
    if intTy ft then .var x
    else if ft == kI8p then .slen x
    else match tyOf c.cl ft with
      | some (.slice _) => .slen x
      | some (.vec _) => .len x
      | some t => if t != .int && numsOnlyB t then .any else .var x
      | none => .var x

/-- An operand where a field may be read (`__operand` with `has_pre`): a
    field's value is read into a temporary first (`pre`). -/
def operandP (c : Ctx) (w : W) : M (List (Nat × Rhs) × Expr) :=
  if w == kC || cnumB w then pure ([], .any)
  else if hasSlash w then
    -- (AGORA-1573: a number read out of a slice)
    match sliceNumR c w with
    | some rv => do
      let x ← M.fresh
      pure ([(x, rv)], .var x)
    | none => do
      let (pre, x) ← fieldTemp c w
      pure (pre, fieldOperand c w x)
  else M.lift ((vref w).bind fun k => (varOperand c k).mapK fun e => ([], e))

/-- The operands of a `scalar`, each where a field may be read, in order. -/
def operandsP (c : Ctx) : List W → M (List (Nat × Rhs) × List Expr)
  | [] => pure ([], [])
  | w :: ws => do
    let (p, e) ← operandP c w
    let (ps, es) ← operandsP c ws
    pure (p ++ ps, e :: es)

/-- `.letv` of each binding of `pre` around `st`, the first outermost
    (`__wrap`). -/
def wrapPre (pre : List (Nat × Rhs)) (st : Stmt) : Stmt :=
  pre.foldrK (fun b acc => .letv b.1 b.2 acc) st

/-- (AGORA-1639) A read of a module global set at start (`g:<name>` of an
    `init` line, the lines numbered in order): a temporary of its own,
    `.glob g t`, a new share of what the global holds, bound around the
    statement (`__glob_temp`). None for any other operand. (A word is a
    number, its first byte the lowest: `g:` before `name` is
    `name * 65536 + 0x3a67`.) (AGORA-1752) A global that is a number, a
    `FiberLocal`'s key, owns nothing to share: a number from nowhere. -/
def globRhs (i : Nat) : Ty → Rhs
  | .int => .expr .any
  | t => .glob i t

def globAt (cl : CloTab) (op : W) : Nat → List (List W) → Option Rhs
  | _, [] => none
  | i, l :: ls => match l with
    | [kInit, name, _, ty] => if name * 65536 + 0x3a67 == op then (tyOf cl ty).mapK (globRhs i) else globAt cl op (i + 1) ls
    | _ => globAt cl op i ls

def globTemp (c : Ctx) (op : W) : M Nat := M.lift (globAt c.cl op 0 c.tops) >>= M.temp

/-- An argument the call takes (`__argvar`): an untracked number is a
    temporary of its own, and so is a global's read; else a whole variable. -/
def argvarS (c : Ctx) (op : W) : M Nat :=
  if op == kC then M.litTemp
  else match vref op with
    | some k => pure (c.var k)
    | none => globTemp c op

/-- The pairs around the values `vs` (all but the last, newest first) and
    `acc` (the last): each a fresh variable (`__closure_lit`; a struct
    literal's, `__rhs`, all but its outermost pair). -/
def pairUp : List Nat → Nat → M (List (Nat × Rhs) × Nat)
  | [], acc => pure ([], acc)
  | v :: vs, acc => do
    let tt ← M.fresh
    let (pre, y) ← pairUp vs tt
    pure ((tt, .pair v acc) :: pre, y)

/-! #### Copies nurlc makes into a value of the function's own (AGORA-1009) -/

/-- The word of id `k` as nurlc prints it (`12`), and of the variable `v12`:
    compared with a line's word as numbers, with no word read back into
    bytes (`wordOf`, the kernel's dearest step on these lines). -/
def decGo : Nat → Nat → List Nat → List Nat
  | 0, _, acc => acc
  | f + 1, n, acc => if n < 10 then (48 + n) :: acc else decGo f (n / 10) ((48 + n % 10) :: acc)

/-- `k`'s decimal digits as bytes (structural, so the kernel reduces it:
    `Nat.toDigits` is not). -/
def decB (k : Nat) : List Nat := decGo (k + 1) k []

def idW (k : Nat) : W := encB (decB k)
def varW (k : Nat) : W := encB (118 :: decB k)

/-- Does word `w` start with the bytes `p` (`startsB`), read as numbers: its
    low `p.length` bytes are `p`'s, and it has them (a word is its bytes,
    first lowest, above a 1). -/
def startsW (w : W) (p : List Nat) : Bool :=
  let m := 256 ^ p.length
  m ≤ w && w % m == encB p - m

/-- `v<k>/`, the start of a place under variable `k`. -/
def placeW (k : Nat) : List Nat := 118 :: decB k ++ [47]

example : idW 0 = enc "0" ∧ idW 1047 = enc "1047" ∧ varW 12 = enc "v12" ∧ placeW 3 = bytesOf "v3/" ∧
    startsW (enc "%Vec__i64") vecTyB = true ∧ startsW (enc "%Vec__") vecTyB = true ∧
    startsW (enc "%String") vecTyB = false ∧ startsW (enc "%Vec") vecTyB = false ∧
    startsW (enc "v3/items") (placeW 3) = true ∧ startsW (enc "v31") (placeW 3) = false ∧
    startsW (enc "v31/x") (placeW 3) = false := by decide +kernel

/-- The element read of a slice literal's binding `b`, `v<b>/*`. -/
def eltW (b : Nat) : W := encB (placeW b ++ [42])

/-- The length of a slice `b`, `v<b>/length`. -/
def lenW (b : Nat) : W := encB (placeW b ++ [108, 101, 110, 103, 116, 104])

example : lenW 3 = enc "v3/length" ∧ eltW 3 = enc "v3/*" := by decide +kernel

/-- (AGORA-1573) Is `w` a number read out of the slice `b`: `v<b>/length`,
    an element `v<b>/*`, or one at a literal index, `v<b>/#k`? -/
def slicePlaceB (b : Nat) (w : W) : Bool :=
  w == lenW b || w == eltW b || (
    let cs := wordOf w
    let p := placeW b
    cs.take p.length == p && eltPathB (cs.drop p.length))

example : slicePlaceB 0 (enc "v0/#0") = true ∧ slicePlaceB 0 (enc "v0/#12") = true ∧ slicePlaceB 0 (enc "v0/length") = true ∧
    slicePlaceB 0 (enc "v0/#") = false ∧ slicePlaceB 0 (enc "v0/#0oops") = false ∧ slicePlaceB 0 (enc "v0/xs") = false ∧
    slicePlaceB 1 (enc "v0/#0") = false := by decide +kernel

/-- The variable a `: ~` cursor `y` is bound from (`__bind_once`): `y`'s
    only `let`, `let y use vZ`, where no `foreach` binds `y` and no `assign`
    stores into it (`vY`, `vY/…`), bound from a variable `src` allows (a
    parameter or a mutable binding: the search stops at a `let` from
    anything else). `iw`, `vw`, `pw`: `y`'s id, variable and place words.
    `seen`: its `let`s so far (none, or the first's source). -/
def bindOnce (src : Nat → Bool) (iw vw : W) (pw : List Nat) : List (List W) → Option (Option Nat) → Option Nat
  | [], seen => seen.join
  | l :: ls, seen =>
    match l with
    | w0 :: w1 :: rest =>
      if w0 == kLet && w1 == iw then
        match seen with
        | some _ => none
        | none =>
          match (match rest with
            | [w2, w3] => if w2 == kUse then vref w3 else none
            | _ => none) with
          -- (bound from no parameter or `: ~` binding: no cursor of one,
          -- whatever follows)
          | some z => if src z then bindOnce src iw vw pw ls (some (some z)) else none
          | none => none
      else if (w0 == kForeach && w1 == iw) || (w0 == kAssign && (w1 == vw || startsW w1 pw)) then none
      else bindOnce src iw vw pw ls seen
    | _ => bindOnce src iw vw pw ls seen

/-- A variable's flags from its `v` line's (`fl`), as `Ctx.flags` reads
    them: `sink` (4) for a parameter the walk inferred taken over. -/
def flagsOf (c : Ctx) (k fl : Nat) : Nat :=
  if k < c.np && sinkP c.sum k && !bitB fl 1 && !bitB fl 2 then fl + 4 else fl

/-- Is variable `k`, whose `v` line has kind `ky` and flags `fl`, a
    parameter the function does not take (no `sink`) or a mutable binding
    (`: ~`)? -/
def paramOrCursor (c : Ctx) (k ky fl : Nat) : Bool :=
  if ky == 0 then !bitB (flagsOf c k fl) 2 else ky == 1 && bitB fl 0

/-- The parameter variable `y` names (`__cur_param`): `y` itself if it is
    a parameter the function does not take (no `sink`), or the parameter a
    `: ~` cursor of it is over (`bindOnce`, a cursor of a cursor too). (One
    lookup of each variable: a lookup is the kernel's dearest step here.) -/
def curParam (c : Ctx) : Nat → Nat → Option Nat
  | 0, _ => none
  | f + 1, y =>
    match lastVar c.rvars y with
    | some (_, 0, fl, _) => if bitB (flagsOf c y fl) 2 then none else some y
    | some (_, 1, fl, _) =>
      -- (a cursor over a parameter, in a function that has one)
      if !bitB fl 0 || c.np == 0 then none
      else match bindOnce (fun z => match lastVar c.rvars z with
          | some (_, kz, fz, _) => paramOrCursor c z kz fz
          | none => false) (idW y) (varW y) (placeW y) c.body none with
        | some z => curParam c f z
        | none => none
    | _ => none

/-- Is the literal bound to temporary `tv` handed back as it is (`ret vT`,
    or an operand of a literal that is: `__agg_ret`)? Its fields are lent
    to the caller there, not copied. (With the body's length as the fuel,
    the least such set: what the translator's table holds.) -/
def aggRet (body : List (List W)) : Nat → Nat → Bool
  | 0, _ => true
  | f + 1, tv =>
    let vt := varW tv
    body.anyK fun l =>
      match l with
      | [w0, w1] => w0 == kRet && w1 == vt
      | w0 :: w1 :: w2 :: rest =>
        w0 == kLet && w2 == kAgg && (rest.drop 2).anyK (· == vt) &&
          (match natOf w1 with
           | some k => aggRet body f k
           | none => false)
      | _ => false

/-- Does the statement after `let tv agg …` (past `line`s) call a function
    with `vT` (`vt`) among its arguments (`__agg_taken_by_call`)? -/
def takesNext (vt : W) : List (List W) → Bool
  | [] => false
  | l :: ls =>
    match l with
    | [] => false
    | w0 :: _ =>
      if w0 == kLine then takesNext vt ls
      else match l with
        | kEval :: kCall :: _ :: _ :: ops => ops.anyK (· == vt)
        | kLet :: _ :: kCall :: _ :: _ :: ops => ops.anyK (· == vt)
        | _ => false

def aggTakenGo (it vt : W) : List (List W) → Bool
  | [] => false
  | l :: ls =>
    match l with
    | w0 :: w1 :: w2 :: _ =>
      if w0 == kLet && w1 == it && w2 == kAgg then takesNext vt ls else aggTakenGo it vt ls
    | _ => aggTakenGo it vt ls

def aggTaken (tv : Nat) (body : List (List W)) : Bool := aggTakenGo (idW tv) (varW tv) body

/-- Blocks opened between a cursor's `let` and its `assign` (`__split_ok`):
    every one is closed again, and none around the `let` ends (an `end`,
    `else`, `arm` or a loop's `loopcond` at depth 0: the condition's
    statements are a list of their own). -/
def depthOK : List (List W) → Nat → Bool
  | [], d => d == 0
  | l :: ls, d =>
    match l with
    | w :: _ =>
      if w == kScope || w == kIf || w == kLoop || w == kMatch || w == kForeach || w == kDefer then depthOK ls (d + 1)
      else if w == kEnd || w == kElse || w == kArm || w == kLoopcond then
        if d == 0 then false else depthOK ls (if w == kEnd then d - 1 else d)
      else depthOK ls d
    | [] => depthOK ls d

/-- The lines of a split candidate `y` (`__split_ok`'s scan): its only
    `let` (`let y use vZ`, Z allowed by `src`) and its only `assign` (of the
    whole variable), as line numbers, with no `foreach` binding it and no
    closure literal capturing it. `iw`, `vw`, `pw`: `y`'s id, variable and
    place words. -/
def splitScan (src : Nat → Bool) (iw vw : W) (pw : List Nat) :
    List (List W) → Nat → Option Nat → Option Nat → Option (Nat × Nat)
  | [], _, some lk, some la => some (lk, la)
  | [], _, _, _ => none
  | l :: ls, i, lk, la =>
    match l with
    | w0 :: w1 :: rest =>
      if w0 == kLet && w1 == iw then
        match lk with
        | some _ => none
        | none =>
          match rest with
          | [w2, w3] =>
            if w2 == kUse then
              match vref w3 with
              | some z => if src z then splitScan src iw vw pw ls (i + 1) (some i) la else none
              | none => none
            else none
          | _ => none
      else if w0 == kForeach && w1 == iw then none
      else if w0 == kAssign && w1 == vw then
        match la with
        | some _ => none
        | none => splitScan src iw vw pw ls (i + 1) lk (some i)
      else if w0 == kAssign && startsW w1 pw then none
      else if (match rest with
          | w2 :: ops => w2 == kClosure && ops.anyK (· == vw)
          | [] => false) then none
      else splitScan src iw vw pw ls (i + 1) lk la
    | _ => splitScan src iw vw pw ls (i + 1) lk la

/-- A `: ~` cursor given a value of its own, `assign vY use vT`
    (`__split_ok`): T a temporary, Y a cursor of a `Vec` or a `String`
    bound once, `let Y use vZ` (Z a parameter or a mutable binding, or, in a
    closure's code, a capture), in the same list as this `assign` and
    before it, and given no other value. From the `assign` on, nurlc's Y owns what it was given and lends what it
    was over no more: the rest of the list reads a fresh A2 variable bound
    to the value, where A2's `assign` of an owner to a borrow has no rule.
    `more`: the `assign`'s words after its target. T, or none. -/
def splitS (c : Ctx) (y : Nat) (more : List W) : Option Nat :=
  match more with
  | [w2, w3] =>
    if w2 != kUse then none
    else match vref w3 with
      | none => none
      | some tv =>
        if c.kind tv != some 2 then none
        else match lastVar c.rvars y with
          | some (_, 1, fl, irty) =>
            if !bitB fl 0 || !(startsW irty vecTyB || irty == kString) then none
            else
              -- (AGORA-1054: or, in a closure's code, a capture, read as a
              -- parameter it does not take)
              let src := fun z => match lastVar c.rvars z with
                | some (_, kz, fz, _) => paramOrCursor c z kz fz || (c.vmap.isSome && kz == 3)
                | none => false
              match splitScan src (idW y) (varW y) (placeW y) c.body 0 none none with
              | some (lk, la) =>
                if lk < la && depthOK ((c.body.drop (lk + 1)).take (la - lk - 1)) 0 then some tv else none
              | none => none
          | _ => none
  | _ => none

/-- The loop around `body` that reads `y`'s elements in order, each lent to
    `e` (`__copy_loop`'s frame). -/
def copyFrame (ix e y : Nat) (body : Stmt) : Stmt :=
  .block (.letv ix (.expr (.lit 0)) (.loop (.ite (.lt (.var ix) (.len y))
    (.block (.letv e (.at y (.var ix)) (.seq (.assign ix (.expr (.add (.var ix) (.lit 1)))) body)))
    (.exit 0))))

/-- (AGORA-1187) `x` bound, ahead of `rest`, to a fresh copy of `y`, a
    value of type `t` that `y` owns or lends (`__deep_copy`): a number
    read, a `Vec` copied element by element (`copyLoop`'s frame: a number
    or a view pushed as it is, any other element copied in its turn), a
    struct part by part through the lends of its pairs, the copies paired,
    a handle one more share (AGORA-2246). nurlc's value clone of a struct (`nurl_strdup`) is this copy. Another
    type (a view, an enum, a recursive type): none. -/
def deepCopy (x y : Nat) : Ty → Stmt → M Stmt
  | .int, rest => pure (.letv x (.expr (.var y)) rest)
  -- (AGORA-2246) of a handle, one more share of what it shares
  | .arc _, rest => pure (.letv x (.arcClone y) rest)
  | .cell .int, rest => pure (.letv x (.cellClone y) rest)
  | .lk .int, rest => pure (.letv x (.lockClone y) rest)
  | .vec el, rest => do
    let ix ← M.fresh
    let e ← M.fresh
    let body ← (match el with
      | .int => pure (Stmt.push x e)
      | .slice _ => pure (Stmt.push x e)
      | _ => do
        let x2 ← M.fresh
        deepCopy x2 e el (.push x x2))
    pure (.letv x (.new el) (.seq (copyFrame ix e y body) rest))
  | .prod a b, rest => do
    let fa ← M.fresh
    let xa ← M.fresh
    let fb ← M.fresh
    let xb ← M.fresh
    let cb ← deepCopy xb fb b (.letv x (.pair xa xb) rest)
    let ca ← deepCopy xa fa a (.letv fb (.snd y) cb)
    pure (.letv fa (.fst y) ca)
  | .sum a b, rest => do
    -- (an enum: `x` declared before its value, its tag tested, the payload
    -- lent, copied and put back in the same variant)
    let ga ← M.fresh
    let ya ← M.fresh
    let gb ← M.fresh
    let yb ← M.fresh
    let ca ← deepCopy ya ga a (.assign x (.inl ya b))
    let cb ← deepCopy yb gb b (.assign x (.inr a yb))
    pure (.letv x (.undef (.sum a b)) (.seq (.ite (.isl y) (.letv ga (.getl y) ca) (.letv gb (.getr y) cb)) rest))
  | _, _ => M.fail

/-- The loop that gives `x`, a fresh `Vec` of element type `el`, a copy of
    `y`'s elements (`__copy_loop`): a number or a view pushed as it is, a
    `Vec` or (AGORA-1187) a struct copied in its turn (`deepCopy`). -/
def copyLoop (x y : Nat) (el : Ty) : M Stmt := do
  let ix ← M.fresh
  let e ← M.fresh
  let body ← (match el with
    | .int => pure (Stmt.push x e)
    | .slice _ => pure (Stmt.push x e)
    | _ => do
      let x2 ← M.fresh
      deepCopy x2 e el (.push x x2))
  pure (copyFrame ix e y body)

/-- (AGORA-1625) `copyLoop` of the numbers of a view `y`: its length and its
    elements are read through the view (`__copy_view_loop`). -/
def copyViewLoop (x y : Nat) : M Stmt := do
  let ix ← M.fresh
  let e ← M.fresh
  pure (.block (.letv ix (.expr (.lit 0)) (.loop (.ite (.lt (.var ix) (.slen y))
    (.block (.letv e (.sat y (.var ix)) (.seq (.assign ix (.expr (.add (.var ix) (.lit 1)))) (.push x e)))) (.exit 0)))))

/-! #### A cursor over a local owner, stored by value (AGORA-1009) -/

/-- Variable `y`'s only `let` (its line and words), where nothing else
    binds it or stores into it (no second `let`, no `foreach`, no
    `assign`): the translator's `ft_once` / `ft_lline` (`__ft_build`). -/
def varInfo (iw vw : W) (pw : List Nat) : List (List W) → Nat → Option (Nat × List W) → Option (Nat × List W)
  | [], _, seen => seen
  | l :: ls, i, seen =>
    match l with
    | w0 :: w1 :: _ =>
      if w0 == kLet && w1 == iw then
        match seen with
        | some _ => none
        | none => varInfo iw vw pw ls (i + 1) (some (i, l))
      else if (w0 == kForeach && w1 == iw) || (w0 == kAssign && (w1 == vw || startsW w1 pw)) then none
      else varInfo iw vw pw ls (i + 1) seen
    | _ => varInfo iw vw pw ls (i + 1) seen

def infoOf (c : Ctx) (y : Nat) : Option (Nat × List W) := varInfo (idW y) (varW y) (placeW y) c.body 0 none

/-- The line of variable `k`'s first `let` (the translator's `ft_lline`). -/
def firstLet (iw : W) : List (List W) → Nat → Option Nat
  | [], _ => none
  | l :: ls, i =>
    match l with
    | w0 :: w1 :: _ => if w0 == kLet && w1 == iw then some i else firstLet iw ls (i + 1)
    | _ => firstLet iw ls (i + 1)

/-- The words of variable `k`'s first `let` (`iw`: its id word). -/
def firstLetW (iw : W) : List (List W) → Option (List W)
  | [] => none
  | l :: ls =>
    match l with
    | w0 :: w1 :: _ => if w0 == kLet && w1 == iw then some l else firstLetW iw ls
    | _ => firstLetW iw ls

/-- The local binding a `: ~` cursor `y` is over, through cursors of
    cursors (`__mv_root`): bound once and given no other value, an owner of
    its own (bound from a temporary, a call, a literal or a match's
    payload). (Its callers ask first that `y` is of a `Vec` or a `String`.) -/
def mvRoot (c : Ctx) : Nat → Nat → Option Nat
  | 0, _ => none
  | f + 1, y =>
    match lastVar c.rvars y with
    | some (_, 1, fl, _) =>
      if !bitB fl 0 then none
      -- (its first `let` a cursor's, `use vZ` of a binding, first: the
      -- search stops there; only a cursor's whole body is read)
      else if !(match firstLetW (idW y) c.body with
        | some [_, _, w2, w3] => w2 == kUse && (match vref w3 with
          | some z => c.kind z == some 1
          | none => false)
        | _ => false) then none
      else match infoOf c y with
        | some (_, [_, _, w2, w3]) =>
          if w2 != kUse then none
          else match vref w3 with
            | some z =>
              match lastVar c.rvars z with
              | some (_, 1, flz, _) =>
                let zi := infoOf c z
                let zz := match zi with
                  | some (_, [_, _, u2, u3]) => if u2 == kUse then vref u3 else none
                  | _ => none
                let zcur := bitB flz 0 && (match zz with
                  | some q => c.kind q == some 0 || c.kind q == some 1
                  | none => false)
                if zcur then mvRoot c f z
                else match zi with
                  | some (_, _ :: _ :: v2 :: _) =>
                    if v2 == kUse then (match zz with
                      | some q => if c.kind q == some 2 then some z else none
                      | none => none)
                    else if v2 == kCall || v2 == kAgg || v2 == kPayload then some z else none
                  | _ => none
              | _ => none
            | none => none
        | _ => none
    | _ => none

/-- The option a root bound by `let z payload vO T 0` is the payload of
    (`__mv_payload`): a local owner bound once. -/
def mvPayload (c : Ctx) (z : Nat) : Option Nat :=
  match infoOf c z with
  | some (_, [_, _, w2, wo, w4, w5]) =>
    if w2 == kPayload && w4 == kT && w5 == kZero then
      match vref wo with
      | some o => if c.kind o == some 1 && (infoOf c o).isSome then some o else none
      | none => none
    else none
  | _ => none

/-- The lines that store `y` (`vt`) by value, in order (`__mv_sites`): a
    literal naming it, a `vec_push` of it. -/
def mvSites (vt : W) : List (List W) → Nat → List Nat
  | [], _ => []
  | l :: ls, i =>
    let here := match l with
      | kLet :: _ :: kAgg :: _ :: _ :: ops => ops.anyK (· == vt)
      | [kEval, kCall, f, _, _, w5] => startsB f vecPushB && w5 == vt
      | _ => false
    if here then i :: mvSites vt ls (i + 1) else mvSites vt ls (i + 1)

/-- No line of `ls` names variable `h` (`vw`, a place under it: `pw`). -/
def notNamed (vw : W) (pw : List Nat) (ls : List (List W)) : Bool :=
  ls.allK fun l => l.allK fun w => !(w == vw || startsW w pw)

/-- The lines strictly between `a` and `b`. -/
def between (body : List (List W)) (a b : Nat) : List (List W) := (body.drop (a + 1)).take (b - a - 1)

/-- Does `fieldVarS` look for a cursor over a local owner (`__field_var`'s
    path past `__cur_param`): a `Vec` or `String` cursor, the literal not
    handed back, kept as nurlc keeps it (`CORE_VF_AGGLEND`), and no
    parameter under it. -/
def mvGate (c : Ctx) (dest y : Nat) : Bool :=
  match lastVar c.rvars y with
  | some (_, 1, fl, irty) =>
    bitB fl 0 && (startsW irty vecTyB || irty == kString) && (curParam c 64 y).isNone &&
    -- (a cursor over a local owner at all, first: the search stops at the
    -- operand's own `let`, where the scans below read the whole body)
    (mvRoot c 64 y).isSome &&
    !aggRet c.body (c.body.length + 1) dest && !(bitB (c.flags dest) 10 && !aggTaken dest c.body)
  | _ => false

/-- Operand `y` of the literal bound to `dest` (`__mv_operand`): its first
    store by value moves the owner through the cursor (the owner's
    variable; a payload taken out of its option, `.taker`); a later one
    copies the value from the field of the first literal's holder, where
    nothing names that holder in between. Every store in the cursor's own
    list. (A `vec_push` is outside the subset: `intrP` refuses a `Vec` of
    `Vec`s.) -/
def mvOperandS (c : Ctx) (dest y : Nat) : M (Nat × List (Nat × Rhs × Stmt)) := do
  let x := c.var y
  match mvRoot c 64 y, firstLet (idW dest) c.body 0, firstLet (idW y) c.body 0 with
  | some root, some cur, some ly =>
    match mvSites (varW y) c.body 0 with
    | first :: _ =>
      if ly ≥ first || cur < first || !depthOK (between c.body ly first) 0 || !depthOK (between c.body ly cur) 0 then
        pure (x, [])
      else if cur == first then
        match mvPayload c root with
        | some o => do
          let pv ← M.fresh
          pure (pv, [(pv, .taker (c.var o), .skip)])
        | none => pure (c.var root, [])
      else
        match c.ty y, (c.body.drop first).head? with
        | some (.vec el), some (kLet :: wk :: kAgg :: kDash :: wn :: _) =>
          match natOf wk, natOf wn with
          | some k1, some nf =>
            -- the first literal's holder: the statement after it, past `line`s
            match ((c.body.drop (first + 1)).dropWhile (fun l => l.head? == some kLine)).head?,
                (((c.body.drop (first + 1)).zip (List.range c.body.length)).dropWhile
                  (fun p => p.1.head? == some kLine)).head? with
            | some [kLet, wq, kUse, wk2], some (_, off) =>
              let q := first + 1 + off
              match natOf wq with
              | some h =>
                if wk2 != varW k1 || !notNamed (varW h) (placeW h) (between c.body q cur) then pure (x, [])
                else
                  match ((((c.body.drop first).head?.getD []).drop 5).take nf).idxOf? (varW y) with
                  | some fi => do
                    -- (the field read through the pairs, as `fieldTemp`)
                    let (rd, src) ← (if nf == 1 then pure ([], c.var h) else do
                      let (pre, cur0) ← sndChain fi (c.var h)
                      if fi + 1 < nf then do
                        let f1 ← M.fresh
                        pure (pre ++ [(f1, .fst cur0)], f1)
                      else pure (pre, cur0))
                    let cv ← M.fresh
                    let lp ← copyLoop cv src el
                    pure (cv, rd.mapK (fun b => (b.1, b.2, Stmt.skip)) ++ [(cv, .new el, lp)])
                  | none => pure (x, [])
              | none => pure (x, [])
            | _, _ => pure (x, [])
          | _, _ => pure (x, [])
        | _, _ => pure (x, [])
    | [] => pure (x, [])
  | _, _, _ => pure (x, [])

/-- (AGORA-1644, the translator's `__view_copy`) A copy of `y`, a value of a
    type of numbers and views alone: the bindings that make it and its
    variable. -/
def viewCopyS : Ty → Nat → M (List (Nat × Rhs) × Nat)
  | .prod a b, y => do
    let fa ← M.fresh
    let fb ← M.fresh
    let (pa, va) ← viewCopyS a fa
    let (pb, vb) ← viewCopyS b fb
    let v ← M.fresh
    pure ((fa, .fst y) :: pa ++ (fb, .snd y) :: pb ++ [(v, .pair va vb)], v)
  | .int, y => do
    let v ← M.fresh
    pure ([(v, .expr (.var y))], v)
  | _, y => do
    let v ← M.fresh
    pure ([(v, .var y)], v)

/-- (AGORA-1644) A struct of numbers and views alone, a view among them. -/
def viewStructB : Ty → Bool
  | .prod a b => numsViewsB (.prod a b) && !numsProdB (.prod a b)
  | _ => false

/-- (AGORA-1674, the translator's `__any_nums`) A value of type `t`, of numbers
    alone and no sum, whose numbers are any numbers: the bindings that make it
    and its variable. -/
def anyNumsS : Ty → M (List (Nat × Rhs) × Nat)
  | .int => do
    let v ← M.fresh
    pure ([(v, .expr .any)], v)
  | .prod a b => do
    let (pa, va) ← anyNumsS a
    let (pb, vb) ← anyNumsS b
    let v ← M.fresh
    pure (pa ++ pb ++ [(v, .pair va vb)], v)
  | _ => M.fail

/-- (AGORA-1644, the translator's `__nums_field`) Is `y` a parameter or a named
    binding of a struct of numbers alone? -/
def numsFieldB (c : Ctx) (y : Nat) : Bool :=
  (match c.kind y with | some 0 | some 1 => true | _ => false) && ((c.vl y).mapK numsProdB) == some true

/-- (AGORA-2259, the translator's `__loop_elem_of`) Is `y` the element a `foreach`
    lends, or a name for one (`: String y x`), neither a cursor nor an owner? -/
def loopElemOf (c : Ctx) : Nat → Nat → Bool
  | 0, _ => false
  | d + 1, y =>
    match lastVar c.rvars y with
    | some (_, 1, fl, _) =>
      if bitB fl 0 || bitB fl 12 then false else
      let yw := idW y
      match c.body.findK? (fun l => match l with
          | w0 :: w1 :: _ :: _ => w1 == yw && ((w0 == kForeach && l.length == 3) || w0 == kLet)
          | _ => false) with
      | some [_, _, _] => true
      | some [_, _, w2, w3] => w2 == kUse && (match vref w3 with
          | some z => loopElemOf c d z
          | none => false)
      | _ => false
    | _ => false

/-- (AGORA-2259, the translator's `__loop_elem`) The type of `y` where it is a
    loop's element (`loopElemOf`) of a type that owns what it holds. The Vec
    keeps its own: an owner it is given to (a `vec_push`, a literal's field) is
    given a copy. Not of a number, of a struct of numbers or of raw text, which
    are copied as they are, nor of a type with a destructor, which has no copy. -/
def loopElem (c : Ctx) (y : Nat) : Option Ty :=
  if !loopElemOf c 8 y then none else
  match c.ty y with
  | some .int => none
  | some (.slice _) => none
  | some t => if numsProdB t || t.holdsDtor then none else some t
  | none => none

/-- AGORA-1257: a type an owner declared before its value may have here: of
    numbers, `Vec`s, structs and enums alone, so it holds no view and no
    destructor value (what `StmtT.letu` asks); any other join stays a
    translation failure, which leaves the function to a stub. -/
def undefTy : Ty → Bool
  | .int => true
  | .vec t => undefTy t
  | .prod a b => undefTy a && undefTy b
  | .sum a b => undefTy a && undefTy b
  -- (AGORA-1187) a recursive type of such parts (`__undef_ty`)
  | .mus a b => undefTy a && undefTy b
  | .mup a b => undefTy a && undefTy b
  | .rv => true
  | _ => false

/-- (AGORA-2258, the translator's `__cap_copied`) Is `y`, a field of the
    literal bound to `dest`, a capture that the closure's body does not take
    (`CORE_VF_TAKEN`, 64), and the literal one that nurlc copied every field
    into that it was given lent (64 on a temporary), none kept a lend (1024)?
    The environment keeps the capture for the next call. -/
def capCopiedB (c : Ctx) (dest y : Nat) : Bool :=
  c.kind y == some 3 && !bitB (c.flags y) 6 && c.kind dest == some 2 && bitB (c.flags dest) 6 && !bitB (c.flags dest) 10

/-- (AGORA-1644, the translator's `__copied_field`) Is `y`, a field of the
    literal bound to `dest`, a parameter the function does not take, of a
    struct or an enum that nurlc's clone graph copies (`c` on its `ty` line)
    and that holds no view and no handle? The literal is not handed back, nor
    lent it: `copyNeed`'s conditions of a `Vec`. Or (AGORA-2258) a capture of
    such a type that the literal copies (`capCopiedB`)? -/
def fieldCopyB (c : Ctx) (dest y : Nat) : Bool :=
  match lastVar c.rvars y with
  | some (_, ky, fl, irty) =>
    (capCopiedB c dest y || (ky == 0 && !bitB (flagsOf c y fl) 2 && !aggRet c.body (c.body.length + 1) dest)) &&
    (match dropsOf c.cl.tyls irty with | some d => byteInB 99 (wordOf d) | none => false) &&
    !(bitB (c.flags dest) 10 && !aggTaken dest c.body) &&
    (match tyOf c.cl irty with
     | some .int => false
     | some (.vec _) => false
     | some t => undefTy t
     | none => false)
  | none => false

/-- Is the literal bound to `k` one that nurlc marks as holding its parts lent
    (`CORE_VF_AGGLEND`, 1024)? -/
def aggLendB (vs : VTab) (k : Nat) : Bool := bitB ((lastVar vs k).mapK (·.2.2.1) |>.getD 0) 10

/-- (AGORA-1644, the translator's `__lent_lit`) Is the literal bound to `dest`
    one of lent parts? Handed back as it is by a function whose result is a
    lend on every call: what it names is its caller's, so nothing moves into
    it, and it is a borrow of all that they are (A2's `Rhs.lent`). (AGORA-2030:
    where the function answers per call, one nurlc marks so, 1024.) (Not a
    struct with a destructor, which has an owner.) -/
def lentLitB (c : Ctx) (dest : Nat) : Bool :=
  c.resLent && (!c.dc || aggLendB c.rvars dest) && (c.cl.dtorF (tyD c.rvars dest kEmpty)).isNone && aggRet c.body (c.body.length + 1) dest

/-- (AGORA-1644, the translator's `__lent_rhs`) A literal's right-hand side as
    one of lent parts. -/
def lentRhs : Rhs → Rhs
  | .pair y z => .lent .pair y z
  | .inl y b => .lent (.inl b) y y
  | .inr a y => .lent (.inr a) y y
  | .fold y σ => .lent (.roll σ) y y
  | r => r

/-- (AGORA-2233, the translator's `__own_hand`) The owner of what `k` hands on:
    the one beside `k`, or beside the join that `k` is bound to
    (`: String r ?? … `). -/
def ownHand (c : Ctx) (k : Nat) : Option Nat :=
  if c.ow.isEmpty then none else
  match lookupN c.ow k with
  | some o => some o
  | none =>
    let kw := idW k
    match c.body.findK? (fun l => match l with
        | w0 :: w1 :: _ :: _ => w1 == kw && w0 == kLet
        | _ => false) with
    | some [_, _, h, w] => if h == kUse then (vref w).bind fun x =>
        if c.kind x == some 2 then lookupN c.ow x else none else none
    | _ => none

/-- (AGORA-2233, the translator's `__own_hand_st`) What nurlc hands over for a
    name `k` with an owner `o` beside it, given to `to`: the owner's value where
    the name's drop flag is up, a copy of what the name borrows where it is down.
    Which of the two a run takes the term leaves open (`.any`): after either the
    name is a borrow of nothing. -/
def ownHandS (c : Ctx) (k o to : Nat) : M Stmt := do
  let t ← M.lift (c.ty k)
  let d ← M.fresh
  let cp ← deepCopy d (c.var k) t (.assign to (.var d))
  pure (.ite .any (.assign to (.var o)) cp)

/-- …as the operand of the statement that takes it, bound around it
    (`wrapCopies`). -/
def ownHandVar (c : Ctx) (k o : Nat) : M (Nat × List (Nat × Rhs × Stmt)) := do
  let h ← M.fresh
  let st ← ownHandS c k o h
  let t ← M.lift (c.ty k)
  pure (h, [(h, .undef t, st)])

/-- An operand of a literal bound to `dest` (`__field_var`): its variable,
    or, where nurlc copies it into the literal, a fresh variable and the
    copy that gives it its value (bound around the statement, `wrapCopies`).
    nurlc copies a parameter it does not take, named in a literal it does
    not hand back as it is, and a `: ~` cursor over one (agora #824): a
    `Vec` or a `String`, not raw text. A literal marked as keeping a field
    the lend it is (`CORE_VF_AGGLEND`, 1024) is copied only where a call
    takes it at once. (The checks that read no line first, then the cursor's
    binding, then the literal's use.) -/
def copyNeed (c : Ctx) (dest y : Nat) : Bool :=
  match lastVar c.rvars y with
  | some (_, ky, fl, irty) =>
    (startsW irty vecTyB || irty == kString) &&
    -- (AGORA-2258: or a capture that the literal copies)
    (capCopiedB c dest y || (paramOrCursor c y ky fl && (ky == 0 || c.np != 0) &&
      (curParam c 64 y).isSome && !aggRet c.body (c.body.length + 1) dest)) &&
    !(bitB (c.flags dest) 10 && !aggTaken dest c.body)
  | none => false

def fieldVarS (c : Ctx) (dest : Nat) (op : W) : M (Nat × List (Nat × Rhs × Stmt)) :=
  match vref op with
  -- (AGORA-1639: a global set at start, a share of its own)
  | none => do pure (← globTemp c op, [])
  | some y => do
  -- (AGORA-2233) a name with an owner beside it: the owner's value, or a copy
  if let some o := ownHand c y then return ← ownHandVar c y o
  -- (AGORA-1644) a literal of lent parts: a borrow of what it names
  if lentLitB c dest then do
    let cv ← M.fresh
    return (cv, [(cv, .var (c.var y), .skip)])
  -- (AGORA-1187) a slice literal's binding given to a struct literal's
  -- field of a slice of numbers: copied in (`__field_var`, nurlc's
  -- __nurl_clone_sl); the binding keeps its own buffer
  -- (AGORA-1625: into an option or a result it moves, `sliceIntoOpt`)
  if c.slo.containsK y && numSliceB c.cl (wordOf (tyD c.rvars y kEmpty)) && c.kind y == some 2 &&
      prefixN optHeadB (wordOf (tyD c.rvars dest kEmpty)) then return (c.var y, [])
  if c.slo.containsK y && numSliceB c.cl (wordOf (tyD c.rvars y kEmpty)) then do
    let cv ← M.fresh
    let lp ← copyLoop cv (c.var y) .int
    return (cv, [(cv, .new .int, lp)])
  -- (AGORA-1625) and so is one the function was lent, read through the view
  if c.slp.containsK y && numSliceB c.cl (wordOf (tyD c.rvars y kEmpty)) then do
    let cv ← M.fresh
    let lp ← copyViewLoop cv (c.var y)
    return (cv, [(cv, .new .int, lp)])
  -- (AGORA-1644) a binding's struct of numbers alone: copied, and the binding
  -- keeps its own
  if numsFieldB c y then do
    let r ← M.fresh
    let (pre, x) ← anyNumsS ((c.vl y).getD .int)
    return (x, ((r, .fst (c.var y)) :: pre).mapK fun e => (e.1, e.2, .skip))
  -- (AGORA-2259) a loop's element: the Vec keeps its own
  if let some t := loopElem c y then
    if !undefTy t then M.fail
    let cv ← M.fresh
    let d ← M.fresh
    let st ← deepCopy d (c.var y) t (.assign cv (.var d))
    return (cv, [(cv, .undef t, st)])
  if !copyNeed c dest y then
    -- (AGORA-1644) a struct or an enum the parameter lends: copied whole
    if fieldCopyB c dest y then (match c.ty y with
      | some t => do
        let cv ← M.fresh
        let d ← M.fresh
        let st ← deepCopy d (c.var y) t (.assign cv (.var d))
        pure (cv, [(cv, .undef t, st)])
      | none => M.fail)
    else if mvGate c dest y then mvOperandS c dest y else pure (c.var y, [])
  else match c.ty y with
    | some (.vec el) => do
      let cv ← M.fresh
      let lp ← copyLoop cv (c.var y) el
      pure (cv, [(cv, .new el, lp)])
    | some _ => pure (c.var y, [])
    | none => M.fail

-- (a join of text, a `Vec` of numbers, is one; a join that holds a view, a
-- `Vec` of raw texts, is not: its function is left to a stub)
example : undefTy (.vec .int) = true := rfl
example : undefTy (.vec (.slice .int)) = false := rfl

/-- `none` (`rhsS`): a number's slot, or (AGORA-1257) an owner declared
    before its value, `.undef` of its type (`undefTy`). -/
def rhsNone (c : Ctx) (dest : Option Nat) : M (List (Nat × Rhs) × Rhs) :=
  match dest with
  | some d =>
    -- (a number's slot, `__lean_ty`: a struct of one number field too)
    if intTy (tyD c.rvars d kI64) || c.ty d == some .int then pure ([], .expr .any) else
    -- (AGORA-1187) a join of raw text whose every arm is a literal
    -- (`litJoinB`): a view of static text, an empty static block until an
    -- arm gives it its own (no reader sees it before)
    if c.views.containsK d && (litJoinB c.rvars c.body d || viewJoinB c.rvars c.body c.views d) then
      pure ([], .slit []) else
    -- (raw text joined before its value otherwise: not an owner's)
    if (lastVar c.rvars d).mapK (·.2.2.2) == some kI8p then M.fail else
    match c.ty d with
    | some t => if undefTy t then pure ([], .undef t) else M.fail
    | none => M.fail
  | none => pure ([], .expr .any)

/-- The variable a word `v<k>` or `v<k>/…` names: its root's number as it
    parses (the translator's `__root_id`); none for any other word. -/
def rootOf (w : W) : Option Nat :=
  match wordOf w with
  | 118 :: cs =>
    let ds := cs.takeWhile (· != 47)
    if ds.isEmpty then none else digitsN ds 0
  | _ => none

/-- The variables up to `maskB` that are the root of a word of line `l`
    (`rootOf`), as bits. -/
def rootMask (l : List W) : Nat :=
  l.foldlK (fun m w => match rootOf w with | some i => m ||| idBit i | none => m) 0

/-- May a word of line `l` have variable `k` as its root (`rootOf`)? No where
    its mask says so, which the kernel works out once a line, whoever asks: a
    cheap test ahead of one that reads the line's words. -/
def mayNameB (k : Nat) (l : List W) : Bool := k > maskB || (rootMask l &&& idBit k) != 0

example : (strs [["eval", "scalar", "1", "v01/a"]]).all (mayNameB 1) = true := by decide +kernel

/-- (AGORA-1644, the translator's `__moved_on`) Does the binding `let k use
    vY` of a mutable name hand `vY` over: a local that owns (its drop flag,
    4096), which no other line of the body names but its own binding and
    `drop`, where the body, without a loop, hands `k` back, a value of the
    caller's own? -/
def movedOnB (c : Ctx) (k y : Nat) : Bool :=
  !c.clo && !c.resLent &&
  (match lastVar c.rvars y, lastVar c.rvars k with
    | some (_, ky, fy, _), some (_, kd, fd, _) => ky == 1 && fy == 4096 && kd == 1 && bitB fd 0
    | _, _ => false) &&
  !(c.body.anyK fun l => l.head? == some kLoop || l.head? == some kForeach) &&
  (c.body.anyK fun l => match l with
    | [w0, h] => (w0 == kRet || w0 == kRetnx) && h == varW k
    | _ => false) &&
  c.body.foldlK (fun n l =>
    if l.head? == some kDrop then n
    else n + ((l.drop (if l.head? == some kLet then 2 else 1)).filterK (fun w => rootOf w == some y)).length) 0 == 1

/-- (AGORA-2252) Word `q` of line `l`, `wk`, which names a variable that holds a
    borrow (`hold`): is it a read, or a change in place? -/
def readInPlaceW (c : Ctx) (hold : List Nat) (l : List W) (q : Nat) (wk : W) : Bool :=
  let w0 := l.headD 0
  let w1 := l.getD 1 0
  let w2 := l.getD 2 0
  let whole := (vref wk).isSome
  let own (y : Nat) : Bool := match lastVar c.rvars y with
    | some (_, _, fl, _) => bitB fl 12
    | none => false
  if q == 3 && w0 == kLet && (w2 == kUse || w2 == kPayload) then
    match idOf w1 with
    | some y => plainB c.cl.tyls 8 (tyD c.rvars y kEmpty) || (!own y && (!whole || hold.containsK y))
    | none => false
  else if q == 1 && whole && w0 == kMatch then true
  else if q == 2 && w0 == kForeach then true
  else if !whole && ((w0 == kEval && w1 == kScalar) || (w0 == kLet && w2 == kScalar)) then true
  else if !whole && q == 1 && w0 == kRet then (sliceNumR c wk).isNone && (((placeTy c wk).bind (tyOf c.cl)).mapK (· == .int)).getD false
  else
    let ci := if w0 == kLet && l.length ≥ 4 && w2 == kCall then some 3
      else if w0 == kEval && l.length ≥ 3 && w1 == kCall then some 2
      else none
    match ci with
    | none => false
    | some ci =>
      if q < ci + 2 then false else
      let cf := l.getD ci 0
      let aj := q - (ci + 2)
      let sm := sumOf c.tops cf
      (match c.prog.findK? (·.name == cf) with
        | some fn =>
          let base := match lastVar fn.rvars aj with
            | some (_, _, fl, _) => fl
            | none => 0
          !bitB base 1 && !bitB base 2 && !(aj < fn.np && sinkP sm aj)
        | none => true) &&
        !sumHasWord sm kSink aj && !sumHasWord sm kKeeps aj && !sumHasWord sm kStores aj && !sumHasWord sm kEscapes aj

/-- (AGORA-2252, the translator's `__read_in_place`) Is every use of the borrow
    `k`, and of what binds it on or is matched out of it, a read or a change in
    place: taken apart, looped over, read by an operator, or an argument of a
    call that neither takes, keeps, stores nor replaces it? nurlc copies one
    that is handed back, put into a literal or given to an owner, and its core
    IR does not say so. -/
def readInPlaceB (c : Ctx) (k : Nat) : Bool :=
  let hold := grow (c.body.length + 1) [k]
  c.body.allK fun l => l.zipIdx.allK fun (wk, q) =>
    q == 0 || (q == 1 && (l.headD 0 == kLet || l.headD 0 == kDrop)) ||
      !((rootOf wk).mapK hold.containsK).getD false || readInPlaceW c hold l q wk
where
  grow : Nat → List Nat → List Nat
    | 0, h => h
    | n + 1, h =>
      let h' := c.body.foldlK (fun h l => match l with
        | w0 :: yw :: h2 :: op :: _ =>
          if w0 == kLet && (h2 == kUse || h2 == kPayload) then
            match vref op, idOf yw with
            | some src, some y => if h.containsK src && !h.containsK y && !intTy (tyD c.rvars y kEmpty) then h ++ [y] else h
            | _, _ => h
          else h
        | _ => h) h
      if h'.length == h.length then h else grow n h'

/-- (AGORA-2252, the translator's `__canon`) The place `w`, as bytes, with each
    name in front of it, a borrow bound by `let r use …`, put back as what it
    names, and a payload as a place of what was matched. -/
def canonP (c : Ctx) : Nat → List Nat → List Nat
  | 0, w => w
  | n + 1, w =>
    match rootOf (encB w) with
    | none => w
    | some r =>
      match lastVar c.rvars r with
      | some (_, kd, fl, ty) =>
        if kd == 1 && !bitB fl 12 && !intTy ty then
          match c.body.findSome? (fun l => match l with
              | [w0, y, u, op] => if w0 == kLet && u == kUse && idOf y == some r && (rootOf op).isSome then some (wordOf op) else none
              | [w0, y, u, op, v, i] => if w0 == kLet && u == kPayload && idOf y == some r && (rootOf op).isSome then
                  some (wordOf op ++ [47, 63] ++ wordOf v ++ [46] ++ wordOf i) else none
              | _ => none) with
          | some op => canonP c n (op ++ w.dropWhile (· != 47))
          | none => w
        else w
      | none => w

/-- (AGORA-2256, the translator's `__loan`) The place, as bytes, that the term
    lends `w` from: `w` itself where it is read straight out of an owner (its
    whole path in one step, `Rhs.field`), and what the first name on the way
    is for where it is read through one (a borrow's own loan is what is passed
    on: a name for `v0/a` lends `v0/a`, whatever is read through it). A name
    bound to a literal's temporary whole has taken it over, and is its owner. -/
def loanP (c : Ctx) : Nat → List Nat → List Nat
  | 0, w => w
  | n + 1, w =>
    match rootOf (encB w) with
    | none => w
    | some r =>
      match lastVar c.rvars r with
      | some (_, kd, fl, ty) =>
        if kd == 1 && !bitB fl 12 && !intTy ty then
          match c.body.findSome? (fun l => match l with
              | [w0, y, u, op] => if w0 == kLet && u == kUse && idOf y == some r && (rootOf op).isSome then some (wordOf op) else none
              | [w0, y, u, op, _, _] => if w0 == kLet && u == kPayload && idOf y == some r && (rootOf op).isSome then
                  some (wordOf op) else none
              | _ => none) with
          | some op => match (vref (encB op)).bind (lastVar c.rvars) with
            | some (_, 2, _, _) => loanP c n (op ++ w.dropWhile (· != 47))
            | _ => loanP c n op
          | none => w
        else w
      | none => w

/-- Is place `a` the place `b`, or one that holds it (`__above`)? -/
def aboveB (a b : List Nat) : Bool := a == b || prefixN (a ++ [47]) b

/-- (AGORA-2252, the translator's `__holders`) The places that the variables of
    `todo` are elements of: what the call that hands one back is given, or what
    a loop goes over; and the places those are elements of. -/
def holdersB (c : Ctx) : Nat → List Nat → List Nat → List (List Nat) → List (List Nat)
  | 0, _, _, out => out
  | _, [], _, out => out
  | n + 1, r :: todo, seen, out =>
    let args : List W := match lastVar c.rvars r with
      | none => []
      | some (_, kd, fl, _) => c.body.flatMap fun l =>
          if Nat.ble l.length 2 || idOf (l.getD 1 0) != some r then []
          else if l.headD 0 == kLet && l.getD 2 0 == kCall then (if kd == 1 && bitB fl 12 then [] else l.drop 5)
          else if l.length == 3 && l.headD 0 == kForeach then l.drop 2 else []
    let ps := (args.filterK fun w => (rootOf w).isSome).mapK fun w => canonP c 16 (wordOf w)
    let new := ps.foldlK (fun (acc : List Nat) p => match rootOf (encB p) with
      | some x => if (seen ++ acc).containsK x then acc else acc ++ [x]
      | none => acc) []
    holdersB c n (todo ++ new) (seen ++ new) (out ++ ps)

/-- Is place `p` one of `hs`, or under one; with `up`, or above one
    (`__meets`)? -/
def meetsB (hs : List (List Nat)) (p : List Nat) (up : Bool) : Bool :=
  hs.anyK fun h => aboveB h p || (up && aboveB p h)

/-- (AGORA-2252, the translator's `__frozen`) Is variable `k` a parameter that
    the model holds frozen: of a type with a destructor, or one that the
    function neither takes over nor says it changes (`.inp`, `modeOf`)? Its
    place among the arguments is its place among the variables of kind 0
    (`paramIds`). -/
def frozenB (c : Ctx) (k : Nat) : Bool :=
  match lastVar c.rvars k with
  | some (_, 0, fl, ty) =>
    let j := (c.rvars.list.filterK fun v => v.2.1 == 0 && Nat.blt v.1 k).length
    (c.cl.dtorF ty).isSome || (!bitB fl 1 && !bitB fl 2 && !sinkP c.sum j && (changeOf c.sum j).isNone)
  | _ => false

/-- (AGORA-2282, the translator's `__hands_name`) Does the line `l` hand the
    variable `w`, its `q`-th word, a name for a place in another, to a function
    of the program that changes what it is handed? That one is marked and
    changes it through a borrow, which A2 takes for a change of the name's whole
    root (`thruEff`). -/
def handsName (c : Ctx) (l : List W) (q : Nat) (w : W) : Bool :=
  let w0 := l.headD 0
  let ci := if w0 == kLet && l.getD 2 0 == kCall then 3 else if w0 == kEval && l.getD 1 0 == kCall then 2 else 0
  ci != 0 && Nat.ble (ci + 2) q && (vref w).isSome && (canonP c 16 (wordOf w)).containsK 47 &&
    match c.prog.findK? (·.name == l.getD ci 0) with
    | some fn => changedB (sumOf c.tops fn.name) (q - (ci + 2)) || 
        ((lastVar fn.rvars (q - (ci + 2))).mapK fun v => bitB v.2.2.1 1).getD false
    | none => false

/-- (AGORA-2282, the translator's `__handed_deep`) Is the name `k` for a field,
    or one for a place in it, handed so inside a loop or a branch begun after it
    was bound? After the call A2 knows the name's loan less well, in the struct
    and no longer in which field, and where the ways meet again it has to be what
    it was: such a name is read step by step (`stepwise`), its loan of the whole
    struct from the start. -/
def handedDeepB (c : Ctx) (k : Nat) : Bool :=
  let kp := canonP c 16 (wordOf (varW k))
  (c.body.foldlK (fun (st : Bool × Bool × Nat) l =>
    if st.1 then st else
    let w0 := l.headD 0
    if !st.2.1 then (false, w0 == kLet && l.getD 2 0 == kUse && idOf (l.getD 1 0) == some k, 0)
    else if w0 == kScope || w0 == kIf || w0 == kLoop || w0 == kMatch || w0 == kForeach || w0 == kDefer then (false, true, st.2.2 + 1)
    else if w0 == kEnd then (false, true, st.2.2 - 1)
    else if st.2.2 == 0 then st
    else (l.zipIdx.anyK fun e => handsName c l e.2 e.1 && aboveB kp (canonP c 16 (wordOf e.1)), true, st.2.2)) (false, false, 0)).1

/-- The field that `readPath` has read last, read instead by `.fst` and `.snd`,
    a fresh variable a step but the first. -/
def stepwise (r : List (Nat × Rhs) × Nat) : M (List (Nat × Rhs) × Nat) :=
  match r.1 with
  | [(x, .field (b :: p) y)] => do
    let (pre, z) ← p.foldlM (fun (acc : List (Nat × Rhs) × Nat) b => do
      let z ← M.fresh
      pure (acc.1 ++ [(z, if b then .snd acc.2 else .fst acc.2)], z)) ([(x, if b then .snd y else .fst y)], x)
    pure (pre, z)
  | _ => pure r

/-- (AGORA-2252, the translator's `__undisturbed`) After the name `k` for a
    field is bound, does nothing but what it names change in the struct that
    holds the field? A loan in the term is of the field where the struct is the
    function's own (`loanP`, AGORA-2256), and a change of a field apart from it
    is no change of it; of anything else it is of the whole. -/
def undisturbedB (c : Ctx) (k : Nat) : Bool :=
  let kp := canonP c 16 (wordOf (varW k))
  let kr := rootOf (encB kp)
  let frozen := (kr.mapK (frozenB c)).getD false
  -- (where the struct is an element: what holds it)
  let hs := match kr with
    | some r => holdersB c 16 [r] [r] []
    | none => []
  -- (is the struct a local that owns it, a literal's, or a parameter that is
  -- changed or taken over: one whose fields the term lends one by one)
  let owner := hs.isEmpty && !frozen && match kr.bind (lastVar c.rvars) with
    | some (r, kd, fl, _) => kd == 0 || bitB fl 12 || (kd == 2 && c.body.anyK fun l =>
        l.headD 0 == kLet && l.getD 2 0 == kAgg && idOf (l.getD 1 0) == some r)
    | none => false
  let whole := (kr.mapK fun r => wordOf (varW r)).getD []
  let kl := if handedDeepB c k then whole else loanP c 16 (wordOf (varW k))
  let sep (a b : List Nat) : Bool := owner && !aboveB a b && !aboveB b a
  -- (the places that change, and every place of the struct that is lent, each
  -- with what the term lends it from)
  let rec go (after each apart : Bool) (chs lts : List (List Nat × List Nat)) : List (List W) → Bool
    | [] => (chs.isEmpty || !(each || frozen || apart)) && chs.allK fun x => lts.allK fun y =>
        aboveB x.1 y.1 || aboveB y.1 x.1 || sep x.2 y.2
    | l :: r =>
      let w0 := l.headD 0
      let w1 := l.getD 1 0
      let w2 := l.getD 2 0
      let n := l.length
      let isLet := w0 == kLet
      let each := each || (n == 3 && w0 == kForeach && (idOf w1).isSome && idOf w1 == kr)
      let after' := after || (n == 4 && isLet && w2 == kUse && idOf w1 == some k)
      let lends := isLet && match idOf w1 with
        | some y => !plainB c.cl.tyls 8 (tyD c.rvars y kEmpty)
        | none => true
      if !(after || lends) then go after' each apart chs lts r else
      let ci := if isLet && n ≥ 4 && w2 == kCall then some 3
        else if w0 == kEval && n ≥ 3 && w1 == kCall then some 2 else none
      let ind := (isLet && n ≥ 4 && w2 == kCallind) || (w0 == kEval && n ≥ 3 && w1 == kCallind)
      let first : Nat := if isLet then 2 else 1
      match l.zipIdx.foldlK (fun (acc : Option (Bool × List (List Nat × List Nat) × List (List Nat × List Nat))) (wq : W × Nat) =>
          let wk := wq.1; let q := wq.2
          match acc with
          | none => none
          | some (apart, chs, lts) =>
            if Nat.blt q first || (rootOf wk).isNone then acc else
            let p := canonP c 16 (wordOf wk)
            let pr := rootOf (encB p)
            let own := pr == kr
            if !own && !(pr.isSome && hs.anyK fun h => rootOf (encB h) == pr) then acc else
            let pl := if own then loanP c 16 (wordOf wk) else []
            let lts := if lends && own then (p, pl) :: lts else lts
            let apart := apart || (lends && !own && !meetsB hs p true)
            if !after then some (apart, chs, lts) else
            let same := aboveB kp p
            let chg := ind || (match ci with
              | some ci => Nat.ble (ci + 2) q && (changedB (sumOf c.tops (l.getD ci 0)) (q - (ci + 2)) ||
                  (match c.prog.findK? (·.name == l.getD ci 0) with
                    | some fn => (match lastVar fn.rvars (q - (ci + 2)) with
                        | some (_, _, fl, _) => bitB fl 1
                        | none => false)
                    | none => false))
              | none => false)
            if !own then
              (if (chg && !meetsB hs p false) || (q == 1 && w0 == kAssign && !meetsB hs p true) then none
               else some (apart, chs, lts)) else
            -- (a name handed on: a change of the whole struct, in the term)
            let pl := if chg && handsName c l q wk then whole else pl
            if chg && !same && !sep pl kl then none
            else if q == 1 && w0 == kAssign && !aboveB p kp && !same then none
            else some (apart, if chg then (p, pl) :: chs else chs, lts)) (some (apart, chs, lts)) with
      | none => false
      | some (apart, chs, lts) => go after' each apart chs lts r
  go false false false [] [] c.body

/-- (AGORA-2252, the translator's `__field_name`) Is variable `k` a name of the
    program's own, bound by `let y use vZ/f`, that owns nothing (no owning
    flag), for a field of type `ty` that owns: no number, no raw text, no
    slice, no closure, nothing with a destructor? -/
def fieldNameB (c : Ctx) (k : Nat) (ty : W) : Bool :=
  match lastVar c.rvars k with
  | some (_, kd, fl, kty) =>
    kd == 1 && !bitB fl 12 && kty == ty && !c.views.containsK k && !c.slo.containsK k && !c.slp.containsK k &&
      (wordOf ty).head? == some 37 && !prefixN sliceTyB (wordOf ty) && (c.cl.dtorF ty).isNone &&
      -- (of a type with something to release: numbers are copied, `rhsUse`)
      ((dropsOf c.cl.tyls ty).mapK fun d => (wordOf d).head? == some 49) == some true && readInPlaceB c k &&
      undisturbedB c k
  | none => false

/-- `use w …` (`rhsS`). -/
def rhsUse (c : Ctx) (w : W) (dest : Option Nat) (asg : Bool) : M (List (Nat × Rhs) × Rhs) :=
  if w == kC then
    match dest with
    | some d =>
      -- a literal into raw text: its own copy of the text; (AGORA-1243)
      -- the `let` of an immutable binding, the literal's static text, lent
      if (lastVar c.rvars d).mapK (·.2.2.2) == some kI8p then
        -- (AGORA-1187: and an arm's literal given to a join of literals)
        (if (!asg || litJoinB c.rvars c.body d || viewJoinB c.rvars c.body c.views d) && c.views.containsK d then
           pure ([], .slit [])
         else pure ([], .new .int))
      else pure ([], .expr .any)
    | none => pure ([], .expr .any)
  else if hasSlash w then
    -- (AGORA-1187) a number read out of a slice (`sliceNumR`)
    match sliceNumR c w with
    | some rv => pure ([], rv)
    | none =>
    -- (step 7) a field's value: a number, read through the pairs; a
    -- field that owns would move out of its struct, which A2 does only
    -- by `unpair` (the translator refuses it). (AGORA-1187) A nested
    -- place's too (`placeTy`), and the length of a field that is a slice
    -- of numbers, the struct's own buffer, lent through the pairs.
    let cs := wordOf w
    let sfx : List Nat := [47, 108, 101, 110, 103, 116, 104]
    let isLen := cs.length ≥ sfx.length && cs.drop (cs.length - sfx.length) == sfx
    let place := if isLen then encB (cs.take (cs.length - sfx.length)) else w
    -- (a field of its own named `length` is that field: the whole place
    -- first)
    match placeTy c w with
    | some ft =>
      -- (AGORA-2252: and so is a struct of one number, or an enum of bare
      -- variants; a struct of more is read and its copy's numbers are any)
      if intTy ft || tyOf c.cl ft == some .int then do
        let (pre, x) ← fieldTemp c w
        pure (pre, .expr (.var x))
      else if ((tyOf c.cl ft).mapK numsProdB).getD false then do
        let (pre, x) ← fieldTemp c w
        let r ← M.fresh
        let (np, nx) ← anyNumsS ((tyOf c.cl ft).getD .int)
        pure (pre ++ (r, .fst x) :: np, .var nx)
      else if !asg && (match dest with | some d => fieldNameB c d ft | none => false) then do
        let r ← fieldTemp c w
        let (pre, x) ← (if (dest.mapK (handedDeepB c)).getD false then stepwise r else pure r)
        pure (pre, .borrow x)
      else M.fail
    | none =>
    match placeTy c place with
    | some ft =>
      if isLen && hasSlash place && numSliceB c.cl (wordOf ft) then do
        let (pre, x) ← fieldTemp c place
        pure (pre, .expr (.len x))
      else M.fail
    | none => M.fail
  else match vref w with
    -- (AGORA-1639) a global set at start: a share of its own
    | none => do pure ([], ← M.lift (globAt c.cl w 0 c.tops))
    | some y =>
      -- (each variable's `v` line read once: a lookup is the kernel's
      -- dearest step here; the answers are `c.int`, `c.obj`, `c.kind`,
      -- `c.flags`, `c.ty` and `tyD`'s on it)
      match lastVar c.rvars y with
      | none => pure ([], .expr (.var (c.var y)))
      | some (_, ky0, fl0, ty0) =>
      -- (AGORA-2201) a name with an owner beside it, read into a binding: a
      -- borrow of it
      if !asg && (lookupN c.ow y).isSome then pure ([], .borrow (c.var y)) else
      if intTy ty0 then pure ([], .expr (.var (c.var y)))
      -- (AGORA-1187: a slice literal's temporary is an owned buffer,
      -- `sliceLits`)
      else if !c.slo.containsK y && !c.slp.containsK y && (tyOf c.cl ty0).isNone then M.fail
      else
        let dr := dest.bind (lastVar c.rvars)
        -- (AGORA-1644) a value of another type cast to a number (`# i x` of a
        -- handle, of a text): its address, which A2 has nothing of
        if (dr.mapK fun d => intTy d.2.2.2).getD false then pure ([], .expr .any) else
        let ky := some ky0
        let fy := flagsOf c y fl0
        let kd := dr.mapK (·.2.1)
        let fd := match dest with
          | some d => flagsOf c d (match dr with
            | some (_, _, fl, _) => fl
            | none => 0)
          | none => 0
        let ys := ty0 == kI8p
        let fy6 := !bitB fy 1 && !bitB fy 2
        -- (AGORA-1103) an `inout` parameter: no drop flag to hand over from
        let yio := ky == some 0 && bitB fy 1 && !bitB fy 2
        -- (AGORA-1644) a cursor over a struct of numbers and views alone is a
        -- value of its own: the views copied, and nothing of the source's
        -- changed by a store into it; so is a name's value read into a
        -- temporary: the name keeps its own
        if !asg && (kd == some 2 || kd == some 1 && bitB fd 0) && (ky == some 0 || ky == some 1) &&
            ((c.vl y).mapK viewStructB) == some true then do
          let (pre, x) ← viewCopyS ((c.vl y).getD .int) (c.var y)
          pure (pre, .var x)
        else
        -- (AGORA-1253: a cursor over a binding that holds a view is a copy
        -- of the view: there is no buffer of the binding's own to borrow)
        if !asg && dest.isSome && kd == some 1 && bitB fd 0 && (ky == some 0 || ky == some 1) &&
            !c.views.containsK y && !(match dest with | some d => movedOnB c d y | none => false) then
          pure ([], .borrow (c.var y))
        -- (AGORA-1644) raw text a parameter lends, copied to a temporary or a
        -- binding: a borrow of it (a view already: a copy of the view)
        else if !asg && ys && ky == some 0 && fy6 && !c.views.containsK y &&
            (match dest with | some d => !c.views.containsK d | none => false) then
          pure ([], .borrow (c.var y))
        -- (bound by `:`, a borrow of the parameter, as codegen builds it)
        else if !asg && dest.isSome && kd == some 1 && yio then
          pure ([], .borrow (c.var y))
        -- (given by `=` to an owner: the owner turned into a lend)
        else if asg && kd == some 1 && yio then M.fail
        -- (AGORA-1644) a struct of numbers alone given to one: numbers of the
        -- target's own, after a read of the value, whoever holds it; so is a
        -- name's value read into a temporary: the name keeps its own
        else if (asg || (kd == some 2 && (ky == some 0 || ky == some 1))) && !c.slo.containsK y && ((c.vl y).mapK numsProdB) == some true then do
          let r ← M.fresh
          let (pre, x) ← anyNumsS ((c.vl y).getD .int)
          pure ((r, .fst (c.var y)) :: pre, .var x)
        else if asg && ky == some 0 && fy6 && !ys && kd != some 0 then M.fail
        else if asg && ky == some 0 && fy6 && kd == some 0 && bitB fd 1 && !ys &&
            (match dr with
             | some (_, _, _, tyd) => ty0 == tyd
             | none => false) then
          -- (the parameter's type a Vec's: `.new` of its element type; a
          -- slice is not copied, `a copy of a … parameter`)
          match tyOf c.cl ty0 with
          | some (.vec el) => do
            let x ← M.fresh
            pure ([(x, .expr (.len (c.var y)))], .new el)
          | _ => M.fail
        -- (AGORA-1187) a join of literals given another one's value: a copy
        -- of a view of static text (`litJoinD`)
        else if asg && ys && (match dest with
            | some d => litJoinB c.rvars c.body d && litJoinB c.rvars c.body y
            | none => false) then pure ([], .var (c.var y))
        -- (AGORA-1187) a join of views given a view's value: a copy of the
        -- view (`viewJoinB`)
        else if asg && ys && c.views.containsK y && (match dest with
            | some d => viewJoinB c.rvars c.body c.views d
            | none => false) then pure ([], .var (c.var y))
        else if asg && ys then M.fail
        -- (AGORA-1253) a view binding of an owner's raw text: a view of it
        else if !asg && ys && (match dest with | some d => c.views.containsK d | none => false) &&
            !c.views.containsK y then pure ([], .view (c.var y))
        else pure ([], .var (c.var y))

/-- `scalar n ops…` (`rhsS`). -/
def rhsScalar (c : Ctx) (n : W) (ops : List W) : M (List (Nat × Rhs) × Rhs) :=
  if natOf n != some ops.length then M.fail
  else do
    -- (step 7: an operand may be a field, read into a temporary first)
    let (pre, es) ← operandsP c ops
    match es with
    | [] => pure (pre, .expr .any)
    | _ => pure (pre, .expr (.add .any (.lt (es.foldlK .add (.lit 0)) (.lit 0))))

/-- (AGORA-1573) Is `w`, what an `assign` stores into, a number of the
    function's: a variable of a number type, or an element of a slice of
    numbers (`__num_dst`)? -/
def numDstB (cl : CloTab) (rvs : VTab) (w : W) : Bool :=
  match vref w with
  | some x => (lastVar rvs x).isSome && numElB cl (wordOf (tyD rvs x kEmpty))
  | none => match rootOf w with
    | some y => slicePlaceB y w && w != lenW y && numSliceW cl (tyD rvs y kEmpty)
    | none => false

/-- (AGORA-1573) Does line `l` name the slice of numbers `b` only for its
    numbers (`slicePlaceB`, `__slice_num_read`): its length or an element
    read where a number goes (bound or given to one, computed with, handed
    to a call, or handed back), or an element given one? -/
def sliceNumLine (cl : CloTab) (rvs : VTab) (b : Nat) (l : List W) : Bool :=
  let ok : W → Bool := fun o => rootOf o != some b || slicePlaceB b o
  match l with
  | [w0, w] => (w0 == kRet || w0 == kRetnx) && slicePlaceB b w
  | w0 :: w1 :: r =>
    if w0 == kEval && w1 == kScalar then r.allK ok
    else if w0 == kEval && w1 == kCall then
      match r with
      | _ :: _ :: ops => ops.allK ok
      | _ => false
    else if w0 != kLet && w0 != kAssign then false
    else (w0 == kLet || numDstB cl rvs w1) && match r with
      | k2 :: _ :: o :: os => (k2 == kScalar && (o :: os).allK ok) || (w0 == kLet && k2 == kCall && os.allK ok)
      | [k2, w] => k2 == kUse && ok w && (w0 == kAssign || match idOf w1 with
          | some x => (lastVar rvs x).isSome && numElB cl (wordOf (tyD rvs x kEmpty))
          | none => false)
      | _ => false
  | _ => false

/-- (AGORA-1304) Do type `t`'s drops start `1` (it has something to
    release; its last `ty` line's, none without one)? -/
def releasesB (tyls : List (List W)) (t : W) : Bool :=
  match dropsOf tyls t with
  | some d => (wordOf d).head? == some 49
  | none => false

/-- (AGORA-1326) A call statement's callee and arguments:
    `eval call f n ops…` or `let j call f n ops…`. -/
def callOpsOf : List W → Option (W × List W)
  | kEval :: kCall :: f :: _ :: ops => some (f, ops)
  | kLet :: _ :: kCall :: f :: _ :: ops => some (f, ops)
  | _ => none

/-- (AGORA-1326) How the program's function `f` takes its argument `j`:
    `some true` taken over (a `sink`, declared or by the walk's summary and
    not `inout`: `sinkParamB`'s answer, the translator's `__vflags` bit 4),
    `some false` lent (neither `sink` nor `inout`), none for an `inout`
    one, or one past its parameters. Of a function not in the program its
    summary says what it takes over (a `sink`, a value it keeps) and by its
    silence, or where it has none, what it only reads or changes in place. -/
def argTakenB (prog : List CoreFn) (tops : List (List W)) (f : W) (j : Nat) : Option Bool :=
  match prog.findK? (·.name == f) with
  | some cf =>
    if j < cf.np then
      let fl := match lastVar cf.rvars j with
        | some (_, _, x, _) => x
        | none => 0
      if bitB fl 2 || (sinkP (sumOf tops cf.name) j && !bitB fl 1) then some true
      else if bitB fl 1 then none else some false
    else none
  | none => some (sinkP (sumOf tops f) j)

/-- (AGORA-1326) The number of arguments of call statement `l` that name
    variable `k`, when each is the whole variable (`vk`, no field path)
    handed to a parameter of the program's function taken over (`want`) or
    lent (`!want`); none when another word names `k` or `l` is no call. -/
def argsOfN (prog : List CoreFn) (tops : List (List W)) (k : Nat) (want : Bool) (l : List W) : Option Nat :=
  match callOpsOf l with
  | some (f, ops) =>
    let rec go : Nat → List W → Nat → Option Nat
      | _, [], n => some n
      | i, o :: r, n =>
        if rootOf o == some k then
          if vref o == some k && argTakenB prog tops f i == some want then go (i + 1) r (n + 1)
          else none
        else go (i + 1) r n
    go 0 ops 0
  | none => none

/-- (the translator's `__moves_whole`) Does statement `l` move variable `k`
    whole, and name it nowhere else: into another binding (`let j use vk`,
    `assign vj use vk`; not a `: ~` cursor `j`, which borrows it), into a
    literal (`let j agg T 1 vk`), or (AGORA-1644) back to the caller
    (`ret vk`)? -/
def movesWholeB (rvars : VTab) (k : Nat) (l : List W) : Bool :=
  match l with
  | [w0, w1] => (w0 == kRet || w0 == kRetnx) && vref w1 == some k
  | [w0, w1, w2, w3] =>
    -- (…but not a `: ~` cursor bound to it, `let j use vk` of a named
    -- mutable `j`: a borrow of it, as `rhsS` binds one, the option left whole)
    let cur := w0 == kLet &&
      (match idOf w1 with
       | some j => (match lastVar rvars j with
         | some (_, kd, fd, _) => kd == 1 && bitB fd 0
         | none => false)
       | none => false) &&
      (match lastVar rvars k with
       | some (_, kk, _, _) => kk == 0 || kk == 1
       | none => false)
    (w0 == kLet || w0 == kAssign) && w2 == kUse && vref w3 == some k && !cur
  | w0 :: _ :: w2 :: _ :: n :: ops =>
    w0 == kLet && w2 == kAgg && match natOf n with
      | some m =>
        let os := (ops.take m).filterK fun w => rootOf w == some k
        os.length == 1 && os.allK fun w => vref w == some k
      | none => false
  | _ => false

/-- (the translator's `__call_lends`) Does the summary say that the result is
    lent? -/
def callLendsB (sm : Summary) : Bool :=
  (sm.val kRetlend).isSome || (sm.val kRetAlias).isSome || sm.val kRetBorrow == some [49]

/-- (AGORA-1644, the translator's `__enum_lent`) Does variable `k`, an option
    or a result, hold what a call lends, through bindings? Its payload is not
    the function's to move out. (A chain longer than the steps left: yes, so
    that nothing is moved out undecided.) -/
def enumLentB (tops : List (List W)) (body : List (List W)) : Nat → Nat → Bool
  | 0, _ => true
  | n + 1, k =>
    -- (its `let` by the word nurlc writes for `k`, a comparison a line; by
    -- the number each parses to only where there is none)
    let kw := idW k
    match (match body.findK? (fun l => match l with
        | w0 :: w1 :: _ :: _ :: _ => w1 == kw && w0 == kLet
        | _ => false) with
      | some l => some l
      | none => body.findK? fun l => match l with
        | w0 :: w1 :: _ :: _ :: _ => w0 == kLet && idOf w1 == some k
        | _ => false) with
    | some (_ :: _ :: h :: w :: _) =>
      if h == kCall then
        let sm : Summary := headNF (sumOf tops w)
        -- (AGORA-2030: or on some calls, an answer in an owner cell;
        -- AGORA-2104: or an answer that holds nothing on the others,
        -- json_obj_get's `None`: a lend, as the call's own result is)
        (callLendsB sm && (sm.val kRetost).isNone) ||
          (sm.val kRetdyn == some [49] && (sm.val kLkind).isSome)
      else h == kUse && (match vref w with
        | some z => enumLentB tops body n z
        | none => false)
    | _ => false

/-- (AGORA-1644, the translator's `__leaves`) Does the block the lines
    `ls` go on with leave the function, by a `ret` of its own, before its end?
    `d`: the blocks opened in it. -/
def leavesFnB : List (List W) → Nat → Bool
  | [], _ => false
  | l :: r, d => match l with
    | w :: _ =>
      if w == kScope || w == kIf || w == kLoop || w == kMatch || w == kForeach || w == kDefer then leavesFnB r (d + 1)
      else if w == kEnd then (match d with
        | 0 => false
        | d + 1 => leavesFnB r d)
      else if d == 0 && (w == kRet || w == kRetnx) then true
      else leavesFnB r d
    | [] => leavesFnB r d

/-- (AGORA-2267, the translator's `__text_cell`) Does `fn` answer with raw text
    of its own on some calls and with its parameters' on others, through an
    owner cell (`dynCellB`)? Its result is a view, of the cell's buffer or of
    them. -/
def textCellB (sm : Summary) (fn : CoreFn) : Bool :=
  fn.ret == kI8p && !startsB fn.name closureB && sm.val kRetdyn == some [49] && (sm.val kRetost).isSome &&
    (sm.val kLkind).isSome && !borrowedB sm && !dynOwnedB sm

/-- (AGORA-1625) Is the result of `fn`, a function of the program's own, a slice
    of numbers (`__dc_slice`)? Through an owner cell the fresh answer's buffer
    goes into the cell, and the result is a view. -/
def dcSliceB (cl : CloTab) (fn : CoreFn) : Bool :=
  numSliceW cl fn.ret && !startsB fn.file stdlibB

/-- (AGORA-2030, the translator's `__dc_plain`) Is `t` a struct, an enum, an
    option or a result that owns something, made of numbers, raw text,
    `String`s, `Vec`s and such types: no handle, closure or destructor of the
    program's? -/
def dcPlainB (cl : CloTab) : Nat → W → Bool
  | 0, _ => false
  | f + 1, t =>
    if t == kString || t == kI8p || intTy t || startsW t vecTyB then true
    else
      let cs := wordOf t
      if prefixN optHeadB cs && cs.drop (cs.length - 2) == [32, 125] then
        let inner := optInner cs
        match resultSplitGo inner 0 0 0 with
        | none => dcPlainB cl f (encB inner)
        | some k => dcPlainB cl f (encB (inner.take k)) && dcPlainB cl f (encB (inner.drop (k + 2)))
      else cs.head? == some 37 && (cl.dtorF t).isNone && (match dropsOf cl.tyls t with
        | some d => let ds := wordOf d
          ds == [49, 99, 45, 45, 45, 45, 45, 45, 45, 45] || ds == [49, 99, 45, 45, 45, 45, 45, 108, 45, 45]
        | none => false)
example : [49, 99, 45, 45, 45, 45, 45, 45, 45, 45] = bytesOf "1c--------" ∧
    [49, 99, 45, 45, 45, 45, 45, 108, 45, 45] = bytesOf "1c-----l--" := by decide +kernel

/-- (AGORA-1286, the translator's `__dyncell_fn`) Does `fn` answer per call, a
    fresh owned value on some calls and a lend of its parameters on others
    (`retdyn`, `retost` and a lend key), with a `String`, a `Vec` or a slice of
    numbers? Its result is read through an owner cell its caller hands it
    (A2/DynCell.lean): parameter `np`, an option the callee fills with its fresh
    answer, the result a borrow of its payload or of the parameters `lkind`
    names. -/
def dynCellB (cl : CloTab) (sm : Summary) (fn : CoreFn) : Bool :=
  sm.val kRetdyn == some [49] && !startsB fn.name closureB && (sm.val kRetost).isSome &&
    (sm.val kLkind).isSome && !borrowedB sm && !dynOwnedB sm &&
    (dcSliceB cl fn || fn.ret == kString || startsW fn.ret vecTyB || dcPlainB cl 6 fn.ret)

/-- The type of an owner cell's payload. -/
def dcTy (cl : CloTab) (fn : CoreFn) : Option Ty :=
  if dcSliceB cl fn then some (.vec .int) else tyOf cl fn.ret

/-- `dynCellB` of the function a call names. -/
def dynCellCall (cl : CloTab) (prog : List CoreFn) (tops : List (List W)) (f : W) : Bool :=
  (sumOf tops f).val kRetdyn == some [49] && match prog.findK? (·.name == f) with
    | some q => dynCellB cl (sumOf tops f) q
    | none => false

/-- A literal's operands: `n op …`, from its count on. -/
def aggOps : List W → List W
  | n :: ops => ops.take ((natOf n).getD 0)
  | [] => []

/-- (AGORA-2030, the translator's `__lk_args`) What a call with operands `ops`
    is given of the function's variables, no numbers, that its result may lend
    (`lkind`, a digit each, 0 never). -/
def lkArgs (vs : VTab) (sm : Summary) (ops : List W) : List W :=
  let lk := (sm.val kLkind).getD []
  ops.zipIdx.filterMap fun (o, j) => match lk[j]?, rootOf o with
    | some d, some y => if d == 48 || intTy (tyD vs y kEmpty) then none else some (varW y)
    | _, _ => none

/-- (the translator's `__dc_lent`) Is `k` a parameter, a name a `let … use`
    chain gives one's value, a payload a `match` lends out of such a value, or
    what a call lends of such values (AGORA-2030), or a literal of such values that nurlc marks
    as holding its parts lent (`CORE_VF_AGGLEND`, 1024): an answer the function
    lends? `ds`: the variables found so, `k` among them if it is one; each is
    asked once, however many calls it is handed to. -/
def dcLentGo (tops : List (List W)) (vs : VTab) (np : Nat) (body : List (List W)) : Nat → Nat → List Nat → Option (List Nat)
  | 0, _, _ => none
  | f + 1, k, ds =>
    if ds.containsK k then some ds else
    if body.anyK fun l => match l with
      | w0 :: w1 :: _ => w0 == kAssign && w1 == varW k
      | _ => false then none else
    if k < np then some (k :: ds) else (match (body.filterMap fun l => match l with
        | w0 :: w1 :: w2 :: w3 :: rest =>
          if !(w0 == kLet && w1 == idW k) then none
          else if w2 == kUse || (w2 == kPayload && rest.length == 2) then (vref w3).mapK fun y => .inl [varW y]
          else if w2 == kAgg then
            if aggLendB vs k then some (.inl ((aggOps rest).filterK fun o =>
              !((vref o).any fun y => intTy (tyD vs y kEmpty)))) else none
          else if w2 == kCall && !rest.isEmpty then
            let sm := sumOf tops w3
            -- (AGORA-2267: raw text that no call of it hands over; of
            -- `nurl_str_cat` nurlc says both that and `ret_owned=str`)
            if sm.val kRetUnowned == some [49] && (sm.val kRetOwned).isNone && tyD vs k kEmpty == kI8p then some (.inr true)
            else if (sm.val kLkind).isSome && (sm.val kRetost).isNone &&
                (sm.val kRetdyn == some [49] || sm.val kRetBorrow == some [49] || (sm.val kRetlend).isSome)
            then some (.inl (lkArgs vs sm (aggOps rest))) else some (.inr false)
          else none
        | _ => none : List (List W ⊕ Bool)).getLast? with
      | some (.inl os) => os.foldlK (fun (acc : Option (List Nat)) o => match acc with
        | none => none
        | some ds => match vref o with
          | some y => dcLentGo tops vs np body f y ds
          | none => if (rootOf o).isNone then some ds else none) (some ds)
      | some (.inr b) => if b then some ds else none
      | none => none).mapK (k :: ·)

/-- `dcLentGo` of one variable. -/
def dcLent (tops : List (List W)) (vs : VTab) (np : Nat) (body : List (List W)) (f k : Nat) : Bool :=
  (dcLentGo tops vs np body f k []).isSome

/-- (the translator's `__dc_fresh`) Is variable `k` a fresh owned value, the one
    an owner cell takes: bound once and given no other value, by a call owned on
    every call, by a literal that takes over what it is given, or (AGORA-1625)
    from a temporary that is one? -/
def dcFresh (tops : List (List W)) (vs : VTab) (np : Nat) (body : List (List W)) : Nat → Nat → Bool
  | 0, _ => false
  | f + 1, k =>
    let kd (x : Nat) : Option Nat := (lastVar vs x).mapK (·.2.1)
    !(body.anyK fun l => match l with
      | w0 :: w1 :: _ => w0 == kAssign && w1 == varW k
      | _ => false) &&
    match body.filterK (fun l => match l with
        | w0 :: w1 :: _ :: _ => w0 == kLet && w1 == idW k
        | _ => false) with
    | [_ :: _ :: w2 :: more] =>
      if w2 == kAgg then !aggLendB vs k && (aggOps (more.drop 1)).allK fun o => match vref o with
        | some y => intTy (tyD vs y kEmpty) || !dcLent tops vs np body f y
        | none => true
      else if w2 == kCall then (match more with
        | g :: _ => let sm := sumOf tops g
          dynOwnedB sm && !borrowedB sm && sm.val kRetdyn != some [49]
        | [] => false)
      else w2 == kUse && (match more with
        | [w3] => (match vref w3 with
          | some y => y != k && kd y == some 2 && kd k == some 1 && dcFresh tops vs np body f y
          | none => false)
        | _ => false)
    | _ => false

/-- (AGORA-1625, the translator's `__dc_passed`) Does the body do nothing with
    temporary `x`, a call's answer, but hand it back? (AGORA-2030: one that
    lends nothing but what the function is lent itself.) -/
def dcPassedB (tops : List (List W)) (vs : VTab) (np : Nat) (body : List (List W)) (x : Nat) : Bool :=
  (lastVar vs x).mapK (·.2.1) == some 2 &&
  (body.allK fun l => match l with
    | w0 :: w1 :: w2 :: g :: ops => !(w0 == kLet && w1 == idW x && w2 == kCall) ||
        (lkArgs vs (sumOf tops g) (aggOps ops)).allK fun o => match vref o with
          | some y => dcLent tops vs np body (body.length + 1) y
          | none => true
    | _ => true) &&
  (body.allK fun l => !((l.drop 1).anyK fun w => rootOf w == some x) || match l with
    | [w0, w] => (w0 == kRet || w0 == kRetnx) && w == varW x
    | _ => false) &&
  body.anyK fun l => (l.drop 1).anyK fun w => rootOf w == some x

/-- `payloadTakenB`'s walk: none where no line names `k`; else whether the
    last line that does takes it over, and every one before it lends it whole
    to a call, or takes it over in a block that then leaves the function, or
    names only what its fields hold. -/
def takenWalkB (prog : List CoreFn) (tops : List (List W)) (rvars : VTab) (k : Nat) : List (List W) → Option Bool
  | [] => none
  | l :: r =>
    let t := takenWalkB prog tops rvars k r
    if (match l with
        | w0 :: w1 :: _ => w0 == kDrop && idOf w1 == some k
        | _ => false) || (mayNameB k l && l.anyK (fun w => rootOf w == some k)) then
      match t with
      | none => some (movesWholeB rvars k l || argsOfN prog tops k true l == some 1)
      | some false => some false
      | some true => some ((match argsOfN prog tops k false l with
          | some n => n ≥ 1
          | none => false) ||
        ((movesWholeB rvars k l || argsOfN prog tops k true l == some 1) && leavesFnB r 0) ||
        (l.head? != some kDrop && l.allK fun w => rootOf w != some k || (vref w).isNone))
    else t

/-- (AGORA-1304, the translator's `__payload_taken`) Is variable `k`, of a
    type that has something to release (`releasesB`), taken over whole by
    the last statement naming it (a word `v<k>` or `v<k>/…`, or `drop k`): a
    move (`movesWholeB`), or (AGORA-1326) a call handing it whole, once, to a
    parameter taken over (a `sink`); and is every statement before it but
    the `let` that binds it a call lending it whole (`argsOfN`)? nurlc moves
    such a payload out of its enum (its own slot, its drop flag set down
    there), A2's match by value. (AGORA-1644) One of the statements before the
    last may take it over too, where its block then leaves the function
    (`leavesFnB`): `( zip_close za ) ^ …`; and one may read its fields. -/
def payloadTakenB (prog : List CoreFn) (tops : List (List W)) (tyls : List (List W))
    (rvars : VTab) (body : List (List W)) (k : Nat) : Bool :=
  releasesB tyls (tyD rvars k kEmpty) &&
  -- (the lines that name `k` alone, first: where each before the last lends it,
  -- as nearly always, no walk is made)
  let named := body.filterK fun l =>
    (match l with
     | w0 :: w1 :: _ => w0 == kDrop && idOf w1 == some k
     | _ => false) || (mayNameB k l && l.anyK fun w => rootOf w == some k)
  match named.reverseK with
  | l :: before => (movesWholeB rvars k l || argsOfN prog tops k true l == some 1) &&
      (before.allK (fun b => match argsOfN prog tops k false b with
        | some n => n ≥ 1
        | none => false) || takenWalkB prog tops rvars k body == some true)
  | [] => false

/-- (AGORA-2201) What `assign vX use vZ` gives a name that holds a borrow on
    some paths and a value of its own on others, by Z's `let` (the
    translator's `__own_given`): `some false` a borrow (a parameter only read,
    or a payload a match lends: of a parameter, of an option or a result a
    call lent, or read in place), `some true` a value of the function's own (a
    temporary or a binding with a drop flag, 4096, made by a literal or by a
    call that lends nothing; a payload taken out of an enum of its own). -/
def ownMade (c : Ctx) (z : Nat) : Option Bool :=
  match lastVar c.rvars z with
  | none => none
  | some (_, kz, fz, _) =>
    if kz == 0 then (if bitB (c.flags z) 1 || bitB (c.flags z) 2 then none else some false)
    else if !(kz == 1 || kz == 2) then none
    else
      let zw := idW z
      match c.body.findK? (fun l => match l with
          | w0 :: w1 :: _ :: _ => w1 == zw && w0 == kLet
          | _ => false) with
      | some (_ :: _ :: h :: ws) =>
        if h == kPayload then
          match ws with
          | [w, vn, i] => (vref w).bind fun o =>
            if !(i == kZero && (vn == kT || vn == kF && isResultB (wordOf (tyD c.rvars o kEmpty)))) then none
            else if o < c.np || !payloadTakenB c.prog c.tops c.cl.tyls c.rvars c.body z then some false
            else some (!enumLentB c.tops c.body 8 o)
          | _ => none
        else if !(kz == 2 || bitB fz 12) then none
        else if h == kAgg then some true
        else if h == kCall then
          match ws with
          | f :: _ =>
            let sm : Summary := headNF (sumOf c.tops f)
            if callLendsB sm || sm.val kRetdyn == some [49] then none else some true
          | [] => none
        else none
      | _ => none

/-- …and a binding of a temporary such a call or literal made. -/
def ownGiven (c : Ctx) (z : Nat) : Option Bool :=
  match ownMade c z with
  | some b => some b
  | none =>
    match lastVar c.rvars z with
    | some (_, 1, fz, _) =>
      if !bitB fz 12 then none else
      let zw := idW z
      match c.body.findK? (fun l => match l with
          | w0 :: w1 :: _ :: _ => w1 == zw && w0 == kLet
          | _ => false) with
      | some (_ :: _ :: h :: w :: _) =>
        if h == kUse then (vref w).bind fun y =>
          if c.kind y == some 2 && ownMade c y == some true then some true else none
        else none
      | _ => none
    | _ => none

/-- (AGORA-2233, the translator's `__join_lent`) Is `z`, a payload of a parameter's
    option or result, given to a join of a type that owns, with no owner beside
    it? The join would own on some paths what it borrows on this one. -/
def joinLentB (c : Ctx) (z : Nat) : Bool :=
  c.body.anyK fun l => match l with
    | [w0, w1, w2, w3] => w3 == varW z && w0 == kAssign && w2 == kUse && (match vref w1 with
        | some y => c.kind y == some 2 && releasesB c.cl.tyls (tyD c.rvars y kEmpty) && (lookupN c.ow y).isNone
        | none => false)
    | _ => false

/-- (AGORA-2201, the translator's `__own_lent`) Is `z` a borrow given to a
    name with an owner beside it? (A join that shares that owner is one.) -/
def ownLent (c : Ctx) (z : Nat) : Bool :=
  !c.ow.isEmpty && ((lookupN c.ow z).isSome || c.body.anyK (fun l => match l with
    | [w0, w1, w2, w3] => w3 == varW z && w0 == kAssign && w2 == kUse &&
        (match vref w1 with | some x => (lookupN c.ow x).isSome | none => false)
    | _ => false) && ownGiven c z == some false)

/-- (AGORA-1187, the translator's `__payload_lent`) Is variable `k` an
    option's or a result's payload a match lends: bound by `let k payload vY
    T 0` (its first such `let`), and not taken out of its enum
    (`payloadTakenB`), which only a local's may be, no parameter's (`np` of
    them)? -/
def payloadLentB (np : Nat) (prog : List CoreFn) (tops : List (List W)) (tyls : List (List W))
    (rvars : VTab) (body : List (List W)) (k : Nat) : Bool :=
  match body.findK? (fun l => match l with
      | [w0, w1, w2, _, _, _] => w0 == kLet && idOf w1 == some k && w2 == kPayload
      | _ => false) with
  | some [_, _, _, w3, w4, w5] =>
    w4 == kT && w5 == kZero && match vref w3 with
      | some y => y < np || !payloadTakenB prog tops tyls rvars body k
      | none => false
  | _ => false

/-- (AGORA-1187, the translator's `__unnamed`) Is variable `k` named by no
    statement but the `let` that binds it: no word `v<k>` or `v<k>/…`, and
    no `drop k`? (Each by the number its word parses to: `v01` names
    variable 1.) -/
def payloadNoneB (rvars : VTab) (body : List (List W)) (k : Nat) : Bool :=
  body.allK fun l =>
    (match l with
     | w0 :: w1 :: _ => !(w0 == kDrop && idOf w1 == some k)
     | _ => true) &&
    -- (AGORA-1299) …but an option's `None` made of it, `let y agg F 1 vk`
    -- of an option `y` (an early return `\` of a `None`): that `None` is
    -- made of a temporary, its payload not read (`rhsAgg`'s `F`), so the
    -- words from the seventh on are asked
    (match l with
     | w0 :: w1 :: w2 :: w3 :: w4 :: w5 :: rest =>
       if w0 == kLet && w2 == kAgg && w3 == kF && w4 == kOne && vref w5 == some k &&
           (match idOf w1 with
            | some y =>
              let cs := wordOf (tyD rvars y kEmpty)
              prefixN optHeadB cs && prefixN optTailRevB cs.reverseK && !isResultB cs
            | none => false) then
         rest.allK fun w => rootOf w != some k
       else l.allK fun w => rootOf w != some k
     | _ => l.allK fun w => rootOf w != some k)

/-- (AGORA-1299, the translator's `__none_pay`) Is variable `k`, of no
    type (`""`), the `F` side's payload of what `\` hands back early: bound
    by `let k payload vY F 0` of a result `vY` (its error), or of an option
    `vY` and named nowhere else but in an option's `None` made of it
    (`payloadNoneB`)? `rhsPayload` binds it to that side (`.getl`), whose
    type is `vY`'s to say, so its own is not asked. -/
def nonePayB (rvars : VTab) (body : List (List W)) (k : Nat) : Bool :=
  let side : List W → Option Bool := fun l => match l with
    | [w0, w1, w2, w3, w4, w5] =>
      if w0 == kLet && idOf w1 == some k && w2 == kPayload && w4 == kF && w5 == kZero then
        match vref w3 with
        | some y =>
          let cs := wordOf (tyD rvars y kEmpty)
          if isResultB cs then some true
          else if prefixN optHeadB cs && prefixN optTailRevB cs.reverseK then some false
          else none
        | none => none
      else none
    | _ => none
  (body.anyK fun l => side l == some true) ||
    ((body.anyK fun l => side l == some false) && payloadNoneB rvars body k)

/-- `payload w vn z …` (`rhsS`): an option's payload where its `T` arm
    matched (`vn` is `T`), a result's error (`F`), or a data enum's
    payload in the arm of its variant `vn`. -/
def rhsPayload (c : Ctx) (w vn z : W) (dest : Option Nat) : M (List (Nat × Rhs) × Rhs) :=
  -- (AGORA-1317) a payload of an enum whose variants carry numbers alone
  -- (`plainVars`), a variant's own: a number the model does not track
  match (vref w).bind (fun y => enumVarsOfPlain c.cl.tyls (tyD c.rvars y kEmpty)) with
  | some vs =>
    match indexOfW (vs.mapK (·.1)) vn, natOf z with
    | some v, some fj => if fj < ((vs.getD v (0, [])).2).length then pure ([], .expr .any) else M.fail
    | _, _ => M.fail
  | none =>
  -- (AGORA-1187) by the variable's type first, as the translator
  -- dispatches: a data enum's variant named `T` or `F` is its own
  if (match vref w with
      | some y => (enumVars c.cl.tyls (tyD c.rvars y kEmpty)).isSome
      | none => false) then
    -- (AGORA-1187) a data enum's payload, in the arm of its variant: lent
    -- from the tag chain of the innermost match of the variable (`getl` of
    -- v_k, the last variant `getr` of v(n-2)), a value of several through
    -- the pairs (`fst`, `snd`)
    match vref w with
    | none => M.fail
    | some y =>
      match enumVars c.cl.tyls (tyD c.rvars y kEmpty), natOf z, (c.mch.findK? (·.1 == y)).mapK (·.2) with
      | some vs, some fj, some (ch, arm) =>
        match indexOfW (vs.mapK (·.1)) vn with
        | none => M.fail
        | some v =>
          -- (the arm being walked is variant v's: a payload of another
          -- variant, or one read in the default arm, is refused, as the
          -- translator refuses it; its projection would panic in A2 where
          -- the program reads another variant's bytes)
          if arm != some v then M.fail else
          let nv := vs.length
          let nf := ((vs.getD v (0, [])).2).length
          if fj ≥ nf then M.fail else
          let kk := if v < nv - 1 then v else nv - 2
          let vk := ch.getD kk 0
          let base : Rhs := if v < nv - 1 then .getl vk else .getr vk
          if nf == 1 then pure ([], base) else do
            let x ← M.fresh
            let last := fj == nf - 1
            let (pre, x') ← sndChain (if last then fj - 1 else fj) x
            pure ((x, base) :: pre, if last then .snd x' else .fst x')
      | _, _, _ => M.fail
  else if vn == kT then
    -- (step 7) an option's payload where its `T` arm matched, lent;
    -- (AGORA-1304) a buffer the arm moves out whole, of an enum a local
    -- binding holds, taken (`payloadTakenB`, the translator's
    -- `__payload_taken`): A2's match by value
    if z == kZero then M.lift ((vref w).bind fun y =>
      if c.np ≤ y && (match dest with | some d => !(c.dc && dcLent c.tops c.rvars c.np c.body (c.body.length + 1) d) && payloadTakenB c.prog c.tops c.cl.tyls c.rvars c.body d | none => false)
      then (if enumLentB c.tops c.body 8 y then
          (if dest.any (ownLent c) then some ([], .getr (c.var y)) else none) else some ([], .taker (c.var y)))
      else if y < c.np && dest.any (joinLentB c) then none
      else some ([], .getr (c.var y))) else M.fail
  else if vn == kF then
    -- (step 10) a result's error, its first variant's payload, lent (in
    -- any program since AGORA-1187, as the translator reads it), or taken
    -- out of a local binding's, as a `T` arm's is (`.takel`)
    if z == kZero then
      match vref w with
      | some y =>
        let cs := wordOf (tyD c.rvars y kEmpty)
        if isResultB cs then
          if c.np ≤ y && (match dest with | some d => !(c.dc && dcLent c.tops c.rvars c.np c.body (c.body.length + 1) d) && payloadTakenB c.prog c.tops c.cl.tyls c.rvars c.body d | none => false)
          then (if enumLentB c.tops c.body 8 y then
              (if dest.any (ownLent c) then pure ([], .getl (c.var y)) else M.fail) else pure ([], .takel (c.var y)))
          else if y < c.np && dest.any (joinLentB c) then M.fail
          else pure ([], .getl (c.var y))
        -- (AGORA-1187) an option's `None` arm: no value, but nurlc binds
        -- its `_` to the payload's slot, named nowhere else (`payloadNoneB`):
        -- the `None` side, a number, lent (the translator's same rule)
        else if prefixN optHeadB cs && prefixN optTailRevB cs.reverseK &&
            (match dest with | some d => payloadNoneB c.rvars c.body d | none => false) then
          pure ([], .getl (c.var y))
        else M.fail
      | none => M.fail
    else M.fail
  else M.fail

/-- An rvalue of the subset as A2's right-hand side (`__rhs`), bound to
    `dest` (`none`: no variable), with the bindings it needs made first
    (`pre`). `asg`: the store of an `assign`. A buffer or a view moves
    (`.var`), or is borrowed by a cursor (`: ~` of a binding or a
    parameter, `.borrow`); raw text bound from a literal is a copy of its
    own (`.new .int`); a borrowed `Vec` parameter assigned to an `inout`
    one is copied (its length read, then `.new` of its element type).
    Step 7: a number field's value is read through the pairs (`fieldTemp`);
    a struct's literal is its operands nested in pairs (the inner ones bound
    first), one of one field its operand's value; an option's literal is
    `.inl` of a temporary (`F`) or `.inr` of its payload (`T`), into a
    variable of an option type; `payload v T 0` is `.getr`. Step 8: a
    literal of one operand into a variable of a destructor type is the pair
    of the operand and a padding temporary (`dtorU`). Refused as the
    translator refuses them: an owner given a borrowed parameter's value,
    an owner given an `inout` parameter's value (bound by `:`, the local
    is a borrow of it, AGORA-1103), raw text assigned from another binding, a field that is no number moved
    or copied, a literal given no variable, a struct's literal of no
    operand.
    Each kind is a definition of its own (`rhsNone`, `rhsUse`,
    `rhsScalar`, `rhsPayload`): the kernel puts the arguments into the
    whole of a definition it unfolds. -/
def rhsS (c : Ctx) (ws : List W) (dest : Option Nat) (asg : Bool) :
    M (List (Nat × Rhs) × Rhs) :=
  match ws with
  | [] => M.fail
  | h :: t =>
    if h == kNone then rhsNone c dest
    else if h == kUse then
      match t with
      | w :: _ => rhsUse c w dest asg
      | [] => M.fail
    else if h == kScalar then
      match t with
      | n :: ops => rhsScalar c n ops
      | [] => M.fail
    else if h == kPayload then
      match t with
      | w :: vn :: z :: _ => rhsPayload c w vn z dest
      | _ => M.fail
    else M.fail


/-- An argument's A2 type where it is read (`__rd_ty`): a field's (`__flean`)
    or the variable's (`__vlean`). -/
def rdTy (c : Ctx) (op : W) : Option Ty :=
  if hasSlash op then if (sliceLenAt c op).isSome || (sliceFieldNumAt c op).isSome then some .int else (fieldAt c.cl c.rvars op).bind fun r => fieldTy r.2.2.2.1 r.2.1 r.2.2.1
  else (vref op).bind c.vl

/-- (AGORA-1677, the translator's `__num_place`) Is `op` a place, not a
    slice's length or element, that holds a number? -/
def numPlaceB (c : Ctx) (op : W) : Bool :=
  hasSlash op && (sliceNumR c op).isNone && rdTy c op == some .int

/-- (AGORA-1677, the translator's `__num_field`) A struct's field that holds a
    number, read out through the pairs into a temporary. -/
def numFieldS (c : Ctx) (op : W) : M (List (Nat × Rhs) × Nat) := do
  if rdTy c op == some .int then fieldTemp c op else M.fail

/-- AGORA-1101: is field `j` of the struct variable `d` raw text
    (`i8*` on its type's `ty` line, `__sfields` / `__fty`)? -/
def rawFieldAt (c : Ctx) (d : Nat) (j : Nat) : Bool :=
  match fieldsOf c.cl.tyls (tyD c.rvars d kEmpty) with
  | some fs => match fs[j]? with
    | some (_, ft) => ft == kI8p
    | none => false
  | none => false

/-- (AGORA-1317, the translator's `__scalar_payload`) Are the `n` payload
    operands of a variant literal (the first `n` of `more`) each a constant
    or a variable of a number type, read by no path? -/
def scalarPayloadB (rvars : VTab) (n : W) (more : List W) : Bool :=
  match natOf n with
  | some k => k ≤ more.length && (more.take k).allK fun o =>
      o == kC || (match vref o with
        | some y => intTy (tyD rvars y kEmpty)
        | none => false)
  | none => false

/-- A literal given a variable (`__rhs`'s `agg`, step 7): an option's
    (`T`/`F`, of a variable of an option type) or a struct's (`-`), with
    the copies nurlc makes of its operands (`fieldVarS`, AGORA-1009). -/
def aggInS (c : Ctx) (w1 : W) (rest : List W) (dest : Option Nat) :
    M (List (Nat × Rhs) × Rhs × List (Nat × Rhs × Stmt)) :=
  -- (step 7) a literal, given a variable: an option's (`T`/`F`, of a
  -- variable of an option type) or a struct's (`-`)
  match dest with
  | none => M.fail
  | some d =>
    -- (AGORA-1187) a slice literal of numbers (`sliceLits`): a fresh
    -- buffer, each element pushed in order, moved into the literal's
    -- temporary; one literal temporary for its constants
    if c.slo.containsK d then
      match rest with
      | n :: ops =>
        match natOf n with
        | some k => if ops.length < k then M.fail else do
          let cv ← M.fresh
          let ops := ops.take k
          let lt ← if ops.anyK (· == kC) then M.litTemp else pure 0
          let ys ← ops.mapM fun o => if o == kC then pure lt else
            match vref o with
            | some v => pure (c.var v)
            | none => M.fail
          let el ← M.lift (sliceElTy c.cl (tyD c.rvars d kEmpty))
          pure ([], .var cv, [(cv, .new el, ys.foldrK (fun y acc => seqS (.push cv y) acc) .skip)])
        | none => M.fail
      | [] => M.fail
    else
    -- (AGORA-1187) by the variable's type first, as the translator
    -- dispatches: a data enum's variant named `T` or `F` is its own,
    -- not an option's
    if (enumVars c.cl.tyls (tyD c.rvars d kEmpty)).isSome then
      -- (a struct literal's `-` is no variant of a data enum)
      if w1 == kDash then M.fail else
      -- (AGORA-1187) a data enum's variant: its payload (a number for none,
      -- its value, or its values nested in pairs to the right), then `inl`
      -- into the variants after it, then an `inr` past each variant before
      -- it (`__rhs`'s); a recursive enum's (`fold`) is refused, stricter
      match enumVars c.cl.tyls (tyD c.rvars d kEmpty), c.ty d with
      | some vs, some whole =>
        match indexOfW (vs.mapK (·.1)) w1, sumParts (vs.length - 1) whole, rest with
        | some v, some ps, n :: ops =>
          let nv := vs.length
          let nf := ((vs.getD v (0, [])).2).length
          if natOf n != some nf || ops.length < nf then M.fail else do
          let vcs ← (ops.take nf).mapM (fun op => if op == kC then do
              let lt ← M.litTemp
              pure (lt, [])
            else fieldVarS c d op)
          let vals := vcs.mapK (·.1)
          let (pre0, pv) ← (match vals.reverseK with
            | [] => do
              let lt ← M.litTemp
              pure ([], lt)
            | last :: initRev => initRev.foldlM (fun (acc : List (Nat × Rhs) × Nat) x => do
                let y ← M.fresh
                pure (acc.1 ++ [(y, Rhs.pair x acc.2)], y)) ([], last))
          let sAt : Nat → Ty := fun q => sumR (ps.drop q)
          let rhs0 : Rhs := if v < nv - 1 then .inl pv (sAt (v + 1)) else .inr (ps.getD (v - 1) .int) pv
          let lo := if v < nv - 1 then v else v - 1
          let (pre1, rhs) ← (List.range lo).reverse.foldlM (fun (acc : List (Nat × Rhs) × Rhs) q => do
              let y ← M.fresh
              pure (acc.1 ++ [(y, acc.2)], Rhs.inr (ps.getD q .int) y)) ([], rhs0)
          pure (pre0 ++ pre1, rhs, (vcs.mapK (·.2)).flatten)
        | _, _, _ => M.fail
      | _, _ => M.fail
    else
      -- (AGORA-1187) a result's literal: `sum E T`, its error (`F`) the
      -- first variant and its value (`T`) the second, each with its payload
      -- (read by the type first: with an integer E it would read like an
      -- option's, whose None has no payload)
      if (w1 == kT || w1 == kF) && isResultB (wordOf (tyD c.rvars d kEmpty)) then
        match c.ty d, rest with
        | some (.sum le la), _ :: op :: _ => do
          let (x, cp) ← (if op == kC then do
              let lt ← M.litTemp
              pure (lt, [])
            else fieldVarS c d op)
          pure ([], (if w1 == kF then .inl x la else .inr le x), cp)
        | _, _ => M.fail
      else if w1 == kT || w1 == kF then
        match c.ty d with
        | some (.sum .int pay) =>
          if w1 == kF then do
            let lt ← M.litTemp
            pure ([], .inl lt pay, [])
          else match rest with
            | _ :: op :: _ =>
              if op == kC then do
                let lt ← M.litTemp
                pure ([], .inr .int lt, [])
              else do
                let (x, cp) ← fieldVarS c d op
                pure ([], .inr .int x, cp)
            | _ => M.fail
        | _ => M.fail
      else if w1 == kDash then
        match rest with
        | n :: ops =>
          match natOf n with
          | some 1 =>
            -- a struct of one field is its field's value (the translator
            -- reads the variable's type first, `__vty`: it has a `v` line)
            match ops with
            | op :: _ => if (lastVar c.rvars d).isNone then M.fail else
              -- (step 8) a destructor struct of one field: its field's
              -- value and the padding, a temporary of its own
              if (c.cl.dtorF (tyD c.rvars d kEmpty)).isSome then do
                -- (a borrowed parameter copied in as in any literal: `fieldVarS`)
                let (v, cp) ← (if op == kC then do
                    let lt ← M.litTemp
                    pure (lt, [])
                  else fieldVarS c d op)
                let lt ← M.litTemp
                pure ([], .pair v lt, cp)
              -- (AGORA-1101: a raw text field holds a view: of the text a view
              -- operand is, or of owned text through `.view`; a string literal
              -- is refused)
              else if rawFieldAt c d 0 then
                if op == kC then M.fail else do
                  let (x, cp) ← fieldVarS c d op
                  match rdTy c op with
                  -- (owned text only where it is a literal's: a fresh string
                  -- stored there is handed to nothing, nurlc's EG_FRESHSTR)
                  | some (.vec _) => if litTextB c op then pure ([], .view x, cp) else M.fail
                  | some _ => pure ([], .var x, cp)
                  | none => M.fail
              else if op == kC then pure ([], .expr .any, [])
              else match vref op with
                | some y => if c.int y then pure ([], .expr (.var (c.var y)), []) else do
                    let (x, cp) ← fieldVarS c d op
                    pure ([], .var x, cp)
                | none => M.fail
            | [] => M.fail
          | some k => if k < 2 then M.fail else do
            -- its fields nested in pairs to the right (`opsOk`: at least
            -- `k` operand words; the type's words follow them)
            -- (AGORA-1101: a raw text field takes a view of owned text,
            -- bound first; a string literal there is refused)
            let vcs ← ((ops.take k).zipIdx).mapM (fun (op, j) => if op == kC then
                (if rawFieldAt c d j then M.fail else do
                  let lt ← M.litTemp
                  pure (lt, [], []))
              else do
                -- (AGORA-1677: a number another struct's field holds, read
                -- out through its pairs)
                if !rawFieldAt c d j && numPlaceB c op then
                  let (fp, x) ← numFieldS c op
                  pure (x, [], fp)
                else
                let (x, cp) ← fieldVarS c d op
                if rawFieldAt c d j then
                  match rdTy c op with
                  | some (.vec _) => if !litTextB c op then M.fail else do
                    let y ← M.fresh
                    pure (y, cp, [(y, Rhs.view x)])
                  | some _ => pure (x, cp, [])
                  | none => M.fail
                else pure (x, cp, []))
            -- (AGORA-1644) the last fields a literal leaves out are zero:
            -- numbers of its own; any other left out is not translated
            let miss := match fieldsOf c.cl.tyls (tyD c.rvars d kEmpty) with
              | some fs => fs.drop k
              | none => []
            if !miss.allK (fun f => intTy f.2) then M.fail else do
            let pad ← miss.mapM fun _ => M.litTemp
            let vs := vcs.mapK (·.1) ++ pad
            match vs, vs.reverseK with
            | v0 :: _, last :: init => do
              let (pre, acc) ← pairUp init.dropLast last
              pure ((vcs.mapK (·.2.2)).flatten ++ pre, .pair v0 acc, (vcs.mapK (·.2.1)).flatten)
            | _, _ => M.fail
          | none => M.fail
        | [] => M.fail
      -- (AGORA-1187) a variant of an enum whose variants carry only numbers:
      -- A2's `.int`, its tag no part of the memory model
      -- (AGORA-1317) …and its payload, numbers too, each a constant or a
      -- variable of a number type read by no path (`scalarPayloadB`)
      else if scalarEnumB c.cl.tyls (tyD c.rvars d kEmpty) then
        match c.ty d, rest with
        | some .int, n :: more => if scalarPayloadB c.rvars n more then pure ([], .expr .any, []) else M.fail
        | _, _ => M.fail
      else M.fail

/-- (the translator's `__rhs`) A literal, `aggInS`'s; one of lent parts
    (`lentLitB`) as such. -/
def aggS (c : Ctx) (w1 : W) (rest : List W) (dest : Option Nat) :
    M (List (Nat × Rhs) × Rhs × List (Nat × Rhs × Stmt)) := do
  let r ← aggInS c w1 rest dest
  if (dest.mapK (lentLitB c)).getD false then
    pure (r.1.mapK (fun e => (e.1, lentRhs e.2)), lentRhs r.2.1, r.2.2)
  else pure r

/-- `rhsS`, a literal by `aggS`: the bindings first (`pre`), the right-hand
    side, and the copies bound around the statement (`wrapCopies`). -/
def rhsC (c : Ctx) (ws : List W) (dest : Option Nat) (asg : Bool) :
    M (List (Nat × Rhs) × Rhs × List (Nat × Rhs × Stmt)) :=
  match ws with
  | kAgg :: w1 :: rest => aggS c w1 rest dest
  | _ => do
    let (pre, rv) ← rhsS c ws dest asg
    pure (pre, rv, [])

/-- The copies around `st`, each `(.letv x r (.seq loop …))`, the first
    made outermost (`__stmts`'s `t.cpv`). -/
def wrapCopies (cps : List (Nat × Rhs × Stmt)) (st : Stmt) : Stmt :=
  cps.foldrK (fun q acc => match q.2.2 with
    | .skip => .letv q.1 q.2.1 acc
    | lp => .letv q.1 q.2.1 (.seq lp acc)) st

/-- (AGORA-2167, AGORA-2252) A change through a fresh borrow `b` of `x`
    (`editS`; a reserve's two, `.push` and `.trunc`), as one through `x`
    itself. -/
def selfEdit (x b : Nat) (k : Stmt) : Option Stmt :=
  match k with
  | .edit _ b1 op => if b == b1 then some (.edit true x op) else none
  | .letv n (.expr (.len b0)) (.seq (.edit _ b1 (.push c)) (.edit _ b2 (.trunc i))) =>
    if b == b0 && b == b1 && b == b2 then
      some (.letv n (.expr (.len x)) (.seq (.edit true x (.push c)) (.edit true x (.trunc i))))
    else none
  | _ => none

/-- (AGORA-1351) The changes of `x`'s elements in a statement, a push into it
    or one through a fresh borrow of it, as changes through the borrow `x`
    is: the name is read on after them. -/
def pushThru (x : Nat) : Stmt → Stmt
  | .push p y => if p == x then .edit true x (.push y) else .push p y
  | .letv b r k =>
    match (match r with
      | .borrow p => if p == x then selfEdit x b k else none
      | _ => none) with
    | some s => s
    | none => .letv b r (pushThru x k)
  | .letd b f r k => .letd b f r (pushThru x k)
  | .letcall b f as k => .letcall b f as (pushThru x k)
  | .callc b c j σ zs k => .callc b c j σ zs (pushThru x k)
  | .callcE b c j zs k => .callcE b c j zs (pushThru x k)
  | .letrec b f k => .letrec b f (pushThru x k)
  | .seq a b => .seq (pushThru x a) (pushThru x b)
  | .ite c a b => .ite c (pushThru x a) (pushThru x b)
  | .block a => .block (pushThru x a)
  | .loop a => .loop (pushThru x a)
  | .while c a => .while c (pushThru x a)
  | .unpair y a b k => .unpair y a b (pushThru x k)
  | .withLock a b k => .withLock a b (pushThru x k)
  | .withElem v i b k => .withElem v i b (pushThru x k)
  | .takeB a i b k => .takeB a i b (pushThru x k)
  | s => s

/-- (AGORA-1351) The rest `r` of a binding of `k` to `rv`: where that is a
    borrow (a payload a match lends, a cursor over another binding, a name
    for a field) of a `Vec` or a `String`, a change of its elements is one through a borrow (the translator's
    `__bound_lent`). Read off the binding, which is exact, and at the few
    that are one: a push that looked for its variable's `let` cost the kernel
    a walk of the function each. -/
def restOf (c : Ctx) (k : Nat) (rv : Rhs) (r : Stmt) : Stmt :=
  match rv with
  | .getl _ | .getr _ | .fst _ | .snd _ | .field _ _ | .borrow _ =>
    let ty := tyD c.rvars k kEmpty
    if startsW ty vecTyB || ty == kString then pushThru (c.var k) r else r
  | _ => r

/-- `let k r` (not a call's, a closure literal's or a closure call's: `go`),
    over the rest `r`: a `letd` for a destructor type (`dt`), the copies
    around it. (Out of `go`, which the kernel unfolds once a statement.) -/
def letS (c : Ctx) (ws : List W) (k : Nat) (dt : Option Nat) (r : Stmt) : M Stmt :=
  match ws with
  | kAgg :: w1 :: rest => do
    let (pre, rv, cps) ← aggS c w1 rest (some k)
    match dt with
    | some fi => pure (wrapCopies cps (wrapPre pre (.letd (c.var k) fi rv r)))
    | none => pure (wrapCopies cps (wrapPre pre (.letv (c.var k) rv r)))
  | _ => do
    let (pre, rv) ← rhsS c ws (some k) false
    match dt with
    | some fi => pure (wrapPre pre (.letd (c.var k) fi rv r))
    | none => pure (wrapPre pre (.letv (c.var k) rv (restOf c k rv r)))

/-- `assign y r` (AGORA-1009): a store, or a cursor given a value of its
    own (`sp`, `splitS`), whose rest of its list reads a fresh variable
    bound to it (the translator's SPLIT frame). What it makes before the
    rest (`asgPre`: the store's right-hand side, or the fresh variable) and
    its term over the rest (`asgTerm`: the rest is made as for a store, and
    the cursor's number in it renamed to the fresh variable's, so `go`
    recurses with its context unchanged: a context it changed would no
    longer be the fixed parameter it is, and cost every statement). -/
def asgPre (c : Ctx) (y : Nat) (more : List W) :
    M (List (Nat × Rhs) × Rhs × List (Nat × Rhs × Stmt) × Nat) :=
  match splitS c y more with
  | some _ => do
    let x2 ← M.fresh
    pure ([], .expr .any, [], x2)
  | none => do
    let (pre, rv, cps) ← rhsC c more (some y) true
    pure (pre, rv, cps, 0)

def asgTerm (c : Ctx) (y : Nat) (more : List W) (pre : List (Nat × Rhs)) (rv : Rhs)
    (cps : List (Nat × Rhs × Stmt)) (x2 : Nat) (r : Stmt) : Stmt :=
  match splitS c y more with
  | some tv =>
    -- (the rest, made with the cursor's own number, reads `x2` there)
    let yv := c.var y
    .letv x2 (.var (c.var tv)) (r.rename fun v => if v == yv then x2 else v)
  | none => wrapCopies cps (seqS (wrapPre pre (.assign (c.var y) rv)) r)

/-- `let k r` whose value is returned at once: a literal there is lent,
    never copied (`aggRet`). -/
def retRhs (c : Ctx) (ws : List W) (k : Nat) : M (List (Nat × Rhs) × Rhs × List (Nat × Rhs × Stmt)) :=
  rhsC c ws (some k) false

/-- (AGORA-1009) Variable `k` handed to parameter `j` of `callee`: a `: ~`
    cursor over a local owner shares the owner's handle, so handed to a
    parameter the callee does not declare `inout` (which could put another
    value in the cursor's own slot) it is the owner handed on (`mvRoot`). -/
def argVar (c : Ctx) (callee : CoreFn) (j k : Nat) : Nat :=
  -- (the facts on its own `v` line first, a mutable binding of a `Vec` or a
  -- `String`, as the translator asks them)
  match lastVar c.rvars k with
  | some (_, 1, fl, irty) =>
    if !bitB fl 0 || !(startsW irty vecTyB || irty == kString) then c.var k
    else match mvRoot c 64 k with
      | some root =>
        if bitB (match lastVar callee.rvars j with
            | some (_, _, fl, _) => fl
            | none => 0) 1 then c.var k
        else c.var root
      | none => c.var k
  | _ => c.var k

/-- (AGORA-1054) Does variable `k`, an argument of a closure's code, go to
    a declared `sink` parameter `j` of `callee` as a capture its environment
    owns (`CORE_VF_ENVOWN`, 2048: a closure returned where it is made)?
    nurlc hands it a copy, and the environment keeps it (`__call`). -/
def envOwnSink (c : Ctx) (callee : CoreFn) (j k : Nat) : Bool :=
  c.vmap.isSome && c.kind k == some 3 &&
    bitB ((lastVar c.rvars k).mapK (·.2.2.1) |>.getD 0) 11 &&
    bitB ((lastVar callee.rvars j).mapK (·.2.2.1) |>.getD 0) 2

/-- (AGORA-1054) An owned capture `k` a returned closure's code hands to
    a declared `sink` (`envOwnSink`'s capture test; the caller asks the
    sink): its copy, a fresh `Vec` a loop fills (`__envown_copy`), and the
    copy's binding; `k` itself, with none, where the rule does not apply. -/
def envOwnCopy (c : Ctx) (k : Nat) : M (Nat × List (Nat × Rhs × Stmt)) :=
  if c.vmap.isSome && c.kind k == some 3 && bitB ((lastVar c.rvars k).mapK (·.2.2.1) |>.getD 0) 11 then
    match c.ty k with
    | some (.vec el) => do
      let cc ← M.fresh
      let lp ← copyLoop cc (c.var k) el
      pure (cc, [(cc, .new el, lp)])
    | _ => M.fail
  else pure (c.var k, [])

/-- (AGORA-1840) In a closure's code, a capture `k` it does not take over
    (`CORE_VF_TAKEN`) handed to a function that takes its parameter over with
    no word `sink`, which nurlc knows only at the module's end: handed a copy,
    and the environment keeps its own (`__handed_copy`). Of a handle a copy is
    a new share. The copy's variable, and the bindings that make it. -/
def handedCopy (c : Ctx) (k : Nat) : M (Nat × List (Nat × Rhs × Stmt) × List (Nat × Rhs)) :=
  match c.ty k with
  | some (.cell _) => do let dv ← M.fresh; pure (dv, [], [(dv, .cellClone (c.var k))])
  | some (.lk _) => do let dv ← M.fresh; pure (dv, [], [(dv, .lockClone (c.var k))])
  | some (.arc _) => do let dv ← M.fresh; pure (dv, [], [(dv, .arcClone (c.var k))])
  | some (.vec el) =>
    let w := wordOf (tyD c.rvars k kEmpty)
    if startsW (tyD c.rvars k kEmpty) vecTyB || w == stringTyB then do
      let cc ← M.fresh
      let lp ← copyLoop cc (c.var k) el
      pure (cc, [(cc, .new el, lp)], [])
    else M.fail
  | _ => M.fail

/-- (AGORA-1187) Does the struct literal `wx` of the program's own, of operands
    `ops`, name the slice of numbers `b` only as a field of such a slice, which
    nurlc copies it into (`__slice_agg_copy`)? -/
def sliceAggCopy (cl : CloTab) (rvs : VTab) (b : Nat) (wx : W) (ops : List W) : Bool :=
  match idOf wx with
  | some x =>
    let xt := tyD rvs x kEmpty
    (lastVar rvs x).isSome && !libTyB cl.tyls xt && match fieldsOf cl.tyls xt with
    | some fs => fs.length ≥ 2 && (ops.zipIdx).allK fun (o, i) =>
        rootOf o != some b || (o == varW b && match nth? fs i with
          | some f => numSliceB cl (wordOf f.2)
          | none => false)
    | none => false
  | none => false

/-- (AGORA-1625) …of a slice the function was lent: copied only into a literal
    of its own. One handed back as it is (the flag 1024) holds the lender's
    slice itself (`__slice_lent_copy`). -/
def sliceLentCopy (cl : CloTab) (rvs : VTab) (b : Nat) (wx : W) (ops : List W) : Bool :=
  sliceAggCopy cl rvs b wx ops && match idOf wx with
    | some x => !bitB ((lastVar rvs x).mapK (·.2.2.1) |>.getD 0) 10
    | none => false

/-- (AGORA-1625) Does `fn`, a function of the program's own, hand back a slice
    of numbers that it lends on every call (`__slice_lend_fn`): nurlc marks it
    a borrow of the parameters `lkind` names, neither owned on some calls nor
    its own? -/
def sliceLendB (cl : CloTab) (sm : Summary) (fn : CoreFn) : Bool :=
  numSliceW cl fn.ret && !startsB fn.name closureB && !startsB fn.file stdlibB &&
    sm.val kRetBorrow == some [49] && (sm.val kLkind).isSome && sm.val kRetdyn != some [49] &&
    (sm.val kRetOwned).isNone

/-- (AGORA-1187) A slice parameter of numbers (`{ T*, i64 }`, `[i src`) that
    `fn` takes lent (no `sink`, no `inout`, by its flags or the walk's
    summary) and only reads: its length or an element (`sliceNumLine`), or a
    loop over it: a view, `.slice .int` (`__slice_param_ok`). (AGORA-1625: or
    hands on, to itself at the same place or to one of `cl.slh`, or hands back
    where it lends its result on every call.) -/
def sliceParamOkB (cl : CloTab) (sm : Summary) (fn : CoreFn) (j : Nat) : Bool :=
  decide (j < fn.np) &&
  (match lastVar fn.rvars j with
   | some (_, kd, fl, t) => kd == 0 && numSliceW cl t && !bitB fl 1 && !bitB fl 2 && !sinkP sm j
   | none => false) &&
  fn.body.allK fun l => !(lineIds l).containsK j || sliceNumLine cl fn.rvars j l || match l with
    | [kForeach, _, w] => vref w == some j
    | [w0, w] => (w0 == kRet || w0 == kRetnx) && w == varW j && (sliceLendB cl sm fn ||
        -- (AGORA-1625: or through an owner cell)
        (dcSliceB cl fn && dynCellB cl sm fn))
    | kEval :: kCall :: f :: _ :: ops => handed f ops
    | kLet :: _ :: kCall :: f :: _ :: ops => handed f ops
    | kLet :: wx :: kAgg :: kDash :: _ :: ops => sliceLentCopy cl fn.rvars j wx ops
    | _ => false
where
  handed (f : W) (ops : List W) : Bool := (ops.zipIdx).allK fun (o, i) =>
    rootOf o != some j || slicePlaceB j o ||
      (o == varW j && ((f == fn.name && i == j) || cl.slh.anyK fun e => e.1 == f && e.2 == i))

/-- AGORA-1074: is parameter `j` of `fn` raw text the function borrows
    (`__view_param`): `i8*`, neither `sink` nor `inout` (its flags, or the
    walk's `sink` / `keeps`), not changed through its handle (`changeOf`),
    not kept, stored or let escape (`keeps` / `stores` / `escapes`: what
    holds it outlives the call), in no closure's code? Raw text held without ownership is a view of a
    buffer someone else owns (MEMORY.md §2.13): the parameter is a view. -/
def viewParamB (cl : CloTab) (sm : Summary) (fn : CoreFn) (j : Nat) (na : Option Nat := none) (pos : Nat := j) : Bool :=
  let fl := match lastVar fn.rvars j with
    | some (_, _, f, _) => f
    | none => 0
  let clo := startsB fn.name closureB
  -- (AGORA-1260) the variable's type and flags by its id, the summary by its
  -- argument position (a closure's code numbers its captures first)
  (if clo then (lastVar fn.rvars j).mapK (·.2.1) == some 0 else decide (j < fn.np)) &&
    -- (AGORA-1187: or a slice parameter of numbers it only reads,
    -- `sliceParamOkB`)
    (tyD fn.rvars j kEmpty == kI8p || (!clo && sliceParamOkB cl sm fn j)) &&
    !bitB fl 1 && !bitB fl 2 && !sinkP sm pos &&
    -- (AGORA-1187: raw text no code of the program changes through: a
    -- change the summary names there is of what holds the view, `modeOf`)
    (!changedB sm pos || tyD fn.rvars j kEmpty == kI8p) &&
    -- (AGORA-1187: kept or stored only in the value it hands back, a view
    -- the result holds, `svrKeepB`)
    !sumHasWord sm kEscapes pos &&
    (!(sumHasWord sm kKeeps pos || sumHasWord sm kStores pos) || svrKeepB sm pos) &&
    -- (AGORA-1260) in a closure's code, only an argument of its type (`na`
    -- of them), not a capture by name after them
    (!clo || match na with | some n => decide (pos < n) | none => false)

/-- (AGORA-1260) A function's parameters' ids, in argument order: `0 .. np - 1`,
    or a closure's code's `kind 0` variables (its captures are numbered
    first). -/
def paramIds (fn : CoreFn) : List Nat :=
  if startsB fn.name closureB then (fn.vars.filterK (·.2.1 == 0)).mapK (·.1) else List.range fn.np

/-- (AGORA-1260) The parameters `viewParamB` takes as views. -/
def viewParamsOf (cl : CloTab) (sm : Summary) (fn : CoreFn) (na : Option Nat) : List Nat :=
  (paramIds fn).zipIdx.filterMap fun e => if viewParamB cl sm fn e.1 na e.2 then some e.1 else none

/-- (AGORA-1260) The arguments of closure code `name`'s type (its type the
    first literal's binding's, `cl.cc`), or none. -/
def cloArgsN (cl : CloTab) (name : W) : Option Nat := do
  let (_, ty) ← cl.cc.findK? (·.1 == name)
  let sig ← cloSigB (wordOf ty)
  pure (sig.length - 1)

/-- (AGORA-1319, the translator's `__lent_param`) Is parameter `j` of `fn` a
    closure of class `lent` its result keeps (`retclo`)? Taken `sink`, each
    call handing it a copy. -/
def lentParamB (cl : CloTab) (sm : Summary) (fn : CoreFn) (j : Nat) : Bool :=
  decide (j < fn.np) && (lastVar fn.rvars j).isSome && cl.lentTy (tyD fn.rvars j kEmpty) && sumHasWord sm kRetclo j

/-- One argument of a call (`__call`): the variable the call is handed
    (`v`), the text buffer bound for it (`buf`), the variable it views
    (`vw`), whether it is a literal's static text (`slit`), and the read of
    a view it is copied from (`rd`: the read's variable and the view). -/
structure ArgS where
  v : Nat
  buf : Option Nat
  vw : Option Nat
  slit : Bool
  rd : Option (Nat × Nat)
  /-- (AGORA-1319) a copy of a closure of class `lent` handed to a parameter
      the callee's result keeps: the closure copied (`Rhs.dup`) -/
  dp : Option Nat

/-- Variable `k`'s flags as its `v` line has them (0 without one). -/
def baseFlags (vs : VTab) (k : Nat) : Nat :=
  match lastVar vs k with
  | some (_, _, fl, _) => fl
  | none => 0

/-- (`__vflags`' bit 4) Is parameter `j` of `callee` a `sink`: declared so,
    or by the walk's summary and not `inout`? -/
def sinkParamB (c : Ctx) (callee : CoreFn) (j : Nat) : Bool :=
  let fl := match lastVar callee.rvars j with
    | some (_, _, f, _) => f
    | none => 0
  bitB fl 2 || (decide (j < callee.np) && sinkP (sumOf c.tops callee.name) j && !bitB fl 1)

/-- (AGORA-2016) Is local `k` a second name of a value another binding owns,
    which nurlc makes a borrow of it (`__second_name`): a `: ~` binding of a
    named value, or of a `?` one of whose arms names one, or any name of a
    parameter the function does not declare `sink`? The owner releases the
    value, so no `sink` may have it. One given another value later: no
    answer, `false`. -/
def secondName (c : Ctx) : Nat → Nat → Bool
  | 0, _ => false
  | f + 1, k =>
    if c.kind k != some 1 || (c.body.anyK fun l => match l with
        | w0 :: w1 :: _ => w0 == kAssign && w1 == varW k
        | _ => false) then false
    else
      let mu := bitB (baseFlags c.rvars k) 0
      match c.body.filterK (fun l => match l with
          | w0 :: w1 :: _ => w0 == kLet && w1 == idW k
          | _ => false) with
      | [[_, _, k2, w3]] =>
        if k2 != kUse then false
        else match vref w3 with
          | none => false
          | some y =>
            match c.kind y with
            | some 0 => mu || !bitB (baseFlags c.rvars y) 2
            | some 1 => mu || secondName c f y
            | some 2 => mu &&
                (c.body.anyK fun l => match l with
                  | [w0, w1, w2] => w0 == kLet && w1 == idW y && w2 == kNone
                  | _ => false) &&
                (c.body.anyK fun l => match l with
                  | [w0, w1, w2, w3] => w0 == kAssign && w1 == varW y && w2 == kUse && (match vref w3 with
                      | some n => c.kind n == some 0 || c.kind n == some 1
                      | none => false)
                  | _ => false)
            | _ => false
      | _ => false

/-- (AGORA-2016) Is `k`, a second name (`secondName`) that is no number, raw
    text or closure, handed to a parameter `callee` takes over? nurlc refuses
    it; no term. -/
def secondSunk (c : Ctx) (callee : CoreFn) (j k : Nat) : Bool :=
  sinkParamB c callee j && (match lastVar c.rvars k with
    | some (_, _, _, ty) =>
      let cs := wordOf ty
      (numSliceB c.cl cs || ((cs.head? == some 37 || prefixN optHeadB cs) && c.ty k != some .int))
    | none => false) && secondName c 64 k

/-- (AGORA-1840) Is variable `k`, argument `j` of a call of `callee` in a
    closure's code, one of `handedCopy`'s? (A number is handed as it is.) -/
def handedCopyB (c : Ctx) (callee : CoreFn) (j k : Nat) : Bool :=
  (match c.ty k with | some .int => false | _ => true) &&
  c.vmap.isSome && c.kind k == some 3 && !bitB ((lastVar c.rvars k).mapK (·.2.2.1) |>.getD 0) 6 &&
    !bitB ((lastVar callee.rvars j).mapK (·.2.2.1) |>.getD 0) 2 && sinkParamB c callee j

/-- A call's arguments (`__call`), each an `ArgS`: an untracked number is a
    temporary of its own, bound around the
    call; one handed to a raw-string parameter is text, a buffer of the
    call's own (AGORA-994); (AGORA-1074) handed to a view parameter
    (`viewParamB`), an owner's text is viewed and the view handed on, and
    (AGORA-1243) a literal is its static text, as nurlc hands the constant
    (`.slit`); (AGORA-1243) raw text the caller holds as a view handed to a
    `sink` parameter is a copy, a buffer of the call's own made after a
    read of the view, as nurlc copies it (`__nurl_sinkstr`); (AGORA-1054)
    an owned capture handed to a declared `sink` is
    a copy made first (its binding and loop, bound around the statement:
    `wrapCopies`). (AGORA-1187) A field that holds a number is its
    projection (`fieldTemp`, the translator's `__field_temp`), its bindings
    in the third list, bound around the call inside the copies. -/
def argsS (c : Ctx) (callee : CoreFn) :
    Nat → List W → M (List ArgS × List (Nat × Rhs × Stmt) × List (Nat × Rhs))
  | _, [] => pure ([], [], [])
  | j, op :: ops => do
    let vp := viewParamB c.cl (sumOf c.tops callee.name) callee j
    let (a, cp, fp) ← (if hasSlash op then
               -- (AGORA-1573: a number read out of a slice)
               match sliceNumR c op with
               | some rv => do
                 let y ← M.fresh
                 pure (⟨y, none, none, false, none, none⟩, [], [(y, rv)])
               | none =>
               -- (the field's own type: a number, or an enum of numbers with
               -- no destructor, as `__int_ty` / `__scalar_enum` read it)
               (if (match fieldAt c.cl c.rvars op with
                    | some (_, _, _, _, ft) => intTy ft ||
                        (scalarEnumB c.cl.tyls ft && !(c.cl.dts.anyK (·.1 == ft)))
                    -- (AGORA-1625: or a number of a slice that a struct holds)
                    | none => (sliceFieldNumAt c op).isSome) then do
                  let (fp, y) ← fieldTemp c op
                  pure (⟨y, none, none, false, none, none⟩, [], fp)
                -- (AGORA-1187) a field that is a buffer of numbers, handed
                -- to a view parameter: lent through the pairs and viewed
                -- (`__call`'s `fl`, `(.vec .int)`)
                else if vp && (match fieldAt c.cl c.rvars op with
                    | some (_, i, n, t, _) => fieldTy t i n == some (.vec .int)
                    | none => false) then do
                  let (fp, y) ← fieldTemp c op
                  let tv ← M.fresh
                  pure (⟨tv, none, some y, false, none, none⟩, [], fp)
                -- (AGORA-1187, AGORA-1677) any other field handed to a
                -- parameter the callee only reads (no `sink`, no `inout`, no
                -- change its summary names: `modeOf`'s `.inp`): lent through
                -- the pairs, as a read of it is
                else if (fieldAt c.cl c.rvars op).isSome && !sinkParamB c callee j &&
                    !bitB (baseFlags callee.rvars j) 1 && (changeOf (sumOf c.tops callee.name) j).isNone then do
                  let (fp, y) ← fieldTemp c op
                  pure (⟨y, none, none, false, none, none⟩, [], fp)
                else M.fail)
             else if op == kC then
               (if tyD callee.rvars j kEmpty == kI8p then do
                  let x ← M.fresh
                  if vp then pure (⟨x, none, none, true, none, none⟩, [], [])
                  else pure (⟨x, some x, none, false, none, none⟩, [], [])
                else do
                  let x ← M.litTemp
                  pure (⟨x, none, none, false, none, none⟩, [], []))
             else match vref op with
             | none => do
               -- (AGORA-1639) a global set at start: a share of its own
               let y ← globTemp c op
               pure (⟨y, none, none, false, none, none⟩, [], [])
             | some k => do
               -- (AGORA-1840) a run-once closure's value: its interface hands
               -- its environment over, which a closure parameter's does not
               if c.tv.containsK k then M.fail
               -- (AGORA-2016) a second name handed to one that takes it over
               if secondSunk c callee j k then M.fail
               -- (AGORA-1319) a closure of class `lent` the callee's result
               -- keeps (`lentParamB`, taken `sink`): handed a copy
               if lentParamB c.cl (sumOf c.tops callee.name) callee j then do
                 let dv ← M.fresh
                 pure (⟨dv, none, none, false, none, some (c.var k)⟩, [], [])
               -- (AGORA-2233) a name with an owner beside it, taken over: the
               -- owner's value, or a copy
               else if let some o := (if sinkParamB c callee j then ownHand c k else none) then do
                 let (h, cp) ← ownHandVar c k o
                 pure (⟨h, none, none, false, none, none⟩, cp, [])
               else if envOwnSink c callee j k then do
                 let (cc, cp) ← envOwnCopy c k
                 pure (⟨cc, none, none, false, none, none⟩, cp, [])
               else if handedCopyB c callee j k then do
                 let (dv, cp, fp) ← handedCopy c k
                 pure (⟨dv, none, none, false, none, none⟩, cp, fp)
               else
                 let a := argVar c callee j k
                 if vp && c.vl k == some (.vec .int) then do
                   let tv ← M.fresh
                   pure (⟨tv, none, some a, false, none, none⟩, [], [])
                 else if c.views.containsK k && tyD callee.rvars j kEmpty == kI8p && sinkParamB c callee j then do
                   let rd ← M.fresh
                   let cp ← M.fresh
                   pure (⟨cp, some cp, none, false, some (rd, a), none⟩, [], [])
                 -- (AGORA-1644) a view handed to a raw-text parameter that is
                 -- neither a view nor a `sink`, one the callee keeps or lets
                 -- escape: its type is an owner's, which a view is not
                 else if !vp && c.views.containsK k && tyD callee.rvars j kEmpty == kI8p then M.fail
                 else pure (⟨a, none, none, false, none, none⟩, [], []))
    let (as, cps, fps) ← argsS c callee (j + 1) ops
    pure (a :: as, cp ++ cps, fp ++ fps)

/-- Each element with its index, from `n`. -/
def idxFrom {α : Type} : Nat → List α → List (Nat × α)
  | _, [] => []
  | n, a :: as => (n, a) :: idxFrom (n + 1) as

/-- (AGORA-1187, AGORA-1573) Does line `l` use the owned slice `b` only so
    that it stays where it is (`__slice_read_ok`): a loop over it, a view of
    it handed to a function that only reads it (`argOk`), a copy of it made
    for a struct's field (`fieldVarS`), or, of numbers (`num`), a number read
    out of it (`sliceNumLine`)? -/
def sliceReadLine (cl : CloTab) (argOk : W → Nat → Bool) (rvs : VTab) (b : Nat) (num : Bool) (l : List W) : Bool :=
  (num && sliceNumLine cl rvs b l) || match l with
  | [kForeach, _, w'] => vref w' == some b
  | kEval :: kCall :: f :: _ :: ops => (idxFrom 0 ops).allK fun (i, o) =>
      rootOf o != some b || (o == varW b && argOk f i) || (num && slicePlaceB b o)
  | kLet :: _ :: kCall :: f :: _ :: ops => (idxFrom 0 ops).allK fun (i, o) =>
      rootOf o != some b || (o == varW b && argOk f i) || (num && slicePlaceB b o)
  | kLet :: wx :: kAgg :: kDash :: _ :: ops => sliceAggCopy cl rvs b wx ops
  | _ => false

/-- (AGORA-1187) The binding the slice literal's temporary `a` moves into
    (`__slice_lit_bind`), in a function of variables `rvs` (last to first)
    and body `body`: `a` bound once, by its literal, and named only by one
    `let b use va`; `b` a local of `a`'s type, bound once and named only by
    a loop over it (`foreach x vb`) and, of numbers (`num`), element reads
    into numbers, `let x use vb/*`. -/
def sliceBind (cl : CloTab) (argOk : W → Nat → Bool) (rvs : VTab) (body : List (List W))
    (a : Nat) (num : Bool) : Option Nat :=
  let lets (k : Nat) := body.filterK fun l => match l with
    | kLet :: w :: _ => idOf w == some k
    | _ => false
  let aggOnce := match lets a with
    | [kLet :: _ :: kAgg :: _] => true
    | _ => false
  match aggOnce, body.filterK fun l => (lineIds l).containsK a with
  | true, [[kLet, wb, kUse, w]] =>
    match idOf wb, vref w with
    | some b, some a' =>
      if a' == a && (lastVar rvs b).mapK (·.2.1) == some 1 && tyD rvs b kEmpty == tyD rvs a kEmpty &&
          (lets b).length == 1 &&
          (body.filterK fun l => (lineIds l).containsK b).allK (sliceReadLine cl argOk rvs b num)
      then some b else none
    | _, _ => none
  | _, _ => none

/-- (AGORA-1187) The slice literals of numbers, or of structs of numbers,
    whose buffers nothing but their bindings' reads reaches, with those
    bindings (`__slice_lits`): nurlc allocates such a literal's buffer and
    releases it where its binding's scope ends, A2's owned `.vec`. A
    struct's elements are variables, each a literal's. -/
def sliceLits (argOk : W → Nat → Bool) (cl : CloTab) (rvs : VTab)
    (body : List (List W)) (aggs : List (List W) := body) : List Nat :=
  aggs.foldrK (fun l acc => match l with
    | kLet :: w :: kAgg :: kDash :: n :: ops =>
      match idOf w with
      | some a =>
        if (lastVar rvs a).isNone then acc else
        match sliceElTy cl (tyD rvs a kEmpty) with
        | some el =>
          let num := el == .int
          let opsOk := num || match natOf n with
            | some k => ops.length ≥ k && (ops.take k).allK fun o => (vref o).isSome
            | none => false
          if !opsOk then acc else
          match sliceBind cl argOk rvs body a num with
          | some b => a :: b :: acc
          | none => acc
        | none => acc
      | none => acc
    | _ => acc) []

/-- (AGORA-1187) Argument `i` of a call of `f` is a slice parameter of
    numbers a function of the program's own only reads (`__view_param`,
    `sliceParamOkB`): a slice literal's binding may be handed to it, viewed. -/
def sliceArgOk (cl : CloTab) (prog : List CoreFn) (tops : List (List W)) (f : W) (i : Nat) : Bool :=
  match prog.findK? (·.name == f) with
  | some fn => !startsB fn.file stdlibB && numSliceB cl (wordOf (tyD fn.rvars i kEmpty)) &&
      viewParamB cl (sumOf tops f) fn i
  | none => false

/-- (AGORA-1625) `CloTab.slh`: the slice parameters that are handed on to
    functions `n` deep at most. -/
def sliceHands (cl : CloTab) (prog : List CoreFn) (tops : List (List W)) : Nat → List (W × Nat)
  | 0 => []
  | n + 1 =>
    let cl' := { cl with slh := headNF (sliceHands cl prog tops n) }
    prog.foldrK (fun fn acc =>
      if startsB fn.file stdlibB || startsB fn.name closureB then acc
      else ((List.range fn.np).filterK fun j => numSliceW cl (tyD fn.rvars j kEmpty) &&
          viewParamB cl' (sumOf tops fn.name) fn j).mapK (fn.name, ·) ++ acc) []

/-- (AGORA-1573) Is parameter `i` of the program's function `f` a slice of
    numbers it takes over: a `sink`, declared or the walk's, in no closure's
    code (`__sink_slice`)? -/
def sinkSliceP (cl : CloTab) (prog : List CoreFn) (tops : List (List W)) (f : W) (i : Nat) : Bool :=
  match prog.findK? (·.name == f) with
  | some q => match lastVar q.rvars i with
    | some (_, _, fl, t) => decide (i < q.np) && !bitB fl 1 && (bitB fl 2 || sinkP (sumOf tops f) i) &&
        numSliceW cl t && !startsB q.name closureB
    | none => false
  | none => false

/-- (AGORA-1573) Does a call of `f` hand back a slice of numbers of its own:
    a function of the program's, its result such a slice, which nurlc marks
    owned (`__own_slice_call`)? -/
def ownSliceCall (cl : CloTab) (prog : List CoreFn) (tops : List (List W)) (f : W) : Bool :=
  match prog.findK? (·.name == f) with
  | some q => numSliceW cl q.ret && !startsB q.file stdlibB &&
      (let sm := sumOf tops f; (sm.val kRetOwned).isSome && !borrowedB sm)
  | none => false

/-- (AGORA-1625) Does a call of `f` lend its slice of numbers on every call
    (`sliceLendB`)? -/
def sliceLendCall (cl : CloTab) (prog : List CoreFn) (tops : List (List W)) (f : W) : Bool :=
  match prog.findK? (·.name == f) with
  | some q => sliceLendB cl (sumOf tops f) q || (dcSliceB cl q && dynCellB cl (sumOf tops f) q)
  | none => false

/-- (AGORA-1625) Is `v<o>` an option or a result whose payload 0 of the arm
    `arm` is a slice of numbers (`__slice_payload_of`)? -/
def slicePayOf (cl : CloTab) (rvs : VTab) (o arm : W) : Bool :=
  match vref o with
  | none => false
  | some k => match lastVar rvs k with
    | none => false
    | some (_, _, _, ty) =>
      let cs := wordOf ty
      if !(prefixN optHeadB cs && cs.drop (cs.length - 2) == [32, 125]) then false else
      let inner := optInner cs
      match resultSplitGo inner 0 0 0 with
      | none => arm == kT && numSliceB cl inner
      | some k => (arm == kT && numSliceB cl (inner.take k)) || (arm == kF && numSliceB cl (inner.drop (k + 2)))

/-- (AGORA-1625) Does line `l` move the slice `k`, a temporary of the
    function's own, into an option or a result that a literal makes
    (`__slice_into_opt`)? -/
def sliceIntoOpt (cl : CloTab) (rvs : VTab) (k : Nat) (l : List W) : Bool :=
  match l with
  | w0 :: wx :: w2 :: arm :: n :: op :: _ =>
    w0 == kLet && w2 == kAgg && natOf n == some 1 && op == varW k && (lastVar rvs k).mapK (·.2.1) == some 2 &&
      (match idOf wx with
       | some x => slicePayOf cl rvs (varW x) arm
       | none => false)
  | _ => false

/-- (AGORA-1573) `__slice_owned_ok`: is each line's use of the slice `k` one
    the term has, `c` the slices taken so far: where it comes from (a
    literal, a call that hands back its own, a temporary of `c`, or the
    temporary of a value join), a read (`sliceReadLine`), a move into its
    binding, the result or a parameter taken over, or a new value given to
    it? A named one goes into a join only where no later line names it but
    another arm (`__slice_last`): one named again is lent to it. -/
def sliceOwnedLines (cl : CloTab) (argOk sinkOk : W → Nat → Bool) (ownCall : W → Bool) (rvs : VTab)
    (rback : Bool) (c : List Nat) (k kd : Nat) (pay : Bool) : List (List W) → Bool
  | [] => true
  | l :: ls =>
    let tmp (y : Nat) : Bool := (lastVar rvs y).mapK (·.2.1) == some 2
    let payB : List W → Bool := fun more => match more with
      | _ :: o :: arm :: i :: _ => pay && kd == 1 && i == kZero && slicePayOf cl rvs o arm
      | _ => false
    let origin := match l with
      | kLet :: w :: more => idOf w != some k || (match more with
        | [k2] => k2 == kNone && kd == 2
        | k2 :: w3 :: _ =>
          if k2 == kAgg then w3 == kDash
          else if k2 == kCall then ownCall w3
          -- (lent by a `match`, a payload its enum owns)
          else if k2 == kPayload then payB more
          else k2 == kUse && (match vref w3 with | some y => c.containsK y && tmp y | none => false)
        | [] => false)
      | _ => true
    origin && (!(lineIds l).containsK k || sliceReadLine cl argOk rvs k true l || (!pay &&
      sliceIntoOpt cl rvs k l) || (!pay && match l with
      | [w0, w] => (w0 == kRet || w0 == kRetnx) && w == varW k && rback
      | [w0, w1, k2, w] =>
        if k2 != kUse then false
        else if w0 == kLet then
          w == varW k && kd == 2 && (match idOf w1 with | some b => c.containsK b | none => false)
        else if w0 != kAssign then false
        else if w1 == varW k then
          kd != 0 && (match vref w with | some y => c.containsK y && (tmp y || kd == 2) | none => false)
        else w == varW k && (match vref w1 with
          | some x => c.containsK x && (kd == 2 || (tmp x &&
              ls.allK fun q => !(lineIds q).containsK k || q == [kAssign, w1, kUse, varW k]))
          | none => false)
      | kEval :: kCall :: f :: _ :: ops => (idxFrom 0 ops).allK fun (i, o) =>
          rootOf o != some k || slicePlaceB k o || (o == varW k && (argOk f i || sinkOk f i))
      | kLet :: _ :: kCall :: f :: _ :: ops => (idxFrom 0 ops).allK fun (i, o) =>
          rootOf o != some k || slicePlaceB k o || (o == varW k && (argOk f i || sinkOk f i))
      | _ => false)) && sliceOwnedLines cl argOk sinkOk ownCall rvs rback c k kd pay ls

/-- (AGORA-1625) Is `k` bound by a `match`'s payload? Then it is lent by the
    enum: read, never moved. -/
def slicePayLet (body : List (List W)) (k : Nat) : Bool := body.anyK fun l => match l with
  | w0 :: w :: w2 :: _ => w0 == kLet && w2 == kPayload && idOf w == some k
  | _ => false

/-- (AGORA-1573) The slices of numbers function `fn` owns among its variables
    `vs`, none a literal's (`__slice_owned`): the locals and `sink`
    parameters of that type each of whose uses the term has, the set narrowed
    until none is taken out. -/
def sliceOwned (cl : CloTab) (prog : List CoreFn) (tops : List (List W)) (fn : CoreFn)
    (vs : List (Nat × Nat × Nat × W)) : List Nat :=
  if startsB fn.name closureB then [] else
  let c0 := vs.foldrK (fun v acc => bif numSliceW cl v.2.2.2 then
      (if v.2.1 != 3 && (v.2.1 != 0 || sinkSliceP cl prog tops fn.name v.1) then
        (v.1, v.2.1) :: acc else acc) else acc) []
  narrow (c0.length + 1) c0
where
  -- (handed back: the function's own, or the answer an owner cell takes)
  rback (k : Nat) : Bool := ownSliceCall cl prog tops fn.name ||
    (dcSliceB cl fn && dynCellB cl (sumOf tops fn.name) fn && dcFresh tops fn.rvars fn.np fn.body (fn.body.length + 1) k)
  narrow : Nat → List (Nat × Nat) → List Nat
    | 0, _ => []
    | f + 1, c =>
      let ids := c.mapK (·.1)
      let d := c.filterK fun e =>
        (fn.body.countP fun l => match l with | kLet :: w :: _ => idOf w == some e.1 | _ => false) ==
            (if e.2 == 0 then 0 else 1) &&
          sliceOwnedLines cl (sliceArgOk cl prog tops) (sinkSliceP cl prog tops) (ownSliceCall cl prog tops)
            fn.rvars (rback e.1) ids e.1 e.2 (slicePayLet fn.body e.1) fn.body
      if d.length == c.length then ids else narrow f d

/-- (AGORA-1573) The parameters of `fn` that are slices of numbers. -/
def sliceParams (cl : CloTab) (fn : CoreFn) : List Nat :=
  headNF ((List.range fn.np).filterK fun j => numSliceW cl (tyD fn.rvars j kEmpty))

/-- (AGORA-1625) `__slice_lent_ok`: is local `k` bound once, by a call that
    lends or from one of `c`, and each other use of it a read
    (`sliceReadLine`), the move into its binding, its drop, or a `ret` of a
    function that lends its result (`lends`)? -/
def sliceLentOk (cl : CloTab) (argOk : W → Nat → Bool) (lendCall : W → Bool) (rvs : VTab) (lends : Bool)
    (passed : Nat → Bool) (body : List (List W)) (c : List Nat) (k : Nat) : Bool :=
  let isLet : List W → Bool := fun l => match l with
    | w0 :: w1 :: _ => w0 == kLet && idOf w1 == some k
    | _ => false
  (body.filterK isLet).length == 1 && body.allK fun l =>
    (!isLet l || match l with
      | _ :: _ :: w2 :: w3 :: rest => (w2 == kCall && lendCall w3) ||
          (w2 == kUse && rest.isEmpty && (match vref w3 with | some y => c.containsK y | none => false))
      | _ => false) &&
    (!(l.anyK fun w => rootOf w == some k) || (sliceReadLine cl argOk rvs k true l && (match l with
        | kLet :: wx :: kAgg :: kDash :: _ :: ops => sliceLentCopy cl rvs k wx ops
        | _ => true)) || match l with
      | [w0, w1, w2, w3] => w0 == kLet && w2 == kUse && w3 == varW k && (lastVar rvs k).mapK (·.2.1) == some 2 &&
          (match idOf w1 with | some b => c.containsK b | none => false)
      | [w0, w] => (w0 == kRet || w0 == kRetnx) && w == varW k && (lends || passed k)
      | _ => false)

/-- (AGORA-1625) The locals of `fn` that hold a slice of numbers a call lent
    (`__slice_lent`): the call's temporary and the binding it moves into. -/
def sliceLentOf (cl : CloTab) (prog : List CoreFn) (tops : List (List W)) (fn : CoreFn) : List Nat :=
  if startsB fn.name closureB then [] else
  let kd := fun k => (lastVar fn.rvars k).mapK (·.2.1)
  let c0 := fn.body.foldlK (fun c l => match l with
    | w0 :: w1 :: w2 :: w3 :: rest =>
      if w0 != kLet then c
      else if w2 == kCall && sliceLendCall cl prog tops w3 then
        (match idOf w1 with | some a => if kd a == some 2 then c ++ [a] else c | none => c)
      else if w2 == kUse && rest.isEmpty then
        (match vref w3, idOf w1 with
         | some y, some b => if c.containsK y && kd b == some 1 then c ++ [b] else c
         | _, _ => c)
      else c
    | _ => c) []
  if c0.isEmpty then [] else
  narrow (sliceLentOk cl (sliceArgOk cl prog tops) (sliceLendCall cl prog tops) fn.rvars
    (sliceLendB cl (sumOf tops fn.name) fn) (fun k => dynCellB cl (sumOf tops fn.name) fn &&
      dcPassedB tops fn.rvars fn.np fn.body k) fn.body) c0.length c0
where
  narrow (ok : List Nat → Nat → Bool) : Nat → List Nat → List Nat
    | 0, _ => []
    | n + 1, c =>
      let d := headNF (c.filterK (ok c))
      if d.length == c.length then c else narrow ok n d

/-- (AGORA-1573) Does a function of the program hand back a slice of
    numbers? One question for the whole program, which the kernel answers
    once. -/
def someSliceRet (cl : CloTab) (prog : List CoreFn) : Bool := prog.anyK fun q => numSliceW cl q.ret

/-- The slices function `fn` (its `let` lines `lets`) owns, each the buffer
    it is (`t.slo`): its literals' (`sliceLits`), and the slices of numbers it
    owns otherwise
    (`sliceOwned`). Those start at a literal that is none of the first, at
    a call, or at a parameter, so a function with none of the three is not
    searched. -/
def slicesOf (cl : CloTab) (prog : List CoreFn) (tops : List (List W)) (fn : CoreFn)
    (lets : List (List W)) : List Nat :=
  -- (the literals of a type that starts `{`, as a slice's does)
  let aggs := headNF (lets.filterK fun l => match l with
    | _ :: w :: kAgg :: kDash :: _ => match idOf w with
      | some a => Nat.beq (Nat.mod (tyD fn.rvars a kEmpty) 256) 123
      | none => false
    | _ => false)
  let lits := headNF (sliceLits (sliceArgOk cl prog tops) cl fn.rvars fn.body aggs)
  if someSliceRet cl prog || !(sliceParams cl fn).isEmpty ||
      -- (AGORA-1625: or one a `match` lends)
      (lets.anyK fun l => match l with
        | _ :: w :: w2 :: _ => w2 == kPayload && (match idOf w with
          | some a => numSliceW cl (tyD fn.rvars a kEmpty)
          | none => false)
        | _ => false) ||
      (aggs.anyK fun l => match l with
        | _ :: w :: _ => match idOf w with
          | some a => numSliceW cl (tyD fn.rvars a kEmpty) && !lits.containsK a
          | none => false
        | _ => false) then
    sliceOwned cl prog tops fn (fn.vars.filterK fun v => !lits.containsK v.1) ++ lits
  else lits

/-- Does the closure value `op` go to a `sink` or `inout` parameter `j` of
    `callee` (`__call`; the callee's flags as `__vflags` reads them)? nurlc
    copies a closure it hands to one (`nurl_closure_clone`), which the core
    IR does not show: the translator refuses it (step 6). -/
def cloToSink (c : Ctx) (callee : CoreFn) (j : Nat) (op : W) : Bool :=
  match vref op with
  | some k =>
    (match c.ty k with | some (.fn _ _) => true | _ => false) &&
    (let fl := baseFlags callee.rvars j
     bitB fl 1 || bitB fl 2 || (decide (j < callee.np) && sinkP (sumOf c.tops callee.name) j))
  | none => false

/-- `call f n args…` of a function of the program: its index, and the
    arguments. -/
def callS (c : Ctx) : List W → M (Nat × List ArgS × List (Nat × Rhs × Stmt) × List (Nat × Rhs))
  | fname :: n :: args => do
    if natOf n != some args.length then M.fail
    if intrinsicName fname then M.fail
    let fi ← M.lift (indexOf (c.prog.mapK (·.name)) fname)
    let callee ← M.lift (nth? c.prog fi)
    if (idxFrom 0 args).anyK fun e => cloToSink c callee e.1 e.2 then M.fail
    let (as, cps, fps) ← argsS c callee 0 args
    pure (fi, as, cps, fps)
  | _ => M.fail

/-- The call `x := f(args)` then `body`, the text arguments' buffers bound
    around it, the first outermost; inside them the reads of the views
    copied for a `sink` (AGORA-1243), then the literals' static texts handed
    to view parameters (AGORA-1243), then the views handed to view
    parameters (AGORA-1074), each the first outermost. -/
def letcallS (x fi : Nat) (as : List ArgS) (body : Stmt) : Stmt :=
  as.foldrK (fun a acc => match a.buf with | some b => .letv b (.new .int) acc | none => acc)
    (as.foldrK (fun a acc => match a.rd with | some (r, y) => .letv r (.expr (.slen y)) acc | none => acc)
      (as.foldrK (fun a acc => if a.slit then .letv a.v (.slit []) acc else acc)
        (as.foldrK (fun a acc => match a.dp with | some y => .letv a.v (.dup y) acc | none => acc)
          (as.foldrK (fun a acc => match a.vw with | some y => .letv a.v (.view y) acc | none => acc)
            (.letcall x fi (as.mapK (·.v)) body)))))

/-- The call's own variable (`__xf`): `x`, or a fresh one. -/
def xfS : Option Nat → M Nat
  | some x => pure x
  | none => M.fresh

/-- A whole variable (`__pvar`; an argument the call reads may also be a
    field, `rdF`). -/
def rdS (c : Ctx) (op : W) : M Nat := M.lift ((vref op).mapK c.var)

/-- An argument the call reads (`__rd`): a field (`v3/name`) read through
    the pairs into a temporary (its bindings, `fpre`, bound around the
    call's construct: `__intrinsic`), or a whole variable. -/
def rdF (c : Ctx) (op : W) : M (List (Nat × Rhs) × Nat) :=
  if hasSlash op then
    -- (AGORA-1573: a number read out of a slice)
    match sliceNumR c op with
    | some rv => do
      let x ← M.fresh
      pure ([(x, rv)], x)
    | none => fieldTemp c op
  -- (AGORA-1639: a global set at start, a share of its own)
  else match vref op with
    | some k => pure ([], c.var k)
    | none => do pure ([], ← globTemp c op)

/-- A read of raw text (`__read`): the argument read (`rdF`), then a view's
    length (`.slen`) or an owner's (`.len`). -/
def readP (c : Ctx) (op : W) : M (List (Nat × Rhs) × Expr) := do
  let (fp, y) ← rdF c op
  match rdTy c op with
  | some (.slice _) => pure (fp, .slen y)
  | some (.vec _) => pure (fp, .len y)
  | _ => M.fail

/-- A read of an argument before `st`, into a fresh variable (the reads of
    `nurl_str_cat` and `string_from`); none for an untracked number. -/
def readWrap (c : Ctx) (op : W) (st : Stmt) : M (List (Nat × Rhs) × Stmt) :=
  if op == kC then pure ([], st)
  else do
    let tt ← M.fresh
    let (fp, e) ← readP c op
    pure (fp, .letv tt (.expr e) st)

/-- The reads of the text operands `ops` around `st`, the first innermost
    (`__intrinsic_`'s loop over a call's operands: `nurl_str_cat`, the
    comparisons). -/
def readsWrap (c : Ctx) : List W → Stmt → M (List (Nat × Rhs) × Stmt)
  | [], st => pure ([], st)
  | o :: os, st => do
    let (p0, st0) ← readWrap c o st
    let (p1, st1) ← readsWrap c os st0
    pure (p0 ++ p1, st1)

/-- (AGORA-1298) The calls that make a fresh buffer besides `string_from`
    and `vec_new__…`: `string_new`, `string_with_cap`, (AGORA-1187)
    `string_substr`, `string_to_lower`, `string_to_upper` (`stringNewB`,
    `stringWithCapB`, `stringSubstrB`, `stringFromSliceB`, `stringToLowerB`, `stringToUpperB`,
    with the string calls above), `vec_with_cap__…`. -/
example : stringNewB = bytesOf "string_new" ∧ stringWithCapB = bytesOf "string_with_cap" ∧
    vecWithCapB = bytesOf "vec_with_cap__" := by decide +kernel

/-- (AGORA-1187, the translator's `__owned_call`) Does a call of `f` hand
    back a fresh buffer of its own: a function of the program whose result
    is a String or a Vec, lent from no parameter (`borrowedB` false, no key
    of `staticDepKeys`, `retdyn` among them)? -/
def ownedCallB (prog : List CoreFn) (tops : List (List W)) (f : W) : Bool :=
  match prog.findK? (·.name == f) with
  | some cf =>
    let sm := sumOf tops f
    (cf.ret == kString || startsW cf.ret vecTyB) && !borrowedB sm && staticDepKeys.allK fun k => (sm.val k).isNone
  | none => false

/-- (AGORA-1298, the translator's `__own_fresh_d`) Is variable `k` the
    frame's own buffer: a `sink` or `inout` parameter (bits 2 / 1 of its
    flags), or (AGORA-1187) one the translation takes `inout` (a String or a
    Vec the summary says the function changes, `changeOf`, in a function
    that is no closure's code, `clo` false), or (with `d` steps left) a
    local whose one `let` makes a fresh buffer (`string_from`,
    `string_new`, `string_with_cap`, `vec_new__…`, `vec_with_cap__…`; or a
    call `ownedCallB` takes) or moves in one a temporary so made holds, and
    which nothing assigns but a move of such a binding (`assign vk use vj`)?
    A borrow of it is fresh (A2's `FreshSrc`). -/
def ownFreshCore (prog : List CoreFn) (tops : List (List W)) (clo : Bool) (np : Nat) (sum : Summary)
    (rvars : VTab) (body : List (List W)) : Nat → Nat → Bool
  | d, k =>
    match lastVar rvars k with
    | none => false
    | some (_, kd, _, ty) =>
      if kd == 0 then bitB (flagsCore np sum rvars k) 1 || bitB (flagsCore np sum rvars k) 2 ||
        (!clo && (ty == kString || startsW ty vecTyB) && (changeOf sum k).isSome)
      else match d with
        | 0 => false
        | d' + 1 =>
          if kd < 1 || kd > 2 then false
          else
            let isLet : List W → Bool := fun l => match l with
              | w0 :: j :: _ => w0 == kLet && natOf j == some k
              | _ => false
            let assignOk : List W → Bool := fun l => match l with
              | w0 :: w1 :: rest => if w0 == kAssign && varOf w1 == some k then
                  (match rest with
                   | [w2, w3] => w2 == kUse && match vref w3 with
                     | some j => (match lastVar rvars j with
                       | some (_, kj, _, _) => (kj == 1 || kj == 2) && ownFreshCore prog tops clo np sum rvars body d' j
                       | none => false)
                     | none => false
                   | _ => false)
                else true
              | _ => true
            let lets := body.filterK isLet
            lets.length == 1 && body.allK assignOk && lets.anyK fun l => match l with
              | _ :: _ :: w2 :: f :: _ =>
                (w2 == kCall && (wordOf f == stringFromB || wordOf f == stringNewB || wordOf f == stringWithCapB ||
                  wordOf f == stringSubstrB || wordOf f == stringFromSliceB || wordOf f == stringToLowerB ||
                  wordOf f == stringToUpperB ||
                  prefixN vecNewB (wordOf f) || prefixN vecWithCapB (wordOf f) || ownedCallB prog tops f)) ||
                (w2 == kUse && match vref f with
                  | some j => (lastVar rvars j).mapK (·.2.1) == some 2 && ownFreshCore prog tops clo np sum rvars body d' j
                  | none => false)
              | _ => false

/-- `ownFreshCore` of a function's context. -/
def ownFreshD (c : Ctx) (d k : Nat) : Bool :=
  ownFreshCore c.prog c.tops c.vmap.isSome c.np c.sum c.rvars c.body d k

/-- (AGORA-1298) `ownFreshD` of the operand `op` (`v<k>`), three moves deep
    (AGORA-1187: a binding given a moved fresh buffer, a move further). -/
def ownFreshB (c : Ctx) (op : W) : Bool :=
  match vref op with
  | some k => ownFreshD c 3 k
  | none => false

/-- (AGORA-1644, the translator's `__agg_let`) How the one `let` of local `k`,
    which nothing assigns whole, binds it: `some none` a literal, `some
    (some j)` the variable `j` handed over, none any other way. -/
def aggLet (body : List (List W)) (k : Nat) : Option (Option Nat) :=
  if body.anyK (fun l => match l with
      | w0 :: w1 :: _ :: _ => w0 == kAssign && varOf w1 == some k
      | _ => false) then none
  else match body.filterK (fun l => match l with
      | w0 :: j :: _ :: _ => w0 == kLet && idOf j == some k
      | _ => false) with
    | [_ :: _ :: w2 :: more] =>
      if w2 == kAgg then some none
      else if w2 == kUse then (match more with
        | [w3] => (vref w3).mapK some
        | _ => none)
      else none
    | _ => none

/-- (AGORA-1644, the translator's `__own_root`) Is variable `k` a struct of the
    frame's own: a `sink` or `inout` parameter, or a local that its one `let`
    binds to a literal of the body (or to a temporary so bound) and nothing
    assigns whole? -/
def ownRootCore (np : Nat) (sum : Summary) (rvars : VTab) (body : List (List W)) (k : Nat) : Bool :=
  match (lastVar rvars k).mapK (·.2.1) with
  | none => false
  | some 0 => bitB (flagsCore np sum rvars k) 1 || bitB (flagsCore np sum rvars k) 2
  | some _ => match aggLet body k with
    | some none => true
    | some (some j) => (lastVar rvars j).mapK (·.2.1) == some 2 && aggLet body j == some none
    | none => false

/-- `ownRootCore` of a function's context. -/
def ownRootB (c : Ctx) (k : Nat) : Bool := ownRootCore c.np c.sum c.rvars c.body k

/-- (AGORA-1644, the translator's `__own_place`) Is the place `op` the frame's
    own: a buffer that `ownFreshB` takes, or what a field of a struct of its
    own holds (`ownRootB`), however deep? A borrow of a field is as fresh as
    one of the struct, whatever a field beside it views. -/
def ownPlaceB (c : Ctx) (op : W) : Bool :=
  if (vref op).isSome then ownFreshB c op
  else hasSlash op && match rootOf op with
    | some k => ownRootB c k
    | none => false

/-- (AGORA-1677, the translator's `__cursor_let`) Is variable `k` a `: ~`
    cursor over another binding: bound by `let k use vY` of a parameter or a
    local, and mutable? -/
def cursorLetB (c : Ctx) (k : Nat) : Bool :=
  c.kind k == some 1 && bitB (baseFlags c.rvars k) 0 &&
    match c.body.findK? (fun l => match l with
        | [w0, w1, w2, _] => w0 == kLet && idOf w1 == some k && w2 == kUse
        | _ => false) with
    | some [_, _, _, w3] => match (vref w3).bind c.kind with
      | some ky => ky == 0 || ky == 1
      | none => false
    | _ => false

/-- The value a push keeps. (AGORA-1644) A struct of numbers alone that a name
    is given is copied, whoever lends it, and the name keeps its own. -/
def pushedS (c : Ctx) (op : W) : M (List (Nat × Rhs) × Nat) := do
  let y ← argvarS c op
  match vref op with
  | some k => if numsFieldB c k then (do
      let r ← M.fresh
      let (pre, z) ← anyNumsS ((c.vl k).getD .int)
      pure ((r, .fst y) :: pre, z)) else pure ([], y)
  | none => pure ([], y)

/-- (AGORA-1677, the translator's `__push_field`) A push of `y` into the Vec
    `v`: `v` itself, or (`fld`) what a struct's field holds, read into `v`:
    through a borrow of it, a change its callers may see but where the struct
    is the frame's own (`own`). -/
def pushAt (fld own : Bool) (v y : Nat) : M Stmt :=
  if fld then do
    let b ← M.fresh
    pure (.letv b (.borrow v) (.edit (!own) b (.push y)))
  else pure (.push v y)

/-- Is `op` a payload a match lends (`payloadLentB`)? -/
def lentPayB (c : Ctx) (op : W) : Bool :=
  match vref op with
  | some k => payloadLentB c.np c.prog c.tops c.cl.tyls c.rvars c.body k
  | none => false

/-- (AGORA-2244) Does the term have a store of `op` over an element of type
    `el` that is no number (`vec_set`, `vec_put`)? The value moves in as a
    push's does, and the one it replaces is dropped. None of a type with a
    destructor (A2 takes it out and drops it by itself), of raw text (the Vec
    keeps a view of it), of a literal, of a cursor, which an earlier or a
    later store may move its owner through (the translator's
    `__store_cursor`), nor of a payload a match lends (`lentPayB`), which
    nurlc copies, but a share, whose copy is one of its own. -/
def storedElB (c : Ctx) (el : Option Ty) (op : W) : Bool :=
  (match el with
    | none => false
    | some (.slice _) => false
    | some (.cell .int) | some (.lk .int) | some (.arc _) => true
    | some e => !e.holdsDtor && !lentPayB c op) && op != kC &&
  !(match vref op with
    | some k => (match lastVar c.rvars k with
        | some (_, _, _, irty) => (startsW irty vecTyB || irty == kString) && (mvRoot c 64 k).isSome
        | none => false)
    | none => false)

/-- A change of the elements of the buffer `y` (the A2 variable the
    argument `op` is read into, `rdF`) through a borrow of it
    (`__edit_through`): `(.letv b (.borrow y) (.edit true b e))`. The
    translator changes a `foreach`'s element through itself (`elems`); the
    subset refuses a change of one instead (a field is none: its temporary
    is fresh). -/
def editS (c : Ctx) (op : W) (y : Nat) (e : Edit) : M Stmt :=
  if (match vref op with | some k => c.elems.containsK k | none => false) then M.fail
  else do
    let b ← M.fresh
    -- (AGORA-1298) through a fresh borrow of the frame's own (`ownPlaceB`):
    -- `edit false`, no change through a borrow its callers see
    pure (.letv b (.borrow y) (.edit (!ownPlaceB c op) b e))

/-- A global's place (`g:<name>`). -/
def globalB : List Nat := [103, 58]

/-- A text written out (`nurl_println`; AGORA-1059: `nurl_print`,
    `nurl_eprint`, `nurl_eprintln`): it reads its argument (a literal:
    nothing): a view's length, an owner's, anything else's value. -/
def textOutP (c : Ctx) (ops : List W) (x0 : Option Nat) (rest : Stmt) :
    M (List (Nat × Rhs) × Stmt) :=
  match ops, x0 with
  -- (AGORA-1187: or a global's text, a constant from a literal: static
  -- text, nothing of memory to read)
  | [o0], none => if o0 == kC || startsB o0 globalB then pure ([], rest) else do
      let (fp, y) ← rdF c o0
      let e ← (match rdTy c o0 with
        | some (.slice _) => pure (Expr.slen y)
        | some (.vec _) => pure (.len y)
        | some _ => pure (.var y)
        | none => M.fail)
      let tt ← M.fresh
      pure (fp, .letv tt (.expr e) rest)
  | _, _ => M.fail

/-- A number written out (step 6, `nurl_println_int`; AGORA-1059:
    `nurl_print_int`, `nurl_eprint_int`, `nurl_eprintln_int`): it reads a
    number, nothing of memory past the read (a literal: nothing); a `let x`
    of it is refused (stricter: the translator falls through to a call,
    which drops `x`). A field's number (AGORA-1187) is read through the
    struct's pairs into a temporary first (`operandP`). -/
def numOutP (c : Ctx) (ops : List W) (x0 : Option Nat) (rest : Stmt) :
    M (List (Nat × Rhs) × Stmt) :=
  match ops, x0 with
  | [o0], none => if o0 == kC then pure ([], rest) else do
      let y ← M.fresh
      let (pre, e) ← operandP c o0
      pure (pre, .letv y (.expr e) rest)
  | _, _ => M.fail

/-- A fresh buffer copied from the text it reads (`string_from`;
    AGORA-1059: `nurl_strdup`). -/
def freshCopyP (c : Ctx) (ops : List W) (x0 : Option Nat) (rest : Stmt) :
    M (List (Nat × Rhs) × Stmt) :=
  match ops with
  | [o0] => do
    let x ← xfS x0
    readWrap c o0 (newS c x .int rest)
  | _ => M.fail

/-- Is a copy of a value of type `t` the one `deepCopy` makes: of all but
    text and a buffer of numbers, which is fresh of any content? -/
def byPartsB : Ty → Bool
  | .vec .int => false
  | .prod _ _ | .sum _ _ | .vec _ | .int | .arc _ | .cell .int | .lk .int => true
  | _ => false

/-- (AGORA-1187) `nurl_strdup` of a variable holding a struct, or a `Vec`
    of other than numbers (AGORA-2246: or a handle, or an enum with no
    payload): nurlc's value clone, a deep copy (`deepCopy`);
    of anything else, a fresh buffer (`freshCopyP`). -/
def strdupP (c : Ctx) (ops : List W) (x0 : Option Nat) (rest : Stmt) :
    M (List (Nat × Rhs) × Stmt) :=
  match ops with
  | [o0] =>
    match vref o0, rdTy c o0 with
    | some _, some ty =>
      if byPartsB ty then do
        let x ← xfS x0
        let y ← rdS c o0
        let st ← deepCopy x y ty rest
        pure ([], st)
      else freshCopyP c ops x0 rest
    | _, _ => freshCopyP c ops x0 rest
  | _ => freshCopyP c ops x0 rest

/-- A call's answer that is a number the model does not track (`.any`),
    bound where the call has a variable. -/
def anyS (x0 : Option Nat) (rest : Stmt) : Stmt :=
  match x0 with
  | none => rest
  | some x => .letv x (.expr .any) rest

/-- A length read (`vec_len`, `string_len`: `.len`). -/
def lenP (c : Ctx) (ops : List W) (x0 : Option Nat) (rest : Stmt) :
    M (List (Nat × Rhs) × Stmt) :=
  match ops with
  | [o0] => if o0 == kC then M.fail else do
      let x ← xfS x0
      let (fp, y) ← rdF c o0
      -- (AGORA-1054) a buffer held as a view, a lending capture: `slen`
      let sl := match vref o0 with
        | some k => c.lv.containsK k
        | none => false
      pure (fp, .letv x (.expr (if sl then .slen y else .len y)) rest)
  | _ => M.fail

/-- A buffer freed by hand (`vec_free`, `string_free`: `.free`). -/
def freeP (c : Ctx) (ops : List W) (x0 : Option Nat) (rest : Stmt) :
    M (List (Nat × Rhs) × Stmt) :=
  match ops, x0 with
  | [o0], none => if o0 == kC then M.fail else do
      -- (AGORA-1054: in a returned closure's code, of a copy of an owned
      -- capture, bound around the statement: `envOwnCopy`)
      let k ← M.lift (vref o0)
      let (y, cps) ← envOwnCopy c k
      pure ([], wrapCopies cps (seqS (.free y) rest))
  | _, _ => M.fail

/-- A view of the text or of the Vec's elements (`string_data`,
    `slice_from_vec`: `.view`); `ok`: a slice of a Vec of numbers only (the
    translator also slices a Vec of buffers), `string_data` always. -/
def viewP (ok : Bool) (c : Ctx) (ops : List W) (x0 : Option Nat) (rest : Stmt) :
    M (List (Nat × Rhs) × Stmt) :=
  match ops with
  | [o0] =>
    if o0 == kC || !ok then M.fail else do
      let x ← xfS x0
      let (fp, y) ← rdF c o0
      pure (fp, .letv x (.view y) rest)
  | _ => M.fail

/-- (the translator's `__vec_elem` of a `vec_at__…`) The type of the element
    the name `fb` names. -/
def atElemTy (c : Ctx) (fb : List Nat) : Option Ty :=
  match elemTy (fb.drop 8) with
  | some e => some e
  | none => if (fb.drop 8).isEmpty then none else tyOf c.cl (elemW c.cl.tyls (fb.drop 8))

/-- (AGORA-1716) Is `f` a `vec_at` of an element that is lent: neither a
    number nor a view, read out as it is? -/
def atLentB (c : Ctx) (f : W) : Bool :=
  (prefixN vecAtB (wordOf f) && match atElemTy c (wordOf f) with
    | some .int => false
    | some (.slice .int) => false
    | _ => true) ||
  -- (AGORA-1738: or an `arc_get` of a payload that is no number)
  (prefixN arcGetB (wordOf f) && match tyOf c.cl (encB (arcPfxB ++ (wordOf f).drop 9)) with
    | some (.arc .int) => false
    | _ => true)

/-- The `vec_…` calls (`intrP`). -/
def intrVecP (c : Ctx) (fb : List Nat) (ops : List W) (x0 : Option Nat) (rest : Stmt) :
    M (List (Nat × Rhs) × Stmt) :=
  if prefixN vecNewB fb then
    -- (AGORA-1187) an element of another type: the type its name names
    -- (`__vec_elem`: a `String`, a struct)
    match ops, (match elemTy (fb.drop 9) with
        | some e => some e
        | none => if (fb.drop 9).isEmpty then none else tyOf c.cl (elemW c.cl.tyls (fb.drop 9))) with
    | [], some el => do
        let x ← xfS x0
        pure ([], newS c x el rest)
    | _, _ => M.fail
  else if prefixN vecWithCapB fb then
    -- (AGORA-1187) of numbers: the capacity read (a literal: nothing), then
    -- `withCapS` (the translator's `vec_with_cap__` rule)
    match ops with
    | [o] =>
      if !intTyB (fb.drop 14) then M.fail else do
        let x ← xfS x0
        let (pre, _) ← operandP c o
        let b ← M.fresh
        let cc ← M.litTemp
        let k ← M.fresh
        pure (pre, withCapS c x b k cc .int rest)
    | _ => M.fail
  else if prefixN vecPushB fb then
    match ops, x0 with
    | [o0, o1], none => do
      -- (AGORA-1677) the Vec a field of a struct holds: the field read
      -- through the pairs, then the push through a borrow of it (`pushAt`);
      -- a number a field holds, read out the same way
      let fld := hasSlash o0
      let (fpv, v) ← (if fld then fieldTemp c o0 else do pure ([], ← argvarS c o0))
      -- (AGORA-2233) a name with an owner beside it: the owner's value, or a copy
      if let some (k, o) := (vref o1).bind fun k => (ownHand c k).mapK (k, ·) then
        if fld then M.fail
        let (h, cps) ← ownHandVar c k o
        return ([], wrapCopies cps (seqS (.push v h) rest))
      let (fpy, y) ← (if hasSlash o1 && intTyB (fb.drop 10) then numFieldS c o1 else pushedS c o1)
      let fp0 := fpv ++ fpy
      -- (AGORA-1187) an element of another type: the type its name names
      -- (`__vec_elem`: a `String`, a struct), pushed as it is; where the
      -- translator may move an owner through a cursor over it
      -- (`__mv_operand`, which reads the push's line), refused (stricter)
      let el := match elemTy (fb.drop 10) with
        | some e => some e
        | none => if (fb.drop 10).isEmpty then none else tyOf c.cl (elemW c.cl.tyls (fb.drop 10))
      let cur := match vref o1 with
        | some k => (match lastVar c.rvars k with
            | some (_, _, _, irty) => (startsW irty vecTyB || irty == kString) && (mvRoot c 64 k).isSome
            | none => false)
        | none => false
      -- (A2 ends a cursor over the struct with such a push, and has none of
      -- a value with a destructor)
      let own := fld && ((rootOf o0).mapK (ownRootB c)).getD false
      if fld && (((rootOf o0).mapK (cursorLetB c)).getD true || (el.mapK (·.holdsDtor)).getD false) then M.fail
      -- (AGORA-2259) the element of a loop: the Vec it lies in keeps its own, and
      -- the one it is pushed into is given a copy
      if let some t := (vref o1).bind (loopElem c) then
        if el.isNone then M.fail
        let d ← M.fresh
        return (fp0, ← deepCopy d y t (seqS (← pushAt fld own v d) rest))
      match el with
      | some .int => do pure (fp0, seqS (← pushAt fld own v y) rest)
      | some (.slice _) =>
        -- raw text pushed where it is held in a value: the Vec keeps a
        -- view of it (owned text is viewed first); no literal
        if o1 == kC then M.fail
        else match (vref o1).bind c.vl with
          | some (.vec .int) => if freshTextB c o1 then M.fail else do
            let tt ← M.fresh
            if fld && ((rootOf o0).mapK (fun r => decide (r < c.np))).getD true then M.fail
            pure (fp0, .letv tt (.view y) (seqS (← pushAt fld own v tt) rest))
          | some _ => do
            if fld && ((rootOf o0).mapK (fun r => decide (r < c.np))).getD true then M.fail
            pure (fp0, seqS (← pushAt fld own v y) rest)
          | none => M.fail
      -- (AGORA-1187) a library handle's share a match lends (`payloadLentB`),
      -- kept by the Vec: a share of its own (the translator's rule)
      | some x@(.cell .int) | some x@(.lk .int) | some x@(.arc _) =>
        if cur || o1 == kC then M.fail
        else if (match vref o1 with
            | some k => payloadLentB c.np c.prog c.tops c.cl.tyls c.rvars c.body k
            | none => false) then do
          let cv ← M.fresh
          pure (fp0, .letv cv (match x with | .arc _ => .arcClone y | .cell _ => .cellClone y | _ => .lockClone y) (seqS (← pushAt fld own v cv) rest))
        else do pure (fp0, seqS (← pushAt fld own v y) rest)
      | some _ => if cur || o1 == kC then M.fail else do pure (fp0, seqS (← pushAt fld own v y) rest)
      | none => M.fail
    | _, _ => M.fail
  else if prefixN vecLenB fb then lenP c ops x0 rest
  else if prefixN vecFreeB fb then freeP c ops x0 rest
  else if prefixN vecGetB fb then
    -- (AGORA-1329) `vec_get` of numbers: the index bound, `None` made, and
    -- in bounds the element read into `Some` (`B.vec_get_refines`; the
    -- translator's `vec_get__` rule)
    match ops with
    | [o0, o1] => if o0 == kC || !intTyB (fb.drop 9) then M.fail else do
        let x ← xfS x0
        let (pre, i) ← operandP c o1
        let (fp, y) ← rdF c o0
        let k ← M.fresh
        let z ← M.fresh
        let e ← M.fresh
        pure (fp, wrapPre pre (.letv k (.expr i) (.letv z (.expr (.lit 0)) (.letv x (.inl z .int)
          (seqS (.ite (.lt (.var k) (.len y)) (.letv e (.at y (.var k)) (.assign x (.inr .int e))) .skip)
            rest)))))
    | _ => M.fail
  else if prefixN vecAtB fb then
    -- a bounds-checked read of an element, lent (`.at`). (AGORA-1338) An
    -- element of another type is the type its name names (`__vec_elem`),
    -- read out as it is where that is a number (an enum of numbers alone)
    -- or a view; any other element is lent, and read only where nurlc reads
    -- it in place (AGORA-1716: `lentTakenOk`, asked in `callAny`)
    match ops with
    | [o0, o1] => if o0 == kC || (atElemTy c fb).isNone then M.fail else do
        let (pre, i) ← operandP c o1
        -- (AGORA-1644: a lending capture is a view, `lendCaps`: its element
        -- is read as a slice's)
        let lent := match vref o0 with
          | some k => c.lv.containsK k
          | none => false
        match x0 with
        | none => do
          let tt ← M.fresh
          let (fp, y) ← rdF c o0
          pure (fp, wrapPre pre (seqS (.letv tt (if lent then .sat y i else .at y i) .skip) rest))
        | some x => do
          let (fp, y) ← rdF c o0
          pure (fp, wrapPre pre (.letv x (if lent then .sat y i else .at y i) rest))
    | _ => M.fail
  else if prefixN vecClearB fb || prefixN vecTruncB fb then
    -- the Vec changed through a borrow: its elements past the new length
    -- dropped; a `let x` of it is any number
    let clear := prefixN vecClearB fb
    match (if clear then (match ops with | [o0] => some (o0, none) | _ => none)
           else (match ops with | [o0, o1] => some (o0, some o1) | _ => none)) with
    | some (o0, o1) => if o0 == kC then M.fail else do
        let (pre, i) ← (match o1 with
          | none => pure ([], .lit 0)
          | some w => operandP c w)
        let (fp, y) ← rdF c o0
        let st ← editS c o0 y (.trunc i)
        let rs := match x0 with
          | none => rest
          | some x => .letv x (.expr .any) rest
        pure (fp, wrapPre pre (seqS st rs))
    | none => M.fail
  else if prefixN vecSetB fb || prefixN vecPutB fb then
    -- (AGORA-1102) a number stored at an index through a borrow, the
    -- element it replaces dropped (`.edit … (.set i e)`,
    -- `B.vec_set_refines`); `vec_put`'s length check panics first, before
    -- anything changes (`B.vec_put_refines`), and gives no value
    let put := prefixN vecPutB fb
    match ops with
    | [o0, o1, o2] =>
      let num := intTyB (fb.drop 9)
      let el := if num then some Ty.int else match elemTy (fb.drop 9) with
        | some e => some e
        | none => if (fb.drop 9).isEmpty then none else tyOf c.cl (elemW c.cl.tyls (fb.drop 9))
      if o0 == kC || (put && x0.isSome) || !(num || storedElB c el o2) then M.fail else do
        let (pre, i) ← operandP c o1
        let e ← argvarS c o2
        let (fp, y) ← rdF c o0
        -- (AGORA-2244) a share a match lends: one of its own
        let shr := !num && lentPayB c o2
        -- (AGORA-2151: into a parameter only so changed, a read of it: the
        -- buffer is live. AGORA-2258: or a number into a field of one)
        let st ← (if num && (rootOf o0).any (c.nw.containsK ·) then do
            let b ← M.fresh
            pure (.letv b (.at y .any) .skip)
          else match (if shr then el else none) with
          | some (.cell .int) => do
            let cv ← M.fresh
            pure (.letv cv (.cellClone e) (← editS c o0 y (.set i cv)))
          | some (.lk .int) => do
            let cv ← M.fresh
            pure (.letv cv (.lockClone e) (← editS c o0 y (.set i cv)))
          | some (.arc _) => do
            let cv ← M.fresh
            pure (.letv cv (.arcClone e) (← editS c o0 y (.set i cv)))
          | _ => editS c o0 y (.set i e))
        let rs := match x0 with
          | none => rest
          | some x => .letv x (.expr .any) rest
        pure (fp, wrapPre pre (seqS (if put then .ite .any st .panic else st) rs))
    | _ => M.fail
  else if prefixN vecReserveB fb || prefixN vecShrinkB fb then
    -- the buffer may move, its length unchanged: a push and a cut back to
    -- the length it had, through a borrow; of a Vec of numbers
    let res := prefixN vecReserveB fb
    match x0, (if res then (match ops with | [o0, o1] => some (o0, some o1) | _ => none)
               else (match ops with | [o0] => some (o0, none) | _ => none)) with
    | none, some (o0, o1) =>
      if o0 == kC || !intTyB (if res then fb.drop 13 else fb.drop 19) then M.fail else do
        let pre ← (match o1 with
          | some w => do
            let (p, _) ← operandP c w
            pure p
          | none => pure [])
        let b ← M.fresh
        let cc ← M.litTemp
        let k ← M.fresh
        let (fp, y) ← rdF c o0
        -- (AGORA-1298: through a fresh borrow of the frame's own, `edit false`)
        let eb := !ownPlaceB c o0
        let body : Stmt := .letv b (.borrow y) (.letv k (.expr (.len b))
          (.seq (.edit eb b (.push cc)) (.edit eb b (.trunc (.var k)))))
        -- a reserve's size checks may panic, before anything changes
        -- (`B.vec_reserve_refines`): which one runs is a number A2 does
        -- not track
        pure (fp, wrapPre pre (seqS (if res then .ite .any body .panic else body) rest))
    | _, _ => M.fail
  else M.fail

/-- The `nurl_…` calls (`intrP`): the names the subset had first, then the
    runtime's calls that only read (AGORA-1059), whose tests cost the older
    names nothing. -/
def intrNurlP (c : Ctx) (fb : List Nat) (ops : List W) (x0 : Option Nat) (rest : Stmt) :
    M (List (Nat × Rhs) × Stmt) :=
  if fb == strCatB then
    match ops with
    | [o0, o1] => do
      let x ← xfS x0
      let (p0, st) ← readWrap c o0 (newS c x .int rest)
      let (p1, st') ← readWrap c o1 st
      pure (p0 ++ p1, st')
    | _ => M.fail
  else if fb == readLineB then
    -- (AGORA-1187) a line of stdin: a fresh string (`B.nurl_read_line_refines`)
    match ops with
    | [] => do
      let x ← xfS x0
      pure ([], newS c x .int rest)
    | _ => M.fail
  else if fb == readFileB then
    -- (AGORA-1187) a file's text: a fresh string, its path read first,
    -- checked live (`B.nurl_read_file_refines`)
    match ops with
    | [o0] => do
      let x ← xfS x0
      readWrap c o0 (newS c x .int rest)
    | _ => M.fail
  else if fb == strLenB then
    match ops with
    | [o0] => if o0 == kC then M.fail else do
        let x ← xfS x0
        let (fp, e) ← readP c o0
        pure (fp, .letv x (.expr e) rest)
    | _ => M.fail
  else if fb == printlnB then textOutP c ops x0 rest
  else if fb == printlnIntB then numOutP c ops x0 rest
  else if fb == printB || fb == eprintB || fb == eprintlnB then textOutP c ops x0 rest
  else if textCmpB.containsK fb || fb == strToIntB then
    -- it reads its text arguments, each read checked live, and answers a
    -- number the model does not track
    if ops.length != (if fb == strToIntB then 1 else 2) then M.fail
    else readsWrap c ops (anyS x0 rest)
  else if fb == strIntB || fb == strFloatB || fb == argvGetB then
    -- a number's digits: a fresh string, the number read first (AGORA-1187:
    -- a double's too, `nurl_str_float`, and an argument's text,
    -- `nurl_argv_get`, the index read first)
    match ops with
    | [o0] => do
      let x ← xfS x0
      if o0 == kC then pure ([], newS c x .int rest) else do
        let y ← M.fresh
        -- (a number field read through the pairs into a temporary first)
        let (fp, e) ← operandP c o0
        pure (fp, .letv y (.expr e) (newS c x .int rest))
    | _ => M.fail
  else if fb == printIntB || fb == eprintIntB || fb == eprintlnIntB then numOutP c ops x0 rest
  else if fb == strCat3B || fb == strCat4B then
    -- a fresh string from the ones it reads, each read checked live
    if ops.length != (if fb == strCat3B then 3 else 4) then M.fail
    else do
      let x ← xfS x0
      readsWrap c ops (newS c x .int rest)
  else if fb == strdupB then strdupP c ops x0 rest
  else if fb == strGetB then
    -- (AGORA-1337) the byte at an index of a text, or 0 (no panic): as
    -- `slice_byte`'s, the index's operand read first (a field's
    -- projection, checked live: `operandP`), then the text's read, checked
    -- live, then a number the model does not track (`B.nurl_str_get_refines`)
    match ops with
    | [o0, o1] => do
        let (pre, _) ← operandP c o1
        let (p0, st) ← readsWrap c [o0] (anyS x0 rest)
        pure (p0, wrapPre pre st)
    | _ => M.fail
  else if fb == isNanB || fb == isInfB then
    -- (AGORA-1310) the runtime's class of a double: the number read, then a
    -- number the model does not track
    -- (`numReadsS`'s read, of its one operand: a literal, nothing)
    match ops with
    | [o] =>
      if o == kC then pure ([], anyS x0 rest) else do
        let y ← M.fresh
        let e ← M.lift (operandE c o)
        pure ([], .letv y (.expr e) (anyS x0 rest))
    | _ => M.fail
  else if fb == freeCountB || fb == allocCountB || fb == argvCountB then
    -- the runtime's counters, and (AGORA-1187) the count of the process's
    -- arguments: a number the model does not track
    match ops with
    | [] => pure ([], anyS x0 rest)
    | _ => M.fail
  else M.fail

/-- The `string_…` calls (`intrP`). -/
def intrStringP (c : Ctx) (fb : List Nat) (ops : List W) (x0 : Option Nat) (rest : Stmt) :
    M (List (Nat × Rhs) × Stmt) :=
  if fb == stringLenB then lenP c ops x0 rest
  else if fb == stringNewB then
    -- (AGORA-1306) an empty string: a fresh buffer (`B.string_new_refines`)
    match ops with
    | [] => do
      let x ← xfS x0
      pure ([], newS c x .int rest)
    | _ => M.fail
  else if fb == stringWithCapB then
    -- (AGORA-1306) an empty string with room: the count read first (a
    -- number: a field's projection, checked live), then the count or size
    -- check's panic, or a fresh buffer (`B.string_with_cap_refines`)
    match ops with
    | [o0] => do
      let x ← xfS x0
      let (pre, _) ← operandP c o0
      pure ([], wrapPre pre (.ite .any (newS c x .int rest) .panic))
    | _ => M.fail
  else if fb == stringEqB then
    -- (AGORA-1306) two strings compared: each read, checked live, then a
    -- number the model does not track (`B.string_eq_refines`)
    if ops.length != 2 then M.fail else readsWrap c ops (anyS x0 rest)
  else if fb == stringGetB then
    -- (AGORA-1327) the byte at an index of a string, or 0 (no panic): as
    -- `nurl_str_get`'s, the index's operand read first (a field's
    -- projection, checked live: `operandP`), then the string's read
    -- (its length), checked live, then a number the model does not track
    -- (`B.string_get_refines`)
    match ops with
    | [o0, o1] => do
        let (pre, _) ← operandP c o1
        let (p0, st) ← readsWrap c [o0] (anyS x0 rest)
        pure (p0, wrapPre pre st)
    | _ => M.fail
  else if fb == stringFromSliceB then
    -- (AGORA-1312) a window of a view copied into a fresh string: its two
    -- numbers' operands read first (a field's projection, checked live:
    -- `operandP`), then a fresh buffer bound as `string_from`'s, the view
    -- read before it, checked live (`B.string_from_slice_refines`)
    match ops with
    | [o0, o1, o2] => do
        let x ← xfS x0
        let (p1, _) ← operandP c o1
        let (p2, _) ← operandP c o2
        let (p0, st) ← readsWrap c [o0] (newS c x .int rest)
        pure (p0, wrapPre (p1 ++ p2) st)
    | _ => M.fail
  else if fb == stringSubstrB then
    -- (AGORA-1187) a window of a string copied into a fresh one: its two
    -- numbers' operands read first (a field's projection, checked live:
    -- `operandP`), then a fresh buffer bound as `string_from`'s, the
    -- string read before it, checked live (`B.string_substr_refines`)
    match ops with
    | [o0, o1, o2] => do
        let x ← xfS x0
        let (p1, _) ← operandP c o1
        let (p2, _) ← operandP c o2
        let (p0, st) ← readWrap c o0 (newS c x .int rest)
        pure (p0, wrapPre (p1 ++ p2) st)
    | _ => M.fail
  else if fb == stringToLowerB || fb == stringToUpperB then
    -- (AGORA-1187) a string's bytes mapped into a fresh one: as
    -- `string_from`'s, the string read, checked live, then a fresh buffer
    -- (`B.string_to_lower_refines`, `B.string_to_upper_refines`)
    freshCopyP c ops x0 rest
  else if fb == stringFreeB then freeP c ops x0 rest
  else if fb == stringFromB then freshCopyP c ops x0 rest
  else if fb == stringDataB then viewP true c ops x0 rest
  else if fb == stringPushStrB then
    -- the String grows through a borrow, then the text's bytes are read
    match ops, x0 with
    | [o0, o1], none => if o0 == kC then M.fail else do
        let cc ← M.litTemp
        let (fp0, y0) ← rdF c o0
        let st ← editS c o0 y0 (.push cc)
        if o1 == kC then pure (fp0, seqS st rest)
        else do
          let (fp1, e) ← readP c o1
          let tt ← M.fresh
          pure (fp0 ++ fp1, seqS (.seq st (.letv tt (.expr e) .skip)) rest)
    | _, _ => M.fail
  else if fb == stringPushCharB || fb == stringPushIntB then
    -- (AGORA-1015) the String grows by one byte through a borrow; the byte
    -- is a number the model does not track, its operand read first (a
    -- field's projection, checked live: `operandP`). (AGORA-1306) A
    -- number's decimal text appended is the same push
    -- (`B.string_push_int_refines`): A2 does not hold the bytes
    match ops, x0 with
    | [o0, o1], none => if o0 == kC then M.fail else do
        let (pre, _) ← operandP c o1
        let cc ← M.litTemp
        let (fp0, y0) ← rdF c o0
        let st ← editS c o0 y0 (.push cc)
        pure (fp0, wrapPre pre (seqS st rest))
    | _, _ => M.fail
  else M.fail

/-- The `slice_…` calls (`intrP`). -/
def intrSliceP (c : Ctx) (fb : List Nat) (ops : List W) (x0 : Option Nat) (rest : Stmt) :
    M (List (Nat × Rhs) × Stmt) :=
  if prefixN sliceFromVecB fb then viewP (intTyB (fb.drop 16)) c ops x0 rest
  else if fb == sliceByteB then
    -- (AGORA-1015) the byte at an index of the view, or 0 past its end (no
    -- panic): the view's read, checked live, then a number the model does
    -- not track; the index is a number, its operand read first (a field's
    -- projection, checked live: `operandP`)
    match ops with
    | [o0, o1] => do
        let (pre, _) ← operandP c o1
        let (p0, st) ← readsWrap c [o0] (anyS x0 rest)
        pure (p0, wrapPre pre st)
    | _ => M.fail
  else if fb == sliceIndexUnquotedB then
    -- (AGORA-1312) the first index of the view at or past a number holding
    -- a quote, a backslash or a control byte, or -1: as `slice_byte`'s, the
    -- two numbers' operands read first (a field's projection, checked live:
    -- `operandP`), then the view's read, checked live, then a number the
    -- model does not track (`B.slice_index_unquoted_refines`)
    match ops with
    | [o0, o1, o2] => do
        let (p1, _) ← operandP c o1
        let (p2, _) ← operandP c o2
        let (p0, st) ← readsWrap c [o0] (anyS x0 rest)
        pure (p0, wrapPre (p1 ++ p2) st)
    | _ => M.fail
  else if fb == sliceOfStrB then
    -- (AGORA-1187) the text's view, measured: a copy of a view argument;
    -- owned text is handed to it as a view first (`B.slice_of_str_refines`)
    match ops with
    | [o0] => if o0 == kC then do
        -- (a literal: its static text, `Rhs.slit`, of no bytes here)
        let x ← xfS x0
        let t ← M.fresh
        pure ([], .letv t (.slit []) (.letv x (.var t) rest))
      else do
        let x ← xfS x0
        let (fp, y) ← rdF c o0
        match rdTy c o0 with
        | some (.slice .int) => pure (fp, .letv x (.var y) rest)
        | some (.vec .int) => do
          let t ← M.fresh
          pure (fp, .letv t (.view y) (.letv x (.var t) rest))
        | _ => M.fail
    | _ => M.fail
  else if prefixN sliceLenB fb then
    match ops with
    | [o0] => if o0 == kC then M.fail else do
        let x ← xfS x0
        let (fp, y) ← rdF c o0
        pure (fp, .letv x (.expr (.slen y)) rest)
    | _ => M.fail
  else M.fail

/-- The `chan_…` calls (`intrP`, step 9). -/
def intrChanP (c : Ctx) (fb : List Nat) (ops : List W) (x0 : Option Nat) (rest : Stmt) :
    M (List (Nat × Rhs) × Stmt) :=
  if prefixN chanNewB fb then
    -- (step 9) a lock block of a fresh queue and a 0 flag (A3.4)
    match ops with
    | [] => do
      let x ← xfS x0
      let q ← M.fresh
      let k ← M.fresh
      let pp ← M.fresh
      let el ← M.lift (chanElemTy c.cl.tyls c.cl.dts (fb.drop 10))
      pure ([], .letv q (.new el) (.letv k (.expr (.lit 0)) (.letv pp (.pair q k)
        (letvS c x (.lockNew (.prod (.vec el) .int) pp) rest))))
    | _ => M.fail
  else if prefixN chanSendB fb then
    -- the value moves to the back of the queue (an untracked number a
    -- temporary of its own), as `vec_push` takes it
    match ops with
    | [o0, o1] => if o0 == kC then M.fail else do
        let _ ← M.lift (chanElemTy c.cl.tyls c.cl.dts (fb.drop 11))
        let y ← argvarS c o1
        let x ← xfS x0
        let (fp, ch) ← rdF c o0
        pure (fp, .letv x (.chanSend ch y) rest)
    | _ => M.fail
  else if prefixN chanRecvB fb || prefixN chanTryRecvB fb then
    -- the head moves out as `some`, or `none`: an owned option (`true`:
    -- it waits)
    match ops with
    | [o0] => if o0 == kC then M.fail else do
        let x ← xfS x0
        let (fp, y) ← rdF c o0
        pure (fp, .letv x (.chanRecv (prefixN chanRecvB fb) y) rest)
    | _ => M.fail
  else if prefixN chanCloseB fb then
    match ops with
    | [o0] => if o0 == kC then M.fail else do
        let x ← xfS x0
        let (fp, y) ← rdF c o0
        pure (fp, .letv x (.chanClose y) rest)
    | _ => M.fail
  else M.fail

/-- `Channel_share` (`intrP`, step 9). -/
def intrShareP (c : Ctx) (fb : List Nat) (ops : List W) (x0 : Option Nat) (rest : Stmt) :
    M (List (Nat × Rhs) × Stmt) :=
  if prefixN chanShareB fb then
    -- a new share of the channel's lock block
    match ops with
    | [o0] => if o0 == kC then M.fail else do
        let x ← xfS x0
        let (fp, y) ← rdF c o0
        pure (fp, .letv x (.lockClone y) rest)
    | _ => M.fail
  else M.fail

/-- `thread_spawn_owned` and `thread_join` (`intrP`, step 10). -/
def intrThreadP (c : Ctx) (f : W) (ops : List W) (x0 : Option Nat) (rest : Stmt) :
    M (List (Nat × Rhs) × Stmt) :=
  if c.cl.thr && f == kSpawnW then
    -- (step 10) a spawn is a call of the closure code's spawn wrapper (A3
    -- runs a call of a spawned function as a new thread, the call's
    -- temporary set to 0); the closure moves to it (its `sink` parameter),
    -- and the result is the ok variant around a handle (a number)
    match ops with
    | [op] => do
      let id ← M.lift (vref op)
      let (_, code) ← M.lift (c.sv.findK? (·.1 == id))
      let wj ← M.lift (indexOf c.cl.spawned code)
      let σ ← M.lift (match c.vl id with | some (.fn [σ] .send) => some σ | _ => none)
      M.spawnAt wj σ
      let tt ← M.fresh
      let w := c.cl.base + c.cl.tys.length + wj
      match x0 with
      | none => pure ([], .letcall tt w [c.var id] rest)
      | some x => do
        let u ← M.fresh
        let e ← M.lift (tyOf c.cl kThreadErrW)
        pure ([], .letcall tt w [c.var id] (.letv u (.expr (.lit 0)) (.letv x (.inr e u) rest)))
    | _ => M.fail
  else if c.cl.thr && f == kJoinW then
    -- a join reads the handle (a number) and answers a number
    match ops with
    | [op] => do
      let y ← M.lift ((vref op).mapK c.var)
      let u ← M.fresh
      match x0 with
      | none => pure ([], .letv u (.expr (.var y)) rest)
      | some x => pure ([], .letv u (.expr (.var y)) (.letv x (.expr .any) rest))
    | _ => M.fail
  else M.fail

/-- (AGORA-1187) The reads of a host call's numbers, in order (a literal:
    nothing), each into a fresh variable, around `st`. -/
def numReadsS (c : Ctx) : List W → Stmt → M Stmt
  | [], st => pure st
  | o :: os, st => if o == kC then numReadsS c os st else do
      let y ← M.fresh
      let e ← M.lift (operandE c o)
      let st' ← numReadsS c os st
      pure (.letv y (.expr e) st')

/-- The host's canvas and audio calls (`intrP`; AGORA-1187). -/
def intrHostP (c : Ctx) (fb : List Nat) (ops : List W) (x0 : Option Nat) (rest : Stmt) :
    M (List (Nat × Rhs) × Stmt) :=
  if hostNumB.containsK (fb, ops.length) then do
    let st ← numReadsS c ops (anyS x0 rest)
    pure ([], st)
  else if fb == canvasOpenB then
    match ops with
    | [_, _] => do
      let x ← xfS x0
      let st ← numReadsS c ops (.seq (.ite .any .skip .panic) (.letv x (.new .int) rest))
      pure ([], st)
    | _ => M.fail
  else if fb == canvasPresentB || fb == audioOutPushB then textOutP c ops x0 rest
  else M.fail

/-- A host call's operands in order around `st` (`__host_args`): a number
    read; a text's or a `Vec`'s length read; a `Vec` changed through a
    borrow, an element of it any number (as `vec_set`'s, `editS`). A literal
    number or text is nothing to read. -/
def hostArgsS (c : Ctx) : List (HostArg × W) → Stmt → M (List (Nat × Rhs) × Stmt)
  | [], st => pure ([], st)
  | (.num, o) :: r, st => if o == kC then hostArgsS c r st else do
      let (pre, e) ← operandP c o
      let y ← M.fresh
      let (fp, st') ← hostArgsS c r st
      pure (fp, wrapPre pre (.letv y (.expr e) st'))
  | (.text, o) :: r, st => if o == kC then hostArgsS c r st else do
      let tt ← M.fresh
      let (p0, e) ← readP c o
      let (fp, st') ← hostArgsS c r st
      pure (p0 ++ fp, .letv tt (.expr e) st')
  | (.vec, o) :: r, st => if o == kC then M.fail else do
      let tt ← M.fresh
      let (p0, e) ← readP c o
      let (fp, st') ← hostArgsS c r st
      pure (p0 ++ fp, .letv tt (.expr e) st')
  | (.fill, o) :: r, st => if o == kC then M.fail else do
      let cc ← M.litTemp
      let (p0, y) ← rdF c o
      let ed ← editS c o y (.set .any cc)
      let (fp, st') ← hostArgsS c r st
      pure (p0 ++ fp, seqS ed st')

/-- A call of the host by number (`intrP`; AGORA-1615): what it does with
    each operand, then a number the model does not track. -/
def intrHostioP (c : Ctx) (fb : List Nat) (ops : List W) (x0 : Option Nat) (rest : Stmt) :
    M (List (Nat × Rhs) × Stmt) :=
  match hostCallB.findK? (·.1 == fb) with
  | some e => if e.2.length == ops.length then hostArgsS c (e.2.zip ops) (anyS x0 rest) else M.fail
  | none => M.fail

/-! #### Foreign functions of numbers alone (AGORA-1307)

The C library's mathematics (libm) and the C runtime's clocks, sleep, fiber questions and
deterministic `exp`/`log` (`__ffi_num_ar` in the translator; each an
`assumed` row of `B.summaryTable`): each reads the numbers it is handed and
answers a number, and reads or writes no memory of the program's, keeps
nothing and allocates nothing. A call of one is the reads of its numbers,
then a number the model does not track, as a host call's (`intrHostP`). It
is told by the callee's summary, `ffi=1` (a foreign function the program
declares: nurlc holds no body of it), not by its name alone: a function of
the program's may be named `log`. -/

/-- `ffi`: the summary key of a foreign function. -/
def kFfi : List Nat := [102, 102, 105]
example : kFfi = bytesOf "ffi" := by decide +kernel

/-- `ffi_writes`: a foreign function's declaration lets it write through an
    argument. -/
def kFfiWrites : List Nat := [102, 102, 105, 95, 119, 114, 105, 116, 101, 115]
example : kFfiWrites = bytesOf "ffi_writes" := by decide +kernel

/-- `body_done`: the summary key of a function nurlc holds a body of. -/
def kFfiBodyDone : List Nat := [98, 111, 100, 121, 95, 100, 111, 110, 101]
example : kFfiBodyDone = bytesOf "body_done" := by decide +kernel

/-- Is `f` a foreign function the program declares (`__ffi_of`): `ffi=1`,
    and no body (AGORA-1308: a function nurlc holds a body of is never one,
    whatever an older nurlc wrote beside it)? -/
def ffiOfB (tops : List (List W)) (f : W) : Bool :=
  sumVal tops f kFfi == some [49] && (sumVal tops f kFfiBodyDone).isNone

/-- The foreign functions of numbers alone and their operand counts. -/
def ffiNumB : List (List Nat × Nat) :=
  ([("sqrt", 1), ("fabs", 1), ("floor", 1), ("ceil", 1), ("round", 1), ("rint", 1),
    ("log", 1), ("exp", 1), ("sin", 1), ("cos", 1), ("tan", 1), ("trunc", 1),
    ("cbrt", 1), ("log2", 1), ("log10", 1), ("erf", 1), ("erfc", 1), ("nurl_det_exp", 1),
    ("nurl_det_log", 1), ("nurl_sleep_blocking_ms", 1), ("nurl_fiber_sleep_ms", 1), ("pow", 2), ("atan2", 2), ("hypot", 2),
    ("nurl_monotonic_ns", 0), ("nurl_realtime_ns", 0), ("nurl_fiber_current", 0),
    ("nurl_runtime_is_cooperative", 0), ("nurl_float_scanned", 0)] : List (String × Nat)).mapK
    fun p => (bytesOf p.1, p.2)

/-- (AGORA-1644) The compiler's own scalar instructions, of numbers alone,
    and their operand counts (`__scalar_prim_ar`): nurlc defines each in the
    module itself, over an LLVM intrinsic or wide arithmetic. -/
def scalarPrimB : List (List Nat × Nat) :=
  ([("nurl_cpu_x86_v3", 0), ("nurl_cpu_x86_v4", 0), ("nurl_ctz", 1), ("nurl_clz", 1), ("nurl_popcnt", 1), ("nurl_bswap32", 1),
    ("nurl_bswap64", 1), ("nurl_rotl32", 2), ("nurl_rotr32", 2), ("nurl_rotl64", 2),
    ("nurl_rotr64", 2), ("nurl_umulhi", 2), ("nurl_smulhi", 2), ("nurl_addc_lo", 3),
    ("nurl_addc_hi", 3), ("nurl_subb_lo", 3), ("nurl_subb_hi", 3), ("nurl_mac_lo", 4),
    ("nurl_mac_hi", 4)] : List (String × Nat)).mapK fun p => (bytesOf p.1, p.2)

/-- (AGORA-2234) The loads and stores of SIMD vectors (`__vec_mem`), raw
    memory. -/
def vecMemB : List (List Nat) :=
  ["nurl_v128_ld", "nurl_v128_ldn", "nurl_v256_ld", "nurl_v512_ld",
    "nurl_v128_st", "nurl_v128_stn", "nurl_v256_st", "nurl_v512_st"].map bytesOf

/-- (AGORA-2234, `__vec_prim`) Is `f` named as one of the compiler's own
    operations on SIMD vectors is, but the loads and stores? Every other takes
    vectors and numbers and answers one. -/
def vecPrimB (cs : List Nat) : Bool :=
  prefixN [110, 117, 114, 108, 95, 118] cs && (match cs.drop 6 with
    | 49 :: 50 :: 56 :: 95 :: _ | 50 :: 53 :: 54 :: 95 :: _ | 53 :: 49 :: 50 :: 95 :: _ => !vecMemB.containsK cs
    | _ => false)

/-- How those names begin: the prefix rows of `B.summaryTable` beside
    `intrinsicPrefix`'s (`Check.lean`). No intrinsic: a call of one is a number
    of numbers (`ffiLeafB`). -/
def vecPrefixB : List (List Nat) := ["nurl_v128_", "nurl_v256_", "nurl_v512_"].map bytesOf

example : vecPrefixB.all vecPrimB = true := by decide +kernel

example : ["nurl_v128_add8", "nurl_v256_xor", "nurl_v512_zero", "nurl_v128_ld", "nurl_v128_stn", "nurl_vctl_get", "nurl_v64_x"].map
    (fun s => vecPrimB (bytesOf s)) = [true, true, true, false, false, false, false] := by decide +kernel

/-- Is `f` one of them in this module: its `sum` line has no arity and
    nothing to say (`__scalar_prim`)? A function of the program of that name
    has a body, and one it declares an `ffi`. -/
def scalarPrimOfB (tops : List (List W)) (f : W) : Bool :=
  ((scalarPrimB.anyK fun p => p.1 == wordOf f) || vecPrimB (wordOf f)) &&
    tops.anyK fun l => match l with | [k, g, z] => k == kSum && g == f && z == kZero | _ => false

/-- (AGORA-1310) The foreign functions of a text and numbers alone and their
    operand counts, the text first (`__ffi_text_ar`): each reads its text up
    to its NUL and answers a number. -/
def ffiTextB : List (List Nat × Nat) :=
  ([("nurl_float_parse_strict", 1), ("nurl_path_type", 1), ("nurl_path_type_follow", 1)] :
    List (String × Nat)).mapK fun p => (bytesOf p.1, p.2)

/-- Is a call of `f` with `n` operands one of a foreign function of numbers
    alone (`__ffi_leaf`)? -/
def ffiLeafB (tops : List (List W)) (f : W) (n : Nat) : Bool :=
  (ffiOfB tops f && ffiNumB.containsK (wordOf f, n)) ||
    -- (AGORA-1644: or a scalar instruction of the compiler's)
    (scalarPrimOfB tops f && (scalarPrimB.containsK (wordOf f, n) || vecPrimB (wordOf f)))

/-- …of one of a text and numbers alone (`__ffi_text_leaf`)? -/
def ffiTextLeafB (tops : List (List W)) (f : W) (n : Nat) : Bool :=
  ffiOfB tops f && ffiTextB.containsK (wordOf f, n)

/-- A number the call is handed (`__ffi_leaf`'s branch of `__intrinsic_`): a
    literal, or a variable of one of the IR's number types. -/
def ffiNumOpB (c : Ctx) (o : W) : Bool :=
  o == kC || cnumB o || match vref o with
    | some k => intTy (tyD c.rvars k 0)
    | none => false

/-- The call (`callAny`): its numbers read, then a number the model does
    not track into `x0`; refused where it is handed other than numbers, or
    bound (`xc`, the core variable) to other than a number. -/
def ffiLeafS (c : Ctx) (ops : List W) (x0 : Option Nat) (rest : Stmt) (xc : Option Nat) :
    M Stmt :=
  if !ops.allK (ffiNumOpB c) then M.fail
  else if !(match xc with | some k => intTy (tyD c.rvars k 0) | none => true) then M.fail
  else numReadsS c ops (anyS x0 rest)

/-- The calls a body's statement makes of foreign functions are each one of
    numbers alone (`__lib_body_whole`'s scan): after each `call`, its
    callee and its operand count. -/
def ffiCallsOkB (tops : List (List W)) : List W → Bool
  | [] => true
  | w :: r =>
    (w != kCall || match r with
      | g :: n :: _ => !ffiOfB tops g || match natOf n with
        | some k => ffiNumB.containsK (wordOf g, k) || ffiTextB.containsK (wordOf g, k)
        | none => false
      | _ => true) && ffiCallsOkB tops r

/-- (AGORA-1738) The A2 type of the `Arc` that `arc_new__T`, `arc_clone__T`
    and `arc_get__T` (`k` bytes before the T) are of. -/
def arcOfFn (cl : CloTab) (fb : List Nat) (k : Nat) : Option Ty := tyOf cl (encB (arcPfxB ++ fb.drop k))

/-- (AGORA-1738, `__intrinsic_`'s `arc_` rules) A3.1's `Arc`: the value moves
    into a fresh block, a new share, the payload lent. Of a payload the term
    cannot show: refused, but for a new share of a library handle the term
    has as a share whose state it does not show (AGORA-2235, `libShareTy`):
    one count more of the same block, whatever that holds. -/
def intrArcP (c : Ctx) (fb : List Nat) (ops : List W) (x0 : Option Nat) (rest : Stmt) :
    M (List (Nat × Rhs) × Stmt) :=
  if prefixN arcNewB fb then
    match ops, arcOfFn c.cl fb 9 with
    | [o], some (.arc t) => do
      let x ← xfS x0
      let y ← argvarS c o
      pure ([], letvS c x (.arcNew t y) rest)
    | _, _ => M.fail
  else if prefixN arcCloneB fb then
    match ops, arcOfFn c.cl fb 11 with
    | [o], some (.arc _) => if o == kC then M.fail else do
      let x ← xfS x0
      let (fp, y) ← rdF c o
      pure (fp, .letv x (.arcClone y) rest)
    | [o], some (.lk .int) => if o == kC then M.fail else do
      let x ← xfS x0
      let (fp, y) ← rdF c o
      pure (fp, .letv x (.lockClone y) rest)
    | _, _ => M.fail
  else if prefixN arcGetB fb then
    match ops, arcOfFn c.cl fb 9 with
    | [o], some (.arc _) => if o == kC then M.fail else do
      let x ← xfS x0
      let (fp, y) ← rdF c o
      pure (fp, .letv x (.arcGet y) rest)
    | _, _ => M.fail
  else M.fail

/-- (AGORA-1299) The standard library's `Box T` calls (`intrP`): `box_new x`,
    `vec_new`'s node with the value pushed (`B.box_new_refines`), and
    `box_get b`, element 0 lent (`B.box_get_refines`), of a `Box` the
    library defines (`boxStdB`). Raw text in a box, and an owner moved in
    through a cursor over it, are refused (the translator's `__mv_operand`
    takes the second: stricter). -/
def intrBoxP (c : Ctx) (fb : List Nat) (ops : List W) (x0 : Option Nat) (rest : Stmt) :
    M (List (Nat × Rhs) × Stmt) :=
  if !boxStdB c.cl.tyls (encB (boxPfxB ++ fb.drop 9)) then M.fail
  else if prefixN boxNewB fb then
    match ops, (match elemTy (fb.drop 9) with
        | some e => some e
        | none => if (fb.drop 9).isEmpty then none else tyOf c.cl (elemW c.cl.tyls (fb.drop 9))) with
    | [o], some el =>
      let cur := match vref o with
        | some k => (match lastVar c.rvars k with
            | some (_, _, _, irty) => (startsW irty vecTyB || irty == kString) && (mvRoot c 64 k).isSome
            | none => false)
        | none => false
      match el with
      | .slice _ => M.fail
      | _ =>
        if cur || (o == kC && el != .int) then M.fail else do
          let x ← xfS x0
          let y ← argvarS c o
          pure ([], .letv x (.new el) (seqS (.push x y) rest))
    | _, _ => M.fail
  else if prefixN boxGetB fb then
    match ops with
    | [o] =>
      if o == kC then M.fail else do
        let x ← xfS x0
        let (fp, y) ← rdF c o
        pure (fp, .letv x (.at y (.lit 0)) rest)
    | _ => M.fail
  else M.fail

/-- A library call of the subset as A2's construct (`__intrinsic_`), into
    `x0` (`none`: no variable), then `rest`: `vec_new` (`.new`), `vec_push`
    (`.push`), `vec_len` and `string_len` (`.len`), `vec_free` and
    `string_free` (`.free`), and of raw text `nurl_str_cat` and
    `string_from` (a fresh buffer, each argument's read first),
    `nurl_str_len` (its read), `vec_at` (`.at`). Step 5: `string_data` and
    `slice_from_vec` (a view, `.view`), `slice_len` (`.slen`),
    `nurl_println` (its read), and the changes through a borrow:
    `vec_clear` and `vec_truncate` (`.edit … (.trunc i)`), `vec_reserve` and
    `vec_shrink_to_fit` (a push that may move the buffer and a cut back to
    its length), `string_push_str` (a push, then the read of the text).
    AGORA-1059: the runtime's calls that only read are the reads they make
    (`textOutP`, `numOutP`: a text's or a number's read; `textCmpB` and
    `nurl_str_to_int`: each text's read, then any number; the counters: any
    number), and `nurl_str_int`, `nurl_str_cat3`, `nurl_str_cat4` and
    `nurl_strdup` a fresh buffer after their reads; their names are tested
    after every other one's, so they cost the older calls nothing. The
    call's family first (`intrinsicFam`'s keys), then one function per
    family (`intrVecP`, `intrNurlP`, `intrStringP`, `intrSliceP`,
    `intrChanP`, `intrShareP`, `intrThreadP`). The
    element of a `Vec` is a number, or raw text held in it (`str`, a view:
    a raw string pushed into it is viewed, `.view`). Any other library call
    is outside the subset; so are the forms the translator lowers by
    falling through to a call (`let x` of a `vec_push`). An argument it
    reads may be a field (step 7, `rdF`): the field's bindings (`fpre`) are
    bound around the whole construct (`__intrinsic`), outside the ones of an
    index or a length operand (`pre`, `operandP`). -/
def intrP (c : Ctx) (f : W) (ops : List W) (x0 : Option Nat) (rest : Stmt) :
    M (List (Nat × Rhs) × Stmt) :=
  -- the name's family first, by number (`intrinsicFam`'s keys, in its
  -- order); its bytes are read against that family's names only
  let k := f % 4294967296
  if k == 0x5f636576 then intrVecP c (wordOf f) ops x0 rest
  else if k == 0x6c72756e then intrNurlP c (wordOf f) ops x0 rest
  else if k == 0x69727473 then intrStringP c (wordOf f) ops x0 rest
  else if k == 0x63696c73 then intrSliceP c (wordOf f) ops x0 rest
  else if k == 0x6e616863 then intrChanP c (wordOf f) ops x0 rest
  else if k == 0x6e616843 then intrShareP c (wordOf f) ops x0 rest
  else if k == 0x65726874 then intrThreadP c f ops x0 rest
  else if k == 0x766e6163 || k == 0x69647561 then intrHostP c (wordOf f) ops x0 rest
  -- (AGORA-1187) libc's `puts`: `nurl_println`'s write (`B.puts_refines`)
  else if k == 0x73747570 then (if wordOf f == putsB then textOutP c ops x0 rest else M.fail)
  else if k == 0x5f786f62 then intrBoxP c (wordOf f) ops x0 rest
  else if k == 0x5f637261 then intrArcP c (wordOf f) ops x0 rest
  else if k == 0x74736f68 then intrHostioP c (wordOf f) ops x0 rest
  -- (AGORA-1327) `rand_hex_str`: a fresh String of hex digits, after its
  -- count's read (a number: a field's projection, checked live), or the
  -- panic where the C runtime's CSPRNG fails; it reads nothing of the
  -- program's memory and keeps nothing (an assumed row of B.summaryTable,
  -- over `nurl_rand_fill`)
  else if k == 0x646e6172 then
    (if wordOf f == randHexStrB then
      (match ops with
       | [o0] => do
         let x ← xfS x0
         let (pre, _) ← operandP c o0
         pure ([], wrapPre pre (.ite .any (newS c x .int rest) .panic))
       | _ => M.fail)
     else M.fail)
  else M.fail

def intrS (c : Ctx) (f : W) (ops : List W) (x0 : Option Nat) (rest : Stmt) : M Stmt := do
  let (fp, st) ← intrP c f ops x0 rest
  pure (wrapPre fp st)

/-- AGORA-1076: is an argument of a call of `fname` a fresh raw string
    (`freshTextB`) that the callee keeps (`keptB`) and does not declare a
    `sink` (its flag 4)? -/
def keptFresh (c : Ctx) (fname : W) (args : List W) : Bool :=
  let sm := sumOf c.tops fname
  let dsink (j : Nat) : Bool := match c.prog.findK? (·.name == fname) with
    | some fn => bitB (baseFlags fn.rvars j) 2
    | none => false
  (idxFrom 0 args).anyK fun (j, o) => freshTextB c o && keptB sm j && !dsink j


/-! ### A result that lends a parameter whole (AGORA-1116) -/

/-- (the translator's `__holds_unowned`) Does variable `z` hold a value it
    does not own: a parameter it only borrows (no `sink`), or a binding
    whose `let` takes such a value on by `use`, or binds the result of a
    call that lends an argument whole? Followed through at most `d` `use`s;
    a longer chain is undecided and answered yes. -/
def holdsUnowned (c : Ctx) : Nat → Nat → Bool
  | z, d =>
    if c.kind z == some 0 then !bitB (c.flags z) 2
    else match d with
      | 0 => true
      | d + 1 =>
        match c.body.findK? (fun l => match l with
            | w0 :: x :: _ :: _ :: _ => w0 == kLet && idOf x == some z
            | _ => false) with
        | some (_ :: _ :: h2 :: w3 :: _) =>
          if h2 == kUse then match vref w3 with
            | some y => holdsUnowned c y d
            -- (AGORA-2252: a name for a field)
            | none => hasSlash w3 && c.kind z == some 1 && !bitB (baseFlags c.rvars z) 12
          else if h2 == kCall then lendsWholeB (sumOf c.tops w3)
          else false
        | _ => false

/-- (the translator's check before an `assign`) Is owner `y` given, by
    `use` (`more`), a `String`'s or a `Vec`'s value a binding holds without
    owning it? nurlc copies it there, a step A2's `assign` of the borrow is
    not: refused. (The translator passes over a cursor split earlier, whose
    reads are of a fresh owner; here it is refused too: stricter.) -/
def ownerGivenUnowned (c : Ctx) (y : Nat) (more : List W) : Bool :=
  match more with
  | kUse :: w3 :: _ =>
    match vref w3 with
    | some z =>
      let zt := tyD c.rvars z kEmpty
      let ownDst := bitB (baseFlags c.rvars y) 12 || (c.kind y == some 0 && bitB (c.flags y) 1)
      let viewSrc := c.kind z != some 0 && holdsUnowned c z 8
      ownDst && viewSrc && (zt == kString || startsW zt vecTyB)
    | none => false
  | _ => false

/-- A function's parameter `j`'s flags as `__vflags` reads them in a
    caller: its `v` line's, with `sink` for one the walk inferred taken over
    (none for a library function: 0). -/
def calleeFlags (c : Ctx) (f : W) (j : Nat) : Option Nat :=
  (c.prog.findK? (·.name == f)).mapK fun fn =>
    let base := baseFlags fn.rvars j
    if j < fn.np && sinkP (sumOf c.tops f) j && !bitB base 1 && !bitB base 2 then base + 4 else base

/-- (AGORA-1716, the translator's `__within`) Is place `a` (`v3`,
    `v3/items/0`) the place `b` or a part of it? -/
def withinB (a b : List Nat) : Bool := a == b || prefixN (b ++ [47]) a

/-- (AGORA-1716, the translator's `__elem_temp`) Is temporary `k` an element
    that `vec_at` lends? -/
def elemTempB (body : List (List W)) (k : Nat) : Bool :=
  match body.findK? (fun l => match l with
      | w0 :: w1 :: _ :: _ :: _ => w0 == kLet && idOf w1 == some k
      | _ => false) with
  | some (_ :: _ :: h :: f :: _) => h == kCall && (prefixN vecAtB (wordOf f) || prefixN arcGetB (wordOf f))
  | _ => false

/-- (AGORA-1644, the translator's `__unlinked`) Is what holds the result `x` of
    a call a binding that codegen linked to no owner, `x` itself or the one
    that takes it on by `use`? A store replacing an owner hands it nothing, and
    ends the borrow, as A2's `assign` does. -/
def unlinkedB (c : Ctx) (x : Option Nat) : Bool :=
  match x with
  | none => false
  | some x => bitB (baseFlags c.rvars x) 12 ||
    (match c.body.findK? (fun l => match l with
        | w0 :: _ :: h2 :: op :: _ => w0 == kLet && h2 == kUse && vref op == some x
        | _ => false) with
      | some (_ :: y :: _) => ((idOf y).mapK fun y => bitB (baseFlags c.rvars y) 12).getD false
      | _ => false)

/-- (AGORA-2244, the translator's `__lent_inside`) Is the place `op` a parameter
    that the function's result is lent from inside of (`.inner`, `elemLends`),
    or a field of one? -/
def lentInsideB (c : Ctx) (op : W) : Bool :=
  c.resLent && ((rootOf op).mapK (c.inl.containsK ·)).getD false

/-- (the translator's `__lent_taken`) A call of `f`, whose result lends an
    argument whole (`lendsWholeB`), with arguments `args`, binding core
    variable `x` (none: an `eval`): is it one where A2's reading - a view of
    the arguments, held as long as the result - is nurlc's? Each argument
    the result lends is a variable of the function's own, not a temporary
    or a capture, never given a new value; the result, and every binding
    that takes it on by `use`, is only bound so (no owning flag), read by a
    callee that neither takes nor changes it, dropped, or handed back where
    the function's own result is lent. With `unl` (`vec_at`'s element,
    AGORA-1301) a binding is a view whatever its flag, the element is not
    handed back (AGORA-1644: but a struct of numbers alone, copied; AGORA-2244:
    and one of a parameter the result is lent from inside of, `lentInsideB`), and
    (AGORA-1716) an argument may be a field of a variable, or of an element
    lent so. (AGORA-1644) The result of a function that lends on every call
    (`lit`) is a view whatever its binding's flag, too: a field of it is read
    where the callee reads it, and what a `match` binds of it as it is.
    (AGORA-2244) So is what a `match` binds of an element, but a number: lent
    as the element is, under the same rules. -/
def lentTakenOk (c : Ctx) (f : W) (args : List W) (x : Option Nat) (unl : Bool := false) : Bool :=
  let sm := sumOf c.tops f
  let lit := !unl && sm.val kRetBorrow == some [49] && (sm.val kRetAlias).isNone && sm.val kRetdyn != some [49]
  let loose := lit && unlinkedB c x
  let lk := ((sumOf c.tops f).val kLkind).getD []
  let argsOk := (idxFrom 0 args).allK fun (j, op) =>
    match lk[j]? with
    | some ch =>
      if ch == 48 then true
      else match rootOf op with
        | none => false
        | some src =>
          (c.kind src != some 2 || (unl && elemTempB c.body src)) && c.kind src != some 3 &&
            (unl || (vref op).isSome) &&
            (loose || !c.body.anyK fun l => match l with
              | w0 :: w1 :: _ => w0 == kAssign && withinB (wordOf op) (wordOf w1)
              | _ => false)
    | none => true
  match x with
  | none => argsOk
  | some x0 =>
    -- (bound as a view: a destination with the owning flag takes the result
    -- as its own, which nurlc copies or hands over)
    if !unl && !lit && bitB (baseFlags c.rvars x0) 12 then false else
    -- the variables holding the result: `x`, and what binds it by `use`
    let step (hold : List Nat) : Option (List Nat) :=
      c.body.foldlM (fun h l => match l with
        | w0 :: yw :: h2 :: op :: _ =>
          if w0 == kLet && h2 == kUse then
            match vref op, idOf yw with
            | some src, some y =>
              if h.containsK src then
                if !unl && !lit && bitB (baseFlags c.rvars y) 12 then none
                else if h.containsK y then some h else some (h ++ [y])
              else some h
            -- (AGORA-2252: a field of it under a name, `fieldNameB`'s)
            | none, some y =>
              if (unl || lit) && ((rootOf op).mapK h.containsK).getD false && c.kind y == some 1 &&
                  !bitB (baseFlags c.rvars y) 12 && !intTy (tyD c.rvars y kEmpty) && !h.containsK y then some (h ++ [y])
              else some h
            | _, _ => some h
          -- (what a `match` binds of a literal of lent parts, or of an
          -- element, but a number)
          else if (unl || lit) && w0 == kLet && h2 == kPayload then
            match vref op, idOf yw with
            | some src, some y =>
              if h.containsK src && !h.containsK y && !intTy (tyD c.rvars y kEmpty) then some (h ++ [y]) else some h
            | _, _ => some h
          else some h
        | _ => some h) hold
    let rec grow : Nat → List Nat → Option (List Nat)
      | 0, h => some h
      | n + 1, h => match step h with
        | none => none
        | some h' => if h'.length == h.length then some h else grow n h'
    match grow (c.body.length + 1) [x0] with
    | none => false
    | some hold =>
      -- every other word naming one of them, line by line
      argsOk && c.body.allK fun l =>
        let lw := l.length
        (idxFrom 0 l).allK fun (k, wk) =>
          if k == 0 then true
          else
            let slash := hasSlash wk
            let base := match slashPieces (wordOf wk) [] with
              | p :: _ => vIdOf p
              | [] => none
            match base with
            | some b =>
              if !hold.containsK b then true
              else
                let w0 := l.headD 0
                let w1 := l.getD 1 0
                let w2 := l.getD 2 0
                if k == 1 && w0 == kLet then true
                -- (AGORA-1625: a slice of numbers, read where it lies)
                else if numSliceW c.cl (tyD c.rvars b kEmpty) &&
                    sliceReadLine c.cl (sliceArgOk c.cl c.prog c.tops) c.rvars b true l then true
                -- (AGORA-1716: a field of an element, bound: a number only)
                else if k == 3 && w0 == kLet && lw ≥ 4 && w2 == kUse then
                  !unl || !slash || ((idOf w1).mapK fun y => intTy (tyD c.rvars y kEmpty) || hold.containsK y).getD false
                -- (…or taken apart by a `match`, or read by an operator)
                else if (unl || lit) && !slash && ((k == 1 && w0 == kMatch) || (k == 3 && w0 == kLet && w2 == kPayload)) then true
                else if (unl || lit) && slash && ((w0 == kEval && w1 == kScalar) || (w0 == kLet && lw ≥ 4 && w2 == kScalar)) then true
                else if k == 1 && w0 == kDrop then true
                else if k == 1 && w0 == kRet && !unl && c.resLent then true
                -- (AGORA-2244: an element of a parameter that the result is
                -- lent from inside of)
                else if unl && !slash && k == 1 && w0 == kRet && lentInsideB c (args.headD 0) then true
                -- (a number field of it, handed back, is a number: AGORA-1738)
                else if unl && slash && k == 1 && w0 == kRet && numPlaceB c wk then true
                -- (AGORA-1644: a struct of numbers alone is copied where it is
                -- handed back or given to another, `retCopyS`, `rhsUse`)
                else if !slash && ((c.vl b).mapK numsProdB).getD false &&
                    ((k == 1 && w0 == kRet && !c.resLent) || (k == 3 && w0 == kAssign && w2 == kUse)) then true
                else
                  let ci : Option Nat :=
                    if w0 == kLet && lw ≥ 4 && w2 == kCall then some 3
                    else if w0 == kEval && lw ≥ 3 && w1 == kCall then some 2
                    else none
                  match ci with
                  | some ci =>
                    if (unl || lit || !slash) && k ≥ ci + 2 then
                      let cf := l.getD ci 0
                      let aj := k - (ci + 2)
                      let sm := sumOf c.tops cf
                      (match calleeFlags c cf aj with
                        | some fl => !bitB fl 1 && !bitB fl 2
                        | none => true) &&
                        !sumHasWord sm kSink aj && !sumHasWord sm kKeeps aj &&
                        !sumHasWord sm kStores aj && !sumHasWord sm kEscapes aj && !changedB sm aj
                    else false
                  | none => false
            | none => true

/-- (AGORA-1323) A number stored into a field of a struct binding the
    function owns (kind 1) or takes `inout` (flag 2), the translator's
    `__fstore_field`: the place's root, the field's index, the struct's
    number of fields (two at least: one field is the struct itself) and the
    right-hand side (`scalar` or `use`). The struct's type is no type with
    a destructor, nor one of the library's, and the field's A2 type `.int`. -/
def fstoreAt (c : Ctx) (h1 : W) (more : List W) : Option (Nat × Nat × Nat × W × List W) := do
  let (h2, more2) ← (match more with | h2 :: m2 => some (h2, m2) | [] => none)
  if !(h2 == kScalar || h2 == kUse) then none
  let (b, i, n, t, _) ← fieldAt c.cl c.rvars h1
  let kd ← c.kind b
  if !(kd == 1 || (kd == 0 && bitB (c.flags b) 1)) then none
  let bt := tyD c.rvars b kEmpty
  if (c.cl.dtorF bt).isSome || libTyB c.cl.tyls bt || n < 2 then none
  if fieldTy t i n != some .int then none
  pure (b, i, n, h2, more2)

/-- (AGORA-1323) The translator's `__fstore_chain`: the struct in A2
    variable `y`, of `n` fields nested in pairs to the right, taken apart
    down to field `k` (`unpair`, each piece fresh: a, then the rest), the
    field given a number the model does not track (`.any`), the pairs made
    again from the inside out and assigned to `y`: A2's field replaced in
    place. Fresh in the translator's order: the pieces, the new value, then
    the pairs innermost first. -/
def fstoreChain (y k n : Nat) : M Stmt := do
  let last := k + 2 ≤ n
  let m := if last then k + 1 else n - 1
  let ar ← (List.range m).mapM fun _ => do
    let a ← M.fresh
    let r ← M.fresh
    pure (a, r)
  let av := ar.mapK (·.1)
  let rv := y :: ar.mapK (·.2)
  let v ← M.fresh
  let q0 ← M.fresh
  let inner : Rhs := if last then .pair v (rv.getD (k + 1) 0) else .pair (av.getD (n - 2) 0) v
  let cnt := if last then k else n - 2
  let (qs, ql) ← (List.range cnt).reverse.foldlM (fun (acc : List (Nat × Rhs) × Nat) jj => do
      let qn ← M.fresh
      pure (acc.1 ++ [(qn, .pair (av.getD jj 0) acc.2)], qn)) ([(q0, inner)], q0)
  let body := qs.foldrK (fun (q, r) b => .letv q r b) (.assign y (.var ql))
  pure ((List.range m).foldrK (fun jj b => .unpair (rv.getD jj 0) (av.getD jj 0) (rv.getD (jj + 1) 0) b)
    (.letv v (.expr .any) body))

/-- (AGORA-1676, the translator's `__fstore`) The store of a number into the
    place `w`, field `k` of `n` of variable `y`: where the program's numbers
    in fields are not tracked (`CloTab.nst`), the field reached as a read of
    it is, so the struct is live, and nothing changed that A2 sees; else the
    field replaced in place. -/
def fstoreS (c : Ctx) (w : W) (y k n : Nat) : M Stmt :=
  if c.cl.nst then do
    let (pre, _) ← fieldTemp c w
    pure (wrapPre pre .skip)
  else fstoreChain (c.var y) k n

/-- (AGORA-1674, the translator's `__nums_inout`) Is parameter `j` of `fn` a
    value of numbers alone it takes `inout`: its type? -/
def numsInout (cl : CloTab) (fn : CoreFn) (j : Nat) : Option Ty :=
  if !bitB (baseFlags fn.rvars j) 1 then none
  else match tyOf cl (tyD fn.rvars j kEmpty) with
    | some t => if numsOnlyB t then some t else none
    | none => none

/-- (AGORA-1674, the translator's `__nums_entry`) The copies of its own a body
    makes of the numbers it takes `inout`, before its statements. -/
def numsEntryS (cl : CloTab) (fn : CoreFn) : List Nat → M (List (Nat × Rhs) × List (Nat × Nat))
  | [] => pure ([], [])
  | j :: js => match numsInout cl fn j with
    | none => numsEntryS cl fn js
    | some .int => do
      let v ← M.fresh
      let (pre, ren) ← numsEntryS cl fn js
      pure ((v, .expr (.var j)) :: pre, (j, v) :: ren)
    | some t => do
      let (p, v) ← anyNumsS t
      let (pre, ren) ← numsEntryS cl fn js
      pure (p ++ pre, (j, v) :: ren)

/-- (AGORA-1674, the translator's `__nums_after`) What follows a call of
    `callee`: each argument, a value of numbers alone, that it takes `inout`
    (the caller's variable, or the field of a struct it was read from) holds
    any number now. -/
def numsAfterS (c : Ctx) (callee : CoreFn) : Nat → List W → M (List Stmt)
  | _, [] => pure []
  | j, op :: ops => match numsInout c.cl callee j with
    | none => numsAfterS c callee (j + 1) ops
    | some t => do
      let st ← (match vref op with
        | some k => (match t with
          | .int => pure (.assign (c.var k) (.expr .any))
          | _ => do
            let (pre, v) ← anyNumsS t
            pure (wrapPre pre (.assign (c.var k) (.var v))))
        | none => (match fstoreAt c op [kUse, kC] with
          | some (b, i, n, _, _) => fstoreS c op b i n
          | none => M.fail))
      let r ← numsAfterS c callee (j + 1) ops
      pure (st :: r)

/-- A call (`__call`, `__intrinsic`): the library's, as its construct, or
    a function of the program's, into `x0` (`none`: a fresh variable). `xc`:
    the core variable it binds (AGORA-1116: a call whose result lends an
    argument whole is checked against its uses, `lentTakenOk`). -/
def callAny (c : Ctx) (ws : List W) (x0 : Option Nat) (rest : Stmt) (xc : Option Nat := none) : M Stmt :=
  match ws with
  | fname :: n :: args =>
    if natOf n != some args.length then M.fail
    else if atLentB c fname && !lentTakenOk c fname args xc true then M.fail
    else if intrinsicName fname then intrS c fname args x0 rest
    -- (AGORA-1310) a foreign function of a text and numbers alone: as
    -- `nurl_str_to_int`, its text read, checked live, then a number
    else if ffiTextLeafB c.tops fname args.length then
      if !(match xc with | some k => intTy (tyD c.rvars k 0) | none => true) then M.fail
      else do
        let (fp, st) ← readsWrap c args (anyS x0 rest)
        pure (wrapPre fp st)
    -- (AGORA-1307) a foreign function of numbers alone
    else if ffiLeafB c.tops fname args.length then ffiLeafS c args x0 rest xc
    else if keptFresh c fname args then M.fail
    -- (AGORA-1716: a number handed back lends nothing; AGORA-1644: nor does a
    -- struct of numbers alone, the caller's own, `lentSig`)
    else if lendsWholeB (sumOf c.tops fname) && !((c.prog.findK? (·.name == fname)).mapK fun fn =>
        intTy fn.ret || ((tyOf c.cl fn.ret).mapK numsProdB).getD false).getD false &&
        !dynCellCall c.cl c.prog c.tops fname && !lentTakenOk c fname args xc then M.fail
    else do
      let (fi, as, cps, fps) ← callS c ws
      let callee ← M.lift (nth? c.prog fi)
      -- (AGORA-1286) a callee answering through an owner cell: handed a cell
      -- of the call's own, `none`, whose scope end is nurlc's release;
      -- (AGORA-1625) or the function's own, where it hands the answer on
      let (as, cell) ← (if !dynCellB c.cl (sumOf c.tops fname) callee then pure (as, none)
        else if c.dc && (xc.mapK (dcPassedB c.tops c.rvars c.np c.body)).getD false then
          pure (as ++ [⟨c.np, none, none, false, none, none⟩], none)
        else do
          let ty ← M.lift (dcTy c.cl callee)
          let z ← M.fresh
          let v ← M.fresh
          pure (as ++ [⟨v, none, none, false, none, none⟩], some (z, v, ty)))
      let x ← xfS x0
      let afs ← numsAfterS c callee 0 args
      let st := wrapCopies cps (wrapPre fps (letcallS x fi as (afs.foldrK seqS rest)))
      pure (match cell with
        | some (z, v, ty) => .letv z (.expr (.lit 0)) (.letv v (.inl z ty) st)
        | none => st)
  | _ => M.fail

/-! ### Closures (step 6) -/

/-- Variable `k`'s type as A2's (`__vty`, then `__lean_ty`). -/
def varTy (cl : CloTab) (vs : VTab) (k : Nat) : Option Ty :=
  (lastVar vs k).bind fun v => tyOf cl v.2.2.2

/-- A capture's A2 type where the translator follows it (`__cap_ty`): a
    number, a buffer of numbers, or a buffer of such buffers (a `Vec` of
    `String`s); anything else stops the translation. -/
def capTy : Option Ty → Option Ty
  | some .int => some .int
  | some (.vec .int) => some (.vec .int)
  | some (.vec (.vec .int)) => some (.vec (.vec .int))
  -- (AGORA-1187) a `Vec` of library handle shares (`__cap_ty`'s
  -- `(.vec (.cell .int))`, a `Vec Regex`)
  | some (.vec (.cell .int)) => some (.vec (.cell .int))
  | some (.vec (.lk .int)) => some (.vec (.lk .int))
  -- (AGORA-1319) a closure of class `lent`: the literal's copy of it
  | some (.fn [σ] .lent) => some (.fn [σ] .lent)
  -- (AGORA-1644) any other type that holds no view and no closure
  | some t => if cellPayB t then some t else none
  | none => none

/-- (step 10) A spawned closure code's capture may also be a channel's share
    (`__cap_ty`: `lk …`, where the program spawns and the code is spawned). -/
def capTyS (sp : Bool) (t : Option Ty) : Option Ty :=
  match capTy t with
  | some x => some x
  | none => if sp then (match t with | some (.lk u) => some (.lk u) | _ => none) else none

/-- Is closure code `q` one a spawn runs? -/
def CloTab.sp (cl : CloTab) (q : CoreFn) : Bool := cl.thr && cl.spawned.containsK q.name

/-- The calls that change the buffer they are handed first (`__changes`):
    `vec_push__…`, `vec_clear__…`, `vec_truncate__…`, `vec_reserve__…`,
    `vec_shrink_to_fit__…`, `string_push_str…`, `vec_set__…`, `vec_put__…`
    (prefixes). -/
def changerB : List (List Nat) := [vecPushB, vecClearB, vecTruncB, vecReserveB, vecShrinkB, stringPushStrB,
  stringPushCharB, vecSetB, vecPutB, stringPushIntB]

/-- (AGORA-1830) `capmut`: the summary key of the captures a closure's body
    changes or gives away, by variable. -/
def kCapmut : List Nat := [99, 97, 112, 109, 117, 116]
example : kCapmut = bytesOf "capmut" := by decide +kernel

/-- (AGORA-1656) Is `t` a `String`, a `Vec` or a `Box`: a buffer a call may
    change through its handle? (A handle of another kind is changed under its
    own lock or count, and raw text is a view.) -/
def bufTyB (t : List Nat) : Bool := t == stringTyB || prefixN vecTyB t || prefixN boxPfxB t

/-- (the translator's `__line_changes`) Does line `l` change what variable `k`
    holds in place: 1, a call of a changer handed it; 2, a call of any function
    whose summary says it changes the buffer it is handed there (`buf`: k is a
    buffer); 0, no. -/
def lineChanges (tops : List (List W)) (buf : Bool) (l : List W) (k : Nat) : Nat :=
  match l.dropWhile (· != kCall) with
  | kCall :: f :: _ :: ops =>
    if changerB.anyK (prefixN · (wordOf f)) && (ops.head?.bind fun a => vIdOf (wordOf a)) == some k then 1
    else if buf && (idxFrom 0 ops).anyK fun e => vIdOf (wordOf e.2) == some k && changedB (sumOf tops f) e.1 then 2
    else 0
  | _ => 0

/-- Does closure code `q`'s body change its capture `k` in place
    (`__changes`): a line whose first word `call` is followed by a changer
    and, past its count, the text `v<k>`, or (AGORA-1656) by any function
    whose summary says it changes the buffer it is handed there (`box_set`,
    a function of the program's that pushes; `buf`: k is a buffer)? -/
def changesIn (tops : List (List W)) (buf : Bool) (body : List (List W)) (k : Nat) : Bool :=
  body.anyK fun l => lineChanges tops buf l k != 0

@[inherit_doc changesIn]
def changesB (tops : List (List W)) (q : CoreFn) (k : Nat) : Bool :=
  let ty := tyD q.rvars k kEmpty
  let buf := bufTyB (wordOf ty)
  -- (AGORA-1830) nurlc's own answer (`capmut`), for one of those or a value of
  -- the program's own type: what no call of a line shows
  ((buf || ((wordOf ty).head? == some 37 && !libTyB tops ty)) && sumHasWord (sumOf tops q.name) kCapmut k) ||
    changesIn tops buf q.body k

/-- Does closure code `q`'s body give its capture `k` a new value
    (`__replaces`): a line `assign v<k> …`? AGORA-1095. -/
def replacesB (body : List (List W)) (k : Nat) : Bool :=
  body.anyK fun l => match l with
    | w0 :: a0 :: _ => w0 == kAssign && vIdOf (wordOf a0) == some k
    | _ => false

/-- A capture by name's A2 mode in closure code `q` (`__cap_mode`): read
    only, or, taken by pointer (flag 8) or changed in place, `inout` at
    `drop`, of a buffer only; one the code gives a new value, `inout` at
    `replace` (AGORA-1095). -/
def capModeOf (cl : CloTab) (q : CoreFn) (k : Nat) : Option PMode :=
  if !bitB (baseFlags q.rvars k) 3 && !changesB cl.tyls q k then some .inp
  else match capTyS (cl.sp q) (varTy cl q.rvars k) with
    | some (.vec _) => some (.inout (if replacesB q.body k then .replace else .drop))
    -- (AGORA-1830: or a struct or an enum that owns something, changed in
    -- place through a handle in it; not one taken by pointer, whose fields the
    -- code may give other values)
    | some (.prod a b) => if numsOnlyB (.prod a b) || bitB (baseFlags q.rvars k) 3 then none else some (.inout .drop)
    | some (.sum a b) => if numsOnlyB (.sum a b) || bitB (baseFlags q.rvars k) 3 then none else some (.inout .drop)
    | _ => none

/-- Is capture `k` of closure code `q` one by name, unless every literal
    moves it in (`__named_cap`)? A buffer is, unless its environment owns it
    (`CORE_VF_ENVOWN`, flag 2048). -/
def namedCapOf (cl : CloTab) (q : CoreFn) (k : Nat) : Option Bool := do
  -- (AGORA-1187: a static capture is held by value, `statCaps`)
  if ((cl.sc.findK? (·.1 == q.name)).mapK (·.2.containsK k)).getD false then return false
  -- (AGORA-1644: a lending capture is held by value, a view, `lendCaps`)
  if (lendCapsOf cl.lc q.name).containsK k then return false
  -- (AGORA-1319: a closure of class `lent` is held by value, its copy)
  if cl.lentTy (tyD q.rvars k kEmpty) then return false
  let t ← capTyS (cl.sp q) (varTy cl q.rvars k)
  pure ((match t with | .int => false | _ => true) && !bitB (baseFlags q.rvars k) 11 && !bitB (baseFlags q.rvars k) 6)

/-- The literals of closure code `code` among a body's lines, each with the
    lines after it. -/
def litsOf (code : W) : List (List W) → List (List W × List (List W))
  | [] => []
  | l :: ls => match l with
    | kLet :: _ :: kClosure :: f :: _ :: _ => if f == code then (l, ls) :: litsOf code ls else litsOf code ls
    | _ => litsOf code ls

/-- Does the literal `l` of function `p` (the lines after it `after`) move
    its capture `j` into the environment (`__moved_caps`)? It is a binding
    of `p`'s own (a local or a temporary) that is no raw text (`i8*` is no
    handle: codegen copies its pointer, and the binding's scope releases it,
    AGORA-1076), that `p` drops nowhere and names no more after the literal
    (a word's piece between its `/`s that is its text). -/
def movedAt (p : CoreFn) (l : List W) (after : List (List W)) (j : Nat) : Bool :=
  match l with
  | _ :: _ :: _ :: _ :: n :: ops =>
    match natOf n, nth? ops j with
    | some cnt, some op =>
      decide (j < cnt) &&
      match vref op with
      | some id =>
        let ob := wordOf op
        ((lastVar p.rvars id).mapK (·.2.1) == some 1 || (lastVar p.rvars id).mapK (·.2.1) == some 2) &&
        (lastVar p.rvars id).mapK (·.2.2.2) != some kI8p &&
        !(p.body.anyK fun d => match d with
          | kDrop :: w :: _ => wordOf w == ob.drop 1
          | _ => false) &&
        !(after.anyK fun d => d.anyK fun w => (slashPieces (wordOf w) []).containsK ob)
      | none => false
    | _, _ => false
  | _ => false

/-- (AGORA-1678, the translator's `__hands_back`) May function `f` hand back
    what it was handed, its summary says (`retclo`, `retcap`, `ret_alias`, a
    digit of `lkind`; one not finished says nothing: it may)? -/
def handsBackB (sm : Summary) : Bool :=
  sm.val kBodyDone != some [49] || (sm.val kRetclo).isSome || (sm.val kRetcap).isSome ||
    (sm.val kRetAlias).isSome || ((sm.val kLkind).getD []).anyK (· != 48)

/-- (AGORA-1678, the translator's `__clo_leaves`) May a value made from the
    variables `ts` be handed back by the statements: into another variable
    that is no number (a move, a literal, a payload, the result of a call
    that may hand back what it was handed, `handsBackB`), then a `ret` of
    one? -/
def leavesB (tops : List (List W)) (p : CoreFn) : List (List W) → List Nat → Bool
  | [], _ => false
  | l :: ls, ts =>
    let hit := fun (w : W) => match rootOf w with
      | some r => ts.containsK r
      | none => false
    match l with
    | w0 :: x :: rest =>
      if w0 == kRet || w0 == kRetnx then hit x || leavesB tops p ls ts
      else if (w0 == kLet || w0 == kAssign) && rest.anyK hit &&
          !(match rest with
            | k :: f :: _ => k == kCall && !handsBackB (sumOf tops f)
            | _ => false) then
        match (if w0 == kLet then idOf x else rootOf x) with
        | some k => leavesB tops p ls (if intTy (tyD p.rvars k kEmpty) then ts else k :: ts)
        | none => leavesB tops p ls ts
      else leavesB tops p ls ts
    | _ => leavesB tops p ls ts

/-- (AGORA-1678) Does the core IR say that an environment of closure code
    `code` owns its capture `j`: taken over (bit 2), given away by the body
    (6), or returned where it is made (11)? -/
def capOwnedB (prog : List CoreFn) (code : W) (j : Nat) : Bool :=
  match prog.findK? (·.name == code) with
  | some q => match ((q.vars.filterK (·.2.1 == 3)).mapK (·.1))[j]? with
    | some k => let f := baseFlags q.rvars k; bitB f 2 || bitB f 6 || bitB f 11
    | none => false
  | none => false

/-- Does every literal of closure code `code`, in every function of the
    program, move its capture `j` into the environment (and is there one)?
    (AGORA-1678) Not one whose closure the function may hand back (`leavesB`;
    twice over the statements, for a loop) where the IR does not say that the
    environment owns the capture: nurlc's holds the handle there, and the
    frame releases the value. -/
def isMovedQ (tops : List (List W)) (prog : List CoreFn) (code : W) (j : Nat) : Bool :=
  let ls := prog.foldrK (fun p acc => (litsOf code p.body).mapK (p, ·) ++ acc) []
  !ls.isEmpty && (ls.allK fun e => movedAt e.1 e.2.1 e.2.2 j) &&
    (capOwnedB prog code j || ls.allK fun e =>
      !leavesB tops e.1 (e.2.2 ++ e.2.2) ((e.2.1[1]?.bind idOf).toList))

/-- (AGORA-1644, the translator's `__borrowed_param`) Is variable `y` of the
    function, no closure's code, a parameter it borrows and changes in no way
    (its A2 mode `.inp`)? -/
def borrowedParam (c : Ctx) (y : Nat) : Bool :=
  !c.clo && (lastVar c.rvars y).mapK (·.2.1) == some 0 && !bitB (c.flags y) 1 && !bitB (c.flags y) 2 &&
    !changedB c.sum y

/-- A capture split by the literal (`__closure_lit`): its variable, by
    value (its A2 type), or by name (its mode and type where it is read). -/
def capSplit (c : Ctx) (q : CoreFn) : Nat → List (Nat × Nat) →
    Option (List (Nat × Ty) × List (Nat × PMode × Ty))
  | _, [] => some ([], [])
  | j, (y, k) :: r => do
    let nm ← namedCapOf c.cl q k
    let (vals, cs) ← capSplit c q (j + 1) r
    if nm && !isMovedQ c.tops c.prog q.name j then
      let md ← capModeOf c.cl q k
      let vl ← c.vl y
      -- (AGORA-1644) A2 captures by name a binding that owns its slot
      -- (`A2.CapsOK`), which a borrowed parameter does not
      if borrowedParam c y then none
      pure (vals, (c.var y, md, vl) :: cs)
    else
      -- (AGORA-1187: a static capture, a view of static text)
      let st := (statCapsOf c.cl.sc q.name).containsK k
      let ct ← if st then some (.slice .int) else capTyS (c.cl.sp q) (c.ty y)
      -- (AGORA-1644) an option or a result the environment owns a copy of:
      -- the copy is not translated
      if bitB (baseFlags q.rvars k) 11 && startsB (tyD c.rvars y kEmpty) optHeadB then none
      -- (AGORA-1187) a capture its environment owns (bit 11) taken from a
      -- parameter the function does not take as `sink`: nurlc lends it; only
      -- a String's or a Vec of numbers' lend is translated (`lendCaps`)
      if bitB (baseFlags q.rvars k) 11 && (lastVar c.rvars y).mapK (·.2.1) == some 0 && !bitB (c.flags y) 2 &&
          (match ct with | .int => false | _ => true) && !(lendCapsOf c.cl.lc q.name).containsK k && !st then none
      pure ((c.var y, ct) :: vals, cs)

/-- The interface a closure value is of (`__fn_sigma`). -/
def sigmaOf : Option Ty → Option Nat
  | some (.fn [σ] .any) => some σ
  | some (.fn [σ] .send) => some σ
  | some (.fn [σ] .lent) => some σ
  | _ => none

/-- (AGORA-1644, the translator's `__cap_of_lent`) Is parameter `sid` of
    function `f` one it only borrows and never changes, and capture `k` of
    code `q` one the code does not change either? -/
def capOfLent (tops : List (List W)) (f : CoreFn) (sid : Nat) (q : CoreFn) (k : Nat) : Bool :=
  !startsB f.name closureB && !bitB (baseFlags f.rvars sid) 1 && !changedB (sumOf tops f.name) sid &&
    !bitB (baseFlags q.rvars k) 3 && !changesB tops q k && !replacesB q.body k

/-- (AGORA-1054) Each closure code's lending captures (`__lend_caps`): a
    capture `CORE_VF_ENVOWN` (bit 11) of type `%String` or `%Vec__i64`
    that every literal of the code takes from a parameter of its function
    (kind 0) the function does not take as `sink` (bit 2). nurlc's
    environment holds it as the parameter's handle (`__capture_lends`): a
    view. (AGORA-1644) Without the flag too (a closure that is not
    returned), where neither the function nor the code changes it
    (`capOfLent`): a borrowed parameter stays as it is for the whole scope,
    and a capture by name is of a binding that owns its slot (`A2.CapsOK`). -/
def lendCaps (tops : List (List W)) (prog : List CoreFn) : List (W × List Nat) :=
  let obs : List (W × Nat × Bool) := prog.foldlK (fun acc f => f.body.foldlK (fun acc l =>
    match l with
    | kLet :: _ :: kClosure :: c :: rest =>
      match prog.findK? (·.name == c) with
      | none => acc
      | some q =>
        let ck := (q.vars.filterK (·.2.1 == 3)).mapK (·.1)
        let caps := rest.drop 1
        acc ++ ((idxFrom 0 ck).filterMap fun e =>
          let k := e.2
          let kty := tyD q.rvars k kEmpty
          let own := bitB ((lastVar q.rvars k).mapK (·.2.2.1) |>.getD 0) 11
          if kty == kString || kty == enc "%Vec__i64" then
            let lend := match caps[e.1]? with
              | some w => match vref w with
                | some sid =>
                  -- (its effective flags, `Ctx.flags` / `__vflags`: a `sink`
                  -- the summary infers counts, review)
                  let base := (lastVar f.rvars sid).mapK (·.2.2.1) |>.getD 0
                  let eff := if sid < f.np && sinkP (sumOf tops f.name) sid && !bitB base 1 && !bitB base 2
                    then base + 4 else base
                  (lastVar f.rvars sid).mapK (·.2.1) == some 0 && !bitB eff 2 && (own || capOfLent tops f sid q k)
                | none => false
              | none => false
            some (c, k, lend)
          else none)
    | _ => acc) acc) []
  let codes := obs.foldlK (fun a o => if a.containsK o.1 then a else a ++ [o.1]) []
  codes.mapK fun c =>
    let yes := (obs.filterK fun o => o.1 == c && o.2.2).mapK (·.2.1)
    let no := (obs.filterK fun o => o.1 == c && !o.2.2).mapK (·.2.1)
    (c, yes.filterK (!no.containsK ·))

/-- (AGORA-1187, the translator's `__lit_bound`) Is `k` a binding nurlc binds
    to a literal's constant: named (kind 1), immutable raw text with no copy
    of its own (`litViewB`'s flags), whose one `let` is `let k use c` and
    which nothing assigns? -/
def litBoundB (rvs : VTab) (body : List (List W)) (k : Nat) : Bool :=
  let flagsOk := match lastVar rvs k with
    | some (_, kd, fl, t) => kd == 1 && t == kI8p && fl % 2 == 0 && fl / 2 ^ 9 % 2 == 0
    | none => false
  let isLet : List W → Bool := fun l => match l with
    | w0 :: j :: _ => w0 == kLet && natOf j == some k
    | _ => false
  let litLet : List W → Bool := fun l => match l with
    | _ :: _ :: w2 :: op :: _ => w2 == kUse && op == kC
    | _ => false
  let assigns : List W → Bool := fun l => match l with
    | w0 :: w1 :: _ => w0 == kAssign && varOf w1 == some k
    | _ => false
  let lets := body.filterK isLet
  flagsOk && lets.length == 1 && lets.allK litLet && !body.anyK assigns

/-- (AGORA-1187, the translator's `__stat_caps`) Each closure code's static
    captures: a capture of raw text that every literal of the code takes
    from a binding of its function nurlc binds to a literal's constant
    (`litBoundB`), or from a raw string parameter of it (no closure's code)
    that it only reads (`viewParamB`), where the code is no spawned one (a `send` environment
    holds no view) nor a run-once one, and neither takes the capture by
    pointer (bit 3) nor changes it or gives it a new value, nor lends it
    (`lendCaps`). nurlc's environment holds the constant's address, or the
    parameter's: a view, by value, of static text or of what the parameter
    views. -/
def statCaps (tops : List (List W)) (prog : List CoreFn) (cl : CloTab) : List (W × List Nat) :=
  let obs : List (W × Nat × Bool) := prog.foldlK (fun acc f => f.body.foldlK (fun acc l =>
    match l with
    | kLet :: _ :: kClosure :: c :: rest =>
      match prog.findK? (·.name == c) with
      | none => acc
      | some q =>
        let ck := (q.vars.filterK (·.2.1 == 3)).mapK (·.1)
        let caps := rest.drop 1
        let codeOk := !cl.sp q && !cl.tk.containsK q.name
        acc ++ ((idxFrom 0 ck).filterMap fun e =>
          let k := e.2
          if tyD q.rvars k kEmpty == kI8p then
            let st := codeOk && (match caps[e.1]? with
              | some w => match vref w with
                | some sid => litBoundB f.rvars f.body sid ||
                    -- (or a raw string parameter its function, no closure's
                    -- code, only reads: a view the environment holds a copy of)
                    (!startsB f.name closureB && (lastVar f.rvars sid).mapK (·.2.1) == some 0 &&
                      tyD f.rvars sid kEmpty == kI8p && viewParamB cl (sumOf tops f.name) f sid)
                | none => false
              | none => false) &&
              !bitB (baseFlags q.rvars k) 3 && !changesB cl.tyls q k && !replacesB q.body k &&
              !(lendCapsOf cl.lc q.name).containsK k
            some (c, k, st)
          else none)
    | _ => acc) acc) []
  let codes := obs.foldlK (fun a o => if a.containsK o.1 then a else a ++ [o.1]) []
  codes.mapK fun c =>
    let yes := (obs.filterK fun o => o.1 == c && o.2.2).mapK (·.2.1)
    let no := (obs.filterK fun o => o.1 == c && !o.2.2).mapK (·.2.1)
    (c, yes.filterK (!no.containsK ·))

/-- (AGORA-1187) Is the capture at position `a` of closure code `code` a
    static one (`litCaptStaticB`'s question)? -/
def statAt (prog : List CoreFn) (cl : CloTab) (code : W) (a : Nat) : Bool :=
  match prog.findK? (·.name == code) with
  | some q => match ((q.vars.filterK (·.2.1 == 3)).mapK (·.1))[a]? with
    | some k => (statCapsOf cl.sc code).containsK k
    | none => false
  | none => false

/-- (AGORA-1054) What a function's result holds besides what it lends
    (`__rholds`): for a closure it returns, a view of each parameter its
    summary's `retclo` names, read only or `inout`. -/
def retHolds (sm : Summary) (ps : List (PMode × Ty)) (rt : Ty) : List (Nat × Kind) :=
  match rt with
  | .fn _ _ => (idxFrom 0 ps).filterMap fun e =>
      if sumHasWord sm kRetclo e.1 && (match e.2.1 with
        | .inp => true
        | .inout _ => true
        | _ => false) then some (e.1, .view) else none
  | _ => []

/-- (AGORA-1054) A literal's captures by value, each lending one (`lq`,
    the code's capture ids) replaced by a fresh view of it (`.view`, a
    `.slice .int`); the views' bindings, in order. -/
def litViews (lq : List Nat) : List ((Nat × Ty) × Nat) → M (List (Nat × Ty) × List (Nat × Rhs))
  | [] => pure ([], [])
  | ((v, ct), k) :: r => do
    let (v', b) ← (if lq.containsK k then do
        let x ← M.fresh
        pure ((x, Ty.slice .int), [(x, Rhs.view v)])
      else match ct with
        -- (AGORA-1319) a closure of class `lent`: its copy is packed
        | .fn [_] .lent => do
          let x ← M.fresh
          pure ((x, ct), [(x, Rhs.dup v)])
        | _ => pure ((v, ct), []))
    let (vs, bs) ← litViews lq r
    pure (v' :: vs, b ++ bs)

/-- Does closure code `q` take its capture `k` over (`__cap_taken`,
    `CORE_VF_TAKEN`, 64)? -/
def capTakenB (q : CoreFn) (k : Nat) : Bool :=
  (lastVar q.rvars k).mapK (·.2.1) == some 3 && bitB (baseFlags q.rvars k) 6

/-- (AGORA-1054) A run-once closure's captures by value, each one its code
    `q` takes over `some` of it; the bindings that make them, in order. -/
def litSomes (q : CoreFn) : List ((Nat × Ty) × Nat) → M (List (Nat × Ty) × List (Nat × Rhs))
  | [] => pure ([], [])
  | ((v, ct), k) :: r => do
    let (v', b) ← (if capTakenB q k then do
        let x ← M.fresh
        pure ((x, Ty.sum .int ct), [(x, Rhs.inr .int v)])
      else pure ((v, ct), []))
    let (vs, bs) ← litSomes q r
    pure (v' :: vs, b ++ bs)

/-- One pass of the `use` copies of `tv` (`__take_vals`): a line
    `let d use v<s>` with `s` in it adds `d`. -/
def takeUseStep (body : List (List W)) (tv : List Nat) : List Nat :=
  body.foldlK (fun acc l => match l with
    | [kLet, j, kUse, w] => match idOf j, vIdOf (wordOf w) with
      | some d, some y => if acc.containsK y && !acc.containsK d then acc ++ [d] else acc
      | _, _ => acc
    | _ => acc) tv

def takeUses (body : List (List W)) : Nat → List Nat → List Nat
  | 0, tv => tv
  | n + 1, tv => let t' := takeUseStep body tv; if t'.length == tv.length then tv else takeUses body n t'

/-- (AGORA-2038) Do the statements only call the closure that the variables
    `ds` hold, a literal and its `use` copies? Each of them is given a value
    once, and a line names one as the closure it calls or as the source of a
    copy that is one of them, and in no other place. (A callee's name, a
    type's or a variant's after `call`, `closure` and `agg`, and the fields
    of a place past its root, name no variable.) -/
def onlyCalledB (body : List (List W)) (ds : List Nat) : Bool :=
  let quiet (ws : List W) : Bool := !ws.anyK fun w => match rootOf w with | some k => ds.containsK k | none => false
  let quietR (rv : List W) : Bool := match rv with
    | h :: _ :: args => if h == kCall || h == kClosure || h == kAgg then quiet args else quiet rv
    | _ => quiet rv
  let named (w : W) : Bool := match vref w with | some k => ds.containsK k | none => false
  (body.allK fun l => match l with
    | [kLet, _, kUse, w] => named w || quiet [w]
    | kLet :: _ :: kCallind :: _ :: _ :: args => quiet args
    | kEval :: kCallind :: _ :: _ :: args => quiet args
    | kLet :: _ :: rv => quietR rv
    | kAssign :: d :: rv => quiet [d] && quietR rv
    | kEval :: rv => quietR rv
    | _ => quiet l) &&
  (body.filterK fun l => match l with
    | kLet :: j :: _ => (match idOf j with | some d => ds.containsK d | none => false)
    | _ => false).length == ds.length

/-- (AGORA-2038, the translator's `__direct_vals`) The variables that hold a
    closure whose code gives a binding it captures by name a new value, where
    the function does nothing with it but call it: each with its literal's
    words (`lets`: the body's `let` lines). Such a variable holds the environment alone, and a call of it is a
    call of the code, which is what a call through the package runs
    (`Step.callc`). A package would name the captured binding, and the first
    call, which replaces what the binding holds, would end it. -/
def directVals (prog : List CoreFn) (tk : List W) (body lets : List (List W)) : List (Nat × List W) :=
  let lits := lets.filterMap fun l => match l with
    | _ :: j :: w2 :: f :: r =>
      if w2 != kClosure || tk.containsK f then none else
      match prog.findK? (·.name == f) with
      | some q => if q.vars.anyK (fun v => v.2.1 == 3 && replacesB q.body v.1) then (idOf j).mapK (·, f :: r) else none
      | none => none
    | _ => none
  lits.flatMap fun e =>
    let ds := takeUses body (body.length + 1) [e.1]
    if onlyCalledB body ds then ds.mapK (·, e.2) else []

-- a function and a field named like the closure's variable are no use of it;
-- the variable as an argument, or a place in it, is one
example : onlyCalledB [[kLet, enc "3", kClosure, enc "__closure_1", kOne, enc "v8"], [kEval, kCall, enc "v3", kZero],
    [kEval, kCall, enc "g", kOne, enc "v8/v3"], [kLet, enc "4", kCallind, kOne, enc "v3"]] [3] = true := by decide +kernel
example : onlyCalledB [[kLet, enc "3", kClosure, enc "__closure_1", kOne, enc "v8"], [kEval, kCall, enc "g", kOne, enc "v3"]] [3] = false := by
  decide +kernel
example : onlyCalledB [[kLet, enc "3", kClosure, enc "__closure_1", kOne, enc "v8"], [kAssign, enc "v8", kUse, enc "v3/f"]] [3] = false := by
  decide +kernel

/-- (AGORA-2038, the translator's `__stub_rv`) The lines `body` with each call
    of a closure that `dv` (`directVals`) holds a call of its code: what the
    function's term would call, so what its stub names (`C.Completes`). -/
def directCalls (dv : List (Nat × List W)) (body : List (List W)) : List (List W) :=
  if dv.isEmpty then body else
  let code (c0 : W) : Option W := (vref c0).bind fun k => (dv.findK? (·.1 == k)).bind fun e => e.2.head?
  body.mapK fun l => match l with
    | w0 :: j :: w2 :: n :: c0 :: args =>
      if w0 == kLet && w2 == kCallind then (match code c0 with | some f => kLet :: j :: kCall :: f :: n :: c0 :: args | none => l)
      else if w0 == kEval && j == kCallind then (match code n with | some f => kEval :: kCall :: f :: w2 :: n :: c0 :: args | none => l)
      else l
    | [w0, h, n, c0] =>
      if w0 == kEval && h == kCallind then (match code c0 with | some f => [kEval, kCall, f, n, c0] | none => l) else l
    | _ => l

/-- `closure f n caps…` bound to `dest` (`__closure_lit`): the captures by
    value copied into the environment (none: a number; more: pairs), packed
    with the code `f` and the interface of `dest`'s type, the others by
    name; the bindings it needs first (`pre`). The code is a closure's
    (`__closure_…`; stricter: the translator takes any function of the
    program), and its captures (its variables of kind 3) are the
    literal's, one each, each a variable. -/
def cloLitS (c : Ctx) (ws : List W) (dest : Nat) : M (List (Nat × Rhs) × Rhs) :=
  match ws with
  | fname :: n :: caps0 =>
    if natOf n != some caps0.length || !startsB fname closureB then M.fail
    else do
      let qi ← M.lift (indexOf (c.prog.mapK (·.name)) fname)
      let q ← M.lift (nth? c.prog qi)
      let ys ← M.lift (caps0.mapM vref)
      let ck := (q.vars.filterK (·.2.1 == 3)).mapK (·.1)
      if ck.length != ys.length then M.fail
      let (vals0, cs) ← M.lift (capSplit c q 0 (ys.zip ck))
      -- (AGORA-1054) a lending capture: a view of the parameter is packed
      let byv := ((idxFrom 0 (ys.zip ck)).filterK fun e =>
        !((namedCapOf c.cl q e.2.2).getD false && !isMovedQ c.tops c.prog q.name e.1)).mapK (·.2.2)
      if byv.length != vals0.length then M.fail
      let lq := lendCapsOf c.cl.lc q.name
      let (vals1, vpre0) ← litViews lq (vals0.zip byv)
      -- (AGORA-1054) in a run-once closure's environment a capture its code
      -- takes over is `some` of it
      -- (A2's call that hands the environment over, `callcE`, takes no
      -- capture by name)
      if c.cl.tk.containsK fname && !cs.isEmpty then M.fail
      let (vals, somes) ← if c.cl.tk.containsK fname then litSomes q (vals1.zip byv) else pure (vals1, [])
      let vpre := vpre0 ++ somes
      -- (step 10) a spawned closure (class `send`) holds nothing by name
      if c.cl.sp q && !cs.isEmpty then M.fail
      let σ ← M.lift (sigmaOf (c.vl dest))
      let direct := c.dv.anyK (·.1 == dest)
      let (pre, y) ← (match vals.reverseK with
        | [] => do
          let y ← M.fresh
          pure ([(y, .expr (.lit 0))], y)
        | last :: init => pairUp (init.mapK (·.1)) last.1)
      -- (AGORA-2038) one the function only calls: its environment alone
      if direct then pure (vpre ++ pre, .var y) else
      pure (vpre ++ pre, .pack [qi] (envTy (vals.mapK (·.2))) [σ] y cs)
  | _ => M.fail

/-- (AGORA-2038) The code of the literal `closure f n caps…`, and the bindings
    it captures by name, which a call of it takes after its arguments. -/
def directCode (c : Ctx) (f : W) (caps : List W) : Option (Nat × List Nat) := do
  let qi ← indexOf (c.prog.mapK (·.name)) f
  let q ← nth? c.prog qi
  let ys ← caps.mapM vref
  let (_, cs) ← capSplit c q 0 (ys.zip ((q.vars.filterK (·.2.1 == 3)).mapK (·.1)))
  pure (qi, cs.mapK (·.1))

/-- `callind n c args…` (`__callind`): method 0 of the closure value `c`,
    of its type's interface (A2's `callc`), into `x0` (`none`: a fresh
    variable). -/
def callindS (c : Ctx) (ws : List W) (x0 : Option Nat) (rest : Stmt) : M Stmt :=
  match ws with
  | n :: c0 :: args =>
    if natOf n != some (args.length + 1) || c0 == kC then M.fail
    else do
      let k ← M.lift (vref c0)
      let σ ← M.lift (sigmaOf (c.vl k))
      -- (AGORA-1260) the closure type's arguments: a raw string one is lent
      -- text, handed as a direct call hands a view parameter its argument:
      -- a literal its static text, a binding's owned text a view of it
      let csig := (cloSigB (wordOf (tyD c.rvars k kEmpty))).getD []
      let (pre, zs) ← (idxFrom 1 args).foldlM (fun (acc : List (Nat × Rhs) × List Nat) e => do
          let raw := csig[e.1]? == some i8pB
          if raw && e.2 == kC then do
            let a ← M.fresh
            pure (acc.1 ++ [(a, Rhs.slit [])], acc.2 ++ [a])
          else do
            let a ← argvarS c e.2
            match vref e.2 with
            | some y =>
              if raw && !c.views.containsK y then do
                let tv ← M.fresh
                pure (acc.1 ++ [(tv, Rhs.view a)], acc.2 ++ [tv])
              else pure (acc.1, acc.2 ++ [a])
            | none => pure (acc.1, acc.2 ++ [a])) ([], [])
      let x ← xfS x0
      -- (AGORA-1187) raw text handed back is a view (its interface's):
      -- nurlc copies it (`__nurl_ownstr`, its code marks it not owned): the
      -- copy reads it, then is text of its own
      let (xr, body) ← if csig.head? == some i8pB then do
          let xr ← M.fresh
          let rd ← M.fresh
          pure (xr, Stmt.letv rd (.expr (.slen xr)) (.letv x (.new .int) rest))
        else pure (x, rest)
      -- (AGORA-1054) through a run-once closure: its environment handed over
      let st : Stmt ← match c.dv.findK? (·.1 == k) with
        | some (_, f :: _ :: caps) => do
          let (qi, cs) ← M.lift (directCode c f caps)
          pure (Stmt.letcall xr qi (c.var k :: zs ++ cs) body)
        | _ => pure (if c.tv.containsK k then .callcE xr (c.var k) 0 zs body
            else .callc xr (c.var k) 0 σ zs body)
      pure (pre.foldrK (fun (b : Nat × Rhs) acc => .letv b.1 b.2 acc) st)
  | _ => M.fail

/-- A `let`/`assign … use vY` of a closure the translator refuses: a closure
    moves only from the temporary its literal made into its binding; given
    another binding, nurlc copies it, which the core IR does not show. -/
def cloCopied (c : Ctx) (more : List W) (asg : Bool) : Bool :=
  match more with
  | op :: _ => match vref op with
    | some y => (match c.ty y with | some (.fn _ _) => true | _ => false) && (asg || c.kind y != some 2)
    | none => false
  | [] => false

/-- `ret h` as the store of the result (`__stmts_`'s `ret`): a number is
    read, a buffer moves out. -/
def retR (c : Ctx) (h : W) : Option Rhs :=
  if h == kDash then some (.expr (.lit 0))
  -- (AGORA-980) a literal handed back as a view: a static block's text
  else if h == kC then some (if c.resSlit then .slit [] else .expr .any)
  else match vref h with
    | some k =>
      if c.int k then some (.expr (.var (c.var k)))
      else if c.obj k then some (.var (c.var k))
      else none
    -- (AGORA-1573: a number read out of a slice; AGORA-1639: a share of a
    -- global set at start)
    | none => match sliceNumR c h with
      | some r => some r
      | none => globAt c.cl h 0 c.tops

/-- (AGORA-1644, the translator's `__nums_copied`) The type of variable `h`
    where it is a struct of numbers alone: handed back, it is a value of the
    function's own, whoever the numbers were read from. -/
def numsCopyTy (c : Ctx) (h : W) : Option Ty :=
  match vref h with
  | some k => if c.resLent then none else match c.vl k with
    | some t => if numsProdB t then some t else none
    | none => none
  | none => none

/-- (AGORA-2170, the translator's `__ret_text`) Does the function hand back raw
    text that is its own on some paths and a literal on all the others
    (`ret_text=1`), as an owned result? -/
def retTextB (c : Ctx) : Bool := !c.resLent && c.sum.val kRetText == some [49]

example : kRetText = bytesOf "ret_text" := by decide +kernel

/-- (AGORA-1669, the translator's `__ret_copied`) Is `h`, handed back, copied
    by nurlc there: raw text the term has as a view, where the function's
    answer is the caller's own on every call (`ret_owned=str`), or on all but
    those that hand back a literal (`retTextB`)? A buffer handed over that
    someone else owns would be released twice. -/
def retCopyB (c : Ctx) (h : W) : Bool :=
  -- (AGORA-2233) a name with an owner beside it: the owner's value, or a copy
  ((vref h).bind (ownHand c)).isSome ||
  (numsCopyTy c h).isSome ||
  match vref h with
  | some k => !c.resLent && tyD c.rvars k kEmpty == kI8p &&
      (c.sum.val kRetOwned == some [115, 116, 114] || retTextB c) && c.vl k == some (.slice .int)
  -- (AGORA-2170) a literal, where the other answers are the function's own:
  -- text that no one releases, a fresh buffer to the caller, who would
  -- release it
  | none => h == kC && retTextB c

example : [115, 116, 114] = bytesOf "str" := by decide +kernel

/-- (AGORA-2244, the translator's `__part_lent`) Is `h`, no number and not
    copied (`retCopyB`), a payload, at any depth, of what a call lends? As the
    function's own it is a copy of nurlc's that its core IR does not name. -/
def partLentB (c : Ctx) (h : W) : Bool :=
  match vref h with
  | some k => !retCopyB c h && c.vl k != some .int && go (c.body.length + 1) k
  | none => false
where
  up (x : Nat) : Option Nat :=
    (c.body.findK? fun l => match l with
      | w0 :: w1 :: w2 :: w3 :: _ => w0 == kLet && w2 == kPayload && idOf w1 == some x && (vref w3).isSome
      | _ => false).bind fun l => vref (l.getD 3 0)
  go : Nat → Nat → Bool
    | 0, _ => true
    | n + 1, x => match up x with
      | some y => (up y).isSome && go n y || (up y).isNone && enumLentB c.tops c.body 8 y
      | none => false

/-- (AGORA-1669) That copy: a fresh buffer after a read of the view. -/
def retCopyS (c : Ctx) (h : W) : M Stmt :=
  match (vref h).bind fun k => (ownHand c k).mapK (k, ·) with
  | some (k, o) => ownHandS c k o c.rslot
  | none =>
  match numsCopyTy c h, vref h with
  | some t, some k => do
    let r ← M.fresh
    let (pre, x) ← anyNumsS t
    pure (wrapPre ((r, .fst (c.var k)) :: pre) (.assign c.rslot (.var x)))
  | _, none => do
  let x ← M.fresh
  pure (newS c x .int (.assign c.rslot (.var x)))
  | _, _ => do
  let x ← M.fresh
  let (pre, st) ← readWrap c h (newS c x .int (.assign c.rslot (.var x)))
  pure (wrapPre pre st)

/-- A `let`'s head (out of `go`, which the kernel unfolds once a
    statement: its size costs every statement): the variable, its type's
    destructor (a `letd`: step 8), and the lines after it where its value
    is returned at once (`retAt`). A closure bound from another binding is
    refused here (the translator's check, made before the value returned
    at once too: stricter). -/
def letHead (c : Ctx) (h1 h2 : W) (more : List W) (rest : List Item) :
    M (Nat × Option Nat × Option (List Item)) := do
  let k ← M.lift (idOf h1)
  if h2 == kUse && cloCopied c more false then M.fail
  -- (a binding of a destructor type is a `letd`, and its value is never
  -- returned at once: the translator's rule)
  let dt := c.cl.dtorF (tyD c.rvars k kEmpty)
  let atOnce := !c.dc && !(h2 == kCall || h2 == kClosure || h2 == kCallind) && dt.isNone && (h2 == kAgg || !retCopyB c (varW k))
  pure (k, dt, if atOnce then retAt h1 (rest.dropWhile isLD) else none)

/-- `let x r` returned at once, over the rest `r`: the result takes `rv`. -/
def retTerm (c : Ctx) (pre : List (Nat × Rhs)) (rv : Rhs) (d : Nat) (r : Stmt) : Stmt :=
  seqS (wrapPre pre (.seq (.assign c.rslot rv) (.exit d))) r

/-- (AGORA-2030, the translator's `__arm_line`) The line that binds `k`, a
    call's `String` or `Vec` made in an arm of a `?` or `??` that nurlc keeps
    past it (flag 16), bound once and given no other value, and not lent by
    the call (`vec_at`'s element); none for any other. -/
def armLine (c : Ctx) (k : Nat) : Option Nat :=
  match lastVar c.rvars k with
  | some (_, 2, fl, ty) =>
    if !bitB fl 4 || !(ty == kString || startsW ty vecTyB) then none
    else if c.body.anyK (fun l => match l with
        | w0 :: w1 :: _ => w0 == kAssign && w1 == varW k
        | _ => false) then none
    else match (idxFrom 0 c.body).filterK (fun e => match e.2 with
        | w0 :: w1 :: _ => (w0 == kLet || w0 == kForeach) && w1 == idW k
        | _ => false) with
      | [e] => (match e.2 with
        | _ :: _ :: w2 :: g :: _ => if w2 == kCall && callLendsB (sumOf c.tops g) then none else some e.1
        | _ => some e.1)
      | _ => none
  | _ => none

/-- (the translator's `__arm_join`) The line that declares the outermost join of
    raw text whose arms line `lk` lies in. -/
def armJoin (c : Ctx) (lk : Nat) : Option Nat :=
  ((idxFrom 0 c.body).findK? fun e => decide (e.1 < lk) && match e.2 with
    | [w0, w1, w2] => w0 == kLet && w2 == kNone && (match idOf w1 with
      | some j => (match lastVar c.rvars j with
          | some (_, 2, _, ty) => ty == kI8p
          | _ => false) &&
        (c.body.drop (lk + 1)).anyK fun l => match l with
          | w0 :: w1 :: _ => w0 == kAssign && w1 == varW j
          | _ => false
      | none => false)
    | _ => false).mapK (·.1)

/-- Is one of the `let` lines `lets` a join of raw text, `let j none`? -/
def textJoinB (vs : VTab) (lets : List (List W)) : Bool :=
  lets.anyK fun l => match l with
    | _ :: w1 :: w2 :: _ => w2 == kNone && (match idOf w1 with
      | some j => tyD vs j kEmpty == kI8p
      | none => false)
    | _ => false

/-- The join line of a temporary that outlives the arm it is made in; none in
    a function without such a join (`Ctx.tj`). -/
def armTempAt (c : Ctx) (k : Nat) : Option Nat := 
  if c.tj then (armLine c k).bind (armJoin c) else none

/-- (the translator's `__arm_temps`) Those temporaries of the join `j`, each
    with its type: declared before it (`.undef`), given its value in the arm,
    so that the join's value may view it. -/
def armTemps (c : Ctx) (j : Nat) : Option (List (Nat × Ty)) :=
  if !(match lastVar c.rvars j with | some (_, 2, _, ty) => ty == kI8p | _ => false) then some [] else
  match (idxFrom 0 c.body).findK? (fun e => match e.2 with
      | [w0, w1, w2] => w0 == kLet && w1 == idW j && w2 == kNone
      | _ => false) with
  | none => some []
  | some (lj, _) =>
    ((c.body.drop (lj + 1)).filterMap fun l => match l with
      | w0 :: w1 :: w2 :: _ :: _ => if w0 == kLet && w2 == kCall then
          (match idOf w1 with | some k => if armTempAt c k == some lj then some k else none | none => none)
        else none
      | _ => none).mapM fun k => (tyOf c.cl (tyD c.rvars k kEmpty)).mapK (k, ·)

/-- `let k call …` over the rest `r`: one that outlives its arm gives its value
    to the binding made at the join. -/
def letCallS (c : Ctx) (more : List W) (k : Nat) (r : Stmt) : M Stmt :=
  if (armTempAt c k).isSome then do
    let xa ← M.fresh
    callAny c more (some xa) (.seq (.assign (c.var k) (.var xa)) r) (some k)
  else callAny c more (some (c.var k)) r (some k)

/-- (AGORA-1187) A type of numbers, buffers, structs and enums of them, with no
    view and no closure in it (`__plain`). -/
def plainTy : Ty → Bool
  | .int => true
  | .vec el => plainTy el
  | .prod a b => plainTy a && plainTy b
  | .sum a b => plainTy a && plainTy b
  | _ => false

/-- (AGORA-1324) Does `t` hold an `.rv` anywhere (the translator's
    substring test `.rv`)? -/
def rvIn : Ty → Bool
  | .rv => true
  | .vec t | .slice t | .arc t | .lk t | .cell t | .dtor _ t | .rguard t => rvIn t
  | .prod a b | .sum a b | .mus a b | .mup a b => rvIn a || rvIn b
  | _ => false

/-- (AGORA-1324) Does `t` hold a recursive type anywhere (`(.mus ` or
    `(.mup ` in its text)? -/
def muIn : Ty → Bool
  | .mus _ _ | .mup _ _ => true
  | .vec t | .slice t | .arc t | .lk t | .cell t | .dtor _ t | .rguard t => muIn t
  | .prod a b | .sum a b => muIn a || muIn b
  | _ => false

/-- (AGORA-1187) How many variables `madeLet` binds for a fresh value of
    type `t` (`__made_n`): one for a number or an empty buffer, a struct's
    parts' and its own, an enum's first payload's and its own (AGORA-1324: a
    recursive enum's unfolding's and its own); none for another type. -/
def madeN : Ty → Option Nat
  | .int => some 1
  | .vec el => if plainTy el then some 1 else none
  -- (an enum: its first variant, of a fresh first payload)
  | .sum a _ => (madeN a).mapK (· + 1)
  -- (AGORA-1324) a recursive enum: its unfolding's, folded
  | .mus a b => if rvIn a || muIn b then none else (madeN a).mapK (· + 2)
  | .prod a b => do
    let na ← madeN a
    let nb ← madeN b
    pure (na + nb + 1)
  | _ => none

/-- (AGORA-1187) A fresh value of type `t` bound to `k` around `s`
    (`__made_let`): a number, an empty buffer, a struct's parts bound to
    the variables after `k` (its first part's, then its second's) and
    paired; an enum's first variant of its first payload, made after `k`;
    (AGORA-1324) a recursive enum's unfolding made at `k + 1` and folded. -/
def madeLet (k : Nat) (s : Stmt) : Ty → Stmt
  | .int => .letv k (.expr (.lit 0)) s
  | .vec el => .letv k (.new el) s
  | .sum a b => madeLet (k + 1) (.letv k (.inl (k + 1) b) s) a
  | .mus a b =>
    madeLet (k + 2) (.letv (k + 1) (.inl (k + 2) (b.inst (.mus a b))) (.letv k (.fold (k + 1) (.mus a b)) s)) a
  | .prod a b =>
    let kb := k + 1 + (madeN a).getD 0
    madeLet (k + 1) (madeLet kb (.letv k (.pair (k + 1) kb) s) b) a
  | _ => s

/-- `let j none` with the temporaries of its arms declared around it; (AGORA-2201)
    a name with an owner beside it (`ownNames`) with that owner bound fresh
    around it, a join's name a borrow of it from the start (AGORA-2233: a join
    that shares the owner of the name it is given to, which comes ahead of it in
    `c.ow`, no more than that). -/
def letJoinS (c : Ctx) (ws : List W) (k : Nat) (dt : Option Nat) (r : Stmt) : M Stmt := do
  match lookupN c.ow k with
  | some o => do
    let t ← M.lift (tyOf c.cl (tyD c.rvars k kEmpty))
    if ws == [kNone] then
      let st := Stmt.letv (c.var k) (.borrow o) r
      pure (if (c.ow.findK? (·.2 == o)).mapK (·.1) == some k then madeLet o st t else st) else do
      let st ← letS c ws k dt r
      pure (madeLet o st t)
  | none =>
  if ws != [kNone] || !c.tj then letS c ws k dt r else do
    let st ← letS c ws k dt r
    let ats ← M.lift (armTemps c k)
    pure (ats.foldrK (fun e acc => .letv (c.var e.1) (.undef e.2) acc) st)

/-- `let k …` over the rest `r` (a destructor value a call hands back is
    refused, as the translator refuses it; one through a closure too,
    stricter). -/
def letRest (c : Ctx) (k : Nat) (h2 : W) (more : List W) (dt : Option Nat) (r : Stmt) : M Stmt :=
  if h2 == kCall then if dt.isSome then M.fail else letCallS c more k r
  else if h2 == kClosure then do
    let (pre, rv) ← cloLitS c more k
    pure (wrapPre pre (.letv (c.var k) rv r))
  else if h2 == kCallind then if dt.isSome then M.fail else callindS c more (some (c.var k)) r
  else letJoinS c (h2 :: more) k dt r

/-- `eval …` over the rest `r`. -/
def evalRest (c : Ctx) (h1 : W) (more : List W) (r : Stmt) : M Stmt :=
  if h1 == kCall then callAny c more none r
  else if h1 == kCallind then callindS c more none r
  else do
    let x ← M.fresh
    let (pre, rv) ← rhsS c (h1 :: more) none false
    pure (wrapPre pre (.letv x rv r))

/-- What `go` hands each kind of statement: itself, at the fuel left
    (`fun c' => go c' f`), for the statements after it and the blocks in
    it. Each kind is a definition of its own, so that a step of `go` the
    kernel takes stands for `go`'s dispatch alone, not every kind's body:
    the kernel puts a definition's arguments into the whole of its body
    when it unfolds it. -/
abbrev GoR := Ctx → Bool → List Item → Stmt → M Stmt

/-- (AGORA-2250, the translator's `__lent_temp`) Does the temporary `k` hold
    what a call lends on every call: raw text (`string_data`'s, a `borrowedB`
    function's), or a value lent whole (`vec_at`'s element, `lendsWholeB`)? Its
    drop releases nothing: what it views is held to its owner by the borrow. -/
def lentTempB (c : Ctx) (k : Nat) : Bool :=
  match c.body.findK? (fun l => match l with
      | w0 :: w1 :: _ :: _ => w0 == kLet && w1 == idW k
      | _ => false) with
  | some (_ :: _ :: w2 :: f :: _) => w2 == kCall &&
      (let sm : Summary := headNF (sumOf c.tops f)
       (tyD c.rvars k kEmpty == kI8p && borrowedB sm) || lendsWholeB sm)
  | _ => false

/-- `drop h …`: a number's drop is nothing, nor is that of what a call
    lends (`lentTempB`); a buffer's or a view's is its
    scope's end, the same only if no line after it names it, or a view of
    it (`__views_of`): every word of every line after it (as bits,
    `maskAfter`, for variables up to `maskB`). -/
def goDrop (c : Ctx) (g : GoR) (rest : List Item) (tail : Stmt) (h : W) (after : List (List W)) : M Stmt := do
  let k ← M.lift (idOf h)
  if c.int k || c.ty k == some .int then g c false rest tail
  else if c.obj k then
    if lentTempB c k then g c false rest tail else
    let es := if c.lh.containsK k then c.edges else c.edges ++ c.ledges
    let dead := viewsOf k es (es.length + 1) [k]
    if (if dead.allK (· ≤ maskB) then maskAfter after &&& dead.foldlK (fun m d => m ||| 2 ^ d) 0 != 0
        else after.anyK fun l => (lineIds l).anyK dead.containsK) then M.fail
    else g c false rest tail
  else M.fail

/-- (AGORA-1319) A closure code's constant answer of an option of a number:
    nurlc's zeroed value, `none` (`.inl 0`) into the result slot; the
    translator's, for `ret` and `retnx` alike. -/
def optNoneS (c : Ctx) : M Stmt := do
  let z ← M.fresh
  let o ← M.fresh
  pure (.letv z (.expr (.lit 0)) (.letv o (.inl z .int) (.assign c.rslot (.var o))))

/-- (AGORA-1286) An answer through an owner cell (`__stmts_`'s `ret`): a
    parameter's, or one passed on from a call that got the function's own cell,
    is lent as it is; a fresh one goes into the cell, and the result lends its
    payload (of a slice or raw text, a view of it); a literal, where the answer
    is raw text, is its static text (AGORA-2267); any other has no term. -/
def dcRetS (c : Ctx) (h : W) : M Stmt :=
  match vref h with
  | none => if h == kC && c.resSlit then pure (.assign c.rslot (.slit [])) else M.fail
  | some k =>
    let n := c.body.length + 1
    let asg := Stmt.assign c.rslot (.var (c.var k))
    if !c.obj k then M.fail
    else if dcLent c.tops c.rvars c.np c.body n k then pure asg
    else if dcPassedB c.tops c.rvars c.np c.body k && (c.body.anyK fun l => match l with
        | w0 :: w1 :: w2 :: g :: _ => w0 == kLet && w1 == idW k && w2 == kCall && dynCellCall c.cl c.prog c.tops g
        | _ => false) then pure asg
    else if !dcFresh c.tops c.rvars c.np c.body n k then M.fail
    else
      let put := Stmt.assign c.np (.inr .int (c.var k))
      if c.slo.containsK k || c.resSlit then do
        let g ← M.fresh
        pure (.seq put (.letv g (.getr c.np) (.assign c.rslot (.view g))))
      else pure (.seq put (.assign c.rslot (.getr c.np)))

/-- `ret h`: the result slot given `h`, and the exit of every block. -/
def goRet (c : Ctx) (g : GoR) (rest : List Item) (tail : Stmt) (h : W) : M Stmt := do
  if c.dc then
    let a ← dcRetS c h
    let d ← M.depth
    let r ← g c false rest tail
    return seqS (.seq a (.exit d)) r
  -- (a constant `none`, as `goRetnx`'s: a `ret` that is not its block's
  -- last item, under a top-level `defer`, is one too - review of #3020)
  if h == kC && c.resOpt then
    let a ← optNoneS c
    let d ← M.depth
    let r ← g c false rest tail
    return seqS (.seq a (.exit d)) r
  -- (AGORA-1677: a number a struct's field holds, read out through the pairs)
  if numPlaceB c h then
    let (fp, x) ← numFieldS c h
    let d ← M.depth
    let r ← g c false rest tail
    return seqS (.seq (wrapPre fp (.assign c.rslot (.expr (.var x)))) (.exit d)) r
  if !c.resLent && partLentB c h then M.fail
  if retCopyB c h then
    let st ← retCopyS c h
    let d ← M.depth
    let r ← g c false rest tail
    return seqS (.seq st (.exit d)) r
  let e ← M.lift (retR c h)
  let d ← M.depth
  let r ← g c false rest tail
  pure (seqS (.seq (.assign c.rslot e) (.exit d)) r)

/-- A `ret` that exits no block (`retnx`): the result slot given `h`. -/
def goRetnx (c : Ctx) (g : GoR) (rest : List Item) (tail : Stmt) (h : W) : M Stmt := do
  if c.dc then
    let a ← dcRetS c h
    let r ← g c false rest tail
    return seqS a r
  if h == kC && c.resOpt then
    let a ← optNoneS c
    let r ← g c false rest tail
    return seqS a r
  if numPlaceB c h then
    let (fp, x) ← numFieldS c h
    let r ← g c false rest tail
    return seqS (wrapPre fp (.assign c.rslot (.expr (.var x)))) r
  if !c.resLent && partLentB c h then M.fail
  if retCopyB c h then
    let st ← retCopyS c h
    let r ← g c false rest tail
    return seqS st r
  let e ← M.lift (retR c h)
  let r ← g c false rest tail
  pure (seqS (.assign c.rslot e) r)

/-- `let h1 h2 more…`. -/
def goLet (c : Ctx) (g : GoR) (rest : List Item) (tail : Stmt) (h1 h2 : W) (more : List W) : M Stmt := do
  let k ← M.lift (idOf h1)
  -- a closure bound from another binding (the translator's check,
  -- made here before the value returned at once too: stricter)
  if h2 == kUse && cloCopied c more false then M.fail
  -- (step 8) a binding of a destructor type is a `letd`, and its
  -- value is never returned at once (the translator's rule)
  let dt := c.cl.dtorF (tyD c.rvars k kEmpty)
  let atOnce := !c.dc && !(h2 == kCall || h2 == kClosure || h2 == kCallind) && dt.isNone && (h2 == kAgg || !retCopyB c (varW k))
  match (if atOnce then retAt h1 (rest.dropWhile isLD) else none) with
  | some after => do
    -- `let x r` whose value is returned at once: the result takes `r`
    -- (AGORA-1187: the copies a literal makes, bound around it, as `letS`
    -- binds them)
    let (pre, rv, cps) ← retRhs c (h2 :: more) k
    let d ← M.depth
    let r ← g c false after tail
    pure (seqS (wrapCopies cps (wrapPre pre (.seq (.assign c.rslot rv) (.exit d)))) r)
  | none => do
    let r ← g c false rest tail
    -- (a destructor value a call hands back is refused, as the
    -- translator refuses it; one through a closure too, stricter)
    if h2 == kCall then if dt.isSome then M.fail else letCallS c more k r
    else if h2 == kClosure then do
      let (pre, rv) ← cloLitS c more k
      pure (wrapPre pre (.letv (c.var k) rv r))
    else if h2 == kCallind then if dt.isSome then M.fail else callindS c more (some (c.var k)) r
    else letJoinS c (h2 :: more) k dt r

/-- `eval h1 more…`. -/
def goEval (c : Ctx) (g : GoR) (rest : List Item) (tail : Stmt) (h1 : W) (more : List W) : M Stmt := do
  let r ← g c false rest tail
  evalRest c h1 more r

/-- (AGORA-1573) A number stored into an element of a slice (`assign vS/*
    rhs`): the right-hand side evaluated, then the element reached as a read
    of it is, live and in bounds. A2 tracks no number a buffer holds, so the
    store is no more than that. -/
def goSliceStore (c : Ctx) (g : GoR) (rest : List Item) (tail : Stmt) (h1 : W) (more : List W) : M Stmt := do
  match more with
  | h2 :: more2 =>
    let at_ ← M.lift (if (h2 == kScalar || h2 == kUse) && (rootOf h1).any (fun y => h1 != lenW y) then sliceNumR c h1 else none)
    let ev ← evalRest c h2 more2 .skip
    let x ← M.fresh
    let r ← g c false rest tail
    pure (seqS (.seq ev (.letv x at_ .skip)) r)
  | [] => M.fail

/-- (AGORA-2102, the translator's `__borrow_given_owner`) Is `assign vY more` an
    owner given to a borrow: a temporary, or a binding with a drop flag of its
    own (4096), given to a `: ~` cursor that `rhsS` binds to a borrow (of a
    parameter or a binding, no view, not handed over for good, `movedOnB`), of
    a type that is no number and no struct of numbers and views alone? One
    binding of A2's is no borrow on some runs and an owner on others. -/
def borrowGivenOwnerB (c : Ctx) (y : Nat) (more : List W) : Bool :=
  match more with
  | [w2, w3] =>
    w2 == kUse && (match lastVar c.rvars y, (vref w3).bind (lastVar c.rvars) with
      | some (_, 1, fy, _), some (_, kt, ft, _) =>
        bitB fy 0 && (kt == 2 || kt == 1 && bitB ft 12) &&
          (match c.body.findK? (fun l => match l with
              | [w0, w1, _, _] => w0 == kLet && w1 == idW y
              | _ => false) with
           | some [_, _, h, w] => h == kUse && (match vref w with
              | some z => (match c.kind z with | some 0 | some 1 => true | _ => false) &&
                  !c.views.containsK z && !movedOnB c y z &&
                  (match c.vl z with
                   | some .int => false
                   | some t => !numsViewsB t
                   | none => false)
              | none => false)
           | _ => false)
      | _, _ => false)
  | _ => false

/-- The lines after the `let` whose word for its variable is `kw`. -/
def afterLet (kw : W) : List (List W) → List (List W)
  | [] => []
  | l :: r => match l with
    | w0 :: w1 :: _ => if w1 == kw && w0 == kLet then r else afterLet kw r
    | _ => afterLet kw r

/-- `ownDoneB` of the lines after the binding of `x`, up to the first that `at_`
    holds of: `lp`, the blocks open, each whether it is a loop. -/
def ownDoneL (c : Ctx) (x : Nat) (at_ : List W → Bool) (rest : List W → Bool) : List (List W) → List Bool → Bool
  | [], _ => false
  | l :: r, lp =>
    if at_ l then !(lp.anyK (·)) && r.allK fun l => !(mayNameB x l) || !(l.anyK fun w => rootOf w == some x || idOf w == some x) || rest l
    else match l with
      | [] => ownDoneL c x at_ rest r lp
      | w :: _ =>
        if w == kScope || w == kIf || w == kMatch || w == kDefer then ownDoneL c x at_ rest r (false :: lp)
        else if w == kLoop || w == kForeach then ownDoneL c x at_ rest r (true :: lp)
        else if w == kEnd then ownDoneL c x at_ rest r (lp.drop 1)
        else ownDoneL c x at_ rest r lp

/-- (AGORA-2233, the translator's `__own_done`) Is name `x` given and handed on no
    more after the line `l`, in no loop that its binding is not in: does every
    later line that names it drop it, or (`read`) lend it to a call or hand it
    back? -/
def ownDoneB (c : Ctx) (x : Nat) (l : List W) (read : Bool) : Bool :=
  ownDoneL c x (· == l) (fun l => match l with
    | w0 :: ws => w0 == kDrop || (read && ((ws.length == 1 && (w0 == kRet || w0 == kRetnx)) ||
        (match argsOfN c.prog c.tops x false l with | some n => n ≥ 1 | none => false)))
    | [] => false) (afterLet (idW x) c.body) []

/-- (AGORA-2233, the translator's `__own_hands`) Does line `l` hand variable `x`
    on, whole and once, to an owner: back to the caller, as an answer of the
    caller's own; to a parameter of the program's function that takes it over;
    into a `Vec`; into a literal that keeps no field as a lend (1024)? nurlc hands
    over the value where the name's drop flag is up, and a copy where it is down
    (`__nurl_cloneif`), and takes the flag down. -/
def ownHandsB (c : Ctx) (x : Nat) (l : List W) : Bool :=
  let called := match callOpsOf l with
    | some (f, _) => (indexOf (c.prog.mapK (·.name)) f).isSome && argsOfN c.prog c.tops x true l == some 1
    | none => false
  match l with
  | [w0, w1] => !c.resLent && (w0 == kRet || w0 == kRetnx) && w1 == varW x
  | w0 :: w1 :: w2 :: ws =>
    if w0 == kLet && w2 == kAgg then
      (match idOf w1 with | some k => !bitB (c.flags k) 10 | none => false) && movesWholeB c.rvars x l
    else if w0 == kEval && w1 == kCall && ws.length == 3 && prefixN vecPushB (wordOf w2) then
      -- (nurlc takes the name for a borrow of the element then, which may be
      -- read on: the last line that names it)
      (match ws with | [_, a, b] => b == varW x && rootOf a != some x && ownDoneB c x l false | _ => false)
    else called
  | _ => false

/-- (AGORA-2201, the translator's `__own_reads`) Is every line of the body that
    names `x` one that only reads it whole: its `drop`, a call that lends it
    (`argsOfN`), its own `let`, a join of no value (`void`), where `top` a
    value given to it, and a binding of it (`let k use vX`, `: `) that `sub`
    allows? (AGORA-2233) Or, where `hand`, one that hands it on whole
    (`ownHandsB`), and a join given to the name `to`, whose owner it shares.
    `still`: may a call it is lent to change what it holds (`lineChanges`): 1 a
    buffer changer may; 2 none (`ownStill`). -/
def ownReadsAt (c : Ctx) (x : Nat) (top hand : Bool) (to : Option Nat) (still : Nat) (sub : Nat → Bool) : Bool :=
  c.body.allK fun l =>
    !(mayNameB x l) ||
    (let own := match l with
      | w0 :: w1 :: _ => (w0 == kLet && w1 == idW x) || (w0 == kDrop && idOf w1 == some x) ||
          (top && w0 == kAssign && w1 == varW x)
      | _ => false
    let hit := (l.drop (if own then 2 else 1)).anyK fun w => rootOf w == some x
    !hit || (match l with
      | [w0, w1, w2, w3] => w0 == kAssign && (match vref w1 with
          | some k => tyD c.rvars k kEmpty == kVoid || (to == some k && w2 == kUse && w3 == varW x)
          | none => false)
      | _ => false) ||
    (!own && ((match argsOfN c.prog c.tops x false l with
      | some n => n ≥ 1 && still + lineChanges c.tops true l x ≤ 2
      | none => false) || (hand && ownHandsB c x l))) ||
    (top && match l with
      | [w0, w1, w2, w3] => w0 == kLet && w2 == kUse && w3 == varW x &&
          -- (a second name of a `: ~` one: nurlc gives it the value, and the name
          -- is a borrow of it, good after the next value comes)
          (c.kind x != some 1 || ownDoneB c x l true) &&
          (match idOf w1 with
           | some k => sub k
           | none => false)
      | _ => false))

/-- …the binding of a join being its name, which may be handed on. -/
def ownReads (c : Ctx) (x : Nat) (hand : Bool) (to : Option Nat) (still : Nat) : Bool :=
  ownReadsAt c x true hand to still fun k => (match lastVar c.rvars k with
    | some (_, 1, _, _) => !bitB (c.flags k) 0
    | _ => false) && ownReadsAt c k false (c.kind x == some 2) none still fun _ => false

/-- (AGORA-2201, the translator's `__own_asg`) Is every value given to `x`, of
    type `ty`, in the lines after its binding, a variable of its type that is a
    borrow or a value of the function's own (`ownGiven`)? (AGORA-2233) Or a join
    of such values that shares the owner beside `x` (`join`)? Then `why`: is one
    of the values the reason for an owner, a payload a call lent or, for a cursor
    (`cur`: a borrow from its binding on), a value of the function's own; and the
    joins (`grp`). `opn`: how many blocks are open. -/
def ownAsgL (c : Ctx) (x : Nat) (ty : W) (cur : Bool) (join : Nat → Option (Bool × List Nat)) :
    List (List W) → Nat → Bool → List Nat → Option (Bool × List Nat)
  | [], _, why, grp => some (why, grp)
  | l :: r, opn, why, grp =>
    match l with
    | [] => ownAsgL c x ty cur join r opn why grp
    | w :: ws =>
      if w == kScope || w == kIf || w == kMatch || w == kDefer || w == kLoop || w == kForeach then
        ownAsgL c x ty cur join r (opn + 1) why grp
      else if w == kEnd then
        match opn with
        | 0 => some (why, grp)
        | n + 1 => ownAsgL c x ty cur join r n why grp
      else if w == kAssign && (match ws with | w1 :: _ => rootOf w1 == some x | [] => false) then
        match ws with
        | [w1, w2, w3] =>
          if !(w1 == varW x && w2 == kUse) then none else
          match vref w3 with
          | none => none
          | some z =>
            if (splitS c x [w2, w3]).isSome || tyD c.rvars z kEmpty != ty then none else
            match ownGiven c z with
            | none => match join z with
              | none => none
              | some (wz, gz) => ownAsgL c x ty cur join r opn (why || wz) (grp ++ gz)
            | some g =>
              ownAsgL c x ty cur join r opn (why || (if cur then g else
                !g && (match c.body.findK? (fun l => match l with
                  | w0 :: w1 :: _ :: _ => w1 == idW z && w0 == kLet
                  | _ => false) with
                 | some (_ :: _ :: h :: _) => h == kPayload && payloadTakenB c.prog c.tops c.cl.tyls c.rvars c.body z
                 | _ => false))) grp
        | _ => none
      else ownAsgL c x ty cur join r opn why grp

/-- (AGORA-2201) `ownAsgL` of `x`, bound ahead of the lines `aft`; a join given
    to it is bound among those, named nowhere else, and its values looked at in
    the same way (to a depth). -/
def ownAsg (c : Ctx) (ty : W) (cur : Bool) : Nat → Nat → List (List W) → Option (Bool × List Nat)
  | 0, _, _ => none
  | d + 1, x, aft => ownAsgL c x ty cur (fun z =>
      if c.kind z != some 2 then none else
      match aft.findK? (fun l => match l with
          | w0 :: w1 :: _ :: _ => w1 == idW z && w0 == kLet
          | _ => false) with
      | some [_, _, h] => if h == kNone && ownReads c z false (some x) 2 then
          (ownAsg c ty cur d z (afterLet (idW z) aft)).mapK fun e => (e.1, e.2 ++ [z]) else none
      | _ => none) aft 0 false []

/-- (AGORA-2233, the translator's `__own_still`) What may a call change through the
    `: ~` name `x` (`ownReadsAt`'s `still`)? Nothing where a value given to it is a
    payload a match lends, or a join: the term's borrow of one has no such
    right. -/
def ownStill (c : Ctx) (x : Nat) : Nat :=
  if c.body.anyK fun l => match l with
    | [w0, w1, _, w3] => w1 == varW x && w0 == kAssign && (match vref w3 with
        | some z => c.kind z != some 0 && ownGiven c z != some true
        | none => false)
    | _ => false then 2 else 1

/-- (AGORA-2201) `ownAt` of the variable that `w1` names, bound by a join
    (`cur` false, kind 2) or as a cursor (kind 1, mutable). -/
def ownIf (c : Ctx) (w1 : W) (kd : Nat) (cur : Bool) (nx : Nat) : Option (List (Nat × Nat) × Nat) :=
  match idOf w1 with
  | none => none
  | some x =>
    match lastVar c.rvars x with
    | none => none
    | some (_, kx, fx, ty) =>
      if kx != kd then none else if cur && !bitB fx 0 then none else if ty == kI8p || intTy ty then none else
      if cur && !(c.body.anyK fun a => match a with
          | [w0, w1, w2, w3] => w1 == varW x && w0 == kAssign && borrowGivenOwnerB c x [w2, w3]
          | _ => false) then none else
      match ownAsg c ty cur 9 x (afterLet w1 c.body) with
      | some (true, grp) =>
        if !ownReads c x true none (if cur then ownStill c x else 2) then none else
        (tyOf c.cl ty).bind fun t =>
          if t == .int || numsViewsB t then none
          else (madeN t).mapK fun n => ((x, nx) :: grp.mapK fun z => (z, nx), nx + n + 1)
      | _ => none

/-- (AGORA-2201) The name that the `let` line `l` binds, its owner `nx`, where it
    is one of `ownNames`, with the joins that share the owner behind it, and the
    first number after what makes that. -/
def ownAt (c : Ctx) (l : List W) (nx : Nat) : Option (List (Nat × Nat) × Nat) :=
  match l with
  | [_, w1, h] => if h == kNone then ownIf c w1 2 false nx else none
  | [_, w1, h, _] => if h == kUse then ownIf c w1 1 true nx else none
  | _ => none

/-- (AGORA-2201, the translator's `__own_names`) The names of the function that
    hold a borrow on some paths and a value of their own on others, or lent
    payloads alone: a join (`: String r ?? ( get k ) { T x → x F →
    ( string_new ) }`), and a `: ~` cursor given a value of its own in a block
    (`borrowGivenOwnerB`). A binding of A2's is one or the other, so each has
    an owner beside it, bound fresh around it (`madeLet`): a value of the
    function's own goes to the owner, and the name is a borrow always. Only a
    name that is read whole, or handed on whole (`ownReads`); one changed has no
    term. A join given to such a name shares its owner (AGORA-2233), which outlives
    both. Of the body's `let` lines, the owners taking the numbers from `nx` on,
    before the function's first temporary: each name with its owner, and the first
    number after them all. -/
def ownNames (c : Ctx) : List (List W) → Nat → List (Nat × Nat) × Nat
  | [], nx => ([], nx)
  | l :: r, nx =>
    match ownAt c l nx with
    | some e =>
      let q := ownNames c r e.2
      (e.1 ++ q.1, q.2)
    | none => ownNames c r nx

/-- `assign h1 more…`. -/
def goAssign (c : Ctx) (g : GoR) (rest : List Item) (tail : Stmt) (h1 : W) (more : List W) : M Stmt := do
  -- (AGORA-1323) a number stored into a struct's field: the right-hand
  -- side evaluated first, in a scope of its own, then the field replaced
  -- in place (`fstoreChain`), before the rest
  match fstoreAt c h1 more with
  | some (y, k, n, h2, more2) => do
    let ev ← evalRest c h2 more2 .skip
    let ch ← fstoreS c h1 y k n
    let r ← g c false rest tail
    pure (seqS (.seq ev ch) r)
  | none => do
    -- (a closure is given no other value: the translator's check,
    -- before a store to a `void` is passed over)
    if (match more with | kUse :: m => cloCopied c m true | _ => false) then M.fail
    -- (AGORA-1102) a store to a scalar global (`assign c rhs`), a
    -- relaxed atomic A2 never tracks (CLAIM.md A3.6): the right-hand
    -- side evaluated and dropped, as `eval`
    if h1 == kC then
      match more with
      | h2 :: more2 =>
        let r ← g c false rest tail
        evalRest c h2 more2 r
      | [] => M.fail
    else
    match vref h1 with
    | none => goSliceStore c g rest tail h1 more
    | some y =>
    if (lastVar c.rvars y).mapK (·.2.2.2) == some kVoid then g c false rest tail
    -- (step 8) a destructor binding is given no other value
    else if (c.cl.dtorF (tyD c.rvars y kEmpty)).isSome then M.fail
    -- (AGORA-1116) nor is an owner a value a binding holds without owning it
    else if ownerGivenUnowned c y more && (lookupN c.ow y).isNone then M.fail
    -- (AGORA-2102) nor a borrow an owner, in a block of its own
    else if (splitS c y more).isNone && borrowGivenOwnerB c y more && (lookupN c.ow y).isNone then M.fail
    else match lookupN c.ow y with
    | some o => do
      -- (AGORA-2201) a name with an owner beside it: a borrow of what it is
      -- given, which is the owner's first where it is the function's own
      let z ← M.lift ((more[1]?).bind vref)
      let r ← g c false rest tail
      pure (if ownLent c z then seqS (.assign (c.var y) (.borrow (c.var z))) r
        else seqS (.seq (.assign o (.var (c.var z))) (.assign (c.var y) (.borrow o))) r)
    | none => do
      let (pre, rv, cps, x2) ← asgPre c y more
      let r ← g c false rest tail
      pure (asgTerm c y more pre rv cps x2 r)

/-- A statement line (`Item.st`), by its first word. -/
def goSt (c : Ctx) (g : GoR) (rest : List Item) (tail : Stmt) : List W → M Stmt
  | [] => M.fail
  | w :: ws =>
    if w == kLine then g c false rest tail
    else if w == kBreak then do
      let ex ← M.loopExit true
      let r ← g c false rest tail
      pure (seqS ex r)
    else if w == kContinue then do
      let ex ← M.loopExit false
      let r ← g c false rest tail
      pure (seqS ex r)
    else if w == kRet then
      match ws with
      | h :: _ => goRet c g rest tail h
      | [] => M.fail
    else if w == kLet then
      match ws with
      | h1 :: h2 :: more => goLet c g rest tail h1 h2 more
      | _ => M.fail
    else if w == kEval then
      match ws with
      | h1 :: more => goEval c g rest tail h1 more
      | [] => M.fail
    else if w == kAssign then
      match ws with
      | h1 :: more => goAssign c g rest tail h1 more
      | [] => M.fail
    else M.fail

/-- `if cw a b`. A literal condition (`if T`, `if F`: nurlc's `core_if_begin`
    prints one the code branches on alone) is that number (AGORA-1196). -/
def goIte (c : Ctx) (g : GoR) (rest : List Item) (tail : Stmt) (cw : W) (a b : List Item) : M Stmt := do
  -- (AGORA-1187: a number field, read through the pairs into a temporary
  -- bound around the `if`, `operandP`)
  let (pre, o) ← (if cw == kT then pure ([], .lit 1) else if cw == kF then pure ([], .lit 0)
    else operandP c cw)
  let sa ← g c true a .skip
  let sb ← g c true b .skip
  let r ← g c false rest tail
  pure (seqS (wrapPre pre (.ite o sa sb)) r)

/-- A loop: the body a block of its own (`continue` leaves it), in the
    loop's block (`break` leaves both): the body's depth is the loop's
    (`ld`, `M.loopExit`). -/
def goLoop (c : Ctx) (g : GoR) (rest : List Item) (tail : Stmt) (cnd : List Item) (cw : W)
    (b : List Item) : M Stmt := do
  let l0 ← M.ld
  M.addDepth 2
  M.setLd (← M.depth)
  let ib ← g c true b .skip
  M.setLd l0
  M.subDepth 1
  let inner ← (if cw == kT || cw == kOne then pure (.block ib)
    else do
      let o ← M.lift (operandE c cw)
      pure (.ite o (.block ib) (.exit 0)))
  let lb ← g c true cnd inner
  M.subDepth 1
  let r ← g c false rest tail
  pure (seqS (.block (.loop lb)) r)

/-- (AGORA-1339) An arm's words: its patterns (an or-pattern's several),
    and nurlc's mark after them, 0 for none, 1 for ` =` (a literal in the
    payload decides the arm too), 2 for ` ?` (a guard does). -/
def armPats (a : List W) : List W × Nat :=
  match a.getLast? with
  | some l => if l == kQmark then (a.dropLast, 2) else if l == kEqmark then (a.dropLast, 1) else (a, 0)
  | none => ([], 0)

/-- (AGORA-1339) An enum's match arms as the translator takes them: each
    has a pattern; `_` alone, unmarked, and only in the last; every other
    pattern a variant's name. -/
def armsOK (names : List W) (arms : List (List W × List Item)) : Bool :=
  arms.allK (fun a => !(armPats a.1).1.isEmpty) &&
  arms.dropLast.allK (fun a => !(armPats a.1).1.containsK kUnder) &&
  arms.allK fun a =>
    let (ps, mk) := armPats a.1
    if ps.containsK kUnder then ps == [kUnder] && mk == 0 else ps.allK names.containsK

/-- The default arm's block: the last arm's, where it is `_`. -/
def dfltOf (arms : List (List W × List Item)) : Option (List Item) :=
  match arms.getLast? with
  | some (a, b) => if a == [kUnder] then some b else none
  | none => none

/-- A number's or an option's arms (AGORA-1339): one pattern each, no
    mark. -/
def simpleArms (arms : List (List W × List Item)) : Option (List (W × List Item)) :=
  arms.mapM fun (a, b) => match a with
    | [w] => if w == kQmark || w == kEqmark then none else some (w, b)
    | _ => none

/-- (AGORA-1339) A line before a guard's `if` that only reads: a `line`, a
    number computed (`eval scalar`), a variant's payload bound where it is
    a number (`let k payload …`). -/
def guardPure (c : Ctx) : Item → Bool
  | .st ws =>
    match ws with
    | w :: h :: h2 :: _ =>
      w == kLine || (w == kEval && h == kScalar) ||
        (w == kLet && h2 == kPayload && ((idOf h).mapK fun k => intTy (tyD c.rvars k kEmpty)).getD false)
    | w :: _ => w == kLine
    | [] => false
  | _ => false

/-- (AGORA-1339) A guarded arm's block, nurlc's `scope` around the lines
    computing the guard and its `if` last (no else-arm) on no field, the
    lines only reading (`guardPure`): where the guard holds, the arm is those lines
    and the `if`'s arm, a block of its own (the translator walks that `if`
    as a `scope`); where it does not, those lines changed nothing, and the
    arms after it decide, as the chain of `candsOf` takes them. -/
def guardBody (c : Ctx) (b : List Item) : Option (List Item) :=
  match b with
  | [.scope xs] =>
    match xs.reverseK with
    | .ite cw a [] :: prs =>
      -- (its condition a computed number or a binding, not a field, whose
      -- read, checked live, the arm would leave out: the translator's same)
      if prs.allK (guardPure c) && !hasSlash cw then some [.scope (prs.reverseK ++ [.scope a])] else none
    | _ => none
  | _ => none

/-- (AGORA-1339) Variant `nm`'s arms, in order: each arm a pattern of which
    names it, up to the first no mark decides more of (its arms after it
    run never); the blocks, and whether the list ends in such an arm (else
    where every arm of it fails, the default runs). A guarded arm's block
    is `guardBody`'s. -/
def candsOf (c : Ctx) (arms : List (List W × List Item)) (nm : W) : Option (List (List Item) × Bool) :=
  match arms with
  | [] => some ([], false)
  | (a, b) :: r =>
    let (ps, mk) := armPats a
    if !ps.containsK nm then candsOf c r nm
    else if mk == 0 then some ([b], true)
    else do
      let b' ← (if mk == 2 then guardBody c b else some b)
      let (bs, cl) ← candsOf c r nm
      pure (b' :: bs, cl)

/-- (AGORA-1339) The indices of variant `nm`'s arms, as `candsOf` takes them:
    in order, up to the first nothing more decides. -/
def candIdx (arms : List (List W × List Item)) (nm : W) (i : Nat := 0) : List Nat :=
  match arms with
  | [] => []
  | (a, _) :: r =>
    let (ps, mk) := armPats a
    if !ps.containsK nm then candIdx r nm (i + 1)
    else if mk == 0 then [i]
    else i :: candIdx r nm (i + 1)

/-- (AGORA-1339) The arms some variant may run (`candIdx`), each once, in
    arm order, with the first variant that runs it. -/
def reachArms (names : List W) (arms : List (List W × List Item)) : List (Nat × Nat) :=
  let per := names.mapK (candIdx arms)
  (List.range arms.length).filterMap fun x =>
    (per.zipIdx.findK? (fun e => e.1.containsK x)).mapK fun e => (x, e.2)

mutual
/-- (AGORA-1339) Does an item hold a match, at any depth? -/
def Item.hasMat : Item → Bool
  | .scope b => itemsHasMat b
  | .ite _ a b => itemsHasMat a || itemsHasMat b
  | .loop c _ b => itemsHasMat c || itemsHasMat b
  | .each _ _ b => itemsHasMat b
  | .mat _ _ => true
  | .st _ => false
  | .retnx _ => false
  | .dropAt _ _ => false
/-- Does a list of items hold a match? -/
def itemsHasMat : List Item → Bool
  | [] => false
  | i :: r => i.hasMat || itemsHasMat r
end

/-- (AGORA-1339) Does the default run in place, walked at each place its
    variants' arms may all fail: where that is one place, or where it holds
    no match of its own? A default holding one, walked at several places,
    would walk the defaults inside it as many times over, level by level;
    there it runs once, after the chain, which every variant whose arms
    may all fail leaves to it (the translator's `inpl`, `goDmatch`). -/
def dfltInPlace (cs : List (List (List Item) × Bool)) (dflt : Option (List Item)) : Bool :=
  (cs.filterK (!·.2)).length ≤ 1 || !itemsHasMat (dflt.getD [])

/-- (AGORA-1339) A variant's arms' terms as one: where more decides an
    arm, a choice between it and the arms after it (`.ite .any`), the last
    the arm nothing more decides, or, where every arm may fail, the
    default's. -/
def candChain (ts : List Stmt) : Stmt :=
  match ts.reverseK with
  | last :: init => init.foldlK (fun acc t => .ite .any t acc) last
  | [] => .skip

/-- (AGORA-1187) A data enum's match (`__dmatch`, frame 18): the tag
    tested down the chain of its sums, variant q's arms (`candsOf`, as one
    by `candChain`) where `isl` of v_q says it, v(q+1) = `getr v_q` lent
    past it, the last variant the chain's end; where a variant's arms may
    all fail, the default runs there, walked again at each such place (no
    flag set in the chain and read after it: the checker would see a path
    past the match where the flag says none runs), or, a default holding a
    match needed at several places, once after the chain (`dfltInPlace`):
    the chain in a block and the default after it, in a block around both,
    each arm that ends leaving both and, where a variant's arms may all
    fail, the chain leaving the inner one only (AGORA-1346); `_` is the
    last arm. -/
def goDmatch (c : Ctx) (g : GoR) (rest : List Item) (tail : Stmt) (arms : List (List W × List Item))
    (y : Nat) (vs : List (W × List W)) : M Stmt := do
  let nv := vs.length
  let names := vs.mapK (·.1)
  if !armsOK names arms then M.fail
  -- (AGORA-1339) an or-pattern's body is walked for each variant it names,
  -- under that variant's test: one holding a match would walk the arms
  -- inside it as many times over, level by level (the translator's rule)
  if arms.anyK (fun a => (armPats a.1).1.length > 1 && itemsHasMat a.2) then M.fail
  let cs ← M.lift (names.mapM (candsOf c arms))
  let dflt := dfltOf arms
  let missing := cs.anyK (!·.2)
  if missing && dflt.isNone then M.fail
  -- (the variable is the place a variable is needed: its type a sum)
  let inPlace := dfltInPlace cs dflt
  let shared := missing && !inPlace
  let mv := c.var y
  let chain ← (List.range (nv - 2)).mapM fun _ => M.fresh
  let vq : List Nat := mv :: chain
  let c' := { c with mch := (y, vq, none) :: c.mch }
  -- (AGORA-1346) a shared default: the chain in a block, the default after
  -- it in one around both; an arm that ends leaves both (its tail `exit 1`:
  -- one ending in `ret` has none, so no exit follows an exit, which the
  -- checker would read as a path past the match), and where a variant's
  -- arms may all fail, the inner one only (`exit 0`), to the default
  if shared then M.addDepth 2
  let lv ← cs.zipIdx.mapM fun ((l, cl), q) => do
    let ts ← l.mapM fun b => g { c with mch := (y, vq, some q) :: c.mch } true b
      (if shared then .exit 1 else .skip)
    let ts ← (if cl then pure ts else if inPlace then do
      let d ← g c' true (dflt.getD []) .skip
      pure (ts ++ [d])
      else pure (ts ++ [.exit 0]))
    pure (candChain ts)
  let leaf : Nat → Stmt := fun q => lv.getD q .skip
  let vat : Nat → Nat := fun q => vq.getD q 0
  let tm0 : Stmt := .ite (.isl (vat (nv - 2))) (leaf (nv - 2)) (leaf (nv - 1))
  let tm := (List.range (nv - 2)).foldrK (fun q acc =>
    .ite (.isl (vat q)) (leaf q) (.letv (vat (q + 1)) (.getr (vat q)) acc)) tm0
  if shared then M.subDepth 1
  let dt ← (if shared then g c' true (dflt.getD []) .skip else pure .skip)
  if shared then M.subDepth 1
  let tm : Stmt := if shared then .block (.seq (.block tm) dt) else tm
  let r ← g c false rest tail
  pure (seqS tm r)

/-- (step 7) An option's match: `isl` is 1 for its first variant, `None`
    (`F`), whose arm is translated first; the arms are `T` and `F`, in
    either order. (AGORA-1187) A second arm `_` is the arm of the variant
    the first does not name, which binds no payload. -/
def goOmatch (c : Ctx) (g : GoR) (rest : List Item) (tail : Stmt) (cw : W)
    (arms : List (W × List Item)) : M Stmt := do
  let (bt, bf) ← M.lift (match arms with
    | [(a1, b1), (a2, b2)] =>
      if a1 == kT && (a2 == kF || a2 == kUnder) then some (b1, b2)
      else if a1 == kF && (a2 == kT || a2 == kUnder) then some (b2, b1) else none
    | _ => none)
  let mv ← M.lift ((vref cw).mapK c.var)
  let sf ← g c true bf .skip
  let st ← g c true bt .skip
  let r ← g c false rest tail
  pure (seqS (.ite (.isl mv) sf st) r)

/-- (AGORA-1187) The arms of a match on a number (`__int_arms`): two or
    more, distinct, `_` the last, every other an integer literal (digits, a
    `-` before them); or (AGORA-1573) a bool's, `T` and `F`, either of them
    last in place of `_`. -/
def intArmsB (arms : List W) : Bool :=
  let lit : List Nat → Bool := fun cs =>
    let ds := match cs with
      | 45 :: r => r
      | _ => cs
    !ds.isEmpty && ds.allK fun b => 48 ≤ b && b ≤ 57
  arms.length ≥ 2 && nodupB arms &&
    ((arms.dropLast.allK fun a => a == kT || a == kF) && (arms.getLast?.any fun a => a == kUnder || a == kT || a == kF) ||
      arms.getLast? == some kUnder && arms.dropLast.allK fun a => lit (wordOf a))

example : intArmsB ([enc "0", enc "-7", enc "12", kUnder]) = true ∧ intArmsB ([enc "0", kUnder, enc "1"]) = false ∧
    intArmsB ([enc "0", enc "0", kUnder]) = false ∧ intArmsB ([enc "-", kUnder]) = false ∧
    intArmsB [kF, kT] = true ∧ intArmsB [kT, kUnder] = true ∧ intArmsB [kUnder, kT] = false ∧
    intArmsB [kT, kT] = false ∧ intArmsB [enc "0", kT] = false := by decide +kernel

/-- (AGORA-1187) A match on a number, a variable's or one computed (`c`),
    against integer literals, then `_`
    (`intArmsB`): the model does not track the number, so the arms nest in
    a chain of choices (`.ite .any`), each literal's in order, the default
    the last; the translator's chain of a plain enum's match, its variables
    `v1 … v(n-2)` made and left unread. -/
def goImatch (c : Ctx) (g : GoR) (rest : List Item) (tail : Stmt) (arms : List (W × List Item)) : M Stmt := do
  let _ ← (List.range (arms.length - 2)).mapM fun _ => M.fresh
  let got ← arms.mapM fun a => g c true a.2 .skip
  let tm : Stmt := match got.reverseK with
    | last :: init => init.foldlK (fun acc t => .ite .any t acc) last
    | [] => .skip
  let r ← g c false rest tail
  pure (seqS tm r)

/-- (AGORA-1305) A match on an enum whose variants carry nothing (the
    translator's plain enum, `__plain_enum`, frame 18 with a negative `mv`):
    the model does not track the tag, so the arms some variant may run
    (`reachArms`), each once in arm order, and the default where a
    variant's arms may all fail, nest in a chain of choices (`.ite .any`),
    the chain's variables made and left unread. -/
def goPmatch (c : Ctx) (g : GoR) (rest : List Item) (tail : Stmt) (arms : List (List W × List Item))
    (y : Nat) (names : List W) : M Stmt := do
  let nv := names.length
  if !armsOK names arms then M.fail
  let cs ← M.lift (names.mapM (candsOf c arms))
  let dflt := dfltOf arms
  let missing := cs.anyK (!·.2)
  if missing && dflt.isNone then M.fail
  let mv := c.var y
  let chain ← (List.range (nv - 2)).mapM fun _ => M.fresh
  let vq : List Nat := mv :: chain
  let c' := { c with mch := (y, vq, none) :: c.mch }
  -- (AGORA-1339) the model does not track the tag, so the match is a choice
  -- among the arms some variant may run, each walked once (an or-pattern's
  -- body, a guarded arm's), and the default, once, where a variant's arms
  -- may all fail: the paths of the per-variant chains, with no arm walked
  -- twice
  let ts ← (reachArms names arms).mapM fun (x, q) => do
    let (a, b) ← M.lift (arms[x]?)
    let b' ← M.lift (if (armPats a).2 == 2 then guardBody c b else some b)
    g { c with mch := (y, vq, some q) :: c.mch } true b' .skip
  let ts ← (if missing then do
    let d ← g c' true (dflt.getD []) .skip
    pure (ts ++ [d]) else pure ts)
  let tm := candChain ts
  let r ← g c false rest tail
  pure (seqS tm r)

/-- `match cw arms`: a data enum's (`goDmatch`), (AGORA-1305) a plain
    enum's (`goPmatch`), a number's (`goImatch`), else an option's. -/
def goMat0 (c : Ctx) (g : GoR) (rest : List Item) (tail : Stmt) (cw : W)
    (arms : List (List W × List Item)) : M Stmt :=
  match (vref cw).bind (fun y => (enumVars c.cl.tyls (tyD c.rvars y kEmpty)).mapK (y, ·)) with
  | some (y, vs) => goDmatch c g rest tail arms y vs
  | none =>
  match (vref cw).bind (fun y => (plainVars c.cl.tyls (tyD c.rvars y kEmpty)).mapK (y, ·)) with
  | some (y, ns) => goPmatch c g rest tail arms y ns
  | none => do
    -- (AGORA-1339: a number's or an option's arms are one pattern each,
    -- nothing more deciding them)
    let arms ← M.lift (simpleArms arms)
    match vref cw with
    | some y =>
      if intTy (tyD c.rvars y kEmpty) && intArmsB (arms.mapK (·.1)) then goImatch c g rest tail arms
        else goOmatch c g rest tail cw arms
    | none =>
      if cw == kC && intArmsB (arms.mapK (·.1)) then goImatch c g rest tail arms
        else goOmatch c g rest tail cw arms

/-- `match cw arms`: one whose one arm is `_` that arm's block (AGORA-1187),
    else `goMat0`. -/
def goMat (c : Ctx) (g : GoR) (rest : List Item) (tail : Stmt) (cw : W)
    (arms : List (List W × List Item)) : M Stmt :=
  -- (AGORA-1187) a match whose one arm is `_`: that arm's block, whatever
  -- the value, which no test reads (the translator's same rule), as a
  -- `scope` item is made
  match arms with
  | [(a, b)] =>
    if a == [kUnder] then do
      let x ← g c true b .skip
      let y ← g c false rest tail
      pure (seqS x y)
    else goMat0 c g rest tail cw arms
  | _ => goMat0 c g rest tail cw arms

/-- Numbers and views of numbers, a view among them. -/
def numsViewB : Ty → Bool
  | .slice .int => true
  | .prod a b => numsViewsB a && numsViewsB b && (numsViewB a || numsViewB b)
  | _ => false

/-- (AGORA-2136, the translator's `__num_writes`) Is there a library function
    in the program that its summary says changes something in place through a
    view of numbers (`slice_put`)? Its stub does not say so (`libNoThruB`), so
    a number read out of a buffer by a loop is any number. -/
def numWritesB (cl : CloTab) (tops : List (List W)) (prog : List CoreFn) : Bool :=
  prog.anyK fun f => startsB f.file stdlibB &&
    let sm := sumOf tops f.name
    let at_ := fun key => match sm.val key with
      | none => false
      | some cs => (wordsOf cs []).anyK fun w => match digitsN w 0 with
        | some j => decide (j < f.np) &&
            let t := tyD f.rvars j kEmpty
            t != kI8p && ((tyOf cl t).mapK numsViewB).getD false
        | none => false
    at_ kMutates || at_ kDrops

/-- (AGORA-2259) May `foreach` lend the elements of `xv`, a Vec of a type that is
    no number? Not one that holds a view. And not where the translator may hand
    each element over to the body and take it back after it (`__we_ok`,
    `withElem`): a String or a Vec, of a Vec that is the function's own
    (stricter: the translator does so only where the body changes it). The
    element of an outer loop is lent, and so are its own; and so are those of a
    Vec named in the field that owns it. -/
def eachLentB (c : Ctx) (xv : Nat) : Bool :=
  match c.ty xv with
  | some (.vec el) => !el.holdsView &&
      (match lastVar c.rvars xv with
       | some (_, k, fl, irty) =>
         startsW irty vecTyB &&
           (!(startsW (elemW c.cl.tyls ((wordOf irty).drop 6)) vecTyB || elemW c.cl.tyls ((wordOf irty).drop 6) == kString) ||
             (k == 0 && (!bitB (flagsOf c xv fl) 2 || bitB fl 1)) || loopElemOf c 1 xv ||
             -- (AGORA-2252) a name for a field (`let xv use y/f`), a borrow
             c.body.anyK fun l => l.length == 4 && l.headD 0 == kLet && l.getD 2 0 == kUse &&
               idOf (l.getD 1 0) == some xv && hasSlash (l.getD 3 0))
       | none => false)
  | _ => false

/-- `foreach x v` over a Vec: the loop holds a view of the Vec
    for its whole run and lends each element through it (`.sat`); the
    index is stepped before the body, so `continue` keeps it; the blocks as
    a loop's. -/
def goEach (c : Ctx) (g : GoR) (rest : List Item) (tail : Stmt) (xw vw : W) (b : List Item) : M Stmt := do
  let xv ← M.lift (vref vw)
  -- (AGORA-1187: or a slice literal's buffer, `sliceLits`)
  -- (AGORA-1573: or a slice parameter, the view it is)
  let num := c.slo.containsK xv || c.slp.containsK xv || let cs := wordOf (tyD c.rvars xv kEmpty)
       prefixN vecTyB cs && intTyB (cs.drop 6)
  if !(num || eachLentB c xv) then M.fail
  let v := c.var xv
  let x ← M.lift ((idOf xw).mapK c.var)
  let i ← M.fresh
  let wv ← M.fresh
  let l0 ← M.ld
  M.addDepth 2
  M.setLd (← M.depth)
  let inner ← g c true b .skip
  M.setLd l0
  M.subDepth 2
  let step : Stmt := .assign i (.expr (.add (.var i) (.lit 1)))
  -- (a number by its type in the term: an enum of bare variants is one)
  let step : Stmt := if (num || c.ty xv == some (.vec .int)) && c.cl.nwr then .seq (.assign x (.expr .any)) step else step
  let each : Stmt := .letv x (.sat wv (.var i)) (.seq step inner)
  let lp : Stmt := .loop (.ite (.lt (.var i) (.slen wv)) (.block each) (.exit 0))
  let r ← g c false rest tail
  pure (seqS (.block (.letv i (.expr (.lit 0)) (.letv wv (if c.slp.containsK xv then .var v else .view v) lp))) r)

/-- One item, then the rest (`go`'s step for a list that does not end in
    a `ret` of its own). -/
def goItem (c : Ctx) (g : GoR) (rest : List Item) (tail : Stmt) : Item → M Stmt
  | .st ws => goSt c g rest tail ws
  | .dropAt ws after =>
    match ws with
    | w :: h :: _ => if w == kDrop then goDrop c g rest tail h after else M.fail
    | _ => M.fail
  | .retnx ws =>
    match ws with
    | _ :: h :: _ => goRetnx c g rest tail h
    | _ => M.fail
  | .scope b => do
    let x ← g c true b .skip
    let y ← g c false rest tail
    pure (seqS x y)
  | .ite cw a b => goIte c g rest tail cw a b
  | .loop cnd cw b => goLoop c g rest tail cnd cw b
  | .mat cw arms => goMat c g rest tail cw arms
  | .each xw vw b => goEach c g rest tail xw vw b

/-- The statements `items` as one A2 statement ending in `tail`
    (`__stmts`): each binding scoped over what follows it, and the
    temporaries of the untracked numbers a statement consumes bound around
    that statement. `fr`: a list of its own (a block's, a function's), whose
    end may be a `ret` (`retSplit`); a list `go` goes on with (the rest
    after a statement, or the split list, which ends in `retnx`) has none,
    since the last statement but `line`s and `drop`s of a list that is no
    `ret` is the same one, or none, in every suffix of it: so `retSplit`
    runs once a list, not once a statement (which made it quadratic in the
    list's length). Each kind of statement is `goItem`'s. -/
def go (c : Ctx) : Nat → Bool → List Item → Stmt → M Stmt
  | 0, _, _, _ => M.fail
  | f + 1, fr, items, tail => do
    let n0 ← M.saveLits
    let st ← (match items with
      | [] => pure tail
      | it :: rest =>
        match (if fr then retSplit items else none) with
        | some body => do
          -- a list ending in `ret`: the exit after every binding before it
          let inner ← go c f false body .skip
          let d ← M.depth
          pure (seqS inner (.exit d))
        | none => goItem c (fun c' => go c' f) rest tail it)
    M.wrapLits n0 st

/-- (AGORA-1351, the translator's `__cursor`) Is local `k` bound by `:` to a
    cursor over `y`, a borrow of it (`rhsUse`'s `.borrow`)? -/
def cursorB (vs : VTab) (views : List Nat) (k y : Nat) : Bool :=
  match lastVar vs y, lastVar vs k with
  | some (_, ky, fy, ty), some (_, kd, fd, _) =>
    kd == 1 && !intTy ty &&
      ((bitB fd 0 && (ky == 0 || ky == 1) && !views.containsK y) || (ky == 0 && bitB fy 1 && !bitB fy 2))
  | _, _ => false

/-- (AGORA-1644, the translator's `__cursor_of`) Does the body bind a cursor
    over its variable `y`, whole? -/
def cursorOfB (vs : VTab) (views : List Nat) (body : List (List W)) (y : Nat) : Bool :=
  body.anyK fun l => match l with
    | [kLet, kw, kUse, yw] => yw == varW y && (match idOf kw with
        | some k => cursorB vs views k y
        | none => false)
      -- (AGORA-2252: or a name for a field of it)
      || hasSlash yw && rootOf yw == some y && (match (idOf kw).bind (lastVar vs) with
        | some (_, kd, fd, ty) => kd == 1 && !bitB fd 12 && !intTy ty
        | none => false)
    | _ => false

/-- (AGORA-1644, the translator's `__kept_view`) Is `fn`'s parameter `j` a
    slice that the walk saw it keep, in a struct of its own say, and nothing
    says it takes over? -/
def keptViewB (sm : Summary) (fn : CoreFn) (j : Nat) : Bool :=
  prefixN sliceTyB (wordOf (tyD fn.rvars j kEmpty)) && sumHasWord sm kKeeps j && !sumHasWord sm kSink j &&
    !bitB (baseFlags fn.rvars j) 2

/-- (AGORA-2282) The paths of the fields of its parameter `j` that the function
    `f` changes and no more, where the table says so (`CloTab.cfs`). -/
def cfsOf (t : List (W × Nat × List (List Bool))) (f : W) (j : Nat) : Option (List (List Bool)) :=
  t.findSome? fun e => if e.1 == f && e.2.1 == j then some e.2.2 else none

/-- Parameter `j`'s mode (`__mode`, `__vflags`): `sink` if the flags say so
    or the walk inferred it taken over (and it is not `inout`), unless
    (AGORA-1293) it is a number, which owns nothing and is read; `inout`, a
    buffer the function changes through as its summary says (AGORA-994),
    else read only. -/
def modeOf (cl : CloTab) (sm : Summary) (fn : CoreFn) (views : List Nat) (j : Nat) : PMode :=
  let base := match lastVar fn.rvars j with
    | some (_, _, fl, _) => fl
    | none => 0
  -- (AGORA-1319) a closure of class `lent` the result keeps: taken over
  if lentParamB cl sm fn j then .sink
  else if bitB base 2 || (sinkP sm j && !bitB base 1) then
    (match vlOf cl fn.rvars views [] j with
      | some .int => .inp
      -- (AGORA-1644: nor does a struct of numbers alone own anything)
      | some (.prod x y) => if numsProdB (.prod x y) then .inp else .sink
      -- (AGORA-1644) a slice kept (`keptViewB`): a view, which nothing moves
      | some (.slice _) => if keptViewB sm fn j then .inp else .sink
      | _ => .sink)
  -- (AGORA-1674) a value of numbers alone taken `inout` owns nothing A2 has a
  -- place for: it is read, the body changes a copy of its own (`Ctx.nio`),
  -- and the caller's is any number after the call (`numsAfterS`)
  else if bitB base 1 then
    (match vlOf cl fn.rvars views [] j with
      | some t => if numsOnlyB t then .inp
        -- (AGORA-1676) a struct in which only numbers change, none of them
        -- tracked: nothing A2 sees changes, so it is read. The checker proves
        -- that of a body; what the summary leaves out, a value given whole
        -- and the parameter handed on to what changes it so, is read off the
        -- lines (`keepsInout`, AGORA-1644), an assumed function's too
        else if cl.nst && numsChangedB sm j && !cl.kio.anyK (fun e => e.1 == fn.name && e.2 == j) then .inp
        else match cfsOf cl.cfs fn.name j with
          -- (AGORA-2282: the fields it changes, and no more)
          | some ps => .inout (.dropFld ps)
          | none => .inout .replace
      | none => .inout .replace)
  -- (AGORA-1187) raw text is a view no code of the program changes
  -- through: a change the summary names there is read only (`__mode`)
  else if tyD fn.rvars j kEmpty == kI8p then .inp
  -- (AGORA-2151) numbers written over numbers: nothing A2 sees changes
  else if cl.nsp.anyK (fun e => e.1 == fn.name && e.2 == j) then .inp
  else match vlOf cl fn.rvars views [] j with
    | some (.vec _) | some (.prod _ _) | some (.sum _ _) =>
      -- (AGORA-1434) a struct or an enum changed in place is the caller's
      -- owner, as a `Vec` is: A2 freezes an `.inp` parameter (`__mode`)
      match changeOf sm j with
      | some e => match cfsOf cl.cfs fn.name j with
        -- (AGORA-2282: the fields it changes, by whatever name, and no more)
        | some ps => .inout (.dropFld ps)
        -- (AGORA-1644) `ireallocs` alone, by a body that changes the parameter
        -- through another name of it: the buffer that moves is its own
        -- (AGORA-2103) …or that hands it on to one whose own may move
        | none => if e == .dropIn &&
            (cursorOfB fn.rvars views fn.body j || cl.rz.anyK (fun e => e.1 == fn.name && e.2 == j)) then .inout .drop
          else .inout e
      | none => .inp
    | _ => .inp

/-- The largest variable id, plus 2; 0 for none. -/
def topNext (vs : List (Nat × Nat × Nat × W)) : Nat :=
  vs.foldlK (fun acc v => max acc (v.1 + 2)) 0

/-- A statement's operand count where its right-hand side counts its
    operands (`__wellformed`): a `let`/`assign` right-hand side (word 2) or
    an `eval`'s (word 1) that is a `call`/`closure` (count at +2), a
    `callind`/`scalar` (+1) or an `agg` (+2) has a count that is a number
    and exactly that many operand words after it (an `agg` at least that
    many: its type follows). Checked for every statement of the body, the
    ones the translation skips (a store to a `void`, code after a `ret`)
    included, as the translator does before it translates. -/
def opsOk (l : List W) : Bool :=
  let off : Option Nat := match l with
    | kLet :: _ => some 2
    | kAssign :: _ => some 2
    | kEval :: _ => some 1
    | _ => none
  match off with
  | none => true
  | some off =>
    match nth? l off with
    | none => true
    | some h =>
      let cp : Option Nat :=
        if h == kCall || h == kClosure || h == kAgg then some (off + 2)
        else if h == kCallind || h == kScalar then some (off + 1)
        else none
      match cp with
      | none => true
      | some cp =>
        match nth? l cp with
        | none => false
        | some w => match natOf w with
          | none => false
          | some n =>
            let nops := l.length - (cp + 1)
            if h == kAgg then decide (n ≤ nops) else n == nops

/-- (AGORA-1758, the translator's `__cs_plain_res`) Does no answer alias, or
    come per call, or as a closure or marked owned or as a view of nothing? -/
def plainResB (sm : Summary) : Bool :=
  (sm.val kRetAlias).isNone && (sm.val kRetOwned).isNone && (sm.val kRetclo).isNone &&
    sm.val kRetdyn != some [49] && sm.val kRetUnowned != some [49]

/-- (AGORA-1187, the translator's `__svr_ks`) The parameters a struct handed
    back holds views of: a function handing back other than raw text, no
    closure's code, whose `rviews` names parameters, each one below `np`, of
    raw text, that it keeps only there (`svrKeepB`), or (AGORA-1758), where
    it hands back a named struct, of any type but a number. None
    otherwise. Its result is owned, and holds a view of each. -/
def svrKs (sm : Summary) (fn : CoreFn) : List Nat :=
  if fn.ret == kI8p || startsB fn.name closureB then [] else
  let ks := rvNamed sm
  if ks.isEmpty then [] else
  -- (AGORA-1758: a struct or an enum of its own name)
  let rt := wordOf fn.ret
  let wide := rt.head? == some 37 && !(prefixN sliceTyB rt || prefixN vecTyB rt || fn.ret == kString) && plainResB sm
  if ks.allK (fun k => decide (k < fn.np) &&
      (if tyD fn.rvars k kEmpty == kI8p then svrKeepB sm k
       else wide && !intTy (tyD fn.rvars k kEmpty) && (svrKeepB sm k ||
         !(sumHasWord sm kKeeps k || sumHasWord sm kSink k || sumHasWord sm kEscapes k)))) then ks
  else []

/-- (AGORA-1758, the translator's `__lent_slice_fn`) Does the function hand
    back a slice of numbers whose `rviews` names parameters only, each one
    `lkind` or `retptr` names too: a lent slice (`lentSig`), a borrow of
    each? -/
def lentSliceB (sm : Summary) (fn : CoreFn) : Bool :=
  let rt := wordOf fn.ret
  let ks := rvNamed sm
  let lk := (sm.val kLkind).getD []
  prefixN sliceTyB rt && intTyB (rt.drop 8) && !startsB fn.name closureB && plainResB sm && !ks.isEmpty &&
    ks.allK fun k => decide (k < fn.np) && (numIn (sm.val kRetptr) k ||
      match lk[k]? with
      | some ch => 49 ≤ ch && ch ≤ 57
      | none => false)

/-- (AGORA-1187) Is `f` a function of the program handing back a struct
    holding views of raw-text parameters (`svrKs`)? Its result views the
    arguments it is handed (`viewEdges`), as the translator's `__views_of`
    takes a borrowed callee's, but is no view itself (`letCallOk`). -/
def svrCalleeB (tops : List (List W)) (prog : List CoreFn) (f : W) : Bool :=
  match prog.findK? (·.name == f) with
  | some cf => !(svrKs (sumOf tops f) cf).isEmpty
  | none => false


/-- Does every variable a closure's code names (a word `v<k>`, a `let`'s or
    a `foreach`'s id) have a `v` line? Where one does not, the translator
    stops when it numbers it (`__var`); `elabIR` refuses the code whether
    or not the translation reaches the word (stricter). -/
def namesDeclared (ids : List Nat) (body : List (List W)) : Bool :=
  body.allK fun l =>
    l.allK (fun w => match varOf w with
      | some k => ids.containsK k
      | none => true) &&
    match l with
    | kLet :: x :: _ | kForeach :: x :: _ => match idOf x with
      | some k => ids.containsK k
      | none => true
    | _ => true

/-- The captures of closure code `q` by name (`__fn_init`): a buffer it
    does not own, unless every literal moves it in (`j`: its place among the
    captures). -/
def namedOf (tops : List (List W)) (cl : CloTab) (prog : List CoreFn) (q : CoreFn) : Nat → List Nat → Option (List Nat)
  | _, [] => some []
  | j, k :: ks => do
    let nm ← namedCapOf cl q k
    let r ← namedOf tops cl prog q (j + 1) ks
    pure (if nm && !isMovedQ tops prog q.name j then k :: r else r)

/-- A capture read out of the environment (`__take`): a number is copied,
    a buffer lent. -/
def takeR (c : Ctx) (k src : Nat) : Rhs :=
  match capTy (c.ty k) with
  | some .int => .expr (.var src)
  | _ => .var src

/-- The bindings that read a closure's captures by value out of its
    environment `cur` (`__read_caps`): one is the environment; more are its
    pairs' fields, each pair's second a fresh variable. -/
def capBinds (c : Ctx) : Nat → List Nat → M (List (Nat × Rhs))
  | _, [] => pure []
  | cur, [k] => pure [(c.var k, takeR c k cur)]
  | cur, k :: ks => do
    let x ← M.fresh
    let r ← capBinds c x ks
    pure ((c.var k, .fst cur) :: (x, .snd cur) :: r)

/-- (AGORA-1840) The parts a run-once closure's environment is taken apart
    into (`__read_caps_once`): for all captures but the last, the part and the
    rest after it. -/
def envParts : Nat → M (List (Nat × Nat))
  | 0 => pure []
  | n + 1 => do
    let a ← M.fresh
    let b ← M.fresh
    let r ← envParts n
    pure ((a, b) :: r)

/-- The captures that stay in a run-once closure's environment, read out of
    it (`cur`), to the last one of them (`left` more to come). -/
def stayBinds (c : Ctx) (q : CoreFn) : Nat → List Nat → M (List (Nat × Rhs))
  | _, [] => pure []
  | cur, k :: ks => do
    if capTakenB q k && ks.allK (capTakenB q) then pure []
    else match ks with
      | [] => pure [(c.var k, takeR c k cur)]
      | _ =>
        let here := if capTakenB q k then [] else [(c.var k, Rhs.fst cur)]
        if ks.allK (capTakenB q) then pure here
        else do
          let x ← M.fresh
          let r ← stayBinds c q x ks
          pure (here ++ (x, Rhs.snd cur) :: r)

/-- The environment's rest put together again out of its parts, the last pair
    first: the bindings, and the rest's variable. -/
def restPairs : List Nat → Nat → M (List (Nat × Rhs) × Nat)
  | [], acc => pure ([], acc)
  | a :: as, acc => do
    let q ← M.fresh
    let (bs, r) ← restPairs as q
    pure ((q, .pair a acc) :: bs, r)

/-- A run-once closure's body with its captures read, more than one
    (`__read_caps_once`): the environment taken apart (`unpair`), each capture
    the code takes over out of its option (`take`), and the environment put
    together again; then the others read out of it. A capture taken over is
    declared before that (`.undef`), so the parts' scopes end before the body,
    which may leave through an exit. -/
def capBindsOnce (c : Ctx) (q : CoreFn) (ks : List Nat) (inner : Stmt) : M Stmt := do
  let ps ← envParts (ks.length - 1)
  match ps, ps.reverseK with
  | (p0, r0) :: more, (_, lastv) :: _ =>
    let parts := ps.mapK (·.1) ++ [lastv]
    let binds ← stayBinds c q 0 ks
    let (back, acc) ← restPairs (more.mapK (·.1)).reverseK lastv
    let put := wrapPre back (.assign 0 (.pair p0 acc))
    let tk := (ks.zip parts).filterK fun e => capTakenB q e.1
    let takes := tk.foldrK (fun e s => .seq (.assign (c.var e.1) (.take e.2)) s) put
    let splits := (0, p0, r0) :: ((ps.mapK (·.2)).zip more).mapK fun e => (e.1, e.2.1, e.2.2)
    let apart := splits.foldrK (fun e s => Stmt.unpair e.1 e.2.1 e.2.2 s) takes
    let decl ← M.lift (tk.mapM fun e => (capTyS (c.cl.sp q) (c.ty e.1)).map fun t => (c.var e.1, Rhs.undef t))
    pure (wrapPre decl (.seq apart (wrapPre binds inner)))
  | _, _ => M.fail

/-- ` addrspace(0)*`: a closure's parameter passed by its address. -/
def addrSufB : List Nat := [32, 97, 100, 100, 114, 115, 112, 97, 99, 101, 40, 48, 41, 42]

/-- (AGORA-2169, the translator's `__code_ty`) The closure type of a closure's
    code, as nurlc writes the type its literal is bound at: its result, and its
    parameters after the environment, one taken `inout` by its address. -/
def codeTyW (f : CoreFn) : W :=
  encB ([123, 32] ++ wordOf f.ret ++ [32, 40, 105, 56, 42] ++
    (f.vars.filterK (·.2.1 == 0)).foldrK (fun v acc =>
      44 :: 32 :: wordOf v.2.2.2 ++ (if bitB v.2.2.1 1 then addrSufB else []) ++ acc) [41, 42, 44, 32, 105, 56, 42, 32, 125])

example : addrSufB = bytesOf " addrspace(0)*" := by decide +kernel
example : [123, 32] = bytesOf "{ " ∧ [32, 40, 105, 56, 42] = bytesOf " (i8*" ∧ [41, 42, 44, 32, 105, 56, 42, 32, 125] = bytesOf ")*, i8* }" := by decide +kernel

/-- The codes whose literals the program has (`litTys`), by their names. -/
def litTysOf (names : List W) (prog : List CoreFn) : List (W × W) :=
  prog.foldlK (fun acc f => f.body.foldlK (fun acc l =>
    match l with
    | kLet :: x :: kClosure :: c :: _ =>
      if !names.containsK c || acc.anyK (·.1 == c) then acc
      else match digitsN (wordOf x) 0 with
        | some id => acc ++ [(c, tyD f.rvars id kEmpty)]
        | none => acc
    | _ => acc) acc) []

/-- (AGORA-1054) Each closure code's type, its first literal's binding's
    (`let X closure CODE`, in the program's order), for a code of the
    program (`__clo_unions`). (AGORA-2169) A code whose literal is in a function
    that has no term, and so not in the program: its own signature's. -/
def litTys (prog : List CoreFn) : List (W × W) :=
  let names := prog.mapK (·.name)
  let l := litTysOf names prog
  l ++ (prog.filterK fun f => startsB f.name closureB && !l.anyK (·.1 == f.name)).mapK fun f => (f.name, codeTyW f)

/-- (AGORA-1319) Is word `t` a closure type (`__is_clo`)? -/
def isCloTyW (t : W) : Bool := (cloSigB (wordOf t)).isSome

/-- (AGORA-1319) The captures of a closure literal's line (`let v closure
    CODE n caps…`), as words. -/
def cloLitCaps : List W → Option (W × List W)
  | kLet :: v :: kClosure :: _ :: _ :: caps => some (v, caps)
  | _ => none

/-- (AGORA-1319, the translator's `__lent_scan`, its candidates) The closure
    types a function's result keeps (`retclo`) that it was handed, and those
    a closure literal captures, in the order the translator meets them. -/
def lentCandsOf (tops : List (List W)) (prog : List CoreFn) : List W :=
  prog.foldlK (fun acc f =>
    let sm := sumOf tops f.name
    let a1 := (List.range f.np).foldlK (fun a j =>
      let t := tyD f.rvars j kEmpty
      if isCloTyW t && sumHasWord sm kRetclo j && !a.containsK t then a ++ [t] else a) acc
    f.body.foldlK (fun a l => match cloLitCaps l with
      | some (_, caps) => caps.foldlK (fun a w => match vref w with
          | some c => match lastVar f.rvars c with
            | some (_, _, _, ct) => if isCloTyW ct && !a.containsK ct then a ++ [ct] else a
            | none => a
          | none => a) a
      | none => a) a1) []

/-- (AGORA-1319) One pass of `__lent_scan`'s fixed point: the kept types
    every literal of which captures only numbers or kept closures. -/
def lentPass (prog : List CoreFn) (lt : List W) : List W :=
  lt.filterK fun ty => prog.allK fun f => f.body.allK fun l => match cloLitCaps l with
    | some (vw, caps) => match idOf vw with
      | some v => match lastVar f.rvars v with
        | some (_, _, _, t) => t != ty || caps.allK fun w => match vref w with
          | some c => match lastVar f.rvars c with
            | some (_, _, _, ct) => intTy ct || lt.containsK ct
            | none => false
          | none => false
        | none => true
      | none => true
    | none => true

def lentFix (prog : List CoreFn) : Nat → List W → List W
  | 0, lt => lt
  | n + 1, lt => let lt' := lentPass prog lt; if lt'.length == lt.length then lt else lentFix prog n lt'

/-- (AGORA-1319, the translator's `__lent_scan`) The closure types of class
    `lent`: copied (a capture, or a parameter the result keeps), every
    literal of each capturing only numbers or closures of these types. -/
def lentTysOf (tops : List (List W)) (prog : List CoreFn) : List W :=
  let c := lentCandsOf tops prog
  lentFix prog (c.length + 1) c

/-- (AGORA-1319, the translator's `__code_call_pairs`) The hold pairs
    closure code `q` takes from the program functions it calls (`let x call
    f n a…`, `eval call f n a…`): a callee's pair `h>k` whose arguments `h`
    and `k` are `q`'s own parameters, at positions `h'`, `k'` among them
    (distinct; `paramIds`: a closure code's captures are numbered first),
    as `h' * 65536 + k'`, in order, each once. -/
def codeCallPairs (tops : List (List W)) (prog : List CoreFn) (q : CoreFn) : List Nat :=
  q.body.foldlK (fun acc l =>
    let cp : Option (W × W × List W) := match l with
      | kLet :: _ :: kCall :: f :: n :: args => some (f, n, args)
      | kEval :: kCall :: f :: n :: args => some (f, n, args)
      | _ => none
    match cp with
    | some (f, n, args) => match prog.findK? (·.name == f) with
      | some cf =>
        let na := (natOf n).getD 0
        (holdPairsOf (sumOf tops f) cf.np).foldlK (fun acc key =>
          let h := key / 65536
          let k := key % 65536
          if h < na && k < na then
            match args[h]?, args[k]? with
            | some ah, some ak => match vref ah, vref ak with
              | some ph, some pk =>
                -- (pairs name parameters by position: a closure code's
                -- captures are numbered before its parameters, `paramIds`;
                -- review of #3020)
                match (paramIds q).findIdx? (· == ph), (paramIds q).findIdx? (· == pk) with
                | some xh, some xk =>
                  let kk := xh * 65536 + xk
                  if xh != xk && !acc.containsK kk then acc ++ [kk] else acc
                | _, _ => acc
              | _, _ => acc
            | _, _ => acc
          else acc) acc
      | none => acc
    | none => acc) []

/-- Per closure type, the union over its codes (`litTys`) of their
    summaries' changes per parameter and of their `vholds` pairs. -/
def cuTab (tops : List (List W)) (prog : List CoreFn) (cc : List (W × W)) : List (W × List Nat × List Nat) :=
  cc.foldlK (fun acc e =>
    match prog.findK? (·.name == e.1) with
    | none => acc
    | some q =>
      let sm := sumOf tops q.name
      -- (AGORA-2252: what moves through a cursor over a parameter, or a name
      -- for a field of it, is the parameter's own, as `modeOf` says)
      let bits := (paramIds q).zipIdx.mapK fun e => codeBits sm e.2 |||
        (if sumHasWord sm kIreallocs e.2 && cursorOfB q.rvars [] q.body e.1 then 8 else 0)
      -- (AGORA-1319) …and the pairs of the program functions the code
      -- calls on its own parameters (`codeCallPairs`)
      let p0 := holdPairsOf sm q.np
      let prs := p0 ++ (codeCallPairs tops prog q).filterK (!p0.containsK ·)
      if acc.anyK (·.1 == e.2) then
        acc.mapK fun x => if x.1 == e.2 then (x.1, orMasks x.2.1 bits, x.2.2 ++ prs.filterK (!x.2.2.containsK ·)) else x
      else acc ++ [(e.2, bits, prs)]) []

/-- A closure type's entry in `cu`, by the type's bytes (`__cu_of_ty`;
    the `send:` / `take:` key taken off by the caller). -/
def cuOfB (cu : List (W × List Nat × List Nat)) (cs : List Nat) : List Nat × List Nat :=
  match cu.findK? (wordOf ·.1 == cs) with
  | some x => x.2
  | none => ([], [])

/-- A closure code's signature, as `cloFnElab` and its stub
    (`fnStubElab`) read it (`__fn_sig_init`, `__fn_params`). -/
structure CloSig where
  c : Ctx
  caps2 : List Nat
  rslot : Nat
  nothers : Nat
  tk : Bool
  params : List (PMode × Ty)
  outHolds : List (Nat × Nat × Kind)

/-- A closure code's signature (`__fn_sig_init`, `__fn_params`): its
    environment first (lent; its captures by value, read out of it at the
    top of the body), then its parameters, then its captures by name (a
    buffer it does not own, unless every literal moves it in), then the
    result slot; its other variables after that, in id order, one number
    left out (the translator's numbering). -/
def cloSigElab (c0 : Ctx) (fn : CoreFn) : Option CloSig := do
  let caps := (fn.vars.filterK (·.2.1 == 3)).mapK (·.1)
  let prms := (fn.vars.filterK (·.2.1 == 0)).mapK (·.1)
  if prms.length != fn.np then none
  -- every capture's type and mode as the translator reads them, the
  -- parameters neither `sink` nor `inout`
  if !(caps.allK fun k => (capTyS (c0.cl.sp fn) (c0.ty k)).isSome && (capModeOf c0.cl fn k).isSome) then none
  -- (AGORA-1319) …but for an `inout` one its type passes by its address
  let ads := match c0.cl.cc.findK? (·.1 == fn.name) with
    | some e => cloAddrsB (wordOf e.2)
    | none => []
  if (idxFrom 0 prms).anyK fun e => bitB (c0.flags e.2) 2 || (bitB (c0.flags e.2) 1 && !ads.getD (e.1 + 1) false) then none
  let ids := fn.vars.mapK (·.1)
  let named ← namedOf c0.tops c0.cl c0.prog fn 0 caps
  let caps2 := caps.filterK (!named.containsK ·)
  let rslot := fn.np + 1 + named.length
  let others := ids.filterK fun k => !prms.containsK k && !named.containsK k
  let vm := (idxFrom 1 prms).mapK (fun e => (e.2, e.1)) ++
    (idxFrom (fn.np + 1) named).mapK (fun e => (e.2, e.1)) ++
    (idxFrom (rslot + 1) others).mapK (fun e => (e.2, e.1))
  let c : Ctx := { c0 with rslot := rslot, vmap := some vm, lv := lendCapsOf c0.cl.lc fn.name, clo := true }
  let c := { c with mv := mvOf c fn.body, slo := sliceLits (sliceArgOk c.cl c.prog c.tops) c.cl fn.rvars fn.body }
  -- (step 10) a spawned closure code holds nothing by name
  if c.cl.sp fn && !named.isEmpty then none
  -- (AGORA-1054) a run-once closure's code: its environment handed over, a
  -- capture it takes over an option in it (`take`)
  let tk := c.cl.tk.containsK fn.name
  let envT := envTy (← caps2.mapM fun k => do
    let t ← if c.lv.containsK k || (statCapsOf c.cl.sc fn.name).containsK k then some (.slice .int)
      else capTyS (c.cl.sp fn) (c.ty k)
    pure (if tk && capTakenB fn k then .sum .int t else t))
  -- (AGORA-1054) each parameter's mode as its type's codes' union says
  let (mk, prs) := match c.cl.cc.findK? (·.1 == fn.name) with
    | some e => cuOfB c.cl.cu (wordOf e.2)
    | none => ([], [])
  let ps ← (idxFrom 0 prms).mapM fun e => (c.vl e.2).bind fun vl =>
    if ads.getD (e.1 + 1) false then (if vl.owning then some (.inout .replace, vl) else none)
    else some (cuMode mk e.1 vl, vl)
  let ns ← named.mapM fun k => do
    let md ← capModeOf c.cl fn k
    let vl ← c.vl k
    pure (md, vl)
  let env0 : PMode × Ty := (if tk then .inout .replace else .inp, envT)
  pure ⟨c, caps2, rslot, others.length, tk, env0 :: ps ++ ns, holdsOf prs (ps.mapK (·.1)) 1⟩

/-- (AGORA-2168) Does an exit of `s` leave the `n`-th block around it? -/
def exitsBlkB : Nat → Stmt → Bool
  | n, .exit m => m == n
  | n, .block a => exitsBlkB (n + 1) a
  | n, .seq a b | n, .ite _ a b => exitsBlkB n a || exitsBlkB n b
  | n, .letv _ _ a | n, .letd _ _ _ a | n, .letcall _ _ _ a | n, .callc _ _ _ _ _ a | n, .callcE _ _ _ _ a
  | n, .letrec _ _ a | n, .unpair _ _ _ a | n, .withLock _ _ a | n, .withElem _ _ _ a | n, .takeB _ _ _ a
  | n, .loop a | n, .while _ a => exitsBlkB n a
  | _, _ => false

/-- (AGORA-2168) A body whose last statement is a loop that nothing leaves
    but the function's `ret`s (`~ T { … }` with no `break`): a panic after
    it, which no run comes to. The checker takes the end of what cannot go on
    to be where an exit left (`deadEndT`), the function's result set; the
    loop's own end is its beginning, where it is not. (The translator's
    `__dead_end`.) -/
def deadEnd : Stmt → Stmt
  | .letv x r a => .letv x r (deadEnd a)
  | .letd x f r a => .letd x f r (deadEnd a)
  | .letcall x f as a => .letcall x f as (deadEnd a)
  | .callc x c j σ zs a => .callc x c j σ zs (deadEnd a)
  | .callcE x c j zs a => .callcE x c j zs (deadEnd a)
  | .letrec x f a => .letrec x f (deadEnd a)
  | .unpair y x z a => .unpair y x z (deadEnd a)
  | .withLock a x b => .withLock a x (deadEnd b)
  | .withElem v i x a => .withElem v i x (deadEnd a)
  | .takeB x i y a => .takeB x i y (deadEnd a)
  | .seq a b => .seq a (deadEnd b)
  | .ite c a b => .ite c a (deadEnd b)
  | .block (.loop a) => if exitsBlkB 0 a then .block (.loop a) else .seq (.block (.loop a)) .panic
  | .block a => .block (deadEnd a)
  | s => s

/-- A closure's code as A2's `Fn` (`__fn_init`, `__lean`, step 6): its
    signature (`cloSigElab`), then its body, the captures by value read
    out of the environment at its top. -/
def cloFnElab (c0 : Ctx) (fn : CoreFn) (items : List Item) (rt : Ty) (own : Bool) (lends : List (Nat × Kind) := []) :
    Option (Fn × List (Nat × Nat)) := do
  if !(namesDeclared (fn.vars.mapK (·.1)) fn.body) then none
  let g ← cloSigElab c0 fn
  -- (AGORA-1187) the environment is lent (`Implements`: `.inp`): a code
  -- that changes a capture it holds in place, or gives it a new value, is
  -- not translated (`__read_caps`; it is assumed by a stub instead). A
  -- capture a run-once closure takes over is its own. (AGORA-1840) Nor is one
  -- that gives captures away, but none in its first statement.
  if g.caps2.anyK (fun k => if capTakenB fn k then
      !g.tk && (match capTyS (g.c.cl.sp fn) (g.c.ty k) with | some .int => false | _ => true) ||
        (!g.tk && (changesB g.c.tops fn k || replacesB fn.body k))
    else changesB g.c.tops fn k || replacesB fn.body k) then none
  let tail : Stmt := if fn.ret == kVoid then .assign g.rslot (.expr (.lit 0)) else .skip
  let s0 : St := ⟨g.rslot + 1 + g.nothers + 1, [], 0, [], 0⟩
  -- (AGORA-1319) a result that is an option of a number: `ret c` is `none`
  let (inner, s) ← go { g.c with resOpt := rt == .sum .int .int } (4 * fn.body.length + 4) true items tail s0
  let inner := if fn.ret == kVoid then inner else deadEnd inner
  if !s.lits.isEmpty then none
  let (st, s') ← if g.tk then (match g.caps2 with
      | [k] => pure (wrapPre [(g.c.var k, Rhs.take 0)] inner, s)
      | ks => capBindsOnce g.c fn ks inner s)
    else (capBinds g.c 0 g.caps2 s).mapK fun r => (wrapPre r.1 inner, r.2)
  pure ({ params := g.params, resTy := rt, resOwn := own, lends := lends, rholds := freeHolds own rt lends,
          outHolds := g.outHolds, body := .block st, nvars := s'.next + 1 }, s'.wsig)

/-- Is every word of `v` a parameter index below `n` (`__sum_words_below`)? -/
def wordsBelow (v : Option (List Nat)) (n : Nat) : Bool :=
  match v with
  | none => true
  | some cs => (wordsOf cs []).allK fun w =>
      match w with
      | [] => true
      -- (a number written as nurlc writes one: no leading zero, so a word
      -- read back by its text is the same index, as the translator asks)
      | 48 :: _ :: _ => false
      | _ => match digitsN w 0 with
        | some j => j < n
        | none => false

/-- (AGORA-1644, the translator's `__raw_lent`) Does a function that hands
    back raw text lend it from its parameters on every call (`ret_borrow=1`,
    `lkind`; not `borrowedB`, `ret_owned` or answering per call)? Its result is
    a view of them. -/
def rawLentB (sm : Summary) (cf : CoreFn) : Bool :=
  cf.ret == kI8p && !startsB cf.name closureB && !borrowedB sm && sm.val kRetBorrow == some [49] &&
    !((sm.val kLkind).getD []).isEmpty && (sm.val kRetOwned).isNone && (sm.val kRetdyn).isNone

/-- (AGORA-1116, the translator's AGORA-1105) A function's result and what
    it lends (`__fn_sig_init`): an owned result aliasing a parameter
    (`ret_alias`) on every call - `retlend`, and `lkind` a digit per
    parameter, 1 to 9 where it may hand that one back - is a borrow of the
    parameters it names, of the result's own type: `resOwn` false, and each
    one's handle and buffer lent. Without them, or in closure code (its
    interface's result is owned), it is not translated. (AGORA-1193) So is
    a slice handed back (`slice`) that nurlc marks lent (`retlend`, the
    parameters `lkind` names) or pointing into parameters (`retptr`, each
    a parameter's index): a borrow of all of them; a `retptr` word that
    names no parameter is not translated, and a slice marked neither way
    stays owned, which no checked body has. -/
def lentSig (sm : Summary) (fn : CoreFn) (own : Bool) (slice : Bool := false) (nums : Bool := false)
    (dc : Bool := false) : Option (Bool × List (Nat × Kind)) := do
  -- (AGORA-1644: a struct of numbers alone is no storage: a value of the
  -- caller's own, whatever the summary says it was read from)
  if nums && !startsB fn.name closureB then pure (own, []) else
  -- (AGORA-1197) a result answered per call (`retdyn`) whose owned answers
  -- hand over no storage (no `retost`) lends as `lkind` says
  -- (AGORA-1286: or into an owner cell)
  let rdyn := sm.val kRetdyn == some [49] && ((sm.val kRetost).isNone || dc)
  let rp := sm.val kRetptr
  -- (every `retptr` word of a slice handed back names a parameter: one
  -- past them is refused, whatever the other words name, as the translator
  -- refuses it)
  if slice && rp.isSome && !wordsBelow rp fn.np then none
  let rpAny := slice && (List.range fn.np).anyK (numIn rp)
  -- (AGORA-1664: `ret_borrow=1`, a borrow on every call, whatever else the
  -- summary names: `rc_get`'s, a part of what a handle holds)
  -- (of a parameter: `lkind` says which. One of a global's value has none:
  -- its body's check says whose it is, and no stub says it, `fnStubElab`)
  let rbor := sm.val kRetBorrow == some [49] && (sm.val kLkind).isSome
  let viaLk := (sm.val kRetAlias).isSome || (slice && (sm.val kRetlend).isSome) || rdyn || rbor
  let lentRes := own && (viaLk || rpAny)
  let lk := (sm.val kLkind).getD []
  if lentRes && startsB fn.name closureB then none
  if lentRes && viaLk && (((sm.val kRetlend).isNone && !rdyn && !rbor) || lk.isEmpty) then none
  let lends : List (Nat × Kind) :=
    if lentRes then
      ((List.range fn.np).filterK fun j =>
        (viaLk && match lk[j]? with
          | some ch => 49 ≤ ch && ch ≤ 57
          | none => false) || (slice && numIn rp j)).filterK (fun j => !intTy (tyD fn.rvars j kEmpty))
        -- (AGORA-1676: a number is no storage, nothing is lent from it)
        -- (AGORA-1644: raw text may point as deep in it as its type goes)
        |>.flatMap fun j => (j, .view) :: (j, .self) ::
          (if rawLentB sm fn || textCellB sm fn then [(j, .inner), (j, .share), (j, .own)]
           -- (AGORA-2030: a part of it, answered per call: of an element, maybe)
           else if dc && lk[j]? == some 50 then [(j, .inner)] else [])
    else []
  pure (own && !lentRes, lends)

/-- (AGORA-2101) A type with no view, no closure and no recursion anywhere in
    it: a value of it is found in one of another type only where that type
    names it. -/
def plainTyB : Ty → Bool
  | .int => true
  | .vec t | .arc t | .lk t | .cell t | .dtor _ t | .rguard t => plainTyB t
  | .prod a b | .sum a b => plainTyB a && plainTyB b
  | .slice _ | .fn _ _ | .mus _ _ | .mup _ _ | .rv => false

/-- (AGORA-2154, the translator's `__names_ty`) Does `t` name the type `e`, or
    hold a closure or a recursion, which may? -/
def namesTyB (e : Ty) (t : Ty) : Bool :=
  t == e || match t with
    | .int => false
    | .vec u | .arc u | .lk u | .cell u | .dtor _ u | .rguard u | .slice u => namesTyB e u
    | .prod a b | .sum a b => namesTyB e a || namesTyB e b
    | .fn _ _ | .mus _ _ | .mup _ _ | .rv => true

/-- (AGORA-2154, the translator's `__in_vecs`) Is `t` a `Vec` of `e`, or a
    struct with one in a field that names `e` nowhere but as the element of
    such a `Vec`? -/
def inVecsB (e : Ty) : Ty → Bool
  | .vec t => t == e
  | .prod a b => Ty.prod a b != e &&
      ((inVecsB e a && (inVecsB e b || !namesTyB e b)) || (inVecsB e b && !namesTyB e a))
  | _ => false

/-- (AGORA-2101, the translator's `__elem_lent`) Where a result lent from a
    parameter is of the type of an element of that parameter, a `Vec`, or an
    option of one (`vec_get`'s, `vec_at`'s), it lies inside the elements
    (`.inner`): it is neither the `Vec`'s handle nor a view of its buffer,
    which are of other types. (AGORA-2154: or of a `Vec` in a field of that
    parameter, a struct, which names the type nowhere else.) -/
def elemLends (cl : CloTab) (fn : CoreFn) (rt : Ty) : List (Nat × Kind) → List (Nat × Kind)
  -- (`lentSig` writes a parameter's two ways one after the other: its type is
  -- asked for once)
  | (j, .view) :: (_, .self) :: r =>
    let inn : Bool := match tyOf cl (tyD fn.rvars j kEmpty) with
      | some t =>
        let at_ := fun e => inVecsB e t && !numsOnlyB e && plainTyB e
        at_ rt || (match rt with | .sum .int e => at_ e | _ => false)
      | none => false
    if inn then (j, .inner) :: elemLends cl fn rt r else (j, .view) :: (j, .self) :: elemLends cl fn rt r
  | e :: r => e :: elemLends cl fn rt r
  | [] => []

/-- `elemLends`, each way once: `lentSig` names the insides of a parameter
    after its two ways, where an answer per call is a part of it
    (AGORA-2030), and they may be what those two became (AGORA-2244). -/
def elemLends1 (cl : CloTab) (fn : CoreFn) (rt : Ty) (ls : List (Nat × Kind)) : List (Nat × Kind) :=
  let rec go : List (Nat × Kind) → List (Nat × Kind)
    | (i, .inner) :: (j, .inner) :: r =>
      if i == j then go ((j, .inner) :: r) else (i, .inner) :: go ((j, .inner) :: r)
    | e :: r => e :: go r
    | [] => []
  go (elemLends cl fn rt ls)

/-- (AGORA-1319, the translator's `__clo_ret_lent`) The `%j` words of
    `rviews` after its `:`, space-separated, as parameter indices; none
    where a word is no `%` and digits. -/
def pctWords : List (List Nat) → Option (List Nat)
  | [] => some []
  | w :: r => match w with
    | 37 :: ds => do let j ← digitsN ds 0; let js ← pctWords r; pure (j :: js)
    | _ => none

/-- (AGORA-1319, the translator's `__clo_ret_lent`) Does the summary say the
    result views (`rviews`) only parameters that are closures of class
    `lent` it keeps (`lentParamB`), one at least? -/
def cloRetLentB (cl : CloTab) (sm : Summary) (fn : CoreFn) : Bool :=
  match sm.val kRviews with
  | some v =>
    let body := v.dropWhile (· == 58)
    match pctWords ((piecesAt 32 body []).filterK (!·.isEmpty)) with
    | some js => !js.isEmpty && js.allK (lentParamB cl sm fn)
    | none => false
  | none => false

/-- (AGORA-1187, the translator's `__clo_ret_views`) Does the summary say
    the result views parameters (`rviews`, after its `:`, each a parameter's
    own buffer: digits alone, comma-separated, one at least, each below
    `np`) that its closure holds (`retclo` names each)? -/
def cloRetViewsB (sm : Summary) (np : Nat) : Bool :=
  match sm.val kRviews with
  | some v =>
    let body := v.dropWhile (· == 58)
    !body.isEmpty && (piecesAt 44 body []).allK fun tk =>
      !tk.isEmpty && match digitsN tk 0 with
        | some j => decide (j < np) && sumHasWord sm kRetclo j
        | none => false
  | none => false

/-- (AGORA-1187, the translator's `__raw_res_ok`) Does every `ret` of
    closure code `fn` hand back a literal (static text), a static capture of
    it (`sck`) or a raw string argument it only reads (a view parameter,
    kind 0, in `views`)? -/
def rawResOkB (fn : CoreFn) (views sck : List Nat) : Bool :=
  fn.body.allK fun l => match l with
    | w0 :: rest =>
      if w0 == kRet || w0 == kRetnx then
        match rest with
        | [] => false
        | w1 :: _ => w1 == kC || (match vref w1 with
          | some v => sck.containsK v || ((lastVar fn.rvars v).mapK (·.2.1) == some 0 && views.containsK v &&
              tyD fn.rvars v kEmpty == kI8p)
          | none => false)
      else true
    | [] => true

/-- (AGORA-1187, the translator's `__vcopy_lends`) The parameters raw text
    handed back copies the view of: a function that is no closure's code, of
    raw text, whose summary says the result aliases parameters on every call
    (`ret_alias`, no `retdyn`) and names them (`lkind`, a digit 1-9 each),
    every one a view parameter (`views`, raw text it only reads). None
    otherwise. -/
def vcopyLends (sm : Summary) (fn : CoreFn) (views : List Nat) : List Nat :=
  if fn.ret != kI8p || startsB fn.name closureB || (sm.val kRetAlias).isNone ||
      sm.val kRetdyn == some [49] then []
  else
    let js := (idxFrom 0 ((sm.val kLkind).getD [])).filterMap fun e =>
      if 49 ≤ e.2 && e.2 ≤ 57 then some e.1 else none
    if js.allK (fun j => decide (j < fn.np) && views.containsK j && tyD fn.rvars j kEmpty == kI8p) then js
    else []

/-- (AGORA-1187) A type a view may point into without a share between: built
    of numbers, buffers, views, pairs, sums and recursive types, no share,
    lock, cell, closure, destructor value or guard (whose payload another
    handle could change behind the view). -/
def ptrLendTyB : Ty → Bool
  | .int => true
  | .vec t => ptrLendTyB t
  | .slice t => ptrLendTyB t
  | .prod a b => ptrLendTyB a && ptrLendTyB b
  | .sum a b => ptrLendTyB a && ptrLendTyB b
  | .mus a b => ptrLendTyB a && ptrLendTyB b
  | .mup a b => ptrLendTyB a && ptrLendTyB b
  | .rv => true
  | _ => false

/-- (AGORA-1644, the translator's `__raw_lent`) Is `f` such a function of the
    program? -/
def rawLentCalleeB (tops : List (List W)) (prog : List CoreFn) (f : W) : Bool :=
  match prog.findK? (·.name == f) with
  | some cf => let sm := sumOf tops f; rawLentB sm cf || textCellB sm cf
  | none => false

/-- (AGORA-1644, the translator's `__vcopy_ptrs`) Raw text handed back that
    copies the view parameters `vcl` (`vcopyLends`) may, call by call, point
    into others too: those `retptr` names, numbered below `np` and of a type
    A2 has. None where one is neither. (A checked body's alone, which the
    checker holds against it: AGORA-2258.) A view of each, its handle, buffer
    and insides, and, where its type has a share in it (not `ptrLendTyB`), of
    what that shares. -/
def vcopyPtrs (cl : CloTab) (sm : Summary) (fn : CoreFn) (vcl : List Nat) : List (Nat × Kind) :=
  if (sm.val kRetptr).isNone || !wordsBelow (sm.val kRetptr) fn.np then []
  else
    let js := (List.range fn.np).filterK fun j => numIn (sm.val kRetptr) j && !vcl.containsK j
    let ts := js.mapK fun j => (j, tyOf cl (tyD fn.rvars j kEmpty))
    if ts.allK (·.2.isSome) then
      ts.flatMap fun e => [(e.1, .view), (e.1, .self), (e.1, .inner)] ++
        (match e.2 with
          | some t => if ptrLendTyB t then [] else [(e.1, .share), (e.1, .own)]
          | none => [])
    else []

/-- Does a summary's `rviews` name no parameter? -/
def rvNoneB (sm : Summary) : Bool :=
  match sm.val kRviews with
  | none => true
  | some v => v == [58] || v == []

/-- (AGORA-2267, the translator's `__rptr_lends` of a body) The parameters a
    checked body's raw text points into: one nurlc marks pointing into
    parameters (`retptr`, one at least, none past them), aliasing none on
    every call (no `ret_alias`, no `retdyn`), each of a type A2 has. None
    otherwise. (A stub's, which nothing holds against a body, are fewer:
    `rptrLends`.) -/
def rptrBody (cl : CloTab) (sm : Summary) (fn : CoreFn) : List Nat :=
  if fn.ret != kI8p || startsB fn.name closureB || (sm.val kRetAlias).isSome || sm.val kRetdyn == some [49] ||
      (sm.val kRetptr).isNone || !wordsBelow (sm.val kRetptr) fn.np then []
  else
    let js := (List.range fn.np).filterK (numIn (sm.val kRetptr))
    if js.allK fun j => (tyOf cl (tyD fn.rvars j kEmpty)).isSome then js else []

/-- (AGORA-2267) What such a text lends of each: a view of it, its handle,
    buffer and insides, and of what it shares. -/
def rptrBodyLends (js : List Nat) : List (Nat × Kind) :=
  js.flatMap fun j => [(j, .view), (j, .self), (j, .inner), (j, .share), (j, .own)]

/-- (AGORA-1187) Is `f` a function of the program whose borrowed result
    the subset takes: a copy of view parameters handed back (`vcopyLends` of
    its summary, its view parameters `viewParamsOf`), or a closure handed
    back holding views of parameters (`cloRetViewsB`, of a closure type)?
    A `let` of its result is a view (`viewVars`' `stat`), as the
    translator's `__view_vars` takes a borrowed callee's. -/
def vcopyCalleeB (tops : List (List W)) (prog : List CoreFn) (cl : CloTab) (f : W) : Bool :=
  match prog.findK? (·.name == f) with
  | some cf => let sm := sumOf tops f
    !(vcopyLends sm cf (viewParamsOf cl sm cf none)).isEmpty ||
      (borrowedB sm && rvNoneB sm && !(rptrBody cl sm cf).isEmpty) ||
      (borrowedB sm && (cloSigB (wordOf cf.ret)).isSome && cloRetViewsB sm cf.np)
  | none => false

/-- (AGORA-1319, the translator's `__lent_ret_name`) Is `f` a function of
    the program whose result keeps only copies of `lent` closures it is
    handed (`cloRetLentB`)? -/
def lentRetCalleeB (tops : List (List W)) (prog : List CoreFn) (cl : CloTab) (f : W) : Bool :=
  match prog.findK? (·.name == f) with
  | some cf => cloRetLentB cl (sumOf tops f) cf
  | none => false

/-- (AGORA-1338) A `vec_at__…` of an element that is a number by the
    program's types (an enum of numbers alone, `tyOf`), whose summary says
    it lends its result (`rviews`, `retptr`: nurlc hands back the element in
    place): the translator reads the element out as it is (`.at`,
    `__vec_elem`) and takes the result for a view (`__view_vars`, a borrowed
    call's). -/
def vecAtNumB (tops : List (List W)) (cl : CloTab) (f : W) : Bool :=
  let fb := wordOf f
  prefixN vecAtB fb && borrowedB (sumOf tops f) && !(fb.drop 8).isEmpty &&
    (match elemTy (fb.drop 8) with
      | some e => e == .int
      | none => tyOf cl (elemW cl.tyls (fb.drop 8)) == some .int)

/-- A `let x call f …` the subset takes: `string_data`, whose result is a
    view of the text (its summary says so, `ret_unowned=1`), and
    `vec_at__str`, raw text held in the Vec (its summary says it views
    its argument, `rviews=:%0`, once the library's body is walked,
    AGORA-1114); else a call whose summary does not say it lends its
    result (`__borrowed`), and none named like a view the translator takes
    it for (`__views_of`'s prefixes) but `slice_from_vec__…` and
    `vec_at__…`. So the only calls whose result `__view_vars` and
    `__views_of` take for a view because the summary says so are
    `string_data`'s and `vec_at__str`'s, which both take for one by name
    too, and (AGORA-1270) one whose summary says it hands back static
    text (`staticViewB`): `__view_vars` takes it for a view (`viewVars`'
    `stat`), `__views_of` for a view of none of its arguments. -/
def letCallOk (tops : List (List W)) (prog : List CoreFn) (cl : CloTab) (l : List W) : Bool :=
  match l with
  | kLet :: _ :: kCall :: f :: _ =>
    let fb := wordOf f
    fb == stringDataB || fb == vecAtStrB ||
      (!(viewOutB.anyK (prefixN · fb) && !prefixN sliceFromVecB fb) &&
        (!borrowedB (sumOf tops f) || staticViewB (sumOf tops f) ||
          -- (AGORA-1187) a copy of view parameters handed back
          -- (`vcopyCalleeB`): a view of what they view, as `__view_vars`
          -- takes it
          vcopyCalleeB tops prog cl f ||
          -- (AGORA-1187) a struct handed back holding views of raw-text
          -- parameters (`svrKs`): owned, no view (the translator's
          -- `__view_vars` takes it for none)
          svrCalleeB tops prog f ||
          -- (AGORA-1319) a closure handed back holding copies of closures of
          -- class `lent` it is handed (`cloRetLentB`): owned, no view of the
          -- arguments, each a copy (the translator's `__views_of` exempts it)
          lentRetCalleeB tops prog cl f ||
          -- (AGORA-1338) a number read out of a `Vec` in place (`vecAtNumB`):
          -- a view, as `__view_vars` takes it (`viewVars`' `stat`)
          vecAtNumB tops cl f))
  | _ => true

/-- (AGORA-1286, the translator's `__dc_reads`) Is `f` a library call that only
    reads its arguments and hands back nothing of them it owns? -/
def dcReadsB (f : W) : Bool :=
  let cs := wordOf f
  dcReadNames.containsK cs || dcReadPfx.anyK (prefixN · cs)
where
  dcReadNames : List (List Nat) := ["string_len", "string_data", "nurl_str_len", "nurl_print", "nurl_println",
    "nurl_eprint", "nurl_eprintln", "nurl_str_eq", "nurl_str_cmp", "nurl_str_find", "nurl_str_starts",
    "nurl_str_ends", "nurl_str_to_int", "nurl_strdup"].mapK bytesOf
  dcReadPfx : List (List Nat) := ["vec_len__", "vec_at__", "slice_from_vec__", "slice_len__"].mapK bytesOf

/-- (AGORA-2267, the translator's `__text_read`) Does library function `f`, by
    its summary, only read the raw text it is handed at place `j`: its body was
    walked, and it neither takes it over nor keeps it, nor a view of it? -/
def textReadB (sm : Summary) (j : Nat) : Bool :=
  sm.val kBodyDone == some [49] && !sumHasWord sm kSink j && !sumHasWord sm kKeeps j && !sumHasWord sm kEscapes j &&
    sm.val kVkeeps == some [58] && sm.val kVholds == some [58]

/-- (AGORA-1286, the translator's `__dc_moved`) Does the function move variable
    `x`, the answer of a call that goes through an owner cell: hand it back,
    bind or give it to another that is moved, or hand it to one that may take it
    over? -/
def dcMoved (tops : List (List W)) (prog : List CoreFn) (vs : VTab) (body : List (List W)) : Nat → Nat → Bool
  | 0, _ => true
  | f + 1, x => body.anyK fun l => (idxFrom 0 l).anyK fun (q, w) => w == varW x && (
      let w0 := l.headD 0
      (w0 == kRet || w0 == kRetnx) ||
      (decide (q > 0) && l.getD (q - 1) 0 == kUse &&
        (match q == 3 && w0 == kLet, idOf (l.getD 1 0) with
          | true, some y => y == x || dcMoved tops prog vs body f y
          | _, _ => true)) ||
      (w0 == kAssign && q == 1) ||
      (match (idxFrom 0 l).findK? (·.2 == kCall) with
        | some (cp, _) => decide (cp + 2 < q) && (
            let g := l.getD (cp + 1) 0
            match prog.findK? (·.name == g) with
            | some cf => let j := q - cp - 3
              let fl := baseFlags cf.rvars j
              bitB fl 1 || bitB fl 2 || (decide (j < cf.np) && sinkP (sumOf tops g) j)
            | none => !(dcReadsB g || (tyD vs x kEmpty == kI8p && textReadB (sumOf tops g) (q - cp - 3))))
        | none => false))

/-- (AGORA-1286) `l`, the `let` of a call: if of such an answer, it is not
    moved, or (AGORA-1625) handed on by a function that answers so itself. -/
def dcCallOk (tops : List (List W)) (prog : List CoreFn) (cl : CloTab) (dc : Bool) (fn : CoreFn)
    (l : List W) : Bool :=
  match l with
  | _ :: w1 :: _ :: g :: _ => !dynCellCall cl prog tops g || (match idOf w1 with
      | some x => (dc && dcPassedB tops fn.rvars fn.np fn.body x) || !dcMoved tops prog fn.rvars fn.body (fn.body.length + 1) x
      | none => false)
  | _ => true

/-- A block open around a line of `payloadFresh`'s walk: its kind (a `match`
    of `vY`: `y + 2`; a loop: 1; another block: 0), the statements since the
    arm walked, or since it opened, and those of the arms before; the ones in
    blocks closed inside it too. -/
abbrev PfBlock := Nat × List (List W) × List (List W)

/-- Does one of the statements `ls` name variable `y`? (By its number, as
    `vref` reads it: `v00` is `v0`, and a place under it, `v00/1`, names it
    too.) -/
def pfNames (y : Nat) (ls : List (List W)) : Bool :=
  ls.anyK fun ws => ws.anyK fun x => match (wordOf x).takeWhile (· != 47) with
    | 118 :: cs@(_ :: _) => digitsN cs 0 == some y
    | _ => false

/-- Is a payload read of `vY` refused where the blocks `st` are open, innermost
    first: the innermost match of `vY` is around a loop that holds the read, or
    its arm named `vY` before? (`bad`: so far.) The names are looked for here
    alone, not at each statement. -/
def pfStale (y : Nat) : List PfBlock → Bool → Bool
  | [], _ => false
  | (k, cur, old) :: r, bad =>
    if k == y + 2 then bad || pfNames y cur
    else pfStale y r (bad || k == 1 || pfNames y cur || pfNames y old)

/-- (AGORA-1187, the translator's `__payload_fresh`) One line of the walk: the
    blocks open, innermost first; none once a payload read is refused. -/
def pfStep (acc : Option (List PfBlock)) (l : List W) : Option (List PfBlock) :=
  match acc with
  | none => none
  | some st =>
    match l with
    | [] => some st
    | w :: ws =>
      -- (the lines there are most of, first)
      if w == kLet || w == kAssign || w == kEval || w == kDrop || w == kRet then
        let pay : Option Nat := match l with
          | _ :: _ :: h :: c :: _ => if w == kLet && h == kPayload then vref c else none
          | _ => none
        match pay with
        | some y => if pfStale y st false then none else some st
        | none => match st with
          | (k, cur, old) :: r => some ((k, ws :: cur, old) :: r)
          | [] => some []
      else if w == kScope || w == kIf || w == kLoop || w == kMatch || w == kForeach || w == kDefer then
        let k := if w == kLoop || w == kForeach then 1
          else if w == kMatch then
            (match ws with
              | c :: _ => (match vref c with | some y => y + 2 | none => 0)
              | [] => 0)
          else 0
        some ((k, [], []) :: st)
      else if w == kEnd then
        (match st with
          | (_, cur, old) :: (k, cur', old') :: r => some ((k, cur ++ (old ++ cur'), old') :: r)
          | _ => some [])
      else if w == kArm then
        (match st with
          | (k, cur, old) :: r => some ((k, [], cur ++ old) :: r)
          | [] => some [])
      else some st

/-- (AGORA-1187) Is every payload read (`let k payload vY …`) one its arm
    has named `vY` nowhere before, in a statement other than a payload
    read, and no loop of the arm holds? nurlc binds an arm's payloads first;
    a write to the matched value between the tag test and the read would
    leave the projection reading another variant (`getl` of an `inr`, a
    panic in A2). Such a read is refused, as the translator refuses it. -/
def payloadFresh (body : List (List W)) : Bool :=
  (body.foldlK pfStep (some [])).isSome

-- (refused: a read after its arm named the matched value, and one in a loop of
-- the arm; not refused: the first read of an arm, and one in the arm after)
example :
    let pay := [kLet, enc "2", kPayload, enc "v1", enc "T", enc "0"]
    let use := [kEval, enc "scalar", enc "1", enc "v1"]
    let mt := [kMatch, enc "v1"]
    let arm := [kArm, enc "T"]
    payloadFresh [mt, arm, use, pay, [kEnd]] = false ∧
    payloadFresh [mt, arm, [kLoop], pay, [kEnd], [kEnd]] = false ∧
    payloadFresh [mt, arm, [kScope], use, [kEnd], pay, [kEnd]] = false ∧
    payloadFresh [mt, arm, pay, use, arm, pay, [kEnd]] = true ∧
    payloadFresh [mt, arm, use, [kEnd], mt, arm, pay, [kEnd]] = true := by decide +kernel

/-- (AGORA-1187) What a struct handed back holds of `svrKs`: a view of each
    (the translator's `__rholds`); none for a closure's result. -/
def svrHolds (sm : Summary) (fn : CoreFn) (rt : Ty) : List (Nat × Kind) :=
  match rt with
  | .fn _ _ => []
  | _ => (svrKs sm fn).mapK fun k => (k, Kind.view)

/-- (AGORA-1664, the translator's `__may_lend`) The parameters, no numbers,
    that a function's result may lend, its summary says (`lkind`, a digit
    each, 0 never). -/
def mayLend (sm : Summary) (fn : CoreFn) : List Nat :=
  (((sm.val kLkind).getD []).zipIdx.filterK fun e =>
    e.1 != 48 && decide (e.2 < fn.np) && !intTy (tyD fn.rvars e.2 kEmpty)).mapK (·.2)

/-- (AGORA-1664, the translator's `__lk_holds`) What an owned result of a
    stub holds where its type holds a view and its summary names nothing it
    holds, but names the parameters it may lend (`lkind`: `slice_sub`'s
    option of a slice of its argument): a view of each. -/
def lkHolds (sm : Summary) (fn : CoreFn) (rt : Ty) : List (Nat × Kind) :=
  match rt with
  | .fn _ _ => []
  | _ => if !rt.holdsView then [] else (mayLend sm fn).mapK fun j => (j, Kind.view)

/-- (AGORA-2212, the translator's `__text_written`) Does `fn` write a text
    through a view of it, or hand one to a function that writes it (`textw=1`,
    which nurlc's engine refuses)? A literal's text may not be written, and A2
    has no such write: no term, and no stub. -/
def textWrittenB (tops : List (List W)) (name : W) : Bool := (sumOf tops name).val kTextw == some [49]

example : kTextw = bytesOf "textw" := by decide +kernel

/-- (AGORA-2245, the translator's `__share_written`) Does `fn` change in place
    what an `Arc` shares or a `% Frozen` handle lends (`sharew=1`, which
    nurlc's engine refuses, through any calls)? Another thread may read it at
    that moment, and a stub that changes nothing through a borrow
    (`libNoThruB`) does not say that it writes: no term, and no stub. -/
def shareWrittenB (tops : List (List W)) (name : W) : Bool := (sumOf tops name).val kSharew == some [49]

example : kSharew = bytesOf "sharew" := by decide +kernel

/-- A function of the subset as A2's `Fn` (`__fn_init`, `__lean`): its
    variables, parameters and result numbers, buffers, views or closures
    (`tyOf`); a closure's code by `cloFnElab`. -/
def fnElab (tops : List (List W)) (prog : List CoreFn) (cl : CloTab) (fn : CoreFn) (sv : List (Nat × W))
    (tv : List Nat := []) : Option (Fn × List (Nat × Nat)) := do
  let fn := fn.nf
  if textWrittenB tops fn.name then none
  if shareWrittenB tops fn.name then none
  let lets := headNF (letLines fn.body)
  -- (AGORA-1187: a slice literal's temporary and binding, an owned buffer)
  let slo := headNF (slicesOf cl prog tops fn lets)
  let slp := (sliceParams cl fn).filterK (sliceParamOkB cl (sumOf tops fn.name) fn)
  -- (AGORA-1625: and the locals that hold what a call lent)
  let slp := if someSliceRet cl prog then slp ++ headNF (sliceLentOf cl prog tops fn) else slp
  -- (AGORA-1299: an option's `None` payload of no type, a number: `nonePayB`)
  if !(fn.vars.allK fun v => (slo.containsK v.1 || slp.containsK v.1 || (tyOf cl v.2.2.2).isSome ||
      (v.2.2.2 == kEmpty && nonePayB fn.rvars fn.body v.1)) && v.1 ≤ idMax) then none
  -- (AGORA-1573: a slice of numbers of its own handed back, which has no
  -- A2 type but that)
  let rt ← match tyOf cl fn.ret with
    | some t => some t
    -- (AGORA-1625: or one lent on every call, a view)
    | none => (if ownSliceCall cl prog tops fn.name then some (Ty.vec .int) else
        if sliceLendB cl (sumOf tops fn.name) fn || (dcSliceB cl fn && dynCellB cl (sumOf tops fn.name) fn)
          then some (.slice .int) else none)
  -- (a slice handed back views what it is handed: in the subset only as
  -- nurlc marks it lent, `lentSig`, AGORA-1193)
  -- (step 8: nor a destructor value, as the translator refuses it)
  let own ← match rt with
    | .int => some false
    | .dtor _ _ => none
    | _ => some true
  let slice := match rt with
    | .slice _ => true
    | _ => false
  let sm : Summary := headNF (sumOf tops fn.name)
  -- (AGORA-1197) per call, an owned answer handing over storage: not translated
  -- (AGORA-1284) unless nothing ties the result to a parameter: owned
  -- (AGORA-1187) a closure's code handing back raw text: its interface's
  -- view (`rawResLends`), where nurlc marks no answer owned (no
  -- `ret_owned`) and every `ret` hands back static text, a static capture or
  -- a raw string argument (`rawResOkB`): nurlc's caller copies it
  let rawc := startsB fn.name closureB && fn.ret == kI8p
  -- (AGORA-1286) or it answers through an owner cell its caller hands it
  let dc := dynCellB cl sm fn
  if !rawc && !dc && sm.val kRetdyn == some [49] && (sm.val kRetost).isSome && (!dynOwnedB sm || borrowedB sm) then none
  -- (AGORA-980, AGORA-1187) raw text handed back, lent from no parameter
  -- (`rviews` names none), by a body that hands back only static text
  -- (`litOnlyB`): a view lending nothing, `.slice .int` (the translator's
  -- `lit_only`). Any other borrowed result is refused (stricter: the
  -- translator takes one lent from the parameters `rviews` names). A
  -- closure's code is left to the rule below (stricter).
  let rvNone := rvNoneB sm
  let lit := fn.ret == kI8p && borrowedB sm && rvNone && !startsB fn.name closureB && litOnlyB fn.rvars fn.body
  let views := headNF <| viewVars fn.rvars fn.body (fun f => staticViewB (sumOf tops f) || vcopyCalleeB tops prog cl f || rawLentCalleeB tops prog f || vecAtNumB tops cl f) (fn.body.length + 1)
    (viewParamsOf cl sm fn (cloArgsN cl fn.name) ++ statCapsOf cl.sc fn.name) (statAt prog cl)
  -- (AGORA-1187) or a copy of the view parameters it names (`vcopyLends`):
  -- a view of what each of them views
  let vcl := if borrowedB sm && rvNone && !lit then vcopyLends sm fn views else []
  -- (AGORA-2267) or text out of the parameters `retptr` names (`rptrBody`)
  let rpl := if borrowedB sm && rvNone && !lit && vcl.isEmpty then rptrBody cl sm fn else []
  -- (AGORA-1187) a closure handed back holding views of parameters it was
  -- handed (`cloRetViewsB`): an owned closure whose result holds them
  -- (`retHolds`), not a borrowed result
  let clov := borrowedB sm && (match rt with | .fn _ _ => true | _ => false) && cloRetViewsB sm fn.np
  -- (AGORA-1319) …or holding copies of closures of class `lent` it was
  -- handed (`cloRetLentB`): taken `sink`, an owned closure
  let clol := borrowedB sm && (match rt with | .fn _ _ => true | _ => false) && cloRetLentB cl sm fn
  -- (AGORA-1187) a struct handed back holding views of raw-text parameters
  -- it keeps only there (`svrKs`): an owned result that holds them
  let svr := svrKs sm fn
  if borrowedB sm && !lit && vcl.isEmpty && rpl.isEmpty && !rawc && !clov && !clol && svr.isEmpty && !lentSliceB sm fn then none
  let (rt, slice) := if lit || !vcl.isEmpty || !rpl.isEmpty || rawc then (Ty.slice .int, true) else (rt, slice)
  let prmIds := (fn.vars.filterK (·.2.1 == 0)).mapK (·.1)
  let (own, lends) ← if lit then pure (false, [])
    else if rawc then
      (if (sm.val kRetOwned).isSome || !rawResOkB fn views (statCapsOf cl.sc fn.name) then none
       else pure (false, (0, Kind.view) :: ((prmIds.zipIdx.filterK fun e => tyD fn.rvars e.1 kEmpty == kI8p).mapK
         fun e => (e.2 + 1, Kind.view))))
    else if !vcl.isEmpty then
      pure (false, (vcl.mapK fun j => (j, Kind.view)) ++ vcopyPtrs cl sm fn vcl)
    else if !rpl.isEmpty then pure (false, rptrBodyLends rpl)
    else (lentSig sm fn own slice (numsProdB rt) dc).mapK fun q =>
      if q.2.isEmpty || rawLentB sm fn || textCellB sm fn then q else (q.1, elemLends1 cl fn rt q.2)
  if (slice || dc) && own then none
  let lends := if dc then lends ++ [(fn.np, Kind.inner)] else lends
  -- (AGORA-1644) raw text lent on every call: a view
  let rt := if !own && (rawLentB sm fn || textCellB sm fn) then Ty.slice .int else rt
  if !(fn.body.allK opsOk) then none
  if !(lets.allK fun l => match l with
      | _ :: _ :: w2 :: _ => !(w2 == kCall) || (letCallOk tops prog cl l && dcCallOk tops prog cl dc fn l)
      | _ => true) then none
  -- (a walk that only a payload read can refuse)
  if (lets.anyK fun l => match l with
      | _ :: _ :: w2 :: _ => w2 == kPayload
      | _ => false) && !payloadFresh fn.body then none
  let items ← match parseB (fn.body.length + 1) fn.body [] with
    | some (its, .eof, _) => some its
    | _ => none
  let lh := headNF <| lentHolds tops fn.rvars fn.body (fn.body.length + 1) []
  let c : Ctx := ⟨fn.np, fn.rvars, prog, sm, fn.body, views, headNF (eachIds fn.body), headNF (viewEdges fn.body fn.rvars views lh (fun f => vcopyCalleeB tops prog cl f || svrCalleeB tops prog f) (plainB cl.tyls 8)), cl,
    fn.np, none, tops, sv, tv, [], !own, lh, headNF (lentEdges tops fn.rvars lh fn.body), [], [], lit || rawc || !vcl.isEmpty || !rpl.isEmpty || rawLentB sm fn || textCellB sm fn, [], [], false, false, [], false, [], false, [], [], []⟩
  -- (the temporaries are A2 numbers, which an owner cell shifts by one)
  let c := { c with inl := lends.foldrK (fun e acc => if e.2 == .inner then e.1 :: acc else acc) [],
                      mv := headNF (mvOf { c with dc := dc } fn.body), slo := slo, slp := slp, dc := dc,
                      nw := cl.nsp.foldrK (fun e acc => if e.1 == fn.name then e.2 :: acc else acc) [],
                      tj := textJoinB fn.rvars lets, dv := if cl.tys.isEmpty then [] else headNF (directVals prog cl.tk fn.body lets),
                      rslot := if dc then fn.np + 1 else fn.np }
  -- (step 8) a closure's code with a variable of a destructor type is
  -- refused (stricter: the translator checks its parameters' modes only)
  if startsB fn.name closureB then
    if fn.vars.anyK (fun v => (cl.dtorF v.2.2.2).isSome) then none
    cloFnElab c fn items rt own lends
  else
    -- (step 8) a destructor parameter `sink` or `inout` (by its flags or
    -- the walk's summary), as the translator refuses it
    if (List.range fn.np).anyK (fun j => (cl.dtorF (tyD fn.rvars j kEmpty)).isSome &&
        (bitB (c.flags j) 1 || bitB (c.flags j) 2)) then none
    let params ← (List.range fn.np).mapM fun j =>
      (if slp.containsK j then some (.slice .int) else if slo.containsK j then some (.vec .int)
        else vlOf cl fn.rvars views [] j).mapK (modeOf cl sm fn views j, ·)
    let params ← if dc then (dcTy cl fn).mapK fun t => params ++ [(.inout .replace, .sum .int t)] else some params
    let tail : Stmt := if fn.ret == kVoid then .assign fn.np (.expr (.lit 0)) else .skip
    let n0 := max (fn.np + 1) (topNext fn.vars) + (if dc then 1 else 0)
    let run := fun (ow : List (Nat × Nat)) (nx : Nat) => do
      let ((npre, nio), s0) ← numsEntryS cl fn (List.range fn.np) ⟨nx, [], 0, [], 0⟩
      let r ← go { c with nio := nio, ow := ow } (4 * fn.body.length + 4) true items tail s0
      some (npre, r)
    -- (AGORA-2201: the names with an owner beside them are looked for where
    -- there is no term without: a borrow given an owner, or a lent payload
    -- moved out, is refused there, so only such a function has one)
    let (npre, inner, s) ← match run [] n0 with
      | some r => some r
      | none => if dc then none else match ownNames c lets n0 with
        | (owl, nx) => match headNF owl with
          | [] => none
          | owl => run owl nx
    let inner := if fn.ret == kVoid then inner else deadEnd inner
    let inner := wrapPre npre inner
    if !s.lits.isEmpty then none
    -- (what the result holds: what it lends first, `__rholds`)
    pure ({ params := params, resTy := rt, resOwn := own, lends := lends,
            rholds := freeHolds own rt (lends ++ retHolds sm params rt ++ svrHolds sm fn rt),
            outHolds := outHoldsOf sm params 0, body := .block inner, nvars := s.next + 1 }, s.wsig)

/-! ### Conditional stubs (AGORA-1036; docs/dev/CERTIFICATE.md, "Conditional certificates") -/

def kInout : List Nat := [105, 110, 111, 117, 116]
def kNop : W := 0x1706f6e

def stubThruB (f : W) : Bool :=
  let cs := wordOf f
  cs == stringPushStrB || cs == stringPushCharB || prefixN vecClearB cs || prefixN vecTruncB cs ||
    prefixN vecReserveB cs || prefixN vecShrinkB cs || prefixN vecSetB cs || prefixN vecPutB cs ||
    cs == stringPushIntB || hostFillsB cs


/-- (AGORA-1074) Is the value an `assign` gives a global a number or a
    constant (`scalar`, `use c`, `use` of a number variable)? -/
def globalNumB (fn : CoreFn) (rv : List W) : Bool :=
  match rv with
  | k :: rest =>
    if k == kScalar then true
    else if k == kUse then
      match rest with
      | op :: _ => op == kC || (match vref op with | some id => intTy (tyD fn.rvars id kEmpty) | none => false)
      | [] => false
    else false
  | [] => false

/-- A library call of a stub that changes no element through a borrow
    (`__stub_is_nonthru_intr`): every name `intrinsicName` takes but a
    spawn and the changes through a borrow (the runtime's read-only calls
    are among them since AGORA-1059). -/
def stubNonThruB (f : W) : Bool :=
  if f == kSpawnW || stubThruB f then false
  else intrinsicName f || f == kJoinW

def stubAdd (cs : List Nat) (g : Nat) : List Nat :=
  if cs.containsK g then cs else cs ++ [g]

/-- The operands a library call of a stub changes through a borrow
    (`__stub_changed`): of a host call the `Vec`s it writes over, of another
    its first. -/
def stubChanged (f : W) (ops : List W) : List W :=
  match hostCallB.findK? (·.1 == wordOf f) with
  | some e => ((e.2.zip ops).filterK (·.1 == .fill)).mapK (·.2)
  | none => ops.take 1

/-- A call through a closure value `c0` (`callind _ c0 ...`), in a stub's
    body: its interface is among the callees (`stubRv`). -/
def stubCallind (cl : CloTab) (fn : CoreFn) (views : List Nat) (tv : List Nat) (rest : List W)
    (callees : List Nat) (thru : Bool) : Option (List Nat × Bool) :=
  match rest with
  | _ :: c0 :: _ => do
    let vid ← vref c0
    -- (AGORA-1054: a run-once closure's value is of its own interface, `__vlean`)
    let ty ← vlOf cl fn.rvars views [] vid tv
    match ty with
    | .fn [σ] _ => some (stubAdd callees σ, thru)
    | _ => none
  | _ => none

/-- (AGORA-1187) Does a value of this type hold a closure anywhere: a
    closure, or one inside a `Vec`, a slice, a struct, an enum, a share, a
    lock, a cell, a destructor type or a recursive type. -/
def tyHoldsClo : Ty → Bool
  | .fn _ _ => true
  | .vec t => tyHoldsClo t
  | .slice t => tyHoldsClo t
  | .prod a b => tyHoldsClo a || tyHoldsClo b
  | .sum a b => tyHoldsClo a || tyHoldsClo b
  | .arc t => tyHoldsClo t
  | .lk t => tyHoldsClo t
  | .cell t => tyHoldsClo t
  | .dtor _ t => tyHoldsClo t
  | .rguard t => tyHoldsClo t
  | .mus a b => tyHoldsClo a || tyHoldsClo b
  | .mup a b => tyHoldsClo a || tyHoldsClo b
  | .int => false
  | .rv => false

/-- The parts of a name around each `__`, the first excluded (an instance's
    type arguments, as `__plain_callee` splits them). -/
def instParts : List Nat → List Nat → List (List Nat)
  | 95 :: 95 :: cs, cur => cur.reverseK :: instParts cs []
  | c :: cs, cur => instParts cs (c :: cur)
  | [], cur => [cur.reverseK]

example : instParts (bytesOf "sort_by__String__i64") [] = ["sort_by", "String", "i64"].map bytesOf ∧
    instParts (bytesOf "fork") [] = [bytesOf "fork"] := by decide +kernel

/-- (AGORA-1644, `__runtime_reader`) The runtime's own functions, declared
    by no `&` line, that call nothing back and write to none of their
    arguments. -/
def runtimeReaders : List W := [0x1636772615f6c72756e, 0x1766772615f6c72756e, 0x163696e61705f6c72756e, 0x17075645f6d656d, 0x16b6565705f6c72756e]

example : runtimeReaders = ["nurl_argc", "nurl_argv", "nurl_panic", "mem_dup", "nurl_peek"].map enc := by decide +kernel

/-- One of them, or a scalar instruction of the compiler's (`scalarPrimB`,
    `__runtime_reader`). -/
def runtimeReader (f : W) : Bool := runtimeReaders.containsK f || (scalarPrimB.anyK fun p => p.1 == wordOf f) ||
  vecPrimB (wordOf f) || (vecMemB.take 4).containsK (wordOf f)

/-- (AGORA-1644, the translator's `__plain_callee`) Is `f`, no function of
    the program's (`sm`: its summary), one that calls the program back only
    through the closures it is handed: a foreign one (`ffi`), or the
    library's whose summary finished its body, no generic's instance or one
    over numbers and `String`s alone? -/
def plainCalleeB (sm : Summary) (f : W) : Bool :=
  sm.val kFfi == some [49] || runtimeReader f ||
    (sm.val kBodyDone == some [49] &&
      ((instParts (wordOf f) []).drop 1).allK fun w => intTyB w || w == [83, 116, 114, 105, 110, 103])

example : [83, 116, 114, 105, 110, 103] = bytesOf "String" := by decide +kernel

/-- (the translator's `__left_out_nothru`) Does a call of `f`, one of
    `plainCalleeB`, with operands `ops`, change nothing through a borrow of
    the caller's: a foreign one whose declaration says it writes to none of
    its arguments (no `ffi_writes`), or one that moves no element's buffer
    (`ireallocs`) and is handed, at each parameter it changes, a buffer of
    the frame's own (`own`)? -/
def leftOutNoThruB (sm : Summary) (f : W) (own : W → Bool) (ops : List W) : Bool :=
  -- (a foreign one first: a program may declare one of any name)
  if sm.val kFfi == some [49] then (sm.val kFfiWrites).isNone
  else if runtimeReader f then true
  else (sm.val kIreallocs).isNone && (sm.val kThruP).isNone &&
    [kMutates, kReallocs, kDrops, kInout].allK fun key =>
      wordsBelow (sm.val key) ops.length &&
        (ops.zipIdx).allK fun e => !sumHasWord sm key e.2 || own e.1

/-- The interfaces of the closures among the operands `ops` of a call of one
    of `plainCalleeB`: the callees it may have through them. None where an
    operand's type is not read, or holds a closure deeper. -/
def leftOutSigmas (cl : CloTab) (fn : CoreFn) (views tv : List Nat) (ffi : Bool) : List W → List Nat → Option (List Nat)
  | [], cs => some cs
  | op :: ops, cs =>
    match vref op with
    | none => leftOutSigmas cl fn views tv ffi ops cs
    | some k =>
      if ffi || intTy (tyD fn.rvars k kEmpty) then leftOutSigmas cl fn views tv ffi ops cs
      else match vlOf cl fn.rvars views [] k tv with
        | some (.fn [σ] _) => leftOutSigmas cl fn views tv ffi ops (stubAdd cs σ)
        | some t => if tyHoldsClo t then none else leftOutSigmas cl fn views tv ffi ops cs
        | none => none

/-- A call of `f`, in a stub's body (`stubRv`): a function of the program
    is among the callees; a library call is classed as `__stub_rv` classes
    it. -/
def stubCall (tops : List (List W)) (names : List W) (f : W) (callees : List Nat) (thru : Bool)
    (own : Bool := false) : Option (List Nat × Bool) :=
  match indexOf names f with
  | some fi => some (stubAdd callees fi, thru)
  | none =>
    -- (AGORA-1298) a change of the frame's own buffer (`own`: `ownFreshCore`
    -- of each operand it changes, `stubChanged`) is `edit false` in the body:
    -- no change through a borrow, as the stub's `hasThru` must be the body's
    if stubThruB f then some (callees, if own then thru else true)
    else if stubNonThruB f then some (callees, thru)
    else
      let sm := sumOf tops f
      if sm.val kBodyDone == some [49] && (sm.val kMutates).isNone &&
          (sm.val kReallocs).isNone && (sm.val kIreallocs).isNone &&
          (sm.val kDrops).isNone && (sm.val kInout).isNone && (sm.val kThruP).isNone then
        some (callees, thru)
      else none

/-- The `Rc` module's file, and its share's name. -/
def kRcFile : W := 0x1756e2e63722f6474732f62696c647473
example : kRcFile = enc "stdlib/std/rc.nu" := by decide +kernel
def rcCloneB : List Nat := [114, 99, 95, 99, 108, 111, 110, 101, 95, 95]
example : rcCloneB = bytesOf "rc_clone__" := by decide +kernel

/-- (AGORA-2136, the translator's `__elt_read`) Does a function of the
    program's own name an element of a slice of numbers `{ T*, i64 }`
    (`v3/*`, `v3/#1`), which the term reads out of the model's memory
    (`sliceNumR`)? (A number out of a `Vec` or a `Slice` is any number.) -/
def eltReadB (cl : CloTab) (prog : List CoreFn) : Bool :=
  -- (only a function with a variable of such a type, which few have)
  prog.anyK fun f => !startsB f.file stdlibB && (f.vars.anyK fun v => numSliceW cl v.2.2.2) &&
    f.body.anyK fun l => l.anyK fun w => hasSlash w && match fieldRef w with
      | some (k, p) => eltPathB p && numSliceW cl (tyD f.rvars k kEmpty)
      | none => false

/-- (AGORA-1298, the translator's `__lib_nothru`) Does library function `fn`
    change nothing through a borrow: its summary finished its body, no
    element's buffer moves (no `ireallocs`), and every parameter it changes,
    reallocates, drops elements of or takes `inout` (`mutates`, `reallocs`,
    `drops`, `inout`) is a `String` or a `Vec` of numbers - a buffer whose
    elements hold none, which a body changes as its own (`edit false` of a
    fresh borrow of it, AGORA-1298), with no change inside an element? Or
    (AGORA-2136), changed only in place (`mutates`, `drops`), views of numbers,
    alone or beside numbers (`slice_put`'s): a number written over a number,
    which ends nothing (`Edit.numSet`, `MInv.sim`); a slice moves no buffer. The
    term does not show the write then, so not where a function of the program's
    own reads such a number as the model holds it (`CloTab.ner`). -/
def libNoThruB (cl : CloTab) (sm : Summary) (fn : CoreFn) : Bool :=
  -- (AGORA-1644) one more share of an `Rc`: what changes is the count, which
  -- A2 keeps (`cellClone`) and no body does
  (fn.file == kRcFile && startsW fn.name rcCloneB) ||
  sm.val kBodyDone == some [49] && (sm.val kThruP).isNone &&
    -- (AGORA-1187: an inner buffer moved only of raw text is no change)
    (match sm.val kIreallocs with
     | none => true
     | some cs => (wordsOf cs []).allK fun w => match digitsN w 0 with
       | some j => decide (j < fn.np) && tyD fn.rvars j kEmpty == kI8p
       | none => false) &&
    [kMutates, kReallocs, kDrops, kInout].allK fun key => match sm.val key with
      | none => true
      | some cs => (wordsOf cs []).allK fun w => match digitsN w 0 with
        | some j => decide (j < fn.np) &&
            (let t := tyD fn.rvars j kEmpty
             -- (AGORA-1187: or raw text, which no code changes through: what
             -- the summary names changed is what holds the view, `modeOf`)
             t == kString || t == kI8p || (prefixN vecTyB (wordOf t) && intTyB ((wordOf t).drop 6)) ||
             -- (AGORA-1644: or, taken `inout` and no more, numbers and views
             -- of numbers: nothing of its own to change through)
             (key == kInout && ((tyOf cl t).mapK numsViewsB).getD false) ||
             ((key == kMutates || key == kDrops) && ((tyOf cl t).mapK numsViewsB).getD false && !cl.ner))
        | none => false

/-- (AGORA-1351) Is the variable `o` given a value by an `assign`? -/
def assignedB (body : List (List W)) (o : W) : Bool :=
  body.anyK fun l => match l with
    | w0 :: w1 :: _ => w1 == o && w0 == kAssign
    | _ => false

/-- (AGORA-1351) Is a push into `o` a change through a borrow in the body a
    stub stands for (the translator's `__push_lent`): `o` a field of a
    struct, or a local bound to one, to a payload a match lends, to what a
    call lends, to a cursor over another binding (`rhsUse`'s `.borrow`, the
    same conditions), or (`d`) to a temporary of one of them? The stub's
    `hasThru` must be the body's (`C.Completes`). -/
def stubPushB (tops : List (List W)) (prog : List CoreFn) (cl : CloTab) (fn : CoreFn)
    (views : List Nat) : Nat → W → Bool
  | d, o =>
    -- (AGORA-1644: into a field of a struct of the frame's own, `pushAt`'s
    -- `own`, it is none)
    if hasSlash o then !((rootOf o).mapK (ownRootCore fn.np (sumOf tops fn.name) fn.rvars fn.body)).getD false else
    match vref o with
    | none => false
    | some k =>
      if k < fn.np then false else
      match fn.body.findK? (fun l => match l with | w0 :: w1 :: _ :: _ :: _ => w0 == kLet && w1 == o / 256 | _ => false) with
      | some (_ :: _ :: w2 :: w3 :: rest) =>
        if w2 == kCall then
          -- (a struct holding views of raw text it was handed is owned)
          prefixN vecAtB (wordOf w3) || prefixN boxGetB (wordOf w3) || prefixN arcGetB (wordOf w3) ||
            (borrowedB (sumOf tops w3) && !svrCalleeB tops prog w3)
        else if w2 != kPayload && w2 != kUse then false
        else if hasSlash w3 then true
        else match vref w3 with
        | none => false
        | some y =>
          if w2 == kPayload then
            (match rest with
             | [w4, w5] => !((w4 == kT || w4 == kF && isResultB (wordOf (tyD fn.rvars y kEmpty))) && w5 == kZero && fn.np ≤ y &&
                payloadTakenB prog tops cl.tyls fn.rvars fn.body k)
             | _ => false)
          else match lastVar fn.rvars y, lastVar fn.rvars k with
          | some (_, ky, fl0, ty0), some (_, kd, fld, _) =>
            match d with
            | d' + 1 => if fn.np ≤ y && ky == 2 then stubPushB tops prog cl fn views d' w3 else
                rest.isEmpty && cur y ky fl0 ty0 kd fld
            | 0 => rest.isEmpty && cur y ky fl0 ty0 kd fld
          | _, _ => false
      | _ => false
where
  /-- A cursor over `y`: a borrow of it. -/
  cur (y ky fl0 : Nat) (ty0 : W) (kd fld : Nat) : Bool :=
    let fy := if y < fn.np && sinkP (sumOf tops fn.name) y && !bitB fl0 1 && !bitB fl0 2 then fl0 + 4 else fl0
    kd == 1 && !intTy ty0 && ((bitB fld 0 && (ky == 0 || ky == 1) && !views.containsK y) ||
      (ky == 0 && bitB fy 1 && !bitB fy 2))

def stubRv (tops : List (List W)) (prog : List CoreFn) (names : List W) (cl : CloTab) (fn : CoreFn)
    (views : List Nat) (tv : List Nat) (rw : List W) (callees : List Nat) (thru : Bool) :
    Option (List Nat × Bool) :=
  match rw with
  | [] => none
  | k :: rest =>
    -- (`none`: a slot not yet given a value, no call and no change, as
    -- `__stub_rv` reads it)
    if k == kUse || k == kAgg || k == kScalar || k == kPayload || k == kClosure || k == kNone then
      some (callees, thru)
    else if k == kCallind then stubCallind cl fn views tv rest callees thru
    else if k == kCall then
      match rest with
      | f :: rest' =>
        let own := match stubChanged f (rest'.drop 1) with
          | [] => false
          | ch => ch.allK fun o => match vref o with
            | some v => ownFreshCore prog tops (startsB fn.name closureB) fn.np (sumOf tops fn.name) fn.rvars fn.body 3 v
            -- (AGORA-1644: a field, as `ownPlaceB`)
            | none => hasSlash o && ((rootOf o).mapK (ownRootCore fn.np (sumOf tops fn.name) fn.rvars fn.body)).getD false
        let r := match stubCall tops names f callees thru own with
          | some q => some q
          -- (AGORA-1644) one outside the program that calls it back through
          -- its closures alone: a completion runs it in place, and what it
          -- may change through a borrow is this body's change
          | none =>
            let sm := sumOf tops f
            if !plainCalleeB sm f then none
            else
              let ops := rest'.drop 1
              let ownB := fun (o : W) => match vref o with
                | some v => ownFreshCore prog tops (startsB fn.name closureB) fn.np (sumOf tops fn.name) fn.rvars fn.body 3 v
                | none => false
              (leftOutSigmas cl fn views tv (sm.val kFfi == some [49]) ops callees).mapK fun cs =>
                (cs, thru || !leftOutNoThruB sm f ownB ops)
        -- (AGORA-1351) a push into a borrow is a change through it
        if prefixN vecPushB (wordOf f) && (indexOf names f).isNone then
          match rest' with
          | _ :: o :: _ =>
            -- (into a borrow's variable given a value of its own somewhere,
            -- it depends on where: no guess)
            if stubPushB tops prog cl fn views 1 o then
              (if (vref o).isSome && assignedB fn.body o then none else r.mapK fun q => (q.1, true))
            else r
          | _ => r
        else r
      | [] => none
    else none

/-- A line a stub's scan passes over: no call, no change (`stubScan`). -/
def stubSkipW (w0 : W) : Bool :=
  w0 == kLine || w0 == kNop || w0 == kScope || w0 == kEnd || w0 == kIf || w0 == kElse ||
    w0 == kMatch || w0 == kArm || w0 == kLoop || w0 == kLoopcond || w0 == kForeach ||
    w0 == kBreak || w0 == kContinue || w0 == kDrop || w0 == kRet || w0 == kRetnx ||
    w0 == kDefer

/-- A `let` line of a stub's body (`stubScan`): a value of a destructor
    type calls its destructor. -/
def stubLet (tops : List (List W)) (prog : List CoreFn) (names : List W) (cl : CloTab) (fn : CoreFn)
    (views : List Nat) (tv : List Nat) (rest : List W) (callees : List Nat) (thru : Bool) :
    Option (List Nat × Bool) :=
  match rest with
  | vidW :: rv => do
    let vid ← natOf vidW
    let callees' ← match cl.dts.findK? (·.1 == tyD fn.rvars vid kEmpty) with
      | some (_, some df) => some (stubAdd callees df)
      | some (_, none) => none
      | none => some callees
    stubRv tops prog names cl fn views tv rv callees' thru
  | _ => none

/-- An `assign` line of a stub's body (`stubScan`). -/
def stubAssign (tops : List (List W)) (prog : List CoreFn) (names : List W) (cl : CloTab) (fn : CoreFn)
    (views : List Nat) (tv : List Nat) (rest : List W) (callees : List Nat) (thru : Bool) :
    Option (List Nat × Bool) :=
  match rest with
  | tgt :: rv =>
    -- (AGORA-1074) a global given anything but a number or a constant:
    -- a stub's signature cannot say what the global keeps, so the
    -- function gets none (`__fn_stub`)
    if startsB tgt globalB && !globalNumB fn rv then none
    else stubRv tops prog names cl fn views tv rv callees thru
  | _ => none

/-- One line of a stub's body: the callees and whether it changes through
    a borrow, so far (`stubScan`). -/
def stubLine (tops : List (List W)) (prog : List CoreFn) (names : List W) (cl : CloTab) (fn : CoreFn)
    (views : List Nat) (tv : List Nat) (l : List W) (callees : List Nat) (thru : Bool) :
    Option (List Nat × Bool) :=
  match l with
  | [] => some (callees, thru)
  | w0 :: rest =>
    if stubSkipW w0 then some (callees, thru)
    else if w0 == kLet then stubLet tops prog names cl fn views tv rest callees thru
    else if w0 == kAssign then stubAssign tops prog names cl fn views tv rest callees thru
    else if w0 == kEval then stubRv tops prog names cl fn views tv rest callees thru
    else none

def stubScan (tops : List (List W)) (prog : List CoreFn) (names : List W) (cl : CloTab) (fn : CoreFn)
    (views : List Nat) (tv : List Nat) : List (List W) → List Nat → Bool → Option (List Nat × Bool)
  | [], callees, thru => some (callees, thru)
  | l :: ls, callees, thru =>
    match stubLine tops prog names cl fn views tv l callees thru with
    | some (c2, t2) => stubScan tops prog names cl fn views tv ls c2 t2
    | none => none

/-- (AGORA-1303, the translator's `__clo_param_sigma`) The interfaces of
    the parameters (`0 … np-1`) whose type is a closure of class `any` and
    nothing around it, which the function keeps nowhere (`kept`), each once,
    in parameter order. -/
def stubSigmas (cl : CloTab) (rvars : VTab) (kept : Nat → Bool) (np : Nat) : List Nat :=
  (List.range np).foldlK (fun acc j =>
    match tyOf cl (tyD rvars j kEmpty) with
    | some (.fn [σ] .any) => if kept j || acc.containsK σ then acc else acc ++ [σ]
    | _ => acc) []

/-- The standard library's `Vec` module (`stdlib/core/vec.nu`). -/
def kVecFile : W := 0x1756e2e6365762f65726f632f62696c647473
example : kVecFile = enc "stdlib/core/vec.nu" := by decide +kernel

/-- (AGORA-1304) Does a value of this type hold a cell share anywhere (the
    translator's `(.cell` in its text): a cell, or one inside a `Vec`, a
    slice, a struct, an enum, a share, a lock, a destructor type or a
    recursive type; a closure's type names none. -/

def tyHoldsCell : Ty → Bool
  | .cell _ => true
  | .vec t => tyHoldsCell t
  | .slice t => tyHoldsCell t
  | .prod a b => tyHoldsCell a || tyHoldsCell b
  | .sum a b => tyHoldsCell a || tyHoldsCell b
  | .arc t => tyHoldsCell t
  | .lk t => t == .int || tyHoldsCell t
  | .dtor _ t => tyHoldsCell t
  | .rguard t => tyHoldsCell t
  | .mus a b => tyHoldsCell a || tyHoldsCell b
  | .mup a b => tyHoldsCell a || tyHoldsCell b
  | .fn _ _ => false
  | .int => false
  | .rv => false

/-- (AGORA-1187, the translator's `__rptr_lends`) The parameters a stub's
    raw text points into: a library function handing back raw text that
    nurlc marks pointing into parameters (`retptr`, each a parameter's
    index, one at least, none past them), aliasing none on every call (no
    `ret_alias`, no `retdyn`), each of a type a view may point into
    (`ptrLendTyB`). None otherwise. -/
def rptrLends (cl : CloTab) (sm : Summary) (fn : CoreFn) : List Nat :=
  if fn.ret != kI8p || (sm.val kRetAlias).isSome || sm.val kRetdyn == some [49] ||
      (sm.val kRetptr).isNone || !wordsBelow (sm.val kRetptr) fn.np then []
  else
    let js := (List.range fn.np).filterK (numIn (sm.val kRetptr))
    if js.allK (fun j => match tyOf cl (tyD fn.rvars j kEmpty) with
        | some t => ptrLendTyB t
        | none => false) then js else []

/-- (AGORA-1299, the translator's `__box_unvalued`) Is `f` the standard
    library's `box_null` or `box_zero`: a null Box, or one whose value is
    zero bytes? No node of one value of its type stands for it, which a
    `Box` is taken for (`B.box_new_refines`): it gets no stub, so a call of
    it is refused, not assumed. -/
def boxUnvaluedB (f : W) : Bool := prefixN boxNullB (wordOf f) || prefixN boxZeroB (wordOf f)

/-- (a summary's `syncd`) The parameters changed only through a handle that
    locks for itself. -/
def kSyncd : List Nat := [115, 121, 110, 99, 100]
example : kSyncd = bytesOf "syncd" := by decide +kernel

/-- The standard library's `Arc` module (`stdlib/std/arc.nu`). -/
def kArcFile : W := 0x1756e2e6372612f6474732f62696c647473
example : kArcFile = enc "stdlib/std/arc.nu" := by decide +kernel

/-- (AGORA-1674) Does a value of this type hold a share threads have in
    common (the translator's `(.lk ` or `(.arc ` in its text)? -/
def tyHoldsLk : Ty → Bool
  | .lk _ => true
  | .cell t => tyHoldsLk t
  | .vec t => tyHoldsLk t
  | .slice t => tyHoldsLk t
  | .prod a b => tyHoldsLk a || tyHoldsLk b
  | .sum a b => tyHoldsLk a || tyHoldsLk b
  | .arc _ => true
  | .dtor _ t => tyHoldsLk t
  | .rguard t => tyHoldsLk t
  | .mus a b => tyHoldsLk a || tyHoldsLk b
  | .mup a b => tyHoldsLk a || tyHoldsLk b
  | .fn _ _ => false
  | .int => false
  | .rv => false

/-- (AGORA-1674, the translator's `__share_lent`) Is the value of word `op`
    lent by a call out of a handle whose contents threads share (`.lk`: an
    `Arc`'s payload), through bindings and matches? -/
def shareLentB (tops : List (List W)) (cl : CloTab) (fn : CoreFn) : Nat → W → Bool
  -- (too long a way to follow: not known, so yes)
  | 0, _ => true
  | d + 1, op => match rootOf op with
    | none => false
    -- (what a closure captured, its maker knows)
    | some k => (lastVar fn.rvars k).mapK (·.2.1) == some 3 || fn.body.anyK fun l => match l with
      -- (an element a loop goes over)
      | [w0, w1, x] => w0 == kForeach && idOf w1 == some k && shareLentB tops cl fn d x
      -- (bound, or given a value later: a join's arms, a `=`)
      | w0 :: w1 :: h :: x :: more =>
          ((w0 == kLet && idOf w1 == some k) || (w0 == kAssign && rootOf w1 == some k)) &&
          ((h == kAgg && (more.drop 1).anyK fun a => shareLentB tops cl fn d a) ||
           ((h == kUse || h == kPayload) && shareLentB tops cl fn d x) ||
           (h == kCall && callLendsB (sumOf tops x) && (more.drop 1).anyK fun a =>
              match rootOf a with
              | some r => ((tyOf cl (tyD fn.rvars r kEmpty)).mapK tyHoldsLk).getD false ||
                  shareLentB tops cl fn d a
              | none => false))
      | _ => false

/-- A closure type's name without the key of its interface (`__cu_of_ty`). -/
def cloKeyB (cs : List Nat) : List Nat :=
  if prefixN stakeB cs then cs.drop 10
  else if prefixN sendB cs || prefixN takeB cs || prefixN [108, 101, 110, 116, 58] cs then cs.drop 5
  else cs

/-- (AGORA-1674, the translator's `__clo_lit_of`) The code of the closure
    variable `k` holds, where it is bound to a literal of the same function,
    through bindings, and never assigned. -/
def cloLitOf (fn : CoreFn) : Nat → Nat → Option W
  | 0, _ => none
  | d + 1, k =>
    if fn.body.anyK (fun l => match l with
        | w0 :: w1 :: _ => w0 == kAssign && rootOf w1 == some k
        | _ => false) then none
    else match fn.body.findK? (fun l => match l with
        | w0 :: w1 :: _ :: _ :: _ => w0 == kLet && idOf w1 == some k
        | _ => false) with
      | some (_ :: _ :: h :: x :: _) =>
        if h == kClosure then some x
        else if h == kUse then (vref x).bind (cloLitOf fn d)
        else none
      | _ => none

/-- (AGORA-1674, the translator's `__clo_changes`) Does a code of closure type
    `cs` change its parameter `j`, but for what it changes through a handle
    that locks for itself (a send on a channel the parameter holds)? With
    `code`, only that code is asked. -/
def cloChangesB (tops : List (List W)) (prog : List CoreFn) (cl : CloTab) (cs : List Nat) (j : Nat) (code : Option W) : Bool :=
  cl.cc.anyK fun e => wordOf e.2 == cs && (code.mapK (· == e.1)).getD true &&
    (let sm := sumOf tops e.1
     -- (`syncd` in safe code only: an `unsafe` one's `arc_set` says it too)
     codeBits sm j != 0 && !(sumHasWord sm kSyncd j &&
       prog.anyK fun f => f.name == e.1 && (natOf f.flags).any (· % 2 == 0)))

/-- (AGORA-2264, the translator's `__code_keeps_part`) Does closure code `fn`
    leave in what its parameter `h` is handed a view of a part of it (`vkeeps`,
    a word `h>.^v`), which no pair of parameters says, nor its type's
    interface? Not where `h`'s type holds no view: what it is given is a
    copy. -/
def codeKeepsPartB (cl : CloTab) (sm : Summary) (fn : CoreFn) : Bool :=
  match sm.val kVkeeps with
  | some (58 :: rest) => (wordsOf rest []).anyK fun w =>
    let (h, d, r) := digitsSplit w 0 0
    d != 0 && match r with
      | 62 :: r1 =>
        let r2 := match r1 with
          | 37 :: r3 => r3
          | _ => r1
        let (_, d2, r4) := digitsSplit r2 0 0
        (d2 == 0 || !r4.isEmpty) &&
          match (paramIds fn)[h]?.bind fun k => tyOf cl (tyD fn.rvars k kEmpty) with
          | some t => t.holdsView
          | none => true
      | _ => false
  | _ => false

/-- (AGORA-1674, the translator's `__stub_share_changed`) Does a function of
    the program's own call a closure whose type's codes change their
    parameter with what a shared handle lends? A2 changes a share's contents
    under its lock only, so no body that meets the signature does this. -/
def shareChangedB (tops : List (List W)) (prog : List CoreFn) (cl : CloTab) (fn : CoreFn) : Bool :=
  !startsB fn.file stdlibB && fn.body.anyK fun l =>
    let rest := match l with
      | _ :: h1 :: r1 => if h1 == kCallind then r1 else match r1 with
        | h2 :: r2 => if h2 == kCallind then r2 else []
        | [] => []
      | _ => []
    match rest with
    | _ :: g :: args => match rootOf g with
      | some k =>
        let cs := cloKeyB (wordOf (tyD fn.rvars k kEmpty))
        let ads := cloAddrsB cs
        (idxFrom 0 args).anyK fun e => (cloChangesB tops prog cl cs e.1 (cloLitOf fn 8 k) || ads.getD (e.1 + 1) false) &&
          shareLentB tops cl fn 8 e.2
      | none => false
    | _ => false

/-- (AGORA-1644) A `main` whose program holds functions with no term: its
    body is the one statement `open`, in the place of all the core IR shows
    of it (the translator's `reach_open`). -/
def openFnB (fn : CoreFn) : Bool := match fn.body with
  | [[w]] => w == kOpen
  | [[w, t]] => w == kOpen && t == kThreads
  | _ => false

/-- (AGORA-1644) …and one of whose functions with no term can start a
    thread: `open threads`. -/
def openThrB (fn : CoreFn) : Bool := match fn.body with
  | [[w, t]] => w == kOpen && t == kThreads
  | _ => false

/-- (AGORA-1644) Its stub, an open one (`C.CompletesOpen`): nothing is said
    of its body, not even whom it calls. -/
def openStub : Fn :=
  { params := [], resTy := .int, resOwn := false, lends := [], rholds := [], outHolds := [],
    body := .seq .panic .panic, nvars := 0 }

/-- Build a stub `Fn` for an assumed function (AGORA-1036): its signature
    from `fn`/`v`/`sum` (without requiring local variable types to be in the
    subset), and a body `.seq s .panic` whose `Stmt.calls` and `Stmt.hasThru`
    match the real body's. -/
def fnStubElab (tops : List (List W)) (prog : List CoreFn) (cl : CloTab) (fn : CoreFn) (tv : List Nat := []) :
    Option (Fn × List (Nat × Nat)) := do
  let fn := fn.nf
  -- (AGORA-1644) `main`, which alone may be open: nothing calls it
  if openFnB fn then return ← if fn.np == 0 && fn.name == kMain then some (openStub, []) else none
  -- (AGORA-1299) a null or zeroed Box: no stub (`boxUnvaluedB`)
  if boxUnvaluedB fn.name then none
  if textWrittenB tops fn.name then none
  if shareWrittenB tops fn.name then none
  -- (AGORA-1091) a raw-text parameter the function keeps (`keeps`, not a
  -- `sink`): a stub's signature cannot say what it keeps (`__fn_stub`)
  let sk := sumOf tops fn.name
  if (List.range fn.np).anyK (fun j => tyD fn.rvars j kEmpty == kI8p && sumHasWord sk kKeeps j &&
      !sumHasWord sk kSink j && !svrKeepB sk j) then none
  -- (AGORA-1644: nor a slice's)
  if (List.range fn.np).anyK (fun j => keptViewB sk fn j && !svrKeepB sk j) then none
  -- (AGORA-1738) what an `Arc` shares, changed in place: A2's payload is
  -- frozen (`__fn_stub`); not, in safe code, through a handle in it that
  -- locks for itself (an `unsafe` function's `arc_set` says `syncd` too), nor
  -- where the Arc module's own release takes a share over
  if (paramIds fn).zipIdx.anyK (fun e => changedB sk e.2 && !(sumHasWord sk kSyncd e.2 && (natOf fn.flags).any (· % 2 == 0)) &&
      !(fn.file == kArcFile && (sinkP sk e.2 || bitB (baseFlags fn.rvars e.1) 2)) &&
      match tyOf cl (tyD fn.rvars e.1 kEmpty) with | some (.arc _) => true | _ => false) then none
  -- (AGORA-2264) what a slice views, changed or released through it: the
  -- slice is a view (`.inp`, frozen), so no body that meets the signature
  -- does it, and the caller would keep what it ends (`__fn_stub`)
  if (paramIds fn).zipIdx.anyK (fun e => changedB sk e.2 &&
      match tyOf cl (tyD fn.rvars e.1 kEmpty) with | some (.slice t) => !numsOnlyB t | _ => false) then none
  -- (AGORA-1573: the slices of numbers it owns, `sliceOwned`)
  let lets := letLines fn.body
  let slo := headNF (slicesOf cl prog tops fn lets)
  -- (AGORA-1573: a slice of numbers of its own handed back, which has no
  -- A2 type but that)
  let rt ← match tyOf cl fn.ret with
    | some t => some t
    -- (AGORA-1625: or one lent on every call, a view)
    | none => (if ownSliceCall cl prog tops fn.name then some (Ty.vec .int) else
        if sliceLendB cl (sumOf tops fn.name) fn || (dcSliceB cl fn && dynCellB cl (sumOf tops fn.name) fn)
          then some (.slice .int) else none)
  let own ← match rt with
    | .int => some false
    | .dtor _ _ => none
    | _ => some true
  let slice := match rt with
    | .slice _ => true
    | _ => false
  let sm : Summary := headNF (sumOf tops fn.name)
  -- (AGORA-1197) per call, an owned answer handing over storage: not translated
  -- (AGORA-1284) unless nothing ties the result to a parameter: owned
  -- (AGORA-2030) or it answers through an owner cell its caller hands it
  let dc := dynCellB cl sm fn
  if !dc && sm.val kRetdyn == some [49] && (sm.val kRetost).isSome && (!dynOwnedB sm || borrowedB sm) then none
  -- (AGORA-1270) raw text that views nothing the function was handed
  -- (`ret_unowned=1`, no `rviews`): static or global text, a view that
  -- depends on no binding (`__static_view`), lending nothing
  let stat := fn.ret == kI8p && staticViewB sm
  -- (AGORA-1187) raw text pointing into the parameters nurlc names
  -- (`retptr`): a view of each one, its handle, buffer and insides alike
  -- (`rptrLends`), where the summary names no view and the body hands back
  -- more than literals
  let rvNone := match sm.val kRviews with
    | some v => v == [58] || v.isEmpty
    | none => true
  let rpl := if borrowedB sm && !stat && rvNone && !litOnlyB fn.rvars fn.body then rptrLends cl sm fn else []
  if borrowedB sm && !stat && rpl.isEmpty && (svrKs sm fn).isEmpty && !lentSliceB sm fn then none
  -- (AGORA-1193) a slice handed back is assumed only as nurlc marks it
  -- lent (`lentSig`): a borrow of the parameters `lkind` names
  let (own, lends) ← if rpl.isEmpty then (lentSig sm fn own slice (numsProdB rt) dc).mapK (fun q =>
      if q.2.isEmpty || rawLentB sm fn || textCellB sm fn then q else (q.1, elemLends1 cl fn rt q.2))
    else pure (false, rpl.flatMap fun j => [(j, Kind.view), (j, .self), (j, .inner)])
  if stat && !lends.isEmpty then none
  let (rt, own) := if stat || !rpl.isEmpty || (!own && (rawLentB sm fn || textCellB sm fn)) then (Ty.slice .int, false) else (rt, own)
  if (slice || dc) && own then none
  let lends := if dc then lends ++ [(fn.np, Kind.inner)] else lends
  let views := headNF <| viewVars fn.rvars fn.body (fun f => staticViewB (sumOf tops f) || vcopyCalleeB tops prog cl f || rawLentCalleeB tops prog f || vecAtNumB tops cl f) (fn.body.length + 1)
    (viewParamsOf cl sm fn (cloArgsN cl fn.name) ++ statCapsOf cl.sc fn.name) (statAt prog cl)
  let lh := headNF <| lentHolds tops fn.rvars fn.body (fn.body.length + 1) []
  let c : Ctx := ⟨fn.np, fn.rvars, prog, sm, fn.body, views, headNF (eachIds fn.body), headNF (viewEdges fn.body fn.rvars views lh (fun f => vcopyCalleeB tops prog cl f || svrCalleeB tops prog f) (plainB cl.tyls 8)), cl,
    fn.np, none, tops, [], [], [], !own, lh, headNF (lentEdges tops fn.rvars lh fn.body), [], [], false, [], [], false, false, [], false, [], false, [], [], []⟩
  let c := { c with mv := headNF (mvOf { c with dc := dc } fn.body), slo := slo, dc := dc,
                      rslot := if dc then fn.np + 1 else fn.np }
  if (List.range fn.np).anyK (fun j => (cl.dtorF (tyD fn.rvars j kEmpty)).isSome &&
      (bitB (c.flags j) 1 || bitB (c.flags j) 2)) then none
  -- (AGORA-1187) a closure's code: the signature its body would have
  -- (`cloSigElab`), what its `inout` parameters are left holding its
  -- type's union past the environment (`__fn_stub`)
  let (params, oh) ← if startsB fn.name closureB then do
      -- (AGORA-2264: as of a function below)
      if codeKeepsPartB cl sm fn then none
      let g ← cloSigElab c fn
      pure (g.params, g.outHolds)
    else do
      -- (AGORA-1187) a slice parameter of numbers it only reads, a view
      -- (`sliceParamOkB`), as the translator's stub takes it (`t.slp`)
      let slp := (sliceParams cl fn).filterK (sliceParamOkB cl sm fn)
      let params ← (List.range fn.np).mapM fun j =>
        (if slp.containsK j then some (.slice .int) else if slo.containsK j then some (.vec .int)
        else vlOf cl fn.rvars views [] j).mapK (modeOf cl sm fn views j, ·)
      -- (AGORA-1644) a stub says all its summary says of what the caller is
      -- left with: a view left in a parameter that the signature does not
      -- name, or a closure handed back that changes what the function was
      -- handed, is a premise no real body meets (`__fn_stub`)
      if !keepsSaid sm params (outHoldsOf sm params 0) || (sm.val kRetclomut).isSome then none
      -- (AGORA-1678) `ireallocs` alone: a buffer reached from the parameter,
      -- its own through another name of it, may move. A checked body shows
      -- which; a stub says the most, `.drop`
      let params := params.mapK fun p => match p.1 with
        | .inout .dropIn => (.inout .drop, p.2)
        | _ => p
      let params ← if dc then (dcTy cl fn).mapK fun t => params ++ [(.inout .replace, .sum .int t)] else some params
      pure (params, outHoldsOf sm params 0)
  -- (AGORA-1674) what a shared handle lends, handed to a closure that
  -- changes it: no body that meets the signature does this
  if shareChangedB tops prog cl fn then none
  -- (AGORA-1187) a library function that can be handed a closure: its body
  -- calls it, which a stub, its statements left out, does not name, so no
  -- real body would complete it (`Completes`: the same calls). Left out,
  -- as the translator's `__fn_stub` leaves it.
  -- (AGORA-1303) …but a closure handed as a parameter of its own that the
  -- function only runs (`invoke_only`: nurlc verified it keeps it nowhere;
  -- and no `keeps`, `stores`, `escapes` or `sink` of it): the stub names its interface `σ` as a call (`stubSigmas`), as the
  -- translator's `__fn_stub`. A real body runs it in place, inlined through
  -- the library functions it hands it to, and calls `σ`; one that never
  -- runs it completes the stub by a call on a path it never takes.
  let keptB : Nat → Bool := fun j => !sumHasWord sm kInvokeOnly j || sumHasWord sm kKeeps j ||
    sumHasWord sm kStores j || sumHasWord sm kEscapes j || sumHasWord sm kSink j
  let sigmas := if startsB fn.file stdlibB then stubSigmas cl fn.rvars keptB fn.np else []
  if startsB fn.file stdlibB && (List.range fn.np).anyK (fun j =>
      match tyOf cl (tyD fn.rvars j kEmpty) with
      | some (.fn [_] .any) => keptB j
      | some t => tyHoldsClo t
      | none => false) then none
  if startsB fn.file stdlibB && params.anyK (fun p => tyHoldsClo p.2 &&
      !(match p.2 with | .fn [_] .any => true | _ => false)) then none
  -- (AGORA-1304) a result lent from a parameter that holds a cell share: a
  -- view of the state the library changes in place through any share, or
  -- of the share, which a stub's signature cannot tell apart. Left out, as
  -- the translator's `__fn_stub` leaves it.
  -- (AGORA-1187) …but the standard library's element read of a `Vec` of
  -- shares (`vec_get__T` of stdlib/core/vec.nu, its parameter 0 of type
  -- `.vec (.cell .int)`; `vec_at` is an intrinsic): its result lends an
  -- element, the share itself (the translator's `__share_elem_read`)
  let shareElem : Bool := fn.file == kVecFile && prefixN vecGetB (wordOf fn.name) &&
    (match tyOf cl (tyD fn.rvars 0 kEmpty) with
      | some (.vec (.cell .int)) | some (.vec (.lk .int)) => true
      | _ => false)
  if lends.anyK (fun l => !(l.1 == 0 && shareElem) &&
      ((tyOf cl (tyD fn.rvars l.1 kEmpty)).mapK tyHoldsCell).getD false) then none
  let names := prog.mapK (·.name)
  -- (AGORA-2038: a closure it only calls, its code)
  let dv := if cl.tys.isEmpty then [] else directVals prog cl.tk fn.body (letLines fn.body)
  let (callees, thru0) ← stubScan tops prog names cl fn views tv (directCalls dv fn.body) [] false
  -- (AGORA-1187) a library function taken in as a stub (`progOfS`): its
  -- statements are left out, so what it changes is read off its summary,
  -- as a call of it is classed (`stubRv`): through a borrow unless its body
  -- was summarised whole and what it changes is its own `String`s and
  -- `Vec`s of numbers (`libNoThruB`, AGORA-1298; `__fn_stub`)
  -- (AGORA-1303) the interfaces of the closures it is handed, after the
  -- calls its statements make
  let callees := sigmas.foldlK (fun acc g => if acc.containsK g then acc else acc ++ [g]) callees
  -- (AGORA-1830) the result views a parameter, or holds a view of one, and no
  -- word the signature is made of says so (`rlend`, nurlc's own answer): the
  -- caller would keep it past the parameter's end
  if (sm.val kRlend).isSome then none
  -- (AGORA-1830: or as nurlc says of it, whatever its statements show)
  let thru := (sm.val kThruP).isSome || (if startsB fn.file stdlibB then !libNoThruB cl sm fn else thru0)
  let s0 : Stmt := if thru then .edit true 0 (.trunc (.lit 0)) else .skip
  let s := callees.foldrK (fun g acc =>
    match acc with
    | .skip => .letcall 0 g [] .skip
    | _ => .seq (.letcall 0 g [] .skip) acc) s0
  let rh := lends ++ retHolds sm params rt ++ svrHolds sm fn rt
  let rh := freeHolds own rt (if own && rh.isEmpty then lkHolds sm fn rt else rh)
  -- (AGORA-1664, the translator's `__may_lend`) an owned result that lends
  -- and holds nothing, where the summary says it may lend a parameter, or
  -- that it is a borrow of something else (`ret_borrow=1`): what a caller
  -- keeps of it the term would not see, so no stub says it
  if own && rh.isEmpty && !numsProdB rt && (!(mayLend sm fn).isEmpty || sm.val kRetBorrow == some [49]) then none
  pure ({ params := params, resTy := rt, resOwn := own, lends := lends,
          rholds := rh,
          outHolds := oh, body := .seq s .panic, nvars := 0 }, [])

/-- Drop exactly `n` elements, or fail if there are fewer. -/
def dropN {α : Type} : Nat → List α → Option (List α)
  | 0, l => some l
  | _ + 1, [] => none
  | n + 1, _ :: l => dropN n l

/-- `n` variants, each a name, a payload count and that many payloads,
    and nothing after them. -/
def variantsOk : Nat → List W → Bool
  | 0, l => l.isEmpty
  | n + 1, _ :: np :: rest => match natOf np with
    | some k => match dropN k rest with
      | some r => variantsOk n r
      | none => false
    | none => false
  | _ + 1, _ => false

/-- After the fields: nothing, or `V n` and `n` variants. -/
def afterFieldsOk : List W → Bool
  | [] => true
  | kVV :: nv :: rest => match natOf nv with
    | some k => variantsOk k rest
    | none => false
  | _ => false

/-- `F n`, `n` name–type pairs, then `afterFieldsOk`. -/
def fieldsOk : List W → Bool
  | kF :: nf :: rest => match natOf nf with
    | some k => match dropN (2 * k) rest with
      | some r => afterFieldsOk r
      | none => false
    | none => false
  | _ => false

/-- A `ty` line the reader accepts (`__cr_ty`): name, class, drops and
    base, then either `A n` and exactly `n` type arguments or nothing, then
    the fields and the variants, and no column after them. The reader finds
    the fields at the first column `F`, so no column before them is `F`.
    (A `d` in the drops makes the type a destructor type: `dOnlyOf`.) -/
def tyOk : List W → Bool
  | kTy :: name :: cls :: drops :: base :: rest =>
    ![name, cls, drops, base].containsK kF &&
    match rest with
    | kA :: na :: more => match natOf na with
      | some k => match dropN k more with
        | some r => !(more.take k).containsK kF && fieldsOk r
        | none => false
      | none => false
    | _ => fieldsOk rest
  | _ => false

/-- The top-level lines the reader would refuse (a `sum` line without its
    function, a `ty` line of another shape) are outside the subset. So is
    an `init` line (AGORA-1068), a global set at start, whose initialiser
    the entry point calls before `main`, but where the declarations are part
    of what is built (`gl`, AGORA-1639: `elabIRG`). -/
def topLineOk (gl : Bool) (l : List W) : Bool :=
  match l with
  | [kSum] => false
  | kTy :: _ => tyOk l
  | [kInit, _, _, _] => gl
  | kInit :: _ => false
  | _ => true

def topOk (gl : Bool) (tops : List (List W)) : Bool := tops.allK (topLineOk gl)

/-- A byte of a name (`[A-Za-z0-9_]`). -/
def identB (c : Nat) : Bool :=
  (48 ≤ c && c ≤ 57) || (65 ≤ c && c ≤ 90) || (97 ≤ c && c ≤ 122) || c == 95

/-- The destructor type a function `drop__X` of the program's is for
    (`__emit`: `%X`), as bytes. Stricter than the translator, which takes
    any name: `X` a name (`identB`, not empty), and `%X` a struct's name
    (`structNameB`) other than `%String`. So the translator's set of
    destructor types holds no name another rule of `__lean_ty` takes first,
    and its `__is_dtor`, which asks `t` and `%t`, answers on every type
    `tyOf` takes as `CloTab.dtorF` does: only a number type's name is a
    name, and `%` and a number's name is no struct's. -/
def dtorKeyB (name : W) : Option (List Nat) :=
  let x := (wordOf name).drop 6
  let k := 37 :: x
  if !x.isEmpty && x.allK identB && structNameB k && k != stringTyB then some k else none

/-- The program's destructor types (`__emit`'s `dtor`), each with its
    destructor's index among the program's functions (`__dtor_f`): one for
    each `drop__X` of the program (a name `dtorKeyB` refuses refuses the
    program). The translator adds every type whose `ty` line's drops say
    `d` (`dOnlyOf`, step 9). -/
def dtorsOf : List (Nat × CoreFn) → Option (List (W × Option Nat))
  | [] => some []
  | (i, f) :: r => do
    let rest ← dtorsOf r
    if startsB f.name dropB then
      let k ← dtorKeyB f.name
      pure ((encB k, some i) :: rest)
    else pure rest

/-- Do a `ty` line's drops say `d` or `k` (the bytes 100, 107)?  One pass
    over the bytes, each compared as a number (`Nat.beq`, which the kernel
    computes at once: `List.contains` unfolds a decidable equality a byte,
    and asking it twice walks the bytes twice). -/
def dkB : List Nat → Bool
  | [] => false
  | c :: cs => Nat.beq c 100 || Nat.beq c 107 || dkB cs

/-- Do they say `k`? -/
def kB : List Nat → Bool
  | [] => false
  | c :: cs => Nat.beq c 107 || kB cs

example : dkB (bytesOf "1-d----") ∧ dkB (bytesOf "1c----k") ∧ !dkB (bytesOf "1c-ht--") ∧
    kB (bytesOf "1cd---k") ∧ !kB (bytesOf "1-d----") := by decide +kernel

/-- A `ty` line's name, where its drops say `d` (dropping a value runs
    code of the program's own) or `k` (AGORA-1068: the type is a handle of
    the program's own with a copy, share, trace or crossing hook, which the
    compiler calls where a value is copied, traced or sent and the IR shows
    no call). Either way a value of the type runs code at places the term
    must know of. -/
def dName (l : List W) : Option W :=
  match l with
  | kTy :: name :: _ :: drops :: _ =>
    -- (AGORA-1304: a library handle's state, `s`, is a cell share, its
    -- destructor the library's alone: `__mod_base_x` marks it no destructor)
    match dkB (wordOf drops) && !libStateDropsB (wordOf drops) && !opaqueDropsB (wordOf drops) with
    | true => some name
    | false => none
  | _ => none

/-- A `ty` line's name, where its drops say `k`. -/
def kName (l : List W) : Option W :=
  match l with
  | kTy :: name :: _ :: drops :: _ =>
    match kB (wordOf drops) with
    | true => some name
    | false => none
  | _ => none

/-- A byte of a destructor-only type's name: a name's, or `.`, which
    joins a qualified name (an interface's `%dyn.NetTransport`, whose drops
    say `d`; the translator takes any name). No type `tyOf` takes without
    its `%` holds a `.`, so `__is_dtor`'s `%t` still meets none. -/
def dNameB (c : Nat) : Bool := identB c || c == 46

/-- A name of `%` and a name (dotted parts allowed), a struct's of the
    subset other than `%String`. -/
def dNameOk (name : W) : Bool :=
  let cs := wordOf name
  let x := cs.drop 1
  !x.isEmpty && x.allK dNameB && structNameB cs && cs != stringTyB

example : dNameOk (enc "%dyn.NetTransport") = true ∧ dNameOk (enc "%RawBlock") = true ∧
    dNameOk (enc "%String") = false ∧ dNameOk (enc "%i64") = false ∧
    dNameOk (enc "%a b") = false := by decide +kernel

/-- (step 9) The other types the translator takes for destructor types
    (`__emit`'s `dtor`): each type whose `ty` line's drops say `d` and that
    has no `drop__` of the program's (a library's: `%RawBlock`,
    `%MutexImpl`, …, which `stdlib/std/channel.nu` brings), and each whose
    drops say `k` (a handle of the program's own with a hook the compiler
    calls at no call of the IR, AGORA-1068), with none for its destructor. A value of one is refused wherever `tyR` meets it, as
    the translator refuses it ("with a destructor A2's translation does not
    see"); the line itself is not. Stricter (none refuses the program): the
    name is `%` and a name (`dNameB`, not empty), a struct's name
    (`structNameB`) other than `%String`, so `__is_dtor`'s `%t` meets no
    type `tyOf` takes without its `%` (a number's). It reads every top
    line in the same pass as `topOk` (none where `topOk` is false: so
    `elabLT` makes one pass over them, not two). They follow the
    program's own in the table, so a type with both a `drop__` and a `d`
    is the program's (`CloTab.dtorF` reads the first). One pass, no
    accumulator: a fold whose accumulator is read twice a step costs the
    kernel ≈ 4× (it reduces the unevaluated accumulator again). -/
def dOnlyOf (gl : Bool) : List (List W) → Option (List (W × Option Nat))
  | [] => some []
  | l :: ls =>
    -- (`topOk`'s check of the line, in the same pass)
    if !topLineOk gl l then none
    else match dName l with
      | some name => if dNameOk name then (dOnlyOf gl ls).mapK ((name, none) :: ·) else none
      | none => dOnlyOf gl ls

/-- The one pass refuses every program `topOk` refuses: `elabLT` reads no
    top line `topOk` would not. -/
theorem dOnlyOf_topOk (gl : Bool) : ∀ tops : List (List W), (dOnlyOf gl tops).isSome = true → topOk gl tops = true
  | [], _ => rfl
  | l :: ls, h => by
    unfold dOnlyOf at h
    simp only [topOk, List.allK_eq, List.all_cons, Bool.and_eq_true]
    by_cases hl : topLineOk gl l = true
    · simp only [hl, Bool.not_true] at h
      have ih := dOnlyOf_topOk gl ls
      rw [topOk, List.allK_eq] at ih
      refine ⟨hl, ih ?_⟩
      split at h
      · rename_i name _
        cases hn : dNameOk name <;> simp only [hn] at h
        · simp at h
        · cases hd : dOnlyOf gl ls <;> simp_all [Option.mapK]
      · exact h
    · simp [hl] at h

/-- Each id below the next one's: every variable has one `v` line, in id
    order. -/
def idsAbove (prev : Nat) : List (Nat × Nat × Nat × W) → Bool
  | [] => true
  | a :: r => decide (prev < a.1) && idsAbove a.1 r

def idsInc : List (Nat × Nat × Nat × W) → Bool
  | [] => true
  | a :: r => idsAbove a.1 r

/-- A closure type's argument may be a struct of the subset (its `ty` line
    read as a variable's type is): one of the program's own holding raw text
    holds a view (AGORA-1101), one the standard library defines holding raw
    text is refused, and so is a struct with no `ty` line. -/
example : cloTysB (strs [["ty", "%P", "1", "0-----", "P", "A", "0", "F", "2", "x", "i64", "y", "i64", "V", "0"]]) []
      (bytesOf "{ i64 (i8*, %P)*, i8* }") = some [.int, .prod .int .int] ∧
    cloTysB (strs [["ty", "%Q", "1", "0-----", "Q", "A", "0", "F", "2", "x", "i64", "s", "i8*", "V", "0"]]) []
      (bytesOf "{ i64 (i8*, %Q)*, i8* }") = some [.int, .prod .int (.slice .int)] ∧
    cloTysB (strs [["ty", "%Q", "1", "0------l", "Q", "A", "0", "F", "2", "x", "i64", "s", "i8*", "V", "0"]]) []
      (bytesOf "{ i64 (i8*, %Q)*, i8* }") = none ∧
    cloTysB (strs [["ty", "%P", "1", "0-----", "P", "A", "0", "F", "2", "x", "i64", "y", "i64", "V", "0"]]) []
      (bytesOf "{ i64 (i8*, %R)*, i8* }") = none := by decide +kernel

/-- A pointer to a struct is no argument of a closure type, though the IR
    has a `ty` line for it (`%P*`, one field `*` of type `%P`), nor is a
    nested type; the struct itself is. (AGORA-1338) A nested result with no
    closure in it is: an option of a number, `.sum .int .int`. -/
example : cloTysB (strs [["ty", "%P*", "2", "0-----", "", "A", "0", "F", "1", "*", "%P", "V", "0"],
        ["ty", "%P", "1", "0-----", "P", "A", "0", "F", "1", "x", "i64", "V", "0"]]) []
      (bytesOf "{ i64 (i8*, %P*)*, i8* }") = none ∧
    cloTysB (strs [["ty", "%P*", "2", "0-----", "", "A", "0", "F", "1", "*", "%P", "V", "0"],
        ["ty", "%P", "1", "0-----", "P", "A", "0", "F", "1", "x", "i64", "V", "0"]]) []
      (bytesOf "{ i64 (i8*, %P)*, i8* }") = some [.int, .int] ∧
    cloTysB [] [] (bytesOf "{ i64 (i8*, { i1, i64 })*, i8* }") = none ∧
    cloTysB [] [] (bytesOf "{ { i1, i64 } (i8*, i64)*, i8* }") = some [.sum .int .int, .int] := by decide +kernel

/-- (step 8) A closure type's argument of a destructor type is refused
    (stricter: the translator reads it as `.dtor f u`); the same struct
    without its destructor is taken. -/
example : cloTysB (strs [["ty", "%W", "3", "1-d---", "W", "A", "0", "F", "2", "x", "i64", "y", "i64", "V", "0"]])
      [(enc "%W", some 0)] (bytesOf "{ i64 (i8*, %W)*, i8* }") = none ∧
    cloTysB (strs [["ty", "%W", "1", "0-----", "W", "A", "0", "F", "2", "x", "i64", "y", "i64", "V", "0"]])
      [] (bytesOf "{ i64 (i8*, %W)*, i8* }") = some [.int, .prod .int .int] := by decide +kernel

/-- (AGORA-1324, the translator's `__mu_unfold`) A recursive enum's
    unfolding (`Ty.undtor`): none where its first side holds an `.rv`, or
    its second another recursive type. -/
def muUnfold : Ty → Option Ty
  | .mus a b => if rvIn a || muIn b then none else some (.sum a (b.inst (.mus a b)))
  | _ => none

example : muUnfold (.mus .int (.vec .rv)) = some (.sum .int (.vec (.mus .int (.vec .rv)))) ∧
    (Ty.mus .int (.vec .rv)).undtor = .sum .int (.vec (.mus .int (.vec .rv))) := by decide

/-- (AGORA-1187, the translator's `__raw_res_lends`) What raw text a
    closure hands back lends (its interface's and each of its codes'
    `lends`, the same, so `Implements` holds): a view of what the receiver,
    at 0, and each raw string argument, at its place in the closure type's
    signature `sig` (its result first), views. -/
def rawResLends (sig : List (List Nat)) : List (Nat × Kind) :=
  (0, .view) :: ((sig.zipIdx.drop 1).filterK (·.1 == i8pB)).mapK fun e => (e.2, .view)

/-- The interface of closure type `cs`, the program's function `σ`
    (`__emit`): the closure (lent), then the type's arguments; its body is
    never run (a call runs the package's code), so it is one that
    type-checks, a result of the type made fresh: a number, an empty
    buffer of numbers, or (AGORA-1187) a struct of numbers and buffers,
    its parts bound after the result's variable (`madeLet`; any other
    result stops the translator). -/
def ifaceFn (tyls : List (List W)) (dts : List (W × Option Nat)) (σ : Nat) (cs0 : List Nat)
    (cu : List (W × List Nat × List Nat) := []) : Option Fn := do
  -- (step 10) a spawned closure's interface: of class `send`
  -- (AGORA-1319) a copied closure's interface: of class `lent`
  -- (AGORA-1368) a run-once closure's that is also spawned: `send:take:`,
  -- the receiver `inout .replace` at class `send` (read first: `send:`
  -- alone would match it)
  let stk := prefixN stakeB cs0
  let (cls, cs) : Cross × List Nat :=
    if stk then (.send, cs0.drop 10) else if prefixN sendB cs0 then (.send, cs0.drop 5) else if prefixN lentB cs0 then (.lent, cs0.drop 5) else (.any, cs0)
  -- (AGORA-1054) a run-once closure's: the receiver `inout .replace`
  let tk := prefixN takeB cs0 || stk
  let cs := if tk && !stk then cs.drop 5 else cs
  let tys ← cloTysB tyls dts cs
  match tys with
  | [] => none
  | rt :: args =>
    let ns := tys.length
    -- (AGORA-1187) raw text handed back: a view (`rawResLends`), static
    -- text made fresh; not a spawned closure's
    -- (the closure type's result `i8*`, as the translator reads it: a
    -- `%Slice__…` result, a `.slice` too, stays refused)
    let rawr := (cloSigB cs).bind (·.head?) == some i8pB
    if rawr && (match cls with | .send => true | _ => false) then none
    let (fin, nv) ← if rawr then some (Stmt.assign ns (.slit []), ns + 1) else (match rt with
      | .int => some (Stmt.assign ns (.expr (.lit 0)), ns + 1)
      | .vec .int => some (Stmt.assign ns (.new .int), ns + 1)
      | .prod _ _ => (madeN rt).mapK fun n => (madeLet (ns + 1) (.assign ns (.var (ns + 1))) rt, ns + 1 + n)
      | .vec _ => (madeN rt).mapK fun n => (madeLet (ns + 1) (.assign ns (.var (ns + 1))) rt, ns + 1 + n)
      | .sum _ _ => (madeN rt).mapK fun n => (madeLet (ns + 1) (.assign ns (.var (ns + 1))) rt, ns + 1 + n)
      | .mus _ _ => (madeN rt).mapK fun n => (madeLet (ns + 1) (.assign ns (.var (ns + 1))) rt, ns + 1 + n)
      | _ => none)
    -- (AGORA-1054) its parameters' modes and what they are left holding,
    -- its codes' (the type's union)
    let (mk, prs) := cuOfB cu cs
    -- (AGORA-1319) an argument passed by its address, one its codes take
    -- `inout`: as a function's `inout` parameter, `.inout .replace`
    let ads := cloAddrsB cs
    -- (…of a type A2 owns: a number or a view taken `inout` is left out)
    if (idxFrom 0 args).anyK fun e => ads.getD (e.1 + 1) false && !e.2.owning then none
    let ms := (idxFrom 0 args).mapK fun e => if ads.getD (e.1 + 1) false then .inout .replace else cuMode mk e.1 e.2
    -- (AGORA-1260) a raw string argument is lent: no code takes it over or
    -- changes it (its codes' union read as for owned text, the type it is
    -- lent from: a view's mode is `.inp` whatever the union says)
    let sig ← cloSigB cs
    if ((idxFrom 0 (sig.drop 1)).anyK fun e => e.2 == i8pB &&
        match cuMode mk e.1 (.vec .int) with | .inp => false | _ => true) then none
    -- (the two results apart, so that an interface of no raw text has its
    -- `lends` and `rholds` as written, `[]`, which the kernel reads at every
    -- call through it without working out the type again)
    if rawr then
      pure { params := ((if tk then .inout .replace else .inp), .fn [σ] cls) :: ms.zip args, resTy := rt,
             resOwn := false, lends := rawResLends sig, rholds := rawResLends sig,
             outHolds := holdsOf prs ms 1, body := .block (.seq fin (.exit 0)), nvars := nv }
    else
      pure { params := ((if tk then .inout .replace else .inp), .fn [σ] cls) :: ms.zip args, resTy := rt,
             resOwn := (match rt with | .int => false | _ => true), lends := [], rholds := [],
             outHolds := holdsOf prs ms 1, body := .block (.seq fin (.exit 0)), nvars := nv }

/-- (AGORA-1187) The closure packages a right-hand side makes: each code
    with the interface it implements. -/
def rhsPacks : Rhs → List (Nat × Nat)
  | .pack fs _ ms _ _ => fs.zip ms
  | _ => []

/-- (AGORA-1187) The closure packages a statement makes (`rhsPacks`). -/
def stmtPacks : Stmt → List (Nat × Nat)
  | .seq a b | .ite _ a b => stmtPacks a ++ stmtPacks b
  | .letv _ r s | .letd _ _ r s => rhsPacks r ++ stmtPacks s
  | .assign _ r => rhsPacks r
  | .letcall _ _ _ s | .while _ s | .scope _ s | .rbind _ s | .frozen _ _ s | .letrec _ _ s
  | .catchR _ _ s | .unpair _ _ _ s | .callc _ _ _ _ _ s | .scopeD _ _ s | .withLock _ _ s
  | .scopeL _ _ _ s | .withElem _ _ _ s | .callcE _ _ _ _ s | .block s | .give _ _ _ s | .loop s
  | .takeB _ _ _ s => stmtPacks s
  | .skip | .push _ _ | .free _ | .panic | .edit _ _ _ | .insert _ _ _ | .exit _ => []

/-- (AGORA-1187) One round of A2's `ThruFn` over the program `fs`: its
    functions, its interfaces (`nf` to `nf + ni`) and its spawn wrappers
    after them. A function or a wrapper changes elements through a borrow
    itself (as `S` starts) or calls one that may (`Stmt.calls`: a call
    through a closure names its interface, a spawn its wrapper, a wrapper
    the spawned closure's interface); an interface may where a code packed
    with it (`pk`) may. -/
def thruRound (fs : List Fn) (pk : List (Nat × Nat)) (nf ni : Nat) (S : List Bool) : List Bool :=
  (idxFrom 0 S).mapK fun e => e.2 ||
    if nf ≤ e.1 && e.1 < nf + ni then pk.anyK fun q => q.2 == e.1 && S.getD q.1 false
    else match fs[e.1]? with
      | some fn => fn.body.calls.anyK fun g => S.getD g false
      | none => false

/-! #### Lent parameters changed in place (AGORA-1316, A2/THRU_PARAM_DESIGN.md stage 5b)

A parameter whose handle the function changes through is `.inout e` in the
term (`modeOf`, by the summary `e`): the caller lends an owner. Where some
caller holds no owner to lend (a payload, an element, a lent result), the
parameter is a `thru` one: lent, and changed through the borrow. Which are,
the translator infers from the calls (nurl-cert's `marks.nu`), and the term
says (`Fn.thru`, `marksOf`). Here the marks are put on the term the words
build. A mark is no part of what the program does: at run time both are
the caller's handle. It is refused on any other parameter: one taken over,
one the source declares `inout` (`.replace`), or one only read. -/

/-- The marks a term carries: each function's `thru` list, where it has one. -/
def marksOf (P : Prog) : List (Nat × List Nat) :=
  (idxFrom 0 P).filterMap fun e => if e.2.thru.isEmpty then none else some (e.1, e.2.thru)

/-- A change through a marked parameter: `editS`'s fresh borrow and the edit
    through it, or a `push`, is an edit through the parameter itself. -/
def markS (ps : List Nat) : Stmt → Stmt
  | .letv b r k => match r, k with
    | .borrow p, .edit t b' op => if ps.containsK p && b == b' then .edit true p op else .letv b r (.edit t b' op)
    | r, k => .letv b r (markS ps k)
  | .push p y => if ps.containsK p then .edit true p (.push y) else .push p y
  | .seq a b => .seq (markS ps a) (markS ps b)
  | .letcall x f as k => .letcall x f as (markS ps k)
  | .ite c a b => .ite c (markS ps a) (markS ps b)
  | .block a => .block (markS ps a)
  | .loop a => .loop (markS ps a)
  | .callc x c j σ zs k => .callc x c j σ zs (markS ps k)
  | .callcE x c j zs k => .callcE x c j zs (markS ps k)
  | .letd x f r k => .letd x f r (markS ps k)
  | .unpair y x z k => .unpair y x z (markS ps k)
  | .while c a => .while c (markS ps a)
  | .withLock a x k => .withLock a x (markS ps k)
  | .withElem v i x k => .withElem v i x (markS ps k)
  | .takeB x i y k => .takeB x i y (markS ps k)
  | .letrec x f k => .letrec x f (markS ps k)
  | s => s

/-- A marked function's body. A stub (`.seq s .panic`, `s` its calls), its
    statements left out, says that it changes elements through a borrow. -/
def markBody (ps : List Nat) (b : Stmt) : Stmt :=
  match b with
  | .seq s .panic => if s.hasThru then .seq (markS ps s) .panic else
      let e : Stmt := .edit true (ps.headD 0) (.trunc (.lit 0))
      .seq (match s with | .skip => e | s => .seq s e) .panic
  | b => markS ps b

/-- Function `fn` with its parameters `ps` marked, or none of them. -/
def markFn (ps : List Nat) (fn : Fn) : Option Fn :=
  if ps.isEmpty then some fn
  else if ps.allK fun p => match fn.params[p]? with
    | some (.inout e, _) => decide (e ≠ .replace)
    | _ => false then
    some { fn with
      params := (idxFrom 0 fn.params).mapK fun q => if ps.containsK q.1 then (.inp, q.2.2) else q.2
      body := markBody ps fn.body, thru := ps, thruPart := ps }
  else none

/-- Is what `r` binds a borrow, `B` those bound around it? (Any other
    binding is an owner, or no value a marked parameter takes.) -/
def rhsLent (B : List Var) : Rhs → Bool
  | .var y => B.containsK y
  | .getl _ | .getr _ | .fst _ | .snd _ | .field _ _ | .at _ _ | .sat _ _ | .borrow _ | .lent _ _ _ => true
  | _ => false

/-- AGORA-1528: a call's arguments, from the `i`th on, each one at a marked
    parameter (`ms`) that is no borrow (`B`) lent first, in a binding of its
    own, `n` the next; the bindings with what each lends; and the next. -/
def lendArgs (ms : List Nat) (B : List Var) : Nat → List Var → Nat → List Var × List (Var × Var) × Nat
  | _, [], n => ([], [], n)
  | i, a :: as, n =>
    if ms.containsK i && !B.containsK a then
      let q := lendArgs ms B (i + 1) as (n + 1)
      (n :: q.1, (n, a) :: q.2.1, q.2.2)
    else
      let q := lendArgs ms B (i + 1) as n
      (a :: q.1, q.2)

/-- AGORA-1528: a statement with every owner it hands to a marked parameter
    (`T`) lent for the call: the call writes the parameter's slot back to its
    argument (`A2.backS`), which is a borrow then. `own` says which functions'
    results are owned, `B` which variables are borrows. -/
def lendS (T : List (Nat × List Nat)) (own : Nat → Bool) : List Var → Nat → Stmt → Stmt × Nat
  | B, n, .letcall x f as k =>
    let l := lendArgs ((T.lookup f).getD []) B 0 as n
    let q := lendS T own (if own f then B else x :: B) l.2.2 k
    (l.2.1.foldrK (fun b s => .letv b.1 (.borrow b.2) s) (.letcall x f l.1 q.1), q.2)
  | B, n, .letv x r k => let q := lendS T own (if rhsLent B r then x :: B else B) n k; (.letv x r q.1, q.2)
  | B, n, .letd x f r k => let q := lendS T own B n k; (.letd x f r q.1, q.2)
  | B, n, .seq a b => let p := lendS T own B n a; let q := lendS T own B p.2 b; (.seq p.1 q.1, q.2)
  | B, n, .ite c a b => let p := lendS T own B n a; let q := lendS T own B p.2 b; (.ite c p.1 q.1, q.2)
  | B, n, .block a => let q := lendS T own B n a; (.block q.1, q.2)
  | B, n, .loop a => let q := lendS T own B n a; (.loop q.1, q.2)
  | B, n, .while c a => let q := lendS T own B n a; (.while c q.1, q.2)
  | B, n, .callc x c j σ zs k => let q := lendS T own B n k; (.callc x c j σ zs q.1, q.2)
  | B, n, .callcE x c j zs k => let q := lendS T own B n k; (.callcE x c j zs q.1, q.2)
  | B, n, .unpair y x z k => let q := lendS T own B n k; (.unpair y x z q.1, q.2)
  | B, n, .withLock a x k => let q := lendS T own B n k; (.withLock a x q.1, q.2)
  | B, n, .withElem v i x k => let q := lendS T own B n k; (.withElem v i x q.1, q.2)
  | B, n, .takeB x i y k => let q := lendS T own B n k; (.takeB x i y q.1, q.2)
  | B, n, .letrec x f k => let q := lendS T own B n k; (.letrec x f q.1, q.2)
  | _, n, s => (s, n)

/-- `lendS` on a function's body, its lent parameters borrows. -/
def lendFn (T : List (Nat × List Nat)) (own : Nat → Bool) (fn : Fn) : Fn :=
  let B := (idxFrom 0 fn.params).filterMap fun q => match q.2.1 with | .inp => some q.1 | _ => none
  let q := lendS T own B fn.nvars fn.body
  { fn with body := q.1, nvars := q.2 }

/-- (AGORA-2101) The variables a borrow reaches, as far as its binding says:
    `B` says it of those bound around it. -/
def reachOf (B : List (Var × List Var)) (y : Var) : List Var := (B.lookup y).getD []

def rhsReach (B : List (Var × List Var)) : Rhs → List Var
  | .var y | .getl y | .getr y | .fst y | .snd y | .field _ y | .at y _ | .sat y _ | .borrow y => reachOf B y
  | _ => []

/-- (AGORA-2101) The parameters of a function that its body hands to one that
    may change more than an element's inside (`up`: function and argument),
    whole or a part of them reached through borrows. -/
def handsUp (up : Nat → Nat → Bool) (lent : Nat → List Nat) : List (Var × List Var) → Stmt → List Var
  | B, .letcall x f as k =>
    ((idxFrom 0 as).filterK fun a => up f a.1).flatMap (fun a => reachOf B a.2) ++
      handsUp up lent ((x, (lent f).flatMap fun j => (as[j]?.mapK (reachOf B)).getD []) :: B) k
  | B, .letv x r k => handsUp up lent ((x, rhsReach B r) :: B) k
  | B, .letd x _ _ k => handsUp up lent ((x, []) :: B) k
  | B, .seq a b | B, .ite _ a b => handsUp up lent B a ++ handsUp up lent B b
  | B, .block a | B, .loop a | B, .while _ a => handsUp up lent B a
  | B, .callc _ _ _ _ _ k | B, .callcE _ _ _ _ k | B, .unpair _ _ _ k | B, .withLock _ _ k
  | B, .withElem _ _ _ k | B, .takeB _ _ _ k | B, .letrec _ _ k => handsUp up lent B k
  | _, _ => []

/-- A parameter taken `inout .dropIn`. -/
def dropInP : PMode × Ty → Bool
  | (.inout .dropIn, _) => true
  | _ => false

/-- (AGORA-2101, marks.nu's `__mk_raise`) One round: each parameter a function
    takes `inout .dropIn` that it hands on to one that may change more (a
    `thru` parameter, or one taken `inout .drop`), whole or a part of it,
    taken `inout .drop`. Not a closure's code (`pk`), whose modes are its
    interface's. -/
def raiseRound (pk : List Nat) (fs : List Fn) : List Fn :=
  let up (f k : Nat) : Bool := match fs[f]? with
    | some g => g.thru.containsK k || (match g.params[k]? with | some (.inout .drop, _) => true | _ => false)
    | none => false
  let lent (f : Nat) : List Nat := match fs[f]? with
    | some g => if g.resOwn then [] else (g.lends.mapK (·.1)).eraseDups
    | none => []
  (idxFrom 0 fs).mapK fun e =>
    if !e.2.params.anyK dropInP || pk.containsK e.1 then e.2 else
      let hs := handsUp up lent ((List.range e.2.params.length).mapK fun p => (p, [p])) e.2.body
      { e.2 with params := (idxFrom 0 e.2.params).mapK fun q =>
          if dropInP q.2 && hs.containsK q.1 then (.inout .drop, q.2.2) else q.2 }

/-- How many parameters the functions take `inout .dropIn`. -/
def dropIns (fs : List Fn) : Nat := fs.foldrK (fun f n => (f.params.filterK dropInP).length + n) 0

/-- `raiseRound` until a round raises none, `n` times at most. -/
def raiseFix (pk : List Nat) : Nat → List Fn → List Fn
  | 0, fs => fs
  | n + 1, fs => let fs' := raiseRound pk fs; if dropIns fs' == dropIns fs then fs else raiseFix pk n fs'

/-- The program's functions with the marks `T`; with none, as they are. -/
def markP (T : List (Nat × List Nat)) (fs : List Fn) : Option (List Fn) :=
  if T.isEmpty then some fs
  else do
    let ms ← (idxFrom 0 fs).mapM fun e => markFn ((T.lookup e.1).getD []) e.2
    -- (a call of a function the program has not is left as it is)
    let ms := ms.mapK (lendFn T fun f => match fs[f]? with | some g => g.resOwn | none => true)
    let n := dropIns ms
    pure (if n == 0 then ms else raiseFix ((ms.mapK fun f => (stmtPacks f.body).mapK (·.1)).flatten) (n + 1) ms)

/-- (AGORA-1187) `thruRound`, round by round until a round adds nothing
    (`__emit`'s, which grows it in place: the same least set). -/
def thruFix (fs : List Fn) (pk : List (Nat × Nat)) (nf ni : Nat) : Nat → List Bool → List Bool
  | 0, S => S
  | n + 1, S => let S' := thruRound fs pk nf ni S; if S' == S then S else thruFix fs pk nf ni n S'

/-- (AGORA-1187) The interfaces `I` of the program's functions `fs` (its
    spawn wrappers `W` after them), each a code packed with changes
    elements through a borrow in (`thruFix`) made to say so as that code
    does (A2's `Implements`: a call through it runs the code): its body,
    never run, first changes an empty buffer of its own through a borrow,
    `.letv b (.borrow l) (.edit true b …)`. -/
def thruIfaces (fs I W : List Fn) : List Fn :=
  let nf := fs.length
  let all := fs ++ I ++ W
  let pk := (fs.mapK fun fn => stmtPacks fn.body).flatten
  let S := thruFix all pk nf I.length (all.length + 1) (all.mapK (·.body.hasThru))
  (idxFrom nf I).mapK fun e =>
    if S.getD e.1 false then
      match e.2.body with
      | .block s =>
        let l := e.2.nvars
        { e.2 with body := .block (.seq (.letv l (.new .int) (.letv (l + 1) (.borrow l)
            (.edit true (l + 1) (.trunc (.lit 0))))) s), nvars := l + 2 }
      | _ => e.2
    else e.2

/-- (AGORA-1260) A closure type's raw string argument is lent text: its
    interface is refused where the codes' union says a code changes it
    (mask `[8]`), read as for owned text, and taken with a zero mask. -/
example : (ifaceFn [] [] 3 (bytesOf "{ i64 (i8*, i8*)*, i8* }")
      [(enc "{ i64 (i8*, i8*)*, i8* }", [8], [])]).isNone ∧
    (ifaceFn [] [] 3 (bytesOf "{ i64 (i8*, i8*)*, i8* }")
      [(enc "{ i64 (i8*, i8*)*, i8* }", [0], [])]).isSome := by decide +kernel

/-! #### The spawn scan (step 10) -/

/-- The closure operand of a spawn on line `l` (`__spawn_scan`): word 5 of
    `let x call thread_spawn_owned n op`, word 4 of `eval call …`. -/
def spawnOp (l : List W) : Option W :=
  match l with
  | w0 :: r0 =>
    if w0 == kLet then
      match r0 with
      | _ :: w2 :: f :: _ :: op :: _ => if w2 == kCall && f == kSpawnW then some op else none
      | _ => none
    else if w0 == kEval then
      match r0 with
      | w1 :: f :: _ :: op :: _ => if w1 == kCall && f == kSpawnW then some op else none
      | _ => none
    else none
  | [] => none

/-- The first line that binds `id` (`let <id> …`, three words or more). -/
def bindLine (body : List (List W)) (id : Nat) : Option (Nat × List W) :=
  (idxFrom 0 body).findK? fun e => match e.2 with
    | kLet :: x :: _ :: _ => decIs (wordOf x) id
    | _ => false

/-- The chain of bindings from a spawn's operand back to its closure
    literal (`__spawn_scan`): each binding's id and line, the literal's
    code; a `let y use vX` of four words goes on to `X`. Fuel: the body's
    length (the translator's bound). -/
def chainOf (body : List (List W)) : Nat → Nat → List (Nat × Nat) × Option W
  | 0, _ => ([], none)
  | f + 1, id =>
    match bindLine body id with
    | none => ([], none)
    | some (d, l) =>
      match l with
      | [_, _, kUse, w] => match vIdOf (wordOf w) with
        | some y => let r := chainOf body f y; ((id, d) :: r.1, r.2)
        | none => ([(id, d)], none)
      | _ :: _ :: kClosure :: code :: _ => ([(id, d)], some code)
      | _ => ([(id, d)], none)

/-- Is a binding of the chain given another value (`assign v<k> …`)? -/
def chainAssigned (body : List (List W)) (chain : List Nat) : Bool :=
  body.anyK fun l => match l with
    | kAssign :: pl :: _ => chain.anyK fun k => vIdOf (wordOf pl) == some k
    | _ => false

/-- The blocks open at the end of `lines` (`__opener`'s words pushed, `end`
    pops one). -/
def openStack : List (List W) → List W → List W
  | [], st => st
  | l :: ls, st => match l with
    | w :: _ =>
      if [kScope, kIf, kLoop, kMatch, kForeach, kDefer].containsK w then openStack ls (w :: st)
      else if w == kEnd then openStack ls st.tail
      else openStack ls st
    | [] => openStack ls st

/-- Does word `w` name variable `k`, whole or as a place's root? -/
def namesV (w : W) (k : Nat) : Bool := vIdOf ((wordOf w).takeWhile (· != 47)) == some k

/-- Is the spawn on line `sl` the closure's only use (`__spawn_uses`)? No
    loop opened between its literal and the spawn is still open there, and
    no line names a binding of the chain but the spawn (the chain's first)
    and each copy line (its source). Stricter: every word of every line is
    read, not the operands alone. -/
def spawnUsesOk (body : List (List W)) (chain dl : List Nat) (sl : Nat) : Bool :=
  let lit := (lastOf dl).getD 0
  let st := openStack ((body.drop (lit + 1)).take (sl - (lit + 1))) []
  !(st.containsK kLoop || st.containsK kForeach) &&
  (idxFrom 0 body).allK fun e =>
    e.2.allK fun w => (idxFrom 0 chain).allK fun ck =>
      !namesV w ck.2 || (e.1 == sl && ck.1 == 0) || (ck.1 > 0 && dl[ck.1 - 1]? == some e.1)

/-- A function's spawns (`__spawn_scan`): the closure values they take
    (each binding of a chain) with the spawned code's name, in line order;
    none where a spawn's closure is used other than by its spawn (`serr`:
    the translator refuses the function). A chain given another value, or
    one that does not end in a literal of the program's code, adds
    nothing (that spawn is then not translated). -/
def spawnsGo (names : List W) (body : List (List W)) : List (Nat × List W) → Option (List (Nat × W))
  | [] => some []
  | (sl, l) :: rest => do
    let r ← spawnsGo names body rest
    match spawnOp l with
    | none => pure r
    | some op =>
      match vIdOf (wordOf op) with
      | none => pure r
      | some id =>
        let ch := chainOf body body.length id
        match ch.2 with
        | some cw =>
          let ids := ch.1.mapK (·.1)
          if !names.containsK cw || chainAssigned body ids then pure r
          else if spawnUsesOk body ids (ch.1.mapK (·.2)) sl then pure (ids.mapK (·, cw) ++ r)
          else none
        | none => pure r

/-! #### Run-once closures (AGORA-1054) -/

/-- Is `l` a mark the translator reads past for a run-once closure's
    first statement (`scope`, `line`, `end`)? -/
def markLine (l : List W) : Bool :=
  match l with
  | w :: _ => w == kScope || w == kLine || w == kEnd
  | [] => false

/-- A run-once closure's code (`__take_code`): a closure's code that takes a
    capture over (kind 3, `CORE_VF_TAKEN`, 64), one such read once, in the
    first statement past the marks (`__taken_first`): a later run stops
    there. -/
def takeCodeB (fn : CoreFn) : Bool :=
  startsB fn.name closureB &&
  let tk := fn.vars.filterK fun v => v.2.1 == 3 && bitB v.2.2.1 6
  tk.anyK fun v =>
    let vw := varW v.1
    let first := fn.body.findIdx? (!markLine ·)
    (fn.body.foldlK (fun a l => a + l.tail.count vw) 0) == 1 &&
      (idxFrom 0 fn.body).allK fun e => e.2.tail.count vw == 0 || some e.1 == first

/-- The closure values of a function that hold a run-once closure
    (`__take_vals`): its literals' bindings and their `use` copies; none
    where one of them is given another value. -/
def takeValsOf (tk : List W) (body : List (List W)) : List Nat :=
  let roots := body.filterMap fun l => match l with
    | kLet :: j :: kClosure :: f :: _ => if tk.containsK f then idOf j else none
    | _ => none
  let tv := takeUses body (body.length + 1) roots
  if chainAssigned body tv then [] else tv

/-- The closure types of the program, as the translator meets them
    (`cloScan`, `cloScan3`): each function's own, then the interface of
    class `send` of each of its spawned closure values (step 10), then the
    run-once one of each of its run-once closure values (AGORA-1054). -/
def cloScanT (tyls : List (List W)) (dts : List (W × Option Nat)) (lt : List W) :
    List (CoreFn × List (Nat × W) × List Nat) → List (List Nat) → List (List Nat)
  | [], acc => acc
  | (f, sv, tv) :: r, acc =>
    let a := cloAddL tyls dts lt (f.vars.foldlK (fun a v => cloAddL tyls dts lt a v.2.2.2) acc) f.ret
    let add (pfx : List Nat) (a : List (List Nat)) (k : Nat) : List (List Nat) :=
      match lastVar f.rvars k with
      | some (_, _, _, t) =>
        let cs := wordOf t
        if cloShaped cs && !a.containsK (pfx ++ cs) && (cloTysB tyls dts cs).isSome then a ++ [pfx ++ cs] else a
      | none => a
    -- (AGORA-1368: a value both spawned and run-once meets the one interface
    -- that says both, `send:take:`; AGORA-1840: each value meets its own)
    let a1 := sv.foldlK (fun a e => add (if tv.containsK e.1 then stakeB else sendB) a e.1) a
    let a2 := tv.foldlK (fun a k => if sv.anyK (fun e => e.1 == k) then a else add takeB a k) a1
    cloScanT tyls dts lt r a2

/-- The spawned codes, in the order first met (`spawned`). -/
def spawnedOf : List (List (Nat × W)) → List W → List W
  | [], acc => acc
  | sv :: r, acc => spawnedOf r (sv.foldlK (fun a e => if a.containsK e.2 then a else a ++ [e.2]) acc)

/-- A spawn wrapper (`__emit`): it takes the closure over (`sink`, of
    class `send`) and calls it, with no arguments. (AGORA-1368: one whose
    interface takes the receiver `inout .replace` — a run-once closure's,
    `take:` or `send:take:` — is called with `callcE`, the environment
    handed over, A2-envhand, not `callc`.) -/
def wrapperFn (σ : Nat) (wtake : Bool := false) : Fn :=
  { params := [(.sink, .fn [σ] .send)], resTy := .int, resOwn := false, lends := [], rholds := [],
    outHolds := [], body := .block (.seq (if wtake then .callcE 2 0 0 [] .skip else .callc 2 0 0 σ [] .skip)
      (.seq (.assign 1 (.expr (.lit 0))) (.exit 0))),
    nvars := 3 }

/-- Each spawned code's interface, from the spawns translated (`wsig`):
    one, the same at every spawn (the translator refuses a code spawned at
    two closure types, or one no translated spawn names). -/
def wsigOf (recs : List (Nat × Nat)) : Nat → Option Nat
  | j => match recs.filterK (·.1 == j) with
    | [] => none
    | (_, σ) :: r => if r.allK (·.2 == σ) then some σ else none

/-- (AGORA-1305, the translator's `__lib_body_whole`) Does the IR hold a
    function's body whole: its flags a number with neither bit 1 (raw
    memory) nor bit 2 (a foreign function), past which nurlc keeps only whom
    the body calls? -/
def bodyWholeB (tops : List (List W)) (f : CoreFn) : Bool :=
  match natOf f.flags with
  | some n => (n / 2) % 2 == 0 && ((n / 4) % 2 == 0 || f.body.allK (ffiCallsOkB tops))
  | none => false

/-- (AGORA-1187) A library function the program may take in as an assumed
    stub (nurl-cert's `__lib_stubs`): its file is the standard library's,
    and its name is neither a library call the translation lowers to a
    construct (`intrinsicName`) nor a destructor's (`drop__`). -/
def libStubCand (f : CoreFn) : Bool :=
  startsB f.file stdlibB && !intrinsicName f.name && !startsB f.name dropB

/-- The callees a statement names: the word after each `call` word, read
    on past it (`__lib_stubs`'s scan). -/
def callNames : List W → List W
  | [] => []
  | [_] => []
  | a :: f :: t => if a == kCall then f :: callNames t else callNames (f :: t)

/-- (AGORA-1187) The statements a library function taken in as a stub
    keeps (nurl-cert's `__lib_calls`): one `eval call g 0` line for each
    function of the program (`pnames`) its body calls, in the order the
    body first names it; the rest is left out. -/
def libCallsBody (pnames : List W) (body : List (List W)) : List (List W) :=
  let cs := body.foldlK (fun a l => a ++ callNames l) []
  let sel := cs.foldlK (fun a g => if pnames.containsK g && !a.containsK g then a ++ [g] else a) []
  sel.mapK fun g => [kEval, kCall, g, kZero]

/-- (AGORA-1187) A library function the first record of its name, as the
    translator takes it (`__lib_take`) and `cert_prog_functions` numbers it:
    a second record of the name is not in the term, and taking it would
    shift every index after it. The program's own functions all stay. -/
def firstLibs (own : CoreFn → Bool) : List CoreFn → List W → List CoreFn
  | [], _ => []
  | f :: fs, seen =>
    if own f then f :: firstLibs own fs seen
    else if seen.containsK f.name then firstLibs own fs seen
    else f :: firstLibs own fs (f.name :: seen)

/-- (AGORA-1305) The names the library functions `libs` (each name's first
    record) call, from `called` on: each one called whose body the IR holds
    whole adds its callees, until none more is added (within `fuel` rounds,
    one a function at most). -/
def libClosure (tops : List (List W)) (libs : List CoreFn) : Nat → List W → List W
  | 0, called => called
  | n + 1, called =>
    let more := libs.foldlK (fun acc f =>
      if called.containsK f.name && bodyWholeB tops f then
        f.body.foldlK (fun a l => (callNames l).foldlK (fun a2 g =>
          if called.containsK g || a2.containsK g then a2 else a2 ++ [g]) a) acc
      else acc) []
    if more.isEmpty then called else libClosure tops libs n (called ++ more)

/-- (AGORA-1639) The functions that set a global at start (`init` lines), in
    the order the entry point calls them. -/
def initsOf (tops : List (List W)) : List W :=
  tops.filterMap fun l => match l with
    | [kInit, _, f, _] => some f
    | _ => none

/-- (AGORA-1187) The program's functions, in order (`__mod_base_x`): its
    own, whose file is not the standard library's, and each `libStubCand`
    library function an own function calls (or, AGORA-1639, the entry point,
    to set a global: `gl`), not in `excl`, with its
    statements left out: it is assumed, by a stub made from its header, its
    variables and its summary alone (`fnStubElab`). Where the IR holds no
    library function (nurl-cert's words leave out every one the program's
    own do not call), its own alone, and no body is read for a call. -/
def progOfS (gl bw : Bool) (tops : List (List W)) (fns : List CoreFn) (excl : List W) : List CoreFn :=
  let own := fun (f : CoreFn) => !startsB f.file stdlibB
  if fns.allK own then fns
  else
    let cand := fun (f : CoreFn) => libStubCand f && !excl.containsK f.name
    let called0 := (fns.filterK own).foldrK (fun f a => f.body.foldrK (fun l b => callNames l ++ b) a) (if gl then initsOf tops else [])
    -- (AGORA-1305) …and, reading library bodies (`bw`), in turn what a
    -- taken one whose body the IR holds whole calls (`bodyWholeB`; each
    -- name's first record, as the translator's `__lib_stubs` reads it)
    let called := if bw then libClosure tops (firstLibs (fun _ => false) (fns.filterK cand) []) (fns.length + 1) called0 else called0
    let sel := fun (f : CoreFn) => cand f && called.containsK f.name
    -- (AGORA-1187) a library function whose own body calls a function of the
    -- program (its own, or one selected here, itself included) keeps those
    -- calls (`libCallsBody`): its stub names them, so a real body completes
    -- it (`Completes`: the same calls), as the translator's `__lib_calls`.
    -- (AGORA-1305) One whose body the IR holds whole keeps it, for the
    -- elaboration to read where it is not assumed (`libHdr` stands in for
    -- its stub)
    let pnames := (fns.filterK fun f => own f || sel f).mapK (·.name)
    (firstLibs own (fns.filterK fun f => own f || sel f) []).mapK
      fun f => if own f || (bw && bodyWholeB tops f) then f else { f with body := libCallsBody pnames f.body }

/-- (AGORA-1305, the translator's `__lib_hdr`) Reading library bodies
    (`bw`), a library function's header in place of the whole body
    `progOfS` keeps: its statements left out but its calls of the program's
    functions (`pnames`); its stub is made from it. The rest are as they
    are (a library function's body `progOfS` made its header already). -/
def libHdr (bw : Bool) (tops : List (List W)) (pnames : List W) (f : CoreFn) : CoreFn :=
  if startsB f.file stdlibB && bw && bodyWholeB tops f then { f with body := libCallsBody pnames f.body } else f

/-- (AGORA-1676) Does the call `ws` (its callee, its operand count, its
    operands) hand a number a field holds to a parameter that takes it
    `inout`? -/
def fieldHandedB (prog : List CoreFn) : List W → Bool
  | f :: _ :: ops => (idxFrom 0 ops).anyK fun e => hasSlash e.2 &&
      match prog.findK? (·.name == f) with
      | some q => bitB (baseFlags q.rvars e.1) 1 && intTy (tyD q.rvars e.1 kEmpty)
      | none => false
  | _ => false

/-- (AGORA-1676, the translator's `__field_stored`) Does a function of the
    program's own store into a field of a struct: an assignment to other than
    a whole variable, or a number a field holds handed to a call that takes
    it `inout`? -/
def fieldStoredB (prog : List CoreFn) : Bool :=
  prog.anyK fun f => !startsB f.file stdlibB && f.body.anyK fun
    | w :: h :: r =>
      (w == kAssign && (vref h).isNone) || (w == kEval && h == kCall && fieldHandedB prog r) ||
        ((w == kLet || w == kAssign) && match r with
          | c :: r' => c == kCall && fieldHandedB prog r'
          | [] => false)
    | _ => false

/-- (AGORA-1644) Which of `cand`, the parameters `(function, number)` taken
    `inout`, `ops`, a call's operands from number `a` on, hand the parameter
    `j` or a place under it to: those of the callee `f`. -/
def handedTo (cand : List (W × Nat)) (f : W) (j : Nat) : Nat → List W → List (W × Nat)
  | _, [] => []
  | a, o :: ops =>
    if rootOf o == some j && cand.anyK (fun e => e.1 == f && e.2 == a) then (f, a) :: handedTo cand f j (a + 1) ops
    else handedTo cand f j (a + 1) ops

/-- (AGORA-1644) One pass of `keepsInout`: the parameters of `edges` handed
    on to one in `kio` join it, `n` times at most. -/
def keepsStep (edges : List ((W × Nat) × List (W × Nat))) : Nat → List (W × Nat) → List (W × Nat)
  | 0, kio => kio
  | n + 1, kio =>
    let has := fun (l : List (W × Nat)) (e : W × Nat) => l.anyK fun x => x.1 == e.1 && x.2 == e.2
    let more := edges.foldlK (fun acc e => if has acc e.1 || !e.2.anyK (has kio) then acc else acc ++ [e.1]) kio
    if more.length == kio.length then kio else keepsStep edges n more

/-- (AGORA-1644) What `to`, asked of each call's callee and operands, answers
    of the calls of the lines `body`. -/
def handsOf (to : W → List W → List (W × Nat)) (body : List (List W)) : List (W × Nat) :=
  body.foldlK (fun hs l => match l with
    | w :: h :: r =>
      if w == kEval && h == kCall then (match r with
        | g :: _ :: ops => to g ops ++ hs
        | _ => hs)
      else if w == kLet || w == kAssign then (match r with
        | c :: g :: _ :: ops => if c == kCall then to g ops ++ hs else hs
        | _ => hs)
      else hs
    | _ => hs) []

/-- (AGORA-1644, the translator's `__keeps_inout`) The parameters taken
    `inout`, of a type that is not numbers alone, that change as a whole or
    may: a library function's, whose lines the term has not read; one of
    which the summary says more than that numbers in its fields change
    (`numsChangedB`); one an assignment gives a value whole; and one handed
    on, whole or a place under it, to such a parameter. Any other is read
    (`modeOf`). Asked only where a program's own function stores into a
    field (`CloTab.nst`). -/
def keepsInout (tops : List (List W)) (cl : CloTab) (prog : List CoreFn) : List (W × Nat) :=
  let cand := prog.foldlK (fun acc f => (List.range f.np).foldlK (fun a j =>
    if bitB (baseFlags f.rvars j) 1 && !((tyOf cl (tyD f.rvars j kEmpty)).mapK numsOnlyB).getD false
    then a ++ [(f.name, j)] else a) acc) []
  if cand.isEmpty then [] else
  let own := prog.filterK fun f => !startsB f.file stdlibB && cand.anyK (·.1 == f.name)
  let base := cand.filterK fun e => match own.findK? (·.name == e.1) with
    | none => true
    | some f => !numsChangedB (sumOf tops f.name) e.2 || f.body.anyK fun
      | w :: h :: _ => w == kAssign && vref h == some e.2
      | _ => false
  let edges := own.foldlK (fun acc f => (cand.filterK (·.1 == f.name)).foldlK (fun a e =>
    if base.anyK (fun x => x.1 == e.1 && x.2 == e.2) then a else
    a ++ [(e, handsOf (handedTo cand · e.2 0 ·) f.body)]) acc) []
  keepsStep edges (edges.length + 1) base

/-! ### The fields a function changes (AGORA-2282)

A function that is handed a struct and changes one field of it
(`( string_push_str . r b … )`) ends in A2 what its parameter's bound says,
`.inout .drop`, every loan of the struct. nurlc's engine has the paths. Here
they are read off the lines: each change through the parameter, of a place
under it, by a call it is handed on to, or through what was lent of it. A line
that is not understood, or a change of the struct whole, and the parameter has
no entry. The checker proves the bound of the body, so a path left out refuses
the program and never accepts one; of a function that is assumed it is assumed,
as what the summary says is.

Asked only of functions that a caller hands a struct it holds something of by
its field, and of those they hand it on to: no other program has an entry. -/

/-- A table of changed fields: function, parameter, paths. -/
abbrev FldTab := List (W × Nat × List (List Bool))

/-- `ps` and `qs`, less the paths that lie in another. -/
def addPaths (ps qs : List (List Bool)) : List (List Bool) :=
  qs.foldlK (fun acc q => if acc.anyK fun p => p.isPrefixOf q then acc
    else (acc.filterK fun p => !q.isPrefixOf p) ++ [q]) ps

/-- What is lent from the parameter `j`, a struct of type `ty`, by the word
    `w`: of a place under it, its path; of a variable in `der`, its own. -/
def fldLoan (cl : CloTab) (ty : W) (j : Nat) (der : List (Nat × List (List Bool))) (w : W) : Option (List (List Bool)) :=
  match rootOf w with
  | none => none
  | some r => if r == j then some [fieldPre cl ty ((splitSl (wordOf w)).drop 1)]
    else (der.findK? (·.1 == r)).mapK (·.2)

/-- The operands `ops` of a call of `g`, from the `a`-th on: the paths `acc`
    they change added to, and what they lend to the answer. None where one
    changes the struct whole, or takes it over. -/
def fldCall (tops : List (List W)) (prog : List CoreFn) (t : FldTab) (j : Nat) (loan : W → Option (List (List Bool))) (g : W) :
    Nat → List W → List (List Bool) → List (List Bool) → Option (List (List Bool) × List (List Bool))
  | _, [], acc, lent => some (acc, lent)
  | a, o :: ops, acc, lent => match loan o with
    | none => fldCall tops prog t j loan g (a + 1) ops acc lent
    | some l =>
      let sm := sumOf tops g
      let fl := match prog.findK? (·.name == g) with
        | some f => baseFlags f.rvars a
        | none => 0
      if bitB fl 2 || sinkP sm a then none else
      -- (a name for a field, handed to a function that changes what it is handed:
      -- marked, that one changes it through a borrow, which A2 takes for a change
      -- of the name's whole root, `thruEff`)
      if (changedB sm a || bitB fl 1) && (vref o).isSome && rootOf o != some j && prog.anyK (·.name == g) then none else
      let acc' := if !(changedB sm a || bitB fl 1) then acc else match cfsOf t g a with
        | some ps => addPaths acc (l.flatMap fun p => ps.mapK (p ++ ·))
        | none => addPaths acc l
      if acc'.containsK [] then none else
      -- (a call of a function of the program forgets which field it lent)
      let l' := if prog.anyK (·.name == g) then [[]] else l
      fldCall tops prog t j loan g (a + 1) ops acc' (addPaths lent l')

/-- One line: the fields changed so far, and what each variable is lent. -/
def fldLine (cl : CloTab) (tops : List (List W)) (prog : List CoreFn) (t : FldTab) (f : CoreFn) (ty : W) (j : Nat)
    (st : List (List Bool) × List (Nat × List (List Bool))) (l : List W) :
    Option (List (List Bool) × List (Nat × List (List Bool))) :=
  let loan := fldLoan cl ty j st.2
  if !(l.anyK fun w => (loan w).isSome) then some st else
  let bind (h : W) (ps : List (List Bool)) : Option (List (List Bool) × List (Nat × List (List Bool))) :=
    match idOf h with
    | none => none
    | some y => if ps.isEmpty || plainB cl.tyls 8 (tyD f.rvars y kEmpty) then some st else
      let old := ((st.2.findK? (·.1 == y)).mapK (·.2)).getD []
      some (st.1, (y, addPaths old ps) :: st.2.filterK (·.1 != y))
  match l with
  | w :: h :: r =>
    if w == kEval then
      if h == kCall then (match r with
        | g :: _ :: ops => (fldCall tops prog t j loan g 0 ops st.1 []).mapK fun e => (e.1, st.2)
        | _ => none)
      else if h == kScalar then some st else none
    else if w == kLet then (match r with
      | c :: g :: more =>
        if c == kCall then (match fldCall tops prog t j loan g 0 (more.drop 1) st.1 [] with
          | some (acc, lent) => (bind h lent).mapK fun e => (acc, e.2)
          | none => none)
        else if c == kUse || c == kPayload then bind h ((loan g).getD [])
        else if c == kScalar then some st
        else none
      | _ => none)
    else if w == kForeach then (match r with
      | [x] => bind h ((loan x).getD [])
      | _ => none)
    else if w == kMatch then some st
    else none
  | _ => none

/-- The fields of its parameter `j` that `f` changes, where those of the
    table's functions are as it says. The lines are read twice, for what a loop
    gives a variable at its end. -/
def fldsOf (cl : CloTab) (tops : List (List W)) (prog : List CoreFn) (t : FldTab) (f : CoreFn) (j : Nat) : Option (List (List Bool)) :=
  let ty := tyD f.rvars j kEmpty
  let pass := fun st => f.body.foldlK (fun (st : Option _) l => st.bind (fldLine cl tops prog t f ty j · l)) st
  ((pass (some ([], []))).bind fun st => pass (some st)).mapK (·.1)

/-- May `f`'s parameter `j` have an entry: a struct of two fields or more that
    a function of the program's own changes, no value taken over? -/
def fldCand (cl : CloTab) (tops : List (List W)) (f : CoreFn) (j : Nat) : Bool :=
  let fl := baseFlags f.rvars j
  let sm := sumOf tops f.name
  let ty := tyD f.rvars j kEmpty
  (bitB fl 1 || (changeOf sm j).isSome) && !bitB fl 2 && !sinkP sm j && structNameB (wordOf ty) &&
    !cl.dts.anyK (·.1 == ty) && Nat.ble 2 (((fieldsOf cl.tyls ty).mapK (·.length)).getD 0)

/-- The calls of `body` that hand the variable `v` whole to one of `cand`, where
    something is bound to a place under `v` in it. -/
def fldAsked (tyls : List (List W)) (cand : List (W × Nat)) (f : CoreFn) : List (W × Nat) :=
  let held := f.body.foldlK (fun (vs : List Nat) l => match l with
    | w :: h :: r => if (w == kLet && !((idOf h).mapK fun y => plainB tyls 8 (tyD f.rvars y kEmpty)).getD true) || w == kForeach then
        r.foldlK (fun vs o => match rootOf o with
          | some v => if (vref o).isNone && !vs.containsK v then v :: vs else vs
          | none => vs) vs
      else vs
    | _ => vs) []
  if held.isEmpty then [] else
  handsOf (fun g ops => (ops.zipIdx.filterK fun e => cand.anyK (fun c => c.1 == g && c.2 == e.2) &&
    ((vref e.1).mapK held.containsK).getD false).mapK fun e => (g, e.2)) f.body

/-- The table's least answer, from no field on: as long as one grows, or has to
    go. None when the steps run out. -/
def fldFix (cl : CloTab) (tops : List (List W)) (prog : List CoreFn) : Nat → FldTab → FldTab
  | 0, _ => []
  | n + 1, t =>
    let t' := t.foldlK (fun (acc : FldTab) e => match (prog.findK? (·.name == e.1)).bind fun f => fldsOf cl tops prog t f e.2.1 with
      | some ps => acc ++ [(e.1, e.2.1, addPaths e.2.2 ps)]
      | none => acc) []
    if t' == t then t else fldFix cl tops prog n t'

/-- (AGORA-2282, the translator's `__fields_changed`) The parameters of which a
    function of the program's own changes some fields and no more, asked of
    those a caller holds something of by its field meanwhile, and of those
    they are handed on to. -/
def fieldsChanged (tops : List (List W)) (cl : CloTab) (prog : List CoreFn) : FldTab :=
  let cand := prog.foldlK (fun acc f => if startsB f.file stdlibB then acc else
    (List.range f.np).foldlK (fun a j => if fldCand cl tops f j then a ++ [(f.name, j)] else a) acc) []
  if cand.isEmpty then [] else
  let has := fun (l : List (W × Nat)) (e : W × Nat) => l.anyK fun x => x.1 == e.1 && x.2 == e.2
  let add := fun (l new : List (W × Nat)) => new.foldlK (fun l e => if has l e then l else l ++ [e]) l
  let asked := prog.foldlK (fun acc f => add acc (fldAsked cl.tyls cand f)) []
  if asked.isEmpty then [] else
  let rec close : Nat → List (W × Nat) → List (W × Nat)
    | 0, l => l
    | n + 1, l =>
      let l' := l.foldlK (fun acc e => match prog.findK? (·.name == e.1) with
        | some f => add acc (handsOf (handedTo cand · e.2 0 ·) f.body)
        | none => acc) l
      if l'.length == l.length then l else close n l'
  let all := close cand.length asked
  fldFix cl tops prog (4 * all.length + 4) (all.mapK fun e => (e.1, e.2, []))

/-- The library's reads and writes of a `Vec`'s elements that answer a number,
    a slice or nothing where the elements are numbers. -/
def numReadB : List (List Nat) := [vecAtB, vecPutB, vecSetB, sliceFromVecB]
example : numReadB = ["vec_at__", "vec_put__", "vec_set__", "slice_from_vec__"].map bytesOf := by decide +kernel

/-- (AGORA-2258, the translator's `__num_answer`) Does a call of `g` answer a
    number, text, a slice of numbers or nothing: a function of the program's own
    by its type, and of the library's the reads and writes of a `Vec` of
    numbers? -/
def numAnswerB (prog : List CoreFn) (g : W) : Bool :=
  match prog.findK? (·.name == g) with
  | some f => intTy f.ret || f.ret == kI8p || (startsW f.ret sliceTyB && intTyB ((wordOf f.ret).drop 8))
  | none =>
    let cs := wordOf g
    prefixN vecLenB cs || numReadB.anyK fun p => prefixN p cs && intTyB (cs.drop p.length)

/-- (AGORA-2151) Is `l`, a line of a body, one after which its variable `j`, a
    `Vec` of numbers, holds the same buffer of the same length: `j` is not
    named, or is an operand, whole, of a call that does not change it, that
    writes a number at an index (`vec_put`, `vec_set`) or that hands it to one
    of `cand`; or a place under it is read? (AGORA-2258) Where `j` is a struct
    (`st`), the buffers are those of its fields, and a place under it may be
    the operand that is written to or handed on. What the line binds (`rvs`:
    its type) is then a number, a slice of numbers or text: no second name of a
    part of it, which a later line could change it through. So is what a call
    answers that no name is given (`numAnswerB`), for the next line may take
    it. -/
def numWriteLine (cand : List (W × Nat)) (tops : List (List W)) (prog : List CoreFn) (rvs : VTab) (st : Bool) (j : Nat) (l : List W) : Bool :=
  let whole := fun (ws : List W) => ws.anyK fun w => vref w == some j
  let plain := fun (k? : Option Nat) => !st || (match k? with
    | some k =>
      let t := tyD rvs k kEmpty
      intTy t || t == kI8p || (startsW t sliceTyB && intTyB ((wordOf t).drop 8))
    | none => false)
  let call := fun (g : W) (ops : List W) =>
    (ops.foldlK (fun (acc : Nat × Bool) o => (acc.1 + 1, acc.2 && (rootOf o != some j || ((st || vref o == some j) &&
      (!changedB (sumOf tops g) acc.1 ||
        (acc.1 == 0 && (startsB g vecPutB || startsB g vecSetB) && intTyB ((wordOf g).drop 9)) ||
        cand.anyK fun e => e.1 == g && e.2 == acc.1))))) (0, true)).2
  !(l.anyK fun w => rootOf w == some j) || match l with
    | w :: h :: r =>
      if w == kEval && h == kCall then (match r with
        | g :: _ :: ops => (!st || numAnswerB prog g) && call g ops
        | _ => false)
      else if w == kLet || w == kAssign then rootOf h != some j && plain (if w == kLet then idOf h else rootOf h) && (match r with
        | c :: g :: _ :: ops => if c == kCall then call g ops else !whole r
        | _ => !whole r)
      else if w == kForeach then rootOf h != some j && plain (idOf h)
      else !whole (h :: r)
    | _ => false

/-- (AGORA-2258, the translator's `__own_struct`) Is `ty` a type of the
    program's or the library's own, no `Vec` and no `String`, whose fields may
    be `Vec`s of numbers? (Of one that is no struct no line passes
    `numWriteLine`.) -/
def ownStructB (ty : W) : Bool := startsW ty [37] && !startsW ty vecTyB && ty != kString

/-- (AGORA-2151, the translator's `__nums_written`) The parameters lent to a
    function of the program's own, `Vec`s of numbers, or (AGORA-2258) structs
    with such `Vec`s in their fields, that its summary says
    it changes (`mutates`, and nothing more) and each of its lines changes by
    writing a number over a number, or hands on to such a parameter. That
    moves no buffer, releases nothing and stores no view, so A2, which holds
    no number of a `Vec` for its value, sees no change (as AGORA-2136). -/
def numsWritten (tops : List (List W)) (prog : List CoreFn) : List (W × Nat) :=
  let own := prog.foldlK (fun acc f =>
    if startsB f.file stdlibB || startsB f.name closureB then acc else
    let sm := sumOf tops f.name
    if (sm.val kMutates).isNone then acc else
    match (List.range f.np).filterK (fun j =>
      sumHasWord sm kMutates j && !sumHasWord sm kReallocs j && !sumHasWord sm kIreallocs j &&
        !(if ownStructB (tyD f.rvars j kEmpty) then sumHasWord sm kDrops j else dropsB sm j) &&
        !sumHasWord sm kReplaces j && !sumHasWord sm kThruP j && !sinkP sm j &&
        (match lastVar f.rvars j with
          | some (_, kd, fl, ty) => kd == 0 && !bitB fl 1 && !bitB fl 2 &&
            (ownStructB ty || (startsW ty vecTyB && intTyB ((wordOf ty).drop 6)))
          | none => false)) with
    | [] => acc
    | js => acc ++ [(f, js)]) []
  if own.isEmpty then [] else
  let cand := own.foldlK (fun acc e => acc ++ e.2.mapK (e.1.name, ·)) []
  shrink prog own (cand.length + 1) cand
where
  /-- Those of `cand` left once each whose lines change it otherwise is out,
      until none is. -/
  shrink (prog : List CoreFn) (own : List (CoreFn × List Nat)) : Nat → List (W × Nat) → List (W × Nat)
    | 0, _ => []
    | n + 1, cand =>
      let left := cand.filterK fun e => match own.findK? (·.1.name == e.1) with
        | some f => f.1.body.allK (numWriteLine cand tops prog f.1.rvars (ownStructB (tyD f.1.rvars e.2 kEmpty)) e.2)
        | none => false
      if left.length == cand.length then cand else shrink prog own n left

/-- (AGORA-2103) Which of `cand` the operands `ops` of a call of `f`, from
    number `a` on, hand the parameter `j` to, whole. -/
def wholeTo (cand : List (W × Nat)) (f : W) (j : Nat) : Nat → List W → List (W × Nat)
  | _, [] => []
  | a, o :: ops =>
    if vref o == some j && cand.anyK (fun e => e.1 == f && e.2 == a) then (f, a) :: wholeTo cand f j (a + 1) ops
    else wholeTo cand f j (a + 1) ops

/-- (AGORA-2103) The functions with a parameter whose elements' buffers may
    move (`ireallocs`), as the `sum` lines say. -/
def ireallocFns (tops : List (List W)) : List W :=
  tops.foldlK (fun acc l => match sumLine l with
    | some (f, sm) => (match sm.val kIreallocs with
      | some (_ :: _) => f :: acc
      | _ => acc)
    | none => acc) []

/-- (AGORA-2103) Is `f`'s parameter `j` one that its summary `sm` alone makes
    `inout .dropIn` (`modeOf`)? -/
def dropInB (cl : CloTab) (sm : Summary) (f : CoreFn) (j : Nat) : Bool :=
  !bitB (baseFlags f.rvars j) 1 && !bitB (baseFlags f.rvars j) 2 && !sinkP sm j &&
    changeOf sm j == some .dropIn && tyD f.rvars j kEmpty != kI8p &&
    (match tyOf cl (tyD f.rvars j kEmpty) with
      | some (.vec _) | some (.prod _ _) | some (.sum _ _) => true
      | _ => false)

/-- (AGORA-2103, the translator's `__raise_modes`) The parameters `modeOf`
    makes `inout .drop` though the summary says `ireallocs` alone. Those of
    an assumed function (`A`), whose stub says the most, and those a body
    changes through another name (`cursorOfB`) ask their callers for
    `.drop`; so a function that hands its own such parameter on to one,
    whole, takes it so as well. Its body could not be checked otherwise: a
    parameter held at `.dropIn` lends no `.drop`. -/
def raiseOf (tops : List (List W)) (cl : CloTab) (prog : List CoreFn) (A : List Nat) : List (W × Nat) :=
  let irs := ireallocFns tops
  if irs.isEmpty then [] else
  let cand := (idxFrom 0 prog).foldlK (fun acc e =>
    if irs.containsK e.2.name && !startsB e.2.name closureB then
      let sm := sumOf tops e.2.name
      (List.range e.2.np).foldlK (fun a j => if dropInB cl sm e.2 j then a ++ [(e, j)] else a) acc
    else acc) []
  let base := (cand.filterK fun c => A.containsK c.1.1 || cursorOfB c.1.2.rvars [] c.1.2.body c.2).mapK
    fun c => (c.1.2.name, c.2)
  if base.isEmpty then [] else
  let names := cand.mapK fun c => (c.1.2.name, c.2)
  let edges := (cand.filterK fun c => !base.anyK fun x => x.1 == c.1.2.name && x.2 == c.2).mapK fun c =>
    ((c.1.2.name, c.2), handsOf (wholeTo names · c.2 0 ·) c.1.2.body)
  if edges.isEmpty then [] else headNF (keepsStep edges (edges.length + 1) base)

/-- What the program's functions `prog` make of the closures and threads
    (`__mod_fill`), each step as `elabLTA` asks it: whether it spawns, each
    function's spawned closure values and run-once closure values, and the
    closure table; none where the program is refused. -/
def setupOf (gl : Bool) (tops : List (List W)) (prog : List CoreFn) :
    Option (Bool × List (List (Nat × W)) × List (List Nat) × CloTab) := do
  -- (step 8) the program's destructor types, and every `ty` line's
  let dts0 ← dtorsOf (idxFrom 0 prog)
  -- (AGORA-1068) a hooked handle (`k`) is never one of the program's
  -- destructor types, which the term models: nurlc prints no such line (a
  -- `% Drop` of the program's own makes the type no handle), and one that
  -- had both would be read as modelled (`dtorF` reads the first). Asked
  -- only where the program has a destructor.
  if !dts0.isEmpty && tops.anyK (fun l => match kName l with
      | some n => dts0.anyK (·.1 == n)
      | none => false) then none
  let dts := dts0 ++ (← dOnlyOf gl tops)
  let names := prog.mapK (·.name)
  if !(nodupB names) then none
  -- a function of the program named like a library call the translator
  -- lowers to an A2 construct, called or not
  if names.anyK intrinsicName then none
  -- (step 10) a program that spawns: its spawned closure values and codes
  let thr := prog.anyK (fun f => f.body.anyK fun l => (spawnOp l).isSome) || prog.anyK openThrB
  let svs ← prog.mapM fun f => if thr then spawnsGo names f.body (idxFrom 0 f.body) else some []
  -- (a function's spawned closures of one closure type, stricter)
  if !(prog.zip svs).allK (fun e => match e.2 with
      | [] => true
      | (k, _) :: r => r.allK fun x => (lastVar e.1.rvars x.1).mapK (·.2.2.2) == (lastVar e.1.rvars k).mapK (·.2.2.2)) then none
  let spawned := spawnedOf svs []
  -- (AGORA-1054) the run-once closures' codes, and each function's values
  -- of one (of one closure type: stricter)
  let tk := (prog.filterK takeCodeB).mapK (·.name)
  -- (no run-once code, the common case: no function's lines are read for it)
  let tvs := if tk.isEmpty then prog.mapK (fun _ => []) else prog.mapK fun f => takeValsOf tk f.body
  if !(prog.zip (svs.zip tvs)).allK (fun e => match e.2.2 with
      | [] => true
      | k :: r => r.allK fun x => (lastVar e.1.rvars x).mapK (·.2.2.2) == (lastVar e.1.rvars k).mapK (·.2.2.2)) then none
  let cc := litTys prog
  let lt := lentTysOf tops prog
  -- (AGORA-1319: a type of class `lent` is met at its `lent:` interface,
  -- so `tys` says which are: `CloTab.lentTy`)
  let cl0 : CloTab := ⟨prog.length, headNF (cloScanT tops dts lt (prog.zip (svs.zip tvs)) []), tops, headNF dts, thr,
    spawned, tk, cc, headNF (cuTab tops prog cc), headNF (lendCaps tops prog), [], false, false, false, [], [], [], [], []⟩
  -- (AGORA-1187) the static captures, read with the table the rest makes
  let nst := fieldStoredB prog
  let cl : CloTab := { cl0 with sc := headNF (statCaps tops prog cl0), nst := nst,
                                kio := if nst then headNF (keepsInout tops cl0 prog) else [],
                                slh := if prog.anyK (fun f => !(sliceParams cl0 f).isEmpty)
                                  then headNF (sliceHands cl0 prog tops 4) else [] }
  -- (step 6: where the program has closures, the translator reads each
  -- function's variables in id order; `elabIR` reads them in the order of
  -- their `v` lines, and requires the two the same)
  if (!cl.tys.isEmpty || names.anyK (startsB · closureB)) && !(prog.allK fun f => idsInc f.vars) then none
  -- (AGORA-2136: found once, for the loops and the stubs)
  let nsp := headNF (numsWritten tops prog)
  if !nsp.isEmpty || numWritesB cl tops prog then
    let er := eltReadB cl prog
    pure (thr, headNF svs, headNF tvs, { cl with nwr := true, ner := er, nsp := if er then [] else nsp, cfs := headNF (fieldsChanged tops cl prog) })
  else pure (thr, headNF svs, headNF tvs, { cl with cfs := headNF (fieldsChanged tops cl prog) })

/-- (AGORA-1187, the translator's `__mod_settle` loop) The library functions
    left out of the program made over `fns` (`progOfS`): starting from `ex`,
    each one whose stub cannot be built over the program made without them
    is left out too, and the program made again, until none more is. A
    library function a rebuild takes in (one that called a function left
    out before) is so probed over the program it joins. Each step leaves
    out a function `ex` does not name, so `fns.length + 1` steps suffice;
    none when they run out. -/
def settleExcl (gl bw : Bool) (tops : List (List W)) (fns : List CoreFn) : Nat → List W → Option (List W)
  | 0, _ => none
  | n + 1, ex => do
    let prog := progOfS gl bw tops fns ex
    let s ← setupOf gl tops prog
    let pn := prog.mapK (·.name)
    let st := (prog.zip s.2.2.1).mapK fun e =>
      if startsB e.1.file stdlibB then fnStubElab tops prog s.2.2.2 (libHdr bw tops pn e.1) e.2 else none
    let new := ((prog.zip st).filterK fun e => startsB e.1.file stdlibB && e.2.isNone).mapK (·.1.name)
    if new.isEmpty then pure ex else settleExcl gl bw tops fns n (ex ++ new)

/-! ### `defer` (AGORA-1187)

A `defer` at a function's top level runs its block when the function
returns, the last one registered first. One whose block names no variable
and only evaluates (`scope`, `end`, `line`, `eval` lines: a `puts` of a
literal) is the same function with its lines in place before each `ret` it
reaches and before the function's end (`deferExpand`, the translator's
`__defer_expand`). Any other `defer` stays as it is, outside the subset. -/

/-- A block opener (`__opener`). -/
def openerW (w : W) : Bool :=
  w == kScope || w == kIf || w == kLoop || w == kMatch || w == kForeach || w == kDefer

/-- The lines of the block one opener opened (`d` open), up to its `end`,
    and the lines after it; none for a block with no `end`. -/
def blockSplit : List (List W) → Nat → List (List W) → Option (List (List W) × List (List W))
  | [], _, _ => none
  | l :: r, d, acc =>
    match l with
    | w :: _ =>
      if w == kEnd then (if d == 1 then some (acc.reverseK, r) else blockSplit r (d - 1) (l :: acc))
      else if openerW w then blockSplit r (d + 1) (l :: acc)
      else blockSplit r d (l :: acc)
    | [] => blockSplit r d (l :: acc)

/-- A deferred block the expansion takes: `scope`, `end`, `line` and
    `eval` lines, naming no variable. -/
def deferOk (blk : List (List W)) : Bool :=
  blk.allK fun l => (match l with
    | w :: _ => w == kScope || w == kEnd || w == kLine || w == kEval
    | [] => false) && l.allK fun w => rootOf w == none

/-- The walk: the depth `d`, the blocks deferred so far (the newest first),
    the lines made (last first). -/
def deferGo : Nat → List (List W) → Nat → List (List (List W)) → List (List W) → List (List W)
  | 0, _, _, _, acc => acc.reverseK
  | _, [], _, _, acc => acc.reverseK
  | f + 1, l :: r, d, act, acc =>
    match l with
    | [] => deferGo f r d act (l :: acc)
    | w :: _ =>
      if w == kDefer && d == 1 then
        match blockSplit r 1 [] with
        | some (blk, r') =>
          if deferOk blk then deferGo f r' d (blk :: act) acc
          else deferGo f r (d + 1) act (l :: acc)
        | none => deferGo f r (d + 1) act (l :: acc)
      else
        let acc := if w == kRet || w == kRetnx || (w == kEnd && d == 1) then
            act.foldlK (fun a b => b.reverseK ++ a) acc else acc
        let d' := if openerW w then d + 1 else if w == kEnd then d - 1 else d
        deferGo f r d' act (l :: acc)

/-- A function's body with its top-level deferred blocks in place
    (`__defer_expand`); the same body where it defers nothing. -/
def deferExpand (fn : CoreFn) : CoreFn :=
  if fn.body.anyK (fun l => l.head? == some kDefer) then
    let b := deferGo (fn.body.length + 1) fn.body 0 [] []
    { fn with body := b }
  else fn

example : deferExpand ⟨0, 0, 0, 0, [], (strs [["scope"], ["defer"], ["scope"], ["eval", "call", "puts", "1", "c"], ["end"], ["end"],
      ["ret", "c"], ["end"]]), VTab.nil, 0⟩ =
    ⟨0, 0, 0, 0, [], (strs [["scope"], ["scope"], ["eval", "call", "puts", "1", "c"], ["end"], ["ret", "c"],
      ["scope"], ["eval", "call", "puts", "1", "c"], ["end"], ["end"]]), VTab.nil, 0⟩ := by decide +kernel

/-- `__nurl_ret_copyif`, nurlc's copy of a call's answer at a return
    (AGORA-1315). -/
def kCopyif : W := 0x1666979706f635f7465725f6c72756e5f5f
example : kCopyif = enc "__nurl_ret_copyif" := by decide +kernel

/-- `nurl_strdup`, nurlc's copy of a return's value (AGORA-1324). -/
def kStrdup : W := 0x17075647274735f6c72756e
example : kStrdup = enc "nurl_strdup" := by decide +kernel

/-- `__nurl_ret_copy_v`, that copy of a type that may hold views (AGORA-1644). -/
def kCopyv : W := 0x1765f79706f635f7465725f6c72756e5f5f
example : kCopyv = enc "__nurl_ret_copy_v" := by decide +kernel

/-- (AGORA-1315, the translator's `core_copyif_dead`) Is line `l`, after
    line `prev`, a copy nurlc never makes: `let y call __nurl_ret_copyif 1
    vx` right after `let x call g …`, where g's own summary (`body_done=1`)
    has no `lkind` digit other than 0? Each run's condition of the copy is
    ANDed with g's module-end lend constants, which those digits are, so it
    is false on every run, and the line hands g's answer back as it is.
    (AGORA-1324) …and `let y call nurl_strdup 1 vx` there, x no raw text
    (its type in `rvs`, the function's variables), where g's summary also
    names no `retlend` and no `retdyn`: gen_ret's copy of what g may lend,
    made on the runs g lent, on none here. (AGORA-1644: or
    `__nurl_ret_copy_v`, that copy of a type that may hold views.) -/
def copyifDead (tops : List (List W)) (rvs : VTab) (prev l : List W) : Bool :=
  match prev, l with
  | kLet :: x :: kCall :: g :: _, [kLet, _, kCall, c, n, o] =>
    (c == kCopyif || c == kStrdup || c == kCopyv) && n == kOne && (idOf x).isSome && vref o == idOf x &&
      let sm := sumOf tops g
      sm.val kBodyDone == some [49] && ((sm.val kLkind).getD []).allK (· == 48) &&
      (c == kCopyif ||
        ((idOf x).any (fun k => (lastVar rvs k).isSome && tyD rvs k kI8p != kI8p) &&
          ((sm.val kRetlend).getD []).isEmpty && ((sm.val kRetdyn).getD []).isEmpty))
  | _, _ => false

/-- `mem_dup`, a program's own copy of a value (AGORA-2246). -/
def kMemdup : W := 0x17075645f6d656d
example : kMemdup = enc "mem_dup" := by decide +kernel

/-- (AGORA-2246, the translator's `core_copy_made`) Is line `l` a copy of a
    whole value: `let y call mem_dup 1 vx`, or one of gen_ret's where the
    answer before it may lend (not `copyifDead`)? It is then the copy that
    `nurl_strdup` is (`strdupP`). Of a variable (gen_ret's of raw text: of a
    literal, too). Not `mem_dup` of raw text, or of any pointer, nor a slice's:
    each is the value itself, another name of what it points to (MEMORY.md
    §7.6). A number's copy may have no name: `eval call mem_dup 1 vx`. -/
def copyMade (rvs : VTab) (l : List W) : Bool :=
  let cp := fun c => c == kMemdup || c == kCopyif || c == kCopyv
  match l with
  | [a, y, k, c, n, o] =>
    a == kLet && k == kCall && n == kOne && cp c &&
      (idOf y).any fun i =>
        let t := tyD rvs i kEmpty
        t != kEmpty && !startsB t sliceTyB && !(c == kMemdup && (wordOf t).getLastD 0 == 42) && ((vref o).isSome || (t == kI8p && o == kC))
  | [a, k, c, n, o] =>
    a == kEval && k == kCall && n == kOne && cp c &&
      (vref o).any fun i =>
        let t := wordOf (tyD rvs i kEmpty)
        [105, 102, 100].containsK (t.headD 0) && t.getLastD 0 != 42
  | _ => false

/-- The lines, each such copy a `use` of the answer it takes. (AGORA-2246:
    any other copy of a whole value the one that has a term.) -/
def copyifGo (tops : List (List W)) (rvs : VTab) : List W → List (List W) → List (List W)
  | _, [] => []
  | prev, l :: r =>
    let l' := if copyifDead tops rvs prev l then
        (match l with
          | [_, y, _, _, _, o] => [kLet, y, kUse, o]
          | _ => l)
      else if copyMade rvs l then
        (match l with
          | [a, y, k, _, n, o] => [a, y, k, kStrdup, n, o]
          | [a, k, _, n, o] => [a, k, kStrdup, n, o]
          | _ => l)
      else l
    l' :: copyifGo tops rvs l r

/-- A function's body with every copy nurlc never makes a `use`
    (`__copyif_use`); the same body where it has none. -/
def copyifUse (tops : List (List W)) (fn : CoreFn) : CoreFn :=
  if fn.body.anyK (fun l => l[3]? == some kCopyif || l[3]? == some kStrdup || l[3]? == some kCopyv || l[3]? == some kMemdup ||
      l[2]? == some kMemdup) then
    { fn with body := copyifGo tops fn.rvars [] fn.body } else fn

-- g lends no argument: the copy is never made, a use of g's answer
example : copyifGo [[kSum, enc "g", kOne, enc "body_done=1", enc "lkind=0"]] VTab.nil []
    [[kLet, enc "16", kCall, enc "g", kOne, enc "v3"], [kLet, enc "17", kCall, kCopyif, kOne, enc "v16"]] =
    [[kLet, enc "16", kCall, enc "g", kOne, enc "v3"], [kLet, enc "17", kUse, enc "v16"]] := by decide +kernel
-- g may hand its argument back: the copy stays a call
example : copyifGo [[kSum, enc "g", kOne, enc "body_done=1", enc "lkind=1"]] VTab.nil []
    [[kLet, enc "16", kCall, enc "g", kOne, enc "v3"], [kLet, enc "17", kCall, kCopyif, kOne, enc "v16"]] =
    [[kLet, enc "16", kCall, enc "g", kOne, enc "v3"], [kLet, enc "17", kCall, kCopyif, kOne, enc "v16"]] := by decide +kernel
-- …as does a copy of another variable than the call's answer, or after a
-- callee without a body of its own
example : copyifGo [[kSum, enc "g", kOne, enc "body_done=1"]] VTab.nil []
    [[kLet, enc "16", kCall, enc "g", kOne, enc "v3"], [kLet, enc "17", kCall, kCopyif, kOne, enc "v3"]] =
    [[kLet, enc "16", kCall, enc "g", kOne, enc "v3"], [kLet, enc "17", kCall, kCopyif, kOne, enc "v3"]] := by decide +kernel
example : copyifGo [[kSum, enc "g", kOne]] VTab.nil []
    [[kLet, enc "16", kCall, enc "g", kOne, enc "v3"], [kLet, enc "17", kCall, kCopyif, kOne, enc "v16"]] =
    [[kLet, enc "16", kCall, enc "g", kOne, enc "v3"], [kLet, enc "17", kCall, kCopyif, kOne, enc "v16"]] := by decide +kernel

/-- (AGORA-1639) The module globals set at start, as A3.6 declares them: for
    each `init` line, in order, the function that makes its value (of the
    program's, `names`) and its type. (That the type synchronises itself,
    and is what the function hands back, is `declsOKB`'s to decide. Pairs:
    a certificate without globals loads no A3; `C.decls` makes them A3's.) -/
def declsOf (names : List W) (cl : CloTab) : List (List W) → Option (List (Nat × Ty))
  | [] => some []
  | l :: ls => match l with
    | [kInit, _, f, ty] =>
      -- (AGORA-1644) a hole: nothing of it but that it is there (`holesOf`)
      if f == kDash then (declsOf names cl ls).mapK ((0, .rv) :: ·) else
      match indexOf names f, tyOf cl ty, declsOf names cl ls with
      | some i, some t, some ds => some ((i, t) :: ds)
      | _, _, _ => none
    | _ => declsOf names cl ls

/-- (AGORA-1644) The places among them of the globals the term has nothing of
    (an `init` line with no function): what makes each has no term. -/
def holesOf (g : Nat) : List (List W) → List Nat
  | [] => []
  | l :: ls => match l with
    | [kInit, _, f, _] => if f == kDash then g :: holesOf (g + 1) ls else holesOf (g + 1) ls
    | _ => holesOf g ls

example : holesOf 0 [[kInit, enc "a", enc "mk", enc "%Locked__i64"], [kSum, enc "f", kZero],
    [kInit, enc "b", kDash, kDash], [kInit, enc "c", kDash, kDash]] = [1, 2] := by decide +kernel

/-- (AGORA-1752) What makes a global that is a number, `mk` its function: A3.6's
    `make` hands back a value that synchronises itself, so it calls `mk` and
    puts the number behind a lock. So `mk` runs where the binary runs it, after
    the makes before it and before those after; nothing reads the lock
    (`globRhs`). -/
def numMakeFn (mk : Nat) : Fn :=
  { params := [], resTy := .lk .int, resOwn := true, lends := [], rholds := [], outHolds := [],
    body := .block (.letcall 1 mk [] (.seq (.assign 0 (.lockNew .int 1)) (.exit 0))), nvars := 2 }

/-- The declarations with each number's made by such a function, the first at
    `n` in the program, and those functions, in order. -/
def numMakes : Nat → List (Nat × Ty) → List (Nat × Ty) × List Fn
  | _, [] => ([], [])
  | n, (mk, .int) :: ds => let r := numMakes (n + 1) ds; ((n, .lk .int) :: r.1, numMakeFn mk :: r.2)
  | n, d :: ds => let r := numMakes n ds; (d :: r.1, r.2)

example : (numMakes 7 [(3, .int), (1, .lk .int), (0, .int)]).1 = [(7, .lk .int), (1, .lk .int), (8, .lk .int)] :=
  by decide +kernel
example (a b : Nat) (t : Ty) : (numMakes 7 [(a, .int), (b, .lk t), (b, .int)]).2 = [numMakeFn a, numMakeFn b] := rfl

/-- The program and its entry statement (`__emit`): the program's
    functions (`progOfS`: its own, and the library functions they call,
    each assumed by a stub), in order, and a call of `main`.

    The program's functions are followed by one interface per closure
    type (step 6). A term `elabIR` builds that holds `.callc` or `.pack`
    holds `.fn` too: those come only from a call through, or a literal of,
    a variable of a closure type (`callindS`, `cloLitS`: `sigmaOf` of its
    type), and every closure type has an interface whose first parameter is
    a `.fn` (`ifaceFn`). (`.pair .fst .snd .prod` are a struct's too, step
    7: no longer read by the skip.)

    nurl-cert asks the kernel for this only on a translated term built from
    the constructors `elabIR` emits (`ELAB_CTORS`,
    packages/nurl-cert/src/claims.nu): a new constructor elabIR emits goes
    into nurl-cert's list too. -/
-- (AGORA-1324) nurl_strdup of g's answer, a struct (no raw text), g lending
-- on no run: never made, a use; of raw text, or g with a `retlend`: a call
example : copyifGo [[kSum, enc "g", kOne, enc "body_done=1"]] (VTab.of [(16, 2, 0, enc "%S")]) []
    [[kLet, enc "16", kCall, enc "g", kOne, enc "v3"], [kLet, enc "17", kCall, kStrdup, kOne, enc "v16"]] =
    [[kLet, enc "16", kCall, enc "g", kOne, enc "v3"], [kLet, enc "17", kUse, enc "v16"]] := by decide +kernel
example : copyifGo [[kSum, enc "g", kOne, enc "body_done=1"]] (VTab.of [(16, 2, 0, kI8p)]) []
    [[kLet, enc "16", kCall, enc "g", kOne, enc "v3"], [kLet, enc "17", kCall, kStrdup, kOne, enc "v16"]] =
    [[kLet, enc "16", kCall, enc "g", kOne, enc "v3"], [kLet, enc "17", kCall, kStrdup, kOne, enc "v16"]] := by decide +kernel
example : copyifGo [[kSum, enc "g", kOne, enc "body_done=1", enc "retlend=0"]] (VTab.of [(16, 2, 0, enc "%S")]) []
    [[kLet, enc "16", kCall, enc "g", kOne, enc "v3"], [kLet, enc "17", kCall, kStrdup, kOne, enc "v16"]] =
    [[kLet, enc "16", kCall, enc "g", kOne, enc "v3"], [kLet, enc "17", kCall, kStrdup, kOne, enc "v16"]] := by decide +kernel

/-- What the program as a whole says, before any function's body is read
    (`elabPlan`). -/
structure Plan where
  tops : List (List W)
  /-- The functions, in order, each with its place, its spawned closure
      values and its run-once closure values (`setupOf`). -/
  items : List (Nat × CoreFn × List (Nat × W) × List Nat)
  prog : List CoreFn
  thr : Bool
  cl : CloTab
  /-- Each library function's stub, by its place, where the first pass's
      are the program's own (`none`: made for the program as it is). -/
  stubs : Option (List (Option (Fn × List (Nat × Nat))))

/-- The program's functions (`__emit`'s first pass) and what they make of
    each other. -/
def elabPlan (gl : Bool) (ls : Lines) (A : List Nat) (cond : Bool) : Option Plan := do
  -- (AGORA-1187) each function's top-level deferred blocks in place
  -- (AGORA-1315) …and each copy nurlc never makes a `use` (`copyifUse`)
  let tops := headNF (topLines ls false)
  let fns := (← fnsOfL ls).mapK fun f => (deferExpand (copyifUse tops f)).nf
  -- (AGORA-1187) the library functions the program's own call, each
  -- assumed; one whose stub cannot be built over that program (its
  -- signature is outside the translation) is left out, and the program
  -- made again without it (`__emit`'s first pass)
  -- (a translation with no assumed function, `all` unset, takes no
  -- library function in: `__mod_base_x`)
  -- (AGORA-1305: `cond`, a conditional reading, takes them in even with
  -- none assumed; then, `bw`, it reads their bodies, each elaborated: the
  -- translator reads library bodies only for a term with nothing assumed,
  -- `__translate`)
  let bw := cond && A.isEmpty
  let prog0 := headNF <| progOfS gl bw tops fns (if !cond then (fns.filterK (startsB ·.file stdlibB)).mapK (·.name) else [])
  let s0 ← setupOf gl tops prog0
  -- (each library function's stub over `prog0`, none for the rest)
  -- (AGORA-1305: from its header, `libHdr`)
  let pn0 := prog0.mapK (·.name)
  let st0 := (prog0.zip s0.2.2.1).mapK fun e =>
    if startsB e.1.file stdlibB then fnStubElab tops prog0 s0.2.2.2 (libHdr bw tops pn0 e.1) e.2 else none
  let excl0 := ((prog0.zip st0).filterK fun e => startsB e.1.file stdlibB && e.2.isNone).mapK (·.1.name)
  -- (the program made again without them is probed in turn, until none
  -- more is left out: `settleExcl`)
  let excl ← if excl0.isEmpty then pure [] else settleExcl gl bw tops fns (fns.length + 1) excl0
  -- Where none is left out (nurl-cert's words hold no library function
  -- the translation leaves out: every certificate's), the program is
  -- `prog0`, and its setup and its library functions' stubs are the ones
  -- just made, taken as they are: the same function of the same words,
  -- made once. (Made again, they cost the kernel a sixth of a networked
  -- example's check.)
  let prog := if excl.isEmpty then prog0 else headNF (progOfS gl bw tops fns excl)
  if !A.isEmpty && !(A.allK (· < prog.length) && nodupB A) then none
  -- every library function taken in is assumed, its statements left out,
  -- or (AGORA-1305), reading library bodies, its body the IR holds whole,
  -- elaborated
  -- (AGORA-1307) whole as its body is in the IR (the name's first record in
  -- `fns`, as `progOfS` took it), not as `progOfS` left it: the calls it
  -- keeps of a library function it does not read leave out the foreign
  -- calls `bodyWholeB` asks about
  let wholeB := fun (n : W) => match fns.findK? (·.name == n) with
    | some f => bodyWholeB tops f
    | none => false
  if !(idxFrom 0 prog).allK (fun e => !startsB e.2.file stdlibB || A.containsK e.1 || (bw && wholeB e.2.name)) then none
  -- (AGORA-1068) an `unsafe` function of the program's own is never
  -- translated: its body is vouched for, not proved. It is assumed (a
  -- stub, `A`), or the program is refused. (AGORA-1305: bit 0 of a
  -- library function's flags is the library's, not an `unsafe` the program
  -- vouches for: one whose body the IR holds whole may be elaborated.)
  let wl := ((idxFrom 0 prog).filterK fun e => startsB e.2.file stdlibB && bw && wholeB e.2.name).mapK (·.1)
  if !unsafeOk 0 prog (A ++ wl) then none
  let (thr, svs, tvs, cl) ← if excl.isEmpty then pure s0 else setupOf gl tops prog
  -- (AGORA-2103: what `A` leaves its callers to ask of their own)
  let cl := { cl with rz := raiseOf tops cl prog A }
  pure ⟨tops, idxFrom 0 (prog.zip (svs.zip tvs)), prog, thr, cl, if excl.isEmpty then some st0 else none⟩

/-- One function of the plan: its term, or its stub where it is assumed,
    and the spawns in it. -/
def elabPiece (p : Plan) (A : List Nat) (e : Nat × CoreFn × List (Nat × W) × List Nat) :
    Option (Fn × List (Nat × Nat)) :=
  match p with
  | ⟨tops, _, prog, _, cl, stubs⟩ =>
    if A.containsK e.1 then
      match startsB e.2.1.file stdlibB, stubs with
      | true, some st0 => st0.getD e.1 none
      | _, _ => fnStubElab tops prog cl e.2.1 e.2.2.2
    else fnElab tops prog cl e.2.1 e.2.2.1 e.2.2.2

/-- The rest, from the functions' terms `PW`: the interfaces and the spawn
    wrappers, which follow the functions, and the entry. -/
def elabEnd (gl : Bool) (p : Plan) (T : List (Nat × List Nat)) (PW : List (Fn × List (Nat × Nat))) :
    Option (List (Nat × Ty) × Bool × Prog × Prog × List Nat × Stmt) := do
  let ⟨tops, _, prog, thr, cl, _⟩ := p
  let names := prog.mapK (·.name)
  let mi ← indexOf names kMain
  let spawned := cl.spawned
  let I0 ← (idxFrom cl.base cl.tys).mapM fun e =>
    -- (AGORA-1338: an interface of class `lent`, `lent:` + the type, too:
    -- its codes are the type's, so the union of what they change is)
    ifaceFn cl.tyls cl.dts e.1 e.2 (cl.cu.filterK fun x => wordOf x.1 == (if prefixN stakeB e.2 then e.2.drop 10 else if prefixN sendB e.2 || prefixN takeB e.2 || prefixN lentB e.2 then e.2.drop 5 else e.2))
  -- (step 10) one spawn wrapper per spawned code, after the interfaces
  let recs := (PW.mapK (·.2)).flatten
  let W ← (List.range spawned.length).mapM fun j => (wsigOf recs j).mapK fun σ =>
    -- (AGORA-1368: the wrapper's interface takes the receiver
    -- `inout .replace` — `take:` or `send:take:` — so it calls `callcE`)
    let wtake :=
      if σ >= cl.base then
        match (cl.tys.drop (σ - cl.base)).head? with
        | some cs => prefixN takeB cs || prefixN stakeB cs
        | none => false
      else
        false
    wrapperFn σ wtake
  -- (AGORA-1187) an interface a through-changing code is packed with says so
  -- (a code that spawns one that does is one: its spawn calls the wrapper)
  -- (AGORA-1316) with the parameters `T` marks (`markP`)
  let Fs ← markP T (PW.mapK (·.1))
  let I := thruIfaces Fs I0 W
  let wb := cl.base + cl.tys.length
  -- (AGORA-1639) the globals set at start: what makes each, and its type
  let D ← if gl then declsOf names cl tops else some []
  -- (AGORA-1752) …and the functions that make those that are numbers, last
  let GM := numMakes (wb + spawned.length) D
  pure (GM.1, thr, Fs, I ++ W ++ GM.2, (List.range spawned.length).mapK (wb + ·), .letcall 0 mi [] .skip)

/-- The program's globals set at start, whether it spawns, the program, its
    spawn wrappers and its entry statement. -/
def elabLTG (gl : Bool) (ls : Lines) (A : List Nat) (cond : Bool) (T : List (Nat × List Nat)) :
    Option (List (Nat × Ty) × Bool × Prog × List Nat × Stmt) :=
  match elabPlan gl ls A cond with
  | none => none
  | some p => match p.items.mapM (elabPiece p A) with
    | none => none
    | some PW => match elabEnd gl p T PW with
      | none => none
      | some (D, thr, Fs, R, sp, e) => some (D, thr, Fs ++ R, sp, e)

/-- The same of a program with no global set at start (an `init` line is
    refused). -/
def elabLTA (ls : Lines) (A : List Nat) (cond : Bool := !A.isEmpty) (T : List (Nat × List Nat) := []) :
    Option (Bool × Prog × List Nat × Stmt) :=
  match elabLTG false ls A cond T with
  | some (_, r) => some r
  | none => none

def elabLT (ls : Lines) : Option (Bool × Prog × List Nat × Stmt) := elabLTA ls []

/-- The program and its entry statement, from the words, of a program that
    spawns no thread (A2's checker). -/
def elabL (ls : Lines) : Option (Prog × Stmt) :=
  match elabLT ls with
  | some (false, P, _, e) => some (P, e)
  | _ => none

/-- (step 10) The program, its spawn wrappers and its entry statement, of a
    program that spawns (A3's checker, `C.certOK3B P spawns entry 1`). -/
def elabL3 (ls : Lines) : Option (Prog × List Nat × Stmt) :=
  match elabLT ls with
  | some (true, P, sp, e) => some (P, sp, e)
  | _ => none

/-- (AGORA-1036) Conditional elaboration: builds stubs for the assumed indices `A`. -/
def elabLCond (ls : Lines) (A : List Nat) : Option (Prog × Stmt) :=
  match elabLTA ls A true with
  | some (false, P, _, e) => some (P, e)
  | _ => none

/-- (AGORA-1036) Threaded conditional elaboration: stubs for `A` and spawn wrappers. -/
def elabL3Cond (ls : Lines) (A : List Nat) : Option (Prog × List Nat × Stmt) :=
  match elabLTA ls A true with
  | some (true, P, sp, e) => some (P, sp, e)
  | _ => none

/-- The program and its entry statement, from the IR's words. -/
def elabIR (ir : IR) : Option (Prog × Stmt) := elabL ir

/-- (step 10) The same, for a program that spawns. -/
def elabIR3 (ir : IR) : Option (Prog × List Nat × Stmt) := elabL3 ir

/-- (AGORA-1036) Conditional elaboration from the IR's words. -/
def elabIRCond (ir : IR) (A : List Nat) : Option (Prog × Stmt) := elabLCond ir A

/-- (AGORA-1036) Threaded conditional elaboration from the IR's words. -/
def elabIR3Cond (ir : IR) (A : List Nat) : Option (Prog × List Nat × Stmt) := elabL3Cond ir A

/-- (AGORA-1316) The same with the parameters `T` marked (`markP`), of a
    program with some: whether it spawns, the program, its spawn wrappers
    and its entry statement; conditional where `cond`, with stubs at `A`. -/
def elabIRMarked (ir : IR) (A : List Nat) (cond : Bool) (T : List (Nat × List Nat)) :
    Option (Bool × Prog × List Nat × Stmt) := elabLTA ir A cond T

/-- (AGORA-1639) The same of a program with module globals set at start:
    their declarations, too (A3.6; `C.certOKGB`, `C.certOKGBA`). -/
def elabIRG (ir : IR) (A : List Nat) (cond : Bool) (T : List (Nat × List Nat)) :
    Option (List (Nat × Ty) × Bool × Prog × List Nat × Stmt) := elabLTG true ir A cond T

/-! ### Comparing terms

A2's `Stmt` has no decidable equality (its run-time forms hold a store),
so the terms of the subset are compared by `stmtBeq`, which answers
`false` for every form outside it, and is sound (`stmtBeq_sound`). -/

/-- A2's `Edit` has no decidable equality; the changes of the subset are
    compared by `editBeq` (sound: `editBeq_sound`). -/
def editBeq : Edit → Edit → Bool
  | .push y, .push y' => y == y'
  | .trunc i, .trunc i' => decide (i = i')
  | .set i y, .set i' y' => decide (i = i') && y == y'
  | _, _ => false

theorem editBeq_sound : ∀ a b : Edit, editBeq a b = true → a = b := by
  intro a b h
  cases a <;> cases b <;> simp_all [editBeq]

def stmtBeq : Stmt → Stmt → Bool
  | .skip, b => match b with
    | .skip => true
    | _ => false
  | .seq a1 a2, b => match b with
    | .seq b1 b2 => stmtBeq a1 b1 && stmtBeq a2 b2
    | _ => false
  | .letv x r s, b => match b with
    | .letv y q t => x == y && decide (r = q) && stmtBeq s t
    | _ => false
  | .letcall x f as s, b => match b with
    | .letcall y g bs t => x == y && f == g && decide (as = bs) && stmtBeq s t
    | _ => false
  | .assign x r, b => match b with
    | .assign y q => x == y && decide (r = q)
    | _ => false
  | .ite e a1 a2, b => match b with
    | .ite e' b1 b2 => decide (e = e') && stmtBeq a1 b1 && stmtBeq a2 b2
    | _ => false
  | .block a, b => match b with
    | .block b' => stmtBeq a b'
    | _ => false
  | .exit n, b => match b with
    | .exit m => n == m
    | _ => false
  | .loop a, b => match b with
    | .loop b' => stmtBeq a b'
    | _ => false
  | .push x y, b => match b with
    | .push x' y' => x == x' && y == y'
    | _ => false
  | .free x, b => match b with
    | .free x' => x == x'
    | _ => false
  | .edit t x o, b => match b with
    | .edit t' x' o' => t == t' && x == x' && editBeq o o'
    | _ => false
  | .callc x c j σ zs s, b => match b with
    | .callc x' c' j' σ' zs' t => x == x' && c == c' && j == j' && σ == σ' && decide (zs = zs') && stmtBeq s t
    | _ => false
  | .letd x f r s, b => match b with
    | .letd y g q t => x == y && f == g && decide (r = q) && stmtBeq s t
    | _ => false
  | .callcE x c j zs s, b => match b with
    | .callcE x' c' j' zs' t => x == x' && c == c' && j == j' && decide (zs = zs') && stmtBeq s t
    | _ => false
  | .panic, b => match b with
    | .panic => true
    | _ => false
  | .unpair y x z s, b => match b with
    | .unpair y' x' z' t => y == y' && x == x' && z == z' && stmtBeq s t
    | _ => false
  | _, _ => false

theorem stmtBeq_sound : ∀ a b : Stmt, stmtBeq a b = true → a = b := by
  intro a
  induction a with
  | skip => intro b h; cases b <;> simp_all [stmtBeq]
  | seq a1 a2 ih1 ih2 =>
    intro b h; cases b <;> simp only [stmtBeq, Bool.and_eq_true, Bool.false_eq_true] at h
    obtain ⟨h1, h2⟩ := h; rw [ih1 _ h1, ih2 _ h2]
  | letv x r s ih =>
    intro b h; cases b <;> simp only [stmtBeq, Bool.and_eq_true, Bool.false_eq_true, beq_iff_eq,
      decide_eq_true_eq] at h
    obtain ⟨⟨h1, h2⟩, h3⟩ := h; subst h1; subst h2; rw [ih _ h3]
  | letcall x f as s ih =>
    intro b h; cases b <;> simp only [stmtBeq, Bool.and_eq_true, Bool.false_eq_true, beq_iff_eq,
      decide_eq_true_eq] at h
    obtain ⟨⟨⟨h1, h2⟩, h3⟩, h4⟩ := h; subst h1; subst h2; subst h3; rw [ih _ h4]
  | assign x r =>
    intro b h; cases b <;> simp only [stmtBeq, Bool.and_eq_true, Bool.false_eq_true, beq_iff_eq,
      decide_eq_true_eq] at h
    obtain ⟨h1, h2⟩ := h; subst h1; subst h2; rfl
  | ite e a1 a2 ih1 ih2 =>
    intro b h; cases b <;> simp only [stmtBeq, Bool.and_eq_true, Bool.false_eq_true,
      decide_eq_true_eq] at h
    obtain ⟨⟨h1, h2⟩, h3⟩ := h; subst h1; rw [ih1 _ h2, ih2 _ h3]
  | block a ih =>
    intro b h; cases b <;> simp only [stmtBeq, Bool.false_eq_true] at h
    rw [ih _ h]
  | exit n =>
    intro b h; cases b <;> simp only [stmtBeq, Bool.false_eq_true, beq_iff_eq] at h
    rw [h]
  | loop a ih =>
    intro b h; cases b <;> simp only [stmtBeq, Bool.false_eq_true] at h
    rw [ih _ h]
  | push x y =>
    intro b h; cases b <;> simp only [stmtBeq, Bool.and_eq_true, Bool.false_eq_true, beq_iff_eq] at h
    obtain ⟨h1, h2⟩ := h; subst h1; subst h2; rfl
  | free x =>
    intro b h; cases b <;> simp only [stmtBeq, Bool.false_eq_true, beq_iff_eq] at h
    rw [h]
  | edit t x o =>
    intro b h; cases b <;> simp only [stmtBeq, Bool.and_eq_true, Bool.false_eq_true, beq_iff_eq] at h
    obtain ⟨⟨h1, h2⟩, h3⟩ := h; subst h1; subst h2; rw [editBeq_sound _ _ h3]
  | callc x c j σ zs s ih =>
    intro b h; cases b <;> simp only [stmtBeq, Bool.and_eq_true, Bool.false_eq_true, beq_iff_eq,
      decide_eq_true_eq] at h
    obtain ⟨⟨⟨⟨⟨h1, h2⟩, h3⟩, h4⟩, h5⟩, h6⟩ := h; subst h1; subst h2; subst h3; subst h4; subst h5
    rw [ih _ h6]
  | callcE x c j zs s ih =>
    intro b h; cases b <;> simp only [stmtBeq, Bool.and_eq_true, Bool.false_eq_true, beq_iff_eq,
      decide_eq_true_eq] at h
    obtain ⟨⟨⟨⟨h1, h2⟩, h3⟩, h4⟩, h5⟩ := h; subst h1; subst h2; subst h3; subst h4
    rw [ih _ h5]
  | letd x f r s ih =>
    intro b h; cases b <;> simp only [stmtBeq, Bool.and_eq_true, Bool.false_eq_true, beq_iff_eq,
      decide_eq_true_eq] at h
    obtain ⟨⟨⟨h1, h2⟩, h3⟩, h4⟩ := h; subst h1; subst h2; subst h3; rw [ih _ h4]
  | panic => intro b h; cases b <;> simp_all [stmtBeq]
  | unpair y x z s ih =>
    intro b h; cases b <;> simp only [stmtBeq, Bool.and_eq_true, Bool.false_eq_true, beq_iff_eq] at h
    obtain ⟨⟨⟨h1, h2⟩, h3⟩, h4⟩ := h; subst h1; subst h2; subst h3; rw [ih _ h4]
  | _ => intro b h; simp [stmtBeq] at h

def fnBeq (f g : Fn) : Bool :=
  decide (f.params = g.params) && decide (f.resTy = g.resTy) && f.resOwn == g.resOwn &&
  decide (f.lends = g.lends) && decide (f.rholds = g.rholds) &&
  decide (f.outHolds = g.outHolds) && stmtBeq f.body g.body && f.nvars == g.nvars &&
  decide (f.keeps = g.keeps) &&
  f.resDyn == g.resDyn && decide (f.thru = g.thru) && decide (f.thruPart = g.thruPart)

theorem fnBeq_sound (f g : Fn) (h : fnBeq f g = true) : f = g := by
  cases f; cases g
  simp only [fnBeq, Bool.and_eq_true, decide_eq_true_eq, beq_iff_eq] at h
  obtain ⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨h1, h2⟩, h3⟩, h4⟩, h5⟩, h6⟩, h7⟩, h8⟩, h9⟩, h10⟩, h11⟩, h12⟩ := h
  subst h1 h2 h3 h4 h5 h6 h8 h9 h10 h11 h12
  rw [stmtBeq_sound _ _ h7]

def progBeq : Prog → Prog → Bool
  | [], [] => true
  | f :: fs, g :: gs => fnBeq f g && progBeq fs gs
  | _, _ => false

theorem progBeq_sound : ∀ P Q : Prog, progBeq P Q = true → P = Q
  | [], [], _ => rfl
  | f :: fs, g :: gs, h => by
    simp only [progBeq, Bool.and_eq_true] at h
    rw [fnBeq_sound _ _ h.1, progBeq_sound _ _ h.2]
  | [], _ :: _, h => by simp [progBeq] at h
  | _ :: _, [], h => by simp [progBeq] at h

/-- Does `elab` make exactly the program `P` and the entry `e`?

    Irreducible for the elaborator, not for the kernel: `decide +kernel`
    has the kernel decide it, and when the kernel refuses (a term that is
    not `elabIR`'s), Lean explains the failure by reducing the instance
    again in the elaborator, which on a real core IR takes minutes and
    tens of GB. Irreducible, that stops at once and leaves the kernel's
    error. -/
@[irreducible] def elabIs (ir : IR) (P : Prog) (e : Stmt) : Bool :=
  match elabIR ir with
  | some (Q, e') => progBeq Q P && stmtBeq e' e
  | none => false

/-- `elabIs` on words already read (the witnesses'). -/
@[irreducible] def elabLIs (ls : Lines) (P : Prog) (e : Stmt) : Bool :=
  match elabL ls with
  | some (Q, e') => progBeq Q P && stmtBeq e' e
  | none => false

theorem elabLIs_sound (ls : Lines) (P : Prog) (e : Stmt) (h : elabLIs ls P e = true) :
    elabL ls = some (P, e) := by
  unfold elabLIs at h
  split at h
  · rename_i Q e' heq
    simp only [Bool.and_eq_true] at h
    rw [heq, progBeq_sound _ _ h.1, stmtBeq_sound _ _ h.2]
  · simp at h

/-- (step 10) `elabIs` for a program that spawns: its spawn wrappers too. -/
@[irreducible] def elabIs3 (ir : IR) (P : Prog) (sp : List Nat) (e : Stmt) : Bool :=
  match elabIR3 ir with
  | some (Q, sq, e') => progBeq Q P && sq == sp && stmtBeq e' e
  | none => false

theorem elabIs3_sound (ir : IR) (P : Prog) (sp : List Nat) (e : Stmt) (h : elabIs3 ir P sp e = true) :
    elabIR3 ir = some (P, sp, e) := by
  unfold elabIs3 at h
  split at h
  · rename_i Q sq e' heq
    simp only [Bool.and_eq_true, beq_iff_eq] at h
    obtain ⟨⟨h1, h2⟩, h3⟩ := h
    rw [heq, progBeq_sound _ _ h1, h2, stmtBeq_sound _ _ h3]
  · simp at h

theorem elabIs_sound (ir : IR) (P : Prog) (e : Stmt) (h : elabIs ir P e = true) :
    elabIR ir = some (P, e) := by
  unfold elabIs at h
  split at h
  · rename_i Q e' heq
    simp only [Bool.and_eq_true] at h
    rw [heq, progBeq_sound _ _ h.1, stmtBeq_sound _ _ h.2]
  · simp at h

/-- (AGORA-1036) `elabIs` for a conditional certificate (stubs at `A`). -/
@[irreducible] def elabIsCond (ir : IR) (A : List Nat) (P : Prog) (e : Stmt) : Bool :=
  match elabIRCond ir A with
  | some (Q, e') => progBeq Q P && stmtBeq e' e
  | none => false

theorem elabIsCond_sound (ir : IR) (A : List Nat) (P : Prog) (e : Stmt)
    (h : elabIsCond ir A P e = true) : elabIRCond ir A = some (P, e) := by
  unfold elabIsCond at h
  split at h
  · rename_i Q e' heq
    simp only [Bool.and_eq_true] at h
    rw [heq, progBeq_sound _ _ h.1, stmtBeq_sound _ _ h.2]
  · simp at h

/-- (AGORA-1316) `elabIs` for a term with marked parameters, its own marks
    (`marksOf`) put on the term the words build. -/
@[irreducible] def elabIsMarked (ir : IR) (A : List Nat) (cond thr : Bool) (P : Prog) (sp : List Nat) (e : Stmt) : Bool :=
  match elabIRMarked ir A cond (marksOf P) with
  | some (t, Q, sq, e') => t == thr && progBeq Q P && sq == sp && stmtBeq e' e
  | none => false

theorem elabIsMarked_sound (ir : IR) (A : List Nat) (cond thr : Bool) (P : Prog) (sp : List Nat) (e : Stmt)
    (h : elabIsMarked ir A cond thr P sp e = true) :
    elabIRMarked ir A cond (marksOf P) = some (thr, P, sp, e) := by
  unfold elabIsMarked at h
  split at h
  · rename_i t Q sq e' heq
    simp only [Bool.and_eq_true, beq_iff_eq] at h
    obtain ⟨⟨⟨h0, h1⟩, h2⟩, h3⟩ := h
    rw [heq, h0, progBeq_sound _ _ h1, h2, stmtBeq_sound _ _ h3]
  · simp at h

/-- (AGORA-1639) `elabIsMarked` for a program with globals set at start. -/
@[irreducible] def elabIsG (ir : IR) (A : List Nat) (cond thr : Bool) (D : List (Nat × Ty)) (P : Prog) (sp : List Nat) (e : Stmt) : Bool :=
  match elabIRG ir A cond (marksOf P) with
  | some (E, t, Q, sq, e') => decide (E = D) && t == thr && progBeq Q P && sq == sp && stmtBeq e' e
  | none => false

theorem elabIsG_sound (ir : IR) (A : List Nat) (cond thr : Bool) (D : List (Nat × Ty)) (P : Prog) (sp : List Nat) (e : Stmt)
    (h : elabIsG ir A cond thr D P sp e = true) :
    elabIRG ir A cond (marksOf P) = some (D, thr, P, sp, e) := by
  unfold elabIsG at h
  split at h
  · rename_i E t Q sq e' heq
    simp only [Bool.and_eq_true, beq_iff_eq, decide_eq_true_eq] at h
    obtain ⟨⟨⟨⟨hD, h0⟩, h1⟩, h2⟩, h3⟩ := h
    rw [heq, hD, h0, progBeq_sound _ _ h1, h2, stmtBeq_sound _ _ h3]
  · simp at h

/-- (AGORA-1036) `elabIs3` for a threaded conditional certificate (stubs at `A`). -/
@[irreducible] def elabIs3Cond (ir : IR) (A : List Nat) (P : Prog) (sp : List Nat) (e : Stmt) : Bool :=
  match elabIR3Cond ir A with
  | some (Q, sq, e') => progBeq Q P && sq == sp && stmtBeq e' e
  | none => false

theorem elabIs3Cond_sound (ir : IR) (A : List Nat) (P : Prog) (sp : List Nat) (e : Stmt)
    (h : elabIs3Cond ir A P sp e = true) : elabIR3Cond ir A = some (P, sp, e) := by
  unfold elabIs3Cond at h
  split at h
  · rename_i Q sq e' heq
    simp only [Bool.and_eq_true, beq_iff_eq] at h
    obtain ⟨⟨h1, h2⟩, h3⟩ := h
    rw [heq, progBeq_sound _ _ h1, h2, stmtBeq_sound _ _ h3]
  · simp at h

end C.Elab
