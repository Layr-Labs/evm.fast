import InitECandidate.Solver.LineBound.Basic
import InitECandidate.Proofs.BackendStages.FinalChunk144_159

/-! Line-length checks for the padded sections of `FinalChunk144_159.padded`
(one kernel-checked Boolean evaluation per baseline `PaddedN` shard). -/

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.LineBound.Chunk144_159
open InitECandidate.Proofs.BackendStages

theorem Padded144_bounded : secLinesWeightOkB Padded144 = true := by kernel_rfl
theorem Padded145_bounded : secLinesWeightOkB Padded145 = true := by kernel_rfl
theorem Padded146_bounded : secLinesWeightOkB Padded146 = true := by kernel_rfl
theorem Padded147_bounded : secLinesWeightOkB Padded147 = true := by kernel_rfl
theorem Padded148_bounded : secLinesWeightOkB Padded148 = true := by kernel_rfl
theorem Padded149_bounded : secLinesWeightOkB Padded149 = true := by kernel_rfl
theorem Padded150_bounded : secLinesWeightOkB Padded150 = true := by kernel_rfl
theorem Padded151_bounded : secLinesWeightOkB Padded151 = true := by kernel_rfl
theorem Padded152_bounded : secLinesWeightOkB Padded152 = true := by kernel_rfl
theorem Padded153_bounded : secLinesWeightOkB Padded153 = true := by kernel_rfl
theorem Padded154_bounded : secLinesWeightOkB Padded154 = true := by kernel_rfl
theorem Padded155_bounded : secLinesWeightOkB Padded155 = true := by kernel_rfl
theorem Padded156_bounded : secLinesWeightOkB Padded156 = true := by kernel_rfl
theorem Padded157_bounded : secLinesWeightOkB Padded157 = true := by kernel_rfl
theorem Padded158_bounded : secLinesWeightOkB Padded158 = true := by kernel_rfl
theorem Padded159_bounded : secLinesWeightOkB Padded159 = true := by kernel_rfl

theorem bounded : linesWeightOkB FinalChunk144_159.padded = true := by
  unfold FinalChunk144_159.padded
  exact (linesWeightOkB_cons Padded144_bounded
    (linesWeightOkB_cons Padded145_bounded
    (linesWeightOkB_cons Padded146_bounded
    (linesWeightOkB_cons Padded147_bounded
    (linesWeightOkB_cons Padded148_bounded
    (linesWeightOkB_cons Padded149_bounded
    (linesWeightOkB_cons Padded150_bounded
    (linesWeightOkB_cons Padded151_bounded
    (linesWeightOkB_cons Padded152_bounded
    (linesWeightOkB_cons Padded153_bounded
    (linesWeightOkB_cons Padded154_bounded
    (linesWeightOkB_cons Padded155_bounded
    (linesWeightOkB_cons Padded156_bounded
    (linesWeightOkB_cons Padded157_bounded
    (linesWeightOkB_cons Padded158_bounded
    (linesWeightOkB_cons Padded159_bounded
    (linesWeightOkB_nil)))))))))))))))))

end InitECandidate.Solver.LineBound.Chunk144_159

#print axioms InitECandidate.Solver.LineBound.Chunk144_159.bounded
