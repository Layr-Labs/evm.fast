import InitECandidate.Solver.PanDirect.GuestCheckFast
import InitECandidate.Solver.PanDirect.GuestCheck30

/-!
# Guest Verification Shard 34 (`PanDirect/GuestCheck34.lean`)
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.Basis.Pure.MlString Flapjack.Pancake.PanLang
open scoped InitE.NameComputation InitECandidate.Solver.PanDirect.HoldGuestLayout

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

theorem guestShard34_kind :
    (guestShardAst34.map declToHOL).all declKindOk = true := by
  decide_cbv

theorem guestShard34_dummyMetas :
    extractDummyMetas (guestShardAst34.map declToHOL) = guestDummyMetas34 := by
  conv => lhs; cbv
  rfl

theorem guestShard34_assignPcs :
    assignPcsPublic guestLayoutL0 2148224372 (extractFunctions (guestShardAst34.map declToHOL)) = guestFinalMetas34 := by
  rw [assignPcsPublic_eq_fast]
  conv => lhs; arg 3; cbv
  rfl

theorem guestShard34_fnCheck :
    (guestShardAst34.map declToHOL).all
      (fun d => match d with | .function fi => fnCheck guestLayout guestBudget guestM fi | _ => true) = true := by
  simp only [fnCheck_eq_fast]
  conv => lhs; arg 1; cbv
  rfl

end InitECandidate.Solver.PanDirect
