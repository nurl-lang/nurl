module

public import C.Caps3
public import C.Complete3
import A3.ClaimFull

@[expose] public section

/-! C for a program with module globals set at start (AGORA-1639; A3.6).

`: ( Locked T ) g ( make )` runs `make` before `main`, and the binary never
releases what `g` holds. The model has both: `A3.Made` is the phase that runs
the `make`s in order, and `A3.NoLeak` leaves exactly what the globals reach.
The claims here are A3's for a program with the declarations `D`, also where
it spawns no thread: each `make` is safe on the store the earlier ones left,
and the entry statement is safe, race-free and leak-free from every start the
make phase can end in.

`A3.Made` models `make`s that spawn no thread: with one that does, the phase
would never end and the claims from its end would say nothing. So the verdict
asks that no run of a `make` can enter a spawned function (`makeFns`), and the
claim says that each stays one thread.

Apart from `C/Cert3.lean`, so that a certificate of a program with no such
global loads none of it. -/

namespace C

open A2

/-- A program's globals as Program.lean writes them (the function that makes
    each, and its type), as A3.6 declares them. -/
def decls (D : List (Nat × Ty)) : List A3.Decl := D.map fun d => ⟨d.1, d.2⟩

/-- What the claims say of a program `P` with spawned functions `sp`, module
    globals `D` and entry statement `s` over `nv` slots. -/
structure ClaimG (P : Prog) (sp : List Nat) (D : List A3.Decl) (s : Stmt) (nv : Nat) : Prop where
  /-- each `make`, on every store the earlier ones can leave: safe, race-free
      and one thread -/
  make : ∀ i G d, A3.Made P (fun f => decide (f ∈ sp)) D i G → D[i]? = some d →
    A3.MemorySafe P (fun f => decide (f ∈ sp)) (A3.Cfg.start G (A3.makeStmt i d) 1) ∧
    A3.RaceFree P (fun f => decide (f ∈ sp)) (A3.Cfg.start G (A3.makeStmt i d) 1) ∧
    ∀ C, A3.Reach P (fun f => decide (f ∈ sp)) (A3.Cfg.start G (A3.makeStmt i d) 1) C → C.ths.length = 1
  /-- `M.safe`: from every start the make phase can end in, no thread of any
      reachable configuration is stuck -/
  safe : ∀ G, A3.Made P (fun f => decide (f ∈ sp)) D D.length G →
    A3.MemorySafe P (fun f => decide (f ∈ sp)) (A3.Cfg.start G s nv)
  /-- `M.race` -/
  race : ∀ G, A3.Made P (fun f => decide (f ∈ sp)) D D.length G →
    A3.RaceFree P (fun f => decide (f ∈ sp)) (A3.Cfg.start G s nv)
  /-- `M.leak`: once every thread has finished, what is left is what the
      globals reach -/
  leak : ∀ G, A3.Made P (fun f => decide (f ∈ sp)) D D.length G →
    A3.NoLeak P (fun f => decide (f ∈ sp)) (A3.Cfg.start G s nv)

theorem ClaimG.safes {P : Prog} {sp : List Nat} {D : List A3.Decl} {s : Stmt} {nv : Nat} (h : ClaimG P sp D s nv) :
    (∀ i G d, A3.Made P (fun f => decide (f ∈ sp)) D i G → D[i]? = some d →
      A3.MemorySafe P (fun f => decide (f ∈ sp)) (A3.Cfg.start G (A3.makeStmt i d) 1) ∧
      ∀ C, A3.Reach P (fun f => decide (f ∈ sp)) (A3.Cfg.start G (A3.makeStmt i d) 1) C → C.ths.length = 1) ∧
    ∀ G, A3.Made P (fun f => decide (f ∈ sp)) D D.length G →
      A3.MemorySafe P (fun f => decide (f ∈ sp)) (A3.Cfg.start G s nv) :=
  ⟨fun i G d h1 h2 => ⟨(h.make i G d h1 h2).1, (h.make i G d h1 h2).2.2⟩, h.safe⟩

theorem ClaimG.races {P : Prog} {sp : List Nat} {D : List A3.Decl} {s : Stmt} {nv : Nat} (h : ClaimG P sp D s nv) :
    (∀ i G d, A3.Made P (fun f => decide (f ∈ sp)) D i G → D[i]? = some d →
      A3.RaceFree P (fun f => decide (f ∈ sp)) (A3.Cfg.start G (A3.makeStmt i d) 1)) ∧
    ∀ G, A3.Made P (fun f => decide (f ∈ sp)) D D.length G →
      A3.RaceFree P (fun f => decide (f ∈ sp)) (A3.Cfg.start G s nv) :=
  ⟨fun i G d h1 h2 => (h.make i G d h1 h2).2.1, h.race⟩

/-! ### A `make` runs on one thread -/

theorem cfgFns_start {A : Nat → Prop} {G : A3.Globs} {s : Stmt} (hB : BlkFns A G.blk) (hs : s.fnsIn A) (nv : Nat) :
    A3.CfgFns A (A3.Cfg.start G s nv) := by
  refine ⟨fun t ht => ?_, hB⟩
  simp only [A3.Cfg.start, List.mem_singleton] at ht
  subst ht
  exact ⟨fun _ _ _ h => (by cases h), hs⟩

theorem makeStmt_fnsIn {A : Nat → Prop} {i : Nat} {d : A3.Decl} (h : A d.make) : (A3.makeStmt i d).fnsIn A :=
  ⟨h, trivial⟩

/-- The blocks the make phase leaves hold no code outside `A`. -/
theorem made_blkFns {A : Nat → Prop} {P : Prog} {spawn : Nat → Bool} {D : List A3.Decl} (hP : ProgFns A P)
    (hD : ∀ d ∈ D, A d.make) {i : Nat} {G : A3.Globs} (h : A3.Made P spawn D i G) : BlkFns A G.blk := by
  induction h with
  | nil => exact ⟨fun _ _ h => (by cases h), fun _ _ h => (by cases h)⟩
  | make _ hd hr _ _ ih =>
    exact (hr.fns hP (cfgFns_start ih (makeStmt_fnsIn (hD _ (List.mem_of_getElem? hd))) 1)).2

theorem csettle_ths {P : Prog} {i : Nat} {C C' : A3.Cfg} (h : A3.CSettle P i C C') : C'.ths.length = C.ths.length := by
  induction h with
  | done _ => rfl
  | reap _ _ _ _ ih => rw [ih]; simp [A3.Cfg.sweepD, A3.Cfg.put]

/-- Where no thread names a spawned function, a step makes no thread. -/
theorem tstep_ths {A : Nat → Prop} {P : Prog} {spawn : Nat → Bool} (hsp : ∀ f, spawn f = true → ¬ A f) {C C' : A3.Cfg}
    (h : A3.TStep P spawn C C') (hc : A3.CfgFns A C) : C'.ths.length = C.ths.length := by
  cases h with
  | thread _ _ _ hse => rw [csettle_ths hse]; simp [A3.Cfg.sweepD, A3.Cfg.put]
  | spawn ht hr hs _ _ _ _ => exact absurd (hr.fns (hc.view ht).2).1.1 (hsp _ hs)
  | spawnFail _ _ _ _ _ _ _ => simp

theorem reach_ths {A : Nat → Prop} {P : Prog} {spawn : Nat → Bool} (hP : ProgFns A P)
    (hsp : ∀ f, spawn f = true → ¬ A f) {C C' : A3.Cfg}
    (h : A3.Reach P spawn C C') (hc : A3.CfgFns A C) : C'.ths.length = C.ths.length := by
  induction h with
  | refl => rfl
  | step hst _ ih => rw [ih (hst.fns hP hc), tstep_ths hsp hst hc]

/-- The functions a run from the functions `w` can enter, newest first. (Not
    trusted: `makesOKB` checks that the list is closed. None is missed for
    want of fuel: a list cut short is not closed.) -/
def closeFns (P : Prog) : Nat → List Nat → List Nat → List Nat
  | 0, _, seen => seen
  | _, [], seen => seen
  | n + 1, f :: w, seen =>
    if seen.contains f then closeFns P n w seen
    else closeFns P n ((match fnOf P f with | some fn => fnNames fn | none => []) ++ w) (f :: seen)

/-- The functions a run of a `make` of `D` can enter. -/
def makeFns (P : Prog) (D : List A3.Decl) : List Nat := closeFns P 1000000 (D.map (·.make)) []

/-- `L` holds the `make`s of `D` and what they can enter, and nothing that is
    spawned. -/
def makesOKB (P : Prog) (sp : List Nat) (D : List A3.Decl) (L : List Nat) : Bool :=
  D.all (fun d => decide (d.make ∈ L)) && progFnsB P L && sp.all (fun f => !decide (f ∈ L))

theorem makes_single {P : Prog} {sp L : List Nat} {D : List A3.Decl} (hP : ProgFns (· ∈ L) P)
    (hD : ∀ d ∈ D, d.make ∈ L) (hs : ∀ f ∈ sp, f ∉ L) {i : Nat} {G : A3.Globs} {d : A3.Decl}
    (h : A3.Made P (fun f => decide (f ∈ sp)) D i G) (hd : D[i]? = some d) :
    ∀ C, A3.Reach P (fun f => decide (f ∈ sp)) (A3.Cfg.start G (A3.makeStmt i d) 1) C → C.ths.length = 1 :=
  fun _ hr => reach_ths hP (fun f hf => hs f (by simpa using hf)) hr
    (cfgFns_start (made_blkFns hP hD h) (makeStmt_fnsIn (hD d (List.mem_of_getElem? hd))) 1)

/-- The checker's whole verdict on program `P` with spawned functions `sp`,
    module globals `D` and entry statement `s` over `nv` slots. -/
def certOKGB (P : Prog) (sp : List Nat) (D : List A3.Decl) (s : Stmt) (nv : Nat) : Bool :=
  certOK2B P s nv && spawnOKB P sp && declsOKB P D && progGlobsB P (A3.declTy D) && stmtGlobsB (A3.declTy D) s &&
    makesOKB P sp D (makeFns P D)

theorem makesOKB_parts {P : Prog} {sp : List Nat} {D : List A3.Decl} {L : List Nat} (h : makesOKB P sp D L = true) :
    (∀ d ∈ D, d.make ∈ L) ∧ ProgFns (· ∈ L) P ∧ ∀ f ∈ sp, f ∉ L := by
  simp only [makesOKB, Bool.and_eq_true, List.all_eq_true, decide_eq_true_eq, Bool.not_eq_true',
    decide_eq_false_iff_not] at h
  exact ⟨h.1.1, progFnsB_sound h.1.2, h.2⟩

theorem certOKGB_claim {P : Prog} {sp : List Nat} {D : List A3.Decl} {s : Stmt} {nv : Nat}
    (h : certOKGB P sp D s nv = true) : ClaimG P sp D s nv := by
  simp only [certOKGB, Bool.and_eq_true] at h
  obtain ⟨⟨⟨⟨⟨h2, hsp⟩, hD⟩, hpg⟩, hsg⟩, hmk⟩ := h
  obtain ⟨hmD, hmP, hms⟩ := makesOKB_parts hmk
  obtain ⟨hP, ⟨Δ, hc⟩, hsc, hs, hv⟩ := certOK2B_parts h2
  obtain ⟨hm, hrun⟩ := checked_claim_made_full hP hsp hD hpg hc hsc hsg hs hv
  exact ⟨fun i G d h1 h2 => ⟨(hm i G d h1 h2).1, (hm i G d h1 h2).2.1, makes_single hmP hmD hms h1 h2⟩,
    fun G hG => (hrun G hG).1, fun G hG => (hrun G hG).2.1, fun G hG => (hrun G hG).2.2.1⟩

/-! ### Conditional: with assumed functions -/

theorem DeclsOK.complete {A : List Nat} {P P' : Prog} {D : List A3.Decl}
    (hc : CompletesO A P P') (h : A3.DeclsOK P D) : A3.DeclsOK P' D := by
  intro g d hd
  obtain ⟨hs, fn, hfn, hp, hr, ho⟩ := h g d hd
  obtain ⟨fn', hfn', hsig, -⟩ := hc.fn_at hfn
  exact ⟨hs, fn', hfn', hsig.params ▸ hp, hsig.resTy ▸ hr, hsig.resOwn ▸ ho⟩

/-- The assumed functions of a completion `P'` of `P` are well-typed, keep
    their code invariant, and read a module global only at its declared type;
    and one a `make` can enter names, as its stub does, only functions the
    `make`s can enter, so it spawns no thread of the program's. -/
def AssumedOKG (A : List Nat) (P : Prog) (D : List A3.Decl) (P' : Prog) : Prop :=
  ∀ i ∈ A, ∃ fn, P'[i]? = some fn ∧ FnOK P' fn ∧ fn.body.codesOK P' ∧
    fn.body.globsAt (A3.declTy D) ∧ (i ∈ makeFns P D → fn.fnsIn (· ∈ makeFns P D))

theorem AssumedOKG.toAssumedOK {A : List Nat} {P : Prog} {D : List A3.Decl} {P' : Prog} (h : AssumedOKG A P D P') :
    AssumedOK A P' :=
  fun i hi => let ⟨fn, hf, hok, hc, _⟩ := h i hi; ⟨fn, hf, hok, hc⟩

/-- `certOKGB` with the functions `A` assumed. -/
def certOKGBA (P : Prog) (sp A : List Nat) (D : List A3.Decl) (s : Stmt) (nv : Nat) : Bool :=
  certOK2BA P A s nv && spawnOKB P sp && declsOKB P D && progGlobsB P (A3.declTy D) &&
    stmtGlobsB (A3.declTy D) s && makesOKB P sp D (makeFns P D)

/-- The claims of a program with globals and an open stub (AGORA-1644): `ex`
    are the functions that the code past the program's own spawns; a `make`
    enters none of them. -/
theorem certOKGBA_open {P P' : Prog} {sp ex A : List Nat} {D : List A3.Decl} {s : Stmt} {nv : Nat}
    (h : certOKGBA P sp A D s nv = true) (hc : CompletesOpen A P P') (ha : AssumedOKG (openA A P P') P D P')
    (hex : A3.SpawnOK P' (fun f => decide (f ∈ ex))) (hxm : ∀ f ∈ ex, f ∉ makeFns P D) :
    ClaimG P' (sp ++ ex) D s nv := by
  simp only [certOKGBA, Bool.and_eq_true] at h
  obtain ⟨⟨⟨⟨⟨h2, hsp⟩, hD⟩, hpg⟩, hsg⟩, hmk⟩ := h
  obtain ⟨hmD, hmP, hms⟩ := makesOKB_parts hmk
  obtain ⟨hc, hok, hcodes, ⟨Δ, ht⟩, hs, hsc, hv⟩ := certOK2BA_open h2 hc ha.toAssumedOK
  have hms' : ∀ f ∈ sp ++ ex, f ∉ makeFns P D := fun f hf => (List.mem_append.mp hf).elim (hms f) (hxm f)
  have hmP' : ProgFns (· ∈ makeFns P D) P' := by
    intro f fn hf hL
    by_cases hA : f ∈ openA A P P'
    · obtain ⟨fn', hf', _, _, _, hn⟩ := ha f hA
      rw [hf] at hf'; cases hf'; exact hn hL
    · obtain ⟨hA, hlt⟩ := not_openA hA (List.getElem?_eq_some_iff.mp hf).1
      exact hmP f fn (hc.keep f hA hlt ▸ hf) hL
  have hSp' : A3.SpawnOK P' (fun f => decide (f ∈ sp ++ ex)) :=
    SpawnOK.append (SpawnOK.complete hc (spawnOKB_sound hsp)) hex
  have hPG' : ProgGlobs P' (A3.declTy D) := by
    intro fn hfn
    obtain ⟨i, hlt, hget⟩ := List.mem_iff_getElem.mp hfn
    have hi : P'[i]? = some fn := by rw [List.getElem?_eq_getElem hlt, hget]
    by_cases hA : i ∈ openA A P P'
    · obtain ⟨fn', hf', _, _, hg', _⟩ := ha i hA
      rw [hi] at hf'; cases hf'; exact hg'
    · obtain ⟨hA, hlt'⟩ := not_openA hA hlt
      have hk := hc.keep i hA hlt'
      rw [hi] at hk
      exact progGlobsB_sound hpg fn (List.mem_of_getElem? hk.symm)
  obtain ⟨hm, hrun⟩ := A3.claim_made_full P' _ D s Δ nv hok hcodes hSp'
    (DeclsOK.complete hc (declsOKB_sound hD)) hPG' ht hs hsc (stmtGlobsB_sound hsg) hv
  exact ⟨fun i G d h1 h2 => ⟨(hm i G d h1 h2).1, (hm i G d h1 h2).2.1, makes_single hmP' hmD hms' h1 h2⟩,
    fun G hG => (hrun G hG).1, fun G hG => (hrun G hG).2.1, fun G hG => (hrun G hG).2.2.1⟩

theorem certOKGBA_claim {P P' : Prog} {sp A : List Nat} {D : List A3.Decl} {s : Stmt} {nv : Nat}
    (h : certOKGBA P sp A D s nv = true) (hc : Completes A P P') (ha : AssumedOKG A P D P') :
    ClaimG P' sp D s nv := by
  have := certOKGBA_open (ex := []) h hc.toOpen (openA_same hc.len ▸ ha) (fun f hf => by simp at hf)
    (fun f hf => by simp at hf)
  simpa using this

/-! ### A global with no place in the term (AGORA-1644)

Where the function that makes a global has no term (it can be neither
translated nor assumed), nor has the global a type A2 has a picture of, its
declaration is a **hole**: the term says that there is a global there and
nothing else of it. A function that reads it has no term either, so none that
is checked does (`declTyH`: a hole has no type to read at). The claims are
then over every filling of the holes (`Fills`): whatever declaration stands
there, made by a function of the code past the program's own, well-typed like
the rest of it, whose `make` spawns no thread (`HolesOK`). -/

-- (more names, and more globals, than a body uses)

theorem _root_.A2.Rhs.fnsIn.mono {A B : Nat → Prop} (h : ∀ f, A f → B f) {r : Rhs} (hr : r.fnsIn A) : r.fnsIn B := by
  cases r <;> first
    | trivial
    | exact fun f hf => h f (hr f hf)
    | exact fun f u hf => h f (hr f u hf)

theorem _root_.A2.Stmt.fnsIn.mono {A B : Nat → Prop} (h : ∀ f, A f → B f) {s : Stmt} (hs : s.fnsIn A) : s.fnsIn B := by
  induction s with
  | seq a b iha ihb => exact ⟨iha hs.1, ihb hs.2⟩
  | ite _ a b iha ihb => exact ⟨iha hs.1, ihb hs.2⟩
  | letv _ r s ih => exact ⟨Rhs.fnsIn.mono h hs.1, ih hs.2⟩
  | assign _ r => exact Rhs.fnsIn.mono h hs
  | _ => first
    | trivial
    | (rename_i ih; first
        | exact ih hs
        | exact ⟨h _ hs.1, ih hs.2⟩
        | exact ⟨h _ hs.1, Rhs.fnsIn.mono h hs.2.1, ih hs.2.2⟩
        | exact ⟨fun f u hf => h f (hs.1 f u hf), ih hs.2⟩)

theorem _root_.A2.Fn.fnsIn.mono {A B : Nat → Prop} (h : ∀ f, A f → B f) {fn : Fn} (hf : fn.fnsIn A) : fn.fnsIn B :=
  ⟨hf.1.mono h, fun g hg => h g (hf.2 g hg)⟩

theorem _root_.A2.Rhs.globAt.mono {G G' : GTy} (h : ∀ g t, G g = some t → G' g = some t) {r : Rhs} (hr : r.globAt G) :
    r.globAt G' := by
  cases r <;> first | exact h _ _ hr | trivial

theorem _root_.A2.Stmt.globsAt.mono {G G' : GTy} (h : ∀ g t, G g = some t → G' g = some t) {s : Stmt}
    (hs : s.globsAt G) : s.globsAt G' := by
  induction s <;> simp_all [Stmt.globsAt] <;> (try constructor) <;>
    first | exact Rhs.globAt.mono h (by assumption) | exact Rhs.globAt.mono h (And.left (by assumption)) | simp_all

/-- The global type environment of `D` with holes at `H`: a hole has no
    type, so no body that is checked reads it. -/
def declTyH (H : List Nat) (D : List A3.Decl) : GTy := fun g => if H.contains g then none else A3.declTy D g

/-- The declarations that are no holes. -/
def filled (H : List Nat) (D : List A3.Decl) : List A3.Decl :=
  (D.zipIdx.filter fun d => !H.contains d.2).map (·.1)

theorem mem_filled {H : List Nat} {D : List A3.Decl} {g : Nat} {d : A3.Decl} (hd : D[g]? = some d)
    (hg : g ∉ H) : d ∈ filled H D := by
  refine List.mem_map.mpr ⟨(d, g), List.mem_filter.mpr ⟨List.mem_zipIdx_iff_getElem?.mpr hd, ?_⟩, rfl⟩
  simpa using hg

/-- **`D'` fills the holes `H` of `D`**: as many declarations, the same ones
    but at the holes. -/
structure Fills (H : List Nat) (D D' : List A3.Decl) : Prop where
  len  : D'.length = D.length
  keep : ∀ g, g ∉ H → D'[g]? = D[g]?

/-- What the claims assume of what fills the holes: each declaration there is
    one A3.6 takes (its `make` a function of `P'` with no parameter that hands
    back an owned value of the declared type, one that synchronises itself),
    and the functions `M` that such a `make` can enter are none that is
    spawned. -/
structure HolesOK (P' : Prog) (sp H M : List Nat) (D' : List A3.Decl) : Prop where
  decl  : ∀ g ∈ H, ∀ d, D'[g]? = some d → d.make ∈ M ∧ d.ty.sync = true ∧
    ∃ fn, P'[d.make]? = some fn ∧ fn.params = [] ∧ fn.resTy = d.ty ∧ fn.resOwn = true
  names : ProgFns (· ∈ M) P'
  alone : ∀ f ∈ sp, f ∉ M

/-- `AssumedOKG` with holes at `H`, filled as in `D'`: a function that is
    assumed may read what fills them, at its type. -/
def AssumedOKGH (A : List Nat) (P : Prog) (H : List Nat) (D D' : List A3.Decl) (P' : Prog) : Prop :=
  ∀ i ∈ A, ∃ fn, P'[i]? = some fn ∧ FnOK P' fn ∧ fn.body.codesOK P' ∧
    fn.body.globsAt (A3.declTy D') ∧
    (i ∈ makeFns P (filled H D) → fn.fnsIn (· ∈ makeFns P (filled H D)))

/-- `certOKGBA` with holes at `H`. -/
def certOKGHA (P : Prog) (sp A H : List Nat) (D : List A3.Decl) (s : Stmt) (nv : Nat) : Bool :=
  certOK2BA P A s nv && spawnOKB P sp && declsOKB P (filled H D) && progGlobsB P (declTyH H D) &&
    stmtGlobsB (declTyH H D) s && makesOKB P sp (filled H D) (makeFns P (filled H D))

theorem declTyH_fills {H : List Nat} {D D' : List A3.Decl} (hf : Fills H D D') {g : Nat} {t : Ty}
    (h : declTyH H D g = some t) : A3.declTy D' g = some t := by
  unfold declTyH at h
  split at h
  · cases h
  · rename_i hg
    unfold A3.declTy at h ⊢
    rw [hf.keep g (by simpa using hg)]; exact h

/-- **The claims of a program with holes among its globals**: for every
    completion with more functions (`CompletesOpen`), and every filling of the
    holes, what is checked keeps each `make` and the program after them
    memory-safe, race-free and leak-free. -/
theorem certOKGHA_open {P P' : Prog} {sp ex A H M : List Nat} {D D' : List A3.Decl} {s : Stmt} {nv : Nat}
    (h : certOKGHA P sp A H D s nv = true) (hc : CompletesOpen A P P') (hfl : Fills H D D')
    (ha : AssumedOKGH (openA A P P') P H D D' P')
    (hh : HolesOK P' (sp ++ ex) H M D')
    (hex : A3.SpawnOK P' (fun f => decide (f ∈ ex))) (hxm : ∀ f ∈ ex, f ∉ makeFns P (filled H D)) :
    ClaimG P' (sp ++ ex) D' s nv := by
  simp only [certOKGHA, Bool.and_eq_true] at h
  obtain ⟨⟨⟨⟨⟨h2, hsp⟩, hD⟩, hpg⟩, hsg⟩, hmk⟩ := h
  obtain ⟨hmD, hmP, hms⟩ := makesOKB_parts hmk
  obtain ⟨hc, hok, hcodes, ⟨Δ, ht⟩, hs, hsc, hv⟩ := certOK2BA_open h2 hc
    (fun i hi => let ⟨fn, hf, hok, hcd, _⟩ := ha i hi; ⟨fn, hf, hok, hcd⟩)
  have hty : ∀ g t, declTyH H D g = some t → A3.declTy D' g = some t := fun _ _ => declTyH_fills hfl
  -- what the `make`s can enter: the program's own list, and `M`
  let L := makeFns P (filled H D) ++ M
  have hL : ProgFns (· ∈ L) P' := by
    intro f fn hf hfL
    rcases List.mem_append.mp hfL with hfl' | hfM
    · refine Fn.fnsIn.mono (A := (· ∈ makeFns P (filled H D))) (fun g hg => List.mem_append_left _ hg) ?_
      by_cases hA : f ∈ openA A P P'
      · obtain ⟨fn', hf', _, _, _, hn⟩ := ha f hA
        rw [hf] at hf'; cases hf'; exact hn hfl'
      · obtain ⟨hA, hlt⟩ := not_openA hA (List.getElem?_eq_some_iff.mp hf).1
        exact hmP f fn (hc.keep f hA hlt ▸ hf) hfl'
    · exact Fn.fnsIn.mono (A := (· ∈ M)) (fun g hg => List.mem_append_right _ hg) (hh.names f fn hf hfM)
  have hms' : ∀ f ∈ sp ++ ex, f ∉ L := fun f hf hfL => by
    rcases List.mem_append.mp hfL with h1 | h1
    · exact (List.mem_append.mp hf).elim (fun h => hms f h h1) (fun h => hxm f h h1)
    · exact hh.alone f hf h1
  have hdecl : ∀ (g : Nat) (d : A3.Decl), D'[g]? = some d → d.make ∈ L ∧ d.ty.sync = true ∧
      ∃ fn, P'[d.make]? = some fn ∧ fn.params = [] ∧ fn.resTy = d.ty ∧ fn.resOwn = true := by
    intro g d hd
    by_cases hg : g ∈ H
    · obtain ⟨h1, h2⟩ := hh.decl g hg d hd; exact ⟨List.mem_append_right _ h1, h2⟩
    · have hmem := mem_filled (hfl.keep g hg ▸ hd) hg
      obtain ⟨j, hj⟩ := List.getElem?_of_mem hmem
      exact ⟨List.mem_append_left _ (hmD d hmem), DeclsOK.complete hc (declsOKB_sound hD) j d hj⟩
  have hSp' : A3.SpawnOK P' (fun f => decide (f ∈ sp ++ ex)) :=
    SpawnOK.append (SpawnOK.complete hc (spawnOKB_sound hsp)) hex
  have hPG' : ProgGlobs P' (A3.declTy D') := by
    intro fn hfn
    obtain ⟨i, hlt, hget⟩ := List.mem_iff_getElem.mp hfn
    have hi : P'[i]? = some fn := by rw [List.getElem?_eq_getElem hlt, hget]
    by_cases hA : i ∈ openA A P P'
    · obtain ⟨fn', hf', _, _, hg', _⟩ := ha i hA
      rw [hi] at hf'; cases hf'; exact hg'
    · obtain ⟨hA, hlt'⟩ := not_openA hA hlt
      have hk := hc.keep i hA hlt'
      rw [hi] at hk
      exact (progGlobsB_sound hpg fn (List.mem_of_getElem? hk.symm)).mono hty
  obtain ⟨hm, hrun⟩ := A3.claim_made_full P' _ D' s Δ nv hok hcodes hSp'
    (fun g d hd => (hdecl g d hd).2) hPG' ht hs hsc ((stmtGlobsB_sound hsg).mono hty) hv
  exact ⟨fun i G d h1 h2 => ⟨(hm i G d h1 h2).1, (hm i G d h1 h2).2.1, makes_single hL
      (fun d hd => let ⟨g, hg⟩ := List.getElem?_of_mem hd; (hdecl g d hg).1) hms' h1 h2⟩,
    fun G hG => (hrun G hG).1, fun G hG => (hrun G hG).2.1, fun G hG => (hrun G hG).2.2.1⟩

/-- With no hole it is the verdict without. -/
theorem certOKGHA_nil (P : Prog) (sp A : List Nat) (D : List A3.Decl) (s : Stmt) (nv : Nat) :
    certOKGHA P sp A [] D s nv = certOKGBA P sp A D s nv := by
  have hf : filled [] D = D := by
    have : (D.zipIdx.filter fun d => !([] : List Nat).contains d.2) = D.zipIdx := List.filter_eq_self.mpr (by simp)
    unfold filled; rw [this]; exact List.zipIdx_map_fst 0 D
  have ht : declTyH [] D = A3.declTy D := by funext g; simp [declTyH]
  simp only [certOKGHA, certOKGBA, hf, ht]

/-- With no global it is the threaded verdict. -/
theorem certOKGB_nil (P : Prog) (sp : List Nat) (s : Stmt) (nv : Nat) :
    certOKGB P sp [] s nv = certOK3B P sp s nv := by
  simp [certOKGB, certOK3B, declsOKB, makesOKB, makeFns, closeFns, progFnsB]

/-- A made global read and measured: the program the checker accepts, the
    same with an undeclared read refused, and one whose `make` hands back a
    type that does not synchronise itself refused. -/
def exG : Prog :=
  [{ params := [], resTy := .lk (.prod (.vec .int) .int), resOwn := true, lends := [], rholds := [], outHolds := [],
     body := .letv 1 (.new .int) (.letv 2 (.expr (.lit 0)) (.letv 3 (.pair 1 2) (.letv 4 (.lockNew (.prod (.vec .int) .int) 3) (.assign 0 (.var 4))))), nvars := 5 },
   { params := [], resTy := .int, resOwn := false, lends := [], rholds := [], outHolds := [],
     body := .letv 1 (.glob 0 (.lk (.prod (.vec .int) .int))) (.assign 0 (.expr (.lit 0))), nvars := 2 },
   { params := [], resTy := .vec .int, resOwn := true, lends := [], rholds := [], outHolds := [],
     body := .letv 1 (.new .int) (.assign 0 (.var 1)), nvars := 2 }]

example : certOKGB exG [] [⟨0, .lk (.prod (.vec .int) .int)⟩] (.letcall 0 1 [] .skip) 1 = true := by decide +kernel
example : certOKGB exG [] [] (.letcall 0 1 [] .skip) 1 = false := by decide +kernel
example : certOKGB exG [] [⟨2, .vec .int⟩] (.letcall 0 1 [] .skip) 1 = false := by decide +kernel

/-- One whose `make` spawns a thread: refused (its make phase would never
    end). -/
def exS : Prog :=
  [{ params := [], resTy := .lk .int, resOwn := true, lends := [], rholds := [], outHolds := [],
     body := .letcall 1 1 [] (.letv 2 (.expr (.lit 0)) (.letv 3 (.lockNew .int 2) (.assign 0 (.var 3)))), nvars := 4 },
   { params := [], resTy := .int, resOwn := false, lends := [], rholds := [], outHolds := [], body := .assign 0 (.expr (.lit 0)), nvars := 1 }]

example : certOKGB exS [] [⟨0, .lk .int⟩] (.letcall 0 1 [] .skip) 1 = true := by decide +kernel
example : certOKGB exS [1] [⟨0, .lk .int⟩] (.letcall 0 1 [] .skip) 1 = false := by decide +kernel

end C
