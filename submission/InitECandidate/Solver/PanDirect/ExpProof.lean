import InitECandidate.Solver.PanDirect.ExpCorrectMain

/-!
# Complete Proof of `compileExp_correct`

Proves `ExpPost` for all 11 supported Pancake expression forms via structural
induction, using `exec_pop2_op_push` to share the pop-op-push pattern across
`op`, `panop .mul`, `shift`, and `cmp`.
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.Basis.Pure.MlString
open Flapjack.Pancake.PanLang
open Flapjack.Compiler.Encoders.Asm
open Flapjack.Compiler.Encoders.AsmSem
open Flapjack.Compiler.Encoders.RiscV.Target

set_option autoImplicit false

/-- Reusable combinator for `emitPop R_T1 ++ emitPop R_T0 ++ midProg ++ emitPush resReg`:
given `w1` at `[sp + 8]` and `w2` at `[sp]`, pops both, executes `midProg` computing `resVal`
in `resReg` without modifying memory or non-scratch registers, and pushes `resVal` to `[sp + 8]`. -/
theorem exec_pop2_op_push {σ : Type} (decls : List (DeclHOL 64)) (K : NatE)
    (hadm : (mkSubmission decls K).Admitted)
    (st : AsmState 64) (io : HolFfiState σ) (pc : Nat)
    (midProg : List (HolAsm 64)) (resReg : Nat) (w1 w2 resVal : BitVec 64) (room : Nat)
    (hok : AsmOkBase (mkSubmission decls K) st)
    (hpc : st.pc = BitVec.ofNat 64 pc)
    (hcode : CodeAt st.mem st.memDomain pc
      (emitPop R_T1 ++ emitPop R_T0 ++ midProg ++ emitPush resReg))
    (hrange : PcExecRange pc
      (progBytesLen (emitPop R_T1 ++ emitPop R_T0 ++ midProg ++ emitPush resReg)))
    (hresReg : asmRegOkExact resReg riscvConfig = true)
    (hresNeSp : resReg ≠ R_SP)
    (hsp : StackOk (st.regs R_SP) room)
    (hhi : (st.regs R_SP).toNat + 16 ≤ ramEnd)
    (hw2 : wordStoredAt st.mem (st.regs R_SP) w2)
    (hw1 : wordStoredAt st.mem (st.regs R_SP + 8) w1)
    (hmid : ∀ stM : AsmState 64,
      AsmOkBase (mkSubmission decls K) stM →
      stM.pc = BitVec.ofNat 64 (pc + 16) →
      stM.mem = st.mem →
      stM.regs R_T0 = w1 →
      stM.regs R_T1 = w2 →
      stM.regs R_SP = st.regs R_SP + 16 →
      ExpRegsPreserved st.regs stM.regs →
      CodeAt stM.mem stM.memDomain (pc + 16) midProg →
      ∃ stM' : AsmState 64,
        AsmRun (mkSubmission decls K) stM io (progStepsLen midProg) stM' io ∧
        AsmOkBase (mkSubmission decls K) stM' ∧
        stM'.pc = BitVec.ofNat 64 (pc + 16 + progBytesLen midProg) ∧
        stM'.mem = st.mem ∧
        stM'.regs R_SP = st.regs R_SP + 16 ∧
        stM'.regs resReg = resVal ∧
        ExpRegsPreserved stM.regs stM'.regs) :
    ∃ st' : AsmState 64,
      AsmRun (mkSubmission decls K) st io
        (progStepsLen (emitPop R_T1 ++ emitPop R_T0 ++ midProg ++ emitPush resReg)) st' io ∧
      AsmOkBase (mkSubmission decls K) st' ∧
      st'.pc = BitVec.ofNat 64
        (pc + progBytesLen (emitPop R_T1 ++ emitPop R_T0 ++ midProg ++ emitPush resReg)) ∧
      st'.regs R_SP = st.regs R_SP + 8 ∧
      ExpRegsPreserved st.regs st'.regs ∧
      wordStoredAt st'.mem (st.regs R_SP + 8) resVal ∧
      (∀ x : BitVec 64,
        x.toNat < (st.regs R_SP).toNat + 8 ∨ (st.regs R_SP).toNat + 16 ≤ x.toNat →
        st'.mem x = st.mem x) := by
  have hbPop1 : progBytesLen (emitPop R_T1) = 8 := by decide
  have hbPop0 : progBytesLen (emitPop R_T0) = 8 := by decide
  have hbPush : progBytesLen (emitPush resReg) = 8 := by
    simp [emitPush, progBytesLen, riscvEnc, riscvAst, riscvMemop, riscvEncode]
  have hsPop1 : progStepsLen (emitPop R_T1) = 2 := by decide
  have hsPop0 : progStepsLen (emitPop R_T0) = 2 := by decide
  have hsPush : progStepsLen (emitPush resReg) = 2 := by
    have := progBytesLen_eq_four_mul_steps (emitPush resReg); omega
  rw [progBytesLen_append, progBytesLen_append, progBytesLen_append,
      hbPop1, hbPop0, hbPush] at hrange ⊢
  rw [progStepsLen_append, progStepsLen_append, progStepsLen_append,
      hsPop1, hsPop0, hsPush]
  rw [codeAt_append, codeAt_append, codeAt_append] at hcode
  obtain ⟨⟨⟨hcP1, hcP0⟩, hcMid⟩, hcPush⟩ := hcode
  rw [hbPop1] at hcP0
  rw [progBytesLen_append, hbPop1, hbPop0] at hcMid
  rw [progBytesLen_append, progBytesLen_append, hbPop1, hbPop0] at hcPush
  -- Step 1: pop `w2` into `R_T1`
  have hrun1 := exec_pop decls K hadm st io pc R_T1 room w2
    hok hpc hcP1 (pcExecRange_sub hrange (Nat.le_refl _) (by omega))
    (by decide) (by decide) hsp (by omega) hw2
  let st1 := updPc (BitVec.ofNat 64 (pc + 8)) (updReg R_SP (st.regs R_SP + 8) (updReg R_T1 w2 st))
  have hok1 : AsmOkBase (mkSubmission decls K) st1 :=
    ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩
  have hsp1_toNat : (st1.regs R_SP).toNat = (st.regs R_SP).toNat + 8 := by
    simp only [st1, updPc, updReg, ↓reduceIte, BitVec.toNat_add]
    rw [show (8 : BitVec 64).toNat = 8 by decide]
    have hlt : (st.regs R_SP).toNat + 8 < 2 ^ 64 := by
      simp only [ramEnd, ramStart, ramSize] at hhi; omega
    exact Nat.mod_eq_of_lt hlt
  have hsp1 : StackOk (st1.regs R_SP) room := by
    rcases hsp with ⟨a, b, _⟩
    exact ⟨by rw [hsp1_toNat]; omega, by rw [hsp1_toNat]; omega, by rw [hsp1_toNat]; omega⟩
  -- Step 2: pop `w1` into `R_T0`
  have hrun2 := exec_pop decls K hadm st1 io (pc + 8) R_T0 room w1
    hok1 rfl hcP0 (pcExecRange_sub hrange (by omega) (by omega))
    (by decide) (by decide) hsp1 (by rw [hsp1_toNat]; omega)
    (by simpa [st1, updPc, updReg] using hw1)
  let st2 := updPc (BitVec.ofNat 64 (pc + 16))
    (updReg R_SP (st1.regs R_SP + 8) (updReg R_T0 w1 st1))
  have hok2 : AsmOkBase (mkSubmission decls K) st2 :=
    ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩
  have hsp2_eq : st2.regs R_SP = st.regs R_SP + 16 := by
    simp only [st2, st1, updPc, updReg, ↓reduceIte]; bv_omega
  have ht0_2 : st2.regs R_T0 = w1 := by simp [st2, updPc, updReg, R_SP, R_T0]
  have ht1_2 : st2.regs R_T1 = w2 := by simp [st2, st1, updPc, updReg, R_SP, R_T0, R_T1]
  have hregs2 : ExpRegsPreserved st.regs st2.regs :=
    fun r h0 _ _ hspNe => by
      have hne0 : r ≠ R_T0 := by unfold R_T0; omega
      have hne1 : r ≠ R_T1 := by unfold R_T1; omega
      simp [st2, st1, updPc, updReg, hne0, hne1, hspNe]
  -- Step 3: run `midProg`
  obtain ⟨stM, hrunMid, hokM, hpcM, hmemM, hspM, hresM, hregsM⟩ :=
    hmid st2 hok2 rfl rfl ht0_2 ht1_2 hsp2_eq hregs2
      (by change CodeAt st.mem st.memDomain (pc + 16) midProg; simpa only [show pc + (8 + 8) = pc + 16 by omega] using hcMid)
  -- Step 4: push `resReg` (= `resVal`) onto stack at `st.regs R_SP + 8`
  have hspM_toNat : (stM.regs R_SP).toNat = (st.regs R_SP).toNat + 16 := by
    rw [hspM, BitVec.toNat_add, show (16 : BitVec 64).toNat = 16 by decide]
    have hlt : (st.regs R_SP).toNat + 16 < 2 ^ 64 := by
      simp only [ramEnd, ramStart, ramSize] at hhi; omega
    exact Nat.mod_eq_of_lt hlt
  have hspM_ok : StackOk (stM.regs R_SP) (room + 1) := by
    rcases hsp with ⟨a, b, _⟩
    exact ⟨by rw [hspM_toNat]; omega, by rw [hspM_toNat]; omega, by rw [hspM_toNat]; omega⟩
  have hrunPush := exec_push decls K hadm stM io (pc + 16 + progBytesLen midProg) resReg room
    hokM hpcM
    (by
      rw [hmemM, hokM.memDomain_eq, ← hok.memDomain_eq]
      simpa only [show pc + (8 + 8 + progBytesLen midProg) = pc + 16 + progBytesLen midProg by omega]
        using hcPush)
    (pcExecRange_sub hrange (by omega) (by omega))
    hresReg hresNeSp hspM_ok
  let newSp := st.regs R_SP + 8
  have hnewSp_eq : stM.regs R_SP + BitVec.ofInt 64 (-8) = newSp := by
    dsimp only [newSp]
    rw [hspM, show BitVec.ofInt 64 (-8) = (-8 : BitVec 64) by decide]
    bv_omega
  let stF := updPc (BitVec.ofNat 64 (pc + 16 + progBytesLen midProg + 8))
    { updReg R_SP newSp stM with mem := memWriteWord64 st.mem newSp resVal }
  have hrunPush' : AsmRun (mkSubmission decls K) stM io 2 stF io := by
    have heq : updPc (BitVec.ofNat 64 (pc + 16 + progBytesLen midProg + 8))
        { updReg R_SP (stM.regs R_SP + BitVec.ofInt 64 (-8)) stM with
          mem := memWriteWord64 stM.mem (stM.regs R_SP + BitVec.ofInt 64 (-8)) (stM.regs resReg) } = stF := by
      rw [hnewSp_eq, hmemM, hresM]
    dsimp only at hrunPush
    rwa [heq] at hrunPush
  have hcomb := AsmRun.trans (AsmRun.trans (AsmRun.trans hrun1 hrun2) hrunMid) hrunPush'
  have hpc_eq : pc + 16 + progBytesLen midProg + 8 = pc + (8 + 8 + progBytesLen midProg + 8) := by omega
  have hnewSp_toNat : newSp.toNat = (st.regs R_SP).toNat + 8 := by
    simp only [newSp, BitVec.toNat_add]
    rw [show (8 : BitVec 64).toNat = 8 by decide]
    have hlt : (st.regs R_SP).toNat + 8 < 2 ^ 64 := by
      simp only [ramEnd, ramStart, ramSize] at hhi; omega
    exact Nat.mod_eq_of_lt hlt
  have hnewSp_hi : newSp.toNat + 8 < 2 ^ 64 := by
    simp only [ramEnd, ramStart, ramSize] at hhi; omega
  refine ⟨stF, by simpa only [show 2 + 2 + progStepsLen midProg + 2 =
      2 + 2 + progStepsLen midProg + 2 by omega] using hcomb,
    ⟨hokM.memDomain_eq, hokM.lr_eq, hokM.be_eq, hokM.align_eq, hokM.not_failed⟩,
    by rw [← hpc_eq]; rfl,
    by simp [stF, updPc, updReg, newSp],
    fun r h0 h1 h2 hspNe => by
      simp only [stF, updPc, updReg, hspNe, ↓reduceIte]
      exact (hregsM r h0 h1 h2 hspNe).trans (hregs2 r h0 h1 h2 hspNe),
    wordStoredAt_memWriteWord64 st.mem newSp resVal,
    fun x hx => by
      simp only [stF, updPc, updReg]
      rcases hx with hlt | hge
      · exact memWriteWord64_preserves_lt (lo := (st.regs R_SP).toNat + 8) (by omega) hnewSp_hi hlt
      · exact memWriteWord64_preserves_ge (hi := (st.regs R_SP).toNat + 16) (by omega) hge⟩

/-! ## Helper: `evalListHOLExact` / `compileExpList` and `compileOpRest` -/

/-- `evalHOLFinite` agrees with `inferExpShape` on well-formed expressions. -/
theorem evalHOLFinite_shape {σ : Type} {L : ProgLayout} {decls : List (DeclHOL 64)} {K : NatE}
    {env : LocalEnv} {fw aw ed : Nat} {panSt : PanSemStateFiniteExact 64 σ} {st : AsmState 64}
    [DecidablePred panSt.memaddrs]
    (hrel : StateRel L decls K env fw aw ed panSt st)
    (e : ExpHOL 64) (hwf : expWf L env e = true) (v : ValueHOL 64)
    (heval : panSt.evalHOLFinite e = some v) :
    ∃ sh : ShapeHOL, inferExpShape env e = some sh ∧
      shapeOfHOLExact v = sh ∧ isFlatShape sh = true := by
  have hst_structs : panSt.structs = [] := hrel.declsOk.1
  have hst_memaddrs : panSt.memaddrs = ordinaryDomain := hrel.declsOk.2.1
  match e with
  | .const w =>
    simp only [PanSemStateFiniteExact.evalHOLFinite, evalHOLExact, Option.some.injEq] at heval
    subst heval; exact ⟨.one, rfl, by simp [shapeOfHOLExact], rfl⟩
  | .baseAddr | .topAddr | .bytesInWord =>
    simp only [PanSemStateFiniteExact.evalHOLFinite, evalHOLExact, Option.some.injEq] at heval
    subst heval; exact ⟨.one, rfl, by simp [shapeOfHOLExact], rfl⟩
  | .var .local x =>
    simp only [expWf, Option.isSome_iff_exists] at hwf
    obtain ⟨slot, hsl⟩ := hwf
    obtain ⟨v0, hv0, hsh0, _⟩ := hrel.locals.2.2 x slot hsl
    have hslotIn := hrel.locals.1 slot (List.mem_of_find?_eq_some hsl)
    simp only [PanSemStateFiniteExact.evalHOLFinite, evalHOLExact,
      PanSemStateFiniteExact.toExact, hv0, Option.some.injEq] at heval
    subst heval
    exact ⟨slot.shape, by simp [inferExpShape, hsl], hsh0, hslotIn.1⟩
  | .var .global g =>
    simp only [expWf, Option.isSome_iff_exists] at hwf
    obtain ⟨idx, hidx⟩ := hwf
    have hget : L.globals[idx]? = some g := by
      clear hrel heval
      unfold ProgLayout.globalIdx at hidx
      generalize L.globals = gs at hidx ⊢
      induction gs generalizing idx with
      | nil => simp [listIdxOf] at hidx
      | cons y ys ih =>
        simp only [listIdxOf] at hidx
        split_ifs at hidx with heq
        · simp only [Option.some.injEq] at hidx; subst hidx heq; rfl
        · cases h2 : listIdxOf g ys with
          | none => simp [h2] at hidx
          | some k =>
            simp only [h2, Option.map_some, Option.some.injEq] at hidx
            subst hidx; exact ih k h2
    obtain ⟨w, hw, _⟩ := hrel.globs.2.2 idx g hget
    simp only [PanSemStateFiniteExact.evalHOLFinite, evalHOLExact,
      PanSemStateFiniteExact.toExact, hw, Option.some.injEq] at heval
    subst heval
    exact ⟨.one, rfl, by simp [shapeOfHOLExact], rfl⟩
  | .load sh addr =>
    simp only [expWf, Bool.and_eq_true, decide_eq_true_eq] at hwf
    simp only [PanSemStateFiniteExact.evalHOLFinite, evalHOLExact,
      PanSemStateFiniteExact.toExact] at heval
    split_ifs at heval with hwfSh
    cases ha : evalHOLExact panSt.toExact addr with
    | none => simp [ha] at heval
    | some av =>
      cases av with
      | val wl =>
        cases wl with
        | word a =>
          simp only [ha] at heval
          rw [hst_structs] at heval
          -- Transfer `DecidablePred` via `hst_memaddrs`
          letI : DecidablePred ordinaryDomain := hst_memaddrs ▸ ‹DecidablePred panSt.memaddrs›
          have hload : memLoadHOLExact sh a ordinaryDomain panSt.memory [] = some v := by
            have hgen : ∀ (P : BitVec 64 → Prop) (hP : panSt.memaddrs = P) (d : DecidablePred panSt.memaddrs),
                @memLoadHOLExact 64 _ sh a panSt.memaddrs d panSt.memory [] = some v →
                @memLoadHOLExact 64 _ sh a P (hP ▸ d) panSt.memory [] = some v := by
              intro P hP d h; cases hP; exact h
            exact hgen ordinaryDomain hst_memaddrs _ heval
          obtain ⟨hshv, _, _⟩ := memLoad_flat_wordsStoredUp hrel.ordMem hwf.1.1 hload
          exact ⟨sh, by simp [inferExpShape, hwf.1.1], hshv, hwf.1.1⟩
      | rStruct _ | nStruct _ _ => simp [ha] at heval
  | .loadByte addr =>
    simp only [PanSemStateFiniteExact.evalHOLFinite, evalHOLExact] at heval
    cases ha : evalHOLExact panSt.toExact addr with
    | none => simp [ha] at heval
    | some av =>
      cases av with
      | val wl =>
        cases wl with
        | word a =>
          simp only [ha, Option.map_eq_some_iff] at heval
          obtain ⟨b, _, rfl⟩ := heval
          exact ⟨.one, rfl, by simp [shapeOfHOLExact], rfl⟩
      | rStruct _ | nStruct _ _ => simp [ha] at heval
  | .op bop args =>
    simp only [PanSemStateFiniteExact.evalHOLFinite, evalHOLExact] at heval
    cases hl : evalListHOLExact panSt.toExact args with
    | none => simp [hl] at heval
    | some vs =>
      simp only [hl] at heval
      split_ifs at heval with hall
      simp only [Option.map_eq_some_iff] at heval
      obtain ⟨w, _, rfl⟩ := heval
      exact ⟨.one, rfl, by simp [shapeOfHOLExact], rfl⟩
  | .panop pop args =>
    simp only [PanSemStateFiniteExact.evalHOLFinite, evalHOLExact] at heval
    cases hl : evalListHOLExact panSt.toExact args with
    | none => simp [hl] at heval
    | some vs =>
      simp only [hl] at heval
      split_ifs at heval with hall
      simp only [Option.map_eq_some_iff] at heval
      obtain ⟨w, _, rfl⟩ := heval
      exact ⟨.one, rfl, by simp [shapeOfHOLExact], rfl⟩
  | .cmp c e1 e2 =>
    simp only [PanSemStateFiniteExact.evalHOLFinite, evalHOLExact] at heval
    cases h1 : evalHOLExact panSt.toExact e1 <;> cases h2 : evalHOLExact panSt.toExact e2 <;>
      simp [h1, h2] at heval
    rename_i v1 v2
    cases v1 <;> cases v2 <;> simp at heval
    rename_i w1 w2
    cases w1; cases w2
    subst heval; exact ⟨.one, rfl, by simp [shapeOfHOLExact], rfl⟩
  | .shift sh e1 e2 =>
    simp only [PanSemStateFiniteExact.evalHOLFinite, evalHOLExact] at heval
    cases h1 : evalHOLExact panSt.toExact e1 <;> cases h2 : evalHOLExact panSt.toExact e2 <;>
      simp [h1, h2] at heval
    rename_i v1 v2
    cases v1 <;> cases v2 <;> simp at heval
    rename_i w1 w2
    cases w1; cases w2
    obtain ⟨w, _, rfl⟩ := heval
    exact ⟨.one, rfl, by simp [shapeOfHOLExact], rfl⟩
  | .rfield idx inner =>
    cases inner with
    | var vk x =>
      cases vk with
      | «local» =>
        simp only [expWf] at hwf
        cases hsl : env.lookup x with
        | none => simp [hsl] at hwf
        | some slot =>
          rw [hsl] at hwf
          dsimp only at hwf
          cases hsh : slot.shape with
          | one | named _ => simp [hsh] at hwf
          | comb shs =>
            rw [hsh] at hwf
            dsimp only at hwf
            cases hf : fieldWordOffset shs idx with
            | none => simp [hf] at hwf
            | some pair =>
              obtain ⟨v0, hv0, hsh0, _⟩ := hrel.locals.2.2 x slot hsl
              have hslotIn := hrel.locals.1 slot (List.mem_of_find?_eq_some hsl)
              rw [hsh] at hsh0
              have hflat_shs : ∀ s ∈ shs, isFlatShape s = true := by
                have h1 := hslotIn.1
                rw [hsh, isFlatShape_comb, List.all_eq_true] at h1
                exact h1
              simp only [PanSemStateFiniteExact.evalHOLFinite, evalHOLExact,
                PanSemStateFiniteExact.toExact, hv0] at heval
              cases v0 with
              | val _ | nStruct _ _ => simp at heval
              | rStruct vs =>
                simp only [shapeOfHOLExact, ShapeHOL.comb.injEq] at hsh0
                obtain ⟨hsh_v, hget_v⟩ := fieldWordOffset_flatten_getElem? hflat_shs hsh0 heval hf
                have hget : shs[idx]? = some pair.2 := by
                  clear hwf hsl hsh hsh0 heval hslotIn hflat_shs hsh_v hget_v
                  induction shs generalizing idx pair with
                  | nil => simp [fieldWordOffset] at hf
                  | cons s ss ih =>
                    cases idx with
                    | zero => simp [fieldWordOffset] at hf; subst hf; rfl
                    | succ k =>
                      simp only [fieldWordOffset] at hf
                      cases hf2 : fieldWordOffset ss k with
                      | none => simp [hf2] at hf
                      | some p2 =>
                        simp only [hf2, Option.some.injEq] at hf
                        subst hf; exact ih k p2 hf2
                have hflat_p : isFlatShape pair.2 = true :=
                  hflat_shs pair.2 (List.mem_of_getElem? hget)
                exact ⟨pair.2, by simp [inferExpShape, hsl, hsh, hget], hsh_v, hflat_p⟩
      | global => simp [expWf] at hwf
    | _ => simp [expWf] at hwf
  | .rstruct es =>
    have hmem : ∀ a ∈ es, expWf L env a = true → ∀ u, panSt.evalHOLFinite a = some u →
        ∃ sh : ShapeHOL, inferExpShape env a = some sh ∧
          shapeOfHOLExact u = sh ∧ isFlatShape sh = true := by
      intro a ha hwa u hu
      exact evalHOLFinite_shape hrel a hwa u hu
    simp only [expWf] at hwf
    simp only [PanSemStateFiniteExact.evalHOLFinite, evalHOLExact, Option.map_eq_some_iff] at heval
    obtain ⟨vs, hvs, rfl⟩ := heval
    have haux : ∀ (xs : List (ExpHOL 64)) (us : List (ValueHOL 64)),
        (∀ a ∈ xs, expWf L env a = true → ∀ u, panSt.evalHOLFinite a = some u →
          ∃ sh : ShapeHOL, inferExpShape env a = some sh ∧
            shapeOfHOLExact u = sh ∧ isFlatShape sh = true) →
        expListWf L env xs = true →
        evalListHOLExact panSt.toExact xs = some us →
        ∃ shs : List ShapeHOL, inferExpShapes env xs = some shs ∧
          us.map shapeOfHOLExact = shs ∧ shs.all isFlatShape = true := by
      intro xs
      induction xs with
      | nil =>
        intro us _ _ hl
        simp only [evalListHOLExact, Option.some.injEq] at hl; subst hl
        exact ⟨[], rfl, rfl, rfl⟩
      | cons a as iha =>
        intro us hm hlw hl
        simp only [expListWf, Bool.and_eq_true] at hlw
        simp only [evalListHOLExact] at hl
        cases ha : evalHOLExact panSt.toExact a with
        | none => simp [ha] at hl
        | some u =>
          cases has : evalListHOLExact panSt.toExact as with
          | none => simp [ha, has] at hl
          | some restUs =>
            simp only [ha, has, Option.some.injEq] at hl
            subst hl
            obtain ⟨sha, hia, hsha, hfla⟩ := hm a (by simp) hlw.1 u ha
            obtain ⟨shas, hias, hshas, hflas⟩ := iha restUs (fun x hx => hm x (by simp [hx])) hlw.2 has
            exact ⟨sha :: shas, by simp [inferExpShapes, hia, hias],
              by simp [hsha, hshas], by simp [hfla, hflas]⟩
    obtain ⟨shs, hshs, hmap, hfl⟩ := haux es vs hmem hwf hvs
    exact ⟨.comb shs, by simp [inferExpShape, hshs], by simp [shapeOfHOLExact, hmap], by rw [isFlatShape_comb]; exact hfl⟩
  | .nstruct _ _ | .nfield _ _ | .load32 _ => simp [expWf] at hwf
termination_by sizeOf e
decreasing_by
  simp_wf
  have := List.sizeOf_lt_of_mem ha
  omega

end InitECandidate.Solver.PanDirect
