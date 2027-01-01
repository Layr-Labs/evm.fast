import InitECandidate.Solver.MemSafe.Rec.SplitVar
import InitECandidate.Solver.Improvements.FourthCapturedSignedLoop
import InitECandidate.Solver.Spec.Mpt.Fill.Cost


/-! The first little-endian offset is a 32-bit quantity. Shifting it right
by two bounds the signed loop count independently of the caller's inputs. -/
set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 160000
set_option Elab.async false
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Tight2.SplitFast
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe.Rec

variable {σ : Type}

private theorem fail_cost (c : ExpHOL 64) (k : Nat) : Cost σ guestCtx (sFail c k) 1 := by
  have hf : CalleeCost σ guestCtx (nm "ssz_fail") 0  := by
    intro vs body callee rs hl
    obtain ⟨ps, hc⟩ := lookupCode_some hl
    rw [guestCtx_code, code_ssz_fail] at hc
    cases hc
    exact cost_seq (cost_raise _ _) (cost_return _)
  unfold sFail callD
  exact cost_ite (cost_call (Bh := 0) hf (fun _ _ _ _ h => by cases h)) cost_skip

private theorem loop_body : Cost σ guestCtx svLoopBody 1 := by
  unfold svLoopBody svRest svSt1 svSt2
  exact cost_dec (cost_seq (fail_cost _ _) (cost_seq (cost_ite (cost_store _ _) cost_skip)
    (cost_seq (cost_store _ _) (cost_seq (cost_assign _ _ _) (cost_assign _ _ _)))))

private theorem allocation (ha : CalleeCost σ guestCtx (nm "alloc") 2) (C : BitVec 64) (hC : C.toNat ≤ 1073741823) :
    Inv.CostP σ guestCtx (fun s => s.locals.lookup (nm "count") = some (.val (.word C)))
      svAlloc (1 + 2 + (1073741823 * (1 + 1) + 0)) := by
  have ht : Cost σ guestCtx svTail 0 := cost_seq (cost_store _ _) (cost_return _)
  have hw := FourthCapturedSignedLoop.cost_while (i := nm "i") (E := lv (nm "count"))
    (M := 1073741823) (C := C) (by decide) (fun _ => hC) (loop_body (σ := σ))
    (stepsB_sound (nm "i") true svLoopBody (by decide_cbv)) (fun _ => rfl)
    (keepsB_sound (nm "count") svLoopBody (by decide_cbv))
  unfold svAlloc
  refine Mpt.costP_decCall ha (funSpec_true _) ?_
  intro s _ hc vs _ cal v st _ _
  refine Inv.costP_dec fun u _ hu z hz _ => ?_
  subst u
  have hz0 : z = .val (.word (0 : BitVec 64)) := by
    rw [ev_cw] at hz; cases hz; rfl
  subst z
  refine Inv.costP_dec fun u _ hu y _ _ => ?_
  subst u
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost ht)
  intro t hctx ht0 hg
  subst t
  refine hw _ hctx ⟨?_, 0, ?_, by decide⟩ hg
  · unfold FourthCapturedSignedLoop.CountEq
    rw [ev_lv, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]
    exact hc
  · rw [lk_set_ne _ _ (by decide), lk_set_self]

private theorem count_cost (ha : CalleeCost σ guestCtx (nm "alloc") 2) (F : BitVec 64) (hf : F.toNat < 2 ^ 32) :
    Inv.CostP σ guestCtx (fun s => s.locals.lookup (nm "first") = some (.val (.word F)))
      svCount (1 + (1 + 2 + (1073741823 * (1 + 1) + 0))) := by
  unfold svCount
  refine Inv.costP_dec fun s _ hF v hv _ => ?_
  rw [ev_shift (ev_lw hF) (ev_cw _ 2)] at hv
  have h2 : (BitVec.ofNat 64 2).toNat = 2 := rfl
  rw [h2] at hv
  simp only [Flapjack.wordShiftHOL] at hv
  rw [if_neg (by omega)] at hv
  cases hv
  refine Inv.costP_seq (Inv.costP_of_cost (fail_cost _ _)) ?_
    (allocation ha (F >>> (2 : Nat)) (by rw [lsr2_toNat]; omega))
  intro u _ hu _ hr
  rw [keepsB_sound (σ := σ) (nm "count") (sFail (.cmp .lower (lv (nm "lim")) (lv (nm "count"))) 22) (by decide_cbv) u (Or.inl hr), hu, lk_set_self]

theorem split_cost (ha : CalleeCost σ guestCtx (nm "alloc") 2) : CalleeCost σ guestCtx (nm "ssz_split_var_list") 2147483652 := by
  intro vs body callee rs hl
  obtain ⟨ps, hc⟩ := lookupCode_some hl
  rw [guestCtx_code, code_ssz_split_var_list] at hc
  cases hc
  unfold svBody
  refine cost_seq (Bp := 0) (Bq := 2147483652) (cost_ite (cost_return _) cost_skip) (cost_seq (Bp := 1) (Bq := 2147483651) (fail_cost _ _) ?_)
  refine Inv.cost_of_costP_true (Inv.costP_dec fun s _ _ v hv _ => ?_)
  obtain ⟨F, rfl, hf⟩ := ev_le32 hv
  refine Inv.costP_seq (Inv.costP_of_cost (fail_cost _ _)) ?_ (count_cost ha F hf)
  intro u _ hu _ hr
  rw [keepsB_sound (σ := σ) (nm "first") (sFail svC1 21) (by decide_cbv) u (Or.inl hr), hu, lk_set_self]

end InitECandidate.Solver.Tight2.SplitFast
#print axioms InitECandidate.Solver.Tight2.SplitFast.split_cost
