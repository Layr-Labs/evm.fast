import InitECandidate.Solver.LineBound.Basic
import InitECandidate.Proofs.BackendStages.FinalChunk752_767

/-! Line-length checks for the padded sections of `FinalChunk752_767.padded`
(one kernel-checked Boolean evaluation per baseline `PaddedN` shard). -/

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.LineBound.Chunk752_767
open InitECandidate.Proofs.BackendStages

theorem Padded752_bounded : secLinesWeightOkB Padded752 = true := by kernel_rfl
theorem Padded753_bounded : secLinesWeightOkB Padded753 = true := by kernel_rfl
theorem Padded754_bounded : secLinesWeightOkB Padded754 = true := by kernel_rfl
theorem Padded755_bounded : secLinesWeightOkB Padded755 = true := by kernel_rfl
theorem Padded756_bounded : secLinesWeightOkB Padded756 = true := by kernel_rfl
theorem Padded757_bounded : secLinesWeightOkB Padded757 = true := by kernel_rfl
theorem Padded758_bounded : secLinesWeightOkB Padded758 = true := by kernel_rfl
theorem Padded759_bounded : secLinesWeightOkB Padded759 = true := by kernel_rfl
theorem Padded760_bounded : secLinesWeightOkB Padded760 = true := by kernel_rfl
theorem Padded761_bounded : secLinesWeightOkB Padded761 = true := by kernel_rfl
theorem Padded762_bounded : secLinesWeightOkB Padded762 = true := by kernel_rfl
theorem Padded763_bounded : secLinesWeightOkB Padded763 = true := by kernel_rfl
theorem Padded764_bounded : secLinesWeightOkB Padded764 = true := by kernel_rfl
theorem Padded765_bounded : secLinesWeightOkB Padded765 = true := by kernel_rfl
theorem Padded766_bounded : secLinesWeightOkB Padded766 = true := by kernel_rfl
theorem Padded767_bounded : secLinesWeightOkB Padded767 = true := by kernel_rfl

theorem bounded : linesWeightOkB FinalChunk752_767.padded = true := by
  unfold FinalChunk752_767.padded
  exact (linesWeightOkB_cons Padded752_bounded
    (linesWeightOkB_cons Padded753_bounded
    (linesWeightOkB_cons Padded754_bounded
    (linesWeightOkB_cons Padded755_bounded
    (linesWeightOkB_cons Padded756_bounded
    (linesWeightOkB_cons Padded757_bounded
    (linesWeightOkB_cons Padded758_bounded
    (linesWeightOkB_cons Padded759_bounded
    (linesWeightOkB_cons Padded760_bounded
    (linesWeightOkB_cons Padded761_bounded
    (linesWeightOkB_cons Padded762_bounded
    (linesWeightOkB_cons Padded763_bounded
    (linesWeightOkB_cons Padded764_bounded
    (linesWeightOkB_cons Padded765_bounded
    (linesWeightOkB_cons Padded766_bounded
    (linesWeightOkB_cons Padded767_bounded
    (linesWeightOkB_nil)))))))))))))))))

end InitECandidate.Solver.LineBound.Chunk752_767

#print axioms InitECandidate.Solver.LineBound.Chunk752_767.bounded
