import InitECandidate.Solver.PanDirect.GuestLayout
import InitECandidate.Solver.PanDirect.GuestCheck3

/-!
# Guest Verification Shard 9 (`PanDirect/GuestCheck9.lean`)
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.Basis.Pure.MlString Flapjack.Pancake.PanLang
open scoped InitE.NameComputation InitECandidate.Solver.PanDirect.HoldGuestLayout

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

theorem guestShard9_kind :
    (guestShardAst9.map declToHOL).all declKindOk = true := by
  decide_cbv

theorem guestShard9_dummyMetas :
    extractDummyMetas (guestShardAst9.map declToHOL) = guestDummyMetas9 := by
  conv => lhs; cbv
  rfl

theorem guestShard9_constChains :
    extractRawConstChains (guestShardAst9.map declToHOL) = guestRawConstChains9 := by
  conv => lhs; cbv
  rfl

theorem guestShard9_assignPcs :
    assignPcsPublic guestLayoutL0 2147688776 (extractFunctions (guestShardAst9.map declToHOL)) = guestFinalMetas9 := by
  conv => lhs; cbv
  rfl

theorem guestShard9_fnCheck :
    (guestShardAst9.map declToHOL).all
      (fun d => match d with | .function fi => fnCheck guestLayout guestBudget guestM fi | _ => true) = true := by
  decide_cbv

end InitECandidate.Solver.PanDirect
