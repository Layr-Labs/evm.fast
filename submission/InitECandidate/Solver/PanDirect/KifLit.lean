import InitECandidate.Solver.Tight2.KeccakInitFast

/-!
# Closed-Form `KeccakInitFast` Prices (`PanDirect/KifLit.lean`)

Isolated leaf module (no `GuestCheck` import) so `decide_cbv` evaluates
`Tight2.KeccakInitFast.state.1` once in a minimal environment (~23 s).
-/

namespace InitECandidate.Solver.PanDirect

open Flapjack.Pancake.PanLang (MlS)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

private def checkKIF3 (t : List (MlS × Nat)) : Bool :=
  (t.lookup (nm "mpt_init")).getD 0 == 101689766197 &&
  (t.lookup (nm "evm_init")).getD 0 == 18446744143881787591 &&
  (t.lookup (nm "header_hash")).getD 0 == 1167536382300

private theorem all_kif3 :
    checkKIF3 InitECandidate.Solver.Tight2.KeccakInitFast.state.1 = true := by
  decide_cbv

theorem mptInitPrice_eq :
    InitECandidate.Solver.Tight2.KeccakInitFast.mptInitPrice = 101689766197 :=
  beq_iff_eq.mp (Bool.and_eq_true _ _ |>.mp (Bool.and_eq_true _ _ |>.mp all_kif3).1).1

theorem evmInitPrice_eq :
    InitECandidate.Solver.Tight2.KeccakInitFast.evmInitPrice = 18446744143881787591 :=
  beq_iff_eq.mp (Bool.and_eq_true _ _ |>.mp (Bool.and_eq_true _ _ |>.mp all_kif3).1).2

theorem headerHashPrice_eq :
    InitECandidate.Solver.Tight2.KeccakInitFast.headerHashPrice = 1167536382300 :=
  beq_iff_eq.mp (Bool.and_eq_true _ _ |>.mp all_kif3).2

end InitECandidate.Solver.PanDirect
