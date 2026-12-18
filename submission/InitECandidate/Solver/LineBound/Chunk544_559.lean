import InitECandidate.Solver.LineBound.Basic
import InitECandidate.Proofs.BackendStages.FinalChunk544_559

/-! Line-length checks for the padded sections of `FinalChunk544_559.padded`
(one kernel-checked Boolean evaluation per baseline `PaddedN` shard). -/

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.LineBound.Chunk544_559
open InitECandidate.Proofs.BackendStages

theorem Padded544_bounded : secLinesWeightOkB Padded544 = true := by kernel_rfl
theorem Padded545_bounded : secLinesWeightOkB Padded545 = true := by kernel_rfl
theorem Padded546_bounded : secLinesWeightOkB Padded546 = true := by kernel_rfl
theorem Padded547_bounded : secLinesWeightOkB Padded547 = true := by kernel_rfl
theorem Padded548_bounded : secLinesWeightOkB Padded548 = true := by kernel_rfl
theorem Padded549_bounded : secLinesWeightOkB Padded549 = true := by kernel_rfl
theorem Padded550_bounded : secLinesWeightOkB Padded550 = true := by kernel_rfl
theorem Padded551_bounded : secLinesWeightOkB Padded551 = true := by kernel_rfl
theorem Padded552_bounded : secLinesWeightOkB Padded552 = true := by kernel_rfl
theorem Padded553_bounded : secLinesWeightOkB Padded553 = true := by kernel_rfl
theorem Padded554_bounded : secLinesWeightOkB Padded554 = true := by kernel_rfl
theorem Padded555_bounded : secLinesWeightOkB Padded555 = true := by kernel_rfl
theorem Padded556_bounded : secLinesWeightOkB Padded556 = true := by kernel_rfl
theorem Padded557_bounded : secLinesWeightOkB Padded557 = true := by kernel_rfl
theorem Padded558_bounded : secLinesWeightOkB Padded558 = true := by kernel_rfl
theorem Padded559_bounded : secLinesWeightOkB Padded559 = true := by kernel_rfl

theorem bounded : linesWeightOkB FinalChunk544_559.padded = true := by
  unfold FinalChunk544_559.padded
  exact (linesWeightOkB_cons Padded544_bounded
    (linesWeightOkB_cons Padded545_bounded
    (linesWeightOkB_cons Padded546_bounded
    (linesWeightOkB_cons Padded547_bounded
    (linesWeightOkB_cons Padded548_bounded
    (linesWeightOkB_cons Padded549_bounded
    (linesWeightOkB_cons Padded550_bounded
    (linesWeightOkB_cons Padded551_bounded
    (linesWeightOkB_cons Padded552_bounded
    (linesWeightOkB_cons Padded553_bounded
    (linesWeightOkB_cons Padded554_bounded
    (linesWeightOkB_cons Padded555_bounded
    (linesWeightOkB_cons Padded556_bounded
    (linesWeightOkB_cons Padded557_bounded
    (linesWeightOkB_cons Padded558_bounded
    (linesWeightOkB_cons Padded559_bounded
    (linesWeightOkB_nil)))))))))))))))))

end InitECandidate.Solver.LineBound.Chunk544_559

#print axioms InitECandidate.Solver.LineBound.Chunk544_559.bounded
