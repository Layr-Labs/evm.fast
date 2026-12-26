import InitECandidate.Solver.PanDirect.GuestLayout
import InitECandidate.Solver.PanDirect.GuestCheck16

/-!
# Guest Verification Shard 22 (`PanDirect/GuestCheck22.lean`)
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.Basis.Pure.MlString Flapjack.Pancake.PanLang
open scoped InitE.NameComputation InitECandidate.Solver.PanDirect.HoldGuestLayout

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

theorem guestShard22_kind :
    (guestShardAst22.map declToHOL).all declKindOk = true := by
  decide_cbv

theorem guestShard22_dummyMetas :
    extractDummyMetas (guestShardAst22.map declToHOL) = guestDummyMetas22 := by
  conv => lhs; cbv
  rfl

theorem guestShard22_constChains :
    extractRawConstChains (guestShardAst22.map declToHOL) = guestRawConstChains22 := by
  conv => lhs; cbv
  rfl

theorem guestShard22_assignPcs :
    assignPcsPublic guestLayoutL0 2147911968 (extractFunctions (guestShardAst22.map declToHOL)) = guestFinalMetas22 := by
  conv => lhs; cbv
  rfl

theorem guestShard22_fnCheck :
    (guestShardAst22.map declToHOL).all
      (fun d => match d with | .function fi => fnCheck guestLayout guestBudget guestM fi | _ => true) = true := by
  decide_cbv

end InitECandidate.Solver.PanDirect
