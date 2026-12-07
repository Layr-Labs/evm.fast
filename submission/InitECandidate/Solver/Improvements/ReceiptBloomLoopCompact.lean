import InitECandidate.Solver.Improvements.ReceiptMappedRows
import InitECandidate.Solver.Improvements.ReceiptBloomCompact
import InitECandidate.Solver.Improvements.ShortZeroCost
import InitECandidate.Solver.Improvements.AcceptedInitializedLoopCost

/-! Price the exact bloom routine using its literal hash and fill
sizes and its outer log pointer reads. -/

set_option autoImplicit false
set_option maxRecDepth 1024
set_option maxHeartbeats 200000

namespace ReceiptBloomLoopCompact
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe.Helpers (iN nN)
open InitECandidate.Solver.MemSafe.Aw

variable {σ : Type}

private theorem add_call {entry : ExpHOL 64} {n : Nat} (hn : n ≤ 32) :
    Cost σ guestCtx (callD (nm "add_to_bloom") [lv outN,entry,cw n]) (1 + ReceiptBloomCompact.price) := by
  apply Inv.cost_of_costP_true
  refine Inv.costP_callD ReceiptBloomCompact.callee_cost ?_
  intro s _ _ vs he _
  obtain ⟨a,b,c,rfl,_,_,hc⟩ := InitECandidate.Solver.Spec.Mpt.Leaves.evs_three_inv' he
  rw [ev_cw] at hc
  cases hc
  refine ⟨BitVec.ofNat 64 n,rfl,?_⟩
  rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]
  exact hn

private theorem fill_call :
    Cost σ guestCtx (callD (nm "memzero") [lv outN,cw 256]) 1025 := by
  apply Inv.cost_of_costP_true
  refine Inv.costP_callD ShortZeroCost.calleeCost ?_
  intro s _ _ vs h _
  obtain ⟨v,_,rfl,_,h1⟩ := evs_cons_inv h
  rw [evs_cons (ev_cw s 256) evs_nil] at h1
  cases h1
  exact ⟨v,256,rfl,by decide⟩

private abbrev innerPrice : Nat := (1+ReceiptBloomCompact.price) + 0
private abbrev rowPrice : Nat := (1+ReceiptBloomCompact.price) + (2 ^ 63 * (innerPrice+1) + 0)
def price : Nat := 1025 + ((2 ^ 35 + 1) * (rowPrice+1) + 0)

private theorem inner_cost : Cost σ guestCtx lbInner innerPrice := by
  unfold lbInner innerPrice
  exact cost_seq (add_call (n := 32) (by decide)) (cost_assign _ _ _)

private theorem row_cost : Cost σ guestCtx lbOuter rowPrice := by
  unfold lbOuter rowPrice
  exact cost_dec (cost_seq (add_call (n := 20) (by decide)) (cost_dec
    (AcceptedInitializedLoopCost.cost_initialized_seq inner_cost
      (stepsB_sound jN true lbInner (by decide)) (cost_assign _ _ _))))

theorem callee_cost : CalleeCost σ guestCtx (nm "logs_bloom") price := by
  intro values body callee rs hlookup
  rw [guestCtx_code] at hlookup
  obtain ⟨rfl,_,_,_⟩ := InitECandidate.Solver.MemSafe.lookupCode_gen code_logs_bloom hlookup
  unfold lbBody price
  exact cost_seq fill_call (cost_dec (cost_dec (cost_dec
    (cost_seq (ReceiptMappedRows.bloom_loop_cost row_cost) (cost_return _)))))

#print axioms callee_cost
end ReceiptBloomLoopCompact
