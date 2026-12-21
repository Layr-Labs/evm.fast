import Flapjack.Pancake.Semantics.CrepProps
import Flapjack.Pancake.Proofs.CrepArith.SimpProgCorrect.Assembly

/-!
# RISC-V-weighted CrepSem cost (`crepRvBudget`) and straight-line `shMem`/`raise` size (`crepSrSize`)

* `crepRvBudget Sc Sl Sr p s`: sums the RISC-V-weighted execution cost along
  `evalCrepSemHOLProgExact s p`:
  - `.call`: `Sc` per call tick
  - `.while`: `Sl + 2` per back-edge tick
  - `.raise`: `Sr`
  - `.shMem`: `1`
  - `.tick`, `.ite`, `.dec`, `.seq`, expressions, and all other leaves: `0`.

* `crepSrSize`: exact maximum `shMem`/`raise` cost along one straight-line Crep path
  (with `.raise` always exiting and costing `Sr`, `.shMem` costing `1`, and `.while`/`.call`
  delimiting ticks). Since `.raise` exits immediately, a straight-line segment pays at most
  `crepSrWeight Sr p` between any two Crep ticks!

* `crepRvBudget_le_ticks`: under `CodeBoundedCrepSr Sw s`,
  `crepRvBudget Sc Sl Sr p s ≤ (Sc + Sw) * (s.clock - s'.clock) + crepSrRes Sr p r`.
-/

set_option autoImplicit false

namespace InitECandidate.Solver.RvBound

open Flapjack

section
variable {width : Nat} [NeZero width] {σ : Type}

private theorem evalCrep_clock_le_of_eq {u u' : CrepSemHOLState width σ}
    {q : CrepProgHOL width} {r : Option (CrepResultHOLExact width)}
    (h : evalCrepSemHOLProgExact u q = (r, u')) : u'.clock ≤ u.clock := by
  have := evalCrepSemHOLProgExact_clock_le u q; rw [h] at this; exact this

/-- Weighted RISC-V step budget along `evalCrepSemHOLProgExact s p`. -/
noncomputable def crepRvBudget (Sc Sl Sr : Nat)
    (p : CrepProgHOL width) (s : CrepSemHOLState width σ) : Nat :=
  match p with
  | .dec name e body =>
      match evalCrepSemHOLExp s e with
      | none => 0
      | some v => crepRvBudget Sc Sl Sr body (CrepSemHOLState.setVar name v s)
  | .seq c1 c2 =>
      match _h : evalCrepSemHOLProgExact s c1 with
      | (none, s1) => crepRvBudget Sc Sl Sr c1 s + crepRvBudget Sc Sl Sr c2 s1
      | (some _, _) => crepRvBudget Sc Sl Sr c1 s
  | .ite e c1 c2 =>
      match evalCrepSemHOLExp s e with
      | some (.word w) =>
          if w ≠ 0 then crepRvBudget Sc Sl Sr c1 s else crepRvBudget Sc Sl Sr c2 s
      | _ => 0
  | .while e c =>
      match evalCrepSemHOLExp s e with
      | some (.word w) =>
          if w ≠ 0 then
            if _hz : s.clock = 0 then 0
            else
              match _hb : evalCrepSemHOLProgExact (decClockCrepSemHOL s) c with
              | (none, s1) =>
                  crepRvBudget Sc Sl Sr c (decClockCrepSemHOL s) + (Sl + 2) +
                    crepRvBudget Sc Sl Sr (.while e c) s1
              | (some (.continue 0), s1) =>
                  crepRvBudget Sc Sl Sr c (decClockCrepSemHOL s) + (Sl + 2) +
                    crepRvBudget Sc Sl Sr (.while e c) s1
              | (_, _) => crepRvBudget Sc Sl Sr c (decClockCrepSemHOL s)
          else 0
      | _ => 0
  | .raise _ => Sr
  | .shMem _ _ _ => 1
  | .call caltyp fname argexps =>
      match argexps.mapM (evalCrepSemHOLExp s) with
      | none => 0
      | some args =>
          match lookupCodeFiniteHOL s.code fname args args.length with
          | none => 0
          | some (prog, newlocals) =>
              if (match caltyp with | none => false | some (rts, _) => !decide rts.Nodup) then 0
              else if _hz : s.clock = 0 then 0
              else
                match _hb : evalCrepSemHOLProgExact { decClockCrepSemHOL s with locals := newlocals } prog with
                | (some (.exception eid), st) =>
                    match caltyp with
                    | none =>
                        Sc + crepRvBudget Sc Sl Sr prog { decClockCrepSemHOL s with locals := newlocals }
                    | some (_, none) =>
                        Sc + crepRvBudget Sc Sl Sr prog { decClockCrepSemHOL s with locals := newlocals } + Sr
                    | some (_, some (eid', hprog)) =>
                        if eid = eid' then
                          Sc + crepRvBudget Sc Sl Sr prog { decClockCrepSemHOL s with locals := newlocals } +
                            crepRvBudget Sc Sl Sr hprog { st with locals := s.locals }
                        else
                          Sc + crepRvBudget Sc Sl Sr prog { decClockCrepSemHOL s with locals := newlocals } + Sr
                | (_, _) =>
                    Sc + crepRvBudget Sc Sl Sr prog { decClockCrepSemHOL s with locals := newlocals }
  | _ => 0
termination_by (s.clock, sizeOf p)
decreasing_by
  · exact Prod.Lex.right _ (by simp; omega)
  · exact Prod.Lex.right _ (by simp; omega)
  · have h1 := evalCrep_clock_le_of_eq _h
    rcases Nat.lt_or_eq_of_le h1 with hlt | heq
    · exact Prod.Lex.left _ _ hlt
    · exact heq ▸ Prod.Lex.right _ (by simp; omega)
  · exact Prod.Lex.right _ (by simp; omega)
  · exact Prod.Lex.right _ (by simp; omega)
  · exact Prod.Lex.right _ (by simp; omega)
  · exact Prod.Lex.left _ _ (by simp [decClockCrepSemHOL]; omega)
  · have h1 := evalCrep_clock_le_of_eq _hb
    exact Prod.Lex.left _ _ (by simp [decClockCrepSemHOL] at h1; omega)
  · exact Prod.Lex.left _ _ (by simp [decClockCrepSemHOL]; omega)
  · have h1 := evalCrep_clock_le_of_eq _hb
    exact Prod.Lex.left _ _ (by simp [decClockCrepSemHOL] at h1; omega)
  · exact Prod.Lex.left _ _ (by simp [decClockCrepSemHOL]; omega)
  · exact Prod.Lex.left _ _ (by simp [decClockCrepSemHOL]; omega)
  · exact Prod.Lex.left _ _ (by simp [decClockCrepSemHOL]; omega)
  · exact Prod.Lex.left _ _ (by simp [decClockCrepSemHOL]; omega)
  · have h1 := evalCrep_clock_le_of_eq _hb
    exact Prod.Lex.left _ _ (by simp [decClockCrepSemHOL] at h1; omega)
  · exact Prod.Lex.left _ _ (by simp [decClockCrepSemHOL]; omega)
  · exact Prod.Lex.left _ _ (by simp [decClockCrepSemHOL]; omega)

/-- Straight-line `(alwaysExits, normalSrCost, exitSrCost)` for a `CrepProgHOL` at raise weight `Sr`
and shMem weight `1`, counting only `.shMem` and `.raise` without crossing `.while`/`.call` ticks. -/
def crepSr3 (Sr : Nat) : CrepProgHOL width → Bool × Nat × Nat
  | .skip | .primitive _ _ _ | .extCall _ _ _ _ _ | .tick | .assign _ _ | .storeGlob _ _
  | .store _ _ | .store32 _ _ | .storeByte _ _ => (false, 0, 0)
  | .break _ | .continue _ | .return _ => (true, 0, 0)
  | .raise _ => (true, 0, Sr)
  | .shMem _ _ _ => (false, 1, 1)
  | .dec _ _ b => crepSr3 Sr b
  | .seq a b =>
      let a3 := crepSr3 Sr a
      let b3 := crepSr3 Sr b
      if a3.1 then (true, 0, a3.2.2)
      else (b3.1, if b3.1 then 0 else a3.2.1 + b3.2.1, max a3.2.2 (a3.2.1 + b3.2.2))
  | .ite _ a b =>
      let a3 := crepSr3 Sr a
      let b3 := crepSr3 Sr b
      let ex := a3.1 && b3.1
      let n := if a3.1 then (if b3.1 then 0 else b3.2.1)
               else (if b3.1 then a3.2.1 else max a3.2.1 b3.2.1)
      (ex, n, max a3.2.2 b3.2.2)
  | .while _ b =>
      let b3 := crepSr3 Sr b
      let k := max b3.2.1 b3.2.2
      (false, k, k)
  | .call none _ _ => (true, 0, 0)
  | .call (some (_, none)) _ _ => (false, 0, Sr)
  | .call (some (_, some (_, h))) _ _ =>
      let h3 := crepSr3 Sr h
      (false, h3.2.1, max Sr h3.2.2)

def crepSrSize (Sr : Nat) (p : CrepProgHOL width) : Nat :=
  max (crepSr3 Sr p).2.1 (crepSr3 Sr p).2.2

def crepSrRes (Sr : Nat) (p : CrepProgHOL width) (r : Option (CrepResultHOLExact width)) : Nat :=
  match r with
  | none => (crepSr3 Sr p).2.1
  | some _ => (crepSr3 Sr p).2.2

theorem crepSr3_exits_normal (Sr : Nat) : ∀ p : CrepProgHOL width,
    (crepSr3 Sr p).1 = true → (crepSr3 Sr p).2.1 = 0
  | .dec _ _ b, h => crepSr3_exits_normal Sr b h
  | .seq a b, h => by
      simp only [crepSr3] at h ⊢
      cases ha : (crepSr3 Sr a).1 <;> cases hb : (crepSr3 Sr b).1 <;> simp [ha, hb] at h ⊢
  | .ite _ a b, h => by
      simp only [crepSr3] at h ⊢
      cases ha : (crepSr3 Sr a).1 <;> cases hb : (crepSr3 Sr b).1 <;> simp [ha, hb] at h ⊢
  | .call c _ _, h => by
      rcases c with _ | ⟨_, _ | ⟨_, _⟩⟩ <;> simp [crepSr3] at h ⊢
  | .skip, h | .primitive _ _ _, h | .extCall _ _ _ _ _, h | .break _, h | .continue _, h
  | .raise _, h | .return _, h | .tick, h | .assign _ _, h | .storeGlob _ _, h
  | .shMem _ _ _, h | .store _ _, h | .store32 _ _, h | .storeByte _ _, h | .while _ _, h => by
      simp [crepSr3] at h ⊢

theorem crepSrRes_le_size (Sr : Nat) (p : CrepProgHOL width)
    (r : Option (CrepResultHOLExact width)) :
    crepSrRes Sr p r ≤ crepSrSize Sr p := by
  cases r <;> simp only [crepSrRes, crepSrSize] <;> omega

/-- `crepSimpProgHOL` leaves `crepSr3` invariant (it only simplifies expressions). -/
theorem crepSr3_simp (Sr : Nat) : ∀ p : CrepProgHOL width,
    crepSr3 Sr (crepSimpProgHOL p) = crepSr3 Sr p
  | .skip | .primitive _ _ _ | .extCall _ _ _ _ _ | .break _ | .continue _
  | .raise _ | .return _ | .tick | .assign _ _ | .storeGlob _ _
  | .shMem _ _ _ | .store _ _ | .store32 _ _ | .storeByte _ _ => by
      simp [crepSimpProgHOL, crepSr3]
  | .dec _ _ b => by simp [crepSimpProgHOL, crepSr3, crepSr3_simp Sr b]
  | .seq a b => by simp [crepSimpProgHOL, crepSr3, crepSr3_simp Sr a, crepSr3_simp Sr b]
  | .ite _ a b => by simp [crepSimpProgHOL, crepSr3, crepSr3_simp Sr a, crepSr3_simp Sr b]
  | .while _ b => by simp [crepSimpProgHOL, crepSr3, crepSr3_simp Sr b]
  | .call c _ _ => by
      rcases c with _ | ⟨_, _ | ⟨_, h⟩⟩ <;> simp [crepSimpProgHOL, crepSr3]
      rw [crepSr3_simp Sr h]; exact ⟨rfl, rfl⟩

theorem crepSrSize_simp (Sr : Nat) (p : CrepProgHOL width) :
    crepSrSize Sr (crepSimpProgHOL p) = crepSrSize Sr p := by
  simp [crepSrSize, crepSr3_simp]

/-- If `(crepSr3 Sr p).1 = true`, evaluating `p` never produces `none`. -/
theorem evalCrep_ne_none_of_srExits (Sr : Nat) :
    ∀ (p : CrepProgHOL width) (s : CrepSemHOLState width σ)
      (r : Option (CrepResultHOLExact width)) (s1 : CrepSemHOLState width σ),
      evalCrepSemHOLProgExact s p = (r, s1) → (crepSr3 Sr p).1 = true → r ≠ none
  | .skip, _, _, _, _, h | .primitive _ _ _, _, _, _, _, h | .extCall _ _ _ _ _, _, _, _, _, h
  | .tick, _, _, _, _, h | .assign _ _, _, _, _, _, h | .storeGlob _ _, _, _, _, _, h
  | .shMem _ _ _, _, _, _, _, h | .store _ _, _, _, _, _, h | .store32 _ _, _, _, _, _, h
  | .storeByte _ _, _, _, _, _, h | .while _ _, _, _, _, _, h => by simp [crepSr3] at h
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
      rw [evalCrepSemHOLProgExact_eq_evaluate_def] at he; simp only at he
      cases h1 : es.mapM (evalCrepSemHOLExp s) <;> simp only [h1, Prod.mk.injEq] at he <;>
        (rw [← he.1]; simp)
  | .dec n e b, s, r, s1, he, h => by
      rw [evalCrepSemHOLProgExact_dec_holShape] at he
      cases h1 : evalCrepSemHOLExp s e with
      | none => simp only [h1, Prod.mk.injEq] at he; rw [← he.1]; simp
      | some v =>
        simp only [h1] at he
        rcases h2 : evalCrepSemHOLProgExact { s with locals := s.locals.updateEq (n, v) } b with ⟨rb, sb⟩
        rw [h2] at he; simp only [Prod.mk.injEq] at he; rw [← he.1]
        exact evalCrep_ne_none_of_srExits Sr b _ rb sb h2 h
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
        cases ha : (crepSr3 Sr a).1 with
        | true => exact absurd rfl (evalCrep_ne_none_of_srExits Sr a s none sa h1 ha)
        | false =>
          have hb : (crepSr3 Sr b).1 = true := by simpa [crepSr3, ha] using h
          exact evalCrep_ne_none_of_srExits Sr b sa r s1 he hb
  | .ite e a b, s, r, s1, he, h => by
      rw [evalCrepSemHOLProgExact_eq_evaluate_def] at he; simp only at he
      cases h1 : evalCrepSemHOLExp s e with
      | none => simp only [h1, Prod.mk.injEq] at he; rw [← he.1]; simp
      | some x =>
        cases x with
        | word w =>
          simp only [h1] at he
          have hab : (crepSr3 Sr a).1 = true ∧ (crepSr3 Sr b).1 = true := by
            simpa [crepSr3, Bool.and_eq_true] using h
          by_cases hw : w ≠ 0
          · rw [if_pos hw] at he; exact evalCrep_ne_none_of_srExits Sr a s r s1 he hab.1
          · rw [if_neg hw] at he; exact evalCrep_ne_none_of_srExits Sr b s r s1 he hab.2
  | .call none f args, s, r, s1, he, _ => by
      rw [evalCrepSemHOLProgExact_eq_evaluate_def] at he; simp only at he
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
            | some v => cases v <;> simp only [Prod.mk.injEq] at he <;> (rw [← he.1]; simp)
  | .call (some (_, none)) _ _, _, _, _, _, h => by simp [crepSr3] at h
  | .call (some (_, some _)) _ _, _, _, _, _, h => by simp [crepSr3] at h

/-- Every body of the Crep code table has `crepSrSize Sr ≤ Sw`. -/
def CodeBoundedCrepSr (Sr Sw : Nat) (s : CrepSemHOLState width σ) : Prop :=
  ∀ f ns p, s.code.lookup f = some (ns, p) → crepSrSize Sr p ≤ Sw

theorem CodeBoundedCrepSr.of_code {Sr Sw : Nat} {s t : CrepSemHOLState width σ}
    (hc : t.code = s.code) (h : CodeBoundedCrepSr Sr Sw s) : CodeBoundedCrepSr Sr Sw t := by
  intro f ns p hl; rw [hc] at hl; exact h f ns p hl

theorem CodeBoundedCrepSr.of_eval {Sr Sw : Nat} {s s1 : CrepSemHOLState width σ}
    {p : CrepProgHOL width} {r : Option (CrepResultHOLExact width)}
    (he : evalCrepSemHOLProgExact s p = (r, s1)) (h : CodeBoundedCrepSr Sr Sw s) :
    CodeBoundedCrepSr Sr Sw s1 :=
  CodeBoundedCrepSr.of_code (evaluateCodeInvariantHOL p s r s1 he) h

/-- `crep_arith` (`crepSimpProgHOL` + `crepSimpMapcsHOL`) preserves `crepRvBudget`. -/
theorem crepRvBudget_simp (Sc Sl Sr : Nat) :
    ∀ (p : CrepProgHOL width) (s : CrepSemHOLState width σ)
      (r : Option (CrepResultHOLExact width)) (s' : CrepSemHOLState width σ),
      evalCrepSemHOLProgExact s p = (r, s') → r ≠ some .error →
      crepRvBudget Sc Sl Sr (crepSimpProgHOL p) (crepSimpMapcsHOL s) =
        crepRvBudget Sc Sl Sr p s := by
  intro p s r s' hev hne
  induction hcl : (s.clock, sizeOf p) using
      (Prod.lex Nat.lt_wfRel Nat.lt_wfRel).wf.induction generalizing p s r s' with
  | _ mm ih =>
  subst hcl
  have ih' : ∀ q u rq uq,
      Prod.Lex (· < ·) (· < ·) (u.clock, sizeOf q) (s.clock, sizeOf p) →
      evalCrepSemHOLProgExact u q = (rq, uq) → rq ≠ some .error →
      crepRvBudget Sc Sl Sr (crepSimpProgHOL q) (crepSimpMapcsHOL u) =
        crepRvBudget Sc Sl Sr q u :=
    fun q u rq uq hlt h1 h2 => ih _ hlt q u rq uq h1 h2 rfl
  have hexp : ∀ (u : CrepSemHOLState width σ) (e : CrepExpHOL width) (v : HolWordLab width),
      evalCrepSemHOLExp u e = some v →
      evalCrepSemHOLExp (crepSimpMapcsHOL u) (crepSimpExpHOL e) = some v := by
    intro u e v h
    rw [crepSimpMapcsHOL_eq_mapc]
    exact crepSimpExpCorrectNativeHOL _ u e v h
  cases p with
  | dec n e b =>
    rw [evalCrepSemHOLProgExact_dec_holShape] at hev
    rw [crepSimpProgHOL, crepRvBudget, crepRvBudget]
    cases he1 : evalCrepSemHOLExp s e with
    | none => simp [he1] at hev; exact absurd hev.1.symm hne
    | some v =>
      rw [hexp s e v he1]
      simp only [he1] at hev ⊢
      rcases hb : evalCrepSemHOLProgExact { s with locals := s.locals.updateEq (n, v) } b with ⟨rb, sb⟩
      rw [hb] at hev; simp only [Prod.mk.injEq] at hev
      have hrbne : rb ≠ some .error := by rw [hev.1]; exact hne
      exact ih' b (CrepSemHOLState.setVar n v s) rb sb (Prod.Lex.right _ (by simp; omega)) hb hrbne
  | seq c1 c2 =>
    rw [evalCrepSemHOLProgExact_seq_holShape] at hev
    rw [crepSimpProgHOL, crepRvBudget, crepRvBudget]
    rcases h1 : evalCrepSemHOLProgExact s c1 with ⟨r1, s1⟩
    rw [h1] at hev
    have hr1ne : r1 ≠ some .error := by
      rintro rfl; simp at hev; exact hne hev.1.symm
    have hs1 := crepArithSimpProgCorrect c1 s r1 s1 h1 hr1ne
    rw [hs1]
    have hb1 := ih' c1 s r1 s1 (Prod.Lex.right _ (by simp; omega)) h1 hr1ne
    cases r1 with
    | some _ => exact hb1
    | none =>
      have hclk1 := evalCrepSemHOLProgExact_clock_le s c1; rw [h1] at hclk1
      have hlt2 : Prod.Lex (· < ·) (· < ·) (s1.clock, sizeOf c2) (s.clock, sizeOf (CrepProgHOL.seq c1 c2)) := by
        rcases Nat.lt_or_eq_of_le hclk1 with hlt | heq
        · exact Prod.Lex.left _ _ hlt
        · exact heq ▸ Prod.Lex.right _ (by simp; omega)
      simp only [↓reduceIte] at hev
      have hb2 := ih' c2 s1 r s' hlt2 hev hne
      simp only [hb1, hb2]
  | ite e c1 c2 =>
    rw [evalCrepSemHOLProgExact_eq_evaluate_def] at hev; simp only at hev
    rw [crepSimpProgHOL, crepRvBudget, crepRvBudget]
    cases he1 : evalCrepSemHOLExp s e with
    | none => simp [he1] at hev; exact absurd hev.1.symm hne
    | some x =>
      cases x with
      | word w =>
        rw [hexp s e (.word w) he1]
        simp only [he1] at hev ⊢
        by_cases hw : w = 0
        · simp only [hw, ne_eq, not_true_eq_false, ↓reduceIte] at hev ⊢
          exact ih' c2 s r s' (Prod.Lex.right _ (by simp; omega)) hev hne
        · simp only [hw, ne_eq, not_false_eq_true, ↓reduceIte] at hev ⊢
          exact ih' c1 s r s' (Prod.Lex.right _ (by simp; omega)) hev hne
  | «while» e c =>
    rw [evalCrepSemHOLProgExact_eq_evaluate_def] at hev; simp only at hev
    rw [crepSimpProgHOL, crepRvBudget, crepRvBudget]
    cases he1 : evalCrepSemHOLExp s e with
    | none => simp [he1] at hev; exact absurd hev.1.symm hne
    | some x =>
      cases x with
      | word w =>
        rw [hexp s e (.word w) he1]
        simp only [he1] at hev ⊢
        by_cases hw : w = 0
        · simp [hw]
        · simp only [hw, ne_eq, not_false_eq_true, ↓reduceIte] at hev ⊢
          by_cases hz : s.clock = 0
          · simp [crepSimpMapcsHOL, hz]
          · have hclkS : (crepSimpMapcsHOL s).clock = s.clock := rfl
            simp only [hclkS, hz, ↓reduceDIte, ↓reduceIte] at hev ⊢
            rcases hb : evalCrepSemHOLProgExact (decClockCrepSemHOL s) c with ⟨rb, s1⟩
            rw [hb] at hev
            have hrbne : rb ≠ some .error := by
              rintro rfl; simp [exitLoopCrepResult] at hev; exact hne hev.1.symm
            have hsb := crepArithSimpProgCorrect c (decClockCrepSemHOL s) rb s1 hb hrbne
            have hdec : decClockCrepSemHOL (crepSimpMapcsHOL s) = crepSimpMapcsHOL (decClockCrepSemHOL s) := rfl
            rw [hdec, hsb]
            have hbudB := ih' c (decClockCrepSemHOL s) rb s1
              (Prod.Lex.left _ _ (by simp [decClockCrepSemHOL]; omega)) hb hrbne
            have hs1clk : s1.clock < s.clock := by
              have := evalCrepSemHOLProgExact_clock_le (decClockCrepSemHOL s) c
              rw [hb] at this; simp [decClockCrepSemHOL] at this; omega
            cases rb with
            | none =>
              have hbudW := ih' (.while e c) s1 r s' (Prod.Lex.left _ _ hs1clk) hev hne
              simp only [crepSimpProgHOL] at hbudW
              simp only [hbudB, hbudW]
            | some v =>
              cases v with
              | «continue» n =>
                cases n with
                | zero =>
                  have hbudW := ih' (.while e c) s1 r s' (Prod.Lex.left _ _ hs1clk) hev hne
                  simp only [crepSimpProgHOL] at hbudW
                  simp only [hbudB, hbudW]
                | succ _ => exact hbudB
              | _ => exact hbudB
  | call caltyp fname argexps =>
    rw [evalCrepSemHOLProgExact_eq_evaluate_def] at hev; simp only at hev
    cases hargs : argexps.mapM (evalCrepSemHOLExp s) with
    | none => simp [hargs] at hev; exact absurd hev.1.symm hne
    | some args =>
      have hargsS : (argexps.map crepSimpExpHOL).mapM (evalCrepSemHOLExp (crepSimpMapcsHOL s)) = some args := by
        clear hev ih ih'
        induction argexps generalizing args with
        | nil => simp at hargs; subst hargs; rfl
        | cons e es ihE =>
          rw [List.map_cons, List.mapM_cons]
          rw [List.mapM_cons] at hargs
          cases h1 : evalCrepSemHOLExp s e with
          | none => simp [h1] at hargs
          | some v =>
            rw [h1] at hargs; simp only [Bind.bind, Option.bind] at hargs
            cases h2 : es.mapM (evalCrepSemHOLExp s) with
            | none => simp [h2] at hargs
            | some vs =>
              rw [h2] at hargs; simp only [Pure.pure, Option.some.injEq] at hargs; subst hargs
              rw [hexp s e v h1, ihE vs h2]; rfl
      simp only [hargs] at hev
      cases hlc : lookupCodeFiniteHOL s.code fname args args.length with
      | none => simp [hlc] at hev; exact absurd hev.1.symm hne
      | some pn =>
        obtain ⟨prog, newlocals⟩ := pn
        have hlcS : lookupCodeFiniteHOL (crepSimpMapcsHOL s).code fname args args.length =
            some (crepSimpProgHOL prog, newlocals) := by
          unfold lookupCodeFiniteHOL at hlc ⊢
          simp only [crepSimpMapcsHOL, HolFiniteMapExact.lookup_map2]
          cases hf : s.code.lookup fname with
          | none => simp [hf] at hlc
          | some q =>
            rcases q with ⟨ns, body⟩
            simp only [hf] at hlc ⊢
            split at hlc <;> simp_all
        simp only [hlc] at hev
        have hcalS : crepSimpProgHOL (.call caltyp fname argexps) =
            .call (match caltyp with
              | none => none
              | some (rts, none) => some (rts, none)
              | some (rts, some (eid, hp)) => some (rts, some (eid, crepSimpProgHOL hp)))
              fname (argexps.map crepSimpExpHOL) := by
          rcases caltyp with _ | ⟨_, _ | ⟨_, _⟩⟩ <;> simp [crepSimpProgHOL]
        rw [hcalS]
        rw [crepRvBudget.eq_def, crepRvBudget.eq_def]
        simp only [hargs, hargsS, hlc, hlcS]
        have hndB : (match caltyp with | none => false | some (rts, _) => !decide rts.Nodup) = false := by
          rcases caltyp with _ | ⟨rts, _⟩
          · rfl
          · by_cases hnd : rts.Nodup
            · simp [hnd]
            · simp [hnd] at hev; exact absurd hev.1.symm hne
        have hndB' : (match (match caltyp with
              | none => none
              | some (rts, none) => some (rts, none)
              | some (rts, some (eid, hp)) => some (rts, some (eid, crepSimpProgHOL hp))) with
             | none => false | some (rts, _) => !decide rts.Nodup) = false := by
          rcases caltyp with _ | ⟨_, _ | ⟨_, _⟩⟩ <;> exact hndB
        rw [if_neg (by rcases caltyp with _ | ⟨rts, _⟩ <;> simpa using hndB)] at hev
        rw [if_neg (by simp [hndB']), if_neg (by simp [hndB])]
        by_cases hz : s.clock = 0
        · simp [crepSimpMapcsHOL, hz]
        have hclkS : (crepSimpMapcsHOL s).clock = s.clock := rfl
        simp only [hclkS, hz, ↓reduceDIte, ↓reduceIte] at hev ⊢
        rcases hb : evalCrepSemHOLProgExact { decClockCrepSemHOL s with locals := newlocals } prog with ⟨rb, st⟩
        rw [hb] at hev
        have hrbne : rb ≠ some .error := by
          rintro rfl; rcases caltyp with _ | ⟨_, _ | ⟨_, _⟩⟩ <;> simp at hev <;> exact hne hev.1.symm
        have hsb := crepArithSimpProgCorrect prog { decClockCrepSemHOL s with locals := newlocals } rb st hb hrbne
        have hstEq : ({ decClockCrepSemHOL (crepSimpMapcsHOL s) with locals := newlocals } :
            CrepSemHOLState width σ) = crepSimpMapcsHOL { decClockCrepSemHOL s with locals := newlocals } := rfl
        rw [hstEq, hsb]
        have hbudP := ih' prog { decClockCrepSemHOL s with locals := newlocals } rb st
          (Prod.Lex.left _ _ (by simp [decClockCrepSemHOL]; omega)) hb hrbne
        have hstclk : st.clock < s.clock := by
          have := evalCrepSemHOLProgExact_clock_le { decClockCrepSemHOL s with locals := newlocals } prog
          rw [hb] at this; simp [decClockCrepSemHOL] at this; omega
        simp only [decClockCrepSemHOL] at hbudP ⊢
        cases rb with
        | none => simp [hbudP]
        | some v =>
          cases v with
          | exception eid =>
            rcases caltyp with _ | ⟨rts, _ | ⟨eid', hp⟩⟩
            · simp [hbudP]
            · simp [hbudP]
            · simp only at hev ⊢
              by_cases heid : eid = eid'
              · simp only [heid, ↓reduceIte] at hev ⊢
                have hlocEq : ({ crepSimpMapcsHOL st with locals := (crepSimpMapcsHOL s).locals } :
                    CrepSemHOLState width σ) = crepSimpMapcsHOL { st with locals := s.locals } := rfl
                rw [hlocEq]
                have hbudH := ih' hp { st with locals := s.locals } r s'
                  (Prod.Lex.left _ _ hstclk) hev hne
                rw [hbudP, hbudH]
              · simp [heid, hbudP]
          | _ => simp [hbudP]
  | _ => simp [crepSimpProgHOL, crepRvBudget]

/-- **Clock-tick bound on `crepRvBudget`**: under `Sl + 2 ≤ Sc` and `CodeBoundedCrepSr Sr Sw s`,
every Crep clock tick contributes at most `Sc + Sw`, plus `crepSrRes Sr p r` for straight-line
`.shMem`/`.raise` instructions. -/
theorem crepRvBudget_le_ticks (Sc Sl Sr Sw : Nat) (hSl : Sl + 2 ≤ Sc)
    (p : CrepProgHOL width) (s : CrepSemHOLState width σ)
    (r : Option (CrepResultHOLExact width)) (s' : CrepSemHOLState width σ)
    (hev : evalCrepSemHOLProgExact s p = (r, s')) (hne : r ≠ some .error)
    (hsz : crepSrSize Sr p ≤ Sw) (hcb : CodeBoundedCrepSr Sr Sw s) :
    crepRvBudget Sc Sl Sr p s ≤ (Sc + Sw) * (s.clock - s'.clock) + crepSrRes Sr p r := by
  let K := Sc + Sw
  induction hcl : (s.clock, sizeOf p) using
      (Prod.lex Nat.lt_wfRel Nat.lt_wfRel).wf.induction generalizing p s r s' with
  | _ mm ih =>
  subst hcl
  have ih' : ∀ q u rq uq,
      Prod.Lex (· < ·) (· < ·) (u.clock, sizeOf q) (s.clock, sizeOf p) →
      evalCrepSemHOLProgExact u q = (rq, uq) → rq ≠ some .error →
      crepSrSize Sr q ≤ Sw → CodeBoundedCrepSr Sr Sw u →
      crepRvBudget Sc Sl Sr q u ≤ (Sc + Sw) * (u.clock - uq.clock) + crepSrRes Sr q rq :=
    fun q u rq uq hlt h1 h2 h3 h4 => ih _ hlt q u rq uq h1 h2 h3 h4 rfl
  cases p with
  | dec n e b =>
    have hszb : crepSrSize Sr b ≤ Sw := by simpa [crepSrSize, crepSr3] using hsz
    rw [evalCrepSemHOLProgExact_dec_holShape] at hev
    rw [crepRvBudget]
    cases he1 : evalCrepSemHOLExp s e with
    | none => simp [he1] at hev; exact absurd hev.1.symm hne
    | some v =>
      simp only [he1] at hev ⊢
      rcases hb : evalCrepSemHOLProgExact { s with locals := s.locals.updateEq (n, v) } b with ⟨rb, sb⟩
      rw [hb] at hev; simp only [Prod.mk.injEq] at hev; obtain ⟨rfl, rfl⟩ := hev
      have hbud := ih' b (CrepSemHOLState.setVar n v s) rb sb
        (Prod.Lex.right _ (by simp; omega)) hb hne hszb hcb
      simpa [crepSrRes, crepSr3, CrepSemHOLState.setVar] using hbud
  | seq c1 c2 =>
    have hsz1 : crepSrSize Sr c1 ≤ Sw := by
      simp only [crepSrSize, crepSr3] at hsz ⊢
      cases ha : (crepSr3 Sr c1).1
      · cases hb : (crepSr3 Sr c2).1 <;> simp [ha, hb] at hsz ⊢ <;> omega
      · have ha0 := crepSr3_exits_normal Sr c1 ha
        simp [ha, ha0] at hsz ⊢; omega
    rw [evalCrepSemHOLProgExact_seq_holShape] at hev
    rw [crepRvBudget]
    rcases h1 : evalCrepSemHOLProgExact s c1 with ⟨r1, s1⟩
    rw [h1] at hev
    cases r1 with
    | some v =>
      simp only [Option.some_ne_none, ↓reduceIte, Prod.mk.injEq] at hev; obtain ⟨rfl, rfl⟩ := hev
      have hb1 := ih' c1 s (some v) s1 (Prod.Lex.right _ (by simp; omega)) h1 hne hsz1 hcb
      simp only [crepSrRes, crepSr3] at hb1 ⊢
      cases (crepSr3 Sr c1).1 <;> simp <;> omega
    | none =>
      simp only [↓reduceIte] at hev
      have haF : (crepSr3 Sr c1).1 = false := by
        cases ha : (crepSr3 Sr c1).1 with
        | false => rfl
        | true => exact absurd rfl (evalCrep_ne_none_of_srExits Sr c1 s none s1 h1 ha)
      have hsz2 : crepSrSize Sr c2 ≤ Sw := by
        simp only [crepSrSize, crepSr3, haF] at hsz ⊢
        cases hb : (crepSr3 Sr c2).1
        · simp [hb] at hsz ⊢; omega
        · have hb0 := crepSr3_exits_normal Sr c2 hb
          simp [hb, hb0] at hsz ⊢; omega
      have hb1 := ih' c1 s none s1 (Prod.Lex.right _ (by simp; omega)) h1 (by simp) hsz1 hcb
      have hclk1 := evalCrep_clock_le_of_eq h1
      have hlt2 : Prod.Lex (· < ·) (· < ·) (s1.clock, sizeOf c2) (s.clock, sizeOf (CrepProgHOL.seq c1 c2)) := by
        rcases Nat.lt_or_eq_of_le hclk1 with hlt | heq
        · exact Prod.Lex.left _ _ hlt
        · exact heq ▸ Prod.Lex.right _ (by simp; omega)
      have hb2 := ih' c2 s1 r s' hlt2 hev hne hsz2 (CodeBoundedCrepSr.of_eval h1 hcb)
      have hclk2 := evalCrep_clock_le_of_eq hev
      have hsub : s.clock - s'.clock = (s.clock - s1.clock) + (s1.clock - s'.clock) := by omega
      rw [hsub, Nat.mul_add]
      cases r with
      | none =>
        have hbF : (crepSr3 Sr c2).1 = false := by
          cases hb : (crepSr3 Sr c2).1 with
          | false => rfl
          | true => exact absurd rfl (evalCrep_ne_none_of_srExits Sr c2 s1 none s' hev hb)
        simp only [crepSrRes, crepSr3, haF, hbF, Bool.false_eq_true, ↓reduceIte] at hb1 hb2 ⊢; omega
      | some _ =>
        simp only [crepSrRes, crepSr3, haF, Bool.false_eq_true, ↓reduceIte] at hb1 hb2 ⊢; omega
  | ite e c1 c2 =>
    have hsz1 : crepSrSize Sr c1 ≤ Sw := by
      simp only [crepSrSize, crepSr3] at hsz ⊢
      cases ha : (crepSr3 Sr c1).1
      · cases hb : (crepSr3 Sr c2).1 <;> simp [ha, hb] at hsz ⊢ <;> omega
      · have ha0 := crepSr3_exits_normal Sr c1 ha
        cases hb : (crepSr3 Sr c2).1 <;> simp [ha, hb, ha0] at hsz ⊢ <;> omega
    have hsz2 : crepSrSize Sr c2 ≤ Sw := by
      simp only [crepSrSize, crepSr3] at hsz ⊢
      cases hb : (crepSr3 Sr c2).1
      · cases ha : (crepSr3 Sr c1).1 <;> simp [ha, hb] at hsz ⊢ <;> omega
      · have hb0 := crepSr3_exits_normal Sr c2 hb
        cases ha : (crepSr3 Sr c1).1 <;> simp [ha, hb, hb0] at hsz ⊢ <;> omega
    rw [evalCrepSemHOLProgExact_eq_evaluate_def] at hev; simp only at hev
    rw [crepRvBudget]
    cases he1 : evalCrepSemHOLExp s e with
    | none => simp [he1] at hev; exact absurd hev.1.symm hne
    | some x =>
      cases x with
      | word w =>
        simp only [he1] at hev ⊢
        by_cases hw : w = 0
        · simp only [hw, ne_eq, not_true_eq_false, ↓reduceIte] at hev ⊢
          have hb := ih' c2 s r s' (Prod.Lex.right _ (by simp; omega)) hev hne hsz2 hcb
          cases r with
          | none =>
            have hbF : (crepSr3 Sr c2).1 = false := by
              cases hb' : (crepSr3 Sr c2).1 with
              | false => rfl
              | true => exact absurd rfl (evalCrep_ne_none_of_srExits Sr c2 s none s' hev hb')
            simp only [crepSrRes, crepSr3, hbF] at hb ⊢
            cases (crepSr3 Sr c1).1 <;> simp <;> omega
          | some _ => simp only [crepSrRes, crepSr3] at hb ⊢; omega
        · simp only [hw, ne_eq, not_false_eq_true, ↓reduceIte] at hev ⊢
          have hb := ih' c1 s r s' (Prod.Lex.right _ (by simp; omega)) hev hne hsz1 hcb
          cases r with
          | none =>
            have haF : (crepSr3 Sr c1).1 = false := by
              cases ha : (crepSr3 Sr c1).1 with
              | false => rfl
              | true => exact absurd rfl (evalCrep_ne_none_of_srExits Sr c1 s none s' hev ha)
            simp only [crepSrRes, crepSr3, haF] at hb ⊢
            cases (crepSr3 Sr c2).1 <;> simp <;> omega
          | some _ => simp only [crepSrRes, crepSr3] at hb ⊢; omega
  | «while» e c =>
    have hszc : crepSrSize Sr c ≤ Sw := by simpa [crepSrSize, crepSr3] using hsz
    rw [evalCrepSemHOLProgExact_eq_evaluate_def] at hev; simp only at hev
    rw [crepRvBudget]
    cases he1 : evalCrepSemHOLExp s e with
    | none => simp [he1] at hev; exact absurd hev.1.symm hne
    | some x =>
      cases x with
      | word w =>
        simp only [he1] at hev ⊢
        by_cases hw : w = 0
        · simp [hw]
        · simp only [hw, ne_eq, not_false_eq_true, ↓reduceIte] at hev ⊢
          by_cases hz : s.clock = 0
          · simp [hz]
          · simp only [hz, ↓reduceDIte, ↓reduceIte] at hev ⊢
            rcases hb : evalCrepSemHOLProgExact (decClockCrepSemHOL s) c with ⟨rb, s1⟩
            rw [hb] at hev
            simp only at hev
            have hrbne : rb ≠ some .error := by
              rintro rfl; simp [exitLoopCrepResult] at hev; exact hne hev.1.symm
            have hbudB := ih' c (decClockCrepSemHOL s) rb s1
              (Prod.Lex.left _ _ (by simp [decClockCrepSemHOL]; omega)) hb hrbne hszc hcb
            have hclkB := evalCrep_clock_le_of_eq hb
            have hdecClk : (decClockCrepSemHOL s).clock = s.clock - 1 := rfl
            rw [hdecClk] at hclkB hbudB
            have hrLe : crepSrRes Sr c rb ≤ Sw := Nat.le_trans (crepSrRes_le_size Sr c rb) hszc
            cases rb with
            | none =>
              simp only at hev ⊢
              have hbudW := ih' (.while e c) s1 r s' (Prod.Lex.left _ _ (by omega))
                hev hne hsz (CodeBoundedCrepSr.of_eval hb hcb)
              have hclkW := evalCrep_clock_le_of_eq hev
              have hsub : s.clock - s'.clock = 1 + (s.clock - 1 - s1.clock) + (s1.clock - s'.clock) := by omega
              rw [hsub, Nat.mul_add, Nat.mul_add, Nat.mul_one]
              omega
            | some v =>
              cases v with
              | «continue» n =>
                cases n with
                | zero =>
                  simp only at hev ⊢
                  have hbudW := ih' (.while e c) s1 r s' (Prod.Lex.left _ _ (by omega))
                    hev hne hsz (CodeBoundedCrepSr.of_eval hb hcb)
                  have hclkW := evalCrep_clock_le_of_eq hev
                  have hsub : s.clock - s'.clock = 1 + (s.clock - 1 - s1.clock) + (s1.clock - s'.clock) := by omega
                  rw [hsub, Nat.mul_add, Nat.mul_add, Nat.mul_one]
                  omega
                | succ _ =>
                  simp only [exitLoopCrepResult, Prod.mk.injEq] at hev ⊢; obtain ⟨rfl, rfl⟩ := hev
                  have hsub : s.clock - s1.clock = 1 + (s.clock - 1 - s1.clock) := by omega
                  rw [hsub, Nat.mul_add, Nat.mul_one]
                  omega
              | «break» n =>
                cases n with
                | zero =>
                  simp only [Prod.mk.injEq] at hev ⊢; obtain ⟨rfl, rfl⟩ := hev
                  have hsub : s.clock - s1.clock = 1 + (s.clock - 1 - s1.clock) := by omega
                  rw [hsub, Nat.mul_add, Nat.mul_one]
                  omega
                | succ _ =>
                  simp only [exitLoopCrepResult, Prod.mk.injEq] at hev ⊢; obtain ⟨rfl, rfl⟩ := hev
                  have hsub : s.clock - s1.clock = 1 + (s.clock - 1 - s1.clock) := by omega
                  rw [hsub, Nat.mul_add, Nat.mul_one]
                  omega
              | _ =>
                simp only [exitLoopCrepResult, Prod.mk.injEq] at hev ⊢; obtain ⟨rfl, rfl⟩ := hev
                have hsub : s.clock - s1.clock = 1 + (s.clock - 1 - s1.clock) := by omega
                rw [hsub, Nat.mul_add, Nat.mul_one]
                omega
  | raise eid =>
    rw [evalCrepSemHOLProgExact_eq_evaluate_def] at hev; simp only [Prod.mk.injEq] at hev
    obtain ⟨rfl, rfl⟩ := hev
    simp [crepRvBudget, crepSrRes, crepSr3]
  | shMem _ _ _ =>
    rw [crepRvBudget.eq_def]
    cases r <;> simp [crepSrRes, crepSr3] <;> omega
  | call caltyp fname argexps =>
    rw [evalCrepSemHOLProgExact_eq_evaluate_def] at hev; simp only at hev
    rw [crepRvBudget.eq_def]
    cases hargs : argexps.mapM (evalCrepSemHOLExp s) with
    | none => simp [hargs] at hev; exact absurd hev.1.symm hne
    | some args =>
      simp only [hargs] at hev ⊢
      cases hlc : lookupCodeFiniteHOL s.code fname args args.length with
      | none => simp [hlc] at hev; exact absurd hev.1.symm hne
      | some pn =>
        obtain ⟨prog, newlocals⟩ := pn
        simp only [hlc] at hev ⊢
        have hszP : crepSrSize Sr prog ≤ Sw := by
          unfold lookupCodeFiniteHOL at hlc
          cases hf : s.code.lookup fname with
          | none => simp [hf] at hlc
          | some q =>
            rcases q with ⟨ns, body⟩; simp only [hf] at hlc
            split at hlc
            · simp only [Option.some.injEq, Prod.mk.injEq] at hlc
              obtain ⟨rfl, _⟩ := hlc
              exact hcb fname ns body hf
            · simp at hlc
        have hndB : (match caltyp with | none => false | some (rts, _) => !decide rts.Nodup) = false := by
          rcases caltyp with _ | ⟨rts, _⟩
          · rfl
          · by_cases hnd : rts.Nodup
            · simp [hnd]
            · simp [hnd] at hev; exact absurd hev.1.symm hne
        rw [if_neg (by rcases caltyp with _ | ⟨rts, _⟩ <;> simpa using hndB)] at hev
        rw [if_neg (by simp [hndB])]
        by_cases hz : s.clock = 0
        · simp [hz]
        simp only [hz, ↓reduceDIte, ↓reduceIte] at hev ⊢
        rcases hb : evalCrepSemHOLProgExact { decClockCrepSemHOL s with locals := newlocals } prog with ⟨rb, st⟩
        rw [hb] at hev
        have hrbne : rb ≠ some .error := by
          rintro rfl; rcases caltyp with _ | ⟨_, _ | ⟨_, _⟩⟩ <;> simp at hev <;> exact hne hev.1.symm
        have hbudP := ih' prog { decClockCrepSemHOL s with locals := newlocals } rb st
          (Prod.Lex.left _ _ (by simp [decClockCrepSemHOL]; omega)) hb hrbne hszP hcb
        have hclkP := evalCrepSemHOLProgExact_clock_le { decClockCrepSemHOL s with locals := newlocals } prog
        rw [hb] at hclkP; simp only [decClockCrepSemHOL] at hclkP hbudP
        have hrP : crepSrRes Sr prog rb ≤ Sw := Nat.le_trans (crepSrRes_le_size Sr prog rb) hszP
        have hcb1 : CodeBoundedCrepSr Sr Sw { decClockCrepSemHOL s with locals := newlocals } := hcb
        have hcb2 : CodeBoundedCrepSr Sr Sw st := CodeBoundedCrepSr.of_eval hb hcb1
        have hcbSt : CodeBoundedCrepSr Sr Sw { st with locals := s.locals } := hcb2
        simp only [decClockCrepSemHOL]
        cases rb with
        | none =>
          rcases caltyp with _ | ⟨_, _ | ⟨_, _⟩⟩ <;> (simp at hev; exact absurd hev.1.symm hne)
        | some v =>
          cases v with
          | exception eid =>
            rcases caltyp with _ | ⟨rts, _ | ⟨eid', hp⟩⟩
            · simp only [Prod.mk.injEq] at hev; obtain ⟨rfl, rfl⟩ := hev
              simp only [CrepSemHOLState.emptyLocals]
              have hsub : s.clock - st.clock = 1 + (s.clock - 1 - st.clock) := by omega
              rw [hsub, Nat.mul_add, Nat.mul_one]
              simp only [crepSrRes, crepSr3]; dsimp only [K] at *; omega
            · simp only [Prod.mk.injEq] at hev; obtain ⟨rfl, rfl⟩ := hev
              simp only [CrepSemHOLState.emptyLocals]
              have hsub : s.clock - st.clock = 1 + (s.clock - 1 - st.clock) := by omega
              rw [hsub, Nat.mul_add, Nat.mul_one]
              simp only [crepSrRes, crepSr3]; dsimp only [K] at *; omega
            · simp only at hev ⊢
              by_cases heid : eid = eid'
              · simp only [heid, ↓reduceIte] at hev ⊢
                have hszH : crepSrSize Sr hp ≤ Sw := by
                  simp only [crepSrSize, crepSr3] at hsz ⊢; omega
                have hbudH := ih' hp { st with locals := s.locals } r s'
                  (Prod.Lex.left _ _ (by simp only; omega)) hev hne hszH hcbSt
                have hclkH := evalCrepSemHOLProgExact_clock_le { st with locals := s.locals } hp
                rw [hev] at hclkH; simp only at hclkH hbudH
                have hsub : s.clock - s'.clock = 1 + (s.clock - 1 - st.clock) + (st.clock - s'.clock) := by omega
                rw [hsub, Nat.mul_add, Nat.mul_add, Nat.mul_one]
                cases r <;> simp only [crepSrRes, crepSr3] at hbudH ⊢ <;> dsimp only [K] at * <;> omega
              · simp only [heid, ↓reduceIte, Prod.mk.injEq] at hev ⊢; obtain ⟨rfl, rfl⟩ := hev
                simp only [CrepSemHOLState.emptyLocals]
                have hsub : s.clock - st.clock = 1 + (s.clock - 1 - st.clock) := by omega
                rw [hsub, Nat.mul_add, Nat.mul_one]
                simp only [crepSrRes, crepSr3]; dsimp only [K] at *; omega
          | «return» retvs =>
            have hclkEq : s'.clock = st.clock := by
              rcases caltyp with _ | ⟨rts, _⟩
              · simp only [Prod.mk.injEq] at hev; rw [← hev.2]; rfl
              · by_cases hlen : retvs.length ≠ rts.length
                · simp [hlen] at hev; exact absurd hev.1.symm hne
                · simp only [hlen, ↓reduceIte] at hev
                  cases hml : rts.mapM s.locals.lookup with
                  | none => simp [hml] at hev; exact absurd hev.1.symm hne
                  | some _ => simp only [hml, Prod.mk.injEq] at hev; rw [← hev.2]
            have hsub : s.clock - s'.clock = 1 + (s.clock - 1 - st.clock) := by omega
            rw [hsub, Nat.mul_add, Nat.mul_one]; dsimp only [K] at *; omega
          | timeOut | finalFfi _ =>
            simp only [Prod.mk.injEq] at hev; obtain ⟨rfl, rfl⟩ := hev
            simp only [CrepSemHOLState.emptyLocals]
            have hsub : s.clock - st.clock = 1 + (s.clock - 1 - st.clock) := by omega
            rw [hsub, Nat.mul_add, Nat.mul_one]; dsimp only [K] at *; omega
          | «break» _ | «continue» _ | error =>
            rcases caltyp with _ | ⟨_, _ | ⟨_, _⟩⟩ <;> (simp at hev; exact absurd hev.1.symm hne)
  | _ => simp [crepRvBudget]

end

end InitECandidate.Solver.RvBound
