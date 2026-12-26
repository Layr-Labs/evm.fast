import InitECandidate.Solver.PanDirect.GuestLayout

/-!
# Guest Verification Shard 1 (`PanDirect/GuestCheck1.lean`)
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.Basis.Pure.MlString Flapjack.Pancake.PanLang
open scoped InitE.NameComputation InitECandidate.Solver.PanDirect.HoldGuestLayout

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

theorem guestShard1_kind :
    (guestShardAst1.map declToHOL).all declKindOk = true := by
  decide_cbv

theorem guestShard1_dummyMetas :
    extractDummyMetas (guestShardAst1.map declToHOL) = guestDummyMetas1 := by
  conv => lhs; cbv
  rfl

theorem guestShard1_constChains :
    extractRawConstChains (guestShardAst1.map declToHOL) = guestRawConstChains1 := by
  conv => lhs; cbv
  rfl

theorem guestShard1_assignPcs :
    assignPcsPublic guestLayoutL0 2147505240 (extractFunctions (guestShardAst1.map declToHOL)) = guestFinalMetas1 := by
  conv => lhs; cbv
  rfl

theorem guestShard1_fnCheck :
    (guestShardAst1.map declToHOL).all
      (fun d => match d with | .function fi => fnCheck guestLayout guestBudget guestM fi | _ => true) = true := by
  decide_cbv

end InitECandidate.Solver.PanDirect
