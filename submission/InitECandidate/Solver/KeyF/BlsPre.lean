import InitECandidate.Solver.KeyF.Bls

/-!
# Precompile entry points over the `costF` handler prices

`pre_bls_g1_msm`, `pre_bls_g2_msm`, `pre_bls_pairing`, `pre_kzg_point_evaluation`, `pre_bls_map_fp_to_g1`,
`pre_bls_map_fp2_to_g2`: the accepted small-table replays of the entry points (gas charge, allocation, discount
division) with the new execution prices (`KeyF.Bls`, `KeyF.tblF`).
-/

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000

namespace InitECandidate.Solver.KeyF
open Flapjack Flapjack.PanSemStateFiniteExact
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open AcceptedCostOverrideRules

variable {σ : Type}

private def stG1 : TblState := ([(nm "udivmod", 18446744073709551618), (nm "charge_gas", 0), (nm "bls_g1_msm_exec", g1msmP), (nm "bls_g1_msm_discount", 0), (nm "alloc", 2)], [], [])
private theorem stG1_sound : StateSound σ guestCtx stG1 := by
  unfold stG1
  exact (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound stateSound_empty (CompactCostReplay.accepted (f := nm "alloc") (B := 2) (by decide_cbv))) (CompactCostReplay.accepted (f := nm "bls_g1_msm_discount") (B := 0) (by decide_cbv))) g1msmF) (CompactCostReplay.accepted (f := nm "charge_gas") (B := 0) (by decide_cbv))) (CompactCostReplay.accepted (f := nm "udivmod") (B := 18446744073709551618) (by decide_cbv)))
theorem g1msmPre : CalleeCost σ guestCtx (nm "pre_bls_g1_msm") 37525219356557436842 :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_pre_bls_g1_msm) stG1_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 815) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)

private def stG2 : TblState := ([(nm "udivmod", 18446744073709551618), (nm "charge_gas", 0), (nm "bls_g2_msm_exec", g2msmP), (nm "bls_g2_msm_discount", 0), (nm "alloc", 2)], [], [])
private theorem stG2_sound : StateSound σ guestCtx stG2 := by
  unfold stG2
  exact (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound stateSound_empty (CompactCostReplay.accepted (f := nm "alloc") (B := 2) (by decide_cbv))) (CompactCostReplay.accepted (f := nm "bls_g2_msm_discount") (B := 0) (by decide_cbv))) g2msmF) (CompactCostReplay.accepted (f := nm "charge_gas") (B := 0) (by decide_cbv))) (CompactCostReplay.accepted (f := nm "udivmod") (B := 18446744073709551618) (by decide_cbv)))
theorem g2msmPre : CalleeCost σ guestCtx (nm "pre_bls_g2_msm") 40517495584673772751 :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_pre_bls_g2_msm) stG2_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 817) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)

private def stPx : TblState := ([(nm "bls_pairing_exec", pxP), (nm "alloc", 2), (nm "charge_gas", 0), (nm "udivmod", 18446744073709551618)], [], [])
private theorem stPx_sound : StateSound σ guestCtx stPx := by
  unfold stPx
  exact (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound stateSound_empty (CompactCostReplay.accepted (f := nm "udivmod") (B := 18446744073709551618) (by decide_cbv))) (CompactCostReplay.accepted (f := nm "charge_gas") (B := 0) (by decide_cbv))) (CompactCostReplay.accepted (f := nm "alloc") (B := 2) (by decide_cbv))) pxF)
theorem pxPre : CalleeCost σ guestCtx (nm "pre_bls_pairing") 21583159919757016155 :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_pre_bls_pairing) stPx_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 818) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)

private def stX (exec : String) (B : Nat) : TblState :=
  ([(nm "udivmod", 18446744073709551618), (nm "charge_gas", 0), (nm exec, B), (nm "alloc", 2)], [], [])
private theorem stX_sound {exec : String} {B : Nat} (h : CalleeCost σ guestCtx (nm exec) B) :
    StateSound σ guestCtx (stX exec B) := by
  unfold stX
  exact (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound stateSound_empty (CompactCostReplay.accepted (f := nm "alloc") (B := 2) (by decide_cbv))) h) (CompactCostReplay.accepted (f := nm "charge_gas") (B := 0) (by decide_cbv))) (CompactCostReplay.accepted (f := nm "udivmod") (B := 18446744073709551618) (by decide_cbv)))

theorem kzgPre : CalleeCost σ guestCtx (nm "pre_kzg_point_evaluation") 73786976569899352100 :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_pre_kzg_point_evaluation)
    (stX_sound (exec := "kzg_point_evaluation_exec") (tblF (B := 73786976569899352095) (by decide_cbv)))
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 821) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)

theorem mapG1Pre : CalleeCost σ guestCtx (nm "pre_bls_map_fp_to_g1") 12599126202343632180363 :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_pre_bls_map_fp_to_g1)
    (stX_sound (exec := "bls_map_fp_to_g1_exec") (tblF (B := 12599126202343632180358) (by decide_cbv)))
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 819) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)

theorem mapG2Pre : CalleeCost σ guestCtx (nm "pre_bls_map_fp2_to_g2") 35712896528076245556766 :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_pre_bls_map_fp2_to_g2)
    (stX_sound (exec := "bls_map_fp2_to_g2_exec") (tblF (B := 35712896528076245556761) (by decide_cbv)))
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 820) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)

#print axioms g1msmPre
#print axioms g2msmPre
#print axioms pxPre
#print axioms kzgPre
#print axioms mapG1Pre
#print axioms mapG2Pre

end InitECandidate.Solver.KeyF
