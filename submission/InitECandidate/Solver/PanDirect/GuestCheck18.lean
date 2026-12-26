import InitECandidate.Solver.PanDirect.GuestLayout
import InitECandidate.Solver.PanDirect.GuestCheck12

/-!
# Guest Verification Shard 18 (`PanDirect/GuestCheck18.lean`)
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.Basis.Pure.MlString Flapjack.Pancake.PanLang
open scoped InitE.NameComputation InitECandidate.Solver.PanDirect.HoldGuestLayout

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

theorem guestShard18_kind :
    (guestShardAst18.map declToHOL).all declKindOk = true := by
  decide_cbv

theorem guestShard18_dummyMetas :
    extractDummyMetas (guestShardAst18.map declToHOL) = guestDummyMetas18 := by
  conv => lhs; cbv
  rfl

theorem guestShard18_constChains :
    extractRawConstChains (guestShardAst18.map declToHOL) = guestRawConstChains18 := by
  conv => lhs; cbv
  rfl

theorem guestShard18_assignPcs :
    assignPcsPublic guestLayoutL0 2147817096 (extractFunctions (guestShardAst18.map declToHOL)) = guestFinalMetas18 := by
  conv => lhs; cbv
  rfl

theorem guestShard18_fnCheck :
    (guestShardAst18.map declToHOL).all
      (fun d => match d with | .function fi => fnCheck guestLayout guestBudget guestM fi | _ => true) = true := by
  decide_cbv

end InitECandidate.Solver.PanDirect
