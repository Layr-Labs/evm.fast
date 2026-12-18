import InitECandidate.Solver.LineBound.Basic
import InitECandidate.Proofs.BackendStages.FinalChunk720_735

/-! Line-length checks for the padded sections of `FinalChunk720_735.padded`
(one kernel-checked Boolean evaluation per baseline `PaddedN` shard). -/

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.LineBound.Chunk720_735
open InitECandidate.Proofs.BackendStages

theorem Padded720_bounded : secLinesWeightOkB Padded720 = true := by kernel_rfl
theorem Padded721_bounded : secLinesWeightOkB Padded721 = true := by kernel_rfl
theorem Padded722_bounded : secLinesWeightOkB Padded722 = true := by kernel_rfl
theorem Padded723_bounded : secLinesWeightOkB Padded723 = true := by kernel_rfl
theorem Padded724_bounded : secLinesWeightOkB Padded724 = true := by kernel_rfl
theorem Padded725_bounded : secLinesWeightOkB Padded725 = true := by kernel_rfl
theorem Padded726_bounded : secLinesWeightOkB Padded726 = true := by kernel_rfl
theorem Padded727_bounded : secLinesWeightOkB Padded727 = true := by kernel_rfl
theorem Padded728_bounded : secLinesWeightOkB Padded728 = true := by kernel_rfl
theorem Padded729_bounded : secLinesWeightOkB Padded729 = true := by kernel_rfl
theorem Padded730_bounded : secLinesWeightOkB Padded730 = true := by kernel_rfl
theorem Padded731_bounded : secLinesWeightOkB Padded731 = true := by kernel_rfl
theorem Padded732_bounded : secLinesWeightOkB Padded732 = true := by kernel_rfl
theorem Padded733_bounded : secLinesWeightOkB Padded733 = true := by kernel_rfl
theorem Padded734_bounded : secLinesWeightOkB Padded734 = true := by kernel_rfl
theorem Padded735_bounded : secLinesWeightOkB Padded735 = true := by kernel_rfl

theorem bounded : linesWeightOkB FinalChunk720_735.padded = true := by
  unfold FinalChunk720_735.padded
  exact (linesWeightOkB_cons Padded720_bounded
    (linesWeightOkB_cons Padded721_bounded
    (linesWeightOkB_cons Padded722_bounded
    (linesWeightOkB_cons Padded723_bounded
    (linesWeightOkB_cons Padded724_bounded
    (linesWeightOkB_cons Padded725_bounded
    (linesWeightOkB_cons Padded726_bounded
    (linesWeightOkB_cons Padded727_bounded
    (linesWeightOkB_cons Padded728_bounded
    (linesWeightOkB_cons Padded729_bounded
    (linesWeightOkB_cons Padded730_bounded
    (linesWeightOkB_cons Padded731_bounded
    (linesWeightOkB_cons Padded732_bounded
    (linesWeightOkB_cons Padded733_bounded
    (linesWeightOkB_cons Padded734_bounded
    (linesWeightOkB_cons Padded735_bounded
    (linesWeightOkB_nil)))))))))))))))))

end InitECandidate.Solver.LineBound.Chunk720_735

#print axioms InitECandidate.Solver.LineBound.Chunk720_735.bounded
