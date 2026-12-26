import InitECandidate.Solver.PanDirect.GuestLayout

/-!
# Guest Verification Shard 4 (`PanDirect/GuestCheck4.lean`)
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.Basis.Pure.MlString Flapjack.Pancake.PanLang
open scoped InitE.NameComputation InitECandidate.Solver.PanDirect.HoldGuestLayout

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

theorem guestShard4_kind :
    (guestShardAst4.map declToHOL).all declKindOk = true := by
  decide_cbv

theorem guestShard4_dummyMetas :
    extractDummyMetas (guestShardAst4.map declToHOL) = guestDummyMetas4 := by
  conv => lhs; cbv
  rfl

theorem guestShard4_constChains :
    extractRawConstChains (guestShardAst4.map declToHOL) = guestRawConstChains4 := by
  conv => lhs; cbv
  rfl

theorem guestShard4_assignPcs :
    assignPcsPublic guestLayoutL0 2147585632 (extractFunctions (guestShardAst4.map declToHOL)) = guestFinalMetas4 := by
  conv => lhs; cbv
  rfl

theorem guestShard4_fnCheck :
    (guestShardAst4.map declToHOL).all
      (fun d => match d with | .function fi => fnCheck guestLayout guestBudget guestM fi | _ => true) = true := by
  decide_cbv

end InitECandidate.Solver.PanDirect
