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

theorem cbk_33 : cbd ptS33 = 1124127861738881957134819791544429582400879962238993 := by
  rw [ptS33, cbd, cbk_34]

theorem cbk_32 : cbd ptS32 = 1124127861739562524021132389790558707723070925920466 := by
  let callCost := cbd (callD (nm "increment_nonce") [(lv (nm "sender"))])
  let tailCost := cbd ptS33
  have splitCost : cbd ptS32 = callCost + tailCost := by
    conv_lhs => rw [ptS32, cbd]
  have callPrice : tbl (nm "increment_nonce") = 680566886312598246129125322190963681472 := by decide +kernel
  have callValue : callCost = 680566886312598246129125322190963681473 := by
    dsimp only [callCost]
    (conv_lhs => rw [callD, cbd, callPrice]) <;> decide +kernel
  have tailValue : tailCost = 1124127861738881957134819791544429582400879962238993 := cbk_33
  have total : 680566886312598246129125322190963681473 + 1124127861738881957134819791544429582400879962238993 = 1124127861739562524021132389790558707723070925920466 := by
    decide +kernel
  exact splitCost.trans (addCostValues callValue tailValue total)

theorem cbk_31 : cbd ptS31 = 1124127861739562524021132389790558707723070925920466 := by
  rw [ptS31, cbd, cbk_32]

theorem cbk_30 : cbd ptS30 = 1124127861739562524021132389790558707723070925920467 := by
  have callPrice : tbl (nm "min") = 0 := by decide +kernel
  (conv_lhs => rw [ptS30, cbd, callPrice, cbk_31]) <;> decide +kernel

theorem cbk_29 : cbd ptS29 = 1124127861739562524021132389790558707723070925920467 := by
  rw [ptS29, cbd, cbk_30]

theorem cbk_28 : cbd ptS28 = 1124127861739562524021132389790558707723070925920467 := by
  rw [ptS28, cbd, cbk_29]

theorem cbk_27 : cbd ptS27 = 1124127861739562524021132389790558707723070925920467 := by
  rw [ptS27, cbd, cbk_28]

theorem cbk_26 : cbd ptS26 = 1124127861739562524021132389790558707723070925920485 := by
  have callPrice : tbl (nm "fee_mul") = 17 := by decide +kernel
  (conv_lhs => rw [ptS26, cbd, callPrice, cbk_27]) <;> decide +kernel

theorem cbk_25 : cbd ptS25 = 187072209629057646236785706460502983180348263760404 := by
  have noCost : cbd .skip = 0 := by decide_cbv
  (conv_lhs => rw [ptS25, cbd, cbk_222, noCost]) <;> decide +kernel

theorem cbk_24 : cbd ptS24 = 1124127861739562524021132389790558707723070925920485 := by
  rw [ptS24, cbd, cbk_26]

theorem cbk_23 : cbd ptS23 = 1311200071368620170257918096251061690903419189680889 := by
  (conv_lhs => rw [ptS23, cbd, cbk_25, cbk_24]) <;> decide +kernel

theorem cbk_22 : cbd ptS22 = 1311200071368620170257918096251061690903419189680889 := by
  rw [ptS22, cbd, cbk_23]

end InitECandidate.Solver.MemSafe.PtC
