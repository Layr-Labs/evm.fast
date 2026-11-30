import InitECandidate.Solver.Pair.Pow
import InitECandidate.Solver.Pair.Izb
import InitECandidate.Solver.Pair.RuleD

/-!
# `bn254_pairing_check` with the bounded final-exponentiation power

As `Pair.PcCost`, but the call `fq12_pow_words(res, anum, bn_expw, 44)` is priced by `Pair.pow_costP` (its word count
is the literal `44`) instead of the accepted table entry.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Pair
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

section
variable {σ : Type}

theorem evs4' {s : PanSemStateFiniteExact 64 σ} {a b c d : ExpHOL 64} {vs : List (ValueHOL 64)}
    (h : evs s [a, b, c, d] = some vs) : ∃ x y z w, vs = [x, y, z, w] ∧ ev s d = some w := by
  obtain ⟨x, vs1, rfl, -, h1⟩ := Spec.evs_cons_inv h
  obtain ⟨y, vs2, rfl, -, h2⟩ := Spec.evs_cons_inv h1
  obtain ⟨z, vs3, rfl, -, h3⟩ := Spec.evs_cons_inv h2
  obtain ⟨w, vs4, rfl, hw, h4⟩ := Spec.evs_cons_inv h3
  have : vs4 = [] := by simpa [evs_nil] using h4.symm
  subst this
  exact ⟨x, y, z, w, rfl, hw⟩

theorem powCall : Cost σ guestCtx (fstS pcS52) (1 + powPrice + 0) := by
  apply Inv.cost_of_costP_true
  refine Inv.costP_callD pow_costP ?_
  intro s _ _ vs hvs _
  obtain ⟨x, y, z, w, rfl, hw⟩ := evs4' hvs
  rw [ev_cw] at hw
  cases hw
  exact ⟨x, y, z, _, rfl, by decide⟩

abbrev c472 : Nat := max ((1 + invPrice + 0) + (3467987885857395716842 +
  ((1 + powPrice + 0) + (73786976294838206469 + (0 + 73786976294838206469))))) 0 + 1

theorem cost472 : Cost σ guestCtx pcS47 c472 := by
  have h53 := seqF (σ := σ) (p := pcS53) rfl l53 cost54
  have h52 : Cost σ guestCtx pcS52 ((1 + powPrice + 0) + (73786976294838206469 + (0 + 73786976294838206469))) := by
    rw [show pcS52 = .seq (fstS pcS52) pcS53 from rfl]
    exact cost_seq powCall h53
  have h51 := seqF (p := pcS51) rfl l51 h52
  have h50 : Cost σ guestCtx pcS50 ((1 + invPrice + 0) + (3467987885857395716842 + (1 + powPrice + 0 + (73786976294838206469 + (0 + 73786976294838206469))))) := by
    rw [show pcS50 = .seq (fstS pcS50) pcS51 from rfl]
    exact cost_seq (cost_call (Bh := 0) inv_cost (by intro _ _ _ _ h; cases h)) h51
  have h49 := iteE (σ := σ) (p := pcS49) ⟨_, rfl⟩
    (fun _ => cost_ite h50 (CallLd.costS_sound tbC_sound _ _ lskip))
  exact cost_dec (cost_seq h49 (CallLd.costS_sound tbC_sound _ _ l55))

theorem cost18D : Cost σ guestCtx pcS18 (((2 ^ 35 + 8 + 191) / 192 + 1) * (201443186098135247425058321 + 1)) := by
  have hb : Cost σ guestCtx (plBody pcS21) 201443186098135247425058321 := cost19
  exact cost_while_plD hb steps19 keeps19

theorem cost162 : Cost σ guestCtx pcS16
    (((2 ^ 35 + 8 + 191) / 192 + 1) * (201443186098135247425058321 + 1) + c472) :=
  cost_dec (cost_seq cost18D cost472)

abbrev pcInner2 : Nat :=
  ((2 ^ 35 + 8 + 191) / 192 + 1) * (201443186098135247425058321 + 1) + c472

theorem cost132 : Cost σ guestCtx pcS13 (73786976294838206470 + (73786976294838206470 + pcInner2)) :=
  cost_seq (CallLd.costS_sound tbC_sound _ _ (leafFe _))
    (cost_seq (CallLd.costS_sound tbC_sound _ _ (leafFe _)) (cost_dec cost162))

theorem cost22 : Cost σ guestCtx pcS2
    (11 * 3 + (73786976294838206470 + (73786976294838206470 + pcInner2))) := by
  have a := tbC_sound (σ := σ) _ _ alloc2
  have h : Cost σ guestCtx pcS2 (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (73786976294838206470 + (73786976294838206470 + pcInner2))))))))))))) :=
    cost_decCall a (cost_decCall a (cost_decCall a (cost_decCall a (cost_decCall a (cost_decCall a
      (cost_decCall a (cost_decCall a (cost_decCall a (cost_decCall a (cost_decCall a cost132))))))))))
  exact Cost.mono h (by omega)

theorem cost02 : Cost σ guestCtx pcS0
    (7 + (1 + 0 + (11 * 3 + (73786976294838206470 + (73786976294838206470 + pcInner2))))) :=
  cost_seq (CallLd.costS_sound tbC_sound _ _ leafInit)
    (cost_decCall (tbC_sound _ _ mark0) cost22)


abbrev pcPrice2 : Nat := 7 + (1 + 0 + (11 * 3 + (73786976294838206470 + (73786976294838206470 + pcInner2))))

theorem pc_cost2 {σ : Type} : CalleeCost σ guestCtx (nm "bn254_pairing_check") pcPrice2 := by
  intro vs actual callee rs lookup
  obtain ⟨ps, h⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_pcB] at h
  have : actual = pcS0 := (congrArg (fun entry => entry.2.1) (Option.some.inj h)).symm
  rw [this]
  exact cost02

end

#print axioms pc_cost2

end InitECandidate.Solver.Pair
