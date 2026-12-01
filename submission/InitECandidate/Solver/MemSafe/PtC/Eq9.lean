import InitECandidate.Solver.MemSafe.PtC.Eq8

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

theorem cbk_117 : cbd ptS117 = 47254497096639933224664338408037391379798168729 := by
  rw [ptS117, cbd, cbk_118]

theorem cbk_116 : cbd ptS116 = 47254497096639933224664338408037391379798168730 := by
  have callPrice : tbl (nm "min") = 0 := by decide +kernel
  (conv_lhs => rw [ptS116, cbd, callPrice, cbk_117]) <;> decide +kernel

theorem cbk_115 : cbd ptS115 = 47254497096639933224664338426484135453507720351 := by
  have callPrice : tbl (nm "udiv_small5") = 18446744073709551620 := by decide +kernel
  (conv_lhs => rw [ptS115, cbd, callPrice, cbk_116]) <;> decide +kernel

theorem cbk_114 : cbd ptS114 = 47254497096639933224664338426484135453507720351 := by
  rw [ptS114, cbd, cbk_115]

theorem cbk_113 : cbd ptS113 = 47797321238820038229980084333595139561996535395 := by
  (conv_lhs => rw [ptS113, cbd, tbl_pmc, bPmc_eq, cbk_114]) <;> decide +kernel

theorem cbk_112 : cbd ptS112 = 47797321238820038229980084333595139561996535395 := by
  have leftCost : cbd (.store (.op .add [(lv (nm "m")), (cw 160)]) (lv (nm "ak"))) = 0 := by decide_cbv
  (conv_lhs => rw [ptS112, cbd, leftCost, cbk_113, Nat.zero_add]) <;> decide +kernel

theorem cbk_111 : cbd ptS111 = 47797321238820038229980084333595139561996535395 := by
  have leftCost : cbd (.store (.op .add [(lv (nm "m")), (cw 152)]) (lv (nm "aa"))) = 0 := by decide_cbv
  (conv_lhs => rw [ptS111, cbd, leftCost, cbk_112, Nat.zero_add]) <;> decide +kernel

theorem cbk_110 : cbd ptS110 = 47797321238820038229980084333595139561996535395 := by
  have leftCost : cbd .skip = 0 := by decide_cbv
  (conv_lhs => rw [ptS110, cbd, leftCost, cbk_111, Nat.zero_add]) <;> decide +kernel

/-- An unconditional call price depends on the callee, so the proved
    precompile insertion price also applies to the transaction's insertion. -/
theorem cbd_htabSet (args : List (ExpHOL 64)) :
    cbd (callD (nm "htab_set") args) = 4191888082559 := by
  have samePrice : cbd (callD (nm "htab_set") args) = cbd ptS205 := by
    simp only [ptS205, callD, cbd]
  exact samePrice.trans cbk_205

theorem addCostValues {callCost tailCost callValue tailValue total : Nat}
    (hCall : callCost = callValue) (hTail : tailCost = tailValue)
    (hTotal : callValue + tailValue = total) : callCost + tailCost = total := by
  rw [hCall, hTail, hTotal]

theorem cbk_109 : cbd ptS109 = 47797321238820038229980084333595143753884617954 := by
  let args : List (ExpHOL 64) := [(lv (nm "aa")), (.load .one (.op .add [(lv (nm "m")), (cw 32)])), (cw 1)]
  let callCost := cbd (callD (nm "htab_set") args)
  let tailCost := cbd ptS110
  have splitCost : cbd ptS109 = callCost + tailCost := by
    conv_lhs => rw [ptS109, cbd]
  have callValue : callCost = 4191888082559 := cbd_htabSet args
  have tailValue : tailCost = 47797321238820038229980084333595139561996535395 := cbk_110
  have total : 4191888082559 + 47797321238820038229980084333595139561996535395 = 47797321238820038229980084333595143753884617954 := by
    decide +kernel
  exact splitCost.trans (addCostValues callValue tailValue total)

theorem cbk_108 : cbd ptS108 = 47797321238820038229980084333595143753884617954 := by
  have leftCost : cbd (.store (.op .add [(lv (nm "m")), (cw 136)]) (cw 1)) = 0 := by decide_cbv
  (conv_lhs => rw [ptS108, cbd, leftCost, cbk_109, Nat.zero_add]) <;> decide +kernel

theorem cbk_107 : cbd ptS107 = 2110638251502576561031315399455520 := by
  (conv_lhs => rw [ptS107, cbd, cbk_187, cbk_186]) <;> decide +kernel

theorem cbk_106 : cbd ptS106 = 47797321238820038229980084333595143753884617954 := by
  have leftCost : cbd .skip = 0 := by decide_cbv
  (conv_lhs => rw [ptS106, cbd, leftCost, cbk_108, Nat.zero_add]) <;> decide +kernel

end InitECandidate.Solver.MemSafe.PtC
