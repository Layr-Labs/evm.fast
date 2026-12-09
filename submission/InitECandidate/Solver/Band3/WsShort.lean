import InitECandidate.Solver.Rlp.TwS2
import InitECandidate.Solver.Walk.HFind
import InitECandidate.Solver.Improvements.CompactCostReplay
import InitECandidate.Solver.Improvements.KeccakSmallTight

/-!
# Witness-state reads over the short `trie_lookup` price

`Rlp.tl_callee2` prices `trie_lookup` at `tlP2` ≈ 3.7e19 (the walk's `memeq` calls compare at
most 64 nibbles). The account-leaf caller uses the fixed-length Keccak proof for its
20-byte address. These prices feed the two account read callers:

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

theorem heapMarkCost {σ : Type} : CalleeCost σ guestCtx (nm "heap_mark") 0 :=
  CompactCostReplay.accepted (by decide_cbv)

theorem allocCost {σ : Type} : CalleeCost σ guestCtx (nm "alloc") 2 :=
  CompactCostReplay.accepted (by decide_cbv)

theorem heapReleaseCost {σ : Type} : CalleeCost σ guestCtx (nm "heap_release") 0 :=
  CompactCostReplay.accepted (by decide_cbv)

abbrev leafP : Nat := 36966705142113046863

private def leafBody : ProgHOL 64 :=
  .decCall (nm "mark") .one (nm "heap_mark") []
    (.decCall (nm "h") .one (nm "alloc") [cw 32]
      (.seq (callD (nm "keccak256") [lv (nm "addr"), cw 20, lv (nm "h")])
        (.decCall (nm "r") (.comb [.one, .one, .one]) (nm "trie_lookup")
          [.load .one (.op .add [.var .global (nm "ws"), cw 24]), lv (nm "h")]
          (.seq (callD (nm "heap_release") [lv (nm "mark")]) (.return (lv (nm "r")))))))

private theorem leafCode : guestCode (nm "ws_account_leaf") =
    some ([(nm "addr", .one)], leafBody, .comb [.one, .one, .one]) :=
  code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 365) (by decide)) ⟨_, rfl⟩ (by
    conv => lhs; cbv
    conv => rhs; cbv)

theorem leaf_cost {σ : Type} : CalleeCost σ guestCtx (nm "ws_account_leaf") leafP := by
  intro vs body callee rs hlookup
  obtain ⟨_, hCode⟩ := SourceCost.lookupCode_some hlookup
  rw [guestCtx_code, leafCode] at hCode
  have hbody : body = leafBody :=
    (congrArg (fun row => row.2.1) (Option.some.inj hCode)).symm
  rw [hbody]
  unfold leafBody
  have h : leafP = 1 + 0 + (1 + 2 + (2471 + (1 + Rlp.tlP2 + ((1 + 0 + 0) + 0)))) := by
    decide +kernel
  rw [h]
  exact cost_decCall heapMarkCost (cost_decCall allocCost
    (cost_seq (KeccakSmallTight.call_cost (n := 20) (by decide)) (cost_decCall Rlp.tl_callee2
      (cost_seq (cost_call (Bh := 0) heapReleaseCost (by intro _ _ _ _ hn; cases hn))
        (cost_return _)))))

def gaoRows : TblState :=
  ([(nm "ws_account_leaf", leafP), (nm "alloc", 2),
    (nm "decode_account_from_leaf", 36893631187009964729)], [], [])

theorem gaoRows_sound {σ : Type} : StateSound σ guestCtx gaoRows :=
  overrideCost_sound (overrideCost_sound (overrideCost_sound stateSound_empty
    (hd_cost (f := nm "decode_account_from_leaf") (B := 36893631187009964729) (by decide_cbv)))
    (CompactCostReplay.accepted (f := nm "alloc") (B := 2) (by decide_cbv)))
    leaf_cost

abbrev gaoP : Nat := 73860336329123011597

theorem gao_cost {σ : Type} : CalleeCost σ guestCtx (nm "ws_get_account_optional") gaoP :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_ws_get_account_optional)
    gaoRows_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 366) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)

def rootRows : TblState := ([(nm "ws_get_account_optional", gaoP)], [], [])

theorem rootRows_sound {σ : Type} : StateSound σ guestCtx rootRows :=
  overrideCost_sound stateSound_empty gao_cost

abbrev rootP : Nat := 73860336329123011598

theorem root_cost {σ : Type} : CalleeCost σ guestCtx (nm "ws_storage_root_of") rootP :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_ws_storage_root_of)
    rootRows_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 367) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)

/-- Callee prices after the fixed-size hash in the storage read. -/
def sufRows : TblState :=
  ([(nm "trie_lookup", Rlp.tlP2), (nm "heap_release", 0),
    (nm "rlp_decode_fully", 25838523259148), (nm "u256_from_be", 34359738381)], [], [])

theorem sufRows_sound {σ : Type} : StateSound σ guestCtx sufRows :=
  overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound stateSound_empty
    (hd_cost (f := nm "u256_from_be") (B := 34359738381) (by decide_cbv)))
    (hd_cost (f := nm "rlp_decode_fully") (B := 25838523259148) (by decide_cbv)))
    heapReleaseCost)
    Rlp.tl_callee2

end InitECandidate.Solver.Band3

#print axioms InitECandidate.Solver.Band3.root_cost
