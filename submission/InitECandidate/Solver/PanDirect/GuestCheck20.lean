import InitECandidate.Solver.PanDirect.GuestLayout
import InitECandidate.Solver.PanDirect.GuestCheck14

/-!
# Guest Verification Shard 20 (`PanDirect/GuestCheck20.lean`)
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.Basis.Pure.MlString Flapjack.Pancake.PanLang
open scoped InitE.NameComputation InitECandidate.Solver.PanDirect.HoldGuestLayout

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

theorem guestShard20_kind :
    (guestShardAst20.map declToHOL).all declKindOk = true := by
  decide_cbv

theorem guestShard20_dummyMetas :
    extractDummyMetas (guestShardAst20.map declToHOL) = guestDummyMetas20 := by
  conv => lhs; cbv
  rfl

theorem guestShard20_constChains :
    extractRawConstChains (guestShardAst20.map declToHOL) = guestRawConstChains20 := by
  conv => lhs; cbv
  rfl

theorem guestShard20_assignPcs :
    assignPcsPublic guestLayoutL0 2147853656 (extractFunctions (guestShardAst20.map declToHOL)) = guestFinalMetas20 := by
  conv => lhs; cbv
  rfl

theorem guestShard20_fnCheck :
    (guestShardAst20.map declToHOL).all
      (fun d => match d with | .function fi => fnCheck guestLayout guestBudget guestM fi | _ => true) = true := by
  decide_cbv

end InitECandidate.Solver.PanDirect
