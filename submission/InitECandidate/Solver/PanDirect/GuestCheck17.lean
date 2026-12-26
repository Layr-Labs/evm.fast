import InitECandidate.Solver.PanDirect.GuestLayout
import InitECandidate.Solver.PanDirect.GuestCheck11

/-!
# Guest Verification Shard 17 (`PanDirect/GuestCheck17.lean`)
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.Basis.Pure.MlString Flapjack.Pancake.PanLang
open scoped InitE.NameComputation InitECandidate.Solver.PanDirect.HoldGuestLayout

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

theorem guestShard17_kind :
    (guestShardAst17.map declToHOL).all declKindOk = true := by
  decide_cbv

theorem guestShard17_dummyMetas :
    extractDummyMetas (guestShardAst17.map declToHOL) = guestDummyMetas17 := by
  conv => lhs; cbv
  rfl

theorem guestShard17_constChains :
    extractRawConstChains (guestShardAst17.map declToHOL) = guestRawConstChains17 := by
  conv => lhs; cbv
  rfl

theorem guestShard17_assignPcs :
    assignPcsPublic guestLayoutL0 2147802160 (extractFunctions (guestShardAst17.map declToHOL)) = guestFinalMetas17 := by
  conv => lhs; cbv
  rfl

theorem guestShard17_fnCheck :
    (guestShardAst17.map declToHOL).all
      (fun d => match d with | .function fi => fnCheck guestLayout guestBudget guestM fi | _ => true) = true := by
  decide_cbv

end InitECandidate.Solver.PanDirect
