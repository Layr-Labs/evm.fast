import InitECandidate.Solver.MemSafe.PtC.PmcLit
import InitECandidate.Solver.MemSafe.PtC.ShardsSome
import InitECandidate.Solver.MemSafe.PtC.HFind23Lit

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

theorem cf_skip : (Wg.costFin .skip).getD 0 = 0 := by simp only [Wg.costFin, costA, Option.getD]
theorem cf_store (a v : ExpHOL 64) : (Wg.costFin (.store a v)).getD 0 = 0 := by simp only [Wg.costFin, costA, Option.getD]
theorem cf_assign_l (x : MlS) (e : ExpHOL 64) : (Wg.costFin (.assign .local x e)).getD 0 = 0 := by simp only [Wg.costFin, costA, Option.getD]
theorem cf_assign_g (x : MlS) (e : ExpHOL 64) : (Wg.costFin (.assign .global x e)).getD 0 = 0 := by simp only [Wg.costFin, costA, Option.getD]
theorem cf_return (e : ExpHOL 64) : (Wg.costFin (.return e)).getD 0 = 0 := by simp only [Wg.costFin, costA, Option.getD]
theorem cf_raise (e : MlS) (v : ExpHOL 64) : (Wg.costFin (.raise e v)).getD 0 = 0 := by simp only [Wg.costFin, costA, Option.getD]

theorem tbl_of_hFind23 {f : MlS} {v : Nat}
    (h1 : (Shards.finalState.1.lookup f).isSome = true)
    (n1 : f ≠ nm "encode_receipt") (n2 : f ≠ nm "recover_sender_with_chain_id")
    (n3 : f ≠ nm "encode_transaction") (n4 : f ≠ nm "check_transaction")
    (n5 : f ≠ nm "validate_transaction") (n6 : f ≠ nm "calculate_blob_gas_price")
    (n7 : f ≠ nm "increment_nonce") (n8 : f ≠ nm "set_account_balance")
    (n9 : f ≠ nm "create_ether") (n10 : f ≠ nm "get_account")
    (n11 : f ≠ nm "keccak256") (n12 : f ≠ nm "compute_contract_address")
    (n13 : f ≠ nm "udiv_small5")
    (h2 : InitECandidate.Solver.Walk.hFind23 f = some v) : tbl f = v := by
  obtain ⟨B, hB⟩ := Option.isSome_iff_exists.mp h1
  rw [tbl.eq_def, hB]; dsimp only
  rw [if_neg n1, if_neg n2, if_neg n3, if_neg n4, if_neg n5, if_neg n6,
      if_neg n7, if_neg n8, if_neg n9, if_neg n10, if_neg n11, if_neg n12, if_neg n13, h2]

theorem tblVal_alloc : tbl (nm "alloc") = 2 :=
  tbl_of_hFind23 (List.all_eq_true.mp all_shards_isSome (nm "alloc") (by decide))
    (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
    (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
    (beq_iff_eq.mp (List.all_eq_true.mp all_hFind23 (nm "alloc", 2) (by decide)))

theorem tblVal_calculate_blob_gas_price : tbl (nm "calculate_blob_gas_price") = 2115460371850627 := by
  have h1 : (Shards.finalState.1.lookup (nm "calculate_blob_gas_price")).isSome = true := List.all_eq_true.mp all_shards_isSome (nm "calculate_blob_gas_price") (by decide)
  obtain ⟨B, hB⟩ := Option.isSome_iff_exists.mp h1
  have hval : InitECandidate.Solver.Divm.BlobFast.bCalcBlobFast = 2115460371850627 := by decide +kernel
  rw [tbl.eq_def, hB]; dsimp only; rw [if_neg (by decide : nm "calculate_blob_gas_price" ≠ nm "encode_receipt"), if_neg (by decide : nm "calculate_blob_gas_price" ≠ nm "recover_sender_with_chain_id"), if_neg (by decide : nm "calculate_blob_gas_price" ≠ nm "encode_transaction"), if_neg (by decide : nm "calculate_blob_gas_price" ≠ nm "check_transaction"), if_neg (by decide : nm "calculate_blob_gas_price" ≠ nm "validate_transaction"), if_pos rfl]; exact hval

theorem tblVal_calculate_total_blob_gas : tbl (nm "calculate_total_blob_gas") = 0 :=
  tbl_of_hFind23 (List.all_eq_true.mp all_shards_isSome (nm "calculate_total_blob_gas") (by decide))
    (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
    (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
    (beq_iff_eq.mp (List.all_eq_true.mp all_hFind23 (nm "calculate_total_blob_gas", 0) (by decide)))

theorem tblVal_check_transaction : tbl (nm "check_transaction") = 2129259982234229 := by
  have h1 : (Shards.finalState.1.lookup (nm "check_transaction")).isSome = true := List.all_eq_true.mp all_shards_isSome (nm "check_transaction") (by decide)
  obtain ⟨B, hB⟩ := Option.isSome_iff_exists.mp h1
  have hval : InitECandidate.Solver.M6.PtCFast2.bCheckTxFast = 2129259982234229 := by decide +kernel
  rw [tbl.eq_def, hB]; dsimp only; rw [if_neg (by decide : nm "check_transaction" ≠ nm "encode_receipt"), if_neg (by decide : nm "check_transaction" ≠ nm "recover_sender_with_chain_id"), if_neg (by decide : nm "check_transaction" ≠ nm "encode_transaction"), if_pos rfl]; exact hval

theorem tblVal_clear_account_preserving_balance : tbl (nm "clear_account_preserving_balance") = 7368219740333352722054609157026 :=
  tbl_of_hFind23 (List.all_eq_true.mp all_shards_isSome (nm "clear_account_preserving_balance") (by decide))
    (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
    (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
    (beq_iff_eq.mp (List.all_eq_true.mp all_hFind23 (nm "clear_account_preserving_balance", 7368219740333352722054609157026) (by decide)))

theorem tblVal_compute_contract_address : tbl (nm "compute_contract_address") = 104531974517 := by
  have h1 : (Shards.finalState.1.lookup (nm "compute_contract_address")).isSome = true := List.all_eq_true.mp all_shards_isSome (nm "compute_contract_address") (by decide)
  obtain ⟨B, hB⟩ := Option.isSome_iff_exists.mp h1
  have hval : InitECandidate.Solver.Tight2.ccaPriceFast = 104531974517 := by decide +kernel
  rw [tbl.eq_def, hB]; dsimp only; rw [if_neg (by decide : nm "compute_contract_address" ≠ nm "encode_receipt"), if_neg (by decide : nm "compute_contract_address" ≠ nm "recover_sender_with_chain_id"), if_neg (by decide : nm "compute_contract_address" ≠ nm "encode_transaction"), if_neg (by decide : nm "compute_contract_address" ≠ nm "check_transaction"), if_neg (by decide : nm "compute_contract_address" ≠ nm "validate_transaction"), if_neg (by decide : nm "compute_contract_address" ≠ nm "calculate_blob_gas_price"), if_neg (by decide : nm "compute_contract_address" ≠ nm "increment_nonce"), if_neg (by decide : nm "compute_contract_address" ≠ nm "set_account_balance"), if_neg (by decide : nm "compute_contract_address" ≠ nm "create_ether"), if_neg (by decide : nm "compute_contract_address" ≠ nm "get_account"), if_neg (by decide : nm "compute_contract_address" ≠ nm "keccak256"), if_pos rfl]

theorem tblVal_create_ether : tbl (nm "create_ether") = 82291469874 := by
  have h1 : (Shards.finalState.1.lookup (nm "create_ether")).isSome = true := List.all_eq_true.mp all_shards_isSome (nm "create_ether") (by decide)
  obtain ⟨B, hB⟩ := Option.isSome_iff_exists.mp h1
  have hval : InitECandidate.Solver.Dst.bCE = 82291469874 := by decide +kernel
  rw [tbl.eq_def, hB]; dsimp only; rw [if_neg (by decide : nm "create_ether" ≠ nm "encode_receipt"), if_neg (by decide : nm "create_ether" ≠ nm "recover_sender_with_chain_id"), if_neg (by decide : nm "create_ether" ≠ nm "encode_transaction"), if_neg (by decide : nm "create_ether" ≠ nm "check_transaction"), if_neg (by decide : nm "create_ether" ≠ nm "validate_transaction"), if_neg (by decide : nm "create_ether" ≠ nm "calculate_blob_gas_price"), if_neg (by decide : nm "create_ether" ≠ nm "increment_nonce"), if_neg (by decide : nm "create_ether" ≠ nm "set_account_balance"), if_pos rfl]; exact hval

theorem tblVal_encode_receipt : tbl (nm "encode_receipt") = 6298269851337557 := by
  have h1 : (Shards.finalState.1.lookup (nm "encode_receipt")).isSome = true := List.all_eq_true.mp all_shards_isSome (nm "encode_receipt") (by decide)
  obtain ⟨B, hB⟩ := Option.isSome_iff_exists.mp h1
  have hval : InitECandidate.Solver.Tight2.rcptPriceFast = 6298269851337557 := by decide +kernel
  rw [tbl.eq_def, hB]; dsimp only; rw [if_pos rfl]; exact hval

theorem tblVal_encode_transaction : tbl (nm "encode_transaction") = 64200458871873 := by
  have h1 : (Shards.finalState.1.lookup (nm "encode_transaction")).isSome = true := List.all_eq_true.mp all_shards_isSome (nm "encode_transaction") (by decide)
  obtain ⟨B, hB⟩ := Option.isSome_iff_exists.mp h1
  have hval : InitECandidate.Solver.Tight2.encodeTxFastPrice = 64200458871873 := by decide +kernel
  rw [tbl.eq_def, hB]; dsimp only; rw [if_neg (by decide : nm "encode_transaction" ≠ nm "encode_receipt"), if_neg (by decide : nm "encode_transaction" ≠ nm "recover_sender_with_chain_id"), if_pos rfl]

theorem tblVal_fee_mul : tbl (nm "fee_mul") = 17 :=
  tbl_of_hFind23 (List.all_eq_true.mp all_shards_isSome (nm "fee_mul") (by decide))
    (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
    (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
    (beq_iff_eq.mp (List.all_eq_true.mp all_hFind23 (nm "fee_mul", 17) (by decide)))

theorem tblVal_frame_mem_release : tbl (nm "frame_mem_release") = 0 :=
  tbl_of_hFind23 (List.all_eq_true.mp all_shards_isSome (nm "frame_mem_release") (by decide))
    (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
    (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
    (beq_iff_eq.mp (List.all_eq_true.mp all_hFind23 (nm "frame_mem_release", 0) (by decide)))

theorem tblVal_get_account : tbl (nm "get_account") = 5209675787941 := by
  have h1 : (Shards.finalState.1.lookup (nm "get_account")).isSome = true := List.all_eq_true.mp all_shards_isSome (nm "get_account") (by decide)
  obtain ⟨B, hB⟩ := Option.isSome_iff_exists.mp h1
  have hval : InitECandidate.Solver.Band3.GetAcctFast.pGetAcct = 5209675787941 := by decide +kernel
  rw [tbl.eq_def, hB]; dsimp only; rw [if_neg (by decide : nm "get_account" ≠ nm "encode_receipt"), if_neg (by decide : nm "get_account" ≠ nm "recover_sender_with_chain_id"), if_neg (by decide : nm "get_account" ≠ nm "encode_transaction"), if_neg (by decide : nm "get_account" ≠ nm "check_transaction"), if_neg (by decide : nm "get_account" ≠ nm "validate_transaction"), if_neg (by decide : nm "get_account" ≠ nm "calculate_blob_gas_price"), if_neg (by decide : nm "get_account" ≠ nm "increment_nonce"), if_neg (by decide : nm "get_account" ≠ nm "set_account_balance"), if_neg (by decide : nm "get_account" ≠ nm "create_ether"), if_pos rfl]

theorem tblVal_htab_new : tbl (nm "htab_new") = 12 :=
  tbl_of_hFind23 (List.all_eq_true.mp all_shards_isSome (nm "htab_new") (by decide))
    (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
    (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
    (beq_iff_eq.mp (List.all_eq_true.mp all_hFind23 (nm "htab_new", 12) (by decide)))

theorem tblVal_htab_set : tbl (nm "htab_set") = 180388626654 :=
  tbl_of_hFind23 (List.all_eq_true.mp all_shards_isSome (nm "htab_set") (by decide))
    (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
    (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
    (beq_iff_eq.mp (List.all_eq_true.mp all_hFind23 (nm "htab_set", 180388626654) (by decide)))

theorem tblVal_incorporate_tx_into_block : tbl (nm "incorporate_tx_into_block") = 1174230720503859995 := by
  rw [tbl_inc]; decide +kernel

theorem tblVal_increment_nonce : tbl (nm "increment_nonce") = 82291469873 := by
  have h1 : (Shards.finalState.1.lookup (nm "increment_nonce")).isSome = true := List.all_eq_true.mp all_shards_isSome (nm "increment_nonce") (by decide)
  obtain ⟨B, hB⟩ := Option.isSome_iff_exists.mp h1
  have hval : InitECandidate.Solver.Dst.bIN = 82291469873 := by decide +kernel
  rw [tbl.eq_def, hB]; dsimp only; rw [if_neg (by decide : nm "increment_nonce" ≠ nm "encode_receipt"), if_neg (by decide : nm "increment_nonce" ≠ nm "recover_sender_with_chain_id"), if_neg (by decide : nm "increment_nonce" ≠ nm "encode_transaction"), if_neg (by decide : nm "increment_nonce" ≠ nm "check_transaction"), if_neg (by decide : nm "increment_nonce" ≠ nm "validate_transaction"), if_neg (by decide : nm "increment_nonce" ≠ nm "calculate_blob_gas_price"), if_pos rfl]; exact hval

theorem tblVal_keccak256 : tbl (nm "keccak256") = 50844883090 := by
  have h1 : (Shards.finalState.1.lookup (nm "keccak256")).isSome = true := List.all_eq_true.mp all_shards_isSome (nm "keccak256") (by decide)
  obtain ⟨B, hB⟩ := Option.isSome_iff_exists.mp h1
  have hval : InitECandidate.Solver.Tight.KeccakFast.bKeccakFast = 50844883090 := InitECandidate.Solver.Tight.KeccakFast.bKeccakFast_val
  rw [tbl.eq_def, hB]; dsimp only; rw [if_neg (by decide : nm "keccak256" ≠ nm "encode_receipt"), if_neg (by decide : nm "keccak256" ≠ nm "recover_sender_with_chain_id"), if_neg (by decide : nm "keccak256" ≠ nm "encode_transaction"), if_neg (by decide : nm "keccak256" ≠ nm "check_transaction"), if_neg (by decide : nm "keccak256" ≠ nm "validate_transaction"), if_neg (by decide : nm "keccak256" ≠ nm "calculate_blob_gas_price"), if_neg (by decide : nm "keccak256" ≠ nm "increment_nonce"), if_neg (by decide : nm "keccak256" ≠ nm "set_account_balance"), if_neg (by decide : nm "keccak256" ≠ nm "create_ether"), if_neg (by decide : nm "keccak256" ≠ nm "get_account"), if_pos rfl]; exact hval

theorem tblVal_lst_new : tbl (nm "lst_new") = 6 :=
  tbl_of_hFind23 (List.all_eq_true.mp all_shards_isSome (nm "lst_new") (by decide))
    (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
    (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
    (beq_iff_eq.mp (List.all_eq_true.mp all_hFind23 (nm "lst_new", 6) (by decide)))

theorem tblVal_lst_push : tbl (nm "lst_push") = 9663676433 :=
  tbl_of_hFind23 (List.all_eq_true.mp all_shards_isSome (nm "lst_push") (by decide))
    (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
    (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
    (beq_iff_eq.mp (List.all_eq_true.mp all_hFind23 (nm "lst_push", 9663676433) (by decide)))

theorem tblVal_max : tbl (nm "max") = 0 :=
  tbl_of_hFind23 (List.all_eq_true.mp all_shards_isSome (nm "max") (by decide))
    (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
    (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
    (beq_iff_eq.mp (List.all_eq_true.mp all_hFind23 (nm "max", 0) (by decide)))

theorem tblVal_memcpy : tbl (nm "memcpy") = 9663676429 :=
  tbl_of_hFind23 (List.all_eq_true.mp all_shards_isSome (nm "memcpy") (by decide))
    (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
    (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
    (beq_iff_eq.mp (List.all_eq_true.mp all_hFind23 (nm "memcpy", 9663676429) (by decide)))

theorem tblVal_min : tbl (nm "min") = 0 :=
  tbl_of_hFind23 (List.all_eq_true.mp all_shards_isSome (nm "min") (by decide))
    (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
    (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
    (beq_iff_eq.mp (List.all_eq_true.mp all_hFind23 (nm "min", 0) (by decide)))

theorem tblVal_msg_new : tbl (nm "msg_new") = 9663676433 :=
  tbl_of_hFind23 (List.all_eq_true.mp all_shards_isSome (nm "msg_new") (by decide))
    (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
    (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
    (beq_iff_eq.mp (List.all_eq_true.mp all_hFind23 (nm "msg_new", 9663676433) (by decide)))

theorem tblVal_process_message_call : tbl (nm "process_message_call") = 1190523389923602051 := by
  rw [tbl_pmc, bPmc_eq]; rfl

theorem tblVal_recover_sender_with_chain_id : tbl (nm "recover_sender_with_chain_id") = 385602695682329 := by
  have h1 : (Shards.finalState.1.lookup (nm "recover_sender_with_chain_id")).isSome = true := List.all_eq_true.mp all_shards_isSome (nm "recover_sender_with_chain_id") (by decide)
  obtain ⟨B, hB⟩ := Option.isSome_iff_exists.mp h1
  have hval : InitECandidate.Solver.Tight2.recoverSenderFastPrice = 385602695682329 := by decide +kernel
  rw [tbl.eq_def, hB]; dsimp only; rw [if_neg (by decide : nm "recover_sender_with_chain_id" ≠ nm "encode_receipt"), if_pos rfl]

theorem tblVal_scratch_release : tbl (nm "scratch_release") = 0 :=
  tbl_of_hFind23 (List.all_eq_true.mp all_shards_isSome (nm "scratch_release") (by decide))
    (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
    (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
    (beq_iff_eq.mp (List.all_eq_true.mp all_hFind23 (nm "scratch_release", 0) (by decide)))

theorem tblVal_set_account_balance : tbl (nm "set_account_balance") = 82291469873 := by
  have h1 : (Shards.finalState.1.lookup (nm "set_account_balance")).isSome = true := List.all_eq_true.mp all_shards_isSome (nm "set_account_balance") (by decide)
  obtain ⟨B, hB⟩ := Option.isSome_iff_exists.mp h1
  have hval : InitECandidate.Solver.Dst.bSAB = 82291469873 := by decide +kernel
  rw [tbl.eq_def, hB]; dsimp only; rw [if_neg (by decide : nm "set_account_balance" ≠ nm "encode_receipt"), if_neg (by decide : nm "set_account_balance" ≠ nm "recover_sender_with_chain_id"), if_neg (by decide : nm "set_account_balance" ≠ nm "encode_transaction"), if_neg (by decide : nm "set_account_balance" ≠ nm "check_transaction"), if_neg (by decide : nm "set_account_balance" ≠ nm "validate_transaction"), if_neg (by decide : nm "set_account_balance" ≠ nm "calculate_blob_gas_price"), if_neg (by decide : nm "set_account_balance" ≠ nm "increment_nonce"), if_pos rfl]; exact hval

theorem tblVal_state_fresh_tx : tbl (nm "state_fresh_tx") = 107 :=
  tbl_of_hFind23 (List.all_eq_true.mp all_shards_isSome (nm "state_fresh_tx") (by decide))
    (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
    (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
    (beq_iff_eq.mp (List.all_eq_true.mp all_hFind23 (nm "state_fresh_tx", 107) (by decide)))

theorem tblVal_te_new : tbl (nm "te_new") = 9663676433 :=
  tbl_of_hFind23 (List.all_eq_true.mp all_shards_isSome (nm "te_new") (by decide))
    (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
    (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
    (beq_iff_eq.mp (List.all_eq_true.mp all_hFind23 (nm "te_new", 9663676433) (by decide)))

theorem tblVal_tx_chain_id : tbl (nm "tx_chain_id") = 4 :=
  tbl_of_hFind23 (List.all_eq_true.mp all_shards_isSome (nm "tx_chain_id") (by decide))
    (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
    (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
    (beq_iff_eq.mp (List.all_eq_true.mp all_hFind23 (nm "tx_chain_id", 4) (by decide)))

theorem tblVal_tx_has_access_list : tbl (nm "tx_has_access_list") = 0 :=
  tbl_of_hFind23 (List.all_eq_true.mp all_shards_isSome (nm "tx_has_access_list") (by decide))
    (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
    (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
    (beq_iff_eq.mp (List.all_eq_true.mp all_hFind23 (nm "tx_has_access_list", 0) (by decide)))

theorem tblVal_tx_is_blob : tbl (nm "tx_is_blob") = 0 :=
  tbl_of_hFind23 (List.all_eq_true.mp all_shards_isSome (nm "tx_is_blob") (by decide))
    (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
    (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
    (beq_iff_eq.mp (List.all_eq_true.mp all_hFind23 (nm "tx_is_blob", 0) (by decide)))

theorem tblVal_tx_is_setcode : tbl (nm "tx_is_setcode") = 0 :=
  tbl_of_hFind23 (List.all_eq_true.mp all_shards_isSome (nm "tx_is_setcode") (by decide))
    (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
    (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
    (beq_iff_eq.mp (List.all_eq_true.mp all_hFind23 (nm "tx_is_setcode", 0) (by decide)))

theorem tblVal_u256_sub : tbl (nm "u256_sub") = 0 :=
  tbl_of_hFind23 (List.all_eq_true.mp all_shards_isSome (nm "u256_sub") (by decide))
    (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
    (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
    (beq_iff_eq.mp (List.all_eq_true.mp all_hFind23 (nm "u256_sub", 0) (by decide)))

theorem tblVal_udiv_small5 : tbl (nm "udiv_small5") = 68 := by
  have h1 : (Shards.finalState.1.lookup (nm "udiv_small5")).isSome = true := List.all_eq_true.mp all_shards_isSome (nm "udiv_small5") (by decide)
  obtain ⟨B, hB⟩ := Option.isSome_iff_exists.mp h1
  have hval : InitECandidate.Solver.Tight2.udivSmall5PriceFast = 68 := by decide +kernel
  rw [tbl.eq_def, hB]; dsimp only; rw [if_neg (by decide : nm "udiv_small5" ≠ nm "encode_receipt"), if_neg (by decide : nm "udiv_small5" ≠ nm "recover_sender_with_chain_id"), if_neg (by decide : nm "udiv_small5" ≠ nm "encode_transaction"), if_neg (by decide : nm "udiv_small5" ≠ nm "check_transaction"), if_neg (by decide : nm "udiv_small5" ≠ nm "validate_transaction"), if_neg (by decide : nm "udiv_small5" ≠ nm "calculate_blob_gas_price"), if_neg (by decide : nm "udiv_small5" ≠ nm "increment_nonce"), if_neg (by decide : nm "udiv_small5" ≠ nm "set_account_balance"), if_neg (by decide : nm "udiv_small5" ≠ nm "create_ether"), if_neg (by decide : nm "udiv_small5" ≠ nm "get_account"), if_neg (by decide : nm "udiv_small5" ≠ nm "keccak256"), if_neg (by decide : nm "udiv_small5" ≠ nm "compute_contract_address"), if_pos rfl]

theorem tblVal_validate_transaction : tbl (nm "validate_transaction") = 45455070578 := by
  have h1 : (Shards.finalState.1.lookup (nm "validate_transaction")).isSome = true := List.all_eq_true.mp all_shards_isSome (nm "validate_transaction") (by decide)
  obtain ⟨B, hB⟩ := Option.isSome_iff_exists.mp h1
  have hval : InitECandidate.Solver.M6.PtCFast2.bValTxFast = 45455070578 := by decide +kernel
  rw [tbl.eq_def, hB]; dsimp only; rw [if_neg (by decide : nm "validate_transaction" ≠ nm "encode_receipt"), if_neg (by decide : nm "validate_transaction" ≠ nm "recover_sender_with_chain_id"), if_neg (by decide : nm "validate_transaction" ≠ nm "encode_transaction"), if_neg (by decide : nm "validate_transaction" ≠ nm "check_transaction"), if_pos rfl]; exact hval

theorem cbk_225 : cbd ptS225 = 0 := by
  rw [ptS225]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise]; try decide

theorem cbk_224 : cbd ptS224 = 0 := by
  rw [ptS224]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise]; try decide

theorem cbk_223 : cbd ptS223 = 18 := by
  rw [ptS223]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise, tblVal_fee_mul, cbk_224]; try decide

theorem cbk_222 : cbd ptS222 = 2115460371850646 := by
  rw [ptS222]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise, tblVal_calculate_blob_gas_price, cbk_223]; try decide

theorem cbk_221 : cbd ptS221 = 0 := by
  rw [ptS221]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise]; try decide

theorem cbk_220 : cbd ptS220 = 0 := by
  rw [ptS220]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise]; try decide

theorem cbk_219 : cbd ptS219 = 0 := by
  rw [ptS219]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise, cbk_220, cbk_221]; try decide

theorem cbk_218 : cbd ptS218 = 0 := by
  rw [ptS218]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise, cbk_219]; try decide

theorem cbk_217 : cbd ptS217 = 9663676430 := by
  rw [ptS217]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise, tblVal_memcpy]; try decide

theorem cbk_216 : cbd ptS216 = 0 := by
  rw [ptS216]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise]; try decide

theorem cbk_215 : cbd ptS215 = 9663676430 := by
  rw [ptS215]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise, tblVal_memcpy]; try decide

theorem cbk_214 : cbd ptS214 = 9663676430 := by
  rw [ptS214]; simp only [callD, cbd, cf_skip, cf_store, cf_assign_l, cf_assign_g, cf_return, cf_raise, cbk_216, cbk_217]; try decide

end InitECandidate.Solver.MemSafe.PtC
