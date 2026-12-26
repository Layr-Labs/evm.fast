import InitECandidate.Solver.PanDirect.GuestLayout
import InitECandidate.Solver.PanDirect.GuestCheck24

/-!
# Guest Verification Shard 30 (`PanDirect/GuestCheck30.lean`)
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.Basis.Pure.MlString Flapjack.Pancake.PanLang
open scoped InitE.NameComputation InitECandidate.Solver.PanDirect.HoldGuestLayout

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

theorem guestShard30_kind :
    (guestShardAst30.map declToHOL).all declKindOk = true := by
  decide_cbv

theorem guestShard30_dummyMetas :
    extractDummyMetas (guestShardAst30.map declToHOL) = guestDummyMetas30 := by
  conv => lhs; cbv
  rfl

theorem guestShard30_constChains :
    extractRawConstChains (guestShardAst30.map declToHOL) = guestRawConstChains30 := by
  conv => lhs; cbv
  rfl

theorem guestShard30_assignPcs :
    assignPcsPublic guestLayoutL0 2148125700 (extractFunctions (guestShardAst30.map declToHOL)) = guestFinalMetas30 := by
  conv => lhs; cbv
  rfl

theorem guestShard30_fnCheck :
    (guestShardAst30.map declToHOL).all
      (fun d => match d with | .function fi => fnCheck guestLayout guestBudget guestM fi | _ => true) = true := by
  decide_cbv

end InitECandidate.Solver.PanDirect
