import InitECandidate.Solver.PanDirect.GuestLayout

/-!
# Guest Verification Shard 0 (`PanDirect/GuestCheck0.lean`)
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.Basis.Pure.MlString Flapjack.Pancake.PanLang
open scoped InitE.NameComputation InitECandidate.Solver.PanDirect.HoldGuestLayout

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

theorem guestShard0_kind :
    (guestShardAst0.map declToHOL).all declKindOk = true := by
  decide_cbv

theorem guestShard0_dummyMetas :
    extractDummyMetas (guestShardAst0.map declToHOL) = guestDummyMetas0 := by
  conv => lhs; cbv
  rfl

theorem guestShard0_constChains :
    extractRawConstChains (guestShardAst0.map declToHOL) = guestRawConstChains0 := by
  conv => lhs; cbv
  rfl

theorem guestShard0_assignPcs :
    assignPcsPublic guestLayoutL0 2147495416 (extractFunctions (guestShardAst0.map declToHOL)) = guestFinalMetas0 := by
  conv => lhs; cbv
  rfl

theorem guestShard0_fnCheck :
    (guestShardAst0.map declToHOL).all
      (fun d => match d with | .function fi => fnCheck guestLayout guestBudget guestM fi | _ => true) = true := by
  decide_cbv

end InitECandidate.Solver.PanDirect
