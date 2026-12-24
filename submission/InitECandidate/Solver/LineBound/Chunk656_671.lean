import InitECandidate.Solver.LineBound.Basic
import InitECandidate.Proofs.BackendStages.FinalChunk656_671

/-! Line-length checks for the padded sections of `FinalChunk656_671.padded`
(one kernel-checked Boolean evaluation per baseline `PaddedN` shard). -/

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.LineBound.Chunk656_671
open InitECandidate.Proofs.BackendStages

theorem Padded656_bounded : secLinesWeightOkB Padded656 = true := by kernel_rfl
theorem Padded657_bounded : secLinesWeightOkB Padded657 = true := by kernel_rfl
theorem Padded658_bounded : secLinesWeightOkB Padded658 = true := by kernel_rfl
theorem Padded659_bounded : secLinesWeightOkB Padded659 = true := by kernel_rfl
theorem Padded660_bounded : secLinesWeightOkB Padded660 = true := by kernel_rfl
theorem Padded661_bounded : secLinesWeightOkB Padded661 = true := by kernel_rfl
theorem Padded662_bounded : secLinesWeightOkB Padded662 = true := by kernel_rfl
theorem Padded663_bounded : secLinesWeightOkB Padded663 = true := by kernel_rfl
theorem Padded664_bounded : secLinesWeightOkB Padded664 = true := by kernel_rfl
theorem Padded665_bounded : secLinesWeightOkB Padded665 = true := by kernel_rfl
theorem Padded666_bounded : secLinesWeightOkB Padded666 = true := by kernel_rfl
theorem Padded667_bounded : secLinesWeightOkB Padded667 = true := by kernel_rfl
theorem Padded668_bounded : secLinesWeightOkB Padded668 = true := by kernel_rfl
theorem Padded669_bounded : secLinesWeightOkB Padded669 = true := by kernel_rfl
theorem Padded670_bounded : secLinesWeightOkB Padded670 = true := by kernel_rfl
theorem Padded671_bounded : secLinesWeightOkB Padded671 = true := by kernel_rfl

theorem bounded : linesWeightOkB FinalChunk656_671.padded = true := by
  unfold FinalChunk656_671.padded
  exact (linesWeightOkB_cons Padded656_bounded
    (linesWeightOkB_cons Padded657_bounded
    (linesWeightOkB_cons Padded658_bounded
    (linesWeightOkB_cons Padded659_bounded
    (linesWeightOkB_cons Padded660_bounded
    (linesWeightOkB_cons Padded661_bounded
    (linesWeightOkB_cons Padded662_bounded
    (linesWeightOkB_cons Padded663_bounded
    (linesWeightOkB_cons Padded664_bounded
    (linesWeightOkB_cons Padded665_bounded
    (linesWeightOkB_cons Padded666_bounded
    (linesWeightOkB_cons Padded667_bounded
    (linesWeightOkB_cons Padded668_bounded
    (linesWeightOkB_cons Padded669_bounded
    (linesWeightOkB_cons Padded670_bounded
    (linesWeightOkB_cons Padded671_bounded
    (linesWeightOkB_nil)))))))))))))))))

end InitECandidate.Solver.LineBound.Chunk656_671

#print axioms InitECandidate.Solver.LineBound.Chunk656_671.bounded
