import InitECandidate.Solver.LineBound.Basic
import InitECandidate.Proofs.BackendStages.FinalChunk672_687

/-! Line-length checks for the padded sections of `FinalChunk672_687.padded`
(one kernel-checked Boolean evaluation per baseline `PaddedN` shard). -/

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.LineBound.Chunk672_687
open InitECandidate.Proofs.BackendStages

theorem Padded672_bounded : secLinesWeightOkB Padded672 = true := by kernel_rfl
theorem Padded673_bounded : secLinesWeightOkB Padded673 = true := by kernel_rfl
theorem Padded674_bounded : secLinesWeightOkB Padded674 = true := by kernel_rfl
theorem Padded675_bounded : secLinesWeightOkB Padded675 = true := by kernel_rfl
theorem Padded676_bounded : secLinesWeightOkB Padded676 = true := by kernel_rfl
theorem Padded677_bounded : secLinesWeightOkB Padded677 = true := by kernel_rfl
theorem Padded678_bounded : secLinesWeightOkB Padded678 = true := by kernel_rfl
theorem Padded679_bounded : secLinesWeightOkB Padded679 = true := by kernel_rfl
theorem Padded680_bounded : secLinesWeightOkB Padded680 = true := by kernel_rfl
theorem Padded681_bounded : secLinesWeightOkB Padded681 = true := by kernel_rfl
theorem Padded682_bounded : secLinesWeightOkB Padded682 = true := by kernel_rfl
theorem Padded683_bounded : secLinesWeightOkB Padded683 = true := by kernel_rfl
theorem Padded684_bounded : secLinesWeightOkB Padded684 = true := by kernel_rfl
theorem Padded685_bounded : secLinesWeightOkB Padded685 = true := by kernel_rfl
theorem Padded686_bounded : secLinesWeightOkB Padded686 = true := by kernel_rfl
theorem Padded687_bounded : secLinesWeightOkB Padded687 = true := by kernel_rfl

theorem bounded : linesWeightOkB FinalChunk672_687.padded = true := by
  unfold FinalChunk672_687.padded
  exact (linesWeightOkB_cons Padded672_bounded
    (linesWeightOkB_cons Padded673_bounded
    (linesWeightOkB_cons Padded674_bounded
    (linesWeightOkB_cons Padded675_bounded
    (linesWeightOkB_cons Padded676_bounded
    (linesWeightOkB_cons Padded677_bounded
    (linesWeightOkB_cons Padded678_bounded
    (linesWeightOkB_cons Padded679_bounded
    (linesWeightOkB_cons Padded680_bounded
    (linesWeightOkB_cons Padded681_bounded
    (linesWeightOkB_cons Padded682_bounded
    (linesWeightOkB_cons Padded683_bounded
    (linesWeightOkB_cons Padded684_bounded
    (linesWeightOkB_cons Padded685_bounded
    (linesWeightOkB_cons Padded686_bounded
    (linesWeightOkB_cons Padded687_bounded
    (linesWeightOkB_nil)))))))))))))))))

end InitECandidate.Solver.LineBound.Chunk672_687

#print axioms InitECandidate.Solver.LineBound.Chunk672_687.bounded
