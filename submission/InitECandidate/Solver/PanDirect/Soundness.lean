import InitECandidate.Solver.PanDirect.StmtCorrect
import InitE.Challenge

/-!
# End-to-End Direct-ROM Soundness (`Soundness.lean`)

Connects `programCheck`, `Bootstrap`, `ProgramCheck`, and `StmtCorrect` to produce
`InitE.Certificate` for `mkSubmission decls (.finite (bootSteps + M * Bsrc))`.
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.PanSemStateFiniteExact Flapjack.Basis.Pure.MlString
open Flapjack.Pancake.PanLang
open Flapjack.Compiler.Encoders.Asm
open Flapjack.Compiler.Encoders.AsmSem
open Flapjack.Compiler.Encoders.RiscV.Target
open Flapjack.Compiler.Backend.LabToTarget

set_option autoImplicit false
set_option linter.style.haveILetI false

/-- Constant bootstrap + call/return + halt step overhead (`progStepsLen bootstrapPrefix + 6`). -/
def bootSteps : Nat := progStepsLen bootstrapPrefix + 6

/-! ## 1. Declaration initialization (`decsStcnamesHOLExact` and `evaluateDeclsHOLFinite`) -/

theorem decsStcnames_eq_nil_of_declKindOk (decls : List (DeclHOL 64))
    (hkind : decls.all declKindOk = true) :
    decsStcnamesHOLExact [] decls = some [] := by
  induction decls with
  | nil => rfl
  | cons d ds ih =>
    simp only [List.all_cons, Bool.and_eq_true] at hkind
    cases d with
    | name _ _ => simp [declKindOk] at hkind
    | decl _ _ _ | function _ | exnDecl _ _ =>
      simpa only [decsStcnamesHOLExact] using ih hkind.2

private theorem evaluateDecls_inv {σ : Type}
    (decls : List (DeclHOL 64))
    (st st' : PanSemStateFiniteExact 64 σ)
    [DecidablePred st.memaddrs]
    (hkind : decls.all declKindOk = true)
    (heval : evaluateDeclsHOLFinite st decls = some st') :
    st'.structs = st.structs ∧
    st'.memaddrs = st.memaddrs ∧
    st'.shMemaddrs = st.shMemaddrs ∧
    st'.be = st.be ∧
    st'.baseAddr = st.baseAddr ∧
    st'.topAddr = st.topAddr ∧
    st'.memory = st.memory ∧
    st'.ffi = st.ffi ∧
    st'.locals = st.locals ∧
    (∀ g, st'.globals.lookup g =
      if g ∈ extractGlobals decls then some (.val (.word 0)) else st.globals.lookup g) ∧
    (∀ name params body retSh,
      st'.code.lookup name = some (params, body, retSh) →
      (name, params, body, retSh) ∈ extractFunctions decls ∨
        st.code.lookup name = some (params, body, retSh)) ∧
    (∀ eid sh,
      st'.eshapes.lookup eid = some sh →
      (eid ∈ extractExns decls ∧ sh = .one) ∨ st.eshapes.lookup eid = some sh) := by
  induction decls generalizing st with
  | nil =>
    simp only [evaluateDeclsHOLFinite, Option.some.injEq] at heval; subst heval
    exact ⟨rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl,
      fun g => by simp [extractGlobals],
      fun _ _ _ _ h => Or.inr h,
      fun _ _ h => Or.inr h⟩
  | cons d ds ih =>
    simp only [List.all_cons, Bool.and_eq_true] at hkind
    obtain ⟨hd, hds⟩ := hkind
    cases d with
    | name _ _ => simp [declKindOk] at hd
    | decl sh g e =>
      simp only [declKindOk, Bool.and_eq_true, decide_eq_true_eq] at hd
      obtain ⟨rfl, he0⟩ := hd
      cases e with
      | const w =>
        simp only [beq_iff_eq] at he0; subst he0
        simp only [evaluateDeclsHOLFinite] at heval
        letI : DecidablePred (emptyLocalsHOLFinite st).memaddrs := ‹_›
        have hval : evalHOLFinite (emptyLocalsHOLFinite st) (.const (0 : BitVec 64)) = some (ValueHOL.val (.word 0)) := rfl
        have hsh : shapeEqHOL .one (shapeOfHOLExact (.val (.word (0 : BitVec 64)))) = true := by
          simp [shapeEqHOL, shapeOfHOLExact]
        rw [hval] at heval; dsimp only at heval
        rw [hsh] at heval; simp only [↓reduceIte] at heval
        letI : DecidablePred (setGlobalHOLFinite g (.val (.word 0)) st).memaddrs := ‹_›
        obtain ⟨h1, h2, h3, h4, h5, h6, h7, h8, h9, hgl, hcd, hes⟩ := ih (setGlobalHOLFinite g (.val (.word 0)) st) hds heval
        refine ⟨h1, h2, h3, h4, h5, h6, h7, h8, h9, fun x => ?_, hcd, hes⟩
        rw [hgl x]
        simp only [extractGlobals, List.mem_cons]
        by_cases hmem : x ∈ extractGlobals ds
        · simp [hmem]
        · rw [if_neg hmem]
          change (st.globals.update (g, .val (.word 0))).lookup x = _
          rw [HolFiniteMapExact.lookup_update_pointwise]
          by_cases hxg : x = g <;> simp [hxg, hmem]
      | _ => simp at he0
    | function fi =>
      simp only [evaluateDeclsHOLFinite] at heval
      split_ifs at heval with hwf
      let st1 : PanSemStateFiniteExact 64 σ :=
        { st with code := st.code.update (fi.name, (fi.params, fi.body, fi.returnShape)) }
      obtain ⟨h1, h2, h3, h4, h5, h6, h7, h8, h9, hgl, hcd, hes⟩ := ih st1 hds heval
      refine ⟨h1, h2, h3, h4, h5, h6, h7, h8, h9, hgl, fun name params body retSh hlu => ?_, hes⟩
      rcases hcd name params body retSh hlu with hm | h1lu
      · exact Or.inl (by simp [extractFunctions, hm])
      · change (st.code.update (fi.name, (fi.params, fi.body, fi.returnShape))).lookup name = _ at h1lu
        rw [HolFiniteMapExact.lookup_update_pointwise] at h1lu
        dsimp only at h1lu
        by_cases hnm : name = fi.name
        · subst hnm; simp only [↓reduceIte, Option.some.injEq, Prod.mk.injEq] at h1lu
          obtain ⟨rfl, rfl, rfl⟩ := h1lu
          exact Or.inl (by simp [extractFunctions])
        · rw [if_neg hnm] at h1lu; exact Or.inr h1lu
    | exnDecl eid sh =>
      simp only [declKindOk, decide_eq_true_eq] at hd; subst hd
      simp only [evaluateDeclsHOLFinite] at heval
      split_ifs at heval with hwf
      let st1 : PanSemStateFiniteExact 64 σ := { st with eshapes := st.eshapes.update (eid, .one) }
      obtain ⟨h1, h2, h3, h4, h5, h6, h7, h8, h9, hgl, hcd, hes⟩ := ih st1 hds heval
      refine ⟨h1, h2, h3, h4, h5, h6, h7, h8, h9, hgl, hcd, fun x s hlu => ?_⟩
      rcases hes x s hlu with ⟨hm, rfl⟩ | h1lu
      · exact Or.inl ⟨by simp [extractExns, hm], rfl⟩
      · change (st.eshapes.update (eid, .one)).lookup x = _ at h1lu
        rw [HolFiniteMapExact.lookup_update_pointwise] at h1lu
        dsimp only at h1lu
        by_cases hxe : x = eid
        · subst hxe; simp only [↓reduceIte, Option.some.injEq] at h1lu; subst h1lu
          exact Or.inl ⟨by simp [extractExns], rfl⟩
        · rw [if_neg hxe] at h1lu; exact Or.inr h1lu

private theorem listIdxOf_isSome_of_mem {α : Type} [DecidableEq α] {x : α} {xs : List α}
    (h : x ∈ xs) : (listIdxOf x xs).isSome = true := by
  induction xs with
  | nil => cases h
  | cons y rest ih =>
    simp only [listIdxOf]
    by_cases hxy : x = y
    · simp [hxy]
    · rw [if_neg hxy]
      simp only [List.mem_cons] at h
      have h' := ih (h.resolve_left hxy)
      cases hli : listIdxOf x rest <;> simp [hli] at h' ⊢

private theorem mem_extractFunctions_exists_decl {decls : List (DeclHOL 64)}
    {name : MlS} {params : List (MlS × ShapeHOL)} {body : ProgHOL 64} {retSh : ShapeHOL}
    (hm : (name, params, body, retSh) ∈ extractFunctions decls) :
    ∃ fi : FunDeclHOL 64, .function fi ∈ decls ∧
      fi.name = name ∧ fi.params = params ∧ fi.body = body ∧ fi.returnShape = retSh := by
  induction decls with
  | nil => simp [extractFunctions] at hm
  | cons d ds ih =>
    cases d with
    | function fi =>
      simp only [extractFunctions, List.mem_cons, Prod.mk.injEq] at hm
      rcases hm with ⟨ha, hb, hc, hd⟩ | hr
      · exact ⟨fi, by simp, ha.symm, hb.symm, hc.symm, hd.symm⟩
      · obtain ⟨fi', h1', h2', h3', h4', h5'⟩ := ih hr
        exact ⟨fi', by simp [h1'], h2', h3', h4', h5'⟩
    | _ =>
      obtain ⟨fi', h1', h2', h3', h4', h5'⟩ := ih hm
      exact ⟨fi', by simp [h1'], h2', h3', h4', h5'⟩

theorem evaluateDecls_state_props (decls : List (DeclHOL 64)) (budget : MlS → Nat) (M : Nat)
    (hchk : programCheck decls budget M = true)
    (input : Guest.InputBlob) (s0 : PanSemStateFiniteExact 64 Guest.HostMemory)
    [DecidablePred (sourceInitialState input).memaddrs]
    (heval : evaluateDeclsHOLFinite (sourceInitialState input) decls = some s0) :
    s0.memory = sourceMemory ∧
    s0.ffi = sourceFfi input ∧
    s0.locals = HolFiniteMapExact.empty ∧
    DeclsLoaded (buildLayout decls) decls s0 ∧
    (∀ (i : Nat) (g : MlS), (buildLayout decls).globals[i]? = some g →
      s0.globals.lookup g = some (.val (.word 0))) := by
  have hchk0 := hchk
  simp only [programCheck, Bool.and_eq_true] at hchk0
  have hkind : decls.all declKindOk = true := hchk0.1.1.1.1.1.1.1.1.1
  obtain ⟨h1, h2, h3, h4, h5, h6, h7, h8, h9, hgl, hcd, hes⟩ :=
    evaluateDecls_inv decls (sourceInitialState input) s0 hkind heval
  have hLglobs : (buildLayout decls).globals = extractGlobals decls := rfl
  have hLexns : (buildLayout decls).exns = extractExns decls := rfl
  refine ⟨h7, h8, h9, ⟨h1, h2, h3, h4, h5, h6, ?_, ?_⟩, ?_⟩
  · intro name params body retSh hlu
    rcases hcd name params body retSh hlu with hm | hempty
    · obtain ⟨fi, hfiMem, rfl, rfl, rfl, rfl⟩ := mem_extractFunctions_exists_decl hm
      have hadm := programCheck_admitted decls budget M (.finite 0) hchk
      have hpcl0 := initialMemory_programCodeLoaded decls (.finite 0) hadm input
      obtain ⟨m, hml, hmp, hmr, hmf, _, _, _, _, _, _⟩ :=
        codeAt_compileFunction_of_programCheck decls budget M hchk _ _ hpcl0 fi hfiMem
      exact ⟨m, hml, hmp, hmr, hmf, codeAt_nil _ _ _, hm⟩
    · simp [sourceInitialState, HolFiniteMapExact.empty] at hempty
  · intro eid sh hlu
    rcases hes eid sh hlu with ⟨hm, rfl⟩ | hempty
    · refine ⟨rfl, ?_⟩
      unfold ProgLayout.exnId
      rw [hLexns]
      have his := listIdxOf_isSome_of_mem hm
      cases hli : listIdxOf eid (extractExns decls) <;> simp [hli] at his ⊢
    · simp [sourceInitialState, HolFiniteMapExact.empty] at hempty
  · intro i g hget
    rw [hgl g]
    have hmem : g ∈ extractGlobals decls := by
      rw [← hLglobs]; exact List.mem_of_getElem? hget
    rw [if_pos hmem]

/-! ## 2. Running `main` from bootstrap to halt (`exec_program_main`) -/

theorem exec_program_main (decls : List (DeclHOL 64)) (budget : MlS → Nat) (M : Nat) (K : NatE)
    (hchk : programCheck decls budget M = true)
    (input : Guest.InputBlob) (s0 : PanSemStateFiniteExact 64 Guest.HostMemory)
    [DecidablePred (sourceInitialState input).memaddrs]
    (hinit : evaluateDeclsHOLFinite (sourceInitialState input) decls = some s0)
    (k : Nat) (r : Option (PanSemResultExact 64)) (t : PanSemStateFiniteExact 64 Guest.HostMemory)
    (outcome : HolOutcome)
    (heval : evaluateHOLFiniteState { s0 with clock := k } (.call none (ofString "main") []) = (r, t))
    (hout : (∃ ev, r = some (.finalFfi ev) ∧ outcome = .ffiOutcome ev) ∨
            (∃ v, r = some (.returned v) ∧ outcome = .success)) :
    k ≥ t.clock ∧
    AsmHalt (mkSubmission decls K) (initialAsmState decls K input) (sourceFfi input)
      (bootSteps + M * (k - t.clock)) outcome t.ffi := by
  have hadm := programCheck_admitted decls budget M K hchk
  obtain ⟨hmem0, hffi0, hloc0, hdecls0, hglobs0⟩ :=
    evaluateDecls_state_props decls budget M hchk input s0 hinit
  set L := buildLayout decls
  have hchk0 := hchk
  simp only [programCheck, Bool.and_eq_true, decide_eq_true_eq, List.all_eq_true] at hchk0
  have hglLen : L.globals.length ≤ globalsWords := hchk0.1.1.1.1.1.1.1.2
  have hglNd : L.globals.Nodup := (noDupBool_iff_nodup _).mp hchk0.1.1.1.1.1.1.1.1.2
  -- Unpack `evaluateHOLFiniteState { s0 with clock := k } (.call none (ofString "main") []) = (r, t)`
  have hnoErr : r ≠ some .error := by
    rcases hout with ⟨_, rfl, _⟩ | ⟨_, rfl, _⟩ <;> simp
  have hnoTo : r ≠ some .timeOut := by
    rcases hout with ⟨_, rfl, _⟩ | ⟨_, rfl, _⟩ <;> simp
  rw [evaluateHOLFiniteState_eq_evaluate_def] at heval
  dsimp only at heval
  have hevalNil : evalListHOLFinite { s0 with clock := k }
      (h := fun a => Classical.propDecidable (s0.memaddrs a)) [] = some [] := rfl
  rw [hevalNil] at heval; dsimp only at heval
  cases hlc : lookupCodeHOLFinite s0.code.lookup (ofString "main") [] with
  | none => simp [hlc] at heval; exact absurd heval.1.symm hnoErr
  | some triple =>
    rcases triple with ⟨mainBody, mainLocals, mainRetSh⟩
    simp only [hlc] at heval
    by_cases hk0 : k = 0
    · rw [if_pos hk0] at heval; simp only [Prod.mk.injEq] at heval; exact absurd heval.1.symm hnoTo
    · rw [if_neg hk0] at heval
      -- Extract `main` function metadata from `lookupCodeHOLFinite` + `DeclsLoaded`
      have hmainCode : ∃ params, s0.code.lookup (ofString "main") = some (params, mainBody, mainRetSh) ∧
          params = [] := by
        unfold lookupCodeHOLFinite at hlc; split at hlc
        · cases hlc
        · rename_i b' cl' rs' hlc'; simp only [Option.some.injEq, Prod.mk.injEq] at hlc
          obtain ⟨rfl, _, rfl⟩ := hlc
          unfold lookupCodeHOLExact at hlc'; cases hf : s0.code.lookup (ofString "main") with
          | none => simp [hf] at hlc'
          | some tr =>
            rcases tr with ⟨ps, bd, rs⟩; simp only [hf] at hlc'; split_ifs at hlc' with hc
            simp only [Option.some.injEq, Prod.mk.injEq] at hlc'
            obtain ⟨rfl, _, rfl⟩ := hlc'
            have hnil : ps = [] := List.eq_nil_of_length_eq_zero hc.2.1
            exact ⟨ps, rfl, hnil⟩
      obtain ⟨mainParams, hmainCodeLu, hmainParamsNil⟩ := hmainCode
      subst hmainParamsNil
      obtain ⟨mainMeta, hmainLook, hmainMP, hmainMR, hmainMFw, _, hmainExt⟩ :=
        hdecls0.2.2.2.2.2.2.1 (ofString "main") [] mainBody mainRetSh hmainCodeLu
      have hmainBud : budget (ofString "main") ≤ stackSize / 8 := by
        have hm := hchk0.1.1.1.2
        rw [hmainLook] at hm; simp only [Bool.and_eq_true, decide_eq_true_eq] at hm; exact hm.2
      obtain ⟨fiMain, hfiMem, hfiName, hfiParams, hfiBody, hfiRet⟩ := mem_extractFunctions_exists_decl hmainExt
      have hfcMain := hchk0.1.1.2 (.function fiMain) hfiMem
      simp only [fnCheck, Bool.and_eq_true, decide_eq_true_eq] at hfcMain
      rw [hfiName, hfiParams, hfiBody] at hfcMain
      obtain ⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨_, _⟩, hwfMain⟩, hfwMain256⟩, _⟩, _⟩, hbb1M⟩, hstrM⟩, hwhM⟩, hbudGe⟩, hstkMain⟩ := hfcMain
      -- Unpack `evaluateHOLFiniteState (callEntryStateHOLFinite { s0 with clock := k } mainLocals) mainBody`
      cases hmb : evaluateHOLFiniteState (callEntryStateHOLFinite { s0 with clock := k } mainLocals) mainBody with
      | mk mbRes mbSt =>
        rw [hmb] at heval
        have hclkB : mbSt.clock ≤ k - 1 :=
          evaluateHOLFiniteState_clock_le_result (callEntryStateHOLFinite { s0 with clock := k } mainLocals) mainBody mbRes mbSt hmb
        -- Step 1: Execute `bootstrapPrefix`
        obtain ⟨stB, hrunBoot, hokB, hpcB, hbaseB, hgpB, hspB, hexnB, hordB, hglZeroB, hpclB⟩ :=
          exec_bootstrapPrefix decls K hadm input (sourceFfi input)
        -- Step 2: Execute `emitCall pcCall mainMeta.entryPc` from `bootstrapCore`
        have hmainPcEq : ((L.lookupFn (ofString "main")).map FnMeta.entryPc).getD L.codeStartPc = mainMeta.entryPc := by
          rw [hmainLook]; rfl
        have hcoreLoaded : CodeLoadedAt decls initialPc (bootstrapCore mainMeta.entryPc) := by
          intro mem dom hpcl; have h := hpcl.1; rwa [hmainPcEq] at h
        unfold bootstrapCore at hcoreLoaded
        dsimp only at hcoreLoaded
        have hcoreA := hcoreLoaded
        rw [codeLoadedAt_append, codeLoadedAt_append, codeLoadedAt_append] at hcoreA
        have hcCall0 := hcoreA.1.1.2
        have hcZ := hcoreA.1.2
        rw [progBytesLen_append, emitCall_bytes] at hcZ
        have hcJ := hcoreA.2
        rw [progBytesLen_append, progBytesLen_append, emitCall_bytes] at hcJ
        have hprefLt := bootstrapPrefix_bytes_lt
        have hpref4 : progBytesLen bootstrapPrefix % 4 = 0 := by
          have h4 := progBytesLen_eq_four_mul_steps bootstrapPrefix; omega
        generalize hbp : progBytesLen bootstrapPrefix = bp at hpcB hcCall0 hcZ hcJ hprefLt hpref4
        set pcCall := initialPc + bp
        have hcCall : CodeLoadedAt decls pcCall (emitCall pcCall mainMeta.entryPc) := hcCall0
        have hcHaltLoaded : CodeLoadedAt decls (pcCall + 8)
            ([.inst (.const R_A0 0)] ++ emitJump (pcCall + 8 + 4) (bootstrapAnchorPc - ffiOffset)) := by
          have hzeroB : progBytesLen [.inst (.const R_A0 0)] = 4 := by decide
          rw [show initialPc + (bp + 8) = pcCall + 8 by dsimp only [pcCall]; omega] at hcZ
          rw [hzeroB] at hcJ
          rw [show initialPc + (bp + 8 + 4) = pcCall + 8 + progBytesLen [.inst (.const R_A0 0)] by
            rw [hzeroB]; dsimp only [pcCall]; omega] at hcJ
          exact codeLoadedAt_append.mpr ⟨hcZ, hcJ⟩
        have hpcCall4 : pcCall % 4 = 0 := by
          dsimp only [pcCall]; simp only [initialPc]; omega
        have hcodeFn : ∀ mem dom, ProgramCodeLoaded decls mem dom →
            mainMeta.entryPc % 4 = 0 ∧ bootstrapAnchorPc + 24 ≤ mainMeta.entryPc ∧
            mainMeta.entryPc + prologueBytes (countFrameWords 0 mainBody) +
              fnBodyBytes L [] mainBody + epilogueBytes ≤ initialPc + codeSizeLimit ∧
            PcExecRange mainMeta.entryPc (prologueBytes (countFrameWords 0 mainBody) +
              fnBodyBytes L [] mainBody + epilogueBytes) ∧
            CodeAt mem dom mainMeta.entryPc (compileFunction L mainMeta.entryPc [] mainBody) := by
          intro mem dom hpcl
          obtain ⟨m, hml, _, _, hmFw, hmBb, hm4, hmlo, hmhi, hmrg, hmcd⟩ :=
            codeAt_compileFunction_of_programCheck decls budget M hchk mem dom hpcl fiMain hfiMem
          rw [hfiName] at hml
          have hmeq : m = mainMeta := by rw [hml] at hmainLook; exact Option.some.inj hmainLook
          subst hmeq
          rw [hmFw, hmBb, hfiParams, hfiBody] at hmhi hmrg
          rw [hfiParams, hfiBody] at hmcd
          exact ⟨hm4, hmlo, by dsimp only [L]; omega, by dsimp only [L]; exact hmrg, hmcd⟩
        obtain ⟨hm4, hmlo, hmhi, hmrg, _⟩ := hcodeFn stB.mem stB.memDomain hpclB
        have hmainFnLoaded : CodeLoadedAt decls mainMeta.entryPc (compileFunction L mainMeta.entryPc [] mainBody) :=
          fun mem dom hpcl => (hcodeFn mem dom hpcl).2.2.2.2
        unfold compileFunction at hmainFnLoaded
        rw [codeLoadedAt_append, codeLoadedAt_append] at hmainFnLoaded
        obtain ⟨⟨hcPro, hcBody⟩, hcEpi⟩ := hmainFnLoaded
        set mainFw := countFrameWords 0 mainBody
        set bodyPc := mainMeta.entryPc + prologueBytes mainFw
        set epiPc := bodyPc + fnBodyBytes L [] mainBody
        have hproB : progBytesLen (emitPrologue mainFw) = prologueBytes mainFw := prologueBytes_eq mainFw
        rw [hproB] at hcBody
        have hbodyB : progBytesLen (compileFnBody L [] bodyPc epiPc mainBody) = fnBodyBytes L [] mainBody :=
          compileFnBody_bytesLen L [] bodyPc epiPc mainBody hwfMain
            (by simp only [initialPc, codeSizeLimit] at hmhi; omega)
            (by simp only [initialPc, codeSizeLimit] at hmhi; omega) (Nat.le_refl _)
            (by dsimp only [epiPc, bodyPc, L]; omega)
        rw [progBytesLen_append, hproB, hbodyB] at hcEpi
        rw [show mainMeta.entryPc + (prologueBytes mainFw + fnBodyBytes L [] mainBody) = epiPc by
          dsimp only [epiPc, bodyPc]; omega] at hcEpi
        have hrangeCall : PcExecRange pcCall 8 := Or.inl ⟨by dsimp only [pcCall]; omega, by
          dsimp only [pcCall]; simp only [bootstrapAnchorPc, initialPc, ffiOffset] at hprefLt ⊢; omega⟩
        have hoffCall : asmJumpOffsetOkExact riscvConfig
            (BitVec.ofNat 64 mainMeta.entryPc - BitVec.ofNat 64 pcCall) = true := by
          apply asmJumpOffsetOk_of_diff
            (by dsimp only [pcCall]; simp only [initialPc, bootstrapAnchorPc] at hprefLt ⊢; omega)
            (by simp only [initialPc, codeSizeLimit] at hmhi; omega) hpcCall4 hm4
            (Or.inl ⟨by dsimp only [pcCall]; simp only [bootstrapAnchorPc, initialPc] at hprefLt hmlo ⊢; omega,
                     by dsimp only [pcCall]; simp only [bootstrapAnchorPc, initialPc, codeSizeLimit] at hprefLt hmlo hmhi ⊢; omega⟩)
        obtain ⟨retPc, hretPcCases, hrunCall, hretStep⟩ :=
          exec_emitCall decls K stB (sourceFfi input) pcCall mainMeta.entryPc hokB hpcB
            (hcCall _ _ hpclB) hrangeCall hoffCall
        let stCall := updPc (BitVec.ofNat 64 mainMeta.entryPc) (updReg R_RA (BitVec.ofNat 64 retPc) stB)
        have hokCall : AsmOkBase (mkSubmission decls K) stCall :=
          ⟨hokB.memDomain_eq, hokB.lr_eq, hokB.be_eq, hokB.align_eq, hokB.not_failed⟩
        -- Step 3: Execute `emitPrologue mainFw`
        have hspCallEq : stCall.regs R_SP = BitVec.ofNat 64 ramEnd := by
          simp [stCall, updPc, updReg, show R_SP ≠ R_RA by decide, hspB]
        have hspCallOk : StackOk (stCall.regs R_SP) (2 + mainFw) := by
          rw [hspCallEq]
          refine ⟨by decide, ?_, by decide⟩
          have hst : stackStart + stackSize = ramEnd := by decide
          rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by decide : ramEnd < 2 ^ 64)]
          omega
        obtain ⟨stPro, hrunPro, hokPro, hpcPro, _hmemPro, hfpPro, hspPro, hregsPro, hwsProFp, hwsProRa, hpresProMem⟩ :=
          exec_prologue decls K hadm stCall (sourceFfi input) mainMeta.entryPc mainFw hokCall rfl
            (hcPro _ _ hpclB) (pcExecRange_sub hmrg (Nat.le_refl _) (by omega)) hfwMain256 hspCallOk
        have hfpProEq : stPro.regs R_FP = BitVec.ofNat 64 (ramEnd - 16) := by
          rw [hfpPro, hspCallEq]; decide
        have hfpPro_toNat : (stPro.regs R_FP).toNat = ramEnd - 16 := by
          rw [hfpProEq]; decide
        have hpresLtStack : ∀ a : BitVec 64, a.toNat < stackStart → stPro.mem a = stB.mem a := by
          intro a ha
          apply hpresProMem a (Or.inl ?_)
          rw [← hfpPro, hfpPro_toNat]
          simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at ha ⊢; omega
        have hcodePro : ProgramCodeLoaded decls stPro.mem stPro.memDomain := by
          rw [hokPro.memDomain_eq, ← hokB.memDomain_eq]
          apply programCodeLoaded_preserved_by_ram_write hadm hpclB
          intro a ha; apply hpresLtStack; have hd := regions_disjoint; simp only [heapStart] at hd; omega
        have hordPro : OrdinaryMemRel sourceMemory stPro.mem := by
          intro a ha
          have h1 := hordB a ha
          cases hm : sourceMemory a with
          | word w =>
            rw [hm] at h1; apply wordStoredAt_congr h1; intro b hb; apply hpresLtStack
            have hdom := (ordinaryDomain_iff a).mp ha; unfold inOrdinaryBytes at hdom
            have hhe8 : heapEnd % 8 = 0 := by decide
            have hd := regions_disjoint
            rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
              Nat.mod_eq_of_lt (by simp only [heapStart] at hd; omega : a.toNat + b < 2 ^ 64)]
            simp only [heapStart] at hd; omega
        have hglobsPro : GlobalsRel L s0.globals stPro.mem := by
          refine ⟨hglLen, hglNd, fun i g hget => ?_⟩
          have hilt : i < globalsWords := by have := (List.getElem?_eq_some_iff.mp hget).1; omega
          refine ⟨0, hglobs0 i g hget, wordStoredAt_congr (hglZeroB i hilt) fun b hb => ?_⟩
          apply hpresLtStack
          have hlt2 : heapEnd + 8 * i + b < stackStart := by
            simp only [heapEnd, stackStart, ramEnd, ramStart, ramSize, stackSize, globalsWords] at hilt ⊢; omega
          rw [BitVec.toNat_add, BitVec.toNat_ofNat, BitVec.toNat_ofNat,
            Nat.mod_eq_of_lt (by simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hlt2; omega : heapEnd + 8 * i < 2 ^ 64),
            Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
            Nat.mod_eq_of_lt (by simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hlt2; omega)]
          exact hlt2
        have hrelPro : StateRel L decls K [] mainFw 0 0
            (callEntryStateHOLFinite { s0 with clock := k } mainLocals) stPro :=
          ⟨hokPro, hcodePro,
            by rw [hregsPro R_BASE (by decide) (by decide)]; simp [stCall, updPc, updReg, show R_BASE ≠ R_RA by decide, hbaseB],
            by rw [hregsPro R_GP (by decide) (by decide)]; simp [stCall, updPc, updReg, show R_GP ≠ R_RA by decide, hgpB],
            by rw [hfpPro_toNat]; decide,
            ⟨by rw [hfpPro_toNat]; simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at *; omega,
             by rw [hfpPro_toNat]; simp only [ramEnd, ramStart, ramSize]; omega⟩,
            by rw [hspPro, ← hfpPro, Nat.add_zero],
            by change OrdinaryMemRel s0.memory stPro.mem; rw [hmem0]; exact hordPro,
            hglobsPro,
            ⟨(fun _ h => by cases h), List.Pairwise.nil, (fun _ _ h => by simp [LocalEnv.lookup] at h)⟩,
            hdecls0⟩
        -- Step 4: Execute `mainBody` via `compileStmt_correct`!
        have hmbNoErr : mbRes ≠ some .error := by
          intro heq; subst heq; simp only [Prod.mk.injEq] at heval; exact hnoErr heval.1.symm
        have hmbNoTo : mbRes ≠ some .timeOut := by
          intro heq; subst heq; simp only [Prod.mk.injEq] at heval; exact hnoTo heval.1.symm
        have hbodyPc4 : bodyPc % 4 = 0 := by dsimp only [bodyPc]; unfold prologueBytes; split_ifs <;> omega
        have hepiPc4 : epiPc % 4 = 0 := by
          have := fnBodyBytes_mod4 L [] bodyPc epiPc mainBody hwfMain
            (by simp only [initialPc, codeSizeLimit] at hmhi; omega)
            (by simp only [initialPc, codeSizeLimit] at hmhi; omega) (Nat.le_refl _)
            (by dsimp only [epiPc, bodyPc, L]; omega)
          dsimp only [epiPc]; omega
        have hmainRoom : stackStart + 8 * (mainFw + (budget (ofString "main") - (2 + mainFw))) ≤ (stPro.regs R_FP).toNat := by
          rw [hfpPro_toNat]; simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at *; omega
        have hmbResGood : mbRes = none ∨ mbRes = some .break ∨ mbRes = some .continue ∨
            mbRes = some .error ∨ mbRes = some .timeOut → False := by
          rintro (rfl | rfl | rfl | rfl | rfl) <;>
            (simp only [Prod.mk.injEq] at heval; first | exact hnoErr heval.1.symm | exact hnoTo heval.1.symm)
        have hmainPost : StmtPost L decls K [] 0 mainFw 0 bodyPc epiPc none mainBody
            (stCall.regs R_FP) (stCall.regs R_RA) (callEntryStateHOLFinite { s0 with clock := k } mainLocals) stPro
            (fnBodySteps L [] mainBody + M * ((callEntryStateHOLFinite { s0 with clock := k } mainLocals).clock - mbSt.clock))
            mbRes mbSt := by
          by_cases hfl : canFastLeaf [] mainBody = true
          · have hfbEq : fnBodyBytes L [] mainBody = fastBodyBytes [] mainBody := by
              simp only [fnBodyBytes, hfl, ↓reduceIte]
            have hepiEq : epiPc = bodyPc + fastBodyBytes [] mainBody := by
              dsimp only [epiPc]; exact congrArg (bodyPc + ·) hfbEq
            simp only [compileFnBody, hfl, ↓reduceIte] at hcBody
            rw [hfbEq] at hmrg hbb1M
            have hstepF := (fastCompileBody_correct L decls K hadm [] mainBody mainFw bodyPc epiPc
              (stCall.regs R_FP) (stCall.regs R_RA)
              (callEntryStateHOLFinite { s0 with clock := k } mainLocals) mbSt stPro mbRes
              hfl List.nodup_nil hrelPro (fun _ h => by cases h) hfwMain256 (Nat.le_refl _)
              hpcPro hcBody (pcExecRange_sub hmrg (by omega) (by omega))
              hbodyPc4 hepiPc4 (by simp only [initialPc, codeSizeLimit] at hmhi; omega)
              (by omega) (by omega)
              (by rw [← hfpPro] at hwsProFp; exact hwsProFp)
              (by rw [← hfpPro] at hwsProRa; exact hwsProRa) hmb hmbResGood).2.2
            exact stmtPost_weaken hstepF (by unfold fnBodySteps; rw [if_pos hfl]; omega)
          · have hflF : canFastLeaf [] mainBody = false := Bool.eq_false_iff.mpr hfl
            have hfbEq : fnBodyBytes L [] mainBody = stmtBytes L [] 0 mainBody := by
              simp only [fnBodyBytes, hflF, Bool.false_eq_true, ↓reduceIte, initParamEnv, initParamEnvAux]
            have hepiEq : epiPc = bodyPc + stmtBytes L [] 0 mainBody := by
              dsimp only [epiPc]; exact congrArg (bodyPc + ·) hfbEq
            simp only [compileFnBody, fnBodySteps, hflF, Bool.false_eq_true, ↓reduceIte,
              initParamEnv, initParamEnvAux] at hcBody ⊢
            rw [hfbEq] at hmrg hbb1M
            exact (compileStmt_correct L decls K budget M hchk rfl hadm
              (callEntryStateHOLFinite { s0 with clock := k } mainLocals) mainBody
              [] 0 mainFw 0 (budget (ofString "main") - (2 + mainFw)) bodyPc epiPc none
              (stCall.regs R_FP) (stCall.regs R_RA) stPro mbRes mbSt
              (by change TerminalExtOracle s0.ffi.oracle; rw [hffi0]; exact terminalExtOracle_sourceOracle)
              hrelPro hfwMain256 (Nat.le_refl _) (fun _ h _ _ => by cases h)
              hpcPro hcBody (pcExecRange_sub hmrg (by omega) (by omega))
              hbodyPc4 hepiPc4 (by simp only [initialPc, codeSizeLimit] at hmhi; omega) (by omega)
              (by dsimp only [L] at hepiEq; omega)
              (fun _ h => by cases h) hwfMain hstkMain hmainRoom hwhM
              (by rw [← hfpPro] at hwsProFp; exact hwsProFp)
              (by rw [← hfpPro] at hwsProRa; exact hwsProRa) hmb hmbNoErr hmbNoTo).2.2
        have hrunToBody : AsmRun (mkSubmission decls K) (initialAsmState decls K input) (sourceFfi input)
            (progStepsLen bootstrapPrefix + 2 + 5) stPro (sourceFfi input) :=
          AsmRun.trans (AsmRun.trans hrunBoot hrunCall) hrunPro
        have hffiEntry : (callEntryStateHOLFinite { s0 with clock := k } mainLocals).ffi = sourceFfi input := hffi0
        -- Step 5: Match on `mbRes`!
        cases mbRes with
        | none => simp only [Prod.mk.injEq] at heval; exact absurd heval.1.symm hnoErr
        | some mr =>
          cases mr with
          | «break» | «continue» | error | timeOut =>
            simp only [Prod.mk.injEq] at heval
            first | exact absurd heval.1.symm hnoErr | exact absurd heval.1.symm hnoTo
          | finalFfi ev =>
            simp only [Prod.mk.injEq] at heval
            obtain ⟨rfl, rfl⟩ := heval
            have houtEq : outcome = .ffiOutcome ev := by
              rcases hout with ⟨ev', hev, ho⟩ | ⟨_, hbad, _⟩
              · simp only [Option.some.injEq, PanSemResultExact.finalFfi.injEq] at hev; subst hev; exact ho
              · cases hbad
            subst houtEq
            refine ⟨by dsimp only [emptyLocalsHOLFinite]; omega, ?_⟩
            dsimp only [StmtPost] at hmainPost
            have h1 : AsmHalt (mkSubmission decls K) (initialAsmState decls K input) (sourceFfi input)
                (progStepsLen bootstrapPrefix + 2 + 5 + (fnBodySteps L [] mainBody + M * ((k - 1) - mbSt.clock)))
                (.ffiOutcome ev) mbSt.ffi :=
              AsmRun.transHalt hrunToBody (by simpa only [callEntryStateHOLFinite, hffi0] using hmainPost)
            have hmul : M + M * ((k - 1) - mbSt.clock) = M * (k - mbSt.clock) := by
              rw [show M + M * ((k - 1) - mbSt.clock) = M * (1 + ((k - 1) - mbSt.clock)) by rw [Nat.mul_add, Nat.mul_one]]
              apply congrArg (M * ·); omega
            exact h1.weaken (by dsimp only [emptyLocalsHOLFinite, L]; unfold bootSteps; omega)
          | exception _ _ =>
            simp only [Prod.mk.injEq] at heval
            obtain ⟨rfl, rfl⟩ := heval
            rcases hout with ⟨_, hbad, _⟩ | ⟨_, hbad, _⟩ <;> cases hbad
          | returned rv =>
            dsimp only at heval
            split_ifs at heval with hshR
            · simp only [Prod.mk.injEq] at heval
              obtain ⟨rfl, rfl⟩ := heval
              have houtEq : outcome = .success := by
                rcases hout with ⟨_, hbad, _⟩ | ⟨_, _, ho⟩
                · cases hbad
                · exact ho
              subst houtEq
              dsimp only [StmtPost] at hmainPost
              obtain ⟨_, _, stE, hrunBody, hokE, hcodeE, hpcE, hfpE, _, _, _, _, _, _, _, hsfE, hsrE, _⟩ := hmainPost
              have hraEq : stCall.regs R_RA = BitVec.ofNat 64 retPc := by simp [stCall, updPc, updReg]
              have hretPc4 : (BitVec.ofNat 64 retPc).toNat % 4 = 0 := by
                have hlt : retPc < 2 ^ 64 := by
                  rcases hretPcCases with rfl | rfl <;>
                    (dsimp only [pcCall]; simp only [bootstrapAnchorPc, initialPc] at hprefLt ⊢; omega)
                rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt hlt]
                rcases hretPcCases with rfl | rfl <;> omega
              obtain ⟨stEpi, hrunEpi, hokEpi, hpcEpi, hmemEpi, _, _, _, _⟩ :=
                exec_epilogue decls K hadm stE mbSt.ffi epiPc (stCall.regs R_FP) (stCall.regs R_RA)
                  hokE hpcE (hcEpi _ _ hcodeE) (pcExecRange_sub hmrg (by dsimp only [epiPc, bodyPc]; omega) (by dsimp only [epiPc, bodyPc]; omega))
                  (by rw [hfpE, hfpPro_toNat]; decide)
                  (by rw [hfpE, hfpPro_toNat]; exact ⟨by decide, by decide⟩)
                  (by rw [hfpE]; exact hsfE) (by rw [hfpE]; exact hsrE) (by rw [hraEq]; exact hretPc4)
              have hcodeEpi : ProgramCodeLoaded decls stEpi.mem stEpi.memDomain := by
                rw [hmemEpi, hokEpi.memDomain_eq, ← hokE.memDomain_eq]; exact hcodeE
              have hrunRet := hretStep stEpi mbSt.ffi hokEpi (by rw [hpcEpi, hraEq]) (hcCall _ _ hcodeEpi)
              let stRet := updPc (BitVec.ofNat 64 (pcCall + 8)) stEpi
              have hokRet : AsmOkBase (mkSubmission decls K) stRet :=
                ⟨hokEpi.memDomain_eq, hokEpi.lr_eq, hokEpi.be_eq, hokEpi.align_eq, hokEpi.not_failed⟩
              have hcHalt : CodeAt stRet.mem stRet.memDomain (pcCall + 8)
                  ([.inst (.const R_A0 0)] ++ emitJump (pcCall + 8 + 4) (bootstrapAnchorPc - ffiOffset)) :=
                hcHaltLoaded _ _ hcodeEpi
              have hrunHalt := exec_bootstrap_halt decls K stRet mbSt.ffi (pcCall + 8) hokRet rfl hcHalt
                (Or.inl ⟨by dsimp only [pcCall]; omega, by dsimp only [pcCall]; simp only [bootstrapAnchorPc, initialPc, ffiOffset] at hprefLt ⊢; omega⟩)
                (by dsimp only [pcCall]; omega)
                (by dsimp only [pcCall]; simp only [bootstrapAnchorPc, initialPc, ffiOffset] at hprefLt ⊢; omega)
                (by omega)
              refine ⟨by dsimp only [emptyLocalsHOLFinite]; omega, ?_⟩
              have hfull := AsmRun.transHalt (AsmRun.trans (AsmRun.trans (AsmRun.trans hrunToBody
                (by simpa only [callEntryStateHOLFinite, hffi0] using hrunBody)) hrunEpi) hrunRet) hrunHalt
              have hmul : M + M * ((k - 1) - mbSt.clock) = M * (k - mbSt.clock) := by
                rw [show M + M * ((k - 1) - mbSt.clock) = M * (1 + ((k - 1) - mbSt.clock)) by rw [Nat.mul_add, Nat.mul_one]]
                apply congrArg (M * ·); omega
              exact hfull.weaken (by dsimp only [emptyLocalsHOLFinite, L]; unfold bootSteps; omega)
            · simp only [Prod.mk.injEq] at heval; exact absurd heval.1.symm hnoErr

/-! ## 3. General `matchingExecutionAt` and `InitE.Certificate` theorems -/

/-- Unpack `semanticsDecls (sourceInitialState input) (ofString "main") decls = .terminate outcome events`. -/
theorem semanticsDecls_terminate_unpack (decls : List (DeclHOL 64)) (budget : MlS → Nat) (M : Nat)
    (hchk : programCheck decls budget M = true)
    (input : Guest.InputBlob) (outcome : HolOutcome) (events : List HolIoEvent)
    (hsrc : semanticsDecls (sourceInitialState input) (ofString "main") decls = .terminate outcome events) :
    ∃ (s0 : PanSemStateFiniteExact 64 Guest.HostMemory),
      @evaluateDeclsHOLFinite 64 Guest.HostMemory _ (sourceInitialState input)
        (fun a => Classical.propDecidable ((sourceInitialState input).memaddrs a)) decls = some s0 ∧
      semantics s0 (ofString "main") = .terminate outcome events := by
  have hchk0 := hchk; simp only [programCheck, Bool.and_eq_true] at hchk0
  have hkind : decls.all declKindOk = true := hchk0.1.1.1.1.1.1.1.1.1
  unfold semanticsDecls at hsrc
  rw [decsStcnames_eq_nil_of_declKindOk decls hkind] at hsrc
  dsimp only at hsrc
  have hstEq : { sourceInitialState input with structs := [] } = sourceInitialState input := rfl
  rw [hstEq] at hsrc
  letI : DecidablePred (sourceInitialState input).memaddrs :=
    fun a => Classical.propDecidable ((sourceInitialState input).memaddrs a)
  cases hev : evaluateDeclsHOLFinite (sourceInitialState input) decls with
  | none => rw [hev] at hsrc; cases hsrc
  | some s0 => rw [hev] at hsrc; exact ⟨s0, rfl, hsrc⟩

/-- Unpack `semantics s0 (ofString "main") = .terminate outcome events` using a clock bound `Bsrc`. -/
theorem semantics_terminate_witness {σ : Type} (s0 : PanSemStateFiniteExact 64 σ) (Bsrc : Nat)
    (hbound : ∀ k, (match (evaluateHOLFiniteState { s0 with clock := k } (.call none (ofString "main") [])).1 with
        | some (.returned _) | some (.finalFfi _) => True | _ => False) →
        k ≤ (evaluateHOLFiniteState { s0 with clock := k } (.call none (ofString "main") [])).2.clock + Bsrc)
    (outcome : HolOutcome) (events : List HolIoEvent)
    (hsem : semantics s0 (ofString "main") = .terminate outcome events) :
    ∃ (k : Nat) (r : Option (PanSemResultExact 64)) (t : PanSemStateFiniteExact 64 σ),
      evaluateHOLFiniteState { s0 with clock := k } (.call none (ofString "main") []) = (r, t) ∧
      events = t.ffi.ioEvents ∧
      k ≤ t.clock + Bsrc ∧
      ((∃ ev, r = some (.finalFfi ev) ∧ outcome = .ffiOutcome ev) ∨
       (∃ v, r = some (.returned v) ∧ outcome = .success)) := by
  unfold semantics at hsem
  dsimp only at hsem
  split_ifs at hsem with hfail
  split at hsem
  · rename_i res hopt
    subst hsem
    have hspec := holOptionSome_some hopt
    obtain ⟨k, t, r, outcome', hev, hr, hterm⟩ := hspec
    simp only [HolBehaviour.terminate.injEq] at hterm
    obtain ⟨rfl, rfl⟩ := hterm
    have hgood : match (evaluateHOLFiniteState { s0 with clock := k } (.call none (ofString "main") [])).1 with
        | some (.returned _) | some (.finalFfi _) => True | _ => False := by
      rw [hev]; cases r with
      | none => cases hr
      | some x => cases x <;> try (cases hr) <;> trivial
    have hbk := hbound k hgood
    rw [hev] at hbk
    refine ⟨k, r, t, hev, rfl, hbk, ?_⟩
    cases r with
    | none => cases hr
    | some x =>
      cases x with
      | finalFfi e => exact Or.inl ⟨e, rfl, hr⟩
      | returned v => exact Or.inr ⟨v, rfl, hr⟩
      | _ => cases hr
  · cases hsem

/-- End-to-end execution bound for ANY checked Pancake program `decls`!
Works for both small test guests (`Prototype.lean`) and the full EVM guest (`GuestInstance.lean`). -/
theorem matchingExecution_of_programCheck (decls : List (DeclHOL 64))
    (budget : MlS → Nat) (M Bsrc : Nat)
    (hchk : programCheck decls budget M = true)
    (input : Guest.InputBlob) (outcome : HolOutcome) (events : List HolIoEvent)
    (hsrc : semanticsDecls (sourceInitialState input) (ofString "main") decls = .terminate outcome events)
    (hcov : coveredOutcome outcome)
    (hbound : ∀ s0,
      @evaluateDeclsHOLFinite 64 Guest.HostMemory _ (sourceInitialState input)
        (fun a => Classical.propDecidable ((sourceInitialState input).memaddrs a)) decls = some s0 →
      ∀ k, (match (evaluateHOLFiniteState { s0 with clock := k } (.call none (ofString "main") [])).1 with
        | some (.returned _) | some (.finalFfi _) => True | _ => False) →
        k ≤ (evaluateHOLFiniteState { s0 with clock := k } (.call none (ofString "main") [])).2.clock + Bsrc) :
    (NatE.finite (bootSteps + M * Bsrc)).Within
      (matchingExecutionAt (mkSubmission decls (.finite (bootSteps + M * Bsrc))) input outcome events) := by
  obtain ⟨s0, hinit, hsem⟩ := semanticsDecls_terminate_unpack decls budget M hchk input outcome events hsrc
  obtain ⟨k, r, t, hev, hevents, hkLe, hout⟩ :=
    semantics_terminate_witness s0 Bsrc (hbound s0 hinit) outcome events hsem
  letI : DecidablePred (sourceInitialState input).memaddrs :=
    fun a => Classical.propDecidable ((sourceInitialState input).memaddrs a)
  obtain ⟨_, hhalt⟩ :=
    exec_program_main decls budget M (.finite (bootSteps + M * Bsrc)) hchk input s0 hinit k r t outcome hev hout
  obtain ⟨l, ms', hl, hrunTarget⟩ :=
    hhalt ((mkSubmission decls (.finite (bootSteps + M * Bsrc))).initialState input)
      (initialState_related decls (.finite (bootSteps + M * Bsrc)) input)
  refine ⟨l, ?_, outcome, ms', t.ffi, hrunTarget, ?_⟩
  · show l ≤ bootSteps + M * Bsrc
    have hmul : M * (k - t.clock) ≤ M * Bsrc := Nat.mul_le_mul_left M (by omega)
    omega
  · rw [hevents]
    exact matchingResult_refl input outcome t.ffi.ioEvents hcov

/-- Main challenge certificate theorem for `Guest.Software.guestAst`:
given `programCheck` and a source clock bound `Bsrc`, yields `InitE.Certificate` directly! -/
theorem certificate_of_direct_rom (budget : MlS → Nat) (M Bsrc : Nat)
    (hchk : programCheck (Guest.Software.guestAst.map declToHOL) budget M = true)
    (hbound : ∀ input : Guest.InputBlob,
      Guest.GasLimit.declaredGasLimit input ≤ 200000000 →
      ∀ s0,
        @evaluateDeclsHOLFinite 64 Guest.HostMemory _ (sourceInitialState input)
          (fun a => Classical.propDecidable ((sourceInitialState input).memaddrs a))
          (Guest.Software.guestAst.map declToHOL) = some s0 →
        ∀ k, (match (evaluateHOLFiniteState { s0 with clock := k } (.call none (ofString "main") [])).1 with
          | some (.returned _) | some (.finalFfi _) => True | _ => False) →
          k ≤ (evaluateHOLFiniteState { s0 with clock := k } (.call none (ofString "main") [])).2.clock + Bsrc) :
    Certificate
      (mkSubmission (Guest.Software.guestAst.map declToHOL) (.finite (bootSteps + M * Bsrc)))
      (.finite (bootSteps + M * Bsrc)) := by
  refine ⟨rfl, programCheck_admitted _ budget M _ hchk, ?_⟩
  intro input hgas outcome events hsrc hcov
  exact matchingExecution_of_programCheck (Guest.Software.guestAst.map declToHOL) budget M Bsrc
    hchk input outcome events hsrc hcov (hbound input hgas)

end InitECandidate.Solver.PanDirect
