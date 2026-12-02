import InitECandidate.Solver.Bnm.El
import InitECandidate.Solver.Walk.HFind

/-! `Bnm.El` (`encode_logs`'s record body, topic loop by `cost_while_tl`) with the statements priced by the walk table
(`Walk.tblH`) instead of the primitive table: `rlp_encode_bytes` `1.1 × 10^20 → 1.7 × 10^11` per topic / data item. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Bnm
open Flapjack Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

section
variable {σ : Type}

theorem elS4_cw : CallLd.costS InitECandidate.Solver.Walk.tblH elS4 = some 0 := by decide_cbv

theorem elS12_cw : CallLd.costS InitECandidate.Solver.Walk.tblH elS12 = some 171798691956 := by decide_cbv

theorem elS14_cw : CallLd.costS InitECandidate.Solver.Walk.tblH elS14 = some 0 := by decide_cbv

theorem elS15_cw : CallLd.costS InitECandidate.Solver.Walk.tblH elS15 = some 0 := by decide_cbv

theorem elS13_cw : CallLd.costS InitECandidate.Solver.Walk.tblH elS13 = some 0 := by
  rw [elS13]; simp only [CallLd.costS, elS14_cw, elS15_cw]; all_goals decide_cbv

theorem elS11_cw : CallLd.costS InitECandidate.Solver.Walk.tblH elS11 = some 171798691956 := by
  rw [elS11]; simp only [CallLd.costS, elS12_cw, elS13_cw]; all_goals decide_cbv

theorem elS17_cw : CallLd.costS InitECandidate.Solver.Walk.tblH elS17 = some 171798692025 := by decide_cbv

theorem elS19_cw : CallLd.costS InitECandidate.Solver.Walk.tblH elS19 = some 0 := by decide_cbv

theorem elS21_cw : CallLd.costS InitECandidate.Solver.Walk.tblH elS21 = some 171798691956 := by decide_cbv

theorem elS23_cw : CallLd.costS InitECandidate.Solver.Walk.tblH elS23 = some 0 := by decide_cbv

theorem elS25_cw : CallLd.costS InitECandidate.Solver.Walk.tblH elS25 = some 171798692025 := by decide_cbv

theorem elS27_cw : CallLd.costS InitECandidate.Solver.Walk.tblH elS27 = some 0 := by decide_cbv

theorem elS28_cw : CallLd.costS InitECandidate.Solver.Walk.tblH elS28 = some 0 := by decide_cbv

theorem elS26_cw : CallLd.costS InitECandidate.Solver.Walk.tblH elS26 = some 0 := by
  rw [elS26]; simp only [CallLd.costS, elS27_cw, elS28_cw]; all_goals decide_cbv

theorem elS24_cw : CallLd.costS InitECandidate.Solver.Walk.tblH elS24 = some 171798692025 := by
  rw [elS24]; simp only [CallLd.costS, elS25_cw, elS26_cw]; all_goals decide_cbv

theorem elS22_cw : CallLd.costS InitECandidate.Solver.Walk.tblH elS22 = some 171798692025 := by
  rw [elS22]; simp only [CallLd.costS, elS23_cw, elS24_cw]; all_goals decide_cbv

theorem elS20_cw : CallLd.costS InitECandidate.Solver.Walk.tblH elS20 = some 343597383981 := by
  rw [elS20]; simp only [CallLd.costS, elS21_cw, elS22_cw]; all_goals decide_cbv

theorem elS18_cw : CallLd.costS InitECandidate.Solver.Walk.tblH elS18 = some 343597383981 := by
  rw [elS18]; simp only [CallLd.costS, elS19_cw, elS20_cw]; all_goals decide_cbv

theorem elS16_cw : CallLd.costS InitECandidate.Solver.Walk.tblH elS16 = some 515396076006 := by
  rw [elS16]; simp only [CallLd.costS, elS17_cw, elS18_cw]; all_goals decide_cbv

theorem elS10_costw : Cost σ guestCtx elS10 ((2 ^ 35 + 9) * (171798691956 + 1)) :=
  cost_while_tl (src := ExpHOL.op .add [ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "log"), (cw 8)]), ExpHOL.panop .mul [ExpHOL.var .local (nm "j"), (cw 32)]]) (CallLd.costS_sound InitECandidate.Solver.Walk.tblH_sound elS11 _ elS11_cw)

theorem elS9_costw : Cost σ guestCtx elS9 5902958109668730209795 := cost_seq elS10_costw (CallLd.costS_sound InitECandidate.Solver.Walk.tblH_sound elS16 _ elS16_cw)

theorem elS8_costw : Cost σ guestCtx elS8 5902958109668730209795 := cost_dec elS9_costw

theorem elS7_costw : Cost σ guestCtx elS7 5902958109668730209795 := cost_dec elS8_costw

theorem elS6_costw : Cost σ guestCtx elS6 5902958109668730209795 := cost_dec elS7_costw

theorem elS5_costw : Cost σ guestCtx elS5 5902958109668730209795 := cost_dec elS6_costw

theorem elS3_costw : Cost σ guestCtx elS3 5902958109668730209795 := cost_seq (CallLd.costS_sound InitECandidate.Solver.Walk.tblH_sound elS4 _ elS4_cw) elS5_costw

theorem elS2_costw : Cost σ guestCtx elS2 5902958109840528901751 := cost_decCall (InitECandidate.Solver.Walk.tblH_sound (nm "rlp_encode_bytes") 171798691955 (by decide_cbv)) elS3_costw

theorem elS1_costw : Cost σ guestCtx elS1 5902958109840528901751 := cost_dec elS2_costw

theorem elS0_costw : Cost σ guestCtx elS0 5902958109840528901751 := cost_dec elS1_costw



abbrev elOuterPrice3 : Nat := 5902958109840528901751

theorem el_ld_cost3 : Cost σ guestCtx (AddrDec.ldBody (nm "log") (nm "p") (nm "i") 8 AddrDec.elRest) elOuterPrice3 :=
  elS0_costw

#print axioms el_ld_cost3

abbrev elPrice3 : Nat := (2 ^ 35 + 9) * (elOuterPrice3 + 1) + (1 + 129127208515966861327 + 0)

theorem el_cost3 : CalleeCost σ guestCtx (nm "encode_logs") elPrice3 := by
  intro vs actual callee rs lookup
  obtain ⟨ps, hc⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, AddrDec.code_el] at hc
  have body : actual = AddrDec.elBody := (congrArg (fun entry => entry.2.1) (Option.some.inj hc)).symm
  rw [body]
  unfold AddrDec.elBody
  exact cost_dec (cost_dec (cost_dec (cost_dec (cost_seq
    (AddrDec.cost_while_ld (by decide) (by decide) el_ld_cost3 AddrDec.el_steps AddrDec.el_keeps)
    (cost_decCall (calleeCost_of_tbl (Shards.finalState_sound_guest (σ := σ)).1 (by rfl))
      (cost_return _))))))

#print axioms el_cost3

end
end InitECandidate.Solver.Bnm
