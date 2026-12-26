import InitECandidate.Solver.Divm.Blob6
import InitECandidate.Solver.Tight2.BlobTight
import InitECandidate.Solver.Tight.KeccakFast
import InitECandidate.Solver.Tight2.KeccakInitFast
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
  ([(nm "calculate_blob_gas_price", Tight2.bCalcBlobTight),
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
    Tight2.calc_blob_cost_tight

abbrev bCalcExcessBlobGasFast : Nat := Tight2.bCalcBlobTight + 18446744073709551641

theorem calculate_excess_blob_gas_cost {σ : Type} :
    CalleeCost σ guestCtx (nm "calculate_excess_blob_gas") bCalcExcessBlobGasFast :=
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
  ([(nm "calculate_excess_blob_gas", bCalcExcessBlobGasFast),
    (nm "calculate_base_fee_per_gas", 18446744073709555373),
    (nm "u256_eq", 0),
    (nm "u256_is_zero", 0),
    (nm "memeq", 9663676429),
    (nm "heap_mark", 0),
    (nm "alloc", 2),
    (nm "keccak256", Tight.KeccakFast.bKeccakFast),
    (nm "heap_release", 0),
    (nm "header_hash", Tight2.KeccakInitFast.headerHashPrice)], [], [])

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
                      Tight2.KeccakInitFast.header_hash_cost)
                    (Walk.hFind23_cost (f := nm "heap_release") (B := 0) (by decide_cbv)))
                  Tight.KeccakFast.keccak256_cost_fast)
                (Walk.hFind23_cost (f := nm "alloc") (B := 2) (by decide_cbv)))
              (Walk.hFind23_cost (f := nm "heap_mark") (B := 0) (by decide_cbv)))
            (Walk.hFind23_cost (f := nm "memeq") (B := 9663676429) (by decide_cbv)))
          (Walk.hFind23_cost (f := nm "u256_is_zero") (B := 0) (by decide_cbv)))
        (Walk.hFind23_cost (f := nm "u256_eq") (B := 0) (by decide_cbv)))
      calculate_base_fee_per_gas_cost)
    calculate_excess_blob_gas_cost

abbrev vhdPrice : Nat := 18446744102700584675 + bCalcExcessBlobGasFast + Tight.KeccakFast.bKeccakFast + Tight2.KeccakInitFast.headerHashPrice

theorem validate_header_cost {σ : Type} :
    CalleeCost σ guestCtx (nm "validate_header") vhdPrice :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_validate_header) vhd_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 239) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)

#print axioms validate_header_cost

end InitECandidate.Solver.Divm.Vhd
