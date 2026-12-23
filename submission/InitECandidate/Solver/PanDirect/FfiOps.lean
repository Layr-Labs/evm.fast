import InitECandidate.Solver.PanDirect.StackOps

/-!
# MMIO Stub and External Call Execution Lemmas

Proves step-bounded execution for the 3 shared MMIO stubs at `bootstrapAnchorPc + {0, 8, 16}`
and the 2 terminal ordinary FFI slots (`halt` and `trap`), bridging directly to
Pancake's `shMemLoadHOLExact`, `shMemStoreHOLExact`, and `extCallStepHOLExact`.
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.Basis.Pure.MlString
open Flapjack.Pancake.PanLang
open Flapjack.Compiler.Encoders.Asm
open Flapjack.Compiler.Encoders.AsmSem
open Flapjack.Compiler.Encoders.AsmProps
open Flapjack.Compiler.Encoders.RiscV.Target
open Flapjack.RiscV.L3
open Flapjack.Compiler.Backend.LabToTarget
open Flapjack.Compiler.Backend.Semantics.TargetProps
open InitECandidate.Solver.EncoderBound

set_option autoImplicit false

/-! ## Concrete FFI/MMIO lookup facts for `mkSubmission` -/

theorem mkSubmission_findIndex_halt (decls : List (DeclHOL 64)) (K : NatE) :
    Misc.findIndex (BitVec.ofNat 64 (bootstrapAnchorPc - 3 * ffiOffset))
      (mkSubmission decls K).machineConfig.ffiEntryPcs 0 = some 0 := by
  rw [mkSubmission_ffiEntryPcs]; decide

theorem mkSubmission_findIndex_trap (decls : List (DeclHOL 64)) (K : NatE) :
    Misc.findIndex (BitVec.ofNat 64 (bootstrapAnchorPc - 4 * ffiOffset))
      (mkSubmission decls K).machineConfig.ffiEntryPcs 0 = some 1 := by
  rw [mkSubmission_ffiEntryPcs]; decide

theorem mkSubmission_findIndex_mmioReadW (decls : List (DeclHOL 64)) (K : NatE) :
    Misc.findIndex (BitVec.ofNat 64 bootstrapAnchorPc)
      (mkSubmission decls K).machineConfig.ffiEntryPcs 0 = some 2 := by
  rw [mkSubmission_ffiEntryPcs]; decide

theorem mkSubmission_findIndex_mmioWriteW (decls : List (DeclHOL 64)) (K : NatE) :
    Misc.findIndex (BitVec.ofNat 64 (bootstrapAnchorPc + 8))
      (mkSubmission decls K).machineConfig.ffiEntryPcs 0 = some 3 := by
  rw [mkSubmission_ffiEntryPcs]; decide

theorem mkSubmission_findIndex_mmioWrite8 (decls : List (DeclHOL 64)) (K : NatE) :
    Misc.findIndex (BitVec.ofNat 64 (bootstrapAnchorPc + 16))
      (mkSubmission decls K).machineConfig.ffiEntryPcs 0 = some 4 := by
  rw [mkSubmission_ffiEntryPcs]; decide

theorem mkSubmission_mmioInfo_2 (decls : List (DeclHOL 64)) (K : NatE) :
    sptAListLookup 2 (mkSubmission decls K).machineConfig.mmioInfo =
      some (0, .addr R_A0 0, R_A0, BitVec.ofNat 64 (bootstrapAnchorPc + 4)) := by
  rw [Nat.add_comm, BitVec.ofNat_add]; rfl

theorem mkSubmission_mmioInfo_3 (decls : List (DeclHOL 64)) (K : NatE) :
    sptAListLookup 3 (mkSubmission decls K).machineConfig.mmioInfo =
      some (0, .addr R_A0 0, R_A1, BitVec.ofNat 64 (bootstrapAnchorPc + 12)) := by
  rw [Nat.add_comm, BitVec.ofNat_add]; rfl

theorem mkSubmission_mmioInfo_4 (decls : List (DeclHOL 64)) (K : NatE) :
    sptAListLookup 4 (mkSubmission decls K).machineConfig.mmioInfo =
      some (1, .addr R_A0 0, R_A1, BitVec.ofNat 64 (bootstrapAnchorPc + 20)) := by
  rw [Nat.add_comm, BitVec.ofNat_add]; rfl

/-- Helper: `sharedDomain ad` implies `submissionSharedDomain ad` and 8-byte alignment. -/
theorem sharedDomain_implies_aligned_and_sub (ad : BitVec 64) (h : sharedDomain ad) :
    ad.toNat % 8 = 0 ∧ submissionSharedDomain ad := by
  rcases h with ⟨halign, hrange⟩
  refine ⟨?_, hrange⟩
  unfold holByteAligned at halign
  rw [show 64 / 8 = 8 from rfl, holLOG2_eq_log2 (by decide), show Nat.log2 8 = 3 from rfl,
    Flapjack.holAligned_iff] at halign
  exact halign

/-- Helper: `sharedDomain (panByteAlignHOL ad)` implies `submissionSharedDomain ad`. -/
theorem sharedDomain_byteAlign_implies_sub (ad : BitVec 64)
    (h : sharedDomain (panByteAlignHOL ad)) :
    submissionSharedDomain ad := by
  rcases h with ⟨_, hrange⟩
  rw [panByteAlignHOL_64_toNat] at hrange
  unfold submissionSharedDomain
  simp only [inputStart, inputEnd, inputSize, outputStart, outputEnd, outputSize] at hrange ⊢
  omega

/-- Transfer `bytesInMemoryHOL` from `AsmState.mem` to `riscvTarget.getByte ms` via `targetStateRel`. -/
theorem bytesInMemory_to_target {st : AsmState 64} {ms : riscv_state}
    {pc : BitVec 64} {bs : List (BitVec 8)}
    (hrel : targetStateRel riscvTarget st ms)
    (hbytes : bytesInMemoryHOL pc bs st.mem st.memDomain) :
    bytesInMemoryHOL pc bs (riscvTarget.getByte ms) st.memDomain := by
  apply bytesInMemory_changeMem pc bs st.mem (riscvTarget.getByte ms) st.memDomain
  refine ⟨hbytes, ?_⟩
  intro n hn
  have hd := bytesInMemory_allPcs bs pc st.mem st.memDomain 0 hbytes
  have hmem : st.memDomain (pc + BitVec.ofNat 64 n) := by
    apply hd
    rw [allPcs_eq]
    exact ⟨n, by simpa using hn, by simp⟩
  exact (hrel.2.2.1 _ hmem).symm

/-- Bridge `readBytearrayWordHOL` on Pancake's `ordinaryDomain` to `readFfiBytearrayHOL` on `ms`. -/
theorem readFfiBytearray_of_ordinaryMem {decls : List (DeclHOL 64)} {K : NatE}
    [DecidablePred ordinaryDomain]
    (hadm : (mkSubmission decls K).Admitted)
    {panMem : BitVec 64 → HolWordLab 64} {st : AsmState 64} {ms : riscv_state}
    {ptrReg lenReg : Nat} {bytes : List (BitVec 8)}
    (hok : AsmOkBase (mkSubmission decls K) st)
    (hrel : targetStateRel riscvTarget st ms)
    (hmem : OrdinaryMemRel panMem st.mem)
    (hptrOk : ptrReg < 32 ∧ [0, 2, 3, 4, 31].contains ptrReg = false)
    (hlenOk : lenReg < 32 ∧ [0, 2, 3, 4, 31].contains lenReg = false)
    (hread : readBytearrayWordHOL (byteWidth := 8) (st.regs ptrReg) (st.regs lenReg).toNat
      (panMemLoadByteWord8HOL panMem ordinaryDomain false) = some bytes) :
    readFfiBytearrayHOL (mkSubmission decls K).machineConfig ptrReg lenReg ms = some bytes := by
  unfold readFfiBytearrayHOL
  have hp : (mkSubmission decls K).machineConfig.target.getReg ms ptrReg = st.regs ptrReg :=
    hrel.2.2.2.1 ptrReg hptrOk
  have hl : (mkSubmission decls K).machineConfig.target.getReg ms lenReg = st.regs lenReg :=
    hrel.2.2.2.1 lenReg hlenOk
  rw [hp, hl]
  generalize (st.regs ptrReg) = addr at hread ⊢
  generalize (st.regs lenReg).toNat = n at hread ⊢
  induction n generalizing addr bytes with
  | zero =>
    simp only [readBytearrayWordHOL] at hread ⊢
    exact hread
  | succ k ih =>
    simp only [readBytearrayWordHOL] at hread ⊢
    cases hbyte : panMemLoadByteWord8HOL panMem ordinaryDomain false addr with
    | none => simp [hbyte] at hread
    | some b =>
      simp only [hbyte] at hread
      cases hrest : readBytearrayWordHOL (byteWidth := 8) (addr + 1#64) k
          (panMemLoadByteWord8HOL panMem ordinaryDomain false) with
      | none => simp [hrest] at hread
      | some bs =>
        simp [hrest] at hread
        subst hread
        -- Extract `ordinaryDomain (panByteAlignHOL addr)` and byte equality
        unfold panMemLoadByteWord8HOL at hbyte
        dsimp only at hbyte
        cases hcell : panMem (panByteAlignHOL addr) with
        | word w =>
          rw [hcell] at hbyte
          split_ifs at hbyte with hdom
          simp only [Option.some.injEq] at hbyte
          have hinOrd : inOrdinaryBytes addr := (ordinaryDomain_byteAlign_iff addr).mp hdom
          have hprog : (mkSubmission decls K).programDomain addr :=
            ordinaryByte_in_programDomain _ hadm addr hinOrd
          have hgetByte : (mkSubmission decls K).machineConfig.target.getByte ms addr = b := by
            have h1 : riscvTarget.getByte ms addr = st.mem addr :=
              hrel.2.2.1 addr (hok.memDomain_eq ▸ hprog)
            change riscvTarget.getByte ms addr = b
            rw [h1]
            have hword := hmem (panByteAlignHOL addr) hdom
            rw [hcell] at hword
            have hmod : addr.toNat % 8 < 8 := Nat.mod_lt _ (by omega)
            have h2 := hword (addr.toNat % 8) hmod
            rw [panByteAlignHOL_add_mod] at h2
            rw [h2, ← hbyte, panGetByteWord8HOL_eq_byteOfWord]
          have hprog' : (mkSubmission decls K).machineConfig.progAddresses addr := hprog
          simp only [if_pos hprog', hgetByte]
          rw [ih (addr + 1) hrest]; rfl

/-! ## MMIO stub execution lemmas (through `emitCall` + `mmioStubs` + `jumpReg R_RA`) -/

/-- Helper: executing a 4-byte instruction at `bootstrapAnchorPc + k` (`k ∈ {4, 12, 20}`)
is disjoint from all 5 `ffiEntryPcs` (`anchor - 3*off, anchor - 4*off, anchor, anchor+8, anchor+16`). -/
private theorem mmioRet_disjoint (decls : List (DeclHOL 64)) (K : NatE)
    (st : AsmState 64) (k : Nat) (hk : k = 4 ∨ k = 12 ∨ k = 20)
    (hpc : st.pc = BitVec.ofNat 64 (bootstrapAnchorPc + k)) :
    ffiEntryPcsDisjoint (mkSubmission decls K).machineConfig st 4 := by
  intro addr ⟨hin, off4, hoff4, heq⟩
  rw [mkSubmission_ffiEntryPcs] at hin
  simp only [List.mem_cons, List.not_mem_nil, or_false] at hin
  rw [hpc] at heq
  have hnat : addr.toNat = bootstrapAnchorPc + k + off4 := by
    rw [heq, ← BitVec.ofNat_add, BitVec.toNat_ofNat]
    have hlt : bootstrapAnchorPc + k + off4 < 2 ^ 64 := by
      rcases hk with rfl | rfl | rfl <;> (have : bootstrapAnchorPc = 0x80000200 := rfl; omega)
    exact Nat.mod_eq_of_lt hlt
  have hba : bootstrapAnchorPc = 0x80000200 := rfl
  rcases hin with rfl | rfl | rfl | rfl | rfl
  · have : (BitVec.ofNat 64 bootstrapAnchorPc - BitVec.ofNat 64 (3 * ffiOffset)).toNat < 0x80000200 := by decide
    rcases hk with rfl | rfl | rfl <;> omega
  · have : (BitVec.ofNat 64 bootstrapAnchorPc - BitVec.ofNat 64 (4 * ffiOffset)).toNat < 0x80000200 := by decide
    rcases hk with rfl | rfl | rfl <;> omega
  · have : (BitVec.ofNat 64 bootstrapAnchorPc + 0#64).toNat = 0x80000200 := by decide
    rcases hk with rfl | rfl | rfl <;> omega
  · have : (BitVec.ofNat 64 bootstrapAnchorPc + 8#64).toNat = 0x80000200 + 8 := by decide
    rcases hk with rfl | rfl | rfl <;> omega
  · have : (BitVec.ofNat 64 bootstrapAnchorPc + 16#64).toNat = 0x80000200 + 16 := by decide
    rcases hk with rfl | rfl | rfl <;> omega

/-- Execute `mmioStubs` at `bootstrapAnchorPc + 0` (`mappedRead`, 8B) via `emitCall curPc bootstrapAnchorPc`.
On `.ret newFfi newBytes`, updates `R_A0 := panWordOfBytesHOL false 0 newBytes` and lands at
`curPc + 8` in ≤ 5 steps (2 for call + 1 for MMIO + 1 for `jumpReg` + 1 for nop). -/
theorem exec_mmioReadW_ret {σ : Type} (decls : List (DeclHOL 64)) (K : NatE)
    (st : AsmState 64) (io newFfi : HolFfiState σ) (newBytes : List (BitVec 8))
    (curPc : Nat)
    (hok : AsmOkBase (mkSubmission decls K) st)
    (hpc : st.pc = BitVec.ofNat 64 curPc)
    (hcodeCall : CodeAt st.mem st.memDomain curPc (emitCall curPc bootstrapAnchorPc))
    (hcodeStub : CodeAt st.mem st.memDomain bootstrapAnchorPc mmioStubs)
    (hrange : PcExecRange curPc 8)
    (hcur4 : curPc % 4 = 0)
    (hoffOk : asmJumpOffsetOkExact riscvConfig
      (BitVec.ofNat 64 bootstrapAnchorPc - BitVec.ofNat 64 curPc) = true)
    (hshared : sharedDomain (st.regs R_A0))
    (hcall : callFFIHOL io (.sharedMem .mappedRead) [0]
      (panWordToBytesHOL (st.regs R_A0) false) = .ret newFfi newBytes) :
    ∃ ra' : BitVec 64,
      AsmRun (mkSubmission decls K) st io 5
        (updPc (BitVec.ofNat 64 (curPc + 8))
          (updReg R_A0 (panWordOfBytesHOL false 0 newBytes) (updReg R_RA ra' st))) newFfi := by
  obtain ⟨retPc, hretEq, hcallRun, hretStep⟩ := exec_emitCall decls K st io curPc bootstrapAnchorPc
    hok hpc hcodeCall hrange hoffOk
  let st1 := updPc (BitVec.ofNat 64 bootstrapAnchorPc) (updReg R_RA (BitVec.ofNat 64 retPc) st)
  have hok1 : AsmOkBase (mkSubmission decls K) st1 :=
    ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩
  have ha0_1 : st1.regs R_A0 = st.regs R_A0 := by simp [st1, updPc, updReg, R_A0, R_RA]
  obtain ⟨halignAd, hsubShared⟩ := sharedDomain_implies_aligned_and_sub (st.regs R_A0) hshared
  -- Extract stub instructions
  unfold mmioStubs at hcodeStub
  obtain ⟨hcLoad, hcRest1⟩ := codeAt_cons.mp hcodeStub
  obtain ⟨hcRet, _⟩ := codeAt_cons.mp hcRest1
  -- MMIO step (1 step)
  have hmmio : AsmRun (mkSubmission decls K) st1 io 1
      (updPc (BitVec.ofNat 64 (bootstrapAnchorPc + 4))
        (updReg R_A0 (HolByte.wordOfBytes false 0 newBytes) st1)) newFfi := by
    apply AsmRun.mmioRead_ret (mkSubmission decls K) st1 io 2 0 R_A0 0 R_A0
      (BitVec.ofNat 64 (bootstrapAnchorPc + 4)) newFfi newBytes
    · rw [mkSubmission_ffiEntryPcs]; simp only [st1, updPc, List.mem_cons, List.not_mem_nil, or_false]; right; right; left; decide
    · rw [mkSubmission_haltPc]; simp [st1, updPc]; decide
    · rw [mkSubmission_ccachePc]; simp [st1, updPc]; decide
    · exact mkSubmission_findIndex_mmioReadW decls K
    · rfl
    · exact mkSubmission_mmioInfo_2 decls K
    · decide
    · decide
    · exact holAligned_2_of_mod4 (bootstrapAnchorPc + 4) (by decide) (by decide)
    · exact hok1.memDomain_eq.symm
    · simp [ha0_1, halignAd]
    · show submissionSharedDomain (st1.regs R_A0 + 0)
      rw [ha0_1, show st.regs R_A0 + 0 = st.regs R_A0 by simp]; exact hsubShared
    · intro ms hrel
      unfold isValidMappedRead
      simp only [show (0 : BitVec 8) ≠ 1 from by decide, ↓reduceIte]
      have hb' := bytesInMemory_to_target hrel
        (show bytesInMemoryHOL (BitVec.ofNat 64 bootstrapAnchorPc)
          (riscvEnc (.inst (.mem .load R_A0 (.addr R_A0 0)))) st1.mem st1.memDomain from hcLoad)
      rw [hok1.memDomain_eq] at hb'
      change bytesInMemoryHOL (BitVec.ofNat 64 bootstrapAnchorPc)
        (riscvConfig.encode (.inst (.mem .load R_A0 (.addr R_A0 0))))
        (riscvTarget.getByte ms) (mkSubmission decls K).machineConfig.progAddresses
      rwa [riscvConfig_encode]
    · rw [ha0_1, show st.regs R_A0 + 0 = st.regs R_A0 by simp, holWordToBytes_eq_panWordToBytes]; exact hcall
  let st2 := updPc (BitVec.ofNat 64 (bootstrapAnchorPc + 4))
    (updReg R_A0 (panWordOfBytesHOL false 0 newBytes) st1)
  have hmmio' : AsmRun (mkSubmission decls K) st1 io 1 st2 newFfi := by
    rw [holWordOfBytes_eq_panWordOfBytes] at hmmio; exact hmmio
  have hok2 : AsmOkBase (mkSubmission decls K) st2 :=
    ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩
  -- `jumpReg R_RA` at `bootstrapAnchorPc + 4` (1 step)
  have hdisjRet : ffiEntryPcsDisjoint (mkSubmission decls K).machineConfig st2 4 :=
    mmioRet_disjoint decls K st2 4 (Or.inl rfl) rfl
  have hra2 : st2.regs R_RA = BitVec.ofNat 64 retPc := by
    simp [st2, st1, updPc, updReg, R_A0, R_RA]
  have hretPc_lt : retPc < 2 ^ 64 := by
    have h1 : bootstrapAnchorPc = 0x80000200 := rfl
    have h2 : initialPc = 0x80000000 := rfl
    have h3 : codeSizeLimit = 0x08000000 := rfl
    have h4 : ffiOffset < 100 := by decide
    rcases hrange with ⟨_, b⟩ | ⟨_, b⟩ <;> rcases hretEq with rfl | rfl <;> omega
  have hretPc_4 : retPc % 4 = 0 := by
    rcases hretEq with rfl | rfl <;> omega
  have hjmpRet : AsmRun (mkSubmission decls K) st2 newFfi 1
      (updPc (BitVec.ofNat 64 retPc) st2) newFfi := by
    have hsteps : instSteps (.jumpReg R_RA) = 1 := rfl
    rw [← hsteps]
    apply AsmRun.step_eq (mkSubmission decls K) st2 _ newFfi (.jumpReg R_RA)
      hok2.memDomain_eq.symm hdisjRet
      (by
        have hlen : instBytes (.inst (.mem .load R_A0 (.addr R_A0 0))) = 4 := by decide
        rw [hlen] at hcRet
        exact hcRet)
      hok2.lr_eq hok2.be_eq hok2.align_eq
      (by
        simp only [asmUpd, readReg, hok2.align_eq, hra2,
          holAligned_2_of_mod4 retPc hretPc_4 hretPc_lt, assertState, Bool.not_true, Bool.false_or]
        rw [← hok2.align_eq])
      (by simp [updPc, hok2.not_failed])
      (by decide)
  let st3 := updPc (BitVec.ofNat 64 retPc) st2
  have hok3 : AsmOkBase (mkSubmission decls K) st3 :=
    ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩
  have hretFin := hretStep st3 newFfi hok3 rfl hcodeCall
  refine ⟨BitVec.ofNat 64 retPc, ?_⟩
  have hcomb := AsmRun.trans (AsmRun.trans (AsmRun.trans hcallRun hmmio') hjmpRet) hretFin
  exact hcomb

/-- Execute `mmioStubs` at `bootstrapAnchorPc + 0` (`mappedRead`, 8B) on `.final event` (≤ 3 steps). -/
theorem exec_mmioReadW_final {σ : Type} (decls : List (DeclHOL 64)) (K : NatE)
    (st : AsmState 64) (io : HolFfiState σ) (event : HolFinalEvent) (curPc : Nat)
    (hok : AsmOkBase (mkSubmission decls K) st)
    (hpc : st.pc = BitVec.ofNat 64 curPc)
    (hcodeCall : CodeAt st.mem st.memDomain curPc (emitCall curPc bootstrapAnchorPc))
    (hcodeStub : CodeAt st.mem st.memDomain bootstrapAnchorPc mmioStubs)
    (hrange : PcExecRange curPc 8)
    (hoffOk : asmJumpOffsetOkExact riscvConfig
      (BitVec.ofNat 64 bootstrapAnchorPc - BitVec.ofNat 64 curPc) = true)
    (hshared : sharedDomain (st.regs R_A0))
    (hcall : callFFIHOL io (.sharedMem .mappedRead) [0]
      (panWordToBytesHOL (st.regs R_A0) false) = .final event) :
    AsmHalt (mkSubmission decls K) st io 3 (.ffiOutcome event) io := by
  obtain ⟨retPc, _, hcallRun, _⟩ := exec_emitCall decls K st io curPc bootstrapAnchorPc
    hok hpc hcodeCall hrange hoffOk
  let st1 := updPc (BitVec.ofNat 64 bootstrapAnchorPc) (updReg R_RA (BitVec.ofNat 64 retPc) st)
  have hok1 : AsmOkBase (mkSubmission decls K) st1 :=
    ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩
  have ha0_1 : st1.regs R_A0 = st.regs R_A0 := by simp [st1, updPc, updReg, R_A0, R_RA]
  obtain ⟨halignAd, hsubShared⟩ := sharedDomain_implies_aligned_and_sub (st.regs R_A0) hshared
  unfold mmioStubs at hcodeStub
  obtain ⟨hcLoad, _⟩ := codeAt_cons.mp hcodeStub
  have hmmio : AsmHalt (mkSubmission decls K) st1 io 1 (.ffiOutcome event) io := by
    apply AsmHalt.mmioRead_final (mkSubmission decls K) st1 io 2 0 R_A0 0 R_A0
      (BitVec.ofNat 64 (bootstrapAnchorPc + 4)) event
    · rw [mkSubmission_ffiEntryPcs]; simp only [st1, updPc, List.mem_cons, List.not_mem_nil, or_false]; right; right; left; decide
    · rw [mkSubmission_haltPc]; simp [st1, updPc]; decide
    · rw [mkSubmission_ccachePc]; simp [st1, updPc]; decide
    · exact mkSubmission_findIndex_mmioReadW decls K
    · rfl
    · exact mkSubmission_mmioInfo_2 decls K
    · decide
    · simp [ha0_1, halignAd]
    · show submissionSharedDomain (st1.regs R_A0 + 0)
      rw [ha0_1, show st.regs R_A0 + 0 = st.regs R_A0 by simp]; exact hsubShared
    · intro ms hrel
      unfold isValidMappedRead
      simp only [show (0 : BitVec 8) ≠ 1 from by decide, ↓reduceIte]
      have hb' := bytesInMemory_to_target hrel
        (show bytesInMemoryHOL (BitVec.ofNat 64 bootstrapAnchorPc)
          (riscvEnc (.inst (.mem .load R_A0 (.addr R_A0 0)))) st1.mem st1.memDomain from hcLoad)
      rw [hok1.memDomain_eq] at hb'
      change bytesInMemoryHOL (BitVec.ofNat 64 bootstrapAnchorPc)
        (riscvConfig.encode (.inst (.mem .load R_A0 (.addr R_A0 0))))
        (riscvTarget.getByte ms) (mkSubmission decls K).machineConfig.progAddresses
      rwa [riscvConfig_encode]
    · rw [ha0_1, show st.regs R_A0 + 0 = st.regs R_A0 by simp, holWordToBytes_eq_panWordToBytes]; exact hcall
  exact AsmRun.transHalt hcallRun hmmio

/-- Execute `mmioStubs` at `bootstrapAnchorPc + 8` (`mappedWrite`, 8B) on `.ret` (≤ 5 steps). -/
theorem exec_mmioWriteW_ret {σ : Type} (decls : List (DeclHOL 64)) (K : NatE)
    (st : AsmState 64) (io newFfi : HolFfiState σ) (newBytes : List (BitVec 8))
    (curPc : Nat)
    (hok : AsmOkBase (mkSubmission decls K) st)
    (hpc : st.pc = BitVec.ofNat 64 curPc)
    (hcodeCall : CodeAt st.mem st.memDomain curPc (emitCall curPc (bootstrapAnchorPc + 8)))
    (hcodeStub : CodeAt st.mem st.memDomain bootstrapAnchorPc mmioStubs)
    (hrange : PcExecRange curPc 8)
    (hcur4 : curPc % 4 = 0)
    (hoffOk : asmJumpOffsetOkExact riscvConfig
      (BitVec.ofNat 64 (bootstrapAnchorPc + 8) - BitVec.ofNat 64 curPc) = true)
    (hshared : sharedDomain (st.regs R_A0))
    (hcall : callFFIHOL io (.sharedMem .mappedWrite) [0]
      (panWordToBytesHOL (st.regs R_A1) false ++ panWordToBytesHOL (st.regs R_A0) false) =
      .ret newFfi newBytes) :
    ∃ ra' : BitVec 64,
      AsmRun (mkSubmission decls K) st io 5
        (updPc (BitVec.ofNat 64 (curPc + 8)) (updReg R_RA ra' st)) newFfi := by
  obtain ⟨retPc, hretEq, hcallRun, hretStep⟩ := exec_emitCall decls K st io curPc (bootstrapAnchorPc + 8)
    hok hpc hcodeCall hrange hoffOk
  let st1 := updPc (BitVec.ofNat 64 (bootstrapAnchorPc + 8)) (updReg R_RA (BitVec.ofNat 64 retPc) st)
  have hok1 : AsmOkBase (mkSubmission decls K) st1 :=
    ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩
  have ha0_1 : st1.regs R_A0 = st.regs R_A0 := by simp [st1, updPc, updReg, R_A0, R_RA]
  have ha1_1 : st1.regs R_A1 = st.regs R_A1 := by simp [st1, updPc, updReg, R_A1, R_RA]
  obtain ⟨halignAd, hsubShared⟩ := sharedDomain_implies_aligned_and_sub (st.regs R_A0) hshared
  unfold mmioStubs at hcodeStub
  obtain ⟨_, hcR1⟩ := codeAt_cons.mp hcodeStub
  obtain ⟨_, hcR2⟩ := codeAt_cons.mp hcR1
  obtain ⟨hcStore, hcR3⟩ := codeAt_cons.mp hcR2
  obtain ⟨hcRet, _⟩ := codeAt_cons.mp hcR3
  have hstub8 : bootstrapAnchorPc + instBytes (.inst (.mem .load R_A0 (.addr R_A0 0))) +
      instBytes (.jumpReg R_RA) = bootstrapAnchorPc + 8 := by
    have h1 : instBytes (.inst (.mem .load R_A0 (.addr R_A0 0))) = 4 := by decide
    have h2 : instBytes (.jumpReg R_RA) = 4 := by decide
    omega
  have hstub12 : bootstrapAnchorPc + instBytes (.inst (.mem .load R_A0 (.addr R_A0 0))) +
      instBytes (.jumpReg R_RA) + instBytes (.inst (.mem .store R_A1 (.addr R_A0 0))) =
      bootstrapAnchorPc + 12 := by
    have h1 : instBytes (.inst (.mem .load R_A0 (.addr R_A0 0))) = 4 := by decide
    have h2 : instBytes (.jumpReg R_RA) = 4 := by decide
    have h3 : instBytes (.inst (.mem .store R_A1 (.addr R_A0 0))) = 4 := by decide
    omega
  have hmmio : AsmRun (mkSubmission decls K) st1 io 1
      (updPc (BitVec.ofNat 64 (bootstrapAnchorPc + 12)) st1) newFfi := by
    apply AsmRun.mmioWrite_ret (mkSubmission decls K) st1 io 3 0 R_A0 0 R_A1
      (BitVec.ofNat 64 (bootstrapAnchorPc + 12)) newFfi newBytes
    · rw [mkSubmission_ffiEntryPcs]; simp only [st1, updPc, List.mem_cons, List.not_mem_nil, or_false]; right; right; right; left; decide
    · rw [mkSubmission_haltPc]; simp [st1, updPc]; decide
    · rw [mkSubmission_ccachePc]; simp [st1, updPc]; decide
    · exact mkSubmission_findIndex_mmioWriteW decls K
    · rfl
    · exact mkSubmission_mmioInfo_3 decls K
    · decide
    · decide
    · exact holAligned_2_of_mod4 (bootstrapAnchorPc + 12) (by decide) (by decide)
    · simp [ha0_1, halignAd]
    · show submissionSharedDomain (st1.regs R_A0 + 0)
      rw [ha0_1, show st.regs R_A0 + 0 = st.regs R_A0 by simp]; exact hsubShared
    · intro ms hrel
      unfold isValidMappedWrite
      simp only [show (0 : BitVec 8) ≠ 1 from by decide, ↓reduceIte]
      rw [hstub8] at hcStore
      have hb' := bytesInMemory_to_target hrel
        (show bytesInMemoryHOL (BitVec.ofNat 64 (bootstrapAnchorPc + 8))
          (riscvEnc (.inst (.mem .store R_A1 (.addr R_A0 0)))) st1.mem st1.memDomain from hcStore)
      rw [hok1.memDomain_eq] at hb'
      change bytesInMemoryHOL (BitVec.ofNat 64 (bootstrapAnchorPc + 8))
        (riscvConfig.encode (.inst (.mem .store R_A1 (.addr R_A0 0))))
        (riscvTarget.getByte ms) (mkSubmission decls K).machineConfig.progAddresses
      rwa [riscvConfig_encode]
    · rw [ha0_1, ha1_1, show st.regs R_A0 + 0 = st.regs R_A0 by simp, holWordToBytes_eq_panWordToBytes, holWordToBytes_eq_panWordToBytes]; exact hcall
  let st2 := updPc (BitVec.ofNat 64 (bootstrapAnchorPc + 12)) st1
  have hok2 : AsmOkBase (mkSubmission decls K) st2 :=
    ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩
  have hdisjRet : ffiEntryPcsDisjoint (mkSubmission decls K).machineConfig st2 4 :=
    mmioRet_disjoint decls K st2 12 (Or.inr (Or.inl rfl)) rfl
  have hra2 : st2.regs R_RA = BitVec.ofNat 64 retPc := by simp [st2, st1, updPc, updReg]
  have hretPc_lt : retPc < 2 ^ 64 := by
    have h1 : bootstrapAnchorPc = 0x80000200 := rfl
    have h2 : initialPc = 0x80000000 := rfl
    have h3 : codeSizeLimit = 0x08000000 := rfl
    have h4 : ffiOffset < 100 := by decide
    rcases hrange with ⟨_, b⟩ | ⟨_, b⟩ <;> rcases hretEq with rfl | rfl <;> omega
  have hretPc_4 : retPc % 4 = 0 := by rcases hretEq with rfl | rfl <;> omega
  have hjmpRet : AsmRun (mkSubmission decls K) st2 newFfi 1
      (updPc (BitVec.ofNat 64 retPc) st2) newFfi := by
    have hsteps : instSteps (.jumpReg R_RA) = 1 := rfl
    rw [← hsteps]
    apply AsmRun.step_eq (mkSubmission decls K) st2 _ newFfi (.jumpReg R_RA)
      hok2.memDomain_eq.symm hdisjRet
      (by rw [hstub12] at hcRet; exact hcRet)
      hok2.lr_eq hok2.be_eq hok2.align_eq
      (by
        simp only [asmUpd, readReg, hok2.align_eq, hra2,
          holAligned_2_of_mod4 retPc hretPc_4 hretPc_lt, assertState, Bool.not_true, Bool.false_or]
        rw [← hok2.align_eq])
      (by simp [updPc, hok2.not_failed])
      (by decide)
  let st3 := updPc (BitVec.ofNat 64 retPc) st2
  have hok3 : AsmOkBase (mkSubmission decls K) st3 :=
    ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩
  have hretFin := hretStep st3 newFfi hok3 rfl hcodeCall
  refine ⟨BitVec.ofNat 64 retPc, ?_⟩
  exact AsmRun.trans (AsmRun.trans (AsmRun.trans hcallRun hmmio) hjmpRet) hretFin

/-- Execute `mmioStubs` at `bootstrapAnchorPc + 16` (`mappedWrite`, 1B) on `.ret` (≤ 5 steps). -/
theorem exec_mmioWrite8_ret {σ : Type} (decls : List (DeclHOL 64)) (K : NatE)
    (st : AsmState 64) (io newFfi : HolFfiState σ) (newBytes : List (BitVec 8))
    (curPc : Nat)
    (hok : AsmOkBase (mkSubmission decls K) st)
    (hpc : st.pc = BitVec.ofNat 64 curPc)
    (hcodeCall : CodeAt st.mem st.memDomain curPc (emitCall curPc (bootstrapAnchorPc + 16)))
    (hcodeStub : CodeAt st.mem st.memDomain bootstrapAnchorPc mmioStubs)
    (hrange : PcExecRange curPc 8)
    (hcur4 : curPc % 4 = 0)
    (hoffOk : asmJumpOffsetOkExact riscvConfig
      (BitVec.ofNat 64 (bootstrapAnchorPc + 16) - BitVec.ofNat 64 curPc) = true)
    (hshared : sharedDomain (panByteAlignHOL (st.regs R_A0)))
    (hcall : callFFIHOL io (.sharedMem .mappedWrite) [1]
      ((panWordToBytesHOL (st.regs R_A1) false).take 1 ++ panWordToBytesHOL (st.regs R_A0) false) =
      .ret newFfi newBytes) :
    ∃ ra' : BitVec 64,
      AsmRun (mkSubmission decls K) st io 5
        (updPc (BitVec.ofNat 64 (curPc + 8)) (updReg R_RA ra' st)) newFfi := by
  obtain ⟨retPc, hretEq, hcallRun, hretStep⟩ := exec_emitCall decls K st io curPc (bootstrapAnchorPc + 16)
    hok hpc hcodeCall hrange hoffOk
  let st1 := updPc (BitVec.ofNat 64 (bootstrapAnchorPc + 16)) (updReg R_RA (BitVec.ofNat 64 retPc) st)
  have hok1 : AsmOkBase (mkSubmission decls K) st1 :=
    ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩
  have ha0_1 : st1.regs R_A0 = st.regs R_A0 := by simp [st1, updPc, updReg, R_A0, R_RA]
  have ha1_1 : st1.regs R_A1 = st.regs R_A1 := by simp [st1, updPc, updReg, R_A1, R_RA]
  have hsubShared := sharedDomain_byteAlign_implies_sub (st.regs R_A0) hshared
  unfold mmioStubs at hcodeStub
  obtain ⟨_, hcR1⟩ := codeAt_cons.mp hcodeStub
  obtain ⟨_, hcR2⟩ := codeAt_cons.mp hcR1
  obtain ⟨_, hcR3⟩ := codeAt_cons.mp hcR2
  obtain ⟨_, hcR4⟩ := codeAt_cons.mp hcR3
  obtain ⟨hcStore8, hcR5⟩ := codeAt_cons.mp hcR4
  obtain ⟨hcRet, _⟩ := codeAt_cons.mp hcR5
  have hstub16 : bootstrapAnchorPc + instBytes (.inst (.mem .load R_A0 (.addr R_A0 0))) +
      instBytes (.jumpReg R_RA) + instBytes (.inst (.mem .store R_A1 (.addr R_A0 0))) +
      instBytes (.jumpReg R_RA) = bootstrapAnchorPc + 16 := by
    have h1 : instBytes (.inst (.mem .load R_A0 (.addr R_A0 0))) = 4 := by decide
    have h2 : instBytes (.jumpReg R_RA) = 4 := by decide
    have h3 : instBytes (.inst (.mem .store R_A1 (.addr R_A0 0))) = 4 := by decide
    omega
  have hstub20 : bootstrapAnchorPc + instBytes (.inst (.mem .load R_A0 (.addr R_A0 0))) +
      instBytes (.jumpReg R_RA) + instBytes (.inst (.mem .store R_A1 (.addr R_A0 0))) +
      instBytes (.jumpReg R_RA) + instBytes (.inst (.mem .store8 R_A1 (.addr R_A0 0))) =
      bootstrapAnchorPc + 20 := by
    have h1 : instBytes (.inst (.mem .load R_A0 (.addr R_A0 0))) = 4 := by decide
    have h2 : instBytes (.jumpReg R_RA) = 4 := by decide
    have h3 : instBytes (.inst (.mem .store R_A1 (.addr R_A0 0))) = 4 := by decide
    have h4 : instBytes (.inst (.mem .store8 R_A1 (.addr R_A0 0))) = 4 := by decide
    omega
  have hmmio : AsmRun (mkSubmission decls K) st1 io 1
      (updPc (BitVec.ofNat 64 (bootstrapAnchorPc + 20)) st1) newFfi := by
    apply AsmRun.mmioWrite_ret (mkSubmission decls K) st1 io 4 1 R_A0 0 R_A1
      (BitVec.ofNat 64 (bootstrapAnchorPc + 20)) newFfi newBytes
    · rw [mkSubmission_ffiEntryPcs]; simp only [st1, updPc, List.mem_cons, List.not_mem_nil, or_false]; right; right; right; right; decide
    · rw [mkSubmission_haltPc]; simp [st1, updPc]; decide
    · rw [mkSubmission_ccachePc]; simp [st1, updPc]; decide
    · exact mkSubmission_findIndex_mmioWrite8 decls K
    · rfl
    · exact mkSubmission_mmioInfo_4 decls K
    · decide
    · decide
    · exact holAligned_2_of_mod4 (bootstrapAnchorPc + 20) (by decide) (by decide)
    · simp
    · show submissionSharedDomain (st1.regs R_A0 + 0)
      rw [ha0_1, show st.regs R_A0 + 0 = st.regs R_A0 by simp]; exact hsubShared
    · intro ms hrel
      unfold isValidMappedWrite
      simp only [↓reduceIte]
      rw [hstub16] at hcStore8
      have hb' := bytesInMemory_to_target hrel
        (show bytesInMemoryHOL (BitVec.ofNat 64 (bootstrapAnchorPc + 16))
          (riscvEnc (.inst (.mem .store8 R_A1 (.addr R_A0 0)))) st1.mem st1.memDomain from hcStore8)
      rw [hok1.memDomain_eq] at hb'
      change bytesInMemoryHOL (BitVec.ofNat 64 (bootstrapAnchorPc + 16))
        (riscvConfig.encode (.inst (.mem .store8 R_A1 (.addr R_A0 0))))
        (riscvTarget.getByte ms) (mkSubmission decls K).machineConfig.progAddresses
      rwa [riscvConfig_encode]
    · simp only [ha0_1, ha1_1, show st.regs R_A0 + 0 = st.regs R_A0 by simp,
        show (1 : BitVec 8) ≠ 0 from by decide, ↓reduceIte,
        show (1 : BitVec 8).toNat = 1 by decide,
        holWordToBytes_eq_panWordToBytes, holWordToBytesAux1_eq_take1]
      exact hcall
  let st2 := updPc (BitVec.ofNat 64 (bootstrapAnchorPc + 20)) st1
  have hok2 : AsmOkBase (mkSubmission decls K) st2 :=
    ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩
  have hdisjRet : ffiEntryPcsDisjoint (mkSubmission decls K).machineConfig st2 4 :=
    mmioRet_disjoint decls K st2 20 (Or.inr (Or.inr rfl)) rfl
  have hra2 : st2.regs R_RA = BitVec.ofNat 64 retPc := by simp [st2, st1, updPc, updReg]
  have hretPc_lt : retPc < 2 ^ 64 := by
    have h1 : bootstrapAnchorPc = 0x80000200 := rfl
    have h2 : initialPc = 0x80000000 := rfl
    have h3 : codeSizeLimit = 0x08000000 := rfl
    have h4 : ffiOffset < 100 := by decide
    rcases hrange with ⟨_, b⟩ | ⟨_, b⟩ <;> rcases hretEq with rfl | rfl <;> omega
  have hretPc_4 : retPc % 4 = 0 := by rcases hretEq with rfl | rfl <;> omega
  have hjmpRet : AsmRun (mkSubmission decls K) st2 newFfi 1
      (updPc (BitVec.ofNat 64 retPc) st2) newFfi := by
    have hsteps : instSteps (.jumpReg R_RA) = 1 := rfl
    rw [← hsteps]
    apply AsmRun.step_eq (mkSubmission decls K) st2 _ newFfi (.jumpReg R_RA)
      hok2.memDomain_eq.symm hdisjRet
      (by rw [hstub20] at hcRet; exact hcRet)
      hok2.lr_eq hok2.be_eq hok2.align_eq
      (by
        simp only [asmUpd, readReg, hok2.align_eq, hra2,
          holAligned_2_of_mod4 retPc hretPc_4 hretPc_lt, assertState, Bool.not_true, Bool.false_or]
        rw [← hok2.align_eq])
      (by simp [updPc, hok2.not_failed])
      (by decide)
  let st3 := updPc (BitVec.ofNat 64 retPc) st2
  have hok3 : AsmOkBase (mkSubmission decls K) st3 :=
    ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩
  have hretFin := hretStep st3 newFfi hok3 rfl hcodeCall
  refine ⟨BitVec.ofNat 64 retPc, ?_⟩
  exact AsmRun.trans (AsmRun.trans (AsmRun.trans hcallRun hmmio) hjmpRet) hretFin

/-- Execute `mmioStubs` at `bootstrapAnchorPc + 8` (`mappedWrite`, 8B) on `.final event` (≤ 3 steps). -/
theorem exec_mmioWriteW_final {σ : Type} (decls : List (DeclHOL 64)) (K : NatE)
    (st : AsmState 64) (io : HolFfiState σ) (event : HolFinalEvent) (curPc : Nat)
    (hok : AsmOkBase (mkSubmission decls K) st)
    (hpc : st.pc = BitVec.ofNat 64 curPc)
    (hcodeCall : CodeAt st.mem st.memDomain curPc (emitCall curPc (bootstrapAnchorPc + 8)))
    (hcodeStub : CodeAt st.mem st.memDomain bootstrapAnchorPc mmioStubs)
    (hrange : PcExecRange curPc 8)
    (hoffOk : asmJumpOffsetOkExact riscvConfig
      (BitVec.ofNat 64 (bootstrapAnchorPc + 8) - BitVec.ofNat 64 curPc) = true)
    (hshared : sharedDomain (st.regs R_A0))
    (hcall : callFFIHOL io (.sharedMem .mappedWrite) [0]
      (panWordToBytesHOL (st.regs R_A1) false ++ panWordToBytesHOL (st.regs R_A0) false) =
      .final event) :
    AsmHalt (mkSubmission decls K) st io 3 (.ffiOutcome event) io := by
  obtain ⟨retPc, _, hcallRun, _⟩ := exec_emitCall decls K st io curPc (bootstrapAnchorPc + 8)
    hok hpc hcodeCall hrange hoffOk
  let st1 := updPc (BitVec.ofNat 64 (bootstrapAnchorPc + 8)) (updReg R_RA (BitVec.ofNat 64 retPc) st)
  have hok1 : AsmOkBase (mkSubmission decls K) st1 :=
    ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩
  have ha0_1 : st1.regs R_A0 = st.regs R_A0 := by simp [st1, updPc, updReg, R_A0, R_RA]
  have ha1_1 : st1.regs R_A1 = st.regs R_A1 := by simp [st1, updPc, updReg, R_A1, R_RA]
  obtain ⟨halignAd, hsubShared⟩ := sharedDomain_implies_aligned_and_sub (st.regs R_A0) hshared
  unfold mmioStubs at hcodeStub
  obtain ⟨_, hcR1⟩ := codeAt_cons.mp hcodeStub
  obtain ⟨_, hcR2⟩ := codeAt_cons.mp hcR1
  obtain ⟨hcStore, _⟩ := codeAt_cons.mp hcR2
  have hstub8 : bootstrapAnchorPc + instBytes (.inst (.mem .load R_A0 (.addr R_A0 0))) +
      instBytes (.jumpReg R_RA) = bootstrapAnchorPc + 8 := by
    have h1 : instBytes (.inst (.mem .load R_A0 (.addr R_A0 0))) = 4 := by decide
    have h2 : instBytes (.jumpReg R_RA) = 4 := by decide
    omega
  have hmmio : AsmHalt (mkSubmission decls K) st1 io 1 (.ffiOutcome event) io := by
    apply AsmHalt.mmioWrite_final (mkSubmission decls K) st1 io 3 0 R_A0 0 R_A1
      (BitVec.ofNat 64 (bootstrapAnchorPc + 12)) event
    · rw [mkSubmission_ffiEntryPcs]; simp only [st1, updPc, List.mem_cons, List.not_mem_nil, or_false]; right; right; right; left; decide
    · rw [mkSubmission_haltPc]; simp [st1, updPc]; decide
    · rw [mkSubmission_ccachePc]; simp [st1, updPc]; decide
    · exact mkSubmission_findIndex_mmioWriteW decls K
    · rfl
    · exact mkSubmission_mmioInfo_3 decls K
    · decide
    · decide
    · simp [ha0_1, halignAd]
    · show submissionSharedDomain (st1.regs R_A0 + 0)
      rw [ha0_1, show st.regs R_A0 + 0 = st.regs R_A0 by simp]; exact hsubShared
    · intro ms hrel
      unfold isValidMappedWrite
      simp only [show (0 : BitVec 8) ≠ 1 from by decide, ↓reduceIte]
      rw [hstub8] at hcStore
      have hb' := bytesInMemory_to_target hrel
        (show bytesInMemoryHOL (BitVec.ofNat 64 (bootstrapAnchorPc + 8))
          (riscvEnc (.inst (.mem .store R_A1 (.addr R_A0 0)))) st1.mem st1.memDomain from hcStore)
      rw [hok1.memDomain_eq] at hb'
      change bytesInMemoryHOL (BitVec.ofNat 64 (bootstrapAnchorPc + 8))
        (riscvConfig.encode (.inst (.mem .store R_A1 (.addr R_A0 0))))
        (riscvTarget.getByte ms) (mkSubmission decls K).machineConfig.progAddresses
      rwa [riscvConfig_encode]
    · rw [ha0_1, ha1_1, show st.regs R_A0 + 0 = st.regs R_A0 by simp, holWordToBytes_eq_panWordToBytes, holWordToBytes_eq_panWordToBytes]; exact hcall
  exact AsmRun.transHalt hcallRun hmmio

/-- Execute `mmioStubs` at `bootstrapAnchorPc + 16` (`mappedWrite`, 1B) on `.final event` (≤ 3 steps). -/
theorem exec_mmioWrite8_final {σ : Type} (decls : List (DeclHOL 64)) (K : NatE)
    (st : AsmState 64) (io : HolFfiState σ) (event : HolFinalEvent) (curPc : Nat)
    (hok : AsmOkBase (mkSubmission decls K) st)
    (hpc : st.pc = BitVec.ofNat 64 curPc)
    (hcodeCall : CodeAt st.mem st.memDomain curPc (emitCall curPc (bootstrapAnchorPc + 16)))
    (hcodeStub : CodeAt st.mem st.memDomain bootstrapAnchorPc mmioStubs)
    (hrange : PcExecRange curPc 8)
    (hoffOk : asmJumpOffsetOkExact riscvConfig
      (BitVec.ofNat 64 (bootstrapAnchorPc + 16) - BitVec.ofNat 64 curPc) = true)
    (hshared : sharedDomain (panByteAlignHOL (st.regs R_A0)))
    (hcall : callFFIHOL io (.sharedMem .mappedWrite) [1]
      ((panWordToBytesHOL (st.regs R_A1) false).take 1 ++ panWordToBytesHOL (st.regs R_A0) false) =
      .final event) :
    AsmHalt (mkSubmission decls K) st io 3 (.ffiOutcome event) io := by
  obtain ⟨retPc, _, hcallRun, _⟩ := exec_emitCall decls K st io curPc (bootstrapAnchorPc + 16)
    hok hpc hcodeCall hrange hoffOk
  let st1 := updPc (BitVec.ofNat 64 (bootstrapAnchorPc + 16)) (updReg R_RA (BitVec.ofNat 64 retPc) st)
  have hok1 : AsmOkBase (mkSubmission decls K) st1 :=
    ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩
  have ha0_1 : st1.regs R_A0 = st.regs R_A0 := by simp [st1, updPc, updReg, R_A0, R_RA]
  have ha1_1 : st1.regs R_A1 = st.regs R_A1 := by simp [st1, updPc, updReg, R_A1, R_RA]
  have hsubShared := sharedDomain_byteAlign_implies_sub (st.regs R_A0) hshared
  unfold mmioStubs at hcodeStub
  obtain ⟨_, hcR1⟩ := codeAt_cons.mp hcodeStub
  obtain ⟨_, hcR2⟩ := codeAt_cons.mp hcR1
  obtain ⟨_, hcR3⟩ := codeAt_cons.mp hcR2
  obtain ⟨_, hcR4⟩ := codeAt_cons.mp hcR3
  obtain ⟨hcStore8, _⟩ := codeAt_cons.mp hcR4
  have hstub16 : bootstrapAnchorPc + instBytes (.inst (.mem .load R_A0 (.addr R_A0 0))) +
      instBytes (.jumpReg R_RA) + instBytes (.inst (.mem .store R_A1 (.addr R_A0 0))) +
      instBytes (.jumpReg R_RA) = bootstrapAnchorPc + 16 := by
    have h1 : instBytes (.inst (.mem .load R_A0 (.addr R_A0 0))) = 4 := by decide
    have h2 : instBytes (.jumpReg R_RA) = 4 := by decide
    have h3 : instBytes (.inst (.mem .store R_A1 (.addr R_A0 0))) = 4 := by decide
    omega
  have hmmio : AsmHalt (mkSubmission decls K) st1 io 1 (.ffiOutcome event) io := by
    apply AsmHalt.mmioWrite_final (mkSubmission decls K) st1 io 4 1 R_A0 0 R_A1
      (BitVec.ofNat 64 (bootstrapAnchorPc + 20)) event
    · rw [mkSubmission_ffiEntryPcs]; simp only [st1, updPc, List.mem_cons, List.not_mem_nil, or_false]; right; right; right; right; decide
    · rw [mkSubmission_haltPc]; simp [st1, updPc]; decide
    · rw [mkSubmission_ccachePc]; simp [st1, updPc]; decide
    · exact mkSubmission_findIndex_mmioWrite8 decls K
    · rfl
    · exact mkSubmission_mmioInfo_4 decls K
    · decide
    · decide
    · simp
    · show submissionSharedDomain (st1.regs R_A0 + 0)
      rw [ha0_1, show st.regs R_A0 + 0 = st.regs R_A0 by simp]; exact hsubShared
    · intro ms hrel
      unfold isValidMappedWrite
      simp only [↓reduceIte]
      rw [hstub16] at hcStore8
      have hb' := bytesInMemory_to_target hrel
        (show bytesInMemoryHOL (BitVec.ofNat 64 (bootstrapAnchorPc + 16))
          (riscvEnc (.inst (.mem .store8 R_A1 (.addr R_A0 0)))) st1.mem st1.memDomain from hcStore8)
      rw [hok1.memDomain_eq] at hb'
      change bytesInMemoryHOL (BitVec.ofNat 64 (bootstrapAnchorPc + 16))
        (riscvConfig.encode (.inst (.mem .store8 R_A1 (.addr R_A0 0))))
        (riscvTarget.getByte ms) (mkSubmission decls K).machineConfig.progAddresses
      rwa [riscvConfig_encode]
    · simp only [ha0_1, ha1_1, show st.regs R_A0 + 0 = st.regs R_A0 by simp,
        show (1 : BitVec 8) ≠ 0 from by decide, ↓reduceIte,
        show (1 : BitVec 8).toNat = 1 by decide,
        holWordToBytes_eq_panWordToBytes, holWordToBytesAux1_eq_take1]
      exact hcall
  exact AsmRun.transHalt hcallRun hmmio

/-- Terminal `extCall` (`halt` or `trap`) via `emitCall curPc targetPc`: halts in ≤ 3 steps. -/
theorem exec_extCall_final {σ : Type} (decls : List (DeclHOL 64)) (K : NatE)
    [DecidablePred ordinaryDomain]
    (hadm : (mkSubmission decls K).Admitted)
    (panMem : BitVec 64 → HolWordLab 64)
    (st : AsmState 64) (io : HolFfiState σ)
    (curPc : Nat) (name : MlS) (bytes1 bytes2 : List (BitVec 8)) (event : HolFinalEvent)
    (hok : AsmOkBase (mkSubmission decls K) st)
    (hpc : st.pc = BitVec.ofNat 64 curPc)
    (hmem : OrdinaryMemRel panMem st.mem)
    (hname : name = ofString "halt" ∨ name = ofString "trap")
    (targetPc : Nat)
    (htarget : targetPc = if name = ofString "halt" then bootstrapAnchorPc - 3 * ffiOffset
                          else bootstrapAnchorPc - 4 * ffiOffset)
    (hcodeCall : CodeAt st.mem st.memDomain curPc (emitCall curPc targetPc))
    (hrange : PcExecRange curPc 8)
    (hoffOk : asmJumpOffsetOkExact riscvConfig
      (BitVec.ofNat 64 targetPc - BitVec.ofNat 64 curPc) = true)
    (hread1 : readBytearrayWordHOL (byteWidth := 8) (st.regs R_A0) (st.regs R_A1).toNat
      (panMemLoadByteWord8HOL panMem ordinaryDomain false) = some bytes1)
    (hread2 : readBytearrayWordHOL (byteWidth := 8) (st.regs R_A2) (st.regs R_A3).toNat
      (panMemLoadByteWord8HOL panMem ordinaryDomain false) = some bytes2)
    (hcall : callFFIHOL io (.extCall name) bytes1 bytes2 = .final event) :
    AsmHalt (mkSubmission decls K) st io 3 (.ffiOutcome event) io := by
  obtain ⟨retPc, _, hcallRun, _⟩ := exec_emitCall decls K st io curPc targetPc
    hok hpc hcodeCall hrange hoffOk
  let st1 := updPc (BitVec.ofNat 64 targetPc) (updReg R_RA (BitVec.ofNat 64 retPc) st)
  have hok1 : AsmOkBase (mkSubmission decls K) st1 :=
    ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩
  have hreads : ∀ ms, targetStateRel riscvTarget st1 ms →
      readFfiBytearraysHOL (mkSubmission decls K).machineConfig ms = (some bytes1, some bytes2) := by
    intro ms hrel
    unfold readFfiBytearraysHOL
    have hr1 : readFfiBytearrayHOL (mkSubmission decls K).machineConfig R_A0 R_A1 ms = some bytes1 :=
      readFfiBytearray_of_ordinaryMem hadm hok1 hrel hmem (by decide) (by decide)
        (by simpa [st1, updPc, updReg, R_A0, R_A1, R_RA] using hread1)
    have hr2 : readFfiBytearrayHOL (mkSubmission decls K).machineConfig R_A2 R_A3 ms = some bytes2 :=
      readFfiBytearray_of_ordinaryMem hadm hok1 hrel hmem (by decide) (by decide)
        (by simpa [st1, updPc, updReg, R_A2, R_A3, R_RA] using hread2)
    exact Prod.ext hr1 hr2
  rcases hname with rfl | rfl
  · simp only [↓reduceIte] at htarget
    subst htarget
    have hext : AsmHalt (mkSubmission decls K) st1 io 1 (.ffiOutcome event) io :=
      AsmHalt.extCall_final (mkSubmission decls K) st1 io 0 (ofString "halt") bytes1 bytes2 event
        (by rw [mkSubmission_ffiEntryPcs]; simp only [st1, updPc, List.mem_cons, List.not_mem_nil, or_false]; left; decide)
        (by rw [mkSubmission_haltPc]; simp [st1, updPc]; decide)
        (by rw [mkSubmission_ccachePc]; simp [st1, updPc]; decide)
        (mkSubmission_findIndex_halt decls K) rfl rfl hreads hcall
    exact AsmRun.transHalt hcallRun hext
  · have hne : ofString "trap" ≠ ofString "halt" := by decide
    simp only [hne, ↓reduceIte] at htarget
    subst htarget
    have hext : AsmHalt (mkSubmission decls K) st1 io 1 (.ffiOutcome event) io :=
      AsmHalt.extCall_final (mkSubmission decls K) st1 io 1 (ofString "trap") bytes1 bytes2 event
        (by rw [mkSubmission_ffiEntryPcs]; simp only [st1, updPc, List.mem_cons, List.not_mem_nil, or_false]; right; left; decide)
        (by rw [mkSubmission_haltPc]; simp [st1, updPc]; decide)
        (by rw [mkSubmission_ccachePc]; simp [st1, updPc]; decide)
        (mkSubmission_findIndex_trap decls K) rfl rfl hreads hcall
    exact AsmRun.transHalt hcallRun hext

end InitECandidate.Solver.PanDirect
