import InitECandidate.Solver.KeyF.T9

/-! `costF` table, part 10: events 181–200 of 305. -/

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

def c170 : Cond := (nm "fq_poly_submul", 4, 32, 272) :: c169
theorem c170_ok : CondOk σ c170 :=
  condOk_cons (calleeA (tU := fun g => s11.1.lookup g) (tC := tCL c169) s11_sound.1 (tCL_sound c169_ok)
    (p := declPair Guest.Software.guestFn_fq_poly_submul)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 681) (by decide)) ⟨_, rfl⟩)
    (i := 4) (x := nm "db") (by decide_cbv) (b := 32) (B := 272) (by decide_cbv)) c169_ok

def c171 : Cond := (nm "fq_poly_submul", 4, 48, 400) :: c170
theorem c171_ok : CondOk σ c171 :=
  condOk_cons (calleeA (tU := fun g => s11.1.lookup g) (tC := tCL c170) s11_sound.1 (tCL_sound c170_ok)
    (p := declPair Guest.Software.guestFn_fq_poly_submul)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 681) (by decide)) ⟨_, rfl⟩)
    (i := 4) (x := nm "db") (by decide_cbv) (b := 48) (B := 400) (by decide_cbv)) c170_ok

def c172 : Cond := (nm "fq_poly_submul", 4, 64, 528) :: c171
theorem c172_ok : CondOk σ c172 :=
  condOk_cons (calleeA (tU := fun g => s11.1.lookup g) (tC := tCL c171) s11_sound.1 (tCL_sound c171_ok)
    (p := declPair Guest.Software.guestFn_fq_poly_submul)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 681) (by decide)) ⟨_, rfl⟩)
    (i := 4) (x := nm "db") (by decide_cbv) (b := 64) (B := 528) (by decide_cbv)) c171_ok

def c173 : Cond := (nm "fq_poly_submul", 4, 96, 784) :: c172
theorem c173_ok : CondOk σ c173 :=
  condOk_cons (calleeA (tU := fun g => s11.1.lookup g) (tC := tCL c172) s11_sound.1 (tCL_sound c172_ok)
    (p := declPair Guest.Software.guestFn_fq_poly_submul)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 681) (by decide)) ⟨_, rfl⟩)
    (i := 4) (x := nm "db") (by decide_cbv) (b := 96) (B := 784) (by decide_cbv)) c172_ok

def c174 : Cond := (nm "fq_poly_submul", 4, 256, 2064) :: c173
theorem c174_ok : CondOk σ c174 :=
  condOk_cons (calleeA (tU := fun g => s11.1.lookup g) (tC := tCL c173) s11_sound.1 (tCL_sound c173_ok)
    (p := declPair Guest.Software.guestFn_fq_poly_submul)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 681) (by decide)) ⟨_, rfl⟩)
    (i := 4) (x := nm "db") (by decide_cbv) (b := 256) (B := 2064) (by decide_cbv)) c173_ok

def c175 : Cond := (nm "fq_poly_submul", 4, 4096, 32784) :: c174
theorem c175_ok : CondOk σ c175 :=
  condOk_cons (calleeA (tU := fun g => s11.1.lookup g) (tC := tCL c174) s11_sound.1 (tCL_sound c174_ok)
    (p := declPair Guest.Software.guestFn_fq_poly_submul)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 681) (by decide)) ⟨_, rfl⟩)
    (i := 4) (x := nm "db") (by decide_cbv) (b := 4096) (B := 32784) (by decide_cbv)) c174_ok

def c176 : Cond := (nm "fq12_pow_words", 3, 1, 4572175) :: c175
theorem c176_ok : CondOk σ c176 :=
  condOk_cons (calleeA (tU := fun g => s11.1.lookup g) (tC := tCL c175) s11_sound.1 (tCL_sound c175_ok)
    (p := declPair Guest.Software.guestFn_fq12_pow_words)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 683) (by decide)) ⟨_, rfl⟩)
    (i := 3) (x := nm "nw") (by decide_cbv) (b := 1) (B := 4572175) (by decide_cbv)) c175_ok

def c177 : Cond := (nm "fq12_pow_words", 3, 2, 9057871) :: c176
theorem c177_ok : CondOk σ c177 :=
  condOk_cons (calleeA (tU := fun g => s11.1.lookup g) (tC := tCL c176) s11_sound.1 (tCL_sound c176_ok)
    (p := declPair Guest.Software.guestFn_fq12_pow_words)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 683) (by decide)) ⟨_, rfl⟩)
    (i := 3) (x := nm "nw") (by decide_cbv) (b := 2) (B := 9057871) (by decide_cbv)) c176_ok

def c178 : Cond := (nm "fq12_pow_words", 3, 4, 18029263) :: c177
theorem c178_ok : CondOk σ c178 :=
  condOk_cons (calleeA (tU := fun g => s11.1.lookup g) (tC := tCL c177) s11_sound.1 (tCL_sound c177_ok)
    (p := declPair Guest.Software.guestFn_fq12_pow_words)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 683) (by decide)) ⟨_, rfl⟩)
    (i := 3) (x := nm "nw") (by decide_cbv) (b := 4) (B := 18029263) (by decide_cbv)) c177_ok

def c179 : Cond := (nm "fq12_pow_words", 3, 12, 53914831) :: c178
theorem c179_ok : CondOk σ c179 :=
  condOk_cons (calleeA (tU := fun g => s11.1.lookup g) (tC := tCL c178) s11_sound.1 (tCL_sound c178_ok)
    (p := declPair Guest.Software.guestFn_fq12_pow_words)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 683) (by decide)) ⟨_, rfl⟩)
    (i := 3) (x := nm "nw") (by decide_cbv) (b := 12) (B := 53914831) (by decide_cbv)) c178_ok

def c180 : Cond := (nm "fq12_pow_words", 3, 16, 71857615) :: c179
theorem c180_ok : CondOk σ c180 :=
  condOk_cons (calleeA (tU := fun g => s11.1.lookup g) (tC := tCL c179) s11_sound.1 (tCL_sound c179_ok)
    (p := declPair Guest.Software.guestFn_fq12_pow_words)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 683) (by decide)) ⟨_, rfl⟩)
    (i := 3) (x := nm "nw") (by decide_cbv) (b := 16) (B := 71857615) (by decide_cbv)) c179_ok

def c181 : Cond := (nm "fq12_pow_words", 3, 32, 143628751) :: c180
theorem c181_ok : CondOk σ c181 :=
  condOk_cons (calleeA (tU := fun g => s11.1.lookup g) (tC := tCL c180) s11_sound.1 (tCL_sound c180_ok)
    (p := declPair Guest.Software.guestFn_fq12_pow_words)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 683) (by decide)) ⟨_, rfl⟩)
    (i := 3) (x := nm "nw") (by decide_cbv) (b := 32) (B := 143628751) (by decide_cbv)) c180_ok

def c182 : Cond := (nm "fq12_pow_words", 3, 48, 215399887) :: c181
theorem c182_ok : CondOk σ c182 :=
  condOk_cons (calleeA (tU := fun g => s11.1.lookup g) (tC := tCL c181) s11_sound.1 (tCL_sound c181_ok)
    (p := declPair Guest.Software.guestFn_fq12_pow_words)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 683) (by decide)) ⟨_, rfl⟩)
    (i := 3) (x := nm "nw") (by decide_cbv) (b := 48) (B := 215399887) (by decide_cbv)) c181_ok

def c183 : Cond := (nm "fq12_pow_words", 3, 64, 287171023) :: c182
theorem c183_ok : CondOk σ c183 :=
  condOk_cons (calleeA (tU := fun g => s11.1.lookup g) (tC := tCL c182) s11_sound.1 (tCL_sound c182_ok)
    (p := declPair Guest.Software.guestFn_fq12_pow_words)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 683) (by decide)) ⟨_, rfl⟩)
    (i := 3) (x := nm "nw") (by decide_cbv) (b := 64) (B := 287171023) (by decide_cbv)) c182_ok

def c184 : Cond := (nm "fq12_pow_words", 3, 96, 430713295) :: c183
theorem c184_ok : CondOk σ c184 :=
  condOk_cons (calleeA (tU := fun g => s11.1.lookup g) (tC := tCL c183) s11_sound.1 (tCL_sound c183_ok)
    (p := declPair Guest.Software.guestFn_fq12_pow_words)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 683) (by decide)) ⟨_, rfl⟩)
    (i := 3) (x := nm "nw") (by decide_cbv) (b := 96) (B := 430713295) (by decide_cbv)) c183_ok

def c185 : Cond := (nm "fq12_pow_words", 3, 256, 1148424655) :: c184
theorem c185_ok : CondOk σ c185 :=
  condOk_cons (calleeA (tU := fun g => s11.1.lookup g) (tC := tCL c184) s11_sound.1 (tCL_sound c184_ok)
    (p := declPair Guest.Software.guestFn_fq12_pow_words)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 683) (by decide)) ⟨_, rfl⟩)
    (i := 3) (x := nm "nw") (by decide_cbv) (b := 256) (B := 1148424655) (by decide_cbv)) c184_ok

def c186 : Cond := (nm "fq12_pow_words", 3, 4096, 18373497295) :: c185
theorem c186_ok : CondOk σ c186 :=
  condOk_cons (calleeA (tU := fun g => s11.1.lookup g) (tC := tCL c185) s11_sound.1 (tCL_sound c185_ok)
    (p := declPair Guest.Software.guestFn_fq12_pow_words)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 683) (by decide)) ⟨_, rfl⟩)
    (i := 3) (x := nm "nw") (by decide_cbv) (b := 4096) (B := 18373497295) (by decide_cbv)) c185_ok

def s12 : TblState := overrideCost s11 (nm "bn254_miller_raw") 345247343
theorem s12_sound : StateSound σ guestCtx s12 :=
  overrideCost_sound s11_sound (calleeT (tU := fun g => s11.1.lookup g) (tC := tCL c186) s11_sound.1
    (tCL_sound c186_ok) (p := declPair Guest.Software.guestFn_bn254_miller_raw)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 684) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

def s13 : TblState := overrideCost s12 (nm "bn254_parse_g1") 49273
theorem s13_sound : StateSound σ guestCtx s13 :=
  overrideCost_sound s12_sound (calleeT (tU := fun g => s12.1.lookup g) (tC := tCL c186) s12_sound.1
    (tCL_sound c186_ok) (p := declPair Guest.Software.guestFn_bn254_parse_g1)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 686) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

def s14 : TblState := overrideCost s13 (nm "bn254_parse_g2") 66080
theorem s14_sound : StateSound σ guestCtx s14 :=
  overrideCost_sound s13_sound (calleeT (tU := fun g => s13.1.lookup g) (tC := tCL c186) s13_sound.1
    (tCL_sound c186_ok) (p := declPair Guest.Software.guestFn_bn254_parse_g2)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 687) (by decide)) ⟨_, rfl⟩) (by decide_cbv))

end InitECandidate.Solver.KeyF
