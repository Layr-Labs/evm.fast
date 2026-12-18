import InitECandidate.Solver.LineBound.Basic
import InitECandidate.Proofs.BackendStages.FinalChunk560_575

/-! Line-length checks for the padded sections of `FinalChunk560_575.padded`
(one kernel-checked Boolean evaluation per baseline `PaddedN` shard). -/

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.LineBound.Chunk560_575
open InitECandidate.Proofs.BackendStages

theorem Padded560_bounded : secLinesWeightOkB Padded560 = true := by kernel_rfl
theorem Padded561_bounded : secLinesWeightOkB Padded561 = true := by kernel_rfl
theorem Padded562_bounded : secLinesWeightOkB Padded562 = true := by kernel_rfl
theorem Padded563_bounded : secLinesWeightOkB Padded563 = true := by kernel_rfl
theorem Padded564_bounded : secLinesWeightOkB Padded564 = true := by kernel_rfl
theorem Padded565_bounded : secLinesWeightOkB Padded565 = true := by kernel_rfl
theorem Padded566_bounded : secLinesWeightOkB Padded566 = true := by kernel_rfl
theorem Padded567_bounded : secLinesWeightOkB Padded567 = true := by kernel_rfl
theorem Padded568_bounded : secLinesWeightOkB Padded568 = true := by kernel_rfl
theorem Padded569_bounded : secLinesWeightOkB Padded569 = true := by kernel_rfl
theorem Padded570_bounded : secLinesWeightOkB Padded570 = true := by kernel_rfl
theorem Padded571_bounded : secLinesWeightOkB Padded571 = true := by kernel_rfl
theorem Padded572_bounded : secLinesWeightOkB Padded572 = true := by kernel_rfl
theorem Padded573_bounded : secLinesWeightOkB Padded573 = true := by kernel_rfl
theorem Padded574_bounded : secLinesWeightOkB Padded574 = true := by kernel_rfl
theorem Padded575_bounded : secLinesWeightOkB Padded575 = true := by kernel_rfl

theorem bounded : linesWeightOkB FinalChunk560_575.padded = true := by
  unfold FinalChunk560_575.padded
  exact (linesWeightOkB_cons Padded560_bounded
    (linesWeightOkB_cons Padded561_bounded
    (linesWeightOkB_cons Padded562_bounded
    (linesWeightOkB_cons Padded563_bounded
    (linesWeightOkB_cons Padded564_bounded
    (linesWeightOkB_cons Padded565_bounded
    (linesWeightOkB_cons Padded566_bounded
    (linesWeightOkB_cons Padded567_bounded
    (linesWeightOkB_cons Padded568_bounded
    (linesWeightOkB_cons Padded569_bounded
    (linesWeightOkB_cons Padded570_bounded
    (linesWeightOkB_cons Padded571_bounded
    (linesWeightOkB_cons Padded572_bounded
    (linesWeightOkB_cons Padded573_bounded
    (linesWeightOkB_cons Padded574_bounded
    (linesWeightOkB_cons Padded575_bounded
    (linesWeightOkB_nil)))))))))))))))))

end InitECandidate.Solver.LineBound.Chunk560_575

#print axioms InitECandidate.Solver.LineBound.Chunk560_575.bounded
