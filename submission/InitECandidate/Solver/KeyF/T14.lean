import InitECandidate.Solver.KeyF.T13

/-! `costF` table, part 14: events 261–280 of 305. -/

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

def c227 : Cond := (nm "g1_mul", 3, 64, 145779467) :: c226
theorem c227_ok : CondOk σ c227 :=
  condOk_cons (calleeA (tU := fun g => s34.1.lookup g) (tC := tCL c226) s34_sound.1 (tCL_sound c226_ok)
    (p := declPair Guest.Software.guestFn_g1_mul)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 764) (by decide)) ⟨_, rfl⟩)
    (i := 3) (x := nm "n") (by decide_cbv) (b := 64) (B := 145779467) (by decide_cbv)) c226_ok

def c228 : Cond := (nm "g1_mul", 3, 96, 218635019) :: c227
theorem c228_ok : CondOk σ c228 :=
  condOk_cons (calleeA (tU := fun g => s34.1.lookup g) (tC := tCL c227) s34_sound.1 (tCL_sound c227_ok)
    (p := declPair Guest.Software.guestFn_g1_mul)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 764) (by decide)) ⟨_, rfl⟩)
    (i := 3) (x := nm "n") (by decide_cbv) (b := 96) (B := 218635019) (by decide_cbv)) c227_ok

def c229 : Cond := (nm "g1_mul", 3, 256, 582912779) :: c228
theorem c229_ok : CondOk σ c229 :=
  condOk_cons (calleeA (tU := fun g => s34.1.lookup g) (tC := tCL c228) s34_sound.1 (tCL_sound c228_ok)
    (p := declPair Guest.Software.guestFn_g1_mul)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 764) (by decide)) ⟨_, rfl⟩)
    (i := 3) (x := nm "n") (by decide_cbv) (b := 256) (B := 582912779) (by decide_cbv)) c228_ok

def c230 : Cond := (nm "g1_mul", 3, 4096, 9325579019) :: c229
theorem c230_ok : CondOk σ c230 :=
  condOk_cons (calleeA (tU := fun g => s34.1.lookup g) (tC := tCL c229) s34_sound.1 (tCL_sound c229_ok)
    (p := declPair Guest.Software.guestFn_g1_mul)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 764) (by decide)) ⟨_, rfl⟩)
    (i := 3) (x := nm "n") (by decide_cbv) (b := 4096) (B := 9325579019) (by decide_cbv)) c229_ok

def s35 : TblState := overrideCost s34 (nm "g1_decode") 423
theorem s35_sound : StateSound σ guestCtx s35 :=
  overrideCost_sound s34_sound (calleeT (tU := fun g => s34.1.lookup g) (tC := tCL c230) s34_sound.1
    (tCL_sound c230_ok) (p := declPair Guest.Software.guestFn_g1_decode)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 767) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

def s36 : TblState := overrideCost s35 (nm "g1_encode") 5963740
theorem s36_sound : StateSound σ guestCtx s36 :=
  overrideCost_sound s35_sound (calleeT (tU := fun g => s35.1.lookup g) (tC := tCL c230) s35_sound.1
    (tCL_sound c230_ok) (p := declPair Guest.Software.guestFn_g1_encode)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 768) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

def s37 : TblState := overrideCost s36 (nm "g1_subgroup_check") 9175315
theorem s37_sound : StateSound σ guestCtx s37 :=
  overrideCost_sound s36_sound (calleeT (tU := fun g => s36.1.lookup g) (tC := tCL c230) s36_sound.1
    (tCL_sound c230_ok) (p := declPair Guest.Software.guestFn_g1_subgroup_check)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 769) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

def s38 : TblState := overrideCost s37 (nm "g2_set_inf") 16392
theorem s38_sound : StateSound σ guestCtx s38 :=
  overrideCost_sound s37_sound (calleeT (tU := fun g => s37.1.lookup g) (tC := tCL c230) s37_sound.1
    (tCL_sound c230_ok) (p := declPair Guest.Software.guestFn_g2_set_inf)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 770) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

def s39 : TblState := overrideCost s38 (nm "g2_copy") 16389
theorem s39_sound : StateSound σ guestCtx s39 :=
  overrideCost_sound s38_sound (calleeT (tU := fun g => s38.1.lookup g) (tC := tCL c230) s38_sound.1
    (tCL_sound c230_ok) (p := declPair Guest.Software.guestFn_g2_copy)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 772) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

def s40 : TblState := overrideCost s39 (nm "g2_neg") 32787
theorem s40_sound : StateSound σ guestCtx s40 :=
  overrideCost_sound s39_sound (calleeT (tU := fun g => s39.1.lookup g) (tC := tCL c230) s39_sound.1
    (tCL_sound c230_ok) (p := declPair Guest.Software.guestFn_g2_neg)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 773) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

def s41 : TblState := overrideCost s40 (nm "g2_double") 51578
theorem s41_sound : StateSound σ guestCtx s41 :=
  overrideCost_sound s40_sound (calleeT (tU := fun g => s40.1.lookup g) (tC := tCL c230) s40_sound.1
    (tCL_sound c230_ok) (p := declPair Guest.Software.guestFn_g2_double)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 774) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

def s42 : TblState := overrideCost s41 (nm "g2_add") 153159
theorem s42_sound : StateSound σ guestCtx s42 :=
  overrideCost_sound s41_sound (calleeT (tU := fun g => s41.1.lookup g) (tC := tCL c230) s41_sound.1
    (tCL_sound c230_ok) (p := declPair Guest.Software.guestFn_g2_add)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 775) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

def c231 : Cond := (nm "g2_mul", 3, 1, 13340888) :: c230
theorem c231_ok : CondOk σ c231 :=
  condOk_cons (calleeA (tU := fun g => s42.1.lookup g) (tC := tCL c230) s42_sound.1 (tCL_sound c230_ok)
    (p := declPair Guest.Software.guestFn_g2_mul)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 776) (by decide)) ⟨_, rfl⟩)
    (i := 3) (x := nm "n") (by decide_cbv) (b := 1) (B := 13340888) (by decide_cbv)) c230_ok

def c232 : Cond := (nm "g2_mul", 3, 2, 26444248) :: c231
theorem c232_ok : CondOk σ c232 :=
  condOk_cons (calleeA (tU := fun g => s42.1.lookup g) (tC := tCL c231) s42_sound.1 (tCL_sound c231_ok)
    (p := declPair Guest.Software.guestFn_g2_mul)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 776) (by decide)) ⟨_, rfl⟩)
    (i := 3) (x := nm "n") (by decide_cbv) (b := 2) (B := 26444248) (by decide_cbv)) c231_ok

def c233 : Cond := (nm "g2_mul", 3, 4, 52650968) :: c232
theorem c233_ok : CondOk σ c233 :=
  condOk_cons (calleeA (tU := fun g => s42.1.lookup g) (tC := tCL c232) s42_sound.1 (tCL_sound c232_ok)
    (p := declPair Guest.Software.guestFn_g2_mul)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 776) (by decide)) ⟨_, rfl⟩)
    (i := 3) (x := nm "n") (by decide_cbv) (b := 4) (B := 52650968) (by decide_cbv)) c232_ok

def c234 : Cond := (nm "g2_mul", 3, 12, 157477848) :: c233
theorem c234_ok : CondOk σ c234 :=
  condOk_cons (calleeA (tU := fun g => s42.1.lookup g) (tC := tCL c233) s42_sound.1 (tCL_sound c233_ok)
    (p := declPair Guest.Software.guestFn_g2_mul)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 776) (by decide)) ⟨_, rfl⟩)
    (i := 3) (x := nm "n") (by decide_cbv) (b := 12) (B := 157477848) (by decide_cbv)) c233_ok

def c235 : Cond := (nm "g2_mul", 3, 16, 209891288) :: c234
theorem c235_ok : CondOk σ c235 :=
  condOk_cons (calleeA (tU := fun g => s42.1.lookup g) (tC := tCL c234) s42_sound.1 (tCL_sound c234_ok)
    (p := declPair Guest.Software.guestFn_g2_mul)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 776) (by decide)) ⟨_, rfl⟩)
    (i := 3) (x := nm "n") (by decide_cbv) (b := 16) (B := 209891288) (by decide_cbv)) c234_ok

def c236 : Cond := (nm "g2_mul", 3, 32, 419545048) :: c235
theorem c236_ok : CondOk σ c236 :=
  condOk_cons (calleeA (tU := fun g => s42.1.lookup g) (tC := tCL c235) s42_sound.1 (tCL_sound c235_ok)
    (p := declPair Guest.Software.guestFn_g2_mul)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 776) (by decide)) ⟨_, rfl⟩)
    (i := 3) (x := nm "n") (by decide_cbv) (b := 32) (B := 419545048) (by decide_cbv)) c235_ok

def c237 : Cond := (nm "g2_mul", 3, 48, 629198808) :: c236
theorem c237_ok : CondOk σ c237 :=
  condOk_cons (calleeA (tU := fun g => s42.1.lookup g) (tC := tCL c236) s42_sound.1 (tCL_sound c236_ok)
    (p := declPair Guest.Software.guestFn_g2_mul)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 776) (by decide)) ⟨_, rfl⟩)
    (i := 3) (x := nm "n") (by decide_cbv) (b := 48) (B := 629198808) (by decide_cbv)) c236_ok

def c238 : Cond := (nm "g2_mul", 3, 64, 838852568) :: c237
theorem c238_ok : CondOk σ c238 :=
  condOk_cons (calleeA (tU := fun g => s42.1.lookup g) (tC := tCL c237) s42_sound.1 (tCL_sound c237_ok)
    (p := declPair Guest.Software.guestFn_g2_mul)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 776) (by decide)) ⟨_, rfl⟩)
    (i := 3) (x := nm "n") (by decide_cbv) (b := 64) (B := 838852568) (by decide_cbv)) c237_ok

end InitECandidate.Solver.KeyF
