import InitECandidate.Solver.Rlp.TwS2
import InitECandidate.Solver.Walk.HFind
import InitECandidate.Solver.Improvements.CompactCostReplay

/-!
# Witness-state reads over the short `trie_lookup` price

`Rlp.tl_callee2` prices `trie_lookup` at `tlP2` ≈ 3.7e19 (the walk's `memeq` calls compare at
most 64 nibbles), where the walk table had 6.1e23. Replaying the three callers of the
account read over that price:

* `ws_account_leaf` (`keccak256(addr, 20, h)`, `trie_lookup`);
* `ws_get_account_optional` (`ws_account_leaf`, `alloc`, `decode_account_from_leaf`);
* `ws_storage_root_of` (`ws_get_account_optional`).

`sufRows` holds the callee prices of the storage read suffix of `ws_get_storage`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Band3
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open AcceptedCostOverrideRules

private theorem hd_cost {σ : Type} {f : MlS} {B : Nat} (h : InitECandidate.Solver.Walk.hFind f = some B) :
    CalleeCost σ guestCtx f B := InitECandidate.Solver.Walk.hFind_cost h

def leafRows : TblState :=
  ([(nm "heap_mark", 0), (nm "alloc", 2), (nm "keccak256", 3154393236879211233689),
    (nm "trie_lookup", InitECandidate.Solver.Rlp.tlP2), (nm "heap_release", 0)], [], [])

theorem leafRows_sound {σ : Type} : StateSound σ guestCtx leafRows :=
  overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound
    stateSound_empty
    (CompactCostReplay.accepted (f := nm "heap_release") (B := 0) (by decide_cbv)))
    InitECandidate.Solver.Rlp.tl_callee2)
    (hd_cost (f := nm "keccak256") (B := 3154393236879211233689) (by decide_cbv)))
    (CompactCostReplay.accepted (f := nm "alloc") (B := 2) (by decide_cbv)))
    (CompactCostReplay.accepted (f := nm "heap_mark") (B := 0) (by decide_cbv))

abbrev leafP : Nat := 3191359942021324278082

theorem leaf_cost {σ : Type} : CalleeCost σ guestCtx (nm "ws_account_leaf") leafP :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_ws_account_leaf) leafRows_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 365) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)

def gaoRows : TblState :=
  ([(nm "ws_account_leaf", leafP), (nm "alloc", 2),
    (nm "decode_account_from_leaf", 36893631187009964729)], [], [])

theorem gaoRows_sound {σ : Type} : StateSound σ guestCtx gaoRows :=
  overrideCost_sound (overrideCost_sound (overrideCost_sound stateSound_empty
    (hd_cost (f := nm "decode_account_from_leaf") (B := 36893631187009964729) (by decide_cbv)))
    (CompactCostReplay.accepted (f := nm "alloc") (B := 2) (by decide_cbv)))
    leaf_cost

abbrev gaoP : Nat := 3228253573208334242816

theorem gao_cost {σ : Type} : CalleeCost σ guestCtx (nm "ws_get_account_optional") gaoP :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_ws_get_account_optional)
    gaoRows_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 366) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)

def rootRows : TblState := ([(nm "ws_get_account_optional", gaoP)], [], [])

theorem rootRows_sound {σ : Type} : StateSound σ guestCtx rootRows :=
  overrideCost_sound stateSound_empty gao_cost

abbrev rootP : Nat := 3228253573208334242817

theorem root_cost {σ : Type} : CalleeCost σ guestCtx (nm "ws_storage_root_of") rootP :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_ws_storage_root_of)
    rootRows_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 367) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)

/-- Callee prices of `ws_get_storage`'s suffix (`keccak256(key, 32, h)`, `trie_lookup`, ...). -/
def sufRows : TblState :=
  ([(nm "heap_mark", 0), (nm "alloc", 2), (nm "keccak256", 3154393236879211233689),
    (nm "trie_lookup", InitECandidate.Solver.Rlp.tlP2), (nm "heap_release", 0),
    (nm "rlp_decode_fully", 25838523259148), (nm "u256_from_be", 34359738381)], [], [])

theorem sufRows_sound {σ : Type} : StateSound σ guestCtx sufRows :=
  overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound
    (overrideCost_sound (overrideCost_sound stateSound_empty
    (hd_cost (f := nm "u256_from_be") (B := 34359738381) (by decide_cbv)))
    (hd_cost (f := nm "rlp_decode_fully") (B := 25838523259148) (by decide_cbv)))
    (CompactCostReplay.accepted (f := nm "heap_release") (B := 0) (by decide_cbv)))
    InitECandidate.Solver.Rlp.tl_callee2)
    (hd_cost (f := nm "keccak256") (B := 3154393236879211233689) (by decide_cbv)))
    (CompactCostReplay.accepted (f := nm "alloc") (B := 2) (by decide_cbv)))
    (CompactCostReplay.accepted (f := nm "heap_mark") (B := 0) (by decide_cbv))

end InitECandidate.Solver.Band3

#print axioms InitECandidate.Solver.Band3.root_cost
