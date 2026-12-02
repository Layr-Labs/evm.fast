import InitECandidate.Solver.Tight.Analyzer
import InitECandidate.Solver.Bnm.Rule
import InitECandidate.Solver.Pair.Fq12Inv
import InitECandidate.Solver.Pair.PcCost
import InitECandidate.Solver.Spec.CostInv

/-!
# `is_zero_bytes` and `fq_poly_deg` bounded by the memory domain

`is_zero_bytes(p, n)`: a completed iteration of `while i <+ n { if (ld8 (p + i)) != 0 { return 0 } i = i + 1 }`
evaluated the byte load at `p + i` (`ev_loadByte_hit`), so the loop is bounded by `2^35 + 9` iterations
(`Bnm.cost_while_hit`, stride `1`) instead of `2^64 + 1`. `fq_poly_deg` then costs `(2^64 + 1)` times its body
with the new `is_zero_bytes` price, and `fq12_inv` (`Spec.Fq12.calleeCost_fq12_inv2`) follows.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Pair
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type}

def izbIt : ProgHOL 64 :=
  .seq (.ite (.cmp .notEqual (.loadByte (.op .add [lv (nm "p"), lv (nm "i")])) (cw 0)) (.return (cw 0)) .skip)
    (.assign .local (nm "i") (.op .add [lv (nm "i"), cw 1]))

theorem izbLoop_eq : Spec.Fq12.izbLoop = .while (.cmp .lower (lv (nm "i")) (lv (nm "n"))) izbIt := rfl

theorem izb_hits : Bnm.HitsAt (σ := σ) (nm "p") (nm "i") 1 izbIt := by
  intro t ht hc
  have H : Hoare σ guestCtx (fun s => s = t) izbIt (fun r _ => r = none ∨ r = some .continue →
      ∃ R I : BitVec 64, t.locals.lookup (nm "p") = some (.val (.word R)) ∧
        t.locals.lookup (nm "i") = some (.val (.word I)) ∧ Hit guestCtx.memaddrs (R + I * BitVec.ofNat 64 1)) := by
    let F : Prop := ∃ R I : BitVec 64, t.locals.lookup (nm "p") = some (.val (.word R)) ∧
        t.locals.lookup (nm "i") = some (.val (.word I)) ∧ Hit guestCtx.memaddrs (R + I * BitVec.ofNat 64 1)
    have hF : ∀ s : PanSemStateFiniteExact 64 σ, InCtx s guestCtx → s = t → ∀ v,
        ev s (.cmp .notEqual (.loadByte (.op .add [lv (nm "p"), lv (nm "i")])) (cw 0)) = some v → F := by
      intro s hs hst v hv
      subst hst
      obtain ⟨x, y, hx, -, -⟩ := ev_cmp_inv hv
      obtain ⟨w, hw, hhit⟩ := ev_loadByte_hit hx
      obtain ⟨R, I, hR, hI, he⟩ := InitECandidate.Solver.Spec.Inv.ev_add2_inv hw
      simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at he
      subst he
      refine ⟨R, I, hR, hI, ?_⟩
      rw [show I * BitVec.ofNat 64 1 = I by simp, ← hs.2.1]
      exact hhit
    refine hoare_seq (R := fun r _ => (r = none → F) ∧ r ≠ some .continue) ?_ (fun r _ _ hr _ h h' => by
        rcases h' with h' | h'
        · exact absurd h' hr
        · exact absurd h' h.2) ?_
    · refine hoare_ite ?_ ?_
      · exact hoare_return fun s hs ⟨hst, w, hw, _⟩ _ _ => ⟨fun h => (by cases h), fun h => (by cases h)⟩
      · exact hoare_skip fun s hs ⟨hst, hw⟩ => ⟨fun _ => hF s hs hst _ hw, fun h => (by cases h)⟩
    · refine hoare_assign fun s _ hF' _ _ _ _ => hF'.1 rfl
  have htr : Tracked (evaluateHOLFiniteState t izbIt).1 := by rcases hc with h | h <;> rw [h] <;> trivial
  exact H t ht rfl htr hc

theorem izbIt_cost : Cost σ guestCtx izbIt 0 := InitECandidate.Solver.Tight.cost_guest_costAT (by decide_cbv)

abbrev izbPrice : Nat := (2 ^ 35 + 9) * (0 + 1) + 0

theorem izb_cost : CalleeCost σ guestCtx (nm "is_zero_bytes") izbPrice := by
  intro vs actual callee rs lookup
  obtain ⟨ps, hc⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, Spec.Fq12.code_is_zero_bytes] at hc
  have : actual = Spec.Fq12.izbBody := (congrArg (fun entry => entry.2.1) (Option.some.inj hc)).symm
  rw [this]
  unfold Spec.Fq12.izbBody
  rw [izbLoop_eq]
  exact cost_dec (cost_seq (Bnm.cost_while_hit (by decide) (by decide) izbIt_cost izb_hits
    (by decide) (by decide)) (cost_return _))

def degIt : ProgHOL 64 :=
  .seq (.assign .local (nm "i") (.op .sub [lv (nm "i"), cw 1]))
    (.decCall (nm "z") .one (nm "is_zero_bytes") [Spec.Fq12.slotE (lv (nm "a")) (lv (nm "i")), cw 32]
      (.ite (.cmp .equal (lv (nm "z")) (cw 0)) (.return (lv (nm "i"))) .skip))

theorem degLoop_eq : Spec.Fq12.degLoop = .while (.cmp .lower (cw 0) (lv (nm "i"))) degIt := rfl

abbrev degPrice : Nat := (2 ^ 64 + 1) * ((0 + (1 + izbPrice + max 0 0)) + 1) + 0

theorem deg_cost : CalleeCost σ guestCtx (nm "fq_poly_deg") degPrice := by
  intro vs actual callee rs lookup
  obtain ⟨ps, hc⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, Spec.Fq12.code_fq_poly_deg] at hc
  have : actual = Spec.Fq12.degBody := (congrArg (fun entry => entry.2.1) (Option.some.inj hc)).symm
  rw [this]
  unfold Spec.Fq12.degBody
  rw [degLoop_eq]
  have hb : Cost σ guestCtx degIt (0 + (1 + izbPrice + max 0 0)) :=
    cost_seq (cost_assign _ _ _) (cost_decCall izb_cost (cost_ite (cost_return _) cost_skip))
  exact cost_dec (cost_seq (cost_while_dec (nonzero_lower_zero _) hb
    (stepsB_sound _ false degIt (by decide))) (cost_return _))

#print axioms deg_cost

/-- `memzero` / `memcpy` with their literal lengths (`416`, `384`; `Copy.memzero_small` / `Copy.memcpy_small`) and
`fq_poly_deg(·, 13)` from the `costF` table (`n ≤ 16`: `595`). -/
abbrev invPrice : Nat := Spec.Fq12.fq12InvB2 0 2 16388 16388 595 1589279 2
  147573952589676412936 0 0

theorem inv_cost : CalleeCost σ guestCtx (nm "fq12_inv") invPrice :=
  Spec.Fq12.calleeCost_fq12_inv2 guestCtx_code (tbC_sound _ _ (by decide_cbv)) (tbC_sound _ _ (by decide_cbv))
    (Spec.Fq12.argLe_mono (Copy.memzero_small guestCtx_code) (by decide))
    (Spec.Fq12.argLe_mono (Copy.memcpy_small guestCtx_code) (by decide))
    (Spec.Fq12.argLe_mono (KeyF.tCL_sound KeyF.cF_ok (nm "fq_poly_deg") 1 16 595 (by decide_cbv)) (by decide))
    (tbC_sound _ _ (by decide_cbv))
    (tbC_sound _ _ (by decide_cbv)) (tbC_sound _ _ (by decide_cbv)) (tbC_sound _ _ (by decide_cbv))
    (tbC_sound _ _ (by decide_cbv)) (Shards.finalState_sound_guest (σ := σ)).2.1
    (by decide_cbv) (by decide_cbv) (by decide_cbv)

#print axioms inv_cost
#eval invPrice

end InitECandidate.Solver.Pair
