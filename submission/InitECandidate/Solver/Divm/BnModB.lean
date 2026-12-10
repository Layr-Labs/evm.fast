import InitECandidate.Solver.Divm.BnBFast
import InitECandidate.Solver.MemSafe.Bn2.Mod
import InitECandidate.Solver.Walk.HFind
import InitECandidate.Solver.Improvements.FourthConditionalCallCost
import InitECandidate.Solver.Improvements.BoundedCountdown

/-!
# `bn_mod(u, m, v, n, …)` with `m ≤ 512`

`mm = digits_len(u, m) ≤ m`; if `mm < n` the remainder is copied (`memcpy`, `memzero`) and the function returns,
otherwise `n ≤ mm ≤ 512` and `bn_divmnu(q, r, u, mm, v, n, un, vn)` costs `Divm.bnbExact` (`BnB.bnb_callee`).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Divm
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe.Helpers

variable {σ : Type}

theorem ret_ne_none (s : PanSemStateFiniteExact 64 σ) (e : ExpHOL 64) :
    (evaluateHOLFiniteState s (.return e)).1 ≠ none := by
  rw [evaluateHOLFiniteState_eq_evaluate_def]
  dsimp only
  split
  · simp
  · split <;> simp

theorem seq_none_right {s : PanSemStateFiniteExact 64 σ} {a k : ProgHOL 64}
    (h : (evaluateHOLFiniteState s (.seq a k)).1 = none) :
    (evaluateHOLFiniteState (evaluateHOLFiniteState s a).2 k).1 = none := by
  revert h
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq a k)]
  dsimp only
  cases h1 : (evaluateHOLFiniteState s a).1 with
  | none => intro h; exact h
  | some r => intro h; simp [h1] at h

/-- `bn_mod`'s precondition: word `u`, `m ≤ 512`. -/
def PreBm (vs : List (ValueHOL 64)) (_ : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ U M : BitVec 64, vs[0]? = some (.val (.word U)) ∧ vs[1]? = some (.val (.word M)) ∧ M.toNat ≤ 512

def Ent (s : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ U M : BitVec 64, s.locals.lookup (nm "u") = some (.val (.word U)) ∧
    s.locals.lookup (nm "m") = some (.val (.word M)) ∧ M.toNat ≤ 512

def Aft (s : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ MM N : BitVec 64, s.locals.lookup (nm "mm") = some (.val (.word MM)) ∧
    s.locals.lookup (nm "n") = some (.val (.word N)) ∧ N.toNat ≤ MM.toNat ∧ MM.toNat ≤ 512

/-- `digits_len(p, n)` with `n ≤ 512`: runs at most `512` iterations. -/
def PreDl512 (vs : List (ValueHOL 64)) (_ : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ M : BitVec 64, vs[1]? = some (.val (.word M)) ∧ M.toNat ≤ 512

theorem dl_callee_512 : Inv.CalleeCostP σ guestCtx (nm "digits_len") PreDl512 512 := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, rfl, -, -, -, hB⟩ :=
    lookupCode_two InitECandidate.Solver.MemSafe.Helpers.code_digits_len (by decide) hl
  refine Inv.CostP.mono (P := fun s => wordOf s (nm "n") ≤ 512)
    (Inv.costP_seq (R := fun _ => True)
      (BoundedCountdown.loop_cost (cap := 512) (nonzero_lower_zero _)
        (stepsB_sound _ false _ (by decide_cbv))
        (Cost.mono (B' := 0) (cost_seq (cost_ite (cost_return _) cost_skip) (cost_assign _ _ _)) (by decide)))
      (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))) (by decide) |>.pre ?_
  rintro s _ ⟨hloc, M, hM, hM5⟩
  simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hM
  subst hM
  simp only [wordOf, hloc, hB]
  exact hM5

abbrev dlP : Nat := 512
abbrev cpP : Nat := 137438953508
abbrev bmPrice : Nat := 1 + dlP + (max ((1 + cpP + 0) + ((1 + cpP + 0) + 0)) 0 + ((1 + bnbExactFast + 0) + 0))

theorem bm_costP : Inv.CostP σ guestCtx Ent InitECandidate.Solver.MemSafe.Bn2.modBody bmPrice := by
  unfold InitECandidate.Solver.MemSafe.Bn2.modBody
  refine FourthConditionalCallCost.costP_decCall (Pre := PreDl512)
    dl_callee_512
    (fun s _ ⟨U, M, hu, hm, hM⟩ vs hvs _ => by
      obtain ⟨a0, r0, rfl, -, h1⟩ := evs_cons_inv hvs
      obtain ⟨a1, r1, rfl, e1, -⟩ := evs_cons_inv h1
      rw [ev_lv, hm] at e1; cases e1
      exact ⟨M, rfl, hM⟩)
    (funSpec_digits_len guestCtx_code) ?_
  rintro s _ ⟨U, M, hu, hm, hM⟩ vs hvs callee v st hR _ _
  obtain ⟨w, rfl, hw⟩ := B16.dl_ret hvs (by rw [ev_lv]; exact hu) (by rw [ev_lv]; exact hm) hR
  set t0 := setVarHOLFinite (nm "mm") (.val (.word w)) { st with locals := s.locals }
  have hmm0 : t0.locals.lookup (nm "mm") = some (.val (.word w)) := lk_set_self _ _ _
  refine Inv.CostP.pre (P := fun t => t.locals.lookup (nm "mm") = some (.val (.word w))) ?_ (fun t _ ht => ht ▸ hmm0)
  refine Inv.costP_seq (R := Aft) ?_ ?_ ?_
  · refine Inv.costP_ite ?_ (Inv.costP_of_cost cost_skip)
    · refine Inv.costP_of_cost (cost_seq (cost_call (Bh := 0)
        (calleeCost_of_tbl (InitECandidate.Solver.Walk.tblH_sound (σ := σ)) (by decide_cbv)) (by intro _ _ _ _ h; cases h))
        (cost_seq (cost_call (Bh := 0)
        (calleeCost_of_tbl (InitECandidate.Solver.Walk.tblH_sound (σ := σ)) (by decide_cbv)) (by intro _ _ _ _ h; cases h))
        (cost_return _)))
  · intro t _ hmm _ hn
    revert hn
    rw [evaluateHOLFiniteState_eq_evaluate_def t (.ite _ _ _)]
    dsimp only
    split
    · rename_i cv hcv
      split
      · rename_i h0
        subst h0
        intro hn
        rw [evaluateHOLFiniteState_skip] at hn ⊢
        obtain ⟨x, y, hx, hy, hf⟩ := InitECandidate.Solver.Spec.cmp_false hcv
        have hx' : ev t (lv (nm "mm")) = some (.val (.word w)) := by rw [ev_lv]; exact hmm
        rw [hx'] at hx; cases hx
        have hy' := hy
        rw [ev_lv] at hy'
        exact ⟨w, y, hmm, hy', InitECandidate.Solver.Spec.lower_false hf, by omega⟩
      · intro hn
        exfalso
        have h2 := seq_none_right hn
        have h3 := seq_none_right h2
        exact ret_ne_none _ _ h3
    · intro hn; simp at hn
  · refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))
    refine Inv.costP_callD bnb_callee_fast ?_
    rintro t _ ⟨MM, N, hmm, hn, hNM, hMM⟩ vs hvs callee
    have hm' : ev t (lv (nm "mm")) = some (.val (.word MM)) := by rw [ev_lv]; exact hmm
    have hn' : ev t (lv (nm "n")) = some (.val (.word N)) := by rw [ev_lv]; exact hn
    obtain ⟨a0, r0, h0, -, h1⟩ := evs_cons_inv hvs
    obtain ⟨a1, r1, rfl, -, h2⟩ := evs_cons_inv h1
    obtain ⟨a2, r2, rfl, -, h3⟩ := evs_cons_inv h2
    obtain ⟨a3, r3, rfl, e3, h4⟩ := evs_cons_inv h3
    obtain ⟨a4, r4, rfl, -, h5⟩ := evs_cons_inv h4
    obtain ⟨a5, r5, rfl, e5, h6⟩ := evs_cons_inv h5
    rw [hm'] at e3; rw [hn'] at e5
    cases e3; cases e5
    subst h0
    exact ⟨MM, N, rfl, rfl, hNM, hMM⟩

theorem bm_callee : Inv.CalleeCostP σ guestCtx (nm "bn_mod") PreBm bmPrice := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, hlen, hbind⟩ := InitECandidate.Solver.MemSafe.lookupCode_gen
    InitECandidate.Solver.MemSafe.Bn2.code_bn_mod hl
  refine Inv.CostP.pre bm_costP ?_
  rintro s _ ⟨hloc, U, M, hU, hM, hM5⟩
  have h8 : vs.length = 8 := by rw [← hlen]; rfl
  have hu := (hbind 0 (by decide) (by omega)).1
  have hm := (hbind 1 (by decide) (by omega)).1
  rw [List.getElem?_eq_getElem (by omega)] at hU hM
  simp only [Option.some.injEq] at hU hM
  exact ⟨U, M, by rw [hloc, ← hU]; exact hu, by rw [hloc, ← hM]; exact hm, hM5⟩

#eval bmPrice
#print axioms bm_callee

end InitECandidate.Solver.Divm
