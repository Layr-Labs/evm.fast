import InitECandidate.Solver.KeyF.T11

/-! `costF` table, part 12: events 221–240 of 305. -/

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

def c206 : Cond := (nm "bls_fp_pow", 2, 96, 915605) :: c205
theorem c206_ok : CondOk σ c206 :=
  condOk_cons (calleeA (tU := fun g => s15.1.lookup g) (tC := tCL c205) s15_sound.1 (tCL_sound c205_ok)
    (p := declPair Guest.Software.guestFn_bls_fp_pow)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 714) (by decide)) ⟨_, rfl⟩)
    (i := 2) (x := nm "n") (by decide_cbv) (b := 96) (B := 915605) (by decide_cbv)) c205_ok

def c207 : Cond := (nm "bls_fp_pow", 2, 256, 2441365) :: c206
theorem c207_ok : CondOk σ c207 :=
  condOk_cons (calleeA (tU := fun g => s15.1.lookup g) (tC := tCL c206) s15_sound.1 (tCL_sound c206_ok)
    (p := declPair Guest.Software.guestFn_bls_fp_pow)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 714) (by decide)) ⟨_, rfl⟩)
    (i := 2) (x := nm "n") (by decide_cbv) (b := 256) (B := 2441365) (by decide_cbv)) c206_ok

def c208 : Cond := (nm "bls_fp_pow", 2, 4096, 39059605) :: c207
theorem c208_ok : CondOk σ c208 :=
  condOk_cons (calleeA (tU := fun g => s15.1.lookup g) (tC := tCL c207) s15_sound.1 (tCL_sound c207_ok)
    (p := declPair Guest.Software.guestFn_bls_fp_pow)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 714) (by decide)) ⟨_, rfl⟩)
    (i := 2) (x := nm "n") (by decide_cbv) (b := 4096) (B := 39059605) (by decide_cbv)) c207_ok

def s16 : TblState := overrideCost s15 (nm "bls_fp_decode64") 95
theorem s16_sound : StateSound σ guestCtx s16 :=
  overrideCost_sound s15_sound (calleeT (tU := fun g => s15.1.lookup g) (tC := tCL c208) s15_sound.1
    (tCL_sound c208_ok) (p := declPair Guest.Software.guestFn_bls_fp_decode64)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 719) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

def s17 : TblState := overrideCost s16 (nm "bls_fp_encode64") 16489
theorem s17_sound : StateSound σ guestCtx s17 :=
  overrideCost_sound s16_sound (calleeT (tU := fun g => s16.1.lookup g) (tC := tCL c208) s16_sound.1
    (tCL_sound c208_ok) (p := declPair Guest.Software.guestFn_bls_fp_encode64)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 720) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

def s18 : TblState := overrideCost s17 (nm "fp2_copy") 16389
theorem s18_sound : StateSound σ guestCtx s18 :=
  overrideCost_sound s17_sound (calleeT (tU := fun g => s17.1.lookup g) (tC := tCL c208) s17_sound.1
    (tCL_sound c208_ok) (p := declPair Guest.Software.guestFn_fp2_copy)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 721) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

def s19 : TblState := overrideCost s18 (nm "fp2_set_zero") 16389
theorem s19_sound : StateSound σ guestCtx s19 :=
  overrideCost_sound s18_sound (calleeT (tU := fun g => s18.1.lookup g) (tC := tCL c208) s18_sound.1
    (tCL_sound c208_ok) (p := declPair Guest.Software.guestFn_fp2_set_zero)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 722) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

def c209 : Cond := (nm "fp2_pow", 3, 1, 58594) :: c208
theorem c209_ok : CondOk σ c209 :=
  condOk_cons (calleeA (tU := fun g => s19.1.lookup g) (tC := tCL c208) s19_sound.1 (tCL_sound c208_ok)
    (p := declPair Guest.Software.guestFn_fp2_pow)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 736) (by decide)) ⟨_, rfl⟩)
    (i := 3) (x := nm "n") (by decide_cbv) (b := 1) (B := 58594) (by decide_cbv)) c208_ok

def c210 : Cond := (nm "fp2_pow", 3, 2, 84002) :: c209
theorem c210_ok : CondOk σ c210 :=
  condOk_cons (calleeA (tU := fun g => s19.1.lookup g) (tC := tCL c209) s19_sound.1 (tCL_sound c209_ok)
    (p := declPair Guest.Software.guestFn_fp2_pow)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 736) (by decide)) ⟨_, rfl⟩)
    (i := 3) (x := nm "n") (by decide_cbv) (b := 2) (B := 84002) (by decide_cbv)) c209_ok

def c211 : Cond := (nm "fp2_pow", 3, 4, 134818) :: c210
theorem c211_ok : CondOk σ c211 :=
  condOk_cons (calleeA (tU := fun g => s19.1.lookup g) (tC := tCL c210) s19_sound.1 (tCL_sound c210_ok)
    (p := declPair Guest.Software.guestFn_fp2_pow)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 736) (by decide)) ⟨_, rfl⟩)
    (i := 3) (x := nm "n") (by decide_cbv) (b := 4) (B := 134818) (by decide_cbv)) c210_ok

def c212 : Cond := (nm "fp2_pow", 3, 12, 338082) :: c211
theorem c212_ok : CondOk σ c212 :=
  condOk_cons (calleeA (tU := fun g => s19.1.lookup g) (tC := tCL c211) s19_sound.1 (tCL_sound c211_ok)
    (p := declPair Guest.Software.guestFn_fp2_pow)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 736) (by decide)) ⟨_, rfl⟩)
    (i := 3) (x := nm "n") (by decide_cbv) (b := 12) (B := 338082) (by decide_cbv)) c211_ok

def c213 : Cond := (nm "fp2_pow", 3, 16, 439714) :: c212
theorem c213_ok : CondOk σ c213 :=
  condOk_cons (calleeA (tU := fun g => s19.1.lookup g) (tC := tCL c212) s19_sound.1 (tCL_sound c212_ok)
    (p := declPair Guest.Software.guestFn_fp2_pow)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 736) (by decide)) ⟨_, rfl⟩)
    (i := 3) (x := nm "n") (by decide_cbv) (b := 16) (B := 439714) (by decide_cbv)) c212_ok

def c214 : Cond := (nm "fp2_pow", 3, 32, 846242) :: c213
theorem c214_ok : CondOk σ c214 :=
  condOk_cons (calleeA (tU := fun g => s19.1.lookup g) (tC := tCL c213) s19_sound.1 (tCL_sound c213_ok)
    (p := declPair Guest.Software.guestFn_fp2_pow)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 736) (by decide)) ⟨_, rfl⟩)
    (i := 3) (x := nm "n") (by decide_cbv) (b := 32) (B := 846242) (by decide_cbv)) c213_ok

def c215 : Cond := (nm "fp2_pow", 3, 48, 1252770) :: c214
theorem c215_ok : CondOk σ c215 :=
  condOk_cons (calleeA (tU := fun g => s19.1.lookup g) (tC := tCL c214) s19_sound.1 (tCL_sound c214_ok)
    (p := declPair Guest.Software.guestFn_fp2_pow)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 736) (by decide)) ⟨_, rfl⟩)
    (i := 3) (x := nm "n") (by decide_cbv) (b := 48) (B := 1252770) (by decide_cbv)) c214_ok

def c216 : Cond := (nm "fp2_pow", 3, 64, 1659298) :: c215
theorem c216_ok : CondOk σ c216 :=
  condOk_cons (calleeA (tU := fun g => s19.1.lookup g) (tC := tCL c215) s19_sound.1 (tCL_sound c215_ok)
    (p := declPair Guest.Software.guestFn_fp2_pow)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 736) (by decide)) ⟨_, rfl⟩)
    (i := 3) (x := nm "n") (by decide_cbv) (b := 64) (B := 1659298) (by decide_cbv)) c215_ok

def c217 : Cond := (nm "fp2_pow", 3, 96, 2472354) :: c216
theorem c217_ok : CondOk σ c217 :=
  condOk_cons (calleeA (tU := fun g => s19.1.lookup g) (tC := tCL c216) s19_sound.1 (tCL_sound c216_ok)
    (p := declPair Guest.Software.guestFn_fp2_pow)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 736) (by decide)) ⟨_, rfl⟩)
    (i := 3) (x := nm "n") (by decide_cbv) (b := 96) (B := 2472354) (by decide_cbv)) c216_ok

def c218 : Cond := (nm "fp2_pow", 3, 256, 6537634) :: c217
theorem c218_ok : CondOk σ c218 :=
  condOk_cons (calleeA (tU := fun g => s19.1.lookup g) (tC := tCL c217) s19_sound.1 (tCL_sound c217_ok)
    (p := declPair Guest.Software.guestFn_fp2_pow)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 736) (by decide)) ⟨_, rfl⟩)
    (i := 3) (x := nm "n") (by decide_cbv) (b := 256) (B := 6537634) (by decide_cbv)) c217_ok

def c219 : Cond := (nm "fp2_pow", 3, 4096, 104104354) :: c218
theorem c219_ok : CondOk σ c219 :=
  condOk_cons (calleeA (tU := fun g => s19.1.lookup g) (tC := tCL c218) s19_sound.1 (tCL_sound c218_ok)
    (p := declPair Guest.Software.guestFn_fp2_pow)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 736) (by decide)) ⟨_, rfl⟩)
    (i := 3) (x := nm "n") (by decide_cbv) (b := 4096) (B := 104104354) (by decide_cbv)) c218_ok

def s20 : TblState := overrideCost s19 (nm "fp6_copy") 16389
theorem s20_sound : StateSound σ guestCtx s20 :=
  overrideCost_sound s19_sound (calleeT (tU := fun g => s19.1.lookup g) (tC := tCL c219) s19_sound.1
    (tCL_sound c219_ok) (p := declPair Guest.Software.guestFn_fp6_copy)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 738) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

def s21 : TblState := overrideCost s20 (nm "fp6_set_zero") 16389
theorem s21_sound : StateSound σ guestCtx s21 :=
  overrideCost_sound s20_sound (calleeT (tU := fun g => s20.1.lookup g) (tC := tCL c219) s20_sound.1
    (tCL_sound c219_ok) (p := declPair Guest.Software.guestFn_fp6_set_zero)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 739) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

end InitECandidate.Solver.KeyF
