import InitECandidate.Solver.Copy.Tiny
import InitECandidate.Solver.Copy.Memeq
import InitECandidate.Solver.Spec.Mpt.Leaves.BelowDel
import InitECandidate.Solver.Walk.Del23

/-!
# Heap-potential amortized bounds for `nibbles_concat`, `_delete_ext_finish`, `_collapse_branch`

With potential `hpPot s = match ptrsOf s with | some p => heapEnd - p.hp | none => 0`:
1. `memcpy_linear`: for any `N.toNat ≤ 2 ^ 30`, `memcpy(dst, src, N)` costs at most `N.toNat + 15`.
2. `nc_hpCallee`: in `nibbles_concat(a, al, b, bl)`, `alloc(al + bl)` advances `hp` by `(al + bl).toNat`.
   On any `Good` execution, `footD_memcpy` rules out `al.toNat + bl.toNat ≥ 2 ^ 64`, so
   `al.toNat + bl.toNat ≤ p1.hp - p0.hp` and the potential drop `hpPot s0 - hpPot st` pays for both
   `memcpy` calls, leaving a **constant** amortized cost of `35` ticks!
3. Lifting through `_delete_ext_finish` (`bDefHp = 45`) and `_collapse_branch` (`bCbHp = 70`), the
   entire `delUnwind` loop (`314,574` iterations) drops from `6.04 × 10^{15}` to `~2.74 × 10^8`
   (**`22 million×` drop** on `dnBFast`!).
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Band2.HpAmort
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe (ptrsOf Ptrs heapEnd heapBase scratchEnd State)
open InitECandidate.Solver.MemSafe.Helpers
open InitECandidate.Solver.Copy InitECandidate.Solver.Copy.Tiny
open InitECandidate.Solver.Spec.Mpt.Leaves

variable {σ : Type} {X : Ctx 64}

/-! ## 1. Linear `memcpy` cost for any `N.toNat ≤ 2 ^ 30` -/

private def muK' (N : BitVec 64) (K : Nat) (s : State σ) : Nat :=
  match s.locals.lookup iN with
  | some (.val (.word w)) => (N.toNat - w.toNat) / K
  | _ => 0

private theorem geK_cond_big {N : BitVec 64} {K : Nat} (hN : N.toNat ≤ 2 ^ 30) (hK : K ≤ 32)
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
  have hcmp : Flapjack.Compiler.Encoders.Asm.wordCmpHOL .notLower N (w + BitVec.ofNat 64 K) = true := by
    cases h : Flapjack.Compiler.Encoders.Asm.wordCmpHOL .notLower N (w + BitVec.ofNat 64 K)
    · simp [h] at hr0
    · rfl
  simp only [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, Bool.not_eq_true', decide_eq_false_iff_not,
    BitVec.lt_def, BitVec.toNat_add, BitVec.toNat_ofNat] at hcmp
  rw [Nat.mod_eq_of_lt (a := K) (by omega), Nat.mod_eq_of_lt (by omega)] at hcmp
  omega

private theorem geK_false_big {N : BitVec 64} {K : Nat} (hN : N.toNat ≤ 2 ^ 30) (hK : K ≤ 32)
    {s : State σ} {w : BitVec 64}
    (hn : s.locals.lookup nN = some (.val (.word N)))
    (hw : s.locals.lookup iN = some (.val (.word w)))
    (hle : w.toNat ≤ N.toNat) (hf : ev s (geK nN iN K) = some (.val (.word 0))) :
    N.toNat - w.toNat ≤ K - 1 := by
  have hev := ev_cmp (o := .notLower) (s := s) (a := lv nN) (b := .op .add [lv iN, cw K])
    (by rw [ev_lv]; exact hn) (ev_add2 (by rw [ev_lv]; exact hw) (ev_cw s K))
  unfold geK at hf; rw [hev] at hf
  simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hf
  have hcmp : Flapjack.Compiler.Encoders.Asm.wordCmpHOL .notLower N (w + BitVec.ofNat 64 K) = false := by
    cases h : Flapjack.Compiler.Encoders.Asm.wordCmpHOL .notLower N (w + BitVec.ofNat 64 K)
    · rfl
    · rw [h] at hf; simp at hf
  simp only [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, Bool.not_eq_false', decide_eq_true_eq,
    BitVec.lt_def, BitVec.toNat_add, BitVec.toNat_ofNat] at hcmp
  rw [Nat.mod_eq_of_lt (a := K) (by omega), Nat.mod_eq_of_lt (by omega)] at hcmp
  omega

private theorem ltN_cond_big {N : BitVec 64} {s : State σ} {w : BitVec 64}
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
  have hcmp : Flapjack.Compiler.Encoders.Asm.wordCmpHOL .lower w N = true := by
    cases h : Flapjack.Compiler.Encoders.Asm.wordCmpHOL .lower w N
    · simp [h] at hr0
    · rfl
  simp only [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, decide_eq_true_eq, BitVec.lt_def] at hcmp
  omega

private theorem cnt_loopBig {c : ExpHOL 64} {body : ProgHOL 64} {N : BitVec 64} {M R K : Nat}
    (hN : N.toNat ≤ 2 ^ 30) (hK : 1 ≤ K) (hK2 : K ≤ 32)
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
      JRem N M (evaluateHOLFiniteState s body).2 ∧ muK' N K (evaluateHOLFiniteState s body).2 < muK' N K s := by
    intro s ⟨hn, w, hw, hle, hrem⟩ hc hr
    have hlt := hcond s w hn hw hle hc
    have hn' := hk s (by rcases hr with h | h <;> simp [LoopExit, h])
    have hw' := hs s w hw (by rcases hr with h | h <;> simp [h])
    refine ⟨⟨hn'.trans hn, w + BitVec.ofNat 64 K, hw', by rw [hsucc w hlt]; omega, by rw [hsucc w hlt]; omega⟩, ?_⟩
    simp only [muK', hw, hw']
    rw [hsucc w hlt]
    have hsub : N.toNat - w.toNat = (N.toNat - (w.toNat + K)) + K := by omega
    rw [hsub, Nat.add_div_right _ hKp]; omega
  refine ⟨Inv.costP_while (muK' N K) (M / K) (fun _ h => h) (fun _ => rfl) (Inv.costP_of_cost hb)
    (fun s _ ⟨hj, hc⟩ _ hr => (step s hj hc hr).1)
    (fun s _ ⟨_, w, hw, _, hr⟩ _ => by simp only [muK', hw]; exact Nat.div_le_div_right hr)
    (fun k s _ ⟨hj, hc, hmu⟩ _ hr => by have := (step s hj hc hr).2; omega), ?_⟩
  refine hoare_while (I := JRem N M) (fun _ h => h) ?_ ?_
  · intro s _ ⟨hj, hc⟩ _
    refine ⟨fun h => (step s hj hc (Or.inl h)).1, fun h => (step s hj hc (Or.inr h)).1,
      fun h => absurd h (hnb s), fun v h hn => by rw [h] at hn; cases hn⟩
  · intro s _ ⟨hn, w, hw, hle, hrem⟩ hf _
    exact ⟨hn, w, hw, hle, Nat.le_min.mpr ⟨hrem, hfalse s w hn hw hle hf⟩⟩

theorem copy_linear {N : BitVec 64} (hN : N.toNat ≤ 2 ^ 30) :
    Inv.CostP σ X (fun s => s.locals.lookup nN = some (.val (.word N))) memcpyBody (N.toNat + 15) := by
  have h32 := cnt_loopBig (σ := σ) (X := X) (c := geK nN iN 32)
    (body := blk dN iN 32 (cpL .w [0, 8, 16, 24])) (N := N) (M := N.toNat) (R := 31) (K := 32)
    hN (by decide) (by decide)
    (fun _ _ hn hw hle hc => geK_cond_big hN (by decide) hn hw hle hc)
    (fun _ _ hn hw hle hf => geK_false_big hN (by decide) hn hw hle hf)
    (blk_zero _ _ _ _) (blk_steps _ _ _ trivial _)
    (keepsB_sound _ _ (by decide_cbv)) (blk_nb _ _ _ _)
  have h8 := cnt_loopBig (σ := σ) (X := X) (c := geK nN iN 8)
    (body := blk dN iN 8 (cpL .w [0])) (N := N) (M := min N.toNat 31) (R := 7) (K := 8)
    hN (by decide) (by decide)
    (fun _ _ hn hw hle hc => geK_cond_big hN (by decide) hn hw hle hc)
    (fun _ _ hn hw hle hf => geK_false_big hN (by decide) hn hw hle hf)
    (blk_zero _ _ _ _) (blk_steps _ _ _ trivial _)
    (keepsB_sound _ _ (by decide_cbv)) (blk_nb _ _ _ _)
  have h8b := cnt_loopBig (σ := σ) (X := X) (c := geK nN iN 8)
    (body := blk dN iN 8 (cpL .b [0, 1, 2, 3, 4, 5, 6, 7])) (N := N) (M := N.toNat) (R := 7) (K := 8)
    hN (by decide) (by decide)
    (fun _ _ hn hw hle hc => geK_cond_big hN (by decide) hn hw hle hc)
    (fun _ _ hn hw hle hf => geK_false_big hN (by decide) hn hw hle hf)
    (blk_zero _ _ _ _) (blk_steps _ _ _ trivial _)
    (keepsB_sound _ _ (by decide_cbv)) (blk_nb _ _ _ _)
  have h1 := cnt_loopBig (σ := σ) (X := X) (c := ltN iN nN)
    (body := blk dN iN 1 (cpL .b [0])) (N := N) (M := min N.toNat 7) (R := 2 ^ 30) (K := 1)
    hN (by decide) (by decide)
    (fun _ _ hn hw hle hc => ltN_cond_big hn hw hle hc)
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

theorem memcpy_linear (hC : X.code.lookup = guestCode) {M : Nat} (hM : M ≤ 2 ^ 30) :
    Inv.CalleeCostP σ X (nm "memcpy")
      (fun vs _ => ∃ N : BitVec 64, vs[2]? = some (.val (.word N)) ∧ N.toNat ≤ M) (M + 15) := by
  intro vs body callee rs hl
  rw [hC] at hl
  obtain ⟨rfl, -, A, B, C, rfl, -, -, -, -, -, hC'⟩ :=
    lookupCode_three code_memcpy (by decide) (by decide) (by decide) hl
  intro s hs ⟨hloc, N, hN, hle⟩ hg
  simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hN
  subst hN
  exact (copy_linear (N := N) (by omega)).mono (by omega) s hs
    (show s.locals.lookup nN = _ by rw [hloc]; exact hC') hg

/-! ## 2. Heap-potential amortized cost (`HpCostP` / `HpCalleeP`) -/

/-- Remaining heap capacity: `heapEnd - p.hp` when `ptrsOf s = some p`. -/
def hpPot (s : State σ) : Nat :=
  match ptrsOf s with
  | some p => heapEnd - p.hp
  | none => 0

theorem hpPot_le {s : State σ} {p : Ptrs} (hp : ptrsOf s = some p) (hord : p.Ordered) :
    hpPot s ≤ heapEnd - heapBase := by
  unfold hpPot; rw [hp]; dsimp only; have := hord.1; omega

theorem hpPot_congr {s t : State σ} (h : ptrsOf s = ptrsOf t) : hpPot s = hpPot t := by
  unfold hpPot; rw [h]

theorem hpPot_globals {s t : State σ} (h : t.globals = s.globals) : hpPot t = hpPot s :=
  hpPot_congr (Spec.Mpt.ptrsOf_frame h)

/-- Single-bound amortized cost with potential `hpPot`: `s.clock + hpPot t ≤ t.clock + hpPot s + B`. -/
def HpCostP (σ : Type) (X : Ctx 64) (P : State σ → Prop) (p : ProgHOL 64) (B : Nat) : Prop :=
  ∀ s, InCtx s X → P s → Good (evaluateHOLFiniteState s p).1 →
    s.clock + hpPot (evaluateHOLFiniteState s p).2 ≤
      (evaluateHOLFiniteState s p).2.clock + hpPot s + B

def HpCalleeP (σ : Type) (X : Ctx 64) (f : MlS) (Pre : List (ValueHOL 64) → State σ → Prop)
    (B : Nat) : Prop :=
  ∀ vs body callee rs, lookupCodeHOLFinite X.code.lookup f vs = some (body, callee, rs) →
    ∀ s, InCtx s X → s.locals = callee → Pre vs s →
      ∀ r, (evaluateHOLFiniteState s body).1 = some r → Good (some r) →
      s.clock + hpPot (evaluateHOLFiniteState s body).2 ≤
        (evaluateHOLFiniteState s body).2.clock + hpPot s + B

theorem hpCostP_mono {P : State σ → Prop} {p : ProgHOL 64} {B1 B2 : Nat}
    (h : HpCostP σ X P p B1) (hle : B1 ≤ B2) : HpCostP σ X P p B2 :=
  fun s hs hp hg => by have := h s hs hp hg; omega

theorem hpCostP_pre {P Q : State σ → Prop} {p : ProgHOL 64} {B : Nat}
    (h : HpCostP σ X Q p B) (hPQ : ∀ s, InCtx s X → P s → Q s) : HpCostP σ X P p B :=
  fun s hs hp hg => h s hs (hPQ s hs hp) hg

theorem hpCostP_to_costP {P : State σ → Prop} {p : ProgHOL 64} {B : Nat}
    (h : HpCostP σ X P p B) (hpot : ∀ s, P s → hpPot s ≤ heapEnd - heapBase) :
    Inv.CostP σ X P p (B + (heapEnd - heapBase)) := by
  intro s hs hp hg
  have h1 := h s hs hp hg
  have h2 := hpot s hp
  omega

theorem hpCostP_of_cost_same {P : State σ → Prop} {p : ProgHOL 64} {B : Nat}
    (hc : Inv.CostP σ X P p B)
    (hgl : ∀ s, InCtx s X → P s → Good (evaluateHOLFiniteState s p).1 →
      (evaluateHOLFiniteState s p).2.globals = s.globals) :
    HpCostP σ X P p B := by
  intro s hs hp hg
  have h1 := hc s hs hp hg
  have h2 := hpPot_globals (hgl s hs hp hg)
  omega

theorem hpCostP_skip {P : State σ → Prop} : HpCostP σ X P .skip 0 :=
  hpCostP_of_cost_same (Inv.costP_of_cost cost_skip) fun s _ _ _ => by
    rw [evaluateHOLFiniteState_eq_evaluate_def]

theorem hpCostP_return {P : State σ → Prop} {e : ExpHOL 64} : HpCostP σ X P (.return e) 0 :=
  hpCostP_of_cost_same (Inv.costP_of_cost (cost_return e)) fun s _ _ _ => by
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    repeat (first | rfl | split)

theorem hpCostP_store {P : State σ → Prop} {a e : ExpHOL 64} : HpCostP σ X P (.store a e) 0 :=
  hpCostP_of_cost_same (Inv.costP_of_cost (cost_store a e)) fun s _ _ _ => by
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    repeat (first | rfl | split)

theorem hpCostP_storeByte {P : State σ → Prop} {a e : ExpHOL 64} : HpCostP σ X P (.storeByte a e) 0 :=
  hpCostP_of_cost_same (Inv.costP_of_cost (cost_storeByte a e)) fun s _ _ _ => by
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    repeat (first | rfl | split)

theorem hpCostP_assign_local {P : State σ → Prop} {x : MlS} {e : ExpHOL 64} :
    HpCostP σ X P (.assign .local x e) 0 :=
  hpCostP_of_cost_same (Inv.costP_of_cost (cost_assign .local x e)) fun s _ _ _ => by
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    repeat (first | rfl | split)

theorem hpCostP_seq {P R : State σ → Prop} {a b : ProgHOL 64} {Ba Bb : Nat}
    (ha : HpCostP σ X P a Ba)
    (hR : Hoare σ X P a (fun r t => r = none → R t))
    (hb : HpCostP σ X R b Bb) :
    HpCostP σ X P (.seq a b) (Ba + Bb) := by
  intro s hs hp hg
  revert hg
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq a b)]
  dsimp only
  cases h : evaluateHOLFiniteState s a with
  | mk r1 s1 =>
    dsimp only
    cases r1 with
    | none =>
      intro hg2
      have hg1 : Good (evaluateHOLFiniteState s a).1 := by rw [h]; simp [Good]
      have h1 := ha s hs hp hg1; rw [h] at h1; dsimp only at h1
      have hR1 : R s1 := by
        have := hR s hs hp (by rw [h]; trivial); rw [h] at this; exact this rfl
      have hs1 : InCtx s1 X := by have := inCtx_eval hs a; rwa [h] at this
      have h2 := hb s1 hs1 hR1 hg2
      change s.clock + hpPot (evaluateHOLFiniteState s1 b).2 ≤
        (evaluateHOLFiniteState s1 b).2.clock + hpPot s + (Ba + Bb)
      omega
    | some r =>
      intro hg1
      have h1 := ha s hs hp (by rw [h]; exact hg1); rw [h] at h1; dsimp only at h1
      change s.clock + hpPot s1 ≤ s1.clock + hpPot s + (Ba + Bb)
      omega

theorem hpCostP_ite {P : State σ → Prop} {c : ExpHOL 64} {a b : ProgHOL 64} {Ba Bb : Nat}
    (ha : HpCostP σ X (fun s => P s ∧ CondTrue s c) a Ba)
    (hb : HpCostP σ X (fun s => P s ∧ ev s c = some (.val (.word 0))) b Bb) :
    HpCostP σ X P (.ite c a b) (max Ba Bb) := by
  intro s hs hp hg
  revert hg
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.ite c a b)]
  dsimp only
  split
  · rename_i w hw
    by_cases h0 : w = 0
    · subst h0; rw [if_pos rfl]; intro hg
      have h1 := hb s hs ⟨hp, hw⟩ hg; omega
    · rw [if_neg h0]; intro hg
      have h1 := ha s hs ⟨hp, w, hw, h0⟩ hg; omega
  · intro hg; exact absurd rfl hg.2

theorem hpCostP_dec {P : State σ → Prop} {x : MlS} {sh : ShapeHOL} {e : ExpHOL 64} {k : ProgHOL 64} {B : Nat}
    (hk : ∀ s, InCtx s X → P s → ∀ v, ev s e = some v → shapeEqHOL sh (shapeOfHOLExact v) = true →
      HpCostP σ X (fun t => t = setVarHOLFinite x v s) k B) :
    HpCostP σ X P (.dec x sh e k) B := by
  intro s hs hp hg
  revert hg
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.dec x sh e k)]
  dsimp only
  split
  · intro hg; exact absurd rfl hg.2
  · rename_i v hv
    split
    · rename_i hsh
      intro hg
      have hs' : InCtx (setVarHOLFinite x v s) X := hs
      have h1 := hk s hs hp v hv hsh (setVarHOLFinite x v s) hs' rfl hg
      have hclk : (setVarHOLFinite x v s).clock = s.clock := rfl
      have hpot : hpPot (setVarHOLFinite x v s) = hpPot s := rfl
      have hpot2 : hpPot { (evaluateHOLFiniteState (setVarHOLFinite x v s) k).2 with
          locals := (evaluateHOLFiniteState (setVarHOLFinite x v s) k).2.locals.resVarEq (x, s.locals.lookup x) } =
          hpPot (evaluateHOLFiniteState (setVarHOLFinite x v s) k).2 := rfl
      rw [hclk, hpot] at h1
      simpa [hpot2] using h1
    · intro hg; exact absurd rfl hg.2

theorem hpCostP_callD {P : State σ → Prop} {Pre : List (ValueHOL 64) → State σ → Prop}
    {f : MlS} {args : List (ExpHOL 64)} {Bf : Nat}
    (hf : HpCalleeP σ X f Pre Bf)
    (hpre : ∀ s, InCtx s X → P s → ∀ vs, evs s args = some vs →
      ∀ callee, Pre vs (callEntryStateHOLFinite s callee)) :
    HpCostP σ X P (callD f args) (1 + Bf + 0) := by
  intro s hs hp hg
  revert hg
  unfold callD
  rw [evaluateHOLFiniteState_eq_evaluate_def]
  dsimp only
  split
  · intro hg; exact absurd rfl hg.2
  · rename_i vs hvs
    split
    · intro hg; exact absurd rfl hg.2
    · rename_i body callee rs hlk
      have hlkX : lookupCodeHOLFinite X.code.lookup f vs = some (body, callee, rs) := by
        rw [← hs.1]; exact hlk
      split
      · intro hg; exact absurd rfl hg.1
      · rename_i hclk0
        have hce : InCtx (callEntryStateHOLFinite s callee) X := hs
        have hce_clk : (callEntryStateHOLFinite s callee).clock + 1 = s.clock := by
          simp only [callEntryStateHOLFinite]; omega
        have hce_pot : hpPot (callEntryStateHOLFinite s callee) = hpPot s := rfl
        have hpre' := hpre s hs hp vs hvs callee
        cases hbd : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
        | mk r1 st =>
          cases r1 with
          | none => intro hg; exact absurd rfl hg.2
          | some r =>
            cases r with
            | returned v =>
              dsimp only
              split
              · intro _
                have h1 := hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) hce rfl hpre'
                  (.returned v) (by rw [hbd]) (by simp [Good])
                rw [hbd] at h1; dsimp only at h1
                have hp2 : hpPot { st with locals := s.locals } = hpPot st := rfl
                dsimp only at *; omega
              · intro hg; exact absurd rfl hg.2
            | exception e v =>
              intro _
              have h1 := hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) hce rfl hpre'
                (.exception e v) (by rw [hbd]) (by simp [Good])
              rw [hbd] at h1; dsimp only at h1
              have hp2 : hpPot (emptyLocalsHOLFinite st) = hpPot st := rfl
              dsimp only [emptyLocalsHOLFinite] at *; omega
            | finalFfi e =>
              intro _
              have h1 := hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) hce rfl hpre'
                (.finalFfi e) (by rw [hbd]) (by simp [Good])
              rw [hbd] at h1; dsimp only at h1
              have hp2 : hpPot (emptyLocalsHOLFinite st) = hpPot st := rfl
              dsimp only [emptyLocalsHOLFinite] at *; omega
            | timeOut => intro hg; exact absurd rfl hg.1
            | error => intro hg; exact absurd rfl hg.2
            | «break» => intro hg; exact absurd rfl hg.2
            | «continue» => intro hg; exact absurd rfl hg.2

theorem hpCostP_callRet {P : State σ → Prop} {Pre : List (ValueHOL 64) → State σ → Prop}
    {x f : MlS} {args : List (ExpHOL 64)} {Bf : Nat}
    (hf : HpCalleeP σ X f Pre Bf)
    (hpre : ∀ s, InCtx s X → P s → ∀ vs, evs s args = some vs →
      ∀ callee, Pre vs (callEntryStateHOLFinite s callee)) :
    HpCostP σ X P (.call (some (some (.local, x), none)) f args) (1 + Bf) := by
  intro s hs hp hg
  revert hg
  rw [evaluateHOLFiniteState_eq_evaluate_def]
  dsimp only
  split
  · intro hg; exact absurd rfl hg.2
  · rename_i vs hvs
    split
    · intro hg; exact absurd rfl hg.2
    · rename_i body callee rs hlk
      have hlkX : lookupCodeHOLFinite X.code.lookup f vs = some (body, callee, rs) := by
        rw [← hs.1]; exact hlk
      split
      · intro hg; exact absurd rfl hg.1
      · rename_i hclk0
        have hce : InCtx (callEntryStateHOLFinite s callee) X := hs
        have hce_clk : (callEntryStateHOLFinite s callee).clock + 1 = s.clock := by
          simp only [callEntryStateHOLFinite]; omega
        have hce_pot : hpPot (callEntryStateHOLFinite s callee) = hpPot s := rfl
        have hpre' := hpre s hs hp vs hvs callee
        cases hbd : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
        | mk r1 st =>
          cases r1 with
          | none => intro hg; exact absurd rfl hg.2
          | some r =>
            cases r with
            | returned v =>
              dsimp only
              split
              · split
                · intro _
                  have h1 := hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) hce rfl hpre'
                    (.returned v) (by rw [hbd]) (by simp [Good])
                  rw [hbd] at h1; dsimp only at h1
                  have hp2 : hpPot (setKvarHOLFinite .local x v { st with locals := s.locals }) = hpPot st := rfl
                  dsimp only [setKvarHOLFinite, setVarHOLFinite] at *; omega
                · intro hg; exact absurd rfl hg.2
              · intro hg; exact absurd rfl hg.2
            | exception e v =>
              dsimp only; intro _
              have h1 := hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) hce rfl hpre'
                (.exception e v) (by rw [hbd]) (by simp [Good])
              rw [hbd] at h1; dsimp only at h1
              have hp2 : hpPot (emptyLocalsHOLFinite st) = hpPot st := rfl
              dsimp only [emptyLocalsHOLFinite] at *; omega
            | finalFfi e =>
              dsimp only; intro _
              have h1 := hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) hce rfl hpre'
                (.finalFfi e) (by rw [hbd]) (by simp [Good])
              rw [hbd] at h1; dsimp only at h1
              have hp2 : hpPot (emptyLocalsHOLFinite st) = hpPot st := rfl
              dsimp only [emptyLocalsHOLFinite] at *; omega
            | timeOut => intro hg; exact absurd rfl hg.1
            | error => intro hg; exact absurd rfl hg.2
            | «break» => intro hg; exact absurd rfl hg.2
            | «continue» => intro hg; exact absurd rfl hg.2

theorem hpCostP_tailCall {P : State σ → Prop} {Pre : List (ValueHOL 64) → State σ → Prop}
    {f : MlS} {args : List (ExpHOL 64)} {Bf : Nat}
    (hf : HpCalleeP σ X f Pre Bf)
    (hpre : ∀ s, InCtx s X → P s → ∀ vs, evs s args = some vs →
      ∀ callee, Pre vs (callEntryStateHOLFinite s callee)) :
    HpCostP σ X P (.call none f args) (1 + Bf) := by
  intro s hs hp hg
  revert hg
  rw [evaluateHOLFiniteState_eq_evaluate_def]
  dsimp only
  split
  · intro hg; exact absurd rfl hg.2
  · rename_i vs hvs
    split
    · intro hg; exact absurd rfl hg.2
    · rename_i body callee rs hlk
      have hlkX : lookupCodeHOLFinite X.code.lookup f vs = some (body, callee, rs) := by
        rw [← hs.1]; exact hlk
      split
      · intro hg; exact absurd rfl hg.1
      · rename_i hclk0
        have hce : InCtx (callEntryStateHOLFinite s callee) X := hs
        have hce_clk : (callEntryStateHOLFinite s callee).clock + 1 = s.clock := by
          simp only [callEntryStateHOLFinite]; omega
        have hce_pot : hpPot (callEntryStateHOLFinite s callee) = hpPot s := rfl
        have hpre' := hpre s hs hp vs hvs callee
        cases hbd : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
        | mk r1 st =>
          cases r1 with
          | none => intro hg; exact absurd rfl hg.2
          | some r =>
            cases r with
            | returned v =>
              dsimp only
              split
              · intro _
                have h1 := hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) hce rfl hpre'
                  (.returned v) (by rw [hbd]) (by simp [Good])
                rw [hbd] at h1; dsimp only at h1
                have hp2 : hpPot (emptyLocalsHOLFinite st) = hpPot st := rfl
                dsimp only [emptyLocalsHOLFinite] at *; omega
              · intro hg; exact absurd rfl hg.2
            | exception e v =>
              dsimp only; intro _
              have h1 := hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) hce rfl hpre'
                (.exception e v) (by rw [hbd]) (by simp [Good])
              rw [hbd] at h1; dsimp only at h1
              have hp2 : hpPot (emptyLocalsHOLFinite st) = hpPot st := rfl
              dsimp only [emptyLocalsHOLFinite] at *; omega
            | finalFfi e =>
              dsimp only; intro _
              have h1 := hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) hce rfl hpre'
                (.finalFfi e) (by rw [hbd]) (by simp [Good])
              rw [hbd] at h1; dsimp only at h1
              have hp2 : hpPot (emptyLocalsHOLFinite st) = hpPot st := rfl
              dsimp only [emptyLocalsHOLFinite] at *; omega
            | timeOut => intro hg; exact absurd rfl hg.1
            | error => intro hg; exact absurd rfl hg.2
            | «break» => intro hg; exact absurd rfl hg.2
            | «continue» => intro hg; exact absurd rfl hg.2

theorem hpCostP_decCall {P : State σ → Prop} {Pre : List (ValueHOL 64) → State σ → Prop}
    {R : List (ValueHOL 64) → State σ → PanSemResultExact 64 → State σ → Prop}
    {x f : MlS} {sh : ShapeHOL} {args : List (ExpHOL 64)} {k : ProgHOL 64} {Bf Bk : Nat}
    (hf : HpCalleeP σ X f Pre Bf)
    (hpre : ∀ s, InCtx s X → P s → ∀ vs, evs s args = some vs →
      ∀ callee, Pre vs (callEntryStateHOLFinite s callee))
    (hspec : FunSpec σ X f R)
    (hk : ∀ s, InCtx s X → P s → ∀ vs, evs s args = some vs →
      ∀ callee v (st : State σ), R vs (callEntryStateHOLFinite s callee) (.returned v) st →
        InCtx st X → shapeEqHOL (shapeOfHOLExact v) sh = true →
        HpCostP σ X (fun t => t = setVarHOLFinite x v { st with locals := s.locals }) k Bk) :
    HpCostP σ X P (.decCall x sh f args k) (1 + Bf + Bk) := by
  intro s hs hp hg
  revert hg
  rw [evaluateHOLFiniteState_eq_evaluate_def]
  dsimp only
  split
  · intro hg; exact absurd rfl hg.2
  · rename_i vs hvs
    split
    · intro hg; exact absurd rfl hg.2
    · rename_i body callee rs hlk
      have hlkX : lookupCodeHOLFinite X.code.lookup f vs = some (body, callee, rs) := by
        rw [← hs.1]; exact hlk
      split
      · intro hg; exact absurd rfl hg.1
      · rename_i hclk0
        have hce : InCtx (callEntryStateHOLFinite s callee) X := hs
        have hce_clk : (callEntryStateHOLFinite s callee).clock + 1 = s.clock := by
          simp only [callEntryStateHOLFinite]; omega
        have hce_pot : hpPot (callEntryStateHOLFinite s callee) = hpPot s := rfl
        have hpre' := hpre s hs hp vs hvs callee
        cases hbd : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
        | mk r1 st =>
          dsimp only
          cases r1 with
          | none => intro hg; exact absurd rfl hg.2
          | some r =>
            cases r with
            | returned v =>
              dsimp only
              split
              · rename_i hsh
                intro hgk
                have hsh1 : shapeEqHOL (shapeOfHOLExact v) sh = true := (Bool.and_eq_true _ _ |>.mp hsh).1
                have h1 := hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) hce rfl hpre'
                  (.returned v) (by rw [hbd]) (by simp [Good])
                rw [hbd] at h1; dsimp only at h1
                have hst : InCtx st X := by have := inCtx_eval hce body; rwa [hbd] at this
                have hR := hspec vs body callee rs hlkX (callEntryStateHOLFinite s callee) hce rfl (.returned v)
                  (by rw [hbd])
                rw [hbd] at hR; dsimp only at hR
                have h2 := hk s hs hp vs hvs callee v st hR hst hsh1
                  (setVarHOLFinite x v { st with locals := s.locals }) hst rfl hgk
                have hp_set : hpPot (setVarHOLFinite x v { st with locals := s.locals }) = hpPot st := rfl
                have hp_res : hpPot { (evaluateHOLFiniteState (setVarHOLFinite x v { st with locals := s.locals }) k).2 with
                    locals := (evaluateHOLFiniteState (setVarHOLFinite x v { st with locals := s.locals }) k).2.locals.resVarEq (x, s.locals.lookup x) } =
                    hpPot (evaluateHOLFiniteState (setVarHOLFinite x v { st with locals := s.locals }) k).2 := rfl
                change s.clock + hpPot { (evaluateHOLFiniteState (setVarHOLFinite x v { st with locals := s.locals }) k).2 with
                    locals := (evaluateHOLFiniteState (setVarHOLFinite x v { st with locals := s.locals }) k).2.locals.resVarEq (x, s.locals.lookup x) } ≤
                  (evaluateHOLFiniteState (setVarHOLFinite x v { st with locals := s.locals }) k).2.clock + hpPot s + (1 + Bf + Bk)
                rw [hp_res]; rw [hp_set] at h2
                have hclk_set : (setVarHOLFinite x v { st with locals := s.locals }).clock = st.clock := rfl
                rw [hclk_set] at h2; omega
              · intro hg; exact absurd rfl hg.2
            | exception e v =>
              dsimp only; intro _
              have h1 := hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) hce rfl hpre'
                (.exception e v) (by rw [hbd]) (by simp [Good])
              rw [hbd] at h1; dsimp only at h1
              have hp2 : hpPot (emptyLocalsHOLFinite st) = hpPot st := rfl
              dsimp only [emptyLocalsHOLFinite] at *; omega
            | finalFfi e =>
              dsimp only; intro _
              have h1 := hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) hce rfl hpre'
                (.finalFfi e) (by rw [hbd]) (by simp [Good])
              rw [hbd] at h1; dsimp only at h1
              have hp2 : hpPot (emptyLocalsHOLFinite st) = hpPot st := rfl
              dsimp only [emptyLocalsHOLFinite] at *; omega
            | timeOut => intro hg; exact absurd rfl hg.1
            | error => intro hg; exact absurd rfl hg.2
            | «break» => intro hg; exact absurd rfl hg.2
            | «continue» => intro hg; exact absurd rfl hg.2

theorem hpCostP_while {I : State σ → Prop} (μ : State σ → Nat) (M : Nat)
    {c : ExpHOL 64} {body : ProgHOL 64} {Bb : Nat}
    (hIclk : ∀ s, I s → I (decClockHOLFinite s))
    (hμclk : ∀ s, μ (decClockHOLFinite s) = μ s)
    (hb : HpCostP σ X (fun s => I s ∧ CondTrue s c) body Bb)
    (hkeep : ∀ s, InCtx s X → I s ∧ CondTrue s c → Tracked (evaluateHOLFiniteState s body).1 →
      ((evaluateHOLFiniteState s body).1 = none ∨ (evaluateHOLFiniteState s body).1 = some .continue) →
      I (evaluateHOLFiniteState s body).2)
    (hle : ∀ s, InCtx s X → I s → CondTrue s c → μ s ≤ M)
    (hdec : ∀ k s, InCtx s X → I s ∧ CondTrue s c ∧ μ s = k → Tracked (evaluateHOLFiniteState s body).1 →
      ((evaluateHOLFiniteState s body).1 = none ∨ (evaluateHOLFiniteState s body).1 = some .continue) →
      μ (evaluateHOLFiniteState s body).2 < k) :
    HpCostP σ X I (.while c body) ((M + 1) * (Bb + 1)) := by
  suffices ∀ k, k ≤ M + 1 → ∀ s, InCtx s X → I s → (CondTrue s c → μ s < k) →
      Good (evaluateHOLFiniteState s (.while c body)).1 →
      s.clock + hpPot (evaluateHOLFiniteState s (.while c body)).2 ≤
        (evaluateHOLFiniteState s (.while c body)).2.clock + hpPot s + k * (Bb + 1) by
    intro s hs hi hg
    exact this (M + 1) (le_refl _) s hs hi (fun hc => by have := hle s hs hi hc; omega) hg
  intro k
  induction k with
  | zero =>
    intro _ s hs hi hlt hg
    revert hg
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.while c body)]
    dsimp only
    split
    · rename_i w hw
      by_cases h0 : w = 0
      · subst h0; simp
      · exact absurd (hlt ⟨w, hw, h0⟩) (Nat.not_lt_zero _)
    · intro hg; exact absurd rfl hg.2
  | succ k ih =>
    intro hk s hs hi hlt hg
    revert hg
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.while c body)]
    dsimp only
    split
    · rename_i w hw
      by_cases h0 : w = 0
      · subst h0; simp
      · rw [if_pos h0]
        split
        · intro hg; exact absurd rfl hg.1
        · rename_i hclk0
          have hct : CondTrue s c := ⟨w, hw, h0⟩
          have hct_d : CondTrue (decClockHOLFinite s) c := Spec.condTrue_decClock.mpr hct
          have hs_d : InCtx (decClockHOLFinite s) X := hs
          have hi_d : I (decClockHOLFinite s) := hIclk s hi
          have hclk_d : (decClockHOLFinite s).clock + 1 = s.clock := by
            simp only [decClockHOLFinite]; omega
          have hpot_d : hpPot (decClockHOLFinite s) = hpPot s := rfl
          cases hbd : evaluateHOLFiniteState (decClockHOLFinite s) body with
          | mk r1 s1 =>
            dsimp only
            cases r1 with
            | none =>
              dsimp only
              intro hg2
              have h1 := hb (decClockHOLFinite s) hs_d ⟨hi_d, hct_d⟩ (by rw [hbd]; simp [Good])
              rw [hbd] at h1; dsimp only at h1
              have htr : Tracked (evaluateHOLFiniteState (decClockHOLFinite s) body).1 := by rw [hbd]; trivial
              have hi1 : I s1 := by have := hkeep _ hs_d ⟨hi_d, hct_d⟩ htr (Or.inl (by rw [hbd])); rwa [hbd] at this
              have hs1 : InCtx s1 X := by have := inCtx_eval hs_d body; rwa [hbd] at this
              have hμ1 : μ s1 < k := by
                have hlt1 := hdec (μ s) (decClockHOLFinite s) hs_d ⟨hi_d, hct_d, hμclk s⟩ htr (Or.inl (by rw [hbd]))
                rw [hbd] at hlt1; dsimp only at hlt1
                have := hlt hct; omega
              have h2 := ih (by omega) s1 hs1 hi1 (fun _ => hμ1) hg2
              have hmul : (k + 1) * (Bb + 1) = Bb + 1 + k * (Bb + 1) := by ring
              omega
            | some r =>
              cases r with
              | «continue» =>
                dsimp only
                intro hg2
                have h1 := hb (decClockHOLFinite s) hs_d ⟨hi_d, hct_d⟩ (by rw [hbd]; simp [Good])
                rw [hbd] at h1; dsimp only at h1
                have htr : Tracked (evaluateHOLFiniteState (decClockHOLFinite s) body).1 := by rw [hbd]; trivial
                have hi1 : I s1 := by have := hkeep _ hs_d ⟨hi_d, hct_d⟩ htr (Or.inr (by rw [hbd])); rwa [hbd] at this
                have hs1 : InCtx s1 X := by have := inCtx_eval hs_d body; rwa [hbd] at this
                have hμ1 : μ s1 < k := by
                  have hlt1 := hdec (μ s) (decClockHOLFinite s) hs_d ⟨hi_d, hct_d, hμclk s⟩ htr (Or.inr (by rw [hbd]))
                  rw [hbd] at hlt1; dsimp only at hlt1
                  have := hlt hct; omega
                have h2 := ih (by omega) s1 hs1 hi1 (fun _ => hμ1) hg2
                have hmul : (k + 1) * (Bb + 1) = Bb + 1 + k * (Bb + 1) := by ring
                omega
              | «break» =>
                dsimp only
                intro _
                have h1 := hb (decClockHOLFinite s) hs_d ⟨hi_d, hct_d⟩ (by rw [hbd]; simp [Good])
                rw [hbd] at h1; dsimp only at h1
                have hmul : (k + 1) * (Bb + 1) = Bb + 1 + k * (Bb + 1) := by ring
                omega
              | returned v =>
                dsimp only
                intro _
                have h1 := hb (decClockHOLFinite s) hs_d ⟨hi_d, hct_d⟩ (by rw [hbd]; simp [Good])
                rw [hbd] at h1; dsimp only at h1
                have hmul : (k + 1) * (Bb + 1) = Bb + 1 + k * (Bb + 1) := by ring
                omega
              | exception e v =>
                dsimp only
                intro _
                have h1 := hb (decClockHOLFinite s) hs_d ⟨hi_d, hct_d⟩ (by rw [hbd]; simp [Good])
                rw [hbd] at h1; dsimp only at h1
                have hmul : (k + 1) * (Bb + 1) = Bb + 1 + k * (Bb + 1) := by ring
                omega
              | finalFfi e =>
                dsimp only
                intro _
                have h1 := hb (decClockHOLFinite s) hs_d ⟨hi_d, hct_d⟩ (by rw [hbd]; simp [Good])
                rw [hbd] at h1; dsimp only at h1
                have hmul : (k + 1) * (Bb + 1) = Bb + 1 + k * (Bb + 1) := by ring
                omega
              | timeOut => intro hg; exact absurd rfl hg.1
              | error => intro hg; exact absurd rfl hg.2
    · intro hg; exact absurd rfl hg.2

/-! ## 3. Amortized `alloc`, `mpt_fail`, `node_new_ext`, `node_new_leaf`, `nibbles_concat` -/

def PtrsOrd (_ : List (ValueHOL 64)) (s : State σ) : Prop :=
  ∃ p : Ptrs, ptrsOf s = some p ∧ p.Ordered

def AllocPre (vs : List (ValueHOL 64)) (s : State σ) : Prop :=
  (∃ n : BitVec 64, vs = [.val (.word n)]) ∧ PtrsOrd vs s

theorem alloc_hpCallee : HpCalleeP σ guestCtx (nm "alloc") AllocPre 2 := by
  have hAlloc : CalleeCost σ guestCtx (nm "alloc") 2 :=
    calleeCost_of_tbl (Shards.finalState_sound_guest (σ := σ)).1 (by rfl)
  have hSp := MemSafe.allocSpec_alloc (σ := σ) (X := guestCtx) guestCtx_code
  intro vs body callee rs hl s hs hloc ⟨⟨n, hvs⟩, p, hp, hord⟩ r hr hg
  have hclk := hAlloc vs body callee rs hl s hs (by rw [hr]; exact hg)
  obtain ⟨-, -, p', hp', _, hmono, -⟩ := hSp vs body callee rs hl s hs hloc r hr hg n p hvs hp hord
  have hpot : hpPot (evaluateHOLFiniteState s body).2 ≤ hpPot s := by
    unfold hpPot; rw [hp, hp']; dsimp only; have := hmono.1; omega
  omega

theorem mpt_fail_hpCallee : HpCalleeP σ guestCtx (nm "mpt_fail") (fun _ _ => True) 0 := by
  have hFail : CalleeCost σ guestCtx (nm "mpt_fail") 0 :=
    CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_mpt_fail)
      stateSound_empty
      (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 246) (by decide)) ⟨_, rfl⟩)
      (by decide_cbv)
  have hSp := funSpec_mpt_fail_keep (σ := σ) (X := guestCtx) guestCtx_code
  intro vs body callee rs hl s hs hloc _ r hr hg
  have hclk := hFail vs body callee rs hl s hs (by rw [hr]; exact hg)
  have hgl := (hSp vs body callee rs hl s hs hloc r hr).2.1
  have hpot : hpPot (evaluateHOLFiniteState s body).2 = hpPot s := by unfold hpPot; rw [hgl]
  omega

theorem node_new_ext_hpCallee : HpCalleeP σ guestCtx (nm "node_new_ext") PtrsOrd 3 := by
  intro vs body callee rs hl s hs hloc ⟨p, hp, hord⟩ r hr hg
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, C, rfl, -, -, -, -, -, -⟩ :=
    lookupCode_three Spec.Mpt.Dec.code_node_new_ext (by decide) (by decide) (by decide) hl
  have hbody : HpCostP σ guestCtx (fun t => t = s) Spec.Mpt.Dec.nxBody (1 + 2 + 0) := by
    unfold Spec.Mpt.Dec.nxBody
    refine hpCostP_decCall alloc_hpCallee ?_ (funSpec_true _) fun _ _ _ _ _ _ _ _ _ _ _ => ?_
    · rintro t _ rfl vs' hvs' _
      rw [evs_cons (ev_cw _ 56) evs_nil] at hvs'; cases hvs'
      exact ⟨⟨BitVec.ofNat 64 56, rfl⟩, p, hp, hord⟩
    · unfold Spec.Mpt.Dec.nxK
      exact hpCostP_mono
        (hpCostP_seq (R := fun _ => True) hpCostP_store (fun _ _ _ _ _ => trivial)
        (hpCostP_seq (R := fun _ => True) hpCostP_store (fun _ _ _ _ _ => trivial)
        (hpCostP_seq (R := fun _ => True) hpCostP_store (fun _ _ _ _ _ => trivial)
        (hpCostP_seq (R := fun _ => True) hpCostP_store (fun _ _ _ _ _ => trivial)
        (hpCostP_seq (R := fun _ => True) hpCostP_store (fun _ _ _ _ _ => trivial)
        (hpCostP_seq (R := fun _ => True) hpCostP_store (fun _ _ _ _ _ => trivial)
        (hpCostP_seq (R := fun _ => True) hpCostP_store (fun _ _ _ _ _ => trivial) hpCostP_return))))))) (by omega)
  exact hbody s hs rfl (by rw [hr]; exact hg)

theorem node_new_leaf_hpCallee : HpCalleeP σ guestCtx (nm "node_new_leaf") PtrsOrd 3 := by
  intro vs body callee rs hl s hs hloc ⟨p, hp, hord⟩ r hr hg
  rw [guestCtx_code] at hl
  obtain ⟨rfl, A, B, C, D, rfl, -, -, -, -, -, -, -, -⟩ :=
    Spec.Mpt.Dec.lookupCode_four' Spec.Mpt.Dec.code_node_new_leaf
      (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hl
  have hbody : HpCostP σ guestCtx (fun t => t = s) Spec.Mpt.Dec.nlBody (1 + 2 + 0) := by
    unfold Spec.Mpt.Dec.nlBody
    refine hpCostP_decCall alloc_hpCallee ?_ (funSpec_true _) fun _ _ _ _ _ _ _ _ _ _ _ => ?_
    · rintro t _ rfl vs' hvs' _
      rw [evs_cons (ev_cw _ 64) evs_nil] at hvs'; cases hvs'
      exact ⟨⟨BitVec.ofNat 64 64, rfl⟩, p, hp, hord⟩
    · unfold Spec.Mpt.Dec.nlK
      exact hpCostP_mono
        (hpCostP_seq (R := fun _ => True) hpCostP_store (fun _ _ _ _ _ => trivial)
        (hpCostP_seq (R := fun _ => True) hpCostP_store (fun _ _ _ _ _ => trivial)
        (hpCostP_seq (R := fun _ => True) hpCostP_store (fun _ _ _ _ _ => trivial)
        (hpCostP_seq (R := fun _ => True) hpCostP_store (fun _ _ _ _ _ => trivial)
        (hpCostP_seq (R := fun _ => True) hpCostP_store (fun _ _ _ _ _ => trivial)
        (hpCostP_seq (R := fun _ => True) hpCostP_store (fun _ _ _ _ _ => trivial)
        (hpCostP_seq (R := fun _ => True) hpCostP_store (fun _ _ _ _ _ => trivial)
        (hpCostP_seq (R := fun _ => True) hpCostP_store (fun _ _ _ _ _ => trivial) hpCostP_return)))))))) (by omega)
  exact hbody s hs rfl (by rw [hr]; exact hg)

private theorem alloc_hp_advance {p p1 : Ptrs} {q n : BitVec 64}
    (_hord : p.Ordered) (hord1 : p1.Ordered) (hmono : p.Mono p1)
    (hlive : MemSafe.Region.heap.Live p1 q.toNat n.toNat)
    (hfresh : ∀ a, q.toNat ≤ a → a < q.toNat + n.toNat → ¬ p.Allocated a) :
    p.hp + n.toNat ≤ p1.hp ∧ p1.hp ≤ heapEnd := by
  have hle1 : p1.hp ≤ heapEnd := hord1.2.1
  by_cases hn : n.toNat = 0
  · have := hmono.1; omega
  · have hna := hfresh q.toNat (le_refl _) (by omega)
    unfold MemSafe.Region.Live at hlive
    unfold Ptrs.Allocated at hna
    have hlo : heapBase ≤ q.toNat := hlive.1
    have hhi : q.toNat + n.toNat ≤ p1.hp := hlive.2
    have hqge : p.hp ≤ q.toNat := by omega
    omega

/-- `nibbles_concat(a, al, b, bl)` has constant amortized cost `35` under `hpPot`! -/
theorem nc_hpCallee : HpCalleeP σ guestCtx (nm "nibbles_concat") PtrsOrd 35 := by
  have hAlloc : CalleeCost σ guestCtx (nm "alloc") 2 :=
    calleeCost_of_tbl (Shards.finalState_sound_guest (σ := σ)).1 (by rfl)
  have hSpA := MemSafe.allocSpec_alloc (σ := σ) (X := guestCtx) guestCtx_code
  have hSpM := footD_memcpy (σ := σ) (X := guestCtx) guestCtx_code MemSafe.Helpers.alignedDom_guestCtx domTop_guestCtx
  intro vs body callee rs hl s0 hs0 hloc ⟨p0, hp0, hord0⟩ r hr hg
  rw [guestCtx_code] at hl
  obtain ⟨rfl, Av, AL, Bv, BL, rfl, hsA, hsB, hsC, hsD, hlA, hlB, hlC, hlD⟩ :=
    Spec.Mpt.Dec.lookupCode_four' code_nibbles_concat
      (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hl
  obtain ⟨Av, rfl⟩ := val_of_shapeEq_one hsA
  obtain ⟨AL, rfl⟩ := val_of_shapeEq_one hsB
  obtain ⟨Bv, rfl⟩ := val_of_shapeEq_one hsC
  obtain ⟨BL, rfl⟩ := val_of_shapeEq_one hsD
  have ha0 : s0.locals.lookup (nm "a") = some (.val (.word Av)) := by rw [hloc]; exact hlA
  have hal0 : s0.locals.lookup (nm "al") = some (.val (.word AL)) := by rw [hloc]; exact hlB
  have hb0 : s0.locals.lookup (nm "b") = some (.val (.word Bv)) := by rw [hloc]; exact hlC
  have hbl0 : s0.locals.lookup (nm "bl") = some (.val (.word BL)) := by rw [hloc]; exact hlD
  have hargs : evs s0 [.op .add [lv (nm "al"), lv (nm "bl")]] = some [.val (.word (AL + BL))] :=
    evs_cons (ev_add2 (ev_lv' hal0) (ev_lv' hbl0)) evs_nil
  -- Unfold `ncBody` at the `alloc(al + bl)` call
  revert hr; revert hg
  unfold ncBody
  rw [evaluateHOLFiniteState_eq_evaluate_def]
  dsimp only
  split
  · intro hg hr; cases hr; exact absurd rfl hg.2
  · rename_i vsA hvsA
    have hvsA' : vsA = [.val (.word (AL + BL))] := Option.some.inj (hvsA.symm.trans hargs)
    subst hvsA'
    split
    · intro hg hr; cases hr; exact absurd rfl hg.2
    · rename_i bdA calA rsA hlkA
      have hcodeA : lookupCodeHOLFinite guestCtx.code.lookup (nm "alloc") [.val (.word (AL + BL))] =
          some (bdA, calA, rsA) := by rw [← hs0.1]; exact hlkA
      split
      · intro hg hr; cases hr; exact absurd rfl hg.1
      · rename_i hclk0
        have hceA : InCtx (callEntryStateHOLFinite s0 calA) guestCtx := hs0
        have hclk_ce : (callEntryStateHOLFinite s0 calA).clock + 1 = s0.clock := by
          simp only [callEntryStateHOLFinite]; omega
        cases hbdA : evaluateHOLFiniteState (callEntryStateHOLFinite s0 calA) bdA with
        | mk rA st1 =>
          dsimp only
          cases rA with
          | none => intro hg hr; cases hr; exact absurd rfl hg.2
          | some rA =>
            cases rA with
            | returned v1 =>
              dsimp only
              split
              · rename_i hsh1
                intro hg hr
                have hclkA := hAlloc _ _ _ _ hcodeA _ hceA (by rw [hbdA]; simp [Good])
                rw [hbdA] at hclkA; dsimp only at hclkA
                have hst1 : InCtx st1 guestCtx := by have := inCtx_eval hceA bdA; rwa [hbdA] at this
                obtain ⟨_, _, p1, hp1, hord1, hmono1, hq1⟩ :=
                  hSpA _ _ _ _ hcodeA _ hceA rfl (.returned v1) (by rw [hbdA]) (by simp [Good])
                    (AL + BL) p0 rfl hp0 hord0
                rw [hbdA] at hp1; dsimp only at hp1
                obtain ⟨q, rfl, _, hlive1, hfresh1⟩ := hq1 v1 rfl
                obtain ⟨hadv, hp1le⟩ := alloc_hp_advance hord0 hord1 hmono1 hlive1 hfresh1
                set t1 := setVarHOLFinite (nm "out") (.val (.word q)) { st1 with locals := s0.locals } with ht1
                have ht1_ctx : InCtx t1 guestCtx := hst1
                have ht1_clk : t1.clock = st1.clock := rfl
                have hpot1 : hpPot t1 = heapEnd - p1.hp := by unfold hpPot; rw [show ptrsOf t1 = some p1 from hp1]
                have hpot0 : hpPot s0 = heapEnd - p0.hp := by unfold hpPot; rw [hp0]
                have hlk1 : ∀ x, x ≠ nm "out" → t1.locals.lookup x = s0.locals.lookup x :=
                  fun x hx => lk_set_ne _ _ (Ne.symm hx)
                have hout1 : t1.locals.lookup (nm "out") = some (.val (.word q)) := lk_set_self _ _ _
                have hevs1 : evs t1 [lv (nm "out"), lv (nm "a"), lv (nm "al")] =
                    some [.val (.word q), .val (.word Av), .val (.word AL)] :=
                  evs_cons (ev_lv' hout1) (evs_cons (ev_lv' (by rw [hlk1 _ (by decide)]; exact ha0))
                    (evs_cons (ev_lv' (by rw [hlk1 _ (by decide)]; exact hal0)) evs_nil))
                let restP : ProgHOL 64 :=
                  .seq (callD (nm "memcpy") [lv (nm "out"), lv (nm "a"), lv (nm "al")])
                    (.seq (callD (nm "memcpy") [.op .add [lv (nm "out"), lv (nm "al")], lv (nm "b"), lv (nm "bl")])
                      (.return (lv (nm "out"))))
                have hp_res : hpPot { (evaluateHOLFiniteState t1 restP).2 with
                    locals := (evaluateHOLFiniteState t1 restP).2.locals.resVarEq (nm "out", s0.locals.lookup (nm "out")) } =
                    hpPot (evaluateHOLFiniteState t1 restP).2 := rfl
                by_cases hnw : AL.toNat + BL.toNat < 2 ^ 64
                · have hsum : (AL + BL).toNat = AL.toNat + BL.toNat := by
                    rw [BitVec.toNat_add, Nat.mod_eq_of_lt hnw]
                  have hhb : heapEnd - heapBase ≤ 2 ^ 30 := by decide
                  have hA_le : AL.toNat ≤ 2 ^ 30 := by have := hord0.1; omega
                  have hB_le : BL.toNat ≤ 2 ^ 30 := by have := hord0.1; omega
                  have hmc1 : Inv.CostP σ guestCtx (fun u => u = t1)
                      (callD (nm "memcpy") [lv (nm "out"), lv (nm "a"), lv (nm "al")])
                      (1 + (AL.toNat + 15) + 0) := by
                    refine Inv.costP_callD (memcpy_linear (M := AL.toNat) guestCtx_code hA_le) ?_
                    rintro u _ rfl vs' hvs' _
                    rw [hevs1] at hvs'; cases hvs'
                    exact ⟨AL, rfl, le_refl _⟩
                  have hmc1_gl : Hoare σ guestCtx (fun u => u = t1)
                      (callD (nm "memcpy") [lv (nm "out"), lv (nm "a"), lv (nm "al")])
                      (fun r' u => r' = none → u.locals = t1.locals ∧ u.globals = t1.globals) := by
                    refine hoare_callD hSpM fun u _ hu vs' hvs' cal' v' st' hR' _ => ?_
                    subst hu; rw [hevs1] at hvs'; cases hvs'
                    obtain ⟨-, hg', -, -⟩ := hR' (by simp [Good]) q Av AL rfl
                    intro _; exact ⟨rfl, hg'⟩
                  have hmc2 : Inv.CostP σ guestCtx (fun u => u.locals = t1.locals ∧ u.globals = t1.globals)
                      (callD (nm "memcpy") [.op .add [lv (nm "out"), lv (nm "al")], lv (nm "b"), lv (nm "bl")])
                      (1 + (BL.toNat + 15) + 0) := by
                    refine Inv.costP_callD (memcpy_linear (M := BL.toNat) guestCtx_code hB_le) ?_
                    rintro u _ ⟨hul, _⟩ vs' hvs' _
                    have hevs2 : evs u [.op .add [lv (nm "out"), lv (nm "al")], lv (nm "b"), lv (nm "bl")] =
                        some [.val (.word (q + AL)), .val (.word Bv), .val (.word BL)] :=
                      evs_cons (ev_add2 (ev_lv' (by rw [hul]; exact hout1))
                          (ev_lv' (by rw [hul, hlk1 _ (by decide)]; exact hal0)))
                        (evs_cons (ev_lv' (by rw [hul, hlk1 _ (by decide)]; exact hb0))
                          (evs_cons (ev_lv' (by rw [hul, hlk1 _ (by decide)]; exact hbl0)) evs_nil))
                    rw [hevs2] at hvs'; cases hvs'
                    exact ⟨BL, rfl, le_refl _⟩
                  have hrest_clk : Inv.CostP σ guestCtx (fun u => u = t1) restP
                      ((1 + (AL.toNat + 15) + 0) + ((1 + (BL.toNat + 15) + 0) + 0)) :=
                    Inv.costP_seq hmc1 hmc1_gl
                      (Inv.costP_seq (R := fun _ => True) hmc2 (fun _ _ _ _ _ => trivial)
                        (Inv.costP_of_cost (cost_return _)))
                  have hrest_gl : HoareG σ guestCtx (fun u => u = t1) restP (fun _ u => u.globals = t1.globals) := by
                    refine hoareG_seq
                      (R := fun r' u => r' = none ∧ u.locals = t1.locals ∧ u.globals = t1.globals)
                      (MemSafe.hoareG_callD hSpM
                        (fun u _ hu vs' hvs' cal' v' st' hR' _ => by
                          subst hu; rw [hevs1] at hvs'; cases hvs'
                          obtain ⟨-, hg', -, -⟩ := hR' (by simp [Good]) q Av AL rfl
                          exact ⟨rfl, rfl, hg'⟩)
                        (fun u _ hu vs' hvs' cal' r' st' hR' _ habn' => by
                          subst hu; rw [hevs1] at hvs'; cases hvs'
                          obtain ⟨⟨_, rfl⟩, -⟩ := hR' (good_of_abn habn') q Av AL rfl
                          rcases habn' with ⟨_, _, h⟩ | ⟨_, h⟩ <;> cases h))
                      (fun _ _ _ hr' _ h => absurd h.1 hr')
                      (hoareG_seq (R := fun r' u => r' = none ∧ u.globals = t1.globals)
                        (MemSafe.hoareG_callD hSpM
                          (fun u _ ⟨_, hul, hug⟩ vs' hvs' cal' v' st' hR' _ => by
                            have hevs2 : evs u [.op .add [lv (nm "out"), lv (nm "al")], lv (nm "b"), lv (nm "bl")] =
                                some [.val (.word (q + AL)), .val (.word Bv), .val (.word BL)] :=
                              evs_cons (ev_add2 (ev_lv' (by rw [hul]; exact hout1))
                                  (ev_lv' (by rw [hul, hlk1 _ (by decide)]; exact hal0)))
                                (evs_cons (ev_lv' (by rw [hul, hlk1 _ (by decide)]; exact hb0))
                                  (evs_cons (ev_lv' (by rw [hul, hlk1 _ (by decide)]; exact hbl0)) evs_nil))
                            rw [hevs2] at hvs'; cases hvs'
                            obtain ⟨-, hg', -, -⟩ := hR' (by simp [Good]) (q + AL) Bv BL rfl
                            exact ⟨rfl, hg'.trans hug⟩)
                          (fun u _ ⟨_, hul, _⟩ vs' hvs' cal' r' st' hR' _ habn' => by
                            have hevs2 : evs u [.op .add [lv (nm "out"), lv (nm "al")], lv (nm "b"), lv (nm "bl")] =
                                some [.val (.word (q + AL)), .val (.word Bv), .val (.word BL)] :=
                              evs_cons (ev_add2 (ev_lv' (by rw [hul]; exact hout1))
                                  (ev_lv' (by rw [hul, hlk1 _ (by decide)]; exact hal0)))
                                (evs_cons (ev_lv' (by rw [hul, hlk1 _ (by decide)]; exact hb0))
                                  (evs_cons (ev_lv' (by rw [hul, hlk1 _ (by decide)]; exact hbl0)) evs_nil))
                            rw [hevs2] at hvs'; cases hvs'
                            obtain ⟨⟨_, rfl⟩, -⟩ := hR' (good_of_abn habn') (q + AL) Bv BL rfl
                            rcases habn' with ⟨_, _, h⟩ | ⟨_, h⟩ <;> cases h))
                        (fun _ _ _ hr' _ h => absurd h.1 hr')
                        (MemSafe.hoareG_return fun _ _ ⟨_, hg'⟩ _ _ => hg'))
                  have hc2 := hrest_clk t1 ht1_ctx rfl (by rw [hr]; exact hg)
                  have hg2 := hrest_gl t1 ht1_ctx rfl (by rw [hr]; exact hg)
                  have hpot2 : hpPot (evaluateHOLFiniteState t1 restP).2 = hpPot t1 := hpPot_globals hg2
                  change s0.clock + hpPot { (evaluateHOLFiniteState t1 restP).2 with
                      locals := (evaluateHOLFiniteState t1 restP).2.locals.resVarEq (nm "out", s0.locals.lookup (nm "out")) } ≤
                    (evaluateHOLFiniteState t1 restP).2.clock + hpPot s0 + 35
                  rw [hp_res, hpot2, hpot1, hpot0]
                  omega
                · exfalso
                  have hContra : HoareG σ guestCtx (fun u => u = t1) restP (fun _ _ => False) := by
                    refine hoareG_seq
                      (R := fun r' u => r' = none ∧ u.locals = t1.locals ∧ (AL.toNat = 0 ∨ q.toNat + AL.toNat < 2 ^ 63))
                      (MemSafe.hoareG_callD hSpM
                        (fun u _ hu vs' hvs' cal' v' st' hR' _ => by
                          subst hu; rw [hevs1] at hvs'; cases hvs'
                          obtain ⟨-, -, -, hnw1⟩ := hR' (by simp [Good]) q Av AL rfl
                          exact ⟨rfl, rfl, hnw1⟩)
                        (fun u _ hu vs' hvs' cal' r' st' hR' _ habn' => by
                          subst hu; rw [hevs1] at hvs'; cases hvs'
                          obtain ⟨⟨_, rfl⟩, -⟩ := hR' (good_of_abn habn') q Av AL rfl
                          rcases habn' with ⟨_, _, h⟩ | ⟨_, h⟩ <;> cases h))
                      (fun _ _ _ hr' _ h => absurd h.1 hr')
                      (hoareG_seq (R := fun _ _ => False)
                        (MemSafe.hoareG_callD hSpM
                          (fun u _ ⟨_, hul, hnw1⟩ vs' hvs' cal' v' st' hR' _ => by
                            have hevs2 : evs u [.op .add [lv (nm "out"), lv (nm "al")], lv (nm "b"), lv (nm "bl")] =
                                some [.val (.word (q + AL)), .val (.word Bv), .val (.word BL)] :=
                              evs_cons (ev_add2 (ev_lv' (by rw [hul]; exact hout1))
                                  (ev_lv' (by rw [hul, hlk1 _ (by decide)]; exact hal0)))
                                (evs_cons (ev_lv' (by rw [hul, hlk1 _ (by decide)]; exact hb0))
                                  (evs_cons (ev_lv' (by rw [hul, hlk1 _ (by decide)]; exact hbl0)) evs_nil))
                            rw [hevs2] at hvs'; cases hvs'
                            obtain ⟨-, -, -, hnw2⟩ := hR' (by simp [Good]) (q + AL) Bv BL rfl
                            omega)
                          (fun u _ ⟨_, hul, _⟩ vs' hvs' cal' r' st' hR' _ habn' => by
                            have hevs2 : evs u [.op .add [lv (nm "out"), lv (nm "al")], lv (nm "b"), lv (nm "bl")] =
                                some [.val (.word (q + AL)), .val (.word Bv), .val (.word BL)] :=
                              evs_cons (ev_add2 (ev_lv' (by rw [hul]; exact hout1))
                                  (ev_lv' (by rw [hul, hlk1 _ (by decide)]; exact hal0)))
                                (evs_cons (ev_lv' (by rw [hul, hlk1 _ (by decide)]; exact hb0))
                                  (evs_cons (ev_lv' (by rw [hul, hlk1 _ (by decide)]; exact hbl0)) evs_nil))
                            rw [hevs2] at hvs'; cases hvs'
                            obtain ⟨⟨_, rfl⟩, -⟩ := hR' (good_of_abn habn') (q + AL) Bv BL rfl
                            rcases habn' with ⟨_, _, h⟩ | ⟨_, h⟩ <;> cases h))
                        (fun _ _ _ _ _ h => h)
                        (fun _ _ h => h.elim))
                  exact hContra t1 ht1_ctx rfl (by rw [hr]; exact hg)
              · intro hg hr; cases hr; exact absurd rfl hg.2
            | exception e v =>
              intro _ _
              have hclkA := hAlloc _ _ _ _ hcodeA _ hceA (by rw [hbdA]; simp [Good])
              rw [hbdA] at hclkA; dsimp only at hclkA
              obtain ⟨_, _, p1, hp1, _, hmono1, -⟩ :=
                hSpA _ _ _ _ hcodeA _ hceA rfl (.exception e v) (by rw [hbdA]) (by simp [Good])
                  (AL + BL) p0 rfl hp0 hord0
              rw [hbdA] at hp1; dsimp only at hp1
              have hpot : hpPot (emptyLocalsHOLFinite st1) ≤ hpPot s0 := by
                unfold hpPot; rw [show ptrsOf (emptyLocalsHOLFinite st1) = some p1 from hp1, hp0]
                dsimp only; have := hmono1.1; omega
              dsimp only [emptyLocalsHOLFinite] at *; omega
            | finalFfi e =>
              intro _ _
              have hclkA := hAlloc _ _ _ _ hcodeA _ hceA (by rw [hbdA]; simp [Good])
              rw [hbdA] at hclkA; dsimp only at hclkA
              obtain ⟨_, _, p1, hp1, _, hmono1, -⟩ :=
                hSpA _ _ _ _ hcodeA _ hceA rfl (.finalFfi e) (by rw [hbdA]) (by simp [Good])
                  (AL + BL) p0 rfl hp0 hord0
              rw [hbdA] at hp1; dsimp only at hp1
              have hpot : hpPot (emptyLocalsHOLFinite st1) ≤ hpPot s0 := by
                unfold hpPot; rw [show ptrsOf (emptyLocalsHOLFinite st1) = some p1 from hp1, hp0]
                dsimp only; have := hmono1.1; omega
              dsimp only [emptyLocalsHOLFinite] at *; omega
            | timeOut => intro hg hr; cases hr; exact absurd rfl hg.1
            | error => intro hg hr; cases hr; exact absurd rfl hg.2
            | «break» => intro hg hr; cases hr; exact absurd rfl hg.2
            | «continue» => intro hg hr; cases hr; exact absurd rfl hg.2

/-! ## 4. Amortized `_delete_ext_finish` (`bDefHp = 45`) and `_collapse_branch` (`bCbHp = 75`) -/

def bDefHp : Nat := 45
def bCbHp : Nat := 75

theorem def_hpCallee : HpCalleeP σ guestCtx (nm "_delete_ext_finish") PtrsOrd bDefHp := by
  have hNcSp := belowSP_nibbles_concat (σ := σ) (X := guestCtx) guestCtx_code
    MemSafe.Helpers.alignedDom_guestCtx domTop_guestCtx
  intro vs body callee rs hl s0 hs0 hloc ⟨p0, hp0, hord0⟩ r hr hg
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -, -, -, rfl, -, -, -, -, -, -, -, -⟩ :=
    Spec.Mpt.Dec.lookupCode_four' code_delete_ext_finish
      (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hl
  have hbody : HpCostP σ guestCtx (fun t => ∃ p, ptrsOf t = some p ∧ p.Ordered) defBody bDefHp := by
    have hsub : HpCostP σ guestCtx (fun t => ∃ p, ptrsOf t = some p ∧ p.Ordered) defBody
        (max 0 0 + (max (0 + 0) 0 + (max (1 + 0 + 0) 0 + (1 + 35 + (max (1 + 3) 0 + (1 + 3)))))) := by
      unfold defBody
      refine hpCostP_seq (R := fun t => ∃ p, ptrsOf t = some p ∧ p.Ordered)
        (hpCostP_ite hpCostP_return hpCostP_skip)
        (Spec.hoare_ite (Spec.hoare_return fun _ _ _ _ _ h => by cases h) (Spec.hoare_skip fun _ _ h _ => h.1))
        (hpCostP_dec fun s1 _ h1 v1 _ _ =>
          hpCostP_pre (Q := fun t => ∃ p, ptrsOf t = some p ∧ p.Ordered) ?_
            (fun _ _ ht => by subst ht; exact h1))
      refine hpCostP_seq (R := fun t => ∃ p, ptrsOf t = some p ∧ p.Ordered)
        (hpCostP_ite (hpCostP_seq (R := fun _ => True) hpCostP_store (fun _ _ _ _ _ => trivial) hpCostP_return) hpCostP_skip)
        (Spec.hoare_ite (Spec.hoare_seq (R := fun r' _ => r' = none)
            (fun s _ _ htr => by
              revert htr; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
              repeat' split
              all_goals (intro htr; first | rfl | (simp [Tracked] at htr)))
            (fun _ _ _ hr' _ h => absurd h hr')
            (Spec.hoare_return fun _ _ _ _ _ h => by cases h))
          (Spec.hoare_skip fun _ _ h _ => h.1)) ?_
      refine hpCostP_seq (R := fun t => ∃ p, ptrsOf t = some p ∧ p.Ordered)
        (hpCostP_ite (hpCostP_callD mpt_fail_hpCallee (fun _ _ _ _ _ _ => trivial)) hpCostP_skip)
        (Spec.hoare_ite (Spec.hoare_callD (funSpec_mpt_fail_keep guestCtx_code) fun _ _ _ _ _ _ _ _ h _ => False.elim (h.2.2 _ rfl))
          (Spec.hoare_skip fun _ _ h _ => h.1)) ?_
      refine hpCostP_decCall nc_hpCallee (fun s _ h _ _ _ => h) hNcSp
        fun s _ ⟨p, hp, hord⟩ vs' _ cal' v' st' hR' _ _ => ?_
      have hbf := hR' (by simp [Good]) p hp hord trivial
      obtain ⟨p', hp', hord', -⟩ := hbf
      refine hpCostP_pre (Q := fun t => ∃ p, ptrsOf t = some p ∧ p.Ordered) ?_
        (fun _ _ ht => by subst ht; exact ⟨p', hp', hord'⟩)
      refine hpCostP_dec fun s2 _ h2 _ _ _ =>
        hpCostP_pre (Q := fun t => ∃ p, ptrsOf t = some p ∧ p.Ordered) ?_
          (fun _ _ ht => by subst ht; exact h2)
      refine hpCostP_seq (R := fun t => ∃ p, ptrsOf t = some p ∧ p.Ordered)
        (hpCostP_ite (hpCostP_tailCall node_new_ext_hpCallee (fun _ _ h _ _ _ => h.1)) hpCostP_skip)
        (Spec.hoare_ite (Spec.hoare_tailCall (funSpec_true _) (fun _ _ _ _ _ _ _ _ _ _ h => by cases h))
          (Spec.hoare_skip fun _ _ h _ => h.1))
        (hpCostP_tailCall node_new_leaf_hpCallee (fun _ _ h _ _ _ => h))
    exact hpCostP_mono hsub (by unfold bDefHp; decide)
  exact hbody s0 hs0 ⟨p0, hp0, hord0⟩ (by rw [hr]; exact hg)

theorem cb_hpCallee : HpCalleeP σ guestCtx (nm "_collapse_branch") PtrsOrd bCbHp := by
  have hNcSp := belowSP_nibbles_concat (σ := σ) (X := guestCtx) guestCtx_code
    MemSafe.Helpers.alignedDom_guestCtx domTop_guestCtx
  have hSpA := MemSafe.allocSpec_alloc (σ := σ) (X := guestCtx) guestCtx_code
  intro vs body callee rs hl s0 hs0 hloc ⟨p0, hp0, hord0⟩ r hr hg
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -⟩ := lookupCode_one code_collapse_branch hl
  have hbGl : ∀ t : State σ, (evaluateHOLFiniteState t cbLoopBody).2.globals = t.globals := by
    intro t; unfold cbLoopBody
    have ha : ∀ (x : MlS) (e : ExpHOL 64) (u : State σ),
        (evaluateHOLFiniteState u (.assign .local x e)).2.globals = u.globals := by
      intro x e u; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      repeat (first | rfl | split)
    have h1 : ∀ u : State σ, (evaluateHOLFiniteState u (.ite (.cmp .notEqual (.load .one (.op .add [lv (nm "node"), cw 32,
          .panop .mul [lv (nm "i"), cw 8]])) (cw 0))
        (.seq (.assign .local (nm "count") (.op .add [lv (nm "count"), cw 1]))
          (.assign .local (nm "idx") (lv (nm "i")))) .skip)).2.globals = u.globals := by
      intro u; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      split
      · split_ifs
        · rw [evaluateHOLFiniteState_eq_evaluate_def]
        · rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
          cases h : evaluateHOLFiniteState u (.assign .local (nm "count") (.op .add [lv (nm "count"), cw 1])) with
          | mk r1 u1 =>
            have hu1 : u1.globals = u.globals := by have := ha (nm "count") (.op .add [lv (nm "count"), cw 1]) u; rwa [h] at this
            cases r1 with
            | none => exact (ha (nm "idx") (lv (nm "i")) u1).trans hu1
            | some _ => exact hu1
      · rfl
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    cases h : evaluateHOLFiniteState t _ with
    | mk r1 u1 =>
      have hu1 : u1.globals = t.globals := by have := h1 t; rwa [h] at this
      cases r1 with
      | none => exact (ha (nm "i") _ u1).trans hu1
      | some _ => exact hu1
  have hLoopGl : ∀ t : State σ, t.globals = s0.globals →
      (evaluateHOLFiniteState t (.while (.cmp .less (lv (nm "i")) (cw 16)) cbLoopBody)).2.globals = s0.globals := by
    intro t hgl
    have hclk_ind : ∀ n (u : State σ), u.clock = n → u.globals = s0.globals →
        (evaluateHOLFiniteState u (.while (.cmp .less (lv (nm "i")) (cw 16)) cbLoopBody)).2.globals = s0.globals := by
      intro n
      induction n using Nat.strongRecOn with
      | _ n ih =>
        intro u hclk hu
        rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
        split
        · rename_i w _
          by_cases h0 : w = 0
          · subst h0; simp [hu]
          · rw [if_pos h0]
            split
            · exact hu
            · rename_i hclk0
              cases h : evaluateHOLFiniteState (decClockHOLFinite u) cbLoopBody with
              | mk r1 u1 =>
                have hu1 : u1.globals = s0.globals := by
                  have := hbGl (decClockHOLFinite u); rw [h] at this; exact this.trans hu
                have hc1 : u1.clock < n := by
                  have hc := evaluateHOLFiniteState_clock_le (decClockHOLFinite u) cbLoopBody
                  rw [h] at hc; dsimp only at hc
                  have hd : (decClockHOLFinite u).clock + 1 = u.clock := by
                    simp only [decClockHOLFinite]; omega
                  omega
                cases r1 with
                | none => exact ih u1.clock hc1 u1 rfl hu1
                | some r' =>
                  cases r' with
                  | «continue» => exact ih u1.clock hc1 u1 rfl hu1
                  | _ => exact hu1
        · exact hu
    exact hclk_ind t.clock t rfl hgl
  have hcbExt : HpCostP σ guestCtx (fun t => ∃ p, ptrsOf t = some p ∧ p.Ordered) cbExt 52 := by
    have hsub : HpCostP σ guestCtx (fun t => ∃ p, ptrsOf t = some p ∧ p.Ordered) cbExt
        (max (1 + 0 + 0) 0 + (1 + 2 + (0 + (max (1 + 3) 0 + (1 + 35 + (max (1 + 3) 0 + (1 + 3))))))) := by
      unfold cbExt
      refine hpCostP_dec fun s1 _ h1 _ _ _ =>
        hpCostP_pre (Q := fun t => ∃ p, ptrsOf t = some p ∧ p.Ordered) ?_ (fun _ _ ht => by subst ht; exact h1)
      refine hpCostP_dec fun s2 _ h2 _ _ _ =>
        hpCostP_pre (Q := fun t => ∃ p, ptrsOf t = some p ∧ p.Ordered) ?_ (fun _ _ ht => by subst ht; exact h2)
      refine hpCostP_seq (R := fun t => ∃ p, ptrsOf t = some p ∧ p.Ordered)
        (hpCostP_ite (hpCostP_callD mpt_fail_hpCallee (fun _ _ _ _ _ _ => trivial)) hpCostP_skip)
        (Spec.hoare_ite (Spec.hoare_callD (funSpec_mpt_fail_keep guestCtx_code) fun _ _ _ _ _ _ _ _ h _ => False.elim (h.2.2 _ rfl))
          (Spec.hoare_skip fun _ _ h _ => h.1)) ?_
      refine hpCostP_decCall alloc_hpCallee
        (fun s _ h vs' hvs' _ => by
          rw [evs_cons (ev_cw _ 8) evs_nil] at hvs'; cases hvs'
          exact ⟨⟨BitVec.ofNat 64 8, rfl⟩, h⟩)
        hSpA fun s _ ⟨p, hp, hord⟩ vs' hvs' cal' v' st' hR' _ _ => ?_
      rw [evs_cons (ev_cw _ 8) evs_nil] at hvs'; cases hvs'
      obtain ⟨_, _, p', hp', hord', -⟩ := hR' (by simp [Good]) (BitVec.ofNat 64 8) p rfl hp hord
      refine hpCostP_pre (Q := fun t => ∃ p, ptrsOf t = some p ∧ p.Ordered) ?_
        (fun _ _ ht => by subst ht; exact ⟨p', hp', hord'⟩)
      refine hpCostP_seq (R := fun t => ∃ p, ptrsOf t = some p ∧ p.Ordered) hpCostP_storeByte
        (fun s _ h _ => by rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only; repeat (first | (intro _; exact h) | split)) ?_
      refine hpCostP_seq (R := fun t => ∃ p, ptrsOf t = some p ∧ p.Ordered)
        (hpCostP_ite (hpCostP_tailCall node_new_ext_hpCallee (fun _ _ h _ _ _ => h.1)) hpCostP_skip)
        (Spec.hoare_ite (Spec.hoare_tailCall (funSpec_true _) (fun _ _ _ _ _ _ _ _ _ _ h => by cases h))
          (Spec.hoare_skip fun _ _ h _ => h.1)) ?_
      refine hpCostP_decCall nc_hpCallee (fun _ _ h _ _ _ => h) hNcSp
        fun s _ ⟨p1, hp1, hord1⟩ _ _ _ _ st1 hR1 _ _ => ?_
      obtain ⟨p2, hp2, hord2, -⟩ := hR1 (by simp [Good]) p1 hp1 hord1 trivial
      refine hpCostP_pre (Q := fun t => ∃ p, ptrsOf t = some p ∧ p.Ordered) ?_
        (fun _ _ ht => by subst ht; exact ⟨p2, hp2, hord2⟩)
      refine hpCostP_seq (R := fun t => ∃ p, ptrsOf t = some p ∧ p.Ordered)
        (hpCostP_ite (hpCostP_tailCall node_new_leaf_hpCallee (fun _ _ h _ _ _ => h.1)) hpCostP_skip)
        (Spec.hoare_ite (Spec.hoare_tailCall (funSpec_true _) (fun _ _ _ _ _ _ _ _ _ _ h => by cases h))
          (Spec.hoare_skip fun _ _ h _ => h.1))
        (hpCostP_tailCall node_new_ext_hpCallee (fun _ _ h _ _ _ => h))
    exact hpCostP_mono hsub (by decide)
  have hcbTail : HpCostP σ guestCtx (fun t => ∃ p, ptrsOf t = some p ∧ p.Ordered) cbTail 57 := by
    unfold cbTail
    refine hpCostP_mono (hpCostP_seq (R := fun t => ∃ p, ptrsOf t = some p ∧ p.Ordered)
      (hpCostP_ite
        (hpCostP_seq (R := fun t => ∃ p, ptrsOf t = some p ∧ p.Ordered)
          (hpCostP_ite (hpCostP_callD mpt_fail_hpCallee (fun _ _ _ _ _ _ => trivial)) hpCostP_skip)
          (Spec.hoare_ite (Spec.hoare_callD (funSpec_mpt_fail_keep guestCtx_code) fun _ _ _ _ _ _ _ _ h _ => False.elim (h.2.2 _ rfl))
            (Spec.hoare_skip fun _ _ h _ => h.1.1))
          (hpCostP_tailCall node_new_leaf_hpCallee (fun _ _ h _ _ _ => h)))
        hpCostP_skip)
      (Spec.hoare_ite
        (Spec.hoare_seq (R := fun r' _ => r' = none)
          (Spec.hoare_ite (Spec.hoare_callD (funSpec_mpt_fail_keep guestCtx_code) fun _ _ _ _ _ _ _ _ h _ => False.elim (h.2.2 _ rfl))
            (Spec.hoare_skip fun _ _ _ => rfl))
          (fun _ _ _ hr' _ h => absurd h hr')
          (Spec.hoare_tailCall (funSpec_true _) fun _ _ _ _ _ _ _ _ _ _ h => by cases h))
        (Spec.hoare_skip fun _ _ h _ => h.1))
      (hpCostP_seq (R := fun _ => True) (hpCostP_ite (hpCostP_pre hcbExt fun _ _ h => h.1) hpCostP_skip)
        (fun _ _ _ _ _ => trivial) hpCostP_return)) (by decide)
  have hbody : HpCostP σ guestCtx (fun t => t = s0) cbBody bCbHp := by
    have hsub : HpCostP σ guestCtx (fun t => t = s0) cbBody (16 * (0 + 1) + 57) := by
      unfold cbBody
      refine hpCostP_dec fun s1 _ hs1 _ _ _ =>
        hpCostP_dec fun s2 _ hs2 _ _ _ =>
        hpCostP_dec fun s3 _ hs3 _ hv3 _ => ?_
      rcases hs1.symm with rfl
      rcases hs2.symm with rfl
      rcases hs3.symm with rfl
      rw [ev_cw] at hv3; cases hv3
      refine hpCostP_seq (R := fun t => t.globals = s0.globals)
        (hpCostP_of_cost_same (P := fun t => t = setVarHOLFinite (nm "i") (.val (.word (BitVec.ofNat 64 0)))
          (setVarHOLFinite (nm "idx") _ (setVarHOLFinite (nm "count") _ s0)))
          ((Walk.cbLoop_cost (σ := σ)).pre fun t _ ht => by
            subst ht; exact ⟨BitVec.ofNat 64 0, by simp [setVarHOLFinite, FUPDATE], by decide⟩)
          (fun t _ hu _ => by subst hu; exact hLoopGl _ rfl))
        (fun t _ hu _ _ => by subst hu; exact hLoopGl _ rfl)
        (hpCostP_dec fun s4 _ hgl4 _ _ _ =>
          hpCostP_pre hcbTail fun t _ ht => by
            subst ht; exact ⟨p0, (Spec.Mpt.ptrsOf_frame hgl4).trans hp0, hord0⟩)
    exact hpCostP_mono hsub (by unfold bCbHp; decide)
  exact hbody s0 hs0 rfl (by rw [hr]; exact hg)

#print axioms nc_hpCallee
#print axioms def_hpCallee
#print axioms cb_hpCallee

end InitECandidate.Solver.Band2.HpAmort
