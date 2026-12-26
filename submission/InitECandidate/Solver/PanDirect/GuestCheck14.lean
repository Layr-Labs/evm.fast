import InitECandidate.Solver.PanDirect.GuestLayout
import InitECandidate.Solver.PanDirect.GuestCheck8

/-!
# Guest Verification Shard 14 (`PanDirect/GuestCheck14.lean`)
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.Basis.Pure.MlString Flapjack.Pancake.PanLang
open scoped InitE.NameComputation InitECandidate.Solver.PanDirect.HoldGuestLayout

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

theorem guestShard14_kind :
    (guestShardAst14.map declToHOL).all declKindOk = true := by
  decide_cbv

theorem guestShard14_dummyMetas :
    extractDummyMetas (guestShardAst14.map declToHOL) = guestDummyMetas14 := by
  conv => lhs; cbv
  rfl

theorem guestShard14_constChains :
    extractRawConstChains (guestShardAst14.map declToHOL) = guestRawConstChains14 := by
  conv => lhs; cbv
  rfl

theorem guestShard14_assignPcs :
    assignPcsPublic guestLayoutL0 2147760024 (extractFunctions (guestShardAst14.map declToHOL)) = guestFinalMetas14 := by
  conv => lhs; cbv
  rfl

theorem guestShard14_fnCheck :
    (guestShardAst14.map declToHOL).all
      (fun d => match d with | .function fi => fnCheck guestLayout guestBudget guestM fi | _ => true) = true := by
  decide_cbv

end InitECandidate.Solver.PanDirect
