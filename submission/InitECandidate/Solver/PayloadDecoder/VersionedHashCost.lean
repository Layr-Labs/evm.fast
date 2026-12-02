import InitECandidate.Solver.PayloadDecoder.TransactionCost
import InitECandidate.Solver.MemSafe.Exb.IvvhCode
import InitECandidate.Solver.Addr35.CostX
import InitECandidate.Solver.Walk.HFind

/-! Reprice the exact transaction loop body of is_valid_versioned_hashes. -/
set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false
namespace PayloadDecoder
open Flapjack Flapjack.PanSemStateFiniteExact
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe.Exb (ivOuter)
open AcceptedCostOverrideRules

/-- The walk table with `decode_transaction`'s transaction-loop price and `tx_is_blob` in front. -/
private def outerTable : TblState :=
  overrideCost (overrideCost InitECandidate.Solver.Walk.HChunk.hd22 (nm "decode_transaction") transactionPrice)
    (nm "tx_is_blob") 0

private theorem outerSound {σ : Type} : StateSound σ guestCtx outerTable :=
  overrideCost_sound (overrideCost_sound InitECandidate.Solver.Walk.HChunk.hd22_sound transactionCost)
    (CompactCostReplay.accepted (f := nm "tx_is_blob") (B := 0) (by decide_cbv))

/-- `costAX` (the versioned-hash loop bounded by its strided loads) over that table; was `1.4 × 10^39`. -/
def outerPrice : Nat := 2542310416258518912374723085767

theorem outerCost {σ : Type} : Cost σ guestCtx ivOuter outerPrice :=
  InitECandidate.Solver.AddrX.cost_of_costAX outerSound (by decide_cbv)

#print axioms outerCost
end PayloadDecoder
