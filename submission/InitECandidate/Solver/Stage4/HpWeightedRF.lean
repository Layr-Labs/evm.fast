import InitECandidate.Solver.Stage4.WstAmort
import InitECandidate.Solver.Stage4.WeightedRF
import InitECandidate.Solver.Improvements.DispG
import InitECandidate.Solver.MemSafe.FramesAsm

/-!
# Pure-heap amortized gas-weighted `run_frames` (`Stage4/HpWeightedRF.lean`)

Combines:
1. `Stage4.osl_amhpE` (`2.58T`) and `Stage4.oss_amhpE` (`10.11T`) from `Stage4/WstAmort.lean`,
2. `Improvements.DispG.handlerR_cost` (`20T`), `DearG.*` (`≤ 60.39T`), and `Stor3.bSdG` (`≤ 60.39T`),
3. `KeepH` (`p.hp ≤ p'.hp`) from `FHypsB.op_dispatch_jSpecB`, `QExcX`, `QEpiX`, and `fin_jSpec_guestR`

to prove `run_frames_amhp_weighted` with per-gas weight
`R_step_hp = maxHandlerHp + 1 ≈ 60.39T` (**6.79× below** `Stage4.R_step = 409.8T`!),
WITHOUT needing `CheapOrDrop` or any 100-gas disjunction!
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000

namespace InitECandidate.Solver.Stage4
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Spec.Inv
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Frames
open InitECandidate.Solver.Band
open InitECandidate.Solver.Improvements.DispG
open InitECandidate.Solver.Tight2 (hpPotPure hpPotPure_anti AmortHp AmortCalleeHp)
open InitECandidate.Solver.HpAm (hpOf hpOf_of)
open InitECandidate.Solver.Wit.WstAmort (IsNorm)

variable {σ : Type} {X : Ctx 64}

/-! ## 1. Amortized gas-weighted `while`-loop cost rule -/

private theorem amhp_while_weighted_aux
    {I : State σ → Prop} {c : ExpHOL 64} {body : ProgHOL 64}
    (μ : State σ → Nat) (W Be : Nat)
    (hclk : ∀ s, I s → I (decClockHOLFinite s))
    (hμclk : ∀ s, μ (decClockHOLFinite s) = μ s)
    (hbody : ∀ s, InCtx s X → I s → CondTrue s c → Good (evaluateHOLFiniteState s body).1 →
      let res := evaluateHOLFiniteState s body
      ((res.1 = none ∨ res.1 = some .continue) →
        μ res.2 < μ s ∧
        s.clock + 1 + hpPotPure res.2 + μ res.2 * W ≤ res.2.clock + hpPotPure s + μ s * W) ∧
      (res.1 ≠ some .break) ∧
      ((res.1 ≠ none ∧ res.1 ≠ some .continue) →
        (∀ v, res.1 ≠ some (.returned v)) ∧
        s.clock + 1 ≤ res.2.clock + hpPotPure s + μ s * W + Be))
    (hinv : Hoare σ X (fun s => I s ∧ CondTrue s c) body
      (fun r t => r = none ∨ r = some .continue → I t)) :
    ∀ k s, InCtx s X → I s → (CondTrue s c → μ s ≤ k) →
      Good (evaluateHOLFiniteState s (.while c body)).1 →
      (IsNorm (evaluateHOLFiniteState s (.while c body)).1 →
        s.clock + hpPotPure (evaluateHOLFiniteState s (.while c body)).2 ≤
          (evaluateHOLFiniteState s (.while c body)).2.clock + hpPotPure s + μ s * W) ∧
      (¬ IsNorm (evaluateHOLFiniteState s (.while c body)).1 →
        s.clock ≤ (evaluateHOLFiniteState s (.while c body)).2.clock + hpPotPure s + μ s * W + Be) := by
  intro k
  induction k with
  | zero =>
    intro s hs hi hμ
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.while c body)]
    dsimp only
    split
    · rename_i w hw
      split
      · rename_i hne
        have hcond : CondTrue s c := ⟨w, hw, hne⟩
        have hμ0 : μ s ≤ 0 := hμ hcond
        split
        · intro hto; exact absurd rfl hto.1
        · rename_i hclock
          have hdecs : InCtx (decClockHOLFinite s) X := hs
          have hcl : (decClockHOLFinite s).clock + 1 = s.clock := by
            simp [decClockHOLFinite]; omega
          have hpotd : hpPotPure (decClockHOLFinite s) = hpPotPure s := rfl
          have hpre : I (decClockHOLFinite s) ∧ CondTrue (decClockHOLFinite s) c :=
            ⟨hclk s hi, Inv.condTrue_decClock.mpr hcond⟩
          cases ho : (evaluateHOLFiniteState (decClockHOLFinite s) body).1 with
          | none =>
            simp only []
            intro _
            have b1 := (hbody _ hdecs hpre.1 hpre.2 (by rw [ho]; simp [Good])).1 (Or.inl ho)
            rw [hμclk s] at b1
            omega
          | some r =>
            cases r with
            | «continue» =>
              simp only []
              intro _
              have b1 := (hbody _ hdecs hpre.1 hpre.2 (by rw [ho]; simp [Good])).1 (Or.inr ho)
              rw [hμclk s] at b1
              omega
            | «break» =>
              simp only []
              intro _
              exact absurd ho (hbody _ hdecs hpre.1 hpre.2 (by rw [ho]; simp [Good])).2.1
            | _ =>
              simp only []
              intro hto
              have b2 := (hbody _ hdecs hpre.1 hpre.2 (by rw [ho]; exact hto)).2.2
                ⟨by rw [ho]; simp, by rw [ho]; simp⟩
              rw [hμclk s, hpotd] at b2
              refine ⟨fun hN => ?_, fun _ => by omega⟩
              rcases hN with h | ⟨v, h⟩
              · cases h
              · exact absurd (ho.trans h) (b2.1 v)
      · intro _; exact ⟨fun _ => by dsimp only; omega, fun hA => absurd (Or.inl rfl) hA⟩
    · intro hto; exact absurd rfl hto.2
  | succ n ih =>
    intro s hs hi hμ
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.while c body)]
    dsimp only
    split
    · rename_i w hw
      split
      · rename_i hne
        have hcond : CondTrue s c := ⟨w, hw, hne⟩
        have hμs : μ s ≤ n + 1 := hμ hcond
        split
        · intro hto; exact absurd rfl hto.1
        · rename_i hclock
          have hdecs : InCtx (decClockHOLFinite s) X := hs
          have hcl : (decClockHOLFinite s).clock + 1 = s.clock := by
            simp [decClockHOLFinite]; omega
          have hpotd : hpPotPure (decClockHOLFinite s) = hpPotPure s := rfl
          have hpre : I (decClockHOLFinite s) ∧ CondTrue (decClockHOLFinite s) c :=
            ⟨hclk s hi, Inv.condTrue_decClock.mpr hcond⟩
          have hctx := inCtx_eval hdecs body
          cases ho : (evaluateHOLFiniteState (decClockHOLFinite s) body).1 with
          | none =>
            simp only []
            intro hto
            have b1 := (hbody _ hdecs hpre.1 hpre.2 (by rw [ho]; simp [Good])).1 (Or.inl ho)
            have hI := hinv _ hdecs hpre (by rw [ho]; trivial)
            rw [ho] at hI
            rw [hμclk s, hpotd] at b1
            have r1 := ih _ hctx (hI (Or.inl rfl)) (fun _ => by omega) hto
            exact ⟨fun hN => by have := r1.1 hN; omega, fun hA => by have := r1.2 hA; omega⟩
          | some r =>
            cases r with
            | «continue» =>
              simp only []
              intro hto
              have b1 := (hbody _ hdecs hpre.1 hpre.2 (by rw [ho]; simp [Good])).1 (Or.inr ho)
              have hI := hinv _ hdecs hpre (by rw [ho]; trivial)
              rw [ho] at hI
              rw [hμclk s, hpotd] at b1
              have r1 := ih _ hctx (hI (Or.inr rfl)) (fun _ => by omega) hto
              exact ⟨fun hN => by have := r1.1 hN; omega, fun hA => by have := r1.2 hA; omega⟩
            | «break» =>
              simp only []
              intro _
              exact absurd ho (hbody _ hdecs hpre.1 hpre.2 (by rw [ho]; simp [Good])).2.1
            | _ =>
              simp only []
              intro hto
              have b2 := (hbody _ hdecs hpre.1 hpre.2 (by rw [ho]; exact hto)).2.2
                ⟨by rw [ho]; simp, by rw [ho]; simp⟩
              rw [hμclk s, hpotd] at b2
              refine ⟨fun hN => ?_, fun _ => by omega⟩
              rcases hN with h | ⟨v, h⟩
              · cases h
              · exact absurd (ho.trans h) (b2.1 v)
      · intro _; exact ⟨fun _ => by dsimp only; omega, fun hA => absurd (Or.inl rfl) hA⟩
    · intro hto; exact absurd rfl hto.2

theorem amhp_while_weighted
    {I : State σ → Prop} {c : ExpHOL 64} {body : ProgHOL 64}
    (μ : State σ → Nat) (M W Be : Nat)
    (hclk : ∀ s, I s → I (decClockHOLFinite s))
    (hμclk : ∀ s, μ (decClockHOLFinite s) = μ s)
    (hbody : ∀ s, InCtx s X → I s → CondTrue s c → Good (evaluateHOLFiniteState s body).1 →
      let res := evaluateHOLFiniteState s body
      ((res.1 = none ∨ res.1 = some .continue) →
        μ res.2 < μ s ∧
        s.clock + 1 + hpPotPure res.2 + μ res.2 * W ≤ res.2.clock + hpPotPure s + μ s * W) ∧
      (res.1 ≠ some .break) ∧
      ((res.1 ≠ none ∧ res.1 ≠ some .continue) →
        (∀ v, res.1 ≠ some (.returned v)) ∧
        s.clock + 1 ≤ res.2.clock + hpPotPure s + μ s * W + Be))
    (hinv : Hoare σ X (fun s => I s ∧ CondTrue s c) body
      (fun r t => r = none ∨ r = some .continue → I t))
    (hM : ∀ s, InCtx s X → I s → CondTrue s c → μ s ≤ M) :
    AmortHp σ X I (.while c body) (M * W) (M * W + Be) := by
  intro s hs hi hg
  by_cases hc : CondTrue s c
  · have h1 := amhp_while_weighted_aux μ W Be hclk hμclk hbody hinv M s hs hi (fun _ => hM s hs hi hc) hg
    have hmul : μ s * W ≤ M * W := Nat.mul_le_mul_right W (hM s hs hi hc)
    exact ⟨fun hN => by have := h1.1 hN; omega, fun hA => by have := h1.2 hA; omega⟩
  · revert hg
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.while c body)]
    dsimp only
    split
    · rename_i w hw
      split
      · rename_i hne; exact absurd ⟨w, hw, hne⟩ hc
      · intro _; exact ⟨fun _ => by dsimp only; omega, fun hA => absurd (Or.inl rfl) hA⟩
    · intro hg; exact absurd rfl hg.2

/-! ## 2. Amortized `op_dispatch` and `run_frames` heap-monotonicity hypotheses -/

/-- Pure-heap amortized gas-weighted specification for `op_dispatch`. -/
def OpAmortHpCost (σ : Type) (X : Ctx 64) (J : State σ → Prop) (Φ : State σ → Nat)
    (M R Bab : Nat) : Prop :=
  ∀ vs body callee rs, lookupCodeHOLFinite X.code.lookup (nm "op_dispatch") vs = some (body, callee, rs) →
    ∀ s, InCtx s X → s.locals = callee → vs.length = 1 → J s → Φ s ≤ M → Ready s →
      Good (evaluateHOLFiniteState s body).1 →
      let res := evaluateHOLFiniteState s body
      (∀ v, res.1 = some (.returned v) →
        s.clock + hpPotPure res.2 ≤ res.2.clock + hpPotPure s + R * (Φ s - Φ res.2)) ∧
      (∀ v, res.1 = some (.exception nmEvmErr v) →
        s.clock + hpPotPure res.2 ≤ res.2.clock + hpPotPure s + R * (Φ s + act res.2 - Φ res.2)) ∧
      (∀ r, res.1 = some r → (∀ v, r ≠ .returned v) → (∀ v, r ≠ .exception nmEvmErr v) →
        s.clock ≤ res.2.clock + hpPotPure s + Bab)

/-- Heap-monotonicity hypotheses for the three auxiliary callees of `run_frames`
(all discharged in 1 line from `KeepH` in `BundleX`). -/
structure RFHpMono (σ : Type) (X : Ctx 64) (J : State σ → Prop) (Φ : State σ → Nat) (M : Nat) : Prop where
  excHp : FunSpec σ X (nm "frame_exception") (fun vs s r t => Good (some r) → vs.length = 1 →
    J s → Φ s ≤ M → ∀ v, r = .returned v → hpOf s ≤ hpOf t)
  epiHp : FunSpec σ X (nm "frame_epilogue") (fun vs s r t => Good (some r) → vs = [] →
    J s → Φ s ≤ M → ∀ v, r = .returned v → hpOf s ≤ hpOf t)
  finHp : FunSpec σ X (nm "finish_child") (fun vs s r t => Good (some r) → vs = [] →
    J s → Φ s ≤ M → KindNZ s →
      (∀ v, r = .returned v → hpOf s ≤ hpOf t) ∧
      (∀ v, r = .exception nmEvmErr v → hpOf s ≤ hpOf t))

private theorem hpOf_le_of_keepH {C : Cfg} {H : Hooks σ} {Γ Γ' : Gam} {s t : State σ}
    (hG : G C H Γ s) (hG' : G C H Γ' t) (hk : KeepH C Γ Γ' s t) :
    hpOf s ≤ hpOf t := by
  obtain ⟨p, hp, hord, -⟩ := id hG
  obtain ⟨p', hp', -⟩ := id hG'
  rw [hpOf_of hp, hpOf_of hp']
  exact (hk p p' hp hp' hord).1

theorem rfHpMono_of_bundleX {C : Cfg} {H : Hooks σ} {tEV tCK M Bop Bexc Bepi Bfin : Nat}
    {P : Gam → MemSafe.Mem → Ptrs → Frame → Prop} {R : Gam → MemSafe.Mem → Frame → Frame → Prop}
    (B : BundleX σ X C H tEV tCK M P R Bop Bexc Bepi Bfin) :
    RFHpMono σ X (RFJX C H tEV tCK P R) Phi M where
  excHp := FunSpec.mono B.excSum fun vs s r t hR hg hlen ⟨⟨Γ, hG, hch⟩, hJ⟩ hΦ v hv => by
    obtain ⟨Γ', hG', -, -, hk, -⟩ := hR hg (hv ▸ not_abortive_ret v) Γ hG ⟨hlen, ⟨hch, hΦ⟩, hJ⟩
    exact hpOf_le_of_keepH hG hG' (hk v hv)
  epiHp := FunSpec.mono B.epiSum fun vs s r t hR hg hlen ⟨⟨Γ, hG, hch⟩, hJ⟩ hΦ v hv => by
    obtain ⟨Γ', hG', -, -, hk, -⟩ := hR hg (hv ▸ not_abortive_ret v) Γ hG ⟨hlen, ⟨hch, hΦ⟩, hJ⟩
    exact hpOf_le_of_keepH hG hG' (hk v hv)
  finHp := FunSpec.mono B.finSum fun vs s r t hR hg hlen ⟨⟨Γ, hG, hch⟩, hJ⟩ hΦ hkd => by
    refine ⟨fun v hv => ?_, fun v hv => ?_⟩
    · obtain ⟨Γ', hG', -, -, -, hk1, -⟩ := hR hg (hv ▸ not_abortive_ret v) Γ hG ⟨hlen, ⟨hch, hΦ, hkd⟩, hJ⟩
      exact hpOf_le_of_keepH hG hG' (hk1 v hv)
    · obtain ⟨Γ', hG', -, -, -, -, hk2, -⟩ := hR hg (hv ▸ not_abortive_evm v) Γ hG ⟨hlen, ⟨hch, hΦ, hkd⟩, hJ⟩
      exact hpOf_le_of_keepH hG hG' (hk2 v hv)

/-! ## 3. Amortized `opCall`, `rfStep`, `rfFin`, `rfLoopBody`, and `run_frames` -/

private theorem opCall_amhp_weighted {J : State σ → Prop} {Φ : State σ → Nat}
    {M Bop Bexc Bepi Bfin R Bab : Nat}
    (H : RFHyps σ X J Φ M Bop Bexc Bepi Bfin)
    (HM : RFHpMono σ X J Φ M)
    (hW : OpAmortHpCost σ X J Φ M R Bab) (hBab : Bop + Bexc + 1 ≤ Bab) :
    ∀ s, InCtx s X → J s → Φ s ≤ M → Ready s →
      Good (evaluateHOLFiniteState s opCall).1 →
      let res := evaluateHOLFiniteState s opCall
      (res.1 = none →
        Φ res.2 < Φ s ∧
        s.clock + 1 + hpPotPure res.2 + Φ res.2 * rfStepW R Bexc Bepi Bfin ≤
          res.2.clock + hpPotPure s + Φ s * rfStepW R Bexc Bepi Bfin) ∧
      (res.1 ≠ none →
        s.clock + 1 ≤ res.2.clock + hpPotPure s + (Bab + 2)) := by
  intro s hs hJs hΦs hrdy hg
  set W := rfStepW R Bexc Bepi Bfin with hWdef
  have hWR : R + Bexc + 3 ≤ W := le_max_left _ _
  have hg' := hg
  revert hg'
  unfold opCall
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.call _ (nm "op_dispatch") [opByte])]
  dsimp only
  split
  · intro hg'; exact absurd rfl hg'.2
  · rename_i vs hvs
    rw [hs.1]
    split
    · intro hg'; exact absurd rfl hg'.2
    · rename_i body callee rs hlook
      split
      · intro hg'; exact absurd rfl hg'.1
      · rename_i hclk
        have heCtx : InCtx (callEntryStateHOLFinite s callee) X := hs
        have hceClk : (callEntryStateHOLFinite s callee).clock + 1 = s.clock := by
          simp [callEntryStateHOLFinite]; omega
        have hcePot : hpPotPure (callEntryStateHOLFinite s callee) = hpPotPure s := rfl
        have hJe : J (callEntryStateHOLFinite s callee) := (H.hJ.entry s callee).mpr hJs
        have hΦe : Φ (callEntryStateHOLFinite s callee) = Φ s := H.hΦ.entry s callee
        have hre : Ready (callEntryStateHOLFinite s callee) := hrdy
        cases hres : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
        | mk r st =>
          try dsimp only
          cases r with
          | none => intro hg'; exact absurd rfl hg'.2
          | some rv =>
            cases rv with
            | returned v =>
              dsimp only
              split
              · intro _
                have hGoodB : Good (evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body).1 := by
                  rw [hres]; simp [Good]
                have hOpW := (hW vs body callee rs hlook _ heCtx rfl (evs_one hvs) hJe
                  (by rw [hΦe]; exact hΦs) hre hGoodB).1 v (by rw [hres])
                rw [hres] at hOpW; dsimp only at hOpW
                have hOpS := (H.opS vs body callee rs hlook _ heCtx rfl (.returned v) (by rw [hres])
                  (by simp [Good]) (evs_one hvs) hJe (by rw [hΦe]; exact hΦs) hre).1 v rfl
                rw [hres] at hOpS; dsimp only at hOpS
                rw [hΦe] at hOpW hOpS
                rw [hcePot] at hOpW
                have hΦloc : Φ { st with locals := s.locals } = Φ st := H.hΦ.loc st s.locals
                have hPotloc : hpPotPure { st with locals := s.locals } = hpPotPure st := rfl
                refine ⟨fun _ => ?_, fun h => absurd rfl h⟩
                dsimp only
                rw [hΦloc, hPotloc]
                have hΔ : 1 ≤ Φ s - Φ st := by omega
                have hmul : R * (Φ s - Φ st) + 2 ≤ W * (Φ s - Φ st) := by
                  have h1 : (R + 2) * (Φ s - Φ st) ≤ W * (Φ s - Φ st) :=
                    Nat.mul_le_mul_right _ (by omega)
                  have h2 : R * (Φ s - Φ st) + 2 ≤ (R + 2) * (Φ s - Φ st) := by
                    rw [Nat.add_mul]; omega
                  omega
                have hsub : Φ s * W = Φ st * W + (Φ s - Φ st) * W := by
                  rw [← Nat.add_mul, Nat.add_sub_of_le (by omega)]
                rw [Nat.mul_comm W (Φ s - Φ st)] at hmul
                have hst_clk : ({ st with locals := s.locals } : State σ).clock = st.clock := rfl
                exact ⟨hOpS.2, by omega⟩
              · intro hg'; exact absurd rfl hg'.2
            | exception eid v =>
              dsimp only
              split
              · rename_i heq
                subst heq
                split
                · split
                  · intro hg'
                    have hGoodB : Good (evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body).1 := by
                      rw [hres]; simp [Good]
                    have hOpW := (hW vs body callee rs hlook _ heCtx rfl (evs_one hvs) hJe
                      (by rw [hΦe]; exact hΦs) hre hGoodB).2.1 v (by rw [hres])
                    rw [hres] at hOpW; dsimp only at hOpW
                    have hOpS := (H.opS vs body callee rs hlook _ heCtx rfl (.exception nmEvmErr v) (by rw [hres])
                      (by simp [Good]) (evs_one hvs) hJe (by rw [hΦe]; exact hΦs) hre).2 v rfl
                    rw [hres] at hOpS; dsimp only at hOpS
                    rw [hΦe] at hOpW hOpS
                    rw [hcePot] at hOpW
                    set u := setVarHOLFinite nmErr v { st with locals := s.locals } with hudef
                    have huCtx : InCtx u X := inCtx_eval heCtx body |> fun hst => by
                      rw [hres] at hst; exact hst
                    have hExcC : u.clock ≤ (evaluateHOLFiniteState u (excH nmErr)).2.clock + (1 + Bexc + 0) :=
                      (cost_call (Bh := 0) H.excC (fun _ _ _ _ h => by cases h) u huCtx hg').1
                    have hresclk : ({ (evaluateHOLFiniteState u (excH nmErr)).2 with
                        locals := (evaluateHOLFiniteState u (excH nmErr)).2.locals.resVarEq
                          (nmErr, s.locals.lookup nmErr) } : State σ).clock =
                        (evaluateHOLFiniteState u (excH nmErr)).2.clock := rfl
                    have hrespot : hpPotPure { (evaluateHOLFiniteState u (excH nmErr)).2 with
                        locals := (evaluateHOLFiniteState u (excH nmErr)).2.locals.resVarEq
                          (nmErr, s.locals.lookup nmErr) } =
                        hpPotPure (evaluateHOLFiniteState u (excH nmErr)).2 := rfl
                    have huclk : u.clock = st.clock := rfl
                    refine ⟨fun hnone => ?_, fun _ => ?_⟩
                    · have hExcH := excH_hoare H (x := nmErr) (ls := s.locals) (v := v)
                        hOpS.1 hOpS.2 hΦs u huCtx rfl (by rw [hnone]; trivial)
                      rw [hnone] at hExcH
                      have hΦf : Φ { (evaluateHOLFiniteState u (excH nmErr)).2 with
                          locals := (evaluateHOLFiniteState u (excH nmErr)).2.locals.resVarEq
                            (nmErr, s.locals.lookup nmErr) } =
                          Φ (evaluateHOLFiniteState u (excH nmErr)).2 := H.hΦ.res _ _ _
                      have hExcBoth : Φ (evaluateHOLFiniteState u (excH nmErr)).2 + act st ≤ Φ st ∧
                          hpOf st ≤ hpOf (evaluateHOLFiniteState u (excH nmErr)).2 := by
                        have hstep : Hoare σ X (fun t => t = u) (excH nmErr)
                            (fun r t => r = none ∧ Φ t + act st ≤ Φ st ∧ hpOf st ≤ hpOf t) := by
                          refine hoare_callD (FunSpec.and H.excS HM.excHp) ?_
                          intro s1 _ hs1 vs1 hvs1 cal1 v1 st1 ⟨hR1, hHp1⟩ _
                          subst hs1
                          have hJ1 : J (callEntryStateHOLFinite u cal1) :=
                            (H.hJ.entry _ _).mpr ((H.hJ.setVar _ _ _).mpr ((H.hJ.loc _ _).mpr hOpS.1))
                          have hΦ1 : Φ (callEntryStateHOLFinite u cal1) = Φ st := by
                            rw [H.hΦ.entry, H.hΦ.setVar, H.hΦ.loc]
                          have hle1 := act_le st
                          obtain ⟨-, hΦ'⟩ := hR1 (by simp [Good]) (evs_one hvs1) hJ1
                            (by rw [hΦ1]; omega) v1 rfl
                          have hhp' := hHp1 (by simp [Good]) (evs_one hvs1) hJ1
                            (by rw [hΦ1]; omega) v1 rfl
                          rw [hΦ1] at hΦ'
                          have hhp_eq : hpOf (callEntryStateHOLFinite u cal1) = hpOf st := rfl
                          have hhp_loc : hpOf { st1 with locals := u.locals } = hpOf st1 := rfl
                          rw [hhp_eq] at hhp'
                          exact ⟨rfl, by rw [H.hΦ.loc]; exact hΦ', by rw [hhp_loc]; exact hhp'⟩
                        have h2 := hstep u huCtx rfl (by rw [hnone]; trivial)
                        rw [hnone] at h2
                        exact h2.2
                      have hΦdrop := hExcBoth.1
                      have hPotDrop : hpPotPure (evaluateHOLFiniteState u (excH nmErr)).2 ≤ hpPotPure st :=
                        hpPotPure_anti hExcBoth.2
                      have hΔ : 1 ≤ Φ s - Φ (evaluateHOLFiniteState u (excH nmErr)).2 := by omega
                      have hact_le : Φ s + act st - Φ st ≤ Φ s - Φ (evaluateHOLFiniteState u (excH nmErr)).2 := by
                        omega
                      have hRle : R * (Φ s + act st - Φ st) ≤ R * (Φ s - Φ (evaluateHOLFiniteState u (excH nmErr)).2) :=
                        Nat.mul_le_mul_left R hact_le
                      have hmul : R * (Φ s - Φ (evaluateHOLFiniteState u (excH nmErr)).2) + (Bexc + 3) ≤
                          (Φ s - Φ (evaluateHOLFiniteState u (excH nmErr)).2) * W := by
                        have h1 : (R + Bexc + 3) * (Φ s - Φ (evaluateHOLFiniteState u (excH nmErr)).2) ≤
                            W * (Φ s - Φ (evaluateHOLFiniteState u (excH nmErr)).2) :=
                          Nat.mul_le_mul_right _ hWR
                        have hBmul : Bexc ≤ Bexc * (Φ s - Φ (evaluateHOLFiniteState u (excH nmErr)).2) :=
                          Nat.le_mul_of_pos_right Bexc hΔ
                        have h2 : R * (Φ s - Φ (evaluateHOLFiniteState u (excH nmErr)).2) + (Bexc + 3) ≤
                            (R + Bexc + 3) * (Φ s - Φ (evaluateHOLFiniteState u (excH nmErr)).2) := by
                          rw [Nat.add_mul, Nat.add_mul]; omega
                        rw [Nat.mul_comm W _] at h1
                        omega
                      have hsub : Φ s * W =
                          Φ (evaluateHOLFiniteState u (excH nmErr)).2 * W +
                          (Φ s - Φ (evaluateHOLFiniteState u (excH nmErr)).2) * W := by
                        rw [← Nat.add_mul, Nat.add_sub_of_le (by omega)]
                      exact ⟨hExcH.2.2.2, by omega⟩
                    · have hOpC := H.opC vs body callee rs hlook _ heCtx ⟨rfl, evs_one hvs, hJe,
                        by rw [hΦe]; exact hΦs, hre⟩ hGoodB
                      rw [hres] at hOpC; dsimp only at hOpC
                      omega
                  · intro hg'; exact absurd rfl hg'.2
                · intro hg'; exact absurd rfl hg'.2
              · rename_i hne
                intro hg'
                have heid : eid ≠ nmEvmErr := fun h => by rw [h] at hne; simp at hne
                have hGoodB : Good (evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body).1 := by
                  rw [hres]; exact hg'
                have hOpW := (hW vs body callee rs hlook _ heCtx rfl (evs_one hvs) hJe
                  (by rw [hΦe]; exact hΦs) hre hGoodB).2.2 (.exception eid v) (by rw [hres])
                  (fun _ h => by cases h) (fun _ h => by cases h; exact heid rfl)
                rw [hres] at hOpW; dsimp only at hOpW
                rw [hcePot] at hOpW
                exact ⟨(fun h => by cases h),
                  (fun _ => by change s.clock + 1 ≤ st.clock + hpPotPure s + (Bab + 2); omega)⟩
            | finalFfi _ =>
              dsimp only
              intro hg'
              have hGoodB : Good (evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body).1 := by
                rw [hres]; exact hg'
              have hOpW := (hW vs body callee rs hlook _ heCtx rfl (evs_one hvs) hJe
                (by rw [hΦe]; exact hΦs) hre hGoodB).2.2 _ (by rw [hres])
                (fun _ h => by cases h) (fun _ h => by cases h)
              rw [hres] at hOpW; dsimp only at hOpW
              rw [hcePot] at hOpW
              exact ⟨(fun h => by cases h),
                (fun _ => by change s.clock + 1 ≤ st.clock + hpPotPure s + (Bab + 2); omega)⟩
            | timeOut => dsimp only; intro hg'; exact absurd rfl hg'.1
            | error | «break» | «continue» => dsimp only; intro hg'; exact absurd rfl hg'.2

private theorem step_amhp_disp {J : State σ → Prop} {Φ : State σ → Nat}
    {M Bop Bexc Bepi Bfin R Bab : Nat}
    (H : RFHyps σ X J Φ M Bop Bexc Bepi Bfin) (HM : RFHpMono σ X J Φ M)
    (hW : OpAmortHpCost σ X J Φ M R Bab) (hBab : Bop + Bexc + 1 ≤ Bab)
    {t0 : State σ} (ht0 : InCtx t0 X) (hD : DispP t0) (hJs : J t0) (hΦs : Φ t0 ≤ M)
    (hg : Good (evaluateHOLFiniteState t0 rfStep).1) :
    let res := evaluateHOLFiniteState t0 rfStep
    (res.1 = none →
      Φ res.2 < Φ t0 ∧
      t0.clock + 1 + hpPotPure res.2 + Φ res.2 * rfStepW R Bexc Bepi Bfin ≤
        res.2.clock + hpPotPure t0 + Φ t0 * rfStepW R Bexc Bepi Bfin) ∧
    (res.1 ≠ none →
      t0.clock + 1 ≤ res.2.clock + hpPotPure t0 + (Bab + 2)) := by
  obtain ⟨hd0, hs0, v0, hv0, he0⟩ := hD
  set u1 := setVarHOLFinite nmPc v0 t0
  set u2 := setVarHOLFinite nmErr (.val (.word (BitVec.ofNat 64 0))) u1
  have hstep : evaluateHOLFiniteState t0 rfStep =
      let r := evaluateHOLFiniteState u2 opCall
      (r.1, { r.2 with locals := ((r.2.locals.resVarEq (nmErr, u1.locals.lookup nmErr)).resVarEq
          (nmPc, t0.locals.lookup nmPc)) }) := by
    unfold rfStep
    rw [evaluateHOLFiniteState_eq_evaluate_def t0 (.ite condDone _ _)]
    dsimp only
    split
    · rename_i w hw
      change ev t0 condDone = some (.val (.word w)) at hw
      rw [hd0] at hw
      simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hw
      subst hw; rw [if_pos rfl]
      rw [evaluateHOLFiniteState_eq_evaluate_def t0 (.ite condStop _ _)]
      dsimp only
      split
      · rename_i w2 hw2
        change ev t0 condStop = some (.val (.word w2)) at hw2
        rw [hs0] at hw2
        simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hw2
        subst hw2; rw [if_pos rfl]
        rw [evaluateHOLFiniteState_eq_evaluate_def t0 (.dec nmPc .one _ _)]
        dsimp only
        split
        · rename_i hn; exact absurd hv0 (by change ev t0 (gLoad "ev" 0) = none at hn; rw [hn]; simp)
        · rename_i v hv
          change ev t0 (gLoad "ev" 0) = some v at hv
          rw [hv0] at hv; cases hv
          have hsh0 : shapeEqHOL .one (shapeOfHOLExact v0) = true := by
            obtain ⟨_, _, hv1⟩ := ev_gLoad hv0
            rw [hv1]; simp [shapeEqHOL, shapeOfHOLExact]
          rw [if_pos hsh0]
          rw [evaluateHOLFiniteState_eq_evaluate_def u1 (.ite condEnd _ _)]
          dsimp only
          split
          · rename_i w3 hw3
            change ev u1 condEnd = some (.val (.word w3)) at hw3
            rw [he0] at hw3
            simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hw3
            subst hw3; rw [if_pos rfl]
            rw [evaluateHOLFiniteState_eq_evaluate_def u1 (.dec nmErr .one (cw 0) opCall)]
            dsimp only
            split
            · rename_i hn; exact absurd (ev_cw u1 0) (by change ev u1 (cw 0) = none at hn; rw [hn]; simp)
            · rename_i v2 hv2
              change ev u1 (cw 0) = some v2 at hv2
              rw [ev_cw u1 0] at hv2; cases hv2
              rw [if_pos (by simp [shapeEqHOL, shapeOfHOLExact])]
          · rename_i hne; exact absurd he0 (hne 0)
      · rename_i hne; exact absurd hs0 (hne 0)
    · rename_i hne; exact absurd hd0 (hne 0)
  have hg2 : Good (evaluateHOLFiniteState u2 opCall).1 := by rw [hstep] at hg; exact hg
  have hJu2 : J u2 := (H.hJ.setVar _ _ _).mpr ((H.hJ.setVar _ _ _).mpr hJs)
  have hΦu2 : Φ u2 = Φ t0 := by rw [H.hΦ.setVar, H.hΦ.setVar]
  have hru2 : Ready u2 := ⟨doneZ_of hd0, runNZ_of hs0⟩
  have hop := opCall_amhp_weighted H HM hW hBab u2 ht0 hJu2 (by rw [hΦu2]; exact hΦs) hru2 hg2
  rw [hstep]; dsimp only
  have hΦres : Φ { (evaluateHOLFiniteState u2 opCall).2 with
      locals := ((evaluateHOLFiniteState u2 opCall).2.locals.resVarEq (nmErr, u1.locals.lookup nmErr)).resVarEq
        (nmPc, t0.locals.lookup nmPc) } = Φ (evaluateHOLFiniteState u2 opCall).2 := by
    rw [H.hΦ.loc]
  have hPotRes : hpPotPure { (evaluateHOLFiniteState u2 opCall).2 with
      locals := ((evaluateHOLFiniteState u2 opCall).2.locals.resVarEq (nmErr, u1.locals.lookup nmErr)).resVarEq
        (nmPc, t0.locals.lookup nmPc) } = hpPotPure (evaluateHOLFiniteState u2 opCall).2 := rfl
  have hPotu2 : hpPotPure u2 = hpPotPure t0 := rfl
  rw [hΦres, hPotRes]
  rw [hΦu2, hPotu2] at hop
  exact hop

/-- A non-dispatching `rfStep` only assigns local `done = 1`, so `hpOf` is unchanged. -/
private theorem step_hp_nd (t0 : State σ) (hD : ¬ DispP t0) :
    Hoare σ X (fun t => t = t0) rfStep (fun r t => r = none ∧ hpOf t0 ≤ hpOf t) := by
  have hsd : ∀ {P : State σ → Prop}, (∀ s, P s → hpOf t0 ≤ hpOf s) →
      Hoare σ X P setDone (fun r t => r = none ∧ hpOf t0 ≤ hpOf t) := fun h =>
    hoare_assign fun s _ hP _ _ _ => ⟨rfl, h s hP⟩
  refine hoare_ite (hsd fun s h => by rw [h.1]) ?_
  refine hoare_ite (hsd fun s h => by rw [h.1.1]) ?_
  refine hoare_dec fun s _ ⟨⟨hs, hd0⟩, hs0⟩ v hv _ => ?_
  refine hoare_post (Q := fun r t => r = none ∧ hpOf t0 ≤ hpOf t) ?_ (fun _ _ _ _ h => h)
  refine hoare_ite (hsd fun u hu => by rw [hu.1, hs]; exact le_rfl) ?_
  exact hoare_false' fun u ⟨hu, he0⟩ => by subst hu; subst hs; exact hD ⟨hd0, hs0, v, hv, he0⟩

/-- `rfExit` only writes globals `ev`, `cur_cont` and local `go`, leaving `hpOf` unchanged. -/
private theorem rfExit_hp (h0 : Nat) :
    Hoare σ X (fun s => h0 ≤ hpOf s) rfExit (fun r t => r = none ∧ h0 ≤ hpOf t) := by
  have hgl : ∀ (g : MlS) (e : ExpHOL 64), g ≠ gHeap → g ≠ gFrame → g ≠ gScratch →
      Hoare σ X (fun s => h0 ≤ hpOf s) (.assign .global g e) (fun r t => r = none ∧ h0 ≤ hpOf t) := by
    intro g e h1 h2 h3
    refine hoare_assignK fun s _ hP v _ _ => ?_
    refine ⟨rfl, ?_⟩
    have hpt : ptrsOf (setGlobalHOLFinite g v s) = ptrsOf s := by
      unfold ptrsOf gword
      have l1 : (setGlobalHOLFinite g v s).globals.lookup gHeap = s.globals.lookup gHeap :=
        lookup_update_ne _ _ h1
      have l2 : (setGlobalHOLFinite g v s).globals.lookup gFrame = s.globals.lookup gFrame :=
        lookup_update_ne _ _ h2
      have l3 : (setGlobalHOLFinite g v s).globals.lookup gScratch = s.globals.lookup gScratch :=
        lookup_update_ne _ _ h3
      rw [l1, l2, l3]
    show h0 ≤ hpOf (setGlobalHOLFinite g v s)
    unfold hpOf; rw [hpt]; exact hP
  refine hoare_seq (hgl nmEv _ (by decide) (by decide) (by decide)) (fun _ _ _ hr _ h => absurd h.1 hr) ?_
  refine hoare_seq (hoare_pre (hgl nmCC _ (by decide) (by decide) (by decide)) fun _ _ h => h.2)
    (fun _ _ _ hr _ h => absurd h.1 hr) ?_
  exact hoare_assign fun s _ hP _ _ _ => ⟨rfl, hP.2⟩

/-- `rfFin` preserves `hpOf` on tracked (`none`) completion. -/
private theorem fin_hp {J : State σ → Prop} {Φ : State σ → Nat}
    {M Bop Bexc Bepi Bfin : Nat}
    (H : RFHyps σ X J Φ M Bop Bexc Bepi Bfin) (HM : RFHpMono σ X J Φ M)
    {K : Nat} {G : BitVec 64} (hK : K ≤ M) (h0 : Nat) :
    Hoare σ X (fun s => StepPost J Φ K G none s ∧ h0 ≤ hpOf s) rfFin
      (fun r t => r = none ∧ h0 ≤ hpOf t) := by
  refine hoare_ite ?_ (hoare_skip fun _ _ h => ⟨rfl, h.1.2⟩)
  refine hoare_pre (P := fun s => J s ∧ Φ s ≤ M ∧ h0 ≤ hpOf s) ?_ ?_
  · refine hoare_seq (R := fun r t => r = none ∧ J t ∧ Φ t ≤ M ∧ h0 ≤ hpOf t)
      (hoare_skip fun _ _ h => ⟨rfl, h⟩) (fun _ _ _ hr _ h => absurd h.1 hr) ?_
    refine hoare_seq (R := fun r t => r = none ∧ J t ∧ Φ t ≤ M ∧ h0 ≤ hpOf t)
      (hoare_callD (FunSpec.and H.epiS HM.epiHp) fun s _ ⟨_, hJs, hΦs, hh0⟩ vs hvs callee v st ⟨hR, hHp⟩ _ => by
        have hR' := hR (by simp [Good]) (evs_zero hvs) ((H.hJ.entry _ _).mpr hJs)
          (by rw [H.hΦ.entry]; exact hΦs) v rfl
        have hHp' := hHp (by simp [Good]) (evs_zero hvs) ((H.hJ.entry _ _).mpr hJs)
          (by rw [H.hΦ.entry]; exact hΦs) v rfl
        rw [H.hΦ.entry] at hR'
        have hhp_in : hpOf (callEntryStateHOLFinite s callee) = hpOf s := rfl
        have hhp_out : hpOf { st with locals := s.locals } = hpOf st := rfl
        rw [hhp_in] at hHp'
        exact ⟨rfl, (H.hJ.loc _ _).mpr hR'.1, by rw [H.hΦ.loc]; omega, by rw [hhp_out]; omega⟩)
      (fun _ _ _ hr _ h => absurd h.1 hr) ?_
    refine hoare_ite (hoare_pre (rfExit_hp h0) fun _ _ h => h.1.2.2.2) ?_
    refine hoare_dec fun s _ ⟨⟨_, hJs, hΦs, hh0⟩, hk⟩ _ _ _ => ?_
    refine hoare_post (Q := fun r t => r = none ∧ h0 ≤ hpOf t) ?_ (fun _ _ _ _ h => h)
    refine hoare_pre (P := fun u => J u ∧ Φ u ≤ M ∧ KindNZ u ∧ h0 ≤ hpOf u) ?_ fun u _ hu => by
      subst hu
      exact ⟨(H.hJ.setVar _ _ _).mpr hJs, by rw [H.hΦ.setVar]; exact hΦs, kindNZ_of hk, hh0⟩
    refine hoare_callH (FunSpec.and H.finS HM.finHp) ?_ ?_
    · rintro s1 - ⟨hJ1, hΦ1, hkd1, hh1⟩ vs hvs callee v st ⟨hR, hHp⟩ _
      have hHp' := (hHp (by simp [Good]) (evs_zero hvs) ((H.hJ.entry _ _).mpr hJ1)
        (by rw [H.hΦ.entry]; exact hΦ1) hkd1).1 v rfl
      have hhp_in : hpOf (callEntryStateHOLFinite s1 callee) = hpOf s1 := rfl
      have hhp_out : hpOf { st with locals := s1.locals } = hpOf st := rfl
      rw [hhp_in] at hHp'
      exact ⟨fun _ => ⟨rfl, by rw [hhp_out]; omega⟩, fun _ _ h => by cases h⟩
    · rintro s1 - ⟨hJ1, hΦ1, hkd1, hh1⟩ vs hvs callee v st ⟨hR, hHp⟩ _
      have hR' := (hR (by simp [Good]) (evs_zero hvs) ((H.hJ.entry _ _).mpr hJ1)
        (by rw [H.hΦ.entry]; exact hΦ1) hkd1).2 v rfl
      have hHp' := (hHp (by simp [Good]) (evs_zero hvs) ((H.hJ.entry _ _).mpr hJ1)
        (by rw [H.hΦ.entry]; exact hΦ1) hkd1).2 v rfl
      rw [H.hΦ.entry] at hR'
      have hhp_in : hpOf (callEntryStateHOLFinite s1 callee) = hpOf s1 := rfl
      rw [hhp_in] at hHp'
      have hle := act_le st
      refine hoare_callD HM.excHp fun s2 _ hs2 vs2 hvs2 cal2 v2 st2 hHp2 _ => ?_
      subst hs2
      have hJ2 : J (callEntryStateHOLFinite (setVarHOLFinite nmErr2 v { st with locals := s1.locals }) cal2) :=
        (H.hJ.entry _ _).mpr ((H.hJ.setVar _ _ _).mpr ((H.hJ.loc _ _).mpr hR'.1))
      have hΦ2 : Φ (callEntryStateHOLFinite (setVarHOLFinite nmErr2 v { st with locals := s1.locals }) cal2) = Φ st := by
        rw [H.hΦ.entry, H.hΦ.setVar, H.hΦ.loc]
      have hHp2' := hHp2 (by simp [Good]) (evs_one hvs2) hJ2 (by rw [hΦ2]; omega) v2 rfl
      have hhp2_in : hpOf (callEntryStateHOLFinite (setVarHOLFinite nmErr2 v { st with locals := s1.locals }) cal2) = hpOf st := rfl
      have hhp2_out : hpOf { st2 with locals := (setVarHOLFinite nmErr2 v { st with locals := s1.locals }).locals } = hpOf st2 := rfl
      rw [hhp2_in] at hHp2'
      exact ⟨rfl, by rw [hhp2_out]; omega⟩
  · rintro s - ⟨⟨⟨-, -, hJs, hdone⟩, hh0⟩, w, hw, hw0⟩
    refine ⟨hJs, ?_, hh0⟩
    rcases hdone with ⟨hd, -⟩ | ⟨-, h⟩
    · have := ev_cmp0 (ev_lv_eq hd) hw
      rw [this] at hw0; exact absurd (by decide) hw0
    · omega

private theorem loopBody_amhp_weighted {J : State σ → Prop} {Φ : State σ → Nat}
    {M Bop Bexc Bepi Bfin R Bab : Nat}
    (H : RFHyps σ X J Φ M Bop Bexc Bepi Bfin) (HM : RFHpMono σ X J Φ M)
    (hW : OpAmortHpCost σ X J Φ M R Bab) (hBab : Bop + Bexc + 1 ≤ Bab) :
    ∀ s, InCtx s X → rfI J Φ M s → CondTrue s rfCond → Good (evaluateHOLFiniteState s rfLoopBody).1 →
      let res := evaluateHOLFiniteState s rfLoopBody
      ((res.1 = none ∨ res.1 = some .continue) →
        rfμ Φ res.2 < rfμ Φ s ∧
        s.clock + 1 + hpPotPure res.2 + rfμ Φ res.2 * rfStepW R Bexc Bepi Bfin ≤
          res.2.clock + hpPotPure s + rfμ Φ s * rfStepW R Bexc Bepi Bfin) ∧
      (res.1 ≠ some .break) ∧
      ((res.1 ≠ none ∧ res.1 ≠ some .continue) →
        (∀ v, res.1 ≠ some (.returned v)) ∧
        s.clock + 1 ≤ res.2.clock + hpPotPure s + rfμ Φ s * rfStepW R Bexc Bepi Bfin + (Bab + 2)) := by
  intro s hs hi hc hg
  have hiter_all := iter_hoare H (rfμ Φ s) s hs ⟨hi, hc, rfl⟩
  have hnoBrk : (evaluateHOLFiniteState s rfLoopBody).1 ≠ some .break := fun h => by
    have := (hiter_all (by rw [h]; trivial)).1; rw [h] at this; cases this
  have hnoRet : ∀ v, (evaluateHOLFiniteState s rfLoopBody).1 ≠ some (.returned v) := fun v h => by
    have := (hiter_all (by rw [h]; trivial)).1; rw [h] at this; cases this
  obtain ⟨G, hgo, hJG⟩ := hi
  have hG0 : G ≠ 0 := condTrue_go hgo hc
  obtain ⟨hJs, hΦs⟩ := hJG hG0
  have hμs : rfμ Φ s = Φ s + 1 := rfμ_of_ne hgo hG0
  set W := rfStepW R Bexc Bepi Bfin with hWdef
  set t0 := setVarHOLFinite nmDone (.val (.word (BitVec.ofNat 64 0))) s with ht0def
  have hbody_eq : evaluateHOLFiniteState s rfLoopBody =
      let r := evaluateHOLFiniteState t0 (.seq rfStep rfFin)
      (r.1, { r.2 with locals := r.2.locals.resVarEq (nmDone, s.locals.lookup nmDone) }) := by
    unfold rfLoopBody
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.dec nmDone .one (cw 0) (.seq rfStep rfFin))]
    dsimp only
    split
    · rename_i hn; exact absurd (ev_cw s 0) (by change ev s (cw 0) = none at hn; rw [hn]; simp)
    · rename_i v hv
      change ev s (cw 0) = some v at hv
      rw [ev_cw s 0] at hv; cases hv
      rw [if_pos (by simp [shapeEqHOL, shapeOfHOLExact])]
  have hgt0 : Good (evaluateHOLFiniteState t0 (.seq rfStep rfFin)).1 := by rw [hbody_eq] at hg; exact hg
  have hJt0 : J t0 := (H.hJ.setVar _ _ _).mpr hJs
  have hΦt0 : Φ t0 = Φ s := H.hΦ.setVar _ _ _
  have hgot0 : t0.locals.lookup nmGo = some (.val (.word G)) := by
    rw [ht0def, lk_set_ne _ _ (by decide)]; exact hgo
  have hdot0 : t0.locals.lookup nmDone = some (.val (.word 0)) := lk_set_self _ _ _
  have ht0ctx : InCtx t0 X := hs
  refine ⟨?_, hnoBrk, ?_⟩
  · -- `res.1 = none ∨ res.1 = some .continue`
    intro hnc
    by_cases hD : DispP t0
    · rw [hbody_eq] at hnc ⊢
      dsimp only at hnc ⊢
      rw [evaluateHOLFiniteState_eq_evaluate_def t0 (.seq rfStep rfFin)] at hnc ⊢
      dsimp only at hnc ⊢
      cases h1 : evaluateHOLFiniteState t0 rfStep with
      | mk r1 t1 =>
        rw [h1] at hnc; dsimp only at hnc ⊢
        cases r1 with
        | none =>
          have hg1 : Good (evaluateHOLFiniteState t0 rfStep).1 := by rw [h1]; simp [Good]
          have hstepW := (step_amhp_disp H HM hW hBab ht0ctx hD hJt0 (by rw [hΦt0]; exact hΦs) hg1).1
            (by rw [h1])
          rw [h1] at hstepW; dsimp only at hstepW
          have hdone1 : Done0 none t1 := by
            have := step_done0 H (K := Φ s) hΦs t0 hD t0 hs ⟨rfl, hJt0, hΦt0, hdot0⟩ (by rw [h1]; trivial)
            rw [h1] at this; exact this
          have hsp1 : StepPost J Φ (Φ s) G none t1 := by
            have := step_hoare H (K := Φ s) (G := G) hΦs t0 hs ⟨hJt0, hΦt0, hgot0, hdot0⟩ (by rw [h1]; trivial)
            rw [h1] at this; exact this
          have hfin_eq : evaluateHOLFiniteState t1 rfFin = (none, t1) := by
            unfold rfFin
            rw [evaluateHOLFiniteState_eq_evaluate_def t1 (.ite _ _ .skip)]
            dsimp only
            have hev : ev t1 (.cmp .notEqual (lv nmDone) (cw 0)) = some (.val (.word 0)) := by
              rw [ev_cmp (ev_lv_eq hdone1.2) (ev_cw t1 0)]; rfl
            split
            · rename_i w hw
              change ev t1 (.cmp .notEqual (lv nmDone) (cw 0)) = some (.val (.word w)) at hw
              rw [hev] at hw
              simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hw
              subst hw; rw [if_pos rfl, evaluateHOLFiniteState_skip]
            · rename_i hne; exact absurd hev (hne 0)
          rw [hfin_eq]; dsimp only
          have hgo_res : (t1.locals.resVarEq (nmDone, s.locals.lookup nmDone)).lookup nmGo =
              some (.val (.word G)) := by
            rw [lookup_resVarEq_ne _ _ (by decide)]; exact hsp1.2.1
          have hμ1 : rfμ Φ { t1 with locals := t1.locals.resVarEq (nmDone, s.locals.lookup nmDone) } =
              Φ t1 + 1 := by
            rw [rfμ_of_ne hgo_res hG0, H.hΦ.res]
          rw [hμ1, hμs]
          rw [hΦt0, ← hWdef] at hstepW
          have ht0clk : t0.clock = s.clock := rfl
          have ht0pot : hpPotPure t0 = hpPotPure s := rfl
          have ht1clk : ({ t1 with locals := t1.locals.resVarEq (nmDone, s.locals.lookup nmDone) } : State σ).clock =
              t1.clock := rfl
          have ht1pot : hpPotPure { t1 with locals := t1.locals.resVarEq (nmDone, s.locals.lookup nmDone) } =
              hpPotPure t1 := rfl
          have h1W : (Φ t1 + 1) * W = Φ t1 * W + W := by rw [Nat.add_mul, Nat.one_mul]
          have h2W : (Φ s + 1) * W = Φ s * W + W := by rw [Nat.add_mul, Nat.one_mul]
          rw [ht1clk, ht1pot]; rw [ht0clk, ht0pot] at hstepW
          exact ⟨by omega, by omega⟩
        | some rv =>
          have hne_cont : rv ≠ .continue := fun hc' => by
            subst hc'
            have hStep := step_hoare H (K := Φ s) (G := G) hΦs t0 hs ⟨hJt0, hΦt0, hgot0, hdot0⟩
              (by rw [h1]; trivial)
            rw [h1] at hStep; exact absurd hStep.1 (by simp)
          rcases hnc with h | h
          · cases h
          · cases h; exact absurd rfl hne_cont
    · -- Non-dispatching branch: `rfStep` keeps `hpOf`, `rfFin` keeps `hpOf`!
      have hcost_nd : t0.clock ≤ (evaluateHOLFiniteState t0 (.seq rfStep rfFin)).2.clock +
          (Bepi + Bfin + Bexc + 3) := by
        have hc0 : Inv.CostP σ X (fun u => u = t0) (.seq rfStep rfFin) (0 + (Bepi + Bfin + Bexc + 3)) :=
          Spec.Inv.costP_seq (R := StepPost J Φ (Φ s) G none) (step_cost_nd t0 hD)
            (hoare_conseq (step_hoare H (K := Φ s) (G := G) hΦs)
              (fun u _ hu => by subst hu; exact ⟨hJt0, hΦt0, hgot0, hdot0⟩)
              (fun r u _ _ h hr => by subst hr; exact h))
            (fin_cost H hΦs)
        have h1 := hc0 t0 hs rfl hgt0; omega
      have htr : Tracked (evaluateHOLFiniteState s rfLoopBody).1 := by
        rcases hnc with h | h <;> rw [h] <;> trivial
      have hlt : rfμ Φ (evaluateHOLFiniteState s rfLoopBody).2 < rfμ Φ s := (hiter_all htr).2.2
      have hhp_nd : hpOf t0 ≤ hpOf (evaluateHOLFiniteState t0 (.seq rfStep rfFin)).2 := by
        have hseq : Hoare σ X (fun u => u = t0) (.seq rfStep rfFin)
            (fun r t => r = none ∧ hpOf t0 ≤ hpOf t) := by
          refine hoare_seq (R := fun r u => r = none ∧ StepPost J Φ (Φ s) G none u ∧ hpOf t0 ≤ hpOf u)
            ?_ (fun _ _ _ hr _ h => absurd h.1 hr) (hoare_pre (fin_hp H HM hΦs (hpOf t0)) fun _ _ h => h.2)
          intro u hu hueq htu
          subst hueq
          have h1 := step_hoare H (K := Φ s) (G := G) hΦs t0 hu ⟨hJt0, hΦt0, hgot0, hdot0⟩ htu
          have h2 := step_hp_nd t0 hD t0 hu rfl htu
          exact ⟨h1.1, by rw [← h1.1]; exact h1, h2.2⟩
        have htr0 : Tracked (evaluateHOLFiniteState t0 (.seq rfStep rfFin)).1 := by
          rw [hbody_eq] at htr; exact htr
        exact (hseq t0 hs rfl htr0).2
      have hPot_nd : hpPotPure (evaluateHOLFiniteState s rfLoopBody).2 ≤ hpPotPure s := by
        have hp1 : hpPotPure (evaluateHOLFiniteState s rfLoopBody).2 =
            hpPotPure (evaluateHOLFiniteState t0 (.seq rfStep rfFin)).2 := by rw [hbody_eq]; rfl
        have hp0 : hpPotPure t0 = hpPotPure s := rfl
        rw [hp1, ← hp0]; exact hpPotPure_anti hhp_nd
      have hWfin : Bepi + Bfin + Bexc + 4 ≤ W := le_max_right _ _
      have hsub : rfμ Φ (evaluateHOLFiniteState s rfLoopBody).2 * W + W ≤ rfμ Φ s * W := by
        have : rfμ Φ (evaluateHOLFiniteState s rfLoopBody).2 + 1 ≤ rfμ Φ s := hlt
        calc rfμ Φ (evaluateHOLFiniteState s rfLoopBody).2 * W + W
            = (rfμ Φ (evaluateHOLFiniteState s rfLoopBody).2 + 1) * W := by rw [Nat.add_mul, Nat.one_mul]
          _ ≤ rfμ Φ s * W := Nat.mul_le_mul_right W this
      have hclk_eq : (evaluateHOLFiniteState s rfLoopBody).2.clock =
          (evaluateHOLFiniteState t0 (.seq rfStep rfFin)).2.clock := by rw [hbody_eq]
      have ht0clk : t0.clock = s.clock := rfl
      exact ⟨hlt, by omega⟩
  · -- `res.1 ≠ none ∧ res.1 ≠ some .continue`
    intro hne
    refine ⟨hnoRet, ?_⟩
    by_cases hD : DispP t0
    · rw [hbody_eq] at hne ⊢
      dsimp only at hne ⊢
      rw [evaluateHOLFiniteState_eq_evaluate_def t0 (.seq rfStep rfFin)] at hne ⊢
      dsimp only at hne ⊢
      cases h1 : evaluateHOLFiniteState t0 rfStep with
      | mk r1 t1 =>
        rw [h1] at hne; dsimp only at hne ⊢
        cases r1 with
        | none =>
          have hdone1 : Done0 none t1 := by
            have := step_done0 H (K := Φ s) hΦs t0 hD t0 hs ⟨rfl, hJt0, hΦt0, hdot0⟩ (by rw [h1]; trivial)
            rw [h1] at this; exact this
          have hfin_eq : evaluateHOLFiniteState t1 rfFin = (none, t1) := by
            unfold rfFin
            rw [evaluateHOLFiniteState_eq_evaluate_def t1 (.ite _ _ .skip)]
            dsimp only
            have hev : ev t1 (.cmp .notEqual (lv nmDone) (cw 0)) = some (.val (.word 0)) := by
              rw [ev_cmp (ev_lv_eq hdone1.2) (ev_cw t1 0)]; rfl
            split
            · rename_i w hw
              change ev t1 (.cmp .notEqual (lv nmDone) (cw 0)) = some (.val (.word w)) at hw
              rw [hev] at hw
              simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hw
              subst hw; rw [if_pos rfl, evaluateHOLFiniteState_skip]
            · rename_i hne'; exact absurd hev (hne' 0)
          rw [hfin_eq] at hne; exact absurd rfl hne.1
        | some rv =>
          have hg1 : Good (evaluateHOLFiniteState t0 rfStep).1 := by
            rw [h1]
            have hgt1 := hgt0
            rw [evaluateHOLFiniteState_eq_evaluate_def t0 (.seq rfStep rfFin)] at hgt1
            dsimp only at hgt1; rw [h1] at hgt1; exact hgt1
          have hstepW := (step_amhp_disp H HM hW hBab ht0ctx hD hJt0 (by rw [hΦt0]; exact hΦs) hg1).2
            (by rw [h1]; simp)
          rw [h1] at hstepW; dsimp only at hstepW
          have ht0clk : t0.clock = s.clock := rfl
          have ht0pot : hpPotPure t0 = hpPotPure s := rfl
          change s.clock + 1 ≤ t1.clock + hpPotPure s + rfμ Φ s * W + (Bab + 2)
          rw [ht0clk, ht0pot] at hstepW; omega
    · have hcost_nd : t0.clock ≤ (evaluateHOLFiniteState t0 (.seq rfStep rfFin)).2.clock +
          (Bepi + Bfin + Bexc + 3) := by
        have hc0 : Inv.CostP σ X (fun u => u = t0) (.seq rfStep rfFin) (0 + (Bepi + Bfin + Bexc + 3)) :=
          Spec.Inv.costP_seq (R := StepPost J Φ (Φ s) G none) (step_cost_nd t0 hD)
            (hoare_conseq (step_hoare H (K := Φ s) (G := G) hΦs)
              (fun u _ hu => by subst hu; exact ⟨hJt0, hΦt0, hgot0, hdot0⟩)
              (fun r u _ _ h hr => by subst hr; exact h))
            (fin_cost H hΦs)
        have h1 := hc0 t0 hs rfl hgt0; omega
      have hWfin : Bepi + Bfin + Bexc + 4 ≤ W := le_max_right _ _
      have hclk_eq : (evaluateHOLFiniteState s rfLoopBody).2.clock =
          (evaluateHOLFiniteState t0 (.seq rfStep rfFin)).2.clock := by rw [hbody_eq]
      have ht0clk : t0.clock = s.clock := rfl
      have h1W : W ≤ rfμ Φ s * W := by rw [hμs, Nat.add_mul, Nat.one_mul]; omega
      omega

theorem loop_amhp_weighted {J : State σ → Prop} {Φ : State σ → Nat}
    {M Bop Bexc Bepi Bfin R Bab : Nat}
    (H : RFHyps σ X J Φ M Bop Bexc Bepi Bfin) (HM : RFHpMono σ X J Φ M)
    (hW : OpAmortHpCost σ X J Φ M R Bab) (hBab : Bop + Bexc + 1 ≤ Bab) :
    AmortHp σ X (rfI J Φ M) (.while rfCond rfLoopBody)
      ((M + 1) * rfStepW R Bexc Bepi Bfin)
      ((M + 1) * rfStepW R Bexc Bepi Bfin + (Bab + 2)) := by
  refine amhp_while_weighted (rfμ Φ) (M + 1) (rfStepW R Bexc Bepi Bfin) (Bab + 2) ?_ ?_
    (loopBody_amhp_weighted H HM hW hBab) ?_ ?_
  · intro s ⟨g, hg, h⟩
    exact ⟨g, hg, fun h0 => ⟨(H.hJ.dec s).mpr (h h0).1, by rw [H.hΦ.dec]; exact (h h0).2⟩⟩
  · intro s; unfold rfμ; rw [H.hΦ.dec]; rfl
  · intro s hs hp ht hr
    exact (iter_hoare H (rfμ Φ s) s hs ⟨hp.1, hp.2, rfl⟩ ht).2.1
  · intro s _ ⟨g, hg, h⟩ hc
    have hg0 := condTrue_go hg hc
    rw [rfμ_of_ne hg hg0]
    have := (h hg0).2
    omega

/-- **Amortized gas-weighted `run_frames`** (`Bn = (M + 1) * W`, `Ba = (M + 1) * W + Bab + 2`). -/
theorem run_frames_amhp_weighted_gen {J : State σ → Prop} {Φ : State σ → Nat}
    {M Bop Bexc Bepi Bfin R Bab : Nat}
    (H : RFHyps σ X J Φ M Bop Bexc Bepi Bfin) (HM : RFHpMono σ X J Φ M)
    (hW : OpAmortHpCost σ X J Φ M R Bab) (hBab : Bop + Bexc + 1 ≤ Bab) :
    AmortCalleeHp σ X (nm "run_frames") (fun _ s => J s ∧ Φ s ≤ M)
      ((M + 1) * rfStepW R Bexc Bepi Bfin)
      ((M + 1) * rfStepW R Bexc Bepi Bfin + (Bab + 2)) := by
  intro vs body callee rs hl
  obtain ⟨rfl, -, -⟩ := lookupCode_zero H.code hl
  unfold rfBody
  refine Tight2.amhp_dec fun s _ ⟨_, ⟨hJs, hΦs⟩, _⟩ v hv _ => ?_
  rw [ev_cw] at hv; cases hv
  refine (Tight2.amhp_seq (R := fun _ => True)
    ((loop_amhp_weighted H HM hW hBab).pre fun t _ ht => ?_)
    (fun _ _ _ _ _ => trivial) Tight2.amhp_return).mono (by omega) (by omega)
  subst ht
  exact ⟨1, lk_set_self _ _ _, fun _ => ⟨(H.hJ.setVar _ _ _).mpr hJs,
    by rw [H.hΦ.setVar]; exact hΦs⟩⟩

/-! ## 4. Concrete `R_step_hp` and `op_dispatch_amhpE` (`OpAmortHpPreOpX`) -/

/-- Maximum single-handler amortized cost across all 87 handlers in `op_dispatch`
(`≈ 60.39T`, dominated by `DearG.bCreateG` / `DearG.bCreate2G`!). -/
def maxHandlerHp : Nat :=
  max boundR (max oslBnFast (max ossBnFast
    (max MemSafe.DearG.bCreateG (max MemSafe.DearG.bCreate2G
      (max MemSafe.DearG.bCallG (max MemSafe.DearG.bCallcodeG
        (max MemSafe.DearG.bStaticG (max MemSafe.DearG.bDelegateG MemSafe.Stor3.bSdG))))))))

private theorem le_maxH_0 : boundR ≤ maxHandlerHp := le_max_left _ _
private theorem le_maxH_1 : oslBnFast ≤ maxHandlerHp := (le_max_left _ _).trans (le_max_right _ _)
private theorem le_maxH_2 : ossBnFast ≤ maxHandlerHp := (le_max_left _ _).trans ((le_max_right _ _).trans (le_max_right _ _))
private theorem le_maxH_3 : MemSafe.DearG.bCreateG ≤ maxHandlerHp :=
  (le_max_left _ _).trans ((le_max_right _ _).trans ((le_max_right _ _).trans (le_max_right _ _)))
private theorem le_maxH_4 : MemSafe.DearG.bCreate2G ≤ maxHandlerHp :=
  (le_max_left _ _).trans ((le_max_right _ _).trans ((le_max_right _ _).trans ((le_max_right _ _).trans (le_max_right _ _))))
private theorem le_maxH_5 : MemSafe.DearG.bCallG ≤ maxHandlerHp :=
  (le_max_left _ _).trans ((le_max_right _ _).trans ((le_max_right _ _).trans ((le_max_right _ _).trans ((le_max_right _ _).trans (le_max_right _ _)))))
private theorem le_maxH_6 : MemSafe.DearG.bCallcodeG ≤ maxHandlerHp :=
  (le_max_left _ _).trans ((le_max_right _ _).trans ((le_max_right _ _).trans ((le_max_right _ _).trans ((le_max_right _ _).trans ((le_max_right _ _).trans (le_max_right _ _))))))
private theorem le_maxH_7 : MemSafe.DearG.bStaticG ≤ maxHandlerHp :=
  (le_max_left _ _).trans ((le_max_right _ _).trans ((le_max_right _ _).trans ((le_max_right _ _).trans ((le_max_right _ _).trans ((le_max_right _ _).trans ((le_max_right _ _).trans (le_max_right _ _)))))))
private theorem le_maxH_8 : MemSafe.DearG.bDelegateG ≤ maxHandlerHp :=
  (le_max_left _ _).trans ((le_max_right _ _).trans ((le_max_right _ _).trans ((le_max_right _ _).trans ((le_max_right _ _).trans ((le_max_right _ _).trans ((le_max_right _ _).trans ((le_max_right _ _).trans (le_max_right _ _))))))))
private theorem le_maxH_9 : MemSafe.Stor3.bSdG ≤ maxHandlerHp :=
  (le_max_right _ _).trans ((le_max_right _ _).trans ((le_max_right _ _).trans ((le_max_right _ _).trans ((le_max_right _ _).trans ((le_max_right _ _).trans ((le_max_right _ _).trans ((le_max_right _ _).trans (le_max_right _ _))))))))

private theorem maxHandlerHp_le_bOpG : maxHandlerHp ≤ bOpG := by
  have h1 := oslBnFast_le_bCreateG
  have h2 := ossBnFast_le_bCreateG
  have hle : max boundR (max MemSafe.DearG.bCreateG (max MemSafe.DearG.bCreate2G
      (max MemSafe.DearG.bCallG (max MemSafe.DearG.bCallcodeG
        (max MemSafe.DearG.bStaticG (max MemSafe.DearG.bDelegateG MemSafe.Stor3.bSdG)))))) ≤ bOpG := by
    decide +kernel
  unfold maxHandlerHp
  exact max_le (le_trans (le_max_left _ _) hle)
    (max_le (le_trans h1 (le_trans (le_max_left _ _) (le_trans (le_max_right _ _) hle)))
      (max_le (le_trans h2 (le_trans (le_max_left _ _) (le_trans (le_max_right _ _) hle)))
        (le_trans (le_max_right _ _) hle)))

private theorem oslBFast_le_bOpG : Band3.oslBFast ≤ bOpG := by decide +kernel
private theorem ossBFast_le_bOpG : Band3.ossBFast ≤ bOpG := by decide +kernel

/-- Per-unit-`Φ` amortized cost rate (`maxHandlerHp + 1`). -/
def R_step_hp : Nat := maxHandlerHp + 1

/-- One-shot abort / non-`EvmErr` exit budget (`DispG.bOpG + 3`). -/
def Bab_step_hp : Nat := bOpG + 3

private theorem eval_raise_spec' (s : State σ) (x : MlS) (e : ExpHOL 64) :
    let res := evaluateHOLFiniteState s (.raise x e)
    Good res.1 → res.1 ≠ none ∧ res.2.clock = s.clock ∧ res.2.globals = s.globals := by
  dsimp only
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.raise x e)]
  dsimp only
  split
  · split
    · intro _; exact ⟨by simp, rfl, rfl⟩
    · intro hg; exact absurd rfl hg.2
  · intro hg; exact absurd rfl hg.2

/-- Dispatch-tree walker for `odBody`: every leaf handler satisfies EITHER an amortized bound
(`s.clock + hpPotPure t ≤ t.clock + hpPotPure s + R`) OR a plain cost bound (`s.clock ≤ t.clock + R`)
on `IsNormOrEvm`, plus an abort bound `Bab` on all exits. -/
private theorem damhpE {hs : List MlS} {P : State σ → Prop} {Pf : List (ValueHOL 64) → State σ → Prop}
    {R Bab : Nat}
    (hf : ∀ f ∈ hs, ∀ vs body callee rs, lookupCodeHOLFinite guestCtx.code.lookup f vs = some (body, callee, rs) →
      ∀ s, InCtx s guestCtx → s.locals = callee → Pf vs s →
        (evaluateHOLFiniteState s body).1 ≠ none → Good (evaluateHOLFiniteState s body).1 →
        let res := evaluateHOLFiniteState s body
        (IsNormOrEvm res.1 →
          s.clock + hpPotPure res.2 ≤ res.2.clock + hpPotPure s + (R - 1) ∨
          s.clock ≤ res.2.clock + (R - 1)) ∧
        (s.clock ≤ res.2.clock + hpPotPure s + (Bab - 1)))
    (hP : ∀ s, P s → ∀ vs callee, Pf vs (callEntryStateHOLFinite s callee))
    (hR : 1 ≤ R) (hBab : 1 ≤ Bab) :
    ∀ p : ProgHOL 64, dchkB hs p = true →
      ∀ s, InCtx s guestCtx → P s → Good (evaluateHOLFiniteState s p).1 →
        let res := evaluateHOLFiniteState s p
        (res.1 = none → res.2 = s) ∧
        (IsNormOrEvm res.1 →
          s.clock + hpPotPure res.2 ≤ res.2.clock + hpPotPure s + R ∨
          s.clock ≤ res.2.clock + R) ∧
        (s.clock ≤ res.2.clock + hpPotPure s + Bab)
  | .skip, _, s, _, _, _ => by
      dsimp only
      rw [evaluateHOLFiniteState_skip]
      dsimp only
      exact ⟨fun _ => rfl, fun _ => Or.inr (by omega), by omega⟩
  | .raise x e, _, s, _, _, hg => by
      have hsp := eval_raise_spec' s x e hg
      exact ⟨fun h => absurd h hsp.1, fun _ => Or.inr (by omega), by omega⟩
  | .seq p q, h, s, hsCtx, hPs, hg => by
      simp only [dchkB, Bool.or_eq_true, Bool.and_eq_true] at h
      by_cases hc : isCR hs p q = true
      · obtain ⟨f, args, e, rfl, rfl, hfmem⟩ := isCR_eq hc
        revert hg
        rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq (.call _ f args) (.return e))]
        dsimp only
        cases hcall : evaluateHOLFiniteState s (.call (some (none, none)) f args) with
        | mk rc stc =>
          dsimp only
          have hcall_eq := hcall
          rw [evaluateHOLFiniteState_eq_evaluate_def s (.call _ f args)] at hcall_eq
          dsimp only at hcall_eq
          split at hcall_eq
          · cases hcall_eq; intro hg'; exact absurd rfl hg'.2
          · rename_i vs hvs
            rw [hsCtx.1] at hcall_eq
            split at hcall_eq
            · cases hcall_eq; intro hg'; exact absurd rfl hg'.2
            · rename_i body callee rs hlook
              split at hcall_eq
              · cases hcall_eq; intro hg'; exact absurd rfl hg'.1
              · rename_i hclk0
                have heCtx : InCtx (callEntryStateHOLFinite s callee) guestCtx := hsCtx
                have hceClk : (callEntryStateHOLFinite s callee).clock + 1 = s.clock := by
                  simp [callEntryStateHOLFinite]; omega
                have hcePot : hpPotPure (callEntryStateHOLFinite s callee) = hpPotPure s := rfl
                cases hres : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
                | mk r st =>
                  rw [hres] at hcall_eq; try dsimp only at hcall_eq
                  cases r with
                  | none => cases hcall_eq; intro hg'; exact absurd rfl hg'.2
                  | some rv =>
                    cases rv with
                    | returned v =>
                      dsimp only at hcall_eq
                      split at hcall_eq
                      · cases hcall_eq; dsimp only; intro hg'
                        set st' : State σ := { st with locals := s.locals }
                        have hGoodB : Good (evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body).1 := by
                          rw [hres]; simp [Good]
                        have hfb := hf f hfmem vs body callee rs hlook _ heCtx rfl (hP s hPs vs callee) (by rw [hres]; simp) hGoodB
                        rw [hres] at hfb; dsimp only at hfb
                        rw [hcePot] at hfb
                        have hret := hfb.1 trivial
                        have hret_eval : ∀ r2 t2, evaluateHOLFiniteState st' (.return e) = (r2, t2) →
                            Good r2 → r2 ≠ none ∧ t2.clock = st.clock ∧ hpPotPure t2 = hpPotPure st := by
                          intro r2 t2 h2 hg2
                          rw [evaluateHOLFiniteState_eq_evaluate_def st' (.return e)] at h2
                          dsimp only at h2
                          split at h2
                          · cases h2; exact absurd rfl hg2.2
                          · split at h2
                            · cases h2; exact ⟨by simp, rfl, rfl⟩
                            · cases h2; exact absurd rfl hg2.2
                        cases h2 : evaluateHOLFiniteState st' (.return e) with
                        | mk r2 t2 =>
                          rw [h2] at hg'; dsimp only at hg' ⊢
                          obtain ⟨hr2ne, ht2clk, ht2pot⟩ := hret_eval r2 t2 h2 hg'
                          refine ⟨fun h0 => absurd h0 hr2ne, fun _ => ?_, by omega⟩
                          rw [ht2clk, ht2pot]
                          rcases hret with h1 | h1
                          · exact Or.inl (by omega)
                          · exact Or.inr (by omega)
                      · cases hcall_eq; intro hg'; exact absurd rfl hg'.2
                    | exception eid v =>
                      dsimp only at hcall_eq; cases hcall_eq; dsimp only; intro hg'
                      have hGoodB : Good (evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body).1 := by
                        rw [hres]; exact hg'
                      have hfb := hf f hfmem vs body callee rs hlook _ heCtx rfl (hP s hPs vs callee) (by rw [hres]; simp) hGoodB
                      rw [hres] at hfb; dsimp only at hfb
                      rw [hcePot] at hfb
                      have hstClk : st.emptyLocalsHOLFinite.clock = st.clock := rfl
                      have hstPot : hpPotPure st.emptyLocalsHOLFinite = hpPotPure st := rfl
                      refine ⟨(fun h => by cases h), fun hNE => ?_, ?_⟩
                      · rw [hstClk, hstPot]
                        rcases hfb.1 hNE with h1 | h1
                        · exact Or.inl (by omega)
                        · exact Or.inr (by omega)
                      · change s.clock ≤ st.emptyLocalsHOLFinite.clock + hpPotPure s + Bab
                        rw [hstClk]; omega
                    | finalFfi _ =>
                      dsimp only at hcall_eq; cases hcall_eq; dsimp only; intro hg'
                      have hGoodB : Good (evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body).1 := by
                        rw [hres]; exact hg'
                      have hfb := hf f hfmem vs body callee rs hlook _ heCtx rfl (hP s hPs vs callee) (by rw [hres]; simp) hGoodB
                      rw [hres] at hfb; dsimp only at hfb
                      rw [hcePot] at hfb
                      have hstClk : st.emptyLocalsHOLFinite.clock = st.clock := rfl
                      refine ⟨(fun h => by cases h), (fun hNE => by simp [IsNormOrEvm] at hNE), ?_⟩
                      change s.clock ≤ st.emptyLocalsHOLFinite.clock + hpPotPure s + Bab
                      rw [hstClk]; omega
                    | timeOut => dsimp only at hcall_eq; cases hcall_eq; intro hg'; exact absurd rfl hg'.1
                    | error | «break» | «continue» => dsimp only at hcall_eq; cases hcall_eq; intro hg'; exact absurd rfl hg'.2
      · by_cases hr : isRaiseB p = true
        · obtain ⟨x, e, rfl⟩ := isRaiseB_eq hr
          revert hg
          rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq (.raise x e) q)]
          dsimp only
          cases h1 : evaluateHOLFiniteState s (.raise x e) with
          | mk r1 t1 =>
            dsimp only
            cases r1 with
            | none =>
              intro _
              have hspec := eval_raise_spec' s x e (by rw [h1]; simp [Good])
              rw [h1] at hspec; exact absurd rfl hspec.1
            | some rv =>
              intro hg'
              dsimp only
              have hspec := eval_raise_spec' s x e (by rw [h1]; exact hg')
              rw [h1] at hspec; dsimp only at hspec
              exact ⟨(fun h => by cases h), fun _ => Or.inr (by omega), by omega⟩
        · have hpq : dchkB hs p = true ∧ dchkB hs q = true := by
            rcases h with (h | h) | h
            · exact absurd h hc
            · exact absurd h hr
            · exact h
          revert hg
          rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq p q)]
          dsimp only
          cases h1 : evaluateHOLFiniteState s p with
          | mk r1 t1 =>
            dsimp only
            cases r1 with
            | none =>
              intro hg'
              have hg1 : Good (evaluateHOLFiniteState s p).1 := by rw [h1]; simp [Good]
              have hp1 := damhpE hf hP hR hBab p hpq.1 s hsCtx hPs hg1
              rw [h1] at hp1; dsimp only at hp1
              have ht1 : t1 = s := hp1.1 rfl
              subst ht1
              exact damhpE hf hP hR hBab q hpq.2 t1 hsCtx hPs hg'
            | some rv =>
              intro hg'
              have hg1 : Good (evaluateHOLFiniteState s p).1 := by rw [h1]; exact hg'
              have hp1 := damhpE hf hP hR hBab p hpq.1 s hsCtx hPs hg1
              rw [h1] at hp1; dsimp only at hp1
              exact ⟨(fun h => by cases h), hp1.2.1, hp1.2.2⟩
  | .ite c p q, h, s, hsCtx, hPs, hg => by
      simp only [dchkB, Bool.and_eq_true] at h
      revert hg
      rw [evaluateHOLFiniteState_eq_evaluate_def s (.ite c p q)]
      dsimp only
      split
      · rename_i w hw
        split
        · exact damhpE hf hP hR hBab q h.2 s hsCtx hPs
        · exact damhpE hf hP hR hBab p h.1 s hsCtx hPs
      · intro hg'; exact absurd rfl hg'.2
  | .dec _ _ _ _, h, _, _, _, _ | .assign _ _ _, h, _, _, _, _
  | .primitive _ _ _, h, _, _, _, _ | .store _ _, h, _, _, _, _
  | .store32 _ _, h, _, _, _, _ | .storeByte _ _, h, _, _, _, _
  | .while _ _, h, _, _, _, _ | .call _ _ _, h, _, _, _, _
  | .decCall _ _ _ _ _, h, _, _, _, _ | .extCall _ _ _ _ _, h, _, _, _, _
  | .return _, h, _, _, _, _ | .break, h, _, _, _, _
  | .continue, h, _, _, _, _ | .tick, h, _, _, _, _
  | .annot _ _, h, _, _, _, _ | .shMemLoad _ _ _ _, h, _, _, _, _
  | .shMemStore _ _ _, h, _, _, _, _ => by simp [dchkB] at h

/-- Pure-heap amortized gas-weighted `op_dispatch` under `RFJX`. -/
def OpAmortHpPreOpX (σ : Type) (M R Bab : Nat) : Prop :=
  OpAmortHpCost σ guestCtx
    (RFJX guestC (Hooks.guestHooksR (σ := σ)) tEV tCK GP GR)
    Phi M R Bab

/-- **`op_dispatch` pure-heap amortized weighted cost** at `R_step_hp = maxHandlerHp + 1 ≈ 60.39T`
and `Bab_step_hp = DispG.bOpG + 3`. -/
theorem op_dispatch_amhpE {M : Nat} (hM : M ≤ 30000002) :
    OpAmortHpPreOpX σ M R_step_hp Bab_step_hp := by
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  have hslA := osl_amhpE (σ := σ) (M := M) MemSafe.Dn.cfg_hGT
  have hssA := oss_amhpE (σ := σ) (M := M) MemSafe.Dn.cfg_hGT
  have hDispS := op_dispatch_jSpecB (fhypsB_of_stage (σ := σ)) M (by omega)
  let Pf : List (ValueHOL 64) → State σ → Prop := fun _ s =>
    ∃ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
      PreOpX guestC tEV tCK GP GR M [] s Γ
  have hHandlers : ∀ f ∈ odNames, ∀ vs body callee rs,
      lookupCodeHOLFinite guestCtx.code.lookup f vs = some (body, callee, rs) →
      ∀ s, InCtx s guestCtx → s.locals = callee → Pf vs s →
        (evaluateHOLFiniteState s body).1 ≠ none → Good (evaluateHOLFiniteState s body).1 →
        let res := evaluateHOLFiniteState s body
        (IsNormOrEvm res.1 →
          s.clock + hpPotPure res.2 ≤ res.2.clock + hpPotPure s + (R_step_hp - 1) ∨
          s.clock ≤ res.2.clock + (R_step_hp - 1)) ∧
        (s.clock ≤ res.2.clock + hpPotPure s + (Bab_step_hp - 1)) := by
    intro f hf vs body callee rs hlook s hs hloc ⟨Γ, p, hG, hp, hpre⟩ hne0 hg
    simp only [odNames, List.mem_cons] at hf
    rcases hf with rfl | rfl | hf
    · -- `op_sload`
      obtain ⟨rs', hc⟩ := sload_code
      have hl' := hlook; rw [guestCtx_code] at hl'
      obtain ⟨-, -, rfl⟩ := lookupCode_zero hc hl'
      have ha := hslA [] body callee rs hlook s hs
        ⟨hloc, ⟨Γ, p, hG, hp, argsOK_any (by simp [sg0]) rfl, hpre⟩, hne0⟩ hg
      have hle_n : oslBnFast ≤ R_step_hp - 1 := by have := le_maxH_1; unfold R_step_hp; omega
      have hle_a : Band3.oslBFast ≤ Bab_step_hp - 1 := by have := oslBFast_le_bOpG; unfold Bab_step_hp; omega
      refine ⟨fun hNE => Or.inl (by have := ha.1 hNE; omega), ?_⟩
      by_cases hNE : IsNormOrEvm (evaluateHOLFiniteState s body).1
      · have := ha.1 hNE; have : oslBnFast ≤ Bab_step_hp - 1 := by
          have := le_maxH_1; have := maxHandlerHp_le_bOpG; unfold Bab_step_hp; omega
        omega
      · have := ha.2 hNE; omega
    · -- `op_sstore`
      obtain ⟨rs', hc⟩ := sstore_code
      have hl' := hlook; rw [guestCtx_code] at hl'
      obtain ⟨-, -, rfl⟩ := lookupCode_zero hc hl'
      have ha := hssA [] body callee rs hlook s hs
        ⟨hloc, ⟨Γ, p, hG, hp, argsOK_any (by simp [sg0]) rfl, hpre⟩, hne0⟩ hg
      have hle_n : ossBnFast ≤ R_step_hp - 1 := by have := le_maxH_2; unfold R_step_hp; omega
      have hle_a : Band3.ossBFast ≤ Bab_step_hp - 1 := by have := ossBFast_le_bOpG; unfold Bab_step_hp; omega
      refine ⟨fun hNE => Or.inl (by have := ha.1 hNE; omega), ?_⟩
      by_cases hNE : IsNormOrEvm (evaluateHOLFiniteState s body).1
      · have := ha.1 hNE; have : ossBnFast ≤ Bab_step_hp - 1 := by
          have := le_maxH_2; have := maxHandlerHp_le_bOpG; unfold Bab_step_hp; omega
        omega
      · have := ha.2 hNE; omega
    · -- All 85 other handlers have plain cost `≤ maxHandlerHp = R_step_hp - 1`!
      have hleR : s.clock ≤ (evaluateHOLFiniteState s body).2.clock + (R_step_hp - 1) := by
        rcases mem_split hf with h | h
        · have hR := (handlerR_cost h vs body callee rs hlook s hs hg).1
          have := le_maxH_0; unfold R_step_hp; omega
        · simp only [dear, List.mem_cons, List.not_mem_nil, or_false] at h
          rcases h with rfl | rfl | rfl | rfl | rfl | rfl | rfl
          · obtain ⟨rs', hc⟩ := create_code
            have := condCost_nil (by rw [guestCtx_code]; exact hc) rfl (MemSafe.DearG.create_g hM)
              vs body callee rs hlook s hs ⟨hloc, Γ, p, hG, hp, hpre⟩ hg
            have := le_maxH_3; unfold R_step_hp; omega
          · obtain ⟨rs', hc⟩ := create2_code
            have := condCost_nil (by rw [guestCtx_code]; exact hc) rfl (MemSafe.DearG.create2_g hM)
              vs body callee rs hlook s hs ⟨hloc, Γ, p, hG, hp, hpre⟩ hg
            have := le_maxH_4; unfold R_step_hp; omega
          · obtain ⟨rs', hc⟩ := call_code
            have := condCost_nil (by rw [guestCtx_code]; exact hc) rfl (MemSafe.DearG.call_g hM)
              vs body callee rs hlook s hs ⟨hloc, Γ, p, hG, hp, hpre⟩ hg
            have := le_maxH_5; unfold R_step_hp; omega
          · obtain ⟨rs', hc⟩ := callcode_code
            have := condCost_nil (by rw [guestCtx_code]; exact hc) rfl (MemSafe.DearG.callcode_g hM)
              vs body callee rs hlook s hs ⟨hloc, Γ, p, hG, hp, hpre⟩ hg
            have := le_maxH_6; unfold R_step_hp; omega
          · obtain ⟨rs', hc⟩ := static_code
            have := condCost_nil (by rw [guestCtx_code]; exact hc) rfl (MemSafe.DearG.static_g hM)
              vs body callee rs hlook s hs ⟨hloc, Γ, p, hG, hp, hpre⟩ hg
            have := le_maxH_7; unfold R_step_hp; omega
          · obtain ⟨rs', hc⟩ := delegate_code
            have := condCost_nil (by rw [guestCtx_code]; exact hc) rfl (MemSafe.DearG.delegate_g hM)
              vs body callee rs hlook s hs ⟨hloc, Γ, p, hG, hp, hpre⟩ hg
            have := le_maxH_8; unfold R_step_hp; omega
          · obtain ⟨rs', hc⟩ := sd_code
            have := condCost_nil (by rw [guestCtx_code]; exact hc) rfl
              (MemSafe.Stor3.op_selfdestruct_condCost (by omega))
              vs body callee rs hlook s hs ⟨hloc, Γ, p, hG, hp, hpre⟩ hg
            have := le_maxH_9; unfold R_step_hp; omega
      have hRBab : R_step_hp - 1 ≤ Bab_step_hp - 1 := by
        have := maxHandlerHp_le_bOpG; unfold R_step_hp Bab_step_hp; omega
      exact ⟨fun _ => Or.inr hleR, by omega⟩
  -- Apply `damhpE` on `odBody` and combine with `op_dispatch_jSpecB` (which gives `Phi` drop AND `KeepH`!)
  intro vs body callee rs hl s hs hloc hlen ⟨⟨Γ, hG, hch⟩, hJ⟩ hΦM hrdy hg
  have hl' := hl; rw [guestCtx_code] at hl'
  obtain ⟨rs', hc⟩ := od_code
  obtain rfl := lookupCode_body hc hl'
  obtain ⟨p, hp, -⟩ := id hG
  have hpre : PreOpX guestC tEV tCK GP GR M [] s Γ := ⟨⟨hch, hΦM, hrdy⟩, hJ⟩
  have hdw := damhpE (P := fun u => ∃ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ u ∧
      ptrsOf u = some p ∧ PreOpX guestC tEV tCK GP GR M [] u Γ)
    hHandlers
    (fun u ⟨Γ', p', hG', hp', hpre'⟩ vs' cal' =>
      ⟨Γ', p', (Frames.G_locFree hH u _ _).mpr hG', by rw [ptrsOf_congr rfl]; exact hp',
        preOpX_entry cal' hpre'⟩)
    (by unfold R_step_hp; omega) (by unfold Bab_step_hp; omega)
    odBody od_dchk s hs ⟨Γ, p, hG, hp, hpre⟩ hg
  refine ⟨fun v hv => ?_, fun v hv => ?_, fun _ _ _ _ => hdw.2.2⟩
  · obtain ⟨Γ', hG', ⟨hq1, -⟩, -, -, hk1, -⟩ := hDispS vs odBody callee rs hl s hs hloc (.returned v) hv
      (by simp [Good]) (not_abortive_ret v) Γ hG ⟨hlen, ⟨hch, hΦM, hrdy⟩, hJ⟩
    have hlt : Phi (evaluateHOLFiniteState s odBody).2 < Phi s := (hq1 v rfl).2
    have hΔ : 1 ≤ Phi s - Phi (evaluateHOLFiniteState s odBody).2 := by omega
    have hRmul : R_step_hp ≤ R_step_hp * (Phi s - Phi (evaluateHOLFiniteState s odBody).2) :=
      Nat.le_mul_of_pos_right R_step_hp hΔ
    rcases hdw.2.1 (by rw [hv]; trivial) with h1 | h1
    · omega
    · have hpot : hpPotPure (evaluateHOLFiniteState s odBody).2 ≤ hpPotPure s :=
        hpPotPure_anti (hpOf_le_of_keepH hG hG' (hk1 v rfl))
      omega
  · obtain ⟨Γ', hG', ⟨-, hq2⟩, -, -, -, hk2, -⟩ := hDispS vs odBody callee rs hl s hs hloc (.exception nmEvmErr v) hv
      (by simp [Good]) (not_abortive_evm v) Γ hG ⟨hlen, ⟨hch, hΦM, hrdy⟩, hJ⟩
    have hle : Phi (evaluateHOLFiniteState s odBody).2 + 1 ≤ Phi s + act (evaluateHOLFiniteState s odBody).2 :=
      (hq2 v rfl).2
    have hΔ : 1 ≤ Phi s + act (evaluateHOLFiniteState s odBody).2 - Phi (evaluateHOLFiniteState s odBody).2 := by omega
    have hRmul : R_step_hp ≤ R_step_hp * (Phi s + act (evaluateHOLFiniteState s odBody).2 - Phi (evaluateHOLFiniteState s odBody).2) :=
      Nat.le_mul_of_pos_right R_step_hp hΔ
    rcases hdw.2.1 (by rw [hv]; rfl) with h1 | h1
    · omega
    · have hpot : hpPotPure (evaluateHOLFiniteState s odBody).2 ≤ hpPotPure s :=
        hpPotPure_anti (hpOf_le_of_keepH hG hG' (hk2 v rfl))
      omega

/-! ## 5. Instantiated `run_frames_amhp_weighted` at `guestHooksR` (`FHypsB`) -/

/-- Per-gas step weight of `run_frames` under pure-heap amortization. -/
def rfStepWHp : Nat :=
  rfStepW R_step_hp 2 (max (1 + Wire.srBGuest + 0) 0 + 0) (finBnd Wire.finBsGuest)

/-- Normal amortized bound of `run_frames` at gas bound `M`. -/
def bRFHpN (M : Nat) : Nat := (M + 1) * rfStepWHp

/-- Abnormal-exit amortized bound of `run_frames` at gas bound `M`. -/
def bRFHpA (M : Nat) : Nat := (M + 1) * rfStepWHp + (Bab_step_hp + 2)

/-- **`run_frames` pure-heap amortized gas-weighted bound** at `M ≤ 30,000,002`! -/
theorem run_frames_amhp_weighted {M : Nat} (hM : M ≤ 30000002) :
    AmortCalleeHp σ guestCtx (nm "run_frames")
      (fun vs s => ∃ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
        ArgsOK guestC Γ p (sg0 []).params vs ∧ PreInvX guestC tEV tCK GP GR M vs s Γ)
      (bRFHpN M) (bRFHpA M) := by
  have hF := fhypsB_of_stage (σ := σ)
  have hB := bundle_ofX_R (op_dispatch_jSpecB hF M (by omega)) (dispatch_costG hM)
    (fin_jSpec_guestR M) (fin_condCost_guestR M)
  have hRF := rfHyps_of_bundleX hB
  have hHM := rfHpMono_of_bundleX hB
  have hMain := run_frames_amhp_weighted_gen hRF hHM (op_dispatch_amhpE hM) (by unfold Bab_step_hp; omega)
  intro vs body callee rs hl
  refine (hMain vs body callee rs hl).pre fun s _ ⟨hloc, ⟨Γ, p, hG, _, _, ⟨hch, hΦ⟩, hJ⟩, hne⟩ =>
    ⟨hloc, ⟨⟨⟨Γ, hG, hch⟩, hJ⟩, hΦ⟩, hne⟩

#eval ("maxHandlerHp", maxHandlerHp)
#eval ("R_step_hp", R_step_hp)
#eval ("rfStepWHp", rfStepWHp)
#eval ("bRFHpN (2^24+2)", bRFHpN (2 ^ 24 + 2))
#eval ("bRFHpA (2^24+2)", bRFHpA (2 ^ 24 + 2))
#eval ("bRFHpN 30000002", bRFHpN 30000002)

end InitECandidate.Solver.Stage4

#print axioms InitECandidate.Solver.Stage4.op_dispatch_amhpE
#print axioms InitECandidate.Solver.Stage4.run_frames_amhp_weighted
