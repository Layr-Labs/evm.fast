import InitECandidate.Solver.Bnm.HitDiv
import InitECandidate.Solver.Pair.Izb

/-!
# Fast `fq_poly_submul` and `fq12_inv` via stride-32 memory-domain hit bound

In `fq_poly_submul(a, b, q, s, db)`, each completed iteration of `submulLoop` evaluates
`.dec (nm "bi") sh4 (.load sh4 (slotE (lv (nm "b")) (lv (nm "i"))))`, which performs a 4-word
load at `b + i * 32` (`Spec.Fq12.ev_load4_inv`). By `Bnm.cost_while_hit_div` with stride `32`,
the loop executes at most `(2^35 + 8) / 32 + 2 = 1,073,741,826` iterations instead of `2^64 + 1`.
This drops `fq_poly_submul` from `1.476 × 10^20` to `5.369 × 10^9` (`27.5 billion×`) and
`fq12_inv` (`Spec.Fq12.calleeCost_fq12_inv2`) from `5.83 × 10^22` to `2.23 × 10^12`
(`26 billion×`).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Pair
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type}

private theorem ev_load4_addr {s : PanSemStateFiniteExact 64 σ} {e : ExpHOL 64} {v : ValueHOL 64}
    (h : ev s (.load Spec.Fq12.sh4 e) = some v) :
    ∃ a : BitVec 64, ev s e = some (.val (.word a)) ∧ Hit s.memaddrs a := by
  have h1 := h
  simp only [ev, evalHOLExact] at h1
  split at h1
  · split at h1
    · rename_i a ha
      have ha' : ev s e = some (.val (.word a)) := ha
      obtain ⟨-, hdom⟩ := Spec.Fq12.ev_load4_inv ha' h
      exact ⟨a, ha', Or.inl hdom.1⟩
    · simp at h1
  · simp at h1

private theorem ev_mul32_inv {s : PanSemStateFiniteExact 64 σ} {i : MlS} {w : BitVec 64}
    (h : ev s (.panop .mul [lv i, cw 32]) = some (.val (.word w))) :
    ∃ I : BitVec 64, s.locals.lookup i = some (.val (.word I)) ∧ w = I * BitVec.ofNat 64 32 := by
  simp only [ev, evalHOLExact, evalListHOLExact, ev_lv, ev_cw] at h
  cases hi : s.locals.lookup i with
  | none => simp [hi] at h
  | some u =>
    cases u with
    | val wl =>
      cases wl with
      | word I =>
        simp only [hi, valueIsWord, List.all_cons, List.all_nil, Bool.and_self, ↓reduceIte,
          List.map_cons, List.map_nil, valueWord, panOpHOL, Option.map_some, Option.some.injEq,
          ValueHOL.val.injEq, HolWordLab.word.injEq] at h
        exact ⟨I, rfl, h.symm⟩
    | rStruct _ => simp [hi, valueIsWord] at h
    | nStruct _ _ => simp [hi, valueIsWord] at h

private theorem submul_hits : Bnm.HitsAt (σ := σ) (nm "b") (nm "i") 32 Spec.Fq12.submulBody1 := by
  intro t ht hc
  have htr : Tracked (evaluateHOLFiniteState t Spec.Fq12.submulBody1).1 := by
    rcases hc with h | h <;> rw [h] <;> trivial
  have hdec : Hoare σ guestCtx (fun s => s = t) Spec.Fq12.submulBody1
      (fun _ _ => ∃ R I : BitVec 64, t.locals.lookup (nm "b") = some (.val (.word R)) ∧
        t.locals.lookup (nm "i") = some (.val (.word I)) ∧
        Hit guestCtx.memaddrs (R + I * BitVec.ofNat 64 32)) := by
    unfold Spec.Fq12.submulBody1
    refine hoare_dec fun s hs hst v hv => ?_
    obtain ⟨a, ha, hhit⟩ := ev_load4_addr hv
    obtain ⟨R, M, hR, hM, he⟩ := InitECandidate.Solver.Spec.Inv.ev_add2_inv ha
    simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at he
    subst he
    obtain ⟨I, hI, hMeq⟩ := ev_mul32_inv hM
    subst hMeq
    have hR' : t.locals.lookup (nm "b") = some (.val (.word R)) := hst ▸ hR
    have hI' : t.locals.lookup (nm "i") = some (.val (.word I)) := hst ▸ hI
    have hhit' : Hit guestCtx.memaddrs (R + I * BitVec.ofNat 64 32) := by
      rw [← hs.2.1]; exact hhit
    exact fun _ _ _ _ _ => ⟨R, I, hR', hI', hhit'⟩
  exact hdec t ht rfl htr

private theorem submulBody1_cost : Cost σ guestCtx Spec.Fq12.submulBody1 7 :=
  InitECandidate.Solver.Tight.cost_guest_costAT (by decide_cbv)

abbrev submulPriceFast : Nat := ((2 ^ 35 + 8) / 32 + 2) * (7 + 1) + 0

theorem submul_cost_fast : CalleeCost σ guestCtx (nm "fq_poly_submul") submulPriceFast := by
  intro vs actual callee rs lookup
  obtain ⟨ps, hc⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, Spec.Fq12.code_fq_poly_submul] at hc
  have : actual = Spec.Fq12.submulBody := (congrArg (fun entry => entry.2.1) (Option.some.inj hc)).symm
  rw [this]
  unfold Spec.Fq12.submulBody Spec.Fq12.submulLoop
  exact cost_dec (cost_seq (Bnm.cost_while_hit_div (by decide) (by decide) submulBody1_cost
    submul_hits (by decide) (by decide)) (cost_return _))

abbrev invPriceFast : Nat := Spec.Fq12.fq12InvB2 0 2 16388 16388 595 1589279 2
  submulPriceFast 0 0

theorem inv_cost_fast : CalleeCost σ guestCtx (nm "fq12_inv") invPriceFast :=
  Spec.Fq12.calleeCost_fq12_inv2 guestCtx_code (tbC_sound _ _ (by decide_cbv)) (tbC_sound _ _ (by decide_cbv))
    (Spec.Fq12.argLe_mono (Copy.memzero_small guestCtx_code) (by decide))
    (Spec.Fq12.argLe_mono (Copy.memcpy_small guestCtx_code) (by decide))
    (Spec.Fq12.argLe_mono (KeyF.tCL_sound KeyF.cF_ok (nm "fq_poly_deg") 1 16 595 (by decide_cbv)) (by decide))
    (tbC_sound _ _ (by decide_cbv))
    (tbC_sound _ _ (by decide_cbv)) submul_cost_fast (tbC_sound _ _ (by decide_cbv))
    (tbC_sound _ _ (by decide_cbv)) (Shards.finalState_sound_guest (σ := σ)).2.1
    (by decide_cbv) (by decide_cbv) (by decide_cbv)

#print axioms submul_cost_fast
#print axioms inv_cost_fast
#eval invPriceFast

end InitECandidate.Solver.Pair
