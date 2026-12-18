import InitECandidate.Solver.LineBound.Basic
import InitECandidate.Proofs.BackendStages.FinalChunk384_399

/-! Line-length checks for the padded sections of `FinalChunk384_399.padded`
(one kernel-checked Boolean evaluation per baseline `PaddedN` shard). -/

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.LineBound.Chunk384_399
open InitECandidate.Proofs.BackendStages

theorem Padded384_bounded : secLinesWeightOkB Padded384 = true := by kernel_rfl
theorem Padded385_bounded : secLinesWeightOkB Padded385 = true := by kernel_rfl
theorem Padded386_bounded : secLinesWeightOkB Padded386 = true := by kernel_rfl
theorem Padded387_bounded : secLinesWeightOkB Padded387 = true := by kernel_rfl
theorem Padded388_bounded : secLinesWeightOkB Padded388 = true := by kernel_rfl
theorem Padded389_bounded : secLinesWeightOkB Padded389 = true := by kernel_rfl
theorem Padded390_bounded : secLinesWeightOkB Padded390 = true := by kernel_rfl
theorem Padded391_bounded : secLinesWeightOkB Padded391 = true := by kernel_rfl
theorem Padded392_bounded : secLinesWeightOkB Padded392 = true := by kernel_rfl
theorem Padded393_bounded : secLinesWeightOkB Padded393 = true := by kernel_rfl
theorem Padded394_bounded : secLinesWeightOkB Padded394 = true := by kernel_rfl
theorem Padded395_bounded : secLinesWeightOkB Padded395 = true := by kernel_rfl
theorem Padded396_bounded : secLinesWeightOkB Padded396 = true := by kernel_rfl
theorem Padded397_bounded : secLinesWeightOkB Padded397 = true := by kernel_rfl
theorem Padded398_bounded : secLinesWeightOkB Padded398 = true := by kernel_rfl
theorem Padded399_bounded : secLinesWeightOkB Padded399 = true := by kernel_rfl

theorem bounded : linesWeightOkB FinalChunk384_399.padded = true := by
  unfold FinalChunk384_399.padded
  exact (linesWeightOkB_cons Padded384_bounded
    (linesWeightOkB_cons Padded385_bounded
    (linesWeightOkB_cons Padded386_bounded
    (linesWeightOkB_cons Padded387_bounded
    (linesWeightOkB_cons Padded388_bounded
    (linesWeightOkB_cons Padded389_bounded
    (linesWeightOkB_cons Padded390_bounded
    (linesWeightOkB_cons Padded391_bounded
    (linesWeightOkB_cons Padded392_bounded
    (linesWeightOkB_cons Padded393_bounded
    (linesWeightOkB_cons Padded394_bounded
    (linesWeightOkB_cons Padded395_bounded
    (linesWeightOkB_cons Padded396_bounded
    (linesWeightOkB_cons Padded397_bounded
    (linesWeightOkB_cons Padded398_bounded
    (linesWeightOkB_cons Padded399_bounded
    (linesWeightOkB_nil)))))))))))))))))

end InitECandidate.Solver.LineBound.Chunk384_399

#print axioms InitECandidate.Solver.LineBound.Chunk384_399.bounded
