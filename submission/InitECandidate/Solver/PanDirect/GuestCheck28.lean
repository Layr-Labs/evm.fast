import InitECandidate.Solver.PanDirect.GuestLayout
import InitECandidate.Solver.PanDirect.GuestCheck22

/-!
# Guest Verification Shard 28 (`PanDirect/GuestCheck28.lean`)
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.Basis.Pure.MlString Flapjack.Pancake.PanLang
open scoped InitE.NameComputation InitECandidate.Solver.PanDirect.HoldGuestLayout

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

theorem guestShard28_kind :
    (guestShardAst28.map declToHOL).all declKindOk = true := by
  decide_cbv

theorem guestShard28_dummyMetas :
    extractDummyMetas (guestShardAst28.map declToHOL) = guestDummyMetas28 := by
  conv => lhs; cbv
  rfl

theorem guestShard28_constChains :
    extractRawConstChains (guestShardAst28.map declToHOL) = guestRawConstChains28 := by
  conv => lhs; cbv
  rfl

theorem guestShard28_assignPcs :
    assignPcsPublic guestLayoutL0 2148072184 (extractFunctions (guestShardAst28.map declToHOL)) = guestFinalMetas28 := by
  conv => lhs; cbv
  rfl

theorem guestShard28_fnCheck :
    (guestShardAst28.map declToHOL).all
      (fun d => match d with | .function fi => fnCheck guestLayout guestBudget guestM fi | _ => true) = true := by
  decide_cbv

end InitECandidate.Solver.PanDirect
