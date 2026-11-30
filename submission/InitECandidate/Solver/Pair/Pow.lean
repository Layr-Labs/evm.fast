import InitECandidate.Solver.Improvements.BoundedCountdown
import InitECandidate.Solver.Tight.Analyzer
import InitECandidate.Solver.CallLd.Walk
import InitECandidate.Solver.Pair.PcCost
import InitECandidate.Solver.MemSafe.Bn.Code

/-!
# `fq12_pow_words(d, a, ew, nw)` with a small word count

The square-and-multiply loop counts `i` down from `nw * 64` (`while 0 <+ i { i = i - 1; … }`), so with `nw ≤ 44`
(the final exponentiation of `bn254_pairing_check` passes the literal `44`) it runs at most `2816` times
(`BoundedCountdown.loop_cost`) instead of the accepted `2^64 + 1`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Pair
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

private def v (s : String) : ExpHOL 64 := lv (nm s)

def powIter : ProgHOL 64 :=
  .seq (.assign .local (nm "i") (.op .sub [v "i", cw 1]))
    (.seq (.ite (.cmp .equal (v "started") (cw 1)) (.call (some (none, none)) (nm "fq12_sqr") [v "d", v "d"]) .skip)
      (.dec (nm "bit") .one
        (.op .and [.shift .lsr (.load .one (.op .add [v "ew", .panop .mul [.shift .lsr (v "i") (cw 6), cw 8]]))
          (.op .and [v "i", cw 63]), cw 1])
        (.ite (.cmp .equal (v "bit") (cw 1))
          (.seq (.call (some (none, none)) (nm "fq12_mul") [v "d", v "d", v "a"])
            (.assign .local (nm "started") (cw 1)))
          .skip)))

def powLoop : ProgHOL 64 := .while (.cmp .lower (cw 0) (v "i")) powIter

def powBody : ProgHOL 64 :=
  .seq (.call (some (none, none)) (nm "fe_set_one") [cw 12, v "d"])
    (.dec (nm "started") .one (cw 0)
      (.dec (nm "i") .one (.panop .mul [v "nw", cw 64]) (.seq powLoop (.return (cw 0)))))

theorem code_pow : guestCode (nm "fq12_pow_words") =
    some ([(nm "d", .one), (nm "a", .one), (nm "ew", .one), (nm "nw", .one)], powBody, .one) := by
  have hm : Guest.Software.guestFn_fq12_pow_words ∈ Guest.Software.guestAst :=
    List.getElem_mem (l := Guest.Software.guestAst) (n := 683) (by decide +kernel)
  apply code_of_entry hm ⟨_, rfl⟩
  conv => lhs; cbv
  conv => rhs; cbv

variable {σ : Type}

theorem set_cost : Cost σ guestCtx (.call (some (none, none)) (nm "fe_set_one") [cw 12, v "d"])
    73786976294838206470 := CallLd.costS_sound tbC_sound _ _ (by decide_cbv)
theorem sqr_cost : Cost σ guestCtx (.ite (.cmp .equal (v "started") (cw 1))
    (.call (some (none, none)) (nm "fq12_sqr") [v "d", v "d"]) .skip) 3467987885857395717095 :=
  CallLd.costS_sound tbC_sound _ _ (by decide_cbv)
theorem mul_cost : Cost σ guestCtx (.ite (.cmp .equal (v "bit") (cw 1))
    (.seq (.call (some (none, none)) (nm "fq12_mul") [v "d", v "d", v "a"])
      (.assign .local (nm "started") (cw 1))) .skip) 3467987885857395716842 :=
  CallLd.costS_sound tbC_sound _ _ (by decide_cbv)

abbrev iterPrice : Nat := 0 + (3467987885857395717095 + 3467987885857395716842)

theorem iter_cost : Cost σ guestCtx powIter iterPrice :=
  cost_seq (cost_assign _ _ _) (cost_seq sqr_cost (cost_dec mul_cost))

def PowPre (vs : List (ValueHOL 64)) (_ : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ (D A E : ValueHOL 64) (W : BitVec 64), vs = [D, A, E, .val (.word W)] ∧ W.toNat ≤ 44

abbrev powPrice : Nat := 73786976294838206470 + (2816 * (iterPrice + 1) + 0)

theorem body_costP {W : BitVec 64} (hW : W.toNat ≤ 44) :
    Inv.CostP σ guestCtx (fun t => t.locals.lookup (nm "nw") = some (.val (.word W))) powBody powPrice := by
  unfold powBody
  refine Inv.costP_seq (R := fun t => t.locals.lookup (nm "nw") = some (.val (.word W)))
    (Inv.costP_of_cost set_cost)
    (hoare_callD (funSpec_true _) fun _ _ h _ _ _ _ _ _ _ => fun _ => h) ?_
  refine Inv.costP_dec fun t1 _ h1 v1 hv1 _ => ?_
  refine Inv.costP_dec fun t2 _ ht2 v2 hv2 _ => ?_
  subst ht2
  have hnw1 : (setVarHOLFinite (nm "started") v1 t1).locals.lookup (nm "nw") = some (.val (.word W)) := by
    rw [lk_set_ne (by decide)]; exact h1
  unfold v at hv2
  rw [ev_mul2 (ev_lw hnw1) (ev_cw _ 64)] at hv2
  cases hv2
  have h64 : (W * BitVec.ofNat 64 64).toNat ≤ 2816 := by
    rw [BitVec.toNat_mul, BitVec.toNat_ofNat]; omega
  refine Inv.costP_seq (R := fun _ => True)
    (Inv.CostP.pre (BoundedCountdown.loop_cost (cap := 2816) (nonzero_lower_zero _)
      (stepsB_sound _ false powIter (by decide_cbv)) iter_cost) (fun t _ ht => ?_))
    (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))
  subst ht
  simp only [wordOf, lk_set_self]
  exact h64

theorem pow_costP : Inv.CalleeCostP σ guestCtx (nm "fq12_pow_words") PowPre powPrice := by
  intro vs bd callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A0, B0, C0, D0, rfl, -, -, -, -, -, -, -, hnw⟩ :=
    MemSafe.Bn.lookupCode_four code_pow (by decide) hl
  intro s hs ⟨hloc, D, A, E, W, hvsW, hW⟩ hg
  simp only [List.cons.injEq, and_true] at hvsW
  obtain ⟨-, -, -, rfl⟩ := hvsW
  exact body_costP hW s hs (by show s.locals.lookup _ = _; rw [hloc]; exact hnw) hg

#print axioms pow_costP

end InitECandidate.Solver.Pair
