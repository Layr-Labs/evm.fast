import InitECandidate.Solver.TxAl.Replay
import InitECandidate.Solver.Divm.MulmodReplayFast
import InitECandidate.Solver.Tight.KeccakFast
import InitECandidate.Solver.Band3.GetAcctFast
import InitECandidate.Solver.Improvements.RetReplay
import InitECandidate.Solver.TxAl.PriceX

/-!
# Replaying the signing-hash and sender-recovery prices over the fast crypto prices

Same replay as `TxAl.Replay`, but with the fast `secp256k1_recover` / `secp256k1_ecrecover`
(`Divm.MulmodReplayFast`) and `keccak256` (`Tight.KeccakFast`) prices in front.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.TxAl.Fast
open Flapjack Flapjack.PanSemStateFiniteExact
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open AcceptedCostOverrideRules
open Flapjack.Pancake.PanLang (ProgHOL)

def state : TblState :=
  ThirdNamedCostReplay.replayNamed replayNames
    (overrideCost (overrideCost (overrideCost (overrideCost (overrideCost (overrideCost
      InitECandidate.Solver.Walk.HChunk.hd23I
      (nm "secp256k1_recover") InitECandidate.Solver.Divm.MulmodReplayFast.recPFast)
      (nm "secp256k1_ecrecover") InitECandidate.Solver.Divm.MulmodReplayFast.ecrPFast)
      (nm "keccak256") InitECandidate.Solver.Tight.KeccakFast.bKeccakFast)
      (nm "tx_put_access_list") (InitECandidate.Solver.Bnm.apPriceW InitECandidate.Solver.Bnm.outerPrice3))
      (nm "tx_put_blob_hashes") InitECandidate.Solver.Bnm.TxPutFast.tbhPrice)
      (nm "tx_put_authorizations") InitECandidate.Solver.Bnm.TxPutFast.authPrice)

theorem state_sound {σ : Type} : StateSound σ guestCtx state :=
  ThirdNamedCostReplay.replayNamed_sound replayNames
    (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound
      (overrideCost_sound
      InitECandidate.Solver.Walk.HChunk.hd23I_sound
      InitECandidate.Solver.Divm.MulmodReplayFast.secp256k1_recover_cost_fast)
      InitECandidate.Solver.Divm.MulmodReplayFast.secp256k1_ecrecover_cost_fast)
      InitECandidate.Solver.Tight.KeccakFast.keccak256_cost_fast)
      InitECandidate.Solver.Bnm.ap_cost3)
      InitECandidate.Solver.Bnm.TxPutFast.tx_put_blob_hashes_cost)
      InitECandidate.Solver.Bnm.TxPutFast.tx_put_authorizations_cost)

/-- `signature_recovery_parameters` over `PriceX.priceX`: its returning signing-hash branches and its exclusive
`if t == k` signing-hash chain are alternatives. -/
def srpProg : ProgHOL 64 := (declPair Guest.Software.guestFn_signature_recovery_parameters).2.2

abbrev srpPrice : Nat := 38723405279535075205451

theorem srp_cost {σ : Type} : CalleeCost σ guestCtx (nm "signature_recovery_parameters") srpPrice :=
  PriceX.callee_costX (p := declPair Guest.Software.guestFn_signature_recovery_parameters) state_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 339) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)

def state2 : TblState :=
  ThirdNamedCostReplay.replayNamed ["recover_transaction_public_key", "recover_sender_with_chain_id"]
    (overrideCost state (nm "signature_recovery_parameters") srpPrice)

theorem state2_sound {σ : Type} : StateSound σ guestCtx state2 :=
  ThirdNamedCostReplay.replayNamed_sound _ (overrideCost_sound state_sound srp_cost)

abbrev recoverPrice : Nat := 41877798516458314708560

theorem recover_cost {σ : Type} :
    CalleeCost σ guestCtx (nm "recover_sender_with_chain_id") recoverPrice :=
  calleeCost_of_tbl (state2_sound (σ := σ)).1 (by decide_cbv)

end InitECandidate.Solver.TxAl.Fast

#print axioms InitECandidate.Solver.TxAl.Fast.recover_cost
