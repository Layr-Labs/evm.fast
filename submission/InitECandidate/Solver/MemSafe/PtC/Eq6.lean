import InitECandidate.Solver.MemSafe.PtC.Eq5

/-!
# PtC: literal `cbd` evaluation shard 6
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

theorem cbk_153 : cbd ptS153 = 23140640669043013117 := by
  rw [ptS153, cbd, cbk_154]

theorem cbk_152 : cbd ptS152 = 0 := by
  rw [ptS152]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_151 : cbd ptS151 = 23140640669043013117 := by
  rw [ptS151, cbd, cbk_153]

theorem cbk_150 : cbd ptS150 = 0 := by
  rw [ptS150]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_149 : cbd ptS149 = 23140640669043013117 := by
  rw [ptS149, cbd, cbk_152, cbk_151] <;> omega

theorem cbk_148 : cbd ptS148 = 23140640669043013117 := by
  rw [ptS148, cbd, cbk_150, cbk_149] <;> omega

theorem cbk_147 : cbd ptS147 = 0 := by
  rw [ptS147]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_146 : cbd ptS146 = 23733929865699719980 := by
  rw [ptS146, cbd, tblVal_encode_receipt, cbk_148] <;> omega

theorem cbk_145 : cbd ptS145 = 23733929865699719980 := by
  rw [ptS145, cbd, cbk_147, cbk_146] <;> omega

theorem cbk_144 : cbd ptS144 = 7 := by
  rw [ptS144]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise, tblVal_lst_new] <;> omega

theorem cbk_143 : cbd ptS143 = 23733929865699719980 := by
  rw [ptS143, cbd, cbk_145]

theorem cbk_142 : cbd ptS142 = 23733929865699719987 := by
  rw [ptS142, cbd, cbk_144, cbk_143] <;> omega

end InitECandidate.Solver.MemSafe.PtC
