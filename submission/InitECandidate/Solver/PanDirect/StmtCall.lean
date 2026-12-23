import InitECandidate.Solver.PanDirect.StmtComp

/-!
# Function Call & `decCall` Statement Soundness (`StmtCall.lean`)

Proves:
- `exec_emitAddSp_pos`: popping `argW` argument words off the stack (`≤ 1` step).
- `exec_call_body_step`: shared core for `.call` and `.decCall` (argument evaluation, `emitCall`,
  callee prologue, callee body, callee epilogue, `retStep`, argument pop).
- `exec_storeRetTarget`: storing `R_RET0..` into `none`, local slot, or global variable.
- `exec_stmt_call_step`: all 3 `info` cases of `.call` (`none`, no handler, with handler).
- `exec_stmt_decCall_step`: `.decCall` (allocation of fresh slot, continuation, restore).
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.PanSemStateFiniteExact Flapjack.Basis.Pure.MlString
open Flapjack.Pancake.PanLang
open Flapjack.Compiler.Encoders.Asm
open Flapjack.Compiler.Encoders.AsmSem
open Flapjack.Compiler.Encoders.RiscV.Target
open Flapjack.Compiler.Backend.LabToTarget

set_option autoImplicit false

/-! ## 1. `emitAddSp (8 * argW)` execution (`≤ 1` step) -/

private theorem addSp_pos_ok (argW : Nat) (h : argW ≤ 254) :
    riscvValidImm (.inl .add) (BitVec.ofInt 64 (8 * (argW : Int))) = true := by
  simp only [riscvValidImm, Bool.and_eq_true, decide_eq_true_eq]
  have hlo : riscvMin12.toInt = -2048 := by decide
  have hhi : riscvMax12.toInt = 2047 := by decide
  have hto : (BitVec.ofInt 64 (8 * (argW : Int))).toInt = 8 * (argW : Int) := by
    rw [BitVec.toInt_ofInt, Int.bmod_eq_of_le (by omega) (by omega)]
  omega

theorem exec_emitAddSp_pos {σ : Type} (decls : List (DeclHOL 64)) (K : NatE)
    (st : AsmState 64) (io : HolFfiState σ) (pc argW : Nat)
    (hok : AsmOkBase (mkSubmission decls K) st)
    (hpc : st.pc = BitVec.ofNat 64 pc)
    (hcode : CodeAt st.mem st.memDomain pc (emitAddSp (8 * (argW : Int))))
    (hrange : PcExecRange pc (progBytesLen (emitAddSp (8 * (argW : Int)))))
    (haw : argW ≤ 254) :
    AsmRun (mkSubmission decls K) st io 1
      (updPc (BitVec.ofNat 64 (pc + progBytesLen (emitAddSp (8 * (argW : Int)))))
        (updReg R_SP (st.regs R_SP + BitVec.ofNat 64 (8 * argW)) st)) io := by
  by_cases h0 : argW = 0
  · subst h0
    have hpb : progBytesLen (emitAddSp (8 * ((0 : Nat) : Int))) = 0 := by decide
    rw [hpb, Nat.add_zero]
    have hst : updPc (BitVec.ofNat 64 pc) (updReg R_SP (st.regs R_SP + BitVec.ofNat 64 0) st) = st := by
      cases st with
      | mk regs fpRegs mem memDomain pc0 lr align be failed =>
        simp only [updPc, updReg, show BitVec.ofNat 64 0 = 0 from rfl] at hpc ⊢
        subst hpc; congr 1; funext r; split_ifs with h; rw [h]; exact BitVec.add_zero _; rfl
    rw [hst]
    exact (AsmRun.refl _ _ _).weaken (by omega)
  · have hne : ((8 * (argW : Int)) == 0) = false := beq_eq_false_iff_ne.mpr (by omega)
    have hemit : emitAddSp (8 * (argW : Int)) =
        [.inst (.arith (.binop .add R_SP R_SP (.imm (BitVec.ofInt 64 (8 * (argW : Int))))))] := by
      simp [emitAddSp, hne]
    have hpb : progBytesLen (emitAddSp (8 * (argW : Int))) = 4 := by
      rw [hemit]; simp [progBytesLen, riscvEnc, riscvAst, riscvEncode]
    rw [hemit] at hcode
    rw [hpb] at hrange ⊢
    have hrun := exec_addi decls K st io pc R_SP R_SP (BitVec.ofInt 64 (8 * (argW : Int)))
      hok hpc hcode hrange (by decide) (by decide) (addSp_pos_ok argW haw)
    have hbv : BitVec.ofInt 64 (8 * (argW : Int)) = BitVec.ofNat 64 (8 * argW) := by
      rw [show 8 * (argW : Int) = ((8 * argW : Nat) : Int) by push_cast; rfl, BitVec.ofInt_natCast]
    rwa [hbv] at hrun

/-! ## 2. Shared call-core postcondition & theorem (`exec_call_body_step`) -/

/-- Postcondition immediately after a callee returns to `pcAfterCall` (after `emitAddSp`). -/
def CallAfterPost {σ : Type} (L : ProgLayout) (decls : List (DeclHOL 64)) (K : NatE)
    (env : LocalEnv) (fw aw pcAfterCall : Nat) (savedFp savedRa : BitVec 64)
    (panSt calleeOutSt : PanSemStateFiniteExact 64 σ) (st : AsmState 64)
    (steps : Nat) (calleeRes : Option (PanSemResultExact 64)) : Prop :=
  match calleeRes with
  | some (.returned rv) =>
      isFlatShape (shapeOfHOLExact rv) = true ∧
      (flattenWords rv).length ≤ 8 ∧
      ∃ st' : AsmState 64,
        AsmRun (mkSubmission decls K) st panSt.ffi steps st' calleeOutSt.ffi ∧
        StateRel L decls K env fw aw 0 { calleeOutSt with locals := panSt.locals } st' ∧
        st'.pc = BitVec.ofNat 64 pcAfterCall ∧
        st'.regs R_FP = st.regs R_FP ∧
        st'.regs R_EXN = 0 ∧
        (∀ (i : Nat) (hi : i < (flattenWords rv).length),
          st'.regs (R_RET0 + i) = (flattenWords rv)[i]) ∧
        wordStoredAt st'.mem (st.regs R_FP) savedFp ∧
        wordStoredAt st'.mem (st.regs R_FP + 8) savedRa ∧
        CallerStackPreserved (st.regs R_FP) aw st.mem st'.mem ∧
        ShadowedMemPreserved env (st.regs R_FP) st.mem st'.mem
  | some (.exception eid ev) =>
      ∃ (id : Nat) (ew : BitVec 64),
        L.exnId eid = some id ∧ 0 < id ∧ id ≤ 2047 ∧ ev = .val (.word ew) ∧
      ∃ st' : AsmState 64,
        AsmRun (mkSubmission decls K) st panSt.ffi steps st' calleeOutSt.ffi ∧
        StateRel L decls K env fw aw 0 { calleeOutSt with locals := panSt.locals } st' ∧
        st'.pc = BitVec.ofNat 64 pcAfterCall ∧
        st'.regs R_FP = st.regs R_FP ∧
        st'.regs R_EXN = BitVec.ofNat 64 id ∧
        st'.regs R_RET0 = ew ∧
        wordStoredAt st'.mem (st.regs R_FP) savedFp ∧
        wordStoredAt st'.mem (st.regs R_FP + 8) savedRa ∧
        CallerStackPreserved (st.regs R_FP) aw st.mem st'.mem ∧
        ShadowedMemPreserved env (st.regs R_FP) st.mem st'.mem
  | some (.finalFfi ev) =>
      AsmHalt (mkSubmission decls K) st panSt.ffi steps (.ffiOutcome ev) calleeOutSt.ffi
  | _ => False

private theorem decl_function_of_mem_extractFunctions (decls : List (DeclHOL 64))
    (name : MlS) (params : List (MlS × ShapeHOL)) (body : ProgHOL 64) (retSh : ShapeHOL)
    (h : (name, params, body, retSh) ∈ extractFunctions decls) :
    ∃ fi : FunDeclHOL 64, .function fi ∈ decls ∧
      fi.name = name ∧ fi.params = params ∧ fi.body = body ∧ fi.returnShape = retSh := by
  induction decls with
  | nil => simp [extractFunctions] at h
  | cons d ds ih =>
    cases d with
    | function fi =>
      simp only [extractFunctions, List.mem_cons, Prod.mk.injEq] at h
      rcases h with ⟨h1, h2, h3, h4⟩ | hr
      · exact ⟨fi, by simp, h1.symm, h2.symm, h3.symm, h4.symm⟩
      · obtain ⟨fi', hm, h1, h2, h3, h4⟩ := ih hr
        exact ⟨fi', by simp [hm], h1, h2, h3, h4⟩
    | name _ _ | decl _ _ _ | exnDecl _ _ =>
      obtain ⟨fi', hm, h1, h2, h3, h4⟩ := ih h
      exact ⟨fi', by simp [hm], h1, h2, h3, h4⟩

private theorem flattenWordsList_length_eq_paramsWords
    (params : List (MlS × ShapeHOL)) (argVals : List (ValueHOL 64))
    (hflat : ∀ p ∈ params, isFlatShape p.2 = true)
    (hlen : params.length = argVals.length)
    (hsh : (params.zip argVals).all (fun p => shapeEqHOL p.1.2 (shapeOfHOLExact p.2)) = true) :
    (flattenWordsList argVals).length = paramsWords params := by
  induction params generalizing argVals with
  | nil =>
    cases argVals with
    | nil => rfl
    | cons _ _ => simp at hlen
  | cons p ps ih =>
    cases argVals with
    | nil => simp at hlen
    | cons v vs =>
      simp only [List.zip_cons_cons, List.all_cons, Bool.and_eq_true] at hsh
      simp only [List.length_cons, Nat.add_right_cancel_iff] at hlen
      have hfp : isFlatShape p.2 = true := hflat p (by simp)
      have hshEq : p.2 = shapeOfHOLExact v := (shapeEqHOL_eq_iff _ _).mp hsh.1
      have hvLen : (flattenWords v).length = shapeWords p.2 := by
        rw [flattenWords_length_eq_shapeWords v (by rw [← hshEq]; exact hfp), ← hshEq]
      simp only [flattenWordsList, List.length_append, paramsWords, List.map_cons, List.sum_cons]
      rw [hvLen, ih vs (fun q hq => hflat q (by simp [hq])) hlen hsh.2]
      rfl

set_option maxHeartbeats 400000 in
theorem exec_call_body_step {σ : Type} (L : ProgLayout) (decls : List (DeclHOL 64)) (K : NatE)
    (budget : MlS → Nat) (M : Nat)
    (hchk : programCheck decls budget M = true)
    (hL : L = buildLayout decls)
    (hadm : (mkSubmission decls K).Admitted)
    (env : LocalEnv) (fw aw curPc : Nat) (savedFp savedRa : BitVec 64)
    (panSt calleeOutSt : PanSemStateFiniteExact 64 σ) (st : AsmState 64)
    [DecidablePred panSt.memaddrs]
    (fname : MlS) (args : List (ExpHOL 64)) (fmeta : FnMeta)
    (argVals : List (ValueHOL 64))
    (calleeBody : ProgHOL 64) (calleeLocals : HolFiniteMapExact MlS (ValueHOL 64)) (retSh : ShapeHOL)
    (calleeRes : Option (PanSemResultExact 64)) (calleeSteps : Nat)
    (hrel : StateRel L decls K env fw aw 0 panSt st)
    (hpc : st.pc = BitVec.ofNat 64 curPc)
    (hlookFn : L.lookupFn fname = some fmeta)
    (hwfArgs : expListWf L env args = true)
    (haw254 : paramsWords fmeta.params ≤ 254)
    (hroomArgs : stackStart + 8 * (fw + expListStackNeed env args) ≤ (st.regs R_FP).toNat)
    (hroomCallee : stackStart + 8 * (fw + paramsWords fmeta.params + budget fname) ≤ (st.regs R_FP).toNat)
    (hevalArgs : evalListHOLFinite panSt args = some argVals)
    (hlookCode : lookupCodeHOLFinite panSt.code.lookup fname argVals = some (calleeBody, calleeLocals, retSh))
    (hcPrefix : CodeLoadedAt decls curPc
      (compileExpList L env args ++
       emitCall (curPc + progBytesLen (compileExpList L env args)) fmeta.entryPc ++
       emitAddSp (8 * (paramsWords fmeta.params : Int))))
    (hrangePrefix : PcExecRange curPc
      (progBytesLen (compileExpList L env args) + 8 +
       progBytesLen (emitAddSp (8 * (paramsWords fmeta.params : Int)))))
    (hcur4 : curPc % 4 = 0)
    (hwsFp : wordStoredAt st.mem (st.regs R_FP) savedFp)
    (hwsRa : wordStoredAt st.mem (st.regs R_FP + 8) savedRa)
    (hresGood : calleeRes = none ∨ calleeRes = some .break ∨ calleeRes = some .continue ∨
      calleeRes = some .error ∨ calleeRes = some .timeOut → False)
    (hcalleePost :
      ∀ (fi : FunDeclHOL 64) (m : FnMeta),
        .function fi ∈ decls →
        fi.name = fname → fi.params = fmeta.params → fi.body = calleeBody → fi.returnShape = retSh →
        L.lookupFn fname = some m → m = fmeta →
        let calleeFw := countFrameWords 0 calleeBody
        let calleeEnv := initParamEnv fi.params
        let bodyPc := m.entryPc + prologueBytes calleeFw
        let epiPc := bodyPc + stmtBytes L calleeEnv 0 calleeBody
        ∀ (stPro : AsmState 64) (retPc : Nat),
          (retPc = curPc + progBytesLen (compileExpList L env args) + 4 ∨
           retPc = curPc + progBytesLen (compileExpList L env args) + 8) →
          StateRel L decls K calleeEnv calleeFw (paramsWords fi.params) 0
            (callEntryStateHOLFinite panSt calleeLocals) stPro →
          EnvSlotsAbove 0 calleeEnv →
          stPro.pc = BitVec.ofNat 64 bodyPc →
          stPro.regs R_FP = st.regs R_SP - BitVec.ofNat 64 (8 * paramsWords fi.params) - 16 →
          stackStart + 8 * (calleeFw + (budget fname - (2 + calleeFw))) ≤ (stPro.regs R_FP).toNat →
          CodeLoadedAt decls bodyPc (compileStmt L calleeEnv 0 bodyPc epiPc none calleeBody) →
          PcExecRange bodyPc (stmtBytes L calleeEnv 0 calleeBody) →
          bodyPc % 4 = 0 → epiPc % 4 = 0 → epiPc < 2 ^ 63 →
          bodyPc + stmtBytes L calleeEnv 0 calleeBody ≤ epiPc →
          epiPc - bodyPc ≤ 1000000 →
          wordStoredAt stPro.mem (stPro.regs R_FP) (st.regs R_FP) →
          wordStoredAt stPro.mem (stPro.regs R_FP + 8) (BitVec.ofNat 64 retPc) →
          StmtPost L decls K calleeEnv 0 calleeFw (paramsWords fi.params) bodyPc epiPc none calleeBody
            (st.regs R_FP) (BitVec.ofNat 64 retPc)
            (callEntryStateHOLFinite panSt calleeLocals) stPro calleeSteps calleeRes calleeOutSt) :
    let pcAfterCall := curPc + progBytesLen (compileExpList L env args) + 8 +
      progBytesLen (emitAddSp (8 * (paramsWords fmeta.params : Int)))
    CallAfterPost L decls K env fw aw pcAfterCall savedFp savedRa panSt calleeOutSt st
      (progStepsLen (compileExpList L env args) + 4 + (10 + calleeSteps)) calleeRes := by
  -- 1. Unpack `lookupCodeHOLFinite` and link with `DeclsLoaded` + `programCheck`
  have hcodeEx : ∃ params, panSt.code.lookup fname = some (params, calleeBody, retSh) ∧
      (params.map Prod.fst).Nodup ∧ params.length = argVals.length ∧
      (params.zip argVals).all (fun p => shapeEqHOL p.1.2 (shapeOfHOLExact p.2)) = true ∧
      calleeLocals.lookup = List.foldl (fun (m : MlS → Option (ValueHOL 64)) (e : MlS × ValueHOL 64) =>
        fun c => if c = e.1 then some e.2 else m c) (fun _ => none) ((params.map Prod.fst).zip argVals) := by
    unfold lookupCodeHOLFinite at hlookCode
    split at hlookCode
    · cases hlookCode
    · rename_i body' cLoc' rSh' hlc
      simp only [Option.some.injEq, Prod.mk.injEq] at hlookCode
      obtain ⟨rfl, hcl, rfl⟩ := hlookCode
      unfold lookupCodeHOLExact at hlc
      cases hcf : panSt.code.lookup fname with
      | none => simp [hcf] at hlc
      | some triple =>
        rcases triple with ⟨ps, bd, rs⟩
        simp only [hcf] at hlc
        split_ifs at hlc with hcond
        simp only [Option.some.injEq, Prod.mk.injEq] at hlc
        obtain ⟨rfl, hlocEq, rfl⟩ := hlc
        have hcl' : calleeLocals.lookup = cLoc' := congrArg HolFiniteMapExact.lookup hcl.symm
        exact ⟨ps, rfl, hcond.1, hcond.2.1, hcond.2.2, hcl'.trans hlocEq.symm⟩
  obtain ⟨params, hcodeLookup, hndParams, hlenParams, hshParams, hlocLookup⟩ := hcodeEx
  obtain ⟨m0, hm0Look, hm0Params, hm0Ret, hm0Fw, _, hmemExt⟩ :=
    hrel.declsOk.2.2.2.2.2.2.1 fname params calleeBody retSh hcodeLookup
  have hm0Eq : m0 = fmeta := by rw [hm0Look] at hlookFn; exact Option.some.inj hlookFn
  rcases hm0Eq.symm with rfl
  obtain ⟨fi, hfiMem, hfiName, hfiParams, hfiBody, hfiRet⟩ :=
    decl_function_of_mem_extractFunctions decls fname params calleeBody retSh hmemExt
  -- Extract `fnCheck` facts for `fi`
  have hfc : fnCheck L budget M fi = true := by
    have hchk0 := hchk
    simp only [programCheck, Bool.and_eq_true, List.all_eq_true] at hchk0
    have := hchk0.1.1.2 (.function fi) hfiMem
    rwa [← hL] at this
  simp only [fnCheck, Bool.and_eq_true, List.all_eq_true, decide_eq_true_eq] at hfc
  obtain ⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨hflatParams, _hflatRet⟩, _hwfBody⟩, hcalleeFw256⟩, _hpw254⟩, _hrw8⟩, hbb1M⟩, _hstrM⟩, _hwhM⟩, hbudGe⟩, _hstkB⟩ := hfc
  rw [hfiName] at hbudGe
  rw [hfiParams] at hflatParams
  rw [hfiBody] at hcalleeFw256 hbb1M hbudGe
  set argW := paramsWords fmeta.params
  set calleeFw := countFrameWords 0 calleeBody
  have hargValsLen : (flattenWordsList argVals).length = argW := by
    dsimp only [argW]; rw [hm0Params]
    exact flattenWordsList_length_eq_paramsWords params argVals hflatParams hlenParams hshParams
  -- 2. Split `hcPrefix`
  rw [codeLoadedAt_append, codeLoadedAt_append] at hcPrefix
  obtain ⟨⟨hcArgs, hcCall⟩, hcPopArgs⟩ := hcPrefix
  rw [progBytesLen_append, emitCall_bytes] at hcPopArgs
  -- 3. Evaluate arguments via `compileExpList_correct`
  have hfpB : stackStart + 8 * fw ≤ (st.regs R_FP).toNat ∧ (st.regs R_FP).toNat + 16 + 8 * aw ≤ ramEnd :=
    ⟨by have := hrel.fpBounds.1; omega, hrel.fpBounds.2⟩
  have hspOkArgs := stateRel_stackOk hrel (by simpa using hroomArgs)
  obtain ⟨st1, hrunArgs, hok1, hpc1, hsp1, hregs1, hws1, hframe1⟩ :=
    compileExpList_correct L decls K hadm env fw aw 0 panSt st curPc args argVals hrel hpc
      (hcArgs _ _ hrel.codeLoaded) (pcExecRange_sub hrangePrefix (Nat.le_refl _) (by omega))
      hwfArgs (by simpa using hroomArgs) hevalArgs
  rw [hargValsLen] at hsp1
  have hfp1 : st1.regs R_FP = st.regs R_FP := hregs1 R_FP (by decide) (by decide) (by decide) (by decide)
  have hbase1 : st1.regs R_BASE = BitVec.ofNat 64 sourceBase :=
    (hregs1 R_BASE (by decide) (by decide) (by decide) (by decide)).trans hrel.regBase
  have hgp1 : st1.regs R_GP = BitVec.ofNat 64 heapEnd :=
    (hregs1 R_GP (by decide) (by decide) (by decide) (by decide)).trans hrel.regGp
  have hrel1 : StateRel L decls K env fw aw argW panSt st1 :=
    stateRel_of_stackMemFrame hadm hrel hok1 hregs1
      (by rw [hsp1, hrel.spEq, BitVec.sub_sub, ← BitVec.ofNat_add]; congr 2; omega)
      hspOkArgs (by omega) hframe1
  have hfpPres1 := frame_preserved_of_stackMemFrame hfpB hrel.locals.1
    (by simpa [hrel.spEq] using hframe1) hwsFp hwsRa
  -- 4. Extract compiled callee code via `codeAt_compileFunction_of_programCheck`
  have hcodeFn : ∀ (mem : BitVec 64 → BitVec 8) (dom : BitVec 64 → Prop),
      ProgramCodeLoaded decls mem dom →
      ∃ m : FnMeta, L.lookupFn fname = some m ∧ m = fmeta ∧
        m.entryPc % 4 = 0 ∧ bootstrapAnchorPc + 24 ≤ m.entryPc ∧
        m.entryPc + prologueBytes calleeFw + stmtBytes L (initParamEnv params) 0 calleeBody + epilogueBytes ≤
          initialPc + codeSizeLimit ∧
        PcExecRange m.entryPc (prologueBytes calleeFw + stmtBytes L (initParamEnv params) 0 calleeBody + epilogueBytes) ∧
        CodeAt mem dom m.entryPc (compileFunction L m.entryPc params calleeBody) := by
    intro mem dom hpcl
    obtain ⟨m, hml, hmp, hmr, hmf, hmb, hm4, hmlo, hmhi, hmrg, hmcd⟩ :=
      codeAt_compileFunction_of_programCheck decls budget M hchk mem dom hpcl fi hfiMem
    rw [← hL] at hml hmb hmcd
    rw [hfiName] at hml
    have hmeq : m = fmeta := by rw [hml] at hlookFn; exact Option.some.inj hlookFn
    rw [hmf, hmb, hfiParams, hfiBody] at hmhi hmrg
    rw [hfiParams, hfiBody] at hmcd
    exact ⟨m, hml, hmeq, hm4, hmlo, by dsimp only [calleeFw]; omega, by dsimp only [calleeFw]; exact hmrg, hmcd⟩
  obtain ⟨m_fn, _, hmeq_fn, hm4, hmlo, hmhi, hmrg, _⟩ := hcodeFn st1.mem st1.memDomain hrel1.codeLoaded
  rw [hmeq_fn] at hm4 hmlo hmhi hmrg
  have hcalleeFnLoaded : CodeLoadedAt decls fmeta.entryPc (compileFunction L fmeta.entryPc params calleeBody) := by
    intro mem dom hpcl
    obtain ⟨m, _, rfl, _, _, _, _, hcd⟩ := hcodeFn mem dom hpcl
    exact hcd
  unfold compileFunction at hcalleeFnLoaded
  rw [codeLoadedAt_append, codeLoadedAt_append] at hcalleeFnLoaded
  obtain ⟨⟨hcPro, hcBody⟩, hcEpi⟩ := hcalleeFnLoaded
  have hproB : progBytesLen (emitPrologue calleeFw) = prologueBytes calleeFw := prologueBytes_eq calleeFw
  change CodeLoadedAt decls (fmeta.entryPc + progBytesLen (emitPrologue calleeFw)) _ at hcBody
  change CodeLoadedAt decls (fmeta.entryPc + progBytesLen (emitPrologue calleeFw ++ _)) _ at hcEpi
  rw [hproB] at hcBody
  set pcCall := curPc + progBytesLen (compileExpList L env args)
  set bodyPc := fmeta.entryPc + prologueBytes calleeFw
  set bBytes := stmtBytes L (initParamEnv params) 0 calleeBody
  set calleeEpiPc := bodyPc + bBytes
  have hbodyPc4 : bodyPc % 4 = 0 := by
    dsimp only [bodyPc]; unfold prologueBytes; split_ifs <;> omega
  have hbBytes4 : bBytes % 4 = 0 := by
    have hfc2 := hchk
    simp only [programCheck, Bool.and_eq_true, List.all_eq_true] at hfc2
    have hf := hfc2.1.1.2 (.function fi) hfiMem
    simp only [fnCheck, Bool.and_eq_true, decide_eq_true_eq] at hf
    rw [← hL, hfiParams, hfiBody] at hf
    exact stmtBytes_mod4 L (initParamEnv params) 0 bodyPc calleeEpiPc none calleeBody
      hf.1.1.1.1.1.1.1.1.2 (by simp only [initialPc, codeSizeLimit] at hmhi; omega)
      (by simp only [initialPc, codeSizeLimit] at hmhi; omega) (Nat.le_refl _) (by omega) (fun _ h => by cases h)
  have hbodyBytesEq : progBytesLen (compileStmt L (initParamEnv params) 0 bodyPc calleeEpiPc none calleeBody) = bBytes := by
    have hfc2 := hchk
    simp only [programCheck, Bool.and_eq_true, List.all_eq_true] at hfc2
    have hf := hfc2.1.1.2 (.function fi) hfiMem
    simp only [fnCheck, Bool.and_eq_true, decide_eq_true_eq] at hf
    rw [← hL, hfiParams, hfiBody] at hf
    exact compileStmt_bytesLen_of_bounds L (initParamEnv params) 0 bodyPc calleeEpiPc none calleeBody
      hf.1.1.1.1.1.1.1.1.2 (by simp only [initialPc, codeSizeLimit] at hmhi; omega)
      (by simp only [initialPc, codeSizeLimit] at hmhi; omega) (Nat.le_refl _) (by omega) (fun _ h => by cases h)
  rw [progBytesLen_append, hproB, hbodyBytesEq] at hcEpi
  -- 5. Execute `emitCall pcCall fmeta.entryPc` (≤ 2 steps)
  have hpcCall4 : pcCall % 4 = 0 := by
    have h4 := progBytesLen_eq_four_mul_steps (compileExpList L env args)
    dsimp only [pcCall]; omega
  have hrangeCall : PcExecRange pcCall 8 := pcExecRange_sub hrangePrefix (by omega) (by omega)
  have hoffCall : asmJumpOffsetOkExact riscvConfig
      (BitVec.ofNat 64 fmeta.entryPc - BitVec.ofNat 64 pcCall) = true := by
    apply asmJumpOffsetOk_of_diff _ (by simp only [initialPc, codeSizeLimit] at hmhi; omega) hpcCall4 hm4 _
    · rcases hrangeCall with ⟨_, b⟩ | ⟨_, b⟩ <;> simp only [bootstrapAnchorPc, initialPc, codeSizeLimit, ffiOffset] at b ⊢ <;> omega
    · rcases hrangeCall with ⟨a, b⟩ | ⟨a, b⟩
      · left; simp only [bootstrapAnchorPc, initialPc, codeSizeLimit, ffiOffset] at a b hmlo hmhi ⊢; omega
      · by_cases hle : pcCall ≤ fmeta.entryPc
        · left; simp only [bootstrapAnchorPc, initialPc, codeSizeLimit] at a b hmlo hmhi ⊢; omega
        · right; simp only [bootstrapAnchorPc, initialPc, codeSizeLimit] at a b hmlo hmhi ⊢; omega
  obtain ⟨retPc, hretPcCases, hrunCall, hretStep⟩ :=
    exec_emitCall decls K st1 panSt.ffi pcCall fmeta.entryPc hok1 hpc1
      (hcCall _ _ hrel1.codeLoaded) hrangeCall hoffCall
  let stCall := updPc (BitVec.ofNat 64 fmeta.entryPc) (updReg R_RA (BitVec.ofNat 64 retPc) st1)
  have hokCall : AsmOkBase (mkSubmission decls K) stCall :=
    ⟨hok1.memDomain_eq, hok1.lr_eq, hok1.be_eq, hok1.align_eq, hok1.not_failed⟩
  -- 6. Execute `emitPrologue calleeFw` (≤ 5 steps)
  have hspCallOk : StackOk (stCall.regs R_SP) (2 + calleeFw) := by
    have h1 : stCall.regs R_SP = st1.regs R_SP := by simp [stCall, updPc, updReg, show R_SP ≠ R_RA by decide]
    rw [h1]
    exact stateRel_stackOk (room := 2 + calleeFw) hrel1 (by rw [hfp1]; omega)
  obtain ⟨stPro, hrunPro, hokPro, hpcPro, hmemPro, hfpPro, hspPro, hregsPro, hwsProFp, hwsProRa, hpresProMem⟩ :=
    exec_prologue decls K hadm stCall panSt.ffi fmeta.entryPc calleeFw hokCall rfl
      (hcPro _ _ hrel1.codeLoaded)
      (pcExecRange_sub hmrg (Nat.le_refl _) (by omega)) hcalleeFw256 hspCallOk
  -- Establish `StateRel` for callee at `stPro`
  have hspCallEq : stCall.regs R_SP = st.regs R_SP - BitVec.ofNat 64 (8 * argW) := by
    simp [stCall, updPc, updReg, show R_SP ≠ R_RA by decide, hsp1]
  have hfpProEq : stPro.regs R_FP = st.regs R_SP - BitVec.ofNat 64 (8 * argW) - 16 := by
    rw [hfpPro, hspCallEq]
  have hsp1_toNat : (st.regs R_SP - BitVec.ofNat 64 (8 * argW)).toNat = (st.regs R_FP).toNat - 8 * (fw + argW) := by
    rw [hrel.spEq, BitVec.sub_sub, ← BitVec.ofNat_add]
    have hle : 8 * (fw + argW) ≤ (st.regs R_FP).toNat := by
      simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hroomCallee; omega
    have hlt : 8 * (fw + argW) < 2 ^ 64 := by have := (st.regs R_FP).isLt; omega
    rw [show 8 * (fw + 0) + 8 * argW = 8 * (fw + argW) by omega,
      BitVec.toNat_sub_of_le (by simp only [BitVec.le_def, BitVec.toNat_ofNat]; omega),
      BitVec.toNat_ofNat, Nat.mod_eq_of_lt hlt]
  have hfpPro_toNat : (stPro.regs R_FP).toNat = (st.regs R_FP).toNat - 8 * (fw + argW) - 16 := by
    rw [hfpProEq]
    have h16 : 16 ≤ (st.regs R_SP - BitVec.ofNat 64 (8 * argW)).toNat := by
      rw [hsp1_toNat]; simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hroomCallee; omega
    rw [BitVec.toNat_sub_of_le (by simp only [BitVec.le_def, show (16 : BitVec 64).toNat = 16 from rfl]; omega), hsp1_toNat]; simp
  have hfpProA : (stPro.regs R_FP).toNat % 8 = 0 := by
    rw [hfpPro_toNat]; have := hrel.fpAligned; omega
  have hfpProB : stackStart + 8 * (calleeFw + 0) ≤ (stPro.regs R_FP).toNat ∧
      (stPro.regs R_FP).toNat + 16 + 8 * argW ≤ ramEnd := by
    rw [hfpPro_toNat]; have := hrel.fpBounds.2; omega
  have hpresGeSp1 : ∀ a : BitVec 64, (st1.regs R_SP).toNat ≤ a.toNat → stPro.mem a = st1.mem a := by
    intro a ha
    exact hpresProMem a (Or.inr (by simp [stCall, updPc, updReg, show R_SP ≠ R_RA by decide]; exact ha))
  have hpresLtStack : ∀ a : BitVec 64, a.toNat < stackStart → stPro.mem a = st1.mem a := by
    intro a ha
    exact hpresProMem a (Or.inl (by rw [← hfpPro, hfpPro_toNat]; simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hroomCallee ha ⊢; omega))
  have hcodePro : ProgramCodeLoaded decls stPro.mem stPro.memDomain := by
    rw [hokPro.memDomain_eq, ← hok1.memDomain_eq]
    apply programCodeLoaded_preserved_by_ram_write hadm hrel1.codeLoaded
    intro a ha; apply hpresLtStack; have hd := regions_disjoint; simp only [heapStart] at hd; omega
  have hordPro : OrdinaryMemRel panSt.memory stPro.mem := by
    intro a ha
    have h1 := hrel1.ordMem a ha
    cases hm : panSt.memory a with
    | word w =>
      rw [hm] at h1
      apply wordStoredAt_congr h1
      intro b hb; apply hpresLtStack
      have hdom := (ordinaryDomain_iff a).mp ha; unfold inOrdinaryBytes at hdom
      have hhe8 : heapEnd % 8 = 0 := by decide
      have hd := regions_disjoint
      rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
        Nat.mod_eq_of_lt (by simp only [heapStart] at hd; omega : a.toNat + b < 2 ^ 64)]
      simp only [heapStart] at hd; omega
  have hglobsPro : GlobalsRel L panSt.globals stPro.mem := by
    refine ⟨hrel1.globs.1, hrel1.globs.2.1, fun i g hget => ?_⟩
    obtain ⟨w, hwg, hwsG⟩ := hrel1.globs.2.2 i g hget
    refine ⟨w, hwg, wordStoredAt_congr hwsG fun b hb => ?_⟩
    apply hpresLtStack
    have hiLt : i < globalsWords := by have := (List.getElem?_eq_some_iff.mp hget).1; have := hrel1.globs.1; omega
    have hlt2 : heapEnd + 8 * i + b < stackStart := by
      simp only [heapEnd, stackStart, ramEnd, ramStart, ramSize, stackSize, globalsWords] at hiLt ⊢; omega
    rw [BitVec.toNat_add, BitVec.toNat_ofNat, BitVec.toNat_ofNat,
      Nat.mod_eq_of_lt (by simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hlt2; omega : heapEnd + 8 * i < 2 ^ 64),
      Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
      Nat.mod_eq_of_lt (by simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hlt2; omega)]
    exact hlt2
  -- Callee `LocalEnvRel` from `initParamEnv_localEnvRel`!
  have hwordsArgsPro : wordsStoredDown stPro.mem
      (stPro.regs R_FP + 16 + BitVec.ofNat 64 (8 * paramsWords params) - 8) (flattenWordsList argVals) := by
    have haddr : stPro.regs R_FP + 16 + BitVec.ofNat 64 (8 * paramsWords params) - 8 = st.regs R_SP - 8 := by
      rw [hfpProEq]
      have hargEq : paramsWords params = argW := by dsimp only [argW]; rw [hm0Params]
      rw [hargEq]
      have h16 : st.regs R_SP - BitVec.ofNat 64 (8 * argW) - 16 + 16 = st.regs R_SP - BitVec.ofNat 64 (8 * argW) := by
        apply BitVec.eq_of_toNat_eq; simp
      rw [h16]
      have harg : st.regs R_SP - BitVec.ofNat 64 (8 * argW) + BitVec.ofNat 64 (8 * argW) = st.regs R_SP := by
        apply BitVec.eq_of_toNat_eq; simp
      rw [harg]
    rw [haddr]
    apply wordsStoredDown_congr hws1
    intro i hi b hb
    apply hpresGeSp1
    rw [hsp1, hsp1_toNat]
    have hspSub : (st.regs R_SP - 8 - BitVec.ofNat 64 (8 * i)).toNat = (st.regs R_FP).toNat - 8 * (fw + i + 1) := by
      rw [hrel.spEq, BitVec.sub_sub, BitVec.sub_sub, show (8 : BitVec 64) = BitVec.ofNat 64 8 from rfl,
        ← BitVec.ofNat_add, ← BitVec.ofNat_add]
      have hsum : 8 * (fw + 0) + (8 + 8 * i) = 8 * (fw + i + 1) := by omega
      rw [hsum]
      have hle : 8 * (fw + i + 1) ≤ (st.regs R_FP).toNat := by
        simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hroomCallee; omega
      rw [BitVec.toNat_sub_of_le (by simp only [BitVec.le_def, BitVec.toNat_ofNat]; omega),
        BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by have := (st.regs R_FP).isLt; omega)]
    rw [BitVec.toNat_add, hspSub, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
      Nat.mod_eq_of_lt (by have := (st.regs R_FP).isLt; omega)]
    omega
  obtain ⟨hcalleeLoc, hcalleeAbove⟩ :=
    initParamEnv_localEnvRel calleeFw (stPro.regs R_FP) stPro.mem params argVals hflatParams
      (by dsimp only [argW] at haw254; rwa [← hm0Params]) hndParams hlenParams hshParams hwordsArgsPro calleeLocals hlocLookup
  have hrelPro : StateRel L decls K (initParamEnv params) calleeFw argW 0
      (callEntryStateHOLFinite panSt calleeLocals) stPro :=
    ⟨hokPro, hcodePro,
      by rw [hregsPro R_BASE (by decide) (by decide)]; simp [stCall, updPc, updReg, show R_BASE ≠ R_RA by decide, hbase1],
      by rw [hregsPro R_GP (by decide) (by decide)]; simp [stCall, updPc, updReg, show R_GP ≠ R_RA by decide, hgp1],
      hfpProA, hfpProB,
      by rw [hspPro, ← hfpPro, Nat.add_zero],
      hordPro, hglobsPro, by dsimp only [argW]; rw [hm0Params]; exact hcalleeLoc, hrel.declsOk⟩
  have hwsProFp' : wordStoredAt stPro.mem (stPro.regs R_FP) (st.regs R_FP) := by
    rw [hfpPro]; have h : stCall.regs R_FP = st.regs R_FP := by simp [stCall, updPc, updReg, show R_FP ≠ R_RA by decide, hfp1]
    rwa [← h]
  have hwsProRa' : wordStoredAt stPro.mem (stPro.regs R_FP + 8) (BitVec.ofNat 64 retPc) := by
    rw [hfpPro]; have h : stCall.regs R_RA = BitVec.ofNat 64 retPc := by simp [stCall, updPc, updReg]
    rwa [← h]
  -- 7. Run callee body via `hcalleePost`!
  have hB := hcalleePost fi fmeta hfiMem hfiName (hfiParams.trans hm0Params.symm) hfiBody hfiRet hlookFn rfl
    stPro retPc hretPcCases
    (by dsimp only [argW] at hrelPro; rw [hfiParams]; rwa [hm0Params] at hrelPro)
    (by rw [hfiParams]; exact hcalleeAbove)
    hpcPro
    (by rw [hfpProEq, hfiParams]; dsimp only [argW]; rw [hm0Params])
    (by rw [hfpPro_toNat]; omega)
    (by rw [hfiParams]; exact hcBody)
    (by rw [hfiParams]; exact pcExecRange_sub hmrg (by omega) (by omega))
    hbodyPc4 (by rw [hfiParams]; dsimp only [bBytes] at hbBytes4; omega)
    (by rw [hfiParams]; simp only [initialPc, codeSizeLimit] at hmhi; omega)
    (Nat.le_refl _) (by rw [hfiParams]; rw [hfiParams] at hbb1M; omega)
    hwsProFp' hwsProRa'
  -- 8. Helper to run epilogue + `retStep` + `emitAddSp` on `returned`/`exception`
  have hretPc4 : (BitVec.ofNat 64 retPc).toNat % 4 = 0 := by
    have hlt : retPc < 2 ^ 64 := by
      rcases hrangeCall with ⟨_, b⟩ | ⟨_, b⟩ <;> simp only [bootstrapAnchorPc, initialPc, codeSizeLimit, ffiOffset] at b
      all_goals rcases hretPcCases with rfl | rfl <;> omega
    rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt hlt]
    rcases hretPcCases with rfl | rfl <;> omega
  -- Helper: caller memory `[st.regs R_SP, ramEnd)` is preserved from `st` through `stPro` to any `stBody`
  have hcallerMemPres : ∀ (memB : BitVec 64 → BitVec 8),
      CallerStackPreserved (stPro.regs R_FP) argW stPro.mem memB →
      (∀ a : BitVec 64, (st.regs R_SP).toNat ≤ a.toNat ∧ a.toNat < ramEnd → memB a = st.mem a) := by
    intro memB hcallB a ⟨haLo, haHi⟩
    have hspToNat : (st.regs R_SP).toNat = (st.regs R_FP).toNat - 8 * fw := by
      rw [hrel.spEq, Nat.add_zero]
      have hle : 8 * fw ≤ (st.regs R_FP).toNat := by simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hfpB; omega
      rw [BitVec.toNat_sub_of_le (by simp only [BitVec.le_def, BitVec.toNat_ofNat]; omega),
        BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by have := (st.regs R_FP).isLt; omega)]
    have h1 : memB a = stPro.mem a := by
      apply hcallB a; rw [hfpPro_toNat]; omega
    have h2 : stPro.mem a = st1.mem a := by
      apply hpresGeSp1 a; rw [hsp1, hsp1_toNat]; omega
    have h3 : st1.mem a = st.mem a := hframe1 a (Or.inr haLo)
    exact h1.trans (h2.trans h3)
  have hrebuild : ∀ (stB : AsmState 64),
      AsmOkBase (mkSubmission decls K) stB →
      ProgramCodeLoaded decls stB.mem stB.memDomain →
      stB.pc = BitVec.ofNat 64 calleeEpiPc →
      stB.regs R_FP = stPro.regs R_FP →
      stB.regs R_BASE = BitVec.ofNat 64 sourceBase →
      stB.regs R_GP = BitVec.ofNat 64 heapEnd →
      OrdinaryMemRel calleeOutSt.memory stB.mem →
      GlobalsRel L calleeOutSt.globals stB.mem →
      DeclsLoaded L decls calleeOutSt →
      wordStoredAt stB.mem (stPro.regs R_FP) (st.regs R_FP) →
      wordStoredAt stB.mem (stPro.regs R_FP + 8) (BitVec.ofNat 64 retPc) →
      CallerStackPreserved (stPro.regs R_FP) argW stPro.mem stB.mem →
      ∃ stAfter : AsmState 64,
        AsmRun (mkSubmission decls K) stB calleeOutSt.ffi 7 stAfter calleeOutSt.ffi ∧
        StateRel L decls K env fw aw 0 { calleeOutSt with locals := panSt.locals } stAfter ∧
        stAfter.pc = BitVec.ofNat 64 (pcCall + 8 + progBytesLen (emitAddSp (8 * (argW : Int)))) ∧
        stAfter.regs R_FP = st.regs R_FP ∧
        stAfter.regs R_EXN = stB.regs R_EXN ∧
        (∀ i : Nat, i < 8 → stAfter.regs (R_RET0 + i) = stB.regs (R_RET0 + i)) ∧
        wordStoredAt stAfter.mem (st.regs R_FP) savedFp ∧
        wordStoredAt stAfter.mem (st.regs R_FP + 8) savedRa ∧
        CallerStackPreserved (st.regs R_FP) aw st.mem stAfter.mem ∧
        ShadowedMemPreserved env (st.regs R_FP) st.mem stAfter.mem := by
    intro stB hokB hcodeB hpcB hfpB_eq hbaseB hgpB hordB hglB hdlB hsfB hsrB hcallB
    obtain ⟨stEpi, hrunEpi, hokEpi, hpcEpi, hmemEpi, hfpEpi, _hraEpi, hspEpi, hregsEpi⟩ :=
      exec_epilogue decls K hadm stB calleeOutSt.ffi calleeEpiPc (st.regs R_FP) (BitVec.ofNat 64 retPc)
        hokB hpcB
        (by rw [show calleeEpiPc = fmeta.entryPc + (prologueBytes calleeFw + bBytes) by dsimp only [calleeEpiPc, bodyPc]; omega]
            exact hcEpi _ _ hcodeB)
        (pcExecRange_sub hmrg (by dsimp only [calleeEpiPc, bodyPc]; omega) (by dsimp only [calleeEpiPc, bodyPc]; omega))
        (by rw [hfpB_eq]; exact hfpProA) (by rw [hfpB_eq]; exact ⟨by omega, by omega⟩)
        (by rw [hfpB_eq]; exact hsfB) (by rw [hfpB_eq]; exact hsrB) hretPc4
    have hcodeEpi : ProgramCodeLoaded decls stEpi.mem stEpi.memDomain := by
      rw [hmemEpi, hokEpi.memDomain_eq, ← hokB.memDomain_eq]; exact hcodeB
    have hrunRet := hretStep stEpi calleeOutSt.ffi hokEpi hpcEpi (hcCall _ _ hcodeEpi)
    let stRet := updPc (BitVec.ofNat 64 (pcCall + 8)) stEpi
    have hokRet : AsmOkBase (mkSubmission decls K) stRet :=
      ⟨hokEpi.memDomain_eq, hokEpi.lr_eq, hokEpi.be_eq, hokEpi.align_eq, hokEpi.not_failed⟩
    have hrunAddSp := exec_emitAddSp_pos decls K stRet calleeOutSt.ffi (pcCall + 8) argW hokRet rfl
      (hcPopArgs _ _ hcodeEpi) (pcExecRange_sub hrangePrefix (by omega) (by omega)) haw254
    let stAfter := updPc (BitVec.ofNat 64 (pcCall + 8 + progBytesLen (emitAddSp (8 * (argW : Int)))))
      (updReg R_SP (stRet.regs R_SP + BitVec.ofNat 64 (8 * argW)) stRet)
    have hspAfter : stAfter.regs R_SP = st.regs R_FP - BitVec.ofNat 64 (8 * (fw + 0)) := by
      have h1 : stRet.regs R_SP = st.regs R_SP - BitVec.ofNat 64 (8 * argW) := by
        simp only [stRet, updPc, hspEpi, hfpB_eq, hfpProEq]
        apply BitVec.eq_of_toNat_eq; simp
      simp only [stAfter, updPc, updReg, ↓reduceIte, h1]
      have h2 : st.regs R_SP - BitVec.ofNat 64 (8 * argW) + BitVec.ofNat 64 (8 * argW) = st.regs R_SP := by
        apply BitVec.eq_of_toNat_eq; simp
      rw [h2, hrel.spEq]
    have hfpAfter : stAfter.regs R_FP = st.regs R_FP := by
      simp [stAfter, stRet, updPc, updReg, show R_FP ≠ R_SP by decide, hfpEpi]
    have hpresAll := hcallerMemPres stB.mem hcallB
    have hspToNat : (st.regs R_SP).toNat = (st.regs R_FP).toNat - 8 * fw := by
      rw [hrel.spEq, Nat.add_zero]
      have hle : 8 * fw ≤ (st.regs R_FP).toNat := by simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hfpB; omega
      rw [BitVec.toNat_sub_of_le (by simp only [BitVec.le_def, BitVec.toNat_ofNat]; omega),
        BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by have := (st.regs R_FP).isLt; omega)]
    have hlocAfter : LocalEnvRel env (st.regs R_FP) fw aw panSt.locals stB.mem := by
      refine ⟨hrel.locals.1, hrel.locals.2.1, fun y s hluY => ?_⟩
      obtain ⟨vy, hvy, hshvy, hwsy⟩ := hrel.locals.2.2 y s hluY
      have hsMem : s ∈ env := List.mem_of_find?_eq_some hluY
      have hlenVy : (flattenWords vy).length = shapeWords s.shape := by
        rw [flattenWords_length_eq_shapeWords vy (by rw [hshvy]; exact (hrel.locals.1 s hsMem).1), hshvy]
      refine ⟨vy, hvy, hshvy, wordsStoredDown_congr hwsy fun j hj b hb => ?_⟩
      rw [← fp_add_ofInt_sub]
      have hbd := slot_byte_bounds (i := j) (b := b) hfpB (hrel.locals.1 s hsMem) (by omega) hb
      rw [show s.fpOffset + (-8) * (j : Int) = s.fpOffset - 8 * (j : Int) by omega] at hbd
      apply hpresAll; rcases hbd.2 with ⟨h1, h2⟩ | ⟨h1, h2⟩ <;> omega
    have hrelAfter : StateRel L decls K env fw aw 0 { calleeOutSt with locals := panSt.locals } stAfter :=
      ⟨⟨hokEpi.memDomain_eq, hokEpi.lr_eq, hokEpi.be_eq, hokEpi.align_eq, hokEpi.not_failed⟩,
        hcodeEpi,
        by simp [stAfter, stRet, updPc, updReg, show R_BASE ≠ R_SP by decide,
            hregsEpi R_BASE (by decide) (by decide) (by decide), hbaseB],
        by simp [stAfter, stRet, updPc, updReg, show R_GP ≠ R_SP by decide,
            hregsEpi R_GP (by decide) (by decide) (by decide), hgpB],
        by rw [hfpAfter]; exact hrel.fpAligned, by rw [hfpAfter]; exact hrel.fpBounds,
        by rw [hfpAfter]; exact hspAfter,
        by simpa only [stAfter, stRet, updPc, updReg, hmemEpi] using hordB,
        by simpa only [stAfter, stRet, updPc, updReg, hmemEpi] using hglB,
        by rw [hfpAfter]; simpa only [stAfter, stRet, updPc, updReg, hmemEpi] using hlocAfter,
        hdlB⟩
    refine ⟨stAfter, ?_, hrelAfter, rfl, hfpAfter, ?_, ?_, ?_, ?_, ?_, ?_⟩
    · simpa only [show 5 + 1 + 1 = 7 from rfl] using AsmRun.trans (AsmRun.trans hrunEpi hrunRet) hrunAddSp
    · simp [stAfter, stRet, updPc, updReg, show R_EXN ≠ R_SP by decide,
        hregsEpi R_EXN (by decide) (by decide) (by decide)]
    · intro i hi
      have h1 : R_RET0 + i ≠ R_SP := by unfold R_RET0 R_SP; omega
      have h2 : R_RET0 + i ≠ R_FP := by unfold R_RET0 R_FP; omega
      have h3 : R_RET0 + i ≠ R_RA := by unfold R_RET0 R_RA; omega
      simp [stAfter, stRet, updPc, updReg, h1, hregsEpi (R_RET0 + i) h1 h2 h3]
    · apply wordStoredAt_congr hwsFp; intro b hb
      change stEpi.mem _ = _; rw [hmemEpi]; apply hpresAll
      rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
        Nat.mod_eq_of_lt (by simp only [ramEnd, ramStart, ramSize] at hfpB; omega : (st.regs R_FP).toNat + b < 2 ^ 64)]
      omega
    · apply wordStoredAt_congr hwsRa; intro b hb
      change stEpi.mem _ = _; rw [hmemEpi]; apply hpresAll
      have hfp8 : (st.regs R_FP + 8).toNat = (st.regs R_FP).toNat + 8 := by
        rw [BitVec.toNat_add, show (8 : BitVec 64).toNat = 8 from rfl,
          Nat.mod_eq_of_lt (by simp only [ramEnd, ramStart, ramSize] at hfpB; omega)]
      rw [BitVec.toNat_add, hfp8, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
        Nat.mod_eq_of_lt (by simp only [ramEnd, ramStart, ramSize] at hfpB; omega : (st.regs R_FP).toNat + 8 + b < 2 ^ 64)]
      omega
    · intro a ha; change stEpi.mem a = _; rw [hmemEpi]; exact hpresAll a ⟨by omega, ha.2⟩
    · intro s hs _ j hj b hb; change stEpi.mem _ = _; rw [hmemEpi]
      have hbd := slot_byte_bounds (i := j) (b := b) hfpB (hrel.locals.1 s hs) hj hb
      rw [show s.fpOffset + (-8) * (j : Int) = s.fpOffset - 8 * (j : Int) by omega] at hbd
      apply hpresAll; rcases hbd.2 with ⟨h1, h2⟩ | ⟨h1, h2⟩ <;> omega
  -- 9. Dispatch on `calleeRes`
  have hrunEntry : AsmRun (mkSubmission decls K) st panSt.ffi
      (progStepsLen (compileExpList L env args) + 2 + 5) stPro panSt.ffi :=
    AsmRun.trans (AsmRun.trans hrunArgs hrunCall) hrunPro
  cases calleeRes with
  | none => exact False.elim (hresGood (Or.inl rfl))
  | some r =>
    cases r with
    | «break» => exact False.elim (hresGood (Or.inr (Or.inl rfl)))
    | «continue» => exact False.elim (hresGood (Or.inr (Or.inr (Or.inl rfl))))
    | error => exact False.elim (hresGood (Or.inr (Or.inr (Or.inr (Or.inl rfl)))))
    | timeOut => exact False.elim (hresGood (Or.inr (Or.inr (Or.inr (Or.inr rfl)))))
    | finalFfi ev =>
      exact (AsmRun.transHalt hrunEntry hB).weaken (by omega)
    | returned rv =>
      obtain ⟨hfl, hlen, stB, hrunB, hokB, hcodeB, hpcB, hfpB_eq, hbaseB, hgpB, hexnB, hretB,
        hordB, hglB, hdlB, hsfB, hsrB, hcallB⟩ := hB
      obtain ⟨stAfter, hrunAfter, hrelAfter, hpcAfter, hfpAfter, hexnAfter, hretAfter,
        hsfAfter, hsrAfter, hcallAfter, hshadAfter⟩ :=
        hrebuild stB hokB hcodeB (by rw [hfiParams] at hpcB; exact hpcB) hfpB_eq hbaseB hgpB
          hordB hglB hdlB hsfB hsrB (by rw [hfiParams, ← hm0Params] at hcallB; exact hcallB)
      refine ⟨hfl, hlen, stAfter, ?_, hrelAfter, hpcAfter, hfpAfter,
        hexnAfter.trans hexnB, fun i hi => (hretAfter i (by omega)).trans (hretB i hi),
        hsfAfter, hsrAfter, hcallAfter, hshadAfter⟩
      exact (AsmRun.trans (AsmRun.trans hrunEntry hrunB) hrunAfter).weaken (by omega)
    | exception eid ev =>
      obtain ⟨id, ew, hid, hpos, hle, hev, stB, hrunB, hokB, hcodeB, hpcB, hfpB_eq, hbaseB, hgpB,
        hexnB, hret0B, hordB, hglB, hdlB, hsfB, hsrB, hcallB⟩ := hB
      obtain ⟨stAfter, hrunAfter, hrelAfter, hpcAfter, hfpAfter, hexnAfter, hretAfter,
        hsfAfter, hsrAfter, hcallAfter, hshadAfter⟩ :=
        hrebuild stB hokB hcodeB (by rw [hfiParams] at hpcB; exact hpcB) hfpB_eq hbaseB hgpB
          hordB hglB hdlB hsfB hsrB (by rw [hfiParams, ← hm0Params] at hcallB; exact hcallB)
      refine ⟨id, ew, hid, hpos, hle, hev, stAfter, ?_, hrelAfter, hpcAfter, hfpAfter,
        hexnAfter.trans hexnB, (hretAfter 0 (by omega)).trans hret0B,
        hsfAfter, hsrAfter, hcallAfter, hshadAfter⟩
      exact (AsmRun.trans (AsmRun.trans hrunEntry hrunB) hrunAfter).weaken (by omega)

/-! ## 3. Helper: storing return registers into `retTarget` -/

/-- Execute `cStoreRet` (`none` / `some (.local, x)` / `some (.global, g)`), taking
`0` / `retW` / `1` steps, updating `locals` or `globals` with `rv`. -/
theorem exec_storeRetTarget {σ : Type} (L : ProgLayout) (decls : List (DeclHOL 64)) (K : NatE)
    (hadm : (mkSubmission decls K).Admitted)
    (env : LocalEnv) (fw aw pc : Nat) (savedFp savedRa : BitVec 64)
    (panSt : PanSemStateFiniteExact 64 σ) (st : AsmState 64)
    (retSh : ShapeHOL) (rv : ValueHOL 64)
    (retTarget : Option (VarKind × MlS))
    (hrel : StateRel L decls K env fw aw 0 panSt st)
    (hpc : st.pc = BitVec.ofNat 64 pc)
    (hshRv : shapeOfHOLExact rv = retSh)
    (hflatRv : isFlatShape retSh = true)
    (hretW8 : shapeWords retSh ≤ 8)
    (hretRegs : ∀ (i : Nat) (hi : i < (flattenWords rv).length),
      st.regs (R_RET0 + i) = (flattenWords rv)[i])
    (hwsFp : wordStoredAt st.mem (st.regs R_FP) savedFp)
    (hwsRa : wordStoredAt st.mem (st.regs R_FP + 8) savedRa)
    (htWf : (match (generalizing := false) retTarget with
      | none => True
      | some (.local, x) => ∃ slot, env.lookup x = some slot ∧ slot.shape = retSh
      | some (.global, g) => ∃ idx, L.globalIdx g = some idx ∧ retSh = .one : Prop))
    (hcStore : CodeAt st.mem st.memDomain pc
      (match (generalizing := false) retTarget with
       | none => []
       | some (.local, x) =>
           match env.lookup x with
           | some slot => emitStoreRetRegs R_FP slot.fpOffset (-8) (shapeWords retSh)
           | none => []
       | some (.global, g) =>
           match L.globalIdx g with
           | some idx => [.inst (.mem .store R_RET0 (.addr R_GP (BitVec.ofNat 64 (8 * idx))))]
           | none => []))
    (hrange : PcExecRange pc
      (match (generalizing := false) retTarget with
       | none => 0
       | some (.local, x) =>
           match env.lookup x with
           | some slot => progBytesLen (emitStoreRetRegs R_FP slot.fpOffset (-8) (shapeWords retSh))
           | none => 0
       | some (.global, g) =>
           match L.globalIdx g with
           | some idx => instBytes (.inst (.mem .store R_RET0 (.addr R_GP (BitVec.ofNat 64 (8 * idx)))))
           | none => 0)) :
    let steps := match (generalizing := false) retTarget with
      | none => 0
      | some (.local, _) => shapeWords retSh
      | some (.global, _) => 1
    let bytes := match (generalizing := false) retTarget with
      | none => 0
      | some (.local, x) =>
          match env.lookup x with
          | some slot => progBytesLen (emitStoreRetRegs R_FP slot.fpOffset (-8) (shapeWords retSh))
          | none => 0
      | some (.global, g) =>
          match L.globalIdx g with
          | some idx => instBytes (.inst (.mem .store R_RET0 (.addr R_GP (BitVec.ofNat 64 (8 * idx)))))
          | none => 0
    let panSt' : PanSemStateFiniteExact 64 σ := match (generalizing := false) retTarget with
      | none => panSt
      | some (kind, name) => setKvarHOLFinite kind name rv panSt
    ∃ st' : AsmState 64,
      AsmRun (mkSubmission decls K) st panSt.ffi steps st' panSt'.ffi ∧
      StateRel L decls K env fw aw 0 panSt' st' ∧
      st'.pc = BitVec.ofNat 64 (pc + bytes) ∧
      st'.regs R_FP = st.regs R_FP ∧
      wordStoredAt st'.mem (st.regs R_FP) savedFp ∧
      wordStoredAt st'.mem (st.regs R_FP + 8) savedRa ∧
      CallerStackPreserved (st.regs R_FP) aw st.mem st'.mem ∧
      ShadowedMemPreserved env (st.regs R_FP) st.mem st'.mem := by
  have hlenRv : (flattenWords rv).length = shapeWords retSh := by
    rw [flattenWords_length_eq_shapeWords rv (by rw [hshRv]; exact hflatRv), hshRv]
  have hfpB : stackStart + 8 * fw ≤ (st.regs R_FP).toNat ∧ (st.regs R_FP).toNat + 16 + 8 * aw ≤ ramEnd :=
    ⟨by have := hrel.fpBounds.1; omega, hrel.fpBounds.2⟩
  cases retTarget with
  | none =>
    exact ⟨st, AsmRun.refl _ _ _, hrel, by simp [hpc], rfl, hwsFp, hwsRa,
      callerStackPreserved_refl _ _ _, shadowedMemPreserved_refl _ _ _⟩
  | some kn =>
    rcases kn with ⟨kind, name⟩
    cases kind with
    | «local» =>
      obtain ⟨slot, hlu, hslotSh⟩ := htWf
      simp only [hlu, emitStoreRetRegs_bytes] at hcStore hrange ⊢
      have hslotMem : slot ∈ env := List.mem_of_find?_eq_some hlu
      have hslotIn : SlotInRange (st.regs R_FP) fw aw slot := hrel.locals.1 slot hslotMem
      obtain ⟨mem', hrunSt, hwritten, hother⟩ :=
        exec_storeRetRegs decls K st panSt.ffi pc R_FP slot.fpOffset (-8) (shapeWords retSh)
          hrel.okBase hpc hcStore hrange hretW8 (by decide) (by decide)
          (by
            intro i hi
            rw [show slot.fpOffset + (-8) * (i : Int) = slot.fpOffset - 8 * (i : Int) by omega]
            obtain ⟨hoff, hal, _, _, hstk, hram, hdom⟩ :=
              slotWord_addr_props hadm hrel.fpAligned hfpB hslotIn i (by rw [hslotSh]; exact hi)
            have hd := regions_disjoint
            exact ⟨hoff, hal, by simp only [heapStart] at hd; omega, hram, fun b hb => hrel.okBase.memDomain_eq ▸ hdom b hb⟩)
          (by
            intro i j hi hj hij bi bj hbi hbj
            rw [show slot.fpOffset + (-8) * (i : Int) = slot.fpOffset - 8 * (i : Int) by omega,
              show slot.fpOffset + (-8) * (j : Int) = slot.fpOffset - 8 * (j : Int) by omega]
            exact slot_byte_ne_of_off_ne hfpB hslotIn hslotIn (by rw [hslotSh]; exact hi) (by rw [hslotSh]; exact hj) (by omega) hbi hbj)
      obtain ⟨hcode', hord', hglobs', hloc', hwsFp', hwsRa', hcall', hshad'⟩ :=
        mem_write_active_slot_preserves hadm hfpB hrel.codeLoaded hrel.ordMem hrel.globs
          hrel.locals hwsFp hwsRa hlu (hshRv.trans hslotSh.symm)
          (fun i hi => by
            have hw := hwritten i (by omega)
            rwa [hretRegs i hi] at hw)
          (fun a ha => hother a (fun i hi => ha i (by rw [hslotSh]; exact hi)))
      let st' := updPc (BitVec.ofNat 64 (pc + 4 * shapeWords retSh)) { st with mem := mem' }
      have hrel' : StateRel L decls K env fw aw 0 (setKvarHOLFinite .local name rv panSt) st' :=
        ⟨⟨hrel.okBase.memDomain_eq, hrel.okBase.lr_eq, hrel.okBase.be_eq,
          hrel.okBase.align_eq, hrel.okBase.not_failed⟩,
          hcode', hrel.regBase, hrel.regGp, hrel.fpAligned, hrel.fpBounds, hrel.spEq,
          hord', hglobs', hloc', hrel.declsOk⟩
      exact ⟨st', hrunSt, hrel', rfl, rfl, hwsFp', hwsRa', hcall', hshad'⟩
    | global =>
      obtain ⟨idx, hidx, hretOne⟩ := htWf
      subst hretOne
      simp only [hidx] at hcStore hrange ⊢
      cases rv with
      | rStruct _ | nStruct _ _ => simp [shapeOfHOLExact] at hshRv
      | val wl =>
        cases wl with
        | word w =>
          have hget : L.globals[idx]? = some name := listIdxOf_getElem? hidx
          have hidxLt : idx < globalsWords := by
            have := (List.getElem?_eq_some_iff.mp hget).1; have := hrel.globs.1; omega
          have hbSt : instBytes (.inst (.mem .store R_RET0 (.addr R_GP (BitVec.ofNat 64 (8 * idx))))) = 4 := by
            simp [instBytes, riscvEnc, riscvAst, riscvMemop, riscvEncode]
          rw [hbSt] at hrange ⊢
          have haddrG : st.regs R_GP + BitVec.ofNat 64 (8 * idx) = BitVec.ofNat 64 (heapEnd + 8 * idx) := by
            rw [hrel.regGp, ← BitVec.ofNat_add]
          have hgLt : heapEnd + 8 * idx + 8 ≤ stackStart := by
            simp only [heapEnd, stackStart, ramEnd, ramStart, ramSize, stackSize, globalsWords] at hidxLt ⊢; omega
          have hdomG : ∀ b : Nat, b < 8 → st.memDomain (st.regs R_GP + BitVec.ofNat 64 (8 * idx) + BitVec.ofNat 64 b) := by
            intro b hb; rw [hrel.okBase.memDomain_eq, haddrG]
            apply ramByte_in_programDomain _ hadm
            · have hd := regions_disjoint
              rw [BitVec.toNat_add, BitVec.toNat_ofNat, BitVec.toNat_ofNat,
                Nat.mod_eq_of_lt (by simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hgLt; omega : heapEnd + 8 * idx < 2 ^ 64),
                Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
                Nat.mod_eq_of_lt (by simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hgLt; omega : heapEnd + 8 * idx + b < 2 ^ 64)]
              simp only [heapStart] at hd; omega
            · have hd := regions_disjoint
              rw [BitVec.toNat_add, BitVec.toNat_ofNat, BitVec.toNat_ofNat,
                Nat.mod_eq_of_lt (by simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hgLt; omega : heapEnd + 8 * idx < 2 ^ 64),
                Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
                Nat.mod_eq_of_lt (by simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hgLt; omega : heapEnd + 8 * idx + b < 2 ^ 64)]
              simp only [heapStart] at hd; omega
          have halignG : (st.regs R_GP + BitVec.ofNat 64 (8 * idx)).toNat % 8 = 0 := by
            rw [haddrG, BitVec.toNat_ofNat,
              Nat.mod_eq_of_lt (by simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hgLt; omega : heapEnd + 8 * idx < 2 ^ 64)]
            have : heapEnd % 8 = 0 := by decide
            omega
          have hrunSt := exec_store64 decls K st panSt.ffi pc R_RET0 R_GP (BitVec.ofNat 64 (8 * idx))
            hrel.okBase hpc hcStore hrange (by decide) (by decide)
            (globalOffset_ok idx hidxLt) halignG hdomG
          have hret0W : st.regs R_RET0 = w := by
            have := hretRegs 0 (by simp [flattenWords]); simpa [flattenWords] using this
          let gAddr := BitVec.ofNat 64 (heapEnd + 8 * idx)
          let st' := updPc (BitVec.ofNat 64 (pc + 4)) { st with mem := memWriteWord64 st.mem gAddr w }
          have hrunSt' : AsmRun (mkSubmission decls K) st panSt.ffi 1 st' panSt.ffi := by
            rw [haddrG, hret0W] at hrunSt; exact hrunSt
          have hgToNat : gAddr.toNat = heapEnd + 8 * idx := by
            simp only [gAddr, BitVec.toNat_ofNat]
            exact Nat.mod_eq_of_lt (by simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hgLt; omega)
          have hgHi : gAddr.toNat + 8 < 2 ^ 64 := by
            rw [hgToNat]; simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hgLt; omega
          have hpresLt : ∀ a : BitVec 64, a.toNat < heapEnd → st'.mem a = st.mem a :=
            fun a ha => memWriteWord64_preserves_lt (lo := heapEnd) (by omega) hgHi ha
          have hpresGe : ∀ a : BitVec 64, stackStart ≤ a.toNat → st'.mem a = st.mem a :=
            fun a ha => memWriteWord64_preserves_ge (hi := stackStart) (by omega) ha
          have hcode' : ProgramCodeLoaded decls st'.mem st'.memDomain := by
            apply programCodeLoaded_preserved_by_ram_write hadm hrel.codeLoaded
            intro a ha; apply hpresLt; have hd := regions_disjoint; simp only [heapStart] at hd; omega
          have hord' : OrdinaryMemRel panSt.memory st'.mem := by
            intro a ha
            have h1 := hrel.ordMem a ha
            cases hm : panSt.memory a with
            | word wa =>
              rw [hm] at h1; apply wordStoredAt_congr h1; intro b hb; apply hpresLt
              have hdom := (ordinaryDomain_iff a).mp ha; unfold inOrdinaryBytes at hdom
              have hhe8 : heapEnd % 8 = 0 := by decide
              have hd := regions_disjoint
              rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
                Nat.mod_eq_of_lt (by simp only [heapStart] at hd; omega : a.toNat + b < 2 ^ 64)]
              omega
          have hglobs' : GlobalsRel L (setGlobalHOLFinite name (.val (.word w)) panSt).globals st'.mem := by
            refine ⟨hrel.globs.1, hrel.globs.2.1, fun i gi hgetI => ?_⟩
            have hupd : (setGlobalHOLFinite name (.val (.word w)) panSt).globals.lookup gi =
                if gi = name then some (.val (.word w)) else panSt.globals.lookup gi := by
              change (panSt.globals.update (name, .val (.word w))).lookup gi = _
              rw [HolFiniteMapExact.lookup_update_pointwise]
            rw [hupd]
            by_cases hgi : gi = name
            · subst hgi
              have hiEq : i = idx := by
                have h1 := List.getElem?_eq_some_iff.mp hgetI
                have h2 := List.getElem?_eq_some_iff.mp hget
                exact (List.nodup_iff_injective_getElem.mp hrel.globs.2.1)
                  (a₁ := ⟨i, h1.1⟩) (a₂ := ⟨idx, h2.1⟩) (h1.2.trans h2.2.symm) |> congrArg Fin.val
              subst hiEq
              exact ⟨w, by simp, wordStoredAt_memWriteWord64 st.mem gAddr w⟩
            · rw [if_neg hgi]
              obtain ⟨wi, hwi, hwsi⟩ := hrel.globs.2.2 i gi hgetI
              have hneI : i ≠ idx := by intro heq; subst heq; rw [hget] at hgetI; simp at hgetI; exact hgi hgetI.symm
              have hiLt : i < globalsWords := by have := (List.getElem?_eq_some_iff.mp hgetI).1; have := hrel.globs.1; omega
              have hiB : heapEnd + 8 * i + 8 ≤ stackStart := by
                simp only [heapEnd, stackStart, ramEnd, ramStart, ramSize, stackSize, globalsWords] at hiLt ⊢; omega
              refine ⟨wi, hwi, wordStoredAt_congr hwsi fun b hb => ?_⟩
              apply memWriteWord64_other; intro bj hbj heq
              have hnat := congrArg BitVec.toNat heq
              rw [BitVec.toNat_add, BitVec.toNat_add, BitVec.toNat_ofNat, BitVec.toNat_ofNat,
                BitVec.toNat_ofNat, BitVec.toNat_ofNat,
                Nat.mod_eq_of_lt (by simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hiB; omega : heapEnd + 8 * i < 2 ^ 64),
                Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
                Nat.mod_eq_of_lt (by simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hgLt; omega : heapEnd + 8 * idx < 2 ^ 64),
                Nat.mod_eq_of_lt (by simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hiB; omega : heapEnd + 8 * i + b < 2 ^ 64),
                Nat.mod_eq_of_lt (by omega : bj < 2 ^ 64),
                Nat.mod_eq_of_lt (by simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hgLt; omega : heapEnd + 8 * idx + bj < 2 ^ 64)] at hnat
              omega
          have hloc' : LocalEnvRel env (st.regs R_FP) fw aw panSt.locals st'.mem := by
            refine ⟨hrel.locals.1, hrel.locals.2.1, fun y s hluY => ?_⟩
            obtain ⟨vy, hvy, hshvy, hwsy⟩ := hrel.locals.2.2 y s hluY
            have hsMem : s ∈ env := List.mem_of_find?_eq_some hluY
            have hlenVy : (flattenWords vy).length = shapeWords s.shape := by
              rw [flattenWords_length_eq_shapeWords vy (by rw [hshvy]; exact (hrel.locals.1 s hsMem).1), hshvy]
            refine ⟨vy, hvy, hshvy, wordsStoredDown_congr hwsy fun j hj b hb => ?_⟩
            rw [← fp_add_ofInt_sub]; apply hpresGe
            have := (slot_byte_bounds (i := j) (b := b) hfpB (hrel.locals.1 s hsMem) (by omega) hb).1
            rwa [show s.fpOffset + (-8) * (j : Int) = s.fpOffset - 8 * (j : Int) by omega] at this
          have hwsFp' : wordStoredAt st'.mem (st.regs R_FP) savedFp := by
            apply wordStoredAt_congr hwsFp; intro b hb; apply hpresGe
            rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
              Nat.mod_eq_of_lt (by simp only [ramEnd, ramStart, ramSize] at hfpB; omega : (st.regs R_FP).toNat + b < 2 ^ 64)]
            omega
          have hwsRa' : wordStoredAt st'.mem (st.regs R_FP + 8) savedRa := by
            apply wordStoredAt_congr hwsRa; intro b hb; apply hpresGe
            have hfp8 : (st.regs R_FP + 8).toNat = (st.regs R_FP).toNat + 8 := by
              rw [BitVec.toNat_add, show (8 : BitVec 64).toNat = 8 from rfl,
                Nat.mod_eq_of_lt (by simp only [ramEnd, ramStart, ramSize] at hfpB; omega)]
            rw [BitVec.toNat_add, hfp8, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
              Nat.mod_eq_of_lt (by simp only [ramEnd, ramStart, ramSize] at hfpB; omega : (st.regs R_FP).toNat + 8 + b < 2 ^ 64)]
            omega
          have hrel' : StateRel L decls K env fw aw 0 (setKvarHOLFinite .global name (.val (.word w)) panSt) st' :=
            ⟨⟨hrel.okBase.memDomain_eq, hrel.okBase.lr_eq, hrel.okBase.be_eq,
              hrel.okBase.align_eq, hrel.okBase.not_failed⟩,
              hcode', hrel.regBase, hrel.regGp, hrel.fpAligned, hrel.fpBounds, hrel.spEq,
              hord', hglobs', hloc', hrel.declsOk⟩
          refine ⟨st', hrunSt', hrel', rfl, rfl, hwsFp', hwsRa', fun a ha => hpresGe a (by omega), ?_⟩
          intro s hs _ j hj b hb; apply hpresGe
          have := (slot_byte_bounds (i := j) (b := b) hfpB (hrel.locals.1 s hs) hj hb).1
          rwa [show s.fpOffset + (-8) * (j : Int) = s.fpOffset - 8 * (j : Int) by omega] at this

/-! ## 4. `.call info fname args` post-call dispatch (`exec_call_post_none`, `exec_call_post_nohandler`, `exec_call_post_handler`) -/

private theorem exn_id_ne_zero (id : Nat) (hpos : 0 < id) (hle : id ≤ 2047) :
    BitVec.ofNat 64 id ≠ 0 := by
  intro h; have hnat := congrArg BitVec.toNat h
  simp only [BitVec.toNat_ofNat, show (0 : BitVec 64).toNat = 0 from rfl,
    Nat.mod_eq_of_lt (by omega : id < 2 ^ 64)] at hnat
  omega

private theorem exn_id_validImm (id : Nat) (hle : id ≤ 2047) :
    riscvValidImm (.inr .notEqual) (BitVec.ofNat 64 id) = true := by
  simp only [riscvValidImm, Bool.and_eq_true, decide_eq_true_eq]
  have hlo : riscvMin12.toInt = -2048 := by decide
  have hhi : riscvMax12.toInt = 2047 := by decide
  have hto : (BitVec.ofNat 64 id).toInt = (id : Int) := by
    rw [BitVec.toInt_eq_toNat_cond, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : id < 2 ^ 64),
      if_pos (by omega)]
  omega

theorem exec_call_post_none {σ : Type} (L : ProgLayout) (decls : List (DeclHOL 64)) (K : NatE)
    (env : LocalEnv) (nextSlot fw aw curPc epiPc : Nat) (breakPc : Option Nat)
    (savedFp savedRa : BitVec 64)
    (panSt calleeOutSt : PanSemStateFiniteExact 64 σ) (st : AsmState 64)
    (fname : MlS) (args : List (ExpHOL 64)) (fmeta : FnMeta)
    (calleeRes : Option (PanSemResultExact 64)) (callSteps : Nat)
    (hlookFn : L.lookupFn fname = some fmeta)
    (hcur4 : curPc % 4 = 0) (hepi4 : epiPc % 4 = 0) (hepi63 : epiPc < 2 ^ 63)
    (hcurLeEpi : curPc + stmtBytes L env nextSlot (.call none fname args) ≤ epiPc)
    (hfnSize : epiPc - curPc ≤ 1000000)
    (hrange : PcExecRange curPc (stmtBytes L env nextSlot (.call none fname args)))
    (hcJmp : CodeLoadedAt decls
      (curPc + progBytesLen (compileExpList L env args) + 8 +
       progBytesLen (emitAddSp (8 * (paramsWords fmeta.params : Int))))
      (emitJump (curPc + progBytesLen (compileExpList L env args) + 8 +
        progBytesLen (emitAddSp (8 * (paramsWords fmeta.params : Int)))) epiPc))
    (hca : CallAfterPost L decls K env fw aw
      (curPc + progBytesLen (compileExpList L env args) + 8 +
       progBytesLen (emitAddSp (8 * (paramsWords fmeta.params : Int))))
      savedFp savedRa panSt calleeOutSt st callSteps calleeRes) :
    StmtPost L decls K env nextSlot fw aw curPc epiPc breakPc (.call none fname args) savedFp savedRa
      panSt st (callSteps + 1) calleeRes (emptyLocalsHOLFinite calleeOutSt) := by
  set pcAfter := curPc + progBytesLen (compileExpList L env args) + 8 +
    progBytesLen (emitAddSp (8 * (paramsWords fmeta.params : Int)))
  simp only [stmtBytes, hlookFn] at hcurLeEpi hrange
  have hpcA4 : pcAfter % 4 = 0 := by
    have h1 := progBytesLen_eq_four_mul_steps (compileExpList L env args)
    have h2 := progBytesLen_eq_four_mul_steps (emitAddSp (8 * (paramsWords fmeta.params : Int)))
    dsimp only [pcAfter]; omega
  cases calleeRes with
  | none => exact False.elim hca
  | some r =>
    cases r with
    | finalFfi ev => exact hca.weaken (by omega)
    | returned rv =>
      obtain ⟨hfl, hlen, st1, hrun1, hrel1, hpc1, hfp1, hexn1, hret1, hsf1, hsr1, hcall1, _⟩ := hca
      have hrunJ := exec_emitJump_near decls K st1 calleeOutSt.ffi pcAfter epiPc hrel1.okBase hpc1
        (hcJmp _ _ hrel1.codeLoaded) (pcExecRange_sub hrange (by dsimp only [pcAfter]; omega) (by dsimp only [pcAfter]; omega))
        hpcA4 hepi4 (by dsimp only [pcAfter]; omega) hepi63 (Or.inl ⟨by dsimp only [pcAfter]; omega, by dsimp only [pcAfter]; omega⟩)
      exact ⟨hfl, hlen, updPc (BitVec.ofNat 64 epiPc) st1, AsmRun.trans hrun1 hrunJ,
        ⟨hrel1.okBase.memDomain_eq, hrel1.okBase.lr_eq, hrel1.okBase.be_eq,
         hrel1.okBase.align_eq, hrel1.okBase.not_failed⟩,
        hrel1.codeLoaded, rfl, hfp1, hrel1.regBase, hrel1.regGp, hexn1, hret1,
        hrel1.ordMem, hrel1.globs, hrel1.declsOk, hsf1, hsr1, hcall1⟩
    | exception eid ev =>
      obtain ⟨id, ew, hid, hpos, hle, hev, st1, hrun1, hrel1, hpc1, hfp1, hexn1, hret0, hsf1, hsr1, hcall1, _⟩ := hca
      have hrunJ := exec_emitJump_near decls K st1 calleeOutSt.ffi pcAfter epiPc hrel1.okBase hpc1
        (hcJmp _ _ hrel1.codeLoaded) (pcExecRange_sub hrange (by dsimp only [pcAfter]; omega) (by dsimp only [pcAfter]; omega))
        hpcA4 hepi4 (by dsimp only [pcAfter]; omega) hepi63 (Or.inl ⟨by dsimp only [pcAfter]; omega, by dsimp only [pcAfter]; omega⟩)
      exact ⟨id, ew, hid, hpos, hle, hev, updPc (BitVec.ofNat 64 epiPc) st1, AsmRun.trans hrun1 hrunJ,
        ⟨hrel1.okBase.memDomain_eq, hrel1.okBase.lr_eq, hrel1.okBase.be_eq,
         hrel1.okBase.align_eq, hrel1.okBase.not_failed⟩,
        hrel1.codeLoaded, rfl, hfp1, hrel1.regBase, hrel1.regGp, hexn1, hret0,
        hrel1.ordMem, hrel1.globs, hrel1.declsOk, hsf1, hsr1, hcall1⟩
    | «break» | «continue» | error | timeOut => exact False.elim hca

set_option maxHeartbeats 600000 in
theorem exec_call_post_nohandler {σ : Type} (L : ProgLayout) (decls : List (DeclHOL 64)) (K : NatE)
    (hadm : (mkSubmission decls K).Admitted)
    (env : LocalEnv) (nextSlot fw aw curPc epiPc : Nat) (breakPc : Option Nat)
    (savedFp savedRa : BitVec 64)
    (panSt calleeOutSt : PanSemStateFiniteExact 64 σ) (st : AsmState 64)
    (retTarget : Option (VarKind × MlS)) (fname : MlS) (args : List (ExpHOL 64)) (fmeta : FnMeta)
    (calleeRes : Option (PanSemResultExact 64)) (callSteps : Nat)
    (hlookFn : L.lookupFn fname = some fmeta)
    (hflatRet : isFlatShape fmeta.returnShape = true)
    (hretW8 : shapeWords fmeta.returnShape ≤ 8)
    (htWf : match retTarget with
      | none => True
      | some (.local, x) => ∃ slot, env.lookup x = some slot ∧ slot.shape = fmeta.returnShape
      | some (.global, g) => ∃ idx, L.globalIdx g = some idx ∧ fmeta.returnShape = .one)
    (hretShMatch : ∀ rv, calleeRes = some (.returned rv) → shapeOfHOLExact rv = fmeta.returnShape)
    (hcur4 : curPc % 4 = 0) (hepi4 : epiPc % 4 = 0) (hepi63 : epiPc < 2 ^ 63)
    (hcurLeEpi : curPc + stmtBytes L env nextSlot (.call (some (retTarget, none)) fname args) ≤ epiPc)
    (hfnSize : epiPc - curPc ≤ 1000000)
    (hrange : PcExecRange curPc (stmtBytes L env nextSlot (.call (some (retTarget, none)) fname args)))
    (hcTail :
      let pcAfter := curPc + progBytesLen (compileExpList L env args) + 8 +
        progBytesLen (emitAddSp (8 * (paramsWords fmeta.params : Int)))
      let pcJmpEpi := pcAfter + jumpCmpImmBytes 4
      let cStoreRet := match retTarget with
        | none => []
        | some (.local, x) =>
            match env.lookup x with
            | some slot => emitStoreRetRegs R_FP slot.fpOffset (-8) (shapeWords fmeta.returnShape)
            | none => []
        | some (.global, g) =>
            match L.globalIdx g with
            | some idx => [.inst (.mem .store R_RET0 (.addr R_GP (BitVec.ofNat 64 (8 * idx))))]
            | none => []
      CodeLoadedAt decls pcAfter (emitJumpCmpImm .equal R_EXN 0 4 ++ emitJump pcJmpEpi epiPc ++ cStoreRet))
    (hca : CallAfterPost L decls K env fw aw
      (curPc + progBytesLen (compileExpList L env args) + 8 +
       progBytesLen (emitAddSp (8 * (paramsWords fmeta.params : Int))))
      savedFp savedRa panSt calleeOutSt st callSteps calleeRes) :
    let storeSteps := match retTarget with
      | none => 0 | some (.local, _) => shapeWords fmeta.returnShape | some (.global, _) => 1
    match calleeRes with
    | some (.returned rv) =>
        let panSt' := match retTarget with
          | none => { calleeOutSt with locals := panSt.locals }
          | some (kind, name) => setKvarHOLFinite kind name rv { calleeOutSt with locals := panSt.locals }
        StmtPost L decls K env nextSlot fw aw curPc epiPc breakPc
          (.call (some (retTarget, none)) fname args) savedFp savedRa
          panSt st (callSteps + 4 + storeSteps) none panSt'
    | some (.exception eid ev) =>
        StmtPost L decls K env nextSlot fw aw curPc epiPc breakPc
          (.call (some (retTarget, none)) fname args) savedFp savedRa
          panSt st (callSteps + 4 + storeSteps) (some (.exception eid ev)) (emptyLocalsHOLFinite calleeOutSt)
    | some (.finalFfi ev) =>
        StmtPost L decls K env nextSlot fw aw curPc epiPc breakPc
          (.call (some (retTarget, none)) fname args) savedFp savedRa
          panSt st (callSteps + 4 + storeSteps) (some (.finalFfi ev)) (emptyLocalsHOLFinite calleeOutSt)
    | _ => True := by
  set pcAfter := curPc + progBytesLen (compileExpList L env args) + 8 +
    progBytesLen (emitAddSp (8 * (paramsWords fmeta.params : Int)))
  set pcJmpEpi := pcAfter + jumpCmpImmBytes 4
  have hjOkB : progBytesLen (emitJumpCmpImm .equal R_EXN 0 4) = jumpCmpImmBytes 4 :=
    emitJumpCmpImm_bytes .equal R_EXN 0 4 (by omega)
  have hpcA4 : pcAfter % 4 = 0 := by
    have h1 := progBytesLen_eq_four_mul_steps (compileExpList L env args)
    have h2 := progBytesLen_eq_four_mul_steps (emitAddSp (8 * (paramsWords fmeta.params : Int)))
    dsimp only [pcAfter]; omega
  have hjOk4 : jumpCmpImmBytes 4 % 4 = 0 := by decide
  rw [codeLoadedAt_append, codeLoadedAt_append] at hcTail
  obtain ⟨⟨hcJOk, hcJEpi⟩, hcStore⟩ := hcTail
  rw [hjOkB] at hcJEpi
  have hcurLeEpi0 := hcurLeEpi
  simp only [stmtBytes, hlookFn] at hcurLeEpi0 hrange
  have hjEpiB : progBytesLen (emitJump pcJmpEpi epiPc) = 4 :=
    emitJump_bytes_4 (by dsimp only [pcJmpEpi, pcAfter]; omega) hepi63
      (Or.inl ⟨by dsimp only [pcJmpEpi, pcAfter]; omega, by dsimp only [pcJmpEpi, pcAfter]; omega⟩)
  rw [progBytesLen_append, hjOkB, hjEpiB] at hcStore
  cases calleeRes with
  | none => trivial
  | some r =>
    cases r with
    | «break» | «continue» | error | timeOut => trivial
    | finalFfi ev => exact hca.weaken (by omega)
    | returned rv =>
      obtain ⟨hfl, hlen, st1, hrun1, hrel1, hpc1, hfp1, hexn1, hret1, hsf1, hsr1, hcall1, hshad1⟩ := hca
      have hrunJOk := exec_jumpCmpImm decls K st1 calleeOutSt.ffi pcAfter .equal R_EXN 0 4
        hrel1.okBase hpc1 (hcJOk _ _ hrel1.codeLoaded)
        (pcExecRange_sub hrange (by dsimp only [pcAfter]; omega) (by dsimp only [pcAfter]; omega))
        (by decide) (by decide) (by decide) (by omega)
      have hcmp : wordCmpHOL .equal (st1.regs R_EXN) 0 = true := by rw [hexn1]; decide
      dsimp only at hrunJOk
      rw [if_pos hcmp] at hrunJOk
      let st2 := updPc (BitVec.ofNat 64 (pcAfter + jumpCmpImmBytes 4 + 4)) st1
      have hrel2 : StateRel L decls K env fw aw 0 { calleeOutSt with locals := panSt.locals } st2 :=
        ⟨⟨hrel1.okBase.memDomain_eq, hrel1.okBase.lr_eq, hrel1.okBase.be_eq,
          hrel1.okBase.align_eq, hrel1.okBase.not_failed⟩,
          hrel1.codeLoaded, hrel1.regBase, hrel1.regGp, hrel1.fpAligned, hrel1.fpBounds,
          hrel1.spEq, hrel1.ordMem, hrel1.globs, hrel1.locals, hrel1.declsOk⟩
      have hrangeSt : PcExecRange (pcAfter + jumpCmpImmBytes 4 + 4)
          (match (generalizing := false) retTarget with
           | none => 0
           | some (.local, x) =>
               match env.lookup x with
               | some slot => progBytesLen (emitStoreRetRegs R_FP slot.fpOffset (-8) (shapeWords fmeta.returnShape))
               | none => 0
           | some (.global, g) =>
               match L.globalIdx g with
               | some idx => instBytes (.inst (.mem .store R_RET0 (.addr R_GP (BitVec.ofNat 64 (8 * idx)))))
               | none => 0) := by
        cases retTarget with
        | none => exact pcExecRange_sub hrange (by dsimp only [pcAfter]; omega) (by dsimp only [pcAfter]; omega)
        | some kn =>
          rcases kn with ⟨k, n⟩
          cases k with
          | «local» => cases hlu : env.lookup n <;> (simp only [hlu] at hrange ⊢; exact pcExecRange_sub hrange (by dsimp only [pcAfter]; omega) (by dsimp only [pcAfter]; omega))
          | global => cases hgi : L.globalIdx n <;> (simp only [hgi] at hrange ⊢; exact pcExecRange_sub hrange (by dsimp only [pcAfter]; omega) (by dsimp only [pcAfter]; omega))
      obtain ⟨st3, hrunSt, hrel3, hpc3, hfp3, hsf3, hsr3, hcall3, hshad3⟩ :=
        exec_storeRetTarget L decls K hadm env fw aw (pcAfter + jumpCmpImmBytes 4 + 4) savedFp savedRa
          { calleeOutSt with locals := panSt.locals } st2 fmeta.returnShape rv retTarget hrel2 rfl
          (hretShMatch rv rfl) hflatRet hretW8 hret1
          (by change wordStoredAt st1.mem (st1.regs R_FP) savedFp; rw [hfp1]; exact hsf1)
          (by change wordStoredAt st1.mem (st1.regs R_FP + 8) savedRa; rw [hfp1]; exact hsr1)
          htWf (by change CodeAt st1.mem st1.memDomain _ _; simpa only [Nat.add_assoc] using hcStore _ _ hrel1.codeLoaded)
          hrangeSt
      change wordStoredAt st3.mem (st1.regs R_FP) savedFp at hsf3
      change wordStoredAt st3.mem (st1.regs R_FP + 8) savedRa at hsr3
      change CallerStackPreserved (st1.regs R_FP) aw st1.mem st3.mem at hcall3
      change ShadowedMemPreserved env (st1.regs R_FP) st1.mem st3.mem at hshad3
      rw [hfp1] at hsf3 hsr3 hcall3 hshad3
      refine ⟨st3, ?_, hrel3, ?_, hfp3.trans hfp1, hsf3, hsr3,
        callerStackPreserved_trans hcall1 hcall3, shadowedMemPreserved_trans hshad1 hshad3⟩
      · exact (AsmRun.trans (AsmRun.trans hrun1 hrunJOk) hrunSt).weaken (by omega)
      · simp only [stmtBytes, hlookFn]
        rw [hpc3]; congr 1
        cases retTarget with
        | none => dsimp only [pcAfter]; omega
        | some kn =>
          rcases kn with ⟨k, n⟩
          cases k with
          | «local» => cases hlu : env.lookup n <;> (simp only [hlu, pcAfter]; omega)
          | global => cases hgi : L.globalIdx n <;> (simp only [hgi, pcAfter]; omega)
    | exception eid ev =>
      obtain ⟨id, ew, hid, hpos, hle, hev, st1, hrun1, hrel1, hpc1, hfp1, hexn1, hret0, hsf1, hsr1, hcall1, _⟩ := hca
      have hrunJOk := exec_jumpCmpImm decls K st1 calleeOutSt.ffi pcAfter .equal R_EXN 0 4
        hrel1.okBase hpc1 (hcJOk _ _ hrel1.codeLoaded)
        (pcExecRange_sub hrange (by dsimp only [pcAfter]; omega) (by dsimp only [pcAfter]; omega))
        (by decide) (by decide) (by decide) (by omega)
      have hcmp : wordCmpHOL .equal (st1.regs R_EXN) 0 = false := by
        rw [hexn1]; simp only [wordCmpHOL]; exact decide_eq_false (exn_id_ne_zero id hpos hle)
      dsimp only at hrunJOk
      rw [if_neg (by rw [hcmp]; decide)] at hrunJOk
      let st2 := updPc (BitVec.ofNat 64 pcJmpEpi) st1
      have hok2 : AsmOkBase (mkSubmission decls K) st2 :=
        ⟨hrel1.okBase.memDomain_eq, hrel1.okBase.lr_eq, hrel1.okBase.be_eq,
         hrel1.okBase.align_eq, hrel1.okBase.not_failed⟩
      have hrunJEpi := exec_emitJump_near decls K st2 calleeOutSt.ffi pcJmpEpi epiPc hok2 rfl
        (hcJEpi _ _ hrel1.codeLoaded)
        (pcExecRange_sub hrange (by dsimp only [pcJmpEpi, pcAfter]; omega) (by dsimp only [pcJmpEpi, pcAfter]; omega))
        (by dsimp only [pcJmpEpi]; omega) hepi4 (by dsimp only [pcJmpEpi, pcAfter]; omega) hepi63
        (Or.inl ⟨by dsimp only [pcJmpEpi, pcAfter]; omega, by dsimp only [pcJmpEpi, pcAfter]; omega⟩)
      exact ⟨id, ew, hid, hpos, hle, hev, updPc (BitVec.ofNat 64 epiPc) st2,
        (AsmRun.trans (AsmRun.trans hrun1 hrunJOk) hrunJEpi).weaken (by omega),
        ⟨hok2.memDomain_eq, hok2.lr_eq, hok2.be_eq, hok2.align_eq, hok2.not_failed⟩,
        hrel1.codeLoaded, rfl, hfp1, hrel1.regBase, hrel1.regGp, hexn1, hret0,
        hrel1.ordMem, hrel1.globs, hrel1.declsOk, hsf1, hsr1, hcall1⟩

set_option maxHeartbeats 1200000 in
theorem exec_call_post_handler {σ : Type} (L : ProgLayout) (decls : List (DeclHOL 64)) (K : NatE)
    (hadm : (mkSubmission decls K).Admitted)
    (env : LocalEnv) (nextSlot fw aw curPc epiPc : Nat) (breakPc : Option Nat)
    (savedFp savedRa : BitVec 64)
    (panSt calleeOutSt hOutSt : PanSemStateFiniteExact 64 σ) (st : AsmState 64)
    (retTarget : Option (VarKind × MlS)) (hid hvar : MlS) (hbody : ProgHOL 64)
    (fname : MlS) (args : List (ExpHOL 64)) (fmeta : FnMeta)
    (exnIdVal : Nat) (hslot : LocalSlot)
    (calleeRes hRes : Option (PanSemResultExact 64)) (callSteps hSteps : Nat)
    (hlookFn : L.lookupFn fname = some fmeta)
    (hflatRet : isFlatShape fmeta.returnShape = true)
    (hretW8 : shapeWords fmeta.returnShape ≤ 8)
    (hExnId : L.exnId hid = some exnIdVal) (hExnLe : exnIdVal ≤ 2047)
    (hExnsNodup : L.exns.Nodup)
    (hHlu : env.lookup hvar = some hslot) (hHsh : hslot.shape = .one)
    (hHwf : stmtWf L env nextSlot breakPc.isSome hbody = true)
    (htWf : match retTarget with
      | none => True
      | some (.local, x) => ∃ slot, env.lookup x = some slot ∧ slot.shape = fmeta.returnShape
      | some (.global, g) => ∃ idx, L.globalIdx g = some idx ∧ fmeta.returnShape = .one)
    (hretShMatch : ∀ rv, calleeRes = some (.returned rv) → shapeOfHOLExact rv = fmeta.returnShape)
    (hcur4 : curPc % 4 = 0) (hepi4 : epiPc % 4 = 0) (hepi63 : epiPc < 2 ^ 63)
    (hcurLeEpi : curPc + stmtBytes L env nextSlot (.call (some (retTarget, some (hid, hvar, hbody))) fname args) ≤ epiPc)
    (hfnSize : epiPc - curPc ≤ 1000000)
    (hbpc : ∀ bpc : Nat, breakPc = some bpc →
      curPc + stmtBytes L env nextSlot (.call (some (retTarget, some (hid, hvar, hbody))) fname args) ≤ bpc ∧ bpc ≤ epiPc)
    (hrange : PcExecRange curPc (stmtBytes L env nextSlot (.call (some (retTarget, some (hid, hvar, hbody))) fname args)))
    (hcTail :
      let pcAfter := curPc + progBytesLen (compileExpList L env args) + 8 +
        progBytesLen (emitAddSp (8 * (paramsWords fmeta.params : Int)))
      let cStoreRet := match retTarget with
        | none => []
        | some (.local, x) =>
            match env.lookup x with
            | some slot => emitStoreRetRegs R_FP slot.fpOffset (-8) (shapeWords fmeta.returnShape)
            | none => []
        | some (.global, g) =>
            match L.globalIdx g with
            | some idx => [.inst (.mem .store R_RET0 (.addr R_GP (BitVec.ofNat 64 (8 * idx))))]
            | none => []
      let hStore := [ .inst (.mem .store R_RET0 (.addr R_FP (BitVec.ofInt 64 hslot.fpOffset))),
                      .inst (.const R_EXN 0) ]
      let hBodyLen := stmtBytes L env nextSlot hbody
      let hMatchLen := progBytesLen hStore + hBodyLen
      let exnBlockLen := jumpCmpImmBytes (hMatchLen + 4) + hMatchLen + 4 + 4
      let normalBlockLen := progBytesLen cStoreRet + 4
      let pcNormal := pcAfter + jumpCmpImmBytes normalBlockLen
      let pcJmpOverExn := pcNormal + progBytesLen cStoreRet
      let pcExn := pcJmpOverExn + 4
      let pcEnd := pcExn + exnBlockLen
      let pcHMatch := pcExn + jumpCmpImmBytes (hMatchLen + 4)
      let pcHBody := pcHMatch + progBytesLen hStore
      let pcHSkip := pcHBody + hBodyLen
      let pcPropagate := pcHSkip + 4
      CodeLoadedAt decls pcAfter
        (emitJumpCmpImm .notEqual R_EXN 0 normalBlockLen ++ cStoreRet ++ emitJump pcJmpOverExn pcEnd ++
         emitJumpCmpImm .notEqual R_EXN (BitVec.ofNat 64 exnIdVal) (hMatchLen + 4) ++ hStore ++
         compileStmt L env nextSlot pcHBody epiPc breakPc hbody ++
         emitJump pcHSkip pcEnd ++ emitJump pcPropagate epiPc))
    (hca : CallAfterPost L decls K env fw aw
      (curPc + progBytesLen (compileExpList L env args) + 8 +
       progBytesLen (emitAddSp (8 * (paramsWords fmeta.params : Int))))
      savedFp savedRa panSt calleeOutSt st callSteps calleeRes)
    (hpostHBody : ∀ ev, calleeRes = some (.exception hid ev) →
      let pcAfter := curPc + progBytesLen (compileExpList L env args) + 8 +
        progBytesLen (emitAddSp (8 * (paramsWords fmeta.params : Int)))
      let storeRetLen := match retTarget with
        | none => 0
        | some (.local, x) =>
            match env.lookup x with
            | some slot => progBytesLen (emitStoreRetRegs R_FP slot.fpOffset (-8) (shapeWords fmeta.returnShape))
            | none => 0
        | some (.global, g) =>
            match L.globalIdx g with
            | some idx => instBytes (.inst (.mem .store R_RET0 (.addr R_GP (BitVec.ofNat 64 (8 * idx)))))
            | none => 0
      let hStoreLen :=
        instBytes (.inst (.mem .store R_RET0 (.addr R_FP (BitVec.ofInt 64 hslot.fpOffset)))) +
        instBytes (.inst (.const R_EXN 0))
      let hMatchLen := hStoreLen + stmtBytes L env nextSlot hbody
      let pcHBody := pcAfter + jumpCmpImmBytes (storeRetLen + 4) + storeRetLen + 4 +
        jumpCmpImmBytes (hMatchLen + 4) + hStoreLen
      ∀ stH : AsmState 64,
        StateRel L decls K env fw aw 0 (setVarHOLFinite hvar ev { calleeOutSt with locals := panSt.locals }) stH →
        stH.pc = BitVec.ofNat 64 pcHBody →
        stH.regs R_FP = st.regs R_FP →
        wordStoredAt stH.mem (st.regs R_FP) savedFp →
        wordStoredAt stH.mem (st.regs R_FP + 8) savedRa →
        StmtPost L decls K env nextSlot fw aw pcHBody epiPc breakPc hbody savedFp savedRa
          (setVarHOLFinite hvar ev { calleeOutSt with locals := panSt.locals }) stH hSteps hRes hOutSt) :
    let storeSteps := match retTarget with
      | none => 0 | some (.local, _) => shapeWords fmeta.returnShape | some (.global, _) => 1
    match calleeRes with
    | some (.returned rv) =>
        let panSt' := match retTarget with
          | none => { calleeOutSt with locals := panSt.locals }
          | some (kind, name) => setKvarHOLFinite kind name rv { calleeOutSt with locals := panSt.locals }
        StmtPost L decls K env nextSlot fw aw curPc epiPc breakPc
          (.call (some (retTarget, some (hid, hvar, hbody))) fname args) savedFp savedRa
          panSt st (callSteps + 3 + (storeSteps + 1)) none panSt'
    | some (.exception eid ev) =>
        if eid = hid then
          StmtPost L decls K env nextSlot fw aw curPc epiPc breakPc
            (.call (some (retTarget, some (hid, hvar, hbody))) fname args) savedFp savedRa
            panSt st (callSteps + 3 + (3 + 2 + hSteps + 1)) hRes hOutSt
        else
          StmtPost L decls K env nextSlot fw aw curPc epiPc breakPc
            (.call (some (retTarget, some (hid, hvar, hbody))) fname args) savedFp savedRa
            panSt st (callSteps + 3 + (3 + 2 + 1)) (some (.exception eid ev)) (emptyLocalsHOLFinite calleeOutSt)
    | some (.finalFfi ev) =>
        StmtPost L decls K env nextSlot fw aw curPc epiPc breakPc
          (.call (some (retTarget, some (hid, hvar, hbody))) fname args) savedFp savedRa
          panSt st (callSteps + 3) (some (.finalFfi ev)) (emptyLocalsHOLFinite calleeOutSt)
    | _ => True := by
  set pcAfter := curPc + progBytesLen (compileExpList L env args) + 8 +
    progBytesLen (emitAddSp (8 * (paramsWords fmeta.params : Int)))
  set cStoreRet := match retTarget with
    | none => []
    | some (.local, x) =>
        match env.lookup x with
        | some slot => emitStoreRetRegs R_FP slot.fpOffset (-8) (shapeWords fmeta.returnShape)
        | none => []
    | some (.global, g) =>
        match L.globalIdx g with
        | some idx => [.inst (.mem .store R_RET0 (.addr R_GP (BitVec.ofNat 64 (8 * idx))))]
        | none => []
  have hstoreRetLenEq : progBytesLen cStoreRet =
      match (generalizing := false) retTarget with
      | none => 0
      | some (.local, x) =>
          match env.lookup x with
          | some slot => progBytesLen (emitStoreRetRegs R_FP slot.fpOffset (-8) (shapeWords fmeta.returnShape))
          | none => 0
      | some (.global, g) =>
          match L.globalIdx g with
          | some idx => instBytes (.inst (.mem .store R_RET0 (.addr R_GP (BitVec.ofNat 64 (8 * idx)))))
          | none => 0 := by
    cases retTarget with
    | none => rfl
    | some kn =>
      rcases kn with ⟨k, n⟩
      cases k with
      | «local» => cases hlu : env.lookup n <;> simp [cStoreRet, hlu, progBytesLen]
      | global => cases hi : L.globalIdx n <;> simp only [cStoreRet, hi, progBytesLen_cons, progBytesLen_nil, Nat.add_zero]
  set hStore : List (HolAsm 64) :=
    [ .inst (.mem .store R_RET0 (.addr R_FP (BitVec.ofInt 64 hslot.fpOffset))),
      .inst (.const R_EXN 0) ]
  have hbHSt0 : instBytes (.inst (.mem .store R_RET0 (.addr R_FP (BitVec.ofInt 64 hslot.fpOffset)))) = 4 := by
    simp [instBytes, riscvEnc, riscvAst, riscvMemop, riscvEncode]
  have hbHClr : instBytes (.inst (.const R_EXN 0)) = 4 := by decide
  have hsHClr : instSteps (.inst (.const R_EXN 0)) = 1 := by decide
  have hbHStore : progBytesLen hStore = 8 := by
    simp only [hStore, progBytesLen_cons, progBytesLen_nil, Nat.add_zero]; rw [hbHSt0, hbHClr]
  set hBodyLen := stmtBytes L env nextSlot hbody
  set hMatchLen := progBytesLen hStore + hBodyLen
  set exnBlockLen := jumpCmpImmBytes (hMatchLen + 4) + hMatchLen + 4 + 4
  set normalBlockLen := progBytesLen cStoreRet + 4
  set pcNormal := pcAfter + jumpCmpImmBytes normalBlockLen
  set pcJmpOverExn := pcNormal + progBytesLen cStoreRet
  set pcExn := pcJmpOverExn + 4
  set pcEnd := pcExn + exnBlockLen
  set pcHMatch := pcExn + jumpCmpImmBytes (hMatchLen + 4)
  set pcHBody := pcHMatch + progBytesLen hStore
  set pcHSkip := pcHBody + hBodyLen
  set pcPropagate := pcHSkip + 4
  have hstmtB : stmtBytes L env nextSlot (.call (some (retTarget, some (hid, hvar, hbody))) fname args) =
      progBytesLen (compileExpList L env args) + 8 + progBytesLen (emitAddSp (8 * (paramsWords fmeta.params : Int))) +
      jumpCmpImmBytes normalBlockLen + normalBlockLen + exnBlockLen := by
    simp only [stmtBytes, hlookFn, hExnId, hHlu, normalBlockLen, exnBlockLen, hMatchLen, hBodyLen,
      hstoreRetLenEq, hbHStore, hbHSt0, hbHClr]
    cases retTarget with | none => rfl | some kn => rcases kn with ⟨k, n⟩; cases k <;> rfl
  have hpcEndEq : pcEnd = curPc + stmtBytes L env nextSlot (.call (some (retTarget, some (hid, hvar, hbody))) fname args) := by
    rw [hstmtB]; dsimp only [pcEnd, pcExn, pcJmpOverExn, pcNormal, pcAfter, normalBlockLen, exnBlockLen]; omega
  rw [hstmtB] at hcurLeEpi hrange
  have hpcA4 : pcAfter % 4 = 0 := by
    have h1 := progBytesLen_eq_four_mul_steps (compileExpList L env args)
    have h2 := progBytesLen_eq_four_mul_steps (emitAddSp (8 * (paramsWords fmeta.params : Int)))
    dsimp only [pcAfter]; omega
  have hsr4 : progBytesLen cStoreRet % 4 = 0 := by
    have := progBytesLen_eq_four_mul_steps cStoreRet; omega
  have hnb4 : normalBlockLen % 4 = 0 := by dsimp only [normalBlockLen]; omega
  have hjExnB : progBytesLen (emitJumpCmpImm .notEqual R_EXN 0 normalBlockLen) = jumpCmpImmBytes normalBlockLen :=
    emitJumpCmpImm_bytes .notEqual R_EXN 0 normalBlockLen (by dsimp only [normalBlockLen, pcAfter] at hcurLeEpi ⊢; omega)
  have hjOverB : progBytesLen (emitJump pcJmpOverExn pcEnd) = 4 :=
    emitJump_bytes_4 (by dsimp only [pcJmpOverExn, pcNormal, pcAfter]; omega) (by rw [hpcEndEq, hstmtB]; omega)
      (Or.inl ⟨by dsimp only [pcEnd, pcExn, pcJmpOverExn, pcNormal, pcAfter, normalBlockLen, exnBlockLen]; omega,
              by dsimp only [pcEnd, pcExn, pcJmpOverExn, pcNormal, pcAfter, normalBlockLen, exnBlockLen]; omega⟩)
  have hjMisB : progBytesLen (emitJumpCmpImm .notEqual R_EXN (BitVec.ofNat 64 exnIdVal) (hMatchLen + 4)) =
      jumpCmpImmBytes (hMatchLen + 4) :=
    emitJumpCmpImm_bytes .notEqual R_EXN (BitVec.ofNat 64 exnIdVal) (hMatchLen + 4)
      (by dsimp only [exnBlockLen, normalBlockLen, pcAfter] at hcurLeEpi ⊢; omega)
  have hcHBodyB : progBytesLen (compileStmt L env nextSlot pcHBody epiPc breakPc hbody) = hBodyLen :=
    compileStmt_bytesLen_of_bounds L env nextSlot pcHBody epiPc breakPc hbody hHwf
      (by dsimp only [pcHBody, pcHMatch, pcExn, pcJmpOverExn, pcNormal, pcAfter, normalBlockLen, exnBlockLen, hMatchLen] at hcurLeEpi ⊢; omega)
      hepi63
      (by dsimp only [pcHBody, pcHMatch, pcExn, pcJmpOverExn, pcNormal, pcAfter, normalBlockLen, exnBlockLen, hMatchLen] at hcurLeEpi ⊢; omega)
      (by dsimp only [pcHBody, pcHMatch, pcExn, pcJmpOverExn, pcNormal, pcAfter, normalBlockLen, exnBlockLen, hMatchLen] at hcurLeEpi ⊢; omega)
      (fun bpc hb => by
        have := hbpc bpc hb; rw [hstmtB] at this
        dsimp only [pcHBody, pcHMatch, pcExn, pcJmpOverExn, pcNormal, pcAfter, normalBlockLen, exnBlockLen, hMatchLen] at this ⊢; omega)
  have hhBody4 : hBodyLen % 4 = 0 := by
    rw [← hcHBodyB]; have := progBytesLen_eq_four_mul_steps (compileStmt L env nextSlot pcHBody epiPc breakPc hbody); omega
  have hjHSkipB : progBytesLen (emitJump pcHSkip pcEnd) = 4 :=
    emitJump_bytes_4 (by dsimp only [pcHSkip, pcHBody, pcHMatch, pcExn, pcJmpOverExn, pcNormal, pcAfter, normalBlockLen, exnBlockLen, hMatchLen] at hcurLeEpi ⊢; omega)
      (by rw [hpcEndEq, hstmtB]; omega)
      (Or.inl ⟨by dsimp only [pcEnd, pcHSkip, pcHBody, pcHMatch, pcExn, pcJmpOverExn, pcNormal, pcAfter, normalBlockLen, exnBlockLen, hMatchLen]; omega,
              by dsimp only [pcEnd, pcHSkip, pcHBody, pcHMatch, pcExn, pcJmpOverExn, pcNormal, pcAfter, normalBlockLen, exnBlockLen, hMatchLen] at hcurLeEpi ⊢; omega⟩)
  -- Split `hcTail`
  rw [codeLoadedAt_append, codeLoadedAt_append, codeLoadedAt_append, codeLoadedAt_append,
      codeLoadedAt_append, codeLoadedAt_append, codeLoadedAt_append] at hcTail
  obtain ⟨⟨⟨⟨⟨⟨⟨hcJExn, hcStoreRet⟩, hcJOver⟩, hcJMis⟩, hcHStore⟩, _hcHBody⟩, hcJHSkip⟩, hcJProp⟩ := hcTail
  -- Simplify PCs in split code slices
  have hpcN4 : pcNormal % 4 = 0 := by
    dsimp only [pcNormal]; have : jumpCmpImmBytes normalBlockLen % 4 = 0 := by unfold jumpCmpImmBytes; split_ifs <;> decide
    omega
  have hpcExn4 : pcExn % 4 = 0 := by dsimp only [pcExn, pcJmpOverExn]; omega
  have hpcEnd4 : pcEnd % 4 = 0 := by
    dsimp only [pcEnd, exnBlockLen, hMatchLen]; rw [hbHStore]
    have : jumpCmpImmBytes (8 + hBodyLen + 4) % 4 = 0 := by unfold jumpCmpImmBytes; split_ifs <;> decide
    omega
  have hpcHSkip4 : pcHSkip % 4 = 0 := by
    dsimp only [pcHSkip, pcHBody, pcHMatch]; rw [hbHStore]
    have : jumpCmpImmBytes (hMatchLen + 4) % 4 = 0 := by unfold jumpCmpImmBytes; split_ifs <;> decide
    omega
  cases calleeRes with
  | none => trivial
  | some r =>
    cases r with
    | «break» | «continue» | error | timeOut => trivial
    | finalFfi ev => exact hca.weaken (by omega)
    | returned rv =>
      obtain ⟨hfl, hlen, st1, hrun1, hrel1, hpc1, hfp1, hexn1, hret1, hsf1, hsr1, hcall1, hshad1⟩ := hca
      have hrunJExn := exec_jumpCmpImm decls K st1 calleeOutSt.ffi pcAfter .notEqual R_EXN 0 normalBlockLen
        hrel1.okBase hpc1 (hcJExn _ _ hrel1.codeLoaded)
        (pcExecRange_sub hrange (by dsimp only [pcAfter]; omega) (by dsimp only [pcAfter, normalBlockLen, exnBlockLen]; omega))
        (by decide) (by decide) hnb4 (by dsimp only [pcAfter, normalBlockLen, exnBlockLen] at hcurLeEpi ⊢; omega)
      have hcmp : wordCmpHOL .notEqual (st1.regs R_EXN) 0 = false := by rw [hexn1]; decide
      dsimp only at hrunJExn
      rw [if_neg (by rw [hcmp]; decide)] at hrunJExn
      let st2 := updPc (BitVec.ofNat 64 pcNormal) st1
      have hrel2 : StateRel L decls K env fw aw 0 { calleeOutSt with locals := panSt.locals } st2 :=
        ⟨⟨hrel1.okBase.memDomain_eq, hrel1.okBase.lr_eq, hrel1.okBase.be_eq,
          hrel1.okBase.align_eq, hrel1.okBase.not_failed⟩,
          hrel1.codeLoaded, hrel1.regBase, hrel1.regGp, hrel1.fpAligned, hrel1.fpBounds,
          hrel1.spEq, hrel1.ordMem, hrel1.globs, hrel1.locals, hrel1.declsOk⟩
      have hcSt2 : CodeAt st2.mem st2.memDomain pcNormal cStoreRet := by
        change CodeAt st1.mem st1.memDomain pcNormal cStoreRet
        have h := hcStoreRet _ _ hrel1.codeLoaded
        change CodeAt st1.mem st1.memDomain (pcAfter + progBytesLen (emitJumpCmpImm .notEqual R_EXN 0 normalBlockLen)) cStoreRet at h
        rwa [hjExnB] at h
      obtain ⟨st3, hrunSt, hrel3, hpc3, hfp3, hsf3, hsr3, hcall3, hshad3⟩ :=
        exec_storeRetTarget L decls K hadm env fw aw pcNormal savedFp savedRa
          { calleeOutSt with locals := panSt.locals } st2 fmeta.returnShape rv retTarget hrel2 rfl
          (hretShMatch rv rfl) hflatRet hretW8 hret1
          (by change wordStoredAt st1.mem (st1.regs R_FP) savedFp; rw [hfp1]; exact hsf1)
          (by change wordStoredAt st1.mem (st1.regs R_FP + 8) savedRa; rw [hfp1]; exact hsr1)
          htWf hcSt2 (by rw [← hstoreRetLenEq]; exact pcExecRange_sub hrange (by dsimp only [pcNormal, pcAfter]; omega) (by dsimp only [pcNormal, pcAfter, normalBlockLen, exnBlockLen]; omega))
      change wordStoredAt st3.mem (st1.regs R_FP) savedFp at hsf3
      change wordStoredAt st3.mem (st1.regs R_FP + 8) savedRa at hsr3
      change CallerStackPreserved (st1.regs R_FP) aw st1.mem st3.mem at hcall3
      change ShadowedMemPreserved env (st1.regs R_FP) st1.mem st3.mem at hshad3
      rw [hfp1] at hsf3 hsr3 hcall3 hshad3
      have hpc3' : st3.pc = BitVec.ofNat 64 pcJmpOverExn := by
        rw [hpc3, ← hstoreRetLenEq]
      have hcJOver3 : CodeAt st3.mem st3.memDomain pcJmpOverExn (emitJump pcJmpOverExn pcEnd) := by
        have h := hcJOver _ _ hrel3.codeLoaded
        rw [progBytesLen_append, hjExnB] at h
        rw [show pcAfter + (jumpCmpImmBytes normalBlockLen + progBytesLen cStoreRet) = pcJmpOverExn by
              dsimp only [pcJmpOverExn, pcNormal]; omega] at h
        exact h
      have hffi3 :
          (match retTarget with
           | none => { calleeOutSt with locals := panSt.locals }
           | some (kind, name) => setKvarHOLFinite kind name rv { calleeOutSt with locals := panSt.locals }).ffi =
          calleeOutSt.ffi := by
        cases retTarget with
        | none => rfl
        | some kn => rcases kn with ⟨k, n⟩; cases k <;> rfl
      have hrunJOver := exec_emitJump_near decls K st3 calleeOutSt.ffi pcJmpOverExn pcEnd hrel3.okBase hpc3' hcJOver3
        (pcExecRange_sub hrange (by dsimp only [pcJmpOverExn, pcNormal, pcAfter]; omega) (by dsimp only [pcJmpOverExn, pcNormal, pcAfter, normalBlockLen, exnBlockLen]; omega))
        (by dsimp only [pcJmpOverExn]; omega) hpcEnd4
        (by dsimp only [pcJmpOverExn, pcNormal, pcAfter]; omega) (by rw [hpcEndEq, hstmtB]; omega)
        (Or.inl ⟨by dsimp only [pcEnd, pcExn, pcJmpOverExn, pcNormal, pcAfter, normalBlockLen, exnBlockLen]; omega,
                by dsimp only [pcEnd, pcExn, pcJmpOverExn, pcNormal, pcAfter, normalBlockLen, exnBlockLen]; omega⟩)
      let st4 := updPc (BitVec.ofNat 64 pcEnd) st3
      have hrel4 : StateRel L decls K env fw aw 0 _ st4 :=
        ⟨⟨hrel3.okBase.memDomain_eq, hrel3.okBase.lr_eq, hrel3.okBase.be_eq,
          hrel3.okBase.align_eq, hrel3.okBase.not_failed⟩,
          hrel3.codeLoaded, hrel3.regBase, hrel3.regGp, hrel3.fpAligned, hrel3.fpBounds,
          hrel3.spEq, hrel3.ordMem, hrel3.globs, hrel3.locals, hrel3.declsOk⟩
      refine ⟨st4, ?_, hrel4, by simp [st4, updPc, hpcEndEq], hfp3.trans hfp1, hsf3, hsr3,
        callerStackPreserved_trans hcall1 hcall3, shadowedMemPreserved_trans hshad1 hshad3⟩
      rw [hffi3]
      have hrunSt' : AsmRun (mkSubmission decls K) st2 calleeOutSt.ffi
          (match (generalizing := false) retTarget with
           | none => 0
           | some (.local, _) => shapeWords fmeta.returnShape
           | some (.global, _) => 1) st3 calleeOutSt.ffi := by
        simpa only [hffi3] using hrunSt
      simpa only [Nat.add_assoc] using AsmRun.trans (AsmRun.trans (AsmRun.trans hrun1 hrunJExn) hrunSt') hrunJOver
    | exception eid ev =>
      obtain ⟨id, ew, hidId, hpos, hle, hev, st1, hrun1, hrel1, hpc1, hfp1, hexn1, hret0, hsf1, hsr1, hcall1, hshad1⟩ := hca
      -- Jump from `pcAfter` to `pcExn` since `R_EXN = id ≠ 0`
      have hrunJExn := exec_jumpCmpImm decls K st1 calleeOutSt.ffi pcAfter .notEqual R_EXN 0 normalBlockLen
        hrel1.okBase hpc1 (hcJExn _ _ hrel1.codeLoaded)
        (pcExecRange_sub hrange (by dsimp only [pcAfter]; omega) (by dsimp only [pcAfter, normalBlockLen, exnBlockLen]; omega))
        (by decide) (by decide) hnb4 (by dsimp only [pcAfter, normalBlockLen, exnBlockLen] at hcurLeEpi ⊢; omega)
      have hcmp0 : wordCmpHOL .notEqual (st1.regs R_EXN) 0 = true := by
        rw [hexn1]; simp only [wordCmpHOL, Bool.not_eq_true', beq_eq_false_iff_ne]
        exact exn_id_ne_zero id hpos hle
      dsimp only at hrunJExn
      rw [if_pos hcmp0] at hrunJExn
      have hpcExnEq : pcAfter + jumpCmpImmBytes normalBlockLen + normalBlockLen = pcExn := by
        dsimp only [pcExn, pcJmpOverExn, pcNormal, normalBlockLen]; omega
      rw [hpcExnEq] at hrunJExn
      let st2 := updPc (BitVec.ofNat 64 pcExn) st1
      have hok2 : AsmOkBase (mkSubmission decls K) st2 :=
        ⟨hrel1.okBase.memDomain_eq, hrel1.okBase.lr_eq, hrel1.okBase.be_eq,
         hrel1.okBase.align_eq, hrel1.okBase.not_failed⟩
      have hcJMis2 : CodeAt st2.mem st2.memDomain pcExn
          (emitJumpCmpImm .notEqual R_EXN (BitVec.ofNat 64 exnIdVal) (hMatchLen + 4)) := by
        change CodeAt st1.mem st1.memDomain pcExn _
        have h := hcJMis _ _ hrel1.codeLoaded
        rw [progBytesLen_append, progBytesLen_append, hjExnB, hjOverB] at h
        rw [show pcAfter + (jumpCmpImmBytes normalBlockLen + progBytesLen cStoreRet + 4) = pcExn by
              dsimp only [pcExn, pcJmpOverExn, pcNormal]; omega] at h
        exact h
      have hrunJMis := exec_jumpCmpImm decls K st2 calleeOutSt.ffi pcExn .notEqual R_EXN (BitVec.ofNat 64 exnIdVal) (hMatchLen + 4)
        hok2 rfl hcJMis2
        (pcExecRange_sub hrange (by dsimp only [pcExn, pcJmpOverExn, pcNormal, pcAfter]; omega)
          (by dsimp only [pcExn, pcJmpOverExn, pcNormal, pcAfter, normalBlockLen, exnBlockLen]; omega))
        (by decide) (exn_id_validImm exnIdVal hExnLe) (by dsimp only [hMatchLen]; rw [hbHStore]; omega)
        (by dsimp only [exnBlockLen, normalBlockLen, pcAfter] at hcurLeEpi ⊢; omega)
      by_cases heid : eid = hid
      · subst heid
        dsimp only
        rw [if_pos rfl]
        have hidEq : id = exnIdVal := by rw [hidId] at hExnId; exact Option.some.inj hExnId
        subst hidEq
        have hcmpM : wordCmpHOL .notEqual (st2.regs R_EXN) (BitVec.ofNat 64 id) = false := by
          simp [st2, updPc, hexn1, wordCmpHOL]
        dsimp only at hrunJMis
        rw [if_neg (by rw [hcmpM]; decide)] at hrunJMis
        let st3 := updPc (BitVec.ofNat 64 pcHMatch) st2
        have hok3 : AsmOkBase (mkSubmission decls K) st3 :=
          ⟨hok2.memDomain_eq, hok2.lr_eq, hok2.be_eq, hok2.align_eq, hok2.not_failed⟩
        -- Execute `hStore`: store `R_RET0` into `[R_FP + hslot.fpOffset]`, then `const R_EXN 0`
        have hcHStore3 : CodeAt st3.mem st3.memDomain pcHMatch hStore := by
          change CodeAt st1.mem st1.memDomain pcHMatch hStore
          have h := hcHStore _ _ hrel1.codeLoaded
          rw [progBytesLen_append, progBytesLen_append, progBytesLen_append, hjExnB, hjOverB, hjMisB] at h
          rw [show pcAfter + (jumpCmpImmBytes normalBlockLen + progBytesLen cStoreRet + 4 + jumpCmpImmBytes (hMatchLen + 4)) = pcHMatch by
                dsimp only [pcHMatch, pcExn, pcJmpOverExn, pcNormal]; omega] at h
          exact h
        obtain ⟨hcHS0, hcHClr⟩ := codeAt_cons.mp hcHStore3
        rw [hbHSt0] at hcHClr
        have hfpB : stackStart + 8 * fw ≤ (st.regs R_FP).toNat ∧ (st.regs R_FP).toNat + 16 + 8 * aw ≤ ramEnd :=
          ⟨by have := hrel1.fpBounds.1; rw [hfp1] at this; omega, by have := hrel1.fpBounds.2; rwa [hfp1] at this⟩
        have hslotMem : hslot ∈ env := List.mem_of_find?_eq_some hHlu
        have hslotIn : SlotInRange (st.regs R_FP) fw aw hslot := by
          have := hrel1.locals.1 hslot hslotMem; rwa [hfp1] at this
        have hsw1 : shapeWords hslot.shape = 1 := by rw [hHsh]; rfl
        obtain ⟨hoff0, hal0, _, _, _, _, hdom0⟩ :=
          slotWord_addr_props hadm (by rw [← hfp1]; exact hrel1.fpAligned) hfpB hslotIn 0 (by omega)
        simp only [Nat.cast_zero, mul_zero, sub_zero] at hoff0 hal0 hdom0
        have hrunHS0 := exec_store64 decls K st3 calleeOutSt.ffi pcHMatch R_RET0 R_FP (BitVec.ofInt 64 hslot.fpOffset)
          hok3 rfl (codeAt_cons.mpr ⟨hcHS0, codeAt_nil _ _ _⟩)
          (pcExecRange_sub hrange (by dsimp only [pcHMatch, pcExn, pcJmpOverExn, pcNormal, pcAfter]; omega)
            (by dsimp only [pcHMatch, pcExn, pcJmpOverExn, pcNormal, pcAfter, normalBlockLen, exnBlockLen, hMatchLen]; rw [hbHStore]; omega))
          (by decide) (by decide) hoff0 (by change (st1.regs R_FP + _).toNat % 8 = 0; rw [hfp1]; exact hal0)
          (by intro b hb; change st1.memDomain (st1.regs R_FP + _ + _); rw [hfp1, hrel1.okBase.memDomain_eq]; exact hdom0 b hb)
        let hAddr := st.regs R_FP + BitVec.ofInt 64 hslot.fpOffset
        let mem4 := memWriteWord64 st1.mem hAddr ew
        let st4 := updPc (BitVec.ofNat 64 (pcHMatch + 4)) { st3 with mem := mem4 }
        have hrunHS0' : AsmRun (mkSubmission decls K) st3 calleeOutSt.ffi 1 st4 calleeOutSt.ffi := by
          have hfp3 : st3.regs R_FP = st.regs R_FP := hfp1
          have hret3 : st3.regs R_RET0 = ew := hret0
          rw [hfp3, hret3] at hrunHS0; exact hrunHS0
        have hloc1_fp : LocalEnvRel env (st.regs R_FP) fw aw panSt.locals st1.mem := by
          have hl := hrel1.locals; rwa [hfp1] at hl
        obtain ⟨hcode4, hord4, hglobs4, hloc4, hwsFp4, hwsRa4, hcall4, hshad4⟩ :=
          mem_write_active_slot_preserves hadm hfpB hrel1.codeLoaded hrel1.ordMem hrel1.globs
            hloc1_fp hsf1 hsr1 hHlu (by simp [hev, hHsh, shapeOfHOLExact] : shapeOfHOLExact ev = hslot.shape)
            (by intro i hi
                have hfw : flattenWords ev = [ew] := by rw [hev]; rfl
                have hi0 : i = 0 := by rw [hfw] at hi; simp only [List.length_singleton] at hi; omega
                subst hi0
                have hget0 : (flattenWords ev)[0]'hi = ew := by simp [hfw]
                rw [hget0]
                simpa only [Nat.cast_zero, mul_zero, add_zero] using
                  wordStoredAt_memWriteWord64 st1.mem hAddr ew)
            (by intro a ha; apply memWriteWord64_other; intro b hb
                have := ha 0 (by omega) b hb; simpa only [Nat.cast_zero, mul_zero, add_zero] using this)
        have hok4 : AsmOkBase (mkSubmission decls K) st4 :=
          ⟨hok3.memDomain_eq, hok3.lr_eq, hok3.be_eq, hok3.align_eq, hok3.not_failed⟩
        have hcHClr4 : CodeAt st4.mem st4.memDomain (pcHMatch + 4) [.inst (.const R_EXN 0)] := by
          have h := hcHStore _ _ hcode4
          rw [progBytesLen_append, progBytesLen_append, progBytesLen_append, hjExnB, hjOverB, hjMisB] at h
          rw [show pcAfter + (jumpCmpImmBytes normalBlockLen + progBytesLen cStoreRet + 4 + jumpCmpImmBytes (hMatchLen + 4)) = pcHMatch by
                dsimp only [pcHMatch, pcExn, pcJmpOverExn, pcNormal]; omega] at h
          have h2 := (codeAt_cons.mp h).2
          rwa [hbHSt0] at h2
        have hrunClr := exec_const decls K st4 calleeOutSt.ffi (pcHMatch + 4) R_EXN 0 hok4 rfl hcHClr4
          (by rw [hbHClr]; exact pcExecRange_sub hrange
                (by dsimp only [pcHMatch, pcExn, pcJmpOverExn, pcNormal, pcAfter]; omega)
                (by dsimp only [pcHMatch, pcExn, pcJmpOverExn, pcNormal, pcAfter, normalBlockLen, exnBlockLen, hMatchLen]; rw [hbHStore]; omega))
          (by decide)
        rw [hbHClr, hsHClr] at hrunClr
        let st5 := updPc (BitVec.ofNat 64 (pcHMatch + 4 + 4)) (updReg R_EXN 0 st4)
        have hrel5 : StateRel L decls K env fw aw 0
            (setVarHOLFinite hvar ev { calleeOutSt with locals := panSt.locals }) st5 :=
          ⟨⟨hok4.memDomain_eq, hok4.lr_eq, hok4.be_eq, hok4.align_eq, hok4.not_failed⟩,
            hcode4,
            by simp only [st5, st4, st3, st2, updPc, updReg, show R_BASE ≠ R_EXN by decide, ↓reduceIte]; exact hrel1.regBase,
            by simp only [st5, st4, st3, st2, updPc, updReg, show R_GP ≠ R_EXN by decide, ↓reduceIte]; exact hrel1.regGp,
            by simp only [st5, st4, st3, st2, updPc, updReg, show R_FP ≠ R_EXN by decide, ↓reduceIte]; exact hrel1.fpAligned,
            by simp only [st5, st4, st3, st2, updPc, updReg, show R_FP ≠ R_EXN by decide, ↓reduceIte]; exact hrel1.fpBounds,
            by simp only [st5, st4, st3, st2, updPc, updReg, show R_SP ≠ R_EXN by decide, show R_FP ≠ R_EXN by decide, ↓reduceIte]; exact hrel1.spEq,
            hord4, hglobs4,
            by simp only [st5, st4, st3, st2, updPc, updReg, show R_FP ≠ R_EXN by decide, ↓reduceIte, hfp1]; exact hloc4,
            hrel1.declsOk⟩
        have hpc5 : st5.pc = BitVec.ofNat 64 pcHBody := by
          simp only [st5, updPc, pcHBody, hbHStore]
        have hfp5 : st5.regs R_FP = st.regs R_FP := by
          simp only [st5, st4, st3, st2, updPc, updReg, show R_FP ≠ R_EXN by decide, ↓reduceIte]; exact hfp1
        have hrun05 : AsmRun (mkSubmission decls K) st panSt.ffi (callSteps + 3 + 3 + 2) st5 calleeOutSt.ffi := by
          have hc := AsmRun.trans (AsmRun.trans (AsmRun.trans (AsmRun.trans hrun1 hrunJExn) hrunJMis) hrunHS0') hrunClr
          exact hc.weaken (by omega)
        -- Execute `hbody` via `hpostHBody`
        have hpcHBodyEq : pcHBody =
            pcAfter + jumpCmpImmBytes
              ((match (generalizing := false) retTarget with
                | none => 0
                | some (.local, x) =>
                    match env.lookup x with
                    | some slot => progBytesLen (emitStoreRetRegs R_FP slot.fpOffset (-8) (shapeWords fmeta.returnShape))
                    | none => 0
                | some (.global, g) =>
                    match L.globalIdx g with
                    | some idx => instBytes (.inst (.mem .store R_RET0 (.addr R_GP (BitVec.ofNat 64 (8 * idx)))))
                    | none => 0) + 4) +
              (match (generalizing := false) retTarget with
               | none => 0
               | some (.local, x) =>
                   match env.lookup x with
                   | some slot => progBytesLen (emitStoreRetRegs R_FP slot.fpOffset (-8) (shapeWords fmeta.returnShape))
                   | none => 0
               | some (.global, g) =>
                   match L.globalIdx g with
                   | some idx => instBytes (.inst (.mem .store R_RET0 (.addr R_GP (BitVec.ofNat 64 (8 * idx)))))
                   | none => 0) + 4 +
              jumpCmpImmBytes
                ((instBytes (.inst (.mem .store R_RET0 (.addr R_FP (BitVec.ofInt 64 hslot.fpOffset)))) +
                  instBytes (.inst (.const R_EXN 0)) + stmtBytes L env nextSlot hbody) + 4) +
              (instBytes (.inst (.mem .store R_RET0 (.addr R_FP (BitVec.ofInt 64 hslot.fpOffset)))) +
               instBytes (.inst (.const R_EXN 0))) := by
          dsimp only [pcHBody, pcHMatch, pcExn, pcJmpOverExn, pcNormal, normalBlockLen, hMatchLen, hBodyLen]
          rw [hbHStore, hbHSt0, hbHClr, hstoreRetLenEq]
        have hH := hpostHBody ev rfl st5 hrel5 (by rw [hpc5, hpcHBodyEq]) hfp5 hwsFp4 hwsRa4
        -- Adjust PC in `hH` for `none` case using `jHSkip`!
        have hcall05 := callerStackPreserved_trans hcall1 hcall4
        have hshad05 := shadowedMemPreserved_trans hshad1 hshad4
        cases hRes with
        | none =>
          obtain ⟨st6, hrunH, hrel6, hpc6, hfp6, hsf6, hsr6, hcall6, hshad6⟩ := hH
          have hpc6' : st6.pc = BitVec.ofNat 64 pcHSkip := by
            rw [hpc6]
            apply congrArg (BitVec.ofNat 64)
            change _ = pcHBody + stmtBytes L env nextSlot hbody
            rw [hpcHBodyEq]
          have hcJHSkip6 : CodeAt st6.mem st6.memDomain pcHSkip (emitJump pcHSkip pcEnd) := by
            have h := hcJHSkip _ _ hrel6.codeLoaded
            rw [progBytesLen_append, progBytesLen_append, progBytesLen_append, progBytesLen_append,
              progBytesLen_append, hjExnB, hjOverB, hjMisB, hcHBodyB, hbHStore] at h
            rw [show pcAfter + (jumpCmpImmBytes normalBlockLen + progBytesLen cStoreRet + 4 +
                  jumpCmpImmBytes (hMatchLen + 4) + 8 + hBodyLen) = pcHSkip by
                  dsimp only [pcHSkip, pcHBody, pcHMatch, pcExn, pcJmpOverExn, pcNormal]; rw [hbHStore]; omega] at h
            exact h
          have hpcEndLeEpi : pcEnd ≤ epiPc := by rw [hpcEndEq, hstmtB]; exact hcurLeEpi
          have hrunSkip := exec_emitJump_near decls K st6 hOutSt.ffi pcHSkip pcEnd hrel6.okBase hpc6' hcJHSkip6
            (pcExecRange_sub hrange (by dsimp only [pcHSkip, pcHBody, pcHMatch, pcExn, pcJmpOverExn, pcNormal, pcAfter]; omega)
              (by dsimp only [pcHSkip, pcHBody, pcHMatch, pcExn, pcJmpOverExn, pcNormal, pcAfter, normalBlockLen, exnBlockLen, hMatchLen]; rw [hbHStore]; omega))
            hpcHSkip4 hpcEnd4
            (by dsimp only [pcHSkip, pcHBody, pcHMatch, pcExn, pcJmpOverExn, pcNormal, pcAfter, normalBlockLen, exnBlockLen, hMatchLen] at hcurLeEpi ⊢; omega)
            (Nat.lt_of_le_of_lt hpcEndLeEpi hepi63)
            (Or.inl ⟨by dsimp only [pcEnd, pcHSkip, pcHBody, pcHMatch, pcExn, pcJmpOverExn, pcNormal, pcAfter, normalBlockLen, exnBlockLen, hMatchLen]; omega,
                    by dsimp only [pcEnd, pcHSkip, pcHBody, pcHMatch, pcExn, pcJmpOverExn, pcNormal, pcAfter, normalBlockLen, exnBlockLen, hMatchLen] at hcurLeEpi ⊢; omega⟩)
          let st7 := updPc (BitVec.ofNat 64 pcEnd) st6
          have hrel7 : StateRel L decls K env fw aw 0 hOutSt st7 :=
            ⟨⟨hrel6.okBase.memDomain_eq, hrel6.okBase.lr_eq, hrel6.okBase.be_eq,
              hrel6.okBase.align_eq, hrel6.okBase.not_failed⟩,
              hrel6.codeLoaded, hrel6.regBase, hrel6.regGp, hrel6.fpAligned, hrel6.fpBounds,
              hrel6.spEq, hrel6.ordMem, hrel6.globs, hrel6.locals, hrel6.declsOk⟩
          rw [hfp5] at hsf6 hsr6 hcall6 hshad6
          refine ⟨st7, ?_, hrel7, by simp [st7, updPc, hpcEndEq], hfp6.trans hfp5, hsf6, hsr6,
            callerStackPreserved_trans hcall05 hcall6, shadowedMemPreserved_trans hshad05 hshad6⟩
          exact (AsmRun.trans (AsmRun.trans hrun05 hrunH) hrunSkip).weaken (by simp only [Nat.add_assoc]; exact Nat.le_refl _)
        | some hr =>
          cases hr with
          | «break» =>
            obtain ⟨bpc, hbpc', st6, hrunH, hrel6, hpc6, hfp6, hsf6, hsr6, hcall6, hshad6⟩ := hH
            rw [hfp5] at hsf6 hsr6 hcall6 hshad6
            exact ⟨bpc, hbpc', st6, (AsmRun.trans hrun05 hrunH).weaken (by omega), hrel6, hpc6,
              hfp6.trans hfp5, hsf6, hsr6, callerStackPreserved_trans hcall05 hcall6,
              shadowedMemPreserved_trans hshad05 hshad6⟩
          | returned rv =>
            exact stmtPost_weaken (stmtPost_prefix_run hrun05 hfp5 hcall05 hshad05
              (stmtPost_early_transfer (env1 := env) (nextSlot1 := nextSlot) (fw := fw) (aw := aw)
                (curPc1 := 0) (breakPc1 := breakPc) (p1 := hbody) (res := some (.returned rv))
                (by simp) (by simp) rfl rfl rfl (fun h => h) hH)) (by omega)
          | exception eid' ev' =>
            exact stmtPost_weaken (stmtPost_prefix_run hrun05 hfp5 hcall05 hshad05
              (stmtPost_early_transfer (env1 := env) (nextSlot1 := nextSlot) (fw := fw) (aw := aw)
                (curPc1 := 0) (breakPc1 := breakPc) (p1 := hbody) (res := some (.exception eid' ev'))
                (by simp) (by simp) rfl rfl rfl (fun h => h) hH)) (by omega)
          | finalFfi ev' => exact (AsmRun.transHalt hrun05 hH).weaken (by omega)
          | «continue» | error | timeOut => exact hH
      · -- Exception mismatch: `eid ≠ hid` → `id ≠ exnIdVal`, jump to `pcPropagate`, jump to `epiPc`!
        dsimp only
        rw [if_neg heid]
        have hidNe : id ≠ exnIdVal := by
          intro heq; subst heq
          unfold ProgLayout.exnId at hidId hExnId
          cases h1 : listIdxOf eid L.exns with
          | none => simp [h1] at hidId
          | some i1 =>
            cases h2 : listIdxOf hid L.exns with
            | none => simp [h2] at hExnId
            | some i2 =>
              simp only [h1, h2, Option.map_some, Option.some.injEq] at hidId hExnId
              have hi : i1 = i2 := by omega
              subst hi
              have hg1 := listIdxOf_getElem? h1
              have hg2 := listIdxOf_getElem? h2
              rw [hg1] at hg2; exact heid (Option.some.inj hg2)
        have hbvNe : BitVec.ofNat 64 id ≠ BitVec.ofNat 64 exnIdVal := by
          intro h; have hnat := congrArg BitVec.toNat h
          simp only [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : id < 2 ^ 64),
            Nat.mod_eq_of_lt (by omega : exnIdVal < 2 ^ 64)] at hnat
          exact hidNe hnat
        have hcmpM : wordCmpHOL .notEqual (st2.regs R_EXN) (BitVec.ofNat 64 exnIdVal) = true := by
          simp only [st2, updPc, hexn1, wordCmpHOL, Bool.not_eq_true', beq_eq_false_iff_ne]; exact hbvNe
        dsimp only at hrunJMis
        rw [if_pos hcmpM] at hrunJMis
        have hpcPropEq : pcExn + jumpCmpImmBytes (hMatchLen + 4) + (hMatchLen + 4) = pcPropagate := by
          dsimp only [pcPropagate, pcHSkip, pcHBody, pcHMatch, hMatchLen]; omega
        rw [hpcPropEq] at hrunJMis
        let st3 := updPc (BitVec.ofNat 64 pcPropagate) st2
        have hok3 : AsmOkBase (mkSubmission decls K) st3 :=
          ⟨hok2.memDomain_eq, hok2.lr_eq, hok2.be_eq, hok2.align_eq, hok2.not_failed⟩
        have hcJProp3 : CodeAt st3.mem st3.memDomain pcPropagate (emitJump pcPropagate epiPc) := by
          change CodeAt st1.mem st1.memDomain pcPropagate (emitJump pcPropagate epiPc)
          have h := hcJProp _ _ hrel1.codeLoaded
          rw [progBytesLen_append, progBytesLen_append, progBytesLen_append, progBytesLen_append,
            progBytesLen_append, progBytesLen_append, hjExnB, hjOverB, hjMisB, hcHBodyB, hjHSkipB, hbHStore] at h
          rw [show pcAfter + (jumpCmpImmBytes normalBlockLen + progBytesLen cStoreRet + 4 +
                jumpCmpImmBytes (hMatchLen + 4) + 8 + hBodyLen + 4) = pcPropagate by
                dsimp only [pcPropagate, pcHSkip, pcHBody, pcHMatch, pcExn, pcJmpOverExn, pcNormal]; rw [hbHStore]; omega] at h
          exact h
        have hrunProp := exec_emitJump_near decls K st3 calleeOutSt.ffi pcPropagate epiPc hok3 rfl hcJProp3
          (pcExecRange_sub hrange (by dsimp only [pcPropagate, pcHSkip, pcHBody, pcHMatch, pcExn, pcJmpOverExn, pcNormal, pcAfter]; omega)
            (by dsimp only [pcPropagate, pcHSkip, pcHBody, pcHMatch, pcExn, pcJmpOverExn, pcNormal, pcAfter, normalBlockLen, exnBlockLen, hMatchLen]; omega))
          (by dsimp only [pcPropagate]; omega) hepi4
          (by dsimp only [pcPropagate, pcHSkip, pcHBody, pcHMatch, pcExn, pcJmpOverExn, pcNormal, pcAfter, normalBlockLen, exnBlockLen, hMatchLen] at hcurLeEpi ⊢; omega)
          hepi63
          (Or.inl ⟨by dsimp only [pcPropagate, pcHSkip, pcHBody, pcHMatch, pcExn, pcJmpOverExn, pcNormal, pcAfter, normalBlockLen, exnBlockLen, hMatchLen] at hcurLeEpi ⊢; omega,
                  by dsimp only [pcPropagate, pcHSkip, pcHBody, pcHMatch, pcExn, pcJmpOverExn, pcNormal, pcAfter, normalBlockLen, exnBlockLen, hMatchLen] at hcurLeEpi ⊢; omega⟩)
        exact ⟨id, ew, hidId, hpos, hle, hev, updPc (BitVec.ofNat 64 epiPc) st3,
          (AsmRun.trans (AsmRun.trans (AsmRun.trans hrun1 hrunJExn) hrunJMis) hrunProp).weaken (by omega),
          ⟨hok3.memDomain_eq, hok3.lr_eq, hok3.be_eq, hok3.align_eq, hok3.not_failed⟩,
          hrel1.codeLoaded, rfl, hfp1, hrel1.regBase, hrel1.regGp, hexn1, hret0,
          hrel1.ordMem, hrel1.globs, hrel1.declsOk, hsf1, hsr1, hcall1⟩

/-! ## 5. `.decCall x sh fname args cont` post-call dispatch (`exec_decCall_post`) -/

set_option maxHeartbeats 600000 in
theorem exec_decCall_post {σ : Type} (L : ProgLayout) (decls : List (DeclHOL 64)) (K : NatE)
    (hadm : (mkSubmission decls K).Admitted)
    (env : LocalEnv) (nextSlot fw aw curPc epiPc : Nat) (breakPc : Option Nat)
    (savedFp savedRa : BitVec 64)
    (panSt calleeOutSt contOutSt : PanSemStateFiniteExact 64 σ) (st : AsmState 64)
    (x : MlS) (sh : ShapeHOL) (fname : MlS) (args : List (ExpHOL 64)) (cont : ProgHOL 64)
    (fmeta : FnMeta) (calleeRes contRes : Option (PanSemResultExact 64)) (callSteps contSteps : Nat)
    (hrel : StateRel L decls K env fw aw 0 panSt st)
    (hfw256 : fw ≤ 256) (hcfw : countFrameWords nextSlot (.decCall x sh fname args cont) ≤ fw)
    (habove : EnvSlotsAbove nextSlot env)
    (hlookFn : L.lookupFn fname = some fmeta)
    (hflat : isFlatShape sh = true) (_hshEq : sh = fmeta.returnShape) (hw8 : shapeWords sh ≤ 8)
    (hretShMatch : ∀ rv, calleeRes = some (.returned rv) → shapeOfHOLExact rv = sh)
    (hcur4 : curPc % 4 = 0) (hepi4 : epiPc % 4 = 0) (hepi63 : epiPc < 2 ^ 63)
    (hcurLeEpi : curPc + stmtBytes L env nextSlot (.decCall x sh fname args cont) ≤ epiPc)
    (hfnSize : epiPc - curPc ≤ 1000000)
    (hrange : PcExecRange curPc (stmtBytes L env nextSlot (.decCall x sh fname args cont)))
    (hcTail :
      let slotOff : Int := -8 * ((nextSlot + 1 : Nat) : Int)
      let env' : LocalEnv := { name := x, shape := sh, fpOffset := slotOff } :: env
      let pcAfter := curPc + progBytesLen (compileExpList L env args) + 8 +
        progBytesLen (emitAddSp (8 * (paramsWords fmeta.params : Int)))
      let pcJmpEpi := pcAfter + jumpCmpImmBytes 4
      let cStore := emitStoreRetRegs R_FP slotOff (-8) (shapeWords sh)
      let pcCont := pcJmpEpi + 4 + progBytesLen cStore
      CodeLoadedAt decls pcAfter
        (emitJumpCmpImm .equal R_EXN 0 4 ++ emitJump pcJmpEpi epiPc ++ cStore ++
         compileStmt L env' (nextSlot + shapeWords sh) pcCont epiPc breakPc cont))
    (hca : CallAfterPost L decls K env fw aw
      (curPc + progBytesLen (compileExpList L env args) + 8 +
       progBytesLen (emitAddSp (8 * (paramsWords fmeta.params : Int))))
      savedFp savedRa panSt calleeOutSt st callSteps calleeRes)
    (hpostCont : ∀ rv, calleeRes = some (.returned rv) →
      let w := shapeWords sh
      let slotOff : Int := -8 * ((nextSlot + 1 : Nat) : Int)
      let env' : LocalEnv := { name := x, shape := sh, fpOffset := slotOff } :: env
      let pcCont := curPc + progBytesLen (compileExpList L env args) + 8 +
        progBytesLen (emitAddSp (8 * (paramsWords fmeta.params : Int))) +
        jumpCmpImmBytes 4 + 4 + progBytesLen (emitStoreRetRegs R_FP slotOff (-8) w)
      ∀ stC : AsmState 64,
        StateRel L decls K env' fw aw 0 (setVarHOLFinite x rv { calleeOutSt with locals := panSt.locals }) stC →
        EnvSlotsAbove (nextSlot + w) env' →
        stC.pc = BitVec.ofNat 64 pcCont →
        stC.regs R_FP = st.regs R_FP →
        wordStoredAt stC.mem (st.regs R_FP) savedFp →
        wordStoredAt stC.mem (st.regs R_FP + 8) savedRa →
        StmtPost L decls K env' (nextSlot + w) fw aw pcCont epiPc breakPc cont savedFp savedRa
          (setVarHOLFinite x rv { calleeOutSt with locals := panSt.locals }) stC contSteps contRes contOutSt) :
    match calleeRes with
    | some (.returned _) =>
        StmtPost L decls K env nextSlot fw aw curPc epiPc breakPc
          (.decCall x sh fname args cont) savedFp savedRa
          panSt st (callSteps + 4 + shapeWords sh + contSteps) contRes
          { contOutSt with locals := HolFiniteMapExact.resVarEq contOutSt.locals (x, panSt.locals.lookup x) }
    | some (.exception eid ev) =>
        StmtPost L decls K env nextSlot fw aw curPc epiPc breakPc
          (.decCall x sh fname args cont) savedFp savedRa
          panSt st (callSteps + 4 + shapeWords sh) (some (.exception eid ev)) (emptyLocalsHOLFinite calleeOutSt)
    | some (.finalFfi ev) =>
        StmtPost L decls K env nextSlot fw aw curPc epiPc breakPc
          (.decCall x sh fname args cont) savedFp savedRa
          panSt st (callSteps + 4 + shapeWords sh) (some (.finalFfi ev)) (emptyLocalsHOLFinite calleeOutSt)
    | _ => True := by
  set w := shapeWords sh
  set slotOff : Int := -8 * ((nextSlot + 1 : Nat) : Int)
  set sNew : LocalSlot := { name := x, shape := sh, fpOffset := slotOff }
  set env' : LocalEnv := sNew :: env
  set pcAfter := curPc + progBytesLen (compileExpList L env args) + 8 +
    progBytesLen (emitAddSp (8 * (paramsWords fmeta.params : Int)))
  set pcJmpEpi := pcAfter + jumpCmpImmBytes 4
  have hfit : nextSlot + w ≤ fw := by
    simp only [countFrameWords] at hcfw
    exact Nat.le_trans (countFrameWords_ge cont (nextSlot + w)) hcfw
  have hjOkB : progBytesLen (emitJumpCmpImm .equal R_EXN 0 4) = jumpCmpImmBytes 4 :=
    emitJumpCmpImm_bytes .equal R_EXN 0 4 (by omega)
  have hbStore : progBytesLen (emitStoreRetRegs R_FP slotOff (-8) w) = 4 * w :=
    emitStoreRetRegs_bytes R_FP slotOff (-8) w
  have hpcA4 : pcAfter % 4 = 0 := by
    have h1 := progBytesLen_eq_four_mul_steps (compileExpList L env args)
    have h2 := progBytesLen_eq_four_mul_steps (emitAddSp (8 * (paramsWords fmeta.params : Int)))
    dsimp only [pcAfter]; omega
  have hjOk4 : jumpCmpImmBytes 4 % 4 = 0 := by decide
  simp only [stmtBytes, hlookFn] at hcurLeEpi hrange
  have hjEpiB : progBytesLen (emitJump pcJmpEpi epiPc) = 4 :=
    emitJump_bytes_4 (by dsimp only [pcJmpEpi, pcAfter]; omega) hepi63
      (Or.inl ⟨by dsimp only [pcJmpEpi, pcAfter]; omega, by dsimp only [pcJmpEpi, pcAfter]; omega⟩)
  rw [codeLoadedAt_append, codeLoadedAt_append, codeLoadedAt_append] at hcTail
  obtain ⟨⟨⟨hcJOk, hcJEpi⟩, hcStore⟩, _hcCont⟩ := hcTail
  rw [hjOkB] at hcJEpi
  rw [progBytesLen_append, hjOkB, hjEpiB] at hcStore
  cases calleeRes with
  | none => trivial
  | some r =>
    cases r with
    | «break» | «continue» | error | timeOut => trivial
    | finalFfi ev => exact hca.weaken (by omega)
    | exception eid ev =>
      obtain ⟨id, ew, hid, hpos, hle, hev, st1, hrun1, hrel1, hpc1, hfp1, hexn1, hret0, hsf1, hsr1, hcall1, _⟩ := hca
      have hrunJOk := exec_jumpCmpImm decls K st1 calleeOutSt.ffi pcAfter .equal R_EXN 0 4
        hrel1.okBase hpc1 (hcJOk _ _ hrel1.codeLoaded)
        (pcExecRange_sub hrange (by dsimp only [pcAfter]; omega) (by dsimp only [pcAfter]; omega))
        (by decide) (by decide) (by decide) (by omega)
      have hcmp : wordCmpHOL .equal (st1.regs R_EXN) 0 = false := by
        rw [hexn1]; simp only [wordCmpHOL]; exact decide_eq_false (exn_id_ne_zero id hpos hle)
      dsimp only at hrunJOk
      rw [if_neg (by rw [hcmp]; decide)] at hrunJOk
      let st2 := updPc (BitVec.ofNat 64 pcJmpEpi) st1
      have hok2 : AsmOkBase (mkSubmission decls K) st2 :=
        ⟨hrel1.okBase.memDomain_eq, hrel1.okBase.lr_eq, hrel1.okBase.be_eq,
         hrel1.okBase.align_eq, hrel1.okBase.not_failed⟩
      have hrunJEpi := exec_emitJump_near decls K st2 calleeOutSt.ffi pcJmpEpi epiPc hok2 rfl
        (hcJEpi _ _ hrel1.codeLoaded)
        (pcExecRange_sub hrange (by dsimp only [pcJmpEpi, pcAfter]; omega) (by dsimp only [pcJmpEpi, pcAfter]; omega))
        (by dsimp only [pcJmpEpi]; omega) hepi4 (by dsimp only [pcJmpEpi, pcAfter]; omega) hepi63
        (Or.inl ⟨by dsimp only [pcJmpEpi, pcAfter]; omega, by dsimp only [pcJmpEpi, pcAfter]; omega⟩)
      exact ⟨id, ew, hid, hpos, hle, hev, updPc (BitVec.ofNat 64 epiPc) st2,
        (AsmRun.trans (AsmRun.trans hrun1 hrunJOk) hrunJEpi).weaken (by omega),
        ⟨hok2.memDomain_eq, hok2.lr_eq, hok2.be_eq, hok2.align_eq, hok2.not_failed⟩,
        hrel1.codeLoaded, rfl, hfp1, hrel1.regBase, hrel1.regGp, hexn1, hret0,
        hrel1.ordMem, hrel1.globs, hrel1.declsOk, hsf1, hsr1, hcall1⟩
    | returned rv =>
      obtain ⟨hfl, hlen, st1, hrun1, hrel1, hpc1, hfp1, hexn1, hret1, hsf1, hsr1, hcall1, hshad1⟩ := hca
      have hshRv : shapeOfHOLExact rv = sh := hretShMatch rv rfl
      have hlenRv : (flattenWords rv).length = w := by
        rw [flattenWords_length_eq_shapeWords rv (by rw [hshRv]; exact hflat), hshRv]
      have hrunJOk := exec_jumpCmpImm decls K st1 calleeOutSt.ffi pcAfter .equal R_EXN 0 4
        hrel1.okBase hpc1 (hcJOk _ _ hrel1.codeLoaded)
        (pcExecRange_sub hrange (by dsimp only [pcAfter]; omega) (by dsimp only [pcAfter]; omega))
        (by decide) (by decide) (by decide) (by omega)
      have hcmp : wordCmpHOL .equal (st1.regs R_EXN) 0 = true := by rw [hexn1]; decide
      dsimp only at hrunJOk
      rw [if_pos hcmp] at hrunJOk
      let st2 := updPc (BitVec.ofNat 64 (pcJmpEpi + 4)) st1
      have hok2 : AsmOkBase (mkSubmission decls K) st2 :=
        ⟨hrel1.okBase.memDomain_eq, hrel1.okBase.lr_eq, hrel1.okBase.be_eq,
         hrel1.okBase.align_eq, hrel1.okBase.not_failed⟩
      have hfpB : stackStart + 8 * fw ≤ (st.regs R_FP).toNat ∧ (st.regs R_FP).toNat + 16 + 8 * aw ≤ ramEnd :=
        ⟨by have := hrel.fpBounds.1; omega, hrel.fpBounds.2⟩
      have hsNewIn : SlotInRange (st.regs R_FP) fw aw sNew := by
        refine ⟨hflat, fun j hj => ?_⟩
        dsimp only [sNew, slotOff] at hj ⊢
        set off := -8 * ((nextSlot + 1 : Nat) : Int) - 8 * (j : Int)
        have hoffOk : asmAddrOffsetOkExact riscvConfig (BitVec.ofInt 64 off) = true := by
          simp only [asmAddrOffsetOkExact, asmOffsetOkExact, asmAligned, Bool.and_eq_true, decide_eq_true_eq]
          have hlo : (riscvConfig.addrOffset.1).toInt = -2048 := by decide
          have hhi : (riscvConfig.addrOffset.2).toInt = 2047 := by decide
          have hto : (BitVec.ofInt 64 off).toInt = off := by
            rw [BitVec.toInt_ofInt, Int.bmod_eq_of_le (by omega) (by omega)]
          exact ⟨⟨by omega, by omega⟩, by change _ % 1 = 0; exact Nat.mod_one _⟩
        exact ⟨hoffOk, Or.inl ⟨by omega, by omega⟩, by omega⟩
      obtain ⟨mem3, hrunSt, hwritten, hother⟩ :=
        exec_storeRetRegs decls K st2 calleeOutSt.ffi (pcJmpEpi + 4) R_FP slotOff (-8) w hok2 rfl
          (by change CodeAt st1.mem st1.memDomain _ _; simpa only [pcJmpEpi, Nat.add_assoc] using hcStore _ _ hrel1.codeLoaded)
          (by rw [← hbStore]; exact pcExecRange_sub hrange (by dsimp only [pcJmpEpi, pcAfter]; omega)
                (by dsimp only [pcJmpEpi, pcAfter, slotOff, w] at hbStore ⊢; omega))
          hw8 (by decide) (by decide)
          (by
            intro i hi
            have hfp2 : st2.regs R_FP = st.regs R_FP := hfp1
            rw [hfp2, show slotOff + (-8) * (i : Int) = sNew.fpOffset - 8 * (i : Int) by dsimp [sNew]; omega]
            obtain ⟨hoff, hal, _, _, hstk, hram, hdom⟩ :=
              slotWord_addr_props hadm hrel.fpAligned hfpB hsNewIn i hi
            have hd := regions_disjoint
            exact ⟨hoff, hal, by simp only [heapStart] at hd; omega, hram, fun b hb => hok2.memDomain_eq ▸ hdom b hb⟩)
          (by
            intro i j hi hj hij bi bj hbi hbj
            have hfp2 : st2.regs R_FP = st.regs R_FP := hfp1
            rw [hfp2, show slotOff + (-8) * (i : Int) = sNew.fpOffset - 8 * (i : Int) by dsimp [sNew]; omega,
              show slotOff + (-8) * (j : Int) = sNew.fpOffset - 8 * (j : Int) by dsimp [sNew]; omega]
            exact slot_byte_ne_of_off_ne hfpB hsNewIn hsNewIn hi hj (by omega) hbi hbj)
      have hloc1_fp : LocalEnvRel env (st.regs R_FP) fw aw panSt.locals st1.mem := by
        have hl := hrel1.locals; rwa [hfp1] at hl
      obtain ⟨hcode3, hord3, hglobs3, hloc3, habove3, hwsFp3, hwsRa3, hcall3, hpresEnv13⟩ :=
        mem_write_new_slot_preserves hadm hfw256 hfpB hrel1.codeLoaded hrel1.ordMem hrel1.globs
          hloc1_fp habove hsf1 hsr1 hflat hfit hshRv
          (fun i hi => by
            have hw := hwritten i (by omega)
            have hfp2 : st2.regs R_FP = st.regs R_FP := hfp1
            rw [hfp2] at hw
            change wordStoredAt mem3 _ (st1.regs (R_RET0 + i)) at hw
            rwa [hret1 i hi] at hw)
          (fun a ha => by
            apply hother a; intro i hi b hb
            have hfp2 : st2.regs R_FP = st.regs R_FP := hfp1
            rw [hfp2]; exact ha i hi b hb)
      let st3 := updPc (BitVec.ofNat 64 (pcJmpEpi + 4 + 4 * w)) { st2 with mem := mem3 }
      have hrel3 : StateRel L decls K env' fw aw 0
          (setVarHOLFinite x rv { calleeOutSt with locals := panSt.locals }) st3 :=
        ⟨⟨hok2.memDomain_eq, hok2.lr_eq, hok2.be_eq, hok2.align_eq, hok2.not_failed⟩,
          hcode3, hrel1.regBase, hrel1.regGp, hrel1.fpAligned, hrel1.fpBounds, hrel1.spEq,
          hord3, hglobs3, by simp only [st3, st2, updPc, hfp1]; exact hloc3, hrel1.declsOk⟩
      have hrun03 : AsmRun (mkSubmission decls K) st panSt.ffi (callSteps + 4 + w) st3 calleeOutSt.ffi :=
        (AsmRun.trans (AsmRun.trans hrun1 hrunJOk) hrunSt).weaken (by omega)
      have hcall03 := callerStackPreserved_trans hcall1 hcall3
      have hpresEnv03 : ∀ s ∈ env, ∀ j : Nat, j < shapeWords s.shape → ∀ b : Nat, b < 8 →
          st3.mem (st.regs R_FP + BitVec.ofInt 64 (s.fpOffset - 8 * (j : Int)) + BitVec.ofNat 64 b) =
          st.mem (st.regs R_FP + BitVec.ofInt 64 (s.fpOffset - 8 * (j : Int)) + BitVec.ofNat 64 b) := by
        intro s hs j hj b hb
        rw [show st3.mem _ = mem3 _ from rfl, hpresEnv13 s hs j hj b hb]
        by_cases hact : env.lookup s.name = some s
        · -- Active slot: `st1.mem` agrees with `st.mem`? Wait: `hrel1.locals` has `panSt.locals`!
          -- Better: active slot values match `panSt.locals` in both `st` and `st1`, AND for `localEnvRel_restore_after_dec`
          -- we only need `hpresEnv03` on slots of `env` (active OR shadowed)!
          -- Wait: `hrel1.locals` has `wordsStoredDown st1.mem ... (flattenWords v)` where `panSt.locals.lookup s.name = some v`!
          -- Since `hrel.locals` ALSO has `wordsStoredDown st.mem ... (flattenWords v)` for the SAME `v`, they agree byte-for-byte!
          obtain ⟨v1, hv1, hsh1, hws1⟩ := hloc1_fp.2.2 s.name s hact
          obtain ⟨v0, hv0, _, hws0⟩ := hrel.locals.2.2 s.name s hact
          rw [hv0] at hv1; simp only [Option.some.injEq] at hv1; subst hv1
          have hlenV : (flattenWords v0).length = shapeWords s.shape := by
            rw [flattenWords_length_eq_shapeWords v0 (by rw [hsh1]; exact (hrel.locals.1 s hs).1), hsh1]
          have hw1 := hws1 j (by omega) b hb
          have hw0 := hws0 j (by omega) b hb
          rw [← fp_add_ofInt_sub] at hw1 hw0
          exact hw1.trans hw0.symm
        · exact hshad1 s hs hact j hj b hb
      have hC := hpostCont rv rfl st3 hrel3 habove3
        (by simp only [st3, updPc, pcJmpEpi, pcAfter, hbStore, Nat.add_assoc]) hfp1 hwsFp3 hwsRa3
      have hfp3 : st3.regs R_FP = st.regs R_FP := hfp1
      cases contRes with
      | none =>
        obtain ⟨st4, hrunC, hrel4, hpc4, hfp4, hsf4, hsr4, hcall4, hshad4⟩ := hC
        rw [hfp3] at hfp4 hsf4 hsr4 hcall4 hshad4
        have hloc4_fp : LocalEnvRel env' (st.regs R_FP) fw aw contOutSt.locals st4.mem := by
          have hl := hrel4.locals; rwa [hfp4] at hl
        obtain ⟨hlocRestored, hshad04⟩ :=
          localEnvRel_restore_after_dec habove hrel.locals hpresEnv03 hloc4_fp hshad4
        have hrelRestored : StateRel L decls K env fw aw 0
            { contOutSt with locals := HolFiniteMapExact.resVarEq contOutSt.locals (x, panSt.locals.lookup x) } st4 :=
          ⟨hrel4.okBase, hrel4.codeLoaded, hrel4.regBase, hrel4.regGp, hrel4.fpAligned, hrel4.fpBounds,
            hrel4.spEq, hrel4.ordMem, hrel4.globs, by rw [hfp4]; exact hlocRestored, hrel4.declsOk⟩
        refine ⟨st4, AsmRun.trans hrun03 hrunC, hrelRestored, ?_, hfp4, hsf4, hsr4,
          callerStackPreserved_trans hcall03 hcall4, hshad04⟩
        simp only [stmtBytes, hlookFn]
        rw [hpc4]; congr 1
        dsimp only [pcJmpEpi, pcAfter, slotOff, w] at hbStore ⊢; omega
      | some cr =>
        cases cr with
        | «break» =>
          obtain ⟨bpc, hbpc', st4, hrunC, hrel4, hpc4, hfp4, hsf4, hsr4, hcall4, hshad4⟩ := hC
          rw [hfp3] at hfp4 hsf4 hsr4 hcall4 hshad4
          have hloc4_fp : LocalEnvRel env' (st.regs R_FP) fw aw contOutSt.locals st4.mem := by
            have hl := hrel4.locals; rwa [hfp4] at hl
          obtain ⟨hlocRestored, hshad04⟩ :=
            localEnvRel_restore_after_dec habove hrel.locals hpresEnv03 hloc4_fp hshad4
          have hrelRestored : StateRel L decls K env fw aw 0
              { contOutSt with locals := HolFiniteMapExact.resVarEq contOutSt.locals (x, panSt.locals.lookup x) } st4 :=
            ⟨hrel4.okBase, hrel4.codeLoaded, hrel4.regBase, hrel4.regGp, hrel4.fpAligned, hrel4.fpBounds,
              hrel4.spEq, hrel4.ordMem, hrel4.globs, by rw [hfp4]; exact hlocRestored, hrel4.declsOk⟩
          exact ⟨bpc, hbpc', st4, AsmRun.trans hrun03 hrunC, hrelRestored, hpc4, hfp4, hsf4, hsr4,
            callerStackPreserved_trans hcall03 hcall4, hshad04⟩
        | returned rv' =>
          have hC' := stmtPost_early_transfer (env1 := env') (env2 := env) (nextSlot1 := nextSlot + w)
            (nextSlot2 := nextSlot) (fw := fw) (aw := aw)
            (curPc1 := pcJmpEpi + 4 + progBytesLen (emitStoreRetRegs R_FP slotOff (-8) w)) (curPc2 := curPc)
            (breakPc1 := breakPc) (breakPc2 := breakPc) (p1 := cont) (p2 := .decCall x sh fname args cont)
            (res := some (.returned rv'))
            (panSt2 := { contOutSt with locals := HolFiniteMapExact.resVarEq contOutSt.locals (x, panSt.locals.lookup x) })
            (by simp) (by simp) rfl rfl rfl id hC
          exact stmtPost_prefix_run hrun03 hfp1 hcall03
            (fun s hs _ j hj b hb => hpresEnv03 s hs j hj b hb) hC'
        | exception eid' ev' =>
          have hC' := stmtPost_early_transfer (env1 := env') (env2 := env) (nextSlot1 := nextSlot + w)
            (nextSlot2 := nextSlot) (fw := fw) (aw := aw)
            (curPc1 := pcJmpEpi + 4 + progBytesLen (emitStoreRetRegs R_FP slotOff (-8) w)) (curPc2 := curPc)
            (breakPc1 := breakPc) (breakPc2 := breakPc) (p1 := cont) (p2 := .decCall x sh fname args cont)
            (res := some (.exception eid' ev'))
            (panSt2 := { contOutSt with locals := HolFiniteMapExact.resVarEq contOutSt.locals (x, panSt.locals.lookup x) })
            (by simp) (by simp) rfl rfl rfl id hC
          exact stmtPost_prefix_run hrun03 hfp1 hcall03
            (fun s hs _ j hj b hb => hpresEnv03 s hs j hj b hb) hC'
        | finalFfi ev' => exact AsmRun.transHalt hrun03 hC
        | «continue» | error | timeOut => exact hC

end InitECandidate.Solver.PanDirect
