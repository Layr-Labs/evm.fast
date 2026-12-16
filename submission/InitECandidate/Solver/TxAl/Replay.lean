import InitECandidate.Solver.TxAl.Cost
import InitECandidate.Solver.Bnm.TxPutFast
import InitECandidate.Solver.Bnm.TxLenFast
import InitECandidate.Solver.Divm.MulmodReplay
import InitECandidate.Solver.Tight.Replay
import InitECandidate.Solver.Improvements.ThirdNamedCostReplay
import InitECandidate.Solver.SourceCost.Shards.All

/-!
# Replaying the signing-hash and sender-recovery prices

The walk table (`Walk.HChunk.hd22`) with `tx_put_access_list` over the walk table (`Bnm.ap_cost3`) and the
`secp256k1_recover` / `secp256k1_ecrecover` prices of `MulmodB.state` (16-digit `u256_mulmod`) in front, replayed
through the encoder, the six signing-hash variants, `signature_recovery_parameters`,
`recover_transaction_public_key` and `recover_sender_with_chain_id`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.TxAl
open Flapjack Flapjack.PanSemStateFiniteExact
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open AcceptedCostOverrideRules

def replayNames : List String :=
  ["tx_encode_generic", "encode_transaction", "tx_signing_hash_mode", "signing_hash_pre155", "signing_hash_155",
   "signing_hash_2930", "signing_hash_1559", "signing_hash_4844", "signing_hash_7702",
   "signature_recovery_parameters", "recover_transaction_public_key", "recover_sender_with_chain_id"]

abbrev recP : Nat := 10846685516165854845907
abbrev ecrP : Nat := 14001078753182505033118

theorem rec_cost {σ : Type} : CalleeCost σ guestCtx (nm "secp256k1_recover") recP :=
  calleeCost_of_tbl (InitECandidate.Solver.MulmodB.state_sound (σ := σ)).1 (by decide_cbv)
theorem ecr_cost {σ : Type} : CalleeCost σ guestCtx (nm "secp256k1_ecrecover") ecrP :=
  calleeCost_of_tbl (InitECandidate.Solver.MulmodB.state_sound (σ := σ)).1 (by decide_cbv)

def state : TblState :=
  ThirdNamedCostReplay.replayNamed replayNames
    (overrideCost (overrideCost (overrideCost (overrideCost (overrideCost
      InitECandidate.Solver.Walk.HChunk.hd23I (nm "secp256k1_recover") recP)
      (nm "secp256k1_ecrecover") ecrP)
      (nm "tx_put_access_list") (InitECandidate.Solver.Bnm.apPriceW InitECandidate.Solver.Bnm.outerPrice3))
      (nm "tx_put_blob_hashes") InitECandidate.Solver.Bnm.TxPutFast.tbhPrice)
      (nm "tx_put_authorizations") InitECandidate.Solver.Bnm.TxPutFast.authPrice)

theorem state_sound {σ : Type} : StateSound σ guestCtx state :=
  ThirdNamedCostReplay.replayNamed_sound replayNames
    (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound
      InitECandidate.Solver.Walk.HChunk.hd23I_sound rec_cost)
      ecr_cost)
      InitECandidate.Solver.Bnm.ap_cost3)
      InitECandidate.Solver.Bnm.TxPutFast.tx_put_blob_hashes_cost)
      InitECandidate.Solver.Bnm.TxPutFast.tx_put_authorizations_cost)

abbrev recoverPrice : Nat := 265267869851235379092291

theorem recover_cost {σ : Type} :
    CalleeCost σ guestCtx (nm "recover_sender_with_chain_id") recoverPrice :=
  calleeCost_of_tbl (state_sound (σ := σ)).1 (by decide_cbv)

#print axioms recover_cost

def encodeReplayNames : List String :=
  ["tx_encode_bound", "tx_encode_generic", "encode_transaction"]

def encodeState : TblState :=
  ThirdNamedCostReplay.replayNamed encodeReplayNames
    (overrideCost (overrideCost (overrideCost (overrideCost state
      (nm "access_list_payload_len") InitECandidate.Solver.Bnm.TxLenFast.alpPriceFast)
      (nm "auth_list_payload_len") InitECandidate.Solver.Bnm.TxLenFast.aulPriceFast)
      (nm "tx_put_access_list") InitECandidate.Solver.Bnm.TxLenFast.apPriceFast)
      (nm "tx_put_authorizations") InitECandidate.Solver.Bnm.TxLenFast.authPriceFast)

theorem encodeState_sound {σ : Type} : StateSound σ guestCtx encodeState :=
  ThirdNamedCostReplay.replayNamed_sound encodeReplayNames
    (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound
      state_sound InitECandidate.Solver.Bnm.TxLenFast.access_list_payload_len_fast_cost)
      InitECandidate.Solver.Bnm.TxLenFast.auth_list_payload_len_fast_cost)
      InitECandidate.Solver.Bnm.TxLenFast.ap_costFast)
      InitECandidate.Solver.Bnm.TxLenFast.tx_put_authorizations_fast_cost)

abbrev encodePrice : Nat := 198917411046637684034

theorem encode_cost {σ : Type} :
    CalleeCost σ guestCtx (nm "encode_transaction") encodePrice :=
  calleeCost_of_tbl (encodeState_sound (σ := σ)).1 (by decide_cbv)

#print axioms encode_cost

end InitECandidate.Solver.TxAl
