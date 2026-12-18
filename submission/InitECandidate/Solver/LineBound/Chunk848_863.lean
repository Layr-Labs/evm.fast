import InitECandidate.Solver.LineBound.Basic
import InitECandidate.Proofs.BackendStages.FinalChunk848_863

/-! Line-length checks for the padded sections of `FinalChunk848_863.padded`
(one kernel-checked Boolean evaluation per baseline `PaddedN` shard). -/

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.LineBound.Chunk848_863
open InitECandidate.Proofs.BackendStages

theorem Padded848_bounded : secLinesWeightOkB Padded848 = true := by kernel_rfl
theorem Padded849_bounded : secLinesWeightOkB Padded849 = true := by kernel_rfl
theorem Padded850_bounded : secLinesWeightOkB Padded850 = true := by kernel_rfl
theorem Padded851_bounded : secLinesWeightOkB Padded851 = true := by kernel_rfl
theorem Padded852_bounded : secLinesWeightOkB Padded852 = true := by kernel_rfl
theorem Padded853_bounded : secLinesWeightOkB Padded853 = true := by kernel_rfl
theorem Padded854_bounded : secLinesWeightOkB Padded854 = true := by kernel_rfl
theorem Padded855_bounded : secLinesWeightOkB Padded855 = true := by kernel_rfl
theorem Padded856_bounded : secLinesWeightOkB Padded856 = true := by kernel_rfl
theorem Padded857_bounded : secLinesWeightOkB Padded857 = true := by kernel_rfl
theorem Padded858_bounded : secLinesWeightOkB Padded858 = true := by kernel_rfl
theorem Padded859_bounded : secLinesWeightOkB Padded859 = true := by kernel_rfl
theorem Padded860_bounded : secLinesWeightOkB Padded860 = true := by kernel_rfl
theorem Padded861_bounded : secLinesWeightOkB Padded861 = true := by kernel_rfl
theorem Padded862_bounded : secLinesWeightOkB Padded862 = true := by kernel_rfl
theorem Padded863_bounded : secLinesWeightOkB Padded863 = true := by kernel_rfl

theorem bounded : linesWeightOkB FinalChunk848_863.padded = true := by
  unfold FinalChunk848_863.padded
  exact (linesWeightOkB_cons Padded848_bounded
    (linesWeightOkB_cons Padded849_bounded
    (linesWeightOkB_cons Padded850_bounded
    (linesWeightOkB_cons Padded851_bounded
    (linesWeightOkB_cons Padded852_bounded
    (linesWeightOkB_cons Padded853_bounded
    (linesWeightOkB_cons Padded854_bounded
    (linesWeightOkB_cons Padded855_bounded
    (linesWeightOkB_cons Padded856_bounded
    (linesWeightOkB_cons Padded857_bounded
    (linesWeightOkB_cons Padded858_bounded
    (linesWeightOkB_cons Padded859_bounded
    (linesWeightOkB_cons Padded860_bounded
    (linesWeightOkB_cons Padded861_bounded
    (linesWeightOkB_cons Padded862_bounded
    (linesWeightOkB_cons Padded863_bounded
    (linesWeightOkB_nil)))))))))))))))))

end InitECandidate.Solver.LineBound.Chunk848_863

#print axioms InitECandidate.Solver.LineBound.Chunk848_863.bounded
