import InitECandidate.Solver.LineBound.Basic
import InitECandidate.Proofs.BackendStages.FinalChunk240_255

/-! Line-length checks for the padded sections of `FinalChunk240_255.padded`
(one kernel-checked Boolean evaluation per baseline `PaddedN` shard). -/

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.LineBound.Chunk240_255
open InitECandidate.Proofs.BackendStages

theorem Padded240_bounded : secLinesWeightOkB Padded240 = true := by kernel_rfl
theorem Padded241_bounded : secLinesWeightOkB Padded241 = true := by kernel_rfl
theorem Padded242_bounded : secLinesWeightOkB Padded242 = true := by kernel_rfl
theorem Padded243_bounded : secLinesWeightOkB Padded243 = true := by kernel_rfl
theorem Padded244_bounded : secLinesWeightOkB Padded244 = true := by kernel_rfl
theorem Padded245_bounded : secLinesWeightOkB Padded245 = true := by kernel_rfl
theorem Padded246_bounded : secLinesWeightOkB Padded246 = true := by kernel_rfl
theorem Padded247_bounded : secLinesWeightOkB Padded247 = true := by kernel_rfl
theorem Padded248_bounded : secLinesWeightOkB Padded248 = true := by kernel_rfl
theorem Padded249_bounded : secLinesWeightOkB Padded249 = true := by kernel_rfl
theorem Padded250_bounded : secLinesWeightOkB Padded250 = true := by kernel_rfl
theorem Padded251_bounded : secLinesWeightOkB Padded251 = true := by kernel_rfl
theorem Padded252_bounded : secLinesWeightOkB Padded252 = true := by kernel_rfl
theorem Padded253_bounded : secLinesWeightOkB Padded253 = true := by kernel_rfl
theorem Padded254_bounded : secLinesWeightOkB Padded254 = true := by kernel_rfl
theorem Padded255_bounded : secLinesWeightOkB Padded255 = true := by kernel_rfl

theorem bounded : linesWeightOkB FinalChunk240_255.padded = true := by
  unfold FinalChunk240_255.padded
  exact (linesWeightOkB_cons Padded240_bounded
    (linesWeightOkB_cons Padded241_bounded
    (linesWeightOkB_cons Padded242_bounded
    (linesWeightOkB_cons Padded243_bounded
    (linesWeightOkB_cons Padded244_bounded
    (linesWeightOkB_cons Padded245_bounded
    (linesWeightOkB_cons Padded246_bounded
    (linesWeightOkB_cons Padded247_bounded
    (linesWeightOkB_cons Padded248_bounded
    (linesWeightOkB_cons Padded249_bounded
    (linesWeightOkB_cons Padded250_bounded
    (linesWeightOkB_cons Padded251_bounded
    (linesWeightOkB_cons Padded252_bounded
    (linesWeightOkB_cons Padded253_bounded
    (linesWeightOkB_cons Padded254_bounded
    (linesWeightOkB_cons Padded255_bounded
    (linesWeightOkB_nil)))))))))))))))))

end InitECandidate.Solver.LineBound.Chunk240_255

#print axioms InitECandidate.Solver.LineBound.Chunk240_255.bounded
