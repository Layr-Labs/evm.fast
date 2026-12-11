import InitECandidate.Solver.Rlp.TwFast
import InitECandidate.Solver.Band3.WsShort

/-!
# Side-channel `ws_storage_root_of` and `ws_get_storage` suffix over `Rlp.TwFast` (`WsShortFast`)

Uses `Rlp.TwFast.tl_callee_fast` (`tlPFast = 203,306,571,935,306`, **`360.5×` smaller** than `Rlp.tlP2`)
without modifying `Band3/WsShort.lean` (avoiding rebuilds of `GetAcctFast` / `DispG` / `Calls/*`).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Band3.WsShortFast
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open AcceptedCostOverrideRules

private theorem hd_cost {σ : Type} {f : MlS} {B : Nat} (h : InitECandidate.Solver.Walk.hFind f = some B) :
    CalleeCost σ guestCtx f B := InitECandidate.Solver.Walk.hFind_cost h

abbrev leafPFast : Nat :=
  1 + 0 + (1 + 2 + ((1 + Keccak.smallPFast + 0) + (1 + Rlp.TwFast.tlPFast + ((1 + 0 + 0) + 0))))

theorem leaf_cost_fast {σ : Type} : CalleeCost σ guestCtx (nm "ws_account_leaf") leafPFast := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -⟩ := MemSafe.lookupCode_gen Band3.code_leaf hl
  refine Inv.cost_of_costP_true ?_
  unfold Band3.leafBody leafPFast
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
    (Inv.costP_of_cost (cost_decCall Rlp.TwFast.tl_callee_fast
      (cost_seq (cost_call hRel (by intro _ _ _ _ h; cases h)) (cost_return _))))
  refine Inv.costP_callD (Keccak.small_callee_fast (σ := σ)) ?_
  rintro s _ _ vs' hvs' _
  obtain ⟨v0, r1, rfl, -, h1⟩ := evs_cons_inv hvs'
  obtain ⟨v1, r2, rfl, hv1, -⟩ := evs_cons_inv h1
  rw [ev_cw] at hv1; cases hv1
  exact ⟨BitVec.ofNat 64 20, rfl, by decide⟩

def gaoRowsFast : TblState :=
  ([(nm "ws_account_leaf", leafPFast), (nm "alloc", 2),
    (nm "decode_account_from_leaf", Band3.decAcctP)], [], [])

theorem gaoRowsFast_sound {σ : Type} : StateSound σ guestCtx gaoRowsFast :=
  overrideCost_sound (overrideCost_sound (overrideCost_sound stateSound_empty
    Band3.decAcct_cost)
    (CompactCostReplay.accepted (f := nm "alloc") (B := 2) (by decide_cbv)))
    leaf_cost_fast

abbrev gaoPFast : Nat := 1 + leafPFast + (1 + 2 + (1 + Band3.decAcctP + 0))

theorem gao_cost_fast {σ : Type} : CalleeCost σ guestCtx (nm "ws_get_account_optional") gaoPFast :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_ws_get_account_optional)
    gaoRowsFast_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 366) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)

def rootRowsFast : TblState := ([(nm "ws_get_account_optional", gaoPFast)], [], [])

theorem rootRowsFast_sound {σ : Type} : StateSound σ guestCtx rootRowsFast :=
  overrideCost_sound stateSound_empty gao_cost_fast

abbrev rootPFast : Nat := 1 + gaoPFast

theorem root_cost_fast {σ : Type} : CalleeCost σ guestCtx (nm "ws_storage_root_of") rootPFast :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_ws_storage_root_of)
    rootRowsFast_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 367) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)

def sufTailRowsFast : TblState :=
  ([(nm "trie_lookup", Rlp.TwFast.tlPFast), (nm "heap_release", 0),
    (nm "rlp_decode_fully", 25838523259148), (nm "u256_from_be", 34359738381)], [], [])

theorem sufTailRowsFast_sound {σ : Type} : StateSound σ guestCtx sufTailRowsFast :=
  overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound stateSound_empty
    (hd_cost (f := nm "u256_from_be") (B := 34359738381) (by decide_cbv)))
    (hd_cost (f := nm "rlp_decode_fully") (B := 25838523259148) (by decide_cbv)))
    (CompactCostReplay.accepted (f := nm "heap_release") (B := 0) (by decide_cbv)))
    Rlp.TwFast.tl_callee_fast

#eval ("leafPFast", leafPFast)
#eval ("rootPFast", rootPFast)

end InitECandidate.Solver.Band3.WsShortFast

#print axioms InitECandidate.Solver.Band3.WsShortFast.root_cost_fast
