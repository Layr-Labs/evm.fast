import InitECandidate.Solver.MemSafe.PtC.K2

/-!
# Conditional table lookups and the normal message-call price

These lookup facts use the cost table only. The literal evaluation and the semantic
walk can therefore be checked independently until they meet in PtC.Lit.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.MemSafe.PtC
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Frames InitECandidate.Solver.MemSafe.Entry
open InitECandidate.Solver.MemSafe.Ptx InitECandidate.Solver.MemSafe.Hooks

theorem lookup_inc : Shards.finalState.1.lookup (nm "incorporate_tx_into_block") = none := by decide_cbv
theorem lookup_pmc : Shards.finalState.1.lookup (nm "process_message_call") = none := by decide_cbv

theorem tbl_inc : tbl (nm "incorporate_tx_into_block") = InitECandidate.Solver.Tight2.bIncJournal := by
  unfold tbl; rw [lookup_inc]
  simp only []
  rw [if_neg (by decide)]
  simp

theorem tbl_pmc : tbl (nm "process_message_call") = bPmc := by
  unfold tbl; rw [lookup_pmc]
  simp only []
  simp

def bPmcLit : Nat := 576803658996298257

theorem bPmc_eq : bPmc = bPmcLit := rfl

end InitECandidate.Solver.MemSafe.PtC
