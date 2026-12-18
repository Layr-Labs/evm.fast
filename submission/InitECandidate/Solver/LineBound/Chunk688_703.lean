import InitECandidate.Solver.LineBound.Basic
import InitECandidate.Proofs.BackendStages.FinalChunk688_703

/-! Line-length checks for the padded sections of `FinalChunk688_703.padded`
(one kernel-checked Boolean evaluation per baseline `PaddedN` shard). -/

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.LineBound.Chunk688_703
open InitECandidate.Proofs.BackendStages

theorem Padded688_bounded : secLinesWeightOkB Padded688 = true := by kernel_rfl
theorem Padded689_bounded : secLinesWeightOkB Padded689 = true := by kernel_rfl
theorem Padded690_bounded : secLinesWeightOkB Padded690 = true := by kernel_rfl
theorem Padded691_bounded : secLinesWeightOkB Padded691 = true := by kernel_rfl
theorem Padded692_bounded : secLinesWeightOkB Padded692 = true := by kernel_rfl
theorem Padded693_bounded : secLinesWeightOkB Padded693 = true := by kernel_rfl
theorem Padded694_bounded : secLinesWeightOkB Padded694 = true := by kernel_rfl
theorem Padded695_bounded : secLinesWeightOkB Padded695 = true := by kernel_rfl
theorem Padded696_bounded : secLinesWeightOkB Padded696 = true := by kernel_rfl
theorem Padded697_bounded : secLinesWeightOkB Padded697 = true := by kernel_rfl
theorem Padded698_bounded : secLinesWeightOkB Padded698 = true := by kernel_rfl
theorem Padded699_bounded : secLinesWeightOkB Padded699 = true := by kernel_rfl
theorem Padded700_bounded : secLinesWeightOkB Padded700 = true := by kernel_rfl
theorem Padded701_bounded : secLinesWeightOkB Padded701 = true := by kernel_rfl
theorem Padded702_bounded : secLinesWeightOkB Padded702 = true := by kernel_rfl
theorem Padded703_bounded : secLinesWeightOkB Padded703 = true := by kernel_rfl

theorem bounded : linesWeightOkB FinalChunk688_703.padded = true := by
  unfold FinalChunk688_703.padded
  exact (linesWeightOkB_cons Padded688_bounded
    (linesWeightOkB_cons Padded689_bounded
    (linesWeightOkB_cons Padded690_bounded
    (linesWeightOkB_cons Padded691_bounded
    (linesWeightOkB_cons Padded692_bounded
    (linesWeightOkB_cons Padded693_bounded
    (linesWeightOkB_cons Padded694_bounded
    (linesWeightOkB_cons Padded695_bounded
    (linesWeightOkB_cons Padded696_bounded
    (linesWeightOkB_cons Padded697_bounded
    (linesWeightOkB_cons Padded698_bounded
    (linesWeightOkB_cons Padded699_bounded
    (linesWeightOkB_cons Padded700_bounded
    (linesWeightOkB_cons Padded701_bounded
    (linesWeightOkB_cons Padded702_bounded
    (linesWeightOkB_cons Padded703_bounded
    (linesWeightOkB_nil)))))))))))))))))

end InitECandidate.Solver.LineBound.Chunk688_703

#print axioms InitECandidate.Solver.LineBound.Chunk688_703.bounded
