import InitECandidate.Solver.PanDirect.StmtLeafA

/-!
# Leaf Statement Soundness Part B (`StmtLeafB.lean`)

Proves `StmtPost` for:
- `exec_stmt_return`
- `exec_stmt_raise`
- `exec_stmt_addCarry`
- `exec_stmt_shMemLoad` (`.ret` and `.final`)
- `exec_stmt_shMemStore` (`.opW` and `.op8`, `.ret` and `.final`)
- `exec_stmt_extCall` (terminal `"halt"` and `"trap"`)
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.PanSemStateFiniteExact Flapjack.Basis.Pure.MlString
open Flapjack.Pancake.PanLang
open Flapjack.Compiler.Encoders.Asm
open Flapjack.Compiler.Encoders.AsmSem
open Flapjack.Compiler.Encoders.RiscV.Target
open Flapjack.Compiler.Backend.LabToTarget

set_option autoImplicit false

/-! ## 7. `.return e` -/

theorem exec_stmt_return {σ : Type} (L : ProgLayout) (decls : List (DeclHOL 64)) (K : NatE)
    (hadm : (mkSubmission decls K).Admitted)
    (env : LocalEnv) (nextSlot fw aw curPc epiPc : Nat) (breakPc : Option Nat)
    (savedFp savedRa : BitVec 64)
    (panSt : PanSemStateFiniteExact 64 σ) (st : AsmState 64)
    [DecidablePred panSt.memaddrs]
    (e : ExpHOL 64) (v : ValueHOL 64)
    (hrel : StateRel L decls K env fw aw 0 panSt st)
    (hpc : st.pc = BitVec.ofNat 64 curPc)
    (hcode : CodeAt st.mem st.memDomain curPc (compileStmt L env nextSlot curPc epiPc breakPc (.return e)))
    (hrange : PcExecRange curPc (stmtBytes L env nextSlot (.return e)))
    (hcur4 : curPc % 4 = 0) (hepi4 : epiPc % 4 = 0)
    (hepi63 : epiPc < 2 ^ 63)
    (hcurLeEpi : curPc + stmtBytes L env nextSlot (.return e) ≤ epiPc)
    (hfnSize : epiPc - curPc ≤ 1000000)
    (hwf : stmtWf L env nextSlot breakPc.isSome (.return e) = true)
    (hroom : stackStart + 8 * (fw + expStackNeed env e) ≤ (st.regs R_FP).toNat)
    (heval : panSt.evalHOLFinite e = some v)
    (hwsFp : wordStoredAt st.mem (st.regs R_FP) savedFp)
    (hwsRa : wordStoredAt st.mem (st.regs R_FP + 8) savedRa) :
    StmtPost L decls K env nextSlot fw aw curPc epiPc breakPc (.return e) savedFp savedRa
      panSt st (stmtStraightSteps L env nextSlot (.return e))
      (some (.returned v)) (emptyLocalsHOLFinite panSt) := by
  simp only [stmtWf] at hwf
  cases hinf : inferExpShape env e with
  | none => simp [hinf] at hwf
  | some sh =>
    rw [hinf] at hwf; dsimp only at hwf
    simp only [Bool.and_eq_true, decide_eq_true_eq] at hwf
    obtain ⟨⟨hwfE, hflatSh⟩, hw8⟩ := hwf
    obtain ⟨shE, hinf2, hshV, _⟩ := evalHOLFinite_shape hrel e hwfE v heval
    rw [hinf] at hinf2; simp only [Option.some.injEq] at hinf2; subst hinf2
    have hlenV : (flattenWords v).length = shapeWords sh := by
      rw [flattenWords_length_eq_shapeWords v (by rw [hshV]; exact hflatSh), hshV]
    simp only [compileStmt, stmtBytes, stmtStraightSteps, hinf] at hcode hrange hcurLeEpi ⊢
    set w := shapeWords sh
    have hbPopR : progBytesLen (emitPopToRetRegs w) = 8 * w := emitPopToRetRegs_bytes w
    have hbClr : progBytesLen [.inst (.const R_EXN 0)] = 4 := by decide
    have hbClr1 : instBytes (.inst (.const R_EXN 0)) = 4 := by decide
    have hsClr1 : instSteps (.inst (.const R_EXN 0)) = 1 := by decide
    rw [codeAt_append, codeAt_append, codeAt_append] at hcode
    obtain ⟨⟨⟨hcE, hcPop⟩, hcClr⟩, hcJmp⟩ := hcode
    rw [progBytesLen_append, hbPopR] at hcClr
    rw [progBytesLen_append, progBytesLen_append, hbPopR, hbClr] at hcJmp
    rw [hbPopR, hbClr1] at hrange hcurLeEpi
    -- Step 1: evaluate `e`
    have hspOk := stateRel_stackOk hrel (by simpa using hroom)
    have hfpB : stackStart + 8 * fw ≤ (st.regs R_FP).toNat ∧ (st.regs R_FP).toNat + 16 + 8 * aw ≤ ramEnd :=
      ⟨by have := hrel.fpBounds.1; omega, hrel.fpBounds.2⟩
    obtain ⟨st1, hrun1, hok1, hpc1, hsp1, hregs1, hws1, hframe1⟩ :=
      compileExp_correct L decls K hadm env fw aw 0 panSt st curPc e v hrel hpc hcE
        (pcExecRange_sub hrange (Nat.le_refl _) (by omega)) hwfE (by simpa using hroom) heval
    have hfp1 : st1.regs R_FP = st.regs R_FP :=
      hregs1 R_FP (by decide) (by decide) (by decide) (by decide)
    have hbase1 : st1.regs R_BASE = BitVec.ofNat 64 sourceBase :=
      (hregs1 R_BASE (by decide) (by decide) (by decide) (by decide)).trans hrel.regBase
    have hgp1 : st1.regs R_GP = BitVec.ofNat 64 heapEnd :=
      (hregs1 R_GP (by decide) (by decide) (by decide) (by decide)).trans hrel.regGp
    have hwLeExp : w ≤ expStackNeed env e := by
      have := expOutWords_le_stackNeed L env e hwfE; simpa only [expOutWords, hinf] using this
    have hrel1 : StateRel L decls K env fw aw w panSt st1 :=
      stateRel_of_stackMemFrame hadm hrel hok1 hregs1
        (by rw [hsp1, hlenV, hrel.spEq, BitVec.sub_sub, ← BitVec.ofNat_add]; congr 2; omega)
        hspOk (by omega) hframe1
    have hfpPres1 := frame_preserved_of_stackMemFrame hfpB hrel.locals.1
      (by simpa [hrel.spEq] using hframe1) hwsFp hwsRa
    -- Step 2: `emitPopToRetRegs w`
    let pcPop := curPc + progBytesLen (compileExp L env e)
    have hcPop1 : CodeAt st1.mem st1.memDomain pcPop (emitPopToRetRegs (flattenWords v).length) := by
      rw [hlenV, hok1.memDomain_eq, ← hrel.okBase.memDomain_eq]
      exact codeAt_preserved_by_stackMemFrame (by rw [hbPopR]; exact pcExecRange_sub hrange (by omega) (by omega))
        hspOk hframe1 hcPop
    have hsp1Ok : StackOk (st1.regs R_SP) 0 := by
      have := stateRel_stackOk (room := 0) hrel1 (by rw [hfp1]; omega); simpa using this
    have hsp1_toNat : (st1.regs R_SP).toNat = (st.regs R_FP).toNat - 8 * (fw + w) := by
      rw [hrel1.spEq, hfp1]
      have hle : 8 * (fw + w) ≤ (st.regs R_FP).toNat := by
        simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hroom; omega
      rw [BitVec.toNat_sub_of_le (by simp [BitVec.le_def, BitVec.toNat_ofNat]; omega),
        BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by have := (st.regs R_FP).isLt; omega)]
    have hwords1 : wordsStoredDown st1.mem
        (st1.regs R_SP + BitVec.ofNat 64 (8 * (flattenWords v).length) - 8) (flattenWords v) := by
      have haddr : st1.regs R_SP + BitVec.ofNat 64 (8 * (flattenWords v).length) - 8 = st.regs R_SP - 8 := by
        rw [hsp1]
        have : st.regs R_SP - BitVec.ofNat 64 (8 * (flattenWords v).length) +
            BitVec.ofNat 64 (8 * (flattenWords v).length) = st.regs R_SP := by
          apply BitVec.eq_of_toNat_eq; simp
        rw [this]
      rwa [haddr]
    obtain ⟨regs2, hrunPop, _, hret2, hpres2⟩ :=
      exec_popToRetRegs decls K hadm st1 panSt.ffi pcPop (flattenWords v) 0 hok1 hpc1 hcPop1
        (by rw [hlenV]; exact pcExecRange_sub hrange (by omega) (by omega)) (by omega)
        hsp1Ok (by rw [hsp1_toNat, hlenV]; omega) hwords1
    let st2 := updPc (BitVec.ofNat 64 (pcPop + 8 * (flattenWords v).length)) { st1 with regs := regs2 }
    have hok2 : AsmOkBase (mkSubmission decls K) st2 :=
      ⟨hok1.memDomain_eq, hok1.lr_eq, hok1.be_eq, hok1.align_eq, hok1.not_failed⟩
    -- Step 3: `const R_EXN 0`
    have hcClr2 : CodeAt st2.mem st2.memDomain (pcPop + 8 * w) [.inst (.const R_EXN 0)] := by
      rw [hok2.memDomain_eq, ← hrel.okBase.memDomain_eq]
      exact codeAt_preserved_by_stackMemFrame (by rw [hbClr]; exact pcExecRange_sub hrange (by omega) (by omega))
        hspOk hframe1 (by simpa only [pcPop, Nat.add_assoc] using hcClr)
    have hrunClr := exec_const decls K st2 panSt.ffi (pcPop + 8 * w) R_EXN 0 hok2
      (by simp [st2, updPc, hlenV]) hcClr2 (by rw [hbClr1]; exact pcExecRange_sub hrange (by omega) (by omega)) (by decide)
    rw [hbClr1, hsClr1] at hrunClr
    let st3 := updPc (BitVec.ofNat 64 (pcPop + 8 * w + 4)) (updReg R_EXN 0 st2)
    have hok3 : AsmOkBase (mkSubmission decls K) st3 :=
      ⟨hok2.memDomain_eq, hok2.lr_eq, hok2.be_eq, hok2.align_eq, hok2.not_failed⟩
    -- Step 4: `emitJump pcJmp epiPc`
    let pcJmp := pcPop + 8 * w + 4
    have hpcJmp4 : pcJmp % 4 = 0 := by
      have h4 := progBytesLen_eq_four_mul_steps (compileExp L env e)
      dsimp only [pcJmp, pcPop]; omega
    have hpcJmp63 : pcJmp < 2 ^ 63 := by dsimp only [pcJmp, pcPop] at *; omega
    have hdiffJmp : (pcJmp ≤ epiPc ∧ epiPc - pcJmp ≤ 1000000) ∨ (epiPc ≤ pcJmp ∧ pcJmp - epiPc ≤ 1000000) := by
      left; dsimp only [pcJmp, pcPop] at *; omega
    have hcJmp3 : CodeAt st3.mem st3.memDomain pcJmp (emitJump pcJmp epiPc) := by
      rw [hok3.memDomain_eq, ← hrel.okBase.memDomain_eq]
      exact codeAt_preserved_by_stackMemFrame
        (by rw [emitJump_bytes_4 hpcJmp63 hepi63 hdiffJmp]; exact pcExecRange_sub hrange (by omega) (by omega))
        hspOk hframe1 (by simpa only [pcJmp, pcPop, hbPopR, hbClr, Nat.add_assoc] using hcJmp)
    have hrunJmp := exec_emitJump_near decls K st3 panSt.ffi pcJmp epiPc hok3 rfl hcJmp3
      (pcExecRange_sub hrange (by omega) (by omega)) hpcJmp4 hepi4 hpcJmp63 hepi63 hdiffJmp
    let st4 := updPc (BitVec.ofNat 64 epiPc) st3
    have hok4 : AsmOkBase (mkSubmission decls K) st4 :=
      ⟨hok3.memDomain_eq, hok3.lr_eq, hok3.be_eq, hok3.align_eq, hok3.not_failed⟩
    have hretNe : ∀ r : Nat, r = R_FP ∨ r = R_BASE ∨ r = R_GP →
        r ≠ R_SP ∧ (∀ i < (flattenWords v).length, r ≠ R_RET0 + i) ∧ r ≠ R_EXN := by
      intro r hr
      rcases hr with rfl | rfl | rfl <;>
        exact ⟨by decide, fun i hi => by dsimp only [R_FP, R_BASE, R_GP, R_RET0]; omega, by decide⟩
    refine ⟨by rw [hshV]; exact hflatSh, by omega, st4, ?_, hok4, hrel1.codeLoaded, rfl, ?_, ?_, ?_, ?_, ?_,
      hrel1.ordMem, hrel1.globs, hrel.declsOk, hfpPres1.1, hfpPres1.2.1, hfpPres1.2.2.1⟩
    · have hcomb := AsmRun.trans (AsmRun.trans (AsmRun.trans hrun1 hrunPop) hrunClr) hrunJmp
      rw [hlenV] at hcomb
      change AsmRun (mkSubmission decls K) st panSt.ffi (progStepsLen (compileExp L env e) + 2 * w + 2) st4 panSt.ffi
      simpa only [Nat.add_assoc, show 1 + 1 = 2 from rfl] using hcomb
    · have ⟨h1, h2, h3⟩ := hretNe R_FP (Or.inl rfl)
      simp only [st4, st3, st2, updPc, updReg, h3, ↓reduceIte]
      exact (hpres2 R_FP h1 h2).trans hfp1
    · have ⟨h1, h2, h3⟩ := hretNe R_BASE (Or.inr (Or.inl rfl))
      simp only [st4, st3, st2, updPc, updReg, h3, ↓reduceIte]
      exact (hpres2 R_BASE h1 h2).trans hbase1
    · have ⟨h1, h2, h3⟩ := hretNe R_GP (Or.inr (Or.inr rfl))
      simp only [st4, st3, st2, updPc, updReg, h3, ↓reduceIte]
      exact (hpres2 R_GP h1 h2).trans hgp1
    · simp [st4, st3, updPc, updReg]
    · intro i hi
      have hneExn : R_RET0 + i ≠ R_EXN := by unfold R_RET0 R_EXN; omega
      simp only [st4, st3, st2, updPc, updReg, hneExn, ↓reduceIte]
      exact hret2 i hi

/-! ## 8. `.raise eid e` -/

theorem exec_stmt_raise {σ : Type} (L : ProgLayout) (decls : List (DeclHOL 64)) (K : NatE)
    (hadm : (mkSubmission decls K).Admitted)
    (env : LocalEnv) (nextSlot fw aw curPc epiPc : Nat) (breakPc : Option Nat)
    (savedFp savedRa : BitVec 64)
    (panSt : PanSemStateFiniteExact 64 σ) (st : AsmState 64)
    [DecidablePred panSt.memaddrs]
    (eid : MlS) (e : ExpHOL 64) (v : ValueHOL 64)
    (hrel : StateRel L decls K env fw aw 0 panSt st)
    (hpc : st.pc = BitVec.ofNat 64 curPc)
    (hcode : CodeAt st.mem st.memDomain curPc (compileStmt L env nextSlot curPc epiPc breakPc (.raise eid e)))
    (hrange : PcExecRange curPc (stmtBytes L env nextSlot (.raise eid e)))
    (hcur4 : curPc % 4 = 0) (hepi4 : epiPc % 4 = 0)
    (hepi63 : epiPc < 2 ^ 63)
    (hcurLeEpi : curPc + stmtBytes L env nextSlot (.raise eid e) ≤ epiPc)
    (hfnSize : epiPc - curPc ≤ 1000000)
    (hwf : stmtWf L env nextSlot breakPc.isSome (.raise eid e) = true)
    (hroom : stackStart + 8 * (fw + expStackNeed env e) ≤ (st.regs R_FP).toNat)
    (heval : panSt.evalHOLFinite e = some v)
    (hwsFp : wordStoredAt st.mem (st.regs R_FP) savedFp)
    (hwsRa : wordStoredAt st.mem (st.regs R_FP + 8) savedRa) :
    StmtPost L decls K env nextSlot fw aw curPc epiPc breakPc (.raise eid e) savedFp savedRa
      panSt st (stmtStraightSteps L env nextSlot (.raise eid e))
      (some (.exception eid v)) (emptyLocalsHOLFinite panSt) := by
  simp only [stmtWf] at hwf
  cases hid : L.exnId eid with
  | none => simp [hid] at hwf
  | some id =>
    rw [hid] at hwf; dsimp only at hwf
    simp only [Bool.and_eq_true, decide_eq_true_eq, beq_iff_eq] at hwf
    obtain ⟨⟨hid2047, hwfE⟩, hinfE⟩ := hwf
    have hidPos : 0 < id := by
      unfold ProgLayout.exnId at hid
      cases hli : listIdxOf eid L.exns with
      | none => simp [hli] at hid
      | some k => simp [hli] at hid; omega
    obtain ⟨shE, hinf2, hshV, _⟩ := evalHOLFinite_shape hrel e hwfE v heval
    rw [hinfE] at hinf2; simp only [Option.some.injEq] at hinf2; subst hinf2
    cases v with
    | rStruct _ | nStruct _ _ => simp [shapeOfHOLExact] at hshV
    | val wl =>
      cases wl with
      | word w =>
        simp only [compileStmt, stmtBytes, stmtStraightSteps, hid] at hcode hrange hcurLeEpi ⊢
        have hbPop : progBytesLen (emitPop R_RET0) = 8 := by decide
        obtain ⟨hbSet1, hsSet1⟩ := instBytes_const_small R_EXN id hid2047
        have hbSet : progBytesLen [.inst (.const R_EXN (BitVec.ofNat 64 id))] = 4 := by
          rw [progBytesLen_cons, progBytesLen_nil, Nat.add_zero]; exact hbSet1
        rw [codeAt_append, codeAt_append, codeAt_append] at hcode
        obtain ⟨⟨⟨hcE, hcPop⟩, hcSet⟩, hcJmp⟩ := hcode
        rw [progBytesLen_append, hbPop] at hcSet
        rw [progBytesLen_append, progBytesLen_append, hbPop, hbSet] at hcJmp
        rw [hbPop, hbSet1] at hrange hcurLeEpi
        -- Step 1: evaluate `e`
        have hspOk := stateRel_stackOk hrel (by simpa using hroom)
        have hfpB : stackStart + 8 * fw ≤ (st.regs R_FP).toNat ∧ (st.regs R_FP).toNat + 16 + 8 * aw ≤ ramEnd :=
          ⟨by have := hrel.fpBounds.1; omega, hrel.fpBounds.2⟩
        obtain ⟨st1, hrun1, hok1, hpc1, hsp1, hregs1, hws1, hframe1⟩ :=
          compileExp_correct L decls K hadm env fw aw 0 panSt st curPc e (.val (.word w)) hrel hpc hcE
            (pcExecRange_sub hrange (Nat.le_refl _) (by omega)) hwfE (by simpa using hroom) heval
        have hfp1 : st1.regs R_FP = st.regs R_FP :=
          hregs1 R_FP (by decide) (by decide) (by decide) (by decide)
        have hbase1 : st1.regs R_BASE = BitVec.ofNat 64 sourceBase :=
          (hregs1 R_BASE (by decide) (by decide) (by decide) (by decide)).trans hrel.regBase
        have hgp1 : st1.regs R_GP = BitVec.ofNat 64 heapEnd :=
          (hregs1 R_GP (by decide) (by decide) (by decide) (by decide)).trans hrel.regGp
        have h1LeE : 1 ≤ expStackNeed env e := by
          have := expOutWords_le_stackNeed L env e hwfE; simpa only [expOutWords, hinfE, shapeWords] using this
        have hsp1_eq : st1.regs R_SP = st.regs R_SP - 8 := by simpa [flattenWords] using hsp1
        have hrel1 : StateRel L decls K env fw aw 1 panSt st1 :=
          stateRel_of_stackMemFrame hadm hrel hok1 hregs1
            (by rw [hsp1_eq, hrel.spEq, BitVec.sub_sub, show (8 : BitVec 64) = BitVec.ofNat 64 8 from rfl, ← BitVec.ofNat_add]; congr 2)
            hspOk (by omega) hframe1
        have hfpPres1 := frame_preserved_of_stackMemFrame hfpB hrel.locals.1
          (by simpa [hrel.spEq] using hframe1) hwsFp hwsRa
        -- Step 2: pop `w` into `R_RET0`
        let pcPop := curPc + progBytesLen (compileExp L env e)
        have hcPop1 : CodeAt st1.mem st1.memDomain pcPop (emitPop R_RET0) := by
          rw [hok1.memDomain_eq, ← hrel.okBase.memDomain_eq]
          exact codeAt_preserved_by_stackMemFrame (by rw [hbPop]; exact pcExecRange_sub hrange (by omega) (by omega))
            hspOk hframe1 hcPop
        have hsp1Ok : StackOk (st1.regs R_SP) 0 := by
          have := stateRel_stackOk (room := 0) hrel1 (by rw [hfp1]; omega); simpa using this
        have hsp1_toNat : (st1.regs R_SP).toNat = (st.regs R_SP).toNat - 8 := by
          rw [hsp1_eq]
          have h8 : 8 ≤ (st.regs R_SP).toNat := by have := hspOk.2.1; simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at this; omega
          rw [BitVec.toNat_sub_of_le (by simp [BitVec.le_def]; omega)]; simp
        have hw1 : wordStoredAt st1.mem (st1.regs R_SP) w := by
          have := hws1 0 (by simp [flattenWords]); simpa [flattenWords, hsp1_eq] using this
        have hrunPop := exec_pop decls K hadm st1 panSt.ffi pcPop R_RET0 0 w hok1 hpc1 hcPop1
          (pcExecRange_sub hrange (by omega) (by omega)) (by decide) (by decide) hsp1Ok
          (by rw [hsp1_toNat]; have := hspOk.2.2; omega) hw1
        let st2 := updPc (BitVec.ofNat 64 (pcPop + 8)) (updReg R_SP (st1.regs R_SP + 8) (updReg R_RET0 w st1))
        have hok2 : AsmOkBase (mkSubmission decls K) st2 :=
          ⟨hok1.memDomain_eq, hok1.lr_eq, hok1.be_eq, hok1.align_eq, hok1.not_failed⟩
        -- Step 3: `const R_EXN id`
        have hcSet2 : CodeAt st2.mem st2.memDomain (pcPop + 8) [.inst (.const R_EXN (BitVec.ofNat 64 id))] := by
          rw [hok2.memDomain_eq, ← hrel.okBase.memDomain_eq]
          exact codeAt_preserved_by_stackMemFrame (by rw [hbSet]; exact pcExecRange_sub hrange (by omega) (by omega))
            hspOk hframe1 (by simpa only [pcPop, Nat.add_assoc] using hcSet)
        have hrunSet := exec_const decls K st2 panSt.ffi (pcPop + 8) R_EXN (BitVec.ofNat 64 id) hok2 rfl hcSet2
          (by rw [hbSet1]; exact pcExecRange_sub hrange (by omega) (by omega)) (by decide)
        rw [hbSet1, hsSet1] at hrunSet
        let st3 := updPc (BitVec.ofNat 64 (pcPop + 8 + 4)) (updReg R_EXN (BitVec.ofNat 64 id) st2)
        have hok3 : AsmOkBase (mkSubmission decls K) st3 :=
          ⟨hok2.memDomain_eq, hok2.lr_eq, hok2.be_eq, hok2.align_eq, hok2.not_failed⟩
        -- Step 4: `emitJump pcJmp epiPc`
        let pcJmp := pcPop + 8 + 4
        have hpcJmp4 : pcJmp % 4 = 0 := by
          have h4 := progBytesLen_eq_four_mul_steps (compileExp L env e)
          dsimp only [pcJmp, pcPop]; omega
        have hpcJmp63 : pcJmp < 2 ^ 63 := by dsimp only [pcJmp, pcPop] at *; omega
        have hdiffJmp : (pcJmp ≤ epiPc ∧ epiPc - pcJmp ≤ 1000000) ∨ (epiPc ≤ pcJmp ∧ pcJmp - epiPc ≤ 1000000) := by
          left; dsimp only [pcJmp, pcPop] at *; omega
        have hcJmp3 : CodeAt st3.mem st3.memDomain pcJmp (emitJump pcJmp epiPc) := by
          rw [hok3.memDomain_eq, ← hrel.okBase.memDomain_eq]
          exact codeAt_preserved_by_stackMemFrame
            (by rw [emitJump_bytes_4 hpcJmp63 hepi63 hdiffJmp]; exact pcExecRange_sub hrange (by omega) (by omega))
            hspOk hframe1 (by simpa only [pcJmp, pcPop, hbPop, hbSet, Nat.add_assoc] using hcJmp)
        have hrunJmp := exec_emitJump_near decls K st3 panSt.ffi pcJmp epiPc hok3 rfl hcJmp3
          (pcExecRange_sub hrange (by omega) (by omega)) hpcJmp4 hepi4 hpcJmp63 hepi63 hdiffJmp
        let st4 := updPc (BitVec.ofNat 64 epiPc) st3
        have hok4 : AsmOkBase (mkSubmission decls K) st4 :=
          ⟨hok3.memDomain_eq, hok3.lr_eq, hok3.be_eq, hok3.align_eq, hok3.not_failed⟩
        refine ⟨id, w, hid, hidPos, hid2047, rfl, st4, ?_, hok4, hrel1.codeLoaded, rfl, ?_, ?_, ?_, ?_, ?_,
          hrel1.ordMem, hrel1.globs, hrel.declsOk, hfpPres1.1, hfpPres1.2.1, hfpPres1.2.2.1⟩
        · have hcomb := AsmRun.trans (AsmRun.trans (AsmRun.trans hrun1 hrunPop) hrunSet) hrunJmp
          change AsmRun (mkSubmission decls K) st panSt.ffi (progStepsLen (compileExp L env e) + 4) st4 panSt.ffi
          simpa only [Nat.add_assoc, show 2 + (1 + 1) = 4 from rfl] using hcomb
        · simp [st4, st3, st2, updPc, updReg, show R_FP ≠ R_EXN by decide,
            show R_FP ≠ R_SP by decide, show R_FP ≠ R_RET0 by decide, hfp1]
        · simp [st4, st3, st2, updPc, updReg, show R_BASE ≠ R_EXN by decide,
            show R_BASE ≠ R_SP by decide, show R_BASE ≠ R_RET0 by decide, hbase1]
        · simp [st4, st3, st2, updPc, updReg, show R_GP ≠ R_EXN by decide,
            show R_GP ≠ R_SP by decide, show R_GP ≠ R_RET0 by decide, hgp1]
        · simp [st4, st3, updPc, updReg]
        · simp [st4, st3, st2, updPc, updReg, show R_RET0 ≠ R_EXN by decide,
            show R_RET0 ≠ R_SP by decide]

/-! ## 9. `.primitive v .addCarry [e1, e2, e3]` -/

set_option maxHeartbeats 400000 in
theorem exec_stmt_addCarry {σ : Type} (L : ProgLayout) (decls : List (DeclHOL 64)) (K : NatE)
    (hadm : (mkSubmission decls K).Admitted)
    (env : LocalEnv) (nextSlot fw aw curPc epiPc : Nat) (breakPc : Option Nat)
    (savedFp savedRa : BitVec 64)
    (panSt : PanSemStateFiniteExact 64 σ) (st : AsmState 64)
    [DecidablePred panSt.memaddrs]
    (v : MlS) (e1 e2 e3 : ExpHOL 64) (w1 w2 w3 : BitVec 64)
    (hrel : StateRel L decls K env fw aw 0 panSt st)
    (hpc : st.pc = BitVec.ofNat 64 curPc)
    (hcode : CodeAt st.mem st.memDomain curPc
      (compileStmt L env nextSlot curPc epiPc breakPc (.primitive v .addCarry [e1, e2, e3])))
    (hrange : PcExecRange curPc (stmtBytes L env nextSlot (.primitive v .addCarry [e1, e2, e3])))
    (hwf : stmtWf L env nextSlot breakPc.isSome (.primitive v .addCarry [e1, e2, e3]) = true)
    (hroom1 : stackStart + 8 * (fw + expStackNeed env e1) ≤ (st.regs R_FP).toNat)
    (hroom2 : stackStart + 8 * (fw + 1 + expStackNeed env e2) ≤ (st.regs R_FP).toNat)
    (hroom3 : stackStart + 8 * (fw + 2 + expStackNeed env e3) ≤ (st.regs R_FP).toNat)
    (he1 : panSt.evalHOLFinite e1 = some (.val (.word w1)))
    (he2 : panSt.evalHOLFinite e2 = some (.val (.word w2)))
    (he3 : panSt.evalHOLFinite e3 = some (.val (.word w3)))
    (hwsFp : wordStoredAt st.mem (st.regs R_FP) savedFp)
    (hwsRa : wordStoredAt st.mem (st.regs R_FP + 8) savedRa) :
    let (resW, coW) := wordAddCarryHOL w1 w2 w3
    StmtPost L decls K env nextSlot fw aw curPc epiPc breakPc
      (.primitive v .addCarry [e1, e2, e3]) savedFp savedRa
      panSt st (stmtStraightSteps L env nextSlot (.primitive v .addCarry [e1, e2, e3]))
      none (setVarHOLFinite v (.rStruct [.val (.word resW), .val (.word coW)]) panSt) := by
  dsimp only
  simp only [stmtWf] at hwf
  cases hlu : env.lookup v with
  | none => simp [hlu] at hwf
  | some slot =>
    rw [hlu] at hwf; dsimp only at hwf
    simp only [Bool.and_eq_true, decide_eq_true_eq] at hwf
    obtain ⟨⟨⟨hshSlot, hwf1⟩, hwf2⟩, hwf3⟩ := hwf
    simp only [compileStmt, stmtBytes, stmtStraightSteps, hlu] at hcode hrange ⊢
    have hbP3 : progBytesLen (emitPop R_T3) = 8 := by decide
    have hbP2 : progBytesLen (emitPop R_T2) = 8 := by decide
    have hbP1 : progBytesLen (emitPop R_T1) = 8 := by decide
    have hbAC : instBytes (.inst (.arith (.addCarry R_T0 R_T1 R_T2 R_T3))) = 24 := by decide
    have hbS0 : instBytes (.inst (.mem .store R_T0 (.addr R_FP (BitVec.ofInt 64 slot.fpOffset)))) = 4 := by
      simp [instBytes, riscvEnc, riscvAst, riscvMemop, riscvEncode]
    have hbS1 : instBytes (.inst (.mem .store R_T3 (.addr R_FP (BitVec.ofInt 64 (slot.fpOffset - 8))))) = 4 := by
      simp [instBytes, riscvEnc, riscvAst, riscvMemop, riscvEncode]
    have hbTail : progBytesLen [
        .inst (.arith (.addCarry R_T0 R_T1 R_T2 R_T3)),
        .inst (.mem .store R_T0 (.addr R_FP (BitVec.ofInt 64 slot.fpOffset))),
        .inst (.mem .store R_T3 (.addr R_FP (BitVec.ofInt 64 (slot.fpOffset - 8)))) ] = 32 := by
      rw [progBytesLen_cons, progBytesLen_cons, progBytesLen_cons, progBytesLen_nil, hbAC, hbS0, hbS1]
    rw [codeAt_append, codeAt_append, codeAt_append, codeAt_append, codeAt_append, codeAt_append] at hcode
    obtain ⟨⟨⟨⟨⟨⟨hc1, hc2⟩, hc3⟩, hcP3⟩, hcP2⟩, hcP1⟩, hcTail⟩ := hcode
    rw [progBytesLen_append] at hc3
    rw [progBytesLen_append, progBytesLen_append] at hcP3
    rw [progBytesLen_append, progBytesLen_append, progBytesLen_append, hbP3] at hcP2
    rw [progBytesLen_append, progBytesLen_append, progBytesLen_append, progBytesLen_append, hbP3, hbP2] at hcP1
    rw [progBytesLen_append, progBytesLen_append, progBytesLen_append, progBytesLen_append, progBytesLen_append,
      hbP3, hbP2, hbP1] at hcTail
    rw [hbP3, hbP2, hbP1, hbAC, hbS0, hbS1] at hrange
    have hfpB : stackStart + 8 * fw ≤ (st.regs R_FP).toNat ∧ (st.regs R_FP).toNat + 16 + 8 * aw ≤ ramEnd :=
      ⟨by have := hrel.fpBounds.1; omega, hrel.fpBounds.2⟩
    have h1Le1 : 1 ≤ expStackNeed env e1 := by
      have := expOutWords_le_stackNeed L env e1 hwf1
      obtain ⟨s, hi, hs, _⟩ := evalHOLFinite_shape hrel e1 hwf1 _ he1
      simp only [shapeOfHOLExact] at hs; subst hs; simp only [expOutWords, hi, shapeWords] at this; omega
    have h1Le2 : 1 ≤ expStackNeed env e2 := by
      have := expOutWords_le_stackNeed L env e2 hwf2
      obtain ⟨s, hi, hs, _⟩ := evalHOLFinite_shape hrel e2 hwf2 _ he2
      simp only [shapeOfHOLExact] at hs; subst hs; simp only [expOutWords, hi, shapeWords] at this; omega
    have h1Le3 : 1 ≤ expStackNeed env e3 := by
      have := expOutWords_le_stackNeed L env e3 hwf3
      obtain ⟨s, hi, hs, _⟩ := evalHOLFinite_shape hrel e3 hwf3 _ he3
      simp only [shapeOfHOLExact] at hs; subst hs; simp only [expOutWords, hi, shapeWords] at this; omega
    -- Evaluate e1, e2, e3 via `compileExpList_correct`? Even cleaner: use `compileExp_correct` 3 times!
    have hspOk1 := stateRel_stackOk hrel (by simpa using hroom1)
    obtain ⟨st1, hrun1, hok1, hpc1, hsp1, hregs1, hws1, hframe1⟩ :=
      compileExp_correct L decls K hadm env fw aw 0 panSt st curPc e1 (.val (.word w1)) hrel hpc hc1
        (pcExecRange_sub hrange (Nat.le_refl _) (by omega)) hwf1 (by simpa using hroom1) he1
    have hfp1 : st1.regs R_FP = st.regs R_FP := hregs1 R_FP (by decide) (by decide) (by decide) (by decide)
    have hsp1_eq : st1.regs R_SP = st.regs R_SP - 8 := by simpa [flattenWords] using hsp1
    have hrel1 : StateRel L decls K env fw aw 1 panSt st1 :=
      stateRel_of_stackMemFrame hadm hrel hok1 hregs1
        (by rw [hsp1_eq, hrel.spEq, BitVec.sub_sub, show (8 : BitVec 64) = BitVec.ofNat 64 8 from rfl, ← BitVec.ofNat_add]; congr 2)
        hspOk1 (by omega) hframe1
    have hc2_1 : CodeAt st1.mem st1.memDomain (curPc + progBytesLen (compileExp L env e1)) (compileExp L env e2) := by
      rw [hok1.memDomain_eq, ← hrel.okBase.memDomain_eq]
      exact codeAt_preserved_by_stackMemFrame (pcExecRange_sub hrange (by omega) (by omega)) hspOk1 hframe1 hc2
    have hspOk2 := stateRel_stackOk hrel1 (by rw [hfp1]; exact hroom2)
    obtain ⟨st2, hrun2, hok2, hpc2, hsp2, hregs2, hws2, hframe2⟩ :=
      compileExp_correct L decls K hadm env fw aw 1 panSt st1 (curPc + progBytesLen (compileExp L env e1))
        e2 (.val (.word w2)) hrel1 hpc1 hc2_1 (pcExecRange_sub hrange (by omega) (by omega)) hwf2
        (by rw [hfp1]; exact hroom2) he2
    have hfp2 : st2.regs R_FP = st.regs R_FP :=
      (hregs2 R_FP (by decide) (by decide) (by decide) (by decide)).trans hfp1
    have hsp2_eq : st2.regs R_SP = st1.regs R_SP - 8 := by simpa [flattenWords] using hsp2
    have hrel2 : StateRel L decls K env fw aw 2 panSt st2 :=
      stateRel_of_stackMemFrame hadm hrel1 hok2 hregs2
        (by rw [hsp2_eq, hrel1.spEq, BitVec.sub_sub, show (8 : BitVec 64) = BitVec.ofNat 64 8 from rfl, ← BitVec.ofNat_add]; congr 2)
        hspOk2 (by rw [hfp1]; omega) hframe2
    have hc3_2 : CodeAt st2.mem st2.memDomain
        (curPc + progBytesLen (compileExp L env e1) + progBytesLen (compileExp L env e2)) (compileExp L env e3) := by
      rw [hok2.memDomain_eq, ← hrel.okBase.memDomain_eq]
      have h12 : CodeAt st1.mem st.memDomain (curPc + progBytesLen (compileExp L env e1) + progBytesLen (compileExp L env e2)) (compileExp L env e3) :=
        codeAt_preserved_by_stackMemFrame (pcExecRange_sub hrange (by omega) (by omega)) hspOk1 hframe1 (by simpa only [Nat.add_assoc] using hc3)
      exact codeAt_preserved_by_stackMemFrame (pcExecRange_sub hrange (by omega) (by omega)) hspOk2 hframe2 h12
    have hspOk3 := stateRel_stackOk hrel2 (by rw [hfp2]; exact hroom3)
    obtain ⟨st3, hrun3, hok3, hpc3, hsp3, hregs3, hws3, hframe3⟩ :=
      compileExp_correct L decls K hadm env fw aw 2 panSt st2
        (curPc + progBytesLen (compileExp L env e1) + progBytesLen (compileExp L env e2))
        e3 (.val (.word w3)) hrel2 hpc2 hc3_2 (pcExecRange_sub hrange (by omega) (by omega)) hwf3
        (by rw [hfp2]; exact hroom3) he3
    have hfp3 : st3.regs R_FP = st.regs R_FP :=
      (hregs3 R_FP (by decide) (by decide) (by decide) (by decide)).trans hfp2
    have hbase3 : st3.regs R_BASE = BitVec.ofNat 64 sourceBase :=
      ((expRegsPreserved_trans (expRegsPreserved_trans hregs1 hregs2) hregs3) R_BASE (by decide) (by decide) (by decide) (by decide)).trans hrel.regBase
    have hgp3 : st3.regs R_GP = BitVec.ofNat 64 heapEnd :=
      ((expRegsPreserved_trans (expRegsPreserved_trans hregs1 hregs2) hregs3) R_GP (by decide) (by decide) (by decide) (by decide)).trans hrel.regGp
    have hsp3_eq : st3.regs R_SP = st2.regs R_SP - 8 := by simpa [flattenWords] using hsp3
    have hrel3 : StateRel L decls K env fw aw 3 panSt st3 :=
      stateRel_of_stackMemFrame hadm hrel2 hok3 hregs3
        (by rw [hsp3_eq, hrel2.spEq, BitVec.sub_sub, show (8 : BitVec 64) = BitVec.ofNat 64 8 from rfl, ← BitVec.ofNat_add]; congr 2)
        hspOk3 (by rw [hfp2]; omega) hframe3
    -- Combine frames `st.mem -> st3.mem`
    let Nmax := max (expStackNeed env e1) (max (1 + expStackNeed env e2) (2 + expStackNeed env e3))
    have hsp1_toNat : (st1.regs R_SP).toNat = (st.regs R_SP).toNat - 8 := by
      rw [hsp1_eq]; have := hspOk1.2.1; simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at this
      rw [BitVec.toNat_sub_of_le (by simp [BitVec.le_def]; omega)]; simp
    have hsp2_toNat : (st2.regs R_SP).toNat = (st1.regs R_SP).toNat - 8 := by
      rw [hsp2_eq]; have := hspOk2.2.1; simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at this
      rw [BitVec.toNat_sub_of_le (by simp [BitVec.le_def]; omega)]; simp
    have hsp3_toNat : (st3.regs R_SP).toNat = (st2.regs R_SP).toNat - 8 := by
      rw [hsp3_eq]; have := hspOk3.2.1; simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at this
      rw [BitVec.toNat_sub_of_le (by simp [BitVec.le_def]; omega)]; simp
    have hspOkComb : StackOk (st.regs R_SP) Nmax := by
      refine ⟨hspOk1.1, ?_, hspOk1.2.2⟩
      have := hspOk1.2.1; have := hspOk2.2.1; have := hspOk3.2.1; omega
    have hsp_geN : 8 * Nmax ≤ (st.regs R_SP).toNat := by
      have := hspOkComb.2.1; simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at this; omega
    have hframe12 : StackMemFrame st.mem st2.mem (st.regs R_SP) (max (expStackNeed env e1) (1 + expStackNeed env e2)) :=
      stackMemFrame_comp (k := 1) (N := max (expStackNeed env e1) (1 + expStackNeed env e2))
        (by omega) hframe1 (by simpa only [Nat.mul_one, show BitVec.ofNat 64 8 = 8 from rfl, ← hsp1_eq] using hframe2)
        (by omega) (by omega)
    have hsp2_from0 : st2.regs R_SP = st.regs R_SP - BitVec.ofNat 64 16 := by
      rw [hsp2_eq, hsp1_eq, BitVec.sub_sub]; rfl
    have hframe13 : StackMemFrame st.mem st3.mem (st.regs R_SP) Nmax :=
      stackMemFrame_comp (k := 2) (N := Nmax) hsp_geN hframe12
        (by simpa only [show 8 * 2 = 16 from rfl, ← hsp2_from0] using hframe3) (by omega) (by omega)
    have hfpPres13 := frame_preserved_of_stackMemFrame hfpB hrel.locals.1
      (by simpa [hrel.spEq] using hframe13) hwsFp hwsRa
    -- Stack words at `st3`: `w3` at `st3.sp`, `w2` at `st2.sp`, `w1` at `st1.sp`
    have hw3_at3 : wordStoredAt st3.mem (st3.regs R_SP) w3 := by
      have := hws3 0 (by simp [flattenWords]); simpa [flattenWords, hsp3_eq] using this
    have hw2_at3 : wordStoredAt st3.mem (st2.regs R_SP) w2 := by
      have hw2_2 : wordStoredAt st2.mem (st2.regs R_SP) w2 := by
        have := hws2 0 (by simp [flattenWords]); simpa [flattenWords, hsp2_eq] using this
      apply wordStoredAt_congr hw2_2
      intro b hb; apply hframe3; right
      rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
        Nat.mod_eq_of_lt (by have := hspOk3.2.2; simp only [ramEnd, ramStart, ramSize] at this; omega : (st2.regs R_SP).toNat + b < 2 ^ 64)]
      omega
    have hw1_at3 : wordStoredAt st3.mem (st1.regs R_SP) w1 := by
      have hw1_1 : wordStoredAt st1.mem (st1.regs R_SP) w1 := by
        have := hws1 0 (by simp [flattenWords]); simpa [flattenWords, hsp1_eq] using this
      apply wordStoredAt_congr hw1_1
      intro b hb
      have hlt1 : (st1.regs R_SP).toNat + b < 2 ^ 64 := by
        have := hspOk2.2.2; simp only [ramEnd, ramStart, ramSize] at this; omega
      have h23 : st3.mem (st1.regs R_SP + BitVec.ofNat 64 b) = st2.mem (st1.regs R_SP + BitVec.ofNat 64 b) := by
        apply hframe3; right
        rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64), Nat.mod_eq_of_lt hlt1]; omega
      have h12 : st2.mem (st1.regs R_SP + BitVec.ofNat 64 b) = st1.mem (st1.regs R_SP + BitVec.ofNat 64 b) := by
        apply hframe2; right
        rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64), Nat.mod_eq_of_lt hlt1]; omega
      exact h23.trans h12
    -- Pop w3 -> R_T3, w2 -> R_T2, w1 -> R_T1
    let pcP3 := curPc + progBytesLen (compileExp L env e1) + progBytesLen (compileExp L env e2) + progBytesLen (compileExp L env e3)
    have hcP3_3 : CodeAt st3.mem st3.memDomain pcP3 (emitPop R_T3) := by
      rw [hok3.memDomain_eq, ← hrel.okBase.memDomain_eq]
      exact codeAt_preserved_by_stackMemFrame (by rw [hbP3]; exact pcExecRange_sub hrange (by omega) (by omega))
        hspOkComb hframe13 (by simpa only [pcP3, Nat.add_assoc] using hcP3)
    have hcP2_3 : CodeAt st3.mem st3.memDomain (pcP3 + 8) (emitPop R_T2) := by
      rw [hok3.memDomain_eq, ← hrel.okBase.memDomain_eq]
      exact codeAt_preserved_by_stackMemFrame (by rw [hbP2]; exact pcExecRange_sub hrange (by omega) (by omega))
        hspOkComb hframe13 (by simpa only [pcP3, Nat.add_assoc] using hcP2)
    have hcP1_3 : CodeAt st3.mem st3.memDomain (pcP3 + 16) (emitPop R_T1) := by
      rw [hok3.memDomain_eq, ← hrel.okBase.memDomain_eq]
      exact codeAt_preserved_by_stackMemFrame (by rw [hbP1]; exact pcExecRange_sub hrange (by omega) (by omega))
        hspOkComb hframe13 (by simpa only [pcP3, Nat.add_assoc, show 8 + 8 = 16 by decide] using hcP1)
    have hcTail_3 : CodeAt st3.mem st3.memDomain (pcP3 + 24)
        [ .inst (.arith (.addCarry R_T0 R_T1 R_T2 R_T3)),
          .inst (.mem .store R_T0 (.addr R_FP (BitVec.ofInt 64 slot.fpOffset))),
          .inst (.mem .store R_T3 (.addr R_FP (BitVec.ofInt 64 (slot.fpOffset - 8)))) ] := by
      rw [hok3.memDomain_eq, ← hrel.okBase.memDomain_eq]
      exact codeAt_preserved_by_stackMemFrame (by rw [hbTail]; exact pcExecRange_sub hrange (by omega) (by omega))
        hspOkComb hframe13 (by simpa only [pcP3, Nat.add_assoc, show 8 + 8 + 8 = 24 by decide] using hcTail)
    have hsp3Ok : StackOk (st3.regs R_SP) 0 := by
      have := stateRel_stackOk (room := 0) hrel3 (by rw [hfp3]; omega); simpa using this
    have hrunP3 := exec_pop decls K hadm st3 panSt.ffi pcP3 R_T3 0 w3 hok3
      (by simpa only [pcP3, Nat.add_assoc] using hpc3) hcP3_3
      (pcExecRange_sub hrange (by omega) (by omega)) (by decide) (by decide) hsp3Ok
      (by have := hspOk1.2.2; omega) hw3_at3
    let st4 := updPc (BitVec.ofNat 64 (pcP3 + 8)) (updReg R_SP (st3.regs R_SP + 8) (updReg R_T3 w3 st3))
    have hok4 : AsmOkBase (mkSubmission decls K) st4 :=
      ⟨hok3.memDomain_eq, hok3.lr_eq, hok3.be_eq, hok3.align_eq, hok3.not_failed⟩
    have hsp4_eq : st4.regs R_SP = st2.regs R_SP := by
      simp only [st4, updPc, updReg, ↓reduceIte, hsp3_eq]
      apply BitVec.eq_of_toNat_eq; simp
    have hrunP2 := exec_pop decls K hadm st4 panSt.ffi (pcP3 + 8) R_T2 0 w2 hok4 rfl hcP2_3
      (pcExecRange_sub hrange (by omega) (by omega)) (by decide) (by decide)
      (by rw [hsp4_eq]; exact ⟨hspOk3.1, by have := hspOk3.2.1; omega, hspOk3.2.2⟩)
      (by rw [hsp4_eq]; have := hspOk1.2.2; omega) (by rw [hsp4_eq]; exact hw2_at3)
    let st5 := updPc (BitVec.ofNat 64 (pcP3 + 16)) (updReg R_SP (st4.regs R_SP + 8) (updReg R_T2 w2 st4))
    have hok5 : AsmOkBase (mkSubmission decls K) st5 :=
      ⟨hok4.memDomain_eq, hok4.lr_eq, hok4.be_eq, hok4.align_eq, hok4.not_failed⟩
    have hsp5_eq : st5.regs R_SP = st1.regs R_SP := by
      simp only [st5, updPc, updReg, ↓reduceIte, hsp4_eq, hsp2_eq]
      apply BitVec.eq_of_toNat_eq; simp
    have hrunP1 := exec_pop decls K hadm st5 panSt.ffi (pcP3 + 16) R_T1 0 w1 hok5 rfl hcP1_3
      (pcExecRange_sub hrange (by omega) (by omega)) (by decide) (by decide)
      (by rw [hsp5_eq]; exact ⟨hspOk2.1, by have := hspOk2.2.1; omega, hspOk2.2.2⟩)
      (by rw [hsp5_eq]; have := hspOk1.2.2; omega) (by rw [hsp5_eq]; exact hw1_at3)
    let st6 := updPc (BitVec.ofNat 64 (pcP3 + 24)) (updReg R_SP (st5.regs R_SP + 8) (updReg R_T1 w1 st5))
    have hok6 : AsmOkBase (mkSubmission decls K) st6 :=
      ⟨hok5.memDomain_eq, hok5.lr_eq, hok5.be_eq, hok5.align_eq, hok5.not_failed⟩
    have hsp6_eq : st6.regs R_SP = st.regs R_SP := by
      simp only [st6, updPc, updReg, ↓reduceIte, hsp5_eq, hsp1_eq]
      apply BitVec.eq_of_toNat_eq; simp
    -- Step 4: `addCarry R_T0 R_T1 R_T2 R_T3`
    obtain ⟨hcAC, hcS01⟩ := codeAt_cons.mp hcTail_3
    rw [hbAC] at hcS01
    obtain ⟨hcS0, hcS1⟩ := codeAt_cons.mp hcS01
    rw [hbS0] at hcS1
    have hrunAC := exec_addCarry decls K st6 panSt.ffi (pcP3 + 24) R_T0 R_T1 R_T2 R_T3
      hok6 rfl (codeAt_cons.mpr ⟨hcAC, codeAt_nil _ _ _⟩)
      (pcExecRange_sub hrange (by omega) (by omega))
      (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
    have ht1_6 : st6.regs R_T1 = w1 := by simp [st6, updPc, updReg, show R_T1 ≠ R_SP by decide]
    have ht2_6 : st6.regs R_T2 = w2 := by simp [st6, st5, updPc, updReg, show R_T2 ≠ R_SP by decide, show R_T2 ≠ R_T1 by decide]
    have ht3_6 : st6.regs R_T3 = w3 := by
      simp [st6, st5, st4, updPc, updReg, show R_T3 ≠ R_SP by decide, show R_T3 ≠ R_T1 by decide, show R_T3 ≠ R_T2 by decide]
    let cin : Nat := if w3 = 0 then 0 else 1
    let total := w1.toNat + w2.toNat + cin
    have hresEq : (wordAddCarryHOL w1 w2 w3).1 = w1 + w2 + BitVec.ofNat 64 cin := by
      unfold wordAddCarryHOL
      have hbeq : (w3 == 0) = decide (w3 = 0) := by cases h : (w3 == 0) <;> simp_all
      have hcin : (if (w3 == 0) = true then 0 else 1) = cin := by dsimp [cin]; by_cases h : w3 = 0 <;> simp [h]
      simp only [hcin]
      rw [BitVec.ofNat_add, BitVec.ofNat_add, BitVec.ofNat_toNat, BitVec.ofNat_toNat,
        BitVec.setWidth_eq, BitVec.setWidth_eq]
    have hcoEq : (wordAddCarryHOL w1 w2 w3).2 = if 2 ^ 64 ≤ total then 1 else 0 := by
      unfold wordAddCarryHOL
      have hcin : (if (w3 == 0) = true then 0 else 1) = cin := by dsimp [cin]; by_cases h : w3 = 0 <;> simp [h]
      simp only [hcin]; rfl
    let st7 := updPc (BitVec.ofNat 64 (pcP3 + 48))
      (updReg R_T3 (wordAddCarryHOL w1 w2 w3).2 (updReg R_T0 (wordAddCarryHOL w1 w2 w3).1 st6))
    have hrunAC' : AsmRun (mkSubmission decls K) st6 panSt.ffi 6 st7 panSt.ffi := by
      have hpcEq : pcP3 + 24 + 24 = pcP3 + 48 := by omega
      dsimp only at hrunAC
      rw [hpcEq, ht1_6, ht2_6, ht3_6] at hrunAC
      change AsmRun (mkSubmission decls K) st6 panSt.ffi 6
        (updPc (BitVec.ofNat 64 (pcP3 + 48))
          (updReg R_T3 (if 2 ^ 64 ≤ total then 1 else 0)
            (updReg R_T0 (w1 + w2 + BitVec.ofNat 64 cin) st6))) panSt.ffi at hrunAC
      rw [← hresEq, ← hcoEq] at hrunAC
      exact hrunAC
    have hok7 : AsmOkBase (mkSubmission decls K) st7 := by
      refine ⟨?_, ?_, ?_, ?_, ?_⟩
      · exact hok6.memDomain_eq
      · exact hok6.lr_eq
      · exact hok6.be_eq
      · exact hok6.align_eq
      · exact hok6.not_failed
    -- Step 5: store `(resW, coW)` to `[R_FP + slot.fpOffset]` and `[R_FP + slot.fpOffset - 8]`
    have hslotMem : slot ∈ env := List.mem_of_find?_eq_some hlu
    have hslotIn : SlotInRange (st.regs R_FP) fw aw slot := hrel.locals.1 slot hslotMem
    have hsw2 : shapeWords slot.shape = 2 := by rw [hshSlot]; rfl
    have hfp7 : st7.regs R_FP = st.regs R_FP := by
      simp [st7, st6, st5, st4, updPc, updReg, show R_FP ≠ R_T3 by decide, show R_FP ≠ R_T0 by decide,
        show R_FP ≠ R_SP by decide, show R_FP ≠ R_T1 by decide, show R_FP ≠ R_T2 by decide, hfp3]
    obtain ⟨hoff0, hal0, _, _, hstk0, hram0, hdom0⟩ :=
      slotWord_addr_props hadm hrel.fpAligned hfpB hslotIn 0 (by omega)
    obtain ⟨hoff1, hal1, _, _, hstk1, hram1, hdom1⟩ :=
      slotWord_addr_props hadm hrel.fpAligned hfpB hslotIn 1 (by omega)
    simp only [Nat.cast_zero, mul_zero, sub_zero] at hoff0 hal0 hstk0 hram0 hdom0
    simp only [Nat.cast_one, mul_one] at hoff1 hal1 hstk1 hram1 hdom1
    have hrunS0 := exec_store64 decls K st7 panSt.ffi (pcP3 + 48) R_T0 R_FP (BitVec.ofInt 64 slot.fpOffset)
      hok7 rfl (codeAt_cons.mpr ⟨hcS0, codeAt_nil _ _ _⟩)
      (pcExecRange_sub hrange (by omega) (by omega)) (by decide) (by decide) hoff0
      (by rwa [hfp7]) (by intro b hb; rw [hfp7, hok7.memDomain_eq]; exact hdom0 b hb)
    let addr0 := st.regs R_FP + BitVec.ofInt 64 slot.fpOffset
    let addr1 := st.regs R_FP + BitVec.ofInt 64 (slot.fpOffset - 8)
    let mem8 := memWriteWord64 st3.mem addr0 (wordAddCarryHOL w1 w2 w3).1
    let st8 := updPc (BitVec.ofNat 64 (pcP3 + 52)) { st7 with mem := mem8 }
    have hrunS0' : AsmRun (mkSubmission decls K) st7 panSt.ffi 1 st8 panSt.ffi := by
      have ht0_7 : st7.regs R_T0 = (wordAddCarryHOL w1 w2 w3).1 := by
        simp [st7, updPc, updReg, show R_T0 ≠ R_T3 by decide]
      have hpcEq : pcP3 + 48 + 4 = pcP3 + 52 := by omega
      rw [hpcEq, hfp7, ht0_7] at hrunS0; exact hrunS0
    have hok8 : AsmOkBase (mkSubmission decls K) st8 :=
      ⟨hok7.memDomain_eq, hok7.lr_eq, hok7.be_eq, hok7.align_eq, hok7.not_failed⟩
    have hcS1_8 : CodeAt st8.mem st8.memDomain (pcP3 + 52)
        [.inst (.mem .store R_T3 (.addr R_FP (BitVec.ofInt 64 (slot.fpOffset - 8))))] := by
      have hr : PcExecRange (pcP3 + 52) 4 := pcExecRange_sub hrange (by omega) (by omega)
      have hlo_c : initialPc ≤ pcP3 + 52 := by
        rcases hr with ⟨x, _⟩ | ⟨x, _⟩; exact x; simp only [bootstrapAnchorPc, initialPc] at x ⊢; omega
      have hhi_c : pcP3 + 52 + progBytesLen [.inst (.mem .store R_T3 (.addr R_FP (BitVec.ofInt 64 (slot.fpOffset - 8))))] ≤
          initialPc + codeSizeLimit := by
        rw [progBytesLen_cons, progBytesLen_nil, Nat.add_zero, hbS1]
        rcases hr with ⟨_, b⟩ | ⟨_, b⟩; simp only [bootstrapAnchorPc, initialPc, codeSizeLimit, ffiOffset] at b ⊢; omega; exact b
      rw [hok8.memDomain_eq, ← hok7.memDomain_eq]
      apply codeAt_preserved_by_ram_write hlo_c hhi_c
        (by change CodeAt st3.mem st3.memDomain (pcP3 + 52) _; simpa only [show pcP3 + 24 + 24 + 4 = pcP3 + 52 by omega] using hcS1)
      intro x hx
      apply memWriteWord64_preserves_lt (lo := stackStart) hstk0
        (by simp only [ramEnd, ramStart, ramSize] at hram0; omega)
      have hd := regions_disjoint; simp only [heapStart] at hd; omega
    have hrunS1 := exec_store64 decls K st8 panSt.ffi (pcP3 + 52) R_T3 R_FP (BitVec.ofInt 64 (slot.fpOffset - 8))
      hok8 rfl hcS1_8 (pcExecRange_sub hrange (by omega) (by omega)) (by decide) (by decide) hoff1
      (by change (st7.regs R_FP + _).toNat % 8 = 0; rwa [hfp7])
      (by intro b hb; change st8.memDomain (st7.regs R_FP + _ + _); rw [hfp7, hok8.memDomain_eq]; exact hdom1 b hb)
    let mem9 := memWriteWord64 mem8 addr1 (wordAddCarryHOL w1 w2 w3).2
    let st9 := updPc (BitVec.ofNat 64 (pcP3 + 56)) { st8 with mem := mem9 }
    have hrunS1' : AsmRun (mkSubmission decls K) st8 panSt.ffi 1 st9 panSt.ffi := by
      have ht3_8 : st8.regs R_T3 = (wordAddCarryHOL w1 w2 w3).2 := by simp [st8, st7, updPc, updReg]
      have hfp8 : st8.regs R_FP = st.regs R_FP := hfp7
      have hpcEq : pcP3 + 52 + 4 = pcP3 + 56 := by omega
      rw [hpcEq, hfp8, ht3_8] at hrunS1; exact hrunS1
    -- Apply `mem_write_active_slot_preserves`!
    let resVal : ValueHOL 64 := .rStruct [.val (.word (wordAddCarryHOL w1 w2 w3).1), .val (.word (wordAddCarryHOL w1 w2 w3).2)]
    have hshRes : shapeOfHOLExact resVal = slot.shape := by rw [hshSlot]; simp [resVal, shapeOfHOLExact]
    have hflatRes : flattenWords resVal = [(wordAddCarryHOL w1 w2 w3).1, (wordAddCarryHOL w1 w2 w3).2] := rfl
    have hwritten9 : ∀ (i : Nat) (hi : i < (flattenWords resVal).length),
        wordStoredAt mem9 (st.regs R_FP + BitVec.ofInt 64 (slot.fpOffset + (-8) * (i : Int)))
          (flattenWords resVal)[i] := by
      intro i hi
      have hlen2 : (flattenWords resVal).length = 2 := by rw [hflatRes]; rfl
      have h01 : i = 0 ∨ i = 1 := by omega
      rcases h01 with rfl | rfl
      · simp only [Nat.cast_zero, mul_zero, add_zero]
        change wordStoredAt mem9 _ (wordAddCarryHOL w1 w2 w3).1
        apply wordStoredAt_congr (wordStoredAt_memWriteWord64 st3.mem addr0 _)
        intro b hb
        apply memWriteWord64_other
        intro bj hbj
        have hne := slot_byte_ne_of_off_ne hfpB hslotIn hslotIn (j1 := 0) (j2 := 1) (by omega) (by omega) (by omega) hb hbj
        simpa only [Nat.cast_zero, mul_zero, sub_zero, Nat.cast_one, mul_one] using hne
      · simp only [Nat.cast_one, mul_one]
        change wordStoredAt mem9 _ (wordAddCarryHOL w1 w2 w3).2
        have heq : slot.fpOffset + -8 = slot.fpOffset - 8 := by omega
        rw [heq]; exact wordStoredAt_memWriteWord64 mem8 addr1 _
    have hother9 : ∀ a : BitVec 64,
        (∀ i : Nat, i < shapeWords slot.shape → ∀ b : Nat, b < 8 →
          a ≠ st.regs R_FP + BitVec.ofInt 64 (slot.fpOffset + (-8) * (i : Int)) + BitVec.ofNat 64 b) →
        mem9 a = st3.mem a := by
      intro a ha
      have h1 : mem9 a = mem8 a := by
        apply memWriteWord64_other
        intro b hb
        have := ha 1 (by omega) b hb
        simpa only [Nat.cast_one, mul_one, show slot.fpOffset + -8 = slot.fpOffset - 8 by omega] using this
      have h0 : mem8 a = st3.mem a := by
        apply memWriteWord64_other
        intro b hb
        have := ha 0 (by omega) b hb
        simpa only [Nat.cast_zero, mul_zero, add_zero] using this
      exact h1.trans h0
    have hloc3_fp : LocalEnvRel env (st.regs R_FP) fw aw panSt.locals st3.mem := by
      have hl := hrel3.locals; rwa [hfp3] at hl
    obtain ⟨hcode9, hord9, hglobs9, hloc9, hwsFp9, hwsRa9, hcall9, hshad9⟩ :=
      mem_write_active_slot_preserves hadm hfpB hrel3.codeLoaded hrel3.ordMem hrel3.globs
        hloc3_fp hfpPres13.1 hfpPres13.2.1 hlu hshRes hwritten9 hother9
    have hfp9 : st9.regs R_FP = st.regs R_FP := hfp7
    have hsp9 : st9.regs R_SP = st.regs R_FP - BitVec.ofNat 64 (8 * (fw + 0)) := by
      have : st9.regs R_SP = st6.regs R_SP := by
        simp [st9, st8, st7, updPc, updReg, show R_SP ≠ R_T3 by decide, show R_SP ≠ R_T0 by decide]
      rw [this, hsp6_eq, hrel.spEq]
    have hrel9 : StateRel L decls K env fw aw 0 (setVarHOLFinite v resVal panSt) st9 :=
      ⟨⟨hok8.memDomain_eq, hok8.lr_eq, hok8.be_eq, hok8.align_eq, hok8.not_failed⟩,
        hcode9,
        by simp [st9, st8, st7, st6, st5, st4, updPc, updReg, show R_BASE ≠ R_T3 by decide,
          show R_BASE ≠ R_T0 by decide, show R_BASE ≠ R_SP by decide, show R_BASE ≠ R_T1 by decide,
          show R_BASE ≠ R_T2 by decide, hbase3],
        by simp [st9, st8, st7, st6, st5, st4, updPc, updReg, show R_GP ≠ R_T3 by decide,
          show R_GP ≠ R_T0 by decide, show R_GP ≠ R_SP by decide, show R_GP ≠ R_T1 by decide,
          show R_GP ≠ R_T2 by decide, hgp3],
        by rw [hfp9]; exact hrel.fpAligned, by rw [hfp9]; exact hrel.fpBounds,
        by rw [hfp9]; exact hsp9, hord9, hglobs9, by rw [hfp9]; exact hloc9, hrel.declsOk⟩
    refine ⟨st9, ?_, hrel9, ?_, hfp9, hwsFp9, hwsRa9,
      callerStackPreserved_trans hfpPres13.2.2.1 hcall9,
      shadowedMemPreserved_trans hfpPres13.2.2.2 hshad9⟩
    · have hcomb := AsmRun.trans (AsmRun.trans (AsmRun.trans (AsmRun.trans (AsmRun.trans (AsmRun.trans (AsmRun.trans (AsmRun.trans hrun1 hrun2) hrun3) hrunP3) hrunP2) hrunP1) hrunAC') hrunS0') hrunS1'
      change AsmRun (mkSubmission decls K) st panSt.ffi
        (progStepsLen (compileExp L env e1) + progStepsLen (compileExp L env e2) + progStepsLen (compileExp L env e3) + 14)
        st9 panSt.ffi
      simpa only [Nat.add_assoc, show 2 + (2 + (2 + (6 + (1 + 1)))) = 14 from rfl] using hcomb
    · simp only [st9, updPc, pcP3, stmtBytes, hlu]
      rw [hbP3, hbP2, hbP1, hbAC, hbS0, hbS1]; congr 1; omega

/-! ## 10. `.shMemLoad .opW .local v addr` -/

theorem exec_stmt_shMemLoad {σ : Type} (L : ProgLayout) (decls : List (DeclHOL 64)) (K : NatE)
    (hadm : (mkSubmission decls K).Admitted)
    (hanch : L.anchorPc = bootstrapAnchorPc)
    (env : LocalEnv) (nextSlot fw aw curPc epiPc : Nat) (breakPc : Option Nat)
    (savedFp savedRa : BitVec 64)
    (panSt : PanSemStateFiniteExact 64 σ) (st : AsmState 64)
    [DecidablePred panSt.memaddrs] [DecidablePred panSt.shMemaddrs]
    (v : MlS) (addrExp : ExpHOL 64) (addr : BitVec 64)
    (hrel : StateRel L decls K env fw aw 0 panSt st)
    (hpc : st.pc = BitVec.ofNat 64 curPc)
    (hcode : CodeAt st.mem st.memDomain curPc
      (compileStmt L env nextSlot curPc epiPc breakPc (.shMemLoad .opW .local v addrExp)))
    (hrange : PcExecRange curPc (stmtBytes L env nextSlot (.shMemLoad .opW .local v addrExp)))
    (hcur4 : curPc % 4 = 0)
    (hwf : stmtWf L env nextSlot breakPc.isSome (.shMemLoad .opW .local v addrExp) = true)
    (hroom : stackStart + 8 * (fw + expStackNeed env addrExp) ≤ (st.regs R_FP).toNat)
    (heval : panSt.evalHOLFinite addrExp = some (.val (.word addr)))
    (hshared : panSt.shMemaddrs addr)
    (hwsFp : wordStoredAt st.mem (st.regs R_FP) savedFp)
    (hwsRa : wordStoredAt st.mem (st.regs R_FP + 8) savedRa) :
    let loaded := shMemLoadHOLFiniteExact panSt .local v addr (nbOpHOL .opW)
    StmtPost L decls K env nextSlot fw aw curPc epiPc breakPc
      (.shMemLoad .opW .local v addrExp) savedFp savedRa
      panSt st (stmtStraightSteps L env nextSlot (.shMemLoad .opW .local v addrExp))
      loaded.1 loaded.2 := by
  simp only [stmtWf] at hwf
  cases hlu : env.lookup v with
  | none => simp [hlu] at hwf
  | some slot =>
    rw [hlu] at hwf; dsimp only at hwf
    simp only [Bool.and_eq_true, decide_eq_true_eq] at hwf
    obtain ⟨hshSlot, hwfA⟩ := hwf
    have hsharedDom : sharedDomain addr := by rwa [hrel.declsOk.2.2.1] at hshared
    simp only [compileStmt, stmtBytes, stmtStraightSteps, hlu] at hcode hrange ⊢
    have hbPop : progBytesLen (emitPop R_A0) = 8 := by decide
    have hbCall : progBytesLen (emitCall (curPc + progBytesLen (compileExp L env addrExp ++ emitPop R_A0)) L.mmioReadWPc) = 8 :=
      emitCall_bytes _ _
    have hbSt : instBytes (.inst (.mem .store R_A0 (.addr R_FP (BitVec.ofInt 64 slot.fpOffset)))) = 4 := by
      simp [instBytes, riscvEnc, riscvAst, riscvMemop, riscvEncode]
    rw [codeAt_append, codeAt_append, codeAt_append] at hcode
    obtain ⟨⟨⟨hcA, hcPop⟩, hcCall⟩, hcSt⟩ := hcode
    rw [progBytesLen_append, hbPop] at hcCall
    rw [progBytesLen_append, progBytesLen_append, hbPop, emitCall_bytes] at hcSt
    rw [hbPop, hbSt] at hrange
    -- Step 1: evaluate `addrExp`
    have hspOk := stateRel_stackOk hrel (by simpa using hroom)
    have hfpB : stackStart + 8 * fw ≤ (st.regs R_FP).toNat ∧ (st.regs R_FP).toNat + 16 + 8 * aw ≤ ramEnd :=
      ⟨by have := hrel.fpBounds.1; omega, hrel.fpBounds.2⟩
    have h1LeA : 1 ≤ expStackNeed env addrExp := by
      have := expOutWords_le_stackNeed L env addrExp hwfA
      obtain ⟨s, hi, hs, _⟩ := evalHOLFinite_shape hrel addrExp hwfA _ heval
      simp only [shapeOfHOLExact] at hs; subst hs; simp only [expOutWords, hi, shapeWords] at this; omega
    obtain ⟨st1, hrun1, hok1, hpc1, hsp1, hregs1, hws1, hframe1⟩ :=
      compileExp_correct L decls K hadm env fw aw 0 panSt st curPc addrExp (.val (.word addr)) hrel hpc hcA
        (pcExecRange_sub hrange (Nat.le_refl _) (by omega)) hwfA (by simpa using hroom) heval
    have hfp1 : st1.regs R_FP = st.regs R_FP := hregs1 R_FP (by decide) (by decide) (by decide) (by decide)
    have hbase1 : st1.regs R_BASE = BitVec.ofNat 64 sourceBase :=
      (hregs1 R_BASE (by decide) (by decide) (by decide) (by decide)).trans hrel.regBase
    have hgp1 : st1.regs R_GP = BitVec.ofNat 64 heapEnd :=
      (hregs1 R_GP (by decide) (by decide) (by decide) (by decide)).trans hrel.regGp
    have hsp1_eq : st1.regs R_SP = st.regs R_SP - 8 := by simpa [flattenWords] using hsp1
    have hrel1 : StateRel L decls K env fw aw 1 panSt st1 :=
      stateRel_of_stackMemFrame hadm hrel hok1 hregs1
        (by rw [hsp1_eq, hrel.spEq, BitVec.sub_sub, show (8 : BitVec 64) = BitVec.ofNat 64 8 from rfl, ← BitVec.ofNat_add]; congr 2)
        hspOk (by omega) hframe1
    have hfpPres1 := frame_preserved_of_stackMemFrame hfpB hrel.locals.1
      (by simpa [hrel.spEq] using hframe1) hwsFp hwsRa
    -- Step 2: pop `addr` into `R_A0`
    let pcPop := curPc + progBytesLen (compileExp L env addrExp)
    have hcPop1 : CodeAt st1.mem st1.memDomain pcPop (emitPop R_A0) := by
      rw [hok1.memDomain_eq, ← hrel.okBase.memDomain_eq]
      exact codeAt_preserved_by_stackMemFrame (by rw [hbPop]; exact pcExecRange_sub hrange (by omega) (by omega))
        hspOk hframe1 hcPop
    have hsp1Ok : StackOk (st1.regs R_SP) 0 := by
      have := stateRel_stackOk (room := 0) hrel1 (by rw [hfp1]; omega); simpa using this
    have hsp1_toNat : (st1.regs R_SP).toNat = (st.regs R_SP).toNat - 8 := by
      rw [hsp1_eq]; have := hspOk.2.1; simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at this
      rw [BitVec.toNat_sub_of_le (by simp [BitVec.le_def]; omega)]; simp
    have hw1 : wordStoredAt st1.mem (st1.regs R_SP) addr := by
      have := hws1 0 (by simp [flattenWords]); simpa [flattenWords, hsp1_eq] using this
    have hrunPop := exec_pop decls K hadm st1 panSt.ffi pcPop R_A0 0 addr hok1 hpc1 hcPop1
      (pcExecRange_sub hrange (by omega) (by omega)) (by decide) (by decide) hsp1Ok
      (by rw [hsp1_toNat]; have := hspOk.2.2; omega) hw1
    let st2 := updPc (BitVec.ofNat 64 (pcPop + 8)) (updReg R_SP (st1.regs R_SP + 8) (updReg R_A0 addr st1))
    have hok2 : AsmOkBase (mkSubmission decls K) st2 :=
      ⟨hok1.memDomain_eq, hok1.lr_eq, hok1.be_eq, hok1.align_eq, hok1.not_failed⟩
    have hsp2_eq : st2.regs R_SP = st.regs R_SP := by
      simp only [st2, updPc, updReg, ↓reduceIte, hsp1_eq]
      apply BitVec.eq_of_toNat_eq; simp
    have ha0_2 : st2.regs R_A0 = addr := by simp [st2, updPc, updReg, show R_A0 ≠ R_SP by decide]
    -- Step 3: MMIO call at `pcCall = pcPop + 8`
    let pcCall := pcPop + 8
    have hstubEq : L.mmioReadWPc = bootstrapAnchorPc := by unfold ProgLayout.mmioReadWPc; exact hanch
    have hpcCall4 : pcCall % 4 = 0 := by
      have h4 := progBytesLen_eq_four_mul_steps (compileExp L env addrExp)
      dsimp only [pcCall, pcPop]; omega
    have hrangeCall : PcExecRange pcCall 8 := pcExecRange_sub hrange (by omega) (by omega)
    have hoffCall : asmJumpOffsetOkExact riscvConfig
        (BitVec.ofNat 64 bootstrapAnchorPc - BitVec.ofNat 64 pcCall) = true := by
      apply asmJumpOffsetOk_of_diff _ (by decide) hpcCall4 (by decide) _
      · rcases hrangeCall with ⟨_, b⟩ | ⟨_, b⟩ <;> simp only [bootstrapAnchorPc, initialPc, codeSizeLimit, ffiOffset] at b ⊢ <;> omega
      · rcases hrangeCall with ⟨a, b⟩ | ⟨a, b⟩
        · left; simp only [bootstrapAnchorPc, initialPc, ffiOffset] at a b ⊢; omega
        · right; simp only [bootstrapAnchorPc, initialPc, codeSizeLimit] at a b ⊢; omega
    have hcCall2 : CodeAt st2.mem st2.memDomain pcCall (emitCall pcCall bootstrapAnchorPc) := by
      rw [hok2.memDomain_eq, ← hrel.okBase.memDomain_eq]
      have h1 := codeAt_preserved_by_stackMemFrame (by rw [emitCall_bytes pcCall bootstrapAnchorPc]; exact hrangeCall)
        hspOk hframe1 (by simpa only [pcCall, pcPop, hstubEq, Nat.add_assoc] using hcCall)
      exact h1
    -- Split on `callFFIHOL` result in `shMemLoadHOLFiniteExact`
    unfold shMemLoadHOLFiniteExact
    have hnb0 : nbOpHOL .opW = 0 := rfl
    rw [hnb0, if_pos rfl, if_pos hshared]
    cases hffi : callFFIHOL panSt.ffi (.sharedMem .mappedRead) [BitVec.ofNat 8 0] (panWordToBytesHOL addr false) with
    | final ev =>
      have hmmioF := exec_mmioReadW_final decls K st2 panSt.ffi ev pcCall hok2 rfl hcCall2
        hrel1.codeLoaded.2.1 hrangeCall hoffCall (by rwa [ha0_2]) (by rwa [ha0_2])
      exact (AsmRun.transHalt (AsmRun.trans hrun1 hrunPop) hmmioF).weaken (by omega)
    | ret newFfi newBytes =>
      obtain ⟨ra', hmmioR⟩ := exec_mmioReadW_ret decls K st2 panSt.ffi newFfi newBytes pcCall hok2 rfl hcCall2
        hrel1.codeLoaded.2.1 hrangeCall hpcCall4 hoffCall (by rwa [ha0_2]) (by rwa [ha0_2])
      let resW : BitVec 64 := panWordOfBytesHOL false 0 newBytes
      let st3 := updPc (BitVec.ofNat 64 (pcCall + 8)) (updReg R_A0 resW (updReg R_RA ra' st2))
      have hok3 : AsmOkBase (mkSubmission decls K) st3 :=
        ⟨hok2.memDomain_eq, hok2.lr_eq, hok2.be_eq, hok2.align_eq, hok2.not_failed⟩
      -- Step 4: store `R_A0` (`resW`) into `[R_FP + slot.fpOffset]`
      have hcSt3 : CodeAt st3.mem st3.memDomain (pcCall + 8)
          [.inst (.mem .store R_A0 (.addr R_FP (BitVec.ofInt 64 slot.fpOffset)))] := by
        rw [hok3.memDomain_eq, ← hrel.okBase.memDomain_eq]
        exact codeAt_preserved_by_stackMemFrame
          (by rw [progBytesLen_cons, progBytesLen_nil, Nat.add_zero, hbSt]; exact pcExecRange_sub hrange (by omega) (by omega))
          hspOk hframe1 (by simpa only [pcCall, pcPop, Nat.add_assoc] using hcSt)
      have hslotMem : slot ∈ env := List.mem_of_find?_eq_some hlu
      have hslotIn : SlotInRange (st.regs R_FP) fw aw slot := hrel.locals.1 slot hslotMem
      have hsw1 : shapeWords slot.shape = 1 := by rw [hshSlot]; rfl
      have hfp3 : st3.regs R_FP = st.regs R_FP := by
        simp [st3, st2, updPc, updReg, show R_FP ≠ R_A0 by decide, show R_FP ≠ R_RA by decide,
          show R_FP ≠ R_SP by decide, hfp1]
      obtain ⟨hoff0, hal0, _, _, _, _, hdom0⟩ :=
        slotWord_addr_props hadm hrel.fpAligned hfpB hslotIn 0 (by omega)
      simp only [Nat.cast_zero, mul_zero, sub_zero] at hoff0 hal0 hdom0
      have hrunSt := exec_store64 decls K st3 newFfi (pcCall + 8) R_A0 R_FP (BitVec.ofInt 64 slot.fpOffset)
        hok3 rfl hcSt3 (pcExecRange_sub hrange (by omega) (by omega)) (by decide) (by decide) hoff0
        (by rwa [hfp3]) (by intro b hb; rw [hfp3, hok3.memDomain_eq]; exact hdom0 b hb)
      let addr0 := st.regs R_FP + BitVec.ofInt 64 slot.fpOffset
      let mem4 := memWriteWord64 st1.mem addr0 resW
      let st4 := updPc (BitVec.ofNat 64 (pcCall + 8 + 4)) { st3 with mem := mem4 }
      have hrunSt' : AsmRun (mkSubmission decls K) st3 newFfi 1 st4 newFfi := by
        have ha0_3 : st3.regs R_A0 = resW := by simp [st3, updPc, updReg]
        rw [hfp3, ha0_3] at hrunSt; exact hrunSt
      have hloc1_fp : LocalEnvRel env (st.regs R_FP) fw aw panSt.locals st1.mem := by
        have hl := hrel1.locals; rwa [hfp1] at hl
      obtain ⟨hcode4, hord4, hglobs4, hloc4, hwsFp4, hwsRa4, hcall4, hshad4⟩ :=
        mem_write_active_slot_preserves (mem2 := mem4) hadm hfpB hrel1.codeLoaded hrel1.ordMem hrel1.globs
          hloc1_fp hfpPres1.1 hfpPres1.2.1 hlu
          (by rw [hshSlot]; simp [shapeOfHOLExact] : shapeOfHOLExact (.val (.word resW)) = slot.shape)
          (by
            intro i hi; simp only [flattenWords, List.length_singleton] at hi
            have hi0 : i = 0 := Nat.lt_one_iff.mp hi
            subst hi0
            simpa only [flattenWords, List.getElem_singleton, Nat.cast_zero, mul_zero, add_zero] using
              wordStoredAt_memWriteWord64 st1.mem addr0 resW)
          (by
            intro a ha; apply memWriteWord64_other; intro b hb
            have := ha 0 (by omega) b hb; simpa only [Nat.cast_zero, mul_zero, add_zero] using this)
      have hsp4 : st4.regs R_SP = st.regs R_FP - BitVec.ofNat 64 (8 * (fw + 0)) := by
        have : st4.regs R_SP = st2.regs R_SP := by
          simp [st4, st3, updPc, updReg, show R_SP ≠ R_A0 by decide, show R_SP ≠ R_RA by decide]
        rw [this, hsp2_eq, hrel.spEq]
      have hfp4 : st4.regs R_FP = st.regs R_FP := hfp3
      have hrel4 : StateRel L decls K env fw aw 0
          (setKvarFfiHOLFinite .local v (.val (.word resW)) panSt newFfi) st4 :=
        ⟨⟨hok3.memDomain_eq, hok3.lr_eq, hok3.be_eq, hok3.align_eq, hok3.not_failed⟩,
          hcode4,
          by simp [st4, st3, st2, updPc, updReg, show R_BASE ≠ R_A0 by decide,
            show R_BASE ≠ R_RA by decide, show R_BASE ≠ R_SP by decide, hbase1],
          by simp [st4, st3, st2, updPc, updReg, show R_GP ≠ R_A0 by decide,
            show R_GP ≠ R_RA by decide, show R_GP ≠ R_SP by decide, hgp1],
          by rw [hfp4]; exact hrel.fpAligned, by rw [hfp4]; exact hrel.fpBounds,
          by rw [hfp4]; exact hsp4, hord4, hglobs4,
          by change LocalEnvRel env (st4.regs R_FP) fw aw (setVarHOLFinite v (.val (.word resW)) panSt).locals mem4
             rw [hfp4]; exact hloc4,
          hrel.declsOk⟩
      refine ⟨st4, ?_, hrel4, ?_, hfp3, hwsFp4, hwsRa4,
        callerStackPreserved_trans hfpPres1.2.2.1 hcall4,
        shadowedMemPreserved_trans hfpPres1.2.2.2 hshad4⟩
      · have hcomb := AsmRun.trans (AsmRun.trans (AsmRun.trans hrun1 hrunPop) hmmioR) hrunSt'
        change AsmRun (mkSubmission decls K) st panSt.ffi
          (progStepsLen (compileExp L env addrExp) + 8) st4 newFfi
        simpa only [Nat.add_assoc, show 2 + (5 + 1) = 8 from rfl] using hcomb
      · simp only [st4, updPc, pcCall, pcPop, stmtBytes, hlu, hbPop, hbSt, Nat.add_assoc]

/-! ## 11. `.shMemStore opSize addr val` -/

theorem exec_stmt_shMemStore {σ : Type} (L : ProgLayout) (decls : List (DeclHOL 64)) (K : NatE)
    (hadm : (mkSubmission decls K).Admitted)
    (hanch : L.anchorPc = bootstrapAnchorPc)
    (env : LocalEnv) (nextSlot fw aw curPc epiPc : Nat) (breakPc : Option Nat)
    (savedFp savedRa : BitVec 64)
    (panSt : PanSemStateFiniteExact 64 σ) (st : AsmState 64)
    [DecidablePred panSt.memaddrs] [DecidablePred panSt.shMemaddrs]
    (opSize : OpSize) (addrExp valExp : ExpHOL 64) (addr valW : BitVec 64)
    (hrel : StateRel L decls K env fw aw 0 panSt st)
    (hpc : st.pc = BitVec.ofNat 64 curPc)
    (hcode : CodeAt st.mem st.memDomain curPc
      (compileStmt L env nextSlot curPc epiPc breakPc (.shMemStore opSize addrExp valExp)))
    (hrange : PcExecRange curPc (stmtBytes L env nextSlot (.shMemStore opSize addrExp valExp)))
    (hcur4 : curPc % 4 = 0)
    (hwf : stmtWf L env nextSlot breakPc.isSome (.shMemStore opSize addrExp valExp) = true)
    (hroomA : stackStart + 8 * (fw + expStackNeed env addrExp) ≤ (st.regs R_FP).toNat)
    (hroomV : stackStart + 8 * (fw + 1 + expStackNeed env valExp) ≤ (st.regs R_FP).toNat)
    (hevalA : panSt.evalHOLFinite addrExp = some (.val (.word addr)))
    (hevalV : panSt.evalHOLFinite valExp = some (.val (.word valW)))
    (hwsFp : wordStoredAt st.mem (st.regs R_FP) savedFp)
    (hwsRa : wordStoredAt st.mem (st.regs R_FP + 8) savedRa)
    (hgood : (shMemStoreHOLExact panSt.toExact valW addr (nbOpHOL opSize)).1 ≠ some .error) :
    let out := shMemStoreHOLExact panSt.toExact valW addr (nbOpHOL opSize)
    StmtPost L decls K env nextSlot fw aw curPc epiPc breakPc
      (.shMemStore opSize addrExp valExp) savedFp savedRa
      panSt st (stmtStraightSteps L env nextSlot (.shMemStore opSize addrExp valExp))
      out.1 (ofExact out.2 (shMemStoreHOLExact_finiteSupport panSt.toExact valW addr (nbOpHOL opSize) panSt.toExact_finiteSupport)) := by
  simp only [stmtWf, Bool.and_eq_true] at hwf
  obtain ⟨⟨hopOk, hwfA⟩, hwfV⟩ := hwf
  have hopCases : opSize = .opW ∨ opSize = .op8 := by
    cases opSize <;> simp at hopOk <;> tauto
  simp only [compileStmt, stmtBytes, stmtStraightSteps] at hcode hrange ⊢
  have hbPA1 : progBytesLen (emitPop R_A1) = 8 := by decide
  have hbPA0 : progBytesLen (emitPop R_A0) = 8 := by decide
  rw [codeAt_append, codeAt_append, codeAt_append, codeAt_append] at hcode
  obtain ⟨⟨⟨⟨hcA, hcV⟩, hcPA1⟩, hcPA0⟩, hcCall⟩ := hcode
  rw [progBytesLen_append] at hcPA1
  rw [progBytesLen_append, progBytesLen_append, hbPA1] at hcPA0
  rw [progBytesLen_append, progBytesLen_append, progBytesLen_append, hbPA1, hbPA0] at hcCall
  rw [hbPA1, hbPA0] at hrange
  have hfpB : stackStart + 8 * fw ≤ (st.regs R_FP).toNat ∧ (st.regs R_FP).toNat + 16 + 8 * aw ≤ ramEnd :=
    ⟨by have := hrel.fpBounds.1; omega, hrel.fpBounds.2⟩
  have h1LeA : 1 ≤ expStackNeed env addrExp := by
    have := expOutWords_le_stackNeed L env addrExp hwfA
    obtain ⟨s, hi, hs, _⟩ := evalHOLFinite_shape hrel addrExp hwfA _ hevalA
    simp only [shapeOfHOLExact] at hs; subst hs; simp only [expOutWords, hi, shapeWords] at this; omega
  have h1LeV : 1 ≤ expStackNeed env valExp := by
    have := expOutWords_le_stackNeed L env valExp hwfV
    obtain ⟨s, hi, hs, _⟩ := evalHOLFinite_shape hrel valExp hwfV _ hevalV
    simp only [shapeOfHOLExact] at hs; subst hs; simp only [expOutWords, hi, shapeWords] at this; omega
  -- Evaluate `addrExp` and `valExp`
  have hspOkA := stateRel_stackOk hrel (by simpa using hroomA)
  obtain ⟨st1, hrun1, hok1, hpc1, hsp1, hregs1, hws1, hframe1⟩ :=
    compileExp_correct L decls K hadm env fw aw 0 panSt st curPc addrExp (.val (.word addr)) hrel hpc hcA
      (pcExecRange_sub hrange (Nat.le_refl _) (by omega)) hwfA (by simpa using hroomA) hevalA
  have hfp1 : st1.regs R_FP = st.regs R_FP := hregs1 R_FP (by decide) (by decide) (by decide) (by decide)
  have hsp1_eq : st1.regs R_SP = st.regs R_SP - 8 := by simpa [flattenWords] using hsp1
  have hrel1 : StateRel L decls K env fw aw 1 panSt st1 :=
    stateRel_of_stackMemFrame hadm hrel hok1 hregs1
      (by rw [hsp1_eq, hrel.spEq, BitVec.sub_sub, show (8 : BitVec 64) = BitVec.ofNat 64 8 from rfl, ← BitVec.ofNat_add]; congr 2)
      hspOkA (by omega) hframe1
  have hcV1 : CodeAt st1.mem st1.memDomain (curPc + progBytesLen (compileExp L env addrExp)) (compileExp L env valExp) := by
    rw [hok1.memDomain_eq, ← hrel.okBase.memDomain_eq]
    exact codeAt_preserved_by_stackMemFrame (pcExecRange_sub hrange (by omega) (by omega)) hspOkA hframe1 hcV
  have hspOkV := stateRel_stackOk hrel1 (by rw [hfp1]; exact hroomV)
  obtain ⟨st2, hrun2, hok2, hpc2, hsp2, hregs2, hws2, hframe2⟩ :=
    compileExp_correct L decls K hadm env fw aw 1 panSt st1 (curPc + progBytesLen (compileExp L env addrExp))
      valExp (.val (.word valW)) hrel1 hpc1 hcV1 (pcExecRange_sub hrange (by omega) (by omega)) hwfV
      (by rw [hfp1]; exact hroomV) hevalV
  have hfp2 : st2.regs R_FP = st.regs R_FP :=
    (hregs2 R_FP (by decide) (by decide) (by decide) (by decide)).trans hfp1
  have hbase2 : st2.regs R_BASE = BitVec.ofNat 64 sourceBase :=
    ((expRegsPreserved_trans hregs1 hregs2) R_BASE (by decide) (by decide) (by decide) (by decide)).trans hrel.regBase
  have hgp2 : st2.regs R_GP = BitVec.ofNat 64 heapEnd :=
    ((expRegsPreserved_trans hregs1 hregs2) R_GP (by decide) (by decide) (by decide) (by decide)).trans hrel.regGp
  have hsp2_eq : st2.regs R_SP = st1.regs R_SP - 8 := by simpa [flattenWords] using hsp2
  have hrel2 : StateRel L decls K env fw aw 2 panSt st2 :=
    stateRel_of_stackMemFrame hadm hrel1 hok2 hregs2
      (by rw [hsp2_eq, hrel1.spEq, BitVec.sub_sub, show (8 : BitVec 64) = BitVec.ofNat 64 8 from rfl, ← BitVec.ofNat_add]; congr 2)
      hspOkV (by rw [hfp1]; omega) hframe2
  have hsp1_toNat : (st1.regs R_SP).toNat = (st.regs R_SP).toNat - 8 := by
    rw [hsp1_eq]; have := hspOkA.2.1; simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at this
    rw [BitVec.toNat_sub_of_le (by simp [BitVec.le_def]; omega)]; simp
  have hsp2_toNat : (st2.regs R_SP).toNat = (st1.regs R_SP).toNat - 8 := by
    rw [hsp2_eq]; have := hspOkV.2.1; simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at this
    rw [BitVec.toNat_sub_of_le (by simp [BitVec.le_def]; omega)]; simp
  have hspOkComb : StackOk (st.regs R_SP) (max (expStackNeed env addrExp) (1 + expStackNeed env valExp)) := by
    refine ⟨hspOkA.1, ?_, hspOkA.2.2⟩; have := hspOkA.2.1; have := hspOkV.2.1; omega
  have hframe12 : StackMemFrame st.mem st2.mem (st.regs R_SP)
      (max (expStackNeed env addrExp) (1 + expStackNeed env valExp)) :=
    stackMemFrame_comp (k := 1) (N := max (expStackNeed env addrExp) (1 + expStackNeed env valExp))
      (by have := hspOkComb.2.1; simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at this; omega)
      hframe1 (by simpa only [Nat.mul_one, show BitVec.ofNat 64 8 = 8 from rfl, ← hsp1_eq] using hframe2)
      (by omega) (by omega)
  have hfpPres12 := frame_preserved_of_stackMemFrame hfpB hrel.locals.1
    (by simpa [hrel.spEq] using hframe12) hwsFp hwsRa
  -- Pop `valW` -> `R_A1`, `addr` -> `R_A0`
  let pcPop := curPc + progBytesLen (compileExp L env addrExp) + progBytesLen (compileExp L env valExp)
  have hcPA1_2 : CodeAt st2.mem st2.memDomain pcPop (emitPop R_A1) := by
    rw [hok2.memDomain_eq, ← hrel.okBase.memDomain_eq]
    exact codeAt_preserved_by_stackMemFrame (by rw [hbPA1]; exact pcExecRange_sub hrange (by omega) (by omega))
      hspOkComb hframe12 (by simpa only [pcPop, Nat.add_assoc] using hcPA1)
  have hcPA0_2 : CodeAt st2.mem st2.memDomain (pcPop + 8) (emitPop R_A0) := by
    rw [hok2.memDomain_eq, ← hrel.okBase.memDomain_eq]
    exact codeAt_preserved_by_stackMemFrame (by rw [hbPA0]; exact pcExecRange_sub hrange (by omega) (by omega))
      hspOkComb hframe12 (by simpa only [pcPop, Nat.add_assoc] using hcPA0)
  have hsp2Ok : StackOk (st2.regs R_SP) 0 := by
    have := stateRel_stackOk (room := 0) hrel2 (by rw [hfp2]; omega); simpa using this
  have hwVal2 : wordStoredAt st2.mem (st2.regs R_SP) valW := by
    have := hws2 0 (by simp [flattenWords]); simpa [flattenWords, hsp2_eq] using this
  have hwAddr2 : wordStoredAt st2.mem (st1.regs R_SP) addr := by
    have hw1 : wordStoredAt st1.mem (st1.regs R_SP) addr := by
      have := hws1 0 (by simp [flattenWords]); simpa [flattenWords, hsp1_eq] using this
    apply wordStoredAt_congr hw1
    intro b hb; apply hframe2; right
    rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
      Nat.mod_eq_of_lt (by have := hspOkV.2.2; simp only [ramEnd, ramStart, ramSize] at this; omega : (st1.regs R_SP).toNat + b < 2 ^ 64)]
    omega
  have hrunPA1 := exec_pop decls K hadm st2 panSt.ffi pcPop R_A1 0 valW hok2
    (by simpa only [pcPop, Nat.add_assoc] using hpc2) hcPA1_2
    (pcExecRange_sub hrange (by omega) (by omega)) (by decide) (by decide) hsp2Ok
    (by have := hspOkA.2.2; omega) hwVal2
  let st3 := updPc (BitVec.ofNat 64 (pcPop + 8)) (updReg R_SP (st2.regs R_SP + 8) (updReg R_A1 valW st2))
  have hok3 : AsmOkBase (mkSubmission decls K) st3 :=
    ⟨hok2.memDomain_eq, hok2.lr_eq, hok2.be_eq, hok2.align_eq, hok2.not_failed⟩
  have hsp3_eq : st3.regs R_SP = st1.regs R_SP := by
    simp only [st3, updPc, updReg, ↓reduceIte, hsp2_eq]
    apply BitVec.eq_of_toNat_eq; simp
  have hrunPA0 := exec_pop decls K hadm st3 panSt.ffi (pcPop + 8) R_A0 0 addr hok3 rfl hcPA0_2
    (pcExecRange_sub hrange (by omega) (by omega)) (by decide) (by decide)
    (by rw [hsp3_eq]; exact ⟨hspOkV.1, by have := hspOkV.2.1; omega, hspOkV.2.2⟩)
    (by rw [hsp3_eq]; have := hspOkA.2.2; omega) (by rw [hsp3_eq]; exact hwAddr2)
  let st4 := updPc (BitVec.ofNat 64 (pcPop + 16)) (updReg R_SP (st3.regs R_SP + 8) (updReg R_A0 addr st3))
  have hok4 : AsmOkBase (mkSubmission decls K) st4 :=
    ⟨hok3.memDomain_eq, hok3.lr_eq, hok3.be_eq, hok3.align_eq, hok3.not_failed⟩
  have hsp4_eq : st4.regs R_SP = st.regs R_SP := by
    simp only [st4, updPc, updReg, ↓reduceIte, hsp3_eq, hsp1_eq]
    apply BitVec.eq_of_toNat_eq; simp
  have ha0_4 : st4.regs R_A0 = addr := by simp [st4, updPc, updReg, show R_A0 ≠ R_SP by decide]
  have ha1_4 : st4.regs R_A1 = valW := by
    simp [st4, st3, updPc, updReg, show R_A1 ≠ R_SP by decide, show R_A1 ≠ R_A0 by decide]
  let pcCall := pcPop + 16
  have hpcCall4 : pcCall % 4 = 0 := by
    have h4a := progBytesLen_eq_four_mul_steps (compileExp L env addrExp)
    have h4v := progBytesLen_eq_four_mul_steps (compileExp L env valExp)
    dsimp only [pcCall, pcPop]; omega
  have hrangeCall : PcExecRange pcCall 8 := pcExecRange_sub hrange (by omega) (by omega)
  have hoffOf : ∀ off : Nat, off = 8 ∨ off = 16 →
      asmJumpOffsetOkExact riscvConfig (BitVec.ofNat 64 (bootstrapAnchorPc + off) - BitVec.ofNat 64 pcCall) = true := by
    intro off hoff
    apply asmJumpOffsetOk_of_diff _ (by rcases hoff with rfl | rfl <;> decide) hpcCall4 (by rcases hoff with rfl | rfl <;> decide) _
    · rcases hrangeCall with ⟨_, b⟩ | ⟨_, b⟩ <;> simp only [bootstrapAnchorPc, initialPc, codeSizeLimit, ffiOffset] at b ⊢ <;> omega
    · rcases hrangeCall with ⟨a, b⟩ | ⟨a, b⟩
      · left; rcases hoff with rfl | rfl <;> (simp only [bootstrapAnchorPc, initialPc, ffiOffset] at a b ⊢; omega)
      · right; rcases hoff with rfl | rfl <;> (simp only [bootstrapAnchorPc, initialPc, codeSizeLimit] at a b ⊢; omega)
  -- Split on `opSize = .opW` vs `opSize = .op8`
  rcases hopCases with rfl | rfl
  · -- `.opW`: `nb = 0`, stub at `bootstrapAnchorPc + 8`
    have hstubEq : L.mmioWriteWPc = bootstrapAnchorPc + 8 := by unfold ProgLayout.mmioWriteWPc; rw [hanch]
    have hcCall4 : CodeAt st4.mem st4.memDomain pcCall (emitCall pcCall (bootstrapAnchorPc + 8)) := by
      rw [hok4.memDomain_eq, ← hrel.okBase.memDomain_eq]
      exact codeAt_preserved_by_stackMemFrame (by rw [emitCall_bytes]; exact hrangeCall)
        hspOkComb hframe12 (by simpa only [pcCall, pcPop, hstubEq, progBytesLen_append, hbPA1, hbPA0, Nat.add_assoc, show 8 + 8 = 16 by decide] using hcCall)
    have hnb0 : nbOpHOL .opW = 0 := rfl
    generalize hpf : shMemStoreHOLExact_finiteSupport panSt.toExact valW addr (nbOpHOL .opW) panSt.toExact_finiteSupport = pf
    clear hpf
    revert pf
    unfold shMemStoreHOLExact at hgood ⊢
    rw [hnb0, if_pos rfl] at hgood ⊢
    split_ifs at hgood ⊢ with hsh
    · intro pf
      have hshDom : sharedDomain addr := by rwa [← hrel.declsOk.2.2.1]
      revert pf
      cases hffi : callFFIHOL panSt.ffi (.sharedMem .mappedWrite) [BitVec.ofNat 8 0]
          (panWordToBytesHOL valW false ++ panWordToBytesHOL addr false) with
      | final ev =>
        intro _
        have hmmioF := exec_mmioWriteW_final decls K st4 panSt.ffi ev pcCall hok4 rfl hcCall4
          hrel2.codeLoaded.2.1 hrangeCall (hoffOf 8 (Or.inl rfl)) (by rwa [ha0_4]) (by rwa [ha0_4, ha1_4])
        exact (AsmRun.transHalt (AsmRun.trans (AsmRun.trans (AsmRun.trans hrun1 hrun2) hrunPA1) hrunPA0) hmmioF).weaken (by omega)
      | ret newFfi newBytes =>
        intro pf
        obtain ⟨ra', hmmioR⟩ := exec_mmioWriteW_ret decls K st4 panSt.ffi newFfi newBytes pcCall hok4 rfl hcCall4
          hrel2.codeLoaded.2.1 hrangeCall hpcCall4 (hoffOf 8 (Or.inl rfl)) (by rwa [ha0_4]) (by rwa [ha0_4, ha1_4])
        let st5 := updPc (BitVec.ofNat 64 (pcCall + 8)) (updReg R_RA ra' st4)
        have hfp5 : st5.regs R_FP = st.regs R_FP := by
          simp [st5, st4, st3, updPc, updReg, show R_FP ≠ R_RA by decide, show R_FP ≠ R_SP by decide,
            show R_FP ≠ R_A0 by decide, show R_FP ≠ R_A1 by decide, hfp2]
        have hsp5 : st5.regs R_SP = st.regs R_FP - BitVec.ofNat 64 (8 * (fw + 0)) := by
          have : st5.regs R_SP = st4.regs R_SP := by simp [st5, updPc, updReg, show R_SP ≠ R_RA by decide]
          rw [this, hsp4_eq, hrel.spEq]
        have hrel5 : StateRel L decls K env fw aw 0
            (ofExact { panSt.toExact with ffi := newFfi } pf) st5 :=
          ⟨⟨hok4.memDomain_eq, hok4.lr_eq, hok4.be_eq, hok4.align_eq, hok4.not_failed⟩,
            hrel2.codeLoaded,
            by simp [st5, st4, st3, updPc, updReg, show R_BASE ≠ R_RA by decide, show R_BASE ≠ R_SP by decide,
              show R_BASE ≠ R_A0 by decide, show R_BASE ≠ R_A1 by decide, hbase2],
            by simp [st5, st4, st3, updPc, updReg, show R_GP ≠ R_RA by decide, show R_GP ≠ R_SP by decide,
              show R_GP ≠ R_A0 by decide, show R_GP ≠ R_A1 by decide, hgp2],
            by rw [hfp5]; exact hrel.fpAligned, by rw [hfp5]; exact hrel.fpBounds, by rw [hfp5]; exact hsp5,
            hrel2.ordMem, hrel2.globs, by rw [hfp5, ← hfp2]; exact hrel2.locals, hrel.declsOk⟩
        refine ⟨st5, ?_, hrel5, ?_, hfp5, hfpPres12.1, hfpPres12.2.1, hfpPres12.2.2.1, hfpPres12.2.2.2⟩
        · have hcomb := AsmRun.trans (AsmRun.trans (AsmRun.trans (AsmRun.trans hrun1 hrun2) hrunPA1) hrunPA0) hmmioR
          change AsmRun (mkSubmission decls K) st panSt.ffi
            (progStepsLen (compileExp L env addrExp) + progStepsLen (compileExp L env valExp) + 9) st5 newFfi
          simpa only [Nat.add_assoc, show 2 + (2 + 5) = 9 from rfl] using hcomb
        · simp only [st5, updPc, pcCall, pcPop, stmtBytes]
          rw [hbPA1, hbPA0]; congr 1; omega
    · intro _; exact absurd rfl hgood
  · -- `.op8`: `nb = 1`, stub at `bootstrapAnchorPc + 16`
    have hstubEq : L.mmioWrite8Pc = bootstrapAnchorPc + 16 := by unfold ProgLayout.mmioWrite8Pc; rw [hanch]
    have hcCall4 : CodeAt st4.mem st4.memDomain pcCall (emitCall pcCall (bootstrapAnchorPc + 16)) := by
      rw [hok4.memDomain_eq, ← hrel.okBase.memDomain_eq]
      exact codeAt_preserved_by_stackMemFrame (by rw [emitCall_bytes]; exact hrangeCall)
        hspOkComb hframe12 (by simpa only [pcCall, pcPop, hstubEq, progBytesLen_append, hbPA1, hbPA0, Nat.add_assoc, show 8 + 8 = 16 by decide] using hcCall)
    have hnb1 : nbOpHOL .op8 = 1 := rfl
    generalize hpf : shMemStoreHOLExact_finiteSupport panSt.toExact valW addr (nbOpHOL .op8) panSt.toExact_finiteSupport = pf
    clear hpf
    revert pf
    unfold shMemStoreHOLExact at hgood ⊢
    rw [hnb1, if_neg (by decide)] at hgood ⊢
    split_ifs at hgood ⊢ with hsh
    · intro pf
      have hshDom : sharedDomain (panByteAlignHOL addr) := by rwa [← hrel.declsOk.2.2.1]
      revert pf
      cases hffi : callFFIHOL panSt.ffi (.sharedMem .mappedWrite) [BitVec.ofNat 8 1]
          ((panWordToBytesHOL valW false).take 1 ++ panWordToBytesHOL addr false) with
      | final ev =>
        intro _
        have hmmioF := exec_mmioWrite8_final decls K st4 panSt.ffi ev pcCall hok4 rfl hcCall4
          hrel2.codeLoaded.2.1 hrangeCall (hoffOf 16 (Or.inr rfl)) (by rwa [ha0_4]) (by rwa [ha0_4, ha1_4])
        exact (AsmRun.transHalt (AsmRun.trans (AsmRun.trans (AsmRun.trans hrun1 hrun2) hrunPA1) hrunPA0) hmmioF).weaken (by omega)
      | ret newFfi newBytes =>
        intro pf
        obtain ⟨ra', hmmioR⟩ := exec_mmioWrite8_ret decls K st4 panSt.ffi newFfi newBytes pcCall hok4 rfl hcCall4
          hrel2.codeLoaded.2.1 hrangeCall hpcCall4 (hoffOf 16 (Or.inr rfl)) (by rwa [ha0_4]) (by rwa [ha0_4, ha1_4])
        let st5 := updPc (BitVec.ofNat 64 (pcCall + 8)) (updReg R_RA ra' st4)
        have hfp5 : st5.regs R_FP = st.regs R_FP := by
          simp [st5, st4, st3, updPc, updReg, show R_FP ≠ R_RA by decide, show R_FP ≠ R_SP by decide,
            show R_FP ≠ R_A0 by decide, show R_FP ≠ R_A1 by decide, hfp2]
        have hsp5 : st5.regs R_SP = st.regs R_FP - BitVec.ofNat 64 (8 * (fw + 0)) := by
          have : st5.regs R_SP = st4.regs R_SP := by simp [st5, updPc, updReg, show R_SP ≠ R_RA by decide]
          rw [this, hsp4_eq, hrel.spEq]
        have hrel5 : StateRel L decls K env fw aw 0
            (ofExact { panSt.toExact with ffi := newFfi } pf) st5 :=
          ⟨⟨hok4.memDomain_eq, hok4.lr_eq, hok4.be_eq, hok4.align_eq, hok4.not_failed⟩,
            hrel2.codeLoaded,
            by simp [st5, st4, st3, updPc, updReg, show R_BASE ≠ R_RA by decide, show R_BASE ≠ R_SP by decide,
              show R_BASE ≠ R_A0 by decide, show R_BASE ≠ R_A1 by decide, hbase2],
            by simp [st5, st4, st3, updPc, updReg, show R_GP ≠ R_RA by decide, show R_GP ≠ R_SP by decide,
              show R_GP ≠ R_A0 by decide, show R_GP ≠ R_A1 by decide, hgp2],
            by rw [hfp5]; exact hrel.fpAligned, by rw [hfp5]; exact hrel.fpBounds, by rw [hfp5]; exact hsp5,
            hrel2.ordMem, hrel2.globs, by rw [hfp5, ← hfp2]; exact hrel2.locals, hrel.declsOk⟩
        refine ⟨st5, ?_, hrel5, ?_, hfp5, hfpPres12.1, hfpPres12.2.1, hfpPres12.2.2.1, hfpPres12.2.2.2⟩
        · have hcomb := AsmRun.trans (AsmRun.trans (AsmRun.trans (AsmRun.trans hrun1 hrun2) hrunPA1) hrunPA0) hmmioR
          change AsmRun (mkSubmission decls K) st panSt.ffi
            (progStepsLen (compileExp L env addrExp) + progStepsLen (compileExp L env valExp) + 9) st5 newFfi
          simpa only [Nat.add_assoc, show 2 + (2 + 5) = 9 from rfl] using hcomb
        · simp only [st5, updPc, pcCall, pcPop, stmtBytes]
          rw [hbPA1, hbPA0]; congr 1; omega
    · intro _; exact absurd rfl hgood

/-! ## 12. `.extCall name p1 l1 p2 l2` (terminal `"halt"` and `"trap"`) -/

private theorem exec_pop_ex {σ : Type} (decls : List (DeclHOL 64)) (K : NatE)
    (hadm : (mkSubmission decls K).Admitted)
    (st : AsmState 64) (io : HolFfiState σ) (pc rd : Nat) (w : BitVec 64)
    (hok : AsmOkBase (mkSubmission decls K) st)
    (hpc : st.pc = BitVec.ofNat 64 pc)
    (hcode : CodeAt st.mem st.memDomain pc (emitPop rd))
    (hrange : PcExecRange pc 8)
    (hrdOk : asmRegOkExact rd riscvConfig = true) (hrdNeSp : rd ≠ R_SP)
    (hsp : StackOk (st.regs R_SP) 0) (hhi : (st.regs R_SP).toNat + 8 ≤ ramEnd)
    (hw : wordStoredAt st.mem (st.regs R_SP) w) :
    ∃ st' : AsmState 64,
      AsmRun (mkSubmission decls K) st io 2 st' io ∧
      AsmOkBase (mkSubmission decls K) st' ∧
      st'.pc = BitVec.ofNat 64 (pc + 8) ∧
      st'.mem = st.mem ∧
      st'.regs R_SP = st.regs R_SP + 8 ∧
      st'.regs rd = w ∧
      (∀ r : Nat, r ≠ R_SP → r ≠ rd → st'.regs r = st.regs r) := by
  have hrun := exec_pop decls K hadm st io pc rd 0 w hok hpc hcode hrange hrdOk hrdNeSp hsp hhi hw
  exact ⟨_, hrun, ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩,
    rfl, rfl, by simp [updPc, updReg], by simp [updPc, updReg, hrdNeSp],
    fun r h1 h2 => by simp [updPc, updReg, h1, h2]⟩

private theorem exec_pop4_args {σ : Type} (decls : List (DeclHOL 64)) (K : NatE)
    (hadm : (mkSubmission decls K).Admitted)
    (st1 : AsmState 64) (io : HolFfiState σ) (pcPop : Nat) (a1 n1 a2 n2 : BitVec 64)
    (hok1 : AsmOkBase (mkSubmission decls K) st1)
    (hpc1 : st1.pc = BitVec.ofNat 64 pcPop)
    (hcPA3 : CodeAt st1.mem st1.memDomain pcPop (emitPop R_A3))
    (hcPA2 : CodeAt st1.mem st1.memDomain (pcPop + 8) (emitPop R_A2))
    (hcPA1 : CodeAt st1.mem st1.memDomain (pcPop + 16) (emitPop R_A1))
    (hcPA0 : CodeAt st1.mem st1.memDomain (pcPop + 24) (emitPop R_A0))
    (hrange : PcExecRange pcPop 32)
    (hsp1Ok : StackOk (st1.regs R_SP) 0)
    (hhi : (st1.regs R_SP).toNat + 32 ≤ ramEnd)
    (hw3 : wordStoredAt st1.mem (st1.regs R_SP) n2)
    (hw2 : wordStoredAt st1.mem (st1.regs R_SP + 8) a2)
    (hw1 : wordStoredAt st1.mem (st1.regs R_SP + BitVec.ofNat 64 16) n1)
    (hw0 : wordStoredAt st1.mem (st1.regs R_SP + BitVec.ofNat 64 24) a1) :
    ∃ st5 : AsmState 64,
      AsmRun (mkSubmission decls K) st1 io 8 st5 io ∧
      AsmOkBase (mkSubmission decls K) st5 ∧
      st5.pc = BitVec.ofNat 64 (pcPop + 32) ∧
      st5.mem = st1.mem ∧
      st5.regs R_A0 = a1 ∧ st5.regs R_A1 = n1 ∧ st5.regs R_A2 = a2 ∧ st5.regs R_A3 = n2 := by
  obtain ⟨st2, hrunP3, hok2, hpc2, hmem2, hsp2, ha3_2, hregs2⟩ :=
    exec_pop_ex decls K hadm st1 io pcPop R_A3 n2 hok1 hpc1 hcPA3
      (pcExecRange_sub hrange (Nat.le_refl _) (by omega)) (by decide) (by decide) hsp1Ok (by omega) hw3
  have hsp2_toNat : (st2.regs R_SP).toNat = (st1.regs R_SP).toNat + 8 := by
    rw [hsp2, BitVec.toNat_add, show (8 : BitVec 64).toNat = 8 from rfl,
      Nat.mod_eq_of_lt (by simp only [ramEnd, ramStart, ramSize] at hhi; omega)]
  obtain ⟨st3, hrunP2, hok3, hpc3, hmem3, hsp3, ha2_3, hregs3⟩ :=
    exec_pop_ex decls K hadm st2 io (pcPop + 8) R_A2 a2 hok2 hpc2
      (by rw [hmem2, hok2.memDomain_eq, ← hok1.memDomain_eq]; exact hcPA2)
      (pcExecRange_sub hrange (by omega) (by omega)) (by decide) (by decide)
      ⟨by rw [hsp2_toNat]; have := hsp1Ok.1; omega, by rw [hsp2_toNat]; have := hsp1Ok.2.1; omega, by rw [hsp2_toNat]; omega⟩
      (by rw [hsp2_toNat]; omega) (by rw [hmem2, hsp2]; exact hw2)
  have hsp3_eq : st3.regs R_SP = st1.regs R_SP + BitVec.ofNat 64 16 := by
    rw [hsp3, hsp2, BitVec.add_assoc, show (8 : BitVec 64) + 8 = BitVec.ofNat 64 16 by decide]
  have hsp3_toNat : (st3.regs R_SP).toNat = (st1.regs R_SP).toNat + 16 := by
    rw [hsp3_eq, BitVec.toNat_add, BitVec.toNat_ofNat,
      Nat.mod_eq_of_lt (by simp only [ramEnd, ramStart, ramSize] at hhi; omega)]
  obtain ⟨st4, hrunP1, hok4, hpc4, hmem4, hsp4, ha1_4, hregs4⟩ :=
    exec_pop_ex decls K hadm st3 io (pcPop + 16) R_A1 n1 hok3
      (by simpa only [show pcPop + 8 + 8 = pcPop + 16 by omega] using hpc3)
      (by rw [hmem3, hmem2, hok3.memDomain_eq, ← hok1.memDomain_eq]; exact hcPA1)
      (pcExecRange_sub hrange (by omega) (by omega)) (by decide) (by decide)
      ⟨by rw [hsp3_toNat]; have := hsp1Ok.1; omega, by rw [hsp3_toNat]; have := hsp1Ok.2.1; omega, by rw [hsp3_toNat]; omega⟩
      (by rw [hsp3_toNat]; omega) (by rw [hmem3, hmem2, hsp3_eq]; exact hw1)
  have hsp4_eq : st4.regs R_SP = st1.regs R_SP + BitVec.ofNat 64 24 := by
    rw [hsp4, hsp3_eq, BitVec.add_assoc, show BitVec.ofNat 64 16 + 8 = BitVec.ofNat 64 24 by decide]
  have hsp4_toNat : (st4.regs R_SP).toNat = (st1.regs R_SP).toNat + 24 := by
    rw [hsp4_eq, BitVec.toNat_add, BitVec.toNat_ofNat,
      Nat.mod_eq_of_lt (by simp only [ramEnd, ramStart, ramSize] at hhi; omega)]
  obtain ⟨st5, hrunP0, hok5, hpc5, hmem5, _hsp5, ha0_5, hregs5⟩ :=
    exec_pop_ex decls K hadm st4 io (pcPop + 24) R_A0 a1 hok4
      (by simpa only [show pcPop + 16 + 8 = pcPop + 24 by omega] using hpc4)
      (by rw [hmem4, hmem3, hmem2, hok4.memDomain_eq, ← hok1.memDomain_eq]; exact hcPA0)
      (pcExecRange_sub hrange (by omega) (by omega)) (by decide) (by decide)
      ⟨by rw [hsp4_toNat]; have := hsp1Ok.1; omega, by rw [hsp4_toNat]; have := hsp1Ok.2.1; omega, by rw [hsp4_toNat]; omega⟩
      (by rw [hsp4_toNat]; omega) (by rw [hmem4, hmem3, hmem2, hsp4_eq]; exact hw0)
  exact ⟨st5, AsmRun.trans (AsmRun.trans (AsmRun.trans hrunP3 hrunP2) hrunP1) hrunP0, hok5,
    by simpa only [show pcPop + 24 + 8 = pcPop + 32 by omega] using hpc5,
    hmem5.trans (hmem4.trans (hmem3.trans hmem2)),
    ha0_5,
    (hregs5 R_A1 (by decide) (by decide)).trans ha1_4,
    (hregs5 R_A2 (by decide) (by decide)).trans ((hregs4 R_A2 (by decide) (by decide)).trans ha2_3),
    (hregs5 R_A3 (by decide) (by decide)).trans ((hregs4 R_A3 (by decide) (by decide)).trans ((hregs3 R_A3 (by decide) (by decide)).trans ha3_2))⟩

theorem exec_stmt_extCall {σ : Type} (L : ProgLayout) (decls : List (DeclHOL 64)) (K : NatE)
    (hadm : (mkSubmission decls K).Admitted)
    (hanch : L.anchorPc = bootstrapAnchorPc)
    (env : LocalEnv) (nextSlot fw aw curPc epiPc : Nat) (breakPc : Option Nat)
    (savedFp savedRa : BitVec 64)
    (panSt : PanSemStateFiniteExact 64 σ) (st : AsmState 64)
    [DecidablePred panSt.memaddrs] [DecidablePred ordinaryDomain]
    (name : MlS) (p1 l1 p2 l2 : ExpHOL 64) (a1 n1 a2 n2 : BitVec 64)
    (bytes1 bytes2 : List (BitVec 8)) (ev : HolFinalEvent)
    (hrel : StateRel L decls K env fw aw 0 panSt st)
    (hpc : st.pc = BitVec.ofNat 64 curPc)
    (hcode : CodeAt st.mem st.memDomain curPc
      (compileStmt L env nextSlot curPc epiPc breakPc (.extCall name p1 l1 p2 l2)))
    (hrange : PcExecRange curPc (stmtBytes L env nextSlot (.extCall name p1 l1 p2 l2)))
    (hcur4 : curPc % 4 = 0)
    (hwf : stmtWf L env nextSlot breakPc.isSome (.extCall name p1 l1 p2 l2) = true)
    (hr1 : stackStart + 8 * (fw + expStackNeed env p1) ≤ (st.regs R_FP).toNat)
    (hr2 : stackStart + 8 * (fw + 1 + expStackNeed env l1) ≤ (st.regs R_FP).toNat)
    (hr3 : stackStart + 8 * (fw + 2 + expStackNeed env p2) ≤ (st.regs R_FP).toNat)
    (hr4 : stackStart + 8 * (fw + 3 + expStackNeed env l2) ≤ (st.regs R_FP).toNat)
    (hp1 : panSt.evalHOLFinite p1 = some (.val (.word a1)))
    (hl1 : panSt.evalHOLFinite l1 = some (.val (.word n1)))
    (hp2 : panSt.evalHOLFinite p2 = some (.val (.word a2)))
    (hl2 : panSt.evalHOLFinite l2 = some (.val (.word n2)))
    (hread1 : readBytearrayWordHOL (byteWidth := 8) a1 n1.toNat
      (panMemLoadByteWord8HOL panSt.memory ordinaryDomain false) = some bytes1)
    (hread2 : readBytearrayWordHOL (byteWidth := 8) a2 n2.toNat
      (panMemLoadByteWord8HOL panSt.memory ordinaryDomain false) = some bytes2)
    (hcall : callFFIHOL panSt.ffi (.extCall name) bytes1 bytes2 = .final ev) :
    StmtPost L decls K env nextSlot fw aw curPc epiPc breakPc
      (.extCall name p1 l1 p2 l2) savedFp savedRa
      panSt st (stmtStraightSteps L env nextSlot (.extCall name p1 l1 p2 l2))
      (some (.finalFfi ev)) (emptyLocalsHOLFinite panSt) := by
  simp only [stmtWf, Bool.and_eq_true, Option.isSome_iff_exists] at hwf
  obtain ⟨⟨⟨⟨⟨targetPc, htarget⟩, hwf1⟩, hwf2⟩, hwf3⟩, hwf4⟩ := hwf
  have hname : name = ofString "halt" ∨ name = ofString "trap" := by
    unfold ProgLayout.extCallPc at htarget
    split_ifs at htarget with h1 h2
    · exact Or.inl h1
    · exact Or.inr h2
  have htargetEq : targetPc = if name = ofString "halt" then bootstrapAnchorPc - 3 * ffiOffset
                              else bootstrapAnchorPc - 4 * ffiOffset := by
    unfold ProgLayout.extCallPc ProgLayout.haltFfiPc ProgLayout.trapFfiPc at htarget
    rw [hanch] at htarget
    rcases hname with rfl | rfl
    · simp only [↓reduceIte, Option.some.injEq] at htarget ⊢; exact htarget.symm
    · have hne : ofString "trap" ≠ ofString "halt" := by decide
      simp only [hne, ↓reduceIte, Option.some.injEq] at htarget ⊢; exact htarget.symm
  simp only [compileStmt, stmtBytes, stmtStraightSteps, htarget] at hcode hrange ⊢
  have hbPA3 : progBytesLen (emitPop R_A3) = 8 := by decide
  have hbPA2 : progBytesLen (emitPop R_A2) = 8 := by decide
  have hbPA1 : progBytesLen (emitPop R_A1) = 8 := by decide
  have hbPA0 : progBytesLen (emitPop R_A0) = 8 := by decide
  -- Evaluate all 4 arguments via `compileExpList_correct`!
  have hlistEq : compileExp L env p1 ++ compileExp L env l1 ++ compileExp L env p2 ++ compileExp L env l2 =
      compileExpList L env [p1, l1, p2, l2] := by
    simp [compileExpList, List.append_assoc]
  have hcodeAssoc : CodeAt st.mem st.memDomain curPc
      (compileExpList L env [p1, l1, p2, l2] ++ (emitPop R_A3 ++ emitPop R_A2 ++ emitPop R_A1 ++ emitPop R_A0 ++
        emitCall (curPc + progBytesLen (compileExp L env p1 ++ compileExp L env l1 ++ compileExp L env p2 ++
          compileExp L env l2 ++ emitPop R_A3 ++ emitPop R_A2 ++ emitPop R_A1 ++ emitPop R_A0)) targetPc)) := by
    rw [← hlistEq]
    simpa only [List.append_assoc] using hcode
  rw [codeAt_append] at hcodeAssoc
  obtain ⟨hcArgs, hcPopsCall⟩ := hcodeAssoc
  have hlenList : progBytesLen (compileExpList L env [p1, l1, p2, l2]) =
      progBytesLen (compileExp L env p1) + progBytesLen (compileExp L env l1) +
      progBytesLen (compileExp L env p2) + progBytesLen (compileExp L env l2) := by
    rw [← hlistEq, progBytesLen_append, progBytesLen_append, progBytesLen_append]
  have hstepsList : progStepsLen (compileExpList L env [p1, l1, p2, l2]) =
      progStepsLen (compileExp L env p1) + progStepsLen (compileExp L env l1) +
      progStepsLen (compileExp L env p2) + progStepsLen (compileExp L env l2) := by
    rw [← hlistEq, progStepsLen_append, progStepsLen_append, progStepsLen_append]
  rw [hbPA3, hbPA2, hbPA1, hbPA0] at hrange
  have hevalList : evalListHOLFinite panSt [p1, l1, p2, l2] =
      some [.val (.word a1), .val (.word n1), .val (.word a2), .val (.word n2)] := by
    simp only [evalListHOLFinite, evalListHOLExact]
    unfold evalHOLFinite at hp1 hl1 hp2 hl2
    rw [hp1, hl1, hp2, hl2]
  have hout1 : expOutWords env p1 = 1 := by
    obtain ⟨s, hi, hs, _⟩ := evalHOLFinite_shape hrel p1 hwf1 _ hp1
    simp only [shapeOfHOLExact] at hs; subst hs; simp [expOutWords, hi, shapeWords]
  have hout2 : expOutWords env l1 = 1 := by
    obtain ⟨s, hi, hs, _⟩ := evalHOLFinite_shape hrel l1 hwf2 _ hl1
    simp only [shapeOfHOLExact] at hs; subst hs; simp [expOutWords, hi, shapeWords]
  have hout3 : expOutWords env p2 = 1 := by
    obtain ⟨s, hi, hs, _⟩ := evalHOLFinite_shape hrel p2 hwf3 _ hp2
    simp only [shapeOfHOLExact] at hs; subst hs; simp [expOutWords, hi, shapeWords]
  have hout4 : expOutWords env l2 = 1 := by
    obtain ⟨s, hi, hs, _⟩ := evalHOLFinite_shape hrel l2 hwf4 _ hl2
    simp only [shapeOfHOLExact] at hs; subst hs; simp [expOutWords, hi, shapeWords]
  have hneedList : expListStackNeed env [p1, l1, p2, l2] =
      max (expStackNeed env p1) (1 + max (expStackNeed env l1) (1 + max (expStackNeed env p2) (1 + expStackNeed env l2))) := by
    simp only [expListStackNeed, hout1, hout2, hout3, hout4, Nat.add_zero]
    have h4 : 1 ≤ expStackNeed env l2 := by
      have := expOutWords_le_stackNeed L env l2 hwf4; omega
    omega
  have hroomList : stackStart + 8 * (fw + 0 + expListStackNeed env [p1, l1, p2, l2]) ≤ (st.regs R_FP).toNat := by
    rw [hneedList]; omega
  have hspOkList := stateRel_stackOk hrel hroomList
  obtain ⟨st1, hrunArgs, hok1, hpc1, hsp1, hregs1, hws1, hframe1⟩ :=
    compileExpList_correct L decls K hadm env fw aw 0 panSt st curPc [p1, l1, p2, l2] _
      hrel hpc hcArgs (by rw [hlenList]; exact pcExecRange_sub hrange (Nat.le_refl _) (by omega))
      (by simp [expListWf, hwf1, hwf2, hwf3, hwf4]) hroomList hevalList
  have hfp1 : st1.regs R_FP = st.regs R_FP := hregs1 R_FP (by decide) (by decide) (by decide) (by decide)
  have hsp1_eq : st1.regs R_SP = st.regs R_SP - BitVec.ofNat 64 32 := by
    simpa [flattenWordsList, flattenWords] using hsp1
  have hrel1 : StateRel L decls K env fw aw 4 panSt st1 :=
    stateRel_of_stackMemFrame hadm hrel hok1 hregs1
      (by rw [hsp1_eq, hrel.spEq, BitVec.sub_sub, ← BitVec.ofNat_add]; congr 2)
      hspOkList (by rw [hneedList] at hroomList; have := expOutWords_le_stackNeed L env l2 hwf4; omega) hframe1
  -- Extract the 4 pops and call
  let pcPop := curPc + progBytesLen (compileExpList L env [p1, l1, p2, l2])
  have hcPopsCall1 : CodeAt st1.mem st1.memDomain pcPop
      (emitPop R_A3 ++ emitPop R_A2 ++ emitPop R_A1 ++ emitPop R_A0 ++
        emitCall (pcPop + 32) targetPc) := by
    rw [hok1.memDomain_eq, ← hrel.okBase.memDomain_eq]
    have hpcCallEq : curPc + progBytesLen (compileExp L env p1 ++ compileExp L env l1 ++ compileExp L env p2 ++
        compileExp L env l2 ++ emitPop R_A3 ++ emitPop R_A2 ++ emitPop R_A1 ++ emitPop R_A0) = pcPop + 32 := by
      dsimp only [pcPop]
      rw [hlistEq, progBytesLen_append, progBytesLen_append, progBytesLen_append, progBytesLen_append,
        hbPA3, hbPA2, hbPA1, hbPA0]; omega
    rw [hpcCallEq] at hcPopsCall
    have hbAll : progBytesLen (emitPop R_A3 ++ emitPop R_A2 ++ emitPop R_A1 ++ emitPop R_A0 ++ emitCall (pcPop + 32) targetPc) = 40 := by
      rw [progBytesLen_append, progBytesLen_append, progBytesLen_append, progBytesLen_append,
        hbPA3, hbPA2, hbPA1, hbPA0, emitCall_bytes]
    exact codeAt_preserved_by_stackMemFrame (by dsimp only [pcPop]; rw [hbAll, hlenList]; exact pcExecRange_sub hrange (by omega) (by omega))
      hspOkList hframe1 (by simpa only [List.append_assoc] using hcPopsCall)
  rw [codeAt_append, codeAt_append, codeAt_append, codeAt_append] at hcPopsCall1
  obtain ⟨⟨⟨⟨hcPA3, hcPA2⟩, hcPA1⟩, hcPA0⟩, hcCall⟩ := hcPopsCall1
  rw [hbPA3] at hcPA2
  rw [progBytesLen_append, hbPA3, hbPA2] at hcPA1
  rw [progBytesLen_append, progBytesLen_append, hbPA3, hbPA2, hbPA1] at hcPA0
  rw [progBytesLen_append, progBytesLen_append, progBytesLen_append, hbPA3, hbPA2, hbPA1, hbPA0] at hcCall
  -- Read the 4 words from `hws1`
  have hsp32 : 32 ≤ (st.regs R_SP).toNat := by
    have hlo := hspOkList.2.1; rw [hneedList] at hlo; have := expOutWords_le_stackNeed L env l2 hwf4
    simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hlo; omega
  have hsp1_toNat : (st1.regs R_SP).toNat = (st.regs R_SP).toNat - 32 := by
    rw [hsp1_eq, BitVec.toNat_sub_of_le (by simp only [BitVec.le_def, BitVec.toNat_ofNat]; omega)]; rfl
  have hsp1Ok : StackOk (st1.regs R_SP) 0 := by
    have := stateRel_stackOk (room := 0) hrel1 (by rw [hfp1]; have := expOutWords_le_stackNeed L env l2 hwf4; omega); simpa using this
  have hwOf : ∀ (idx : Nat) (hidx : idx < 4),
      wordStoredAt st1.mem (st1.regs R_SP + BitVec.ofNat 64 (8 * (3 - idx))) ([a1, n1, a2, n2][idx]'hidx) := by
    intro idx hidx
    have h1 := hws1 idx (by simp [flattenWordsList, flattenWords]; omega)
    have haddr : st.regs R_SP - 8 - BitVec.ofNat 64 (8 * idx) =
        st1.regs R_SP + BitVec.ofNat 64 (8 * (3 - idx)) := by
      rw [hsp1_eq]
      have h32 : BitVec.ofNat 64 32 = BitVec.ofNat 64 (8 * idx) + BitVec.ofNat 64 (8 * (3 - idx)) + 8 := by
        rw [show (8 : BitVec 64) = BitVec.ofNat 64 8 from rfl, ← BitVec.ofNat_add, ← BitVec.ofNat_add]
        congr 1; omega
      rw [h32]
      apply BitVec.eq_of_toNat_eq
      simp only [BitVec.toNat_sub, BitVec.toNat_add, BitVec.toNat_ofNat]
      omega
    rwa [haddr] at h1
  -- Pop n2 -> R_A3, a2 -> R_A2, n1 -> R_A1, a1 -> R_A0
  obtain ⟨st5, hrunPops, hok5, hpc5, hmem5, ha0_5, ha1_5, ha2_5, ha3_5⟩ :=
    exec_pop4_args decls K hadm st1 panSt.ffi pcPop a1 n1 a2 n2 hok1 hpc1 hcPA3 hcPA2
      (by simpa only [show 8 + 8 = 16 by decide] using hcPA1)
      (by simpa only [show 8 + 8 + 8 = 24 by decide] using hcPA0)
      (by dsimp only [pcPop]; rw [hlenList]; exact pcExecRange_sub hrange (by omega) (by omega))
      hsp1Ok (by rw [hsp1_toNat]; have := hspOkList.2.2; omega)
      (by have := hwOf 3 (by omega); simpa using this)
      (by have := hwOf 2 (by omega); simpa using this)
      (hwOf 1 (by omega)) (hwOf 0 (by omega))
  -- Execute terminal `extCall`
  have hpcCall4 : (pcPop + 32) % 4 = 0 := by
    have h4 := progBytesLen_eq_four_mul_steps (compileExpList L env [p1, l1, p2, l2])
    dsimp only [pcPop]; omega
  have hrangeCall : PcExecRange (pcPop + 32) 8 := by
    dsimp only [pcPop]; rw [hlenList]; exact pcExecRange_sub hrange (by omega) (by omega)
  have hoffCall : asmJumpOffsetOkExact riscvConfig
      (BitVec.ofNat 64 targetPc - BitVec.ofNat 64 (pcPop + 32)) = true := by
    rw [htargetEq]
    apply asmJumpOffsetOk_of_diff _ (by split_ifs <;> decide) hpcCall4 (by split_ifs <;> decide) _
    · rcases hrangeCall with ⟨_, b⟩ | ⟨_, b⟩ <;> simp only [bootstrapAnchorPc, initialPc, codeSizeLimit, ffiOffset] at b ⊢ <;> omega
    · rcases hrangeCall with ⟨a, b⟩ | ⟨a, b⟩
      · left; split_ifs <;> (simp only [bootstrapAnchorPc, initialPc, ffiOffset] at a b ⊢; omega)
      · right; split_ifs <;> (simp only [bootstrapAnchorPc, initialPc, codeSizeLimit, ffiOffset] at a b ⊢; omega)
  have hhalt := exec_extCall_final decls K hadm panSt.memory st5 panSt.ffi (pcPop + 32) name bytes1 bytes2 ev
    hok5 hpc5 (by rw [hmem5]; exact hrel1.ordMem) hname targetPc htargetEq
    (by rw [hmem5, hok5.memDomain_eq, ← hok1.memDomain_eq]; simpa only [show 8 + 8 + 8 + 8 = 32 by decide] using hcCall)
    hrangeCall hoffCall
    (by rw [ha0_5, ha1_5]; exact hread1)
    (by rw [ha2_5, ha3_5]; exact hread2) hcall
  have hcomb := AsmRun.transHalt (AsmRun.trans hrunArgs hrunPops) hhalt
  rw [hstepsList] at hcomb
  change AsmHalt (mkSubmission decls K) st panSt.ffi _ (.ffiOutcome ev) panSt.ffi
  simpa only [Nat.add_assoc, show 8 + 3 = 11 from rfl] using hcomb

end InitECandidate.Solver.PanDirect
