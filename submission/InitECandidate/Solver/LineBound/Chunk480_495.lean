import InitECandidate.Solver.LineBound.Basic
import InitECandidate.Proofs.BackendStages.FinalChunk480_495

/-! Line-length checks for the padded sections of `FinalChunk480_495.padded`
(one kernel-checked Boolean evaluation per baseline `PaddedN` shard). -/

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.LineBound.Chunk480_495
open InitECandidate.Proofs.BackendStages

theorem Padded480_bounded : secLinesWeightOkB Padded480 = true := by kernel_rfl
theorem Padded481_bounded : secLinesWeightOkB Padded481 = true := by kernel_rfl
theorem Padded482_bounded : secLinesWeightOkB Padded482 = true := by kernel_rfl
theorem Padded483_bounded : secLinesWeightOkB Padded483 = true := by kernel_rfl
theorem Padded484_bounded : secLinesWeightOkB Padded484 = true := by kernel_rfl
theorem Padded485_bounded : secLinesWeightOkB Padded485 = true := by kernel_rfl
theorem Padded486_bounded : secLinesWeightOkB Padded486 = true := by kernel_rfl
theorem Padded487_bounded : secLinesWeightOkB Padded487 = true := by kernel_rfl
theorem Padded488_bounded : secLinesWeightOkB Padded488 = true := by kernel_rfl
theorem Padded489_bounded : secLinesWeightOkB Padded489 = true := by kernel_rfl
theorem Padded490_bounded : secLinesWeightOkB Padded490 = true := by kernel_rfl
theorem Padded491_bounded : secLinesWeightOkB Padded491 = true := by kernel_rfl
theorem Padded492_bounded : secLinesWeightOkB Padded492 = true := by kernel_rfl
theorem Padded493_bounded : secLinesWeightOkB Padded493 = true := by kernel_rfl
theorem Padded494_bounded : secLinesWeightOkB Padded494 = true := by kernel_rfl
theorem Padded495_bounded : secLinesWeightOkB Padded495 = true := by kernel_rfl

theorem bounded : linesWeightOkB FinalChunk480_495.padded = true := by
  unfold FinalChunk480_495.padded
  exact (linesWeightOkB_cons Padded480_bounded
    (linesWeightOkB_cons Padded481_bounded
    (linesWeightOkB_cons Padded482_bounded
    (linesWeightOkB_cons Padded483_bounded
    (linesWeightOkB_cons Padded484_bounded
    (linesWeightOkB_cons Padded485_bounded
    (linesWeightOkB_cons Padded486_bounded
    (linesWeightOkB_cons Padded487_bounded
    (linesWeightOkB_cons Padded488_bounded
    (linesWeightOkB_cons Padded489_bounded
    (linesWeightOkB_cons Padded490_bounded
    (linesWeightOkB_cons Padded491_bounded
    (linesWeightOkB_cons Padded492_bounded
    (linesWeightOkB_cons Padded493_bounded
    (linesWeightOkB_cons Padded494_bounded
    (linesWeightOkB_cons Padded495_bounded
    (linesWeightOkB_nil)))))))))))))))))

end InitECandidate.Solver.LineBound.Chunk480_495

#print axioms InitECandidate.Solver.LineBound.Chunk480_495.bounded
