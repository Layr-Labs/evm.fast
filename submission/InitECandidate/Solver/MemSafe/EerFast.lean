import InitECandidate.Solver.MemSafe.Aw.Eer
import InitECandidate.Solver.Copy.Memeq
import InitECandidate.Solver.Walk.Del23

/-!
# Unconditional 5-iteration bound for `encode_execution_requests` (`EerFast`)

`encode_execution_requests(rq)` runs `while i < 5 { ... alloc(...); memcpy(...); i = i + 1 }`
(`Aw.eerBody`), so the loop executes at most `5` times instead of `2^64`, dropping its bound from
`178,263,365,989,136,152,921,909,493,781` (`1.78 × 10^{29}`) to `48,318,382,173` (`4.83 × 10^{10}`,
a **`3.69 × 10^{18}×` drop**!).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.MemSafe.EerFast
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe.Aw InitECandidate.Solver.MemSafe.Helpers
open InitECandidate.Solver.Walk (CI ci_cond cμ)

variable {σ : Type}

private def eerBodyB : Nat := 1 + 2 + (0 + ((1 + CopyS.copyPriceT + 0) + (0 + (0 + 0))))

def eerFastB : Nat := 1 + 2 + (5 * (eerBodyB + 1) + 0)

theorem eerFastB_eq : eerFastB = 48318382173 := rfl

private theorem eerLoop_cost : Cost σ guestCtx eerLoop eerBodyB := by
  have hAlloc : CalleeCost σ guestCtx (nm "alloc") 2 :=
    calleeCost_of_tbl (Shards.finalState_sound_guest (σ := σ)).1 (by decide_cbv)
  have hMc : CalleeCost σ guestCtx (nm "memcpy") CopyS.copyPriceT := CopyS.memcpy_costT
  have hThen : Cost σ guestCtx eerThen eerBodyB := by
    unfold eerThen eerBodyB
    exact cost_decCall hAlloc
      (cost_seq (cost_storeByte _ _)
        (cost_seq (cost_call hMc (by intro _ _ _ _ h; cases h))
          (cost_seq (cost_store _ _) (cost_seq (cost_store _ _) (cost_assign _ _ _)))))
  have hSz : ∀ k c, Cost σ guestCtx (eerSz k c) 0 := fun k c =>
    (cost_ite (cost_assign _ _ _) cost_skip).mono (by simp)
  unfold eerLoop
  refine cost_dec (cost_dec (cost_dec ?_))
  exact (cost_seq (hSz 1 76) (cost_seq (hSz 2 116) (cost_seq (hSz 3 184)
    (cost_seq (hSz 4 68) (cost_seq (cost_ite hThen cost_skip) (cost_assign _ _ _)))))).mono (by omega)

private theorem eerLoop_steps : Steps σ iN (· + BitVec.ofNat 64 1) eerLoop := by
  have h := stepsB_sound (σ := σ) iN true eerLoop (by decide_cbv)
  simpa [stepFun] using h

private theorem eerWhile_cost :
    Inv.CostP σ guestCtx (CI iN 5) (.while (.cmp .less (lv iN) (cw 5)) eerLoop)
      (5 * (eerBodyB + 1)) := by
  refine AcceptedExactWhileCost.costP_while_exact (cμ iN 5) 5 (fun _ h => h) (fun _ => rfl)
    (Inv.costP_of_cost eerLoop_cost) ?_ ?_ ?_ ?_
  · intro s _ ⟨⟨J, hj, hJ⟩, hcd⟩ _ hexit
    have hlt := ci_cond (by decide) hj hJ hcd
    have hs := eerLoop_steps s J hj (by rcases hexit with h | h <;> simp [h])
    refine ⟨J + BitVec.ofNat 64 1, hs, ?_⟩
    rw [BitVec.toNat_add, BitVec.toNat_ofNat]; omega
  · intro s _ ⟨J, hj, hJ⟩ _
    simp only [cμ, hj]; omega
  · intro s _ ⟨J, hj, hJ⟩ hcd
    have hlt := ci_cond (by decide) hj hJ hcd
    simp only [cμ, hj]; omega
  · intro k s _ ⟨⟨J, hj, hJ⟩, hcd, hk⟩ _ hexit
    have hlt := ci_cond (by decide) hj hJ hcd
    have hs := eerLoop_steps s J hj (by rcases hexit with h | h <;> simp [h])
    simp only [cμ, hj] at hk
    simp only [cμ, hs]
    rw [BitVec.toNat_add, BitVec.toNat_ofNat]; omega

theorem callee_cost : CalleeCost σ guestCtx (nm "encode_execution_requests") eerFastB := by
  have hAlloc : CalleeCost σ guestCtx (nm "alloc") 2 :=
    calleeCost_of_tbl (Shards.finalState_sound_guest (σ := σ)).1 (by decide_cbv)
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -⟩ := lookupCode_one code_encode_execution_requests hl
  refine Inv.cost_of_costP_true ?_
  unfold eerBody eerFastB
  refine Band.costP_decCall (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost hAlloc)
    (fun _ _ _ _ _ _ => trivial) (funSpec_true _) fun _ _ _ _ _ _ _ _ _ _ _ => ?_
  refine Inv.costP_dec fun _ _ _ _ _ _ => ?_
  refine Inv.costP_dec fun _ _ _ _ hvi _ => ?_
  rw [ev_cw] at hvi; cases hvi
  refine Inv.costP_seq (R := fun _ => True) (eerWhile_cost.pre ?_) (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_return _))
  rintro u _ rfl
  exact ⟨BitVec.ofNat 64 0, by simp [setVarHOLFinite, FUPDATE], by decide⟩

end InitECandidate.Solver.MemSafe.EerFast

#print axioms InitECandidate.Solver.MemSafe.EerFast.callee_cost
