import InitECandidate.Solver.LineBound.Padded
import InitECandidate.Proofs.BackendStages.Artifact

/-!
# `RvBound.LinesWeightOk` for the baseline's concrete target code

Proves `RvBound.LinesWeightOk code2` for the `removeLabels` output `Final.padded0` of the
baseline's `StackToLab.compile` lab program `Sections.program`.
-/

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.LineBound

open Flapjack Flapjack.Compiler.Backend Flapjack.Compiler.Encoders.RiscV.Target
open Flapjack.Compiler.Backend.LabSem
open InitECandidate.Proofs.BackendStages InitECandidate.Proofs.BackendStages.TargetChecks

/-- The stable label-removal pass of the baseline (as in `BackendStages/Artifact.lean`),
at any clock. -/
theorem removeLabelsLoop_stable_eq (clock : Nat) :
    LabToTarget.removeLabelsLoop clock riscvConfig 0 .ln Target.ffis Phase0.program =
      some (Final.padded0, Target.labelsFinal) :=
  InitECandidate.Proofs.BackendComputation.removeLabelsLoop_of_stages
    clock 0 riscvConfig .ln Target.labels1 Target.labelsFinal Target.ffis
    Phase0.program Phase1.program Final.aligned0 Final.final0 Final.padded0
    Phase1.labels_eq Phase1.encode_eq Final.alignment0_eq FinalLabels.compute_eq
    Final.rewrite0_eq Final.padding0_eq Final.valid0 ZeroLabels.valid

/-- The baseline's label-removal loop (one unstable pass, then the stable pass). -/
theorem removeLabelsLoop_eq (clock : Nat) :
    LabToTarget.removeLabelsLoop (clock + 1) riscvConfig 0 .ln Target.ffis Initial.program =
      some (Final.padded0, Target.labelsFinal) :=
  InitECandidate.Proofs.BackendComputation.removeLabelsLoop_of_retry
    clock 0 riscvConfig .ln Target.labels0 Target.ffis Initial.program Phase0.program
    (some (Final.padded0, Target.labelsFinal)) Phase0.labels_eq Phase0.encode_eq
    (removeLabelsLoop_stable_eq clock)

/-- The baseline's `removeLabels` call on the filtered lab program returns `Final.padded0`
(for the baseline clock `initClock = 5`, and any other positive clock). -/
theorem removeLabels_eq (clock : Nat) :
    LabToTarget.removeLabels (clock + 1) riscvConfig 0 .ln Target.ffis Filtered.program =
      some (Final.padded0, Target.labelsFinal) := by
  unfold LabToTarget.removeLabels
  rw [Encoded.compile_eq, Initial.origin_eq]
  exact removeLabelsLoop_eq clock

/-- The `removeLabels` call on the baseline lab program `Sections.program` yields `Final.padded0`,
satisfying `LinesWeightOk code2`. -/
theorem linesBounded_of_removeLabels {clock : Nat} (hclock : 0 < clock)
    {code2 : LabProgHOL 64} {labs : Spt (Spt Nat)}
    (h : LabToTarget.removeLabels clock riscvConfig 0 .ln
      (LabToTarget.findFfiNames (LabFilter.filterSkip Sections.program))
      (LabFilter.filterSkip Sections.program) = some (code2, labs)) :
    code2 = Final.padded0 ∧ labs = Target.labelsFinal ∧ LinesWeightOk code2 := by
  obtain ⟨k, rfl⟩ : ∃ k, clock = k + 1 := ⟨clock - 1, by omega⟩
  rw [Filtered.compile_eq, Metadata.ffi_eq, removeLabels_eq k] at h
  cases h
  exact ⟨rfl, rfl, padded0_linesBounded⟩

/-- Specialization to the baseline configuration's own clock
(`RiscVConfig.pancakeRiscVBackendConfig.labConf.initClock = 5`). -/
theorem linesBounded_of_removeLabels_baseline {code2 : LabProgHOL 64} {labs : Spt (Spt Nat)}
    (h : LabToTarget.removeLabels RiscVConfig.pancakeRiscVBackendConfig.labConf.initClock
      riscvConfig 0 .ln
      (LabToTarget.findFfiNames (LabFilter.filterSkip Sections.program))
      (LabFilter.filterSkip Sections.program) = some (code2, labs)) :
    LinesWeightOk code2 :=
  (linesBounded_of_removeLabels (clock := 5) (by decide) h).2.2

end InitECandidate.Solver.LineBound

#print axioms InitECandidate.Solver.LineBound.padded0_linesBounded
#print axioms InitECandidate.Solver.LineBound.removeLabels_eq
#print axioms InitECandidate.Solver.LineBound.linesBounded_of_removeLabels
#print axioms InitECandidate.Solver.LineBound.linesBounded_of_removeLabels_baseline
