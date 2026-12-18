import InitECandidate.Solver.LineBound.Basic
import InitECandidate.Proofs.BackendStages.FinalChunk224_239

/-! Line-length checks for the padded sections of `FinalChunk224_239.padded`
(one kernel-checked Boolean evaluation per baseline `PaddedN` shard). -/

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.LineBound.Chunk224_239
open InitECandidate.Proofs.BackendStages

theorem Padded224_bounded : secLinesWeightOkB Padded224 = true := by kernel_rfl
theorem Padded225_bounded : secLinesWeightOkB Padded225 = true := by kernel_rfl
theorem Padded226_bounded : secLinesWeightOkB Padded226 = true := by kernel_rfl
theorem Padded227_bounded : secLinesWeightOkB Padded227 = true := by kernel_rfl
theorem Padded228_bounded : secLinesWeightOkB Padded228 = true := by kernel_rfl
theorem Padded229_bounded : secLinesWeightOkB Padded229 = true := by kernel_rfl
theorem Padded230_bounded : secLinesWeightOkB Padded230 = true := by kernel_rfl
theorem Padded231_bounded : secLinesWeightOkB Padded231 = true := by kernel_rfl
theorem Padded232_bounded : secLinesWeightOkB Padded232 = true := by kernel_rfl
theorem Padded233_bounded : secLinesWeightOkB Padded233 = true := by kernel_rfl
theorem Padded234_bounded : secLinesWeightOkB Padded234 = true := by kernel_rfl
theorem Padded235_bounded : secLinesWeightOkB Padded235 = true := by kernel_rfl
theorem Padded236_bounded : secLinesWeightOkB Padded236 = true := by kernel_rfl
theorem Padded237_bounded : secLinesWeightOkB Padded237 = true := by kernel_rfl
theorem Padded238_bounded : secLinesWeightOkB Padded238 = true := by kernel_rfl
theorem Padded239_bounded : secLinesWeightOkB Padded239 = true := by kernel_rfl

theorem bounded : linesWeightOkB FinalChunk224_239.padded = true := by
  unfold FinalChunk224_239.padded
  exact (linesWeightOkB_cons Padded224_bounded
    (linesWeightOkB_cons Padded225_bounded
    (linesWeightOkB_cons Padded226_bounded
    (linesWeightOkB_cons Padded227_bounded
    (linesWeightOkB_cons Padded228_bounded
    (linesWeightOkB_cons Padded229_bounded
    (linesWeightOkB_cons Padded230_bounded
    (linesWeightOkB_cons Padded231_bounded
    (linesWeightOkB_cons Padded232_bounded
    (linesWeightOkB_cons Padded233_bounded
    (linesWeightOkB_cons Padded234_bounded
    (linesWeightOkB_cons Padded235_bounded
    (linesWeightOkB_cons Padded236_bounded
    (linesWeightOkB_cons Padded237_bounded
    (linesWeightOkB_cons Padded238_bounded
    (linesWeightOkB_cons Padded239_bounded
    (linesWeightOkB_nil)))))))))))))))))

end InitECandidate.Solver.LineBound.Chunk224_239

#print axioms InitECandidate.Solver.LineBound.Chunk224_239.bounded
