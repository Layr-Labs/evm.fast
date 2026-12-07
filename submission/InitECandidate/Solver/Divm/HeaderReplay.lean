import InitECandidate.Solver.Divm.Blob6
import InitECandidate.Solver.Walk.HFind23

/-! Replay the header caller with the accepted short division proofs and
the strided memory prices. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Divm.HeaderReplay
open Flapjack Flapjack.PanSemStateFiniteExact
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open AcceptedCostOverrideRules

private def initial : TblState :=
  overrideCost (overrideCost Walk.HChunk.hd23I (nm "u256_div") 931)
    (nm "calculate_blob_gas_price") 17745767798908588656499

private theorem initial_sound {σ : Type} : StateSound σ guestCtx initial :=
  overrideCost_sound (overrideCost_sound Walk.HChunk.hd23I_sound Blob6.u256_div_cost)
    Blob6.calculate_blob_gas_price_cost

private def callers : List String :=
  ["calculate_base_fee_per_gas", "calculate_excess_blob_gas", "validate_header"]

private def table : TblState := (ThirdNamedCostReplay.entries callers).foldl AddrX.stepX initial

private theorem table_sound {σ : Type} : StateSound σ guestCtx table :=
  AddrX.replayX_sound callers initial_sound

def bound : Nat := 10 ^ 25

private theorem price_le :
    (table.1.lookup (nm "validate_header")).any (fun price => decide (price ≤ bound)) = true := by
  decide_cbv

theorem cost {σ : Type} : CalleeCost σ guestCtx (nm "validate_header") bound := by
  cases h : table.1.lookup (nm "validate_header") with
  | none =>
    have hf : False := by simpa [h] using price_le
    exact hf.elim
  | some price =>
    have hle : price ≤ bound := by simpa [h] using price_le
    exact (calleeCost_of_tbl (table_sound (σ := σ)).1 h).mono' hle

#print axioms cost
end InitECandidate.Solver.Divm.HeaderReplay
