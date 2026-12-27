import InitECandidate.Solver.MemSafe.PtC.Eq0

/-!
# PtC: literal `cbd` evaluation shard 1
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

theorem cbk_213 : cbd ptS213 = 19327352860 := by
  rw [ptS213]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise, cbk_214, cbk_215]; try decide

theorem cbk_212 : cbd ptS212 = 356526731849145097327852126237 := by
  rw [ptS212]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise, cbk_213]; decide_cbv

theorem cbk_211 : cbd ptS211 = 356526731849145097327852126237 := by
  rw [ptS211]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise, cbk_212]; try decide

theorem cbk_210 : cbd ptS210 = 356526731849145097327852126237 := by
  rw [ptS210]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise, cbk_211]; try decide

theorem cbk_209 : cbd ptS209 = 356526731849145097327852126237 := by
  rw [ptS209]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise, cbk_210]; try decide

theorem cbk_208 : cbd ptS208 = 356526731849145097327852126237 := by
  rw [ptS208]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise, cbk_209]; try decide

theorem cbk_207 : cbd ptS207 = 0 := by
  rw [ptS207]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise]; try decide

theorem cbk_206 : cbd ptS206 = 0 := by
  rw [ptS206]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise]; try decide

theorem cbk_205 : cbd ptS205 = 180388626655 := by
  rw [ptS205]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise, tblVal_htab_set]; try decide

theorem cbk_204 : cbd ptS204 = 180388626655 := by
  rw [ptS204]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise, cbk_205]; try decide

theorem cbk_203 : cbd ptS203 = 180388626655 := by
  rw [ptS203]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise, tblVal_htab_set]; try decide

theorem cbk_202 : cbd ptS202 = 180388626655 := by
  rw [ptS202]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise, cbk_203]; try decide

end InitECandidate.Solver.MemSafe.PtC
