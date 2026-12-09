import InitECandidate.Solver.Improvements.AcceptedExactWhileCost
import InitECandidate.Solver.MemSafe.Aw.Bloom
import InitECandidate.Solver.SourceCost.OrbitChecks

/-! The bloom routine starts its index at zero and runs the fixed
six-byte scan in two-byte steps. -/

set_option autoImplicit false
set_option maxRecDepth 1024
set_option maxHeartbeats 200000

namespace ReceiptBloomRounds
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe.Aw

variable {σ : Type}

abbrev State := PanSemStateFiniteExact 64 σ
private def guard : ExpHOL 64 := .cmp .less (lv idxN) (cw 6)
private def invariant (s : State (σ := σ)) : Prop :=
  ∃ i : BitVec 64, s.locals.lookup idxN = some (.val (.word i)) ∧ i.toNat ≤ 7

private def rank (s : State (σ := σ)) : Nat := 3 - wordOf s idxN / 2

private theorem body : Cost σ guestCtx abLoop 0 := by
  unfold abLoop
  exact cost_dec (cost_dec (cost_dec (cost_dec
    (cost_seq (cost_storeByte _ _) (cost_assign _ _ _)))))

private theorem step : Steps σ idxN (· + 2) abLoop := by
  unfold abLoop
  exact steps_dec (by decide) (steps_dec (by decide) (steps_dec (by decide) (steps_dec (by decide)
    (steps_seq_right (keeps_storeByte _ _ _) (noCont_storeByte _ _) (steps_add_const _ 2)))))

private theorem next {s : State (σ := σ)} (hi : invariant s)
    (hg : CondTrue s guard) (hc : Completes s abLoop) :
    invariant (evaluateHOLFiniteState s abLoop).2 ∧
      rank (evaluateHOLFiniteState s abLoop).2 < rank s := by
  obtain ⟨i, hv, hi⟩ := hi
  have hsmall := lt6_of_cond hv hi hg
  have hsum : (i + 2).toNat = i.toNat + 2 := by
    apply BitVec.toNat_add_of_lt
    change i.toNat + 2 < 2 ^ 64
    omega
  have hv' := step s i hv hc
  constructor
  · exact ⟨i + 2, hv', by omega⟩
  · unfold rank
    simp only [wordOf, hv, hv', hsum]
    omega

private theorem loop : Inv.CostP σ guestCtx invariant (.while guard abLoop) 3 := by
  refine AcceptedExactWhileCost.costP_while_exact rank 3
    (fun _ h => h) (fun _ => rfl) (Inv.costP_of_cost body) ?_ ?_ ?_ ?_
  · rintro s _ ⟨hi, hg⟩ _ hc
    exact (next hi hg hc).1
  · exact fun _ _ _ _ => Nat.sub_le _ _
  · rintro s _ ⟨i, hv, hi⟩ hg
    have hsmall := lt6_of_cond hv hi hg
    simp only [rank, wordOf, hv]
    omega
  · rintro k s _ ⟨hi, hg, rfl⟩ _ hc
    exact (next hi hg hc).2

theorem initialized {tail : ProgHOL 64} {B : Nat} (ht : Cost σ guestCtx tail B) :
    Cost σ guestCtx (.dec idxN .one (cw 0) (.seq (.while guard abLoop) tail)) (3 + B) := by
  apply Inv.cost_of_costP_true
  refine Inv.costP_dec fun s _ _ v hv _ => ?_
  rw [ev_cw] at hv
  cases hv
  refine (Inv.costP_seq (R := fun _ => True) loop
    (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost ht)).pre ?_
  rintro t _ rfl
  exact ⟨0, lk_set_self _ _ _, by decide⟩

#print axioms initialized
end ReceiptBloomRounds
