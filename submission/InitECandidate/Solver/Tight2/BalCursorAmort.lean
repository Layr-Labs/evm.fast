import InitECandidate.Solver.Band2.HpAmort
import InitECandidate.Solver.Bnm.BalEFast
import InitECandidate.Solver.MemSafe.BalEnc.Main

/-!
# Cursor-amortized helpers for `BalPhase2Tight` (`Tight2/BalCursorAmort.lean`)

1. `copy_linear42` / `memcpy_linear42`: linear `memcpy` bound `≤ M + 15` for all `M ≤ 2^42`.
2. `memcpy_dom_linear`: via `MemSafe.Aw.funSpec_memcpyA`, on ANY `Good` execution of
   `memcpy(D, src, N)` with `D.toNat ≤ 2^62`, `N.toNat ≤ domTop + 64 ≤ 2^42` and cost `≤ N.toNat + 15`.
3. `rlp_encode_bytes_dom_linear`: on ANY `Good` execution of `rlp_encode_bytes(D, src, N)` with
   `D.toNat ≤ 2^60`, cost `≤ N.toNat + 37`, and on return `v = ofNat k` with `1 ≤ k`, `N.toNat ≤ k`,
   `D.toNat + k ≤ domTop + 128`.
4. `amort_while_cursor`: 2-bound cursor-amortized `while` rule:
   `Φmax + M * (Bn + 1) + (Ba + 1)`, paying the abort worst-case `Ba` at most ONCE per loop!
5. `codeEntryBody_amort` and `slotEntryLoop_advance`: cursor-progress lemmas for `codeSec`
   and `slotLoop`.
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false
set_option linter.unusedVariables false

namespace InitECandidate.Solver.Tight2.BalCursorAmort
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Copy InitECandidate.Solver.Copy.Tiny
open InitECandidate.Solver.MemSafe hiding Mem rd InR
open InitECandidate.Solver.MemSafe.Helpers hiding bN
open InitECandidate.Solver.MemSafe.Aw hiding Lk lk_new lk_res lk_upd qN dN
open InitECandidate.Solver.MemSafe.BalEnc
open InitECandidate.Solver.Bnm

variable {σ : Type} {X : Ctx 64}

/-! ## 1. Linear `memcpy` up to `2^42` -/

private def muK42 (N : BitVec 64) (K : Nat) (s : State σ) : Nat :=
  match s.locals.lookup iN with
  | some (.val (.word w)) => (N.toNat - w.toNat) / K
  | _ => 0

private theorem geK_cond42 {N : BitVec 64} {K : Nat} (hN : N.toNat ≤ 2 ^ 42) (hK : K ≤ 32)
    {s : State σ} {w : BitVec 64}
    (hn : s.locals.lookup nN = some (.val (.word N)))
    (hw : s.locals.lookup iN = some (.val (.word w)))
    (hle : w.toNat ≤ N.toNat) (hc : CondTrue s (geK nN iN K)) :
    w.toNat + K ≤ N.toNat := by
  obtain ⟨r, hr, hr0⟩ := hc
  have hev := ev_cmp (o := .notLower) (s := s) (a := lv nN) (b := .op .add [lv iN, cw K])
    (by rw [ev_lv]; exact hn) (ev_add2 (by rw [ev_lv]; exact hw) (ev_cw s K))
  unfold geK at hr
  change ev s _ = _ at hr
  rw [hev] at hr
  simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hr
  subst hr
  have hcmp : wordCmpHOL .notLower N (w + BitVec.ofNat 64 K) = true := by
    cases h : wordCmpHOL .notLower N (w + BitVec.ofNat 64 K)
    · simp [h] at hr0
    · rfl
  simp only [wordCmpHOL, Bool.not_eq_true', decide_eq_false_iff_not,
    BitVec.lt_def, BitVec.toNat_add, BitVec.toNat_ofNat] at hcmp
  rw [Nat.mod_eq_of_lt (a := K) (by omega), Nat.mod_eq_of_lt (by omega)] at hcmp
  omega

private theorem geK_false42 {N : BitVec 64} {K : Nat} (hN : N.toNat ≤ 2 ^ 42) (hK : K ≤ 32)
    {s : State σ} {w : BitVec 64}
    (hn : s.locals.lookup nN = some (.val (.word N)))
    (hw : s.locals.lookup iN = some (.val (.word w)))
    (hle : w.toNat ≤ N.toNat) (hf : ev s (geK nN iN K) = some (.val (.word 0))) :
    N.toNat - w.toNat ≤ K - 1 := by
  have hev := ev_cmp (o := .notLower) (s := s) (a := lv nN) (b := .op .add [lv iN, cw K])
    (by rw [ev_lv]; exact hn) (ev_add2 (by rw [ev_lv]; exact hw) (ev_cw s K))
  unfold geK at hf; rw [hev] at hf
  simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hf
  have hcmp : wordCmpHOL .notLower N (w + BitVec.ofNat 64 K) = false := by
    cases h : wordCmpHOL .notLower N (w + BitVec.ofNat 64 K)
    · rfl
    · rw [h] at hf; simp at hf
  simp only [wordCmpHOL, Bool.not_eq_false', decide_eq_true_eq,
    BitVec.lt_def, BitVec.toNat_add, BitVec.toNat_ofNat] at hcmp
  rw [Nat.mod_eq_of_lt (a := K) (by omega), Nat.mod_eq_of_lt (by omega)] at hcmp
  omega

private theorem ltN_cond42 {N : BitVec 64} {s : State σ} {w : BitVec 64}
    (hn : s.locals.lookup nN = some (.val (.word N)))
    (hw : s.locals.lookup iN = some (.val (.word w)))
    (hle : w.toNat ≤ N.toNat) (hc : CondTrue s (ltN iN nN)) :
    w.toNat + 1 ≤ N.toNat := by
  obtain ⟨r, hr, hr0⟩ := hc
  have hev := ev_cmp (o := .lower) (s := s) (a := lv iN) (b := lv nN)
    (by rw [ev_lv]; exact hw) (by rw [ev_lv]; exact hn)
  unfold ltN at hr
  change ev s _ = _ at hr
  rw [hev] at hr
  simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hr
  subst hr
  have hcmp : wordCmpHOL .lower w N = true := by
    cases h : wordCmpHOL .lower w N
    · simp [h] at hr0
    · rfl
  simp only [wordCmpHOL, decide_eq_true_eq, BitVec.lt_def] at hcmp
  omega

private theorem cnt_loop42 {c : ExpHOL 64} {body : ProgHOL 64} {N : BitVec 64} {M R K : Nat}
    (hN : N.toNat ≤ 2 ^ 42) (hK : 1 ≤ K) (hK2 : K ≤ 32)
    (hcond : ∀ s : State σ, ∀ w : BitVec 64, s.locals.lookup nN = some (.val (.word N)) →
      s.locals.lookup iN = some (.val (.word w)) → w.toNat ≤ N.toNat → CondTrue s c → w.toNat + K ≤ N.toNat)
    (hfalse : ∀ s : State σ, ∀ w : BitVec 64, s.locals.lookup nN = some (.val (.word N)) →
      s.locals.lookup iN = some (.val (.word w)) → w.toNat ≤ N.toNat →
      ev s c = some (.val (.word 0)) → N.toNat - w.toNat ≤ R)
    (hb : Cost σ X body 0) (hs : Steps σ iN (· + BitVec.ofNat 64 K) body) (hk : Keeps σ nN body)
    (hnb : NoBrk (σ := σ) body) :
    Inv.CostP σ X (JRem N M) (.while c body) ((M / K + 1) * (0 + 1)) ∧
      Hoare σ X (JRem N M) (.while c body) (fun r t => r = none → JRem N (min M R) t) := by
  have hKp : 0 < K := by omega
  have hsucc : ∀ w : BitVec 64, w.toNat + K ≤ N.toNat → (w + BitVec.ofNat 64 K).toNat = w.toNat + K := by
    intro w hw
    rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (a := K) (by omega), Nat.mod_eq_of_lt (by omega)]
  have step : ∀ s : State σ, JRem N M s → CondTrue s c →
      ((evaluateHOLFiniteState s body).1 = none ∨ (evaluateHOLFiniteState s body).1 = some .continue) →
      JRem N M (evaluateHOLFiniteState s body).2 ∧ muK42 N K (evaluateHOLFiniteState s body).2 < muK42 N K s := by
    intro s ⟨hn, w, hw, hle, hrem⟩ hc hr
    have hlt := hcond s w hn hw hle hc
    have hn' := hk s (by rcases hr with h | h <;> simp [LoopExit, h])
    have hw' := hs s w hw (by rcases hr with h | h <;> simp [h])
    refine ⟨⟨hn'.trans hn, w + BitVec.ofNat 64 K, hw', by rw [hsucc w hlt]; omega, by rw [hsucc w hlt]; omega⟩, ?_⟩
    simp only [muK42, hw, hw']
    rw [hsucc w hlt]
    have hsub : N.toNat - w.toNat = (N.toNat - (w.toNat + K)) + K := by omega
    rw [hsub, Nat.add_div_right _ hKp]; omega
  refine ⟨Inv.costP_while (muK42 N K) (M / K) (fun _ h => h) (fun _ => rfl) (Inv.costP_of_cost hb)
    (fun s _ ⟨hj, hc⟩ _ hr => (step s hj hc hr).1)
    (fun s _ ⟨_, w, hw, _, hr⟩ _ => by simp only [muK42, hw]; exact Nat.div_le_div_right hr)
    (fun k s _ ⟨hj, hc, hmu⟩ _ hr => by have := (step s hj hc hr).2; omega), ?_⟩
  refine hoare_while (I := JRem N M) (fun _ h => h) ?_ ?_
  · intro s _ ⟨hj, hc⟩ _
    refine ⟨fun h => (step s hj hc (Or.inl h)).1, fun h => (step s hj hc (Or.inr h)).1,
      fun h => absurd h (hnb s), fun v h hn => by rw [h] at hn; cases hn⟩
  · intro s _ ⟨hn, w, hw, hle, hrem⟩ hf _
    exact ⟨hn, w, hw, hle, Nat.le_min.mpr ⟨hrem, hfalse s w hn hw hle hf⟩⟩

theorem copy_linear42 {N : BitVec 64} (hN : N.toNat ≤ 2 ^ 42) :
    Inv.CostP σ X (fun s => s.locals.lookup nN = some (.val (.word N))) memcpyBody (N.toNat + 15) := by
  have h32 := cnt_loop42 (σ := σ) (X := X) (c := geK nN iN 32)
    (body := blk dN iN 32 (cpL .w [0, 8, 16, 24])) (N := N) (M := N.toNat) (R := 31) (K := 32)
    hN (by decide) (by decide)
    (fun _ _ hn hw hle hc => geK_cond42 hN (by decide) hn hw hle hc)
    (fun _ _ hn hw hle hf => geK_false42 hN (by decide) hn hw hle hf)
    (blk_zero _ _ _ _) (blk_steps _ _ _ trivial _)
    (keepsB_sound _ _ (by decide_cbv)) (blk_nb _ _ _ _)
  have h8 := cnt_loop42 (σ := σ) (X := X) (c := geK nN iN 8)
    (body := blk dN iN 8 (cpL .w [0])) (N := N) (M := min N.toNat 31) (R := 7) (K := 8)
    hN (by decide) (by decide)
    (fun _ _ hn hw hle hc => geK_cond42 hN (by decide) hn hw hle hc)
    (fun _ _ hn hw hle hf => geK_false42 hN (by decide) hn hw hle hf)
    (blk_zero _ _ _ _) (blk_steps _ _ _ trivial _)
    (keepsB_sound _ _ (by decide_cbv)) (blk_nb _ _ _ _)
  have h8b := cnt_loop42 (σ := σ) (X := X) (c := geK nN iN 8)
    (body := blk dN iN 8 (cpL .b [0, 1, 2, 3, 4, 5, 6, 7])) (N := N) (M := N.toNat) (R := 7) (K := 8)
    hN (by decide) (by decide)
    (fun _ _ hn hw hle hc => geK_cond42 hN (by decide) hn hw hle hc)
    (fun _ _ hn hw hle hf => geK_false42 hN (by decide) hn hw hle hf)
    (blk_zero _ _ _ _) (blk_steps _ _ _ trivial _)
    (keepsB_sound _ _ (by decide_cbv)) (blk_nb _ _ _ _)
  have h1 := cnt_loop42 (σ := σ) (X := X) (c := ltN iN nN)
    (body := blk dN iN 1 (cpL .b [0])) (N := N) (M := min N.toNat 7) (R := 2 ^ 42) (K := 1)
    hN (by decide) (by decide)
    (fun _ _ hn hw hle hc => ltN_cond42 hn hw hle hc)
    (fun _ _ _ _ _ _ => by omega)
    (blk_zero _ _ _ _) (blk_steps _ _ _ trivial _)
    (keepsB_sound _ _ (by decide_cbv)) (blk_nb _ _ _ _)
  have hB : max ((N.toNat / 32 + 1) * (0 + 1) + ((min N.toNat 31) / 8 + 1) * (0 + 1)) 0 +
      ((N.toNat / 8 + 1) * (0 + 1) + (((min N.toNat 7) / 1 + 1) * (0 + 1) + 0)) ≤ N.toNat + 15 := by omega
  refine Inv.CostP.mono ?_ hB
  unfold memcpyBody memSkel
  refine Inv.costP_dec fun s _ hn v hv _ => ?_
  rw [ev_cw] at hv; cases hv
  refine Inv.CostP.pre (P := JRem N N.toNat) ?_ ?_
  · refine Inv.costP_seq (R := JRem N N.toNat) (Inv.costP_ite ?_ (Inv.costP_of_cost cost_skip)) ?_ ?_
    · refine Inv.CostP.pre (Inv.costP_seq h32.1 h32.2 h8.1) (fun t _ h => h.1)
    · refine hoare_ite ?_ (hoare_skip fun t _ h _ => h.1)
      refine hoare_pre (hoare_seq h32.2 (fun _ _ _ hr _ _ hn' => absurd hn' hr)
        (hoare_pre (hoare_post h8.2 fun r t _ _ h hr => by
          obtain ⟨a, w, b, c, d⟩ := h hr; exact ⟨a, w, b, c, by omega⟩) fun _ _ h => h rfl))
        (fun t _ h => h.1)
    · exact Inv.costP_seq h8b.1 h8b.2 (Inv.costP_seq h1.1 h1.2 (Inv.costP_of_cost (cost_return _)))
  · rintro t _ rfl
    exact ⟨by simp only [setVarHOLFinite]; rw [lookup_update_ne _ _ (by decide)]; exact hn,
      BitVec.ofNat 64 0, lk_set_self _ _ _, by simp, by simp⟩

theorem memcpy_linear42 (hC : X.code.lookup = guestCode) {M : Nat} (hM : M ≤ 2 ^ 42) :
    Inv.CalleeCostP σ X (nm "memcpy")
      (fun vs _ => ∃ N : BitVec 64, vs[2]? = some (.val (.word N)) ∧ N.toNat ≤ M) (M + 15) := by
  intro vs body callee rs hl
  rw [hC] at hl
  obtain ⟨rfl, -, A, B, C, rfl, -, -, -, -, -, hC'⟩ :=
    lookupCode_three code_memcpy (by decide) (by decide) (by decide) hl
  intro s hs ⟨hloc, N, hN, hle⟩ hg
  simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hN
  subst hN
  exact (copy_linear42 (N := N) (by omega)).mono (by omega) s hs
    (show s.locals.lookup nN = _ by rw [hloc]; exact hC') hg

/-! ## 2. Domain-bounded linear `memcpy` and `rlp_encode_bytes` -/

private theorem ne_none_return (s : State σ) (e : ExpHOL 64) :
    (evaluateHOLFiniteState s (.return e)).1 ≠ none := by
  rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
  split
  · simp
  · split <;> simp

private theorem ne_none_seq {a b : ProgHOL 64} (hb : ∀ t : State σ, (evaluateHOLFiniteState t b).1 ≠ none)
    (s : State σ) : (evaluateHOLFiniteState s (.seq a b)).1 ≠ none := by
  rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
  cases evaluateHOLFiniteState s a with
  | mk r t => cases r with | none => exact hb t | some _ => simp

private theorem ne_none_dec {x : MlS} {sh : ShapeHOL} {e : ExpHOL 64} {k : ProgHOL 64}
    (hk : ∀ t : State σ, (evaluateHOLFiniteState t k).1 ≠ none) (s : State σ) :
    (evaluateHOLFiniteState s (.dec x sh e k)).1 ≠ none := by
  rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
  split
  · simp
  · split
    · exact hk _
    · simp

private theorem memcpyBody_ne_none (s : State σ) : (evaluateHOLFiniteState s memcpyBody).1 ≠ none := by
  unfold memcpyBody memSkel
  exact ne_none_dec (ne_none_seq (ne_none_seq (ne_none_seq (fun t => ne_none_return t _)))) s

/-- On ANY `Good` execution of `memcpy(D, src, N)` with `D.toNat ≤ 2^62`, `N.toNat ≤ domTop + 64`
and the call costs at most `N.toNat + 15`! -/
theorem memcpy_dom_linear {D N : BitVec 64} (hD : D.toNat ≤ 2 ^ 62) :
    Inv.CalleeCostP σ guestCtx (nm "memcpy")
      (fun vs _ => vs[0]? = some (.val (.word D)) ∧ vs[2]? = some (.val (.word N)))
      (N.toNat + 15) := by
  have hfs := MemSafe.Aw.funSpec_memcpyA (σ := σ) guestCtx_code alignedDom_guestCtx domBelow_guestCtx
  intro vs body callee rs hl
  have hl' := hl
  rw [guestCtx_code] at hl'
  obtain ⟨rfl, -, A, B, C, rfl, -, -, -, -, -, hC'⟩ :=
    lookupCode_three code_memcpy (by decide) (by decide) (by decide) hl'
  intro s hs ⟨hloc, hD0, hN0⟩ hg
  simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hD0 hN0
  subst hD0; subst hN0
  cases hr : (evaluateHOLFiniteState s memcpyBody).1 with
  | none => exact absurd hr (memcpyBody_ne_none s)
  | some r =>
    have hsp := hfs _ memcpyBody callee rs hl s hs hloc r hr (by rwa [hr] at hg) D N rfl rfl hD
    have hdt : domTop = 2 ^ 40 := rfl
    have hN42 : N.toNat ≤ 2 ^ 42 := by rcases hsp.2.2 with h | h <;> omega
    exact copy_linear42 hN42 s hs (show s.locals.lookup nN = _ by rw [hloc]; exact hC') hg

private theorem callD_ne_returned {f : MlS} {args : List (ExpHOL 64)} {s : State σ} {v : ValueHOL 64} :
    (evaluateHOLFiniteState s (.call (some (none, none)) f args)).1 ≠ some (.returned v) := by
  rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
  split
  · simp
  · split
    · simp
    · split
      · simp
      · split
        · simp
        · simp
        · simp
        · split <;> simp
        · simp
        · rename_i other _ _ _ hret _ _
          intro h; cases h; exact hret v rfl

private theorem callD_locals {f : MlS} {args : List (ExpHOL 64)} {s t : State σ}
    (h : evaluateHOLFiniteState s (callD f args) = (none, t)) : t.locals = s.locals := by
  unfold callD at h
  rw [evaluateHOLFiniteState_eq_evaluate_def] at h; dsimp only at h
  split at h
  · cases h
  · split at h
    · cases h
    · split at h
      · cases h
      · split at h <;> try cases h
        split at h <;> cases h; rfl

private theorem assign_local_step {x : MlS} {e : ExpHOL 64} {s t : State σ} {v : ValueHOL 64}
    (h : evaluateHOLFiniteState s (.assign .local x e) = (none, t)) (he : ev s e = some v) :
    t.locals = (setVarHOLFinite x v s).locals ∧ t.memory = s.memory ∧ t.globals = s.globals ∧
    t.clock = s.clock ∧ t.memaddrs = s.memaddrs ∧ t.be = s.be := by
  rw [evaluateHOLFiniteState_eq_evaluate_def] at h; dsimp only at h
  split at h
  · cases h
  · rename_i v' hv'
    have hv'' : ev s e = some v' := hv'
    rw [he] at hv''; cases hv''
    split at h
    · cases h
      exact ⟨rfl, rfl, rfl, rfl, rfl, rfl⟩
    · cases h

/-- On ANY `Good` execution of `rlp_encode_bytes(D, src, N)` with `D.toNat ≤ 2^60`,
the call costs `≤ N.toNat + 37`, and if it returns `v`, then `v = ofNat k` with
`1 ≤ k`, `N.toNat ≤ k`, and `D.toNat + k ≤ domTop + 128`! -/
theorem rlp_encode_bytes_dom_linear :
    ∀ (D N : BitVec 64), D.toNat ≤ 2 ^ 60 →
    ∀ (vs : List (ValueHOL 64)) (body : ProgHOL 64) (callee : HolFiniteMapExact MlS (ValueHOL 64))
      (rs : ShapeHOL),
      lookupCodeHOLFinite guestCtx.code.lookup (nm "rlp_encode_bytes") vs = some (body, callee, rs) →
      ∀ (s : State σ), InCtx s guestCtx → s.locals = callee →
      vs[0]? = some (.val (.word D)) → vs[2]? = some (.val (.word N)) →
      Good (evaluateHOLFiniteState s body).1 →
      s.clock ≤ (evaluateHOLFiniteState s body).2.clock + (N.toNat + 37) ∧
        (∀ v, (evaluateHOLFiniteState s body).1 = some (.returned v) →
          ∃ k : Nat, v = .val (.word (BitVec.ofNat 64 k)) ∧ 1 ≤ k ∧ N.toNat ≤ k ∧
            D.toNat + k ≤ domTop + 128) := by
  intro D N hD60 vs body callee rs hl s hs hloc hD0 hN0 hg
  have hl' := hl
  rw [guestCtx_code] at hl'
  obtain ⟨rfl, -, A, B, C, rfl, -, -, -, hA, -, hC⟩ :=
    lookupCode_three code_reb (by decide) (by decide) (by decide) hl'
  simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hD0 hN0
  subst hD0; subst hN0
  have hd0 : s.locals.lookup (nm "dst") = some (.val (.word D)) := by rw [hloc]; exact hA
  have hn0 : s.locals.lookup (nm "n") = some (.val (.word N)) := by rw [hloc]; exact hC
  have hdt : domTop = 2 ^ 40 := rfl
  let p1 : ProgHOL 64 :=
    .ite (.cmp .equal (.var .local (nm "n")) (cw 1))
      (.dec (nm "b") .one (.loadByte (.var .local (nm "src")))
        (.ite (.cmp .lower (.var .local (nm "b")) (cw 128))
          (.seq (.storeByte (.var .local (nm "dst")) (.var .local (nm "b"))) (.return (cw 1)))
          .skip))
      .skip
  unfold rebBody at hg ⊢
  revert hg
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq _ _)]
  dsimp only
  cases h1 : evaluateHOLFiniteState s p1 with
  | mk r1 s1 =>
    cases r1 with
    | some rv =>
      dsimp only
      intro hg
      have hc0 : s.clock ≤ s1.clock + 0 := by
        have := (cost_ite (cost_dec (cost_ite (cost_seq (cost_storeByte _ _) (cost_return _)) cost_skip)) cost_skip)
          s hs (by rw [show evaluateHOLFiniteState s _ = (some rv, s1) from h1]; exact hg)
        rw [show evaluateHOLFiniteState s _ = (some rv, s1) from h1] at this; exact this.1
      refine ⟨by omega, fun v hv => ?_⟩
      cases hv
      -- Extract `N = 1` and `v = 1` from the single-byte branch
      dsimp only [p1] at h1
      rw [evaluateHOLFiniteState_eq_evaluate_def] at h1; dsimp only at h1
      split at h1
      swap
      · cases h1
      rename_i wcmp hwcmp
      have hwcmp' : ev s (.cmp .equal (lv (nm "n")) (cw 1)) = some (.val (.word wcmp)) := hwcmp
      rw [ev_cmp (ev_lw hn0) (ev_cw s 1)] at hwcmp'
      simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hwcmp'
      subst hwcmp'
      by_cases hN1 : N = 1#64
      · have hcmp1 : wordCmpHOL .equal N 1#64 = true := by rw [hN1]; decide
        rw [hcmp1] at h1; simp only [ite_true] at h1
        rw [if_neg (by decide : (1 : BitVec 64) ≠ 0)] at h1
        rw [evaluateHOLFiniteState_eq_evaluate_def] at h1; dsimp only at h1
        split at h1
        · cases h1
        split at h1
        swap
        · cases h1
        rw [evaluateHOLFiniteState_eq_evaluate_def] at h1; dsimp only at h1
        split at h1
        swap
        · cases h1
        split at h1
        · rw [evaluateHOLFiniteState_skip] at h1; cases h1
        rw [evaluateHOLFiniteState_eq_evaluate_def] at h1; dsimp only at h1
        cases hst : evaluateHOLFiniteState _ (ProgHOL.storeByte (width := 64) _ _) with
        | mk rs1 ts1 =>
          rw [hst] at h1
          cases rs1 with
          | some rsb =>
            simp only [Option.some.injEq, Prod.mk.injEq] at h1
            rcases h1 with ⟨rfl, _⟩
            rw [evaluateHOLFiniteState_eq_evaluate_def] at hst; dsimp only at hst
            split at hst <;> try (cases hst; done)
            split at hst <;> try (cases hst; done)
            split at hst <;> cases hst
          | none =>
            dsimp only at h1
            rw [evaluateHOLFiniteState_eq_evaluate_def] at h1; dsimp only at h1
            split at h1
            · cases h1
            rename_i vr hvr
            have hvr' : ev ts1 (cw 1) = some vr := hvr
            rw [ev_cw] at hvr'; cases hvr'
            split at h1
            swap
            · cases h1
            cases h1
            rw [evaluateHOLFiniteState_eq_evaluate_def] at hst; dsimp only at hst
            split at hst
            swap
            · cases hst
            rename_i wa hwa
            have hwa' : ev (setVarHOLFinite (nm "b") _ s) (lv (nm "dst")) = some (.val (.word wa)) := hwa
            rw [ev_lv] at hwa'
            simp only [setVarHOLFinite, lookup_update_ne _ _ (by decide : nm "b" ≠ nm "dst")] at hwa'
            rw [hd0] at hwa'; cases hwa'
            split at hst
            swap
            · cases hst
            split at hst
            swap
            · cases hst
            rename_i hmem
            have hDdom : s.memaddrs (panByteAlignHOL D) := MemSafe.Aw.storeByte_dom hmem
            have hDlt : (panByteAlignHOL D).toNat < domTop := domBelow_guestCtx _ (hs.2.1 ▸ hDdom)
            have hDalign : D.toNat < (panByteAlignHOL D).toNat + 8 := by
              unfold panByteAlignHOL
              simp only [show (64 / 8 : Nat).log2 = 3 by decide]
              bv_omega
            exact ⟨1, rfl, le_rfl, by rw [hN1]; decide, by omega⟩
      · have hcmp0 : wordCmpHOL .equal N 1#64 = false := by
          simp only [wordCmpHOL, beq_eq_false_iff_ne]; exact hN1
        rw [hcmp0] at h1; simp only [Bool.false_eq_true, ite_false, ite_true] at h1
        rw [evaluateHOLFiniteState_skip] at h1; cases h1
    | none =>
      dsimp only
      intro hg
      have hs1_ctx : InCtx s1 guestCtx := by
        have := inCtx_eval (X := guestCtx) hs p1; rw [h1] at this; exact this
      have hc0 : s.clock ≤ s1.clock + 0 := by
        have := (cost_ite (cost_dec (cost_ite (cost_seq (cost_storeByte _ _) (cost_return _)) cost_skip)) cost_skip)
          s hs (by rw [show evaluateHOLFiniteState s _ = (none, s1) from h1]; simp [Good])
        rw [show evaluateHOLFiniteState s _ = (none, s1) from h1] at this; exact this.1
      have hd1 : s1.locals.lookup (nm "dst") = some (.val (.word D)) := by
        have hk := keepsB_sound (σ := σ) (nm "dst") p1 (by decide) s (Or.inl (by rw [h1]))
        rw [h1] at hk; exact hk.trans hd0
      have hn1 : s1.locals.lookup (nm "n") = some (.val (.word N)) := by
        have hk := keepsB_sound (σ := σ) (nm "n") p1 (by decide) s (Or.inl (by rw [h1]))
        rw [h1] at hk; exact hk.trans hn0
      -- Step 2: `decCall h = rlp_write_header(dst, 128, n)`
      have hwh_cost : Inv.CostP σ guestCtx (fun t => t.locals.lookup (nm "dst") = some (.val (.word D)) ∧
            t.locals.lookup (nm "n") = some (.val (.word N)))
          (.decCall (nm "h") .one (nm "rlp_write_header") [.var .local (nm "dst"), cw 128, .var .local (nm "n")]
            (.seq (callD (nm "memcpy") [.op .add [.var .local (nm "dst"), .var .local (nm "h")], .var .local (nm "src"), .var .local (nm "n")])
              (.return (.op .add [.var .local (nm "h"), .var .local (nm "n")]))))
          (1 + 20 + ((1 + (N.toNat + 15) + 0) + 0)) := by
        refine Band.costP_decCall (Pre := fun _ _ => True)
          (Inv.calleeCostP_of_calleeCost Bnm.RlpSmall.rlp_write_header_cost)
          (fun _ _ _ _ _ _ => trivial)
          (MemSafe.Aw.footRet_write_headerA (σ := σ) guestCtx_code alignedDom_guestCtx domBelow_guestCtx) ?_
        rintro t _ ⟨hdt', hnt'⟩ vs1 hvs1 _ v1 st1 hwh _ _
        obtain ⟨va, vb, vc, rfl, ea, eb, ec⟩ := evs_three hvs1
        change ev t (lv (nm "dst")) = _ at ea
        change ev t (lv (nm "n")) = _ at ec
        rw [ev_lw hdt'] at ea; rw [ev_cw] at eb; rw [ev_lw hnt'] at ec
        cases ea; cases eb; cases ec
        have hret := (hwh (by simp [Good]) ⟨D, rfl, by omega⟩).2.2 v1 rfl D N rfl rfl
        obtain ⟨hInD, rfl⟩ := hret
        have hhl := MemSafe.Helpers.hdrLen_le N.isLt
        have hhl1 : 1 ≤ hdrLen N.toNat := by unfold hdrLen; split_ifs <;> omega
        have hDh : (D + BitVec.ofNat 64 (hdrLen N.toNat)).toNat ≤ 2 ^ 62 := by
          unfold MemSafe.Aw.InD at hInD
          rw [BitVec.toNat_add, BitVec.toNat_ofNat]
          rw [Nat.mod_eq_of_lt (by omega), Nat.mod_eq_of_lt (by omega)]; omega
        refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
          (Inv.costP_of_cost (cost_return _))
        refine Inv.costP_callD (memcpy_dom_linear (D := D + BitVec.ofNat 64 (hdrLen N.toNat)) (N := N) hDh) ?_
        rintro u _ rfl vs2 hvs2 _
        obtain ⟨v1', v2', v3', rfl, e1', -, e3'⟩ := evs_three hvs2
        have hud : (setVarHOLFinite (nm "h") (.val (.word (BitVec.ofNat 64 (hdrLen N.toNat))))
            { st1 with locals := t.locals }).locals.lookup (nm "dst") = some (.val (.word D)) := by
          rw [lk_set_ne _ _ (by decide)]; exact hdt'
        have huh : (setVarHOLFinite (nm "h") (.val (.word (BitVec.ofNat 64 (hdrLen N.toNat))))
            { st1 with locals := t.locals }).locals.lookup (nm "h") =
            some (.val (.word (BitVec.ofNat 64 (hdrLen N.toNat)))) := lk_set_self _ _ _
        have hun : (setVarHOLFinite (nm "h") (.val (.word (BitVec.ofNat 64 (hdrLen N.toNat))))
            { st1 with locals := t.locals }).locals.lookup (nm "n") = some (.val (.word N)) := by
          rw [lk_set_ne _ _ (by decide)]; exact hnt'
        change ev _ (.op .add [lv (nm "dst"), lv (nm "h")]) = _ at e1'
        change ev _ (lv (nm "n")) = _ at e3'
        rw [ev_add2 (ev_lw hud) (ev_lw huh)] at e1'; cases e1'
        rw [ev_lw hun] at e3'; cases e3'
        exact ⟨rfl, rfl⟩
      have hclk2 := hwh_cost s1 hs1_ctx ⟨hd1, hn1⟩ hg
      unfold callD at hclk2
      refine ⟨by omega, fun v hv => ?_⟩
      -- Extract return value `h + N` and `D + h + N ≤ domTop + 128` via `footRet_write_headerA` + `funSpec_memcpyA`
      rw [evaluateHOLFiniteState_eq_evaluate_def s1 (.decCall ..)] at hv
      dsimp only at hv
      split at hv
      · cases hv
      rename_i vs1 hvs1
      have hvs1' : evs s1 [lv (nm "dst"), cw 128, lv (nm "n")] = some vs1 := hvs1
      rw [evs_cons (ev_lw hd1) (evs_cons (ev_cw s1 128) (evs_cons (ev_lw hn1) evs_nil))] at hvs1'
      cases hvs1'
      rw [hs1_ctx.1] at hv
      split at hv
      · cases hv
      · rename_i bd1 cal1 rs1 hlk1
        split at hv
        · cases hv
        · cases hrw : evaluateHOLFiniteState (callEntryStateHOLFinite s1 cal1) bd1 with
          | mk rw1 tw1 =>
            rw [hrw] at hv
            cases rw1 with
            | none => cases hv
            | some rvw =>
              cases rvw with
              | returned vh =>
                dsimp only at hv
                split at hv
                · rename_i hsh1
                  have hwh_sp := MemSafe.Aw.footRet_write_headerA (σ := σ) guestCtx_code
                    alignedDom_guestCtx domBelow_guestCtx _ bd1 cal1 rs1 hlk1
                    (callEntryStateHOLFinite s1 cal1) hs1_ctx rfl (.returned vh) (by rw [hrw]) (by simp [Good])
                    ⟨D, rfl, by omega⟩
                  obtain ⟨hInD, rfl⟩ := hwh_sp.2.2 vh rfl D N rfl rfl
                  have hhl := MemSafe.Helpers.hdrLen_le N.isLt
                  have hhl1 : 1 ≤ hdrLen N.toNat := by unfold hdrLen; split_ifs <;> omega
                  unfold MemSafe.Aw.InD at hInD
                  have hDh_eq : (D + BitVec.ofNat 64 (hdrLen N.toNat)).toNat = D.toNat + hdrLen N.toNat := by
                    rw [BitVec.toNat_add, BitVec.toNat_ofNat,
                      Nat.mod_eq_of_lt (by omega), Nat.mod_eq_of_lt (by omega)]
                  set u1 := setVarHOLFinite (nm "h") (.val (.word (BitVec.ofNat 64 (hdrLen N.toNat))))
                    { tw1 with locals := s1.locals }
                  have hu1_ctx : InCtx u1 guestCtx := by
                    have := inCtx_eval (X := guestCtx) (s := callEntryStateHOLFinite s1 cal1) hs1_ctx bd1
                    rw [hrw] at this; exact this
                  have hud1 : u1.locals.lookup (nm "dst") = some (.val (.word D)) := by
                    show (setVarHOLFinite _ _ _).locals.lookup _ = _
                    rw [lk_set_ne _ _ (by decide)]; exact hd1
                  have huh1 : u1.locals.lookup (nm "h") = some (.val (.word (BitVec.ofNat 64 (hdrLen N.toNat)))) :=
                    lk_set_self _ _ _
                  have hun1 : u1.locals.lookup (nm "n") = some (.val (.word N)) := by
                    show (setVarHOLFinite _ _ _).locals.lookup _ = _
                    rw [lk_set_ne _ _ (by decide)]; exact hn1
                  rw [evaluateHOLFiniteState_eq_evaluate_def u1 (.seq _ _)] at hv; dsimp only at hv
                  cases hmc : evaluateHOLFiniteState u1 (.call (some (none, none)) (nm "memcpy") _) with
                  | mk rm tm =>
                    rw [hmc] at hv
                    cases rm with
                    | some rv =>
                      dsimp only at hv; cases hv
                      exact absurd (congrArg Prod.fst hmc) callD_ne_returned
                    | none =>
                      dsimp only at hv
                      -- `tm.locals = u1.locals`, and `return h + n` returns `hdrLen N + N`
                      have hmc_eval := hmc
                      rw [evaluateHOLFiniteState_eq_evaluate_def u1 (.call (some (none, none)) (nm "memcpy") _)] at hmc_eval
                      dsimp only at hmc_eval
                      split at hmc_eval
                      · cases hmc_eval
                      · rename_i vs2 hvs2
                        rw [hu1_ctx.1] at hmc_eval
                        split at hmc_eval
                        · cases hmc_eval
                        · rename_i bd2 cal2 rs2 hlk2
                          split at hmc_eval
                          · cases hmc_eval
                          · cases hmc2 : evaluateHOLFiniteState (callEntryStateHOLFinite u1 cal2) bd2 with
                            | mk r2 t2 =>
                              rw [hmc2] at hmc_eval
                              cases r2 with
                              | none => cases hmc_eval
                              | some rv2 =>
                                cases rv2 with
                                | returned vm =>
                                  dsimp only at hmc_eval
                                  split at hmc_eval
                                  · cases hmc_eval
                                    obtain ⟨v1', v2', v3', rfl, e1', -, e3'⟩ := evs_three hvs2
                                    change ev u1 (.op .add [lv (nm "dst"), lv (nm "h")]) = _ at e1'
                                    change ev u1 (lv (nm "n")) = _ at e3'
                                    rw [ev_add2 (ev_lw hud1) (ev_lw huh1)] at e1'; cases e1'
                                    rw [ev_lw hun1] at e3'; cases e3'
                                    have hms := MemSafe.Aw.funSpec_memcpyA (σ := σ) guestCtx_code
                                      alignedDom_guestCtx domBelow_guestCtx _ bd2 cal2 rs2 hlk2
                                      (callEntryStateHOLFinite u1 cal2) hu1_ctx rfl (.returned vm) (by rw [hmc2])
                                      (by simp [Good]) (D + BitVec.ofNat 64 (hdrLen N.toNat)) N rfl rfl (by omega)
                                    rw [evaluateHOLFiniteState_eq_evaluate_def _ (.return _)] at hv
                                    dsimp only at hv
                                    have htm_h : ({ t2 with locals := u1.locals } : State σ).locals.lookup (nm "h") =
                                        some (.val (.word (BitVec.ofNat 64 (hdrLen N.toNat)))) := huh1
                                    have htm_n : ({ t2 with locals := u1.locals } : State σ).locals.lookup (nm "n") =
                                        some (.val (.word N)) := hun1
                                    split at hv
                                    · cases hv
                                    rename_i vret hvret
                                    have hvret' : ev ({ t2 with locals := u1.locals } : State σ)
                                        (.op .add [lv (nm "h"), lv (nm "n")]) = some vret := hvret
                                    rw [ev_add2 (ev_lw htm_h) (ev_lw htm_n)] at hvret'; cases hvret'
                                    split at hv <;> cases hv
                                    have hsum_le : D.toNat + (hdrLen N.toNat + N.toNat) ≤ domTop + 128 := by
                                      rcases hms.2.2 with h0 | hle <;> omega
                                    refine ⟨hdrLen N.toNat + N.toNat, ?_, by omega, by omega, hsum_le⟩
                                    congr 2
                                    apply BitVec.eq_of_toNat_eq
                                    rw [BitVec.toNat_add, BitVec.toNat_ofNat, BitVec.toNat_ofNat,
                                      Nat.mod_eq_of_lt (by omega), Nat.mod_eq_of_lt (by omega),
                                      Nat.mod_eq_of_lt (by omega)]
                                  · cases hmc_eval
                                | _ => cases hmc_eval
                · cases hv
              | _ => cases hv

/-! ## 3. 2-bound cursor-amortized `while` rule -/

private theorem amort_while_cursor_aux {I : State σ → Prop} {c : ExpHOL 64} {body : ProgHOL 64}
    (Φ μ : State σ → Nat) (Bn Ba : Nat)
    (hIclk : ∀ s, I s → I (decClockHOLFinite s))
    (hΦclk : ∀ s, Φ (decClockHOLFinite s) = Φ s)
    (hμclk : ∀ s, μ (decClockHOLFinite s) = μ s)
    (hstep : ∀ s, InCtx s guestCtx → I s → CondTrue s c → Good (evaluateHOLFiniteState s body).1 →
      ((evaluateHOLFiniteState s body).1 = none →
        s.clock + Φ (evaluateHOLFiniteState s body).2 ≤ (evaluateHOLFiniteState s body).2.clock + Φ s + Bn ∧
        I (evaluateHOLFiniteState s body).2 ∧
        μ (evaluateHOLFiniteState s body).2 < μ s) ∧
      ((evaluateHOLFiniteState s body).1 ≠ none →
        (evaluateHOLFiniteState s body).1 ≠ some .continue ∧
        s.clock ≤ (evaluateHOLFiniteState s body).2.clock + Ba)) :
    ∀ k (s : State σ), InCtx s guestCtx → I s → (CondTrue s c → μ s ≤ k) →
      Good (evaluateHOLFiniteState s (.while c body)).1 →
      s.clock ≤ (evaluateHOLFiniteState s (.while c body)).2.clock + Φ s + k * (Bn + 1) + (Ba + 1) := by
  intro k
  induction k with
  | zero =>
    intro s hs hI hμ hg
    revert hg
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.while c body)]
    dsimp only
    split
    · rename_i w hw
      split
      · rename_i hne
        split
        · intro hg; exact absurd rfl hg.1
        · rename_i hclk0
          have hct : CondTrue s c := ⟨w, hw, hne⟩
          have hct_d : CondTrue (decClockHOLFinite s) c := Spec.condTrue_decClock.mpr hct
          have hI_d := hIclk s hI
          have hclk_d : (decClockHOLFinite s).clock + 1 = s.clock := by simp [decClockHOLFinite]; omega
          cases hbd : evaluateHOLFiniteState (decClockHOLFinite s) body with
          | mk r1 s1 =>
            dsimp only
            cases r1 with
            | none =>
              dsimp only; intro hg2
              have hg1 : Good (evaluateHOLFiniteState (decClockHOLFinite s) body).1 := by rw [hbd]; simp [Good]
              have h1 := (hstep (decClockHOLFinite s) hs hI_d hct_d hg1).1 (by rw [hbd])
              rw [hbd] at h1; dsimp only at h1
              have hμ0 := hμ hct
              rw [hμclk] at h1
              omega
            | some r =>
              cases r with
              | «continue» =>
                dsimp only; intro hg2
                have hg1 : Good (evaluateHOLFiniteState (decClockHOLFinite s) body).1 := by rw [hbd]; simp [Good]
                have h2 := (hstep (decClockHOLFinite s) hs hI_d hct_d hg1).2 (by rw [hbd]; simp)
                rw [hbd] at h2; exact absurd rfl h2.1
              | «break» =>
                dsimp only; intro _
                have hg1 : Good (evaluateHOLFiniteState (decClockHOLFinite s) body).1 := by rw [hbd]; simp [Good]
                have h2 := (hstep (decClockHOLFinite s) hs hI_d hct_d hg1).2 (by rw [hbd]; simp)
                rw [hbd] at h2; dsimp only at h2
                omega
              | _ =>
                dsimp only; intro hg1
                have h2 := (hstep (decClockHOLFinite s) hs hI_d hct_d (by rw [hbd]; exact hg1)).2 (by rw [hbd]; simp)
                rw [hbd] at h2; dsimp only at h2
                omega
      · intro _; dsimp only; omega
    · intro hg; exact absurd rfl hg.2
  | succ k ih =>
    intro s hs hI hμ hg
    revert hg
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.while c body)]
    dsimp only
    split
    · rename_i w hw
      split
      · rename_i hne
        split
        · intro hg; exact absurd rfl hg.1
        · rename_i hclk0
          have hct : CondTrue s c := ⟨w, hw, hne⟩
          have hct_d : CondTrue (decClockHOLFinite s) c := Spec.condTrue_decClock.mpr hct
          have hI_d := hIclk s hI
          have hclk_d : (decClockHOLFinite s).clock + 1 = s.clock := by simp [decClockHOLFinite]; omega
          have hΦ_d := hΦclk s
          cases hbd : evaluateHOLFiniteState (decClockHOLFinite s) body with
          | mk r1 s1 =>
            dsimp only
            cases r1 with
            | none =>
              dsimp only; intro hg2
              have hg1 : Good (evaluateHOLFiniteState (decClockHOLFinite s) body).1 := by rw [hbd]; simp [Good]
              have h1 := (hstep (decClockHOLFinite s) hs hI_d hct_d hg1).1 (by rw [hbd])
              rw [hbd] at h1; dsimp only at h1
              have hs1 : InCtx s1 guestCtx := by have := inCtx_eval (X := guestCtx) (s := decClockHOLFinite s) hs body; rwa [hbd] at this
              have hμ0 := hμ hct
              rw [hμclk] at h1
              have h2 := ih s1 hs1 h1.2.1 (fun _ => by omega) hg2
              have hmul : (k + 1) * (Bn + 1) = Bn + 1 + k * (Bn + 1) := by ring
              omega
            | some r =>
              cases r with
              | «continue» =>
                dsimp only; intro hg2
                have hg1 : Good (evaluateHOLFiniteState (decClockHOLFinite s) body).1 := by rw [hbd]; simp [Good]
                have h2 := (hstep (decClockHOLFinite s) hs hI_d hct_d hg1).2 (by rw [hbd]; simp)
                rw [hbd] at h2; exact absurd rfl h2.1
              | «break» =>
                dsimp only; intro _
                have hg1 : Good (evaluateHOLFiniteState (decClockHOLFinite s) body).1 := by rw [hbd]; simp [Good]
                have h2 := (hstep (decClockHOLFinite s) hs hI_d hct_d hg1).2 (by rw [hbd]; simp)
                rw [hbd] at h2; dsimp only at h2
                omega
              | _ =>
                dsimp only; intro hg1
                have h2 := (hstep (decClockHOLFinite s) hs hI_d hct_d (by rw [hbd]; exact hg1)).2 (by rw [hbd]; simp)
                rw [hbd] at h2; dsimp only at h2
                omega
      · intro _; dsimp only; omega
    · intro hg; exact absurd rfl hg.2

theorem amort_while_cursor {I : State σ → Prop} {c : ExpHOL 64} {body : ProgHOL 64}
    (Φ μ : State σ → Nat) (Φmax M Bn Ba : Nat)
    (hIclk : ∀ s, I s → I (decClockHOLFinite s))
    (hΦclk : ∀ s, Φ (decClockHOLFinite s) = Φ s)
    (hμclk : ∀ s, μ (decClockHOLFinite s) = μ s)
    (hΦle : ∀ s, I s → Φ s ≤ Φmax)
    (hμle : ∀ s, I s → CondTrue s c → μ s ≤ M)
    (hstep : ∀ s, InCtx s guestCtx → I s → CondTrue s c → Good (evaluateHOLFiniteState s body).1 →
      ((evaluateHOLFiniteState s body).1 = none →
        s.clock + Φ (evaluateHOLFiniteState s body).2 ≤ (evaluateHOLFiniteState s body).2.clock + Φ s + Bn ∧
        I (evaluateHOLFiniteState s body).2 ∧
        μ (evaluateHOLFiniteState s body).2 < μ s) ∧
      ((evaluateHOLFiniteState s body).1 ≠ none →
        (evaluateHOLFiniteState s body).1 ≠ some .continue ∧
        s.clock ≤ (evaluateHOLFiniteState s body).2.clock + Ba)) :
    Inv.CostP σ guestCtx I (.while c body) (Φmax + M * (Bn + 1) + (Ba + 1)) := by
  intro s hs hI hg
  have h1 := amort_while_cursor_aux Φ μ Bn Ba hIclk hΦclk hμclk hstep M s hs hI (hμle s hI) hg
  have h2 := hΦle s hI
  omega

/-! ## 3b. Tight `ramEnd` upper bound for `memcpy` (`domTopTight = InitE.ramEnd + 64`) -/

def domTopTight : Nat := InitE.ramEnd + 64

private theorem domBelow_ramEnd : ∀ a : BitVec 64, guestCtx.memaddrs a → a.toNat < InitE.ramEnd := by
  intro a ha
  obtain ⟨i, hi, rfl⟩ := (Compiler.Backend.StackRemove.mem_addresses _ _ _).mp ha
  simp only [Compiler.Backend.StackRemove.bytesInWord, BitVec.toNat_add, BitVec.toNat_mul,
    BitVec.toNat_ofNat]
  simp only [InitE.stackStart, InitE.sourceBase, InitE.ramEnd, InitE.ramStart, InitE.ramSize,
    InitE.stackSize, InitE.globalsWords] at hi ⊢
  omega

private theorem domTopTight_small : domTopTight < 2 ^ 62 := by decide

private def BWR (d n i : MlS) (D N : BitVec 64) (t : State σ) : Prop :=
  t.locals.lookup d = some (.val (.word D)) ∧ t.locals.lookup n = some (.val (.word N)) ∧
    ∃ I : BitVec 64, t.locals.lookup i = some (.val (.word I)) ∧ I.toNat ≤ N.toNat ∧
      (I.toNat = 0 ∨ D.toNat + I.toNat ≤ domTopTight)

private theorem hoareG_stOR {d n i : MlS} {D N I : BitVec 64}
    {K c : Nat} {k : SK} {e : ExpHOL 64} (hc : c < K) (hK : K ≤ 64)
    (hD : D.toNat ≤ 2 ^ 62) (he : k = .w → OneWord (σ := σ) e) :
    HoareG σ guestCtx (fun t => BWR d n i D N t ∧ t.locals.lookup i = some (.val (.word I)) ∧
        I.toNat + K ≤ N.toNat ∧ (I.toNat = 0 ∨ D.toNat + I.toNat ≤ domTopTight))
      (stO d i k c e)
      (fun r t => r = none ∧ BWR d n i D N t ∧ t.locals.lookup i = some (.val (.word I)) ∧
        I.toNat + K ≤ N.toNat ∧ D.toNat + I.toNat + c ≤ InitE.ramEnd + 8) := by
  have hs0 := domTopTight_small
  have haddr : ∀ t : State σ, BWR d n i D N t → t.locals.lookup i = some (.val (.word I)) →
      (I.toNat = 0 ∨ D.toNat + I.toNat ≤ domTopTight) →
      ∀ w, ev t (offI d i c) = some (.val (.word w)) → w.toNat = D.toNat + I.toNat + c := by
    intro t hbw hi hb w hw
    rw [ev_offI hbw.1 hi] at hw; cases hw; rw [toNat_add3 (by omega)]
  cases k with
  | w =>
    refine hoareG_store fun t hs ⟨hbw, hi, hK', hb⟩ w v mem ha hv hst => ?_
    obtain ⟨x, hx⟩ := he rfl t v hv
    rw [hx] at hst
    obtain ⟨_, hdom⟩ := store1_mod hst
    have hlt := domBelow_ramEnd w (hs.2.1 ▸ hdom)
    have hw := haddr t hbw hi hb w ha
    exact ⟨rfl, hbw, hi, hK', by omega⟩
  | b =>
    refine hoareG_storeByte fun t hs ⟨hbw, hi, hK', hb⟩ w x mem ha _ hst => ?_
    have hlt := domBelow_ramEnd _ (hs.2.1 ▸ storeByte_dom hst)
    have hba := byteAlign_toNat w
    have hw := haddr t hbw hi hb w ha
    exact ⟨rfl, hbw, hi, hK', by omega⟩

private theorem hoareG_blkR_R {d n i : MlS} {D N I : BitVec 64}
    {K : Nat} (hid : i ≠ d) (hin : i ≠ n) (hK : K ≤ 32) (hD : D.toNat ≤ 2 ^ 62) :
    ∀ {ss : List (SK × Nat × ExpHOL 64)}, BlkOK (σ := σ) K ss →
    HoareG σ guestCtx (fun t => BWR d n i D N t ∧ t.locals.lookup i = some (.val (.word I)) ∧
        I.toNat + K ≤ N.toNat ∧ D.toNat + I.toNat ≤ InitE.ramEnd + 8)
      (blk d i K ss) (fun r t => r = none ∧ BWR d n i D N t)
  | [], _ => by
    refine hoareG_assign fun t _ ⟨hbw, hi, hK', hb⟩ v hv _ => ?_
    rw [ev_add2 (ev_lw hi) (ev_cw _ _)] at hv; cases hv
    have hs0 := domTopTight_small
    obtain ⟨hld, hln, -⟩ := hbw
    have hadd : (I + BitVec.ofNat 64 K).toNat = I.toNat + K := by
      rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (a := K) (by omega),
        Nat.mod_eq_of_lt (by unfold domTopTight at hs0; omega)]
    refine ⟨rfl, (lk_set_ne _ _ hid).trans hld, (lk_set_ne _ _ hin).trans hln,
      _, lk_set_self _ _ _, by rw [hadd]; exact hK', Or.inr (by rw [hadd]; unfold domTopTight; omega)⟩
  | (k, c, e) :: rest, hss => by
    have h0 := hss (k, c, e) (by simp)
    have hrest : BlkOK (σ := σ) K rest := fun x hx => hss x (by simp [hx])
    refine hoareG_seq (R := fun r t => r = none ∧ BWR d n i D N t ∧
        t.locals.lookup i = some (.val (.word I)) ∧ I.toNat + K ≤ N.toNat ∧
        D.toNat + I.toNat ≤ InitE.ramEnd + 8) ?_ (fun _ _ _ hr _ h => absurd h.1 hr) ?_
    · refine hoareG_conseq (hoareG_stOR (n := n) (N := N) (I := I) h0.1 (by omega) hD h0.2) ?_ ?_
      · intro t _ ⟨hbw, hi, hK', hb⟩
        exact ⟨hbw, hi, hK', Or.inr (by unfold domTopTight; omega)⟩
      · intro r t _ _ ⟨hr, hbw, hi, hK', hb⟩
        exact ⟨hr, hbw, hi, hK', by omega⟩
    · exact hoareG_pre (hoareG_blkR_R hid hin hK hD hrest) fun _ _ h => h.2

private theorem hoareG_blk0_R {d n i : MlS} {D N I : BitVec 64}
    {K : Nat} (hid : i ≠ d) (hin : i ≠ n) (hK : K ≤ 32) (hK0 : 0 < K)
    (hD : D.toNat ≤ 2 ^ 62) {k : SK} {e : ExpHOL 64} {rest : List (SK × Nat × ExpHOL 64)}
    (hss : BlkOK (σ := σ) K ((k, 0, e) :: rest)) :
    HoareG σ guestCtx (fun t => BWR d n i D N t ∧ t.locals.lookup i = some (.val (.word I)) ∧
        I.toNat + K ≤ N.toNat ∧ (I.toNat = 0 ∨ D.toNat + I.toNat ≤ domTopTight))
      (blk d i K ((k, 0, e) :: rest)) (fun r t => r = none ∧ BWR d n i D N t) := by
  have h0 := hss (k, 0, e) (by simp)
  have hrest : BlkOK (σ := σ) K rest := fun x hx => hss x (by simp [hx])
  refine hoareG_seq (R := fun r t => r = none ∧ BWR d n i D N t ∧
      t.locals.lookup i = some (.val (.word I)) ∧ I.toNat + K ≤ N.toNat ∧
      D.toNat + I.toNat ≤ InitE.ramEnd + 8) ?_ (fun _ _ _ hr _ h => absurd h.1 hr) ?_
  · exact hoareG_conseq (hoareG_stOR (n := n) (N := N) (I := I) h0.1 (by omega) hD h0.2)
      (fun _ _ h => h) fun r t _ _ ⟨hr, hbw, hi, hK', hb⟩ => ⟨hr, hbw, hi, hK', by omega⟩
  · exact hoareG_pre (hoareG_blkR_R hid hin hK hD hrest) fun _ _ h => h.2

private theorem hoareG_wloopR {d n i : MlS} {D N : BitVec 64}
    {K : Nat} {c : ExpHOL 64} {k : SK} {e : ExpHOL 64}
    {rest ss : List (SK × Nat × ExpHOL 64)} (hss0 : ss = (k, 0, e) :: rest) (hid : i ≠ d)
    (hin : i ≠ n) (hK : K ≤ 32) (hK0 : 0 < K) (hD : D.toNat ≤ 2 ^ 62) (hss : BlkOK (σ := σ) K ss)
    (hg : ∀ t : State σ, BWR d n i D N t → CondTrue t c →
      ∃ I : BitVec 64, t.locals.lookup i = some (.val (.word I)) ∧ I.toNat + K ≤ N.toNat ∧
        (I.toNat = 0 ∨ D.toNat + I.toNat ≤ domTopTight))
    {Q : Option (PanSemResultExact 64) → State σ → Prop}
    (hx : ∀ t : State σ, BWR d n i D N t → ev t c = some (.val (.word 0)) → Q none t) :
    HoareG σ guestCtx (BWR d n i D N) (.while c (blk d i K ss)) Q := by
  subst hss0
  refine hoareG_while (fun t h => h) ?_ (fun t _ h hc => hx t h hc)
  intro t hs ⟨hbw, hc⟩ hgood
  obtain ⟨I, hi, hIK, hb⟩ := hg t hbw hc
  obtain ⟨hr, hbw'⟩ := hoareG_blk0_R (I := I) hid hin hK hK0 hD hss t hs ⟨hbw, hi, hIK, hb⟩ hgood
  rw [hr]
  exact ⟨fun _ => hbw', (fun h => nomatch h), (fun h => nomatch h), (fun r' h => nomatch h)⟩

theorem funSpec_memcpy_ramEnd :
    FunSpec σ guestCtx (nm "memcpy") (fun vs _ r _ => Good (some r) → ∀ D N : BitVec 64,
      argW vs 0 = some D → argW vs 2 = some N → D.toNat ≤ 2 ^ 62 →
      N.toNat = 0 ∨ D.toNat + N.toNat ≤ domTopTight) := by
  have hs0 := domTopTight_small
  intro vs body callee rs hl s0 hs0' hloc r hr hg D N hDa hNa hD
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, Cc, rfl, hA', -, hC', hla, -, hlc⟩ :=
    lookupCode_three code_memcpy (by decide) (by decide) (by decide) hl
  obtain ⟨D', rfl⟩ := val_of_shapeEq_one hA'
  obtain ⟨N', rfl⟩ := val_of_shapeEq_one hC'
  cases hDa; cases hNa
  have hOK : ∀ (k : SK) {K : Nat} (cs : List Nat), (∀ c ∈ cs, c < K) →
      BlkOK (σ := σ) K (cs.map fun c => (k, c, cpE k c)) := by
    intro k K cs hcs x hx
    simp only [List.mem_map] at hx
    obtain ⟨c, hc, rfl⟩ := hx
    refine ⟨hcs c hc, fun hk => ?_⟩
    cases k with
    | w => exact oneWord_load _
    | b => cases hk
  have guardGe : ∀ (K : Nat) (t : State σ), K < 2 ^ 32 → BWR dN nN iN D N t → CondTrue t (geK nN iN K) →
      ∃ I : BitVec 64, t.locals.lookup iN = some (.val (.word I)) ∧ I.toNat + K ≤ N.toNat ∧
        (I.toNat = 0 ∨ D.toNat + I.toNat ≤ domTopTight) := by
    intro K t hK ⟨_, hln, ⟨I, hi, hIN, hb⟩⟩ ⟨w, hw, hw0⟩
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
    rw [ev_lw hln] at hx; cases hx
    rw [ev_add2 (ev_lw hi) (ev_cw _ _)] at hy; cases hy
    refine ⟨I, hi, ?_, hb⟩
    simp only [wordCmpHOL, Bool.not_eq_true', decide_eq_false_iff_not, BitVec.lt_def] at hxy
    rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (a := K) (by omega),
      Nat.mod_eq_of_lt (by omega)] at hxy
    omega
  have loopGe : ∀ (K : Nat) (k : SK) (cs : List Nat), 0 < K → K ≤ 32 → (∀ c ∈ 0 :: cs, c < K) →
      HoareG σ guestCtx (BWR dN nN iN D N)
        (.while (geK nN iN K) (blk dN iN K ((0 :: cs).map fun c => (k, c, cpE k c))))
        (fun r t => r = none ∧ BWR dN nN iN D N t) := fun K k cs h0 h1 hcs =>
    hoareG_wloopR rfl iN_ne_dN iN_ne_nN h1 h0 hD (hOK k _ hcs) (fun t hbw hc =>
      guardGe K t (by omega) hbw hc) fun t h _ => ⟨rfl, h⟩
  have loopLt : HoareG σ guestCtx (BWR dN nN iN D N)
      (.while (ltN iN nN) (blk dN iN 1 (([0] : List Nat).map fun c => (SK.b, c, cpE SK.b c))))
      (fun r _ => (N.toNat = 0 ∨ D.toNat + N.toNat ≤ domTopTight) ∧ r = none) :=
    hoareG_wloopR rfl iN_ne_dN iN_ne_nN (by omega) (by omega) hD (hOK SK.b [0] (by simp))
      (fun t ⟨_, hln, ⟨I, hi, _, hb⟩⟩ ⟨w, hw, hw0⟩ => by
        obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
        rw [ev_lw hi] at hx; cases hx; rw [ev_lw hln] at hy; cases hy
        exact ⟨I, hi, lower_true hxy, hb⟩)
      fun t ⟨_, hln, ⟨I, hi, hIN, hb⟩⟩ hc => by
        rw [show ltN iN nN = ExpHOL.cmp .lower (lv iN) (lv nN) from rfl, ev_cmp (ev_lw hi) (ev_lw hln)] at hc
        simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hc
        have hNI : N.toNat ≤ I.toNat := by
          by_contra hlt
          have : wordCmpHOL .lower I N = true := by simp only [wordCmpHOL, decide_eq_true_eq, BitVec.lt_def]; omega
          rw [this] at hc; simp at hc
        have hEq : I.toNat = N.toNat := by omega
        exact ⟨by rcases hb with h | h <;> [exact Or.inl (by omega); exact Or.inr (by omega)], rfl⟩
  have H : HoareG σ guestCtx (fun t => t = s0) memcpyBody
      (fun _ _ => N.toNat = 0 ∨ D.toNat + N.toNat ≤ domTopTight) := by
    unfold memcpyBody memSkel
    refine hoareG_dec fun s _ hs v hv _ => ?_
    subst s; rw [ev_cw] at hv; cases hv
    refine hoareG_conseq (P := BWR dN nN iN D N)
      (Q := fun _ _ => N.toNat = 0 ∨ D.toNat + N.toNat ≤ domTopTight) ?_ ?_ fun _ _ _ _ h => h
    · refine hoareG_seq (R := fun r t => r = none ∧ BWR dN nN iN D N t) ?_
        (fun _ _ _ hr _ h => absurd h.1 hr) ?_
      · refine hoareG_ite ?_ (hoareG_skip fun t _ h => ⟨rfl, h.1⟩)
        refine hoareG_pre (P := BWR dN nN iN D N) ?_ fun _ _ h => h.1
        exact hoareG_seq (loopGe 32 SK.w [8, 16, 24] (by decide) (by decide) (by simp))
          (fun _ _ _ hr _ h => absurd h.1 hr)
          (hoareG_pre (loopGe 8 SK.w [] (by decide) (by decide) (by simp)) fun _ _ h => h.2)
      · refine hoareG_pre (P := BWR dN nN iN D N) ?_ fun _ _ h => h.2
        refine hoareG_seq (loopGe 8 SK.b [1, 2, 3, 4, 5, 6, 7] (by decide) (by decide) (by simp))
          (fun _ _ _ hr _ h => absurd h.1 hr) ?_
        refine hoareG_seq (R := fun r _ => (N.toNat = 0 ∨ D.toNat + N.toNat ≤ domTopTight) ∧ r = none)
          (hoareG_pre loopLt fun _ _ h => h.2) (fun _ _ _ hr _ h => absurd h.2 hr) ?_
        exact hoareG_return fun _ _ h _ _ => h.1
    · rintro t _ rfl
      exact ⟨(lk_set_ne _ _ iN_ne_dN).trans (hloc ▸ hla), (lk_set_ne _ _ iN_ne_nN).trans (hloc ▸ hlc),
        0, lk_set_self _ _ _, by simp, Or.inl (by simp)⟩
  exact H s0 hs0' rfl (by show Good (evaluateHOLFiniteState s0 memcpyBody).1; rw [hr]; exact hg)

/-! ## 4. Normal-completion helpers for `wrapS`, `codeSec`'s `entryBody`, and `slotBody`'s `entryLoop` -/

/-- Normal completion of `wrapS hl b c k` (just the wrap prefix, before `k`):
tracks the exact advance `B' = B + hl + (C - (B + 9))`, linear cost `≤ (C - (B + 9)) + 40`,
and tight `ramEnd + 64` upper bound whenever payload length `C - (B + 9) > 0`. -/
theorem wrapS_step {hl b c : MlS} {k : ProgHOL 64}
    (hhlb : hl ≠ b) (hhlc : hl ≠ c) (hbc : b ≠ c)
    (hcal : AcceptedBalEncodeCore.CalleeCosts σ guestCtx)
    {s : State σ} {B C : BitVec 64}
    (hs : InCtx s guestCtx)
    (hB : s.locals.lookup b = some (.val (.word B)))
    (hC : s.locals.lookup c = some (.val (.word C)))
    (hB9C : B.toNat + 9 ≤ C.toNat) (hCtop : C.toNat ≤ B0 + 16)
    (hn : (evaluateHOLFiniteState s (MemSafe.BalEnc.wrapS hl b c k)).1 = none) :
    ∃ (HL : BitVec 64) (sk : State σ),
      1 ≤ HL.toNat ∧ HL.toNat ≤ 9 ∧
      s.clock ≤ sk.clock + (C.toNat - (B.toNat + 9) + 40 + AcceptedBalEncodeCore.cL) ∧
      InCtx sk guestCtx ∧
      sk.locals = (setVarHOLFinite b (.val (.word (B + HL + (C - (B + 9#64)))))
        (setVarHOLFinite hl (.val (.word HL)) s)).locals ∧
      (evaluateHOLFiniteState sk k).1 = none ∧
      (evaluateHOLFiniteState s (MemSafe.BalEnc.wrapS hl b c k)).2 =
        { (evaluateHOLFiniteState sk k).2 with
          locals := (evaluateHOLFiniteState sk k).2.locals.resVarEq (hl, s.locals.lookup hl) } ∧
      (B.toNat + 9 < C.toNat → (B + HL + (C - (B + 9#64))).toNat ≤ domTopTight) := by
  have hB0v : B0 = 2 ^ 40 + 128 := rfl
  have hsub_ev : ev s (MemSafe.BalEnc.subE c b) = some (.val (.word (C - (B + 9#64)))) := by
    unfold MemSafe.BalEnc.subE
    exact ev_sub2 (ev_lw hC) (ev_add2 (ev_lw hB) (ev_cw s 9))
  have hsub_nat : (C - (B + 9#64)).toNat = C.toNat - (B.toNat + 9) := by bv_omega
  unfold MemSafe.BalEnc.wrapS at hn ⊢
  revert hn
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.decCall ..)]
  dsimp only
  split
  · intro hn; cases hn
  rename_i vs0 hvs0
  have hvs0' : evs s [MemSafe.BalEnc.subE c b] = some vs0 := hvs0
  rw [evs_cons hsub_ev evs_nil] at hvs0'
  cases hvs0'
  rw [hs.1]
  split
  · intro hn; cases hn
  · rename_i bd1 cal1 rs1 hlk1
    split
    · intro hn; cases hn
    · rename_i hclk0
      cases h1 : evaluateHOLFiniteState (callEntryStateHOLFinite s cal1) bd1 with
      | mk r1 t1 =>
        cases r1 with
        | none => intro hn; cases hn
        | some rv1 =>
          cases rv1 with
          | returned vhl =>
            dsimp only
            split
            · rename_i hsh1
              intro hn
              have hhl_c := hcal.rlp_list_header_len _ bd1 cal1 rs1 hlk1
                (callEntryStateHOLFinite s cal1) hs (by rw [h1]; simp [Good])
              rw [h1] at hhl_c; dsimp only at hhl_c
              have hhl_sp := MemSafe.Aw.footRet_list_header_len (σ := σ) guestCtx_code
                _ bd1 cal1 rs1 hlk1 (callEntryStateHOLFinite s cal1) hs rfl (.returned vhl) (by rw [h1])
                (by simp [Good]) trivial
              have hvhl_eq := hhl_sp.2.2 vhl rfl (C - (B + 9#64)) rfl
              subst hvhl_eq
              set khl : Nat := hdrLen (C - (B + 9#64)).toNat
              have hkh1 : 1 ≤ khl := by unfold khl hdrLen; split_ifs <;> omega
              have hkh9 : khl ≤ 9 := (MemSafe.Helpers.hdrLen_le (C - (B + 9#64)).isLt).2
              set HL : BitVec 64 := BitVec.ofNat 64 khl
              have hHLnat : HL.toNat = khl := by
                show (BitVec.ofNat 64 khl).toNat = khl
                rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]
              set u1 := setVarHOLFinite hl (.val (.word HL)) { t1 with locals := s.locals }
              have hu1_ctx : InCtx u1 guestCtx := by
                have := inCtx_eval (X := guestCtx) (s := callEntryStateHOLFinite s cal1) hs bd1
                rw [h1] at this; exact this
              have hu1_b : u1.locals.lookup b = some (.val (.word B)) := by
                show (setVarHOLFinite _ _ _).locals.lookup _ = _
                rw [lk_set_ne _ _ hhlb]; exact hB
              have hu1_c : u1.locals.lookup c = some (.val (.word C)) := by
                show (setVarHOLFinite _ _ _).locals.lookup _ = _
                rw [lk_set_ne _ _ hhlc]; exact hC
              have hu1_hl : u1.locals.lookup hl = some (.val (.word HL)) := lk_set_self _ _ _
              have hu1_sub : ev u1 (MemSafe.BalEnc.subE c b) = some (.val (.word (C - (B + 9#64)))) := by
                unfold MemSafe.BalEnc.subE
                exact ev_sub2 (ev_lw hu1_c) (ev_add2 (ev_lw hu1_b) (ev_cw u1 9))
              -- Step 2: `memcpy(b + hl, b + 9, subE c b)`
              rw [evaluateHOLFiniteState_eq_evaluate_def u1 (.seq _ _)] at hn ⊢
              dsimp only at hn ⊢
              cases h2 : evaluateHOLFiniteState u1 (callD (nm "memcpy") _) with
              | mk r2 t2 =>
                rw [h2] at hn
                cases r2 with
                | some _ => dsimp only at hn; cases hn
                | none =>
                  dsimp only at hn ⊢
                  have hu1_clk : u1.clock ≤ t2.clock + (1 + ((C - (B + 9#64)).toNat + 15) + 0) := by
                    have hc_mc : Inv.CostP σ guestCtx (fun t => t = u1) (callD (nm "memcpy")
                        [.op .add [lv b, lv hl], .op .add [lv b, cw 9], MemSafe.BalEnc.subE c b])
                        (1 + ((C - (B + 9#64)).toNat + 15) + 0) := by
                      refine Inv.costP_callD (memcpy_dom_linear (D := B + HL) (N := C - (B + 9#64)) (by bv_omega)) ?_
                      rintro t _ rfl vs2 hvs2 _
                      obtain ⟨va, vb, vc, rfl, ea, eb, ec⟩ := evs_three hvs2
                      rw [ev_add2 (ev_lw hu1_b) (ev_lw hu1_hl)] at ea; cases ea
                      rw [hu1_sub] at ec; cases ec
                      exact ⟨rfl, rfl⟩
                    have := hc_mc u1 hu1_ctx rfl (by rw [h2]; simp [Good])
                    rw [h2] at this; exact this
                  have ht2_ctx : InCtx t2 guestCtx := by
                    have := inCtx_eval (X := guestCtx) hu1_ctx
                      (callD (nm "memcpy") [.op .add [lv b, lv hl], .op .add [lv b, cw 9], MemSafe.BalEnc.subE c b])
                    rw [h2] at this; exact this
                  have ht2_loc : t2.locals = u1.locals := callD_locals h2
                  have hmc_ram : B.toNat + 9 < C.toNat → (B + HL + (C - (B + 9#64))).toNat ≤ domTopTight := by
                    intro hlt
                    have hspec : (C - (B + 9#64)).toNat = 0 ∨ (B + HL).toNat + (C - (B + 9#64)).toNat ≤ domTopTight := by
                      have hh := hoare_callD funSpec_memcpy_ramEnd (P := fun t => t = u1)
                        (Q := fun _ _ => (C - (B + 9#64)).toNat = 0 ∨ (B + HL).toNat + (C - (B + 9#64)).toNat ≤ domTopTight)
                        (args := [.op .add [lv b, lv hl], .op .add [lv b, cw 9], MemSafe.BalEnc.subE c b]) ?_
                      · exact hh u1 hu1_ctx rfl (by
                          change Tracked (evaluateHOLFiniteState u1 (callD (nm "memcpy")
                            [.op .add [lv b, lv hl], .op .add [lv b, cw 9], MemSafe.BalEnc.subE c b])).1
                          rw [h2]; trivial)
                      · rintro t _ rfl vs2 hvs2 _ v2 _ hR2 _
                        obtain ⟨va, vb, vc, rfl, ea, eb, ec⟩ := evs_three hvs2
                        rw [ev_add2 (ev_lw hu1_b) (ev_lw hu1_hl)] at ea; cases ea
                        rw [hu1_sub] at ec; cases ec
                        exact hR2 (by simp [Good]) (B + HL) (C - (B + 9#64)) rfl rfl (by bv_omega)
                    rcases hspec with h0 | hle
                    · omega
                    · have hdomS := domTopTight_small
                      rw [BitVec.toNat_add, Nat.mod_eq_of_lt (by omega)]; exact hle
                  -- Step 3: `rlp_encode_list_header(b, subE c b)`
                  rw [evaluateHOLFiniteState_eq_evaluate_def t2 (.seq _ _)] at hn ⊢
                  dsimp only at hn ⊢
                  cases h3 : evaluateHOLFiniteState t2 (callD (nm "rlp_encode_list_header") _) with
                  | mk r3 t3 =>
                    rw [h3] at hn
                    cases r3 with
                    | some _ => dsimp only at hn; cases hn
                    | none =>
                      dsimp only at hn ⊢
                      have ht2_clk : t2.clock ≤ t3.clock + (1 + 21 + 0) := by
                        have := (AcceptedBalEncodeCore.callD_cost (args := [lv b, MemSafe.BalEnc.subE c b])
                          Bnm.RlpSmall.rlp_encode_list_header_cost)
                          t2 ht2_ctx (by rw [show AcceptedBalEncodeCore.callD (nm "rlp_encode_list_header") [lv b, MemSafe.BalEnc.subE c b] = callD (nm "rlp_encode_list_header") [lv b, MemSafe.BalEnc.subE c b] from rfl, h3]; simp [Good])
                        rw [show AcceptedBalEncodeCore.callD (nm "rlp_encode_list_header") [lv b, MemSafe.BalEnc.subE c b] = callD (nm "rlp_encode_list_header") [lv b, MemSafe.BalEnc.subE c b] from rfl, h3] at this
                        exact this.1
                      have ht3_ctx : InCtx t3 guestCtx := by
                        have := inCtx_eval (X := guestCtx) ht2_ctx (callD (nm "rlp_encode_list_header") [lv b, MemSafe.BalEnc.subE c b]); rw [h3] at this; exact this
                      have ht3_loc : t3.locals = u1.locals := (callD_locals h3).trans ht2_loc
                      -- Step 4: `b = b + hl + subE c b`
                      rw [evaluateHOLFiniteState_eq_evaluate_def t3 (.seq _ _)] at hn ⊢
                      dsimp only at hn ⊢
                      cases h4 : evaluateHOLFiniteState t3 (.assign .local b (.op .add [lv b, lv hl, MemSafe.BalEnc.subE c b])) with
                      | mk r4 t4 =>
                        rw [h4] at hn
                        cases r4 with
                        | some _ => dsimp only at hn; cases hn
                        | none =>
                          dsimp only at hn ⊢
                          have ht3_clk : t3.clock ≤ t4.clock + 0 := by
                            have := (cost_assign .local b (.op .add [lv b, lv hl, MemSafe.BalEnc.subE c b]))
                              t3 ht3_ctx (by rw [h4]; simp [Good])
                            rw [h4] at this; exact this.1
                          have ht4_ctx : InCtx t4 guestCtx := by
                            have := inCtx_eval (X := guestCtx) ht3_ctx (.assign .local b (.op .add [lv b, lv hl, MemSafe.BalEnc.subE c b])); rw [h4] at this; exact this
                          have ht4_loc : t4.locals = (setVarHOLFinite b (.val (.word (B + HL + (C - (B + 9#64)))))
                              (setVarHOLFinite hl (.val (.word HL)) s)).locals := by
                            have ht3_b : t3.locals.lookup b = some (.val (.word B)) := by rw [ht3_loc]; exact hu1_b
                            have ht3_hl : t3.locals.lookup hl = some (.val (.word HL)) := by rw [ht3_loc]; exact hu1_hl
                            have ht3_c : t3.locals.lookup c = some (.val (.word C)) := by rw [ht3_loc]; exact hu1_c
                            have ht3_sub : ev t3 (MemSafe.BalEnc.subE c b) = some (.val (.word (C - (B + 9#64)))) := by
                              unfold MemSafe.BalEnc.subE
                              exact ev_sub2 (ev_lw ht3_c) (ev_add2 (ev_lw ht3_b) (ev_cw t3 9))
                            have hstep4 := assign_local_step h4 (ev_add3 (ev_lw ht3_b) (ev_lw ht3_hl) ht3_sub)
                            rw [hstep4.1]
                            simp only [setVarHOLFinite, ht3_loc, u1]
                            congr 4
                            exact (BitVec.add_assoc B HL (C - (B + 9#64))).symm
                          have hclk_ce : (callEntryStateHOLFinite s cal1).clock + 1 = s.clock := by
                            simp [callEntryStateHOLFinite]; omega
                          have hu1_t1 : u1.clock = t1.clock := rfl
                          have hhl_c1 := hhl_c.1
                          rw [hsub_nat] at hu1_clk
                          refine ⟨HL, t4, by omega, by omega, by omega, ht4_ctx, ht4_loc, hn, rfl, hmc_ram⟩
            · intro hn; cases hn
          | _ => intro hn; cases hn

/-- Normal-completion amortized bound for `codeSec`'s `entryBody`:
`s.clock + 2 * (B0 + 9 - Q'.toNat) ≤ t.clock + 2 * (B0 + 9 - Q0.toNat) + 105 + cL`! -/
theorem codeEntryBody_amort {i b lp e c hl : MlS}
    (heb : e ≠ b) (hcb : c ≠ b) (hce : c ≠ e) (hwb : bW ≠ b) (hwc : bW ≠ c) (hwe : bW ≠ e)
    (hhlb : hl ≠ b) (hhlc : hl ≠ c) (hib : i ≠ b)
    (hcal : AcceptedBalEncodeCore.CalleeCosts σ guestCtx)
    {s : State σ} {Q0 : BitVec 64} (hs : InCtx s guestCtx)
    (hQ0 : s.locals.lookup b = some (.val (.word Q0))) (hQ0le : Q0.toNat ≤ B0 + 9)
    (hn : (evaluateHOLFiniteState s (MemSafe.BalEnc.entryBody i b lp e c hl 24 (nm "rlp_encode_bytes")
        [ld1 e 8, ld1 e 16])).1 = none) :
    ∃ Q' : BitVec 64,
      (evaluateHOLFiniteState s (MemSafe.BalEnc.entryBody i b lp e c hl 24 (nm "rlp_encode_bytes")
        [ld1 e 8, ld1 e 16])).2.locals.lookup b = some (.val (.word Q')) ∧
      Q0.toNat + 3 ≤ Q'.toNat ∧ Q'.toNat ≤ B0 + 9 ∧
      s.clock + 2 * (B0 + 9 - Q'.toNat) ≤
        (evaluateHOLFiniteState s (MemSafe.BalEnc.entryBody i b lp e c hl 24 (nm "rlp_encode_bytes")
          [ld1 e 8, ld1 e 16])).2.clock + 2 * (B0 + 9 - Q0.toNat) + (120 + AcceptedBalEncodeCore.cL) := by
  have hB0v : B0 = 2 ^ 40 + 128 := rfl
  have hdt : domTop = 2 ^ 40 := rfl
  unfold MemSafe.BalEnc.entryBody MemSafe.BalEnc.stepW at hn ⊢
  revert hn
  -- dec e
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.dec e ..)]
  dsimp only
  split
  · intro hn; cases hn
  · rename_i ve hve
    split
    · intro hn
      set s1 := setVarHOLFinite e ve s
      have hs1_b : s1.locals.lookup b = some (.val (.word Q0)) := by
        show (setVarHOLFinite _ _ _).locals.lookup _ = _; rw [lk_set_ne _ _ heb]; exact hQ0
      -- dec c = b + 9
      revert hn
      rw [evaluateHOLFiniteState_eq_evaluate_def s1 (.dec c ..)]
      dsimp only
      split
      · intro hn; cases hn
      rename_i vc hvc
      have hvc' : ev s1 (.op .add [lv b, cw 9]) = some vc := hvc
      rw [ev_add2 (ev_lw hs1_b) (ev_cw s1 9)] at hvc'
      cases hvc'
      simp only [shapeEqHOL, shapeOfHOLExact, ite_true]
      intro hn
      set s2 := setVarHOLFinite c (.val (.word (Q0 + 9#64))) s1
      have hs2_b : s2.locals.lookup b = some (.val (.word Q0)) := by
        show (setVarHOLFinite _ _ _).locals.lookup _ = _; rw [lk_set_ne _ _ hcb]; exact hs1_b
      have hs2_c : s2.locals.lookup c = some (.val (.word (Q0 + 9#64))) := lk_set_self _ _ _
      -- step 1: `w = rlp_encode_word(c, lds e)`
      rw [evaluateHOLFiniteState_eq_evaluate_def s2 (.seq _ _)] at hn ⊢; dsimp only at hn ⊢
      cases h1 : evaluateHOLFiniteState s2 (callW (nm "rlp_encode_word") [lv c, .load .one (lv e)]) with
      | mk r1 t1 =>
        rw [h1] at hn
        cases r1 with
        | some _ => dsimp only at hn; cases hn
        | none =>
          dsimp only at hn ⊢
          have ht1_clk : s2.clock ≤ t1.clock + (1 + 20 + 0) := by
            have := (AcceptedBalEncodeCore.callW_cost (args := [lv c, .load .one (lv e)]) Bnm.RlpPutFast.rlp_encode_word_cost)
              s2 hs (by rw [show AcceptedBalEncodeCore.callW (nm "rlp_encode_word") [lv c, .load .one (lv e)] = callW (nm "rlp_encode_word") [lv c, .load .one (lv e)] from rfl, h1]; simp [Good])
            rw [show AcceptedBalEncodeCore.callW (nm "rlp_encode_word") [lv c, .load .one (lv e)] = callW (nm "rlp_encode_word") [lv c, .load .one (lv e)] from rfl, h1] at this; exact this.1
          have ht1_ctx : InCtx t1 guestCtx := by
            have := inCtx_eval (X := guestCtx) (s := s2) hs (callW (nm "rlp_encode_word") [lv c, .load .one (lv e)]); rw [h1] at this; exact this
          have h1_w : ∃ k1 : Nat, 1 ≤ k1 ∧ (Q0 + 9#64).toNat + k1 ≤ domTop + 128 ∧
              t1.locals = (setVarHOLFinite bW (.val (.word (BitVec.ofNat 64 k1))) s2).locals := by
            unfold callW at h1
            rw [evaluateHOLFiniteState_eq_evaluate_def] at h1; dsimp only at h1
            split at h1
            · cases h1
            · rename_i vs1 hvs1
              have hs2_ctx : InCtx s2 guestCtx := hs
              rw [hs2_ctx.1] at h1
              split at h1
              · cases h1
              · rename_i bd1 cal1 rs1 hlk1
                split at h1
                · cases h1
                · cases hr1 : evaluateHOLFiniteState (callEntryStateHOLFinite s2 cal1) bd1 with
                  | mk rr1 tt1 =>
                    rw [hr1] at h1
                    cases rr1 with
                    | none => cases h1
                    | some rv1 =>
                      cases rv1 with
                      | returned vw1 =>
                        dsimp only at h1
                        split at h1
                        · split at h1
                          · cases h1
                            obtain ⟨va, vb, rfl, ea, -⟩ := evs_two hvs1
                            rw [ev_lw hs2_c] at ea; cases ea
                            have hsp := MemSafe.Aw.footRet_encode_wordA (σ := σ) guestCtx_code
                              alignedDom_guestCtx domBelow_guestCtx _ bd1 cal1 rs1 hlk1
                              (callEntryStateHOLFinite s2 cal1) hs rfl (.returned vw1) (by rw [hr1])
                              (by simp [Good]) ⟨Q0 + 9#64, rfl, by bv_omega⟩
                            obtain ⟨-, k1, rfl, hk1, hle1⟩ := hsp.2.2 vw1 rfl (Q0 + 9#64) rfl
                            exact ⟨k1, hk1, hle1, rfl⟩
                          · cases h1
                        · cases h1
                      | _ => cases h1
          obtain ⟨k1, hk1, hle1, ht1_loc⟩ := h1_w
          -- `c = c + w`
          rw [evaluateHOLFiniteState_eq_evaluate_def t1 (.seq _ _)] at hn ⊢; dsimp only at hn ⊢
          cases h2 : evaluateHOLFiniteState t1 (.assign .local c (.op .add [lv c, lv bW])) with
          | mk r2 t2 =>
            rw [h2] at hn
            cases r2 with
            | some _ => dsimp only at hn; cases hn
            | none =>
              dsimp only at hn ⊢
              have ht2_clk : t1.clock ≤ t2.clock + 0 := by
                have := (cost_assign .local c (.op .add [lv c, lv bW])) t1 ht1_ctx (by rw [h2]; simp [Good])
                rw [h2] at this; exact this.1
              have ht2_ctx : InCtx t2 guestCtx := by
                have := inCtx_eval (X := guestCtx) ht1_ctx (.assign .local c (.op .add [lv c, lv bW])); rw [h2] at this; exact this
              have ht2_loc : t2.locals.lookup b = some (.val (.word Q0)) ∧
                  t2.locals.lookup c = some (.val (.word (Q0 + 9#64 + BitVec.ofNat 64 k1))) := by
                have htc : t1.locals.lookup c = some (.val (.word (Q0 + 9#64))) := by
                  rw [ht1_loc]; show (setVarHOLFinite _ _ _).locals.lookup _ = _
                  rw [lk_set_ne _ _ hwc]; exact hs2_c
                have htw : t1.locals.lookup bW = some (.val (.word (BitVec.ofNat 64 k1))) := by
                  rw [ht1_loc]; exact lk_set_self _ _ _
                have hstep2 := assign_local_step h2 (ev_add2 (ev_lw htc) (ev_lw htw))
                rw [hstep2.1]
                refine ⟨?_, lk_set_self _ _ _⟩
                show (setVarHOLFinite _ _ _).locals.lookup _ = _
                rw [lk_set_ne _ _ hcb, ht1_loc]
                show (setVarHOLFinite _ _ _).locals.lookup _ = _
                rw [lk_set_ne _ _ hwb]; exact hs2_b
              -- step 2: `w = rlp_encode_bytes(c, ld1 e 8, ld1 e 16)`
              rw [evaluateHOLFiniteState_eq_evaluate_def t2 (.seq _ _)] at hn ⊢; dsimp only at hn ⊢
              cases h3 : evaluateHOLFiniteState t2 (callW (nm "rlp_encode_bytes") [lv c, ld1 e 8, ld1 e 16]) with
              | mk r3 t3 =>
                rw [h3] at hn
                cases r3 with
                | some _ => dsimp only at hn; cases hn
                | none =>
                  dsimp only at hn ⊢
                  have ht3_ctx : InCtx t3 guestCtx := by
                    have := inCtx_eval (X := guestCtx) ht2_ctx (callW (nm "rlp_encode_bytes") [lv c, ld1 e 8, ld1 e 16]); rw [h3] at this; exact this
                  have h3_w : ∃ k2 : Nat, 1 ≤ k2 ∧ (Q0 + 9#64 + BitVec.ofNat 64 k1).toNat + k2 ≤ domTop + 128 ∧
                      t2.clock ≤ t3.clock + (1 + (k2 + 37)) ∧
                      t3.locals = (setVarHOLFinite bW (.val (.word (BitVec.ofNat 64 k2))) t2).locals := by
                    unfold callW at h3
                    rw [evaluateHOLFiniteState_eq_evaluate_def] at h3; dsimp only at h3
                    split at h3
                    · cases h3
                    · rename_i vs3 hvs3
                      rw [ht2_ctx.1] at h3
                      split at h3
                      · cases h3
                      · rename_i bd3 cal3 rs3 hlk3
                        split at h3
                        · cases h3
                        · rename_i hclk3
                          cases hr3 : evaluateHOLFiniteState (callEntryStateHOLFinite t2 cal3) bd3 with
                          | mk rr3 tt3 =>
                            rw [hr3] at h3
                            cases rr3 with
                            | none => cases h3
                            | some rv3 =>
                              cases rv3 with
                              | returned vw3 =>
                                dsimp only at h3
                                split at h3
                                · split at h3
                                  · cases h3
                                    obtain ⟨va, vb, vc, rfl, ea, -, ec⟩ := evs_three hvs3
                                    rw [ev_lw ht2_loc.2] at ea; cases ea
                                    obtain ⟨_, _, _, rfl⟩ := Struct.ev_load1_inv ec
                                    set N3 := MemSafe.rd t2.memory _
                                    have hC1le : (Q0 + 9#64 + BitVec.ofNat 64 k1).toNat ≤ 2 ^ 60 := by
                                      rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega),
                                        Nat.mod_eq_of_lt (by omega)]; omega
                                    have hreb := rlp_encode_bytes_dom_linear (Q0 + 9#64 + BitVec.ofNat 64 k1) N3
                                      hC1le _ bd3 cal3 rs3 hlk3 (callEntryStateHOLFinite t2 cal3) ht2_ctx rfl
                                      rfl rfl (by rw [hr3]; simp [Good])
                                    rw [hr3] at hreb; dsimp only at hreb
                                    obtain ⟨k2, rfl, hk2, hNle, hle2⟩ := hreb.2 vw3 rfl
                                    have hce3 : (callEntryStateHOLFinite t2 cal3).clock + 1 = t2.clock := by
                                      simp [callEntryStateHOLFinite]; omega
                                    have hclk_tt3 : (setKvarHOLFinite VarKind.local wN
                                        (ValueHOL.val (HolWordLab.word (BitVec.ofNat 64 k2)))
                                        { tt3 with locals := t2.locals }).clock = tt3.clock := rfl
                                    exact ⟨k2, hk2, hle2, by omega, rfl⟩
                                  · cases h3
                                · cases h3
                              | _ => cases h3
                  obtain ⟨k2, hk2, hle2, ht3_clk, ht3_loc⟩ := h3_w
                  -- `c = c + w`
                  rw [evaluateHOLFiniteState_eq_evaluate_def t3 (.seq _ _)] at hn ⊢; dsimp only at hn ⊢
                  cases h4 : evaluateHOLFiniteState t3 (.assign .local c (.op .add [lv c, lv bW])) with
                  | mk r4 t4 =>
                    rw [h4] at hn
                    cases r4 with
                    | some _ => dsimp only at hn; cases hn
                    | none =>
                      dsimp only at hn ⊢
                      have ht4_clk : t3.clock ≤ t4.clock + 0 := by
                        have := (cost_assign .local c (.op .add [lv c, lv bW])) t3 ht3_ctx (by rw [h4]; simp [Good])
                        rw [h4] at this; exact this.1
                      have ht4_ctx : InCtx t4 guestCtx := by
                        have := inCtx_eval (X := guestCtx) ht3_ctx (.assign .local c (.op .add [lv c, lv bW])); rw [h4] at this; exact this
                      set C2 : BitVec 64 := Q0 + 9#64 + BitVec.ofNat 64 k1 + BitVec.ofNat 64 k2
                      have ht4_loc : t4.locals.lookup b = some (.val (.word Q0)) ∧
                          t4.locals.lookup c = some (.val (.word C2)) := by
                        have htc : t3.locals.lookup c = some (.val (.word (Q0 + 9#64 + BitVec.ofNat 64 k1))) := by
                          rw [ht3_loc]; show (setVarHOLFinite _ _ _).locals.lookup _ = _
                          rw [lk_set_ne _ _ hwc]; exact ht2_loc.2
                        have htw : t3.locals.lookup bW = some (.val (.word (BitVec.ofNat 64 k2))) := by
                          rw [ht3_loc]; exact lk_set_self _ _ _
                        have hstep4 := assign_local_step h4 (ev_add2 (ev_lw htc) (ev_lw htw))
                        rw [hstep4.1]
                        refine ⟨?_, lk_set_self _ _ _⟩
                        show (setVarHOLFinite _ _ _).locals.lookup _ = _
                        rw [lk_set_ne _ _ hcb, ht3_loc]
                        show (setVarHOLFinite _ _ _).locals.lookup _ = _
                        rw [lk_set_ne _ _ hwb]; exact ht2_loc.1
                      have hQ9 : (Q0 + 9#64).toNat = Q0.toNat + 9 := by bv_omega
                      have hC1 : (Q0 + 9#64 + BitVec.ofNat 64 k1).toNat = Q0.toNat + 9 + k1 := by
                        rw [BitVec.toNat_add, BitVec.toNat_ofNat, hQ9,
                          Nat.mod_eq_of_lt (by omega), Nat.mod_eq_of_lt (by omega)]
                      have hC2 : C2.toNat = Q0.toNat + 9 + k1 + k2 := by
                        show (Q0 + 9#64 + BitVec.ofNat 64 k1 + BitVec.ofNat 64 k2).toNat = _
                        rw [BitVec.toNat_add, BitVec.toNat_ofNat, hC1,
                          Nat.mod_eq_of_lt (by omega), Nat.mod_eq_of_lt (by omega)]
                      -- `wrapS hl b c (i = i + 1)`
                      obtain ⟨HL, sk, hHL1, hHL9, hsk_clk, hsk_ctx, hsk_loc, hsk_n, hsk_eq, _⟩ :=
                        wrapS_step hhlb hhlc hcb.symm hcal ht4_ctx ht4_loc.1 ht4_loc.2 (by omega) (by omega) hn
                      have hinc_clk : sk.clock ≤ (evaluateHOLFiniteState sk (.assign .local i (.op .add [lv i, cw 1]))).2.clock + 0 := by
                        exact ((cost_assign .local i (.op .add [lv i, cw 1])) sk hsk_ctx (by rw [hsk_n]; simp [Good])).1
                      set Q' : BitVec 64 := Q0 + HL + (C2 - (Q0 + 9#64))
                      have hQ'nat : Q'.toNat = Q0.toNat + HL.toNat + k1 + k2 := by
                        have hsub : (C2 - (Q0 + 9#64)).toNat = k1 + k2 := by bv_omega
                        show (Q0 + HL + (C2 - (Q0 + 9#64))).toNat = _
                        bv_omega
                      have hsk_b : sk.locals.lookup b = some (.val (.word Q')) := by
                        rw [hsk_loc]; exact lk_set_self _ _ _
                      have hinc_b : (evaluateHOLFiniteState sk (.assign .local i (.op .add [lv i, cw 1]))).2.locals.lookup b =
                          some (.val (.word Q')) := by
                        have hk := keepsB_sound (σ := σ) b (.assign .local i (.op .add [lv i, cw 1]))
                          (by simp [keepsB, hib]) sk (Or.inl hsk_n)
                        exact hk.trans hsk_b
                      rw [hsk_eq]
                      refine ⟨Q', ?_, by omega, by omega, ?_⟩
                      · dsimp only
                        rw [lookup_resVarEq_ne _ _ heb, lookup_resVarEq_ne _ _ hcb, lookup_resVarEq_ne _ _ hhlb]
                        exact hinc_b
                      · dsimp only
                        have : s2.clock = s.clock := rfl
                        omega
    · intro hn; cases hn

/-- Every completed iteration of `entryBody` with `rlp_put_u256` advances cursor `b` by at least `3`
and keeps `b ≤ B0 + 9`! -/
theorem slotEntryBody_advance {a : AwE σ} (hK : AwOK a) (hc : CsE a)
    {i b lp e c hl : MlS} {E : Nat}
    (heb : e ≠ b) (hcb : c ≠ b) (hce : c ≠ e) (hwb : bW ≠ b) (hwc : bW ≠ c)
    (hhlb : hl ≠ b) (hhlc : hl ≠ c) (hib : i ≠ b)
    (hcal : AcceptedBalEncodeCore.CalleeCosts σ guestCtx)
    {s : State σ} {Q0 : BitVec 64} (hs : InCtx s guestCtx)
    (hAw : AwInv a s) (hQ0 : s.locals.lookup b = some (.val (.word Q0)))
    (hQ0lo : a.h0 ≤ Q0.toNat) (hQ0hi : Q0.toNat ≤ B0 + 9)
    (hn : (evaluateHOLFiniteState s (MemSafe.BalEnc.entryBody i b lp e c hl E (nm "rlp_put_u256")
        [ld4 e 8])).1 = none) :
    ∃ Q' : BitVec 64,
      (evaluateHOLFiniteState s (MemSafe.BalEnc.entryBody i b lp e c hl E (nm "rlp_put_u256")
        [ld4 e 8])).2.locals.lookup b = some (.val (.word Q')) ∧
      Q0.toNat + 3 ≤ Q'.toNat ∧ Q'.toNat ≤ B0 + 9 := by
  have hB0v : B0 = 2 ^ 40 + 128 := rfl
  have hdt : domTop = 2 ^ 40 := rfl
  have hwP : WriterOK a guestCtx (nm "rlp_put_u256") := writerOK_put hK (by rw [hc.C, hc.H]; exact put_cs)
  obtain ⟨RetP, hAspP, hRetP⟩ := hwP
  unfold MemSafe.BalEnc.entryBody MemSafe.BalEnc.stepW at hn ⊢
  revert hn
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.dec e ..)]
  dsimp only
  split
  · intro hn; cases hn
  · rename_i ve hve
    split
    · intro hn
      set s1 := setVarHOLFinite e ve s
      have hs1_b : s1.locals.lookup b = some (.val (.word Q0)) := by
        show (setVarHOLFinite _ _ _).locals.lookup _ = _; rw [lk_set_ne _ _ heb]; exact hQ0
      revert hn
      rw [evaluateHOLFiniteState_eq_evaluate_def s1 (.dec c ..)]
      dsimp only
      split
      · intro hn; cases hn
      rename_i vc hvc
      have hvc' : ev s1 (.op .add [lv b, cw 9]) = some vc := hvc
      rw [ev_add2 (ev_lw hs1_b) (ev_cw s1 9)] at hvc'
      cases hvc'
      simp only [shapeEqHOL, shapeOfHOLExact, ite_true]
      intro hn
      set s2 := setVarHOLFinite c (.val (.word (Q0 + 9#64))) s1
      have hs2_b : s2.locals.lookup b = some (.val (.word Q0)) := by
        show (setVarHOLFinite _ _ _).locals.lookup _ = _; rw [lk_set_ne _ _ hcb]; exact hs1_b
      have hs2_c : s2.locals.lookup c = some (.val (.word (Q0 + 9#64))) := lk_set_self _ _ _
      have hs2_aw : AwInv a s2 := awInv_same hK hAw rfl rfl rfl rfl
      -- step 1: `w = rlp_encode_word(c, lds e)`
      rw [evaluateHOLFiniteState_eq_evaluate_def s2 (.seq _ _)] at hn ⊢; dsimp only at hn ⊢
      cases h1 : evaluateHOLFiniteState s2 (callW (nm "rlp_encode_word") [lv c, .load .one (lv e)]) with
      | mk r1 t1 =>
        rw [h1] at hn
        cases r1 with
        | some _ => dsimp only at hn; cases hn
        | none =>
          dsimp only at hn ⊢
          have ht1_ctx : InCtx t1 guestCtx := by
            have := inCtx_eval (X := guestCtx) (s := s2) hs (callW (nm "rlp_encode_word") [lv c, .load .one (lv e)]); rw [h1] at this; exact this
          have h1_w : ∃ k1 : Nat, 1 ≤ k1 ∧ (Q0 + 9#64).toNat + k1 ≤ domTop + 128 ∧
              AwInv a t1 ∧
              t1.locals = (setVarHOLFinite bW (.val (.word (BitVec.ofNat 64 k1))) s2).locals := by
            unfold callW at h1
            rw [evaluateHOLFiniteState_eq_evaluate_def] at h1; dsimp only at h1
            split at h1
            · cases h1
            · rename_i vs1 hvs1
              have hs2_ctx : InCtx s2 guestCtx := hs
              rw [hs2_ctx.1] at h1
              split at h1
              · cases h1
              · rename_i bd1 cal1 rs1 hlk1
                split at h1
                · cases h1
                · cases hr1 : evaluateHOLFiniteState (callEntryStateHOLFinite s2 cal1) bd1 with
                  | mk rr1 tt1 =>
                    rw [hr1] at h1
                    cases rr1 with
                    | none => cases h1
                    | some rv1 =>
                      cases rv1 with
                      | returned vw1 =>
                        dsimp only at h1
                        split at h1
                        · split at h1
                          · cases h1
                            obtain ⟨va, vb, rfl, ea, -⟩ := evs_two hvs1
                            rw [ev_lw hs2_c] at ea; cases ea
                            have hsp := MemSafe.Aw.footRet_encode_wordA (σ := σ) guestCtx_code
                              alignedDom_guestCtx domBelow_guestCtx _ bd1 cal1 rs1 hlk1
                              (callEntryStateHOLFinite s2 cal1) hs rfl (.returned vw1) (by rw [hr1])
                              (by simp [Good]) ⟨Q0 + 9#64, rfl, by bv_omega⟩
                            obtain ⟨-, k1, rfl, hk1, hle1⟩ := hsp.2.2 vw1 rfl (Q0 + 9#64) rfl
                            have haw1 := (asp_writer hK (footRet_encode_wordA guestCtx_code alignedDom_guestCtx domBelow_guestCtx)
                              _ bd1 cal1 rs1 hlk1 (callEntryStateHOLFinite s2 cal1) hs rfl (.returned _) (by rw [hr1])
                              (awInv_entry hK hs2_aw cal1) ⟨Q0 + 9#64, rfl, by bv_omega, by bv_omega⟩ _ rfl).1
                            rw [hr1] at haw1; dsimp only at haw1
                            exact ⟨k1, hk1, hle1, awInv_same hK haw1 rfl rfl rfl rfl, rfl⟩
                          · cases h1
                        · cases h1
                      | _ => cases h1
          obtain ⟨k1, hk1, hle1, ht1_aw, ht1_loc⟩ := h1_w
          -- `c = c + w`
          rw [evaluateHOLFiniteState_eq_evaluate_def t1 (.seq _ _)] at hn ⊢; dsimp only at hn ⊢
          cases h2 : evaluateHOLFiniteState t1 (.assign .local c (.op .add [lv c, lv bW])) with
          | mk r2 t2 =>
            rw [h2] at hn
            cases r2 with
            | some _ => dsimp only at hn; cases hn
            | none =>
              dsimp only at hn ⊢
              have ht2_ctx : InCtx t2 guestCtx := by
                have := inCtx_eval (X := guestCtx) ht1_ctx (.assign .local c (.op .add [lv c, lv bW])); rw [h2] at this; exact this
              have htc : t1.locals.lookup c = some (.val (.word (Q0 + 9#64))) := by
                rw [ht1_loc]; show (setVarHOLFinite _ _ _).locals.lookup _ = _
                rw [lk_set_ne _ _ hwc]; exact hs2_c
              have htw : t1.locals.lookup bW = some (.val (.word (BitVec.ofNat 64 k1))) := by
                rw [ht1_loc]; exact lk_set_self _ _ _
              have hstep2 := assign_local_step h2 (ev_add2 (ev_lw htc) (ev_lw htw))
              have ht2_aw : AwInv a t2 :=
                awInv_same hK ht1_aw hstep2.2.1 hstep2.2.2.1 hstep2.2.2.2.2.1 hstep2.2.2.2.2.2
              have ht2_loc : t2.locals.lookup b = some (.val (.word Q0)) ∧
                  t2.locals.lookup c = some (.val (.word (Q0 + 9#64 + BitVec.ofNat 64 k1))) := by
                rw [hstep2.1]
                refine ⟨?_, lk_set_self _ _ _⟩
                show (setVarHOLFinite _ _ _).locals.lookup _ = _
                rw [lk_set_ne _ _ hcb, ht1_loc]
                show (setVarHOLFinite _ _ _).locals.lookup _ = _
                rw [lk_set_ne _ _ hwb]; exact hs2_b
              -- step 2: `w = rlp_put_u256(c, ld4 e 8)`
              rw [evaluateHOLFiniteState_eq_evaluate_def t2 (.seq _ _)] at hn ⊢; dsimp only at hn ⊢
              cases h3 : evaluateHOLFiniteState t2 (callW (nm "rlp_put_u256") [lv c, ld4 e 8]) with
              | mk r3 t3 =>
                rw [h3] at hn
                cases r3 with
                | some _ => dsimp only at hn; cases hn
                | none =>
                  dsimp only at hn ⊢
                  have ht3_ctx : InCtx t3 guestCtx := by
                    have := inCtx_eval (X := guestCtx) ht2_ctx (callW (nm "rlp_put_u256") [lv c, ld4 e 8]); rw [h3] at this; exact this
                  have hQ9 : (Q0 + 9#64).toNat = Q0.toNat + 9 := by bv_omega
                  have hC1 : (Q0 + 9#64 + BitVec.ofNat 64 k1).toNat = Q0.toNat + 9 + k1 := by
                    rw [BitVec.toNat_add, BitVec.toNat_ofNat, hQ9,
                      Nat.mod_eq_of_lt (by omega), Nat.mod_eq_of_lt (by omega)]
                  have h3_w : ∃ k2 : Nat, 1 ≤ k2 ∧ (Q0 + 9#64 + BitVec.ofNat 64 k1).toNat + k2 ≤ B0 ∧
                      t3.locals = (setVarHOLFinite bW (.val (.word (BitVec.ofNat 64 k2))) t2).locals := by
                    unfold callW at h3
                    rw [evaluateHOLFiniteState_eq_evaluate_def] at h3; dsimp only at h3
                    split at h3
                    · cases h3
                    · rename_i vs3 hvs3
                      rw [ht2_ctx.1] at h3
                      split at h3
                      · cases h3
                      · rename_i bd3 cal3 rs3 hlk3
                        split at h3
                        · cases h3
                        · cases hr3 : evaluateHOLFiniteState (callEntryStateHOLFinite t2 cal3) bd3 with
                          | mk rr3 tt3 =>
                            rw [hr3] at h3
                            cases rr3 with
                            | none => cases h3
                            | some rv3 =>
                              cases rv3 with
                              | returned vw3 =>
                                dsimp only at h3
                                split at h3
                                · split at h3
                                  · cases h3
                                    obtain ⟨va, vb, rfl, ea, -⟩ := evs_two hvs3
                                    rw [ev_lw ht2_loc.2] at ea; cases ea
                                    have hsp := hAspP _ bd3 cal3 rs3 hlk3 (callEntryStateHOLFinite t2 cal3)
                                      ht2_ctx rfl (.returned vw3) (by rw [hr3])
                                      (awInv_entry hK ht2_aw cal3)
                                      ⟨Q0 + 9#64 + BitVec.ofNat 64 k1, rfl, by omega, by omega⟩ vw3 rfl
                                    obtain ⟨k2, rfl, hk2, hle2, -⟩ := hRetP _ vw3 hsp.2 _ rfl
                                    exact ⟨k2, hk2, hle2, rfl⟩
                                  · cases h3
                                · cases h3
                              | _ => cases h3
                  obtain ⟨k2, hk2, hle2, ht3_loc⟩ := h3_w
                  -- `c = c + w`
                  rw [evaluateHOLFiniteState_eq_evaluate_def t3 (.seq _ _)] at hn ⊢; dsimp only at hn ⊢
                  cases h4 : evaluateHOLFiniteState t3 (.assign .local c (.op .add [lv c, lv bW])) with
                  | mk r4 t4 =>
                    rw [h4] at hn
                    cases r4 with
                    | some _ => dsimp only at hn; cases hn
                    | none =>
                      dsimp only at hn ⊢
                      have ht4_ctx : InCtx t4 guestCtx := by
                        have := inCtx_eval (X := guestCtx) ht3_ctx (.assign .local c (.op .add [lv c, lv bW])); rw [h4] at this; exact this
                      set C2 : BitVec 64 := Q0 + 9#64 + BitVec.ofNat 64 k1 + BitVec.ofNat 64 k2
                      have ht4_loc : t4.locals.lookup b = some (.val (.word Q0)) ∧
                          t4.locals.lookup c = some (.val (.word C2)) := by
                        have htc : t3.locals.lookup c = some (.val (.word (Q0 + 9#64 + BitVec.ofNat 64 k1))) := by
                          rw [ht3_loc]; show (setVarHOLFinite _ _ _).locals.lookup _ = _
                          rw [lk_set_ne _ _ hwc]; exact ht2_loc.2
                        have htw : t3.locals.lookup bW = some (.val (.word (BitVec.ofNat 64 k2))) := by
                          rw [ht3_loc]; exact lk_set_self _ _ _
                        have hstep4 := assign_local_step h4 (ev_add2 (ev_lw htc) (ev_lw htw))
                        rw [hstep4.1]
                        refine ⟨?_, lk_set_self _ _ _⟩
                        show (setVarHOLFinite _ _ _).locals.lookup _ = _
                        rw [lk_set_ne _ _ hcb, ht3_loc]
                        show (setVarHOLFinite _ _ _).locals.lookup _ = _
                        rw [lk_set_ne _ _ hwb]; exact ht2_loc.1
                      have hC2 : C2.toNat = Q0.toNat + 9 + k1 + k2 := by
                        show (Q0 + 9#64 + BitVec.ofNat 64 k1 + BitVec.ofNat 64 k2).toNat = _
                        rw [BitVec.toNat_add, BitVec.toNat_ofNat, hC1,
                          Nat.mod_eq_of_lt (by omega), Nat.mod_eq_of_lt (by omega)]
                      obtain ⟨HL, sk, hHL1, hHL9, -, hsk_ctx, hsk_loc, hsk_n, hsk_eq, _⟩ :=
                        wrapS_step hhlb hhlc hcb.symm hcal ht4_ctx ht4_loc.1 ht4_loc.2 (by omega) (by omega) hn
                      set Q' : BitVec 64 := Q0 + HL + (C2 - (Q0 + 9#64))
                      have hQ'nat : Q'.toNat = Q0.toNat + HL.toNat + k1 + k2 := by
                        have hsub : (C2 - (Q0 + 9#64)).toNat = k1 + k2 := by bv_omega
                        show (Q0 + HL + (C2 - (Q0 + 9#64))).toNat = _
                        bv_omega
                      have hsk_b : sk.locals.lookup b = some (.val (.word Q')) := by
                        rw [hsk_loc]; exact lk_set_self _ _ _
                      have hinc_b : (evaluateHOLFiniteState sk (.assign .local i (.op .add [lv i, cw 1]))).2.locals.lookup b =
                          some (.val (.word Q')) := by
                        have hk := keepsB_sound (σ := σ) b (.assign .local i (.op .add [lv i, cw 1]))
                          (by simp [keepsB, hib]) sk (Or.inl hsk_n)
                        exact hk.trans hsk_b
                      rw [hsk_eq]
                      refine ⟨Q', ?_, by omega, by omega⟩
                      dsimp only
                      rw [lookup_resVarEq_ne _ _ heb, lookup_resVarEq_ne _ _ hcb, lookup_resVarEq_ne _ _ hhlb]
                      exact hinc_b
    · intro hn; cases hn

private theorem slotEntryBody_hoare {a : AwE σ} (hK : AwOK a) (hc : CsE a)
    {i b lp e c hl : MlS} {E : Nat}
    (heb : e ≠ b) (hei : e ≠ i) (hcb : c ≠ b) (hci : c ≠ i) (hwb : bW ≠ b) (hwi : bW ≠ i)
    (hwc : bW ≠ c) (hhlb : hl ≠ b) (hhli : hl ≠ i) (hhlc : hl ≠ c) (hib : i ≠ b)
    {s : State σ} {Q0 I : BitVec 64} (hs : InCtx s guestCtx)
    (hAw : AwInv a s) (hQ0 : s.locals.lookup b = some (.val (.word Q0)))
    (hI : s.locals.lookup i = some (.val (.word I)))
    (hQ0lo : a.h0 ≤ Q0.toNat) (hQ0hi : Q0.toNat ≤ B0 + 9)
    (hg : Good (evaluateHOLFiniteState s (MemSafe.BalEnc.entryBody i b lp e c hl E (nm "rlp_put_u256")
        [ld4 e 8])).1) :
    NB (evaluateHOLFiniteState s (MemSafe.BalEnc.entryBody i b lp e c hl E (nm "rlp_put_u256") [ld4 e 8])).1 ∧
    ((evaluateHOLFiniteState s (MemSafe.BalEnc.entryBody i b lp e c hl E (nm "rlp_put_u256") [ld4 e 8])).1 = none →
      AwInv a (evaluateHOLFiniteState s (MemSafe.BalEnc.entryBody i b lp e c hl E (nm "rlp_put_u256") [ld4 e 8])).2) := by
  have hB0v : B0 = 2 ^ 40 + 128 := rfl
  have hC := SourceCost.guestCtx_code
  have hA := alignedDom_guestCtx
  have hT := domBelow_guestCtx
  have hwW : WriterOK a guestCtx (nm "rlp_encode_word") := writerOK_word hK hC hA hT
  have hwP : WriterOK a guestCtx (nm "rlp_put_u256") := writerOK_put hK (by rw [hc.C, hc.H]; exact put_cs)
  let fs : List Fct := [Fct.bd b a.h0 (B0 + 9), wd i]
  have hfe : ∀ f ∈ fs, e ∉ f.vars := by
    intro f hf; simp only [fs, List.mem_cons, List.not_mem_nil, or_false] at hf
    rcases hf with rfl | rfl <;> simp [wd, Fct.vars, heb, hei]
  have hfc : ∀ f ∈ fs, c ∉ f.vars := by
    intro f hf; simp only [fs, List.mem_cons, List.not_mem_nil, or_false] at hf
    rcases hf with rfl | rfl <;> simp [wd, Fct.vars, hcb, hci]
  have hfh : ∀ f ∈ fs, hl ∉ f.vars := by
    intro f hf; simp only [fs, List.mem_cons, List.not_mem_nil, or_false] at hf
    rcases hf with rfl | rfl <;> simp [wd, Fct.vars, hhlb, hhli]
  have hfw : ∀ f ∈ fs, bW ∉ f.vars := by
    intro f hf; simp only [fs, List.mem_cons, List.not_mem_nil, or_false] at hf
    rcases hf with rfl | rfl <;> simp [wd, Fct.vars, hwb, hwi]
  have hG : HoareG σ guestCtx (APre a (Hs fs))
      (MemSafe.BalEnc.entryBody i b lp e c hl E (nm "rlp_put_u256") [ld4 e 8])
      (AQ a (Hs fs) (fun _ => False)) := by
    unfold MemSafe.BalEnc.entryBody
    refine hoareG_decHI hK (x := e) (fx := []) (fo := fs) (fb := fs) hfe hfe
      (fun _ _ _ _ _ _ => hs_nil _) ?_ (fun _ hf => hf)
    refine hoareG_decHI hK (x := c) (fx := cf b c a.h0 (B0 + 18)) (fo := fs) (fb := fs) hfc hfc
      (fun _ _ hP v hv _ => ?_) ?_ (fun _ hf => hf)
    · obtain ⟨B, hB, hl1, hu1⟩ := hP.2 (Fct.bd b a.h0 (B0 + 9)) (by simp [fs])
      rw [ev_add2 (ev_lw hB) (ev_cw _ 9)] at hv; cases hv
      exact hs_cf_new hcb.symm hB (by omega) (by omega) (by omega)
    have hxw1 : ∀ g ∈ cf b c a.h0 (B0 + 18) ++ fs, bW ∉ g.vars := by
      intro g hg; rcases List.mem_append.mp hg with hg | hg
      · simp only [cf, List.mem_cons, List.not_mem_nil, or_false] at hg
        rcases hg with rfl | rfl <;> simp [Fct.vars, hwc, hwb]
      · exact hfw g hg
    have hxw2 : ∀ g ∈ cf b c a.h0 B0 ++ fs, bW ∉ g.vars := by
      intro g hg; rcases List.mem_append.mp hg with hg | hg
      · simp only [cf, List.mem_cons, List.not_mem_nil, or_false] at hg
        rcases hg with rfl | rfl <;> simp [Fct.vars, hwc, hwb]
      · exact hfw g hg
    refine hoareG_stepH hK (fs := cf b c a.h0 (B0 + 18) ++ fs) (fs' := cf b c a.h0 B0 ++ fs) hwW hwc
      hxw1 (fun m hm => let ⟨w, hw, h1, h2⟩ := hm (Fct.bd c a.h0 (B0 + 18)) (by simp [cf]); ⟨w, hw, h1, by omega⟩)
      (fun m T W hm hT hlt hle => hs_cf_up hcb.symm hfc hm hT hlt hle) ?_
    refine hoareG_stepH hK (fs := cf b c a.h0 B0 ++ fs) (fs' := cf b c a.h0 B0 ++ fs) hwP hwc
      hxw2 (fun m hm => let ⟨w, hw, h1, h2⟩ := hm (Fct.bd c a.h0 B0) (by simp [cf]); ⟨w, hw, h1, by omega⟩)
      (fun m T W hm hT hlt hle => hs_cf_up hcb.symm hfc hm hT hlt hle) ?_
    refine hoareG_wrap hK hC hA hT (UB := B0) (by omega) hhlb hhlc (fk := fs) (fo := fs) (fb := fs)
      (fun f hf => by
        rcases List.mem_append.mp hf with hf | hf
        · simp only [cf, List.mem_cons, List.not_mem_nil, or_false] at hf
          rcases hf with rfl | rfl <;> simp [Fct.vars, hhlc, hhlb]
        · exact hfh f hf)
      hfh
      (fun m hm => by
        obtain ⟨B, hB, hl1, _⟩ := hm (Fct.bd b a.h0 (B0 + 9)) (by simp [fs])
        obtain ⟨w, hw, _, hu2⟩ := hm (Fct.bd c a.h0 B0) (by simp [cf])
        obtain ⟨B', C, hB', hCc, hrel⟩ := hm (Fct.rel b c) (by simp [cf])
        rw [hB] at hB'; cases hB'; rw [hCc] at hw; cases hw
        exact ⟨B, w, hB, hCc, hl1, hrel, hu2⟩)
      (fun m B C B' hm hB hCc h1 h2 h3 => by
        have hm' : Hs fs m := hs_mono hm (fun f hf => List.mem_append_right _ hf)
        refine hs_up hm' hB (by omega) (fun f hf hv => ?_)
        simp only [fs, List.mem_cons, List.not_mem_nil, or_false] at hf
        rcases hf with rfl | rfl
        · exact ⟨rfl, by omega⟩
        · exact absurd hv (by simp [wd, Fct.vars, hib.symm]))
      (hoareG_assignA hK fun _ _ hL v hv => by
        obtain ⟨I0, hI0, -, -⟩ := hL (wd i) (by simp [fs])
        rw [ev_add2 (ev_lw hI0) (ev_cw _ 1)] at hv; cases hv
        exact hs_wd_set hL fun f hf hv => by
          simp only [fs, List.mem_cons, List.not_mem_nil, or_false] at hf
          rcases hf with rfl | rfl
          · exact absurd hv (by simp [Fct.vars, hib])
          · rfl)
      (fun _ hf => hf)
  have hP0 : APre a (Hs fs) s := ⟨hAw, hs_cons ⟨Q0, hQ0, hQ0lo, hQ0hi⟩ (hs_cons ⟨I, hI, Nat.zero_le _, by unfold WW; omega⟩ (hs_nil _))⟩
  have hres := hG s hs hP0 hg
  exact ⟨hres.1, fun hn => (hres.2.1 hn).1⟩

/-- Normal-completion cursor advance for `slotBody`'s `entryLoop`:
starting at `I ≤ N < 2^63` and `Q0 ∈ [a.h0, B0 + 9]`, normal completion of `entryLoop`
gives `Q' ≥ Q0 + 3 * (N - I)` and `Q' ≤ B0 + 9`! -/
theorem slotEntryLoop_advance {a : AwE σ} (hK : AwOK a) (hc : CsE a)
    {i n b lp e c hl : MlS} {E : Nat}
    (heb : e ≠ b) (hei : e ≠ i) (hcb : c ≠ b) (hci : c ≠ i) (hce : c ≠ e)
    (hwb : bW ≠ b) (hwi : bW ≠ i) (hwc : bW ≠ c)
    (hhlb : hl ≠ b) (hhli : hl ≠ i) (hhlc : hl ≠ c) (hib : i ≠ b)
    (hcal : AcceptedBalEncodeCore.CalleeCosts σ guestCtx)
    (hKeepN : Keeps σ n (MemSafe.BalEnc.entryBody i b lp e c hl E (nm "rlp_put_u256") [ld4 e 8]))
    (hStepI : Steps σ i (· + 1#64) (MemSafe.BalEnc.entryBody i b lp e c hl E (nm "rlp_put_u256") [ld4 e 8]))
    (hNoCont : NoCont σ (MemSafe.BalEnc.entryBody i b lp e c hl E (nm "rlp_put_u256") [ld4 e 8])) :
    ∀ (k : Nat) (s : State σ) (N I Q0 : BitVec 64),
      InCtx s guestCtx → AwInv a s →
      s.locals.lookup n = some (.val (.word N)) → N.toNat < 2 ^ 63 →
      s.locals.lookup i = some (.val (.word I)) → I.toNat ≤ N.toNat → N.toNat - I.toNat ≤ k →
      s.locals.lookup b = some (.val (.word Q0)) → a.h0 ≤ Q0.toNat → Q0.toNat ≤ B0 + 9 →
      (evaluateHOLFiniteState s (MemSafe.BalEnc.entryLoop i n b lp e c hl E (nm "rlp_put_u256") [ld4 e 8])).1 = none →
      ∃ Q' : BitVec 64,
        (evaluateHOLFiniteState s (MemSafe.BalEnc.entryLoop i n b lp e c hl E (nm "rlp_put_u256") [ld4 e 8])).2.locals.lookup b =
          some (.val (.word Q')) ∧
        Q0.toNat + 3 * (N.toNat - I.toNat) ≤ Q'.toNat ∧ Q'.toNat ≤ B0 + 9 := by
  intro k
  induction k with
  | zero =>
    intro s N I Q0 hs hAw hN hN63 hI hIle hk hQ0 hQlo hQhi hn
    have hIN : I = N := BitVec.eq_of_toNat_eq (by omega)
    subst hIN
    unfold MemSafe.BalEnc.entryLoop at hn ⊢
    revert hn
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.while ..)]
    dsimp only
    have hcmp : ev s (.cmp .less (lv i) (lv n)) = some (.val (.word 0#64)) := by
      rw [ev_cmp (ev_lw hI) (ev_lw hN)]
      simp [wordCmpHOL, Flapjack.Compiler.Encoders.Asm.holAsmSignedLess]
    split
    · rename_i w hw
      have hw' : ev s (.cmp .less (lv i) (lv n)) = some (.val (.word w)) := hw
      rw [hcmp] at hw'; cases hw'
      rw [if_neg (by decide : ¬ (0#64 : BitVec 64) ≠ 0)]
      intro _; exact ⟨Q0, hQ0, by omega, hQhi⟩
    · intro hn; cases hn
  | succ k ih =>
    intro s N I Q0 hs hAw hN hN63 hI hIle hk hQ0 hQlo hQhi hn
    by_cases hIN : I = N
    · subst hIN
      unfold MemSafe.BalEnc.entryLoop at hn ⊢
      revert hn
      rw [evaluateHOLFiniteState_eq_evaluate_def s (.while ..)]
      dsimp only
      have hcmp : ev s (.cmp .less (lv i) (lv n)) = some (.val (.word 0#64)) := by
        rw [ev_cmp (ev_lw hI) (ev_lw hN)]
        simp [wordCmpHOL, Flapjack.Compiler.Encoders.Asm.holAsmSignedLess]
      split
      · rename_i w hw
        have hw' : ev s (.cmp .less (lv i) (lv n)) = some (.val (.word w)) := hw
        rw [hcmp] at hw'; cases hw'
        rw [if_neg (by decide : ¬ (0#64 : BitVec 64) ≠ 0)]
        intro _; exact ⟨Q0, hQ0, by omega, hQhi⟩
      · intro hn; cases hn
    · have hIlt : I.toNat < N.toNat := by
        have : I.toNat ≠ N.toNat := fun h => hIN (BitVec.eq_of_toNat_eq h); omega
      unfold MemSafe.BalEnc.entryLoop at hn ⊢
      revert hn
      rw [evaluateHOLFiniteState_eq_evaluate_def s (.while ..)]
      dsimp only
      have hcmp : ev s (.cmp .less (lv i) (lv n)) = some (.val (.word 1#64)) := by
        rw [ev_cmp (ev_lw hI) (ev_lw hN)]
        have hlt_b : wordCmpHOL .less I N = true := by
          unfold wordCmpHOL Flapjack.Compiler.Encoders.Asm.holAsmSignedLess
          simp only [show I.toNat < 2 ^ (64 - 1) by omega, show N.toNat < 2 ^ (64 - 1) by omega,
            ite_true, decide_eq_true_eq]
          exact hIlt
        rw [hlt_b]; rfl
      split
      · rename_i w hw
        have hw' : ev s (.cmp .less (lv i) (lv n)) = some (.val (.word w)) := hw
        rw [hcmp] at hw'; cases hw'
        split
        swap
        · rename_i hne; exact absurd (by decide : (1#64 : BitVec 64) ≠ 0) hne
        split
        · intro hn; cases hn
        · set sd := decClockHOLFinite s
          cases hbd : evaluateHOLFiniteState sd (MemSafe.BalEnc.entryBody i b lp e c hl E (nm "rlp_put_u256") [ld4 e 8]) with
          | mk r1 s1 =>
            cases r1 with
            | none =>
              dsimp only; intro hn
              have hbdn : (evaluateHOLFiniteState sd (MemSafe.BalEnc.entryBody i b lp e c hl E (nm "rlp_put_u256") [ld4 e 8])).1 = none := by rw [hbd]
              have hAw_d : AwInv a sd := awInv_same hK hAw rfl rfl rfl rfl
              obtain ⟨Q1, hQ1, hQ1lo, hQ1hi⟩ := slotEntryBody_advance hK hc heb hcb hce hwb hwc hhlb hhlc hib hcal
                (s := sd) hs hAw_d hQ0 hQlo hQhi hbdn
              rw [hbd] at hQ1; dsimp only at hQ1
              have hAw1 : AwInv a s1 := by
                have := (slotEntryBody_hoare hK hc heb hei hcb hci hwb hwi hwc hhlb hhli hhlc hib (s := sd) hs hAw_d hQ0 hI hQlo hQhi (by rw [hbd]; simp [Good])).2 hbdn
                rw [hbd] at this; exact this
              have hs1 : InCtx s1 guestCtx := by
                have := inCtx_eval (X := guestCtx) (s := sd) hs (MemSafe.BalEnc.entryBody i b lp e c hl E (nm "rlp_put_u256") [ld4 e 8])
                rw [hbd] at this; exact this
              have hN1 : s1.locals.lookup n = some (.val (.word N)) := by
                have := (hKeepN sd (Or.inl hbdn)).trans hN; rw [hbd] at this; exact this
              have hI1 : s1.locals.lookup i = some (.val (.word (I + 1#64))) := by
                have := hStepI sd I hI (Or.inl hbdn); rw [hbd] at this; exact this
              have hIp1 : (I + 1#64).toNat = I.toNat + 1 := by
                rw [BitVec.toNat_add, BitVec.toNat_ofNat]; omega
              obtain ⟨Q', hQ', hQ'lo, hQ'hi⟩ := ih s1 N (I + 1#64) Q1 hs1 hAw1 hN1 hN63 hI1 (by omega) (by omega)
                hQ1 (by omega) hQ1hi hn
              exact ⟨Q', hQ', by omega, hQ'hi⟩
            | some r =>
              cases r with
              | «continue» => intro _; exact absurd (congrArg Prod.fst hbd) (hNoCont sd)
              | «break» =>
                dsimp only; intro _
                have hAw_d : AwInv a sd := awInv_same hK hAw rfl rfl rfl rfl
                have hnb := (slotEntryBody_hoare hK hc heb hei hcb hci hwb hwi hwc hhlb hhli hhlc hib (s := sd) hs hAw_d hQ0 hI hQlo hQhi (by rw [hbd]; simp [Good])).1
                rw [hbd] at hnb; exact absurd rfl hnb.1
              | _ => intro hn; cases hn
      · intro hn; cases hn

end InitECandidate.Solver.Tight2.BalCursorAmort
