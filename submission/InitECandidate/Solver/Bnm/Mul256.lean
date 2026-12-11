import InitECandidate.Solver.Bnm.Mul
import InitECandidate.Solver.Divm.IncLoop
import InitECandidate.Solver.MemSafe.Entry

/-!
# `bn_mul(a, na, b, nb, out)` with `na ≤ 256` and `nb ≤ 256`

Under `na ≤ 256 ∧ nb ≤ 256`, the zeroing loop `while i <+ na + nb` runs at most `513` times,
the outer loop `while i <+ na` runs at most `257` times, and the inner loop `while j <+ nb` runs
at most `257` times (`Divm.costP_while_inc_lowerB` / `Divm.costP_while_inc_lowerV`).
This drops `bn_mul` inside `modexp` from `1.84 × 10^19` to `66,819` (`2.76 × 10^11×` smaller).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Bnm
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type}

def PreMul256 (vs : List (ValueHOL 64)) (_ : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ NA NB : BitVec 64, vs[1]? = some (.val (.word NA)) ∧ vs[3]? = some (.val (.word NB)) ∧
    NA.toNat ≤ 256 ∧ NB.toNat ≤ 256

private def Ent256 (s : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ NA NB : BitVec 64,
    s.locals.lookup (nm "na") = some (.val (.word NA)) ∧
    s.locals.lookup (nm "nb") = some (.val (.word NB)) ∧
    NA.toNat ≤ 256 ∧ NB.toNat ≤ 256

private theorem ent_clk (s : PanSemStateFiniteExact 64 σ) (h : Ent256 s) :
    Ent256 (decClockHOLFinite s) := h

private theorem loop1_256 :
    Inv.CostP σ guestCtx (fun s => Ent256 s ∧ ∃ w : BitVec 64, s.locals.lookup (nm "i") = some (.val (.word w)) ∧ w.toNat ≤ 512)
      bmS2 ((512 + 1) * (0 + 1)) := by
  refine InitECandidate.Solver.Divm.costP_while_inc_lowerB (I := Ent256) (C := 512) (by decide)
    ent_clk (Inv.costP_of_cost c3) ?_ (noContB_sound _ (by decide_cbv))
    (stepsB_sound _ true _ (by decide_cbv)) ?_
  · intro s _ ⟨⟨NA, NB, hna, hnb, h1, h2⟩, _⟩ _ hr
    exact ⟨NA, NB, (keepsB_sound _ _ (by decide_cbv) s (Or.inl hr)).trans hna,
      (keepsB_sound _ _ (by decide_cbv) s (Or.inl hr)).trans hnb, h1, h2⟩
  · intro s ⟨NA, NB, hna, hnb, h1, h2⟩ hcond w hw
    obtain ⟨cv, hcv, hne⟩ := hcond
    change ev s _ = _ at hcv
    have hadd : ev s (.op .add [lv (nm "na"), lv (nm "nb")]) = some (.val (.word (NA + NB))) :=
      ev_add2 (by rw [ev_lv]; exact hna) (by rw [ev_lv]; exact hnb)
    have hcmp := ev_cmp (o := .lower) (by rw [ev_lv]; exact hw) hadd
    unfold lv at hcmp
    rw [hcmp] at hcv
    have hlt : Compiler.Encoders.Asm.wordCmpHOL .lower w (NA + NB) = true := by
      by_contra hf
      simp only [Bool.not_eq_true] at hf
      rw [hf] at hcv
      simp only [Bool.false_eq_true, ↓reduceIte, Option.some.injEq, ValueHOL.val.injEq,
        HolWordLab.word.injEq] at hcv
      exact hne hcv.symm
    have hwlt : w.toNat < (NA + NB).toNat := InitECandidate.Solver.Divm.lower_true hlt
    have hsum : (NA + NB).toNat = NA.toNat + NB.toNat := by
      rw [BitVec.toNat_add, Nat.mod_eq_of_lt (by omega)]
    omega

private theorem loop3_256 :
    Inv.CostP σ guestCtx (fun s => Ent256 s ∧ ∃ w : BitVec 64, s.locals.lookup (nm "j") = some (.val (.word w)) ∧ w.toNat ≤ 256)
      bmS12 ((256 + 1) * (0 + 1)) := by
  refine InitECandidate.Solver.Divm.costP_while_inc_lowerV (I := Ent256) (C := 256) (by decide)
    ent_clk (Inv.costP_of_cost c13) ?_ (noContB_sound _ (by decide_cbv))
    (stepsB_sound _ true _ (by decide_cbv)) ?_
  · intro s _ ⟨⟨NA, NB, hna, hnb, h1, h2⟩, _⟩ _ hr
    exact ⟨NA, NB, (keepsB_sound _ _ (by decide_cbv) s (Or.inl hr)).trans hna,
      (keepsB_sound _ _ (by decide_cbv) s (Or.inl hr)).trans hnb, h1, h2⟩
  · intro s ⟨NA, NB, _, hnb, _, h2⟩ z hz
    rw [hnb] at hz; cases hz; exact h2

private theorem body2_256 : Inv.CostP σ guestCtx Ent256 bmS7 ((256 + 1) * (0 + 1) + 0) := by
  unfold bmS7 bmS8 bmS9 bmS10 bmS11
  refine Inv.costP_dec fun s _ ⟨NA, NB, hna, hnb, h1, h2⟩ v _ _ => ?_
  refine Inv.CostP.pre (P := Ent256) ?_ (fun t _ ht => by
    subst ht
    exact ⟨NA, NB, (lk_set_ne _ _ (by decide)).trans hna, (lk_set_ne _ _ (by decide)).trans hnb, h1, h2⟩)
  refine Inv.costP_dec fun s _ ⟨NA, NB, hna, hnb, h1, h2⟩ v _ _ => ?_
  refine Inv.CostP.pre (P := Ent256) ?_ (fun t _ ht => by
    subst ht
    exact ⟨NA, NB, (lk_set_ne _ _ (by decide)).trans hna, (lk_set_ne _ _ (by decide)).trans hnb, h1, h2⟩)
  refine Inv.costP_dec fun s _ ⟨NA, NB, hna, hnb, h1, h2⟩ v hv _ => ?_
  rw [ev_cw] at hv; cases hv
  refine Inv.CostP.pre (P := fun t => Ent256 t ∧ t.locals.lookup (nm "j") = some (.val (.word 0))) ?_ (fun t _ ht => by
    subst ht
    exact ⟨⟨NA, NB, (lk_set_ne _ _ (by decide)).trans hna, (lk_set_ne _ _ (by decide)).trans hnb, h1, h2⟩,
      lk_set_self _ _ _⟩)
  refine Inv.costP_dec fun s _ ⟨⟨NA, NB, hna, hnb, h1, h2⟩, hj⟩ v _ _ => ?_
  refine Inv.CostP.pre (P := fun t => Ent256 t ∧ ∃ w : BitVec 64, t.locals.lookup (nm "j") = some (.val (.word w)) ∧ w.toNat ≤ 256)
    (Inv.costP_seq (R := fun _ => True) loop3_256 (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost c16))
    (fun t _ ht => by
      subst ht
      exact ⟨⟨NA, NB, (lk_set_ne _ _ (by decide)).trans hna, (lk_set_ne _ _ (by decide)).trans hnb, h1, h2⟩,
        0, (lk_set_ne _ _ (by decide)).trans hj, by decide⟩)

private theorem loop2_256 :
    Inv.CostP σ guestCtx (fun s => Ent256 s ∧ ∃ w : BitVec 64, s.locals.lookup (nm "i") = some (.val (.word w)) ∧ w.toNat ≤ 256)
      bmS6 ((256 + 1) * (((256 + 1) * (0 + 1) + 0) + 1)) := by
  refine InitECandidate.Solver.Divm.costP_while_inc_lowerV (I := Ent256) (C := 256) (by decide)
    ent_clk (body2_256.pre (fun _ _ h => h.1)) ?_ (noContB_sound _ (by decide_cbv))
    (stepsB_sound _ true _ (by decide_cbv)) ?_
  · intro s _ ⟨⟨NA, NB, hna, hnb, h1, h2⟩, _⟩ _ hr
    exact ⟨NA, NB, (keepsB_sound _ _ (by decide_cbv) s (Or.inl hr)).trans hna,
      (keepsB_sound _ _ (by decide_cbv) s (Or.inl hr)).trans hnb, h1, h2⟩
  · intro s ⟨NA, NB, hna, _, h1, _⟩ z hz
    rw [hna] at hz; cases hz; exact h1

abbrev mulPrice256 : Nat :=
  (512 + 1) * (0 + 1) + (0 + ((256 + 1) * (((256 + 1) * (0 + 1) + 0) + 1) + 0))

theorem mul_body_256 : Inv.CostP σ guestCtx Ent256 bmS0 mulPrice256 := by
  unfold bmS0 bmS1 bmS4 bmS5
  refine Inv.costP_dec fun s _ ⟨NA, NB, hna, hnb, h1, h2⟩ v hv _ => ?_
  rw [ev_cw] at hv; cases hv
  refine Inv.CostP.pre
    (P := fun t => Ent256 t ∧ ∃ w : BitVec 64, t.locals.lookup (nm "i") = some (.val (.word w)) ∧ w.toNat ≤ 512)
    ?_ (fun t _ ht => by
      subst ht
      exact ⟨⟨NA, NB, (lk_set_ne _ _ (by decide)).trans hna, (lk_set_ne _ _ (by decide)).trans hnb, h1, h2⟩,
        0, lk_set_self _ _ _, by decide⟩)
  refine Inv.costP_seq (R := Ent256) loop1_256 ?_ ?_
  · intro t _ ⟨⟨NA, NB, hna, hnb, h1, h2⟩, _⟩ _ hr
    exact ⟨NA, NB, (keepsB_sound _ _ (by decide_cbv) t (Or.inl hr)).trans hna,
      (keepsB_sound _ _ (by decide_cbv) t (Or.inl hr)).trans hnb, h1, h2⟩
  · refine Inv.costP_seq (R := fun t => Ent256 t ∧ ∃ w : BitVec 64, t.locals.lookup (nm "i") = some (.val (.word w)) ∧ w.toNat ≤ 256)
      (Inv.costP_of_cost (cost_assign _ _ _)) ?_ ?_
    · refine hoare_assign fun t _ ⟨NA, NB, hna, hnb, h1, h2⟩ v hv _ _ => ?_
      rw [ev_cw] at hv; cases hv
      exact ⟨⟨NA, NB, (lk_set_ne _ _ (by decide)).trans hna, (lk_set_ne _ _ (by decide)).trans hnb, h1, h2⟩,
        0, lk_set_self _ _ _, by decide⟩
    · exact Inv.costP_seq (R := fun _ => True) loop2_256 (fun _ _ _ _ _ => trivial)
        (Inv.costP_of_cost (cost_return _))

theorem mul_callee_256 : Inv.CalleeCostP σ guestCtx (nm "bn_mul") PreMul256 mulPrice256 := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, hlen, hbind⟩ := InitECandidate.Solver.MemSafe.lookupCode_gen code_bm hl
  refine mul_body_256.pre ?_
  rintro s _ ⟨hloc, NA, NB, hNA, hNB, h1, h2⟩
  have h5 : vs.length = 5 := by rw [← hlen]; rfl
  have l1 := (hbind 1 (by decide) (by omega)).1
  have l3 := (hbind 3 (by decide) (by omega)).1
  rw [List.getElem?_eq_getElem (by omega)] at hNA hNB
  simp only [Option.some.injEq] at hNA hNB
  exact ⟨NA, NB, by rw [hloc, ← hNA]; exact l1, by rw [hloc, ← hNB]; exact l3, h1, h2⟩

#eval ("mulPrice256", mulPrice256)
#print axioms mul_callee_256

end InitECandidate.Solver.Bnm
