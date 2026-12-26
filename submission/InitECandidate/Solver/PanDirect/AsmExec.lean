import InitE.SubmissionModel
import InitECandidate.Solver.EncoderBound

/-!
# Abstract Assembly Execution Engine over `evaluateTargetHOL`

Provides step-bounded execution judgments `AsmRun` and `AsmHalt` over `AsmState 64`
backed directly by `evaluateTargetHOL` and `EncoderBound.step_evaluator_le_length`.
Once these primitives are proved, the entire direct compiler proof works purely at
the `AsmState 64` level without touching `riscv_state` or `riscvNext`.
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.RiscV.L3
open Flapjack.Compiler.Encoders.Asm
open Flapjack.Compiler.Encoders.AsmSem
open Flapjack.Compiler.Encoders.AsmProps
open Flapjack.Compiler.Encoders.RiscV.Target
open Flapjack.Compiler.Backend.LabToTarget
open Flapjack.Compiler.Backend.Semantics.TargetProps
open Flapjack.RiscV.TargetProof
open InitECandidate.Solver.EncoderBound

set_option autoImplicit false

/-- Exact RISC-V instruction step count of a `HolAsm 64` instruction (`1..6`). -/
def instSteps (i : HolAsm 64) : Nat := (riscvAst i).length

/-- Byte length of an encoded `HolAsm 64` instruction (`4 * instSteps i`). -/
def instBytes (i : HolAsm 64) : Nat := (riscvEnc i).length

theorem instBytes_eq_four_mul (i : HolAsm 64) :
    instBytes i = 4 * instSteps i := by
  simpa [instBytes, instSteps] using riscvEnc_length_eq i

/-- Total byte length of a list of `HolAsm 64` instructions. -/
def progBytesLen (prog : List (HolAsm 64)) : Nat :=
  (prog.flatMap riscvEnc).length

theorem progBytesLen_nil : progBytesLen [] = 0 := rfl

theorem progBytesLen_cons (i : HolAsm 64) (rest : List (HolAsm 64)) :
    progBytesLen (i :: rest) = instBytes i + progBytesLen rest := by
  simp [progBytesLen, instBytes]

theorem progBytesLen_append (p1 p2 : List (HolAsm 64)) :
    progBytesLen (p1 ++ p2) = progBytesLen p1 + progBytesLen p2 := by
  simp [progBytesLen, List.flatMap_append]

/-- For a `Submission`, `shiftInterfer l s.machineConfig = s.machineConfig` because
`nextInterfer` ignores the step counter. -/
theorem submission_shiftInterfer (s : Submission) (l : Nat) :
    shiftInterfer l s.machineConfig = s.machineConfig := by
  unfold shiftInterfer Submission.machineConfig challengeMachineConfig
  have h : holShiftSeq l (fun (_ : Nat) (st : riscv_state) => st) = fun _ st => st := by
    funext _ _; rfl
  simp [h]

/-- For a `Submission`, shifting `ffiInterfer` leaves `s.machineConfig` unchanged because
`machineFfiInterference` ignores the step counter. -/
theorem submission_shiftFfiInterfer (s : Submission) :
    { s.machineConfig with ffiInterfer := holShiftSeq 1 s.machineConfig.ffiInterfer } =
      s.machineConfig := by
  unfold Submission.machineConfig challengeMachineConfig
  have h : holShiftSeq 1 (machineFfiInterference s.names
      (machineMmioInfo (BitVec.ofNat 64 s.anchorPc) s.first s.extra)) =
      machineFfiInterference s.names
        (machineMmioInfo (BitVec.ofNat 64 s.anchorPc) s.first s.extra) := by
    funext _ _; rfl
  simp [h]

/-- Multi-step execution of `evaluateTargetHOL` from `AsmState 64` `st` with FFI state `io`
to `(st', io')` within at most `budget` evaluator steps, universally quantified over any
concrete `riscv_state` related to `st`. -/
def AsmRun {σ : Type} (sub : Submission) (st : AsmState 64) (io : HolFfiState σ)
    (budget : Nat) (st' : AsmState 64) (io' : HolFfiState σ) : Prop :=
  ∀ ms, targetStateRel riscvTarget st ms →
    ∃ l ms', l ≤ budget ∧
      (∀ k, evaluateTargetHOL sub.machineConfig io (k + l) ms =
        evaluateTargetHOL sub.machineConfig io' k ms') ∧
      targetStateRel riscvTarget st' ms'

/-- Halting execution of `evaluateTargetHOL` from `(st, io)` to `.halt o` with final FFI `io'`
within at most `budget` evaluator steps. -/
def AsmHalt {σ : Type} (sub : Submission) (st : AsmState 64) (io : HolFfiState σ)
    (budget : Nat) (o : HolOutcome) (io' : HolFfiState σ) : Prop :=
  ∀ ms, targetStateRel riscvTarget st ms →
    ∃ l ms', l ≤ budget ∧
      evaluateTargetHOL sub.machineConfig io l ms = (.halt o, ms', io')

theorem AsmRun.refl {σ : Type} (sub : Submission) (st : AsmState 64) (io : HolFfiState σ) :
    AsmRun sub st io 0 st io := by
  intro ms hrel
  exact ⟨0, ms, Nat.le_refl 0, fun _ => rfl, hrel⟩

theorem AsmRun.weaken {σ : Type} {sub : Submission} {st st' : AsmState 64}
    {io io' : HolFfiState σ} {b1 b2 : Nat}
    (h : AsmRun sub st io b1 st' io') (hle : b1 ≤ b2) :
    AsmRun sub st io b2 st' io' := by
  intro ms hrel
  obtain ⟨l, ms', hl, hev, hrel'⟩ := h ms hrel
  exact ⟨l, ms', Nat.le_trans hl hle, hev, hrel'⟩

theorem AsmHalt.weaken {σ : Type} {sub : Submission} {st : AsmState 64}
    {io io' : HolFfiState σ} {o : HolOutcome} {b1 b2 : Nat}
    (h : AsmHalt sub st io b1 o io') (hle : b1 ≤ b2) :
    AsmHalt sub st io b2 o io' := by
  intro ms hrel
  obtain ⟨l, ms', hl, hev⟩ := h ms hrel
  exact ⟨l, ms', Nat.le_trans hl hle, hev⟩

theorem AsmRun.trans {σ : Type} {sub : Submission} {s1 s2 s3 : AsmState 64}
    {io1 io2 io3 : HolFfiState σ} {b1 b2 : Nat}
    (h1 : AsmRun sub s1 io1 b1 s2 io2)
    (h2 : AsmRun sub s2 io2 b2 s3 io3) :
    AsmRun sub s1 io1 (b1 + b2) s3 io3 := by
  intro ms1 hrel1
  obtain ⟨l1, ms2, hl1, hev1, hrel2⟩ := h1 ms1 hrel1
  obtain ⟨l2, ms3, hl2, hev2, hrel3⟩ := h2 ms2 hrel2
  refine ⟨l1 + l2, ms3, Nat.add_le_add hl1 hl2, ?_, hrel3⟩
  intro k
  have hk : k + (l1 + l2) = (k + l2) + l1 := by omega
  rw [hk, hev1 (k + l2), hev2 k]

theorem AsmRun.transHalt {σ : Type} {sub : Submission} {s1 s2 : AsmState 64}
    {io1 io2 io3 : HolFfiState σ} {o : HolOutcome} {b1 b2 : Nat}
    (h1 : AsmRun sub s1 io1 b1 s2 io2)
    (h2 : AsmHalt sub s2 io2 b2 o io3) :
    AsmHalt sub s1 io1 (b1 + b2) o io3 := by
  intro ms1 hrel1
  obtain ⟨l1, ms2, hl1, hev1, hrel2⟩ := h1 ms1 hrel1
  obtain ⟨l2, ms3, hl2, hev2⟩ := h2 ms2 hrel2
  refine ⟨l2 + l1, ms3, by omega, ?_⟩
  rw [hev1 l2, hev2]

/-- Execute a single `HolAsm 64` instruction `i` at `st.pc`, taking at most `instSteps i` steps. -/
theorem AsmRun.step {σ : Type} (sub : Submission) (st : AsmState 64) (io : HolFfiState σ)
    (i : HolAsm 64)
    (hdom : sub.machineConfig.progAddresses = st.memDomain)
    (hdisj : ffiEntryPcsDisjoint sub.machineConfig st (riscvEnc i).length)
    (hstep : asmStep riscvConfig st i
      (asmUpd i (st.pc + BitVec.ofNat 64 (riscvEnc i).length) st)) :
    AsmRun sub st io (instSteps i)
      (asmUpd i (st.pc + BitVec.ofNat 64 (riscvEnc i).length) st) io := by
  intro ms hrel
  have hinter : interferenceOk sub.machineConfig.nextInterfer
      (sub.machineConfig.target.proj st.memDomain) := by
    rw [← hdom]
    exact sub.no_interference
  obtain ⟨l, ms2, hev, hrel2, -, hlen, -⟩ :=
    step_evaluator_le_length sub.machineConfig st ms io i rfl hdom hdisj hinter hstep hrel
  refine ⟨l, ms2, hlen, ?_, hrel2⟩
  intro k
  rw [hev k, submission_shiftInterfer]

/-- Convenience wrapper for `AsmRun.step` when `st'` is proved equal to `asmUpd ...`. -/
theorem AsmRun.step_eq {σ : Type} (sub : Submission) (st st' : AsmState 64) (io : HolFfiState σ)
    (i : HolAsm 64)
    (hdom : sub.machineConfig.progAddresses = st.memDomain)
    (hdisj : ffiEntryPcsDisjoint sub.machineConfig st (riscvEnc i).length)
    (hbytes : bytesInMemoryHOL st.pc (riscvEnc i) st.mem st.memDomain)
    (hlr : st.lr = 1) (hbe : st.be = false) (halign : st.align = 2)
    (heq : asmUpd i (st.pc + BitVec.ofNat 64 (riscvEnc i).length) st = st')
    (hnotfail : ¬ st'.failed)
    (hok : asmOkExact i riscvConfig = true) :
    AsmRun sub st io (instSteps i) st' io := by
  rw [← heq]
  apply AsmRun.step sub st io i hdom hdisj
  refine ⟨?_, ?_, hbe, halign, rfl, ?_, hok⟩
  · simpa [riscvConfig_encode] using hbytes
  · simpa [riscvConfig] using hlr
  · rwa [heq]

/-- Halting with `.success` when `st.pc = sub.machineConfig.haltPc` and `st.regs 10 = 0`. -/
theorem AsmHalt.halt_success {σ : Type} (sub : Submission) (st : AsmState 64) (io : HolFfiState σ)
    (hpc : st.pc = sub.machineConfig.haltPc)
    (hnotprog : ¬ sub.machineConfig.progAddresses st.pc)
    (hreg0 : st.regs 10 = 0) :
    AsmHalt sub st io 1 .success io := by
  intro ms hrel
  rcases hrel with ⟨_, hmspc, _, hregs, _⟩
  have hgetpc : sub.machineConfig.target.getPc ms = sub.machineConfig.haltPc := by
    change riscvTarget.getPc ms = _
    rw [hmspc, hpc]
  have hgetreg : sub.machineConfig.target.getReg ms sub.machineConfig.ptrReg = 0 := by
    have h10 : riscvTarget.getReg ms 10 = st.regs 10 :=
      hregs 10 (by change 10 < 32 ∧ [0, 2, 3, 4, 31].contains 10 = false; decide)
    change riscvTarget.getReg ms 10 = 0
    rw [h10, hreg0]
  refine ⟨1, ms, Nat.le_refl 1, ?_⟩
  unfold evaluateTargetHOL
  have hcond : ¬ (sub.machineConfig.progAddresses (sub.machineConfig.target.getPc ms) ∧
      sub.machineConfig.target.getPc ms ∉ sub.machineConfig.ffiEntryPcs) := by
    intro h
    rw [hgetpc, ← hpc] at h
    exact hnotprog h.1
  rw [if_neg hcond, if_pos hgetpc, if_pos hgetreg]

/-- Terminal ordinary `extCall` at `st.pc` (e.g., `halt` or `trap`): takes 1 evaluator step
and halts with `.ffiOutcome event`. -/
theorem AsmHalt.extCall_final {σ : Type} (sub : Submission) (st : AsmState 64) (io : HolFfiState σ)
    (index : Nat) (name : Flapjack.Basis.Pure.MlString.MlString)
    (bytes1 bytes2 : List (BitVec 8)) (event : HolFinalEvent)
    (hin : st.pc ∈ sub.machineConfig.ffiEntryPcs)
    (hneHalt : st.pc ≠ sub.machineConfig.haltPc)
    (hneCache : st.pc ≠ sub.machineConfig.ccachePc)
    (hfind : Misc.findIndex st.pc sub.machineConfig.ffiEntryPcs 0 = some index)
    (hname : holEl index sub.machineConfig.ffiNames = .extCall name)
    (hnommio : sptAListLookup index sub.machineConfig.mmioInfo = none)
    (hreads : ∀ ms, targetStateRel riscvTarget st ms →
      readFfiBytearraysHOL sub.machineConfig ms = (some bytes1, some bytes2))
    (hcall : callFFIHOL io (.extCall name) bytes1 bytes2 = .final event) :
    AsmHalt sub st io 1 (.ffiOutcome event) io := by
  intro ms hrel
  have hmspc : sub.machineConfig.target.getPc ms = st.pc := hrel.2.1
  refine ⟨1, ms, Nat.le_refl 1, ?_⟩
  unfold evaluateTargetHOL
  have hcond1 : ¬ (sub.machineConfig.progAddresses (sub.machineConfig.target.getPc ms) ∧
      sub.machineConfig.target.getPc ms ∉ sub.machineConfig.ffiEntryPcs) := by
    rw [hmspc]; intro h; exact h.2 hin
  rw [if_neg hcond1, if_neg (by rw [hmspc]; exact hneHalt),
      if_neg (by rw [hmspc]; exact hneCache)]
  rw [hmspc, hfind]; dsimp only
  rw [hname]; dsimp only
  rw [hnommio]; dsimp only
  rw [hreads ms hrel]; dsimp only
  rw [hcall]

/-- Shared-memory MMIO read returning a value in `reg` and jumping to `returnPc` (1 step). -/
theorem AsmRun.mmioRead_ret {σ : Type} (sub : Submission) (st : AsmState 64) (io : HolFfiState σ)
    (index : Nat) (nb : BitVec 8) (addrReg : Nat) (addrOff : BitVec 64)
    (reg : Nat) (returnPc : BitVec 64)
    (newFfi : HolFfiState σ) (newBytes : List (BitVec 8))
    (hin : st.pc ∈ sub.machineConfig.ffiEntryPcs)
    (hneHalt : st.pc ≠ sub.machineConfig.haltPc)
    (hneCache : st.pc ≠ sub.machineConfig.ccachePc)
    (hfind : Misc.findIndex st.pc sub.machineConfig.ffiEntryPcs 0 = some index)
    (hname : holEl index sub.machineConfig.ffiNames = .sharedMem .mappedRead)
    (hlookup : sptAListLookup index sub.machineConfig.mmioInfo =
      some (nb, .addr addrReg addrOff, reg, returnPc))
    (haddrReg : addrReg < 32 ∧ [0, 2, 3, 4, 31].contains addrReg = false)
    (hreg : reg < 32)
    (hretAlign : holAligned 2 returnPc = true)
    (hdom : sub.machineConfig.progAddresses = st.memDomain)
    (halignAd : if nb = 0 then (st.regs addrReg + addrOff).toNat % 8 = 0 else True)
    (hshared : sub.machineConfig.sharedAddresses (st.regs addrReg + addrOff))
    (hvalid : ∀ ms, targetStateRel riscvTarget st ms →
      isValidMappedRead st.pc nb (.addr addrReg addrOff) reg returnPc
        sub.machineConfig.target ms sub.machineConfig.progAddresses)
    (hcall : callFFIHOL io (.sharedMem .mappedRead) [nb]
      (HolByte.wordToBytes (st.regs addrReg + addrOff) false) = .ret newFfi newBytes) :
    AsmRun sub st io 1
      (updPc returnPc (updReg reg (HolByte.wordOfBytes false 0 newBytes) st)) newFfi := by
  intro ms hrel
  have hmspc : sub.machineConfig.target.getPc ms = st.pc := hrel.2.1
  have hmsreg : sub.machineConfig.target.getReg ms addrReg = st.regs addrReg :=
    hrel.2.2.2.1 addrReg haddrReg
  let ms1 : riscv_state :=
    machineSetPc (machineSetReg ms reg (HolByte.wordOfBytes false 0 newBytes)) returnPc
  have hrel1 : targetStateRel riscvTarget
      (updPc returnPc (updReg reg (HolByte.wordOfBytes false 0 newBytes) st)) ms1 := by
    have hr := machineSetReg_relation ms st reg (HolByte.wordOfBytes false 0 newBytes) hreg hrel
    have hp := machineSetPc_relation _ _ returnPc hretAlign hr
    exact hp
  refine ⟨1, ms1, Nat.le_refl 1, ?_, hrel1⟩
  intro k
  conv_lhs => unfold evaluateTargetHOL
  have hcond1 : ¬ (sub.machineConfig.progAddresses (sub.machineConfig.target.getPc ms) ∧
      sub.machineConfig.target.getPc ms ∉ sub.machineConfig.ffiEntryPcs) := by
    rw [hmspc]; intro h; exact h.2 hin
  rw [if_neg hcond1, if_neg (by rw [hmspc]; exact hneHalt),
      if_neg (by rw [hmspc]; exact hneCache)]
  rw [hmspc, hfind]; dsimp only
  rw [hname]; dsimp only
  rw [hlookup]; dsimp only
  rw [hmsreg]
  have hguard : (if nb = 0 then (st.regs addrReg + addrOff).toNat % (64 / 8) = 0 else True) ∧
      sub.machineConfig.sharedAddresses (st.regs addrReg + addrOff) ∧
      isValidMappedRead st.pc nb (.addr addrReg addrOff) reg returnPc
        sub.machineConfig.target ms sub.machineConfig.progAddresses :=
    ⟨halignAd, hshared, hvalid ms hrel⟩
  rw [if_pos hguard, hcall]; dsimp only
  simp only [applyOracleHOL]
  have hstep1 : sub.machineConfig.ffiInterfer 0 (index, newBytes, ms) = ms1 := by
    change machineFfiInterference sub.names
      (machineMmioInfo (BitVec.ofNat 64 sub.anchorPc) sub.first sub.extra) 0
      (index, newBytes, ms) = ms1
    unfold machineFfiInterference
    have hl' : sptAListLookup index
        (machineMmioInfo (BitVec.ofNat 64 sub.anchorPc) sub.first sub.extra) =
        some (nb, .addr addrReg addrOff, reg, returnPc) := hlookup
    rw [hl']; dsimp only
    unfold machineMmioReturn
    have hn' : holEl index sub.names = .sharedMem .mappedRead := hname
    rw [hn']; simp [ms1]
  rw [hstep1, submission_shiftFfiInterfer]

/-- Shared-memory MMIO read returning `.final event` (1 step). -/
theorem AsmHalt.mmioRead_final {σ : Type} (sub : Submission) (st : AsmState 64) (io : HolFfiState σ)
    (index : Nat) (nb : BitVec 8) (addrReg : Nat) (addrOff : BitVec 64)
    (reg : Nat) (returnPc : BitVec 64) (event : HolFinalEvent)
    (hin : st.pc ∈ sub.machineConfig.ffiEntryPcs)
    (hneHalt : st.pc ≠ sub.machineConfig.haltPc)
    (hneCache : st.pc ≠ sub.machineConfig.ccachePc)
    (hfind : Misc.findIndex st.pc sub.machineConfig.ffiEntryPcs 0 = some index)
    (hname : holEl index sub.machineConfig.ffiNames = .sharedMem .mappedRead)
    (hlookup : sptAListLookup index sub.machineConfig.mmioInfo =
      some (nb, .addr addrReg addrOff, reg, returnPc))
    (haddrReg : addrReg < 32 ∧ [0, 2, 3, 4, 31].contains addrReg = false)
    (halignAd : if nb = 0 then (st.regs addrReg + addrOff).toNat % 8 = 0 else True)
    (hshared : sub.machineConfig.sharedAddresses (st.regs addrReg + addrOff))
    (hvalid : ∀ ms, targetStateRel riscvTarget st ms →
      isValidMappedRead st.pc nb (.addr addrReg addrOff) reg returnPc
        sub.machineConfig.target ms sub.machineConfig.progAddresses)
    (hcall : callFFIHOL io (.sharedMem .mappedRead) [nb]
      (HolByte.wordToBytes (st.regs addrReg + addrOff) false) = .final event) :
    AsmHalt sub st io 1 (.ffiOutcome event) io := by
  intro ms hrel
  have hmspc : sub.machineConfig.target.getPc ms = st.pc := hrel.2.1
  have hmsreg : sub.machineConfig.target.getReg ms addrReg = st.regs addrReg :=
    hrel.2.2.2.1 addrReg haddrReg
  refine ⟨1, ms, Nat.le_refl 1, ?_⟩
  unfold evaluateTargetHOL
  have hcond1 : ¬ (sub.machineConfig.progAddresses (sub.machineConfig.target.getPc ms) ∧
      sub.machineConfig.target.getPc ms ∉ sub.machineConfig.ffiEntryPcs) := by
    rw [hmspc]; intro h; exact h.2 hin
  rw [if_neg hcond1, if_neg (by rw [hmspc]; exact hneHalt),
      if_neg (by rw [hmspc]; exact hneCache)]
  rw [hmspc, hfind]; dsimp only
  rw [hname]; dsimp only
  rw [hlookup]; dsimp only
  rw [hmsreg]
  have hguard : (if nb = 0 then (st.regs addrReg + addrOff).toNat % (64 / 8) = 0 else True) ∧
      sub.machineConfig.sharedAddresses (st.regs addrReg + addrOff) ∧
      isValidMappedRead st.pc nb (.addr addrReg addrOff) reg returnPc
        sub.machineConfig.target ms sub.machineConfig.progAddresses :=
    ⟨halignAd, hshared, hvalid ms hrel⟩
  rw [if_pos hguard, hcall]

/-- Shared-memory MMIO write returning cleanly and jumping to `returnPc` (1 step). -/
theorem AsmRun.mmioWrite_ret {σ : Type} (sub : Submission) (st : AsmState 64) (io : HolFfiState σ)
    (index : Nat) (nb : BitVec 8) (addrReg : Nat) (addrOff : BitVec 64)
    (reg : Nat) (returnPc : BitVec 64)
    (newFfi : HolFfiState σ) (newBytes : List (BitVec 8))
    (hin : st.pc ∈ sub.machineConfig.ffiEntryPcs)
    (hneHalt : st.pc ≠ sub.machineConfig.haltPc)
    (hneCache : st.pc ≠ sub.machineConfig.ccachePc)
    (hfind : Misc.findIndex st.pc sub.machineConfig.ffiEntryPcs 0 = some index)
    (hname : holEl index sub.machineConfig.ffiNames = .sharedMem .mappedWrite)
    (hlookup : sptAListLookup index sub.machineConfig.mmioInfo =
      some (nb, .addr addrReg addrOff, reg, returnPc))
    (haddrReg : addrReg < 32 ∧ [0, 2, 3, 4, 31].contains addrReg = false)
    (hvalReg : reg < 32 ∧ [0, 2, 3, 4, 31].contains reg = false)
    (hretAlign : holAligned 2 returnPc = true)
    (halignAd : if nb = 0 then (st.regs addrReg + addrOff).toNat % 8 = 0 else True)
    (hshared : sub.machineConfig.sharedAddresses (st.regs addrReg + addrOff))
    (hvalid : ∀ ms, targetStateRel riscvTarget st ms →
      isValidMappedWrite st.pc nb (.addr addrReg addrOff) reg returnPc
        sub.machineConfig.target ms sub.machineConfig.progAddresses)
    (hcall : callFFIHOL io (.sharedMem .mappedWrite) [nb]
      ((if nb = 0 then HolByte.wordToBytes (st.regs reg) false
        else HolByte.wordToBytesAux nb.toNat (st.regs reg) false) ++
        HolByte.wordToBytes (st.regs addrReg + addrOff) false) = .ret newFfi newBytes) :
    AsmRun sub st io 1 (updPc returnPc st) newFfi := by
  intro ms hrel
  have hmspc : sub.machineConfig.target.getPc ms = st.pc := hrel.2.1
  have hmsreg : sub.machineConfig.target.getReg ms addrReg = st.regs addrReg :=
    hrel.2.2.2.1 addrReg haddrReg
  have hmsval : sub.machineConfig.target.getReg ms reg = st.regs reg :=
    hrel.2.2.2.1 reg hvalReg
  let ms1 : riscv_state := machineSetPc ms returnPc
  have hrel1 : targetStateRel riscvTarget (updPc returnPc st) ms1 :=
    machineSetPc_relation ms st returnPc hretAlign hrel
  refine ⟨1, ms1, Nat.le_refl 1, ?_, hrel1⟩
  intro k
  conv_lhs => unfold evaluateTargetHOL
  have hcond1 : ¬ (sub.machineConfig.progAddresses (sub.machineConfig.target.getPc ms) ∧
      sub.machineConfig.target.getPc ms ∉ sub.machineConfig.ffiEntryPcs) := by
    rw [hmspc]; intro h; exact h.2 hin
  rw [if_neg hcond1, if_neg (by rw [hmspc]; exact hneHalt),
      if_neg (by rw [hmspc]; exact hneCache)]
  rw [hmspc, hfind]; dsimp only
  rw [hname]; dsimp only
  rw [hlookup]; dsimp only
  rw [hmsreg, hmsval]
  have hguard : (if nb = 0 then (st.regs addrReg + addrOff).toNat % (64 / 8) = 0 else True) ∧
      sub.machineConfig.sharedAddresses (st.regs addrReg + addrOff) ∧
      isValidMappedWrite st.pc nb (.addr addrReg addrOff) reg returnPc
        sub.machineConfig.target ms sub.machineConfig.progAddresses :=
    ⟨halignAd, hshared, hvalid ms hrel⟩
  rw [if_pos hguard, hcall]; dsimp only
  simp only [applyOracleHOL]
  have hstep1 : sub.machineConfig.ffiInterfer 0 (index, newBytes, ms) = ms1 := by
    change machineFfiInterference sub.names
      (machineMmioInfo (BitVec.ofNat 64 sub.anchorPc) sub.first sub.extra) 0
      (index, newBytes, ms) = ms1
    unfold machineFfiInterference
    have hl' : sptAListLookup index
        (machineMmioInfo (BitVec.ofNat 64 sub.anchorPc) sub.first sub.extra) =
        some (nb, .addr addrReg addrOff, reg, returnPc) := hlookup
    rw [hl']; dsimp only
    unfold machineMmioReturn
    have hn' : holEl index sub.names = .sharedMem .mappedWrite := hname
    rw [hn']; simp [ms1]
  rw [hstep1, submission_shiftFfiInterfer]

/-- Shared-memory MMIO write returning `.final event` (1 step). -/
theorem AsmHalt.mmioWrite_final {σ : Type} (sub : Submission) (st : AsmState 64) (io : HolFfiState σ)
    (index : Nat) (nb : BitVec 8) (addrReg : Nat) (addrOff : BitVec 64)
    (reg : Nat) (returnPc : BitVec 64) (event : HolFinalEvent)
    (hin : st.pc ∈ sub.machineConfig.ffiEntryPcs)
    (hneHalt : st.pc ≠ sub.machineConfig.haltPc)
    (hneCache : st.pc ≠ sub.machineConfig.ccachePc)
    (hfind : Misc.findIndex st.pc sub.machineConfig.ffiEntryPcs 0 = some index)
    (hname : holEl index sub.machineConfig.ffiNames = .sharedMem .mappedWrite)
    (hlookup : sptAListLookup index sub.machineConfig.mmioInfo =
      some (nb, .addr addrReg addrOff, reg, returnPc))
    (haddrReg : addrReg < 32 ∧ [0, 2, 3, 4, 31].contains addrReg = false)
    (hvalReg : reg < 32 ∧ [0, 2, 3, 4, 31].contains reg = false)
    (halignAd : if nb = 0 then (st.regs addrReg + addrOff).toNat % 8 = 0 else True)
    (hshared : sub.machineConfig.sharedAddresses (st.regs addrReg + addrOff))
    (hvalid : ∀ ms, targetStateRel riscvTarget st ms →
      isValidMappedWrite st.pc nb (.addr addrReg addrOff) reg returnPc
        sub.machineConfig.target ms sub.machineConfig.progAddresses)
    (hcall : callFFIHOL io (.sharedMem .mappedWrite) [nb]
      ((if nb = 0 then HolByte.wordToBytes (st.regs reg) false
        else HolByte.wordToBytesAux nb.toNat (st.regs reg) false) ++
        HolByte.wordToBytes (st.regs addrReg + addrOff) false) = .final event) :
    AsmHalt sub st io 1 (.ffiOutcome event) io := by
  intro ms hrel
  have hmspc : sub.machineConfig.target.getPc ms = st.pc := hrel.2.1
  have hmsreg : sub.machineConfig.target.getReg ms addrReg = st.regs addrReg :=
    hrel.2.2.2.1 addrReg haddrReg
  have hmsval : sub.machineConfig.target.getReg ms reg = st.regs reg :=
    hrel.2.2.2.1 reg hvalReg
  refine ⟨1, ms, Nat.le_refl 1, ?_⟩
  unfold evaluateTargetHOL
  have hcond1 : ¬ (sub.machineConfig.progAddresses (sub.machineConfig.target.getPc ms) ∧
      sub.machineConfig.target.getPc ms ∉ sub.machineConfig.ffiEntryPcs) := by
    rw [hmspc]; intro h; exact h.2 hin
  rw [if_neg hcond1, if_neg (by rw [hmspc]; exact hneHalt),
      if_neg (by rw [hmspc]; exact hneCache)]
  rw [hmspc, hfind]; dsimp only
  rw [hname]; dsimp only
  rw [hlookup]; dsimp only
  rw [hmsreg, hmsval]
  have hguard : (if nb = 0 then (st.regs addrReg + addrOff).toNat % (64 / 8) = 0 else True) ∧
      sub.machineConfig.sharedAddresses (st.regs addrReg + addrOff) ∧
      isValidMappedWrite st.pc nb (.addr addrReg addrOff) reg returnPc
        sub.machineConfig.target ms sub.machineConfig.progAddresses :=
    ⟨halignAd, hshared, hvalid ms hrel⟩
  rw [if_pos hguard, hcall]

end InitECandidate.Solver.PanDirect
