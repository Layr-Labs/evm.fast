import InitECandidate.Solver.LineBound.Basic
import InitECandidate.Proofs.BackendStages.FinalChunk464_479

/-! Line-length checks for the padded sections of `FinalChunk464_479.padded`
(one kernel-checked Boolean evaluation per baseline `PaddedN` shard). -/

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.LineBound.Chunk464_479
open InitECandidate.Proofs.BackendStages

theorem Padded464_bounded : secLinesWeightOkB Padded464 = true := by kernel_rfl
theorem Padded465_bounded : secLinesWeightOkB Padded465 = true := by kernel_rfl
theorem Padded466_bounded : secLinesWeightOkB Padded466 = true := by kernel_rfl
theorem Padded467_bounded : secLinesWeightOkB Padded467 = true := by kernel_rfl
theorem Padded468_bounded : secLinesWeightOkB Padded468 = true := by kernel_rfl
theorem Padded469_bounded : secLinesWeightOkB Padded469 = true := by kernel_rfl
theorem Padded470_bounded : secLinesWeightOkB Padded470 = true := by kernel_rfl
theorem Padded471_bounded : secLinesWeightOkB Padded471 = true := by kernel_rfl
theorem Padded472_bounded : secLinesWeightOkB Padded472 = true := by kernel_rfl
theorem Padded473_bounded : secLinesWeightOkB Padded473 = true := by kernel_rfl
theorem Padded474_bounded : secLinesWeightOkB Padded474 = true := by kernel_rfl
theorem Padded475_bounded : secLinesWeightOkB Padded475 = true := by kernel_rfl
theorem Padded476_bounded : secLinesWeightOkB Padded476 = true := by kernel_rfl
theorem Padded477_bounded : secLinesWeightOkB Padded477 = true := by kernel_rfl
theorem Padded478_bounded : secLinesWeightOkB Padded478 = true := by kernel_rfl
theorem Padded479_bounded : secLinesWeightOkB Padded479 = true := by kernel_rfl

theorem bounded : linesWeightOkB FinalChunk464_479.padded = true := by
  unfold FinalChunk464_479.padded
  exact (linesWeightOkB_cons Padded464_bounded
    (linesWeightOkB_cons Padded465_bounded
    (linesWeightOkB_cons Padded466_bounded
    (linesWeightOkB_cons Padded467_bounded
    (linesWeightOkB_cons Padded468_bounded
    (linesWeightOkB_cons Padded469_bounded
    (linesWeightOkB_cons Padded470_bounded
    (linesWeightOkB_cons Padded471_bounded
    (linesWeightOkB_cons Padded472_bounded
    (linesWeightOkB_cons Padded473_bounded
    (linesWeightOkB_cons Padded474_bounded
    (linesWeightOkB_cons Padded475_bounded
    (linesWeightOkB_cons Padded476_bounded
    (linesWeightOkB_cons Padded477_bounded
    (linesWeightOkB_cons Padded478_bounded
    (linesWeightOkB_cons Padded479_bounded
    (linesWeightOkB_nil)))))))))))))))))

end InitECandidate.Solver.LineBound.Chunk464_479

#print axioms InitECandidate.Solver.LineBound.Chunk464_479.bounded
