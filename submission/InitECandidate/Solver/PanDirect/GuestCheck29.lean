import InitECandidate.Solver.PanDirect.GuestLayout
import InitECandidate.Solver.PanDirect.GuestCheck23

/-!
# Guest Verification Shard 29 (`PanDirect/GuestCheck29.lean`)
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.Basis.Pure.MlString Flapjack.Pancake.PanLang
open scoped InitE.NameComputation InitECandidate.Solver.PanDirect.HoldGuestLayout

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

theorem guestShard29_kind :
    (guestShardAst29.map declToHOL).all declKindOk = true := by
  decide_cbv

theorem guestShard29_dummyMetas :
    extractDummyMetas (guestShardAst29.map declToHOL) = guestDummyMetas29 := by
  conv => lhs; cbv
  rfl

theorem guestShard29_constChains :
    extractRawConstChains (guestShardAst29.map declToHOL) = guestRawConstChains29 := by
  conv => lhs; cbv
  rfl

theorem guestShard29_assignPcs :
    assignPcsPublic guestLayoutL0 2148102440 (extractFunctions (guestShardAst29.map declToHOL)) = guestFinalMetas29 := by
  conv => lhs; cbv
  rfl

theorem guestShard29_fnCheck :
    (guestShardAst29.map declToHOL).all
      (fun d => match d with | .function fi => fnCheck guestLayout guestBudget guestM fi | _ => true) = true := by
  decide_cbv

end InitECandidate.Solver.PanDirect
