import InitECandidate.Solver.LineBound.Basic
import InitECandidate.Proofs.BackendStages.FinalChunk576_591

/-! Line-length checks for the padded sections of `FinalChunk576_591.padded`
(one kernel-checked Boolean evaluation per baseline `PaddedN` shard). -/

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.LineBound.Chunk576_591
open InitECandidate.Proofs.BackendStages

theorem Padded576_bounded : secLinesWeightOkB Padded576 = true := by kernel_rfl
theorem Padded577_bounded : secLinesWeightOkB Padded577 = true := by kernel_rfl
theorem Padded578_bounded : secLinesWeightOkB Padded578 = true := by kernel_rfl
theorem Padded579_bounded : secLinesWeightOkB Padded579 = true := by kernel_rfl
theorem Padded580_bounded : secLinesWeightOkB Padded580 = true := by kernel_rfl
theorem Padded581_bounded : secLinesWeightOkB Padded581 = true := by kernel_rfl
theorem Padded582_bounded : secLinesWeightOkB Padded582 = true := by kernel_rfl
theorem Padded583_bounded : secLinesWeightOkB Padded583 = true := by kernel_rfl
theorem Padded584_bounded : secLinesWeightOkB Padded584 = true := by kernel_rfl
theorem Padded585_bounded : secLinesWeightOkB Padded585 = true := by kernel_rfl
theorem Padded586_bounded : secLinesWeightOkB Padded586 = true := by kernel_rfl
theorem Padded587_bounded : secLinesWeightOkB Padded587 = true := by kernel_rfl
theorem Padded588_bounded : secLinesWeightOkB Padded588 = true := by kernel_rfl
theorem Padded589_bounded : secLinesWeightOkB Padded589 = true := by kernel_rfl
theorem Padded590_bounded : secLinesWeightOkB Padded590 = true := by kernel_rfl
theorem Padded591_bounded : secLinesWeightOkB Padded591 = true := by kernel_rfl

theorem bounded : linesWeightOkB FinalChunk576_591.padded = true := by
  unfold FinalChunk576_591.padded
  exact (linesWeightOkB_cons Padded576_bounded
    (linesWeightOkB_cons Padded577_bounded
    (linesWeightOkB_cons Padded578_bounded
    (linesWeightOkB_cons Padded579_bounded
    (linesWeightOkB_cons Padded580_bounded
    (linesWeightOkB_cons Padded581_bounded
    (linesWeightOkB_cons Padded582_bounded
    (linesWeightOkB_cons Padded583_bounded
    (linesWeightOkB_cons Padded584_bounded
    (linesWeightOkB_cons Padded585_bounded
    (linesWeightOkB_cons Padded586_bounded
    (linesWeightOkB_cons Padded587_bounded
    (linesWeightOkB_cons Padded588_bounded
    (linesWeightOkB_cons Padded589_bounded
    (linesWeightOkB_cons Padded590_bounded
    (linesWeightOkB_cons Padded591_bounded
    (linesWeightOkB_nil)))))))))))))))))

end InitECandidate.Solver.LineBound.Chunk576_591

#print axioms InitECandidate.Solver.LineBound.Chunk576_591.bounded
