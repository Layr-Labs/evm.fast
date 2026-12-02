import InitECandidate.Solver.KeyF.TabCore

/-! `costF` table, part 1: events 1–20 of 305. -/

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

def c1 : Cond := (nm "is_zero_bytes", 1, 1, 2) :: c0
theorem c1_ok : CondOk σ c1 :=
  condOk_cons (calleeA (tU := fun g => s0.1.lookup g) (tC := tCL c0) s0_sound.1 (tCL_sound c0_ok)
    (p := declPair Guest.Software.guestFn_is_zero_bytes)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 19) (by decide)) ⟨_, rfl⟩)
    (i := 1) (x := nm "n") (by decide_cbv) (b := 1) (B := 2) (by decide_cbv)) c0_ok

def c2 : Cond := (nm "is_zero_bytes", 1, 2, 3) :: c1
theorem c2_ok : CondOk σ c2 :=
  condOk_cons (calleeA (tU := fun g => s0.1.lookup g) (tC := tCL c1) s0_sound.1 (tCL_sound c1_ok)
    (p := declPair Guest.Software.guestFn_is_zero_bytes)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 19) (by decide)) ⟨_, rfl⟩)
    (i := 1) (x := nm "n") (by decide_cbv) (b := 2) (B := 3) (by decide_cbv)) c1_ok

def c3 : Cond := (nm "is_zero_bytes", 1, 4, 5) :: c2
theorem c3_ok : CondOk σ c3 :=
  condOk_cons (calleeA (tU := fun g => s0.1.lookup g) (tC := tCL c2) s0_sound.1 (tCL_sound c2_ok)
    (p := declPair Guest.Software.guestFn_is_zero_bytes)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 19) (by decide)) ⟨_, rfl⟩)
    (i := 1) (x := nm "n") (by decide_cbv) (b := 4) (B := 5) (by decide_cbv)) c2_ok

def c4 : Cond := (nm "is_zero_bytes", 1, 12, 13) :: c3
theorem c4_ok : CondOk σ c4 :=
  condOk_cons (calleeA (tU := fun g => s0.1.lookup g) (tC := tCL c3) s0_sound.1 (tCL_sound c3_ok)
    (p := declPair Guest.Software.guestFn_is_zero_bytes)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 19) (by decide)) ⟨_, rfl⟩)
    (i := 1) (x := nm "n") (by decide_cbv) (b := 12) (B := 13) (by decide_cbv)) c3_ok

def c5 : Cond := (nm "is_zero_bytes", 1, 16, 17) :: c4
theorem c5_ok : CondOk σ c5 :=
  condOk_cons (calleeA (tU := fun g => s0.1.lookup g) (tC := tCL c4) s0_sound.1 (tCL_sound c4_ok)
    (p := declPair Guest.Software.guestFn_is_zero_bytes)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 19) (by decide)) ⟨_, rfl⟩)
    (i := 1) (x := nm "n") (by decide_cbv) (b := 16) (B := 17) (by decide_cbv)) c4_ok

def c6 : Cond := (nm "is_zero_bytes", 1, 32, 33) :: c5
theorem c6_ok : CondOk σ c6 :=
  condOk_cons (calleeA (tU := fun g => s0.1.lookup g) (tC := tCL c5) s0_sound.1 (tCL_sound c5_ok)
    (p := declPair Guest.Software.guestFn_is_zero_bytes)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 19) (by decide)) ⟨_, rfl⟩)
    (i := 1) (x := nm "n") (by decide_cbv) (b := 32) (B := 33) (by decide_cbv)) c5_ok

def c7 : Cond := (nm "is_zero_bytes", 1, 48, 49) :: c6
theorem c7_ok : CondOk σ c7 :=
  condOk_cons (calleeA (tU := fun g => s0.1.lookup g) (tC := tCL c6) s0_sound.1 (tCL_sound c6_ok)
    (p := declPair Guest.Software.guestFn_is_zero_bytes)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 19) (by decide)) ⟨_, rfl⟩)
    (i := 1) (x := nm "n") (by decide_cbv) (b := 48) (B := 49) (by decide_cbv)) c6_ok

def c8 : Cond := (nm "is_zero_bytes", 1, 64, 65) :: c7
theorem c8_ok : CondOk σ c8 :=
  condOk_cons (calleeA (tU := fun g => s0.1.lookup g) (tC := tCL c7) s0_sound.1 (tCL_sound c7_ok)
    (p := declPair Guest.Software.guestFn_is_zero_bytes)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 19) (by decide)) ⟨_, rfl⟩)
    (i := 1) (x := nm "n") (by decide_cbv) (b := 64) (B := 65) (by decide_cbv)) c7_ok

def c9 : Cond := (nm "is_zero_bytes", 1, 96, 97) :: c8
theorem c9_ok : CondOk σ c9 :=
  condOk_cons (calleeA (tU := fun g => s0.1.lookup g) (tC := tCL c8) s0_sound.1 (tCL_sound c8_ok)
    (p := declPair Guest.Software.guestFn_is_zero_bytes)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 19) (by decide)) ⟨_, rfl⟩)
    (i := 1) (x := nm "n") (by decide_cbv) (b := 96) (B := 97) (by decide_cbv)) c8_ok

def c10 : Cond := (nm "is_zero_bytes", 1, 256, 257) :: c9
theorem c10_ok : CondOk σ c10 :=
  condOk_cons (calleeA (tU := fun g => s0.1.lookup g) (tC := tCL c9) s0_sound.1 (tCL_sound c9_ok)
    (p := declPair Guest.Software.guestFn_is_zero_bytes)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 19) (by decide)) ⟨_, rfl⟩)
    (i := 1) (x := nm "n") (by decide_cbv) (b := 256) (B := 257) (by decide_cbv)) c9_ok

def c11 : Cond := (nm "is_zero_bytes", 1, 4096, 4097) :: c10
theorem c11_ok : CondOk σ c11 :=
  condOk_cons (calleeA (tU := fun g => s0.1.lookup g) (tC := tCL c10) s0_sound.1 (tCL_sound c10_ok)
    (p := declPair Guest.Software.guestFn_is_zero_bytes)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 19) (by decide)) ⟨_, rfl⟩)
    (i := 1) (x := nm "n") (by decide_cbv) (b := 4096) (B := 4097) (by decide_cbv)) c10_ok

def c12 : Cond := (nm "u256_from_be", 1, 1, 6) :: c11
theorem c12_ok : CondOk σ c12 :=
  condOk_cons (calleeA (tU := fun g => s0.1.lookup g) (tC := tCL c11) s0_sound.1 (tCL_sound c11_ok)
    (p := declPair Guest.Software.guestFn_u256_from_be)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 86) (by decide)) ⟨_, rfl⟩)
    (i := 1) (x := nm "n") (by decide_cbv) (b := 1) (B := 6) (by decide_cbv)) c11_ok

def c13 : Cond := (nm "u256_from_be", 1, 2, 7) :: c12
theorem c13_ok : CondOk σ c13 :=
  condOk_cons (calleeA (tU := fun g => s0.1.lookup g) (tC := tCL c12) s0_sound.1 (tCL_sound c12_ok)
    (p := declPair Guest.Software.guestFn_u256_from_be)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 86) (by decide)) ⟨_, rfl⟩)
    (i := 1) (x := nm "n") (by decide_cbv) (b := 2) (B := 7) (by decide_cbv)) c12_ok

def c14 : Cond := (nm "u256_from_be", 1, 4, 9) :: c13
theorem c14_ok : CondOk σ c14 :=
  condOk_cons (calleeA (tU := fun g => s0.1.lookup g) (tC := tCL c13) s0_sound.1 (tCL_sound c13_ok)
    (p := declPair Guest.Software.guestFn_u256_from_be)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 86) (by decide)) ⟨_, rfl⟩)
    (i := 1) (x := nm "n") (by decide_cbv) (b := 4) (B := 9) (by decide_cbv)) c13_ok

def c15 : Cond := (nm "u256_from_be", 1, 12, 17) :: c14
theorem c15_ok : CondOk σ c15 :=
  condOk_cons (calleeA (tU := fun g => s0.1.lookup g) (tC := tCL c14) s0_sound.1 (tCL_sound c14_ok)
    (p := declPair Guest.Software.guestFn_u256_from_be)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 86) (by decide)) ⟨_, rfl⟩)
    (i := 1) (x := nm "n") (by decide_cbv) (b := 12) (B := 17) (by decide_cbv)) c14_ok

def c16 : Cond := (nm "u256_from_be", 1, 16, 21) :: c15
theorem c16_ok : CondOk σ c16 :=
  condOk_cons (calleeA (tU := fun g => s0.1.lookup g) (tC := tCL c15) s0_sound.1 (tCL_sound c15_ok)
    (p := declPair Guest.Software.guestFn_u256_from_be)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 86) (by decide)) ⟨_, rfl⟩)
    (i := 1) (x := nm "n") (by decide_cbv) (b := 16) (B := 21) (by decide_cbv)) c15_ok

def c17 : Cond := (nm "u256_from_be", 1, 32, 37) :: c16
theorem c17_ok : CondOk σ c17 :=
  condOk_cons (calleeA (tU := fun g => s0.1.lookup g) (tC := tCL c16) s0_sound.1 (tCL_sound c16_ok)
    (p := declPair Guest.Software.guestFn_u256_from_be)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 86) (by decide)) ⟨_, rfl⟩)
    (i := 1) (x := nm "n") (by decide_cbv) (b := 32) (B := 37) (by decide_cbv)) c16_ok

def c18 : Cond := (nm "u256_from_be", 1, 48, 53) :: c17
theorem c18_ok : CondOk σ c18 :=
  condOk_cons (calleeA (tU := fun g => s0.1.lookup g) (tC := tCL c17) s0_sound.1 (tCL_sound c17_ok)
    (p := declPair Guest.Software.guestFn_u256_from_be)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 86) (by decide)) ⟨_, rfl⟩)
    (i := 1) (x := nm "n") (by decide_cbv) (b := 48) (B := 53) (by decide_cbv)) c17_ok

def c19 : Cond := (nm "u256_from_be", 1, 64, 69) :: c18
theorem c19_ok : CondOk σ c19 :=
  condOk_cons (calleeA (tU := fun g => s0.1.lookup g) (tC := tCL c18) s0_sound.1 (tCL_sound c18_ok)
    (p := declPair Guest.Software.guestFn_u256_from_be)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 86) (by decide)) ⟨_, rfl⟩)
    (i := 1) (x := nm "n") (by decide_cbv) (b := 64) (B := 69) (by decide_cbv)) c18_ok

def c20 : Cond := (nm "u256_from_be", 1, 96, 101) :: c19
theorem c20_ok : CondOk σ c20 :=
  condOk_cons (calleeA (tU := fun g => s0.1.lookup g) (tC := tCL c19) s0_sound.1 (tCL_sound c19_ok)
    (p := declPair Guest.Software.guestFn_u256_from_be)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 86) (by decide)) ⟨_, rfl⟩)
    (i := 1) (x := nm "n") (by decide_cbv) (b := 96) (B := 101) (by decide_cbv)) c19_ok

end InitECandidate.Solver.KeyF
