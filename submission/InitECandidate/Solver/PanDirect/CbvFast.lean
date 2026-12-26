import InitECandidate.Solver.PanDirect.Soundness
import InitE.NameComputation

/-!
# Zero-Axiom `@[cbv_eval]` Acceleration Rules (`PanDirect/CbvFast.lean`)

Proves exact equations for `instBytes`, `progBytesLen`, `progStepsLen`, `instSteps`,
`listIdxOf`, and `assignPcsFn` so `decide_cbv` evaluates `programCheck` across all 813
functions of `Guest.Software.guestAst` without unfolding `riscvEnc` or `riscvAst`
or running `dite` on `MlString`.
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.Basis.Pure.MlString
open Flapjack.Pancake.PanLang
open Flapjack.Compiler.Encoders.Asm
open Flapjack.Compiler.Encoders.RiscV.Target
open Flapjack.RiscV.L3

set_option autoImplicit false

/-! ## Fast `instSteps` and `progStepsLen` / `progBytesLen` rules -/

@[cbv_eval] theorem cbv_instBytes (i : HolAsm 64) :
    instBytes i = 4 * instSteps i :=
  instBytes_eq_four_mul i

@[cbv_eval] theorem cbv_progBytesLen (p : List (HolAsm 64)) :
    progBytesLen p = 4 * progStepsLen p :=
  progBytesLen_eq_four_mul_steps p

@[cbv_eval] theorem cbv_progStepsLen_nil :
    progStepsLen [] = 0 := rfl

@[cbv_eval] theorem cbv_progStepsLen_cons (i : HolAsm 64) (r : List (HolAsm 64)) :
    progStepsLen (i :: r) = instSteps i + progStepsLen r := by
  simp [progStepsLen, instSteps]

@[cbv_eval] theorem cbv_progStepsLen_append (p1 p2 : List (HolAsm 64)) :
    progStepsLen (p1 ++ p2) = progStepsLen p1 + progStepsLen p2 := by
  simp [progStepsLen]

@[cbv_eval] theorem cbv_instSteps_mem (op : HolMemop) (r rb : Nat) (off : BitVec 64) :
    instSteps (.inst (.mem op r (.addr rb off))) = 1 := by
  cases op <;> rfl

@[cbv_eval] theorem cbv_instSteps_binop_reg (op : Flapjack.BinOp) (d s1 s2 : Nat) :
    instSteps (.inst (.arith (.binop op d s1 (.reg s2)))) = 1 := by
  cases op <;> rfl

@[cbv_eval] theorem cbv_instSteps_binop_imm (op : Flapjack.BinOp) (d s1 : Nat) (imm : BitVec 64) :
    instSteps (.inst (.arith (.binop op d s1 (.imm imm)))) = 1 := by
  cases op <;> rfl

@[cbv_eval] theorem cbv_instSteps_longMul (a b c d : Nat) :
    instSteps (.inst (.arith (.longMul a b c d))) = 2 := rfl

@[cbv_eval] theorem cbv_instSteps_addCarry (a b c d : Nat) :
    instSteps (.inst (.arith (.addCarry a b c d))) = 6 := rfl

@[cbv_eval] theorem cbv_instSteps_shift_imm (sh : Flapjack.Shift) (d s1 : Nat) (i : BitVec 64) :
    instSteps (.inst (.arith (.shift sh d s1 (.imm i)))) =
      (match sh with | .ror => 3 | _ => 1) := by
  cases sh <;> rfl

@[cbv_eval] theorem cbv_instSteps_shift_reg (sh : Flapjack.Shift) (d s1 s2 : Nat) :
    instSteps (.inst (.arith (.shift sh d s1 (.reg s2)))) =
      (match sh with | .ror => 5 | _ => 1) := by
  cases sh <;> rfl

@[cbv_eval] theorem cbv_instSteps_jumpReg (r : Nat) :
    instSteps (.jumpReg r) = 1 := rfl

private theorem riscvConst32_length (r : BitVec 5) (i : BitVec 32) :
    (riscvConst32 r i).length = 2 := by
  unfold riscvConst32; split_ifs <;> rfl

@[cbv_eval] theorem cbv_instSteps_const (r : Nat) (i : BitVec 64) :
    instSteps (.inst (.const r i)) =
      let n := i.toNat
      if n < 2048 || n ≥ 18446744073709549568 then 1
      else if n < 2147483648 || n ≥ 18446744071562067968 then 2
      else 6 := by
  have h12 : (i == (holWordExtract 12 11 0 i).signExtend 64) =
      (decide (i.toNat < 2048) || decide (i.toNat ≥ 18446744073709549568)) := by
    have hlt := i.isLt
    unfold holWordExtract
    rw [Bool.eq_iff_iff]
    simp only [beq_iff_eq, Bool.or_eq_true, decide_eq_true_eq, ← BitVec.toNat_inj,
      BitVec.toNat_signExtend, BitVec.toNat_setWidth, BitVec.toNat_ofNat, Nat.shiftRight_zero,
      BitVec.msb_eq_decide]
    rw [show min 11 (64 - 1) + 1 - 0 = 12 by decide]
    split_ifs <;> omega
  have h32 : ((holWordExtract 32 63 32 i == 0 && !i.getLsbD 31) ||
              (holWordExtract 32 63 32 i == -1 && i.getLsbD 31)) =
      (decide (i.toNat < 2147483648) || decide (i.toNat ≥ 18446744071562067968)) := by
    have hlt := i.isLt
    unfold holWordExtract
    rw [Bool.eq_iff_iff]
    simp only [Bool.or_eq_true, Bool.and_eq_true, Bool.not_eq_true', beq_iff_eq, decide_eq_true_eq,
      ← BitVec.toNat_inj, BitVec.toNat_setWidth, BitVec.toNat_ofNat]
    have hneg : ((-1 : BitVec 32).toNat) = 4294967295 := by decide
    have hzero : ((0 : BitVec 32).toNat) = 0 := rfl
    have hlsb : i.getLsbD 31 = decide ((i.toNat / 2147483648) % 2 = 1) := by
      rw [BitVec.getLsbD, Nat.testBit_eq_decide_div_mod_eq]
    have hdiv : i.toNat >>> 32 = i.toNat / 4294967296 := Nat.shiftRight_eq_div_pow i.toNat 32
    rw [hneg, hzero, hlsb, hdiv, show min 63 (64 - 1) + 1 - 32 = 32 by decide]
    simp only [decide_eq_true_eq, decide_eq_false_iff_not]
    omega
  unfold instSteps riscvAst
  dsimp only
  rw [h12, h32]
  split_ifs <;> simp [riscvConst32_length]

@[cbv_eval] theorem cbv_progStepsLen_emitPush (r : Nat) :
    progStepsLen (emitPush r) = 2 := rfl

@[cbv_eval] theorem cbv_progStepsLen_emitPop (r : Nat) :
    progStepsLen (emitPop r) = 2 := rfl

@[cbv_eval] theorem cbv_progStepsLen_emitAddSp (d : Int) :
    progStepsLen (emitAddSp d) = if d == 0 then 0 else 1 := by
  unfold emitAddSp; split_ifs <;> rfl

@[cbv_eval] theorem cbv_progStepsLen_emitPushWordsFrom (b : Nat) (s step : Int) (n : Nat) :
    progStepsLen (emitPushWordsFrom b s step n) = 3 * n := by
  have h := emitPushWordsFrom_bytes b s step n
  rw [progBytesLen_eq_four_mul_steps] at h; omega

@[cbv_eval] theorem cbv_progStepsLen_emitPopWordsTo (b : Nat) (s step : Int) (n : Nat) :
    progStepsLen (emitPopWordsTo b s step n) = 3 * n := by
  have h := emitPopWordsTo_bytes b s step n
  rw [progBytesLen_eq_four_mul_steps] at h; omega

@[cbv_eval] theorem cbv_progStepsLen_emitStoreRetRegs (b : Nat) (s step : Int) (n : Nat) :
    progStepsLen (emitStoreRetRegs b s step n) = n := by
  have h := emitStoreRetRegs_bytes b s step n
  rw [progBytesLen_eq_four_mul_steps] at h; omega

@[cbv_eval] theorem cbv_progStepsLen_emitCall (pc t : Nat) :
    progStepsLen (emitCall pc t) = 2 := by
  have h := emitCall_bytes pc t
  rw [progBytesLen_eq_four_mul_steps] at h; omega

/-! ## Fast `expStepsFast` (skips constructing `List (HolAsm 64)` & `BitVec.ofInt`!) -/

def constStepsFast (w : BitVec 64) : Nat :=
  let n := w.toNat
  if n < 2048 || n ≥ 18446744073709549568 then 1
  else if n < 2147483648 || n ≥ 18446744071562067968 then 2
  else 6

theorem instSteps_const_eq_fast (r : Nat) (w : BitVec 64) :
    instSteps (.inst (.const r w)) = constStepsFast w :=
  cbv_instSteps_const r w

/-! ## Structurally recursive `canCompileWordFast`, `wordStepsFast`, `expStepsFast` (ZERO `WellFounded.fix`!) -/

mutual
def canCompileWordFast (env : LocalEnv) (idx : Nat) : ExpHOL 64 → Bool
  | .const _ => decide (idx ≤ 15)
  | .var .local x =>
      decide (idx ≤ 15) &&
      match env.lookup x with
      | some slot => isOneShape slot.shape
      | none => false
  | .var .global _ => decide (idx ≤ 15)
  | .baseAddr | .topAddr | .bytesInWord => decide (idx ≤ 15)
  | .rfield fidx (.var .local x) =>
      decide (idx ≤ 15) &&
      match env.lookup x with
      | some slot =>
          match slot.shape with
          | .comb shs =>
              match fieldWordOffset shs fidx with
              | some (_, .one) => true
              | _ => false
          | _ => false
      | none => false
  | .load .one (.op .add [b, .const c]) =>
      if isImm12 c then canCompileWordFast env idx b
      else canCompileWordFast env idx b &&
        (if isBinopImmOk .add c then true else decide (idx + 1 ≤ 15))
  | .load .one (.op .add [b, .const c1, .const c2]) =>
      if isImm12 (c1 + c2) then canCompileWordFast env idx b
      else canCompileWordFast env idx b &&
        (if isBinopImmOk .add c1 then true else decide (idx + 1 ≤ 15)) &&
        (if isBinopImmOk .add c2 then true else decide (idx + 1 ≤ 15))
  | .load .one addr => canCompileWordFast env idx addr
  | .loadByte (.op .add [b, .const c]) =>
      if isImm12 c then canCompileWordFast env idx b
      else canCompileWordFast env idx b &&
        (if isBinopImmOk .add c then true else decide (idx + 1 ≤ 15))
  | .loadByte (.op .add [b, .const c1, .const c2]) =>
      if isImm12 (c1 + c2) then canCompileWordFast env idx b
      else canCompileWordFast env idx b &&
        (if isBinopImmOk .add c1 then true else decide (idx + 1 ≤ 15)) &&
        (if isBinopImmOk .add c2 then true else decide (idx + 1 ≤ 15))
  | .loadByte addr => canCompileWordFast env idx addr
  | .op bop es =>
      match es with
      | [] => decide (idx ≤ 15) && (binopIdentity bop).isSome
      | e0 :: rest => canCompileWordFast env idx e0 && canCompileWordOpRestFast env idx bop rest
  | .panop .mul [e1, e2] =>
      decide (idx + 2 ≤ 15) && canCompileWordFast env idx e1 && canCompileWordFast env (idx + 1) e2
  | .shift sh e1 (.const k) =>
      if k.toNat < 64 && (sh == .lsl || 0 < k.toNat || k.toNat == 0) then
        canCompileWordFast env idx e1
      else
        decide (idx + 1 ≤ 15) && canCompileWordFast env idx e1 && decide (idx + 1 ≤ 15)
  | .shift _ e1 e2 =>
      decide (idx + 1 ≤ 15) && canCompileWordFast env idx e1 && canCompileWordFast env (idx + 1) e2
  | .cmp _ e1 e2 =>
      decide (idx + 2 ≤ 15) && canCompileWordFast env (idx + 1) e1 && canCompileWordFast env (idx + 2) e2
  | _ => false

def canCompileWordOpRestFast (env : LocalEnv) (idx : Nat) (bop : Flapjack.BinOp) :
    List (ExpHOL 64) → Bool
  | [] => true
  | .const w :: rest =>
      let okA :=
        if bop == .and && w == 4294967295#64 then true
        else if isBinopImmOk bop w then true
        else decide (idx + 1 ≤ 15)
      okA && canCompileWordOpRestFast env idx bop rest
  | a :: rest =>
      (decide (idx + 1 ≤ 15) && canCompileWordFast env (idx + 1) a) &&
      canCompileWordOpRestFast env idx bop rest
end

private theorem cbv_canCompileWord_aux (env : LocalEnv) :
    ∀ (n : Nat) (idx : Nat) (e : ExpHOL 64), sizeOf e ≤ n →
      canCompileWord env idx e = canCompileWordFast env idx e := by
  intro n
  induction n with
  | zero => intro _ e he; cases e <;> simp at he
  | succ n ih =>
    have ihOp : ∀ (idx : Nat) (bop : Flapjack.BinOp) (es : List (ExpHOL 64)), sizeOf es ≤ n →
        canCompileWordOpRest env idx bop es = canCompileWordOpRestFast env idx bop es := by
      intro idx bop es hes
      induction es with
      | nil => unfold canCompileWordOpRest canCompileWordOpRestFast; rfl
      | cons a rest ihr =>
        unfold canCompileWordOpRest canCompileWordOpRestFast
        dsimp only
        rw [ihr (by simp at hes; omega)]
        congr 1
        cases a with
        | const w => rfl
        | _ =>
          dsimp only
          rw [ih (idx + 1) _ (by simp at hes ⊢; omega)]
    have hadd1 : ∀ (idx : Nat) (b : ExpHOL 64) (c : BitVec 64), sizeOf b ≤ n →
        canCompileWord env idx (.op .add [b, .const c]) =
          (canCompileWordFast env idx b &&
            (if isBinopImmOk .add c then true else decide (idx + 1 ≤ 15))) := by
      intro idx b c hb
      unfold canCompileWord; dsimp only
      rw [ih idx b hb]
      unfold canCompileWordOpRest; dsimp only
      unfold canCompileWordOpRest
      simp [Bool.and_true]
    have hadd2 : ∀ (idx : Nat) (b : ExpHOL 64) (c1 c2 : BitVec 64), sizeOf b ≤ n →
        canCompileWord env idx (.op .add [b, .const c1, .const c2]) =
          (canCompileWordFast env idx b &&
            (if isBinopImmOk .add c1 then true else decide (idx + 1 ≤ 15)) &&
            (if isBinopImmOk .add c2 then true else decide (idx + 1 ≤ 15))) := by
      intro idx b c1 c2 hb
      unfold canCompileWord; dsimp only
      rw [ih idx b hb]
      unfold canCompileWordOpRest; dsimp only
      unfold canCompileWordOpRest; dsimp only
      unfold canCompileWordOpRest
      simp [Bool.and_true, Bool.and_assoc]
    intro idx e he
    cases e with
    | const _ | baseAddr | topAddr | bytesInWord | rstruct _ | nstruct _ _ | nfield _ _ | load32 _ =>
      unfold canCompileWord canCompileWordFast; rfl
    | var vk x =>
      cases vk <;> (unfold canCompileWord canCompileWordFast; rfl)
    | rfield fidx inner =>
      cases inner with
      | var vk x => cases vk <;> (unfold canCompileWord canCompileWordFast; rfl)
      | _ => unfold canCompileWord canCompileWordFast; rfl
    | load sh addr =>
      cases sh with
      | one =>
        unfold canCompileWord
        split
        · rename_i b c; simp only [canCompileWordFast]
          by_cases hc : isImm12 c = true
          · rw [if_pos hc, if_pos hc, ih idx b (by simp at he; omega)]
          · rw [if_neg hc, if_neg hc, hadd1 idx b c (by simp at he; omega)]
        · rename_i b c1 c2; simp only [canCompileWordFast]
          by_cases hc : isImm12 (c1 + c2) = true
          · rw [if_pos hc, if_pos hc, ih idx b (by simp at he; omega)]
          · rw [if_neg hc, if_neg hc, hadd2 idx b c1 c2 (by simp at he; omega)]
        · rename_i hne1 hne2
          have hfastEq : canCompileWordFast env idx (.load .one addr) = canCompileWordFast env idx addr := by
            cases addr with
            | op bop es =>
              cases bop with
              | add =>
                rcases es with _ | ⟨a, _ | ⟨b, _ | ⟨c, _ | _⟩⟩⟩ <;> try rfl
                · cases b <;> first | exact absurd rfl (hne1 _ _) | rfl
                · cases b <;> cases c <;> first | exact absurd rfl (hne2 _ _ _) | rfl
                · cases b <;> cases c <;> rfl
              | _ => rfl
            | _ => rfl
          rw [hfastEq]; exact ih idx addr (by simp at he; omega)
      | comb _ | named _ => unfold canCompileWord canCompileWordFast; rfl
    | loadByte addr =>
      unfold canCompileWord
      split
      · rename_i b c; simp only [canCompileWordFast]
        by_cases hc : isImm12 c = true
        · rw [if_pos hc, if_pos hc, ih idx b (by simp at he; omega)]
        · rw [if_neg hc, if_neg hc, hadd1 idx b c (by simp at he; omega)]
      · rename_i b c1 c2; simp only [canCompileWordFast]
        by_cases hc : isImm12 (c1 + c2) = true
        · rw [if_pos hc, if_pos hc, ih idx b (by simp at he; omega)]
        · rw [if_neg hc, if_neg hc, hadd2 idx b c1 c2 (by simp at he; omega)]
      · rename_i hne1 hne2
        have hfastEq : canCompileWordFast env idx (.loadByte addr) = canCompileWordFast env idx addr := by
          cases addr with
          | op bop es =>
            cases bop with
            | add =>
              rcases es with _ | ⟨a, _ | ⟨b, _ | ⟨c, _ | _⟩⟩⟩ <;> try rfl
              · cases b <;> first | exact absurd rfl (hne1 _ _) | rfl
              · cases b <;> cases c <;> first | exact absurd rfl (hne2 _ _ _) | rfl
              · cases b <;> cases c <;> rfl
            | _ => rfl
          | _ => rfl
        rw [hfastEq]; exact ih idx addr (by simp at he; omega)
    | op bop es =>
      unfold canCompileWord canCompileWordFast
      cases es with
      | nil => rfl
      | cons e0 rest =>
        dsimp only
        rw [ih idx e0 (by simp at he; omega), ihOp idx bop rest (by simp at he; omega)]
    | panop op args =>
      unfold canCompileWord canCompileWordFast
      cases op with
      | mul =>
        match args with
        | [e1, e2] =>
          dsimp only
          rw [ih idx e1 (by simp at he; omega), ih (idx + 1) e2 (by simp at he; omega)]
        | [] | [_] | _ :: _ :: _ :: _ => rfl
    | shift sh e1 e2 =>
      unfold canCompileWord
      cases e2 with
      | const k =>
        dsimp only
        conv => rhs; unfold canCompileWordFast
        split_ifs
        · exact ih idx e1 (by simp at he; omega)
        · rw [ih idx e1 (by simp at he; omega)]
          unfold canCompileWord; rfl
      | _ =>
        dsimp only
        conv => rhs; unfold canCompileWordFast
        rw [ih idx e1 (by simp at he; omega), ih (idx + 1) _ (by simp at he ⊢; omega)]
    | cmp cmp e1 e2 =>
      unfold canCompileWord canCompileWordFast
      rw [ih (idx + 1) e1 (by simp at he; omega), ih (idx + 2) e2 (by simp at he; omega)]

@[cbv_eval] theorem cbv_canCompileWord (env : LocalEnv) (idx : Nat) (e : ExpHOL 64) :
    canCompileWord env idx e = canCompileWordFast env idx e :=
  cbv_canCompileWord_aux env (sizeOf e) idx e (Nat.le_refl _)

/-! Per-constructor `@[cbv_eval]` rules so `cbv` NEVER unfolds `canCompileWordFast.match_1`! -/
@[cbv_eval] theorem cbv_ccwf_const (env : LocalEnv) (idx : Nat) (w : BitVec 64) :
    canCompileWordFast env idx (.const w) = decide (idx ≤ 15) := rfl
@[cbv_eval] theorem cbv_ccwf_var_local (env : LocalEnv) (idx : Nat) (x : MlS) :
    canCompileWordFast env idx (.var .local x) =
      (decide (idx ≤ 15) && match env.lookup x with | some slot => isOneShape slot.shape | none => false) := rfl
@[cbv_eval] theorem cbv_ccwf_var_global (env : LocalEnv) (idx : Nat) (g : MlS) :
    canCompileWordFast env idx (.var .global g) = decide (idx ≤ 15) := rfl
@[cbv_eval] theorem cbv_ccwf_baseAddr (env : LocalEnv) (idx : Nat) :
    canCompileWordFast env idx .baseAddr = decide (idx ≤ 15) := rfl
@[cbv_eval] theorem cbv_ccwf_topAddr (env : LocalEnv) (idx : Nat) :
    canCompileWordFast env idx .topAddr = decide (idx ≤ 15) := rfl
@[cbv_eval] theorem cbv_ccwf_bytesInWord (env : LocalEnv) (idx : Nat) :
    canCompileWordFast env idx .bytesInWord = decide (idx ≤ 15) := rfl
@[cbv_eval] theorem cbv_ccwf_rstruct (env : LocalEnv) (idx : Nat) (es : List (ExpHOL 64)) :
    canCompileWordFast env idx (.rstruct es) = false := rfl
@[cbv_eval] theorem cbv_ccwf_rfield_var_local (env : LocalEnv) (idx fidx : Nat) (x : MlS) :
    canCompileWordFast env idx (.rfield fidx (.var .local x)) =
      (decide (idx ≤ 15) &&
        match env.lookup x with
        | some slot =>
            match slot.shape with
            | .comb shs =>
                match fieldWordOffset shs fidx with
                | some (_, .one) => true
                | _ => false
            | _ => false
        | none => false) := rfl
@[cbv_eval] theorem cbv_ccwf_op_nil (env : LocalEnv) (idx : Nat) (bop : Flapjack.BinOp) :
    canCompileWordFast env idx (.op bop []) = (decide (idx ≤ 15) && (binopIdentity bop).isSome) := rfl
@[cbv_eval] theorem cbv_ccwf_op_cons (env : LocalEnv) (idx : Nat) (bop : Flapjack.BinOp)
    (e0 : ExpHOL 64) (rest : List (ExpHOL 64)) :
    canCompileWordFast env idx (.op bop (e0 :: rest)) =
      (canCompileWordFast env idx e0 && canCompileWordOpRestFast env idx bop rest) := rfl
@[cbv_eval] theorem cbv_ccwf_panop_mul2 (env : LocalEnv) (idx : Nat) (e1 e2 : ExpHOL 64) :
    canCompileWordFast env idx (.panop .mul [e1, e2]) =
      (decide (idx + 2 ≤ 15) && canCompileWordFast env idx e1 && canCompileWordFast env (idx + 1) e2) := rfl
@[cbv_eval] theorem cbv_ccwf_shift_const (env : LocalEnv) (idx : Nat) (sh : Flapjack.Shift)
    (e1 : ExpHOL 64) (k : BitVec 64) :
    canCompileWordFast env idx (.shift sh e1 (.const k)) =
      (if k.toNat < 64 && (sh == .lsl || 0 < k.toNat || k.toNat == 0) then
         canCompileWordFast env idx e1
       else decide (idx + 1 ≤ 15) && canCompileWordFast env idx e1 && decide (idx + 1 ≤ 15)) := rfl
@[cbv_eval] theorem cbv_ccwf_cmp (env : LocalEnv) (idx : Nat) (cmp : Cmp) (e1 e2 : ExpHOL 64) :
    canCompileWordFast env idx (.cmp cmp e1 e2) =
      (decide (idx + 2 ≤ 15) && canCompileWordFast env (idx + 1) e1 && canCompileWordFast env (idx + 2) e2) := rfl
@[cbv_eval] theorem cbv_ccworf_nil (env : LocalEnv) (idx : Nat) (bop : Flapjack.BinOp) :
    canCompileWordOpRestFast env idx bop [] = true := rfl
@[cbv_eval] theorem cbv_ccworf_const (env : LocalEnv) (idx : Nat) (bop : Flapjack.BinOp)
    (w : BitVec 64) (rest : List (ExpHOL 64)) :
    canCompileWordOpRestFast env idx bop (.const w :: rest) =
      ((if bop == .and && w == 4294967295#64 then true
        else if isBinopImmOk bop w then true
        else decide (idx + 1 ≤ 15)) && canCompileWordOpRestFast env idx bop rest) := rfl
@[cbv_eval] theorem cbv_ccworf_var (env : LocalEnv) (idx : Nat) (bop : Flapjack.BinOp)
    (vk : VarKind) (x : MlS) (rest : List (ExpHOL 64)) :
    canCompileWordOpRestFast env idx bop (.var vk x :: rest) =
      ((decide (idx + 1 ≤ 15) && canCompileWordFast env (idx + 1) (.var vk x)) &&
        canCompileWordOpRestFast env idx bop rest) := rfl
@[cbv_eval] theorem cbv_ccworf_op (env : LocalEnv) (idx : Nat) (bop b2 : Flapjack.BinOp)
    (es rest : List (ExpHOL 64)) :
    canCompileWordOpRestFast env idx bop (.op b2 es :: rest) =
      ((decide (idx + 1 ≤ 15) && canCompileWordFast env (idx + 1) (.op b2 es)) &&
        canCompileWordOpRestFast env idx bop rest) := rfl
@[cbv_eval] theorem cbv_ccworf_shift (env : LocalEnv) (idx : Nat) (bop : Flapjack.BinOp)
    (sh : Flapjack.Shift) (e1 e2 : ExpHOL 64) (rest : List (ExpHOL 64)) :
    canCompileWordOpRestFast env idx bop (.shift sh e1 e2 :: rest) =
      ((decide (idx + 1 ≤ 15) && canCompileWordFast env (idx + 1) (.shift sh e1 e2)) &&
        canCompileWordOpRestFast env idx bop rest) := rfl
@[cbv_eval] theorem cbv_ccworf_panop (env : LocalEnv) (idx : Nat) (bop : Flapjack.BinOp)
    (po : PanOp) (args rest : List (ExpHOL 64)) :
    canCompileWordOpRestFast env idx bop (.panop po args :: rest) =
      ((decide (idx + 1 ≤ 15) && canCompileWordFast env (idx + 1) (.panop po args)) &&
        canCompileWordOpRestFast env idx bop rest) := rfl
@[cbv_eval] theorem cbv_ccworf_rfield (env : LocalEnv) (idx : Nat) (bop : Flapjack.BinOp)
    (fi : Nat) (e : ExpHOL 64) (rest : List (ExpHOL 64)) :
    canCompileWordOpRestFast env idx bop (.rfield fi e :: rest) =
      ((decide (idx + 1 ≤ 15) && canCompileWordFast env (idx + 1) (.rfield fi e)) &&
        canCompileWordOpRestFast env idx bop rest) := rfl
@[cbv_eval] theorem cbv_ccworf_load (env : LocalEnv) (idx : Nat) (bop : Flapjack.BinOp)
    (sh : ShapeHOL) (a : ExpHOL 64) (rest : List (ExpHOL 64)) :
    canCompileWordOpRestFast env idx bop (.load sh a :: rest) =
      ((decide (idx + 1 ≤ 15) && canCompileWordFast env (idx + 1) (.load sh a)) &&
        canCompileWordOpRestFast env idx bop rest) := rfl
@[cbv_eval] theorem cbv_ccworf_loadByte (env : LocalEnv) (idx : Nat) (bop : Flapjack.BinOp)
    (a : ExpHOL 64) (rest : List (ExpHOL 64)) :
    canCompileWordOpRestFast env idx bop (.loadByte a :: rest) =
      ((decide (idx + 1 ≤ 15) && canCompileWordFast env (idx + 1) (.loadByte a)) &&
        canCompileWordOpRestFast env idx bop rest) := rfl
@[cbv_eval] theorem cbv_ccworf_cmp (env : LocalEnv) (idx : Nat) (bop : Flapjack.BinOp)
    (c : Cmp) (e1 e2 : ExpHOL 64) (rest : List (ExpHOL 64)) :
    canCompileWordOpRestFast env idx bop (.cmp c e1 e2 :: rest) =
      ((decide (idx + 1 ≤ 15) && canCompileWordFast env (idx + 1) (.cmp c e1 e2)) &&
        canCompileWordOpRestFast env idx bop rest) := rfl

mutual
def wordStepsFast (L : ProgLayout) (env : LocalEnv) : ExpHOL 64 → Nat
  | .const w => constStepsFast w
  | .var .local x =>
      match env.lookup x with
      | some _ => 1
      | none => 0
  | .var .global g =>
      match L.globalIdx g with
      | some _ => 1
      | none => 0
  | .baseAddr => 1
  | .topAddr => constStepsFast (BitVec.ofNat 64 heapEnd)
  | .bytesInWord => 1
  | .rfield fidx (.var .local x) =>
      match env.lookup x with
      | some slot =>
          match slot.shape with
          | .comb shs =>
              match fieldWordOffset shs fidx with
              | some _ => 1
              | none => 0
          | _ => 0
      | none => 0
  | .load .one (.op .add [b, .const c]) =>
      if isImm12 c then wordStepsFast L env b + 1
      else wordStepsFast L env b + (if isBinopImmOk .add c then 1 else constStepsFast c + 1) + 1
  | .load .one (.op .add [b, .const c1, .const c2]) =>
      if isImm12 (c1 + c2) then wordStepsFast L env b + 1
      else wordStepsFast L env b +
        (if isBinopImmOk .add c1 then 1 else constStepsFast c1 + 1) +
        (if isBinopImmOk .add c2 then 1 else constStepsFast c2 + 1) + 1
  | .load .one addr => wordStepsFast L env addr + 1
  | .loadByte (.op .add [b, .const c]) =>
      if isImm12 c then wordStepsFast L env b + 1
      else wordStepsFast L env b + (if isBinopImmOk .add c then 1 else constStepsFast c + 1) + 1
  | .loadByte (.op .add [b, .const c1, .const c2]) =>
      if isImm12 (c1 + c2) then wordStepsFast L env b + 1
      else wordStepsFast L env b +
        (if isBinopImmOk .add c1 then 1 else constStepsFast c1 + 1) +
        (if isBinopImmOk .add c2 then 1 else constStepsFast c2 + 1) + 1
  | .loadByte addr => wordStepsFast L env addr + 1
  | .op bop es =>
      match es with
      | [] =>
          match binopIdentity bop with
          | some _ => 1
          | none => 0
      | e0 :: rest => wordStepsFast L env e0 + wordOpRestStepsFast L env bop rest
  | .panop .mul [e1, e2] => wordStepsFast L env e1 + wordStepsFast L env e2 + 2
  | .shift sh e1 (.const k) =>
      if k.toNat == 0 then wordStepsFast L env e1
      else if k.toNat < 64 then wordStepsFast L env e1 + (match sh with | .ror => 3 | _ => 1)
      else wordStepsFast L env e1 + constStepsFast k + (match sh with | .ror => 5 | _ => 1)
  | .shift sh e1 e2 =>
      wordStepsFast L env e1 + wordStepsFast L env e2 + (match sh with | .ror => 5 | _ => 1)
  | .cmp cmp e1 e2 =>
      wordStepsFast L env e1 + wordStepsFast L env e2 + 2 +
        (match cmp with | .test | .notTest => 2 | _ => 1)
  | _ => 0

def wordOpRestStepsFast (L : ProgLayout) (env : LocalEnv) (bop : Flapjack.BinOp) :
    List (ExpHOL 64) → Nat
  | [] => 0
  | .const w :: rest =>
      let sA :=
        if bop == .and && w == 4294967295#64 then 2
        else if isBinopImmOk bop w then 1
        else constStepsFast w + 1
      sA + wordOpRestStepsFast L env bop rest
  | a :: rest =>
      (wordStepsFast L env a + 1) + wordOpRestStepsFast L env bop rest
end

mutual
def expStepsFast (L : ProgLayout) (env : LocalEnv) (e : ExpHOL 64) : Nat :=
  if canCompileWordFast env 0 e then wordStepsFast L env e + 2
  else
    match e with
    | .const w => constStepsFast w + 2
    | .var .local x =>
        match env.lookup x with
        | some slot => 3 * shapeWords slot.shape
        | none => 0
    | .var .global g =>
        match L.globalIdx g with
        | some _ => 3
        | none => 0
    | .baseAddr => 2
    | .topAddr => constStepsFast (BitVec.ofNat 64 heapEnd) + 2
    | .bytesInWord => 3
    | .rstruct es => expListStepsFast L env es
    | .rfield idx inner =>
        match inner with
        | .var .local x =>
            match env.lookup x with
            | some slot =>
                match slot.shape with
                | .comb shs =>
                    match fieldWordOffset shs idx with
                    | some (_, fsh) => 3 * shapeWords fsh
                    | none => 0
                | _ => 0
            | none => 0
        | _ => 0
    | .load sh addr => expStepsFast L env addr + 2 + 3 * shapeWords sh
    | .loadByte addr => expStepsFast L env addr + 5
    | .op bop es =>
        match es with
        | [] =>
            match binopIdentity bop with
            | some _ => 3
            | none => 0
        | e0 :: rest => expStepsFast L env e0 + opRestStepsFast L env bop rest
    | .panop .mul [e1, e2] => expStepsFast L env e1 + expStepsFast L env e2 + 8
    | .panop _ _ => 0
    | .shift sh e1 e2 =>
        expStepsFast L env e1 + expStepsFast L env e2 + 6 + (match sh with | .ror => 5 | _ => 1)
    | .cmp cmp e1 e2 =>
        expStepsFast L env e1 + expStepsFast L env e2 + 8 +
          (match cmp with | .test | .notTest => 2 | _ => 1)
    | .nstruct _ _ => 0
    | .nfield _ _ => 0
    | .load32 _ => 0

def expListStepsFast (L : ProgLayout) (env : LocalEnv) : List (ExpHOL 64) → Nat
  | [] => 0
  | e :: rest => expStepsFast L env e + expListStepsFast L env rest

def opRestStepsFast (L : ProgLayout) (env : LocalEnv) (bop : Flapjack.BinOp) :
    List (ExpHOL 64) → Nat
  | [] => 0
  | e :: rest => expStepsFast L env e + 7 + opRestStepsFast L env bop rest
end

def condStepsFast (L : ProgLayout) (env : LocalEnv) (cond : ExpHOL 64) : Nat :=
  if canCompileWordFast env 0 cond then wordStepsFast L env cond
  else expStepsFast L env cond + 2

private theorem cmp_jump_steps (cmp : Cmp) (r1 r2 : Nat) :
    instSteps (.jumpCmp cmp r1 (.reg r2) (BitVec.ofNat 64 (cmpInstBytes cmp + 4))) =
      (match cmp with | .test | .notTest => 2 | _ => 1) := by
  have h8 : inSignedRange (-4092) 4095 (BitVec.ofNat 64 (4 + 4)) = true := by
    unfold inSignedRange; simp [BitVec.sle, BitVec.toInt_eq_toNat_cond]
  have h12 : inSignedRange (-4092) 4095 (BitVec.ofNat 64 (8 + 4)) = true := by
    unfold inSignedRange; simp [BitVec.sle, BitVec.toInt_eq_toNat_cond]
  cases cmp <;> (dsimp only [cmpInstBytes]; unfold instSteps riscvAst; dsimp only; (first | rw [if_pos h8] | rw [if_pos h12]); rfl)

private theorem cbv_progStepsLen_compileWord_aux (L : ProgLayout) (env : LocalEnv) :
    ∀ (n : Nat) (idx : Nat) (e : ExpHOL 64), sizeOf e ≤ n →
      progStepsLen (compileWord L env idx e) = wordStepsFast L env e := by
  intro n
  induction n with
  | zero => intro _ e he; cases e <;> simp at he
  | succ n ih =>
    have ihOp : ∀ (idx : Nat) (bop : Flapjack.BinOp) (es : List (ExpHOL 64)), sizeOf es ≤ n →
        progStepsLen (compileWordOpRest L env idx bop es) = wordOpRestStepsFast L env bop es := by
      intro idx bop es hes
      induction es with
      | nil => unfold compileWordOpRest wordOpRestStepsFast; rfl
      | cons a rest ihr =>
        unfold compileWordOpRest wordOpRestStepsFast
        dsimp only
        rw [cbv_progStepsLen_append, ihr (by simp at hes; omega)]
        congr 1
        cases a with
        | const w =>
          dsimp only
          by_cases hm : (bop == .and && w == 4294967295#64) = true
          · rw [if_pos hm, if_pos hm]
            simp only [cbv_progStepsLen_cons, cbv_progStepsLen_nil, cbv_instSteps_shift_imm, Nat.add_zero]
          · rw [if_neg hm, if_neg hm]
            by_cases hi : isBinopImmOk bop w = true
            · rw [if_pos hi, if_pos hi]
              simp only [cbv_progStepsLen_cons, cbv_progStepsLen_nil, cbv_instSteps_binop_imm, Nat.add_zero]
            · rw [if_neg hi, if_neg hi]
              simp only [cbv_progStepsLen_cons, cbv_progStepsLen_nil, instSteps_const_eq_fast,
                cbv_instSteps_binop_reg, Nat.add_zero]
        | _ =>
          dsimp only
          simp only [cbv_progStepsLen_append, cbv_progStepsLen_cons, cbv_progStepsLen_nil,
            cbv_instSteps_binop_reg, Nat.add_zero]
          rw [ih (idx + 1) _ (by simp at hes ⊢; omega)]
    intro idx e he
    cases e with
    | const w =>
      unfold compileWord wordStepsFast
      simp only [cbv_progStepsLen_cons, cbv_progStepsLen_nil, instSteps_const_eq_fast, Nat.add_zero]
    | var vk x =>
      cases vk with
      | «local» =>
        unfold compileWord wordStepsFast
        cases env.lookup x with
        | none => rfl
        | some slot => simp only [cbv_progStepsLen_cons, cbv_progStepsLen_nil, cbv_instSteps_mem, Nat.add_zero]
      | global =>
        unfold compileWord wordStepsFast
        cases L.globalIdx x with
        | none => rfl
        | some gi => simp only [cbv_progStepsLen_cons, cbv_progStepsLen_nil, cbv_instSteps_mem, Nat.add_zero]
    | baseAddr =>
      unfold compileWord wordStepsFast
      simp only [cbv_progStepsLen_cons, cbv_progStepsLen_nil, cbv_instSteps_binop_reg, Nat.add_zero]
    | topAddr =>
      unfold compileWord wordStepsFast
      simp only [cbv_progStepsLen_cons, cbv_progStepsLen_nil, instSteps_const_eq_fast, Nat.add_zero]
    | bytesInWord =>
      unfold compileWord wordStepsFast
      simp only [cbv_progStepsLen_cons, cbv_progStepsLen_nil, instSteps_const_eq_fast, constStepsFast, Nat.add_zero]
      rfl
    | rfield fidx inner =>
      unfold compileWord wordStepsFast
      cases inner with
      | var vk x =>
        cases vk with
        | «local» =>
          dsimp only
          cases env.lookup x with
          | none => rfl
          | some slot =>
            dsimp only
            cases slot.shape with
            | comb shs =>
              dsimp only
              cases fieldWordOffset shs fidx with
              | none => rfl
              | some pair => simp only [cbv_progStepsLen_cons, cbv_progStepsLen_nil, cbv_instSteps_mem, Nat.add_zero]
            | one | named _ => rfl
        | global => rfl
      | _ => rfl
    | load sh addr =>
      cases sh with
      | one =>
        unfold compileWord
        dsimp only
        have hadd1 : ∀ (b : ExpHOL 64) (c : BitVec 64), sizeOf b ≤ n →
            progStepsLen (compileWord L env idx (.op .add [b, .const c]) ++
              [.inst (.mem .load (scratchReg idx) (.addr (scratchReg idx) 0))]) =
              wordStepsFast L env b + (if isBinopImmOk .add c then 1 else constStepsFast c + 1) + 1 := by
          intro b c hb
          simp only [cbv_progStepsLen_append, cbv_progStepsLen_cons, cbv_progStepsLen_nil, cbv_instSteps_mem, Nat.add_zero]
          unfold compileWord; dsimp only
          rw [cbv_progStepsLen_append, ih idx b hb]
          unfold compileWordOpRest; dsimp only
          unfold compileWordOpRest
          have hm : (Flapjack.BinOp.add == .and && c == 4294967295#64) = false := rfl
          rw [if_neg (by rw [hm]; decide)]
          by_cases hi : isBinopImmOk .add c = true
          · rw [if_pos hi, if_pos hi]
            simp only [cbv_progStepsLen_append, cbv_progStepsLen_cons, cbv_progStepsLen_nil,
              cbv_instSteps_binop_imm, Nat.add_zero]
          · rw [if_neg hi, if_neg hi]
            simp only [cbv_progStepsLen_append, cbv_progStepsLen_cons, cbv_progStepsLen_nil,
              instSteps_const_eq_fast, cbv_instSteps_binop_reg, Nat.add_zero]
        have hadd2 : ∀ (b : ExpHOL 64) (c1 c2 : BitVec 64), sizeOf b ≤ n →
            progStepsLen (compileWord L env idx (.op .add [b, .const c1, .const c2]) ++
              [.inst (.mem .load (scratchReg idx) (.addr (scratchReg idx) 0))]) =
              wordStepsFast L env b +
                (if isBinopImmOk .add c1 then 1 else constStepsFast c1 + 1) +
                (if isBinopImmOk .add c2 then 1 else constStepsFast c2 + 1) + 1 := by
          intro b c1 c2 hb
          simp only [cbv_progStepsLen_append, cbv_progStepsLen_cons, cbv_progStepsLen_nil, cbv_instSteps_mem, Nat.add_zero]
          unfold compileWord; dsimp only
          rw [cbv_progStepsLen_append, ih idx b hb]
          unfold compileWordOpRest; dsimp only
          unfold compileWordOpRest; dsimp only
          unfold compileWordOpRest
          have hm1 : (Flapjack.BinOp.add == .and && c1 == 4294967295#64) = false := rfl
          have hm2 : (Flapjack.BinOp.add == .and && c2 == 4294967295#64) = false := rfl
          simp only [hm1, hm2, Bool.false_eq_true, ↓reduceIte]
          by_cases h1 : isBinopImmOk .add c1 = true <;> by_cases h2 : isBinopImmOk .add c2 = true <;>
            simp only [h1, h2, ↓reduceIte, Bool.false_eq_true, cbv_progStepsLen_append, cbv_progStepsLen_cons,
              cbv_progStepsLen_nil, instSteps_const_eq_fast, cbv_instSteps_binop_imm, cbv_instSteps_binop_reg, Nat.add_zero] <;> omega
        split
        · rename_i b c
          simp only [wordStepsFast]
          by_cases hc : isImm12 c = true
          · rw [if_pos hc, if_pos hc]
            simp only [cbv_progStepsLen_append, cbv_progStepsLen_cons, cbv_progStepsLen_nil, cbv_instSteps_mem, Nat.add_zero]
            rw [ih idx b (by simp at he; omega)]
          · rw [if_neg hc, if_neg hc]; exact hadd1 b c (by simp at he; omega)
        · rename_i b c1 c2
          simp only [wordStepsFast]
          by_cases hc : isImm12 (c1 + c2) = true
          · rw [if_pos hc, if_pos hc]
            simp only [cbv_progStepsLen_append, cbv_progStepsLen_cons, cbv_progStepsLen_nil, cbv_instSteps_mem, Nat.add_zero]
            rw [ih idx b (by simp at he; omega)]
          · rw [if_neg hc, if_neg hc]; exact hadd2 b c1 c2 (by simp at he; omega)
        · rename_i hne1 hne2
          have hfastEq : wordStepsFast L env (.load .one addr) = wordStepsFast L env addr + 1 := by
            cases addr with
            | op bop es =>
              cases bop with
              | add =>
                rcases es with _ | ⟨a, _ | ⟨b, _ | ⟨c, _ | _⟩⟩⟩ <;> try rfl
                · cases b <;> first | exact absurd rfl (hne1 _ _) | rfl
                · cases b <;> cases c <;> first | exact absurd rfl (hne2 _ _ _) | rfl
                · cases b <;> cases c <;> rfl
              | _ => rfl
            | _ => rfl
          rw [hfastEq]
          simp only [cbv_progStepsLen_append, cbv_progStepsLen_cons, cbv_progStepsLen_nil, cbv_instSteps_mem, Nat.add_zero]
          rw [ih idx addr (by simp at he; omega)]
      | comb _ | named _ => unfold compileWord wordStepsFast; rfl
    | loadByte addr =>
      unfold compileWord
      dsimp only
      have hadd1 : ∀ (b : ExpHOL 64) (c : BitVec 64), sizeOf b ≤ n →
          progStepsLen (compileWord L env idx (.op .add [b, .const c]) ++
            [.inst (.mem .load8 (scratchReg idx) (.addr (scratchReg idx) 0))]) =
            wordStepsFast L env b + (if isBinopImmOk .add c then 1 else constStepsFast c + 1) + 1 := by
        intro b c hb
        simp only [cbv_progStepsLen_append, cbv_progStepsLen_cons, cbv_progStepsLen_nil, cbv_instSteps_mem, Nat.add_zero]
        unfold compileWord; dsimp only
        rw [cbv_progStepsLen_append, ih idx b hb]
        unfold compileWordOpRest; dsimp only
        unfold compileWordOpRest
        have hm : (Flapjack.BinOp.add == .and && c == 4294967295#64) = false := rfl
        rw [if_neg (by rw [hm]; decide)]
        by_cases hi : isBinopImmOk .add c = true
        · rw [if_pos hi, if_pos hi]
          simp only [cbv_progStepsLen_append, cbv_progStepsLen_cons, cbv_progStepsLen_nil,
            cbv_instSteps_binop_imm, Nat.add_zero]
        · rw [if_neg hi, if_neg hi]
          simp only [cbv_progStepsLen_append, cbv_progStepsLen_cons, cbv_progStepsLen_nil,
            instSteps_const_eq_fast, cbv_instSteps_binop_reg, Nat.add_zero]
      have hadd2 : ∀ (b : ExpHOL 64) (c1 c2 : BitVec 64), sizeOf b ≤ n →
          progStepsLen (compileWord L env idx (.op .add [b, .const c1, .const c2]) ++
            [.inst (.mem .load8 (scratchReg idx) (.addr (scratchReg idx) 0))]) =
            wordStepsFast L env b +
              (if isBinopImmOk .add c1 then 1 else constStepsFast c1 + 1) +
              (if isBinopImmOk .add c2 then 1 else constStepsFast c2 + 1) + 1 := by
        intro b c1 c2 hb
        simp only [cbv_progStepsLen_append, cbv_progStepsLen_cons, cbv_progStepsLen_nil, cbv_instSteps_mem, Nat.add_zero]
        unfold compileWord; dsimp only
        rw [cbv_progStepsLen_append, ih idx b hb]
        unfold compileWordOpRest; dsimp only
        unfold compileWordOpRest; dsimp only
        unfold compileWordOpRest
        have hm1 : (Flapjack.BinOp.add == .and && c1 == 4294967295#64) = false := rfl
        have hm2 : (Flapjack.BinOp.add == .and && c2 == 4294967295#64) = false := rfl
        simp only [hm1, hm2, Bool.false_eq_true, ↓reduceIte]
        by_cases h1 : isBinopImmOk .add c1 = true <;> by_cases h2 : isBinopImmOk .add c2 = true <;>
          simp only [h1, h2, ↓reduceIte, Bool.false_eq_true, cbv_progStepsLen_append, cbv_progStepsLen_cons,
            cbv_progStepsLen_nil, instSteps_const_eq_fast, cbv_instSteps_binop_imm, cbv_instSteps_binop_reg, Nat.add_zero] <;> omega
      split
      · rename_i b c
        simp only [wordStepsFast]
        by_cases hc : isImm12 c = true
        · rw [if_pos hc, if_pos hc]
          simp only [cbv_progStepsLen_append, cbv_progStepsLen_cons, cbv_progStepsLen_nil, cbv_instSteps_mem, Nat.add_zero]
          rw [ih idx b (by simp at he; omega)]
        · rw [if_neg hc, if_neg hc]; exact hadd1 b c (by simp at he; omega)
      · rename_i b c1 c2
        simp only [wordStepsFast]
        by_cases hc : isImm12 (c1 + c2) = true
        · rw [if_pos hc, if_pos hc]
          simp only [cbv_progStepsLen_append, cbv_progStepsLen_cons, cbv_progStepsLen_nil, cbv_instSteps_mem, Nat.add_zero]
          rw [ih idx b (by simp at he; omega)]
        · rw [if_neg hc, if_neg hc]; exact hadd2 b c1 c2 (by simp at he; omega)
      · rename_i hne1 hne2
        have hfastEq : wordStepsFast L env (.loadByte addr) = wordStepsFast L env addr + 1 := by
          cases addr with
          | op bop es =>
            cases bop with
            | add =>
              rcases es with _ | ⟨a, _ | ⟨b, _ | ⟨c, _ | _⟩⟩⟩ <;> try rfl
              · cases b <;> first | exact absurd rfl (hne1 _ _) | rfl
              · cases b <;> cases c <;> first | exact absurd rfl (hne2 _ _ _) | rfl
              · cases b <;> cases c <;> rfl
            | _ => rfl
          | _ => rfl
        rw [hfastEq]
        simp only [cbv_progStepsLen_append, cbv_progStepsLen_cons, cbv_progStepsLen_nil, cbv_instSteps_mem, Nat.add_zero]
        rw [ih idx addr (by simp at he; omega)]
    | op bop es =>
      unfold compileWord wordStepsFast
      cases es with
      | nil =>
        cases bop <;> simp only [binopIdentity, cbv_progStepsLen_cons, cbv_progStepsLen_nil,
          instSteps_const_eq_fast, constStepsFast, Nat.add_zero] <;> rfl
      | cons e0 rest =>
        simp only [cbv_progStepsLen_append]
        rw [ih idx e0 (by simp at he; omega), ihOp idx bop rest (by simp at he; omega)]
    | panop op args =>
      unfold compileWord wordStepsFast
      cases op with
      | mul =>
        match args with
        | [e1, e2] =>
          simp only [cbv_progStepsLen_append, cbv_progStepsLen_cons, cbv_progStepsLen_nil,
            cbv_instSteps_longMul, Nat.add_zero]
          rw [ih idx e1 (by simp at he; omega), ih (idx + 1) e2 (by simp at he; omega)]
        | [] | [_] | _ :: _ :: _ :: _ => rfl
    | shift sh e1 e2 =>
      unfold compileWord
      dsimp only
      cases e2 with
      | const k =>
        dsimp only
        conv => rhs; unfold wordStepsFast
        split_ifs
        · exact ih idx e1 (by simp at he; omega)
        · simp only [cbv_progStepsLen_append, cbv_progStepsLen_cons, cbv_progStepsLen_nil,
            cbv_instSteps_shift_imm, Nat.add_zero]
          rw [ih idx e1 (by simp at he; omega)]
        · simp only [cbv_progStepsLen_append, cbv_progStepsLen_cons, cbv_progStepsLen_nil,
            cbv_instSteps_shift_reg, Nat.add_zero]
          rw [ih idx e1 (by simp at he; omega), ih (idx + 1) (.const k) (by simp at he ⊢; omega)]
          rfl
      | _ =>
        dsimp only
        conv => rhs; unfold wordStepsFast
        simp only [cbv_progStepsLen_append, cbv_progStepsLen_cons, cbv_progStepsLen_nil,
          cbv_instSteps_shift_reg, Nat.add_zero]
        rw [ih idx e1 (by simp at he; omega), ih (idx + 1) _ (by simp at he ⊢; omega)]
    | cmp cmp e1 e2 =>
      unfold compileWord wordStepsFast
      dsimp only
      simp only [cbv_progStepsLen_append, cbv_progStepsLen_cons, cbv_progStepsLen_nil,
        cmp_jump_steps, Nat.add_zero]
      have h1 : instSteps (.inst (.const (scratchReg idx) 1)) = 1 := by rw [instSteps_const_eq_fast]; rfl
      have h0 : instSteps (.inst (.const (scratchReg idx) 0)) = 1 := by rw [instSteps_const_eq_fast]; rfl
      rw [h1, h0, ih (idx + 1) e1 (by simp at he; omega), ih (idx + 2) e2 (by simp at he; omega)]
      omega
    | rstruct _ | nstruct _ _ | nfield _ _ | load32 _ => unfold compileWord wordStepsFast; rfl

@[cbv_eval] theorem cbv_progStepsLen_compileWord (L : ProgLayout) (env : LocalEnv) (idx : Nat) (e : ExpHOL 64) :
    progStepsLen (compileWord L env idx e) = wordStepsFast L env e :=
  cbv_progStepsLen_compileWord_aux L env (sizeOf e) idx e (Nat.le_refl _)

/-! Per-constructor `@[cbv_eval]` rules so `cbv` NEVER unfolds `wordStepsFast.match_1`! -/
@[cbv_eval] theorem cbv_wsf_const (L : ProgLayout) (env : LocalEnv) (w : BitVec 64) :
    wordStepsFast L env (.const w) = constStepsFast w := rfl
@[cbv_eval] theorem cbv_wsf_var_local (L : ProgLayout) (env : LocalEnv) (x : MlS) :
    wordStepsFast L env (.var .local x) = (match env.lookup x with | some _ => 1 | none => 0) := rfl
@[cbv_eval] theorem cbv_wsf_var_global (L : ProgLayout) (env : LocalEnv) (g : MlS) :
    wordStepsFast L env (.var .global g) = (match L.globalIdx g with | some _ => 1 | none => 0) := rfl
@[cbv_eval] theorem cbv_wsf_baseAddr (L : ProgLayout) (env : LocalEnv) :
    wordStepsFast L env .baseAddr = 1 := rfl
@[cbv_eval] theorem cbv_wsf_topAddr (L : ProgLayout) (env : LocalEnv) :
    wordStepsFast L env .topAddr = constStepsFast (BitVec.ofNat 64 heapEnd) := rfl
@[cbv_eval] theorem cbv_wsf_bytesInWord (L : ProgLayout) (env : LocalEnv) :
    wordStepsFast L env .bytesInWord = 1 := rfl
@[cbv_eval] theorem cbv_wsf_rfield_var_local (L : ProgLayout) (env : LocalEnv) (fidx : Nat) (x : MlS) :
    wordStepsFast L env (.rfield fidx (.var .local x)) =
      (match env.lookup x with
       | some slot =>
           match slot.shape with
           | .comb shs =>
               match fieldWordOffset shs fidx with
               | some _ => 1
               | none => 0
           | _ => 0
       | none => 0) := rfl
@[cbv_eval] theorem cbv_wsf_op_nil (L : ProgLayout) (env : LocalEnv) (bop : Flapjack.BinOp) :
    wordStepsFast L env (.op bop []) = (match binopIdentity bop with | some _ => 1 | none => 0) := rfl
@[cbv_eval] theorem cbv_wsf_op_cons (L : ProgLayout) (env : LocalEnv) (bop : Flapjack.BinOp)
    (e0 : ExpHOL 64) (rest : List (ExpHOL 64)) :
    wordStepsFast L env (.op bop (e0 :: rest)) =
      wordStepsFast L env e0 + wordOpRestStepsFast L env bop rest := rfl
@[cbv_eval] theorem cbv_wsf_panop_mul2 (L : ProgLayout) (env : LocalEnv) (e1 e2 : ExpHOL 64) :
    wordStepsFast L env (.panop .mul [e1, e2]) =
      wordStepsFast L env e1 + wordStepsFast L env e2 + 2 := rfl
@[cbv_eval] theorem cbv_wsf_shift_const (L : ProgLayout) (env : LocalEnv) (sh : Flapjack.Shift)
    (e1 : ExpHOL 64) (k : BitVec 64) :
    wordStepsFast L env (.shift sh e1 (.const k)) =
      (if k.toNat == 0 then wordStepsFast L env e1
       else if k.toNat < 64 then wordStepsFast L env e1 + (match sh with | .ror => 3 | _ => 1)
       else wordStepsFast L env e1 + constStepsFast k + (match sh with | .ror => 5 | _ => 1)) := rfl
@[cbv_eval] theorem cbv_wsf_cmp (L : ProgLayout) (env : LocalEnv) (cmp : Cmp) (e1 e2 : ExpHOL 64) :
    wordStepsFast L env (.cmp cmp e1 e2) =
      wordStepsFast L env e1 + wordStepsFast L env e2 + 2 +
        (match cmp with | .test | .notTest => 2 | _ => 1) := rfl
@[cbv_eval] theorem cbv_worsf_nil (L : ProgLayout) (env : LocalEnv) (bop : Flapjack.BinOp) :
    wordOpRestStepsFast L env bop [] = 0 := rfl
@[cbv_eval] theorem cbv_worsf_const (L : ProgLayout) (env : LocalEnv) (bop : Flapjack.BinOp)
    (w : BitVec 64) (rest : List (ExpHOL 64)) :
    wordOpRestStepsFast L env bop (.const w :: rest) =
      (if bop == .and && w == 4294967295#64 then 2
       else if isBinopImmOk bop w then 1
       else constStepsFast w + 1) + wordOpRestStepsFast L env bop rest := rfl
@[cbv_eval] theorem cbv_worsf_var (L : ProgLayout) (env : LocalEnv) (bop : Flapjack.BinOp)
    (vk : VarKind) (x : MlS) (rest : List (ExpHOL 64)) :
    wordOpRestStepsFast L env bop (.var vk x :: rest) =
      (wordStepsFast L env (.var vk x) + 1) + wordOpRestStepsFast L env bop rest := rfl
@[cbv_eval] theorem cbv_worsf_op (L : ProgLayout) (env : LocalEnv) (bop b2 : Flapjack.BinOp)
    (es rest : List (ExpHOL 64)) :
    wordOpRestStepsFast L env bop (.op b2 es :: rest) =
      (wordStepsFast L env (.op b2 es) + 1) + wordOpRestStepsFast L env bop rest := rfl
@[cbv_eval] theorem cbv_worsf_shift (L : ProgLayout) (env : LocalEnv) (bop : Flapjack.BinOp)
    (sh : Flapjack.Shift) (e1 e2 : ExpHOL 64) (rest : List (ExpHOL 64)) :
    wordOpRestStepsFast L env bop (.shift sh e1 e2 :: rest) =
      (wordStepsFast L env (.shift sh e1 e2) + 1) + wordOpRestStepsFast L env bop rest := rfl
@[cbv_eval] theorem cbv_worsf_panop (L : ProgLayout) (env : LocalEnv) (bop : Flapjack.BinOp)
    (po : PanOp) (args rest : List (ExpHOL 64)) :
    wordOpRestStepsFast L env bop (.panop po args :: rest) =
      (wordStepsFast L env (.panop po args) + 1) + wordOpRestStepsFast L env bop rest := rfl
@[cbv_eval] theorem cbv_worsf_rfield (L : ProgLayout) (env : LocalEnv) (bop : Flapjack.BinOp)
    (fi : Nat) (e : ExpHOL 64) (rest : List (ExpHOL 64)) :
    wordOpRestStepsFast L env bop (.rfield fi e :: rest) =
      (wordStepsFast L env (.rfield fi e) + 1) + wordOpRestStepsFast L env bop rest := rfl
@[cbv_eval] theorem cbv_worsf_load (L : ProgLayout) (env : LocalEnv) (bop : Flapjack.BinOp)
    (sh : ShapeHOL) (a : ExpHOL 64) (rest : List (ExpHOL 64)) :
    wordOpRestStepsFast L env bop (.load sh a :: rest) =
      (wordStepsFast L env (.load sh a) + 1) + wordOpRestStepsFast L env bop rest := rfl
@[cbv_eval] theorem cbv_worsf_loadByte (L : ProgLayout) (env : LocalEnv) (bop : Flapjack.BinOp)
    (a : ExpHOL 64) (rest : List (ExpHOL 64)) :
    wordOpRestStepsFast L env bop (.loadByte a :: rest) =
      (wordStepsFast L env (.loadByte a) + 1) + wordOpRestStepsFast L env bop rest := rfl
@[cbv_eval] theorem cbv_worsf_cmp (L : ProgLayout) (env : LocalEnv) (bop : Flapjack.BinOp)
    (c : Cmp) (e1 e2 : ExpHOL 64) (rest : List (ExpHOL 64)) :
    wordOpRestStepsFast L env bop (.cmp c e1 e2 :: rest) =
      (wordStepsFast L env (.cmp c e1 e2) + 1) + wordOpRestStepsFast L env bop rest := rfl

private theorem cbv_progStepsLen_compileExp_aux (L : ProgLayout) (env : LocalEnv) :
    ∀ (n : Nat) (e : ExpHOL 64), sizeOf e ≤ n →
      progStepsLen (compileExp L env e) = expStepsFast L env e := by
  intro n
  induction n with
  | zero => intro e he; cases e <;> simp at he
  | succ n ih =>
    have ihList : ∀ (es : List (ExpHOL 64)), sizeOf es ≤ n →
        progStepsLen (compileExpList L env es) = expListStepsFast L env es := by
      intro es hes
      induction es with
      | nil => unfold compileExpList expListStepsFast; rfl
      | cons a rest ihr =>
        unfold compileExpList expListStepsFast
        simp only [cbv_progStepsLen_append]
        rw [ih a (by simp at hes; omega), ihr (by simp at hes; omega)]
    have ihOp : ∀ (bop : Flapjack.BinOp) (es : List (ExpHOL 64)), sizeOf es ≤ n →
        progStepsLen (compileOpRest L env bop es) = opRestStepsFast L env bop es := by
      intro bop es hes
      induction es with
      | nil => unfold compileOpRest opRestStepsFast; rfl
      | cons a rest ihr =>
        unfold compileOpRest opRestStepsFast
        simp only [cbv_progStepsLen_append, cbv_progStepsLen_cons,
          cbv_progStepsLen_nil, cbv_progStepsLen_emitPop, cbv_progStepsLen_emitPush,
          cbv_instSteps_binop_reg, Nat.add_zero]
        rw [ih a (by simp at hes; omega), ihr (by simp at hes; omega)]
    intro e he
    unfold compileExp expStepsFast
    rw [cbv_canCompileWord]
    by_cases hcan : canCompileWordFast env 0 e = true
    · rw [if_pos hcan, if_pos hcan, cbv_progStepsLen_append, cbv_progStepsLen_emitPush,
        cbv_progStepsLen_compileWord]
    · rw [if_neg hcan, if_neg hcan]
      cases e with
      | const w =>
        dsimp only; unfold compileExpStack
        simp only [cbv_progStepsLen_append, cbv_progStepsLen_cons,
          cbv_progStepsLen_nil, cbv_progStepsLen_emitPush, instSteps_const_eq_fast, Nat.add_zero]
      | var vk x =>
        cases vk with
        | «local» =>
          dsimp only; unfold compileExpStack
          cases env.lookup x with
          | none => rfl
          | some slot => exact cbv_progStepsLen_emitPushWordsFrom _ _ _ _
        | global =>
          dsimp only; unfold compileExpStack
          cases L.globalIdx x with
          | none => rfl
          | some idx =>
            simp only [cbv_progStepsLen_append, cbv_progStepsLen_cons, cbv_progStepsLen_nil,
              cbv_progStepsLen_emitPush, cbv_instSteps_mem, Nat.add_zero]
      | baseAddr => dsimp only; unfold compileExpStack; rfl
      | topAddr =>
        dsimp only; unfold compileExpStack
        simp only [cbv_progStepsLen_append, cbv_progStepsLen_cons,
          cbv_progStepsLen_nil, cbv_progStepsLen_emitPush, instSteps_const_eq_fast, Nat.add_zero]
      | bytesInWord =>
        dsimp only; unfold compileExpStack
        simp only [cbv_progStepsLen_append, cbv_progStepsLen_cons,
          cbv_progStepsLen_nil, cbv_progStepsLen_emitPush, instSteps_const_eq_fast, constStepsFast,
          Nat.add_zero]
        rfl
      | rstruct es =>
        dsimp only; unfold compileExpStack
        exact ihList es (by simp at he; omega)
      | rfield idx inner =>
        dsimp only; unfold compileExpStack
        cases inner with
        | var vk x =>
          cases vk with
          | «local» =>
            dsimp only
            cases env.lookup x with
            | none => rfl
            | some slot =>
              dsimp only
              cases slot.shape with
              | comb shs =>
                dsimp only
                cases fieldWordOffset shs idx with
                | none => rfl
                | some pair => exact cbv_progStepsLen_emitPushWordsFrom _ _ _ _
              | one | named _ => rfl
          | global => rfl
        | _ => rfl
      | load sh addr =>
        dsimp only; unfold compileExpStack
        simp only [cbv_progStepsLen_append, cbv_progStepsLen_emitPop,
          cbv_progStepsLen_emitPushWordsFrom]
        rw [ih addr (by simp at he; omega)]
      | loadByte addr =>
        dsimp only; unfold compileExpStack
        simp only [cbv_progStepsLen_append, cbv_progStepsLen_cons,
          cbv_progStepsLen_nil, cbv_progStepsLen_emitPop, cbv_progStepsLen_emitPush,
          cbv_instSteps_mem, Nat.add_zero]
        rw [ih addr (by simp at he; omega)]
      | op bop es =>
        dsimp only; unfold compileExpStack
        cases es with
        | nil =>
          cases bop <;> simp only [binopIdentity, cbv_progStepsLen_append, cbv_progStepsLen_cons,
            cbv_progStepsLen_nil, cbv_progStepsLen_emitPush, instSteps_const_eq_fast, constStepsFast,
            Nat.add_zero] <;> rfl
        | cons e0 rest =>
          simp only [cbv_progStepsLen_append]
          rw [ih e0 (by simp at he; omega), ihOp bop rest (by simp at he; omega)]
      | panop op args =>
        unfold compileExpStack
        cases op with
        | mul =>
          match args with
          | [e1, e2] =>
            simp only [cbv_progStepsLen_append, cbv_progStepsLen_cons,
              cbv_progStepsLen_nil, cbv_progStepsLen_emitPop, cbv_progStepsLen_emitPush,
              cbv_instSteps_longMul, Nat.add_zero]
            rw [ih e1 (by simp at he; omega), ih e2 (by simp at he; omega)]
          | [] | [_] | _ :: _ :: _ :: _ => rfl
      | shift sh e1 e2 =>
        dsimp only; unfold compileExpStack
        simp only [cbv_progStepsLen_append, cbv_progStepsLen_cons,
          cbv_progStepsLen_nil, cbv_progStepsLen_emitPop, cbv_progStepsLen_emitPush,
          cbv_instSteps_shift_reg, Nat.add_zero]
        rw [ih e1 (by simp at he; omega), ih e2 (by simp at he; omega)]; omega
      | cmp cmp e1 e2 =>
        dsimp only; unfold compileExpStack
        simp only [cbv_progStepsLen_append, cbv_progStepsLen_cons,
          cbv_progStepsLen_nil, cbv_progStepsLen_emitPop, cbv_progStepsLen_emitPush,
          cmp_jump_steps, Nat.add_zero]
        have h1 : instSteps (.inst (.const R_T2 1)) = 1 := by rw [instSteps_const_eq_fast]; rfl
        have h0 : instSteps (.inst (.const R_T2 0)) = 1 := by rw [instSteps_const_eq_fast]; rfl
        rw [h1, h0, ih e1 (by simp at he; omega), ih e2 (by simp at he; omega)]; omega
      | nstruct _ _ | nfield _ _ | load32 _ => dsimp only; unfold compileExpStack; rfl

@[cbv_eval] theorem cbv_progStepsLen_compileExp (L : ProgLayout) (env : LocalEnv) (e : ExpHOL 64) :
    progStepsLen (compileExp L env e) = expStepsFast L env e :=
  cbv_progStepsLen_compileExp_aux L env (sizeOf e) e (Nat.le_refl _)

@[cbv_eval] theorem cbv_progStepsLen_compileCond (L : ProgLayout) (env : LocalEnv) (cond : ExpHOL 64) :
    progStepsLen (compileCond L env cond) = condStepsFast L env cond := by
  unfold compileCond condStepsFast
  rw [cbv_canCompileWord]
  split_ifs
  · exact cbv_progStepsLen_compileWord L env 0 cond
  · rw [cbv_progStepsLen_append, cbv_progStepsLen_compileExp, cbv_progStepsLen_emitPop]

@[cbv_eval] theorem cbv_progStepsLen_compileExpList (L : ProgLayout) (env : LocalEnv) (es : List (ExpHOL 64)) :
    progStepsLen (compileExpList L env es) = expListStepsFast L env es := by
  induction es with
  | nil => unfold compileExpList expListStepsFast; rfl
  | cons e rest ih =>
    unfold compileExpList expListStepsFast
    simp only [cbv_progStepsLen_append, cbv_progStepsLen_compileExp, ih]

@[cbv_eval] theorem cbv_progStepsLen_compileOpRest (L : ProgLayout) (env : LocalEnv) (bop : Flapjack.BinOp)
    (es : List (ExpHOL 64)) :
    progStepsLen (compileOpRest L env bop es) = opRestStepsFast L env bop es := by
  induction es with
  | nil => unfold compileOpRest opRestStepsFast; rfl
  | cons e rest ih =>
    unfold compileOpRest opRestStepsFast
    simp only [cbv_progStepsLen_append, cbv_progStepsLen_cons,
      cbv_progStepsLen_nil, cbv_progStepsLen_emitPop, cbv_progStepsLen_emitPush,
      cbv_instSteps_binop_reg, cbv_progStepsLen_compileExp, ih, Nat.add_zero]

/-! ## Fast `constCopyLoopSteps`, `constStoreChainSteps`, `constStoreChainBytes` -/

def constCopyLoopStepsFast (n : Nat) : Nat :=
  2 * n + 2 * ((n - 1) / 255)

private theorem constCopyLoopSteps_eq_fast_aux : ∀ (bound n : Nat), n ≤ bound →
    constCopyLoopSteps n = constCopyLoopStepsFast n := by
  intro bound
  induction bound using Nat.strong_induction_on with
  | h bound ih =>
    intro n hn
    unfold constCopyLoopSteps constCopyLoopStepsFast
    split_ifs with hle
    · have hdiv : (n - 1) / 255 = 0 := Nat.div_eq_of_lt (by omega)
      rw [hdiv]; omega
    · rw [ih (n - 255) (by omega) (n - 255) (Nat.le_refl _)]
      unfold constCopyLoopStepsFast
      have hdiv : (n - 1) / 255 = 1 + (n - 255 - 1) / 255 := by
        have h1 : n - 1 = (n - 255 - 1) + 255 := by omega
        rw [h1, Nat.add_div_right _ (by decide)]; omega
      omega

@[cbv_eval] theorem cbv_constCopyLoopSteps (n : Nat) :
    constCopyLoopSteps n = constCopyLoopStepsFast n :=
  constCopyLoopSteps_eq_fast_aux n n (Nat.le_refl n)

def constStoreChainStepsFast (poolOff n : Nat) : Nat :=
  1 + constStepsFast (BitVec.ofNat 64 (constPoolPc + poolOff)) + constCopyLoopStepsFast n

def constStoreChainBytesFast (poolOff n : Nat) : Nat :=
  4 * constStoreChainStepsFast poolOff n

@[cbv_eval] theorem cbv_constStoreChainSteps (poolOff n : Nat) :
    constStoreChainSteps poolOff n = constStoreChainStepsFast poolOff n := by
  unfold constStoreChainSteps constStoreChainStepsFast
  rw [instSteps_const_eq_fast, cbv_constCopyLoopSteps]

@[cbv_eval] theorem cbv_constStoreChainBytes (poolOff n : Nat) :
    constStoreChainBytes poolOff n = constStoreChainBytesFast poolOff n := by
  unfold constStoreChainBytes constStoreChainBytesFast
  rw [cbv_constStoreChainSteps]

/-! ## Fast structural `extractStmtConstChains` (avoids `WellFounded.fix` in CBV!) -/

def matchGlobalConstStore? : ProgHOL 64 → Option (MlS × BitVec 64 × BitVec 64)
  | .store (.op .add [.var .global g, .const cOff]) (.const w) => some (g, cOff, w)
  | _ => none

mutual
def extractStmtConstChainsSkip : Nat → ProgHOL 64 → List (MlS × List (BitVec 64))
  | 0, .seq _ p2 => extractStmtConstChainsFast p2
  | k + 1, .seq _ p2 => extractStmtConstChainsSkip k p2
  | _, _ => []

def extractStmtConstChainsFast : ProgHOL 64 → List (MlS × List (BitVec 64))
  | .seq p1 p2 =>
      match matchGlobalConstStore? p1 with
      | some (g, cOff, w) =>
          if cOff == 0#64 then
            let res := peelConstStores g 8 p2
            if 64 ≤ 1 + res.1.length then
              (g, w :: res.1) ::
                match res.1.length with
                | 0 => extractStmtConstChainsFast p2
                | k + 1 => extractStmtConstChainsSkip k p2
            else extractStmtConstChainsFast p2
          else extractStmtConstChainsFast p2
      | none => extractStmtConstChainsFast p1 ++ extractStmtConstChainsFast p2
  | .dec _ _ _ b => extractStmtConstChainsFast b
  | .while _ b => extractStmtConstChainsFast b
  | .ite _ p1 p2 => extractStmtConstChainsFast p1 ++ extractStmtConstChainsFast p2
  | .call (some (_, some (_, _, hbody))) _ _ => extractStmtConstChainsFast hbody
  | .decCall _ _ _ _ cont => extractStmtConstChainsFast cont
  | _ => []
end

private theorem extractStmtConstChainsSkip_peel (g : MlS) (off : Nat) (p : ProgHOL 64) :
    (match (peelConstStores g off p).1.length with
     | 0 => extractStmtConstChainsFast p
     | k + 1 => extractStmtConstChainsSkip k p) =
    extractStmtConstChainsFast (peelConstStores g off p).2 := by
  generalize hpeel : peelConstStores g off p = res
  unfold peelConstStores at hpeel
  split at hpeel
  · rename_i g' cOff w rest
    split_ifs at hpeel
    · have ih := extractStmtConstChainsSkip_peel g (off + 8) rest
      subst hpeel
      simp only [List.length_cons]
      cases hlen : (peelConstStores g (off + 8) rest).1.length with
      | zero => rw [hlen] at ih; exact ih
      | succ k => rw [hlen] at ih; exact ih
    · subst hpeel; rfl
  · subst hpeel; rfl

private theorem cbv_extractStmtConstChains_aux :
    ∀ (n : Nat) (p : ProgHOL 64), sizeOf p ≤ n →
      extractStmtConstChains p = extractStmtConstChainsFast p := by
  intro n
  induction n with
  | zero => intro p hp; cases p <;> simp at hp
  | succ n ih =>
    intro p hp
    conv_lhs => unfold extractStmtConstChains
    split
    · rename_i g cOff w rest
      conv_rhs => unfold extractStmtConstChainsFast
      simp only [matchGlobalConstStore?]
      split_ifs with h0 hlen
      · have hsz := peelConstStores_sizeOf_le g 8 rest
        rw [extractStmtConstChainsSkip_peel g 8 rest, ih _ (by simp at hp; omega)]
      · rw [ih rest (by simp at hp; omega)]
      · rw [ih rest (by simp at hp; omega)]
    · rename_i p1 p2 hne
      conv_rhs => unfold extractStmtConstChainsFast
      have hnm : matchGlobalConstStore? p1 = none := by
        unfold matchGlobalConstStore?
        split
        · rename_i g cOff w; exact absurd rfl (hne g cOff w)
        · rfl
      rw [hnm, ih p1 (by simp at hp; omega), ih p2 (by simp at hp; omega)]
    · rename_i x sh e b; exact ih b (by simp at hp; omega)
    · rename_i c b; exact ih b (by simp at hp; omega)
    · rename_i c p1 p2
      conv_rhs => unfold extractStmtConstChainsFast
      rw [ih p1 (by simp at hp; omega), ih p2 (by simp at hp; omega)]
    · rename_i f1 f2 f3 hbody nm args; exact ih hbody (by simp at hp; omega)
    · rename_i x sh f args cont; exact ih cont (by simp at hp; omega)
    · rename_i h1 h2 h3 h4 h5 h6 h7
      cases p with
      | seq _ _ => exact absurd rfl (h2 _ _)
      | dec _ _ _ _ => exact absurd rfl (h3 _ _ _ _)
      | «while» _ _ => exact absurd rfl (h4 _ _)
      | ite _ _ _ => exact absurd rfl (h5 _ _ _)
      | decCall _ _ _ _ _ => exact absurd rfl (h7 _ _ _ _ _)
      | call info _ _ =>
        cases info with
        | none => rfl
        | some pr =>
          rcases pr with ⟨a, b⟩
          cases b with
          | none => rfl
          | some h => rcases h with ⟨_, _, _⟩; exact absurd rfl (h6 _ _ _ _ _ _)
      | _ => rfl

@[cbv_eval] theorem cbv_extractStmtConstChains (p : ProgHOL 64) :
    extractStmtConstChains p = extractStmtConstChainsFast p :=
  cbv_extractStmtConstChains_aux (sizeOf p) p (Nat.le_refl _)

def matchConstStoreChainFast (L : ProgLayout) (p1 p2 : ProgHOL 64) :
    Option (Nat × Nat × List (BitVec 64) × ProgHOL 64) :=
  match matchGlobalConstStore? p1 with
  | none => none
  | some (g, cOff, w) =>
      if cOff == 0#64 then
        let (ws, tail) := peelConstStores g 8 p2
        if 64 ≤ 1 + ws.length then
          match L.globalIdx g, L.lookupConstChain g (w :: ws) with
          | some gi, some poolOff => some (gi, poolOff, w :: ws, tail)
          | _, _ => none
        else none
      else none

@[cbv_eval] theorem cbv_matchConstStoreChain_seq (L : ProgLayout) (p1 p2 : ProgHOL 64) :
    matchConstStoreChain L (.seq p1 p2) = matchConstStoreChainFast L p1 p2 := by
  unfold matchConstStoreChain matchConstStoreChainFast
  split
  · rename_i g cOff w rest heq
    injection heq with h1 h2
    subst h1 h2
    rfl
  · rename_i p hne
    have hnm : matchGlobalConstStore? p1 = none := by
      unfold matchGlobalConstStore?
      split
      · rename_i g cOff w; exact absurd rfl (hne g cOff w p2)
      · rfl
    rw [hnm]

/-! `cbv_canFastLeaf` is defined below alongside `fastStmtOkF`. -/

@[cbv_eval] theorem cbv_fnBodyBytes (L : ProgLayout) (params : List (MlS × ShapeHOL)) (body : ProgHOL 64) :
    fnBodyBytes L params body =
      match canFastLeaf params body with
      | true => fastBodyBytes params body
      | false => stmtBytes L (initParamEnv params) 0 body := by
  unfold fnBodyBytes; cases canFastLeaf params body <;> rfl

@[cbv_eval] theorem cbv_fnBodySteps (L : ProgLayout) (params : List (MlS × ShapeHOL)) (body : ProgHOL 64) :
    fnBodySteps L params body =
      match canFastLeaf params body with
      | true => fastBodySteps params body
      | false => stmtStraightSteps L (initParamEnv params) 0 body := by
  unfold fnBodySteps; cases canFastLeaf params body <;> rfl

/-! ## Fast statement bytes / steps (bypassing `compileExp` list construction in CBV!) -/

theorem progBytesLen_emitPopToRetRegs (n : Nat) :
    progBytesLen (emitPopToRetRegs n) = 8 * n := by
  induction n with
  | zero => rfl
  | succ k ih =>
    simp only [emitPopToRetRegs, cbv_progBytesLen, cbv_progStepsLen_append, cbv_progStepsLen_emitPop] at ih ⊢
    omega

theorem progBytesLen_emitAddSp_nat (n : Nat) :
    progBytesLen (emitAddSp (8 * (n : Int))) = if n == 0 then 0 else 4 := by
  rw [cbv_progBytesLen, cbv_progStepsLen_emitAddSp]
  cases n <;> rfl

mutual
def stmtBytesFastSkip (L : ProgLayout) (env : LocalEnv) (nextSlot : Nat) : Nat → ProgHOL 64 → Nat
  | 0, .seq _ p2 => stmtBytesFast L env nextSlot p2
  | k + 1, .seq _ p2 => stmtBytesFastSkip L env nextSlot k p2
  | _, _ => 0

def stmtBytesFast (L : ProgLayout) (env : LocalEnv) (nextSlot : Nat) : ProgHOL 64 → Nat
  | .skip => 0
  | .seq p1 p2 =>
      match matchConstStoreChain L (.seq p1 p2) with
      | some (_, poolOff, ws, _) =>
          constStoreChainBytesFast poolOff ws.length +
          match ws.length - 1 with
          | 0 => stmtBytesFast L env nextSlot p2
          | k + 1 => stmtBytesFastSkip L env nextSlot k p2
      | none => stmtBytesFast L env nextSlot p1 + stmtBytesFast L env nextSlot p2
  | .dec x sh e body =>
      let w := shapeWords sh
      let slotOff : Int := -8 * ((nextSlot + 1 : Nat) : Int)
      let env' : LocalEnv := { name := x, shape := sh, fpOffset := slotOff } :: env
      let initBytes :=
        if isOneShape sh && canCompileWordFast env 0 e then
          4 * wordStepsFast L env e + 4
        else
          4 * expStepsFast L env e + 12 * w
      initBytes + stmtBytesFast L env' (nextSlot + w) body
  | .assign .local x e =>
      match env.lookup x with
      | some slot =>
          if isOneShape slot.shape && canCompileWordFast env 0 e then
            4 * wordStepsFast L env e + 4
          else
            4 * expStepsFast L env e + 12 * shapeWords slot.shape
      | none => 0
  | .assign .global g e =>
      match L.globalIdx g with
      | some _ =>
          if canCompileWordFast env 0 e then
            4 * wordStepsFast L env e + 4
          else
            4 * expStepsFast L env e + 8 + 4
      | none => 0
  | .store addr e =>
      match inferExpShape env e with
      | some sh =>
          let (base, _) := splitAddrImm addr
          if isOneShape sh && canCompileWordFast env 0 base && canCompileWordFast env 1 e then
            4 * wordStepsFast L env base + 4 * wordStepsFast L env e + 4
          else
            let w := shapeWords sh
            4 * expStepsFast L env addr + 4 * expStepsFast L env e + 4 + 12 * w + 4
      | none => 0
  | .storeByte addr e =>
      let (base, _) := splitAddrImm addr
      if canCompileWordFast env 0 base && canCompileWordFast env 1 e then
        4 * wordStepsFast L env base + 4 * wordStepsFast L env e + 4
      else
        4 * expStepsFast L env addr + 4 * expStepsFast L env e + 8 + 8 + 4
  | .ite cond p1 p2 =>
      let lenCond := 4 * condStepsFast L env cond
      let len1 := stmtBytesFast L env nextSlot p1
      let len2 := stmtBytesFast L env nextSlot p2
      lenCond + jumpCmpImmBytes (len1 + 4) + len1 + 4 + len2
  | .while cond body =>
      let lenCond := 4 * condStepsFast L env cond
      let lenBody := stmtBytesFast L env nextSlot body
      lenCond + jumpCmpImmBytes (lenBody + 4) + lenBody + 4
  | .break => 4
  | .return e =>
      match inferExpShape env e with
      | some sh => 4 * expStepsFast L env e + 8 * shapeWords sh + 4 + 4
      | none => 0
  | .raise eid e =>
      match L.exnId eid with
      | some id => 4 * expStepsFast L env e + 8 + 4 * constStepsFast (BitVec.ofNat 64 id) + 4
      | none => 0
  | .primitive v .addCarry [e1, e2, e3] =>
      match env.lookup v with
      | some _ =>
          4 * expStepsFast L env e1 + 4 * expStepsFast L env e2 + 4 * expStepsFast L env e3 +
          8 + 8 + 8 + 24 + 4 + 4
      | none => 0
  | .shMemLoad .opW .local v addr =>
      match env.lookup v with
      | some _ => 4 * expStepsFast L env addr + 8 + 8 + 4
      | none => 0
  | .shMemStore _ addr val =>
      4 * expStepsFast L env addr + 4 * expStepsFast L env val + 8 + 8 + 8
  | .extCall _ p1 l1 p2 l2 =>
      4 * expStepsFast L env p1 + 4 * expStepsFast L env l1 +
      4 * expStepsFast L env p2 + 4 * expStepsFast L env l2 + 8 + 8 + 8 + 8 + 8
  | .call info fname args =>
      match L.lookupFn fname with
      | none => 0
      | some fmeta =>
          let argW := paramsWords fmeta.params
          let retW := shapeWords fmeta.returnShape
          let prefixLen := 4 * expListStepsFast L env args + 8 + (if argW == 0 then 0 else 4)
          match info with
          | none => prefixLen + 4
          | some (retTarget, handler) =>
              let storeRetLen :=
                match retTarget with
                | none => 0
                | some (.local, x) =>
                    match env.lookup x with
                    | some _ => 4 * retW
                    | none => 0
                | some (.global, g) =>
                    match L.globalIdx g with
                    | some _ => 4
                    | none => 0
              match handler with
              | none => prefixLen + jumpCmpImmBytes 4 + 4 + storeRetLen
              | some (hid, hvar, hbody) =>
                  match L.exnId hid, env.lookup hvar with
                  | some _, some _ =>
                      let hMatchLen := 4 + 4 + stmtBytesFast L env nextSlot hbody
                      let exnBlockLen := jumpCmpImmBytes (hMatchLen + 4) + hMatchLen + 4 + 4
                      let normalBlockLen := storeRetLen + 4
                      prefixLen + jumpCmpImmBytes normalBlockLen + normalBlockLen + exnBlockLen
                  | _, _ => 0
  | .decCall x sh fname args cont =>
      match L.lookupFn fname with
      | none => 0
      | some fmeta =>
          let argW := paramsWords fmeta.params
          let w := shapeWords sh
          let slotOff : Int := -8 * ((nextSlot + 1 : Nat) : Int)
          let env' : LocalEnv := { name := x, shape := sh, fpOffset := slotOff } :: env
          4 * expListStepsFast L env args + 8 + (if argW == 0 then 0 else 4) +
          jumpCmpImmBytes 4 + 4 + 4 * w + stmtBytesFast L env' (nextSlot + w) cont
  | _ => 0
end

private theorem stmtBytesFastSkip_peel (L : ProgLayout) (env : LocalEnv) (nextSlot : Nat)
    (g : MlS) (off : Nat) (p : ProgHOL 64) :
    (match (peelConstStores g off p).1.length with
     | 0 => stmtBytesFast L env nextSlot p
     | k + 1 => stmtBytesFastSkip L env nextSlot k p) =
    stmtBytesFast L env nextSlot (peelConstStores g off p).2 := by
  generalize hpeel : peelConstStores g off p = res
  unfold peelConstStores at hpeel
  split at hpeel
  · rename_i g' cOff w rest
    split_ifs at hpeel
    · have ih := stmtBytesFastSkip_peel L env nextSlot g (off + 8) rest
      subst hpeel
      simp only [List.length_cons]
      cases hlen : (peelConstStores g (off + 8) rest).1.length with
      | zero => rw [hlen] at ih; exact ih
      | succ k => rw [hlen] at ih; exact ih
    · subst hpeel; rfl
  · subst hpeel; rfl

private theorem cbv_stmtBytes_aux (L : ProgLayout) :
    ∀ (n : Nat) (p : ProgHOL 64) (env : LocalEnv) (nextSlot : Nat),
      sizeOf p ≤ n → stmtBytes L env nextSlot p = stmtBytesFast L env nextSlot p := by
  intro n
  induction n with
  | zero => intro p _ _ hp; cases p <;> simp at hp
  | succ n ih =>
    intro p env nextSlot hp
    cases p with
    | skip | «break» | «continue» | tick | annot _ _ | store32 _ _ => rfl
    | seq p1 p2 =>
      cases hcs : matchConstStoreChain L (.seq p1 p2) with
      | none =>
        rw [stmtBytes_seq_none hcs]
        simp only [stmtBytesFast, hcs,
          ih p1 env nextSlot (by simp at hp; omega), ih p2 env nextSlot (by simp at hp; omega)]
      | some q =>
        rcases q with ⟨gi, poolOff, ws, tail⟩
        rw [stmtBytes_seq_some hcs]
        simp only [stmtBytesFast, hcs, cbv_constStoreChainBytes]
        obtain ⟨g, w0, ws', _, hpeel, rfl, _, _, _⟩ := matchConstStoreChain_eq_some hcs
        have hlt := matchConstStoreChain_sizeOf_lt hcs
        have hskip := stmtBytesFastSkip_peel L env nextSlot g 8 p2
        rw [hpeel] at hskip
        dsimp only at hskip
        simp only [List.length_cons, Nat.add_sub_cancel]
        rw [hskip, ih tail env nextSlot (by omega)]
    | dec x sh e body =>
      simp only [stmtBytes, stmtBytesFast, cbv_canCompileWord]
      split_ifs
      · simp only [cbv_progBytesLen, cbv_progStepsLen_compileWord, cbv_instBytes, cbv_instSteps_mem]
        rw [ih body _ _ (by simp at hp; omega)]
      · simp only [cbv_progBytesLen, cbv_progStepsLen_compileExp, cbv_progStepsLen_emitPopWordsTo]
        rw [ih body _ _ (by simp at hp; omega)]; omega
    | assign vk x e =>
      cases vk with
      | «local» =>
        simp only [stmtBytes, stmtBytesFast, cbv_canCompileWord]
        cases env.lookup x with
        | none => rfl
        | some slot =>
          dsimp only; split_ifs
          · simp only [cbv_progBytesLen, cbv_progStepsLen_compileWord, cbv_instBytes, cbv_instSteps_mem]
          · simp only [cbv_progBytesLen, cbv_progStepsLen_compileExp, cbv_progStepsLen_emitPopWordsTo]; omega
      | global =>
        simp only [stmtBytes, stmtBytesFast, cbv_canCompileWord]
        cases L.globalIdx x with
        | none => rfl
        | some idx =>
          dsimp only; split_ifs
          · simp only [cbv_progBytesLen, cbv_progStepsLen_compileWord, cbv_instBytes, cbv_instSteps_mem]
          · simp only [cbv_progBytesLen, cbv_progStepsLen_compileExp, cbv_progStepsLen_emitPop,
              cbv_instBytes, cbv_instSteps_mem]
    | store addr e =>
      simp only [stmtBytes, stmtBytesFast, cbv_canCompileWord]
      cases inferExpShape env e with
      | none => rfl
      | some sh =>
        dsimp only; split_ifs
        · simp only [cbv_progBytesLen, cbv_progStepsLen_compileWord, cbv_instBytes, cbv_instSteps_mem]
        · have h8 : progBytesLen (emitAddSp 8) = 4 := by
            rw [cbv_progBytesLen, cbv_progStepsLen_emitAddSp]; rfl
          rw [h8]
          simp only [cbv_progBytesLen, cbv_progStepsLen_compileExp, cbv_progStepsLen_emitPopWordsTo,
            cbv_instBytes, cbv_instSteps_mem]
          omega
    | storeByte addr e =>
      simp only [stmtBytes, stmtBytesFast, cbv_canCompileWord]
      split_ifs
      · simp only [cbv_progBytesLen, cbv_progStepsLen_compileWord, cbv_instBytes, cbv_instSteps_mem]
      · simp only [cbv_progBytesLen, cbv_progStepsLen_compileExp,
          cbv_progStepsLen_emitPop, cbv_instBytes, cbv_instSteps_mem]
    | ite cond p1 p2 =>
      simp only [stmtBytes, stmtBytesFast, cbv_progBytesLen, cbv_progStepsLen_compileCond,
        ih p1 env nextSlot (by simp at hp; omega), ih p2 env nextSlot (by simp at hp; omega)]
    | «while» cond body =>
      simp only [stmtBytes, stmtBytesFast, cbv_progBytesLen, cbv_progStepsLen_compileCond,
        ih body env nextSlot (by simp at hp; omega)]
    | «return» e =>
      simp only [stmtBytes, stmtBytesFast]
      cases inferExpShape env e with
      | none => rfl
      | some sh =>
        dsimp only
        have h0 : instBytes (.inst (.const R_EXN 0)) = 4 := by
          rw [cbv_instBytes, instSteps_const_eq_fast]; rfl
        rw [progBytesLen_emitPopToRetRegs]
        simp only [cbv_progBytesLen, cbv_progStepsLen_compileExp, h0]
    | raise eid e =>
      simp only [stmtBytes, stmtBytesFast]
      cases L.exnId eid with
      | none => rfl
      | some id =>
        simp only [cbv_progBytesLen, cbv_progStepsLen_compileExp, cbv_progStepsLen_emitPop,
          cbv_instBytes, instSteps_const_eq_fast]
    | primitive v op args =>
      cases op with
      | addCarry =>
        match args with
        | [e1, e2, e3] =>
          simp only [stmtBytes, stmtBytesFast]
          cases env.lookup v with
          | none => rfl
          | some slot =>
            simp only [cbv_progBytesLen, cbv_progStepsLen_compileExp, cbv_progStepsLen_emitPop,
              cbv_instBytes, cbv_instSteps_addCarry, cbv_instSteps_mem]
        | [] | [_] | [_, _] | _ :: _ :: _ :: _ :: _ => rfl
    | shMemLoad sz vk v addr =>
      cases sz <;> cases vk <;> simp only [stmtBytes, stmtBytesFast]
      cases env.lookup v with
      | none => rfl
      | some slot =>
        simp only [cbv_progBytesLen, cbv_progStepsLen_compileExp, cbv_progStepsLen_emitPop,
          cbv_instBytes, cbv_instSteps_mem]
    | shMemStore sz addr val =>
      simp only [stmtBytes, stmtBytesFast, cbv_progBytesLen, cbv_progStepsLen_compileExp,
        cbv_progStepsLen_emitPop]
    | extCall nm p1 l1 p2 l2 =>
      simp only [stmtBytes, stmtBytesFast, cbv_progBytesLen, cbv_progStepsLen_compileExp,
        cbv_progStepsLen_emitPop]
    | call info fname args =>
      simp only [stmtBytes, stmtBytesFast]
      cases L.lookupFn fname with
      | none => rfl
      | some fmeta =>
        dsimp only
        rw [progBytesLen_emitAddSp_nat, cbv_progBytesLen, cbv_progStepsLen_compileExpList]
        cases info with
        | none => rfl
        | some pair =>
          rcases pair with ⟨retTarget, handler⟩
          have h0 : instBytes (.inst (.const R_EXN 0)) = 4 := by
            rw [cbv_instBytes, instSteps_const_eq_fast]; rfl
          cases handler with
          | none =>
            dsimp only
            cases retTarget with
            | none => rfl
            | some kn =>
              rcases kn with ⟨k, n0⟩
              cases k with
              | «local» =>
                dsimp only
                cases env.lookup n0 with
                | none => rfl
                | some slot => dsimp only; rw [cbv_progBytesLen, cbv_progStepsLen_emitStoreRetRegs]
              | global =>
                dsimp only
                cases L.globalIdx n0 with
                | none => rfl
                | some idx => dsimp only; rw [cbv_instBytes, cbv_instSteps_mem, Nat.mul_one]
          | some htrip =>
            rcases htrip with ⟨hid, hvar, hbody⟩
            dsimp only
            cases L.exnId hid with
            | none => rfl
            | some _ =>
              cases env.lookup hvar with
              | none => rfl
              | some hslot =>
                dsimp only
                rw [cbv_instBytes, cbv_instSteps_mem, Nat.mul_one, h0, ih hbody env nextSlot (by simp at hp; omega)]
                cases retTarget with
                | none => rfl
                | some kn =>
                  rcases kn with ⟨k, n0⟩
                  cases k with
                  | «local» =>
                    dsimp only
                    cases env.lookup n0 with
                    | none => rfl
                    | some slot => dsimp only; rw [cbv_progBytesLen, cbv_progStepsLen_emitStoreRetRegs]
                  | global =>
                    dsimp only
                    cases L.globalIdx n0 with
                    | none => rfl
                    | some idx => dsimp only; rw [cbv_instBytes, cbv_instSteps_mem, Nat.mul_one]
    | decCall x sh fname args cont =>
      simp only [stmtBytes, stmtBytesFast]
      cases L.lookupFn fname with
      | none => rfl
      | some fmeta =>
        dsimp only
        rw [progBytesLen_emitAddSp_nat, cbv_progBytesLen, cbv_progStepsLen_compileExpList,
          cbv_progBytesLen, cbv_progStepsLen_emitStoreRetRegs,
          ih cont _ _ (by simp at hp; omega)]

@[cbv_eval] theorem cbv_stmtBytes (L : ProgLayout) (env : LocalEnv) (nextSlot : Nat) (p : ProgHOL 64) :
    stmtBytes L env nextSlot p = stmtBytesFast L env nextSlot p :=
  cbv_stmtBytes_aux L (sizeOf p) p env nextSlot (Nat.le_refl _)

mutual
def stmtStraightStepsFastSkip (L : ProgLayout) (env : LocalEnv) (nextSlot : Nat) : Nat → ProgHOL 64 → Nat
  | 0, .seq _ p2 => stmtStraightStepsFast L env nextSlot p2
  | k + 1, .seq _ p2 => stmtStraightStepsFastSkip L env nextSlot k p2
  | _, _ => 0

def stmtStraightStepsFast (L : ProgLayout) (env : LocalEnv) (nextSlot : Nat) : ProgHOL 64 → Nat
  | .skip => 0
  | .seq p1 p2 =>
      match matchConstStoreChain L (.seq p1 p2) with
      | some (_, poolOff, ws, _) =>
          constStoreChainStepsFast poolOff ws.length +
          match ws.length - 1 with
          | 0 => stmtStraightStepsFast L env nextSlot p2
          | k + 1 => stmtStraightStepsFastSkip L env nextSlot k p2
      | none => stmtStraightStepsFast L env nextSlot p1 + stmtStraightStepsFast L env nextSlot p2
  | .dec x sh e body =>
      let w := shapeWords sh
      let slotOff : Int := -8 * ((nextSlot + 1 : Nat) : Int)
      let env' : LocalEnv := { name := x, shape := sh, fpOffset := slotOff } :: env
      let initSteps :=
        if isOneShape sh && canCompileWordFast env 0 e then
          wordStepsFast L env e + 1
        else
          expStepsFast L env e + 3 * w
      initSteps + stmtStraightStepsFast L env' (nextSlot + w) body
  | .assign .local x e =>
      match env.lookup x with
      | some slot =>
          if isOneShape slot.shape && canCompileWordFast env 0 e then
            wordStepsFast L env e + 1
          else
            expStepsFast L env e + 3 * shapeWords slot.shape
      | none => 0
  | .assign .global _ e =>
      if canCompileWordFast env 0 e then
        wordStepsFast L env e + 1
      else
        expStepsFast L env e + 3
  | .store addr e =>
      match inferExpShape env e with
      | some sh =>
          let (base, _) := splitAddrImm addr
          if isOneShape sh && canCompileWordFast env 0 base && canCompileWordFast env 1 e then
            wordStepsFast L env base + wordStepsFast L env e + 1
          else
            expStepsFast L env addr + expStepsFast L env e + 1 + 3 * shapeWords sh + 1
      | none => 0
  | .storeByte addr e =>
      let (base, _) := splitAddrImm addr
      if canCompileWordFast env 0 base && canCompileWordFast env 1 e then
        wordStepsFast L env base + wordStepsFast L env e + 1
      else
        expStepsFast L env addr + expStepsFast L env e + 5
  | .ite cond p1 p2 =>
      condStepsFast L env cond + 3 +
      max (stmtStraightStepsFast L env nextSlot p1 + 1) (stmtStraightStepsFast L env nextSlot p2)
  | .while cond _ => condStepsFast L env cond + 3
  | .break => 1
  | .return e =>
      match inferExpShape env e with
      | some sh => expStepsFast L env e + 2 * shapeWords sh + 2
      | none => 0
  | .raise _ e => expStepsFast L env e + 4
  | .primitive _ .addCarry [e1, e2, e3] =>
      expStepsFast L env e1 + expStepsFast L env e2 + expStepsFast L env e3 + 14
  | .shMemLoad .opW .local _ addr => expStepsFast L env addr + 8
  | .shMemStore _ addr val => expStepsFast L env addr + expStepsFast L env val + 9
  | .extCall _ p1 l1 p2 l2 =>
      expStepsFast L env p1 + expStepsFast L env l1 + expStepsFast L env p2 + expStepsFast L env l2 + 11
  | .call info fname args =>
      match L.lookupFn fname with
      | none => 0
      | some fmeta =>
          let retW := shapeWords fmeta.returnShape
          let base := expListStepsFast L env args + 4
          match info with
          | none => base + 1
          | some (retTarget, handler) =>
              let storeRet := match retTarget with
                | none => 0
                | some (.local, _) => retW
                | some (.global, _) => 1
              match handler with
              | none => base + 4 + storeRet
              | some (_, _, hbody) =>
                  base + 3 + max (storeRet + 1) (3 + 2 + stmtStraightStepsFast L env nextSlot hbody + 1)
  | .decCall x sh fname args cont =>
      match L.lookupFn fname with
      | none => 0
      | some _ =>
          let w := shapeWords sh
          let slotOff : Int := -8 * ((nextSlot + 1 : Nat) : Int)
          let env' : LocalEnv := { name := x, shape := sh, fpOffset := slotOff } :: env
          expListStepsFast L env args + 4 + 4 + w + stmtStraightStepsFast L env' (nextSlot + w) cont
  | _ => 0
end

private theorem stmtStraightStepsFastSkip_peel (L : ProgLayout) (env : LocalEnv) (nextSlot : Nat)
    (g : MlS) (off : Nat) (p : ProgHOL 64) :
    (match (peelConstStores g off p).1.length with
     | 0 => stmtStraightStepsFast L env nextSlot p
     | k + 1 => stmtStraightStepsFastSkip L env nextSlot k p) =
    stmtStraightStepsFast L env nextSlot (peelConstStores g off p).2 := by
  generalize hpeel : peelConstStores g off p = res
  unfold peelConstStores at hpeel
  split at hpeel
  · rename_i g' cOff w rest
    split_ifs at hpeel
    · have ih := stmtStraightStepsFastSkip_peel L env nextSlot g (off + 8) rest
      subst hpeel
      simp only [List.length_cons]
      cases hlen : (peelConstStores g (off + 8) rest).1.length with
      | zero => rw [hlen] at ih; exact ih
      | succ k => rw [hlen] at ih; exact ih
    · subst hpeel; rfl
  · subst hpeel; rfl

private theorem cbv_stmtStraightSteps_aux (L : ProgLayout) :
    ∀ (n : Nat) (p : ProgHOL 64) (env : LocalEnv) (nextSlot : Nat),
      sizeOf p ≤ n → stmtStraightSteps L env nextSlot p = stmtStraightStepsFast L env nextSlot p := by
  intro n
  induction n with
  | zero => intro p _ _ hp; cases p <;> simp at hp
  | succ n ih =>
    intro p env nextSlot hp
    cases p with
    | skip | «break» | «continue» | tick | annot _ _ | store32 _ _ => rfl
    | seq p1 p2 =>
      cases hcs : matchConstStoreChain L (.seq p1 p2) with
      | none =>
        rw [stmtStraightSteps_seq_none hcs]
        simp only [stmtStraightStepsFast, hcs,
          ih p1 env nextSlot (by simp at hp; omega), ih p2 env nextSlot (by simp at hp; omega)]
      | some q =>
        rcases q with ⟨gi, poolOff, ws, tail⟩
        rw [stmtStraightSteps_seq_some hcs]
        simp only [stmtStraightStepsFast, hcs, cbv_constStoreChainSteps]
        obtain ⟨g, w0, ws', _, hpeel, rfl, _, _, _⟩ := matchConstStoreChain_eq_some hcs
        have hlt := matchConstStoreChain_sizeOf_lt hcs
        have hskip := stmtStraightStepsFastSkip_peel L env nextSlot g 8 p2
        rw [hpeel] at hskip
        dsimp only at hskip
        simp only [List.length_cons, Nat.add_sub_cancel]
        rw [hskip, ih tail env nextSlot (by omega)]
    | dec x sh e body =>
      simp only [stmtStraightSteps, stmtStraightStepsFast, cbv_canCompileWord, cbv_progStepsLen_compileWord, cbv_progStepsLen_compileExp]
      rw [ih body _ _ (by simp at hp; omega)]
    | assign vk x e =>
      cases vk with
      | «local» =>
        simp only [stmtStraightSteps, stmtStraightStepsFast, cbv_canCompileWord]
        cases env.lookup x <;> simp [cbv_progStepsLen_compileWord, cbv_progStepsLen_compileExp]
      | global => simp only [stmtStraightSteps, stmtStraightStepsFast, cbv_canCompileWord, cbv_progStepsLen_compileWord, cbv_progStepsLen_compileExp]
    | store addr e =>
      simp only [stmtStraightSteps, stmtStraightStepsFast, cbv_canCompileWord]
      cases inferExpShape env e <;> simp [cbv_progStepsLen_compileWord, cbv_progStepsLen_compileExp]
    | storeByte addr e =>
      simp only [stmtStraightSteps, stmtStraightStepsFast, cbv_canCompileWord, cbv_progStepsLen_compileWord, cbv_progStepsLen_compileExp]
    | ite cond p1 p2 =>
      simp only [stmtStraightSteps, stmtStraightStepsFast, cbv_progStepsLen_compileCond,
        ih p1 env nextSlot (by simp at hp; omega), ih p2 env nextSlot (by simp at hp; omega)]
    | «while» cond _ =>
      simp only [stmtStraightSteps, stmtStraightStepsFast, cbv_progStepsLen_compileCond]
    | «return» e =>
      simp only [stmtStraightSteps, stmtStraightStepsFast]
      cases inferExpShape env e <;> simp [cbv_progStepsLen_compileExp]
    | raise _ e =>
      simp only [stmtStraightSteps, stmtStraightStepsFast, cbv_progStepsLen_compileExp]
    | primitive _ op args =>
      cases op with
      | addCarry =>
        match args with
        | [e1, e2, e3] => simp only [stmtStraightSteps, stmtStraightStepsFast, cbv_progStepsLen_compileExp]
        | [] | [_] | [_, _] | _ :: _ :: _ :: _ :: _ => rfl
    | shMemLoad sz vk _ addr =>
      cases sz <;> cases vk <;> simp only [stmtStraightSteps, stmtStraightStepsFast, cbv_progStepsLen_compileExp]
    | shMemStore _ addr val =>
      simp only [stmtStraightSteps, stmtStraightStepsFast, cbv_progStepsLen_compileExp]
    | extCall _ p1 l1 p2 l2 =>
      simp only [stmtStraightSteps, stmtStraightStepsFast, cbv_progStepsLen_compileExp]
    | call info fname args =>
      simp only [stmtStraightSteps, stmtStraightStepsFast]
      cases L.lookupFn fname with
      | none => rfl
      | some fmeta =>
        dsimp only
        rw [cbv_progStepsLen_compileExpList]
        cases info with
        | none => rfl
        | some pair =>
          rcases pair with ⟨retTarget, handler⟩
          cases handler with
          | none => rfl
          | some htrip =>
            rcases htrip with ⟨hid, hvar, hbody⟩
            dsimp only
            rw [ih hbody env nextSlot (by simp at hp; omega)]
            cases retTarget with
            | none => rfl
            | some kn => rcases kn with ⟨k, _⟩; cases k <;> rfl
    | decCall x sh fname args cont =>
      simp only [stmtStraightSteps, stmtStraightStepsFast]
      cases L.lookupFn fname with
      | none => rfl
      | some _ =>
        dsimp only
        rw [cbv_progStepsLen_compileExpList, ih cont _ _ (by simp at hp; omega)]

@[cbv_eval] theorem cbv_stmtStraightSteps (L : ProgLayout) (env : LocalEnv) (nextSlot : Nat) (p : ProgHOL 64) :
    stmtStraightSteps L env nextSlot p = stmtStraightStepsFast L env nextSlot p :=
  cbv_stmtStraightSteps_aux L (sizeOf p) p env nextSlot (Nat.le_refl _)

def stmtMaxWhileTickStepsFast (L : ProgLayout) (env : LocalEnv) (nextSlot : Nat) : ProgHOL 64 → Nat
  | .seq p1 p2 => max (stmtMaxWhileTickStepsFast L env nextSlot p1) (stmtMaxWhileTickStepsFast L env nextSlot p2)
  | .dec x sh _ body =>
      let w := shapeWords sh
      let slotOff : Int := -8 * ((nextSlot + 1 : Nat) : Int)
      let env' : LocalEnv := { name := x, shape := sh, fpOffset := slotOff } :: env
      stmtMaxWhileTickStepsFast L env' (nextSlot + w) body
  | .ite _ p1 p2 => max (stmtMaxWhileTickStepsFast L env nextSlot p1) (stmtMaxWhileTickStepsFast L env nextSlot p2)
  | .while cond body =>
      let iterCost := condStepsFast L env cond + 3 + stmtStraightStepsFast L env nextSlot body + 1
      max iterCost (stmtMaxWhileTickStepsFast L env nextSlot body)
  | .call (some (_, some (_, _, hbody))) _ _ =>
      stmtMaxWhileTickStepsFast L env nextSlot hbody
  | .decCall x sh _ _ cont =>
      let w := shapeWords sh
      let slotOff : Int := -8 * ((nextSlot + 1 : Nat) : Int)
      let env' : LocalEnv := { name := x, shape := sh, fpOffset := slotOff } :: env
      stmtMaxWhileTickStepsFast L env' (nextSlot + w) cont
  | _ => 0

private theorem cbv_stmtMaxWhileTickSteps_aux (L : ProgLayout) :
    ∀ (n : Nat) (p : ProgHOL 64) (env : LocalEnv) (nextSlot : Nat),
      sizeOf p ≤ n → stmtMaxWhileTickSteps L env nextSlot p = stmtMaxWhileTickStepsFast L env nextSlot p := by
  intro n
  induction n with
  | zero => intro p _ _ hp; cases p <;> simp at hp
  | succ n ih =>
    intro p env nextSlot hp
    cases p with
    | seq p1 p2 =>
      simp only [stmtMaxWhileTickSteps, stmtMaxWhileTickStepsFast,
        ih p1 env nextSlot (by simp at hp; omega), ih p2 env nextSlot (by simp at hp; omega)]
    | dec x sh _ body =>
      simp only [stmtMaxWhileTickSteps, stmtMaxWhileTickStepsFast]
      exact ih body _ _ (by simp at hp; omega)
    | ite _ p1 p2 =>
      simp only [stmtMaxWhileTickSteps, stmtMaxWhileTickStepsFast,
        ih p1 env nextSlot (by simp at hp; omega), ih p2 env nextSlot (by simp at hp; omega)]
    | «while» cond body =>
      simp only [stmtMaxWhileTickSteps, stmtMaxWhileTickStepsFast,
        cbv_progStepsLen_compileCond, cbv_stmtStraightSteps,
        ih body env nextSlot (by simp at hp; omega)]
    | call info _ _ =>
      cases info with
      | none => rfl
      | some pair =>
        rcases pair with ⟨_, handler⟩
        cases handler with
        | none => rfl
        | some htrip =>
          rcases htrip with ⟨_, _, hbody⟩
          simp only [stmtMaxWhileTickSteps, stmtMaxWhileTickStepsFast]
          exact ih hbody env nextSlot (by simp at hp; omega)
    | decCall x sh _ _ cont =>
      simp only [stmtMaxWhileTickSteps, stmtMaxWhileTickStepsFast]
      exact ih cont _ _ (by simp at hp; omega)
    | _ => rfl

@[cbv_eval] theorem cbv_stmtMaxWhileTickSteps (L : ProgLayout) (env : LocalEnv) (nextSlot : Nat) (p : ProgHOL 64) :
    stmtMaxWhileTickSteps L env nextSlot p = stmtMaxWhileTickStepsFast L env nextSlot p :=
  cbv_stmtMaxWhileTickSteps_aux L (sizeOf p) p env nextSlot (Nat.le_refl _)

/-! ## Fast `MlS` equality, `LocalEnv.lookup`, & `listIdxOf` (ZERO `DecidableEq` proofs!) -/

theorem mls_beq_iff_eq (a b : MlS) : (a == b) = true ↔ a = b :=
  beq_iff_eq

def bytesEqFast : List (BitVec 8) → List (BitVec 8) → Bool
  | [], [] => true
  | a :: as, b :: bs => Nat.beq a.toNat b.toNat && bytesEqFast as bs
  | _, _ => false

theorem bytesEqFast_eq_true_iff (as bs : List (BitVec 8)) :
    bytesEqFast as bs = true ↔ as = bs := by
  induction as generalizing bs with
  | nil => cases bs <;> simp [bytesEqFast]
  | cons a rest ih =>
    cases bs with
    | nil => simp [bytesEqFast]
    | cons b brest =>
      simp only [bytesEqFast, Bool.and_eq_true, Nat.beq_eq, BitVec.toNat_eq, List.cons.injEq, ih]

def mlsEqFast : MlS → MlS → Bool
  | .implode as, .implode bs => bytesEqFast as bs

@[cbv_eval] theorem cbv_mls_beq (a b : MlS) : (a == b) = mlsEqFast a b := by
  cases a with
  | implode as =>
    cases b with
    | implode bs =>
      rw [Bool.eq_iff_iff, mls_beq_iff_eq]
      simp only [mlsEqFast, bytesEqFast_eq_true_iff, MlString.implode.injEq]

def localEnvLookupFast : LocalEnv → MlS → Option LocalSlot
  | [], _ => none
  | s :: rest, x => if mlsEqFast s.name x then some s else localEnvLookupFast rest x

@[cbv_eval] theorem cbv_localEnv_lookup (env : LocalEnv) (x : MlS) :
    LocalEnv.lookup env x = localEnvLookupFast env x := by
  induction env with
  | nil => rfl
  | cons s rest ih =>
    unfold LocalEnv.lookup at ih ⊢
    rw [List.find?_cons, localEnvLookupFast, cbv_mls_beq]
    cases mlsEqFast s.name x <;> simp [ih]

def fastEnvLookupFast : FastEnv → MlS → Option FastSlot
  | [], _ => none
  | s :: rest, x => if mlsEqFast s.name x then some s else fastEnvLookupFast rest x

@[cbv_eval] theorem cbv_fastEnv_lookup (env : FastEnv) (x : MlS) :
    FastEnv.lookup env x = fastEnvLookupFast env x := by
  induction env with
  | nil => rfl
  | cons s rest ih =>
    unfold FastEnv.lookup at ih ⊢
    rw [List.find?_cons, fastEnvLookupFast, cbv_mls_beq]
    cases mlsEqFast s.name x <;> simp [ih]

@[cbv_eval] theorem cbv_fastConstSteps (w : BitVec 64) :
    fastConstSteps w =
      let n := w.toNat
      if n < 2048 || n ≥ 18446744073709549568 then 1
      else if n < 2147483648 || n ≥ 18446744071562067968 then 2
      else 6 :=
  cbv_instSteps_const R_T0 w

/-! ## Root-level zero-rewrite mirrors for `fastStmtOk` / `fastStmtSteps` (so `cbv` runs pure structural reduction!) -/

def matchShiftLocalConst? : ExpHOL 64 → Option (Flapjack.Shift × MlS × BitVec 64)
  | .shift sh e1 e2 =>
      match e1, e2 with
      | .var .local x, .const k => some (sh, x, k)
      | _, _ => none
  | _ => none

def matchOrRotPair? : ExpHOL 64 → Option (MlS × BitVec 64 × MlS × BitVec 64)
  | .op .or [a, b] =>
      match matchShiftLocalConst? a, matchShiftLocalConst? b with
      | some (.lsr, x1, k1), some (.lsl, x2, k2) => some (x1, k1, x2, k2)
      | _, _ => none
  | _ => none

private theorem matchShiftLocalConst_some_iff {e : ExpHOL 64} {sh : Flapjack.Shift} {x : MlS} {k : BitVec 64} :
    matchShiftLocalConst? e = some (sh, x, k) ↔ e = .shift sh (.var .local x) (.const k) := by
  constructor
  · intro h; unfold matchShiftLocalConst? at h
    split at h
    · split at h
      · cases h; rfl
      · cases h
    · cases h
  · rintro rfl; rfl

private theorem matchOrRotPair_some_iff {e : ExpHOL 64} {x1 x2 : MlS} {k1 k2 : BitVec 64} :
    matchOrRotPair? e = some (x1, k1, x2, k2) ↔
      e = .op .or [.shift .lsr (.var .local x1) (.const k1), .shift .lsl (.var .local x2) (.const k2)] := by
  constructor
  · intro h
    unfold matchOrRotPair? at h
    split at h
    · rename_i a b
      cases ha : matchShiftLocalConst? a with
      | none => simp [ha] at h
      | some pa =>
        rcases pa with ⟨sha, xa, ka⟩
        cases hb : matchShiftLocalConst? b with
        | none => simp [ha, hb] at h
        | some pb =>
          rcases pb with ⟨shb, xb, kb⟩
          rw [ha, hb] at h
          cases sha <;> cases shb <;> try cases h
          rw [matchShiftLocalConst_some_iff.mp ha, matchShiftLocalConst_some_iff.mp hb]
    · cases h
  · rintro rfl; rfl

def fastExpRegFast (env : FastEnv) : ExpHOL 64 → Option Nat
  | .var .local x => match fastEnvLookupFast env x with | some s => s.reg | none => none
  | _ => none

private theorem fastExpReg_eq_fast (env : FastEnv) (e : ExpHOL 64) :
    fastExpReg? env e = fastExpRegFast env e := by
  cases e with
  | var vk x =>
    cases vk with
    | global => rfl
    | «local» => simp only [fastExpReg?, fastExpRegFast, cbv_fastEnv_lookup]; cases fastEnvLookupFast env x <;> rfl
  | _ => rfl

mutual
def fastRegMentFast (env : FastEnv) (r : Nat) : ExpHOL 64 → Bool
  | .var .local x =>
      match fastEnvLookupFast env x with
      | some s => match s.reg with | some rx => rx == r | none => false
      | none => false
  | .load _ addr => fastRegMentFast env r addr
  | .loadByte addr => fastRegMentFast env r addr
  | .shift _ e1 e2 => match fastRegMentFast env r e1 with | true => true | false => fastRegMentFast env r e2
  | .op _ es => fastRegMentListFast env r es
  | _ => false

def fastRegMentListFast (env : FastEnv) (r : Nat) : List (ExpHOL 64) → Bool
  | [] => false
  | e :: es => match fastRegMentFast env r e with | true => true | false => fastRegMentListFast env r es
end

private theorem fastRegMent_eq_fast_aux (env : FastEnv) (r : Nat) :
    ∀ n, (∀ e, sizeOf e ≤ n → fastRegMentioned env r e = fastRegMentFast env r e) ∧
         (∀ es, sizeOf es ≤ n → fastRegMentionedList env r es = fastRegMentListFast env r es) := by
  intro n
  induction n with
  | zero => exact ⟨fun e he => by cases e <;> simp at he, fun es hes => by cases es <;> simp at hes⟩
  | succ n ih =>
    constructor
    · intro e he
      cases e with
      | var vk x =>
        cases vk with
        | global => rfl
        | «local» =>
          simp only [fastRegMentioned, fastRegMentFast, cbv_fastEnv_lookup]
          cases fastEnvLookupFast env x with
          | none => rfl
          | some s => dsimp only; cases s.reg <;> rfl
      | load _ a => exact ih.1 a (by simp at he; omega)
      | loadByte a => exact ih.1 a (by simp at he; omega)
      | shift _ e1 e2 =>
        simp only [fastRegMentioned, fastRegMentFast, ih.1 e1 (by simp at he; omega), ih.1 e2 (by simp at he; omega)]
        cases fastRegMentFast env r e1 <;> rfl
      | op _ es => exact ih.2 es (by simp at he; omega)
      | _ => rfl
    · intro es hes
      cases es with
      | nil => rfl
      | cons e rest =>
        simp only [fastRegMentionedList, fastRegMentListFast, ih.1 e (by simp at hes; omega), ih.2 rest (by simp at hes; omega)]
        cases fastRegMentFast env r e <;> rfl

private theorem fastRegMent_eq_fast (env : FastEnv) (r : Nat) (e : ExpHOL 64) :
    fastRegMentioned env r e = fastRegMentFast env r e := (fastRegMent_eq_fast_aux env r (sizeOf e)).1 e (Nat.le_refl _)

private theorem fastRegMentList_eq_fast (env : FastEnv) (r : Nat) (es : List (ExpHOL 64)) :
    fastRegMentionedList env r es = fastRegMentListFast env r es := (fastRegMent_eq_fast_aux env r (sizeOf es)).2 es (Nat.le_refl _)

def matchSigmaFastBool (env : FastEnv) (sidx : Nat) (bop : Flapjack.BinOp) (es : List (ExpHOL 64)) : Bool :=
  match decide (sidx + 2 < 4) with
  | false => false
  | true =>
      match bop with
      | .xor =>
          match es with
          | [e1, e2, e3] =>
              match matchOrRotPair? e1, matchOrRotPair? e2, matchShiftLocalConst? e3 with
              | some (x1, k1, x2, k2), some (x3, k3, x4, k4), some (.lsr, x5, k5) =>
                  match mlsEqFast x1 x2 && mlsEqFast x1 x3 && mlsEqFast x1 x4 && mlsEqFast x1 x5 &&
                     decide (0 < k1.toNat && k1.toNat < 64) &&
                     decide (k2.toNat < 64) &&
                     decide (0 < k3.toNat && k3.toNat < 64) &&
                     decide (k4.toNat < 64) &&
                     decide (0 < k5.toNat && k5.toNat < 64) with
                  | false => false
                  | true => match fastEnvLookupFast env x1 with | some s => s.reg.isNone | none => false
              | _, _, _ => false
          | _ => false
      | _ => false

private theorem matchSigma_isSome_eq (env : FastEnv) (sidx : Nat) (bop : Flapjack.BinOp) (es : List (ExpHOL 64)) :
    (matchSigmaSpilled env sidx bop es).isSome = matchSigmaFastBool env sidx bop es := by
  unfold matchSigmaSpilled matchSigmaFastBool
  cases hlt : decide (sidx + 2 < 4)
  · simp [of_decide_eq_false hlt]
  · simp only [of_decide_eq_true hlt, ↓reduceIte]
    split
    · rename_i x1 k1 x2 k2 x3 k3 x4 k4 x5 k5
      simp only [matchOrRotPair?, matchShiftLocalConst?, cbv_mls_beq, cbv_fastEnv_lookup]
      cases (mlsEqFast x1 x2 && mlsEqFast x1 x3 && mlsEqFast x1 x4 && mlsEqFast x1 x5 &&
          decide (0 < k1.toNat && k1.toNat < 64) && decide (k2.toNat < 64) &&
          decide (0 < k3.toNat && k3.toNat < 64) && decide (k4.toNat < 64) &&
          decide (0 < k5.toNat && k5.toNat < 64))
      · rfl
      · simp only [↓reduceIte]; cases fastEnvLookupFast env x1 with
        | none => rfl
        | some s => dsimp only; cases s.reg <;> rfl
    · rename_i hne
      cases bop with
      | xor =>
        rcases es with _ | ⟨e1, _ | ⟨e2, _ | ⟨e3, _ | ⟨_, _⟩⟩⟩⟩ <;> try rfl
        dsimp only
        cases h1 : matchOrRotPair? e1 with
        | none => rfl
        | some p1 =>
          rcases p1 with ⟨x1, k1, x2, k2⟩
          cases h2 : matchOrRotPair? e2 with
          | none => rfl
          | some p2 =>
            rcases p2 with ⟨x3, k3, x4, k4⟩
            cases h3 : matchShiftLocalConst? e3 with
            | none => rfl
            | some p3 =>
              rcases p3 with ⟨sh, x5, k5⟩
              cases sh with
              | lsr =>
                have he1 := matchOrRotPair_some_iff.mp h1
                have he2 := matchOrRotPair_some_iff.mp h2
                have he3 := matchShiftLocalConst_some_iff.mp h3
                subst he1 he2 he3
                exact False.elim (hne x1 k1 x2 k2 x3 k3 x4 k4 x5 k5 rfl rfl)
              | _ => rfl
      | _ => rfl

mutual
def fastExpStepsF (env : FastEnv) (dst sidx : Nat) : ExpHOL 64 → Nat
  | .const w => constStepsFast w
  | .var .local x =>
      match fastEnvLookupFast env x with
      | some s => match s.reg with | some r => (match r == dst with | true => 0 | false => 1) | none => 1
      | none => 0
  | .load .one (.op .add [b, .const c]) =>
      match isImm12 c with
      | true => match fastExpRegFast env b with | some _ => 1 | none => fastExpStepsF env dst sidx b + 1
      | false => fastExpStepsF env dst sidx (.op .add [b, .const c]) + 1
  | .load .one (.op .add [b, .const c1, .const c2]) =>
      match isImm12 (c1 + c2) with
      | true => match fastExpRegFast env b with | some _ => 1 | none => fastExpStepsF env dst sidx b + 1
      | false => fastExpStepsF env dst sidx (.op .add [b, .const c1, .const c2]) + 1
  | .load .one addr =>
      match fastExpRegFast env addr with | some _ => 1 | none => fastExpStepsF env dst sidx addr + 1
  | .loadByte (.op .add [b, .const c]) =>
      match isImm12 c with
      | true => match fastExpRegFast env b with | some _ => 1 | none => fastExpStepsF env dst sidx b + 1
      | false => fastExpStepsF env dst sidx (.op .add [b, .const c]) + 1
  | .loadByte (.op .add [b, .const c1, .const c2]) =>
      match isImm12 (c1 + c2) with
      | true => match fastExpRegFast env b with | some _ => 1 | none => fastExpStepsF env dst sidx b + 1
      | false => fastExpStepsF env dst sidx (.op .add [b, .const c1, .const c2]) + 1
  | .loadByte addr =>
      match fastExpRegFast env addr with | some _ => 1 | none => fastExpStepsF env dst sidx addr + 1
  | .shift sh e1 (.const _) =>
      let shS := match sh with | .ror => 3 | _ => 1
      match fastExpRegFast env e1 with | some _ => shS | none => fastExpStepsF env dst sidx e1 + shS
  | .op bop es =>
      match matchSigmaFastBool env sidx bop es with
      | true => 10
      | false =>
          match es with
          | [] => 0
          | e0 :: rest =>
              match fastRegMentListFast env dst rest with
              | true =>
                  let acc := fastScratchReg sidx
                  let nextS := sidx + 1
                  let bodyS :=
                    match rest with
                    | [] => fastExpStepsF env acc nextS e0
                    | [a] =>
                        match fastExpRegFast env e0, fastExpRegFast env a with
                        | some _, some _ => 1
                        | some r0, none =>
                            match a with
                            | .const w => match isBinopImmOk bop w with | true => 1 | false => constStepsFast w + 1
                            | _ =>
                                match isCommutativeBinOp bop && acc != r0 && !fastRegMentFast env acc a with
                                | true => fastExpStepsF env acc nextS a + 1
                                | false => fastExpStepsF env (fastScratchReg nextS) (nextS + 1) a + 1
                        | none, some ra =>
                            match acc != ra && !fastRegMentFast env acc e0 with
                            | true => fastExpStepsF env acc nextS e0 + 1
                            | false => fastExpStepsF env (fastScratchReg nextS) (nextS + 1) e0 + 1
                        | none, none => fastExpStepsF env acc nextS e0 + fastExpOpRestStepsF env bop nextS [a]
                    | a1 :: rest2 =>
                        match fastExpRegFast env e0 with
                        | some r0 =>
                            match isCommutativeBinOp bop && acc != r0 && !fastRegMentFast env acc a1 && (fastExpRegFast env a1).isNone with
                            | true => fastExpStepsF env acc nextS a1 + 1 + fastExpOpRestStepsF env bop nextS rest2
                            | false => fastExpStepsF env acc nextS e0 + fastExpOpRestStepsF env bop nextS (a1 :: rest2)
                        | none => fastExpStepsF env acc nextS e0 + fastExpOpRestStepsF env bop nextS (a1 :: rest2)
                  bodyS + 1
              | false =>
                  match rest with
                  | [] => fastExpStepsF env dst sidx e0
                  | [a] =>
                      match fastExpRegFast env e0, fastExpRegFast env a with
                      | some _, some _ => 1
                      | some r0, none =>
                          match a with
                          | .const w => match isBinopImmOk bop w with | true => 1 | false => constStepsFast w + 1
                          | _ =>
                              match isCommutativeBinOp bop && dst != r0 && !fastRegMentFast env dst a with
                              | true => fastExpStepsF env dst sidx a + 1
                              | false => fastExpStepsF env (fastScratchReg sidx) (sidx + 1) a + 1
                      | none, some ra =>
                          match dst != ra && !fastRegMentFast env dst e0 with
                          | true => fastExpStepsF env dst sidx e0 + 1
                          | false => fastExpStepsF env (fastScratchReg sidx) (sidx + 1) e0 + 1
                      | none, none => fastExpStepsF env dst sidx e0 + fastExpOpRestStepsF env bop sidx [a]
                  | a1 :: rest2 =>
                      match fastExpRegFast env e0 with
                      | some r0 =>
                          match isCommutativeBinOp bop && dst != r0 && !fastRegMentFast env dst a1 && (fastExpRegFast env a1).isNone with
                          | true => fastExpStepsF env dst sidx a1 + 1 + fastExpOpRestStepsF env bop sidx rest2
                          | false => fastExpStepsF env dst sidx e0 + fastExpOpRestStepsF env bop sidx (a1 :: rest2)
                      | none => fastExpStepsF env dst sidx e0 + fastExpOpRestStepsF env bop sidx (a1 :: rest2)
  | _ => 0

def fastExpOpRestStepsF (env : FastEnv) (bop : Flapjack.BinOp) (nextS : Nat) : List (ExpHOL 64) → Nat
  | [] => 0
  | a :: rest =>
      let stepS :=
        match fastExpRegFast env a with
        | some _ => 1
        | none =>
            match a with
            | .const w => match isBinopImmOk bop w with | true => 1 | false => constStepsFast w + 1
            | _ => fastExpStepsF env (fastScratchReg nextS) (nextS + 1) a + 1
      stepS + fastExpOpRestStepsF env bop nextS rest
end

def fastStmtStepsF (env : FastEnv) (nextSlot : Nat) : ProgHOL 64 → Nat
  | .seq p1 p2 => fastStmtStepsF env nextSlot p1 + fastStmtStepsF env nextSlot p2
  | .dec x .one e body =>
      let off : Int := -8 * ((nextSlot + 1 : Nat) : Int)
      let r? := fastSlotReg nextSlot
      let initS :=
        match r? with
        | some r => fastExpStepsF env r 0 e
        | none => fastExpStepsF env (fastScratchReg 0) 1 e + 1
      let env' : FastEnv := { name := x, fpOffset := off, reg := r? } :: env
      initS + fastStmtStepsF env' (nextSlot + 1) body
  | .assign .local x e =>
      match fastEnvLookupFast env x with
      | some s =>
          match s.reg with
          | some r => fastExpStepsF env r 0 e
          | none => fastExpStepsF env (fastScratchReg 0) 1 e + 1
      | none => 0
  | .store addr e =>
      let (base, _) := splitAddrImm addr
      let baseS := match fastExpRegFast env base with | some _ => 0 | none => fastExpStepsF env (fastScratchReg 0) 1 base
      let sNext := match fastExpRegFast env base with | some _ => 0 | none => 1
      let valS := match fastExpRegFast env e with | some _ => 0 | none => fastExpStepsF env (fastScratchReg sNext) (sNext + 1) e
      baseS + valS + 1
  | .storeByte addr e =>
      let (base, _) := splitAddrImm addr
      let baseS := match fastExpRegFast env base with | some _ => 0 | none => fastExpStepsF env (fastScratchReg 0) 1 base
      let sNext := match fastExpRegFast env base with | some _ => 0 | none => 1
      let valS := match fastExpRegFast env e with | some _ => 0 | none => fastExpStepsF env (fastScratchReg sNext) (sNext + 1) e
      baseS + valS + 1
  | .return (.const 0) => 3
  | _ => 0

private theorem fastConstSteps_eq_constStepsFast (w : BitVec 64) :
    fastConstSteps w = constStepsFast w := instSteps_const_eq_fast R_T0 w

private theorem fastExpSteps_eq_F_aux (env : FastEnv) :
    ∀ n, (∀ dst sidx e, sizeOf e ≤ n → fastExpSteps env dst sidx e = fastExpStepsF env dst sidx e) ∧
         (∀ bop nextS es, sizeOf es ≤ n → fastExpOpRestSteps env bop nextS es = fastExpOpRestStepsF env bop nextS es) := by
  have hite : ∀ {α : Type} (b : Bool) (t e : α), (if b then t else e) = (match b with | true => t | false => e) :=
    fun b t e => by cases b <;> rfl
  intro n
  induction n with
  | zero => exact ⟨fun _ _ e he => by cases e <;> simp at he, fun _ _ es hes => by cases es <;> simp at hes⟩
  | succ n ih =>
    have hload1 : ∀ dst sidx (addr : ExpHOL 64), sizeOf addr ≤ n →
        fastExpSteps env dst sidx (.load .one addr) = fastExpStepsF env dst sidx (.load .one addr) := by
      intro dst sidx addr haddr
      have hgen : ∀ (b : ExpHOL 64), sizeOf b ≤ n →
          (match fastExpReg? env b with | some _ => 1 | none => fastExpSteps env dst sidx b + 1) =
          (match fastExpRegFast env b with | some _ => 1 | none => fastExpStepsF env dst sidx b + 1) := by
        intro b hb; rw [fastExpReg_eq_fast]; cases fastExpRegFast env b <;> simp [ih.1 dst sidx b hb]
      cases addr with
      | op bop es =>
        cases bop with
        | add =>
          rcases es with _ | ⟨b, _ | ⟨x, _ | ⟨y, _ | ⟨z, tail⟩⟩⟩⟩
          · exact hgen _ haddr
          · exact hgen _ haddr
          · cases x with
            | const c =>
              conv_lhs => unfold fastExpSteps
              conv_rhs => unfold fastExpStepsF
              cases h : isImm12 c
              · simp [h, ih.1 dst sidx _ haddr]
              · simp only [h, ↓reduceIte]; exact hgen b (by simp at haddr; omega)
            | _ => exact hgen _ haddr
          · cases x with
            | const c1 =>
              cases y with
              | const c2 =>
                conv_lhs => unfold fastExpSteps
                conv_rhs => unfold fastExpStepsF
                cases h : isImm12 (c1 + c2)
                · simp [h, ih.1 dst sidx _ haddr]
                · simp only [h, ↓reduceIte]; exact hgen b (by simp at haddr; omega)
              | _ => exact hgen _ haddr
            | _ => exact hgen _ haddr
          · cases x with
            | const _ => cases y with | const _ => exact hgen _ haddr | _ => exact hgen _ haddr
            | _ => exact hgen _ haddr
        | _ => exact hgen _ haddr
      | _ => exact hgen _ haddr
    have hloadB : ∀ dst sidx (addr : ExpHOL 64), sizeOf addr ≤ n →
        fastExpSteps env dst sidx (.loadByte addr) = fastExpStepsF env dst sidx (.loadByte addr) := by
      intro dst sidx addr haddr
      have hgen : ∀ (b : ExpHOL 64), sizeOf b ≤ n →
          (match fastExpReg? env b with | some _ => 1 | none => fastExpSteps env dst sidx b + 1) =
          (match fastExpRegFast env b with | some _ => 1 | none => fastExpStepsF env dst sidx b + 1) := by
        intro b hb; rw [fastExpReg_eq_fast]; cases fastExpRegFast env b <;> simp [ih.1 dst sidx b hb]
      cases addr with
      | op bop es =>
        cases bop with
        | add =>
          rcases es with _ | ⟨b, _ | ⟨x, _ | ⟨y, _ | ⟨z, tail⟩⟩⟩⟩
          · exact hgen _ haddr
          · exact hgen _ haddr
          · cases x with
            | const c =>
              conv_lhs => unfold fastExpSteps
              conv_rhs => unfold fastExpStepsF
              cases h : isImm12 c
              · simp [h, ih.1 dst sidx _ haddr]
              · simp only [h, ↓reduceIte]; exact hgen b (by simp at haddr; omega)
            | _ => exact hgen _ haddr
          · cases x with
            | const c1 =>
              cases y with
              | const c2 =>
                conv_lhs => unfold fastExpSteps
                conv_rhs => unfold fastExpStepsF
                cases h : isImm12 (c1 + c2)
                · simp [h, ih.1 dst sidx _ haddr]
                · simp only [h, ↓reduceIte]; exact hgen b (by simp at haddr; omega)
              | _ => exact hgen _ haddr
            | _ => exact hgen _ haddr
          · cases x with
            | const _ => cases y with | const _ => exact hgen _ haddr | _ => exact hgen _ haddr
            | _ => exact hgen _ haddr
        | _ => exact hgen _ haddr
      | _ => exact hgen _ haddr
    constructor
    · intro dst sidx e he
      cases e with
      | const w => exact fastConstSteps_eq_constStepsFast w
      | var vk x =>
        cases vk with
        | global => rfl
        | «local» =>
          simp only [fastExpSteps, fastExpStepsF, cbv_fastEnv_lookup]
          cases fastEnvLookupFast env x with
          | none => rfl
          | some s => dsimp only; cases s.reg with | none => rfl | some r => exact hite _ _ _
      | load sh addr => cases sh with | one => exact hload1 dst sidx addr (by simp at he; omega) | _ => rfl
      | loadByte addr => exact hloadB dst sidx addr (by simp at he; omega)
      | shift sh e1 e2 =>
        cases e2 with
        | const k =>
          simp only [fastExpSteps, fastExpStepsF, fastExpReg_eq_fast]
          cases fastExpRegFast env e1 with
          | some _ => rfl
          | none => dsimp only; rw [ih.1 dst sidx e1 (by simp at he; omega)]; rfl
        | _ => rfl
      | op bop es =>
        conv_lhs => unfold fastExpSteps
        conv_rhs => unfold fastExpStepsF
        have hsig := matchSigma_isSome_eq env sidx bop es
        cases hms : matchSigmaSpilled env sidx bop es with
        | some _ => rw [hms] at hsig; simp only [Option.isSome_some] at hsig; rw [← hsig]
        | none =>
          rw [hms] at hsig; simp only [Option.isSome_none] at hsig; rw [← hsig]
          cases es with
          | nil => rfl
          | cons e0 rest =>
            have he0_sz : sizeOf e0 ≤ n := by simp at he; omega
            have hrest_sz : sizeOf rest ≤ n := by simp at he; omega
            clear he hsig hms
            dsimp only
            rw [fastRegMentList_eq_fast]
            have hbody : ∀ acc nextS (rs : List (ExpHOL 64)), sizeOf rs ≤ n →
                (match rs with
                  | [] => fastExpSteps env acc nextS e0
                  | [a] =>
                      match fastExpReg? env e0, fastExpReg? env a with
                      | some _, some _ => 1
                      | some r0, none =>
                          match a with
                          | .const w => if isBinopImmOk bop w then 1 else fastConstSteps w + 1
                          | _ =>
                              if isCommutativeBinOp bop && acc != r0 && !fastRegMentioned env acc a then
                                fastExpSteps env acc nextS a + 1
                              else fastExpSteps env (fastScratchReg nextS) (nextS + 1) a + 1
                      | none, some ra =>
                          if acc != ra && !fastRegMentioned env acc e0 then
                            fastExpSteps env acc nextS e0 + 1
                          else fastExpSteps env (fastScratchReg nextS) (nextS + 1) e0 + 1
                      | none, none => fastExpSteps env acc nextS e0 + fastExpOpRestSteps env bop nextS [a]
                  | a1 :: rest2 =>
                      match fastExpReg? env e0 with
                      | some r0 =>
                          if isCommutativeBinOp bop && acc != r0 && !fastRegMentioned env acc a1 && (fastExpReg? env a1).isNone then
                            fastExpSteps env acc nextS a1 + 1 + fastExpOpRestSteps env bop nextS rest2
                          else fastExpSteps env acc nextS e0 + fastExpOpRestSteps env bop nextS (a1 :: rest2)
                      | none => fastExpSteps env acc nextS e0 + fastExpOpRestSteps env bop nextS (a1 :: rest2)) =
                (match rs with
                  | [] => fastExpStepsF env acc nextS e0
                  | [a] =>
                      match fastExpRegFast env e0, fastExpRegFast env a with
                      | some _, some _ => 1
                      | some r0, none =>
                          match a with
                          | .const w => match isBinopImmOk bop w with | true => 1 | false => constStepsFast w + 1
                          | _ =>
                              match isCommutativeBinOp bop && acc != r0 && !fastRegMentFast env acc a with
                              | true => fastExpStepsF env acc nextS a + 1
                              | false => fastExpStepsF env (fastScratchReg nextS) (nextS + 1) a + 1
                      | none, some ra =>
                          match acc != ra && !fastRegMentFast env acc e0 with
                          | true => fastExpStepsF env acc nextS e0 + 1
                          | false => fastExpStepsF env (fastScratchReg nextS) (nextS + 1) e0 + 1
                      | none, none => fastExpStepsF env acc nextS e0 + fastExpOpRestStepsF env bop nextS [a]
                  | a1 :: rest2 =>
                      match fastExpRegFast env e0 with
                      | some r0 =>
                          match isCommutativeBinOp bop && acc != r0 && !fastRegMentFast env acc a1 && (fastExpRegFast env a1).isNone with
                          | true => fastExpStepsF env acc nextS a1 + 1 + fastExpOpRestStepsF env bop nextS rest2
                          | false => fastExpStepsF env acc nextS e0 + fastExpOpRestStepsF env bop nextS (a1 :: rest2)
                      | none => fastExpStepsF env acc nextS e0 + fastExpOpRestStepsF env bop nextS (a1 :: rest2)) := by
              intro acc nextS rs hrs
              cases rs with
              | nil => exact ih.1 acc nextS e0 he0_sz
              | cons a r2 =>
                cases r2 with
                | nil =>
                  have ha_sz : sizeOf a ≤ n := by simp at hrs; omega
                  dsimp only
                  rw [fastExpReg_eq_fast env e0, fastExpReg_eq_fast env a]
                  cases fastExpRegFast env e0 with
                  | some r0 =>
                    cases fastExpRegFast env a with
                    | some _ => rfl
                    | none =>
                      dsimp only
                      cases a with
                      | const w => dsimp only; rw [fastConstSteps_eq_constStepsFast]; exact hite _ _ _
                      | _ =>
                        dsimp only
                        rw [fastRegMent_eq_fast, ih.1 acc nextS _ ha_sz, ih.1 _ _ _ ha_sz]
                        exact hite _ _ _
                  | none =>
                    cases fastExpRegFast env a with
                    | some ra =>
                      dsimp only
                      rw [fastRegMent_eq_fast, ih.1 acc nextS e0 he0_sz, ih.1 _ _ e0 he0_sz]
                      exact hite _ _ _
                    | none =>
                      dsimp only
                      rw [ih.1 acc nextS e0 he0_sz, ih.2 bop nextS [a] hrs]
                | cons a2 r3 =>
                  dsimp only
                  rw [fastExpReg_eq_fast env e0]
                  cases fastExpRegFast env e0 with
                  | some r0 =>
                    dsimp only
                    rw [fastRegMent_eq_fast, fastExpReg_eq_fast env a,
                      ih.1 acc nextS a (by simp at hrs; omega), ih.1 acc nextS e0 he0_sz,
                      ih.2 bop nextS (a2 :: r3) (by simp at hrs ⊢; omega), ih.2 bop nextS (a :: a2 :: r3) hrs]
                    exact hite _ _ _
                  | none =>
                    dsimp only
                    rw [ih.1 acc nextS e0 he0_sz, ih.2 bop nextS (a :: a2 :: r3) hrs]
            cases fastRegMentListFast env dst rest with
            | true => simp only [Bool.not_true, Bool.false_eq_true, ↓reduceIte]; exact congrArg (· + 1) (hbody (fastScratchReg sidx) (sidx + 1) rest hrest_sz)
            | false => simp only [Bool.not_false, Bool.false_eq_true, ↓reduceIte, Nat.add_zero]; exact hbody dst sidx rest hrest_sz
      | _ => rfl
    · intro bop nextS es hes
      cases es with
      | nil => rfl
      | cons a rest =>
        have ha_sz : sizeOf a ≤ n := by simp at hes; omega
        simp only [fastExpOpRestSteps, fastExpOpRestStepsF, fastExpReg_eq_fast, ih.2 bop nextS rest (by simp at hes; omega)]
        congr 1
        cases fastExpRegFast env a with
        | some _ => rfl
        | none =>
          dsimp only
          cases a with
          | const w => dsimp only; rw [fastConstSteps_eq_constStepsFast]; exact hite _ _ _
          | _ => dsimp only; rw [ih.1 _ _ _ ha_sz]

private theorem fastExpSteps_eq_F (env : FastEnv) (dst sidx : Nat) (e : ExpHOL 64) :
    fastExpSteps env dst sidx e = fastExpStepsF env dst sidx e :=
  (fastExpSteps_eq_F_aux env (sizeOf e)).1 dst sidx e (Nat.le_refl _)

private theorem fastStmtSteps_eq_F_aux :
    ∀ n (p : ProgHOL 64) (env : FastEnv) (nextSlot : Nat),
      sizeOf p ≤ n → fastStmtSteps env nextSlot p = fastStmtStepsF env nextSlot p := by
  intro n
  induction n with
  | zero => intro p _ _ hp; cases p <;> simp at hp
  | succ n ih =>
    intro p env nextSlot hp
    cases p with
    | seq p1 p2 =>
      simp only [fastStmtSteps, fastStmtStepsF,
        ih p1 env nextSlot (by simp at hp; omega), ih p2 env nextSlot (by simp at hp; omega)]
    | dec x sh e body =>
      cases sh with
      | one =>
        simp only [fastStmtSteps, fastStmtStepsF, fastExpSteps_eq_F,
          ih body _ _ (by simp at hp; omega)]; rfl
      | _ => rfl
    | assign vk x e =>
      cases vk with
      | global => rfl
      | «local» =>
        simp only [fastStmtSteps, fastStmtStepsF, cbv_fastEnv_lookup]
        cases fastEnvLookupFast env x with
        | none => rfl
        | some s => dsimp only; cases s.reg <;> simp [fastExpSteps_eq_F]
    | store addr e =>
      simp only [fastStmtSteps, fastStmtStepsF, fastExpReg_eq_fast, fastExpSteps_eq_F]; rfl
    | storeByte addr e =>
      simp only [fastStmtSteps, fastStmtStepsF, fastExpReg_eq_fast, fastExpSteps_eq_F]; rfl
    | «return» e =>
      cases e with
      | const w => rcases w with ⟨⟨_ | _, _⟩⟩ <;> rfl
      | _ => rfl
    | _ => rfl

private theorem fastStmtSteps_eq_F (env : FastEnv) (nextSlot : Nat) (p : ProgHOL 64) :
    fastStmtSteps env nextSlot p = fastStmtStepsF env nextSlot p :=
  fastStmtSteps_eq_F_aux (sizeOf p) p env nextSlot (Nat.le_refl _)

/-- Tail-recursive accumulator version of `fastStmtStepsF` so `cbv` builds an `O(N)`
instead of `O(N^2)` proof term on long right-nested `.seq` chains (`sha256_block`, `sha256_pair`). -/
def fastStmtStepsAcc (acc : Nat) (env : FastEnv) (nextSlot : Nat) : ProgHOL 64 → Nat
  | .seq p1 p2 => fastStmtStepsAcc (acc + fastStmtStepsF env nextSlot p1) env nextSlot p2
  | .dec x .one e body =>
      let off : Int := -8 * ((nextSlot + 1 : Nat) : Int)
      let r? := fastSlotReg nextSlot
      let initS :=
        match r? with
        | some r => fastExpStepsF env r 0 e
        | none => fastExpStepsF env (fastScratchReg 0) 1 e + 1
      let env' : FastEnv := { name := x, fpOffset := off, reg := r? } :: env
      fastStmtStepsAcc (acc + initS) env' (nextSlot + 1) body
  | .assign .local x e =>
      acc + match fastEnvLookupFast env x with
      | some s =>
          match s.reg with
          | some r => fastExpStepsF env r 0 e
          | none => fastExpStepsF env (fastScratchReg 0) 1 e + 1
      | none => 0
  | .store addr e =>
      let (base, _) := splitAddrImm addr
      let baseS := match fastExpRegFast env base with | some _ => 0 | none => fastExpStepsF env (fastScratchReg 0) 1 base
      let sNext := match fastExpRegFast env base with | some _ => 0 | none => 1
      let valS := match fastExpRegFast env e with | some _ => 0 | none => fastExpStepsF env (fastScratchReg sNext) (sNext + 1) e
      acc + (baseS + valS + 1)
  | .storeByte addr e =>
      let (base, _) := splitAddrImm addr
      let baseS := match fastExpRegFast env base with | some _ => 0 | none => fastExpStepsF env (fastScratchReg 0) 1 base
      let sNext := match fastExpRegFast env base with | some _ => 0 | none => 1
      let valS := match fastExpRegFast env e with | some _ => 0 | none => fastExpStepsF env (fastScratchReg sNext) (sNext + 1) e
      acc + (baseS + valS + 1)
  | .return (.const 0) => acc + 3
  | _ => acc

private theorem fastStmtStepsAcc_eq_aux :
    ∀ n (p : ProgHOL 64) (acc : Nat) (env : FastEnv) (nextSlot : Nat),
      sizeOf p ≤ n → fastStmtStepsAcc acc env nextSlot p = acc + fastStmtStepsF env nextSlot p := by
  intro n
  induction n with
  | zero => intro p _ _ _ hp; cases p <;> simp at hp
  | succ n ih =>
    intro p acc env nextSlot hp
    cases p with
    | seq p1 p2 =>
      simp only [fastStmtStepsAcc, fastStmtStepsF,
        ih p2 _ env nextSlot (by simp at hp; omega), Nat.add_assoc]
    | dec x sh e body =>
      cases sh with
      | one =>
        simp only [fastStmtStepsAcc, fastStmtStepsF,
          ih body _ _ _ (by simp at hp; omega), Nat.add_assoc]
      | _ => simp [fastStmtStepsAcc, fastStmtStepsF]
    | assign vk x e =>
      cases vk with
      | global => simp [fastStmtStepsAcc, fastStmtStepsF]
      | «local» => rfl
    | store addr e => rfl
    | storeByte addr e => rfl
    | «return» e =>
      cases e with
      | const w =>
        rcases w with ⟨⟨_ | _, _⟩⟩
        · rfl
        · change acc = acc + 0; omega
      | _ => simp [fastStmtStepsAcc, fastStmtStepsF]
    | _ => simp [fastStmtStepsAcc, fastStmtStepsF]

@[cbv_eval] theorem cbv_fastBodySteps (params : List (MlS × ShapeHOL)) (body : ProgHOL 64) :
    fastBodySteps params body = fastStmtStepsAcc 0 (initFastEnv params) 0 body := by
  rw [fastBodySteps, fastStmtSteps_eq_F, fastStmtStepsAcc_eq_aux (sizeOf body) body 0 _ 0 (Nat.le_refl _), Nat.zero_add]

@[cbv_eval] theorem cbv_fastBodyBytes (params : List (MlS × ShapeHOL)) (body : ProgHOL 64) :
    fastBodyBytes params body = 4 * fastStmtStepsAcc 0 (initFastEnv params) 0 body := by
  unfold fastBodyBytes fastStmtBytes
  rw [fastStmtSteps_eq_F, fastStmtStepsAcc_eq_aux (sizeOf body) body 0 _ 0 (Nat.le_refl _), Nat.zero_add]

mutual
def fastExpOkF (env : FastEnv) (dst sidx : Nat) : ExpHOL 64 → Bool
  | .const _ => fastDstOk dst sidx
  | .var .local x =>
      match fastDstOk dst sidx with
      | false => false
      | true => (fastEnvLookupFast env x).isSome
  | .load .one (.op .add [b, .const c]) =>
      match fastDstOk dst sidx with
      | false => false
      | true =>
          match isImm12 c with
          | true => match fastExpRegFast env b with | some _ => true | none => fastExpOkF env dst sidx b
          | false => fastExpOkF env dst sidx (.op .add [b, .const c])
  | .load .one (.op .add [b, .const c1, .const c2]) =>
      match fastDstOk dst sidx with
      | false => false
      | true =>
          match isImm12 (c1 + c2) with
          | true => match fastExpRegFast env b with | some _ => true | none => fastExpOkF env dst sidx b
          | false => fastExpOkF env dst sidx (.op .add [b, .const c1, .const c2])
  | .load .one addr =>
      match fastDstOk dst sidx with
      | false => false
      | true => match fastExpRegFast env addr with | some _ => true | none => fastExpOkF env dst sidx addr
  | .loadByte (.op .add [b, .const c]) =>
      match fastDstOk dst sidx with
      | false => false
      | true =>
          match isImm12 c with
          | true => match fastExpRegFast env b with | some _ => true | none => fastExpOkF env dst sidx b
          | false => fastExpOkF env dst sidx (.op .add [b, .const c])
  | .loadByte (.op .add [b, .const c1, .const c2]) =>
      match fastDstOk dst sidx with
      | false => false
      | true =>
          match isImm12 (c1 + c2) with
          | true => match fastExpRegFast env b with | some _ => true | none => fastExpOkF env dst sidx b
          | false => fastExpOkF env dst sidx (.op .add [b, .const c1, .const c2])
  | .loadByte addr =>
      match fastDstOk dst sidx with
      | false => false
      | true => match fastExpRegFast env addr with | some _ => true | none => fastExpOkF env dst sidx addr
  | .shift sh e1 (.const k) =>
      match fastDstOk dst sidx && decide (k.toNat < 64) && (sh == .lsl || decide (0 < k.toNat)) with
      | false => false
      | true => match fastExpRegFast env e1 with | some _ => true | none => fastExpOkF env dst sidx e1
  | .op bop es =>
      match fastDstOk dst sidx with
      | false => false
      | true =>
          match matchSigmaFastBool env sidx bop es with
          | true => decide (sidx + 2 < 4)
          | false =>
              match es with
              | [] => false
              | e0 :: rest =>
                  match isCommutativeBinOp bop || decide (rest.length == 1) with
                  | false => false
                  | true =>
                      match fastRegMentListFast env dst rest with
                      | true =>
                          match decide (sidx < 4) with
                          | false => false
                          | true =>
                              let acc := fastScratchReg sidx
                              let nextS := sidx + 1
                              match rest with
                              | [] => fastExpOkF env acc nextS e0
                              | [a] =>
                                  match fastExpRegFast env e0, fastExpRegFast env a with
                                  | some _, some _ => true
                                  | some r0, none =>
                                      match a with
                                      | .const w => match isBinopImmOk bop w with | true => true | false => decide (nextS < 4)
                                      | _ =>
                                          match isCommutativeBinOp bop && acc != r0 && !fastRegMentFast env acc a with
                                          | true => fastExpOkF env acc nextS a
                                          | false =>
                                              match decide (nextS < 4) with
                                              | false => false
                                              | true => fastExpOkF env (fastScratchReg nextS) (nextS + 1) a
                                  | none, some ra =>
                                      match acc != ra && !fastRegMentFast env acc e0 with
                                      | true => fastExpOkF env acc nextS e0
                                      | false =>
                                          match decide (nextS < 4) with
                                          | false => false
                                          | true => fastExpOkF env (fastScratchReg nextS) (nextS + 1) e0
                                  | none, none =>
                                      match fastExpOkF env acc nextS e0 with
                                      | false => false
                                      | true => fastExpOpRestOkF env bop nextS [a]
                              | a1 :: rest2 =>
                                  match fastExpRegFast env e0 with
                                  | some r0 =>
                                      match isCommutativeBinOp bop && acc != r0 && !fastRegMentFast env acc a1 && (fastExpRegFast env a1).isNone with
                                      | true =>
                                          match fastExpOkF env acc nextS a1 with
                                          | false => false
                                          | true => fastExpOpRestOkF env bop nextS rest2
                                      | false =>
                                          match fastExpOkF env acc nextS e0 with
                                          | false => false
                                          | true => fastExpOpRestOkF env bop nextS (a1 :: rest2)
                                  | none =>
                                      match fastExpOkF env acc nextS e0 with
                                      | false => false
                                      | true => fastExpOpRestOkF env bop nextS (a1 :: rest2)
                      | false =>
                          match rest with
                          | [] => fastExpOkF env dst sidx e0
                          | [a] =>
                              match fastExpRegFast env e0, fastExpRegFast env a with
                              | some _, some _ => true
                              | some r0, none =>
                                  match a with
                                  | .const w => match isBinopImmOk bop w with | true => true | false => decide (sidx < 4)
                                  | _ =>
                                      match isCommutativeBinOp bop && dst != r0 && !fastRegMentFast env dst a with
                                      | true => fastExpOkF env dst sidx a
                                      | false =>
                                          match decide (sidx < 4) with
                                          | false => false
                                          | true => fastExpOkF env (fastScratchReg sidx) (sidx + 1) a
                              | none, some ra =>
                                  match dst != ra && !fastRegMentFast env dst e0 with
                                  | true => fastExpOkF env dst sidx e0
                                  | false =>
                                      match decide (sidx < 4) with
                                      | false => false
                                      | true => fastExpOkF env (fastScratchReg sidx) (sidx + 1) e0
                              | none, none =>
                                  match fastExpOkF env dst sidx e0 with
                                  | false => false
                                  | true => fastExpOpRestOkF env bop sidx [a]
                          | a1 :: rest2 =>
                              match fastExpRegFast env e0 with
                              | some r0 =>
                                  match isCommutativeBinOp bop && dst != r0 && !fastRegMentFast env dst a1 && (fastExpRegFast env a1).isNone with
                                  | true =>
                                      match fastExpOkF env dst sidx a1 with
                                      | false => false
                                      | true => fastExpOpRestOkF env bop sidx rest2
                                  | false =>
                                      match fastExpOkF env dst sidx e0 with
                                      | false => false
                                      | true => fastExpOpRestOkF env bop sidx (a1 :: rest2)
                              | none =>
                                  match fastExpOkF env dst sidx e0 with
                                  | false => false
                                  | true => fastExpOpRestOkF env bop sidx (a1 :: rest2)
  | _ => false

def fastExpOpRestOkF (env : FastEnv) (bop : Flapjack.BinOp) (nextS : Nat) : List (ExpHOL 64) → Bool
  | [] => true
  | a :: rest =>
      let okA :=
        match fastExpRegFast env a with
        | some _ => true
        | none =>
            match a with
            | .const w => match isBinopImmOk bop w with | true => true | false => decide (nextS < 4)
            | _ => match decide (nextS < 4) with | false => false | true => fastExpOkF env (fastScratchReg nextS) (nextS + 1) a
      match okA with | false => false | true => fastExpOpRestOkF env bop nextS rest
end

def fastStmtOkF (env : FastEnv) (nextSlot : Nat) : ProgHOL 64 → Bool
  | .seq p1 p2 =>
      match fastStmtOkF env nextSlot p1 with
      | false => false
      | true => fastStmtOkF env nextSlot p2
  | .dec x .one e body =>
      match (fastEnvLookupFast env x).isNone with
      | false => false
      | true =>
          let off : Int := -8 * ((nextSlot + 1 : Nat) : Int)
          let r? := fastSlotReg nextSlot
          let okInit :=
            match r? with
            | some r => fastExpOkF env r 0 e
            | none => fastExpOkF env (fastScratchReg 0) 1 e
          match okInit with
          | false => false
          | true =>
              let env' : FastEnv := { name := x, fpOffset := off, reg := r? } :: env
              fastStmtOkF env' (nextSlot + 1) body
  | .assign .local x e =>
      match fastEnvLookupFast env x with
      | some s =>
          match s.reg with
          | some r => fastExpOkF env r 0 e
          | none => fastExpOkF env (fastScratchReg 0) 1 e
      | none => false
  | .store addr e =>
      let (base, _) := splitAddrImm addr
      let okBase := match fastExpRegFast env base with | some _ => true | none => fastExpOkF env (fastScratchReg 0) 1 base
      match okBase with
      | false => false
      | true =>
          let sNext := match fastExpRegFast env base with | some _ => 0 | none => 1
          match fastExpRegFast env e with | some _ => true | none => fastExpOkF env (fastScratchReg sNext) (sNext + 1) e
  | .storeByte addr e =>
      let (base, _) := splitAddrImm addr
      let okBase := match fastExpRegFast env base with | some _ => true | none => fastExpOkF env (fastScratchReg 0) 1 base
      match okBase with
      | false => false
      | true =>
          let sNext := match fastExpRegFast env base with | some _ => 0 | none => 1
          match fastExpRegFast env e with | some _ => true | none => fastExpOkF env (fastScratchReg sNext) (sNext + 1) e
  | .return (.const 0) => true
  | _ => false

private theorem fastEnv_not_any_eq_isNone (env : FastEnv) (x : MlS) :
    (!env.any (fun s => s.name == x)) = (fastEnvLookupFast env x).isNone := by
  induction env with
  | nil => rfl
  | cons s rest ih =>
    simp only [List.any_cons, fastEnvLookupFast]
    rw [cbv_mls_beq]
    cases mlsEqFast s.name x
    · simpa [Bool.false_or] using ih
    · rfl

private theorem fastExpOk_eq_F_aux (env : FastEnv) :
    ∀ n, (∀ dst sidx e, sizeOf e ≤ n → fastExpOk env dst sidx e = fastExpOkF env dst sidx e) ∧
         (∀ bop nextS es, sizeOf es ≤ n → fastExpOpRestOk env bop nextS es = fastExpOpRestOkF env bop nextS es) := by
  have hite : ∀ {α : Type} (b : Bool) (t e : α), (if b then t else e) = (match b with | true => t | false => e) :=
    fun b t e => by cases b <;> rfl
  have hand : ∀ (a b : Bool), (a && b) = (match a with | false => false | true => b) :=
    fun a b => by cases a <;> rfl
  intro n
  induction n with
  | zero => exact ⟨fun _ _ e he => by cases e <;> simp at he, fun _ _ es hes => by cases es <;> simp at hes⟩
  | succ n ih =>
    have hload1 : ∀ dst sidx (addr : ExpHOL 64), sizeOf addr ≤ n →
        fastExpOk env dst sidx (.load .one addr) = fastExpOkF env dst sidx (.load .one addr) := by
      intro dst sidx addr haddr
      have hgen : ∀ (b : ExpHOL 64), sizeOf b ≤ n →
          (fastDstOk dst sidx && match fastExpReg? env b with | some _ => true | none => fastExpOk env dst sidx b) =
          (match fastDstOk dst sidx with | false => false | true => match fastExpRegFast env b with | some _ => true | none => fastExpOkF env dst sidx b) := by
        intro b hb; rw [hand, fastExpReg_eq_fast]; cases fastDstOk dst sidx <;> try rfl
        cases fastExpRegFast env b <;> simp [ih.1 dst sidx b hb]
      cases addr with
      | op bop es =>
        cases bop with
        | add =>
          rcases es with _ | ⟨b, _ | ⟨x, _ | ⟨y, _ | ⟨z, tail⟩⟩⟩⟩
          · exact hgen _ haddr
          · exact hgen _ haddr
          · cases x with
            | const c =>
              conv_lhs => unfold fastExpOk
              conv_rhs => unfold fastExpOkF
              rw [hand]; cases fastDstOk dst sidx <;> try rfl
              cases h : isImm12 c
              · simp [h, ih.1 dst sidx _ haddr]
              · simp only [h, ↓reduceIte, fastExpReg_eq_fast]
                cases fastExpRegFast env b <;> simp [ih.1 dst sidx b (by simp at haddr; omega)]
            | _ => exact hgen _ haddr
          · cases x with
            | const c1 =>
              cases y with
              | const c2 =>
                conv_lhs => unfold fastExpOk
                conv_rhs => unfold fastExpOkF
                rw [hand]; cases fastDstOk dst sidx <;> try rfl
                cases h : isImm12 (c1 + c2)
                · simp [h, ih.1 dst sidx _ haddr]
                · simp only [h, ↓reduceIte, fastExpReg_eq_fast]
                  cases fastExpRegFast env b <;> simp [ih.1 dst sidx b (by simp at haddr; omega)]
              | _ => exact hgen _ haddr
            | _ => exact hgen _ haddr
          · cases x with
            | const _ => cases y with | const _ => exact hgen _ haddr | _ => exact hgen _ haddr
            | _ => exact hgen _ haddr
        | _ => exact hgen _ haddr
      | _ => exact hgen _ haddr
    have hloadB : ∀ dst sidx (addr : ExpHOL 64), sizeOf addr ≤ n →
        fastExpOk env dst sidx (.loadByte addr) = fastExpOkF env dst sidx (.loadByte addr) := by
      intro dst sidx addr haddr
      have hgen : ∀ (b : ExpHOL 64), sizeOf b ≤ n →
          (fastDstOk dst sidx && match fastExpReg? env b with | some _ => true | none => fastExpOk env dst sidx b) =
          (match fastDstOk dst sidx with | false => false | true => match fastExpRegFast env b with | some _ => true | none => fastExpOkF env dst sidx b) := by
        intro b hb; rw [hand, fastExpReg_eq_fast]; cases fastDstOk dst sidx <;> try rfl
        cases fastExpRegFast env b <;> simp [ih.1 dst sidx b hb]
      cases addr with
      | op bop es =>
        cases bop with
        | add =>
          rcases es with _ | ⟨b, _ | ⟨x, _ | ⟨y, _ | ⟨z, tail⟩⟩⟩⟩
          · exact hgen _ haddr
          · exact hgen _ haddr
          · cases x with
            | const c =>
              conv_lhs => unfold fastExpOk
              conv_rhs => unfold fastExpOkF
              rw [hand]; cases fastDstOk dst sidx <;> try rfl
              cases h : isImm12 c
              · simp [h, ih.1 dst sidx _ haddr]
              · simp only [h, ↓reduceIte, fastExpReg_eq_fast]
                cases fastExpRegFast env b <;> simp [ih.1 dst sidx b (by simp at haddr; omega)]
            | _ => exact hgen _ haddr
          · cases x with
            | const c1 =>
              cases y with
              | const c2 =>
                conv_lhs => unfold fastExpOk
                conv_rhs => unfold fastExpOkF
                rw [hand]; cases fastDstOk dst sidx <;> try rfl
                cases h : isImm12 (c1 + c2)
                · simp [h, ih.1 dst sidx _ haddr]
                · simp only [h, ↓reduceIte, fastExpReg_eq_fast]
                  cases fastExpRegFast env b <;> simp [ih.1 dst sidx b (by simp at haddr; omega)]
              | _ => exact hgen _ haddr
            | _ => exact hgen _ haddr
          · cases x with
            | const _ => cases y with | const _ => exact hgen _ haddr | _ => exact hgen _ haddr
            | _ => exact hgen _ haddr
        | _ => exact hgen _ haddr
      | _ => exact hgen _ haddr
    constructor
    · intro dst sidx e he
      cases e with
      | const _ => rfl
      | var vk x =>
        cases vk with
        | global => rfl
        | «local» => simp only [fastExpOk, fastExpOkF, cbv_fastEnv_lookup, hand]
      | load sh addr => cases sh with | one => exact hload1 dst sidx addr (by simp at he; omega) | _ => rfl
      | loadByte addr => exact hloadB dst sidx addr (by simp at he; omega)
      | shift sh e1 e2 =>
        cases e2 with
        | const k =>
          simp only [fastExpOk, fastExpOkF, fastExpReg_eq_fast, hand]
          rw [ih.1 dst sidx e1 (by simp at he; omega)]; rfl
        | _ => rfl
      | op bop es =>
        conv_lhs => unfold fastExpOk
        conv_rhs => unfold fastExpOkF
        rw [hand]; cases fastDstOk dst sidx <;> try rfl
        have hsig := matchSigma_isSome_eq env sidx bop es
        cases hms : matchSigmaSpilled env sidx bop es with
        | some _ => rw [hms] at hsig; simp only [Option.isSome_some] at hsig; rw [← hsig]
        | none =>
          rw [hms] at hsig; simp only [Option.isSome_none] at hsig; rw [← hsig]
          cases es with
          | nil => rfl
          | cons e0 rest =>
            have he0_sz : sizeOf e0 ≤ n := by simp at he; omega
            have hrest_sz : sizeOf rest ≤ n := by simp at he; omega
            clear he hsig hms
            dsimp only
            rw [hand]; cases (isCommutativeBinOp bop || decide (rest.length == 1)) <;> try rfl
            rw [fastRegMentList_eq_fast]
            have hbody : ∀ acc nextS (rs : List (ExpHOL 64)), sizeOf rs ≤ n →
                (match rs with
                  | [] => fastExpOk env acc nextS e0
                  | [a] =>
                      match fastExpReg? env e0, fastExpReg? env a with
                      | some _, some _ => true
                      | some r0, none =>
                          match a with
                          | .const w => if isBinopImmOk bop w then true else decide (nextS < 4)
                          | _ =>
                              if isCommutativeBinOp bop && acc != r0 && !fastRegMentioned env acc a then
                                fastExpOk env acc nextS a
                              else decide (nextS < 4) && fastExpOk env (fastScratchReg nextS) (nextS + 1) a
                      | none, some ra =>
                          if acc != ra && !fastRegMentioned env acc e0 then
                            fastExpOk env acc nextS e0
                          else decide (nextS < 4) && fastExpOk env (fastScratchReg nextS) (nextS + 1) e0
                      | none, none => fastExpOk env acc nextS e0 && fastExpOpRestOk env bop nextS [a]
                  | a1 :: rest2 =>
                      match fastExpReg? env e0 with
                      | some r0 =>
                          if isCommutativeBinOp bop && acc != r0 && !fastRegMentioned env acc a1 && (fastExpReg? env a1).isNone then
                            fastExpOk env acc nextS a1 && fastExpOpRestOk env bop nextS rest2
                          else fastExpOk env acc nextS e0 && fastExpOpRestOk env bop nextS (a1 :: rest2)
                      | none => fastExpOk env acc nextS e0 && fastExpOpRestOk env bop nextS (a1 :: rest2)) =
                (match rs with
                  | [] => fastExpOkF env acc nextS e0
                  | [a] =>
                      match fastExpRegFast env e0, fastExpRegFast env a with
                      | some _, some _ => true
                      | some r0, none =>
                          match a with
                          | .const w => match isBinopImmOk bop w with | true => true | false => decide (nextS < 4)
                          | _ =>
                              match isCommutativeBinOp bop && acc != r0 && !fastRegMentFast env acc a with
                              | true => fastExpOkF env acc nextS a
                              | false => match decide (nextS < 4) with | false => false | true => fastExpOkF env (fastScratchReg nextS) (nextS + 1) a
                      | none, some ra =>
                          match acc != ra && !fastRegMentFast env acc e0 with
                          | true => fastExpOkF env acc nextS e0
                          | false => match decide (nextS < 4) with | false => false | true => fastExpOkF env (fastScratchReg nextS) (nextS + 1) e0
                      | none, none => match fastExpOkF env acc nextS e0 with | false => false | true => fastExpOpRestOkF env bop nextS [a]
                  | a1 :: rest2 =>
                      match fastExpRegFast env e0 with
                      | some r0 =>
                          match isCommutativeBinOp bop && acc != r0 && !fastRegMentFast env acc a1 && (fastExpRegFast env a1).isNone with
                          | true => match fastExpOkF env acc nextS a1 with | false => false | true => fastExpOpRestOkF env bop nextS rest2
                          | false => match fastExpOkF env acc nextS e0 with | false => false | true => fastExpOpRestOkF env bop nextS (a1 :: rest2)
                      | none => match fastExpOkF env acc nextS e0 with | false => false | true => fastExpOpRestOkF env bop nextS (a1 :: rest2)) := by
              intro acc nextS rs hrs
              cases rs with
              | nil => exact ih.1 acc nextS e0 he0_sz
              | cons a r2 =>
                cases r2 with
                | nil =>
                  have ha_sz : sizeOf a ≤ n := by simp at hrs; omega
                  dsimp only
                  rw [fastExpReg_eq_fast env e0, fastExpReg_eq_fast env a]
                  cases fastExpRegFast env e0 with
                  | some r0 =>
                    cases fastExpRegFast env a with
                    | some _ => rfl
                    | none =>
                      dsimp only
                      cases a with
                      | const w => dsimp only; exact hite _ _ _
                      | _ =>
                        dsimp only
                        rw [fastRegMent_eq_fast, ih.1 acc nextS _ ha_sz, ih.1 _ _ _ ha_sz, hand]
                        exact hite _ _ _
                  | none =>
                    cases fastExpRegFast env a with
                    | some ra =>
                      dsimp only
                      rw [fastRegMent_eq_fast, ih.1 acc nextS e0 he0_sz, ih.1 _ _ e0 he0_sz, hand]
                      exact hite _ _ _
                    | none =>
                      dsimp only
                      rw [ih.1 acc nextS e0 he0_sz, ih.2 bop nextS [a] hrs, hand]
                | cons a2 r3 =>
                  dsimp only
                  rw [fastExpReg_eq_fast env e0]
                  cases fastExpRegFast env e0 with
                  | some r0 =>
                    dsimp only
                    rw [fastRegMent_eq_fast, fastExpReg_eq_fast env a,
                      ih.1 acc nextS a (by simp at hrs; omega), ih.1 acc nextS e0 he0_sz,
                      ih.2 bop nextS (a2 :: r3) (by simp at hrs ⊢; omega), ih.2 bop nextS (a :: a2 :: r3) hrs,
                      hand, hand]
                    exact hite _ _ _
                  | none =>
                    dsimp only
                    rw [ih.1 acc nextS e0 he0_sz, ih.2 bop nextS (a :: a2 :: r3) hrs, hand]
            cases fastRegMentListFast env dst rest with
            | true =>
              simp only [Bool.not_true, Bool.false_or, Bool.false_eq_true, ↓reduceIte, hand]
              cases decide (sidx < 4) <;> try rfl
              exact hbody (fastScratchReg sidx) (sidx + 1) rest hrest_sz
            | false =>
              simp only [Bool.not_false, Bool.true_or, Bool.true_and, ↓reduceIte]
              exact hbody dst sidx rest hrest_sz
      | _ => rfl
    · intro bop nextS es hes
      cases es with
      | nil => rfl
      | cons a rest =>
        have ha_sz : sizeOf a ≤ n := by simp at hes; omega
        simp only [fastExpOpRestOk, fastExpOpRestOkF, fastExpReg_eq_fast, ih.2 bop nextS rest (by simp at hes; omega), hand]
        congr 1
        cases fastExpRegFast env a with
        | some _ => rfl
        | none =>
          dsimp only
          cases a with
          | const w => dsimp only; exact hite _ _ _
          | _ => dsimp only; rw [ih.1 _ _ _ ha_sz]

private theorem fastExpOk_eq_F (env : FastEnv) (dst sidx : Nat) (e : ExpHOL 64) :
    fastExpOk env dst sidx e = fastExpOkF env dst sidx e :=
  (fastExpOk_eq_F_aux env (sizeOf e)).1 dst sidx e (Nat.le_refl _)

private theorem fastStmtOk_eq_F_aux :
    ∀ n (p : ProgHOL 64) (env : FastEnv) (nextSlot : Nat),
      sizeOf p ≤ n → fastStmtOk env nextSlot p = fastStmtOkF env nextSlot p := by
  have hand : ∀ (a b : Bool), (a && b) = (match a with | false => false | true => b) :=
    fun a b => by cases a <;> rfl
  intro n
  induction n with
  | zero => intro p _ _ hp; cases p <;> simp at hp
  | succ n ih =>
    intro p env nextSlot hp
    cases p with
    | seq p1 p2 =>
      simp only [fastStmtOk, fastStmtOkF,
        ih p1 env nextSlot (by simp at hp; omega), ih p2 env nextSlot (by simp at hp; omega), hand]
    | dec x sh e body =>
      cases sh with
      | one =>
        simp only [fastStmtOk, fastStmtOkF, fastEnv_not_any_eq_isNone, fastExpOk_eq_F,
          ih body _ _ (by simp at hp; omega), hand]
        cases (fastEnvLookupFast env x).isNone <;> rfl
      | _ => rfl
    | assign vk x e =>
      cases vk with
      | global => rfl
      | «local» =>
        simp only [fastStmtOk, fastStmtOkF, cbv_fastEnv_lookup]
        cases fastEnvLookupFast env x with
        | none => rfl
        | some s => dsimp only; cases s.reg <;> simp [fastExpOk_eq_F]
    | store addr e =>
      simp only [fastStmtOk, fastStmtOkF, fastExpReg_eq_fast, fastExpOk_eq_F, hand]; rfl
    | storeByte addr e =>
      simp only [fastStmtOk, fastStmtOkF, fastExpReg_eq_fast, fastExpOk_eq_F, hand]; rfl
    | «return» e =>
      cases e with
      | const w => rcases w with ⟨⟨_ | _, _⟩⟩ <;> rfl
      | _ => rfl
    | _ => rfl

private theorem fastStmtOk_eq_F (env : FastEnv) (nextSlot : Nat) (p : ProgHOL 64) :
    fastStmtOk env nextSlot p = fastStmtOkF env nextSlot p :=
  fastStmtOk_eq_F_aux (sizeOf p) p env nextSlot (Nat.le_refl _)

@[cbv_eval] theorem cbv_canFastLeaf (params : List (MlS × ShapeHOL)) (body : ProgHOL 64) :
    canFastLeaf params body =
      match decide (24 ≤ countFrameWords 0 body) with
      | false => false
      | true =>
        match params.all (fun p => isOneShape p.2) with
        | false => false
        | true => fastStmtOkF (initFastEnv params) 0 body := by
  unfold canFastLeaf
  rw [fastStmtOk_eq_F]
  cases decide (24 ≤ countFrameWords 0 body) <;> cases params.all (fun p => isOneShape p.2) <;> rfl

section FastSimprocs
open Lean Meta Sym Meta.Tactic.Cbv

private def getMlsBytes? (e : Expr) : Option (Array Nat) := do
  let_expr Flapjack.Basis.Pure.MlString.MlString.implode bytes := e | none
  let elems ← getListLitElems bytes
  let mut out : Array Nat := #[]
  for b in elems do
    let v ← Sym.getBitVecValue? b
    if v.n != 8 then none
    out := out.push v.val.toNat
  return out

cbv_simproc cbv_eval evalMlsEqFast
    (InitECandidate.Solver.PanDirect.mlsEqFast _ _) := fun e => do
  let_expr InitECandidate.Solver.PanDirect.mlsEqFast a b := e | return .rfl
  let some ab := getMlsBytes? a | return .rfl
  let some bb := getMlsBytes? b | return .rfl
  let res ← Sym.share (mkConst (if ab == bb then ``Bool.true else ``Bool.false))
  return .step res (← Sym.mkEqRefl res) (done := true)

cbv_simproc cbv_eval evalLocalEnvLookupFast
    (InitECandidate.Solver.PanDirect.localEnvLookupFast _ _) := fun e => do
  let_expr InitECandidate.Solver.PanDirect.localEnvLookupFast env x := e | return .rfl
  let some xb := getMlsBytes? x | return .rfl
  let some slots := getListLitElems env | return .rfl
  let slotTy ← Sym.share (mkConst ``InitECandidate.Solver.PanDirect.LocalSlot)
  for slot in slots do
    let_expr InitECandidate.Solver.PanDirect.LocalSlot.mk nm _ _ := slot | return .rfl
    let some nmb := getMlsBytes? nm | return .rfl
    if nmb == xb then
      let res ← Sym.share (mkApp2 (mkConst ``Option.some [Level.zero]) slotTy slot)
      return .step res (← Sym.mkEqRefl res) (done := true)
  let res ← Sym.share (mkApp (mkConst ``Option.none [Level.zero]) slotTy)
  return .step res (← Sym.mkEqRefl res) (done := true)

cbv_simproc cbv_eval evalFastEnvLookupFast
    (InitECandidate.Solver.PanDirect.fastEnvLookupFast _ _) := fun e => do
  let_expr InitECandidate.Solver.PanDirect.fastEnvLookupFast env x := e | return .rfl
  let some xb := getMlsBytes? x | return .rfl
  let some slots := getListLitElems env | return .rfl
  let slotTy ← Sym.share (mkConst ``InitECandidate.Solver.PanDirect.FastSlot)
  for slot in slots do
    let_expr InitECandidate.Solver.PanDirect.FastSlot.mk nm _ _ := slot | return .rfl
    let some nmb := getMlsBytes? nm | return .rfl
    if nmb == xb then
      let res ← Sym.share (mkApp2 (mkConst ``Option.some [Level.zero]) slotTy slot)
      return .step res (← Sym.mkEqRefl res) (done := true)
  let res ← Sym.share (mkApp (mkConst ``Option.none [Level.zero]) slotTy)
  return .step res (← Sym.mkEqRefl res) (done := true)
private def parseMlsExpr? (e : Expr) : Option MlS := do
  let bs ← getMlsBytes? e
  return .implode (bs.toList.map fun n => BitVec.ofNat 8 n)

private partial def parseShapeExpr? (e : Expr) : Option ShapeHOL :=
  match e with
  | .const ``Flapjack.Pancake.PanLang.ShapeHOL.one _ => some .one
  | _ =>
    if e.isAppOfArity ``Flapjack.Pancake.PanLang.ShapeHOL.comb 1 then do
      let elems ← getListLitElems e.appArg!
      let shs ← elems.mapM parseShapeExpr?
      return .comb shs.toList
    else if e.isAppOfArity ``Flapjack.Pancake.PanLang.ShapeHOL.named 1 then do
      let nm ← parseMlsExpr? e.appArg!
      return .named nm
    else none

private def parseIntExpr? (e : Expr) : Option Int :=
  let fn := e.getAppFn
  let args := e.getAppArgs
  match fn with
  | .const ``Int.ofNat _ =>
      if h : args.size = 1 then do
        let n ← Sym.getNatValue? args[0]
        return (n : Int)
      else none
  | .const ``Int.negSucc _ =>
      if h : args.size = 1 then do
        let n ← Sym.getNatValue? args[0]
        return Int.negSucc n
      else none
  | _ => none

private def parseEnvExpr? (e : Expr) : Option LocalEnv := do
  let slots ← getListLitElems e
  let parsed ← slots.mapM fun slot => do
    let_expr InitECandidate.Solver.PanDirect.LocalSlot.mk nm sh off := slot | none
    let nm' ← parseMlsExpr? nm
    let sh' ← parseShapeExpr? sh
    let off' ← parseIntExpr? off
    return LocalSlot.mk nm' sh' off'
  return parsed.toList

private def parseBinOpExpr? (e : Expr) : Option Flapjack.BinOp :=
  match e with
  | .const ``Flapjack.BinOp.add _ => some .add
  | .const ``Flapjack.BinOp.sub _ => some .sub
  | .const ``Flapjack.BinOp.and _ => some .and
  | .const ``Flapjack.BinOp.or _ => some .or
  | .const ``Flapjack.BinOp.xor _ => some .xor
  | _ => none

private def parseShiftExpr? (e : Expr) : Option Flapjack.Shift :=
  match e with
  | .const ``Flapjack.Shift.lsl _ => some .lsl
  | .const ``Flapjack.Shift.lsr _ => some .lsr
  | .const ``Flapjack.Shift.asr _ => some .asr
  | .const ``Flapjack.Shift.ror _ => some .ror
  | _ => none

private def parseCmpExpr? (e : Expr) : Option Cmp :=
  match e with
  | .const ``Flapjack.Cmp.equal _ => some .equal
  | .const ``Flapjack.Cmp.lower _ => some .lower
  | .const ``Flapjack.Cmp.less _ => some .less
  | .const ``Flapjack.Cmp.test _ => some .test
  | .const ``Flapjack.Cmp.notEqual _ => some .notEqual
  | .const ``Flapjack.Cmp.notLower _ => some .notLower
  | .const ``Flapjack.Cmp.notLess _ => some .notLess
  | .const ``Flapjack.Cmp.notTest _ => some .notTest
  | _ => none

private def parseVarKindExpr? (e : Expr) : Option VarKind :=
  match e with
  | .const ``VarKind.local _ => some .local
  | .const ``VarKind.global _ => some .global
  | _ => none

private partial def parseExpExpr? (allowGlobal : Bool) (e : Expr) : Option (ExpHOL 64) :=
  let fn := e.getAppFn
  let args := e.getAppArgs
  match fn with
  | .const ``Flapjack.Pancake.PanLang.ExpHOL.const _ =>
      if h : args.size = 3 then do
        let v ← Sym.getBitVecValue? args[2]
        if v.n != 64 then none
        return .const (BitVec.ofNat 64 v.val.toNat)
      else none
  | .const ``Flapjack.Pancake.PanLang.ExpHOL.var _ =>
      if h : args.size = 4 then do
        let vk ← parseVarKindExpr? args[2]
        if !allowGlobal && vk == .global then none
        let nm ← parseMlsExpr? args[3]
        return .var vk nm
      else none
  | .const ``Flapjack.Pancake.PanLang.ExpHOL.baseAddr _ => some .baseAddr
  | .const ``Flapjack.Pancake.PanLang.ExpHOL.topAddr _ => some .topAddr
  | .const ``Flapjack.Pancake.PanLang.ExpHOL.bytesInWord _ => some .bytesInWord
  | .const ``Flapjack.Pancake.PanLang.ExpHOL.rstruct _ =>
      if h : args.size = 3 then do
        let elems ← getListLitElems args[2]
        let es ← elems.mapM (parseExpExpr? allowGlobal)
        return .rstruct es.toList
      else none
  | .const ``Flapjack.Pancake.PanLang.ExpHOL.rfield _ =>
      if h : args.size = 4 then do
        let fi ← Sym.getNatValue? args[2]
        let inner ← parseExpExpr? allowGlobal args[3]
        return .rfield fi inner
      else none
  | .const ``Flapjack.Pancake.PanLang.ExpHOL.load _ =>
      if h : args.size = 4 then do
        let sh ← parseShapeExpr? args[2]
        let a ← parseExpExpr? allowGlobal args[3]
        return .load sh a
      else none
  | .const ``Flapjack.Pancake.PanLang.ExpHOL.loadByte _ =>
      if h : args.size = 3 then do
        let a ← parseExpExpr? allowGlobal args[2]
        return .loadByte a
      else none
  | .const ``Flapjack.Pancake.PanLang.ExpHOL.load32 _ =>
      if h : args.size = 3 then do
        let a ← parseExpExpr? allowGlobal args[2]
        return .load32 a
      else none
  | .const ``Flapjack.Pancake.PanLang.ExpHOL.op _ =>
      if h : args.size = 4 then do
        let bop ← parseBinOpExpr? args[2]
        let elems ← getListLitElems args[3]
        let es ← elems.mapM (parseExpExpr? allowGlobal)
        return .op bop es.toList
      else none
  | .const ``Flapjack.Pancake.PanLang.ExpHOL.panop _ =>
      if h : args.size = 4 then do
        match args[2] with
        | .const ``PanOp.mul _ =>
            let elems ← getListLitElems args[3]
            let es ← elems.mapM (parseExpExpr? allowGlobal)
            return .panop .mul es.toList
        | _ => none
      else none
  | .const ``Flapjack.Pancake.PanLang.ExpHOL.shift _ =>
      if h : args.size = 5 then do
        let sh ← parseShiftExpr? args[2]
        let e1 ← parseExpExpr? allowGlobal args[3]
        let e2 ← parseExpExpr? allowGlobal args[4]
        return .shift sh e1 e2
      else none
  | .const ``Flapjack.Pancake.PanLang.ExpHOL.cmp _ =>
      if h : args.size = 5 then do
        let c ← parseCmpExpr? args[2]
        let e1 ← parseExpExpr? allowGlobal args[3]
        let e2 ← parseExpExpr? allowGlobal args[4]
        return .cmp c e1 e2
      else none
  | _ => none

cbv_simproc cbv_eval evalCanCompileWordFast
    (InitECandidate.Solver.PanDirect.canCompileWordFast _ _ _) := fun e => do
  let_expr InitECandidate.Solver.PanDirect.canCompileWordFast envE idxE expE := e | return .rfl
  let some env := parseEnvExpr? envE | return .rfl
  let some idx := Sym.getNatValue? idxE | return .rfl
  let some exp := parseExpExpr? true expE | return .rfl
  let b := canCompileWordFast env idx exp
  let res ← Sym.share (mkConst (if b then ``Bool.true else ``Bool.false))
  return .step res (← Sym.mkEqRefl res) (done := true)

private def dummyLayoutNoGlobals : ProgLayout :=
  { anchorPc := bootstrapAnchorPc, globals := [], exns := [], fns := [] }

cbv_simproc cbv_eval evalWordStepsFast
    (InitECandidate.Solver.PanDirect.wordStepsFast _ _ _) := fun e => do
  let_expr InitECandidate.Solver.PanDirect.wordStepsFast _ envE expE := e | return .rfl
  let some env := parseEnvExpr? envE | return .rfl
  let some exp := parseExpExpr? false expE | return .rfl
  let n := wordStepsFast dummyLayoutNoGlobals env exp
  let res ← Sym.share (toExpr n)
  return .step res (← Sym.mkEqRefl res) (done := true)
end FastSimprocs

@[cbv_eval] theorem cbv_listIdxOf_mls_nil (x : MlS) :
    listIdxOf x ([] : List MlS) = none := rfl

@[cbv_eval] theorem cbv_listIdxOf_mls_cons (x y : MlS) (ys : List MlS) :
    listIdxOf x (y :: ys) = if x == y then some 0 else (listIdxOf x ys).map (· + 1) := by
  conv => lhs; unfold listIdxOf
  by_cases h : x = y
  · rw [if_pos h, if_pos ((mls_beq_iff_eq x y).mpr h)]
  · rw [if_neg h, if_neg (fun hb => h ((mls_beq_iff_eq x y).mp hb))]

/-! ## Fast layout decomposition & sharding helpers -/

/-- Expose `assignPcsFn` publicly for chunked `buildLayout` proofs. -/
def assignPcsPublic (L0 : ProgLayout) (pc : Nat) :
    List (MlS × List (MlS × ShapeHOL) × ProgHOL 64 × ShapeHOL) → List FnMeta
  | [] => []
  | (name, params, body, retSh) :: rest =>
      let fw := countFrameWords 0 body
      let bBytes := fnBodyBytes L0 params body
      let fnTotal := prologueBytes fw + bBytes + epilogueBytes
      let m : FnMeta :=
        { name := name, entryPc := pc, params := params, returnShape := retSh,
          frameWords := fw, bodyBytes := bBytes, bodySteps := 0 }
      m :: assignPcsPublic L0 (pc + fnTotal) rest

def nextPcAfter (L0 : ProgLayout) (pc : Nat) :
    List (MlS × List (MlS × ShapeHOL) × ProgHOL 64 × ShapeHOL) → Nat
  | [] => pc
  | (_, params, body, _) :: rest =>
      let fw := countFrameWords 0 body
      let bBytes := fnBodyBytes L0 params body
      nextPcAfter L0 (pc + (prologueBytes fw + bBytes + epilogueBytes)) rest

theorem assignPcsPublic_append (L0 : ProgLayout) (pc : Nat)
    (xs ys : List (MlS × List (MlS × ShapeHOL) × ProgHOL 64 × ShapeHOL)) :
    assignPcsPublic L0 pc (xs ++ ys) =
      assignPcsPublic L0 pc xs ++ assignPcsPublic L0 (nextPcAfter L0 pc xs) ys := by
  induction xs generalizing pc with
  | nil => rfl
  | cons x rest ih =>
    rcases x with ⟨nm, ps, bd, rs⟩
    simp only [List.cons_append, assignPcsPublic, nextPcAfter, ih]

def buildLayoutL0Public (decls : List (DeclHOL 64)) : ProgLayout :=
  let globs := extractGlobals decls
  let exns := extractExns decls
  let cchains := extractConstChains decls
  let fns := extractFunctions decls
  let dummyMetas := fns.map fun (name, params, body, retSh) =>
    { name := name, entryPc := 0, params := params, returnShape := retSh,
      frameWords := countFrameWords 0 body, bodyBytes := 0, bodySteps := 0 }
  { anchorPc := bootstrapAnchorPc, globals := globs, exns := exns,
    constChains := cchains, fns := dummyMetas }

theorem buildLayout_eq_assignPcsPublic (decls : List (DeclHOL 64)) :
    buildLayout decls =
      { buildLayoutL0Public decls with
        fns := assignPcsPublic (buildLayoutL0Public decls)
          (buildLayoutL0Public decls).codeStartPc (extractFunctions decls) } := by
  dsimp only [buildLayout, buildLayoutL0Public]
  congr 1
  suffices h : ∀ (pc : Nat) (fs : List (MlS × List (MlS × ShapeHOL) × ProgHOL 64 × ShapeHOL)),
      buildLayout.assignPcs (buildLayoutL0Public decls) pc fs =
        assignPcsPublic (buildLayoutL0Public decls) pc fs from h _ _
  intro pc fs
  induction fs generalizing pc with
  | nil => rfl
  | cons f rest ih =>
    rcases f with ⟨nm, ps, bd, rs⟩
    simp only [buildLayout.assignPcs, assignPcsPublic]
    congr 1
    exact ih _

/-! ## O(log N) Verified BST for `ProgLayout.lookupFn` (`FnTree`) -/

open InitE.MetadataComputation

inductive FnTree where
  | leaf
  | node (fp : Nat) (m : FnMeta) (l r : FnTree)

def FnTree.lookup (nm : MlS) (k : Nat) : FnTree → Option FnMeta
  | .leaf => none
  | .node fp m l r =>
      if k == fp then (if m.name == nm then some m else none)
      else if k < fp then l.lookup nm k
      else r.lookup nm k

def FnTree.toList : FnTree → List FnMeta
  | .leaf => []
  | .node _ m l r => l.toList ++ [m] ++ r.toList

def FnTree.wf (lo hi : Option Nat) : FnTree → Bool
  | .leaf => true
  | .node fp m l r =>
      (nameFingerprint m.name == fp) &&
      (match lo with | none => true | some a => decide (a < fp)) &&
      (match hi with | none => true | some b => decide (fp < b)) &&
      l.wf lo (some fp) &&
      r.wf (some fp) hi

private theorem FnTree.mem_bounds {t : FnTree} {lo hi : Option Nat}
    (hwf : t.wf lo hi = true) {m : FnMeta} (hm : m ∈ t.toList) :
    (∀ a, lo = some a → a < nameFingerprint m.name) ∧
    (∀ b, hi = some b → nameFingerprint m.name < b) := by
  induction t generalizing lo hi with
  | leaf => cases hm
  | node fp m0 l r ihl ihr =>
    simp only [FnTree.wf, Bool.and_eq_true, beq_iff_eq] at hwf
    obtain ⟨⟨⟨⟨hfp, hlo⟩, hhi⟩, hwl⟩, hwr⟩ := hwf
    simp only [FnTree.toList, List.mem_append, List.mem_singleton] at hm
    rcases hm with (hl | rfl) | hr
    · obtain ⟨h1, h2⟩ := ihl hwl hl
      refine ⟨h1, fun b hb => ?_⟩
      have hfpLt : fp < b := by rw [hb] at hhi; exact of_decide_eq_true hhi
      exact Nat.lt_trans (h2 fp rfl) hfpLt
    · refine ⟨fun a ha => ?_, fun b hb => ?_⟩
      · rw [ha] at hlo; rw [hfp]; exact of_decide_eq_true hlo
      · rw [hb] at hhi; rw [hfp]; exact of_decide_eq_true hhi
    · obtain ⟨h1, h2⟩ := ihr hwr hr
      refine ⟨fun a ha => ?_, h2⟩
      have haLt : a < fp := by rw [ha] at hlo; exact of_decide_eq_true hlo
      exact Nat.lt_trans haLt (h1 fp rfl)

private theorem find?_none_of_forall {xs : List FnMeta} {nm : MlS}
    (h : ∀ m ∈ xs, m.name ≠ nm) : xs.find? (fun m => m.name == nm) = none := by
  rw [List.find?_eq_none]
  intro m hm hb
  exact h m hm ((mls_beq_iff_eq m.name nm).mp hb)

private theorem FnTree.lookup_eq_find?_aux (t : FnTree) (lo hi : Option Nat)
    (hwf : t.wf lo hi = true) (nm : MlS) :
    t.lookup nm (nameFingerprint nm) = t.toList.find? (fun m => m.name == nm) := by
  induction t generalizing lo hi with
  | leaf => rfl
  | node fp m0 l r ihl ihr =>
    simp only [FnTree.wf, Bool.and_eq_true, beq_iff_eq] at hwf
    obtain ⟨⟨⟨⟨hfp, _⟩, _⟩, hwl⟩, hwr⟩ := hwf
    simp only [FnTree.lookup, FnTree.toList, List.find?_append, List.find?_cons, List.find?_nil]
    have hlNone : ∀ hlt : fp ≤ nameFingerprint nm, l.toList.find? (fun m => m.name == nm) = none := by
      intro hlt
      apply find?_none_of_forall
      intro m hm heq
      have hbd := (FnTree.mem_bounds hwl hm).2 fp rfl
      rw [heq] at hbd; omega
    have hrNone : ∀ hgt : nameFingerprint nm ≤ fp, r.toList.find? (fun m => m.name == nm) = none := by
      intro hgt
      apply find?_none_of_forall
      intro m hm heq
      have hbd := (FnTree.mem_bounds hwr hm).1 fp rfl
      rw [heq] at hbd; omega
    by_cases heq : nameFingerprint nm = fp
    · rw [if_pos (beq_iff_eq.mpr heq), hlNone (by omega), hrNone (by omega)]
      simp only [Option.none_or, Option.or_none]
      cases hmn : (m0.name == nm) <;> simp
    · rw [if_neg (fun hb => heq (beq_iff_eq.mp hb))]
      have hm0Ne : (m0.name == nm) = false := by
        cases hb : (m0.name == nm) with
        | false => rfl
        | true =>
          have h1 := (mls_beq_iff_eq m0.name nm).mp hb
          rw [h1] at hfp; exact absurd hfp heq
      rw [hm0Ne]
      simp only [Option.or_none]
      by_cases hlt : nameFingerprint nm < fp
      · rw [if_pos hlt, hrNone (by omega), Option.or_none, ihl lo (some fp) hwl]
      · rw [if_neg hlt, hlNone (by omega), Option.none_or, ihr (some fp) hi hwr]

private theorem FnTree.nodup_fps {t : FnTree} {lo hi : Option Nat} (hwf : t.wf lo hi = true) :
    (t.toList.map (fun m => nameFingerprint m.name)).Nodup := by
  induction t generalizing lo hi with
  | leaf => simp [FnTree.toList]
  | node fp m0 l r ihl ihr =>
    simp only [FnTree.wf, Bool.and_eq_true, beq_iff_eq] at hwf
    obtain ⟨⟨⟨⟨hfp, _⟩, _⟩, hwl⟩, hwr⟩ := hwf
    simp only [FnTree.toList, List.map_append, List.map_cons, List.map_nil]
    rw [List.nodup_append]
    refine ⟨?_, ihr hwr, ?_⟩
    · rw [List.nodup_append]
      refine ⟨ihl hwl, List.nodup_singleton _, ?_⟩
      intro x hx y hy hxy
      simp only [List.mem_singleton] at hy; subst hy; subst hxy
      simp only [List.mem_map] at hx
      obtain ⟨m, hm, hmEq⟩ := hx
      have hlt := (FnTree.mem_bounds hwl hm).2 fp rfl
      omega
    · intro x hx y hy hxy
      subst hxy
      simp only [List.mem_map] at hy
      obtain ⟨mr, hmr, rfl⟩ := hy
      have hrGt := (FnTree.mem_bounds hwr hmr).1 fp rfl
      simp only [List.mem_append, List.mem_map, List.mem_singleton] at hx
      rcases hx with ⟨ml, hml, hmlEq⟩ | h0
      · have hlLt := (FnTree.mem_bounds hwl hml).2 fp rfl
        omega
      · omega

private theorem find?_eq_of_perm_nodup {xs ys : List FnMeta}
    (hperm : xs.Perm ys) (hnd : (ys.map FnMeta.name).Nodup) (nm : MlS) :
    xs.find? (fun m => m.name == nm) = ys.find? (fun m => m.name == nm) := by
  cases hx : xs.find? (fun m => m.name == nm) with
  | none =>
    symm; rw [List.find?_eq_none]
    intro m hm hb
    exact List.find?_eq_none.mp hx m (hperm.mem_iff.mpr hm) hb
  | some m1 =>
    have hm1Mem : m1 ∈ xs := List.mem_of_find?_eq_some hx
    have hm1Eq : m1.name = nm := (mls_beq_iff_eq m1.name nm).mp (by simpa using List.find?_some hx)
    have hm1Y : m1 ∈ ys := hperm.mem_iff.mp hm1Mem
    cases hy : ys.find? (fun m => m.name == nm) with
    | none =>
      exact absurd ((mls_beq_iff_eq m1.name nm).mpr hm1Eq) (List.find?_eq_none.mp hy m1 hm1Y)
    | some m2 =>
      have hm2Mem : m2 ∈ ys := List.mem_of_find?_eq_some hy
      have hm2Eq : m2.name = nm := (mls_beq_iff_eq m2.name nm).mp (by simpa using List.find?_some hy)
      have hnameEq : m1.name = m2.name := hm1Eq.trans hm2Eq.symm
      have hmEq : m1 = m2 := by
        clear hx hy hm1Mem hm1Eq hm2Eq hperm
        induction ys with
        | nil => cases hm1Y
        | cons a rest ih =>
          simp only [List.map_cons, List.nodup_cons, List.mem_map] at hnd
          simp only [List.mem_cons] at hm1Y hm2Mem
          rcases hm1Y with rfl | h1 <;> rcases hm2Mem with rfl | h2
          · rfl
          · exact False.elim (hnd.1 ⟨m2, h2, hnameEq.symm⟩)
          · exact False.elim (hnd.1 ⟨m1, h1, hnameEq⟩)
          · exact ih hnd.2 h1 h2
      rw [hmEq]

/-- Given a ground `FnTree` `t` whose inorder traversal equals `L.fns.mergeSort` by `nameFingerprint`
and passes `t.wf none none = true`, proves `∀ nm, L.lookupFn nm = t.lookup nm (nameFingerprint nm)`! -/
theorem lookupFn_eq_fnTree (L : ProgLayout) (t : FnTree)
    (hwf : t.wf none none = true)
    (hsort : L.fns.mergeSort (fun a b => decide (nameFingerprint a.name ≤ nameFingerprint b.name)) = t.toList)
    (nm : MlS) :
    L.lookupFn nm = t.lookup nm (nameFingerprint nm) := by
  unfold ProgLayout.lookupFn
  have hperm : L.fns.Perm t.toList := by
    rw [← hsort]; exact (List.mergeSort_perm L.fns _).symm
  have hnd : (t.toList.map FnMeta.name).Nodup := by
    have hfpNd := FnTree.nodup_fps hwf
    rw [show t.toList.map (fun m => nameFingerprint m.name) =
        (t.toList.map FnMeta.name).map nameFingerprint by simp [List.map_map, Function.comp_def]] at hfpNd
    exact nodup_of_map nameFingerprint _ hfpNd
  rw [find?_eq_of_perm_nodup hperm hnd nm, FnTree.lookup_eq_find?_aux t none none hwf nm]

end InitECandidate.Solver.PanDirect
