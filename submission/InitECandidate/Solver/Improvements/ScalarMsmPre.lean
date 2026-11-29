import InitECandidate.Solver.Improvements.G1Wrappers
import InitECandidate.Solver.Improvements.G2Wrappers
import InitECandidate.Solver.Bnm.BlsW
set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
open Flapjack Flapjack.PanSemStateFiniteExact
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
namespace G1MsmPre
open AcceptedCostOverrideRules

private def st : TblState := ([(nm "udivmod", 18446744073709551618), (nm "charge_gas", 0), (nm "bls_g1_msm_exec", 2613261713055145866927114939277330), (nm "bls_g1_msm_discount", 0), (nm "alloc", 2)], [], [])

private theorem sound {σ : Type} : StateSound σ guestCtx st := by
  unfold st
  exact (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound stateSound_empty (CompactCostReplay.accepted (f := nm "alloc") (B := 2) (by decide_cbv))) (CompactCostReplay.accepted (f := nm "bls_g1_msm_discount") (B := 0) (by decide_cbv))) InitECandidate.Solver.Bnm.g1msm_cost) (CompactCostReplay.accepted (f := nm "charge_gas") (B := 0) (by decide_cbv))) (CompactCostReplay.accepted (f := nm "udivmod") (B := 18446744073709551618) (by decide_cbv)))

theorem pre_cost {σ : Type} : CalleeCost σ guestCtx (nm "pre_bls_g1_msm") 2613261713055182760415262358380574 :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_pre_bls_g1_msm) sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 815) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)
#print axioms pre_cost
end G1MsmPre

namespace G2MsmPre
open AcceptedCostOverrideRules

private def st : TblState := ([(nm "udivmod", 18446744073709551618), (nm "charge_gas", 0), (nm "bls_g2_msm_exec", 15615553923002064864203151607543195), (nm "bls_g2_msm_discount", 0), (nm "alloc", 2)], [], [])

private theorem sound {σ : Type} : StateSound σ guestCtx st := by
  unfold st
  exact (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound stateSound_empty (CompactCostReplay.accepted (f := nm "alloc") (B := 2) (by decide_cbv))) (CompactCostReplay.accepted (f := nm "bls_g2_msm_discount") (B := 0) (by decide_cbv))) InitECandidate.Solver.Bnm.g2msm_cost) (CompactCostReplay.accepted (f := nm "charge_gas") (B := 0) (by decide_cbv))) (CompactCostReplay.accepted (f := nm "udivmod") (B := 18446744073709551618) (by decide_cbv)))

theorem pre_cost {σ : Type} : CalleeCost σ guestCtx (nm "pre_bls_g2_msm") 15615553923002101757691299026646439 :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_pre_bls_g2_msm) sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 817) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)
#print axioms pre_cost
end G2MsmPre
