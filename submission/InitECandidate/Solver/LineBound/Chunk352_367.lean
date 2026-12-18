import InitECandidate.Solver.LineBound.Basic
import InitECandidate.Proofs.BackendStages.FinalChunk352_367

/-! Line-length checks for the padded sections of `FinalChunk352_367.padded`
(one kernel-checked Boolean evaluation per baseline `PaddedN` shard). -/

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.LineBound.Chunk352_367
open InitECandidate.Proofs.BackendStages

theorem Padded352_bounded : secLinesWeightOkB Padded352 = true := by kernel_rfl
theorem Padded353_bounded : secLinesWeightOkB Padded353 = true := by kernel_rfl
theorem Padded354_bounded : secLinesWeightOkB Padded354 = true := by kernel_rfl
theorem Padded355_bounded : secLinesWeightOkB Padded355 = true := by kernel_rfl
theorem Padded356_bounded : secLinesWeightOkB Padded356 = true := by kernel_rfl
theorem Padded357_bounded : secLinesWeightOkB Padded357 = true := by kernel_rfl
theorem Padded358_bounded : secLinesWeightOkB Padded358 = true := by kernel_rfl
theorem Padded359_bounded : secLinesWeightOkB Padded359 = true := by kernel_rfl
theorem Padded360_bounded : secLinesWeightOkB Padded360 = true := by kernel_rfl
theorem Padded361_bounded : secLinesWeightOkB Padded361 = true := by kernel_rfl
theorem Padded362_bounded : secLinesWeightOkB Padded362 = true := by kernel_rfl
theorem Padded363_bounded : secLinesWeightOkB Padded363 = true := by kernel_rfl
theorem Padded364_bounded : secLinesWeightOkB Padded364 = true := by kernel_rfl
theorem Padded365_bounded : secLinesWeightOkB Padded365 = true := by kernel_rfl
theorem Padded366_bounded : secLinesWeightOkB Padded366 = true := by kernel_rfl
theorem Padded367_bounded : secLinesWeightOkB Padded367 = true := by kernel_rfl

theorem bounded : linesWeightOkB FinalChunk352_367.padded = true := by
  unfold FinalChunk352_367.padded
  exact (linesWeightOkB_cons Padded352_bounded
    (linesWeightOkB_cons Padded353_bounded
    (linesWeightOkB_cons Padded354_bounded
    (linesWeightOkB_cons Padded355_bounded
    (linesWeightOkB_cons Padded356_bounded
    (linesWeightOkB_cons Padded357_bounded
    (linesWeightOkB_cons Padded358_bounded
    (linesWeightOkB_cons Padded359_bounded
    (linesWeightOkB_cons Padded360_bounded
    (linesWeightOkB_cons Padded361_bounded
    (linesWeightOkB_cons Padded362_bounded
    (linesWeightOkB_cons Padded363_bounded
    (linesWeightOkB_cons Padded364_bounded
    (linesWeightOkB_cons Padded365_bounded
    (linesWeightOkB_cons Padded366_bounded
    (linesWeightOkB_cons Padded367_bounded
    (linesWeightOkB_nil)))))))))))))))))

end InitECandidate.Solver.LineBound.Chunk352_367

#print axioms InitECandidate.Solver.LineBound.Chunk352_367.bounded
