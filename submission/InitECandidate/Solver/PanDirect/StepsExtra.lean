import InitECandidate.Solver.PanDirect.Steps

/-!
# Multi-Word, Branch, Call, MMIO, and ExtCall Execution Lemmas

Extends `PanDirect/Steps.lean` with:
- `wordsStoredDown` / `wordsStoredUp` predicates for stack/local/heap multi-word values,
- `exec_pushWordsFrom`, `exec_popWordsTo`, `exec_popToRetRegs`, `exec_storeRetRegs`,
- `exec_addCarry`, `exec_jumpCmp_reg`, `exec_jumpCmpImm`,
- `exec_call_setup` + `exec_call_ret` (for constant-8-byte `emitCall`),
- `exec_mmioReadW`, `exec_mmioWriteW`, `exec_mmioWrite8`, and `exec_extCall_final`.
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.Basis.Pure.MlString
open Flapjack.Pancake.PanLang
open Flapjack.Compiler.Encoders.Asm
open Flapjack.Compiler.Encoders.AsmSem
open Flapjack.Compiler.Encoders.AsmProps
open Flapjack.Compiler.Encoders.RiscV.Target
open Flapjack.Compiler.Backend.LabToTarget
open Flapjack.Compiler.Backend.Semantics.TargetProps

set_option autoImplicit false

/-! ## Multi-word memory predicates -/

/-- `ws` stored downward: word `i` at `base - 8 * i` (used for stack and local slots). -/
def wordsStoredDown (mem : BitVec 64 → BitVec 8) (base : BitVec 64)
    (ws : List (BitVec 64)) : Prop :=
  ∀ (i : Nat) (hi : i < ws.length),
    wordStoredAt mem (base - BitVec.ofNat 64 (8 * i)) ws[i]

/-- `ws` stored upward: word `i` at `base + 8 * i` (used for Pancake heap `load`/`store`). -/
def wordsStoredUp (mem : BitVec 64 → BitVec 8) (base : BitVec 64)
    (ws : List (BitVec 64)) : Prop :=
  ∀ (i : Nat) (hi : i < ws.length),
    wordStoredAt mem (base + BitVec.ofNat 64 (8 * i)) ws[i]

theorem wordsStoredDown_nil (mem : BitVec 64 → BitVec 8) (base : BitVec 64) :
    wordsStoredDown mem base [] := by
  intro i hi; simp at hi

theorem wordsStoredDown_append {mem : BitVec 64 → BitVec 8} {base : BitVec 64}
    {ws1 ws2 : List (BitVec 64)}
    (h1 : wordsStoredDown mem base ws1)
    (h2 : wordsStoredDown mem (base - BitVec.ofNat 64 (8 * ws1.length)) ws2) :
    wordsStoredDown mem base (ws1 ++ ws2) := by
  intro i hi
  simp only [List.length_append] at hi
  by_cases hlt : i < ws1.length
  · rw [List.getElem_append_left hlt]
    exact h1 i hlt
  · have hge : ws1.length ≤ i := by omega
    rw [List.getElem_append_right hge]
    have hidx : i - ws1.length < ws2.length := by omega
    have hstep := h2 (i - ws1.length) hidx
    have haddr : base - BitVec.ofNat 64 (8 * ws1.length) -
        BitVec.ofNat 64 (8 * (i - ws1.length)) = base - BitVec.ofNat 64 (8 * i) := by
      rw [BitVec.sub_sub, ← BitVec.ofNat_add]
      congr 2; omega
    rwa [haddr] at hstep

theorem wordsStoredDown_congr {m1 m2 : BitVec 64 → BitVec 8} {base : BitVec 64}
    {ws : List (BitVec 64)}
    (h : wordsStoredDown m1 base ws)
    (heq : ∀ (i : Nat), i < ws.length → ∀ b : Nat, b < 8 →
      m2 (base - BitVec.ofNat 64 (8 * i) + BitVec.ofNat 64 b) =
      m1 (base - BitVec.ofNat 64 (8 * i) + BitVec.ofNat 64 b)) :
    wordsStoredDown m2 base ws := by
  intro i hi
  exact wordStoredAt_congr (h i hi) (heq i hi)

theorem wordsStoredUp_congr {m1 m2 : BitVec 64 → BitVec 8} {base : BitVec 64}
    {ws : List (BitVec 64)}
    (h : wordsStoredUp m1 base ws)
    (heq : ∀ (i : Nat), i < ws.length → ∀ b : Nat, b < 8 →
      m2 (base + BitVec.ofNat 64 (8 * i) + BitVec.ofNat 64 b) =
      m1 (base + BitVec.ofNat 64 (8 * i) + BitVec.ofNat 64 b)) :
    wordsStoredUp m2 base ws := by
  intro i hi
  exact wordStoredAt_congr (h i hi) (heq i hi)

/-! ## `addCarry`, `jumpCmp`, `emitJumpCmpImm`, `emitCall` execution lemmas -/

/-- Execute `.inst (.arith (.addCarry rsum rs1 rs2 rcarry))` (6 steps, 24 bytes):
computes `total = st.regs rs1 + st.regs rs2 + (if st.regs rcarry = 0 then 0 else 1)`,
writes low 64 bits to `rsum` and carry bit (`0` or `1`) to `rcarry`. -/
theorem exec_addCarry {σ : Type} (decls : List (DeclHOL 64)) (K : NatE)
    (st : AsmState 64) (io : HolFfiState σ) (pc : Nat)
    (rsum rs1 rs2 rcarry : Nat)
    (hok : AsmOkBase (mkSubmission decls K) st)
    (hpc : st.pc = BitVec.ofNat 64 pc)
    (hcode : CodeAt st.mem st.memDomain pc [.inst (.arith (.addCarry rsum rs1 rs2 rcarry))])
    (hrange : PcExecRange pc 24)
    (hrsum : asmRegOkExact rsum riscvConfig = true)
    (hrs1 : asmRegOkExact rs1 riscvConfig = true)
    (hrs2 : asmRegOkExact rs2 riscvConfig = true)
    (hrcarry : asmRegOkExact rcarry riscvConfig = true)
    (hne1 : rsum ≠ rs2) (hne2 : rsum ≠ rcarry) :
    let cin : Nat := if st.regs rcarry = 0 then 0 else 1
    let total := (st.regs rs1).toNat + (st.regs rs2).toNat + cin
    AsmRun (mkSubmission decls K) st io 6
      (updPc (BitVec.ofNat 64 (pc + 24))
        (updReg rcarry (if 2 ^ 64 ≤ total then 1 else 0)
          (updReg rsum (st.regs rs1 + st.regs rs2 + BitVec.ofNat 64 cin) st))) io := by
  have hsteps : instSteps (.inst (.arith (.addCarry rsum rs1 rs2 rcarry))) = 6 := rfl
  have hbytes : (riscvEnc (.inst (.arith (.addCarry rsum rs1 rs2 rcarry)))).length = 24 := by
    change instBytes _ = 24; rw [instBytes_eq_four_mul, hsteps]
  rw [← hsteps]
  apply AsmRun.step_eq (mkSubmission decls K) st _ io (.inst (.arith (.addCarry rsum rs1 rs2 rcarry)))
    hok.memDomain_eq.symm
    (pcExecRange_disjoint decls K st pc _ hpc (by rw [hbytes]; exact hrange))
    (by rw [hpc]; exact (codeAt_cons.mp hcode).1)
    hok.lr_eq hok.be_eq hok.align_eq
    (by
      have hsum : BitVec.ofNat 64 ((st.regs rs1).toNat + (st.regs rs2).toNat +
          if st.regs rcarry = 0 then 0 else 1) =
          st.regs rs1 + st.regs rs2 + BitVec.ofNat 64 (if st.regs rcarry = 0 then 0 else 1) := by
        rw [BitVec.ofNat_add, BitVec.ofNat_add, BitVec.ofNat_toNat, BitVec.ofNat_toNat,
          BitVec.setWidth_eq, BitVec.setWidth_eq]
      simp only [asmUpd, instUpd, arithUpd, readReg, hpc, hbytes, ← BitVec.ofNat_add]
      congr 2
      exact congrArg (fun v => updReg rsum v st) hsum)
    (by simp [updPc, updReg, hok.not_failed])
    (by
      simp only [asmOkExact, asmInstOkExact, asmArithOkExact, hrsum, hrs1, hrs2, hrcarry,
        Bool.and_true]
      simp [riscvConfig, hne1, hne2])

/-- Execute `.jumpCmp cmp rs1 (.reg rs2) off` at `pc`. -/
theorem exec_jumpCmp_reg {σ : Type} (decls : List (DeclHOL 64)) (K : NatE)
    (st : AsmState 64) (io : HolFfiState σ) (pc : Nat)
    (cmp : Cmp) (rs1 rs2 : Nat) (off : BitVec 64)
    (hok : AsmOkBase (mkSubmission decls K) st)
    (hpc : st.pc = BitVec.ofNat 64 pc)
    (hcode : CodeAt st.mem st.memDomain pc [.jumpCmp cmp rs1 (.reg rs2) off])
    (hrange : PcExecRange pc (instBytes (.jumpCmp cmp rs1 (.reg rs2) off)))
    (hrs1 : asmRegOkExact rs1 riscvConfig = true)
    (hrs2 : asmRegOkExact rs2 riscvConfig = true)
    (hoff : asmCjumpOffsetOkExact riscvConfig off = true) :
    let nextPc :=
      if wordCmpHOL cmp (st.regs rs1) (st.regs rs2) then
        BitVec.ofNat 64 pc + off
      else
        BitVec.ofNat 64 (pc + instBytes (.jumpCmp cmp rs1 (.reg rs2) off))
    AsmRun (mkSubmission decls K) st io (instSteps (.jumpCmp cmp rs1 (.reg rs2) off))
      (updPc nextPc st) io := by
  apply AsmRun.step_eq (mkSubmission decls K) st _ io (.jumpCmp cmp rs1 (.reg rs2) off)
    hok.memDomain_eq.symm
    (pcExecRange_disjoint decls K st pc _ hpc hrange)
    (by rw [hpc]; exact (codeAt_cons.mp hcode).1)
    hok.lr_eq hok.be_eq hok.align_eq
    (by
      simp only [asmUpd, jumpToOffset, readReg, regImm, hpc, instBytes, BitVec.ofNat_add]
      split <;> rfl)
    (by simp [updPc, hok.not_failed])
    (by simp [asmOkExact, asmCmpOkExact, asmRegImmOkExact, hrs1, hrs2, hoff])

theorem bv64_toInt_ofNat_of_lt {n : Nat} (h : n < 2 ^ 63) :
    (BitVec.ofNat 64 n).toInt = (n : Int) := by
  rw [BitVec.toInt_eq_toNat_cond, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]
  rw [if_pos (by omega)]

private theorem bv64_neg4092 : (-4092 : BitVec 64) = 18446744073709547524#64 := by decide
private theorem bv64_neg1048576 : (-1048576 : BitVec 64) = 18446744073708503040#64 := by decide

private theorem inSignedRange_4092_true (n : Nat) (h : n ≤ 4095) :
    inSignedRange (-4092) 4095 (BitVec.ofNat 64 n) = true := by
  unfold inSignedRange
  simp only [Bool.and_eq_true, BitVec.sle_eq_decide, decide_eq_true_eq]
  have h1 : (BitVec.ofNat 64 n).toInt = (n : Int) := bv64_toInt_ofNat_of_lt (by omega)
  have hlo : (-4092 : BitVec 64).toInt = -4092 := by decide
  have hhi : (4095 : BitVec 64).toInt = 4095 := by decide
  omega

private theorem inSignedRange_4092_false (n : Nat) (h1 : 4095 < n) (h2 : n < 2 ^ 63) :
    inSignedRange (-4092) 4095 (BitVec.ofNat 64 n) = false := by
  unfold inSignedRange
  simp only [Bool.and_eq_false_iff, BitVec.sle_eq_decide, decide_eq_false_iff_not]
  right
  have hto : (BitVec.ofNat 64 n).toInt = (n : Int) := bv64_toInt_ofNat_of_lt h2
  have hhi : (4095 : BitVec 64).toInt = 4095 := by decide
  omega

private theorem asmCjumpOffsetOk_nat (n : Nat) (h4 : n % 4 = 0) (hle : n ≤ 1048575) :
    asmCjumpOffsetOkExact riscvConfig (BitVec.ofNat 64 n) = true := by
  have hto : (BitVec.ofNat 64 n).toInt = (n : Int) := bv64_toInt_ofNat_of_lt (by omega)
  have hnat : (BitVec.ofNat 64 n).toNat = n := by
    rw [BitVec.toNat_ofNat]; exact Nat.mod_eq_of_lt (by omega)
  have hlo : (riscvConfig.cjumpOffset.1).toInt = -1048568 := by decide
  have hhi : (riscvConfig.cjumpOffset.2).toInt = 1048579 := by decide
  have hal : riscvConfig.codeAlignment = 2 := rfl
  simp only [asmCjumpOffsetOkExact, asmOffsetOkExact, asmAligned, hal,
    Bool.and_eq_true, decide_eq_true_eq]
  refine ⟨⟨?_, ?_⟩, ?_⟩
  · rw [hto, hlo]; omega
  · rw [hto, hhi]; omega
  · rw [hnat]; omega

/-- Exact byte length of `emitJumpCmpImm cmp reg imm skipBytes`. -/
theorem emitJumpCmpImm_bytes (cmp : Cmp) (reg : Nat) (imm : BitVec 64) (skipBytes : Nat)
    (hskip : skipBytes + 12 ≤ 1048575) :
    progBytesLen (emitJumpCmpImm cmp reg imm skipBytes) = jumpCmpImmBytes skipBytes := by
  unfold emitJumpCmpImm jumpCmpImmBytes
  split_ifs with h
  · have hr : inSignedRange 18446744073709547524#64 4095#64 (BitVec.ofNat 64 (skipBytes + 8)) = true := by
      rw [← bv64_neg4092]; exact inSignedRange_4092_true (skipBytes + 8) h
    cases cmp <;> simp [progBytesLen, riscvEnc, riscvAst, hr, riscvEncode]
  · have hr : inSignedRange 18446744073709547524#64 4095#64 (BitVec.ofNat 64 (skipBytes + 12)) = false := by
      rw [← bv64_neg4092]; exact inSignedRange_4092_false (skipBytes + 12) (by omega) (by omega)
    cases cmp <;> simp [progBytesLen, riscvEnc, riscvAst, hr, riscvEncode]

/-- Execute `emitJumpCmpImm cmp reg imm skipBytes` at `pc` (≤ 3 steps):
branches to `pc + jumpCmpImmBytes skipBytes + skipBytes` if `wordCmpHOL cmp (st.regs reg) imm`,
else falls through to `pc + jumpCmpImmBytes skipBytes`. -/
theorem exec_jumpCmpImm {σ : Type} (decls : List (DeclHOL 64)) (K : NatE)
    (st : AsmState 64) (io : HolFfiState σ) (pc : Nat)
    (cmp : Cmp) (reg : Nat) (imm : BitVec 64) (skipBytes : Nat)
    (hok : AsmOkBase (mkSubmission decls K) st)
    (hpc : st.pc = BitVec.ofNat 64 pc)
    (hcode : CodeAt st.mem st.memDomain pc (emitJumpCmpImm cmp reg imm skipBytes))
    (hrange : PcExecRange pc (jumpCmpImmBytes skipBytes))
    (hreg : asmRegOkExact reg riscvConfig = true)
    (himm : riscvValidImm (.inr cmp) imm = true)
    (hskip4 : skipBytes % 4 = 0)
    (hskip : skipBytes + 12 ≤ 1048575) :
    let jLen := jumpCmpImmBytes skipBytes
    let nextPc :=
      if wordCmpHOL cmp (st.regs reg) imm then
        BitVec.ofNat 64 (pc + jLen + skipBytes)
      else
        BitVec.ofNat 64 (pc + jLen)
    AsmRun (mkSubmission decls K) st io 3 (updPc nextPc st) io := by
  dsimp only
  unfold emitJumpCmpImm at hcode
  unfold jumpCmpImmBytes at hrange ⊢
  by_cases hle : skipBytes + 8 ≤ 4095
  · simp only [hle, ↓reduceIte] at hcode hrange ⊢
    have hr : inSignedRange 18446744073709547524#64 4095#64 (BitVec.ofNat 64 (skipBytes + 8)) = true := by
      rw [← bv64_neg4092]; exact inSignedRange_4092_true (skipBytes + 8) hle
    have hinstBytes : (riscvEnc (.jumpCmp cmp reg (.imm imm) (BitVec.ofNat 64 (skipBytes + 8)))).length = 8 := by
      cases cmp <;> simp [riscvEnc, riscvAst, hr, riscvEncode]
    have hinstSteps : instSteps (.jumpCmp cmp reg (.imm imm) (BitVec.ofNat 64 (skipBytes + 8))) = 2 := by
      have := instBytes_eq_four_mul (.jumpCmp cmp reg (.imm imm) (BitVec.ofNat 64 (skipBytes + 8)))
      change (riscvEnc _).length = 4 * _ at this; omega
    have hoffOk := asmCjumpOffsetOk_nat (skipBytes + 8) (by omega) (by omega)
    have hrun := AsmRun.step_eq (mkSubmission decls K) st
      (updPc (if wordCmpHOL cmp (st.regs reg) imm then BitVec.ofNat 64 (pc + 8 + skipBytes)
              else BitVec.ofNat 64 (pc + 8)) st)
      io (.jumpCmp cmp reg (.imm imm) (BitVec.ofNat 64 (skipBytes + 8)))
      hok.memDomain_eq.symm
      (pcExecRange_disjoint decls K st pc _ hpc (by rw [hinstBytes]; exact hrange))
      (by rw [hpc]; exact (codeAt_cons.mp hcode).1)
      hok.lr_eq hok.be_eq hok.align_eq
      (by
        simp only [asmUpd, jumpToOffset, readReg, regImm, hpc, hinstBytes]
        split
        · congr 1; rw [← BitVec.ofNat_add]; congr 1; omega
        · congr 1; rw [← BitVec.ofNat_add])
      (by simp [updPc, hok.not_failed])
      (by simp only [asmOkExact, asmCmpOkExact, asmRegImmOkExact, hreg, hoffOk]; exact himm)
    rw [hinstSteps] at hrun
    exact hrun.weaken (by omega)
  · rw [if_neg hle] at hcode hrange ⊢
    have hr : inSignedRange 18446744073709547524#64 4095#64 (BitVec.ofNat 64 (skipBytes + 12)) = false := by
      rw [← bv64_neg4092]; exact inSignedRange_4092_false (skipBytes + 12) (by omega) (by omega)
    have hinstBytes : (riscvEnc (.jumpCmp cmp reg (.imm imm) (BitVec.ofNat 64 (skipBytes + 12)))).length = 12 := by
      cases cmp <;> simp [riscvEnc, riscvAst, hr, riscvEncode]
    have hinstSteps : instSteps (.jumpCmp cmp reg (.imm imm) (BitVec.ofNat 64 (skipBytes + 12))) = 3 := by
      have := instBytes_eq_four_mul (.jumpCmp cmp reg (.imm imm) (BitVec.ofNat 64 (skipBytes + 12)))
      change (riscvEnc _).length = 4 * _ at this; omega
    have hoffOk := asmCjumpOffsetOk_nat (skipBytes + 12) (by omega) (by omega)
    have hrun := AsmRun.step_eq (mkSubmission decls K) st
      (updPc (if wordCmpHOL cmp (st.regs reg) imm then BitVec.ofNat 64 (pc + 12 + skipBytes)
              else BitVec.ofNat 64 (pc + 12)) st)
      io (.jumpCmp cmp reg (.imm imm) (BitVec.ofNat 64 (skipBytes + 12)))
      hok.memDomain_eq.symm
      (pcExecRange_disjoint decls K st pc _ hpc (by rw [hinstBytes]; exact hrange))
      (by rw [hpc]; exact (codeAt_cons.mp hcode).1)
      hok.lr_eq hok.be_eq hok.align_eq
      (by
        simp only [asmUpd, jumpToOffset, readReg, regImm, hpc, hinstBytes]
        split
        · congr 1; rw [← BitVec.ofNat_add]; congr 1; omega
        · congr 1; rw [← BitVec.ofNat_add])
      (by simp [updPc, hok.not_failed])
      (by simp only [asmOkExact, asmCmpOkExact, asmRegImmOkExact, hreg, hoffOk]; exact himm)
    rw [hinstSteps] at hrun
    exact hrun.weaken (by omega)

/-- Execute `emitCall curPc targetPc` (1 or 2 steps), setting `R_RA` to either `curPc + 4`
(followed by `nopInst` leading to `curPc + 8`) or `curPc + 8`, and jumping to `targetPc`.
Returned helper `retStep` bridges returning to `R_RA` into arriving at `curPc + 8` in ≤ 1 step! -/
theorem exec_emitCall {σ : Type} (decls : List (DeclHOL 64)) (K : NatE)
    (st : AsmState 64) (io : HolFfiState σ) (curPc targetPc : Nat)
    (hok : AsmOkBase (mkSubmission decls K) st)
    (hpc : st.pc = BitVec.ofNat 64 curPc)
    (hcode : CodeAt st.mem st.memDomain curPc (emitCall curPc targetPc))
    (hrange : PcExecRange curPc 8)
    (hoffOk : asmJumpOffsetOkExact riscvConfig
      (BitVec.ofNat 64 targetPc - BitVec.ofNat 64 curPc) = true) :
    ∃ retPc : Nat, (retPc = curPc + 4 ∨ retPc = curPc + 8) ∧
      AsmRun (mkSubmission decls K) st io 2
        (updPc (BitVec.ofNat 64 targetPc) (updReg R_RA (BitVec.ofNat 64 retPc) st)) io ∧
      (∀ (st' : AsmState 64) (io' : HolFfiState σ),
        AsmOkBase (mkSubmission decls K) st' →
        st'.pc = BitVec.ofNat 64 retPc →
        CodeAt st'.mem st'.memDomain curPc (emitCall curPc targetPc) →
        AsmRun (mkSubmission decls K) st' io' 1
          (updPc (BitVec.ofNat 64 (curPc + 8)) st') io') := by
  unfold emitCall at hcode
  dsimp only at hcode
  set off : BitVec 64 := BitVec.ofNat 64 targetPc - BitVec.ofNat 64 curPc
  have hpcTarget : BitVec.ofNat 64 curPc + off = BitVec.ofNat 64 targetPc := by
    dsimp only [off]
    apply BitVec.eq_of_toNat_eq
    simp only [BitVec.toNat_add, BitVec.toNat_sub]
    omega
  by_cases hnear : inSignedRange (-1048576) 1048575 off = true
  · simp only [hnear, ↓reduceIte] at hcode
    have hnear' : inSignedRange 18446744073708503040#64 1048575#64 off = true := by
      rwa [← bv64_neg1048576]
    obtain ⟨hcCall, hcNop⟩ := codeAt_cons.mp hcode
    have hcallBytes : (riscvEnc (.call off)).length = 4 := by
      simp [riscvEnc, riscvAst, hnear', riscvEncode]
    have hcallSteps : instSteps (.call off) = 1 := by
      have := instBytes_eq_four_mul (.call off)
      change (riscvEnc _).length = 4 * _ at this; omega
    refine ⟨curPc + 4, Or.inl rfl, ?_, ?_⟩
    · have hrun := AsmRun.step_eq (mkSubmission decls K) st
        (updPc (BitVec.ofNat 64 targetPc) (updReg R_RA (BitVec.ofNat 64 (curPc + 4)) st))
        io (.call off)
        hok.memDomain_eq.symm
        (pcExecRange_disjoint decls K st curPc _ hpc
          (by rw [hcallBytes]; exact pcExecRange_sub hrange (Nat.le_refl _) (by omega)))
        (by rw [hpc]; exact hcCall)
        hok.lr_eq hok.be_eq hok.align_eq
        (by
          dsimp only [asmUpd, jumpToOffset, updPc, updReg]
          rw [hpc, hok.lr_eq, hcallBytes, ← BitVec.ofNat_add, hpcTarget]
          rfl)
        (by simp [updPc, updReg, hok.not_failed])
        (by simp only [asmOkExact, hoffOk, Bool.and_true]; decide)
      exact hrun.weaken (by omega)
    · intro st' io' hok' hpc' hcode'
      change CodeAt st'.mem st'.memDomain curPc
        (if inSignedRange (-1048576) 1048575 off then [.call off, nopInst] else [.call off]) at hcode'
      rw [if_pos hnear] at hcode'
      obtain ⟨_, hcNop'⟩ := codeAt_cons.mp hcode'
      have hcb : instBytes (.call off) = 4 := hcallBytes
      rw [hcb] at hcNop'
      have hnopRun := exec_binop_reg decls K st' io' (curPc + 4) .or R_T0 R_T0 R_T0
        hok' hpc' hcNop' (pcExecRange_sub hrange (by omega) (by omega))
        (by decide) (by decide) (by decide)
      have hid : binopUpd R_T0 .or (st'.regs R_T0) (st'.regs R_T0) st' = st' := by
        cases st' with
        | mk regs fpRegs mem memDomain pc0 lr align be failed =>
          simp only [binopUpd, updReg, BitVec.or_self]
          congr 1; funext r; split_ifs with hr
          · rw [hr]
          · rfl
      rw [hid] at hnopRun
      simpa only [show curPc + 4 + 4 = curPc + 8 by omega] using hnopRun
  · rw [if_neg hnear] at hcode
    have hnear' : inSignedRange 18446744073708503040#64 1048575#64 off = false := by
      rw [← bv64_neg1048576]; exact Bool.eq_false_iff.mpr hnear
    have hcallBytes : (riscvEnc (.call off)).length = 8 := by
      simp [riscvEnc, riscvAst, hnear', riscvEncode]
    have hcallSteps : instSteps (.call off) = 2 := by
      have := instBytes_eq_four_mul (.call off)
      change (riscvEnc _).length = 4 * _ at this; omega
    refine ⟨curPc + 8, Or.inr rfl, ?_, ?_⟩
    · have hrun := AsmRun.step_eq (mkSubmission decls K) st
        (updPc (BitVec.ofNat 64 targetPc) (updReg R_RA (BitVec.ofNat 64 (curPc + 8)) st))
        io (.call off)
        hok.memDomain_eq.symm
        (pcExecRange_disjoint decls K st curPc _ hpc (by rw [hcallBytes]; exact hrange))
        (by rw [hpc]; exact (codeAt_cons.mp hcode).1)
        hok.lr_eq hok.be_eq hok.align_eq
        (by
          dsimp only [asmUpd, jumpToOffset, updPc, updReg]
          rw [hpc, hok.lr_eq, hcallBytes, ← BitVec.ofNat_add, hpcTarget]
          rfl)
        (by simp [updPc, updReg, hok.not_failed])
        (by simp only [asmOkExact, hoffOk, Bool.and_true]; decide)
      exact hrun.weaken (by omega)
    · intro st' io' _ hpc' _
      have heq : updPc (BitVec.ofNat 64 (curPc + 8)) st' = st' := by
        cases st'; simp_all [updPc]
      rw [heq]
      exact (AsmRun.refl _ _ _).weaken (by omega)

end InitECandidate.Solver.PanDirect
