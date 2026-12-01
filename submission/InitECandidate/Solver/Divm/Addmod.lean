import InitECandidate.Solver.Divm.Mulmod

/-!
# `u256_addmod` over the 16-digit `digits_divmod` bound

`u256_addmod(a, b, m)` reduces the 257-bit sum with `u256_mod` (no carry) or `digits_divmod(u, 10, m)`;
`Divm.B16.dd_callee` prices the latter (`10 ≤ 16`), so `u256_addmod ≈ 1.0 × 10^21` instead of `3.4 × 10^39`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.MulmodB
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open AcceptedCostOverrideRules

variable {σ : Type}

def amBody : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .equal (ExpHOL.op .or [ExpHOL.rfield 0 (ExpHOL.var .local (nm "m")), ExpHOL.rfield 1 (ExpHOL.var .local (nm "m")), ExpHOL.rfield 2 (ExpHOL.var .local (nm "m")), ExpHOL.rfield 3 (ExpHOL.var .local (nm "m"))]) ((cw 0))) (ProgHOL.return (ExpHOL.rstruct [(cw 0), (cw 0), (cw 0), (cw 0)])) (ProgHOL.skip)) (ProgHOL.decCall (nm "s") (ShapeHOL.comb [ShapeHOL.one, ShapeHOL.one, ShapeHOL.one, ShapeHOL.one, ShapeHOL.one]) (nm "u256_add_carry") [ExpHOL.var .local (nm "a"), ExpHOL.var .local (nm "b")] (ProgHOL.dec (nm "sum") (ShapeHOL.comb [ShapeHOL.one, ShapeHOL.one, ShapeHOL.one, ShapeHOL.one]) (ExpHOL.rstruct [ExpHOL.rfield 0 (ExpHOL.var .local (nm "s")), ExpHOL.rfield 1 (ExpHOL.var .local (nm "s")), ExpHOL.rfield 2 (ExpHOL.var .local (nm "s")), ExpHOL.rfield 3 (ExpHOL.var .local (nm "s"))]) (ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .equal (ExpHOL.rfield 4 (ExpHOL.var .local (nm "s"))) ((cw 0))) (ProgHOL.call none (nm "u256_mod") [ExpHOL.var .local (nm "sum"), ExpHOL.var .local (nm "m")]) (ProgHOL.skip)) (ProgHOL.dec (nm "u") .one (ExpHOL.op .add [ExpHOL.var .global (nm "u256_ws"), (cw 424)]) (ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "u256_to_digits") [ExpHOL.var .local (nm "u"), ExpHOL.var .local (nm "sum")]) (ProgHOL.seq (ProgHOL.store (ExpHOL.op .add [ExpHOL.var .local (nm "u"), (cw 64)]) ((cw 1))) (ProgHOL.seq (ProgHOL.store (ExpHOL.op .add [ExpHOL.var .local (nm "u"), (cw 72)]) ((cw 0))) (ProgHOL.call none (nm "digits_divmod") [ExpHOL.var .local (nm "u"), (cw 10), ExpHOL.var .local (nm "m")]))))))))

theorem code_am : guestCode (nm "u256_addmod") = some ([(nm "a", shK 4), (nm "b", shK 4), (nm "m", shK 4)], amBody, shK 4) := by
  have h : fnEntry Guest.Software.guestFn_u256_addmod = (nm "u256_addmod", [(nm "a", shK 4), (nm "b", shK 4), (nm "m", shK 4)], amBody, shK 4) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 75) (by decide)) ⟨_, rfl⟩ h

theorem ac_cost : CalleeCost σ guestCtx (nm "u256_add_carry") 0 := CompactCostReplay.accepted (by decide_cbv)

abbrev amB : Nat := max 0 0 + (1 + 0 + (max (1 + modP + 0) 0 + ((1 + 0 + 0) + (0 + (0 + (1 + DP + 0))))))

theorem am_body : Inv.CostP σ guestCtx (fun _ => True) amBody amB := by
  unfold amBody
  have h0 : Cost σ guestCtx (ProgHOL.ite (ExpHOL.cmp .equal (ExpHOL.op .or [ExpHOL.rfield 0 (ExpHOL.var .local (nm "m")), ExpHOL.rfield 1 (ExpHOL.var .local (nm "m")), ExpHOL.rfield 2 (ExpHOL.var .local (nm "m")), ExpHOL.rfield 3 (ExpHOL.var .local (nm "m"))]) ((cw 0))) (ProgHOL.return (ExpHOL.rstruct [(cw 0), (cw 0), (cw 0), (cw 0)])) (ProgHOL.skip)) (max 0 0) :=
    cost_ite (cost_return _) cost_skip
  refine Inv.costP_seq (R := fun _ => True) (Inv.costP_of_cost h0) (fun _ _ _ _ _ => trivial) ?_
  refine FourthConditionalCallCost.costP_decCall (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost ac_cost)
    (fun _ _ _ _ _ _ => trivial) (funSpec_true _) ?_
  intro s _ _ vs _ cl v st _ _ _
  refine Inv.CostP.pre (P := fun _ => True) ?_ (fun _ _ _ => trivial)
  refine Inv.costP_dec fun s _ _ _ _ _ => Inv.CostP.pre (P := fun _ => True) ?_ (fun _ _ _ => trivial)
  refine Inv.costP_seq (R := fun _ => True) (Inv.costP_of_cost (cost_ite (cost_call (Bh := 0) mod_cost
    (by intro _ _ _ _ h; cases h)) cost_skip)) (fun _ _ _ _ _ => trivial) ?_
  refine Inv.costP_dec fun s _ _ val hval _ => Inv.CostP.pre (P := InitECandidate.Solver.Divm.B16.Wd (nm "u")) ?_ ?_
  · refine seqKeep (callKeep z_cost) (by decide_cbv) ?_
    refine seqKeep (Inv.costP_of_cost (cost_store _ _)) (by decide_cbv) ?_
    exact seqKeep (Inv.costP_of_cost (cost_store _ _)) (by decide_cbv) (ddCall 10 (by decide))
  · rintro t _ rfl
    obtain ⟨x, y, -, -, rfl⟩ := InitECandidate.Solver.Spec.Inv.ev_add2_inv hval
    exact ⟨_, lk_set_self _ _ _⟩

theorem am_callee : CalleeCost σ guestCtx (nm "u256_addmod") amB := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨ps, h⟩ := InitECandidate.Solver.SourceCost.lookupCode_some hl
  rw [code_am] at h
  have : body = amBody := (congrArg (fun entry => entry.2.1) (Option.some.inj h)).symm
  rw [this]
  exact Inv.cost_of_costP_true am_body

end InitECandidate.Solver.MulmodB

#print axioms InitECandidate.Solver.MulmodB.am_callee
