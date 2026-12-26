import InitECandidate.Solver.PanDirect.GuestLayout

/-!
# Guest Verification Shard 2 (`PanDirect/GuestCheck2.lean`)
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.Basis.Pure.MlString Flapjack.Pancake.PanLang
open scoped InitE.NameComputation InitECandidate.Solver.PanDirect.HoldGuestLayout

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

theorem guestShard2_kind :
    (guestShardAst2.map declToHOL).all declKindOk = true := by
  decide_cbv

theorem guestShard2_dummyMetas :
    extractDummyMetas (guestShardAst2.map declToHOL) = guestDummyMetas2 := by
  conv => lhs; cbv
  rfl

theorem guestShard2_constChains :
    extractRawConstChains (guestShardAst2.map declToHOL) = guestRawConstChains2 := by
  conv => lhs; cbv
  rfl

theorem guestShard2_assignPcs :
    assignPcsPublic guestLayoutL0 2147522500 (extractFunctions (guestShardAst2.map declToHOL)) = guestFinalMetas2 := by
  conv => lhs; cbv
  rfl

theorem guestShard2_fnCheck :
    (guestShardAst2.map declToHOL).all
      (fun d => match d with | .function fi => fnCheck guestLayout guestBudget guestM fi | _ => true) = true := by
  decide_cbv

end InitECandidate.Solver.PanDirect
