import InitECandidate.Solver.MemSafe.Puc.CFinal

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false
set_option linter.unusedSimpArgs false

namespace InitECandidate.Solver.MemSafe.Puc
variable {σ : Type}
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types

def bPmcPLit : Nat := 515856897426257037287

theorem bPmcP_eq : bPmcP = bPmcPLit := by
  unfold bPmcP bPmcPLit
  decide_cbv

theorem bIncTight_eq : InitECandidate.Solver.Tight2.bIncTight = 22974855648741367081 := by
  decide_cbv

theorem cbk_pucC : cbdP pucC = 2 := by
  unfold pucC
  try simp only [callD, cbdP, tblP_inc, tblP_pmc, bPmcP_eq, bIncTight_eq]
  try decide_cbv

theorem cbk_pucD : cbdP pucD = 9663676433 := by
  unfold pucD
  try simp only [callD, cbdP, tblP_inc, tblP_pmc, bPmcP_eq, bIncTight_eq]
  try decide_cbv

theorem cbk_pucB : cbdP pucB = 9663676433 := by
  unfold pucB
  try simp only [callD, cbdP, tblP_inc, tblP_pmc, bPmcP_eq, bIncTight_eq, cbk_pucD]
  try decide_cbv

theorem cbk_pucA : cbdP pucA = 9663676435 := by
  unfold pucA
  try simp only [callD, cbdP, tblP_inc, tblP_pmc, bPmcP_eq, bIncTight_eq, cbk_pucB, cbk_pucC]
  try decide_cbv

theorem cbk_pucS31 : cbdP pucS31 = 0 := by
  unfold pucS31
  try simp only [callD, cbdP, tblP_inc, tblP_pmc, bPmcP_eq, bIncTight_eq]
  try decide_cbv

theorem cbk_pucS30 : cbdP pucS30 = 9663676435 := by
  unfold pucS30
  try simp only [callD, cbdP, tblP_inc, tblP_pmc, bPmcP_eq, bIncTight_eq, cbk_pucA, cbk_pucS31]
  try decide_cbv

theorem cbk_pucS29 : cbdP pucS29 = 9663676435 := by
  unfold pucS29
  try simp only [callD, cbdP, tblP_inc, tblP_pmc, bPmcP_eq, bIncTight_eq, cbk_pucS30]
  try decide_cbv

theorem cbk_pucS28 : cbdP pucS28 = 22974855658405043517 := by
  unfold pucS28
  try simp only [callD, cbdP, tblP_inc, tblP_pmc, bPmcP_eq, bIncTight_eq, cbk_pucS29]
  try decide_cbv

theorem cbk_pucS27 : cbdP pucS27 = 22974855658405043517 := by
  unfold pucS27
  try simp only [callD, cbdP, tblP_inc, tblP_pmc, bPmcP_eq, bIncTight_eq, cbk_pucS28]
  try decide_cbv

theorem cbk_pucS26 : cbdP pucS26 = 538831753084662080805 := by
  unfold pucS26
  try simp only [callD, cbdP, tblP_inc, tblP_pmc, bPmcP_eq, bIncTight_eq, cbk_pucS27]
  try decide_cbv

theorem cbk_pucS25 : cbdP pucS25 = 538831753084662080805 := by
  unfold pucS25
  try simp only [callD, cbdP, tblP_inc, tblP_pmc, bPmcP_eq, bIncTight_eq, cbk_pucS26]
  try decide_cbv

theorem cbk_pucS24 : cbdP pucS24 = 538831753084662080805 := by
  unfold pucS24
  try simp only [callD, cbdP, tblP_inc, tblP_pmc, bPmcP_eq, bIncTight_eq, cbk_pucS25]
  try decide_cbv

theorem cbk_pucS23 : cbdP pucS23 = 538831753084662080818 := by
  unfold pucS23
  try simp only [callD, cbdP, tblP_inc, tblP_pmc, bPmcP_eq, bIncTight_eq, cbk_pucS24]
  try decide_cbv

theorem cbk_pucS22 : cbdP pucS22 = 538831753084662080818 := by
  unfold pucS22
  try simp only [callD, cbdP, tblP_inc, tblP_pmc, bPmcP_eq, bIncTight_eq, cbk_pucS23]
  try decide_cbv

theorem cbk_pucS21 : cbdP pucS21 = 538831753084662080831 := by
  unfold pucS21
  try simp only [callD, cbdP, tblP_inc, tblP_pmc, bPmcP_eq, bIncTight_eq, cbk_pucS22]
  try decide_cbv

theorem cbk_pucS20 : cbdP pucS20 = 538831753084662080831 := by
  unfold pucS20
  try simp only [callD, cbdP, tblP_inc, tblP_pmc, bPmcP_eq, bIncTight_eq, cbk_pucS21]
  try decide_cbv

theorem cbk_pucS19 : cbdP pucS19 = 538831753084662080831 := by
  unfold pucS19
  try simp only [callD, cbdP, tblP_inc, tblP_pmc, bPmcP_eq, bIncTight_eq, cbk_pucS20]
  try decide_cbv

theorem cbk_pucS18 : cbdP pucS18 = 538831753084662080831 := by
  unfold pucS18
  try simp only [callD, cbdP, tblP_inc, tblP_pmc, bPmcP_eq, bIncTight_eq, cbk_pucS19]
  try decide_cbv

theorem cbk_pucS17 : cbdP pucS17 = 538831753084662080831 := by
  unfold pucS17
  try simp only [callD, cbdP, tblP_inc, tblP_pmc, bPmcP_eq, bIncTight_eq, cbk_pucS18]
  try decide_cbv

theorem cbk_pucS16 : cbdP pucS16 = 538831753084662080831 := by
  unfold pucS16
  try simp only [callD, cbdP, tblP_inc, tblP_pmc, bPmcP_eq, bIncTight_eq, cbk_pucS17]
  try decide_cbv

theorem cbk_pucS15 : cbdP pucS15 = 538831753084662080831 := by
  unfold pucS15
  try simp only [callD, cbdP, tblP_inc, tblP_pmc, bPmcP_eq, bIncTight_eq, cbk_pucS16]
  try decide_cbv

theorem cbk_pucS14 : cbdP pucS14 = 538831753084662080831 := by
  unfold pucS14
  try simp only [callD, cbdP, tblP_inc, tblP_pmc, bPmcP_eq, bIncTight_eq, cbk_pucS15]
  try decide_cbv

theorem cbk_pucS13 : cbdP pucS13 = 538831753084662080831 := by
  unfold pucS13
  try simp only [callD, cbdP, tblP_inc, tblP_pmc, bPmcP_eq, bIncTight_eq, cbk_pucS14]
  try decide_cbv

theorem cbk_pucS12 : cbdP pucS12 = 538831753084662080831 := by
  unfold pucS12
  try simp only [callD, cbdP, tblP_inc, tblP_pmc, bPmcP_eq, bIncTight_eq, cbk_pucS13]
  try decide_cbv

theorem cbk_pucS11 : cbdP pucS11 = 538831753084662080831 := by
  unfold pucS11
  try simp only [callD, cbdP, tblP_inc, tblP_pmc, bPmcP_eq, bIncTight_eq, cbk_pucS12]
  try decide_cbv

theorem cbk_pucS10 : cbdP pucS10 = 538831753084662080831 := by
  unfold pucS10
  try simp only [callD, cbdP, tblP_inc, tblP_pmc, bPmcP_eq, bIncTight_eq, cbk_pucS11]
  try decide_cbv

theorem cbk_pucS9 : cbdP pucS9 = 538831753084662080831 := by
  unfold pucS9
  try simp only [callD, cbdP, tblP_inc, tblP_pmc, bPmcP_eq, bIncTight_eq, cbk_pucS10]
  try decide_cbv

theorem cbk_pucS8 : cbdP pucS8 = 538831753094325757265 := by
  unfold pucS8
  try simp only [callD, cbdP, tblP_inc, tblP_pmc, bPmcP_eq, bIncTight_eq, cbk_pucS9]
  try decide_cbv

theorem cbk_pucS7 : cbdP pucS7 = 538831753094325757265 := by
  unfold pucS7
  try simp only [callD, cbdP, tblP_inc, tblP_pmc, bPmcP_eq, bIncTight_eq, cbk_pucS8]
  try decide_cbv

theorem cbk_pucS6 : cbdP pucS6 = 538831753094325757265 := by
  unfold pucS6
  try simp only [callD, cbdP, tblP_inc, tblP_pmc, bPmcP_eq, bIncTight_eq, cbk_pucS7]
  try decide_cbv

theorem cbk_pucS5 : cbdP pucS5 = 538831753094325757265 := by
  unfold pucS5
  try simp only [callD, cbdP, tblP_inc, tblP_pmc, bPmcP_eq, bIncTight_eq, cbk_pucS6]
  try decide_cbv

theorem cbk_pucS4 : cbdP pucS4 = 538831753094325757265 := by
  unfold pucS4
  try simp only [callD, cbdP, tblP_inc, tblP_pmc, bPmcP_eq, bIncTight_eq, cbk_pucS5]
  try decide_cbv

theorem cbk_pucS3 : cbdP pucS3 = 538831753094325757265 := by
  unfold pucS3
  try simp only [callD, cbdP, tblP_inc, tblP_pmc, bPmcP_eq, bIncTight_eq, cbk_pucS4]
  try decide_cbv

theorem cbk_pucS2 : cbdP pucS2 = 538831753103989433699 := by
  unfold pucS2
  try simp only [callD, cbdP, tblP_inc, tblP_pmc, bPmcP_eq, bIncTight_eq, cbk_pucS3]
  try decide_cbv

theorem cbk_pucS1 : cbdP pucS1 = 538831758664778798520 := by
  unfold pucS1
  try simp only [callD, cbdP, tblP_inc, tblP_pmc, bPmcP_eq, bIncTight_eq, cbk_pucS2]
  try decide_cbv

theorem cbk_pucS0 : cbdP pucS0 = 538831758664778798628 := by
  unfold pucS0
  try simp only [callD, cbdP, tblP_inc, tblP_pmc, bPmcP_eq, bIncTight_eq, cbk_pucS1]
  try decide_cbv

def bPucLit : Nat := 538831758664778798628

theorem bPuc_eq : bPuc = bPucLit := by
  unfold bPuc bPucLit pucBody
  exact cbk_pucS0

/-- **`HypPucCost σ B` for the literal `B = bPucLit`.** -/
theorem hypPucCost_lit : Eb.HypPucCost σ bPucLit := bPuc_eq ▸ hypPucCost

end InitECandidate.Solver.MemSafe.Puc

#print axioms InitECandidate.Solver.MemSafe.Puc.hypPucCost_lit
