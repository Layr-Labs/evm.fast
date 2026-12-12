import InitECandidate.Solver.Copy.Small
import InitECandidate.Solver.Copy.Zero

/-!
# Tight length-parameterized bounds for `memcpy` and `memzero`

Generalizes `Copy.Small` and `Copy.Zero` from the fixed `4096` bound to any `M ≤ 4096`, dividing the
measure of each strided loop (`K = 32`, `K = 8`, `K = 1`) by its stride `K` and using the loop-exit
remainder (`N - i < K`) on the following loop.

The branch-specific bounds for 200, 136 and 32 bytes are 34, 26 and 15 ticks.
The earlier tinyCopy prices remain available for existing callers.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Copy.Tiny
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe.Helpers
open InitECandidate.Solver.Copy

variable {σ : Type} {X : Ctx 64}

/-- Counter `i ≤ N` with remaining bytes `N - i ≤ R`. -/
def JRem (N : BitVec 64) (R : Nat) (s : PanSemStateFiniteExact 64 σ) : Prop :=
  s.locals.lookup nN = some (.val (.word N)) ∧
    ∃ w : BitVec 64, s.locals.lookup iN = some (.val (.word w)) ∧
      w.toNat ≤ N.toNat ∧ N.toNat - w.toNat ≤ R

private def muK (N : BitVec 64) (K : Nat) (s : PanSemStateFiniteExact 64 σ) : Nat :=
  match s.locals.lookup iN with
  | some (.val (.word w)) => (N.toNat - w.toNat) / K
  | _ => 0

private theorem geK_false_lt {N : BitVec 64} {K : Nat} (hN : N.toNat ≤ 4096) (hK : K ≤ 32)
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

theorem cnt_loopM {c : ExpHOL 64} {body : ProgHOL 64} {N : BitVec 64} {M R K : Nat}
    (hN : N.toNat ≤ 4096) (hK : 1 ≤ K) (hK2 : K ≤ 32)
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

private theorem loopKM {N : BitVec 64} {M : Nat} (hN : N.toNat ≤ 4096)
    {K : Nat} (hK : 1 ≤ K) (hK2 : K ≤ 32)
    (ss : List (SK × Nat × ExpHOL 64)) (hkn : keepsB nN (blk dN iN K ss) = true) :
    Inv.CostP σ X (JRem N M) (.while (geK nN iN K) (blk dN iN K ss)) ((M / K + 1) * (0 + 1)) ∧
      Hoare σ X (JRem N M) (.while (geK nN iN K) (blk dN iN K ss)) (fun r t => r = none → JRem N (min M (K - 1)) t) :=
  cnt_loopM hN hK hK2 (geK_cond hN hK2) (fun _ _ hn hw hle hf => geK_false_lt hN hK2 hn hw hle hf)
    (blk_zero _ _ _ ss) (blk_steps _ _ _ trivial ss) (keepsB_sound _ _ hkn) (blk_nc _ _ _ ss) (blk_nb _ _ _ ss)

private theorem loop1M {N : BitVec 64} {M : Nat} (hN : N.toNat ≤ 4096)
    (ss : List (SK × Nat × ExpHOL 64)) (hkn : keepsB nN (blk dN iN 1 ss) = true) :
    Inv.CostP σ X (JRem N M) (.while (ltN iN nN) (blk dN iN 1 ss)) ((M / 1 + 1) * (0 + 1)) ∧
      Hoare σ X (JRem N M) (.while (ltN iN nN) (blk dN iN 1 ss)) (fun r t => r = none → JRem N (min M 4096) t) :=
  cnt_loopM hN (by decide) (by decide) ltN_cond (fun _ _ _ _ _ _ => by omega)
    (blk_zero _ _ _ ss) (blk_steps _ _ _ trivial ss) (keepsB_sound _ _ hkn) (blk_nc _ _ _ ss) (blk_nb _ _ _ ss)

private theorem jrem_mono {N : BitVec 64} {R1 R2 : Nat} (hR : R1 ≤ R2)
    {s : PanSemStateFiniteExact 64 σ} (h : JRem N R1 s) : JRem N R2 s := by
  obtain ⟨hn, w, hw, hle, hr⟩ := h
  exact ⟨hn, w, hw, hle, by omega⟩

/-- Price the suffix separately on each branch of a conditional. -/
private theorem branch_seq {P : PanSemStateFiniteExact 64 σ → Prop} {c : ExpHOL 64}
    {a b rest : ProgHOL 64} {A B : Nat}
    (ha : Inv.CostP σ X P (.seq a rest) A)
    (hb : Inv.CostP σ X P (.seq b rest) B) :
    Inv.CostP σ X P (.seq (.ite c a b) rest) (max A B) := by
  intro s hs hp
  have he : evaluateHOLFiniteState s (.ite c a b) = evaluateHOLFiniteState s a ∨
      evaluateHOLFiniteState s (.ite c a b) = evaluateHOLFiniteState s b ∨
      evaluateHOLFiniteState s (.ite c a b) = (some .error, s) := by
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.ite c a b)]
    dsimp only
    split
    · split
      · exact Or.inr (Or.inl rfl)
      · exact Or.inl rfl
    · exact Or.inr (Or.inr rfl)
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq _ _)]
  dsimp only
  rcases he with h | h | h <;> rw [h]
  · have ha' := ha.mono (Nat.le_max_left A B) s hs hp
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq a rest)] at ha'
    exact ha'
  · have hb' := hb.mono (Nat.le_max_right A B) s hs hp
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq b rest)] at hb'
    exact hb'
  · intro _
    exact Nat.le_add_right _ _

/-- The word path leaves at most seven bytes for the two byte loops. -/
abbrev splitCopy (M : Nat) : Nat :=
  max (((M / 32 + 1) * (0 + 1) + (min M 31 / 8 + 1) * (0 + 1)) + (1 + ((min M 7 / 1 + 1) * (0 + 1) + 0)))
      (0 + ((M / 8 + 1) * (0 + 1) + ((min M 7 / 1 + 1) * (0 + 1) + 0)))

private theorem skel_split {N : BitVec 64} {M : Nat} (hN : N.toNat ≤ M) (hM : M ≤ 4096)
    (mk : SK → List Nat → List (SK × Nat × ExpHOL 64))
    (hk32 : keepsB nN (blk dN iN 32 (mk .w [0, 8, 16, 24])) = true)
    (hk8 : keepsB nN (blk dN iN 8 (mk .w [0])) = true)
    (hk8b : keepsB nN (blk dN iN 8 (mk .b [0, 1, 2, 3, 4, 5, 6, 7])) = true)
    (hk1 : keepsB nN (blk dN iN 1 (mk .b [0])) = true)
    (cond : ExpHOL 64) :
    Inv.CostP σ X (fun s => s.locals.lookup nN = some (.val (.word N)))
      (memSkel cond mk)
      (splitCopy M) := by
  unfold memSkel
  refine Inv.costP_dec fun s _ hn v hv _ => ?_
  rw [ev_cw] at hv; cases hv
  have hN4 : N.toNat ≤ 4096 := by omega
  have h32 := loopKM (σ := σ) (X := X) (N := N) (M := M) hN4 (K := 32) (by decide) (by decide) (mk .w [0, 8, 16, 24]) hk32
  have h8 := loopKM (σ := σ) (X := X) (N := N) (M := min M 31) hN4 (K := 8) (by decide) (by decide) (mk .w [0]) hk8
  have h8b := loopKM (σ := σ) (X := X) (N := N) (M := M) hN4 (K := 8) (by decide) (by decide) (mk .b [0, 1, 2, 3, 4, 5, 6, 7]) hk8b
  have h1 := loop1M (σ := σ) (X := X) (N := N) (M := min M 7) hN4 (mk .b [0]) hk1
  have ht := loopKM (σ := σ) (X := X) (N := N) (M := min (min M 31) 7) hN4
    (K := 8) (by decide) (by decide) (mk .b [0, 1, 2, 3, 4, 5, 6, 7]) hk8b
  have ht0 := ht.1
  rw [Nat.div_eq_of_lt (show min (min M 31) 7 < 8 by omega)] at ht0
  refine Inv.CostP.pre (P := JRem N M) ?_ ?_
  · unfold splitCopy
    refine branch_seq ?_ ?_
    · refine Inv.costP_seq (Inv.costP_seq h32.1 h32.2 h8.1)
        (hoare_seq h32.2 (fun _ _ _ hr _ _ hn' => absurd hn' hr)
          (hoare_pre h8.2 fun _ _ h => h rfl)) ?_
      refine Inv.costP_seq ht0 ?_ (Inv.costP_seq h1.1 h1.2 (Inv.costP_of_cost (cost_return _)))
      exact hoare_post ht.2 fun r t _ _ h hr => jrem_mono (by omega) (h hr)
    · refine Inv.costP_seq (Inv.costP_of_cost cost_skip) (hoare_skip fun _ _ h _ => h) ?_
      exact Inv.costP_seq h8b.1 h8b.2 (Inv.costP_seq h1.1 h1.2 (Inv.costP_of_cost (cost_return _)))
  · rintro t _ rfl
    exact ⟨by simp only [setVarHOLFinite]; rw [lookup_update_ne _ _ (by decide)]; exact hn,
      BitVec.ofNat 64 0, lk_set_self _ _ _, by simp, by simp; omega⟩

/-- Legacy bound for `memcpy` / `memzero` when `n ≤ M` (`M ≤ 4096`). -/
abbrev tinyCopy (M : Nat) : Nat :=
  max ((M / 32 + 1) * (0 + 1) + ((min M 31) / 8 + 1) * (0 + 1)) 0 +
    ((M / 8 + 1) * (0 + 1) + (((min M 7) / 1 + 1) * (0 + 1) + 0))

def CopyPreM (M : Nat) (vs : List (ValueHOL 64)) (_ : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ N : BitVec 64, vs[2]? = some (.val (.word N)) ∧ N.toNat ≤ M

def ZeroPreM (M : Nat) (vs : List (ValueHOL 64)) (_ : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ N : BitVec 64, vs[1]? = some (.val (.word N)) ∧ N.toNat ≤ M

theorem copy_split {N : BitVec 64} {M : Nat} (hN : N.toNat ≤ M) (hM : M ≤ 4096) :
    Inv.CostP σ X (fun s => s.locals.lookup nN = some (.val (.word N))) memcpyBody (splitCopy M) := by
  unfold memcpyBody splitCopy
  exact skel_split (σ := σ) (X := X) hN hM cpL (by decide_cbv) (by decide_cbv) (by decide_cbv) (by decide_cbv) _

theorem zero_split {N : BitVec 64} {M : Nat} (hN : N.toNat ≤ M) (hM : M ≤ 4096) :
    Inv.CostP σ X (fun s => s.locals.lookup nN = some (.val (.word N))) memzeroBody (splitCopy M) := by
  unfold memzeroBody splitCopy
  exact skel_split (σ := σ) (X := X) hN hM zL (by decide_cbv) (by decide_cbv) (by decide_cbv) (by decide_cbv) _

theorem memcpy_split {M : Nat} (hM : M ≤ 4096) (hC : X.code.lookup = guestCode) :
    Inv.CalleeCostP σ X (nm "memcpy") (CopyPreM M) (splitCopy M) := by
  intro vs body callee rs hl
  rw [hC] at hl
  obtain ⟨rfl, -, A, B, C, rfl, -, -, -, -, -, hC'⟩ :=
    lookupCode_three code_memcpy (by decide) (by decide) (by decide) hl
  intro s hs ⟨hloc, N, hN, hle⟩ hg
  simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hN
  subst hN
  exact copy_split hle hM s hs (show s.locals.lookup nN = _ by rw [hloc]; exact hC') hg

theorem memzero_split {M : Nat} (hM : M ≤ 4096) (hC : X.code.lookup = guestCode) :
    Inv.CalleeCostP σ X (nm "memzero") (ZeroPreM M) (splitCopy M) := by
  intro vs body callee rs hl
  rw [hC] at hl
  obtain ⟨rfl, -, A, B, rfl, -, -, -, hB⟩ := lookupCode_two code_memzero (by decide) hl
  intro s hs ⟨hloc, N, hN, hle⟩ hg
  simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hN
  subst hN
  exact zero_split hle hM s hs (show s.locals.lookup nN = _ by rw [hloc]; exact hB) hg

private theorem split_le (M : Nat) : splitCopy M ≤ tinyCopy M := by
  unfold splitCopy tinyCopy
  omega

theorem copy_tiny {N : BitVec 64} {M : Nat} (hN : N.toNat ≤ M) (hM : M ≤ 4096) :
    Inv.CostP σ X (fun s => s.locals.lookup nN = some (.val (.word N))) memcpyBody (tinyCopy M) := by
  exact (copy_split hN hM).mono (split_le M)

theorem zero_tiny {N : BitVec 64} {M : Nat} (hN : N.toNat ≤ M) (hM : M ≤ 4096) :
    Inv.CostP σ X (fun s => s.locals.lookup nN = some (.val (.word N))) memzeroBody (tinyCopy M) := by
  exact (zero_split hN hM).mono (split_le M)

theorem memcpy_tiny {M : Nat} (hM : M ≤ 4096) (hC : X.code.lookup = guestCode) :
    Inv.CalleeCostP σ X (nm "memcpy") (CopyPreM M) (tinyCopy M) := by
  exact (memcpy_split hM hC).mono (split_le M)

theorem memzero_tiny {M : Nat} (hM : M ≤ 4096) (hC : X.code.lookup = guestCode) :
    Inv.CalleeCostP σ X (nm "memzero") (ZeroPreM M) (tinyCopy M) := by
  exact (memzero_split hM hC).mono (split_le M)

#print axioms memcpy_split
#print axioms memzero_split
#print axioms memcpy_tiny
#print axioms memzero_tiny

end InitECandidate.Solver.Copy.Tiny
