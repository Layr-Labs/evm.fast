import InitECandidate.Solver.Bnm.Tl
import InitECandidate.Solver.AddrDec.Logs
import InitECandidate.Solver.CallLd.Walk

/-!
# `encode_logs`: the topic loop bounded by the memory domain

The record body of `encode_logs` (`ldBody log p i 8 elRest`) walked statement by statement (`CallLd.costS` over
the primitive table), the topic loop `while j < nt { w = rlp_encode_bytes(t, topics + 32 j, 32); t = t + w; … }`
by `Bnm.cost_while_tl` (`2 ^ 35 + 9` iterations, was `2 ^ 64 + 1`).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Bnm
open Flapjack Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

def tbE (g : MlS) : Option Nat := InitECandidate.Solver.Tight.primBase.1.lookup g

theorem tbE_sound {σ : Type} : TblSound σ guestCtx tbE := (InitECandidate.Solver.Tight.primBase_sound (σ := σ)).1

section
variable {σ : Type}
def elS4 : ProgHOL 64 :=
  ProgHOL.assign .local (nm "r") (ExpHOL.op .add [ExpHOL.var .local (nm "r"), ExpHOL.var .local (nm "w")])

def elS12 : ProgHOL 64 :=
  ProgHOL.call (some (some (.local, (nm "w")), none)) (nm "rlp_encode_bytes") [ExpHOL.var .local (nm "t"), ExpHOL.op .add [ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "log"), (cw 8)]), ExpHOL.panop .mul [ExpHOL.var .local (nm "j"), (cw 32)]], (cw 32)]

def elS14 : ProgHOL 64 :=
  ProgHOL.assign .local (nm "t") (ExpHOL.op .add [ExpHOL.var .local (nm "t"), ExpHOL.var .local (nm "w")])

def elS15 : ProgHOL 64 :=
  ProgHOL.assign .local (nm "j") (ExpHOL.op .add [ExpHOL.var .local (nm "j"), (cw 1)])

def elS13 : ProgHOL 64 :=
  ProgHOL.seq elS14 elS15

def elS11 : ProgHOL 64 :=
  ProgHOL.seq elS12 elS13

def elS10 : ProgHOL 64 :=
  ProgHOL.while (ExpHOL.cmp .less (ExpHOL.var .local (nm "j")) (ExpHOL.var .local (nm "nt"))) elS11

def elS17 : ProgHOL 64 :=
  ProgHOL.call (some (some (.local, (nm "w")), none)) (nm "rlp_finish_list") [ExpHOL.var .local (nm "tstart"), ExpHOL.var .local (nm "t")]

def elS19 : ProgHOL 64 :=
  ProgHOL.assign .local (nm "r") (ExpHOL.op .add [ExpHOL.var .local (nm "tstart"), ExpHOL.var .local (nm "w")])

def elS21 : ProgHOL 64 :=
  ProgHOL.call (some (some (.local, (nm "w")), none)) (nm "rlp_encode_bytes") [ExpHOL.var .local (nm "r"), ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "log"), (cw 24)]), ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "log"), (cw 32)])]

def elS23 : ProgHOL 64 :=
  ProgHOL.assign .local (nm "r") (ExpHOL.op .add [ExpHOL.var .local (nm "r"), ExpHOL.var .local (nm "w")])

def elS25 : ProgHOL 64 :=
  ProgHOL.call (some (some (.local, (nm "w")), none)) (nm "rlp_finish_list") [ExpHOL.var .local (nm "q"), ExpHOL.var .local (nm "r")]

def elS27 : ProgHOL 64 :=
  ProgHOL.assign .local (nm "q") (ExpHOL.op .add [ExpHOL.var .local (nm "q"), ExpHOL.var .local (nm "w")])

def elS28 : ProgHOL 64 :=
  ProgHOL.assign .local (nm "i") (ExpHOL.op .add [ExpHOL.var .local (nm "i"), (cw 1)])

def elS26 : ProgHOL 64 :=
  ProgHOL.seq elS27 elS28

def elS24 : ProgHOL 64 :=
  ProgHOL.seq elS25 elS26

def elS22 : ProgHOL 64 :=
  ProgHOL.seq elS23 elS24

def elS20 : ProgHOL 64 :=
  ProgHOL.seq elS21 elS22

def elS18 : ProgHOL 64 :=
  ProgHOL.seq elS19 elS20

def elS16 : ProgHOL 64 :=
  ProgHOL.seq elS17 elS18

def elS9 : ProgHOL 64 :=
  ProgHOL.seq elS10 elS16

def elS8 : ProgHOL 64 :=
  ProgHOL.dec (nm "j") .one ((cw 0)) elS9

def elS7 : ProgHOL 64 :=
  ProgHOL.dec (nm "nt") .one (ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "log"), (cw 16)])) elS8

def elS6 : ProgHOL 64 :=
  ProgHOL.dec (nm "t") .one (ExpHOL.op .add [ExpHOL.var .local (nm "r"), (cw 9)]) elS7

def elS5 : ProgHOL 64 :=
  ProgHOL.dec (nm "tstart") .one (ExpHOL.var .local (nm "r")) elS6

def elS3 : ProgHOL 64 :=
  ProgHOL.seq elS4 elS5

def elS2 : ProgHOL 64 :=
  ProgHOL.decCall (nm "w") .one (nm "rlp_encode_bytes") [ExpHOL.var .local (nm "r"), ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "log"), (cw 0)]), (cw 20)] elS3

def elS1 : ProgHOL 64 :=
  ProgHOL.dec (nm "r") .one (ExpHOL.op .add [ExpHOL.var .local (nm "q"), (cw 9)]) elS2

def elS0 : ProgHOL 64 :=
  ProgHOL.dec (nm "log") .one (ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "p"), ExpHOL.panop .mul [ExpHOL.var .local (nm "i"), (cw 8)]])) elS1

theorem elS4_c : CallLd.costS tbE elS4 = some 0 := by decide_cbv

theorem elS12_c : CallLd.costS tbE elS12 = some 110680464442257309707 := by decide_cbv

theorem elS14_c : CallLd.costS tbE elS14 = some 0 := by decide_cbv

theorem elS15_c : CallLd.costS tbE elS15 = some 0 := by decide_cbv

theorem elS13_c : CallLd.costS tbE elS13 = some 0 := by
  rw [elS13]; simp only [CallLd.costS, elS14_c, elS15_c]; all_goals decide_cbv

theorem elS11_c : CallLd.costS tbE elS11 = some 110680464442257309707 := by
  rw [elS11]; simp only [CallLd.costS, elS12_c, elS13_c]; all_goals decide_cbv

theorem elS17_c : CallLd.costS tbE elS17 = some 129127208515966861328 := by decide_cbv

theorem elS19_c : CallLd.costS tbE elS19 = some 0 := by decide_cbv

theorem elS21_c : CallLd.costS tbE elS21 = some 110680464442257309707 := by decide_cbv

theorem elS23_c : CallLd.costS tbE elS23 = some 0 := by decide_cbv

theorem elS25_c : CallLd.costS tbE elS25 = some 129127208515966861328 := by decide_cbv

theorem elS27_c : CallLd.costS tbE elS27 = some 0 := by decide_cbv

theorem elS28_c : CallLd.costS tbE elS28 = some 0 := by decide_cbv

theorem elS26_c : CallLd.costS tbE elS26 = some 0 := by
  rw [elS26]; simp only [CallLd.costS, elS27_c, elS28_c]; all_goals decide_cbv

theorem elS24_c : CallLd.costS tbE elS24 = some 129127208515966861328 := by
  rw [elS24]; simp only [CallLd.costS, elS25_c, elS26_c]; all_goals decide_cbv

theorem elS22_c : CallLd.costS tbE elS22 = some 129127208515966861328 := by
  rw [elS22]; simp only [CallLd.costS, elS23_c, elS24_c]; all_goals decide_cbv

theorem elS20_c : CallLd.costS tbE elS20 = some 239807672958224171035 := by
  rw [elS20]; simp only [CallLd.costS, elS21_c, elS22_c]; all_goals decide_cbv

theorem elS18_c : CallLd.costS tbE elS18 = some 239807672958224171035 := by
  rw [elS18]; simp only [CallLd.costS, elS19_c, elS20_c]; all_goals decide_cbv

theorem elS16_c : CallLd.costS tbE elS16 = some 368934881474191032363 := by
  rw [elS16]; simp only [CallLd.costS, elS17_c, elS18_c]; all_goals decide_cbv

theorem elS10_cost : Cost σ guestCtx elS10 ((2 ^ 35 + 9) * (110680464442257309707 + 1)) :=
  cost_while_tl (src := ExpHOL.op .add [ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "log"), (cw 8)]), ExpHOL.panop .mul [ExpHOL.var .local (nm "j"), (cw 32)]]) (CallLd.costS_sound tbE_sound elS11 _ elS11_c)

theorem elS9_cost : Cost σ guestCtx elS9 3802951802049747266356933296279 := cost_seq elS10_cost (CallLd.costS_sound tbE_sound elS16 _ elS16_c)

theorem elS8_cost : Cost σ guestCtx elS8 3802951802049747266356933296279 := cost_dec elS9_cost

theorem elS7_cost : Cost σ guestCtx elS7 3802951802049747266356933296279 := cost_dec elS8_cost

theorem elS6_cost : Cost σ guestCtx elS6 3802951802049747266356933296279 := cost_dec elS7_cost

theorem elS5_cost : Cost σ guestCtx elS5 3802951802049747266356933296279 := cost_dec elS6_cost

theorem elS3_cost : Cost σ guestCtx elS3 3802951802049747266356933296279 := cost_seq (CallLd.costS_sound tbE_sound elS4 _ elS4_c) elS5_cost

theorem elS2_cost : Cost σ guestCtx elS2 3802951802160427730799190605986 := cost_decCall (tbE_sound (nm "rlp_encode_bytes") 110680464442257309706 (by decide_cbv)) elS3_cost

theorem elS1_cost : Cost σ guestCtx elS1 3802951802160427730799190605986 := cost_dec elS2_cost

theorem elS0_cost : Cost σ guestCtx elS0 3802951802160427730799190605986 := cost_dec elS1_cost

-- root elS0 price 3802951802160427730799190605986

abbrev elOuterPrice2 : Nat := 3802951802160427730799190605986

theorem el_ld_cost2 : Cost σ guestCtx (AddrDec.ldBody (nm "log") (nm "p") (nm "i") 8 AddrDec.elRest) elOuterPrice2 :=
  elS0_cost

#print axioms el_ld_cost2

abbrev elPrice2 : Nat := (2 ^ 35 + 9) * (elOuterPrice2 + 1) + (1 + 129127208515966861327 + 0)

theorem el_cost2 : CalleeCost σ guestCtx (nm "encode_logs") elPrice2 := by
  intro vs actual callee rs lookup
  obtain ⟨ps, hc⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, AddrDec.code_el] at hc
  have body : actual = AddrDec.elBody := (congrArg (fun entry => entry.2.1) (Option.some.inj hc)).symm
  rw [body]
  unfold AddrDec.elBody
  exact cost_dec (cost_dec (cost_dec (cost_dec (cost_seq
    (AddrDec.cost_while_ld (by decide) (by decide) el_ld_cost2 AddrDec.el_steps AddrDec.el_keeps)
    (cost_decCall (calleeCost_of_tbl (Shards.finalState_sound_guest (σ := σ)).1 (by rfl))
      (cost_return _))))))

#print axioms el_cost2

end
end InitECandidate.Solver.Bnm
