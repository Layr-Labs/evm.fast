import InitECandidate.Solver.Bnm.Rule
import InitECandidate.Solver.Tight.Prim

/-!
# `bn_mul`: three loops bounded by the memory domain

`bn_mul(a, na, b, nb, out)` zeroes `out[0 .. na+nb)` (`store (out + 8 i) 0`), then for every limb
`ai = a[i]` (`var ai = lds 1 (a + 8 i)`) runs `while j <+ nb { var t = ai·b[j] + o[j] + carry;
store (o + 8 j) (t & mask); … }` with `o = out + 8 i`. Each loop's completed iterations access a mapped
address moving by 8 (`Bnm.cost_while_hit`, `AddrDec.cost_while_ld`), so each runs at most `2 ^ 35 + 9`
times: `bn_mul ≤ (2^35 + 9) + (2^35 + 9)·((2^35 + 9) + 1)` (was `2 ^ 128 + …`).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Bnm
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type}

def bmS3 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.store (ExpHOL.op .add [ExpHOL.var .local (nm "out"), ExpHOL.panop .mul [ExpHOL.var .local (nm "i"), (cw 8)]]) ((cw 0))) (ProgHOL.assign .local (nm "i") (ExpHOL.op .add [ExpHOL.var .local (nm "i"), (cw 1)]))

def bmS2 : ProgHOL 64 :=
  ProgHOL.while (ExpHOL.cmp .lower (ExpHOL.var .local (nm "i")) (ExpHOL.op .add [ExpHOL.var .local (nm "na"), ExpHOL.var .local (nm "nb")])) bmS3

def bmS15 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.assign .local (nm "carry") (ExpHOL.shift .lsr (ExpHOL.var .local (nm "t")) ((cw 32)))) (ProgHOL.assign .local (nm "j") (ExpHOL.op .add [ExpHOL.var .local (nm "j"), (cw 1)]))

def bmS14 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.store (ExpHOL.op .add [ExpHOL.var .local (nm "o"), ExpHOL.panop .mul [ExpHOL.var .local (nm "j"), (cw 8)]]) (ExpHOL.op .and [ExpHOL.var .local (nm "t"), (cw 4294967295)])) bmS15

def bmS13 : ProgHOL 64 :=
  ProgHOL.dec (nm "t") .one (ExpHOL.op .add [ExpHOL.panop .mul [ExpHOL.var .local (nm "ai"), ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "b"), ExpHOL.panop .mul [ExpHOL.var .local (nm "j"), (cw 8)]])], ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "o"), ExpHOL.panop .mul [ExpHOL.var .local (nm "j"), (cw 8)]]), ExpHOL.var .local (nm "carry")]) bmS14

def bmS12 : ProgHOL 64 :=
  ProgHOL.while (ExpHOL.cmp .lower (ExpHOL.var .local (nm "j")) (ExpHOL.var .local (nm "nb"))) bmS13

def bmS16 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.store (ExpHOL.op .add [ExpHOL.var .local (nm "o"), ExpHOL.panop .mul [ExpHOL.var .local (nm "nb"), (cw 8)]]) (ExpHOL.var .local (nm "carry"))) (ProgHOL.assign .local (nm "i") (ExpHOL.op .add [ExpHOL.var .local (nm "i"), (cw 1)]))

def bmS11 : ProgHOL 64 :=
  ProgHOL.seq bmS12 bmS16

def bmS10 : ProgHOL 64 :=
  ProgHOL.dec (nm "o") .one (ExpHOL.op .add [ExpHOL.var .local (nm "out"), ExpHOL.panop .mul [ExpHOL.var .local (nm "i"), (cw 8)]]) bmS11

def bmS9 : ProgHOL 64 :=
  ProgHOL.dec (nm "j") .one ((cw 0)) bmS10

def bmS8 : ProgHOL 64 :=
  ProgHOL.dec (nm "carry") .one ((cw 0)) bmS9

def bmS7 : ProgHOL 64 :=
  ProgHOL.dec (nm "ai") .one (ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "a"), ExpHOL.panop .mul [ExpHOL.var .local (nm "i"), (cw 8)]])) bmS8

def bmS6 : ProgHOL 64 :=
  ProgHOL.while (ExpHOL.cmp .lower (ExpHOL.var .local (nm "i")) (ExpHOL.var .local (nm "na"))) bmS7

def bmS5 : ProgHOL 64 :=
  ProgHOL.seq bmS6 (ProgHOL.return ((cw 0)))

def bmS4 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.assign .local (nm "i") ((cw 0))) bmS5

def bmS1 : ProgHOL 64 :=
  ProgHOL.seq bmS2 bmS4

def bmS0 : ProgHOL 64 :=
  ProgHOL.dec (nm "i") .one ((cw 0)) bmS1

def bmParams : List (MlS × ShapeHOL) :=
  [(nm "a", .one), (nm "na", .one), (nm "b", .one), (nm "nb", .one), (nm "out", .one)]

theorem code_bm : guestCode (nm "bn_mul") = some (bmParams, bmS0, .one) := by
  have h : fnEntry Guest.Software.guestFn_bn_mul = (nm "bn_mul", bmParams, bmS0, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 626) (by decide)) ⟨_, rfl⟩ h

abbrev W : Nat := 2 ^ 35 + 9

theorem c3 : Cost σ guestCtx bmS3 0 := InitECandidate.Solver.Tight.cost_guest_costAP (by decide_cbv)
theorem c13 : Cost σ guestCtx bmS13 0 := InitECandidate.Solver.Tight.cost_guest_costAP (by decide_cbv)
theorem c16 : Cost σ guestCtx bmS16 0 := InitECandidate.Solver.Tight.cost_guest_costAP (by decide_cbv)

theorem loop1 : Cost σ guestCtx bmS2 (W * (0 + 1)) :=
  cost_while_hit (base := nm "out") (i := nm "i") (k := 8) (by decide) (by decide) c3
    (stBody_hits (σ := σ) (v := cw 0) (rest := ProgHOL.assign .local (nm "i")
      (ExpHOL.op .add [ExpHOL.var .local (nm "i"), (cw 1)])) (fun t x h => val_cw t 0 x h))
    (by decide_cbv) (by decide_cbv)

theorem loop3 : Cost σ guestCtx bmS12 (W * (0 + 1)) :=
  cost_while_hit (base := nm "o") (i := nm "j") (k := 8) (by decide) (by decide) c13
    (decSt_hits (σ := σ) (x := nm "t") (v := ExpHOL.op .and [ExpHOL.var .local (nm "t"), (cw 4294967295)])
      (rest := bmS15) (by decide) (by decide) (fun t x h => val_and t _ _ x h))
    (by decide_cbv) (by decide_cbv)

theorem body2 : Cost σ guestCtx bmS7 (W * (0 + 1) + 0) :=
  cost_dec (cost_dec (cost_dec (cost_dec (cost_seq loop3 c16))))

theorem loop2 : Cost σ guestCtx bmS6 (W * ((W * (0 + 1) + 0) + 1)) :=
  AddrDec.cost_while_ld (x := nm "ai") (base := nm "a") (i := nm "i") (k := 8) (rest := bmS8)
    (by decide) (by decide) body2 (by decide_cbv) (by decide_cbv)

abbrev mulPrice : Nat := W * (0 + 1) + (0 + (W * ((W * (0 + 1) + 0) + 1) + 0))

theorem mul_cost : CalleeCost σ guestCtx (nm "bn_mul") mulPrice := by
  intro vs actual callee rs lookup
  obtain ⟨ps, hc⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_bm] at hc
  have body : actual = bmS0 := (congrArg (fun entry => entry.2.1) (Option.some.inj hc)).symm
  rw [body]
  exact cost_dec (cost_seq loop1 (cost_seq (cost_assign _ _ _) (cost_seq loop2 (cost_return _))))

#print axioms mul_cost

end InitECandidate.Solver.Bnm
