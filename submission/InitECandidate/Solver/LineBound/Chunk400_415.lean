import InitECandidate.Solver.LineBound.Basic
import InitECandidate.Proofs.BackendStages.FinalChunk400_415

/-! Line-length checks for the padded sections of `FinalChunk400_415.padded`
(one kernel-checked Boolean evaluation per baseline `PaddedN` shard). -/

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.LineBound.Chunk400_415
open InitECandidate.Proofs.BackendStages

theorem Padded400_bounded : secLinesWeightOkB Padded400 = true := by kernel_rfl
theorem Padded401_bounded : secLinesWeightOkB Padded401 = true := by kernel_rfl
theorem Padded402_bounded : secLinesWeightOkB Padded402 = true := by kernel_rfl
theorem Padded403_bounded : secLinesWeightOkB Padded403 = true := by kernel_rfl
theorem Padded404_bounded : secLinesWeightOkB Padded404 = true := by kernel_rfl
theorem Padded405_bounded : secLinesWeightOkB Padded405 = true := by kernel_rfl
theorem Padded406_bounded : secLinesWeightOkB Padded406 = true := by kernel_rfl
theorem Padded407_bounded : secLinesWeightOkB Padded407 = true := by kernel_rfl
theorem Padded408_bounded : secLinesWeightOkB Padded408 = true := by kernel_rfl
theorem Padded409_bounded : secLinesWeightOkB Padded409 = true := by kernel_rfl
theorem Padded410_bounded : secLinesWeightOkB Padded410 = true := by kernel_rfl
theorem Padded411_bounded : secLinesWeightOkB Padded411 = true := by kernel_rfl
theorem Padded412_bounded : secLinesWeightOkB Padded412 = true := by kernel_rfl
theorem Padded413_bounded : secLinesWeightOkB Padded413 = true := by kernel_rfl
theorem Padded414_bounded : secLinesWeightOkB Padded414 = true := by kernel_rfl
theorem Padded415_bounded : secLinesWeightOkB Padded415 = true := by kernel_rfl

theorem bounded : linesWeightOkB FinalChunk400_415.padded = true := by
  unfold FinalChunk400_415.padded
  exact (linesWeightOkB_cons Padded400_bounded
    (linesWeightOkB_cons Padded401_bounded
    (linesWeightOkB_cons Padded402_bounded
    (linesWeightOkB_cons Padded403_bounded
    (linesWeightOkB_cons Padded404_bounded
    (linesWeightOkB_cons Padded405_bounded
    (linesWeightOkB_cons Padded406_bounded
    (linesWeightOkB_cons Padded407_bounded
    (linesWeightOkB_cons Padded408_bounded
    (linesWeightOkB_cons Padded409_bounded
    (linesWeightOkB_cons Padded410_bounded
    (linesWeightOkB_cons Padded411_bounded
    (linesWeightOkB_cons Padded412_bounded
    (linesWeightOkB_cons Padded413_bounded
    (linesWeightOkB_cons Padded414_bounded
    (linesWeightOkB_cons Padded415_bounded
    (linesWeightOkB_nil)))))))))))))))))

end InitECandidate.Solver.LineBound.Chunk400_415

#print axioms InitECandidate.Solver.LineBound.Chunk400_415.bounded
