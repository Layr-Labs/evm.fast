import InitECandidate.Solver.Tight.Analyzer
import InitECandidate.Solver.AuthorizationWork.CompactNonce
import InitECandidate.Solver.AuthorizationWork.CompactSetCode
import InitECandidate.Solver.MemSafe.D0.SdCode
import InitECandidate.Solver.Improvements.ThirdSourceAnalyzer
set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
namespace AuthorizationBothReprice
open Flapjack Flapjack.PanSemStateFiniteExact
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open AcceptedCostOverrideRules InitECandidate.Solver.MemSafe.D0

def state : TblState := overrideCost (overrideCost Shards.finalState (nm "increment_nonce")
  179669089823624876965997082397258484355768) (nm "set_code")
  179669089823624876969428176797201843951269

theorem state_sound {σ : Type} : StateSound σ guestCtx state :=
  overrideCost_sound (overrideCost_sound Shards.finalState_sound_guest CompactNonce.nonce_cost) CompactSetCode.set_code_cost

def price := costA (fun f => state.1.lookup f) (fun f => state.2.1.contains f)
    (fun f => state.2.1.contains f || state.2.2.contains f) sdIter
theorem iter_cost {σ : Type} : Cost σ guestCtx sdIter
    11569611112168104912596035149984592464223 :=
  InitECandidate.Solver.Tight.cost_guest_costAT (by decide_cbv)
#print axioms iter_cost
#print axioms state_sound
end AuthorizationBothReprice
