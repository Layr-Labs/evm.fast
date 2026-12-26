import InitECandidate.Solver.PanDirect.GuestLayout

/-!
# Guest Verification Shard 3 (`PanDirect/GuestCheck3.lean`)
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.Basis.Pure.MlString Flapjack.Pancake.PanLang
open scoped InitE.NameComputation InitECandidate.Solver.PanDirect.HoldGuestLayout

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

theorem guestShard3_kind :
    (guestShardAst3.map declToHOL).all declKindOk = true := by
  decide_cbv

theorem guestShard3_dummyMetas :
    extractDummyMetas (guestShardAst3.map declToHOL) = guestDummyMetas3 := by
  conv => lhs; cbv
  rfl

theorem guestShard3_constChains :
    extractRawConstChains (guestShardAst3.map declToHOL) = guestRawConstChains3 := by
  conv => lhs; cbv
  rfl

theorem guestShard3_assignPcs :
    assignPcsPublic guestLayoutL0 2147535576 (extractFunctions (guestShardAst3.map declToHOL)) = guestFinalMetas3 := by
  conv => lhs; cbv
  rfl

theorem guestShard3_fnCheck :
    (guestShardAst3.map declToHOL).all
      (fun d => match d with | .function fi => fnCheck guestLayout guestBudget guestM fi | _ => true) = true := by
  decide_cbv

end InitECandidate.Solver.PanDirect
