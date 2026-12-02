import InitECandidate.Solver.KeyF.T4

/-! `costF` table, part 5: events 81–100 of 305. -/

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

def c76 : Cond := (nm "fe_eq", 0, 1, 16389) :: c75
theorem c76_ok : CondOk σ c76 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c75) s5_sound.1 (tCL_sound c75_ok)
    (p := declPair Guest.Software.guestFn_fe_eq)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 668) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 1) (B := 16389) (by decide_cbv)) c75_ok

def c77 : Cond := (nm "fe_eq", 0, 2, 16389) :: c76
theorem c77_ok : CondOk σ c77 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c76) s5_sound.1 (tCL_sound c76_ok)
    (p := declPair Guest.Software.guestFn_fe_eq)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 668) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 2) (B := 16389) (by decide_cbv)) c76_ok

def c78 : Cond := (nm "fe_eq", 0, 4, 16389) :: c77
theorem c78_ok : CondOk σ c78 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c77) s5_sound.1 (tCL_sound c77_ok)
    (p := declPair Guest.Software.guestFn_fe_eq)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 668) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 4) (B := 16389) (by decide_cbv)) c77_ok

def c79 : Cond := (nm "fe_eq", 0, 12, 16389) :: c78
theorem c79_ok : CondOk σ c79 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c78) s5_sound.1 (tCL_sound c78_ok)
    (p := declPair Guest.Software.guestFn_fe_eq)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 668) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 12) (B := 16389) (by decide_cbv)) c78_ok

def c80 : Cond := (nm "fe_eq", 0, 16, 16389) :: c79
theorem c80_ok : CondOk σ c80 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c79) s5_sound.1 (tCL_sound c79_ok)
    (p := declPair Guest.Software.guestFn_fe_eq)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 668) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 16) (B := 16389) (by decide_cbv)) c79_ok

def c81 : Cond := (nm "fe_eq", 0, 32, 16389) :: c80
theorem c81_ok : CondOk σ c81 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c80) s5_sound.1 (tCL_sound c80_ok)
    (p := declPair Guest.Software.guestFn_fe_eq)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 668) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 32) (B := 16389) (by decide_cbv)) c80_ok

def c82 : Cond := (nm "fe_eq", 0, 48, 16389) :: c81
theorem c82_ok : CondOk σ c82 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c81) s5_sound.1 (tCL_sound c81_ok)
    (p := declPair Guest.Software.guestFn_fe_eq)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 668) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 48) (B := 16389) (by decide_cbv)) c81_ok

def c83 : Cond := (nm "fe_eq", 0, 64, 16389) :: c82
theorem c83_ok : CondOk σ c83 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c82) s5_sound.1 (tCL_sound c82_ok)
    (p := declPair Guest.Software.guestFn_fe_eq)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 668) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 64) (B := 16389) (by decide_cbv)) c82_ok

def c84 : Cond := (nm "fe_eq", 0, 96, 16389) :: c83
theorem c84_ok : CondOk σ c84 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c83) s5_sound.1 (tCL_sound c83_ok)
    (p := declPair Guest.Software.guestFn_fe_eq)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 668) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 96) (B := 16389) (by decide_cbv)) c83_ok

def c85 : Cond := (nm "fe_set_zero", 0, 1, 16389) :: c84
theorem c85_ok : CondOk σ c85 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c84) s5_sound.1 (tCL_sound c84_ok)
    (p := declPair Guest.Software.guestFn_fe_set_zero)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 669) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 1) (B := 16389) (by decide_cbv)) c84_ok

def c86 : Cond := (nm "fe_set_zero", 0, 2, 16389) :: c85
theorem c86_ok : CondOk σ c86 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c85) s5_sound.1 (tCL_sound c85_ok)
    (p := declPair Guest.Software.guestFn_fe_set_zero)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 669) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 2) (B := 16389) (by decide_cbv)) c85_ok

def c87 : Cond := (nm "fe_set_zero", 0, 4, 16389) :: c86
theorem c87_ok : CondOk σ c87 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c86) s5_sound.1 (tCL_sound c86_ok)
    (p := declPair Guest.Software.guestFn_fe_set_zero)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 669) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 4) (B := 16389) (by decide_cbv)) c86_ok

def c88 : Cond := (nm "fe_set_zero", 0, 12, 16389) :: c87
theorem c88_ok : CondOk σ c88 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c87) s5_sound.1 (tCL_sound c87_ok)
    (p := declPair Guest.Software.guestFn_fe_set_zero)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 669) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 12) (B := 16389) (by decide_cbv)) c87_ok

def c89 : Cond := (nm "fe_set_zero", 0, 16, 16389) :: c88
theorem c89_ok : CondOk σ c89 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c88) s5_sound.1 (tCL_sound c88_ok)
    (p := declPair Guest.Software.guestFn_fe_set_zero)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 669) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 16) (B := 16389) (by decide_cbv)) c88_ok

def c90 : Cond := (nm "fe_set_zero", 0, 32, 16389) :: c89
theorem c90_ok : CondOk σ c90 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c89) s5_sound.1 (tCL_sound c89_ok)
    (p := declPair Guest.Software.guestFn_fe_set_zero)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 669) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 32) (B := 16389) (by decide_cbv)) c89_ok

def c91 : Cond := (nm "fe_set_zero", 0, 48, 16389) :: c90
theorem c91_ok : CondOk σ c91 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c90) s5_sound.1 (tCL_sound c90_ok)
    (p := declPair Guest.Software.guestFn_fe_set_zero)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 669) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 48) (B := 16389) (by decide_cbv)) c90_ok

def c92 : Cond := (nm "fe_set_zero", 0, 64, 16389) :: c91
theorem c92_ok : CondOk σ c92 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c91) s5_sound.1 (tCL_sound c91_ok)
    (p := declPair Guest.Software.guestFn_fe_set_zero)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 669) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 64) (B := 16389) (by decide_cbv)) c91_ok

def c93 : Cond := (nm "fe_set_zero", 0, 96, 16389) :: c92
theorem c93_ok : CondOk σ c93 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c92) s5_sound.1 (tCL_sound c92_ok)
    (p := declPair Guest.Software.guestFn_fe_set_zero)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 669) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 96) (B := 16389) (by decide_cbv)) c92_ok

def c94 : Cond := (nm "fe_set_one", 0, 1, 16389) :: c93
theorem c94_ok : CondOk σ c94 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c93) s5_sound.1 (tCL_sound c93_ok)
    (p := declPair Guest.Software.guestFn_fe_set_one)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 670) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 1) (B := 16389) (by decide_cbv)) c93_ok

def c95 : Cond := (nm "fe_set_one", 0, 2, 16389) :: c94
theorem c95_ok : CondOk σ c95 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c94) s5_sound.1 (tCL_sound c94_ok)
    (p := declPair Guest.Software.guestFn_fe_set_one)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 670) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 2) (B := 16389) (by decide_cbv)) c94_ok

end InitECandidate.Solver.KeyF
