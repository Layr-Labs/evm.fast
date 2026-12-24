import InitECandidate.Solver.PanDirect.GuestCheckFast
import InitECandidate.Solver.PanDirect.GuestCheck28

/-!
# Guest Verification Shard 32 (`PanDirect/GuestCheck32.lean`)
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.Basis.Pure.MlString Flapjack.Pancake.PanLang
open scoped InitE.NameComputation InitECandidate.Solver.PanDirect.HoldGuestLayout

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

theorem guestShard32_kind :
    (guestShardAst32.map declToHOL).all declKindOk = true := by
  decide_cbv

theorem guestShard32_dummyMetas :
    extractDummyMetas (guestShardAst32.map declToHOL) = guestDummyMetas32 := by
  conv => lhs; cbv
  rfl

theorem guestShard32_assignPcs :
    assignPcsPublic guestLayoutL0 2148174440 (extractFunctions (guestShardAst32.map declToHOL)) = guestFinalMetas32 := by
  rw [assignPcsPublic_eq_fast]
  conv => lhs; arg 3; cbv
  rfl

theorem guestShard32_fnCheck :
    (guestShardAst32.map declToHOL).all
      (fun d => match d with | .function fi => fnCheck guestLayout guestBudget guestM fi | _ => true) = true := by
  simp only [fnCheck_eq_fast]
  conv => lhs; arg 1; cbv
  rfl

end InitECandidate.Solver.PanDirect
