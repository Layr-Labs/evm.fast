import InitECandidate.Solver.Vbal.Inner
import InitECandidate.Solver.Tight.Find

/-!
# `validate_block_access_list_gas_limit`

The outer account loop keeps the generic counter bound (`cost_while_inc_less`, `2 ^ 64 + 1`
iterations); each account's storage-read loop is `Vbal.inner_cost` (`2 ^ 35 + 9` iterations) instead of
the analyzer's `2 ^ 64 + 1`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Vbal
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type}

def obBody : ProgHOL 64 :=
  (ProgHOL.decCall (nm "s") (ShapeHOL.comb [ShapeHOL.one, ShapeHOL.one, ShapeHOL.one]) (nm "htab_item") [ExpHOL.var .global (nm "bal_accounts"), ExpHOL.var .local (nm "i")] (ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .notEqual (ExpHOL.rfield 0 (ExpHOL.var .local (nm "s"))) ((cw 0))) (ProgHOL.dec (nm "ad") .one (ExpHOL.rfield 2 (ExpHOL.var .local (nm "s"))) (ProgHOL.dec (nm "sc") .one (ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "ad"), (cw 0)])) (ProgHOL.dec (nm "sr") .one (ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "ad"), (cw 8)])) (ProgHOL.seq (ProgHOL.assign .local (nm "items") (ExpHOL.op .add [ExpHOL.var .local (nm "items"), (cw 1), ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "sc"), (cw 24)])])) innerS)))) (ProgHOL.skip)) (ProgHOL.assign .local (nm "i") (ExpHOL.op .add [ExpHOL.var .local (nm "i"), (cw 1)]))))

def outerW : ProgHOL 64 :=
  ProgHOL.while (ExpHOL.cmp .less (ExpHOL.var .local (nm "i")) (ExpHOL.var .local (nm "cap"))) obBody

def tailS : ProgHOL 64 :=
  (ProgHOL.decCall (nm "lim") .one (nm "udiv") [ExpHOL.var .local (nm "block_gas_limit"), (cw 2000)] (ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .lower (ExpHOL.var .local (nm "lim")) (ExpHOL.var .local (nm "items"))) (ProgHOL.raise (nm "BlockErr") ((cw 40))) (ProgHOL.skip)) (ProgHOL.return ((cw 0)))))

def vbBody : ProgHOL 64 :=
  ProgHOL.dec (nm "items") .one ((cw 0)) (ProgHOL.dec (nm "cap") .one (ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .global (nm "bal_accounts"), (cw 24)])) (ProgHOL.dec (nm "i") .one ((cw 0)) (ProgHOL.seq outerW tailS)))

def vbParams : List (MlS × ShapeHOL) := [((nm "block_gas_limit"), ShapeHOL.one)]

theorem code_vb : guestCode (nm "validate_block_access_list_gas_limit") = some (vbParams, vbBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_validate_block_access_list_gas_limit =
      (nm "validate_block_access_list_gas_limit", vbParams, vbBody, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 434) (by decide)) ⟨_, rfl⟩ h

theorem item_cost : CalleeCost σ guestCtx (nm "htab_item") 0 :=
  calleeCost_of_tbl (Shards.finalState_sound_guest (σ := σ)).1 (by decide_cbv)

abbrev obPrice : Nat := 1 + 0 + (max (0 + (0 + (0 + ((2 ^ 35 + 8 + 1) * (ibPrice + 1))))) 0 + 0)

theorem ob_cost : Cost σ guestCtx obBody obPrice := by
  unfold obBody
  exact cost_decCall item_cost (cost_seq (cost_ite (cost_dec (cost_dec (cost_dec
    (cost_seq (cost_assign _ _ _) inner_cost)))) cost_skip) (cost_assign _ _ _))

theorem ob_steps : Steps σ (nm "i") (· + 1) obBody := by
  have h := stepsB_sound (σ := σ) (nm "i") true obBody (by decide_cbv)
  simpa [stepFun] using h

theorem tail_cost : Cost σ guestCtx tailS 18446744073709551620 := InitECandidate.Solver.Tight.cost_guest_costAP (by decide_cbv)

abbrev vbPrice : Nat := (2 ^ 64 + 1) * (obPrice + 1) + 18446744073709551620

theorem vb_cost : CalleeCost σ guestCtx (nm "validate_block_access_list_gas_limit") vbPrice := by
  intro vs actual callee rs lookup
  obtain ⟨ps, h⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_vb] at h
  have : actual = vbBody := (congrArg (fun entry => entry.2.1) (Option.some.inj h)).symm
  rw [this]
  unfold vbBody
  exact cost_dec (cost_dec (cost_dec (cost_seq (cost_while_inc_less ob_cost ob_steps) tail_cost)))

#print axioms vb_cost

end InitECandidate.Solver.Vbal
