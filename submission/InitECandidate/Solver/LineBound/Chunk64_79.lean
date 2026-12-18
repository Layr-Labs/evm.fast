import InitECandidate.Solver.LineBound.Basic
import InitECandidate.Proofs.BackendStages.FinalChunk64_79

/-! Line-length checks for the padded sections of `FinalChunk64_79.padded`
(one kernel-checked Boolean evaluation per baseline `PaddedN` shard). -/

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.LineBound.Chunk64_79
open InitECandidate.Proofs.BackendStages

theorem Padded64_bounded : secLinesWeightOkB Padded64 = true := by kernel_rfl
theorem Padded65_bounded : secLinesWeightOkB Padded65 = true := by kernel_rfl
theorem Padded66_bounded : secLinesWeightOkB Padded66 = true := by kernel_rfl
theorem Padded67_bounded : secLinesWeightOkB Padded67 = true := by kernel_rfl
theorem Padded68_bounded : secLinesWeightOkB Padded68 = true := by kernel_rfl
theorem Padded69_bounded : secLinesWeightOkB Padded69 = true := by kernel_rfl
theorem Padded70_bounded : secLinesWeightOkB Padded70 = true := by kernel_rfl
theorem Padded71_bounded : secLinesWeightOkB Padded71 = true := by kernel_rfl
theorem Padded72_bounded : secLinesWeightOkB Padded72 = true := by kernel_rfl
theorem Padded73_bounded : secLinesWeightOkB Padded73 = true := by kernel_rfl
theorem Padded74_bounded : secLinesWeightOkB Padded74 = true := by kernel_rfl
theorem Padded75_bounded : secLinesWeightOkB Padded75 = true := by kernel_rfl
theorem Padded76_bounded : secLinesWeightOkB Padded76 = true := by kernel_rfl
theorem Padded77_bounded : secLinesWeightOkB Padded77 = true := by kernel_rfl
theorem Padded78_bounded : secLinesWeightOkB Padded78 = true := by kernel_rfl
theorem Padded79_bounded : secLinesWeightOkB Padded79 = true := by kernel_rfl

theorem bounded : linesWeightOkB FinalChunk64_79.padded = true := by
  unfold FinalChunk64_79.padded
  exact (linesWeightOkB_cons Padded64_bounded
    (linesWeightOkB_cons Padded65_bounded
    (linesWeightOkB_cons Padded66_bounded
    (linesWeightOkB_cons Padded67_bounded
    (linesWeightOkB_cons Padded68_bounded
    (linesWeightOkB_cons Padded69_bounded
    (linesWeightOkB_cons Padded70_bounded
    (linesWeightOkB_cons Padded71_bounded
    (linesWeightOkB_cons Padded72_bounded
    (linesWeightOkB_cons Padded73_bounded
    (linesWeightOkB_cons Padded74_bounded
    (linesWeightOkB_cons Padded75_bounded
    (linesWeightOkB_cons Padded76_bounded
    (linesWeightOkB_cons Padded77_bounded
    (linesWeightOkB_cons Padded78_bounded
    (linesWeightOkB_cons Padded79_bounded
    (linesWeightOkB_nil)))))))))))))))))

end InitECandidate.Solver.LineBound.Chunk64_79

#print axioms InitECandidate.Solver.LineBound.Chunk64_79.bounded
