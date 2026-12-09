import InitECandidate.Solver.PayloadDecoder.TransactionCost
import InitECandidate.Solver.MemSafe.Exb.IvvhCode
import InitECandidate.Solver.KeyL.Ins

/-!
# Fast `is_valid_versioned_hashes` loop body

`ivInner` calls `memeq(..., 32)` with literal length `32 ≤ 4096`. Pricing `memeq` with
`KeyL.memeq_small` (`KeyL.eqP = 16388`, via `KeyL.costK`) drops `ivBlob` from `2.535 × 10^30`
to `3.02 × 10^23`, so `ivOuter` is dominated by `decode_transaction` (`7.01 × 10^27`, `362×`
smaller than `2.542 × 10^30`) and `Att.cIvvh` drops from `4.00 × 10^37` to `1.10 × 10^35`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace PayloadDecoder
open Flapjack Flapjack.PanSemStateFiniteExact
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe.Exb (ivInner ivBlob ivOuter)
open InitECandidate.Solver.KeyL

variable {σ : Type}

def ivInnerPrice : Nat := 16389

theorem ivInner_cost : Cost σ guestCtx ivInner ivInnerPrice :=
  Inv.cost_of_costP_true (Inv.CostP.pre
    (costK_sound tU0 (tCof tcl0) InitECandidate.Solver.Walk.HChunk.hd22_sound.1 (tCof_sound tcl0_ok)
      ivInner [] ivInnerPrice (by decide_cbv))
    (fun _ _ _ f hf => by simp at hf))

def ivBlobPrice : Nat := (2 ^ 64 + 1) * (ivInnerPrice + 1)

theorem ivBlob_cost : Cost σ guestCtx ivBlob ivBlobPrice := by
  unfold ivBlob ivBlobPrice
  refine cost_dec (cost_dec ?_)
  have hs : Steps σ (nm "j") (· + 1) ivInner := by
    have h := stepsB_sound (σ := σ) (nm "j") true ivInner (by decide_cbv)
    simpa [stepFun] using h
  exact cost_while_inc_less ivInner_cost hs

def outerPriceFast : Nat := 1 + transactionPrice + (1 + 0 + (max ivBlobPrice 0 + 0))

theorem outerCostFast : Cost σ guestCtx ivOuter outerPriceFast := by
  unfold ivOuter outerPriceFast
  have hTxBlob : CalleeCost σ guestCtx (nm "tx_is_blob") 0 :=
    CompactCostReplay.accepted (f := nm "tx_is_blob") (B := 0) (by decide_cbv)
  exact cost_decCall transactionCost (cost_decCall hTxBlob
    (cost_seq (cost_ite ivBlob_cost cost_skip) (cost_assign _ _ _)))

#eval ("outerPriceFast", outerPriceFast)
#print axioms outerCostFast

end PayloadDecoder
