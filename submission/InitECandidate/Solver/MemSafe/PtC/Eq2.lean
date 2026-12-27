import InitECandidate.Solver.MemSafe.PtC.Eq1

/-!
# PtC: literal `cbd` evaluation shard 2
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

theorem cbk_201 : cbd ptS201 = 180388626655 := by
  rw [ptS201]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise, tblVal_htab_set]; try decide

theorem cbk_200 : cbd ptS200 = 180388626655 := by
  rw [ptS200]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise, cbk_201]; try decide

theorem cbk_199 : cbd ptS199 = 0 := by
  rw [ptS199]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise]; try decide

theorem cbk_198 : cbd ptS198 = 0 := by
  rw [ptS198]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise, cbk_199]; try decide

theorem cbk_197 : cbd ptS197 = 0 := by
  rw [ptS197]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise, cbk_198]; try decide

theorem cbk_196 : cbd ptS196 = 0 := by
  rw [ptS196]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise, cbk_197]; try decide

theorem cbk_195 : cbd ptS195 = 104531974518 := by
  rw [ptS195]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise, tblVal_compute_contract_address]; try decide

theorem cbk_194 : cbd ptS194 = 0 := by
  rw [ptS194]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise, cbk_196]; try decide

theorem cbk_193 : cbd ptS193 = 104531974518 := by
  rw [ptS193]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise, cbk_194, cbk_195]; try decide

theorem cbk_192 : cbd ptS192 = 104531974521 := by
  rw [ptS192]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise, tblVal_alloc, cbk_193]; try decide

theorem cbk_191 : cbd ptS191 = 0 := by
  rw [ptS191]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise]; try decide

theorem cbk_190 : cbd ptS190 = 0 := by
  rw [ptS190]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise, cbk_191]; try decide

end InitECandidate.Solver.MemSafe.PtC
