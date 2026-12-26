import InitECandidate.Solver.PanDirect.GuestLayout
import InitECandidate.Solver.PanDirect.GuestCheck20

/-!
# Guest Verification Shard 26 (`PanDirect/GuestCheck26.lean`)
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.Basis.Pure.MlString Flapjack.Pancake.PanLang
open scoped InitE.NameComputation InitECandidate.Solver.PanDirect.HoldGuestLayout

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

theorem guestShard26_kind :
    (guestShardAst26.map declToHOL).all declKindOk = true := by
  decide_cbv

theorem guestShard26_dummyMetas :
    extractDummyMetas (guestShardAst26.map declToHOL) = guestDummyMetas26 := by
  conv => lhs; cbv
  rfl

theorem guestShard26_constChains :
    extractRawConstChains (guestShardAst26.map declToHOL) = guestRawConstChains26 := by
  conv => lhs; cbv
  rfl

theorem guestShard26_assignPcs :
    assignPcsPublic guestLayoutL0 2148026324 (extractFunctions (guestShardAst26.map declToHOL)) = guestFinalMetas26 := by
  conv => lhs; cbv
  rfl

theorem guestShard26_fnCheck :
    (guestShardAst26.map declToHOL).all
      (fun d => match d with | .function fi => fnCheck guestLayout guestBudget guestM fi | _ => true) = true := by
  decide_cbv

end InitECandidate.Solver.PanDirect
