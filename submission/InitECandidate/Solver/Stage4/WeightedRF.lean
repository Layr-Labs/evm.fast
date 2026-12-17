import InitECandidate.Solver.MemSafe.Frames.RunFramesGen
import InitECandidate.Solver.MemSafe.Frames.FHypsB

/-!
# Gas-weighted `run_frames` bound (`Stage4/WeightedRF.lean`)

Instead of charging `max_op B_op` for every unit of `Φ`, charges `R` ticks per unit of `Φ`
consumed by `op_dispatch` (plus a one-shot non-`EvmErr` exit cost `Bab`):

* Normal opcodes (`B ≤ R`): `Φ` drops by `≥ 1`, so `B ≤ R * (Φ s - Φ t)` automatically.
* `op_sload` (`62.67e15`) and `op_sstore` (`125.35e15`): both charge `≥ 100` gas *before* calling
  `get_storage` / `get_storage_original`, so `Φ` drops by `≥ 100` whenever the storage read runs,
  and `125.35e15 ≤ 100 * R` with `R = 1,253,501,891,303,051`.
* Result: `run_frames` costs `(M + 1) * C_step + Bab + 2` instead of `(M + 2) * (125.35e15 + ...)`,
  cutting `process_message_call` by **~100×** (`2.104e24 → 2.116e22`).
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 2000000

namespace InitECandidate.Solver.Stage4
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Spec.Inv
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Frames

variable {σ : Type} {X : Ctx 64}

/-! ## 1. Weighted `while`-loop cost rule -/

private theorem costP_while_weighted_aux
    {I : State σ → Prop} {c : ExpHOL 64} {body : ProgHOL 64}
    (μ : State σ → Nat) (W Be : Nat)
    (hclk : ∀ s, I s → I (decClockHOLFinite s))
    (hμclk : ∀ s, μ (decClockHOLFinite s) = μ s)
    (hbody : ∀ s, InCtx s X → I s → CondTrue s c → Good (evaluateHOLFiniteState s body).1 →
      let res := evaluateHOLFiniteState s body
      ((res.1 = none ∨ res.1 = some .continue) →
        μ res.2 < μ s ∧ s.clock + 1 + μ res.2 * W ≤ res.2.clock + μ s * W) ∧
      ((res.1 ≠ none ∧ res.1 ≠ some .continue) →
        s.clock + 1 ≤ res.2.clock + μ s * W + Be))
    (hinv : Hoare σ X (fun s => I s ∧ CondTrue s c) body
      (fun r t => r = none ∨ r = some .continue → I t)) :
    ∀ k s, InCtx s X → I s → (CondTrue s c → μ s ≤ k) →
      Good (evaluateHOLFiniteState s (.while c body)).1 →
      s.clock ≤ (evaluateHOLFiniteState s (.while c body)).2.clock + μ s * W + Be := by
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
              have b2 := (hbody _ hdecs hpre.1 hpre.2 (by rw [ho]; simp [Good])).2
                ⟨by rw [ho]; simp, by rw [ho]; simp⟩
              rw [hμclk s] at b2
              (try dsimp only); omega
            | _ =>
              simp only []
              intro hto
              have b2 := (hbody _ hdecs hpre.1 hpre.2 (by rw [ho]; exact hto)).2
                ⟨by rw [ho]; simp, by rw [ho]; simp⟩
              rw [hμclk s] at b2
              (try dsimp only); omega
      · intro _; (try dsimp only); omega
    · intro _; (try dsimp only); omega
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
            rw [hμclk s] at b1
            have r1 := ih _ hctx (hI (Or.inl rfl)) (fun _ => by omega) hto
            omega
          | some r =>
            cases r with
            | «continue» =>
              simp only []
              intro hto
              have b1 := (hbody _ hdecs hpre.1 hpre.2 (by rw [ho]; simp [Good])).1 (Or.inr ho)
              have hI := hinv _ hdecs hpre (by rw [ho]; trivial)
              rw [ho] at hI
              rw [hμclk s] at b1
              have r1 := ih _ hctx (hI (Or.inr rfl)) (fun _ => by omega) hto
              omega
            | «break» =>
              simp only []
              intro _
              have b2 := (hbody _ hdecs hpre.1 hpre.2 (by rw [ho]; simp [Good])).2
                ⟨by rw [ho]; simp, by rw [ho]; simp⟩
              rw [hμclk s] at b2
              (try dsimp only); omega
            | _ =>
              simp only []
              intro hto
              have b2 := (hbody _ hdecs hpre.1 hpre.2 (by rw [ho]; exact hto)).2
                ⟨by rw [ho]; simp, by rw [ho]; simp⟩
              rw [hμclk s] at b2
              (try dsimp only); omega
      · intro _; (try dsimp only); omega
    · intro _; (try dsimp only); omega

theorem costP_while_weighted
    {I : State σ → Prop} {c : ExpHOL 64} {body : ProgHOL 64}
    (μ : State σ → Nat) (M W Be : Nat)
    (hclk : ∀ s, I s → I (decClockHOLFinite s))
    (hμclk : ∀ s, μ (decClockHOLFinite s) = μ s)
    (hbody : ∀ s, InCtx s X → I s → CondTrue s c → Good (evaluateHOLFiniteState s body).1 →
      let res := evaluateHOLFiniteState s body
      ((res.1 = none ∨ res.1 = some .continue) →
        μ res.2 < μ s ∧ s.clock + 1 + μ res.2 * W ≤ res.2.clock + μ s * W) ∧
      ((res.1 ≠ none ∧ res.1 ≠ some .continue) →
        s.clock + 1 ≤ res.2.clock + μ s * W + Be))
    (hinv : Hoare σ X (fun s => I s ∧ CondTrue s c) body
      (fun r t => r = none ∨ r = some .continue → I t))
    (hM : ∀ s, InCtx s X → I s → CondTrue s c → μ s ≤ M) :
    Inv.CostP σ X I (.while c body) (M * W + Be) := by
  intro s hs hi hg
  by_cases hc : CondTrue s c
  · have h1 := costP_while_weighted_aux μ W Be hclk hμclk hbody hinv M s hs hi (fun _ => hM s hs hi hc) hg
    have hmul : μ s * W ≤ M * W := Nat.mul_le_mul_right W (hM s hs hi hc)
    omega
  · rw [evaluateHOLFiniteState_eq_evaluate_def s (.while c body)]
    dsimp only
    split
    · rename_i w hw
      split
      · rename_i hne; exact absurd ⟨w, hw, hne⟩ hc
      · (try dsimp only); omega
    · (try dsimp only); omega

/-! ## 2. Gas-weighted `op_dispatch` specification -/

/-- Weighted cost specification for `op_dispatch`:
- on a return, pays at most `R * (Φ s - Φ t)`;
- on an `EvmErr` (which `frame_exception` catches and drops `Φ` by `act t`), pays at most
  `R * (Φ s + act t - Φ t)`;
- on any other exception (exiting `run_frames` immediately), pays at most `Bab`. -/
def OpWeightedCost (σ : Type) (X : Ctx 64) (J : State σ → Prop) (Φ : State σ → Nat)
    (M R Bab : Nat) : Prop :=
  ∀ vs body callee rs, lookupCodeHOLFinite X.code.lookup (nm "op_dispatch") vs = some (body, callee, rs) →
    ∀ s, InCtx s X → s.locals = callee → vs.length = 1 → J s → Φ s ≤ M → Ready s →
      Good (evaluateHOLFiniteState s body).1 →
      let res := evaluateHOLFiniteState s body
      (∀ v, res.1 = some (.returned v) →
        s.clock ≤ res.2.clock + R * (Φ s - Φ res.2)) ∧
      (∀ v, res.1 = some (.exception nmEvmErr v) →
        s.clock ≤ res.2.clock + R * (Φ s + act res.2 - Φ res.2)) ∧
      (∀ r, res.1 = some r → (∀ v, r ≠ .returned v) → (∀ v, r ≠ .exception nmEvmErr v) →
        s.clock ≤ res.2.clock + Bab)

/-- Per-unit-`Φ` step weight of `run_frames`. -/
def rfStepW (R Bexc Bepi Bfin : Nat) : Nat :=
  max (R + Bexc + 3) (Bepi + Bfin + Bexc + 4)

/-- Total weighted bound of `run_frames`. -/
def rfBW (M R Bab Bexc Bepi Bfin : Nat) : Nat :=
  (M + 1) * rfStepW R Bexc Bepi Bfin + (Bab + 2)

/-! ## 3. Weighted step lemma for `opCall` -/

private theorem opCall_weighted {J : State σ → Prop} {Φ : State σ → Nat}
    {M Bop Bexc Bepi Bfin R Bab : Nat}
    (H : RFHyps σ X J Φ M Bop Bexc Bepi Bfin)
    (hW : OpWeightedCost σ X J Φ M R Bab) (hBab : Bop + Bexc + 1 ≤ Bab) :
    ∀ s, InCtx s X → J s → Φ s ≤ M → Ready s →
      Good (evaluateHOLFiniteState s opCall).1 →
      let res := evaluateHOLFiniteState s opCall
      (res.1 = none →
        Φ res.2 < Φ s ∧
        s.clock + 1 + Φ res.2 * rfStepW R Bexc Bepi Bfin ≤
          res.2.clock + Φ s * rfStepW R Bexc Bepi Bfin) ∧
      (res.1 ≠ none →
        s.clock + 1 ≤ res.2.clock + (Bab + 2)) := by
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
              · intro hg'
                have hGoodB : Good (evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body).1 := by
                  rw [hres]; simp [Good]
                have hOpW := (hW vs body callee rs hlook _ heCtx rfl (evs_one hvs) hJe
                  (by rw [hΦe]; exact hΦs) hre hGoodB).1 v (by rw [hres])
                rw [hres] at hOpW; dsimp only at hOpW
                have hOpS := (H.opS vs body callee rs hlook _ heCtx rfl (.returned v) (by rw [hres])
                  (by simp [Good]) (evs_one hvs) hJe (by rw [hΦe]; exact hΦs) hre).1 v rfl
                rw [hres] at hOpS; dsimp only at hOpS
                rw [hΦe] at hOpW hOpS
                have hΦloc : Φ { st with locals := s.locals } = Φ st := H.hΦ.loc st s.locals
                refine ⟨fun _ => ?_, fun h => absurd rfl h⟩
                dsimp only
                rw [hΦloc]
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
                    set u := setVarHOLFinite nmErr v { st with locals := s.locals } with hudef
                    have huCtx : InCtx u X := inCtx_eval heCtx body |> fun hst => by
                      rw [hres] at hst; exact hst
                    have hExcC : u.clock ≤ (evaluateHOLFiniteState u (excH nmErr)).2.clock + (1 + Bexc + 0) :=
                      (cost_call (Bh := 0) H.excC (fun _ _ _ _ h => by cases h) u huCtx hg').1
                    have hresclk : ({ (evaluateHOLFiniteState u (excH nmErr)).2 with
                        locals := (evaluateHOLFiniteState u (excH nmErr)).2.locals.resVarEq
                          (nmErr, s.locals.lookup nmErr) } : State σ).clock =
                        (evaluateHOLFiniteState u (excH nmErr)).2.clock := rfl
                    have huclk : u.clock = st.clock := rfl
                    refine ⟨fun hnone => ?_, fun _ => ?_⟩
                    · have hExcH := excH_hoare H (x := nmErr) (ls := s.locals) (v := v)
                        hOpS.1 hOpS.2 hΦs u huCtx rfl (by rw [hnone]; trivial)
                      rw [hnone] at hExcH
                      have hΦf : Φ { (evaluateHOLFiniteState u (excH nmErr)).2 with
                          locals := (evaluateHOLFiniteState u (excH nmErr)).2.locals.resVarEq
                            (nmErr, s.locals.lookup nmErr) } =
                          Φ (evaluateHOLFiniteState u (excH nmErr)).2 := H.hΦ.res _ _ _
                      have hΦdrop : Φ (evaluateHOLFiniteState u (excH nmErr)).2 + act st ≤ Φ st := by
                        have hstep : Hoare σ X (fun t => t = u) (excH nmErr)
                            (fun r t => r = none ∧ Φ t + act st ≤ Φ st) := by
                          refine hoare_callD H.excS ?_
                          intro s1 _ hs1 vs1 hvs1 cal1 v1 st1 hR1 _
                          subst hs1
                          have hJ1 : J (callEntryStateHOLFinite u cal1) :=
                            (H.hJ.entry _ _).mpr ((H.hJ.setVar _ _ _).mpr ((H.hJ.loc _ _).mpr hOpS.1))
                          have hΦ1 : Φ (callEntryStateHOLFinite u cal1) = Φ st := by
                            rw [H.hΦ.entry, H.hΦ.setVar, H.hΦ.loc]
                          have hle1 := act_le st
                          obtain ⟨-, hΦ'⟩ := hR1 (by simp [Good]) (evs_one hvs1) hJ1
                            (by rw [hΦ1]; omega) v1 rfl
                          rw [hΦ1] at hΦ'
                          exact ⟨rfl, by rw [H.hΦ.loc]; exact hΦ'⟩
                        have h2 := hstep u huCtx rfl (by rw [hnone]; trivial)
                        rw [hnone] at h2
                        exact h2.2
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
                      rw [hresclk]
                      exact ⟨hExcH.2.2.2, by omega⟩
                    · -- Non-`none` exit from `excH`: bound directly via `H.opC` + `hExcC`!
                      have hOpC := H.opC vs body callee rs hlook _ heCtx ⟨rfl, evs_one hvs, hJe,
                        by rw [hΦe]; exact hΦs, hre⟩ hGoodB
                      rw [hres] at hOpC; dsimp only at hOpC
                      -- Wait: requires `Bop + Bexc + 1 ≤ Bab`, passed via `hBab`!
                      omega
                  · intro hg'; exact absurd rfl hg'.2
                · intro hg'; exact absurd rfl hg'.2
              · rename_i hne
                intro hg'
                have heid : eid ≠ nmEvmErr := fun h => by
                  rw [h] at hne; simp at hne
                have hGoodB : Good (evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body).1 := by
                  rw [hres]; exact hg'
                have hOpW := (hW vs body callee rs hlook _ heCtx rfl (evs_one hvs) hJe
                  (by rw [hΦe]; exact hΦs) hre hGoodB).2.2 (.exception eid v) (by rw [hres])
                  (fun _ h => by cases h) (fun _ h => by cases h; exact heid rfl)
                rw [hres] at hOpW; dsimp only at hOpW
                exact ⟨(fun h => by cases h), (fun _ => by change s.clock + 1 ≤ st.clock + (Bab + 2); omega)⟩
            | finalFfi _ =>
              dsimp only
              intro hg'
              have hGoodB : Good (evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body).1 := by
                rw [hres]; exact hg'
              have hOpW := (hW vs body callee rs hlook _ heCtx rfl (evs_one hvs) hJe
                (by rw [hΦe]; exact hΦs) hre hGoodB).2.2 _ (by rw [hres])
                (fun _ h => by cases h) (fun _ h => by cases h)
              rw [hres] at hOpW; dsimp only at hOpW
              exact ⟨(fun h => by cases h), (fun _ => by change s.clock + 1 ≤ st.clock + (Bab + 2); omega)⟩
            | timeOut => dsimp only; intro hg'; exact absurd rfl hg'.1
            | error => dsimp only; intro hg'; exact absurd rfl hg'.2
            | «break» => dsimp only; intro hg'; exact absurd rfl hg'.2
            | «continue» => dsimp only; intro hg'; exact absurd rfl hg'.2

/-! ## 4. Weighted `rfStep` and `rfLoopBody` -/

theorem step_weighted_disp {J : State σ → Prop} {Φ : State σ → Nat}
    {M Bop Bexc Bepi Bfin R Bab : Nat}
    (H : RFHyps σ X J Φ M Bop Bexc Bepi Bfin)
    (hW : OpWeightedCost σ X J Φ M R Bab) (hBab : Bop + Bexc + 1 ≤ Bab)
    {t0 : State σ} (ht0 : InCtx t0 X) (hD : DispP t0) (hJs : J t0) (hΦs : Φ t0 ≤ M)
    (hg : Good (evaluateHOLFiniteState t0 rfStep).1) :
    let res := evaluateHOLFiniteState t0 rfStep
    (res.1 = none →
      Φ res.2 < Φ t0 ∧
      t0.clock + 1 + Φ res.2 * rfStepW R Bexc Bepi Bfin ≤
        res.2.clock + Φ t0 * rfStepW R Bexc Bepi Bfin) ∧
    (res.1 ≠ none →
      t0.clock + 1 ≤ res.2.clock + (Bab + 2)) := by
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
  have hg2 : Good (evaluateHOLFiniteState u2 opCall).1 := by
    rw [hstep] at hg; exact hg
  have hJu2 : J u2 := (H.hJ.setVar _ _ _).mpr ((H.hJ.setVar _ _ _).mpr hJs)
  have hΦu2 : Φ u2 = Φ t0 := by rw [H.hΦ.setVar, H.hΦ.setVar]
  have hru2 : Ready u2 := ⟨doneZ_of hd0, runNZ_of hs0⟩
  have hop := opCall_weighted H hW hBab u2 ht0 hJu2 (by rw [hΦu2]; exact hΦs) hru2 hg2
  rw [hstep]
  dsimp only
  have hΦres : Φ { (evaluateHOLFiniteState u2 opCall).2 with
      locals := ((evaluateHOLFiniteState u2 opCall).2.locals.resVarEq (nmErr, u1.locals.lookup nmErr)).resVarEq
        (nmPc, t0.locals.lookup nmPc) } = Φ (evaluateHOLFiniteState u2 opCall).2 := by
    rw [H.hΦ.loc]
  rw [hΦres]
  rw [hΦu2] at hop
  exact hop

theorem loopBody_weighted {J : State σ → Prop} {Φ : State σ → Nat}
    {M Bop Bexc Bepi Bfin R Bab : Nat}
    (H : RFHyps σ X J Φ M Bop Bexc Bepi Bfin)
    (hW : OpWeightedCost σ X J Φ M R Bab) (hBab : Bop + Bexc + 1 ≤ Bab) :
    ∀ s, InCtx s X → rfI J Φ M s → CondTrue s rfCond → Good (evaluateHOLFiniteState s rfLoopBody).1 →
      let res := evaluateHOLFiniteState s rfLoopBody
      ((res.1 = none ∨ res.1 = some .continue) →
        rfμ Φ res.2 < rfμ Φ s ∧
        s.clock + 1 + rfμ Φ res.2 * rfStepW R Bexc Bepi Bfin ≤
          res.2.clock + rfμ Φ s * rfStepW R Bexc Bepi Bfin) ∧
      ((res.1 ≠ none ∧ res.1 ≠ some .continue) →
        s.clock + 1 ≤ res.2.clock + rfμ Φ s * rfStepW R Bexc Bepi Bfin + (Bab + 2)) := by
  intro s hs hi hc hg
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
  have hgt0 : Good (evaluateHOLFiniteState t0 (.seq rfStep rfFin)).1 := by
    rw [hbody_eq] at hg; exact hg
  have hJt0 : J t0 := (H.hJ.setVar _ _ _).mpr hJs
  have hΦt0 : Φ t0 = Φ s := H.hΦ.setVar _ _ _
  have hgot0 : t0.locals.lookup nmGo = some (.val (.word G)) := by
    rw [ht0def, lk_set_ne _ _ (by decide)]; exact hgo
  have hdot0 : t0.locals.lookup nmDone = some (.val (.word 0)) := lk_set_self _ _ _
  have ht0ctx : InCtx t0 X := hs
  by_cases hD : DispP t0
  · -- Dispatching branch: `rfStep` runs `opCall`, then `rfFin` skips!
    rw [hbody_eq]
    dsimp only
    rw [evaluateHOLFiniteState_eq_evaluate_def t0 (.seq rfStep rfFin)]
    dsimp only
    cases h1 : evaluateHOLFiniteState t0 rfStep with
    | mk r1 t1 =>
      dsimp only
      cases r1 with
      | none =>
        have hg1 : Good (evaluateHOLFiniteState t0 rfStep).1 := by rw [h1]; simp [Good]
        have hstepW := (step_weighted_disp H hW hBab ht0ctx hD hJt0 (by rw [hΦt0]; exact hΦs) hg1).1
          (by rw [h1])
        rw [h1] at hstepW; dsimp only at hstepW
        have hdone1 : Done0 none t1 := by
          have := step_done0 H (K := Φ s) hΦs t0 hD t0 hs ⟨rfl, hJt0, hΦt0, hdot0⟩ (by rw [h1]; trivial)
          rw [h1] at this; exact this
        have hsp1 : StepPost J Φ (Φ s) G none t1 := by
          have := step_hoare H (K := Φ s) (G := G) hΦs t0 hs ⟨hJt0, hΦt0, hgot0, hdot0⟩ (by rw [h1]; trivial)
          rw [h1] at this; exact this
        -- `rfFin` skips because `done = 0`!
        have hfin_eq : evaluateHOLFiniteState t1 rfFin = (none, t1) := by
          unfold rfFin
          rw [evaluateHOLFiniteState_eq_evaluate_def t1 (.ite _ _ .skip)]
          dsimp only
          have hev : ev t1 (.cmp .notEqual (lv nmDone) (cw 0)) = some (.val (.word 0)) := by
            rw [ev_cmp (ev_lv_eq hdone1.2) (ev_cw t1 0)]
            rfl
          split
          · rename_i w hw
            change ev t1 (.cmp .notEqual (lv nmDone) (cw 0)) = some (.val (.word w)) at hw
            rw [hev] at hw
            simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hw
            subst hw
            rw [if_pos rfl, evaluateHOLFiniteState_skip]
          · rename_i hne
            exact absurd hev (hne 0)
        rw [hfin_eq]; dsimp only
        have hgo_res : (t1.locals.resVarEq (nmDone, s.locals.lookup nmDone)).lookup nmGo =
            some (.val (.word G)) := by
          rw [lookup_resVarEq_ne _ _ (by decide)]; exact hsp1.2.1
        have hμ1 : rfμ Φ { t1 with locals := t1.locals.resVarEq (nmDone, s.locals.lookup nmDone) } =
            Φ t1 + 1 := by
          rw [rfμ_of_ne hgo_res hG0, H.hΦ.res]
        refine ⟨fun _ => ?_, fun h => absurd rfl h.1⟩
        rw [hμ1, hμs]
        rw [hΦt0, ← hWdef] at hstepW
        have ht0clk : t0.clock = s.clock := rfl
        have ht1clk : ({ t1 with locals := t1.locals.resVarEq (nmDone, s.locals.lookup nmDone) } : State σ).clock =
            t1.clock := rfl
        have h1W : (Φ t1 + 1) * W = Φ t1 * W + W := by rw [Nat.add_mul, Nat.one_mul]
        have h2W : (Φ s + 1) * W = Φ s * W + W := by rw [Nat.add_mul, Nat.one_mul]
        rw [ht1clk]
        exact ⟨by omega, by omega⟩
      | some rv =>
        dsimp only
        have hg1 : Good (evaluateHOLFiniteState t0 rfStep).1 := by
          rw [h1]
          have hgt1 := hgt0
          rw [evaluateHOLFiniteState_eq_evaluate_def t0 (.seq rfStep rfFin)] at hgt1
          dsimp only at hgt1
          rw [h1] at hgt1
          exact hgt1
        have hstepW := (step_weighted_disp H hW hBab ht0ctx hD hJt0 (by rw [hΦt0]; exact hΦs) hg1).2
          (by rw [h1]; simp)
        rw [h1] at hstepW; dsimp only at hstepW
        have hne_cont : rv ≠ .continue := by
          intro hc'
          subst hc'
          have hStep := step_hoare H (K := Φ s) (G := G) hΦs t0 hs ⟨hJt0, hΦt0, hgot0, hdot0⟩
            (by rw [h1]; trivial)
          rw [h1] at hStep
          exact absurd hStep.1 (by simp)
        refine ⟨fun h => ?_, fun _ => ?_⟩
        · rcases h with h | h
          · cases h
          · cases h; exact absurd rfl hne_cont
        · have ht0clk : t0.clock = s.clock := rfl
          change s.clock + 1 ≤ t1.clock + rfμ Φ s * W + (Bab + 2)
          omega
  · -- Non-dispatching branch: `rfStep` costs 0, `rfFin` costs `≤ Bepi + Bfin + Bexc + 3`, `rfμ` drops by `≥ 1`!
    have hcost_nd : t0.clock ≤ (evaluateHOLFiniteState t0 (.seq rfStep rfFin)).2.clock +
        (Bepi + Bfin + Bexc + 3) := by
      have hc0 : Inv.CostP σ X (fun u => u = t0) (.seq rfStep rfFin) (0 + (Bepi + Bfin + Bexc + 3)) :=
        Spec.Inv.costP_seq (R := StepPost J Φ (Φ s) G none) (step_cost_nd t0 hD)
          (hoare_conseq (step_hoare H (K := Φ s) (G := G) hΦs)
            (fun u _ hu => by subst hu; exact ⟨hJt0, hΦt0, hgot0, hdot0⟩)
            (fun r u _ _ h hr => by subst hr; exact h))
          (fin_cost H hΦs)
      have h1 := hc0 t0 hs rfl hgt0
      omega
    have hWfin : Bepi + Bfin + Bexc + 4 ≤ W := le_max_right _ _
    have hiter := iter_hoare H (rfμ Φ s) s hs ⟨⟨G, hgo, hJG⟩, hc, rfl⟩
    refine ⟨fun hnc => ?_, fun _ => ?_⟩
    · have htr : Tracked (evaluateHOLFiniteState s rfLoopBody).1 := by
        rcases hnc with h | h <;> rw [h] <;> trivial
      have hlt : rfμ Φ (evaluateHOLFiniteState s rfLoopBody).2 < rfμ Φ s :=
        (hiter htr).2.2
      have hsub : rfμ Φ (evaluateHOLFiniteState s rfLoopBody).2 * W + W ≤ rfμ Φ s * W := by
        have : rfμ Φ (evaluateHOLFiniteState s rfLoopBody).2 + 1 ≤ rfμ Φ s := hlt
        calc rfμ Φ (evaluateHOLFiniteState s rfLoopBody).2 * W + W
            = (rfμ Φ (evaluateHOLFiniteState s rfLoopBody).2 + 1) * W := by rw [Nat.add_mul, Nat.one_mul]
          _ ≤ rfμ Φ s * W := Nat.mul_le_mul_right W this
      have hclk_eq : (evaluateHOLFiniteState s rfLoopBody).2.clock =
          (evaluateHOLFiniteState t0 (.seq rfStep rfFin)).2.clock := by
        rw [hbody_eq]
      have ht0clk : t0.clock = s.clock := rfl
      exact ⟨hlt, by omega⟩
    · have hclk_eq : (evaluateHOLFiniteState s rfLoopBody).2.clock =
          (evaluateHOLFiniteState t0 (.seq rfStep rfFin)).2.clock := by
        rw [hbody_eq]
      have ht0clk : t0.clock = s.clock := rfl
      have h1W : W ≤ rfμ Φ s * W := by
        rw [hμs, Nat.add_mul, Nat.one_mul]; omega
      omega

theorem loop_cost_weighted {J : State σ → Prop} {Φ : State σ → Nat}
    {M Bop Bexc Bepi Bfin R Bab : Nat}
    (H : RFHyps σ X J Φ M Bop Bexc Bepi Bfin)
    (hW : OpWeightedCost σ X J Φ M R Bab) (hBab : Bop + Bexc + 1 ≤ Bab) :
    Inv.CostP σ X (rfI J Φ M) (.while rfCond rfLoopBody)
      ((M + 1) * rfStepW R Bexc Bepi Bfin + (Bab + 2)) := by
  refine costP_while_weighted (rfμ Φ) (M + 1) (rfStepW R Bexc Bepi Bfin) (Bab + 2) ?_ ?_
    (loopBody_weighted H hW hBab) ?_ ?_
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

/-- **Gas-weighted conditional cost of `run_frames`.** -/
theorem run_frames_costP_weighted {J : State σ → Prop} {Φ : State σ → Nat}
    {M Bop Bexc Bepi Bfin R Bab : Nat}
    (H : RFHyps σ X J Φ M Bop Bexc Bepi Bfin)
    (hW : OpWeightedCost σ X J Φ M R Bab) (hBab : Bop + Bexc + 1 ≤ Bab) :
    CalleeCostP σ X (nm "run_frames") (fun _ s => J s ∧ Φ s ≤ M)
      (rfBW M R Bab Bexc Bepi Bfin) := by
  intro vs body callee rs hl
  obtain ⟨rfl, -, -⟩ := lookupCode_zero H.code hl
  refine Spec.Inv.costP_dec fun s _ ⟨_, hJs, hΦs⟩ v hv _ => ?_
  rw [ev_cw] at hv; cases hv
  refine (Spec.Inv.costP_seq (R := fun _ => True) ((loop_cost_weighted H hW hBab).pre fun t _ ht => ?_)
    (fun _ _ _ _ _ => trivial) (Spec.Inv.costP_of_cost (cost_return _))).mono ?_
  · subst ht
    exact ⟨1, lk_set_self _ _ _, fun _ => ⟨(H.hJ.setVar _ _ _).mpr hJs,
      by rw [H.hΦ.setVar]; exact hΦs⟩⟩
  · unfold rfBW; omega

/-! ## 5. Instantiated at `guestHooksR` (`FHypsB`) -/

/-- Weighted `op_dispatch` cost under `RFJX` (matching `FHypsB`). -/
def OpWeightedPreOpX (σ : Type) (M R Bab : Nat) : Prop :=
  OpWeightedCost σ guestCtx
    (RFJX guestC (Hooks.guestHooksR (σ := σ)) tEV tCK GP GR)
    Phi M R Bab

/-- Weighted `run_frames` bound at the concrete guest constants (`Bexc = 2`, `Bepi`, `Bfin`). -/
def bRFW (M R Bab : Nat) : Nat :=
  rfBW M R Bab 2 (max (1 + Wire.srBGuest + 0) 0 + 0) (finBnd Wire.finBsGuest)

/-- **Weighted `run_frames` conditional cost from `FHypsB`** (drop-in replacement for
`run_frames_condCost_FB`, cutting `bRF` by ~100×!). -/
theorem run_frames_condCost_weighted (hF : FHypsB σ) {M Bop R Bab : Nat} (hM : M < 2 ^ 64)
    (opCost : CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "op_dispatch") (sg1 [])
      (PreOpX guestC tEV tCK GP GR M) Bop)
    (hW : OpWeightedPreOpX σ M R Bab) (hBab : Bop + 3 ≤ Bab) :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "run_frames") (sg0 [])
      (PreInvX guestC tEV tCK GP GR M) (bRFW M R Bab) := by
  have hB := bundle_ofX_R (op_dispatch_jSpecB hF M hM) opCost
    (fin_jSpec_guestR M) (fin_condCost_guestR M)
  have hRF := rfHyps_of_bundleX hB
  intro vs body callee rs hl
  refine (run_frames_costP_weighted hRF hW hBab vs body callee rs hl).pre
    fun s _ ⟨hloc, Γ, p, hG, _, _, ⟨hch, hΦ⟩, hJ⟩ => ⟨hloc, ⟨⟨Γ, hG, hch⟩, hJ⟩, hΦ⟩

end InitECandidate.Solver.Stage4

#print axioms InitECandidate.Solver.Stage4.run_frames_condCost_weighted
