import InitECandidate.Solver.LineBound.Basic
import InitECandidate.Proofs.BackendStages.FinalChunk80_95

/-! Line-length checks for the padded sections of `FinalChunk80_95.padded`
(one kernel-checked Boolean evaluation per baseline `PaddedN` shard). -/

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.LineBound.Chunk80_95
open InitECandidate.Proofs.BackendStages

theorem Padded80_bounded : secLinesWeightOkB Padded80 = true := by kernel_rfl
theorem Padded81_bounded : secLinesWeightOkB Padded81 = true := by kernel_rfl
theorem Padded82_bounded : secLinesWeightOkB Padded82 = true := by kernel_rfl
theorem Padded83_bounded : secLinesWeightOkB Padded83 = true := by kernel_rfl
theorem Padded84_bounded : secLinesWeightOkB Padded84 = true := by kernel_rfl
theorem Padded85_bounded : secLinesWeightOkB Padded85 = true := by kernel_rfl
theorem Padded86_bounded : secLinesWeightOkB Padded86 = true := by kernel_rfl
theorem Padded87_bounded : secLinesWeightOkB Padded87 = true := by kernel_rfl
theorem Padded88_bounded : secLinesWeightOkB Padded88 = true := by kernel_rfl
theorem Padded89_bounded : secLinesWeightOkB Padded89 = true := by kernel_rfl
theorem Padded90_bounded : secLinesWeightOkB Padded90 = true := by kernel_rfl
theorem Padded91_bounded : secLinesWeightOkB Padded91 = true := by kernel_rfl
theorem Padded92_bounded : secLinesWeightOkB Padded92 = true := by kernel_rfl
theorem Padded93_bounded : secLinesWeightOkB Padded93 = true := by kernel_rfl
theorem Padded94_bounded : secLinesWeightOkB Padded94 = true := by kernel_rfl
theorem Padded95_bounded : secLinesWeightOkB Padded95 = true := by kernel_rfl

theorem bounded : linesWeightOkB FinalChunk80_95.padded = true := by
  unfold FinalChunk80_95.padded
  exact (linesWeightOkB_cons Padded80_bounded
    (linesWeightOkB_cons Padded81_bounded
    (linesWeightOkB_cons Padded82_bounded
    (linesWeightOkB_cons Padded83_bounded
    (linesWeightOkB_cons Padded84_bounded
    (linesWeightOkB_cons Padded85_bounded
    (linesWeightOkB_cons Padded86_bounded
    (linesWeightOkB_cons Padded87_bounded
    (linesWeightOkB_cons Padded88_bounded
    (linesWeightOkB_cons Padded89_bounded
    (linesWeightOkB_cons Padded90_bounded
    (linesWeightOkB_cons Padded91_bounded
    (linesWeightOkB_cons Padded92_bounded
    (linesWeightOkB_cons Padded93_bounded
    (linesWeightOkB_cons Padded94_bounded
    (linesWeightOkB_cons Padded95_bounded
    (linesWeightOkB_nil)))))))))))))))))

end InitECandidate.Solver.LineBound.Chunk80_95

#print axioms InitECandidate.Solver.LineBound.Chunk80_95.bounded
