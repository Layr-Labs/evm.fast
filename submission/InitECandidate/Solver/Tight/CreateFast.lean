import InitECandidate.Solver.Tight.KeccakFast
import InitECandidate.Solver.Improvements.CompactCostReplay

/-!
# Fast `compute_contract_address`, `compute_create2_contract_address`, and `op_keccak`

Replays all three straight-line functions over a compact table combining
`Tight.KeccakFast.keccak256_cost_fast` (`5.084 × 10^10`) with `Walk.hFind23`,
dropping them from `3.15–6.31 × 10^21` to `~1.1–1.7 × 10^11` (`> 18 billion×` drop).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Tight.CreateFast
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (MlS)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open AcceptedCostOverrideRules

variable {σ : Type}

private def h23Pairs : List (MlS × Nat) :=
  [(nm "alloc", 2), (nm "heap_mark", 0), (nm "heap_release", 0),
   (nm "memcpy", 9663676429), (nm "rlp_encode_bytes", 44023414876),
   (nm "rlp_encode_list_header", 34359738446), (nm "rlp_encode_word", 34359738445),
   (nm "rlp_list_header_len", 67), (nm "add_sat", 0), (nm "charge_gas", 0),
   (nm "extend_memory", 19327352863), (nm "extend_memory_cost1", 20),
   (nm "pc_add", 0), (nm "sat_word", 0), (nm "stack_pop", 0),
   (nm "stack_push", 9663676433), (nm "u256_from_be", 34359738381), (nm "words_of", 2)]

private theorem h23Pairs_all :
    h23Pairs.all (fun p => Walk.hFind23 p.1 == some p.2) = true := by decide_cbv

private theorem h23_mem {f : MlS} {B : Nat} (h : (f, B) ∈ h23Pairs) : CalleeCost σ guestCtx f B :=
  Walk.hFind23_cost (beq_iff_eq.mp (List.all_eq_true.mp h23Pairs_all (f, B) h))

private def stCreate : TblState :=
  ((nm "keccak256", KeccakFast.bKeccakFast) :: h23Pairs, [], [])

private theorem stCreate_sound : StateSound σ guestCtx stCreate := by
  unfold stCreate h23Pairs
  exact overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound
    (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound
    (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound
    (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound
    (overrideCost_sound (overrideCost_sound (overrideCost_sound stateSound_empty
      (h23_mem (by decide))) (h23_mem (by decide))) (h23_mem (by decide)))
      (h23_mem (by decide))) (h23_mem (by decide))) (h23_mem (by decide)))
      (h23_mem (by decide))) (h23_mem (by decide))) (h23_mem (by decide)))
      (h23_mem (by decide))) (h23_mem (by decide))) (h23_mem (by decide)))
      (h23_mem (by decide))) (h23_mem (by decide))) (h23_mem (by decide)))
      (h23_mem (by decide))) (h23_mem (by decide))) (h23_mem (by decide)))
      KeccakFast.keccak256_cost_fast

abbrev bCcaFast : Nat := 173251451367
abbrev bC2Fast : Nat := 130680795480
abbrev bOpKeccakFast : Nat := 114195650807

theorem cca_cost_fast : CalleeCost σ guestCtx (nm "compute_contract_address") bCcaFast :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_compute_contract_address)
    stCreate_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 596) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)

theorem c2_cost_fast : CalleeCost σ guestCtx (nm "compute_create2_contract_address") bC2Fast :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_compute_create2_contract_address)
    stCreate_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 597) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)

theorem op_keccak_cost_fast : CalleeCost σ guestCtx (nm "op_keccak") bOpKeccakFast :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_op_keccak)
    stCreate_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 501) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)

#print axioms cca_cost_fast
#print axioms c2_cost_fast
#print axioms op_keccak_cost_fast

end InitECandidate.Solver.Tight.CreateFast
