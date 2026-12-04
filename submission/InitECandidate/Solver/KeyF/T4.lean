import InitECandidate.Solver.KeyF.T3

/-! `costF` table, part 4: events 61–80 of 305. -/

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

def c56 : Cond := (nm "fe_mul_small", 0, 1, 1158) :: c55
theorem c56_ok : CondOk σ c56 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c55) s5_sound.1 (tCL_sound c55_ok)
    (p := declPair Guest.Software.guestFn_fe_mul_small)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 666) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 1) (B := 1158) (by decide_cbv)) c55_ok

def c57 : Cond := (nm "fe_mul_small", 0, 2, 1737) :: c56
theorem c57_ok : CondOk σ c57 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c56) s5_sound.1 (tCL_sound c56_ok)
    (p := declPair Guest.Software.guestFn_fe_mul_small)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 666) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 2) (B := 1737) (by decide_cbv)) c56_ok

def c58 : Cond := (nm "fe_mul_small", 0, 4, 2895) :: c57
theorem c58_ok : CondOk σ c58 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c57) s5_sound.1 (tCL_sound c57_ok)
    (p := declPair Guest.Software.guestFn_fe_mul_small)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 666) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 4) (B := 2895) (by decide_cbv)) c57_ok

def c59 : Cond := (nm "fe_mul_small", 0, 12, 7527) :: c58
theorem c59_ok : CondOk σ c59 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c58) s5_sound.1 (tCL_sound c58_ok)
    (p := declPair Guest.Software.guestFn_fe_mul_small)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 666) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 12) (B := 7527) (by decide_cbv)) c58_ok

def c60 : Cond := (nm "fe_mul_small", 0, 16, 9843) :: c59
theorem c60_ok : CondOk σ c60 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c59) s5_sound.1 (tCL_sound c59_ok)
    (p := declPair Guest.Software.guestFn_fe_mul_small)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 666) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 16) (B := 9843) (by decide_cbv)) c59_ok

def c61 : Cond := (nm "fe_mul_small", 0, 32, 19107) :: c60
theorem c61_ok : CondOk σ c61 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c60) s5_sound.1 (tCL_sound c60_ok)
    (p := declPair Guest.Software.guestFn_fe_mul_small)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 666) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 32) (B := 19107) (by decide_cbv)) c60_ok

def c62 : Cond := (nm "fe_mul_small", 0, 48, 28371) :: c61
theorem c62_ok : CondOk σ c62 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c61) s5_sound.1 (tCL_sound c61_ok)
    (p := declPair Guest.Software.guestFn_fe_mul_small)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 666) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 48) (B := 28371) (by decide_cbv)) c61_ok

def c63 : Cond := (nm "fe_mul_small", 0, 64, 37635) :: c62
theorem c63_ok : CondOk σ c63 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c62) s5_sound.1 (tCL_sound c62_ok)
    (p := declPair Guest.Software.guestFn_fe_mul_small)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 666) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 64) (B := 37635) (by decide_cbv)) c62_ok

def c64 : Cond := (nm "fe_mul_small", 0, 96, 56163) :: c63
theorem c64_ok : CondOk σ c64 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c63) s5_sound.1 (tCL_sound c63_ok)
    (p := declPair Guest.Software.guestFn_fe_mul_small)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 666) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 96) (B := 56163) (by decide_cbv)) c63_ok

def c65 : Cond := (nm "fe_mul_small", 0, 256, 148803) :: c64
theorem c65_ok : CondOk σ c65 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c64) s5_sound.1 (tCL_sound c64_ok)
    (p := declPair Guest.Software.guestFn_fe_mul_small)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 666) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 256) (B := 148803) (by decide_cbv)) c64_ok

def c66 : Cond := (nm "fe_mul_small", 0, 4096, 2372163) :: c65
theorem c66_ok : CondOk σ c66 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c65) s5_sound.1 (tCL_sound c65_ok)
    (p := declPair Guest.Software.guestFn_fe_mul_small)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 666) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 4096) (B := 2372163) (by decide_cbv)) c65_ok

def c67 : Cond := (nm "fe_is_zero", 0, 1, 34) :: c66
theorem c67_ok : CondOk σ c67 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c66) s5_sound.1 (tCL_sound c66_ok)
    (p := declPair Guest.Software.guestFn_fe_is_zero)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 667) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 1) (B := 34) (by decide_cbv)) c66_ok

def c68 : Cond := (nm "fe_is_zero", 0, 2, 66) :: c67
theorem c68_ok : CondOk σ c68 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c67) s5_sound.1 (tCL_sound c67_ok)
    (p := declPair Guest.Software.guestFn_fe_is_zero)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 667) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 2) (B := 66) (by decide_cbv)) c67_ok

def c69 : Cond := (nm "fe_is_zero", 0, 4, 258) :: c68
theorem c69_ok : CondOk σ c69 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c68) s5_sound.1 (tCL_sound c68_ok)
    (p := declPair Guest.Software.guestFn_fe_is_zero)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 667) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 4) (B := 258) (by decide_cbv)) c68_ok

def c70 : Cond := (nm "fe_is_zero", 0, 12, 4098) :: c69
theorem c70_ok : CondOk σ c70 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c69) s5_sound.1 (tCL_sound c69_ok)
    (p := declPair Guest.Software.guestFn_fe_is_zero)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 667) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 12) (B := 4098) (by decide_cbv)) c69_ok

def c71 : Cond := (nm "fe_is_zero", 0, 16, 4098) :: c70
theorem c71_ok : CondOk σ c71 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c70) s5_sound.1 (tCL_sound c70_ok)
    (p := declPair Guest.Software.guestFn_fe_is_zero)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 667) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 16) (B := 4098) (by decide_cbv)) c70_ok

def c72 : Cond := (nm "fe_is_zero", 0, 32, 4098) :: c71
theorem c72_ok : CondOk σ c72 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c71) s5_sound.1 (tCL_sound c71_ok)
    (p := declPair Guest.Software.guestFn_fe_is_zero)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 667) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 32) (B := 4098) (by decide_cbv)) c71_ok

def c73 : Cond := (nm "fe_is_zero", 0, 48, 4098) :: c72
theorem c73_ok : CondOk σ c73 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c72) s5_sound.1 (tCL_sound c72_ok)
    (p := declPair Guest.Software.guestFn_fe_is_zero)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 667) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 48) (B := 4098) (by decide_cbv)) c72_ok

def c74 : Cond := (nm "fe_is_zero", 0, 64, 4098) :: c73
theorem c74_ok : CondOk σ c74 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c73) s5_sound.1 (tCL_sound c73_ok)
    (p := declPair Guest.Software.guestFn_fe_is_zero)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 667) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 64) (B := 4098) (by decide_cbv)) c73_ok

def c75 : Cond := (nm "fe_is_zero", 0, 96, 4098) :: c74
theorem c75_ok : CondOk σ c75 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c74) s5_sound.1 (tCL_sound c74_ok)
    (p := declPair Guest.Software.guestFn_fe_is_zero)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 667) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 96) (B := 4098) (by decide_cbv)) c74_ok

end InitECandidate.Solver.KeyF
