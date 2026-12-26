import InitECandidate.Solver.MemSafe.PtC.Eq10

/-!
# PtC: literal `cbd` evaluation shard 11
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false
set_option linter.unusedSimpArgs false

namespace InitECandidate.Solver.MemSafe.PtC
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Frames InitECandidate.Solver.MemSafe.Entry
open InitECandidate.Solver.MemSafe.Ptx InitECandidate.Solver.MemSafe.Hooks

theorem cbk_93 : cbd ptS93 = 31633607819997102116 := by
  rw [ptS93, cbd, cbk_95, cbk_94] <;> omega

theorem cbk_92 : cbd ptS92 = 31633607819997102116 := by
  rw [ptS92, cbd, cbk_93]; simp only [cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_91 : cbd ptS91 = 31633607819997102116 := by
  rw [ptS91, cbd, cbk_92]; simp only [cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_90 : cbd ptS90 = 31633608000385728771 := by
  rw [ptS90, cbd, cbk_91, cbd_callD, tblVal_htab_set] <;> omega

theorem cbk_89 : cbd ptS89 = 31633608000385728771 := by
  rw [ptS89, cbd, cbk_90]; simp only [cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_88 : cbd ptS88 = 0 := by
  rw [ptS88]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_87 : cbd ptS87 = 31633608000385728784 := by
  rw [ptS87, cbd, tblVal_htab_new, cbk_89] <;> omega

theorem cbk_86 : cbd ptS86 = 31633608000385728784 := by
  rw [ptS86, cbd, cbk_88, cbk_87] <;> omega

theorem cbk_85 : cbd ptS85 = 31633608000385728784 := by
  rw [ptS85, cbd, cbk_86]; simp only [cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_84 : cbd ptS84 = 31633608000385728784 := by
  rw [ptS84, cbd, cbk_85]; simp only [cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_83 : cbd ptS83 = 31633608000385728784 := by
  rw [ptS83, cbd, cbk_84]; simp only [cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_82 : cbd ptS82 = 31633608000385728784 := by
  rw [ptS82, cbd, cbk_83]; simp only [cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

end InitECandidate.Solver.MemSafe.PtC
