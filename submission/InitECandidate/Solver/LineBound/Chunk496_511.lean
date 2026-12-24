import InitECandidate.Solver.LineBound.Basic
import InitECandidate.Proofs.BackendStages.FinalChunk496_511

/-! Line-length checks for the padded sections of `FinalChunk496_511.padded`
(one kernel-checked Boolean evaluation per baseline `PaddedN` shard). -/

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.LineBound.Chunk496_511
open InitECandidate.Proofs.BackendStages

theorem Padded496_bounded : secLinesWeightOkB Padded496 = true := by kernel_rfl
theorem Padded497_bounded : secLinesWeightOkB Padded497 = true := by kernel_rfl
theorem Padded498_bounded : secLinesWeightOkB Padded498 = true := by kernel_rfl
theorem Padded499_bounded : secLinesWeightOkB Padded499 = true := by kernel_rfl
theorem Padded500_bounded : secLinesWeightOkB Padded500 = true := by kernel_rfl
theorem Padded501_bounded : secLinesWeightOkB Padded501 = true := by kernel_rfl
theorem Padded502_bounded : secLinesWeightOkB Padded502 = true := by kernel_rfl
theorem Padded503_bounded : secLinesWeightOkB Padded503 = true := by kernel_rfl
theorem Padded504_bounded : secLinesWeightOkB Padded504 = true := by kernel_rfl
theorem Padded505_bounded : secLinesWeightOkB Padded505 = true := by kernel_rfl
theorem Padded506_bounded : secLinesWeightOkB Padded506 = true := by kernel_rfl
theorem Padded507_bounded : secLinesWeightOkB Padded507 = true := by kernel_rfl
theorem Padded508_bounded : secLinesWeightOkB Padded508 = true := by kernel_rfl
theorem Padded509_bounded : secLinesWeightOkB Padded509 = true := by kernel_rfl
theorem Padded510_bounded : secLinesWeightOkB Padded510 = true := by kernel_rfl
theorem Padded511_bounded : secLinesWeightOkB Padded511 = true := by kernel_rfl

theorem bounded : linesWeightOkB FinalChunk496_511.padded = true := by
  unfold FinalChunk496_511.padded
  exact (linesWeightOkB_cons Padded496_bounded
    (linesWeightOkB_cons Padded497_bounded
    (linesWeightOkB_cons Padded498_bounded
    (linesWeightOkB_cons Padded499_bounded
    (linesWeightOkB_cons Padded500_bounded
    (linesWeightOkB_cons Padded501_bounded
    (linesWeightOkB_cons Padded502_bounded
    (linesWeightOkB_cons Padded503_bounded
    (linesWeightOkB_cons Padded504_bounded
    (linesWeightOkB_cons Padded505_bounded
    (linesWeightOkB_cons Padded506_bounded
    (linesWeightOkB_cons Padded507_bounded
    (linesWeightOkB_cons Padded508_bounded
    (linesWeightOkB_cons Padded509_bounded
    (linesWeightOkB_cons Padded510_bounded
    (linesWeightOkB_cons Padded511_bounded
    (linesWeightOkB_nil)))))))))))))))))

end InitECandidate.Solver.LineBound.Chunk496_511

#print axioms InitECandidate.Solver.LineBound.Chunk496_511.bounded
