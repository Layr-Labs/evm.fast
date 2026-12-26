import InitECandidate.Solver.PanDirect.GuestLayout
import InitECandidate.Solver.PanDirect.GuestCheck13

/-!
# Guest Verification Shard 19 (`PanDirect/GuestCheck19.lean`)
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.Basis.Pure.MlString Flapjack.Pancake.PanLang
open scoped InitE.NameComputation InitECandidate.Solver.PanDirect.HoldGuestLayout

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

theorem guestShard19_kind :
    (guestShardAst19.map declToHOL).all declKindOk = true := by
  decide_cbv

theorem guestShard19_dummyMetas :
    extractDummyMetas (guestShardAst19.map declToHOL) = guestDummyMetas19 := by
  conv => lhs; cbv
  rfl

theorem guestShard19_constChains :
    extractRawConstChains (guestShardAst19.map declToHOL) = guestRawConstChains19 := by
  conv => lhs; cbv
  rfl

theorem guestShard19_assignPcs :
    assignPcsPublic guestLayoutL0 2147832052 (extractFunctions (guestShardAst19.map declToHOL)) = guestFinalMetas19 := by
  conv => lhs; cbv
  rfl

theorem guestShard19_fnCheck :
    (guestShardAst19.map declToHOL).all
      (fun d => match d with | .function fi => fnCheck guestLayout guestBudget guestM fi | _ => true) = true := by
  decide_cbv

end InitECandidate.Solver.PanDirect
