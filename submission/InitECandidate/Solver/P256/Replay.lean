import InitECandidate.Solver.P256.Mul2
import InitECandidate.Solver.Tight.Replay
import InitECandidate.Solver.Improvements.ThirdNamedCostReplay
import InitECandidate.Solver.SourceCost.Shards.All

/-!
# `p256_verify` and `pre_p256verify` with the bounded `p256_ec_mul2`

The tight table (`Tight.state`) with `p256_ec_mul2 ≤ m2Price` (`P256.m2_cost`), replayed (minimum-preserving) through
`p256_verify` and `pre_p256verify`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.P256
open Flapjack Flapjack.PanSemStateFiniteExact
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open AcceptedCostOverrideRules

def replayNames : List String := ["p256_verify", "pre_p256verify"]

def state : TblState :=
  ThirdNamedCostReplay.replayNamed replayNames
    (overrideCost InitECandidate.Solver.Tight.state (nm "p256_ec_mul2") m2Price)

theorem state_sound {σ : Type} : StateSound σ guestCtx state :=
  ThirdNamedCostReplay.replayNamed_sound replayNames
    (overrideCost_sound InitECandidate.Solver.Tight.state_sound m2_cost)

abbrev preP256Price : Nat := 10208471007628154993163029031565800506562

theorem pre_cost {σ : Type} : CalleeCost σ guestCtx (nm "pre_p256verify") preP256Price :=
  calleeCost_of_tbl (state_sound (σ := σ)).1 (by decide_cbv)

#print axioms pre_cost

end InitECandidate.Solver.P256
