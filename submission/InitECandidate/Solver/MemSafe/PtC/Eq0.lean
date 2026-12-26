import InitECandidate.Solver.MemSafe.PtC.PmcLit

/-!
# PtC: literal `cbd` evaluation shard 0 (batched table lookups + `cbk_225..214`)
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

theorem addCostValues {callCost tailCost callValue tailValue total : Nat}
    (hCall : callCost = callValue) (hTail : tailCost = tailValue)
    (hTotal : callValue + tailValue = total) : callCost + tailCost = total := by
  rw [hCall, hTail, hTotal]

private def checkAllIsSome (t : List (MlS × Nat)) (fs : List MlS) : Bool :=
  fs.all (fun f => (t.lookup f).isSome)

private def checkAllLookup (t : List (MlS × Nat)) (ps : List (MlS × Nat)) : Bool :=
  ps.all (fun p => t.lookup p.1 == some p.2)

private theorem all_shards_isSome : checkAllIsSome Shards.finalState.1 [nm "alloc", nm "calculate_blob_gas_price", nm "calculate_total_blob_gas", nm "check_transaction", nm "clear_account_preserving_balance", nm "compute_contract_address", nm "create_ether", nm "encode_receipt", nm "encode_transaction", nm "fee_mul", nm "frame_mem_release", nm "get_account", nm "htab_new", nm "htab_set", nm "increment_nonce", nm "keccak256", nm "lst_new", nm "lst_push", nm "max", nm "memcpy", nm "min", nm "msg_new", nm "recover_sender_with_chain_id", nm "scratch_release", nm "set_account_balance", nm "state_fresh_tx", nm "te_new", nm "tx_chain_id", nm "tx_has_access_list", nm "tx_is_blob", nm "tx_is_setcode", nm "u256_sub", nm "udiv_small5", nm "validate_transaction"] = true := by
  decide_cbv

private theorem all_hFind23 : checkAllLookup InitECandidate.Solver.Walk.HChunk.hd23I.1 [(nm "alloc", 2), (nm "calculate_total_blob_gas", 0), (nm "clear_account_preserving_balance", 7368219740333352722054609157026), (nm "fee_mul", 17), (nm "frame_mem_release", 0), (nm "htab_new", 12), (nm "htab_set", 180388626654), (nm "lst_new", 6), (nm "lst_push", 9663676433), (nm "max", 0), (nm "memcpy", 9663676429), (nm "min", 0), (nm "msg_new", 9663676433), (nm "scratch_release", 0), (nm "state_fresh_tx", 107), (nm "te_new", 9663676433), (nm "tx_chain_id", 4), (nm "tx_has_access_list", 0), (nm "tx_is_blob", 0), (nm "tx_is_setcode", 0), (nm "u256_sub", 0)] = true := by
  decide_cbv

theorem tblVal_alloc : tbl (nm "alloc") = 2 := by
  have h1 : (Shards.finalState.1.lookup (nm "alloc")).isSome = true := List.all_eq_true.mp all_shards_isSome (nm "alloc") (by decide)
  obtain ⟨B, hB⟩ := Option.isSome_iff_exists.mp h1
  have h2 : InitECandidate.Solver.Walk.hFind23 (nm "alloc") = some 2 := beq_iff_eq.mp (List.all_eq_true.mp all_hFind23 (nm "alloc", 2) (by decide))
  simp only [tbl, hB, if_neg (by decide : nm "alloc" ≠ nm "encode_receipt"), if_neg (by decide : nm "alloc" ≠ nm "recover_sender_with_chain_id"), if_neg (by decide : nm "alloc" ≠ nm "encode_transaction"), if_neg (by decide : nm "alloc" ≠ nm "check_transaction"), if_neg (by decide : nm "alloc" ≠ nm "validate_transaction"), if_neg (by decide : nm "alloc" ≠ nm "calculate_blob_gas_price"), if_neg (by decide : nm "alloc" ≠ nm "increment_nonce"), if_neg (by decide : nm "alloc" ≠ nm "set_account_balance"), if_neg (by decide : nm "alloc" ≠ nm "create_ether"), if_neg (by decide : nm "alloc" ≠ nm "get_account"), if_neg (by decide : nm "alloc" ≠ nm "keccak256"), if_neg (by decide : nm "alloc" ≠ nm "compute_contract_address"), if_neg (by decide : nm "alloc" ≠ nm "udiv_small5"), h2]

theorem tblVal_calculate_blob_gas_price : tbl (nm "calculate_blob_gas_price") = 2115460371850627 := by
  have h1 : (Shards.finalState.1.lookup (nm "calculate_blob_gas_price")).isSome = true := List.all_eq_true.mp all_shards_isSome (nm "calculate_blob_gas_price") (by decide)
  obtain ⟨B, hB⟩ := Option.isSome_iff_exists.mp h1
  have hval : InitECandidate.Solver.Divm.BlobFast.bCalcBlobFast = 2115460371850627 := by decide_cbv
  simp only [tbl, hB, if_neg (by decide : nm "calculate_blob_gas_price" ≠ nm "encode_receipt"), if_neg (by decide : nm "calculate_blob_gas_price" ≠ nm "recover_sender_with_chain_id"), if_neg (by decide : nm "calculate_blob_gas_price" ≠ nm "encode_transaction"), if_neg (by decide : nm "calculate_blob_gas_price" ≠ nm "check_transaction"), if_neg (by decide : nm "calculate_blob_gas_price" ≠ nm "validate_transaction"), eq_self, ite_true, hval]

theorem tblVal_calculate_total_blob_gas : tbl (nm "calculate_total_blob_gas") = 0 := by
  have h1 : (Shards.finalState.1.lookup (nm "calculate_total_blob_gas")).isSome = true := List.all_eq_true.mp all_shards_isSome (nm "calculate_total_blob_gas") (by decide)
  obtain ⟨B, hB⟩ := Option.isSome_iff_exists.mp h1
  have h2 : InitECandidate.Solver.Walk.hFind23 (nm "calculate_total_blob_gas") = some 0 := beq_iff_eq.mp (List.all_eq_true.mp all_hFind23 (nm "calculate_total_blob_gas", 0) (by decide))
  simp only [tbl, hB, if_neg (by decide : nm "calculate_total_blob_gas" ≠ nm "encode_receipt"), if_neg (by decide : nm "calculate_total_blob_gas" ≠ nm "recover_sender_with_chain_id"), if_neg (by decide : nm "calculate_total_blob_gas" ≠ nm "encode_transaction"), if_neg (by decide : nm "calculate_total_blob_gas" ≠ nm "check_transaction"), if_neg (by decide : nm "calculate_total_blob_gas" ≠ nm "validate_transaction"), if_neg (by decide : nm "calculate_total_blob_gas" ≠ nm "calculate_blob_gas_price"), if_neg (by decide : nm "calculate_total_blob_gas" ≠ nm "increment_nonce"), if_neg (by decide : nm "calculate_total_blob_gas" ≠ nm "set_account_balance"), if_neg (by decide : nm "calculate_total_blob_gas" ≠ nm "create_ether"), if_neg (by decide : nm "calculate_total_blob_gas" ≠ nm "get_account"), if_neg (by decide : nm "calculate_total_blob_gas" ≠ nm "keccak256"), if_neg (by decide : nm "calculate_total_blob_gas" ≠ nm "compute_contract_address"), if_neg (by decide : nm "calculate_total_blob_gas" ≠ nm "udiv_small5"), h2]

theorem tblVal_check_transaction : tbl (nm "check_transaction") = 2129259982234229 := by
  have h1 : (Shards.finalState.1.lookup (nm "check_transaction")).isSome = true := List.all_eq_true.mp all_shards_isSome (nm "check_transaction") (by decide)
  obtain ⟨B, hB⟩ := Option.isSome_iff_exists.mp h1
  have hval : InitECandidate.Solver.M6.PtCFast2.bCheckTxFast = 2129259982234229 := by decide_cbv
  simp only [tbl, hB, if_neg (by decide : nm "check_transaction" ≠ nm "encode_receipt"), if_neg (by decide : nm "check_transaction" ≠ nm "recover_sender_with_chain_id"), if_neg (by decide : nm "check_transaction" ≠ nm "encode_transaction"), eq_self, ite_true, hval]

theorem tblVal_clear_account_preserving_balance : tbl (nm "clear_account_preserving_balance") = 7368219740333352722054609157026 := by
  have h1 : (Shards.finalState.1.lookup (nm "clear_account_preserving_balance")).isSome = true := List.all_eq_true.mp all_shards_isSome (nm "clear_account_preserving_balance") (by decide)
  obtain ⟨B, hB⟩ := Option.isSome_iff_exists.mp h1
  have h2 : InitECandidate.Solver.Walk.hFind23 (nm "clear_account_preserving_balance") = some 7368219740333352722054609157026 := beq_iff_eq.mp (List.all_eq_true.mp all_hFind23 (nm "clear_account_preserving_balance", 7368219740333352722054609157026) (by decide))
  simp only [tbl, hB, if_neg (by decide : nm "clear_account_preserving_balance" ≠ nm "encode_receipt"), if_neg (by decide : nm "clear_account_preserving_balance" ≠ nm "recover_sender_with_chain_id"), if_neg (by decide : nm "clear_account_preserving_balance" ≠ nm "encode_transaction"), if_neg (by decide : nm "clear_account_preserving_balance" ≠ nm "check_transaction"), if_neg (by decide : nm "clear_account_preserving_balance" ≠ nm "validate_transaction"), if_neg (by decide : nm "clear_account_preserving_balance" ≠ nm "calculate_blob_gas_price"), if_neg (by decide : nm "clear_account_preserving_balance" ≠ nm "increment_nonce"), if_neg (by decide : nm "clear_account_preserving_balance" ≠ nm "set_account_balance"), if_neg (by decide : nm "clear_account_preserving_balance" ≠ nm "create_ether"), if_neg (by decide : nm "clear_account_preserving_balance" ≠ nm "get_account"), if_neg (by decide : nm "clear_account_preserving_balance" ≠ nm "keccak256"), if_neg (by decide : nm "clear_account_preserving_balance" ≠ nm "compute_contract_address"), if_neg (by decide : nm "clear_account_preserving_balance" ≠ nm "udiv_small5"), h2]

theorem tblVal_compute_contract_address : tbl (nm "compute_contract_address") = 104531974517 := by
  have h1 : (Shards.finalState.1.lookup (nm "compute_contract_address")).isSome = true := List.all_eq_true.mp all_shards_isSome (nm "compute_contract_address") (by decide)
  obtain ⟨B, hB⟩ := Option.isSome_iff_exists.mp h1
  have hval : InitECandidate.Solver.Tight2.ccaPriceFast = 104531974517 := by decide_cbv
  simp only [tbl, hB, if_neg (by decide : nm "compute_contract_address" ≠ nm "encode_receipt"), if_neg (by decide : nm "compute_contract_address" ≠ nm "recover_sender_with_chain_id"), if_neg (by decide : nm "compute_contract_address" ≠ nm "encode_transaction"), if_neg (by decide : nm "compute_contract_address" ≠ nm "check_transaction"), if_neg (by decide : nm "compute_contract_address" ≠ nm "validate_transaction"), if_neg (by decide : nm "compute_contract_address" ≠ nm "calculate_blob_gas_price"), if_neg (by decide : nm "compute_contract_address" ≠ nm "increment_nonce"), if_neg (by decide : nm "compute_contract_address" ≠ nm "set_account_balance"), if_neg (by decide : nm "compute_contract_address" ≠ nm "create_ether"), if_neg (by decide : nm "compute_contract_address" ≠ nm "get_account"), if_neg (by decide : nm "compute_contract_address" ≠ nm "keccak256"), eq_self, ite_true, hval]

theorem tblVal_create_ether : tbl (nm "create_ether") = 82291469874 := by
  have h1 : (Shards.finalState.1.lookup (nm "create_ether")).isSome = true := List.all_eq_true.mp all_shards_isSome (nm "create_ether") (by decide)
  obtain ⟨B, hB⟩ := Option.isSome_iff_exists.mp h1
  have hval : InitECandidate.Solver.Dst.bCE = 82291469874 := by decide_cbv
  simp only [tbl, hB, if_neg (by decide : nm "create_ether" ≠ nm "encode_receipt"), if_neg (by decide : nm "create_ether" ≠ nm "recover_sender_with_chain_id"), if_neg (by decide : nm "create_ether" ≠ nm "encode_transaction"), if_neg (by decide : nm "create_ether" ≠ nm "check_transaction"), if_neg (by decide : nm "create_ether" ≠ nm "validate_transaction"), if_neg (by decide : nm "create_ether" ≠ nm "calculate_blob_gas_price"), if_neg (by decide : nm "create_ether" ≠ nm "increment_nonce"), if_neg (by decide : nm "create_ether" ≠ nm "set_account_balance"), eq_self, ite_true, hval]

theorem tblVal_encode_receipt : tbl (nm "encode_receipt") = 593289196656706862 := by
  have h1 : (Shards.finalState.1.lookup (nm "encode_receipt")).isSome = true := List.all_eq_true.mp all_shards_isSome (nm "encode_receipt") (by decide)
  obtain ⟨B, hB⟩ := Option.isSome_iff_exists.mp h1
  have hval : InitECandidate.Solver.Tight2.rcptPriceFast = 593289196656706862 := by decide_cbv
  simp only [tbl, hB, eq_self, ite_true, hval]

theorem tblVal_encode_transaction : tbl (nm "encode_transaction") = 64200458871873 := by
  have h1 : (Shards.finalState.1.lookup (nm "encode_transaction")).isSome = true := List.all_eq_true.mp all_shards_isSome (nm "encode_transaction") (by decide)
  obtain ⟨B, hB⟩ := Option.isSome_iff_exists.mp h1
  have hval : InitECandidate.Solver.Tight2.encodeTxFastPrice = 64200458871873 := by decide_cbv
  simp only [tbl, hB, if_neg (by decide : nm "encode_transaction" ≠ nm "encode_receipt"), if_neg (by decide : nm "encode_transaction" ≠ nm "recover_sender_with_chain_id"), eq_self, ite_true, hval]

theorem tblVal_fee_mul : tbl (nm "fee_mul") = 17 := by
  have h1 : (Shards.finalState.1.lookup (nm "fee_mul")).isSome = true := List.all_eq_true.mp all_shards_isSome (nm "fee_mul") (by decide)
  obtain ⟨B, hB⟩ := Option.isSome_iff_exists.mp h1
  have h2 : InitECandidate.Solver.Walk.hFind23 (nm "fee_mul") = some 17 := beq_iff_eq.mp (List.all_eq_true.mp all_hFind23 (nm "fee_mul", 17) (by decide))
  simp only [tbl, hB, if_neg (by decide : nm "fee_mul" ≠ nm "encode_receipt"), if_neg (by decide : nm "fee_mul" ≠ nm "recover_sender_with_chain_id"), if_neg (by decide : nm "fee_mul" ≠ nm "encode_transaction"), if_neg (by decide : nm "fee_mul" ≠ nm "check_transaction"), if_neg (by decide : nm "fee_mul" ≠ nm "validate_transaction"), if_neg (by decide : nm "fee_mul" ≠ nm "calculate_blob_gas_price"), if_neg (by decide : nm "fee_mul" ≠ nm "increment_nonce"), if_neg (by decide : nm "fee_mul" ≠ nm "set_account_balance"), if_neg (by decide : nm "fee_mul" ≠ nm "create_ether"), if_neg (by decide : nm "fee_mul" ≠ nm "get_account"), if_neg (by decide : nm "fee_mul" ≠ nm "keccak256"), if_neg (by decide : nm "fee_mul" ≠ nm "compute_contract_address"), if_neg (by decide : nm "fee_mul" ≠ nm "udiv_small5"), h2]

theorem tblVal_frame_mem_release : tbl (nm "frame_mem_release") = 0 := by
  have h1 : (Shards.finalState.1.lookup (nm "frame_mem_release")).isSome = true := List.all_eq_true.mp all_shards_isSome (nm "frame_mem_release") (by decide)
  obtain ⟨B, hB⟩ := Option.isSome_iff_exists.mp h1
  have h2 : InitECandidate.Solver.Walk.hFind23 (nm "frame_mem_release") = some 0 := beq_iff_eq.mp (List.all_eq_true.mp all_hFind23 (nm "frame_mem_release", 0) (by decide))
  simp only [tbl, hB, if_neg (by decide : nm "frame_mem_release" ≠ nm "encode_receipt"), if_neg (by decide : nm "frame_mem_release" ≠ nm "recover_sender_with_chain_id"), if_neg (by decide : nm "frame_mem_release" ≠ nm "encode_transaction"), if_neg (by decide : nm "frame_mem_release" ≠ nm "check_transaction"), if_neg (by decide : nm "frame_mem_release" ≠ nm "validate_transaction"), if_neg (by decide : nm "frame_mem_release" ≠ nm "calculate_blob_gas_price"), if_neg (by decide : nm "frame_mem_release" ≠ nm "increment_nonce"), if_neg (by decide : nm "frame_mem_release" ≠ nm "set_account_balance"), if_neg (by decide : nm "frame_mem_release" ≠ nm "create_ether"), if_neg (by decide : nm "frame_mem_release" ≠ nm "get_account"), if_neg (by decide : nm "frame_mem_release" ≠ nm "keccak256"), if_neg (by decide : nm "frame_mem_release" ≠ nm "compute_contract_address"), if_neg (by decide : nm "frame_mem_release" ≠ nm "udiv_small5"), h2]

theorem tblVal_get_account : tbl (nm "get_account") = 5209675787941 := by
  have h1 : (Shards.finalState.1.lookup (nm "get_account")).isSome = true := List.all_eq_true.mp all_shards_isSome (nm "get_account") (by decide)
  obtain ⟨B, hB⟩ := Option.isSome_iff_exists.mp h1
  have hval : InitECandidate.Solver.Band3.GetAcctFast.pGetAcct = 5209675787941 := by decide_cbv
  simp only [tbl, hB, if_neg (by decide : nm "get_account" ≠ nm "encode_receipt"), if_neg (by decide : nm "get_account" ≠ nm "recover_sender_with_chain_id"), if_neg (by decide : nm "get_account" ≠ nm "encode_transaction"), if_neg (by decide : nm "get_account" ≠ nm "check_transaction"), if_neg (by decide : nm "get_account" ≠ nm "validate_transaction"), if_neg (by decide : nm "get_account" ≠ nm "calculate_blob_gas_price"), if_neg (by decide : nm "get_account" ≠ nm "increment_nonce"), if_neg (by decide : nm "get_account" ≠ nm "set_account_balance"), if_neg (by decide : nm "get_account" ≠ nm "create_ether"), eq_self, ite_true, hval]

theorem tblVal_htab_new : tbl (nm "htab_new") = 12 := by
  have h1 : (Shards.finalState.1.lookup (nm "htab_new")).isSome = true := List.all_eq_true.mp all_shards_isSome (nm "htab_new") (by decide)
  obtain ⟨B, hB⟩ := Option.isSome_iff_exists.mp h1
  have h2 : InitECandidate.Solver.Walk.hFind23 (nm "htab_new") = some 12 := beq_iff_eq.mp (List.all_eq_true.mp all_hFind23 (nm "htab_new", 12) (by decide))
  simp only [tbl, hB, if_neg (by decide : nm "htab_new" ≠ nm "encode_receipt"), if_neg (by decide : nm "htab_new" ≠ nm "recover_sender_with_chain_id"), if_neg (by decide : nm "htab_new" ≠ nm "encode_transaction"), if_neg (by decide : nm "htab_new" ≠ nm "check_transaction"), if_neg (by decide : nm "htab_new" ≠ nm "validate_transaction"), if_neg (by decide : nm "htab_new" ≠ nm "calculate_blob_gas_price"), if_neg (by decide : nm "htab_new" ≠ nm "increment_nonce"), if_neg (by decide : nm "htab_new" ≠ nm "set_account_balance"), if_neg (by decide : nm "htab_new" ≠ nm "create_ether"), if_neg (by decide : nm "htab_new" ≠ nm "get_account"), if_neg (by decide : nm "htab_new" ≠ nm "keccak256"), if_neg (by decide : nm "htab_new" ≠ nm "compute_contract_address"), if_neg (by decide : nm "htab_new" ≠ nm "udiv_small5"), h2]

theorem tblVal_htab_set : tbl (nm "htab_set") = 180388626654 := by
  have h1 : (Shards.finalState.1.lookup (nm "htab_set")).isSome = true := List.all_eq_true.mp all_shards_isSome (nm "htab_set") (by decide)
  obtain ⟨B, hB⟩ := Option.isSome_iff_exists.mp h1
  have h2 : InitECandidate.Solver.Walk.hFind23 (nm "htab_set") = some 180388626654 := beq_iff_eq.mp (List.all_eq_true.mp all_hFind23 (nm "htab_set", 180388626654) (by decide))
  simp only [tbl, hB, if_neg (by decide : nm "htab_set" ≠ nm "encode_receipt"), if_neg (by decide : nm "htab_set" ≠ nm "recover_sender_with_chain_id"), if_neg (by decide : nm "htab_set" ≠ nm "encode_transaction"), if_neg (by decide : nm "htab_set" ≠ nm "check_transaction"), if_neg (by decide : nm "htab_set" ≠ nm "validate_transaction"), if_neg (by decide : nm "htab_set" ≠ nm "calculate_blob_gas_price"), if_neg (by decide : nm "htab_set" ≠ nm "increment_nonce"), if_neg (by decide : nm "htab_set" ≠ nm "set_account_balance"), if_neg (by decide : nm "htab_set" ≠ nm "create_ether"), if_neg (by decide : nm "htab_set" ≠ nm "get_account"), if_neg (by decide : nm "htab_set" ≠ nm "keccak256"), if_neg (by decide : nm "htab_set" ≠ nm "compute_contract_address"), if_neg (by decide : nm "htab_set" ≠ nm "udiv_small5"), h2]

theorem tblVal_incorporate_tx_into_block : tbl (nm "incorporate_tx_into_block") = 22974855648741367081 := by
  rw [tbl_inc]; decide_cbv

theorem tblVal_increment_nonce : tbl (nm "increment_nonce") = 82291469873 := by
  have h1 : (Shards.finalState.1.lookup (nm "increment_nonce")).isSome = true := List.all_eq_true.mp all_shards_isSome (nm "increment_nonce") (by decide)
  obtain ⟨B, hB⟩ := Option.isSome_iff_exists.mp h1
  have hval : InitECandidate.Solver.Dst.bIN = 82291469873 := by decide_cbv
  simp only [tbl, hB, if_neg (by decide : nm "increment_nonce" ≠ nm "encode_receipt"), if_neg (by decide : nm "increment_nonce" ≠ nm "recover_sender_with_chain_id"), if_neg (by decide : nm "increment_nonce" ≠ nm "encode_transaction"), if_neg (by decide : nm "increment_nonce" ≠ nm "check_transaction"), if_neg (by decide : nm "increment_nonce" ≠ nm "validate_transaction"), if_neg (by decide : nm "increment_nonce" ≠ nm "calculate_blob_gas_price"), eq_self, ite_true, hval]

theorem tblVal_keccak256 : tbl (nm "keccak256") = 50844883090 := by
  have h1 : (Shards.finalState.1.lookup (nm "keccak256")).isSome = true := List.all_eq_true.mp all_shards_isSome (nm "keccak256") (by decide)
  obtain ⟨B, hB⟩ := Option.isSome_iff_exists.mp h1
  have hval : InitECandidate.Solver.Tight.KeccakFast.bKeccakFast = 50844883090 := by decide_cbv
  simp only [tbl, hB, if_neg (by decide : nm "keccak256" ≠ nm "encode_receipt"), if_neg (by decide : nm "keccak256" ≠ nm "recover_sender_with_chain_id"), if_neg (by decide : nm "keccak256" ≠ nm "encode_transaction"), if_neg (by decide : nm "keccak256" ≠ nm "check_transaction"), if_neg (by decide : nm "keccak256" ≠ nm "validate_transaction"), if_neg (by decide : nm "keccak256" ≠ nm "calculate_blob_gas_price"), if_neg (by decide : nm "keccak256" ≠ nm "increment_nonce"), if_neg (by decide : nm "keccak256" ≠ nm "set_account_balance"), if_neg (by decide : nm "keccak256" ≠ nm "create_ether"), if_neg (by decide : nm "keccak256" ≠ nm "get_account"), eq_self, ite_true, hval]

theorem tblVal_lst_new : tbl (nm "lst_new") = 6 := by
  have h1 : (Shards.finalState.1.lookup (nm "lst_new")).isSome = true := List.all_eq_true.mp all_shards_isSome (nm "lst_new") (by decide)
  obtain ⟨B, hB⟩ := Option.isSome_iff_exists.mp h1
  have h2 : InitECandidate.Solver.Walk.hFind23 (nm "lst_new") = some 6 := beq_iff_eq.mp (List.all_eq_true.mp all_hFind23 (nm "lst_new", 6) (by decide))
  simp only [tbl, hB, if_neg (by decide : nm "lst_new" ≠ nm "encode_receipt"), if_neg (by decide : nm "lst_new" ≠ nm "recover_sender_with_chain_id"), if_neg (by decide : nm "lst_new" ≠ nm "encode_transaction"), if_neg (by decide : nm "lst_new" ≠ nm "check_transaction"), if_neg (by decide : nm "lst_new" ≠ nm "validate_transaction"), if_neg (by decide : nm "lst_new" ≠ nm "calculate_blob_gas_price"), if_neg (by decide : nm "lst_new" ≠ nm "increment_nonce"), if_neg (by decide : nm "lst_new" ≠ nm "set_account_balance"), if_neg (by decide : nm "lst_new" ≠ nm "create_ether"), if_neg (by decide : nm "lst_new" ≠ nm "get_account"), if_neg (by decide : nm "lst_new" ≠ nm "keccak256"), if_neg (by decide : nm "lst_new" ≠ nm "compute_contract_address"), if_neg (by decide : nm "lst_new" ≠ nm "udiv_small5"), h2]

theorem tblVal_lst_push : tbl (nm "lst_push") = 9663676433 := by
  have h1 : (Shards.finalState.1.lookup (nm "lst_push")).isSome = true := List.all_eq_true.mp all_shards_isSome (nm "lst_push") (by decide)
  obtain ⟨B, hB⟩ := Option.isSome_iff_exists.mp h1
  have h2 : InitECandidate.Solver.Walk.hFind23 (nm "lst_push") = some 9663676433 := beq_iff_eq.mp (List.all_eq_true.mp all_hFind23 (nm "lst_push", 9663676433) (by decide))
  simp only [tbl, hB, if_neg (by decide : nm "lst_push" ≠ nm "encode_receipt"), if_neg (by decide : nm "lst_push" ≠ nm "recover_sender_with_chain_id"), if_neg (by decide : nm "lst_push" ≠ nm "encode_transaction"), if_neg (by decide : nm "lst_push" ≠ nm "check_transaction"), if_neg (by decide : nm "lst_push" ≠ nm "validate_transaction"), if_neg (by decide : nm "lst_push" ≠ nm "calculate_blob_gas_price"), if_neg (by decide : nm "lst_push" ≠ nm "increment_nonce"), if_neg (by decide : nm "lst_push" ≠ nm "set_account_balance"), if_neg (by decide : nm "lst_push" ≠ nm "create_ether"), if_neg (by decide : nm "lst_push" ≠ nm "get_account"), if_neg (by decide : nm "lst_push" ≠ nm "keccak256"), if_neg (by decide : nm "lst_push" ≠ nm "compute_contract_address"), if_neg (by decide : nm "lst_push" ≠ nm "udiv_small5"), h2]

theorem tblVal_max : tbl (nm "max") = 0 := by
  have h1 : (Shards.finalState.1.lookup (nm "max")).isSome = true := List.all_eq_true.mp all_shards_isSome (nm "max") (by decide)
  obtain ⟨B, hB⟩ := Option.isSome_iff_exists.mp h1
  have h2 : InitECandidate.Solver.Walk.hFind23 (nm "max") = some 0 := beq_iff_eq.mp (List.all_eq_true.mp all_hFind23 (nm "max", 0) (by decide))
  simp only [tbl, hB, if_neg (by decide : nm "max" ≠ nm "encode_receipt"), if_neg (by decide : nm "max" ≠ nm "recover_sender_with_chain_id"), if_neg (by decide : nm "max" ≠ nm "encode_transaction"), if_neg (by decide : nm "max" ≠ nm "check_transaction"), if_neg (by decide : nm "max" ≠ nm "validate_transaction"), if_neg (by decide : nm "max" ≠ nm "calculate_blob_gas_price"), if_neg (by decide : nm "max" ≠ nm "increment_nonce"), if_neg (by decide : nm "max" ≠ nm "set_account_balance"), if_neg (by decide : nm "max" ≠ nm "create_ether"), if_neg (by decide : nm "max" ≠ nm "get_account"), if_neg (by decide : nm "max" ≠ nm "keccak256"), if_neg (by decide : nm "max" ≠ nm "compute_contract_address"), if_neg (by decide : nm "max" ≠ nm "udiv_small5"), h2]

theorem tblVal_memcpy : tbl (nm "memcpy") = 9663676429 := by
  have h1 : (Shards.finalState.1.lookup (nm "memcpy")).isSome = true := List.all_eq_true.mp all_shards_isSome (nm "memcpy") (by decide)
  obtain ⟨B, hB⟩ := Option.isSome_iff_exists.mp h1
  have h2 : InitECandidate.Solver.Walk.hFind23 (nm "memcpy") = some 9663676429 := beq_iff_eq.mp (List.all_eq_true.mp all_hFind23 (nm "memcpy", 9663676429) (by decide))
  simp only [tbl, hB, if_neg (by decide : nm "memcpy" ≠ nm "encode_receipt"), if_neg (by decide : nm "memcpy" ≠ nm "recover_sender_with_chain_id"), if_neg (by decide : nm "memcpy" ≠ nm "encode_transaction"), if_neg (by decide : nm "memcpy" ≠ nm "check_transaction"), if_neg (by decide : nm "memcpy" ≠ nm "validate_transaction"), if_neg (by decide : nm "memcpy" ≠ nm "calculate_blob_gas_price"), if_neg (by decide : nm "memcpy" ≠ nm "increment_nonce"), if_neg (by decide : nm "memcpy" ≠ nm "set_account_balance"), if_neg (by decide : nm "memcpy" ≠ nm "create_ether"), if_neg (by decide : nm "memcpy" ≠ nm "get_account"), if_neg (by decide : nm "memcpy" ≠ nm "keccak256"), if_neg (by decide : nm "memcpy" ≠ nm "compute_contract_address"), if_neg (by decide : nm "memcpy" ≠ nm "udiv_small5"), h2]

theorem tblVal_min : tbl (nm "min") = 0 := by
  have h1 : (Shards.finalState.1.lookup (nm "min")).isSome = true := List.all_eq_true.mp all_shards_isSome (nm "min") (by decide)
  obtain ⟨B, hB⟩ := Option.isSome_iff_exists.mp h1
  have h2 : InitECandidate.Solver.Walk.hFind23 (nm "min") = some 0 := beq_iff_eq.mp (List.all_eq_true.mp all_hFind23 (nm "min", 0) (by decide))
  simp only [tbl, hB, if_neg (by decide : nm "min" ≠ nm "encode_receipt"), if_neg (by decide : nm "min" ≠ nm "recover_sender_with_chain_id"), if_neg (by decide : nm "min" ≠ nm "encode_transaction"), if_neg (by decide : nm "min" ≠ nm "check_transaction"), if_neg (by decide : nm "min" ≠ nm "validate_transaction"), if_neg (by decide : nm "min" ≠ nm "calculate_blob_gas_price"), if_neg (by decide : nm "min" ≠ nm "increment_nonce"), if_neg (by decide : nm "min" ≠ nm "set_account_balance"), if_neg (by decide : nm "min" ≠ nm "create_ether"), if_neg (by decide : nm "min" ≠ nm "get_account"), if_neg (by decide : nm "min" ≠ nm "keccak256"), if_neg (by decide : nm "min" ≠ nm "compute_contract_address"), if_neg (by decide : nm "min" ≠ nm "udiv_small5"), h2]

theorem tblVal_msg_new : tbl (nm "msg_new") = 9663676433 := by
  have h1 : (Shards.finalState.1.lookup (nm "msg_new")).isSome = true := List.all_eq_true.mp all_shards_isSome (nm "msg_new") (by decide)
  obtain ⟨B, hB⟩ := Option.isSome_iff_exists.mp h1
  have h2 : InitECandidate.Solver.Walk.hFind23 (nm "msg_new") = some 9663676433 := beq_iff_eq.mp (List.all_eq_true.mp all_hFind23 (nm "msg_new", 9663676433) (by decide))
  simp only [tbl, hB, if_neg (by decide : nm "msg_new" ≠ nm "encode_receipt"), if_neg (by decide : nm "msg_new" ≠ nm "recover_sender_with_chain_id"), if_neg (by decide : nm "msg_new" ≠ nm "encode_transaction"), if_neg (by decide : nm "msg_new" ≠ nm "check_transaction"), if_neg (by decide : nm "msg_new" ≠ nm "validate_transaction"), if_neg (by decide : nm "msg_new" ≠ nm "calculate_blob_gas_price"), if_neg (by decide : nm "msg_new" ≠ nm "increment_nonce"), if_neg (by decide : nm "msg_new" ≠ nm "set_account_balance"), if_neg (by decide : nm "msg_new" ≠ nm "create_ether"), if_neg (by decide : nm "msg_new" ≠ nm "get_account"), if_neg (by decide : nm "msg_new" ≠ nm "keccak256"), if_neg (by decide : nm "msg_new" ≠ nm "compute_contract_address"), if_neg (by decide : nm "msg_new" ≠ nm "udiv_small5"), h2]

theorem tblVal_process_message_call : tbl (nm "process_message_call") = 7897718439150046439 := by
  rw [tbl_pmc, bPmc_eq]; rfl

theorem tblVal_recover_sender_with_chain_id : tbl (nm "recover_sender_with_chain_id") = 385602695682329 := by
  have h1 : (Shards.finalState.1.lookup (nm "recover_sender_with_chain_id")).isSome = true := List.all_eq_true.mp all_shards_isSome (nm "recover_sender_with_chain_id") (by decide)
  obtain ⟨B, hB⟩ := Option.isSome_iff_exists.mp h1
  have hval : InitECandidate.Solver.Tight2.recoverSenderFastPrice = 385602695682329 := by decide_cbv
  simp only [tbl, hB, if_neg (by decide : nm "recover_sender_with_chain_id" ≠ nm "encode_receipt"), eq_self, ite_true, hval]

theorem tblVal_scratch_release : tbl (nm "scratch_release") = 0 := by
  have h1 : (Shards.finalState.1.lookup (nm "scratch_release")).isSome = true := List.all_eq_true.mp all_shards_isSome (nm "scratch_release") (by decide)
  obtain ⟨B, hB⟩ := Option.isSome_iff_exists.mp h1
  have h2 : InitECandidate.Solver.Walk.hFind23 (nm "scratch_release") = some 0 := beq_iff_eq.mp (List.all_eq_true.mp all_hFind23 (nm "scratch_release", 0) (by decide))
  simp only [tbl, hB, if_neg (by decide : nm "scratch_release" ≠ nm "encode_receipt"), if_neg (by decide : nm "scratch_release" ≠ nm "recover_sender_with_chain_id"), if_neg (by decide : nm "scratch_release" ≠ nm "encode_transaction"), if_neg (by decide : nm "scratch_release" ≠ nm "check_transaction"), if_neg (by decide : nm "scratch_release" ≠ nm "validate_transaction"), if_neg (by decide : nm "scratch_release" ≠ nm "calculate_blob_gas_price"), if_neg (by decide : nm "scratch_release" ≠ nm "increment_nonce"), if_neg (by decide : nm "scratch_release" ≠ nm "set_account_balance"), if_neg (by decide : nm "scratch_release" ≠ nm "create_ether"), if_neg (by decide : nm "scratch_release" ≠ nm "get_account"), if_neg (by decide : nm "scratch_release" ≠ nm "keccak256"), if_neg (by decide : nm "scratch_release" ≠ nm "compute_contract_address"), if_neg (by decide : nm "scratch_release" ≠ nm "udiv_small5"), h2]

theorem tblVal_set_account_balance : tbl (nm "set_account_balance") = 82291469873 := by
  have h1 : (Shards.finalState.1.lookup (nm "set_account_balance")).isSome = true := List.all_eq_true.mp all_shards_isSome (nm "set_account_balance") (by decide)
  obtain ⟨B, hB⟩ := Option.isSome_iff_exists.mp h1
  have hval : InitECandidate.Solver.Dst.bSAB = 82291469873 := by decide_cbv
  simp only [tbl, hB, if_neg (by decide : nm "set_account_balance" ≠ nm "encode_receipt"), if_neg (by decide : nm "set_account_balance" ≠ nm "recover_sender_with_chain_id"), if_neg (by decide : nm "set_account_balance" ≠ nm "encode_transaction"), if_neg (by decide : nm "set_account_balance" ≠ nm "check_transaction"), if_neg (by decide : nm "set_account_balance" ≠ nm "validate_transaction"), if_neg (by decide : nm "set_account_balance" ≠ nm "calculate_blob_gas_price"), if_neg (by decide : nm "set_account_balance" ≠ nm "increment_nonce"), eq_self, ite_true, hval]

theorem tblVal_state_fresh_tx : tbl (nm "state_fresh_tx") = 107 := by
  have h1 : (Shards.finalState.1.lookup (nm "state_fresh_tx")).isSome = true := List.all_eq_true.mp all_shards_isSome (nm "state_fresh_tx") (by decide)
  obtain ⟨B, hB⟩ := Option.isSome_iff_exists.mp h1
  have h2 : InitECandidate.Solver.Walk.hFind23 (nm "state_fresh_tx") = some 107 := beq_iff_eq.mp (List.all_eq_true.mp all_hFind23 (nm "state_fresh_tx", 107) (by decide))
  simp only [tbl, hB, if_neg (by decide : nm "state_fresh_tx" ≠ nm "encode_receipt"), if_neg (by decide : nm "state_fresh_tx" ≠ nm "recover_sender_with_chain_id"), if_neg (by decide : nm "state_fresh_tx" ≠ nm "encode_transaction"), if_neg (by decide : nm "state_fresh_tx" ≠ nm "check_transaction"), if_neg (by decide : nm "state_fresh_tx" ≠ nm "validate_transaction"), if_neg (by decide : nm "state_fresh_tx" ≠ nm "calculate_blob_gas_price"), if_neg (by decide : nm "state_fresh_tx" ≠ nm "increment_nonce"), if_neg (by decide : nm "state_fresh_tx" ≠ nm "set_account_balance"), if_neg (by decide : nm "state_fresh_tx" ≠ nm "create_ether"), if_neg (by decide : nm "state_fresh_tx" ≠ nm "get_account"), if_neg (by decide : nm "state_fresh_tx" ≠ nm "keccak256"), if_neg (by decide : nm "state_fresh_tx" ≠ nm "compute_contract_address"), if_neg (by decide : nm "state_fresh_tx" ≠ nm "udiv_small5"), h2]

theorem tblVal_te_new : tbl (nm "te_new") = 9663676433 := by
  have h1 : (Shards.finalState.1.lookup (nm "te_new")).isSome = true := List.all_eq_true.mp all_shards_isSome (nm "te_new") (by decide)
  obtain ⟨B, hB⟩ := Option.isSome_iff_exists.mp h1
  have h2 : InitECandidate.Solver.Walk.hFind23 (nm "te_new") = some 9663676433 := beq_iff_eq.mp (List.all_eq_true.mp all_hFind23 (nm "te_new", 9663676433) (by decide))
  simp only [tbl, hB, if_neg (by decide : nm "te_new" ≠ nm "encode_receipt"), if_neg (by decide : nm "te_new" ≠ nm "recover_sender_with_chain_id"), if_neg (by decide : nm "te_new" ≠ nm "encode_transaction"), if_neg (by decide : nm "te_new" ≠ nm "check_transaction"), if_neg (by decide : nm "te_new" ≠ nm "validate_transaction"), if_neg (by decide : nm "te_new" ≠ nm "calculate_blob_gas_price"), if_neg (by decide : nm "te_new" ≠ nm "increment_nonce"), if_neg (by decide : nm "te_new" ≠ nm "set_account_balance"), if_neg (by decide : nm "te_new" ≠ nm "create_ether"), if_neg (by decide : nm "te_new" ≠ nm "get_account"), if_neg (by decide : nm "te_new" ≠ nm "keccak256"), if_neg (by decide : nm "te_new" ≠ nm "compute_contract_address"), if_neg (by decide : nm "te_new" ≠ nm "udiv_small5"), h2]

theorem tblVal_tx_chain_id : tbl (nm "tx_chain_id") = 4 := by
  have h1 : (Shards.finalState.1.lookup (nm "tx_chain_id")).isSome = true := List.all_eq_true.mp all_shards_isSome (nm "tx_chain_id") (by decide)
  obtain ⟨B, hB⟩ := Option.isSome_iff_exists.mp h1
  have h2 : InitECandidate.Solver.Walk.hFind23 (nm "tx_chain_id") = some 4 := beq_iff_eq.mp (List.all_eq_true.mp all_hFind23 (nm "tx_chain_id", 4) (by decide))
  simp only [tbl, hB, if_neg (by decide : nm "tx_chain_id" ≠ nm "encode_receipt"), if_neg (by decide : nm "tx_chain_id" ≠ nm "recover_sender_with_chain_id"), if_neg (by decide : nm "tx_chain_id" ≠ nm "encode_transaction"), if_neg (by decide : nm "tx_chain_id" ≠ nm "check_transaction"), if_neg (by decide : nm "tx_chain_id" ≠ nm "validate_transaction"), if_neg (by decide : nm "tx_chain_id" ≠ nm "calculate_blob_gas_price"), if_neg (by decide : nm "tx_chain_id" ≠ nm "increment_nonce"), if_neg (by decide : nm "tx_chain_id" ≠ nm "set_account_balance"), if_neg (by decide : nm "tx_chain_id" ≠ nm "create_ether"), if_neg (by decide : nm "tx_chain_id" ≠ nm "get_account"), if_neg (by decide : nm "tx_chain_id" ≠ nm "keccak256"), if_neg (by decide : nm "tx_chain_id" ≠ nm "compute_contract_address"), if_neg (by decide : nm "tx_chain_id" ≠ nm "udiv_small5"), h2]

theorem tblVal_tx_has_access_list : tbl (nm "tx_has_access_list") = 0 := by
  have h1 : (Shards.finalState.1.lookup (nm "tx_has_access_list")).isSome = true := List.all_eq_true.mp all_shards_isSome (nm "tx_has_access_list") (by decide)
  obtain ⟨B, hB⟩ := Option.isSome_iff_exists.mp h1
  have h2 : InitECandidate.Solver.Walk.hFind23 (nm "tx_has_access_list") = some 0 := beq_iff_eq.mp (List.all_eq_true.mp all_hFind23 (nm "tx_has_access_list", 0) (by decide))
  simp only [tbl, hB, if_neg (by decide : nm "tx_has_access_list" ≠ nm "encode_receipt"), if_neg (by decide : nm "tx_has_access_list" ≠ nm "recover_sender_with_chain_id"), if_neg (by decide : nm "tx_has_access_list" ≠ nm "encode_transaction"), if_neg (by decide : nm "tx_has_access_list" ≠ nm "check_transaction"), if_neg (by decide : nm "tx_has_access_list" ≠ nm "validate_transaction"), if_neg (by decide : nm "tx_has_access_list" ≠ nm "calculate_blob_gas_price"), if_neg (by decide : nm "tx_has_access_list" ≠ nm "increment_nonce"), if_neg (by decide : nm "tx_has_access_list" ≠ nm "set_account_balance"), if_neg (by decide : nm "tx_has_access_list" ≠ nm "create_ether"), if_neg (by decide : nm "tx_has_access_list" ≠ nm "get_account"), if_neg (by decide : nm "tx_has_access_list" ≠ nm "keccak256"), if_neg (by decide : nm "tx_has_access_list" ≠ nm "compute_contract_address"), if_neg (by decide : nm "tx_has_access_list" ≠ nm "udiv_small5"), h2]

theorem tblVal_tx_is_blob : tbl (nm "tx_is_blob") = 0 := by
  have h1 : (Shards.finalState.1.lookup (nm "tx_is_blob")).isSome = true := List.all_eq_true.mp all_shards_isSome (nm "tx_is_blob") (by decide)
  obtain ⟨B, hB⟩ := Option.isSome_iff_exists.mp h1
  have h2 : InitECandidate.Solver.Walk.hFind23 (nm "tx_is_blob") = some 0 := beq_iff_eq.mp (List.all_eq_true.mp all_hFind23 (nm "tx_is_blob", 0) (by decide))
  simp only [tbl, hB, if_neg (by decide : nm "tx_is_blob" ≠ nm "encode_receipt"), if_neg (by decide : nm "tx_is_blob" ≠ nm "recover_sender_with_chain_id"), if_neg (by decide : nm "tx_is_blob" ≠ nm "encode_transaction"), if_neg (by decide : nm "tx_is_blob" ≠ nm "check_transaction"), if_neg (by decide : nm "tx_is_blob" ≠ nm "validate_transaction"), if_neg (by decide : nm "tx_is_blob" ≠ nm "calculate_blob_gas_price"), if_neg (by decide : nm "tx_is_blob" ≠ nm "increment_nonce"), if_neg (by decide : nm "tx_is_blob" ≠ nm "set_account_balance"), if_neg (by decide : nm "tx_is_blob" ≠ nm "create_ether"), if_neg (by decide : nm "tx_is_blob" ≠ nm "get_account"), if_neg (by decide : nm "tx_is_blob" ≠ nm "keccak256"), if_neg (by decide : nm "tx_is_blob" ≠ nm "compute_contract_address"), if_neg (by decide : nm "tx_is_blob" ≠ nm "udiv_small5"), h2]

theorem tblVal_tx_is_setcode : tbl (nm "tx_is_setcode") = 0 := by
  have h1 : (Shards.finalState.1.lookup (nm "tx_is_setcode")).isSome = true := List.all_eq_true.mp all_shards_isSome (nm "tx_is_setcode") (by decide)
  obtain ⟨B, hB⟩ := Option.isSome_iff_exists.mp h1
  have h2 : InitECandidate.Solver.Walk.hFind23 (nm "tx_is_setcode") = some 0 := beq_iff_eq.mp (List.all_eq_true.mp all_hFind23 (nm "tx_is_setcode", 0) (by decide))
  simp only [tbl, hB, if_neg (by decide : nm "tx_is_setcode" ≠ nm "encode_receipt"), if_neg (by decide : nm "tx_is_setcode" ≠ nm "recover_sender_with_chain_id"), if_neg (by decide : nm "tx_is_setcode" ≠ nm "encode_transaction"), if_neg (by decide : nm "tx_is_setcode" ≠ nm "check_transaction"), if_neg (by decide : nm "tx_is_setcode" ≠ nm "validate_transaction"), if_neg (by decide : nm "tx_is_setcode" ≠ nm "calculate_blob_gas_price"), if_neg (by decide : nm "tx_is_setcode" ≠ nm "increment_nonce"), if_neg (by decide : nm "tx_is_setcode" ≠ nm "set_account_balance"), if_neg (by decide : nm "tx_is_setcode" ≠ nm "create_ether"), if_neg (by decide : nm "tx_is_setcode" ≠ nm "get_account"), if_neg (by decide : nm "tx_is_setcode" ≠ nm "keccak256"), if_neg (by decide : nm "tx_is_setcode" ≠ nm "compute_contract_address"), if_neg (by decide : nm "tx_is_setcode" ≠ nm "udiv_small5"), h2]

theorem tblVal_u256_sub : tbl (nm "u256_sub") = 0 := by
  have h1 : (Shards.finalState.1.lookup (nm "u256_sub")).isSome = true := List.all_eq_true.mp all_shards_isSome (nm "u256_sub") (by decide)
  obtain ⟨B, hB⟩ := Option.isSome_iff_exists.mp h1
  have h2 : InitECandidate.Solver.Walk.hFind23 (nm "u256_sub") = some 0 := beq_iff_eq.mp (List.all_eq_true.mp all_hFind23 (nm "u256_sub", 0) (by decide))
  simp only [tbl, hB, if_neg (by decide : nm "u256_sub" ≠ nm "encode_receipt"), if_neg (by decide : nm "u256_sub" ≠ nm "recover_sender_with_chain_id"), if_neg (by decide : nm "u256_sub" ≠ nm "encode_transaction"), if_neg (by decide : nm "u256_sub" ≠ nm "check_transaction"), if_neg (by decide : nm "u256_sub" ≠ nm "validate_transaction"), if_neg (by decide : nm "u256_sub" ≠ nm "calculate_blob_gas_price"), if_neg (by decide : nm "u256_sub" ≠ nm "increment_nonce"), if_neg (by decide : nm "u256_sub" ≠ nm "set_account_balance"), if_neg (by decide : nm "u256_sub" ≠ nm "create_ether"), if_neg (by decide : nm "u256_sub" ≠ nm "get_account"), if_neg (by decide : nm "u256_sub" ≠ nm "keccak256"), if_neg (by decide : nm "u256_sub" ≠ nm "compute_contract_address"), if_neg (by decide : nm "u256_sub" ≠ nm "udiv_small5"), h2]

theorem tblVal_udiv_small5 : tbl (nm "udiv_small5") = 68 := by
  have h1 : (Shards.finalState.1.lookup (nm "udiv_small5")).isSome = true := List.all_eq_true.mp all_shards_isSome (nm "udiv_small5") (by decide)
  obtain ⟨B, hB⟩ := Option.isSome_iff_exists.mp h1
  have hval : InitECandidate.Solver.Tight2.udivSmall5PriceFast = 68 := by decide_cbv
  simp only [tbl, hB, if_neg (by decide : nm "udiv_small5" ≠ nm "encode_receipt"), if_neg (by decide : nm "udiv_small5" ≠ nm "recover_sender_with_chain_id"), if_neg (by decide : nm "udiv_small5" ≠ nm "encode_transaction"), if_neg (by decide : nm "udiv_small5" ≠ nm "check_transaction"), if_neg (by decide : nm "udiv_small5" ≠ nm "validate_transaction"), if_neg (by decide : nm "udiv_small5" ≠ nm "calculate_blob_gas_price"), if_neg (by decide : nm "udiv_small5" ≠ nm "increment_nonce"), if_neg (by decide : nm "udiv_small5" ≠ nm "set_account_balance"), if_neg (by decide : nm "udiv_small5" ≠ nm "create_ether"), if_neg (by decide : nm "udiv_small5" ≠ nm "get_account"), if_neg (by decide : nm "udiv_small5" ≠ nm "keccak256"), if_neg (by decide : nm "udiv_small5" ≠ nm "compute_contract_address"), eq_self, ite_true, hval]

theorem tblVal_validate_transaction : tbl (nm "validate_transaction") = 45455070578 := by
  have h1 : (Shards.finalState.1.lookup (nm "validate_transaction")).isSome = true := List.all_eq_true.mp all_shards_isSome (nm "validate_transaction") (by decide)
  obtain ⟨B, hB⟩ := Option.isSome_iff_exists.mp h1
  have hval : InitECandidate.Solver.M6.PtCFast2.bValTxFast = 45455070578 := by decide_cbv
  simp only [tbl, hB, if_neg (by decide : nm "validate_transaction" ≠ nm "encode_receipt"), if_neg (by decide : nm "validate_transaction" ≠ nm "recover_sender_with_chain_id"), if_neg (by decide : nm "validate_transaction" ≠ nm "encode_transaction"), if_neg (by decide : nm "validate_transaction" ≠ nm "check_transaction"), eq_self, ite_true, hval]

theorem cbk_225 : cbd ptS225 = 0 := by
  unfold ptS225
  try simp only [callD, cbd]
  try decide_cbv

theorem cbk_224 : cbd ptS224 = 0 := by
  unfold ptS224
  try simp only [callD, cbd]
  try decide_cbv

theorem cbk_223 : cbd ptS223 = 18 := by
  unfold ptS223
  try simp only [callD, cbd, tblVal_fee_mul, cbk_224]
  try decide_cbv

theorem cbk_222 : cbd ptS222 = 2115460371850646 := by
  unfold ptS222
  try simp only [callD, cbd, tblVal_calculate_blob_gas_price, cbk_223]
  try decide_cbv

theorem cbk_221 : cbd ptS221 = 0 := by
  unfold ptS221
  try simp only [callD, cbd]
  try decide_cbv

theorem cbk_220 : cbd ptS220 = 0 := by
  unfold ptS220
  try simp only [callD, cbd]
  try decide_cbv

theorem cbk_219 : cbd ptS219 = 0 := by
  unfold ptS219
  try simp only [callD, cbd, cbk_220, cbk_221]
  try decide_cbv

theorem cbk_218 : cbd ptS218 = 0 := by
  unfold ptS218
  try simp only [callD, cbd, cbk_219]
  try decide_cbv

theorem cbk_217 : cbd ptS217 = 9663676430 := by
  unfold ptS217
  try simp only [callD, cbd, tblVal_memcpy]
  try decide_cbv

theorem cbk_216 : cbd ptS216 = 0 := by
  unfold ptS216
  try simp only [callD, cbd]
  try decide_cbv

theorem cbk_215 : cbd ptS215 = 9663676430 := by
  unfold ptS215
  try simp only [callD, cbd, tblVal_memcpy]
  try decide_cbv

theorem cbk_214 : cbd ptS214 = 9663676430 := by
  unfold ptS214
  try simp only [callD, cbd, cbk_216, cbk_217]
  try decide_cbv

end InitECandidate.Solver.MemSafe.PtC
