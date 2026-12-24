import InitECandidate.Solver.LineBound.Basic
import InitECandidate.Proofs.BackendStages.FinalChunk416_431

/-! Line-length checks for the padded sections of `FinalChunk416_431.padded`
(one kernel-checked Boolean evaluation per baseline `PaddedN` shard). -/

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.LineBound.Chunk416_431
open InitECandidate.Proofs.BackendStages

theorem Padded416_bounded : secLinesWeightOkB Padded416 = true := by kernel_rfl
theorem Padded417_bounded : secLinesWeightOkB Padded417 = true := by kernel_rfl
theorem Padded418_bounded : secLinesWeightOkB Padded418 = true := by kernel_rfl
theorem Padded419_bounded : secLinesWeightOkB Padded419 = true := by kernel_rfl
theorem Padded420_bounded : secLinesWeightOkB Padded420 = true := by kernel_rfl
theorem Padded421_bounded : secLinesWeightOkB Padded421 = true := by kernel_rfl
theorem Padded422_bounded : secLinesWeightOkB Padded422 = true := by kernel_rfl
theorem Padded423_bounded : secLinesWeightOkB Padded423 = true := by kernel_rfl
theorem Padded424_bounded : secLinesWeightOkB Padded424 = true := by kernel_rfl
theorem Padded425_bounded : secLinesWeightOkB Padded425 = true := by kernel_rfl
theorem Padded426_bounded : secLinesWeightOkB Padded426 = true := by kernel_rfl
theorem Padded427_bounded : secLinesWeightOkB Padded427 = true := by kernel_rfl
theorem Padded428_bounded : secLinesWeightOkB Padded428 = true := by kernel_rfl
theorem Padded429_bounded : secLinesWeightOkB Padded429 = true := by kernel_rfl
theorem Padded430_bounded : secLinesWeightOkB Padded430 = true := by kernel_rfl
theorem Padded431_bounded : secLinesWeightOkB Padded431 = true := by kernel_rfl

theorem bounded : linesWeightOkB FinalChunk416_431.padded = true := by
  unfold FinalChunk416_431.padded
  exact (linesWeightOkB_cons Padded416_bounded
    (linesWeightOkB_cons Padded417_bounded
    (linesWeightOkB_cons Padded418_bounded
    (linesWeightOkB_cons Padded419_bounded
    (linesWeightOkB_cons Padded420_bounded
    (linesWeightOkB_cons Padded421_bounded
    (linesWeightOkB_cons Padded422_bounded
    (linesWeightOkB_cons Padded423_bounded
    (linesWeightOkB_cons Padded424_bounded
    (linesWeightOkB_cons Padded425_bounded
    (linesWeightOkB_cons Padded426_bounded
    (linesWeightOkB_cons Padded427_bounded
    (linesWeightOkB_cons Padded428_bounded
    (linesWeightOkB_cons Padded429_bounded
    (linesWeightOkB_cons Padded430_bounded
    (linesWeightOkB_cons Padded431_bounded
    (linesWeightOkB_nil)))))))))))))))))

end InitECandidate.Solver.LineBound.Chunk416_431

#print axioms InitECandidate.Solver.LineBound.Chunk416_431.bounded
