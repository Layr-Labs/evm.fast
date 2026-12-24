import InitE.SubmissionModel
import InitE.SourceSemantics
import InitECandidate.Solver.PanDirect.AsmExec
import InitECandidate.Solver.PanDirect.Memory

/-!
# Direct 1-Pass Pancake-to-HolAsm64 Compiler (`PanDirect`)

Compiles `List (DeclHOL 64)` directly to `List (HolAsm 64)` and `InitE.Submission`
in a single pass, bypassing Flapjack's 6-stage backend and its ~2.8e7 compiler-lift factor.

## Register ABI (all in `riscvConfig` valid regs `{1, 5..30}`)
- `R_RA   = 1`  : Link register (`call` / `jumpReg 1`)
- `R_T0   = 5`  : Scratch 0
- `R_T1   = 6`  : Scratch 1
- `R_T2   = 7`  : Scratch 2
- `R_T3   = 8`  : Scratch 3
- `R_T4   = 9`  : Scratch 4
- `R_A0   = 10` : FFI `ptr1` / MMIO addr & read result / halt exit code
- `R_A1   = 11` : FFI `len1` / MMIO write value
- `R_A2   = 12` : FFI `ptr2`
- `R_A3   = 13` : FFI `len2`
- `R_RET0..R_RET7 = 14..21` : Return value words (max 8 words) & exception payload (`R_RET0`)
- `R_SP   = 24` : Stack pointer (grows down from `ramEnd` toward `stackStart`)
- `R_FP   = 25` : Current frame pointer (saved `old_FP` at `[FP+0]`, `old_RA` at `[FP+8]`)
- `R_GP   = 26` : Globals base pointer (`heapEnd`, 67 globals at `[GP + 8*i]`)
- `R_BASE = 27` : Pancake `@base` constant (`sourceBase = 0xa1000000`)
- `R_EXN  = 28` : Exception tag (`0` = normal return, `1..N` = raised exception ID)
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.Basis.Pure.MlString
open Flapjack.Pancake.PanLang
open Flapjack.Compiler.Encoders.Asm
open Flapjack.Compiler.Encoders.RiscV.Target
open Flapjack.Compiler.Backend.LabToTarget

set_option autoImplicit false

/-! ## Fixed register assignments -/

def R_RA   : Nat := 1
def R_T0   : Nat := 5
def R_T1   : Nat := 6
def R_T2   : Nat := 7
def R_T3   : Nat := 8
def R_T4   : Nat := 9
def R_A0   : Nat := 10
def R_A1   : Nat := 11
def R_A2   : Nat := 12
def R_A3   : Nat := 13
def R_RET0 : Nat := 14
def R_SP   : Nat := 24
def R_FP   : Nat := 25
def R_GP   : Nat := 26
def R_BASE : Nat := 27
def R_EXN  : Nat := 28

def regValid (r : Nat) : Bool := asmRegOkExact r riscvConfig

/-- A 4-byte architectural NOP (`or t0, t0, t0`). -/
def nopInst : HolAsm 64 := .inst (.arith (.binop .or R_T0 R_T0 (.reg R_T0)))

theorem nopInst_bytes : instBytes nopInst = 4 := by decide
theorem nopInst_steps : instSteps nopInst = 1 := by decide
theorem nopInst_ok : asmOkExact nopInst riscvConfig = true := by decide

/-! ## Shape utilities (flat shapes without named structs) -/

mutual
def isFlatShape : ShapeHOL → Bool
  | .one => true
  | .comb shs => isFlatShapes shs
  | .named _ => false

def isFlatShapes : List ShapeHOL → Bool
  | [] => true
  | sh :: rest => isFlatShape sh && isFlatShapes rest
end

theorem isFlatShape_comb (shs : List ShapeHOL) :
    isFlatShape (.comb shs) = shs.all isFlatShape := by
  change isFlatShapes shs = shs.all isFlatShape
  induction shs with
  | nil => rfl
  | cons s ss ih => simp [isFlatShapes, ih]

mutual
def shapeWords : ShapeHOL → Nat
  | .one => 1
  | .comb shs => shapeWordsList shs
  | .named _ => 0

def shapeWordsList : List ShapeHOL → Nat
  | [] => 0
  | sh :: rest => shapeWords sh + shapeWordsList rest
end

theorem shapeWords_comb (shs : List ShapeHOL) :
    shapeWords (.comb shs) = (shs.map shapeWords).sum := by
  change shapeWordsList shs = (shs.map shapeWords).sum
  induction shs with
  | nil => rfl
  | cons s ss ih => simp [shapeWordsList, ih]

def fieldWordOffset : List ShapeHOL → Nat → Option (Nat × ShapeHOL)
  | [], _ => none
  | sh :: _rest, 0 => some (0, sh)
  | sh :: rest, idx + 1 =>
      match fieldWordOffset rest idx with
      | some (off, fsh) => some (shapeWords sh + off, fsh)
      | none => none

theorem shapeWords_eq_sizeOfShape (sh : ShapeHOL) (h : isFlatShape sh = true) :
    shapeWords sh = sizeOfShapeWithContextHOL [] sh := by
  match sh with
  | .one => rfl
  | .named _ => simp [isFlatShape] at h
  | .comb shs =>
    rw [isFlatShape_comb, List.all_eq_true] at h
    rw [shapeWords_comb]
    simp only [sizeOfShapeWithContextHOL]
    have haux : ∀ (ss : List ShapeHOL),
        (∀ s ∈ ss, isFlatShape s = true) →
        (∀ s ∈ ss, shapeWords s = sizeOfShapeWithContextHOL [] s) →
        (ss.map shapeWords).sum = sizeOfShapesWithContextHOL [] ss := by
      intro ss hfl hih
      induction ss with
      | nil => rfl
      | cons s rest ihs =>
        simp only [List.map_cons, List.sum_cons, sizeOfShapesWithContextHOL]
        rw [hih s (by simp), ihs (fun x hx => hfl x (by simp [hx])) (fun x hx => hih x (by simp [hx]))]
    exact haux shs h (fun s hs => shapeWords_eq_sizeOfShape s (h s hs))
termination_by sizeOf sh

/-! ## Low-level instruction emission helpers -/

/-- Push register `r` onto the stack (`sp := sp - 8; [sp] := r`). Always 8 bytes, 2 steps. -/
def emitPush (r : Nat) : List (HolAsm 64) :=
  [ .inst (.arith (.binop .add R_SP R_SP (.imm (BitVec.ofInt 64 (-8))))),
    .inst (.mem .store r (.addr R_SP 0)) ]

/-- Pop top of stack into register `r` (`r := [sp]; sp := sp + 8`). Always 8 bytes, 2 steps. -/
def emitPop (r : Nat) : List (HolAsm 64) :=
  [ .inst (.mem .load r (.addr R_SP 0)),
    .inst (.arith (.binop .add R_SP R_SP (.imm 8))) ]

/-- Adjust `R_SP` by `delta` bytes (in `[-2048, 2047]`). -/
def emitAddSp (delta : Int) : List (HolAsm 64) :=
  if delta == 0 then []
  else [.inst (.arith (.binop .add R_SP R_SP (.imm (BitVec.ofInt 64 delta))))]

/-- Load `n` words from `[baseReg + startOff + step * i]` (`i = 0 .. n-1`) and push them onto stack.
For frame locals (`step = -8`), word `0` is at `startOff`, word `1` at `startOff - 8`, etc.
For heap memory (`step = +8`), word `0` is at `startOff`, word `1` at `startOff + 8`, etc. -/
def emitPushWordsFrom (baseReg : Nat) (startOff : Int) (step : Int) : Nat → List (HolAsm 64)
  | 0 => []
  | n + 1 =>
      [ .inst (.mem .load R_T1 (.addr baseReg (BitVec.ofInt 64 startOff))) ] ++
      emitPush R_T1 ++
      emitPushWordsFrom baseReg (startOff + step) step n

/-- Pop `n` words from stack and store word `i` (`i = n-1` down to `0`) into
`[baseReg + startOff + step * i]`. Since stack top is word `n-1`, popping in reverse order
stores `w_{n-1}` at `startOff + step*(n-1)` down to `w_0` at `startOff`. -/
def emitPopWordsTo (baseReg : Nat) (startOff : Int) (step : Int) : Nat → List (HolAsm 64)
  | 0 => []
  | n + 1 =>
      emitPop R_T1 ++
      [ .inst (.mem .store R_T1 (.addr baseReg (BitVec.ofInt 64 (startOff + step * n)))) ] ++
      emitPopWordsTo baseReg startOff step n

/-- Pop `n` words from stack into return registers `R_RET0 .. R_RET0 + n - 1`
(stack top is `w_{n-1}` → `R_RET0 + n - 1`, down to `w_0` → `R_RET0`). -/
def emitPopToRetRegs : Nat → List (HolAsm 64)
  | 0 => []
  | n + 1 =>
      emitPop (R_RET0 + n) ++ emitPopToRetRegs n

/-- Store `n` return registers `R_RET0 .. R_RET0 + n - 1` into `[baseReg + startOff + step * i]`. -/
def emitStoreRetRegs (baseReg : Nat) (startOff : Int) (step : Int) : Nat → List (HolAsm 64)
  | 0 => []
  | n + 1 =>
      [ .inst (.mem .store (R_RET0 + n) (.addr baseReg (BitVec.ofInt 64 (startOff + step * n)))) ] ++
      emitStoreRetRegs baseReg startOff step n

/-- Constant-8-byte PC-relative call to `targetPc` from `curPc`.
If `targetPc - curPc` fits in 21-bit signed `[-1048576, 1048575]`, emits 4-byte `call` + 4-byte `nop`;
otherwise emits 8-byte `AUIPC+JALR` `call`. Either way, byte length is ALWAYS 8, and returning
via `jumpReg 1` always arrives at `curPc + 8` (after at most 1 nop step). -/
def emitCall (curPc targetPc : Nat) : List (HolAsm 64) :=
  let off : BitVec 64 := BitVec.ofNat 64 targetPc - BitVec.ofNat 64 curPc
  if inSignedRange (-1048576) 1048575 off then
    [.call off, nopInst]
  else
    [.call off]

theorem emitCall_bytes (curPc targetPc : Nat) :
    progBytesLen (emitCall curPc targetPc) = 8 := by
  unfold emitCall
  set off : BitVec 64 := BitVec.ofNat 64 targetPc - BitVec.ofNat 64 curPc
  have hlo : (-1048576 : BitVec 64) = 18446744073708503040#64 := by decide
  have hhi : (1048575 : BitVec 64) = 1048575#64 := rfl
  by_cases h : inSignedRange (-1048576) 1048575 off = true
  · simp only [h, ↓reduceIte, progBytesLen, List.flatMap_cons, List.flatMap_nil,
      List.append_nil, List.length_append]
    have h' : inSignedRange 18446744073708503040#64 1048575#64 off = true := by rwa [← hlo, ← hhi]
    have h1 : (riscvEnc (.call off)).length = 4 := by
      simp [riscvEnc, riscvAst, h', riscvEncode]
    have h2 : (riscvEnc nopInst).length = 4 := by decide
    omega
  · simp only [h, Bool.false_eq_true, ↓reduceIte, progBytesLen, List.flatMap_cons,
      List.flatMap_nil, List.append_nil]
    have h' : inSignedRange 18446744073708503040#64 1048575#64 off = false := by
      rw [← hlo, ← hhi]; exact Bool.eq_false_iff.mpr h
    simp [riscvEnc, riscvAst, h', riscvEncode]

/-- Forward branch if `reg == imm` skipping `skipBytes` past the branch instruction itself.
Exact byte length is 8 if `skipBytes + 8 ≤ 4095`, else 12 (up to 1 MiB). -/
def emitJumpCmpImm (cmp : Cmp) (reg : Nat) (imm : BitVec 64) (skipBytes : Nat) : List (HolAsm 64) :=
  if skipBytes + 8 ≤ 4095 then
    [.jumpCmp cmp reg (.imm imm) (BitVec.ofNat 64 (skipBytes + 8))]
  else
    [.jumpCmp cmp reg (.imm imm) (BitVec.ofNat 64 (skipBytes + 12))]

def jumpCmpImmBytes (skipBytes : Nat) : Nat :=
  if skipBytes + 8 ≤ 4095 then 8 else 12

/-- Unconditional PC-relative jump from `curPc` to `targetPc`.
Within ±1 MiB (guaranteed for all intra-function jumps), this is 4 bytes. -/
def emitJump (curPc targetPc : Nat) : List (HolAsm 64) :=
  [.jump (BitVec.ofNat 64 targetPc - BitVec.ofNat 64 curPc)]

/-! ## Static Program Layout & Local Environment -/

/-- Entry for a compiled function in the static layout table. -/
structure FnMeta where
  name : MlS
  entryPc : Nat
  params : List (MlS × ShapeHOL)
  returnShape : ShapeHOL
  frameWords : Nat      -- total `dec`/`decCall` local words below `R_FP`
  bodyBytes : Nat       -- byte length of compiled body (between prologue and epilogue)
  bodySteps : Nat       -- straight-line step budget of body (excluding loop/call ticks)
  deriving Repr

/-- Compile-time program layout shared by all functions. -/
structure ProgLayout where
  anchorPc : Nat
  globals : List MlS              -- index `i` lives at `R_GP + 8 * i`
  exns : List MlS                 -- index `i` gets ID `i + 1` (`0` = normal)
  fns : List FnMeta
  deriving Repr

def ProgLayout.haltFfiPc (L : ProgLayout) : Nat := L.anchorPc - 3 * ffiOffset
def ProgLayout.trapFfiPc (L : ProgLayout) : Nat := L.anchorPc - 4 * ffiOffset
def ProgLayout.haltPc (L : ProgLayout) : Nat := L.anchorPc - ffiOffset
def ProgLayout.ccachePc (L : ProgLayout) : Nat := L.anchorPc - 2 * ffiOffset
def ProgLayout.mmioReadWPc (L : ProgLayout) : Nat := L.anchorPc
def ProgLayout.mmioWriteWPc (L : ProgLayout) : Nat := L.anchorPc + 8
def ProgLayout.mmioWrite8Pc (L : ProgLayout) : Nat := L.anchorPc + 16
def ProgLayout.codeStartPc (L : ProgLayout) : Nat := L.anchorPc + 24

def listIdxOf {α : Type} [DecidableEq α] (x : α) : List α → Option Nat
  | [] => none
  | y :: ys => if x = y then some 0 else (listIdxOf x ys).map (· + 1)

def ProgLayout.globalIdx (L : ProgLayout) (g : MlS) : Option Nat :=
  listIdxOf g L.globals

def ProgLayout.exnId (L : ProgLayout) (e : MlS) : Option Nat :=
  (listIdxOf e L.exns).map (· + 1)

def ProgLayout.lookupFn (L : ProgLayout) (fn : MlS) : Option FnMeta :=
  L.fns.find? (fun m => m.name == fn)

def ProgLayout.extCallPc (L : ProgLayout) (name : MlS) : Option Nat :=
  if name = ofString "halt" then some L.haltFfiPc
  else if name = ofString "trap" then some L.trapFfiPc
  else none

/-- Local variable slot: `(name, shape, fpOffset)`.
Word `j` (`0 ≤ j < shapeWords shape`) lives at `[R_FP + fpOffset - 8 * j]`. -/
structure LocalSlot where
  name : MlS
  shape : ShapeHOL
  fpOffset : Int
  deriving Repr

abbrev LocalEnv := List LocalSlot

def LocalEnv.lookup (env : LocalEnv) (x : MlS) : Option LocalSlot :=
  env.find? (fun s => s.name == x)

/-- Build initial parameter environment for a function.
Caller pushed `flatten arg0 ++ ...` (total `argWords` words) down onto stack, then callee
pushed `(old_FP, old_RA)` (16 bytes). So flattened arg word `m` sits at
`R_FP + 16 + 8 * (argWords - 1 - m)`. -/
def initParamEnvAux (argWords : Nat) (cursor : Nat) : List (MlS × ShapeHOL) → LocalEnv
  | [] => []
  | (x, sh) :: rest =>
      let w := shapeWords sh
      let off : Int := 16 + 8 * ((argWords - 1 - cursor : Nat) : Int)
      { name := x, shape := sh, fpOffset := off } :: initParamEnvAux argWords (cursor + w) rest

def paramsWords (params : List (MlS × ShapeHOL)) : Nat :=
  (params.map (fun p => shapeWords p.2)).sum

def initParamEnv (params : List (MlS × ShapeHOL)) : LocalEnv :=
  initParamEnvAux (paramsWords params) 0 params

/-! ## Expression shape inference (needed for `Exp.rfield` and `Prog.store`) -/

mutual
def inferExpShape (env : LocalEnv) : ExpHOL 64 → Option ShapeHOL
  | .const _ => some .one
  | .var .local x => (env.lookup x).map LocalSlot.shape
  | .var .global _ => some .one
  | .rstruct es => (inferExpShapes env es).map .comb
  | .rfield idx e =>
      match inferExpShape env e with
      | some (.comb shs) => shs[idx]?
      | _ => none
  | .nstruct _ _ => none
  | .nfield _ _ => none
  | .load sh _ => if isFlatShape sh then some sh else none
  | .load32 _ => none
  | .loadByte _ => some .one
  | .op _ _ => some .one
  | .panop _ _ => some .one
  | .cmp _ _ _ => some .one
  | .shift _ _ _ => some .one
  | .baseAddr => some .one
  | .topAddr => some .one
  | .bytesInWord => some .one

def inferExpShapes (env : LocalEnv) : List (ExpHOL 64) → Option (List ShapeHOL)
  | [] => some []
  | e :: es =>
      match inferExpShape env e, inferExpShapes env es with
      | some sh, some shs => some (sh :: shs)
      | _, _ => none
end

/-! ## Expression compiler (`ExpHOL 64 → List (HolAsm 64)`) -/

def cmpInstBytes (cmp : Cmp) : Nat :=
  match cmp with
  | .test | .notTest => 8
  | _ => 4

def binopIdentity : BinOp → Option (BitVec 64)
  | .and => some (-1)
  | .add => some 0
  | .or  => some 0
  | .xor => some 0
  | .sub => none

/-! ## Register-Stack Single-Word Expression Compiler (`compileWord`) -/

/-- Scratch register pool `5..20` (`R_T0..R_T4`, `R_A0..R_A3`, `R_RET0..R_RET6`), all disjoint from
`R_RA=1`, `R_SP=24`, `R_FP=25`, `R_GP=26`, `R_BASE=27`, `R_EXN=28`. -/
def scratchReg (idx : Nat) : Nat := 5 + idx

/-- Fast check for signed 12-bit offset `[-2048, 2047]` (valid for `ld`/`sd`/`lbu`/`sb` and `addi`/`andi`/`ori`/`xori`). -/
def isImm12 (w : BitVec 64) : Bool :=
  w.toNat ≤ 2047 || w.toNat ≥ 18446744073709549568

/-- Fast check for `riscvValidImm (.inl bop) w`. -/
def isBinopImmOk (bop : BinOp) (w : BitVec 64) : Bool :=
  match bop with
  | .sub => w.toNat ≤ 2047 || w.toNat > 18446744073709549568
  | _ => w.toNat ≤ 2047 || w.toNat ≥ 18446744073709549568

/-- Split `base + c` or `base + c1 + c2` into `(base, imm12)` for direct memory addressing. -/
def splitAddrImm (e : ExpHOL 64) : ExpHOL 64 × BitVec 64 :=
  match e with
  | .op .add [b, .const c] =>
      if isImm12 c then (b, c) else (e, 0)
  | .op .add [b, .const c1, .const c2] =>
      let c := c1 + c2
      if isImm12 c then (b, c) else (e, 0)
  | _ => (e, 0)

def isOneShape : ShapeHOL → Bool
  | .one => true
  | _ => false

mutual
/-- Whether single-word expression `e` can be compiled directly into `scratchReg idx`
with ZERO stack pushes/pops (using only scratch registers `idx..15`). -/
def canCompileWord (env : LocalEnv) (idx : Nat) (e : ExpHOL 64) : Bool :=
  match e with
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
  | .load .one addr =>
      match h : addr with
      | .op .add [b, .const c] =>
          if isImm12 c then canCompileWord env idx b else canCompileWord env idx addr
      | .op .add [b, .const c1, .const c2] =>
          if isImm12 (c1 + c2) then canCompileWord env idx b else canCompileWord env idx addr
      | _ => canCompileWord env idx addr
  | .loadByte addr =>
      match h : addr with
      | .op .add [b, .const c] =>
          if isImm12 c then canCompileWord env idx b else canCompileWord env idx addr
      | .op .add [b, .const c1, .const c2] =>
          if isImm12 (c1 + c2) then canCompileWord env idx b else canCompileWord env idx addr
      | _ => canCompileWord env idx addr
  | .op bop es =>
      match es with
      | [] => decide (idx ≤ 15) && (binopIdentity bop).isSome
      | e0 :: rest => canCompileWord env idx e0 && canCompileWordOpRest env idx bop rest
  | .panop .mul [e1, e2] =>
      decide (idx + 2 ≤ 15) && canCompileWord env idx e1 && canCompileWord env (idx + 1) e2
  | .shift sh e1 e2 =>
      match _h2 : e2 with
      | .const k =>
          if k.toNat < 64 && (sh == .lsl || 0 < k.toNat || k.toNat == 0) then
            canCompileWord env idx e1
          else
            decide (idx + 1 ≤ 15) && canCompileWord env idx e1 && canCompileWord env (idx + 1) e2
      | _ =>
          decide (idx + 1 ≤ 15) && canCompileWord env idx e1 && canCompileWord env (idx + 1) e2
  | .cmp _ e1 e2 =>
      decide (idx + 2 ≤ 15) && canCompileWord env (idx + 1) e1 && canCompileWord env (idx + 2) e2
  | _ => false
termination_by sizeOf e
decreasing_by all_goals (try subst_vars); simp_wf; try omega

def canCompileWordOpRest (env : LocalEnv) (idx : Nat) (bop : BinOp) (es : List (ExpHOL 64)) : Bool :=
  match es with
  | [] => true
  | a :: rest =>
      let okA :=
        match _ha : a with
        | .const w =>
            if bop == .and && w == 4294967295#64 then true
            else if isBinopImmOk bop w then true
            else decide (idx + 1 ≤ 15)
        | _ => decide (idx + 1 ≤ 15) && canCompileWord env (idx + 1) a
      okA && canCompileWordOpRest env idx bop rest
termination_by sizeOf es
decreasing_by all_goals (try subst_vars); simp_wf; try omega
end

mutual
/-- Compile a single-word expression directly into `scratchReg idx` using scratch registers
`idx..15` with ZERO stack pushes/pops and immediate folding. -/
def compileWord (L : ProgLayout) (env : LocalEnv) (idx : Nat) (e : ExpHOL 64) : List (HolAsm 64) :=
  match e with
  | .const w => [.inst (.const (scratchReg idx) w)]
  | .var .local x =>
      match env.lookup x with
      | some slot => [.inst (.mem .load (scratchReg idx) (.addr R_FP (BitVec.ofInt 64 slot.fpOffset)))]
      | none => []
  | .var .global g =>
      match L.globalIdx g with
      | some gi => [.inst (.mem .load (scratchReg idx) (.addr R_GP (BitVec.ofNat 64 (8 * gi))))]
      | none => []
  | .baseAddr => [.inst (.arith (.binop .or (scratchReg idx) R_BASE (.reg R_BASE)))]
  | .topAddr => [.inst (.const (scratchReg idx) (BitVec.ofNat 64 heapEnd))]
  | .bytesInWord => [.inst (.const (scratchReg idx) 8)]
  | .rfield fidx (.var .local x) =>
      match env.lookup x with
      | some slot =>
          match slot.shape with
          | .comb shs =>
              match fieldWordOffset shs fidx with
              | some (woff, _) =>
                  [.inst (.mem .load (scratchReg idx) (.addr R_FP (BitVec.ofInt 64 (slot.fpOffset - 8 * (woff : Int)))))]
              | none => []
          | _ => []
      | none => []
  | .load .one addr =>
      let dst := scratchReg idx
      match h : addr with
      | .op .add [b, .const c] =>
          if isImm12 c then
            compileWord L env idx b ++ [.inst (.mem .load dst (.addr dst c))]
          else
            compileWord L env idx addr ++ [.inst (.mem .load dst (.addr dst 0))]
      | .op .add [b, .const c1, .const c2] =>
          let c := c1 + c2
          if isImm12 c then
            compileWord L env idx b ++ [.inst (.mem .load dst (.addr dst c))]
          else
            compileWord L env idx addr ++ [.inst (.mem .load dst (.addr dst 0))]
      | _ =>
          compileWord L env idx addr ++ [.inst (.mem .load dst (.addr dst 0))]
  | .loadByte addr =>
      let dst := scratchReg idx
      match h : addr with
      | .op .add [b, .const c] =>
          if isImm12 c then
            compileWord L env idx b ++ [.inst (.mem .load8 dst (.addr dst c))]
          else
            compileWord L env idx addr ++ [.inst (.mem .load8 dst (.addr dst 0))]
      | .op .add [b, .const c1, .const c2] =>
          let c := c1 + c2
          if isImm12 c then
            compileWord L env idx b ++ [.inst (.mem .load8 dst (.addr dst c))]
          else
            compileWord L env idx addr ++ [.inst (.mem .load8 dst (.addr dst 0))]
      | _ =>
          compileWord L env idx addr ++ [.inst (.mem .load8 dst (.addr dst 0))]
  | .op bop es =>
      match es with
      | [] =>
          match binopIdentity bop with
          | some idVal => [.inst (.const (scratchReg idx) idVal)]
          | none => []
      | e0 :: rest =>
          compileWord L env idx e0 ++ compileWordOpRest L env idx bop rest
  | .panop .mul [e1, e2] =>
      let dst := scratchReg idx
      let r2 := scratchReg (idx + 1)
      let rhi := scratchReg (idx + 2)
      compileWord L env idx e1 ++
      compileWord L env (idx + 1) e2 ++
      [.inst (.arith (.longMul rhi dst dst r2))]
  | .shift sh e1 e2 =>
      let dst := scratchReg idx
      match _h2 : e2 with
      | .const k =>
          if k.toNat == 0 then
            compileWord L env idx e1
          else if k.toNat < 64 then
            compileWord L env idx e1 ++ [.inst (.arith (.shift sh dst dst (.imm k)))]
          else
            compileWord L env idx e1 ++
            compileWord L env (idx + 1) e2 ++
            [.inst (.arith (.shift sh dst dst (.reg (scratchReg (idx + 1)))))]
      | _ =>
          compileWord L env idx e1 ++
          compileWord L env (idx + 1) e2 ++
          [.inst (.arith (.shift sh dst dst (.reg (scratchReg (idx + 1)))))]
  | .cmp cmp e1 e2 =>
      let dst := scratchReg idx
      let r1 := scratchReg (idx + 1)
      let r2 := scratchReg (idx + 2)
      let skipOff : BitVec 64 := BitVec.ofNat 64 (cmpInstBytes cmp + 4)
      compileWord L env (idx + 1) e1 ++
      compileWord L env (idx + 2) e2 ++
      [ .inst (.const dst 1),
        .jumpCmp cmp r1 (.reg r2) skipOff,
        .inst (.const dst 0) ]
  | _ => []
termination_by sizeOf e
decreasing_by all_goals (try subst_vars); simp_wf; try omega

def compileWordOpRest (L : ProgLayout) (env : LocalEnv) (idx : Nat) (bop : BinOp)
    (es : List (ExpHOL 64)) : List (HolAsm 64) :=
  match es with
  | [] => []
  | a :: rest =>
      let dst := scratchReg idx
      let codeA :=
        match _ha : a with
        | .const w =>
            if bop == .and && w == 4294967295#64 then
              [ .inst (.arith (.shift .lsl dst dst (.imm 32))),
                .inst (.arith (.shift .lsr dst dst (.imm 32))) ]
            else if isBinopImmOk bop w then
              [.inst (.arith (.binop bop dst dst (.imm w)))]
            else
              [.inst (.const (scratchReg (idx + 1)) w),
               .inst (.arith (.binop bop dst dst (.reg (scratchReg (idx + 1)))))]
        | _ =>
            compileWord L env (idx + 1) a ++
            [.inst (.arith (.binop bop dst dst (.reg (scratchReg (idx + 1)))))]
      codeA ++ compileWordOpRest L env idx bop rest
termination_by sizeOf es
decreasing_by all_goals (try subst_vars); simp_wf; try omega
end

mutual
/-- Stack-machine fallback compiler for multi-word or deep expressions. -/
def compileExpStack (L : ProgLayout) (env : LocalEnv) (e : ExpHOL 64) : List (HolAsm 64) :=
  match e with
  | .const w =>
      [.inst (.const R_T0 w)] ++ emitPush R_T0
  | .var .local x =>
      match env.lookup x with
      | some slot => emitPushWordsFrom R_FP slot.fpOffset (-8) (shapeWords slot.shape)
      | none => []
  | .var .global g =>
      match L.globalIdx g with
      | some idx =>
          [.inst (.mem .load R_T0 (.addr R_GP (BitVec.ofNat 64 (8 * idx))))] ++ emitPush R_T0
      | none => []
  | .baseAddr => emitPush R_BASE
  | .topAddr => [.inst (.const R_T0 (BitVec.ofNat 64 heapEnd))] ++ emitPush R_T0
  | .bytesInWord => [.inst (.const R_T0 8)] ++ emitPush R_T0
  | .rstruct es => compileExpList L env es
  | .rfield idx e =>
      match e with
      | .var .local x =>
          match env.lookup x with
          | some slot =>
              match slot.shape with
              | .comb shs =>
                  match fieldWordOffset shs idx with
                  | some (woff, fsh) =>
                      emitPushWordsFrom R_FP (slot.fpOffset - 8 * (woff : Int)) (-8) (shapeWords fsh)
                  | none => []
              | _ => []
          | none => []
      | _ => []
  | .load sh addr =>
      compileExp L env addr ++
      emitPop R_T0 ++
      emitPushWordsFrom R_T0 0 8 (shapeWords sh)
  | .loadByte addr =>
      compileExp L env addr ++
      emitPop R_T0 ++
      [.inst (.mem .load8 R_T1 (.addr R_T0 0))] ++
      emitPush R_T1
  | .op bop es =>
      match es with
      | [] =>
          match binopIdentity bop with
          | some idVal => [.inst (.const R_T0 idVal)] ++ emitPush R_T0
          | none => []
      | e0 :: rest =>
          compileExp L env e0 ++ compileOpRest L env bop rest
  | .panop .mul [e1, e2] =>
      compileExp L env e1 ++
      compileExp L env e2 ++
      emitPop R_T1 ++
      emitPop R_T0 ++
      [.inst (.arith (.longMul R_T2 R_T0 R_T0 R_T1))] ++
      emitPush R_T0
  | .panop _ _ => []
  | .shift sh e1 e2 =>
      compileExp L env e1 ++
      compileExp L env e2 ++
      emitPop R_T1 ++
      emitPop R_T0 ++
      [.inst (.arith (.shift sh R_T0 R_T0 (.reg R_T1)))] ++
      emitPush R_T0
  | .cmp cmp e1 e2 =>
      let skipOff : BitVec 64 := BitVec.ofNat 64 (cmpInstBytes cmp + 4)
      compileExp L env e1 ++
      compileExp L env e2 ++
      emitPop R_T1 ++
      emitPop R_T0 ++
      [ .inst (.const R_T2 1),
        .jumpCmp cmp R_T0 (.reg R_T1) skipOff,
        .inst (.const R_T2 0) ] ++
      emitPush R_T2
  | .nstruct _ _ => []
  | .nfield _ _ => []
  | .load32 _ => []
termination_by (sizeOf e, 0)
decreasing_by all_goals simp_wf; omega

/-- Compile `e : ExpHOL 64` to `HolAsm 64` instructions pushing `flatten value` onto stack.
Uses the zero-spill register-stack `compileWord` whenever possible! -/
def compileExp (L : ProgLayout) (env : LocalEnv) (e : ExpHOL 64) : List (HolAsm 64) :=
  if canCompileWord env 0 e then compileWord L env 0 e ++ emitPush (scratchReg 0)
  else compileExpStack L env e
termination_by (sizeOf e, 1)

def compileExpList (L : ProgLayout) (env : LocalEnv) (es : List (ExpHOL 64)) : List (HolAsm 64) :=
  match es with
  | [] => []
  | e :: es => compileExp L env e ++ compileExpList L env es
termination_by (sizeOf es, 0)
decreasing_by all_goals simp_wf; omega

def compileOpRest (L : ProgLayout) (env : LocalEnv) (bop : BinOp)
    (es : List (ExpHOL 64)) : List (HolAsm 64) :=
  match es with
  | [] => []
  | e :: rest =>
      compileExp L env e ++
      emitPop R_T1 ++
      emitPop R_T0 ++
      [.inst (.arith (.binop bop R_T0 R_T0 (.reg R_T1)))] ++
      emitPush R_T0 ++
      compileOpRest L env bop rest
termination_by (sizeOf es, 0)
decreasing_by all_goals simp_wf; omega
end

/-! ## Local slot allocator (counts total `dec`/`decCall` frame words) -/

/-- Compute total frame words needed below `R_FP` starting from `nextSlot`. -/
def countFrameWords (nextSlot : Nat) : ProgHOL 64 → Nat
  | .skip | .assign _ _ _ | .store _ _ | .store32 _ _ | .storeByte _ _
  | .return _ | .raise _ _ | .break | .continue | .tick | .annot _ _
  | .shMemLoad _ _ _ _ | .shMemStore _ _ _ | .extCall _ _ _ _ _ | .primitive _ _ _ => nextSlot
  | .seq p1 p2 => max (countFrameWords nextSlot p1) (countFrameWords nextSlot p2)
  | .ite _ p1 p2 => max (countFrameWords nextSlot p1) (countFrameWords nextSlot p2)
  | .while _ body => countFrameWords nextSlot body
  | .dec _ sh _ body => countFrameWords (nextSlot + shapeWords sh) body
  | .decCall _ sh _ _ cont => countFrameWords (nextSlot + shapeWords sh) cont
  | .call info _ _ =>
      match info with
      | some (_, some (_, _, hbody)) => countFrameWords nextSlot hbody
      | _ => nextSlot

/-- Compile a 1-word condition expression directly into `R_T0 = scratchReg 0` (zero stack traffic when `canCompileWord`). -/
def compileCond (L : ProgLayout) (env : LocalEnv) (cond : ExpHOL 64) : List (HolAsm 64) :=
  if canCompileWord env 0 cond then compileWord L env 0 cond
  else compileExp L env cond ++ emitPop R_T0

/-! ## Exact statement byte length (independent of PCs and jump targets!) -/

/-- Exact byte length of `compileStmt`, computed without knowing `curPc`, `epiPc`, or `breakPc`.
Relies only on every intra-function `.jump` being 4 bytes (verified by `< 1 MiB` check) and
every `emitCall` being 8 bytes. -/
def stmtBytes (L : ProgLayout) (env : LocalEnv) (nextSlot : Nat) : ProgHOL 64 → Nat
  | .skip => 0
  | .seq p1 p2 => stmtBytes L env nextSlot p1 + stmtBytes L env nextSlot p2
  | .dec x sh e body =>
      let w := shapeWords sh
      let slotOff : Int := -8 * ((nextSlot + 1 : Nat) : Int)
      let env' : LocalEnv := { name := x, shape := sh, fpOffset := slotOff } :: env
      let initBytes :=
        if isOneShape sh && canCompileWord env 0 e then
          progBytesLen (compileWord L env 0 e) +
          instBytes (.inst (.mem .store (scratchReg 0) (.addr R_FP (BitVec.ofInt 64 slotOff))))
        else
          progBytesLen (compileExp L env e) +
          progBytesLen (emitPopWordsTo R_FP slotOff (-8) w)
      initBytes + stmtBytes L env' (nextSlot + w) body
  | .assign .local x e =>
      match env.lookup x with
      | some slot =>
          if isOneShape slot.shape && canCompileWord env 0 e then
            progBytesLen (compileWord L env 0 e) +
            instBytes (.inst (.mem .store (scratchReg 0) (.addr R_FP (BitVec.ofInt 64 slot.fpOffset))))
          else
            progBytesLen (compileExp L env e) +
            progBytesLen (emitPopWordsTo R_FP slot.fpOffset (-8) (shapeWords slot.shape))
      | none => 0
  | .assign .global g e =>
      match L.globalIdx g with
      | some idx =>
          if canCompileWord env 0 e then
            progBytesLen (compileWord L env 0 e) +
            instBytes (.inst (.mem .store (scratchReg 0) (.addr R_GP (BitVec.ofNat 64 (8 * idx)))))
          else
            progBytesLen (compileExp L env e) +
            progBytesLen (emitPop R_T0) +
            instBytes (.inst (.mem .store R_T0 (.addr R_GP (BitVec.ofNat 64 (8 * idx)))))
      | none => 0
  | .store addr e =>
      match inferExpShape env e with
      | some sh =>
          let (base, off) := splitAddrImm addr
          if isOneShape sh && canCompileWord env 0 base && canCompileWord env 1 e then
            progBytesLen (compileWord L env 0 base) +
            progBytesLen (compileWord L env 1 e) +
            instBytes (.inst (.mem .store (scratchReg 1) (.addr (scratchReg 0) off)))
          else
            let w := shapeWords sh
            progBytesLen (compileExp L env addr) +
            progBytesLen (compileExp L env e) +
            instBytes (.inst (.mem .load R_T0 (.addr R_SP (BitVec.ofNat 64 (8 * w))))) +
            progBytesLen (emitPopWordsTo R_T0 0 8 w) +
            progBytesLen (emitAddSp 8)
      | none => 0
  | .storeByte addr e =>
      let (base, off) := splitAddrImm addr
      if canCompileWord env 0 base && canCompileWord env 1 e then
        progBytesLen (compileWord L env 0 base) +
        progBytesLen (compileWord L env 1 e) +
        instBytes (.inst (.mem .store8 (scratchReg 1) (.addr (scratchReg 0) off)))
      else
        progBytesLen (compileExp L env addr) +
        progBytesLen (compileExp L env e) +
        progBytesLen (emitPop R_T1) +
        progBytesLen (emitPop R_T0) +
        instBytes (.inst (.mem .store8 R_T1 (.addr R_T0 0)))
  | .ite cond p1 p2 =>
      let lenCond := progBytesLen (compileCond L env cond)
      let len1 := stmtBytes L env nextSlot p1
      let len2 := stmtBytes L env nextSlot p2
      lenCond + jumpCmpImmBytes (len1 + 4) + len1 + 4 + len2
  | .while cond body =>
      let lenCond := progBytesLen (compileCond L env cond)
      let lenBody := stmtBytes L env nextSlot body
      lenCond + jumpCmpImmBytes (lenBody + 4) + lenBody + 4
  | .break => 4
  | .return e =>
      match inferExpShape env e with
      | some sh =>
          progBytesLen (compileExp L env e) +
          progBytesLen (emitPopToRetRegs (shapeWords sh)) +
          instBytes (.inst (.const R_EXN 0)) + 4
      | none => 0
  | .raise eid e =>
      match L.exnId eid with
      | some id =>
          progBytesLen (compileExp L env e) +
          progBytesLen (emitPop R_RET0) +
          instBytes (.inst (.const R_EXN (BitVec.ofNat 64 id))) + 4
      | none => 0
  | .primitive v .addCarry [e1, e2, e3] =>
      match env.lookup v with
      | some slot =>
          progBytesLen (compileExp L env e1) +
          progBytesLen (compileExp L env e2) +
          progBytesLen (compileExp L env e3) +
          progBytesLen (emitPop R_T3) +
          progBytesLen (emitPop R_T2) +
          progBytesLen (emitPop R_T1) +
          instBytes (.inst (.arith (.addCarry R_T0 R_T1 R_T2 R_T3))) +
          instBytes (.inst (.mem .store R_T0 (.addr R_FP (BitVec.ofInt 64 slot.fpOffset)))) +
          instBytes (.inst (.mem .store R_T3 (.addr R_FP (BitVec.ofInt 64 (slot.fpOffset - 8)))))
      | none => 0
  | .shMemLoad .opW .local v addr =>
      match env.lookup v with
      | some slot =>
          progBytesLen (compileExp L env addr) +
          progBytesLen (emitPop R_A0) +
          8 + -- emitCall to mmioReadWPc
          instBytes (.inst (.mem .store R_A0 (.addr R_FP (BitVec.ofInt 64 slot.fpOffset))))
      | none => 0
  | .shMemStore _ addr val =>
      progBytesLen (compileExp L env addr) +
      progBytesLen (compileExp L env val) +
      progBytesLen (emitPop R_A1) +
      progBytesLen (emitPop R_A0) +
      8 -- emitCall to mmioWriteWPc / mmioWrite8Pc
  | .extCall _ p1 l1 p2 l2 =>
      progBytesLen (compileExp L env p1) +
      progBytesLen (compileExp L env l1) +
      progBytesLen (compileExp L env p2) +
      progBytesLen (compileExp L env l2) +
      progBytesLen (emitPop R_A3) +
      progBytesLen (emitPop R_A2) +
      progBytesLen (emitPop R_A1) +
      progBytesLen (emitPop R_A0) +
      8 -- emitCall to extCallPc
  | .call info fname args =>
      match L.lookupFn fname with
      | none => 0
      | some fmeta =>
          let argW := paramsWords fmeta.params
          let retW := shapeWords fmeta.returnShape
          let prefixLen :=
            progBytesLen (compileExpList L env args) +
            8 + -- emitCall
            progBytesLen (emitAddSp (8 * (argW : Int)))
          match info with
          | none => prefixLen + 4 -- jump to epilogue
          | some (retTarget, handler) =>
              let storeRetLen :=
                match retTarget with
                | none => 0
                | some (.local, x) =>
                    match env.lookup x with
                    | some slot => progBytesLen (emitStoreRetRegs R_FP slot.fpOffset (-8) retW)
                    | none => 0
                | some (.global, g) =>
                    match L.globalIdx g with
                    | some idx =>
                        instBytes (.inst (.mem .store R_RET0 (.addr R_GP (BitVec.ofNat 64 (8 * idx)))))
                    | none => 0
              match handler with
              | none =>
                  -- jumpZero R_EXN 4; jump epiPc; storeRet
                  prefixLen + jumpCmpImmBytes 4 + 4 + storeRetLen
              | some (hid, hvar, hbody) =>
                  match L.exnId hid, env.lookup hvar with
                  | some id, some hslot =>
                      let hMatchLen :=
                        instBytes (.inst (.mem .store R_RET0 (.addr R_FP (BitVec.ofInt 64 hslot.fpOffset)))) +
                        instBytes (.inst (.const R_EXN 0)) +
                        stmtBytes L env nextSlot hbody
                      -- exnBlock: jumpNeImm R_EXN id (hMatchLen + 4); hMatch; jump end; jump epi
                      -- normalBlock: storeRet; jump over exnBlock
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
          progBytesLen (compileExpList L env args) +
          8 + -- emitCall
          progBytesLen (emitAddSp (8 * (argW : Int))) +
          jumpCmpImmBytes 4 + 4 +
          progBytesLen (emitStoreRetRegs R_FP slotOff (-8) w) +
          stmtBytes L env' (nextSlot + w) cont
  | _ => 0

/-! ## Statement compiler (`ProgHOL 64 → List (HolAsm 64)`) -/

def compileStmt (L : ProgLayout) (env : LocalEnv) (nextSlot : Nat)
    (curPc epiPc : Nat) (breakPc : Option Nat) : ProgHOL 64 → List (HolAsm 64)
  | .skip => []
  | .seq p1 p2 =>
      let c1 := compileStmt L env nextSlot curPc epiPc breakPc p1
      let c2 := compileStmt L env nextSlot (curPc + stmtBytes L env nextSlot p1) epiPc breakPc p2
      c1 ++ c2
  | .dec x sh e body =>
      let w := shapeWords sh
      let slotOff : Int := -8 * ((nextSlot + 1 : Nat) : Int)
      let env' : LocalEnv := { name := x, shape := sh, fpOffset := slotOff } :: env
      let cInit :=
        if isOneShape sh && canCompileWord env 0 e then
          compileWord L env 0 e ++ [.inst (.mem .store (scratchReg 0) (.addr R_FP (BitVec.ofInt 64 slotOff)))]
        else
          compileExp L env e ++ emitPopWordsTo R_FP slotOff (-8) w
      let pcBody := curPc + progBytesLen cInit
      cInit ++ compileStmt L env' (nextSlot + w) pcBody epiPc breakPc body
  | .assign .local x e =>
      match env.lookup x with
      | some slot =>
          if isOneShape slot.shape && canCompileWord env 0 e then
            compileWord L env 0 e ++ [.inst (.mem .store (scratchReg 0) (.addr R_FP (BitVec.ofInt 64 slot.fpOffset)))]
          else
            compileExp L env e ++ emitPopWordsTo R_FP slot.fpOffset (-8) (shapeWords slot.shape)
      | none => []
  | .assign .global g e =>
      match L.globalIdx g with
      | some idx =>
          if canCompileWord env 0 e then
            compileWord L env 0 e ++ [.inst (.mem .store (scratchReg 0) (.addr R_GP (BitVec.ofNat 64 (8 * idx))))]
          else
            compileExp L env e ++ emitPop R_T0 ++
            [.inst (.mem .store R_T0 (.addr R_GP (BitVec.ofNat 64 (8 * idx))))]
      | none => []
  | .store addr e =>
      match inferExpShape env e with
      | some sh =>
          let (base, off) := splitAddrImm addr
          if isOneShape sh && canCompileWord env 0 base && canCompileWord env 1 e then
            compileWord L env 0 base ++
            compileWord L env 1 e ++
            [.inst (.mem .store (scratchReg 1) (.addr (scratchReg 0) off))]
          else
            let w := shapeWords sh
            compileExp L env addr ++
            compileExp L env e ++
            [.inst (.mem .load R_T0 (.addr R_SP (BitVec.ofNat 64 (8 * w))))] ++
            emitPopWordsTo R_T0 0 8 w ++
            emitAddSp 8
      | none => []
  | .storeByte addr e =>
      let (base, off) := splitAddrImm addr
      if canCompileWord env 0 base && canCompileWord env 1 e then
        compileWord L env 0 base ++
        compileWord L env 1 e ++
        [.inst (.mem .store8 (scratchReg 1) (.addr (scratchReg 0) off))]
      else
        compileExp L env addr ++
        compileExp L env e ++
        emitPop R_T1 ++
        emitPop R_T0 ++
        [.inst (.mem .store8 R_T1 (.addr R_T0 0))]
  | .ite cond p1 p2 =>
      let cCond := compileCond L env cond
      let len1 := stmtBytes L env nextSlot p1
      let len2 := stmtBytes L env nextSlot p2
      let jZero := emitJumpCmpImm .equal R_T0 0 (len1 + 4)
      let pc1 := curPc + progBytesLen cCond + jumpCmpImmBytes (len1 + 4)
      let c1 := compileStmt L env nextSlot pc1 epiPc breakPc p1
      let pcJmpEnd := pc1 + len1
      let jEnd := emitJump pcJmpEnd (pcJmpEnd + 4 + len2)
      let pc2 := pcJmpEnd + 4
      let c2 := compileStmt L env nextSlot pc2 epiPc breakPc p2
      cCond ++ jZero ++ c1 ++ jEnd ++ c2
  | .while cond body =>
      let cCond := compileCond L env cond
      let lenBody := stmtBytes L env nextSlot body
      let jZero := emitJumpCmpImm .equal R_T0 0 (lenBody + 4)
      let pcBody := curPc + progBytesLen cCond + jumpCmpImmBytes (lenBody + 4)
      let pcBack := pcBody + lenBody
      let pcEnd := pcBack + 4
      let cBody := compileStmt L env nextSlot pcBody epiPc (some pcEnd) body
      let jBack := emitJump pcBack curPc
      cCond ++ jZero ++ cBody ++ jBack
  | .break =>
      match breakPc with
      | some target => emitJump curPc target
      | none => []
  | .return e =>
      match inferExpShape env e with
      | some sh =>
          let ce := compileExp L env e
          let popR := emitPopToRetRegs (shapeWords sh)
          let clr := [.inst (.const R_EXN 0)]
          let pcJmp := curPc + progBytesLen ce + progBytesLen popR + progBytesLen clr
          ce ++ popR ++ clr ++ emitJump pcJmp epiPc
      | none => []
  | .raise eid e =>
      match L.exnId eid with
      | some id =>
          let ce := compileExp L env e
          let popR := emitPop R_RET0
          let setE := [.inst (.const R_EXN (BitVec.ofNat 64 id))]
          let pcJmp := curPc + progBytesLen ce + progBytesLen popR + progBytesLen setE
          ce ++ popR ++ setE ++ emitJump pcJmp epiPc
      | none => []
  | .primitive v .addCarry [e1, e2, e3] =>
      match env.lookup v with
      | some slot =>
          compileExp L env e1 ++
          compileExp L env e2 ++
          compileExp L env e3 ++
          emitPop R_T3 ++
          emitPop R_T2 ++
          emitPop R_T1 ++
          [ .inst (.arith (.addCarry R_T0 R_T1 R_T2 R_T3)),
            .inst (.mem .store R_T0 (.addr R_FP (BitVec.ofInt 64 slot.fpOffset))),
            .inst (.mem .store R_T3 (.addr R_FP (BitVec.ofInt 64 (slot.fpOffset - 8)))) ]
      | none => []
  | .shMemLoad .opW .local v addr =>
      match env.lookup v with
      | some slot =>
          let cAddr := compileExp L env addr ++ emitPop R_A0
          let pcCall := curPc + progBytesLen cAddr
          cAddr ++
          emitCall pcCall L.mmioReadWPc ++
          [.inst (.mem .store R_A0 (.addr R_FP (BitVec.ofInt 64 slot.fpOffset)))]
      | none => []
  | .shMemStore opSize addr val =>
      let cArgs := compileExp L env addr ++ compileExp L env val ++ emitPop R_A1 ++ emitPop R_A0
      let pcCall := curPc + progBytesLen cArgs
      let stubPc := match opSize with | .opW => L.mmioWriteWPc | _ => L.mmioWrite8Pc
      cArgs ++ emitCall pcCall stubPc
  | .extCall name p1 l1 p2 l2 =>
      match L.extCallPc name with
      | some targetPc =>
          let cArgs := compileExp L env p1 ++ compileExp L env l1 ++
                       compileExp L env p2 ++ compileExp L env l2 ++
                       emitPop R_A3 ++ emitPop R_A2 ++ emitPop R_A1 ++ emitPop R_A0
          let pcCall := curPc + progBytesLen cArgs
          cArgs ++ emitCall pcCall targetPc
      | none => []
  | .call info fname args =>
      match L.lookupFn fname with
      | none => []
      | some fmeta =>
          let argW := paramsWords fmeta.params
          let retW := shapeWords fmeta.returnShape
          let cArgs := compileExpList L env args
          let pcCall := curPc + progBytesLen cArgs
          let cCall := emitCall pcCall fmeta.entryPc
          let cPopArgs := emitAddSp (8 * (argW : Int))
          let pcAfterCall := pcCall + 8 + progBytesLen cPopArgs
          let cPrefix := cArgs ++ cCall ++ cPopArgs
          match info with
          | none => cPrefix ++ emitJump pcAfterCall epiPc
          | some (retTarget, handler) =>
              let cStoreRet :=
                match retTarget with
                | none => []
                | some (.local, x) =>
                    match env.lookup x with
                    | some slot => emitStoreRetRegs R_FP slot.fpOffset (-8) retW
                    | none => []
                | some (.global, g) =>
                    match L.globalIdx g with
                    | some idx =>
                        [.inst (.mem .store R_RET0 (.addr R_GP (BitVec.ofNat 64 (8 * idx))))]
                    | none => []
              match handler with
              | none =>
                  let jOk := emitJumpCmpImm .equal R_EXN 0 4
                  let pcJmpEpi := pcAfterCall + jumpCmpImmBytes 4
                  cPrefix ++ jOk ++ emitJump pcJmpEpi epiPc ++ cStoreRet
              | some (hid, hvar, hbody) =>
                  match L.exnId hid, env.lookup hvar with
                  | some id, some hslot =>
                      let hStore :=
                        [ .inst (.mem .store R_RET0 (.addr R_FP (BitVec.ofInt 64 hslot.fpOffset))),
                          .inst (.const R_EXN 0) ]
                      let hBodyLen := stmtBytes L env nextSlot hbody
                      let hMatchLen := progBytesLen hStore + hBodyLen
                      let exnBlockLen := jumpCmpImmBytes (hMatchLen + 4) + hMatchLen + 4 + 4
                      let normalBlockLen := progBytesLen cStoreRet + 4
                      let jExn := emitJumpCmpImm .notEqual R_EXN 0 normalBlockLen
                      let pcNormal := pcAfterCall + jumpCmpImmBytes normalBlockLen
                      let pcJmpOverExn := pcNormal + progBytesLen cStoreRet
                      let pcExn := pcJmpOverExn + 4
                      let pcEnd := pcExn + exnBlockLen
                      let jOverExn := emitJump pcJmpOverExn pcEnd
                      let jMismatch := emitJumpCmpImm .notEqual R_EXN (BitVec.ofNat 64 id) (hMatchLen + 4)
                      let pcHMatch := pcExn + jumpCmpImmBytes (hMatchLen + 4)
                      let pcHBody := pcHMatch + progBytesLen hStore
                      let cHBody := compileStmt L env nextSlot pcHBody epiPc breakPc hbody
                      let pcHSkip := pcHBody + hBodyLen
                      let jHSkip := emitJump pcHSkip pcEnd
                      let pcPropagate := pcHSkip + 4
                      let jPropagate := emitJump pcPropagate epiPc
                      cPrefix ++ jExn ++ cStoreRet ++ jOverExn ++
                      jMismatch ++ hStore ++ cHBody ++ jHSkip ++ jPropagate
                  | _, _ => []
  | .decCall x sh fname args cont =>
      match L.lookupFn fname with
      | none => []
      | some fmeta =>
          let argW := paramsWords fmeta.params
          let w := shapeWords sh
          let slotOff : Int := -8 * ((nextSlot + 1 : Nat) : Int)
          let env' : LocalEnv := { name := x, shape := sh, fpOffset := slotOff } :: env
          let cArgs := compileExpList L env args
          let pcCall := curPc + progBytesLen cArgs
          let cCall := emitCall pcCall fmeta.entryPc
          let cPopArgs := emitAddSp (8 * (argW : Int))
          let pcAfterCall := pcCall + 8 + progBytesLen cPopArgs
          let jOk := emitJumpCmpImm .equal R_EXN 0 4
          let pcJmpEpi := pcAfterCall + jumpCmpImmBytes 4
          let jEpi := emitJump pcJmpEpi epiPc
          let cStore := emitStoreRetRegs R_FP slotOff (-8) w
          let pcCont := pcJmpEpi + 4 + progBytesLen cStore
          let cCont := compileStmt L env' (nextSlot + w) pcCont epiPc breakPc cont
          cArgs ++ cCall ++ cPopArgs ++ jOk ++ jEpi ++ cStore ++ cCont
  | _ => []

/-! ## Function Prologue, Epilogue, and Full Function Compilation -/

/-- Function prologue: save `(old_FP, old_RA)`, set `R_FP := R_SP`, reserve `frameWords` words. -/
def emitPrologue (frameWords : Nat) : List (HolAsm 64) :=
  [ .inst (.arith (.binop .add R_SP R_SP (.imm (BitVec.ofInt 64 (-16))))),
    .inst (.mem .store R_FP (.addr R_SP 0)),
    .inst (.mem .store R_RA (.addr R_SP 8)),
    .inst (.arith (.binop .or R_FP R_SP (.reg R_SP))) ] ++
  emitAddSp (-8 * (frameWords : Int))

/-- Function epilogue: restore `R_SP := R_FP`, pop `(old_FP, old_RA)`, return via `R_RA`. -/
def emitEpilogue : List (HolAsm 64) :=
  [ .inst (.arith (.binop .or R_SP R_FP (.reg R_FP))),
    .inst (.mem .load R_FP (.addr R_SP 0)),
    .inst (.mem .load R_RA (.addr R_SP 8)),
    .inst (.arith (.binop .add R_SP R_SP (.imm 16))),
    .jumpReg R_RA ]

def prologueBytes (frameWords : Nat) : Nat :=
  if frameWords = 0 then 16 else 20

def epilogueBytes : Nat := 20

theorem epilogueBytes_eq : progBytesLen emitEpilogue = epilogueBytes := by decide

/-- Compile a single Pancake function declaration at `entryPc`. -/
def compileFunction (L : ProgLayout) (entryPc : Nat)
    (params : List (MlS × ShapeHOL)) (body : ProgHOL 64) : List (HolAsm 64) :=
  let frameW := countFrameWords 0 body
  let env := initParamEnv params
  let pBytes := prologueBytes frameW
  let bBytes := stmtBytes L env 0 body
  let bodyPc := entryPc + pBytes
  let epiPc := bodyPc + bBytes
  emitPrologue frameW ++ compileStmt L env 0 bodyPc epiPc none body ++ emitEpilogue

/-! ## MMIO Stubs (24 bytes total at `anchorPc`) and Bootstrap (at `initialPc`) -/

/-- The 3 shared MMIO stubs (8 bytes each, 24 bytes total) placed at `anchorPc`:
  +0:  `LD r10, 0(r10)` ; `JALR x0, x1, 0`   (mappedRead, 8B)
  +8:  `SD r11, 0(r10)` ; `JALR x0, x1, 0`   (mappedWrite, 8B)
  +16: `SB r11, 0(r10)` ; `JALR x0, x1, 0`   (mappedWrite, 1B) -/
def mmioStubs : List (HolAsm 64) :=
  [ .inst (.mem .load R_A0 (.addr R_A0 0)),
    .jumpReg R_RA,
    .inst (.mem .store R_A1 (.addr R_A0 0)),
    .jumpReg R_RA,
    .inst (.mem .store8 R_A1 (.addr R_A0 0)),
    .jumpReg R_RA ]

theorem mmioStubs_bytes : progBytesLen mmioStubs = 24 := by decide

/-- Bootstrap sequence at `initialPc = 0x80000000`:
1. Initialize `R_BASE := sourceBase`, `R_GP := heapEnd`, `R_SP := ramEnd`, `R_EXN := 0`.
2. Write the 5 `Guest.startupHeaders` words into `[sourceBase, sourceBase + 40)`.
3. Call `main` (at `mainPc`).
4. Set `R_A0 := 0` and jump to `haltPc`. -/
def emitStartupHeader (idx : Nat) (w : BitVec 64) : List (HolAsm 64) :=
  [ .inst (.const R_T0 w),
    .inst (.mem .store R_T0 (.addr R_BASE (BitVec.ofNat 64 (8 * idx)))) ]

def emitStartupHeaders : List (HolAsm 64) :=
  (List.range Guest.startupHeaders.length).flatMap fun i =>
    emitStartupHeader i (Guest.startupHeaders[i]?.getD 0)

def bootstrapPrefix : List (HolAsm 64) :=
  [ .inst (.const R_BASE (BitVec.ofNat 64 sourceBase)),
    .inst (.const R_GP (BitVec.ofNat 64 heapEnd)),
    .inst (.const R_SP (BitVec.ofNat 64 ramEnd)),
    .inst (.const R_EXN 0) ] ++
  emitStartupHeaders

def bootstrapAnchorPc : Nat := 0x80000200

/-- Active bootstrap instructions (before padding to `bootstrapAnchorPc`). -/
def bootstrapCore (mainPc : Nat) : List (HolAsm 64) :=
  let pref := bootstrapPrefix
  let pcCall := initialPc + progBytesLen pref
  let cCall := emitCall pcCall mainPc
  let cZero := [.inst (.const R_A0 0)]
  let pcJmpHalt := pcCall + 8 + progBytesLen cZero
  let haltPc := bootstrapAnchorPc - ffiOffset
  let cJmpHalt := emitJump pcJmpHalt haltPc
  pref ++ cCall ++ cZero ++ cJmpHalt

/-- Full bootstrap instructions (padded with `nopInst` up to `bootstrapAnchorPc`). -/
def compileBootstrap (mainPc : Nat) : List (HolAsm 64) :=
  let core := bootstrapCore mainPc
  let padN := (bootstrapAnchorPc - initialPc - progBytesLen core) / 4
  core ++ List.replicate padN nopInst

/-! ## Full Program Assembly → `InitE.Submission` -/

def extractGlobals : List (DeclHOL 64) → List MlS
  | [] => []
  | .decl _ g _ :: rest => g :: extractGlobals rest
  | _ :: rest => extractGlobals rest

def extractExns : List (DeclHOL 64) → List MlS
  | [] => []
  | .exnDecl e _ :: rest => e :: extractExns rest
  | _ :: rest => extractExns rest

def extractFunctions : List (DeclHOL 64) → List (MlS × List (MlS × ShapeHOL) × ProgHOL 64 × ShapeHOL)
  | [] => []
  | .function fi :: rest =>
      (fi.name, fi.params, fi.body, fi.returnShape) :: extractFunctions rest
  | _ :: rest => extractFunctions rest

/-- Build the `ProgLayout` in two tiny passes:
Pass 1 creates placeholder `FnMeta` (with `entryPc = 0`, since `stmtBytes` does NOT depend on
`entryPc`, only on `params` and `returnShape`!).
Pass 2 computes exact `entryPc` and `bodyBytes` for every function sequentially from `codeStartPc`. -/
def buildLayout (decls : List (DeclHOL 64)) : ProgLayout :=
  let globs := extractGlobals decls
  let exns := extractExns decls
  let fns := extractFunctions decls
  let dummyMetas := fns.map fun (name, params, body, retSh) =>
    { name := name, entryPc := 0, params := params, returnShape := retSh,
      frameWords := countFrameWords 0 body, bodyBytes := 0, bodySteps := 0 }
  let L0 : ProgLayout :=
    { anchorPc := bootstrapAnchorPc, globals := globs, exns := exns, fns := dummyMetas }
  let rec assignPcs (pc : Nat) :
      List (MlS × List (MlS × ShapeHOL) × ProgHOL 64 × ShapeHOL) → List FnMeta
    | [] => []
    | (name, params, body, retSh) :: rest =>
        let fw := countFrameWords 0 body
        let bBytes := stmtBytes L0 (initParamEnv params) 0 body
        let fnTotal := prologueBytes fw + bBytes + epilogueBytes
        let m : FnMeta :=
          { name := name, entryPc := pc, params := params, returnShape := retSh,
            frameWords := fw, bodyBytes := bBytes, bodySteps := 0 }
        m :: assignPcs (pc + fnTotal) rest
  { L0 with fns := assignPcs L0.codeStartPc fns }

/-- Standard FFI names for every `PanDirect` submission (2 ordinary + 3 MMIO = 5 total). -/
def directFfiNames : List HolFfiName :=
  [ .extCall (ofString "halt"),
    .extCall (ofString "trap"),
    .sharedMem .mappedRead,
    .sharedMem .mappedWrite,
    .sharedMem .mappedWrite ]

/-- Standard MMIO metadata matching `mmioStubs` at `anchorPc + {0, 8, 16}`. -/
def directMmioExtra : List ShmemInfoNum :=
  [ { nbytes := 0, addrReg := R_A0, addrOff := 0, reg := R_A0, entryPc := 0,  exitPc := 4  },
    { nbytes := 0, addrReg := R_A0, addrOff := 0, reg := R_A1, entryPc := 8,  exitPc := 12 },
    { nbytes := 1, addrReg := R_A0, addrOff := 0, reg := R_A1, entryPc := 16, exitPc := 20 } ]

/-- Compile all functions into one flat `List (HolAsm 64)` starting at `L.codeStartPc`. -/
def compileAllFunctions (L : ProgLayout) (decls : List (DeclHOL 64)) : List (HolAsm 64) :=
  let rec go : List (MlS × List (MlS × ShapeHOL) × ProgHOL 64 × ShapeHOL) →
               List FnMeta → List (HolAsm 64)
    | (name, params, body, _) :: ds, m :: ms =>
        compileFunction L m.entryPc params body ++ go ds ms
    | _, _ => []
  go (extractFunctions decls) L.fns

/-- Full compiled assembly program: bootstrap (padded to `anchorPc`) ++ `mmioStubs` ++ all functions. -/
def compileProgramAsm (decls : List (DeclHOL 64)) : List (HolAsm 64) :=
  let L := buildLayout decls
  let mainPc := (L.lookupFn (ofString "main")).map FnMeta.entryPc |>.getD L.codeStartPc
  compileBootstrap mainPc ++ mmioStubs ++ compileAllFunctions L decls

/-- Full compiled RISC-V byte image. -/
def compileProgramBytes (decls : List (DeclHOL 64)) : List (BitVec 8) :=
  (compileProgramAsm decls).flatMap riscvEnc

/-- Assemble a `InitE.Submission` for `decls` at claimed step bound `K`. -/
def mkSubmission (decls : List (DeclHOL 64)) (K : NatE) : Submission where
  code := compileProgramBytes decls
  K := K
  anchorPc := bootstrapAnchorPc
  names := directFfiNames
  first := 2
  extra := directMmioExtra

end InitECandidate.Solver.PanDirect
