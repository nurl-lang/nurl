import Gate
import A1
import A2
import A3
import B
import C
import D
import F
import K
/-! Run by `check.sh`: what the proof rests on, asked of Lean itself
(AGORA-1070; `Gate.lean` says how).

Every constant of every module of the seven libraries, and everything it
reaches, rests on `propext`, `Classical.choice` and `Quot.sound` only: no
admitted step, no proof by compiled code, no assumption of the proof's own
(`Gate.lean` names each). The command fails, naming the constants, otherwise. It also fails if a source file of the
libraries is imported by nothing (its proofs would not be checked), or if a
module of the proof imports anything but the proof (Lean's elaborator, say).

There is no list of theorems to keep here: a new theorem is checked because
it is in the environment, not because a line was added for it. -/
#formal_gate A1 A2 A3 B C D F

/-! The library a certificate's checks run on (AGORA-1407): `K/Pass.lean`
writes the declarations of its other modules, which are held to the same.
None of the seven above imports it. -/
#formal_forms K by K.Pass over A1 A2 A3 B C D F

/-! What the documents say of the proof is checked too. Every name they cite
with a library's prefix (`A2.memory_safe`) is a constant, a namespace or a
module of the proof, and every paragraph of a `lean` code block is text of
its sources: a theorem renamed, or a definition that gained an argument,
fails here until the document says so too. `rules` is the change rows
(`RULES.md`'s, one file a change). `B.bind` is a certificate's claim
(docs/dev/CERTIFICATE.md), not a name of the proof, and so is
`F.model`, the functional model's claim (AGORA-1022). -/
#formal_docs A1 A2 A3 B C D F in "CLAIM.md" "README.md" "RULES.md" "BLUEPRINT.md" "rules" except B.bind F.model

-- Kernel-checked completeness: every library call of C.Elab's subset (the runtime's read-only
-- calls among them, AGORA-1059) has a row in B.summaryTable of its kind (exact name or prefix),
-- and no name is listed twice, in the table or in C.Elab. The table has as many exact rows as
-- C.Elab has exact names, and as many prefix rows as it has prefixes: so every row names a
-- library call of the subset, and the table holds no stale row. (AGORA-1307: the exact names
-- are the intrinsics' and the foreign functions of numbers alone, `C.Elab.ffiNumB`, and of a
-- text and numbers, `C.Elab.ffiTextB`; AGORA-1644: and the compiler's scalar instructions,
-- `C.Elab.scalarPrimB`; AGORA-2234: the prefixes are the intrinsics' and those of the
-- compiler's operations on SIMD vectors, `C.Elab.vecPrefixB`.)
example :
    (let rows := B.summaryTable.map fun r => (r.isPrefix, C.Elab.bytesOf r.name)
     let ex := (rows.filter (!·.1)).map (·.2)
     let pre := (rows.filter (·.1)).map (·.2)
     let exact := C.Elab.intrinsicExact ++ C.Elab.ffiNumB.map (·.1) ++ C.Elab.ffiTextB.map (·.1) ++ C.Elab.scalarPrimB.map (·.1)
     let prefixes := C.Elab.intrinsicPrefix ++ C.Elab.vecPrefixB
     exact.all ex.contains && prefixes.all pre.contains &&
     ex.length == exact.length && pre.length == prefixes.length &&
     exact.eraseDups.length == exact.length &&
     prefixes.eraseDups.length == prefixes.length &&
     (ex ++ pre).eraseDups.length == rows.length) = true := by
  decide +kernel

-- ... and what a row of `B.summaryTable` names is what it holds (AGORA-1072).
-- A `proved` row holds a refinement (`B.Backing.proved`: the table does not
-- typecheck otherwise), a `B.Refines` over the row's own form.  Two things
-- its type does not say are checked here, on the table's own term:
--   * the theorem the row names (the string a certificate's ledger prints)
--     is the proof the row holds, is a theorem of `B/Summaries.lean`, and
--     is the one named after the row's callee (`B.vec_reserve_refines` for
--     `vec_reserve__`);
--   * the refinement is of the callee's operation of the Phase B model, by
--     a list kept here (`opOf`: `B.vecReserveOp` for `vec_reserve__`), not
--     by what the row or the theorem says of itself: the operation the
--     refinement holds is that constant, not a term in which it occurs.  That the operation
--     is the library function's code is phase B's reading of the source;
--   * the A2 form the row shows (the string) is the form the refinement is
--     about: read as a term over the operands' names (`B.Operands`'s
--     fields), it is that term.
-- A `model` row names a theorem of `B/Summaries.lean` about its model; what
-- that theorem says is less than a refinement, which is why the row is
-- `model`.
-- (`B` is open for the forms' `seqS`, the translation's sequence: `B.seqS`,
-- which is `C.Elab.seqS`, below)
open Lean Elab Command Term Meta B in
run_cmd liftTermElabM do
  let env ← getEnv
  let strOf (e : Expr) : MetaM String := do
    match (← whnf e) with
    | .lit (.strVal s) => pure s
    | e => throwError "B.summaryTable: not a string literal: {e}"
  let inSummaries (n : Name) : Bool :=
    (env.getModuleIdxFor? n).any fun i => env.header.moduleNames[i.toNat]! == `B.Summaries
  let fields := getStructureFields env ``B.Operands
  -- each modelled callee's operation of the Phase B model, listed here and
  -- not read off the row: the refinement a row holds must be of this one
  let opOf : List (String × Name) := [
    ("vec_new__", ``B.vecNewOp), ("vec_push__", ``B.vecPushOp), ("vec_len__", ``B.vecLenOp),
    ("vec_at__", ``B.vecAtOp), ("vec_get__", ``B.vecGetOp), ("vec_free__", ``B.vecFreeOp), ("vec_clear__", ``B.vecClearOp),
    ("vec_truncate__", ``B.vecTruncOp), ("vec_reserve__", ``B.vecReserveOp), ("vec_with_cap__", ``B.vecWithCapOp),
    ("box_new__", ``B.boxNewOp), ("box_get__", ``B.boxGetOp),
    ("vec_shrink_to_fit__", ``B.vecShrinkOp), ("vec_set__", ``B.vecSetOp),
    ("vec_put__", ``B.vecPutOp), ("slice_from_vec__", ``B.sliceFromVecOp),
    ("slice_len__", ``B.sliceLenOp), ("string_from", ``B.stringFromOp),
    ("string_data", ``B.stringDataOp), ("string_len", ``B.stringLenOp),
    ("string_push_str", ``B.stringPushStrOp), ("string_push_char", ``B.stringPushCharOp),
    ("slice_byte", ``B.sliceByteOp),
    ("slice_index_unquoted", ``B.sliceIndexUnquotedOp),
    ("string_free", ``B.stringFreeOp),
    ("string_new", ``B.stringNewOp), ("string_with_cap", ``B.stringWithCapOp),
    ("string_eq", ``B.stringEqOp), ("string_push_int", ``B.stringPushIntOp),
    ("string_substr", ``B.stringSubstrOp), ("string_from_slice", ``B.stringFromSliceOp), ("string_to_lower", ``B.stringToLowerOp),
    ("string_to_upper", ``B.stringToUpperOp),
    ("chan_new__", ``B.chanNewOp), ("Channel_share__", ``B.chanShareOp),
    ("arc_new__", ``B.arcNewOp), ("arc_clone__", ``B.arcCloneOp), ("arc_get__", ``B.arcGetOp),
    ("chan_send__", ``B.chanSendOp), ("chan_recv__", ``B.chanRecvOp),
    ("chan_try_recv__", ``B.chanTryRecvOp), ("chan_close__", ``B.chanCloseOp),
    ("nurl_str_len", ``B.nurlStrLenOp), ("nurl_str_cat", ``B.nurlStrCatOp),
    ("nurl_str_cat3", ``B.nurlStrCat3Op), ("nurl_str_cat4", ``B.nurlStrCat4Op),
    ("nurl_strdup", ``B.nurlStrdupOp), ("nurl_str_eq", ``B.nurlStrEqOp),
    ("nurl_str_cmp", ``B.nurlStrCmpOp), ("nurl_str_starts", ``B.nurlStrStartsOp),
    ("nurl_str_ends", ``B.nurlStrEndsOp), ("nurl_str_find", ``B.nurlStrFindOp),
    ("nurl_print", ``B.nurlPrintOp), ("nurl_println", ``B.nurlPrintlnOp),
    ("nurl_eprint", ``B.nurlEprintOp), ("nurl_eprintln", ``B.nurlEprintlnOp),
    ("nurl_print_int", ``B.nurlPrintIntOp), ("nurl_println_int", ``B.nurlPrintlnIntOp),
    ("nurl_eprint_int", ``B.nurlEprintIntOp), ("nurl_eprintln_int", ``B.nurlEprintlnIntOp),
    ("nurl_str_int", ``B.nurlStrIntOp), ("nurl_str_to_int", ``B.nurlStrToIntOp),
    ("nurl_str_float", ``B.nurlStrFloatOp), ("nurl_argv_get", ``B.nurlArgvGetOp),
    ("nurl_argv_count", ``B.nurlArgvCountOp), ("nurl_is_nan", ``B.nurlIsNanOp), ("nurl_is_inf", ``B.nurlIsInfOp), ("nurl_str_get", ``B.nurlStrGetOp), ("string_get", ``B.stringGetOp), ("slice_of_str", ``B.sliceOfStrOp),
    ("nurl_read_file", ``B.nurlReadFileOp), ("nurl_read_line", ``B.nurlReadLineOp), ("puts", ``B.putsOp)]
  let mut l ← whnf (mkConst ``B.summaryTable)
  let mut proved : Nat := 0
  let mut model : Nat := 0
  let mut assumed : Nat := 0
  while l.isAppOfArity ``List.cons 3 do
    let row ← whnf (l.getArg! 1)
    l ← whnf (l.getArg! 2)
    unless row.isAppOfArity ``B.SummaryRow.mk 7 do
      throwError "B.summaryTable: not a row: {row}"
    let name ← strOf (row.getArg! 0)
    let formText ← strOf (row.getArg! 2)
    let thm ← strOf (row.getArg! 3)
    let backing ← whnf (row.getArg! 6)
    if backing.isAppOfArity ``B.Backing.proved 1 then
      proved := proved + 1
      let rf ← whnf (backing.getArg! 0)
      unless rf.isAppOfArity ``B.Refinement.mk 8 do
        throwError "B.summaryTable: the row `{name}` holds no refinement: {rf}"
      -- the proof the row holds is the theorem it names
      let prf := rf.getArg! 7
      unless prf.getAppFn.constName? == some thm.toName do
        throwError "B.summaryTable: the row `{name}` names `{thm}`, and the proof it holds is `{prf}`"
      -- ... and it is the theorem of the row's own callee, by its name:
      -- `B.<callee>_refines`.  (Two rows may show one form, `vec_reserve__`
      -- and `vec_shrink_to_fit__` do: the form alone would let one row hold
      -- the other's theorem, which says nothing of its callee.)
      let callee := if name == "Channel_share__" then "chan_share"
        else String.ofList (name.toList.reverse.dropWhile (· == '_')).reverse
      unless thm == s!"B.{callee}_refines" do
        throwError "B.summaryTable: the row `{name}` names `{thm}`: a proved row's theorem is its callee's, `B.{callee}_refines`"
      -- ... and the refinement is of the callee's own operation of the
      -- model (`opOf`): a theorem with the right name that was stated of
      -- another operation is refused too.  The operation the refinement
      -- holds is that constant itself (up to eta), not a term that
      -- mentions it
      match opOf.lookup name with
      | some opn =>
        unless (rf.getArg! 5).eta.isConstOf opn do
          throwError "B.summaryTable: the row `{name}`'s refinement is not of its operation `{opn}`:{indentExpr (rf.getArg! 5)}"
      | none => throwError "B.summaryTable: the row `{name}` is `proved`, and formal/Check.lean lists no operation of the model for it"
      match env.find? thm.toName with
      | some (.thmInfo ti) =>
        unless inSummaries thm.toName do
          throwError "B.summaryTable: the row `{name}` names `{thm}`, which is no theorem of B/Summaries.lean"
        unless ti.type.isAppOf ``B.Refines do
          throwError "B.summaryTable: the row `{name}` is `proved`, but `{thm}` is no `B.Refines`"
      | _ => throwError "B.summaryTable: the row `{name}` names `{thm}`, which is no theorem"
      -- the form the row shows is the form the refinement is about
      let A := rf.getArg! 0
      unless A.isConstOf ``B.Operands do
        throwError "B.summaryTable: the row `{name}`'s form is not over `B.Operands`: {A}"
      let stx ← match Parser.runParserCategory env `term formText with
        | .ok stx => pure stx
        | .error err => throwError "B.summaryTable: the row `{name}`'s form `{formText}` is no term: {err}"
      withLocalDeclD `a A fun a => do
        let projs ← fields.mapM fun f => mkProjection a f
        let tys ← projs.mapM fun p => inferType p
        let decls := (fields.zip tys).map fun (f, t) => (f, fun (_ : Array Expr) => (pure t : TermElabM Expr))
        withLocalDeclsD decls fun xs => do
          let e ← elabTermEnsuringType stx (mkConst ``A2.Stmt)
          synthesizeSyntheticMVarsNoPostponing
          let e := (← instantiateMVars e).replaceFVars xs projs
          -- (a text with a hole, `_` say, would be made equal to anything below)
          if e.hasMVar then
            throwError "B.summaryTable: the row `{name}` shows the form `{formText}`, which leaves a hole: it is no whole statement"
          let want := (rf.getArg! 3).beta #[a]
          unless ← isDefEq e want do
            throwError "B.summaryTable: the row `{name}` shows the form `{formText}`, and its refinement is about{indentExpr want}"
    else if backing.isAppOfArity ``B.Backing.model 0 then
      model := model + 1
      match env.find? thm.toName with
      | some (.thmInfo _) =>
        unless inSummaries thm.toName do
          throwError "B.summaryTable: the row `{name}` names `{thm}`, which is no theorem of B/Summaries.lean"
      | _ => throwError "B.summaryTable: the row `{name}` names `{thm}`, which is no theorem"
    else if backing.isAppOfArity ``B.Backing.assumed 0 then
      assumed := assumed + 1
    else
      throwError "B.summaryTable: the row `{name}` has no status: {backing}"
  unless l.isAppOfArity ``List.nil 1 do
    throwError "B.summaryTable: not a list of rows: {l}"
  logInfo m!"formal summaries: {proved} proved rows hold a refinement of the form they show, by the theorem they name; {model} model, {assumed} assumed"

-- The forms' `seqS` is the translation's: a call's statement alone when
-- nothing follows it, the sequence otherwise.
example : ∀ a b : A2.Stmt, B.seqS a b = C.Elab.seqS a b := fun a b => by cases b <;> rfl
