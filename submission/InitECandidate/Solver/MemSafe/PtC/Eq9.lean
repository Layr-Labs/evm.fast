import InitECandidate.Solver.MemSafe.PtC.Eq8

/-!
# PtC: literal `cbd` evaluation shard 9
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


theorem cbd_callD (f : MlS) (args : List (ExpHOL 64)) : cbd (callD f args) = 1 + tbl f + 0 := rfl
theorem cbd_callAssign (r : Flapjack.VarKind × MlS) (f : MlS) (args : List (ExpHOL 64)) :
    cbd (.call (some (some r, none)) f args) = 1 + tbl f + 0 := rfl

theorem cbk_117 : cbd ptS117 = 1255040268355201241 := by
  rw [ptS117, cbd, cbk_118]

theorem cbk_116 : cbd ptS116 = 1255040268355201242 := by
  rw [ptS116, cbd, tblVal_min, cbk_117] <;> omega

theorem cbk_115 : cbd ptS115 = 1255040268355201311 := by
  rw [ptS115, cbd, tblVal_udiv_small5, cbk_116] <;> omega

theorem cbk_114 : cbd ptS114 = 1255040268355201311 := by
  rw [ptS114, cbd, cbk_115]

theorem cbk_113 : cbd ptS113 = 2065329481506229879 := by
  rw [ptS113, cbd, tblVal_process_message_call, cbk_114] <;> omega

theorem cbk_112 : cbd ptS112 = 2065329481506229879 := by
  rw [ptS112, cbd, cbk_113]; simp only [cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_111 : cbd ptS111 = 2065329481506229879 := by
  rw [ptS111, cbd, cbk_112]; simp only [cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_110 : cbd ptS110 = 2065329481506229879 := by
  rw [ptS110, cbd, cbk_111]; simp only [cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_109 : cbd ptS109 = 2065329661894856534 := by
  rw [ptS109, cbd, cbk_110, cbd_callD, tblVal_htab_set] <;> omega

theorem cbk_108 : cbd ptS108 = 2065329661894856534 := by
  rw [ptS108, cbd, cbk_109]; simp only [cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_107 : cbd ptS107 = 5314207762463 := by
  rw [ptS107, cbd, cbk_186, cbk_187] <;> omega

theorem cbk_106 : cbd ptS106 = 2065329661894856534 := by
  rw [ptS106, cbd, cbk_108]; simp only [cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

end InitECandidate.Solver.MemSafe.PtC
