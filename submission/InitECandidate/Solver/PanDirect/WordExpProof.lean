import InitECandidate.Solver.PanDirect.ExpProof

/-!
# Soundness of the Register-Stack Single-Word Expression Compiler (`WordExpProof.lean`)

Proves `compileWord_correct`: every expression accepted by `canCompileWord env idx e`
evaluates cleanly into `scratchReg idx` in `progStepsLen (compileWord L env idx e)` steps
with ZERO stack traffic (`st'.mem = st.mem`), preserving all registers outside
`[scratchReg idx, 20]`.
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.Basis.Pure.MlString
open Flapjack.Pancake.PanLang
open Flapjack.Compiler.Encoders.Asm
open Flapjack.Compiler.Encoders.AsmSem
open Flapjack.Compiler.Encoders.RiscV.Target
open Flapjack.Compiler.Backend.LabToTarget

set_option autoImplicit false

/-! ## BitVec & config validity helpers -/

theorem scratchReg_ok (idx : Nat) (h : idx ≤ 15) :
    asmRegOkExact (scratchReg idx) riscvConfig = true := by
  have h16 : idx = 0 ∨ idx = 1 ∨ idx = 2 ∨ idx = 3 ∨ idx = 4 ∨ idx = 5 ∨ idx = 6 ∨ idx = 7 ∨
      idx = 8 ∨ idx = 9 ∨ idx = 10 ∨ idx = 11 ∨ idx = 12 ∨ idx = 13 ∨ idx = 14 ∨ idx = 15 := by omega
  rcases h16 with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl |
    rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl <;> decide

theorem isImm12_addrOk (w : BitVec 64) (h : isImm12 w = true) :
    asmAddrOffsetOkExact riscvConfig w = true := by
  simp only [isImm12, Bool.or_eq_true, decide_eq_true_eq] at h
  simp only [asmAddrOffsetOkExact, asmOffsetOkExact, asmAligned, Bool.and_eq_true, decide_eq_true_eq]
  have hlo : (riscvConfig.addrOffset.1).toInt = -2048 := by decide
  have hhi : (riscvConfig.addrOffset.2).toInt = 2047 := by decide
  have hw := w.isLt
  rw [hlo, hhi, BitVec.toInt_eq_toNat_cond]
  refine ⟨⟨?_, ?_⟩, by change _ % 1 = 0; exact Nat.mod_one _⟩ <;> (split_ifs <;> omega)

theorem isImm12_byteOk (w : BitVec 64) (h : isImm12 w = true) :
    asmByteOffsetOkExact riscvConfig w = true := by
  simp only [isImm12, Bool.or_eq_true, decide_eq_true_eq] at h
  simp only [asmByteOffsetOkExact, asmOffsetOkExact, asmAligned, Bool.and_eq_true, decide_eq_true_eq]
  have hlo : (riscvConfig.byteOffset.1).toInt = -2048 := by decide
  have hhi : (riscvConfig.byteOffset.2).toInt = 2047 := by decide
  have hw := w.isLt
  rw [hlo, hhi, BitVec.toInt_eq_toNat_cond]
  refine ⟨⟨?_, ?_⟩, by change _ % 1 = 0; exact Nat.mod_one _⟩ <;> (split_ifs <;> omega)

theorem isBinopImmOk_valid (bop : BinOp) (w : BitVec 64) (h : isBinopImmOk bop w = true) :
    riscvValidImm (.inl bop) w = true := by
  have hw := w.isLt
  have hlo : riscvMin12.toInt = -2048 := by decide
  have hhi : riscvMax12.toInt = 2047 := by decide
  cases bop <;> (
    simp only [isBinopImmOk, Bool.or_eq_true, decide_eq_true_eq] at h
    simp only [riscvValidImm, Bool.and_eq_true, BitVec.sle, BitVec.slt, decide_eq_true_eq]
    rw [hlo, hhi, BitVec.toInt_eq_toNat_cond]
    split_ifs <;> omega)

theorem wordMask32_eq_shifts (x : BitVec 64) :
    x &&& 4294967295#64 = wordShift .lsr (wordShift .lsl x 32) 32 := by
  apply BitVec.eq_of_getLsbD_eq
  intro i
  simp only [wordShift, BitVec.getLsbD_and, BitVec.getLsbD_ushiftRight, BitVec.getLsbD_shiftLeft]
  by_cases hi : i < 32
  · have hlt : 32 + i < 64 := by omega
    have hge : ¬(32 + i < 32) := by omega
    have hsub : 32 + i - 32 = i := by omega
    have hmask : (4294967295#64 : BitVec 64).getLsbD i = true := by
      have h32 : i = 0 ∨ i = 1 ∨ i = 2 ∨ i = 3 ∨ i = 4 ∨ i = 5 ∨ i = 6 ∨ i = 7 ∨
        i = 8 ∨ i = 9 ∨ i = 10 ∨ i = 11 ∨ i = 12 ∨ i = 13 ∨ i = 14 ∨ i = 15 ∨
        i = 16 ∨ i = 17 ∨ i = 18 ∨ i = 19 ∨ i = 20 ∨ i = 21 ∨ i = 22 ∨ i = 23 ∨
        i = 24 ∨ i = 25 ∨ i = 26 ∨ i = 27 ∨ i = 28 ∨ i = 29 ∨ i = 30 ∨ i = 31 := by omega
      rcases h32 with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl |
        rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl |
        rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl |
        rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl <;> decide
    have hi64 : i < 64 := by omega
    simp [hi64, hlt, hge, hsub, hmask]
  · have hge64 : ¬(32 + i < 64) := by omega
    have hmask : (4294967295#64 : BitVec 64).getLsbD i = false := by
      rw [BitVec.getLsbD_ofNat]
      have hpow : 4294967295 < 2 ^ i :=
        Nat.lt_of_lt_of_le (by decide : 4294967295 < 2 ^ 32) (Nat.pow_le_pow_right (by omega) (by omega))
      simp [Nat.testBit, Nat.shiftRight_eq_div_pow, Nat.div_eq_of_lt hpow]
    simp [hge64, hmask]

theorem wordShift_zero_eq (sh : Shift) (x : BitVec 64) :
    wordShift sh x 0 = x := by
  cases sh with
  | lsl => simp [wordShift]
  | lsr => simp [wordShift]
  | asr => simp [wordShift]
  | ror =>
    apply BitVec.eq_of_getLsbD_eq; intro i
    by_cases hi : i < 64 <;> simp [wordShift, BitVec.getLsbD_rotateRight, hi]

theorem canCompileWord_idx_le {env : LocalEnv} {idx : Nat} {e : ExpHOL 64}
    (h : canCompileWord env idx e = true) : idx ≤ 15 := by
  suffices ∀ (sz : Nat) (e : ExpHOL 64), sizeOf e ≤ sz → canCompileWord env idx e = true → idx ≤ 15 from
    this (sizeOf e) e (Nat.le_refl _) h
  intro sz
  induction sz using Nat.strongRecOn with
  | ind sz ih =>
    intro e hsz he
    unfold canCompileWord at he
    split at he
    · exact of_decide_eq_true he
    · simp only [Bool.and_eq_true, decide_eq_true_eq] at he; exact he.1
    · exact of_decide_eq_true he
    · exact of_decide_eq_true he
    · exact of_decide_eq_true he
    · exact of_decide_eq_true he
    · simp only [Bool.and_eq_true, decide_eq_true_eq] at he; exact he.1
    · split at he
      · split_ifs at he
        · exact ih _ (by simp only [ExpHOL.load.sizeOf_spec, ExpHOL.op.sizeOf_spec, List.cons.sizeOf_spec] at hsz ⊢; omega) _ (Nat.le_refl _) he
        · exact ih _ (by simp only [ExpHOL.load.sizeOf_spec] at hsz ⊢; omega) _ (Nat.le_refl _) he
      · split_ifs at he
        · exact ih _ (by simp only [ExpHOL.load.sizeOf_spec, ExpHOL.op.sizeOf_spec, List.cons.sizeOf_spec] at hsz ⊢; omega) _ (Nat.le_refl _) he
        · exact ih _ (by simp only [ExpHOL.load.sizeOf_spec] at hsz ⊢; omega) _ (Nat.le_refl _) he
      · exact ih _ (by simp only [ExpHOL.load.sizeOf_spec] at hsz ⊢; omega) _ (Nat.le_refl _) he
    · split at he
      · split_ifs at he
        · exact ih _ (by simp only [ExpHOL.loadByte.sizeOf_spec, ExpHOL.op.sizeOf_spec, List.cons.sizeOf_spec] at hsz ⊢; omega) _ (Nat.le_refl _) he
        · exact ih _ (by simp only [ExpHOL.loadByte.sizeOf_spec] at hsz ⊢; omega) _ (Nat.le_refl _) he
      · split_ifs at he
        · exact ih _ (by simp only [ExpHOL.loadByte.sizeOf_spec, ExpHOL.op.sizeOf_spec, List.cons.sizeOf_spec] at hsz ⊢; omega) _ (Nat.le_refl _) he
        · exact ih _ (by simp only [ExpHOL.loadByte.sizeOf_spec] at hsz ⊢; omega) _ (Nat.le_refl _) he
      · exact ih _ (by simp only [ExpHOL.loadByte.sizeOf_spec] at hsz ⊢; omega) _ (Nat.le_refl _) he
    · split at he
      · simp only [Bool.and_eq_true, decide_eq_true_eq] at he; exact he.1
      · simp only [Bool.and_eq_true] at he
        exact ih _ (by simp only [ExpHOL.op.sizeOf_spec, List.cons.sizeOf_spec] at hsz ⊢; omega) _ (Nat.le_refl _) he.1
    · simp only [Bool.and_eq_true, decide_eq_true_eq] at he; omega
    · split at he
      · split_ifs at he
        · exact ih _ (by simp only [ExpHOL.shift.sizeOf_spec] at hsz ⊢; omega) _ (Nat.le_refl _) he
        · simp only [Bool.and_eq_true, decide_eq_true_eq] at he; omega
      · simp only [Bool.and_eq_true, decide_eq_true_eq] at he; omega
    · simp only [Bool.and_eq_true, decide_eq_true_eq] at he; omega
    · simp at he

/-! ## `WordPost` specification and combinators -/

/-- Exact post-condition for executing `compileWord L env idx e`: computes `w` into `scratchReg idx`
with ZERO memory writes (`st'.mem = st.mem`) and preserving all registers outside `[scratchReg idx, 20]`. -/
def WordPost {σ : Type} (decls : List (DeclHOL 64)) (K : NatE)
    (st : AsmState 64) (io : HolFfiState σ) (pc idx : Nat)
    (prog : List (HolAsm 64)) (w : BitVec 64) : Prop :=
  ∃ st' : AsmState 64,
    AsmRun (mkSubmission decls K) st io (progStepsLen prog) st' io ∧
    AsmOkBase (mkSubmission decls K) st' ∧
    st'.pc = BitVec.ofNat 64 (pc + progBytesLen prog) ∧
    st'.mem = st.mem ∧
    st'.regs (scratchReg idx) = w ∧
    (∀ r : Nat, r < scratchReg idx ∨ 21 ≤ r → st'.regs r = st.regs r)

/-- Preserve `StateRel` after a `WordPost` execution (trivial since `st'.mem = st.mem` and `R_SP, R_FP, R_GP, R_BASE ≥ 21`). -/
theorem stateRel_of_wordPost {σ : Type} {L : ProgLayout} {decls : List (DeclHOL 64)} {K : NatE}
    {env : LocalEnv} {fw aw ed idx : Nat}
    {panSt : PanSemStateFiniteExact 64 σ} {st st' : AsmState 64}
    (hrel : StateRel L decls K env fw aw ed panSt st)
    (hok' : AsmOkBase (mkSubmission decls K) st')
    (hmem : st'.mem = st.mem)
    (hregs : ∀ r : Nat, r < scratchReg idx ∨ 21 ≤ r → st'.regs r = st.regs r) :
    StateRel L decls K env fw aw ed panSt st' := by
  have hfp : st'.regs R_FP = st.regs R_FP := hregs R_FP (Or.inr (by decide))
  have hsp : st'.regs R_SP = st.regs R_SP := hregs R_SP (Or.inr (by decide))
  have hgp : st'.regs R_GP = st.regs R_GP := hregs R_GP (Or.inr (by decide))
  have hbase : st'.regs R_BASE = st.regs R_BASE := hregs R_BASE (Or.inr (by decide))
  have hdom : st'.memDomain = st.memDomain := by rw [hok'.memDomain_eq, hrel.okBase.memDomain_eq]
  refine ⟨hok', by rw [hmem, hdom]; exact hrel.codeLoaded,
    by rw [hbase]; exact hrel.regBase,
    by rw [hgp]; exact hrel.regGp,
    by rw [hfp]; exact hrel.fpAligned,
    by rw [hfp]; exact hrel.fpBounds,
    by rw [hsp, hfp]; exact hrel.spEq,
    by rw [hmem]; exact hrel.ordMem,
    by rw [hmem]; exact hrel.globs,
    by rw [hmem, hfp]; exact hrel.locals,
    hrel.declsOk⟩

/-- Bridge `WordPost ... 0 w` + `emitPush (scratchReg 0)` → `ExpPost ... [w]`. -/
theorem wordPost_to_expPost {σ : Type} {decls : List (DeclHOL 64)} {K : NatE}
    (hadm : (mkSubmission decls K).Admitted)
    {st : AsmState 64} {io : HolFfiState σ} {pc need : Nat}
    {prog : List (HolAsm 64)} {w : BitVec 64}
    (hok : AsmOkBase (mkSubmission decls K) st)
    (hneed : 1 ≤ need) (hsp : StackOk (st.regs R_SP) need)
    (hcode : CodeAt st.mem st.memDomain pc (prog ++ emitPush (scratchReg 0)))
    (hrange : PcExecRange pc (progBytesLen (prog ++ emitPush (scratchReg 0))))
    (hwp : WordPost decls K st io pc 0 prog w) :
    ExpPost decls K st io pc (prog ++ emitPush (scratchReg 0)) need [w] := by
  have hbPush : progBytesLen (emitPush (scratchReg 0)) = 8 := by decide
  have hsPush : progStepsLen (emitPush (scratchReg 0)) = 2 := by decide
  rw [codeAt_append] at hcode; obtain ⟨_, hcPush⟩ := hcode
  unfold ExpPost
  rw [progBytesLen_append, hbPush] at hrange ⊢
  rw [progStepsLen_append, hsPush]
  obtain ⟨st1, hrun1, hok1, hpc1, hmem1, hw1, hregs1⟩ := hwp
  have hsp1_eq : st1.regs R_SP = st.regs R_SP := hregs1 R_SP (Or.inr (by decide))
  have hdom1 : st1.memDomain = st.memDomain := by rw [hok1.memDomain_eq, hok.memDomain_eq]
  have hsp1 : StackOk (st1.regs R_SP) ((need - 1) + 1) := by
    rw [hsp1_eq]; rcases hsp with ⟨a, b, c⟩; exact ⟨a, by omega, c⟩
  have hrun2 := exec_push decls K hadm st1 io (pc + progBytesLen prog) (scratchReg 0) (need - 1)
    hok1 hpc1 (by rw [hmem1, hdom1]; exact hcPush)
    (pcExecRange_sub hrange (by omega) (by omega))
    (by decide) (by decide) hsp1
  let newSp := st.regs R_SP - 8
  have hnewSp : st1.regs R_SP + BitVec.ofInt 64 (-8) = newSp := by
    dsimp only [newSp]
    rw [hsp1_eq, show BitVec.ofInt 64 (-8) = (-8 : BitVec 64) by decide, ← BitVec.sub_eq_add_neg]
  let st2 := updPc (BitVec.ofNat 64 (pc + progBytesLen prog + 8))
    { updReg R_SP newSp st1 with mem := memWriteWord64 st.mem newSp w }
  have hst2_eq : updPc (BitVec.ofNat 64 (pc + progBytesLen prog + 8))
      { updReg R_SP (st1.regs R_SP + BitVec.ofInt 64 (-8)) st1 with
        mem := memWriteWord64 st1.mem (st1.regs R_SP + BitVec.ofInt 64 (-8)) (st1.regs (scratchReg 0)) } = st2 := by
    rw [hnewSp, hw1, hmem1]
  dsimp only at hrun2
  rw [hst2_eq] at hrun2
  refine ⟨st2, AsmRun.trans hrun1 hrun2,
    ⟨hok1.memDomain_eq, hok1.lr_eq, hok1.be_eq, hok1.align_eq, hok1.not_failed⟩,
    by simp [st2, updPc, Nat.add_assoc],
    by simp [st2, updPc, updReg, newSp],
    fun r hlo _ _ hspNe => by
      simp only [st2, updPc, updReg, if_neg hspNe]
      exact hregs1 r (by unfold scratchReg; omega),
    ?_, ?_⟩
  · intro i hi
    have : i = 0 := by simp at hi; omega
    subst this
    simpa [st2, updPc, updReg, newSp] using wordStoredAt_memWriteWord64 st.mem newSp w
  · intro x hx
    have hsp8 : 8 ≤ (st.regs R_SP).toNat := by
      rcases hsp with ⟨_, hlo, _⟩
      simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hlo; omega
    have hnew_toNat : newSp.toNat = (st.regs R_SP).toNat - 8 := by
      simp only [newSp]; rw [BitVec.toNat_sub_of_le (by simp [BitVec.le_def]; omega)]; simp
    have hnew_hi : newSp.toNat + 8 < 2 ^ 64 := by
      rcases hsp with ⟨_, _, hhi⟩
      simp only [ramEnd, ramStart, ramSize] at hhi; omega
    simp only [st2, updPc, updReg]
    rcases hx with hlt | hge
    · exact memWriteWord64_preserves_lt (lo := (st.regs R_SP).toNat - 8) (by omega) hnew_hi (by omega)
    · exact memWriteWord64_preserves_ge (hi := (st.regs R_SP).toNat) (by omega) hge

/-- Execute `[.inst (.const dst 1), .jumpCmp cmp r1 (.reg r2) skipOff, .inst (.const dst 0)]`
for arbitrary valid registers `(dst, r1, r2)` with `dst ≠ r1, dst ≠ r2`. -/
theorem exec_cmp_regs {σ : Type} (decls : List (DeclHOL 64)) (K : NatE)
    (st : AsmState 64) (io : HolFfiState σ) (pc dst r1 r2 : Nat)
    (cmp : Cmp) (w1 w2 : BitVec 64)
    (hok : AsmOkBase (mkSubmission decls K) st)
    (hpc : st.pc = BitVec.ofNat 64 pc)
    (hdstOk : asmRegOkExact dst riscvConfig = true)
    (hr1Ok : asmRegOkExact r1 riscvConfig = true)
    (hr2Ok : asmRegOkExact r2 riscvConfig = true)
    (hne1 : dst ≠ r1) (hne2 : dst ≠ r2)
    (hr1 : st.regs r1 = w1) (hr2 : st.regs r2 = w2)
    (hcode : CodeAt st.mem st.memDomain pc
      [ .inst (.const dst 1),
        .jumpCmp cmp r1 (.reg r2) (BitVec.ofNat 64 (cmpInstBytes cmp + 4)),
        .inst (.const dst 0) ])
    (hrange : PcExecRange pc (progBytesLen
      [ .inst (.const dst 1),
        .jumpCmp cmp r1 (.reg r2) (BitVec.ofNat 64 (cmpInstBytes cmp + 4)),
        .inst (.const dst 0) ])) :
    let prog :=
      [ .inst (.const dst 1),
        .jumpCmp cmp r1 (.reg r2) (BitVec.ofNat 64 (cmpInstBytes cmp + 4)),
        .inst (.const dst 0) ]
    ∃ st' : AsmState 64,
      AsmRun (mkSubmission decls K) st io (progStepsLen prog) st' io ∧
      AsmOkBase (mkSubmission decls K) st' ∧
      st'.pc = BitVec.ofNat 64 (pc + progBytesLen prog) ∧
      st'.mem = st.mem ∧
      st'.regs dst = (if wordCmpHOL cmp w1 w2 then 1 else 0) ∧
      (∀ r : Nat, r ≠ dst → st'.regs r = st.regs r) := by
  intro prog
  have hc1B : instBytes (.inst (.const dst 1)) = 4 := by
    rw [instBytes_eq_four_mul]; change 4 * (riscvAst (.inst (.const dst 1))).length = 4
    unfold riscvAst; dsimp only
    rw [show (1 == (RiscV.L3.holWordExtract 12 11 0 1).signExtend 64) = true by decide]; rfl
  have hc0B : instBytes (.inst (.const dst 0)) = 4 := by
    rw [instBytes_eq_four_mul]; change 4 * (riscvAst (.inst (.const dst 0))).length = 4
    unfold riscvAst; dsimp only
    rw [show (0 == (RiscV.L3.holWordExtract 12 11 0 0).signExtend 64) = true by decide]; rfl
  have hc1S : instSteps (.inst (.const dst 1)) = 1 := by
    have := instBytes_eq_four_mul (.inst (.const dst 1)); omega
  have hc0S : instSteps (.inst (.const dst 0)) = 1 := by
    have := instBytes_eq_four_mul (.inst (.const dst 0)); omega
  have hcmpOff : asmCjumpOffsetOkExact riscvConfig (BitVec.ofNat 64 (cmpInstBytes cmp + 4)) = true := by
    cases cmp <;> decide
  have hcmpB : instBytes (.jumpCmp cmp r1 (.reg r2) (BitVec.ofNat 64 (cmpInstBytes cmp + 4))) = cmpInstBytes cmp := by
    cases cmp <;> (
      simp only [cmpInstBytes]
      rw [instBytes_eq_four_mul]
      change 4 * (riscvAst _).length = _
      unfold riscvAst; dsimp only
      rw [if_pos (by decide)]
      rfl)
  have hcmpS : instSteps (.jumpCmp cmp r1 (.reg r2) (BitVec.ofNat 64 (cmpInstBytes cmp + 4))) = cmpInstBytes cmp / 4 := by
    have := instBytes_eq_four_mul (.jumpCmp cmp r1 (.reg r2) (BitVec.ofNat 64 (cmpInstBytes cmp + 4)))
    omega
  have hprogB : progBytesLen prog = 4 + cmpInstBytes cmp + 4 := by
    simp only [prog, progBytesLen_cons, progBytesLen_nil, Nat.add_zero, hc1B, hcmpB, hc0B]; omega
  have hprogS : progStepsLen prog = 1 + cmpInstBytes cmp / 4 + 1 := by
    simp only [prog, progStepsLen_cons, progStepsLen_nil, Nat.add_zero, hc1S, hcmpS, hc0S]; omega
  have hcmpB4 : cmpInstBytes cmp = 4 ∨ cmpInstBytes cmp = 8 := by cases cmp <;> simp [cmpInstBytes]
  change PcExecRange pc (progBytesLen prog) at hrange
  rw [hprogB] at hrange
  rw [codeAt_cons] at hcode; obtain ⟨h1at, hrest1⟩ := hcode; rw [hc1B] at hrest1
  rw [codeAt_cons] at hrest1; obtain ⟨h2at, hrest2⟩ := hrest1; rw [hcmpB] at hrest2
  have hrun1 := exec_const decls K st io pc dst 1 hok hpc (codeAt_cons.mpr ⟨h1at, codeAt_nil _ _ _⟩)
    (by rw [hc1B]; exact pcExecRange_sub hrange (Nat.le_refl _) (by omega)) hdstOk
  rw [hc1B, hc1S] at hrun1
  let st1 := updPc (BitVec.ofNat 64 (pc + 4)) (updReg dst 1 st)
  have hok1 : AsmOkBase (mkSubmission decls K) st1 :=
    ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩
  have hrun2 := exec_jumpCmp_reg decls K st1 io (pc + 4) cmp r1 r2
    (BitVec.ofNat 64 (cmpInstBytes cmp + 4)) hok1 rfl
    (codeAt_cons.mpr ⟨h2at, codeAt_nil _ _ _⟩)
    (by rw [hcmpB]; exact pcExecRange_sub hrange (by omega) (by omega))
    hr1Ok hr2Ok hcmpOff
  rw [hcmpB, hcmpS] at hrun2
  have hst1r1 : st1.regs r1 = w1 := by simp [st1, updPc, updReg, hne1.symm, hr1]
  have hst1r2 : st1.regs r2 = w2 := by simp [st1, updPc, updReg, hne2.symm, hr2]
  rw [hst1r1, hst1r2] at hrun2
  have hpcSum : BitVec.ofNat 64 (pc + 4) + BitVec.ofNat 64 (cmpInstBytes cmp + 4) =
      BitVec.ofNat 64 (pc + progBytesLen prog) := by
    rw [← BitVec.ofNat_add, hprogB]; congr 1; omega
  by_cases hcmp : wordCmpHOL cmp w1 w2 = true
  · rw [if_pos hcmp] at hrun2
    have h12 := AsmRun.trans hrun1 hrun2
    refine ⟨updPc (BitVec.ofNat 64 (pc + 4) + BitVec.ofNat 64 (cmpInstBytes cmp + 4)) st1,
      h12.weaken (by omega),
      ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩,
      by simp [updPc, hpcSum], rfl,
      by simp [st1, updPc, updReg, hcmp],
      fun r hr => by simp [st1, updPc, updReg, hr]⟩
  · have hcmpF : wordCmpHOL cmp w1 w2 = false := Bool.eq_false_iff.mpr hcmp
    rw [if_neg hcmp] at hrun2
    let st2 := updPc (BitVec.ofNat 64 (pc + 4 + cmpInstBytes cmp)) st1
    have hok2 : AsmOkBase (mkSubmission decls K) st2 :=
      ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩
    have hrun3 := exec_const decls K st2 io (pc + 4 + cmpInstBytes cmp) dst 0 hok2 rfl
      hrest2 (by rw [hc0B]; exact pcExecRange_sub hrange (by omega) (by omega)) hdstOk
    rw [hc0B, hc0S] at hrun3
    let st3 := updPc (BitVec.ofNat 64 (pc + 4 + cmpInstBytes cmp + 4)) (updReg dst 0 st2)
    have h123 := AsmRun.trans (AsmRun.trans hrun1 hrun2) hrun3
    rw [← hprogS] at h123
    refine ⟨st3, h123, ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩,
      by simp [st3, updPc, hprogB, Nat.add_assoc], rfl,
      by simp [st3, updPc, updReg, hcmpF],
      fun r hr => by simp [st3, st2, st1, updPc, updReg, hr]⟩

/-! ## Address-splitting & evaluation helpers -/

private theorem listIdxOf_getElem?_w {α : Type} [DecidableEq α] {g : α} {gs : List α} {idx : Nat}
    (h : listIdxOf g gs = some idx) : gs[idx]? = some g := by
  induction gs generalizing idx with
  | nil => simp [listIdxOf] at h
  | cons y ys ih =>
    simp only [listIdxOf] at h
    split_ifs at h with heq
    · simp only [Option.some.injEq] at h; subst h heq; rfl
    · cases h2 : listIdxOf g ys with
      | none => simp [h2] at h
      | some k =>
        simp only [h2, Option.map_some, Option.some.injEq] at h
        subst h; exact ih h2

private theorem globalOffset_ok_w (idx : Nat) (h : idx < globalsWords) :
    asmAddrOffsetOkExact riscvConfig (BitVec.ofNat 64 (8 * idx)) = true := by
  simp only [asmAddrOffsetOkExact, asmOffsetOkExact, asmAligned, Bool.and_eq_true, decide_eq_true_eq]
  simp only [globalsWords] at h
  have h1 : (BitVec.ofNat 64 (8 * idx)).toInt = (8 * idx : Int) :=
    bv64_toInt_ofNat_of_lt (by omega)
  have hlo : (riscvConfig.addrOffset.1).toInt = -2048 := by decide
  have hhi : (riscvConfig.addrOffset.2).toInt = 2047 := by decide
  exact ⟨⟨by omega, by omega⟩, by change _ % 1 = 0; exact Nat.mod_one _⟩

private theorem fieldWordOffset_getElem?_w (shs : List ShapeHOL) (idx woff : Nat) (fsh : ShapeHOL)
    (hf : fieldWordOffset shs idx = some (woff, fsh)) : shs[idx]? = some fsh := by
  induction shs generalizing idx woff fsh with
  | nil => simp [fieldWordOffset] at hf
  | cons s ss ih =>
    cases idx with
    | zero => simp [fieldWordOffset] at hf; rcases hf with ⟨rfl, rfl⟩; rfl
    | succ k =>
      simp only [fieldWordOffset] at hf
      cases hf2 : fieldWordOffset ss k with
      | none => simp [hf2] at hf
      | some p2 =>
        simp only [hf2, Option.some.injEq, Prod.mk.injEq] at hf
        rcases hf with ⟨rfl, rfl⟩
        exact ih k p2.1 p2.2 hf2

private theorem fieldWordOffset_le_w (shs : List ShapeHOL) (idx woff : Nat) (fsh : ShapeHOL)
    (hf : fieldWordOffset shs idx = some (woff, fsh)) :
    woff + shapeWords fsh ≤ shapeWords (.comb shs) := by
  induction shs generalizing idx woff fsh with
  | nil => simp [fieldWordOffset] at hf
  | cons s ss ih =>
    cases idx with
    | zero =>
      simp only [fieldWordOffset, Option.some.injEq, Prod.mk.injEq] at hf
      rcases hf with ⟨rfl, rfl⟩; simp [shapeWords_comb]
    | succ k =>
      simp only [fieldWordOffset] at hf
      cases hf2 : fieldWordOffset ss k with
      | none => simp [hf2] at hf
      | some p2 =>
        simp only [hf2, Option.some.injEq, Prod.mk.injEq] at hf
        rcases hf with ⟨rfl, rfl⟩
        have hsub := ih k p2.1 p2.2 hf2
        simp only [shapeWords_comb, List.map_cons, List.sum_cons] at hsub ⊢; omega

private theorem wordShiftHOL_some_eq_w {op : Shift} {w1 w2 w : BitVec 64}
    (h : wordShiftHOL op w1 w2.toNat = some w) :
    w2.toNat < 64 ∧ wordShift op w1 w2.toNat = w := by
  unfold wordShiftHOL at h
  split_ifs at h with hok
  refine ⟨by omega, ?_⟩
  cases op <;> simp only [Option.some.injEq] at h <;> simpa [wordShift] using h

theorem eval_add_const1 {σ : Type} (panSt : PanSemStateFiniteExact 64 σ) [DecidablePred panSt.memaddrs]
    (b : ExpHOL 64) (c a : BitVec 64)
    (heval : panSt.evalHOLFinite (.op .add [b, .const c]) = some (.val (.word a))) :
    ∃ bw : BitVec 64, panSt.evalHOLFinite b = some (.val (.word bw)) ∧ a = bw + c := by
  simp only [PanSemStateFiniteExact.evalHOLFinite, evalHOLExact, evalListHOLExact] at heval
  cases hb : evalHOLExact panSt.toExact b with
  | none => simp [hb] at heval
  | some vb =>
    simp only [hb] at heval
    cases vb with
    | rStruct _ | nStruct _ _ => simp [valueIsWord] at heval
    | val wl =>
      cases wl with
      | word bw =>
        simp only [valueIsWord, List.all_cons, List.all_nil, Bool.and_true, ↓reduceIte,
          Option.map_eq_some_iff, List.map_cons, List.map_nil, valueWord, wordOpHOL, wordOp,
          Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at heval
        obtain ⟨_, h1, h2⟩ := heval
        refine ⟨bw, hb, ?_⟩
        rw [← h2, ← h1]; simp

theorem eval_add_const2 {σ : Type} (panSt : PanSemStateFiniteExact 64 σ) [DecidablePred panSt.memaddrs]
    (b : ExpHOL 64) (c1 c2 a : BitVec 64)
    (heval : panSt.evalHOLFinite (.op .add [b, .const c1, .const c2]) = some (.val (.word a))) :
    ∃ bw : BitVec 64, panSt.evalHOLFinite b = some (.val (.word bw)) ∧ a = bw + (c1 + c2) := by
  simp only [PanSemStateFiniteExact.evalHOLFinite, evalHOLExact, evalListHOLExact] at heval
  cases hb : evalHOLExact panSt.toExact b with
  | none => simp [hb] at heval
  | some vb =>
    simp only [hb] at heval
    cases vb with
    | rStruct _ | nStruct _ _ => simp [valueIsWord] at heval
    | val wl =>
      cases wl with
      | word bw =>
        simp only [valueIsWord, List.all_cons, List.all_nil, Bool.and_true, ↓reduceIte,
          Option.map_eq_some_iff, List.map_cons, List.map_nil, valueWord, wordOpHOL, wordOp,
          Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at heval
        obtain ⟨_, h1, h2⟩ := heval
        refine ⟨bw, hb, ?_⟩
        rw [← h2, ← h1]; simp

theorem eval_splitAddrImm {σ : Type} (L : ProgLayout) (env : LocalEnv)
    (panSt : PanSemStateFiniteExact 64 σ) [DecidablePred panSt.memaddrs]
    (addr : ExpHOL 64) (a : BitVec 64)
    (hwf : expWf L env addr = true)
    (heval : panSt.evalHOLFinite addr = some (.val (.word a))) :
    let (base, off) := splitAddrImm addr
    ∃ bw : BitVec 64,
      panSt.evalHOLFinite base = some (.val (.word bw)) ∧
      a = bw + off ∧
      expWf L env base = true ∧
      isImm12 off = true := by
  dsimp only
  unfold splitAddrImm
  split
  · rename_i b c
    split_ifs with h12
    · obtain ⟨bw, hbv, ha⟩ := eval_add_const1 panSt b c a heval
      simp only [expWf, expListWf, Bool.and_eq_true] at hwf
      exact ⟨bw, hbv, ha, hwf.1.1, h12⟩
    · exact ⟨a, heval, by simp, hwf, show isImm12 0 = true by decide⟩
  · rename_i b c1 c2
    dsimp only
    split_ifs with h12
    · obtain ⟨bw, hbv, ha⟩ := eval_add_const2 panSt b c1 c2 a heval
      simp only [expWf, expListWf, Bool.and_eq_true] at hwf
      exact ⟨bw, hbv, ha, hwf.1.1, h12⟩
    · exact ⟨a, heval, by simp, hwf, show isImm12 0 = true by decide⟩
  · exact ⟨a, heval, by simp, hwf, show isImm12 0 = true by decide⟩

/-! ## Load-word & load-byte suffix helpers -/

private theorem exec_word_load_one_suffix {σ : Type} {decls : List (DeclHOL 64)} {K : NatE}
    (hadm : (mkSubmission decls K).Admitted)
    {st : AsmState 64} {io : HolFfiState σ} {pc idx : Nat}
    {prog : List (HolAsm 64)} {bw off a w : BitVec 64}
    (hok : AsmOkBase (mkSubmission decls K) st)
    (hidx15 : idx ≤ 15)
    (hoffOk : isImm12 off = true)
    (haEq : a = bw + off)
    (hord : ordinaryDomain a)
    (hws : wordStoredAt st.mem a w)
    (hcode : CodeAt st.mem st.memDomain pc (prog ++ [.inst (.mem .load (scratchReg idx) (.addr (scratchReg idx) off))]))
    (hrange : PcExecRange pc (progBytesLen (prog ++ [.inst (.mem .load (scratchReg idx) (.addr (scratchReg idx) off))])))
    (hwp : WordPost decls K st io pc idx prog bw) :
    WordPost decls K st io pc idx (prog ++ [.inst (.mem .load (scratchReg idx) (.addr (scratchReg idx) off))]) w := by
  have hbLd : progBytesLen [.inst (.mem .load (scratchReg idx) (.addr (scratchReg idx) off))] = 4 := by
    rw [progBytesLen_cons, progBytesLen_nil, Nat.add_zero, instBytes_eq_four_mul]; rfl
  have hsLd : progStepsLen [.inst (.mem .load (scratchReg idx) (.addr (scratchReg idx) off))] = 1 := by
    rw [progStepsLen_cons, progStepsLen_nil, Nat.add_zero]; rfl
  rw [codeAt_append] at hcode; obtain ⟨_, hcLd⟩ := hcode
  unfold WordPost
  rw [progBytesLen_append, hbLd] at hrange ⊢
  rw [progStepsLen_append, hsLd]
  obtain ⟨st1, hrun1, hok1, hpc1, hmem1, hreg1, hregs1⟩ := hwp
  have hdom1 : st1.memDomain = st.memDomain := by rw [hok1.memDomain_eq, hok.memDomain_eq]
  have hdstOk : asmRegOkExact (scratchReg idx) riscvConfig = true := scratchReg_ok idx hidx15
  have haddrEq : st1.regs (scratchReg idx) + off = a := by rw [hreg1, haEq]
  have hordB := (ordinaryDomain_iff a).mp hord
  have hdomA : ∀ b : Nat, b < 8 → st1.memDomain (st1.regs (scratchReg idx) + off + BitVec.ofNat 64 b) := by
    intro b hb8
    rw [haddrEq, hok1.memDomain_eq]
    apply ordinaryByte_in_programDomain _ hadm
    unfold inOrdinaryBytes at hordB ⊢
    rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64)]
    have hlt64 : a.toNat + b < 2 ^ 64 := by
      simp only [heapEnd, stackStart, ramEnd, ramStart, ramSize, stackSize, globalsWords] at hordB; omega
    rw [Nat.mod_eq_of_lt hlt64]
    simp only [heapEnd, sourceBase, stackStart, ramEnd, ramStart, ramSize, stackSize, globalsWords] at hordB ⊢; omega
  have hrun2 := exec_load64 decls K st1 io (pc + progBytesLen prog) (scratchReg idx) (scratchReg idx) off w
    hok1 hpc1 (by rw [hmem1, hdom1]; exact hcLd)
    (pcExecRange_sub hrange (by omega) (by omega))
    hdstOk hdstOk (isImm12_addrOk off hoffOk)
    (by rw [haddrEq]; exact hordB.1) hdomA
    (by rw [hmem1, haddrEq]; exact hws)
  exact ⟨_, AsmRun.trans hrun1 hrun2,
    ⟨hok1.memDomain_eq, hok1.lr_eq, hok1.be_eq, hok1.align_eq, hok1.not_failed⟩,
    by simp [updPc, Nat.add_assoc],
    by simpa [updPc, updReg] using hmem1,
    by simp [updPc, updReg],
    fun r hr => by
      have hne : r ≠ scratchReg idx := by unfold scratchReg at hr ⊢; omega
      simp only [updPc, updReg, hne, ↓reduceIte]
      exact hregs1 r hr⟩

private theorem exec_word_loadByte_suffix {σ : Type} {decls : List (DeclHOL 64)} {K : NatE}
    (hadm : (mkSubmission decls K).Admitted)
    {st : AsmState 64} {io : HolFfiState σ} {pc idx : Nat}
    {prog : List (HolAsm 64)} {bw off a : BitVec 64} {byteU : BitVec 8}
    (hok : AsmOkBase (mkSubmission decls K) st)
    (hidx15 : idx ≤ 15)
    (hoffOk : isImm12 off = true)
    (haEq : a = bw + off)
    (hinOrd : inOrdinaryBytes a)
    (hvalEq : BitVec.setWidth 64 (st.mem a) = BitVec.ofNat 64 byteU.toNat)
    (hcode : CodeAt st.mem st.memDomain pc (prog ++ [.inst (.mem .load8 (scratchReg idx) (.addr (scratchReg idx) off))]))
    (hrange : PcExecRange pc (progBytesLen (prog ++ [.inst (.mem .load8 (scratchReg idx) (.addr (scratchReg idx) off))])))
    (hwp : WordPost decls K st io pc idx prog bw) :
    WordPost decls K st io pc idx (prog ++ [.inst (.mem .load8 (scratchReg idx) (.addr (scratchReg idx) off))])
      (BitVec.ofNat 64 byteU.toNat) := by
  have hbLd : progBytesLen [.inst (.mem .load8 (scratchReg idx) (.addr (scratchReg idx) off))] = 4 := by
    rw [progBytesLen_cons, progBytesLen_nil, Nat.add_zero, instBytes_eq_four_mul]; rfl
  have hsLd : progStepsLen [.inst (.mem .load8 (scratchReg idx) (.addr (scratchReg idx) off))] = 1 := by
    rw [progStepsLen_cons, progStepsLen_nil, Nat.add_zero]; rfl
  rw [codeAt_append] at hcode; obtain ⟨_, hcLd⟩ := hcode
  unfold WordPost
  rw [progBytesLen_append, hbLd] at hrange ⊢
  rw [progStepsLen_append, hsLd]
  obtain ⟨st1, hrun1, hok1, hpc1, hmem1, hreg1, hregs1⟩ := hwp
  have hdom1 : st1.memDomain = st.memDomain := by rw [hok1.memDomain_eq, hok.memDomain_eq]
  have hdstOk : asmRegOkExact (scratchReg idx) riscvConfig = true := scratchReg_ok idx hidx15
  have haddrEq : st1.regs (scratchReg idx) + off = a := by rw [hreg1, haEq]
  have hrun2 := exec_load8 decls K st1 io (pc + progBytesLen prog) (scratchReg idx) (scratchReg idx) off
    hok1 hpc1 (by rw [hmem1, hdom1]; exact hcLd)
    (pcExecRange_sub hrange (by omega) (by omega))
    hdstOk hdstOk (isImm12_byteOk off hoffOk)
    (by rw [haddrEq, hok1.memDomain_eq]; exact ordinaryByte_in_programDomain _ hadm a hinOrd)
  exact ⟨_, AsmRun.trans hrun1 hrun2,
    ⟨hok1.memDomain_eq, hok1.lr_eq, hok1.be_eq, hok1.align_eq, hok1.not_failed⟩,
    by simp [updPc, Nat.add_assoc],
    by simpa [updPc, updReg] using hmem1,
    by simp only [updPc, updReg, ↓reduceIte, hmem1, haddrEq, hvalEq],
    fun r hr => by
      have hne : r ≠ scratchReg idx := by unfold scratchReg at hr ⊢; omega
      simp only [updPc, updReg, hne, ↓reduceIte]
      exact hregs1 r hr⟩

private theorem exec_word_shift_reg_suffix {σ : Type} {decls : List (DeclHOL 64)} {K : NatE}
    {st st1 : AsmState 64} {io : HolFfiState σ} {pc idx : Nat}
    {sh : Shift} {p1 p2 : List (HolAsm 64)} {w1 w2 wRes : BitVec 64}
    (hok : AsmOkBase (mkSubmission decls K) st)
    (hidx14 : idx + 1 ≤ 15)
    (hw2Lt : w2.toNat < 64) (hwRes : wordShift sh w1 w2.toNat = wRes)
    (hcode : CodeAt st.mem st.memDomain pc
      (p1 ++ p2 ++ [.inst (.arith (.shift sh (scratchReg idx) (scratchReg idx) (.reg (scratchReg (idx + 1)))))]))
    (hrange : PcExecRange pc (progBytesLen
      (p1 ++ p2 ++ [.inst (.arith (.shift sh (scratchReg idx) (scratchReg idx) (.reg (scratchReg (idx + 1)))))])))
    (hrun1 : AsmRun (mkSubmission decls K) st io (progStepsLen p1) st1 io)
    (hok1 : AsmOkBase (mkSubmission decls K) st1)
    (hpc1 : st1.pc = BitVec.ofNat 64 (pc + progBytesLen p1))
    (hmem1 : st1.mem = st.mem)
    (hw1 : st1.regs (scratchReg idx) = w1)
    (hregs1 : ∀ r : Nat, r < scratchReg idx ∨ 21 ≤ r → st1.regs r = st.regs r)
    (hwp2 : WordPost decls K st1 io (pc + progBytesLen p1) (idx + 1) p2 w2) :
    WordPost decls K st io pc idx
      (p1 ++ p2 ++ [.inst (.arith (.shift sh (scratchReg idx) (scratchReg idx) (.reg (scratchReg (idx + 1)))))]) wRes := by
  have hbSh : progBytesLen [.inst (.arith (.shift sh (scratchReg idx) (scratchReg idx) (.reg (scratchReg (idx + 1)))))] =
      instBytes (.inst (.arith (.shift sh (scratchReg idx) (scratchReg idx) (.reg (scratchReg (idx + 1)))))) := by
    simp [progBytesLen, instBytes]
  have hsSh : progStepsLen [.inst (.arith (.shift sh (scratchReg idx) (scratchReg idx) (.reg (scratchReg (idx + 1)))))] =
      instSteps (.inst (.arith (.shift sh (scratchReg idx) (scratchReg idx) (.reg (scratchReg (idx + 1)))))) := by
    simp [progStepsLen]
  rw [codeAt_append, codeAt_append] at hcode; obtain ⟨⟨_, _⟩, hcSh⟩ := hcode
  unfold WordPost
  rw [progBytesLen_append, progBytesLen_append] at hrange ⊢
  rw [progStepsLen_append, progStepsLen_append]
  obtain ⟨st2, hrun2, hok2, hpc2, hmem2, hw2, hregs2⟩ := hwp2
  have hmem2' : st2.mem = st.mem := hmem2.trans hmem1
  have hdom2 : st2.memDomain = st.memDomain := by rw [hok2.memDomain_eq, hok.memDomain_eq]
  have hw1_2 : st2.regs (scratchReg idx) = w1 := by
    rw [hregs2 (scratchReg idx) (Or.inl (by unfold scratchReg; omega)), hw1]
  have hrun3 := exec_shift_reg decls K st2 io (pc + progBytesLen p1 + progBytesLen p2)
    sh (scratchReg idx) (scratchReg idx) (scratchReg (idx + 1)) hok2
    (by simpa [Nat.add_assoc] using hpc2)
    (by rw [hmem2', hdom2]; simpa [progBytesLen_append, Nat.add_assoc] using hcSh)
    (by rw [← hbSh]; exact pcExecRange_sub hrange (by omega) (by omega))
    (scratchReg_ok idx (by omega)) (scratchReg_ok idx (by omega)) (scratchReg_ok (idx + 1) hidx14)
    (by rw [hw2]; exact hw2Lt)
  rw [← hsSh] at hrun3
  exact ⟨_, AsmRun.trans (AsmRun.trans hrun1 hrun2) hrun3,
    ⟨hok2.memDomain_eq, hok2.lr_eq, hok2.be_eq, hok2.align_eq, hok2.not_failed⟩,
    by rw [← hbSh]; simp [updPc, Nat.add_assoc],
    by simpa [updPc, updReg] using hmem2',
    by simp [updPc, updReg, hw1_2, hw2, hwRes],
    fun r hr => by
      have hne : r ≠ scratchReg idx := by unfold scratchReg at hr ⊢; omega
      simp only [updPc, updReg, hne, ↓reduceIte]
      have hr2 : r < scratchReg (idx + 1) ∨ 21 ≤ r := by unfold scratchReg at hr ⊢; omega
      rw [hregs2 r hr2, hregs1 r hr]⟩

/-! ## Main Theorem: `compileWord_correct` -/

set_option maxHeartbeats 1200000 in
/-- **Main Register-Stack Single-Word Expression Soundness Theorem.**
Executes `compileWord L env idx e` in `≤ progStepsLen (compileWord L env idx e)` steps,
placing the unique flattened word `w` of `v` into `scratchReg idx`, with ZERO memory writes
and preserving all registers outside `[scratchReg idx, 20]`. -/
theorem compileWord_correct_aux {σ : Type} (L : ProgLayout) (decls : List (DeclHOL 64)) (K : NatE)
    (hadm : (mkSubmission decls K).Admitted)
    (env : LocalEnv) (fw aw ed : Nat)
    (panSt : PanSemStateFiniteExact 64 σ) [DecidablePred panSt.memaddrs] :
    ∀ (sz : Nat) (e : ExpHOL 64), sizeOf e ≤ sz →
    ∀ (st : AsmState 64) (pc idx : Nat) (v : ValueHOL 64),
      StateRel L decls K env fw aw ed panSt st →
      st.pc = BitVec.ofNat 64 pc →
      canCompileWord env idx e = true →
      expWf L env e = true →
      panSt.evalHOLFinite e = some v →
      CodeAt st.mem st.memDomain pc (compileWord L env idx e) →
      PcExecRange pc (progBytesLen (compileWord L env idx e)) →
      ∃ w : BitVec 64, flattenWords v = [w] ∧
        WordPost decls K st panSt.ffi pc idx (compileWord L env idx e) w := by
  intro sz
  induction sz using Nat.strongRecOn with
  | ind sz ih =>
    intro e hsz st pc idx v hrel hpc hcan hwf heval hcode hrange
    have hidx15 : idx ≤ 15 := canCompileWord_idx_le hcan
    have hdstOk : asmRegOkExact (scratchReg idx) riscvConfig = true := scratchReg_ok idx hidx15
    cases e with
    | const w =>
      simp only [PanSemStateFiniteExact.evalHOLFinite, evalHOLExact, Option.some.injEq] at heval
      subst heval
      refine ⟨w, rfl, ?_⟩
      simp only [compileWord] at hcode hrange ⊢
      have hb : progBytesLen [.inst (.const (scratchReg idx) w)] =
          instBytes (.inst (.const (scratchReg idx) w)) := by simp [progBytesLen, instBytes]
      have hs : progStepsLen [.inst (.const (scratchReg idx) w)] =
          instSteps (.inst (.const (scratchReg idx) w)) := by simp [progStepsLen, instSteps]
      unfold WordPost
      rw [hb] at hrange ⊢; rw [hs]
      have hrun := exec_const decls K st panSt.ffi pc (scratchReg idx) w hrel.okBase hpc hcode hrange hdstOk
      exact ⟨_, hrun,
        ⟨hrel.okBase.memDomain_eq, hrel.okBase.lr_eq, hrel.okBase.be_eq, hrel.okBase.align_eq, hrel.okBase.not_failed⟩,
        rfl, rfl, by simp [updPc, updReg],
        fun r hr => by
          have hne : r ≠ scratchReg idx := by unfold scratchReg at hr ⊢; omega
          simp [updPc, updReg, hne]⟩
    | topAddr =>
      simp only [PanSemStateFiniteExact.evalHOLFinite, evalHOLExact, PanSemStateFiniteExact.toExact,
        hrel.declsOk.2.2.2.2.2.1, Option.some.injEq] at heval
      subst heval
      refine ⟨BitVec.ofNat 64 heapEnd, rfl, ?_⟩
      simp only [compileWord] at hcode hrange ⊢
      have hb : progBytesLen [.inst (.const (scratchReg idx) (BitVec.ofNat 64 heapEnd))] =
          instBytes (.inst (.const (scratchReg idx) (BitVec.ofNat 64 heapEnd))) := by simp [progBytesLen, instBytes]
      have hs : progStepsLen [.inst (.const (scratchReg idx) (BitVec.ofNat 64 heapEnd))] =
          instSteps (.inst (.const (scratchReg idx) (BitVec.ofNat 64 heapEnd))) := by simp [progStepsLen, instSteps]
      unfold WordPost
      rw [hb] at hrange ⊢; rw [hs]
      have hrun := exec_const decls K st panSt.ffi pc (scratchReg idx) (BitVec.ofNat 64 heapEnd) hrel.okBase hpc hcode hrange hdstOk
      exact ⟨_, hrun,
        ⟨hrel.okBase.memDomain_eq, hrel.okBase.lr_eq, hrel.okBase.be_eq, hrel.okBase.align_eq, hrel.okBase.not_failed⟩,
        rfl, rfl, by simp [updPc, updReg],
        fun r hr => by
          have hne : r ≠ scratchReg idx := by unfold scratchReg at hr ⊢; omega
          simp [updPc, updReg, hne]⟩
    | bytesInWord =>
      simp only [PanSemStateFiniteExact.evalHOLFinite, evalHOLExact, Option.some.injEq] at heval
      subst heval
      refine ⟨8, rfl, ?_⟩
      simp only [compileWord] at hcode hrange ⊢
      have hb : progBytesLen [.inst (.const (scratchReg idx) 8)] =
          instBytes (.inst (.const (scratchReg idx) 8)) := by simp [progBytesLen, instBytes]
      have hs : progStepsLen [.inst (.const (scratchReg idx) 8)] =
          instSteps (.inst (.const (scratchReg idx) 8)) := by simp [progStepsLen, instSteps]
      unfold WordPost
      rw [hb] at hrange ⊢; rw [hs]
      have hrun := exec_const decls K st panSt.ffi pc (scratchReg idx) 8 hrel.okBase hpc hcode hrange hdstOk
      exact ⟨_, hrun,
        ⟨hrel.okBase.memDomain_eq, hrel.okBase.lr_eq, hrel.okBase.be_eq, hrel.okBase.align_eq, hrel.okBase.not_failed⟩,
        rfl, rfl, by simp [updPc, updReg],
        fun r hr => by
          have hne : r ≠ scratchReg idx := by unfold scratchReg at hr ⊢; omega
          simp [updPc, updReg, hne]⟩
    | baseAddr =>
      simp only [PanSemStateFiniteExact.evalHOLFinite, evalHOLExact, PanSemStateFiniteExact.toExact,
        hrel.declsOk.2.2.2.2.1, Option.some.injEq] at heval
      subst heval
      refine ⟨BitVec.ofNat 64 sourceBase, rfl, ?_⟩
      simp only [compileWord] at hcode hrange ⊢
      have hb : progBytesLen [.inst (.arith (.binop .or (scratchReg idx) R_BASE (.reg R_BASE)))] = 4 := by
        rw [progBytesLen_cons, progBytesLen_nil, Nat.add_zero, instBytes_eq_four_mul]; rfl
      have hs : progStepsLen [.inst (.arith (.binop .or (scratchReg idx) R_BASE (.reg R_BASE)))] = 1 := by
        rw [progStepsLen_cons, progStepsLen_nil, Nat.add_zero]; rfl
      unfold WordPost
      rw [hb] at hrange ⊢; rw [hs]
      have hrun := exec_binop_reg decls K st panSt.ffi pc .or (scratchReg idx) R_BASE R_BASE
        hrel.okBase hpc hcode hrange hdstOk (by decide) (by decide)
      refine ⟨_, hrun,
        ⟨hrel.okBase.memDomain_eq, hrel.okBase.lr_eq, hrel.okBase.be_eq, hrel.okBase.align_eq, hrel.okBase.not_failed⟩,
        rfl, rfl, ?_, fun r hr => by
          have hne : r ≠ scratchReg idx := by unfold scratchReg at hr ⊢; omega
          simp [updPc, binopUpd, updReg, hne]⟩
      simp [updPc, binopUpd, updReg, hrel.regBase]
    | var vk x =>
      cases vk with
      | «local» =>
        simp only [canCompileWord, Bool.and_eq_true] at hcan
        cases hlu : env.lookup x with
        | none => simp [hlu] at hcan
        | some slot =>
          simp only [hlu] at hcan
          have hsh1 : slot.shape = .one := by cases hs : slot.shape <;> simp [hs, isOneShape] at hcan; rfl
          simp only [PanSemStateFiniteExact.evalHOLFinite, evalHOLExact] at heval
          obtain ⟨v', hv', hsh0, hws⟩ := hrel.locals.2.2 x slot hlu
          have hvEq : v' = v := by
            rw [hv', Option.some.injEq] at heval; exact heval
          subst hvEq
          have hflat : (flattenWords v').length = 1 := by
            have h1 := flattenWords_length_eq_shapeWords v' (by rw [hsh0, hsh1]; rfl)
            rw [hsh0, hsh1, shapeWords] at h1; exact h1
          cases hfw : flattenWords v' with
          | nil => rw [hfw] at hflat; simp at hflat
          | cons w tail =>
            rw [hfw] at hflat hws
            have htail : tail = [] := by cases tail with | nil => rfl | cons _ _ => simp at hflat
            subst htail
            refine ⟨w, rfl, ?_⟩
            simp only [compileWord, hlu] at hcode hrange ⊢
            have hb : progBytesLen [.inst (.mem .load (scratchReg idx) (.addr R_FP (BitVec.ofInt 64 slot.fpOffset)))] = 4 := by
              rw [progBytesLen_cons, progBytesLen_nil, Nat.add_zero, instBytes_eq_four_mul]; rfl
            have hs : progStepsLen [.inst (.mem .load (scratchReg idx) (.addr R_FP (BitVec.ofInt 64 slot.fpOffset)))] = 1 := by
              rw [progStepsLen_cons, progStepsLen_nil, Nat.add_zero]; rfl
            unfold WordPost
            rw [hb] at hrange ⊢; rw [hs]
            have hslotIn := hrel.locals.1 slot (List.mem_of_find?_eq_some hlu)
            obtain ⟨hoffOk, hbounds, hmod8⟩ := hslotIn.2 0 (by rw [hsh1, shapeWords]; omega)
            simp only [Int.ofNat_zero, mul_zero, sub_zero] at hoffOk hbounds hmod8
            have hws0 : wordStoredAt st.mem (st.regs R_FP + BitVec.ofInt 64 slot.fpOffset) w := by
              have h0 := hws 0 (by simp)
              simpa using h0
            have haddrB : (st.regs R_FP + BitVec.ofInt 64 slot.fpOffset).toNat % 8 = 0 ∧
                stackStart ≤ (st.regs R_FP + BitVec.ofInt 64 slot.fpOffset).toNat ∧
                (st.regs R_FP + BitVec.ofInt 64 slot.fpOffset).toNat + 8 ≤ ramEnd := by
              have hfpB := hrel.fpBounds
              have hfpA := hrel.fpAligned
              rcases hbounds with ⟨hlo, hhi⟩ | ⟨hlo, hhi⟩
              · have hbv : BitVec.ofInt 64 slot.fpOffset = -BitVec.ofNat 64 (-slot.fpOffset).toNat := by
                  have hpos : slot.fpOffset = -((-slot.fpOffset).toNat : Int) := by omega
                  conv_lhs => rw [hpos, BitVec.ofInt_neg, BitVec.ofInt_natCast]
                rw [hbv, ← BitVec.sub_eq_add_neg]
                have hle : (-slot.fpOffset).toNat ≤ (st.regs R_FP).toNat := by
                  simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hfpB; omega
                have hlt64 : (-slot.fpOffset).toNat < 2 ^ 64 := by have := (st.regs R_FP).isLt; omega
                rw [BitVec.toNat_sub_of_le (by simp [BitVec.le_def, BitVec.toNat_ofNat]; omega),
                  BitVec.toNat_ofNat, Nat.mod_eq_of_lt hlt64]; omega
              · have hbv : BitVec.ofInt 64 slot.fpOffset = BitVec.ofNat 64 slot.fpOffset.toNat := by
                  apply BitVec.eq_of_toNat_eq; simp [BitVec.toNat_ofInt, BitVec.toNat_ofNat]; omega
                rw [hbv, BitVec.toNat_add, BitVec.toNat_ofNat]
                have hlt64 : slot.fpOffset.toNat < 2 ^ 64 := by
                  simp only [ramEnd, ramStart, ramSize] at hfpB; omega
                have hsum : (st.regs R_FP).toNat + slot.fpOffset.toNat < 2 ^ 64 := by
                  simp only [ramEnd, ramStart, ramSize] at hfpB; omega
                rw [Nat.mod_eq_of_lt hlt64, Nat.mod_eq_of_lt hsum]; omega
            have hdom0 : ∀ b : Nat, b < 8 → st.memDomain (st.regs R_FP + BitVec.ofInt 64 slot.fpOffset + BitVec.ofNat 64 b) := by
              intro b hb8
              rw [hrel.okBase.memDomain_eq]
              apply stackByte_in_programDomain _ hadm
              unfold inStackBytes
              rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64)]
              have hlt64 : (st.regs R_FP + BitVec.ofInt 64 slot.fpOffset).toNat + b < 2 ^ 64 := by
                simp only [ramEnd, ramStart, ramSize] at haddrB; omega
              rw [Nat.mod_eq_of_lt hlt64]; omega
            have hrun := exec_load64 decls K st panSt.ffi pc (scratchReg idx) R_FP (BitVec.ofInt 64 slot.fpOffset) w
              hrel.okBase hpc hcode hrange hdstOk (by decide) hoffOk haddrB.1 hdom0 hws0
            exact ⟨_, hrun,
              ⟨hrel.okBase.memDomain_eq, hrel.okBase.lr_eq, hrel.okBase.be_eq, hrel.okBase.align_eq, hrel.okBase.not_failed⟩,
              rfl, rfl, by simp [updPc, updReg],
              fun r hr => by
                have hne : r ≠ scratchReg idx := by unfold scratchReg at hr ⊢; omega
                simp [updPc, updReg, hne]⟩
      | global =>
        simp only [expWf] at hwf
        cases hgi : L.globalIdx x with
        | none => simp [hgi] at hwf
        | some gi =>
          have hget : L.globals[gi]? = some x := listIdxOf_getElem?_w hgi
          obtain ⟨w, hlk, hws⟩ := hrel.globs.2.2 gi x hget
          simp only [PanSemStateFiniteExact.evalHOLFinite, evalHOLExact] at heval
          have hvEq : v = .val (.word w) := by
            rw [hlk, Option.some.injEq] at heval; exact heval.symm
          subst hvEq
          refine ⟨w, rfl, ?_⟩
          simp only [compileWord, hgi] at hcode hrange ⊢
          have hb : progBytesLen [.inst (.mem .load (scratchReg idx) (.addr R_GP (BitVec.ofNat 64 (8 * gi))))] = 4 := by
            rw [progBytesLen_cons, progBytesLen_nil, Nat.add_zero, instBytes_eq_four_mul]; rfl
          have hs : progStepsLen [.inst (.mem .load (scratchReg idx) (.addr R_GP (BitVec.ofNat 64 (8 * gi))))] = 1 := by
            rw [progStepsLen_cons, progStepsLen_nil, Nat.add_zero]; rfl
          unfold WordPost
          rw [hb] at hrange ⊢; rw [hs]
          have hgiLt : gi < globalsWords := by have := (List.getElem?_eq_some_iff.mp hget).1; have := hrel.globs.1; omega
          have hoffOk := globalOffset_ok_w gi hgiLt
          have haddr : st.regs R_GP + BitVec.ofNat 64 (8 * gi) = BitVec.ofNat 64 (heapEnd + 8 * gi) := by
            rw [hrel.regGp, ← BitVec.ofNat_add]
          have halign : (st.regs R_GP + BitVec.ofNat 64 (8 * gi)).toNat % 8 = 0 := by
            rw [haddr, BitVec.toNat_ofNat]
            simp only [heapEnd, stackStart, ramEnd, ramStart, ramSize, stackSize, globalsWords] at hgiLt ⊢
            rw [Nat.mod_eq_of_lt (by omega : _ < 2 ^ 64)]; omega
          have hwsGp : wordStoredAt st.mem (st.regs R_GP + BitVec.ofNat 64 (8 * gi)) w := by
            rw [haddr]; exact hws
          have hdom0 : ∀ b : Nat, b < 8 → st.memDomain (st.regs R_GP + BitVec.ofNat 64 (8 * gi) + BitVec.ofNat 64 b) := by
            intro b hb8
            rw [haddr, hrel.okBase.memDomain_eq]
            apply globalByte_in_programDomain _ hadm
            unfold inGlobalsBytes
            rw [← BitVec.ofNat_add, BitVec.toNat_ofNat]
            simp only [heapEnd, stackStart, ramEnd, ramStart, ramSize, stackSize, globalsWords] at hgiLt ⊢
            rw [Nat.mod_eq_of_lt (by omega : _ < 2 ^ 64)]; omega
          have hrun := exec_load64 decls K st panSt.ffi pc (scratchReg idx) R_GP (BitVec.ofNat 64 (8 * gi)) w
            hrel.okBase hpc hcode hrange hdstOk (by decide) hoffOk halign hdom0 hwsGp
          exact ⟨_, hrun,
            ⟨hrel.okBase.memDomain_eq, hrel.okBase.lr_eq, hrel.okBase.be_eq, hrel.okBase.align_eq, hrel.okBase.not_failed⟩,
            rfl, rfl, by simp [updPc, updReg],
            fun r hr => by
              have hne : r ≠ scratchReg idx := by unfold scratchReg at hr ⊢; omega
              simp [updPc, updReg, hne]⟩
    | rfield fidx eInner =>
      cases eInner with
      | var vk x =>
        cases vk with
        | global => simp [canCompileWord] at hcan
        | «local» =>
          simp only [canCompileWord, Bool.and_eq_true] at hcan
          cases hlu : env.lookup x with
          | none => simp [hlu] at hcan
          | some slot =>
            simp only [hlu] at hcan
            cases hsh : slot.shape with
            | one | named _ => simp [hsh] at hcan
            | comb shs =>
              simp only [hsh] at hcan
              cases hfo : fieldWordOffset shs fidx with
              | none => simp [hfo] at hcan
              | some pair =>
                rcases pair with ⟨woff, fsh⟩
                simp only [hfo] at hcan
                cases hfsh : fsh with
                | comb _ | named _ => simp [hfsh] at hcan
                | one =>
                  subst hfsh
                  obtain ⟨v0, hv0, hsh0, hws0⟩ := hrel.locals.2.2 x slot hlu
                  have hslotIn := hrel.locals.1 slot (List.mem_of_find?_eq_some hlu)
                  rw [hsh] at hsh0
                  have hflat_shs : ∀ s ∈ shs, isFlatShape s = true := by
                    have hf1 := hslotIn.1
                    rw [hsh, isFlatShape_comb, List.all_eq_true] at hf1; exact hf1
                  simp only [PanSemStateFiniteExact.evalHOLFinite, evalHOLExact,
                    PanSemStateFiniteExact.toExact, hv0] at heval
                  cases v0 with
                  | val _ | nStruct _ _ => simp at heval
                  | rStruct vs =>
                    simp only [shapeOfHOLExact, ShapeHOL.comb.injEq] at hsh0
                    obtain ⟨hsh_v, hget_v⟩ := fieldWordOffset_flatten_getElem? hflat_shs hsh0 heval hfo
                    have hlen_v : (flattenWords v).length = 1 := by
                      rw [flattenWords_length_eq_shapeWords v (by rw [hsh_v]; rfl), hsh_v, shapeWords]
                    have hlen_vs : (flattenWords (.rStruct vs)).length = shapeWords (.comb shs) := by
                      rw [flattenWords_length_eq_shapeWords (.rStruct vs)
                        (by simp only [shapeOfHOLExact, hsh0, isFlatShape_comb, List.all_eq_true]; exact hflat_shs)]
                      simp [shapeOfHOLExact, hsh0]
                    have hwoff_le : woff + 1 ≤ shapeWords (.comb shs) := by
                      simpa [shapeWords] using fieldWordOffset_le_w shs fidx woff .one hfo
                    cases hfw : flattenWords v with
                    | nil => rw [hfw] at hlen_v; simp at hlen_v
                    | cons w tail =>
                      have htail : tail = [] := by
                        rw [hfw] at hlen_v; cases tail with | nil => rfl | cons _ _ => simp at hlen_v
                      subst htail
                      refine ⟨w, rfl, ?_⟩
                      simp only [compileWord, hlu, hsh, hfo] at hcode hrange ⊢
                      set delta : Int := slot.fpOffset - 8 * (woff : Int)
                      have hb : progBytesLen [.inst (.mem .load (scratchReg idx) (.addr R_FP (BitVec.ofInt 64 delta)))] = 4 := by
                        rw [progBytesLen_cons, progBytesLen_nil, Nat.add_zero, instBytes_eq_four_mul]; rfl
                      have hs : progStepsLen [.inst (.mem .load (scratchReg idx) (.addr R_FP (BitVec.ofInt 64 delta)))] = 1 := by
                        rw [progStepsLen_cons, progStepsLen_nil, Nat.add_zero]; rfl
                      unfold WordPost
                      rw [hb] at hrange ⊢; rw [hs]
                      obtain ⟨hoffOk, hbounds, hmod8⟩ := hslotIn.2 woff (by rw [hsh]; omega)
                      have hval_eq : (flattenWords (.rStruct vs))[woff]'(by omega) = w := by
                        have hget0 := hget_v 0 (by rw [hfw]; simp)
                        have h1 : (flattenWordsList vs)[woff + 0]? = some ((flattenWords (.rStruct vs))[woff]'(by omega)) := by
                          simpa [flattenWords] using List.getElem?_eq_getElem (by omega : woff < (flattenWords (.rStruct vs)).length)
                        have h2 : (flattenWords v)[0]? = some w := by simp [hfw]
                        rw [h1, h2] at hget0; exact Option.some.inj hget0
                      have hws_w : wordStoredAt st.mem (st.regs R_FP + BitVec.ofInt 64 delta) w := by
                        have haddr_eq : st.regs R_FP + BitVec.ofInt 64 delta =
                            st.regs R_FP + BitVec.ofInt 64 slot.fpOffset - BitVec.ofNat 64 (8 * woff) := by
                          simp only [delta]; bv_omega
                        rw [haddr_eq, ← hval_eq]
                        exact hws0 woff (by omega)
                      have haddrB : (st.regs R_FP + BitVec.ofInt 64 delta).toNat % 8 = 0 ∧
                          stackStart ≤ (st.regs R_FP + BitVec.ofInt 64 delta).toNat ∧
                          (st.regs R_FP + BitVec.ofInt 64 delta).toNat + 8 ≤ ramEnd := by
                        have hfpB := hrel.fpBounds
                        have hfpA := hrel.fpAligned
                        rcases hbounds with ⟨hlo, hhi⟩ | ⟨hlo, hhi⟩
                        · have hbv : BitVec.ofInt 64 delta = -BitVec.ofNat 64 (-delta).toNat := by
                            have hpos : delta = -((-delta).toNat : Int) := by omega
                            conv_lhs => rw [hpos, BitVec.ofInt_neg, BitVec.ofInt_natCast]
                          rw [hbv, ← BitVec.sub_eq_add_neg]
                          have hle : (-delta).toNat ≤ (st.regs R_FP).toNat := by
                            simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hfpB; omega
                          have hlt64 : (-delta).toNat < 2 ^ 64 := by have := (st.regs R_FP).isLt; omega
                          rw [BitVec.toNat_sub_of_le (by simp [BitVec.le_def, BitVec.toNat_ofNat]; omega),
                            BitVec.toNat_ofNat, Nat.mod_eq_of_lt hlt64]; omega
                        · have hbv : BitVec.ofInt 64 delta = BitVec.ofNat 64 delta.toNat := by
                            apply BitVec.eq_of_toNat_eq; simp [BitVec.toNat_ofInt, BitVec.toNat_ofNat]; omega
                          rw [hbv, BitVec.toNat_add, BitVec.toNat_ofNat]
                          have hlt64 : delta.toNat < 2 ^ 64 := by
                            simp only [ramEnd, ramStart, ramSize] at hfpB; omega
                          have hsum : (st.regs R_FP).toNat + delta.toNat < 2 ^ 64 := by
                            simp only [ramEnd, ramStart, ramSize] at hfpB; omega
                          rw [Nat.mod_eq_of_lt hlt64, Nat.mod_eq_of_lt hsum]; omega
                      have hdom0 : ∀ b : Nat, b < 8 → st.memDomain (st.regs R_FP + BitVec.ofInt 64 delta + BitVec.ofNat 64 b) := by
                        intro b hb8
                        rw [hrel.okBase.memDomain_eq]
                        apply stackByte_in_programDomain _ hadm
                        unfold inStackBytes
                        rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64)]
                        have hlt64 : (st.regs R_FP + BitVec.ofInt 64 delta).toNat + b < 2 ^ 64 := by
                          simp only [ramEnd, ramStart, ramSize] at haddrB; omega
                        rw [Nat.mod_eq_of_lt hlt64]; omega
                      have hrun := exec_load64 decls K st panSt.ffi pc (scratchReg idx) R_FP (BitVec.ofInt 64 delta) w
                        hrel.okBase hpc hcode hrange hdstOk (by decide) hoffOk haddrB.1 hdom0 hws_w
                      exact ⟨_, hrun,
                        ⟨hrel.okBase.memDomain_eq, hrel.okBase.lr_eq, hrel.okBase.be_eq, hrel.okBase.align_eq, hrel.okBase.not_failed⟩,
                        rfl, rfl, by simp [updPc, updReg],
                        fun r hr => by
                          have hne : r ≠ scratchReg idx := by unfold scratchReg at hr ⊢; omega
                          simp [updPc, updReg, hne]⟩
      | _ => simp [canCompileWord] at hcan
    | load sh addr =>
      cases sh with
      | comb _ | named _ => simp [canCompileWord] at hcan
      | one =>
        simp only [expWf, Bool.and_eq_true, decide_eq_true_eq] at hwf
        obtain ⟨_, hwfAddr⟩ := hwf
        simp only [PanSemStateFiniteExact.evalHOLFinite, evalHOLExact, PanSemStateFiniteExact.toExact] at heval
        split_ifs at heval with hwfSh
        cases ha : evalHOLExact panSt.toExact addr with
        | none => simp [ha] at heval
        | some av =>
          cases av with
          | rStruct _ | nStruct _ _ => simp [ha] at heval
          | val wl =>
            cases wl with
            | word a =>
              simp only [ha] at heval
              have hst_str : panSt.structs = [] := hrel.declsOk.1
              have hst_mem : panSt.memaddrs = ordinaryDomain := hrel.declsOk.2.1
              rw [hst_str] at heval
              letI : DecidablePred ordinaryDomain := hst_mem ▸ ‹DecidablePred panSt.memaddrs›
              have hload : memLoadHOLExact .one a ordinaryDomain panSt.memory [] = some v := by
                have hgen : ∀ (P : BitVec 64 → Prop) (hP : panSt.memaddrs = P) (d : DecidablePred panSt.memaddrs),
                    @memLoadHOLExact 64 _ .one a panSt.memaddrs d panSt.memory [] = some v →
                    @memLoadHOLExact 64 _ .one a P (hP ▸ d) panSt.memory [] = some v := by
                  intro P hP d h; cases hP; exact h
                exact hgen ordinaryDomain hst_mem _ heval
              obtain ⟨hshv, hdoms, hwordsUp⟩ := memLoad_flat_wordsStoredUp hrel.ordMem rfl hload
              have hlen_v : (flattenWords v).length = 1 := by
                rw [flattenWords_length_eq_shapeWords v (by rw [hshv]; rfl), hshv, shapeWords]
              cases hfw : flattenWords v with
              | nil => rw [hfw] at hlen_v; simp at hlen_v
              | cons w tail =>
                have htail : tail = [] := by
                  rw [hfw] at hlen_v; cases tail with | nil => rfl | cons _ _ => simp at hlen_v
                subst htail
                have hordA : ordinaryDomain a := by simpa using hdoms 0 (by decide)
                have hwsA : wordStoredAt st.mem a w := by
                  have h0 := hwordsUp 0 (by rw [hfw]; simp)
                  simpa [hfw] using h0
                refine ⟨w, rfl, ?_⟩
                -- Helper for the fallback `(addr, 0)` case:
                have hfallback : canCompileWord env idx addr = true →
                    CodeAt st.mem st.memDomain pc (compileWord L env idx addr ++ [.inst (.mem .load (scratchReg idx) (.addr (scratchReg idx) 0))]) →
                    PcExecRange pc (progBytesLen (compileWord L env idx addr ++ [.inst (.mem .load (scratchReg idx) (.addr (scratchReg idx) 0))])) →
                    WordPost decls K st panSt.ffi pc idx (compileWord L env idx addr ++ [.inst (.mem .load (scratchReg idx) (.addr (scratchReg idx) 0))]) w := by
                  intro hcanA hcodeA hrangeA
                  rw [codeAt_append] at hcodeA
                  rw [progBytesLen_append] at hrangeA
                  have hszA : sizeOf addr < sz := by simp only [ExpHOL.load.sizeOf_spec] at hsz; omega
                  obtain ⟨wA, hfwA, hwpA⟩ := ih (sizeOf addr) hszA addr (Nat.le_refl _) st pc idx (.val (.word a))
                    hrel hpc hcanA hwfAddr ha hcodeA.1 (pcExecRange_sub hrangeA (Nat.le_refl _) (by omega))
                  have hwAEq : wA = a := by simp [flattenWords] at hfwA; exact hfwA.symm
                  subst hwAEq
                  exact exec_word_load_one_suffix hadm hrel.okBase hidx15 (by decide) (by bv_omega) hordA hwsA
                    (codeAt_append.mpr hcodeA) (by rw [progBytesLen_append]; exact hrangeA) hwpA
                unfold canCompileWord at hcan
                unfold compileWord at hcode hrange ⊢
                match addr with
                | .op .add [b, .const c] =>
                  dsimp only at hcan hcode hrange ⊢
                  split_ifs at hcan hcode hrange ⊢ with h12
                  · obtain ⟨bw, hbv, haEq⟩ := eval_add_const1 panSt b c a ha
                    simp only [expWf, expListWf, Bool.and_eq_true] at hwfAddr
                    rw [codeAt_append] at hcode
                    rw [progBytesLen_append] at hrange
                    have hszB : sizeOf b < sz := by simp only [ExpHOL.load.sizeOf_spec, ExpHOL.op.sizeOf_spec, List.cons.sizeOf_spec] at hsz; omega
                    obtain ⟨wB, hfwB, hwpB⟩ := ih (sizeOf b) hszB b (Nat.le_refl _) st pc idx (.val (.word bw))
                      hrel hpc hcan hwfAddr.1.1 hbv hcode.1 (pcExecRange_sub hrange (Nat.le_refl _) (by omega))
                    have hwBEq : wB = bw := by simp [flattenWords] at hfwB; exact hfwB.symm
                    subst hwBEq
                    exact exec_word_load_one_suffix hadm hrel.okBase hidx15 h12 haEq hordA hwsA
                      (codeAt_append.mpr hcode) (by rw [progBytesLen_append]; exact hrange) hwpB
                  · exact hfallback hcan hcode hrange
                | .op .add [b, .const c1, .const c2] =>
                  dsimp only at hcan hcode hrange ⊢
                  split_ifs at hcan hcode hrange ⊢ with h12
                  · obtain ⟨bw, hbv, haEq⟩ := eval_add_const2 panSt b c1 c2 a ha
                    simp only [expWf, expListWf, Bool.and_eq_true] at hwfAddr
                    rw [codeAt_append] at hcode
                    rw [progBytesLen_append] at hrange
                    have hszB : sizeOf b < sz := by simp only [ExpHOL.load.sizeOf_spec, ExpHOL.op.sizeOf_spec, List.cons.sizeOf_spec] at hsz; omega
                    obtain ⟨wB, hfwB, hwpB⟩ := ih (sizeOf b) hszB b (Nat.le_refl _) st pc idx (.val (.word bw))
                      hrel hpc hcan hwfAddr.1.1 hbv hcode.1 (pcExecRange_sub hrange (Nat.le_refl _) (by omega))
                    have hwBEq : wB = bw := by simp [flattenWords] at hfwB; exact hfwB.symm
                    subst hwBEq
                    exact exec_word_load_one_suffix hadm hrel.okBase hidx15 h12 haEq hordA hwsA
                      (codeAt_append.mpr hcode) (by rw [progBytesLen_append]; exact hrange) hwpB
                  · exact hfallback hcan hcode hrange
                | .const _ | .var _ _ | .rstruct _ | .rfield _ _ | .nstruct _ _ | .nfield _ _
                | .load _ _ | .load32 _ | .loadByte _ | .panop _ _ | .cmp _ _ _ | .shift _ _ _
                | .baseAddr | .topAddr | .bytesInWord
                | .op .sub _ | .op .and _ | .op .or _ | .op .xor _
                | .op .add [] | .op .add [_]
                | .op .add [_, .var _ _] | .op .add [_, .rstruct _] | .op .add [_, .rfield _ _]
                | .op .add [_, .nstruct _ _] | .op .add [_, .nfield _ _] | .op .add [_, .load _ _]
                | .op .add [_, .load32 _] | .op .add [_, .loadByte _] | .op .add [_, .op _ _]
                | .op .add [_, .panop _ _] | .op .add [_, .cmp _ _ _] | .op .add [_, .shift _ _ _]
                | .op .add [_, .baseAddr] | .op .add [_, .topAddr] | .op .add [_, .bytesInWord]
                | .op .add [_, .const _, .var _ _] | .op .add [_, .const _, .rstruct _]
                | .op .add [_, .const _, .rfield _ _] | .op .add [_, .const _, .nstruct _ _]
                | .op .add [_, .const _, .nfield _ _] | .op .add [_, .const _, .load _ _]
                | .op .add [_, .const _, .load32 _] | .op .add [_, .const _, .loadByte _]
                | .op .add [_, .const _, .op _ _] | .op .add [_, .const _, .panop _ _]
                | .op .add [_, .const _, .cmp _ _ _] | .op .add [_, .const _, .shift _ _ _]
                | .op .add [_, .const _, .baseAddr] | .op .add [_, .const _, .topAddr]
                | .op .add [_, .const _, .bytesInWord]
                | .op .add [_, .var _ _, _] | .op .add [_, .rstruct _, _]
                | .op .add [_, .rfield _ _, _] | .op .add [_, .nstruct _ _, _]
                | .op .add [_, .nfield _ _, _] | .op .add [_, .load _ _, _]
                | .op .add [_, .load32 _, _] | .op .add [_, .loadByte _, _]
                | .op .add [_, .op _ _, _] | .op .add [_, .panop _ _, _]
                | .op .add [_, .cmp _ _ _, _] | .op .add [_, .shift _ _ _, _]
                | .op .add [_, .baseAddr, _] | .op .add [_, .topAddr, _]
                | .op .add [_, .bytesInWord, _]
                | .op .add (_ :: _ :: _ :: _ :: _) =>
                  simp only at hcan hcode hrange ⊢
                  exact hfallback hcan hcode hrange
    | loadByte addr =>
      simp only [expWf] at hwf
      simp only [PanSemStateFiniteExact.evalHOLFinite, evalHOLExact, PanSemStateFiniteExact.toExact] at heval
      cases ha : evalHOLExact panSt.toExact addr with
      | none => simp [ha] at heval
      | some av =>
        cases av with
        | rStruct _ | nStruct _ _ => simp [ha] at heval
        | val wl =>
          cases wl with
          | word a =>
            simp only [ha, Option.map_eq_some_iff] at heval
            obtain ⟨byteU, hbyte, rfl⟩ := heval
            have hst_mem : panSt.memaddrs = ordinaryDomain := hrel.declsOk.2.1
            have hst_be : panSt.be = false := hrel.declsOk.2.2.2.1
            rw [hst_be] at hbyte
            unfold panMemLoadByteHOL at hbyte
            cases hcell : panSt.memory (panByteAlignHOL a) with
            | word w =>
              have hproj : (panSt.memory (panByteAlignHOL a)).1 = w := by rw [hcell]
              change (if panSt.memaddrs (panByteAlignHOL a) then
                  some (panGetByteHOL a (panSt.memory (panByteAlignHOL a)).1 false) else none) = some byteU at hbyte
              rw [hproj] at hbyte
              split_ifs at hbyte with hdomA
              simp only [Option.some.injEq] at hbyte
              have hdomOrd : ordinaryDomain (panByteAlignHOL a) := hst_mem ▸ hdomA
              have hinOrd : inOrdinaryBytes a := (ordinaryDomain_byteAlign_iff a).mp hdomOrd
              have hw_at := hrel.ordMem (panByteAlignHOL a) hdomOrd
              rw [hcell] at hw_at
              have hbyte_mem : st.mem a = byteOfWord w (a.toNat % 8) := by
                have hmod : a.toNat % 8 < 8 := Nat.mod_lt _ (by omega)
                have h1 := hw_at (a.toNat % 8) hmod
                rwa [panByteAlignHOL_add_mod] at h1
              have hval_eq : BitVec.setWidth 64 (st.mem a) = BitVec.ofNat 64 byteU.toNat := by
                rw [hbyte_mem, ← hbyte, panGetByteHOL_toNat_eq_byteOfWord]
                apply BitVec.eq_of_toNat_eq
                simp [BitVec.toNat_setWidth, BitVec.toNat_ofNat]
              refine ⟨BitVec.ofNat 64 byteU.toNat, rfl, ?_⟩
              have hfallback : canCompileWord env idx addr = true →
                  CodeAt st.mem st.memDomain pc (compileWord L env idx addr ++ [.inst (.mem .load8 (scratchReg idx) (.addr (scratchReg idx) 0))]) →
                  PcExecRange pc (progBytesLen (compileWord L env idx addr ++ [.inst (.mem .load8 (scratchReg idx) (.addr (scratchReg idx) 0))])) →
                  WordPost decls K st panSt.ffi pc idx (compileWord L env idx addr ++ [.inst (.mem .load8 (scratchReg idx) (.addr (scratchReg idx) 0))])
                    (BitVec.ofNat 64 byteU.toNat) := by
                intro hcanA hcodeA hrangeA
                rw [codeAt_append] at hcodeA
                rw [progBytesLen_append] at hrangeA
                have hszA : sizeOf addr < sz := by simp only [ExpHOL.loadByte.sizeOf_spec] at hsz; omega
                obtain ⟨wA, hfwA, hwpA⟩ := ih (sizeOf addr) hszA addr (Nat.le_refl _) st pc idx (.val (.word a))
                  hrel hpc hcanA hwf ha hcodeA.1 (pcExecRange_sub hrangeA (Nat.le_refl _) (by omega))
                have hwAEq : wA = a := by simp [flattenWords] at hfwA; exact hfwA.symm
                subst hwAEq
                exact exec_word_loadByte_suffix hadm hrel.okBase hidx15 (by decide) (by bv_omega) hinOrd hval_eq
                  (codeAt_append.mpr hcodeA) (by rw [progBytesLen_append]; exact hrangeA) hwpA
              unfold canCompileWord at hcan
              unfold compileWord at hcode hrange ⊢
              match addr with
              | .op .add [b, .const c] =>
                dsimp only at hcan hcode hrange ⊢
                split_ifs at hcan hcode hrange ⊢ with h12
                · obtain ⟨bw, hbv, haEq⟩ := eval_add_const1 panSt b c a ha
                  simp only [expWf, expListWf, Bool.and_eq_true] at hwf
                  rw [codeAt_append] at hcode
                  rw [progBytesLen_append] at hrange
                  have hszB : sizeOf b < sz := by simp only [ExpHOL.loadByte.sizeOf_spec, ExpHOL.op.sizeOf_spec, List.cons.sizeOf_spec] at hsz; omega
                  obtain ⟨wB, hfwB, hwpB⟩ := ih (sizeOf b) hszB b (Nat.le_refl _) st pc idx (.val (.word bw))
                    hrel hpc hcan hwf.1.1 hbv hcode.1 (pcExecRange_sub hrange (Nat.le_refl _) (by omega))
                  have hwBEq : wB = bw := by simp [flattenWords] at hfwB; exact hfwB.symm
                  subst hwBEq
                  exact exec_word_loadByte_suffix hadm hrel.okBase hidx15 h12 haEq hinOrd hval_eq
                    (codeAt_append.mpr hcode) (by rw [progBytesLen_append]; exact hrange) hwpB
                · exact hfallback hcan hcode hrange
              | .op .add [b, .const c1, .const c2] =>
                dsimp only at hcan hcode hrange ⊢
                split_ifs at hcan hcode hrange ⊢ with h12
                · obtain ⟨bw, hbv, haEq⟩ := eval_add_const2 panSt b c1 c2 a ha
                  simp only [expWf, expListWf, Bool.and_eq_true] at hwf
                  rw [codeAt_append] at hcode
                  rw [progBytesLen_append] at hrange
                  have hszB : sizeOf b < sz := by simp only [ExpHOL.loadByte.sizeOf_spec, ExpHOL.op.sizeOf_spec, List.cons.sizeOf_spec] at hsz; omega
                  obtain ⟨wB, hfwB, hwpB⟩ := ih (sizeOf b) hszB b (Nat.le_refl _) st pc idx (.val (.word bw))
                    hrel hpc hcan hwf.1.1 hbv hcode.1 (pcExecRange_sub hrange (Nat.le_refl _) (by omega))
                  have hwBEq : wB = bw := by simp [flattenWords] at hfwB; exact hfwB.symm
                  subst hwBEq
                  exact exec_word_loadByte_suffix hadm hrel.okBase hidx15 h12 haEq hinOrd hval_eq
                    (codeAt_append.mpr hcode) (by rw [progBytesLen_append]; exact hrange) hwpB
                · exact hfallback hcan hcode hrange
              | .const _ | .var _ _ | .rstruct _ | .rfield _ _ | .nstruct _ _ | .nfield _ _
              | .load _ _ | .load32 _ | .loadByte _ | .panop _ _ | .cmp _ _ _ | .shift _ _ _
              | .baseAddr | .topAddr | .bytesInWord
              | .op .sub _ | .op .and _ | .op .or _ | .op .xor _
              | .op .add [] | .op .add [_]
              | .op .add [_, .var _ _] | .op .add [_, .rstruct _] | .op .add [_, .rfield _ _]
              | .op .add [_, .nstruct _ _] | .op .add [_, .nfield _ _] | .op .add [_, .load _ _]
              | .op .add [_, .load32 _] | .op .add [_, .loadByte _] | .op .add [_, .op _ _]
              | .op .add [_, .panop _ _] | .op .add [_, .cmp _ _ _] | .op .add [_, .shift _ _ _]
              | .op .add [_, .baseAddr] | .op .add [_, .topAddr] | .op .add [_, .bytesInWord]
              | .op .add [_, .const _, .var _ _] | .op .add [_, .const _, .rstruct _]
              | .op .add [_, .const _, .rfield _ _] | .op .add [_, .const _, .nstruct _ _]
              | .op .add [_, .const _, .nfield _ _] | .op .add [_, .const _, .load _ _]
              | .op .add [_, .const _, .load32 _] | .op .add [_, .const _, .loadByte _]
              | .op .add [_, .const _, .op _ _] | .op .add [_, .const _, .panop _ _]
              | .op .add [_, .const _, .cmp _ _ _] | .op .add [_, .const _, .shift _ _ _]
              | .op .add [_, .const _, .baseAddr] | .op .add [_, .const _, .topAddr]
              | .op .add [_, .const _, .bytesInWord]
              | .op .add [_, .var _ _, _] | .op .add [_, .rstruct _, _]
              | .op .add [_, .rfield _ _, _] | .op .add [_, .nstruct _ _, _]
              | .op .add [_, .nfield _ _, _] | .op .add [_, .load _ _, _]
              | .op .add [_, .load32 _, _] | .op .add [_, .loadByte _, _]
              | .op .add [_, .op _ _, _] | .op .add [_, .panop _ _, _]
              | .op .add [_, .cmp _ _ _, _] | .op .add [_, .shift _ _ _, _]
              | .op .add [_, .baseAddr, _] | .op .add [_, .topAddr, _]
              | .op .add [_, .bytesInWord, _]
              | .op .add (_ :: _ :: _ :: _ :: _) =>
                simp only at hcan hcode hrange ⊢
                exact hfallback hcan hcode hrange
    | op bop es =>
      cases es with
      | nil =>
        simp only [expWf, Bool.and_eq_true] at hwf
        simp only [PanSemStateFiniteExact.evalHOLFinite, evalHOLExact, evalListHOLExact,
          List.all_nil, ↓reduceIte, Option.map_eq_some_iff] at heval
        obtain ⟨wRes, hwop, rfl⟩ := heval
        cases bop with
        | sub => simp at hwf
        | and =>
          simp only [wordOpHOL, wordOp, Option.some.injEq] at hwop; subst hwop
          have hid : ~~~(0 : BitVec 64) = (-1 : BitVec 64) := by decide
          rw [hid]
          refine ⟨-1, rfl, ?_⟩
          simp only [compileWord, binopIdentity] at hcode hrange ⊢
          have hb : progBytesLen [.inst (.const (scratchReg idx) (-1))] =
              instBytes (.inst (.const (scratchReg idx) (-1))) := by simp [progBytesLen, instBytes]
          have hs : progStepsLen [.inst (.const (scratchReg idx) (-1))] =
              instSteps (.inst (.const (scratchReg idx) (-1))) := by simp [progStepsLen, instSteps]
          unfold WordPost
          rw [hb] at hrange ⊢; rw [hs]
          have hrun := exec_const decls K st panSt.ffi pc (scratchReg idx) (-1) hrel.okBase hpc hcode hrange hdstOk
          exact ⟨_, hrun,
            ⟨hrel.okBase.memDomain_eq, hrel.okBase.lr_eq, hrel.okBase.be_eq, hrel.okBase.align_eq, hrel.okBase.not_failed⟩,
            rfl, rfl, by simp [updPc, updReg],
            fun r hr => by
              have hne : r ≠ scratchReg idx := by unfold scratchReg at hr ⊢; omega
              simp [updPc, updReg, hne]⟩
        | add | or | xor =>
          simp only [wordOpHOL, wordOp, Option.some.injEq] at hwop; subst hwop
          refine ⟨0, rfl, ?_⟩
          simp only [compileWord, binopIdentity] at hcode hrange ⊢
          have hb : progBytesLen [.inst (.const (scratchReg idx) 0)] =
              instBytes (.inst (.const (scratchReg idx) 0)) := by simp [progBytesLen, instBytes]
          have hs : progStepsLen [.inst (.const (scratchReg idx) 0)] =
              instSteps (.inst (.const (scratchReg idx) 0)) := by simp [progStepsLen, instSteps]
          unfold WordPost
          rw [hb] at hrange ⊢; rw [hs]
          have hrun := exec_const decls K st panSt.ffi pc (scratchReg idx) 0 hrel.okBase hpc hcode hrange hdstOk
          exact ⟨_, hrun,
            ⟨hrel.okBase.memDomain_eq, hrel.okBase.lr_eq, hrel.okBase.be_eq, hrel.okBase.align_eq, hrel.okBase.not_failed⟩,
            rfl, rfl, by simp [updPc, updReg],
            fun r hr => by
              have hne : r ≠ scratchReg idx := by unfold scratchReg at hr ⊢; omega
              simp [updPc, updReg, hne]⟩
      | cons e0 rest =>
        simp only [canCompileWord, Bool.and_eq_true] at hcan
        simp only [expWf, expListWf, Bool.and_eq_true] at hwf
        simp only [PanSemStateFiniteExact.evalHOLFinite, evalHOLExact] at heval
        cases hl : evalListHOLExact panSt.toExact (e0 :: rest) with
        | none => simp [hl] at heval
        | some vs =>
          simp only [hl] at heval
          split_ifs at heval with hall
          simp only [Option.map_eq_some_iff] at heval
          obtain ⟨wRes, hwop, rfl⟩ := heval
          simp only [evalListHOLExact] at hl
          cases he0 : evalHOLExact panSt.toExact e0 with
          | none => simp [he0] at hl
          | some v0 =>
            cases hrest : evalListHOLExact panSt.toExact rest with
            | none => simp [he0, hrest] at hl
            | some vsRest =>
              simp only [he0, hrest, Option.some.injEq] at hl; subst hl
              simp only [List.all_cons, Bool.and_eq_true] at hall
              cases v0 with
              | rStruct _ | nStruct _ _ => simp [valueIsWord] at hall
              | val wl0 =>
                cases wl0 with
                | word w0 =>
                  have hwop_eq := wordOp_cons_eq_foldl bop w0 (vsRest.map valueWord)
                    (by
                      intro hsub; subst hsub
                      simp only [decide_eq_true_eq, List.length_cons] at hwf
                      have hlen_r : vsRest.length = rest.length := by
                        clear hsz hwf hwop hall he0 hcode hrange hcan
                        induction rest generalizing vsRest with
                        | nil => simp [evalListHOLExact] at hrest; subst hrest; rfl
                        | cons a as iha =>
                          simp only [evalListHOLExact] at hrest
                          cases h1 : evalHOLExact panSt.toExact a with
                          | none => simp [h1] at hrest
                          | some va =>
                            cases h2 : evalListHOLExact panSt.toExact as with
                            | none => simp [h1, h2] at hrest
                            | some vas =>
                              simp only [h1, h2, Option.some.injEq] at hrest
                              subst hrest; simp only [List.length_cons]; rw [iha vas h2]
                      simp [hlen_r]; omega)
                  simp only [List.map_cons, valueWord] at hwop
                  rw [hwop_eq, Option.some.injEq] at hwop
                  subst hwop
                  refine ⟨List.foldl (evalBinopWord bop) w0 (vsRest.map valueWord), rfl, ?_⟩
                  simp only [compileWord] at hcode hrange ⊢
                  rw [codeAt_append] at hcode; obtain ⟨hc0, hcRest⟩ := hcode
                  unfold WordPost
                  rw [progBytesLen_append] at hrange ⊢; rw [progStepsLen_append]
                  have hsz0 : sizeOf e0 < sz := by simp only [ExpHOL.op.sizeOf_spec, List.cons.sizeOf_spec] at hsz; omega
                  obtain ⟨w0', hfw0, st1, hrun1, hok1, hpc1, hmem1, hw0_1, hregs1⟩ :=
                    ih (sizeOf e0) hsz0 e0 (Nat.le_refl _) st pc idx (.val (.word w0))
                      hrel hpc hcan.1 hwf.1.1 he0 hc0 (pcExecRange_sub hrange (Nat.le_refl _) (by omega))
                  have hw0Eq : w0' = w0 := by simp [flattenWords] at hfw0; exact hfw0.symm
                  rw [hw0Eq] at hw0_1
                  have hrel1 : StateRel L decls K env fw aw ed panSt st1 :=
                    stateRel_of_wordPost hrel hok1 hmem1 hregs1
                  have hdom1 : st1.memDomain = st.memDomain := by rw [hok1.memDomain_eq, hrel.okBase.memDomain_eq]
                  -- Fold `compileWordOpRest` over `rest`
                  have hfold : ∀ (xs : List (ExpHOL 64)) (us : List (ValueHOL 64))
                      (acc : BitVec 64) (pcA : Nat) (stA : AsmState 64),
                      sizeOf xs < sz →
                      StateRel L decls K env fw aw ed panSt stA →
                      stA.pc = BitVec.ofNat 64 pcA →
                      stA.regs (scratchReg idx) = acc →
                      canCompileWordOpRest env idx bop xs = true →
                      expListWf L env xs = true →
                      evalListHOLExact panSt.toExact xs = some us →
                      us.all valueIsWord = true →
                      CodeAt stA.mem stA.memDomain pcA (compileWordOpRest L env idx bop xs) →
                      PcExecRange pcA (progBytesLen (compileWordOpRest L env idx bop xs)) →
                      WordPost decls K stA panSt.ffi pcA idx (compileWordOpRest L env idx bop xs)
                        (List.foldl (evalBinopWord bop) acc (us.map valueWord)) := by
                    intro xs
                    induction xs with
                    | nil =>
                      intro us acc pcA stA _ hrelA hpcA hacc _ _ hlA _ _ _
                      simp only [evalListHOLExact, Option.some.injEq] at hlA; subst hlA
                      unfold WordPost
                      simp only [compileWordOpRest, progStepsLen_nil, progBytesLen_nil, Nat.add_zero]
                      exact ⟨stA, AsmRun.refl _ _ _, hrelA.okBase, hpcA, rfl, hacc, fun _ _ => rfl⟩
                    | cons a as ihXs =>
                      intro us acc pcA stA hszXs hrelA hpcA hacc hcanXs hwfXs hlA hallA hcodeA hrangeA
                      simp only [expListWf, Bool.and_eq_true] at hwfXs
                      simp only [evalListHOLExact] at hlA
                      cases haE : evalHOLExact panSt.toExact a with
                      | none => simp [haE] at hlA
                      | some ua =>
                        cases hasE : evalListHOLExact panSt.toExact as with
                        | none => simp [haE, hasE] at hlA
                        | some uas =>
                          simp only [haE, hasE, Option.some.injEq] at hlA; subst hlA
                          simp only [List.all_cons, Bool.and_eq_true] at hallA
                          cases ua with
                          | rStruct _ | nStruct _ _ => simp [valueIsWord] at hallA
                          | val wla =>
                            cases wla with
                            | word wa =>
                              simp only [List.map_cons, valueWord, List.foldl_cons]
                              unfold canCompileWordOpRest at hcanXs
                              simp only [Bool.and_eq_true] at hcanXs
                              unfold compileWordOpRest at hcodeA hrangeA ⊢
                              dsimp only at hcodeA hrangeA ⊢
                              rw [codeAt_append] at hcodeA; obtain ⟨hcA, hcAs⟩ := hcodeA
                              rw [progBytesLen_append] at hrangeA
                              -- Helper to chain step `stA → stB` (computing `evalBinopWord bop acc wa` into `scratchReg idx`) with `ihXs`
                              have hchain : ∀ (codeA : List (HolAsm 64)),
                                  CodeAt stA.mem stA.memDomain pcA codeA →
                                  CodeAt stA.mem stA.memDomain (pcA + progBytesLen codeA) (compileWordOpRest L env idx bop as) →
                                  PcExecRange pcA (progBytesLen codeA + progBytesLen (compileWordOpRest L env idx bop as)) →
                                  WordPost decls K stA panSt.ffi pcA idx codeA (evalBinopWord bop acc wa) →
                                  WordPost decls K stA panSt.ffi pcA idx (codeA ++ compileWordOpRest L env idx bop as)
                                    (List.foldl (evalBinopWord bop) (evalBinopWord bop acc wa) (uas.map valueWord)) := by
                                intro codeA _ hcAs' hrg' hwpA
                                obtain ⟨stB, hrunB, hokB, hpcB, hmemB, haccB, hregsB⟩ := hwpA
                                have hrelB : StateRel L decls K env fw aw ed panSt stB :=
                                  stateRel_of_wordPost hrelA hokB hmemB hregsB
                                have hdomB : stB.memDomain = stA.memDomain := by
                                  rw [hokB.memDomain_eq, hrelA.okBase.memDomain_eq]
                                have hszAs : sizeOf as < sz := by simp only [List.cons.sizeOf_spec] at hszXs; omega
                                obtain ⟨stC, hrunC, hokC, hpcC, hmemC, haccC, hregsC⟩ :=
                                  ihXs uas (evalBinopWord bop acc wa) (pcA + progBytesLen codeA) stB
                                    hszAs hrelB hpcB haccB hcanXs.2 hwfXs.2 hasE hallA.2
                                    (by rw [hmemB, hdomB]; exact hcAs')
                                    (pcExecRange_sub hrg' (by omega) (by omega))
                                unfold WordPost
                                rw [progBytesLen_append, progStepsLen_append]
                                exact ⟨stC, AsmRun.trans hrunB hrunC, hokC,
                                  by simpa [Nat.add_assoc] using hpcC, hmemC.trans hmemB, haccC,
                                  fun r hr => (hregsC r hr).trans (hregsB r hr)⟩
                              -- Helper for the non-const / general `compileWord (idx+1) a ++ [binop_reg]` step
                              have hgenStep : decide (idx + 1 ≤ 15) = true → canCompileWord env (idx + 1) a = true →
                                  CodeAt stA.mem stA.memDomain pcA
                                    (compileWord L env (idx + 1) a ++ [.inst (.arith (.binop bop (scratchReg idx) (scratchReg idx) (.reg (scratchReg (idx + 1)))))]) →
                                  PcExecRange pcA (progBytesLen
                                    (compileWord L env (idx + 1) a ++ [.inst (.arith (.binop bop (scratchReg idx) (scratchReg idx) (.reg (scratchReg (idx + 1)))))])) →
                                  WordPost decls K stA panSt.ffi pcA idx
                                    (compileWord L env (idx + 1) a ++ [.inst (.arith (.binop bop (scratchReg idx) (scratchReg idx) (.reg (scratchReg (idx + 1)))))])
                                    (evalBinopWord bop acc wa) := by
                                intro h14 hcanA hcG hrgG
                                have h14' : idx + 1 ≤ 15 := of_decide_eq_true h14
                                have hbOp : progBytesLen [.inst (.arith (.binop bop (scratchReg idx) (scratchReg idx) (.reg (scratchReg (idx + 1)))))] = 4 := by
                                  rw [progBytesLen_cons, progBytesLen_nil, Nat.add_zero, instBytes_eq_four_mul]; cases bop <;> rfl
                                have hsOp : progStepsLen [.inst (.arith (.binop bop (scratchReg idx) (scratchReg idx) (.reg (scratchReg (idx + 1)))))] = 1 := by
                                  rw [progStepsLen_cons, progStepsLen_nil, Nat.add_zero]; cases bop <;> rfl
                                rw [codeAt_append] at hcG; unfold WordPost; rw [progBytesLen_append, hbOp] at hrgG ⊢; rw [progStepsLen_append, hsOp]
                                have hszA : sizeOf a < sz := by simp only [List.cons.sizeOf_spec] at hszXs; omega
                                obtain ⟨wa', hfwa, stB, hrunB, hokB, hpcB, hmemB, hwaB, hregsB⟩ :=
                                  ih (sizeOf a) hszA a (Nat.le_refl _) stA pcA (idx + 1) (.val (.word wa))
                                    hrelA hpcA hcanA hwfXs.1 haE hcG.1 (pcExecRange_sub hrgG (Nat.le_refl _) (by omega))
                                have hwaEq : wa' = wa := by simp [flattenWords] at hfwa; exact hfwa.symm
                                subst hwaEq
                                have hdomB : stB.memDomain = stA.memDomain := by rw [hokB.memDomain_eq, hrelA.okBase.memDomain_eq]
                                have haccB : stB.regs (scratchReg idx) = acc := by
                                  rw [hregsB (scratchReg idx) (Or.inl (by unfold scratchReg; omega)), hacc]
                                have hrunOp := exec_binop_reg decls K stB panSt.ffi (pcA + progBytesLen (compileWord L env (idx + 1) a))
                                  bop (scratchReg idx) (scratchReg idx) (scratchReg (idx + 1)) hokB hpcB
                                  (by rw [hmemB, hdomB]; exact hcG.2)
                                  (pcExecRange_sub hrgG (by omega) (by omega))
                                  hdstOk hdstOk (scratchReg_ok (idx + 1) h14')
                                exact ⟨_, AsmRun.trans hrunB hrunOp,
                                  ⟨hokB.memDomain_eq, hokB.lr_eq, hokB.be_eq, hokB.align_eq, hokB.not_failed⟩,
                                  by simp [updPc, Nat.add_assoc],
                                  by simpa [updPc, binopUpd, updReg] using hmemB,
                                  by cases bop <;> simp [updPc, binopUpd, evalBinopWord, updReg, haccB, hwaB],
                                  fun r hr => by
                                    have hne : r ≠ scratchReg idx := by unfold scratchReg at hr ⊢; omega
                                    simp only [updPc, binopUpd, updReg, hne, ↓reduceIte]
                                    exact hregsB r (by unfold scratchReg at hr ⊢; omega)⟩
                              cases a with
                              | const w =>
                                simp only [evalHOLExact, Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at haE
                                subst haE
                                dsimp only at hcanXs hcA hcAs hrangeA ⊢
                                by_cases hmask : (bop == .and && w == 4294967295#64) = true
                                · -- `bop == .and && w == 4294967295#64`: `slli 32; srli 32`
                                  simp only [hmask, ↓reduceIte] at hcA hcAs hrangeA ⊢
                                  simp only [Bool.and_eq_true, beq_iff_eq] at hmask
                                  rcases hmask with ⟨hbopAnd, hwMask⟩
                                  subst hbopAnd hwMask
                                  have hwpM : WordPost decls K stA panSt.ffi pcA idx
                                      [ .inst (.arith (.shift .lsl (scratchReg idx) (scratchReg idx) (.imm 32))),
                                        .inst (.arith (.shift .lsr (scratchReg idx) (scratchReg idx) (.imm 32))) ]
                                      (evalBinopWord .and acc 4294967295#64) := by
                                    have hb1 : instBytes (.inst (.arith (.shift .lsl (scratchReg idx) (scratchReg idx) (.imm 32)))) = 4 := by
                                      rw [instBytes_eq_four_mul]; rfl
                                    have hb2 : instBytes (.inst (.arith (.shift .lsr (scratchReg idx) (scratchReg idx) (.imm 32)))) = 4 := by
                                      rw [instBytes_eq_four_mul]; rfl
                                    have hs1 : instSteps (.inst (.arith (.shift .lsl (scratchReg idx) (scratchReg idx) (.imm 32)))) = 1 := by
                                      have := instBytes_eq_four_mul (.inst (.arith (.shift .lsl (scratchReg idx) (scratchReg idx) (.imm 32)))); omega
                                    have hs2 : instSteps (.inst (.arith (.shift .lsr (scratchReg idx) (scratchReg idx) (.imm 32)))) = 1 := by
                                      have := instBytes_eq_four_mul (.inst (.arith (.shift .lsr (scratchReg idx) (scratchReg idx) (.imm 32)))); omega
                                    have hbTot : progBytesLen
                                        [ .inst (.arith (.shift .lsl (scratchReg idx) (scratchReg idx) (.imm 32))),
                                          .inst (.arith (.shift .lsr (scratchReg idx) (scratchReg idx) (.imm 32))) ] = 8 := by
                                      simp only [progBytesLen_cons, progBytesLen_nil, Nat.add_zero, hb1, hb2]
                                    have hsTot : progStepsLen
                                        [ .inst (.arith (.shift .lsl (scratchReg idx) (scratchReg idx) (.imm 32))),
                                          .inst (.arith (.shift .lsr (scratchReg idx) (scratchReg idx) (.imm 32))) ] = 2 := by
                                      simp only [progStepsLen_cons, progStepsLen_nil, Nat.add_zero, hs1, hs2]
                                    rw [codeAt_cons] at hcA; obtain ⟨h1at, h2at⟩ := hcA; rw [hb1] at h2at
                                    have hrgM : PcExecRange pcA 8 := by
                                      rw [hbTot] at hrangeA
                                      exact pcExecRange_sub hrangeA (Nat.le_refl _) (by omega)
                                    have hrun1 := exec_shift_imm decls K stA panSt.ffi pcA .lsl (scratchReg idx) (scratchReg idx) 32
                                      hrelA.okBase hpcA (codeAt_cons.mpr ⟨h1at, codeAt_nil _ _ _⟩)
                                      (by rw [hb1]; exact pcExecRange_sub hrgM (Nat.le_refl _) (by omega))
                                      hdstOk hdstOk (by decide) (Or.inl rfl)
                                    rw [hb1, hs1] at hrun1
                                    let stM1 := updPc (BitVec.ofNat 64 (pcA + 4))
                                      (updReg (scratchReg idx) (wordShift .lsl (stA.regs (scratchReg idx)) (32#64 : BitVec 64).toNat) stA)
                                    have hokM1 : AsmOkBase (mkSubmission decls K) stM1 :=
                                      ⟨hrelA.okBase.memDomain_eq, hrelA.okBase.lr_eq, hrelA.okBase.be_eq,
                                       hrelA.okBase.align_eq, hrelA.okBase.not_failed⟩
                                    have hrun2 := exec_shift_imm decls K stM1 panSt.ffi (pcA + 4) .lsr (scratchReg idx) (scratchReg idx) 32
                                      hokM1 rfl h2at (by rw [hb2]; exact pcExecRange_sub hrgM (by omega) (by omega))
                                      hdstOk hdstOk (by decide) (Or.inr (by decide))
                                    rw [hb2, hs2] at hrun2
                                    unfold WordPost
                                    rw [hbTot, hsTot]
                                    refine ⟨_, AsmRun.trans hrun1 hrun2,
                                      ⟨hrelA.okBase.memDomain_eq, hrelA.okBase.lr_eq, hrelA.okBase.be_eq,
                                       hrelA.okBase.align_eq, hrelA.okBase.not_failed⟩,
                                      by simp [updPc, Nat.add_assoc], rfl, ?_, fun r hr => by
                                        have hne : r ≠ scratchReg idx := by unfold scratchReg at hr ⊢; omega
                                        simp [stM1, updPc, updReg, hne]⟩
                                    simp only [stM1, updPc, updReg, ↓reduceIte, hacc, evalBinopWord]
                                    exact (wordMask32_eq_shifts acc).symm
                                  exact hchain _ hcA hcAs hrangeA hwpM
                                · simp only [if_neg hmask] at hcA hcAs hrangeA ⊢
                                  by_cases himm : isBinopImmOk bop w = true
                                  · -- `isBinopImmOk bop w`: 1-inst immediate binop
                                    simp only [if_pos himm] at hcA hcAs hrangeA ⊢
                                    have hwpI : WordPost decls K stA panSt.ffi pcA idx
                                        [.inst (.arith (.binop bop (scratchReg idx) (scratchReg idx) (.imm w)))]
                                        (evalBinopWord bop acc w) := by
                                      have hb1 : progBytesLen [.inst (.arith (.binop bop (scratchReg idx) (scratchReg idx) (.imm w)))] = 4 := by
                                        rw [progBytesLen_cons, progBytesLen_nil, Nat.add_zero, instBytes_eq_four_mul]; cases bop <;> rfl
                                      have hs1 : progStepsLen [.inst (.arith (.binop bop (scratchReg idx) (scratchReg idx) (.imm w)))] = 1 := by
                                        rw [progStepsLen_cons, progStepsLen_nil, Nat.add_zero]; cases bop <;> rfl
                                      unfold WordPost
                                      rw [hb1, hs1]
                                      have hrgI : PcExecRange pcA 4 := by
                                        rw [hb1] at hrangeA
                                        exact pcExecRange_sub hrangeA (Nat.le_refl _) (by omega)
                                      have hrunI := exec_binop_imm decls K stA panSt.ffi pcA bop (scratchReg idx) (scratchReg idx) w
                                        hrelA.okBase hpcA hcA hrgI
                                        hdstOk hdstOk (isBinopImmOk_valid bop w himm)
                                      exact ⟨_, hrunI,
                                        ⟨hrelA.okBase.memDomain_eq, hrelA.okBase.lr_eq, hrelA.okBase.be_eq,
                                         hrelA.okBase.align_eq, hrelA.okBase.not_failed⟩,
                                        rfl, rfl,
                                        by cases bop <;> simp [updPc, binopUpd, evalBinopWord, updReg, hacc],
                                        fun r hr => by
                                          have hne : r ≠ scratchReg idx := by unfold scratchReg at hr ⊢; omega
                                          simp [updPc, binopUpd, updReg, hne]⟩
                                    exact hchain _ hcA hcAs hrangeA hwpI
                                  · -- fallback const: `const (idx+1) w; binop_reg idx idx (idx+1)`
                                    simp only [if_neg himm] at hcA hcAs hrangeA ⊢
                                    have hmaskNot : ¬((bop == .and) = true ∧ (w == 4294967295#64) = true) := by
                                      intro ⟨ha, hb⟩; exact hmask (by simp [ha, hb])
                                    have h14' : idx + 1 ≤ 15 := by
                                      have h1 := hcanXs.1
                                      rw [if_neg hmaskNot, if_neg himm] at h1
                                      exact of_decide_eq_true h1
                                    have hwpF : WordPost decls K stA panSt.ffi pcA idx
                                        [ .inst (.const (scratchReg (idx + 1)) w),
                                          .inst (.arith (.binop bop (scratchReg idx) (scratchReg idx) (.reg (scratchReg (idx + 1))))) ]
                                        (evalBinopWord bop acc w) := by
                                      have hbO : instBytes (.inst (.arith (.binop bop (scratchReg idx) (scratchReg idx) (.reg (scratchReg (idx + 1)))))) = 4 := by
                                        rw [instBytes_eq_four_mul]; cases bop <;> rfl
                                      have hsO : instSteps (.inst (.arith (.binop bop (scratchReg idx) (scratchReg idx) (.reg (scratchReg (idx + 1)))))) = 1 := by
                                        cases bop <;> rfl
                                      have hbTot : progBytesLen
                                          [ .inst (.const (scratchReg (idx + 1)) w),
                                            .inst (.arith (.binop bop (scratchReg idx) (scratchReg idx) (.reg (scratchReg (idx + 1))))) ] =
                                          instBytes (.inst (.const (scratchReg (idx + 1)) w)) + 4 := by
                                        simp only [progBytesLen_cons, progBytesLen_nil, Nat.add_zero, hbO]
                                      have hsTot : progStepsLen
                                          [ .inst (.const (scratchReg (idx + 1)) w),
                                            .inst (.arith (.binop bop (scratchReg idx) (scratchReg idx) (.reg (scratchReg (idx + 1))))) ] =
                                          instSteps (.inst (.const (scratchReg (idx + 1)) w)) + 1 := by
                                        simp only [progStepsLen_cons, progStepsLen_nil, Nat.add_zero, hsO]
                                      rw [codeAt_cons] at hcA; obtain ⟨h1at, h2at⟩ := hcA
                                      have hrgF : PcExecRange pcA (instBytes (.inst (.const (scratchReg (idx + 1)) w)) + 4) := by
                                        rw [hbTot] at hrangeA
                                        exact pcExecRange_sub hrangeA (Nat.le_refl _) (by omega)
                                      have hrun1 := exec_const decls K stA panSt.ffi pcA (scratchReg (idx + 1)) w
                                        hrelA.okBase hpcA (codeAt_cons.mpr ⟨h1at, codeAt_nil _ _ _⟩)
                                        (pcExecRange_sub hrgF (Nat.le_refl _) (by omega))
                                        (scratchReg_ok (idx + 1) h14')
                                      let stF1 := updPc (BitVec.ofNat 64 (pcA + instBytes (.inst (.const (scratchReg (idx + 1)) w))))
                                        (updReg (scratchReg (idx + 1)) w stA)
                                      have hokF1 : AsmOkBase (mkSubmission decls K) stF1 :=
                                        ⟨hrelA.okBase.memDomain_eq, hrelA.okBase.lr_eq, hrelA.okBase.be_eq,
                                         hrelA.okBase.align_eq, hrelA.okBase.not_failed⟩
                                      have hrun2 := exec_binop_reg decls K stF1 panSt.ffi
                                        (pcA + instBytes (.inst (.const (scratchReg (idx + 1)) w)))
                                        bop (scratchReg idx) (scratchReg idx) (scratchReg (idx + 1))
                                        hokF1 rfl h2at (pcExecRange_sub hrgF (by omega) (by omega))
                                        hdstOk hdstOk (scratchReg_ok (idx + 1) h14')
                                      unfold WordPost
                                      rw [hbTot, hsTot]
                                      have hne1 : scratchReg idx ≠ scratchReg (idx + 1) := by unfold scratchReg; omega
                                      exact ⟨_, AsmRun.trans hrun1 hrun2,
                                        ⟨hrelA.okBase.memDomain_eq, hrelA.okBase.lr_eq, hrelA.okBase.be_eq,
                                         hrelA.okBase.align_eq, hrelA.okBase.not_failed⟩,
                                        by simp [updPc, Nat.add_assoc], rfl,
                                        by cases bop <;> simp [stF1, updPc, binopUpd, evalBinopWord, updReg, hne1, hacc],
                                        fun r hr => by
                                          have hneA : r ≠ scratchReg idx := by unfold scratchReg at hr ⊢; omega
                                          have hneB : r ≠ scratchReg (idx + 1) := by unfold scratchReg at hr ⊢; omega
                                          simp [stF1, updPc, binopUpd, updReg, hneA, hneB]⟩
                                    exact hchain _ hcA hcAs hrangeA hwpF
                              | var _ _ | rstruct _ | rfield _ _ | nstruct _ _ | nfield _ _
                              | load _ _ | load32 _ | loadByte _ | op _ _ | panop _ _
                              | cmp _ _ _ | shift _ _ _ | baseAddr | topAddr | bytesInWord =>
                                dsimp only at hcanXs hcA hcAs hrangeA ⊢
                                simp only [Bool.and_eq_true] at hcanXs
                                exact hchain _ hcA hcAs hrangeA
                                  (hgenStep hcanXs.1.1 hcanXs.1.2 hcA (pcExecRange_sub hrangeA (Nat.le_refl _) (by omega)))
                  have hszRest : sizeOf rest < sz := by simp only [ExpHOL.op.sizeOf_spec, List.cons.sizeOf_spec] at hsz; omega
                  obtain ⟨st2, hrun2, hok2, hpc2, hmem2, hacc2, hregs2⟩ :=
                    hfold rest vsRest w0 (pc + progBytesLen (compileWord L env idx e0)) st1
                      hszRest hrel1 hpc1 hw0_1 hcan.2 hwf.1.2 hrest hall.2
                      (by rw [hmem1, hdom1]; exact hcRest)
                      (pcExecRange_sub hrange (by omega) (by omega))
                  exact ⟨st2, AsmRun.trans hrun1 hrun2, hok2,
                    by simpa [Nat.add_assoc] using hpc2, hmem2.trans hmem1, hacc2,
                    fun r hr => (hregs2 r hr).trans (hregs1 r hr)⟩
    | panop pop es =>
      cases pop with
      | mul =>
        match es with
        | [] | [_] | _ :: _ :: _ :: _ => simp [canCompileWord] at hcan
        | [e1, e2] =>
          simp only [canCompileWord, Bool.and_eq_true, decide_eq_true_eq] at hcan
          simp only [expWf, expListWf, Bool.and_eq_true] at hwf
          simp only [PanSemStateFiniteExact.evalHOLFinite, evalHOLExact, evalListHOLExact] at heval
          cases h1 : evalHOLExact panSt.toExact e1 <;> cases h2 : evalHOLExact panSt.toExact e2 <;>
            simp [h1, h2] at heval
          rename_i v1 v2
          cases v1 <;> cases v2 <;> simp [valueIsWord] at heval
          rename_i wl1 wl2
          cases wl1; cases wl2
          rename_i w1 w2
          simp only [valueWord, panOpHOL, Option.some.injEq] at heval
          rcases heval with ⟨_, rfl, rfl⟩
          refine ⟨w1 * w2, rfl, ?_⟩
          simp only [compileWord] at hcode hrange ⊢
          have hbM : progBytesLen [.inst (.arith (.longMul (scratchReg (idx + 2)) (scratchReg idx) (scratchReg idx) (scratchReg (idx + 1))))] = 8 := by
            rw [progBytesLen_cons, progBytesLen_nil, Nat.add_zero, instBytes_eq_four_mul]; rfl
          have hsM : progStepsLen [.inst (.arith (.longMul (scratchReg (idx + 2)) (scratchReg idx) (scratchReg idx) (scratchReg (idx + 1))))] = 2 := by
            rw [progStepsLen_cons, progStepsLen_nil, Nat.add_zero]; rfl
          rw [codeAt_append, codeAt_append] at hcode; obtain ⟨⟨hc1, hc2⟩, hcM⟩ := hcode
          unfold WordPost
          rw [progBytesLen_append, progBytesLen_append, hbM] at hrange ⊢
          rw [progStepsLen_append, progStepsLen_append, hsM]
          have hsz1 : sizeOf e1 < sz := by simp only [ExpHOL.panop.sizeOf_spec, List.cons.sizeOf_spec] at hsz; omega
          have hsz2 : sizeOf e2 < sz := by simp only [ExpHOL.panop.sizeOf_spec, List.cons.sizeOf_spec] at hsz; omega
          obtain ⟨w1', hfw1, st1, hrun1, hok1, hpc1, hmem1, hw1_1, hregs1⟩ :=
            ih (sizeOf e1) hsz1 e1 (Nat.le_refl _) st pc idx (.val (.word w1))
              hrel hpc hcan.1.2 hwf.1 h1 hc1 (pcExecRange_sub hrange (Nat.le_refl _) (by omega))
          have hw1Eq : w1' = w1 := by simp [flattenWords] at hfw1; exact hfw1.symm
          rw [hw1Eq] at hw1_1
          have hrel1 : StateRel L decls K env fw aw ed panSt st1 :=
            stateRel_of_wordPost hrel hok1 hmem1 hregs1
          have hdom1 : st1.memDomain = st.memDomain := by rw [hok1.memDomain_eq, hrel.okBase.memDomain_eq]
          obtain ⟨w2', hfw2, st2, hrun2, hok2, hpc2, hmem2, hw2_2, hregs2⟩ :=
            ih (sizeOf e2) hsz2 e2 (Nat.le_refl _) st1 (pc + progBytesLen (compileWord L env idx e1)) (idx + 1) (.val (.word w2))
              hrel1 hpc1 hcan.2 hwf.2 h2 (by rw [hmem1, hdom1]; exact hc2)
              (pcExecRange_sub hrange (by omega) (by omega))
          have hw2Eq : w2' = w2 := by simp [flattenWords] at hfw2; exact hfw2.symm
          rw [hw2Eq] at hw2_2
          have hmem2' : st2.mem = st.mem := hmem2.trans hmem1
          have hdom2 : st2.memDomain = st.memDomain := by rw [hok2.memDomain_eq, hrel.okBase.memDomain_eq]
          have hw1_2 : st2.regs (scratchReg idx) = w1 := by
            rw [hregs2 (scratchReg idx) (Or.inl (by unfold scratchReg; omega)), hw1_1]
          have hrun3 := exec_longMul decls K st2 panSt.ffi
            (pc + progBytesLen (compileWord L env idx e1) + progBytesLen (compileWord L env (idx + 1) e2))
            (scratchReg (idx + 2)) (scratchReg idx) (scratchReg idx) (scratchReg (idx + 1))
            hok2 (by simpa [Nat.add_assoc] using hpc2)
            (by rw [hmem2', hdom2]; simpa [progBytesLen_append, Nat.add_assoc] using hcM)
            (pcExecRange_sub hrange (by omega) (by omega))
            (scratchReg_ok (idx + 2) hcan.1.1) hdstOk hdstOk (scratchReg_ok (idx + 1) (by omega))
            (by unfold scratchReg; omega) (by unfold scratchReg; omega)
          have hneHi : scratchReg idx ≠ scratchReg (idx + 2) := by unfold scratchReg; omega
          exact ⟨_, AsmRun.trans (AsmRun.trans hrun1 hrun2) hrun3,
            ⟨hok2.memDomain_eq, hok2.lr_eq, hok2.be_eq, hok2.align_eq, hok2.not_failed⟩,
            by simp [updPc, Nat.add_assoc],
            by simpa [updPc, updReg] using hmem2',
            by simp [updPc, updReg, hneHi, hw1_2, hw2_2],
            fun r hr => by
              have hne0 : r ≠ scratchReg idx := by unfold scratchReg at hr ⊢; omega
              have hne2 : r ≠ scratchReg (idx + 2) := by unfold scratchReg at hr ⊢; omega
              simp only [updPc, updReg, hne0, hne2, ↓reduceIte]
              rw [hregs2 r (by unfold scratchReg at hr ⊢; omega), hregs1 r hr]⟩
    | shift sh e1 e2 =>
      simp only [expWf, Bool.and_eq_true] at hwf
      simp only [PanSemStateFiniteExact.evalHOLFinite, evalHOLExact] at heval
      cases h1 : evalHOLExact panSt.toExact e1 <;> cases h2 : evalHOLExact panSt.toExact e2 <;>
        simp [h1, h2] at heval
      rename_i v1 v2
      cases v1 <;> cases v2 <;> simp at heval
      rename_i wl1 wl2
      cases wl1; cases wl2
      rename_i w1 w2
      simp only [Option.map_eq_some_iff] at heval
      obtain ⟨wRes, hshSome, rfl⟩ := heval
      obtain ⟨hw2Lt, hwResEq⟩ := wordShiftHOL_some_eq_w hshSome
      refine ⟨wRes, rfl, ?_⟩
      have hsz1 : sizeOf e1 < sz := by simp only [ExpHOL.shift.sizeOf_spec] at hsz; omega
      have hsz2 : sizeOf e2 < sz := by simp only [ExpHOL.shift.sizeOf_spec] at hsz; omega
      -- General register-shift fallback proof (reused in both non-const and fallback const branches)
      have hregFallback : decide (idx + 1 ≤ 15) = true →
          canCompileWord env idx e1 = true → canCompileWord env (idx + 1) e2 = true →
          CodeAt st.mem st.memDomain pc
            (compileWord L env idx e1 ++ compileWord L env (idx + 1) e2 ++
              [.inst (.arith (.shift sh (scratchReg idx) (scratchReg idx) (.reg (scratchReg (idx + 1)))))]) →
          PcExecRange pc (progBytesLen
            (compileWord L env idx e1 ++ compileWord L env (idx + 1) e2 ++
              [.inst (.arith (.shift sh (scratchReg idx) (scratchReg idx) (.reg (scratchReg (idx + 1)))))])) →
          WordPost decls K st panSt.ffi pc idx
            (compileWord L env idx e1 ++ compileWord L env (idx + 1) e2 ++
              [.inst (.arith (.shift sh (scratchReg idx) (scratchReg idx) (.reg (scratchReg (idx + 1)))))]) wRes := by
        intro h14 hcan1 hcan2 hcR hrgR
        have h14' : idx + 1 ≤ 15 := of_decide_eq_true h14
        rw [codeAt_append, codeAt_append] at hcR
        rw [progBytesLen_append, progBytesLen_append] at hrgR
        obtain ⟨w1', hfw1, st1, hrun1, hok1, hpc1, hmem1, hw1_1, hregs1⟩ :=
          ih (sizeOf e1) hsz1 e1 (Nat.le_refl _) st pc idx (.val (.word w1))
            hrel hpc hcan1 hwf.1 h1 hcR.1.1 (pcExecRange_sub hrgR (Nat.le_refl _) (by omega))
        have hw1Eq : w1' = w1 := by simp [flattenWords] at hfw1; exact hfw1.symm
        subst hw1Eq
        have hrel1 : StateRel L decls K env fw aw ed panSt st1 :=
          stateRel_of_wordPost hrel hok1 hmem1 hregs1
        have hdom1 : st1.memDomain = st.memDomain := by rw [hok1.memDomain_eq, hrel.okBase.memDomain_eq]
        obtain ⟨w2', hfw2, hwp2⟩ :=
          ih (sizeOf e2) hsz2 e2 (Nat.le_refl _) st1 (pc + progBytesLen (compileWord L env idx e1)) (idx + 1) (.val (.word w2))
            hrel1 hpc1 hcan2 hwf.2 h2 (by rw [hmem1, hdom1]; exact hcR.1.2)
            (pcExecRange_sub hrgR (by omega) (by omega))
        have hw2Eq : w2' = w2 := by simp [flattenWords] at hfw2; exact hfw2.symm
        subst hw2Eq
        exact exec_word_shift_reg_suffix hrel.okBase h14' hw2Lt hwResEq
          (codeAt_append.mpr ⟨codeAt_append.mpr hcR.1, hcR.2⟩)
          (by rw [progBytesLen_append, progBytesLen_append]; exact hrgR)
          hrun1 hok1 hpc1 hmem1 hw1_1 hregs1 hwp2
      cases e2 with
      | const k =>
        simp only [evalHOLExact, Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at h2
        subst h2
        have hcondTrue : (k.toNat < 64 && (sh == .lsl || 0 < k.toNat || k.toNat == 0)) = true := by
          have hk0 : 0 < k.toNat ∨ k.toNat = 0 := by omega
          rcases hk0 with hpos | hz
          · simp [hw2Lt, hpos]
          · simp [hw2Lt, hz]
        simp only [canCompileWord, hcondTrue, ↓reduceIte] at hcan
        simp only [compileWord] at hcode hrange ⊢
        split_ifs at hcode hrange ⊢ with hz hlt
        · -- `k.toNat == 0`: shift elided!
          have hk0 : k.toNat = 0 := by simpa using hz
          have hwEq : w1 = wRes := by rw [← hwResEq, hk0, wordShift_zero_eq]
          subst hwEq
          obtain ⟨w1', hfw1, hwp1⟩ := ih (sizeOf e1) hsz1 e1 (Nat.le_refl _) st pc idx (.val (.word w1))
            hrel hpc hcan hwf.1 h1 hcode hrange
          have hw1Eq : w1' = w1 := by simp [flattenWords] at hfw1; exact hfw1.symm
          rwa [← hw1Eq]
        · -- `0 < k.toNat < 64`: immediate shift!
          have hkPos : 0 < k.toNat := by
            have : k.toNat ≠ 0 := by simpa using hz
            omega
          have hbSh : progBytesLen [.inst (.arith (.shift sh (scratchReg idx) (scratchReg idx) (.imm k)))] =
              instBytes (.inst (.arith (.shift sh (scratchReg idx) (scratchReg idx) (.imm k)))) := by
            simp [progBytesLen, instBytes]
          have hsSh : progStepsLen [.inst (.arith (.shift sh (scratchReg idx) (scratchReg idx) (.imm k)))] =
              instSteps (.inst (.arith (.shift sh (scratchReg idx) (scratchReg idx) (.imm k)))) := by
            simp [progStepsLen]
          rw [codeAt_append] at hcode; obtain ⟨hc1, hcSh⟩ := hcode
          unfold WordPost
          rw [progBytesLen_append] at hrange ⊢; rw [progStepsLen_append]
          obtain ⟨w1', hfw1, st1, hrun1, hok1, hpc1, hmem1, hw1_1, hregs1⟩ :=
            ih (sizeOf e1) hsz1 e1 (Nat.le_refl _) st pc idx (.val (.word w1))
              hrel hpc hcan hwf.1 h1 hc1 (pcExecRange_sub hrange (Nat.le_refl _) (by omega))
          have hw1Eq : w1' = w1 := by simp [flattenWords] at hfw1; exact hfw1.symm
          subst hw1Eq
          have hdom1 : st1.memDomain = st.memDomain := by rw [hok1.memDomain_eq, hrel.okBase.memDomain_eq]
          have hrun2 := exec_shift_imm decls K st1 panSt.ffi (pc + progBytesLen (compileWord L env idx e1))
            sh (scratchReg idx) (scratchReg idx) k hok1 hpc1
            (by rw [hmem1, hdom1]; exact hcSh)
            (by rw [← hbSh]; exact pcExecRange_sub hrange (by omega) (by omega))
            hdstOk hdstOk hw2Lt (Or.inr hkPos)
          rw [← hsSh] at hrun2
          exact ⟨_, AsmRun.trans hrun1 hrun2,
            ⟨hok1.memDomain_eq, hok1.lr_eq, hok1.be_eq, hok1.align_eq, hok1.not_failed⟩,
            by rw [← hbSh]; simp [updPc, Nat.add_assoc],
            by simpa [updPc, updReg] using hmem1,
            by simp [updPc, updReg, hw1_1, hwResEq],
            fun r hr => by
              have hne : r ≠ scratchReg idx := by unfold scratchReg at hr ⊢; omega
              simp only [updPc, updReg, hne, ↓reduceIte]
              exact hregs1 r hr⟩
      | var _ _ | rstruct _ | rfield _ _ | nstruct _ _ | nfield _ _
      | load _ _ | load32 _ | loadByte _ | op _ _ | panop _ _
      | cmp _ _ _ | shift _ _ _ | baseAddr | topAddr | bytesInWord =>
        unfold canCompileWord at hcan; dsimp only at hcan; simp only [Bool.and_eq_true] at hcan
        unfold compileWord at hcode hrange ⊢; dsimp only at hcode hrange ⊢
        exact hregFallback hcan.1.1 hcan.1.2 hcan.2 hcode hrange
    | cmp cmp e1 e2 =>
      simp only [canCompileWord, Bool.and_eq_true, decide_eq_true_eq] at hcan
      simp only [expWf, Bool.and_eq_true] at hwf
      simp only [PanSemStateFiniteExact.evalHOLFinite, evalHOLExact] at heval
      cases h1 : evalHOLExact panSt.toExact e1 <;> cases h2 : evalHOLExact panSt.toExact e2 <;>
        simp [h1, h2] at heval
      rename_i v1 v2
      cases v1 <;> cases v2 <;> simp at heval
      rename_i wl1 wl2
      cases wl1; cases wl2
      rename_i w1 w2
      simp only [Option.some.injEq] at heval
      subst heval
      refine ⟨if wordCmpHOL cmp w1 w2 then 1 else 0, rfl, ?_⟩
      simp only [compileWord] at hcode hrange ⊢
      rw [codeAt_append, codeAt_append] at hcode; obtain ⟨⟨hc1, hc2⟩, hcCmp⟩ := hcode
      unfold WordPost
      rw [progBytesLen_append, progBytesLen_append] at hrange ⊢
      rw [progStepsLen_append, progStepsLen_append]
      have hsz1 : sizeOf e1 < sz := by simp only [ExpHOL.cmp.sizeOf_spec] at hsz; omega
      have hsz2 : sizeOf e2 < sz := by simp only [ExpHOL.cmp.sizeOf_spec] at hsz; omega
      obtain ⟨w1', hfw1, st1, hrun1, hok1, hpc1, hmem1, hw1_1, hregs1⟩ :=
        ih (sizeOf e1) hsz1 e1 (Nat.le_refl _) st pc (idx + 1) (.val (.word w1))
          hrel hpc hcan.1.2 hwf.1 h1 hc1 (pcExecRange_sub hrange (Nat.le_refl _) (by omega))
      have hw1Eq : w1' = w1 := by simp [flattenWords] at hfw1; exact hfw1.symm
      rw [hw1Eq] at hw1_1
      have hrel1 : StateRel L decls K env fw aw ed panSt st1 :=
        stateRel_of_wordPost hrel hok1 hmem1 hregs1
      have hdom1 : st1.memDomain = st.memDomain := by rw [hok1.memDomain_eq, hrel.okBase.memDomain_eq]
      obtain ⟨w2', hfw2, st2, hrun2, hok2, hpc2, hmem2, hw2_2, hregs2⟩ :=
        ih (sizeOf e2) hsz2 e2 (Nat.le_refl _) st1 (pc + progBytesLen (compileWord L env (idx + 1) e1)) (idx + 2) (.val (.word w2))
          hrel1 hpc1 hcan.2 hwf.2 h2 (by rw [hmem1, hdom1]; exact hc2)
          (pcExecRange_sub hrange (by omega) (by omega))
      have hw2Eq : w2' = w2 := by simp [flattenWords] at hfw2; exact hfw2.symm
      rw [hw2Eq] at hw2_2
      have hmem2' : st2.mem = st.mem := hmem2.trans hmem1
      have hdom2 : st2.memDomain = st.memDomain := by rw [hok2.memDomain_eq, hrel.okBase.memDomain_eq]
      have hw1_2 : st2.regs (scratchReg (idx + 1)) = w1 := by
        rw [hregs2 (scratchReg (idx + 1)) (Or.inl (by unfold scratchReg; omega)), hw1_1]
      obtain ⟨st3, hrun3, hok3, hpc3, hmem3, hres3, hregs3⟩ :=
        exec_cmp_regs decls K st2 panSt.ffi
          (pc + progBytesLen (compileWord L env (idx + 1) e1) + progBytesLen (compileWord L env (idx + 2) e2))
          (scratchReg idx) (scratchReg (idx + 1)) (scratchReg (idx + 2)) cmp w1 w2
          hok2 (by simpa [Nat.add_assoc] using hpc2)
          hdstOk (scratchReg_ok (idx + 1) (by omega)) (scratchReg_ok (idx + 2) hcan.1.1)
          (by unfold scratchReg; omega) (by unfold scratchReg; omega)
          hw1_2 hw2_2
          (by rw [hmem2', hdom2]; simpa [progBytesLen_append, Nat.add_assoc] using hcCmp)
          (pcExecRange_sub hrange (by omega) (by omega))
      exact ⟨st3, AsmRun.trans (AsmRun.trans hrun1 hrun2) hrun3, hok3,
        by simpa [Nat.add_assoc] using hpc3, hmem3.trans hmem2', hres3,
        fun r hr => by
          have hne0 : r ≠ scratchReg idx := by unfold scratchReg at hr ⊢; omega
          rw [hregs3 r hne0,
              hregs2 r (by unfold scratchReg at hr ⊢; omega),
              hregs1 r (by unfold scratchReg at hr ⊢; omega)]⟩
    | rstruct _ | nstruct _ _ | nfield _ _ | load32 _ =>
      simp [canCompileWord] at hcan

/-- Top-level register-stack single-word expression soundness theorem. -/
theorem compileWord_correct {σ : Type} (L : ProgLayout) (decls : List (DeclHOL 64)) (K : NatE)
    (hadm : (mkSubmission decls K).Admitted)
    (env : LocalEnv) (fw aw ed : Nat)
    (panSt : PanSemStateFiniteExact 64 σ) [DecidablePred panSt.memaddrs]
    (st : AsmState 64) (pc idx : Nat) (e : ExpHOL 64) (v : ValueHOL 64)
    (hrel : StateRel L decls K env fw aw ed panSt st)
    (hpc : st.pc = BitVec.ofNat 64 pc)
    (hcan : canCompileWord env idx e = true)
    (hwf : expWf L env e = true)
    (heval : panSt.evalHOLFinite e = some v)
    (hcode : CodeAt st.mem st.memDomain pc (compileWord L env idx e))
    (hrange : PcExecRange pc (progBytesLen (compileWord L env idx e))) :
    ∃ w : BitVec 64, flattenWords v = [w] ∧
      WordPost decls K st panSt.ffi pc idx (compileWord L env idx e) w :=
  compileWord_correct_aux L decls K hadm env fw aw ed panSt (sizeOf e) e (Nat.le_refl _)
    st pc idx v hrel hpc hcan hwf heval hcode hrange

end InitECandidate.Solver.PanDirect
