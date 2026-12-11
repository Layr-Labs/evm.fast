import InitECandidate.Solver.MemSafe.PtC.Eq4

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

private theorem indexInitCost : cbd (.assign .local (nm "i") (cw 0)) = 0 := by decide_cbv

theorem cbk_165 : cbd ptS165 = 248605201134547789590310067144 := by
  have callPrice : tbl (nm "lst_push") = 9663676433 := by decide +kernel
  conv_lhs => rw [ptS165, cbd, callPrice, cbk_167]

theorem cbk_164 : cbd ptS164 = 248605201152994533664019618761 := by
  conv_lhs => rw [ptS164, cbd, cbk_166, cbk_165]

theorem cbk_163 : cbd ptS163 = 248605201152994533664019618761 := by
  rw [ptS163, cbd, indexInitCost, cbk_164, Nat.zero_add]

theorem cbk_162 : cbd ptS162 = 248605201152994533664019618761 := by
  rw [ptS162, cbd, cbk_163]

theorem cbk_161 : cbd ptS161 = 248605201152994533664019618761 := by
  have storeCost : cbd (.store (.op .add [(lv (nm "stable_logs")), (cw 8)]) (lv (nm "nl"))) = 0 := by
    decide_cbv
  rw [ptS161, cbd, storeCost, cbk_162, Nat.zero_add]

theorem cbk_160 : cbd ptS160 = 0 := by
  unfold ptS160
  try simp only [callD, cbd]
  try decide_cbv

theorem cbk_159 : cbd ptS159 = 248605201152994533664019618768 := by
  have callPrice : tbl (nm "lst_new") = 6 := by decide +kernel
  conv_lhs => rw [ptS159, cbd, callPrice, cbk_161]

theorem cbk_158 : cbd ptS158 = 248605201152994533664019618768 := by
  rw [ptS158, cbd, cbk_160, cbk_159, Nat.zero_add]

theorem cbk_157 : cbd ptS157 = 178263366007582896995619045395 := by
  unfold ptS157
  try simp only [callD, cbd, cbk_184]
  try decide_cbv

theorem cbk_156 : cbd ptS156 = 248605201152994533664019618768 := by
  rw [ptS156, cbd, cbk_158]

theorem cbk_155 : cbd ptS155 = 426868567160577430659638664163 := by
  conv_lhs => rw [ptS155, cbd, cbk_157, cbk_156]

theorem cbk_154 : cbd ptS154 = 426868567160577430659638664163 := by
  rw [ptS154, cbd, indexInitCost, cbk_155, Nat.zero_add]

end InitECandidate.Solver.MemSafe.PtC

#print axioms InitECandidate.Solver.MemSafe.PtC.cbk_165
#print axioms InitECandidate.Solver.MemSafe.PtC.cbk_159
