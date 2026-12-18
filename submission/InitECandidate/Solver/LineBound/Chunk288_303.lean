import InitECandidate.Solver.LineBound.Basic
import InitECandidate.Proofs.BackendStages.FinalChunk288_303

/-! Line-length checks for the padded sections of `FinalChunk288_303.padded`
(one kernel-checked Boolean evaluation per baseline `PaddedN` shard). -/

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.LineBound.Chunk288_303
open InitECandidate.Proofs.BackendStages

theorem Padded288_bounded : secLinesWeightOkB Padded288 = true := by kernel_rfl
theorem Padded289_bounded : secLinesWeightOkB Padded289 = true := by kernel_rfl
theorem Padded290_bounded : secLinesWeightOkB Padded290 = true := by kernel_rfl
theorem Padded291_bounded : secLinesWeightOkB Padded291 = true := by kernel_rfl
theorem Padded292_bounded : secLinesWeightOkB Padded292 = true := by kernel_rfl
theorem Padded293_bounded : secLinesWeightOkB Padded293 = true := by kernel_rfl
theorem Padded294_bounded : secLinesWeightOkB Padded294 = true := by kernel_rfl
theorem Padded295_bounded : secLinesWeightOkB Padded295 = true := by kernel_rfl
theorem Padded296_bounded : secLinesWeightOkB Padded296 = true := by kernel_rfl
theorem Padded297_bounded : secLinesWeightOkB Padded297 = true := by kernel_rfl
theorem Padded298_bounded : secLinesWeightOkB Padded298 = true := by kernel_rfl
theorem Padded299_bounded : secLinesWeightOkB Padded299 = true := by kernel_rfl
theorem Padded300_bounded : secLinesWeightOkB Padded300 = true := by kernel_rfl
theorem Padded301_bounded : secLinesWeightOkB Padded301 = true := by kernel_rfl
theorem Padded302_bounded : secLinesWeightOkB Padded302 = true := by kernel_rfl
theorem Padded303_bounded : secLinesWeightOkB Padded303 = true := by kernel_rfl

theorem bounded : linesWeightOkB FinalChunk288_303.padded = true := by
  unfold FinalChunk288_303.padded
  exact (linesWeightOkB_cons Padded288_bounded
    (linesWeightOkB_cons Padded289_bounded
    (linesWeightOkB_cons Padded290_bounded
    (linesWeightOkB_cons Padded291_bounded
    (linesWeightOkB_cons Padded292_bounded
    (linesWeightOkB_cons Padded293_bounded
    (linesWeightOkB_cons Padded294_bounded
    (linesWeightOkB_cons Padded295_bounded
    (linesWeightOkB_cons Padded296_bounded
    (linesWeightOkB_cons Padded297_bounded
    (linesWeightOkB_cons Padded298_bounded
    (linesWeightOkB_cons Padded299_bounded
    (linesWeightOkB_cons Padded300_bounded
    (linesWeightOkB_cons Padded301_bounded
    (linesWeightOkB_cons Padded302_bounded
    (linesWeightOkB_cons Padded303_bounded
    (linesWeightOkB_nil)))))))))))))))))

end InitECandidate.Solver.LineBound.Chunk288_303

#print axioms InitECandidate.Solver.LineBound.Chunk288_303.bounded
