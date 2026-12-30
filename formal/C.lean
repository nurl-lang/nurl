module

public import C.Check
public import C.Join
public import C.Call
public import C.Sub
public import C.Prog
public import C.A2Expr
public import C.A2Rhs
public import C.A2Stmt
public import C.A2Data
public import C.A2Chan
public import C.A2Pack
public import C.A2Call
public import C.A2CallRouteUWitness
public import C.A2Panic
public import C.A2Prog
public import C.A3Prog
public import C.A2Weaker
public import C.Dedup
public import C.Look
public import C.Names
public import C.Fast
public import C.Parts
public import C.Refuse
public import C.A2Exit
public import C.A2Glue
public import C.DedupWitness
public import C.Cert
public import C.Cert3
public import C.Elab
public import C.ElabWitness
public import C.ElabParts
public import C.ElabReaders
public import C.Complete
public import C.Complete3
public import C.CertG
public import C.CapsG
public import C.CompleteWitness
public import C.HoleWitness
public import C.LentWitness
public import C.ThruWitness
public import C.Caps
public import C.CapsWitness
public import C.ResultWitness
public import C.TailWitness
public import C.GiveWitness
public import C.TakeSWitness
public import C.UndefWitness
public import C.NumSetWitness
public import C.Caps3

@[expose] public section

/-! Phase C: nurlc's implementation of the rules, checked. For A1, complete:
C0 the straight-line checker (`C/Check.lean`), C1 `ite` / `while` over
finite contexts (`C/Join.lean`), C2 subsumption by certificate
(`C/Sub.lean`), C3 calls (`C/Call.lean`), C4 whole programs
(`C/Prog.lean`, `C.checked_program_safe`). For A2: C5, its expressions
(`C/A2Expr.lean`); C6, its core right-hand sides with `NoPin` / `DtorSafe`
decided (`C/A2Rhs.lean`); C7, its core statements with `EndOK` decided
(`C/A2Stmt.lean`); C8, its struct and enum right-hand sides (`C/A2Data.lean`); C8c, A3.2's lock and A3.4's channel right-hand sides (`C/A2Chan.lean`); C8p, closure literals that capture nothing by name (`C/A2Pack.lean`); C9, its calls, and the
checker that puts them together, `checkA2` (`C/A2Call.lean`); C10, `CtxWF` / `NameWF` decided and `panic`
(`C/A2Panic.lean`); C7w, `Weaker` decided and joins by weakening (`C/A2Weaker.lean`: an `ite` whose
arms end apart, a loop whose round ends weaker than it began); C7x, `exit` by obligations (`C/A2Exit.lean`); C11, its whole programs (`C/A2Prog.lean`,
`C.checked_program_safe2`). For A3: C12, its claim for a checked program,
spawned functions and globals included (`C/A3Prog.lean`,
`C.checked_claim_made_full`). The checkers keep dependency lists free of
duplicates (C7d, `C/Dedup.lean`, AGORA-988): a push or a call drops the
ones it makes, by one `sub` step, so re-pushing a slice no longer grows the
lists geometrically (`C/DedupWitness.lean`). They look a function up from the
block of sixteen it is in, and keep a set of functions as a number
(`C/Look.lean`, AGORA-1657), so that neither takes the kernel steps in
proportion to the program. C13, a program's certificate
(`C/Cert.lean`, AGORA-1019): the checker's verdict on one program as one
boolean (`certOK2B`), and A2's memory safety and leak freedom for it
(`cert_safe`, `cert_leak_end`, `cert_leak_panic`), the theorems a bundle of
`packages/nurl-cert` instantiates with its program's term. C14, a threaded
program's (`C/Cert3.lean`, AGORA-1020): `certOK3B` adds A3's conditions
(the spawned functions, no module global), and `cert3_safe`, `cert3_race`
and `cert3_leak` give A3's claim on every interleaving from the entry.
C15, conditional certificates (`C/Complete.lean`; threaded, `C/Complete3.lean`, AGORA-1015, AGORA-1040): a program
whose translation leaves functions out holds a stub at each (its signature,
callees and `hasThru`); `certOK2BA` checks the rest, and `cert_safe_cond`,
`cert_leak_end_cond` and `cert_leak_panic_cond` give A2's claims for every
completion in which the assumed functions are well-typed (`StmtT.complete`:
typing over the stubs is typing over any completion); `cond_witness_safe`
shows the hypotheses hold for a real program. Where code of the program has
no place in the term at all, a function above it (`main`) is an *open* stub,
of whose body nothing is said (AGORA-1644): `cert_safe_open` and its like, and
`certOKGBA_open` with globals, give the claims for every completion that may
hold more functions past the program's own (`CompletesOpen`), those assumed
well-typed too (`openA`), whichever of them it spawns; `open_witness_safe` is
a real program one function longer than its term.
C17, module globals set at start (`C/CertG.lean`, AGORA-1639): `certOKGB`
takes the program's declarations (A3.6) into the verdict, and `ClaimG` is
A3's claim from every start the make phase can end in, each `make` safe on
the store the earlier ones left, and what is left at the end what the
globals reach; `certOKGBA` the same with functions assumed. With no place in
the term for the function that makes a global (AGORA-1644), its declaration is
a hole: `certOKGHA_open` gives the claims for every filling of the holes
(`Fills`, `HolesOK`), and no body that is checked reads one (`declTyH`);
`hole_witness_claims` is a real program with one filled.
C16, what a program can run (`C/Caps.lean`, AGORA-1013): `capsOKB P s L`
checks that the entry and every function of `L` name only functions of `L`
(`A2/Reach.lean`, `A3/Reach.lean`: such a set holds every function a run
names); `caps_runs` and `caps3_runs` give, for the program, that one with
the same functions at the indices of `L` has the same runs and the same
interleavings: a function outside `L` is never entered. `reachB` computes
`L`, the closure of the entry's names.
`C/Elab.lean` (AGORA-1029): the core IR as words (`C.Elab.IR`) and its
reader, in the kernel, the first part of building the term inside it;
step 2, `C.Elab.elabIR`: the term of a scalar program built from those
words, tolean.nu's rules for that subset (`elabIs_sound`, `elab_while`),
widened by steps 4 to 9 to buffers, views, closures (`elab_clo`), structs
(`elab_struct`), options (`elab_opt`), destructor frames (`elab_dtor`:
a type with a `% Drop` of the program's own is A2's `.dtor f u`, its
values bound by `.letd`) and channels (`elab_chan`: a `Channel T` is A2's
lock share of its queue and closed flag, its calls `.lockNew`,
`.lockClone`, `.chanSend`, `.chanRecv`, `.chanClose`).

What the kernel is spared (AGORA-1632). The reader looks a function's
summary and a type's line up in a tree by name (`C/Names.lean`), and walks
lists with functions written on `List.rec` (`C/Fast.lean`); the functions that change something through a borrow are
found from one number a body (`Stmt.thruMask`, `C/A2Stmt.lean`); the checkers'
context tree is read and changed on its own recursor (`C/Dedup.lean`:
`CtxT.get`, `CtxT.set`). Each is proved equal to the plain definition,
which compiled code runs (the reader's lookups: `C/ElabReaders.lean`). A
large program's verdict (`C/Parts.lean`) and term (`C/ElabParts.lean`) are
several theorems, each about a range of its functions, so that the memory
is the largest part's; and one range that is refused refuses the program
(`C/Refuse.lean`). -/
