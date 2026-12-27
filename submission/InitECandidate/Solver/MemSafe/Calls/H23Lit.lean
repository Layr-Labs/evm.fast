import InitECandidate.Solver.Walk.HFind23

/-!
# Batched `Walk.HChunk.hd23I.1` Lookups for `MemSafe/Calls/{HOc,HCc,HDc,HSc}`

Minimal-import leaf module so all 17 call-opcode helper costs are checked once via
`decide_cbv` instead of repeating 88 separate `Walk.hFind23_cost (by decide_cbv)` calls
across `HOc`, `HCc`, `HDc`, and `HSc`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.MemSafe.Calls
open Flapjack.Pancake.PanLang (MlS)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

def callsH23Pairs : List (MlS × Nat) :=
  [(nm "sat_word", 0), (nm "stack_pop", 0), (nm "stack_push", 9663676433),
   (nm "set_retdata", 9663676433), (nm "credit_state_gas_refund", 1),
   (nm "u256_lt", 0), (nm "pc_add", 0), (nm "calculate_message_call_gas", 4),
   (nm "charge_gas", 0), (nm "extend_memory", 19327352863),
   (nm "charge_state_gas", 1), (nm "warm_address", 180388626655),
   (nm "extend_memory_cost2", 42), (nm "is_warm_address", 44023414833),
   (nm "add_sat", 0), (nm "u256_is_zero", 0), (nm "to_address_masked", 9)]

private def checkCallsH23 (t : List (MlS × Nat)) (ps : List (MlS × Nat)) : Bool :=
  ps.all (fun p => t.lookup p.1 == some p.2)

private theorem callsH23_all :
    checkCallsH23 InitECandidate.Solver.Walk.HChunk.hd23I.1 callsH23Pairs = true := by
  decide_cbv

theorem callsH23_cost {σ : Type} {f : MlS} {B : Nat}
    (h : (f, B) ∈ callsH23Pairs := by decide) : CalleeCost σ guestCtx f B :=
  InitECandidate.Solver.Walk.hFind23_cost
    (beq_iff_eq.mp (List.all_eq_true.mp callsH23_all (f, B) h))

end InitECandidate.Solver.MemSafe.Calls
