import InitECandidate.Solver.KeyF.T7

/-! `costF` table, part 8: events 141–160 of 305. -/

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

def c134 : Cond := (nm "ecp_add", 0, 4, 1320461) :: c133
theorem c134_ok : CondOk σ c134 :=
  condOk_cons (calleeA (tU := fun g => s7.1.lookup g) (tC := tCL c133) s7_sound.1 (tCL_sound c133_ok)
    (p := declPair Guest.Software.guestFn_ecp_add)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 674) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 4) (B := 1320461) (by decide_cbv)) c133_ok

def c135 : Cond := (nm "ecp_add", 0, 12, 1360925) :: c134
theorem c135_ok : CondOk σ c135 :=
  condOk_cons (calleeA (tU := fun g => s7.1.lookup g) (tC := tCL c134) s7_sound.1 (tCL_sound c134_ok)
    (p := declPair Guest.Software.guestFn_ecp_add)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 674) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 12) (B := 1360925) (by decide_cbv)) c134_ok

def c136 : Cond := (nm "ecp_add", 0, 16, 1377317) :: c135
theorem c136_ok : CondOk σ c136 :=
  condOk_cons (calleeA (tU := fun g => s7.1.lookup g) (tC := tCL c135) s7_sound.1 (tCL_sound c135_ok)
    (p := declPair Guest.Software.guestFn_ecp_add)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 674) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 16) (B := 1377317) (by decide_cbv)) c135_ok

def c137 : Cond := (nm "ecp_add", 0, 32, 1442885) :: c136
theorem c137_ok : CondOk σ c137 :=
  condOk_cons (calleeA (tU := fun g => s7.1.lookup g) (tC := tCL c136) s7_sound.1 (tCL_sound c136_ok)
    (p := declPair Guest.Software.guestFn_ecp_add)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 674) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 32) (B := 1442885) (by decide_cbv)) c136_ok

def c138 : Cond := (nm "ecp_add", 0, 48, 274879382693) :: c137
theorem c138_ok : CondOk σ c138 :=
  condOk_cons (calleeA (tU := fun g => s7.1.lookup g) (tC := tCL c137) s7_sound.1 (tCL_sound c137_ok)
    (p := declPair Guest.Software.guestFn_ecp_add)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 674) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 48) (B := 274879382693) (by decide_cbv)) c137_ok

def c139 : Cond := (nm "ecp_add", 0, 64, 274879448261) :: c138
theorem c139_ok : CondOk σ c139 :=
  condOk_cons (calleeA (tU := fun g => s7.1.lookup g) (tC := tCL c138) s7_sound.1 (tCL_sound c138_ok)
    (p := declPair Guest.Software.guestFn_ecp_add)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 674) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 64) (B := 274879448261) (by decide_cbv)) c138_ok

def c140 : Cond := (nm "ecp_add", 0, 96, 274879579397) :: c139
theorem c140_ok : CondOk σ c140 :=
  condOk_cons (calleeA (tU := fun g => s7.1.lookup g) (tC := tCL c139) s7_sound.1 (tCL_sound c139_ok)
    (p := declPair Guest.Software.guestFn_ecp_add)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 674) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 96) (B := 274879579397) (by decide_cbv)) c139_ok

def c141 : Cond := (nm "ecp_add", 0, 256, 36893489934127638437) :: c140
theorem c141_ok : CondOk σ c141 :=
  condOk_cons (calleeA (tU := fun g => s7.1.lookup g) (tC := tCL c140) s7_sound.1 (tCL_sound c140_ok)
    (p := declPair Guest.Software.guestFn_ecp_add)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 674) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 256) (B := 36893489934127638437) (by decide_cbv)) c140_ok

def c142 : Cond := (nm "ecp_add", 0, 4096, 36893489934143374757) :: c141
theorem c142_ok : CondOk σ c142 :=
  condOk_cons (calleeA (tU := fun g => s7.1.lookup g) (tC := tCL c141) s7_sound.1 (tCL_sound c141_ok)
    (p := declPair Guest.Software.guestFn_ecp_add)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 674) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 4096) (B := 36893489934143374757) (by decide_cbv)) c141_ok

def s8 : TblState := overrideCost s7 (nm "ecp_linefunc") 6125082604576892343613568274857787393331
theorem s8_sound : StateSound σ guestCtx s8 :=
  overrideCost_sound s7_sound (calleeT (tU := fun g => s7.1.lookup g) (tC := tCL c142) s7_sound.1
    (tCL_sound c142_ok) (p := declPair Guest.Software.guestFn_ecp_linefunc)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 676) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

def c143 : Cond := (nm "ecp_linefunc", 0, 1, 528000) :: c142
theorem c143_ok : CondOk σ c143 :=
  condOk_cons (calleeA (tU := fun g => s8.1.lookup g) (tC := tCL c142) s8_sound.1 (tCL_sound c142_ok)
    (p := declPair Guest.Software.guestFn_ecp_linefunc)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 676) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 1) (B := 528000) (by decide_cbv)) c142_ok

def c144 : Cond := (nm "ecp_linefunc", 0, 2, 529247) :: c143
theorem c144_ok : CondOk σ c144 :=
  condOk_cons (calleeA (tU := fun g => s8.1.lookup g) (tC := tCL c143) s8_sound.1 (tCL_sound c143_ok)
    (p := declPair Guest.Software.guestFn_ecp_linefunc)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 676) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 2) (B := 529247) (by decide_cbv)) c143_ok

def c145 : Cond := (nm "ecp_linefunc", 0, 4, 531997) :: c144
theorem c145_ok : CondOk σ c145 :=
  condOk_cons (calleeA (tU := fun g => s8.1.lookup g) (tC := tCL c144) s8_sound.1 (tCL_sound c144_ok)
    (p := declPair Guest.Software.guestFn_ecp_linefunc)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 676) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 4) (B := 531997) (by decide_cbv)) c144_ok

def c146 : Cond := (nm "ecp_linefunc", 0, 12, 549141) :: c145
theorem c146_ok : CondOk σ c146 :=
  condOk_cons (calleeA (tU := fun g => s8.1.lookup g) (tC := tCL c145) s8_sound.1 (tCL_sound c145_ok)
    (p := declPair Guest.Software.guestFn_ecp_linefunc)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 676) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 12) (B := 549141) (by decide_cbv)) c145_ok

def c147 : Cond := (nm "ecp_linefunc", 0, 16, 553873) :: c146
theorem c147_ok : CondOk σ c147 :=
  condOk_cons (calleeA (tU := fun g => s8.1.lookup g) (tC := tCL c146) s8_sound.1 (tCL_sound c146_ok)
    (p := declPair Guest.Software.guestFn_ecp_linefunc)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 676) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 16) (B := 553873) (by decide_cbv)) c146_ok

def c148 : Cond := (nm "ecp_linefunc", 0, 32, 572801) :: c147
theorem c148_ok : CondOk σ c148 :=
  condOk_cons (calleeA (tU := fun g => s8.1.lookup g) (tC := tCL c147) s8_sound.1 (tCL_sound c147_ok)
    (p := declPair Guest.Software.guestFn_ecp_linefunc)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 676) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 32) (B := 572801) (by decide_cbv)) c147_ok

def c149 : Cond := (nm "ecp_linefunc", 0, 48, 591729) :: c148
theorem c149_ok : CondOk σ c149 :=
  condOk_cons (calleeA (tU := fun g => s8.1.lookup g) (tC := tCL c148) s8_sound.1 (tCL_sound c148_ok)
    (p := declPair Guest.Software.guestFn_ecp_linefunc)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 676) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 48) (B := 591729) (by decide_cbv)) c148_ok

def c150 : Cond := (nm "ecp_linefunc", 0, 64, 610657) :: c149
theorem c150_ok : CondOk σ c150 :=
  condOk_cons (calleeA (tU := fun g => s8.1.lookup g) (tC := tCL c149) s8_sound.1 (tCL_sound c149_ok)
    (p := declPair Guest.Software.guestFn_ecp_linefunc)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 676) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 64) (B := 610657) (by decide_cbv)) c149_ok

def c151 : Cond := (nm "ecp_linefunc", 0, 96, 648513) :: c150
theorem c151_ok : CondOk σ c151 :=
  condOk_cons (calleeA (tU := fun g => s8.1.lookup g) (tC := tCL c150) s8_sound.1 (tCL_sound c150_ok)
    (p := declPair Guest.Software.guestFn_ecp_linefunc)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 676) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 96) (B := 648513) (by decide_cbv)) c150_ok

def c152 : Cond := (nm "ecp_linefunc", 0, 256, 36893488422297697149) :: c151
theorem c152_ok : CondOk σ c152 :=
  condOk_cons (calleeA (tU := fun g => s8.1.lookup g) (tC := tCL c151) s8_sound.1 (tCL_sound c151_ok)
    (p := declPair Guest.Software.guestFn_ecp_linefunc)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 676) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 256) (B := 36893488422297697149) (by decide_cbv)) c151_ok

end InitECandidate.Solver.KeyF
