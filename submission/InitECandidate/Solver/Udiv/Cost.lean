import InitECandidate.Solver.Improvements.BoundedCountdown
import InitECandidate.Solver.Tight.Analyzer

/-!
# `udivmod(a, b)`: the shift-subtract loop runs 64 times

`var i = 64; while 0 < i { i = i - 1; … }` counts `i` down from the literal `64` (`BoundedCountdown.loop_cost`,
cap `64`), instead of the accepted `2^64 + 1` iterations.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Udiv
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

private def v (s : String) : ExpHOL 64 := lv (nm s)

def udIter : ProgHOL 64 :=
  .seq (.assign .local (nm "i") (.op .sub [v "i", cw 1]))
    (.seq (.assign .local (nm "r") (.op .or [.shift .lsl (v "r") (cw 1), .op .and [.shift .lsr (v "a") (v "i"), cw 1]]))
      (.ite (.cmp .notLower (v "r") (v "b"))
        (.seq (.assign .local (nm "r") (.op .sub [v "r", v "b"]))
          (.assign .local (nm "q") (.op .or [v "q", .shift .lsl (cw 1) (v "i")])))
        .skip))

def udLoop : ProgHOL 64 := .while (.cmp .less (cw 0) (v "i")) udIter

def udHead : ProgHOL 64 :=
  .seq (.ite (.cmp .equal (v "b") (cw 0)) (.call (some (none, none)) (nm "trap_with") [cw 2]) .skip)
    (.ite (.cmp .lower (v "a") (v "b")) (.return (.rstruct [cw 0, v "a"])) .skip)

def udBody : ProgHOL 64 :=
  .seq (.ite (.cmp .equal (v "b") (cw 0)) (.call (some (none, none)) (nm "trap_with") [cw 2]) .skip)
    (.seq (.ite (.cmp .lower (v "a") (v "b")) (.return (.rstruct [cw 0, v "a"])) .skip)
      (.dec (nm "q") .one (cw 0) (.dec (nm "r") .one (cw 0) (.dec (nm "i") .one (cw 64)
        (.seq udLoop (.return (.rstruct [v "q", v "r"])))))))

theorem code_ud : guestCode (nm "udivmod") = some ([(nm "a", .one), (nm "b", .one)], udBody, .comb [.one, .one]) := by
  have hm : Guest.Software.guestFn_udivmod ∈ Guest.Software.guestAst :=
    List.getElem_mem (l := Guest.Software.guestAst) (n := 33) (by decide +kernel)
  apply code_of_entry hm ⟨_, rfl⟩
  conv => lhs; cbv
  conv => rhs; cbv

variable {σ : Type}

abbrev udPrice : Nat := 1 + (0 + (64 * (0 + 1) + 0))

theorem ud_body_cost : Cost σ guestCtx udBody udPrice := by
  apply Inv.cost_of_costP_true
  unfold udBody
  refine Inv.costP_seq (R := fun _ => True)
    (Inv.costP_of_cost (InitECandidate.Solver.Tight.cost_guest_costAT (p := .ite (.cmp .equal (v "b") (cw 0))
      (.call (some (none, none)) (nm "trap_with") [cw 2]) .skip) (by decide_cbv)))
    (fun _ _ _ _ _ => trivial) ?_
  refine Inv.costP_seq (R := fun _ => True)
    (Inv.costP_of_cost (InitECandidate.Solver.Tight.cost_guest_costAT (p := .ite (.cmp .lower (v "a") (v "b"))
      (.return (.rstruct [cw 0, v "a"])) .skip) (by decide_cbv)))
    (fun _ _ _ _ _ => trivial) ?_
  refine Inv.costP_dec fun _ _ _ _ _ _ => Inv.costP_dec fun _ _ _ _ _ _ => Inv.costP_dec fun t _ ht w hw _ => ?_
  rw [ev_cw] at hw
  cases hw
  refine Inv.costP_seq (R := fun _ => True)
    (Inv.CostP.pre (BoundedCountdown.loop_cost (cap := 64) (nonzero_less_zero _)
      (stepsB_sound _ false udIter (by decide_cbv))
      (InitECandidate.Solver.Tight.cost_guest_costAT (p := udIter) (B := 0) (by decide_cbv))) (fun u _ hu => ?_))
    (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))
  subst hu
  simp only [wordOf, lk_set_self]
  decide

theorem ud_cost : CalleeCost σ guestCtx (nm "udivmod") udPrice := by
  intro vs actual callee rs lookup
  obtain ⟨ps, hc⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_ud] at hc
  have : actual = udBody := (congrArg (fun entry => entry.2.1) (Option.some.inj hc)).symm
  rw [this]
  exact ud_body_cost

#print axioms ud_cost

end InitECandidate.Solver.Udiv
