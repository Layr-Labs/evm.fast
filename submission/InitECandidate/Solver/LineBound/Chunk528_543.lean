import InitECandidate.Solver.LineBound.Basic
import InitECandidate.Proofs.BackendStages.FinalChunk528_543

/-! Line-length checks for the padded sections of `FinalChunk528_543.padded`
(one kernel-checked Boolean evaluation per baseline `PaddedN` shard). -/

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.LineBound.Chunk528_543
open InitECandidate.Proofs.BackendStages

theorem Padded528_bounded : secLinesWeightOkB Padded528 = true := by kernel_rfl
theorem Padded529_bounded : secLinesWeightOkB Padded529 = true := by kernel_rfl
theorem Padded530_bounded : secLinesWeightOkB Padded530 = true := by kernel_rfl
theorem Padded531_bounded : secLinesWeightOkB Padded531 = true := by kernel_rfl
theorem Padded532_bounded : secLinesWeightOkB Padded532 = true := by kernel_rfl
theorem Padded533_bounded : secLinesWeightOkB Padded533 = true := by kernel_rfl
theorem Padded534_bounded : secLinesWeightOkB Padded534 = true := by kernel_rfl
theorem Padded535_bounded : secLinesWeightOkB Padded535 = true := by kernel_rfl
theorem Padded536_bounded : secLinesWeightOkB Padded536 = true := by kernel_rfl
theorem Padded537_bounded : secLinesWeightOkB Padded537 = true := by kernel_rfl
theorem Padded538_bounded : secLinesWeightOkB Padded538 = true := by kernel_rfl
theorem Padded539_bounded : secLinesWeightOkB Padded539 = true := by kernel_rfl
theorem Padded540_bounded : secLinesWeightOkB Padded540 = true := by kernel_rfl
theorem Padded541_bounded : secLinesWeightOkB Padded541 = true := by kernel_rfl
theorem Padded542_bounded : secLinesWeightOkB Padded542 = true := by kernel_rfl
theorem Padded543_bounded : secLinesWeightOkB Padded543 = true := by kernel_rfl

theorem bounded : linesWeightOkB FinalChunk528_543.padded = true := by
  unfold FinalChunk528_543.padded
  exact (linesWeightOkB_cons Padded528_bounded
    (linesWeightOkB_cons Padded529_bounded
    (linesWeightOkB_cons Padded530_bounded
    (linesWeightOkB_cons Padded531_bounded
    (linesWeightOkB_cons Padded532_bounded
    (linesWeightOkB_cons Padded533_bounded
    (linesWeightOkB_cons Padded534_bounded
    (linesWeightOkB_cons Padded535_bounded
    (linesWeightOkB_cons Padded536_bounded
    (linesWeightOkB_cons Padded537_bounded
    (linesWeightOkB_cons Padded538_bounded
    (linesWeightOkB_cons Padded539_bounded
    (linesWeightOkB_cons Padded540_bounded
    (linesWeightOkB_cons Padded541_bounded
    (linesWeightOkB_cons Padded542_bounded
    (linesWeightOkB_cons Padded543_bounded
    (linesWeightOkB_nil)))))))))))))))))

end InitECandidate.Solver.LineBound.Chunk528_543

#print axioms InitECandidate.Solver.LineBound.Chunk528_543.bounded
