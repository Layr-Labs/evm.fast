import InitECandidate.Solver.Walk.HP22
import InitECandidate.Solver.Tight.Analyzer

/-!
# Lookups in the walk-repriced table

`hFind_cost`: an entry of `HChunk.hd17` (the tight table with `htab_find_leaf` / `htab_set` bounded by the memory
domain, replayed through their 88 transitive callers; then `rlp_item_header ≤ 32` and `trie_lookup ≤ 6.1e23` (`Rlp/Hdr`, `Rlp/Tw`), replayed through 78 callers
in `HP7 … HP10`; then `rlp_list_to_slices` (`Rlp/Slices`) through 57 callers in `HP11 … HP13`; then the amortized `rlp_list_count`, `rlp_item_total_unchecked` and `rlp_list_to_slices` (`Rlp/Amort`, `Rlp/ListCount`, `Rlp/Itu`, `Rlp/Slices2`) through 74 callers in `HP14 … HP17`; then `key_to_nibbles` at the memory-domain loop bound (`Addr35`) through `compact_to_nibbles` and `_decode_step` in `HP18`; then `Addr35.costAX` (strided accesses found through expressions and declaration prefixes, downward byte stores, shift loops) over 145 functions in `HP19 … HP22`) is a callee cost.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Walk
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (MlS)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

def hFind (f : MlS) : Option Nat := HChunk.hd22.1.lookup f

theorem hFind_cost {σ : Type} {f : MlS} {B : Nat} (h : hFind f = some B) : CalleeCost σ guestCtx f B :=
  calleeCost_of_tbl (HChunk.hd22_sound (σ := σ)).1 h

def tblH (g : MlS) : Option Nat :=
  match hFind g with
  | some B => some B
  | none => Shards.finalState.1.lookup g

theorem tblH_sound {σ : Type} : TblSound σ guestCtx tblH := by
  intro g B hg
  unfold tblH at hg
  cases hf : hFind g with
  | some B' =>
    rw [hf] at hg
    cases hg
    exact hFind_cost hf
  | none =>
    rw [hf] at hg
    exact (Shards.finalState_sound_guest (σ := σ)).1 g B hg

def costFinH (p : Flapjack.Pancake.PanLang.ProgHOL 64) : Option Nat :=
  costA tblH (fun g => Shards.finalState.2.1.contains g)
    (fun g => (Shards.finalState.2.1.contains g || Shards.finalState.2.2.contains g)) p

theorem cost_guest_costAH {σ : Type} {p : Flapjack.Pancake.PanLang.ProgHOL 64} {B : Nat} (h : costFinH p = some B) :
    Cost σ guestCtx p B := by
  obtain ⟨-, hef, hefz⟩ := Shards.finalState_sound_guest (σ := σ)
  have hefz' : ∀ g, (Shards.finalState.2.1.contains g || Shards.finalState.2.2.contains g) = true →
      EfArgZero σ guestCtx.code g 1 := by
    intro g hg
    rcases Bool.or_eq_true_iff.mp hg with hg | hg
    · exact efArgZero_of_ef hef hg 1
    · exact hefz g hg
  exact costA_sound tblH_sound hef hefz' guestCtx_bounded (Arith.guestArithTbls guestCtx_code)
    (InitECandidate.Solver.Spec.p256Rule guestCtx_code) p B h

end InitECandidate.Solver.Walk
