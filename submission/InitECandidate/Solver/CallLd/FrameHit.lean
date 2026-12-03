import InitECandidate.Solver.Ssz.Mk
import InitECandidate.Solver.MemSafe.Aw.Frame

/-!
# A returning SSZ container root hit its output

`frameBody en k ss` (`htr_withdrawal`, `htr_deposit`, `htr_wdreq`, `htr_cons`, `htr_bdep`, `htr_bexit`) ends with
`merkleize(ch, k, k, out); heap_release(mark); return 0`, and never assigns `out`; a returning `merkleize` hit its
output (`Ssz.mk_spec`), so a returning call of any of them hit `out` (`frame_spec`).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000

namespace InitECandidate.Solver.CallLd.FrameHit
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Helpers InitECandidate.Solver.MemSafe.Aw
open InitECandidate.Solver.Ssz (LO QO q_call q_seq q_decCall q_ret_hit)

variable {σ : Type} {O : BitVec 64}

theorem q_steps (en : MlS) {r : ProgHOL 64} (hr : Hoare σ guestCtx (LO O) r (QO O)) :
    ∀ ss : List Stp, Hoare σ guestCtx (LO O) (stepsProg en ss r) (QO O)
  | [] => hr
  | st :: ss => by
      show Hoare σ guestCtx (LO O) (.seq (stepProg en st) (stepsProg en ss r)) (QO O)
      refine q_seq ?_ (q_steps en hr ss)
      unfold stepProg
      split_ifs <;> exact q_call

theorem q_merk (k : Nat) :
    Hoare σ guestCtx (LO O) (.seq (callD (nm "merkleize") [lv chN, cw k, cw k, lv outN])
      (.seq (callD (nm "heap_release") [lv markN]) (.return (cw 0)))) (QO O) := by
  refine hoare_seq (R := fun r t => r = none ∧ LO O t ∧ Hit guestCtx.memaddrs O) ?_
    (fun _ _ _ hr _ h => absurd h.1 hr) (hoare_pre ?_ fun _ _ h => h.2)
  · refine hoare_callD Ssz.mk_spec fun s _ hs vs hvs _ w _ hR _ => ⟨rfl, hs, ?_⟩
    obtain ⟨v1, vs1, rfl, -, h1⟩ := Spec.evs_cons_inv hvs
    obtain ⟨v2, vs2, rfl, -, h2⟩ := Spec.evs_cons_inv h1
    obtain ⟨v3, vs3, rfl, -, h3⟩ := Spec.evs_cons_inv h2
    obtain ⟨v4, vs4, rfl, h4, -⟩ := Spec.evs_cons_inv h3
    have e4 : ev s (lv outN) = some (.val (.word O)) := hs
    rw [e4] at h4
    cases h4
    exact hR w rfl O rfl
  · refine hoare_seq (R := fun r t => r = none ∧ LO O t ∧ Hit guestCtx.memaddrs O) ?_
      (fun _ _ _ hr _ h => absurd h.1 hr) (hoare_pre q_ret_hit fun _ _ h => h.2)
    exact hoare_callD (funSpec_true _) fun _ _ h _ _ _ _ _ _ _ => ⟨rfl, h⟩

theorem q_frame (en : MlS) (k : Nat) (ss : List Stp) :
    Hoare σ guestCtx (LO O) (frameBody en k ss) (QO O) :=
  q_decCall (by decide) (q_decCall (by decide) (q_steps en (q_merk k) ss))

/-- **A returning `frameBody` function hit its output address.** -/
theorem frame_spec {f en : MlS} {k : Nat} {ss : List Stp}
    (hc : guestCode f = some ([(en, .one), (outN, .one)], frameBody en k ss, .one)) (hen : en ≠ outN) :
    FunSpec σ guestCtx f (fun vs _ r _ => ∀ w, r = .returned w →
      ∀ O : BitVec 64, vs[1]? = some (.val (.word O)) → Hit guestCtx.memaddrs O) := by
  intro vs body callee rs hl s hs hloc r hr w hw O hO
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, rfl, -, -, -, hb⟩ := lookupCode_two hc hen hl
  simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hO
  subst hO
  have hL : LO O s := by unfold LO; rw [hloc]; exact hb
  have := q_frame (σ := σ) en k ss s hs hL (by rw [hr, hw]; trivial)
  rw [hr, hw] at this
  exact this.2.1 w rfl

end InitECandidate.Solver.CallLd.FrameHit

#print axioms InitECandidate.Solver.CallLd.FrameHit.frame_spec
