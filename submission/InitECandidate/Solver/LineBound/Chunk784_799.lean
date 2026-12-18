import InitECandidate.Solver.LineBound.Basic
import InitECandidate.Proofs.BackendStages.FinalChunk784_799

/-! Line-length checks for the padded sections of `FinalChunk784_799.padded`
(one kernel-checked Boolean evaluation per baseline `PaddedN` shard). -/

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.LineBound.Chunk784_799
open InitECandidate.Proofs.BackendStages

theorem Padded784_bounded : secLinesWeightOkB Padded784 = true := by kernel_rfl
theorem Padded785_bounded : secLinesWeightOkB Padded785 = true := by kernel_rfl
theorem Padded786_bounded : secLinesWeightOkB Padded786 = true := by kernel_rfl
theorem Padded787_bounded : secLinesWeightOkB Padded787 = true := by kernel_rfl
theorem Padded788_bounded : secLinesWeightOkB Padded788 = true := by kernel_rfl
theorem Padded789_bounded : secLinesWeightOkB Padded789 = true := by kernel_rfl
theorem Padded790_bounded : secLinesWeightOkB Padded790 = true := by kernel_rfl
theorem Padded791_bounded : secLinesWeightOkB Padded791 = true := by kernel_rfl
theorem Padded792_bounded : secLinesWeightOkB Padded792 = true := by kernel_rfl
theorem Padded793_bounded : secLinesWeightOkB Padded793 = true := by kernel_rfl
theorem Padded794_bounded : secLinesWeightOkB Padded794 = true := by kernel_rfl
theorem Padded795_bounded : secLinesWeightOkB Padded795 = true := by kernel_rfl
theorem Padded796_bounded : secLinesWeightOkB Padded796 = true := by kernel_rfl
theorem Padded797_bounded : secLinesWeightOkB Padded797 = true := by kernel_rfl
theorem Padded798_bounded : secLinesWeightOkB Padded798 = true := by kernel_rfl
theorem Padded799_bounded : secLinesWeightOkB Padded799 = true := by kernel_rfl

theorem bounded : linesWeightOkB FinalChunk784_799.padded = true := by
  unfold FinalChunk784_799.padded
  exact (linesWeightOkB_cons Padded784_bounded
    (linesWeightOkB_cons Padded785_bounded
    (linesWeightOkB_cons Padded786_bounded
    (linesWeightOkB_cons Padded787_bounded
    (linesWeightOkB_cons Padded788_bounded
    (linesWeightOkB_cons Padded789_bounded
    (linesWeightOkB_cons Padded790_bounded
    (linesWeightOkB_cons Padded791_bounded
    (linesWeightOkB_cons Padded792_bounded
    (linesWeightOkB_cons Padded793_bounded
    (linesWeightOkB_cons Padded794_bounded
    (linesWeightOkB_cons Padded795_bounded
    (linesWeightOkB_cons Padded796_bounded
    (linesWeightOkB_cons Padded797_bounded
    (linesWeightOkB_cons Padded798_bounded
    (linesWeightOkB_cons Padded799_bounded
    (linesWeightOkB_nil)))))))))))))))))

end InitECandidate.Solver.LineBound.Chunk784_799

#print axioms InitECandidate.Solver.LineBound.Chunk784_799.bounded
