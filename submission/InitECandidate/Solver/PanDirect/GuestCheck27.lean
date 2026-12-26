import InitECandidate.Solver.PanDirect.GuestLayout
import InitECandidate.Solver.PanDirect.GuestCheck21

/-!
# Guest Verification Shard 27 (`PanDirect/GuestCheck27.lean`)
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.Basis.Pure.MlString Flapjack.Pancake.PanLang
open scoped InitE.NameComputation InitECandidate.Solver.PanDirect.HoldGuestLayout

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

theorem guestShard27_kind :
    (guestShardAst27.map declToHOL).all declKindOk = true := by
  decide_cbv

theorem guestShard27_dummyMetas :
    extractDummyMetas (guestShardAst27.map declToHOL) = guestDummyMetas27 := by
  conv => lhs; cbv
  rfl

theorem guestShard27_constChains :
    extractRawConstChains (guestShardAst27.map declToHOL) = guestRawConstChains27 := by
  conv => lhs; cbv
  rfl

theorem guestShard27_assignPcs :
    assignPcsPublic guestLayoutL0 2148047604 (extractFunctions (guestShardAst27.map declToHOL)) = guestFinalMetas27 := by
  conv => lhs; cbv
  rfl

theorem guestShard27_fnCheck :
    (guestShardAst27.map declToHOL).all
      (fun d => match d with | .function fi => fnCheck guestLayout guestBudget guestM fi | _ => true) = true := by
  decide_cbv

end InitECandidate.Solver.PanDirect
