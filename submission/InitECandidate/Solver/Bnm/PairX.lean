import InitECandidate.Solver.Improvements.ScalarMsmPre
import InitECandidate.Solver.Improvements.BlsSmallPair
import InitECandidate.Solver.Improvements.CompactCostReplay
import InitECandidate.Solver.Bnm.DecLoop
import InitECandidate.Solver.CallLd.Walk

/-!
# `bls_pairing_exec`: the pair loop bounded by the memory domain

`while i < k { var d = data + 384 i; ok = g1_decode(d, p); … }`: a completed iteration's `g1_decode` call
returned, so it read `d` (`Bnm.g1d_spec`); `Bnm.cost_while_dl` bounds the loop by `2 ^ 35 + 9` iterations
(was `2 ^ 64 + 1`). The body is walked statement by statement (`CallLd.costS`) over the accepted small price
table of `BlsCompactExec` (copied here with its soundness proof).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Bnm
open Flapjack Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open AcceptedCostOverrideRules

def pxSmall : TblState := ([(nm "pair_accumulate", 70466562361570500692091), (nm "memzero", 73786976294838206468), (nm "fp12_is_one", 295147905179352825887), (nm "fp12_final_exp", 40833884030512616869669955254808638969474), (nm "g2_subgroup_check", 226821165130332648752156), (nm "g2_decode", 147573952589676413830), (nm "g1_subgroup_check", 37926505815546838840861), (nm "heap_release", 0), (nm "g1_decode", 36893488147419103623), (nm "fp12_set_one", 221360928884514619412), (nm "alloc", 2), (nm "heap_mark", 0)], [], [])

theorem pxSmall_sound {σ : Type} : StateSound σ guestCtx pxSmall := by
  unfold pxSmall
  exact (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound stateSound_empty (CompactCostReplay.accepted (f := nm "heap_mark") (B := 0) (by decide_cbv))) (CompactCostReplay.accepted (f := nm "alloc") (B := 2) (by decide_cbv))) (CompactCostReplay.accepted (f := nm "fp12_set_one") (B := 221360928884514619412) (by decide_cbv))) (CompactCostReplay.accepted (f := nm "g1_decode") (B := 36893488147419103623) (by decide_cbv))) (CompactCostReplay.accepted (f := nm "heap_release") (B := 0) (by decide_cbv))) G1Wrappers.subgroup) (CompactCostReplay.accepted (f := nm "g2_decode") (B := 147573952589676413830) (by decide_cbv))) G2Wrappers.subgroup) (CompactCostReplay.accepted (f := nm "fp12_final_exp") (B := 40833884030512616869669955254808638969474) (by decide_cbv))) (CompactCostReplay.accepted (f := nm "fp12_is_one") (B := 295147905179352825887) (by decide_cbv))) (CompactCostReplay.accepted (f := nm "memzero") (B := 73786976294838206468) (by decide_cbv))) BlsCompactPair.pair_cost)

def tbT (g : MlS) : Option Nat := pxSmall.1.lookup g

theorem tbT_sound {σ : Type} : TblSound σ guestCtx tbT := (pxSmall_sound (σ := σ)).1

section
variable {σ : Type}
def prxS5 : ProgHOL 64 :=
  ProgHOL.call (some (none, none)) (nm "fp12_set_one") [ExpHOL.var .local (nm "acc")]

def prxS14 : ProgHOL 64 :=
  ProgHOL.call (some (none, none)) (nm "heap_release") [ExpHOL.var .local (nm "mark")]

def prxS15 : ProgHOL 64 :=
  ProgHOL.return ((cw 1))

def prxS13 : ProgHOL 64 :=
  ProgHOL.seq prxS14 prxS15

def prxS16 : ProgHOL 64 :=
  ProgHOL.skip

def prxS12 : ProgHOL 64 :=
  ProgHOL.ite (ExpHOL.cmp .equal (ExpHOL.var .local (nm "ok")) ((cw 0))) prxS13 prxS16

def prxS21 : ProgHOL 64 :=
  ProgHOL.call (some (none, none)) (nm "heap_release") [ExpHOL.var .local (nm "mark")]

def prxS22 : ProgHOL 64 :=
  ProgHOL.return ((cw 1))

def prxS20 : ProgHOL 64 :=
  ProgHOL.seq prxS21 prxS22

def prxS23 : ProgHOL 64 :=
  ProgHOL.skip

def prxS19 : ProgHOL 64 :=
  ProgHOL.ite (ExpHOL.cmp .equal (ExpHOL.var .local (nm "sg")) ((cw 0))) prxS20 prxS23

def prxS25 : ProgHOL 64 :=
  ProgHOL.call (some (some (.local, (nm "ok")), none)) (nm "g2_decode") [ExpHOL.op .add [ExpHOL.var .local (nm "d"), (cw 128)], ExpHOL.var .local (nm "q")]

def prxS29 : ProgHOL 64 :=
  ProgHOL.call (some (none, none)) (nm "heap_release") [ExpHOL.var .local (nm "mark")]

def prxS30 : ProgHOL 64 :=
  ProgHOL.return ((cw 1))

def prxS28 : ProgHOL 64 :=
  ProgHOL.seq prxS29 prxS30

def prxS31 : ProgHOL 64 :=
  ProgHOL.skip

def prxS27 : ProgHOL 64 :=
  ProgHOL.ite (ExpHOL.cmp .equal (ExpHOL.var .local (nm "ok")) ((cw 0))) prxS28 prxS31

def prxS33 : ProgHOL 64 :=
  ProgHOL.call (some (some (.local, (nm "sg")), none)) (nm "g2_subgroup_check") [ExpHOL.var .local (nm "q")]

def prxS37 : ProgHOL 64 :=
  ProgHOL.call (some (none, none)) (nm "heap_release") [ExpHOL.var .local (nm "mark")]

def prxS38 : ProgHOL 64 :=
  ProgHOL.return ((cw 1))

def prxS36 : ProgHOL 64 :=
  ProgHOL.seq prxS37 prxS38

def prxS39 : ProgHOL 64 :=
  ProgHOL.skip

def prxS35 : ProgHOL 64 :=
  ProgHOL.ite (ExpHOL.cmp .equal (ExpHOL.var .local (nm "sg")) ((cw 0))) prxS36 prxS39

def prxS41 : ProgHOL 64 :=
  ProgHOL.call (some (none, none)) (nm "pair_accumulate") [ExpHOL.var .local (nm "acc"), ExpHOL.var .local (nm "p"), ExpHOL.var .local (nm "q")]

def prxS42 : ProgHOL 64 :=
  ProgHOL.assign .local (nm "i") (ExpHOL.op .add [ExpHOL.var .local (nm "i"), (cw 1)])

def prxS40 : ProgHOL 64 :=
  ProgHOL.seq prxS41 prxS42

def prxS34 : ProgHOL 64 :=
  ProgHOL.seq prxS35 prxS40

def prxS32 : ProgHOL 64 :=
  ProgHOL.seq prxS33 prxS34

def prxS26 : ProgHOL 64 :=
  ProgHOL.seq prxS27 prxS32

def prxS24 : ProgHOL 64 :=
  ProgHOL.seq prxS25 prxS26

def prxS18 : ProgHOL 64 :=
  ProgHOL.seq prxS19 prxS24

def prxS17 : ProgHOL 64 :=
  ProgHOL.decCall (nm "sg") .one (nm "g1_subgroup_check") [ExpHOL.var .local (nm "p")] prxS18

def prxS11 : ProgHOL 64 :=
  ProgHOL.seq prxS12 prxS17

def prxS10 : ProgHOL 64 :=
  ProgHOL.decCall (nm "ok") .one (nm "g1_decode") [ExpHOL.var .local (nm "d"), ExpHOL.var .local (nm "p")] prxS11

def prxS9 : ProgHOL 64 :=
  ProgHOL.dec (nm "d") .one (ExpHOL.op .add [ExpHOL.var .local (nm "data"), ExpHOL.panop .mul [ExpHOL.var .local (nm "i"), (cw 384)]]) prxS10

def prxS8 : ProgHOL 64 :=
  ProgHOL.while (ExpHOL.cmp .less (ExpHOL.var .local (nm "i")) (ExpHOL.var .local (nm "k"))) prxS9

def prxS44 : ProgHOL 64 :=
  ProgHOL.call (some (none, none)) (nm "fp12_final_exp") [ExpHOL.var .local (nm "acc"), ExpHOL.var .local (nm "acc")]

def prxS47 : ProgHOL 64 :=
  ProgHOL.call (some (none, none)) (nm "memzero") [ExpHOL.var .local (nm "out"), (cw 32)]

def prxS49 : ProgHOL 64 :=
  ProgHOL.storeByte (ExpHOL.op .add [ExpHOL.var .local (nm "out"), (cw 31)]) (ExpHOL.var .local (nm "one"))

def prxS51 : ProgHOL 64 :=
  ProgHOL.call (some (none, none)) (nm "heap_release") [ExpHOL.var .local (nm "mark")]

def prxS52 : ProgHOL 64 :=
  ProgHOL.return ((cw 0))

def prxS50 : ProgHOL 64 :=
  ProgHOL.seq prxS51 prxS52

def prxS48 : ProgHOL 64 :=
  ProgHOL.seq prxS49 prxS50

def prxS46 : ProgHOL 64 :=
  ProgHOL.seq prxS47 prxS48

def prxS45 : ProgHOL 64 :=
  ProgHOL.decCall (nm "one") .one (nm "fp12_is_one") [ExpHOL.var .local (nm "acc")] prxS46

def prxS43 : ProgHOL 64 :=
  ProgHOL.seq prxS44 prxS45

def prxS7 : ProgHOL 64 :=
  ProgHOL.seq prxS8 prxS43

def prxS6 : ProgHOL 64 :=
  ProgHOL.dec (nm "i") .one ((cw 0)) prxS7

def prxS4 : ProgHOL 64 :=
  ProgHOL.seq prxS5 prxS6

def prxS3 : ProgHOL 64 :=
  ProgHOL.decCall (nm "acc") .one (nm "alloc") [(cw 576)] prxS4

def prxS2 : ProgHOL 64 :=
  ProgHOL.decCall (nm "q") .one (nm "alloc") [(cw 288)] prxS3

def prxS1 : ProgHOL 64 :=
  ProgHOL.decCall (nm "p") .one (nm "alloc") [(cw 144)] prxS2

def prxS0 : ProgHOL 64 :=
  ProgHOL.decCall (nm "mark") .one (nm "heap_mark") [] prxS1

theorem prxS5_c : CallLd.costS tbT prxS5 = some 221360928884514619413 := by decide_cbv

theorem prxS14_c : CallLd.costS tbT prxS14 = some 1 := by decide_cbv

theorem prxS15_c : CallLd.costS tbT prxS15 = some 0 := by decide_cbv

theorem prxS13_c : CallLd.costS tbT prxS13 = some 1 := by
  rw [prxS13]; simp only [CallLd.costS, prxS14_c, prxS15_c]; all_goals decide_cbv

theorem prxS16_c : CallLd.costS tbT prxS16 = some 0 := by decide_cbv

theorem prxS12_c : CallLd.costS tbT prxS12 = some 1 := by decide_cbv

theorem prxS21_c : CallLd.costS tbT prxS21 = some 1 := by decide_cbv

theorem prxS22_c : CallLd.costS tbT prxS22 = some 0 := by decide_cbv

theorem prxS20_c : CallLd.costS tbT prxS20 = some 1 := by
  rw [prxS20]; simp only [CallLd.costS, prxS21_c, prxS22_c]; all_goals decide_cbv

theorem prxS23_c : CallLd.costS tbT prxS23 = some 0 := by decide_cbv

theorem prxS19_c : CallLd.costS tbT prxS19 = some 1 := by decide_cbv

theorem prxS25_c : CallLd.costS tbT prxS25 = some 147573952589676413831 := by decide_cbv

theorem prxS29_c : CallLd.costS tbT prxS29 = some 1 := by decide_cbv

theorem prxS30_c : CallLd.costS tbT prxS30 = some 0 := by decide_cbv

theorem prxS28_c : CallLd.costS tbT prxS28 = some 1 := by
  rw [prxS28]; simp only [CallLd.costS, prxS29_c, prxS30_c]; all_goals decide_cbv

theorem prxS31_c : CallLd.costS tbT prxS31 = some 0 := by decide_cbv

theorem prxS27_c : CallLd.costS tbT prxS27 = some 1 := by decide_cbv

theorem prxS33_c : CallLd.costS tbT prxS33 = some 226821165130332648752157 := by decide_cbv

theorem prxS37_c : CallLd.costS tbT prxS37 = some 1 := by decide_cbv

theorem prxS38_c : CallLd.costS tbT prxS38 = some 0 := by decide_cbv

theorem prxS36_c : CallLd.costS tbT prxS36 = some 1 := by
  rw [prxS36]; simp only [CallLd.costS, prxS37_c, prxS38_c]; all_goals decide_cbv

theorem prxS39_c : CallLd.costS tbT prxS39 = some 0 := by decide_cbv

theorem prxS35_c : CallLd.costS tbT prxS35 = some 1 := by decide_cbv

theorem prxS41_c : CallLd.costS tbT prxS41 = some 70466562361570500692092 := by decide_cbv

theorem prxS42_c : CallLd.costS tbT prxS42 = some 0 := by decide_cbv

theorem prxS40_c : CallLd.costS tbT prxS40 = some 70466562361570500692092 := by
  rw [prxS40]; simp only [CallLd.costS, prxS41_c, prxS42_c]; all_goals decide_cbv

theorem prxS34_c : CallLd.costS tbT prxS34 = some 70466562361570500692093 := by
  rw [prxS34]; simp only [CallLd.costS, prxS35_c, prxS40_c]; all_goals decide_cbv

theorem prxS32_c : CallLd.costS tbT prxS32 = some 297287727491903149444250 := by
  rw [prxS32]; simp only [CallLd.costS, prxS33_c, prxS34_c]; all_goals decide_cbv

theorem prxS26_c : CallLd.costS tbT prxS26 = some 297287727491903149444251 := by
  rw [prxS26]; simp only [CallLd.costS, prxS27_c, prxS32_c]; all_goals decide_cbv

theorem prxS24_c : CallLd.costS tbT prxS24 = some 297435301444492825858082 := by
  rw [prxS24]; simp only [CallLd.costS, prxS25_c, prxS26_c]; all_goals decide_cbv

theorem prxS18_c : CallLd.costS tbT prxS18 = some 297435301444492825858083 := by
  rw [prxS18]; simp only [CallLd.costS, prxS19_c, prxS24_c]; all_goals decide_cbv

theorem prxS17_c : CallLd.costS tbT prxS17 = some 335361807260039664698945 := by
  rw [prxS17]; simp only [CallLd.costS, prxS18_c]; all_goals decide_cbv

theorem prxS11_c : CallLd.costS tbT prxS11 = some 335361807260039664698946 := by
  rw [prxS11]; simp only [CallLd.costS, prxS12_c, prxS17_c]; all_goals decide_cbv

theorem prxS10_c : CallLd.costS tbT prxS10 = some 335398700748187083802570 := by
  rw [prxS10]; simp only [CallLd.costS, prxS11_c]; all_goals decide_cbv

theorem prxS9_c : CallLd.costS tbT prxS9 = some 335398700748187083802570 := by
  rw [prxS9]; simp only [CallLd.costS, prxS10_c]; all_goals decide_cbv

theorem prxS44_c : CallLd.costS tbT prxS44 = some 40833884030512616869669955254808638969475 := by decide_cbv

theorem prxS47_c : CallLd.costS tbT prxS47 = some 73786976294838206469 := by decide_cbv

theorem prxS49_c : CallLd.costS tbT prxS49 = some 0 := by decide_cbv

theorem prxS51_c : CallLd.costS tbT prxS51 = some 1 := by decide_cbv

theorem prxS52_c : CallLd.costS tbT prxS52 = some 0 := by decide_cbv

theorem prxS50_c : CallLd.costS tbT prxS50 = some 1 := by
  rw [prxS50]; simp only [CallLd.costS, prxS51_c, prxS52_c]; all_goals decide_cbv

theorem prxS48_c : CallLd.costS tbT prxS48 = some 1 := by
  rw [prxS48]; simp only [CallLd.costS, prxS49_c, prxS50_c]; all_goals decide_cbv

theorem prxS46_c : CallLd.costS tbT prxS46 = some 73786976294838206470 := by
  rw [prxS46]; simp only [CallLd.costS, prxS47_c, prxS48_c]; all_goals decide_cbv

theorem prxS45_c : CallLd.costS tbT prxS45 = some 368934881474191032358 := by
  rw [prxS45]; simp only [CallLd.costS, prxS46_c]; all_goals decide_cbv

theorem prxS43_c : CallLd.costS tbT prxS43 = some 40833884030512616870038890136282830001833 := by
  rw [prxS43]; simp only [CallLd.costS, prxS44_c, prxS45_c]; all_goals decide_cbv

theorem prxS8_cost : Cost σ guestCtx prxS8 ((2 ^ 35 + 9) * (335398700748187083802570 + 1)) :=
  cost_while_dl (d := nm "d") (base := nm "data") (i := nm "i") (K := 384) (ok := nm "ok")
    (f := nm "g1_decode") (args := [ExpHOL.var .local (nm "p")]) (k := prxS11) (g1d_spec guestCtx_code) (by decide) (by decide)
    (by decide) (by decide) (CallLd.costS_sound tbT_sound prxS9 _ prxS9_c) (by decide_cbv) (by decide_cbv)

theorem prxS7_cost : Cost σ guestCtx prxS7 40833895554724226563461246643196709969100 := cost_seq prxS8_cost (CallLd.costS_sound tbT_sound prxS43 _ prxS43_c)

theorem prxS6_cost : Cost σ guestCtx prxS6 40833895554724226563461246643196709969100 := cost_dec prxS7_cost

theorem prxS4_cost : Cost σ guestCtx prxS4 40833895554724226563682607572081224588513 := cost_seq (CallLd.costS_sound tbT_sound prxS5 _ prxS5_c) prxS6_cost

theorem prxS3_cost : Cost σ guestCtx prxS3 40833895554724226563682607572081224588516 := cost_decCall (tbT_sound (nm "alloc") 2 (by decide_cbv)) prxS4_cost

theorem prxS2_cost : Cost σ guestCtx prxS2 40833895554724226563682607572081224588519 := cost_decCall (tbT_sound (nm "alloc") 2 (by decide_cbv)) prxS3_cost

theorem prxS1_cost : Cost σ guestCtx prxS1 40833895554724226563682607572081224588522 := cost_decCall (tbT_sound (nm "alloc") 2 (by decide_cbv)) prxS2_cost

theorem prxS0_cost : Cost σ guestCtx prxS0 40833895554724226563682607572081224588523 := cost_decCall (tbT_sound (nm "heap_mark") 0 (by decide_cbv)) prxS1_cost

theorem code_prxS : guestCode (nm "bls_pairing_exec") = some ([(nm "data", .one), (nm "k", .one), (nm "out", .one)], prxS0, .one) := by
  have h : fnEntry Guest.Software.guestFn_bls_pairing_exec = (nm "bls_pairing_exec", [(nm "data", .one), (nm "k", .one), (nm "out", .one)], prxS0, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 806) (by decide)) ⟨_, rfl⟩ h

-- root prxS0 price 40833895554724226563682607572081224588523

abbrev pxPrice : Nat := 40833895554724226563682607572081224588523

theorem px_cost : CalleeCost σ guestCtx (nm "bls_pairing_exec") pxPrice := by
  intro vs actual callee rs lookup
  obtain ⟨ps, h⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_prxS] at h
  have : actual = prxS0 := (congrArg (fun entry => entry.2.1) (Option.some.inj h)).symm
  rw [this]
  exact prxS0_cost

#print axioms px_cost

end
end InitECandidate.Solver.Bnm
