import InitECandidate.Solver.SourceCost.CounterLoops
import InitECandidate.Solver.Spec.Inv.CostI
import InitECandidate.Solver.Spec.P256Fold
import InitECandidate.Solver.Improvements.BoundedCountdown

/-!
# Unsigned count-up loops with a bounded exit index

`costP_while_inc_lowerB`: `while (i <+ e) body` where the body steps `i` by one, keeps an invariant `I`, and
whenever the condition holds the counter is below a natural bound `C < 2^64` (`hlt`). From an entry state with
`i ≤ C` the loop runs at most `C + 1` iterations, instead of the `2^64 + 1` of `Band7.costP_while_inc_lower`.

`costP_while_inc_lowerC` specialises `e` to a constant word `c`, and `costP_while_inc_lowerV` to a local `n`
whose value the invariant pins below `C`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.Divm
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type} {X : Ctx 64}

theorem costP_while_inc_lowerB {I : PanSemStateFiniteExact 64 σ → Prop} {i : MlS} {e : ExpHOL 64}
    {body : ProgHOL 64} {B C : Nat} (hC : C < 2 ^ 64)
    (hclk : ∀ s, I s → I (decClockHOLFinite s))
    (hbody : Inv.CostP σ X (fun s => I s ∧ CondTrue s (.cmp .lower (.var .local i) e)) body B)
    (hinv : Hoare σ X (fun s => I s ∧ CondTrue s (.cmp .lower (.var .local i) e)) body
      (fun r t => r = none → I t))
    (hnc : NoCont σ body) (hs : Steps σ i (· + 1) body)
    (hlt : ∀ s, I s → CondTrue s (.cmp .lower (.var .local i) e) →
      ∀ w : BitVec 64, s.locals.lookup i = some (.val (.word w)) → w.toNat < C) :
    Inv.CostP σ X (fun s => I s ∧ ∃ w : BitVec 64, s.locals.lookup i = some (.val (.word w)) ∧ w.toNat ≤ C)
      (.while (.cmp .lower (.var .local i) e) body) ((C + 1) * (B + 1)) := by
  let μ : PanSemStateFiniteExact 64 σ → Nat := fun s =>
    match s.locals.lookup i with
    | some (.val (.word w)) => C - w.toNat
    | _ => 0
  have hsucc : ∀ w : BitVec 64, w.toNat < C → (w + 1).toNat = w.toNat + 1 := by
    intro w hw
    have hpow : 1 < 2 ^ 64 := Nat.one_lt_two_pow (by decide)
    have h1 : (1 : BitVec 64).toNat = 1 := by
      simp [Nat.mod_eq_of_lt hpow]
    rw [BitVec.toNat_add, h1, Nat.mod_eq_of_lt (by omega)]
  refine Inv.costP_while (I := fun s => I s ∧ ∃ w : BitVec 64, s.locals.lookup i = some (.val (.word w)) ∧
        w.toNat ≤ C) μ C (fun s ⟨h, w, hw, hle⟩ => ⟨hclk s h, w, hw, hle⟩)
    (fun s => rfl) (hbody.pre (fun s _ h => ⟨h.1.1, h.2⟩)) ?_ ?_ ?_
  · intro s hs0 hp ht hr
    rcases hr with h | h
    · refine ⟨hinv s hs0 ⟨hp.1.1, hp.2⟩ ht h, ?_⟩
      obtain ⟨w, hw, -⟩ := hp.1.2
      have hl := hlt s hp.1.1 hp.2 w hw
      refine ⟨w + 1, ?_, by rw [hsucc w hl]; omega⟩
      exact hs s w hw (Or.inl h)
    · exact absurd h (hnc s)
  · intro s _ hp _
    simp only [μ]
    split
    · exact Nat.sub_le _ _
    · exact Nat.zero_le _
  · intro k s hs0 ⟨⟨hI, w, hw, hle⟩, hcond, hk⟩ ht hexit
    have hl := hlt s hI hcond w hw
    have hafter := hs s w hw (by rcases hexit with h | h; exact Or.inl h; exact Or.inr h)
    subst hk
    simp only [μ, hafter, hw, hsucc w hl]
    omega

theorem lower_true {v z : BitVec 64} (h : Compiler.Encoders.Asm.wordCmpHOL .lower v z = true) :
    v.toNat < z.toNat := by
  simp only [Compiler.Encoders.Asm.wordCmpHOL, BitVec.lt_def, decide_eq_true_eq] at h
  exact h

theorem costP_while_inc_lowerC {I : PanSemStateFiniteExact 64 σ → Prop} {i : MlS} {c : BitVec 64}
    {body : ProgHOL 64} {B : Nat}
    (hclk : ∀ s, I s → I (decClockHOLFinite s))
    (hbody : Inv.CostP σ X (fun s => I s ∧ CondTrue s (.cmp .lower (.var .local i) (.const c))) body B)
    (hinv : Hoare σ X (fun s => I s ∧ CondTrue s (.cmp .lower (.var .local i) (.const c))) body
      (fun r t => r = none → I t))
    (hnc : NoCont σ body) (hs : Steps σ i (· + 1) body) :
    Inv.CostP σ X (fun s => I s ∧ ∃ w : BitVec 64, s.locals.lookup i = some (.val (.word w)) ∧
        w.toNat ≤ c.toNat)
      (.while (.cmp .lower (.var .local i) (.const c)) body) ((c.toNat + 1) * (B + 1)) := by
  refine costP_while_inc_lowerB (BitVec.isLt c) hclk hbody hinv hnc hs ?_
  intro s _ hcond w hw
  obtain ⟨v, hv, hlt⟩ := cond_var_const hcond
  rw [hw] at hv
  simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hv
  subst hv
  exact lower_true hlt

theorem cond_var_var {s : PanSemStateFiniteExact 64 σ} {op : Cmp} {i n : MlS}
    (h : CondTrue s (.cmp op (.var .local i) (.var .local n))) :
    ∃ v z : BitVec 64, s.locals.lookup i = some (.val (.word v)) ∧
      s.locals.lookup n = some (.val (.word z)) ∧ Compiler.Encoders.Asm.wordCmpHOL op v z = true := by
  obtain ⟨w, hw, hne⟩ := h
  obtain ⟨x, y, hx, hy, hv⟩ := ev_cmp_inv (s := s) hw
  refine ⟨x, y, by simpa [ev, evalHOLExact] using hx, by simpa [ev, evalHOLExact] using hy, ?_⟩
  simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hv
  by_contra hc
  simp only [Bool.not_eq_true] at hc
  rw [hc] at hv
  exact hne (by simpa using hv)

theorem costP_while_inc_lowerV {I : PanSemStateFiniteExact 64 σ → Prop} {i n : MlS}
    {body : ProgHOL 64} {B C : Nat} (hC : C < 2 ^ 64)
    (hclk : ∀ s, I s → I (decClockHOLFinite s))
    (hbody : Inv.CostP σ X (fun s => I s ∧ CondTrue s (.cmp .lower (.var .local i) (.var .local n))) body B)
    (hinv : Hoare σ X (fun s => I s ∧ CondTrue s (.cmp .lower (.var .local i) (.var .local n))) body
      (fun r t => r = none → I t))
    (hnc : NoCont σ body) (hs : Steps σ i (· + 1) body)
    (hn : ∀ s, I s → ∀ z : BitVec 64, s.locals.lookup n = some (.val (.word z)) → z.toNat ≤ C) :
    Inv.CostP σ X (fun s => I s ∧ ∃ w : BitVec 64, s.locals.lookup i = some (.val (.word w)) ∧ w.toNat ≤ C)
      (.while (.cmp .lower (.var .local i) (.var .local n)) body) ((C + 1) * (B + 1)) := by
  refine costP_while_inc_lowerB hC hclk hbody hinv hnc hs ?_
  intro s hI hcond w hw
  obtain ⟨v, z, hv, hz, hlt⟩ := cond_var_var hcond
  rw [hw] at hv
  simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hv
  subst hv
  have := lower_true hlt
  have := hn s hI z hz
  omega

/-- `BoundedCountdown.loop_cost` with an invariant `I` available to the body. -/
theorem loop_costP {I : PanSemStateFiniteExact 64 σ → Prop} {i : MlS} {guard : ExpHOL 64}
    {body : ProgHOL 64} {cap B : Nat}
    (hguard : NonzeroCond σ i guard) (hstep : Steps σ i (· - 1) body)
    (hclk : ∀ s, I s → I (decClockHOLFinite s))
    (hbody : Inv.CostP σ X (fun s => I s ∧ CondTrue s guard) body B)
    (hinv : Hoare σ X (fun s => I s ∧ CondTrue s guard) body
      (fun r t => r = none ∨ r = some .continue → I t)) :
    Inv.CostP σ X (fun s => I s ∧ wordOf s i ≤ cap) (.while guard body) (cap * (B + 1)) := by
  have positive : ∀ (s : PanSemStateFiniteExact 64 σ), CondTrue s guard → 0 < wordOf s i := by
    intro s h
    obtain ⟨v, hv, hv0⟩ := hguard s h
    simp only [wordOf, hv]
    exact Nat.pos_of_ne_zero (fun hn => hv0 (BitVec.eq_of_toNat_eq (by simpa using hn)))
  have decreases : ∀ (s : PanSemStateFiniteExact 64 σ), CondTrue s guard →
      (evaluateHOLFiniteState s body).1 = none ∨
        (evaluateHOLFiniteState s body).1 = some .continue →
      wordOf (evaluateHOLFiniteState s body).2 i < wordOf s i := by
    intro s hg hexit
    obtain ⟨v, hv, _⟩ := hguard s hg
    have hpos := positive s hg
    simp only [wordOf, hv] at hpos
    have hone : (1 : BitVec 64) ≤ v := by
      rw [BitVec.le_def]
      change 1 ≤ v.toNat
      omega
    simp only [wordOf, hstep s v hv hexit, hv, BitVec.toNat_sub_of_le hone]
    change v.toNat - 1 < v.toNat
    omega
  refine AcceptedExactWhileCost.costP_while_exact (fun s => wordOf s i) cap
    (fun s h => ⟨hclk s h.1, h.2⟩) (fun _ => rfl) (hbody.pre (fun s _ h => ⟨h.1.1, h.2⟩)) ?_ ?_ ?_ ?_
  · rintro s hs ⟨⟨hI, hcap⟩, hg⟩ ht hexit
    exact ⟨hinv s hs ⟨hI, hg⟩ ht hexit, Nat.le_trans (Nat.le_of_lt (decreases s hg hexit)) hcap⟩
  · exact fun _ _ h _ => h.2
  · exact fun s _ _ hg => positive s hg
  · rintro k s _ ⟨_, hg, rfl⟩ _ hexit
    exact decreases s hg hexit

end InitECandidate.Solver.Divm

#print axioms InitECandidate.Solver.Divm.costP_while_inc_lowerC
#print axioms InitECandidate.Solver.Divm.costP_while_inc_lowerV
#print axioms InitECandidate.Solver.Divm.loop_costP
