import InitECandidate.Solver.KeyF.T5

/-! `costF` table, part 6: events 101–120 of 305. -/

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

def c96 : Cond := (nm "fe_set_one", 0, 4, 16389) :: c95
theorem c96_ok : CondOk σ c96 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c95) s5_sound.1 (tCL_sound c95_ok)
    (p := declPair Guest.Software.guestFn_fe_set_one)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 670) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 4) (B := 16389) (by decide_cbv)) c95_ok

def c97 : Cond := (nm "fe_set_one", 0, 12, 16389) :: c96
theorem c97_ok : CondOk σ c97 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c96) s5_sound.1 (tCL_sound c96_ok)
    (p := declPair Guest.Software.guestFn_fe_set_one)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 670) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 12) (B := 16389) (by decide_cbv)) c96_ok

def c98 : Cond := (nm "fe_set_one", 0, 16, 16389) :: c97
theorem c98_ok : CondOk σ c98 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c97) s5_sound.1 (tCL_sound c97_ok)
    (p := declPair Guest.Software.guestFn_fe_set_one)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 670) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 16) (B := 16389) (by decide_cbv)) c97_ok

def c99 : Cond := (nm "fe_set_one", 0, 32, 16389) :: c98
theorem c99_ok : CondOk σ c99 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c98) s5_sound.1 (tCL_sound c98_ok)
    (p := declPair Guest.Software.guestFn_fe_set_one)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 670) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 32) (B := 16389) (by decide_cbv)) c98_ok

def c100 : Cond := (nm "fe_set_one", 0, 48, 16389) :: c99
theorem c100_ok : CondOk σ c100 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c99) s5_sound.1 (tCL_sound c99_ok)
    (p := declPair Guest.Software.guestFn_fe_set_one)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 670) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 48) (B := 16389) (by decide_cbv)) c99_ok

def c101 : Cond := (nm "fe_set_one", 0, 64, 16389) :: c100
theorem c101_ok : CondOk σ c101 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c100) s5_sound.1 (tCL_sound c100_ok)
    (p := declPair Guest.Software.guestFn_fe_set_one)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 670) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 64) (B := 16389) (by decide_cbv)) c100_ok

def c102 : Cond := (nm "fe_set_one", 0, 96, 16389) :: c101
theorem c102_ok : CondOk σ c102 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c101) s5_sound.1 (tCL_sound c101_ok)
    (p := declPair Guest.Software.guestFn_fe_set_one)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 670) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 96) (B := 16389) (by decide_cbv)) c101_ok

def c103 : Cond := (nm "ecp_set_inf", 0, 1, 49170) :: c102
theorem c103_ok : CondOk σ c103 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c102) s5_sound.1 (tCL_sound c102_ok)
    (p := declPair Guest.Software.guestFn_ecp_set_inf)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 671) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 1) (B := 49170) (by decide_cbv)) c102_ok

def c104 : Cond := (nm "ecp_set_inf", 0, 2, 49170) :: c103
theorem c104_ok : CondOk σ c104 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c103) s5_sound.1 (tCL_sound c103_ok)
    (p := declPair Guest.Software.guestFn_ecp_set_inf)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 671) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 2) (B := 49170) (by decide_cbv)) c103_ok

def c105 : Cond := (nm "ecp_set_inf", 0, 4, 49170) :: c104
theorem c105_ok : CondOk σ c105 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c104) s5_sound.1 (tCL_sound c104_ok)
    (p := declPair Guest.Software.guestFn_ecp_set_inf)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 671) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 4) (B := 49170) (by decide_cbv)) c104_ok

def c106 : Cond := (nm "ecp_set_inf", 0, 12, 49170) :: c105
theorem c106_ok : CondOk σ c106 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c105) s5_sound.1 (tCL_sound c105_ok)
    (p := declPair Guest.Software.guestFn_ecp_set_inf)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 671) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 12) (B := 49170) (by decide_cbv)) c105_ok

def c107 : Cond := (nm "ecp_set_inf", 0, 16, 49170) :: c106
theorem c107_ok : CondOk σ c107 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c106) s5_sound.1 (tCL_sound c106_ok)
    (p := declPair Guest.Software.guestFn_ecp_set_inf)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 671) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 16) (B := 49170) (by decide_cbv)) c106_ok

def c108 : Cond := (nm "ecp_set_inf", 0, 32, 49170) :: c107
theorem c108_ok : CondOk σ c108 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c107) s5_sound.1 (tCL_sound c107_ok)
    (p := declPair Guest.Software.guestFn_ecp_set_inf)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 671) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 32) (B := 49170) (by decide_cbv)) c107_ok

def c109 : Cond := (nm "ecp_set_inf", 0, 48, 49170) :: c108
theorem c109_ok : CondOk σ c109 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c108) s5_sound.1 (tCL_sound c108_ok)
    (p := declPair Guest.Software.guestFn_ecp_set_inf)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 671) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 48) (B := 49170) (by decide_cbv)) c108_ok

def c110 : Cond := (nm "ecp_set_inf", 0, 64, 49170) :: c109
theorem c110_ok : CondOk σ c110 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c109) s5_sound.1 (tCL_sound c109_ok)
    (p := declPair Guest.Software.guestFn_ecp_set_inf)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 671) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 64) (B := 49170) (by decide_cbv)) c109_ok

def c111 : Cond := (nm "ecp_set_inf", 0, 96, 49170) :: c110
theorem c111_ok : CondOk σ c111 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c110) s5_sound.1 (tCL_sound c110_ok)
    (p := declPair Guest.Software.guestFn_ecp_set_inf)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 671) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 96) (B := 49170) (by decide_cbv)) c110_ok

def c112 : Cond := (nm "ecp_is_inf", 0, 1, 35) :: c111
theorem c112_ok : CondOk σ c112 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c111) s5_sound.1 (tCL_sound c111_ok)
    (p := declPair Guest.Software.guestFn_ecp_is_inf)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 672) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 1) (B := 35) (by decide_cbv)) c111_ok

def c113 : Cond := (nm "ecp_is_inf", 0, 2, 67) :: c112
theorem c113_ok : CondOk σ c113 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c112) s5_sound.1 (tCL_sound c112_ok)
    (p := declPair Guest.Software.guestFn_ecp_is_inf)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 672) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 2) (B := 67) (by decide_cbv)) c112_ok

def c114 : Cond := (nm "ecp_is_inf", 0, 4, 259) :: c113
theorem c114_ok : CondOk σ c114 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c113) s5_sound.1 (tCL_sound c113_ok)
    (p := declPair Guest.Software.guestFn_ecp_is_inf)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 672) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 4) (B := 259) (by decide_cbv)) c113_ok

def c115 : Cond := (nm "ecp_is_inf", 0, 12, 4099) :: c114
theorem c115_ok : CondOk σ c115 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c114) s5_sound.1 (tCL_sound c114_ok)
    (p := declPair Guest.Software.guestFn_ecp_is_inf)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 672) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 12) (B := 4099) (by decide_cbv)) c114_ok

end InitECandidate.Solver.KeyF
