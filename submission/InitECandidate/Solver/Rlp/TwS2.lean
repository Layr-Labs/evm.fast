import InitECandidate.Solver.Rlp.TwS
import InitECandidate.Solver.Walk.HFind

/-!
# `trie_walk` under the position invariant

`costP_while_doomedP` is `Mpt.costP_while_doomed` with a body cost that only holds under
the loop invariant. `tw_callee'` prices `trie_walk` with the short `memeq` body price
(`Rlp.twBody_costP`), keeping `twA ≤ 64 ∧ pos ≤ nlen ≤ 64` as the invariant.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Rlp
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type} {X : Ctx 64}

theorem costP_while_doomedP {c : ExpHOL 64} {body : ProgHOL 64} {Bb : Nat}
    (I : PanSemStateFiniteExact 64 σ → Prop) (μ : PanSemStateFiniteExact 64 σ → Nat) (M : Nat)
    (Doomed : PanSemStateFiniteExact 64 σ → Prop)
    (hbody : Inv.CostP σ X (fun s => I s ∧ CondTrue s c) body Bb)
    (hclk : ∀ s, I s → I (decClockHOLFinite s))
    (hM : ∀ s : PanSemStateFiniteExact 64 σ, InCtx s X → I s → CondTrue s c → ¬ Doomed s →
      μ s ≤ M)
    (hdec : ∀ s : PanSemStateFiniteExact 64 σ, InCtx s X → I s → CondTrue s c → 0 < s.clock →
      ¬ Doomed s →
      ((evaluateHOLFiniteState (decClockHOLFinite s) body).1 = none ∨
        (evaluateHOLFiniteState (decClockHOLFinite s) body).1 = some .continue) →
      I (evaluateHOLFiniteState (decClockHOLFinite s) body).2 ∧
        μ (evaluateHOLFiniteState (decClockHOLFinite s) body).2 < μ s)
    (hdoom : ∀ s : PanSemStateFiniteExact 64 σ, Doomed s → CondTrue s c ∧
      (Good (evaluateHOLFiniteState (decClockHOLFinite s) body).1 →
        ((evaluateHOLFiniteState (decClockHOLFinite s) body).1 = none ∨
          (evaluateHOLFiniteState (decClockHOLFinite s) body).1 = some .continue) ∧
        Doomed (evaluateHOLFiniteState (decClockHOLFinite s) body).2)) :
    CostP σ X I (.while c body) ((M + 1) * (Bb + 1)) := by
  have never : ∀ k (s : PanSemStateFiniteExact 64 σ), s.clock = k → Doomed s →
      ¬ Good (evaluateHOLFiniteState s (.while c body)).1 := by
    intro k
    induction k using Nat.strongRecOn with
    | _ k ih =>
    intro s hk hd
    obtain ⟨⟨w, hw, hne⟩, hstep⟩ := hdoom s hd
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.while c body)]
    dsimp only
    rw [hw]
    simp only [ne_eq, hne, not_false_eq_true, if_true]
    split
    · simp [Good]
    · have hlt : (evaluateHOLFiniteState (decClockHOLFinite s) body).2.clock < k := by
        have := evaluateHOLFiniteState_clock_le (decClockHOLFinite s) body
        simp only [decClockHOLFinite] at this ⊢
        omega
      by_cases hg : Good (evaluateHOLFiniteState (decClockHOLFinite s) body).1
      · obtain ⟨hex, hd'⟩ := hstep hg
        rcases hex with h | h
        · rw [h]; exact ih _ hlt _ rfl hd'
        · rw [h]; exact ih _ hlt _ rfl hd'
      · cases ho : (evaluateHOLFiniteState (decClockHOLFinite s) body).1 with
        | none => rw [ho] at hg; exact absurd good_none hg
        | some r =>
            rw [ho] at hg
            cases r with
            | «continue» => exact absurd (by simp [Good]) hg
            | «break» => exact absurd (by simp [Good]) hg
            | _ => simpa using hg
  suffices H : ∀ n (s : PanSemStateFiniteExact 64 σ), InCtx s X → I s →
      (CondTrue s c → ¬ Doomed s → μ s < n) →
      Good (evaluateHOLFiniteState s (.while c body)).1 →
      s.clock ≤ (evaluateHOLFiniteState s (.while c body)).2.clock + n * (Bb + 1) ∧
        InCtx (evaluateHOLFiniteState s (.while c body)).2 X by
    intro s hs hI hg
    exact H (M + 1) s hs hI (fun h hd => by have := hM s hs hI h hd; omega) hg
  intro n
  induction n with
  | zero =>
      intro s hs hI hμ hg
      have hnd : ¬ Doomed s := fun hd => never _ s rfl hd hg
      revert hg
      rw [evaluateHOLFiniteState_eq_evaluate_def s (.while c body)]
      dsimp only
      split
      · rename_i w hw
        split
        · rename_i hne
          exact absurd (hμ ⟨w, hw, hne⟩ hnd) (Nat.not_lt_zero _)
        · intro _; exact ⟨by (try dsimp only); omega, hs⟩
      · intro _; exact ⟨by (try dsimp only); omega, hs⟩
  | succ n ih =>
      intro s hs hI hμ hg
      have hnd : ¬ Doomed s := fun hd => never _ s rfl hd hg
      revert hg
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
            have hpos : 0 < s.clock := Nat.pos_of_ne_zero hclock
            have hdecs : InCtx (decClockHOLFinite s) X := hs
            have hcl : (decClockHOLFinite s).clock + 1 = s.clock := by
              simp [decClockHOLFinite]; omega
            have hμs : μ s < n + 1 := hμ hcond hnd
            cases ho : (evaluateHOLFiniteState (decClockHOLFinite s) body).1 with
            | none =>
              simp only []
              intro hto
              obtain ⟨b1, b2⟩ : _ ∧ _ := ⟨hbody _ hdecs ⟨hclk s hI, Spec.condTrue_decClock.mpr hcond⟩ (by rw [ho]; simp [Good]), inCtx_eval hdecs body⟩
              obtain ⟨hI', hlt⟩ := hdec s hs hI hcond hpos hnd (Or.inl ho)
              obtain ⟨r1, r2⟩ := ih _ b2 hI' (fun _ _ => by omega) hto
              exact ⟨by rw [Nat.succ_mul]; omega, r2⟩
            | some r =>
              cases r with
              | «continue» =>
                simp only []
                intro hto
                obtain ⟨b1, b2⟩ : _ ∧ _ := ⟨hbody _ hdecs ⟨hclk s hI, Spec.condTrue_decClock.mpr hcond⟩ (by rw [ho]; simp [Good]), inCtx_eval hdecs body⟩
                obtain ⟨hI', hlt⟩ := hdec s hs hI hcond hpos hnd (Or.inr ho)
                obtain ⟨r1, r2⟩ := ih _ b2 hI' (fun _ _ => by omega) hto
                exact ⟨by rw [Nat.succ_mul]; omega, r2⟩
              | «break» =>
                simp only []
                intro _
                obtain ⟨b1, b2⟩ : _ ∧ _ := ⟨hbody _ hdecs ⟨hclk s hI, Spec.condTrue_decClock.mpr hcond⟩ (by rw [ho]; simp [Good]), inCtx_eval hdecs body⟩
                exact ⟨by (try dsimp only); rw [Nat.succ_mul]; omega, b2⟩
              | _ =>
                simp only []
                intro hto
                obtain ⟨b1, b2⟩ : _ ∧ _ := ⟨hbody _ hdecs ⟨hclk s hI, Spec.condTrue_decClock.mpr hcond⟩ (by rw [ho]; exact hto), inCtx_eval hdecs body⟩
                exact ⟨by (try dsimp only); rw [Nat.succ_mul]; omega, b2⟩
        · intro _; exact ⟨by (try dsimp only); omega, hs⟩
      · intro _; exact ⟨by (try dsimp only); omega, hs⟩

/-- The walk loop under `twA ≤ 64` and `TI`, for the guest. -/
theorem tw_while_costNP {lo : BitVec 64} {L : Nat}
    (hD : DomIn guestCtx.memaddrs lo L) (hL : L + 8 ≤ 2 ^ 64) {Bb : Nat}
    (hb : Inv.CostP σ guestCtx (fun s => TI s.locals) twLoopBody Bb) :
    Spec.CostP σ guestCtx (fun s => twA guestCtx.memaddrs s ≤ 64 ∧ TI s.locals) (.while twCond twLoopBody)
      ((64 * (L + 1 + 1) + (L + 1) + 1) * (Bb + 1)) := by
  have hQdom : ∀ (M : BitVec 64 → HolWordLab 64) v, zQ guestCtx.memaddrs M v = true →
      (v - lo).toNat < L := fun M v h => hD v (zQ_dom h).2
  have hC : guestCtx.code.lookup = guestCode := guestCtx_code
  refine costP_while_doomedP (fun s => twA guestCtx.memaddrs s ≤ 64 ∧ TI s.locals) (twMu guestCtx.memaddrs (L + 1))
    (64 * (L + 1 + 1) + (L + 1))
    (fun s => InCtx s guestCtx ∧ ∃ V, s.locals.lookup (nm "node") = some (.val (.word V)) ∧
      runLenG (zQ guestCtx.memaddrs s.memory) (zG s.memory) (L + 1) V = L + 1)
    (hb.pre fun s _ h => h.1.2) (fun s h => h) ?_ ?_ ?_
  · -- the measure is bounded under the invariant
    rintro s _ ⟨hI, -⟩ _ _
    have h2 : twR guestCtx.memaddrs (L + 1) s ≤ L + 1 := runLenG_le _ _ _ _
    have := Nat.mul_le_mul_right (L + 1 + 1) hI
    unfold twMu
    omega
  · -- completed iterations from non-doomed states keep the invariant and decrease the measure
    rintro s hs ⟨hI, hTI⟩ hc _ hnd hexit
    have hTI' : TI (evaluateHOLFiniteState (decClockHOLFinite s) twLoopBody).2.locals :=
      tw_hoareT (decClockHOLFinite s) hs hTI (by rcases hexit with h | h <;> rw [h] <;> simp) hexit
    have hstep := tw_step hC (decClockHOLFinite s) (decClockHOLFinite s) hs
      ⟨rfl, Spec.condTrue_decClock.mpr hc⟩ (by rcases hexit with h | h <;> rw [h] <;> simp) hexit
    have hA0 : twA guestCtx.memaddrs (decClockHOLFinite s) = twA guestCtx.memaddrs s := rfl
    generalize evaluateHOLFiniteState (decClockHOLFinite s) twLoopBody = E at hstep hTI' ⊢
    obtain ⟨r, t⟩ := E
    dsimp only at hstep hTI' ⊢
    rcases hstep with hlt | ⟨V, hV, hQ, hn, hm, hA⟩
    · rw [hA0] at hlt
      have h2 : twR guestCtx.memaddrs (L + 1) t ≤ L + 1 := runLenG_le _ _ _ _
      have := Nat.mul_le_mul_right (L + 1 + 1) (Nat.succ_le_of_lt hlt)
      rw [Nat.succ_mul] at this
      refine ⟨⟨by omega, hTI'⟩, ?_⟩
      unfold twMu
      omega
    · rw [hA0] at hA
      have hV' : s.locals.lookup (nm "node") = some (.val (.word V)) := hV
      have hQ' : zQ guestCtx.memaddrs s.memory V = true := hQ
      have hn' : t.locals.lookup (nm "node") = some (.val (.word (zG s.memory V))) := hn
      have hm' : t.memory = s.memory := hm
      have hnotfull : runLenG (zQ guestCtx.memaddrs s.memory) (zG s.memory) (L + 1) V ≠ L + 1 :=
        fun h => hnd ⟨hs, V, hV', h⟩
      have hR0 : runLenG (zQ guestCtx.memaddrs s.memory) (zG s.memory) (L + 1) V =
          runLenG (zQ guestCtx.memaddrs s.memory) (zG s.memory) L (zG s.memory V) + 1 := by
        simp only [runLenG, hQ', if_true]
      have hle := runLenG_le (zQ guestCtx.memaddrs s.memory) (zG s.memory) L (zG s.memory V)
      have hR1 := runLenG_succ_of_lt (zQ guestCtx.memaddrs s.memory) (zG s.memory) L (zG s.memory V)
        (by omega)
      have ht : twR guestCtx.memaddrs (L + 1) t =
          runLenG (zQ guestCtx.memaddrs s.memory) (zG s.memory) L (zG s.memory V) := by
        unfold twR
        rw [hm', wl_of hn', hR1]
      have hs' : twR guestCtx.memaddrs (L + 1) s =
          runLenG (zQ guestCtx.memaddrs s.memory) (zG s.memory) (L + 1) V := by
        unfold twR
        rw [wl_of hV']
      refine ⟨⟨by rw [hA]; exact hI, hTI'⟩, ?_⟩
      unfold twMu
      rw [hA, ht, hs', hR0]
      omega
  · -- doomed states loop forever
    intro s ⟨hs, V, hV, hfull⟩
    have hQV : zQ guestCtx.memaddrs s.memory V = true :=
      (runLenG_eq_iff _ _ (L + 1) V).mp hfull 0 (by omega)
    have hV0 := (zQ_dom hQV).1
    refine ⟨⟨1, ?_, by decide⟩, fun hg => ?_⟩
    · have : ev s twCond = some (.val (.word (if wordCmpHOL .notEqual V (BitVec.ofNat 64 0)
          then 1 else 0))) := ev_cmp (ev_lw hV) (ev_cw _ 0)
      rw [show wordCmpHOL .notEqual V (BitVec.ofNat 64 0) = true by
        simp [wordCmpHOL]; exact hV0] at this
      exact this
    · have hd := tw_doom hC s.memory V hQV (decClockHOLFinite s) hs ⟨rfl, hV⟩ hg
      obtain ⟨hr, hm, hn⟩ := hd
      refine ⟨Or.inl hr, inCtx_eval (s := decClockHOLFinite s) hs twLoopBody, zG s.memory V, hn, ?_⟩
      rw [hm]
      exact runLen_full_dom (hQdom s.memory) V hfull


/-! ## The guest: `trie_walk` and `trie_lookup` with short `memeq` calls -/

abbrev twLB2 : Nat := 1 + bFail + ((1 + KeyL.eqP + 2) + (1 + KeyL.eqP + 1))
abbrev twP2 : Nat := (64 * (2 ^ 35 + 1 + 1) + (2 ^ 35 + 1) + 1) * (twLB2 + 1) + 0

theorem tw_callee2 : Inv.CalleeCostP σ guestCtx (nm "trie_walk") TwPre twP2 := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, C, rfl, -, -, -, -, -, hCl⟩ :=
    lookupCode_three code_trie_walk (by decide) (by decide) (by decide) hl
  have hlb : Inv.CostP σ guestCtx (fun s => TI s.locals) twLoopBody twLB2 :=
    twBody_costP (InitECandidate.Solver.Walk.W6.hFind_cost (f := nm "mpt_fail") (B := bFail) (by decide_cbv))
      KeyL.memeq_small
  have hw := tw_while_costNP (σ := σ) (guest_domIn' rfl) (by decide) hlb
  unfold twBody
  refine Inv.costP_dec fun s _ ⟨hloc, N, hN, hle⟩ v hv _ => ?_
  rw [ev_cw] at hv; cases hv
  simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hN
  subst hN
  refine Inv.CostP.pre (P := fun t => twA guestCtx.memaddrs t ≤ 64 ∧ TI t.locals)
    (Inv.costP_seq (R := fun _ => True) (fun t ht hI hg => (hw t ht hI hg).1)
      (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))) ?_
  rintro t _ rfl
  have hnl : (setVarHOLFinite (nm "pos") (.val (.word (BitVec.ofNat 64 0))) s).locals.lookup (nm "nlen") =
      some (.val (.word N)) := by
    rw [TxAl.lk_setVar_ne (by decide), hloc]; exact hCl
  have hpos : (setVarHOLFinite (nm "pos") (.val (.word (BitVec.ofNat 64 0))) s).locals.lookup (nm "pos") =
      some (.val (.word (BitVec.ofNat 64 0))) := lk_set_self _ _ _
  refine ⟨?_, ⟨BitVec.ofNat 64 0, N, hpos, hnl, by simp, hle⟩⟩
  unfold twA
  rw [wl_of hnl, wl_of hpos]
  refine (cnt_le_n _ _ _).trans ?_
  simpa using hle

abbrev tlP2 : Nat := (1 + 68719476754 + 0) + (1 + twP2 + 0)

theorem tl_callee2 : CalleeCost σ guestCtx (nm "trie_lookup") tlP2 := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -⟩ := lookupCode_two code_tl (by decide) hl
  refine Inv.cost_of_costP_true ?_
  refine Inv.costP_seq (R := fun _ => True)
    (Inv.costP_of_cost (cost_call
      (InitECandidate.Solver.Walk.hFind_cost (f := nm "key_to_nibbles") (B := 68719476754) (by decide_cbv))
      (by intro _ _ _ _ h; cases h)))
    (fun _ _ _ _ _ => trivial) ?_
  refine Inv.costP_call (Pre := TwPre) tw_callee2 ?_ (fun _ _ _ _ h => by cases h)
  intro s _ _ vs hvs _
  obtain ⟨a1, r1, rfl, -, h1⟩ := evs_cons_inv hvs
  obtain ⟨a2, r2, rfl, -, h2⟩ := evs_cons_inv h1
  obtain ⟨a3, r3, rfl, h3, -⟩ := evs_cons_inv h2
  rw [ev_cw] at h3; cases h3
  exact ⟨_, rfl, by decide⟩

#eval tlP2

end InitECandidate.Solver.Rlp

#print axioms InitECandidate.Solver.Rlp.tl_callee2
