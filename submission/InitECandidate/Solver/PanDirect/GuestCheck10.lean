import InitECandidate.Solver.PanDirect.GuestLayout
import InitECandidate.Solver.PanDirect.GuestCheck4

/-!
# Guest Verification Shard 10 (`PanDirect/GuestCheck10.lean`)
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.Basis.Pure.MlString Flapjack.Pancake.PanLang
open scoped InitE.NameComputation InitECandidate.Solver.PanDirect.HoldGuestLayout

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

theorem guestShard10_kind :
    (guestShardAst10.map declToHOL).all declKindOk = true := by
  decide_cbv

theorem guestShard10_dummyMetas :
    extractDummyMetas (guestShardAst10.map declToHOL) = guestDummyMetas10 := by
  conv => lhs; cbv
  rfl

theorem guestShard10_constChains :
    extractRawConstChains (guestShardAst10.map declToHOL) = guestRawConstChains10 := by
  conv => lhs; cbv
  rfl

theorem guestShard10_assignPcs :
    assignPcsPublic guestLayoutL0 2147704308 (extractFunctions (guestShardAst10.map declToHOL)) = guestFinalMetas10 := by
  conv => lhs; cbv
  rfl

theorem guestShard10_fnCheck :
    (guestShardAst10.map declToHOL).all
      (fun d => match d with | .function fi => fnCheck guestLayout guestBudget guestM fi | _ => true) = true := by
  decide_cbv

end InitECandidate.Solver.PanDirect
