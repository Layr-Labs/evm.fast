import InitECandidate.Solver.LineBound.Basic
import InitECandidate.Proofs.BackendStages.FinalChunk816_831

/-! Line-length checks for the padded sections of `FinalChunk816_831.padded`
(one kernel-checked Boolean evaluation per baseline `PaddedN` shard). -/

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.LineBound.Chunk816_831
open InitECandidate.Proofs.BackendStages

theorem Padded816_bounded : secLinesWeightOkB Padded816 = true := by kernel_rfl
theorem Padded817_bounded : secLinesWeightOkB Padded817 = true := by kernel_rfl
theorem Padded818_bounded : secLinesWeightOkB Padded818 = true := by kernel_rfl
theorem Padded819_bounded : secLinesWeightOkB Padded819 = true := by kernel_rfl
theorem Padded820_bounded : secLinesWeightOkB Padded820 = true := by kernel_rfl
theorem Padded821_bounded : secLinesWeightOkB Padded821 = true := by kernel_rfl
theorem Padded822_bounded : secLinesWeightOkB Padded822 = true := by kernel_rfl
theorem Padded823_bounded : secLinesWeightOkB Padded823 = true := by kernel_rfl
theorem Padded824_bounded : secLinesWeightOkB Padded824 = true := by kernel_rfl
theorem Padded825_bounded : secLinesWeightOkB Padded825 = true := by kernel_rfl
theorem Padded826_bounded : secLinesWeightOkB Padded826 = true := by kernel_rfl
theorem Padded827_bounded : secLinesWeightOkB Padded827 = true := by kernel_rfl
theorem Padded828_bounded : secLinesWeightOkB Padded828 = true := by kernel_rfl
theorem Padded829_bounded : secLinesWeightOkB Padded829 = true := by kernel_rfl
theorem Padded830_bounded : secLinesWeightOkB Padded830 = true := by kernel_rfl
theorem Padded831_bounded : secLinesWeightOkB Padded831 = true := by kernel_rfl

theorem bounded : linesWeightOkB FinalChunk816_831.padded = true := by
  unfold FinalChunk816_831.padded
  exact (linesWeightOkB_cons Padded816_bounded
    (linesWeightOkB_cons Padded817_bounded
    (linesWeightOkB_cons Padded818_bounded
    (linesWeightOkB_cons Padded819_bounded
    (linesWeightOkB_cons Padded820_bounded
    (linesWeightOkB_cons Padded821_bounded
    (linesWeightOkB_cons Padded822_bounded
    (linesWeightOkB_cons Padded823_bounded
    (linesWeightOkB_cons Padded824_bounded
    (linesWeightOkB_cons Padded825_bounded
    (linesWeightOkB_cons Padded826_bounded
    (linesWeightOkB_cons Padded827_bounded
    (linesWeightOkB_cons Padded828_bounded
    (linesWeightOkB_cons Padded829_bounded
    (linesWeightOkB_cons Padded830_bounded
    (linesWeightOkB_cons Padded831_bounded
    (linesWeightOkB_nil)))))))))))))))))

end InitECandidate.Solver.LineBound.Chunk816_831

#print axioms InitECandidate.Solver.LineBound.Chunk816_831.bounded
