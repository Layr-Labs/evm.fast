import InitECandidate.Solver.Fe.Code

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Fe
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open AcceptedCostOverrideRules

/-- The walk table with `fq_mul_small ≤ 577` in front, `fe_is_zero` / `ecp_is_inf`
replayed over it. -/
def st0 : TblState :=
  overrideCost InitECandidate.Solver.Walk.HChunk.hd22 (nm "fq_mul_small") 577

def st1 : TblState := ThirdNamedCostReplay.replayNamed ["fe_is_zero", "ecp_is_inf"] st0

theorem st1_sound {σ : Type} : StateSound σ guestCtx st1 :=
  ThirdNamedCostReplay.replayNamed_sound ["fe_is_zero", "ecp_is_inf"]
    (overrideCost_sound InitECandidate.Solver.Walk.HChunk.hd22_sound ThirdFqSmallCallee.small_cost)

def tU (g : MlS) : Option Nat := st1.1.lookup g

end InitECandidate.Solver.Fe
