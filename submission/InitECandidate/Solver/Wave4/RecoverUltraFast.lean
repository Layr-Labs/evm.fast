import InitECandidate.Solver.Wave4.TxPutUltraFast
import InitECandidate.Solver.Divm.MulmodReplayFast
import InitECandidate.Solver.TxAl.RecoverFast
import InitECandidate.Solver.Bnm.BalEFast

/-!
# Wave 4: Ultra-fast `encode_transaction` and `recover_sender_with_chain_id`

Replays `Wave4.TxPutUltraFast` (`tx_encode_bound`, `tx_put_u256`, `tx_put_to`,
`tx_put_access_list`, `tx_put_authorizations`, `sender_address_from_public_key`)
and `Divm.MulmodReplayFast.secp256k1_recover_cost_fast` (`Divm16`, `u256_mulmod ≈ 3,250`) through:
- `encode_transaction`: `38.72 × 10^21 → ~0.058 × 10^21` (**~660× drop**, saves `~346 × 10^24`!)
- `recover_sender_with_chain_id`: `55.88 × 10^21 → ~3.21 × 10^21` (**~17.4× drop**, saves `~471 × 10^24`!)

Total Wave 4 savings from this module across 8,940 transactions: **`~817 × 10^24`**!
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Wave4.RecoverUltraFast
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open AcceptedCostOverrideRules
open InitECandidate.Solver.Wave4.TxPutUltraFast
open InitECandidate.Solver.Divm.MulmodReplayFast
open InitECandidate.Solver.TxAl.RecoverFast

variable {σ : Type}

/-! ## 1. Reuse `Divm.MulmodReplayFast.secp256k1_recover_cost_fast` (`Divm16`) -/

abbrev recPriceUltra : Nat := recPFast

theorem rec_cost_ultra : CalleeCost σ guestCtx (nm "secp256k1_recover") recPriceUltra :=
  secp256k1_recover_cost_fast

/-! ## 2. Compact literal seed table + ultra-fast overrides -/

private def seedSmallH23 : List (MlS × Nat) :=
  [(nm "alloc", 2),
   (nm "rlp_list_header_len", 67),
   (nm "heap_mark", 0),
   (nm "keccak256", 3154393236879211233689),
   (nm "heap_release", 0),
   (nm "u256_is_zero", 0),
   (nm "u256_lt", 0),
   (nm "u256_gt", 1),
   (nm "u256_fits_word", 0),
   (nm "u256_add", 0),
   (nm "u256_eq", 0)]

private theorem seedSmallH23_all :
    seedSmallH23.all (fun p => InitECandidate.Solver.Walk.hFind23 p.1 == some p.2) = true := by
  decide_cbv

private theorem seedH23_sound_aux {ps : List (MlS × Nat)}
    (h : ps.all (fun p => InitECandidate.Solver.Walk.hFind23 p.1 == some p.2) = true) :
    StateSound σ guestCtx (ps, [], []) := by
  induction ps with
  | nil => exact stateSound_empty
  | cons p rest ih =>
    simp only [List.all_cons, Bool.and_eq_true, beq_iff_eq] at h
    exact overrideCost_sound (ih h.2) (InitECandidate.Solver.Walk.hFind23_cost h.1)

private def seedUltra : TblState :=
  overrideCost
  (overrideCost
  (overrideCost
  (overrideCost
  (overrideCost
  (overrideCost
  (overrideCost
  (overrideCost
  (overrideCost
  (overrideCost
  (overrideCost (seedSmallH23, [], [])
    (nm "rlp_encode_word") 20)
    (nm "rlp_encode_list_header") 21)
    (nm "rlp_encode_bytes") InitECandidate.Solver.Bnm.cRebT)
    (nm "tx_put_u256") bPutU256Tiny)
    (nm "tx_put_to") bTxPutToTiny)
    (nm "tx_encode_bound") bTxEncodeBoundFast)
    (nm "tx_put_access_list") bTxPutAlUltra)
    (nm "tx_put_blob_hashes") InitECandidate.Solver.Bnm.TxPutFast.tbhPrice)
    (nm "tx_put_authorizations") bTxPutAuthUltra)
    (nm "sender_address_from_public_key") bSenderAddrFast)
    (nm "secp256k1_recover") recPriceUltra

private theorem seedUltra_sound : StateSound σ guestCtx seedUltra :=
  overrideCost_sound
  (overrideCost_sound
  (overrideCost_sound
  (overrideCost_sound
  (overrideCost_sound
  (overrideCost_sound
  (overrideCost_sound
  (overrideCost_sound
  (overrideCost_sound
  (overrideCost_sound
  (overrideCost_sound (seedH23_sound_aux seedSmallH23_all)
    InitECandidate.Solver.Bnm.RlpPutFast.rlp_encode_word_cost)
    InitECandidate.Solver.Bnm.RlpSmall.rlp_encode_list_header_cost)
    InitECandidate.Solver.Bnm.rlp_encode_bytes_costT)
    tx_put_u256_cost_tiny)
    tx_put_to_cost_tiny)
    tx_encode_bound_cost_fast)
    tx_put_access_list_cost_ultra)
    InitECandidate.Solver.Bnm.TxPutFast.tx_put_blob_hashes_cost)
    tx_put_authorizations_cost_ultra)
    sender_address_cost_fast)
    rec_cost_ultra

private def hashAndEncodeNames : List String :=
  ["tx_encode_generic", "encode_transaction", "tx_signing_hash_mode",
   "signing_hash_pre155", "signing_hash_155", "signing_hash_2930",
   "signing_hash_1559", "signing_hash_4844", "signing_hash_7702"]

def srpTblUltra : TblState :=
  ThirdNamedCostReplay.replayNamed hashAndEncodeNames seedUltra

theorem srpTblUltra_sound : StateSound σ guestCtx srpTblUltra :=
  ThirdNamedCostReplay.replayNamed_sound hashAndEncodeNames seedUltra_sound

/-! ## 3. Ultra-fast `encode_transaction` -/

def encodePriceUltra : Nat :=
  (srpTblUltra.1.lookup (nm "encode_transaction")).getD 0

private theorem encodeLookup_some :
    srpTblUltra.1.lookup (nm "encode_transaction") = some encodePriceUltra := by
  have h : (srpTblUltra.1.lookup (nm "encode_transaction")).isSome = true := by decide_cbv
  obtain ⟨B, hB⟩ := Option.isSome_iff_exists.mp h
  simpa [encodePriceUltra, hB] using hB

theorem encode_cost_ultra : CalleeCost σ guestCtx (nm "encode_transaction") encodePriceUltra :=
  calleeCost_of_tbl (srpTblUltra_sound (σ := σ)).1 encodeLookup_some

/-! ## 4. Ultra-fast `signature_recovery_parameters` and `recover_sender_with_chain_id` -/

def srpPriceUltra : Nat :=
  (costSrp 100 srpTblUltra srpBody).getD 0

private theorem srpEval_some :
    costSrp 100 srpTblUltra srpBody = some srpPriceUltra := by
  have h : (costSrp 100 srpTblUltra srpBody).isSome = true := by decide_cbv
  obtain ⟨B, hB⟩ := Option.isSome_iff_exists.mp h
  simpa [srpPriceUltra, hB] using hB

theorem srpBody_cost_ultra : Cost σ guestCtx srpBody srpPriceUltra :=
  costSrp_sound (srpTblUltra_sound (σ := σ)) 100 srpBody srpPriceUltra srpEval_some

theorem signature_recovery_parameters_cost_ultra :
    CalleeCost σ guestCtx (nm "signature_recovery_parameters") srpPriceUltra := by
  intro vs body callee rs hLookup
  obtain ⟨params, hCode⟩ := lookupCode_some hLookup
  rw [guestCtx_code, code_srp] at hCode
  have he : body = srpBody := (congrArg (fun row => row.2.1) (Option.some.inj hCode)).symm
  rw [he]
  exact srpBody_cost_ultra

private def recBaseTiny : List (MlS × Nat) :=
  [(nm "heap_mark", 0), (nm "alloc", 2), (nm "heap_release", 0)]

private theorem recBaseTiny_all :
    recBaseTiny.all (fun p => InitECandidate.Solver.Walk.hFind23 p.1 == some p.2) = true := by
  decide_cbv

private def recSeedUltra : TblState :=
  overrideCost
  (overrideCost
  (overrideCost (recBaseTiny, [], [])
    (nm "sender_address_from_public_key") bSenderAddrFast)
    (nm "secp256k1_recover") recPriceUltra)
    (nm "signature_recovery_parameters") srpPriceUltra

private theorem recSeedUltra_sound : StateSound σ guestCtx recSeedUltra :=
  overrideCost_sound
  (overrideCost_sound
  (overrideCost_sound (seedH23_sound_aux recBaseTiny_all)
    sender_address_cost_fast)
    rec_cost_ultra)
    signature_recovery_parameters_cost_ultra

def recStateUltra : TblState :=
  ThirdNamedCostReplay.replayNamed
    ["recover_transaction_public_key", "recover_sender_with_chain_id"] recSeedUltra

theorem recStateUltra_sound : StateSound σ guestCtx recStateUltra :=
  ThirdNamedCostReplay.replayNamed_sound _ recSeedUltra_sound

def recoverPriceUltra : Nat :=
  (recStateUltra.1.lookup (nm "recover_sender_with_chain_id")).getD 0

private theorem recoverLookup_some :
    recStateUltra.1.lookup (nm "recover_sender_with_chain_id") = some recoverPriceUltra := by
  have h : (recStateUltra.1.lookup (nm "recover_sender_with_chain_id")).isSome = true := by decide_cbv
  obtain ⟨B, hB⟩ := Option.isSome_iff_exists.mp h
  simpa [recoverPriceUltra, hB] using hB

theorem recover_cost_ultra :
    CalleeCost σ guestCtx (nm "recover_sender_with_chain_id") recoverPriceUltra :=
  calleeCost_of_tbl (recStateUltra_sound (σ := σ)).1 recoverLookup_some

#eval ("recPriceUltra", recPriceUltra)
#eval ("encodePriceUltra", encodePriceUltra)
#eval ("srpPriceUltra", srpPriceUltra)
#eval ("recoverPriceUltra", recoverPriceUltra)
#print axioms encode_cost_ultra
#print axioms recover_cost_ultra

end InitECandidate.Solver.Wave4.RecoverUltraFast
