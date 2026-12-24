import InitECandidate.Solver.PanDirect.GuestCheckFast
import InitECandidate.Solver.PanDirect.GuestCheck11

/-!
# Guest Verification Shard 15 (`PanDirect/GuestCheck15.lean`)
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.Basis.Pure.MlString Flapjack.Pancake.PanLang
open scoped InitE.NameComputation InitECandidate.Solver.PanDirect.HoldGuestLayout

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

theorem guestShard15_kind :
    (guestShardAst15.map declToHOL).all declKindOk = true := by
  decide_cbv

theorem guestShard15_dummyMetas :
    extractDummyMetas (guestShardAst15.map declToHOL) = guestDummyMetas15 := by
  conv => lhs; cbv
  rfl

theorem guestShard15_assignPcs :
    assignPcsPublic guestLayoutL0 2147780248 (extractFunctions (guestShardAst15.map declToHOL)) = guestFinalMetas15 := by
  rw [assignPcsPublic_eq_fast]
  conv => lhs; arg 3; cbv
  rfl

theorem guestShard15_fnCheck :
    (guestShardAst15.map declToHOL).all
      (fun d => match d with | .function fi => fnCheck guestLayout guestBudget guestM fi | _ => true) = true := by
  simp only [fnCheck_eq_fast]
  conv => lhs; arg 1; cbv
  rfl

end InitECandidate.Solver.PanDirect
