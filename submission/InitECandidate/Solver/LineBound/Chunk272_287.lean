import InitECandidate.Solver.LineBound.Basic
import InitECandidate.Proofs.BackendStages.FinalChunk272_287

/-! Line-length checks for the padded sections of `FinalChunk272_287.padded`
(one kernel-checked Boolean evaluation per baseline `PaddedN` shard). -/

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.LineBound.Chunk272_287
open InitECandidate.Proofs.BackendStages

theorem Padded272_bounded : secLinesWeightOkB Padded272 = true := by kernel_rfl
theorem Padded273_bounded : secLinesWeightOkB Padded273 = true := by kernel_rfl
theorem Padded274_bounded : secLinesWeightOkB Padded274 = true := by kernel_rfl
theorem Padded275_bounded : secLinesWeightOkB Padded275 = true := by kernel_rfl
theorem Padded276_bounded : secLinesWeightOkB Padded276 = true := by kernel_rfl
theorem Padded277_bounded : secLinesWeightOkB Padded277 = true := by kernel_rfl
theorem Padded278_bounded : secLinesWeightOkB Padded278 = true := by kernel_rfl
theorem Padded279_bounded : secLinesWeightOkB Padded279 = true := by kernel_rfl
theorem Padded280_bounded : secLinesWeightOkB Padded280 = true := by kernel_rfl
theorem Padded281_bounded : secLinesWeightOkB Padded281 = true := by kernel_rfl
theorem Padded282_bounded : secLinesWeightOkB Padded282 = true := by kernel_rfl
theorem Padded283_bounded : secLinesWeightOkB Padded283 = true := by kernel_rfl
theorem Padded284_bounded : secLinesWeightOkB Padded284 = true := by kernel_rfl
theorem Padded285_bounded : secLinesWeightOkB Padded285 = true := by kernel_rfl
theorem Padded286_bounded : secLinesWeightOkB Padded286 = true := by kernel_rfl
theorem Padded287_bounded : secLinesWeightOkB Padded287 = true := by kernel_rfl

theorem bounded : linesWeightOkB FinalChunk272_287.padded = true := by
  unfold FinalChunk272_287.padded
  exact (linesWeightOkB_cons Padded272_bounded
    (linesWeightOkB_cons Padded273_bounded
    (linesWeightOkB_cons Padded274_bounded
    (linesWeightOkB_cons Padded275_bounded
    (linesWeightOkB_cons Padded276_bounded
    (linesWeightOkB_cons Padded277_bounded
    (linesWeightOkB_cons Padded278_bounded
    (linesWeightOkB_cons Padded279_bounded
    (linesWeightOkB_cons Padded280_bounded
    (linesWeightOkB_cons Padded281_bounded
    (linesWeightOkB_cons Padded282_bounded
    (linesWeightOkB_cons Padded283_bounded
    (linesWeightOkB_cons Padded284_bounded
    (linesWeightOkB_cons Padded285_bounded
    (linesWeightOkB_cons Padded286_bounded
    (linesWeightOkB_cons Padded287_bounded
    (linesWeightOkB_nil)))))))))))))))))

end InitECandidate.Solver.LineBound.Chunk272_287

#print axioms InitECandidate.Solver.LineBound.Chunk272_287.bounded
