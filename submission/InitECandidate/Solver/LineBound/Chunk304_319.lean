import InitECandidate.Solver.LineBound.Basic
import InitECandidate.Proofs.BackendStages.FinalChunk304_319

/-! Line-length checks for the padded sections of `FinalChunk304_319.padded`
(one kernel-checked Boolean evaluation per baseline `PaddedN` shard). -/

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.LineBound.Chunk304_319
open InitECandidate.Proofs.BackendStages

theorem Padded304_bounded : secLinesWeightOkB Padded304 = true := by kernel_rfl
theorem Padded305_bounded : secLinesWeightOkB Padded305 = true := by kernel_rfl
theorem Padded306_bounded : secLinesWeightOkB Padded306 = true := by kernel_rfl
theorem Padded307_bounded : secLinesWeightOkB Padded307 = true := by kernel_rfl
theorem Padded308_bounded : secLinesWeightOkB Padded308 = true := by kernel_rfl
theorem Padded309_bounded : secLinesWeightOkB Padded309 = true := by kernel_rfl
theorem Padded310_bounded : secLinesWeightOkB Padded310 = true := by kernel_rfl
theorem Padded311_bounded : secLinesWeightOkB Padded311 = true := by kernel_rfl
theorem Padded312_bounded : secLinesWeightOkB Padded312 = true := by kernel_rfl
theorem Padded313_bounded : secLinesWeightOkB Padded313 = true := by kernel_rfl
theorem Padded314_bounded : secLinesWeightOkB Padded314 = true := by kernel_rfl
theorem Padded315_bounded : secLinesWeightOkB Padded315 = true := by kernel_rfl
theorem Padded316_bounded : secLinesWeightOkB Padded316 = true := by kernel_rfl
theorem Padded317_bounded : secLinesWeightOkB Padded317 = true := by kernel_rfl
theorem Padded318_bounded : secLinesWeightOkB Padded318 = true := by kernel_rfl
theorem Padded319_bounded : secLinesWeightOkB Padded319 = true := by kernel_rfl

theorem bounded : linesWeightOkB FinalChunk304_319.padded = true := by
  unfold FinalChunk304_319.padded
  exact (linesWeightOkB_cons Padded304_bounded
    (linesWeightOkB_cons Padded305_bounded
    (linesWeightOkB_cons Padded306_bounded
    (linesWeightOkB_cons Padded307_bounded
    (linesWeightOkB_cons Padded308_bounded
    (linesWeightOkB_cons Padded309_bounded
    (linesWeightOkB_cons Padded310_bounded
    (linesWeightOkB_cons Padded311_bounded
    (linesWeightOkB_cons Padded312_bounded
    (linesWeightOkB_cons Padded313_bounded
    (linesWeightOkB_cons Padded314_bounded
    (linesWeightOkB_cons Padded315_bounded
    (linesWeightOkB_cons Padded316_bounded
    (linesWeightOkB_cons Padded317_bounded
    (linesWeightOkB_cons Padded318_bounded
    (linesWeightOkB_cons Padded319_bounded
    (linesWeightOkB_nil)))))))))))))))))

end InitECandidate.Solver.LineBound.Chunk304_319

#print axioms InitECandidate.Solver.LineBound.Chunk304_319.bounded
