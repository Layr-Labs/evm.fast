import InitECandidate.Solver.MemSafe.PtC.Eq2

/-!
# PtC: literal `cbd` evaluation shard 3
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


theorem cbk_189 : cbd ptS189 = 0 := by
  rw [ptS189]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise, cbk_190]; try decide

theorem cbk_188 : cbd ptS188 = 0 := by
  rw [ptS188]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise, cbk_189]; try decide

theorem cbk_187 : cbd ptS187 = 5314207762463 := by
  rw [ptS187]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise, tblVal_get_account, cbk_192]; try decide

theorem cbk_186 : cbd ptS186 = 0 := by
  rw [ptS186]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise, cbk_188]; try decide

theorem cbk_185 : cbd ptS185 = 0 := by
  rw [ptS185]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise]; try decide

theorem cbk_184 : cbd ptS184 = 9663676434 := by
  rw [ptS184]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise, tblVal_lst_push, cbk_185]; try decide

theorem cbk_183 : cbd ptS183 = 0 := by
  rw [ptS183]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise]; try decide

theorem cbk_182 : cbd ptS182 = 0 := by
  rw [ptS182]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise, cbk_183]; try decide

theorem cbk_181 : cbd ptS181 = 7368219740333352722054609157027 := by
  rw [ptS181]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise, tblVal_clear_account_preserving_balance]; try decide

theorem cbk_180 : cbd ptS180 = 7368219740333352722054609157027 := by
  rw [ptS180]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise, cbk_181]; try decide


theorem tblVal_htab_item : tbl (nm "htab_item") = 0 :=
  tbl_of_hFind23 (List.all_eq_true.mp all_shards_isSome (nm "htab_item") (by decide))
    (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
    (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
    (beq_iff_eq.mp (List.all_eq_true.mp all_hFind23 (nm "htab_item", 0) (by decide)))

theorem cbk_179 : cbd ptS179 = 7368219740333352722054609157028 := by
  rw [ptS179]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise, tblVal_htab_item, cbk_180]; try decide

theorem cbk_178 : cbd ptS178 = 165521127142660280 := by
  rw [cbdDeletionLoop]
  decide +kernel

end InitECandidate.Solver.MemSafe.PtC
