import InitECandidate.Solver.PanDirect.ExpCorrectMain

/-!
# Statement Well-Formedness, Static Costs, and Exact Byte-Length Proofs (`StmtWf.lean`)

Provides:
- Computable `stmtWf`, `stmtStraightSteps`, `stmtMaxTickSteps`, and `programCheck` checkers.
- `stmtBytes_buildLayout_eq`: `stmtBytes` is invariant between Pass 1 (`L0`) and Pass 2 (`buildLayout`).
- `emitJump_bytes_4`: any intra-function jump within `±1000000` bytes encodes to 4 bytes.
- `compileStmt_bytesLen`: `progBytesLen (compileStmt ...) = stmtBytes ...` for well-formed statements.
- `codeAt_compileFunction_of_compileAllFunctions`: extracts `CodeAt` for any function in `buildLayout decls`.
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.Basis.Pure.MlString
open Flapjack.Pancake.PanLang
open Flapjack.Compiler.Encoders.Asm
open Flapjack.Compiler.Encoders.AsmSem
open Flapjack.Compiler.Encoders.RiscV.Target
open Flapjack.Compiler.Backend.LabToTarget

set_option autoImplicit false

/-! ## `DecidableEq ShapeHOL` instance -/

mutual
def shapeHOLDecEq : (a b : ShapeHOL) → Decidable (a = b)
  | .one, .one => isTrue rfl
  | .comb xs, .comb ys =>
      match shapeHOLListDecEq xs ys with
      | isTrue h => isTrue (congrArg ShapeHOL.comb h)
      | isFalse h => isFalse (fun heq => h (ShapeHOL.comb.inj heq))
  | .named n1, .named n2 =>
      if h : n1 = n2 then isTrue (congrArg ShapeHOL.named h)
      else isFalse (fun heq => h (ShapeHOL.named.inj heq))
  | .one, .comb _ => isFalse (by intro h; cases h)
  | .one, .named _ => isFalse (by intro h; cases h)
  | .comb _, .one => isFalse (by intro h; cases h)
  | .comb _, .named _ => isFalse (by intro h; cases h)
  | .named _, .one => isFalse (by intro h; cases h)
  | .named _, .comb _ => isFalse (by intro h; cases h)

def shapeHOLListDecEq : (xs ys : List ShapeHOL) → Decidable (xs = ys)
  | [], [] => isTrue rfl
  | [], _ :: _ => isFalse (by intro h; cases h)
  | _ :: _, [] => isFalse (by intro h; cases h)
  | x :: xs, y :: ys =>
      match shapeHOLDecEq x y, shapeHOLListDecEq xs ys with
      | isTrue h1, isTrue h2 => isTrue (by rw [h1, h2])
      | isFalse h1, _ => isFalse (fun h => h1 (List.cons.inj h).1)
      | _, isFalse h2 => isFalse (fun h => h2 (List.cons.inj h).2)
end

instance : DecidableEq ShapeHOL := shapeHOLDecEq

/-! ## Helper: 4-byte intra-function jumps -/

private theorem bv64_sub_toInt {targetPc curPc : Nat}
    (hcur : curPc < 2 ^ 63) (htgt : targetPc < 2 ^ 63)
    (hdiff : (curPc ≤ targetPc ∧ targetPc - curPc ≤ 2000000000) ∨
             (targetPc ≤ curPc ∧ curPc - targetPc ≤ 2000000000)) :
    (BitVec.ofNat 64 targetPc - BitVec.ofNat 64 curPc).toInt =
      (targetPc : Int) - (curPc : Int) := by
  rw [BitVec.toInt_eq_toNat_cond, BitVec.toNat_sub, BitVec.toNat_ofNat, BitVec.toNat_ofNat]
  rw [Nat.mod_eq_of_lt (by omega : curPc < 2 ^ 64),
      Nat.mod_eq_of_lt (by omega : targetPc < 2 ^ 64)]
  rcases hdiff with ⟨hle, hd⟩ | ⟨hle, hd⟩
  · have hmod : (2 ^ 64 - curPc + targetPc) % 2 ^ 64 = targetPc - curPc := by omega
    rw [hmod, if_pos (by omega)]
    omega
  · by_cases heq : targetPc = curPc
    · subst heq
      have hmod : (2 ^ 64 - targetPc + targetPc) % 2 ^ 64 = 0 := by omega
      rw [hmod, if_pos (by omega)]; omega
    · have hmod : (2 ^ 64 - curPc + targetPc) % 2 ^ 64 = 2 ^ 64 - (curPc - targetPc) := by omega
      rw [hmod, if_neg (by omega)]
      omega

theorem inSignedRange_jump_of_diff {curPc targetPc : Nat}
    (hcur : curPc < 2 ^ 63) (htgt : targetPc < 2 ^ 63)
    (hdiff : (curPc ≤ targetPc ∧ targetPc - curPc ≤ 1000000) ∨
             (targetPc ≤ curPc ∧ curPc - targetPc ≤ 1000000)) :
    inSignedRange 18446744073708503040#64 1048575#64
      (BitVec.ofNat 64 targetPc - BitVec.ofNat 64 curPc) = true := by
  unfold inSignedRange
  simp only [Bool.and_eq_true, BitVec.sle_eq_decide, decide_eq_true_eq]
  have hlo : (18446744073708503040#64 : BitVec 64).toInt = -1048576 := by decide
  have hhi : (1048575#64 : BitVec 64).toInt = 1048575 := by decide
  have hto := bv64_sub_toInt hcur htgt (by rcases hdiff with ⟨h1, h2⟩ | ⟨h1, h2⟩ <;> [exact Or.inl ⟨h1, by omega⟩; exact Or.inr ⟨h1, by omega⟩])
  omega

theorem emitJump_bytes_4 {curPc targetPc : Nat}
    (hcur : curPc < 2 ^ 63) (htgt : targetPc < 2 ^ 63)
    (hdiff : (curPc ≤ targetPc ∧ targetPc - curPc ≤ 1000000) ∨
             (targetPc ≤ curPc ∧ curPc - targetPc ≤ 1000000)) :
    progBytesLen (emitJump curPc targetPc) = 4 := by
  have hr := inSignedRange_jump_of_diff hcur htgt hdiff
  simp [emitJump, progBytesLen, riscvEnc, riscvAst, hr, riscvEncode]

theorem emitJump_steps_1 {curPc targetPc : Nat}
    (hcur : curPc < 2 ^ 63) (htgt : targetPc < 2 ^ 63)
    (hdiff : (curPc ≤ targetPc ∧ targetPc - curPc ≤ 1000000) ∨
             (targetPc ≤ curPc ∧ curPc - targetPc ≤ 1000000)) :
    progStepsLen (emitJump curPc targetPc) = 1 := by
  have h := progBytesLen_eq_four_mul_steps (emitJump curPc targetPc)
  rw [emitJump_bytes_4 hcur htgt hdiff] at h
  omega

theorem asmJumpOffsetOk_of_diff {curPc targetPc : Nat}
    (hcur : curPc < 2 ^ 63) (htgt : targetPc < 2 ^ 63)
    (hcur4 : curPc % 4 = 0) (htgt4 : targetPc % 4 = 0)
    (hdiff : (curPc ≤ targetPc ∧ targetPc - curPc ≤ 2000000000) ∨
             (targetPc ≤ curPc ∧ curPc - targetPc ≤ 2000000000)) :
    asmJumpOffsetOkExact riscvConfig (BitVec.ofNat 64 targetPc - BitVec.ofNat 64 curPc) = true := by
  simp only [asmJumpOffsetOkExact, asmOffsetOkExact, asmAligned,
    Bool.and_eq_true, decide_eq_true_eq]
  have hlo : (riscvConfig.jumpOffset.1).toInt = -2147483648 := by decide
  have hhi : (riscvConfig.jumpOffset.2).toInt = 2147481599 := by decide
  have hca : riscvConfig.codeAlignment = 2 := rfl
  have hto := bv64_sub_toInt hcur htgt hdiff
  refine ⟨⟨by omega, by omega⟩, ?_⟩
  rw [hca, BitVec.toNat_sub, BitVec.toNat_ofNat, BitVec.toNat_ofNat,
      Nat.mod_eq_of_lt (by omega : curPc < 2 ^ 64),
      Nat.mod_eq_of_lt (by omega : targetPc < 2 ^ 64)]
  omega

/-! ## Computable statement well-formedness (`stmtWf`) -/

def stmtWf (L : ProgLayout) (env : LocalEnv) (nextSlot : Nat) (inLoop : Bool) : ProgHOL 64 → Bool
  | .skip => true
  | .seq p1 p2 => stmtWf L env nextSlot inLoop p1 && stmtWf L env nextSlot inLoop p2
  | .dec x sh e body =>
      let w := shapeWords sh
      let slotOff : Int := -8 * ((nextSlot + 1 : Nat) : Int)
      let env' : LocalEnv := { name := x, shape := sh, fpOffset := slotOff } :: env
      isFlatShape sh && expWf L env e && (inferExpShape env e == some sh) &&
      decide (nextSlot + w ≤ 256) &&
      stmtWf L env' (nextSlot + w) inLoop body
  | .assign .local x e =>
      match env.lookup x with
      | some slot => expWf L env e && (inferExpShape env e == some slot.shape)
      | none => false
  | .assign .global g e =>
      (L.globalIdx g).isSome && expWf L env e && (inferExpShape env e == some .one)
  | .store addr e =>
      match inferExpShape env e with
      | some sh => expWf L env addr && expWf L env e && isFlatShape sh && decide (shapeWords sh ≤ 8)
      | none => false
  | .storeByte addr e => expWf L env addr && expWf L env e
  | .ite cond p1 p2 =>
      expWf L env cond && stmtWf L env nextSlot inLoop p1 && stmtWf L env nextSlot inLoop p2
  | .while cond body =>
      expWf L env cond && stmtWf L env nextSlot true body
  | .break => inLoop
  | .return e =>
      match inferExpShape env e with
      | some sh => expWf L env e && isFlatShape sh && decide (shapeWords sh ≤ 8)
      | none => false
  | .raise eid e =>
      match L.exnId eid with
      | some id => decide (id ≤ 2047) && expWf L env e && (inferExpShape env e == some .one)
      | none => false
  | .primitive v .addCarry [e1, e2, e3] =>
      match env.lookup v with
      | some slot =>
          decide (slot.shape = .comb [.one, .one]) &&
          expWf L env e1 && expWf L env e2 && expWf L env e3
      | none => false
  | .shMemLoad .opW .local v addr =>
      match env.lookup v with
      | some slot => decide (slot.shape = .one) && expWf L env addr
      | none => false
  | .shMemStore opSize addr val =>
      (match opSize with | .opW | .op8 => true | _ => false) &&
      expWf L env addr && expWf L env val
  | .extCall name p1 l1 p2 l2 =>
      (L.extCallPc name).isSome &&
      expWf L env p1 && expWf L env l1 && expWf L env p2 && expWf L env l2
  | .call info fname args =>
      match L.lookupFn fname with
      | none => false
      | some fmeta =>
          expListWf L env args &&
          decide (paramsWords fmeta.params ≤ 254) &&
          decide (shapeWords fmeta.returnShape ≤ 8) &&
          match info with
          | none => true
          | some (retTarget, handler) =>
              (match retTarget with
               | none => true
               | some (.local, x) =>
                   match env.lookup x with
                   | some slot => decide (slot.shape = fmeta.returnShape)
                   | none => false
               | some (.global, g) =>
                   (L.globalIdx g).isSome && decide (fmeta.returnShape = .one)) &&
              (match handler with
               | none => true
               | some (hid, hvar, hbody) =>
                   match L.exnId hid, env.lookup hvar with
                   | some id, some hslot =>
                       decide (id ≤ 2047) && decide (hslot.shape = .one) &&
                       stmtWf L env nextSlot inLoop hbody
                   | _, _ => false)
  | .decCall x sh fname args cont =>
      match L.lookupFn fname with
      | none => false
      | some fmeta =>
          let w := shapeWords sh
          let slotOff : Int := -8 * ((nextSlot + 1 : Nat) : Int)
          let env' : LocalEnv := { name := x, shape := sh, fpOffset := slotOff } :: env
          isFlatShape sh && decide (sh = fmeta.returnShape) && decide (w ≤ 8) &&
          expListWf L env args && decide (paramsWords fmeta.params ≤ 254) &&
          decide (nextSlot + w ≤ 256) &&
          stmtWf L env' (nextSlot + w) inLoop cont
  | _ => false

/-! ## Straight-line step cost & per-tick step bound (`stmtStraightSteps`, `stmtMaxTickSteps`) -/

/-- Straight-line RISC-V step upper bound of `p`, excluding steps charged to Pancake clock ticks
(each `while` iteration and each `call`/`decCall` invocation charges its body to 1 clock tick). -/
def stmtStraightSteps (L : ProgLayout) (env : LocalEnv) (nextSlot : Nat) : ProgHOL 64 → Nat
  | .skip => 0
  | .seq p1 p2 => stmtStraightSteps L env nextSlot p1 + stmtStraightSteps L env nextSlot p2
  | .dec x sh e body =>
      let w := shapeWords sh
      let slotOff : Int := -8 * ((nextSlot + 1 : Nat) : Int)
      let env' : LocalEnv := { name := x, shape := sh, fpOffset := slotOff } :: env
      let initSteps :=
        if isOneShape sh && canCompileWord env 0 e then
          progStepsLen (compileWord L env 0 e) + 1
        else
          progStepsLen (compileExp L env e) + 3 * w
      initSteps + stmtStraightSteps L env' (nextSlot + w) body
  | .assign .local x e =>
      match env.lookup x with
      | some slot =>
          if isOneShape slot.shape && canCompileWord env 0 e then
            progStepsLen (compileWord L env 0 e) + 1
          else
            progStepsLen (compileExp L env e) + 3 * shapeWords slot.shape
      | none => 0
  | .assign .global _ e =>
      if canCompileWord env 0 e then
        progStepsLen (compileWord L env 0 e) + 1
      else
        progStepsLen (compileExp L env e) + 3
  | .store addr e =>
      match inferExpShape env e with
      | some sh =>
          let (base, _) := splitAddrImm addr
          if isOneShape sh && canCompileWord env 0 base && canCompileWord env 1 e then
            progStepsLen (compileWord L env 0 base) + progStepsLen (compileWord L env 1 e) + 1
          else
            progStepsLen (compileExp L env addr) + progStepsLen (compileExp L env e) +
            1 + 3 * shapeWords sh + 1
      | none => 0
  | .storeByte addr e =>
      let (base, _) := splitAddrImm addr
      if canCompileWord env 0 base && canCompileWord env 1 e then
        progStepsLen (compileWord L env 0 base) + progStepsLen (compileWord L env 1 e) + 1
      else
        progStepsLen (compileExp L env addr) + progStepsLen (compileExp L env e) + 5
  | .ite cond p1 p2 =>
      progStepsLen (compileCond L env cond) + 3 +
      max (stmtStraightSteps L env nextSlot p1 + 1) (stmtStraightSteps L env nextSlot p2)
  | .while cond _ =>
      -- Exiting (cond = 0) takes `condSteps + 3`; iterations are charged to clock ticks!
      progStepsLen (compileCond L env cond) + 3
  | .break => 1
  | .return e =>
      match inferExpShape env e with
      | some sh => progStepsLen (compileExp L env e) + 2 * shapeWords sh + 2
      | none => 0
  | .raise _ e => progStepsLen (compileExp L env e) + 4
  | .primitive _ .addCarry [e1, e2, e3] =>
      progStepsLen (compileExp L env e1) + progStepsLen (compileExp L env e2) +
      progStepsLen (compileExp L env e3) + 14
  | .shMemLoad .opW .local _ addr => progStepsLen (compileExp L env addr) + 8
  | .shMemStore _ addr val =>
      progStepsLen (compileExp L env addr) + progStepsLen (compileExp L env val) + 9
  | .extCall _ p1 l1 p2 l2 =>
      progStepsLen (compileExp L env p1) + progStepsLen (compileExp L env l1) +
      progStepsLen (compileExp L env p2) + progStepsLen (compileExp L env l2) + 11
  | .call info fname args =>
      match L.lookupFn fname with
      | none => 0
      | some fmeta =>
          let retW := shapeWords fmeta.returnShape
          let base := progStepsLen (compileExpList L env args) + 4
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
                  base + 3 + max (storeRet + 1) (3 + 2 + stmtStraightSteps L env nextSlot hbody + 1)
  | .decCall x sh fname args cont =>
      match L.lookupFn fname with
      | none => 0
      | some _ =>
          let w := shapeWords sh
          let slotOff : Int := -8 * ((nextSlot + 1 : Nat) : Int)
          let env' : LocalEnv := { name := x, shape := sh, fpOffset := slotOff } :: env
          progStepsLen (compileExpList L env args) + 4 + 4 + w +
          stmtStraightSteps L env' (nextSlot + w) cont
  | _ => 0

/-- Maximum straight-line RISC-V steps executed per `while`-loop tick inside `p`. -/
def stmtMaxWhileTickSteps (L : ProgLayout) (env : LocalEnv) (nextSlot : Nat) : ProgHOL 64 → Nat
  | .seq p1 p2 => max (stmtMaxWhileTickSteps L env nextSlot p1) (stmtMaxWhileTickSteps L env nextSlot p2)
  | .dec x sh _ body =>
      let w := shapeWords sh
      let slotOff : Int := -8 * ((nextSlot + 1 : Nat) : Int)
      let env' : LocalEnv := { name := x, shape := sh, fpOffset := slotOff } :: env
      stmtMaxWhileTickSteps L env' (nextSlot + w) body
  | .ite _ p1 p2 => max (stmtMaxWhileTickSteps L env nextSlot p1) (stmtMaxWhileTickSteps L env nextSlot p2)
  | .while cond body =>
      let iterCost := progStepsLen (compileCond L env cond) + 3 + stmtStraightSteps L env nextSlot body + 1
      max iterCost (stmtMaxWhileTickSteps L env nextSlot body)
  | .call (some (_, some (_, _, hbody))) _ _ =>
      stmtMaxWhileTickSteps L env nextSlot hbody
  | .decCall x sh _ _ cont =>
      let w := shapeWords sh
      let slotOff : Int := -8 * ((nextSlot + 1 : Nat) : Int)
      let env' : LocalEnv := { name := x, shape := sh, fpOffset := slotOff } :: env
      stmtMaxWhileTickSteps L env' (nextSlot + w) cont
  | _ => 0

/-- Local expression stack headroom needed by `p` (excluding callee frames, added separately). -/
def stmtLocalExprStack (env : LocalEnv) (nextSlot : Nat) : ProgHOL 64 → Nat
  | .skip | .break => 0
  | .seq p1 p2 => max (stmtLocalExprStack env nextSlot p1) (stmtLocalExprStack env nextSlot p2)
  | .dec x sh e body =>
      let w := shapeWords sh
      let slotOff : Int := -8 * ((nextSlot + 1 : Nat) : Int)
      let env' : LocalEnv := { name := x, shape := sh, fpOffset := slotOff } :: env
      max (expStackNeed env e) (stmtLocalExprStack env' (nextSlot + w) body)
  | .assign _ _ e => expStackNeed env e
  | .store addr e => max (expStackNeed env addr) (1 + expStackNeed env e)
  | .storeByte addr e => max (expStackNeed env addr) (1 + expStackNeed env e)
  | .ite cond p1 p2 =>
      max (expStackNeed env cond)
        (max (stmtLocalExprStack env nextSlot p1) (stmtLocalExprStack env nextSlot p2))
  | .while cond body => max (expStackNeed env cond) (stmtLocalExprStack env nextSlot body)
  | .return e => expStackNeed env e
  | .raise _ e => expStackNeed env e
  | .primitive _ .addCarry [e1, e2, e3] =>
      max (expStackNeed env e1) (max (1 + expStackNeed env e2) (2 + expStackNeed env e3))
  | .shMemLoad _ _ _ addr => expStackNeed env addr
  | .shMemStore _ addr val => max (expStackNeed env addr) (1 + expStackNeed env val)
  | .extCall _ p1 l1 p2 l2 =>
      max (expStackNeed env p1)
        (max (1 + expStackNeed env l1) (max (2 + expStackNeed env p2) (3 + expStackNeed env l2)))
  | .call (some (_, some (_, _, hbody))) _ args =>
      max (expListStackNeed env args) (stmtLocalExprStack env nextSlot hbody)
  | .call _ _ args => expListStackNeed env args
  | .decCall x sh _ args cont =>
      let w := shapeWords sh
      let slotOff : Int := -8 * ((nextSlot + 1 : Nat) : Int)
      let env' : LocalEnv := { name := x, shape := sh, fpOffset := slotOff } :: env
      max (expListStackNeed env args) (stmtLocalExprStack env' (nextSlot + w) cont)
  | _ => 0

/-! ## `stmtBytes` invariance between Pass 1 and Pass 2 of `buildLayout` -/

/-- Two layouts agree on `globals`, `exns`, and every function's `(name, params, returnShape)`. -/
def LayoutsMatchMeta (L1 L2 : ProgLayout) : Prop :=
  L1.globals = L2.globals ∧
  L1.exns = L2.exns ∧
  (∀ fn : MlS,
    match L1.lookupFn fn, L2.lookupFn fn with
    | none, none => True
    | some m1, some m2 => m1.params = m2.params ∧ m1.returnShape = m2.returnShape
    | _, _ => False)

mutual
theorem compileWord_eq_of_layoutsMatch {L1 L2 : ProgLayout} (h : LayoutsMatchMeta L1 L2)
    (env : LocalEnv) (idx : Nat) (e : ExpHOL 64) :
    compileWord L1 env idx e = compileWord L2 env idx e := by
  have hg : ∀ g, L1.globalIdx g = L2.globalIdx g := fun g => by simp [ProgLayout.globalIdx, h.1]
  match e with
  | .const _ | .var .local _ | .baseAddr | .topAddr | .bytesInWord
  | .rstruct _ | .nstruct _ _ | .nfield _ _ | .load32 _ =>
    unfold compileWord; rfl
  | .rfield _ inner =>
    cases inner with
    | var vk _ => cases vk <;> (unfold compileWord; rfl)
    | _ => unfold compileWord; rfl
  | .var .global g => simp [compileWord, hg]
  | .load sh addr =>
    cases sh with
    | comb _ | named _ => unfold compileWord; rfl
    | one =>
      unfold compileWord; dsimp only
      split
      · split_ifs
        · rw [compileWord_eq_of_layoutsMatch h env idx _]
        · rw [compileWord_eq_of_layoutsMatch h env idx _]
      · split_ifs
        · rw [compileWord_eq_of_layoutsMatch h env idx _]
        · rw [compileWord_eq_of_layoutsMatch h env idx _]
      · rw [compileWord_eq_of_layoutsMatch h env idx _]
  | .loadByte addr =>
    unfold compileWord; dsimp only
    split
    · split_ifs
      · rw [compileWord_eq_of_layoutsMatch h env idx _]
      · rw [compileWord_eq_of_layoutsMatch h env idx _]
    · split_ifs
      · rw [compileWord_eq_of_layoutsMatch h env idx _]
      · rw [compileWord_eq_of_layoutsMatch h env idx _]
    · rw [compileWord_eq_of_layoutsMatch h env idx _]
  | .op bop es =>
    cases es with
    | nil => unfold compileWord; rfl
    | cons e0 rest =>
      simp only [compileWord, compileWord_eq_of_layoutsMatch h env idx e0,
        compileWordOpRest_eq_of_layoutsMatch h env idx bop rest]
  | .panop pop args =>
    cases pop with
    | mul =>
      match args with
      | [e1, e2] =>
        simp only [compileWord, compileWord_eq_of_layoutsMatch h env idx e1,
          compileWord_eq_of_layoutsMatch h env (idx + 1) e2]
      | [] | [_] | _ :: _ :: _ :: _ => unfold compileWord; rfl
  | .shift sh e1 e2 =>
    unfold compileWord; dsimp only
    split
    · split_ifs
      · exact compileWord_eq_of_layoutsMatch h env idx e1
      · rw [compileWord_eq_of_layoutsMatch h env idx e1]
      · rw [compileWord_eq_of_layoutsMatch h env idx e1, compileWord_eq_of_layoutsMatch h env (idx + 1) _]
    · rw [compileWord_eq_of_layoutsMatch h env idx e1, compileWord_eq_of_layoutsMatch h env (idx + 1) _]
  | .cmp cmp e1 e2 =>
    simp only [compileWord, compileWord_eq_of_layoutsMatch h env (idx + 1) e1,
      compileWord_eq_of_layoutsMatch h env (idx + 2) e2]
termination_by sizeOf e
decreasing_by all_goals (try subst_vars); simp_wf; try omega

theorem compileWordOpRest_eq_of_layoutsMatch {L1 L2 : ProgLayout} (h : LayoutsMatchMeta L1 L2)
    (env : LocalEnv) (idx : Nat) (bop : BinOp) (es : List (ExpHOL 64)) :
    compileWordOpRest L1 env idx bop es = compileWordOpRest L2 env idx bop es := by
  match es with
  | [] => unfold compileWordOpRest; rfl
  | a :: rest =>
    unfold compileWordOpRest; dsimp only
    rw [compileWordOpRest_eq_of_layoutsMatch h env idx bop rest]
    congr 1
    split
    · rfl
    · rw [compileWord_eq_of_layoutsMatch h env (idx + 1) _]
termination_by sizeOf es
decreasing_by all_goals (try subst_vars); simp_wf; try omega
end

theorem compileExp_eq_of_layoutsMatch {L1 L2 : ProgLayout} (h : LayoutsMatchMeta L1 L2)
    (env : LocalEnv) (e : ExpHOL 64) :
    compileExp L1 env e = compileExp L2 env e := by
  have hg : ∀ g, L1.globalIdx g = L2.globalIdx g := fun g => by simp [ProgLayout.globalIdx, h.1]
  unfold compileExp
  by_cases hcan : canCompileWord env 0 e = true
  · simp only [hcan, ↓reduceIte, compileWord_eq_of_layoutsMatch h env 0 e]
  · simp only [hcan, Bool.false_eq_true, ↓reduceIte]
    match e with
    | .const _ | .var .local _ | .baseAddr | .topAddr | .bytesInWord
    | .rfield _ _ | .nstruct _ _ | .nfield _ _ | .load32 _ => unfold compileExpStack; rfl
    | .var .global g => simp [compileExpStack, hg]
    | .load sh addr => simp [compileExpStack, compileExp_eq_of_layoutsMatch h env addr]
    | .loadByte addr => simp [compileExpStack, compileExp_eq_of_layoutsMatch h env addr]
    | .rstruct es =>
      simp only [compileExpStack]
      have hlist : ∀ xs : List (ExpHOL 64),
          (∀ x ∈ xs, compileExp L1 env x = compileExp L2 env x) →
          compileExpList L1 env xs = compileExpList L2 env xs := by
        intro xs hih
        induction xs with
        | nil => simp [compileExpList]
        | cons a as ih => simp [compileExpList, hih a (by simp), ih (fun x hx => hih x (by simp [hx]))]
      exact hlist es (fun x _ => compileExp_eq_of_layoutsMatch h env x)
    | .op bop es =>
      cases es with
      | nil => simp [compileExpStack]
      | cons e0 rest =>
        simp only [compileExpStack, compileExp_eq_of_layoutsMatch h env e0]
        congr 1
        have hrest : ∀ xs : List (ExpHOL 64),
            (∀ x ∈ xs, compileExp L1 env x = compileExp L2 env x) →
            compileOpRest L1 env bop xs = compileOpRest L2 env bop xs := by
          intro xs hih
          induction xs with
          | nil => simp [compileOpRest]
          | cons a as ih => simp [compileOpRest, hih a (by simp), ih (fun x hx => hih x (by simp [hx]))]
        exact hrest rest (fun x _ => compileExp_eq_of_layoutsMatch h env x)
    | .panop pop args =>
      cases pop with
      | mul =>
        match args with
        | [e1, e2] =>
          simp [compileExpStack, compileExp_eq_of_layoutsMatch h env e1, compileExp_eq_of_layoutsMatch h env e2]
        | [] | [_] | _ :: _ :: _ :: _ => simp [compileExpStack]
    | .shift sh e1 e2 =>
      simp [compileExpStack, compileExp_eq_of_layoutsMatch h env e1, compileExp_eq_of_layoutsMatch h env e2]
    | .cmp cmp e1 e2 =>
      simp [compileExpStack, compileExp_eq_of_layoutsMatch h env e1, compileExp_eq_of_layoutsMatch h env e2]
termination_by sizeOf e

theorem compileCond_eq_of_layoutsMatch {L1 L2 : ProgLayout} (h : LayoutsMatchMeta L1 L2)
    (env : LocalEnv) (cond : ExpHOL 64) :
    compileCond L1 env cond = compileCond L2 env cond := by
  unfold compileCond
  split_ifs
  · exact compileWord_eq_of_layoutsMatch h env 0 cond
  · rw [compileExp_eq_of_layoutsMatch h env cond]

theorem compileExpList_eq_of_layoutsMatch {L1 L2 : ProgLayout} (h : LayoutsMatchMeta L1 L2)
    (env : LocalEnv) (es : List (ExpHOL 64)) :
    compileExpList L1 env es = compileExpList L2 env es := by
  induction es with
  | nil => simp [compileExpList]
  | cons e rest ih =>
    simp [compileExpList, compileExp_eq_of_layoutsMatch h env e, ih]

theorem stmtBytes_eq_of_layoutsMatch {L1 L2 : ProgLayout} (h : LayoutsMatchMeta L1 L2)
    (env : LocalEnv) (nextSlot : Nat) (p : ProgHOL 64) :
    stmtBytes L1 env nextSlot p = stmtBytes L2 env nextSlot p := by
  have hg : ∀ g, L1.globalIdx g = L2.globalIdx g := fun g => by simp [ProgLayout.globalIdx, h.1]
  have he : ∀ e, L1.exnId e = L2.exnId e := fun e => by simp [ProgLayout.exnId, h.2.1]
  match p with
  | .skip | .break | .continue | .tick | .annot _ _ | .store32 _ _ => rfl
  | .seq p1 p2 =>
    simp [stmtBytes, stmtBytes_eq_of_layoutsMatch h env nextSlot p1,
      stmtBytes_eq_of_layoutsMatch h env nextSlot p2]
  | .dec x sh e body =>
    simp only [stmtBytes]
    rw [compileWord_eq_of_layoutsMatch h env 0 e, compileExp_eq_of_layoutsMatch h env e,
      stmtBytes_eq_of_layoutsMatch h _ (nextSlot + shapeWords sh) body]
  | .assign .local x e =>
    simp only [stmtBytes]
    cases env.lookup x <;>
      simp [compileWord_eq_of_layoutsMatch h env 0 e, compileExp_eq_of_layoutsMatch h env e]
  | .assign .global g e =>
    simp only [stmtBytes, hg]
    cases L2.globalIdx g <;>
      simp [compileWord_eq_of_layoutsMatch h env 0 e, compileExp_eq_of_layoutsMatch h env e]
  | .store addr e =>
    simp only [stmtBytes]
    cases inferExpShape env e with
    | none => rfl
    | some sh =>
      dsimp only
      split_ifs
      · rw [compileWord_eq_of_layoutsMatch h env 0 (splitAddrImm addr).1,
            compileWord_eq_of_layoutsMatch h env 1 e]
      · rw [compileExp_eq_of_layoutsMatch h env addr, compileExp_eq_of_layoutsMatch h env e]
  | .storeByte addr e =>
    simp only [stmtBytes]
    split_ifs
    · rw [compileWord_eq_of_layoutsMatch h env 0 (splitAddrImm addr).1,
          compileWord_eq_of_layoutsMatch h env 1 e]
    · rw [compileExp_eq_of_layoutsMatch h env addr, compileExp_eq_of_layoutsMatch h env e]
  | .ite cond p1 p2 =>
    simp [stmtBytes, compileCond_eq_of_layoutsMatch h env cond,
      stmtBytes_eq_of_layoutsMatch h env nextSlot p1,
      stmtBytes_eq_of_layoutsMatch h env nextSlot p2]
  | .while cond body =>
    simp [stmtBytes, compileCond_eq_of_layoutsMatch h env cond,
      stmtBytes_eq_of_layoutsMatch h env nextSlot body]
  | .return e =>
    simp only [stmtBytes]
    cases inferExpShape env e <;> simp [compileExp_eq_of_layoutsMatch h env e]
  | .raise eid e =>
    simp only [stmtBytes, he]
    cases L2.exnId eid <;> simp [compileExp_eq_of_layoutsMatch h env e]
  | .primitive v pop args =>
    cases pop with
    | addCarry =>
      match args with
      | [e1, e2, e3] =>
        simp only [stmtBytes]
        cases env.lookup v <;>
          simp [compileExp_eq_of_layoutsMatch h env e1,
            compileExp_eq_of_layoutsMatch h env e2,
            compileExp_eq_of_layoutsMatch h env e3]
      | [] | [_] | [_, _] | _ :: _ :: _ :: _ :: _ => rfl
  | .shMemLoad opSize vk v addr =>
    cases opSize <;> cases vk <;> simp only [stmtBytes]
    all_goals try rfl
    cases env.lookup v <;> simp [compileExp_eq_of_layoutsMatch h env addr]
  | .shMemStore _ addr val =>
    simp [stmtBytes, compileExp_eq_of_layoutsMatch h env addr, compileExp_eq_of_layoutsMatch h env val]
  | .extCall _ p1 l1 p2 l2 =>
    simp [stmtBytes, compileExp_eq_of_layoutsMatch h env p1, compileExp_eq_of_layoutsMatch h env l1,
      compileExp_eq_of_layoutsMatch h env p2, compileExp_eq_of_layoutsMatch h env l2]
  | .call info fname args =>
    simp only [stmtBytes]
    have hfn := h.2.2 fname
    cases h1 : L1.lookupFn fname <;> cases h2 : L2.lookupFn fname <;> simp [h1, h2] at hfn ⊢
    rename_i fm1 fm2
    rcases hfn with ⟨hp, hr⟩
    rw [hp, hr, compileExpList_eq_of_layoutsMatch h env args]
    cases info with
    | none => rfl
    | some pair =>
      rcases pair with ⟨retTarget, handler⟩
      have hsr : ∀ (f : Nat → Nat),
          f (match retTarget with
            | none => 0
            | some (.local, x) => match env.lookup x with | some slot => progBytesLen (emitStoreRetRegs R_FP slot.fpOffset (-8) (shapeWords fm2.returnShape)) | none => 0
            | some (.global, g) => match L1.globalIdx g with | some idx => instBytes (.inst (.mem .store R_RET0 (.addr R_GP (BitVec.ofNat 64 (8 * idx))))) | none => 0) =
          f (match retTarget with
            | none => 0
            | some (.local, x) => match env.lookup x with | some slot => progBytesLen (emitStoreRetRegs R_FP slot.fpOffset (-8) (shapeWords fm2.returnShape)) | none => 0
            | some (.global, g) => match L2.globalIdx g with | some idx => instBytes (.inst (.mem .store R_RET0 (.addr R_GP (BitVec.ofNat 64 (8 * idx))))) | none => 0) := by
        intro f; congr 1
        cases retTarget with
        | none => rfl
        | some rt => rcases rt with ⟨vk, nm⟩; cases vk <;> simp [hg]
      cases handler with
      | none =>
        dsimp only
        cases retTarget with
        | none => rfl
        | some rt => rcases rt with ⟨vk, nm⟩; cases vk <;> simp [hg]
      | some htrip =>
        rcases htrip with ⟨hid, hvar, hbody⟩
        dsimp only
        rw [he]
        cases L2.exnId hid <;> cases env.lookup hvar
        all_goals try rfl
        rw [stmtBytes_eq_of_layoutsMatch h env nextSlot hbody]
        cases retTarget with
        | none => rfl
        | some rt => rcases rt with ⟨vk, nm⟩; cases vk <;> simp [hg]
  | .decCall x sh fname args cont =>
    simp only [stmtBytes]
    have hfn := h.2.2 fname
    cases h1 : L1.lookupFn fname <;> cases h2 : L2.lookupFn fname <;> simp [h1, h2] at hfn ⊢
    rcases hfn with ⟨hp, _⟩
    rw [hp, compileExpList_eq_of_layoutsMatch h env args,
      stmtBytes_eq_of_layoutsMatch h _ (nextSlot + shapeWords sh) cont]
termination_by sizeOf p

/-! ## Exact byte length of `compileStmt` -/

private theorem storeRet_bytesLen (L : ProgLayout) (env : LocalEnv) (retSh : ShapeHOL)
    (retTarget : Option (VarKind × MlS)) :
    progBytesLen (match retTarget with
      | none => []
      | some (.local, x) => match env.lookup x with | some slot => emitStoreRetRegs R_FP slot.fpOffset (-8) (shapeWords retSh) | none => []
      | some (.global, g) => match L.globalIdx g with | some idx => [.inst (.mem .store R_RET0 (.addr R_GP (BitVec.ofNat 64 (8 * idx))))] | none => []) =
    (match retTarget with
      | none => 0
      | some (.local, x) => match env.lookup x with | some slot => progBytesLen (emitStoreRetRegs R_FP slot.fpOffset (-8) (shapeWords retSh)) | none => 0
      | some (.global, g) => match L.globalIdx g with | some idx => instBytes (.inst (.mem .store R_RET0 (.addr R_GP (BitVec.ofNat 64 (8 * idx))))) | none => 0) := by
  cases retTarget with
  | none => rfl
  | some rt =>
    rcases rt with ⟨vk, nm⟩
    cases vk with
    | «local» => cases hlu : env.lookup nm <;> simp [hlu, progBytesLen]
    | global => cases hg : L.globalIdx nm <;> simp [hg, progBytesLen, instBytes]

private theorem call_handler_bytesLen (cArgsLen cPopLen storeRetLen hStoreLen hBodyLen : Nat)
    (srAsm hStoreAsm hBodyAsm : List (HolAsm 64))
    (bodyStart curPc epiPc id : Nat)
    (hsr : progBytesLen srAsm = storeRetLen)
    (hhst : progBytesLen hStoreAsm = hStoreLen)
    (hcHB : progBytesLen hBodyAsm = hBodyLen)
    (hlo : bodyStart ≤ curPc)
    (hhi : curPc + (cArgsLen + 8 + cPopLen +
      jumpCmpImmBytes (storeRetLen + 4) + (storeRetLen + 4) +
      (jumpCmpImmBytes (hStoreLen + hBodyLen + 4) + (hStoreLen + hBodyLen) + 4 + 4)) ≤ epiPc)
    (hsmall : epiPc - bodyStart ≤ 1000000)
    (hepi63 : epiPc < 2 ^ 63) :
    let hMatchLen := progBytesLen hStoreAsm + hBodyLen
    let exnBlockLen := jumpCmpImmBytes (hMatchLen + 4) + hMatchLen + 4 + 4
    let normalBlockLen := progBytesLen srAsm + 4
    let pcAfterCall := curPc + cArgsLen + 8 + cPopLen
    let pcNormal := pcAfterCall + jumpCmpImmBytes normalBlockLen
    let pcJmpOverExn := pcNormal + progBytesLen srAsm
    let pcExn := pcJmpOverExn + 4
    let pcEnd := pcExn + exnBlockLen
    let pcHMatch := pcExn + jumpCmpImmBytes (hMatchLen + 4)
    let pcHBody := pcHMatch + progBytesLen hStoreAsm
    let pcHSkip := pcHBody + hBodyLen
    let pcPropagate := pcHSkip + 4
    cArgsLen + 8 + cPopLen +
      progBytesLen (emitJumpCmpImm .notEqual R_EXN 0 normalBlockLen) +
      progBytesLen srAsm +
      progBytesLen (emitJump pcJmpOverExn pcEnd) +
      progBytesLen (emitJumpCmpImm .notEqual R_EXN (BitVec.ofNat 64 id) (hMatchLen + 4)) +
      progBytesLen hStoreAsm +
      progBytesLen hBodyAsm +
      progBytesLen (emitJump pcHSkip pcEnd) +
      progBytesLen (emitJump pcPropagate epiPc) =
    cArgsLen + 8 + cPopLen + jumpCmpImmBytes (storeRetLen + 4) + (storeRetLen + 4) +
      (jumpCmpImmBytes (hStoreLen + hBodyLen + 4) + (hStoreLen + hBodyLen) + 4 + 4) := by
  dsimp only
  rw [hsr, hhst, hcHB]
  have hjExn : progBytesLen (emitJumpCmpImm .notEqual R_EXN 0 (storeRetLen + 4)) =
      jumpCmpImmBytes (storeRetLen + 4) :=
    emitJumpCmpImm_bytes .notEqual R_EXN 0 (storeRetLen + 4) (by omega)
  have hjOver : progBytesLen (emitJump
      (curPc + cArgsLen + 8 + cPopLen + jumpCmpImmBytes (storeRetLen + 4) + storeRetLen)
      (curPc + cArgsLen + 8 + cPopLen + jumpCmpImmBytes (storeRetLen + 4) + storeRetLen + 4 +
        (jumpCmpImmBytes (hStoreLen + hBodyLen + 4) + (hStoreLen + hBodyLen) + 4 + 4))) = 4 :=
    emitJump_bytes_4 (by omega) (by omega) (Or.inl ⟨by omega, by omega⟩)
  have hjMis : progBytesLen (emitJumpCmpImm .notEqual R_EXN (BitVec.ofNat 64 id) (hStoreLen + hBodyLen + 4)) =
      jumpCmpImmBytes (hStoreLen + hBodyLen + 4) :=
    emitJumpCmpImm_bytes .notEqual R_EXN (BitVec.ofNat 64 id) (hStoreLen + hBodyLen + 4) (by omega)
  have hjHSkip : progBytesLen (emitJump
      (curPc + cArgsLen + 8 + cPopLen + jumpCmpImmBytes (storeRetLen + 4) + storeRetLen + 4 +
        jumpCmpImmBytes (hStoreLen + hBodyLen + 4) + hStoreLen + hBodyLen)
      (curPc + cArgsLen + 8 + cPopLen + jumpCmpImmBytes (storeRetLen + 4) + storeRetLen + 4 +
        (jumpCmpImmBytes (hStoreLen + hBodyLen + 4) + (hStoreLen + hBodyLen) + 4 + 4))) = 4 :=
    emitJump_bytes_4 (by omega) (by omega) (Or.inl ⟨by omega, by omega⟩)
  have hjProp : progBytesLen (emitJump
      (curPc + cArgsLen + 8 + cPopLen + jumpCmpImmBytes (storeRetLen + 4) + storeRetLen + 4 +
        jumpCmpImmBytes (hStoreLen + hBodyLen + 4) + hStoreLen + hBodyLen + 4)
      epiPc) = 4 :=
    emitJump_bytes_4 (by omega) hepi63 (Or.inl ⟨by omega, by omega⟩)
  rw [hjExn, hjOver, hjMis, hjHSkip, hjProp]
  omega

theorem compileStmt_bytesLen (L : ProgLayout) (env : LocalEnv) (nextSlot : Nat)
    (bodyStart curPc epiPc : Nat) (breakPc : Option Nat) (p : ProgHOL 64)
    (hwf : stmtWf L env nextSlot breakPc.isSome p = true)
    (hlo : bodyStart ≤ curPc)
    (hhi : curPc + stmtBytes L env nextSlot p ≤ epiPc)
    (hsmall : epiPc - bodyStart ≤ 1000000)
    (hepi63 : epiPc < 2 ^ 63)
    (hbrk : ∀ b, breakPc = some b → bodyStart ≤ b ∧ b ≤ epiPc) :
    progBytesLen (compileStmt L env nextSlot curPc epiPc breakPc p) =
      stmtBytes L env nextSlot p := by
  match p with
  | .skip => rfl
  | .seq p1 p2 =>
    simp only [stmtWf, Bool.and_eq_true] at hwf
    simp only [stmtBytes] at hhi ⊢
    simp only [compileStmt, progBytesLen_append]
    rw [compileStmt_bytesLen L env nextSlot bodyStart curPc epiPc breakPc p1
          hwf.1 hlo (by omega) hsmall hepi63 hbrk,
        compileStmt_bytesLen L env nextSlot bodyStart (curPc + stmtBytes L env nextSlot p1) epiPc breakPc p2
          hwf.2 (by omega) (by omega) hsmall hepi63 hbrk]
  | .dec x sh e body =>
    simp only [stmtWf, Bool.and_eq_true] at hwf
    simp only [stmtBytes] at hhi ⊢
    simp only [compileStmt, progBytesLen_append]
    split_ifs at hhi ⊢
    · simp only [progBytesLen_append, progBytesLen_cons, progBytesLen_nil, Nat.add_zero] at hhi ⊢
      rw [compileStmt_bytesLen L _ (nextSlot + shapeWords sh) bodyStart _ epiPc breakPc body
            hwf.2 (by omega) (by omega) hsmall hepi63 hbrk]
    · simp only [progBytesLen_append] at hhi ⊢
      rw [compileStmt_bytesLen L _ (nextSlot + shapeWords sh) bodyStart _ epiPc breakPc body
            hwf.2 (by omega) (by omega) hsmall hepi63 hbrk]
  | .assign .local x e =>
    simp only [stmtWf] at hwf
    cases hsl : env.lookup x with
    | none => simp [hsl] at hwf
    | some slot =>
      simp only [compileStmt, stmtBytes, hsl]
      split_ifs <;> simp [progBytesLen_append, progBytesLen_cons, progBytesLen_nil]
  | .assign .global g e =>
    simp only [stmtWf, Bool.and_eq_true, Option.isSome_iff_exists] at hwf
    obtain ⟨⟨⟨idx, hidx⟩, _⟩, _⟩ := hwf
    simp only [compileStmt, stmtBytes, hidx]
    split_ifs <;> simp [progBytesLen_append, progBytesLen_cons, progBytesLen_nil, Nat.add_assoc]
  | .store addr e =>
    simp only [stmtWf] at hwf
    cases hsh : inferExpShape env e with
    | none => simp [hsh] at hwf
    | some sh =>
      simp only [compileStmt, stmtBytes, hsh]
      split_ifs <;> simp [progBytesLen_append, progBytesLen_cons, progBytesLen_nil, Nat.add_assoc]
  | .storeByte addr e =>
    simp only [compileStmt, stmtBytes]
    split_ifs <;> simp [progBytesLen_append, progBytesLen_cons, progBytesLen_nil, Nat.add_assoc]
  | .ite cond p1 p2 =>
    simp only [stmtWf, Bool.and_eq_true] at hwf
    simp only [stmtBytes] at hhi ⊢
    simp only [compileStmt, progBytesLen_append]
    set lenCond := progBytesLen (compileCond L env cond)
    set len1 := stmtBytes L env nextSlot p1
    set len2 := stmtBytes L env nextSlot p2
    have hjz : progBytesLen (emitJumpCmpImm .equal R_T0 0 (len1 + 4)) = jumpCmpImmBytes (len1 + 4) :=
      emitJumpCmpImm_bytes .equal R_T0 0 (len1 + 4) (by omega)
    have hc1 := compileStmt_bytesLen L env nextSlot bodyStart
      (curPc + lenCond + jumpCmpImmBytes (len1 + 4))
      epiPc breakPc p1 hwf.1.2 (by omega) (by omega) hsmall hepi63 hbrk
    have hje : progBytesLen (emitJump
        (curPc + lenCond + jumpCmpImmBytes (len1 + 4) + len1)
        (curPc + lenCond + jumpCmpImmBytes (len1 + 4) + len1 + 4 + len2)) = 4 :=
      emitJump_bytes_4 (by omega) (by omega) (Or.inl ⟨by omega, by omega⟩)
    have hc2 := compileStmt_bytesLen L env nextSlot bodyStart
      (curPc + lenCond + jumpCmpImmBytes (len1 + 4) + len1 + 4)
      epiPc breakPc p2 hwf.2 (by omega) (by omega) hsmall hepi63 hbrk
    rw [hjz, hc1, hje, hc2]
  | .while cond body =>
    simp only [stmtWf, Bool.and_eq_true] at hwf
    simp only [stmtBytes] at hhi ⊢
    simp only [compileStmt, progBytesLen_append]
    set lenCond := progBytesLen (compileCond L env cond)
    set lenBody := stmtBytes L env nextSlot body
    have hjz : progBytesLen (emitJumpCmpImm .equal R_T0 0 (lenBody + 4)) = jumpCmpImmBytes (lenBody + 4) :=
      emitJumpCmpImm_bytes .equal R_T0 0 (lenBody + 4) (by omega)
    have hcb := compileStmt_bytesLen L env nextSlot bodyStart
      (curPc + lenCond + jumpCmpImmBytes (lenBody + 4))
      epiPc (some (curPc + lenCond + jumpCmpImmBytes (lenBody + 4) + lenBody + 4))
      body hwf.2 (by omega) (by omega) hsmall hepi63
      (fun b hb => by simp only [Option.some.injEq] at hb; subst hb; omega)
    have hjb : progBytesLen (emitJump
        (curPc + lenCond + jumpCmpImmBytes (lenBody + 4) + lenBody)
        curPc) = 4 :=
      emitJump_bytes_4 (by omega) (by omega) (Or.inr ⟨by omega, by omega⟩)
    rw [hjz, hcb, hjb]
  | .break =>
    simp only [stmtWf] at hwf
    cases hbp : breakPc with
    | none => simp [hbp] at hwf
    | some tgt =>
      obtain ⟨htlo, hthi⟩ := hbrk tgt hbp
      simp only [compileStmt, stmtBytes]
      exact emitJump_bytes_4 (by omega) (by omega)
        (if hle : curPc ≤ tgt then Or.inl ⟨hle, by omega⟩ else Or.inr ⟨by omega, by omega⟩)
  | .return e =>
    simp only [stmtWf] at hwf
    cases hsh : inferExpShape env e with
    | none => simp [hsh] at hwf
    | some sh =>
      simp only [stmtBytes, hsh] at hhi ⊢
      simp only [compileStmt, hsh, progBytesLen_append, progBytesLen_cons, progBytesLen_nil, Nat.add_zero]
      have hj := emitJump_bytes_4 (curPc := curPc + progBytesLen (compileExp L env e) +
          progBytesLen (emitPopToRetRegs (shapeWords sh)) + instBytes (.inst (.const R_EXN 0)))
        (targetPc := epiPc) (by omega) hepi63 (Or.inl ⟨by omega, by omega⟩)
      rw [hj]
  | .raise eid e =>
    simp only [stmtWf] at hwf
    cases hid : L.exnId eid with
    | none => simp [hid] at hwf
    | some id =>
      simp only [stmtBytes, hid] at hhi ⊢
      simp only [compileStmt, hid, progBytesLen_append, progBytesLen_cons, progBytesLen_nil, Nat.add_zero]
      have hj := emitJump_bytes_4 (curPc := curPc + progBytesLen (compileExp L env e) +
          progBytesLen (emitPop R_RET0) + instBytes (.inst (.const R_EXN (BitVec.ofNat 64 id))))
        (targetPc := epiPc) (by omega) hepi63 (Or.inl ⟨by omega, by omega⟩)
      rw [hj]
  | .primitive v pop args =>
    cases pop with
    | addCarry =>
      match args with
      | [e1, e2, e3] =>
        simp only [stmtWf] at hwf
        cases hsl : env.lookup v with
        | none => simp [hsl] at hwf
        | some slot =>
          simp [compileStmt, stmtBytes, hsl, progBytesLen_append, progBytesLen_cons, progBytesLen_nil, Nat.add_assoc]
      | [] | [_] | [_, _] | _ :: _ :: _ :: _ :: _ => simp [stmtWf] at hwf
  | .shMemLoad opSize vk v addr =>
    cases opSize <;> cases vk <;> simp only [stmtWf] at hwf
    all_goals try (simp at hwf)
    cases hsl : env.lookup v with
    | none => simp [hsl] at hwf
    | some slot =>
      simp [compileStmt, stmtBytes, hsl, progBytesLen_append, progBytesLen_cons, progBytesLen_nil,
        emitCall_bytes, Nat.add_assoc]
  | .shMemStore opSize addr val =>
    simp [compileStmt, stmtBytes, progBytesLen_append, emitCall_bytes, Nat.add_assoc]
  | .extCall name p1 l1 p2 l2 =>
    simp only [stmtWf, Bool.and_eq_true, Option.isSome_iff_exists] at hwf
    obtain ⟨⟨⟨⟨⟨tgt, htgt⟩, _⟩, _⟩, _⟩, _⟩ := hwf
    simp [compileStmt, stmtBytes, htgt, progBytesLen_append, emitCall_bytes, Nat.add_assoc]
  | .call info fname args =>
    unfold stmtWf at hwf
    cases hfn : L.lookupFn fname with
    | none => simp [hfn] at hwf
    | some fmeta =>
      rw [hfn] at hwf
      simp only [Bool.and_eq_true] at hwf
      simp only [stmtBytes, hfn] at hhi ⊢
      simp only [compileStmt, hfn]
      cases hinfo : info with
      | none =>
        subst hinfo
        dsimp only at hhi ⊢
        simp only [progBytesLen_append, emitCall_bytes]
        have hj := emitJump_bytes_4
          (curPc := curPc + progBytesLen (compileExpList L env args) + 8 +
            progBytesLen (emitAddSp (8 * (paramsWords fmeta.params : Int))))
          (targetPc := epiPc) (by omega) hepi63 (Or.inl ⟨by omega, by omega⟩)
        rw [hj]
      | some pair =>
        rcases pair with ⟨retTarget, handler⟩
        dsimp only at hhi ⊢
        cases hhand : handler with
        | none =>
          subst hhand hinfo
          dsimp only at hhi ⊢
          simp only [progBytesLen_append, emitCall_bytes]
          have hj1 : progBytesLen (emitJumpCmpImm .equal R_EXN 0 4) = jumpCmpImmBytes 4 :=
            emitJumpCmpImm_bytes .equal R_EXN 0 4 (by omega)
          have hj2 := emitJump_bytes_4
            (curPc := curPc + progBytesLen (compileExpList L env args) + 8 +
              progBytesLen (emitAddSp (8 * (paramsWords fmeta.params : Int))) + jumpCmpImmBytes 4)
            (targetPc := epiPc) (by omega) hepi63 (Or.inl ⟨by omega, by omega⟩)
          rw [hj1, hj2]
          congr 1
          exact storeRet_bytesLen L env fmeta.returnShape retTarget
        | some htrip =>
          rcases htrip with ⟨hid, hvar, hbody⟩
          have hsz_hbody : sizeOf hbody < sizeOf info := by
            rw [hinfo, hhand]; simp; omega
          simp only [hinfo, hhand] at hwf hhi ⊢
          simp only [Bool.and_eq_true] at hwf
          cases hexn : L.exnId hid with
          | none => simp [hexn] at hwf
          | some id =>
            cases hsl : env.lookup hvar with
            | none => simp [hexn, hsl] at hwf
            | some hslot =>
              simp only [hexn, hsl, Bool.and_eq_true] at hwf
              simp only [hexn, hsl] at hhi ⊢
              simp only [progBytesLen_append, emitCall_bytes]
              have hhst : progBytesLen [.inst (.mem .store R_RET0 (.addr R_FP (BitVec.ofInt 64 hslot.fpOffset))),
                  .inst (.const R_EXN 0)] =
                  instBytes (.inst (.mem .store R_RET0 (.addr R_FP (BitVec.ofInt 64 hslot.fpOffset)))) +
                  instBytes (.inst (.const R_EXN 0)) := by
                simp [progBytesLen_cons, progBytesLen_nil]
              have hstep : ∀ (srAsm : List (HolAsm 64)) (storeRetLen : Nat),
                  progBytesLen srAsm = storeRetLen →
                  curPc + (progBytesLen (compileExpList L env args) + 8 +
                    progBytesLen (emitAddSp (8 * (paramsWords fmeta.params : Int))) +
                    jumpCmpImmBytes (storeRetLen + 4) + (storeRetLen + 4) +
                    (jumpCmpImmBytes (instBytes (.inst (.mem .store R_RET0 (.addr R_FP (BitVec.ofInt 64 hslot.fpOffset)))) +
                      instBytes (.inst (.const R_EXN 0)) + stmtBytes L env nextSlot hbody + 4) +
                      (instBytes (.inst (.mem .store R_RET0 (.addr R_FP (BitVec.ofInt 64 hslot.fpOffset)))) +
                        instBytes (.inst (.const R_EXN 0)) + stmtBytes L env nextSlot hbody) + 4 + 4)) ≤ epiPc →
                  progBytesLen (compileExpList L env args) + 8 +
                    progBytesLen (emitAddSp (8 * (paramsWords fmeta.params : Int))) +
                    progBytesLen (emitJumpCmpImm .notEqual R_EXN 0 (progBytesLen srAsm + 4)) +
                    progBytesLen srAsm +
                    progBytesLen (emitJump
                      (curPc + progBytesLen (compileExpList L env args) + 8 +
                        progBytesLen (emitAddSp (8 * (paramsWords fmeta.params : Int))) +
                        jumpCmpImmBytes (progBytesLen srAsm + 4) + progBytesLen srAsm)
                      (curPc + progBytesLen (compileExpList L env args) + 8 +
                        progBytesLen (emitAddSp (8 * (paramsWords fmeta.params : Int))) +
                        jumpCmpImmBytes (progBytesLen srAsm + 4) + progBytesLen srAsm + 4 +
                        (jumpCmpImmBytes (progBytesLen [.inst (.mem .store R_RET0 (.addr R_FP (BitVec.ofInt 64 hslot.fpOffset))),
                          .inst (.const R_EXN 0)] + stmtBytes L env nextSlot hbody + 4) +
                          (progBytesLen [.inst (.mem .store R_RET0 (.addr R_FP (BitVec.ofInt 64 hslot.fpOffset))),
                            .inst (.const R_EXN 0)] + stmtBytes L env nextSlot hbody) + 4 + 4))) +
                    progBytesLen (emitJumpCmpImm .notEqual R_EXN (BitVec.ofNat 64 id)
                      (progBytesLen [.inst (.mem .store R_RET0 (.addr R_FP (BitVec.ofInt 64 hslot.fpOffset))),
                        .inst (.const R_EXN 0)] + stmtBytes L env nextSlot hbody + 4)) +
                    progBytesLen [.inst (.mem .store R_RET0 (.addr R_FP (BitVec.ofInt 64 hslot.fpOffset))),
                      .inst (.const R_EXN 0)] +
                    progBytesLen (compileStmt L env nextSlot
                      (curPc + progBytesLen (compileExpList L env args) + 8 +
                        progBytesLen (emitAddSp (8 * (paramsWords fmeta.params : Int))) +
                        jumpCmpImmBytes (progBytesLen srAsm + 4) + progBytesLen srAsm + 4 +
                        jumpCmpImmBytes (progBytesLen [.inst (.mem .store R_RET0 (.addr R_FP (BitVec.ofInt 64 hslot.fpOffset))),
                          .inst (.const R_EXN 0)] + stmtBytes L env nextSlot hbody + 4) +
                        progBytesLen [.inst (.mem .store R_RET0 (.addr R_FP (BitVec.ofInt 64 hslot.fpOffset))),
                          .inst (.const R_EXN 0)])
                      epiPc breakPc hbody) +
                    progBytesLen (emitJump
                      (curPc + progBytesLen (compileExpList L env args) + 8 +
                        progBytesLen (emitAddSp (8 * (paramsWords fmeta.params : Int))) +
                        jumpCmpImmBytes (progBytesLen srAsm + 4) + progBytesLen srAsm + 4 +
                        jumpCmpImmBytes (progBytesLen [.inst (.mem .store R_RET0 (.addr R_FP (BitVec.ofInt 64 hslot.fpOffset))),
                          .inst (.const R_EXN 0)] + stmtBytes L env nextSlot hbody + 4) +
                        progBytesLen [.inst (.mem .store R_RET0 (.addr R_FP (BitVec.ofInt 64 hslot.fpOffset))),
                          .inst (.const R_EXN 0)] + stmtBytes L env nextSlot hbody)
                      (curPc + progBytesLen (compileExpList L env args) + 8 +
                        progBytesLen (emitAddSp (8 * (paramsWords fmeta.params : Int))) +
                        jumpCmpImmBytes (progBytesLen srAsm + 4) + progBytesLen srAsm + 4 +
                        (jumpCmpImmBytes (progBytesLen [.inst (.mem .store R_RET0 (.addr R_FP (BitVec.ofInt 64 hslot.fpOffset))),
                          .inst (.const R_EXN 0)] + stmtBytes L env nextSlot hbody + 4) +
                          (progBytesLen [.inst (.mem .store R_RET0 (.addr R_FP (BitVec.ofInt 64 hslot.fpOffset))),
                            .inst (.const R_EXN 0)] + stmtBytes L env nextSlot hbody) + 4 + 4))) +
                    progBytesLen (emitJump
                      (curPc + progBytesLen (compileExpList L env args) + 8 +
                        progBytesLen (emitAddSp (8 * (paramsWords fmeta.params : Int))) +
                        jumpCmpImmBytes (progBytesLen srAsm + 4) + progBytesLen srAsm + 4 +
                        jumpCmpImmBytes (progBytesLen [.inst (.mem .store R_RET0 (.addr R_FP (BitVec.ofInt 64 hslot.fpOffset))),
                          .inst (.const R_EXN 0)] + stmtBytes L env nextSlot hbody + 4) +
                        progBytesLen [.inst (.mem .store R_RET0 (.addr R_FP (BitVec.ofInt 64 hslot.fpOffset))),
                          .inst (.const R_EXN 0)] + stmtBytes L env nextSlot hbody + 4)
                      epiPc) =
                  progBytesLen (compileExpList L env args) + 8 +
                    progBytesLen (emitAddSp (8 * (paramsWords fmeta.params : Int))) +
                    jumpCmpImmBytes (storeRetLen + 4) + (storeRetLen + 4) +
                    (jumpCmpImmBytes (instBytes (.inst (.mem .store R_RET0 (.addr R_FP (BitVec.ofInt 64 hslot.fpOffset)))) +
                      instBytes (.inst (.const R_EXN 0)) + stmtBytes L env nextSlot hbody + 4) +
                      (instBytes (.inst (.mem .store R_RET0 (.addr R_FP (BitVec.ofInt 64 hslot.fpOffset)))) +
                        instBytes (.inst (.const R_EXN 0)) + stmtBytes L env nextSlot hbody) + 4 + 4) := by
                intro srAsm storeRetLen hsr hhi'
                have hcHB := compileStmt_bytesLen L env nextSlot bodyStart
                  (curPc + progBytesLen (compileExpList L env args) + 8 +
                    progBytesLen (emitAddSp (8 * (paramsWords fmeta.params : Int))) +
                    jumpCmpImmBytes (progBytesLen srAsm + 4) + progBytesLen srAsm + 4 +
                    jumpCmpImmBytes (progBytesLen [.inst (.mem .store R_RET0 (.addr R_FP (BitVec.ofInt 64 hslot.fpOffset))),
                      .inst (.const R_EXN 0)] + stmtBytes L env nextSlot hbody + 4) +
                    progBytesLen [.inst (.mem .store R_RET0 (.addr R_FP (BitVec.ofInt 64 hslot.fpOffset))),
                      .inst (.const R_EXN 0)])
                  epiPc breakPc hbody hwf.2.2.2 (by omega)
                  (by rw [hsr, hhst]; omega) hsmall hepi63 hbrk
                exact call_handler_bytesLen
                  (progBytesLen (compileExpList L env args))
                  (progBytesLen (emitAddSp (8 * (paramsWords fmeta.params : Int))))
                  storeRetLen _ (stmtBytes L env nextSlot hbody) srAsm _ _ bodyStart curPc epiPc id
                  hsr hhst hcHB hlo hhi' hsmall hepi63
              cases retTarget with
              | none => exact hstep [] 0 rfl hhi
              | some rt =>
                rcases rt with ⟨vk, nm⟩
                cases vk with
                | «local» =>
                  cases hlu : env.lookup nm with
                  | none => simp only [hlu] at hhi ⊢; exact hstep [] 0 rfl hhi
                  | some slot => simp only [hlu] at hhi ⊢; exact hstep _ _ rfl hhi
                | global =>
                  cases hg : L.globalIdx nm with
                  | none => simp only [hg] at hhi ⊢; exact hstep [] 0 rfl hhi
                  | some idx =>
                    simp only [hg] at hhi ⊢
                    exact hstep _ _ (by simp [progBytesLen, instBytes]) hhi
  | .decCall x sh fname args cont =>
    simp only [stmtWf] at hwf
    cases hfn : L.lookupFn fname with
    | none => simp [hfn] at hwf
    | some fmeta =>
      rw [hfn] at hwf
      simp only [Bool.and_eq_true] at hwf
      simp only [stmtBytes, hfn] at hhi ⊢
      simp only [compileStmt, hfn, progBytesLen_append, emitCall_bytes]
      have hj1 : progBytesLen (emitJumpCmpImm .equal R_EXN 0 4) = jumpCmpImmBytes 4 :=
        emitJumpCmpImm_bytes .equal R_EXN 0 4 (by omega)
      have hj2 := emitJump_bytes_4
        (curPc := curPc + progBytesLen (compileExpList L env args) + 8 +
          progBytesLen (emitAddSp (8 * (paramsWords fmeta.params : Int))) + jumpCmpImmBytes 4)
        (targetPc := epiPc) (by omega) hepi63 (Or.inl ⟨by omega, by omega⟩)
      have hcCont := compileStmt_bytesLen L _ (nextSlot + shapeWords sh) bodyStart
        (curPc + progBytesLen (compileExpList L env args) + 8 +
          progBytesLen (emitAddSp (8 * (paramsWords fmeta.params : Int))) + jumpCmpImmBytes 4 + 4 +
          progBytesLen (emitStoreRetRegs R_FP (-8 * ((nextSlot + 1 : Nat) : Int)) (-8) (shapeWords sh)))
        epiPc breakPc cont hwf.2 (by omega) (by omega) hsmall hepi63 hbrk
      rw [hj1, hj2, hcCont]
  | .continue | .tick | .annot _ _ | .store32 _ _ => simp [stmtWf] at hwf
termination_by sizeOf p

theorem prologueBytes_eq (fw : Nat) : progBytesLen (emitPrologue fw) = prologueBytes fw := by
  unfold emitPrologue emitAddSp prologueBytes
  by_cases h : fw = 0
  · subst h; decide
  · have hne : (-8 * (fw : Int) == 0) = false := by
      simp only [beq_eq_false_iff_ne]; omega
    simp only [hne, h, Bool.false_eq_true, ↓reduceIte, progBytesLen_append, progBytesLen_cons,
      progBytesLen_nil, Nat.add_zero]
    have h1 : progBytesLen [
        .inst (.arith (.binop .add R_SP R_SP (.imm (BitVec.ofInt 64 (-16))))),
        .inst (.mem .store R_FP (.addr R_SP 0)),
        .inst (.mem .store R_RA (.addr R_SP 8)),
        .inst (.arith (.binop .or R_FP R_SP (.reg R_SP)))] = 16 := by decide
    have h2 : instBytes (.inst (.arith (.binop .add R_SP R_SP (.imm (BitVec.ofInt 64 (-8 * (fw : Int))))))) = 4 := by
      simp [instBytes, riscvEnc, riscvAst, riscvEncode]
    simp only [progBytesLen_cons, progBytesLen_nil, Nat.add_zero] at h1
    omega

theorem compileFunction_bytesLen (L : ProgLayout) (entryPc : Nat)
    (params : List (MlS × ShapeHOL)) (body : ProgHOL 64)
    (hwf : stmtWf L (initParamEnv params) 0 false body = true)
    (hsmall : stmtBytes L (initParamEnv params) 0 body ≤ 1000000)
    (h63 : entryPc + prologueBytes (countFrameWords 0 body) +
      stmtBytes L (initParamEnv params) 0 body < 2 ^ 63) :
    progBytesLen (compileFunction L entryPc params body) =
      prologueBytes (countFrameWords 0 body) + stmtBytes L (initParamEnv params) 0 body + epilogueBytes := by
  unfold compileFunction
  rw [progBytesLen_append, progBytesLen_append, prologueBytes_eq, epilogueBytes_eq]
  have hb := compileStmt_bytesLen L (initParamEnv params) 0
    (entryPc + prologueBytes (countFrameWords 0 body))
    (entryPc + prologueBytes (countFrameWords 0 body))
    (entryPc + prologueBytes (countFrameWords 0 body) + stmtBytes L (initParamEnv params) 0 body)
    none body hwf (Nat.le_refl _) (Nat.le_refl _) (by omega) h63 (fun _ h => by cases h)
  rw [hb]

end InitECandidate.Solver.PanDirect
