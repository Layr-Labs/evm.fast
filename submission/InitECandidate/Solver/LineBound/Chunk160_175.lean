import InitECandidate.Solver.LineBound.Basic
import InitECandidate.Proofs.BackendStages.FinalChunk160_175

/-! Line-length checks for the padded sections of `FinalChunk160_175.padded`
(one kernel-checked Boolean evaluation per baseline `PaddedN` shard). -/

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.LineBound.Chunk160_175
open InitECandidate.Proofs.BackendStages

theorem Padded160_bounded : secLinesWeightOkB Padded160 = true := by kernel_rfl
theorem Padded161_bounded : secLinesWeightOkB Padded161 = true := by kernel_rfl
theorem Padded162_bounded : secLinesWeightOkB Padded162 = true := by kernel_rfl
theorem Padded163_bounded : secLinesWeightOkB Padded163 = true := by kernel_rfl
theorem Padded164_bounded : secLinesWeightOkB Padded164 = true := by kernel_rfl
theorem Padded165_bounded : secLinesWeightOkB Padded165 = true := by kernel_rfl
theorem Padded166_bounded : secLinesWeightOkB Padded166 = true := by kernel_rfl
theorem Padded167_bounded : secLinesWeightOkB Padded167 = true := by kernel_rfl
theorem Padded168_bounded : secLinesWeightOkB Padded168 = true := by kernel_rfl
theorem Padded169_bounded : secLinesWeightOkB Padded169 = true := by kernel_rfl
theorem Padded170_bounded : secLinesWeightOkB Padded170 = true := by kernel_rfl
theorem Padded171_bounded : secLinesWeightOkB Padded171 = true := by kernel_rfl
theorem Padded172_bounded : secLinesWeightOkB Padded172 = true := by kernel_rfl
theorem Padded173_bounded : secLinesWeightOkB Padded173 = true := by kernel_rfl
theorem Padded174_bounded : secLinesWeightOkB Padded174 = true := by kernel_rfl
theorem Padded175_bounded : secLinesWeightOkB Padded175 = true := by kernel_rfl

theorem bounded : linesWeightOkB FinalChunk160_175.padded = true := by
  unfold FinalChunk160_175.padded
  exact (linesWeightOkB_cons Padded160_bounded
    (linesWeightOkB_cons Padded161_bounded
    (linesWeightOkB_cons Padded162_bounded
    (linesWeightOkB_cons Padded163_bounded
    (linesWeightOkB_cons Padded164_bounded
    (linesWeightOkB_cons Padded165_bounded
    (linesWeightOkB_cons Padded166_bounded
    (linesWeightOkB_cons Padded167_bounded
    (linesWeightOkB_cons Padded168_bounded
    (linesWeightOkB_cons Padded169_bounded
    (linesWeightOkB_cons Padded170_bounded
    (linesWeightOkB_cons Padded171_bounded
    (linesWeightOkB_cons Padded172_bounded
    (linesWeightOkB_cons Padded173_bounded
    (linesWeightOkB_cons Padded174_bounded
    (linesWeightOkB_cons Padded175_bounded
    (linesWeightOkB_nil)))))))))))))))))

end InitECandidate.Solver.LineBound.Chunk160_175

#print axioms InitECandidate.Solver.LineBound.Chunk160_175.bounded
