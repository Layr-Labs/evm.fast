import InitECandidate.Solver.LineBound.Basic
import InitECandidate.Proofs.BackendStages.FinalChunk832_847

/-! Line-length checks for the padded sections of `FinalChunk832_847.padded`
(one kernel-checked Boolean evaluation per baseline `PaddedN` shard). -/

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.LineBound.Chunk832_847
open InitECandidate.Proofs.BackendStages

theorem Padded832_bounded : secLinesWeightOkB Padded832 = true := by kernel_rfl
theorem Padded833_bounded : secLinesWeightOkB Padded833 = true := by kernel_rfl
theorem Padded834_bounded : secLinesWeightOkB Padded834 = true := by kernel_rfl
theorem Padded835_bounded : secLinesWeightOkB Padded835 = true := by kernel_rfl
theorem Padded836_bounded : secLinesWeightOkB Padded836 = true := by kernel_rfl
theorem Padded837_bounded : secLinesWeightOkB Padded837 = true := by kernel_rfl
theorem Padded838_bounded : secLinesWeightOkB Padded838 = true := by kernel_rfl
theorem Padded839_bounded : secLinesWeightOkB Padded839 = true := by kernel_rfl
theorem Padded840_bounded : secLinesWeightOkB Padded840 = true := by kernel_rfl
theorem Padded841_bounded : secLinesWeightOkB Padded841 = true := by kernel_rfl
theorem Padded842_bounded : secLinesWeightOkB Padded842 = true := by kernel_rfl
theorem Padded843_bounded : secLinesWeightOkB Padded843 = true := by kernel_rfl
theorem Padded844_bounded : secLinesWeightOkB Padded844 = true := by kernel_rfl
theorem Padded845_bounded : secLinesWeightOkB Padded845 = true := by kernel_rfl
theorem Padded846_bounded : secLinesWeightOkB Padded846 = true := by kernel_rfl
theorem Padded847_bounded : secLinesWeightOkB Padded847 = true := by kernel_rfl

theorem bounded : linesWeightOkB FinalChunk832_847.padded = true := by
  unfold FinalChunk832_847.padded
  exact (linesWeightOkB_cons Padded832_bounded
    (linesWeightOkB_cons Padded833_bounded
    (linesWeightOkB_cons Padded834_bounded
    (linesWeightOkB_cons Padded835_bounded
    (linesWeightOkB_cons Padded836_bounded
    (linesWeightOkB_cons Padded837_bounded
    (linesWeightOkB_cons Padded838_bounded
    (linesWeightOkB_cons Padded839_bounded
    (linesWeightOkB_cons Padded840_bounded
    (linesWeightOkB_cons Padded841_bounded
    (linesWeightOkB_cons Padded842_bounded
    (linesWeightOkB_cons Padded843_bounded
    (linesWeightOkB_cons Padded844_bounded
    (linesWeightOkB_cons Padded845_bounded
    (linesWeightOkB_cons Padded846_bounded
    (linesWeightOkB_cons Padded847_bounded
    (linesWeightOkB_nil)))))))))))))))))

end InitECandidate.Solver.LineBound.Chunk832_847

#print axioms InitECandidate.Solver.LineBound.Chunk832_847.bounded
