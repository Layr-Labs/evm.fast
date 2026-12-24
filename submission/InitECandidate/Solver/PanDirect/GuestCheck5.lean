import InitECandidate.Solver.PanDirect.GuestLayout

/-!
# Guest Verification Shard 5 (`PanDirect/GuestCheck5.lean`)
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.Basis.Pure.MlString Flapjack.Pancake.PanLang
open scoped InitE.NameComputation InitECandidate.Solver.PanDirect.HoldGuestLayout

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

theorem guestShard5_kind :
    (guestShardAst5.map declToHOL).all declKindOk = true := by
  decide_cbv

theorem guestShard5_dummyMetas :
    extractDummyMetas (guestShardAst5.map declToHOL) = guestDummyMetas5 := by
  conv => lhs; cbv
  rfl

theorem guestShard5_constChains :
    extractRawConstChains (guestShardAst5.map declToHOL) = guestRawConstChains5 := by
  conv => lhs; cbv
  rfl

theorem guestShard5_assignPcs :
    assignPcsPublic guestLayoutL0 2147598104 (extractFunctions (guestShardAst5.map declToHOL)) = guestFinalMetas5 := by
  conv => lhs; cbv
  rfl

theorem guestShard5_fnCheck :
    (guestShardAst5.map declToHOL).all
      (fun d => match d with | .function fi => fnCheck guestLayout guestBudget guestM fi | _ => true) = true := by
  decide_cbv

end InitECandidate.Solver.PanDirect
