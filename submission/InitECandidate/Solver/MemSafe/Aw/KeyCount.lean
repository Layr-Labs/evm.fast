import InitECandidate.Solver.MemSafe.Aw.Sk

/-! Both key extractors return the count read from the original table header.
The copy loop and sorting call preserve the saved local, even when writing memory. -/
set_option autoImplicit false
set_option maxHeartbeats 1000000
namespace InitECandidate.Solver.MemSafe.Aw
open Flapjack Flapjack.PanSemStateFiniteExact
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Helpers

variable {σ : Type}

def CountResult (s : State σ) (T : BitVec 64) (v : ValueHOL 64) : Prop :=
  ∃ out, v = .rStruct [out, .val (.word (rd s.memory (T + BitVec.ofNat 64 24)))]

private theorem loop_keeps_count (n : ValueHOL 64) :
    Hoare σ guestCtx (fun u => u.locals.lookup nN = some n)
      (.while (.cmp .less (lv iN) (lv nN)) hkLoop)
      (fun r u => r = none ∧ u.locals.lookup nN = some n) := by
  refine hoare_while (fun _ h => h) ?_ (fun _ _ h _ => ⟨rfl, h⟩)
  unfold hkLoop
  refine hoare_dec fun s _ ⟨hn, _⟩ v _ _ => ?_
  refine hoare_seq (R := fun r u => r = none ∧ u.locals.lookup nN = some n)
    (hoare_callD (funSpec_true _) ?_) (fun _ _ _ h _ hx => absurd hx.1 h) ?_
  · intro t _ ht _ _ _ _ _ _ _
    subst t
    exact ⟨rfl, (lookup_update_ne _ _ (by decide)).trans hn⟩
  · refine hoare_assign fun t _ ⟨_, ht⟩ _ _ _ => ?_
    exact ⟨fun _ => (lookup_resVarEq_ne _ _ (by decide)).trans
      ((lookup_update_ne _ _ (by decide)).trans ht),
      (fun h => by cases h), (fun h => by cases h), (fun _ h => by cases h)⟩

theorem htab_count_result :
    FunSpec σ guestCtx (nm "htab_keys") (fun vs s r _ =>
      ∀ T v, vs = [.val (.word T)] → r = .returned v → CountResult s T v) := by
  intro vs body callee shape hl s hs hloc r hr T v hargs hv
  subst r
  rw [guestCtx_code] at hl
  obtain ⟨rfl, _, A, hvs, _, ha⟩ := lookupCode_one code_htab_keys hl
  rw [hargs] at hvs
  cases hvs
  have h : Hoare σ guestCtx (fun t => t = s) hkBody
      (fun r' _ => ∀ w, r' = some (.returned w) → CountResult s T w) := by
    unfold hkBody
    refine hoare_dec fun t _ ht stride _ _ => ?_
    subst t
    refine hoare_dec fun u _ hu n hn _ => ?_
    subst u
    have ht : ev (setVarHOLFinite hkStrideN stride s) (lv tN) = some (.val (.word T)) :=
      ev_lw ((lookup_update_ne _ _ (by decide)).trans (by rw [hloc]; exact ha))
    unfold ldo at hn
    obtain ⟨addr, he, _, rfl⟩ := ev_load_one hn
    rw [ev_add2 ht (ev_cw _ 24)] at he
    cases he
    let count : ValueHOL 64 := .val (.word (rd s.memory (T + BitVec.ofNat 64 24)))
    refine hoare_decCallS (funSpec_true _) ?_
    intro t _ ht _ _ _ out st _ _ _
    subst t
    refine hoare_dec fun t _ ht k _ _ => ?_
    subst t
    refine hoare_dec fun t _ ht o _ _ => ?_
    subst t
    refine hoare_dec fun t _ ht i _ _ => ?_
    subst t
    refine hoare_seq (R := fun r u => r = none ∧ u.locals.lookup nN = some count)
      (hoare_pre (loop_keeps_count count) ?_) (fun _ _ _ h _ hx => absurd hx.1 h) ?_
    · intro t _ ht
      subst t
      simp only [setVarHOLFinite]
      rw [lookup_update_ne _ _ (by decide), lookup_update_ne _ _ (by decide),
        lookup_update_ne _ _ (by decide), lookup_update_ne _ _ (by decide), lookup_update_self]
      unfold count rd
      cases h : s.memory (T + BitVec.ofNat 64 24)
      rfl
    · refine hoare_return fun t _ ⟨_, hn⟩ w hw _ hret => ?_
      cases hret
      obtain ⟨vs', hvs', rfl⟩ : ∃ vs', evs t [lv outN, lv nN] = some vs' ∧ w = .rStruct vs' := by
        simp only [ev, evalHOLExact] at hw
        obtain ⟨vs', hvs', heq⟩ := Option.map_eq_some_iff.mp hw
        exact ⟨vs', hvs', heq.symm⟩
      obtain ⟨vo, rest, rfl, _, hrest⟩ := evs_cons_inv hvs'
      have he : ev t (lv nN) = some count := hn
      rw [evs_cons he evs_nil] at hrest
      cases hrest
      exact ⟨vo, rfl⟩
  exact h s hs rfl (by rw [hr]; trivial) v hr

theorem sorted_count_result :
    FunSpec σ guestCtx (nm "sorted_keys32") (fun vs s r _ =>
      ∀ T tmp v, vs = [.val (.word T), tmp] → r = .returned v → CountResult s T v) := by
  intro vs body callee shape hl s hs hloc r hr T tmp v hargs hv
  subst r
  rw [guestCtx_code] at hl
  obtain ⟨rfl, _, A, B, hvs, _, _, ha, _⟩ := lookupCode_two code_sorted_keys32 (by decide) hl
  rw [hargs] at hvs
  cases hvs
  have h : Hoare σ guestCtx (fun t => t = s) skBody
      (fun r' _ => ∀ w, r' = some (.returned w) → CountResult s T w) := by
    unfold skBody
    refine hoare_decCallS htab_count_result ?_
    intro t _ ht vs' hv' _ keys _ hk _ _
    subst t
    have he : ev s (lv tN) = some (.val (.word T)) := ev_lw (by rw [hloc]; exact ha)
    rw [evs_cons he evs_nil] at hv'
    cases hv'
    refine hoare_seq (R := fun r u => r = none ∧ u.locals.lookup kN = some keys)
      (hoare_callD (funSpec_true _) ?_) (fun _ _ _ h _ hx => absurd hx.1 h) ?_
    · intro t _ ht _ _ _ _ _ _ _
      subst t
      exact ⟨rfl, lookup_update_self _ _ _⟩
    · refine hoare_return fun t _ ⟨_, ht⟩ w hw _ hret => ?_
      cases hret
      have he' : ev t (lv kN) = some keys := ht
      rw [he'] at hw
      cases hw
      exact hk T keys rfl rfl
  exact h s hs rfl (by rw [hr]; trivial) v hr

#print axioms htab_count_result
#print axioms sorted_count_result
end InitECandidate.Solver.MemSafe.Aw
