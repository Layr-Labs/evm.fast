import InitECandidate.Solver.PanDirect.GuestLayout
import InitECandidate.Solver.PanDirect.GuestCheck6

/-!
# Guest Verification Shard 12 (`PanDirect/GuestCheck12.lean`)
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.Basis.Pure.MlString Flapjack.Pancake.PanLang
open scoped InitE.NameComputation InitECandidate.Solver.PanDirect.HoldGuestLayout

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

theorem guestShard12_kind :
    (guestShardAst12.map declToHOL).all declKindOk = true := by
  decide_cbv

theorem guestShard12_dummyMetas :
    extractDummyMetas (guestShardAst12.map declToHOL) = guestDummyMetas12 := by
  conv => lhs; cbv
  rfl

theorem guestShard12_constChains :
    extractRawConstChains (guestShardAst12.map declToHOL) = guestRawConstChains12 := by
  conv => lhs; cbv
  rfl

theorem guestShard12_assignPcs :
    assignPcsPublic guestLayoutL0 2147733260 (extractFunctions (guestShardAst12.map declToHOL)) = guestFinalMetas12 := by
  conv => lhs; cbv
  rfl

theorem guestShard12_fnCheck :
    (guestShardAst12.map declToHOL).all
      (fun d => match d with | .function fi => fnCheck guestLayout guestBudget guestM fi | _ => true) = true := by
  decide_cbv

end InitECandidate.Solver.PanDirect
