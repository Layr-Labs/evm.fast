import InitECandidate.Solver.KeyF.T15

/-! `costF` table, part 16: events 301–305 of 305. -/

set_option autoImplicit false
set_option maxRecDepth 10000000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.KeyF
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open AcceptedCostOverrideRules

variable {σ : Type}

def s60 : TblState := overrideCost s59 (nm "kzg_neg_scalar") 40
theorem s60_sound : StateSound σ guestCtx s60 :=
  overrideCost_sound s59_sound (calleeT (tU := fun g => s59.1.lookup g) (tC := tCL c241) s59_sound.1
    (tCL_sound c241_ok) (p := declPair Guest.Software.guestFn_kzg_neg_scalar)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 799) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

def s61 : TblState := overrideCost s60 (nm "kzg_verify") 164592239
theorem s61_sound : StateSound σ guestCtx s61 :=
  overrideCost_sound s60_sound (calleeT (tU := fun g => s60.1.lookup g) (tC := tCL c241) s60_sound.1
    (tCL_sound c241_ok) (p := declPair Guest.Software.guestFn_kzg_verify)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 800) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

def s62 : TblState := overrideCost s61 (nm "bls_map_fp_to_g1_exec") 12599126202343632180358
theorem s62_sound : StateSound σ guestCtx s62 :=
  overrideCost_sound s61_sound (calleeT (tU := fun g => s61.1.lookup g) (tC := tCL c241) s61_sound.1
    (tCL_sound c241_ok) (p := declPair Guest.Software.guestFn_bls_map_fp_to_g1_exec)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 807) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

def s63 : TblState := overrideCost s62 (nm "bls_map_fp2_to_g2_exec") 35712896528076245556761
theorem s63_sound : StateSound σ guestCtx s63 :=
  overrideCost_sound s62_sound (calleeT (tU := fun g => s62.1.lookup g) (tC := tCL c241) s62_sound.1
    (tCL_sound c241_ok) (p := declPair Guest.Software.guestFn_bls_map_fp2_to_g2_exec)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 808) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

def s64 : TblState := overrideCost s63 (nm "kzg_point_evaluation_exec") 73786976569899352095
theorem s64_sound : StateSound σ guestCtx s64 :=
  overrideCost_sound s63_sound (calleeT (tU := fun g => s63.1.lookup g) (tC := tCL c241) s63_sound.1
    (tCL_sound c241_ok) (p := declPair Guest.Software.guestFn_kzg_point_evaluation_exec)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 809) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

end InitECandidate.Solver.KeyF
