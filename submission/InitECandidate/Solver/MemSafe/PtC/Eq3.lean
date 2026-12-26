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


theorem cf_skip : (Wg.costFin .skip).getD 0 = 0 := by simp only [Wg.costFin, costA, Option.getD]
theorem cf_store (a v : ExpHOL 64) : (Wg.costFin (.store a v)).getD 0 = 0 := by simp only [Wg.costFin, costA, Option.getD]
theorem cf_assign_l (x : MlS) (e : ExpHOL 64) : (Wg.costFin (.assign .local x e)).getD 0 = 0 := by simp only [Wg.costFin, costA, Option.getD]
theorem cf_assign_g (x : MlS) (e : ExpHOL 64) : (Wg.costFin (.assign .global x e)).getD 0 = 0 := by simp only [Wg.costFin, costA, Option.getD]
theorem cf_return (e : ExpHOL 64) : (Wg.costFin (.return e)).getD 0 = 0 := by simp only [Wg.costFin, costA, Option.getD]
theorem cf_raise (e : MlS) (v : ExpHOL 64) : (Wg.costFin (.raise e v)).getD 0 = 0 := by simp only [Wg.costFin, costA, Option.getD]

theorem cbk_189 : cbd ptS189 = 0 := by
  unfold ptS189
  try simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise, cbk_190]
  try decide

theorem cbk_188 : cbd ptS188 = 0 := by
  unfold ptS188
  try simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise, cbk_189]
  try decide

theorem cbk_187 : cbd ptS187 = 5314207762463 := by
  unfold ptS187
  try simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise, tblVal_get_account, cbk_192]
  try decide

theorem cbk_186 : cbd ptS186 = 0 := by
  unfold ptS186
  try simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise, cbk_188]
  try decide

theorem cbk_185 : cbd ptS185 = 0 := by
  unfold ptS185
  try simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise]
  try decide

theorem cbk_184 : cbd ptS184 = 9663676434 := by
  unfold ptS184
  try simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise, tblVal_lst_push, cbk_185]
  try decide

theorem cbk_183 : cbd ptS183 = 0 := by
  unfold ptS183
  try simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise]
  try decide

theorem cbk_182 : cbd ptS182 = 0 := by
  unfold ptS182
  try simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise, cbk_183]
  try decide

theorem cbk_181 : cbd ptS181 = 7368219740333352722054609157027 := by
  unfold ptS181
  try simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise, tblVal_clear_account_preserving_balance]
  try decide

theorem cbk_180 : cbd ptS180 = 7368219740333352722054609157027 := by
  unfold ptS180
  try simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise, cbk_181]
  try decide


theorem tblVal_htab_item : tbl (nm "htab_item") = 0 := by
  have h1 : (Shards.finalState.1.lookup (nm "htab_item")).isSome = true := by decide_cbv
  obtain ⟨B, hB⟩ := Option.isSome_iff_exists.mp h1
  have h2 : InitECandidate.Solver.Walk.hFind23 (nm "htab_item") = some 0 := by decide_cbv
  simp only [tbl, hB, if_neg (by decide : nm "htab_item" ≠ nm "encode_receipt"), if_neg (by decide : nm "htab_item" ≠ nm "recover_sender_with_chain_id"), if_neg (by decide : nm "htab_item" ≠ nm "encode_transaction"), if_neg (by decide : nm "htab_item" ≠ nm "check_transaction"), if_neg (by decide : nm "htab_item" ≠ nm "validate_transaction"), if_neg (by decide : nm "htab_item" ≠ nm "calculate_blob_gas_price"), if_neg (by decide : nm "htab_item" ≠ nm "increment_nonce"), if_neg (by decide : nm "htab_item" ≠ nm "set_account_balance"), if_neg (by decide : nm "htab_item" ≠ nm "create_ether"), if_neg (by decide : nm "htab_item" ≠ nm "get_account"), if_neg (by decide : nm "htab_item" ≠ nm "keccak256"), if_neg (by decide : nm "htab_item" ≠ nm "compute_contract_address"), if_neg (by decide : nm "htab_item" ≠ nm "udiv_small5"), h2]

theorem cbk_179 : cbd ptS179 = 7368219740333352722054609157028 := by
  unfold ptS179
  try simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise, tblVal_htab_item, cbk_180]
  try decide

theorem cbk_178 : cbd ptS178 = 165521127142660280 := by
  rw [cbdDeletionLoop]
  decide_cbv

end InitECandidate.Solver.MemSafe.PtC
