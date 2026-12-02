import InitECandidate.Solver.KeyF.T12

/-! `costF` table, part 13: events 241–260 of 305. -/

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

def s22 : TblState := overrideCost s21 (nm "fp6_set_one") 32781
theorem s22_sound : StateSound σ guestCtx s22 :=
  overrideCost_sound s21_sound (calleeT (tU := fun g => s21.1.lookup g) (tC := tCL c219) s21_sound.1
    (tCL_sound c219_ok) (p := declPair Guest.Software.guestFn_fp6_set_one)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 740) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

def s23 : TblState := overrideCost s22 (nm "fp6_mul_v") 49182
theorem s23_sound : StateSound σ guestCtx s23 :=
  overrideCost_sound s22_sound (calleeT (tU := fun g => s22.1.lookup g) (tC := tCL c219) s22_sound.1
    (tCL_sound c219_ok) (p := declPair Guest.Software.guestFn_fp6_mul_v)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 745) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

def s24 : TblState := overrideCost s23 (nm "fp12_copy") 16389
theorem s24_sound : StateSound σ guestCtx s24 :=
  overrideCost_sound s23_sound (calleeT (tU := fun g => s23.1.lookup g) (tC := tCL c219) s23_sound.1
    (tCL_sound c219_ok) (p := declPair Guest.Software.guestFn_fp12_copy)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 747) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

def s25 : TblState := overrideCost s24 (nm "fp12_set_one") 49172
theorem s25_sound : StateSound σ guestCtx s25 :=
  overrideCost_sound s24_sound (calleeT (tU := fun g => s24.1.lookup g) (tC := tCL c219) s24_sound.1
    (tCL_sound c219_ok) (p := declPair Guest.Software.guestFn_fp12_set_one)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 748) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

def s26 : TblState := overrideCost s25 (nm "fp12_is_one") 65567
theorem s26_sound : StateSound σ guestCtx s26 :=
  overrideCost_sound s25_sound (calleeT (tU := fun g => s25.1.lookup g) (tC := tCL c219) s25_sound.1
    (tCL_sound c219_ok) (p := declPair Guest.Software.guestFn_fp12_is_one)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 749) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

def s27 : TblState := overrideCost s26 (nm "fp12_mul") 55910
theorem s27_sound : StateSound σ guestCtx s27 :=
  overrideCost_sound s26_sound (calleeT (tU := fun g => s26.1.lookup g) (tC := tCL c219) s26_sound.1
    (tCL_sound c219_ok) (p := declPair Guest.Software.guestFn_fp12_mul)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 750) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

def s28 : TblState := overrideCost s27 (nm "fp12_conj") 16412
theorem s28_sound : StateSound σ guestCtx s28 :=
  overrideCost_sound s27_sound (calleeT (tU := fun g => s27.1.lookup g) (tC := tCL c219) s27_sound.1
    (tCL_sound c219_ok) (p := declPair Guest.Software.guestFn_fp12_conj)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 752) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

def s29 : TblState := overrideCost s28 (nm "fp12_inv") 5991636
theorem s29_sound : StateSound σ guestCtx s29 :=
  overrideCost_sound s28_sound (calleeT (tU := fun g => s28.1.lookup g) (tC := tCL c219) s28_sound.1
    (tCL_sound c219_ok) (p := declPair Guest.Software.guestFn_fp12_inv)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 753) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

def s30 : TblState := overrideCost s29 (nm "fp12_pow_absx") 7350456
theorem s30_sound : StateSound σ guestCtx s30 :=
  overrideCost_sound s29_sound (calleeT (tU := fun g => s29.1.lookup g) (tC := tCL c219) s29_sound.1
    (tCL_sound c219_ok) (p := declPair Guest.Software.guestFn_fp12_pow_absx)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 755) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

def s31 : TblState := overrideCost s30 (nm "fp12_exp_x") 7366870
theorem s31_sound : StateSound σ guestCtx s31 :=
  overrideCost_sound s30_sound (calleeT (tU := fun g => s30.1.lookup g) (tC := tCL c219) s30_sound.1
    (tCL_sound c219_ok) (p := declPair Guest.Software.guestFn_fp12_exp_x)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 756) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

def s32 : TblState := overrideCost s31 (nm "fp12_final_exp") 43456834
theorem s32_sound : StateSound σ guestCtx s32 :=
  overrideCost_sound s31_sound (calleeT (tU := fun g => s31.1.lookup g) (tC := tCL c219) s31_sound.1
    (tCL_sound c219_ok) (p := declPair Guest.Software.guestFn_fp12_final_exp)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 757) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

def s33 : TblState := overrideCost s32 (nm "g1_copy") 16389
theorem s33_sound : StateSound σ guestCtx s33 :=
  overrideCost_sound s32_sound (calleeT (tU := fun g => s32.1.lookup g) (tC := tCL c219) s32_sound.1
    (tCL_sound c219_ok) (p := declPair Guest.Software.guestFn_g1_copy)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 760) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

def s34 : TblState := overrideCost s33 (nm "g1_add") 34708
theorem s34_sound : StateSound σ guestCtx s34 :=
  overrideCost_sound s33_sound (calleeT (tU := fun g => s33.1.lookup g) (tC := tCL c219) s33_sound.1
    (tCL_sound c219_ok) (p := declPair Guest.Software.guestFn_g1_add)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 763) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

def c220 : Cond := (nm "g1_mul", 3, 1, 2345099) :: c219
theorem c220_ok : CondOk σ c220 :=
  condOk_cons (calleeA (tU := fun g => s34.1.lookup g) (tC := tCL c219) s34_sound.1 (tCL_sound c219_ok)
    (p := declPair Guest.Software.guestFn_g1_mul)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 764) (by decide)) ⟨_, rfl⟩)
    (i := 3) (x := nm "n") (by decide_cbv) (b := 1) (B := 2345099) (by decide_cbv)) c219_ok

def c221 : Cond := (nm "g1_mul", 3, 2, 4621835) :: c220
theorem c221_ok : CondOk σ c221 :=
  condOk_cons (calleeA (tU := fun g => s34.1.lookup g) (tC := tCL c220) s34_sound.1 (tCL_sound c220_ok)
    (p := declPair Guest.Software.guestFn_g1_mul)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 764) (by decide)) ⟨_, rfl⟩)
    (i := 3) (x := nm "n") (by decide_cbv) (b := 2) (B := 4621835) (by decide_cbv)) c220_ok

def c222 : Cond := (nm "g1_mul", 3, 4, 9175307) :: c221
theorem c222_ok : CondOk σ c222 :=
  condOk_cons (calleeA (tU := fun g => s34.1.lookup g) (tC := tCL c221) s34_sound.1 (tCL_sound c221_ok)
    (p := declPair Guest.Software.guestFn_g1_mul)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 764) (by decide)) ⟨_, rfl⟩)
    (i := 3) (x := nm "n") (by decide_cbv) (b := 4) (B := 9175307) (by decide_cbv)) c221_ok

def c223 : Cond := (nm "g1_mul", 3, 12, 27389195) :: c222
theorem c223_ok : CondOk σ c223 :=
  condOk_cons (calleeA (tU := fun g => s34.1.lookup g) (tC := tCL c222) s34_sound.1 (tCL_sound c222_ok)
    (p := declPair Guest.Software.guestFn_g1_mul)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 764) (by decide)) ⟨_, rfl⟩)
    (i := 3) (x := nm "n") (by decide_cbv) (b := 12) (B := 27389195) (by decide_cbv)) c222_ok

def c224 : Cond := (nm "g1_mul", 3, 16, 36496139) :: c223
theorem c224_ok : CondOk σ c224 :=
  condOk_cons (calleeA (tU := fun g => s34.1.lookup g) (tC := tCL c223) s34_sound.1 (tCL_sound c223_ok)
    (p := declPair Guest.Software.guestFn_g1_mul)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 764) (by decide)) ⟨_, rfl⟩)
    (i := 3) (x := nm "n") (by decide_cbv) (b := 16) (B := 36496139) (by decide_cbv)) c223_ok

def c225 : Cond := (nm "g1_mul", 3, 32, 72923915) :: c224
theorem c225_ok : CondOk σ c225 :=
  condOk_cons (calleeA (tU := fun g => s34.1.lookup g) (tC := tCL c224) s34_sound.1 (tCL_sound c224_ok)
    (p := declPair Guest.Software.guestFn_g1_mul)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 764) (by decide)) ⟨_, rfl⟩)
    (i := 3) (x := nm "n") (by decide_cbv) (b := 32) (B := 72923915) (by decide_cbv)) c224_ok

def c226 : Cond := (nm "g1_mul", 3, 48, 109351691) :: c225
theorem c226_ok : CondOk σ c226 :=
  condOk_cons (calleeA (tU := fun g => s34.1.lookup g) (tC := tCL c225) s34_sound.1 (tCL_sound c225_ok)
    (p := declPair Guest.Software.guestFn_g1_mul)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 764) (by decide)) ⟨_, rfl⟩)
    (i := 3) (x := nm "n") (by decide_cbv) (b := 48) (B := 109351691) (by decide_cbv)) c225_ok

end InitECandidate.Solver.KeyF
