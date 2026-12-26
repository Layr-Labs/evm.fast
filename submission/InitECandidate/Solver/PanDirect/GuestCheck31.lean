import InitECandidate.Solver.PanDirect.GuestLayout
import InitECandidate.Solver.PanDirect.GuestCheck25

/-!
# Guest Verification Shard 31 (`PanDirect/GuestCheck31.lean`)
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.Basis.Pure.MlString Flapjack.Pancake.PanLang
open scoped InitE.NameComputation InitECandidate.Solver.PanDirect.HoldGuestLayout

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

theorem guestShard31_kind :
    (guestShardAst31.map declToHOL).all declKindOk = true := by
  decide_cbv

theorem guestShard31_dummyMetas :
    extractDummyMetas (guestShardAst31.map declToHOL) = guestDummyMetas31 := by
  conv => lhs; cbv
  rfl

theorem guestShard31_constChains :
    extractRawConstChains (guestShardAst31.map declToHOL) = guestRawConstChains31 := by
  conv => lhs; cbv
  rfl

theorem guestShard31_assignPcs :
    assignPcsPublic guestLayoutL0 2148147520 (extractFunctions (guestShardAst31.map declToHOL)) = guestFinalMetas31 := by
  conv => lhs; cbv
  rfl

theorem guestShard31_fnCheck :
    (guestShardAst31.map declToHOL).all
      (fun d => match d with | .function fi => fnCheck guestLayout guestBudget guestM fi | _ => true) = true := by
  decide_cbv

end InitECandidate.Solver.PanDirect
