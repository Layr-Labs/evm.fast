import InitECandidate.Solver.MemSafe.PtC.Eq11

/-!
# PtC: literal `cbd` evaluation shard 12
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

theorem cbk_81 : cbd ptS81 = 31633608000385728784 := by
  rw [ptS81, cbd, cbk_82]; simp only [cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_80 : cbd ptS80 = 31633608000385728784 := by
  rw [ptS80, cbd, cbk_81]; simp only [cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_79 : cbd ptS79 = 31633608010049405218 := by
  rw [ptS79, cbd, tblVal_msg_new, cbk_80] <;> omega

theorem cbk_78 : cbd ptS78 = 31633608010049405218 := by
  rw [ptS78, cbd, cbk_79]; simp only [cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_77 : cbd ptS77 = 31633608010049405218 := by
  rw [ptS77, cbd, cbk_78]; simp only [cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_76 : cbd ptS76 = 31633608010049405218 := by
  rw [ptS76, cbd, cbk_77]; simp only [cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_75 : cbd ptS75 = 31633608010049405218 := by
  rw [ptS75, cbd, cbk_76]; simp only [cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_74 : cbd ptS74 = 31633608060894288309 := by
  rw [ptS74, cbd, cbk_75, cbd_callD, tblVal_keccak256] <;> omega

theorem cbk_73 : cbd ptS73 = 31633608060894288312 := by
  rw [ptS73, cbd, tblVal_alloc, cbk_74] <;> omega

theorem cbk_72 : cbd ptS72 = 31633608060894288312 := by
  rw [ptS72, cbd, cbk_73]; simp only [cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_71 : cbd ptS71 = 0 := by
  rw [ptS71, cbd, cbk_206]; simp only [cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_70 : cbd ptS70 = 31633608060894288312 := by
  rw [ptS70, cbd, cbk_72]; simp only [cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

end InitECandidate.Solver.MemSafe.PtC
