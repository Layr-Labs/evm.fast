import InitECandidate.Solver.LineBound.Basic
import InitECandidate.Proofs.BackendStages.FinalChunk640_655

/-! Line-length checks for the padded sections of `FinalChunk640_655.padded`
(one kernel-checked Boolean evaluation per baseline `PaddedN` shard). -/

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.LineBound.Chunk640_655
open InitECandidate.Proofs.BackendStages

theorem Padded640_bounded : secLinesWeightOkB Padded640 = true := by kernel_rfl
theorem Padded641_bounded : secLinesWeightOkB Padded641 = true := by kernel_rfl
theorem Padded642_bounded : secLinesWeightOkB Padded642 = true := by kernel_rfl
theorem Padded643_bounded : secLinesWeightOkB Padded643 = true := by kernel_rfl
theorem Padded644_bounded : secLinesWeightOkB Padded644 = true := by kernel_rfl
theorem Padded645_bounded : secLinesWeightOkB Padded645 = true := by kernel_rfl
theorem Padded646_bounded : secLinesWeightOkB Padded646 = true := by kernel_rfl
theorem Padded647_bounded : secLinesWeightOkB Padded647 = true := by kernel_rfl
theorem Padded648_bounded : secLinesWeightOkB Padded648 = true := by kernel_rfl
theorem Padded649_bounded : secLinesWeightOkB Padded649 = true := by kernel_rfl
theorem Padded650_bounded : secLinesWeightOkB Padded650 = true := by kernel_rfl
theorem Padded651_bounded : secLinesWeightOkB Padded651 = true := by kernel_rfl
theorem Padded652_bounded : secLinesWeightOkB Padded652 = true := by kernel_rfl
theorem Padded653_bounded : secLinesWeightOkB Padded653 = true := by kernel_rfl
theorem Padded654_bounded : secLinesWeightOkB Padded654 = true := by kernel_rfl
theorem Padded655_bounded : secLinesWeightOkB Padded655 = true := by kernel_rfl

theorem bounded : linesWeightOkB FinalChunk640_655.padded = true := by
  unfold FinalChunk640_655.padded
  exact (linesWeightOkB_cons Padded640_bounded
    (linesWeightOkB_cons Padded641_bounded
    (linesWeightOkB_cons Padded642_bounded
    (linesWeightOkB_cons Padded643_bounded
    (linesWeightOkB_cons Padded644_bounded
    (linesWeightOkB_cons Padded645_bounded
    (linesWeightOkB_cons Padded646_bounded
    (linesWeightOkB_cons Padded647_bounded
    (linesWeightOkB_cons Padded648_bounded
    (linesWeightOkB_cons Padded649_bounded
    (linesWeightOkB_cons Padded650_bounded
    (linesWeightOkB_cons Padded651_bounded
    (linesWeightOkB_cons Padded652_bounded
    (linesWeightOkB_cons Padded653_bounded
    (linesWeightOkB_cons Padded654_bounded
    (linesWeightOkB_cons Padded655_bounded
    (linesWeightOkB_nil)))))))))))))))))

end InitECandidate.Solver.LineBound.Chunk640_655

#print axioms InitECandidate.Solver.LineBound.Chunk640_655.bounded
