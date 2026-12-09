import Flapjack.Pancake.CrepToLoop.Proofs.NCompileCorrect.Assembly
import Flapjack.Pancake.Semantics.CrepProps

/-!
# Bounded crep → loop `ncompile_correct`: sizes, code bound, motive

Bounded counterpart of Flapjack's `NCompileCorrect.PropertyAt`
(`Flapjack/Pancake/CrepToLoop/Proofs/NCompileCorrect/Property.lean`), pinned flapjack rev
034bb5a1ed0b757082768d5406206bd2f8e31b7c.

* `esize e` counts comparisons, whose compiled conditional consumes a clock tick.
* `csize p` counts comparisons, conditionals, loops, calls, and explicit ticks.
* `CodeBoundedC S s`: every body of `s.code` has `csize ≤ S`. Crep evaluation never changes
  `code` (`evaluateCodeInvariantHOL`), so the bound is preserved (`CodeBoundedC.of_eval`).
* `PropertyAtB S p s` is `PropertyAt p s` (same premises, same conclusion) under
  `csize p ≤ S` and `CodeBoundedC S s`, with the extra loop clock bounded in potential form
  `extra + (S + 1) * sourceFinal.clock ≤ (S + 1) * source.clock + csize p`.
-/

namespace InitECandidate.Solver.Compiler.CrepToLoop

open Flapjack Flapjack.Pancake.CrepToLoop.Proofs.NCompileCorrect

set_option autoImplicit false

section Sizes
variable {width : Nat} [NeZero width]

mutual
/-- Number of comparisons in an expression. -/
def esize : CrepExpHOL width → Nat
  | .load a => esize a
  | .load32 a => esize a
  | .loadByte a => esize a
  | .op _ es => esizeL es
  | .crepOp _ es => esizeL es
  | .cmp _ a b => esize a + esize b + 1
  | .shift _ a b => esize a + esize b
  | .const _ => 0
  | .var _ => 0
  | .loadGlob _ => 0
  | .baseAddr => 0
  | .topAddr => 0

/-- Number of comparisons in an expression list. -/
def esizeL : List (CrepExpHOL width) → Nat
  | [] => 0
  | e :: es => esize e + esizeL es
end

/-- `(alwaysExits, normalCost, exitCost)` clock allowance for compiled code.
When `alwaysExits = true`, normal (`none`) termination is unreachable (`normalCost = 0`).
Single traversal so kernel evaluation is linear in AST size. -/
def csize3 : CrepProgHOL width → Bool × Nat × Nat
  | .skip | .primitive _ _ _ | .extCall _ _ _ _ _ => (false, 0, 0)
  | .break _ | .continue _ | .raise _ => (true, 0, 0)
  | .return es => (true, 0, esizeL es)
  | .tick => (false, 1, 1)
  | .assign _ e | .storeGlob _ e | .shMem _ _ e =>
    let ke := esize e; (false, ke, ke)
  | .store a v | .store32 a v | .storeByte a v =>
    let k := esize a + esize v; (false, k, k)
  | .dec _ e b =>
    let b3 := csize3 b
    let ke := esize e
    (b3.1, if b3.1 then 0 else ke + b3.2.1, ke + b3.2.2)
  | .seq a b =>
    let a3 := csize3 a
    let b3 := csize3 b
    if a3.1 then (true, 0, a3.2.2)
    else (b3.1, if b3.1 then 0 else a3.2.1 + b3.2.1, max a3.2.2 (a3.2.1 + b3.2.2))
  | .ite e a b =>
    let a3 := csize3 a
    let b3 := csize3 b
    let ke := esize e
    let ex := a3.1 && b3.1
    let n := if a3.1 then (if b3.1 then 0 else ke + b3.2.1 + 1)
             else (if b3.1 then ke + a3.2.1 + 1 else ke + max a3.2.1 b3.2.1 + 1)
    (ex, n, ke + max a3.2.2 b3.2.2)
  | .while e b =>
    let b3 := csize3 b
    let ke := esize e
    let k := ke + max b3.2.1 b3.2.2 + 2
    (false, k, k)
  | .call none _ args => (true, 0, esizeL args)
  | .call (some (_, none)) _ args =>
    let ka := esizeL args; (false, ka, ka)
  | .call (some (_, some (_, h))) _ args =>
    let h3 := csize3 h
    let ka := esizeL args
    (false, ka + h3.2.1 + 2, ka + h3.2.2)

/-- Clock allowance for compiled straight-line code, calls, and loop control. -/
def csize (p : CrepProgHOL width) : Nat :=
  max (csize3 p).2.1 (csize3 p).2.2

/-- Result-sensitive clock allowance (`none` vs `some _`). -/
def csizeRes (p : CrepProgHOL width) (r : Option (CrepResultHOLExact width)) : Nat :=
  match r with
  | none => (csize3 p).2.1
  | some _ => (csize3 p).2.2

theorem csize3_exits_normal : ∀ p : CrepProgHOL width,
    (csize3 p).1 = true → (csize3 p).2.1 = 0
  | .dec _ _ b, h => by simp only [csize3] at h ⊢; simp [h]
  | .seq a b, h => by
      simp only [csize3] at h ⊢
      cases ha : (csize3 a).1 <;> cases hb : (csize3 b).1 <;> simp [ha, hb] at h ⊢
  | .ite _ a b, h => by
      simp only [csize3] at h ⊢
      cases ha : (csize3 a).1 <;> cases hb : (csize3 b).1 <;> simp [ha, hb] at h ⊢
  | .call c _ _, h => by
      rcases c with _ | ⟨_, _ | ⟨_, _⟩⟩ <;> simp [csize3] at h ⊢
  | .skip, h | .primitive _ _ _, h | .extCall _ _ _ _ _, h | .break _, h | .continue _, h
  | .raise _, h | .return _, h | .tick, h | .assign _ _, h | .storeGlob _ _, h
  | .shMem _ _ _, h | .store _ _, h | .store32 _ _, h | .storeByte _ _, h | .while _ _, h => by
      simp [csize3] at h ⊢

theorem csizeRes_le_csize (p : CrepProgHOL width) (r : Option (CrepResultHOLExact width)) :
    csizeRes p r ≤ csize p := by
  cases r <;> simp only [csizeRes, csize] <;> omega

theorem csize_call_ge_some (c : Option (List Nat × Option (BitVec width × CrepProgHOL width)))
    (f : Flapjack.Basis.Pure.MlString.MlString) (args : List (CrepExpHOL width))
    (r : CrepResultHOLExact width) :
    esizeL args ≤ csizeRes (.call c f args) (some r) := by
  rcases c with _ | ⟨_, _ | ⟨_, h⟩⟩ <;> simp only [csizeRes, csize3] <;> omega

theorem csize_call_some_ge (r : List Nat × Option (BitVec width × CrepProgHOL width))
    (f : Flapjack.Basis.Pure.MlString.MlString) (args : List (CrepExpHOL width))
    (res : Option (CrepResultHOLExact width)) :
    esizeL args ≤ csizeRes (.call (some r) f args) res := by
  rcases r with ⟨_, _ | ⟨_, h⟩⟩ <;> cases res <;> simp only [csizeRes, csize3] <;> omega

/-- If `(csize3 p).1 = true`, evaluating `p` never produces `none`. -/
theorem evalCrep_ne_none_of_exits {σ : Type} :
    ∀ (p : CrepProgHOL width) (s : CrepSemHOLState width σ)
      (r : Option (CrepResultHOLExact width)) (s1 : CrepSemHOLState width σ),
      evalCrepSemHOLProgExact s p = (r, s1) → (csize3 p).1 = true → r ≠ none
  | .skip, _, _, _, _, h | .primitive _ _ _, _, _, _, _, h | .extCall _ _ _ _ _, _, _, _, _, h
  | .tick, _, _, _, _, h | .assign _ _, _, _, _, _, h | .storeGlob _ _, _, _, _, _, h
  | .shMem _ _ _, _, _, _, _, h | .store _ _, _, _, _, _, h | .store32 _ _, _, _, _, _, h
  | .storeByte _ _, _, _, _, _, h | .while _ _, _, _, _, _, h => by simp [csize3] at h
  | .break _, s, r, s1, he, _ => by
      rw [evalCrepSemHOLProgExact_eq_evaluate_def] at he; simp only [Prod.mk.injEq] at he
      rw [← he.1]; simp
  | .continue _, s, r, s1, he, _ => by
      rw [evalCrepSemHOLProgExact_eq_evaluate_def] at he; simp only [Prod.mk.injEq] at he
      rw [← he.1]; simp
  | .raise _, s, r, s1, he, _ => by
      rw [evalCrepSemHOLProgExact_eq_evaluate_def] at he; simp only [Prod.mk.injEq] at he
      rw [← he.1]; simp
  | .return es, s, r, s1, he, _ => by
      rw [evalCrepSemHOLProgExact_eq_evaluate_def] at he
      simp only at he
      cases h1 : es.mapM (evalCrepSemHOLExp s) <;> simp only [h1, Prod.mk.injEq] at he <;>
        (rw [← he.1]; simp)
  | .dec n e b, s, r, s1, he, h => by
      rw [evalCrepSemHOLProgExact_dec_holShape] at he
      cases h1 : evalCrepSemHOLExp s e with
      | none => simp only [h1, Prod.mk.injEq] at he; rw [← he.1]; simp
      | some v =>
        simp only [h1] at he
        rcases h2 : evalCrepSemHOLProgExact { s with locals := s.locals.updateEq (n, v) } b with ⟨rb, sb⟩
        rw [h2] at he
        simp only [Prod.mk.injEq] at he
        rw [← he.1]
        exact evalCrep_ne_none_of_exits b _ rb sb h2 (by simpa [csize3] using h)
  | .seq a b, s, r, s1, he, h => by
      rw [evalCrepSemHOLProgExact_seq_holShape] at he
      rcases h1 : evalCrepSemHOLProgExact s a with ⟨ra, sa⟩
      rw [h1] at he
      cases ra with
      | some v =>
        have hr : some v = r := (Prod.mk.inj (by simpa using he)).1
        rw [← hr]; simp
      | none =>
        simp only at he
        cases ha : (csize3 a).1 with
        | true => exact absurd rfl (evalCrep_ne_none_of_exits a s none sa h1 ha)
        | false =>
          have hb : (csize3 b).1 = true := by simpa [csize3, ha] using h
          exact evalCrep_ne_none_of_exits b sa r s1 he hb
  | .ite e a b, s, r, s1, he, h => by
      rw [evalCrepSemHOLProgExact_eq_evaluate_def] at he
      simp only at he
      cases h1 : evalCrepSemHOLExp s e with
      | none => simp only [h1, Prod.mk.injEq] at he; rw [← he.1]; simp
      | some x =>
        cases x with
        | word w =>
          simp only [h1] at he
          have hab : (csize3 a).1 = true ∧ (csize3 b).1 = true := by
            simpa [csize3, Bool.and_eq_true] using h
          by_cases hw : w ≠ 0
          · rw [if_pos hw] at he
            exact evalCrep_ne_none_of_exits a s r s1 he hab.1
          · rw [if_neg hw] at he
            exact evalCrep_ne_none_of_exits b s r s1 he hab.2
  | .call none f args, s, r, s1, he, _ => by
      rw [evalCrepSemHOLProgExact_eq_evaluate_def] at he
      simp only at he
      cases h1 : args.mapM (evalCrepSemHOLExp s) with
      | none => simp only [h1, Prod.mk.injEq] at he; rw [← he.1]; simp
      | some vs =>
        simp only [h1] at he
        cases h2 : lookupCodeFiniteHOL s.code f vs vs.length with
        | none => simp only [h2, Prod.mk.injEq] at he; rw [← he.1]; simp
        | some pr =>
          obtain ⟨prog, newlocals⟩ := pr
          simp only [h2, if_false] at he
          by_cases hc : s.clock = 0
          · simp only [hc, if_true, Prod.mk.injEq] at he; rw [← he.1]; simp
          · simp only [hc, if_false] at he
            rcases h3 : evalCrepSemHOLProgExact { decClockCrepSemHOL s with locals := newlocals } prog with ⟨rb, sb⟩
            rw [h3] at he
            cases rb with
            | none => simp only [Prod.mk.injEq] at he; rw [← he.1]; simp
            | some v =>
              cases v <;> simp only [Prod.mk.injEq] at he <;> (rw [← he.1]; simp)
  | .call (some (_, none)) _ _, _, _, _, _, h => by simp [csize3] at h
  | .call (some (_, some _)) _ _, _, _, _, _, h => by simp [csize3] at h

end Sizes

section Motive
variable {width : Nat} [NeZero width] {σ : Type}

/-- Every body of the crep code table has `csize ≤ S`. -/
def CodeBoundedC (S : Nat) (s : CrepSemHOLState width σ) : Prop :=
  ∀ f ns p, s.code.lookup f = some (ns, p) → csize p ≤ S

theorem CodeBoundedC.of_code {S : Nat} {s t : CrepSemHOLState width σ}
    (hc : t.code = s.code) (h : CodeBoundedC S s) : CodeBoundedC S t := by
  intro f ns p hl; rw [hc] at hl; exact h f ns p hl

/-- Crep evaluation preserves the code bound (it never changes `code`). -/
theorem CodeBoundedC.of_eval {S : Nat} {s s1 : CrepSemHOLState width σ}
    {p : CrepProgHOL width} {r : Option (CrepResultHOLExact width)}
    (he : evalCrepSemHOLProgExact s p = (r, s1)) (h : CodeBoundedC S s) : CodeBoundedC S s1 :=
  CodeBoundedC.of_code (evaluateCodeInvariantHOL p s r s1 he) h

/-- The bounded `ncompile_correct` motive: Flapjack's `PropertyAt` with the size and
code-bound hypotheses and the potential-form bound on the extra loop clock. -/
def PropertyAtB (S : Nat) (program : CrepProgHOL width) (source : CrepSemHOLState width σ) :
    Prop :=
  csize program ≤ S → CodeBoundedC S source →
  ∀ (result : Option (CrepResultHOLExact width))
    (sourceFinal : CrepSemHOLState width σ),
    ∀ (target : LoopSemStateFiniteExact width σ)
    (context : CrepToLoopContextExact) (live : NumSet),
    evalCrepSemHOLProgExact source program = (result, sourceFinal) →
    result ≠ some .error →
    crepToLoopStateRelExact source target →
    crepToLoopMemRelHOLExact source.memory target.memory source.memaddrs →
    crepToLoopGlobalsRelHOLExact source.globals target.globals →
    crepToLoopCodeRelExact context source.code target.code →
    crepToLoopLocalsRelExact context live source.locals target.locals →
    ∃ (extra : Nat) (targetResult : Option (LoopSemStateFiniteExact.LoopResultExact width))
      (targetFinal : LoopSemStateFiniteExact width σ),
      LoopSemStateFiniteExact.evaluate (compileHOLExact context live program)
        { target with clock := target.clock + extra } = (targetResult, targetFinal) ∧
      crepToLoopStateRelExact sourceFinal targetFinal ∧
      crepToLoopMemRelHOLExact sourceFinal.memory targetFinal.memory sourceFinal.memaddrs ∧
      crepToLoopGlobalsRelHOLExact sourceFinal.globals targetFinal.globals ∧
      crepToLoopCodeRelExact context sourceFinal.code targetFinal.code ∧
      targetResult = resultToLoop result ∧
      localsResultRel context live result sourceFinal targetFinal ∧
      extra + (S + 1) * sourceFinal.clock ≤ (S + 1) * source.clock + csizeRes program result

end Motive

/-! Arithmetic helpers for the potential form (products are atoms for `omega`). -/

theorem mul_le_of_le {S a b : Nat} (h : b ≤ a) : (S + 1) * b ≤ (S + 1) * a :=
  Nat.mul_le_mul_left _ h

/-- A tick: `(S + 1) * c = (S + 1) * (c - 1) + (S + 1)` for `c ≠ 0`. -/
theorem mul_pred {S c : Nat} (h : c ≠ 0) : (S + 1) * c = (S + 1) * (c - 1) + (S + 1) := by
  obtain ⟨d, rfl⟩ := Nat.exists_eq_succ_of_ne_zero h
  simp [Nat.mul_succ]

/-- `extra + c' ≤ c + w` with `c' ≤ c` gives the potential form. -/
theorem pot_of_le {S e c c' w : Nat} (hcc : c' ≤ c) (h : e + c' ≤ c + w) :
    e + (S + 1) * c' ≤ (S + 1) * c + w := by
  have h1 : S * c' ≤ S * c := Nat.mul_le_mul_left _ hcc
  rw [Nat.succ_mul, Nat.succ_mul]
  omega

/-- The potential form gives the `Δ` form. -/
theorem bound_sub {S e a b w : Nat} (h : e + (S + 1) * b ≤ (S + 1) * a + w) :
    e ≤ (S + 1) * (a - b) + w := by
  rw [Nat.mul_sub]
  omega

end InitECandidate.Solver.Compiler.CrepToLoop
