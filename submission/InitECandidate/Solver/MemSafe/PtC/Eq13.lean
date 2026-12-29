import InitECandidate.Solver.MemSafe.PtC.Eq12

/-!
# PtC: literal `cbd` evaluation shard 13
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

theorem cbk_69 : cbd ptS69 = 1942736459613667912 := by
  rw [ptS69, cbd, cbk_71, cbk_70] <;> omega

theorem cbk_68 : cbd ptS68 = 0 := by
  rw [ptS68, cbd, cbk_207]; simp only [cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_67 : cbd ptS67 = 1942736459613667913 := by
  rw [ptS67, cbd, tblVal_tx_is_setcode, cbk_69] <;> omega

theorem cbk_66 : cbd ptS66 = 1942736459613667913 := by
  rw [ptS66, cbd, cbk_68, cbk_67] <;> omega

theorem cbk_65 : cbd ptS65 = 1942736459613667914 := by
  rw [ptS65, cbd, tblVal_tx_is_blob, cbk_66] <;> omega

theorem cbk_64 : cbd ptS64 = 1942736459613667914 := by
  rw [ptS64, cbd, cbk_65]; simp only [cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_63 : cbd ptS63 = 1942736459613667914 := by
  rw [ptS63, cbd, cbk_64]; simp only [cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_62 : cbd ptS62 = 1942736459613667914 := by
  rw [ptS62, cbd, cbk_63]; simp only [cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_61 : cbd ptS61 = 169222895140 := by
  rw [cbdAlLoop]; unfold alLoopPrice; norm_num

theorem cbk_60 : cbd ptS60 = 1942736459613667914 := by
  rw [ptS60, cbd, cbk_62]; simp only [cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

theorem cbk_59 : cbd ptS59 = 1942736628836563054 := by
  rw [ptS59, cbd, cbk_61, cbk_60] <;> omega

theorem cbk_58 : cbd ptS58 = 1942736628836563054 := by
  rw [ptS58, cbd, cbk_59]; simp only [cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise] <;> omega

end InitECandidate.Solver.MemSafe.PtC
