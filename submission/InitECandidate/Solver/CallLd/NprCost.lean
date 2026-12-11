import InitECandidate.Solver.CallLd.NprBody
import InitECandidate.Solver.CallLd.HpCost
import InitECandidate.Solver.CallLd.RlHit

/-! The walk over `htr_new_payload_request`, with the new `htr_payload` price in front of the table. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.CallLd
open Flapjack Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

def tbN (g : MlS) : Option Nat :=
  ((nm "htr_payload", hpPrice) :: (nm "htr_requests", 59421123112941689717870265737051) :: sszLit.1).lookup g

theorem tbN_sound {σ : Type} : TblSound σ guestCtx tbN := by
  intro g B hg
  unfold tbN at hg
  rw [List.lookup_cons] at hg
  split at hg
  · rename_i h
    have hg' : g = nm "htr_payload" := by simpa using h
    subst hg'; cases hg; exact hp_cost
  · rw [List.lookup_cons] at hg
    split at hg
    · rename_i h
      have hg' : g = nm "htr_requests" := by simpa using h
      subst hg'; cases hg; exact RlHit.rq_cost2
    · exact tbP_sound g B hg

theorem nrc_7 : costS tbN nrS7 = some 1 := by
  rw [nrS7]
  simp only [costS]
  all_goals decide_cbv

theorem nrc_6 : costS tbN nrS6 = some 2767011611056432742629 := by
  rw [nrS6]
  simp only [costS, nrc_7]
  all_goals decide_cbv

theorem nrc_5 : costS tbN nrS5 = some 59421123115708701328926698479681 := by
  rw [nrS5]
  simp only [costS, nrc_6]
  all_goals decide_cbv

theorem nrc_4 : costS tbN nrS4 = some 59421123115708701329064137433190 := by
  rw [nrS4]
  simp only [costS, nrc_5]
  all_goals decide_cbv

theorem nrc_3 : costS tbN nrS3 = some 59421123300323716021910425951383 := by
  rw [nrS3]
  simp only [costS, nrc_4]
  all_goals decide_cbv

theorem nrc_2 : costS tbN nrS2 = some 461820961846204340035453058241697 := by
  rw [nrS2]
  simp only [costS, nrc_3]
  all_goals decide_cbv

theorem nrc_1 : costS tbN nrS1 = some 461820961846204340035453058241700 := by
  rw [nrS1]
  simp only [costS, nrc_2]
  all_goals decide_cbv

theorem nrc_0 : costS tbN nrS0 = some 461820961846204340035453058241701 := by
  rw [nrS0]
  simp only [costS, nrc_1]
  all_goals decide_cbv

abbrev nprPrice : Nat := 461820961846204340035453058241701

theorem npr_cost {σ : Type} : CalleeCost σ guestCtx (nm "htr_new_payload_request") nprPrice := by
  intro vs actual callee rs lookup
  obtain ⟨ps, h⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_nrB] at h
  have : actual = nrS0 := (congrArg (fun entry => entry.2.1) (Option.some.inj h)).symm
  rw [this]
  exact costS_sound tbN_sound _ _ nrc_0

#print axioms npr_cost

end InitECandidate.Solver.CallLd
