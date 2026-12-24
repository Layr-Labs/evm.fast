import InitECandidate.Solver.LineBound.Basic
import InitECandidate.Proofs.BackendStages.FinalChunk432_447

/-! Line-length checks for the padded sections of `FinalChunk432_447.padded`
(one kernel-checked Boolean evaluation per baseline `PaddedN` shard). -/

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.LineBound.Chunk432_447
open InitECandidate.Proofs.BackendStages

theorem Padded432_bounded : secLinesWeightOkB Padded432 = true := by kernel_rfl
theorem Padded433_bounded : secLinesWeightOkB Padded433 = true := by kernel_rfl
theorem Padded434_bounded : secLinesWeightOkB Padded434 = true := by kernel_rfl
theorem Padded435_bounded : secLinesWeightOkB Padded435 = true := by kernel_rfl
theorem Padded436_bounded : secLinesWeightOkB Padded436 = true := by kernel_rfl
theorem Padded437_bounded : secLinesWeightOkB Padded437 = true := by kernel_rfl
theorem Padded438_bounded : secLinesWeightOkB Padded438 = true := by kernel_rfl
theorem Padded439_bounded : secLinesWeightOkB Padded439 = true := by kernel_rfl
theorem Padded440_bounded : secLinesWeightOkB Padded440 = true := by kernel_rfl
theorem Padded441_bounded : secLinesWeightOkB Padded441 = true := by kernel_rfl
theorem Padded442_bounded : secLinesWeightOkB Padded442 = true := by kernel_rfl
theorem Padded443_bounded : secLinesWeightOkB Padded443 = true := by kernel_rfl
theorem Padded444_bounded : secLinesWeightOkB Padded444 = true := by kernel_rfl
theorem Padded445_bounded : secLinesWeightOkB Padded445 = true := by kernel_rfl
theorem Padded446_bounded : secLinesWeightOkB Padded446 = true := by kernel_rfl
theorem Padded447_bounded : secLinesWeightOkB Padded447 = true := by kernel_rfl

theorem bounded : linesWeightOkB FinalChunk432_447.padded = true := by
  unfold FinalChunk432_447.padded
  exact (linesWeightOkB_cons Padded432_bounded
    (linesWeightOkB_cons Padded433_bounded
    (linesWeightOkB_cons Padded434_bounded
    (linesWeightOkB_cons Padded435_bounded
    (linesWeightOkB_cons Padded436_bounded
    (linesWeightOkB_cons Padded437_bounded
    (linesWeightOkB_cons Padded438_bounded
    (linesWeightOkB_cons Padded439_bounded
    (linesWeightOkB_cons Padded440_bounded
    (linesWeightOkB_cons Padded441_bounded
    (linesWeightOkB_cons Padded442_bounded
    (linesWeightOkB_cons Padded443_bounded
    (linesWeightOkB_cons Padded444_bounded
    (linesWeightOkB_cons Padded445_bounded
    (linesWeightOkB_cons Padded446_bounded
    (linesWeightOkB_cons Padded447_bounded
    (linesWeightOkB_nil)))))))))))))))))

end InitECandidate.Solver.LineBound.Chunk432_447

#print axioms InitECandidate.Solver.LineBound.Chunk432_447.bounded
