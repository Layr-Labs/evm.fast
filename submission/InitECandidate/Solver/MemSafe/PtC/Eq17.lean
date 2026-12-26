import InitECandidate.Solver.MemSafe.PtC.Eq16

/-!
# PtC: literal `cbd` evaluation shard 17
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

theorem cbk_21 : cbd ptS21 = 31635723864746136070 := by
  rw [ptS21, cbd, cbk_22]; simp only [cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_20 : cbd ptS20 = 31635729074421924012 := by
  rw [ptS20, cbd, tblVal_get_account, cbk_21] <;> omega

theorem cbk_19 : cbd ptS19 = 31635729074421924013 := by
  rw [ptS19, cbd, tblVal_calculate_total_blob_gas, cbk_20] <;> omega

theorem cbk_18 : cbd ptS18 = 31635729074421924013 := by
  rw [ptS18, cbd, cbk_19]; simp only [cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_17 : cbd ptS17 = 31637858334404158243 := by
  rw [ptS17, cbd, tblVal_check_transaction, cbk_18] <;> omega

theorem cbk_16 : cbd ptS16 = 31637858334404158243 := by
  rw [ptS16, cbd, cbk_17]

theorem cbk_15 : cbd ptS15 = 31637858334404158243 := by
  rw [ptS15, cbd, cbk_16]; simp only [cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_14 : cbd ptS14 = 31637858379859228822 := by
  rw [ptS14, cbd, tblVal_validate_transaction, cbk_15] <;> omega

theorem cbk_13 : cbd ptS13 = 385602695682330 := by
  rw [ptS13]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise, tblVal_recover_sender_with_chain_id] <;> omega

theorem cbk_12 : cbd ptS12 = 31637858379859228822 := by
  rw [ptS12, cbd, cbk_14]; simp only [cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_11 : cbd ptS11 = 31638243982554911152 := by
  rw [ptS11, cbd, cbk_13, cbk_12] <;> omega

theorem cbk_10 : cbd ptS10 = 0 := by
  rw [ptS10, cbd, cbk_225]; simp only [cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

end InitECandidate.Solver.MemSafe.PtC
