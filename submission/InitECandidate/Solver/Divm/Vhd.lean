import InitECandidate.Solver.Divm.Blob6
import InitECandidate.Solver.Divm.BlobFast
import InitECandidate.Solver.Walk.HFind23
import InitECandidate.Solver.Tight.Find
import InitECandidate.Solver.Tight.KeccakFast

/-!
# Tight `validate_header` cost via `CompactCostReplay`

Uses `Divm.Blob6.u256_div_cost` (`931`), `Divm.BlobFast.calc_blob_cost_fast`,
`Tight.KeccakFast.keccak256_cost_fast`, and a tight replay of `header_hash` to drop
`validate_header` from `8.17 × 10^39` to `1.02 × 10^21`.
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
  ([(nm "calculate_blob_gas_price", BlobFast.bCalcBlobFast),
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
    BlobFast.calc_blob_cost_fast

theorem calculate_excess_blob_gas_cost {σ : Type} :
    CalleeCost σ guestCtx (nm "calculate_excess_blob_gas") 18448859534081402268 :=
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

private def hhTbl : TblState :=
  ([(nm "heap_mark", 0),
    (nm "encode_header", 977677438105629491966),
    (nm "keccak256", InitECandidate.Solver.Tight.KeccakFast.bKeccakFast),
    (nm "heap_release", 0)], [], [])

private theorem hh_sound {σ : Type} : StateSound σ guestCtx hhTbl :=
  overrideCost_sound
    (overrideCost_sound
      (overrideCost_sound
        (overrideCost_sound stateSound_empty
          (Walk.hFind23_cost (f := nm "heap_release") (B := 0) (by decide_cbv)))
        InitECandidate.Solver.Tight.KeccakFast.keccak256_cost_fast)
      (InitECandidate.Solver.Tight.tFind_cost
        (f := nm "encode_header") (B := 977677438105629491966) (by decide_cbv)))
    (Walk.hFind23_cost (f := nm "heap_mark") (B := 0) (by decide_cbv))

abbrev hhPrice : Nat := 977677438156474375060

theorem header_hash_cost {σ : Type} :
    CalleeCost σ guestCtx (nm "header_hash") hhPrice :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_header_hash) hh_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 230) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)

private def vhdTbl : TblState :=
  ([(nm "calculate_excess_blob_gas", 18448859534081402268),
    (nm "calculate_base_fee_per_gas", 18446744073709555373),
    (nm "u256_eq", 0),
    (nm "u256_is_zero", 0),
    (nm "memeq", 9663676429),
    (nm "heap_mark", 0),
    (nm "alloc", 2),
    (nm "keccak256", InitECandidate.Solver.Tight.KeccakFast.bKeccakFast),
    (nm "heap_release", 0),
    (nm "header_hash", hhPrice)], [], [])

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
                    (overrideCost_sound stateSound_empty header_hash_cost)
                    (Walk.hFind23_cost (f := nm "heap_release") (B := 0) (by decide_cbv)))
                  InitECandidate.Solver.Tight.KeccakFast.keccak256_cost_fast)
                (Walk.hFind23_cost (f := nm "alloc") (B := 2) (by decide_cbv)))
              (Walk.hFind23_cost (f := nm "heap_mark") (B := 0) (by decide_cbv)))
            (Walk.hFind23_cost (f := nm "memeq") (B := 9663676429) (by decide_cbv)))
          (Walk.hFind23_cost (f := nm "u256_is_zero") (B := 0) (by decide_cbv)))
        (Walk.hFind23_cost (f := nm "u256_eq") (B := 0) (by decide_cbv)))
      calculate_base_fee_per_gas_cost)
    calculate_excess_blob_gas_cost

abbrev vhdPrice : Nat := 1014573041844101245093

theorem validate_header_cost {σ : Type} :
    CalleeCost σ guestCtx (nm "validate_header") vhdPrice :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_validate_header) vhd_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 239) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)

#print axioms validate_header_cost

end InitECandidate.Solver.Divm.Vhd
