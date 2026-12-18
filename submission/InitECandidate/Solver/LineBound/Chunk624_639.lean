import InitECandidate.Solver.LineBound.Basic
import InitECandidate.Proofs.BackendStages.FinalChunk624_639

/-! Line-length checks for the padded sections of `FinalChunk624_639.padded`
(one kernel-checked Boolean evaluation per baseline `PaddedN` shard). -/

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.LineBound.Chunk624_639
open InitECandidate.Proofs.BackendStages

theorem Padded624_bounded : secLinesWeightOkB Padded624 = true := by kernel_rfl
theorem Padded625_bounded : secLinesWeightOkB Padded625 = true := by kernel_rfl
theorem Padded626_bounded : secLinesWeightOkB Padded626 = true := by kernel_rfl
theorem Padded627_bounded : secLinesWeightOkB Padded627 = true := by kernel_rfl
theorem Padded628_bounded : secLinesWeightOkB Padded628 = true := by kernel_rfl
theorem Padded629_bounded : secLinesWeightOkB Padded629 = true := by kernel_rfl
theorem Padded630_bounded : secLinesWeightOkB Padded630 = true := by kernel_rfl
theorem Padded631_bounded : secLinesWeightOkB Padded631 = true := by kernel_rfl
theorem Padded632_bounded : secLinesWeightOkB Padded632 = true := by kernel_rfl
theorem Padded633_bounded : secLinesWeightOkB Padded633 = true := by kernel_rfl
theorem Padded634_bounded : secLinesWeightOkB Padded634 = true := by kernel_rfl
theorem Padded635_bounded : secLinesWeightOkB Padded635 = true := by kernel_rfl
theorem Padded636_bounded : secLinesWeightOkB Padded636 = true := by kernel_rfl
theorem Padded637_bounded : secLinesWeightOkB Padded637 = true := by kernel_rfl
theorem Padded638_bounded : secLinesWeightOkB Padded638 = true := by kernel_rfl
theorem Padded639_bounded : secLinesWeightOkB Padded639 = true := by kernel_rfl

theorem bounded : linesWeightOkB FinalChunk624_639.padded = true := by
  unfold FinalChunk624_639.padded
  exact (linesWeightOkB_cons Padded624_bounded
    (linesWeightOkB_cons Padded625_bounded
    (linesWeightOkB_cons Padded626_bounded
    (linesWeightOkB_cons Padded627_bounded
    (linesWeightOkB_cons Padded628_bounded
    (linesWeightOkB_cons Padded629_bounded
    (linesWeightOkB_cons Padded630_bounded
    (linesWeightOkB_cons Padded631_bounded
    (linesWeightOkB_cons Padded632_bounded
    (linesWeightOkB_cons Padded633_bounded
    (linesWeightOkB_cons Padded634_bounded
    (linesWeightOkB_cons Padded635_bounded
    (linesWeightOkB_cons Padded636_bounded
    (linesWeightOkB_cons Padded637_bounded
    (linesWeightOkB_cons Padded638_bounded
    (linesWeightOkB_cons Padded639_bounded
    (linesWeightOkB_nil)))))))))))))))))

end InitECandidate.Solver.LineBound.Chunk624_639

#print axioms InitECandidate.Solver.LineBound.Chunk624_639.bounded
