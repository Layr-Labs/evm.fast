import InitECandidate.Solver.KeyF.T14

/-! `costF` table, part 15: events 281–300 of 305. -/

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

def c239 : Cond := (nm "g2_mul", 3, 96, 1258160088) :: c238
theorem c239_ok : CondOk σ c239 :=
  condOk_cons (calleeA (tU := fun g => s42.1.lookup g) (tC := tCL c238) s42_sound.1 (tCL_sound c238_ok)
    (p := declPair Guest.Software.guestFn_g2_mul)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 776) (by decide)) ⟨_, rfl⟩)
    (i := 3) (x := nm "n") (by decide_cbv) (b := 96) (B := 1258160088) (by decide_cbv)) c238_ok

def c240 : Cond := (nm "g2_mul", 3, 256, 3354697688) :: c239
theorem c240_ok : CondOk σ c240 :=
  condOk_cons (calleeA (tU := fun g => s42.1.lookup g) (tC := tCL c239) s42_sound.1 (tCL_sound c239_ok)
    (p := declPair Guest.Software.guestFn_g2_mul)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 776) (by decide)) ⟨_, rfl⟩)
    (i := 3) (x := nm "n") (by decide_cbv) (b := 256) (B := 3354697688) (by decide_cbv)) c239_ok

def c241 : Cond := (nm "g2_mul", 3, 4096, 53671600088) :: c240
theorem c241_ok : CondOk σ c241 :=
  condOk_cons (calleeA (tU := fun g => s42.1.lookup g) (tC := tCL c240) s42_sound.1 (tCL_sound c240_ok)
    (p := declPair Guest.Software.guestFn_g2_mul)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 776) (by decide)) ⟨_, rfl⟩)
    (i := 3) (x := nm "n") (by decide_cbv) (b := 4096) (B := 53671600088) (by decide_cbv)) c240_ok

def s43 : TblState := overrideCost s42 (nm "g2_normalize") 5947783
theorem s43_sound : StateSound σ guestCtx s43 :=
  overrideCost_sound s42_sound (calleeT (tU := fun g => s42.1.lookup g) (tC := tCL c241) s42_sound.1
    (tCL_sound c241_ok) (p := declPair Guest.Software.guestFn_g2_normalize)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 777) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

def s44 : TblState := overrideCost s43 (nm "g2_decode") 17350
theorem s44_sound : StateSound σ guestCtx s44 :=
  overrideCost_sound s43_sound (calleeT (tU := fun g => s43.1.lookup g) (tC := tCL c241) s43_sound.1
    (tCL_sound c241_ok) (p := declPair Guest.Software.guestFn_g2_decode)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 779) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

def s45 : TblState := overrideCost s44 (nm "g2_encode") 6013749
theorem s45_sound : StateSound σ guestCtx s45 :=
  overrideCost_sound s44_sound (calleeT (tU := fun g => s44.1.lookup g) (tC := tCL c241) s44_sound.1
    (tCL_sound c241_ok) (p := declPair Guest.Software.guestFn_g2_encode)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 780) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

def s46 : TblState := overrideCost s45 (nm "g2_subgroup_check") 52650976
theorem s46_sound : StateSound σ guestCtx s46 :=
  overrideCost_sound s45_sound (calleeT (tU := fun g => s45.1.lookup g) (tC := tCL c241) s45_sound.1
    (tCL_sound c241_ok) (p := declPair Guest.Software.guestFn_g2_subgroup_check)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 781) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

def s47 : TblState := overrideCost s46 (nm "pair_doubling_step") 18548
theorem s47_sound : StateSound σ guestCtx s47 :=
  overrideCost_sound s46_sound (calleeT (tU := fun g => s46.1.lookup g) (tC := tCL c241) s46_sound.1
    (tCL_sound c241_ok) (p := declPair Guest.Software.guestFn_pair_doubling_step)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 782) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

def s48 : TblState := overrideCost s47 (nm "pair_addition_step") 19500
theorem s48_sound : StateSound σ guestCtx s48 :=
  overrideCost_sound s47_sound (calleeT (tU := fun g => s47.1.lookup g) (tC := tCL c241) s47_sound.1
    (tCL_sound c241_ok) (p := declPair Guest.Software.guestFn_pair_addition_step)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 783) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

def s49 : TblState := overrideCost s48 (nm "pair_ell") 88993
theorem s49_sound : StateSound σ guestCtx s49 :=
  overrideCost_sound s48_sound (calleeT (tU := fun g => s48.1.lookup g) (tC := tCL c241) s48_sound.1
    (tCL_sound c241_ok) (p := declPair Guest.Software.guestFn_pair_ell)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 784) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

def s50 : TblState := overrideCost s49 (nm "pair_miller_loop") 17503175
theorem s50_sound : StateSound σ guestCtx s50 :=
  overrideCost_sound s49_sound (calleeT (tU := fun g => s49.1.lookup g) (tC := tCL c241) s49_sound.1
    (tCL_sound c241_ok) (p := declPair Guest.Software.guestFn_pair_miller_loop)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 785) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

def s51 : TblState := overrideCost s50 (nm "pair_accumulate") 29437641
theorem s51_sound : StateSound σ guestCtx s51 :=
  overrideCost_sound s50_sound (calleeT (tU := fun g => s50.1.lookup g) (tC := tCL c241) s50_sound.1
    (tCL_sound c241_ok) (p := declPair Guest.Software.guestFn_pair_accumulate)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 786) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

def s52 : TblState := overrideCost s51 (nm "swu_sqrt_division_fp") 115032
theorem s52_sound : StateSound σ guestCtx s52 :=
  overrideCost_sound s51_sound (calleeT (tU := fun g => s51.1.lookup g) (tC := tCL c241) s51_sound.1
    (tCL_sound c241_ok) (p := declPair Guest.Software.guestFn_swu_sqrt_division_fp)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 787) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

def s53 : TblState := overrideCost s52 (nm "swu_g1") 116540
theorem s53_sound : StateSound σ guestCtx s53 :=
  overrideCost_sound s52_sound (calleeT (tU := fun g => s52.1.lookup g) (tC := tCL c241) s52_sound.1
    (tCL_sound c241_ok) (p := declPair Guest.Software.guestFn_swu_g1)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 788) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

def s54 : TblState := overrideCost s53 (nm "map_fp_to_g1") 12599126202343626216511
theorem s54_sound : StateSound σ guestCtx s54 :=
  overrideCost_sound s53_sound (calleeT (tU := fun g => s53.1.lookup g) (tC := tCL c241) s53_sound.1
    (tCL_sound c241_ok) (p := declPair Guest.Software.guestFn_map_fp_to_g1)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 791) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

def s55 : TblState := overrideCost s54 (nm "swu_sqrt_division_fp2") 458658
theorem s55_sound : StateSound σ guestCtx s55 :=
  overrideCost_sound s54_sound (calleeT (tU := fun g => s54.1.lookup g) (tC := tCL c241) s54_sound.1
    (tCL_sound c241_ok) (p := declPair Guest.Software.guestFn_swu_sqrt_division_fp2)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 792) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

def s56 : TblState := overrideCost s55 (nm "swu_g2") 597711
theorem s56_sound : StateSound σ guestCtx s56 :=
  overrideCost_sound s55_sound (calleeT (tU := fun g => s55.1.lookup g) (tC := tCL c241) s55_sound.1
    (tCL_sound c241_ok) (p := declPair Guest.Software.guestFn_swu_g2)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 793) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

def s57 : TblState := overrideCost s56 (nm "map_fp2_to_g2") 35712896528076239542809
theorem s57_sound : StateSound σ guestCtx s57 :=
  overrideCost_sound s56_sound (calleeT (tU := fun g => s56.1.lookup g) (tC := tCL c241) s56_sound.1
    (tCL_sound c241_ok) (p := declPair Guest.Software.guestFn_map_fp2_to_g2)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 796) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

def s58 : TblState := overrideCost s57 (nm "kzg_decompress_g1") 131363
theorem s58_sound : StateSound σ guestCtx s58 :=
  overrideCost_sound s57_sound (calleeT (tU := fun g => s57.1.lookup g) (tC := tCL c241) s57_sound.1
    (tCL_sound c241_ok) (p := declPair Guest.Software.guestFn_kzg_decompress_g1)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 797) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

def s59 : TblState := overrideCost s58 (nm "kzg_load_g1") 9306733
theorem s59_sound : StateSound σ guestCtx s59 :=
  overrideCost_sound s58_sound (calleeT (tU := fun g => s58.1.lookup g) (tC := tCL c241) s58_sound.1
    (tCL_sound c241_ok) (p := declPair Guest.Software.guestFn_kzg_load_g1)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 798) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

end InitECandidate.Solver.KeyF
