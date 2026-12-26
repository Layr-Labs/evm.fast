import InitECandidate.Solver.MemSafe.PtC.Eq6

/-!
# PtC: literal `cbd` evaluation shard 7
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

theorem cbk_141 : cbd ptS141 = 23733929865699719987 := by
  rw [ptS141, cbd, cbk_142]

theorem cbk_140 : cbd ptS140 = 0 := by
  rw [ptS140]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_139 : cbd ptS139 = 23733929865699719987 := by
  rw [ptS139, cbd, cbk_141]; simp only [cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_138 : cbd ptS138 = 0 := by
  rw [ptS138]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_137 : cbd ptS137 = 23733929865699719987 := by
  rw [ptS137, cbd, cbk_140, cbk_139] <;> omega

theorem cbk_136 : cbd ptS136 = 0 := by
  rw [ptS136]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_135 : cbd ptS135 = 23733929865699719987 := by
  rw [ptS135, cbd, cbk_138, cbk_137] <;> omega

theorem cbk_134 : cbd ptS134 = 0 := by
  rw [ptS134]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_133 : cbd ptS133 = 23733929865699719987 := by
  rw [ptS133, cbd, cbk_136, cbk_135] <;> omega

theorem cbk_132 : cbd ptS132 = 23733929865699719987 := by
  rw [ptS132, cbd, cbk_134, cbk_133] <;> omega

theorem cbk_131 : cbd ptS131 = 0 := by
  rw [ptS131]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_130 : cbd ptS130 = 23733929865699719988 := by
  rw [ptS130, cbd, tblVal_max, cbk_132] <;> omega

end InitECandidate.Solver.MemSafe.PtC
