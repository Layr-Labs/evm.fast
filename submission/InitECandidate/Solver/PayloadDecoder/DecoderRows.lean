import InitECandidate.Solver.Walk.HFind23

/-! Extract the fast `Walk.hFind23` function prices into a literal local table. -/
set_option autoImplicit false
set_option maxHeartbeats 0
set_option maxRecDepth 100000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false
namespace PayloadDecoder
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (MlS)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

def prices : List (MlS × Nat) :=
  [(nm "rlp_item",25838523259146),
   (nm "tx_fixed_bytes",25838523259147),
   (nm "tx_list_item",25838523259147),
   (nm "rlp_list_to_slices",13709535612240),
   (nm "tx_scalar_u256",25872882997530),
   (nm "tx_scalar_word",18446769912232810765),
   (nm "rlp_decode_fully",25838523259148),
   (nm "tx_bytes_item",25838523259147),
   (nm "tx_to_item",25838523259147),
   (nm "memzero",9663676429),
   (nm "memcpy",9663676429),
   (nm "alloc",2)]

private theorem prices_in_hd23 :
    prices.all (fun p => InitECandidate.Solver.Walk.hFind23 p.1 == some p.2) = true := by
  decide_cbv

def priceTable : TblState := (prices,[],[])

theorem prices_sound {σ : Type} : StateSound σ guestCtx priceTable := by
  refine ⟨?_, (by intro f hf; simp [priceTable] at hf), (by intro f hf; simp [priceTable] at hf)⟩
  intro name B h
  have mem := lookup_mem h
  have hok := List.all_eq_true.mp prices_in_hd23 (name, B) mem
  exact InitECandidate.Solver.Walk.hFind23_cost (beq_iff_eq.mp hok)

theorem tableCost {σ : Type} {f : String} {B : Nat} (h : prices.lookup (nm f) = some B) :
    CalleeCost σ guestCtx (nm f) B := calleeCost_of_tbl prices_sound.1 h

#print axioms prices_sound
end PayloadDecoder
