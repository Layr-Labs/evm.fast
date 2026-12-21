import InitECandidate.Solver.RvBound.CrepCost
import InitECandidate.Solver.RvBound.LoopOptimise
import InitECandidate.Solver.Compiler.CrepToLoop.Semantics
import Batteries.Tactic.OpenPrivate

/-!
# `crep_to_loop` preserves RISC-V-weighted budget (`loopRvBudget ≤ crepRvBudget`)

Uses `loopRvBudget_clock_indep` (two non-timeout runs of the same Loop program from different
clocks have identical `loopRvBudget`), `loopZeroBudget` (all compiled Crep expressions and
non-`raise`/non-`shMem` leaf statements have `loopRvBudget = 0`), and `loopRvBudget_optimise`
(`loop_live` + `loop_call`) to prove:

* `crepToLoop_rvBudget_le`: for any non-error, non-timeout Crep execution matching a Loop
  execution at clock `t.clock + ck`,
  `loopRvBudget Sc Sl Sr (compileHOLExact ctxt l p) { t with clock := t.clock + ck } ≤ crepRvBudget Sc Sl Sr p s`.
* `crepToLoop_entry_rvBudget`: entry-call form matching `Assembly.crepToLoop_run_bounded`,
  composing `crep_arith` (`crepRvBudget_simp`) and `crep_to_loop`.
-/

set_option autoImplicit false

namespace InitECandidate.Solver.RvBound

open Flapjack Flapjack.Pancake.CrepToLoop.Proofs.NCompileCorrect
open Flapjack.Basis.Pure.MlString Flapjack.Compiler.Encoders.Asm
open InitECandidate.Solver.Compiler.CrepToLoop

open private loop_step_none loop_step_continue loop_step_break loop_step_exit
  locals_rel_inter locals_rel_insert_of seq_continue_none seq_continue_some while_body_eval
  from Flapjack.Pancake.CrepToLoop.Proofs.NCompileCorrect.While

open private holAlookup_zip_not_mem' locals_rel_after_return
  from Flapjack.Pancake.CrepToLoop.Proofs.NCompileCorrect.Call

open private crepSimpProgHOL_call_none_nil compileHOLExact_call_none_nil
  from Flapjack.Pancake.CrepToLoop.Proofs.CodeRelEvaluateCallCorrect

section
variable {width : Nat} [NeZero width] {σ : Type}

/-- Two non-timeout, non-error runs of the same Loop program from the same state at different
clocks have the exact same `loopRvBudget`. -/
theorem loopRvBudget_clock_indep (Sc Sl Sr : Nat) (p : HolLoopProg width)
    (t : LoopSemStateFiniteExact width σ) (k1 k2 : Nat)
    (r1 r2 : Option (LoopSemStateFiniteExact.LoopResultExact width))
    (t1 t2 : LoopSemStateFiniteExact width σ)
    (h1 : LoopSemStateFiniteExact.evaluate p { t with clock := k1 } = (r1, t1))
    (h2 : LoopSemStateFiniteExact.evaluate p { t with clock := k2 } = (r2, t2))
    (hnt1 : r1 ≠ some .timeOut) (hne1 : r1 ≠ some .error)
    (hnt2 : r2 ≠ some .timeOut) (hne2 : r2 ≠ some .error) :
    loopRvBudget Sc Sl Sr p { t with clock := k1 } =
      loopRvBudget Sc Sl Sr p { t with clock := k2 } := by
  rcases Nat.le_total k1 k2 with hle | hle
  · have hadd := loopRvBudget_addClock Sc Sl Sr p { t with clock := k1 } r1 t1 (k2 - k1) h1 hnt1 hne1
    have heq : ({ { t with clock := k1 } with clock := k1 + (k2 - k1) } :
        LoopSemStateFiniteExact width σ) = { t with clock := k2 } := by
      cases t; simp [Nat.add_sub_of_le hle]
    rw [heq] at hadd
    exact hadd.symm
  · have hadd := loopRvBudget_addClock Sc Sl Sr p { t with clock := k2 } r2 t2 (k1 - k2) h2 hnt2 hne2
    have heq : ({ { t with clock := k2 } with clock := k2 + (k1 - k2) } :
        LoopSemStateFiniteExact width σ) = { t with clock := k1 } := by
      cases t; simp [Nat.add_sub_of_le hle]
    rw [heq] at hadd
    exact hadd

theorem zipWith_assign_zeroBudget {α : Type} (f : α → Nat) :
    ∀ (xs : List α) (ys : List (HolLoopExp width)),
      (List.zipWith (fun x y => HolLoopProg.assign (f x) y) xs ys).all loopZeroBudget = true
  | [], _ => by simp
  | _ :: _, [] => by simp
  | x :: xs, y :: ys => by simp [loopZeroBudget, zipWith_assign_zeroBudget f xs ys]

mutual
theorem compileExp_zeroBudget (ct : CrepToLoopContextExact) (tmp : Nat) (l : NumSet) :
    ∀ e : CrepExpHOL width, (compileExpHOLExact ct tmp l e).1.all loopZeroBudget = true
  | .baseAddr | .topAddr | .const _ | .var _ | .loadGlob _ => by simp [compileExpHOLExact]
  | .load a => by
      have ih := compileExp_zeroBudget ct tmp l a
      rcases hA : compileExpHOLExact ct tmp l a with ⟨c, v, m, o⟩
      rw [hA] at ih; simpa [compileExpHOLExact, hA] using ih
  | .load32 a => by
      have ih := compileExp_zeroBudget ct tmp l a
      rcases hA : compileExpHOLExact ct tmp l a with ⟨c, v, m, o⟩
      rw [hA] at ih; simp [compileExpHOLExact, hA, loopZeroBudget, ih]
  | .loadByte a => by
      have ih := compileExp_zeroBudget ct tmp l a
      rcases hA : compileExpHOLExact ct tmp l a with ⟨c, v, m, o⟩
      rw [hA] at ih; simp [compileExpHOLExact, hA, loopZeroBudget, ih]
  | .op o es => by
      have ih := compileExps_zeroBudget ct tmp l es
      rcases hA : compileExpsHOLExact ct tmp l es with ⟨c, vs, m, ol⟩
      rw [hA] at ih; simpa [compileExpHOLExact, hA] using ih
  | .crepOp o es => by
      have ih := compileExps_zeroBudget ct tmp l es
      rcases hA : compileExpsHOLExact ct tmp l es with ⟨c, vs, m, ol⟩
      rw [hA] at ih
      have hz := zipWith_assign_zeroBudget (width := width) (fun x => m + x) (List.range vs.length) vs
      simp only [compileExpHOLExact, hA]; cases o; simp only [compileCrepopHOLExact]
      split <;> simp [loopZeroBudget, ih, hz]
  | .cmp o a b => by
      have iha := compileExp_zeroBudget ct tmp l a
      rcases hA : compileExpHOLExact ct tmp l a with ⟨c, v, m, ol⟩
      rw [hA] at iha
      have ihb := compileExp_zeroBudget ct m ol b
      rcases hB : compileExpHOLExact ct m ol b with ⟨c', v', m', ol'⟩
      rw [hB] at ihb
      simp [compileExpHOLExact, hA, hB, progIfHOLExact, loopZeroBudget, iha, ihb]
  | .shift o a b => by
      have iha := compileExp_zeroBudget ct tmp l a
      rcases hA : compileExpHOLExact ct tmp l a with ⟨c, v, m, ol⟩
      rw [hA] at iha
      have ihb := compileExp_zeroBudget ct m ol b
      rcases hB : compileExpHOLExact ct m ol b with ⟨c', v', m', ol'⟩
      rw [hB] at ihb
      simp [compileExpHOLExact, hA, hB, iha, ihb]
termination_by e => sizeOf e

theorem compileExps_zeroBudget (ct : CrepToLoopContextExact) (tmp : Nat) (l : NumSet) :
    ∀ es : List (CrepExpHOL width), (compileExpsHOLExact ct tmp l es).1.all loopZeroBudget = true
  | [] => by simp [compileExpsHOLExact]
  | e :: es => by
      have iha := compileExp_zeroBudget ct tmp l e
      rcases hA : compileExpHOLExact ct tmp l e with ⟨c, v, m, ol⟩
      rw [hA] at iha
      have ihb := compileExps_zeroBudget ct m ol es
      rcases hB : compileExpsHOLExact ct m ol es with ⟨c', vs', m', ol'⟩
      rw [hB] at ihb
      simp [compileExpsHOLExact, hA, hB, iha, ihb]
termination_by es => sizeOf es
end

theorem loopRvBudget_nestedSeq_append (Sc Sl Sr : Nat)
    (ps qs : List (HolLoopProg width)) (s s1 : LoopSemStateFiniteExact width σ)
    (h1 : LoopSemStateFiniteExact.evaluate (loopNestedSeqHOL ps) s = (none, s1)) :
    loopRvBudget Sc Sl Sr (loopNestedSeqHOL (ps ++ qs)) s =
      loopRvBudget Sc Sl Sr (loopNestedSeqHOL ps) s +
        loopRvBudget Sc Sl Sr (loopNestedSeqHOL qs) s1 := by
  induction ps generalizing s with
  | nil =>
    simp only [List.nil_append, loopNestedSeqHOL, loopRvBudget_skip, Nat.zero_add] at h1 ⊢
    rw [LoopSemStateFiniteExact.evaluate] at h1; cases h1; rfl
  | cons p ps ih =>
    simp only [List.cons_append, loopNestedSeqHOL] at h1 ⊢
    rw [LoopSemStateFiniteExact.evaluate_seq] at h1
    rcases hp : LoopSemStateFiniteExact.evaluate p s with ⟨rp, sp⟩
    rw [hp] at h1
    cases rp with
    | some _ => simp at h1
    | none =>
      rw [loopRvBudget_seq_eq, loopRvBudget_seq_eq, hp]
      simp only at h1 ⊢
      rw [ih sp h1, Nat.add_assoc]

theorem loopRvBudget_nestedSeq_zero (Sc Sl Sr : Nat)
    (ps : List (HolLoopProg width)) (s : LoopSemStateFiniteExact width σ)
    (hz : ps.all loopZeroBudget = true) :
    loopRvBudget Sc Sl Sr (loopNestedSeqHOL ps) s = 0 :=
  loopRvBudget_eq_zero_of_zeroBudget Sc Sl Sr _ s (by rw [loopZeroBudget_nestedSeq]; exact hz)

theorem loopRvBudget_compile_leaf (Sc Sl Sr : Nat) (ct : CrepToLoopContextExact) (l : NumSet)
    (p : CrepProgHOL width) (hp : IsLeaf p) (s : CrepSemHOLState width σ)
    (t : LoopSemStateFiniteExact width σ) :
    loopRvBudget Sc Sl Sr (compileHOLExact ct l p) t ≤ crepRvBudget Sc Sl Sr p s := by
  cases p with
  | dec _ _ _ | seq _ _ | ite _ _ _ | «while» _ _ | call _ _ _ => simp [IsLeaf] at hp
  | skip | «break» _ | «continue» _ | tick => simp [compileHOLExact, loopRvBudget]
  | raise _ =>
    simp only [compileHOLExact, crepRvBudget]
    rw [loopRvBudget_seq_eq, loopRvBudget_assign]
    cases LoopSemStateFiniteExact.evaluate (.assign (ct.vmax + 1) _) t with
    | mk r _ => cases r <;> simp [loopRvBudget]
  | primitive _ _ _ =>
    simp only [compileHOLExact]
    split <;> simp [loopRvBudget]
  | extCall _ _ _ _ _ =>
    simp only [compileHOLExact]
    split <;> simp [loopRvBudget]
  | assign n e =>
    simp only [compileHOLExact]
    cases ct.vars.lookup n with
    | none => simp [loopRvBudget]
    | some v0 =>
      rcases hA : compileExpHOLExact ct (ct.vmax + 1) l e with ⟨c, v, m, o⟩
      have hz := compileExp_zeroBudget ct (ct.vmax + 1) l e; simp only [hA] at hz
      have h0 := loopRvBudget_nestedSeq_zero Sc Sl Sr (c ++ [.assign v0 v]) t
        (by simp [hz, loopZeroBudget])
      simp only [h0]; exact Nat.zero_le _
  | shMem op n e =>
    simp only [compileHOLExact, crepRvBudget]
    cases hlu : ct.vars.lookup n with
    | none => simp [loopRvBudget]
    | some mn =>
      rcases hA : compileExpHOLExact ct (ct.vmax + 1) l e with ⟨c, v, m, o⟩
      have hz := compileExp_zeroBudget ct (ct.vmax + 1) l e; rw [hA] at hz
      rcases he : LoopSemStateFiniteExact.evaluate (loopNestedSeqHOL c) t with ⟨r, t1⟩
      cases r with
      | some _ =>
        have hle : loopRvBudget Sc Sl Sr (loopNestedSeqHOL (c ++ [.shMem op mn v])) t = 0 := by
          clear hA
          induction c generalizing t with
          | nil => rw [loopNestedSeqHOL, LoopSemStateFiniteExact.evaluate] at he; cases he
          | cons a as ih =>
            simp only [List.all_cons, Bool.and_eq_true] at hz
            simp only [List.cons_append, loopNestedSeqHOL] at he ⊢
            rw [LoopSemStateFiniteExact.evaluate_seq] at he
            rw [loopRvBudget_seq_eq]
            rcases ha : LoopSemStateFiniteExact.evaluate a t with ⟨ra, ta⟩
            rw [ha] at he
            have h0a := loopRvBudget_eq_zero_of_zeroBudget Sc Sl Sr a t hz.1
            cases ra with
            | some _ => simp only [ha]; exact h0a
            | none => simp only at he ⊢; rw [h0a, Nat.zero_add]; exact ih ta hz.2 he
        simp only [hlu, hA]; omega
      | none =>
        rw [loopRvBudget_nestedSeq_append Sc Sl Sr c _ t t1 he,
          loopRvBudget_nestedSeq_zero Sc Sl Sr c t hz, Nat.zero_add]
        simp [loopNestedSeqHOL, loopRvBudget_seq_eq]
        cases LoopSemStateFiniteExact.evaluate (.shMem op mn v) t1 with
        | mk r' _ => cases r' <;> simp [loopRvBudget]
  | storeGlob a e =>
    simp only [compileHOLExact]
    rcases hA : compileExpHOLExact ct (ct.vmax + 1) l e with ⟨c, v, m, o⟩
    have hz := compileExp_zeroBudget ct (ct.vmax + 1) l e; simp only [hA] at hz
    have h0 := loopRvBudget_nestedSeq_zero Sc Sl Sr (c ++ [.setGlobal a v]) t
      (by simp [hz, loopZeroBudget])
    simp only [h0]; exact Nat.zero_le _
  | «return» es =>
    simp only [compileHOLExact]
    rcases hA : compileExpsHOLExact ct (ct.vmax + 1) l es with ⟨c, vs, m, o⟩
    have hz := compileExps_zeroBudget ct (ct.vmax + 1) l es; simp only [hA] at hz
    have hz2 := zipWith_assign_zeroBudget (width := width) (fun x => x) (genTemps m vs.length) vs
    have h0 := loopRvBudget_nestedSeq_zero Sc Sl Sr
      (c ++ List.zipWith (fun x y => HolLoopProg.assign x y) (genTemps m vs.length) vs ++
        [.return (genTemps m vs.length)]) t (by simp [hz, hz2, loopZeroBudget])
    simp only [h0]; exact Nat.zero_le _
  | store a v =>
    simp only [compileHOLExact]
    rcases hA : compileExpHOLExact ct (ct.vmax + 1) l a with ⟨c, x, m, o⟩
    rcases hB : compileExpHOLExact ct m o v with ⟨c', x', m', o'⟩
    have hza := compileExp_zeroBudget ct (ct.vmax + 1) l a; simp only [hA] at hza
    have hzb := compileExp_zeroBudget ct m o v; simp only [hB] at hzb
    have h0 := loopRvBudget_nestedSeq_zero Sc Sl Sr
      (c ++ c' ++ [.assign m' x', .store x m']) t
      (by simp [hza, hzb, loopZeroBudget])
    simp only [h0]; exact Nat.zero_le _
  | store32 a v =>
    simp only [compileHOLExact]
    rcases hA : compileExpHOLExact ct (ct.vmax + 1) l a with ⟨c, x, m, o⟩
    rcases hB : compileExpHOLExact ct m o v with ⟨c', x', m', o'⟩
    have hza := compileExp_zeroBudget ct (ct.vmax + 1) l a; simp only [hA] at hza
    have hzb := compileExp_zeroBudget ct m o v; simp only [hB] at hzb
    have h0 := loopRvBudget_nestedSeq_zero Sc Sl Sr
      (c ++ c' ++ [.assign m' x, .assign (m' + 1) x', .store32 m' (m' + 1)]) t
      (by simp [hza, hzb, loopZeroBudget])
    simp only [h0]; exact Nat.zero_le _
  | storeByte a v =>
    simp only [compileHOLExact]
    rcases hA : compileExpHOLExact ct (ct.vmax + 1) l a with ⟨c, x, m, o⟩
    rcases hB : compileExpHOLExact ct m o v with ⟨c', x', m', o'⟩
    have hza := compileExp_zeroBudget ct (ct.vmax + 1) l a; simp only [hA] at hza
    have hzb := compileExp_zeroBudget ct m o v; simp only [hB] at hzb
    have h0 := loopRvBudget_nestedSeq_zero Sc Sl Sr
      (c ++ c' ++ [.assign m' x, .assign (m' + 1) x', .storeByte m' (m' + 1)]) t
      (by simp [hza, hzb, loopZeroBudget])
    simp only [h0]; exact Nat.zero_le _

/-- **`crep_to_loop` preserves RISC-V budget (`loopRvBudget ≤ crepRvBudget`)** for every
non-error, non-timeout Crep execution and any matching non-timeout Loop execution. -/
theorem crepToLoop_rvBudget_le (Sc Sl Sr : Nat) :
    ∀ (p : CrepProgHOL width) (s : CrepSemHOLState width σ)
      (res : Option (CrepResultHOLExact width)) (s1 : CrepSemHOLState width σ)
      (t : LoopSemStateFiniteExact width σ) (ctxt : CrepToLoopContextExact) (l : NumSet)
      (ck : Nat) (res1 : Option (LoopSemStateFiniteExact.LoopResultExact width))
      (t1 : LoopSemStateFiniteExact width σ),
      evalCrepSemHOLProgExact s p = (res, s1) →
      res ≠ some .error → res ≠ some .timeOut →
      crepToLoopStateRelExact s t →
      crepToLoopMemRelHOLExact s.memory t.memory s.memaddrs →
      crepToLoopGlobalsRelHOLExact s.globals t.globals →
      crepToLoopCodeRelExact ctxt s.code t.code →
      crepToLoopLocalsRelExact ctxt l s.locals t.locals →
      LoopSemStateFiniteExact.evaluate (compileHOLExact ctxt l p)
        { t with clock := t.clock + ck } = (res1, t1) →
      res1 = resultToLoop res →
      loopRvBudget Sc Sl Sr (compileHOLExact ctxt l p) { t with clock := t.clock + ck } ≤
        crepRvBudget Sc Sl Sr p s := by
  intro p s
  induction hcl : (s.clock, sizeOf p) using
      (Prod.lex Nat.lt_wfRel Nat.lt_wfRel).wf.induction generalizing p s with
  | _ mm ih =>
  subst hcl
  have ih' : ∀ q u rq uq tu ctx lv cku r1u t1u,
      Prod.Lex (· < ·) (· < ·) (u.clock, sizeOf q) (s.clock, sizeOf p) →
      evalCrepSemHOLProgExact u q = (rq, uq) →
      rq ≠ some .error → rq ≠ some .timeOut →
      crepToLoopStateRelExact u tu →
      crepToLoopMemRelHOLExact u.memory tu.memory u.memaddrs →
      crepToLoopGlobalsRelHOLExact u.globals tu.globals →
      crepToLoopCodeRelExact ctx u.code tu.code →
      crepToLoopLocalsRelExact ctx lv u.locals tu.locals →
      LoopSemStateFiniteExact.evaluate (compileHOLExact ctx lv q)
        { tu with clock := tu.clock + cku } = (r1u, t1u) →
      r1u = resultToLoop rq →
      loopRvBudget Sc Sl Sr (compileHOLExact ctx lv q) { tu with clock := tu.clock + cku } ≤
        crepRvBudget Sc Sl Sr q u :=
    fun q u rq uq tu ctx lv cku r1u t1u hlt h1 h2 h3 h4 h5 h6 h7 h8 h9 h10 =>
      ih _ hlt q u rfl rq uq tu ctx lv cku r1u t1u h1 h2 h3 h4 h5 h6 h7 h8 h9 h10
  intro res s1 t ctxt l ck res1 t1 hev hne hnt hs hm hg hc hl hrun hres
  have hres1nt : res1 ≠ some .timeOut := by
    rw [hres]; rcases res with _ | v
    · simp [resultToLoop]
    · cases v <;> simp [resultToLoop]
      exact hnt rfl
  have hres1ne : res1 ≠ some .error := by
    rw [hres]; rcases res with _ | v
    · simp [resultToLoop]
    · cases v <;> simp [resultToLoop]
      exact hne rfl
  -- Helper: it suffices to bound `loopRvBudget` at ANY witness `ck'` whose run gives `resultToLoop res`.
  have byWitness : ∀ (ck' : Nat) (t1' : LoopSemStateFiniteExact width σ) {B : Nat},
      LoopSemStateFiniteExact.evaluate (compileHOLExact ctxt l p)
        { t with clock := t.clock + ck' } = (res1, t1') →
      loopRvBudget Sc Sl Sr (compileHOLExact ctxt l p) { t with clock := t.clock + ck' } ≤ B →
      loopRvBudget Sc Sl Sr (compileHOLExact ctxt l p) { t with clock := t.clock + ck } ≤ B := by
    intro ck' t1' B hrun' hle
    rw [loopRvBudget_clock_indep Sc Sl Sr _ t (t.clock + ck) (t.clock + ck') res1 res1 t1 t1'
      hrun hrun' hres1nt hres1ne hres1nt hres1ne]
    exact hle
  cases p with
  | skip | primitive _ _ _ | assign _ _ | store _ _ | store32 _ _ | storeByte _ _ | storeGlob _ _
  | shMem _ _ _ | «break» _ | «continue» _ | «return» _ | raise _ | tick | extCall _ _ _ _ _ =>
    exact loopRvBudget_compile_leaf Sc Sl Sr ctxt l _ (by simp [IsLeaf]) s _
  | seq c1 c2 =>
    rw [evalCrepSemHOLProgExact_seq_holShape] at hev
    rw [crepRvBudget]
    rcases he1 : evalCrepSemHOLProgExact s c1 with ⟨r1, s1'⟩
    rw [he1] at hev
    cases r1 with
    | some v =>
      simp only [Option.some_ne_none, ↓reduceIte, Prod.mk.injEq] at hev
      obtain ⟨rfl, hs1eq⟩ := hev; subst hs1eq
      obtain ⟨ck1, r1', t1', hrun1, _, _, _, _, hr1', _⟩ :=
        crepToLoopNcompileCorrectOf c1 s (some v) s1' t ctxt l he1 hne hs hm hg hc hl
      have hr1'some : r1' ≠ none := by rw [hr1']; cases v <;> simp [resultToLoop]
      have hrunW : LoopSemStateFiniteExact.evaluate (compileHOLExact ctxt l (.seq c1 c2))
          { t with clock := t.clock + ck1 } = (res1, t1') := by
        rw [compileHOLExact, LoopSemStateFiniteExact.evaluate_seq, hrun1]
        cases hr1eq : r1' with
        | none => exact absurd hr1eq hr1'some
        | some x => simp only; rw [← hr1eq, hr1', ← hres]
      refine byWitness ck1 t1' hrunW ?_
      rw [compileHOLExact, loopRvBudget_seq_eq, hrun1]
      cases hr1eq : r1' with
      | none => exact absurd hr1eq hr1'some
      | some x =>
        simp only
        exact ih' c1 s (some v) s1' t ctxt l ck1 (some x) t1' (Prod.Lex.right _ (by simp; omega))
          he1 hne hnt hs hm hg hc hl (hr1eq ▸ hrun1) (hr1eq ▸ hr1')
    | none =>
      simp only [↓reduceIte] at hev
      obtain ⟨ck1, r1', t1', hrun1, hs1, hm1, hg1, hc1, hr1', hl1⟩ :=
        crepToLoopNcompileCorrectOf c1 s none s1' t ctxt l he1 (by simp) hs hm hg hc hl
      have hr1'n : r1' = none := by simpa [resultToLoop] using hr1'
      subst hr1'n
      obtain ⟨ck2, r2', t2', hrun2, _, _, _, _, hr2', _⟩ :=
        crepToLoopNcompileCorrectOf c2 s1' res s1 t1' ctxt l hev hne hs1 hm1 hg1 hc1 hl1
      have hrun1L : LoopSemStateFiniteExact.evaluate (compileHOLExact ctxt l c1)
          { t with clock := t.clock + (ck1 + ck2) } = (none, { t1' with clock := t1'.clock + ck2 }) := by
        simpa [Nat.add_assoc] using LoopSemStateFiniteExact.evaluate_add_clock_eq
          (compileHOLExact ctxt l c1) { t with clock := t.clock + ck1 } none t1' ck2 hrun1 (by simp)
      have hrunW : LoopSemStateFiniteExact.evaluate (compileHOLExact ctxt l (.seq c1 c2))
          { t with clock := t.clock + (ck1 + ck2) } = (res1, t2') := by
        rw [compileHOLExact, LoopSemStateFiniteExact.evaluate_seq, hrun1L]; simp only
        rw [hrun2, hr2', hres]
      refine byWitness (ck1 + ck2) t2' hrunW ?_
      rw [compileHOLExact, loopRvBudget_seq_eq, hrun1L]; simp only
      have hb1 := ih' c1 s none s1' t ctxt l (ck1 + ck2) none { t1' with clock := t1'.clock + ck2 }
        (Prod.Lex.right _ (by simp; omega)) he1 (by simp) (by simp) hs hm hg hc hl hrun1L rfl
      have hclk1 := evalCrepSemHOLProgExact_clock_le s c1; rw [he1] at hclk1
      have hlt2 : Prod.Lex (· < ·) (· < ·) (s1'.clock, sizeOf c2) (s.clock, sizeOf (CrepProgHOL.seq c1 c2)) := by
        rcases Nat.lt_or_eq_of_le hclk1 with hlt | heq
        · exact Prod.Lex.left _ _ hlt
        · exact heq ▸ Prod.Lex.right _ (by simp; omega)
      have hb2 := ih' c2 s1' res s1 t1' ctxt l ck2 r2' t2' hlt2 hev hne hnt hs1 hm1 hg1 hc1 hl1 hrun2 hr2'
      omega
  | dec name e body =>
    rw [evalCrepSemHOLProgExact_dec_holShape] at hev
    rw [crepRvBudget.eq_def]
    cases he1 : evalCrepSemHOLExp s e with
    | none => simp [he1] at hev; exact absurd hev.1.symm hne
    | some val =>
      simp only [he1] at hev ⊢
      let sB : CrepSemHOLState width σ := { s with locals := s.locals.updateEq (name, val) }
      rcases hb : evalCrepSemHOLProgExact sB body with ⟨rb, sb⟩
      rw [hb] at hev; simp only [Prod.mk.injEq] at hev; obtain ⟨rfl, _⟩ := hev
      rcases hC : compileExpHOLExact ctxt (ctxt.vmax + 1) l e with ⟨np, le, tmp, nl⟩
      obtain ⟨ck1, st, h1, h1v, h1s, h1m, h1g, h1c, h1l⟩ :=
        crepToLoop_comp_exp_preserves_eval s e val t ctxt (ctxt.vmax + 1) l np le tmp nl
          ⟨he1, hs, hm, hg, hc, hl, hC, Nat.lt_succ_self _⟩
      obtain ⟨hNoC, hTmpB, hNl⟩ := compile_exp_out_rel ctxt (ctxt.vmax + 1) l e np le tmp nl hC
      have hLocBef : crepToLoopLocalsRelExact ctxt l s.locals st.locals := by
        refine ⟨h1l.1, h1l.2.1, fun k hk => h1l.2.2.1 k (hNl ▸ cut_sets_union_domain_subset _ l hNoC k hk),
          fun vn v hv => ?_⟩
        obtain ⟨n, h1', h2', _⟩ := hl.2.2.2 vn v hv
        obtain ⟨n', h1'', _, h3''⟩ := h1l.2.2.2 vn v hv
        have : n' = n := Option.some.inj (h1''.symm.trans h1'); subst this
        exact ⟨n', h1'', h2', h3''⟩
      let bodyCtxt : CrepToLoopContextExact := { ctxt with vars := ctxt.vars.updateEq (name, tmp), vmax := tmp }
      let bodyLive : NumSet := sptInsert tmp () l
      let tB : LoopSemStateFiniteExact width σ := LoopSemStateFiniteExact.setVar tmp (wlabWlocExact val) st
      have hBLoc : crepToLoopLocalsRelExact bodyCtxt bodyLive sB.locals tB.locals := by
        have hw : (wlabWlocExact : HolWordLab width → WordLocW width) = wlabWlocHOL := by
          funext v; cases v; rfl
        have hEnt := crepToLoopNcompileDecLocalsEnter ctxt l s.locals st.locals name tmp val hLocBef (by omega)
        rw [← hw] at hEnt
        simpa [sB, tB, bodyLive, bodyCtxt, CrepSemHOLState.setVar, LoopSemStateFiniteExact.setVar] using hEnt
      obtain ⟨ck2, r2', t2', hrun2, _, _, _, _, hr2', _⟩ :=
        crepToLoopNcompileCorrectOf body sB rb sb tB bodyCtxt bodyLive hb hne h1s h1m h1g
          (by simpa [bodyCtxt, crepToLoopCodeRelExact, tB, LoopSemStateFiniteExact.setVar] using h1c) hBLoc
      have h1L : LoopSemStateFiniteExact.evaluate (loopNestedSeqHOL np)
          { t with clock := t.clock + (ck1 + ck2) } = (none, { st with clock := st.clock + ck2 }) := by
        simpa [Nat.add_assoc] using LoopSemStateFiniteExact.evaluate_add_clock_eq
          (loopNestedSeqHOL np) { t with clock := t.clock + ck1 } none st ck2 h1 (by simp)
      have hAss : LoopSemStateFiniteExact.evaluate (.assign tmp le) { st with clock := st.clock + ck2 } =
          (none, { tB with clock := tB.clock + ck2 }) := by
        rw [LoopSemStateFiniteExact.evaluate.eq_3]
        simp [LoopSemStateFiniteExact.eval_upd_clock_eq, h1v, tB, LoopSemStateFiniteExact.setVar]
      have hrunW : LoopSemStateFiniteExact.evaluate (compileHOLExact ctxt l (.dec name e body))
          { t with clock := t.clock + (ck1 + ck2) } = (res1, t2') := by
        rw [compileHOLExact, hC, LoopSemStateFiniteExact.evaluate_seq, h1L]; simp only
        rw [LoopSemStateFiniteExact.evaluate_seq, hAss]; simp only
        rw [hrun2, hr2', hres]
      refine byWitness (ck1 + ck2) t2' hrunW ?_
      have hzb := compileExp_zeroBudget ctxt (ctxt.vmax + 1) l e; rw [hC] at hzb
      rw [compileHOLExact, hC, loopRvBudget_seq_eq, h1L]; simp only
      rw [loopRvBudget_nestedSeq_zero Sc Sl Sr np _ hzb, Nat.zero_add,
        loopRvBudget_seq_eq, hAss]; simp only
      rw [loopRvBudget_assign, Nat.zero_add]
      exact ih' body sB rb sb tB bodyCtxt bodyLive ck2 r2' t2'
        (Prod.Lex.right _ (by simp; omega)) hb hne hnt h1s h1m h1g
        (by simpa [bodyCtxt, crepToLoopCodeRelExact, tB, LoopSemStateFiniteExact.setVar] using h1c)
        hBLoc hrun2 hr2'
  | ite e c1 c2 =>
    rw [evalCrepSemHOLProgExact_eq_evaluate_def] at hev; simp only at hev
    rw [crepRvBudget]
    cases he1 : evalCrepSemHOLExp s e with
    | none => simp [he1] at hev; exact absurd hev.1.symm hne
    | some x =>
      cases x with
      | word w =>
        simp only [he1] at hev ⊢
        rcases hC : compileExpHOLExact ctxt (ctxt.vmax + 1) l e with ⟨np, le, tmp, nl⟩
        obtain ⟨ck1, st, h1, h1v, h1s, h1m, h1g, h1c, h1l⟩ :=
          crepToLoop_comp_exp_preserves_eval s e (.word w) t ctxt (ctxt.vmax + 1) l np le tmp nl
            ⟨he1, hs, hm, hg, hc, hl, hC, Nat.lt_succ_self _⟩
        obtain ⟨hNoC, hTmpB, hNl⟩ := compile_exp_out_rel ctxt (ctxt.vmax + 1) l e np le tmp nl hC
        have hl' : crepToLoopLocalsRelExact ctxt l s.locals
            (LoopSemStateFiniteExact.setVar tmp (.word w) st).locals := by
          refine ⟨h1l.1, h1l.2.1, fun k hk =>
            (sptMem_sptInsert k tmp _ _).mpr (Or.inr (h1l.2.2.1 k (hNl ▸ cut_sets_union_domain_subset _ l hNoC k hk))),
            fun vn val hval => ?_⟩
          obtain ⟨n, hn1, hn2, _⟩ := hl.2.2.2 vn val hval
          obtain ⟨n', hn1', _, hn3'⟩ := h1l.2.2.2 vn val hval
          have hnEq : n' = n := Option.some.inj (hn1'.symm.trans hn1); subst hnEq
          have hle := h1l.2.1 vn n' hn1'
          refine ⟨n', hn1', hn2, ?_⟩
          simp only [LoopSemStateFiniteExact.setVar, sptLookup_sptInsert]
          rw [if_neg (by omega)]; exact hn3'
        let st' : LoopSemStateFiniteExact width σ := LoopSemStateFiniteExact.setVar tmp (.word w) st
        let br := if w ≠ 0 then c1 else c2
        obtain ⟨ck2, r2', t2', hrun2, _, _, _, _, hr2', hl2⟩ :=
          crepToLoopNcompileCorrectOf br s res s1 st' ctxt l hev hne h1s h1m h1g h1c hl'
        have hcomp : compileHOLExact ctxt l (.ite e c1 c2) =
            loopNestedSeqHOL (np ++ [.assign tmp le,
              .ite .notEqual tmp (.imm (0 : BitVec width))
                (compileHOLExact ctxt l c1) (compileHOLExact ctxt l c2) l]) := by
          rw [compileHOLExact, hC]
        have hzb := compileExp_zeroBudget ctxt (ctxt.vmax + 1) l e; simp only [hC] at hzb
        have htail : ∀ k, LoopSemStateFiniteExact.evaluate
            (loopNestedSeqHOL [.assign tmp le,
              .ite .notEqual tmp (.imm (0 : BitVec width))
                (compileHOLExact ctxt l c1) (compileHOLExact ctxt l c2) l])
            { st with clock := st.clock + k } =
            LoopSemStateFiniteExact.cutRes l
              (LoopSemStateFiniteExact.evaluate (compileHOLExact ctxt l br)
                { st' with clock := st'.clock + k }) := by
          intro k
          have hle : LoopSemStateFiniteExact.eval { st with clock := st.clock + k } le = some (.word w) := by
            rw [LoopSemStateFiniteExact.eval_upd_clock_eq]; simpa [wlabWlocExact] using h1v
          simp only [loopNestedSeqHOL, LoopSemStateFiniteExact.evaluate_seq,
            LoopSemStateFiniteExact.evaluate, hle, LoopSemStateFiniteExact.setVar,
            sptLookup_sptInsert, if_true, LoopSemStateFiniteExact.getVarImm, wordCmpHOL, br, st']
          by_cases hw : w = 0
          · simp only [hw, beq_self_eq_true, Bool.not_true, Bool.false_eq_true, if_false,
              ne_eq, not_true_eq_false]
            split <;> rename_i h <;> exact h.symm
          · have hb : (w == 0) = false := by simpa using hw
            simp only [hb, Bool.not_false, if_true, ne_eq, hw, not_false_eq_true]
            split <;> rename_i h <;> exact h.symm
        have hbudTail : ∀ k, loopRvBudget Sc Sl Sr
            (loopNestedSeqHOL [.assign tmp le,
              .ite .notEqual tmp (.imm (0 : BitVec width))
                (compileHOLExact ctxt l c1) (compileHOLExact ctxt l c2) l])
            { st with clock := st.clock + k } =
            loopRvBudget Sc Sl Sr (compileHOLExact ctxt l br)
              { st' with clock := st'.clock + k } := by
          intro k
          have hle : LoopSemStateFiniteExact.eval { st with clock := st.clock + k } le = some (.word w) := by
            rw [LoopSemStateFiniteExact.eval_upd_clock_eq]; simpa [wlabWlocExact] using h1v
          simp only [loopNestedSeqHOL, loopRvBudget_seq_eq, LoopSemStateFiniteExact.evaluate.eq_3,
            hle, loopRvBudget_assign, loopRvBudget_skip, Nat.zero_add, Nat.add_zero]
          split <;>
          · rw [loopRvBudget]
            simp only [LoopSemStateFiniteExact.setVar, sptLookup_sptInsert, if_true,
              LoopSemStateFiniteExact.getVarImm, wordCmpHOL, br, st']
            by_cases hw : w = 0
            · subst hw; simp
            · have hne : w ≠ 0#width := by simpa using hw
              simp [hne]
        have h1L : ∀ k, LoopSemStateFiniteExact.evaluate (loopNestedSeqHOL np)
            { t with clock := t.clock + (ck1 + k) } = (none, { st with clock := st.clock + k }) := by
          intro k
          simpa [Nat.add_assoc] using LoopSemStateFiniteExact.evaluate_add_clock_eq
            (loopNestedSeqHOL np) { t with clock := t.clock + ck1 } none st k h1 (by simp)
        have hszBr : sizeOf br < sizeOf (CrepProgHOL.ite e c1 c2) := by
          dsimp only [br]; split <;> simp <;> omega
        cases res with
        | none =>
          have hr2n : r2' = none := by simpa [resultToLoop] using hr2'
          subst hr2n
          have h2k : LoopSemStateFiniteExact.evaluate (compileHOLExact ctxt l br)
              { st' with clock := st'.clock + (ck2 + 1) } =
              (none, { t2' with clock := t2'.clock + 1 }) := by
            simpa [Nat.add_assoc] using LoopSemStateFiniteExact.evaluate_add_clock_eq
              (compileHOLExact ctxt l br) { st' with clock := st'.clock + ck2 }
              none t2' 1 hrun2 (by simp)
          have hcut : LoopSemStateFiniteExact.cutRes l (none, { t2' with clock := t2'.clock + 1 }) =
              (none, { t2' with locals := sptInter t2'.locals l }) := by
            rw [LoopSemStateFiniteExact.cutRes]; simp only
            rw [LoopSemStateFiniteExact.cutState_of_subset l { t2' with clock := t2'.clock + 1 }
              (fun k hk => hl2.2.2.1 k hk)]
            simp [LoopSemStateFiniteExact.decClock]
          have hrunW : LoopSemStateFiniteExact.evaluate (compileHOLExact ctxt l (.ite e c1 c2))
              { t with clock := t.clock + (ck1 + (ck2 + 1)) } = (res1, { t2' with locals := sptInter t2'.locals l }) := by
            rw [hcomp, LoopSemStateFiniteExact.evaluate_nested_seq_append_none np _ _ _ (h1L (ck2 + 1)),
              htail, h2k, hcut, hres]; rfl
          refine byWitness (ck1 + (ck2 + 1)) _ hrunW ?_
          rw [hcomp, loopRvBudget_nestedSeq_append Sc Sl Sr np _ _ _ (h1L (ck2 + 1)),
            loopRvBudget_nestedSeq_zero Sc Sl Sr np _ hzb, Nat.zero_add, hbudTail]
          have hbudBr := ih' br s none s1 st' ctxt l
            (ck2 + 1) none { t2' with clock := t2'.clock + 1 } (Prod.Lex.right _ hszBr)
            hev hne hnt h1s h1m h1g h1c hl' h2k rfl
          dsimp only [br] at hbudBr ⊢
          by_cases hw : w = 0 <;>
            simp only [hw, ne_eq, not_true_eq_false, not_false_eq_true, ↓reduceIte] at hbudBr ⊢ <;>
            exact hbudBr
        | some v =>
          obtain ⟨x, hx⟩ : ∃ x, r2' = some x := by cases v <;> simp only [resultToLoop] at hr2' <;> exact ⟨_, hr2'⟩
          have hrunW : LoopSemStateFiniteExact.evaluate (compileHOLExact ctxt l (.ite e c1 c2))
              { t with clock := t.clock + (ck1 + ck2) } = (res1, t2') := by
            rw [hcomp, LoopSemStateFiniteExact.evaluate_nested_seq_append_none np _ _ _ (h1L ck2),
              htail, hrun2, hx]
            simp only [LoopSemStateFiniteExact.cutRes]
            rw [← hx, hr2', ← hres]
          refine byWitness (ck1 + ck2) t2' hrunW ?_
          rw [hcomp, loopRvBudget_nestedSeq_append Sc Sl Sr np _ _ _ (h1L ck2),
            loopRvBudget_nestedSeq_zero Sc Sl Sr np _ hzb, Nat.zero_add, hbudTail]
          have hbudBr := ih' br s (some v) s1 st' ctxt l
            ck2 r2' t2' (Prod.Lex.right _ hszBr) hev hne hnt h1s h1m h1g h1c hl' hrun2 hr2'
          dsimp only [br] at hbudBr ⊢
          by_cases hw : w = 0 <;>
            simp only [hw, ne_eq, not_true_eq_false, not_false_eq_true, ↓reduceIte] at hbudBr ⊢ <;>
            exact hbudBr
  | «while» e c =>
    rw [evalCrepSemHOLProgExact_eq_evaluate_def] at hev; simp only at hev
    rw [crepRvBudget]
    cases he1 : evalCrepSemHOLExp s e with
    | none => simp [he1] at hev; exact absurd hev.1.symm hne
    | some x =>
      cases x with
      | word w =>
        simp only [he1] at hev ⊢
        rcases hC : compileExpHOLExact ctxt (ctxt.vmax + 1) l e with ⟨np, le, tmp, nl⟩
        obtain ⟨hNoC, hTmpB, hNl⟩ := compile_exp_out_rel ctxt (ctxt.vmax + 1) l e np le tmp nl hC
        have hlnl : ∀ k, sptDomain l k → sptDomain nl k :=
          fun k hk => hNl ▸ cut_sets_union_domain_subset _ l hNoC k hk
        have htmp : ctxt.vmax < tmp := Nat.lt_of_lt_of_le (Nat.lt_succ_self _) hTmpB
        have hzb := compileExp_zeroBudget ctxt (ctxt.vmax + 1) l e; simp only [hC] at hzb
        let B : HolLoopProg width := loopNestedSeqHOL (np ++
          [.assign tmp le,
           .ite .notEqual tmp (.imm (0 : BitVec width))
             (.seq (compileHOLExact ctxt l c) (.continue 0)) (.break 0) l])
        have hcomp : compileHOLExact ctxt l (.while e c) = .loop l B l := by rw [compileHOLExact, hC]
        have hsub : LoopSemStateFiniteExact.sptSubsetLive l t.locals := hl.2.2.1
        by_cases hw : w = 0
        · -- False case: 0 budget!
          subst hw
          simp only [ne_eq, not_true_eq_false, ↓reduceIte, Prod.mk.injEq] at hev ⊢
          obtain ⟨rfl, rfl⟩ := hev
          obtain ⟨ck1, st, h1, h1v, h1s, h1m, h1g, h1c, h1l⟩ :=
            crepToLoop_comp_exp_preserves_eval s e (.word 0) { t with locals := sptInter t.locals l }
              ctxt (ctxt.vmax + 1) l np le tmp nl
              ⟨he1, hs, hm, hg, hc, locals_rel_inter ctxt l s.locals t.locals hl, hC, Nat.lt_succ_self _⟩
          have hentry : LoopSemStateFiniteExact.cutRes l (none, { t with clock := t.clock + (ck1 + 2) }) =
              (none, { t with locals := sptInter t.locals l, clock := t.clock + (ck1 + 1) }) := by
            rw [LoopSemStateFiniteExact.cutRes]; simp only
            rw [LoopSemStateFiniteExact.cutState_of_subset l { t with clock := t.clock + (ck1 + 2) }
              (by simpa using hsub)]
            simp [LoopSemStateFiniteExact.decClock]
          have h1' : LoopSemStateFiniteExact.evaluate (loopNestedSeqHOL np)
              { t with locals := sptInter t.locals l, clock := t.clock + (ck1 + 1) } =
              (none, { st with clock := st.clock + 1 }) := by
            simpa [Nat.add_assoc] using LoopSemStateFiniteExact.evaluate_add_clock_eq
              (loopNestedSeqHOL np) { t with locals := sptInter t.locals l, clock := t.clock + ck1 }
              none st 1 h1 (by simp)
          have hbody := while_body_eval np le tmp l (compileHOLExact ctxt l c) _ _ 0 h1'
            (by rw [LoopSemStateFiniteExact.eval_upd_clock_eq]; simpa [wlabWlocExact] using h1v)
          rw [if_pos rfl] at hbody
          have hloop := loop_step_break (L' := l) hentry hbody
          have hS : LoopSemStateFiniteExact.sptSubsetLive l
              (LoopSemStateFiniteExact.setVar tmp (.word 0) { st with clock := st.clock + 1 }).locals :=
            fun k hk => (sptMem_sptInsert k tmp _ _).mpr (Or.inr (h1l.2.2.1 k (hlnl k hk)))
          have hexit : LoopSemStateFiniteExact.cutRes l
              (none, LoopSemStateFiniteExact.setVar tmp (.word 0) { st with clock := st.clock + 1 }) =
              (none, { st with locals := sptInter (sptInsert tmp (.word 0) st.locals) l }) := by
            rw [LoopSemStateFiniteExact.cutRes]; simp only
            rw [LoopSemStateFiniteExact.cutState_of_subset l _ hS]
            simp [LoopSemStateFiniteExact.decClock, LoopSemStateFiniteExact.setVar]
          have hrunW : LoopSemStateFiniteExact.evaluate (compileHOLExact ctxt l (.while e c))
              { t with clock := t.clock + (ck1 + 2) } =
              (res1, { st with locals := sptInter (sptInsert tmp (.word 0) st.locals) l }) := by
            rw [hcomp, hloop.trans hexit, hres]; rfl
          refine byWitness (ck1 + 2) _ hrunW ?_
          rw [hcomp, loopRvBudget_loop_eq]
          split
          · rename_i s1' hcEq; rw [hentry] at hcEq; cases hcEq
            split
            · rename_i s2 hbEq; rw [hbody] at hbEq; cases hbEq
            · rename_i s2 hbEq; rw [hbody] at hbEq; cases hbEq
            · rw [show B = loopNestedSeqHOL (np ++ _) from rfl,
                loopRvBudget_nestedSeq_append Sc Sl Sr np _ _ _ h1',
                loopRvBudget_nestedSeq_zero Sc Sl Sr np _ hzb, Nat.zero_add]
              have hle0 : LoopSemStateFiniteExact.eval { st with clock := st.clock + 1 } le = some (.word 0) := by
                rw [LoopSemStateFiniteExact.eval_upd_clock_eq]; simpa [wlabWlocExact] using h1v
              simp only [loopNestedSeqHOL, loopRvBudget_seq_eq, LoopSemStateFiniteExact.evaluate.eq_3,
                hle0, loopRvBudget_assign, loopRvBudget_skip, Nat.zero_add, Nat.add_zero]
              split <;>
              · rw [loopRvBudget.eq_def]
                simp [LoopSemStateFiniteExact.setVar, sptLookup_sptInsert,
                  LoopSemStateFiniteExact.getVarImm, wordCmpHOL, loopRvBudget_break]
          · rename_i _ hcEq; rw [hentry] at hcEq; exact absurd rfl (hcEq _)
        · -- True case
          simp only [ne_eq, hw, not_false_eq_true, ↓reduceIte] at hev ⊢
          by_cases hz : s.clock = 0
          · simp [hz] at hev; exact absurd hev.1.symm hnt
          simp only [hz, ↓reduceDIte, ↓reduceIte] at hev ⊢
          rcases hbodyS : evalCrepSemHOLProgExact (decClockCrepSemHOL s) c with ⟨rb, s1'⟩
          rw [hbodyS] at hev
          have hrbne : rb ≠ some .error := by
            rintro rfl; simp [exitLoopCrepResult] at hev; exact hne hev.1.symm
          have hrbnt : rb ≠ some .timeOut := by
            rintro rfl; simp [exitLoopCrepResult] at hev; exact hnt hev.1.symm
          obtain ⟨hs1, hs2, hs3, hs4, hs5, hs6, hs7⟩ := hs
          have hev' : evalCrepSemHOLExp (decClockCrepSemHOL s) e = some (.word w) := by
            simp only [decClockCrepSemHOL, evalCrepSemHOLExp_upd_clock_eq, he1]
          have hsD : crepToLoopStateRelExact (decClockCrepSemHOL s)
              { t with locals := sptInter t.locals l, clock := t.clock - 1 } :=
            ⟨hs1, hs2, by simp [decClockCrepSemHOL, hs3], hs4, hs5, hs6, hs7⟩
          obtain ⟨ck1, st, h1, h1v, h1s, h1m, h1g, h1c, h1l⟩ :=
            crepToLoop_comp_exp_preserves_eval (decClockCrepSemHOL s) e (.word w)
              { t with locals := sptInter t.locals l, clock := t.clock - 1 }
              ctxt (ctxt.vmax + 1) l np le tmp nl
              ⟨hev', hsD, hm, hg, hc, locals_rel_inter ctxt l s.locals t.locals hl, hC, Nat.lt_succ_self _⟩
          let st' : LoopSemStateFiniteExact width σ := LoopSemStateFiniteExact.setVar tmp (.word w) st
          have hlIns := locals_rel_insert_of ctxt l nl s.locals _ st.locals
            (locals_rel_inter ctxt l s.locals t.locals hl) h1l hlnl tmp htmp (.word w)
          obtain ⟨ck2, rb', t1', h2, h2s, h2m, h2g, h2c, h2r, h2l⟩ :=
            crepToLoopNcompileCorrectOf c (decClockCrepSemHOL s) rb s1' st' ctxt l hbodyS hrbne h1s h1m h1g h1c hlIns
          have hentryK : ∀ k, LoopSemStateFiniteExact.cutRes l (none, { t with clock := t.clock + (ck1 + k) }) =
              (none, { t with locals := sptInter t.locals l, clock := t.clock - 1 + (ck1 + k) }) := by
            intro k
            rw [LoopSemStateFiniteExact.cutRes]; simp only
            rw [LoopSemStateFiniteExact.cutState_of_subset l { t with clock := t.clock + (ck1 + k) }
              (by simpa using hsub)]
            simp only [LoopSemStateFiniteExact.decClock, show ¬ t.clock + (ck1 + k) = 0 by omega, ↓reduceIte,
              Prod.mk.injEq, true_and]
            congr 1; omega
          have h1K : ∀ k, LoopSemStateFiniteExact.evaluate (loopNestedSeqHOL np)
              { t with locals := sptInter t.locals l, clock := t.clock - 1 + (ck1 + k) } =
              (none, { st with clock := st.clock + k }) := by
            intro k
            simpa [Nat.add_assoc] using LoopSemStateFiniteExact.evaluate_add_clock_eq
              (loopNestedSeqHOL np) { t with locals := sptInter t.locals l, clock := t.clock - 1 + ck1 }
              none st k h1 (by simp)
          have hbodyK : ∀ k, LoopSemStateFiniteExact.evaluate B
              { t with locals := sptInter t.locals l, clock := t.clock - 1 + (ck1 + k) } =
              LoopSemStateFiniteExact.cutRes l
                (LoopSemStateFiniteExact.evaluate (.seq (compileHOLExact ctxt l c) (.continue 0))
                  { st' with clock := st'.clock + k }) := by
            intro k
            have := while_body_eval np le tmp l (compileHOLExact ctxt l c) _ _ w (h1K k)
              (by rw [LoopSemStateFiniteExact.eval_upd_clock_eq]; simpa [wlabWlocExact] using h1v)
            rw [if_neg hw] at this; exact this
          have hbudBK : ∀ k, loopRvBudget Sc Sl Sr B
              { t with locals := sptInter t.locals l, clock := t.clock - 1 + (ck1 + k) } =
              loopRvBudget Sc Sl Sr (compileHOLExact ctxt l c)
                { st' with clock := st'.clock + k } := by
            intro k
            rw [show B = loopNestedSeqHOL (np ++ _) from rfl,
              loopRvBudget_nestedSeq_append Sc Sl Sr np _ _ _ (h1K k),
              loopRvBudget_nestedSeq_zero Sc Sl Sr np _ hzb, Nat.zero_add]
            have hleW : LoopSemStateFiniteExact.eval { st with clock := st.clock + k } le = some (.word w) := by
              rw [LoopSemStateFiniteExact.eval_upd_clock_eq]; simpa [wlabWlocExact] using h1v
            simp only [loopNestedSeqHOL, loopRvBudget_seq_eq, LoopSemStateFiniteExact.evaluate.eq_3,
              hleW, loopRvBudget_assign, loopRvBudget_skip, Nat.zero_add, Nat.add_zero]
            split <;>
            · rw [loopRvBudget]
              have hbw : (w == 0) = false := by simpa using hw
              simp only [LoopSemStateFiniteExact.setVar, sptLookup_sptInsert, if_true,
                LoopSemStateFiniteExact.getVarImm, wordCmpHOL, hbw, Bool.not_false, ↓reduceIte,
                loopRvBudget_seq_eq, loopRvBudget_continue, Nat.add_zero]
              split <;> rfl
          have hs1clk : s1'.clock < s.clock := by
            have := evalCrepSemHOLProgExact_clock_le (decClockCrepSemHOL s) c
            rw [hbodyS] at this; simp [decClockCrepSemHOL] at this; omega
          have hcontCase : (rb = none ∨ rb = some (.continue 0)) →
              evalCrepSemHOLProgExact s1' (.while e c) = (res, s1) →
              crepToLoopLocalsRelExact ctxt l s1'.locals t1'.locals →
              (∀ k, LoopSemStateFiniteExact.evaluate (.seq (compileHOLExact ctxt l c) (.continue 0))
                { st' with clock := st'.clock + (ck2 + k) } =
                (some (.continue 0), { t1' with clock := t1'.clock + k })) →
              loopRvBudget Sc Sl Sr (compileHOLExact ctxt l (.while e c))
                { t with clock := t.clock + ck } ≤
                crepRvBudget Sc Sl Sr c (decClockCrepSemHOL s) + (Sl + 2) +
                  crepRvBudget Sc Sl Sr (.while e c) s1' := by
            intro hrb hW h2l' hseqC
            obtain ⟨ck3, r3', t3', h3, _, _, _, _, hr3', _⟩ :=
              crepToLoopNcompileCorrectOf (.while e c) s1' res s1 t1' ctxt l hW hne h2s h2m h2g h2c h2l'
            rw [hcomp] at h3
            have hbEv : LoopSemStateFiniteExact.evaluate B
                { t with locals := sptInter t.locals l, clock := t.clock - 1 + (ck1 + (ck2 + ck3)) } =
                (some (.continue 0), { t1' with clock := t1'.clock + ck3 }) := by
              rw [hbodyK, hseqC]; rfl
            have hrunW : LoopSemStateFiniteExact.evaluate (compileHOLExact ctxt l (.while e c))
                { t with clock := t.clock + (ck1 + (ck2 + ck3)) } = (res1, t3') := by
              rw [hcomp, (loop_step_continue (hentryK _) hbEv).trans h3, hr3', hres]
            refine byWitness (ck1 + (ck2 + ck3)) t3' hrunW ?_
            rw [hcomp, loopRvBudget_loop_eq, hentryK]
            simp only [hbEv, hbudBK]
            have hbudC := ih' c (decClockCrepSemHOL s) rb s1' st' ctxt l (ck2 + ck3) rb'
              { t1' with clock := t1'.clock + ck3 }
              (Prod.Lex.left _ _ (by simp [decClockCrepSemHOL]; omega))
              hbodyS hrbne hrbnt h1s h1m h1g h1c hlIns
              (by
                simpa [Nat.add_assoc] using (LoopSemStateFiniteExact.evaluate_add_clock_eq
                  (compileHOLExact ctxt l c) { st' with clock := st'.clock + ck2 }
                  rb' t1' ck3 h2 (by rw [h2r]; rcases hrb with rfl | rfl <;> simp [resultToLoop])))
              h2r
            have hbudL := ih' (.while e c) s1' res s1 t1' ctxt l ck3 r3' t3'
              (Prod.Lex.left _ _ hs1clk) hW hne hnt h2s h2m h2g h2c h2l' (by rw [hcomp]; exact h3) hr3'
            rw [hcomp] at hbudL
            split <;> omega
          cases rb with
          | none =>
            have hr2n : rb' = none := by simpa [resultToLoop] using h2r
            subst hr2n
            exact hcontCase (.inl rfl) hev h2l (fun k => seq_continue_none (by
              simpa [Nat.add_assoc] using LoopSemStateFiniteExact.evaluate_add_clock_eq
                (compileHOLExact ctxt l c) _ none t1' k h2 (by simp)))
          | some v =>
            cases v with
            | «continue» n =>
              cases n with
              | zero =>
                have hr2c : rb' = some (.continue 0) := by simpa [resultToLoop] using h2r
                subst hr2c
                exact hcontCase (.inr rfl) hev h2l (fun k => seq_continue_some (by
                  simpa [Nat.add_assoc] using LoopSemStateFiniteExact.evaluate_add_clock_eq
                    (compileHOLExact ctxt l c) _ (some (.continue 0)) t1' k h2 (by simp)))
              | succ m =>
                simp only [exitLoopCrepResult, Prod.mk.injEq] at hev; obtain ⟨rfl, rfl⟩ := hev
                have hr2c : rb' = some (.continue (m + 1)) := by simpa [resultToLoop] using h2r
                subst hr2c
                have hbEv : LoopSemStateFiniteExact.evaluate B
                    { t with locals := sptInter t.locals l, clock := t.clock - 1 + (ck1 + ck2) } =
                    (some (.continue (m + 1)), t1') := by
                  rw [hbodyK, seq_continue_some h2]; rfl
                have hrunW : LoopSemStateFiniteExact.evaluate (compileHOLExact ctxt l (.while e c))
                    { t with clock := t.clock + (ck1 + ck2) } = (res1, t1') := by
                  rw [hcomp, loop_step_exit (L' := l) (by simp) (by simp) (hentryK _) hbEv, hres]; rfl
                refine byWitness (ck1 + ck2) t1' hrunW ?_
                rw [hcomp, loopRvBudget_loop_eq, hentryK]
                simp only [hbEv, hbudBK]
                exact ih' c (decClockCrepSemHOL s) (some (.continue (m + 1))) s1'
                  st' ctxt l ck2 _ t1'
                  (Prod.Lex.left _ _ (by simp [decClockCrepSemHOL]; omega))
                  hbodyS hrbne hrbnt h1s h1m h1g h1c hlIns h2 h2r
            | «break» n =>
              cases n with
              | zero =>
                simp only [Prod.mk.injEq] at hev; obtain ⟨rfl, rfl⟩ := hev
                have hr2b : rb' = some (.break 0) := by simpa [resultToLoop] using h2r
                subst hr2b
                have h2k : LoopSemStateFiniteExact.evaluate (compileHOLExact ctxt l c)
                    { st' with clock := st'.clock + (ck2 + 1) } =
                    (some (.break 0), { t1' with clock := t1'.clock + 1 }) := by
                  simpa [Nat.add_assoc] using LoopSemStateFiniteExact.evaluate_add_clock_eq
                    (compileHOLExact ctxt l c) _ (some (.break 0)) t1' 1 h2 (by simp)
                have hbEv : LoopSemStateFiniteExact.evaluate B
                    { t with locals := sptInter t.locals l, clock := t.clock - 1 + (ck1 + (ck2 + 1)) } =
                    (some (.break 0), { t1' with clock := t1'.clock + 1 }) := by
                  rw [hbodyK, seq_continue_some h2k]; rfl
                have hexit : LoopSemStateFiniteExact.cutRes l (none, { t1' with clock := t1'.clock + 1 }) =
                    (none, { t1' with locals := sptInter t1'.locals l }) := by
                  rw [LoopSemStateFiniteExact.cutRes]; simp only
                  rw [LoopSemStateFiniteExact.cutState_of_subset l { t1' with clock := t1'.clock + 1 }
                    (fun k hk => h2l.2.2.1 k hk)]
                  simp [LoopSemStateFiniteExact.decClock]
                have hrunW : LoopSemStateFiniteExact.evaluate (compileHOLExact ctxt l (.while e c))
                    { t with clock := t.clock + (ck1 + (ck2 + 1)) } =
                    (res1, { t1' with locals := sptInter t1'.locals l }) := by
                  rw [hcomp, (loop_step_break (hentryK _) hbEv).trans hexit, hres]; rfl
                refine byWitness (ck1 + (ck2 + 1)) _ hrunW ?_
                rw [hcomp, loopRvBudget_loop_eq, hentryK]
                simp only [hbEv, hbudBK]
                exact ih' c (decClockCrepSemHOL s) (some (.break 0)) s1'
                  st' ctxt l (ck2 + 1) _ _
                  (Prod.Lex.left _ _ (by simp [decClockCrepSemHOL]; omega))
                  hbodyS hrbne hrbnt h1s h1m h1g h1c hlIns h2k h2r
              | succ m =>
                simp only [exitLoopCrepResult, Prod.mk.injEq] at hev; obtain ⟨rfl, rfl⟩ := hev
                have hr2b : rb' = some (.break (m + 1)) := by simpa [resultToLoop] using h2r
                subst hr2b
                have hbEv : LoopSemStateFiniteExact.evaluate B
                    { t with locals := sptInter t.locals l, clock := t.clock - 1 + (ck1 + ck2) } =
                    (some (.break (m + 1)), t1') := by
                  rw [hbodyK, seq_continue_some h2]; rfl
                have hrunW : LoopSemStateFiniteExact.evaluate (compileHOLExact ctxt l (.while e c))
                    { t with clock := t.clock + (ck1 + ck2) } = (res1, t1') := by
                  rw [hcomp, loop_step_exit (L' := l) (by simp) (by simp) (hentryK _) hbEv, hres]; rfl
                refine byWitness (ck1 + ck2) t1' hrunW ?_
                rw [hcomp, loopRvBudget_loop_eq, hentryK]
                simp only [hbEv, hbudBK]
                exact ih' c (decClockCrepSemHOL s) (some (.break (m + 1))) s1'
                  st' ctxt l ck2 _ t1'
                  (Prod.Lex.left _ _ (by simp [decClockCrepSemHOL]; omega))
                  hbodyS hrbne hrbnt h1s h1m h1g h1c hlIns h2 h2r
            | «return» _ | exception _ | finalFfi _ =>
              simp only [exitLoopCrepResult, Prod.mk.injEq] at hev; obtain ⟨rfl, rfl⟩ := hev
              obtain ⟨x, hx, hx0, hx1⟩ : ∃ x, rb' = some x ∧ x ≠ .continue 0 ∧ x ≠ .break 0 := by
                simp only [resultToLoop] at h2r
                exact ⟨_, h2r, by simp, by simp⟩
              have hbEv : LoopSemStateFiniteExact.evaluate B
                  { t with locals := sptInter t.locals l, clock := t.clock - 1 + (ck1 + ck2) } =
                  (some x, t1') := by
                rw [hbodyK, seq_continue_some (hx ▸ h2)]; rfl
              have hrunW : LoopSemStateFiniteExact.evaluate (compileHOLExact ctxt l (.while e c))
                  { t with clock := t.clock + (ck1 + ck2) } = (res1, t1') := by
                rw [hcomp, loop_step_exit (L' := l) hx0 hx1 (hentryK _) hbEv, hres, ← hx, h2r]
                rfl
              refine byWitness (ck1 + ck2) t1' hrunW ?_
              rw [hcomp, loopRvBudget_loop_eq, hentryK]
              simp only [hbEv, hbudBK]
              have hbudC := ih' c (decClockCrepSemHOL s) _ s1'
                st' ctxt l ck2 rb' t1'
                (Prod.Lex.left _ _ (by simp [decClockCrepSemHOL]; omega))
                hbodyS hrbne hrbnt h1s h1m h1g h1c hlIns h2 h2r
              cases x with
              | «continue» n => cases n with | zero => exact absurd rfl hx0 | succ _ => exact hbudC
              | _ => exact hbudC
            | timeOut => exact absurd rfl hrbnt
            | error => exact absurd rfl hrbne
  | call caltyp fname argexps =>
    rw [evalCrepSemHOLProgExact_eq_evaluate_def] at hev; simp only at hev
    rw [crepRvBudget.eq_def]; simp only
    cases hargs : argexps.mapM (evalCrepSemHOLExp s) with
    | none => simp [hargs] at hev; exact absurd hev.1.symm hne
    | some args =>
      simp only [hargs] at hev ⊢
      cases hlc : lookupCodeFiniteHOL s.code fname args args.length with
      | none => simp [hlc] at hev; exact absurd hev.1.symm hne
      | some pn =>
        obtain ⟨prog, newlocals⟩ := pn
        simp only [hlc] at hev ⊢
        obtain ⟨ns, hcode, hnslen, hnsnd, rfl⟩ : ∃ ns, s.code.lookup fname = some (ns, prog) ∧
            ns.length = args.length ∧ ns.Nodup ∧
            newlocals = HolFiniteMapExact.empty.updateList (ns.zip args) := by
          unfold lookupCodeFiniteHOL at hlc
          cases hcf : s.code.lookup fname with
          | none => simp [hcf] at hlc
          | some q =>
            obtain ⟨ns, body⟩ := q; simp only [hcf] at hlc
            by_cases hok : ns.length = args.length ∧ ns.Nodup
            · rw [if_pos hok] at hlc; simp only [Option.some.injEq, Prod.mk.injEq] at hlc
              obtain ⟨rfl, rfl⟩ := hlc; exact ⟨ns, rfl, hok.1, hok.2, rfl⟩
            · rw [if_neg hok] at hlc; cases hlc
        by_cases hnd : (match caltyp with | none => False | some (rts, _) => ¬ rts.Nodup)
        · rw [if_pos (by rcases caltyp with _ | ⟨rts, _⟩ <;> simpa using hnd)] at hev
          cases hev; exact absurd rfl hne
        rw [if_neg (by rcases caltyp with _ | ⟨rts, _⟩ <;> simpa using hnd)] at hev
        rw [if_neg (by rcases caltyp with _ | ⟨rts, _⟩ <;> simpa using hnd)]
        by_cases hz : s.clock = 0
        · simp [hz] at hev; exact absurd hev.1.symm hnt
        simp only [hz, ↓reduceDIte, ↓reduceIte] at hev ⊢
        rcases hC : compileExpsHOLExact ctxt (ctxt.vmax + 1) l argexps with ⟨p, les, ntmp, nl⟩
        obtain ⟨ck1, st, h1, hles, h1s, h1m, h1g, h1c, h1l⟩ :=
          crepToLoop_comp_exps_preserves_eval argexps s args t ctxt (ctxt.vmax + 1) l p les ntmp nl
            ⟨hargs, hs, hm, hg, hc, hl, hC, Nat.lt_succ_self _⟩
        have hzp := compileExps_zeroBudget ctxt (ctxt.vmax + 1) l argexps; rw [hC] at hzp
        obtain ⟨hNoC, hTmpB, hNl, hlesLen⟩ := compile_exp_out_rel_cases.2 ctxt (ctxt.vmax + 1) l argexps p les ntmp nl hC
        have hlen : les.length = args.length := by
          have := congrArg List.length ((optMmapEqSome les _ _).mp hles); simpa using this
        obtain ⟨hdf, hcodeF⟩ := h1c
        obtain ⟨loc, len, hfl, hnlen, hcl⟩ := hcodeF fname ns prog hcode
        have hlenA : len = args.length := hnlen ▸ hnslen
        let temps := genTemps ntmp les.length
        have htlen : temps.length = les.length := by simp [temps, genTemps]
        have htnodup : temps.Nodup := by
          simp only [temps, genTemps]
          rw [List.Nodup, List.pairwise_map]
          exact List.nodup_range.imp (fun h => by omega)
        have hdisj : distinctListsHol temps (les.map holLoopLocalsTouched).flatten = true := by
          simp only [distinctListsHol, List.all_eq_true, decide_eq_true_eq]
          intro x hx hmem
          have hx' : ntmp ≤ x := by
            simp only [temps, genTemps, List.mem_map, List.mem_range] at hx
            obtain ⟨a, _, rfl⟩ := hx; omega
          have := (compile_exps_le_tmp_domain ctxt (ctxt.vmax + 1) l argexps p les ntmp nl x
            ⟨hl.2.1, hC, Nat.lt_succ_self _, fun k hk => by
              obtain ⟨w, hw⟩ := crepOptMmapEval_some_var_cexp_local_lookup s argexps args k ⟨hargs, hk⟩
              obtain ⟨m, hm1, hm2, _⟩ := hl.2.2.2 k w hw
              exact ⟨m, hm1, hm2⟩, hmem⟩).1
          omega
        let vals := args.map wlabWlocExact
        let sA : LoopSemStateFiniteExact width σ :=
          { st with locals := LoopSemStateFiniteExact.sptAlistInsert temps vals st.locals }
        have htz : st.clock ≠ 0 := by rw [← h1s.2.2.1]; exact hz
        let sCal : CrepSemHOLState width σ :=
          { locals := HolFiniteMapExact.empty.updateList (ns.zip args),
            globals := (decClockCrepSemHOL s).globals, code := (decClockCrepSemHOL s).code,
            memory := (decClockCrepSemHOL s).memory, memaddrs := (decClockCrepSemHOL s).memaddrs,
            shMemaddrs := (decClockCrepSemHOL s).shMemaddrs, clock := (decClockCrepSemHOL s).clock,
            be := (decClockCrepSemHOL s).be, ffi := (decClockCrepSemHOL s).ffi,
            baseAddr := (decClockCrepSemHOL s).baseAddr, topAddr := (decClockCrepSemHOL s).topAddr }
        rcases hb : evalCrepSemHOLProgExact sCal prog with ⟨rb, stS⟩
        have hb' : evalCrepSemHOLProgExact
            { locals := HolFiniteMapExact.empty.updateList (ns.zip args),
              globals := (decClockCrepSemHOL s).globals, code := (decClockCrepSemHOL s).code,
              memory := (decClockCrepSemHOL s).memory, memaddrs := (decClockCrepSemHOL s).memaddrs,
              shMemaddrs := (decClockCrepSemHOL s).shMemaddrs, clock := (decClockCrepSemHOL s).clock,
              be := (decClockCrepSemHOL s).be, ffi := (decClockCrepSemHOL s).ffi,
              baseAddr := (decClockCrepSemHOL s).baseAddr, topAddr := (decClockCrepSemHOL s).topAddr }
            prog = (rb, stS) := hb
        rw [hb'] at hev
        suffices hGoalCall : loopRvBudget Sc Sl Sr (compileHOLExact ctxt l (.call caltyp fname argexps))
            { t with clock := t.clock + ck } ≤
            match (rb, stS) with
            | (some (.exception eid), st) =>
                match caltyp with
                | none => Sc + crepRvBudget Sc Sl Sr prog sCal
                | some (_, none) => Sc + crepRvBudget Sc Sl Sr prog sCal + Sr
                | some (_, some (eid', hprog)) =>
                    if eid = eid' then
                      Sc + crepRvBudget Sc Sl Sr prog sCal + crepRvBudget Sc Sl Sr hprog { st with locals := s.locals }
                    else Sc + crepRvBudget Sc Sl Sr prog sCal + Sr
            | (_, _) => Sc + crepRvBudget Sc Sl Sr prog sCal by
          refine Nat.le_trans hGoalCall (Nat.le_of_eq ?_)
          have hE : evalCrepSemHOLProgExact
              { locals := HolFiniteMapExact.empty.updateList (ns.zip args),
                globals := (decClockCrepSemHOL s).globals, code := (decClockCrepSemHOL s).code,
                memory := (decClockCrepSemHOL s).memory, memaddrs := (decClockCrepSemHOL s).memaddrs,
                shMemaddrs := (decClockCrepSemHOL s).shMemaddrs, clock := (decClockCrepSemHOL s).clock,
                be := (decClockCrepSemHOL s).be, ffi := (decClockCrepSemHOL s).ffi,
                baseAddr := (decClockCrepSemHOL s).baseAddr, topAddr := (decClockCrepSemHOL s).topAddr }
              prog = (rb, stS) := hb
          generalize evalCrepSemHOLProgExact
              { locals := HolFiniteMapExact.empty.updateList (ns.zip args),
                globals := (decClockCrepSemHOL s).globals, code := (decClockCrepSemHOL s).code,
                memory := (decClockCrepSemHOL s).memory, memaddrs := (decClockCrepSemHOL s).memaddrs,
                shMemaddrs := (decClockCrepSemHOL s).shMemaddrs, clock := (decClockCrepSemHOL s).clock,
                be := (decClockCrepSemHOL s).be, ffi := (decClockCrepSemHOL s).ffi,
                baseAddr := (decClockCrepSemHOL s).baseAddr, topAddr := (decClockCrepSemHOL s).topAddr }
              prog = p0 at hE ⊢
          subst hE
          rcases rb with _ | v
          · rfl
          · cases v <;> (try rfl); rcases caltyp with _ | ⟨_, _ | ⟨_, _⟩⟩ <;> rfl
        have hrbne : rb ≠ some .error := by
          rintro rfl; rcases caltyp with _ | ⟨_, _ | ⟨_, _⟩⟩ <;> simp at hev <;> exact hne hev.1.symm
        have hrbnt : rb ≠ some .timeOut := by
          rintro rfl; rcases caltyp with _ | ⟨_, _ | ⟨_, _⟩⟩ <;> simp at hev <;> exact hnt hev.1.symm
        have hrbNotNone : rb ≠ none := by
          rintro rfl; rcases caltyp with _ | ⟨_, _ | ⟨_, _⟩⟩ <;> simp at hev <;> exact hne hev.1.symm
        have hrbNotBrk : ∀ n, rb ≠ some (.break n) := by
          intro n h; subst h; rcases caltyp with _ | ⟨_, _ | ⟨_, _⟩⟩ <;> simp at hev <;> exact hne hev.1.symm
        have hrbNotCont : ∀ n, rb ≠ some (.continue n) := by
          intro n h; subst h; rcases caltyp with _ | ⟨_, _ | ⟨_, _⟩⟩ <;> simp at hev <;> exact hne hev.1.symm
        let ctxtP := ctxtFcExact ctxt.target ctxt.funcs ns (List.range len)
        let liveP : NumSet := listToNumSetHOLExact (List.range len)
        let lprog : HolLoopProg width := ocompileHOLExact ctxtP liveP prog
        have hcalCtxt : lprog = optimiseHOL (compileHOLExact ctxtP liveP prog) := rfl
        have hwFn : (wlabWlocExact : HolWordLab width → WordLocW width) = wlabWlocHOL := by
          funext v; cases v; rfl
        let tP : LoopSemStateFiniteExact width σ :=
          { LoopSemStateFiniteExact.decClock sA with locals := sptFromAList ((List.range len).zip vals) }
        obtain ⟨hSc0, hCc0, hLc0⟩ := crepToLoopCallPreserveStateCodeLocalsRelExact ns (List.range len)
          args s st ctxt nl fname argexps prog loc hnsnd List.nodup_range (by simp [hnlen])
          (by simp [hlenA]) h1s h1m h1g ⟨hdf, hcodeF⟩ h1l hcode (by simpa using hfl)
          ((optMmapEqSome argexps _ _).mp hargs)
        have hstP : crepToLoopStateRelExact
            { decClockCrepSemHOL s with locals := HolFiniteMapExact.empty.updateList (ns.zip args) } tP := by
          obtain ⟨a1, a2, a3, a4, a5, a6, a7⟩ := h1s
          exact ⟨a1, a2, by simp [decClockCrepSemHOL, tP, LoopSemStateFiniteExact.decClock, sA, a3],
            a4, a5, a6, a7⟩
        have hlocP : crepToLoopLocalsRelExact ctxtP liveP
            (HolFiniteMapExact.empty.updateList (ns.zip args)) tP.locals := by
          simpa [ctxtP, liveP, tP, vals, hwFn] using hLc0
        have hcodeP : crepToLoopCodeRelExact ctxtP s.code tP.code := by
          simpa [ctxtP, tP, sA, LoopSemStateFiniteExact.decClock] using hCc0
        obtain ⟨ck2, rb', t2', hrun2, h2s, h2m, h2g, h2c, h2r, h2l⟩ :=
          crepToLoopNcompileCorrectOf prog
            { decClockCrepSemHOL s with locals := HolFiniteMapExact.empty.updateList (ns.zip args) }
            rb stS tP ctxtP liveP hb hrbne hstP h1m h1g hcodeP hlocP
        have hrb'Good : rb' ≠ some .error ∧ (∀ n, rb' ≠ some (.break n)) ∧
            (∀ n, rb' ≠ some (.continue n)) ∧ rb' ≠ none := by
          rw [h2r]
          rcases rb with _ | v
          · exact absurd rfl hrbNotNone
          · cases v with
            | error => exact absurd rfl hrbne
            | «break» n => exact absurd rfl (hrbNotBrk n)
            | «continue» n => exact absurd rfl (hrbNotCont n)
            | _ => refine ⟨by simp [resultToLoop], fun _ => by simp [resultToLoop],
                    fun _ => by simp [resultToLoop], by simp [resultToLoop]⟩
        have hr2nt : rb' ≠ some .timeOut := by
          rw [h2r]; rcases rb with _ | v
          · exact absurd rfl hrbNotNone
          · cases v <;> simp [resultToLoop]
            exact hrbnt rfl
        have hrunOpt : ∀ k, LoopSemStateFiniteExact.evaluate lprog { tP with clock := tP.clock + (ck2 + k) } =
            (rb', { t2' with clock := t2'.clock + k }) := by
          intro k
          have h2k : LoopSemStateFiniteExact.evaluate (compileHOLExact ctxtP liveP prog)
              { tP with clock := tP.clock + (ck2 + k) } = (rb', { t2' with clock := t2'.clock + k }) := by
            simpa [Nat.add_assoc] using LoopSemStateFiniteExact.evaluate_add_clock_eq
              (compileHOLExact ctxtP liveP prog) { tP with clock := tP.clock + ck2 } rb' t2' k hrun2 hr2nt
          rw [hcalCtxt]
          exact optimise_correct _ _ _ _ ⟨h2k, hrb'Good.1, hrb'Good.2.1, hrb'Good.2.2.1, hrb'Good.2.2.2⟩
        have hbudOpt : ∀ k, loopRvBudget Sc Sl Sr lprog { tP with clock := tP.clock + (ck2 + k) } ≤
            crepRvBudget Sc Sl Sr prog sCal := by
          intro k
          have h2k : LoopSemStateFiniteExact.evaluate (compileHOLExact ctxtP liveP prog)
              { tP with clock := tP.clock + (ck2 + k) } = (rb', { t2' with clock := t2'.clock + k }) := by
            simpa [Nat.add_assoc] using LoopSemStateFiniteExact.evaluate_add_clock_eq
              (compileHOLExact ctxtP liveP prog) { tP with clock := tP.clock + ck2 } rb' t2' k hrun2 hr2nt
          rw [hcalCtxt, loopRvBudget_optimise Sc Sl Sr _ _ _ _
            ⟨h2k, hrb'Good.1, hrb'Good.2.1, hrb'Good.2.2.1, hrb'Good.2.2.2⟩]
          exact ih' prog
            { decClockCrepSemHOL s with locals := HolFiniteMapExact.empty.updateList (ns.zip args) }
            rb stS tP ctxtP liveP (ck2 + k) rb' { t2' with clock := t2'.clock + k }
            (Prod.Lex.left _ _ (by simp [decClockCrepSemHOL]; omega))
            hb hrbne hrbnt hstP h1m h1g hcodeP hlocP h2k h2r
        -- Evaluate the argument prefix (`p` + temp assigns) + call
        have hprefRun : ∀ k,
            LoopSemStateFiniteExact.evaluate
              (loopNestedSeqHOL (p ++ List.zipWith (fun x y => HolLoopProg.assign x y) temps les))
              { t with clock := t.clock + (ck1 + k) } =
              (none, { sA with clock := st.clock + k }) := by
          intro k
          have h1k : LoopSemStateFiniteExact.evaluate (loopNestedSeqHOL p)
              { t with clock := t.clock + (ck1 + k) } = (none, { st with clock := st.clock + k }) := by
            simpa [Nat.add_assoc] using LoopSemStateFiniteExact.evaluate_add_clock_eq
              (loopNestedSeqHOL p) { t with clock := t.clock + ck1 } none st k h1 (by simp)
          have hmapk : les.map (LoopSemStateFiniteExact.eval { st with clock := st.clock + k }) =
              vals.map some := by
            rw [← (optMmapEqSome les _ _).mp hles]
            congr 1; funext x; exact LoopSemStateFiniteExact.eval_upd_clock_eq _ _ _
          have hassign := LoopSemStateFiniteExact.loop_eval_nested_assign_distinct_eq les temps
            { st with clock := st.clock + k } vals ⟨hmapk, hdisj, htnodup, htlen⟩
          rw [LoopSemStateFiniteExact.evaluate_nested_seq_append_none p _ _ _ h1k]
          exact hassign
        have hprefZero : (p ++ List.zipWith (fun x y => HolLoopProg.assign x y) temps les).all loopZeroBudget = true := by
          have hz2 := zipWith_assign_zeroBudget (width := width) (fun x => x) temps les
          simp [hzp, hz2]
        have hgetA : LoopSemStateFiniteExact.getVars temps sA = some vals :=
          LoopSemStateFiniteExact.get_vars_local_update_some_eq temps vals st htnodup
            (by simp [vals, htlen, hlen])
        have hgvA : ∀ k, LoopSemStateFiniteExact.getVars temps { sA with clock := st.clock + k } = some vals := by
          intro k
          simp only [sA]
          rw [LoopSemStateFiniteExact.get_vars_local_clock_upd_eq]; exact hgetA
        have hfcA : LoopSemStateFiniteExact.findCode (some loc) vals sA.code =
            some (sptFromAList ((List.range len).zip vals), lprog) := by
          simp only [LoopSemStateFiniteExact.findCode, sA]
          rw [hcl]
          simp [vals, hlenA, lprog, ctxtP, liveP]
        have hfindLab : findLabExact ctxt fname = loc := by
          simp [findLabExact, hfl]
        cases caltyp with
        | none =>
          -- Tail call
          have hcomp : compileHOLExact ctxt l (.call none fname argexps) =
              loopNestedSeqHOL (p ++ List.zipWith (fun x y => HolLoopProg.assign x y) temps les ++
                [HolLoopProg.call none (some loc) temps none]) := by
            rw [compileHOLExact, hC]; simp only [hfindLab]; rfl
          have hseqTail : ∀ k,
              LoopSemStateFiniteExact.evaluate (compileHOLExact ctxt l (.call none fname argexps))
                { t with clock := t.clock + (ck1 + k) } =
              LoopSemStateFiniteExact.evaluate (HolLoopProg.call none (some loc) temps none)
                { sA with clock := st.clock + k } := by
            intro k
            rw [hcomp, LoopSemStateFiniteExact.evaluate_nested_seq_append_none _ _ _ _ (hprefRun k)]
            simp only [loopNestedSeqHOL, LoopSemStateFiniteExact.evaluate_seq]
            cases LoopSemStateFiniteExact.evaluate (HolLoopProg.call none (some loc) temps none)
              { sA with clock := st.clock + k } with
            | mk r u => cases r <;> simp [LoopSemStateFiniteExact.evaluate]
          have hbudTail : ∀ k,
              loopRvBudget Sc Sl Sr (compileHOLExact ctxt l (.call none fname argexps))
                { t with clock := t.clock + (ck1 + k) } =
              loopRvBudget Sc Sl Sr (HolLoopProg.call none (some loc) temps none)
                { sA with clock := st.clock + k } := by
            intro k
            rw [hcomp, loopRvBudget_nestedSeq_append Sc Sl Sr _ _ _ _ (hprefRun k),
              loopRvBudget_nestedSeq_zero Sc Sl Sr _ _ hprefZero, Nat.zero_add]
            simp only [loopNestedSeqHOL, loopRvBudget_seq_eq]
            cases LoopSemStateFiniteExact.evaluate (HolLoopProg.call none (some loc) temps none)
              { sA with clock := st.clock + k } with
            | mk r _ => cases r <;> simp
          have hrunW : LoopSemStateFiniteExact.evaluate (compileHOLExact ctxt l (.call none fname argexps))
              { t with clock := t.clock + (ck1 + ck2) } = (res1, t2') := by
            rw [hseqTail ck2, LoopSemStateFiniteExact.evaluate]; simp only [hgvA ck2]; rw [hfcA]
            have hnz : ¬ st.clock + ck2 = 0 := by omega
            simp only [Option.isSome_none, Bool.false_eq_true, ↓reduceIte, hnz]
            have hdec : ({ LoopSemStateFiniteExact.decClock { sA with clock := st.clock + ck2 } with
                locals := sptFromAList ((List.range len).zip vals) } :
                LoopSemStateFiniteExact width σ) = { tP with clock := tP.clock + (ck2 + 0) } := by
              simp only [tP, LoopSemStateFiniteExact.decClock, sA]; congr 1; omega
            rw [hdec, hrunOpt 0]
            rcases rb with _ | v
            · exact absurd rfl hrbNotNone
            · cases v with
              | «return» _ | exception _ | finalFfi _ =>
                simp only [Prod.mk.injEq] at hev; obtain ⟨rfl, _⟩ := hev
                rw [h2r, hres]; rfl
              | «break» n => exact absurd rfl (hrbNotBrk n)
              | «continue» n => exact absurd rfl (hrbNotCont n)
              | timeOut => exact absurd rfl hrbnt
              | error => exact absurd rfl hrbne
          refine byWitness (ck1 + ck2) t2' hrunW ?_
          rw [hbudTail ck2, loopRvBudget_call_eq]; simp only [hgvA ck2]; rw [hfcA]
          have hnz : ¬ st.clock + ck2 = 0 := by omega
          simp only [Option.isSome_none, Bool.false_eq_true, ↓reduceIte, hnz]
          have hdec : ({ LoopSemStateFiniteExact.decClock { sA with clock := st.clock + ck2 } with
              locals := sptFromAList ((List.range len).zip vals) } :
              LoopSemStateFiniteExact width σ) = { tP with clock := tP.clock + (ck2 + 0) } := by
            simp only [tP, LoopSemStateFiniteExact.decClock, sA]; congr 1; omega
          rw [hdec]
          have := hbudOpt 0
          rcases rb with _ | v
          · exact absurd rfl hrbNotNone
          · cases v <;> simp only <;> omega
        | some rt =>
          rcases rt with ⟨rts, hndOpt⟩
          have hnd' : rts.Nodup := by simpa using hnd
          let rn : List Nat := match rts.mapM ctxt.vars.lookup with
            | none => [ctxt.vmax + 2]
            | some names => names
          let hbody : HolLoopProg width := match hndOpt with
            | none => .raise (ctxt.vmax + 1)
            | some (eid', hp) =>
                .ite .notEqual (ctxt.vmax + 1) (.imm eid')
                  (.raise (ctxt.vmax + 1)) (.seq .tick (compileHOLExact ctxt l hp)) l
          have hcomp : compileHOLExact ctxt l (.call (some (rts, hndOpt)) fname argexps) =
              loopNestedSeqHOL (p ++ List.zipWith (fun x y => HolLoopProg.assign x y) temps les ++
                [HolLoopProg.call (some (rn, l)) (some loc) temps
                  (some (ctxt.vmax + 1, hbody, .skip, l))]) := by
            rw [compileHOLExact, hC]; simp only [hfindLab, temps, rn, hbody]; cases hndOpt <;> rfl
          have hrnnd : rn.Nodup := by
            have h := allDistinctCtxtLookupAllDistinctExact ctxt rts (ctxt.vmax + 1) hnd' hl.1
            simp only [rtVars, FLOOKUP] at h
            simp only [rn]
            cases hm : rts.mapM ctxt.vars.lookup with
            | none => simp
            | some names =>
              have hm' : rts.mapM (fun v => ctxt.vars.lookup v) = some names := hm
              rw [hm'] at h; exact h
          have hsubA : LoopSemStateFiniteExact.sptSubsetLive l sA.locals := by
            intro k hk
            have hkst : sptMem k st.locals := h1l.2.2.1 k (hNl ▸ cut_sets_union_domain_subset _ l hNoC k hk)
            show (sptLookup k (LoopSemStateFiniteExact.sptAlistInsert temps vals st.locals)).isSome
            rw [lookup_alist_insert_any]
            split
            · exact hkst
            · rfl
          have hA : crepToLoopLocalsRelExact ctxt l s.locals sA.locals := by
            refine ⟨hl.1, hl.2.1, hsubA, fun vn val hval => ?_⟩
            obtain ⟨n, hn1, hn2, _⟩ := hl.2.2.2 vn val hval
            obtain ⟨n', hn1', _, hn3'⟩ := h1l.2.2.2 vn val hval
            have hnn : n' = n := Option.some.inj (hn1'.symm.trans hn1)
            subst hnn
            have hle := h1l.2.1 vn n' hn1'
            have hnt' : n' ∉ temps := by
              simp only [temps, genTemps, List.mem_map, List.mem_range, not_exists, not_and]
              intro a _ h; omega
            refine ⟨n', hn1', hn2, ?_⟩
            show sptLookup n' (LoopSemStateFiniteExact.sptAlistInsert temps vals st.locals) = _
            rw [lookup_alist_insert_any, holAlookup_zip_not_mem' temps vals n' hnt']
            exact hn3'
          have hcutK : ∀ k, LoopSemStateFiniteExact.cutRes l (none, { sA with clock := st.clock + k }) =
              (none, { sA with locals := sptInter sA.locals l, clock := st.clock + k - 1 }) := by
            intro k
            rw [LoopSemStateFiniteExact.cutRes]; simp only
            rw [LoopSemStateFiniteExact.cutState_of_subset l { sA with clock := st.clock + k } hsubA]
            simp only [LoopSemStateFiniteExact.decClock, sA,
              show ¬ st.clock + k = 0 by omega, ↓reduceIte]
          have hrecK : ∀ k, ({ ({ sA with locals := sptInter sA.locals l, clock := st.clock + k - 1 } :
                LoopSemStateFiniteExact width σ) with
                locals := sptFromAList ((List.range len).zip vals) } :
                LoopSemStateFiniteExact width σ) = { tP with clock := tP.clock + k } := by
            intro k
            simp only [tP, LoopSemStateFiniteExact.decClock, sA]; congr 1; omega
          have hseqCall : ∀ k,
              LoopSemStateFiniteExact.evaluate (compileHOLExact ctxt l (.call (some (rts, hndOpt)) fname argexps))
                { t with clock := t.clock + (ck1 + k) } =
              LoopSemStateFiniteExact.evaluate
                (HolLoopProg.call (some (rn, l)) (some loc) temps (some (ctxt.vmax + 1, hbody, .skip, l)))
                { sA with clock := st.clock + k } := by
            intro k
            rw [hcomp, LoopSemStateFiniteExact.evaluate_nested_seq_append_none _ _ _ _ (hprefRun k)]
            simp only [loopNestedSeqHOL, LoopSemStateFiniteExact.evaluate_seq]
            cases LoopSemStateFiniteExact.evaluate
              (HolLoopProg.call (some (rn, l)) (some loc) temps (some (ctxt.vmax + 1, hbody, .skip, l)))
              { sA with clock := st.clock + k } with
            | mk r u => cases r <;> simp [LoopSemStateFiniteExact.evaluate]
          have hbudSeqCall : ∀ k,
              loopRvBudget Sc Sl Sr (compileHOLExact ctxt l (.call (some (rts, hndOpt)) fname argexps))
                { t with clock := t.clock + (ck1 + k) } =
              loopRvBudget Sc Sl Sr
                (HolLoopProg.call (some (rn, l)) (some loc) temps (some (ctxt.vmax + 1, hbody, .skip, l)))
                { sA with clock := st.clock + k } := by
            intro k
            rw [hcomp, loopRvBudget_nestedSeq_append Sc Sl Sr _ _ _ _ (hprefRun k),
              loopRvBudget_nestedSeq_zero Sc Sl Sr _ _ hprefZero, Nat.zero_add]
            simp only [loopNestedSeqHOL]
            rw [loopRvBudget_seq_eq]
            cases LoopSemStateFiniteExact.evaluate
              (HolLoopProg.call (some (rn, l)) (some loc) temps (some (ctxt.vmax + 1, hbody, .skip, l)))
              { sA with clock := st.clock + k } with
            | mk r _ => cases r <;> simp
          have hcallEval : ∀ k,
              LoopSemStateFiniteExact.evaluate (compileHOLExact ctxt l (.call (some (rts, hndOpt)) fname argexps))
                { t with clock := t.clock + (ck1 + (ck2 + k)) } =
              match (rb', { t2' with clock := t2'.clock + k }) with
              | (some (.result retvs), st0) =>
                  if retvs.length ≠ rn.length then (some .error, st0)
                  else LoopSemStateFiniteExact.cutRes l
                    (LoopSemStateFiniteExact.evaluate .skip
                      (LoopSemStateFiniteExact.setVars rn retvs { st0 with locals := sptInter sA.locals l }))
              | (some (.exception exn), st0) =>
                  LoopSemStateFiniteExact.cutRes l
                    (LoopSemStateFiniteExact.evaluate hbody
                      (LoopSemStateFiniteExact.setVar (ctxt.vmax + 1) exn { st0 with locals := sptInter sA.locals l }))
              | (none, st0) => (some .error, st0)
              | (some (.continue _), st0) => (some .error, st0)
              | (some (.break _), st0) => (some .error, st0)
              | (some res0, st0) => (some res0, st0) := by
            intro k
            rw [hseqCall (ck2 + k), LoopSemStateFiniteExact.evaluate]; simp only [hgvA (ck2 + k)]; rw [hfcA]; simp only
            rw [if_neg (fun h => h hrnnd)]
            split
            · rename_i s1' hcEq; rw [hcutK (ck2 + k)] at hcEq; cases hcEq
              have hfx : LoopSemStateFiniteExact.fixClock
                  { locals := sptFromAList ((List.range len).zip vals), globals := sA.globals,
                    memory := sA.memory, mdomain := sA.mdomain, shMdomain := sA.shMdomain,
                    clock := st.clock + (ck2 + k) - 1, code := sA.code, be := sA.be, ffi := sA.ffi,
                    baseAddr := sA.baseAddr, topAddr := sA.topAddr }
                  (LoopSemStateFiniteExact.evaluate lprog
                    { locals := sptFromAList ((List.range len).zip vals), globals := sA.globals,
                      memory := sA.memory, mdomain := sA.mdomain, shMdomain := sA.shMdomain,
                      clock := st.clock + (ck2 + k) - 1, code := sA.code, be := sA.be, ffi := sA.ffi,
                      baseAddr := sA.baseAddr, topAddr := sA.topAddr }) =
                  (rb', { t2' with clock := t2'.clock + k }) := by
                rw [LoopSemStateFiniteExact.fix_clock_evaluate, hrecK (ck2 + k), hrunOpt k]
              generalize LoopSemStateFiniteExact.fixClock
                  { locals := sptFromAList ((List.range len).zip vals), globals := sA.globals,
                    memory := sA.memory, mdomain := sA.mdomain, shMdomain := sA.shMdomain,
                    clock := st.clock + (ck2 + k) - 1, code := sA.code, be := sA.be, ffi := sA.ffi,
                    baseAddr := sA.baseAddr, topAddr := sA.topAddr }
                  (LoopSemStateFiniteExact.evaluate lprog
                    { locals := sptFromAList ((List.range len).zip vals), globals := sA.globals,
                      memory := sA.memory, mdomain := sA.mdomain, shMdomain := sA.shMdomain,
                      clock := st.clock + (ck2 + k) - 1, code := sA.code, be := sA.be, ffi := sA.ffi,
                      baseAddr := sA.baseAddr, topAddr := sA.topAddr }) = rfx at hfx ⊢
              subst hfx
              rcases rb' with _ | v
              · rfl
              · cases v <;> rfl
            · rename_i _ hcEq; rw [hcutK (ck2 + k)] at hcEq; exact absurd rfl (hcEq _)
          have hcallBud : ∀ k,
              loopRvBudget Sc Sl Sr (compileHOLExact ctxt l (.call (some (rts, hndOpt)) fname argexps))
                { t with clock := t.clock + (ck1 + (ck2 + k)) } =
              match (rb', { t2' with clock := t2'.clock + k }) with
              | (some (.result retvs), st0) =>
                  if retvs.length ≠ rn.length then
                    Sc + loopRvBudget Sc Sl Sr lprog { tP with clock := tP.clock + (ck2 + k) }
                  else
                    Sc + loopRvBudget Sc Sl Sr lprog { tP with clock := tP.clock + (ck2 + k) } +
                      loopRvBudget Sc Sl Sr .skip
                        (LoopSemStateFiniteExact.setVars rn retvs { st0 with locals := sptInter sA.locals l })
              | (some (.exception exn), st0) =>
                  Sc + loopRvBudget Sc Sl Sr lprog { tP with clock := tP.clock + (ck2 + k) } +
                    loopRvBudget Sc Sl Sr hbody
                      (LoopSemStateFiniteExact.setVar (ctxt.vmax + 1) exn { st0 with locals := sptInter sA.locals l })
              | (_, _) => Sc + loopRvBudget Sc Sl Sr lprog { tP with clock := tP.clock + (ck2 + k) } := by
            intro k
            rw [hbudSeqCall (ck2 + k), loopRvBudget_call_eq]; simp only [hgvA (ck2 + k)]; rw [hfcA]; simp only
            rw [if_neg (fun h => h hrnnd)]
            split
            · rename_i s1' hcEq; rw [hcutK (ck2 + k)] at hcEq; cases hcEq
              rw [hrecK (ck2 + k), hrunOpt k]
              rcases rb' with _ | v
              · rfl
              · cases v <;> rfl
            · rename_i _ hcEq; rw [hcutK (ck2 + k)] at hcEq; exact absurd rfl (hcEq _)
          cases rb with
          | none => exact absurd rfl hrbNotNone
          | some v =>
            cases v with
            | «break» n => exact absurd rfl (hrbNotBrk n)
            | «continue» n => exact absurd rfl (hrbNotCont n)
            | timeOut => exact absurd rfl hrbnt
            | error => exact absurd rfl hrbne
            | finalFfi e =>
              simp only [Prod.mk.injEq] at hev; obtain ⟨rfl, rfl⟩ := hev
              have hrunW : LoopSemStateFiniteExact.evaluate
                  (compileHOLExact ctxt l (.call (some (rts, hndOpt)) fname argexps))
                  { t with clock := t.clock + (ck1 + (ck2 + 0)) } = (res1, t2') := by
                rw [hcallEval 0, h2r, hres]; rfl
              refine byWitness (ck1 + (ck2 + 0)) t2' hrunW ?_
              rw [hcallBud 0, h2r]; simp only [resultToLoop]
              exact Nat.add_le_add_left (hbudOpt 0) Sc
            | «return» retvs =>
              by_cases hlr : retvs.length ≠ rts.length
              · simp [hlr] at hev; exact absurd hev.1.symm hne
              simp only [hlr, ↓reduceIte] at hev
              cases hml : rts.mapM s.locals.lookup with
              | none => simp [hml] at hev; exact absurd hev.1.symm hne
              | some ws =>
                simp only [hml, Prod.mk.injEq] at hev; obtain ⟨rfl, rfl⟩ := hev
                obtain ⟨nrhss, hnm, hnlen, _, _⟩ :=
                  crepToLoop_opt_mmap_rhss_locals_rel rts ws s t ctxt l ⟨hml, hl⟩
                have hrnEq : rn = nrhss := by simp [rn, hnm]
                have hlen2 : (retvs.map wlabWlocExact).length = rn.length := by
                  simp [hrnEq, hnlen]; omega
                let X : LoopSemStateFiniteExact width σ :=
                  LoopSemStateFiniteExact.setVars rn (retvs.map wlabWlocExact)
                    { t2' with clock := t2'.clock + 1, locals := sptInter sA.locals l }
                have hXsub : LoopSemStateFiniteExact.sptSubsetLive l X.locals := by
                  intro k hk
                  have hk' : (sptLookup k l).isSome := hk
                  show (sptLookup k (LoopSemStateFiniteExact.sptAlistInsert rn _ _)).isSome
                  rw [lookup_alist_insert_any]
                  split
                  · show (sptLookup k (sptInter sA.locals l)).isSome
                    rw [sptLookup_sptInter, if_pos hk']; exact hsubA k hk
                  · rfl
                have hXcut : LoopSemStateFiniteExact.cutRes l (none, X) =
                    (none, { t2' with locals := sptInter X.locals l }) := by
                  rw [LoopSemStateFiniteExact.cutRes]; simp only
                  rw [LoopSemStateFiniteExact.cutState_of_subset l X hXsub]
                  simp [LoopSemStateFiniteExact.decClock, X, LoopSemStateFiniteExact.setVars]
                have hrunW : LoopSemStateFiniteExact.evaluate
                    (compileHOLExact ctxt l (.call (some (rts, hndOpt)) fname argexps))
                    { t with clock := t.clock + (ck1 + (ck2 + 1)) } =
                    (res1, { t2' with locals := sptInter X.locals l }) := by
                  rw [hcallEval 1, h2r]
                  simp only [resultToLoop, hlen2, ne_eq, not_true_eq_false, ↓reduceIte]
                  rw [LoopSemStateFiniteExact.evaluate.eq_1]
                  simpa [X, hres, resultToLoop] using hXcut
                refine byWitness (ck1 + (ck2 + 1)) { t2' with locals := sptInter X.locals l } hrunW ?_
                rw [hcallBud 1, h2r]
                simp only [resultToLoop, hlen2, ne_eq, not_true_eq_false, ↓reduceIte,
                  loopRvBudget_skip, Nat.add_zero]
                exact Nat.add_le_add_left (hbudOpt 1) Sc
            | exception eid =>
              cases hndOpt with
              | none =>
                simp only [Prod.mk.injEq] at hev; obtain ⟨rfl, rfl⟩ := hev
                have hrunW : LoopSemStateFiniteExact.evaluate
                    (compileHOLExact ctxt l (.call (some (rts, none)) fname argexps))
                    { t with clock := t.clock + (ck1 + (ck2 + 0)) } =
                    (res1, LoopSemStateFiniteExact.callEnv []
                      (LoopSemStateFiniteExact.setVar (ctxt.vmax + 1) (.word eid)
                        { t2' with locals := sptInter sA.locals l })) := by
                  rw [hcallEval 0, h2r, hres]
                  simp only [resultToLoop, hbody, LoopSemStateFiniteExact.evaluate,
                    LoopSemStateFiniteExact.setVar, sptLookup_sptInsert, ↓reduceIte]; rfl
                refine byWitness (ck1 + (ck2 + 0)) _ hrunW ?_
                rw [hcallBud 0, h2r]
                simp only [resultToLoop, hbody, loopRvBudget_raise]
                exact Nat.add_le_add_right (Nat.add_le_add_left (hbudOpt 0) Sc) Sr
              | some eh =>
                rcases eh with ⟨eid', hp⟩
                by_cases hee : eid = eid'
                · subst hee
                  simp only [↓reduceIte] at hev ⊢
                  let Z : LoopSemStateFiniteExact width σ :=
                    { t2' with locals := sptInsert (ctxt.vmax + 1) (.word eid) (sptInter sA.locals l) }
                  have hZl : crepToLoopLocalsRelExact ctxt l s.locals Z.locals :=
                    crepToLoopLocalsRelExact_insert_gt_vmax ctxt l s.locals _ (ctxt.vmax + 1) _
                      (locals_rel_inter ctxt l s.locals sA.locals hA) (Nat.lt_succ_self _)
                  have h2c' : crepToLoopCodeRelExact ctxt stS.code Z.code := h2c
                  have hstSclk : stS.clock < s.clock := by
                    have := evalCrepSemHOLProgExact_clock_le
                      { decClockCrepSemHOL s with locals := HolFiniteMapExact.empty.updateList (ns.zip args) } prog
                    rw [hb] at this; simp [decClockCrepSemHOL] at this; omega
                  obtain ⟨ck3, r3, t3, hrun3, _, _, _, _, hr3, h3l⟩ :=
                    crepToLoopNcompileCorrectOf hp { stS with locals := s.locals } res s1 Z ctxt l
                      hev hne h2s h2m h2g h2c' hZl
                  have hbodyJ : ∀ J, 1 ≤ J →
                      LoopSemStateFiniteExact.evaluate hbody
                        (LoopSemStateFiniteExact.setVar (ctxt.vmax + 1) (.word eid)
                          { t2' with clock := t2'.clock + J, locals := sptInter sA.locals l }) =
                      LoopSemStateFiniteExact.cutRes l
                        (LoopSemStateFiniteExact.evaluate (compileHOLExact ctxt l hp)
                          { Z with clock := Z.clock + (J - 1) }) := by
                    intro J hJ
                    simp only [hbody]
                    rw [LoopSemStateFiniteExact.evaluate]
                    simp only [LoopSemStateFiniteExact.setVar, sptLookup_sptInsert, ↓reduceIte,
                      LoopSemStateFiniteExact.getVarImm, wordCmpHOL,
                      beq_self_eq_true, Bool.not_true, Bool.false_eq_true, ↓reduceIte]
                    rw [LoopSemStateFiniteExact.evaluate_seq, LoopSemStateFiniteExact.evaluate]
                    simp only [show ¬ t2'.clock + J = 0 by omega, ↓reduceIte]
                    congr 3
                    simp only [LoopSemStateFiniteExact.decClock, Z]; congr 1; omega
                  have hbudBodyJ : ∀ J, 1 ≤ J →
                      loopRvBudget Sc Sl Sr hbody
                        (LoopSemStateFiniteExact.setVar (ctxt.vmax + 1) (.word eid)
                          { t2' with clock := t2'.clock + J, locals := sptInter sA.locals l }) =
                      loopRvBudget Sc Sl Sr (compileHOLExact ctxt l hp)
                        { Z with clock := Z.clock + (J - 1) } := by
                    intro J hJ
                    simp only [hbody]
                    rw [loopRvBudget.eq_def]
                    simp only [LoopSemStateFiniteExact.setVar, sptLookup_sptInsert, ↓reduceIte,
                      LoopSemStateFiniteExact.getVarImm, wordCmpHOL,
                      beq_self_eq_true, Bool.not_true, Bool.false_eq_true, ↓reduceIte]
                    rw [loopRvBudget_seq_eq, loopRvBudget_tick, LoopSemStateFiniteExact.evaluate]
                    simp only [show ¬ t2'.clock + J = 0 by omega, ↓reduceIte, Nat.zero_add]
                    congr 1
                    simp only [LoopSemStateFiniteExact.decClock, Z]; congr 1; omega
                  cases res with
                  | none =>
                    have hr3' : r3 = none := by simpa [resultToLoop] using hr3
                    subst hr3'
                    have h3l' : crepToLoopLocalsRelExact ctxt l s1.locals t3.locals := h3l
                    have h3k : LoopSemStateFiniteExact.evaluate (compileHOLExact ctxt l hp)
                        { Z with clock := Z.clock + (ck3 + 3 - 1) } =
                        (none, { t3 with clock := t3.clock + 2 }) := by
                      simpa [Nat.add_assoc] using LoopSemStateFiniteExact.evaluate_add_clock_eq
                        (compileHOLExact ctxt l hp) { Z with clock := Z.clock + ck3 } none t3 2 hrun3 (by simp)
                    have hsub2 : LoopSemStateFiniteExact.sptSubsetLive l t3.locals := h3l'.2.2.1
                    have hc1 : LoopSemStateFiniteExact.cutRes l (none, { t3 with clock := t3.clock + 2 }) =
                        (none, { t3 with locals := sptInter t3.locals l, clock := t3.clock + 1 }) := by
                      rw [LoopSemStateFiniteExact.cutRes]; simp only
                      rw [LoopSemStateFiniteExact.cutState_of_subset l { t3 with clock := t3.clock + 2 } hsub2]
                      simp [LoopSemStateFiniteExact.decClock]
                    have hsub3 : LoopSemStateFiniteExact.sptSubsetLive l (sptInter t3.locals l) :=
                      (locals_rel_inter ctxt l s1.locals t3.locals h3l').2.2.1
                    have hc2 : LoopSemStateFiniteExact.cutRes l
                        (none, { t3 with locals := sptInter t3.locals l, clock := t3.clock + 1 }) =
                        (none, { t3 with locals := sptInter (sptInter t3.locals l) l }) := by
                      rw [LoopSemStateFiniteExact.cutRes]; simp only
                      rw [LoopSemStateFiniteExact.cutState_of_subset l
                        { t3 with locals := sptInter t3.locals l, clock := t3.clock + 1 } hsub3]
                      simp [LoopSemStateFiniteExact.decClock]
                    have hrunW : LoopSemStateFiniteExact.evaluate
                        (compileHOLExact ctxt l (.call (some (rts, some (eid, hp))) fname argexps))
                        { t with clock := t.clock + (ck1 + (ck2 + (ck3 + 3))) } =
                        (res1, { t3 with locals := sptInter (sptInter t3.locals l) l }) := by
                      rw [hcallEval (ck3 + 3), h2r]; simp only [resultToLoop]
                      rw [hbodyJ (ck3 + 3) (by omega), h3k, hc1, hc2, hres]; rfl
                    refine byWitness (ck1 + (ck2 + (ck3 + 3))) _ hrunW ?_
                    rw [hcallBud (ck3 + 3), h2r]; simp only [resultToLoop]
                    rw [hbudBodyJ (ck3 + 3) (by omega)]
                    have hbo := hbudOpt (ck3 + 3)
                    have hbh := ih' hp { stS with locals := s.locals } none s1 Z ctxt l
                      (ck3 + 3 - 1) none { t3 with clock := t3.clock + 2 }
                      (Prod.Lex.left _ _ hstSclk) hev hne hnt h2s h2m h2g h2c' hZl h3k rfl
                    exact Nat.add_le_add (Nat.add_le_add_left hbo Sc) hbh
                  | some r =>
                    obtain ⟨x, hx⟩ : ∃ x, r3 = some x := by
                      cases r <;> simp only [resultToLoop] at hr3 <;> exact ⟨_, hr3⟩
                    have h3k : LoopSemStateFiniteExact.evaluate (compileHOLExact ctxt l hp)
                        { Z with clock := Z.clock + (ck3 + 1 - 1) } = (r3, t3) := by
                      simpa using hrun3
                    have hrunW : LoopSemStateFiniteExact.evaluate
                        (compileHOLExact ctxt l (.call (some (rts, some (eid, hp))) fname argexps))
                        { t with clock := t.clock + (ck1 + (ck2 + (ck3 + 1))) } = (res1, t3) := by
                      rw [hcallEval (ck3 + 1), h2r]; simp only [resultToLoop]
                      rw [hbodyJ (ck3 + 1) (by omega), h3k, hx]
                      simp only [LoopSemStateFiniteExact.cutRes]
                      rw [← hx, hr3, ← hres]
                    refine byWitness (ck1 + (ck2 + (ck3 + 1))) t3 hrunW ?_
                    rw [hcallBud (ck3 + 1), h2r]; simp only [resultToLoop]
                    rw [hbudBodyJ (ck3 + 1) (by omega)]
                    have hbo := hbudOpt (ck3 + 1)
                    have hbh := ih' hp { stS with locals := s.locals } (some r) s1 Z ctxt l
                      (ck3 + 1 - 1) r3 t3
                      (Prod.Lex.left _ _ hstSclk) hev hne hnt h2s h2m h2g h2c' hZl h3k hr3
                    exact Nat.add_le_add (Nat.add_le_add_left hbo Sc) hbh
                · simp only [hee, ↓reduceIte, Prod.mk.injEq] at hev ⊢
                  obtain ⟨rfl, rfl⟩ := hev
                  have hbNeq : (eid == eid') = false := beq_eq_false_iff_ne.mpr hee
                  have hrunW : LoopSemStateFiniteExact.evaluate
                      (compileHOLExact ctxt l (.call (some (rts, some (eid', hp))) fname argexps))
                      { t with clock := t.clock + (ck1 + (ck2 + 0)) } =
                      (res1, LoopSemStateFiniteExact.callEnv []
                        (LoopSemStateFiniteExact.setVar (ctxt.vmax + 1) (.word eid)
                          { t2' with locals := sptInter sA.locals l })) := by
                    rw [hcallEval 0, h2r, hres]
                    simp only [resultToLoop, hbody, LoopSemStateFiniteExact.evaluate,
                      LoopSemStateFiniteExact.setVar, sptLookup_sptInsert, ↓reduceIte,
                      LoopSemStateFiniteExact.getVarImm, wordCmpHOL, hbNeq, Bool.not_false]; rfl
                  refine byWitness (ck1 + (ck2 + 0)) _ hrunW ?_
                  rw [hcallBud 0, h2r]
                  simp only [resultToLoop, hbody]
                  have hbudNeq : loopRvBudget Sc Sl Sr
                      (HolLoopProg.ite Cmp.notEqual (ctxt.vmax + 1) (RegImm.imm eid')
                        (HolLoopProg.raise (ctxt.vmax + 1))
                        (HolLoopProg.seq HolLoopProg.tick (compileHOLExact ctxt l hp)) l)
                      (LoopSemStateFiniteExact.setVar (ctxt.vmax + 1) (WordLocW.word eid)
                        { t2' with clock := t2'.clock + 0, locals := sptInter sA.locals l }) = Sr := by
                    rw [loopRvBudget.eq_def]
                    simp only [LoopSemStateFiniteExact.setVar, sptLookup_sptInsert, ↓reduceIte,
                      LoopSemStateFiniteExact.getVarImm, wordCmpHOL, hbNeq, Bool.not_false,
                      loopRvBudget_raise]
                  rw [hbudNeq]
                  exact Nat.add_le_add_right (Nat.add_le_add_left (hbudOpt 0) Sc) Sr

/-- **Entry-call `crep_to_loop` budget bound**, composing `crep_arith` (`crepRvBudget_simp`),
`crepToLoop_rvBudget_le`, and `crepRvBudget_le_ticks`: matches `Assembly.crepToLoop_run_bounded`. -/
theorem crepToLoop_entry_rvBudget (Sc Sl Sr Sw : Nat) (hSl : Sl + 2 ≤ Sc)
    (s : CrepSemHOLState width σ) (t : LoopSemStateFiniteExact width σ)
    (crep_code : List (MlString × List Nat × CrepProgHOL width))
    (start : MlString) (lc : Nat) (c : AsmArchitecture)
    (hSrB : ∀ e ∈ crep_code, crepSrSize Sr e.2.2 ≤ Sw)
    (h : s.memaddrs = (fun address => t.mdomain address = true) ∧
        s.be = t.be ∧ s.shMemaddrs = (fun address => t.shMdomain address = true) ∧
        s.ffi = t.ffi ∧ s.baseAddr = t.baseAddr ∧ s.topAddr = t.topAddr ∧
        crepToLoopMemRelHOLExact s.memory t.memory s.memaddrs ∧
        crepToLoopGlobalsRelHOLExact s.globals t.globals ∧
        (crep_code.map Prod.fst).Nodup ∧
        s.code = alistToFmapCodeExact crep_code ∧
        t.code = sptFromAList (compileProgHOLExact c crep_code) ∧
        s.locals = HolFiniteMapExact.empty ∧
        (crepToLoopMakeFuncsExactHOL crep_code).lookup start = some (lc, 0) ∧
        crepSemantics s start ≠ .fail)
    (k kw : Nat) (res : Option (CrepResultHOLExact width)) (s1 : CrepSemHOLState width σ)
    (res' : Option (LoopSemStateFiniteExact.LoopResultExact width)) (t1 : LoopSemStateFiniteExact width σ)
    (hev : evalCrepSemHOLProgExact { s with clock := k } (.call none start []) = (res, s1))
    (hne : res ≠ some .error) (hnt : res ≠ some .timeOut)
    (hrun : LoopSemStateFiniteExact.evaluate (.call none (some lc) [] none) { t with clock := kw } = (res', t1))
    (hres : res' = resultToLoop res) :
    loopRvBudget Sc Sl Sr (.call none (some lc) [] none) { t with clock := kw } ≤
      (Sc + Sw) * (k - s1.clock) := by
  obtain ⟨hmd, hbe, hsh, hffi, hbase, htop, hmem, hglob, hdist, hscode, htcode, hloc, hmf, hfail⟩ := h
  obtain ⟨prog, hprog⟩ :=
    crepSemantics_ne_fail_imp_holAlookup s crep_code start hscode hloc hdist hfail
  let nctxt : CrepToLoopContextExact :=
    mkCtxtExact c HolFiniteMapExact.empty (crepToLoopMakeFuncsExactHOL crep_code) 0
  have hcode2 : crepToLoopCodeRel2Exact nctxt s.code t.code := by
    rw [hscode, htcode]
    exact mkCtxtCodeImpCodeRel2Exact c crep_code start prog ⟨hdist, hprog⟩
  have hlc : findLabExact nctxt start = lc := by
    simp [findLabExact, nctxt, mkCtxtExact, hmf]
  have hdv : crepToLoopDistinctVarsExact nctxt.vars := by
    intro x y n m hx; simp [nctxt, mkCtxtExact, HolFiniteMapExact.empty] at hx
  have hcm : crepToLoopCtxtMaxExact nctxt.vmax nctxt.vars := by
    intro v m hv; simp [nctxt, mkCtxtExact, HolFiniteMapExact.empty] at hv
  have hsimpEv : evalCrepSemHOLProgExact (crepSimpMapcsHOL { s with clock := k })
      (crepSimpProgHOL (.call none start [])) = (res, crepSimpMapcsHOL s1) :=
    crepArithSimpProgCorrect (.call none start []) { s with clock := k } res s1 hev hne
  have hcb : CodeBoundedCrepSr Sr Sw { s with clock := k } := by
    intro f ns p hl
    simp only [hscode] at hl
    exact hSrB _ (alistToFmapCodeExact_lookup_mem crep_code f ns p hl)
  have hcrepBud : crepRvBudget Sc Sl Sr (.call none start []) { s with clock := k } ≤
      (Sc + Sw) * (k - s1.clock) := by
    have h1 := crepRvBudget_le_ticks Sc Sl Sr Sw hSl (.call none start []) { s with clock := k }
      res s1 hev hne (by simp [crepSrSize, crepSr3]) hcb
    have h2 : crepSrRes Sr (.call none start [] : CrepProgHOL width) res = 0 := by
      cases res <;> simp [crepSrRes, crepSr3]
    simpa [h2] using h1
  have hsimpBud := crepRvBudget_simp Sc Sl Sr (CrepProgHOL.call none start []) { s with clock := k } res s1 hev hne
  have hcallEq : crepSimpProgHOL (CrepProgHOL.call none start [] : CrepProgHOL width) =
      CrepProgHOL.call none start [] :=
    crepSimpProgHOL_call_none_nil start
  have hcompEq : compileHOLExact nctxt .ln (CrepProgHOL.call none start [] : CrepProgHOL width) =
      (HolLoopProg.call none (some lc) [] none).seq .skip := by
    simpa [hlc] using compileHOLExact_call_none_nil (width := width) nctxt start
  have hstRel : crepToLoopStateRelExact (crepSimpMapcsHOL { s with clock := k }) { t with clock := k } :=
    ⟨hmd, hsh, rfl, hbe, hffi, hbase, htop⟩
  have hlocRel : crepToLoopLocalsRelExact nctxt .ln (crepSimpMapcsHOL { s with clock := k }).locals
      ({ t with clock := k } : LoopSemStateFiniteExact width σ).locals := by
    refine ⟨hdv, hcm, fun x hx => by simp [sptMem, sptDomain, sptLookup] at hx, fun vn val hval => ?_⟩
    simp [crepSimpMapcsHOL, hloc, HolFiniteMapExact.empty] at hval
  have hcodeRel : crepToLoopCodeRelExact nctxt (crepSimpMapcsHOL { s with clock := k }).code
      ({ t with clock := k } : LoopSemStateFiniteExact width σ).code := hcode2
  obtain ⟨ck0, r0, t0, hrun0, _, _, _, _, hr0, _⟩ :=
    crepToLoopNcompileCorrectOf (CrepProgHOL.call none start []) (crepSimpMapcsHOL { s with clock := k })
      res (crepSimpMapcsHOL s1) { t with clock := k } nctxt .ln
      (hcallEq ▸ hsimpEv) hne hstRel hmem hglob hcodeRel hlocRel
  have hle0 := crepToLoop_rvBudget_le Sc Sl Sr (.call none start [])
    (crepSimpMapcsHOL { s with clock := k }) res (crepSimpMapcsHOL s1)
    { t with clock := k } nctxt .ln ck0 r0 t0
    (hcallEq ▸ hsimpEv) hne hnt hstRel hmem hglob hcodeRel hlocRel hrun0 hr0
  rw [hcompEq] at hrun0 hle0
  have hseqSkipEv : ∀ u : LoopSemStateFiniteExact width σ,
      LoopSemStateFiniteExact.evaluate ((HolLoopProg.call none (some lc) [] none).seq .skip) u =
        LoopSemStateFiniteExact.evaluate (HolLoopProg.call none (some lc) [] none) u := by
    intro u; rw [LoopSemStateFiniteExact.evaluate_seq]
    cases LoopSemStateFiniteExact.evaluate (.call none (some lc) [] none) u with
    | mk r _ => cases r <;> simp [LoopSemStateFiniteExact.evaluate]
  have hseqSkipBud : ∀ u : LoopSemStateFiniteExact width σ,
      loopRvBudget Sc Sl Sr ((HolLoopProg.call none (some lc) [] none).seq .skip) u =
        loopRvBudget Sc Sl Sr (HolLoopProg.call none (some lc) [] none) u := by
    intro u; rw [loopRvBudget_seq_eq]
    cases LoopSemStateFiniteExact.evaluate (.call none (some lc) [] none) u with
    | mk r _ => cases r <;> simp
  rw [hseqSkipEv] at hrun0
  rw [hseqSkipBud] at hle0
  have hres'nt : res' ≠ some .timeOut := by
    rw [hres]; rcases res with _ | v
    · simp [resultToLoop]
    · cases v <;> simp [resultToLoop]
      exact hnt rfl
  have hres'ne : res' ≠ some .error := by
    rw [hres]; rcases res with _ | v
    · simp [resultToLoop]
    · cases v <;> simp [resultToLoop]
      exact hne rfl
  have hr0eq : r0 = res' := hr0.trans hres.symm
  have hrun0' : LoopSemStateFiniteExact.evaluate (.call none (some lc) [] none)
      { t with clock := k + ck0 } = (res', t0) := by
    rw [← hr0eq]; simpa using hrun0
  have hindep := loopRvBudget_clock_indep Sc Sl Sr (.call none (some lc) [] none) t kw (k + ck0)
    res' res' t1 t0 hrun hrun0' hres'nt hres'ne hres'nt hres'ne
  rw [hindep]
  have hle0' : loopRvBudget Sc Sl Sr (.call none (some lc) [] none) { t with clock := k + ck0 } ≤
      crepRvBudget Sc Sl Sr (.call none start []) (crepSimpMapcsHOL { s with clock := k }) := by
    simpa using hle0
  rw [← hcallEq, hsimpBud] at hle0'
  exact Nat.le_trans hle0' hcrepBud

end

end InitECandidate.Solver.RvBound
