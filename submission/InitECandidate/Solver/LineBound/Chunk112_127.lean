import InitECandidate.Solver.LineBound.Basic
import InitECandidate.Proofs.BackendStages.FinalChunk112_127

/-! Line-length checks for the padded sections of `FinalChunk112_127.padded`
(one kernel-checked Boolean evaluation per baseline `PaddedN` shard). -/

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.LineBound.Chunk112_127
open InitECandidate.Proofs.BackendStages

theorem Padded112_bounded : secLinesWeightOkB Padded112 = true := by kernel_rfl
theorem Padded113_bounded : secLinesWeightOkB Padded113 = true := by kernel_rfl
theorem Padded114_bounded : secLinesWeightOkB Padded114 = true := by kernel_rfl
theorem Padded115_bounded : secLinesWeightOkB Padded115 = true := by kernel_rfl
theorem Padded116_bounded : secLinesWeightOkB Padded116 = true := by kernel_rfl
theorem Padded117_bounded : secLinesWeightOkB Padded117 = true := by kernel_rfl
theorem Padded118_bounded : secLinesWeightOkB Padded118 = true := by kernel_rfl
theorem Padded119_bounded : secLinesWeightOkB Padded119 = true := by kernel_rfl
theorem Padded120_bounded : secLinesWeightOkB Padded120 = true := by kernel_rfl
theorem Padded121_bounded : secLinesWeightOkB Padded121 = true := by kernel_rfl
theorem Padded122_bounded : secLinesWeightOkB Padded122 = true := by kernel_rfl
theorem Padded123_bounded : secLinesWeightOkB Padded123 = true := by kernel_rfl
theorem Padded124_bounded : secLinesWeightOkB Padded124 = true := by kernel_rfl
theorem Padded125_bounded : secLinesWeightOkB Padded125 = true := by kernel_rfl
theorem Padded126_bounded : secLinesWeightOkB Padded126 = true := by kernel_rfl
theorem Padded127_bounded : secLinesWeightOkB Padded127 = true := by kernel_rfl

theorem bounded : linesWeightOkB FinalChunk112_127.padded = true := by
  unfold FinalChunk112_127.padded
  exact (linesWeightOkB_cons Padded112_bounded
    (linesWeightOkB_cons Padded113_bounded
    (linesWeightOkB_cons Padded114_bounded
    (linesWeightOkB_cons Padded115_bounded
    (linesWeightOkB_cons Padded116_bounded
    (linesWeightOkB_cons Padded117_bounded
    (linesWeightOkB_cons Padded118_bounded
    (linesWeightOkB_cons Padded119_bounded
    (linesWeightOkB_cons Padded120_bounded
    (linesWeightOkB_cons Padded121_bounded
    (linesWeightOkB_cons Padded122_bounded
    (linesWeightOkB_cons Padded123_bounded
    (linesWeightOkB_cons Padded124_bounded
    (linesWeightOkB_cons Padded125_bounded
    (linesWeightOkB_cons Padded126_bounded
    (linesWeightOkB_cons Padded127_bounded
    (linesWeightOkB_nil)))))))))))))))))

end InitECandidate.Solver.LineBound.Chunk112_127

#print axioms InitECandidate.Solver.LineBound.Chunk112_127.bounded
