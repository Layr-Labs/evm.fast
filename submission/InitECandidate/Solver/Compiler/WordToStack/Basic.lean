import Flapjack.Compiler.Backend.WordToStack.Proofs.CompCorrect.Assembly
import Flapjack.Compiler.Backend.Semantics.WordSem.Props.EvaluateConsts
import Flapjack.Compiler.Backend.Semantics.WordSem.Props.NoInstallEvaluate

/-!
# Bounded word → stack `comp_correct`: statement and generic lemmas

Bounded counterpart of Flapjack's `Seq.Simulation`
(`Flapjack/Compiler/Backend/WordToStack/Proofs/CompCorrect/Seq.lean`, the whole
`comp_correct` induction motive), pinned flapjack rev
034bb5a1ed0b757082768d5406206bd2f8e31b7c.

* `wsize p` bounds extra Stack clock spent in the Word-to-Stack simulation.
  Calls, loops, shared-memory instructions, and raises retain an allowance. A conditional
  selects one branch. Instructions with a zero-extra-clock simulation add no allowance.
* `CodeBoundedW S s`: every procedure body in `s.code`, and every program the compile oracle
  of `s` can install, has `wsize ≤ S`. It is preserved by evaluation
  (`codeBoundedW_evaluate`, `CodeBoundedW/Preserve.lean`).
* `SimB ac S p s` is `Seq.Simulation ac p s` (same premises, same conclusion) under the extra
  hypotheses `wsize p ≤ S` and `CodeBoundedW S s`, with the extra stack clock bounded in
  potential form:
  `extraClock + (S + 1) * sourcePost.clock ≤ (S + 1) * source.clock + wsize p`.
  Since the word clock never increases, this is
  `extraClock ≤ (S + 1) * (source.clock - sourcePost.clock) + wsize p`.
-/

namespace InitECandidate.Solver.Compiler.WordToStack

open Flapjack Flapjack.WordToStackProofs Flapjack.WordToStackProofs.CompCorrect
open Flapjack.Compiler.Encoders.Asm Flapjack.Compiler.Backend.StackLang
open Flapjack.Compiler.Backend.WordToStack.Native

set_option autoImplicit false

/-- `(normal, any)` extra stack-clock allowance: `raise` exits with `.exception`, so a
non-exception execution (`none`, `break`, `continue`, `result`, …) cannot run it; `shareInst`
always charges 1. Single traversal so kernel evaluation is linear in AST size. -/
def wsizePair {α : Type} : WordLangProgHOL α → Nat × Nat
  | .mustTerminate p => wsizePair p
  | .call none _ _ none => (0, 0)
  | .call (some (_, _, r, _, _)) _ _ none => wsizePair r
  | .call none _ _ (some (_, h, _, _)) => wsizePair h
  | .call (some (_, _, r, _, _)) _ _ (some (_, h, _, _)) =>
    let rp := wsizePair r
    let hp := wsizePair h
    (max rp.1 hp.1, max rp.2 hp.2)
  | .seq a b =>
    let ap := wsizePair a
    let bp := wsizePair b
    (ap.1 + bp.1, max ap.2 (ap.1 + bp.2))
  | .ite _ _ _ a b =>
    let ap := wsizePair a
    let bp := wsizePair b
    (max ap.1 bp.1, max ap.2 bp.2)
  | .loop _ b _ => wsizePair b
  | .raise _ => (0, 1)
  | .shareInst _ _ _ => (1, 1)
  | _ => (0, 0)

/-- Non-exception allowance for additional stack clock used by the translation. -/
def wsizeN {α : Type} (p : WordLangProgHOL α) : Nat := (wsizePair p).1

/-- Worst-case allowance for additional stack clock used by the translation. -/
def wsize {α : Type} (p : WordLangProgHOL α) : Nat := (wsizePair p).2

theorem wsizeN_le_wsize {α : Type} : ∀ p : WordLangProgHOL α, wsizeN p ≤ wsize p
  | .mustTerminate p => wsizeN_le_wsize p
  | .call none _ _ none => le_rfl
  | .call (some (_, _, r, _, _)) _ _ none => wsizeN_le_wsize r
  | .call none _ _ (some (_, h, _, _)) => wsizeN_le_wsize h
  | .call (some (_, _, r, _, _)) _ _ (some (_, h, _, _)) => by
      have hr := wsizeN_le_wsize r; have hh := wsizeN_le_wsize h
      simp only [wsizeN, wsize, wsizePair] at hr hh ⊢; omega
  | .seq a b => by
      have ha := wsizeN_le_wsize a; have hb := wsizeN_le_wsize b
      simp only [wsizeN, wsize, wsizePair] at ha hb ⊢; omega
  | .ite _ _ _ a b => by
      have ha := wsizeN_le_wsize a; have hb := wsizeN_le_wsize b
      simp only [wsizeN, wsize, wsizePair] at ha hb ⊢; omega
  | .loop _ b _ => wsizeN_le_wsize b
  | .raise _ => by simp [wsizeN, wsize, wsizePair]
  | .shareInst _ _ _ => le_rfl
  | .skip | .alloc _ _ | .storeConsts _ _ _ _ _ | .move _ _ | .inst _ | .assign _ _
  | .get _ _ | .set _ _ | .opCurrHeap _ _ _ | .store _ _ | .tick | .return _ _
  | .break _ | .continue _ | .locValue _ _ | .install _ _ _ _ _
  | .codeBufferWrite _ _ | .dataBufferWrite _ _ | .ffi _ _ _ _ _ _ => le_rfl

/-- Result-sensitive allowance: `wsize p` on `.exception`, `wsizeN p` otherwise. -/
def wsizeRes {width : Nat} [NeZero width] (p : WordLangProgHOL (BitVec width))
    (r : Option (WordSemResult width)) : Nat :=
  match r with
  | some (.exception _ _) => wsize p
  | _ => wsizeN p

theorem wsizeN_le_wsizeRes {width : Nat} [NeZero width] (p : WordLangProgHOL (BitVec width))
    (r : Option (WordSemResult width)) : wsizeN p ≤ wsizeRes p r := by
  cases r with
  | none => exact le_rfl
  | some v => cases v <;> simp only [wsizeRes] <;> first | exact le_rfl | exact wsizeN_le_wsize p

theorem wsizeRes_le_wsize {width : Nat} [NeZero width] (p : WordLangProgHOL (BitVec width))
    (r : Option (WordSemResult width)) : wsizeRes p r ≤ wsize p := by
  cases r with
  | none => exact wsizeN_le_wsize p
  | some v => cases v <;> simp only [wsizeRes] <;> first | exact le_rfl | exact wsizeN_le_wsize p

theorem wsizeRes_seq_left {width : Nat} [NeZero width] (a b : WordLangProgHOL (BitVec width))
    (r : Option (WordSemResult width)) : wsizeRes a r ≤ wsizeRes (.seq a b) r := by
  cases r with
  | none => simp only [wsizeRes, wsizeN, wsizePair]; omega
  | some v =>
    cases v <;> simp only [wsizeRes, wsizeN, wsize, wsizePair] <;> omega

theorem wsizeRes_seq_both {width : Nat} [NeZero width] (a b : WordLangProgHOL (BitVec width))
    (r : Option (WordSemResult width)) : wsizeN a + wsizeRes b r ≤ wsizeRes (.seq a b) r := by
  cases r with
  | none => simp only [wsizeRes, wsizeN, wsizePair]; omega
  | some v =>
    cases v <;> simp only [wsizeRes, wsizeN, wsize, wsizePair] <;> omega

theorem wsizeRes_ite_left {width : Nat} [NeZero width] (cmp : Cmp)
    (r1 : Nat) (ri : WordRegImm (BitVec width))
    (a b : WordLangProgHOL (BitVec width)) (res : Option (WordSemResult width)) :
    wsizeRes a res ≤ wsizeRes (.ite cmp r1 ri a b) res := by
  cases res with
  | none => simp only [wsizeRes, wsizeN, wsizePair]; omega
  | some v => cases v <;> simp only [wsizeRes, wsizeN, wsize, wsizePair] <;> omega

theorem wsizeRes_ite_right {width : Nat} [NeZero width] (cmp : Cmp)
    (r1 : Nat) (ri : WordRegImm (BitVec width))
    (a b : WordLangProgHOL (BitVec width)) (res : Option (WordSemResult width)) :
    wsizeRes b res ≤ wsizeRes (.ite cmp r1 ri a b) res := by
  cases res with
  | none => simp only [wsizeRes, wsizeN, wsizePair]; omega
  | some v => cases v <;> simp only [wsizeRes, wsizeN, wsize, wsizePair] <;> omega

theorem wsizeRes_call_ret {width : Nat} [NeZero width] (vals : List Nat) (names : WordLangCutsetsHOL)
    (r : WordLangProgHOL (BitVec width)) (l1 l2 : Nat) (dest : Option Nat) (args : List Nat)
    (h : Option (Nat × WordLangProgHOL (BitVec width) × Nat × Nat))
    (res : Option (WordSemResult width)) :
    wsizeRes r res ≤ wsizeRes (.call (some (vals, names, r, l1, l2)) dest args h) res := by
  rcases h with _ | ⟨_, hc, _, _⟩
  · rfl
  · cases res with
    | none => simp only [wsizeRes, wsizeN, wsizePair]; omega
    | some v => cases v <;> simp only [wsizeRes, wsizeN, wsize, wsizePair] <;> omega

theorem wsizeRes_call_handler {width : Nat} [NeZero width] (vals : List Nat) (names : WordLangCutsetsHOL)
    (r : WordLangProgHOL (BitVec width)) (l1 l2 : Nat) (dest : Option Nat) (args : List Nat)
    (hv h1 h2 : Nat) (hc : WordLangProgHOL (BitVec width))
    (res : Option (WordSemResult width)) :
    wsizeRes hc res ≤ wsizeRes (.call (some (vals, names, r, l1, l2)) dest args (some (hv, hc, h1, h2))) res := by
  cases res with
  | none => simp only [wsizeRes, wsizeN, wsizePair]; omega
  | some v => cases v <;> simp only [wsizeRes, wsizeN, wsize, wsizePair] <;> omega

theorem wsizeRes_shareInst {width : Nat} [NeZero width] (op : WordMemOp) (v : Nat)
    (e : WordLangExpHOL (BitVec width)) (res : Option (WordSemResult width)) :
    wsizeRes (.shareInst op v e) res = 1 := by
  cases res with
  | none => rfl
  | some x => cases x <;> rfl

section
variable {width : Nat} [NeZero width] {C F : Type}

/-- Every procedure body of the code table, and every program the compile oracle can
install, has `wsize ≤ S`. -/
def CodeBoundedW (S : Nat) (s : WordSemStateFiniteExact width C F) : Prop :=
  (∀ n a p, sptLookup n s.code = some (a, p) → wsize p ≤ S) ∧
  (∀ i, ∀ e ∈ (s.compileOracle i).2, wsize e.2.2 ≤ S)

theorem CodeBoundedW.of_eq {S : Nat} {s t : WordSemStateFiniteExact width C F}
    (hc : t.code = s.code) (ho : t.compileOracle = s.compileOracle) (h : CodeBoundedW S s) :
    CodeBoundedW S t := by
  refine ⟨?_, ?_⟩
  · intro n a p hl; rw [hc] at hl; exact h.1 n a p hl
  · intro i e he; rw [ho] at he; exact h.2 i e he

/-- `CodeBoundedW` only reads `code` and `compileOracle`. -/
theorem CodeBoundedW.congr {S : Nat} {s t : WordSemStateFiniteExact width C F}
    (hc : t.code = s.code) (ho : t.compileOracle = s.compileOracle) :
    CodeBoundedW S t ↔ CodeBoundedW S s :=
  ⟨fun h => CodeBoundedW.of_eq hc.symm ho.symm h, fun h => CodeBoundedW.of_eq hc ho h⟩

/-- The bounded `comp_correct` motive: Flapjack's `Seq.Simulation` with the code-size
hypotheses and the potential-form bound on the extra stack clock. -/
def SimB (ac : AsmConfigExact width) (S : Nat) (program : WordLangProgHOL (BitVec width))
    (source : WordSemStateFiniteExact width (Nat × C) F) : Prop :=
  ∀ (k f frame : Nat)
    (sourcePost : WordSemStateFiniteExact width (Nat × C) F)
    (target : StackSemStateFiniteExact width C F)
    (result : Option (WordSemResult width))
    (bs bsPost : AppList (BitVec width)) (n nPost : Nat)
    (compiled : HolProg width) (lens : List Nat),
    (WordSemStateFiniteExact.evaluate program source = (result, sourcePost) ∧
      result ≠ some .error ∧ stateRel ac k f frame source target lens 0 ∧
      postAllocConventionsHOL k program = true ∧ flatExpConventions program = true ∧
      compNative ac false program (bs, n) (k, f, frame) = (compiled, (bsPost, nPost)) ∧
      (appListAppend bs).length ≤ n ∧
      n - (appListAppend bs).length ≤ target.bitmaps.length ∧
      List.IsPrefix (appListAppend bsPost) (target.bitmaps.drop (n - (appListAppend bs).length)) ∧
      (∀ loc, StackSem.getLabelsExact compiled loc → StackSem.locCheckExact target.code loc) ∧
      maxVarHOL program < 2 * frame + 2 * k) →
    wsize program ≤ S → CodeBoundedW S source →
    ∃ (extraClock : Nat) (targetPost : StackSemStateFiniteExact width C F)
      (targetResult : Option (StackSemResult width)),
      StackSemEvaluate.evaluate (compiled, {target with clock := target.clock + extraClock}) =
        (targetResult, targetPost) ∧
      compCorrectResult ac k f frame source sourcePost targetPost result targetResult lens ∧
      extraClock + S * sourcePost.clock ≤ S * source.clock + wsizeRes program result

/-- The unbounded motive holds everywhere (Flapjack's `compCorrect`); used to feed the
Flapjack helpers whose IH arguments are only used for source-side facts. -/
theorem simAll (ac : AsmConfigExact width) (program : WordLangProgHOL (BitVec width))
    (source : WordSemStateFiniteExact width (Nat × C) F) : Seq.Simulation ac program source :=
  fun k f frame sourcePost target result bs bsPost n nPost compiled lens h =>
    CompCorrect.compCorrect ac program source k f frame sourcePost target result bs bsPost n nPost
      compiled lens h

/-- Witness `0` satisfies the bound (the word clock never increases). -/
theorem boundZero (S : Nat) {p : WordLangProgHOL (BitVec width)}
    {s s' : WordSemStateFiniteExact width (Nat × C) F} {r : Option (WordSemResult width)}
    (h : WordSemStateFiniteExact.evaluate p s = (r, s')) :
    0 + S * s'.clock ≤ S * s.clock + wsizeRes p r := by
  have := (WordSemStateFiniteExact.evaluate_clock p s r s' h).1
  have := Nat.mul_le_mul_left S this
  omega

/-- A one-tick simulation at an instruction carrying a unit allowance. -/
theorem boundOne (S : Nat) {p : WordLangProgHOL (BitVec width)}
    {s s' : WordSemStateFiniteExact width (Nat × C) F} {r : Option (WordSemResult width)}
    (h : WordSemStateFiniteExact.evaluate p s = (r, s')) (hp : 1 ≤ wsizeRes p r) :
    1 + S * s'.clock ≤ S * s.clock + wsizeRes p r := by
  have := (WordSemStateFiniteExact.evaluate_clock p s r s' h).1
  have := Nat.mul_le_mul_left S this
  omega

/-- The potential form gives the `Δ` form. -/
theorem bound_sub {S e a b w : Nat} (h : e + S * b ≤ S * a + w) :
    e ≤ S * (a - b) + w := by
  rw [Nat.mul_sub]
  omega

example (S a b c e1 e2 w1 w2 : Nat) (h1 : e1 + S * b ≤ S * a + w1)
    (h2 : e2 + S * c ≤ S * b + w2) :
    e1 + e2 + S * c ≤ S * a + (w1 + w2) := by
  omega

end

end InitECandidate.Solver.Compiler.WordToStack
