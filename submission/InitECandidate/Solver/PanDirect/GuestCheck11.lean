import InitECandidate.Solver.PanDirect.GuestLayout
import InitECandidate.Solver.PanDirect.GuestCheck5

/-!
# Guest Verification Shard 11 (`PanDirect/GuestCheck11.lean`)
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.Basis.Pure.MlString Flapjack.Pancake.PanLang
open scoped InitE.NameComputation InitECandidate.Solver.PanDirect.HoldGuestLayout

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

theorem guestShard11_kind :
    (guestShardAst11.map declToHOL).all declKindOk = true := by
  decide_cbv

theorem guestShard11_dummyMetas :
    extractDummyMetas (guestShardAst11.map declToHOL) = guestDummyMetas11 := by
  conv => lhs; cbv
  rfl

theorem guestShard11_constChains :
    extractRawConstChains (guestShardAst11.map declToHOL) = guestRawConstChains11 := by
  conv => lhs; cbv
  rfl

theorem guestShard11_assignPcs :
    assignPcsPublic guestLayoutL0 2147720116 (extractFunctions (guestShardAst11.map declToHOL)) = guestFinalMetas11 := by
  conv => lhs; cbv
  rfl

theorem guestShard11_fnCheck :
    (guestShardAst11.map declToHOL).all
      (fun d => match d with | .function fi => fnCheck guestLayout guestBudget guestM fi | _ => true) = true := by
  decide_cbv

end InitECandidate.Solver.PanDirect
