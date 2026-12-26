import InitECandidate.Solver.MemSafe.PtC.Eq4

/-!
# PtC: literal `cbd` evaluation shard 5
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

theorem cbk_165 : cbd ptS165 = 23140376785547703798 := by
  rw [ptS165, cbd, tblVal_lst_push, cbk_167] <;> omega

theorem cbk_164 : cbd ptS164 = 23140376785581258230 := by
  rw [ptS164, cbd, cbk_166, cbk_165] <;> omega

theorem cbk_163 : cbd ptS163 = 23140376785581258230 := by
  rw [ptS163, cbd, cbk_164]; simp only [cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_162 : cbd ptS162 = 23140376785581258230 := by
  rw [ptS162, cbd, cbk_163]

theorem cbk_161 : cbd ptS161 = 23140376785581258230 := by
  rw [ptS161, cbd, cbk_162]; simp only [cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_160 : cbd ptS160 = 0 := by
  rw [ptS160]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_159 : cbd ptS159 = 23140376785581258237 := by
  rw [ptS159, cbd, tblVal_lst_new, cbk_161] <;> omega

theorem cbk_158 : cbd ptS158 = 23140376785581258237 := by
  rw [ptS158, cbd, cbk_160, cbk_159] <;> omega

theorem cbk_157 : cbd ptS157 = 263883461754880 := by
  rw [cbdLogPush]; decide_cbv

theorem cbk_156 : cbd ptS156 = 23140376785581258237 := by
  rw [ptS156, cbd, cbk_158]

theorem cbk_155 : cbd ptS155 = 23140640669043013117 := by
  rw [ptS155, cbd, cbk_157, cbk_156] <;> omega

theorem cbk_154 : cbd ptS154 = 23140640669043013117 := by
  rw [ptS154, cbd, cbk_155]; simp only [cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

end InitECandidate.Solver.MemSafe.PtC
