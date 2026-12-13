import InitECandidate.Solver.Pair.PcCost4
import InitECandidate.Solver.Improvements.BmiUnsignedCap

/-!
# `bn254_pairing_check` with a bounded pair count

`pc_costK K`: when the `n_pairs` argument is at most `K`, the pair loop runs at most `K + 1`
times (`BmiUnsignedCap.costP_while_inc_bounded`: `i` steps by one, `n_pairs` is kept by the body),
instead of the memory-domain bound `(2^35 + 8 + 191) / 192 + 1` of `Pair.pc_cost4`.
The per-iteration price `1,320,812,841` and the tail `c474` are those of `PcCost4`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Pair.GasPc
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Pair

variable {σ : Type}

/-- The pair count local is a word at most `K`. -/
def LP (K : Nat) (s : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ Q : BitVec 64, s.locals.lookup (nm "n_pairs") = some (.val (.word Q)) ∧ Q.toNat ≤ K

theorem keeps19NP : SourceCost.keepsB (nm "n_pairs") (plBody pcS21) = true := by decide_cbv
theorem noCont19 : noContB (plBody pcS21) = true := by decide_cbv

theorem lp_set {K : Nat} {s : PanSemStateFiniteExact 64 σ} {x : MlS} (v : ValueHOL 64)
    (hx : x ≠ nm "n_pairs") (h : LP K s) : LP K (setVarHOLFinite x v s) := by
  obtain ⟨Q, hQ, hle⟩ := h
  exact ⟨Q, by rw [Spec.lk_set_ne _ _ hx]; exact hQ, hle⟩

theorem lp_locals {K : Nat} {s t : PanSemStateFiniteExact 64 σ} (hl : t.locals = s.locals) (h : LP K s) :
    LP K t := by
  obtain ⟨Q, hQ, hle⟩ := h
  exact ⟨Q, by rw [hl]; exact hQ, hle⟩

/-- A declared call with an unconditional callee price keeps `LP`. -/
theorem dcK {K : Nat} {rn f : MlS} {sh : ShapeHOL} {args : List (ExpHOL 64)} {k : ProgHOL 64}
    {Bf Bk : Nat} (hne : rn ≠ nm "n_pairs") (hf : CalleeCost σ guestCtx f Bf)
    (hk : Inv.CostP σ guestCtx (LP K) k Bk) :
    Inv.CostP σ guestCtx (LP K) (.decCall rn sh f args k) (1 + Bf + Bk) :=
  Band.costP_decCall (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True) hf)
    (fun _ _ _ _ _ _ => trivial) (funSpec_true _)
    (fun s _ hP _ _ _ v st _ _ _ => hk.pre fun t _ ht => by
      subst ht
      exact lp_set v hne (lp_locals (s := s) rfl hP))

/-- A call statement (no result) with an unconditional callee cost keeps `LP`. -/
theorem scK {K : Nat} {f : MlS} {args : List (ExpHOL 64)} {k : ProgHOL 64} {Bf Bk : Nat}
    (hf : Cost σ guestCtx (.call (some (none, none)) f args) Bf)
    (hk : Inv.CostP σ guestCtx (LP K) k Bk) :
    Inv.CostP σ guestCtx (LP K) (.seq (.call (some (none, none)) f args) k) (Bf + Bk) :=
  Inv.costP_seq (Inv.costP_of_cost hf)
    (hoare_callD (funSpec_true f) fun s _ hP _ _ _ _ _ _ _ _ => lp_locals (s := s) rfl hP) hk

/-- A local declaration of another name keeps `LP`. -/
theorem decK {K : Nat} {x : MlS} {sh : ShapeHOL} {e : ExpHOL 64} {k : ProgHOL 64} {B : Nat}
    (hne : x ≠ nm "n_pairs") (hk : Inv.CostP σ guestCtx (LP K) k B) :
    Inv.CostP σ guestCtx (LP K) (.dec x sh e k) B :=
  Inv.costP_dec fun s _ hP v _ _ => hk.pre fun t _ ht => by
    subst ht
    exact lp_set v hne hP

/-- **The pair loop** with `n_pairs ≤ K`: at most `K + 1` iterations. -/
theorem loopK (K : Nat) :
    Inv.CostP σ guestCtx (LP K) pcS18 ((K + 1) * (1320812841 + 1)) := by
  have hb : Cost σ guestCtx (plBody pcS21) 1320812841 := cost19_fast4
  have hstep : Steps σ (nm "i") (stepFun true) (plBody pcS21) :=
    stepsB_sound (σ := σ) (nm "i") true _ steps19
  refine BmiUnsignedCap.costP_while_inc_bounded (I := LP K) (i := nm "i")
    (E := .var .local (nm "n_pairs")) (body := plBody pcS21) (B := 1320812841) (C := K)
    ?_ ?_ (Inv.costP_of_cost hb) ?_ (noContB_sound _ noCont19) hstep
  · intro s ⟨Q, hQ, hle⟩
    exact ⟨Q, hQ, hle⟩
  · intro s h
    exact h
  · intro s _ ⟨⟨Q, hQ, hle⟩, _⟩ _ hr
    exact ⟨Q, (keepsB_sound (σ := σ) (nm "n_pairs") _ keeps19NP s (Or.inl hr)).trans hQ, hle⟩

/-- The loop and the tail (`pcS16`). -/
theorem s16K (K : Nat) :
    Inv.CostP σ guestCtx (LP K) pcS16 ((K + 1) * (1320812841 + 1) + c474) := by
  unfold pcS16
  refine decK (by decide) ?_
  exact Inv.costP_seq (R := fun _ => True) (loopK K) (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost cost474)

private theorem feK (a : MlS) :
    Cost σ guestCtx (ProgHOL.call (some (none, none)) (nm "fe_set_one") [(cw 12), ExpHOL.var .local a])
      (1 + 9663676430 + 0) :=
  cost_call (Bh := 0) (InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv))
    (by intro _ _ _ _ h; cases h)

abbrev pcInnerK (K : Nat) : Nat :=
  (K + 1) * (1320812841 + 1) + c474

abbrev pcPriceK (K : Nat) : Nat :=
  7 + (1 + 0 + (11 * (1 + 2) + ((1 + 9663676430 + 0) + ((1 + 9663676430 + 0) + pcInnerK K))))

/-- The precondition: the pair count argument is a word at most `K`. -/
def PcPre (K : Nat) (vs : List (ValueHOL 64)) (_ : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ (P : ValueHOL 64) (Q : BitVec 64), vs = [P, .val (.word Q)] ∧ Q.toNat ≤ K

/-- **`bn254_pairing_check` with at most `K` pairs.** -/
theorem pc_costK (K : Nat) :
    Inv.CalleeCostP σ guestCtx (nm "bn254_pairing_check") (PcPre K) (pcPriceK K) := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, rfl, -, -, -, hB⟩ := lookupCode_two code_pcB (by decide) hl
  have a := tbC_sound (σ := σ) _ _ alloc2
  have h13 : Inv.CostP σ guestCtx (LP K) pcS13
      ((1 + 9663676430 + 0) + ((1 + 9663676430 + 0) + pcInnerK K)) :=
    scK (feK _) (scK (feK _) (decK (by decide) (s16K K)))
  have h2 : Inv.CostP σ guestCtx (LP K) pcS2
      (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 +
        ((1 + 9663676430 + 0) + ((1 + 9663676430 + 0) + pcInnerK K))))))))))))) :=
    dcK (by decide) a (dcK (by decide) a (dcK (by decide) a (dcK (by decide) a (dcK (by decide) a
      (dcK (by decide) a (dcK (by decide) a (dcK (by decide) a (dcK (by decide) a (dcK (by decide) a
        (dcK (by decide) a h13))))))))))
  have h0 : Inv.CostP σ guestCtx (LP K) pcS0
      (7 + (1 + 0 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 +
        (1 + 2 + ((1 + 9663676430 + 0) + ((1 + 9663676430 + 0) + pcInnerK K))))))))))))))) :=
    scK (CallLd.costS_sound tbC_sound _ _ leafInit) (dcK (by decide) (tbC_sound _ _ mark0) h2)
  refine (h0.mono (by unfold pcPriceK; omega)).pre ?_
  rintro s _ ⟨hloc, P, Q, hvs, hle⟩
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨-, rfl⟩ := hvs
  exact ⟨Q, by rw [hloc]; exact hB, hle⟩

end InitECandidate.Solver.Pair.GasPc
