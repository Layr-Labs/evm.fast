import InitECandidate.Solver.Addr35.Down
import InitECandidate.Solver.Addr35.Analyzer
import InitECandidate.Solver.Spec.HoareExt

/-!
# The first memory access of a loop body, found through expressions and declaration prefixes

`findE e`: a byte load `ld8 (B + i)` somewhere inside `e` (through `ld8`, `ld`, shifts, comparisons and operator
arguments): if `e` evaluates, that load succeeded, so `B + i` is mapped (`findE_sound`).
-/

set_option autoImplicit false

namespace InitECandidate.Solver.SourceCost
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)

variable {width : Nat} [NeZero width] {σ : Type} {X : Ctx width}

def addrE : ExpHOL width → Option (ExpHOL width × MlS)
  | .op .add [B, .var .local i] => if isBase i B then some (B, i) else none
  | _ => none

mutual
def findE : ExpHOL width → Option (ExpHOL width × MlS)
  | .loadByte a => (addrE a).orElse fun _ => findE a
  | .load _ a => findE a
  | .shift _ l r => (findE l).orElse fun _ => findE r
  | .cmp _ l r => (findE l).orElse fun _ => findE r
  | .op _ args => findL args
  | .panop _ args => findL args
  | _ => none
def findL : List (ExpHOL width) → Option (ExpHOL width × MlS)
  | [] => none
  | e :: es => (findE e).orElse fun _ => findL es
end

def AccHit (t : PanSemStateFiniteExact width σ) (r : ExpHOL width × MlS) : Prop :=
  ∃ w, addrOf r.1 r.2 t = some w ∧ Hit t.memaddrs w

theorem addrE_sound {a : ExpHOL width} {r : ExpHOL width × MlS} (h : addrE a = some r)
    {t : PanSemStateFiniteExact width σ} (inst : DecidablePred t.toExact.memaddrs) {w : BitVec width}
    (hw : @evalHOLExact width σ _ t.toExact inst a = some (.val (.word w))) : addrOf r.1 r.2 t = some w := by
  unfold addrE at h
  split at h
  · rename_i B i
    split at h
    · rename_i hB
      cases h
      exact eval_addr inst hB hw
    · cases h
  · cases h

theorem orElse_some {α : Type} {a : Option α} {b : Unit → Option α} {r : α} (h : (a.orElse b) = some r) :
    a = some r ∨ b () = some r := by
  cases a with
  | none => exact Or.inr h
  | some x => exact Or.inl h

mutual
theorem findE_sound {t : PanSemStateFiniteExact width σ} (inst : DecidablePred t.toExact.memaddrs) :
    ∀ (e : ExpHOL width) {r : ExpHOL width × MlS} {v : ValueHOL width}, findE e = some r →
      @evalHOLExact width σ _ t.toExact inst e = some v → AccHit t r
  | .loadByte a, r, v, h, hv => by
      simp only [findE] at h
      simp only [evalHOLExact] at hv
      split at hv
      · rename_i w hw
        rcases orElse_some h with h | h
        · refine ⟨w, addrE_sound h inst hw, Or.inr ?_⟩
          obtain ⟨b, hb, -⟩ := Option.map_eq_some_iff.mp hv
          unfold panMemLoadByteHOL at hb
          dsimp only at hb
          split at hb
          · assumption
          · simp at hb
        · exact findE_sound inst a h hw
      · simp at hv
  | .load sh a, r, v, h, hv => by
      simp only [findE] at h
      simp only [evalHOLExact] at hv
      split at hv
      · split at hv
        · rename_i w hw
          exact findE_sound inst a h hw
        · simp at hv
      · simp at hv
  | .shift _ l rr, r, v, h, hv => by
      simp only [findE] at h
      simp only [evalHOLExact] at hv
      split at hv
      · rename_i a b hl hr
        rcases orElse_some h with h | h
        · exact findE_sound inst l h hl
        · exact findE_sound inst rr h hr
      · simp at hv
  | .cmp _ l rr, r, v, h, hv => by
      simp only [findE] at h
      simp only [evalHOLExact] at hv
      split at hv
      · rename_i a b hl hr
        rcases orElse_some h with h | h
        · exact findE_sound inst l h hl
        · exact findE_sound inst rr h hr
      · simp at hv
  | .op _ args, r, v, h, hv => by
      simp only [findE] at h
      simp only [evalHOLExact] at hv
      split at hv
      · rename_i vs hvs
        exact findL_sound inst args h hvs
      · simp at hv
  | .panop _ args, r, v, h, hv => by
      simp only [findE] at h
      simp only [evalHOLExact] at hv
      split at hv
      · rename_i vs hvs
        exact findL_sound inst args h hvs
      · simp at hv
  | .const _, r, v, h, _ | .var _ _, r, v, h, _ | .rstruct _, r, v, h, _ | .rfield _ _, r, v, h, _
  | .nstruct _ _, r, v, h, _ | .nfield _ _, r, v, h, _ | .load32 _, r, v, h, _ | .baseAddr, r, v, h, _
  | .topAddr, r, v, h, _ | .bytesInWord, r, v, h, _ => by simp [findE] at h
theorem findL_sound {t : PanSemStateFiniteExact width σ} (inst : DecidablePred t.toExact.memaddrs) :
    ∀ (es : List (ExpHOL width)) {r : ExpHOL width × MlS} {vs : List (ValueHOL width)}, findL es = some r →
      @evalListHOLExact width σ _ t.toExact inst es = some vs → AccHit t r
  | [], r, vs, h, _ => by simp [findL] at h
  | e :: es, r, vs, h, hv => by
      simp only [findL] at h
      simp only [evalListHOLExact] at hv
      split at hv
      · rename_i v vs' he hes
        rcases orElse_some h with h | h
        · exact findE_sound inst e h he
        · exact findL_sound inst es h hes
      · simp at hv
end


/-! ## Programs -/

/-- `x` is neither the counter nor a local base of `r`. -/
def keepsR (r : ExpHOL width × MlS) (x : MlS) : Bool :=
  decide (x ≠ r.2) && (match r.1 with | .var .local b => decide (x ≠ b) | _ => true)

def contR (r : Option (ExpHOL width × MlS)) (x : MlS) : Option (ExpHOL width × MlS) :=
  match r with
  | some r => if keepsR r x then some r else none
  | none => none

def stAcc : ProgHOL width → Option (ExpHOL width × MlS)
  | .storeByte ad _ => (addrE ad).orElse fun _ => findE ad
  | _ => none

def seqG (a : ProgHOL width) : Option (ExpHOL width × MlS) → Option (ExpHOL width × MlS)
  | some r => if keepsB r.2 a && baseKeptB r.1 a && noContB a then some r else none
  | none => none

def findG : ProgHOL width → Option (ExpHOL width × MlS)
  | .dec x _ e k => (findE e).orElse fun _ => contR (findG k) x
  | .decCall x _ _ args k => (findL args).orElse fun _ => contR (findG k) x
  | .seq a k => (stAcc a).orElse fun _ => seqG a (findG k)
  | _ => none

def AccHitX (X : Ctx width) (t : PanSemStateFiniteExact width σ) (r : ExpHOL width × MlS) : Prop :=
  ∃ w, addrOf r.1 r.2 t = some w ∧ Hit X.memaddrs w

theorem accHitX_of {t : PanSemStateFiniteExact width σ} (ht : InCtx t X) {r : ExpHOL width × MlS} (h : AccHit t r) : AccHitX X t r := by
  obtain ⟨w, hw, hh⟩ := h
  exact ⟨w, hw, ht.2.1 ▸ hh⟩

theorem contR_some {o : Option (ExpHOL width × MlS)} {x : MlS} {r : ExpHOL width × MlS}
    (h : contR o x = some r) : o = some r ∧ keepsR r x = true := by
  unfold contR at h
  split at h
  · split at h
    · cases h; exact ⟨rfl, by assumption⟩
    · cases h
  · cases h

theorem addrOf_setVar {r : ExpHOL width × MlS} {x : MlS} (hk : keepsR r x = true)
    (s : PanSemStateFiniteExact width σ) (v : ValueHOL width) :
    addrOf r.1 r.2 (setVarHOLFinite x v s) = addrOf r.1 r.2 s := by
  obtain ⟨B, i⟩ := r
  simp only [keepsR, Bool.and_eq_true, decide_eq_true_eq] at hk
  obtain ⟨hi, hb⟩ := hk
  have hwi : wordLocal (setVarHOLFinite x v s) i = wordLocal s i := by
    simp only [wordLocal, setVar_lookup_ne (Ne.symm hi)]
  have hbv : baseVal (setVarHOLFinite x v s) B = baseVal s B := by
    unfold baseVal
    split
    · rfl
    · rename_i b
      simp only [decide_eq_true_eq] at hb
      simp only [wordLocal, setVar_lookup_ne (Ne.symm hb)]
    · rfl
  simp only [addrOf, hwi, hbv]

theorem addrOf_locals {r : ExpHOL width × MlS} {s u : PanSemStateFiniteExact width σ} (h : u.locals = s.locals) :
    addrOf r.1 r.2 u = addrOf r.1 r.2 s := by
  obtain ⟨B, i⟩ := r
  unfold addrOf baseVal wordLocal
  rw [h]

theorem tracked_of_completes {t : PanSemStateFiniteExact width σ} {p : ProgHOL width} (hc : Completes t p) :
    InitECandidate.Solver.Spec.Tracked (evaluateHOLFiniteState t p).1 := by
  rcases hc with h | h <;> rw [h] <;> trivial

theorem findG_sound : ∀ (p : ProgHOL width) {r : ExpHOL width × MlS}, findG p = some r →
    ∀ t : PanSemStateFiniteExact width σ, InCtx t X → Completes t p → AccHitX X t r
  | .dec x sh e k, r, h, t, ht, hc => by
      simp only [findG] at h
      have H : InitECandidate.Solver.Spec.Hoare σ X (fun s => s = t) (.dec x sh e k)
          (fun res _ => (res = none ∨ res = some .continue) → AccHitX X t r) := by
        refine InitECandidate.Solver.Spec.hoare_dec fun s hs hst v hv _ => ?_
        subst hst
        intro u hu hu0 _ hres
        rcases orElse_some h with h | h
        · exact accHitX_of hs (findE_sound _ e h hv)
        · obtain ⟨hk, hkr⟩ := contR_some h
          subst hu0
          obtain ⟨w, hw, hh⟩ := findG_sound k hk _ hu hres
          exact ⟨w, by rw [← addrOf_setVar hkr s v]; exact hw, hh⟩
      exact H t ht rfl (tracked_of_completes hc) hc
  | .decCall x sh f args k, r, h, t, ht, hc => by
      simp only [findG] at h
      have H : InitECandidate.Solver.Spec.Hoare σ X (fun s => s = t) (.decCall x sh f args k)
          (fun res _ => (res = none ∨ res = some .continue) → AccHitX X t r) := by
        refine InitECandidate.Solver.Spec.hoare_decCallS (InitECandidate.Solver.Spec.funSpec_true f)
          fun s hs hst vs hvs callee v st _ hst' _ => ?_
        subst hst
        intro u hu hu0 _ hres
        rcases orElse_some h with h | h
        · exact accHitX_of hs (findL_sound _ args h hvs)
        · obtain ⟨hk, hkr⟩ := contR_some h
          subst hu0
          obtain ⟨w, hw, hh⟩ := findG_sound k hk _ hu hres
          refine ⟨w, ?_, hh⟩
          rw [addrOf_setVar hkr] at hw
          rwa [addrOf_locals (r := r) (s := s) (u := { st with locals := s.locals }) rfl] at hw
      exact H t ht rfl (tracked_of_completes hc) hc
  | .seq a k, r, h, t, ht, hc => by
      simp only [findG] at h
      rcases orElse_some h with h | h
      · cases a with
        | storeByte ad vv =>
          simp only [stAcc] at h
          have h1 := seq_completes (noCont_storeByte _ _) hc
          obtain ⟨inst, w, hw, hhit⟩ := storeByte_hit h1
          rcases orElse_some h with h | h
          · exact ⟨w, addrE_sound h inst hw, ht.2.1 ▸ hhit⟩
          · exact accHitX_of ht (findE_sound inst ad h hw)
        | _ => simp [stAcc] at h
      · unfold seqG at h
        split at h
        · rename_i r' hr
          split at h
          · rename_i hcond
            cases h
            simp only [Bool.and_eq_true] at hcond
            obtain ⟨⟨hka, hba⟩, hnc⟩ := hcond
            have h1 := seq_completes (noContB_sound a hnc) hc
            have hev : evaluateHOLFiniteState t (.seq a k) =
                evaluateHOLFiniteState (evaluateHOLFiniteState t a).2 k := by
              rw [evaluateHOLFiniteState_eq_evaluate_def t (.seq _ _)]
              dsimp only
              rw [h1]
            have hc' : Completes (evaluateHOLFiniteState t a).2 k := by
              unfold Completes at hc ⊢; rw [← hev]; exact hc
            obtain ⟨w, hw, hh⟩ := findG_sound k hr _ (inCtx_eval ht a) hc'
            refine ⟨w, ?_, hh⟩
            have hk := keepsB_sound (σ := σ) r.2 a hka t (Or.inl h1)
            have hb := baseKept hba (t := t) (Or.inl h1)
            have hwl : wordLocal (evaluateHOLFiniteState t a).2 r.2 = wordLocal t r.2 := by
              unfold wordLocal; rw [hk]
            unfold addrOf at hw ⊢
            rw [hb, hwl] at hw
            exact hw
          · cases h
        · cases h
  | .skip, r, h, _, _, _ | .break, r, h, _, _, _ | .continue, r, h, _, _, _ | .tick, r, h, _, _, _
  | .annot _ _, r, h, _, _, _ | .assign _ _ _, r, h, _, _, _ | .store _ _, r, h, _, _, _
  | .store32 _ _, r, h, _, _, _ | .storeByte _ _, r, h, _, _, _ | .primitive _ _ _, r, h, _, _, _
  | .extCall _ _ _ _ _, r, h, _, _, _ | .raise _ _, r, h, _, _, _ | .return _, r, h, _, _, _
  | .shMemLoad _ _ _ _, r, h, _, _, _ | .shMemStore _ _ _, r, h, _, _, _ | .ite _ _ _, r, h, _, _, _
  | .while _ _, r, h, _, _, _ | .call _ _ _, r, h, _, _, _ => by simp [findG] at h


/-- A loop whose body's first memory access (found by `findG`) is at `B + i`, keeping `B` and stepping `i` by
`d ∈ [1, addrStepMax]`. -/
def loopOkG (b : ProgHOL width) : Bool :=
  match findG b with
  | some (B, i) => (stepsRB i addrStepMax [] b || stepsB i true b) && baseKeptB B b
  | none => false

theorem loopOkG_sound (hX : DomBounded X) {c : ExpHOL width} {b : ProgHOL width} {B : Nat}
    (h : loopOkG b = true) (hb : Cost σ X b B) :
    Cost σ X (.while c b) (addrF width * (B + 1)) := by
  unfold loopOkG at h
  split at h
  · rename_i Bs i hfind
    simp only [Bool.and_eq_true] at h
    obtain ⟨hst, hkb⟩ := h
    have hsteps : StepsR σ i addrStepMax [] b := by
      rcases Bool.or_eq_true_iff.mp hst with hst | hst
      · exact stepsRB_sound (σ := σ) i addrStepMax [] b hst
      · have hs1 := stepsB_sound (σ := σ) i true b hst
        intro s v hv _ hc
        refine ⟨1, ?_, ?_, ?_⟩
        · have : 1 < 2 ^ width := Nat.one_lt_two_pow (NeZero.ne width)
          simp [Nat.mod_eq_of_lt this]
        · have : 1 < 2 ^ width := Nat.one_lt_two_pow (NeZero.ne width)
          simp [Nat.mod_eq_of_lt this, addrStepMax]
        · exact hs1 s v hv hc
    obtain ⟨L, hL, ⟨lo1, hD1⟩, -, hL35⟩ := hX
    have hLs : L + alignSlack width ≤ 2 ^ width := by unfold addrStepMax at hL; omega
    refine Cost.mono (cost_while_addr (addrOf Bs i) lo1 (L + alignSlack width)
      addrStepMax (by omega) hb (fun _ => rfl) ?_) (Nat.mul_le_mul_right _ (by unfold addrF; omega))
    intro t ht hc
    obtain ⟨w, hw, hhit⟩ := findG_sound b hfind t ht hc
    refine ⟨w, hw, hit_offset hD1 hLs hhit, ?_⟩
    have hw' := hw
    unfold addrOf at hw'
    cases hv : wordLocal t i with
    | none => rw [hv] at hw'; split at hw' <;> simp_all
    | some v =>
        have hv' := wordLocal_some hv
        obtain ⟨d, hd1, hd2, hd⟩ := hsteps t v hv' (factsHold_nil t) hc
        exact ⟨d, hd1, hd2, addrOf_step hw hv' hd (baseKept hkb hc)⟩
  · cases h

end InitECandidate.Solver.SourceCost
