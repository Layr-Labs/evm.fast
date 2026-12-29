import InitECandidate.Solver.MemSafe.PtC.Eq13

/-!
# PtC: literal `cbd` evaluation shard 14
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

theorem cbk_57 : cbd ptS57 = 1942736628836563054 := by
  rw [ptS57, cbd, cbk_58]

theorem cbk_56 : cbd ptS56 = 10485760 := by
  rw [cbdAlCountLoop]; unfold alCountLoopPrice; norm_num

theorem cbk_55 : cbd ptS55 = 1942736628836563057 := by
  rw [ptS55, cbd, tblVal_alloc, cbk_57] <;> omega

theorem cbk_54 : cbd ptS54 = 1942736628847048817 := by
  rw [ptS54, cbd, cbk_56, cbk_55] <;> omega

theorem cbk_53 : cbd ptS53 = 1942736628847048817 := by
  rw [ptS53, cbd, cbk_54]

theorem cbk_52 : cbd ptS52 = 1942736628847048817 := by
  rw [ptS52, cbd, cbk_53]

theorem cbk_51 : cbd ptS51 = 1942736628847048817 := by
  rw [ptS51, cbd, cbk_52]; simp only [cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_50 : cbd ptS50 = 0 := by
  rw [ptS50]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_49 : cbd ptS49 = 1942736628847048820 := by
  rw [ptS49, cbd, tblVal_alloc, cbk_51] <;> omega

theorem cbk_48 : cbd ptS48 = 1942736628847048820 := by
  rw [ptS48, cbd, cbk_50, cbk_49] <;> omega

theorem cbk_47 : cbd ptS47 = 1942736628847048821 := by
  rw [ptS47, cbd, tblVal_tx_has_access_list, cbk_48] <;> omega

theorem cbk_46 : cbd ptS46 = 1942736628847048821 := by
  rw [ptS46, cbd, cbk_47]

end InitECandidate.Solver.MemSafe.PtC
