import InitECandidate.Solver.LineBound.Basic
import InitECandidate.Proofs.BackendStages.FinalChunk448_463

/-! Line-length checks for the padded sections of `FinalChunk448_463.padded`
(one kernel-checked Boolean evaluation per baseline `PaddedN` shard). -/

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.LineBound.Chunk448_463
open InitECandidate.Proofs.BackendStages

theorem Padded448_bounded : secLinesWeightOkB Padded448 = true := by kernel_rfl
theorem Padded449_bounded : secLinesWeightOkB Padded449 = true := by kernel_rfl
theorem Padded450_bounded : secLinesWeightOkB Padded450 = true := by kernel_rfl
theorem Padded451_bounded : secLinesWeightOkB Padded451 = true := by kernel_rfl
theorem Padded452_bounded : secLinesWeightOkB Padded452 = true := by kernel_rfl
theorem Padded453_bounded : secLinesWeightOkB Padded453 = true := by kernel_rfl
theorem Padded454_bounded : secLinesWeightOkB Padded454 = true := by kernel_rfl
theorem Padded455_bounded : secLinesWeightOkB Padded455 = true := by kernel_rfl
theorem Padded456_bounded : secLinesWeightOkB Padded456 = true := by kernel_rfl
theorem Padded457_bounded : secLinesWeightOkB Padded457 = true := by kernel_rfl
theorem Padded458_bounded : secLinesWeightOkB Padded458 = true := by kernel_rfl
theorem Padded459_bounded : secLinesWeightOkB Padded459 = true := by kernel_rfl
theorem Padded460_bounded : secLinesWeightOkB Padded460 = true := by kernel_rfl
theorem Padded461_bounded : secLinesWeightOkB Padded461 = true := by kernel_rfl
theorem Padded462_bounded : secLinesWeightOkB Padded462 = true := by kernel_rfl
theorem Padded463_bounded : secLinesWeightOkB Padded463 = true := by kernel_rfl

theorem bounded : linesWeightOkB FinalChunk448_463.padded = true := by
  unfold FinalChunk448_463.padded
  exact (linesWeightOkB_cons Padded448_bounded
    (linesWeightOkB_cons Padded449_bounded
    (linesWeightOkB_cons Padded450_bounded
    (linesWeightOkB_cons Padded451_bounded
    (linesWeightOkB_cons Padded452_bounded
    (linesWeightOkB_cons Padded453_bounded
    (linesWeightOkB_cons Padded454_bounded
    (linesWeightOkB_cons Padded455_bounded
    (linesWeightOkB_cons Padded456_bounded
    (linesWeightOkB_cons Padded457_bounded
    (linesWeightOkB_cons Padded458_bounded
    (linesWeightOkB_cons Padded459_bounded
    (linesWeightOkB_cons Padded460_bounded
    (linesWeightOkB_cons Padded461_bounded
    (linesWeightOkB_cons Padded462_bounded
    (linesWeightOkB_cons Padded463_bounded
    (linesWeightOkB_nil)))))))))))))))))

end InitECandidate.Solver.LineBound.Chunk448_463

#print axioms InitECandidate.Solver.LineBound.Chunk448_463.bounded
