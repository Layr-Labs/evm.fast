import InitECandidate.Solver.PanDirect.GuestLayout
import InitECandidate.Solver.PanDirect.GuestCheck1

/-!
# Guest Verification Shard 7 (`PanDirect/GuestCheck7.lean`)
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.Basis.Pure.MlString Flapjack.Pancake.PanLang
open scoped InitE.NameComputation InitECandidate.Solver.PanDirect.HoldGuestLayout

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

theorem guestShard7_kind :
    (guestShardAst7.map declToHOL).all declKindOk = true := by
  decide_cbv

theorem guestShard7_dummyMetas :
    extractDummyMetas (guestShardAst7.map declToHOL) = guestDummyMetas7 := by
  conv => lhs; cbv
  rfl

theorem guestShard7_constChains :
    extractRawConstChains (guestShardAst7.map declToHOL) = guestRawConstChains7 := by
  conv => lhs; cbv
  rfl

theorem guestShard7_assignPcs :
    assignPcsPublic guestLayoutL0 2147649896 (extractFunctions (guestShardAst7.map declToHOL)) = guestFinalMetas7 := by
  conv => lhs; cbv
  rfl

theorem guestShard7_fnCheck :
    (guestShardAst7.map declToHOL).all
      (fun d => match d with | .function fi => fnCheck guestLayout guestBudget guestM fi | _ => true) = true := by
  decide_cbv

end InitECandidate.Solver.PanDirect
