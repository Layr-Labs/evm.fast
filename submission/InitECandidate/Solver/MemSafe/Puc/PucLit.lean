import InitECandidate.Solver.MemSafe.Puc.CFinal
import InitECandidate.Solver.MemSafe.Puc.ShardsEco
import InitECandidate.Solver.MemSafe.PtC.ShardsSome
import InitECandidate.Solver.MemSafe.PtC.HFind23Lit

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000
set_option linter.unusedSimpArgs false

namespace InitECandidate.Solver.MemSafe.Puc
variable {σ : Type}
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types

def bPmcPLit : Nat := 507334898978528485603

theorem bPmcP_eq : bPmcP = bPmcPLit := rfl

theorem bIncTight_eq : InitECandidate.Solver.Tight2.bIncTight = 1174230720503859995 := by
  decide +kernel

private theorem tblP_of_hFind23 {f : MlS} {v : Nat}
    (hs : (Shards.finalState.1.lookup f).isSome = true)
    (hne : f ≠ nm "ext_code_of")
    (hh : InitECandidate.Solver.Walk.hFind23 f = some v) :
    tblP f = v := by
  obtain ⟨B, hB⟩ := Option.isSome_iff_exists.mp hs
  rw [tblP.eq_def, hB]
  dsimp only [ovP, List.lookup]
  rw [beq_eq_false_iff_ne.mpr hne]
  dsimp only
  rw [hh]

private theorem tblP_ext_code_of : tblP (nm "ext_code_of") = 5560789364820 := by
  obtain ⟨B, hB⟩ := Option.isSome_iff_exists.mp eco_shards_isSome
  rw [tblP.eq_def, hB]
  dsimp only [ovP, List.lookup]
  rw [beq_self_eq_true]

private theorem tblP_alloc : tblP (nm "alloc") = 2 :=
  tblP_of_hFind23 (List.all_eq_true.mp PtC.all_shards_isSome (nm "alloc") (by decide)) (by decide)
    (beq_iff_eq.mp (List.all_eq_true.mp PtC.all_hFind23 (nm "alloc", 2) (by decide)))

private theorem tblP_memcpy : tblP (nm "memcpy") = 9663676429 :=
  tblP_of_hFind23 (List.all_eq_true.mp PtC.all_shards_isSome (nm "memcpy") (by decide)) (by decide)
    (beq_iff_eq.mp (List.all_eq_true.mp PtC.all_hFind23 (nm "memcpy", 9663676429) (by decide)))

private theorem tblP_scratch_release : tblP (nm "scratch_release") = 0 :=
  tblP_of_hFind23 (List.all_eq_true.mp PtC.all_shards_isSome (nm "scratch_release") (by decide)) (by decide)
    (beq_iff_eq.mp (List.all_eq_true.mp PtC.all_hFind23 (nm "scratch_release", 0) (by decide)))

private theorem tblP_frame_mem_release : tblP (nm "frame_mem_release") = 0 :=
  tblP_of_hFind23 (List.all_eq_true.mp PtC.all_shards_isSome (nm "frame_mem_release") (by decide)) (by decide)
    (beq_iff_eq.mp (List.all_eq_true.mp PtC.all_hFind23 (nm "frame_mem_release", 0) (by decide)))

private theorem tblP_htab_new : tblP (nm "htab_new") = 12 :=
  tblP_of_hFind23 (List.all_eq_true.mp PtC.all_shards_isSome (nm "htab_new") (by decide)) (by decide)
    (beq_iff_eq.mp (List.all_eq_true.mp PtC.all_hFind23 (nm "htab_new", 12) (by decide)))

private theorem tblP_msg_new : tblP (nm "msg_new") = 9663676433 :=
  tblP_of_hFind23 (List.all_eq_true.mp PtC.all_shards_isSome (nm "msg_new") (by decide)) (by decide)
    (beq_iff_eq.mp (List.all_eq_true.mp PtC.all_hFind23 (nm "msg_new", 9663676433) (by decide)))

private theorem tblP_te_new : tblP (nm "te_new") = 9663676433 :=
  tblP_of_hFind23 (List.all_eq_true.mp PtC.all_shards_isSome (nm "te_new") (by decide)) (by decide)
    (beq_iff_eq.mp (List.all_eq_true.mp PtC.all_hFind23 (nm "te_new", 9663676433) (by decide)))

private theorem tblP_state_fresh_tx : tblP (nm "state_fresh_tx") = 107 :=
  tblP_of_hFind23 (List.all_eq_true.mp PtC.all_shards_isSome (nm "state_fresh_tx") (by decide)) (by decide)
    (beq_iff_eq.mp (List.all_eq_true.mp PtC.all_hFind23 (nm "state_fresh_tx", 107) (by decide)))

private theorem cf_skip : (Wg.costFin .skip).getD 0 = 0 := by simp only [Wg.costFin, costA, Option.getD]
private theorem cf_store (a e : ExpHOL 64) : (Wg.costFin (.store a e)).getD 0 = 0 := by simp only [Wg.costFin, costA, Option.getD]
private theorem cf_return (e : ExpHOL 64) : (Wg.costFin (.return e)).getD 0 = 0 := by simp only [Wg.costFin, costA, Option.getD]

theorem cbk_pucC : cbdP pucC = 2 := by
  rw [pucC]
  simp only [callD, cbdP, cf_skip, cf_store, cf_return, tblP_scratch_release, tblP_frame_mem_release]

theorem cbk_pucD : cbdP pucD = 9663676433 := by
  rw [pucD]
  simp only [callD, cbdP, cf_skip, cf_store, cf_return, tblP_alloc, tblP_memcpy]

theorem cbk_pucB : cbdP pucB = 9663676433 := by
  rw [pucB]
  simp only [cbdP, cf_skip, cbk_pucD]
  decide

theorem cbk_pucA : cbdP pucA = 9663676435 := by
  rw [pucA]
  simp only [cbdP, cbk_pucB, cbk_pucC]

theorem cbk_pucS31 : cbdP pucS31 = 0 := by
  rw [pucS31]
  simp only [cbdP, cf_return]

theorem cbk_pucS30 : cbdP pucS30 = 9663676435 := by
  rw [pucS30]
  simp only [cbdP, cf_skip, cbk_pucA, cbk_pucS31]
  decide

theorem cbk_pucS29 : cbdP pucS29 = 9663676435 := by
  rw [pucS29]
  simp only [cbdP, cbk_pucS30]

theorem cbk_pucS28 : cbdP pucS28 = 1174230730167536431 := by
  rw [pucS28]
  simp only [callD, cbdP, tblP_inc, bIncTight_eq, cbk_pucS29]

theorem cbk_pucS27 : cbdP pucS27 = 1174230730167536431 := by
  rw [pucS27]
  simp only [cbdP, cf_skip, cbk_pucS28]

theorem cbk_pucS26 : cbdP pucS26 = 508509129708696022035 := by
  rw [pucS26]
  simp only [cbdP, tblP_pmc, bPmcP_eq, bPmcPLit, cbk_pucS27]

theorem cbk_pucS25 : cbdP pucS25 = 508509129708696022035 := by
  rw [pucS25]
  simp only [cbdP, cf_skip, cbk_pucS26]

theorem cbk_pucS24 : cbdP pucS24 = 508509129708696022035 := by
  rw [pucS24]
  simp only [cbdP, cf_store, cbk_pucS25]

theorem cbk_pucS23 : cbdP pucS23 = 508509129708696022048 := by
  rw [pucS23]
  simp only [cbdP, tblP_htab_new, cbk_pucS24]

theorem cbk_pucS22 : cbdP pucS22 = 508509129708696022048 := by
  rw [pucS22]
  simp only [cbdP, cf_store, cbk_pucS23]

theorem cbk_pucS21 : cbdP pucS21 = 508509129708696022061 := by
  rw [pucS21]
  simp only [cbdP, tblP_htab_new, cbk_pucS22]

theorem cbk_pucS20 : cbdP pucS20 = 508509129708696022061 := by
  rw [pucS20]
  simp only [cbdP, cf_store, cbk_pucS21]

theorem cbk_pucS19 : cbdP pucS19 = 508509129708696022061 := by
  rw [pucS19]
  simp only [cbdP, cf_store, cbk_pucS20]

theorem cbk_pucS18 : cbdP pucS18 = 508509129708696022061 := by
  rw [pucS18]
  simp only [cbdP, cf_store, cbk_pucS19]

theorem cbk_pucS17 : cbdP pucS17 = 508509129708696022061 := by
  rw [pucS17]
  simp only [cbdP, cf_store, cbk_pucS18]

theorem cbk_pucS16 : cbdP pucS16 = 508509129708696022061 := by
  rw [pucS16]
  simp only [cbdP, cf_store, cbk_pucS17]

theorem cbk_pucS15 : cbdP pucS15 = 508509129708696022061 := by
  rw [pucS15]
  simp only [cbdP, cf_store, cbk_pucS16]

theorem cbk_pucS14 : cbdP pucS14 = 508509129708696022061 := by
  rw [pucS14]
  simp only [cbdP, cf_store, cbk_pucS15]

theorem cbk_pucS13 : cbdP pucS13 = 508509129708696022061 := by
  rw [pucS13]
  simp only [cbdP, cf_store, cbk_pucS14]

theorem cbk_pucS12 : cbdP pucS12 = 508509129708696022061 := by
  rw [pucS12]
  simp only [cbdP, cf_store, cbk_pucS13]

theorem cbk_pucS11 : cbdP pucS11 = 508509129708696022061 := by
  rw [pucS11]
  simp only [cbdP, cf_store, cbk_pucS12]

theorem cbk_pucS10 : cbdP pucS10 = 508509129708696022061 := by
  rw [pucS10]
  simp only [cbdP, cf_store, cbk_pucS11]

theorem cbk_pucS9 : cbdP pucS9 = 508509129708696022061 := by
  rw [pucS9]
  simp only [cbdP, cf_store, cbk_pucS10]

theorem cbk_pucS8 : cbdP pucS8 = 508509129718359698495 := by
  rw [pucS8]
  simp only [cbdP, tblP_msg_new, cbk_pucS9]

theorem cbk_pucS7 : cbdP pucS7 = 508509129718359698495 := by
  rw [pucS7]
  simp only [cbdP, cf_store, cbk_pucS8]

theorem cbk_pucS6 : cbdP pucS6 = 508509129718359698495 := by
  rw [pucS6]
  simp only [cbdP, cf_store, cbk_pucS7]

theorem cbk_pucS5 : cbdP pucS5 = 508509129718359698495 := by
  rw [pucS5]
  simp only [cbdP, cf_store, cbk_pucS6]

theorem cbk_pucS4 : cbdP pucS4 = 508509129718359698495 := by
  rw [pucS4]
  simp only [cbdP, cf_store, cbk_pucS5]

theorem cbk_pucS3 : cbdP pucS3 = 508509129718359698495 := by
  rw [pucS3]
  simp only [cbdP, cf_store, cbk_pucS4]

theorem cbk_pucS2 : cbdP pucS2 = 508509129728023374929 := by
  rw [pucS2]
  simp only [cbdP, tblP_te_new, cbk_pucS3]

theorem cbk_pucS1 : cbdP pucS1 = 508509135288812739750 := by
  rw [pucS1]
  simp only [cbdP, tblP_ext_code_of, cbk_pucS2]

theorem cbk_pucS0 : cbdP pucS0 = 508509135288812739858 := by
  rw [pucS0]
  simp only [callD, cbdP, tblP_state_fresh_tx, cbk_pucS1]

def bPucLit : Nat := 508509135288812739858

theorem bPuc_eq : bPuc = bPucLit := by
  unfold bPuc bPucLit pucBody
  exact cbk_pucS0

/-- **`HypPucCost σ B` for the literal `B = bPucLit`.** -/
theorem hypPucCost_lit : Eb.HypPucCost σ bPucLit := bPuc_eq ▸ hypPucCost

end InitECandidate.Solver.MemSafe.Puc

#print axioms InitECandidate.Solver.MemSafe.Puc.hypPucCost_lit
