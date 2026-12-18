import InitECandidate.Solver.LineBound.Basic
import InitECandidate.Proofs.BackendStages.FinalChunk256_271

/-! Line-length checks for the padded sections of `FinalChunk256_271.padded`
(one kernel-checked Boolean evaluation per baseline `PaddedN` shard). -/

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.LineBound.Chunk256_271
open InitECandidate.Proofs.BackendStages

theorem Padded256_bounded : secLinesWeightOkB Padded256 = true := by kernel_rfl
theorem Padded257_bounded : secLinesWeightOkB Padded257 = true := by kernel_rfl
theorem Padded258_bounded : secLinesWeightOkB Padded258 = true := by kernel_rfl
theorem Padded259_bounded : secLinesWeightOkB Padded259 = true := by kernel_rfl
theorem Padded260_bounded : secLinesWeightOkB Padded260 = true := by kernel_rfl
theorem Padded261_bounded : secLinesWeightOkB Padded261 = true := by kernel_rfl
theorem Padded262_bounded : secLinesWeightOkB Padded262 = true := by kernel_rfl
theorem Padded263_bounded : secLinesWeightOkB Padded263 = true := by kernel_rfl
theorem Padded264_bounded : secLinesWeightOkB Padded264 = true := by kernel_rfl
theorem Padded265_bounded : secLinesWeightOkB Padded265 = true := by kernel_rfl
theorem Padded266_bounded : secLinesWeightOkB Padded266 = true := by kernel_rfl
theorem Padded267_bounded : secLinesWeightOkB Padded267 = true := by kernel_rfl
theorem Padded268_bounded : secLinesWeightOkB Padded268 = true := by kernel_rfl
theorem Padded269_bounded : secLinesWeightOkB Padded269 = true := by kernel_rfl
theorem Padded270_bounded : secLinesWeightOkB Padded270 = true := by kernel_rfl
theorem Padded271_bounded : secLinesWeightOkB Padded271 = true := by kernel_rfl

theorem bounded : linesWeightOkB FinalChunk256_271.padded = true := by
  unfold FinalChunk256_271.padded
  exact (linesWeightOkB_cons Padded256_bounded
    (linesWeightOkB_cons Padded257_bounded
    (linesWeightOkB_cons Padded258_bounded
    (linesWeightOkB_cons Padded259_bounded
    (linesWeightOkB_cons Padded260_bounded
    (linesWeightOkB_cons Padded261_bounded
    (linesWeightOkB_cons Padded262_bounded
    (linesWeightOkB_cons Padded263_bounded
    (linesWeightOkB_cons Padded264_bounded
    (linesWeightOkB_cons Padded265_bounded
    (linesWeightOkB_cons Padded266_bounded
    (linesWeightOkB_cons Padded267_bounded
    (linesWeightOkB_cons Padded268_bounded
    (linesWeightOkB_cons Padded269_bounded
    (linesWeightOkB_cons Padded270_bounded
    (linesWeightOkB_cons Padded271_bounded
    (linesWeightOkB_nil)))))))))))))))))

end InitECandidate.Solver.LineBound.Chunk256_271

#print axioms InitECandidate.Solver.LineBound.Chunk256_271.bounded
