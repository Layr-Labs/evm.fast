import InitECandidate.Solver.PanDirect.GuestLayout
import InitECandidate.Solver.PanDirect.GuestCheck17

/-!
# Guest Verification Shard 23 (`PanDirect/GuestCheck23.lean`)
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.Basis.Pure.MlString Flapjack.Pancake.PanLang
open scoped InitE.NameComputation InitECandidate.Solver.PanDirect.HoldGuestLayout

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

theorem guestShard23_kind :
    (guestShardAst23.map declToHOL).all declKindOk = true := by
  decide_cbv

theorem guestShard23_dummyMetas :
    extractDummyMetas (guestShardAst23.map declToHOL) = guestDummyMetas23 := by
  conv => lhs; cbv
  rfl

theorem guestShard23_constChains :
    extractRawConstChains (guestShardAst23.map declToHOL) = guestRawConstChains23 := by
  conv => lhs; cbv
  rfl

theorem guestShard23_assignPcs :
    assignPcsPublic guestLayoutL0 2147944244 (extractFunctions (guestShardAst23.map declToHOL)) = guestFinalMetas23 := by
  conv => lhs; cbv
  rfl

theorem guestShard23_fnCheck :
    (guestShardAst23.map declToHOL).all
      (fun d => match d with | .function fi => fnCheck guestLayout guestBudget guestM fi | _ => true) = true := by
  decide_cbv

end InitECandidate.Solver.PanDirect
