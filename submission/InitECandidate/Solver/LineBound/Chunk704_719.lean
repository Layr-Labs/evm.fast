import InitECandidate.Solver.LineBound.Basic
import InitECandidate.Proofs.BackendStages.FinalChunk704_719

/-! Line-length checks for the padded sections of `FinalChunk704_719.padded`
(one kernel-checked Boolean evaluation per baseline `PaddedN` shard). -/

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.LineBound.Chunk704_719
open InitECandidate.Proofs.BackendStages

theorem Padded704_bounded : secLinesWeightOkB Padded704 = true := by kernel_rfl
theorem Padded705_bounded : secLinesWeightOkB Padded705 = true := by kernel_rfl
theorem Padded706_bounded : secLinesWeightOkB Padded706 = true := by kernel_rfl
theorem Padded707_bounded : secLinesWeightOkB Padded707 = true := by kernel_rfl
theorem Padded708_bounded : secLinesWeightOkB Padded708 = true := by kernel_rfl
theorem Padded709_bounded : secLinesWeightOkB Padded709 = true := by kernel_rfl
theorem Padded710_bounded : secLinesWeightOkB Padded710 = true := by kernel_rfl
theorem Padded711_bounded : secLinesWeightOkB Padded711 = true := by kernel_rfl
theorem Padded712_bounded : secLinesWeightOkB Padded712 = true := by kernel_rfl
theorem Padded713_bounded : secLinesWeightOkB Padded713 = true := by kernel_rfl
theorem Padded714_bounded : secLinesWeightOkB Padded714 = true := by kernel_rfl
theorem Padded715_bounded : secLinesWeightOkB Padded715 = true := by kernel_rfl
theorem Padded716_bounded : secLinesWeightOkB Padded716 = true := by kernel_rfl
theorem Padded717_bounded : secLinesWeightOkB Padded717 = true := by kernel_rfl
theorem Padded718_bounded : secLinesWeightOkB Padded718 = true := by kernel_rfl
theorem Padded719_bounded : secLinesWeightOkB Padded719 = true := by kernel_rfl

theorem bounded : linesWeightOkB FinalChunk704_719.padded = true := by
  unfold FinalChunk704_719.padded
  exact (linesWeightOkB_cons Padded704_bounded
    (linesWeightOkB_cons Padded705_bounded
    (linesWeightOkB_cons Padded706_bounded
    (linesWeightOkB_cons Padded707_bounded
    (linesWeightOkB_cons Padded708_bounded
    (linesWeightOkB_cons Padded709_bounded
    (linesWeightOkB_cons Padded710_bounded
    (linesWeightOkB_cons Padded711_bounded
    (linesWeightOkB_cons Padded712_bounded
    (linesWeightOkB_cons Padded713_bounded
    (linesWeightOkB_cons Padded714_bounded
    (linesWeightOkB_cons Padded715_bounded
    (linesWeightOkB_cons Padded716_bounded
    (linesWeightOkB_cons Padded717_bounded
    (linesWeightOkB_cons Padded718_bounded
    (linesWeightOkB_cons Padded719_bounded
    (linesWeightOkB_nil)))))))))))))))))

end InitECandidate.Solver.LineBound.Chunk704_719

#print axioms InitECandidate.Solver.LineBound.Chunk704_719.bounded
