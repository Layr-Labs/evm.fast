import InitECandidate.Solver.Improvements.G2Wrappers
import InitECandidate.Solver.Improvements.G1Wrappers
import InitECandidate.Solver.Bnm.DecLoop

/-!
# BLS G1 / G2 MSM: the point loop bounded by the memory domain

The accepted `G1Wrappers.msm` / `G2Wrappers.msm` proofs with the counter rule `cost_while_inc_less`
(`2 ^ 64 + 1` iterations) replaced by `Bnm.cost_while_dl`: each completed iteration's `g1_decode` /
`g2_decode(d, p)` call returned, so it read `d = data + i·K` (`Bnm.g1d_spec` / `Bnm.g2d_spec`).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Bnm
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

theorem g2msm_cost {σ : Type} : CalleeCost σ guestCtx (nm "bls_g2_msm_exec") 15615553923002064864203151607543195 := by
  apply ScalarFour.installedCost (p := declPair Guest.Software.guestFn_bls_g2_msm_exec)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 805) (by decide)) ⟨_, rfl⟩)
  conv => arg 3; cbv
  exact
      (cost_decCall (CompactCostReplay.accepted (f := nm "heap_mark") (B := 0) (by rfl))
      (cost_decCall (CompactCostReplay.accepted (f := nm "alloc") (B := 2) (by rfl))
      (cost_decCall (CompactCostReplay.accepted (f := nm "alloc") (B := 2) (by rfl))
      (cost_decCall (CompactCostReplay.accepted (f := nm "alloc") (B := 2) (by rfl)) (cost_dec
      (cost_seq (cost_while_dl (d := nm "d") (base := nm "data") (i := nm "i") (K := 288) (ok := nm "ok")
      (f := nm "g2_decode") (args := [ExpHOL.var .local (nm "p")]) (g2d_spec guestCtx_code) (by decide) (by decide) (by decide) (by decide) (cost_dec
      (cost_decCall (CompactCostReplay.accepted (f := nm "g2_decode") (B := 147573952589676413830) (by rfl))
      (cost_seq (ScalarFour.price_le (b := 1) (by decide_cbv))
      (cost_decCall G2Wrappers.subgroup
      (cost_seq (ScalarFour.price_le (b := 1) (by decide_cbv))
      (cost_decCall (CompactCostReplay.accepted (f := nm "u256_from_be") (B := 18446744073709551621) (by rfl))
      (cost_seq (ScalarFour.price_le (b := 0) (by decide_cbv))
      (cost_seq (ScalarFour.literalCall G2ScalarFour.callee_cost) (ScalarFour.price_le (b := 664082786653543863880) (by decide_cbv)))))))))) (by decide_cbv) (by decide_cbv)) (ScalarFour.price_le (b := 368934881474196964151) (by decide_cbv))))))))
#print axioms g2msm_cost

theorem g1msm_cost {σ : Type} : CalleeCost σ guestCtx (nm "bls_g1_msm_exec") 2613261713055145866927114939277330 := by
  apply ScalarFour.installedCost (p := declPair Guest.Software.guestFn_bls_g1_msm_exec)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 803) (by decide)) ⟨_, rfl⟩)
  conv => arg 3; cbv
  exact
      (cost_decCall (CompactCostReplay.accepted (f := nm "heap_mark") (B := 0) (by rfl))
      (cost_decCall (CompactCostReplay.accepted (f := nm "alloc") (B := 2) (by rfl))
      (cost_decCall (CompactCostReplay.accepted (f := nm "alloc") (B := 2) (by rfl))
      (cost_decCall (CompactCostReplay.accepted (f := nm "alloc") (B := 2) (by rfl)) (cost_dec
      (cost_seq (cost_while_dl (d := nm "d") (base := nm "data") (i := nm "i") (K := 160) (ok := nm "ok")
      (f := nm "g1_decode") (args := [ExpHOL.var .local (nm "p")]) (g1d_spec guestCtx_code) (by decide) (by decide) (by decide) (by decide) (cost_dec
      (cost_decCall (CompactCostReplay.accepted (f := nm "g1_decode") (B := 36893488147419103623) (by rfl))
      (cost_seq (ScalarFour.price_le (b := 1) (by decide_cbv))
      (cost_decCall G1Wrappers.subgroup
      (cost_seq (ScalarFour.price_le (b := 1) (by decide_cbv))
      (cost_decCall (CompactCostReplay.accepted (f := nm "u256_from_be") (B := 18446744073709551621) (by rfl))
      (cost_seq (ScalarFour.price_le (b := 0) (by decide_cbv))
      (cost_seq (ScalarFour.literalCall G1ScalarFour.callee_cost) (ScalarFour.price_le (b := 147573952589676414869) (by decide_cbv)))))))))) (by decide_cbv) (by decide_cbv)) (ScalarFour.price_le (b := 147573952589682343902) (by decide_cbv))))))))
#print axioms g1msm_cost

end InitECandidate.Solver.Bnm
