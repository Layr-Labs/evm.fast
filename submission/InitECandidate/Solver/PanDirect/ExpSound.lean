import InitECandidate.Solver.PanDirect.WordExpProof

/-!
# Soundness of `compileExp`, `compileExpList`, and `compileOpRest`

Proves `compileExp_correct`, `compileExpList_correct`, and `compileOpRest_correct`
by structural induction on `ExpHOL 64`.
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.Basis.Pure.MlString
open Flapjack.Pancake.PanLang
open Flapjack.Compiler.Encoders.Asm
open Flapjack.Compiler.Encoders.AsmSem
open Flapjack.Compiler.Encoders.RiscV.Target
open Flapjack.Compiler.Backend.LabToTarget

set_option autoImplicit false

/-- Helper: `listIdxOf g gs = some idx` implies `gs[idx]? = some g`. -/
theorem listIdxOf_getElem? {α : Type} [DecidableEq α] {g : α} {gs : List α} {idx : Nat}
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

/-- Helper: `asmAddrOffsetOkExact` for global index `idx < globalsWords` (`8 * idx ≤ 528 ≤ 2047`). -/
theorem globalOffset_ok (idx : Nat) (h : idx < globalsWords) :
    asmAddrOffsetOkExact riscvConfig (BitVec.ofNat 64 (8 * idx)) = true := by
  simp only [asmAddrOffsetOkExact, asmOffsetOkExact, asmAligned,
    Bool.and_eq_true, decide_eq_true_eq]
  simp only [globalsWords] at h
  have h1 : (BitVec.ofNat 64 (8 * idx)).toInt = (8 * idx : Int) :=
    bv64_toInt_ofNat_of_lt (by omega)
  have hlo : (riscvConfig.addrOffset.1).toInt = -2048 := by decide
  have hhi : (riscvConfig.addrOffset.2).toInt = 2047 := by decide
  exact ⟨⟨by omega, by omega⟩, by change _ % 1 = 0; exact Nat.mod_one _⟩

/-- Helper: `asmAddrOffsetOkExact` for heap word index `i < 8` (`8 * i ≤ 56 ≤ 2047`). -/
theorem heapWordOffset_ok (i : Nat) (h : i < 8) :
    asmAddrOffsetOkExact riscvConfig (BitVec.ofInt 64 (0 + 8 * (i : Int))) = true := by
  have h8 : i = 0 ∨ i = 1 ∨ i = 2 ∨ i = 3 ∨ i = 4 ∨ i = 5 ∨ i = 6 ∨ i = 7 := by omega
  rcases h8 with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl <;> decide

/-- Helper: `wordShiftHOL op w1 w2.toNat = some w` implies `w2.toNat < 64` and `wordShift op w1 w2.toNat = w`. -/
theorem wordShiftHOL_some_eq {op : Shift} {w1 w2 w : BitVec 64}
    (h : wordShiftHOL op w1 w2.toNat = some w) :
    w2.toNat < 64 ∧ wordShift op w1 w2.toNat = w := by
  unfold wordShiftHOL at h
  split_ifs at h with hok
  refine ⟨by omega, ?_⟩
  cases op <;> simp only [Option.some.injEq] at h <;> simpa [wordShift] using h

private theorem fieldWordOffset_getElem? (shs : List ShapeHOL) (idx woff : Nat) (fsh : ShapeHOL)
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

private theorem fieldWordOffset_le (shs : List ShapeHOL) (idx woff : Nat) (fsh : ShapeHOL)
    (hf : fieldWordOffset shs idx = some (woff, fsh)) :
    woff + shapeWords fsh ≤ shapeWords (.comb shs) := by
  induction shs generalizing idx woff fsh with
  | nil => simp [fieldWordOffset] at hf
  | cons s ss ih =>
    cases idx with
    | zero =>
      simp only [fieldWordOffset, Option.some.injEq, Prod.mk.injEq] at hf
      rcases hf with ⟨rfl, rfl⟩
      simp [shapeWords_comb]
    | succ k =>
      simp only [fieldWordOffset] at hf
      cases hf2 : fieldWordOffset ss k with
      | none => simp [hf2] at hf
      | some p2 =>
        simp only [hf2, Option.some.injEq, Prod.mk.injEq] at hf
        rcases hf with ⟨rfl, rfl⟩
        have hsub := ih k p2.1 p2.2 hf2
        simp only [shapeWords_comb, List.map_cons, List.sum_cons] at hsub ⊢
        omega

/-- Helper: executing `Exp.cmp` mid-program `[.inst (.const R_T2 1), .jumpCmp cmp R_T0 (.reg R_T1) skipOff, .inst (.const R_T2 0)]`
computes `(if wordCmpHOL cmp w1 w2 then 1 else 0)` in `R_T2`. -/
theorem exec_cmp_mid {σ : Type} (decls : List (DeclHOL 64)) (K : NatE)
    (st : AsmState 64) (io : HolFfiState σ) (pc : Nat)
    (cmp : Cmp) (w1 w2 : BitVec 64)
    (hok : AsmOkBase (mkSubmission decls K) st)
    (hpc : st.pc = BitVec.ofNat 64 pc)
    (ht0 : st.regs R_T0 = w1) (ht1 : st.regs R_T1 = w2)
    (hcode : CodeAt st.mem st.memDomain pc
      [ .inst (.const R_T2 1),
        .jumpCmp cmp R_T0 (.reg R_T1) (BitVec.ofNat 64 (cmpInstBytes cmp + 4)),
        .inst (.const R_T2 0) ])
    (hrange : PcExecRange pc (progBytesLen
      [ .inst (.const R_T2 1),
        .jumpCmp cmp R_T0 (.reg R_T1) (BitVec.ofNat 64 (cmpInstBytes cmp + 4)),
        .inst (.const R_T2 0) ])) :
    let prog :=
      [ .inst (.const R_T2 1),
        .jumpCmp cmp R_T0 (.reg R_T1) (BitVec.ofNat 64 (cmpInstBytes cmp + 4)),
        .inst (.const R_T2 0) ]
    ∃ st' : AsmState 64,
      AsmRun (mkSubmission decls K) st io (progStepsLen prog) st' io ∧
      AsmOkBase (mkSubmission decls K) st' ∧
      st'.pc = BitVec.ofNat 64 (pc + progBytesLen prog) ∧
      st'.mem = st.mem ∧
      st'.regs R_SP = st.regs R_SP ∧
      st'.regs R_T2 = (if wordCmpHOL cmp w1 w2 then 1 else 0) ∧
      ExpRegsPreserved st.regs st'.regs := by
  intro prog
  have hc1B : instBytes (.inst (.const R_T2 1)) = 4 := by decide
  have hc1S : instSteps (.inst (.const R_T2 1)) = 1 := by decide
  have hc0B : instBytes (.inst (.const R_T2 0)) = 4 := by decide
  have hc0S : instSteps (.inst (.const R_T2 0)) = 1 := by decide
  have hjB : instBytes (.jumpCmp cmp R_T0 (.reg R_T1) (BitVec.ofNat 64 (cmpInstBytes cmp + 4))) =
      cmpInstBytes cmp := by
    cases cmp <;> decide
  have hjS : instSteps (.jumpCmp cmp R_T0 (.reg R_T1) (BitVec.ofNat 64 (cmpInstBytes cmp + 4))) =
      cmpInstBytes cmp / 4 := by
    cases cmp <;> decide
  have hprogB : progBytesLen prog = 4 + cmpInstBytes cmp + 4 := by
    simp only [prog, progBytesLen_cons, progBytesLen_nil, hc1B, hjB, hc0B]; omega
  have hprogS : progStepsLen prog = 1 + cmpInstBytes cmp / 4 + 1 := by
    simp only [prog, progStepsLen_cons, progStepsLen_nil, hc1S, hjS, hc0S]; omega
  rw [hprogB] at hrange
  obtain ⟨hc1, hrest1⟩ := codeAt_cons.mp hcode
  rw [hc1B] at hrest1
  obtain ⟨hcJ, hrest2⟩ := codeAt_cons.mp hrest1
  rw [hjB] at hrest2
  -- Step 1: `const R_T2 1`
  have hrun1 := exec_const decls K st io pc R_T2 1 hok hpc
    (codeAt_cons.mpr ⟨hc1, codeAt_nil _ _ _⟩)
    (by rw [hc1B]; exact pcExecRange_sub hrange (Nat.le_refl _) (by omega)) (by decide)
  rw [hc1B, hc1S] at hrun1
  let st1 := updPc (BitVec.ofNat 64 (pc + 4)) (updReg R_T2 1 st)
  have hok1 : AsmOkBase (mkSubmission decls K) st1 :=
    ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩
  -- Step 2: `jumpCmp cmp R_T0 (.reg R_T1) (cmpInstBytes cmp + 4)`
  have hoffOk : asmCjumpOffsetOkExact riscvConfig (BitVec.ofNat 64 (cmpInstBytes cmp + 4)) = true := by
    cases cmp <;> decide
  have hrun2 := exec_jumpCmp_reg decls K st1 io (pc + 4) cmp R_T0 R_T1
    (BitVec.ofNat 64 (cmpInstBytes cmp + 4)) hok1 rfl
    (codeAt_cons.mpr ⟨hcJ, codeAt_nil _ _ _⟩)
    (by rw [hjB]; exact pcExecRange_sub hrange (by omega) (by omega))
    (by decide) (by decide) hoffOk
  rw [hjB, hjS] at hrun2
  have ht0_1 : st1.regs R_T0 = w1 := by simpa [st1, updPc, updReg, R_T0, R_T2] using ht0
  have ht1_1 : st1.regs R_T1 = w2 := by simpa [st1, updPc, updReg, R_T1, R_T2] using ht1
  rw [ht0_1, ht1_1] at hrun2
  by_cases hcmp : wordCmpHOL cmp w1 w2 = true
  · -- Branch taken: skips `const R_T2 0`, lands directly at `pc + 4 + cmpInstBytes cmp + 4`!
    rw [if_pos hcmp] at hrun2
    let st2 := updPc (BitVec.ofNat 64 (pc + 4) + BitVec.ofNat 64 (cmpInstBytes cmp + 4)) st1
    have hpc2 : st2.pc = BitVec.ofNat 64 (pc + progBytesLen prog) := by
      simp only [st2, updPc, ← BitVec.ofNat_add, hprogB]; congr 1; omega
    have h12 := (AsmRun.trans hrun1 hrun2).weaken (b2 := progStepsLen prog) (by rw [hprogS]; omega)
    refine ⟨st2, h12, ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩,
      hpc2, rfl, by simp [st2, st1, updPc, updReg, R_SP, R_T2],
      by simp [st2, st1, updPc, updReg, hcmp],
      fun r hlo _ _ _ => by
        have hne : r ≠ R_T2 := by unfold R_T2; omega
        simp [st2, st1, updPc, updReg, hne]⟩
  · -- Branch not taken: executes `const R_T2 0`
    have hcmpF : wordCmpHOL cmp w1 w2 = false := Bool.eq_false_iff.mpr hcmp
    rw [if_neg hcmp] at hrun2
    let st2 := updPc (BitVec.ofNat 64 (pc + 4 + cmpInstBytes cmp)) st1
    have hok2 : AsmOkBase (mkSubmission decls K) st2 :=
      ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩
    have hrun3 := exec_const decls K st2 io (pc + 4 + cmpInstBytes cmp) R_T2 0 hok2 rfl
      hrest2 (by rw [hc0B]; exact pcExecRange_sub hrange (by omega) (by omega)) (by decide)
    rw [hc0B, hc0S] at hrun3
    let st3 := updPc (BitVec.ofNat 64 (pc + 4 + cmpInstBytes cmp + 4)) (updReg R_T2 0 st2)
    have h123 := AsmRun.trans (AsmRun.trans hrun1 hrun2) hrun3
    rw [← hprogS] at h123
    refine ⟨st3, h123, ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩,
      by simp [st3, updPc, hprogB, Nat.add_assoc], rfl,
      by simp [st3, st2, st1, updPc, updReg, R_SP, R_T2],
      by simp [st3, updPc, updReg, hcmpF],
      fun r hlo _ _ _ => by
        have hne : r ≠ R_T2 := by unfold R_T2; omega
        simp [st3, st2, st1, updPc, updReg, hne]⟩

set_option maxHeartbeats 800000 in
/-- **Main Expression Compiler Soundness Theorem.**
Executes `compileExp L env e` in `≤ progStepsLen (compileExp L env e)` RISC-V steps,
pushing `flattenWords v` downward onto the stack and preserving all non-scratch
registers and all memory outside `[R_SP - 8 * expStackNeed env e, R_SP)`. -/
theorem compileExp_correct {σ : Type} (L : ProgLayout) (decls : List (DeclHOL 64)) (K : NatE)
    (hadm : (mkSubmission decls K).Admitted)
    (env : LocalEnv) (fw aw ed : Nat)
    (panSt : PanSemStateFiniteExact 64 σ) (st : AsmState 64)
    (pc : Nat) (e : ExpHOL 64) (v : ValueHOL 64)
    [DecidablePred panSt.memaddrs]
    (hrel : StateRel L decls K env fw aw ed panSt st)
    (hpc : st.pc = BitVec.ofNat 64 pc)
    (hcode : CodeAt st.mem st.memDomain pc (compileExp L env e))
    (hrange : PcExecRange pc (progBytesLen (compileExp L env e)))
    (hwf : expWf L env e = true)
    (hroom : stackStart + 8 * (fw + ed + expStackNeed env e) ≤ (st.regs R_FP).toNat)
    (heval : panSt.evalHOLFinite e = some v) :
    ExpPost decls K st panSt.ffi pc (compileExp L env e) (expStackNeed env e) (flattenWords v) := by
  have hspOk := stateRel_stackOk hrel hroom
  have hsp_toNat : (st.regs R_SP).toNat = (st.regs R_FP).toNat - 8 * (fw + ed) := by
    rw [hrel.spEq]
    have hle : 8 * (fw + ed) ≤ (st.regs R_FP).toNat := by
      simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hroom; omega
    have hlt : 8 * (fw + ed) < 2 ^ 64 := by have := (st.regs R_FP).isLt; omega
    rw [BitVec.toNat_sub_of_le (by simp [BitVec.le_def, BitVec.toNat_ofNat, Nat.mod_eq_of_lt hlt]; omega),
      BitVec.toNat_ofNat, Nat.mod_eq_of_lt hlt]
  by_cases hcan : canCompileWord env 0 e = true
  · rw [compileExp, if_pos hcan] at hcode hrange ⊢
    have hneedPos : 1 ≤ expStackNeed env e := by
      have hle := expOutWords_le_stackNeed L env e hwf
      obtain ⟨sh, hi, hsh, hfl⟩ := evalHOLFinite_shape hrel e hwf v heval
      have hlen : (flattenWords v).length = expOutWords env e := by
        rw [flattenWords_length_eq_shapeWords v (by rw [hsh]; exact hfl), hsh]; simp [expOutWords, hi]
      rw [codeAt_append] at hcode; rw [progBytesLen_append] at hrange
      obtain ⟨w, hfw, _⟩ := compileWord_correct L decls K hadm env fw aw ed panSt st pc 0 e v
        hrel hpc hcan hwf heval hcode.1 (pcExecRange_sub hrange (Nat.le_refl _) (by omega))
      rw [hfw] at hlen; simp only [List.length_singleton] at hlen; omega
    have hcode' := hcode; rw [codeAt_append] at hcode'
    have hrange' := hrange; rw [progBytesLen_append] at hrange'
    obtain ⟨w, hfw, hwp⟩ := compileWord_correct L decls K hadm env fw aw ed panSt st pc 0 e v
      hrel hpc hcan hwf heval hcode'.1 (pcExecRange_sub hrange' (Nat.le_refl _) (by omega))
    rw [hfw]
    exact wordPost_to_expPost hadm hrel.okBase hneedPos hspOk hcode hrange hwp
  rw [compileExp, if_neg hcan] at hcode hrange ⊢
  revert hcan
  match hEq : e with
  | .const _ | .topAddr | .bytesInWord | .baseAddr | .var .global _ =>
    intro hcan; simp [canCompileWord] at hcan
  | .var .local x =>
    intro _
    simp only [expWf, Option.isSome_iff_exists] at hwf
    obtain ⟨slot, hsl⟩ := hwf
    obtain ⟨v0, hv0, hsh0, hws0⟩ := hrel.locals.2.2 x slot hsl
    have hslotIn := hrel.locals.1 slot (List.mem_of_find?_eq_some hsl)
    simp only [PanSemStateFiniteExact.evalHOLFinite, evalHOLExact,
      PanSemStateFiniteExact.toExact, hv0, Option.some.injEq] at heval
    subst v0
    have hlen : (flattenWords v).length = shapeWords slot.shape := by
      rw [flattenWords_length_eq_shapeWords v (by rw [hsh0]; exact hslotIn.1), hsh0]
    simp only [compileExpStack, hsl, expStackNeed] at hcode hrange hspOk ⊢
    rw [← hlen] at hcode hrange hspOk ⊢
    have hbEq := emitPushWordsFrom_bytes R_FP slot.fpOffset (-8) (flattenWords v).length
    have hsEq : progStepsLen (emitPushWordsFrom R_FP slot.fpOffset (-8) (flattenWords v).length) =
        3 * (flattenWords v).length := by
      have := progBytesLen_eq_four_mul_steps (emitPushWordsFrom R_FP slot.fpOffset (-8) (flattenWords v).length)
      rw [hbEq] at this; omega
    obtain ⟨mem', t1', hrun, hwords', hpres'⟩ :=
      exec_pushWordsFrom decls K hadm st panSt.ffi pc R_FP slot.fpOffset (-8) (flattenWords v) 0
        hrel.okBase hpc hcode (by rwa [hbEq] at hrange)
        (by decide) (by decide) (by decide) (by simpa using hspOk)
        (by
          intro i hi
          have hi' : i < shapeWords slot.shape := by omega
          obtain ⟨hoffOk, hbounds, hmod8⟩ := hslotIn.2 i hi'
          have hoff_eq : slot.fpOffset + -8 * (i : Int) = slot.fpOffset - 8 * (i : Int) := by ring
          rw [hoff_eq]
          have haddr_eq : st.regs R_FP + BitVec.ofInt 64 (slot.fpOffset - 8 * (i : Int)) =
              st.regs R_FP + BitVec.ofInt 64 slot.fpOffset - BitVec.ofNat 64 (8 * i) := by
            bv_omega
          -- Compute `.toNat` of slot address
          set delta : Int := slot.fpOffset - 8 * (i : Int)
          have haddr_bounds : (st.regs R_FP + BitVec.ofInt 64 delta).toNat % 8 = 0 ∧
              stackStart ≤ (st.regs R_FP + BitVec.ofInt 64 delta).toNat ∧
              (st.regs R_FP + BitVec.ofInt 64 delta).toNat + 8 ≤ ramEnd ∧
              (st.regs R_SP).toNat ≤ (st.regs R_FP + BitVec.ofInt 64 delta).toNat := by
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
              rw [BitVec.toNat_sub_of_le (by simp [BitVec.le_def, BitVec.toNat_ofNat, Nat.mod_eq_of_lt hlt64]; omega),
                BitVec.toNat_ofNat, Nat.mod_eq_of_lt hlt64]
              omega
            · have hbv : BitVec.ofInt 64 delta = BitVec.ofNat 64 delta.toNat := by
                apply BitVec.eq_of_toNat_eq
                simp [BitVec.toNat_ofInt, BitVec.toNat_ofNat]; omega
              rw [hbv, BitVec.toNat_add, BitVec.toNat_ofNat]
              have hlt64 : delta.toNat < 2 ^ 64 := by
                simp only [ramEnd, ramStart, ramSize] at hfpB; omega
              have hsum : (st.regs R_FP).toNat + delta.toNat < 2 ^ 64 := by
                simp only [ramEnd, ramStart, ramSize] at hfpB; omega
              rw [Nat.mod_eq_of_lt hlt64, Nat.mod_eq_of_lt hsum]
              omega
          refine ⟨hoffOk, haddr_bounds.1, ?_, ?_, Or.inr haddr_bounds.2.2.2⟩
          · intro b hb
            rw [hrel.okBase.memDomain_eq]
            apply stackByte_in_programDomain _ hadm
            unfold inStackBytes
            rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64)]
            have hlt64 : (st.regs R_FP + BitVec.ofInt 64 delta).toNat + b < 2 ^ 64 := by
              simp only [ramEnd, ramStart, ramSize] at haddr_bounds; omega
            rw [Nat.mod_eq_of_lt hlt64]; omega
          · rw [haddr_eq]; exact hws0 i hi)
    have hrun' : AsmRun (mkSubmission decls K) st panSt.ffi
        (progStepsLen (emitPushWordsFrom R_FP slot.fpOffset (-8) (flattenWords v).length))
        (updPc (BitVec.ofNat 64 (pc + 12 * (flattenWords v).length))
          { updReg R_SP (st.regs R_SP - BitVec.ofNat 64 (8 * (flattenWords v).length))
              (updReg R_T1 t1' st) with mem := mem' }) panSt.ffi := by
      rw [hsEq]; exact hrun
    refine ⟨_, hrun',
      ⟨hrel.okBase.memDomain_eq, hrel.okBase.lr_eq, hrel.okBase.be_eq, hrel.okBase.align_eq,
        hrel.okBase.not_failed⟩,
      by rw [hbEq]; rfl, by simp only [updPc, updReg, ↓reduceIte],
      fun r hlo _ _ hspNe => by
        have h1 : r ≠ R_T1 := by unfold R_T1; omega
        simp [updPc, updReg, hspNe, h1],
      hwords', hpres'⟩
  | .rfield idx inner =>
    intro _
    cases inner with
    | var vk x =>
      cases vk with
      | «local» =>
        simp only [expWf] at hwf
        cases hsl : env.lookup x with
        | none => simp [hsl] at hwf
        | some slot =>
          rw [hsl] at hwf; dsimp only at hwf
          cases hsh : slot.shape with
          | one | named _ => simp [hsh] at hwf
          | comb shs =>
            rw [hsh] at hwf; dsimp only at hwf
            cases hf : fieldWordOffset shs idx with
            | none => simp [hf] at hwf
            | some pair =>
              obtain ⟨woff, fsh⟩ := pair
              obtain ⟨v0, hv0, hsh0, hws0⟩ := hrel.locals.2.2 x slot hsl
              have hslotIn := hrel.locals.1 slot (List.mem_of_find?_eq_some hsl)
              rw [hsh] at hsh0
              have hflat_shs : ∀ s ∈ shs, isFlatShape s = true := by
                have hf1 := hslotIn.1
                rw [hsh, isFlatShape_comb, List.all_eq_true] at hf1
                exact hf1
              simp only [PanSemStateFiniteExact.evalHOLFinite, evalHOLExact,
                PanSemStateFiniteExact.toExact, hv0] at heval
              cases v0 with
              | val _ | nStruct _ _ => simp at heval
              | rStruct vs =>
                simp only [shapeOfHOLExact, ShapeHOL.comb.injEq] at hsh0
                obtain ⟨hsh_v, hget_v⟩ := fieldWordOffset_flatten_getElem? hflat_shs hsh0 heval hf
                have hgetSh : shs[idx]? = some fsh := fieldWordOffset_getElem? shs idx woff fsh hf
                have hflat_fsh : isFlatShape fsh = true :=
                  hflat_shs fsh (List.mem_of_getElem? hgetSh)
                have hlen_v : (flattenWords v).length = shapeWords fsh := by
                  rw [flattenWords_length_eq_shapeWords v (by rw [hsh_v]; exact hflat_fsh), hsh_v]
                have hlen_vs : (flattenWords (.rStruct vs)).length = shapeWords (.comb shs) := by
                  rw [flattenWords_length_eq_shapeWords (.rStruct vs)
                    (by simp only [shapeOfHOLExact, hsh0, isFlatShape_comb, List.all_eq_true]; exact hflat_shs)]
                  simp [shapeOfHOLExact, hsh0]
                have hwoff_le : woff + shapeWords fsh ≤ shapeWords (.comb shs) :=
                  fieldWordOffset_le shs idx woff fsh hf
                simp only [compileExpStack, hsl, hsh, hf, expStackNeed] at hcode hrange hspOk ⊢
                rw [← hlen_v] at hcode hrange hspOk ⊢
                have hbEq := emitPushWordsFrom_bytes R_FP (slot.fpOffset - 8 * (woff : Int)) (-8) (flattenWords v).length
                have hsEq : progStepsLen (emitPushWordsFrom R_FP (slot.fpOffset - 8 * (woff : Int)) (-8) (flattenWords v).length) =
                    3 * (flattenWords v).length := by
                  have := progBytesLen_eq_four_mul_steps
                    (emitPushWordsFrom R_FP (slot.fpOffset - 8 * (woff : Int)) (-8) (flattenWords v).length)
                  rw [hbEq] at this; omega
                obtain ⟨mem', t1', hrun, hwords', hpres'⟩ :=
                  exec_pushWordsFrom decls K hadm st panSt.ffi pc R_FP
                    (slot.fpOffset - 8 * (woff : Int)) (-8) (flattenWords v) 0
                    hrel.okBase hpc hcode (by rwa [hbEq] at hrange)
                    (by decide) (by decide) (by decide) (by simpa using hspOk)
                    (by
                      intro i hi
                      have hwi : woff + i < shapeWords (.comb shs) := by omega
                      obtain ⟨hoffOk, hbounds, hmod8⟩ := hslotIn.2 (woff + i) (by rw [hsh]; exact hwi)
                      have hoff_eq : slot.fpOffset - 8 * (woff : Int) + -8 * (i : Int) =
                          slot.fpOffset - 8 * ((woff + i : Nat) : Int) := by push_cast; ring
                      rw [hoff_eq]
                      set delta : Int := slot.fpOffset - 8 * ((woff + i : Nat) : Int)
                      have haddr_bounds : (st.regs R_FP + BitVec.ofInt 64 delta).toNat % 8 = 0 ∧
                          stackStart ≤ (st.regs R_FP + BitVec.ofInt 64 delta).toNat ∧
                          (st.regs R_FP + BitVec.ofInt 64 delta).toNat + 8 ≤ ramEnd ∧
                          (st.regs R_SP).toNat ≤ (st.regs R_FP + BitVec.ofInt 64 delta).toNat := by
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
                          rw [BitVec.toNat_sub_of_le (by simp [BitVec.le_def, BitVec.toNat_ofNat, Nat.mod_eq_of_lt hlt64]; omega),
                            BitVec.toNat_ofNat, Nat.mod_eq_of_lt hlt64]
                          omega
                        · have hbv : BitVec.ofInt 64 delta = BitVec.ofNat 64 delta.toNat := by
                            apply BitVec.eq_of_toNat_eq
                            simp [BitVec.toNat_ofInt, BitVec.toNat_ofNat]; omega
                          rw [hbv, BitVec.toNat_add, BitVec.toNat_ofNat]
                          have hlt64 : delta.toNat < 2 ^ 64 := by
                            simp only [ramEnd, ramStart, ramSize] at hfpB; omega
                          have hsum : (st.regs R_FP).toNat + delta.toNat < 2 ^ 64 := by
                            simp only [ramEnd, ramStart, ramSize] at hfpB; omega
                          rw [Nat.mod_eq_of_lt hlt64, Nat.mod_eq_of_lt hsum]
                          omega
                      refine ⟨hoffOk, haddr_bounds.1, ?_, ?_, Or.inr haddr_bounds.2.2.2⟩
                      · intro b hb
                        rw [hrel.okBase.memDomain_eq]
                        apply stackByte_in_programDomain _ hadm
                        unfold inStackBytes
                        rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64)]
                        have hlt64 : (st.regs R_FP + BitVec.ofInt 64 delta).toNat + b < 2 ^ 64 := by
                          simp only [ramEnd, ramStart, ramSize] at haddr_bounds; omega
                        rw [Nat.mod_eq_of_lt hlt64]; omega
                      · have haddr_eq : st.regs R_FP + BitVec.ofInt 64 delta =
                            st.regs R_FP + BitVec.ofInt 64 slot.fpOffset - BitVec.ofNat 64 (8 * (woff + i)) := by
                          simp only [delta]; bv_omega
                        rw [haddr_eq]
                        have hget_eq := hget_v i hi
                        have hw_vs := hws0 (woff + i) (by omega)
                        have hval_eq : (flattenWords (.rStruct vs))[woff + i]'(by omega) = (flattenWords v)[i]'hi := by
                          have h1 : (flattenWordsList vs)[woff + i]? = some ((flattenWords (.rStruct vs))[woff + i]'(by omega)) :=
                            List.getElem?_eq_getElem (by simpa [flattenWords] using (by omega : woff + i < (flattenWords (.rStruct vs)).length))
                          have h2 : (flattenWords v)[i]? = some ((flattenWords v)[i]'hi) :=
                            List.getElem?_eq_getElem hi
                          rw [h1, h2] at hget_eq
                          exact Option.some.inj hget_eq
                        rwa [← hval_eq])
                have hrun' : AsmRun (mkSubmission decls K) st panSt.ffi
                    (progStepsLen (emitPushWordsFrom R_FP (slot.fpOffset - 8 * (woff : Int)) (-8) (flattenWords v).length))
                    (updPc (BitVec.ofNat 64 (pc + 12 * (flattenWords v).length))
                      { updReg R_SP (st.regs R_SP - BitVec.ofNat 64 (8 * (flattenWords v).length))
                          (updReg R_T1 t1' st) with mem := mem' }) panSt.ffi := by
                  rw [hsEq]; exact hrun
                refine ⟨_, hrun',
                  ⟨hrel.okBase.memDomain_eq, hrel.okBase.lr_eq, hrel.okBase.be_eq, hrel.okBase.align_eq,
                    hrel.okBase.not_failed⟩,
                  by rw [hbEq]; rfl, by simp only [updPc, updReg, ↓reduceIte],
                  fun r hlo _ _ hspNe => by
                    have h1 : r ≠ R_T1 := by unfold R_T1; omega
                    simp [updPc, updReg, hspNe, h1],
                  hwords', hpres'⟩
      | global => simp [expWf] at hwf
    | _ => simp [expWf] at hwf
  | .load sh addr =>
    intro _
    simp only [expWf, Bool.and_eq_true, decide_eq_true_eq] at hwf
    rcases hwf with ⟨⟨hflat, hle8⟩, hwfAddr⟩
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
          have hload : memLoadHOLExact sh a ordinaryDomain panSt.memory [] = some v := by
            have hgen : ∀ (P : BitVec 64 → Prop) (hP : panSt.memaddrs = P) (d : DecidablePred panSt.memaddrs),
                @memLoadHOLExact 64 _ sh a panSt.memaddrs d panSt.memory [] = some v →
                @memLoadHOLExact 64 _ sh a P (hP ▸ d) panSt.memory [] = some v := by
              intro P hP d h; cases hP; exact h
            exact hgen ordinaryDomain hst_mem _ heval
          obtain ⟨hshv, hdoms, hwordsUp⟩ := memLoad_flat_wordsStoredUp hrel.ordMem hflat hload
          have hlen_v : (flattenWords v).length = shapeWords sh := by
            rw [flattenWords_length_eq_shapeWords v (by rw [hshv]; exact hflat), hshv]
          simp only [compileExpStack, expStackNeed] at hcode hrange hroom ⊢
          rw [codeAt_append, codeAt_append] at hcode
          obtain ⟨⟨hcAddr, hcPop⟩, hcPushW⟩ := hcode
          have hbPop : progBytesLen (emitPop R_T0) = 8 := by decide
          have hsPop : progStepsLen (emitPop R_T0) = 2 := by decide
          have hbPushW := emitPushWordsFrom_bytes R_T0 0 8 (shapeWords sh)
          have hsPushW : progStepsLen (emitPushWordsFrom R_T0 0 8 (shapeWords sh)) = 3 * shapeWords sh := by
            have := progBytesLen_eq_four_mul_steps (emitPushWordsFrom R_T0 0 8 (shapeWords sh))
            rw [hbPushW] at this; omega
          unfold ExpPost
          rw [progBytesLen_append, progBytesLen_append, hbPop, hbPushW] at hrange ⊢
          rw [progStepsLen_append, progStepsLen_append, hsPop, hsPushW]
          -- Step 1: evaluate `addr`
          obtain ⟨st1, hrun1, hok1, hpc1, hsp1, hregs1, hws1, hframe1⟩ :=
            compileExp_correct L decls K hadm env fw aw ed panSt st pc addr (.val (.word a))
              hrel hpc hcAddr (pcExecRange_sub hrange (Nat.le_refl _) (by omega)) hwfAddr
              (by omega) ha
          have haddr_stored : wordStoredAt st1.mem (st1.regs R_SP) a := by
            have h0 := hws1 0 (by simp [flattenWords])
            simpa [flattenWords, hsp1] using h0
          have hsp1_toNat : (st1.regs R_SP).toNat = (st.regs R_SP).toNat - 8 := by
            have hsp8 : 8 ≤ (st.regs R_SP).toNat := by
              have := hspOk.2.1; simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at this; omega
            rw [hsp1]; simp only [flattenWords, List.length_singleton, Nat.mul_one]
            rw [BitVec.toNat_sub_of_le (by simp [BitVec.le_def]; omega)]; simp
          have hsp1_ok : StackOk (st1.regs R_SP) 0 := by
            have := expOutWords_le_stackNeed L env addr hwfAddr
            have hneed_pos : 1 ≤ expStackNeed env addr := by
              have hsh_a := evalHOLFinite_shape hrel addr hwfAddr (.val (.word a)) ha
              rcases hsh_a with ⟨sha, hia, hsha, _⟩
              simp only [expOutWords, hia, ← hsha, shapeOfHOLExact, shapeWords] at this; exact this
            have hokAddr := stateRel_stackOk hrel (by omega : stackStart + 8 * (fw + ed + expStackNeed env addr) ≤ (st.regs R_FP).toNat)
            refine ⟨by rw [hsp1_toNat]; have := hspOk.1; omega,
                    by rw [hsp1_toNat]; have := hokAddr.2.1; omega,
                    by rw [hsp1_toNat]; have := hspOk.2.2; omega⟩
          -- `CodeAt` preserved in `st1`
          have hcode_after1 : CodeAt st1.mem st1.memDomain (pc + progBytesLen (compileExp L env addr))
              (emitPop R_T0 ++ emitPushWordsFrom R_T0 0 8 (shapeWords sh)) := by
            have hlo_c : initialPc ≤ pc + progBytesLen (compileExp L env addr) := by
              have hr := pcExecRange_sub hrange (by omega : pc ≤ pc + progBytesLen (compileExp L env addr))
                (by omega : pc + progBytesLen (compileExp L env addr) + 0 ≤ pc + (progBytesLen (compileExp L env addr) + 8 + 12 * shapeWords sh))
              rcases hr with ⟨h1, _⟩ | ⟨h1, _⟩
              · exact h1
              · simp only [bootstrapAnchorPc, initialPc] at h1 ⊢; omega
            have hhi_c : pc + progBytesLen (compileExp L env addr) +
                progBytesLen (emitPop R_T0 ++ emitPushWordsFrom R_T0 0 8 (shapeWords sh)) ≤
                initialPc + codeSizeLimit := by
              rw [progBytesLen_append, hbPop, hbPushW]
              rcases hrange with ⟨_, h2⟩ | ⟨_, h2⟩
              · simp only [bootstrapAnchorPc, initialPc, codeSizeLimit, ffiOffset] at h2 ⊢; omega
              · omega
            rw [hok1.memDomain_eq, ← hrel.okBase.memDomain_eq]
            apply codeAt_preserved_by_ram_write hlo_c hhi_c
            · rw [codeAt_append, hbPop]; exact ⟨hcPop, by simpa [progBytesLen_append, hbPop, Nat.add_assoc] using hcPushW⟩
            · intro x hx
              have hokAddr := stateRel_stackOk hrel (by omega : stackStart + 8 * (fw + ed + expStackNeed env addr) ≤ (st.regs R_FP).toNat)
              have hd := regions_disjoint
              apply hframe1; left; have := hokAddr.2.1; simp only [heapStart] at hd; omega
          rw [codeAt_append, hbPop] at hcode_after1
          obtain ⟨hcPop1, hcPushW1⟩ := hcode_after1
          -- Step 2: pop `a` into `R_T0`
          have hrun2 := exec_pop decls K hadm st1 panSt.ffi (pc + progBytesLen (compileExp L env addr))
            R_T0 0 a hok1 hpc1 hcPop1 (pcExecRange_sub hrange (by omega) (by omega))
            (by decide) (by decide) hsp1_ok
            (by rw [hsp1_toNat]; have := hspOk.2.1; have := hspOk.2.2; simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at *; omega)
            haddr_stored
          let st2 := updPc (BitVec.ofNat 64 (pc + progBytesLen (compileExp L env addr) + 8))
            (updReg R_SP (st1.regs R_SP + 8) (updReg R_T0 a st1))
          have hsp2_eq : st2.regs R_SP = st.regs R_SP := by
            simp only [st2, updPc, updReg, ↓reduceIte, hsp1, flattenWords, List.length_singleton, Nat.mul_one]
            bv_omega
          have hok2 : AsmOkBase (mkSubmission decls K) st2 :=
            ⟨hok1.memDomain_eq, hok1.lr_eq, hok1.be_eq, hok1.align_eq, hok1.not_failed⟩
          -- Step 3: push `shapeWords sh` words from `[R_T0 + 8*i]`
          obtain ⟨mem3, t1', hrun3, hws3, hpres3⟩ :=
            exec_pushWordsFrom decls K hadm st2 panSt.ffi
              (pc + progBytesLen (compileExp L env addr) + 8) R_T0 0 8 (flattenWords v) 0
              hok2 rfl (by rw [hlen_v]; exact hcPushW1)
              (by rw [hlen_v]; exact pcExecRange_sub hrange (by omega) (by omega))
              (by decide) (by decide) (by decide)
              (by rw [hsp2_eq, hlen_v]; exact stateRel_stackOk hrel (by omega))
              (by
                intro i hi
                have hi' : i < shapeWords sh := by omega
                have ht0_2 : st2.regs R_T0 = a := by simp [st2, updPc, updReg, R_SP, R_T0]
                have hadd_eq : st2.regs R_T0 + BitVec.ofInt 64 (0 + 8 * (i : Int)) = a + BitVec.ofNat 64 (8 * i) := by
                  rw [ht0_2]; congr 1
                  apply BitVec.eq_of_toNat_eq; simp [BitVec.toNat_ofInt, BitVec.toNat_ofNat]; omega
                have hord_i := (ordinaryDomain_iff _).mp (hdoms i hi')
                have hlt_stack : (a + BitVec.ofNat 64 (8 * i)).toNat + 8 ≤
                    (st2.regs R_SP).toNat - 8 * (flattenWords v).length := by
                  rw [hsp2_eq, hlen_v]
                  have hokSh := stateRel_stackOk hrel (by omega : stackStart + 8 * (fw + ed + shapeWords sh) ≤ (st.regs R_FP).toNat)
                  unfold inOrdinaryBytes at hord_i
                  have h1 := hokSh.2.1
                  simp only [heapEnd, stackStart, ramEnd, ramStart, ramSize, stackSize, globalsWords] at hord_i h1 ⊢
                  omega
                refine ⟨heapWordOffset_ok i (by omega), by rw [hadd_eq]; exact hord_i.1, ?_, ?_, Or.inl (by rw [hadd_eq]; exact hlt_stack)⟩
                · intro b hb
                  rw [hadd_eq, hok2.memDomain_eq]
                  apply ordinaryByte_in_programDomain _ hadm
                  unfold inOrdinaryBytes at hord_i ⊢
                  rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64)]
                  have hlt64 : (a + BitVec.ofNat 64 (8 * i)).toNat + b < 2 ^ 64 := by
                    simp only [heapEnd, stackStart, ramEnd, ramStart, ramSize, stackSize, globalsWords] at hord_i; omega
                  rw [Nat.mod_eq_of_lt hlt64]
                  simp only [heapEnd, stackStart, ramEnd, ramStart, ramSize, stackSize, globalsWords] at hord_i ⊢
                  omega
                · rw [hadd_eq]
                  apply wordStoredAt_congr (hwordsUp i hi)
                  intro b hb
                  have hokAddr := stateRel_stackOk hrel (by omega : stackStart + 8 * (fw + ed + expStackNeed env addr) ≤ (st.regs R_FP).toNat)
                  unfold inOrdinaryBytes at hord_i
                  apply hframe1; left
                  rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64)]
                  have hlt64 : (a + BitVec.ofNat 64 (8 * i)).toNat + b < 2 ^ 64 := by
                    simp only [heapEnd, stackStart, ramEnd, ramStart, ramSize, stackSize, globalsWords] at hord_i; omega
                  rw [Nat.mod_eq_of_lt hlt64]
                  have h1 := hokAddr.2.1
                  simp only [heapEnd, stackStart, ramEnd, ramStart, ramSize, stackSize, globalsWords] at hord_i h1 ⊢
                  omega)
          have hcomb := AsmRun.trans (AsmRun.trans hrun1 hrun2) hrun3
          rw [hlen_v] at hcomb hpres3
          refine ⟨_, hcomb,
            ⟨hok2.memDomain_eq, hok2.lr_eq, hok2.be_eq, hok2.align_eq, hok2.not_failed⟩,
            by simp [updPc, Nat.add_assoc],
            by simp [updPc, updReg, hsp2_eq, hlen_v],
            fun r hlo _ _ hspNe => by
              have h0 : r ≠ R_T0 := by unfold R_T0; omega
              have h1 : r ≠ R_T1 := by unfold R_T1; omega
              simp only [updPc, updReg, hspNe, h1, ↓reduceIte, st2, h0]
              exact hregs1 r hlo trivial trivial hspNe,
            by simp only [updPc]; rw [← hsp2_eq]; exact hws3,
            fun x hx => by
              simp only [updPc]
              rw [hpres3 x (by rw [hsp2_eq]; omega)]
              exact hframe1 x (by omega)⟩
  | .loadByte addr =>
    intro _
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
            simp only [compileExpStack, expStackNeed] at hcode hrange hroom ⊢
            rw [codeAt_append, codeAt_append, codeAt_append] at hcode
            obtain ⟨⟨⟨hcAddr, hcPop⟩, hcLbu⟩, hcPush⟩ := hcode
            have hbPop : progBytesLen (emitPop R_T0) = 8 := by decide
            have hbLbu : progBytesLen [.inst (.mem .load8 R_T1 (.addr R_T0 0))] = 4 := by decide
            have hbPush : progBytesLen (emitPush R_T1) = 8 := by decide
            have hsPop : progStepsLen (emitPop R_T0) = 2 := by decide
            have hsLbu : progStepsLen [.inst (.mem .load8 R_T1 (.addr R_T0 0))] = 1 := by decide
            have hsPush : progStepsLen (emitPush R_T1) = 2 := by decide
            unfold ExpPost
            rw [progBytesLen_append, progBytesLen_append, progBytesLen_append, hbPop, hbLbu, hbPush] at hrange ⊢
            rw [progStepsLen_append, progStepsLen_append, progStepsLen_append, hsPop, hsLbu, hsPush]
            -- Step 1: eval `addr`
            obtain ⟨st1, hrun1, hok1, hpc1, hsp1, hregs1, hws1, hframe1⟩ :=
              compileExp_correct L decls K hadm env fw aw ed panSt st pc addr (.val (.word a))
                hrel hpc hcAddr (pcExecRange_sub hrange (Nat.le_refl _) (by omega)) hwf
                (by omega) ha
            have haddr_stored : wordStoredAt st1.mem (st1.regs R_SP) a := by
              have h0 := hws1 0 (by simp [flattenWords]); simpa [flattenWords, hsp1] using h0
            have hsp1_toNat : (st1.regs R_SP).toNat = (st.regs R_SP).toNat - 8 := by
              have hsp8 : 8 ≤ (st.regs R_SP).toNat := by
                have := hspOk.2.1; simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at this; omega
              rw [hsp1]; simp only [flattenWords, List.length_singleton, Nat.mul_one]
              rw [BitVec.toNat_sub_of_le (by simp [BitVec.le_def]; omega)]; simp
            have hokAddr := stateRel_stackOk hrel (by omega : stackStart + 8 * (fw + ed + expStackNeed env addr) ≤ (st.regs R_FP).toNat)
            have hneed_pos : 1 ≤ expStackNeed env addr := by
              have h1 := expOutWords_le_stackNeed L env addr hwf
              have hsh_a := evalHOLFinite_shape hrel addr hwf (.val (.word a)) ha
              rcases hsh_a with ⟨sha, hia, hsha, _⟩
              simp only [expOutWords, hia, ← hsha, shapeOfHOLExact, shapeWords] at h1; exact h1
            have hsp1_ok : StackOk (st1.regs R_SP) 0 :=
              ⟨by rw [hsp1_toNat]; have := hspOk.1; omega,
               by rw [hsp1_toNat]; have := hokAddr.2.1; omega,
               by rw [hsp1_toNat]; have := hspOk.2.2; omega⟩
            have hcode_tail : CodeAt st1.mem st1.memDomain (pc + progBytesLen (compileExp L env addr))
                (emitPop R_T0 ++ [.inst (.mem .load8 R_T1 (.addr R_T0 0))] ++ emitPush R_T1) := by
              have hlo_c : initialPc ≤ pc + progBytesLen (compileExp L env addr) := by
                have hr := pcExecRange_sub hrange (by omega : pc ≤ pc + progBytesLen (compileExp L env addr))
                  (by omega : pc + progBytesLen (compileExp L env addr) + 0 ≤ pc + (progBytesLen (compileExp L env addr) + 8 + 4 + 8))
                rcases hr with ⟨h1, _⟩ | ⟨h1, _⟩
                · exact h1
                · simp only [bootstrapAnchorPc, initialPc] at h1 ⊢; omega
              have hhi_c : pc + progBytesLen (compileExp L env addr) +
                  progBytesLen (emitPop R_T0 ++ [.inst (.mem .load8 R_T1 (.addr R_T0 0))] ++ emitPush R_T1) ≤
                  initialPc + codeSizeLimit := by
                rw [progBytesLen_append, progBytesLen_append, hbPop, hbLbu, hbPush]
                rcases hrange with ⟨_, h2⟩ | ⟨_, h2⟩
                · simp only [bootstrapAnchorPc, initialPc, codeSizeLimit, ffiOffset] at h2 ⊢; omega
                · omega
              rw [hok1.memDomain_eq, ← hrel.okBase.memDomain_eq]
              apply codeAt_preserved_by_ram_write hlo_c hhi_c
              · rw [codeAt_append, codeAt_append, hbPop, progBytesLen_append, hbPop, hbLbu]
                refine ⟨⟨hcPop, by rw [progBytesLen_append, hbPop] at hcLbu; rwa [← Nat.add_assoc] at hcLbu⟩, ?_⟩
                rw [progBytesLen_append, progBytesLen_append, hbPop, hbLbu] at hcPush
                rwa [show pc + progBytesLen (compileExp L env addr) + (8 + 4) =
                  pc + (progBytesLen (compileExp L env addr) + 8 + 4) by omega]
              · intro x hx
                have hd := regions_disjoint
                apply hframe1; left; have := hokAddr.2.1; simp only [heapStart] at hd; omega
            rw [codeAt_append, codeAt_append, hbPop, progBytesLen_append, hbPop, hbLbu] at hcode_tail
            obtain ⟨⟨hcPop1, hcLbu1⟩, hcPush1⟩ := hcode_tail
            -- Step 2: pop `a` into `R_T0`
            have hrun2 := exec_pop decls K hadm st1 panSt.ffi (pc + progBytesLen (compileExp L env addr))
              R_T0 0 a hok1 hpc1 hcPop1 (pcExecRange_sub hrange (by omega) (by omega))
              (by decide) (by decide) hsp1_ok
              (by rw [hsp1_toNat]; have := hspOk.2.1; have := hspOk.2.2; simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at *; omega)
              haddr_stored
            let st2 := updPc (BitVec.ofNat 64 (pc + progBytesLen (compileExp L env addr) + 8))
              (updReg R_SP (st1.regs R_SP + 8) (updReg R_T0 a st1))
            have hsp2_eq : st2.regs R_SP = st.regs R_SP := by
              simp only [st2, updPc, updReg, ↓reduceIte, hsp1, flattenWords, List.length_singleton, Nat.mul_one]
              bv_omega
            have hok2 : AsmOkBase (mkSubmission decls K) st2 :=
              ⟨hok1.memDomain_eq, hok1.lr_eq, hok1.be_eq, hok1.align_eq, hok1.not_failed⟩
            -- Step 3: `load8 R_T1, 0(R_T0)`
            have ht0_2 : st2.regs R_T0 + 0 = a := by simp [st2, updPc, updReg, R_SP, R_T0]
            have hrun3 := exec_load8 decls K st2 panSt.ffi (pc + progBytesLen (compileExp L env addr) + 8)
              R_T1 R_T0 0 hok2 rfl hcLbu1
              (pcExecRange_sub hrange (by omega) (by omega))
              (by decide) (by decide) (by decide)
              (by rw [ht0_2, hok2.memDomain_eq]; exact ordinaryByte_in_programDomain _ hadm a hinOrd)
            let st3 := updPc (BitVec.ofNat 64 (pc + progBytesLen (compileExp L env addr) + 8 + 4))
              (updReg R_T1 (BitVec.setWidth 64 (st2.mem (st2.regs R_T0 + 0))) st2)
            have hok3 : AsmOkBase (mkSubmission decls K) st3 :=
              ⟨hok1.memDomain_eq, hok1.lr_eq, hok1.be_eq, hok1.align_eq, hok1.not_failed⟩
            have hmem_a : st2.mem (st2.regs R_T0 + 0) = st.mem a := by
              rw [ht0_2]; simp only [st2, updPc, updReg]
              apply hframe1; left
              have hd := regions_disjoint; unfold inOrdinaryBytes at hinOrd
              have := hokAddr.2.1; omega
            have ht1_3 : st3.regs R_T1 = BitVec.ofNat 64 byteU.toNat := by
              simp only [st3, updPc, updReg, ↓reduceIte, hmem_a, hval_eq]
            have hsp3_eq : st3.regs R_SP = st.regs R_SP := by
              simpa [st3, updPc, updReg, R_SP, R_T1] using hsp2_eq
            -- Step 4: push `R_T1`
            have hrun4 := exec_push decls K hadm st3 panSt.ffi
              (pc + progBytesLen (compileExp L env addr) + 8 + 4) R_T1 0 hok3 rfl
              (by simpa [st3, st2, updPc, updReg, Nat.add_assoc] using hcPush1)
              (pcExecRange_sub hrange (by omega) (by omega))
              (by decide) (by decide) (by rw [hsp3_eq]; exact stateRel_stackOk hrel (by omega))
            let newSp := st.regs R_SP - 8
            have hnew : st3.regs R_SP + BitVec.ofInt 64 (-8) = newSp := by
              dsimp only [newSp]; rw [hsp3_eq, show BitVec.ofInt 64 (-8) = (-8 : BitVec 64) by decide]; bv_omega
            let st4 := updPc (BitVec.ofNat 64 (pc + progBytesLen (compileExp L env addr) + 8 + 4 + 8))
              { updReg R_SP newSp st3 with mem := memWriteWord64 st1.mem newSp (BitVec.ofNat 64 byteU.toNat) }
            have hrun4' : AsmRun (mkSubmission decls K) st3 panSt.ffi 2 st4 panSt.ffi := by
              dsimp only at hrun4
              have heq : updPc (BitVec.ofNat 64 (pc + progBytesLen (compileExp L env addr) + 8 + 4 + 8))
                  { updReg R_SP (st3.regs R_SP + BitVec.ofInt 64 (-8)) st3 with
                    mem := memWriteWord64 st3.mem (st3.regs R_SP + BitVec.ofInt 64 (-8)) (st3.regs R_T1) } = st4 := by
                rw [hnew, ht1_3]; rfl
              rwa [heq] at hrun4
            have hsp8 : 8 ≤ (st.regs R_SP).toNat := by
              have := hspOk.2.1; simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at this; omega
            have hnew_toNat : newSp.toNat = (st.regs R_SP).toNat - 8 := by
              simp only [newSp]; rw [BitVec.toNat_sub_of_le (by simp [BitVec.le_def]; omega)]; simp
            have hnew_hi : newSp.toNat + 8 < 2 ^ 64 := by
              have := hspOk.2.2; simp only [ramEnd, ramStart, ramSize] at this; omega
            refine ⟨st4, AsmRun.trans (AsmRun.trans (AsmRun.trans hrun1 hrun2) hrun3) hrun4',
              ⟨hok1.memDomain_eq, hok1.lr_eq, hok1.be_eq, hok1.align_eq, hok1.not_failed⟩,
              by simp [st4, updPc, Nat.add_assoc],
              by simp [st4, updPc, updReg, newSp, flattenWords],
              fun r hlo _ _ hspNe => by
                have h0 : r ≠ R_T0 := by unfold R_T0; omega
                have h1 : r ≠ R_T1 := by unfold R_T1; omega
                simp only [st4, st3, st2, updPc, updReg, hspNe, h1, h0, ↓reduceIte]
                exact hregs1 r hlo trivial trivial hspNe,
              ?_, ?_⟩
            · intro i hi
              have : i = 0 := by simp [flattenWords] at hi; omega
              subst this
              simpa [st4, updPc, updReg, newSp, flattenWords] using
                wordStoredAt_memWriteWord64 st1.mem newSp (BitVec.ofNat 64 byteU.toNat)
            · intro x hx
              simp only [st4, updPc, updReg]
              rcases hx with hlt | hge
              · rw [memWriteWord64_preserves_lt (lo := (st.regs R_SP).toNat - 8) (by omega) hnew_hi (by omega)]
                exact hframe1 x (Or.inl (by omega))
              · rw [memWriteWord64_preserves_ge (hi := (st.regs R_SP).toNat) (by omega) hge]
                exact hframe1 x (Or.inr hge)
  | .panop pop args =>
    intro _
    cases pop with
    | mul =>
      match hargs : args with
      | [e1, e2] =>
        have hargs_sz : sizeOf e1 < sizeOf args ∧ sizeOf e2 < sizeOf args := by
          rw [hargs]; simp; omega
        subst hargs
        simp only [expWf, Bool.and_eq_true] at hwf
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
        simp only [compileExpStack, expStackNeed] at hcode hrange hroom ⊢
        unfold ExpPost
        rw [List.append_assoc, List.append_assoc, List.append_assoc, List.append_assoc] at hcode hrange ⊢
        rw [codeAt_append] at hcode
        obtain ⟨hc1, hcodeRest1⟩ := hcode
        rw [progBytesLen_append] at hrange ⊢; rw [progStepsLen_append]
        -- Step 1: eval `e1`
        obtain ⟨st1, hrun1, hok1, hpc1, hsp1, hregs1, hws1, hframe1⟩ :=
          compileExp_correct L decls K hadm env fw aw ed panSt st pc e1 (.val (.word w1))
            hrel hpc hc1 (pcExecRange_sub hrange (Nat.le_refl _) (by omega)) hwf.1 (by omega) h1
        have hokE1 := stateRel_stackOk hrel (by omega : stackStart + 8 * (fw + ed + expStackNeed env e1) ≤ (st.regs R_FP).toNat)
        have hrel1 : StateRel L decls K env fw aw (ed + 1) panSt st1 :=
          stateRel_of_stackMemFrame hadm hrel hok1 hregs1
            (by rw [hsp1, hrel.spEq]; simp only [flattenWords, List.length_singleton, Nat.mul_one]; rw [BitVec.sub_sub, ← BitVec.ofNat_add]; congr 2)
            hokE1 (by omega) hframe1
        have hfp1 : st1.regs R_FP = st.regs R_FP :=
          hregs1 R_FP (by decide) (by decide) (by decide) (by decide)
        have hcodeRest1' : CodeAt st1.mem st1.memDomain (pc + progBytesLen (compileExp L env e1))
            (compileExp L env e2 ++ (emitPop R_T1 ++ (emitPop R_T0 ++ ([.inst (.arith (.longMul R_T2 R_T0 R_T0 R_T1))] ++ emitPush R_T0)))) := by
          have hr := pcExecRange_sub hrange (by omega : pc ≤ pc + progBytesLen (compileExp L env e1))
            (by omega : pc + progBytesLen (compileExp L env e1) + 0 ≤ pc + (progBytesLen (compileExp L env e1) + progBytesLen _))
          have hlo_c : initialPc ≤ pc + progBytesLen (compileExp L env e1) := by
            rcases hr with ⟨a, _⟩ | ⟨a, _⟩
            · exact a
            · simp only [bootstrapAnchorPc, initialPc] at a ⊢; omega
          have hhi_c : pc + progBytesLen (compileExp L env e1) +
              progBytesLen (compileExp L env e2 ++ (emitPop R_T1 ++ (emitPop R_T0 ++ ([.inst (.arith (.longMul R_T2 R_T0 R_T0 R_T1))] ++ emitPush R_T0)))) ≤
              initialPc + codeSizeLimit := by
            rcases hrange with ⟨_, b⟩ | ⟨_, b⟩
            · simp only [bootstrapAnchorPc, initialPc, codeSizeLimit, ffiOffset] at b ⊢; omega
            · omega
          rw [hok1.memDomain_eq, ← hrel.okBase.memDomain_eq]
          apply codeAt_preserved_by_ram_write hlo_c hhi_c hcodeRest1
          intro x hx
          have hd := regions_disjoint
          apply hframe1; left; have := hokE1.2.1; simp only [heapStart] at hd; omega
        rw [codeAt_append] at hcodeRest1'
        obtain ⟨hc2, hcodePopOp⟩ := hcodeRest1'
        rw [progBytesLen_append] at hrange ⊢; rw [progStepsLen_append]
        -- Step 2: eval `e2`
        obtain ⟨st2, hrun2, hok2, hpc2, hsp2, hregs2, hws2, hframe2⟩ :=
          compileExp_correct L decls K hadm env fw aw (ed + 1) panSt st1
            (pc + progBytesLen (compileExp L env e1)) e2 (.val (.word w2))
            hrel1 hpc1 hc2 (pcExecRange_sub hrange (by omega) (by omega)) hwf.2 (by rw [hfp1]; omega) h2
        have hokE2 := stateRel_stackOk hrel1 (by rw [hfp1]; omega : stackStart + 8 * (fw + (ed + 1) + expStackNeed env e2) ≤ (st1.regs R_FP).toNat)
        have hneed2 : 1 ≤ expStackNeed env e2 := by
          have h1 := expOutWords_le_stackNeed L env e2 hwf.2
          have hsh2 := evalHOLFinite_shape hrel1 e2 hwf.2 (.val (.word w2)) h2
          rcases hsh2 with ⟨s2, hi2, hs2, _⟩
          simp only [expOutWords, hi2, ← hs2, shapeOfHOLExact, shapeWords] at h1; exact h1
        have hsp16_bound : stackStart + 16 ≤ (st.regs R_SP).toNat := by
          have h1 := hspOk.2.1; simp only [expStackNeed] at h1; omega
        have hsp1_toNat : (st1.regs R_SP).toNat = (st.regs R_SP).toNat - 8 := by
          have hsp8 : 8 ≤ (st.regs R_SP).toNat := by
            simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hsp16_bound; omega
          rw [hsp1]; simp only [flattenWords, List.length_singleton, Nat.mul_one]
          rw [BitVec.toNat_sub_of_le (by simp [BitVec.le_def]; omega)]; simp
        have hsp2_toNat : (st2.regs R_SP).toNat = (st.regs R_SP).toNat - 16 := by
          have hsp16 : 16 ≤ (st.regs R_SP).toNat := by
            simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hsp16_bound; omega
          rw [hsp2, hsp1]; simp only [flattenWords, List.length_singleton, Nat.mul_one, BitVec.sub_sub]
          have h16 : st.regs R_SP - (BitVec.ofNat 64 8 + BitVec.ofNat 64 8) = st.regs R_SP - 16 := by
            congr 1
          rw [h16, BitVec.toNat_sub_of_le (by simp [BitVec.le_def]; omega)]; simp
        have hw1_st2 : wordStoredAt st2.mem (st2.regs R_SP + 8) w1 := by
          have haddr : st2.regs R_SP + 8 = st1.regs R_SP := by
            rw [hsp2]; simp only [flattenWords, List.length_singleton, Nat.mul_one]; bv_omega
          rw [haddr]
          have hw1_st1 : wordStoredAt st1.mem (st1.regs R_SP) w1 := by
            have := hws1 0 (by simp [flattenWords]); simpa [flattenWords, hsp1] using this
          apply wordStoredAt_congr hw1_st1
          intro b hb
          apply hframe2; right
          rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64)]
          have hlt : (st1.regs R_SP).toNat + b < 2 ^ 64 := by
            have := hspOk.2.2; simp only [ramEnd, ramStart, ramSize] at this; omega
          rw [Nat.mod_eq_of_lt hlt]; omega
        have hw2_st2 : wordStoredAt st2.mem (st2.regs R_SP) w2 := by
          have := hws2 0 (by simp [flattenWords]); simpa [flattenWords, hsp2] using this
        -- Preserve code for `pop2_op_push`
        have hcodePopOp' : CodeAt st2.mem st2.memDomain
            (pc + progBytesLen (compileExp L env e1) + progBytesLen (compileExp L env e2))
            (emitPop R_T1 ++ emitPop R_T0 ++ [.inst (.arith (.longMul R_T2 R_T0 R_T0 R_T1))] ++ emitPush R_T0) := by
          have hr := pcExecRange_sub hrange (by omega : pc ≤ pc + progBytesLen (compileExp L env e1) + progBytesLen (compileExp L env e2))
            (by omega : pc + progBytesLen (compileExp L env e1) + progBytesLen (compileExp L env e2) + 0 ≤ pc + (progBytesLen (compileExp L env e1) + (progBytesLen (compileExp L env e2) + progBytesLen _)))
          have hlo_c : initialPc ≤ pc + progBytesLen (compileExp L env e1) + progBytesLen (compileExp L env e2) := by
            rcases hr with ⟨a, _⟩ | ⟨a, _⟩
            · exact a
            · simp only [bootstrapAnchorPc, initialPc] at a ⊢; omega
          have hhi_c : pc + progBytesLen (compileExp L env e1) + progBytesLen (compileExp L env e2) +
              progBytesLen (emitPop R_T1 ++ emitPop R_T0 ++ [.inst (.arith (.longMul R_T2 R_T0 R_T0 R_T1))] ++ emitPush R_T0) ≤
              initialPc + codeSizeLimit := by
            simp only [List.append_assoc] at hrange ⊢
            rcases hrange with ⟨_, b⟩ | ⟨_, b⟩
            · simp only [bootstrapAnchorPc, initialPc, codeSizeLimit, ffiOffset] at b ⊢; omega
            · omega
          rw [hok2.memDomain_eq, ← hok1.memDomain_eq]
          apply codeAt_preserved_by_ram_write hlo_c hhi_c
          · simpa only [List.append_assoc] using hcodePopOp
          · intro x hx
            have hd := regions_disjoint
            apply hframe2; left; have := hokE2.2.1; simp only [heapStart] at hd; omega
        -- Step 3: `exec_pop2_op_push` with `longMul`
        obtain ⟨st3, hrun3, hok3, hpc3, hsp3, hregs3, hws3, hpres3⟩ :=
          exec_pop2_op_push decls K hadm st2 panSt.ffi
            (pc + progBytesLen (compileExp L env e1) + progBytesLen (compileExp L env e2))
            [.inst (.arith (.longMul R_T2 R_T0 R_T0 R_T1))] R_T0 w1 w2 (w1 * w2) 0
            hok2 hpc2 hcodePopOp'
            (by simp only [List.append_assoc] at hrange ⊢; exact pcExecRange_sub hrange (by omega) (by omega))
            (by decide) (by decide)
            ⟨by rw [hsp2_toNat]; have := hspOk.1; omega,
             by rw [hsp2_toNat]; omega,
             by rw [hsp2_toNat]; have := hspOk.2.2; omega⟩
            (by rw [hsp2_toNat]; have h22 := hspOk.2.2; have h16 : 16 ≤ (st.regs R_SP).toNat := by { simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hsp16_bound; omega }; omega)
            hw2_st2 hw1_st2
            (fun stM hokM hpcM hmemM ht0M ht1M hspM _ hcM => by
              have hrunM := exec_longMul decls K stM panSt.ffi
                (pc + progBytesLen (compileExp L env e1) + progBytesLen (compileExp L env e2) + 16)
                R_T2 R_T0 R_T0 R_T1 hokM hpcM hcM
                (by
                  have hbP1 : progBytesLen (emitPop R_T1) = 8 := by decide
                  have hbP0 : progBytesLen (emitPop R_T0) = 8 := by decide
                  have hbM : progBytesLen [.inst (.arith (.longMul R_T2 R_T0 R_T0 R_T1))] = 8 := by decide
                  rw [progBytesLen_append, progBytesLen_append, progBytesLen_append, hbP1, hbP0, hbM] at hrange
                  exact pcExecRange_sub hrange (by omega) (by omega))
                (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
              have hsM : progStepsLen [.inst (.arith (.longMul R_T2 R_T0 R_T0 R_T1))] = 2 := by decide
              have hbM : progBytesLen [.inst (.arith (.longMul R_T2 R_T0 R_T0 R_T1))] = 8 := by decide
              rw [← hsM] at hrunM
              refine ⟨_, hrunM,
                ⟨hokM.memDomain_eq, hokM.lr_eq, hokM.be_eq, hokM.align_eq, hokM.not_failed⟩,
                by rw [hbM]; rfl,
                hmemM, by simp only [updPc, updReg, show R_SP ≠ R_T0 by decide, show R_SP ≠ R_T2 by decide, ↓reduceIte]; exact hspM,
                by simp only [updPc, updReg, show R_T0 ≠ R_T2 by decide, ↓reduceIte, ht0M, ht1M],
                fun r hlo _ _ _ => by
                  have h0 : r ≠ R_T0 := by unfold R_T0; omega
                  have h2 : r ≠ R_T2 := by unfold R_T2; omega
                  simp [updPc, updReg, h0, h2]⟩)
        refine ⟨st3, by simpa only [List.append_assoc, progStepsLen_append, Nat.add_assoc] using
            AsmRun.trans (AsmRun.trans hrun1 hrun2) hrun3,
          hok3,
          by simpa only [List.append_assoc, progBytesLen_append, Nat.add_assoc] using hpc3,
          by rw [hsp3, hsp2, hsp1]; simp only [flattenWords, List.length_singleton, Nat.mul_one]; bv_omega,
          expRegsPreserved_trans (expRegsPreserved_trans hregs1 hregs2) hregs3,
          ?_, ?_⟩
        · intro i hi
          have : i = 0 := by simp [flattenWords] at hi; omega
          subst this
          have haddr : st.regs R_SP - 8 = st2.regs R_SP + 8 := by
            rw [hsp2, hsp1]; simp only [flattenWords, List.length_singleton, Nat.mul_one]; bv_omega
          simp only [flattenWords, List.getElem_singleton, Nat.mul_zero,
            show BitVec.ofNat 64 0 = 0 from rfl, show ∀ x : BitVec 64, x - 0 = x from fun _ => by simp, haddr]
          exact hws3
        · intro x hx
          have h12 : StackMemFrame st.mem st2.mem (st.regs R_SP)
              (max (expStackNeed env e1) (1 + expStackNeed env e2)) := by
            have hle_sp : 8 * max (expStackNeed env e1) (1 + expStackNeed env e2) ≤ (st.regs R_SP).toNat := by
              have := hspOk.2.1; simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at this; omega
            apply stackMemFrame_comp (k := 1) hle_sp hframe1
            · simpa [hsp1, flattenWords] using hframe2
            · omega
            · omega
          rw [hpres3 x (by rw [hsp2_toNat]; simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hsp16_bound ⊢; omega)]
          exact h12 x hx
      | [] | [_] | _ :: _ :: _ :: _ => simp [expWf] at hwf
  | .shift sh e1 e2 =>
    intro _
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
    obtain ⟨hw2Lt, hwResEq⟩ := wordShiftHOL_some_eq hshSome
    simp only [compileExpStack, expStackNeed] at hcode hrange hroom ⊢
    unfold ExpPost
    rw [List.append_assoc, List.append_assoc, List.append_assoc, List.append_assoc] at hcode hrange ⊢
    rw [codeAt_append] at hcode
    obtain ⟨hc1, hcodeRest1⟩ := hcode
    rw [progBytesLen_append] at hrange ⊢; rw [progStepsLen_append]
    obtain ⟨st1, hrun1, hok1, hpc1, hsp1, hregs1, hws1, hframe1⟩ :=
      compileExp_correct L decls K hadm env fw aw ed panSt st pc e1 (.val (.word w1))
        hrel hpc hc1 (pcExecRange_sub hrange (Nat.le_refl _) (by omega)) hwf.1 (by omega) h1
    have hokE1 := stateRel_stackOk hrel (by omega : stackStart + 8 * (fw + ed + expStackNeed env e1) ≤ (st.regs R_FP).toNat)
    have hrel1 : StateRel L decls K env fw aw (ed + 1) panSt st1 :=
      stateRel_of_stackMemFrame hadm hrel hok1 hregs1
        (by rw [hsp1, hrel.spEq]; simp only [flattenWords, List.length_singleton, Nat.mul_one]; rw [BitVec.sub_sub, ← BitVec.ofNat_add]; congr 2)
        hokE1 (by omega) hframe1
    have hfp1 : st1.regs R_FP = st.regs R_FP :=
      hregs1 R_FP (by decide) (by decide) (by decide) (by decide)
    have hcodeRest1' : CodeAt st1.mem st1.memDomain (pc + progBytesLen (compileExp L env e1))
        (compileExp L env e2 ++ (emitPop R_T1 ++ (emitPop R_T0 ++ ([.inst (.arith (.shift sh R_T0 R_T0 (.reg R_T1)))] ++ emitPush R_T0)))) := by
      have hr := pcExecRange_sub hrange (by omega : pc ≤ pc + progBytesLen (compileExp L env e1))
        (by omega : pc + progBytesLen (compileExp L env e1) + 0 ≤ pc + (progBytesLen (compileExp L env e1) + progBytesLen _))
      have hlo_c : initialPc ≤ pc + progBytesLen (compileExp L env e1) := by
        rcases hr with ⟨a, _⟩ | ⟨a, _⟩
        · exact a
        · simp only [bootstrapAnchorPc, initialPc] at a ⊢; omega
      have hhi_c : pc + progBytesLen (compileExp L env e1) +
          progBytesLen (compileExp L env e2 ++ (emitPop R_T1 ++ (emitPop R_T0 ++ ([.inst (.arith (.shift sh R_T0 R_T0 (.reg R_T1)))] ++ emitPush R_T0)))) ≤
          initialPc + codeSizeLimit := by
        rcases hrange with ⟨_, b⟩ | ⟨_, b⟩
        · simp only [bootstrapAnchorPc, initialPc, codeSizeLimit, ffiOffset] at b ⊢; omega
        · omega
      rw [hok1.memDomain_eq, ← hrel.okBase.memDomain_eq]
      apply codeAt_preserved_by_ram_write hlo_c hhi_c hcodeRest1
      intro x hx
      have hd := regions_disjoint
      apply hframe1; left; have := hokE1.2.1; simp only [heapStart] at hd; omega
    rw [codeAt_append] at hcodeRest1'
    obtain ⟨hc2, hcodePopOp⟩ := hcodeRest1'
    rw [progBytesLen_append] at hrange ⊢; rw [progStepsLen_append]
    obtain ⟨st2, hrun2, hok2, hpc2, hsp2, hregs2, hws2, hframe2⟩ :=
      compileExp_correct L decls K hadm env fw aw (ed + 1) panSt st1
        (pc + progBytesLen (compileExp L env e1)) e2 (.val (.word w2))
        hrel1 hpc1 hc2 (pcExecRange_sub hrange (by omega) (by omega)) hwf.2 (by rw [hfp1]; omega) h2
    have hokE2 := stateRel_stackOk hrel1 (by rw [hfp1]; omega : stackStart + 8 * (fw + (ed + 1) + expStackNeed env e2) ≤ (st1.regs R_FP).toNat)
    have hneed2 : 1 ≤ expStackNeed env e2 := by
      have h1 := expOutWords_le_stackNeed L env e2 hwf.2
      have hsh2 := evalHOLFinite_shape hrel1 e2 hwf.2 (.val (.word w2)) h2
      rcases hsh2 with ⟨s2, hi2, hs2, _⟩
      simp only [expOutWords, hi2, ← hs2, shapeOfHOLExact, shapeWords] at h1; exact h1
    have hsp16_bound : stackStart + 16 ≤ (st.regs R_SP).toNat := by
      have h1 := hspOk.2.1; simp only [expStackNeed] at h1; omega
    have hsp1_toNat : (st1.regs R_SP).toNat = (st.regs R_SP).toNat - 8 := by
      have hsp8 : 8 ≤ (st.regs R_SP).toNat := by
        simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hsp16_bound; omega
      rw [hsp1]; simp only [flattenWords, List.length_singleton, Nat.mul_one]
      rw [BitVec.toNat_sub_of_le (by simp [BitVec.le_def]; omega)]; simp
    have hsp2_toNat : (st2.regs R_SP).toNat = (st.regs R_SP).toNat - 16 := by
      have hsp16 : 16 ≤ (st.regs R_SP).toNat := by
        simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hsp16_bound; omega
      rw [hsp2, hsp1]; simp only [flattenWords, List.length_singleton, Nat.mul_one, BitVec.sub_sub]
      have h16 : st.regs R_SP - (BitVec.ofNat 64 8 + BitVec.ofNat 64 8) = st.regs R_SP - 16 := by
        congr 1
      rw [h16, BitVec.toNat_sub_of_le (by simp [BitVec.le_def]; omega)]; simp
    have hw1_st2 : wordStoredAt st2.mem (st2.regs R_SP + 8) w1 := by
      have haddr : st2.regs R_SP + 8 = st1.regs R_SP := by
        rw [hsp2]; simp only [flattenWords, List.length_singleton, Nat.mul_one]; bv_omega
      rw [haddr]
      have hw1_st1 : wordStoredAt st1.mem (st1.regs R_SP) w1 := by
        have := hws1 0 (by simp [flattenWords]); simpa [flattenWords, hsp1] using this
      apply wordStoredAt_congr hw1_st1
      intro b hb
      apply hframe2; right
      rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64)]
      have hlt : (st1.regs R_SP).toNat + b < 2 ^ 64 := by
        have := hspOk.2.2; simp only [ramEnd, ramStart, ramSize] at this; omega
      rw [Nat.mod_eq_of_lt hlt]; omega
    have hw2_st2 : wordStoredAt st2.mem (st2.regs R_SP) w2 := by
      have := hws2 0 (by simp [flattenWords]); simpa [flattenWords, hsp2] using this
    have hcodePopOp' : CodeAt st2.mem st2.memDomain
        (pc + progBytesLen (compileExp L env e1) + progBytesLen (compileExp L env e2))
        (emitPop R_T1 ++ emitPop R_T0 ++ [.inst (.arith (.shift sh R_T0 R_T0 (.reg R_T1)))] ++ emitPush R_T0) := by
      have hr := pcExecRange_sub hrange (by omega : pc ≤ pc + progBytesLen (compileExp L env e1) + progBytesLen (compileExp L env e2))
        (by omega : pc + progBytesLen (compileExp L env e1) + progBytesLen (compileExp L env e2) + 0 ≤ pc + (progBytesLen (compileExp L env e1) + (progBytesLen (compileExp L env e2) + progBytesLen _)))
      have hlo_c : initialPc ≤ pc + progBytesLen (compileExp L env e1) + progBytesLen (compileExp L env e2) := by
        rcases hr with ⟨a, _⟩ | ⟨a, _⟩
        · exact a
        · simp only [bootstrapAnchorPc, initialPc] at a ⊢; omega
      have hhi_c : pc + progBytesLen (compileExp L env e1) + progBytesLen (compileExp L env e2) +
          progBytesLen (emitPop R_T1 ++ emitPop R_T0 ++ [.inst (.arith (.shift sh R_T0 R_T0 (.reg R_T1)))] ++ emitPush R_T0) ≤
          initialPc + codeSizeLimit := by
        simp only [List.append_assoc] at hrange ⊢
        rcases hrange with ⟨_, b⟩ | ⟨_, b⟩
        · simp only [bootstrapAnchorPc, initialPc, codeSizeLimit, ffiOffset] at b ⊢; omega
        · omega
      rw [hok2.memDomain_eq, ← hok1.memDomain_eq]
      apply codeAt_preserved_by_ram_write hlo_c hhi_c
      · simpa only [List.append_assoc] using hcodePopOp
      · intro x hx
        have hd := regions_disjoint
        apply hframe2; left; have := hokE2.2.1; simp only [heapStart] at hd; omega
    obtain ⟨st3, hrun3, hok3, hpc3, hsp3, hregs3, hws3, hpres3⟩ :=
      exec_pop2_op_push decls K hadm st2 panSt.ffi
        (pc + progBytesLen (compileExp L env e1) + progBytesLen (compileExp L env e2))
        [.inst (.arith (.shift sh R_T0 R_T0 (.reg R_T1)))] R_T0 w1 w2 wRes 0
        hok2 hpc2 hcodePopOp'
        (by simp only [List.append_assoc] at hrange ⊢; exact pcExecRange_sub hrange (by omega) (by omega))
        (by decide) (by decide)
        ⟨by rw [hsp2_toNat]; have := hspOk.1; omega,
         by rw [hsp2_toNat]; omega,
         by rw [hsp2_toNat]; have := hspOk.2.2; omega⟩
        (by rw [hsp2_toNat]; have h22 := hspOk.2.2; have h16 : 16 ≤ (st.regs R_SP).toNat := by { simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hsp16_bound; omega }; omega)
        hw2_st2 hw1_st2
        (fun stM hokM hpcM hmemM ht0M ht1M hspM _ hcM => by
          have hbP1 : progBytesLen (emitPop R_T1) = 8 := by decide
          have hbP0 : progBytesLen (emitPop R_T0) = 8 := by decide
          have hbM : progBytesLen [.inst (.arith (.shift sh R_T0 R_T0 (.reg R_T1)))] =
              instBytes (.inst (.arith (.shift sh R_T0 R_T0 (.reg R_T1)))) := by
            simp [progBytesLen, instBytes]
          have hsM : progStepsLen [.inst (.arith (.shift sh R_T0 R_T0 (.reg R_T1)))] =
              instSteps (.inst (.arith (.shift sh R_T0 R_T0 (.reg R_T1)))) := by
            simp [progStepsLen]
          have hrunM := exec_shift_reg decls K stM panSt.ffi
            (pc + progBytesLen (compileExp L env e1) + progBytesLen (compileExp L env e2) + 16)
            sh R_T0 R_T0 R_T1 hokM hpcM hcM
            (by
              rw [progBytesLen_append, progBytesLen_append, progBytesLen_append, hbP1, hbP0, hbM] at hrange
              exact pcExecRange_sub hrange (by omega) (by omega))
            (by decide) (by decide) (by decide) (by rw [ht1M]; exact hw2Lt)
          rw [← hsM] at hrunM
          refine ⟨_, hrunM,
            ⟨hokM.memDomain_eq, hokM.lr_eq, hokM.be_eq, hokM.align_eq, hokM.not_failed⟩,
            by rw [hbM]; rfl,
            hmemM, by simp only [updPc, updReg, show R_SP ≠ R_T0 by decide, ↓reduceIte]; exact hspM,
            by simp [updPc, updReg, ht0M, ht1M, hwResEq],
            fun r hlo _ _ _ => by
              have h0 : r ≠ R_T0 := by unfold R_T0; omega
              simp [updPc, updReg, h0]⟩)
    refine ⟨st3, by simpa only [List.append_assoc, progStepsLen_append, Nat.add_assoc] using
        AsmRun.trans (AsmRun.trans hrun1 hrun2) hrun3,
      hok3,
      by simpa only [List.append_assoc, progBytesLen_append, Nat.add_assoc] using hpc3,
      by rw [hsp3, hsp2, hsp1]; simp only [flattenWords, List.length_singleton, Nat.mul_one]; bv_omega,
      expRegsPreserved_trans (expRegsPreserved_trans hregs1 hregs2) hregs3,
      ?_, ?_⟩
    · intro i hi
      have : i = 0 := by simp [flattenWords] at hi; omega
      subst this
      have haddr : st.regs R_SP - 8 = st2.regs R_SP + 8 := by
        rw [hsp2, hsp1]; simp only [flattenWords, List.length_singleton, Nat.mul_one]; bv_omega
      simp only [flattenWords, List.getElem_singleton, Nat.mul_zero,
        show BitVec.ofNat 64 0 = 0 from rfl, show ∀ x : BitVec 64, x - 0 = x from fun _ => by simp, haddr]
      exact hws3
    · intro x hx
      have h12 : StackMemFrame st.mem st2.mem (st.regs R_SP)
          (max (expStackNeed env e1) (1 + expStackNeed env e2)) := by
        have hle_sp : 8 * max (expStackNeed env e1) (1 + expStackNeed env e2) ≤ (st.regs R_SP).toNat := by
          have := hspOk.2.1; simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at this; omega
        apply stackMemFrame_comp (k := 1) hle_sp hframe1
        · simpa [hsp1, flattenWords] using hframe2
        · omega
        · omega
      rw [hpres3 x (by rw [hsp2_toNat]; simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hsp16_bound ⊢; omega)]
      exact h12 x hx
  | .cmp cmp e1 e2 =>
    intro _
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
    let midProg : List (HolAsm 64) :=
      [ .inst (.const R_T2 1),
        .jumpCmp cmp R_T0 (.reg R_T1) (BitVec.ofNat 64 (cmpInstBytes cmp + 4)),
        .inst (.const R_T2 0) ]
    simp only [compileExpStack, expStackNeed] at hcode hrange hroom ⊢
    unfold ExpPost
    rw [List.append_assoc, List.append_assoc, List.append_assoc, List.append_assoc] at hcode hrange ⊢
    rw [codeAt_append] at hcode
    obtain ⟨hc1, hcodeRest1⟩ := hcode
    rw [progBytesLen_append] at hrange ⊢; rw [progStepsLen_append]
    obtain ⟨st1, hrun1, hok1, hpc1, hsp1, hregs1, hws1, hframe1⟩ :=
      compileExp_correct L decls K hadm env fw aw ed panSt st pc e1 (.val (.word w1))
        hrel hpc hc1 (pcExecRange_sub hrange (Nat.le_refl _) (by omega)) hwf.1 (by omega) h1
    have hokE1 := stateRel_stackOk hrel (by omega : stackStart + 8 * (fw + ed + expStackNeed env e1) ≤ (st.regs R_FP).toNat)
    have hrel1 : StateRel L decls K env fw aw (ed + 1) panSt st1 :=
      stateRel_of_stackMemFrame hadm hrel hok1 hregs1
        (by rw [hsp1, hrel.spEq]; simp only [flattenWords, List.length_singleton, Nat.mul_one]; rw [BitVec.sub_sub, ← BitVec.ofNat_add]; congr 2)
        hokE1 (by omega) hframe1
    have hfp1 : st1.regs R_FP = st.regs R_FP :=
      hregs1 R_FP (by decide) (by decide) (by decide) (by decide)
    have hcodeRest1' : CodeAt st1.mem st1.memDomain (pc + progBytesLen (compileExp L env e1))
        (compileExp L env e2 ++ (emitPop R_T1 ++ (emitPop R_T0 ++ (midProg ++ emitPush R_T2)))) := by
      have hr := pcExecRange_sub hrange (by omega : pc ≤ pc + progBytesLen (compileExp L env e1))
        (by omega : pc + progBytesLen (compileExp L env e1) + 0 ≤ pc + (progBytesLen (compileExp L env e1) + progBytesLen _))
      have hlo_c : initialPc ≤ pc + progBytesLen (compileExp L env e1) := by
        rcases hr with ⟨a, _⟩ | ⟨a, _⟩
        · exact a
        · simp only [bootstrapAnchorPc, initialPc] at a ⊢; omega
      have hhi_c : pc + progBytesLen (compileExp L env e1) +
          progBytesLen (compileExp L env e2 ++ (emitPop R_T1 ++ (emitPop R_T0 ++ (midProg ++ emitPush R_T2)))) ≤
          initialPc + codeSizeLimit := by
        dsimp only [midProg]
        rcases hrange with ⟨_, b⟩ | ⟨_, b⟩
        · simp only [bootstrapAnchorPc, initialPc, codeSizeLimit, ffiOffset] at b ⊢; omega
        · omega
      rw [hok1.memDomain_eq, ← hrel.okBase.memDomain_eq]
      apply codeAt_preserved_by_ram_write hlo_c hhi_c hcodeRest1
      intro x hx
      have hd := regions_disjoint
      apply hframe1; left; have := hokE1.2.1; simp only [heapStart] at hd; omega
    rw [codeAt_append] at hcodeRest1'
    obtain ⟨hc2, hcodePopOp⟩ := hcodeRest1'
    rw [progBytesLen_append] at hrange ⊢; rw [progStepsLen_append]
    obtain ⟨st2, hrun2, hok2, hpc2, hsp2, hregs2, hws2, hframe2⟩ :=
      compileExp_correct L decls K hadm env fw aw (ed + 1) panSt st1
        (pc + progBytesLen (compileExp L env e1)) e2 (.val (.word w2))
        hrel1 hpc1 hc2 (pcExecRange_sub hrange (by omega) (by omega)) hwf.2 (by rw [hfp1]; omega) h2
    have hokE2 := stateRel_stackOk hrel1 (by rw [hfp1]; omega : stackStart + 8 * (fw + (ed + 1) + expStackNeed env e2) ≤ (st1.regs R_FP).toNat)
    have hneed2 : 1 ≤ expStackNeed env e2 := by
      have h1 := expOutWords_le_stackNeed L env e2 hwf.2
      have hsh2 := evalHOLFinite_shape hrel1 e2 hwf.2 (.val (.word w2)) h2
      rcases hsh2 with ⟨s2, hi2, hs2, _⟩
      simp only [expOutWords, hi2, ← hs2, shapeOfHOLExact, shapeWords] at h1; exact h1
    have hsp16_bound : stackStart + 16 ≤ (st.regs R_SP).toNat := by
      have h1 := hspOk.2.1; simp only [expStackNeed] at h1; omega
    have hsp1_toNat : (st1.regs R_SP).toNat = (st.regs R_SP).toNat - 8 := by
      have hsp8 : 8 ≤ (st.regs R_SP).toNat := by
        simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hsp16_bound; omega
      rw [hsp1]; simp only [flattenWords, List.length_singleton, Nat.mul_one]
      rw [BitVec.toNat_sub_of_le (by simp [BitVec.le_def]; omega)]; simp
    have hsp2_toNat : (st2.regs R_SP).toNat = (st.regs R_SP).toNat - 16 := by
      have hsp16 : 16 ≤ (st.regs R_SP).toNat := by
        simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hsp16_bound; omega
      rw [hsp2, hsp1]; simp only [flattenWords, List.length_singleton, Nat.mul_one, BitVec.sub_sub]
      have h16 : st.regs R_SP - (BitVec.ofNat 64 8 + BitVec.ofNat 64 8) = st.regs R_SP - 16 := by
        congr 1
      rw [h16, BitVec.toNat_sub_of_le (by simp [BitVec.le_def]; omega)]; simp
    have hw1_st2 : wordStoredAt st2.mem (st2.regs R_SP + 8) w1 := by
      have haddr : st2.regs R_SP + 8 = st1.regs R_SP := by
        rw [hsp2]; simp only [flattenWords, List.length_singleton, Nat.mul_one]; bv_omega
      rw [haddr]
      have hw1_st1 : wordStoredAt st1.mem (st1.regs R_SP) w1 := by
        have := hws1 0 (by simp [flattenWords]); simpa [flattenWords, hsp1] using this
      apply wordStoredAt_congr hw1_st1
      intro b hb
      apply hframe2; right
      rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64)]
      have hlt : (st1.regs R_SP).toNat + b < 2 ^ 64 := by
        have := hspOk.2.2; simp only [ramEnd, ramStart, ramSize] at this; omega
      rw [Nat.mod_eq_of_lt hlt]; omega
    have hw2_st2 : wordStoredAt st2.mem (st2.regs R_SP) w2 := by
      have := hws2 0 (by simp [flattenWords]); simpa [flattenWords, hsp2] using this
    have hcodePopOp' : CodeAt st2.mem st2.memDomain
        (pc + progBytesLen (compileExp L env e1) + progBytesLen (compileExp L env e2))
        (emitPop R_T1 ++ emitPop R_T0 ++ midProg ++ emitPush R_T2) := by
      have hr := pcExecRange_sub hrange (by omega : pc ≤ pc + progBytesLen (compileExp L env e1) + progBytesLen (compileExp L env e2))
        (by omega : pc + progBytesLen (compileExp L env e1) + progBytesLen (compileExp L env e2) + 0 ≤ pc + (progBytesLen (compileExp L env e1) + (progBytesLen (compileExp L env e2) + progBytesLen _)))
      have hlo_c : initialPc ≤ pc + progBytesLen (compileExp L env e1) + progBytesLen (compileExp L env e2) := by
        rcases hr with ⟨a, _⟩ | ⟨a, _⟩
        · exact a
        · simp only [bootstrapAnchorPc, initialPc] at a ⊢; omega
      have hhi_c : pc + progBytesLen (compileExp L env e1) + progBytesLen (compileExp L env e2) +
          progBytesLen (emitPop R_T1 ++ emitPop R_T0 ++ midProg ++ emitPush R_T2) ≤
          initialPc + codeSizeLimit := by
        dsimp only [midProg]
        simp only [List.append_assoc] at hrange ⊢
        rcases hrange with ⟨_, b⟩ | ⟨_, b⟩
        · simp only [bootstrapAnchorPc, initialPc, codeSizeLimit, ffiOffset] at b ⊢; omega
        · omega
      rw [hok2.memDomain_eq, ← hok1.memDomain_eq]
      apply codeAt_preserved_by_ram_write hlo_c hhi_c
      · simpa only [List.append_assoc] using hcodePopOp
      · intro x hx
        have hd := regions_disjoint
        apply hframe2; left; have := hokE2.2.1; simp only [heapStart] at hd; omega
    obtain ⟨st3, hrun3, hok3, hpc3, hsp3, hregs3, hws3, hpres3⟩ :=
      exec_pop2_op_push decls K hadm st2 panSt.ffi
        (pc + progBytesLen (compileExp L env e1) + progBytesLen (compileExp L env e2))
        midProg R_T2 w1 w2 (if wordCmpHOL cmp w1 w2 then 1 else 0) 0
        hok2 hpc2 hcodePopOp'
        (by dsimp only [midProg]; simp only [List.append_assoc] at hrange ⊢; exact pcExecRange_sub hrange (by omega) (by omega))
        (by decide) (by decide)
        ⟨by rw [hsp2_toNat]; have := hspOk.1; omega,
         by rw [hsp2_toNat]; omega,
         by rw [hsp2_toNat]; have := hspOk.2.2; omega⟩
        (by rw [hsp2_toNat]; have h22 := hspOk.2.2; have h16 : 16 ≤ (st.regs R_SP).toNat := by { simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hsp16_bound; omega }; omega)
        hw2_st2 hw1_st2
        (fun stM hokM hpcM hmemM ht0M ht1M hspM _ hcM => by
          have hbP1 : progBytesLen (emitPop R_T1) = 8 := by decide
          have hbP0 : progBytesLen (emitPop R_T0) = 8 := by decide
          have hrM : PcExecRange (pc + progBytesLen (compileExp L env e1) + progBytesLen (compileExp L env e2) + 16)
              (progBytesLen midProg) := by
            dsimp only [midProg]
            rw [progBytesLen_append, progBytesLen_append, progBytesLen_append, hbP1, hbP0] at hrange
            exact pcExecRange_sub hrange (by omega) (by omega)
          obtain ⟨stM', hrunM, hokM', hpcM', hmemM', hspM', ht2M', hregsM'⟩ :=
            exec_cmp_mid decls K stM panSt.ffi
              (pc + progBytesLen (compileExp L env e1) + progBytesLen (compileExp L env e2) + 16)
              cmp w1 w2 hokM hpcM ht0M ht1M hcM hrM
          exact ⟨stM', hrunM, hokM', hpcM', hmemM'.trans hmemM, hspM'.trans hspM, ht2M', hregsM'⟩)
    refine ⟨st3, by simpa only [List.append_assoc, progStepsLen_append, Nat.add_assoc] using
        AsmRun.trans (AsmRun.trans hrun1 hrun2) hrun3,
      hok3,
      by simpa only [List.append_assoc, progBytesLen_append, Nat.add_assoc] using hpc3,
      by rw [hsp3, hsp2, hsp1]; simp only [flattenWords, List.length_singleton, Nat.mul_one]; bv_omega,
      expRegsPreserved_trans (expRegsPreserved_trans hregs1 hregs2) hregs3,
      ?_, ?_⟩
    · intro i hi
      have : i = 0 := by simp [flattenWords] at hi; omega
      subst this
      have haddr : st.regs R_SP - 8 = st2.regs R_SP + 8 := by
        rw [hsp2, hsp1]; simp only [flattenWords, List.length_singleton, Nat.mul_one]; bv_omega
      simp only [flattenWords, List.getElem_singleton, Nat.mul_zero,
        show BitVec.ofNat 64 0 = 0 from rfl, show ∀ x : BitVec 64, x - 0 = x from fun _ => by simp, haddr]
      exact hws3
    · intro x hx
      have h12 : StackMemFrame st.mem st2.mem (st.regs R_SP)
          (max (expStackNeed env e1) (1 + expStackNeed env e2)) := by
        have hle_sp : 8 * max (expStackNeed env e1) (1 + expStackNeed env e2) ≤ (st.regs R_SP).toNat := by
          have := hspOk.2.1; simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at this; omega
        apply stackMemFrame_comp (k := 1) hle_sp hframe1
        · simpa [hsp1, flattenWords] using hframe2
        · omega
        · omega
      rw [hpres3 x (by rw [hsp2_toNat]; simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at hsp16_bound ⊢; omega)]
      exact h12 x hx
  | .rstruct es =>
    intro _
    -- Prove list evaluation inline using structural IH on elements of `es`
    simp only [expWf] at hwf
    simp only [PanSemStateFiniteExact.evalHOLFinite, evalHOLExact, Option.map_eq_some_iff] at heval
    obtain ⟨vs, hvs, rfl⟩ := heval
    simp only [compileExpStack, expStackNeed, flattenWords] at hcode hrange hroom ⊢
    -- Induction on `es`
    have hlist : ∀ (xs : List (ExpHOL 64)) (us : List (ValueHOL 64))
        (ed0 pc0 : Nat) (st0 : AsmState 64),
        (∀ x ∈ xs, ∀ (ed' pc' : Nat) (st' : AsmState 64) (u' : ValueHOL 64),
          StateRel L decls K env fw aw ed' panSt st' →
          st'.pc = BitVec.ofNat 64 pc' →
          CodeAt st'.mem st'.memDomain pc' (compileExp L env x) →
          PcExecRange pc' (progBytesLen (compileExp L env x)) →
          expWf L env x = true →
          stackStart + 8 * (fw + ed' + expStackNeed env x) ≤ (st'.regs R_FP).toNat →
          panSt.evalHOLFinite x = some u' →
          ExpPost decls K st' panSt.ffi pc' (compileExp L env x) (expStackNeed env x) (flattenWords u')) →
        StateRel L decls K env fw aw ed0 panSt st0 →
        st0.pc = BitVec.ofNat 64 pc0 →
        CodeAt st0.mem st0.memDomain pc0 (compileExpList L env xs) →
        PcExecRange pc0 (progBytesLen (compileExpList L env xs)) →
        expListWf L env xs = true →
        stackStart + 8 * (fw + ed0 + expListStackNeed env xs) ≤ (st0.regs R_FP).toNat →
        evalListHOLExact panSt.toExact xs = some us →
        ExpPost decls K st0 panSt.ffi pc0 (compileExpList L env xs) (expListStackNeed env xs) (flattenWordsList us) := by
      intro xs
      induction xs with
      | nil =>
        intro us ed0 pc0 st0 _ hrel0 hpc0 _ _ _ _ hl
        simp only [evalListHOLExact, Option.some.injEq] at hl; subst hl
        unfold ExpPost; simp only [compileExpList, progStepsLen_nil, progBytesLen_nil, Nat.add_zero]
        exact ⟨st0, AsmRun.refl _ _ _, hrel0.okBase, hpc0,
          by simp [flattenWordsList], expRegsPreserved_refl _, wordsStoredDown_nil _ _,
          stackMemFrame_refl _ _ _⟩
      | cons a as ih =>
        intro us ed0 pc0 st0 hih hrel0 hpc0 hcode0 hrange0 hwf0 hroom0 hl
        simp only [expListWf, Bool.and_eq_true] at hwf0
        simp only [evalListHOLExact] at hl
        cases ha : evalHOLExact panSt.toExact a with
        | none => simp [ha] at hl
        | some u =>
          cases has : evalListHOLExact panSt.toExact as with
          | none => simp [ha, has] at hl
          | some restUs =>
            simp only [ha, has, Option.some.injEq] at hl; subst hl
            simp only [compileExpList, expListStackNeed, flattenWordsList] at hcode0 hrange0 hroom0 ⊢
            unfold ExpPost
            rw [codeAt_append] at hcode0
            obtain ⟨hca, hcas⟩ := hcode0
            rw [progBytesLen_append] at hrange0 ⊢; rw [progStepsLen_append]
            obtain ⟨sha, hia, hsha, hfla⟩ := evalHOLFinite_shape hrel0 a hwf0.1 u ha
            have hlen_u : (flattenWords u).length = expOutWords env a := by
              rw [flattenWords_length_eq_shapeWords u (by rw [hsha]; exact hfla), hsha]
              simp [expOutWords, hia]
            obtain ⟨st1, hrun1, hok1, hpc1, hsp1, hregs1, hws1, hframe1⟩ :=
              hih a (by simp) ed0 pc0 st0 u hrel0 hpc0 hca
                (pcExecRange_sub hrange0 (Nat.le_refl _) (by omega)) hwf0.1 (by omega) ha
            have hokA := stateRel_stackOk hrel0 (by omega : stackStart + 8 * (fw + ed0 + expStackNeed env a) ≤ (st0.regs R_FP).toNat)
            have hrel1 : StateRel L decls K env fw aw (ed0 + (flattenWords u).length) panSt st1 :=
              stateRel_of_stackMemFrame hadm hrel0 hok1 hregs1
                (by rw [hsp1, hrel0.spEq, BitVec.sub_sub, ← BitVec.ofNat_add]; congr 2; omega)
                hokA (by omega) hframe1
            have hcas1 : CodeAt st1.mem st1.memDomain (pc0 + progBytesLen (compileExp L env a))
                (compileExpList L env as) := by
              have hr := pcExecRange_sub hrange0 (by omega : pc0 ≤ pc0 + progBytesLen (compileExp L env a))
                (by omega : pc0 + progBytesLen (compileExp L env a) + 0 ≤ pc0 + (progBytesLen (compileExp L env a) + progBytesLen (compileExpList L env as)))
              have hlo_c : initialPc ≤ pc0 + progBytesLen (compileExp L env a) := by
                rcases hr with ⟨x, _⟩ | ⟨x, _⟩
                · exact x
                · simp only [bootstrapAnchorPc, initialPc] at x ⊢; omega
              have hhi_c : pc0 + progBytesLen (compileExp L env a) + progBytesLen (compileExpList L env as) ≤
                  initialPc + codeSizeLimit := by
                rcases hrange0 with ⟨_, b⟩ | ⟨_, b⟩
                · simp only [bootstrapAnchorPc, initialPc, codeSizeLimit, ffiOffset] at b ⊢; omega
                · omega
              rw [hok1.memDomain_eq, ← hrel0.okBase.memDomain_eq]
              apply codeAt_preserved_by_ram_write hlo_c hhi_c hcas
              intro x hx
              have hd := regions_disjoint
              apply hframe1; left; have := hokA.2.1; simp only [heapStart] at hd; omega
            have hfp1 : st1.regs R_FP = st0.regs R_FP :=
              hregs1 R_FP (by decide) (by decide) (by decide) (by decide)
            obtain ⟨st2, hrun2, hok2, hpc2, hsp2, hregs2, hws2, hframe2⟩ :=
              ih restUs (ed0 + (flattenWords u).length) (pc0 + progBytesLen (compileExp L env a)) st1
                (fun x hx => hih x (by simp [hx])) hrel1 hpc1 hcas1
                (pcExecRange_sub hrange0 (by omega) (by omega)) hwf0.2
                (by rw [hfp1, hlen_u]; omega) has
            refine ⟨st2, AsmRun.trans hrun1 hrun2, hok2,
              by simpa only [Nat.add_assoc] using hpc2,
              by rw [hsp2, hsp1, BitVec.sub_sub, ← BitVec.ofNat_add, List.length_append]; congr 2; omega,
              expRegsPreserved_trans hregs1 hregs2, ?_, ?_⟩
            · apply wordsStoredDown_append
              · apply wordsStoredDown_congr hws1
                intro i hi b hb
                apply hframe2; right
                rw [hsp1]
                have hsp0Ok := stateRel_stackOk hrel0 (by omega : stackStart + 8 * (fw + ed0 + max (expStackNeed env a) (expOutWords env a + expListStackNeed env as)) ≤ (st0.regs R_FP).toNat)
                have hle_sp : 8 * (flattenWords u).length ≤ (st0.regs R_SP).toNat := by
                  have := hsp0Ok.2.1; simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at this; omega
                have hlt64 : 8 * (flattenWords u).length < 2 ^ 64 := by have := (st0.regs R_SP).isLt; omega
                have hsp1_nat : (st0.regs R_SP - BitVec.ofNat 64 (8 * (flattenWords u).length)).toNat =
                    (st0.regs R_SP).toNat - 8 * (flattenWords u).length := by
                  rw [BitVec.toNat_sub_of_le (by simp [BitVec.le_def, BitVec.toNat_ofNat, Nat.mod_eq_of_lt hlt64]; omega),
                    BitVec.toNat_ofNat, Nat.mod_eq_of_lt hlt64]
                rw [hsp1_nat]
                have haddr_eq : st0.regs R_SP - 8 - BitVec.ofNat 64 (8 * i) + BitVec.ofNat 64 b =
                    st0.regs R_SP - BitVec.ofNat 64 (8 * (i + 1) - b) := by
                  have : 8 * (i + 1) = (8 * (i + 1) - b) + b := by omega
                  apply BitVec.eq_of_toNat_eq; bv_omega
                rw [haddr_eq]
                have hle_i : 8 * (i + 1) - b ≤ (st0.regs R_SP).toNat := by omega
                have hlt_i : 8 * (i + 1) - b < 2 ^ 64 := by omega
                rw [BitVec.toNat_sub_of_le (by simp [BitVec.le_def, BitVec.toNat_ofNat, Nat.mod_eq_of_lt hlt_i]; omega),
                  BitVec.toNat_ofNat, Nat.mod_eq_of_lt hlt_i]
                omega
              · have haddr : st0.regs R_SP - 8 - BitVec.ofNat 64 (8 * (flattenWords u).length) =
                    st1.regs R_SP - 8 := by rw [hsp1]; bv_omega
                rw [haddr]; exact hws2
            · have hsp0Ok := stateRel_stackOk hrel0 (by omega : stackStart + 8 * (fw + ed0 + max (expStackNeed env a) (expOutWords env a + expListStackNeed env as)) ≤ (st0.regs R_FP).toNat)
              have hle_sp : 8 * max (expStackNeed env a) (expOutWords env a + expListStackNeed env as) ≤ (st0.regs R_SP).toNat := by
                have := hsp0Ok.2.1; simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at this; omega
              apply stackMemFrame_comp (k := (flattenWords u).length) hle_sp hframe1
              · simpa [hsp1] using hframe2
              · omega
              · omega
    exact hlist es vs ed pc st
      (fun x hx ed' pc' st' u' hr hp hc hrg hwx hrm hev =>
        compileExp_correct L decls K hadm env fw aw ed' panSt st' pc' x u' hr hp hc hrg hwx hrm hev)
      hrel hpc hcode hrange hwf hroom hvs
  | .op bop [] =>
    intro _
    simp only [expWf, Bool.and_eq_true] at hwf
    simp only [PanSemStateFiniteExact.evalHOLFinite, evalHOLExact, evalListHOLExact,
      List.all_nil, ↓reduceIte, Option.map_eq_some_iff] at heval
    obtain ⟨wRes, hwop, rfl⟩ := heval
    cases bop with
    | sub => simp at hwf
    | and =>
      simp only [wordOpHOL, wordOp, Option.some.injEq] at hwop; subst hwop
      simp only [compileExpStack, binopIdentity, expStackNeed] at hcode hrange hspOk ⊢
      rw [show ~~~(0 : BitVec 64) = (-1 : BitVec 64) by decide]
      exact exec_const_push decls K hadm st panSt.ffi pc (-1) 1 hrel.okBase hpc hcode hrange (Nat.le_refl 1) hspOk
    | add | or | xor =>
      simp only [wordOpHOL, wordOp, Option.some.injEq] at hwop; subst hwop
      simp only [compileExpStack, binopIdentity, expStackNeed] at hcode hrange hspOk ⊢
      exact exec_const_push decls K hadm st panSt.ffi pc 0 1 hrel.okBase hpc hcode hrange (Nat.le_refl 1) hspOk
  | .op bop (e0 :: rest) =>
    intro hcanC
    simp only [expWf, Bool.and_eq_true] at hwf
    simp only [PanSemStateFiniteExact.evalHOLFinite, evalHOLExact] at heval
    cases hl : evalListHOLExact panSt.toExact (e0 :: rest) with
    | none => simp [hl] at heval
    | some vs =>
      simp only [hl] at heval
      split_ifs at heval with hall
      simp only [Option.map_eq_some_iff] at heval
      obtain ⟨wRes, hwop, rfl⟩ := heval
      simp only [expListWf, Bool.and_eq_true] at hwf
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
                      clear hcanC hEq hwf hwop hall he0 hcode hrange hroom hspOk
                      revert hrest
                      induction rest generalizing vsRest with
                      | nil => intro hrest; simp [evalListHOLExact] at hrest; subst hrest; rfl
                      | cons a as iha =>
                        intro hrest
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
                simp only [compileExpStack, expStackNeed] at hcode hrange hroom ⊢
                unfold ExpPost
                rw [codeAt_append] at hcode
                obtain ⟨hc0, hcRest⟩ := hcode
                rw [progBytesLen_append] at hrange ⊢; rw [progStepsLen_append]
                -- Step 1: evaluate `e0` pushing `w0`
                obtain ⟨st1, hrun1, hok1, hpc1, hsp1, hregs1, hws1, hframe1⟩ :=
                  compileExp_correct L decls K hadm env fw aw ed panSt st pc e0 (.val (.word w0))
                    hrel hpc hc0 (pcExecRange_sub hrange (Nat.le_refl _) (by omega)) hwf.1.1 (by omega) he0
                have hokE0 := stateRel_stackOk hrel (by omega : stackStart + 8 * (fw + ed + expStackNeed env e0) ≤ (st.regs R_FP).toNat)
                have hrel1 : StateRel L decls K env fw aw (ed + 1) panSt st1 :=
                  stateRel_of_stackMemFrame hadm hrel hok1 hregs1
                    (by rw [hsp1, hrel.spEq]; simp only [flattenWords, List.length_singleton, Nat.mul_one]; rw [BitVec.sub_sub, ← BitVec.ofNat_add]; congr 2)
                    hokE0 (by omega) hframe1
                have hcRest1 : CodeAt st1.mem st1.memDomain (pc + progBytesLen (compileExp L env e0))
                    (compileOpRest L env bop rest) := by
                  have hr := pcExecRange_sub hrange (by omega : pc ≤ pc + progBytesLen (compileExp L env e0))
                    (by omega : pc + progBytesLen (compileExp L env e0) + 0 ≤ pc + (progBytesLen (compileExp L env e0) + progBytesLen (compileOpRest L env bop rest)))
                  have hlo_c : initialPc ≤ pc + progBytesLen (compileExp L env e0) := by
                    rcases hr with ⟨a, _⟩ | ⟨a, _⟩
                    · exact a
                    · simp only [bootstrapAnchorPc, initialPc] at a ⊢; omega
                  have hhi_c : pc + progBytesLen (compileExp L env e0) + progBytesLen (compileOpRest L env bop rest) ≤
                      initialPc + codeSizeLimit := by
                    rcases hrange with ⟨_, b⟩ | ⟨_, b⟩
                    · simp only [bootstrapAnchorPc, initialPc, codeSizeLimit, ffiOffset] at b ⊢; omega
                    · omega
                  rw [hok1.memDomain_eq, ← hrel.okBase.memDomain_eq]
                  apply codeAt_preserved_by_ram_write hlo_c hhi_c hcRest
                  intro x hx
                  have hd := regions_disjoint
                  apply hframe1; left; have := hokE0.2.1; simp only [heapStart] at hd; omega
                -- Step 2: fold `compileOpRest` over `rest`
                have hfold : ∀ (xs : List (ExpHOL 64)) (us : List (ValueHOL 64))
                    (acc : BitVec 64) (pcA : Nat) (stA : AsmState 64),
                    (∀ x ∈ xs, ∀ (ed' pc' : Nat) (st' : AsmState 64) (u' : ValueHOL 64),
                      StateRel L decls K env fw aw ed' panSt st' →
                      st'.pc = BitVec.ofNat 64 pc' →
                      CodeAt st'.mem st'.memDomain pc' (compileExp L env x) →
                      PcExecRange pc' (progBytesLen (compileExp L env x)) →
                      expWf L env x = true →
                      stackStart + 8 * (fw + ed' + expStackNeed env x) ≤ (st'.regs R_FP).toNat →
                      panSt.evalHOLFinite x = some u' →
                      ExpPost decls K st' panSt.ffi pc' (compileExp L env x) (expStackNeed env x) (flattenWords u')) →
                    -- `stA` came from `st` preserving non-scratch regs and stack frame
                    ExpRegsPreserved st.regs stA.regs →
                    StackMemFrame st.mem stA.mem (st.regs R_SP)
                      (max (expStackNeed env e0) (1 + expOpRestStackNeed env rest)) →
                    StateRel L decls K env fw aw (ed + 1) panSt stA →
                    stA.pc = BitVec.ofNat 64 pcA →
                    stA.regs R_SP = st.regs R_SP - 8 →
                    wordStoredAt stA.mem (st.regs R_SP - 8) acc →
                    CodeAt stA.mem stA.memDomain pcA (compileOpRest L env bop xs) →
                    PcExecRange pcA (progBytesLen (compileOpRest L env bop xs)) →
                    expListWf L env xs = true →
                    expOpRestStackNeed env xs ≤ expOpRestStackNeed env rest →
                    stackStart + 8 * (fw + (ed + 1) + expOpRestStackNeed env xs) ≤ (stA.regs R_FP).toNat →
                    evalListHOLExact panSt.toExact xs = some us →
                    us.all valueIsWord = true →
                    ∃ stB : AsmState 64,
                      AsmRun (mkSubmission decls K) stA panSt.ffi
                        (progStepsLen (compileOpRest L env bop xs)) stB panSt.ffi ∧
                      AsmOkBase (mkSubmission decls K) stB ∧
                      stB.pc = BitVec.ofNat 64 (pcA + progBytesLen (compileOpRest L env bop xs)) ∧
                      stB.regs R_SP = st.regs R_SP - 8 ∧
                      ExpRegsPreserved stA.regs stB.regs ∧
                      wordStoredAt stB.mem (st.regs R_SP - 8)
                        ((us.map valueWord).foldl (evalBinopWord bop) acc) ∧
                      StackMemFrame stA.mem stB.mem (st.regs R_SP) (1 + expOpRestStackNeed env xs) := by
                  intro xs
                  induction xs with
                  | nil =>
                    intro us acc pcA stA _ _ _ hrelA hpcA hspA hacc _ _ _ _ _ hl _
                    simp only [evalListHOLExact, Option.some.injEq] at hl; subst hl
                    simp only [compileOpRest, progStepsLen_nil, progBytesLen_nil, Nat.add_zero]
                    exact ⟨stA, AsmRun.refl _ _ _, hrelA.okBase, hpcA,
                      hspA, expRegsPreserved_refl _, hacc, stackMemFrame_refl _ _ _⟩
                  | cons a as iha =>
                    intro us acc pcA stA hih hregsStA hframeStA hrelA hpcA hspA hacc hcodeA hrangeA hwfA hleRest hroomA hl hallA
                    simp only [expListWf, Bool.and_eq_true] at hwfA
                    simp only [evalListHOLExact] at hl
                    cases ha1 : evalHOLExact panSt.toExact a with
                    | none => simp [ha1] at hl
                    | some ua =>
                      cases has1 : evalListHOLExact panSt.toExact as with
                      | none => simp [ha1, has1] at hl
                      | some restUs =>
                        simp only [ha1, has1, Option.some.injEq] at hl; subst hl
                        simp only [List.all_cons, Bool.and_eq_true] at hallA
                        cases ua with
                        | rStruct _ | nStruct _ _ => simp [valueIsWord] at hallA
                        | val wla =>
                          cases wla with
                          | word wa =>
                            simp only [compileOpRest, expOpRestStackNeed] at hcodeA hrangeA hroomA ⊢
                            rw [List.append_assoc, List.append_assoc, List.append_assoc, List.append_assoc] at hcodeA hrangeA ⊢
                            rw [codeAt_append] at hcodeA
                            obtain ⟨hca, hcRestA⟩ := hcodeA
                            rw [progBytesLen_append] at hrangeA ⊢; rw [progStepsLen_append]
                            -- Evaluate `a`
                            obtain ⟨stA1, hrunA1, hokA1, hpcA1, hspA1, hregsA1, hwsA1, hframeA1⟩ :=
                              hih a (by simp) (ed + 1) pcA stA (.val (.word wa)) hrelA hpcA hca
                                (pcExecRange_sub hrangeA (Nat.le_refl _) (by omega)) hwfA.1 (by omega) ha1
                            have hokEa := stateRel_stackOk hrelA (by omega : stackStart + 8 * (fw + (ed + 1) + expStackNeed env a) ≤ (stA.regs R_FP).toNat)
                            have hspA1_toNat : (stA1.regs R_SP).toNat = (st.regs R_SP).toNat - 16 := by
                              have hsp16 : 16 ≤ (st.regs R_SP).toNat := by
                                have h1 := hokEa.2.1; rw [hspA] at h1
                                have hsp8 : 8 ≤ (st.regs R_SP).toNat := by
                                  have := hspOk.2.1; simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at this; omega
                                have h8 : (st.regs R_SP - 8).toNat = (st.regs R_SP).toNat - 8 := by
                                  rw [BitVec.toNat_sub_of_le (by simp [BitVec.le_def]; omega)]; simp
                                simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at h1; omega
                              rw [hspA1, hspA]; simp only [flattenWords, List.length_singleton, Nat.mul_one, BitVec.sub_sub]
                              have h16 : st.regs R_SP - (8 + BitVec.ofNat 64 8) = st.regs R_SP - 16 := by
                                congr 1
                              rw [h16, BitVec.toNat_sub_of_le (by simp [BitVec.le_def]; omega)]; simp
                            have hacc_stA1 : wordStoredAt stA1.mem (stA1.regs R_SP + 8) acc := by
                              have haddr : stA1.regs R_SP + 8 = st.regs R_SP - 8 := by
                                rw [hspA1, hspA]; simp only [flattenWords, List.length_singleton, Nat.mul_one]; bv_omega
                              rw [haddr]
                              apply wordStoredAt_congr hacc
                              intro b hb
                              apply hframeA1; right; rw [hspA]
                              rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64)]
                              have hlt : (st.regs R_SP - 8).toNat + b < 2 ^ 64 := by
                                have := hspOk.2.2; simp only [ramEnd, ramStart, ramSize] at this
                                have hsp8 : 8 ≤ (st.regs R_SP).toNat := by
                                  have := hspOk.2.1; simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at this; omega
                                have : (st.regs R_SP - 8).toNat = (st.regs R_SP).toNat - 8 := by
                                  rw [BitVec.toNat_sub_of_le (by simp [BitVec.le_def]; omega)]; simp
                                omega
                              rw [Nat.mod_eq_of_lt hlt]; omega
                            have hwa_stA1 : wordStoredAt stA1.mem (stA1.regs R_SP) wa := by
                              have := hwsA1 0 (by simp [flattenWords]); simpa [flattenWords, hspA1] using this
                            -- Preserve code for `pop2_op_push` + `compileOpRest as`
                            have hcRestA1 : CodeAt stA1.mem stA1.memDomain (pcA + progBytesLen (compileExp L env a))
                                ((emitPop R_T1 ++ emitPop R_T0 ++ [.inst (.arith (.binop bop R_T0 R_T0 (.reg R_T1)))] ++ emitPush R_T0) ++
                                 compileOpRest L env bop as) := by
                              have hr := pcExecRange_sub hrangeA (by omega : pcA ≤ pcA + progBytesLen (compileExp L env a))
                                (by omega : pcA + progBytesLen (compileExp L env a) + 0 ≤ pcA + (progBytesLen (compileExp L env a) + progBytesLen _))
                              have hlo_c : initialPc ≤ pcA + progBytesLen (compileExp L env a) := by
                                rcases hr with ⟨x, _⟩ | ⟨x, _⟩
                                · exact x
                                · simp only [bootstrapAnchorPc, initialPc] at x ⊢; omega
                              have hhi_c : pcA + progBytesLen (compileExp L env a) +
                                  progBytesLen ((emitPop R_T1 ++ emitPop R_T0 ++ [.inst (.arith (.binop bop R_T0 R_T0 (.reg R_T1)))] ++ emitPush R_T0) ++
                                   compileOpRest L env bop as) ≤ initialPc + codeSizeLimit := by
                                simp only [List.append_assoc] at hrangeA ⊢
                                rcases hrangeA with ⟨_, b⟩ | ⟨_, b⟩
                                · simp only [bootstrapAnchorPc, initialPc, codeSizeLimit, ffiOffset] at b ⊢; omega
                                · omega
                              rw [hokA1.memDomain_eq, ← hrelA.okBase.memDomain_eq]
                              apply codeAt_preserved_by_ram_write hlo_c hhi_c
                              · simpa only [List.append_assoc] using hcRestA
                              · intro x hx
                                have hd := regions_disjoint
                                apply hframeA1; left; have := hokEa.2.1; simp only [heapStart] at hd; omega
                            rw [codeAt_append] at hcRestA1
                            obtain ⟨hcPopOp, hcTail⟩ := hcRestA1
                            -- Run `exec_pop2_op_push` with `binop bop`
                            have hpopBytes : progBytesLen (emitPop R_T1 ++ emitPop R_T0 ++
                                [.inst (.arith (.binop bop R_T0 R_T0 (.reg R_T1)))] ++ emitPush R_T0) = 28 := by
                              cases bop <;> decide
                            have hpopSteps : progStepsLen (emitPop R_T1 ++ emitPop R_T0 ++
                                [.inst (.arith (.binop bop R_T0 R_T0 (.reg R_T1)))] ++ emitPush R_T0) = 7 := by
                              cases bop <;> decide
                            have hneed_a_pos : 1 ≤ expStackNeed env a := by
                              have h1 := expOutWords_le_stackNeed L env a hwfA.1
                              have hsha := evalHOLFinite_shape hrelA a hwfA.1 (.val (.word wa)) ha1
                              rcases hsha with ⟨sa, hia, hsa, _⟩
                              simp only [expOutWords, hia, ← hsa, shapeOfHOLExact, shapeWords] at h1; exact h1
                            obtain ⟨stA2, hrunA2, hokA2, hpcA2, hspA2, hregsA2, hwsA2, hpresA2⟩ :=
                              exec_pop2_op_push decls K hadm stA1 panSt.ffi
                                (pcA + progBytesLen (compileExp L env a))
                                [.inst (.arith (.binop bop R_T0 R_T0 (.reg R_T1)))] R_T0 acc wa
                                (evalBinopWord bop acc wa) 0
                                hokA1 hpcA1 hcPopOp
                                (by
                                  have h1 : progBytesLen (emitPop R_T1 ++ (emitPop R_T0 ++
                                      ([.inst (.arith (.binop bop R_T0 R_T0 (.reg R_T1)))] ++ (emitPush R_T0 ++ compileOpRest L env bop as)))) =
                                      28 + progBytesLen (compileOpRest L env bop as) := by
                                    have h2 : emitPop R_T1 ++ (emitPop R_T0 ++ ([.inst (.arith (.binop bop R_T0 R_T0 (.reg R_T1)))] ++ (emitPush R_T0 ++ compileOpRest L env bop as))) =
                                        (emitPop R_T1 ++ emitPop R_T0 ++ [.inst (.arith (.binop bop R_T0 R_T0 (.reg R_T1)))] ++ emitPush R_T0) ++ compileOpRest L env bop as := by
                                      simp [List.append_assoc]
                                    rw [h2, progBytesLen_append, hpopBytes]
                                  rw [h1] at hrangeA
                                  rw [hpopBytes]
                                  exact pcExecRange_sub hrangeA (by omega) (by omega))
                                (by decide) (by decide)
                                ⟨by rw [hspA1_toNat]; have := hspOk.1; omega,
                                 by rw [hspA1_toNat]; have := hokEa.2.1; rw [hspA] at this
                                    have hsp8 : 8 ≤ (st.regs R_SP).toNat := by
                                      have := hspOk.2.1; simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at this; omega
                                    have : (st.regs R_SP - 8).toNat = (st.regs R_SP).toNat - 8 := by
                                      rw [BitVec.toNat_sub_of_le (by simp [BitVec.le_def]; omega)]; simp
                                    omega,
                                 by rw [hspA1_toNat]; have := hspOk.2.2; omega⟩
                                (by rw [hspA1_toNat]; have := hspOk.2.1; have := hspOk.2.2; simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at *; omega)
                                hwa_stA1 hacc_stA1
                                (fun stM hokM hpcM hmemM ht0M ht1M hspM _ hcM => by
                                  have hrunM := exec_binop_reg decls K stM panSt.ffi
                                    (pcA + progBytesLen (compileExp L env a) + 16) bop R_T0 R_T0 R_T1
                                    hokM hpcM hcM
                                    (by
                                      have h1 : progBytesLen (emitPop R_T1 ++ (emitPop R_T0 ++
                                          ([.inst (.arith (.binop bop R_T0 R_T0 (.reg R_T1)))] ++ (emitPush R_T0 ++ compileOpRest L env bop as)))) =
                                          28 + progBytesLen (compileOpRest L env bop as) := by
                                        have h2 : emitPop R_T1 ++ (emitPop R_T0 ++ ([.inst (.arith (.binop bop R_T0 R_T0 (.reg R_T1)))] ++ (emitPush R_T0 ++ compileOpRest L env bop as))) =
                                            (emitPop R_T1 ++ emitPop R_T0 ++ [.inst (.arith (.binop bop R_T0 R_T0 (.reg R_T1)))] ++ emitPush R_T0) ++ compileOpRest L env bop as := by
                                          simp [List.append_assoc]
                                        rw [h2, progBytesLen_append, hpopBytes]
                                      rw [h1] at hrangeA
                                      exact pcExecRange_sub hrangeA (by omega) (by omega))
                                    (by decide) (by decide) (by decide)
                                  have hbB : progBytesLen [.inst (.arith (.binop bop R_T0 R_T0 (.reg R_T1)))] = 4 := by
                                    cases bop <;> decide
                                  have hsB : progStepsLen [.inst (.arith (.binop bop R_T0 R_T0 (.reg R_T1)))] = 1 := by
                                    cases bop <;> decide
                                  rw [← hsB] at hrunM
                                  refine ⟨_, hrunM,
                                    ⟨hokM.memDomain_eq, hokM.lr_eq, hokM.be_eq, hokM.align_eq, hokM.not_failed⟩,
                                    by rw [hbB]; rfl, hmemM,
                                    by simp only [updPc, binopUpd, updReg, show R_SP ≠ R_T0 by decide, ↓reduceIte]; exact hspM,
                                    by cases bop <;> simp [updPc, binopUpd, updReg, evalBinopWord, ht0M, ht1M],
                                    fun r hlo _ _ _ => by
                                      have h0 : r ≠ R_T0 := by unfold R_T0; omega
                                      simp [updPc, binopUpd, updReg, h0]⟩)
                            have hspA2_eq : stA2.regs R_SP = st.regs R_SP - 8 := by
                              rw [hspA2, hspA1, hspA]; simp only [flattenWords, List.length_singleton, Nat.mul_one]; bv_omega
                            have hframeA12 : StackMemFrame stA.mem stA2.mem (st.regs R_SP) (1 + expStackNeed env a) := by
                              intro x hx
                              have hsp16 : 16 ≤ (st.regs R_SP).toNat := by
                                have h1 := hokEa.2.1; rw [hspA] at h1
                                have hsp8 : 8 ≤ (st.regs R_SP).toNat := by
                                  have := hspOk.2.1; simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at this; omega
                                have h8 : (st.regs R_SP - 8).toNat = (st.regs R_SP).toNat - 8 := by
                                  rw [BitVec.toNat_sub_of_le (by simp [BitVec.le_def]; omega)]; simp
                                simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at h1; omega
                              rw [hpresA2 x (by rw [hspA1_toNat]; omega)]
                              apply hframeA1; rw [hspA]
                              have hsp8 : 8 ≤ (st.regs R_SP).toNat := by
                                have := hspOk.2.1; simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at this; omega
                              have : (st.regs R_SP - 8).toNat = (st.regs R_SP).toNat - 8 := by
                                rw [BitVec.toNat_sub_of_le (by simp [BitVec.le_def]; omega)]; simp
                              omega
                            -- Re-establish `StateRel` at `stA2` directly from `hrel`!
                            have hregsStA2 : ExpRegsPreserved st.regs stA2.regs :=
                              expRegsPreserved_trans hregsStA (expRegsPreserved_trans hregsA1 hregsA2)
                            have hframeStA2 : StackMemFrame st.mem stA2.mem (st.regs R_SP)
                                (max (expStackNeed env e0) (1 + expOpRestStackNeed env rest)) := by
                              intro x hx
                              rw [hframeA12 x (by simp only [expOpRestStackNeed] at hleRest; omega)]
                              exact hframeStA x hx
                            have hrelA2 : StateRel L decls K env fw aw (ed + 1) panSt stA2 :=
                              stateRel_of_stackMemFrame hadm hrel hokA2 hregsStA2
                                (by rw [hspA2_eq, hrel.spEq, BitVec.sub_sub, show (8 : BitVec 64) = BitVec.ofNat 64 8 from rfl, ← BitVec.ofNat_add]; congr 2)
                                hspOk (by omega) hframeStA2
                            have hcTail2 : CodeAt stA2.mem stA2.memDomain
                                (pcA + progBytesLen (compileExp L env a) + 28) (compileOpRest L env bop as) := by
                              have hr : PcExecRange (pcA + progBytesLen (compileExp L env a) + 28)
                                  (progBytesLen (compileOpRest L env bop as)) := pcExecRange_sub hrangeA
                                (by omega : pcA ≤ pcA + progBytesLen (compileExp L env a) + 28)
                                (by
                                  have h1 : progBytesLen (emitPop R_T1 ++ (emitPop R_T0 ++
                                      ([.inst (.arith (.binop bop R_T0 R_T0 (.reg R_T1)))] ++ (emitPush R_T0 ++ compileOpRest L env bop as)))) =
                                      28 + progBytesLen (compileOpRest L env bop as) := by
                                    have h2 : emitPop R_T1 ++ (emitPop R_T0 ++ ([.inst (.arith (.binop bop R_T0 R_T0 (.reg R_T1)))] ++ (emitPush R_T0 ++ compileOpRest L env bop as))) =
                                        (emitPop R_T1 ++ emitPop R_T0 ++ [.inst (.arith (.binop bop R_T0 R_T0 (.reg R_T1)))] ++ emitPush R_T0) ++ compileOpRest L env bop as := by
                                      simp [List.append_assoc]
                                    rw [h2, progBytesLen_append, hpopBytes]
                                  rw [h1]; omega)
                              have hlo_c : initialPc ≤ pcA + progBytesLen (compileExp L env a) + 28 := by
                                rcases hr with ⟨x, _⟩ | ⟨x, _⟩
                                · exact x
                                · simp only [bootstrapAnchorPc, initialPc] at x ⊢; omega
                              have hhi_c : pcA + progBytesLen (compileExp L env a) + 28 + progBytesLen (compileOpRest L env bop as) ≤
                                  initialPc + codeSizeLimit := by
                                rcases hr with ⟨_, b⟩ | ⟨_, b⟩
                                · simp only [bootstrapAnchorPc, initialPc, codeSizeLimit, ffiOffset] at b ⊢; omega
                                · exact b
                              rw [hokA2.memDomain_eq, ← hokA1.memDomain_eq]
                              apply codeAt_preserved_by_ram_write hlo_c hhi_c
                              · simpa only [hpopBytes] using hcTail
                              · intro x hx
                                have hd := regions_disjoint
                                apply hpresA2; left
                                have := hokEa.2.1; rw [hspA] at this
                                have hsp8 : 8 ≤ (st.regs R_SP).toNat := by
                                  have := hspOk.2.1; simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at this; omega
                                have : (st.regs R_SP - 8).toNat = (st.regs R_SP).toNat - 8 := by
                                  rw [BitVec.toNat_sub_of_le (by simp [BitVec.le_def]; omega)]; simp
                                simp only [heapStart] at hd; omega
                            have hacc2 : wordStoredAt stA2.mem (st.regs R_SP - 8) (evalBinopWord bop acc wa) := by
                              have haddr : stA1.regs R_SP + 8 = st.regs R_SP - 8 := by
                                rw [hspA1, hspA]; simp only [flattenWords, List.length_singleton, Nat.mul_one]; bv_omega
                              rwa [haddr] at hwsA2
                            have hfpA2 : stA2.regs R_FP = stA.regs R_FP :=
                              (expRegsPreserved_trans hregsA1 hregsA2) R_FP (by decide) (by decide) (by decide) (by decide)
                            have h1_bytes : progBytesLen (emitPop R_T1 ++ (emitPop R_T0 ++
                                ([.inst (.arith (.binop bop R_T0 R_T0 (.reg R_T1)))] ++ (emitPush R_T0 ++ compileOpRest L env bop as)))) =
                                28 + progBytesLen (compileOpRest L env bop as) := by
                              have h2 : emitPop R_T1 ++ (emitPop R_T0 ++ ([.inst (.arith (.binop bop R_T0 R_T0 (.reg R_T1)))] ++ (emitPush R_T0 ++ compileOpRest L env bop as))) =
                                  (emitPop R_T1 ++ emitPop R_T0 ++ [.inst (.arith (.binop bop R_T0 R_T0 (.reg R_T1)))] ++ emitPush R_T0) ++ compileOpRest L env bop as := by
                                simp [List.append_assoc]
                              rw [h2, progBytesLen_append, hpopBytes]
                            have h1_steps : progStepsLen (emitPop R_T1 ++ (emitPop R_T0 ++
                                ([.inst (.arith (.binop bop R_T0 R_T0 (.reg R_T1)))] ++ (emitPush R_T0 ++ compileOpRest L env bop as)))) =
                                7 + progStepsLen (compileOpRest L env bop as) := by
                              have h2 : emitPop R_T1 ++ (emitPop R_T0 ++ ([.inst (.arith (.binop bop R_T0 R_T0 (.reg R_T1)))] ++ (emitPush R_T0 ++ compileOpRest L env bop as))) =
                                  (emitPop R_T1 ++ emitPop R_T0 ++ [.inst (.arith (.binop bop R_T0 R_T0 (.reg R_T1)))] ++ emitPush R_T0) ++ compileOpRest L env bop as := by
                                simp [List.append_assoc]
                              rw [h2, progStepsLen_append, hpopSteps]
                            obtain ⟨stB, hrunB, hokB, hpcB, hspB, hregsB, hwsB, hframeB⟩ :=
                              iha restUs (evalBinopWord bop acc wa)
                                (pcA + progBytesLen (compileExp L env a) + 28) stA2
                                (fun x hx => hih x (by simp [hx])) hregsStA2 hframeStA2 hrelA2
                                (by rwa [hpopBytes] at hpcA2) hspA2_eq hacc2 hcTail2
                                (by rw [h1_bytes] at hrangeA; exact pcExecRange_sub hrangeA (by omega) (by omega))
                                hwfA.2 (by simp only [expOpRestStackNeed] at hleRest; omega)
                                (by rw [hfpA2]; omega) has1 hallA.2
                            refine ⟨stB, ?_, hokB, ?_, hspB,
                              expRegsPreserved_trans (expRegsPreserved_trans hregsA1 hregsA2) hregsB,
                              by simpa [List.map_cons, valueWord, List.foldl_cons] using hwsB, ?_⟩
                            · rw [h1_steps]
                              have hcomb := AsmRun.trans (AsmRun.trans hrunA1 (by rwa [hpopSteps] at hrunA2)) hrunB
                              simpa only [Nat.add_assoc] using hcomb
                            · rw [h1_bytes]
                              simpa only [Nat.add_assoc] using hpcB
                            · intro x hx
                              rw [hframeB x (by omega), hframeA12 x (by omega)]
                have hfp1 : st1.regs R_FP = st.regs R_FP :=
                  hregs1 R_FP (by decide) (by decide) (by decide) (by decide)
                have hsp1_eq : st1.regs R_SP = st.regs R_SP - 8 := by
                  simpa [flattenWords] using hsp1
                have hw0_st1 : wordStoredAt st1.mem (st.regs R_SP - 8) w0 := by
                  have := hws1 0 (by simp [flattenWords]); simpa [flattenWords] using this
                obtain ⟨stB, hrunB, hokB, hpcB, hspB, hregsB, hwsB, hframeB⟩ :=
                  hfold rest vsRest w0 (pc + progBytesLen (compileExp L env e0)) st1
                    (fun x hx ed' pc' st' u' hr hp hc hrg hwx hrm hev =>
                      compileExp_correct L decls K hadm env fw aw ed' panSt st' pc' x u' hr hp hc hrg hwx hrm hev)
                    hregs1 (stackMemFrame_weaken hframe1 (by omega)) hrel1 hpc1 hsp1_eq hw0_st1 hcRest1
                    (pcExecRange_sub hrange (by omega) (by omega)) hwf.1.2 (Nat.le_refl _)
                    (by rw [hfp1]; omega) hrest hall.2
                refine ⟨stB, AsmRun.trans hrun1 hrunB, hokB,
                  by simpa only [Nat.add_assoc] using hpcB,
                  by simpa [flattenWords] using hspB,
                  expRegsPreserved_trans hregs1 hregsB, ?_, ?_⟩
                · intro i hi
                  have : i = 0 := by simp [flattenWords] at hi; omega
                  subst this; simpa [flattenWords] using hwsB
                · intro x hx
                  rw [hframeB x (by omega), hframe1 x (by omega)]
  | .nstruct _ _ | .nfield _ _ | .load32 _ => intro _; simp [expWf] at hwf
termination_by sizeOf e
decreasing_by
  all_goals
    (try subst hEq)
    simp_wf
    try (have := List.sizeOf_lt_of_mem hx; omega)
    try omega

end InitECandidate.Solver.PanDirect
