import InitECandidate.Solver.Copy.Tiny
import InitECandidate.Solver.Copy.Memeq

/-!
# Length-parameterized `memeq` bound (`memeq_tiny`)

For any `M ≤ 4096`, `memeq(a, b, n)` with `n ≤ M` costs at most `tinyCopy M` ticks
(`tinyCopy 32 = 19`, `tinyCopy 20 = 16`, down from `9,663,676,429`).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 2000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Copy.Tiny
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS)
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe.Helpers
open InitECandidate.Solver.Copy
open InitECandidate.Solver.CopyS

variable {σ : Type}

private abbrev geM (k : Nat) : ExpHOL 64 := .cmp .notLower (lv nN) (.op .add [lv iN, cw k])
private abbrev ltM : ExpHOL 64 := .cmp .lower (lv iN) (lv nN)

private theorem eq_loopKM {N : BitVec 64} {M K : Nat} (hN : N.toNat ≤ 4096)
    (hK : 1 ≤ K) (hK4 : K ≤ 4096) {body : ProgHOL 64}
    (hcost : CompactCostReplay.price ([], [], []) body = some 0)
    (hst : stepsKB iN K body = true) (hkn : keepsB nN body = true) (hnb : noBrkB body = true) :
    Inv.CostP σ guestCtx (JRem N M) (.while (geM K) body) ((M / K + 1) * (0 + 1)) ∧
    Hoare σ guestCtx (JRem N M) (.while (geM K) body)
      (fun r t => r = none → JRem N (min M (K - 1)) t) := by
  let μ : PanSemStateFiniteExact 64 σ → Nat := fun s =>
    match s.locals.lookup iN with
    | some (.val (.word I)) => (N.toNat - I.toNat) / K
    | _ => 0
  have hb : Cost σ guestCtx body 0 := freeC hcost
  have hstep := stepsKB_sound (σ := σ) iN K body hst
  have hkeep := keepsB_sound (σ := σ) nN body hkn
  have hnoBrk := noBrkB_sound (σ := σ) body hnb
  have hge : ∀ s : PanSemStateFiniteExact 64 σ, ∀ I : BitVec 64,
      s.locals.lookup nN = some (.val (.word N)) →
      s.locals.lookup iN = some (.val (.word I)) →
      I.toNat ≤ N.toNat → CondTrue s (geM K) → I.toNat + K ≤ N.toNat := by
    intro s I hn hi hle ⟨w, hw, hw0⟩
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
    rw [ev_lv, hn] at hx; cases hx
    obtain ⟨a, b, ha, hb', hab⟩ := Inv.ev_add2_inv hy
    rw [ev_lv, hi] at ha; cases ha
    rw [ev_cw] at hb'; cases hb'
    simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hab; subst hab
    have hge' : (I + BitVec.ofNat 64 K).toNat ≤ N.toNat := by
      simp only [wordCmpHOL, Bool.not_eq_true', decide_eq_false_iff_not, BitVec.lt_def, not_lt] at hxy
      exact hxy
    rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega), Nat.mod_eq_of_lt (by omega)] at hge'
    exact hge'
  have hstepJ : ∀ s : PanSemStateFiniteExact 64 σ, JRem N M s → CondTrue s (geM K) →
      Completes s body →
      JRem N M (evaluateHOLFiniteState s body).2 ∧ μ (evaluateHOLFiniteState s body).2 < μ s := by
    intro s ⟨hn, I, hi, hle, hrem⟩ hc hexit
    have hIK := hge s I hn hi hle hc
    have hi' := hstep s I hi hexit
    have hn' := (hkeep s (by rcases hexit with h | h <;> simp [LoopExit, h])).trans hn
    have hadd : (I + BitVec.ofNat 64 K).toNat = I.toNat + K := by
      rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega), Nat.mod_eq_of_lt (by omega)]
    refine ⟨⟨hn', I + BitVec.ofNat 64 K, hi', by omega, by omega⟩, ?_⟩
    simp only [μ, hi', hi, hadd]
    have hsub : N.toNat - (I.toNat + K) + K = N.toNat - I.toNat := by omega
    rw [← hsub, Nat.add_div_right _ (by omega)]
    omega
  refine ⟨?_, ?_⟩
  · refine Inv.costP_while μ (M / K) (fun _ h => h) (fun _ => rfl) (Inv.costP_of_cost hb) ?_ ?_ ?_
    · intro s _ ⟨hj, hc⟩ _ hexit; exact (hstepJ s hj hc hexit).1
    · intro s _ ⟨_, I, hi, _, hrem⟩ _; simp only [μ, hi]; exact Nat.div_le_div_right hrem
    · intro k s _ ⟨hj, hc, hk⟩ _ hexit; subst hk; exact (hstepJ s hj hc hexit).2
  · refine hoare_while (I := JRem N M) (Q := fun r t => r = none → JRem N (min M (K - 1)) t)
      (fun _ h => h) ?_ ?_
    · intro s _ ⟨hj, hc⟩ _
      refine ⟨fun h => (hstepJ s hj hc (Or.inl h)).1, fun h => (hstepJ s hj hc (Or.inr h)).1,
        fun h _ => absurd h (hnoBrk s), fun _ h hn => by rw [h] at hn; cases hn⟩
    · intro s _ ⟨hn, I, hi, hle, hrem⟩ hf _
      have hlt : N.toNat < I.toNat + K := by
        unfold geM at hf
        rw [ev_cmp (by rw [ev_lv, hn]) (ev_add2 (by rw [ev_lv, hi]) (ev_cw s K))] at hf
        simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hf
        have hfalse : wordCmpHOL .notLower N (I + BitVec.ofNat 64 K) = false := by
          cases hc : wordCmpHOL .notLower N (I + BitVec.ofNat 64 K)
          · rfl
          · rw [hc] at hf; simp at hf
        simp only [wordCmpHOL, Bool.not_eq_false', decide_eq_true_eq, BitVec.lt_def] at hfalse
        rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega), Nat.mod_eq_of_lt (by omega)] at hfalse
        exact hfalse
      exact ⟨hn, I, hi, hle, by omega⟩

private theorem eq_loop1M {N : BitVec 64} {M : Nat} (hN : N.toNat ≤ 4096) {body : ProgHOL 64}
    (hcost : CompactCostReplay.price ([], [], []) body = some 0)
    (hst : stepsKB iN 1 body = true) (hkn : keepsB nN body = true) :
    Inv.CostP σ guestCtx (JRem N M) (.while ltM body) ((M / 1 + 1) * (0 + 1)) := by
  let μ : PanSemStateFiniteExact 64 σ → Nat := fun s =>
    match s.locals.lookup iN with
    | some (.val (.word I)) => N.toNat - I.toNat
    | _ => 0
  have hb : Cost σ guestCtx body 0 := freeC hcost
  have hstep := stepsKB_sound (σ := σ) iN 1 body hst
  have hkeep := keepsB_sound (σ := σ) nN body hkn
  have hlt : ∀ s : PanSemStateFiniteExact 64 σ, ∀ I : BitVec 64,
      s.locals.lookup nN = some (.val (.word N)) →
      s.locals.lookup iN = some (.val (.word I)) →
      CondTrue s ltM → I.toNat < N.toNat := by
    intro s I hn hi ⟨w, hw, hw0⟩
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
    rw [ev_lv, hi] at hx; cases hx
    rw [ev_lv, hn] at hy; cases hy
    exact Spec.lower_true hxy
  have hstepJ : ∀ s : PanSemStateFiniteExact 64 σ, JRem N M s → CondTrue s ltM →
      Completes s body →
      JRem N M (evaluateHOLFiniteState s body).2 ∧ μ (evaluateHOLFiniteState s body).2 < μ s := by
    intro s ⟨hn, I, hi, hle, hrem⟩ hc hexit
    have hlt' := hlt s I hn hi hc
    have hi' := hstep s I hi hexit
    have hn' := (hkeep s (by rcases hexit with h | h <;> simp [LoopExit, h])).trans hn
    have hadd : (I + BitVec.ofNat 64 1).toNat = I.toNat + 1 := by
      rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega), Nat.mod_eq_of_lt (by omega)]
    refine ⟨⟨hn', I + BitVec.ofNat 64 1, hi', by omega, by omega⟩, ?_⟩
    simp only [μ, hi', hi, hadd]; omega
  refine Inv.costP_while μ (M / 1) (fun _ h => h) (fun _ => rfl) (Inv.costP_of_cost hb) ?_ ?_ ?_
  · intro s _ ⟨hj, hc⟩ _ hexit; exact (hstepJ s hj hc hexit).1
  · intro s _ ⟨_, I, hi, _, hrem⟩ _; simp only [μ, hi]; omega
  · intro k s _ ⟨hj, hc, hk⟩ _ hexit; subst hk; exact (hstepJ s hj hc hexit).2

private theorem keep_jrem {N : BitVec 64} {M : Nat} {p : ProgHOL 64}
    (hki : keepsB iN p = true) (hkn : keepsB nN p = true) :
    Hoare σ guestCtx (JRem N M) p (fun r t => r = none → JRem N M t) := by
  intro s _ ⟨hn, I, hi, hle, hrem⟩ _ hr
  exact ⟨(keepsB_sound nN p hkn s (Or.inl hr)).trans hn, I,
    (keepsB_sound iN p hki s (Or.inl hr)).trans hi, hle, hrem⟩

theorem memeq_body_tiny {N : BitVec 64} {M : Nat} (hN : N.toNat ≤ M) (hM : M ≤ 4096) :
    Inv.CostP σ guestCtx (fun s => s.locals.lookup nN = some (.val (.word N))) memeqBody (tinyCopy M) := by
  have hN4 : N.toNat ≤ 4096 := by omega
  unfold memeqBody tinyCopy
  refine Inv.costP_dec fun s _ hn v hv _ => ?_
  rw [ev_cw] at hv; cases hv
  refine Inv.CostP.pre (P := JRem N M) ?_ ?_
  · refine Inv.costP_seq (R := JRem N M) (Inv.costP_ite ?_ (Inv.costP_of_cost cost_skip)) ?_ ?_
    · refine Inv.CostP.mono (B := 0 + (0 + (0 + ((M / 32 + 1) * (0 + 1) + ((min M 31) / 8 + 1) * (0 + 1)))))
        (Inv.CostP.pre (P := JRem N M) ?_ (fun t _ h => h.1)) (by omega)
      refine Inv.costP_seq (R := JRem N M) (Inv.costP_of_cost (freeC (by decide_cbv))) (keep_jrem (by decide) (by decide)) ?_
      refine Inv.costP_seq (R := JRem N M) (Inv.costP_of_cost (freeC (by decide_cbv))) (keep_jrem (by decide) (by decide)) ?_
      refine Inv.costP_seq (R := JRem N M) (Inv.costP_of_cost (freeC (by decide_cbv))) (keep_jrem (by decide) (by decide)) ?_
      refine Inv.costP_seq
        (eq_loopKM hN4 (K := 32) (by decide) (by decide) (by decide_cbv) (by decide) (by decide) (by decide)).1
        (eq_loopKM hN4 (K := 32) (by decide) (by decide) (by decide_cbv) (by decide) (by decide) (by decide)).2
        (eq_loopKM (M := min M 31) hN4 (K := 8) (by decide) (by decide) (by decide_cbv) (by decide) (by decide) (by decide)).1
    · refine hoare_ite ?_ (hoare_skip fun t _ h _ => h.1)
      refine hoare_pre (P := JRem N M) ?_ (fun t _ h => h.1)
      refine hoare_seq (keep_jrem (by decide) (by decide)) (fun _ _ _ hr _ _ hn' => absurd hn' hr) (hoare_pre ?_ fun _ _ h => h rfl)
      refine hoare_seq (keep_jrem (by decide) (by decide)) (fun _ _ _ hr _ _ hn' => absurd hn' hr) (hoare_pre ?_ fun _ _ h => h rfl)
      refine hoare_seq (keep_jrem (by decide) (by decide)) (fun _ _ _ hr _ _ hn' => absurd hn' hr) (hoare_pre ?_ fun _ _ h => h rfl)
      refine hoare_seq
        (eq_loopKM hN4 (K := 32) (by decide) (by decide) (by decide_cbv) (by decide) (by decide) (by decide)).2
        (fun _ _ _ hr _ _ hn' => absurd hn' hr) (hoare_pre ?_ fun _ _ h => h rfl)
      exact hoare_post
        (eq_loopKM (M := min M 31) hN4 (K := 8) (by decide) (by decide) (by decide_cbv) (by decide) (by decide) (by decide)).2
        fun _ _ _ _ h hr => by
          obtain ⟨hn', I, hi', hle', hrem'⟩ := h hr
          exact ⟨hn', I, hi', hle', by omega⟩
    · refine Inv.costP_seq
        (eq_loopKM hN4 (K := 8) (by decide) (by decide) (by decide_cbv) (by decide) (by decide) (by decide)).1
        (eq_loopKM hN4 (K := 8) (by decide) (by decide) (by decide_cbv) (by decide) (by decide) (by decide)).2 ?_
      exact Inv.costP_seq (R := fun _ => True)
        (eq_loop1M (M := min M 7) hN4 (by decide_cbv) (by decide) (by decide))
        (fun _ _ _ _ _ => trivial)
        (Inv.costP_of_cost (cost_return _))
  · rintro t _ rfl
    exact ⟨by simp only [setVarHOLFinite]; rw [lookup_update_ne _ _ (by decide)]; exact hn,
      BitVec.ofNat 64 0, lk_set_self _ _ _, by simp, by simp; omega⟩

theorem memeq_tiny {M : Nat} (hM : M ≤ 4096) :
    Inv.CalleeCostP σ guestCtx (nm "memeq") (CopyPreM M) (tinyCopy M) := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, C, rfl, -, -, -, -, -, hC'⟩ :=
    lookupCode_three code_memeq (by decide) (by decide) (by decide) hl
  intro s hs ⟨hloc, N, hN, hle⟩ hg
  simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hN
  subst hN
  exact memeq_body_tiny hle hM s hs (show s.locals.lookup nN = _ by rw [hloc]; exact hC') hg

#print axioms memeq_tiny

end InitECandidate.Solver.Copy.Tiny
