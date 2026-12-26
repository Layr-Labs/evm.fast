import InitECandidate.Solver.PanDirect.GuestLayout
import InitECandidate.Solver.PanDirect.GuestCheck7

/-!
# Guest Verification Shard 13 (`PanDirect/GuestCheck13.lean`)
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.Basis.Pure.MlString Flapjack.Pancake.PanLang
open scoped InitE.NameComputation InitECandidate.Solver.PanDirect.HoldGuestLayout

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

theorem guestShard13_kind :
    (guestShardAst13.map declToHOL).all declKindOk = true := by
  decide_cbv

theorem guestShard13_dummyMetas :
    extractDummyMetas (guestShardAst13.map declToHOL) = guestDummyMetas13 := by
  conv => lhs; cbv
  rfl

theorem guestShard13_constChains :
    extractRawConstChains (guestShardAst13.map declToHOL) = guestRawConstChains13 := by
  conv => lhs; cbv
  rfl

theorem guestShard13_assignPcs :
    assignPcsPublic guestLayoutL0 2147747816 (extractFunctions (guestShardAst13.map declToHOL)) = guestFinalMetas13 := by
  conv => lhs; cbv
  rfl

theorem guestShard13_fnCheck :
    (guestShardAst13.map declToHOL).all
      (fun d => match d with | .function fi => fnCheck guestLayout guestBudget guestM fi | _ => true) = true := by
  decide_cbv

end InitECandidate.Solver.PanDirect
