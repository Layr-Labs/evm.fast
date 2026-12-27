import InitECandidate.Solver.SourceCost.Shards.States

/-!
# Batched `Shards.finalState.1` Membership for `PtC` (`MemSafe/PtC/ShardsSome.lean`)

Minimal-import leaf module so `decide_cbv` evaluates `Shards.finalState.1` in a small
environment and `MemSafe/PtC/Eq0.lean` does not re-run it when `PmcLit` changes.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.MemSafe.PtC
open Flapjack.Pancake.PanLang (MlS)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

private def checkAllIsSome (t : List (MlS × Nat)) (fs : List MlS) : Bool :=
  fs.all (fun f => (t.lookup f).isSome)

theorem all_shards_isSome : checkAllIsSome Shards.finalState.1 [nm "alloc", nm "calculate_blob_gas_price", nm "calculate_total_blob_gas", nm "check_transaction", nm "clear_account_preserving_balance", nm "compute_contract_address", nm "create_ether", nm "encode_receipt", nm "encode_transaction", nm "fee_mul", nm "frame_mem_release", nm "get_account", nm "htab_item", nm "htab_new", nm "htab_set", nm "increment_nonce", nm "keccak256", nm "lst_new", nm "lst_push", nm "max", nm "memcpy", nm "min", nm "msg_new", nm "recover_sender_with_chain_id", nm "scratch_release", nm "set_account_balance", nm "state_fresh_tx", nm "te_new", nm "tx_chain_id", nm "tx_has_access_list", nm "tx_is_blob", nm "tx_is_setcode", nm "u256_sub", nm "udiv_small5", nm "validate_transaction"] = true := by
  decide_cbv

end InitECandidate.Solver.MemSafe.PtC
