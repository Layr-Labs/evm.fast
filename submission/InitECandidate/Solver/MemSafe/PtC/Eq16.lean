import InitECandidate.Solver.MemSafe.PtC.Eq15

/-!
# PtC: stages 1 to 3
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 3000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.MemSafe.PtC
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Frames InitECandidate.Solver.MemSafe.Entry
open InitECandidate.Solver.MemSafe.Ptx InitECandidate.Solver.MemSafe.Hooks

theorem cbk_33 : cbd ptS33 = 761833072936288472032088088416 := by
  rw [ptS33, cbd, cbk_34]

theorem cbk_32 : cbd ptS32 = 761833072937186184138256744902 := by
  let callCost := cbd (callD (nm "increment_nonce") [(lv (nm "sender"))])
  let tailCost := cbd ptS33
  have splitCost : cbd ptS32 = callCost + tailCost := by
    conv_lhs => rw [ptS32, cbd]
  have callPrice : tbl (nm "increment_nonce") = 897712106168656485 := by decide +kernel
  have callValue : callCost = 897712106168656486 := by
    dsimp only [callCost]
    (conv_lhs => rw [callD, cbd, callPrice]) <;> decide +kernel
  have tailValue : tailCost = 761833072936288472032088088416 := cbk_33
  have total : 897712106168656486 + 761833072936288472032088088416 = 761833072937186184138256744902 := by
    decide +kernel
  exact splitCost.trans (addCostValues callValue tailValue total)

theorem cbk_31 : cbd ptS31 = 761833072937186184138256744902 := by
  rw [ptS31, cbd, cbk_32]

theorem cbk_30 : cbd ptS30 = 761833072937186184138256744903 := by
  have callPrice : tbl (nm "min") = 0 := by decide +kernel
  (conv_lhs => rw [ptS30, cbd, callPrice, cbk_31]) <;> decide +kernel

theorem cbk_29 : cbd ptS29 = 761833072937186184138256744903 := by
  rw [ptS29, cbd, cbk_30]

theorem cbk_28 : cbd ptS28 = 761833072937186184138256744903 := by
  rw [ptS28, cbd, cbk_29]

theorem cbk_27 : cbd ptS27 = 761833072937186184138256744903 := by
  rw [ptS27, cbd, cbk_28]

theorem cbk_26 : cbd ptS26 = 761833072937186184138256744921 := by
  have callPrice : tbl (nm "fee_mul") = 17 := by decide +kernel
  (conv_lhs => rw [ptS26, cbd, callPrice, cbk_27]) <;> decide +kernel

theorem cbk_25 : cbd ptS25 = 17745767798908588656518 := by
  have noCost : cbd .skip = 0 := by decide_cbv
  (conv_lhs => rw [ptS25, cbd, cbk_222, noCost]) <;> decide +kernel

theorem cbk_24 : cbd ptS24 = 761833072937186184138256744921 := by
  rw [ptS24, cbd, cbk_26]

theorem cbk_23 : cbd ptS23 = 761833090682953983046845401439 := by
  (conv_lhs => rw [ptS23, cbd, cbk_25, cbk_24]) <;> decide +kernel

theorem cbk_22 : cbd ptS22 = 761833090682953983046845401439 := by
  rw [ptS22, cbd, cbk_23]

end InitECandidate.Solver.MemSafe.PtC
