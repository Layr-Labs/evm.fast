import InitECandidate.Solver.LineBound.Basic
import InitECandidate.Proofs.BackendStages.FinalChunk368_383

/-! Line-length checks for the padded sections of `FinalChunk368_383.padded`
(one kernel-checked Boolean evaluation per baseline `PaddedN` shard). -/

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.LineBound.Chunk368_383
open InitECandidate.Proofs.BackendStages

theorem Padded368_bounded : secLinesWeightOkB Padded368 = true := by kernel_rfl
theorem Padded369_bounded : secLinesWeightOkB Padded369 = true := by kernel_rfl
theorem Padded370_bounded : secLinesWeightOkB Padded370 = true := by kernel_rfl
theorem Padded371_bounded : secLinesWeightOkB Padded371 = true := by kernel_rfl
theorem Padded372_bounded : secLinesWeightOkB Padded372 = true := by kernel_rfl
theorem Padded373_bounded : secLinesWeightOkB Padded373 = true := by kernel_rfl
theorem Padded374_bounded : secLinesWeightOkB Padded374 = true := by kernel_rfl
theorem Padded375_bounded : secLinesWeightOkB Padded375 = true := by kernel_rfl
theorem Padded376_bounded : secLinesWeightOkB Padded376 = true := by kernel_rfl
theorem Padded377_bounded : secLinesWeightOkB Padded377 = true := by kernel_rfl
theorem Padded378_bounded : secLinesWeightOkB Padded378 = true := by kernel_rfl
theorem Padded379_bounded : secLinesWeightOkB Padded379 = true := by kernel_rfl
theorem Padded380_bounded : secLinesWeightOkB Padded380 = true := by kernel_rfl
theorem Padded381_bounded : secLinesWeightOkB Padded381 = true := by kernel_rfl
theorem Padded382_bounded : secLinesWeightOkB Padded382 = true := by kernel_rfl
theorem Padded383_bounded : secLinesWeightOkB Padded383 = true := by kernel_rfl

theorem bounded : linesWeightOkB FinalChunk368_383.padded = true := by
  unfold FinalChunk368_383.padded
  exact (linesWeightOkB_cons Padded368_bounded
    (linesWeightOkB_cons Padded369_bounded
    (linesWeightOkB_cons Padded370_bounded
    (linesWeightOkB_cons Padded371_bounded
    (linesWeightOkB_cons Padded372_bounded
    (linesWeightOkB_cons Padded373_bounded
    (linesWeightOkB_cons Padded374_bounded
    (linesWeightOkB_cons Padded375_bounded
    (linesWeightOkB_cons Padded376_bounded
    (linesWeightOkB_cons Padded377_bounded
    (linesWeightOkB_cons Padded378_bounded
    (linesWeightOkB_cons Padded379_bounded
    (linesWeightOkB_cons Padded380_bounded
    (linesWeightOkB_cons Padded381_bounded
    (linesWeightOkB_cons Padded382_bounded
    (linesWeightOkB_cons Padded383_bounded
    (linesWeightOkB_nil)))))))))))))))))

end InitECandidate.Solver.LineBound.Chunk368_383

#print axioms InitECandidate.Solver.LineBound.Chunk368_383.bounded
