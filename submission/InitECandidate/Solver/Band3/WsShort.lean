import InitECandidate.Solver.Rlp.TwS2
import InitECandidate.Solver.Walk.HFind
import InitECandidate.Solver.Keccak.Bloom
import InitECandidate.Solver.Band3.DecAcct
import InitECandidate.Solver.Improvements.CompactCostReplay

/-!
# Witness-state reads over short `trie_lookup` and short `keccak256`

* `Rlp.tl_callee2` prices `trie_lookup` at `tlP2 ≈ 7.33 × 10^16` (using `Walk.hFind` for
  `key_to_nibbles` and `KeyL.memeq_small` inside `trie_walk`).
* `leaf_cost` prices `ws_account_leaf` with `Keccak.small_callee_fast` for `keccak256(addr, 20, h)`
  (`65,729` instead of `3.15 × 10^21`), giving `leafP ≈ 7.33 × 10^16`.
* `decAcct_cost` prices `decode_account_from_leaf` by bounding its two guarded loops
  (`f0.2 ≤ 8` and `f1.2 ≤ 32`) instead of `2^64 + 1`, dropping it from `3.69 × 10^19` to
  `~1.43 × 10^14`.
* `gao_cost` (`ws_get_account_optional`) and `root_cost` (`ws_storage_root_of`) replay over
  `leaf_cost` and `decAcct_cost`, dropping `rootP` from `3.23 × 10^21` to `~7.34 × 10^16`.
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

/-! ## `ws_account_leaf` with `Keccak.small_callee_fast` -/

def leafBody : ProgHOL 64 :=
  .decCall (nm "mark") .one (nm "heap_mark") []
    (.decCall (nm "h") .one (nm "alloc") [cw 32]
      (.seq (callD (nm "keccak256") [lv (nm "addr"), cw 20, lv (nm "h")])
        (.decCall (nm "r") (.comb [.one, .one, .one]) (nm "trie_lookup")
          [.load .one (.op .add [.var .global (nm "ws"), cw 24]), lv (nm "h")]
          (.seq (callD (nm "heap_release") [lv (nm "mark")]) (.return (lv (nm "r")))))))

def params_leaf : List (MlS × ShapeHOL) := [(nm "addr", .one)]

theorem entry_leaf : fnEntry Guest.Software.guestFn_ws_account_leaf =
    (nm "ws_account_leaf", params_leaf, leafBody, .comb [.one, .one, .one]) := by
  conv => lhs; cbv
  conv => rhs; cbv

theorem code_leaf : guestCode (nm "ws_account_leaf") =
    some (params_leaf, leafBody, .comb [.one, .one, .one]) :=
  code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 365) (by decide)) ⟨_, rfl⟩
    entry_leaf

abbrev leafP : Nat :=
  1 + 0 + (1 + 2 + ((1 + Keccak.smallPFast + 0) + (1 + InitECandidate.Solver.Rlp.tlP2 + ((1 + 0 + 0) + 0))))

theorem leaf_cost {σ : Type} : CalleeCost σ guestCtx (nm "ws_account_leaf") leafP := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -⟩ := MemSafe.lookupCode_gen code_leaf hl
  refine Inv.cost_of_costP_true ?_
  unfold leafBody leafP
  have hMark : CalleeCost σ guestCtx (nm "heap_mark") 0 :=
    CompactCostReplay.accepted (f := nm "heap_mark") (B := 0) (by decide_cbv)
  have hAlloc : CalleeCost σ guestCtx (nm "alloc") 2 :=
    CompactCostReplay.accepted (f := nm "alloc") (B := 2) (by decide_cbv)
  have hRel : CalleeCost σ guestCtx (nm "heap_release") 0 :=
    CompactCostReplay.accepted (f := nm "heap_release") (B := 0) (by decide_cbv)
  refine Band.costP_decCall (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost hMark)
    (fun _ _ _ _ _ _ => trivial) (funSpec_true _) (fun _ _ _ _ _ _ _ _ _ _ _ => ?_)
  refine Band.costP_decCall (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost hAlloc)
    (fun _ _ _ _ _ _ => trivial) (funSpec_true _) (fun _ _ _ _ _ _ _ _ _ _ _ => ?_)
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_decCall InitECandidate.Solver.Rlp.tl_callee2
      (cost_seq (cost_call hRel (by intro _ _ _ _ h; cases h)) (cost_return _))))
  refine Inv.costP_callD (Keccak.small_callee_fast (σ := σ)) ?_
  rintro s _ _ vs' hvs' _
  obtain ⟨v0, r1, rfl, -, h1⟩ := evs_cons_inv hvs'
  obtain ⟨v1, r2, rfl, hv1, -⟩ := evs_cons_inv h1
  rw [ev_cw] at hv1; cases hv1
  exact ⟨BitVec.ofNat 64 20, rfl, by decide⟩

/-! ## `ws_get_account_optional` and `ws_storage_root_of` -/

def gaoRows : TblState :=
  ([(nm "ws_account_leaf", leafP), (nm "alloc", 2),
    (nm "decode_account_from_leaf", decAcctP)], [], [])

theorem gaoRows_sound {σ : Type} : StateSound σ guestCtx gaoRows :=
  overrideCost_sound (overrideCost_sound (overrideCost_sound stateSound_empty
    decAcct_cost)
    (CompactCostReplay.accepted (f := nm "alloc") (B := 2) (by decide_cbv)))
    leaf_cost

abbrev gaoP : Nat := 1 + leafP + (1 + 2 + (1 + decAcctP + 0))

theorem gao_cost {σ : Type} : CalleeCost σ guestCtx (nm "ws_get_account_optional") gaoP :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_ws_get_account_optional)
    gaoRows_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 366) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)

def rootRows : TblState := ([(nm "ws_get_account_optional", gaoP)], [], [])

theorem rootRows_sound {σ : Type} : StateSound σ guestCtx rootRows :=
  overrideCost_sound stateSound_empty gao_cost

abbrev rootP : Nat := 1 + gaoP

theorem root_cost {σ : Type} : CalleeCost σ guestCtx (nm "ws_storage_root_of") rootP :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_ws_storage_root_of)
    rootRows_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 367) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)

/-- Callee prices of `ws_get_storage`'s suffix after `keccak256`. -/
def sufTailRows : TblState :=
  ([(nm "trie_lookup", InitECandidate.Solver.Rlp.tlP2), (nm "heap_release", 0),
    (nm "rlp_decode_fully", 25838523259148), (nm "u256_from_be", 34359738381)], [], [])

theorem sufTailRows_sound {σ : Type} : StateSound σ guestCtx sufTailRows :=
  overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound stateSound_empty
    (hd_cost (f := nm "u256_from_be") (B := 34359738381) (by decide_cbv)))
    (hd_cost (f := nm "rlp_decode_fully") (B := 25838523259148) (by decide_cbv)))
    (CompactCostReplay.accepted (f := nm "heap_release") (B := 0) (by decide_cbv)))
    InitECandidate.Solver.Rlp.tl_callee2

#eval ("leafP", leafP)
#eval ("rootP", rootP)

end InitECandidate.Solver.Band3

#print axioms InitECandidate.Solver.Band3.root_cost
