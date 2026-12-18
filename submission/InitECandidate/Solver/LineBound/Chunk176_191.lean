import InitECandidate.Solver.LineBound.Basic
import InitECandidate.Proofs.BackendStages.FinalChunk176_191

/-! Line-length checks for the padded sections of `FinalChunk176_191.padded`
(one kernel-checked Boolean evaluation per baseline `PaddedN` shard). -/

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.LineBound.Chunk176_191
open InitECandidate.Proofs.BackendStages

theorem Padded176_bounded : secLinesWeightOkB Padded176 = true := by kernel_rfl
theorem Padded177_bounded : secLinesWeightOkB Padded177 = true := by kernel_rfl
theorem Padded178_bounded : secLinesWeightOkB Padded178 = true := by kernel_rfl
theorem Padded179_bounded : secLinesWeightOkB Padded179 = true := by kernel_rfl
theorem Padded180_bounded : secLinesWeightOkB Padded180 = true := by kernel_rfl
theorem Padded181_bounded : secLinesWeightOkB Padded181 = true := by kernel_rfl
theorem Padded182_bounded : secLinesWeightOkB Padded182 = true := by kernel_rfl
theorem Padded183_bounded : secLinesWeightOkB Padded183 = true := by kernel_rfl
theorem Padded184_bounded : secLinesWeightOkB Padded184 = true := by kernel_rfl
theorem Padded185_bounded : secLinesWeightOkB Padded185 = true := by kernel_rfl
theorem Padded186_bounded : secLinesWeightOkB Padded186 = true := by kernel_rfl
theorem Padded187_bounded : secLinesWeightOkB Padded187 = true := by kernel_rfl
theorem Padded188_bounded : secLinesWeightOkB Padded188 = true := by kernel_rfl
theorem Padded189_bounded : secLinesWeightOkB Padded189 = true := by kernel_rfl
theorem Padded190_bounded : secLinesWeightOkB Padded190 = true := by kernel_rfl
theorem Padded191_bounded : secLinesWeightOkB Padded191 = true := by kernel_rfl

theorem bounded : linesWeightOkB FinalChunk176_191.padded = true := by
  unfold FinalChunk176_191.padded
  exact (linesWeightOkB_cons Padded176_bounded
    (linesWeightOkB_cons Padded177_bounded
    (linesWeightOkB_cons Padded178_bounded
    (linesWeightOkB_cons Padded179_bounded
    (linesWeightOkB_cons Padded180_bounded
    (linesWeightOkB_cons Padded181_bounded
    (linesWeightOkB_cons Padded182_bounded
    (linesWeightOkB_cons Padded183_bounded
    (linesWeightOkB_cons Padded184_bounded
    (linesWeightOkB_cons Padded185_bounded
    (linesWeightOkB_cons Padded186_bounded
    (linesWeightOkB_cons Padded187_bounded
    (linesWeightOkB_cons Padded188_bounded
    (linesWeightOkB_cons Padded189_bounded
    (linesWeightOkB_cons Padded190_bounded
    (linesWeightOkB_cons Padded191_bounded
    (linesWeightOkB_nil)))))))))))))))))

end InitECandidate.Solver.LineBound.Chunk176_191

#print axioms InitECandidate.Solver.LineBound.Chunk176_191.bounded
