import InitECandidate.Solver.Fe.Tab

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Fe
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type}

theorem tU_sound : TblSound σ guestCtx tU := (st1_sound (σ := σ)).1

/-- `var i = 0; while i <+ fld { body }; return 0` with `fld ∈ {1, 2}`. -/
theorem fe_loop {body : ProgHOL 64} {B : Nat} (hb : Inv.CostP σ guestCtx F12 body B)
    (hk : keepsB fldN body = true) (hnc : noContB body = true) (hs : stepsB (nm "i") true body = true) :
    Inv.CostP σ guestCtx F12 (.dec (nm "i") .one (cw 0)
      (.seq (.while (.cmp .lower (.var .local (nm "i")) (.var .local fldN)) body) (.return (cw 0))))
      ((2 + 1) * (B + 1) + 0) := by
  refine Inv.costP_dec fun s _ h v hv _ => Inv.CostP.pre (P := fun t => F12 t ∧ ∃ w : BitVec 64,
      t.locals.lookup (nm "i") = some (.val (.word w)) ∧ w.toNat ≤ 2) ?_ (fun t _ ht => ?_)
  · refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))
    refine InitECandidate.Solver.Divm.costP_while_inc_lowerV (I := F12) (C := 2) (by decide) (fun s h => h)
      (Inv.CostP.pre hb (fun s _ h => h.1)) ?_ (noContB_sound _ hnc) (stepsB_sound _ true _ hs) ?_
    · intro s _ ⟨h, _⟩ _ hn
      obtain ⟨F, hF, h1, h2⟩ := h
      exact ⟨F, (keepsB_sound (σ := σ) fldN body hk s (Or.inl hn)).trans hF, h1, h2⟩
    · intro s ⟨F, hF, h1, h2⟩ z hz
      rw [hF] at hz
      simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hz
      subst hz; exact h2
  · subst ht
    rw [ev_cw] at hv; cases hv
    exact ⟨f12_set (by decide) _ h, BitVec.ofNat 64 0, lk_set_self _ _ _, by decide⟩

def lb : ProgHOL 64 → ProgHOL 64 | .dec _ _ _ (.seq (.while _ b) _) => b | p => p

theorem body_lb (p : ProgHOL 64) {B : Nat} (h : costC tU (fun _ => none) (lb p) = some B) :
    Inv.CostP σ guestCtx F12 (lb p) B :=
  costC_sound tU (fun _ => none) tU_sound (fun _ _ h => by cases h) _ _ h

theorem fe_add_c : Inv.CalleeCostP σ guestCtx (nm "fe_add") PreF ((2 + 1) * (4 + 1) + 0) :=
  callee_of code_fe_add ⟨by decide, rfl⟩
    (fe_loop (body_lb b_fe_add (by decide_cbv)) (by decide_cbv) (by decide_cbv) (by decide_cbv))

theorem fe_sub_c : Inv.CalleeCostP σ guestCtx (nm "fe_sub") PreF ((2 + 1) * (4 + 1) + 0) :=
  callee_of code_fe_sub ⟨by decide, rfl⟩
    (fe_loop (body_lb b_fe_sub (by decide_cbv)) (by decide_cbv) (by decide_cbv) (by decide_cbv))

theorem fe_neg_c : Inv.CalleeCostP σ guestCtx (nm "fe_neg") PreF ((2 + 1) * (3 + 1) + 0) :=
  callee_of code_fe_neg ⟨by decide, rfl⟩
    (fe_loop (body_lb b_fe_neg (by decide_cbv)) (by decide_cbv) (by decide_cbv) (by decide_cbv))

theorem fe_mul_small_c : Inv.CalleeCostP σ guestCtx (nm "fe_mul_small") PreF ((2 + 1) * (578 + 1) + 0) :=
  callee_of code_fe_mul_small ⟨by decide, rfl⟩
    (fe_loop (body_lb b_fe_mul_small (by decide_cbv)) (by decide_cbv) (by decide_cbv) (by decide_cbv))

end InitECandidate.Solver.Fe
