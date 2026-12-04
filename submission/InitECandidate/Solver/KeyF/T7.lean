import InitECandidate.Solver.KeyF.T6

/-! `costF` table, part 7: events 121–140 of 305. -/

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

def c116 : Cond := (nm "ecp_is_inf", 0, 16, 4099) :: c115
theorem c116_ok : CondOk σ c116 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c115) s5_sound.1 (tCL_sound c115_ok)
    (p := declPair Guest.Software.guestFn_ecp_is_inf)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 672) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 16) (B := 4099) (by decide_cbv)) c115_ok

def c117 : Cond := (nm "ecp_is_inf", 0, 32, 4099) :: c116
theorem c117_ok : CondOk σ c117 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c116) s5_sound.1 (tCL_sound c116_ok)
    (p := declPair Guest.Software.guestFn_ecp_is_inf)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 672) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 32) (B := 4099) (by decide_cbv)) c116_ok

def c118 : Cond := (nm "ecp_is_inf", 0, 48, 4099) :: c117
theorem c118_ok : CondOk σ c118 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c117) s5_sound.1 (tCL_sound c117_ok)
    (p := declPair Guest.Software.guestFn_ecp_is_inf)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 672) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 48) (B := 4099) (by decide_cbv)) c117_ok

def c119 : Cond := (nm "ecp_is_inf", 0, 64, 4099) :: c118
theorem c119_ok : CondOk σ c119 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c118) s5_sound.1 (tCL_sound c118_ok)
    (p := declPair Guest.Software.guestFn_ecp_is_inf)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 672) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 64) (B := 4099) (by decide_cbv)) c118_ok

def c120 : Cond := (nm "ecp_is_inf", 0, 96, 4099) :: c119
theorem c120_ok : CondOk σ c120 :=
  condOk_cons (calleeA (tU := fun g => s5.1.lookup g) (tC := tCL c119) s5_sound.1 (tCL_sound c119_ok)
    (p := declPair Guest.Software.guestFn_ecp_is_inf)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 672) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 96) (B := 4099) (by decide_cbv)) c119_ok

def s6 : TblState := overrideCost s5 (nm "ecp_double") 18375247813730677029623219716120847582813
theorem s6_sound : StateSound σ guestCtx s6 :=
  overrideCost_sound s5_sound (calleeT (tU := fun g => s5.1.lookup g) (tC := tCL c120) s5_sound.1
    (tCL_sound c120_ok) (p := declPair Guest.Software.guestFn_ecp_double)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 673) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

def c121 : Cond := (nm "ecp_double", 0, 1, 581864) :: c120
theorem c121_ok : CondOk σ c121 :=
  condOk_cons (calleeA (tU := fun g => s6.1.lookup g) (tC := tCL c120) s6_sound.1 (tCL_sound c120_ok)
    (p := declPair Guest.Software.guestFn_ecp_double)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 673) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 1) (B := 581864) (by decide_cbv)) c120_ok

def c122 : Cond := (nm "ecp_double", 0, 2, 585353) :: c121
theorem c122_ok : CondOk σ c122 :=
  condOk_cons (calleeA (tU := fun g => s6.1.lookup g) (tC := tCL c121) s6_sound.1 (tCL_sound c121_ok)
    (p := declPair Guest.Software.guestFn_ecp_double)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 673) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 2) (B := 585353) (by decide_cbv)) c121_ok

def c123 : Cond := (nm "ecp_double", 0, 4, 592331) :: c122
theorem c123_ok : CondOk σ c123 :=
  condOk_cons (calleeA (tU := fun g => s6.1.lookup g) (tC := tCL c122) s6_sound.1 (tCL_sound c122_ok)
    (p := declPair Guest.Software.guestFn_ecp_double)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 673) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 4) (B := 592331) (by decide_cbv)) c122_ok

def c124 : Cond := (nm "ecp_double", 0, 12, 620243) :: c123
theorem c124_ok : CondOk σ c124 :=
  condOk_cons (calleeA (tU := fun g => s6.1.lookup g) (tC := tCL c123) s6_sound.1 (tCL_sound c123_ok)
    (p := declPair Guest.Software.guestFn_ecp_double)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 673) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 12) (B := 620243) (by decide_cbv)) c123_ok

def c125 : Cond := (nm "ecp_double", 0, 16, 634199) :: c124
theorem c125_ok : CondOk σ c125 :=
  condOk_cons (calleeA (tU := fun g => s6.1.lookup g) (tC := tCL c124) s6_sound.1 (tCL_sound c124_ok)
    (p := declPair Guest.Software.guestFn_ecp_double)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 673) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 16) (B := 634199) (by decide_cbv)) c124_ok

def c126 : Cond := (nm "ecp_double", 0, 32, 690023) :: c125
theorem c126_ok : CondOk σ c126 :=
  condOk_cons (calleeA (tU := fun g => s6.1.lookup g) (tC := tCL c125) s6_sound.1 (tCL_sound c125_ok)
    (p := declPair Guest.Software.guestFn_ecp_double)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 673) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 32) (B := 690023) (by decide_cbv)) c125_ok

def c127 : Cond := (nm "ecp_double", 0, 48, 745847) :: c126
theorem c127_ok : CondOk σ c127 :=
  condOk_cons (calleeA (tU := fun g => s6.1.lookup g) (tC := tCL c126) s6_sound.1 (tCL_sound c126_ok)
    (p := declPair Guest.Software.guestFn_ecp_double)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 673) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 48) (B := 745847) (by decide_cbv)) c126_ok

def c128 : Cond := (nm "ecp_double", 0, 64, 801671) :: c127
theorem c128_ok : CondOk σ c128 :=
  condOk_cons (calleeA (tU := fun g => s6.1.lookup g) (tC := tCL c127) s6_sound.1 (tCL_sound c127_ok)
    (p := declPair Guest.Software.guestFn_ecp_double)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 673) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 64) (B := 801671) (by decide_cbv)) c127_ok

def c129 : Cond := (nm "ecp_double", 0, 96, 913319) :: c128
theorem c129_ok : CondOk σ c129 :=
  condOk_cons (calleeA (tU := fun g => s6.1.lookup g) (tC := tCL c128) s6_sound.1 (tCL_sound c128_ok)
    (p := declPair Guest.Software.guestFn_ecp_double)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 673) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 96) (B := 913319) (by decide_cbv)) c128_ok

def c130 : Cond := (nm "ecp_double", 0, 256, 412318282919) :: c129
theorem c130_ok : CondOk σ c130 :=
  condOk_cons (calleeA (tU := fun g => s6.1.lookup g) (tC := tCL c129) s6_sound.1 (tCL_sound c129_ok)
    (p := declPair Guest.Software.guestFn_ecp_double)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 673) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 256) (B := 412318282919) (by decide_cbv)) c129_ok

def c131 : Cond := (nm "ecp_double", 0, 4096, 412331680679) :: c130
theorem c131_ok : CondOk σ c131 :=
  condOk_cons (calleeA (tU := fun g => s6.1.lookup g) (tC := tCL c130) s6_sound.1 (tCL_sound c130_ok)
    (p := declPair Guest.Software.guestFn_ecp_double)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 673) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 4096) (B := 412331680679) (by decide_cbv)) c130_ok

def s7 : TblState := overrideCost s6 (nm "ecp_add") 21437789116019123201771268620287757817380
theorem s7_sound : StateSound σ guestCtx s7 :=
  overrideCost_sound s6_sound (calleeT (tU := fun g => s6.1.lookup g) (tC := tCL c131) s6_sound.1
    (tCL_sound c131_ok) (p := declPair Guest.Software.guestFn_ecp_add)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 674) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

def c132 : Cond := (nm "ecp_add", 0, 1, 1307719) :: c131
theorem c132_ok : CondOk σ c132 :=
  condOk_cons (calleeA (tU := fun g => s7.1.lookup g) (tC := tCL c131) s7_sound.1 (tCL_sound c131_ok)
    (p := declPair Guest.Software.guestFn_ecp_add)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 674) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 1) (B := 1307719) (by decide_cbv)) c131_ok

def c133 : Cond := (nm "ecp_add", 0, 2, 1311881) :: c132
theorem c133_ok : CondOk σ c133 :=
  condOk_cons (calleeA (tU := fun g => s7.1.lookup g) (tC := tCL c132) s7_sound.1 (tCL_sound c132_ok)
    (p := declPair Guest.Software.guestFn_ecp_add)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 674) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 2) (B := 1311881) (by decide_cbv)) c132_ok

end InitECandidate.Solver.KeyF
