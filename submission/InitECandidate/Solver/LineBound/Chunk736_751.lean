import InitECandidate.Solver.LineBound.Basic
import InitECandidate.Proofs.BackendStages.FinalChunk736_751

/-! Line-length checks for the padded sections of `FinalChunk736_751.padded`
(one kernel-checked Boolean evaluation per baseline `PaddedN` shard). -/

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.LineBound.Chunk736_751
open InitECandidate.Proofs.BackendStages

theorem Padded736_bounded : secLinesWeightOkB Padded736 = true := by kernel_rfl
theorem Padded737_bounded : secLinesWeightOkB Padded737 = true := by kernel_rfl
theorem Padded738_bounded : secLinesWeightOkB Padded738 = true := by kernel_rfl
theorem Padded739_bounded : secLinesWeightOkB Padded739 = true := by kernel_rfl
theorem Padded740_bounded : secLinesWeightOkB Padded740 = true := by kernel_rfl
theorem Padded741_bounded : secLinesWeightOkB Padded741 = true := by kernel_rfl
theorem Padded742_bounded : secLinesWeightOkB Padded742 = true := by kernel_rfl
theorem Padded743_bounded : secLinesWeightOkB Padded743 = true := by kernel_rfl
theorem Padded744_bounded : secLinesWeightOkB Padded744 = true := by kernel_rfl
theorem Padded745_bounded : secLinesWeightOkB Padded745 = true := by kernel_rfl
theorem Padded746_bounded : secLinesWeightOkB Padded746 = true := by kernel_rfl
theorem Padded747_bounded : secLinesWeightOkB Padded747 = true := by kernel_rfl
theorem Padded748_bounded : secLinesWeightOkB Padded748 = true := by kernel_rfl
theorem Padded749_bounded : secLinesWeightOkB Padded749 = true := by kernel_rfl
theorem Padded750_bounded : secLinesWeightOkB Padded750 = true := by kernel_rfl
theorem Padded751_bounded : secLinesWeightOkB Padded751 = true := by kernel_rfl

theorem bounded : linesWeightOkB FinalChunk736_751.padded = true := by
  unfold FinalChunk736_751.padded
  exact (linesWeightOkB_cons Padded736_bounded
    (linesWeightOkB_cons Padded737_bounded
    (linesWeightOkB_cons Padded738_bounded
    (linesWeightOkB_cons Padded739_bounded
    (linesWeightOkB_cons Padded740_bounded
    (linesWeightOkB_cons Padded741_bounded
    (linesWeightOkB_cons Padded742_bounded
    (linesWeightOkB_cons Padded743_bounded
    (linesWeightOkB_cons Padded744_bounded
    (linesWeightOkB_cons Padded745_bounded
    (linesWeightOkB_cons Padded746_bounded
    (linesWeightOkB_cons Padded747_bounded
    (linesWeightOkB_cons Padded748_bounded
    (linesWeightOkB_cons Padded749_bounded
    (linesWeightOkB_cons Padded750_bounded
    (linesWeightOkB_cons Padded751_bounded
    (linesWeightOkB_nil)))))))))))))))))

end InitECandidate.Solver.LineBound.Chunk736_751

#print axioms InitECandidate.Solver.LineBound.Chunk736_751.bounded
