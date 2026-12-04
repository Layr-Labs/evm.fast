import InitECandidate.Solver.MemSafe.Wg.Code
import InitECandidate.Solver.Tight.Analyzer
import InitECandidate.Solver.Pair.Izb
import InitECandidate.Solver.Improvements.CompactCostReplay

/-!
# `extract_deposit_data` with the memory-domain price of `is_zero_bytes`

`extract_deposit_data(data, n, out)` makes eleven calls `is_zero_bytes(data + c, 24)`. The tight
table prices `is_zero_bytes` at `2^64 + 1` (its loop counter is unbounded), so one deposit log costs
about `2.03e20` and the nested receipt/log loop of `process_general_purpose_requests` about `2.4e41`.
`Pair.izb_cost` bounds the same loop by the memory domain (`2^35 + 9` iterations, a byte load at
`p + i` in every completed iteration). Replaying `extract_deposit_data` and the inner log body
`gprS16` over that price gives `eddPrice` and `bG16N`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.MemSafe.Wg
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open AcceptedCostOverrideRules

private def eddRows : TblState :=
  ([(nm "is_zero_bytes", InitECandidate.Solver.Pair.izbPrice), (nm "memcpy", 137438953508),
    (nm "ld_be64", 1), (nm "heap_mark", 0), (nm "heap_release", 0)], [], [])

private theorem eddRows_sound {σ : Type} : StateSound σ guestCtx eddRows :=
  overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound
    stateSound_empty
    (CompactCostReplay.accepted (f := nm "heap_release") (B := 0) (by decide_cbv)))
    (CompactCostReplay.accepted (f := nm "heap_mark") (B := 0) (by decide_cbv)))
    (CompactCostReplay.accepted (f := nm "ld_be64") (B := 1) (by decide_cbv)))
    (InitECandidate.Solver.Tight.tFind_cost (by decide_cbv)))
    InitECandidate.Solver.Pair.izb_cost

abbrev eddPrice : Nat := 1065151889725

theorem edd_cost {σ : Type} : CalleeCost σ guestCtx (nm "extract_deposit_data") eddPrice :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_extract_deposit_data) eddRows_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 841) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)

private def g16Rows : TblState :=
  ([(nm "extract_deposit_data", eddPrice), (nm "memeq", 137438953508), (nm "memcpy", 137438953508),
    (nm "alloc", 2)], [], [])

private theorem g16Rows_sound {σ : Type} : StateSound σ guestCtx g16Rows :=
  overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound stateSound_empty
    (CompactCostReplay.accepted (f := nm "alloc") (B := 2) (by decide_cbv)))
    (InitECandidate.Solver.Tight.tFind_cost (by decide_cbv)))
    (InitECandidate.Solver.Tight.tFind_cost (by decide_cbv)))
    edd_cost

/-- One log of the inner loop of `process_general_purpose_requests` at the new price. -/
theorem cost_g16E {σ : Type} : Cost σ guestCtx gprS16 1477468750256 :=
  CompactCostReplay.program_cost g16Rows_sound (by decide_cbv)

end InitECandidate.Solver.MemSafe.Wg

#print axioms InitECandidate.Solver.MemSafe.Wg.cost_g16E
