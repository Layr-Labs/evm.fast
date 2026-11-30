import InitECandidate.Solver.CallLd.HpBody
import InitECandidate.Solver.CallLd.Walk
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

theorem hpc_23 : costS tbP hpS23 = some 95073795042057203108463629043934 := by
  rw [hpS23]
  simp only [costS]
  all_goals decide_cbv

theorem hpc_22 : costS tbP hpS22 = some 3266710724153605210675161448369585238593495 := by
  rw [hpS22]
  simp only [costS, hpc_23]
  all_goals decide_cbv

theorem hpc_32 : costS tbP hpS32 = some 5534023223487255020362 := by
  rw [hpS32]
  simp only [costS]
  all_goals decide_cbv

theorem hpc_31 : costS tbP hpS31 = some 102084710101634551064661598737088934576971 := by
  rw [hpS31]
  simp only [costS, hpc_32]
  all_goals decide_cbv

theorem hpc_40 : costS tbP hpS40 = some 1 := by
  rw [hpS40]
  simp only [costS]
  all_goals decide_cbv

theorem hpc_39 : costS tbP hpS39 = some 95073795042075649852262460688528 := by
  rw [hpS39]
  simp only [costS, hpc_40]
  all_goals decide_cbv

theorem hpc_38 : costS tbP hpS38 = some 95073795042075649852537338595547 := by
  rw [hpS38]
  simp only [costS, hpc_39]
  all_goals decide_cbv

theorem hpc_37 : costS tbP hpS37 = some 190147590084132852961000967639481 := by
  rw [hpS37]
  simp only [costS, hpc_38]
  all_goals decide_cbv

theorem hpc_36 : costS tbP hpS36 = some 190147590084132852961275845546500 := by
  rw [hpS36]
  simp only [costS, hpc_37]
  all_goals decide_cbv

theorem hpc_35 : costS tbP hpS35 = some 190147590084132852961550723453519 := by
  rw [hpS35]
  simp only [costS, hpc_36]
  all_goals decide_cbv

theorem hpc_34 : costS tbP hpS34 = some 190147590084132852961550723453520 := by
  rw [hpS34]
  simp only [costS, hpc_35]
  all_goals decide_cbv

theorem hpc_33 : costS tbP hpS33 = some 285221385126190056069739474590429 := by
  rw [hpS33]
  simp only [costS, hpc_34]
  all_goals decide_cbv

theorem hpc_30 : costS tbP hpS30 = some 102084710386855936190851654806828409167400 := by
  rw [hpS30]
  simp only [costS, hpc_31, hpc_33]
  all_goals decide_cbv

theorem hpc_29 : costS tbP hpS29 = some 102084710386855936190851654806828409167400 := by
  rw [hpS29]
  simp only [costS, hpc_30]
  all_goals decide_cbv

theorem hpc_28 : costS tbP hpS28 = some 102084710386855936190851654806828409167403 := by
  rw [hpS28]
  simp only [costS, hpc_29]
  all_goals decide_cbv

theorem hpc_27 : costS tbP hpS27 = some 102084710386855936190851654806828409167403 := by
  rw [hpS27]
  simp only [costS, hpc_28]
  all_goals decide_cbv

theorem hpc_26 : costS tbP hpS26 = some 102084710386855936190851654806828409167403 := by
  rw [hpS26]
  simp only [costS, hpc_27]
  all_goals decide_cbv

theorem hpc_25 : costS tbP hpS25 = some 102084710386855936190851654806828409167404 := by
  rw [hpS25]
  simp only [costS, hpc_26]
  all_goals decide_cbv

theorem hpc_24 : costS tbP hpS24 = some 102084710481929731232908857915017160304313 := by
  rw [hpS24]
  simp only [costS, hpc_25]
  all_goals decide_cbv

theorem hpc_21 : costS tbP hpS21 = some 3368795434635534941908070306284602398897808 := by
  rw [hpS21]
  simp only [costS, hpc_22, hpc_24]
  all_goals decide_cbv

theorem hpc_20 : costS tbP hpS20 = some 3368795434635534941908070306284602398897808 := by
  rw [hpS20]
  simp only [costS, hpc_21]
  all_goals decide_cbv

theorem hpc_19 : costS tbP hpS19 = some 3368795434635534941908070306284602398897811 := by
  rw [hpS19]
  simp only [costS, hpc_20]
  all_goals decide_cbv

theorem hpc_18 : costS tbP hpS18 = some 3368795434635534941908070306284602398897812 := by
  rw [hpS18]
  simp only [costS, hpc_19]
  all_goals decide_cbv

theorem hpc_17 : costS tbP hpS17 = some 3368795434635534941908070306284602398897812 := by
  rw [hpS17]
  simp only [costS, hpc_18]
  all_goals decide_cbv

theorem hpc_16 : costS tbP hpS16 = some 3368795434635534941908070306284602398897812 := by
  rw [hpS16]
  simp only [costS, hpc_17]
  all_goals decide_cbv

theorem hpc_15 : costS tbP hpS15 = some 3368795434635534941908070306284739837851321 := by
  rw [hpS15]
  simp only [costS, hpc_16]
  all_goals decide_cbv

theorem hpc_14 : costS tbP hpS14 = some 3368795434635534941908070306284877276804830 := by
  rw [hpS14]
  simp only [costS, hpc_15]
  all_goals decide_cbv

theorem hpc_13 : costS tbP hpS13 = some 3368795434635534941910837317896346026407997 := by
  rw [hpS13]
  simp only [costS, hpc_14]
  all_goals decide_cbv

theorem hpc_12 : costS tbP hpS12 = some 3368795434635534941910837317896620904315016 := by
  rw [hpS12]
  simp only [costS, hpc_13]
  all_goals decide_cbv

theorem hpc_11 : costS tbP hpS11 = some 3368795434635534941910837317896895782222035 := by
  rw [hpS11]
  simp only [costS, hpc_12]
  all_goals decide_cbv

theorem hpc_10 : costS tbP hpS10 = some 3368795434635534941910837317897170660129054 := by
  rw [hpS10]
  simp only [costS, hpc_11]
  all_goals decide_cbv

theorem hpc_9 : costS tbP hpS9 = some 3368795434635534941910837317897445538036073 := by
  rw [hpS9]
  simp only [costS, hpc_10]
  all_goals decide_cbv

theorem hpc_8 : costS tbP hpS8 = some 3368795434635534941910837317897582976989582 := by
  rw [hpS8]
  simp only [costS, hpc_9]
  all_goals decide_cbv

theorem hpc_7 : costS tbP hpS7 = some 3368795434635534941913604329509189165546253 := by
  rw [hpS7]
  simp only [costS, hpc_8]
  all_goals decide_cbv

theorem hpc_6 : costS tbP hpS6 = some 3368795434635534941913604329509326604499762 := by
  rw [hpS6]
  simp only [costS, hpc_7]
  all_goals decide_cbv

theorem hpc_5 : costS tbP hpS5 = some 3368795434635534941913604329509464043453271 := by
  rw [hpS5]
  simp only [costS, hpc_6]
  all_goals decide_cbv

theorem hpc_4 : costS tbP hpS4 = some 3368795434635534941916371341121070232009942 := by
  rw [hpS4]
  simp only [costS, hpc_5]
  all_goals decide_cbv

theorem hpc_3 : costS tbP hpS3 = some 3368795434635534941916371341121207670963451 := by
  rw [hpS3]
  simp only [costS, hpc_4]
  all_goals decide_cbv

theorem hpc_2 : costS tbP hpS2 = some 3368795434635534941916371341121207670963454 := by
  rw [hpS2]
  simp only [costS, hpc_3]
  all_goals decide_cbv

theorem hpc_1 : costS tbP hpS1 = some 3368795434635534941916371341121207670963455 := by
  rw [hpS1]
  simp only [costS, hpc_2]
  all_goals decide_cbv

theorem hpc_0 : costS tbP hpS0 = some 3368795434635534941916371341121207670963455 := by
  rw [hpS0]
  simp only [costS, hpc_1]
  all_goals decide_cbv

abbrev hpPrice : Nat := 3368795434635534941916371341121207670963455

theorem hp_cost {σ : Type} : CalleeCost σ guestCtx (nm "htr_payload") hpPrice := by
  intro vs actual callee rs lookup
  obtain ⟨ps, h⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_hpB] at h
  have : actual = hpS0 := (congrArg (fun entry => entry.2.1) (Option.some.inj h)).symm
  rw [this]
  exact costS_sound tbP_sound _ _ hpc_0

#print axioms hp_cost

end InitECandidate.Solver.CallLd
