import InitECandidate.Solver.Divm.Blob6
import InitECandidate.Solver.Walk.HFind23

/-!
# Tight `validate_header` cost via `CompactCostReplay`

Uses `Divm.Blob6.u256_div_cost` (`931`), `Divm.Blob6.calculate_blob_gas_price_cost` (`1.77e22`),
and `Walk.hFind23_cost` (`keccak256`, `header_hash`, `memeq`, etc.) to drop `validate_header`
from `8.17 × 10^39` to `2.41 × 10^22`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Divm.Vhd
open Flapjack Flapjack.PanSemStateFiniteExact
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open AcceptedCostOverrideRules

private def ebgTbl : TblState :=
  ([(nm "calculate_blob_gas_price", 17745767798908588656499),
    (nm "u256_from_word", 0),
    (nm "u256_mul", 7),
    (nm "u256_gt", 1),
    (nm "udiv", 18446744073709551619)], [], [])

private theorem ebg_sound {σ : Type} : StateSound σ guestCtx ebgTbl :=
  overrideCost_sound
    (overrideCost_sound
      (overrideCost_sound
        (overrideCost_sound
          (overrideCost_sound stateSound_empty
            (Walk.hFind23_cost (f := nm "udiv") (B := 18446744073709551619) (by decide_cbv)))
          (Walk.hFind23_cost (f := nm "u256_gt") (B := 1) (by decide_cbv)))
        (Walk.hFind23_cost (f := nm "u256_mul") (B := 7) (by decide_cbv)))
      (Walk.hFind23_cost (f := nm "u256_from_word") (B := 0) (by decide_cbv)))
    Blob6.calculate_blob_gas_price_cost

theorem calculate_excess_blob_gas_cost {σ : Type} :
    CalleeCost σ guestCtx (nm "calculate_excess_blob_gas") 17764214542982298208140 :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_calculate_excess_blob_gas) ebg_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 234) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)

private def bfgTbl : TblState :=
  ([(nm "check_gas_limit", 18446744073709551620),
    (nm "u256_from_word", 0),
    (nm "u256_mul", 7),
    (nm "u256_div", 931),
    (nm "u256_is_zero", 0),
    (nm "u256_add", 0),
    (nm "u256_sub", 0)], [], [])

private theorem bfg_sound {σ : Type} : StateSound σ guestCtx bfgTbl :=
  overrideCost_sound
    (overrideCost_sound
      (overrideCost_sound
        (overrideCost_sound
          (overrideCost_sound
            (overrideCost_sound
              (overrideCost_sound stateSound_empty
                (Walk.hFind23_cost (f := nm "u256_sub") (B := 0) (by decide_cbv)))
              (Walk.hFind23_cost (f := nm "u256_add") (B := 0) (by decide_cbv)))
            (Walk.hFind23_cost (f := nm "u256_is_zero") (B := 0) (by decide_cbv)))
          Blob6.u256_div_cost)
        (Walk.hFind23_cost (f := nm "u256_mul") (B := 7) (by decide_cbv)))
      (Walk.hFind23_cost (f := nm "u256_from_word") (B := 0) (by decide_cbv)))
    (Walk.hFind23_cost (f := nm "check_gas_limit") (B := 18446744073709551620) (by decide_cbv))

theorem calculate_base_fee_per_gas_cost {σ : Type} :
    CalleeCost σ guestCtx (nm "calculate_base_fee_per_gas") 18446744073709555373 :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_calculate_base_fee_per_gas) bfg_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 236) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)

private def vhdTbl : TblState :=
  ([(nm "calculate_excess_blob_gas", 17764214542982298208140),
    (nm "calculate_base_fee_per_gas", 18446744073709555373),
    (nm "u256_eq", 0),
    (nm "u256_is_zero", 0),
    (nm "memeq", 9663676429),
    (nm "heap_mark", 0),
    (nm "alloc", 2),
    (nm "keccak256", 3154393236879211233689),
    (nm "heap_release", 0),
    (nm "header_hash", 3154393237995902732899)], [], [])

private theorem vhd_sound {σ : Type} : StateSound σ guestCtx vhdTbl :=
  overrideCost_sound
    (overrideCost_sound
      (overrideCost_sound
        (overrideCost_sound
          (overrideCost_sound
            (overrideCost_sound
              (overrideCost_sound
                (overrideCost_sound
                  (overrideCost_sound
                    (overrideCost_sound stateSound_empty
                      (Walk.hFind23_cost (f := nm "header_hash") (B := 3154393237995902732899) (by decide_cbv)))
                    (Walk.hFind23_cost (f := nm "heap_release") (B := 0) (by decide_cbv)))
                  (Walk.hFind23_cost (f := nm "keccak256") (B := 3154393236879211233689) (by decide_cbv)))
                (Walk.hFind23_cost (f := nm "alloc") (B := 2) (by decide_cbv)))
              (Walk.hFind23_cost (f := nm "heap_mark") (B := 0) (by decide_cbv)))
            (Walk.hFind23_cost (f := nm "memeq") (B := 9663676429) (by decide_cbv)))
          (Walk.hFind23_cost (f := nm "u256_is_zero") (B := 0) (by decide_cbv)))
        (Walk.hFind23_cost (f := nm "u256_eq") (B := 0) (by decide_cbv)))
      calculate_base_fee_per_gas_cost)
    calculate_excess_blob_gas_cost

abbrev vhdPrice : Nat := 24091447761960112759403

theorem validate_header_cost {σ : Type} :
    CalleeCost σ guestCtx (nm "validate_header") vhdPrice :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_validate_header) vhd_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 239) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)

#print axioms validate_header_cost

end InitECandidate.Solver.Divm.Vhd
