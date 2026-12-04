import InitECandidate.Solver.Bnm.Al
import InitECandidate.Solver.Walk.HFind

/-!
# `tx_put_access_list` over the walk table

`Bnm.outer_cost2` / `ap_cost2` with the statement and callee prices of the walk table (`Walk.cost_guest_costAH`,
`Walk.tblH`) instead of the tight table: the key-copy body `otS14` `1.1 × 10^20 → 1.7 × 10^11`, the record leaves
`3.7 × 10^19 / 1.1 × 10^20 → 3.4 × 10^10 / 1.7 × 10^11`, `access_list_payload_len` `6.8 × 10^38 → 2.5 × 10^21`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Bnm
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type}

theorem c14w : Cost σ guestCtx otS14 171798691956 :=
  InitECandidate.Solver.Walk.cost_guest_costAH (by decide_cbv)

theorem alc13w : Cost σ guestCtx otS13 (WA * (171798691956 + 1)) :=
  cost_while_hit (base := nm "keys") (i := nm "j") (k := 32) (by decide) (by decide) c14w inner_hits
    (by decide_cbv) (by decide_cbv)

theorem leaf8w : Cost σ guestCtx (fstS otS8) 34359738447 :=
  InitECandidate.Solver.Walk.cost_guest_costAH (by decide_cbv)
theorem leaf6w : Cost σ guestCtx (fstS otS6) 171798691956 :=
  InitECandidate.Solver.Walk.cost_guest_costAH (by decide_cbv)
theorem leaf4w : Cost σ guestCtx (fstS otS4) 34359738447 :=
  InitECandidate.Solver.Walk.cost_guest_costAH (by decide_cbv)

theorem lhlw : CalleeCost σ guestCtx (nm "rlp_list_header_len") 67 :=
  calleeCost_of_tbl (InitECandidate.Solver.Walk.tblH_sound (σ := σ)) (by decide_cbv)

abbrev outerPrice3 : Nat :=
  1 + 67 + (34359738447 + (0 + (171798691956 + (0 +
    (34359738447 + (0 + (WA * (171798691956 + 1) + 0)))))))

theorem outer_cost3 : Cost σ guestCtx TxAl.outerBody outerPrice3 := by
  rw [otS0_eq]
  have c12 : Cost σ guestCtx otS12 _ := cost_seq alc13w (cost_assign _ _ _)
  have c9 : Cost σ guestCtx otS9 _ := cost_seq (cost_assign _ _ _) (cost_dec (cost_dec c12))
  have c8 := seqP (σ := σ) (p := otS8) rfl leaf8w c9
  have c7 : Cost σ guestCtx otS7 _ := cost_seq (cost_assign _ _ _) c8
  have c6 := seqP (σ := σ) (p := otS6) rfl leaf6w c7
  have c5 : Cost σ guestCtx otS5 _ := cost_seq (cost_assign _ _ _) c6
  have c4 := seqP (σ := σ) (p := otS4) rfl leaf4w c5
  have c3 : Cost σ guestCtx otS3 _ := cost_decCall lhlw c4
  exact cost_dec (cost_dec (cost_dec c3))

abbrev apPriceW (B : Nat) : Nat :=
  1 + 2527203938098208571529 + (1 + 34359738446 + ((2 ^ 35 + 9) * (B + 1) + 0))

theorem ap_cost3 : CalleeCost σ guestCtx (nm "tx_put_access_list") (apPriceW outerPrice3) := by
  intro vs actual callee rs lookup
  obtain ⟨ps, hc⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, TxAl.code_ap] at hc
  have body : actual = TxAl.apBody := (congrArg (fun entry => entry.2.1) (Option.some.inj hc)).symm
  rw [body]
  unfold TxAl.apBody
  exact cost_decCall (calleeCost_of_tbl (InitECandidate.Solver.Walk.tblH_sound (σ := σ)) (by decide_cbv))
    (cost_decCall (calleeCost_of_tbl (InitECandidate.Solver.Walk.tblH_sound (σ := σ)) (by decide_cbv))
      (cost_dec (cost_dec (cost_seq (TxAl.outerLoop_costB outer_cost3) (cost_return _)))))

#print axioms ap_cost3

end InitECandidate.Solver.Bnm
