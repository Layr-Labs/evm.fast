import InitECandidate.Solver.MemSafe.PtC.Eq9

/-!
# PtC: literal `cbd` evaluation shard 10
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

theorem cbk_105 : cbd ptS105 = 31631653964029095404 := by
  rw [ptS105, cbd, cbk_107, cbk_106] <;> omega

theorem cbk_104 : cbd ptS104 = 31631653964029095407 := by
  rw [ptS104, cbd, tblVal_alloc, cbk_105] <;> omega

theorem cbk_103 : cbd ptS103 = 1623983678673232 := by
  rw [cbdWarmKey]; decide_cbv

theorem cbk_102 : cbd ptS102 = 31631653964029095407 := by
  rw [ptS102, cbd, cbk_104]; simp only [cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_101 : cbd ptS101 = 31633277947707768639 := by
  rw [ptS101, cbd, cbk_103, cbk_102] <;> omega

theorem cbk_100 : cbd ptS100 = 31633277947707768639 := by
  rw [ptS100, cbd, cbk_101]; simp only [cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_99 : cbd ptS99 = 31633277947707768652 := by
  rw [ptS99, cbd, tblVal_htab_new, cbk_100] <;> omega

theorem cbk_98 : cbd ptS98 = 329871723071176 := by
  rw [cbdWarmAddr]; decide_cbv

theorem cbk_97 : cbd ptS97 = 31633277947707768652 := by
  rw [ptS97, cbd, cbk_99]; simp only [cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_96 : cbd ptS96 = 31633607819430839828 := by
  rw [ptS96, cbd, cbk_98, cbk_97] <;> omega

theorem cbk_95 : cbd ptS95 = 566262288 := by
  rw [cbdWarmPre]; decide_cbv

theorem cbk_94 : cbd ptS94 = 31633607819430839828 := by
  rw [ptS94, cbd, cbk_96]; simp only [cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

end InitECandidate.Solver.MemSafe.PtC
