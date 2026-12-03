import InitECandidate.Solver.KeyF.T10

/-! `costF` table, part 11: events 201–220 of 305. -/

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

def s15 : TblState := overrideCost s14 (nm "bn254_g1_to_bytes") 1605726
theorem s15_sound : StateSound σ guestCtx s15 :=
  overrideCost_sound s14_sound (calleeT (tU := fun g => s14.1.lookup g) (tC := tCL c186) s14_sound.1
    (tCL_sound c186_ok) (p := declPair Guest.Software.guestFn_bn254_g1_to_bytes)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 688) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

def c187 : Cond := (nm "bn254_pairing_check", 1, 1, 32967338314250847378267384251948545845496520848868793363159762) :: c186
theorem c187_ok : CondOk σ c187 :=
  condOk_cons (calleeA (tU := fun g => s15.1.lookup g) (tC := tCL c186) s15_sound.1 (tCL_sound c186_ok)
    (p := declPair Guest.Software.guestFn_bn254_pairing_check)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 691) (by decide)) ⟨_, rfl⟩)
    (i := 1) (x := nm "n_pairs") (by decide_cbv) (b := 1) (B := 32967338314250847378267384251948545845496520848868793363159762) (by decide_cbv)) c186_ok

def c188 : Cond := (nm "bn254_pairing_check", 1, 2, 49451007471376271067362794611644213191067889206935886244804200) :: c187
theorem c188_ok : CondOk σ c188 :=
  condOk_cons (calleeA (tU := fun g => s15.1.lookup g) (tC := tCL c187) s15_sound.1 (tCL_sound c187_ok)
    (p := declPair Guest.Software.guestFn_bn254_pairing_check)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 691) (by decide)) ⟨_, rfl⟩)
    (i := 1) (x := nm "n_pairs") (by decide_cbv) (b := 2) (B := 49451007471376271067362794611644213191067889206935886244804200) (by decide_cbv)) c187_ok

def c189 : Cond := (nm "bn254_pairing_check", 1, 4, 82418345785627118445553615331035547882210625923070072008093076) :: c188
theorem c189_ok : CondOk σ c189 :=
  condOk_cons (calleeA (tU := fun g => s15.1.lookup g) (tC := tCL c188) s15_sound.1 (tCL_sound c188_ok)
    (p := declPair Guest.Software.guestFn_bn254_pairing_check)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 691) (by decide)) ⟨_, rfl⟩)
    (i := 1) (x := nm "n_pairs") (by decide_cbv) (b := 4) (B := 82418345785627118445553615331035547882210625923070072008093076) (by decide_cbv)) c188_ok

def c190 : Cond := (nm "bn254_pairing_check", 1, 12, 214287699042630507958316898208600886646781572787606815061248580) :: c189
theorem c190_ok : CondOk σ c190 :=
  condOk_cons (calleeA (tU := fun g => s15.1.lookup g) (tC := tCL c189) s15_sound.1 (tCL_sound c189_ok)
    (p := declPair Guest.Software.guestFn_bn254_pairing_check)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 691) (by decide)) ⟨_, rfl⟩)
    (i := 1) (x := nm "n_pairs") (by decide_cbv) (b := 12) (B := 214287699042630507958316898208600886646781572787606815061248580) (by decide_cbv)) c189_ok

def c191 : Cond := (nm "bn254_pairing_check", 1, 16, 280222375671132202714698539647383556029067046219875186587826332) :: c190
theorem c191_ok : CondOk σ c191 :=
  condOk_cons (calleeA (tU := fun g => s15.1.lookup g) (tC := tCL c190) s15_sound.1 (tCL_sound c190_ok)
    (p := declPair Guest.Software.guestFn_bn254_pairing_check)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 691) (by decide)) ⟨_, rfl⟩)
    (i := 1) (x := nm "n_pairs") (by decide_cbv) (b := 16) (B := 280222375671132202714698539647383556029067046219875186587826332) (by decide_cbv)) c190_ok

def c192 : Cond := (nm "bn254_pairing_check", 1, 32, 543961082185138981740225105402514233558208939948948672694137340) :: c191
theorem c192_ok : CondOk σ c192 :=
  condOk_cons (calleeA (tU := fun g => s15.1.lookup g) (tC := tCL c191) s15_sound.1 (tCL_sound c191_ok)
    (p := declPair Guest.Software.guestFn_bn254_pairing_check)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 691) (by decide)) ⟨_, rfl⟩)
    (i := 1) (x := nm "n_pairs") (by decide_cbv) (b := 32) (B := 543961082185138981740225105402514233558208939948948672694137340) (by decide_cbv)) c191_ok

def c193 : Cond := (nm "bn254_pairing_check", 1, 48, 807699788699145760765751671157644911087350833678022158800448348) :: c192
theorem c193_ok : CondOk σ c193 :=
  condOk_cons (calleeA (tU := fun g => s15.1.lookup g) (tC := tCL c192) s15_sound.1 (tCL_sound c192_ok)
    (p := declPair Guest.Software.guestFn_bn254_pairing_check)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 691) (by decide)) ⟨_, rfl⟩)
    (i := 1) (x := nm "n_pairs") (by decide_cbv) (b := 48) (B := 807699788699145760765751671157644911087350833678022158800448348) (by decide_cbv)) c192_ok

def c194 : Cond := (nm "bn254_pairing_check", 1, 64, 1071438495213152539791278236912775588616492727407095644906759356) :: c193
theorem c194_ok : CondOk σ c194 :=
  condOk_cons (calleeA (tU := fun g => s15.1.lookup g) (tC := tCL c193) s15_sound.1 (tCL_sound c193_ok)
    (p := declPair Guest.Software.guestFn_bn254_pairing_check)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 691) (by decide)) ⟨_, rfl⟩)
    (i := 1) (x := nm "n_pairs") (by decide_cbv) (b := 64) (B := 1071438495213152539791278236912775588616492727407095644906759356) (by decide_cbv)) c193_ok

def c195 : Cond := (nm "bn254_pairing_check", 1, 96, 1598915908241166097842331368423036943674776514865242617119381372) :: c194
theorem c195_ok : CondOk σ c195 :=
  condOk_cons (calleeA (tU := fun g => s15.1.lookup g) (tC := tCL c194) s15_sound.1 (tCL_sound c194_ok)
    (p := declPair Guest.Software.guestFn_bn254_pairing_check)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 691) (by decide)) ⟨_, rfl⟩)
    (i := 1) (x := nm "n_pairs") (by decide_cbv) (b := 96) (B := 1598915908241166097842331368423036943674776514865242617119381372) (by decide_cbv)) c194_ok

def c196 : Cond := (nm "bn254_pairing_check", 1, 256, 4236302973381233888097597025974343718966195452155977478182491452) :: c195
theorem c196_ok : CondOk σ c196 :=
  condOk_cons (calleeA (tU := fun g => s15.1.lookup g) (tC := tCL c195) s15_sound.1 (tCL_sound c195_ok)
    (p := declPair Guest.Software.guestFn_bn254_pairing_check)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 691) (by decide)) ⟨_, rfl⟩)
    (i := 1) (x := nm "n_pairs") (by decide_cbv) (b := 256) (B := 4236302973381233888097597025974343718966195452155977478182491452) (by decide_cbv)) c195_ok

def c197 : Cond := (nm "bn254_pairing_check", 1, 4096, 67533592536742860854223972807205706325960249947133614143697133372) :: c196
theorem c197_ok : CondOk σ c197 :=
  condOk_cons (calleeA (tU := fun g => s15.1.lookup g) (tC := tCL c196) s15_sound.1 (tCL_sound c196_ok)
    (p := declPair Guest.Software.guestFn_bn254_pairing_check)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 691) (by decide)) ⟨_, rfl⟩)
    (i := 1) (x := nm "n_pairs") (by decide_cbv) (b := 4096) (B := 67533592536742860854223972807205706325960249947133614143697133372) (by decide_cbv)) c196_ok

def c198 : Cond := (nm "bls_fp_pow", 2, 1, 9685) :: c197
theorem c198_ok : CondOk σ c198 :=
  condOk_cons (calleeA (tU := fun g => s15.1.lookup g) (tC := tCL c197) s15_sound.1 (tCL_sound c197_ok)
    (p := declPair Guest.Software.guestFn_bls_fp_pow)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 714) (by decide)) ⟨_, rfl⟩)
    (i := 2) (x := nm "n") (by decide_cbv) (b := 1) (B := 9685) (by decide_cbv)) c197_ok

def c199 : Cond := (nm "bls_fp_pow", 2, 2, 19221) :: c198
theorem c199_ok : CondOk σ c199 :=
  condOk_cons (calleeA (tU := fun g => s15.1.lookup g) (tC := tCL c198) s15_sound.1 (tCL_sound c198_ok)
    (p := declPair Guest.Software.guestFn_bls_fp_pow)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 714) (by decide)) ⟨_, rfl⟩)
    (i := 2) (x := nm "n") (by decide_cbv) (b := 2) (B := 19221) (by decide_cbv)) c198_ok

def c200 : Cond := (nm "bls_fp_pow", 2, 4, 38293) :: c199
theorem c200_ok : CondOk σ c200 :=
  condOk_cons (calleeA (tU := fun g => s15.1.lookup g) (tC := tCL c199) s15_sound.1 (tCL_sound c199_ok)
    (p := declPair Guest.Software.guestFn_bls_fp_pow)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 714) (by decide)) ⟨_, rfl⟩)
    (i := 2) (x := nm "n") (by decide_cbv) (b := 4) (B := 38293) (by decide_cbv)) c199_ok

def c201 : Cond := (nm "bls_fp_pow", 2, 12, 114581) :: c200
theorem c201_ok : CondOk σ c201 :=
  condOk_cons (calleeA (tU := fun g => s15.1.lookup g) (tC := tCL c200) s15_sound.1 (tCL_sound c200_ok)
    (p := declPair Guest.Software.guestFn_bls_fp_pow)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 714) (by decide)) ⟨_, rfl⟩)
    (i := 2) (x := nm "n") (by decide_cbv) (b := 12) (B := 114581) (by decide_cbv)) c200_ok

def c202 : Cond := (nm "bls_fp_pow", 2, 16, 152725) :: c201
theorem c202_ok : CondOk σ c202 :=
  condOk_cons (calleeA (tU := fun g => s15.1.lookup g) (tC := tCL c201) s15_sound.1 (tCL_sound c201_ok)
    (p := declPair Guest.Software.guestFn_bls_fp_pow)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 714) (by decide)) ⟨_, rfl⟩)
    (i := 2) (x := nm "n") (by decide_cbv) (b := 16) (B := 152725) (by decide_cbv)) c201_ok

def c203 : Cond := (nm "bls_fp_pow", 2, 32, 305301) :: c202
theorem c203_ok : CondOk σ c203 :=
  condOk_cons (calleeA (tU := fun g => s15.1.lookup g) (tC := tCL c202) s15_sound.1 (tCL_sound c202_ok)
    (p := declPair Guest.Software.guestFn_bls_fp_pow)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 714) (by decide)) ⟨_, rfl⟩)
    (i := 2) (x := nm "n") (by decide_cbv) (b := 32) (B := 305301) (by decide_cbv)) c202_ok

def c204 : Cond := (nm "bls_fp_pow", 2, 48, 457877) :: c203
theorem c204_ok : CondOk σ c204 :=
  condOk_cons (calleeA (tU := fun g => s15.1.lookup g) (tC := tCL c203) s15_sound.1 (tCL_sound c203_ok)
    (p := declPair Guest.Software.guestFn_bls_fp_pow)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 714) (by decide)) ⟨_, rfl⟩)
    (i := 2) (x := nm "n") (by decide_cbv) (b := 48) (B := 457877) (by decide_cbv)) c203_ok

def c205 : Cond := (nm "bls_fp_pow", 2, 64, 610453) :: c204
theorem c205_ok : CondOk σ c205 :=
  condOk_cons (calleeA (tU := fun g => s15.1.lookup g) (tC := tCL c204) s15_sound.1 (tCL_sound c204_ok)
    (p := declPair Guest.Software.guestFn_bls_fp_pow)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 714) (by decide)) ⟨_, rfl⟩)
    (i := 2) (x := nm "n") (by decide_cbv) (b := 64) (B := 610453) (by decide_cbv)) c204_ok

end InitECandidate.Solver.KeyF
