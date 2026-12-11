import InitECandidate.Solver.PayloadDecoder.InstalledListCosts

/-! Propagate three certified list prices through the actual RLP transaction
decoder and its exception-handling caller. -/
set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
namespace PayloadDecoder
open Flapjack Flapjack.PanSemStateFiniteExact
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open AcceptedCostOverrideRules

def listTable : TblState :=
  overrideCost (overrideCost (overrideCost (overrideCost priceTable
    (nm "tx_scalar_word") bTxScalarWordFast)
    (nm "decode_access_list") 2060943096701428730922)
    (nm "decode_authorizations") 3062087667794166467130)
    (nm "decode_blob_hashes") 39806118667873

theorem listTable_sound {σ : Type} : StateSound σ guestCtx listTable :=
  overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound prices_sound tx_scalar_word_cost_fast) accessCost) authorizationCost) blobCost

def rlpPrice : Nat := 2402867720338262970358132

theorem rlpCost {σ : Type} : CalleeCost σ guestCtx (nm "decode_transaction_rlp") rlpPrice :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_decode_transaction_rlp)
    listTable_sound (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 306) (by decide)) ⟨_,rfl⟩)
    (by decide_cbv)

def transactionPrice : Nat := 2402867720338262970358133

theorem transactionCost {σ : Type} : CalleeCost σ guestCtx (nm "decode_transaction") transactionPrice :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_decode_transaction)
    (overrideCost_sound listTable_sound rlpCost)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 307) (by decide)) ⟨_,rfl⟩)
    (by decide_cbv)

#print axioms transactionCost
end PayloadDecoder
