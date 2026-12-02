import InitECandidate.Solver.KeyF.T2

/-! `costF` table, part 3: events 41–60 of 305. -/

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

def c36 : Cond := (nm "fe_sub", 0, 4, 25) :: c35
theorem c36_ok : CondOk σ c36 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c35) s5_sound.1 (tCL_sound c35_ok)
    (p := declPair Guest.Software.guestFn_fe_sub)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 664) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 4) (B := 25) (by decide_cbv)) c35_ok

def c37 : Cond := (nm "fe_sub", 0, 12, 65) :: c36
theorem c37_ok : CondOk σ c37 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c36) s5_sound.1 (tCL_sound c36_ok)
    (p := declPair Guest.Software.guestFn_fe_sub)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 664) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 12) (B := 65) (by decide_cbv)) c36_ok

def c38 : Cond := (nm "fe_sub", 0, 16, 85) :: c37
theorem c38_ok : CondOk σ c38 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c37) s5_sound.1 (tCL_sound c37_ok)
    (p := declPair Guest.Software.guestFn_fe_sub)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 664) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 16) (B := 85) (by decide_cbv)) c37_ok

def c39 : Cond := (nm "fe_sub", 0, 32, 165) :: c38
theorem c39_ok : CondOk σ c39 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c38) s5_sound.1 (tCL_sound c38_ok)
    (p := declPair Guest.Software.guestFn_fe_sub)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 664) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 32) (B := 165) (by decide_cbv)) c38_ok

def c40 : Cond := (nm "fe_sub", 0, 48, 245) :: c39
theorem c40_ok : CondOk σ c40 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c39) s5_sound.1 (tCL_sound c39_ok)
    (p := declPair Guest.Software.guestFn_fe_sub)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 664) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 48) (B := 245) (by decide_cbv)) c39_ok

def c41 : Cond := (nm "fe_sub", 0, 64, 325) :: c40
theorem c41_ok : CondOk σ c41 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c40) s5_sound.1 (tCL_sound c40_ok)
    (p := declPair Guest.Software.guestFn_fe_sub)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 664) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 64) (B := 325) (by decide_cbv)) c40_ok

def c42 : Cond := (nm "fe_sub", 0, 96, 485) :: c41
theorem c42_ok : CondOk σ c42 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c41) s5_sound.1 (tCL_sound c41_ok)
    (p := declPair Guest.Software.guestFn_fe_sub)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 664) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 96) (B := 485) (by decide_cbv)) c41_ok

def c43 : Cond := (nm "fe_sub", 0, 256, 1285) :: c42
theorem c43_ok : CondOk σ c43 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c42) s5_sound.1 (tCL_sound c42_ok)
    (p := declPair Guest.Software.guestFn_fe_sub)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 664) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 256) (B := 1285) (by decide_cbv)) c42_ok

def c44 : Cond := (nm "fe_sub", 0, 4096, 20485) :: c43
theorem c44_ok : CondOk σ c44 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c43) s5_sound.1 (tCL_sound c43_ok)
    (p := declPair Guest.Software.guestFn_fe_sub)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 664) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 4096) (B := 20485) (by decide_cbv)) c43_ok

def c45 : Cond := (nm "fe_neg", 0, 1, 8) :: c44
theorem c45_ok : CondOk σ c45 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c44) s5_sound.1 (tCL_sound c44_ok)
    (p := declPair Guest.Software.guestFn_fe_neg)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 665) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 1) (B := 8) (by decide_cbv)) c44_ok

def c46 : Cond := (nm "fe_neg", 0, 2, 12) :: c45
theorem c46_ok : CondOk σ c46 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c45) s5_sound.1 (tCL_sound c45_ok)
    (p := declPair Guest.Software.guestFn_fe_neg)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 665) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 2) (B := 12) (by decide_cbv)) c45_ok

def c47 : Cond := (nm "fe_neg", 0, 4, 20) :: c46
theorem c47_ok : CondOk σ c47 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c46) s5_sound.1 (tCL_sound c46_ok)
    (p := declPair Guest.Software.guestFn_fe_neg)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 665) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 4) (B := 20) (by decide_cbv)) c46_ok

def c48 : Cond := (nm "fe_neg", 0, 12, 52) :: c47
theorem c48_ok : CondOk σ c48 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c47) s5_sound.1 (tCL_sound c47_ok)
    (p := declPair Guest.Software.guestFn_fe_neg)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 665) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 12) (B := 52) (by decide_cbv)) c47_ok

def c49 : Cond := (nm "fe_neg", 0, 16, 68) :: c48
theorem c49_ok : CondOk σ c49 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c48) s5_sound.1 (tCL_sound c48_ok)
    (p := declPair Guest.Software.guestFn_fe_neg)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 665) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 16) (B := 68) (by decide_cbv)) c48_ok

def c50 : Cond := (nm "fe_neg", 0, 32, 132) :: c49
theorem c50_ok : CondOk σ c50 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c49) s5_sound.1 (tCL_sound c49_ok)
    (p := declPair Guest.Software.guestFn_fe_neg)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 665) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 32) (B := 132) (by decide_cbv)) c49_ok

def c51 : Cond := (nm "fe_neg", 0, 48, 196) :: c50
theorem c51_ok : CondOk σ c51 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c50) s5_sound.1 (tCL_sound c50_ok)
    (p := declPair Guest.Software.guestFn_fe_neg)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 665) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 48) (B := 196) (by decide_cbv)) c50_ok

def c52 : Cond := (nm "fe_neg", 0, 64, 260) :: c51
theorem c52_ok : CondOk σ c52 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c51) s5_sound.1 (tCL_sound c51_ok)
    (p := declPair Guest.Software.guestFn_fe_neg)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 665) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 64) (B := 260) (by decide_cbv)) c51_ok

def c53 : Cond := (nm "fe_neg", 0, 96, 388) :: c52
theorem c53_ok : CondOk σ c53 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c52) s5_sound.1 (tCL_sound c52_ok)
    (p := declPair Guest.Software.guestFn_fe_neg)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 665) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 96) (B := 388) (by decide_cbv)) c52_ok

def c54 : Cond := (nm "fe_neg", 0, 256, 1028) :: c53
theorem c54_ok : CondOk σ c54 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c53) s5_sound.1 (tCL_sound c53_ok)
    (p := declPair Guest.Software.guestFn_fe_neg)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 665) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 256) (B := 1028) (by decide_cbv)) c53_ok

def c55 : Cond := (nm "fe_neg", 0, 4096, 16388) :: c54
theorem c55_ok : CondOk σ c55 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c54) s5_sound.1 (tCL_sound c54_ok)
    (p := declPair Guest.Software.guestFn_fe_neg)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 665) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 4096) (B := 16388) (by decide_cbv)) c54_ok

end InitECandidate.Solver.KeyF
