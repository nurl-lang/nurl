module

public import C.Complete3

@[expose] public section

/-! C15's witnesses: a program with an assumed function whose checker
verdict, completion and claims hold, single-threaded and threaded. Apart
from `C/Complete.lean` and `C/Complete3.lean` so that a certificate loads
no witness program (AGORA-1013, AGORA-1040). -/

namespace C

open A2

/-! ### A witness: the hypotheses can hold

`@ seven → i { ^ 7 }  @ main → i { ^ ( seven ) }`, with `seven` (index 0)
assumed: `P` holds its stub, the checker accepts, and the real program
(`seven`'s translated body) is a completion in which `seven` is well-typed.
So the conditional claims are not vacuous: the real program is one of the
programs they speak about. -/

/-- `seven`, as the translation makes it. -/
def condWitnessSeven : Fn :=
  { params := [], resTy := .int, resOwn := false, lends := [], rholds := [],
    outHolds := [], body := (.block (.seq (.assign 0 (.expr .any)) (.exit 0))), nvars := 2 }

/-- `seven`'s stub: its signature, no callees, no change through a borrow. -/
def condWitnessStub : Fn := { condWitnessSeven with body := .seq .skip .panic, nvars := 0 }

def condWitnessMain : Fn :=
  { params := [], resTy := .int, resOwn := false, lends := [], rholds := [],
    outHolds := [], body := (.block (.seq (.letcall 1 0 [] (.assign 0 (.expr .any))) (.exit 0))), nvars := 3 }

def condWitnessP : Prog := [condWitnessStub, condWitnessMain]
def condWitnessReal : Prog := [condWitnessSeven, condWitnessMain]
def condWitnessEntry : Stmt := .letcall 0 1 [] .skip

theorem cond_witness_ok : certOK2BA condWitnessP [0] condWitnessEntry 1 = true := by decide +kernel

/-- An assumed index past the program's end is refused: it could never be
    completed. -/
theorem cond_witness_bad_index : certOK2BA condWitnessP [0, 2] condWitnessEntry 1 = false := by
  decide +kernel

theorem cond_witness_completes : Completes [0] condWitnessP condWitnessReal where
  len := rfl
  keep := by
    intro i hi
    match i with
    | 0 => exact absurd (List.mem_singleton_self 0) hi
    | 1 => rfl
    | _ + 2 => rfl
  stub := by
    intro i hi
    rw [List.mem_singleton] at hi; subst hi
    exact ⟨condWitnessStub, condWitnessSeven, rfl, rfl, rfl, ⟨fun _ => by simp [Stmt.calls, condWitnessStub,
      condWitnessSeven], rfl⟩, .skip, rfl⟩

theorem cond_witness_assumed : AssumedOK [0] condWitnessReal := by
  intro i hi
  rw [List.mem_singleton] at hi; subst hi
  refine ⟨condWitnessSeven, rfl, fnOK2B_sound (f := 0) rfl (by decide +kernel),
    stmtCodesB_sound (by decide +kernel)⟩

/-- The real program never gets stuck, by the conditional claim. -/
theorem cond_witness_safe :
    ∀ m' s', Steps condWitnessReal (emptyMem 1) condWitnessEntry (.ok m' s') → ¬ Stuck condWitnessReal m' s' :=
  cert_safe_cond cond_witness_ok _ cond_witness_completes cond_witness_assumed

/-- Witness for A3 conditional certificates: `seven` (index 0) is both spawned
    and assumed; `certOK3BA` accepts and the conditional claims apply to the
    real program. -/
theorem cond3_witness_ok : certOK3BA condWitnessP [0] [0] condWitnessEntry 1 = true := by
  decide +kernel

theorem cond3_witness_assumed : AssumedOK3 [0] condWitnessReal := by
  intro i hi
  rw [List.mem_singleton] at hi; subst hi
  refine ⟨condWitnessSeven, rfl, fnOK2B_sound (f := 0) rfl (by decide +kernel),
    stmtCodesB_sound (by decide +kernel), stmtGlobsB_sound (by decide +kernel)⟩

theorem cond3_witness_race :
    ∀ C, A3.Reach condWitnessReal (fun f => decide (f ∈ [0])) (A3.Cfg.init condWitnessEntry 1) C →
      ¬ A3.Race condWitnessReal C :=
  cert3_race_cond cond3_witness_ok _ cond_witness_completes cond3_witness_assumed

/-! ### An open stub (AGORA-1644)

`main` calls a function that the term has no picture of, so `main` is an open
stub and the function has no index: `openWitnessP` is `seven` and the stub.
The real program has `main`'s own body and the function, `extra`, past the
term's end. -/

def openWitnessStub : Fn := { condWitnessMain with body := .seq .panic .panic, nvars := 0 }

/-- `main`, calling `seven` and the function past the term's end. -/
def openWitnessMain : Fn :=
  { condWitnessMain with body := .block (.seq (.letcall 1 0 [] (.letcall 2 2 [] (.assign 0 (.expr .any)))) (.exit 0)), nvars := 4 }

/-- It changes an element through a borrow, which nothing in the term says. -/
def openWitnessExtra : Fn :=
  { condWitnessSeven with
    body := .block (.seq (.letv 2 (.new .int) (.letv 3 (.borrow 2) (.edit true 3 (.trunc (.lit 0))))) (.seq (.assign 0 (.expr .any)) (.exit 0))),
    nvars := 4 }

def openWitnessP : Prog := [condWitnessSeven, openWitnessStub]
def openWitnessReal : Prog := [condWitnessSeven, openWitnessMain, openWitnessExtra]

theorem open_witness_ok : certOK2BA openWitnessP [1] condWitnessEntry 1 = true := by decide +kernel

theorem open_witness_completes : CompletesOpen [1] openWitnessP openWitnessReal where
  len := .inr ⟨by decide, by decide⟩
  keep := by
    intro i hi hlt
    match i with
    | 0 => rfl
    | 1 => exact absurd (List.mem_singleton_self 1) hi
    | n + 2 => simp only [openWitnessP, List.length_cons, List.length_nil] at hlt; omega
  stub := by
    intro i hi
    rw [List.mem_singleton] at hi; subst hi
    exact ⟨openWitnessStub, openWitnessMain, rfl, rfl, rfl, .inl rfl, .panic, rfl⟩

theorem open_witness_assumed : AssumedOK (openA [1] openWitnessP openWitnessReal) openWitnessReal := by
  intro i hi
  rcases mem_openA.mp hi with h | ⟨h1, h2⟩
  · rw [List.mem_singleton] at h; subst h
    exact ⟨openWitnessMain, rfl, fnOK2B_sound (f := 1) rfl (by decide +kernel), stmtCodesB_sound (by decide +kernel)⟩
  · have : i = 2 := by simp only [openWitnessP, openWitnessReal, List.length_cons, List.length_nil] at h1 h2; omega
    subst this
    exact ⟨openWitnessExtra, rfl, fnOK2B_sound (f := 2) rfl (by decide +kernel), stmtCodesB_sound (by decide +kernel)⟩

/-- The real program, one function longer than the term, never gets stuck. -/
theorem open_witness_safe :
    ∀ m' s', Steps openWitnessReal (emptyMem 1) condWitnessEntry (.ok m' s') → ¬ Stuck openWitnessReal m' s' :=
  cert_safe_open open_witness_ok _ open_witness_completes open_witness_assumed

/-- A function that calls an open stub has read nothing of it, so the checker
    refuses the program; so it does one whose open stub takes a parameter,
    whatever the entry hands it. -/
theorem open_witness_called_refused :
    certOK2BA [{ condWitnessMain with body := .block (.seq (.letcall 1 1 [] (.assign 0 (.expr .any))) (.exit 0)) }, openWitnessStub]
      [1] condWitnessEntry 1 = false := by decide +kernel

theorem open_witness_params_refused :
    certOK2BA [condWitnessSeven, { openWitnessStub with params := [(.inp, .int)] }] [1] (.letcall 0 0 [] .skip) 1 = false := by
  decide +kernel

/-! ### A spawned closure's capture given to a `sink` (AGORA-1368)

`cap_sink2.nu` spawns a closure that captures a `Mutex` and gives it to
`Mutex_drop`, whose parameter is a `sink`. The capture moves into the
closure's environment at the spawn and out of it, into the callee, at the
one run: the environment is an option of the capture, the code takes it
`inout .replace` and takes the capture out (`RhsT.takeS`, AGORA-1054; a
second take panics, `EvalR.takeSP`, as nurlc's later run does), and the
spawn wrapper calls the code with `callcE` (A2-envhand) through an
interface that takes the receiver `inout .replace` at class `send`.

The two terms below pin both sides at the model level, whatever the
translator emits: the run-once shape is accepted, and the shape tolean.nu
made before AGORA-1368 — the interface at class `any` (the `take:` key
alone) and the wrapper calling it with `callc` — stays refused. The fix
changed the translator, not the checker. -/

/-- The shared part of the two terms: `mutex_new` and `Mutex_drop`
    assumed, the closure's code, `main`, and the plain interface. -/
def capSinkFn0 : Fn :=
  { params := [], resTy := (.cell .int), resOwn := true, lends := [], rholds := [],
    outHolds := [], body := (.seq .skip .panic), nvars := 0 }
def capSinkFn1 : Fn :=
  { params := [(.sink, (.cell .int))], resTy := .int, resOwn := false, lends := [], rholds := [],
    outHolds := [], body := (.seq .skip .panic), nvars := 0 }
def capSinkCode : Fn :=
  { params := [((.inout .replace), (.sum .int (.cell .int)))], resTy := .int, resOwn := false, lends := [], rholds := [],
    outHolds := [], body := (.block (.letv 2 (.take 0) (.seq (.letcall 4 1 [2] .skip) (.assign 1 (.expr (.lit 0)))))), nvars := 6 }
def capSinkMain : Fn :=
  { params := [], resTy := .int, resOwn := false, lends := [], rholds := [],
    outHolds := [], body := (.block (.seq (.letcall 1 0 [] (.letv 2 (.var 1) (.letv 12 (.inr .int 2) (.letv 3 (.pack [2] (.sum .int (.cell .int)) [5] 12 []) (.letcall 10 6 [3] (.letv 11 (.expr (.lit 0)) (.letv 4 (.inr .int 11) (.letv 5 (.var 4) (.letv 6 (.expr .any) (.seq (.ite (.isl 5) (.letv 8 (.getl 5) .skip) (.letv 7 (.getr 5) (.letv 9 (.expr (.var 7)) .skip))) (.assign 0 (.expr .any)))))))))))) (.exit 0))), nvars := 14 }
def capSinkIfaceAny : Fn :=
  { params := [(.inp, (.fn [4] .any))], resTy := .int, resOwn := false, lends := [], rholds := [],
    outHolds := [], body := (.block (.seq (.assign 1 (.expr (.lit 0))) (.exit 0))), nvars := 2 }

/-- The run-once interface at class `send` (the `send:take:` key) and the
    wrapper that calls it with `callcE`. -/
def capSinkIfaceTake : Fn :=
  { params := [((.inout .replace), (.fn [5] .send))], resTy := .int, resOwn := false, lends := [], rholds := [],
    outHolds := [], body := (.block (.seq (.assign 1 (.expr (.lit 0))) (.exit 0))), nvars := 2 }
def capSinkWrapperE : Fn :=
  { params := [(.sink, (.fn [5] .send))], resTy := .int, resOwn := false, lends := [], rholds := [],
    outHolds := [], body := (.block (.seq (.callcE 2 0 0 [] .skip) (.seq (.assign 1 (.expr (.lit 0))) (.exit 0)))), nvars := 3 }

/-- The pre-AGORA-1368 interface (the `take:` key alone, class `any`) and
    wrapper (calling it with `callc`, which asks a lent receiver). -/
def capSinkIfaceTakeAny : Fn :=
  { params := [((.inout .replace), (.fn [5] .any))], resTy := .int, resOwn := false, lends := [], rholds := [],
    outHolds := [], body := (.block (.seq (.assign 1 (.expr (.lit 0))) (.exit 0))), nvars := 2 }
def capSinkWrapperC : Fn :=
  { params := [(.sink, (.fn [5] .send))], resTy := .int, resOwn := false, lends := [], rholds := [],
    outHolds := [], body := (.block (.seq (.callc 2 0 0 5 [] .skip) (.seq (.assign 1 (.expr (.lit 0))) (.exit 0)))), nvars := 3 }

def capSinkP (iface wrapper : Fn) : Prog :=
  [capSinkFn0, capSinkFn1, capSinkCode, capSinkMain, capSinkIfaceAny, iface, wrapper]
def capSinkEntry : Stmt := .letcall 0 3 [] .skip

/-- The run-once shape is accepted: the capture moves out of the option
    environment into the `sink` parameter, and the wrapper hands the
    environment over (`callcE`). -/
theorem capSink_witness_ok : certOK3BA (capSinkP capSinkIfaceTake capSinkWrapperE) [6] [0, 1] capSinkEntry 1 = true := by
  decide +kernel

/-- The pre-AGORA-1368 shape stays refused: the interface at class `any`
    makes the packed closure `.any`, which the wrapper's `send` parameter
    does not take, and `callc` asks a receiver lent where the interface
    takes it `inout .replace`. No weakening of the checker admits it. -/
theorem capSink_witness_refused : certOK3BA (capSinkP capSinkIfaceTakeAny capSinkWrapperC) [6] [0, 1] capSinkEntry 1 = false := by
  decide +kernel

end C
