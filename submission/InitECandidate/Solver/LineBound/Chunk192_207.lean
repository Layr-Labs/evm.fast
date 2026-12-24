import InitECandidate.Solver.LineBound.Basic
import InitECandidate.Proofs.BackendStages.FinalChunk192_207

/-! Line-length checks for the padded sections of `FinalChunk192_207.padded`
(one kernel-checked Boolean evaluation per baseline `PaddedN` shard). -/

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.LineBound.Chunk192_207
open InitECandidate.Proofs.BackendStages

theorem Padded192_bounded : secLinesWeightOkB Padded192 = true := by kernel_rfl
theorem Padded193_bounded : secLinesWeightOkB Padded193 = true := by kernel_rfl
theorem Padded194_bounded : secLinesWeightOkB Padded194 = true := by kernel_rfl
theorem Padded195_bounded : secLinesWeightOkB Padded195 = true := by kernel_rfl
theorem Padded196_bounded : secLinesWeightOkB Padded196 = true := by kernel_rfl
theorem Padded197_bounded : secLinesWeightOkB Padded197 = true := by kernel_rfl
theorem Padded198_bounded : secLinesWeightOkB Padded198 = true := by kernel_rfl
theorem Padded199_bounded : secLinesWeightOkB Padded199 = true := by kernel_rfl
theorem Padded200_bounded : secLinesWeightOkB Padded200 = true := by kernel_rfl
theorem Padded201_bounded : secLinesWeightOkB Padded201 = true := by kernel_rfl
theorem Padded202_bounded : secLinesWeightOkB Padded202 = true := by kernel_rfl
theorem Padded203_bounded : secLinesWeightOkB Padded203 = true := by kernel_rfl
theorem Padded204_bounded : secLinesWeightOkB Padded204 = true := by kernel_rfl
theorem Padded205_bounded : secLinesWeightOkB Padded205 = true := by kernel_rfl
theorem Padded206_bounded : secLinesWeightOkB Padded206 = true := by kernel_rfl
theorem Padded207_bounded : secLinesWeightOkB Padded207 = true := by kernel_rfl

theorem bounded : linesWeightOkB FinalChunk192_207.padded = true := by
  unfold FinalChunk192_207.padded
  exact (linesWeightOkB_cons Padded192_bounded
    (linesWeightOkB_cons Padded193_bounded
    (linesWeightOkB_cons Padded194_bounded
    (linesWeightOkB_cons Padded195_bounded
    (linesWeightOkB_cons Padded196_bounded
    (linesWeightOkB_cons Padded197_bounded
    (linesWeightOkB_cons Padded198_bounded
    (linesWeightOkB_cons Padded199_bounded
    (linesWeightOkB_cons Padded200_bounded
    (linesWeightOkB_cons Padded201_bounded
    (linesWeightOkB_cons Padded202_bounded
    (linesWeightOkB_cons Padded203_bounded
    (linesWeightOkB_cons Padded204_bounded
    (linesWeightOkB_cons Padded205_bounded
    (linesWeightOkB_cons Padded206_bounded
    (linesWeightOkB_cons Padded207_bounded
    (linesWeightOkB_nil)))))))))))))))))

end InitECandidate.Solver.LineBound.Chunk192_207

#print axioms InitECandidate.Solver.LineBound.Chunk192_207.bounded
