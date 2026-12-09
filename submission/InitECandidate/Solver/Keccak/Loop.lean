import InitECandidate.Solver.Spec.Inv.CostI
import InitECandidate.Solver.SourceCost.CounterLoops

/-!
# Constant-bound counter loops with a step `k`

`while (i < c) body` with a constant `c`, a body that steps `i` by a constant `k ≥ 1`, and an entry counter
`i < c + k` (with `c + k < 2^63`): the measure `c + k - i` drops by `k` per iteration, so at most `c + k + 1`
iterations (`costP_while_inc_constK`). `loopInitK_cost`: the all-states form after `var i = 0`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.Keccak
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type} {X : Ctx 64}

private theorem cond_var_const {s : PanSemStateFiniteExact 64 σ} {i : MlS} {c : BitVec 64}
    (h : CondTrue s (.cmp .less (.var .local i) (.const c))) :
    ∃ v : BitVec 64, s.locals.lookup i = some (.val (.word v)) ∧
      Compiler.Encoders.Asm.wordCmpHOL .less v c = true := by
  obtain ⟨w, hw, hne⟩ := h
  simp only [evalHOLFinite, evalHOLExact] at hw
  split at hw
  · rename_i l r hl hr
    simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hr
    subst hr
    refine ⟨l, hl, ?_⟩
    simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hw
    cases hc : Compiler.Encoders.Asm.wordCmpHOL .less l c
    · rw [hc] at hw; simp at hw; exact absurd hw.symm hne
    · rfl
  · simp at hw

theorem costP_while_inc_constK {I : PanSemStateFiniteExact 64 σ → Prop} {i : MlS} {c : BitVec 64} {k : Nat}
    {body : ProgHOL 64} {B : Nat} (hk1 : 1 ≤ k) (hc : c.toNat + k < 2 ^ 63)
    (hclk : ∀ s, I s → I (decClockHOLFinite s))
    (hbody : Inv.CostP σ X (fun s => I s ∧ CondTrue s (.cmp .less (.var .local i) (.const c))) body B)
    (hinv : Hoare σ X (fun s => I s ∧ CondTrue s (.cmp .less (.var .local i) (.const c))) body
      (fun r t => r = none → I t))
    (hnc : NoCont σ body) (hs : Steps σ i (· + BitVec.ofNat 64 k) body) :
    Inv.CostP σ X (fun s => I s ∧ ∃ w : BitVec 64, s.locals.lookup i = some (.val (.word w)) ∧
        w.toNat < c.toNat + k)
      (.while (.cmp .less (.var .local i) (.const c)) body) ((c.toNat + k + 1) * (B + 1)) := by
  let μ : PanSemStateFiniteExact 64 σ → Nat := fun s =>
    match s.locals.lookup i with
    | some (.val (.word w)) => c.toNat + k - w.toNat
    | _ => 0
  have key : ∀ s : PanSemStateFiniteExact 64 σ, CondTrue s (.cmp .less (.var .local i) (.const c)) →
      ∀ w : BitVec 64, s.locals.lookup i = some (.val (.word w)) → w.toNat < c.toNat + k →
      w.toNat < c.toNat := by
    intro s hcond w hw hle
    obtain ⟨v, hv, hlt⟩ := cond_var_const hcond
    rw [hw] at hv
    simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hv
    subst hv
    simp only [Compiler.Encoders.Asm.wordCmpHOL, Compiler.Encoders.Asm.holAsmSignedLess] at hlt
    have h1 : w.toNat < 2 ^ (64 - 1) := by show w.toNat < 2 ^ 63; omega
    have h2 : c.toNat < 2 ^ (64 - 1) := by show c.toNat < 2 ^ 63; omega
    simp only [h1, h2, if_true, decide_eq_true_eq] at hlt
    exact hlt
  have hsucc : ∀ w : BitVec 64, w.toNat < c.toNat → (w + BitVec.ofNat 64 k).toNat = w.toNat + k := by
    intro w hw
    rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (a := k) (by omega), Nat.mod_eq_of_lt (by omega)]
  refine Inv.costP_while (I := fun s => I s ∧ ∃ w : BitVec 64, s.locals.lookup i = some (.val (.word w)) ∧
        w.toNat < c.toNat + k) μ (c.toNat + k) (fun s ⟨h, w, hw, hle⟩ => ⟨hclk s h, w, hw, hle⟩)
    (fun s => rfl) (hbody.pre (fun s _ h => ⟨h.1.1, h.2⟩)) ?_ ?_ ?_
  · intro s hs0 hp ht hr
    rcases hr with h | h
    · refine ⟨hinv s hs0 ⟨hp.1.1, hp.2⟩ ht h, ?_⟩
      obtain ⟨w, hw, hle⟩ := hp.1.2
      have hlt := key s hp.2 w hw hle
      refine ⟨w + BitVec.ofNat 64 k, ?_, by rw [hsucc w hlt]; omega⟩
      exact hs s w hw (Or.inl h)
    · exact absurd h (hnc s)
  · intro s _ hp _
    simp only [μ]
    split
    · exact Nat.sub_le _ _
    · exact Nat.zero_le _
  · intro k' s hs0 ⟨⟨hI, w, hw, hle⟩, hcond, hk⟩ ht hexit
    have hlt := key s hcond w hw hle
    have hafter := hs s w hw (by rcases hexit with h | h; exact Or.inl h; exact Or.inr h)
    subst hk
    simp only [μ, hafter, hw, hsucc w hlt]
    omega

theorem steps_add_k (i : MlS) (k : Nat) :
    Steps σ i (· + BitVec.ofNat 64 k) (.assign .local i (.op .add [.var .local i, cw k]) : ProgHOL 64) := by
  intro s v hv _
  rw [evaluateHOLFiniteState_eq_evaluate_def]
  simp [cw, evalHOLExact, evalListHOLExact, hv, wordOpHOL, wordOp, valueIsWord, valueWord,
    isValidValueHOLFinite, lookupKvarHOLFinite, setKvarHOLFinite, shapeOfHOLExact, shapeEqHOL,
    setVarHOLFinite, FUPDATE]

/-- `var i = 0; while i < c { body }; tail`, the body stepping `i` by `k`: `(c + k + 1) (B + 1) + Bt`. -/
theorem loopInitK_cost {i : MlS} {c : BitVec 64} {k : Nat} {body tail : ProgHOL 64} {B Bt : Nat}
    (hk1 : 1 ≤ k) (hc : c.toNat + k < 2 ^ 63) (hb : Cost σ X body B) (hnc : NoCont σ body)
    (hs : Steps σ i (· + BitVec.ofNat 64 k) body) (ht : Cost σ X tail Bt) :
    Cost σ X (.dec i .one (cw 0) (.seq (.while (.cmp .less (.var .local i) (.const c)) body) tail))
      ((c.toNat + k + 1) * (B + 1) + Bt) := by
  refine Inv.cost_of_costP_true (Inv.costP_dec fun s _ _ v hv _ => ?_)
  rw [ev_cw] at hv; cases hv
  have hw := costP_while_inc_constK (X := X) (I := fun _ => True) (i := i) hk1 hc
    (fun _ _ => trivial) (Inv.costP_of_cost hb) (fun _ _ _ _ _ => trivial) hnc hs
  refine Inv.CostP.pre (Inv.costP_seq (R := fun _ => True) hw (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost ht)) ?_
  rintro t _ rfl
  exact ⟨trivial, BitVec.ofNat 64 0, lk_set_self _ _ _, by simp; omega⟩

end InitECandidate.Solver.Keccak
