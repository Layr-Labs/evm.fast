import InitECandidate.Solver.LineBound.Basic
import InitECandidate.Proofs.BackendStages.FinalChunk512_527

/-! Line-length checks for the padded sections of `FinalChunk512_527.padded`
(one kernel-checked Boolean evaluation per baseline `PaddedN` shard). -/

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.LineBound.Chunk512_527
open InitECandidate.Proofs.BackendStages

theorem Padded512_bounded : secLinesWeightOkB Padded512 = true := by kernel_rfl
theorem Padded513_bounded : secLinesWeightOkB Padded513 = true := by kernel_rfl
theorem Padded514_bounded : secLinesWeightOkB Padded514 = true := by kernel_rfl
theorem Padded515_bounded : secLinesWeightOkB Padded515 = true := by kernel_rfl
theorem Padded516_bounded : secLinesWeightOkB Padded516 = true := by kernel_rfl
theorem Padded517_bounded : secLinesWeightOkB Padded517 = true := by kernel_rfl
theorem Padded518_bounded : secLinesWeightOkB Padded518 = true := by kernel_rfl
theorem Padded519_bounded : secLinesWeightOkB Padded519 = true := by kernel_rfl
theorem Padded520_bounded : secLinesWeightOkB Padded520 = true := by kernel_rfl
theorem Padded521_bounded : secLinesWeightOkB Padded521 = true := by kernel_rfl
theorem Padded522_bounded : secLinesWeightOkB Padded522 = true := by kernel_rfl
theorem Padded523_bounded : secLinesWeightOkB Padded523 = true := by kernel_rfl
theorem Padded524_bounded : secLinesWeightOkB Padded524 = true := by kernel_rfl
theorem Padded525_bounded : secLinesWeightOkB Padded525 = true := by kernel_rfl
theorem Padded526_bounded : secLinesWeightOkB Padded526 = true := by kernel_rfl
theorem Padded527_bounded : secLinesWeightOkB Padded527 = true := by kernel_rfl

theorem bounded : linesWeightOkB FinalChunk512_527.padded = true := by
  unfold FinalChunk512_527.padded
  exact (linesWeightOkB_cons Padded512_bounded
    (linesWeightOkB_cons Padded513_bounded
    (linesWeightOkB_cons Padded514_bounded
    (linesWeightOkB_cons Padded515_bounded
    (linesWeightOkB_cons Padded516_bounded
    (linesWeightOkB_cons Padded517_bounded
    (linesWeightOkB_cons Padded518_bounded
    (linesWeightOkB_cons Padded519_bounded
    (linesWeightOkB_cons Padded520_bounded
    (linesWeightOkB_cons Padded521_bounded
    (linesWeightOkB_cons Padded522_bounded
    (linesWeightOkB_cons Padded523_bounded
    (linesWeightOkB_cons Padded524_bounded
    (linesWeightOkB_cons Padded525_bounded
    (linesWeightOkB_cons Padded526_bounded
    (linesWeightOkB_cons Padded527_bounded
    (linesWeightOkB_nil)))))))))))))))))

end InitECandidate.Solver.LineBound.Chunk512_527

#print axioms InitECandidate.Solver.LineBound.Chunk512_527.bounded
