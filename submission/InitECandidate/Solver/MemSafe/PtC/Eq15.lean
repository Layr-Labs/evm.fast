import InitECandidate.Solver.MemSafe.PtC.Eq14

/-!
# PtC: literal `cbd` evaluation shard 15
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

theorem cbk_45 : cbd ptS45 = 31633608230127669221 := by
  rw [ptS45, cbd, cbk_46]; simp only [cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_44 : cbd ptS44 = 31633608230127669221 := by
  rw [ptS44, cbd, cbk_45]; simp only [cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_43 : cbd ptS43 = 0 := by
  rw [ptS43]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_42 : cbd ptS42 = 31633608230127669221 := by
  rw [ptS42, cbd, cbk_44]; simp only [cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_41 : cbd ptS41 = 31633608230127669221 := by
  rw [ptS41, cbd, cbk_43, cbk_42] <;> omega

theorem cbk_40 : cbd ptS40 = 31633608230127669221 := by
  rw [ptS40, cbd, cbk_41]; simp only [cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_39 : cbd ptS39 = 31633608230127669221 := by
  rw [ptS39, cbd, cbk_40]; simp only [cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_38 : cbd ptS38 = 31633608239791345655 := by
  rw [ptS38, cbd, tblVal_te_new, cbk_39] <;> omega

theorem cbk_37 : cbd ptS37 = 31633608239791345655 := by
  rw [ptS37, cbd, cbk_38]; simp only [cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_36 : cbd ptS36 = 31633608322082815529 := by
  rw [ptS36, cbd, cbk_37, cbd_callD, tblVal_set_account_balance] <;> omega

theorem cbk_35 : cbd ptS35 = 31633608322082815530 := by
  rw [ptS35, cbd, cbk_36, cbd_callAssign, tblVal_u256_sub] <;> omega

theorem cbk_34 : cbd ptS34 = 31633608322082815531 := by
  rw [ptS34, cbd, cbk_35, cbd_callAssign, tblVal_u256_sub] <;> omega

end InitECandidate.Solver.MemSafe.PtC
