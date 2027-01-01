import InitECandidate.Solver.MemSafe.PtC.PmcLit
import InitECandidate.Solver.MemSafe.Puc.Code

/-! The two conditional calls share the transaction table's absence proofs.
Separating these prices lets Lean check the literal and the semantic walk in parallel. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000
set_option linter.unusedSimpArgs false

namespace InitECandidate.Solver.MemSafe.Puc
variable {σ : Type}
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types

/-- The bound of `process_message_call` at `M = 30000002` (`hpPotMaxPure + Stage4.pmcBnFast 30000002`). -/
def bPmcP : Nat := 44059059327897205489

/-- Walk-table overrides of table entries. -/
def ovP : List (MlS × Nat) := [(nm "ext_code_of", InitECandidate.Solver.Band3.GetAcctFast.pExtCodeOf)]

/-- The bound of a callee: the table (with `ovP` and `Walk.hFind23` overrides), else the two conditional callees of `process_unchecked_system_transaction`. -/
def tblP (f : MlS) : Nat :=
  match Shards.finalState.1.lookup f with
  | some B => match ovP.lookup f with
    | some C => C
    | none => match InitECandidate.Solver.Walk.hFind23 f with
      | some B' => B'
      | none => B
  | none => if f = nm "process_message_call" then bPmcP else if f = nm "incorporate_tx_into_block" then InitECandidate.Solver.Tight2.bIncTight else 0

/-- The structural bound of a program of the spine. -/
def cbdP : ProgHOL 64 → Nat
  | .seq a b => cbdP a + cbdP b
  | .ite _ a b => max (cbdP a) (cbdP b)
  | .dec _ _ _ b => cbdP b
  | .decCall _ _ f _ k => 1 + tblP f + cbdP k
  | .call none f _ => 1 + tblP f + 0
  | .call (some (_, none)) f _ => 1 + tblP f + 0
  | p => (Wg.costFin p).getD 0

theorem tblP_inc : tblP (nm "incorporate_tx_into_block") = InitECandidate.Solver.Tight2.bIncTight := by
  unfold tblP; rw [PtC.lookup_inc]
  simp only []
  rw [if_neg (by decide)]
  simp

theorem tblP_pmc : tblP (nm "process_message_call") = bPmcP := by
  unfold tblP; rw [PtC.lookup_pmc]
  simp only []
  simp

end InitECandidate.Solver.MemSafe.Puc
