import InitECandidate.Solver.Divm.RuleA
import InitECandidate.Solver.BlobPrice.Div64Bound
import InitECandidate.Solver.Improvements.CompactCostReplay

/-!
# `divmnu`'s loop bodies with `div64by32` priced by its 32-step countdown

`aBody` (the single-digit divisor loop) and `dBody` (Knuth D main loop) each call `div64by32`, whose accepted
price is `2 ^ 64` (its `while i > 0` counter starts at the literal `32`; `BlobPrice.Div64Bound.callee` prices it
`32`). Both bodies are replayed by `CompactCostReplay.price` over the one-entry table `div64by32 ↦ 32`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Divm
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open AcceptedCostOverrideRules

variable {σ : Type}

def d64Tbl : TblState := ([(nm "div64by32", 32)], [], [])

theorem d64Tbl_sound : StateSound σ guestCtx d64Tbl :=
  overrideCost_sound stateSound_empty Div64Bound.callee

abbrev aPrice2 : Nat := 33

theorem aBody_cost2 : Cost σ guestCtx aBody aPrice2 :=
  CompactCostReplay.program_cost d64Tbl_sound (by decide_cbv)

abbrev dPrice2 : Nat := 55340232221128654884

theorem dBody_cost2 : Cost σ guestCtx dBody dPrice2 :=
  CompactCostReplay.program_cost d64Tbl_sound (by decide_cbv)

#print axioms aBody_cost2
#print axioms dBody_cost2

end InitECandidate.Solver.Divm
