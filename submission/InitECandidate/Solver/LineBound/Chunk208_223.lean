import InitECandidate.Solver.LineBound.Basic
import InitECandidate.Proofs.BackendStages.FinalChunk208_223

/-! Line-length checks for the padded sections of `FinalChunk208_223.padded`
(one kernel-checked Boolean evaluation per baseline `PaddedN` shard). -/

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.LineBound.Chunk208_223
open InitECandidate.Proofs.BackendStages

theorem Padded208_bounded : secLinesWeightOkB Padded208 = true := by kernel_rfl
theorem Padded209_bounded : secLinesWeightOkB Padded209 = true := by kernel_rfl
theorem Padded210_bounded : secLinesWeightOkB Padded210 = true := by kernel_rfl
theorem Padded211_bounded : secLinesWeightOkB Padded211 = true := by kernel_rfl
theorem Padded212_bounded : secLinesWeightOkB Padded212 = true := by kernel_rfl
theorem Padded213_bounded : secLinesWeightOkB Padded213 = true := by kernel_rfl
theorem Padded214_bounded : secLinesWeightOkB Padded214 = true := by kernel_rfl
theorem Padded215_bounded : secLinesWeightOkB Padded215 = true := by kernel_rfl
theorem Padded216_bounded : secLinesWeightOkB Padded216 = true := by kernel_rfl
theorem Padded217_bounded : secLinesWeightOkB Padded217 = true := by kernel_rfl
theorem Padded218_bounded : secLinesWeightOkB Padded218 = true := by kernel_rfl
theorem Padded219_bounded : secLinesWeightOkB Padded219 = true := by kernel_rfl
theorem Padded220_bounded : secLinesWeightOkB Padded220 = true := by kernel_rfl
theorem Padded221_bounded : secLinesWeightOkB Padded221 = true := by kernel_rfl
theorem Padded222_bounded : secLinesWeightOkB Padded222 = true := by kernel_rfl
theorem Padded223_bounded : secLinesWeightOkB Padded223 = true := by kernel_rfl

theorem bounded : linesWeightOkB FinalChunk208_223.padded = true := by
  unfold FinalChunk208_223.padded
  exact (linesWeightOkB_cons Padded208_bounded
    (linesWeightOkB_cons Padded209_bounded
    (linesWeightOkB_cons Padded210_bounded
    (linesWeightOkB_cons Padded211_bounded
    (linesWeightOkB_cons Padded212_bounded
    (linesWeightOkB_cons Padded213_bounded
    (linesWeightOkB_cons Padded214_bounded
    (linesWeightOkB_cons Padded215_bounded
    (linesWeightOkB_cons Padded216_bounded
    (linesWeightOkB_cons Padded217_bounded
    (linesWeightOkB_cons Padded218_bounded
    (linesWeightOkB_cons Padded219_bounded
    (linesWeightOkB_cons Padded220_bounded
    (linesWeightOkB_cons Padded221_bounded
    (linesWeightOkB_cons Padded222_bounded
    (linesWeightOkB_cons Padded223_bounded
    (linesWeightOkB_nil)))))))))))))))))

end InitECandidate.Solver.LineBound.Chunk208_223

#print axioms InitECandidate.Solver.LineBound.Chunk208_223.bounded
