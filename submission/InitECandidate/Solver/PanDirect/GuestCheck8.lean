import InitECandidate.Solver.PanDirect.GuestLayout
import InitECandidate.Solver.PanDirect.GuestCheck2

/-!
# Guest Verification Shard 8 (`PanDirect/GuestCheck8.lean`)
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.Basis.Pure.MlString Flapjack.Pancake.PanLang
open scoped InitE.NameComputation InitECandidate.Solver.PanDirect.HoldGuestLayout

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

theorem guestShard8_kind :
    (guestShardAst8.map declToHOL).all declKindOk = true := by
  decide_cbv

theorem guestShard8_dummyMetas :
    extractDummyMetas (guestShardAst8.map declToHOL) = guestDummyMetas8 := by
  conv => lhs; cbv
  rfl

theorem guestShard8_constChains :
    extractRawConstChains (guestShardAst8.map declToHOL) = guestRawConstChains8 := by
  conv => lhs; cbv
  rfl

theorem guestShard8_assignPcs :
    assignPcsPublic guestLayoutL0 2147669456 (extractFunctions (guestShardAst8.map declToHOL)) = guestFinalMetas8 := by
  conv => lhs; cbv
  rfl

theorem guestShard8_fnCheck :
    (guestShardAst8.map declToHOL).all
      (fun d => match d with | .function fi => fnCheck guestLayout guestBudget guestM fi | _ => true) = true := by
  decide_cbv

end InitECandidate.Solver.PanDirect
