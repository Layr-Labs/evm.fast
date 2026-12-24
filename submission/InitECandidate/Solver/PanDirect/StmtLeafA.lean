import InitECandidate.Solver.PanDirect.StmtCore

/-!
# Leaf Statement Soundness Part A (`StmtLeafA.lean`)

Proves `StmtPost` for:
- `exec_emitJump_near` (1-step 4-byte intra-function jump)
- `exec_const_small` (1-step 4-byte small constant `0 ≤ n ≤ 2047`)
- `exec_stmt_skip`, `exec_stmt_break`
- `exec_stmt_assign_local`, `exec_stmt_assign_global`
- `exec_stmt_store`, `exec_stmt_storeByte`
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.PanSemStateFiniteExact Flapjack.Basis.Pure.MlString
open Flapjack.Pancake.PanLang
open Flapjack.Compiler.Encoders.Asm
open Flapjack.Compiler.Encoders.AsmSem
open Flapjack.Compiler.Encoders.RiscV.Target
open Flapjack.Compiler.Backend.LabToTarget

set_option autoImplicit false

/-! ## Shared execution helpers: near jump & small constant -/

/-- Execute a 4-byte intra-function `emitJump curPc targetPc` in 1 step. -/
theorem exec_emitJump_near {σ : Type} (decls : List (DeclHOL 64)) (K : NatE)
    (st : AsmState 64) (io : HolFfiState σ) (curPc targetPc : Nat)
    (hok : AsmOkBase (mkSubmission decls K) st)
    (hpc : st.pc = BitVec.ofNat 64 curPc)
    (hcode : CodeAt st.mem st.memDomain curPc (emitJump curPc targetPc))
    (hrange : PcExecRange curPc 4)
    (hcur4 : curPc % 4 = 0) (htgt4 : targetPc % 4 = 0)
    (hcur63 : curPc < 2 ^ 63) (htgt63 : targetPc < 2 ^ 63)
    (hdiff : (curPc ≤ targetPc ∧ targetPc - curPc ≤ 1000000) ∨
             (targetPc ≤ curPc ∧ curPc - targetPc ≤ 1000000)) :
    AsmRun (mkSubmission decls K) st io 1 (updPc (BitVec.ofNat 64 targetPc) st) io := by
  have hbytes : instBytes (.jump (BitVec.ofNat 64 targetPc - BitVec.ofNat 64 curPc)) = 4 := by
    have h4 := emitJump_bytes_4 hcur63 htgt63 hdiff
    unfold emitJump at h4; rw [progBytesLen_cons, progBytesLen_nil, Nat.add_zero] at h4; exact h4
  have hsteps : instSteps (.jump (BitVec.ofNat 64 targetPc - BitVec.ofNat 64 curPc)) = 1 := by
    have := instBytes_eq_four_mul (.jump (BitVec.ofNat 64 targetPc - BitVec.ofNat 64 curPc))
    omega
  have hoffOk : asmJumpOffsetOkExact riscvConfig
      (BitVec.ofNat 64 targetPc - BitVec.ofNat 64 curPc) = true :=
    asmJumpOffsetOk_of_diff hcur63 htgt63 hcur4 htgt4
      (by rcases hdiff with ⟨a, b⟩ | ⟨a, b⟩ <;> [exact Or.inl ⟨a, by omega⟩; exact Or.inr ⟨a, by omega⟩])
  have htarget : BitVec.ofNat 64 curPc + (BitVec.ofNat 64 targetPc - BitVec.ofNat 64 curPc) =
      BitVec.ofNat 64 targetPc := by
    apply BitVec.eq_of_toNat_eq
    simp only [BitVec.toNat_add, BitVec.toNat_sub]; omega
  rw [← hsteps]
  apply AsmRun.step_eq (mkSubmission decls K) st _ io
    (.jump (BitVec.ofNat 64 targetPc - BitVec.ofNat 64 curPc))
    hok.memDomain_eq.symm
    (pcExecRange_disjoint decls K st curPc _ hpc (by change PcExecRange curPc (instBytes _); rw [hbytes]; exact hrange))
    (by rw [hpc]; exact (codeAt_cons.mp hcode).1)
    hok.lr_eq hok.be_eq hok.align_eq
    (by simp [asmUpd, jumpToOffset, hpc, htarget])
    (by simp [updPc, hok.not_failed])
    (by simp [asmOkExact, hoffOk])

/-- Small non-negative constant `0 ≤ n ≤ 2047` encodes to 4 bytes / 1 step. -/
theorem instBytes_const_small (r n : Nat) (hn : n ≤ 2047) :
    instBytes (.inst (.const r (BitVec.ofNat 64 n))) = 4 ∧
    instSteps (.inst (.const r (BitVec.ofNat 64 n))) = 1 := by
  have hstep : instSteps (.inst (.const r (BitVec.ofNat 64 n))) = 1 := by
    have hhi : BitVec.ofNat 64 n = (RiscV.L3.holWordExtract 12 11 0 (BitVec.ofNat 64 n)).signExtend 64 := by
      apply BitVec.eq_of_toNat_eq
      have h12 : (RiscV.L3.holWordExtract 12 11 0 (BitVec.ofNat 64 n)).toNat = n := by
        simp [RiscV.L3.holWordExtract, BitVec.toNat_ofNat]
        omega
      have h12_int : (RiscV.L3.holWordExtract 12 11 0 (BitVec.ofNat 64 n)).toInt = (n : Int) := by
        rw [BitVec.toInt_eq_toNat_cond, h12, if_pos (by omega)]
      rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : n < 2 ^ 64)]
      have hsx := BitVec.toInt_signExtend_of_le (x := RiscV.L3.holWordExtract 12 11 0 (BitVec.ofNat 64 n)) (by omega : 12 ≤ 64)
      rw [h12_int] at hsx
      rw [BitVec.toInt_eq_toNat_cond] at hsx
      split_ifs at hsx <;> omega
    -- Check `riscvAst (.inst (.const r (BitVec.ofNat 64 n)))` directly
    have hcond : (BitVec.ofNat 64 n == (RiscV.L3.holWordExtract 12 11 0 (BitVec.ofNat 64 n)).signExtend 64) = true :=
      beq_iff_eq.mpr hhi
    change (riscvAst (.inst (.const r (BitVec.ofNat 64 n)))).length = 1
    unfold riscvAst
    simp only [hcond, ↓reduceIte, List.length_singleton]
  have h4 := instBytes_eq_four_mul (.inst (.const r (BitVec.ofNat 64 n)))
  exact ⟨by omega, hstep⟩

/-- Helper: preserve `CodeAt` after a `StackMemFrame` write at `sp`. -/
theorem codeAt_preserved_by_stackMemFrame {m1 m2 : BitVec 64 → BitVec 8} {dom : BitVec 64 → Prop}
    {pc : Nat} {prog : List (HolAsm 64)} {sp : BitVec 64} {need : Nat}
    (hrange : PcExecRange pc (progBytesLen prog))
    (hsp : StackOk sp need)
    (hframe : StackMemFrame m1 m2 sp need)
    (hcode : CodeAt m1 dom pc prog) :
    CodeAt m2 dom pc prog := by
  have hlo_c : initialPc ≤ pc := by
    rcases hrange with ⟨a, _⟩ | ⟨a, _⟩
    · exact a
    · simp only [bootstrapAnchorPc, initialPc] at a ⊢; omega
  have hhi_c : pc + progBytesLen prog ≤ initialPc + codeSizeLimit := by
    rcases hrange with ⟨_, b⟩ | ⟨_, b⟩
    · simp only [bootstrapAnchorPc, initialPc, codeSizeLimit, ffiOffset] at b ⊢; omega
    · exact b
  apply codeAt_preserved_by_ram_write hlo_c hhi_c hcode
  intro x hx
  apply hframe; left
  have hd := regions_disjoint; have := hsp.2.1; simp only [heapStart] at hd; omega

/-! ## 1. `.skip` -/

theorem exec_stmt_skip {σ : Type} (L : ProgLayout) (decls : List (DeclHOL 64)) (K : NatE)
    (env : LocalEnv) (nextSlot fw aw curPc epiPc : Nat) (breakPc : Option Nat)
    (savedFp savedRa : BitVec 64) (panSt : PanSemStateFiniteExact 64 σ) (st : AsmState 64)
    (hrel : StateRel L decls K env fw aw 0 panSt st)
    (hpc : st.pc = BitVec.ofNat 64 curPc)
    (hwsFp : wordStoredAt st.mem (st.regs R_FP) savedFp)
    (hwsRa : wordStoredAt st.mem (st.regs R_FP + 8) savedRa) :
    StmtPost L decls K env nextSlot fw aw curPc epiPc breakPc .skip savedFp savedRa
      panSt st (stmtStraightSteps L env nextSlot .skip) none panSt := by
  refine ⟨st, AsmRun.refl _ _ _, hrel, by simpa [stmtBytes] using hpc, rfl,
    hwsFp, hwsRa, callerStackPreserved_refl _ _ _, shadowedMemPreserved_refl _ _ _⟩

/-! ## 2. `.break` -/

theorem exec_stmt_break {σ : Type} (L : ProgLayout) (decls : List (DeclHOL 64)) (K : NatE)
    (env : LocalEnv) (nextSlot fw aw curPc epiPc bpc : Nat)
    (savedFp savedRa : BitVec 64) (panSt : PanSemStateFiniteExact 64 σ) (st : AsmState 64)
    (hrel : StateRel L decls K env fw aw 0 panSt st)
    (hpc : st.pc = BitVec.ofNat 64 curPc)
    (hcode : CodeAt st.mem st.memDomain curPc (compileStmt L env nextSlot curPc epiPc (some bpc) .break))
    (hrange : PcExecRange curPc 4)
    (hcur4 : curPc % 4 = 0) (hbpc4 : bpc % 4 = 0)
    (hcur63 : curPc < 2 ^ 63) (hbpc63 : bpc < 2 ^ 63)
    (hdiff : (curPc ≤ bpc ∧ bpc - curPc ≤ 1000000) ∨ (bpc ≤ curPc ∧ curPc - bpc ≤ 1000000))
    (hwsFp : wordStoredAt st.mem (st.regs R_FP) savedFp)
    (hwsRa : wordStoredAt st.mem (st.regs R_FP + 8) savedRa) :
    StmtPost L decls K env nextSlot fw aw curPc epiPc (some bpc) .break savedFp savedRa
      panSt st (stmtStraightSteps L env nextSlot .break) (some .break) panSt := by
  have hrun := exec_emitJump_near decls K st panSt.ffi curPc bpc
    hrel.okBase hpc hcode hrange hcur4 hbpc4 hcur63 hbpc63 hdiff
  let st' := updPc (BitVec.ofNat 64 bpc) st
  have hrel' : StateRel L decls K env fw aw 0 panSt st' :=
    ⟨⟨hrel.okBase.memDomain_eq, hrel.okBase.lr_eq, hrel.okBase.be_eq, hrel.okBase.align_eq,
      hrel.okBase.not_failed⟩, hrel.codeLoaded, hrel.regBase, hrel.regGp, hrel.fpAligned,
      hrel.fpBounds, hrel.spEq, hrel.ordMem, hrel.globs, hrel.locals, hrel.declsOk⟩
  exact ⟨bpc, rfl, st', hrun, hrel', rfl, rfl, hwsFp, hwsRa,
    callerStackPreserved_refl _ _ _, shadowedMemPreserved_refl _ _ _⟩

/-! ## 3. `.assign .local x e` -/

theorem exec_stmt_assign_local {σ : Type} (L : ProgLayout) (decls : List (DeclHOL 64)) (K : NatE)
    (hadm : (mkSubmission decls K).Admitted)
    (env : LocalEnv) (nextSlot fw aw curPc epiPc : Nat) (breakPc : Option Nat)
    (savedFp savedRa : BitVec 64)
    (panSt : PanSemStateFiniteExact 64 σ) (st : AsmState 64)
    [DecidablePred panSt.memaddrs]
    (x : MlS) (e : ExpHOL 64) (v : ValueHOL 64)
    (hrel : StateRel L decls K env fw aw 0 panSt st)
    (hpc : st.pc = BitVec.ofNat 64 curPc)
    (hcode : CodeAt st.mem st.memDomain curPc (compileStmt L env nextSlot curPc epiPc breakPc (.assign .local x e)))
    (hrange : PcExecRange curPc (stmtBytes L env nextSlot (.assign .local x e)))
    (hwf : stmtWf L env nextSlot breakPc.isSome (.assign .local x e) = true)
    (hroom : stackStart + 8 * (fw + expStackNeed env e) ≤ (st.regs R_FP).toNat)
    (heval : panSt.evalHOLFinite e = some v)
    (hwsFp : wordStoredAt st.mem (st.regs R_FP) savedFp)
    (hwsRa : wordStoredAt st.mem (st.regs R_FP + 8) savedRa) :
    StmtPost L decls K env nextSlot fw aw curPc epiPc breakPc (.assign .local x e) savedFp savedRa
      panSt st (stmtStraightSteps L env nextSlot (.assign .local x e))
      none (setVarHOLFinite x v panSt) := by
  simp only [stmtWf] at hwf
  cases hlu : env.lookup x with
  | none => simp [hlu] at hwf
  | some slot =>
    rw [hlu] at hwf; dsimp only at hwf
    simp only [Bool.and_eq_true, beq_iff_eq] at hwf
    obtain ⟨hwfE, hinfE⟩ := hwf
    simp only [compileStmt, stmtBytes, stmtStraightSteps, hlu] at hcode hrange ⊢
    obtain ⟨shE, hinfE2, hshV, hflatE⟩ := evalHOLFinite_shape hrel e hwfE v heval
    rw [hinfE] at hinfE2; simp only [Option.some.injEq] at hinfE2; subst hinfE2
    have hlenV : (flattenWords v).length = shapeWords slot.shape := by
      rw [flattenWords_length_eq_shapeWords v (by rw [hshV]; exact hflatE), hshV]
    have hfpB : stackStart + 8 * fw ≤ (st.regs R_FP).toNat ∧ (st.regs R_FP).toNat + 16 + 8 * aw ≤ ramEnd :=
      ⟨by have := hrel.fpBounds.1; omega, hrel.fpBounds.2⟩
    have hslotIn : SlotInRange (st.regs R_FP) fw aw slot :=
      hrel.locals.1 slot (List.mem_of_find?_eq_some hlu)
    by_cases hfast : (isOneShape slot.shape && canCompileWord env 0 e) = true
    · simp only [hfast, ↓reduceIte] at hcode hrange ⊢
      simp only [Bool.and_eq_true] at hfast
      have hsh1 : slot.shape = .one := by cases hs : slot.shape <;> simp [hs, isOneShape] at hfast; rfl
      have hcan : canCompileWord env 0 e = true := hfast.2
      have hbSt : instBytes (.inst (.mem .store (scratchReg 0) (.addr R_FP (BitVec.ofInt 64 slot.fpOffset)))) = 4 := by
        rw [instBytes_eq_four_mul]; rfl
      rw [hbSt] at hrange
      rw [codeAt_append] at hcode; obtain ⟨hcW, hcSt⟩ := hcode
      obtain ⟨w, hfw, st1, hrun1, hok1, hpc1, hmem1, hw1, hregs1⟩ :=
        compileWord_correct L decls K hadm env fw aw 0 panSt st curPc 0 e v
          hrel hpc hcan hwfE heval hcW (pcExecRange_sub hrange (Nat.le_refl _) (by omega))
      have hfp1 : st1.regs R_FP = st.regs R_FP := hregs1 R_FP (Or.inr (by decide))
      have hsp1 : st1.regs R_SP = st.regs R_SP := hregs1 R_SP (Or.inr (by decide))
      have hbase1 : st1.regs R_BASE = BitVec.ofNat 64 sourceBase := (hregs1 R_BASE (Or.inr (by decide))).trans hrel.regBase
      have hgp1 : st1.regs R_GP = BitVec.ofNat 64 heapEnd := (hregs1 R_GP (Or.inr (by decide))).trans hrel.regGp
      have hdom1 : st1.memDomain = st.memDomain := by rw [hok1.memDomain_eq, hrel.okBase.memDomain_eq]
      obtain ⟨hoff, halign, _, _, _, hram, hdom⟩ :=
        slotWord_addr_props hadm hrel.fpAligned hfpB hslotIn 0 (by rw [hsh1, shapeWords]; omega)
      simp only [Int.ofNat_zero, mul_zero, sub_zero] at hoff halign hram hdom
      have hrunSt := exec_store64 decls K st1 panSt.ffi (curPc + progBytesLen (compileWord L env 0 e))
        (scratchReg 0) R_FP (BitVec.ofInt 64 slot.fpOffset) hok1 hpc1
        (by rw [hmem1, hdom1]; exact hcSt) (pcExecRange_sub hrange (by omega) (by omega))
        (by decide) (by decide) hoff (by rw [hfp1]; exact halign)
        (fun b hb => by rw [hfp1, hok1.memDomain_eq]; exact hdom b hb)
      let mem2 := memWriteWord64 st.mem (st.regs R_FP + BitVec.ofInt 64 slot.fpOffset) w
      let st2 := updPc (BitVec.ofNat 64 (curPc + progBytesLen (compileWord L env 0 e) + 4)) { st1 with mem := mem2 }
      have hrunSt' : AsmRun (mkSubmission decls K) st1 panSt.ffi 1 st2 panSt.ffi := by
        rw [hmem1, hfp1, hw1] at hrunSt; exact hrunSt
      have hwritten : ∀ (i : Nat) (hi : i < (flattenWords v).length),
          wordStoredAt mem2 (st.regs R_FP + BitVec.ofInt 64 (slot.fpOffset + (-8) * (i : Int))) (flattenWords v)[i] := by
        intro i hi
        have hi0 : i = 0 := by rw [hfw] at hi; simp at hi; omega
        subst hi0
        have hw0 : (flattenWords v)[0]'hi = w := by simp [hfw]
        rw [hw0]
        simpa [mem2] using wordStoredAt_memWriteWord64 st.mem (st.regs R_FP + BitVec.ofInt 64 slot.fpOffset) w
      have hother : ∀ a : BitVec 64,
          (∀ i : Nat, i < (flattenWords v).length → ∀ b : Nat, b < 8 →
            a ≠ st.regs R_FP + BitVec.ofInt 64 (slot.fpOffset + (-8) * (i : Int)) + BitVec.ofNat 64 b) →
          mem2 a = st.mem a := by
        intro a ha
        apply memWriteWord64_other
        intro b hb heq
        exact ha 0 (by rw [hfw]; simp) b hb (by simpa using heq)
      obtain ⟨hcode2, hord2, hglobs2, hloc2, hwsFp2, hwsRa2, hcall2, hshad2⟩ :=
        mem_write_active_slot_preserves hadm hfpB hrel.codeLoaded hrel.ordMem hrel.globs
          hrel.locals hwsFp hwsRa hlu hshV hwritten
          (by intro a ha; exact hother a (by intro i hi; exact ha i (by omega)))
      have hrel2 : StateRel L decls K env fw aw 0 (setVarHOLFinite x v panSt) st2 :=
        ⟨⟨hok1.memDomain_eq, hok1.lr_eq, hok1.be_eq, hok1.align_eq, hok1.not_failed⟩,
          by change ProgramCodeLoaded decls mem2 st1.memDomain; rw [hdom1]; exact hcode2,
          hbase1, hgp1,
          by change (st1.regs R_FP).toNat % 8 = 0; rw [hfp1]; exact hrel.fpAligned,
          by simpa only [st2, updPc, hfp1] using hrel.fpBounds,
          by change st1.regs R_SP = st1.regs R_FP - _; rw [hsp1, hfp1]; exact hrel.spEq,
          hord2, hglobs2, by change LocalEnvRel _ (st1.regs R_FP) _ _ _ _; rw [hfp1]; exact hloc2, hrel.declsOk⟩
      exact ⟨st2, AsmRun.trans hrun1 hrunSt', hrel2,
        by simp [st2, updPc, stmtBytes, hlu, hfast, hbSt, Nat.add_assoc], hfp1,
        hwsFp2, hwsRa2, hcall2, hshad2⟩
    simp only [hfast, Bool.false_eq_true, ↓reduceIte] at hcode hrange ⊢
    rw [codeAt_append] at hcode
    obtain ⟨hcE, hcPop⟩ := hcode
    have hspOk := stateRel_stackOk hrel (by simpa using hroom)
    obtain ⟨st1, hrun1, hok1, hpc1, hsp1, hregs1, hws1, hframe1⟩ :=
      compileExp_correct L decls K hadm env fw aw 0 panSt st curPc e v hrel hpc hcE
        (pcExecRange_sub hrange (Nat.le_refl _) (by omega)) hwfE (by simpa using hroom) heval
    have hfp1 : st1.regs R_FP = st.regs R_FP :=
      hregs1 R_FP (by decide) (by decide) (by decide) (by decide)
    have hbase1 : st1.regs R_BASE = BitVec.ofNat 64 sourceBase :=
      (hregs1 R_BASE (by decide) (by decide) (by decide) (by decide)).trans hrel.regBase
    have hgp1 : st1.regs R_GP = BitVec.ofNat 64 heapEnd :=
      (hregs1 R_GP (by decide) (by decide) (by decide) (by decide)).trans hrel.regGp
    have hrel1 : StateRel L decls K env fw aw (shapeWords slot.shape) panSt st1 :=
      stateRel_of_stackMemFrame hadm hrel hok1 hregs1
        (by rw [hsp1, hlenV, hrel.spEq, BitVec.sub_sub, ← BitVec.ofNat_add]; congr 2; omega)
        hspOk (by have := expOutWords_le_stackNeed L env e hwfE; simp only [expOutWords, hinfE] at this; omega) hframe1
    have hfpPres1 := frame_preserved_of_stackMemFrame hfpB hrel.locals.1
      (by simpa [hrel.spEq] using hframe1) hwsFp hwsRa
    have hcPop1 : CodeAt st1.mem st1.memDomain (curPc + progBytesLen (compileExp L env e))
        (emitPopWordsTo R_FP slot.fpOffset (-8) (flattenWords v).length) := by
      rw [hlenV, hok1.memDomain_eq, ← hrel.okBase.memDomain_eq]
      exact codeAt_preserved_by_stackMemFrame
        (pcExecRange_sub hrange (by omega) (by omega)) hspOk hframe1 hcPop
    have hwLeExp : shapeWords slot.shape ≤ expStackNeed env e := by
      have := expOutWords_le_stackNeed L env e hwfE; simpa only [expOutWords, hinfE] using this
    have hsp1Ok : StackOk (st1.regs R_SP) 0 := by
      have := stateRel_stackOk (room := 0) hrel1 (by rw [hfp1]; omega)
      simpa using this
    have hsp1_toNat : (st1.regs R_SP).toNat = (st.regs R_FP).toNat - 8 * (fw + shapeWords slot.shape) := by
      rw [hrel1.spEq, hfp1]
      have hle : 8 * (fw + shapeWords slot.shape) ≤ (st.regs R_FP).toNat := by
        simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hroom; omega
      have hlt : 8 * (fw + shapeWords slot.shape) < 2 ^ 64 := by have := (st.regs R_FP).isLt; omega
      rw [BitVec.toNat_sub_of_le (by simp [BitVec.le_def, BitVec.toNat_ofNat]; omega),
        BitVec.toNat_ofNat, Nat.mod_eq_of_lt hlt]
    have hwords1 : wordsStoredDown st1.mem
        (st1.regs R_SP + BitVec.ofNat 64 (8 * (flattenWords v).length) - 8) (flattenWords v) := by
      have haddr : st1.regs R_SP + BitVec.ofNat 64 (8 * (flattenWords v).length) - 8 = st.regs R_SP - 8 := by
        rw [hsp1]
        have hcan : st.regs R_SP - BitVec.ofNat 64 (8 * (flattenWords v).length) +
            BitVec.ofNat 64 (8 * (flattenWords v).length) = st.regs R_SP := by
          apply BitVec.eq_of_toNat_eq; simp
        rw [hcan]
      rwa [haddr]
    have hfpLeRoom : 8 * (fw + shapeWords slot.shape) ≤ (st.regs R_FP).toNat := by
      simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hroom; omega
    obtain ⟨mem2, t1', hrunPop, hwritten, hother⟩ :=
      exec_popWordsTo decls K hadm st1 panSt.ffi (curPc + progBytesLen (compileExp L env e))
        R_FP slot.fpOffset (-8) (flattenWords v) 0 hok1 hpc1 hcPop1
        (by rw [hlenV]; rw [emitPopWordsTo_bytes] at hrange; exact pcExecRange_sub hrange (by omega) (by omega))
        (by decide) (by decide) (by decide) hsp1Ok (by rw [hsp1_toNat, hlenV]; omega) hwords1
        (by
          intro i hi
          rw [hfp1, hsp1_toNat, hlenV]
          rw [show slot.fpOffset + (-8) * (i : Int) = slot.fpOffset - 8 * (i : Int) by omega]
          obtain ⟨hoff, halign, _, hreg, hstk, hram, hdom⟩ :=
            slotWord_addr_props hadm hrel.fpAligned hfpB hslotIn i (by omega)
          have hhd := regions_disjoint
          refine ⟨hoff, halign, by simp only [heapStart] at hhd; omega, hram,
            fun b hb => hok1.memDomain_eq ▸ hdom b hb, Or.inr ?_⟩
          rcases hreg with ⟨h1, _⟩ | ⟨h1, _⟩ <;> omega)
        (by
          intro i j hi hj hij bi bj hbi hbj
          rw [hfp1, show slot.fpOffset + (-8) * (i : Int) = slot.fpOffset - 8 * (i : Int) by omega,
            show slot.fpOffset + (-8) * (j : Int) = slot.fpOffset - 8 * (j : Int) by omega]
          exact slot_byte_ne_of_off_ne hfpB hslotIn hslotIn (by omega) (by omega) (by omega) hbi hbj)
    rw [hfp1] at hwritten hother
    have hloc1_fp : LocalEnvRel env (st.regs R_FP) fw aw panSt.locals st1.mem := by
      have hl := hrel1.locals; rwa [hfp1] at hl
    obtain ⟨hcode2, hord2, hglobs2, hloc2, hwsFp2, hwsRa2, hcall2, hshad2⟩ :=
      mem_write_active_slot_preserves hadm hfpB hrel1.codeLoaded hrel1.ordMem hrel1.globs
        hloc1_fp hfpPres1.1 hfpPres1.2.1 hlu hshV hwritten
        (by intro a ha; exact hother a (by intro i hi; exact ha i (by omega)))
    let st2 := updPc (BitVec.ofNat 64 (curPc + progBytesLen (compileExp L env e) + 12 * (flattenWords v).length))
      { updReg R_SP (st1.regs R_SP + BitVec.ofNat 64 (8 * (flattenWords v).length))
        (updReg R_T1 t1' st1) with mem := mem2 }
    have hsp2_eq : st2.regs R_SP = st.regs R_FP - BitVec.ofNat 64 (8 * (fw + 0)) := by
      simp only [st2, updPc, updReg, ↓reduceIte, hsp1]
      have hcan : st.regs R_SP - BitVec.ofNat 64 (8 * (flattenWords v).length) +
          BitVec.ofNat 64 (8 * (flattenWords v).length) = st.regs R_SP := by
        apply BitVec.eq_of_toNat_eq; simp
      rw [hcan, hrel.spEq]
    have hfp2_eq : st2.regs R_FP = st.regs R_FP := by
      simp only [st2, updPc, updReg, show R_FP ≠ R_SP by decide, show R_FP ≠ R_T1 by decide,
        ↓reduceIte, hfp1]
    have hrel2 : StateRel L decls K env fw aw 0 (setVarHOLFinite x v panSt) st2 :=
      ⟨⟨hok1.memDomain_eq, hok1.lr_eq, hok1.be_eq, hok1.align_eq, hok1.not_failed⟩,
        hcode2,
        by simp [st2, updPc, updReg, show R_BASE ≠ R_SP by decide, show R_BASE ≠ R_T1 by decide, hbase1],
        by simp [st2, updPc, updReg, show R_GP ≠ R_SP by decide, show R_GP ≠ R_T1 by decide, hgp1],
        by rw [hfp2_eq]; exact hrel.fpAligned, by rw [hfp2_eq]; exact hrel.fpBounds,
        by rw [hfp2_eq]; exact hsp2_eq,
        hord2, hglobs2, by rw [hfp2_eq]; exact hloc2, hrel.declsOk⟩
    refine ⟨st2, ?_, hrel2, ?_, hfp2_eq, hwsFp2, hwsRa2,
      callerStackPreserved_trans hfpPres1.2.2.1 hcall2,
      shadowedMemPreserved_trans hfpPres1.2.2.2 hshad2⟩
    · rw [← hlenV]; exact AsmRun.trans hrun1 hrunPop
    · simp only [st2, updPc, stmtBytes, hlu, hfast, Bool.false_eq_true, ↓reduceIte, emitPopWordsTo_bytes, hlenV, Nat.add_assoc]

/-! ## 4. `.assign .global g e` -/

theorem exec_stmt_assign_global {σ : Type} (L : ProgLayout) (decls : List (DeclHOL 64)) (K : NatE)
    (hadm : (mkSubmission decls K).Admitted)
    (env : LocalEnv) (nextSlot fw aw curPc epiPc : Nat) (breakPc : Option Nat)
    (savedFp savedRa : BitVec 64)
    (panSt : PanSemStateFiniteExact 64 σ) (st : AsmState 64)
    [DecidablePred panSt.memaddrs]
    (g : MlS) (e : ExpHOL 64) (v : ValueHOL 64)
    (hrel : StateRel L decls K env fw aw 0 panSt st)
    (hpc : st.pc = BitVec.ofNat 64 curPc)
    (hcode : CodeAt st.mem st.memDomain curPc (compileStmt L env nextSlot curPc epiPc breakPc (.assign .global g e)))
    (hrange : PcExecRange curPc (stmtBytes L env nextSlot (.assign .global g e)))
    (hwf : stmtWf L env nextSlot breakPc.isSome (.assign .global g e) = true)
    (hroom : stackStart + 8 * (fw + expStackNeed env e) ≤ (st.regs R_FP).toNat)
    (heval : panSt.evalHOLFinite e = some v)
    (hwsFp : wordStoredAt st.mem (st.regs R_FP) savedFp)
    (hwsRa : wordStoredAt st.mem (st.regs R_FP + 8) savedRa) :
    StmtPost L decls K env nextSlot fw aw curPc epiPc breakPc (.assign .global g e) savedFp savedRa
      panSt st (stmtStraightSteps L env nextSlot (.assign .global g e))
      none (setGlobalHOLFinite g v panSt) := by
  simp only [stmtWf, Bool.and_eq_true, Option.isSome_iff_exists, beq_iff_eq] at hwf
  obtain ⟨⟨⟨idx, hidx⟩, hwfE⟩, hinfE⟩ := hwf
  have hget : L.globals[idx]? = some g := listIdxOf_getElem? hidx
  have hidxLt : idx < globalsWords := by
    have := (List.getElem?_eq_some_iff.mp hget).1; have := hrel.globs.1; omega
  obtain ⟨shE, hinfE2, hshV, _⟩ := evalHOLFinite_shape hrel e hwfE v heval
  rw [hinfE] at hinfE2; simp only [Option.some.injEq] at hinfE2; subst hinfE2
  cases v with
  | rStruct _ | nStruct _ _ => simp [shapeOfHOLExact] at hshV
  | val wl =>
    cases wl with
    | word w =>
      simp only [compileStmt, stmtBytes, stmtStraightSteps, hidx] at hcode hrange ⊢
      have hfpB : stackStart + 8 * fw ≤ (st.regs R_FP).toNat ∧ (st.regs R_FP).toNat + 16 + 8 * aw ≤ ramEnd :=
        ⟨by have := hrel.fpBounds.1; omega, hrel.fpBounds.2⟩
      have hgLt : heapEnd + 8 * idx + 8 ≤ stackStart := by
        simp only [heapEnd, stackStart, ramEnd, ramStart, ramSize, stackSize, globalsWords] at hidxLt ⊢; omega
      by_cases hcan : canCompileWord env 0 e = true
      · simp only [hcan, ↓reduceIte] at hcode hrange ⊢
        have hbSt : instBytes (.inst (.mem .store (scratchReg 0) (.addr R_GP (BitVec.ofNat 64 (8 * idx))))) = 4 := by
          rw [instBytes_eq_four_mul]; rfl
        rw [hbSt] at hrange
        rw [codeAt_append] at hcode; obtain ⟨hcW, hcSt⟩ := hcode
        obtain ⟨w', hfw', st1, hrun1, hok1, hpc1, hmem1, hw1, hregs1⟩ :=
          compileWord_correct L decls K hadm env fw aw 0 panSt st curPc 0 e (.val (.word w))
            hrel hpc hcan hwfE heval hcW (pcExecRange_sub hrange (Nat.le_refl _) (by omega))
        have hwEq : w' = w := by simp [flattenWords] at hfw'; exact hfw'.symm
        rw [hwEq] at hw1
        have hfp1 : st1.regs R_FP = st.regs R_FP := hregs1 R_FP (Or.inr (by decide))
        have hsp1 : st1.regs R_SP = st.regs R_SP := hregs1 R_SP (Or.inr (by decide))
        have hbase1 : st1.regs R_BASE = BitVec.ofNat 64 sourceBase := (hregs1 R_BASE (Or.inr (by decide))).trans hrel.regBase
        have hgp1 : st1.regs R_GP = BitVec.ofNat 64 heapEnd := (hregs1 R_GP (Or.inr (by decide))).trans hrel.regGp
        have hdom1 : st1.memDomain = st.memDomain := by rw [hok1.memDomain_eq, hrel.okBase.memDomain_eq]
        have haddrG : st1.regs R_GP + BitVec.ofNat 64 (8 * idx) = BitVec.ofNat 64 (heapEnd + 8 * idx) := by
          rw [hgp1, ← BitVec.ofNat_add]
        have hdomG : ∀ b : Nat, b < 8 → st1.memDomain (st1.regs R_GP + BitVec.ofNat 64 (8 * idx) + BitVec.ofNat 64 b) := by
          intro b hb
          rw [hok1.memDomain_eq, haddrG]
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
        have halignG : (st1.regs R_GP + BitVec.ofNat 64 (8 * idx)).toNat % 8 = 0 := by
          rw [haddrG, BitVec.toNat_ofNat,
            Nat.mod_eq_of_lt (by simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hgLt; omega : heapEnd + 8 * idx < 2 ^ 64)]
          have : heapEnd % 8 = 0 := by decide
          omega
        have hrunSt := exec_store64 decls K st1 panSt.ffi (curPc + progBytesLen (compileWord L env 0 e))
          (scratchReg 0) R_GP (BitVec.ofNat 64 (8 * idx)) hok1 hpc1
          (by rw [hmem1, hdom1]; exact hcSt) (pcExecRange_sub hrange (by omega) (by omega))
          (by decide) (by decide) (globalOffset_ok idx hidxLt) halignG hdomG
        let gAddr := BitVec.ofNat 64 (heapEnd + 8 * idx)
        let st2 := updPc (BitVec.ofNat 64 (curPc + progBytesLen (compileWord L env 0 e) + 4))
          { st1 with mem := memWriteWord64 st.mem gAddr w }
        have hrunSt' : AsmRun (mkSubmission decls K) st1 panSt.ffi 1 st2 panSt.ffi := by
          rw [hmem1, haddrG, hw1] at hrunSt; exact hrunSt
        have hgToNat : gAddr.toNat = heapEnd + 8 * idx := by
          simp only [gAddr, BitVec.toNat_ofNat]
          exact Nat.mod_eq_of_lt (by simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hgLt; omega)
        have hgHi : gAddr.toNat + 8 < 2 ^ 64 := by
          rw [hgToNat]; simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hgLt; omega
        have hpresLt : ∀ a : BitVec 64, a.toNat < heapEnd → st2.mem a = st.mem a := fun a ha =>
          memWriteWord64_preserves_lt (lo := heapEnd) (by omega) hgHi ha
        have hpresGe : ∀ a : BitVec 64, stackStart ≤ a.toNat → st2.mem a = st.mem a := fun a ha =>
          memWriteWord64_preserves_ge (hi := stackStart) (by omega) ha
        have hcode2 : ProgramCodeLoaded decls st2.mem st2.memDomain := by
          apply programCodeLoaded_preserved_by_ram_write hadm (by change ProgramCodeLoaded decls st.mem st1.memDomain; rw [hdom1]; exact hrel.codeLoaded)
          intro a ha; apply hpresLt; have hd := regions_disjoint; simp only [heapStart] at hd; omega
        have hord2 : OrdinaryMemRel panSt.memory st2.mem := by
          intro a ha; have h1 := hrel.ordMem a ha
          cases hm : panSt.memory a with
          | word wa =>
            rw [hm] at h1; apply wordStoredAt_congr h1; intro b hb; apply hpresLt
            have hdom := (ordinaryDomain_iff a).mp ha; unfold inOrdinaryBytes at hdom
            have hhe8 : heapEnd % 8 = 0 := by decide
            have hd := regions_disjoint
            rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
              Nat.mod_eq_of_lt (by simp only [heapStart] at hd; omega : a.toNat + b < 2 ^ 64)]; omega
        have hglobs2 : GlobalsRel L (setGlobalHOLFinite g (.val (.word w)) panSt).globals st2.mem := by
          refine ⟨hrel.globs.1, hrel.globs.2.1, fun i gi hgetI => ?_⟩
          have hupd : (setGlobalHOLFinite g (.val (.word w)) panSt).globals.lookup gi =
              if gi = g then some (.val (.word w)) else panSt.globals.lookup gi := by
            change (panSt.globals.update (g, .val (.word w))).lookup gi = _
            rw [HolFiniteMapExact.lookup_update_pointwise]
          rw [hupd]
          by_cases hgi : gi = g
          · subst hgi
            have hiEq : i = idx := by
              have h1 := List.getElem?_eq_some_iff.mp hgetI; have h2 := List.getElem?_eq_some_iff.mp hget
              exact (List.nodup_iff_injective_getElem.mp hrel.globs.2.1)
                (a₁ := ⟨i, h1.1⟩) (a₂ := ⟨idx, h2.1⟩) (h1.2.trans h2.2.symm) |> congrArg Fin.val
            subst hiEq; exact ⟨w, by simp, wordStoredAt_memWriteWord64 st.mem gAddr w⟩
          · rw [if_neg hgi]
            obtain ⟨wi, hwi, hwsi⟩ := hrel.globs.2.2 i gi hgetI
            have hneI : i ≠ idx := by intro heq; subst heq; rw [hget] at hgetI; simp at hgetI; exact hgi hgetI.symm
            have hiLt : i < globalsWords := by have := (List.getElem?_eq_some_iff.mp hgetI).1; have := hrel.globs.1; omega
            have hiB : heapEnd + 8 * i + 8 ≤ stackStart := by
              simp only [heapEnd, stackStart, ramEnd, ramStart, ramSize, stackSize, globalsWords] at hiLt ⊢; omega
            refine ⟨wi, hwi, wordStoredAt_congr hwsi fun b hb => ?_⟩
            apply memWriteWord64_other; intro bj hbj heq
            have hnat := congrArg BitVec.toNat heq
            have hlt1 : heapEnd + 8 * i < 2 ^ 64 := by simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hiB; omega
            have hlt2 : heapEnd + 8 * i + b < 2 ^ 64 := by simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hiB; omega
            rw [BitVec.toNat_add, BitVec.toNat_add, BitVec.toNat_ofNat, BitVec.toNat_ofNat,
              BitVec.toNat_ofNat, BitVec.toNat_ofNat,
              Nat.mod_eq_of_lt hlt1, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
              Nat.mod_eq_of_lt (by simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hgLt; omega : heapEnd + 8 * idx < 2 ^ 64),
              Nat.mod_eq_of_lt hlt2, Nat.mod_eq_of_lt (by omega : bj < 2 ^ 64),
              Nat.mod_eq_of_lt (by simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hgLt; omega : heapEnd + 8 * idx + bj < 2 ^ 64)] at hnat
            omega
        have hloc2 : LocalEnvRel env (st.regs R_FP) fw aw panSt.locals st2.mem := by
          refine ⟨hrel.locals.1, hrel.locals.2.1, fun y s hluY => ?_⟩
          obtain ⟨vy, hvy, hshvy, hwsy⟩ := hrel.locals.2.2 y s hluY
          have hsMem : s ∈ env := List.mem_of_find?_eq_some hluY
          have hlenVy : (flattenWords vy).length = shapeWords s.shape := by
            rw [flattenWords_length_eq_shapeWords vy (by rw [hshvy]; exact (hrel.locals.1 s hsMem).1), hshvy]
          refine ⟨vy, hvy, hshvy, wordsStoredDown_congr hwsy fun j hj b hb => ?_⟩
          rw [← fp_add_ofInt_sub]; apply hpresGe
          have := (slot_byte_bounds (i := j) (b := b) hfpB (hrel.locals.1 s hsMem) (by omega) hb).1
          rwa [show s.fpOffset + (-8) * (j : Int) = s.fpOffset - 8 * (j : Int) by omega] at this
        have hwsFp2 : wordStoredAt st2.mem (st.regs R_FP) savedFp := by
          apply wordStoredAt_congr hwsFp; intro b hb; apply hpresGe
          rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
            Nat.mod_eq_of_lt (by simp only [ramEnd, ramStart, ramSize] at hfpB; omega : (st.regs R_FP).toNat + b < 2 ^ 64)]; omega
        have hwsRa2 : wordStoredAt st2.mem (st.regs R_FP + 8) savedRa := by
          apply wordStoredAt_congr hwsRa; intro b hb; apply hpresGe
          have hfp8 : (st.regs R_FP + 8).toNat = (st.regs R_FP).toNat + 8 := by
            rw [BitVec.toNat_add, show (8 : BitVec 64).toNat = 8 from rfl,
              Nat.mod_eq_of_lt (by simp only [ramEnd, ramStart, ramSize] at hfpB; omega)]
          rw [BitVec.toNat_add, hfp8, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
            Nat.mod_eq_of_lt (by simp only [ramEnd, ramStart, ramSize] at hfpB; omega : (st.regs R_FP).toNat + 8 + b < 2 ^ 64)]; omega
        have hcall2 : CallerStackPreserved (st.regs R_FP) aw st.mem st2.mem := fun a ha => hpresGe a (by omega)
        have hshad2 : ShadowedMemPreserved env (st.regs R_FP) st.mem st2.mem := by
          intro s hs _ j hj b hb; apply hpresGe
          have := (slot_byte_bounds hfpB (hrel.locals.1 s hs) hj hb).1
          rwa [show s.fpOffset + (-8) * (j : Int) = s.fpOffset - 8 * (j : Int) by omega] at this
        have hrel2 : StateRel L decls K env fw aw 0 (setGlobalHOLFinite g (.val (.word w)) panSt) st2 :=
          ⟨⟨hok1.memDomain_eq, hok1.lr_eq, hok1.be_eq, hok1.align_eq, hok1.not_failed⟩,
            hcode2, hbase1, hgp1,
            by change (st1.regs R_FP).toNat % 8 = 0; rw [hfp1]; exact hrel.fpAligned,
            by simpa only [st2, updPc, hfp1] using hrel.fpBounds,
            by change st1.regs R_SP = st1.regs R_FP - _; rw [hsp1, hfp1]; exact hrel.spEq,
            hord2, hglobs2, by change LocalEnvRel _ (st1.regs R_FP) _ _ _ _; rw [hfp1]; exact hloc2, hrel.declsOk⟩
        exact ⟨st2, AsmRun.trans hrun1 hrunSt', hrel2,
          by simp [st2, updPc, stmtBytes, hidx, hcan, hbSt, Nat.add_assoc], hfp1,
          hwsFp2, hwsRa2, hcall2, hshad2⟩
      simp only [hcan, Bool.false_eq_true, ↓reduceIte] at hcode hrange ⊢
      have hbPop : progBytesLen (emitPop R_T0) = 8 := by decide
      have hbSt : instBytes (.inst (.mem .store R_T0 (.addr R_GP (BitVec.ofNat 64 (8 * idx))))) = 4 := by
        simp [instBytes, riscvEnc, riscvAst, riscvMemop, riscvEncode]
      rw [codeAt_append, codeAt_append] at hcode
      obtain ⟨⟨hcE, hcPop⟩, hcSt⟩ := hcode
      rw [progBytesLen_append, hbPop] at hcSt
      rw [hbPop, hbSt] at hrange
      have hspOk := stateRel_stackOk hrel (by simpa using hroom)
      obtain ⟨st1, hrun1, hok1, hpc1, hsp1, hregs1, hws1, hframe1⟩ :=
        compileExp_correct L decls K hadm env fw aw 0 panSt st curPc e (.val (.word w)) hrel hpc hcE
          (pcExecRange_sub hrange (Nat.le_refl _) (by omega)) hwfE (by simpa using hroom) heval
      have hfp1 : st1.regs R_FP = st.regs R_FP :=
        hregs1 R_FP (by decide) (by decide) (by decide) (by decide)
      have hbase1 : st1.regs R_BASE = BitVec.ofNat 64 sourceBase :=
        (hregs1 R_BASE (by decide) (by decide) (by decide) (by decide)).trans hrel.regBase
      have hgp1 : st1.regs R_GP = BitVec.ofNat 64 heapEnd :=
        (hregs1 R_GP (by decide) (by decide) (by decide) (by decide)).trans hrel.regGp
      have hrel1 : StateRel L decls K env fw aw 1 panSt st1 :=
        stateRel_of_stackMemFrame hadm hrel hok1 hregs1
          (by rw [hsp1, hrel.spEq]; simp only [flattenWords, List.length_singleton, Nat.mul_one, BitVec.sub_sub, ← BitVec.ofNat_add]; congr 2)
          hspOk (by have := expOutWords_le_stackNeed L env e hwfE; simp only [expOutWords, hinfE, shapeWords] at this; omega) hframe1
      have hfpPres1 := frame_preserved_of_stackMemFrame hfpB hrel.locals.1
        (by simpa [hrel.spEq] using hframe1) hwsFp hwsRa
      have hcPop1 : CodeAt st1.mem st1.memDomain (curPc + progBytesLen (compileExp L env e)) (emitPop R_T0) := by
        rw [hok1.memDomain_eq, ← hrel.okBase.memDomain_eq]
        exact codeAt_preserved_by_stackMemFrame (by rw [hbPop]; exact pcExecRange_sub hrange (by omega) (by omega)) hspOk hframe1 hcPop
      have hcSt1 : CodeAt st1.mem st1.memDomain (curPc + progBytesLen (compileExp L env e) + 8)
          [.inst (.mem .store R_T0 (.addr R_GP (BitVec.ofNat 64 (8 * idx))))] := by
        rw [hok1.memDomain_eq, ← hrel.okBase.memDomain_eq]
        exact codeAt_preserved_by_stackMemFrame
          (by rw [progBytesLen_cons, progBytesLen_nil, Nat.add_zero, hbSt]; exact pcExecRange_sub hrange (by omega) (by omega))
          hspOk hframe1 hcSt
      have hsp1_eq : st1.regs R_SP = st.regs R_SP - 8 := by simpa [flattenWords] using hsp1
      have hsp1_toNat : (st1.regs R_SP).toNat = (st.regs R_SP).toNat - 8 := by
        rw [hsp1_eq]
        have hsp8 : 8 ≤ (st.regs R_SP).toNat := by
          have := hspOk.2.1; simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at this; omega
        rw [BitVec.toNat_sub_of_le (by simp [BitVec.le_def]; omega)]; simp
      have hsp1Ok : StackOk (st1.regs R_SP) 0 := by
        have := stateRel_stackOk (room := 0) hrel1 (by
          rw [hfp1]; have := expOutWords_le_stackNeed L env e hwfE; simp only [expOutWords, hinfE, shapeWords] at this; omega)
        simpa using this
      have hw1 : wordStoredAt st1.mem (st1.regs R_SP) w := by
        have := hws1 0 (by simp [flattenWords]); simpa [flattenWords, hsp1_eq] using this
      have hrunPop := exec_pop decls K hadm st1 panSt.ffi (curPc + progBytesLen (compileExp L env e))
        R_T0 0 w hok1 hpc1 hcPop1 (pcExecRange_sub hrange (by omega) (by omega))
        (by decide) (by decide) hsp1Ok (by rw [hsp1_toNat]; have := hspOk.2.2; omega) hw1
      let st2 := updPc (BitVec.ofNat 64 (curPc + progBytesLen (compileExp L env e) + 8))
        (updReg R_SP (st1.regs R_SP + 8) (updReg R_T0 w st1))
      have hok2 : AsmOkBase (mkSubmission decls K) st2 :=
        ⟨hok1.memDomain_eq, hok1.lr_eq, hok1.be_eq, hok1.align_eq, hok1.not_failed⟩
      have haddrG : st2.regs R_GP + BitVec.ofNat 64 (8 * idx) = BitVec.ofNat 64 (heapEnd + 8 * idx) := by
        simp only [st2, updPc, updReg, show R_GP ≠ R_SP by decide, show R_GP ≠ R_T0 by decide,
          ↓reduceIte, hgp1, ← BitVec.ofNat_add]
      have hdomG : ∀ b : Nat, b < 8 → st2.memDomain (st2.regs R_GP + BitVec.ofNat 64 (8 * idx) + BitVec.ofNat 64 b) := by
        intro b hb
        rw [hok2.memDomain_eq, haddrG]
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
      have halignG : (st2.regs R_GP + BitVec.ofNat 64 (8 * idx)).toNat % 8 = 0 := by
        rw [haddrG, BitVec.toNat_ofNat,
          Nat.mod_eq_of_lt (by simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hgLt; omega : heapEnd + 8 * idx < 2 ^ 64)]
        have : heapEnd % 8 = 0 := by decide
        omega
      have hrunSt := exec_store64 decls K st2 panSt.ffi (curPc + progBytesLen (compileExp L env e) + 8)
        R_T0 R_GP (BitVec.ofNat 64 (8 * idx)) hok2 rfl hcSt1
        (pcExecRange_sub hrange (by omega) (by omega)) (by decide) (by decide)
        (globalOffset_ok idx hidxLt) halignG hdomG
      have ht0_2 : st2.regs R_T0 = w := by simp [st2, updPc, updReg, show R_T0 ≠ R_SP by decide]
      let gAddr := BitVec.ofNat 64 (heapEnd + 8 * idx)
      let st3 := updPc (BitVec.ofNat 64 (curPc + progBytesLen (compileExp L env e) + 8 + 4))
        { st2 with mem := memWriteWord64 st1.mem gAddr w }
      have hrunSt' : AsmRun (mkSubmission decls K) st2 panSt.ffi 1 st3 panSt.ffi := by
        rw [haddrG, ht0_2] at hrunSt; exact hrunSt
      have hgToNat : gAddr.toNat = heapEnd + 8 * idx := by
        simp only [gAddr, BitVec.toNat_ofNat]
        exact Nat.mod_eq_of_lt (by simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hgLt; omega)
      have hgHi : gAddr.toNat + 8 < 2 ^ 64 := by
        rw [hgToNat]; simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hgLt; omega
      have hpresLt : ∀ a : BitVec 64, a.toNat < heapEnd → st3.mem a = st1.mem a := by
        intro a ha; exact memWriteWord64_preserves_lt (lo := heapEnd) (by omega) hgHi ha
      have hpresGe : ∀ a : BitVec 64, stackStart ≤ a.toNat → st3.mem a = st1.mem a := by
        intro a ha; exact memWriteWord64_preserves_ge (hi := stackStart) (by omega) ha
      have hfp3 : st3.regs R_FP = st.regs R_FP := by
        simp [st3, st2, updPc, updReg, show R_FP ≠ R_SP by decide, show R_FP ≠ R_T0 by decide, hfp1]
      have hsp3 : st3.regs R_SP = st.regs R_FP - BitVec.ofNat 64 (8 * (fw + 0)) := by
        simp only [st3, st2, updPc, updReg, ↓reduceIte, hsp1_eq]
        have : st.regs R_SP - 8 + 8 = st.regs R_SP := by
          apply BitVec.eq_of_toNat_eq; simp
        rw [this, hrel.spEq]
      have hcode3 : ProgramCodeLoaded decls st3.mem st3.memDomain := by
        apply programCodeLoaded_preserved_by_ram_write hadm hrel1.codeLoaded
        intro a ha; apply hpresLt; have hd := regions_disjoint; simp only [heapStart] at hd; omega
      have hord3 : OrdinaryMemRel panSt.memory st3.mem := by
        intro a ha
        have h1 := hrel1.ordMem a ha
        cases hm : panSt.memory a with
        | word wa =>
          rw [hm] at h1
          apply wordStoredAt_congr h1
          intro b hb
          apply hpresLt
          have hdom := (ordinaryDomain_iff a).mp ha; unfold inOrdinaryBytes at hdom
          have hhe8 : heapEnd % 8 = 0 := by decide
          have hd := regions_disjoint
          rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
            Nat.mod_eq_of_lt (by simp only [heapStart] at hd; omega : a.toNat + b < 2 ^ 64)]
          omega
      have hglobs3 : GlobalsRel L (setGlobalHOLFinite g (.val (.word w)) panSt).globals st3.mem := by
        refine ⟨hrel1.globs.1, hrel1.globs.2.1, fun i gi hgetI => ?_⟩
        have hupd : (setGlobalHOLFinite g (.val (.word w)) panSt).globals.lookup gi =
            if gi = g then some (.val (.word w)) else panSt.globals.lookup gi := by
          change (panSt.globals.update (g, .val (.word w))).lookup gi = _
          rw [HolFiniteMapExact.lookup_update_pointwise]
        rw [hupd]
        by_cases hgi : gi = g
        · subst hgi
          have hiEq : i = idx := by
            have h1 := List.getElem?_eq_some_iff.mp hgetI
            have h2 := List.getElem?_eq_some_iff.mp hget
            exact (List.nodup_iff_injective_getElem.mp hrel1.globs.2.1)
              (a₁ := ⟨i, h1.1⟩) (a₂ := ⟨idx, h2.1⟩) (h1.2.trans h2.2.symm) |> congrArg Fin.val
          subst hiEq
          exact ⟨w, by simp, wordStoredAt_memWriteWord64 st1.mem gAddr w⟩
        · rw [if_neg hgi]
          obtain ⟨wi, hwi, hwsi⟩ := hrel1.globs.2.2 i gi hgetI
          have hneI : i ≠ idx := by
            intro heq; subst heq; rw [hget] at hgetI; simp at hgetI; exact hgi hgetI.symm
          have hiLt : i < globalsWords := by
            have := (List.getElem?_eq_some_iff.mp hgetI).1; have := hrel1.globs.1; omega
          have hiB : heapEnd + 8 * i + 8 ≤ stackStart := by
            simp only [heapEnd, stackStart, ramEnd, ramStart, ramSize, stackSize, globalsWords] at hiLt ⊢; omega
          refine ⟨wi, hwi, wordStoredAt_congr hwsi fun b hb => ?_⟩
          apply memWriteWord64_other
          intro bj hbj heq
          have hnat := congrArg BitVec.toNat heq
          have hlt1 : heapEnd + 8 * i < 2 ^ 64 := by
            simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hiB; omega
          have hlt2 : heapEnd + 8 * i + b < 2 ^ 64 := by
            simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hiB; omega
          rw [BitVec.toNat_add, BitVec.toNat_add, BitVec.toNat_ofNat, BitVec.toNat_ofNat,
            BitVec.toNat_ofNat, BitVec.toNat_ofNat,
            Nat.mod_eq_of_lt hlt1, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
            Nat.mod_eq_of_lt (by simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hgLt; omega : heapEnd + 8 * idx < 2 ^ 64),
            Nat.mod_eq_of_lt hlt2,
            Nat.mod_eq_of_lt (by omega : bj < 2 ^ 64),
            Nat.mod_eq_of_lt (by simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hgLt; omega : heapEnd + 8 * idx + bj < 2 ^ 64)] at hnat
          omega
      have hloc3 : LocalEnvRel env (st.regs R_FP) fw aw panSt.locals st3.mem := by
        have hl1 := hrel1.locals; rw [hfp1] at hl1
        refine ⟨hl1.1, hl1.2.1, fun y s hluY => ?_⟩
        obtain ⟨vy, hvy, hshvy, hwsy⟩ := hl1.2.2 y s hluY
        have hsMem : s ∈ env := List.mem_of_find?_eq_some hluY
        have hlenVy : (flattenWords vy).length = shapeWords s.shape := by
          rw [flattenWords_length_eq_shapeWords vy (by rw [hshvy]; exact (hl1.1 s hsMem).1), hshvy]
        refine ⟨vy, hvy, hshvy, wordsStoredDown_congr hwsy fun j hj b hb => ?_⟩
        rw [← fp_add_ofInt_sub]
        apply hpresGe
        have := (slot_byte_bounds (i := j) (b := b) hfpB (hl1.1 s hsMem) (by omega) hb).1
        rwa [show s.fpOffset + (-8) * (j : Int) = s.fpOffset - 8 * (j : Int) by omega] at this
      have hwsFp3 : wordStoredAt st3.mem (st.regs R_FP) savedFp := by
        apply wordStoredAt_congr hfpPres1.1
        intro b hb; apply hpresGe
        rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
          Nat.mod_eq_of_lt (by simp only [ramEnd, ramStart, ramSize] at hfpB; omega : (st.regs R_FP).toNat + b < 2 ^ 64)]
        omega
      have hwsRa3 : wordStoredAt st3.mem (st.regs R_FP + 8) savedRa := by
        apply wordStoredAt_congr hfpPres1.2.1
        intro b hb; apply hpresGe
        have hfp8 : (st.regs R_FP + 8).toNat = (st.regs R_FP).toNat + 8 := by
          rw [BitVec.toNat_add, show (8 : BitVec 64).toNat = 8 from rfl,
            Nat.mod_eq_of_lt (by simp only [ramEnd, ramStart, ramSize] at hfpB; omega)]
        rw [BitVec.toNat_add, hfp8, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
          Nat.mod_eq_of_lt (by simp only [ramEnd, ramStart, ramSize] at hfpB; omega : (st.regs R_FP).toNat + 8 + b < 2 ^ 64)]
        omega
      have hcall3 : CallerStackPreserved (st.regs R_FP) aw st1.mem st3.mem :=
        fun a ha => hpresGe a (by omega)
      have hshad3 : ShadowedMemPreserved env (st.regs R_FP) st1.mem st3.mem := by
        intro s hs _ j hj b hb
        apply hpresGe
        have := (slot_byte_bounds hfpB (hrel.locals.1 s hs) hj hb).1
        rwa [show s.fpOffset + (-8) * (j : Int) = s.fpOffset - 8 * (j : Int) by omega] at this
      have hrel3 : StateRel L decls K env fw aw 0 (setGlobalHOLFinite g (.val (.word w)) panSt) st3 :=
        ⟨⟨hok2.memDomain_eq, hok2.lr_eq, hok2.be_eq, hok2.align_eq, hok2.not_failed⟩,
          hcode3,
          by simp [st3, st2, updPc, updReg, show R_BASE ≠ R_SP by decide, show R_BASE ≠ R_T0 by decide, hbase1],
          by simp [st3, st2, updPc, updReg, show R_GP ≠ R_SP by decide, show R_GP ≠ R_T0 by decide, hgp1],
          by rw [hfp3]; exact hrel.fpAligned, by rw [hfp3]; exact hrel.fpBounds,
          by rw [hfp3]; exact hsp3, hord3, hglobs3, by rw [hfp3]; exact hloc3, hrel.declsOk⟩
      refine ⟨st3, ?_, hrel3, ?_, hfp3, hwsFp3, hwsRa3,
        callerStackPreserved_trans hfpPres1.2.2.1 hcall3,
        shadowedMemPreserved_trans hfpPres1.2.2.2 hshad3⟩
      · change AsmRun (mkSubmission decls K) st panSt.ffi (progStepsLen (compileExp L env e) + 3) st3 panSt.ffi
        simpa only [Nat.add_assoc, show 2 + 1 = 3 from rfl] using AsmRun.trans (AsmRun.trans hrun1 hrunPop) hrunSt'
      · simp only [st3, updPc, stmtBytes, hidx, hcan, Bool.false_eq_true, ↓reduceIte, hbPop, hbSt, Nat.add_assoc]

/-! ## 5. `.store addr e` -/

/-- Helper: `panMemStoresHOL a (ws.map .word) ordinaryDomain m = some m'` characterizes
each word address `a + 8 * i` as in `ordinaryDomain` and gives the exact updated memory `m'`. -/
private theorem panMemStores_ordinary_props
    [DecidablePred ordinaryDomain]
    (a : BitVec 64) (ws : List (BitVec 64)) (hlen : ws.length ≤ 8)
    (m m' : BitVec 64 → HolWordLab 64)
    (h : panMemStoresHOL a (ws.map HolWordLab.word) ordinaryDomain m = some m') :
    (∀ i : Nat, i < ws.length → ordinaryDomain (a + BitVec.ofNat 64 (8 * i))) ∧
    (∀ (i : Nat) (hi : i < ws.length), m' (a + BitVec.ofNat 64 (8 * i)) = .word ws[i]) ∧
    (∀ x : BitVec 64, (∀ i : Nat, i < ws.length → x ≠ a + BitVec.ofNat 64 (8 * i)) → m' x = m x) := by
  induction ws generalizing a m with
  | nil =>
    simp only [List.map_nil, panMemStoresHOL, Option.some.injEq] at h; subst h
    exact ⟨fun _ hi => by simp at hi, fun _ hi => by simp at hi, fun _ _ => rfl⟩
  | cons w rest ih =>
    simp only [List.map_cons, panMemStoresHOL, panMemStoreHOL] at h
    split_ifs at h with hdom
    · obtain ⟨hdomR, hhitR, hothR⟩ := ih (a + panBytesInWord 64) (by simp at hlen; omega)
        (fun cur => if cur = a then .word w else m cur) h
      have hbiw : panBytesInWord 64 = BitVec.ofNat 64 8 := rfl
      have hstep : ∀ k : Nat, a + panBytesInWord 64 + BitVec.ofNat 64 (8 * k) =
          a + BitVec.ofNat 64 (8 * (k + 1)) := by
        intro k; rw [hbiw, BitVec.add_assoc, ← BitVec.ofNat_add]; congr 2; omega
      have hne0 : ∀ k : Nat, k < rest.length → a ≠ a + BitVec.ofNat 64 (8 * (k + 1)) := by
        intro k hk heq
        have h0 : (0 : BitVec 64) = BitVec.ofNat 64 (8 * (k + 1)) :=
          add_left_cancel ((BitVec.add_zero a).trans heq)
        have hnat := congrArg BitVec.toNat h0
        simp only [BitVec.toNat_ofNat, show (0 : BitVec 64).toNat = 0 from rfl] at hnat
        simp only [List.length_cons] at hlen
        rw [Nat.mod_eq_of_lt (by omega : 8 * (k + 1) < 2 ^ 64)] at hnat
        omega
      refine ⟨?_, ?_, ?_⟩
      · intro i hi
        cases i with
        | zero => simpa using hdom
        | succ k => rw [← hstep k]; exact hdomR k (by simp at hi; omega)
      · intro i hi
        cases i with
        | zero =>
          simp only [Nat.mul_zero, show BitVec.ofNat 64 0 = 0 from rfl, List.getElem_cons_zero]
          rw [show a + 0 = a by simp, hothR a (fun k hk => by rw [hstep]; exact hne0 k hk), if_pos rfl]
        | succ k =>
          rw [← hstep k]
          simpa using hhitR k (by simp at hi; omega)
      · intro x hx
        rw [hothR x (fun k hk => by rw [hstep]; exact hx (k + 1) (by simp; omega)),
          if_neg (by simpa using hx 0 (by simp))]

private theorem heapWordOffset_ok_le8 (i : Nat) (h : i ≤ 8) :
    asmAddrOffsetOkExact riscvConfig (BitVec.ofNat 64 (8 * i)) = true := by
  have h9 : i = 0 ∨ i = 1 ∨ i = 2 ∨ i = 3 ∨ i = 4 ∨ i = 5 ∨ i = 6 ∨ i = 7 ∨ i = 8 := by omega
  rcases h9 with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl <;> decide

theorem exec_stmt_store {σ : Type} (L : ProgLayout) (decls : List (DeclHOL 64)) (K : NatE)
    (hadm : (mkSubmission decls K).Admitted)
    (env : LocalEnv) (nextSlot fw aw curPc epiPc : Nat) (breakPc : Option Nat)
    (savedFp savedRa : BitVec 64)
    (panSt : PanSemStateFiniteExact 64 σ) (st : AsmState 64)
    [DecidablePred panSt.memaddrs]
    (addrExp valExp : ExpHOL 64) (addr : BitVec 64) (v : ValueHOL 64)
    (panMem' : BitVec 64 → HolWordLab 64)
    (hrel : StateRel L decls K env fw aw 0 panSt st)
    (hpc : st.pc = BitVec.ofNat 64 curPc)
    (hcode : CodeAt st.mem st.memDomain curPc (compileStmt L env nextSlot curPc epiPc breakPc (.store addrExp valExp)))
    (hrange : PcExecRange curPc (stmtBytes L env nextSlot (.store addrExp valExp)))
    (hwf : stmtWf L env nextSlot breakPc.isSome (.store addrExp valExp) = true)
    (hroomA : stackStart + 8 * (fw + expStackNeed env addrExp) ≤ (st.regs R_FP).toNat)
    (hroomV : stackStart + 8 * (fw + 1 + expStackNeed env valExp) ≤ (st.regs R_FP).toNat)
    (hevalA : panSt.evalHOLFinite addrExp = some (.val (.word addr)))
    (hevalV : panSt.evalHOLFinite valExp = some v)
    (hstores : panMemStoresHOL addr (flattenHOL v) panSt.memaddrs panSt.memory = some panMem')
    (hwsFp : wordStoredAt st.mem (st.regs R_FP) savedFp)
    (hwsRa : wordStoredAt st.mem (st.regs R_FP + 8) savedRa) :
    StmtPost L decls K env nextSlot fw aw curPc epiPc breakPc (.store addrExp valExp) savedFp savedRa
      panSt st (stmtStraightSteps L env nextSlot (.store addrExp valExp))
      none { panSt with memory := panMem' } := by
  simp only [stmtWf] at hwf
  cases hinfV : inferExpShape env valExp with
  | none => simp [hinfV] at hwf
  | some sh =>
    rw [hinfV] at hwf; dsimp only at hwf
    simp only [Bool.and_eq_true, decide_eq_true_eq] at hwf
    obtain ⟨⟨⟨hwfA, hwfV⟩, hflatSh⟩, hw8⟩ := hwf
    obtain ⟨shV, hinfV2, hshV, _⟩ := evalHOLFinite_shape hrel valExp hwfV v hevalV
    rw [hinfV] at hinfV2; simp only [Option.some.injEq] at hinfV2; subst hinfV2
    have hlenV : (flattenWords v).length = shapeWords sh := by
      rw [flattenWords_length_eq_shapeWords v (by rw [hshV]; exact hflatSh), hshV]
    have hflatEq : flattenHOL v = (flattenWords v).map HolWordLab.word :=
      flattenHOL_eq_map_flattenWords v (by rw [hshV]; exact hflatSh)
    rw [hflatEq] at hstores
    -- Convert `panMemStoresHOL` from `panSt.memaddrs` to `ordinaryDomain`
    have hstoresOrd : @panMemStoresHOL 64 _ addr ((flattenWords v).map HolWordLab.word)
        ordinaryDomain (fun a => Classical.propDecidable (ordinaryDomain a)) panSt.memory = some panMem' := by
      have hdomEq : panSt.memaddrs = ordinaryDomain := hrel.declsOk.2.1
      have hgen : ∀ (P : BitVec 64 → Prop) (hEq : panSt.memaddrs = P)
          (d1 : DecidablePred panSt.memaddrs) (d2 : DecidablePred P),
          @panMemStoresHOL 64 _ addr ((flattenWords v).map HolWordLab.word) panSt.memaddrs d1 panSt.memory =
          @panMemStoresHOL 64 _ addr ((flattenWords v).map HolWordLab.word) P d2 panSt.memory := by
        intro P hEq d1 d2; subst hEq; congr 1
      rw [← hgen ordinaryDomain hdomEq _ _]; exact hstores
    let _ : DecidablePred ordinaryDomain := fun a => Classical.propDecidable (ordinaryDomain a)
    obtain ⟨hdomW, hhitW, hothW⟩ := panMemStores_ordinary_props addr (flattenWords v) (by omega)
      panSt.memory panMem' hstoresOrd
    simp only [compileStmt, stmtBytes, stmtStraightSteps, hinfV] at hcode hrange ⊢
    have hfpB : stackStart + 8 * fw ≤ (st.regs R_FP).toNat ∧ (st.regs R_FP).toNat + 16 + 8 * aw ≤ ramEnd :=
      ⟨by have := hrel.fpBounds.1; omega, hrel.fpBounds.2⟩
    by_cases hfast : (isOneShape sh && canCompileWord env 0 (splitAddrImm addrExp).1 && canCompileWord env 1 valExp) = true
    · simp only [hfast, ↓reduceIte] at hcode hrange ⊢
      simp only [Bool.and_eq_true] at hfast
      have hsh1 : sh = .one := by cases hs : sh <;> simp [hs, isOneShape] at hfast; rfl
      have hcanB : canCompileWord env 0 (splitAddrImm addrExp).1 = true := hfast.1.2
      have hcanV : canCompileWord env 1 valExp = true := hfast.2
      have hsplit := eval_splitAddrImm L env panSt addrExp addr hwfA hevalA
      dsimp only at hsplit
      obtain ⟨bw, hevalB, haEq, hwfB, hoff12⟩ := hsplit
      set base := (splitAddrImm addrExp).1
      set off := (splitAddrImm addrExp).2
      have hbSt : instBytes (.inst (.mem .store (scratchReg 1) (.addr (scratchReg 0) off))) = 4 := by
        rw [instBytes_eq_four_mul]; rfl
      rw [hbSt] at hrange
      rw [codeAt_append, codeAt_append] at hcode; obtain ⟨⟨hcB, hcV⟩, hcSt⟩ := hcode
      rw [progBytesLen_append] at hcSt
      obtain ⟨bw', hfwb, st1, hrun1, hok1, hpc1, hmem1, hbw1, hregs1⟩ :=
        compileWord_correct L decls K hadm env fw aw 0 panSt st curPc 0 base (.val (.word bw))
          hrel hpc hcanB hwfB hevalB hcB (pcExecRange_sub hrange (Nat.le_refl _) (by omega))
      have hbwEq : bw' = bw := by simp [flattenWords] at hfwb; exact hfwb.symm
      rw [hbwEq] at hbw1
      have hrel1 : StateRel L decls K env fw aw 0 panSt st1 := stateRel_of_wordPost hrel hok1 hmem1 hregs1
      have hdom1 : st1.memDomain = st.memDomain := by rw [hok1.memDomain_eq, hrel.okBase.memDomain_eq]
      obtain ⟨wv, hfwv, st2, hrun2, hok2, hpc2, hmem2, hwv2, hregs2⟩ :=
        compileWord_correct L decls K hadm env fw aw 0 panSt st1 (curPc + progBytesLen (compileWord L env 0 base)) 1 valExp v
          hrel1 hpc1 hcanV hwfV hevalV (by rw [hmem1, hdom1]; exact hcV)
          (pcExecRange_sub hrange (by omega) (by omega))
      have hmem2' : st2.mem = st.mem := hmem2.trans hmem1
      have hdom2 : st2.memDomain = st.memDomain := by rw [hok2.memDomain_eq, hrel.okBase.memDomain_eq]
      have hbw2 : st2.regs (scratchReg 0) = bw := by
        rw [hregs2 (scratchReg 0) (Or.inl (by decide)), hbw1]
      have hfp2 : st2.regs R_FP = st.regs R_FP :=
        (hregs2 R_FP (Or.inr (by decide))).trans (hregs1 R_FP (Or.inr (by decide)))
      have hsp2 : st2.regs R_SP = st.regs R_SP :=
        (hregs2 R_SP (Or.inr (by decide))).trans (hregs1 R_SP (Or.inr (by decide)))
      have hbase2 : st2.regs R_BASE = BitVec.ofNat 64 sourceBase :=
        ((hregs2 R_BASE (Or.inr (by decide))).trans (hregs1 R_BASE (Or.inr (by decide)))).trans hrel.regBase
      have hgp2 : st2.regs R_GP = BitVec.ofNat 64 heapEnd :=
        ((hregs2 R_GP (Or.inr (by decide))).trans (hregs1 R_GP (Or.inr (by decide)))).trans hrel.regGp
      have hordA : ordinaryDomain addr := by simpa using hdomW 0 (by rw [hfwv]; simp)
      have hdomA := (ordinaryDomain_iff addr).mp hordA
      unfold inOrdinaryBytes at hdomA
      have hhe8 : heapEnd % 8 = 0 := by decide
      have haddr2 : st2.regs (scratchReg 0) + off = addr := by rw [hbw2, haEq]
      have hdomSt : ∀ b : Nat, b < 8 → st2.memDomain (st2.regs (scratchReg 0) + off + BitVec.ofNat 64 b) := by
        intro b hb; rw [hok2.memDomain_eq, haddr2]
        apply ordinaryByte_in_programDomain _ hadm
        unfold inOrdinaryBytes
        have hd := regions_disjoint
        rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
          Nat.mod_eq_of_lt (by simp only [heapStart] at hd; omega : addr.toNat + b < 2 ^ 64)]
        omega
      have hrunSt := exec_store64 decls K st2 panSt.ffi
        (curPc + progBytesLen (compileWord L env 0 base) + progBytesLen (compileWord L env 1 valExp))
        (scratchReg 1) (scratchReg 0) off hok2 (by simpa [Nat.add_assoc] using hpc2)
        (by rw [hmem2', hdom2]; simpa [Nat.add_assoc] using hcSt)
        (pcExecRange_sub hrange (by omega) (by omega))
        (by decide) (by decide) (isImm12_addrOk off hoff12) (by rw [haddr2]; exact hdomA.1) hdomSt
      let st3 := updPc (BitVec.ofNat 64 (curPc + progBytesLen (compileWord L env 0 base) + progBytesLen (compileWord L env 1 valExp) + 4))
        { st2 with mem := memWriteWord64 st.mem addr wv }
      have hrunSt' : AsmRun (mkSubmission decls K) st2 panSt.ffi 1 st3 panSt.ffi := by
        rw [hmem2', haddr2, hwv2] at hrunSt; exact hrunSt
      have haHi : addr.toNat + 8 < 2 ^ 64 := by have hd := regions_disjoint; simp only [heapStart] at hd; omega
      have hpresOutsideOrd : ∀ a : BitVec 64, (a.toNat < sourceBase ∨ heapEnd ≤ a.toNat) → st3.mem a = st.mem a := by
        intro a ha
        rcases ha with hlt | hge
        · exact memWriteWord64_preserves_lt (lo := sourceBase) (by omega) haHi hlt
        · exact memWriteWord64_preserves_ge (hi := heapEnd) (by omega) hge
      have hcode3 : ProgramCodeLoaded decls st3.mem st3.memDomain :=
        programCodeLoaded_preserved_by_ram_write hadm (by change ProgramCodeLoaded decls st.mem st2.memDomain; rw [hdom2]; exact hrel.codeLoaded)
          (fun a ha => hpresOutsideOrd a (Or.inl ha))
      have hord3 : OrdinaryMemRel panMem' st3.mem := by
        intro x hx
        by_cases hxa : x = addr
        · subst hxa
          have hh0 := hhitW 0 (by rw [hfwv]; simp)
          have hw0 : (flattenWords v)[0]'(by rw [hfwv]; simp) = wv := by simp [hfwv]
          rw [hw0] at hh0
          simp only [Nat.mul_zero, BitVec.add_zero] at hh0
          rw [hh0]; exact wordStoredAt_memWriteWord64 st.mem x wv
        · have hoth : panMem' x = panSt.memory x := by
            apply hothW x; intro i hi
            have : i = 0 := by rw [hfwv] at hi; simp at hi; omega
            subst this; simpa using hxa
          rw [hoth]; have h1 := hrel.ordMem x hx
          cases hm : panSt.memory x with
          | word wx =>
            rw [hm] at h1; apply wordStoredAt_congr h1; intro bx hbx
            apply memWriteWord64_other; intro ba hba heq
            have hxDom := (ordinaryDomain_iff x).mp hx; unfold inOrdinaryBytes at hxDom
            have hd := regions_disjoint; have hnat := congrArg BitVec.toNat heq
            rw [BitVec.toNat_add, BitVec.toNat_add, BitVec.toNat_ofNat, BitVec.toNat_ofNat,
              Nat.mod_eq_of_lt (by omega : bx < 2 ^ 64), Nat.mod_eq_of_lt (by omega : ba < 2 ^ 64),
              Nat.mod_eq_of_lt (by simp only [heapStart] at hd; omega : x.toNat + bx < 2 ^ 64),
              Nat.mod_eq_of_lt (by simp only [heapStart] at hd; omega : addr.toNat + ba < 2 ^ 64)] at hnat
            exact hxa (BitVec.eq_of_toNat_eq (by omega))
      have hglobs3 : GlobalsRel L panSt.globals st3.mem := by
        refine ⟨hrel.globs.1, hrel.globs.2.1, fun i gi hgetI => ?_⟩
        obtain ⟨wi, hwi, hwsi⟩ := hrel.globs.2.2 i gi hgetI
        refine ⟨wi, hwi, wordStoredAt_congr hwsi fun b hb => ?_⟩
        apply hpresOutsideOrd _ (Or.inr ?_)
        have hiLt : i < globalsWords := by have := (List.getElem?_eq_some_iff.mp hgetI).1; have := hrel.globs.1; omega
        have hlt : heapEnd + 8 * i + b < 2 ^ 64 := by
          simp only [heapEnd, stackStart, ramEnd, ramStart, ramSize, stackSize, globalsWords] at hiLt ⊢; omega
        rw [BitVec.toNat_add, BitVec.toNat_ofNat, BitVec.toNat_ofNat,
          Nat.mod_eq_of_lt (by omega : heapEnd + 8 * i < 2 ^ 64),
          Nat.mod_eq_of_lt (by omega : b < 2 ^ 64), Nat.mod_eq_of_lt hlt]; omega
      have hloc3 : LocalEnvRel env (st.regs R_FP) fw aw panSt.locals st3.mem := by
        refine ⟨hrel.locals.1, hrel.locals.2.1, fun y s hluY => ?_⟩
        obtain ⟨vy, hvy, hshvy, hwsy⟩ := hrel.locals.2.2 y s hluY
        have hsMem : s ∈ env := List.mem_of_find?_eq_some hluY
        have hlenVy : (flattenWords vy).length = shapeWords s.shape := by
          rw [flattenWords_length_eq_shapeWords vy (by rw [hshvy]; exact (hrel.locals.1 s hsMem).1), hshvy]
        refine ⟨vy, hvy, hshvy, wordsStoredDown_congr hwsy fun j hj b hb => ?_⟩
        rw [← fp_add_ofInt_sub]; apply hpresOutsideOrd _ (Or.inr ?_)
        have h1 := (slot_byte_bounds (i := j) (b := b) hfpB (hrel.locals.1 s hsMem) (by omega) hb).1
        rw [show s.fpOffset + (-8) * (j : Int) = s.fpOffset - 8 * (j : Int) by omega] at h1
        have hd := regions_disjoint; simp only [heapStart] at hd; omega
      have hwsFp3 : wordStoredAt st3.mem (st.regs R_FP) savedFp := by
        apply wordStoredAt_congr hwsFp; intro b hb; apply hpresOutsideOrd _ (Or.inr ?_)
        have hd := regions_disjoint
        rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
          Nat.mod_eq_of_lt (by simp only [ramEnd, ramStart, ramSize] at hfpB; omega : (st.regs R_FP).toNat + b < 2 ^ 64)]
        simp only [heapStart] at hd; omega
      have hwsRa3 : wordStoredAt st3.mem (st.regs R_FP + 8) savedRa := by
        apply wordStoredAt_congr hwsRa; intro b hb; apply hpresOutsideOrd _ (Or.inr ?_)
        have hd := regions_disjoint
        have hfp8 : (st.regs R_FP + 8).toNat = (st.regs R_FP).toNat + 8 := by
          rw [BitVec.toNat_add, show (8 : BitVec 64).toNat = 8 from rfl,
            Nat.mod_eq_of_lt (by simp only [ramEnd, ramStart, ramSize] at hfpB; omega)]
        rw [BitVec.toNat_add, hfp8, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
          Nat.mod_eq_of_lt (by simp only [ramEnd, ramStart, ramSize] at hfpB; omega : (st.regs R_FP).toNat + 8 + b < 2 ^ 64)]
        simp only [heapStart] at hd; omega
      have hcall3 : CallerStackPreserved (st.regs R_FP) aw st.mem st3.mem := by
        intro a ha; apply hpresOutsideOrd _ (Or.inr ?_); have hd := regions_disjoint; simp only [heapStart] at hd; omega
      have hshad3 : ShadowedMemPreserved env (st.regs R_FP) st.mem st3.mem := by
        intro s hs _ j hj b hb; apply hpresOutsideOrd _ (Or.inr ?_)
        have h1 := (slot_byte_bounds hfpB (hrel.locals.1 s hs) hj hb).1
        rw [show s.fpOffset + (-8) * (j : Int) = s.fpOffset - 8 * (j : Int) by omega] at h1
        have hd := regions_disjoint; simp only [heapStart] at hd; omega
      have hrel3 : StateRel L decls K env fw aw 0 { panSt with memory := panMem' } st3 :=
        ⟨⟨hok2.memDomain_eq, hok2.lr_eq, hok2.be_eq, hok2.align_eq, hok2.not_failed⟩,
          hcode3, hbase2, hgp2,
          by change (st2.regs R_FP).toNat % 8 = 0; rw [hfp2]; exact hrel.fpAligned,
          by simpa only [st3, updPc, hfp2] using hrel.fpBounds,
          by change st2.regs R_SP = st2.regs R_FP - _; rw [hsp2, hfp2]; exact hrel.spEq,
          hord3, hglobs3, by change LocalEnvRel _ (st2.regs R_FP) _ _ _ _; rw [hfp2]; exact hloc3, hrel.declsOk⟩
      exact ⟨st3, AsmRun.trans (AsmRun.trans hrun1 hrun2) hrunSt', hrel3,
        by simp [st3, updPc, stmtBytes, hinfV, hfast, hbSt, base, off, Nat.add_assoc], hfp2,
        hwsFp3, hwsRa3, hcall3, hshad3⟩
    simp only [hfast, Bool.false_eq_true, ↓reduceIte] at hcode hrange ⊢
    set w := shapeWords sh
    have hbLd : instBytes (.inst (.mem .load R_T0 (.addr R_SP (BitVec.ofNat 64 (8 * w))))) = 4 := by
      simp [instBytes, riscvEnc, riscvAst, riscvMemop, riscvEncode]
    have hbAdd8 : progBytesLen (emitAddSp 8) = 4 := by decide
    have hbPopW : progBytesLen (emitPopWordsTo R_T0 0 8 w) = 12 * w := emitPopWordsTo_bytes R_T0 0 8 w
    rw [codeAt_append, codeAt_append, codeAt_append, codeAt_append] at hcode
    obtain ⟨⟨⟨⟨hcA, hcV⟩, hcLd⟩, hcPop⟩, hcAdd8⟩ := hcode
    rw [progBytesLen_append] at hcLd
    rw [progBytesLen_append, progBytesLen_append, progBytesLen_cons, progBytesLen_nil, Nat.add_zero, hbLd] at hcPop
    rw [progBytesLen_append, progBytesLen_append, progBytesLen_append, progBytesLen_cons, progBytesLen_nil, Nat.add_zero, hbLd, hbPopW] at hcAdd8
    rw [hbLd, hbPopW, hbAdd8] at hrange
    -- Step 1: evaluate `addrExp`
    have hspOkA := stateRel_stackOk hrel (by simpa using hroomA)
    obtain ⟨st1, hrun1, hok1, hpc1, hsp1, hregs1, hws1, hframe1⟩ :=
      compileExp_correct L decls K hadm env fw aw 0 panSt st curPc addrExp (.val (.word addr)) hrel hpc hcA
        (pcExecRange_sub hrange (Nat.le_refl _) (by omega)) hwfA (by simpa using hroomA) hevalA
    have hfp1 : st1.regs R_FP = st.regs R_FP :=
      hregs1 R_FP (by decide) (by decide) (by decide) (by decide)
    have hsp1_eq : st1.regs R_SP = st.regs R_SP - 8 := by simpa [flattenWords] using hsp1
    have hrel1 : StateRel L decls K env fw aw 1 panSt st1 :=
      stateRel_of_stackMemFrame hadm hrel hok1 hregs1
        (by rw [hsp1_eq, hrel.spEq, BitVec.sub_sub, show (8 : BitVec 64) = BitVec.ofNat 64 8 from rfl, ← BitVec.ofNat_add]; congr 2)
        hspOkA (by have := expOutWords_le_stackNeed L env addrExp hwfA; obtain ⟨shA, hiA, hsA, _⟩ := evalHOLFinite_shape hrel addrExp hwfA _ hevalA; simp only [shapeOfHOLExact] at hsA; subst hsA; simp only [expOutWords, hiA, shapeWords] at this; omega) hframe1
    have hfpPres1 := frame_preserved_of_stackMemFrame hfpB hrel.locals.1
      (by simpa [hrel.spEq] using hframe1) hwsFp hwsRa
    have hcV1 : CodeAt st1.mem st1.memDomain (curPc + progBytesLen (compileExp L env addrExp)) (compileExp L env valExp) := by
      rw [hok1.memDomain_eq, ← hrel.okBase.memDomain_eq]
      exact codeAt_preserved_by_stackMemFrame (pcExecRange_sub hrange (by omega) (by omega)) hspOkA hframe1 hcV
    -- Step 2: evaluate `valExp`
    have hspOkV := stateRel_stackOk hrel1 (by rw [hfp1]; exact hroomV)
    obtain ⟨st2, hrun2, hok2, hpc2, hsp2, hregs2, hws2, hframe2⟩ :=
      compileExp_correct L decls K hadm env fw aw 1 panSt st1
        (curPc + progBytesLen (compileExp L env addrExp)) valExp v hrel1 hpc1 hcV1
        (pcExecRange_sub hrange (by omega) (by omega)) hwfV (by rw [hfp1]; exact hroomV) hevalV
    have hfp2 : st2.regs R_FP = st.regs R_FP :=
      (hregs2 R_FP (by decide) (by decide) (by decide) (by decide)).trans hfp1
    have hbase2 : st2.regs R_BASE = BitVec.ofNat 64 sourceBase :=
      ((expRegsPreserved_trans hregs1 hregs2) R_BASE (by decide) (by decide) (by decide) (by decide)).trans hrel.regBase
    have hgp2 : st2.regs R_GP = BitVec.ofNat 64 heapEnd :=
      ((expRegsPreserved_trans hregs1 hregs2) R_GP (by decide) (by decide) (by decide) (by decide)).trans hrel.regGp
    have hwLeExpV : w ≤ expStackNeed env valExp := by
      have := expOutWords_le_stackNeed L env valExp hwfV
      simpa only [expOutWords, hinfV] using this
    have hrel2 : StateRel L decls K env fw aw (1 + w) panSt st2 :=
      stateRel_of_stackMemFrame hadm hrel1 hok2 hregs2
        (by rw [hsp2, hlenV, hrel1.spEq, BitVec.sub_sub, ← BitVec.ofNat_add]; congr 2; omega)
        hspOkV (by rw [hfp1]; omega) hframe2
    -- Combine stack frames `st.mem -> st2.mem`
    have hsp_ge_comb : 8 * max (expStackNeed env addrExp) (1 + expStackNeed env valExp) ≤ (st.regs R_SP).toNat := by
      have h1 := hspOkA.2.1; have h2 := hspOkV.2.1
      rw [hsp1_eq] at h2
      have hsp8 : 8 ≤ (st.regs R_SP).toNat := by simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at h1; omega
      have hsub : (st.regs R_SP - 8).toNat = (st.regs R_SP).toNat - 8 := by
        rw [BitVec.toNat_sub_of_le (by simp [BitVec.le_def]; omega)]; simp
      rw [hsub] at h2
      simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at h1 h2; omega
    have hframe12 : StackMemFrame st.mem st2.mem (st.regs R_SP)
        (max (expStackNeed env addrExp) (1 + expStackNeed env valExp)) :=
      stackMemFrame_comp (k := 1) (N := max (expStackNeed env addrExp) (1 + expStackNeed env valExp))
        hsp_ge_comb hframe1 (by simpa only [Nat.mul_one, show BitVec.ofNat 64 8 = 8 from rfl, ← hsp1_eq] using hframe2)
        (by omega) (by omega)
    have hspOkComb : StackOk (st.regs R_SP) (max (expStackNeed env addrExp) (1 + expStackNeed env valExp)) := by
      refine ⟨hspOkA.1, ?_, hspOkA.2.2⟩
      have h1 := hspOkA.2.1; have h2 := hspOkV.2.1
      rw [hsp1_eq] at h2
      have hsp8 : 8 ≤ (st.regs R_SP).toNat := by simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at h1; omega
      have hsub : (st.regs R_SP - 8).toNat = (st.regs R_SP).toNat - 8 := by
        rw [BitVec.toNat_sub_of_le (by simp [BitVec.le_def]; omega)]; simp
      rw [hsub] at h2; omega
    have hfpPres12 := frame_preserved_of_stackMemFrame hfpB hrel.locals.1
      (by simpa [hrel.spEq] using hframe12) hwsFp hwsRa
    -- `addr` is still at `[st2.regs R_SP + 8 * w]` (`= st.regs R_SP - 8 = st1.regs R_SP`)!
    have haddrAt2 : wordStoredAt st2.mem (st2.regs R_SP + BitVec.ofNat 64 (8 * w)) addr := by
      have hsp2_add : st2.regs R_SP + BitVec.ofNat 64 (8 * w) = st1.regs R_SP := by
        rw [hsp2, hlenV]
        apply BitVec.eq_of_toNat_eq; simp
      rw [hsp2_add]
      have hwA1 : wordStoredAt st1.mem (st1.regs R_SP) addr := by
        have := hws1 0 (by simp [flattenWords]); simpa [flattenWords, hsp1_eq] using this
      apply wordStoredAt_congr hwA1
      intro b hb
      apply hframe2; right
      rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
        Nat.mod_eq_of_lt (by have := hspOkV.2.2; simp only [ramEnd, ramStart, ramSize] at this; omega : (st1.regs R_SP).toNat + b < 2 ^ 64)]
      omega
    -- Step 3: load `addr` into `R_T0` from `[R_SP + 8 * w]`
    let pcLd := curPc + progBytesLen (compileExp L env addrExp) + progBytesLen (compileExp L env valExp)
    have hcLd2 : CodeAt st2.mem st2.memDomain pcLd
        [.inst (.mem .load R_T0 (.addr R_SP (BitVec.ofNat 64 (8 * w))))] := by
      rw [hok2.memDomain_eq, ← hrel.okBase.memDomain_eq]
      exact codeAt_preserved_by_stackMemFrame
        (by rw [progBytesLen_cons, progBytesLen_nil, Nat.add_zero, hbLd]; exact pcExecRange_sub hrange (by omega) (by omega))
        hspOkComb hframe12 (by simpa only [pcLd, Nat.add_assoc] using hcLd)
    have hsp2_add : st2.regs R_SP + BitVec.ofNat 64 (8 * w) = st1.regs R_SP := by
      rw [hsp2, hlenV]
      apply BitVec.eq_of_toNat_eq; simp
    have hdomLd : ∀ b : Nat, b < 8 → st2.memDomain (st2.regs R_SP + BitVec.ofNat 64 (8 * w) + BitVec.ofNat 64 b) := by
      intro b hb
      rw [hok2.memDomain_eq, hsp2_add]
      have hsp1_hi : (st1.regs R_SP).toNat + 8 ≤ ramEnd := by
        rw [hsp1_eq]
        have hsp8 : 8 ≤ (st.regs R_SP).toNat := by have := hspOkA.2.1; simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at this; omega
        rw [BitVec.toNat_sub_of_le (by simp [BitVec.le_def]; omega)]; have := hspOkA.2.2; simp; omega
      exact stackOk_top_domain hadm hspOkV hsp1_hi b hb
    have hrunLd := exec_load64 decls K st2 panSt.ffi pcLd R_T0 R_SP (BitVec.ofNat 64 (8 * w)) addr
      hok2 (by simpa only [pcLd, Nat.add_assoc] using hpc2) hcLd2
      (pcExecRange_sub hrange (by omega) (by omega)) (by decide) (by decide)
      (heapWordOffset_ok_le8 w hw8)
      (by rw [hsp2_add]; exact hspOkV.1) hdomLd haddrAt2
    let st3 := updPc (BitVec.ofNat 64 (pcLd + 4)) (updReg R_T0 addr st2)
    have hok3 : AsmOkBase (mkSubmission decls K) st3 :=
      ⟨hok2.memDomain_eq, hok2.lr_eq, hok2.be_eq, hok2.align_eq, hok2.not_failed⟩
    -- Step 4: `emitPopWordsTo R_T0 0 8 w`
    have hcPop3 : CodeAt st3.mem st3.memDomain (pcLd + 4) (emitPopWordsTo R_T0 0 8 (flattenWords v).length) := by
      rw [hlenV, hok3.memDomain_eq, ← hrel.okBase.memDomain_eq]
      exact codeAt_preserved_by_stackMemFrame (by rw [hbPopW]; exact pcExecRange_sub hrange (by omega) (by omega))
        hspOkComb hframe12 (by simpa only [pcLd, Nat.add_assoc] using hcPop)
    have hsp3Ok : StackOk (st3.regs R_SP) 0 := by
      have h1 := stateRel_stackOk (room := 0) hrel2 (by rw [hfp2]; omega)
      simpa [st3, updPc, updReg, show R_SP ≠ R_T0 by decide] using h1
    have hsp3_toNat : (st3.regs R_SP).toNat = (st.regs R_FP).toNat - 8 * (fw + (1 + w)) := by
      have : st3.regs R_SP = st2.regs R_SP := by simp [st3, updPc, updReg, show R_SP ≠ R_T0 by decide]
      rw [this, hrel2.spEq, hfp2]
      have hle : 8 * (fw + (1 + w)) ≤ (st.regs R_FP).toNat := by
        simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hroomV; omega
      rw [BitVec.toNat_sub_of_le (by simp [BitVec.le_def, BitVec.toNat_ofNat]; omega),
        BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by have := (st.regs R_FP).isLt; omega)]
    have hwords3 : wordsStoredDown st3.mem
        (st3.regs R_SP + BitVec.ofNat 64 (8 * (flattenWords v).length) - 8) (flattenWords v) := by
      have hsp3_eq : st3.regs R_SP + BitVec.ofNat 64 (8 * (flattenWords v).length) - 8 = st1.regs R_SP - 8 := by
        simp only [st3, updPc, updReg, show R_SP ≠ R_T0 by decide, ↓reduceIte, hsp2]
        have hcan : st1.regs R_SP - BitVec.ofNat 64 (8 * (flattenWords v).length) +
            BitVec.ofNat 64 (8 * (flattenWords v).length) = st1.regs R_SP := by
          apply BitVec.eq_of_toNat_eq; simp
        rw [hcan]
      rw [hsp3_eq]; exact hws2
    have ht0_3 : st3.regs R_T0 = addr := by simp [st3, updPc, updReg]
    have hordAddr : ∀ i < (flattenWords v).length,
        let a := addr + BitVec.ofInt 64 (0 + 8 * (i : Int))
        a = addr + BitVec.ofNat 64 (8 * i) ∧
        a.toNat % 8 = 0 ∧ sourceBase ≤ a.toNat ∧ a.toNat + 8 ≤ heapEnd := by
      intro i hi
      have hbv : BitVec.ofInt 64 (0 + 8 * (i : Int)) = BitVec.ofNat 64 (8 * i) := by
        rw [Int.zero_add, show 8 * (i : Int) = ((8 * i : Nat) : Int) by push_cast; rfl, BitVec.ofInt_natCast]
      have hdomI := (ordinaryDomain_iff (addr + BitVec.ofNat 64 (8 * i))).mp (hdomW i hi)
      unfold inOrdinaryBytes at hdomI
      have hhe8 : heapEnd % 8 = 0 := by decide
      exact ⟨by rw [hbv], by rw [hbv]; exact hdomI.1, by rw [hbv]; exact hdomI.2.1, by rw [hbv]; omega⟩
    obtain ⟨mem4, t1', hrunPop, hwritten, hother⟩ :=
      exec_popWordsTo decls K hadm st3 panSt.ffi (pcLd + 4) R_T0 0 8 (flattenWords v) 0 hok3 rfl hcPop3
        (by rw [hlenV]; exact pcExecRange_sub hrange (by omega) (by omega))
        (by decide) (by decide) (by decide) hsp3Ok (by rw [hsp3_toNat, hlenV]; omega) hwords3
        (by
          intro i hi
          rw [ht0_3]
          obtain ⟨hEq, hAl, hLo, hHi⟩ := hordAddr i hi
          have hd := regions_disjoint
          refine ⟨heapWordOffset_ok i (by omega), hAl, hLo, by simp only [heapStart] at hd; omega, ?_, Or.inl ?_⟩
          · intro b hb
            rw [hok3.memDomain_eq]
            apply ordinaryByte_in_programDomain _ hadm
            unfold inOrdinaryBytes
            rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
              Nat.mod_eq_of_lt (by simp only [heapStart] at hd; omega : (addr + BitVec.ofInt 64 (0 + 8 * (i : Int))).toNat + b < 2 ^ 64)]
            omega
          · have := hsp3Ok.2.1; simp only [heapStart] at hd; omega)
        (by
          intro i j hi hj hij bi bj hbi hbj
          rw [ht0_3]
          obtain ⟨hEqI, hAlI, hLoI, hHiI⟩ := hordAddr i hi
          obtain ⟨hEqJ, hAlJ, hLoJ, hHiJ⟩ := hordAddr j hj
          intro heq
          have hd := regions_disjoint
          have hnat := congrArg BitVec.toNat heq
          set ai := addr + BitVec.ofInt 64 (0 + 8 * (i : Int))
          set aj := addr + BitVec.ofInt 64 (0 + 8 * (j : Int))
          have hai : (ai + BitVec.ofNat 64 bi).toNat = ai.toNat + bi := by
            rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : bi < 2 ^ 64),
              Nat.mod_eq_of_lt (by simp only [heapStart] at hd; omega)]
          have haj : (aj + BitVec.ofNat 64 bj).toNat = aj.toNat + bj := by
            rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : bj < 2 ^ 64),
              Nat.mod_eq_of_lt (by simp only [heapStart] at hd; omega)]
          rw [hai, haj] at hnat
          have hEqA : ai = aj := by apply BitVec.eq_of_toNat_eq; omega
          have hEqA' : addr + BitVec.ofNat 64 (8 * i) = addr + BitVec.ofNat 64 (8 * j) :=
            hEqI.symm.trans (hEqA.trans hEqJ)
          have hsub := add_left_cancel hEqA'
          have hnat2 := congrArg BitVec.toNat hsub
          simp only [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : 8 * i < 2 ^ 64),
            Nat.mod_eq_of_lt (by omega : 8 * j < 2 ^ 64)] at hnat2
          omega)
    rw [ht0_3] at hwritten hother
    -- Step 5: `emitAddSp 8` (`sp := sp + 8`)
    let st4 := updPc (BitVec.ofNat 64 (pcLd + 4 + 12 * (flattenWords v).length))
      { updReg R_SP (st3.regs R_SP + BitVec.ofNat 64 (8 * (flattenWords v).length))
        (updReg R_T1 t1' st3) with mem := mem4 }
    have hok4 : AsmOkBase (mkSubmission decls K) st4 :=
      ⟨hok3.memDomain_eq, hok3.lr_eq, hok3.be_eq, hok3.align_eq, hok3.not_failed⟩
    have hpresOutsideOrd : ∀ a : BitVec 64, (a.toNat < sourceBase ∨ heapEnd ≤ a.toNat) → mem4 a = st2.mem a := by
      intro a ha
      apply hother a
      intro i hi b hb heq
      obtain ⟨_, _, hLo, hHi⟩ := hordAddr i hi
      have hd := regions_disjoint
      have hnat := congrArg BitVec.toNat heq
      rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
        Nat.mod_eq_of_lt (by simp only [heapStart] at hd; omega : (addr + BitVec.ofInt 64 (0 + 8 * (i : Int))).toNat + b < 2 ^ 64)] at hnat
      omega
    have hcAdd8_4 : CodeAt st4.mem st4.memDomain (pcLd + 4 + 12 * (flattenWords v).length)
        [.inst (.arith (.binop .add R_SP R_SP (.imm (BitVec.ofInt 64 8))))] := by
      rw [hlenV, hok4.memDomain_eq, ← hrel.okBase.memDomain_eq]
      have hr : PcExecRange (pcLd + 4 + 12 * w) 4 := pcExecRange_sub hrange (by omega) (by omega)
      have hlo_c : initialPc ≤ pcLd + 4 + 12 * w := by
        rcases hr with ⟨x, _⟩ | ⟨x, _⟩; exact x; simp only [bootstrapAnchorPc, initialPc] at x ⊢; omega
      have hhi_c : pcLd + 4 + 12 * w + 4 ≤ initialPc + codeSizeLimit := by
        rcases hr with ⟨_, b⟩ | ⟨_, b⟩; simp only [bootstrapAnchorPc, initialPc, codeSizeLimit, ffiOffset] at b ⊢; omega; exact b
      have hcAdd8_emit : CodeAt st.mem st.memDomain (pcLd + 4 + 12 * w)
          [.inst (.arith (.binop .add R_SP R_SP (.imm (BitVec.ofInt 64 8))))] := by
        simpa only [emitAddSp, show ((8 : Int) == 0) = false by decide, Bool.false_eq_true, ↓reduceIte,
          pcLd, Nat.add_assoc] using hcAdd8
      apply codeAt_preserved_by_ram_write hlo_c
        (by change _ + progBytesLen (emitAddSp 8) ≤ _; rw [hbAdd8]; exact hhi_c)
        (codeAt_preserved_by_stackMemFrame (by change PcExecRange _ (progBytesLen (emitAddSp 8)); rw [hbAdd8]; exact hr)
          hspOkComb hframe12 hcAdd8_emit)
      intro a ha; exact hpresOutsideOrd a (Or.inl ha)
    have hrunAdd8 := exec_addi decls K st4 panSt.ffi (pcLd + 4 + 12 * (flattenWords v).length)
      R_SP R_SP (BitVec.ofInt 64 8) hok4 rfl hcAdd8_4
      (by rw [hlenV]; exact pcExecRange_sub hrange (by omega) (by omega))
      (by decide) (by decide) (by decide)
    let st5 := updPc (BitVec.ofNat 64 (pcLd + 4 + 12 * (flattenWords v).length + 4))
      (updReg R_SP (st4.regs R_SP + BitVec.ofInt 64 8) st4)
    have hsp5 : st5.regs R_SP = st.regs R_FP - BitVec.ofNat 64 (8 * (fw + 0)) := by
      have h4 : st4.regs R_SP = st1.regs R_SP := by
        simp only [st4, updPc, updReg, ↓reduceIte, st3, show R_SP ≠ R_T0 by decide, hlenV]
        exact hsp2_add
      simp only [st5, updPc, updReg, ↓reduceIte, h4, hsp1_eq, show BitVec.ofInt 64 8 = (8 : BitVec 64) by decide]
      have : st.regs R_SP - 8 + 8 = st.regs R_SP := by
        apply BitVec.eq_of_toNat_eq; simp
      rw [this, hrel.spEq]
    have hfp5 : st5.regs R_FP = st.regs R_FP := by
      simp [st5, st4, st3, updPc, updReg, show R_FP ≠ R_SP by decide,
        show R_FP ≠ R_T1 by decide, show R_FP ≠ R_T0 by decide, hfp2]
    have hcode5 : ProgramCodeLoaded decls st5.mem st5.memDomain :=
      programCodeLoaded_preserved_by_ram_write hadm hrel2.codeLoaded (fun a ha => hpresOutsideOrd a (Or.inl ha))
    have hord5 : OrdinaryMemRel panMem' st5.mem := by
      intro x hx
      by_cases hex : ∃ i : Nat, i < (flattenWords v).length ∧ x = addr + BitVec.ofNat 64 (8 * i)
      · obtain ⟨i, hi, rfl⟩ := hex
        rw [hhitW i hi]
        have hwI := hwritten i hi
        have hEqI := (hordAddr i hi).1
        rwa [hEqI] at hwI
      · push Not at hex
        rw [hothW x hex]
        have h1 := hrel2.ordMem x hx
        cases hm : panSt.memory x with
        | word wx =>
          rw [hm] at h1
          apply wordStoredAt_congr h1
          intro bx hbx
          apply hother
          intro i hi bi hbi heq
          obtain ⟨hEqI, hAlI, hLoI, hHiI⟩ := hordAddr i hi
          have hxDom := (ordinaryDomain_iff x).mp hx; unfold inOrdinaryBytes at hxDom
          have hhe8 : heapEnd % 8 = 0 := by decide
          have hd := regions_disjoint
          have hnat := congrArg BitVec.toNat heq
          set ai := addr + BitVec.ofInt 64 (0 + 8 * (i : Int))
          rw [BitVec.toNat_add, BitVec.toNat_add, BitVec.toNat_ofNat, BitVec.toNat_ofNat,
            Nat.mod_eq_of_lt (by omega : bx < 2 ^ 64), Nat.mod_eq_of_lt (by omega : bi < 2 ^ 64),
            Nat.mod_eq_of_lt (by simp only [heapStart] at hd; omega : x.toNat + bx < 2 ^ 64),
            Nat.mod_eq_of_lt (by simp only [heapStart] at hd; omega : ai.toNat + bi < 2 ^ 64)] at hnat
          have hxEq : x = ai := by apply BitVec.eq_of_toNat_eq; omega
          exact hex i hi (hxEq.trans hEqI)
    have hglobs5 : GlobalsRel L panSt.globals st5.mem := by
      refine ⟨hrel2.globs.1, hrel2.globs.2.1, fun i gi hgetI => ?_⟩
      obtain ⟨wi, hwi, hwsi⟩ := hrel2.globs.2.2 i gi hgetI
      refine ⟨wi, hwi, wordStoredAt_congr hwsi fun b hb => ?_⟩
      apply hpresOutsideOrd _ (Or.inr ?_)
      have hiLt : i < globalsWords := by have := (List.getElem?_eq_some_iff.mp hgetI).1; have := hrel2.globs.1; omega
      have hlt : heapEnd + 8 * i + b < 2 ^ 64 := by
        simp only [heapEnd, stackStart, ramEnd, ramStart, ramSize, stackSize, globalsWords] at hiLt ⊢; omega
      rw [BitVec.toNat_add, BitVec.toNat_ofNat, BitVec.toNat_ofNat,
        Nat.mod_eq_of_lt (by omega : heapEnd + 8 * i < 2 ^ 64),
        Nat.mod_eq_of_lt (by omega : b < 2 ^ 64), Nat.mod_eq_of_lt hlt]
      omega
    have hloc5 : LocalEnvRel env (st.regs R_FP) fw aw panSt.locals st5.mem := by
      have hl2 := hrel2.locals; rw [hfp2] at hl2
      refine ⟨hl2.1, hl2.2.1, fun y s hluY => ?_⟩
      obtain ⟨vy, hvy, hshvy, hwsy⟩ := hl2.2.2 y s hluY
      have hsMem : s ∈ env := List.mem_of_find?_eq_some hluY
      have hlenVy : (flattenWords vy).length = shapeWords s.shape := by
        rw [flattenWords_length_eq_shapeWords vy (by rw [hshvy]; exact (hl2.1 s hsMem).1), hshvy]
      refine ⟨vy, hvy, hshvy, wordsStoredDown_congr hwsy fun j hj b hb => ?_⟩
      rw [← fp_add_ofInt_sub]
      apply hpresOutsideOrd _ (Or.inr ?_)
      have h1 := (slot_byte_bounds (i := j) (b := b) hfpB (hl2.1 s hsMem) (by omega) hb).1
      rw [show s.fpOffset + (-8) * (j : Int) = s.fpOffset - 8 * (j : Int) by omega] at h1
      have hd := regions_disjoint; simp only [heapStart] at hd; omega
    have hwsFp5 : wordStoredAt st5.mem (st.regs R_FP) savedFp := by
      apply wordStoredAt_congr hfpPres12.1
      intro b hb; apply hpresOutsideOrd _ (Or.inr ?_)
      have hd := regions_disjoint
      rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
        Nat.mod_eq_of_lt (by simp only [ramEnd, ramStart, ramSize] at hfpB; omega : (st.regs R_FP).toNat + b < 2 ^ 64)]
      simp only [heapStart] at hd; omega
    have hwsRa5 : wordStoredAt st5.mem (st.regs R_FP + 8) savedRa := by
      apply wordStoredAt_congr hfpPres12.2.1
      intro b hb; apply hpresOutsideOrd _ (Or.inr ?_)
      have hd := regions_disjoint
      have hfp8 : (st.regs R_FP + 8).toNat = (st.regs R_FP).toNat + 8 := by
        rw [BitVec.toNat_add, show (8 : BitVec 64).toNat = 8 from rfl,
          Nat.mod_eq_of_lt (by simp only [ramEnd, ramStart, ramSize] at hfpB; omega)]
      rw [BitVec.toNat_add, hfp8, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
        Nat.mod_eq_of_lt (by simp only [ramEnd, ramStart, ramSize] at hfpB; omega : (st.regs R_FP).toNat + 8 + b < 2 ^ 64)]
      simp only [heapStart] at hd; omega
    have hcall5 : CallerStackPreserved (st.regs R_FP) aw st2.mem st5.mem := by
      intro a ha; apply hpresOutsideOrd _ (Or.inr ?_)
      have hd := regions_disjoint; simp only [heapStart] at hd; omega
    have hshad5 : ShadowedMemPreserved env (st.regs R_FP) st2.mem st5.mem := by
      intro s hs _ j hj b hb; apply hpresOutsideOrd _ (Or.inr ?_)
      have h1 := (slot_byte_bounds hfpB (hrel.locals.1 s hs) hj hb).1
      rw [show s.fpOffset + (-8) * (j : Int) = s.fpOffset - 8 * (j : Int) by omega] at h1
      have hd := regions_disjoint; simp only [heapStart] at hd; omega
    have hrel5 : StateRel L decls K env fw aw 0 { panSt with memory := panMem' } st5 :=
      ⟨⟨hok4.memDomain_eq, hok4.lr_eq, hok4.be_eq, hok4.align_eq, hok4.not_failed⟩,
        hcode5,
        by simp [st5, st4, st3, updPc, updReg, show R_BASE ≠ R_SP by decide,
          show R_BASE ≠ R_T1 by decide, show R_BASE ≠ R_T0 by decide, hbase2],
        by simp [st5, st4, st3, updPc, updReg, show R_GP ≠ R_SP by decide,
          show R_GP ≠ R_T1 by decide, show R_GP ≠ R_T0 by decide, hgp2],
        by rw [hfp5]; exact hrel.fpAligned, by rw [hfp5]; exact hrel.fpBounds,
        by rw [hfp5]; exact hsp5, hord5, hglobs5, by rw [hfp5]; exact hloc5, hrel.declsOk⟩
    refine ⟨st5, ?_, hrel5, ?_, hfp5, hwsFp5, hwsRa5,
      callerStackPreserved_trans hfpPres12.2.2.1 hcall5,
      shadowedMemPreserved_trans hfpPres12.2.2.2 hshad5⟩
    · have hcomb := AsmRun.trans (AsmRun.trans (AsmRun.trans (AsmRun.trans hrun1 hrun2) hrunLd) hrunPop) hrunAdd8
      have hstEq : updPc (BitVec.ofNat 64 (pcLd + 4 + 12 * (flattenWords v).length + 4))
          (updReg R_SP (st4.regs R_SP + BitVec.ofInt 64 8) st4) = st5 := rfl
      rw [hstEq] at hcomb
      have hstepEq : progStepsLen (compileExp L env addrExp) + progStepsLen (compileExp L env valExp) + 1 +
          3 * (flattenWords v).length + 1 =
          progStepsLen (compileExp L env addrExp) + progStepsLen (compileExp L env valExp) + 1 + 3 * w + 1 := by
        rw [hlenV]
      rw [← hstepEq]; exact hcomb
    · simp only [st5, updPc, pcLd, stmtBytes, hinfV, hfast, Bool.false_eq_true, ↓reduceIte, hlenV]
      rw [hbLd, hbPopW, hbAdd8]
      congr 1; omega

/-! ## 6. `.storeByte addr e` -/

theorem exec_stmt_storeByte {σ : Type} (L : ProgLayout) (decls : List (DeclHOL 64)) (K : NatE)
    (hadm : (mkSubmission decls K).Admitted)
    (env : LocalEnv) (nextSlot fw aw curPc epiPc : Nat) (breakPc : Option Nat)
    (savedFp savedRa : BitVec 64)
    (panSt : PanSemStateFiniteExact 64 σ) (st : AsmState 64)
    [DecidablePred panSt.memaddrs]
    (addrExp valExp : ExpHOL 64) (addr valW : BitVec 64)
    (panMem' : BitVec 64 → HolWordLab 64)
    (hrel : StateRel L decls K env fw aw 0 panSt st)
    (hpc : st.pc = BitVec.ofNat 64 curPc)
    (hcode : CodeAt st.mem st.memDomain curPc (compileStmt L env nextSlot curPc epiPc breakPc (.storeByte addrExp valExp)))
    (hrange : PcExecRange curPc (stmtBytes L env nextSlot (.storeByte addrExp valExp)))
    (hwf : stmtWf L env nextSlot breakPc.isSome (.storeByte addrExp valExp) = true)
    (hroomA : stackStart + 8 * (fw + expStackNeed env addrExp) ≤ (st.regs R_FP).toNat)
    (hroomV : stackStart + 8 * (fw + 1 + expStackNeed env valExp) ≤ (st.regs R_FP).toNat)
    (hevalA : panSt.evalHOLFinite addrExp = some (.val (.word addr)))
    (hevalV : panSt.evalHOLFinite valExp = some (.val (.word valW)))
    (hstoreB : panMemStoreByteWord8HOL panSt.memory panSt.memaddrs panSt.be addr
        (BitVec.ofNat 8 valW.toNat) = some panMem')
    (hwsFp : wordStoredAt st.mem (st.regs R_FP) savedFp)
    (hwsRa : wordStoredAt st.mem (st.regs R_FP + 8) savedRa) :
    StmtPost L decls K env nextSlot fw aw curPc epiPc breakPc (.storeByte addrExp valExp) savedFp savedRa
      panSt st (stmtStraightSteps L env nextSlot (.storeByte addrExp valExp))
      none { panSt with memory := panMem' } := by
  simp only [stmtWf, Bool.and_eq_true] at hwf
  obtain ⟨hwfA, hwfV⟩ := hwf
  -- Extract aligned address domain & exact `panMem'` from `hstoreB`
  cases hcell : panSt.memory (panByteAlignHOL addr) with
  | word cell =>
    unfold panMemStoreByteWord8HOL at hstoreB
    simp only [hcell, hrel.declsOk.2.2.2.1] at hstoreB
    split_ifs at hstoreB with hdomAlign
    simp only [Option.some.injEq] at hstoreB
    subst hstoreB
    have hdomOrd : ordinaryDomain (panByteAlignHOL addr) := by rwa [hrel.declsOk.2.1] at hdomAlign
    have hinOrd : inOrdinaryBytes addr := (ordinaryDomain_byteAlign_iff addr).mp hdomOrd
    simp only [compileStmt, stmtBytes, stmtStraightSteps] at hcode hrange ⊢
    have hfpB : stackStart + 8 * fw ≤ (st.regs R_FP).toNat ∧ (st.regs R_FP).toNat + 16 + 8 * aw ≤ ramEnd :=
      ⟨by have := hrel.fpBounds.1; omega, hrel.fpBounds.2⟩
    by_cases hfast : (canCompileWord env 0 (splitAddrImm addrExp).1 && canCompileWord env 1 valExp) = true
    · simp only [hfast, ↓reduceIte] at hcode hrange ⊢
      simp only [Bool.and_eq_true] at hfast
      have hcanB : canCompileWord env 0 (splitAddrImm addrExp).1 = true := hfast.1
      have hcanV : canCompileWord env 1 valExp = true := hfast.2
      have hsplit := eval_splitAddrImm L env panSt addrExp addr hwfA hevalA
      dsimp only at hsplit
      obtain ⟨bw, hevalB, haEq, hwfB, hoff12⟩ := hsplit
      set base := (splitAddrImm addrExp).1
      set off := (splitAddrImm addrExp).2
      have hbSt8 : instBytes (.inst (.mem .store8 (scratchReg 1) (.addr (scratchReg 0) off))) = 4 := by
        rw [instBytes_eq_four_mul]; rfl
      rw [hbSt8] at hrange
      rw [codeAt_append, codeAt_append] at hcode; obtain ⟨⟨hcB, hcV⟩, hcSt8⟩ := hcode
      rw [progBytesLen_append] at hcSt8
      obtain ⟨bw', hfwb, st1, hrun1, hok1, hpc1, hmem1, hbw1, hregs1⟩ :=
        compileWord_correct L decls K hadm env fw aw 0 panSt st curPc 0 base (.val (.word bw))
          hrel hpc hcanB hwfB hevalB hcB (pcExecRange_sub hrange (Nat.le_refl _) (by omega))
      have hbwEq : bw' = bw := by simp [flattenWords] at hfwb; exact hfwb.symm
      rw [hbwEq] at hbw1
      have hrel1 : StateRel L decls K env fw aw 0 panSt st1 := stateRel_of_wordPost hrel hok1 hmem1 hregs1
      have hdom1 : st1.memDomain = st.memDomain := by rw [hok1.memDomain_eq, hrel.okBase.memDomain_eq]
      obtain ⟨wv, hfwv, st2, hrun2, hok2, hpc2, hmem2, hwv2, hregs2⟩ :=
        compileWord_correct L decls K hadm env fw aw 0 panSt st1 (curPc + progBytesLen (compileWord L env 0 base)) 1 valExp (.val (.word valW))
          hrel1 hpc1 hcanV hwfV hevalV (by rw [hmem1, hdom1]; exact hcV)
          (pcExecRange_sub hrange (by omega) (by omega))
      have hwvEq : wv = valW := by simp [flattenWords] at hfwv; exact hfwv.symm
      rw [hwvEq] at hwv2
      have hmem2' : st2.mem = st.mem := hmem2.trans hmem1
      have hdom2 : st2.memDomain = st.memDomain := by rw [hok2.memDomain_eq, hrel.okBase.memDomain_eq]
      have hbw2 : st2.regs (scratchReg 0) = bw := by
        rw [hregs2 (scratchReg 0) (Or.inl (by decide)), hbw1]
      have hfp2 : st2.regs R_FP = st.regs R_FP :=
        (hregs2 R_FP (Or.inr (by decide))).trans (hregs1 R_FP (Or.inr (by decide)))
      have hsp2 : st2.regs R_SP = st.regs R_SP :=
        (hregs2 R_SP (Or.inr (by decide))).trans (hregs1 R_SP (Or.inr (by decide)))
      have hbase2 : st2.regs R_BASE = BitVec.ofNat 64 sourceBase :=
        ((hregs2 R_BASE (Or.inr (by decide))).trans (hregs1 R_BASE (Or.inr (by decide)))).trans hrel.regBase
      have hgp2 : st2.regs R_GP = BitVec.ofNat 64 heapEnd :=
        ((hregs2 R_GP (Or.inr (by decide))).trans (hregs1 R_GP (Or.inr (by decide)))).trans hrel.regGp
      have haddr2 : st2.regs (scratchReg 0) + off = addr := by rw [hbw2, haEq]
      have hdomB : st2.memDomain (st2.regs (scratchReg 0) + off) := by
        rw [hok2.memDomain_eq, haddr2]; exact ordinaryByte_in_programDomain _ hadm addr hinOrd
      have hrunSt8 := exec_store8 decls K st2 panSt.ffi
        (curPc + progBytesLen (compileWord L env 0 base) + progBytesLen (compileWord L env 1 valExp))
        (scratchReg 1) (scratchReg 0) off hok2 (by simpa [Nat.add_assoc] using hpc2)
        (by rw [hmem2', hdom2]; simpa [Nat.add_assoc] using hcSt8)
        (pcExecRange_sub hrange (by omega) (by omega))
        (by decide) (by decide) (isImm12_byteOk off hoff12) hdomB
      let mem3 := fun x => if x = addr then BitVec.setWidth 8 valW else st.mem x
      let st3 := updPc (BitVec.ofNat 64 (curPc + progBytesLen (compileWord L env 0 base) + progBytesLen (compileWord L env 1 valExp) + 4))
        { st2 with mem := mem3 }
      have hrunSt8' : AsmRun (mkSubmission decls K) st2 panSt.ffi 1 st3 panSt.ffi := by
        simp only [updMem, hmem2', haddr2, hwv2] at hrunSt8; exact hrunSt8
      have hpresNe : ∀ x : BitVec 64, x ≠ addr → st3.mem x = st.mem x := fun x hx => by simp [st3, mem3, updPc, hx]
      have hcode3 : ProgramCodeLoaded decls st3.mem st3.memDomain := by
        apply programCodeLoaded_preserved_by_ram_write hadm (by change ProgramCodeLoaded decls st.mem st2.memDomain; rw [hdom2]; exact hrel.codeLoaded)
        intro x hx; apply hpresNe; intro heq; subst heq; unfold inOrdinaryBytes at hinOrd; omega
      have hord3 : OrdinaryMemRel
          (fun current => if current = panByteAlignHOL addr then
            .word (panSetByteHOL addr (BitVec.ofNat 64 (BitVec.ofNat 8 valW.toNat).toNat) cell false)
          else panSt.memory current) st3.mem := by
        intro x hx
        by_cases hxA : x = panByteAlignHOL addr
        · subst hxA; dsimp only; rw [if_pos rfl]
          have hwsCell : wordStoredAt st.mem (panByteAlignHOL addr) cell := by
            have := hrel.ordMem (panByteAlignHOL addr) hdomOrd; rwa [hcell] at this
          have hbEq : (BitVec.ofNat 8 valW.toNat).toNat = (UInt8.ofNat valW.toNat).toNat := by simp
          rw [hbEq]; exact wordStoredAt_updMem_byte st.mem addr cell valW hwsCell
        · dsimp only; rw [if_neg hxA]
          have h1 := hrel.ordMem x hx
          cases hm : panSt.memory x with
          | word wx =>
            rw [hm] at h1; apply wordStoredAt_congr h1; intro b hb
            apply hpresNe; intro heq
            have hxDom := (ordinaryDomain_iff x).mp hx; unfold inOrdinaryBytes at hxDom
            have hd := regions_disjoint
            have hba : panByteAlignHOL addr = x := by
              rw [← heq]; apply BitVec.eq_of_toNat_eq
              rw [panByteAlignHOL_64_toNat, BitVec.toNat_add, BitVec.toNat_ofNat,
                Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
                Nat.mod_eq_of_lt (by simp only [heapStart] at hd; omega : x.toNat + b < 2 ^ 64)]; omega
            exact hxA hba.symm
      have hglobs3 : GlobalsRel L panSt.globals st3.mem := by
        refine ⟨hrel.globs.1, hrel.globs.2.1, fun i gi hgetI => ?_⟩
        obtain ⟨wi, hwi, hwsi⟩ := hrel.globs.2.2 i gi hgetI
        refine ⟨wi, hwi, wordStoredAt_congr hwsi fun b hb => ?_⟩
        apply hpresNe; intro heq
        have hiLt : i < globalsWords := by have := (List.getElem?_eq_some_iff.mp hgetI).1; have := hrel.globs.1; omega
        have hlt : heapEnd + 8 * i + b < 2 ^ 64 := by
          simp only [heapEnd, stackStart, ramEnd, ramStart, ramSize, stackSize, globalsWords] at hiLt ⊢; omega
        have hnat := congrArg BitVec.toNat heq
        rw [BitVec.toNat_add, BitVec.toNat_ofNat, BitVec.toNat_ofNat,
          Nat.mod_eq_of_lt (by omega : heapEnd + 8 * i < 2 ^ 64),
          Nat.mod_eq_of_lt (by omega : b < 2 ^ 64), Nat.mod_eq_of_lt hlt] at hnat
        unfold inOrdinaryBytes at hinOrd; omega
      have hloc3 : LocalEnvRel env (st.regs R_FP) fw aw panSt.locals st3.mem := by
        refine ⟨hrel.locals.1, hrel.locals.2.1, fun y s hluY => ?_⟩
        obtain ⟨vy, hvy, hshvy, hwsy⟩ := hrel.locals.2.2 y s hluY
        have hsMem : s ∈ env := List.mem_of_find?_eq_some hluY
        have hlenVy : (flattenWords vy).length = shapeWords s.shape := by
          rw [flattenWords_length_eq_shapeWords vy (by rw [hshvy]; exact (hrel.locals.1 s hsMem).1), hshvy]
        refine ⟨vy, hvy, hshvy, wordsStoredDown_congr hwsy fun j hj b hb => ?_⟩
        rw [← fp_add_ofInt_sub]; apply hpresNe; intro heq
        have h1 := (slot_byte_bounds (i := j) (b := b) hfpB (hrel.locals.1 s hsMem) (by omega) hb).1
        rw [show s.fpOffset + (-8) * (j : Int) = s.fpOffset - 8 * (j : Int) by omega, heq] at h1
        have hd := regions_disjoint; unfold inOrdinaryBytes at hinOrd; simp only [heapStart] at hd; omega
      have hwsFp3 : wordStoredAt st3.mem (st.regs R_FP) savedFp := by
        apply wordStoredAt_congr hwsFp; intro b hb; apply hpresNe; intro heq
        have hd := regions_disjoint; unfold inOrdinaryBytes at hinOrd
        have hnat := congrArg BitVec.toNat heq
        rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
          Nat.mod_eq_of_lt (by simp only [ramEnd, ramStart, ramSize] at hfpB; omega : (st.regs R_FP).toNat + b < 2 ^ 64)] at hnat
        simp only [heapStart] at hd; omega
      have hwsRa3 : wordStoredAt st3.mem (st.regs R_FP + 8) savedRa := by
        apply wordStoredAt_congr hwsRa; intro b hb; apply hpresNe; intro heq
        have hd := regions_disjoint; unfold inOrdinaryBytes at hinOrd
        have hfp8 : (st.regs R_FP + 8).toNat = (st.regs R_FP).toNat + 8 := by
          rw [BitVec.toNat_add, show (8 : BitVec 64).toNat = 8 from rfl,
            Nat.mod_eq_of_lt (by simp only [ramEnd, ramStart, ramSize] at hfpB; omega)]
        have hnat := congrArg BitVec.toNat heq
        rw [BitVec.toNat_add, hfp8, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
          Nat.mod_eq_of_lt (by simp only [ramEnd, ramStart, ramSize] at hfpB; omega : (st.regs R_FP).toNat + 8 + b < 2 ^ 64)] at hnat
        simp only [heapStart] at hd; omega
      have hcall3 : CallerStackPreserved (st.regs R_FP) aw st.mem st3.mem := by
        intro a ha; apply hpresNe; intro heq; subst heq
        have hd := regions_disjoint; unfold inOrdinaryBytes at hinOrd; simp only [heapStart] at hd; omega
      have hshad3 : ShadowedMemPreserved env (st.regs R_FP) st.mem st3.mem := by
        intro s hs _ j hj b hb; apply hpresNe; intro heq
        have h1 := (slot_byte_bounds hfpB (hrel.locals.1 s hs) hj hb).1
        rw [show s.fpOffset + (-8) * (j : Int) = s.fpOffset - 8 * (j : Int) by omega, heq] at h1
        have hd := regions_disjoint; unfold inOrdinaryBytes at hinOrd; simp only [heapStart] at hd; omega
      have hrel3 : StateRel L decls K env fw aw 0
          { panSt with memory := (fun current => if current = panByteAlignHOL addr then
              HolWordLab.word (panSetByteHOL addr (BitVec.ofNat 64 (BitVec.ofNat 8 valW.toNat).toNat) cell false)
            else panSt.memory current) } st3 :=
        ⟨⟨hok2.memDomain_eq, hok2.lr_eq, hok2.be_eq, hok2.align_eq, hok2.not_failed⟩,
          hcode3, hbase2, hgp2,
          by change (st2.regs R_FP).toNat % 8 = 0; rw [hfp2]; exact hrel.fpAligned,
          by simpa only [st3, updPc, hfp2] using hrel.fpBounds,
          by change st2.regs R_SP = st2.regs R_FP - _; rw [hsp2, hfp2]; exact hrel.spEq,
          hord3, hglobs3, by change LocalEnvRel _ (st2.regs R_FP) _ _ _ _; rw [hfp2]; exact hloc3, hrel.declsOk⟩
      exact ⟨st3, AsmRun.trans (AsmRun.trans hrun1 hrun2) hrunSt8', hrel3,
        by simp [st3, updPc, stmtBytes, hfast, hbSt8, base, off, Nat.add_assoc], hfp2,
        hwsFp3, hwsRa3, hcall3, hshad3⟩
    simp only [hfast, Bool.false_eq_true, ↓reduceIte] at hcode hrange ⊢
    have hbP1 : progBytesLen (emitPop R_T1) = 8 := by decide
    have hbP0 : progBytesLen (emitPop R_T0) = 8 := by decide
    have hbSt8 : instBytes (.inst (.mem .store8 R_T1 (.addr R_T0 0))) = 4 := by decide
    rw [codeAt_append, codeAt_append, codeAt_append, codeAt_append] at hcode
    obtain ⟨⟨⟨⟨hcA, hcV⟩, hcP1⟩, hcP0⟩, hcSt8⟩ := hcode
    rw [progBytesLen_append] at hcP1
    rw [progBytesLen_append, progBytesLen_append, hbP1] at hcP0
    rw [progBytesLen_append, progBytesLen_append, progBytesLen_append, hbP1, hbP0] at hcSt8
    rw [hbP1, hbP0, hbSt8] at hrange
    have hspOkA := stateRel_stackOk hrel (by simpa using hroomA)
    -- Step 1: evaluate `addrExp`
    obtain ⟨st1, hrun1, hok1, hpc1, hsp1, hregs1, hws1, hframe1⟩ :=
      compileExp_correct L decls K hadm env fw aw 0 panSt st curPc addrExp (.val (.word addr)) hrel hpc hcA
        (pcExecRange_sub hrange (Nat.le_refl _) (by omega)) hwfA (by simpa using hroomA) hevalA
    have hfp1 : st1.regs R_FP = st.regs R_FP :=
      hregs1 R_FP (by decide) (by decide) (by decide) (by decide)
    have hsp1_eq : st1.regs R_SP = st.regs R_SP - 8 := by simpa [flattenWords] using hsp1
    have hrel1 : StateRel L decls K env fw aw 1 panSt st1 :=
      stateRel_of_stackMemFrame hadm hrel hok1 hregs1
        (by rw [hsp1_eq, hrel.spEq, BitVec.sub_sub, show (8 : BitVec 64) = BitVec.ofNat 64 8 from rfl, ← BitVec.ofNat_add]; congr 2)
        hspOkA (by have := expOutWords_le_stackNeed L env addrExp hwfA; obtain ⟨shA, hiA, hsA, _⟩ := evalHOLFinite_shape hrel addrExp hwfA _ hevalA; simp only [shapeOfHOLExact] at hsA; subst hsA; simp only [expOutWords, hiA, shapeWords] at this; omega) hframe1
    have hcV1 : CodeAt st1.mem st1.memDomain (curPc + progBytesLen (compileExp L env addrExp)) (compileExp L env valExp) := by
      rw [hok1.memDomain_eq, ← hrel.okBase.memDomain_eq]
      exact codeAt_preserved_by_stackMemFrame (pcExecRange_sub hrange (by omega) (by omega)) hspOkA hframe1 hcV
    -- Step 2: evaluate `valExp`
    have hspOkV := stateRel_stackOk hrel1 (by rw [hfp1]; exact hroomV)
    obtain ⟨st2, hrun2, hok2, hpc2, hsp2, hregs2, hws2, hframe2⟩ :=
      compileExp_correct L decls K hadm env fw aw 1 panSt st1
        (curPc + progBytesLen (compileExp L env addrExp)) valExp (.val (.word valW)) hrel1 hpc1 hcV1
        (pcExecRange_sub hrange (by omega) (by omega)) hwfV (by rw [hfp1]; exact hroomV) hevalV
    have hfp2 : st2.regs R_FP = st.regs R_FP :=
      (hregs2 R_FP (by decide) (by decide) (by decide) (by decide)).trans hfp1
    have hbase2 : st2.regs R_BASE = BitVec.ofNat 64 sourceBase :=
      ((expRegsPreserved_trans hregs1 hregs2) R_BASE (by decide) (by decide) (by decide) (by decide)).trans hrel.regBase
    have hgp2 : st2.regs R_GP = BitVec.ofNat 64 heapEnd :=
      ((expRegsPreserved_trans hregs1 hregs2) R_GP (by decide) (by decide) (by decide) (by decide)).trans hrel.regGp
    have hsp2_eq : st2.regs R_SP = st1.regs R_SP - 8 := by simpa [flattenWords] using hsp2
    have h1LeV : 1 ≤ expStackNeed env valExp := by
      have := expOutWords_le_stackNeed L env valExp hwfV
      obtain ⟨shV, hiV, hsV, _⟩ := evalHOLFinite_shape hrel valExp hwfV _ hevalV
      simp only [shapeOfHOLExact] at hsV; subst hsV; simp only [expOutWords, hiV, shapeWords] at this; omega
    have hrel2 : StateRel L decls K env fw aw 2 panSt st2 :=
      stateRel_of_stackMemFrame hadm hrel1 hok2 hregs2
        (by rw [hsp2_eq, hrel1.spEq, BitVec.sub_sub, show (8 : BitVec 64) = BitVec.ofNat 64 8 from rfl, ← BitVec.ofNat_add]; congr 2)
        hspOkV (by rw [hfp1]; omega) hframe2
    have hsp_ge_comb : 8 * max (expStackNeed env addrExp) (1 + expStackNeed env valExp) ≤ (st.regs R_SP).toNat := by
      have h1 := hspOkA.2.1; have h2 := hspOkV.2.1
      rw [hsp1_eq] at h2
      have hsp8 : 8 ≤ (st.regs R_SP).toNat := by simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at h1; omega
      have hsub : (st.regs R_SP - 8).toNat = (st.regs R_SP).toNat - 8 := by
        rw [BitVec.toNat_sub_of_le (by simp [BitVec.le_def]; omega)]; simp
      rw [hsub] at h2; simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at h1 h2; omega
    have hframe12 : StackMemFrame st.mem st2.mem (st.regs R_SP)
        (max (expStackNeed env addrExp) (1 + expStackNeed env valExp)) :=
      stackMemFrame_comp (k := 1) (N := max (expStackNeed env addrExp) (1 + expStackNeed env valExp))
        hsp_ge_comb hframe1 (by simpa only [Nat.mul_one, show BitVec.ofNat 64 8 = 8 from rfl, ← hsp1_eq] using hframe2)
        (by omega) (by omega)
    have hspOkComb : StackOk (st.regs R_SP) (max (expStackNeed env addrExp) (1 + expStackNeed env valExp)) := by
      refine ⟨hspOkA.1, ?_, hspOkA.2.2⟩
      have h1 := hspOkA.2.1; have h2 := hspOkV.2.1
      rw [hsp1_eq] at h2
      have hsp8 : 8 ≤ (st.regs R_SP).toNat := by simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at h1; omega
      have hsub : (st.regs R_SP - 8).toNat = (st.regs R_SP).toNat - 8 := by
        rw [BitVec.toNat_sub_of_le (by simp [BitVec.le_def]; omega)]; simp
      rw [hsub] at h2; omega
    have hfpPres12 := frame_preserved_of_stackMemFrame hfpB hrel.locals.1
      (by simpa [hrel.spEq] using hframe12) hwsFp hwsRa
    -- Step 3: pop `valW` into `R_T1`, pop `addr` into `R_T0`, store byte
    let pcP1 := curPc + progBytesLen (compileExp L env addrExp) + progBytesLen (compileExp L env valExp)
    have hcP1_2 : CodeAt st2.mem st2.memDomain pcP1 (emitPop R_T1) := by
      rw [hok2.memDomain_eq, ← hrel.okBase.memDomain_eq]
      exact codeAt_preserved_by_stackMemFrame (by rw [hbP1]; exact pcExecRange_sub hrange (by omega) (by omega))
        hspOkComb hframe12 (by simpa only [pcP1, Nat.add_assoc] using hcP1)
    have hcP0_2 : CodeAt st2.mem st2.memDomain (pcP1 + 8) (emitPop R_T0) := by
      rw [hok2.memDomain_eq, ← hrel.okBase.memDomain_eq]
      exact codeAt_preserved_by_stackMemFrame (by rw [hbP0]; exact pcExecRange_sub hrange (by omega) (by omega))
        hspOkComb hframe12 (by simpa only [pcP1, Nat.add_assoc] using hcP0)
    have hcSt8_2 : CodeAt st2.mem st2.memDomain (pcP1 + 16) [.inst (.mem .store8 R_T1 (.addr R_T0 0))] := by
      rw [hok2.memDomain_eq, ← hrel.okBase.memDomain_eq]
      exact codeAt_preserved_by_stackMemFrame (by rw [progBytesLen_cons, progBytesLen_nil, Nat.add_zero, hbSt8]; exact pcExecRange_sub hrange (by omega) (by omega))
        hspOkComb hframe12 (by simpa only [pcP1, Nat.add_assoc, show 8 + 8 = 16 by decide] using hcSt8)
    have hsp2Ok : StackOk (st2.regs R_SP) 0 := by
      have := stateRel_stackOk (room := 0) hrel2 (by rw [hfp2]; omega); simpa using this
    have hsp2_toNat : (st2.regs R_SP).toNat = (st1.regs R_SP).toNat - 8 := by
      rw [hsp2_eq]
      have h8 : 8 ≤ (st1.regs R_SP).toNat := by have := hspOkV.2.1; simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at this; omega
      rw [BitVec.toNat_sub_of_le (by simp [BitVec.le_def]; omega)]; simp
    have hsp1_toNat : (st1.regs R_SP).toNat = (st.regs R_SP).toNat - 8 := by
      rw [hsp1_eq]
      have h8 : 8 ≤ (st.regs R_SP).toNat := by have := hspOkA.2.1; simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at this; omega
      rw [BitVec.toNat_sub_of_le (by simp [BitVec.le_def]; omega)]; simp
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
    have hrunP1 := exec_pop decls K hadm st2 panSt.ffi pcP1 R_T1 0 valW hok2
      (by simpa only [pcP1, Nat.add_assoc] using hpc2) hcP1_2
      (pcExecRange_sub hrange (by omega) (by omega)) (by decide) (by decide) hsp2Ok
      (by have := hspOkA.2.2; omega) hwVal2
    let st3 := updPc (BitVec.ofNat 64 (pcP1 + 8)) (updReg R_SP (st2.regs R_SP + 8) (updReg R_T1 valW st2))
    have hok3 : AsmOkBase (mkSubmission decls K) st3 :=
      ⟨hok2.memDomain_eq, hok2.lr_eq, hok2.be_eq, hok2.align_eq, hok2.not_failed⟩
    have hsp3_eq : st3.regs R_SP = st1.regs R_SP := by
      simp only [st3, updPc, updReg, ↓reduceIte, hsp2_eq]
      apply BitVec.eq_of_toNat_eq; simp
    have hrunP0 := exec_pop decls K hadm st3 panSt.ffi (pcP1 + 8) R_T0 0 addr hok3 rfl hcP0_2
      (pcExecRange_sub hrange (by omega) (by omega)) (by decide) (by decide)
      (by rw [hsp3_eq]; exact ⟨hspOkV.1, by have := hspOkV.2.1; omega, hspOkV.2.2⟩)
      (by rw [hsp3_eq, hsp1_toNat]; have := hspOkA.2.2; omega)
      (by rw [hsp3_eq]; exact hwAddr2)
    let st4 := updPc (BitVec.ofNat 64 (pcP1 + 16)) (updReg R_SP (st3.regs R_SP + 8) (updReg R_T0 addr st3))
    have hok4 : AsmOkBase (mkSubmission decls K) st4 :=
      ⟨hok3.memDomain_eq, hok3.lr_eq, hok3.be_eq, hok3.align_eq, hok3.not_failed⟩
    have hdomB : st4.memDomain (st4.regs R_T0 + 0) := by
      have ht0 : st4.regs R_T0 = addr := by simp [st4, updPc, updReg, show R_T0 ≠ R_SP by decide]
      rw [hok4.memDomain_eq, ht0, show addr + 0 = addr by simp]
      exact ordinaryByte_in_programDomain _ hadm addr hinOrd
    have hrunSt8 := exec_store8 decls K st4 panSt.ffi (pcP1 + 16) R_T1 R_T0 0 hok4 rfl hcSt8_2
      (pcExecRange_sub hrange (by omega) (by omega)) (by decide) (by decide) (by decide) hdomB
    have ht0_4 : st4.regs R_T0 + 0 = addr := by simp [st4, updPc, updReg, show R_T0 ≠ R_SP by decide]
    have ht1_4 : st4.regs R_T1 = valW := by
      simp [st4, st3, updPc, updReg, show R_T1 ≠ R_SP by decide, show R_T1 ≠ R_T0 by decide]
    let mem5 := fun x => if x = addr then BitVec.setWidth 8 valW else st2.mem x
    let st5 := updPc (BitVec.ofNat 64 (pcP1 + 20)) { st4 with mem := mem5 }
    have hrunSt8' : AsmRun (mkSubmission decls K) st4 panSt.ffi 1 st5 panSt.ffi := by
      have hpcEq : pcP1 + 16 + 4 = pcP1 + 20 := by omega
      rw [hpcEq, ht0_4, ht1_4] at hrunSt8
      exact hrunSt8
    have hpresNe : ∀ x : BitVec 64, x ≠ addr → st5.mem x = st2.mem x := by
      intro x hx; simp [st5, mem5, updPc, hx]
    have hsp5 : st5.regs R_SP = st.regs R_FP - BitVec.ofNat 64 (8 * (fw + 0)) := by
      simp only [st5, st4, updPc, updReg, ↓reduceIte, hsp3_eq, hsp1_eq]
      have : st.regs R_SP - 8 + 8 = st.regs R_SP := by
        apply BitVec.eq_of_toNat_eq; simp
      rw [this, hrel.spEq]
    have hfp5 : st5.regs R_FP = st.regs R_FP := by
      simp [st5, st4, st3, updPc, updReg, show R_FP ≠ R_SP by decide,
        show R_FP ≠ R_T0 by decide, show R_FP ≠ R_T1 by decide, hfp2]
    have hcode5 : ProgramCodeLoaded decls st5.mem st5.memDomain := by
      apply programCodeLoaded_preserved_by_ram_write hadm hrel2.codeLoaded
      intro x hx; apply hpresNe; intro heq; subst heq; unfold inOrdinaryBytes at hinOrd; omega
    have hord5 : OrdinaryMemRel
        (fun current => if current = panByteAlignHOL addr then
          .word (panSetByteHOL addr (BitVec.ofNat 64 (BitVec.ofNat 8 valW.toNat).toNat) cell false)
        else panSt.memory current) st5.mem := by
      intro x hx
      by_cases hxA : x = panByteAlignHOL addr
      · subst hxA
        dsimp only; rw [if_pos rfl]
        have hwsCell : wordStoredAt st2.mem (panByteAlignHOL addr) cell := by
          have := hrel2.ordMem (panByteAlignHOL addr) hdomOrd; rwa [hcell] at this
        have hbEq : (BitVec.ofNat 8 valW.toNat).toNat = (UInt8.ofNat valW.toNat).toNat := by simp
        rw [hbEq]
        exact wordStoredAt_updMem_byte st2.mem addr cell valW hwsCell
      · dsimp only; rw [if_neg hxA]
        have h1 := hrel2.ordMem x hx
        cases hm : panSt.memory x with
        | word wx =>
          rw [hm] at h1
          apply wordStoredAt_congr h1
          intro b hb
          apply hpresNe
          intro heq
          -- If `x + b = addr` and `x % 8 = 0`, then `panByteAlignHOL addr = x`, contradiction!
          have hxDom := (ordinaryDomain_iff x).mp hx; unfold inOrdinaryBytes at hxDom
          have hd := regions_disjoint
          have hba : panByteAlignHOL addr = x := by
            rw [← heq]
            apply BitVec.eq_of_toNat_eq
            rw [panByteAlignHOL_64_toNat, BitVec.toNat_add, BitVec.toNat_ofNat,
              Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
              Nat.mod_eq_of_lt (by simp only [heapStart] at hd; omega : x.toNat + b < 2 ^ 64)]
            omega
          exact hxA hba.symm
    have hglobs5 : GlobalsRel L panSt.globals st5.mem := by
      refine ⟨hrel2.globs.1, hrel2.globs.2.1, fun i gi hgetI => ?_⟩
      obtain ⟨wi, hwi, hwsi⟩ := hrel2.globs.2.2 i gi hgetI
      refine ⟨wi, hwi, wordStoredAt_congr hwsi fun b hb => ?_⟩
      apply hpresNe; intro heq
      have hiLt : i < globalsWords := by have := (List.getElem?_eq_some_iff.mp hgetI).1; have := hrel2.globs.1; omega
      have hlt : heapEnd + 8 * i + b < 2 ^ 64 := by
        simp only [heapEnd, stackStart, ramEnd, ramStart, ramSize, stackSize, globalsWords] at hiLt ⊢; omega
      have hnat := congrArg BitVec.toNat heq
      rw [BitVec.toNat_add, BitVec.toNat_ofNat, BitVec.toNat_ofNat,
        Nat.mod_eq_of_lt (by omega : heapEnd + 8 * i < 2 ^ 64),
        Nat.mod_eq_of_lt (by omega : b < 2 ^ 64), Nat.mod_eq_of_lt hlt] at hnat
      unfold inOrdinaryBytes at hinOrd; omega
    have hloc5 : LocalEnvRel env (st.regs R_FP) fw aw panSt.locals st5.mem := by
      have hl2 := hrel2.locals; rw [hfp2] at hl2
      refine ⟨hl2.1, hl2.2.1, fun y s hluY => ?_⟩
      obtain ⟨vy, hvy, hshvy, hwsy⟩ := hl2.2.2 y s hluY
      have hsMem : s ∈ env := List.mem_of_find?_eq_some hluY
      have hlenVy : (flattenWords vy).length = shapeWords s.shape := by
        rw [flattenWords_length_eq_shapeWords vy (by rw [hshvy]; exact (hl2.1 s hsMem).1), hshvy]
      refine ⟨vy, hvy, hshvy, wordsStoredDown_congr hwsy fun j hj b hb => ?_⟩
      rw [← fp_add_ofInt_sub]
      apply hpresNe; intro heq
      have h1 := (slot_byte_bounds (i := j) (b := b) hfpB (hl2.1 s hsMem) (by omega) hb).1
      rw [show s.fpOffset + (-8) * (j : Int) = s.fpOffset - 8 * (j : Int) by omega, heq] at h1
      have hd := regions_disjoint; unfold inOrdinaryBytes at hinOrd; simp only [heapStart] at hd; omega
    have hwsFp5 : wordStoredAt st5.mem (st.regs R_FP) savedFp := by
      apply wordStoredAt_congr hfpPres12.1
      intro b hb; apply hpresNe; intro heq
      have hd := regions_disjoint; unfold inOrdinaryBytes at hinOrd
      have hnat := congrArg BitVec.toNat heq
      rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
        Nat.mod_eq_of_lt (by simp only [ramEnd, ramStart, ramSize] at hfpB; omega : (st.regs R_FP).toNat + b < 2 ^ 64)] at hnat
      simp only [heapStart] at hd; omega
    have hwsRa5 : wordStoredAt st5.mem (st.regs R_FP + 8) savedRa := by
      apply wordStoredAt_congr hfpPres12.2.1
      intro b hb; apply hpresNe; intro heq
      have hd := regions_disjoint; unfold inOrdinaryBytes at hinOrd
      have hfp8 : (st.regs R_FP + 8).toNat = (st.regs R_FP).toNat + 8 := by
        rw [BitVec.toNat_add, show (8 : BitVec 64).toNat = 8 from rfl,
          Nat.mod_eq_of_lt (by simp only [ramEnd, ramStart, ramSize] at hfpB; omega)]
      have hnat := congrArg BitVec.toNat heq
      rw [BitVec.toNat_add, hfp8, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64),
        Nat.mod_eq_of_lt (by simp only [ramEnd, ramStart, ramSize] at hfpB; omega : (st.regs R_FP).toNat + 8 + b < 2 ^ 64)] at hnat
      simp only [heapStart] at hd; omega
    have hcall5 : CallerStackPreserved (st.regs R_FP) aw st2.mem st5.mem := by
      intro a ha; apply hpresNe; intro heq; subst heq
      have hd := regions_disjoint; unfold inOrdinaryBytes at hinOrd; simp only [heapStart] at hd; omega
    have hshad5 : ShadowedMemPreserved env (st.regs R_FP) st2.mem st5.mem := by
      intro s hs _ j hj b hb; apply hpresNe; intro heq
      have h1 := (slot_byte_bounds hfpB (hrel.locals.1 s hs) hj hb).1
      rw [show s.fpOffset + (-8) * (j : Int) = s.fpOffset - 8 * (j : Int) by omega, heq] at h1
      have hd := regions_disjoint; unfold inOrdinaryBytes at hinOrd; simp only [heapStart] at hd; omega
    have hrel5 : StateRel L decls K env fw aw 0
        { panSt with memory := (fun current => if current = panByteAlignHOL addr then
            HolWordLab.word (panSetByteHOL addr (BitVec.ofNat 64 (BitVec.ofNat 8 valW.toNat).toNat) cell false)
          else panSt.memory current) } st5 :=
      ⟨⟨hok4.memDomain_eq, hok4.lr_eq, hok4.be_eq, hok4.align_eq, hok4.not_failed⟩,
        hcode5,
        by simp [st5, st4, st3, updPc, updReg, show R_BASE ≠ R_SP by decide,
          show R_BASE ≠ R_T0 by decide, show R_BASE ≠ R_T1 by decide, hbase2],
        by simp [st5, st4, st3, updPc, updReg, show R_GP ≠ R_SP by decide,
          show R_GP ≠ R_T0 by decide, show R_GP ≠ R_T1 by decide, hgp2],
        by rw [hfp5]; exact hrel.fpAligned, by rw [hfp5]; exact hrel.fpBounds,
        by rw [hfp5]; exact hsp5, hord5, hglobs5, by rw [hfp5]; exact hloc5, hrel.declsOk⟩
    refine ⟨st5, ?_, hrel5, ?_, hfp5, hwsFp5, hwsRa5,
      callerStackPreserved_trans hfpPres12.2.2.1 hcall5,
      shadowedMemPreserved_trans hfpPres12.2.2.2 hshad5⟩
    · have hcomb := AsmRun.trans (AsmRun.trans (AsmRun.trans (AsmRun.trans hrun1 hrun2) hrunP1) hrunP0) hrunSt8'
      simpa only [Nat.add_assoc] using hcomb
    · simp only [st5, updPc, pcP1, stmtBytes, hfast, Bool.false_eq_true, ↓reduceIte]
      rw [hbP1, hbP0, hbSt8]
      congr 1; omega

end InitECandidate.Solver.PanDirect
