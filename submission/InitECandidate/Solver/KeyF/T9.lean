import InitECandidate.Solver.KeyF.T8

/-! `costF` table, part 9: events 161–180 of 305. -/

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

def c153 : Cond := (nm "ecp_linefunc", 0, 4096, 36893488422302201469) :: c152
theorem c153_ok : CondOk σ c153 :=
  condOk_cons (calleeA (tU := fun g => s8.1.lookup g) (tC := tCL c152) s8_sound.1 (tCL_sound c152_ok)
    (p := declPair Guest.Software.guestFn_ecp_linefunc)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 676) (by decide)) ⟨_, rfl⟩)
    (i := 0) (x := nm "fld") (by decide_cbv) (b := 4096) (B := 36893488422302201469) (by decide_cbv)) c152_ok

def s9 : TblState := overrideCost s8 (nm "fq12_twist") 18721
theorem s9_sound : StateSound σ guestCtx s9 :=
  overrideCost_sound s8_sound (calleeT (tU := fun g => s8.1.lookup g) (tC := tCL c153) s8_sound.1
    (tCL_sound c153_ok) (p := declPair Guest.Software.guestFn_fq12_twist)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 677) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

def s10 : TblState := overrideCost s9 (nm "fq12_cast") 16389
theorem s10_sound : StateSound σ guestCtx s10 :=
  overrideCost_sound s9_sound (calleeT (tU := fun g => s9.1.lookup g) (tC := tCL c153) s9_sound.1
    (tCL_sound c153_ok) (p := declPair Guest.Software.guestFn_fq12_cast)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 678) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

def s11 : TblState := overrideCost s10 (nm "fq12_frob") 8316
theorem s11_sound : StateSound σ guestCtx s11 :=
  overrideCost_sound s10_sound (calleeT (tU := fun g => s10.1.lookup g) (tC := tCL c153) s10_sound.1
    (tCL_sound c153_ok) (p := declPair Guest.Software.guestFn_fq12_frob)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 679) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

def c154 : Cond := (nm "fq_poly_deg", 1, 1, 70) :: c153
theorem c154_ok : CondOk σ c154 :=
  condOk_cons (calleeA (tU := fun g => s11.1.lookup g) (tC := tCL c153) s11_sound.1 (tCL_sound c153_ok)
    (p := declPair Guest.Software.guestFn_fq_poly_deg)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 680) (by decide)) ⟨_, rfl⟩)
    (i := 1) (x := nm "n") (by decide_cbv) (b := 1) (B := 70) (by decide_cbv)) c153_ok

def c155 : Cond := (nm "fq_poly_deg", 1, 2, 105) :: c154
theorem c155_ok : CondOk σ c155 :=
  condOk_cons (calleeA (tU := fun g => s11.1.lookup g) (tC := tCL c154) s11_sound.1 (tCL_sound c154_ok)
    (p := declPair Guest.Software.guestFn_fq_poly_deg)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 680) (by decide)) ⟨_, rfl⟩)
    (i := 1) (x := nm "n") (by decide_cbv) (b := 2) (B := 105) (by decide_cbv)) c154_ok

def c156 : Cond := (nm "fq_poly_deg", 1, 4, 175) :: c155
theorem c156_ok : CondOk σ c156 :=
  condOk_cons (calleeA (tU := fun g => s11.1.lookup g) (tC := tCL c155) s11_sound.1 (tCL_sound c155_ok)
    (p := declPair Guest.Software.guestFn_fq_poly_deg)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 680) (by decide)) ⟨_, rfl⟩)
    (i := 1) (x := nm "n") (by decide_cbv) (b := 4) (B := 175) (by decide_cbv)) c155_ok

def c157 : Cond := (nm "fq_poly_deg", 1, 12, 455) :: c156
theorem c157_ok : CondOk σ c157 :=
  condOk_cons (calleeA (tU := fun g => s11.1.lookup g) (tC := tCL c156) s11_sound.1 (tCL_sound c156_ok)
    (p := declPair Guest.Software.guestFn_fq_poly_deg)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 680) (by decide)) ⟨_, rfl⟩)
    (i := 1) (x := nm "n") (by decide_cbv) (b := 12) (B := 455) (by decide_cbv)) c156_ok

def c158 : Cond := (nm "fq_poly_deg", 1, 16, 595) :: c157
theorem c158_ok : CondOk σ c158 :=
  condOk_cons (calleeA (tU := fun g => s11.1.lookup g) (tC := tCL c157) s11_sound.1 (tCL_sound c157_ok)
    (p := declPair Guest.Software.guestFn_fq_poly_deg)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 680) (by decide)) ⟨_, rfl⟩)
    (i := 1) (x := nm "n") (by decide_cbv) (b := 16) (B := 595) (by decide_cbv)) c157_ok

def c159 : Cond := (nm "fq_poly_deg", 1, 32, 1155) :: c158
theorem c159_ok : CondOk σ c159 :=
  condOk_cons (calleeA (tU := fun g => s11.1.lookup g) (tC := tCL c158) s11_sound.1 (tCL_sound c158_ok)
    (p := declPair Guest.Software.guestFn_fq_poly_deg)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 680) (by decide)) ⟨_, rfl⟩)
    (i := 1) (x := nm "n") (by decide_cbv) (b := 32) (B := 1155) (by decide_cbv)) c158_ok

def c160 : Cond := (nm "fq_poly_deg", 1, 48, 1715) :: c159
theorem c160_ok : CondOk σ c160 :=
  condOk_cons (calleeA (tU := fun g => s11.1.lookup g) (tC := tCL c159) s11_sound.1 (tCL_sound c159_ok)
    (p := declPair Guest.Software.guestFn_fq_poly_deg)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 680) (by decide)) ⟨_, rfl⟩)
    (i := 1) (x := nm "n") (by decide_cbv) (b := 48) (B := 1715) (by decide_cbv)) c159_ok

def c161 : Cond := (nm "fq_poly_deg", 1, 64, 2275) :: c160
theorem c161_ok : CondOk σ c161 :=
  condOk_cons (calleeA (tU := fun g => s11.1.lookup g) (tC := tCL c160) s11_sound.1 (tCL_sound c160_ok)
    (p := declPair Guest.Software.guestFn_fq_poly_deg)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 680) (by decide)) ⟨_, rfl⟩)
    (i := 1) (x := nm "n") (by decide_cbv) (b := 64) (B := 2275) (by decide_cbv)) c160_ok

def c162 : Cond := (nm "fq_poly_deg", 1, 96, 3395) :: c161
theorem c162_ok : CondOk σ c162 :=
  condOk_cons (calleeA (tU := fun g => s11.1.lookup g) (tC := tCL c161) s11_sound.1 (tCL_sound c161_ok)
    (p := declPair Guest.Software.guestFn_fq_poly_deg)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 680) (by decide)) ⟨_, rfl⟩)
    (i := 1) (x := nm "n") (by decide_cbv) (b := 96) (B := 3395) (by decide_cbv)) c161_ok

def c163 : Cond := (nm "fq_poly_deg", 1, 256, 8995) :: c162
theorem c163_ok : CondOk σ c163 :=
  condOk_cons (calleeA (tU := fun g => s11.1.lookup g) (tC := tCL c162) s11_sound.1 (tCL_sound c162_ok)
    (p := declPair Guest.Software.guestFn_fq_poly_deg)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 680) (by decide)) ⟨_, rfl⟩)
    (i := 1) (x := nm "n") (by decide_cbv) (b := 256) (B := 8995) (by decide_cbv)) c162_ok

def c164 : Cond := (nm "fq_poly_deg", 1, 4096, 143395) :: c163
theorem c164_ok : CondOk σ c164 :=
  condOk_cons (calleeA (tU := fun g => s11.1.lookup g) (tC := tCL c163) s11_sound.1 (tCL_sound c163_ok)
    (p := declPair Guest.Software.guestFn_fq_poly_deg)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 680) (by decide)) ⟨_, rfl⟩)
    (i := 1) (x := nm "n") (by decide_cbv) (b := 4096) (B := 143395) (by decide_cbv)) c163_ok

def c165 : Cond := (nm "fq_poly_submul", 4, 1, 24) :: c164
theorem c165_ok : CondOk σ c165 :=
  condOk_cons (calleeA (tU := fun g => s11.1.lookup g) (tC := tCL c164) s11_sound.1 (tCL_sound c164_ok)
    (p := declPair Guest.Software.guestFn_fq_poly_submul)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 681) (by decide)) ⟨_, rfl⟩)
    (i := 4) (x := nm "db") (by decide_cbv) (b := 1) (B := 24) (by decide_cbv)) c164_ok

def c166 : Cond := (nm "fq_poly_submul", 4, 2, 32) :: c165
theorem c166_ok : CondOk σ c166 :=
  condOk_cons (calleeA (tU := fun g => s11.1.lookup g) (tC := tCL c165) s11_sound.1 (tCL_sound c165_ok)
    (p := declPair Guest.Software.guestFn_fq_poly_submul)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 681) (by decide)) ⟨_, rfl⟩)
    (i := 4) (x := nm "db") (by decide_cbv) (b := 2) (B := 32) (by decide_cbv)) c165_ok

def c167 : Cond := (nm "fq_poly_submul", 4, 4, 48) :: c166
theorem c167_ok : CondOk σ c167 :=
  condOk_cons (calleeA (tU := fun g => s11.1.lookup g) (tC := tCL c166) s11_sound.1 (tCL_sound c166_ok)
    (p := declPair Guest.Software.guestFn_fq_poly_submul)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 681) (by decide)) ⟨_, rfl⟩)
    (i := 4) (x := nm "db") (by decide_cbv) (b := 4) (B := 48) (by decide_cbv)) c166_ok

def c168 : Cond := (nm "fq_poly_submul", 4, 12, 112) :: c167
theorem c168_ok : CondOk σ c168 :=
  condOk_cons (calleeA (tU := fun g => s11.1.lookup g) (tC := tCL c167) s11_sound.1 (tCL_sound c167_ok)
    (p := declPair Guest.Software.guestFn_fq_poly_submul)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 681) (by decide)) ⟨_, rfl⟩)
    (i := 4) (x := nm "db") (by decide_cbv) (b := 12) (B := 112) (by decide_cbv)) c167_ok

def c169 : Cond := (nm "fq_poly_submul", 4, 16, 144) :: c168
theorem c169_ok : CondOk σ c169 :=
  condOk_cons (calleeA (tU := fun g => s11.1.lookup g) (tC := tCL c168) s11_sound.1 (tCL_sound c168_ok)
    (p := declPair Guest.Software.guestFn_fq_poly_submul)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 681) (by decide)) ⟨_, rfl⟩)
    (i := 4) (x := nm "db") (by decide_cbv) (b := 16) (B := 144) (by decide_cbv)) c168_ok

end InitECandidate.Solver.KeyF
