import InitECandidate.Solver.Pair.PcCost

/-! `pre_alt_bn128_pairing_check`, walked over the opcode-replay prices with the new
`bn254_pairing_check` price (`Pair.pc_cost`) in front. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Pair
open Flapjack Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

def ppS5 : ProgHOL 64 :=
  ProgHOL.ite (ExpHOL.cmp .notEqual (ExpHOL.rfield 1 (ExpHOL.var .local (nm "qr"))) ((cw 0))) (ProgHOL.raise (nm "EvmErr") ((cw 4))) (ProgHOL.skip)

def ppS8 : ProgHOL 64 :=
  ProgHOL.ite (ExpHOL.cmp .equal (ExpHOL.var .local (nm "res")) ((cw 2))) (ProgHOL.raise (nm "EvmErr") ((cw 4))) (ProgHOL.skip)

def ppS13 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.store (ExpHOL.op .add [ExpHOL.var .global (nm "ev"), (cw 128)]) ((cw 32))) (ProgHOL.return ((cw 0)))

def ppS12 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.store (ExpHOL.op .add [ExpHOL.var .global (nm "ev"), (cw 120)]) (ExpHOL.var .local (nm "out"))) ppS13

def ppS11 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.storeByte (ExpHOL.op .add [ExpHOL.var .local (nm "out"), (cw 31)]) (ExpHOL.var .local (nm "res"))) ppS12

def ppS10 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "memzero") [ExpHOL.var .local (nm "out"), (cw 32)]) ppS11

def ppS9 : ProgHOL 64 :=
  ProgHOL.decCall (nm "out") .one (nm "alloc") [(cw 32)] ppS10

def ppS7 : ProgHOL 64 :=
  ProgHOL.seq ppS8 ppS9

def ppS6 : ProgHOL 64 :=
  ProgHOL.decCall (nm "res") .one (nm "bn254_pairing_check") [ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "msg"), (cw 88)]), ExpHOL.rfield 0 (ExpHOL.var .local (nm "qr"))] ppS7

def ppS4 : ProgHOL 64 :=
  ProgHOL.seq ppS5 ppS6

def ppS3 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "charge_gas") [ExpHOL.op .add [ExpHOL.panop .mul [(cw 34000), ExpHOL.rfield 0 (ExpHOL.var .local (nm "qr"))], (cw 45000)]]) ppS4

def ppS2 : ProgHOL 64 :=
  ProgHOL.decCall (nm "qr") (ShapeHOL.comb [ShapeHOL.one, ShapeHOL.one]) (nm "udivmod") [ExpHOL.var .local (nm "n"), (cw 192)] ppS3

def ppS1 : ProgHOL 64 :=
  ProgHOL.dec (nm "n") .one (ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "msg"), (cw 96)])) ppS2

def ppS0 : ProgHOL 64 :=
  ProgHOL.dec (nm "msg") .one (ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .global (nm "ev"), (cw 112)])) ppS1

def ppBody : ProgHOL 64 := ppS0

theorem code_pp : guestCode (nm "pre_alt_bn128_pairing_check") = some ([], ppBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_pre_alt_bn128_pairing_check =
      (nm "pre_alt_bn128_pairing_check", [], ppBody, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 694) (by decide)) ⟨_, rfl⟩ h

def tbD (g : MlS) : Option Nat := ((nm "bn254_pairing_check", pcPrice) :: Band.DispPrices.prices).lookup g

theorem tbD_sound {σ : Type} : TblSound σ guestCtx tbD := by
  intro g B hg
  unfold tbD at hg
  rw [List.lookup_cons] at hg
  split at hg
  · rename_i h
    have hg' : g = nm "bn254_pairing_check" := by simpa using h
    subst hg'; cases hg; exact pc_cost
  · exact tbC_sound g B hg



abbrev ppPrice : Nat := 204516624054656178365491159252759436679496


theorem ppS5_c : CallLd.costS tbD ppS5 = some 0 := by decide_cbv

theorem ppS8_c : CallLd.costS tbD ppS8 = some 0 := by decide_cbv

theorem ppS13_c : CallLd.costS tbD ppS13 = some 0 := by decide_cbv

theorem ppS12_c : CallLd.costS tbD ppS12 = some 0 := by
  rw [ppS12]; simp only [CallLd.costS, ppS13_c]; all_goals decide_cbv

theorem ppS11_c : CallLd.costS tbD ppS11 = some 0 := by
  rw [ppS11]; simp only [CallLd.costS, ppS12_c]; all_goals decide_cbv

theorem ppS10_c : CallLd.costS tbD ppS10 = some 73786976294838206469 := by
  rw [ppS10]; simp only [CallLd.costS, ppS11_c]; all_goals decide_cbv

theorem ppS9_c : CallLd.costS tbD ppS9 = some 73786976294838206472 := by
  rw [ppS9]; simp only [CallLd.costS, ppS10_c]; all_goals decide_cbv

theorem ppS7_c : CallLd.costS tbD ppS7 = some 73786976294838206472 := by
  rw [ppS7]; simp only [CallLd.costS, ppS8_c, ppS9_c]; all_goals decide_cbv

theorem ppS6_c : CallLd.costS tbD ppS6 = some 204516624054656178365472712508685727127876 := by
  rw [ppS6]; simp only [CallLd.costS, ppS7_c]; all_goals decide_cbv

theorem ppS4_c : CallLd.costS tbD ppS4 = some 204516624054656178365472712508685727127876 := by
  rw [ppS4]; simp only [CallLd.costS, ppS5_c, ppS6_c]; all_goals decide_cbv

theorem ppS3_c : CallLd.costS tbD ppS3 = some 204516624054656178365472712508685727127877 := by
  rw [ppS3]; simp only [CallLd.costS, ppS4_c]; all_goals decide_cbv

theorem ppS2_c : CallLd.costS tbD ppS2 = some 204516624054656178365491159252759436679496 := by
  rw [ppS2]; simp only [CallLd.costS, ppS3_c]; all_goals decide_cbv

theorem ppS1_c : CallLd.costS tbD ppS1 = some 204516624054656178365491159252759436679496 := by
  rw [ppS1]; simp only [CallLd.costS, ppS2_c]; all_goals decide_cbv

theorem ppS0_c : CallLd.costS tbD ppS0 = some 204516624054656178365491159252759436679496 := by
  rw [ppS0]; simp only [CallLd.costS, ppS1_c]; all_goals decide_cbv

theorem pp_walk : CallLd.costS tbD ppBody = some ppPrice := ppS0_c

theorem pp_cost {σ : Type} : CalleeCost σ guestCtx (nm "pre_alt_bn128_pairing_check") ppPrice := by
  intro vs actual callee rs lookup
  obtain ⟨ps, h⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_pp] at h
  have : actual = ppBody := (congrArg (fun entry => entry.2.1) (Option.some.inj h)).symm
  rw [this]
  exact CallLd.costS_sound tbD_sound _ _ pp_walk

#print axioms pp_cost

end InitECandidate.Solver.Pair
