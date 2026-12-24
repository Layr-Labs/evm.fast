import InitECandidate.Solver.LineBound.Basic
import InitECandidate.Proofs.BackendStages.FinalChunk128_143

/-! Line-length checks for the padded sections of `FinalChunk128_143.padded`
(one kernel-checked Boolean evaluation per baseline `PaddedN` shard). -/

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.LineBound.Chunk128_143
open InitECandidate.Proofs.BackendStages

theorem Padded128_bounded : secLinesWeightOkB Padded128 = true := by kernel_rfl
theorem Padded129_bounded : secLinesWeightOkB Padded129 = true := by kernel_rfl
theorem Padded130_bounded : secLinesWeightOkB Padded130 = true := by kernel_rfl
theorem Padded131_bounded : secLinesWeightOkB Padded131 = true := by kernel_rfl
theorem Padded132_bounded : secLinesWeightOkB Padded132 = true := by kernel_rfl
theorem Padded133_bounded : secLinesWeightOkB Padded133 = true := by kernel_rfl
theorem Padded134_bounded : secLinesWeightOkB Padded134 = true := by kernel_rfl
theorem Padded135_bounded : secLinesWeightOkB Padded135 = true := by kernel_rfl
theorem Padded136_bounded : secLinesWeightOkB Padded136 = true := by kernel_rfl
theorem Padded137_bounded : secLinesWeightOkB Padded137 = true := by kernel_rfl
theorem Padded138_bounded : secLinesWeightOkB Padded138 = true := by kernel_rfl
theorem Padded139_bounded : secLinesWeightOkB Padded139 = true := by kernel_rfl
theorem Padded140_bounded : secLinesWeightOkB Padded140 = true := by kernel_rfl
theorem Padded141_bounded : secLinesWeightOkB Padded141 = true := by kernel_rfl
theorem Padded142_bounded : secLinesWeightOkB Padded142 = true := by kernel_rfl
theorem Padded143_bounded : secLinesWeightOkB Padded143 = true := by kernel_rfl

theorem bounded : linesWeightOkB FinalChunk128_143.padded = true := by
  unfold FinalChunk128_143.padded
  exact (linesWeightOkB_cons Padded128_bounded
    (linesWeightOkB_cons Padded129_bounded
    (linesWeightOkB_cons Padded130_bounded
    (linesWeightOkB_cons Padded131_bounded
    (linesWeightOkB_cons Padded132_bounded
    (linesWeightOkB_cons Padded133_bounded
    (linesWeightOkB_cons Padded134_bounded
    (linesWeightOkB_cons Padded135_bounded
    (linesWeightOkB_cons Padded136_bounded
    (linesWeightOkB_cons Padded137_bounded
    (linesWeightOkB_cons Padded138_bounded
    (linesWeightOkB_cons Padded139_bounded
    (linesWeightOkB_cons Padded140_bounded
    (linesWeightOkB_cons Padded141_bounded
    (linesWeightOkB_cons Padded142_bounded
    (linesWeightOkB_cons Padded143_bounded
    (linesWeightOkB_nil)))))))))))))))))

end InitECandidate.Solver.LineBound.Chunk128_143

#print axioms InitECandidate.Solver.LineBound.Chunk128_143.bounded
