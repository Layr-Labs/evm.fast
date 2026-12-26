import InitECandidate.Solver.PanDirect.ExpCorrectMain

/-!
# Bootstrap Correctness (`PanDirect/Bootstrap.lean`)

Proves that starting from `Submission.initialState input` at `initialPc = 0x80000000`:
1. `ProgramCodeLoaded` holds in `Submission.initialMemory`.
2. Executing `bootstrapPrefix` initializes `R_BASE`, `R_GP`, `R_SP`, `R_EXN`, writes the
   5 `Guest.startupHeaders` words into `[sourceBase, sourceBase + 40)`, and leaves
   `OrdinaryMemRel sourceMemory` and all-zero globals intact.
3. After `main` returns cleanly, `const R_A0 0` + `jump haltPc` halts with `.success`.
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.Basis.Pure.MlString
open Flapjack.Pancake.PanLang
open Flapjack.Compiler.Encoders.Asm
open Flapjack.Compiler.Encoders.AsmSem
open Flapjack.Compiler.Encoders.RiscV.Target
open Flapjack.Compiler.Backend.LabToTarget

set_option autoImplicit false

/-- Helper: any slice of `sub.code` at offset `off` (lying inside `sub.programDomain`)
satisfies `bytesInMemoryHOL` in `sub.initialMemory input`. -/
theorem initialMemory_bytesInMemory (sub : Submission) (hadm : sub.Admitted)
    (input : Guest.InputBlob) (off : Nat) (bs : List (BitVec 8))
    (hslice : ∀ j : Nat, j < bs.length → sub.code[off + j]? = bs[j]?)
    (hlen : off + bs.length ≤ sub.code.length)
    (hdom : ∀ j : Nat, j < bs.length → sub.programDomain (BitVec.ofNat 64 (initialPc + off + j))) :
    bytesInMemoryHOL (BitVec.ofNat 64 (initialPc + off)) bs
      (sub.initialMemory input) sub.programDomain := by
  have hlim := hadm.code_limit
  induction bs generalizing off with
  | nil => trivial
  | cons b rest ih =>
    simp only [List.length_cons] at hslice hlen hdom
    have hlt64 : initialPc + off < 2 ^ 64 := by
      simp only [initialPc, codeSizeLimit] at hlim hlen ⊢; omega
    have hnotShared : ¬ submissionSharedDomain (BitVec.ofNat 64 (initialPc + off)) := by
      unfold submissionSharedDomain
      rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt hlt64]
      have hd := regions_disjoint
      simp only [inputStart, inputEnd, inputSize, initialPc, codeSizeLimit,
        outputStart, outputEnd, outputSize] at hlim hlen ⊢
      omega
    have hinCode : initialPc ≤ (BitVec.ofNat 64 (initialPc + off)).toNat ∧
        (BitVec.ofNat 64 (initialPc + off)).toNat < initialPc + sub.code.length := by
      rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt hlt64]; omega
    have hb0 : sub.initialMemory input (BitVec.ofNat 64 (initialPc + off)) = b := by
      unfold Submission.initialMemory
      rw [if_neg hnotShared, if_pos hinCode]
      rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt hlt64]
      have hsub : initialPc + off - initialPc = off := by omega
      rw [hsub]
      have hs0 := hslice 0 (by omega)
      simp only [Nat.add_zero, List.getElem?_cons_zero] at hs0
      rw [hs0]; rfl
    refine ⟨hb0, by simpa using hdom 0 (by omega), ?_⟩
    have hadv : BitVec.ofNat 64 (initialPc + off) + 1 = BitVec.ofNat 64 (initialPc + (off + 1)) := by
      rw [show (1 : BitVec 64) = BitVec.ofNat 64 1 from rfl, ← BitVec.ofNat_add, Nat.add_assoc]
    rw [hadv]
    apply ih (off + 1)
    · intro j hj
      have hs := hslice (j + 1) (by omega)
      simp only [List.getElem?_cons_succ] at hs
      simpa only [show off + (j + 1) = off + 1 + j by omega] using hs
    · omega
    · intro j hj
      simpa only [show initialPc + off + (j + 1) = initialPc + (off + 1) + j by omega] using
        hdom (j + 1) (by omega)

/-- Every byte in `[initialPc, bootstrapAnchorPc - 4 * ffiOffset)` or
`[bootstrapAnchorPc, initialPc + codeSizeLimit)` is in `(mkSubmission decls K).programDomain`. -/
theorem codeByte_in_programDomain (decls : List (DeclHOL 64)) (K : NatE) (a : Nat)
    (h : (initialPc ≤ a ∧ a < bootstrapAnchorPc - 4 * ffiOffset) ∨
         (bootstrapAnchorPc ≤ a ∧ a < initialPc + codeSizeLimit)) :
    (mkSubmission decls K).programDomain (BitVec.ofNat 64 a) := by
  have hlt64 : a < 2 ^ 64 := by
    rcases h with ⟨_, b⟩ | ⟨_, b⟩
    · simp only [bootstrapAnchorPc, initialPc, ffiOffset] at b; omega
    · simp only [initialPc, codeSizeLimit] at b; omega
  have htoNat : (BitVec.ofNat 64 a).toNat = a := by
    rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt hlt64]
  refine ⟨⟨Or.inl ?_, ?_⟩, ?_⟩
  · rw [htoNat]
    rcases h with ⟨h1, h2⟩ | ⟨h1, h2⟩
    · simp only [bootstrapAnchorPc, initialPc, codeSizeLimit, ffiOffset] at h1 h2 ⊢; omega
    · simp only [bootstrapAnchorPc, initialPc, codeSizeLimit] at h1 h2 ⊢; omega
  · unfold submissionSharedDomain
    rw [htoNat]
    rcases h with ⟨h1, h2⟩ | ⟨h1, h2⟩
    · simp only [inputStart, inputEnd, inputSize, outputStart, outputEnd, outputSize,
        bootstrapAnchorPc, initialPc, codeSizeLimit, ffiOffset] at h1 h2 ⊢; omega
    · simp only [inputStart, inputEnd, inputSize, outputStart, outputEnd, outputSize,
        bootstrapAnchorPc, initialPc, codeSizeLimit] at h1 h2 ⊢; omega
  · intro i hi heq
    have h4 : i = 0 ∨ i = 1 ∨ i = 2 ∨ i = 3 := by change i < 2 + 2 at hi; omega
    have hnat : a = (BitVec.ofNat 64 bootstrapAnchorPc - BitVec.ofNat 64 (ffiOffset * (i + 1))).toNat := by
      rw [← htoNat]; exact congrArg BitVec.toNat heq
    have hlo : bootstrapAnchorPc - 4 * ffiOffset ≤
        (BitVec.ofNat 64 bootstrapAnchorPc - BitVec.ofNat 64 (ffiOffset * (i + 1))).toNat := by
      rcases h4 with rfl | rfl | rfl | rfl <;> decide
    have hhi : (BitVec.ofNat 64 bootstrapAnchorPc - BitVec.ofNat 64 (ffiOffset * (i + 1))).toNat <
        bootstrapAnchorPc := by
      rcases h4 with rfl | rfl | rfl | rfl <;> decide
    omega

/-- `ProgramCodeLoaded` holds in `Submission.initialMemory input` for any admitted `mkSubmission`. -/
theorem initialMemory_programCodeLoaded (decls : List (DeclHOL 64)) (K : NatE)
    (hadm : (mkSubmission decls K).Admitted) (input : Guest.InputBlob) :
    ProgramCodeLoaded decls ((mkSubmission decls K).initialMemory input)
      (mkSubmission decls K).programDomain := by
  let sub := mkSubmission decls K
  let L := buildLayout decls
  let mainPc := (L.lookupFn (ofString "main")).map FnMeta.entryPc |>.getD L.codeStartPc
  have hcode_eq : sub.code =
      (bootstrapCore mainPc).flatMap riscvEnc ++
      (List.replicate ((bootstrapAnchorPc - initialPc - progBytesLen (bootstrapCore mainPc)) / 4) nopInst).flatMap riscvEnc ++
      mmioStubs.flatMap riscvEnc ++
      constChainsBytes L.constChains ++
      (compileAllFunctions L decls).flatMap riscvEnc := by
    simp only [sub, mkSubmission, compileProgramBytes, compileBootstrap,
      List.flatMap_append, List.append_assoc, L, mainPc]
  have hbootLen := compileBootstrap_bytes mainPc
  have hcoreLt := bootstrapCore_bytes_lt mainPc
  have hlim : sub.code.length ≤ codeSizeLimit := hadm.code_limit
  have hbootByteLen : ((bootstrapCore mainPc).flatMap riscvEnc ++
      (List.replicate ((bootstrapAnchorPc - initialPc - progBytesLen (bootstrapCore mainPc)) / 4)
        nopInst).flatMap riscvEnc).length = bootstrapAnchorPc - initialPc := by
    simpa only [compileBootstrap, progBytesLen, List.flatMap_append] using hbootLen
  have hmmioLen : (mmioStubs.flatMap riscvEnc).length = 24 := mmioStubs_bytes
  have hpoolLen : (constChainsBytes L.constChains).length = L.constPoolLen :=
    constChainsBytes_length L.constChains
  refine ⟨?_, ?_, ?_, ?_⟩
  · -- 1. `bootstrapCore mainPc` at `initialPc + 0`
    refine ⟨?_⟩
    simpa only [Nat.add_zero] using
      initialMemory_bytesInMemory sub hadm input 0 ((bootstrapCore mainPc).flatMap riscvEnc)
        (fun j hj => by
          rw [hcode_eq, Nat.zero_add, List.append_assoc, List.append_assoc, List.append_assoc,
            List.getElem?_append_left hj])
        (by rw [hcode_eq]; simp)
        (fun j hj => by
          apply codeByte_in_programDomain decls K (initialPc + 0 + j)
          left; change j < progBytesLen (bootstrapCore mainPc) at hj; omega)
  · -- 2. `mmioStubs` at `bootstrapAnchorPc = initialPc + (bootstrapAnchorPc - initialPc)`
    refine ⟨?_⟩
    have hpc : initialPc + (bootstrapAnchorPc - initialPc) = bootstrapAnchorPc := by decide
    rw [← hpc]
    apply initialMemory_bytesInMemory sub hadm input (bootstrapAnchorPc - initialPc)
      (mmioStubs.flatMap riscvEnc)
    · intro j hj
      rw [hcode_eq, List.append_assoc, List.append_assoc, List.getElem?_append_right (by omega)]
      rw [show bootstrapAnchorPc - initialPc + j - _ = j by omega]
      rw [List.getElem?_append_left hj]
    · rw [hcode_eq]
      simp only [List.length_append] at hbootByteLen ⊢
      omega
    · intro j hj
      apply codeByte_in_programDomain decls K
      right
      simp only [bootstrapAnchorPc, initialPc, codeSizeLimit] at hj hmmioLen ⊢
      omega
  · -- 3. `constChainsBytes L.constChains` at `constPoolPc = initialPc + (bootstrapAnchorPc - initialPc + 24)`
    have hpc : initialPc + (bootstrapAnchorPc - initialPc + 24) = constPoolPc := by decide
    have hpre2Len : (((bootstrapCore mainPc).flatMap riscvEnc ++
        (List.replicate ((bootstrapAnchorPc - initialPc - progBytesLen (bootstrapCore mainPc)) / 4)
          nopInst).flatMap riscvEnc) ++ mmioStubs.flatMap riscvEnc).length =
        bootstrapAnchorPc - initialPc + 24 := by
      rw [List.length_append, hbootByteLen, hmmioLen]
    unfold ConstPoolLoaded
    rw [← hpc]
    apply initialMemory_bytesInMemory sub hadm input (bootstrapAnchorPc - initialPc + 24)
      (constChainsBytes L.constChains)
    · intro j hj
      rw [hcode_eq, List.append_assoc, List.getElem?_append_right (by omega)]
      rw [show bootstrapAnchorPc - initialPc + 24 + j - _ = j by omega]
      rw [List.getElem?_append_left hj]
    · rw [hcode_eq]
      simp only [List.length_append] at hpre2Len ⊢
      omega
    · intro j hj
      apply codeByte_in_programDomain decls K
      right
      have hlen_pool : bootstrapAnchorPc - initialPc + 24 + (constChainsBytes L.constChains).length ≤
          codeSizeLimit := by
        rw [hcode_eq, List.length_append, List.length_append, hpre2Len] at hlim; omega
      simp only [bootstrapAnchorPc, initialPc, codeSizeLimit] at hlen_pool hj ⊢
      omega
  · -- 4. `compileAllFunctions L decls` at `L.codeStartPc = initialPc + (bootstrapAnchorPc - initialPc + 24 + L.constPoolLen)`
    refine ⟨?_⟩
    have hpc : initialPc + (bootstrapAnchorPc - initialPc + 24 + L.constPoolLen) = L.codeStartPc := by
      change initialPc + (bootstrapAnchorPc - initialPc + 24 + L.constPoolLen) =
        bootstrapAnchorPc + 24 + L.constPoolLen
      have h1 : initialPc ≤ bootstrapAnchorPc := by decide
      omega
    have hpre3Len : ((((bootstrapCore mainPc).flatMap riscvEnc ++
        (List.replicate ((bootstrapAnchorPc - initialPc - progBytesLen (bootstrapCore mainPc)) / 4)
          nopInst).flatMap riscvEnc) ++ mmioStubs.flatMap riscvEnc) ++ constChainsBytes L.constChains).length =
        bootstrapAnchorPc - initialPc + 24 + L.constPoolLen := by
      rw [List.length_append, List.length_append, hbootByteLen, hmmioLen, hpoolLen]
    rw [← hpc]
    apply initialMemory_bytesInMemory sub hadm input (bootstrapAnchorPc - initialPc + 24 + L.constPoolLen)
      ((compileAllFunctions L decls).flatMap riscvEnc)
    · intro j hj
      rw [hcode_eq, List.getElem?_append_right (by omega)]
      rw [show bootstrapAnchorPc - initialPc + 24 + L.constPoolLen + j - _ = j by omega]
    · rw [hcode_eq, List.length_append, hpre3Len]
    · intro j hj
      apply codeByte_in_programDomain decls K
      right
      have hlen_all : bootstrapAnchorPc - initialPc + 24 + L.constPoolLen +
          ((compileAllFunctions L decls).flatMap riscvEnc).length ≤ codeSizeLimit := by
        rw [hcode_eq, List.length_append, hpre3Len] at hlim; exact hlim
      simp only [bootstrapAnchorPc, initialPc, codeSizeLimit] at hlen_all hj ⊢
      omega

/-- Execute `emitStartupHeader idx w` (sets `R_T0 := w` and stores to `[R_BASE + 8 * idx]`). -/
theorem exec_startupHeader {σ : Type} (decls : List (DeclHOL 64)) (K : NatE)
    (hadm : (mkSubmission decls K).Admitted)
    (st : AsmState 64) (io : HolFfiState σ) (pc : Nat) (idx : Nat) (w : BitVec 64)
    (hok : AsmOkBase (mkSubmission decls K) st)
    (hpc : st.pc = BitVec.ofNat 64 pc)
    (hbase : st.regs R_BASE = BitVec.ofNat 64 sourceBase)
    (hidx : idx < 5)
    (hcode : CodeAt st.mem st.memDomain pc (emitStartupHeader idx w))
    (hrange : PcExecRange pc (progBytesLen (emitStartupHeader idx w))) :
    let addr := BitVec.ofNat 64 (sourceBase + 8 * idx)
    AsmRun (mkSubmission decls K) st io (progStepsLen (emitStartupHeader idx w))
      (updPc (BitVec.ofNat 64 (pc + progBytesLen (emitStartupHeader idx w)))
        { updReg R_T0 w st with mem := memWriteWord64 st.mem addr w }) io := by
  intro addr
  unfold emitStartupHeader at hcode hrange ⊢
  obtain ⟨hc1, hc2⟩ := codeAt_cons.mp hcode
  have hc1' : CodeAt st.mem st.memDomain pc [.inst (.const R_T0 w)] := codeAt_cons.mpr ⟨hc1, codeAt_nil _ _ _⟩
  have hbytes_eq : progBytesLen [.inst (.const R_T0 w),
      .inst (.mem .store R_T0 (.addr R_BASE (BitVec.ofNat 64 (8 * idx))))] =
      instBytes (.inst (.const R_T0 w)) + 4 := by
    rw [progBytesLen_cons, progBytesLen_cons, progBytesLen_nil, Nat.add_zero]
    have h4 : instBytes (.inst (.mem .store R_T0 (.addr R_BASE (BitVec.ofNat 64 (8 * idx))))) = 4 := by
      simp [instBytes, riscvEnc, riscvAst, riscvMemop, riscvEncode]
    omega
  have hsteps_eq : progStepsLen [.inst (.const R_T0 w),
      .inst (.mem .store R_T0 (.addr R_BASE (BitVec.ofNat 64 (8 * idx))))] =
      instSteps (.inst (.const R_T0 w)) + 1 := by
    rw [progStepsLen_cons, progStepsLen_cons, progStepsLen_nil, Nat.add_zero]
    rfl
  rw [hbytes_eq] at hrange ⊢
  rw [hsteps_eq]
  have hrun1 := exec_const decls K st io pc R_T0 w hok hpc hc1'
    (pcExecRange_sub hrange (Nat.le_refl _) (by omega)) (by decide)
  let st1 := updPc (BitVec.ofNat 64 (pc + instBytes (.inst (.const R_T0 w)))) (updReg R_T0 w st)
  have hok1 : AsmOkBase (mkSubmission decls K) st1 :=
    ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩
  have hbase1 : st1.regs R_BASE = BitVec.ofNat 64 sourceBase := by
    simpa [st1, updPc, updReg, R_BASE, R_T0] using hbase
  have haddr1 : st1.regs R_BASE + BitVec.ofNat 64 (8 * idx) = addr := by
    rw [hbase1, ← BitVec.ofNat_add]
  have hoffOk : asmAddrOffsetOkExact riscvConfig (BitVec.ofNat 64 (8 * idx)) = true := by
    have h5 : idx = 0 ∨ idx = 1 ∨ idx = 2 ∨ idx = 3 ∨ idx = 4 := by omega
    rcases h5 with rfl | rfl | rfl | rfl | rfl <;> decide
  have halign : addr.toNat % 8 = 0 := by
    have h5 : idx = 0 ∨ idx = 1 ∨ idx = 2 ∨ idx = 3 ∨ idx = 4 := by omega
    rcases h5 with rfl | rfl | rfl | rfl | rfl <;> decide
  have hdom1 : ∀ b : Nat, b < 8 → st1.memDomain (addr + BitVec.ofNat 64 b) := by
    intro b hb
    rw [hok1.memDomain_eq]
    apply ordinaryByte_in_programDomain _ hadm
    unfold inOrdinaryBytes
    rw [← BitVec.ofNat_add, BitVec.toNat_ofNat]
    simp only [sourceBase, heapEnd, stackStart, ramEnd, ramStart, ramSize, stackSize, globalsWords]
    rw [Nat.mod_eq_of_lt (by omega)]
    omega
  have hrun2 := exec_store64 decls K st1 io (pc + instBytes (.inst (.const R_T0 w))) R_T0 R_BASE
    (BitVec.ofNat 64 (8 * idx))
    hok1 rfl hc2 (pcExecRange_sub hrange (by omega) (by omega))
    (by decide) (by decide) hoffOk (by rwa [haddr1]) (by rwa [haddr1])
  have ht0 : st1.regs R_T0 = w := by simp [st1, updPc, updReg]
  have heq : updPc (BitVec.ofNat 64 (pc + instBytes (.inst (.const R_T0 w)) + 4))
      { st1 with mem := memWriteWord64 st1.mem (st1.regs R_BASE + BitVec.ofNat 64 (8 * idx)) (st1.regs R_T0) } =
      updPc (BitVec.ofNat 64 (pc + (instBytes (.inst (.const R_T0 w)) + 4)))
        { updReg R_T0 w st with mem := memWriteWord64 st.mem addr w } := by
    rw [haddr1, ht0]; simp [st1, updPc, updReg, Nat.add_assoc]
  rw [heq] at hrun2
  exact AsmRun.trans hrun1 hrun2

/-- After `main` returns to `pcAfterCall`, `[.inst (.const R_A0 0)] ++ emitJump ... haltPc`
halts `evaluateTargetHOL` with `.success` in ≤ 3 steps. -/
theorem exec_bootstrap_halt {σ : Type} (decls : List (DeclHOL 64)) (K : NatE)
    (st : AsmState 64) (io : HolFfiState σ) (pcAfterCall : Nat)
    (hok : AsmOkBase (mkSubmission decls K) st)
    (hpc : st.pc = BitVec.ofNat 64 pcAfterCall)
    (hcode : CodeAt st.mem st.memDomain pcAfterCall
      ([.inst (.const R_A0 0)] ++ emitJump (pcAfterCall + 4) (bootstrapAnchorPc - ffiOffset)))
    (hrange : PcExecRange pcAfterCall 8)
    (hlo : initialPc ≤ pcAfterCall)
    (hhi : pcAfterCall + 8 ≤ bootstrapAnchorPc - 4 * ffiOffset)
    (hpc4 : pcAfterCall % 4 = 0) :
    AsmHalt (mkSubmission decls K) st io 3 .success io := by
  rw [codeAt_append] at hcode
  obtain ⟨hcZero, hcJmp⟩ := hcode
  have hzeroBytes : progBytesLen [.inst (.const R_A0 0)] = 4 := by decide
  have hzeroInstBytes : instBytes (.inst (.const R_A0 0)) = 4 := by decide
  have hzeroSteps : instSteps (.inst (.const R_A0 0)) = 1 := by decide
  rw [hzeroBytes] at hcJmp
  have hrun1 := exec_const decls K st io pcAfterCall R_A0 0 hok hpc hcZero
    (pcExecRange_sub hrange (Nat.le_refl _) (by omega)) (by decide)
  rw [hzeroSteps, hzeroInstBytes] at hrun1
  let st1 := updPc (BitVec.ofNat 64 (pcAfterCall + 4)) (updReg R_A0 0 st)
  have hok1 : AsmOkBase (mkSubmission decls K) st1 :=
    ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩
  have hdiff_lt : (bootstrapAnchorPc - ffiOffset) - (pcAfterCall + 4) ≤ 512 := by
    simp only [bootstrapAnchorPc, initialPc, ffiOffset] at hlo hhi ⊢; omega
  have hoff_eq : BitVec.ofNat 64 (bootstrapAnchorPc - ffiOffset) - BitVec.ofNat 64 (pcAfterCall + 4) =
      BitVec.ofNat 64 ((bootstrapAnchorPc - ffiOffset) - (pcAfterCall + 4)) := by
    apply BitVec.eq_of_toNat_eq
    have hlt1 : bootstrapAnchorPc - ffiOffset < 2 ^ 64 := by decide
    have hlt2 : pcAfterCall + 4 < 2 ^ 64 := by
      simp only [bootstrapAnchorPc, initialPc, ffiOffset] at hhi; omega
    have hle : pcAfterCall + 4 ≤ bootstrapAnchorPc - ffiOffset := by
      simp only [bootstrapAnchorPc, initialPc, ffiOffset] at hhi ⊢; omega
    rw [BitVec.toNat_sub_of_le (by simp only [BitVec.le_def, BitVec.toNat_ofNat]; rw [Nat.mod_eq_of_lt hlt1, Nat.mod_eq_of_lt hlt2]; omega)]
    simp only [BitVec.toNat_ofNat]
    rw [Nat.mod_eq_of_lt hlt1, Nat.mod_eq_of_lt hlt2, Nat.mod_eq_of_lt (by omega : _ < 2 ^ 64)]
  have hnear : inSignedRange 18446744073708503040#64 1048575#64
      (BitVec.ofNat 64 (bootstrapAnchorPc - ffiOffset) - BitVec.ofNat 64 (pcAfterCall + 4)) = true := by
    rw [hoff_eq]
    unfold inSignedRange
    simp only [Bool.and_eq_true, BitVec.sle_eq_decide, decide_eq_true_eq]
    have hto := bv64_toInt_ofNat_of_lt (n := bootstrapAnchorPc - ffiOffset - (pcAfterCall + 4)) (by omega)
    have h1 : (18446744073708503040#64 : BitVec 64).toInt = -1048576 := by decide
    have h2 : (1048575#64 : BitVec 64).toInt = 1048575 := by decide
    omega
  have hjmpBytes : instBytes (.jump (BitVec.ofNat 64 (bootstrapAnchorPc - ffiOffset) -
      BitVec.ofNat 64 (pcAfterCall + 4))) = 4 := by
    simp [instBytes, riscvEnc, riscvAst, hnear, riscvEncode]
  have hjmpSteps : instSteps (.jump (BitVec.ofNat 64 (bootstrapAnchorPc - ffiOffset) -
      BitVec.ofNat 64 (pcAfterCall + 4))) = 1 := by
    have := instBytes_eq_four_mul (.jump (BitVec.ofNat 64 (bootstrapAnchorPc - ffiOffset) -
      BitVec.ofNat 64 (pcAfterCall + 4))); omega
  have hoffOk : asmJumpOffsetOkExact riscvConfig
      (BitVec.ofNat 64 (bootstrapAnchorPc - ffiOffset) - BitVec.ofNat 64 (pcAfterCall + 4)) = true := by
    rw [hoff_eq]
    simp only [asmJumpOffsetOkExact, asmOffsetOkExact, asmAligned,
      Bool.and_eq_true, decide_eq_true_eq]
    have hto := bv64_toInt_ofNat_of_lt (n := bootstrapAnchorPc - ffiOffset - (pcAfterCall + 4)) (by omega)
    have h1 : (riscvConfig.jumpOffset.1).toInt = -2147483648 := by decide
    have h2 : (riscvConfig.jumpOffset.2).toInt = 2147481599 := by decide
    have hca : riscvConfig.codeAlignment = 2 := rfl
    have h4 : (bootstrapAnchorPc - ffiOffset) % 4 = 0 := by decide
    refine ⟨⟨by omega, by omega⟩, ?_⟩
    rw [hca, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : _ < 2 ^ 64)]
    omega
  have hrun2 := exec_jump decls K st1 io (pcAfterCall + 4) (bootstrapAnchorPc - ffiOffset)
    hok1 rfl hcJmp (by rw [hjmpBytes]; exact pcExecRange_sub hrange (by omega) (by omega)) hoffOk
  rw [hjmpSteps] at hrun2
  let st2 := updPc (BitVec.ofNat 64 (bootstrapAnchorPc - ffiOffset)) st1
  have hhalt : AsmHalt (mkSubmission decls K) st2 io 1 .success io := by
    apply AsmHalt.halt_success (mkSubmission decls K) st2 io
    · rw [mkSubmission_haltPc]
      change BitVec.ofNat 64 (bootstrapAnchorPc - ffiOffset) = BitVec.ofNat 64 bootstrapAnchorPc - BitVec.ofNat 64 ffiOffset
      decide
    · intro hprog
      have h0 := hprog.2 0 (by simp [mkSubmission])
      apply h0
      change BitVec.ofNat 64 (bootstrapAnchorPc - ffiOffset) =
        BitVec.ofNat 64 bootstrapAnchorPc - BitVec.ofNat 64 (ffiOffset * (0 + 1))
      decide
    · simp [st2, st1, updPc, updReg, R_A0]
  have h12 := AsmRun.trans (by simpa [st1] using hrun1) hrun2
  exact AsmRun.transHalt h12 hhalt

/-! ## Initial ASM state and full `bootstrapPrefix` execution -/

/-- The `AsmState 64` corresponding to `(mkSubmission decls K).initialState input`. -/
noncomputable def initialAsmState (decls : List (DeclHOL 64)) (K : NatE)
    (input : Guest.InputBlob) : AsmState 64 where
  regs := fun _ => 0
  fpRegs := fun _ => 0
  mem := (mkSubmission decls K).initialMemory input
  memDomain := (mkSubmission decls K).programDomain
  pc := BitVec.ofNat 64 initialPc
  lr := 1
  align := riscvConfig.codeAlignment
  be := riscvConfig.bigEndian
  failed := false

theorem initialAsmState_okBase (decls : List (DeclHOL 64)) (K : NatE)
    (input : Guest.InputBlob) :
    AsmOkBase (mkSubmission decls K) (initialAsmState decls K input) :=
  ⟨rfl, rfl, rfl, rfl, rfl⟩

/-- `initialAsmState` is related to `Submission.initialState` by `targetStateRel riscvTarget`. -/
theorem initialState_related (decls : List (DeclHOL 64)) (K : NatE)
    (input : Guest.InputBlob) :
    targetStateRel riscvTarget (initialAsmState decls K input)
      ((mkSubmission decls K).initialState input) := by
  refine ⟨Submission.initialState_ok (mkSubmission decls K) input, rfl, fun a _ => rfl, ?_, ?_⟩
  · intro n _
    exact Submission.initialState_registers (mkSubmission decls K) input (BitVec.ofNat 5 n)
  · intro i hi
    have : i < 0 := hi
    omega

/-- Helper: `sourceBase + 8 * idx` bytes do not overlap code, globals, or other startup words. -/
private theorem startupHeader_disjoint_code (m : BitVec 64 → BitVec 8) (idx : Nat) (hidx : idx < 5)
    (w : BitVec 64) (a : BitVec 64)
    (ha : initialPc ≤ a.toNat ∧ a.toNat < initialPc + codeSizeLimit) :
    memWriteWord64 m (BitVec.ofNat 64 (sourceBase + 8 * idx)) w a = m a := by
  apply memWriteWord64_preserves_lt (lo := sourceBase + 8 * idx)
  · rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by simp only [sourceBase]; omega)]
  · rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by simp only [sourceBase]; omega)]
    simp only [sourceBase]; omega
  · simp only [initialPc, codeSizeLimit, sourceBase] at ha ⊢; omega

/-- Helper: writing a startup header word at `sourceBase + 8 * idx` preserves all bytes
outside `[sourceBase + 8 * idx, sourceBase + 8 * idx + 8)`. -/
private theorem startupHeader_preserves_other (m : BitVec 64 → BitVec 8) (idx : Nat) (hidx : idx < 5)
    (w : BitVec 64) (a : BitVec 64)
    (hdisj : a.toNat < sourceBase + 8 * idx ∨ sourceBase + 8 * idx + 8 ≤ a.toNat) :
    memWriteWord64 m (BitVec.ofNat 64 (sourceBase + 8 * idx)) w a = m a := by
  have hto : (BitVec.ofNat 64 (sourceBase + 8 * idx)).toNat = sourceBase + 8 * idx := by
    rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by simp only [sourceBase]; omega)]
  rcases hdisj with hlt | hge
  · exact memWriteWord64_preserves_lt (lo := sourceBase + 8 * idx) (by omega)
      (by rw [hto]; simp only [sourceBase]; omega) hlt
  · exact memWriteWord64_preserves_ge (hi := sourceBase + 8 * idx + 8) (by omega) hge

private theorem startupHeaders_length : Guest.startupHeaders.length = 5 := by decide

private theorem emitStartupHeaders_unfold :
    emitStartupHeaders =
      emitStartupHeader 0 (Guest.startupHeaders[0]?.getD 0) ++
      emitStartupHeader 1 (Guest.startupHeaders[1]?.getD 0) ++
      emitStartupHeader 2 (Guest.startupHeaders[2]?.getD 0) ++
      emitStartupHeader 3 (Guest.startupHeaders[3]?.getD 0) ++
      emitStartupHeader 4 (Guest.startupHeaders[4]?.getD 0) := by
  simp only [emitStartupHeaders, startupHeaders_length]
  rfl

private theorem progBytesLen_four (i0 i1 i2 i3 : HolAsm 64) :
    progBytesLen [i0, i1, i2, i3] =
      instBytes i0 + instBytes i1 + instBytes i2 + instBytes i3 := by
  simp only [progBytesLen_cons, progBytesLen_nil, Nat.add_zero]; omega

/-- Executing `bootstrapPrefix` from `initialAsmState decls K input` initializes
`R_BASE`, `R_GP`, `R_SP`, `R_EXN`, installs the 5 `Guest.startupHeaders` words so
`OrdinaryMemRel sourceMemory` holds, keeps all globals zero, and preserves `ProgramCodeLoaded`. -/
theorem exec_bootstrapPrefix {σ : Type} (decls : List (DeclHOL 64)) (K : NatE)
    (hadm : (mkSubmission decls K).Admitted)
    (input : Guest.InputBlob) (io : HolFfiState σ) :
    ∃ stB : AsmState 64,
      AsmRun (mkSubmission decls K) (initialAsmState decls K input) io
        (progStepsLen bootstrapPrefix) stB io ∧
      AsmOkBase (mkSubmission decls K) stB ∧
      stB.pc = BitVec.ofNat 64 (initialPc + progBytesLen bootstrapPrefix) ∧
      stB.regs R_BASE = BitVec.ofNat 64 sourceBase ∧
      stB.regs R_GP = BitVec.ofNat 64 heapEnd ∧
      stB.regs R_SP = BitVec.ofNat 64 ramEnd ∧
      stB.regs R_EXN = 0 ∧
      OrdinaryMemRel sourceMemory stB.mem ∧
      (∀ idx : Nat, idx < globalsWords → wordStoredAt stB.mem (BitVec.ofNat 64 (heapEnd + 8 * idx)) 0) ∧
      ProgramCodeLoaded decls stB.mem stB.memDomain := by
  let sub := mkSubmission decls K
  let st0 := initialAsmState decls K input
  have hok0 : AsmOkBase sub st0 := initialAsmState_okBase decls K input
  have hpcl0 : ProgramCodeLoaded decls st0.mem st0.memDomain :=
    initialMemory_programCodeLoaded decls K hadm input
  -- Extract `CodeAt st0.mem st0.memDomain initialPc bootstrapPrefix` from `hpcl0.1`
  have hcodeCore := hpcl0.1
  unfold bootstrapCore at hcodeCore
  rw [List.append_assoc, List.append_assoc, codeAt_append] at hcodeCore
  have hcodePref : CodeAt st0.mem st0.memDomain initialPc bootstrapPrefix := hcodeCore.1
  have hprefLt : progBytesLen bootstrapPrefix < bootstrapAnchorPc - initialPc - 4 * ffiOffset := by
    have := bootstrapPrefix_bytes_lt
    simp only [bootstrapAnchorPc, initialPc, ffiOffset] at this ⊢
    omega
  have hrangePref : PcExecRange initialPc (progBytesLen bootstrapPrefix) :=
    Or.inl ⟨Nat.le_refl _, by omega⟩
  -- Unfold `bootstrapPrefix` into the 4 consts ++ 5 startup headers
  unfold bootstrapPrefix at hcodePref hrangePref ⊢
  rw [codeAt_append] at hcodePref
  obtain ⟨hcConsts, hcHdrs⟩ := hcodePref
  rw [progBytesLen_append] at hrangePref ⊢
  -- Run the 4 constant initializations (generalize `instBytes` so `isDefEq` never unfolds `riscvEnc`)
  obtain ⟨hcC0, hcC123⟩ := codeAt_cons.mp hcConsts
  obtain ⟨hcC1, hcC23⟩ := codeAt_cons.mp hcC123
  obtain ⟨hcC2, hcC3⟩ := codeAt_cons.mp hcC23
  have hconsts_len : progBytesLen [
      .inst (.const R_BASE (BitVec.ofNat 64 sourceBase)),
      .inst (.const R_GP (BitVec.ofNat 64 heapEnd)),
      .inst (.const R_SP (BitVec.ofNat 64 ramEnd)),
      .inst (.const R_EXN 0)] =
      instBytes (.inst (.const R_BASE (BitVec.ofNat 64 sourceBase))) +
      instBytes (.inst (.const R_GP (BitVec.ofNat 64 heapEnd))) +
      instBytes (.inst (.const R_SP (BitVec.ofNat 64 ramEnd))) +
      instBytes (.inst (.const R_EXN 0)) := progBytesLen_four _ _ _ _
  conv at hcHdrs => arg 3; arg 2; rw [hconsts_len]
  conv at hrangePref => arg 2; arg 1; rw [hconsts_len]
  rw [emitStartupHeaders_unfold] at hcHdrs hrangePref
  generalize hb0 : instBytes (.inst (.const R_BASE (BitVec.ofNat 64 sourceBase))) = b0 at hcC123 hcC1 hcC23 hcC2 hcC3 hcHdrs hrangePref hconsts_len
  generalize hb1 : instBytes (.inst (.const R_GP (BitVec.ofNat 64 heapEnd))) = b1 at hcC23 hcC2 hcC3 hcHdrs hrangePref hconsts_len
  generalize hb2 : instBytes (.inst (.const R_SP (BitVec.ofNat 64 ramEnd))) = b2 at hcC3 hcHdrs hrangePref hconsts_len
  generalize hb3 : instBytes (.inst (.const R_EXN 0)) = b3 at hcHdrs hrangePref hconsts_len
  have hrunC0 := exec_const decls K st0 io initialPc R_BASE (BitVec.ofNat 64 sourceBase)
    hok0 rfl (codeAt_cons.mpr ⟨hcC0, codeAt_nil _ _ _⟩)
    (by rw [hb0]; exact pcExecRange_sub hrangePref (Nat.le_refl _) (by omega)) (by decide)
  rw [hb0] at hrunC0
  let stC1 := updPc (BitVec.ofNat 64 (initialPc + b0)) (updReg R_BASE (BitVec.ofNat 64 sourceBase) st0)
  have hokC1 : AsmOkBase sub stC1 := ⟨rfl, rfl, rfl, rfl, rfl⟩
  have hrunC1 := exec_const decls K stC1 io (initialPc + b0) R_GP (BitVec.ofNat 64 heapEnd)
    hokC1 rfl (codeAt_cons.mpr ⟨hcC1, codeAt_nil _ _ _⟩)
    (by rw [hb1]; exact pcExecRange_sub hrangePref (by omega) (by omega)) (by decide)
  rw [hb1] at hrunC1
  let stC2 := updPc (BitVec.ofNat 64 (initialPc + b0 + b1)) (updReg R_GP (BitVec.ofNat 64 heapEnd) stC1)
  have hokC2 : AsmOkBase sub stC2 := ⟨rfl, rfl, rfl, rfl, rfl⟩
  have hrunC2 := exec_const decls K stC2 io (initialPc + b0 + b1) R_SP (BitVec.ofNat 64 ramEnd)
    hokC2 rfl (codeAt_cons.mpr ⟨hcC2, codeAt_nil _ _ _⟩)
    (by rw [hb2]; exact pcExecRange_sub hrangePref (by omega) (by omega)) (by decide)
  rw [hb2] at hrunC2
  let stC3 := updPc (BitVec.ofNat 64 (initialPc + b0 + b1 + b2)) (updReg R_SP (BitVec.ofNat 64 ramEnd) stC2)
  have hokC3 : AsmOkBase sub stC3 := ⟨rfl, rfl, rfl, rfl, rfl⟩
  have hrunC3 := exec_const decls K stC3 io (initialPc + b0 + b1 + b2) R_EXN 0
    hokC3 rfl (by change CodeAt st0.mem st0.memDomain _ _; exact (show initialPc + b0 + b1 + b2 = initialPc + b0 + b1 + b2 from rfl) ▸ hcC3)
    (by rw [hb3]; exact pcExecRange_sub hrangePref (by omega) (by omega)) (by decide)
  rw [hb3] at hrunC3
  let stC4 := updPc (BitVec.ofNat 64 (initialPc + b0 + b1 + b2 + b3)) (updReg R_EXN 0 stC3)
  have hokC4 : AsmOkBase sub stC4 := ⟨rfl, rfl, rfl, rfl, rfl⟩
  have hrunConsts : AsmRun sub st0 io
      (progStepsLen [
        .inst (.const R_BASE (BitVec.ofNat 64 sourceBase)),
        .inst (.const R_GP (BitVec.ofNat 64 heapEnd)),
        .inst (.const R_SP (BitVec.ofNat 64 ramEnd)),
        .inst (.const R_EXN 0)]) stC4 io := by
    have h1 := AsmRun.trans (AsmRun.trans (AsmRun.trans hrunC0 hrunC1) hrunC2) hrunC3
    have hsteps : instSteps (.inst (.const R_BASE (BitVec.ofNat 64 sourceBase))) +
        instSteps (.inst (.const R_GP (BitVec.ofNat 64 heapEnd))) +
        instSteps (.inst (.const R_SP (BitVec.ofNat 64 ramEnd))) +
        instSteps (.inst (.const R_EXN 0)) =
        progStepsLen [
          .inst (.const R_BASE (BitVec.ofNat 64 sourceBase)),
          .inst (.const R_GP (BitVec.ofNat 64 heapEnd)),
          .inst (.const R_SP (BitVec.ofNat 64 ramEnd)),
          .inst (.const R_EXN 0)] := by
      simp only [progStepsLen_cons, progStepsLen_nil, Nat.add_zero]; omega
    exact hsteps ▸ h1
  -- Split the 5 startup headers
  let pcH0 := initialPc + b0 + b1 + b2 + b3
  have hpcC4 : stC4.pc = BitVec.ofNat 64 pcH0 := rfl
  let w0 := Guest.startupHeaders[0]?.getD 0
  let w1 := Guest.startupHeaders[1]?.getD 0
  let w2 := Guest.startupHeaders[2]?.getD 0
  let w3 := Guest.startupHeaders[3]?.getD 0
  let w4 := Guest.startupHeaders[4]?.getD 0
  let h0 := emitStartupHeader 0 w0
  let h1 := emitStartupHeader 1 w1
  let h2 := emitStartupHeader 2 w2
  let h3 := emitStartupHeader 3 w3
  let h4 := emitStartupHeader 4 w4
  have hcHdrs0 : CodeAt stC4.mem stC4.memDomain pcH0 (h0 ++ h1 ++ h2 ++ h3 ++ h4) := by
    change CodeAt st0.mem st0.memDomain (initialPc + b0 + b1 + b2 + b3) _
    rwa [show initialPc + b0 + b1 + b2 + b3 = initialPc + (b0 + b1 + b2 + b3) by omega]
  rw [codeAt_append, codeAt_append, codeAt_append, codeAt_append] at hcHdrs0
  obtain ⟨⟨⟨⟨hcH0, hcH1⟩, hcH2⟩, hcH3⟩, hcH4⟩ := hcHdrs0
  rw [progBytesLen_append, progBytesLen_append, progBytesLen_append, progBytesLen_append] at hrangePref
  change PcExecRange initialPc (b0 + b1 + b2 + b3 + (progBytesLen h0 + progBytesLen h1 + progBytesLen h2 + progBytesLen h3 + progBytesLen h4)) at hrangePref
  -- Helper to transport `CodeAt` across a single startup header store
  have hcodePres : ∀ (m : BitVec 64 → BitVec 8) (idx : Nat), idx < 5 →
      ∀ (w : BitVec 64) (p : Nat) (prog : List (HolAsm 64)),
      initialPc ≤ p → p + progBytesLen prog ≤ initialPc + codeSizeLimit →
      CodeAt m sub.programDomain p prog →
      CodeAt (memWriteWord64 m (BitVec.ofNat 64 (sourceBase + 8 * idx)) w) sub.programDomain p prog := by
    intro m idx hidx w p prog hlo hhi hc
    exact codeAt_preserved_by_ram_write hlo hhi hc (fun x hx =>
      startupHeader_preserves_other m idx hidx w x (Or.inl (by omega)))
  have hhi_hdr : ∀ (p : Nat) (prog : List (HolAsm 64)),
      p + progBytesLen prog ≤ pcH0 + (progBytesLen h0 + progBytesLen h1 + progBytesLen h2 + progBytesLen h3 + progBytesLen h4) →
      p + progBytesLen prog ≤ initialPc + codeSizeLimit := by
    intro p prog hp
    rcases hrangePref with ⟨_, hb⟩ | ⟨_, hb⟩
    · simp only [bootstrapAnchorPc, initialPc, codeSizeLimit, ffiOffset, pcH0] at hb hp ⊢; omega
    · simp only [pcH0] at hp; omega
  -- Header 0
  have hbaseC4 : stC4.regs R_BASE = BitVec.ofNat 64 sourceBase := by
    simp [stC4, stC3, stC2, stC1, updPc, updReg, R_BASE, R_GP, R_SP, R_EXN]
  have hrunH0 := exec_startupHeader decls K hadm stC4 io pcH0 0 w0 hokC4 hpcC4 hbaseC4 (by omega)
    hcH0 (pcExecRange_sub hrangePref (by dsimp only [pcH0]; omega) (by change pcH0 + progBytesLen h0 ≤ _; dsimp only [pcH0]; omega))
  let stH1 := updPc (BitVec.ofNat 64 (pcH0 + progBytesLen h0))
    { updReg R_T0 w0 stC4 with mem := memWriteWord64 stC4.mem (BitVec.ofNat 64 (sourceBase + 8 * 0)) w0 }
  have hokH1 : AsmOkBase sub stH1 := ⟨rfl, rfl, rfl, rfl, rfl⟩
  have hbaseH1 : stH1.regs R_BASE = BitVec.ofNat 64 sourceBase := by
    simpa [stH1, updPc, updReg, R_BASE, R_T0] using hbaseC4
  -- Header 1
  have hcH1' : CodeAt stH1.mem stH1.memDomain (pcH0 + progBytesLen h0) h1 :=
    hcodePres stC4.mem 0 (by omega) w0 _ h1 (by dsimp only [pcH0]; omega)
      (hhi_hdr _ h1 (by omega)) hcH1
  have hrunH1 := exec_startupHeader decls K hadm stH1 io (pcH0 + progBytesLen h0) 1 w1 hokH1 rfl hbaseH1 (by omega)
    hcH1' (pcExecRange_sub hrangePref (by dsimp only [pcH0]; omega) (by change pcH0 + progBytesLen h0 + progBytesLen h1 ≤ _; dsimp only [pcH0]; omega))
  let stH2 := updPc (BitVec.ofNat 64 (pcH0 + progBytesLen h0 + progBytesLen h1))
    { updReg R_T0 w1 stH1 with mem := memWriteWord64 stH1.mem (BitVec.ofNat 64 (sourceBase + 8 * 1)) w1 }
  have hokH2 : AsmOkBase sub stH2 := ⟨rfl, rfl, rfl, rfl, rfl⟩
  have hbaseH2 : stH2.regs R_BASE = BitVec.ofNat 64 sourceBase := by
    simpa [stH2, updPc, updReg, R_BASE, R_T0] using hbaseH1
  -- Header 2
  have hcH2' : CodeAt stH2.mem stH2.memDomain (pcH0 + progBytesLen h0 + progBytesLen h1) h2 := by
    have htmp : CodeAt stC4.mem sub.programDomain (pcH0 + progBytesLen h0 + progBytesLen h1) h2 := by
      rw [progBytesLen_append] at hcH2
      rwa [show pcH0 + progBytesLen h0 + progBytesLen h1 = pcH0 + (progBytesLen h0 + progBytesLen h1) by omega]
    exact hcodePres stH1.mem 1 (by omega) w1 _ h2 (by dsimp only [pcH0]; omega)
      (hhi_hdr _ h2 (by omega))
      (hcodePres stC4.mem 0 (by omega) w0 _ h2 (by dsimp only [pcH0]; omega)
        (hhi_hdr _ h2 (by omega)) htmp)
  have hrunH2 := exec_startupHeader decls K hadm stH2 io (pcH0 + progBytesLen h0 + progBytesLen h1) 2 w2
    hokH2 rfl hbaseH2 (by omega) hcH2'
    (pcExecRange_sub hrangePref (by dsimp only [pcH0]; omega) (by change pcH0 + progBytesLen h0 + progBytesLen h1 + progBytesLen h2 ≤ _; dsimp only [pcH0]; omega))
  let stH3 := updPc (BitVec.ofNat 64 (pcH0 + progBytesLen h0 + progBytesLen h1 + progBytesLen h2))
    { updReg R_T0 w2 stH2 with mem := memWriteWord64 stH2.mem (BitVec.ofNat 64 (sourceBase + 8 * 2)) w2 }
  have hokH3 : AsmOkBase sub stH3 := ⟨rfl, rfl, rfl, rfl, rfl⟩
  have hbaseH3 : stH3.regs R_BASE = BitVec.ofNat 64 sourceBase := by
    simpa [stH3, updPc, updReg, R_BASE, R_T0] using hbaseH2
  -- Header 3
  have hcH3' : CodeAt stH3.mem stH3.memDomain
      (pcH0 + progBytesLen h0 + progBytesLen h1 + progBytesLen h2) h3 := by
    have htmp : CodeAt stC4.mem sub.programDomain
        (pcH0 + progBytesLen h0 + progBytesLen h1 + progBytesLen h2) h3 := by
      rw [progBytesLen_append, progBytesLen_append] at hcH3
      rwa [show pcH0 + progBytesLen h0 + progBytesLen h1 + progBytesLen h2 =
        pcH0 + (progBytesLen h0 + progBytesLen h1 + progBytesLen h2) by omega]
    exact hcodePres stH2.mem 2 (by omega) w2 _ h3 (by dsimp only [pcH0]; omega) (hhi_hdr _ h3 (by omega))
      (hcodePres stH1.mem 1 (by omega) w1 _ h3 (by dsimp only [pcH0]; omega) (hhi_hdr _ h3 (by omega))
        (hcodePres stC4.mem 0 (by omega) w0 _ h3 (by dsimp only [pcH0]; omega) (hhi_hdr _ h3 (by omega)) htmp))
  have hrunH3 := exec_startupHeader decls K hadm stH3 io
    (pcH0 + progBytesLen h0 + progBytesLen h1 + progBytesLen h2) 3 w3
    hokH3 rfl hbaseH3 (by omega) hcH3'
    (pcExecRange_sub hrangePref (by dsimp only [pcH0]; omega) (by change pcH0 + progBytesLen h0 + progBytesLen h1 + progBytesLen h2 + progBytesLen h3 ≤ _; dsimp only [pcH0]; omega))
  let stH4 := updPc (BitVec.ofNat 64 (pcH0 + progBytesLen h0 + progBytesLen h1 + progBytesLen h2 + progBytesLen h3))
    { updReg R_T0 w3 stH3 with mem := memWriteWord64 stH3.mem (BitVec.ofNat 64 (sourceBase + 8 * 3)) w3 }
  have hokH4 : AsmOkBase sub stH4 := ⟨rfl, rfl, rfl, rfl, rfl⟩
  have hbaseH4 : stH4.regs R_BASE = BitVec.ofNat 64 sourceBase := by
    simpa [stH4, updPc, updReg, R_BASE, R_T0] using hbaseH3
  -- Header 4
  have hcH4' : CodeAt stH4.mem stH4.memDomain
      (pcH0 + progBytesLen h0 + progBytesLen h1 + progBytesLen h2 + progBytesLen h3) h4 := by
    have htmp : CodeAt stC4.mem sub.programDomain
        (pcH0 + progBytesLen h0 + progBytesLen h1 + progBytesLen h2 + progBytesLen h3) h4 := by
      rw [progBytesLen_append, progBytesLen_append, progBytesLen_append] at hcH4
      rwa [show pcH0 + progBytesLen h0 + progBytesLen h1 + progBytesLen h2 + progBytesLen h3 =
        pcH0 + (progBytesLen h0 + progBytesLen h1 + progBytesLen h2 + progBytesLen h3) by omega]
    exact hcodePres stH3.mem 3 (by omega) w3 _ h4 (by dsimp only [pcH0]; omega) (hhi_hdr _ h4 (by omega))
      (hcodePres stH2.mem 2 (by omega) w2 _ h4 (by dsimp only [pcH0]; omega) (hhi_hdr _ h4 (by omega))
        (hcodePres stH1.mem 1 (by omega) w1 _ h4 (by dsimp only [pcH0]; omega) (hhi_hdr _ h4 (by omega))
          (hcodePres stC4.mem 0 (by omega) w0 _ h4 (by dsimp only [pcH0]; omega) (hhi_hdr _ h4 (by omega)) htmp)))
  have hrunH4 := exec_startupHeader decls K hadm stH4 io
    (pcH0 + progBytesLen h0 + progBytesLen h1 + progBytesLen h2 + progBytesLen h3) 4 w4
    hokH4 rfl hbaseH4 (by omega) hcH4'
    (pcExecRange_sub hrangePref (by dsimp only [pcH0]; omega) (by change pcH0 + progBytesLen h0 + progBytesLen h1 + progBytesLen h2 + progBytesLen h3 + progBytesLen h4 ≤ _; dsimp only [pcH0]; omega))
  let stB := updPc (BitVec.ofNat 64 (pcH0 + progBytesLen h0 + progBytesLen h1 + progBytesLen h2 + progBytesLen h3 + progBytesLen h4))
    { updReg R_T0 w4 stH4 with mem := memWriteWord64 stH4.mem (BitVec.ofNat 64 (sourceBase + 8 * 4)) w4 }
  have hrunAll : AsmRun sub st0 io
      (progStepsLen [
        .inst (.const R_BASE (BitVec.ofNat 64 sourceBase)),
        .inst (.const R_GP (BitVec.ofNat 64 heapEnd)),
        .inst (.const R_SP (BitVec.ofNat 64 ramEnd)),
        .inst (.const R_EXN 0)] +
       (progStepsLen h0 + progStepsLen h1 + progStepsLen h2 + progStepsLen h3 + progStepsLen h4))
      stB io := by
    have hcomb := AsmRun.trans (AsmRun.trans (AsmRun.trans (AsmRun.trans (AsmRun.trans
      hrunConsts hrunH0) hrunH1) hrunH2) hrunH3) hrunH4
    have hsteps : progStepsLen [
        .inst (.const R_BASE (BitVec.ofNat 64 sourceBase)),
        .inst (.const R_GP (BitVec.ofNat 64 heapEnd)),
        .inst (.const R_SP (BitVec.ofNat 64 ramEnd)),
        .inst (.const R_EXN 0)] +
      progStepsLen h0 + progStepsLen h1 + progStepsLen h2 + progStepsLen h3 + progStepsLen h4 =
      progStepsLen [
        .inst (.const R_BASE (BitVec.ofNat 64 sourceBase)),
        .inst (.const R_GP (BitVec.ofNat 64 heapEnd)),
        .inst (.const R_SP (BitVec.ofNat 64 ramEnd)),
        .inst (.const R_EXN 0)] +
      (progStepsLen h0 + progStepsLen h1 + progStepsLen h2 + progStepsLen h3 + progStepsLen h4) := by omega
    exact hsteps ▸ hcomb
  -- Memory equality outside `[sourceBase, sourceBase + 40)`
  have hmem_other : ∀ a : BitVec 64,
      (a.toNat < sourceBase ∨ sourceBase + 40 ≤ a.toNat) → stB.mem a = st0.mem a := by
    intro a ha
    have h4 := startupHeader_preserves_other stH4.mem 4 (by omega) w4 a (by omega)
    have h3 := startupHeader_preserves_other stH3.mem 3 (by omega) w3 a (by omega)
    have h2 := startupHeader_preserves_other stH2.mem 2 (by omega) w2 a (by omega)
    have h1 := startupHeader_preserves_other stH1.mem 1 (by omega) w1 a (by omega)
    have h0 := startupHeader_preserves_other stC4.mem 0 (by omega) w0 a (by omega)
    change memWriteWord64 stH4.mem _ _ a = st0.mem a
    rw [h4]; change memWriteWord64 stH3.mem _ _ a = st0.mem a
    rw [h3]; change memWriteWord64 stH2.mem _ _ a = st0.mem a
    rw [h2]; change memWriteWord64 stH1.mem _ _ a = st0.mem a
    rw [h1]; change memWriteWord64 stC4.mem _ _ a = st0.mem a
    rw [h0]; rfl
  have hsteps_goal :
      progStepsLen ([
        .inst (.const R_BASE (BitVec.ofNat 64 sourceBase)),
        .inst (.const R_GP (BitVec.ofNat 64 heapEnd)),
        .inst (.const R_SP (BitVec.ofNat 64 ramEnd)),
        .inst (.const R_EXN 0)] ++ emitStartupHeaders) =
      progStepsLen [
        .inst (.const R_BASE (BitVec.ofNat 64 sourceBase)),
        .inst (.const R_GP (BitVec.ofNat 64 heapEnd)),
        .inst (.const R_SP (BitVec.ofNat 64 ramEnd)),
        .inst (.const R_EXN 0)] +
      (progStepsLen h0 + progStepsLen h1 + progStepsLen h2 + progStepsLen h3 + progStepsLen h4) := by
    rw [progStepsLen_append, emitStartupHeaders_unfold,
      progStepsLen_append, progStepsLen_append, progStepsLen_append, progStepsLen_append]
  have hbytes_goal :
      progBytesLen [
        .inst (.const R_BASE (BitVec.ofNat 64 sourceBase)),
        .inst (.const R_GP (BitVec.ofNat 64 heapEnd)),
        .inst (.const R_SP (BitVec.ofNat 64 ramEnd)),
        .inst (.const R_EXN 0)] + progBytesLen emitStartupHeaders =
      b0 + b1 + b2 + b3 + (progBytesLen h0 + progBytesLen h1 + progBytesLen h2 + progBytesLen h3 + progBytesLen h4) := by
    rw [hconsts_len, emitStartupHeaders_unfold,
      progBytesLen_append, progBytesLen_append, progBytesLen_append, progBytesLen_append]
  refine ⟨stB, hsteps_goal ▸ hrunAll, ⟨rfl, rfl, rfl, rfl, rfl⟩,
    by dsimp only [stB, updPc, pcH0]; apply congrArg (BitVec.ofNat 64); rw [hbytes_goal]; omega,
    by simpa [stB, updPc, updReg, R_BASE, R_T0] using hbaseH4,
    by simp [stB, stH4, stH3, stH2, stH1, stC4, stC3, stC2, stC1, updPc, updReg, R_GP, R_T0, R_EXN, R_SP],
    by simp [stB, stH4, stH3, stH2, stH1, stC4, stC3, stC2, updPc, updReg, R_SP, R_T0, R_EXN],
    by simp [stB, stH4, stH3, stH2, stH1, stC4, updPc, updReg, R_EXN, R_T0],
    ?_, ?_, ?_⟩
  · -- `OrdinaryMemRel sourceMemory stB.mem`
    intro a ha
    have hord := (ordinaryDomain_iff a).mp ha
    unfold sourceMemory
    dsimp only
    by_cases hhdr : sourceBase ≤ a.toNat ∧ a.toNat < sourceBase + 40
    · rw [if_pos hhdr]
      have hidx5 : (a.toNat - sourceBase) / 8 = 0 ∨ (a.toNat - sourceBase) / 8 = 1 ∨
          (a.toNat - sourceBase) / 8 = 2 ∨ (a.toNat - sourceBase) / 8 = 3 ∨
          (a.toNat - sourceBase) / 8 = 4 := by omega
      have hsrc8 : sourceBase % 8 = 0 := by decide
      have ha_eq : a = BitVec.ofNat 64 (sourceBase + 8 * ((a.toNat - sourceBase) / 8)) := by
        apply BitVec.eq_of_toNat_eq
        rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by simp only [sourceBase]; omega)]
        omega
      rcases hidx5 with hq | hq | hq | hq | hq
      · rw [hq] at ha_eq ⊢; rw [ha_eq]
        intro b hb
        have hlt64 : sourceBase + 8 * 0 + b < 2 ^ 64 := by simp only [sourceBase]; omega
        have hba : (BitVec.ofNat 64 (sourceBase + 8 * 0) + BitVec.ofNat 64 b).toNat = sourceBase + b := by
          rw [← BitVec.ofNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]; omega
        change memWriteWord64 stH4.mem _ _ _ = _
        rw [startupHeader_preserves_other _ 4 (by omega) _ _ (by rw [hba]; omega)]
        change memWriteWord64 stH3.mem _ _ _ = _
        rw [startupHeader_preserves_other _ 3 (by omega) _ _ (by rw [hba]; omega)]
        change memWriteWord64 stH2.mem _ _ _ = _
        rw [startupHeader_preserves_other _ 2 (by omega) _ _ (by rw [hba]; omega)]
        change memWriteWord64 stH1.mem _ _ _ = _
        rw [startupHeader_preserves_other _ 1 (by omega) _ _ (by rw [hba]; omega)]
        exact wordStoredAt_memWriteWord64 stC4.mem _ w0 b hb
      · rw [hq] at ha_eq ⊢; rw [ha_eq]
        intro b hb
        have hlt64 : sourceBase + 8 * 1 + b < 2 ^ 64 := by simp only [sourceBase]; omega
        have hba : (BitVec.ofNat 64 (sourceBase + 8 * 1) + BitVec.ofNat 64 b).toNat = sourceBase + 8 + b := by
          rw [← BitVec.ofNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]
        change memWriteWord64 stH4.mem _ _ _ = _
        rw [startupHeader_preserves_other _ 4 (by omega) _ _ (by rw [hba]; omega)]
        change memWriteWord64 stH3.mem _ _ _ = _
        rw [startupHeader_preserves_other _ 3 (by omega) _ _ (by rw [hba]; omega)]
        change memWriteWord64 stH2.mem _ _ _ = _
        rw [startupHeader_preserves_other _ 2 (by omega) _ _ (by rw [hba]; omega)]
        exact wordStoredAt_memWriteWord64 stH1.mem _ w1 b hb
      · rw [hq] at ha_eq ⊢; rw [ha_eq]
        intro b hb
        have hlt64 : sourceBase + 8 * 2 + b < 2 ^ 64 := by simp only [sourceBase]; omega
        have hba : (BitVec.ofNat 64 (sourceBase + 8 * 2) + BitVec.ofNat 64 b).toNat = sourceBase + 16 + b := by
          rw [← BitVec.ofNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]
        change memWriteWord64 stH4.mem _ _ _ = _
        rw [startupHeader_preserves_other _ 4 (by omega) _ _ (by rw [hba]; omega)]
        change memWriteWord64 stH3.mem _ _ _ = _
        rw [startupHeader_preserves_other _ 3 (by omega) _ _ (by rw [hba]; omega)]
        exact wordStoredAt_memWriteWord64 stH2.mem _ w2 b hb
      · rw [hq] at ha_eq ⊢; rw [ha_eq]
        intro b hb
        have hlt64 : sourceBase + 8 * 3 + b < 2 ^ 64 := by simp only [sourceBase]; omega
        have hba : (BitVec.ofNat 64 (sourceBase + 8 * 3) + BitVec.ofNat 64 b).toNat = sourceBase + 24 + b := by
          rw [← BitVec.ofNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]
        change memWriteWord64 stH4.mem _ _ _ = _
        rw [startupHeader_preserves_other _ 4 (by omega) _ _ (by rw [hba]; omega)]
        exact wordStoredAt_memWriteWord64 stH3.mem _ w3 b hb
      · rw [hq] at ha_eq ⊢; rw [ha_eq]
        exact wordStoredAt_memWriteWord64 stH4.mem _ w4
    · rw [if_neg hhdr]
      intro b hb
      have hba_lt64 : a.toNat + b < 2 ^ 64 := by
        unfold inOrdinaryBytes at hord
        simp only [heapEnd, stackStart, ramEnd, ramStart, ramSize, stackSize, globalsWords] at hord; omega
      have hba : (a + BitVec.ofNat 64 b).toNat = a.toNat + b := by
        rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64), Nat.mod_eq_of_lt hba_lt64]
      rw [hmem_other (a + BitVec.ofNat 64 b) (by
        rw [hba]; unfold inOrdinaryBytes at hord; omega)]
      have hzero : st0.mem (a + BitVec.ofNat 64 b) = 0 := by
        apply Submission.initialMemory_ram_zero sub hadm input
        · rw [hba]; unfold inOrdinaryBytes at hord
          simp only [sourceBase, ramStart] at hord ⊢; omega
        · unfold submissionSharedDomain; rw [hba]
          unfold inOrdinaryBytes at hord
          simp only [sourceBase, heapEnd, stackStart, ramEnd, ramStart, ramSize, stackSize,
            globalsWords, inputStart, inputEnd, inputSize, outputStart, outputEnd, outputSize] at hord ⊢
          omega
      rw [hzero]; simp [byteOfWord]
  · -- All globals words are 0
    intro idx hidx b hb
    have hlt64 : heapEnd + 8 * idx + b < 2 ^ 64 := by
      simp only [heapEnd, stackStart, ramEnd, ramStart, ramSize, stackSize, globalsWords] at hidx ⊢; omega
    have hba : (BitVec.ofNat 64 (heapEnd + 8 * idx) + BitVec.ofNat 64 b).toNat = heapEnd + 8 * idx + b := by
      rw [← BitVec.ofNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt hlt64]
    rw [hmem_other _ (by
      rw [hba]
      simp only [sourceBase, heapEnd, stackStart, ramEnd, ramStart, ramSize, stackSize, globalsWords] at hidx ⊢
      omega)]
    have hzero : st0.mem (BitVec.ofNat 64 (heapEnd + 8 * idx) + BitVec.ofNat 64 b) = 0 := by
      apply Submission.initialMemory_ram_zero sub hadm input
      · rw [hba]
        simp only [heapEnd, stackStart, ramEnd, ramStart, ramSize, stackSize, globalsWords, ramStart] at hidx ⊢
        omega
      · unfold submissionSharedDomain; rw [hba]
        simp only [heapEnd, stackStart, ramEnd, ramStart, ramSize, stackSize, globalsWords,
          inputStart, inputEnd, inputSize, outputStart, outputEnd, outputSize] at hidx ⊢
        omega
    rw [hzero]; simp [byteOfWord]
  · -- `ProgramCodeLoaded` preserved
    exact programCodeLoaded_preserved_by_ram_write hadm hpcl0 (fun x hx => by
      apply hmem_other x
      left; simp only [initialPc, codeSizeLimit, sourceBase] at hx ⊢; omega)

end InitECandidate.Solver.PanDirect
