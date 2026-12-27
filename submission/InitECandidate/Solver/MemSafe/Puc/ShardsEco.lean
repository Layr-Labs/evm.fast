import InitECandidate.Solver.SourceCost.Shards.States

/-!
# Minimal `Shards.finalState.1` Membership for `ext_code_of` (`MemSafe/Puc/ShardsEco.lean`)

Minimal-import leaf module so `MemSafe/Puc/PucLit.lean` needs zero `decide_cbv` calls.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.MemSafe.Puc
open Flapjack.Pancake.PanLang (MlS)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

theorem eco_shards_isSome : (Shards.finalState.1.lookup (nm "ext_code_of")).isSome = true := by
  decide_cbv

end InitECandidate.Solver.MemSafe.Puc
