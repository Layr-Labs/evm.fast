import InitECandidate.Solver.PanDirect.GuestLayout
import InitECandidate.Solver.PanDirect.GuestCheck19

/-!
# Guest Verification Shard 25 (`PanDirect/GuestCheck25.lean`)
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.Basis.Pure.MlString Flapjack.Pancake.PanLang
open scoped InitE.NameComputation InitECandidate.Solver.PanDirect.HoldGuestLayout

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

theorem guestShard25_kind :
    (guestShardAst25.map declToHOL).all declKindOk = true := by
  decide_cbv

theorem guestShard25_dummyMetas :
    extractDummyMetas (guestShardAst25.map declToHOL) = guestDummyMetas25 := by
  conv => lhs; cbv
  rfl

theorem guestShard25_constChains :
    extractRawConstChains (guestShardAst25.map declToHOL) = guestRawConstChains25 := by
  conv => lhs; cbv
  rfl

theorem guestShard25_assignPcs :
    assignPcsPublic guestLayoutL0 2147994632 (extractFunctions (guestShardAst25.map declToHOL)) = guestFinalMetas25 := by
  conv => lhs; cbv
  rfl

theorem guestShard25_fnCheck :
    (guestShardAst25.map declToHOL).all
      (fun d => match d with | .function fi => fnCheck guestLayout guestBudget guestM fi | _ => true) = true := by
  decide_cbv

end InitECandidate.Solver.PanDirect
