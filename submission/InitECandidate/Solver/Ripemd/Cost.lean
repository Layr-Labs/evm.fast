import InitECandidate.Solver.Ripemd.OrbitT
import InitECandidate.Solver.Tight.Analyzer
import InitECandidate.Solver.Tight.Replay
import InitECandidate.Solver.Improvements.ThirdNamedCostReplay

/-!
# `ripemd160`: the block loop has period `2^58`

`while n >=+ i + 64 { ripemd160_block(rmd_h, p + i); i = i + 64 }` steps `i` by `64`, so in a good run it makes at
most `2^58` iterations (`cost_while_orbitA_T`, `orbit64`), instead of the `2^64` of the generic orbit rule.
The rest of the body is priced by the tight analyzer.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Ripemd
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open AcceptedCostOverrideRules

variable {σ : Type}

def rBody : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.store (ExpHOL.var .global (nm "rmd_h")) ((cw 1732584193))) (ProgHOL.seq (ProgHOL.store (ExpHOL.op .add [ExpHOL.var .global (nm "rmd_h"), (cw 8)]) ((cw 4023233417))) (ProgHOL.seq (ProgHOL.store (ExpHOL.op .add [ExpHOL.var .global (nm "rmd_h"), (cw 16)]) ((cw 2562383102))) (ProgHOL.seq (ProgHOL.store (ExpHOL.op .add [ExpHOL.var .global (nm "rmd_h"), (cw 24)]) ((cw 271733878))) (ProgHOL.seq (ProgHOL.store (ExpHOL.op .add [ExpHOL.var .global (nm "rmd_h"), (cw 32)]) ((cw 3285377520))) (ProgHOL.dec (nm "i") .one ((cw 0)) (ProgHOL.seq (ProgHOL.while (ExpHOL.cmp .notLower (ExpHOL.var .local (nm "n")) (ExpHOL.op .add [ExpHOL.var .local (nm "i"), (cw 64)])) (ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "ripemd160_block") [ExpHOL.var .global (nm "rmd_h"), ExpHOL.op .add [ExpHOL.var .local (nm "p"), ExpHOL.var .local (nm "i")]]) (ProgHOL.assign .local (nm "i") (ExpHOL.op .add [ExpHOL.var .local (nm "i"), (cw 64)])))) (ProgHOL.dec (nm "rem") .one (ExpHOL.op .sub [ExpHOL.var .local (nm "n"), ExpHOL.var .local (nm "i")]) (ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "memzero") [ExpHOL.var .global (nm "rmd_pad"), (cw 128)]) (ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "memcpy") [ExpHOL.var .global (nm "rmd_pad"), ExpHOL.op .add [ExpHOL.var .local (nm "p"), ExpHOL.var .local (nm "i")], ExpHOL.var .local (nm "rem")]) (ProgHOL.seq (ProgHOL.storeByte (ExpHOL.op .add [ExpHOL.var .global (nm "rmd_pad"), ExpHOL.var .local (nm "rem")]) ((cw 128))) (ProgHOL.dec (nm "total") .one ((cw 64)) (ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .notLower (ExpHOL.var .local (nm "rem")) ((cw 56))) (ProgHOL.assign .local (nm "total") ((cw 128))) (ProgHOL.skip)) (ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "st_le64") [ExpHOL.op .sub [ExpHOL.op .add [ExpHOL.var .global (nm "rmd_pad"), ExpHOL.var .local (nm "total")], (cw 8)], ExpHOL.shift .lsl (ExpHOL.var .local (nm "n")) ((cw 3))]) (ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "ripemd160_block") [ExpHOL.var .global (nm "rmd_h"), ExpHOL.var .global (nm "rmd_pad")]) (ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .equal (ExpHOL.var .local (nm "total")) ((cw 128))) (ProgHOL.call (some (none, none)) (nm "ripemd160_block") [ExpHOL.var .global (nm "rmd_h"), ExpHOL.op .add [ExpHOL.var .global (nm "rmd_pad"), (cw 64)]]) (ProgHOL.skip)) (ProgHOL.seq (ProgHOL.assign .local (nm "i") ((cw 0))) (ProgHOL.seq (ProgHOL.while (ExpHOL.cmp .less (ExpHOL.var .local (nm "i")) ((cw 5))) (ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "st_le32") [ExpHOL.op .add [ExpHOL.var .local (nm "out"), ExpHOL.panop .mul [ExpHOL.var .local (nm "i"), (cw 4)]], ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .global (nm "rmd_h"), ExpHOL.panop .mul [ExpHOL.var .local (nm "i"), (cw 8)]])]) (ProgHOL.assign .local (nm "i") (ExpHOL.op .add [ExpHOL.var .local (nm "i"), (cw 1)])))) (ProgHOL.return ((cw 0))))))))))))))))))))

def fst : ProgHOL 64 → ProgHOL 64 | .seq a _ => a | p => p
def snd : ProgHOL 64 → ProgHOL 64 | .seq _ b => b | p => p
def decB : ProgHOL 64 → ProgHOL 64 | .dec _ _ _ b => b | p => p
def wb : ProgHOL 64 → ProgHOL 64 | .while _ b => b | p => p
def S1 := fst rBody
def S2 := fst (snd rBody)
def S3 := fst (snd (snd rBody))
def S4 := fst (snd (snd (snd rBody)))
def S5 := fst (snd (snd (snd (snd rBody))))
def D := snd (snd (snd (snd (snd rBody))))
def LP := fst (decB D)
def REST := snd (decB D)
def LB := wb LP

theorem eBody : rBody = .seq S1 (.seq S2 (.seq S3 (.seq S4 (.seq S5 (.dec (nm "i") .one (cw 0) (.seq
    (.while (.cmp .notLower (.var .local (nm "n")) (.op .add [.var .local (nm "i"), .const (BitVec.ofNat 64 64)])) LB)
    REST)))))) := rfl

theorem leaf {p : ProgHOL 64} {B : Nat} (h : InitECandidate.Solver.Tight.costFinP p = some B) : Cost σ guestCtx p B :=
  InitECandidate.Solver.Tight.cost_guest_costAP h

theorem loop_cost : Cost σ guestCtx (.while (.cmp .notLower (.var .local (nm "n"))
    (.op .add [.var .local (nm "i"), .const (BitVec.ofNat 64 64)])) LB) ((2 ^ 58 + 1) * (110680464442257309703 + 1)) := by
  obtain ⟨-, hef, -⟩ := Shards.finalState_sound_guest (σ := σ)
  exact cost_while_orbitA_T (2 ^ 58) (by decide) orbit64 (leaf (by decide_cbv)) hef
    (by decide_cbv) (by decide_cbv) (by decide_cbv)

abbrev rP : Nat := 0 + (0 + (0 + (0 + (0 + ((2 ^ 58 + 1) * (110680464442257309703 + 1) + 258254417306811629661)))))

theorem body_cost : Cost σ guestCtx rBody rP := by
  rw [eBody]
  exact cost_seq (leaf (by decide_cbv)) (cost_seq (leaf (by decide_cbv)) (cost_seq (leaf (by decide_cbv))
    (cost_seq (leaf (by decide_cbv)) (cost_seq (leaf (by decide_cbv)) (cost_dec (cost_seq loop_cost (leaf (by decide_cbv))))))))

theorem code_r : guestCode (nm "ripemd160") = some ([(nm "p", .one), (nm "n", .one), (nm "out", .one)], rBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_ripemd160 = (nm "ripemd160", [(nm "p", .one), (nm "n", .one), (nm "out", .one)], rBody, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 617) (by decide)) ⟨_, rfl⟩ h

theorem r_cost : CalleeCost σ guestCtx (nm "ripemd160") rP := by
  intro vs actual callee rs lookup
  obtain ⟨ps, h⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_r] at h
  have : actual = rBody := (congrArg (fun entry => entry.2.1) (Option.some.inj h)).symm
  rw [this]
  exact body_cost

def state : TblState := ThirdNamedCostReplay.replayNamed ["pre_ripemd160"]
  (overrideCost InitECandidate.Solver.Tight.state (nm "ripemd160") rP)

theorem state_sound : StateSound σ guestCtx state :=
  ThirdNamedCostReplay.replayNamed_sound ["pre_ripemd160"]
    (overrideCost_sound InitECandidate.Solver.Tight.state_sound r_cost)

theorem pre_cost : CalleeCost σ guestCtx (nm "pre_ripemd160") 31901471898837981320932094342449856658 :=
  calleeCost_of_tbl (state_sound (σ := σ)).1 (by decide_cbv)

end InitECandidate.Solver.Ripemd

#print axioms InitECandidate.Solver.Ripemd.pre_cost
