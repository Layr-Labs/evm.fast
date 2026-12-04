import InitECandidate.Solver.SortAddr.CH

/-!
# Amortized loops

`chn_while_amort`: a loop whose iteration from `s0` costs at most `f s0` and lowers a potential
`μ` by at least `f s0 + 1` costs at most `μ s + 1 + F` in total, where `F` bounds `f` (for an aborted iteration). In `sort_elems` the pass loop
charges each segment `[left, right)` to the destination offsets it covers, so one pass costs a
multiple of the domain size instead of the domain size times the per-segment loop allowance.
-/

set_option autoImplicit false
set_option maxHeartbeats 4000000
set_option maxRecDepth 100000

namespace InitECandidate.Solver.SortAddr
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type} {X : Ctx 64}

theorem costP_while_amort_aux {I : PanSemStateFiniteExact 64 σ → Prop} {c : ExpHOL 64}
    {body : ProgHOL 64} (μ f : PanSemStateFiniteExact 64 σ → Nat) (F : Nat)
    (hclk : ∀ s, I s → I (decClockHOLFinite s))
    (hμclk : ∀ s, μ (decClockHOLFinite s) = μ s)
    (hfclk : ∀ s, f (decClockHOLFinite s) = f s)
    (hbody : ∀ s0, Inv.CostP σ X (fun s => s = s0 ∧ I s ∧ CondTrue s c) body (f s0))
    (hpost : ∀ s0, Hoare σ X (fun s => s = s0 ∧ I s ∧ CondTrue s c) body
      (fun r t => r = none ∧ I t ∧ μ t + f s0 + 1 ≤ μ s0))
    (hf : ∀ s, InCtx s X → I s → CondTrue s c → f s ≤ F) :
    ∀ n (s : PanSemStateFiniteExact 64 σ), InCtx s X → I s → μ s < n →
      Good (evaluateHOLFiniteState s (.while c body)).1 →
      s.clock ≤ (evaluateHOLFiniteState s (.while c body)).2.clock + (μ s + 1 + F) := by
  intro n
  induction n with
  | zero => intro s _ _ hμ; exact absurd hμ (Nat.not_lt_zero _)
  | succ n ih =>
      intro s hs hi hμ hto
      revert hto
      rw [evaluateHOLFiniteState_eq_evaluate_def s (.while c body)]
      dsimp only
      split
      · rename_i w hw
        split
        · rename_i hne
          have hcond : CondTrue s c := ⟨w, hw, hne⟩
          split
          · intro hto; exact absurd rfl hto.1
          · rename_i hclock
            have hdecs : InCtx (decClockHOLFinite s) X := hs
            have hcl : (decClockHOLFinite s).clock + 1 = s.clock := by
              simp [decClockHOLFinite]; omega
            have hpre : decClockHOLFinite s = decClockHOLFinite s ∧ I (decClockHOLFinite s) ∧
                CondTrue (decClockHOLFinite s) c :=
              ⟨rfl, hclk s hi, Inv.condTrue_decClock.mpr hcond⟩
            have hfs : f s ≤ F := hf s hs hi hcond
            have hctx := inCtx_eval hdecs body
            cases ho : (evaluateHOLFiniteState (decClockHOLFinite s) body).1 with
            | none =>
              simp only []
              intro hto
              have b1 := hbody _ _ hdecs hpre (by rw [ho]; simp [Good])
              have hq := hpost _ _ hdecs hpre (by rw [ho]; trivial)
              obtain ⟨-, hI, hle⟩ := hq
              rw [hμclk, hfclk] at hle
              have r1 := ih _ hctx hI (by omega) hto
              rw [hfclk] at b1
              omega
            | some r =>
              cases r with
              | «continue» =>
                simp only []
                intro _
                have hq := hpost _ _ hdecs hpre (by rw [ho]; trivial)
                rw [ho] at hq
                exact absurd hq.1 (by simp)
              | «break» =>
                simp only []
                intro _
                have hq := hpost _ _ hdecs hpre (by rw [ho]; trivial)
                rw [ho] at hq
                exact absurd hq.1 (by simp)
              | _ =>
                simp only []
                intro hto
                have b1 := hbody _ _ hdecs hpre (by rw [ho]; exact hto)
                rw [hfclk] at b1
                (try dsimp only); omega
        · intro _; (try dsimp only); omega
      · intro _; (try dsimp only); omega

/-- **Amortized loop.** Each iteration from `s0` costs at most `f s0` and lowers `μ` by at least
`f s0 + 1`; then the loop costs at most `M + 1 + F` from any state with `μ s ≤ M`, where `F`
bounds every `f` (an iteration that aborts is not charged to `μ`). -/
theorem chn_while_amort {I Q : PanSemStateFiniteExact 64 σ → Prop} {c : ExpHOL 64}
    {body : ProgHOL 64} (μ f : PanSemStateFiniteExact 64 σ → Nat) (M F : Nat)
    (hclk : ∀ s, I s → I (decClockHOLFinite s))
    (hμclk : ∀ s, μ (decClockHOLFinite s) = μ s)
    (hfclk : ∀ s, f (decClockHOLFinite s) = f s)
    (hbody : ∀ s0, CHn σ X (fun s => s = s0 ∧ I s ∧ CondTrue s c) body (f s0)
      (fun t => I t ∧ μ t + f s0 + 1 ≤ μ s0))
    (hf : ∀ s, InCtx s X → I s → CondTrue s c → f s ≤ F)
    (hexit : ∀ s, InCtx s X → I s → ev s c = some (.val (.word 0)) → Q s) :
    CHn σ X (fun s => I s ∧ μ s ≤ M) (.while c body) (M + 1 + F) Q := by
  refine ⟨?_, ?_⟩
  · intro s hs ⟨hi, hM⟩ hg
    have := costP_while_amort_aux μ f F hclk hμclk hfclk (fun s0 => (hbody s0).1)
      (fun s0 => hoare_post (hbody s0).2 fun _ _ _ _ h => ⟨h.1, h.2.1, h.2.2⟩) hf
      (μ s + 1) s hs hi (by omega) hg
    omega
  · refine hoare_pre (P := I) ?_ (fun _ _ h => h.1)
    refine hoare_while hclk ?_ (fun s hs hi h0 => ⟨rfl, hexit s hs hi h0⟩)
    intro s hs ⟨hi, hc⟩ ht
    have h := (hbody s).2 s hs ⟨rfl, hi, hc⟩ ht
    obtain ⟨hr, hI, -⟩ := h
    exact ⟨fun _ => hI, fun h => by rw [hr] at h; simp at h,
      fun h => by rw [hr] at h; simp at h, fun _ h => by rw [hr] at h; simp at h⟩

end InitECandidate.Solver.SortAddr
