import InitECandidate.Solver.Divm.Cost

/-!
# `bn_divmnu`: the same Knuth-D loops as `divmnu`

`bn_divmnu` (the bignum remainder of `bn_mod`, used by `modexp`) is `divmnu` with the two scratch pointers
`un` / `vn` passed as parameters instead of bound from `u256_ws`: its body is `dmBody` without those two
binders (`bnBody`), so the cost proof of `divmnu` applies verbatim (`bn_cost`, `dmPrice`).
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

variable {σ : Type}

/-- `dmBody` without the `un` / `vn` binders. -/
def bnBody : ProgHOL 64 :=
  match dmBody with
  | .dec i sh e (.dec j sh2 e2 (.seq c0 (.dec _ _ _ (.dec _ _ _ rest)))) => .dec i sh e (.dec j sh2 e2 (.seq c0 rest))
  | p => p

def bnParams : List (MlS × ShapeHOL) :=
  [(nm "q", .one), (nm "r", .one), (nm "u", .one), (nm "m", .one), (nm "v", .one), (nm "n", .one),
   (nm "un", .one), (nm "vn", .one)]

theorem code_bn : guestCode (nm "bn_divmnu") = some (bnParams, bnBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_bn_divmnu = (nm "bn_divmnu", bnParams, bnBody, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 627) (by decide)) ⟨_, rfl⟩ h

theorem bn_body_exact : Cost σ guestCtx bnBody dmExact := by
  unfold bnBody dmBody
  exact cost_dec (cost_dec (cost_seq chunk0_cost (cost_decCall (calleeCost_of_tbl (B := 0) (Shards.finalState_sound_guest (σ := σ)).1 (by rfl)) (cost_seq (InitECandidate.Solver.Tight.cost_guest_costAP (p := dmc1) (B := 0) (by decide_cbv)) (cost_seq (InitECandidate.Solver.Tight.cost_guest_costAP (p := dmc2) (B := 18446744073709551617) (by decide_cbv)) (cost_seq (InitECandidate.Solver.Tight.cost_guest_costAP (p := dmc3) (B := 0) (by decide_cbv)) (cost_seq (InitECandidate.Solver.Tight.cost_guest_costAP (p := dmc4) (B := 0) (by decide_cbv)) (cost_seq (InitECandidate.Solver.Tight.cost_guest_costAP (p := dmc5) (B := 0) (by decide_cbv)) (cost_seq (InitECandidate.Solver.Tight.cost_guest_costAP (p := dmc6) (B := 18446744073709551617) (by decide_cbv)) (cost_seq (InitECandidate.Solver.Tight.cost_guest_costAP (p := dmc7) (B := 0) (by decide_cbv)) (cost_dec (cost_dec (cost_seq (InitECandidate.Solver.Tight.cost_guest_costAP (p := dmc8) (B := 0) (by decide_cbv)) (cost_seq loopD_cost (InitECandidate.Solver.Tight.cost_guest_costAP (p := dmc9) (B := 36893488147419103234) (by decide_cbv))))))))))))))))

theorem bn_cost : CalleeCost σ guestCtx (nm "bn_divmnu") dmPrice := by
  intro vs actual callee rs lookup
  obtain ⟨ps, hc⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_bn] at hc
  have body : actual = bnBody := (congrArg (fun entry => entry.2.1) (Option.some.inj hc)).symm
  rw [body]
  exact bn_body_exact.mono (by decide)

#print axioms bn_cost

end InitECandidate.Solver.Divm
