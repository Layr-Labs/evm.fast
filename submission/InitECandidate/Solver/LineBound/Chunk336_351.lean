import InitECandidate.Solver.LineBound.Basic
import InitECandidate.Proofs.BackendStages.FinalChunk336_351

/-! Line-length checks for the padded sections of `FinalChunk336_351.padded`
(one kernel-checked Boolean evaluation per baseline `PaddedN` shard). -/

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.LineBound.Chunk336_351
open InitECandidate.Proofs.BackendStages

theorem Padded336_bounded : secLinesWeightOkB Padded336 = true := by kernel_rfl
theorem Padded337_bounded : secLinesWeightOkB Padded337 = true := by kernel_rfl
theorem Padded338_bounded : secLinesWeightOkB Padded338 = true := by kernel_rfl
theorem Padded339_bounded : secLinesWeightOkB Padded339 = true := by kernel_rfl
theorem Padded340_bounded : secLinesWeightOkB Padded340 = true := by kernel_rfl
theorem Padded341_bounded : secLinesWeightOkB Padded341 = true := by kernel_rfl
theorem Padded342_bounded : secLinesWeightOkB Padded342 = true := by kernel_rfl
theorem Padded343_bounded : secLinesWeightOkB Padded343 = true := by kernel_rfl
theorem Padded344_bounded : secLinesWeightOkB Padded344 = true := by kernel_rfl
theorem Padded345_bounded : secLinesWeightOkB Padded345 = true := by kernel_rfl
theorem Padded346_bounded : secLinesWeightOkB Padded346 = true := by kernel_rfl
theorem Padded347_bounded : secLinesWeightOkB Padded347 = true := by kernel_rfl
theorem Padded348_bounded : secLinesWeightOkB Padded348 = true := by kernel_rfl
theorem Padded349_bounded : secLinesWeightOkB Padded349 = true := by kernel_rfl
theorem Padded350_bounded : secLinesWeightOkB Padded350 = true := by kernel_rfl
theorem Padded351_bounded : secLinesWeightOkB Padded351 = true := by kernel_rfl

theorem bounded : linesWeightOkB FinalChunk336_351.padded = true := by
  unfold FinalChunk336_351.padded
  exact (linesWeightOkB_cons Padded336_bounded
    (linesWeightOkB_cons Padded337_bounded
    (linesWeightOkB_cons Padded338_bounded
    (linesWeightOkB_cons Padded339_bounded
    (linesWeightOkB_cons Padded340_bounded
    (linesWeightOkB_cons Padded341_bounded
    (linesWeightOkB_cons Padded342_bounded
    (linesWeightOkB_cons Padded343_bounded
    (linesWeightOkB_cons Padded344_bounded
    (linesWeightOkB_cons Padded345_bounded
    (linesWeightOkB_cons Padded346_bounded
    (linesWeightOkB_cons Padded347_bounded
    (linesWeightOkB_cons Padded348_bounded
    (linesWeightOkB_cons Padded349_bounded
    (linesWeightOkB_cons Padded350_bounded
    (linesWeightOkB_cons Padded351_bounded
    (linesWeightOkB_nil)))))))))))))))))

end InitECandidate.Solver.LineBound.Chunk336_351

#print axioms InitECandidate.Solver.LineBound.Chunk336_351.bounded
