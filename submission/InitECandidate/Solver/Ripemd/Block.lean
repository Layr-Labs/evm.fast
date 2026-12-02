import InitECandidate.Solver.Ripemd.Cost
import InitECandidate.Solver.Band7.Loop

/-!
# `ripemd160_block`: two constant-bound counter loops

`var i = 0; while i < 16 { … ; i = i + 1 }` and `var j = 0; while j < 80 { … ; j = j + 1 }`: the analyzer prices
each with the generic `2^64 + 1` count; with the constant bound (`Band7.costP_while_inc_const`, the counter starts
at `0 ≤ c`) they run at most `17` and `81` times (`loopInit_cost`). The loop bodies and the tail are priced by the
tight analyzer (`Ripemd.leaf`).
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

/-- `var i = 0; while i < c { body }; tail` with a body stepping `i` by one: `(c + 1) (B + 1) + Bt`. -/
theorem loopInit_cost {X : Ctx 64} {i : MlS} {c : BitVec 64} {body tail : ProgHOL 64} {B Bt : Nat}
    (hc : c.toNat < 2 ^ 63) (hb : Cost σ X body B) (hnc : NoCont σ body) (hs : Steps σ i (· + 1) body)
    (ht : Cost σ X tail Bt) :
    Cost σ X (.dec i .one (cw 0) (.seq (.while (.cmp .less (.var .local i) (.const c)) body) tail))
      ((c.toNat + 1) * (B + 1) + Bt) := by
  refine Inv.cost_of_costP_true (Inv.costP_dec fun s _ _ v hv _ => ?_)
  rw [ev_cw] at hv; cases hv
  have hw := InitECandidate.Solver.Band7.costP_while_inc_const (X := X) (I := fun _ => True) (i := i) hc
    (fun _ _ => trivial) (Inv.costP_of_cost hb) (fun _ _ _ _ _ => trivial) hnc hs
  refine Inv.CostP.pre (Inv.costP_seq (R := fun _ => True) hw (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost ht)) ?_
  rintro t _ rfl
  exact ⟨trivial, BitVec.ofNat 64 0, lk_set_self _ _ _, by simp⟩

def rbBody : ProgHOL 64 :=
  ProgHOL.dec (nm "i") .one ((cw 0)) (ProgHOL.seq (ProgHOL.while (ExpHOL.cmp .less (ExpHOL.var .local (nm "i")) ((cw 16))) (ProgHOL.seq (ProgHOL.store (ExpHOL.op .add [ExpHOL.var .global (nm "rmd_x"), ExpHOL.panop .mul [ExpHOL.var .local (nm "i"), (cw 8)]]) (ExpHOL.op .or [ExpHOL.loadByte (ExpHOL.op .add [ExpHOL.var .local (nm "blk"), ExpHOL.panop .mul [ExpHOL.var .local (nm "i"), (cw 4)]]), ExpHOL.shift .lsl (ExpHOL.loadByte (ExpHOL.op .add [ExpHOL.var .local (nm "blk"), ExpHOL.panop .mul [ExpHOL.var .local (nm "i"), (cw 4)], (cw 1)])) ((cw 8)), ExpHOL.shift .lsl (ExpHOL.loadByte (ExpHOL.op .add [ExpHOL.var .local (nm "blk"), ExpHOL.panop .mul [ExpHOL.var .local (nm "i"), (cw 4)], (cw 2)])) ((cw 16)), ExpHOL.shift .lsl (ExpHOL.loadByte (ExpHOL.op .add [ExpHOL.var .local (nm "blk"), ExpHOL.panop .mul [ExpHOL.var .local (nm "i"), (cw 4)], (cw 3)])) ((cw 24))])) (ProgHOL.assign .local (nm "i") (ExpHOL.op .add [ExpHOL.var .local (nm "i"), (cw 1)])))) (ProgHOL.dec (nm "a") .one (ExpHOL.load .one (ExpHOL.var .local (nm "hp"))) (ProgHOL.dec (nm "b") .one (ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "hp"), (cw 8)])) (ProgHOL.dec (nm "c") .one (ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "hp"), (cw 16)])) (ProgHOL.dec (nm "d") .one (ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "hp"), (cw 24)])) (ProgHOL.dec (nm "e") .one (ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "hp"), (cw 32)])) (ProgHOL.dec (nm "ap") .one (ExpHOL.var .local (nm "a")) (ProgHOL.dec (nm "bp") .one (ExpHOL.var .local (nm "b")) (ProgHOL.dec (nm "cp") .one (ExpHOL.var .local (nm "c")) (ProgHOL.dec (nm "dp") .one (ExpHOL.var .local (nm "d")) (ProgHOL.dec (nm "ep") .one (ExpHOL.var .local (nm "e")) (ProgHOL.dec (nm "j") .one ((cw 0)) (ProgHOL.seq (ProgHOL.while (ExpHOL.cmp .less (ExpHOL.var .local (nm "j")) ((cw 80))) (ProgHOL.decCall (nm "fl") .one (nm "rmd_f") [ExpHOL.var .local (nm "j"), ExpHOL.var .local (nm "b"), ExpHOL.var .local (nm "c"), ExpHOL.var .local (nm "d")] (ProgHOL.decCall (nm "kl") .one (nm "rmd_k") [ExpHOL.var .local (nm "j")] (ProgHOL.dec (nm "t") .one (ExpHOL.op .and [ExpHOL.op .add [ExpHOL.var .local (nm "a"), ExpHOL.var .local (nm "fl"), ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .global (nm "rmd_x"), ExpHOL.panop .mul [ExpHOL.op .and [ExpHOL.shift .lsr (ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .global (nm "rmd_tab"), ExpHOL.panop .mul [ExpHOL.op .add [ExpHOL.panop .mul [(cw 0), (cw 5)], ExpHOL.shift .lsr (ExpHOL.var .local (nm "j")) ((cw 4))], (cw 8)]])) (ExpHOL.panop .mul [ExpHOL.op .and [ExpHOL.var .local (nm "j"), (cw 15)], (cw 4)]), (cw 15)], (cw 8)]]), ExpHOL.var .local (nm "kl")], (cw 4294967295)]) (ProgHOL.dec (nm "sl") .one (ExpHOL.op .and [ExpHOL.shift .lsr (ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .global (nm "rmd_tab"), ExpHOL.panop .mul [ExpHOL.op .add [ExpHOL.panop .mul [(cw 2), (cw 5)], ExpHOL.shift .lsr (ExpHOL.var .local (nm "j")) ((cw 4))], (cw 8)]])) (ExpHOL.panop .mul [ExpHOL.op .and [ExpHOL.var .local (nm "j"), (cw 15)], (cw 4)]), (cw 15)]) (ProgHOL.seq (ProgHOL.assign .local (nm "t") (ExpHOL.op .and [ExpHOL.op .add [ExpHOL.op .and [ExpHOL.op .or [ExpHOL.shift .lsl (ExpHOL.var .local (nm "t")) (ExpHOL.var .local (nm "sl")), ExpHOL.shift .lsr (ExpHOL.var .local (nm "t")) (ExpHOL.op .sub [(cw 32), ExpHOL.var .local (nm "sl")])], (cw 4294967295)], ExpHOL.var .local (nm "e")], (cw 4294967295)])) (ProgHOL.seq (ProgHOL.assign .local (nm "a") (ExpHOL.var .local (nm "e"))) (ProgHOL.seq (ProgHOL.assign .local (nm "e") (ExpHOL.var .local (nm "d"))) (ProgHOL.seq (ProgHOL.assign .local (nm "d") (ExpHOL.op .and [ExpHOL.op .or [ExpHOL.shift .lsl (ExpHOL.var .local (nm "c")) ((cw 10)), ExpHOL.shift .lsr (ExpHOL.var .local (nm "c")) (ExpHOL.op .sub [(cw 32), (cw 10)])], (cw 4294967295)])) (ProgHOL.seq (ProgHOL.assign .local (nm "c") (ExpHOL.var .local (nm "b"))) (ProgHOL.seq (ProgHOL.assign .local (nm "b") (ExpHOL.var .local (nm "t"))) (ProgHOL.decCall (nm "fr") .one (nm "rmd_f") [ExpHOL.op .sub [(cw 79), ExpHOL.var .local (nm "j")], ExpHOL.var .local (nm "bp"), ExpHOL.var .local (nm "cp"), ExpHOL.var .local (nm "dp")] (ProgHOL.decCall (nm "kr") .one (nm "rmd_kp") [ExpHOL.var .local (nm "j")] (ProgHOL.dec (nm "tp") .one (ExpHOL.op .and [ExpHOL.op .add [ExpHOL.var .local (nm "ap"), ExpHOL.var .local (nm "fr"), ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .global (nm "rmd_x"), ExpHOL.panop .mul [ExpHOL.op .and [ExpHOL.shift .lsr (ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .global (nm "rmd_tab"), ExpHOL.panop .mul [ExpHOL.op .add [ExpHOL.panop .mul [(cw 1), (cw 5)], ExpHOL.shift .lsr (ExpHOL.var .local (nm "j")) ((cw 4))], (cw 8)]])) (ExpHOL.panop .mul [ExpHOL.op .and [ExpHOL.var .local (nm "j"), (cw 15)], (cw 4)]), (cw 15)], (cw 8)]]), ExpHOL.var .local (nm "kr")], (cw 4294967295)]) (ProgHOL.dec (nm "sr") .one (ExpHOL.op .and [ExpHOL.shift .lsr (ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .global (nm "rmd_tab"), ExpHOL.panop .mul [ExpHOL.op .add [ExpHOL.panop .mul [(cw 3), (cw 5)], ExpHOL.shift .lsr (ExpHOL.var .local (nm "j")) ((cw 4))], (cw 8)]])) (ExpHOL.panop .mul [ExpHOL.op .and [ExpHOL.var .local (nm "j"), (cw 15)], (cw 4)]), (cw 15)]) (ProgHOL.seq (ProgHOL.assign .local (nm "tp") (ExpHOL.op .and [ExpHOL.op .add [ExpHOL.op .and [ExpHOL.op .or [ExpHOL.shift .lsl (ExpHOL.var .local (nm "tp")) (ExpHOL.var .local (nm "sr")), ExpHOL.shift .lsr (ExpHOL.var .local (nm "tp")) (ExpHOL.op .sub [(cw 32), ExpHOL.var .local (nm "sr")])], (cw 4294967295)], ExpHOL.var .local (nm "ep")], (cw 4294967295)])) (ProgHOL.seq (ProgHOL.assign .local (nm "ap") (ExpHOL.var .local (nm "ep"))) (ProgHOL.seq (ProgHOL.assign .local (nm "ep") (ExpHOL.var .local (nm "dp"))) (ProgHOL.seq (ProgHOL.assign .local (nm "dp") (ExpHOL.op .and [ExpHOL.op .or [ExpHOL.shift .lsl (ExpHOL.var .local (nm "cp")) ((cw 10)), ExpHOL.shift .lsr (ExpHOL.var .local (nm "cp")) (ExpHOL.op .sub [(cw 32), (cw 10)])], (cw 4294967295)])) (ProgHOL.seq (ProgHOL.assign .local (nm "cp") (ExpHOL.var .local (nm "bp"))) (ProgHOL.seq (ProgHOL.assign .local (nm "bp") (ExpHOL.var .local (nm "tp"))) (ProgHOL.assign .local (nm "j") (ExpHOL.op .add [ExpHOL.var .local (nm "j"), (cw 1)]))))))))))))))))))))))) (ProgHOL.dec (nm "h0") .one (ExpHOL.load .one (ExpHOL.var .local (nm "hp"))) (ProgHOL.dec (nm "h1") .one (ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "hp"), (cw 8)])) (ProgHOL.dec (nm "h2") .one (ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "hp"), (cw 16)])) (ProgHOL.dec (nm "h3") .one (ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "hp"), (cw 24)])) (ProgHOL.dec (nm "h4") .one (ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "hp"), (cw 32)])) (ProgHOL.seq (ProgHOL.store (ExpHOL.var .local (nm "hp")) (ExpHOL.op .and [ExpHOL.op .add [ExpHOL.var .local (nm "h1"), ExpHOL.var .local (nm "c"), ExpHOL.var .local (nm "dp")], (cw 4294967295)])) (ProgHOL.seq (ProgHOL.store (ExpHOL.op .add [ExpHOL.var .local (nm "hp"), (cw 8)]) (ExpHOL.op .and [ExpHOL.op .add [ExpHOL.var .local (nm "h2"), ExpHOL.var .local (nm "d"), ExpHOL.var .local (nm "ep")], (cw 4294967295)])) (ProgHOL.seq (ProgHOL.store (ExpHOL.op .add [ExpHOL.var .local (nm "hp"), (cw 16)]) (ExpHOL.op .and [ExpHOL.op .add [ExpHOL.var .local (nm "h3"), ExpHOL.var .local (nm "e"), ExpHOL.var .local (nm "ap")], (cw 4294967295)])) (ProgHOL.seq (ProgHOL.store (ExpHOL.op .add [ExpHOL.var .local (nm "hp"), (cw 24)]) (ExpHOL.op .and [ExpHOL.op .add [ExpHOL.var .local (nm "h4"), ExpHOL.var .local (nm "a"), ExpHOL.var .local (nm "bp")], (cw 4294967295)])) (ProgHOL.seq (ProgHOL.store (ExpHOL.op .add [ExpHOL.var .local (nm "hp"), (cw 32)]) (ExpHOL.op .and [ExpHOL.op .add [ExpHOL.var .local (nm "h0"), ExpHOL.var .local (nm "b"), ExpHOL.var .local (nm "cp")], (cw 4294967295)])) (ProgHOL.return ((cw 0))))))))))))))))))))))))))

def rbW1 : ProgHOL 64 := match rbBody with | .dec _ _ _ (.seq (.while _ b) _) => b | p => p
def rbR1 : ProgHOL 64 := match rbBody with | .dec _ _ _ (.seq _ r) => r | p => p
def rbJ : ProgHOL 64 := (decB (decB (decB (decB (decB (decB (decB (decB (decB (decB rbR1))))))))))
def rbW2 : ProgHOL 64 := match rbJ with | .dec _ _ _ (.seq (.while _ b) _) => b | p => p
def rbT : ProgHOL 64 := match rbJ with | .dec _ _ _ (.seq _ r) => r | p => p

theorem e_rb : rbBody = .dec (nm "i") .one (cw 0) (.seq (.while (.cmp .less (.var .local (nm "i")) (.const (BitVec.ofNat 64 16))) rbW1) rbR1) := rfl
theorem e_j : rbJ = .dec (nm "j") .one (cw 0) (.seq (.while (.cmp .less (.var .local (nm "j")) (.const (BitVec.ofNat 64 80))) rbW2) rbT) := rfl

abbrev rbP : Nat := (16 + 1) * (0 + 1) + ((80 + 1) * (4 + 1) + 0)

theorem rb_cost : Cost σ guestCtx rbBody rbP := by
  rw [e_rb]
  refine loopInit_cost (by decide) (leaf (p := rbW1) (by decide_cbv)) (noContB_sound _ (by decide_cbv))
    (stepsB_sound _ true _ (by decide_cbv)) ?_
  show Cost σ guestCtx rbR1 _
  refine cost_dec (cost_dec (cost_dec (cost_dec (cost_dec (cost_dec (cost_dec (cost_dec (cost_dec (cost_dec (?_))))))))))
  show Cost σ guestCtx rbJ _
  rw [e_j]
  exact loopInit_cost (by decide) (leaf (p := rbW2) (by decide_cbv)) (noContB_sound _ (by decide_cbv))
    (stepsB_sound _ true _ (by decide_cbv)) (leaf (p := rbT) (by decide_cbv))

theorem code_rb : guestCode (nm "ripemd160_block") =
    some ([(nm "hp", .one), (nm "blk", .one)], rbBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_ripemd160_block =
      (nm "ripemd160_block", [(nm "hp", .one), (nm "blk", .one)], rbBody, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 616) (by decide)) ⟨_, rfl⟩ h

theorem rb_callee : CalleeCost σ guestCtx (nm "ripemd160_block") rbP := by
  intro vs actual callee rs lookup
  obtain ⟨ps, h⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_rb] at h
  have : actual = rbBody := (congrArg (fun entry => entry.2.1) (Option.some.inj h)).symm
  rw [this]
  exact rb_cost

/-- The tight table with `ripemd160_block ≤ rbP`, `ripemd160` and `pre_ripemd160` re-priced. -/
def stateB : TblState := ThirdNamedCostReplay.replayNamed ["ripemd160", "pre_ripemd160"]
  (overrideCost InitECandidate.Solver.Tight.state (nm "ripemd160_block") rbP)

theorem stateB_sound : StateSound σ guestCtx stateB :=
  ThirdNamedCostReplay.replayNamed_sound ["ripemd160", "pre_ripemd160"]
    (overrideCost_sound InitECandidate.Solver.Tight.state_sound rb_callee)

theorem pre_costB : CalleeCost σ guestCtx (nm "pre_ripemd160") 7858312975812585850226 :=
  calleeCost_of_tbl (stateB_sound (σ := σ)).1 (by decide_cbv)

end InitECandidate.Solver.Ripemd
