import InitECandidate.Solver.LineBound.Basic
import InitECandidate.Proofs.BackendStages.FinalChunk768_783

/-! Line-length checks for the padded sections of `FinalChunk768_783.padded`
(one kernel-checked Boolean evaluation per baseline `PaddedN` shard). -/

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.LineBound.Chunk768_783
open InitECandidate.Proofs.BackendStages

theorem Padded768_bounded : secLinesWeightOkB Padded768 = true := by kernel_rfl
theorem Padded769_bounded : secLinesWeightOkB Padded769 = true := by kernel_rfl
theorem Padded770_bounded : secLinesWeightOkB Padded770 = true := by kernel_rfl
theorem Padded771_bounded : secLinesWeightOkB Padded771 = true := by kernel_rfl
theorem Padded772_bounded : secLinesWeightOkB Padded772 = true := by kernel_rfl
theorem Padded773_bounded : secLinesWeightOkB Padded773 = true := by kernel_rfl
theorem Padded774_bounded : secLinesWeightOkB Padded774 = true := by kernel_rfl
theorem Padded775_bounded : secLinesWeightOkB Padded775 = true := by kernel_rfl
theorem Padded776_bounded : secLinesWeightOkB Padded776 = true := by kernel_rfl
theorem Padded777_bounded : secLinesWeightOkB Padded777 = true := by kernel_rfl
theorem Padded778_bounded : secLinesWeightOkB Padded778 = true := by kernel_rfl
theorem Padded779_bounded : secLinesWeightOkB Padded779 = true := by kernel_rfl
theorem Padded780_bounded : secLinesWeightOkB Padded780 = true := by kernel_rfl
theorem Padded781_bounded : secLinesWeightOkB Padded781 = true := by kernel_rfl
theorem Padded782_bounded : secLinesWeightOkB Padded782 = true := by kernel_rfl
theorem Padded783_bounded : secLinesWeightOkB Padded783 = true := by kernel_rfl

theorem bounded : linesWeightOkB FinalChunk768_783.padded = true := by
  unfold FinalChunk768_783.padded
  exact (linesWeightOkB_cons Padded768_bounded
    (linesWeightOkB_cons Padded769_bounded
    (linesWeightOkB_cons Padded770_bounded
    (linesWeightOkB_cons Padded771_bounded
    (linesWeightOkB_cons Padded772_bounded
    (linesWeightOkB_cons Padded773_bounded
    (linesWeightOkB_cons Padded774_bounded
    (linesWeightOkB_cons Padded775_bounded
    (linesWeightOkB_cons Padded776_bounded
    (linesWeightOkB_cons Padded777_bounded
    (linesWeightOkB_cons Padded778_bounded
    (linesWeightOkB_cons Padded779_bounded
    (linesWeightOkB_cons Padded780_bounded
    (linesWeightOkB_cons Padded781_bounded
    (linesWeightOkB_cons Padded782_bounded
    (linesWeightOkB_cons Padded783_bounded
    (linesWeightOkB_nil)))))))))))))))))

end InitECandidate.Solver.LineBound.Chunk768_783

#print axioms InitECandidate.Solver.LineBound.Chunk768_783.bounded
