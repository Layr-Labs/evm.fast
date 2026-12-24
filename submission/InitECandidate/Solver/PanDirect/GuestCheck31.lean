import InitECandidate.Solver.PanDirect.GuestCheckFast
import InitECandidate.Solver.PanDirect.GuestCheck27

/-!
# Guest Verification Shard 31 (`PanDirect/GuestCheck31.lean`)
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.Basis.Pure.MlString Flapjack.Pancake.PanLang
open scoped InitE.NameComputation InitECandidate.Solver.PanDirect.HoldGuestLayout

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

theorem guestShard31_kind :
    (guestShardAst31.map declToHOL).all declKindOk = true := by
  decide_cbv

theorem guestShard31_dummyMetas :
    extractDummyMetas (guestShardAst31.map declToHOL) = guestDummyMetas31 := by
  conv => lhs; cbv
  rfl

theorem guestShard31_assignPcs :
    assignPcsPublic guestLayoutL0 2148150192 (extractFunctions (guestShardAst31.map declToHOL)) = guestFinalMetas31 := by
  rw [assignPcsPublic_eq_fast]
  conv => lhs; arg 3; cbv
  rfl

theorem guestShard31_fnCheck :
    (guestShardAst31.map declToHOL).all
      (fun d => match d with | .function fi => fnCheck guestLayout guestBudget guestM fi | _ => true) = true := by
  simp only [fnCheck_eq_fast]
  conv => lhs; arg 1; cbv
  rfl

end InitECandidate.Solver.PanDirect
