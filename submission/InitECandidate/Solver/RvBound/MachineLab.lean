import InitECandidate.Solver.RvBound.LabFilter
import Flapjack.Pancake.Proofs.PanToTarget.AssemblyTop

/-!
# Stage A4 (Lab → RISC-V) with exact `labRvCost` budget

Mirrors `InitECandidate.Solver.Assembly.machineLab_halt_bounded`, replacing
`semanticsCompile_halt_bounded` / `LinesBounded 24` with `semanticsCompile_halt_rvBounded` /
`LinesWeightOk`.
-/

namespace InitECandidate.Solver.RvBound

open Flapjack Flapjack.Compiler.Backend Flapjack.Compiler.Backend.LabSem
open Flapjack.Compiler.Backend.LabLang Flapjack.Compiler.Backend.LabProps
open Flapjack.Compiler.Backend.LabToTarget
open Flapjack.Compiler.Encoders.Asm Flapjack.Misc Flapjack.Compiler.Backend.LabFilter
open Flapjack.RiscV.L3 Flapjack.Compiler.Encoders.RiscV.Target
open Flapjack.Pancake.PanLang Flapjack.Pancake.Proofs.PanToTarget
open InitECandidate.Solver.Assembly (labFfis)

set_option autoImplicit false

theorem machineLab_halt_rvBounded {σ : Type}
    (c : Backend.Config) (mc : MachineConfig 64 riscv_state RiscVProjection)
    (htarget : mc.target = riscvTarget) (ffi : HolFfiState σ)
    (t : AsmState 64) (m : BitVec 64 → WordLocW 64)
    (bitmapsDm sdm : BitVec 64 → Bool) (ms : riscv_state) (bytes : List (BitVec 8))
    (cbspace : Nat)
    (panCode : List (DeclHOL 64)) (col : List (Option (Spt Nat)))
    (wprog : List (Nat × Nat × WordLangProgHOL (BitVec 64))) (bitmaps : List (BitVec 64))
    (wconf : WordToStack.Native.Config) (fs : List Nat) (p : List (Nat × StackLang.HolProg 64))
    (ltconf : LabToTarget.Config)
    (hcfg : BackendProof.backendConfigOk mc.target.config c) (hmc : mcConfOk mc)
    (hisa : mc.target.config.isa ≠ .ag32)
    (hwtw : WordToWord.compile c.wordToWordConf mc.target.config
      (panToWordCompileProgHOL mc.target.config.isa panCode) = (col, wprog))
    (hwts : WordToStack.Native.compileNative mc.target.config false wprog =
      (bitmaps, wconf, fs, p))
    (hlab : LabToTarget.compile mc.target.config c.labConf
      (StackToLab.compile c.stackConf c.dataConf (2 * DataToWord.maxHeapLimit 64 c.dataConf - 1)
        (mc.target.config.regCount - (mc.target.config.avoidRegs.length + 3))
        mc.target.config.addrOffset p) = some (bytes, ltconf))
    (hnodup : ((functionsHOL panCode).map Prod.fst).Nodup)
    (hffiOk : match c.labConf.ffiNames with
      | none => True
      | some l => ∀ x ∈ l, ∃ s, x = HolFfiName.extCall s)
    (hgi : goodInitState mc ms bytes cbspace t m
      (fun w => decide (t.regs (StackNames.findNameSpt c.stackConf.regNames 2) ≤ w ∧
        w < t.regs (StackNames.findNameSpt c.stackConf.regNames 4)) || bitmapsDm w) sdm)
    (hffi : ltconf.ffiNames = some mc.ffiNames)
    (hmmio : ∀ i, mmioPcsMinIndex mc.ffiNames = some i →
      ltconf.shmemExtra.map (fun rec => (mc.target.getPc ms).toNat + rec.entryPc) =
          (mc.ffiEntryPcs.map BitVec.toNat).drop i ∧
        mc.mmioInfo = List.zip ((List.range ltconf.shmemExtra.length).map (fun index => index + i))
          (ltconf.shmemExtra.map fun rec => (rec.nbytes,
            HolAddr.addr rec.addrReg (BitVec.ofNat 64 rec.addrOff),
            rec.reg, BitVec.ofNat 64 rec.exitPc + mc.target.getPc ms)) ∧
        cbspace + bytes.length + ffiOffset * (i + 3) < 2 ^ 64)
    (hinst : ∀ q ∈ panToWordCompileProgHOL mc.target.config.isa panCode,
      everyInst (fun i => instOkLessExact mc.target.config (HolInst.ofWordLangInst i)) q.2.2 =
        true)
    (hW : ∀ code2 labs, removeLabels c.labConf.initClock mc.target.config 0 .ln
      (labFfis c.labConf (StackToLab.compile c.stackConf c.dataConf
        (2 * DataToWord.maxHeapLimit 64 c.dataConf - 1)
        (mc.target.config.regCount - (mc.target.config.avoidRegs.length + 3))
        mc.target.config.addrOffset p))
      (filterSkip (StackToLab.compile c.stackConf c.dataConf
        (2 * DataToWord.maxHeapLimit 64 c.dataConf - 1)
        (mc.target.config.regCount - (mc.target.config.avoidRegs.length + 3))
        mc.target.config.addrOffset p)) = some (code2, labs) → LinesWeightOk code2) :
    let regNames := c.stackConf.regNames
    let r1 := StackNames.findNameSpt regNames 2
    let r2 := StackNames.findNameSpt regNames 4
    let heapStackDm : BitVec 64 → Bool := fun w => decide (t.regs r1 ≤ w ∧ w < t.regs r2)
    let sp := mc.target.config.regCount - (mc.target.config.avoidRegs.length + 3)
    let maxHeap := 2 * DataToWord.maxHeapLimit 64 c.dataConf - 1
    let labst := LabToTarget.makeInit (C := LabToTarget.Config) mc ffi t m
      (fun a => (heapStackDm a || bitmapsDm a) && holByteAligned a)
      (fun a => sdm a && holByteAligned a) ms
      (StackToLab.compile c.stackConf c.dataConf maxHeap sp mc.target.config.addrOffset p)
      (LabToTarget.compile mc.target.config)
      (mc.target.getPc ms + BitVec.ofNat 64 bytes.length) cbspace
      (fun _ => (ltconf, StackToLab.compileNoStubs regNames c.stackConf.jump
        mc.target.config.addrOffset sp []))
    ∀ (K : Nat) (o : HolOutcome) (t3 : LabSem.State 64 LabToTarget.Config σ),
      evaluate { labst with clock := K } = (.halt o, t3) →
      ∃ (N : Nat) (ms' : riscv_state), N ≤ labRvCost { labst with clock := K } + 1 ∧
        evaluateTargetHOL mc ffi N ms = (.halt o, ms', t3.ffi) := by
  intro regNames r1 r2 heapStackDm sp maxHeap labst K o t3 hev
  have hpos : c.labConf.pos = 0 := hcfg.2.2.2.2.1
  have hlabels : c.labConf.labels = .ln := hcfg.2.2.2.2.2.1
  obtain ⟨ffis, hffis, i, hi⟩ := BackendProof.compileLabIMPMmioPcsMinIndex mc.target.config
    c.labConf _ bytes ltconf ⟨hlab, hffiOk⟩
  rw [hffi] at hffis
  cases hffis
  obtain ⟨hshm, hmmioI, hbound⟩ := hmmio i hi
  have horacle := panToTargetCompilerOracleOk mc.target.config c.labConf ltconf _ bytes
    mc.ffiNames regNames c.stackConf.jump mc.target.config.addrOffset sp hlab hpos hffi
  have hnis := panToTargetNoInstallOrNoShareMem panCode mc.target.config mc.target.config.isa _
    c.wordToWordConf col wprog bitmaps wconf fs p c.stackConf c.dataConf maxHeap sp
    mc.target.config.addrOffset mc.ffiNames ⟨hnodup, hisa, rfl, hwtw, hwts⟩
  have hni := from_pan_to_lab_no_install panCode mc.target.config mc.target.config.isa _
    c.wordToWordConf col wprog bitmaps wconf fs p c.stackConf c.dataConf maxHeap sp
    mc.target.config.addrOffset ⟨hnodup, hisa, rfl, hwtw, hwts⟩
  have hgc := panToTargetGoodCode (β := Nat) c mc panCode col wprog bitmaps wconf fs p hcfg hmc.1
    hisa hwtw hwts hnodup hinst
  exact semanticsCompile_halt_rvBounded mc htarget ffi ms _ mc.target.config c.labConf ltconf bytes
    cbspace i t m (fun w => heapStackDm w || bitmapsDm w) sdm _
    ⟨hmc, fun _ => horacle, by rw [hlabels]; exact hgc, rfl, hlabels, hpos, hlab, hffi, hgi, hi,
      hshm, hmmioI, hnis, hbound, fun ffis h => by rw [h] at hffiOk; exact hffiOk⟩ hni hW
    K o t3 hev

end InitECandidate.Solver.RvBound

#print axioms InitECandidate.Solver.RvBound.machineLab_halt_rvBounded
