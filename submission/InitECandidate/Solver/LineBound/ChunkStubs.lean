import InitECandidate.Solver.LineBound.Basic
import InitECandidate.Proofs.BackendStages.FinalChunkStubs

/-! Line-length checks for the padded sections of `FinalChunkStubs.padded`
(one kernel-checked Boolean evaluation per baseline `PaddedN` shard). -/

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.LineBound.ChunkStubs
open InitECandidate.Proofs.BackendStages

theorem Padded0_bounded : secLinesWeightOkB Padded0 = true := by kernel_rfl
theorem Padded1_bounded : secLinesWeightOkB Padded1 = true := by kernel_rfl
theorem Padded2_bounded : secLinesWeightOkB Padded2 = true := by kernel_rfl
theorem Padded4_bounded : secLinesWeightOkB Padded4 = true := by kernel_rfl
theorem Padded5_bounded : secLinesWeightOkB Padded5 = true := by kernel_rfl
theorem Padded6_bounded : secLinesWeightOkB Padded6 = true := by kernel_rfl

theorem bounded : linesWeightOkB FinalChunkStubs.padded = true := by
  unfold FinalChunkStubs.padded
  exact (linesWeightOkB_cons Padded0_bounded
    (linesWeightOkB_cons Padded1_bounded
    (linesWeightOkB_cons Padded2_bounded
    (linesWeightOkB_cons Padded4_bounded
    (linesWeightOkB_cons Padded5_bounded
    (linesWeightOkB_cons Padded6_bounded
    (linesWeightOkB_nil)))))))

end InitECandidate.Solver.LineBound.ChunkStubs

#print axioms InitECandidate.Solver.LineBound.ChunkStubs.bounded
