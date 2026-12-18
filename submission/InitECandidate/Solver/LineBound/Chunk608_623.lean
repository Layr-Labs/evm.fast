import InitECandidate.Solver.LineBound.Basic
import InitECandidate.Proofs.BackendStages.FinalChunk608_623

/-! Line-length checks for the padded sections of `FinalChunk608_623.padded`
(one kernel-checked Boolean evaluation per baseline `PaddedN` shard). -/

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.LineBound.Chunk608_623
open InitECandidate.Proofs.BackendStages

theorem Padded608_bounded : secLinesWeightOkB Padded608 = true := by kernel_rfl
theorem Padded609_bounded : secLinesWeightOkB Padded609 = true := by kernel_rfl
theorem Padded610_bounded : secLinesWeightOkB Padded610 = true := by kernel_rfl
theorem Padded611_bounded : secLinesWeightOkB Padded611 = true := by kernel_rfl
theorem Padded612_bounded : secLinesWeightOkB Padded612 = true := by kernel_rfl
theorem Padded613_bounded : secLinesWeightOkB Padded613 = true := by kernel_rfl
theorem Padded614_bounded : secLinesWeightOkB Padded614 = true := by kernel_rfl
theorem Padded615_bounded : secLinesWeightOkB Padded615 = true := by kernel_rfl
theorem Padded616_bounded : secLinesWeightOkB Padded616 = true := by kernel_rfl
theorem Padded617_bounded : secLinesWeightOkB Padded617 = true := by kernel_rfl
theorem Padded618_bounded : secLinesWeightOkB Padded618 = true := by kernel_rfl
theorem Padded619_bounded : secLinesWeightOkB Padded619 = true := by kernel_rfl
theorem Padded620_bounded : secLinesWeightOkB Padded620 = true := by kernel_rfl
theorem Padded621_bounded : secLinesWeightOkB Padded621 = true := by kernel_rfl
theorem Padded622_bounded : secLinesWeightOkB Padded622 = true := by kernel_rfl
theorem Padded623_bounded : secLinesWeightOkB Padded623 = true := by kernel_rfl

theorem bounded : linesWeightOkB FinalChunk608_623.padded = true := by
  unfold FinalChunk608_623.padded
  exact (linesWeightOkB_cons Padded608_bounded
    (linesWeightOkB_cons Padded609_bounded
    (linesWeightOkB_cons Padded610_bounded
    (linesWeightOkB_cons Padded611_bounded
    (linesWeightOkB_cons Padded612_bounded
    (linesWeightOkB_cons Padded613_bounded
    (linesWeightOkB_cons Padded614_bounded
    (linesWeightOkB_cons Padded615_bounded
    (linesWeightOkB_cons Padded616_bounded
    (linesWeightOkB_cons Padded617_bounded
    (linesWeightOkB_cons Padded618_bounded
    (linesWeightOkB_cons Padded619_bounded
    (linesWeightOkB_cons Padded620_bounded
    (linesWeightOkB_cons Padded621_bounded
    (linesWeightOkB_cons Padded622_bounded
    (linesWeightOkB_cons Padded623_bounded
    (linesWeightOkB_nil)))))))))))))))))

end InitECandidate.Solver.LineBound.Chunk608_623

#print axioms InitECandidate.Solver.LineBound.Chunk608_623.bounded
