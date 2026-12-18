import InitECandidate.Solver.LineBound.Basic
import InitECandidate.Proofs.BackendStages.FinalChunk96_111

/-! Line-length checks for the padded sections of `FinalChunk96_111.padded`
(one kernel-checked Boolean evaluation per baseline `PaddedN` shard). -/

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.LineBound.Chunk96_111
open InitECandidate.Proofs.BackendStages

theorem Padded96_bounded : secLinesWeightOkB Padded96 = true := by kernel_rfl
theorem Padded97_bounded : secLinesWeightOkB Padded97 = true := by kernel_rfl
theorem Padded98_bounded : secLinesWeightOkB Padded98 = true := by kernel_rfl
theorem Padded99_bounded : secLinesWeightOkB Padded99 = true := by kernel_rfl
theorem Padded100_bounded : secLinesWeightOkB Padded100 = true := by kernel_rfl
theorem Padded101_bounded : secLinesWeightOkB Padded101 = true := by kernel_rfl
theorem Padded102_bounded : secLinesWeightOkB Padded102 = true := by kernel_rfl
theorem Padded103_bounded : secLinesWeightOkB Padded103 = true := by kernel_rfl
theorem Padded104_bounded : secLinesWeightOkB Padded104 = true := by kernel_rfl
theorem Padded105_bounded : secLinesWeightOkB Padded105 = true := by kernel_rfl
theorem Padded106_bounded : secLinesWeightOkB Padded106 = true := by kernel_rfl
theorem Padded107_bounded : secLinesWeightOkB Padded107 = true := by kernel_rfl
theorem Padded108_bounded : secLinesWeightOkB Padded108 = true := by kernel_rfl
theorem Padded109_bounded : secLinesWeightOkB Padded109 = true := by kernel_rfl
theorem Padded110_bounded : secLinesWeightOkB Padded110 = true := by kernel_rfl
theorem Padded111_bounded : secLinesWeightOkB Padded111 = true := by kernel_rfl

theorem bounded : linesWeightOkB FinalChunk96_111.padded = true := by
  unfold FinalChunk96_111.padded
  exact (linesWeightOkB_cons Padded96_bounded
    (linesWeightOkB_cons Padded97_bounded
    (linesWeightOkB_cons Padded98_bounded
    (linesWeightOkB_cons Padded99_bounded
    (linesWeightOkB_cons Padded100_bounded
    (linesWeightOkB_cons Padded101_bounded
    (linesWeightOkB_cons Padded102_bounded
    (linesWeightOkB_cons Padded103_bounded
    (linesWeightOkB_cons Padded104_bounded
    (linesWeightOkB_cons Padded105_bounded
    (linesWeightOkB_cons Padded106_bounded
    (linesWeightOkB_cons Padded107_bounded
    (linesWeightOkB_cons Padded108_bounded
    (linesWeightOkB_cons Padded109_bounded
    (linesWeightOkB_cons Padded110_bounded
    (linesWeightOkB_cons Padded111_bounded
    (linesWeightOkB_nil)))))))))))))))))

end InitECandidate.Solver.LineBound.Chunk96_111

#print axioms InitECandidate.Solver.LineBound.Chunk96_111.bounded
