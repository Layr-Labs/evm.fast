import InitECandidate.Solver.LineBound.Basic
import InitECandidate.Proofs.BackendStages.FinalChunk864_877

/-! Line-length checks for the padded sections of `FinalChunk864_877.padded`
(one kernel-checked Boolean evaluation per baseline `PaddedN` shard). -/

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.LineBound.Chunk864_877
open InitECandidate.Proofs.BackendStages

theorem Padded864_bounded : secLinesWeightOkB Padded864 = true := by kernel_rfl
theorem Padded865_bounded : secLinesWeightOkB Padded865 = true := by kernel_rfl
theorem Padded866_bounded : secLinesWeightOkB Padded866 = true := by kernel_rfl
theorem Padded867_bounded : secLinesWeightOkB Padded867 = true := by kernel_rfl
theorem Padded868_bounded : secLinesWeightOkB Padded868 = true := by kernel_rfl
theorem Padded869_bounded : secLinesWeightOkB Padded869 = true := by kernel_rfl
theorem Padded870_bounded : secLinesWeightOkB Padded870 = true := by kernel_rfl
theorem Padded871_bounded : secLinesWeightOkB Padded871 = true := by kernel_rfl
theorem Padded872_bounded : secLinesWeightOkB Padded872 = true := by kernel_rfl
theorem Padded873_bounded : secLinesWeightOkB Padded873 = true := by kernel_rfl
theorem Padded874_bounded : secLinesWeightOkB Padded874 = true := by kernel_rfl
theorem Padded875_bounded : secLinesWeightOkB Padded875 = true := by kernel_rfl
theorem Padded876_bounded : secLinesWeightOkB Padded876 = true := by kernel_rfl
theorem Padded877_bounded : secLinesWeightOkB Padded877 = true := by kernel_rfl

theorem bounded : linesWeightOkB FinalChunk864_877.padded = true := by
  unfold FinalChunk864_877.padded
  exact (linesWeightOkB_cons Padded864_bounded
    (linesWeightOkB_cons Padded865_bounded
    (linesWeightOkB_cons Padded866_bounded
    (linesWeightOkB_cons Padded867_bounded
    (linesWeightOkB_cons Padded868_bounded
    (linesWeightOkB_cons Padded869_bounded
    (linesWeightOkB_cons Padded870_bounded
    (linesWeightOkB_cons Padded871_bounded
    (linesWeightOkB_cons Padded872_bounded
    (linesWeightOkB_cons Padded873_bounded
    (linesWeightOkB_cons Padded874_bounded
    (linesWeightOkB_cons Padded875_bounded
    (linesWeightOkB_cons Padded876_bounded
    (linesWeightOkB_cons Padded877_bounded
    (linesWeightOkB_nil)))))))))))))))

end InitECandidate.Solver.LineBound.Chunk864_877

#print axioms InitECandidate.Solver.LineBound.Chunk864_877.bounded
