import InitECandidate.Solver.LineBound.Basic
import InitECandidate.Proofs.BackendStages.FinalChunk320_335

/-! Line-length checks for the padded sections of `FinalChunk320_335.padded`
(one kernel-checked Boolean evaluation per baseline `PaddedN` shard). -/

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.LineBound.Chunk320_335
open InitECandidate.Proofs.BackendStages

theorem Padded320_bounded : secLinesWeightOkB Padded320 = true := by kernel_rfl
theorem Padded321_bounded : secLinesWeightOkB Padded321 = true := by kernel_rfl
theorem Padded322_bounded : secLinesWeightOkB Padded322 = true := by kernel_rfl
theorem Padded323_bounded : secLinesWeightOkB Padded323 = true := by kernel_rfl
theorem Padded324_bounded : secLinesWeightOkB Padded324 = true := by kernel_rfl
theorem Padded325_bounded : secLinesWeightOkB Padded325 = true := by kernel_rfl
theorem Padded326_bounded : secLinesWeightOkB Padded326 = true := by kernel_rfl
theorem Padded327_bounded : secLinesWeightOkB Padded327 = true := by kernel_rfl
theorem Padded328_bounded : secLinesWeightOkB Padded328 = true := by kernel_rfl
theorem Padded329_bounded : secLinesWeightOkB Padded329 = true := by kernel_rfl
theorem Padded330_bounded : secLinesWeightOkB Padded330 = true := by kernel_rfl
theorem Padded331_bounded : secLinesWeightOkB Padded331 = true := by kernel_rfl
theorem Padded332_bounded : secLinesWeightOkB Padded332 = true := by kernel_rfl
theorem Padded333_bounded : secLinesWeightOkB Padded333 = true := by kernel_rfl
theorem Padded334_bounded : secLinesWeightOkB Padded334 = true := by kernel_rfl
theorem Padded335_bounded : secLinesWeightOkB Padded335 = true := by kernel_rfl

theorem bounded : linesWeightOkB FinalChunk320_335.padded = true := by
  unfold FinalChunk320_335.padded
  exact (linesWeightOkB_cons Padded320_bounded
    (linesWeightOkB_cons Padded321_bounded
    (linesWeightOkB_cons Padded322_bounded
    (linesWeightOkB_cons Padded323_bounded
    (linesWeightOkB_cons Padded324_bounded
    (linesWeightOkB_cons Padded325_bounded
    (linesWeightOkB_cons Padded326_bounded
    (linesWeightOkB_cons Padded327_bounded
    (linesWeightOkB_cons Padded328_bounded
    (linesWeightOkB_cons Padded329_bounded
    (linesWeightOkB_cons Padded330_bounded
    (linesWeightOkB_cons Padded331_bounded
    (linesWeightOkB_cons Padded332_bounded
    (linesWeightOkB_cons Padded333_bounded
    (linesWeightOkB_cons Padded334_bounded
    (linesWeightOkB_cons Padded335_bounded
    (linesWeightOkB_nil)))))))))))))))))

end InitECandidate.Solver.LineBound.Chunk320_335

#print axioms InitECandidate.Solver.LineBound.Chunk320_335.bounded
