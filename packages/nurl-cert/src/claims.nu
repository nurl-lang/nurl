// claims.nu — the claims of a memory-safety certificate, and the Lean file
// that states and proves them (Claims.lean).
//
// Claims.lean is a pure function of the profile and the program's slot
// count. `certify` writes it from here; `verify` writes it again from here
// and compares the bundle's copy byte for byte. A statement weakened, a
// proof replaced by `sorry`, or an axiom added in the bundle is therefore
// a difference, before Lean is even asked.
//
// The statements use A2's semantics only (`A2.Steps`, `A2.Stuck`,
// `A2.emptyMem`, `Mem.alloc`): what a reviewer reads in formal/CLAIM.md.
// The checker (`C.certOK2B`, formal/C/Cert.lean) is how they are proved,
// not what they say.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `util.nu`
$ `words.nu`
$ `marks.nu`
$ `parts.nu`

// The two profiles. `kernel`: the verdict is decided by the Lean kernel
// (`decide +kernel`), the three standard axioms only. `fast`: decided by
// compiled code (`native_decide`), whose claims are `validated`.
@ cert_profile_ok s prof → b {
    ^ | != 0 ( nurl_str_eq prof `kernel` ) != 0 ( nurl_str_eq prof `fast` )
}

@ __cl_fast s prof → b { ^ != 0 ( nurl_str_eq prof `fast` ) }

// What a Claims.lean imports for the checker `mod` beside Program.lean. The
// kernel runs the second form of it that formal/K/ writes (`K.Cert`,
// `K.Cert3`: AGORA-1407), which imports it; compiled code runs the first.
@ __cl_imports String o s prof s mod s form → v {
    : s m ? ( __cl_fast prof ) mod form
    ? > ( nurl_str_len m ) 0 {
        ( string_push_str o `import ` )
        ( string_push_str o m )
        ( string_push_char o 10 )
    } {}
    ( string_push_str o `import Program\n\n` )
}

// Where the verdict's parts end (`cert_parts`): one part under `fast`,
// whose compiled code keeps nothing.
@ __cl_parts s prof String text i part → ( Vec i ) {
    ? != 0 ( nurl_str_eq prof `fast` ) { ^ ( vec_new [i] ) } {}
    ^ ( cert_parts text part )
}

// The verdict of a large program, a range of its functions at a time: one
// theorem a part, each from the one before (formal/C/Parts.lean). Nothing
// for a program of one part.
@ __cl_fns String o ( Vec i ) ends b cond → v {
    : i n ( vec_len [i] ends )
    ? < n 2 { ^ } {}
    ( string_push_str o `/-! The checker accepts the program's functions, a range of them at a time: the\n` )
    ( string_push_str o `    kernel lets go of one theorem's work before the next (formal/C/Parts.lean). -/\n\n` )
    : ~ i done 0
    : ~ i k 0
    ~ < k n {
        : i end ( vec_at [i] ends k )
        ( string_push_str o `theorem fns` )
        ( string_push_int o + k 1 )
        ( string_push_str o ? cond ` : C.AllTo (C.fnAtBA P assumed) ` ` : C.AllTo (C.fnAtB P) ` )
        ( string_push_int o end )
        ( string_push_str o ` := ` )
        ? == k 0 { ( string_push_str o `C.AllTo.zero` ) } {
            ( string_push_str o `fns` )
            ( string_push_int o k )
        }
        ( string_push_str o `.step ` )
        ( string_push_int o - end done )
        ( string_push_str o ? cond ` (K.fnsBA_of (by decide +kernel))\n` ` (K.fnsB_of (by decide +kernel))\n` )
        = done end
        = k + k 1
    }
    ( string_push_str o `\n` )
}

// The verdict's proof: the kernel's decision, of the whole (of `form`, the
// checker's form for the kernel) or, where `__cl_fns` stated the functions
// apart, of what is left: the entry statement and what a checker asks
// besides. `unfold`: the checker's names down to the one that asks after the
// functions.
@ __cl_verdict String o s prof ( Vec i ) ends s form s unfold b cond → v {
    : i n ( vec_len [i] ends )
    ? ( __cl_fast prof ) { ( string_push_str o ` by native_decide` ) ^ } {}
    ? < n 2 {
        ( string_push_str o ` K.` )
        ( string_push_str o form )
        ( string_push_str o `_of (by decide +kernel)` )
        ^
    } {}
    ( string_push_str o ` by\n  rw [` )
    ( string_push_str o unfold )
    ( string_push_str o ? cond `, C.progOK2BA_of fns` `, C.progOK2B_of fns` )
    ( string_push_int o n )
    ( string_push_str o ? cond ` (by decide +kernel) (by decide +kernel)]\n  decide +kernel` ` (by decide +kernel)]\n  decide +kernel` )
}

// The memory-safety claims: id, Lean name, sentence. A single-threaded
// program gets M.safe and M.leak from A2's theorems; a threaded one
// (Program.lean names the functions it spawns) gets them, and M.race, from
// A3's claim, over every interleaving of its threads (formal/C/Cert3.lean).
// Module globals are not translated yet: such a program is unsupported.
@ cert_claim_count b threads → i { ^ ? threads 3 2 }

@ cert_claim_id i k → s {
    ? == k 0 { ^ `M.safe` } {}
    ? == k 1 { ^ `M.leak` } {}
    ^ `M.race`
}

@ cert_claim_lean i k → s {
    ? == k 0 { ^ `Cert.m_safe` } {}
    ? == k 1 { ^ `Cert.m_leak` } {}
    ^ `Cert.m_race`
}

// A claim's sentence. A threaded program's claims are A3's, over the runs
// in which every thread it spawns starts (the translation takes each
// `thread_spawn_owned` to succeed: a run where `pthread_create` fails, and
// the code that handles that, is outside the claim), and its M.leak is
// over runs in which every thread has finished (`cert3_leak`: A3's leak
// clause asks that of a run, and says nothing of one a panic ends).
// M.leak's sentence for a program without threads says what the binary
// does at an error nothing catches: the process ends there, with nothing
// released by the program (docs/MEMORY.md §7.2). The theorem's second half
// (`cert_leak_panic`) is about the model, which unwinds to the top and
// frees everything; it stays, as the model's fact, and the sentence does
// not read it as the binary's (AGORA-1071).
// (AGORA-1639) `globs`: a program with module globals set at start. What
// they hold is never released, by the binary or in the model (A3.6), and
// the sentence says so. (Its theorems are A3's, also where it spawns
// nothing and claims what a program without threads does.)
@ cert_claim_sentence b threads b cond b globs i k → s {
    ? & & globs ! threads == k 1 {
        ? cond { ^ `Assuming the listed functions follow their summaries, everything it allocates it has released when it ends, but what its module globals hold, which they hold until the process ends. If it stops with an error instead, the process ends there and the operating system reclaims its memory.` } {}
        ^ `Everything it allocates it has released when it ends, but what its module globals hold, which they hold until the process ends. If it stops with an error instead, the process ends there and the operating system reclaims its memory.`
    } {}
    ? & globs == k 1 {
        ? cond { ^ `Assuming the listed functions follow their summaries, on any run in which every thread it spawns starts, once every thread has finished, it has released everything it allocated but what its module globals hold, which they hold until the process ends.` } {}
        ^ `On any run in which every thread it spawns starts, once every thread has finished, it has released everything it allocated but what its module globals hold, which they hold until the process ends.`
    } {}
    ? & threads cond {
        ? == k 0 { ^ `Assuming the listed functions follow their summaries, it never reads or writes memory it does not own, on any run in which every thread it spawns starts.` } {}
        ? == k 1 { ^ `Assuming the listed functions follow their summaries, on any run in which every thread it spawns starts, once every thread has finished, it has released everything it allocated.` } {}
        ^ `Assuming the listed functions follow their summaries, its threads never race on shared memory, on any run in which every thread it spawns starts.`
    } {}
    ? threads {
        ? == k 0 { ^ `It never reads or writes memory it does not own, on any run in which every thread it spawns starts.` } {}
        ? == k 1 { ^ `On any run in which every thread it spawns starts, once every thread has finished, it has released everything it allocated.` } {}
        ^ `Its threads never race on shared memory, on any run in which every thread it spawns starts.`
    } {}
    ? cond {
        ? == k 0 { ^ `Assuming the listed functions follow their summaries, it never reads or writes memory it does not own, on any run.` } {}
        ^ `Assuming the listed functions follow their summaries, everything it allocates it has released when it ends. If it stops with an error instead, the process ends there and the operating system reclaims its memory.`
    } {}
    ? == k 0 { ^ `It never reads or writes memory it does not own, on any run.` } {}
    ^ `Everything it allocates it has released when it ends. If it stops with an error instead, the process ends there and the operating system reclaims its memory.`
}

@ cert_claim_sentence_fi b threads b cond b globs i k → s {
    ? & & globs ! threads == k 1 {
        ? cond { ^ `Olettaen että luetellut funktiot noudattavat yhteenvetojaan, kaiken minkä se varaa, se on vapauttanut päättyessään, paitsi sen, mitä sen moduulin globaalit pitävät hallussaan prosessin loppuun asti. Jos se sen sijaan pysähtyy virheeseen, prosessi päättyy siihen ja käyttöjärjestelmä ottaa sen muistin takaisin.` } {}
        ^ `Kaiken minkä se varaa, se on vapauttanut päättyessään, paitsi sen, mitä sen moduulin globaalit pitävät hallussaan prosessin loppuun asti. Jos se sen sijaan pysähtyy virheeseen, prosessi päättyy siihen ja käyttöjärjestelmä ottaa sen muistin takaisin.`
    } {}
    ? & globs == k 1 {
        ? cond { ^ `Olettaen että luetellut funktiot noudattavat yhteenvetojaan, millä tahansa ajolla, jolla jokainen sen käynnistämä säie käynnistyy, se on vapauttanut kaiken minkä varasi, kun jokainen säie on päättynyt, paitsi sen, mitä sen moduulin globaalit pitävät hallussaan prosessin loppuun asti.` } {}
        ^ `Millä tahansa ajolla, jolla jokainen sen käynnistämä säie käynnistyy, se on vapauttanut kaiken minkä varasi, kun jokainen säie on päättynyt, paitsi sen, mitä sen moduulin globaalit pitävät hallussaan prosessin loppuun asti.`
    } {}
    ? & threads cond {
        ? == k 0 { ^ `Olettaen että luetellut funktiot noudattavat yhteenvetojaan, se ei koskaan lue eikä kirjoita muistia, jota se ei omista, millään ajolla, jolla jokainen sen käynnistämä säie käynnistyy.` } {}
        ? == k 1 { ^ `Olettaen että luetellut funktiot noudattavat yhteenvetojaan, millä tahansa ajolla, jolla jokainen sen käynnistämä säie käynnistyy, se on vapauttanut kaiken minkä varasi, kun jokainen säie on päättynyt.` } {}
        ^ `Olettaen että luetellut funktiot noudattavat yhteenvetojaan, sen säikeet eivät koskaan kilpaile jaetusta muistista millään ajolla, jolla jokainen sen käynnistämä säie käynnistyy.`
    } {}
    ? threads {
        ? == k 0 { ^ `Se ei koskaan lue eikä kirjoita muistia, jota se ei omista, millään ajolla, jolla jokainen sen käynnistämä säie käynnistyy.` } {}
        ? == k 1 { ^ `Millä tahansa ajolla, jolla jokainen sen käynnistämä säie käynnistyy, se on vapauttanut kaiken minkä varasi, kun jokainen säie on päättynyt.` } {}
        ^ `Sen säikeet eivät koskaan kilpaile jaetusta muistista millään ajolla, jolla jokainen sen käynnistämä säie käynnistyy.`
    } {}
    ? cond {
        ? == k 0 { ^ `Olettaen että luetellut funktiot noudattavat yhteenvetojaan, se ei koskaan lue eikä kirjoita muistia, jota se ei omista, millään ajolla.` } {}
        ^ `Olettaen että luetellut funktiot noudattavat yhteenvetojaan, kaiken minkä se varaa, se on vapauttanut päättyessään. Jos se sen sijaan pysähtyy virheeseen, prosessi päättyy siihen ja käyttöjärjestelmä ottaa sen muistin takaisin.`
    } {}
    ? == k 0 { ^ `Se ei koskaan lue eikä kirjoita muistia, jota se ei omista, millään ajolla.` } {}
    ^ `Kaiken minkä se varaa, se on vapauttanut päättyessään. Jos se sen sijaan pysähtyy virheeseen, prosessi päättyy siihen ja käyttöjärjestelmä ottaa sen muistin takaisin.`
}

// A claim's premises, the ledger rows it rests on: M.race also on the C11 /
// LLVM memory model's DRF-SC guarantee (the model's race freedom is the
// binary's sequential consistency), which is cited, not mechanized. With
// Elab.lean (`elab`), the translation is the core IR's words and the
// encodings the term uses (`enc`, cert_enc_ids), AGORA-1029; without it,
// the translator. Conditional certificates also rest on each `assumed-fn:*`
// ledger row (`assumed_ids`, AGORA-1033).
@ cert_claim_premises s prof i k b elab ( Vec String ) enc ( Vec String ) assumed_ids ( Vec String ) lib_premise_ids b drops i nunsafe → String {
    : String p ( string_from `lean-kernel claim-definitions` )
    ? elab {
        ( string_push_str p ` core-ir-words` )
        : i ne ( vec_len [String] enc )
        : ~ i j 0
        ~ < j ne {
            ( string_push_char p 32 )
            ( string_push_str p ( string_data ( vec_at [String] enc j ) ) )
            = j + j 1
        }
    } { ( string_push_str p ` translation` ) }
    ( string_push_str p ` library-summaries` )
    : i nl ( vec_len [String] lib_premise_ids )
    : ~ i lj 0
    ~ < lj nl {
        ( string_push_char p 32 )
        ( string_push_str p ( string_data ( vec_at [String] lib_premise_ids lj ) ) )
        = lj + lj 1
    }
    ? drops { ( string_push_str p ` llvm-path-extractor` ) } {}
    ? != 0 ( nurl_str_eq prof `fast` ) { ( string_push_str p ` lean-compiler` ) } {}
    ? == k 2 { ( string_push_str p ` drf-sc` ) } {}
    // (the program's own hand-vouched code, one row each: an `unsafe`
    // function, an `unsafe % Send` / `% Sync`, a claim about a foreign
    // function. Each row says it backs these claims, AGORA-1068: a claim
    // about memory holds only if what the program vouches for holds)
    : ~ i uk 0
    ~ < uk nunsafe {
        ( string_push_str p ` unsafe-` )
        ( string_push_int p + uk 1 )
        = uk + uk 1
    }
    : i na ( vec_len [String] assumed_ids )
    : ~ i aj 0
    ~ < aj na {
        ( string_push_char p 32 )
        ( string_push_str p ( string_data ( vec_at [String] assumed_ids aj ) ) )
        = aj + aj 1
    }
    ^ p
}

// Effective status of an M claim (spec §4): weakest on its premise chain
// (model status, binary drop status across own functions, and the assumed
// toolchain rows: llvm-path-extractor, llvm, linker, os, c-runtime).
// An `open` model claim stays `open`; a discharged claim (`proved`, `validated`,
// or `assumed`) is `assumed` at the binary level because LLVM, the linker,
// the OS and the C runtime are assumed ledger rows.
@ cert_m_effective_status s model_st s bin_st → s {
    ? != 0 ( nurl_str_eq model_st `open` ) { ^ `open` } {}
    ? != 0 ( nurl_str_eq model_st `refuted` ) { ^ `refuted` } {}
    ? != 0 ( nurl_str_eq model_st `not-claimed` ) { ^ `not-claimed` } {}
    ? != 0 ( nurl_str_eq bin_st `unsupported` ) { ^ `assumed` } {}
    ^ `assumed`
}

// The three axioms every Lean proof may rest on, and nothing else under
// `kernel`.
@ cert_std_axiom s name → b {
    ^ | | != 0 ( nurl_str_eq name `propext` ) != 0 ( nurl_str_eq name `Classical.choice` )
    != 0 ( nurl_str_eq name `Quot.sound` )
}

@ __cl_slots i nv → String {
    : String o ( string_new )
    ( string_push_int o nv )
    ^ o
}

// Claims.lean for a program over `nv` slots, under profile `prof`;
// `threads`: the A3 template; `cond`: the conditional template (C.Complete);
// `text`: Program.lean, of which the verdict takes `part` bytes at a time
// (`cert_verdict_part`).
@ cert_claims_lean s prof i nv b threads b cond b globs String text i part → String {
    : String o ( __cl_claims_of prof nv threads cond globs text part )
    ^ ? ( cert_open text ) ? ( cert_holes text ) ( __cl_holes ( __cl_open o ) ) ( __cl_open o ) o
}

// (AGORA-1644) Has the term of Program.lean `text` holes among its globals?
@ cert_holes String text → b { ^ ( string_contains text `\ndef holes ` ) }

// (AGORA-1644) The open template `text` as a term with holes among its globals
// has it: over every filling `D` of them too (`C.Fills`), each made by a
// function that is one of those left out, which it enters with `M`
// (`C.HolesOK`).
@ __cl_holes String text → String {
    : ~ String o ( string_replace text `C.certOKGBA P spawns assumed (C.decls globals)` `C.certOKGHA P spawns assumed holes (C.decls globals)` )
    = o ( string_replace o `C.certOKGBA, ` `C.certOKGHA, ` )
    = o ( string_replace o `K.certOKGBA_of ` `K.certOKGHA_of ` )
    = o ( string_replace o `∀ P' ex, C.CompletesOpen assumed P P' → C.AssumedOKG (C.openA assumed P P') P (C.decls globals) P' →` `∀ P' ex D M, C.CompletesOpen assumed P P' → C.Fills holes (C.decls globals) D →\n      C.AssumedOKGH (C.openA assumed P P') P holes (C.decls globals) D P' → C.HolesOK P' (spawns ++ ex) holes M D →` )
    = o ( string_replace o `C.makeFns P (C.decls globals)` `C.makeFns P (C.filled holes (C.decls globals))` )
    = o ( string_replace o `(C.decls globals) i G → (C.decls globals)[i]? = some d` `D i G → D[i]? = some d` )
    = o ( string_replace o `(C.decls globals) (C.decls globals).length G` `D D.length G` )
    ^ ( string_replace o `fun _ _ hc ha hs hm => (C.certOKGBA_open verdict hc ha hs hm).` `fun _ _ _ _ hc hf ha hh hs hm => (C.certOKGHA_open verdict hc hf ha hh hs hm).` )
}

// (AGORA-1644) The conditional template `text` as a term with an open stub
// has it: over every completion that may hold more functions past the
// program's own (`C.CompletesOpen`), each assumed as the listed ones are
// (`C.openA`), and, where threads are modelled, over whatever functions `ex`
// of those the code past the program's own spawns. Its sentences say so.
@ __cl_open String text → String {
    : ~ String o ( string_replace text `C.Completes assumed` `C.CompletesOpen assumed` )
    = o ( string_replace o `C.AssumedOK assumed P'` `C.AssumedOK (C.openA assumed P P') P'` )
    = o ( string_replace o `C.AssumedOK3 assumed P' →` `C.AssumedOK3 (C.openA assumed P P') P' →\n      A3.SpawnOK P' (fun f => decide (f ∈ ex)) →` )
    = o ( string_replace o `C.AssumedOKG assumed P (C.decls globals) P' →` `C.AssumedOKG (C.openA assumed P P') P (C.decls globals) P' →\n      A3.SpawnOK P' (fun f => decide (f ∈ ex)) → (∀ f ∈ ex, f ∉ C.makeFns P (C.decls globals)) →` )
    ? ( string_contains o `(f ∈ ex)` ) {
        = o ( string_replace o `∀ P', C.Comp` `∀ P' ex, C.Comp` )
        = o ( string_replace o `(f ∈ spawns)` `(f ∈ spawns ++ ex)` )
    } {}
    = o ( string_replace o `fun _ hc ha => (C.certOKGBA_claim verdict hc ha).` `fun _ _ hc ha hs hm => (C.certOKGBA_open verdict hc ha hs hm).` )
    = o ( string_replace o `_cond verdict` `_open verdict` )
    ^ ( __cl_open_sentence o )
}

@ __cl_open_sentence String t → String {
    : String en ( string_replace t `Assuming the listed functions follow their summaries,` `Assuming the listed functions follow their summaries and the ones left out keep the language's rules,` )
    ^ ( string_replace en `Olettaen että luetellut funktiot noudattavat yhteenvetojaan,` `Olettaen että luetellut funktiot noudattavat yhteenvetojaan ja pois jätetyt kielen sääntöjä,` )
}

// Claim k's sentence as the manifest holds it: English, or Finnish (`fi`);
// `open`: of a term with an open stub.
@ cert_sentence_of b threads b cond b globs b open i k b fi → String {
    : String t ( string_from ? fi ( cert_claim_sentence_fi threads cond globs k ) ( cert_claim_sentence threads cond globs k ) )
    ^ ? open ( __cl_open_sentence t ) t
}

@ __cl_claims_of s prof i nv b threads b cond b globs String text i part → String {
    : ( Vec i ) ends ( __cl_parts prof text part )
    ? globs { ^ ( __cl_claims_globs prof nv threads cond ends ) } {}
    ? & threads cond { ^ ( __cl_claims3_cond prof nv ends ) } {}
    ? threads { ^ ( __cl_claims3 prof nv ends ) } {}
    ? cond { ^ ( __cl_claims_cond prof nv ends ) } {}
    : String n ( __cl_slots nv )
    : s ns ( string_data n )
    : String o ( string_with_cap 2048 )
    ( string_push_str o `-- Generated by nurl-cert: the claims of this certificate. nurl-cert verify\n` )
    ( string_push_str o `-- writes this file again and compares it byte for byte; do not edit it.\n` )
    ( string_push_str o `-- Program.lean is the program as a term of formal/A2 (P, entry).\n` )
    ( __cl_imports o prof `` `K.Cert` )
    ( string_push_str o `namespace Cert\n\n` )
    ( __cl_fns o ends F )
    ( string_push_str o `/-- The verified checker accepts the program (formal/C/Cert.lean). -/\n` )
    ( string_push_str o `theorem verdict : C.certOK2B P entry ` )
    ( string_push_str o ns )
    ( string_push_str o ` = true :=` )
    ( __cl_verdict o prof ends `certOK2B` `C.certOK2B` F )
    ( string_push_str o `\n\n` )
    ( string_push_str o `/-- M.safe: ` )
    ( string_push_str o ( cert_claim_sentence F F F 0 ) )
    ( string_push_str o ` -/\n` )
    ( string_push_str o `theorem m_safe :\n    ∀ m' s', A2.Steps P (A2.emptyMem ` )
    ( string_push_str o ns )
    ( string_push_str o `) entry (.ok m' s') → ¬ A2.Stuck P m' s' :=\n  C.cert_safe verdict\n\n` )
    ( string_push_str o `/-- M.leak: ` )
    ( string_push_str o ( cert_claim_sentence F F F 1 ) )
    ( string_push_str o ` -/\n` )
    ( string_push_str o `theorem m_leak :\n    (∀ m', A2.Steps P (A2.emptyMem ` )
    ( string_push_str o ns )
    ( string_push_str o `) entry (.ok m' .skip) →\n      (∀ i, m'.alloc i = false) ∧ ∀ k, m'.blk k = none) ∧\n` )
    ( string_push_str o `    (∀ m', A2.Steps P (A2.emptyMem ` )
    ( string_push_str o ns )
    ( string_push_str o `) entry (.panic m') →\n      (∀ i, m'.alloc i = false) ∧ ∀ k, m'.blk k = none) :=\n` )
    ( string_push_str o `  ⟨C.cert_leak_end verdict, C.cert_leak_panic verdict⟩\n\n` )
    ( string_push_str o `end Cert\n\n` )
    : i k0 0
    : ~ i k k0
    ~ < k ( cert_claim_count F ) {
        ( string_push_str o `#print axioms ` )
        ( string_push_str o ( cert_claim_lean k ) )
        ( string_push_str o `\n` )
        = k + k 1
    }
    ^ o
}

// The conditional template (formal/C/Complete.lean, AGORA-1033): the verdict
// over `assumed`, and M.safe / M.leak for every completion `P'` where the
// assumed functions satisfy `AssumedOK`.
@ __cl_claims_cond s prof i nv ( Vec i ) ends → String {
    : String n ( __cl_slots nv )
    : s ns ( string_data n )
    : String o ( string_with_cap 2048 )
    ( string_push_str o `-- Generated by nurl-cert: the claims of this certificate. nurl-cert verify\n` )
    ( string_push_str o `-- writes this file again and compares it byte for byte; do not edit it.\n` )
    ( string_push_str o `-- Program.lean is the program as a term of formal/A2 (P, entry) and the\n` )
    ( string_push_str o `-- indices of its assumed functions (assumed); the claims are conditional\n` )
    ( string_push_str o `-- over every completion of P at assumed (formal/C/Complete.lean).\n` )
    ( __cl_imports o prof `C.Complete` `K.Cert` )
    ( string_push_str o `namespace Cert\n\n` )
    ( __cl_fns o ends T )
    ( string_push_str o `/-- The verified checker accepts the program outside its assumed functions (formal/C/Complete.lean). -/\n` )
    ( string_push_str o `theorem verdict : C.certOK2BA P assumed entry ` )
    ( string_push_str o ns )
    ( string_push_str o ` = true :=` )
    ( __cl_verdict o prof ends `certOK2BA` `C.certOK2BA` T )
    ( string_push_str o `\n\n` )
    ( string_push_str o `/-- M.safe: ` )
    ( string_push_str o ( cert_claim_sentence F T F 0 ) )
    ( string_push_str o ` -/\n` )
    ( string_push_str o `theorem m_safe :\n    ∀ P', C.Completes assumed P P' → C.AssumedOK assumed P' →\n` )
    ( string_push_str o `      ∀ m' s', A2.Steps P' (A2.emptyMem ` )
    ( string_push_str o ns )
    ( string_push_str o `) entry (.ok m' s') → ¬ A2.Stuck P' m' s' :=\n  C.cert_safe_cond verdict\n\n` )
    ( string_push_str o `/-- M.leak: ` )
    ( string_push_str o ( cert_claim_sentence F T F 1 ) )
    ( string_push_str o ` -/\n` )
    ( string_push_str o `theorem m_leak :\n    (∀ P', C.Completes assumed P P' → C.AssumedOK assumed P' →\n` )
    ( string_push_str o `      ∀ m', A2.Steps P' (A2.emptyMem ` )
    ( string_push_str o ns )
    ( string_push_str o `) entry (.ok m' .skip) →\n        (∀ i, m'.alloc i = false) ∧ ∀ k, m'.blk k = none) ∧\n` )
    ( string_push_str o `    (∀ P', C.Completes assumed P P' → C.AssumedOK assumed P' →\n` )
    ( string_push_str o `      ∀ m', A2.Steps P' (A2.emptyMem ` )
    ( string_push_str o ns )
    ( string_push_str o `) entry (.panic m') →\n        (∀ i, m'.alloc i = false) ∧ ∀ k, m'.blk k = none) :=\n` )
    ( string_push_str o `  ⟨C.cert_leak_end_cond verdict, C.cert_leak_panic_cond verdict⟩\n\n` )
    ( string_push_str o `end Cert\n\n` )
    : ~ i k 0
    ~ < k ( cert_claim_count F ) {
        ( string_push_str o `#print axioms ` )
        ( string_push_str o ( cert_claim_lean k ) )
        ( string_push_str o `\n` )
        = k + k 1
    }
    ^ o
}

// The A3 template: the verdict over the spawned functions `spawns`, and
// the three claims on every interleaving from the entry's start.
@ __cl_claims3 s prof i nv ( Vec i ) ends → String {
    : String n ( __cl_slots nv )
    : s ns ( string_data n )
    : String reach ( string_from `∀ C, A3.Reach P (fun f => decide (f ∈ spawns)) (A3.Cfg.init entry ` )
    ( string_push_str reach ns )
    ( string_push_str reach `) C →` )
    : s rs ( string_data reach )
    : String o ( string_with_cap 2048 )
    ( string_push_str o `-- Generated by nurl-cert: the claims of this certificate. nurl-cert verify\n` )
    ( string_push_str o `-- writes this file again and compares it byte for byte; do not edit it.\n` )
    ( string_push_str o `-- Program.lean is the program as a term of formal/A2 (P, entry) and the\n` )
    ( string_push_str o `-- functions it spawns (spawns); the claims are A3's, over its threads.\n` )
    ( __cl_imports o prof `C.Cert3` `K.Cert3` )
    ( string_push_str o `namespace Cert\n\n` )
    ( __cl_fns o ends F )
    ( string_push_str o `/-- The verified checker accepts the program and its spawns (formal/C/Cert3.lean). -/\n` )
    ( string_push_str o `theorem verdict : C.certOK3B P spawns entry ` )
    ( string_push_str o ns )
    ( string_push_str o ` = true :=` )
    ( __cl_verdict o prof ends `certOK3B` `C.certOK3B, C.certOK2B` F )
    ( string_push_str o `\n\n` )
    ( string_push_str o `/-- M.safe: ` )
    ( string_push_str o ( cert_claim_sentence T F F 0 ) )
    ( string_push_str o ` -/\n` )
    ( string_push_str o `theorem m_safe :\n    ` )
    ( string_push_str o rs )
    ( string_push_str o ` ∀ (i : Nat) (t : A3.Thread), C.ths[i]? = some t → ¬ A2.Stuck P (C.view t) t.s :=\n  C.cert3_safe verdict\n\n` )
    ( string_push_str o `/-- M.leak: ` )
    ( string_push_str o ( cert_claim_sentence T F F 1 ) )
    ( string_push_str o ` -/\n` )
    ( string_push_str o `theorem m_leak :\n    ` )
    ( string_push_str o rs )
    ( string_push_str o ` (∀ t ∈ C.ths, t.s = .skip) →\n      (∀ i, C.alloc i = false) ∧ ∀ k, C.blk k = none :=\n  C.cert3_leak verdict\n\n` )
    ( string_push_str o `/-- M.race: ` )
    ( string_push_str o ( cert_claim_sentence T F F 2 ) )
    ( string_push_str o ` -/\n` )
    ( string_push_str o `theorem m_race :\n    ` )
    ( string_push_str o rs )
    ( string_push_str o ` ¬ A3.Race P C :=\n  C.cert3_race verdict\n\n` )
    ( string_push_str o `end Cert\n\n` )
    : ~ i k 0
    ~ < k ( cert_claim_count T ) {
        ( string_push_str o `#print axioms ` )
        ( string_push_str o ( cert_claim_lean k ) )
        ( string_push_str o `\n` )
        = k + k 1
    }
    ^ o
}

// The A3 conditional template (formal/C/Complete3.lean, AGORA-1035, AGORA-1040): the
// verdict over `spawns` and `assumed`, and M.safe / M.leak / M.race over
// every completion `P'` where the assumed functions satisfy `AssumedOK3`.
@ __cl_claims3_cond s prof i nv ( Vec i ) ends → String {
    : String n ( __cl_slots nv )
    : s ns ( string_data n )
    : String reach ( string_from `∀ P', C.Completes assumed P P' → C.AssumedOK3 assumed P' →\n      ∀ C, A3.Reach P' (fun f => decide (f ∈ spawns)) (A3.Cfg.init entry ` )
    ( string_push_str reach ns )
    ( string_push_str reach `) C →` )
    : s rs ( string_data reach )
    : String o ( string_with_cap 2560 )
    ( string_push_str o `-- Generated by nurl-cert: the claims of this certificate. nurl-cert verify\n` )
    ( string_push_str o `-- writes this file again and compares it byte for byte; do not edit it.\n` )
    ( string_push_str o `-- Program.lean is the program as a term of formal/A2 (P, entry), the\n` )
    ( string_push_str o `-- functions it spawns (spawns), and its assumed functions (assumed); the\n` )
    ( string_push_str o `-- claims are A3's, conditional over every completion (formal/C/Complete3.lean).\n` )
    ( __cl_imports o prof `C.Complete3` `K.Cert3` )
    ( string_push_str o `namespace Cert\n\n` )
    ( __cl_fns o ends T )
    ( string_push_str o `/-- The verified checker accepts the threaded program outside its assumed functions (formal/C/Complete3.lean). -/\n` )
    ( string_push_str o `theorem verdict : C.certOK3BA P spawns assumed entry ` )
    ( string_push_str o ns )
    ( string_push_str o ` = true :=` )
    ( __cl_verdict o prof ends `certOK3BA` `C.certOK3BA, C.certOK2BA` T )
    ( string_push_str o `\n\n` )
    ( string_push_str o `/-- M.safe: ` )
    ( string_push_str o ( cert_claim_sentence T T F 0 ) )
    ( string_push_str o ` -/\n` )
    ( string_push_str o `theorem m_safe :\n    ` )
    ( string_push_str o rs )
    ( string_push_str o `\n        ∀ (i : Nat) (t : A3.Thread), C.ths[i]? = some t → ¬ A2.Stuck P' (C.view t) t.s :=\n  C.cert3_safe_cond verdict\n\n` )
    ( string_push_str o `/-- M.leak: ` )
    ( string_push_str o ( cert_claim_sentence T T F 1 ) )
    ( string_push_str o ` -/\n` )
    ( string_push_str o `theorem m_leak :\n    ` )
    ( string_push_str o rs )
    ( string_push_str o `\n        (∀ t ∈ C.ths, t.s = .skip) →\n          (∀ i, C.alloc i = false) ∧ ∀ k, C.blk k = none :=\n  C.cert3_leak_cond verdict\n\n` )
    ( string_push_str o `/-- M.race: ` )
    ( string_push_str o ( cert_claim_sentence T T F 2 ) )
    ( string_push_str o ` -/\n` )
    ( string_push_str o `theorem m_race :\n    ` )
    ( string_push_str o rs )
    ( string_push_str o ` ¬ A3.Race P' C :=\n  C.cert3_race_cond verdict\n\n` )
    ( string_push_str o `end Cert\n\n` )
    : ~ i k 0
    ~ < k ( cert_claim_count T ) {
        ( string_push_str o `#print axioms ` )
        ( string_push_str o ( cert_claim_lean k ) )
        ( string_push_str o `\n` )
        = k + k 1
    }
    ^ o
}

// The template of a program with module globals set at start
// (formal/C/CertG.lean, AGORA-1639), conditional where `cond`: each claim
// says it of every global's `make`, on every store the earlier ones can
// leave, and of the entry from every start the make phase can end in.
@ __cl_claims_globs s prof i nv b threads b cond ( Vec i ) ends → String {
    : String n ( __cl_slots nv )
    : s ns ( string_data n )
    : s pn ? cond `P'` `P`
    // (`<which> P (fun …) (A3.Cfg.start G …)`)
    : s pre ? cond `∀ P', C.Completes assumed P P' → C.AssumedOKG assumed P (C.decls globals) P' →\n      ` ``
    : s sp ` (fun f => decide (f ∈ spawns)) `
    : String o ( string_with_cap 4096 )
    ( string_push_str o `-- Generated by nurl-cert: the claims of this certificate. nurl-cert verify\n` )
    ( string_push_str o `-- writes this file again and compares it byte for byte; do not edit it.\n` )
    ( string_push_str o `-- Program.lean is the program as a term of formal/A2 (P, entry), its module\n` )
    ( string_push_str o `-- globals set at start (globals: the function that makes each, its type), the\n` )
    ( string_push_str o ? cond `-- functions it spawns (spawns), and its assumed functions (assumed); the\n` `-- functions it spawns (spawns); the\n` )
    ( string_push_str o `-- claims are A3's, over the runs of each make and then of the entry (A3.6).\n` )
    ( __cl_imports o prof `C.CertG` `K.Cert3` )
    ( string_push_str o `namespace Cert\n\n` )
    ( __cl_fns o ends cond )
    ( string_push_str o `/-- The verified checker accepts the program and its globals (formal/C/CertG.lean). -/\n` )
    ( string_push_str o ? cond `theorem verdict : C.certOKGBA P spawns assumed (C.decls globals) entry ` `theorem verdict : C.certOKGB P spawns (C.decls globals) entry ` )
    ( string_push_str o ns )
    ( string_push_str o ` = true :=` )
    ( __cl_verdict o prof ends ? cond `certOKGBA` `certOKGB` ? cond `C.certOKGBA, C.certOK2BA` `C.certOKGB, C.certOK2B` cond )
    ( string_push_str o `\n\n` )
    : ~ i k 0
    ~ < k ( cert_claim_count threads ) {
        : s nm ? == k 0 `safe` ? == k 1 `leak` `race`
        : s what ? == k 0 `A3.MemorySafe ` ? == k 1 `A3.NoLeak ` `A3.RaceFree `
        : s made `, A3.Made `
        ( string_push_str o `/-- M.` )
        ( string_push_str o nm )
        ( string_push_str o `: ` )
        ( string_push_str o ( cert_claim_sentence threads cond T k ) )
        ( string_push_str o ` -/\ntheorem m_` )
        ( string_push_str o nm )
        ( string_push_str o ` :\n    ` )
        ( string_push_str o pre )
        // (what a `make` leaves is the globals', so the leak claim is the
        // entry's alone)
        ? != k 1 {
            ( string_push_str o `(∀ i G d` ) ( string_push_str o made ) ( string_push_str o pn ) ( string_push_str o sp )
            ( string_push_str o `(C.decls globals) i G → (C.decls globals)[i]? = some d →\n        ` )
            ( string_push_str o what ) ( string_push_str o pn ) ( string_push_str o sp )
            ( string_push_str o `(A3.Cfg.start G (A3.makeStmt i d) 1)` )
            // (…and runs on one thread: the phase A3.Made models)
            ? == k 0 {
                ( string_push_str o ` ∧\n        ∀ C, A3.Reach ` ) ( string_push_str o pn ) ( string_push_str o sp )
                ( string_push_str o `(A3.Cfg.start G (A3.makeStmt i d) 1) C → C.ths.length = 1` )
            } {}
            ( string_push_str o `) ∧\n      ` )
        } {}
        ( string_push_str o `∀ G` ) ( string_push_str o made ) ( string_push_str o pn ) ( string_push_str o sp )
        ( string_push_str o `(C.decls globals) (C.decls globals).length G →\n        ` )
        ( string_push_str o what ) ( string_push_str o pn ) ( string_push_str o sp )
        ( string_push_str o `(A3.Cfg.start G entry ` )
        ( string_push_str o ns )
        ( string_push_str o `) :=\n  ` )
        ( string_push_str o ? cond `fun _ hc ha => (C.certOKGBA_claim verdict hc ha).` `(C.certOKGB_claim verdict).` )
        ( string_push_str o ? == k 0 `safes` ? == k 1 `leak` `races` )
        ( string_push_str o `\n\n` )
        = k + k 1
    }
    ( string_push_str o `end Cert\n\n` )
    = k 0
    ~ < k ( cert_claim_count threads ) {
        ( string_push_str o `#print axioms ` )
        ( string_push_str o ( cert_claim_lean k ) )
        ( string_push_str o `\n` )
        = k + k 1
    }
    ^ o
}

// ── Elab.lean: the term checked by the kernel (AGORA-1029) ────────────
//
// Elab.lean holds Program.core's words (`cert_words`, words.nu) and the
// theorem that Program.lean's term is the one `C.Elab.elabIR` builds from
// them (formal/C/Elab.lean). It is a pure function of Program.core: `verify`
// writes it again and compares the bundle's copy byte for byte. The words
// are `noncomputable` (only the kernel runs them; compiling a literal of a
// few thousand words costs a quarter of a second), and `elabIs_sound` turns
// the kernel's `true` into the equation, on the standard axioms. The words
// are numbers (0x1, then a word's bytes last to first), which
// `C.Elab.elabIR` reads back into the bytes. None when the core IR holds a
// NUL byte (`cert_words_ok`). (`elab` is
// a keyword of Lean, hence `«elab»`; Lean prints the name `Cert.elab`.)
// A threaded program's (`threads`: Program.lean names its spawns) is
// about `C.Elab.elabIR3`, which builds the spawn wrappers too (step 10).
// AGORA-1051: the elaborator's bound the term's depth asks for (`depth`:
// `cert_rec_depth` of Program.lean, 0 for none), on the theorem alone
// (`set_option … in`): the kernel's decision of a long program's elaboration
// recurses as deep as its term nests, past Lean's default bound, as
// Program.lean's own definition does. Scoped to the theorem, it reaches no
// other file's text in the one-file run (lean.nu, `__lt_combined`).
@ __el_bound String o i depth → v {
    ( string_push_char o 10 )
    ? > depth 0 {
        ( string_push_str o `set_option maxRecDepth ` )
        ( string_push_int o depth )
        ( string_push_str o ` in\n` )
    } {}
}

// The terms of a large program's functions, a range of them at a time
// (formal/C/ElabParts.lean): one theorem a part but the last, which the
// theorem `elab` itself makes, with what follows the functions. `gl`: of a
// program with globals set at start.
@ __el_pieces String o ( Vec i ) ends b gl b keep s aname i depth → v {
    ( string_push_str o `/-! P's functions are the ones the words give, a range of them at a time: the kernel\n` )
    ( string_push_str o `    lets go of one theorem's work before the next (formal/C/ElabParts.lean). -/\n` )
    : ~ i done 0
    : ~ i k 0
    ~ < + k 1 ( vec_len [i] ends ) {
        : i end ( vec_at [i] ends k )
        ( __el_bound o depth )
        ( string_push_str o `theorem pieces` )
        ( string_push_int o + k 1 )
        ( string_push_str o ? gl ` : C.Elab.PiecesTo true ir ` ` : C.Elab.PiecesTo false ir ` )
        ( string_push_str o aname )
        ( string_push_str o ? keep ` true P ` ` false P ` )
        ( string_push_int o end )
        ( string_push_str o ` := ` )
        ? == k 0 { ( string_push_str o `C.Elab.PiecesTo.zero` ) } {
            ( string_push_str o `pieces` )
            ( string_push_int o k )
        }
        ( string_push_str o `.step ` )
        ( string_push_int o - end done )
        ( string_push_str o ` (K.segB_of (by decide +kernel))\n` )
        = done end
        = k + k 1
    }
}

// `form`: what is asked after the functions, as formal/K/ has it.
@ __el_joined String o s of s form i last → v {
    ( string_push_str o `  C.Elab.` )
    ( string_push_str o of )
    ( string_push_str o ` pieces` )
    ( string_push_int o last )
    ( string_push_str o ` (K.` )
    ( string_push_str o form )
    ( string_push_str o `_of (by decide +kernel))\n\n` )
}

// `libs`: the translation's stubs (`cert_lib_names`), the only library
// functions a conditional term's words keep (`cert_words`'s `take`).
// AGORA-1316: a term with marked parameters (`marked`, `cert_marked` of
// Program.lean) is about `C.Elab.elabIRMarked`, which puts the term's own
// marks (`C.Elab.marksOf P`) on the one the words build.
// `text`: Program.lean. A large program's theorem is put together from parts
// (`__el_pieces`) of `part` bytes of it (`cert_elab_part`), but of one with
// marked parameters: a mark changes the terms of the functions that call it,
// so that one is checked whole.
@ cert_elab_lean String core b threads b cond b globs b marked i depth ( Vec String ) libs String text i part → ?String {
    ? ! ( cert_words_ok core ) { ^ @ ?String { F } } {}
    // (AGORA-1305: a term with no stub may take library functions in too,
    // each translated: their records are the term's)
    : b keep | cond > ( vec_len [String] libs ) 0
    : String w ( cert_words ( string_data core ) keep keep libs ! cond )
    : ( Vec i ) ends ? marked ( vec_new [i] ) ( cert_parts text part )
    : b parts > ( vec_len [i] ends ) 1
    : String o ( string_with_cap + ( string_len w ) 1024 )
    ( string_push_str o `-- Generated by nurl-cert: Program.lean's term is the one C.Elab.elabIR builds\n` )
    ( string_push_str o `-- from the words of Program.core, checked by the kernel. nurl-cert verify\n` )
    ( string_push_str o `-- writes this file again from Program.core and compares it byte for byte;\n` )
    ( string_push_str o `-- do not edit it.\n` )
    ( string_push_str o `import Program\nimport K.Elab\n\n` )
    ( string_push_str o `namespace Cert\n\n` )
    ( string_push_str o ( string_data ( cert_words_blocks w ) ) )
    // (AGORA-1305: a term that takes library functions in, with no stub,
    // is the conditional reading's with none assumed: `[]`)
    : s aname ? cond `assumed` `[]`
    ? globs {
        // (AGORA-1639: with its globals' declarations; marks, if any, as
        // elabIRMarked)
        ? parts { ( __el_pieces o ends T keep aname depth ) } {}
        ( __el_bound o depth )
        ( string_push_str o `/-- The term is C.Elab.elabIRG's of those words (formal/C/Elab.lean): the globals set at start, whether\n` )
        ( string_push_str o `    it spawns, P, its spawn wrappers and entry, with the lent parameters P says it changes in place marked. -/\n` )
        ( string_push_str o `theorem «elab» : C.Elab.elabIRG ir ` ) ( string_push_str o aname )
        ( string_push_str o ? keep ` true` ` false` ) ( string_push_str o ` (C.Elab.marksOf P) = some (globals, ` )
        // (AGORA-1644: with an open `main`, `open threads` in its place says it)
        ( string_push_str o ? ( string_contains core `\nopen threads\n` ) `true` `!spawns.isEmpty` )
        ( string_push_str o `, P, spawns, entry) :=\n` )
        ? parts { ( __el_joined o `elabIRG_of` `restGB` - ( vec_len [i] ends ) 1 ) } {
            ( string_push_str o `  C.Elab.elabIsG_sound _ _ _ _ _ _ _ _ (K.elabIsG_of (by decide +kernel))\n\n` )
        }
        // (AGORA-1644: which of the globals the words say nothing of)
        : b holed ( cert_holes text )
        ? holed {
            ( string_push_str o `/-- The holes among the globals are those of the words' init lines with no function. -/\n` )
            ( string_push_str o `theorem holes_elab : C.Elab.holesOf 0 ir = holes := by decide +kernel\n\n` )
        } {}
        ( string_push_str o `end Cert\n\n` )
        ( string_push_str o `#print axioms Cert.«elab»\n` )
        ? holed { ( string_push_str o `#print axioms Cert.holes_elab\n` ) } {}
        ^ @ ?String { T o }
    } {}
    ? marked {
        ( __el_bound o depth )
        ( string_push_str o `/-- The term is C.Elab.elabIRMarked's of those words (formal/C/Elab.lean): whether it spawns, P, its\n` )
        ( string_push_str o `    spawn wrappers and entry, with the lent parameters P says it changes in place (Fn.thru) marked. -/\n` )
        ( string_push_str o `theorem «elab» : C.Elab.elabIRMarked ir ` ) ( string_push_str o aname )
        ( string_push_str o ? keep ` true` ` false` ) ( string_push_str o ` (C.Elab.marksOf P) = some (` )
        ( string_push_str o ? threads `true, P, spawns, entry) :=\n` `false, P, [], entry) :=\n` )
        ( string_push_str o `  C.Elab.elabIsMarked_sound _ _ _ _ _ _ _ (K.elabIsMarked_of (by decide +kernel))\n\n` )
    } {
        ? parts { ( __el_pieces o ends F keep aname depth ) } {}
        ? & threads keep {
            ( __el_bound o depth )
            ( string_push_str o `/-- The term (P, spawns, entry) with stubs at assumed is C.Elab.elabIR3Cond's of those words (formal/C/Elab.lean). -/\n` )
            ( string_push_str o `theorem «elab» : C.Elab.elabIR3Cond ir ` ) ( string_push_str o aname ) ( string_push_str o ` = some (P, spawns, entry) :=\n` )
            ? parts { ( __el_joined o `elabIR3Cond_of` `restB` - ( vec_len [i] ends ) 1 ) } {
                ( string_push_str o `  C.Elab.elabIs3Cond_sound _ _ _ _ _ (K.elabIs3Cond_of (by decide +kernel))\n\n` )
            }
        } {
            ? threads {
                ( __el_bound o depth )
                ( string_push_str o `/-- The term (P, spawns, entry) is C.Elab.elabIR3's of those words (formal/C/Elab.lean). -/\n` )
                ( string_push_str o `theorem «elab» : C.Elab.elabIR3 ir = some (P, spawns, entry) :=\n` )
                ? parts { ( __el_joined o `elabIR3_of` `restB` - ( vec_len [i] ends ) 1 ) } {
                    ( string_push_str o `  C.Elab.elabIs3_sound _ _ _ _ (K.elabIs3_of (by decide +kernel))\n\n` )
                }
            } {
                ? keep {
                    ( __el_bound o depth )
                    ( string_push_str o `/-- The term (P, entry) with stubs at assumed is C.Elab.elabIRCond's of those words (formal/C/Elab.lean). -/\n` )
                    ( string_push_str o `theorem «elab» : C.Elab.elabIRCond ir ` ) ( string_push_str o aname ) ( string_push_str o ` = some (P, entry) :=\n` )
                    ? parts { ( __el_joined o `elabIRCond_of` `restB` - ( vec_len [i] ends ) 1 ) } {
                        ( string_push_str o `  C.Elab.elabIsCond_sound _ _ _ _ (K.elabIsCond_of (by decide +kernel))\n\n` )
                    }
                } {
                    ( __el_bound o depth )
                    ( string_push_str o `/-- The term (P, entry) is C.Elab.elabIR's of those words (formal/C/Elab.lean). -/\n` )
                    ( string_push_str o `theorem «elab» : C.Elab.elabIR ir = some (P, entry) :=\n` )
                    ? parts { ( __el_joined o `elabIR_of` `restB` - ( vec_len [i] ends ) 1 ) } {
                        ( string_push_str o `  C.Elab.elabIs_sound _ _ _ (K.elabIs_of (by decide +kernel))\n\n` )
                    }
                }
            }
        }
    }
    ( string_push_str o `end Cert\n\n` )
    ( string_push_str o `#print axioms Cert.«elab»\n` )
    ^ @ ?String { T o }
}

// The constructors `C.Elab.elabIR` builds terms from (formal/C/Elab.lean:
// `go`, `rhsS`, `intrP`, `editS`, `callAny`, `letcallS`, `readP`,
// `operandE`, `operandP`, `fieldTemp`, `retR`, `modeOf`, `fnElab`, `elabIR`;
// step 6's `callindS`, `cloLitS`, `pairUp`, `capBinds`, `cloFnElab`,
// `envTy`, `ifaceFn`; step 7's `tyR`, `sndChain`; step 8's `dtorU`, `tyOf`
// and `go`'s `.letd`), as the translator writes them:
//   Stmt  .skip .seq .letv .letcall .assign .ite .exit .block .loop .push .free .edit .callc .letd
//         .unpair (AGORA-1323, `fstoreChain`: a number stored into a field)
//   Rhs   .expr .new .var .borrow .at .view .sat .pack .pair .fst .snd .inl .inr .getr
//         .field (AGORA-2256, `readPath`: a field by its path)
//         .lockNew .lockClone .chanSend .chanRecv .chanClose (step 9, `intrP`)
//         .getl (step 10, a result's error)
//   Expr  .any .lit .var .add .lt .len .slen .isl
//   Edit  .push .trunc .set (AGORA-1102, a number stored at an index)
//   PMode .inp .sink .inout
//   Eff   .replace .drop .realloc .dropIn
//   Ty    .int .vec .slice .prod .sum .fn .dtor .lk
//   Cross .any .send (a closure's class, `.any` the same word as Expr's; `.send` a
//         spawned one's, step 10)
// and the Bools of `resOwn := false` / `true` (a buffer, a struct or an
// option handed back) and of `.edit true` (a change through a borrow). A
// new constructor elabIR emits goes into this list too (Elab.lean says so
// above `elabIR`); the selftest's sweep fails if a certify program in the
// subset loses its Elab.lean.
// (`.takel` beside `.taker`: a result's error moved out of it by its arm.)
// (Step 8 adds `.letd` and `.dtor`, which elabIR builds for a value of a
// destructor type of the program's own, and its type; AGORA-1009 `.taker`,
// a match's payload handed over through a cursor, mvOperandS; AGORA-1054
// `.take` and `.callcE`, a run-once closure's code and call; AGORA-1116
// the Kind `.self` of what a result lending a parameter lends, beside its
// `.view`; AGORA-1243 `.slit`, a literal's static text bound to an
// immutable raw text or handed to a view parameter; AGORA-1257 `.undef`,
// an owner declared before its value; AGORA-1738 `.arc`, `.arcNew`,
// `.arcClone` and `.arcGet`, an `Arc`; AGORA-1323 `.unpair`, a number
// stored into a struct's field, the struct taken apart and made again;
// AGORA-1625 the Kind `.inner` of what a result read through an owner cell
// lends.)
// Of those, the ones elabIR builds for closures alone (step 6; step 7's
// structs build `.prod .pair .fst .snd` too).
: s ELAB_CLO_CTORS `callc pack callcE`
: s ELAB_CTORS `rv arc arcNew arcClone arcGet skip seq letv letcall assign ite exit block loop push free edit callc letd panic expr new var borrow at view sat pack pair fst snd field inl inr getr takel any lit add lt len slen isl trunc set inp sink inout replace drop realloc dropIn dropFld int vec slice prod sum fn dtor lockNew lockClone cellClone chanSend chanRecv chanClose lk getl send taker take callcE self slit undef cell unpair dup lent roll glob inner share own`

// Can Program.lean's term be `elabIR`'s at all? F when it holds a
// constructor outside ELAB_CTORS: `elabIs` compares the two terms
// constructor by constructor, so `elabIR ir = some (P, entry)` is then
// impossible whatever the core IR, and skipping Lean on it is exact. T
// decides nothing: Lean does. (`text` has passed shape.nu's grammar: ASCII,
// constructors written `.name`; the `import`/`open` lines are skipped. A
// `true` is no constructor: the translator writes it in `resOwn` and in
// constructors outside the list, `.edit true`, `.chanRecv true`.)
// Also F when it holds one of ELAB_CLO_CTORS but no `.fn`: elabIR builds
// `.callc` and `.pack` only for a call through, or a literal of, a variable
// of a closure type, and every closure type has an interface whose first
// parameter is a `.fn` (formal/C/Elab.lean says so above `elabIR`), so this
// skip is exact as well.
@ cert_elab_candidate s text → b {
    : ( Vec String ) ok ( string_split ( string_from ELAB_CTORS ) ` ` )
    : ( Vec String ) clo ( string_split ( string_from ELAB_CLO_CTORS ) ` ` )
    : ~ b has_clo F
    : ~ b has_fn F
    : ( Vec String ) ls ( nc_lines text )
    : i nl ( vec_len [String] ls )
    : ~ i q 0
    ~ < q nl {
        ?? ( vec_get [String] ls q ) {
            T l → {
                ? | ( string_starts_with l `import ` ) ( string_starts_with l `open ` ) {} {
                    : ( Slice u ) t ( slice_of_str ( string_data l ) )
                    : i n ( slice_len [u] t )
                    : ~ i k 0
                    ~ < k n {
                        : i c ( slice_byte t k )
                        ? ( __cl_word c ) {
                            // a word: a constructor when a `.` with no word
                            // character before it starts it
                            : ~ i e k
                            ~ & < e n ( __cl_word ( slice_byte t e ) ) { = e + e 1 }
                            : ~ b dotted F
                            ? > k 0 { ? == ( slice_byte t - k 1 ) 46 { = dotted T } {} } {}
                            ? & dotted > k 1 { ? ( __cl_word ( slice_byte t - k 2 ) ) { = dotted F } {} } {}
                            : String w ( string_new )
                            ( string_push_window w t k - e k )
                            ? dotted {
                                ? ! ( __cl_in w ok ) { ^ F } {}
                                ? ( __cl_in w clo ) { = has_clo T } {}
                                ? != 0 ( nurl_str_eq ( string_data w ) `fn` ) { = has_fn T } {}
                            } {}
                            = k e
                        } { = k + k 1 }
                    }
                }
            }
            F _ → {}
        }
        = q + q 1
    }
    ^ | ! has_clo has_fn
}

// The constructors a term holds (`.name` words, as cert_elab_candidate
// reads them), each once, in the order first met.
@ cert_ctors s text → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    : ( Vec String ) ls ( nc_lines text )
    : i nl ( vec_len [String] ls )
    : ~ i q 0
    ~ < q nl {
        : String l ( string_clone ( vec_at [String] ls q ) )
        ? | ( string_starts_with l `import ` ) ( string_starts_with l `open ` ) {} {
            : ( Slice u ) t ( slice_of_str ( string_data l ) )
            : i n ( slice_len [u] t )
            : ~ i k 0
            ~ < k n {
                : i c ( slice_byte t k )
                ? ( __cl_word c ) {
                    : ~ i e k
                    ~ & < e n ( __cl_word ( slice_byte t e ) ) { = e + e 1 }
                    : ~ b dotted F
                    ? > k 0 { ? == ( slice_byte t - k 1 ) 46 { = dotted T } {} } {}
                    ? & dotted > k 1 { ? ( __cl_word ( slice_byte t - k 2 ) ) { = dotted F } {} } {}
                    ? dotted {
                        : String w ( string_new )
                        ( string_push_window w t k - e k )
                        ? ! ( __cl_in w out ) { ( vec_push [String] out w ) } {}
                    } {}
                    = k e
                } { = k + k 1 }
            }
        }
        = q + q 1
    }
    ^ out
}

// Does the term hold any of the constructors `names`?
@ __enc_any ( Vec String ) cs s names → b {
    : ( Vec String ) want ( string_split ( string_from names ) ` ` )
    : i n ( vec_len [String] want )
    : ~ i k 0
    ~ < k n {
        ? ( __cl_in ( vec_at [String] want k ) cs ) { ^ T } {}
        = k + k 1
    }
    ^ F
}

// The encodings of C.Elab.elabIR's (docs/dev/TRANSLATION_TRUST.md, "The
// encodings") a term of the kernel's rests on, each a ledger row: the ones
// whose constructors it holds (generously: a row is named where it may
// apply; one named for nothing is only more to read). Numbers always.
@ cert_enc_ids s text → ( Vec String ) {
    : ( Vec String ) cs ( cert_ctors text )
    : ( Vec String ) out ( vec_new [String] )
    ( vec_push [String] out ( string_from `enc-numbers` ) )
    ? ( __enc_any cs `slice view new` ) { ( vec_push [String] out ( string_from `enc-raw-text` ) ) } {}
    ? ( __enc_any cs `sum prod pair fst snd inl inr isl getr getl` ) { ( vec_push [String] out ( string_from `enc-shapes` ) ) } {}
    ? ( __enc_any cs `dtor letd` ) { ( vec_push [String] out ( string_from `enc-destructors` ) ) } {}
    ? ( __enc_any cs `fn pack callc` ) { ( vec_push [String] out ( string_from `enc-closures` ) ) } {}
    ? ( __enc_any cs `send` ) { ( vec_push [String] out ( string_from `enc-threads` ) ) } {}
    // (AGORA-1639: a library handle's share that synchronises itself is
    // `.lk .int`, no channel: enc-cells)
    ? | ( __enc_any cs `lockNew chanSend chanRecv chanClose` ) >= ( nurl_str_find text `(.lk (` ) 0 { ( vec_push [String] out ( string_from `enc-channels` ) ) } {}
    // (AGORA-1187: the standard library's Shared T, a cell share)
    ? | ( __enc_any cs `cell` ) >= ( nurl_str_find text `(.lk .int)` ) 0 { ( vec_push [String] out ( string_from `enc-cells` ) ) } {}
    // (the walk's summaries read into the term: a `sink` or `inout`
    // parameter, a change through a borrow, a cursor, and a result that
    // lends a parameter whole, its `lends := [(j, .view), (j, .self)]`,
    // AGORA-1116)
    ? ( __enc_any cs `sink inout borrow sat edit self` ) { ( vec_push [String] out ( string_from `enc-summaries` ) ) } {}
    // (AGORA-1639: module globals set at start)
    ? >= ( nurl_str_find text `\ndef globals ` ) 0 { ( vec_push [String] out ( string_from `enc-globals` ) ) } {}
    ^ out
}

@ __cl_word i c → b { ^ | | | & >= c 65 <= c 90 & >= c 97 <= c 122 & >= c 48 <= c 57 == c 95 }

@ __cl_in String x ( Vec String ) v → b {
    : i n ( vec_len [String] v )
    : ~ i k 0
    ~ < k n {
        ?? ( vec_get [String] v k ) { T y → { ? ( string_eq x y ) { ^ T } {} } F _ → {} }
        = k + k 1
    }
    ^ F
}

// F.model (AGORA-1022): its sentences, proved or open, and its premises.
@ cert_model_en b proved → s {
    ? proved { ^ `Run from main, it computes and prints what its functional model (Model.lean, Model.main) says: the same result, or the same panic. Each write of its output is taken to complete; one the system cuts short or refuses is not modelled.` } {}
    ^ `What it computes is not claimed: it has no functional model here.`
}

@ cert_model_fi b proved → s {
    ? proved { ^ `Mainista ajettuna se laskee ja tulostaa sen, minkä sen funktionaalinen malli (Model.lean, Model.main) sanoo: saman tuloksen tai saman paniikin. Jokaisen tulosteen kirjoituksen oletetaan valmistuvan; järjestelmän katkaisemaa tai hylkäämää kirjoitusta ei mallinneta.` } {}
    ^ `Sitä, mitä se laskee, ei väitetä: sillä ei ole tässä funktionaalista mallia.`
}

@ cert_model_premises → s { ^ `lean-kernel functional-model` }
