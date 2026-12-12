import InitECandidate.Solver.Divm.BlobFast
import InitECandidate.Solver.Walk.HFind
import InitECandidate.Solver.Band3.GetAcctFast

/-! `check_transaction` over the walk table (`Walk.HChunk.hd22`, where `get_account` is `6.2 × 10^23` instead of
`1.1 × 10^42` in `Divm.state`) with `Divm.state`'s blob-fee price (`calculate_blob_gas_price`, `3.2 × 10^30`) in front. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Divm
open Flapjack Flapjack.PanSemStateFiniteExact
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open AcceptedCostOverrideRules

def state2 : TblState :=
  ThirdNamedCostReplay.replayNamed ["check_transaction"]
    (overrideCost (overrideCost Walk.HChunk.hd22 (nm "calculate_blob_gas_price") BlobFast.bCalcBlobFast)
      (nm "get_account") Band3.GetAcctFast.pGetAcct)

theorem state2_sound {σ : Type} : StateSound σ guestCtx state2 :=
  ThirdNamedCostReplay.replayNamed_sound ["check_transaction"]
    (overrideCost_sound (overrideCost_sound Walk.HChunk.hd22_sound BlobFast.calc_blob_cost_fast)
      Band3.GetAcctFast.get_account_cost)

abbrev checkPrice6 : Nat := 18448886302540587177

theorem check_cost2 {σ : Type} : CalleeCost σ guestCtx (nm "check_transaction") checkPrice6 :=
  calleeCost_of_tbl (state2_sound (σ := σ)).1 (by decide_cbv)

#print axioms check_cost2

end InitECandidate.Solver.Divm
