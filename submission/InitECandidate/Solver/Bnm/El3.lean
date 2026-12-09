import InitECandidate.Solver.Bnm.El
import InitECandidate.Solver.Bnm.Al3
import InitECandidate.Solver.Walk.H23A

/-! `Bnm.El` (`encode_logs`'s record body) with `RlpSmall` + stride-divided loops (`cost_while_tl_div` stride 33,
`AddrDec.cost_while_ldK` stride 8): drops `encode_logs` from `2.03 × 10^32` to `~7.56 × 10^22` (`2.7 billion×`). -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Bnm
open Flapjack Flapjack.PanSemStateFiniteExact Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

section
variable {σ : Type}

theorem elS4_cw : CallLd.costS InitECandidate.Solver.Walk.tblH elS4 = some 0 := by decide_cbv

theorem elS11_costw : Cost σ guestCtx elS11 16411 := by
  unfold elS11 elS12 elS13 elS14 elS15
  exact Cost.mono (cost_seq (call_reb_small (by decide) _ (by intro _ _ h; cases h))
    (cost_seq (cost_assign _ _ _) (cost_assign _ _ _))) (by decide)

theorem elS17_cw : CallLd.costS InitECandidate.Solver.Walk.tblH23 elS17 = some 44023414946 := by decide_cbv
theorem elS19_cw : CallLd.costS InitECandidate.Solver.Walk.tblH23 elS19 = some 0 := by decide_cbv
theorem elS21_cw : CallLd.costS InitECandidate.Solver.Walk.tblH23 elS21 = some 44023414877 := by decide_cbv
theorem elS23_cw : CallLd.costS InitECandidate.Solver.Walk.tblH23 elS23 = some 0 := by decide_cbv
theorem elS25_cw : CallLd.costS InitECandidate.Solver.Walk.tblH23 elS25 = some 44023414946 := by decide_cbv
theorem elS27_cw : CallLd.costS InitECandidate.Solver.Walk.tblH23 elS27 = some 0 := by decide_cbv
theorem elS28_cw : CallLd.costS InitECandidate.Solver.Walk.tblH23 elS28 = some 0 := by decide_cbv

theorem elS26_cw : CallLd.costS InitECandidate.Solver.Walk.tblH23 elS26 = some 0 := by
  rw [elS26]; simp only [CallLd.costS, elS27_cw, elS28_cw]; all_goals decide_cbv

theorem elS24_cw : CallLd.costS InitECandidate.Solver.Walk.tblH23 elS24 = some 44023414946 := by
  rw [elS24]; simp only [CallLd.costS, elS25_cw, elS26_cw]; all_goals decide_cbv

theorem elS22_cw : CallLd.costS InitECandidate.Solver.Walk.tblH23 elS22 = some 44023414946 := by
  rw [elS22]; simp only [CallLd.costS, elS23_cw, elS24_cw]; all_goals decide_cbv

theorem elS20_cw : CallLd.costS InitECandidate.Solver.Walk.tblH23 elS20 = some 88046829823 := by
  rw [elS20]; simp only [CallLd.costS, elS21_cw, elS22_cw]; all_goals decide_cbv

theorem elS18_cw : CallLd.costS InitECandidate.Solver.Walk.tblH23 elS18 = some 88046829823 := by
  rw [elS18]; simp only [CallLd.costS, elS19_cw, elS20_cw]; all_goals decide_cbv

theorem elS16_cw : CallLd.costS InitECandidate.Solver.Walk.tblH23 elS16 = some 132070244769 := by
  rw [elS16]; simp only [CallLd.costS, elS17_cw, elS18_cw]; all_goals decide_cbv

abbrev W33 : Nat := (2 ^ 35 + 8 + 32) / 33 + 1

theorem cost_while_tl_div {c : ExpHOL 64} {src : ExpHOL 64} {B : Nat} (hb : Cost σ guestCtx (tlBody src) B) :
    Cost σ guestCtx (.while c (tlBody src)) (W33 * (B + 1)) := by
  obtain ⟨L, hL, ⟨lo, hdom⟩, -, hL35⟩ := guestCtx_bounded
  have hLs : L + alignSlack 64 ≤ 2 ^ 64 := by unfold addrStepMax at hL; omega
  have hsl : alignSlack 64 = 8 := by decide
  refine Cost.mono (AddrDec.cost_while_addrM (fun s => wordLocal s (nm "t")) lo (L + alignSlack 64) 33 33 (by decide)
    (by unfold addrStepMax at hL; omega) hb (fun _ => rfl) ?_) ?_
  · intro t ht hc
    have hnc : NoCont σ (tlBody src) :=
      noCont_seq (noCont_call (fun _ _ _ _ h => by cases h))
        (noCont_seq (noCont_assign _ _ _) (noCont_assign _ _ _))
    have hn : (evaluateHOLFiniteState t (tlBody src)).1 = none := by
      rcases hc with h | h
      · exact h
      · exact absurd h (hnc t)
    obtain ⟨T, h0, hit, h1⟩ := tl_post (σ := σ) src t t ht rfl (by rw [hn]; trivial) hn
    refine ⟨T, by simp [wordLocal, h0], hit_offset hdom hLs hit, 1 + BitVec.ofNat 64 32, by decide, by decide, ?_⟩
    simp [wordLocal, h1]
  · rw [hsl]
    exact Nat.mul_le_mul_right _ (Nat.add_le_add_right (Nat.div_le_div_right (by omega)) 1)

theorem elS10_costw : Cost σ guestCtx elS10 (W33 * (16411 + 1)) :=
  cost_while_tl_div (src := ExpHOL.op .add [ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "log"), (cw 8)]), ExpHOL.panop .mul [ExpHOL.var .local (nm "j"), (cw 32)]]) elS11_costw

abbrev elOuterPrice3 : Nat := 1 + 44023414876 + (0 + (W33 * (16411 + 1) + 132070244769))

theorem elS9_costw : Cost σ guestCtx elS9 (W33 * (16411 + 1) + 132070244769) :=
  cost_seq elS10_costw (CallLd.costS_sound InitECandidate.Solver.Walk.tblH23_sound elS16 _ elS16_cw)

theorem elS8_costw : Cost σ guestCtx elS8 (W33 * (16411 + 1) + 132070244769) := cost_dec elS9_costw
theorem elS7_costw : Cost σ guestCtx elS7 (W33 * (16411 + 1) + 132070244769) := cost_dec elS8_costw
theorem elS6_costw : Cost σ guestCtx elS6 (W33 * (16411 + 1) + 132070244769) := cost_dec elS7_costw
theorem elS5_costw : Cost σ guestCtx elS5 (W33 * (16411 + 1) + 132070244769) := cost_dec elS6_costw

theorem elS3_costw : Cost σ guestCtx elS3 (0 + (W33 * (16411 + 1) + 132070244769)) :=
  cost_seq (CallLd.costS_sound InitECandidate.Solver.Walk.tblH_sound elS4 _ elS4_cw) elS5_costw

theorem elS2_costw : Cost σ guestCtx elS2 elOuterPrice3 :=
  cost_decCall (InitECandidate.Solver.Walk.tblH23_sound (nm "rlp_encode_bytes") 44023414876 (by decide_cbv)) elS3_costw

theorem elS1_costw : Cost σ guestCtx elS1 elOuterPrice3 := cost_dec elS2_costw
theorem elS0_costw : Cost σ guestCtx elS0 elOuterPrice3 := cost_dec elS1_costw

theorem el_ld_cost3 : Cost σ guestCtx (AddrDec.ldBody (nm "log") (nm "p") (nm "i") 8 AddrDec.elRest) elOuterPrice3 :=
  elS0_costw

#print axioms el_ld_cost3

abbrev W8El3 : Nat := (2 ^ 35 + 8 + 7) / 8 + 1

abbrev elPrice3 : Nat := W8El3 * (elOuterPrice3 + 1) + (1 + 44023414945 + 0)

theorem el_cost3 : CalleeCost σ guestCtx (nm "encode_logs") elPrice3 := by
  intro vs actual callee rs lookup
  obtain ⟨ps, hc⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, AddrDec.code_el] at hc
  have body : actual = AddrDec.elBody := (congrArg (fun entry => entry.2.1) (Option.some.inj hc)).symm
  rw [body]
  unfold AddrDec.elBody
  exact cost_dec (cost_dec (cost_dec (cost_dec (cost_seq
    (AddrDec.cost_while_ldK (by decide) (by decide) el_ld_cost3 AddrDec.el_steps AddrDec.el_keeps)
    (cost_decCall (InitECandidate.Solver.Walk.tblH23_sound (nm "rlp_finish_list") 44023414945 (by decide_cbv))
      (cost_return _))))))

#print axioms el_cost3

end
end InitECandidate.Solver.Bnm
