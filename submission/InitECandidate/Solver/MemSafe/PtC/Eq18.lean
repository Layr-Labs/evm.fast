import InitECandidate.Solver.MemSafe.PtC.Eq17

/-!
# PtC: literal `cbd` evaluation shard 18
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

theorem cbk_9 : cbd ptS9 = 31638243982554911155 := by
  rw [ptS9, cbd, tblVal_alloc, cbk_11] <;> omega

theorem cbk_8 : cbd ptS8 = 31638243982554911155 := by
  rw [ptS8, cbd, cbk_10, cbk_9] <;> omega

theorem cbk_7 : cbd ptS7 = 31638243982554911160 := by
  rw [ptS7, cbd, tblVal_tx_chain_id, cbk_8] <;> omega

theorem cbk_6 : cbd ptS6 = 0 := by
  rw [ptS6]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_5 : cbd ptS5 = 31638243982554911160 := by
  rw [ptS5, cbd, cbk_7]; simp only [cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_4 : cbd ptS4 = 0 := by
  rw [ptS4]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_3 : cbd ptS3 = 31638243982554911160 := by
  rw [ptS3, cbd, cbk_6, cbk_5] <;> omega

theorem cbk_2 : cbd ptS2 = 31638243982554911160 := by
  rw [ptS2, cbd, cbk_4, cbk_3] <;> omega

theorem cbk_1 : cbd ptS1 = 31638308183013783034 := by
  rw [ptS1, cbd, tblVal_encode_transaction, cbk_2] <;> omega

theorem cbk_0 : cbd ptS0 = 31638308183013783034 := by
  rw [ptS0, cbd, cbk_1]; simp only [cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

end InitECandidate.Solver.MemSafe.PtC

#print axioms InitECandidate.Solver.MemSafe.PtC.cbk_0
