import InitECandidate.Solver.LineBound.Basic
import InitECandidate.Proofs.BackendStages.FinalChunk800_815

/-! Line-length checks for the padded sections of `FinalChunk800_815.padded`
(one kernel-checked Boolean evaluation per baseline `PaddedN` shard). -/

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.LineBound.Chunk800_815
open InitECandidate.Proofs.BackendStages

theorem Padded800_bounded : secLinesWeightOkB Padded800 = true := by kernel_rfl
theorem Padded801_bounded : secLinesWeightOkB Padded801 = true := by kernel_rfl
theorem Padded802_bounded : secLinesWeightOkB Padded802 = true := by kernel_rfl
theorem Padded803_bounded : secLinesWeightOkB Padded803 = true := by kernel_rfl
theorem Padded804_bounded : secLinesWeightOkB Padded804 = true := by kernel_rfl
theorem Padded805_bounded : secLinesWeightOkB Padded805 = true := by kernel_rfl
theorem Padded806_bounded : secLinesWeightOkB Padded806 = true := by kernel_rfl
theorem Padded807_bounded : secLinesWeightOkB Padded807 = true := by kernel_rfl
theorem Padded808_bounded : secLinesWeightOkB Padded808 = true := by kernel_rfl
theorem Padded809_bounded : secLinesWeightOkB Padded809 = true := by kernel_rfl
theorem Padded810_bounded : secLinesWeightOkB Padded810 = true := by kernel_rfl
theorem Padded811_bounded : secLinesWeightOkB Padded811 = true := by kernel_rfl
theorem Padded812_bounded : secLinesWeightOkB Padded812 = true := by kernel_rfl
theorem Padded813_bounded : secLinesWeightOkB Padded813 = true := by kernel_rfl
theorem Padded814_bounded : secLinesWeightOkB Padded814 = true := by kernel_rfl
theorem Padded815_bounded : secLinesWeightOkB Padded815 = true := by kernel_rfl

theorem bounded : linesWeightOkB FinalChunk800_815.padded = true := by
  unfold FinalChunk800_815.padded
  exact (linesWeightOkB_cons Padded800_bounded
    (linesWeightOkB_cons Padded801_bounded
    (linesWeightOkB_cons Padded802_bounded
    (linesWeightOkB_cons Padded803_bounded
    (linesWeightOkB_cons Padded804_bounded
    (linesWeightOkB_cons Padded805_bounded
    (linesWeightOkB_cons Padded806_bounded
    (linesWeightOkB_cons Padded807_bounded
    (linesWeightOkB_cons Padded808_bounded
    (linesWeightOkB_cons Padded809_bounded
    (linesWeightOkB_cons Padded810_bounded
    (linesWeightOkB_cons Padded811_bounded
    (linesWeightOkB_cons Padded812_bounded
    (linesWeightOkB_cons Padded813_bounded
    (linesWeightOkB_cons Padded814_bounded
    (linesWeightOkB_cons Padded815_bounded
    (linesWeightOkB_nil)))))))))))))))))

end InitECandidate.Solver.LineBound.Chunk800_815

#print axioms InitECandidate.Solver.LineBound.Chunk800_815.bounded
