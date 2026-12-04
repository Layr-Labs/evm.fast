import InitECandidate.Solver.CallLd.HpBody
import InitECandidate.Solver.CallLd.Walk2
import InitECandidate.Solver.CallLd.SszLit

/-! The walk `costS` over the body of `htr_payload`, statement by statement. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.CallLd
open Flapjack Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

def tbP (g : MlS) : Option Nat := sszLit.1.lookup g

theorem tbP_sound {σ : Type} : TblSound σ guestCtx tbP := (sszLit_sound (σ := σ)).1

theorem hpc_23 : costS2 tbP hpS23 = some 184615014693121166425218 := by
  rw [hpS23]
  simp only [costS2]
  all_goals decide_cbv

theorem hpc_22 : costS2 tbP hpS22 = some 6343323605321654219931601174929563 := by
  rw [hpS22]
  simp only [costS2, hpc_23]
  all_goals decide_cbv

theorem hpc_32 : costS2 tbP hpS32 = some 5534023223487255020362 := by
  rw [hpS32]
  simp only [costS2]
  all_goals decide_cbv

theorem hpc_31 : costS2 tbP hpS31 = some 190147590131264284093552487570851 := by
  rw [hpS31]
  simp only [costS2, hpc_32]
  all_goals decide_cbv

theorem hpc_40 : costS2 tbP hpS40 = some 1 := by
  rw [hpS40]
  simp only [costS2]
  all_goals decide_cbv

theorem hpc_39 : costS2 tbP hpS39 = some 184633461436919998069812 := by
  rw [hpS39]
  simp only [costS2, hpc_40]
  all_goals decide_cbv

theorem hpc_38 : costS2 tbP hpS38 = some 184633461437194875976831 := by
  rw [hpS38]
  simp only [costS2, hpc_39]
  all_goals decide_cbv

theorem hpc_37 : costS2 tbP hpS37 = some 369248476130316042402049 := by
  rw [hpS37]
  simp only [costS2, hpc_38]
  all_goals decide_cbv

theorem hpc_36 : costS2 tbP hpS36 = some 369248476130590920309068 := by
  rw [hpS36]
  simp only [costS2, hpc_37]
  all_goals decide_cbv

theorem hpc_35 : costS2 tbP hpS35 = some 369248476130865798216087 := by
  rw [hpS35]
  simp only [costS2, hpc_36]
  all_goals decide_cbv

theorem hpc_34 : costS2 tbP hpS34 = some 369248476130865798216088 := by
  rw [hpS34]
  simp only [costS2, hpc_35]
  all_goals decide_cbv

theorem hpc_33 : costS2 tbP hpS33 = some 553863490823712086734281 := by
  rw [hpS33]
  simp only [costS2, hpc_34]
  all_goals decide_cbv

theorem hpc_30 : costS2 tbP hpS30 = some 190147590685127774917264574305132 := by
  rw [hpS30]
  simp only [costS2, hpc_31, hpc_33]
  all_goals decide_cbv

theorem hpc_29 : costS2 tbP hpS29 = some 190147590685127774917264574305132 := by
  rw [hpS29]
  simp only [costS2, hpc_30]
  all_goals decide_cbv

theorem hpc_28 : costS2 tbP hpS28 = some 190147590685127774917264574305135 := by
  rw [hpS28]
  simp only [costS2, hpc_29]
  all_goals decide_cbv

theorem hpc_27 : costS2 tbP hpS27 = some 190147590685127774917264574305135 := by
  rw [hpS27]
  simp only [costS2, hpc_28]
  all_goals decide_cbv

theorem hpc_26 : costS2 tbP hpS26 = some 190147590685127774917264574305135 := by
  rw [hpS26]
  simp only [costS2, hpc_27]
  all_goals decide_cbv

theorem hpc_25 : costS2 tbP hpS25 = some 190147590685127774917264574305136 := by
  rw [hpS25]
  simp only [costS2, hpc_26]
  all_goals decide_cbv

theorem hpc_24 : costS2 tbP hpS24 = some 190147590869742789610110862823329 := by
  rw [hpS24]
  simp only [costS2, hpc_25]
  all_goals decide_cbv

theorem hpc_21 : costS2 tbP hpS21 = some 6533471196191397009541712037752892 := by
  rw [hpS21]
  simp only [costS2, hpc_22, hpc_24]
  all_goals decide_cbv

theorem hpc_20 : costS2 tbP hpS20 = some 6533471196191397009541712037752892 := by
  rw [hpS20]
  simp only [costS2, hpc_21]
  all_goals decide_cbv

theorem hpc_19 : costS2 tbP hpS19 = some 6533471196191397009541712037752895 := by
  rw [hpS19]
  simp only [costS2, hpc_20]
  all_goals decide_cbv

theorem hpc_18 : costS2 tbP hpS18 = some 6533471196191397009541712037752896 := by
  rw [hpS18]
  simp only [costS2, hpc_19]
  all_goals decide_cbv

theorem hpc_17 : costS2 tbP hpS17 = some 6533471196191397009541712037752896 := by
  rw [hpS17]
  simp only [costS2, hpc_18]
  all_goals decide_cbv

theorem hpc_16 : costS2 tbP hpS16 = some 6533471196191397009541712037752896 := by
  rw [hpS16]
  simp only [costS2, hpc_17]
  all_goals decide_cbv

theorem hpc_15 : costS2 tbP hpS15 = some 6533471196191397009541849476706405 := by
  rw [hpS15]
  simp only [costS2, hpc_16]
  all_goals decide_cbv

theorem hpc_14 : costS2 tbP hpS14 = some 6533471196191397009541986915659914 := by
  rw [hpS14]
  simp only [costS2, hpc_15]
  all_goals decide_cbv

theorem hpc_13 : costS2 tbP hpS13 = some 6533471196194164021153455665263081 := by
  rw [hpS13]
  simp only [costS2, hpc_14]
  all_goals decide_cbv

theorem hpc_12 : costS2 tbP hpS12 = some 6533471196194164021153730543170100 := by
  rw [hpS12]
  simp only [costS2, hpc_13]
  all_goals decide_cbv

theorem hpc_11 : costS2 tbP hpS11 = some 6533471196194164021154005421077119 := by
  rw [hpS11]
  simp only [costS2, hpc_12]
  all_goals decide_cbv

theorem hpc_10 : costS2 tbP hpS10 = some 6533471196194164021154280298984138 := by
  rw [hpS10]
  simp only [costS2, hpc_11]
  all_goals decide_cbv

theorem hpc_9 : costS2 tbP hpS9 = some 6533471196194164021154555176891157 := by
  rw [hpS9]
  simp only [costS2, hpc_10]
  all_goals decide_cbv

theorem hpc_8 : costS2 tbP hpS8 = some 6533471196194164021154692615844666 := by
  rw [hpS8]
  simp only [costS2, hpc_9]
  all_goals decide_cbv

theorem hpc_7 : costS2 tbP hpS7 = some 6533471196196931032766298804401337 := by
  rw [hpS7]
  simp only [costS2, hpc_8]
  all_goals decide_cbv

theorem hpc_6 : costS2 tbP hpS6 = some 6533471196196931032766436243354846 := by
  rw [hpS6]
  simp only [costS2, hpc_7]
  all_goals decide_cbv

theorem hpc_5 : costS2 tbP hpS5 = some 6533471196196931032766573682308355 := by
  rw [hpS5]
  simp only [costS2, hpc_6]
  all_goals decide_cbv

theorem hpc_4 : costS2 tbP hpS4 = some 6533471196199698044378179870865026 := by
  rw [hpS4]
  simp only [costS2, hpc_5]
  all_goals decide_cbv

theorem hpc_3 : costS2 tbP hpS3 = some 6533471196199698044378317309818535 := by
  rw [hpS3]
  simp only [costS2, hpc_4]
  all_goals decide_cbv

theorem hpc_2 : costS2 tbP hpS2 = some 6533471196199698044378317309818538 := by
  rw [hpS2]
  simp only [costS2, hpc_3]
  all_goals decide_cbv

theorem hpc_1 : costS2 tbP hpS1 = some 6533471196199698044378317309818539 := by
  rw [hpS1]
  simp only [costS2, hpc_2]
  all_goals decide_cbv

theorem hpc_0 : costS2 tbP hpS0 = some 6533471196199698044378317309818539 := by
  rw [hpS0]
  simp only [costS2, hpc_1]
  all_goals decide_cbv

abbrev hpPrice : Nat := 6533471196199698044378317309818539

theorem hp_cost {σ : Type} : CalleeCost σ guestCtx (nm "htr_payload") hpPrice := by
  intro vs actual callee rs lookup
  obtain ⟨ps, h⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_hpB] at h
  have : actual = hpS0 := (congrArg (fun entry => entry.2.1) (Option.some.inj h)).symm
  rw [this]
  exact costS2_sound tbP_sound _ _ hpc_0

#print axioms hp_cost

end InitECandidate.Solver.CallLd
