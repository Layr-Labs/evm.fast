import InitECandidate.Solver.PanDirect.GuestCheckFast
import InitECandidate.Solver.PanDirect.GuestCheck17

/-!
# Guest Verification Shard 21 (`PanDirect/GuestCheck21.lean`)
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.Basis.Pure.MlString Flapjack.Pancake.PanLang
open scoped InitE.NameComputation InitECandidate.Solver.PanDirect.HoldGuestLayout

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

theorem guestShard21_kind :
    (guestShardAst21.map declToHOL).all declKindOk = true := by
  decide_cbv

theorem guestShard21_dummyMetas :
    extractDummyMetas (guestShardAst21.map declToHOL) = guestDummyMetas21 := by
  conv => lhs; cbv
  rfl

theorem guestShard21_assignPcs :
    assignPcsPublic guestLayoutL0 2147873684 (extractFunctions (guestShardAst21.map declToHOL)) = guestFinalMetas21 := by
  rw [assignPcsPublic_eq_fast]
  conv => lhs; arg 3; cbv
  rfl

theorem guestShard21_fnCheck :
    (guestShardAst21.map declToHOL).all
      (fun d => match d with | .function fi => fnCheck guestLayout guestBudget guestM fi | _ => true) = true := by
  simp only [fnCheck_eq_fast]
  conv => lhs; arg 1; cbv
  rfl

end InitECandidate.Solver.PanDirect
