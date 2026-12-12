import InitECandidate.Solver.Copy.Tiny

/-!
# Large-length and 8-aligned `memcpy` bounds (`Copy/BoundCopy.lean`)

Extends `Copy.Tiny` from `M ≤ 4096` to any `M ≤ 2 ^ 60`:
- `memcpy_bound`: for any `M ≤ 2 ^ 60`, `memcpy(dst, src, n)` with `n ≤ M` costs at most `tinyCopy M`.
- `memcpy_aligned`: when additionally `dst % 8 = 0` and `src % 8 = 0`, the aligned fast path always runs
  and leaves `< 8` remaining bytes, cutting the bound 5× to `alignedCopy M = M / 32 + 14` (e.g. `7,864,334`
  for `M = 251,658,240` vs `39,321,614` unaligned and `9,663,676,429` unconditional).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Copy.Bound
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe.Helpers
open InitECandidate.Solver.Copy
open InitECandidate.Solver.Copy.Tiny

variable {σ : Type} {X : Ctx 64}

private def muK (N : BitVec 64) (K : Nat) (s : PanSemStateFiniteExact 64 σ) : Nat :=
  match s.locals.lookup iN with
  | some (.val (.word w)) => (N.toNat - w.toNat) / K
  | _ => 0

private theorem geK_condB {N : BitVec 64} {K : Nat} (hN : N.toNat ≤ 2 ^ 60) (hK : K ≤ 32) :
    ∀ s : PanSemStateFiniteExact 64 σ, ∀ w : BitVec 64, s.locals.lookup nN = some (.val (.word N)) →
      s.locals.lookup iN = some (.val (.word w)) → w.toNat ≤ N.toNat → CondTrue s (geK nN iN K) →
      w.toNat + K ≤ N.toNat := by
  intro s w hn hw hle ⟨v, hv, hv0⟩
  obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hv hv0
  rw [ev_lv, hn] at hx; cases hx
  rw [ev_add2 (show ev s (lv iN) = some (.val (.word w)) by rw [ev_lv]; exact hw) (ev_cw s K)] at hy; cases hy
  simp only [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, Bool.not_eq_true', decide_eq_false_iff_not,
    BitVec.lt_def, BitVec.toNat_add, BitVec.toNat_ofNat] at hxy
  rw [Nat.mod_eq_of_lt (a := K) (by omega), Nat.mod_eq_of_lt (by omega)] at hxy
  omega

private theorem geK_false_ltB {N : BitVec 64} {K : Nat} (hN : N.toNat ≤ 2 ^ 60) (hK : K ≤ 32)
    {s : PanSemStateFiniteExact 64 σ} {w : BitVec 64}
    (hn : s.locals.lookup nN = some (.val (.word N)))
    (hw : s.locals.lookup iN = some (.val (.word w)))
    (hle : w.toNat ≤ N.toNat)
    (hf : ev s (geK nN iN K) = some (.val (.word 0))) :
    N.toNat - w.toNat ≤ K - 1 := by
  have hev := ev_cmp (o := .notLower) (s := s) (a := lv nN) (b := .op .add [lv iN, cw K])
    (by rw [ev_lv]; exact hn)
    (ev_add2 (by rw [ev_lv]; exact hw) (ev_cw s K))
  unfold geK at hf
  rw [hev] at hf
  simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hf
  have hcmp : Flapjack.Compiler.Encoders.Asm.wordCmpHOL .notLower N (w + BitVec.ofNat 64 K) = false := by
    cases hc : Flapjack.Compiler.Encoders.Asm.wordCmpHOL .notLower N (w + BitVec.ofNat 64 K)
    · rfl
    · rw [hc] at hf; simp at hf
  simp only [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, Bool.not_eq_false', decide_eq_true_eq,
    BitVec.lt_def, BitVec.toNat_add, BitVec.toNat_ofNat] at hcmp
  rw [Nat.mod_eq_of_lt (a := K) (by omega), Nat.mod_eq_of_lt (by omega)] at hcmp
  omega

private theorem cnt_loopMB {c : ExpHOL 64} {body : ProgHOL 64} {N : BitVec 64} {M R K : Nat}
    (hN : N.toNat ≤ 2 ^ 60) (hK : 1 ≤ K) (hK2 : K ≤ 32)
    (hcond : ∀ s : PanSemStateFiniteExact 64 σ, ∀ w : BitVec 64, s.locals.lookup nN = some (.val (.word N)) →
      s.locals.lookup iN = some (.val (.word w)) → w.toNat ≤ N.toNat → CondTrue s c → w.toNat + K ≤ N.toNat)
    (hfalse : ∀ s : PanSemStateFiniteExact 64 σ, ∀ w : BitVec 64, s.locals.lookup nN = some (.val (.word N)) →
      s.locals.lookup iN = some (.val (.word w)) → w.toNat ≤ N.toNat →
      ev s c = some (.val (.word 0)) → N.toNat - w.toNat ≤ R)
    (hb : Cost σ X body 0) (hs : Steps σ iN (· + BitVec.ofNat 64 K) body) (hk : Keeps σ nN body)
    (_hnc : NoCont σ body) (hnb : NoBrk (σ := σ) body) :
    Inv.CostP σ X (JRem N M) (.while c body) ((M / K + 1) * (0 + 1)) ∧
      Hoare σ X (JRem N M) (.while c body) (fun r t => r = none → JRem N (min M R) t) := by
  have hKp : 0 < K := by omega
  have hsucc : ∀ w : BitVec 64, w.toNat + K ≤ N.toNat → (w + BitVec.ofNat 64 K).toNat = w.toNat + K := by
    intro w hw
    rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (a := K) (by omega), Nat.mod_eq_of_lt (by omega)]
  have step : ∀ s : PanSemStateFiniteExact 64 σ, JRem N M s → CondTrue s c →
      ((evaluateHOLFiniteState s body).1 = none ∨ (evaluateHOLFiniteState s body).1 = some .continue) →
      JRem N M (evaluateHOLFiniteState s body).2 ∧ muK N K (evaluateHOLFiniteState s body).2 < muK N K s := by
    intro s ⟨hn, w, hw, hle, hrem⟩ hc hr
    have hle' := hcond s w hn hw hle hc
    have hi := hs s w hw hr
    have hn' := hk s (by rcases hr with h | h <;> simp [LoopExit, h])
    refine ⟨⟨hn'.trans hn, w + BitVec.ofNat 64 K, hi, by rw [hsucc w hle']; omega, by rw [hsucc w hle']; omega⟩, ?_⟩
    simp only [muK, hi, hw, hsucc w hle']
    have hsub : N.toNat - w.toNat = (N.toNat - (w.toNat + K)) + K := by omega
    rw [hsub, Nat.add_div_right _ hKp]
    omega
  refine ⟨?_, ?_⟩
  · refine Inv.costP_while (muK N K) (M / K) (fun s h => h) (fun _ => rfl) (Inv.costP_of_cost hb) ?_ ?_ ?_
    · intro s _ ⟨hj, hc⟩ _ hr
      exact (step s hj hc hr).1
    · intro s _ ⟨_, w, hw, _, hrem⟩ _
      simp only [muK, hw]
      exact Nat.div_le_div_right hrem
    · intro k s _ ⟨hj, hc, hk'⟩ _ hr
      have := (step s hj hc hr).2
      omega
  · refine hoare_while (fun s h => h) ?_ ?_
    · intro s _ ⟨hj, hc⟩ _
      refine ⟨fun h => (step s hj hc (Or.inl h)).1, fun h => (step s hj hc (Or.inr h)).1,
        fun h => absurd h (hnb s), fun v h hn => by rw [h] at hn; cases hn⟩
    · intro s _ ⟨hn, w, hw, hle, hrem⟩ hf _
      have hr := hfalse s w hn hw hle hf
      exact ⟨hn, w, hw, hle, Nat.le_min.mpr ⟨hrem, hr⟩⟩

private theorem loopKMB {N : BitVec 64} {M : Nat} (hN : N.toNat ≤ 2 ^ 60)
    {K : Nat} (hK : 1 ≤ K) (hK2 : K ≤ 32)
    (ss : List (SK × Nat × ExpHOL 64)) (hkn : keepsB nN (blk dN iN K ss) = true) :
    Inv.CostP σ X (JRem N M) (.while (geK nN iN K) (blk dN iN K ss)) ((M / K + 1) * (0 + 1)) ∧
      Hoare σ X (JRem N M) (.while (geK nN iN K) (blk dN iN K ss)) (fun r t => r = none → JRem N (min M (K - 1)) t) :=
  cnt_loopMB hN hK hK2 (geK_condB hN hK2) (fun _ _ hn hw hle hf => geK_false_ltB hN hK2 hn hw hle hf)
    (blk_zero _ _ _ ss) (blk_steps _ _ _ trivial ss) (keepsB_sound _ _ hkn) (blk_nc _ _ _ ss) (blk_nb _ _ _ ss)

private theorem loop1MB {N : BitVec 64} {M : Nat} (hN : N.toNat ≤ 2 ^ 60)
    (ss : List (SK × Nat × ExpHOL 64)) (hkn : keepsB nN (blk dN iN 1 ss) = true) :
    Inv.CostP σ X (JRem N M) (.while (ltN iN nN) (blk dN iN 1 ss)) ((M / 1 + 1) * (0 + 1)) ∧
      Hoare σ X (JRem N M) (.while (ltN iN nN) (blk dN iN 1 ss)) (fun r t => r = none → JRem N M t) := by
  have h := cnt_loopMB (σ := σ) (X := X) (M := M) (R := 2 ^ 60) hN (by decide) (by decide) ltN_cond
    (fun _ _ _ _ _ _ => by omega)
    (blk_zero _ _ _ ss) (blk_steps _ _ _ trivial ss) (keepsB_sound _ _ hkn) (blk_nc _ _ _ ss) (blk_nb _ _ _ ss)
  exact ⟨h.1, hoare_post h.2 fun r t _ _ hf hr => by
    obtain ⟨hn, w, hw, hle, hrem⟩ := hf hr
    exact ⟨hn, w, hw, hle, le_trans hrem (Nat.min_le_left _ _)⟩⟩

private theorem jrem_mono {N : BitVec 64} {R1 R2 : Nat} (hR : R1 ≤ R2)
    {s : PanSemStateFiniteExact 64 σ} (h : JRem N R1 s) : JRem N R2 s := by
  obtain ⟨hn, w, hw, hle, hr⟩ := h
  exact ⟨hn, w, hw, hle, by omega⟩

theorem copy_bound {N : BitVec 64} {M : Nat} (hN : N.toNat ≤ M) (hM : M ≤ 2 ^ 60) :
    Inv.CostP σ X (fun s => s.locals.lookup nN = some (.val (.word N))) memcpyBody (tinyCopy M) := by
  unfold memcpyBody memSkel tinyCopy
  refine Inv.costP_dec fun s _ hn v hv _ => ?_
  rw [ev_cw] at hv; cases hv
  have hN60 : N.toNat ≤ 2 ^ 60 := by omega
  have h32 := loopKMB (σ := σ) (X := X) (N := N) (M := M) hN60 (K := 32) (by decide) (by decide) (cpL .w [0, 8, 16, 24]) (by decide_cbv)
  have h8 := loopKMB (σ := σ) (X := X) (N := N) (M := min M 31) hN60 (K := 8) (by decide) (by decide) (cpL .w [0]) (by decide_cbv)
  have h8b := loopKMB (σ := σ) (X := X) (N := N) (M := M) hN60 (K := 8) (by decide) (by decide) (cpL .b [0, 1, 2, 3, 4, 5, 6, 7]) (by decide_cbv)
  have h1 := loop1MB (σ := σ) (X := X) (N := N) (M := min M 7) hN60 (cpL .b [0]) (by decide_cbv)
  refine Inv.CostP.pre (P := JRem N M) ?_ ?_
  · refine Inv.costP_seq (R := JRem N M) (Inv.costP_ite ?_ (Inv.costP_of_cost cost_skip)) ?_ ?_
    · refine Inv.CostP.pre (Inv.costP_seq h32.1 h32.2 h8.1) (fun t _ h => h.1)
    · refine hoare_ite ?_ (hoare_skip fun t _ h _ => h.1)
      refine hoare_pre (hoare_seq h32.2 (fun _ _ _ hr _ _ hn' => absurd hn' hr)
        (hoare_pre (hoare_post h8.2 fun r t _ _ h hr => jrem_mono (by omega) (h hr)) fun _ _ h => h rfl))
        (fun t _ h => h.1)
    · exact Inv.costP_seq h8b.1 h8b.2 (Inv.costP_seq h1.1 h1.2 (Inv.costP_of_cost (cost_return _)))
  · rintro t _ rfl
    exact ⟨by simp only [setVarHOLFinite]; rw [lookup_update_ne _ _ (by decide)]; exact hn,
      BitVec.ofNat 64 0, lk_set_self _ _ _, by simp, by simp; omega⟩

theorem memcpy_bound {M : Nat} (hM : M ≤ 2 ^ 60) (hC : X.code.lookup = guestCode) :
    Inv.CalleeCostP σ X (nm "memcpy") (CopyPreM M) (tinyCopy M) := by
  intro vs body callee rs hl
  rw [hC] at hl
  obtain ⟨rfl, -, A, B, C, rfl, -, -, -, -, -, hC'⟩ :=
    lookupCode_three code_memcpy (by decide) (by decide) (by decide) hl
  intro s hs ⟨hloc, N, hN, hle⟩ hg
  simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hN
  subst hN
  exact copy_bound hle hM s hs (show s.locals.lookup nN = _ by rw [hloc]; exact hC') hg

/-! ## 8-aligned `memcpy`: 5× tighter (`M / 32 + 14`) -/

abbrev alignedCopy (M : Nat) : Nat :=
  ((M / 32 + 1) * (0 + 1) + ((min M 31) / 8 + 1) * (0 + 1)) +
    (((min M 7) / 8 + 1) * (0 + 1) + (((min M 7) / 1 + 1) * (0 + 1) + 0))

def CopyPreAligned (M : Nat) (vs : List (ValueHOL 64)) (_ : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ D S N : BitVec 64, vs = [.val (.word D), .val (.word S), .val (.word N)] ∧
    D.toNat % 8 = 0 ∧ S.toNat % 8 = 0 ∧ N.toNat ≤ M

private theorem aligned_cond_true {D S : BitVec 64} (hD : D.toNat % 8 = 0) (hS : S.toNat % 8 = 0)
    {s : PanSemStateFiniteExact 64 σ}
    (hd : s.locals.lookup dN = some (.val (.word D)))
    (hs : s.locals.lookup sN = some (.val (.word S))) :
    ev s (.cmp .equal (.op .and [.op .or [lv dN, lv sN], cw 7]) (cw 0)) = some (.val (.word 1)) := by
  have hor : ev s (.op .or [lv dN, lv sN]) = some (.val (.word (D ||| S))) := by
    simp [ev, evalHOLExact, evalListHOLExact, lv, hd, hs, wordOpHOL, wordOp, valueIsWord, valueWord]
    show D ||| (S ||| 0#64) = D ||| S; rw [BitVec.or_zero]
  have hand : ev s (.op .and [.op .or [lv dN, lv sN], cw 7]) = some (.val (.word ((D ||| S) &&& BitVec.ofNat 64 7))) := by
    simp only [ev, evalHOLExact, evalListHOLExact, cw] at hor ⊢
    rw [hor]
    simp [wordOpHOL, wordOp, valueIsWord, valueWord]
    show (D ||| S) &&& (7#64 &&& BitVec.allOnes 64) = (D ||| S) &&& 7#64; rw [BitVec.and_allOnes]
  have hzero : (D ||| S) &&& BitVec.ofNat 64 7 = BitVec.ofNat 64 0 := by
    apply BitVec.eq_of_toNat_eq
    have h7 : (BitVec.ofNat 64 7).toNat = 2 ^ 3 - 1 := by decide
    rw [BitVec.toNat_and, h7, BitVec.toNat_or, Nat.and_or_distrib_right,
      Nat.and_two_pow_sub_one_eq_mod, Nat.and_two_pow_sub_one_eq_mod, hD, hS]
    rfl
  rw [ev_cmp hand (ev_cw s 0), hzero]
  rfl

theorem copy_aligned {D S N : BitVec 64} {M : Nat}
    (hD : D.toNat % 8 = 0) (hS : S.toNat % 8 = 0) (hN : N.toNat ≤ M) (hM : M ≤ 2 ^ 60) :
    Inv.CostP σ X (fun s => s.locals.lookup dN = some (.val (.word D)) ∧
        s.locals.lookup sN = some (.val (.word S)) ∧ s.locals.lookup nN = some (.val (.word N)))
      memcpyBody (alignedCopy M) := by
  unfold memcpyBody memSkel alignedCopy
  refine Inv.costP_dec fun s _ ⟨hd, hs, hn⟩ v hv _ => ?_
  rw [ev_cw] at hv; cases hv
  have hN60 : N.toNat ≤ 2 ^ 60 := by omega
  have h32 := loopKMB (σ := σ) (X := X) (N := N) (M := M) hN60 (K := 32) (by decide) (by decide) (cpL .w [0, 8, 16, 24]) (by decide_cbv)
  have h8 := loopKMB (σ := σ) (X := X) (N := N) (M := min M 31) hN60 (K := 8) (by decide) (by decide) (cpL .w [0]) (by decide_cbv)
  have h8b := loopKMB (σ := σ) (X := X) (N := N) (M := min M 7) hN60 (K := 8) (by decide) (by decide) (cpL .b [0, 1, 2, 3, 4, 5, 6, 7]) (by decide_cbv)
  have h1 := loop1MB (σ := σ) (X := X) (N := N) (M := min M 7) hN60 (cpL .b [0]) (by decide_cbv)
  let P0 : PanSemStateFiniteExact 64 σ → Prop := fun t =>
    t.locals.lookup dN = some (.val (.word D)) ∧ t.locals.lookup sN = some (.val (.word S)) ∧ JRem N M t
  refine Inv.CostP.pre (P := P0) ?_ ?_
  · refine Inv.costP_seq (R := JRem N (min M 7)) ?_ ?_ ?_
    · refine (Inv.costP_ite (P := P0) (Ba := (M / 32 + 1) * (0 + 1) + ((min M 31) / 8 + 1) * (0 + 1)) (Bb := 0)
        (Inv.CostP.pre (Inv.costP_seq h32.1 h32.2 h8.1) (fun t _ h => h.1.2.2))
        (Inv.costP_of_cost cost_skip)).mono (by omega)
    · refine hoare_ite ?_ ?_
      · refine hoare_pre (hoare_seq h32.2 (fun _ _ _ hr _ _ hn' => absurd hn' hr)
          (hoare_pre (hoare_post h8.2 fun r u _ _ h hr => jrem_mono (by omega) (h hr)) fun _ _ h => h rfl))
          (fun t _ h => h.1.2.2)
      · refine hoare_skip fun t _ ⟨hP0, hf⟩ _ => ?_
        have hc := aligned_cond_true hD hS hP0.1 hP0.2.1
        rw [hc] at hf; simp at hf
    · exact Inv.costP_seq h8b.1
        (hoare_post h8b.2 fun r u _ _ h hr => jrem_mono (by omega) (h hr))
        (Inv.costP_seq (R := fun _ => True) h1.1 (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _)))
  · rintro t _ rfl
    exact ⟨by simp only [setVarHOLFinite]; rw [lookup_update_ne _ _ (by decide)]; exact hd,
      by simp only [setVarHOLFinite]; rw [lookup_update_ne _ _ (by decide)]; exact hs,
      by simp only [setVarHOLFinite]; rw [lookup_update_ne _ _ (by decide)]; exact hn,
      BitVec.ofNat 64 0, lk_set_self _ _ _, by simp, by simp; omega⟩

theorem memcpy_aligned {M : Nat} (hM : M ≤ 2 ^ 60) (hC : X.code.lookup = guestCode) :
    Inv.CalleeCostP σ X (nm "memcpy") (CopyPreAligned M) (alignedCopy M) := by
  intro vs body callee rs hl
  rw [hC] at hl
  obtain ⟨rfl, -, A, B, C, rfl, hAB, hAC, hBC, hA, hB, hC'⟩ :=
    lookupCode_three code_memcpy (by decide) (by decide) (by decide) hl
  intro s hs ⟨hloc, D, S, N, hvs, hD, hS, hle⟩ hg
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl, rfl⟩ := hvs
  exact copy_aligned hD hS hle hM s hs
    ⟨by rw [hloc]; exact hA, by rw [hloc]; exact hB, by rw [hloc]; exact hC'⟩ hg

#eval ("alignedCopy heapSpan", alignedCopy 251658240)
#print axioms memcpy_bound
#print axioms memcpy_aligned

end InitECandidate.Solver.Copy.Bound
