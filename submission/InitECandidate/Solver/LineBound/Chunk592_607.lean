import InitECandidate.Solver.LineBound.Basic
import InitECandidate.Proofs.BackendStages.FinalChunk592_607

/-! Line-length checks for the padded sections of `FinalChunk592_607.padded`
(one kernel-checked Boolean evaluation per baseline `PaddedN` shard). -/

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.LineBound.Chunk592_607
open InitECandidate.Proofs.BackendStages

theorem Padded592_bounded : secLinesWeightOkB Padded592 = true := by kernel_rfl
theorem Padded593_bounded : secLinesWeightOkB Padded593 = true := by kernel_rfl
theorem Padded594_bounded : secLinesWeightOkB Padded594 = true := by kernel_rfl
theorem Padded595_bounded : secLinesWeightOkB Padded595 = true := by kernel_rfl
theorem Padded596_bounded : secLinesWeightOkB Padded596 = true := by kernel_rfl
theorem Padded597_bounded : secLinesWeightOkB Padded597 = true := by kernel_rfl
theorem Padded598_bounded : secLinesWeightOkB Padded598 = true := by kernel_rfl
theorem Padded599_bounded : secLinesWeightOkB Padded599 = true := by kernel_rfl
theorem Padded600_bounded : secLinesWeightOkB Padded600 = true := by kernel_rfl
theorem Padded601_bounded : secLinesWeightOkB Padded601 = true := by kernel_rfl
theorem Padded602_bounded : secLinesWeightOkB Padded602 = true := by kernel_rfl
theorem Padded603_bounded : secLinesWeightOkB Padded603 = true := by kernel_rfl
theorem Padded604_bounded : secLinesWeightOkB Padded604 = true := by kernel_rfl
theorem Padded605_bounded : secLinesWeightOkB Padded605 = true := by kernel_rfl
theorem Padded606_bounded : secLinesWeightOkB Padded606 = true := by kernel_rfl
theorem Padded607_bounded : secLinesWeightOkB Padded607 = true := by kernel_rfl

theorem bounded : linesWeightOkB FinalChunk592_607.padded = true := by
  unfold FinalChunk592_607.padded
  exact (linesWeightOkB_cons Padded592_bounded
    (linesWeightOkB_cons Padded593_bounded
    (linesWeightOkB_cons Padded594_bounded
    (linesWeightOkB_cons Padded595_bounded
    (linesWeightOkB_cons Padded596_bounded
    (linesWeightOkB_cons Padded597_bounded
    (linesWeightOkB_cons Padded598_bounded
    (linesWeightOkB_cons Padded599_bounded
    (linesWeightOkB_cons Padded600_bounded
    (linesWeightOkB_cons Padded601_bounded
    (linesWeightOkB_cons Padded602_bounded
    (linesWeightOkB_cons Padded603_bounded
    (linesWeightOkB_cons Padded604_bounded
    (linesWeightOkB_cons Padded605_bounded
    (linesWeightOkB_cons Padded606_bounded
    (linesWeightOkB_cons Padded607_bounded
    (linesWeightOkB_nil)))))))))))))))))

end InitECandidate.Solver.LineBound.Chunk592_607

#print axioms InitECandidate.Solver.LineBound.Chunk592_607.bounded
