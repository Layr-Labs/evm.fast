import InitECandidate.Solver.KeyF.T1

/-! `costF` table, part 2: events 21–40 of 305. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.KeyF
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open AcceptedCostOverrideRules

variable {σ : Type}

def c21 : Cond := (nm "u256_from_be", 1, 256, 261) :: c20
theorem c21_ok : CondOk σ c21 :=
  condOk_cons (calleeA (tU := fun g => s0.1.lookup g) (tC := tCL c20) s0_sound.1 (tCL_sound c20_ok)
    (p := declPair Guest.Software.guestFn_u256_from_be)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 86) (by decide)) ⟨_, rfl⟩)
    (i := 1) (x := nm "n") (by decide_cbv) (b := 256) (B := 261) (by decide_cbv)) c20_ok

def c22 : Cond := (nm "u256_from_be", 1, 4096, 4101) :: c21
theorem c22_ok : CondOk σ c22 :=
  condOk_cons (calleeA (tU := fun g => s0.1.lookup g) (tC := tCL c21) s0_sound.1 (tCL_sound c21_ok)
    (p := declPair Guest.Software.guestFn_u256_from_be)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 86) (by decide)) ⟨_, rfl⟩)
    (i := 1) (x := nm "n") (by decide_cbv) (b := 4096) (B := 4101) (by decide_cbv)) c21_ok

def s1 : TblState := overrideCost s0 (nm "fq12_reduce") 13980
theorem s1_sound : StateSound σ guestCtx s1 :=
  overrideCost_sound s0_sound (calleeT (tU := fun g => s0.1.lookup g) (tC := tCL c22) s0_sound.1
    (tCL_sound c22_ok) (p := declPair Guest.Software.guestFn_fq12_reduce)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 658) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

def s2 : TblState := overrideCost s1 (nm "fq12_mul") 35007
theorem s2_sound : StateSound σ guestCtx s2 :=
  overrideCost_sound s1_sound (calleeT (tU := fun g => s1.1.lookup g) (tC := tCL c22) s1_sound.1
    (tCL_sound c22_ok) (p := declPair Guest.Software.guestFn_fq12_mul)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 659) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

def s3 : TblState := overrideCost s2 (nm "fq12_sqr") 35079
theorem s3_sound : StateSound σ guestCtx s3 :=
  overrideCost_sound s2_sound (calleeT (tU := fun g => s2.1.lookup g) (tC := tCL c22) s2_sound.1
    (tCL_sound c22_ok) (p := declPair Guest.Software.guestFn_fq12_sqr)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 660) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

def s4 : TblState := overrideCost s3 (nm "fe_mul") 35032
theorem s4_sound : StateSound σ guestCtx s4 :=
  overrideCost_sound s3_sound (calleeT (tU := fun g => s3.1.lookup g) (tC := tCL c22) s3_sound.1
    (tCL_sound c22_ok) (p := declPair Guest.Software.guestFn_fe_mul)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 661) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

def s5 : TblState := overrideCost s4 (nm "fe_sqr") 70113
theorem s5_sound : StateSound σ guestCtx s5 :=
  overrideCost_sound s4_sound (calleeT (tU := fun g => s4.1.lookup g) (tC := tCL c22) s4_sound.1
    (tCL_sound c22_ok) (p := declPair Guest.Software.guestFn_fe_sqr)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 662) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

def c23 : Cond := (nm "fe_add", 0, 1, 10) :: c22
theorem c23_ok : CondOk σ c23 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c22) s5_sound.1 (tCL_sound c22_ok)
    (p := declPair Guest.Software.guestFn_fe_add)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 663) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 1) (B := 10) (by decide_cbv)) c22_ok

def c24 : Cond := (nm "fe_add", 0, 2, 15) :: c23
theorem c24_ok : CondOk σ c24 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c23) s5_sound.1 (tCL_sound c23_ok)
    (p := declPair Guest.Software.guestFn_fe_add)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 663) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 2) (B := 15) (by decide_cbv)) c23_ok

def c25 : Cond := (nm "fe_add", 0, 4, 25) :: c24
theorem c25_ok : CondOk σ c25 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c24) s5_sound.1 (tCL_sound c24_ok)
    (p := declPair Guest.Software.guestFn_fe_add)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 663) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 4) (B := 25) (by decide_cbv)) c24_ok

def c26 : Cond := (nm "fe_add", 0, 12, 65) :: c25
theorem c26_ok : CondOk σ c26 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c25) s5_sound.1 (tCL_sound c25_ok)
    (p := declPair Guest.Software.guestFn_fe_add)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 663) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 12) (B := 65) (by decide_cbv)) c25_ok

def c27 : Cond := (nm "fe_add", 0, 16, 85) :: c26
theorem c27_ok : CondOk σ c27 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c26) s5_sound.1 (tCL_sound c26_ok)
    (p := declPair Guest.Software.guestFn_fe_add)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 663) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 16) (B := 85) (by decide_cbv)) c26_ok

def c28 : Cond := (nm "fe_add", 0, 32, 165) :: c27
theorem c28_ok : CondOk σ c28 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c27) s5_sound.1 (tCL_sound c27_ok)
    (p := declPair Guest.Software.guestFn_fe_add)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 663) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 32) (B := 165) (by decide_cbv)) c27_ok

def c29 : Cond := (nm "fe_add", 0, 48, 245) :: c28
theorem c29_ok : CondOk σ c29 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c28) s5_sound.1 (tCL_sound c28_ok)
    (p := declPair Guest.Software.guestFn_fe_add)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 663) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 48) (B := 245) (by decide_cbv)) c28_ok

def c30 : Cond := (nm "fe_add", 0, 64, 325) :: c29
theorem c30_ok : CondOk σ c30 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c29) s5_sound.1 (tCL_sound c29_ok)
    (p := declPair Guest.Software.guestFn_fe_add)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 663) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 64) (B := 325) (by decide_cbv)) c29_ok

def c31 : Cond := (nm "fe_add", 0, 96, 485) :: c30
theorem c31_ok : CondOk σ c31 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c30) s5_sound.1 (tCL_sound c30_ok)
    (p := declPair Guest.Software.guestFn_fe_add)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 663) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 96) (B := 485) (by decide_cbv)) c30_ok

def c32 : Cond := (nm "fe_add", 0, 256, 1285) :: c31
theorem c32_ok : CondOk σ c32 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c31) s5_sound.1 (tCL_sound c31_ok)
    (p := declPair Guest.Software.guestFn_fe_add)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 663) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 256) (B := 1285) (by decide_cbv)) c31_ok

def c33 : Cond := (nm "fe_add", 0, 4096, 20485) :: c32
theorem c33_ok : CondOk σ c33 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c32) s5_sound.1 (tCL_sound c32_ok)
    (p := declPair Guest.Software.guestFn_fe_add)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 663) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 4096) (B := 20485) (by decide_cbv)) c32_ok

def c34 : Cond := (nm "fe_sub", 0, 1, 10) :: c33
theorem c34_ok : CondOk σ c34 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c33) s5_sound.1 (tCL_sound c33_ok)
    (p := declPair Guest.Software.guestFn_fe_sub)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 664) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 1) (B := 10) (by decide_cbv)) c33_ok

def c35 : Cond := (nm "fe_sub", 0, 2, 15) :: c34
theorem c35_ok : CondOk σ c35 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c34) s5_sound.1 (tCL_sound c34_ok)
    (p := declPair Guest.Software.guestFn_fe_sub)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 664) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 2) (B := 15) (by decide_cbv)) c34_ok

end InitECandidate.Solver.KeyF
