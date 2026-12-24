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

def bootstrapAnchorPc : Nat := 0x80000200

/-- Start address of the ROM constant-chain pool (8-byte aligned, right after `mmioStubs`). -/
def constPoolPc : Nat := bootstrapAnchorPc + 24

/-- Little-endian 8-byte encoding of a 64-bit word. -/
def wordToBytes64 (w : BitVec 64) : List (BitVec 8) :=
  [ byteOfWord w 0, byteOfWord w 1, byteOfWord w 2, byteOfWord w 3,
    byteOfWord w 4, byteOfWord w 5, byteOfWord w 6, byteOfWord w 7 ]

def constChainsBytes : List (MlS × Nat × List (BitVec 64)) → List (BitVec 8)
  | [] => []
  | (_, _, ws) :: rest => ws.flatMap wordToBytes64 ++ constChainsBytes rest

def constChainsByteLen : List (MlS × Nat × List (BitVec 64)) → Nat
  | [] => 0
  | (_, _, ws) :: rest => 8 * ws.length + constChainsByteLen rest

theorem constChainsBytes_length (cs : List (MlS × Nat × List (BitVec 64))) :
    (constChainsBytes cs).length = constChainsByteLen cs := by
  induction cs with
  | nil => rfl
  | cons c rest ih =>
    rcases c with ⟨g, off, ws⟩
    simp only [constChainsBytes, constChainsByteLen, List.length_append, ih]
    have hws : (ws.flatMap wordToBytes64).length = 8 * ws.length := by
      induction ws with
      | nil => rfl
      | cons w ws' ihw =>
        simp only [List.flatMap_cons, List.length_append, List.length_cons, ihw]
        change 8 + 8 * ws'.length = 8 * (ws'.length + 1)
        omega
    omega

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
  constChains : List (MlS × Nat × List (BitVec 64)) := [] -- (globalName, byteOffset, words)
  fns : List FnMeta
  deriving Repr

def ProgLayout.haltFfiPc (L : ProgLayout) : Nat := L.anchorPc - 3 * ffiOffset
def ProgLayout.trapFfiPc (L : ProgLayout) : Nat := L.anchorPc - 4 * ffiOffset
def ProgLayout.haltPc (L : ProgLayout) : Nat := L.anchorPc - ffiOffset
def ProgLayout.ccachePc (L : ProgLayout) : Nat := L.anchorPc - 2 * ffiOffset
def ProgLayout.mmioReadWPc (L : ProgLayout) : Nat := L.anchorPc
def ProgLayout.mmioWriteWPc (L : ProgLayout) : Nat := L.anchorPc + 8
def ProgLayout.mmioWrite8Pc (L : ProgLayout) : Nat := L.anchorPc + 16
def ProgLayout.constPoolLen (L : ProgLayout) : Nat := constChainsByteLen L.constChains
def ProgLayout.codeStartPc (L : ProgLayout) : Nat := L.anchorPc + 24 + L.constPoolLen

def ProgLayout.lookupConstChain (L : ProgLayout) (g : MlS) (ws : List (BitVec 64)) : Option Nat :=
  match L.constChains.find? (fun e => e.1 == g) with
  | some (_, byteOff, ws') => if ws' == ws then some byteOff else none
  | none => none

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

/-! ## Constant-store chain recognizer & ROM-copy emitter -/

/-- Peel contiguous `st g + off, const_w; ...` statements off the front of a `.seq` chain. -/
def peelConstStores (g : MlS) (off : Nat) : ProgHOL 64 → List (BitVec 64) × ProgHOL 64
  | .seq (.store (.op .add [.var .global g', .const cOff]) (.const w)) rest =>
      if g' == g && cOff == BitVec.ofNat 64 off then
        let (ws, tail) := peelConstStores g (off + 8) rest
        (w :: ws, tail)
      else ([], .seq (.store (.op .add [.var .global g', .const cOff]) (.const w)) rest)
  | p => ([], p)

theorem peelConstStores_sizeOf_le (g : MlS) (off : Nat) (p : ProgHOL 64) :
    sizeOf (peelConstStores g off p).2 ≤ sizeOf p := by
  unfold peelConstStores
  split
  · rename_i g' cOff w rest
    split_ifs
    · have ih := peelConstStores_sizeOf_le g (off + 8) rest
      simp only [ProgHOL.seq.sizeOf_spec]
      omega
    · exact Nat.le_refl _
  · exact Nat.le_refl _

/-- Match a right-associated chain of `≥ 64` contiguous word stores to `[g + 0], [g + 8], ...`
whose words are stored in `L.constChains`. -/
def matchConstStoreChain (L : ProgLayout) :
    ProgHOL 64 → Option (Nat × Nat × List (BitVec 64) × ProgHOL 64)
  | .seq (.store (.op .add [.var .global g, .const cOff]) (.const w)) rest =>
      if cOff == 0#64 then
        let (ws, tail) := peelConstStores g 8 rest
        if 64 ≤ 1 + ws.length then
          match L.globalIdx g, L.lookupConstChain g (w :: ws) with
          | some gi, some poolOff => some (gi, poolOff, w :: ws, tail)
          | _, _ => none
        else none
      else none
  | _ => none

theorem matchConstStoreChain_eq_some {L : ProgLayout} {p1 p2 tail : ProgHOL 64}
    {gi poolOff : Nat} {ws : List (BitVec 64)}
    (h : matchConstStoreChain L (.seq p1 p2) = some (gi, poolOff, ws, tail)) :
    ∃ (g : MlS) (w : BitVec 64) (ws' : List (BitVec 64)),
      p1 = .store (.op .add [.var .global g, .const 0#64]) (.const w) ∧
      peelConstStores g 8 p2 = (ws', tail) ∧
      ws = w :: ws' ∧ 64 ≤ ws.length ∧
      L.globalIdx g = some gi ∧ L.lookupConstChain g ws = some poolOff := by
  cases p1 with
  | store a e =>
    cases a with
    | op bop es =>
      cases bop with
      | add =>
        match es with
        | [.var .global g, .const cOff] =>
          cases e with
          | const w =>
            simp only [matchConstStoreChain] at h
            split_ifs at h with h0 h64
            have hc0 : cOff = 0#64 := beq_iff_eq.mp h0
            subst hc0
            cases hlu1 : L.globalIdx g <;> cases hlu2 : L.lookupConstChain g (w :: (peelConstStores g 8 p2).1) <;>
              simp [hlu1, hlu2] at h
            obtain ⟨rfl, rfl, rfl, rfl⟩ := h
            exact ⟨g, w, (peelConstStores g 8 p2).1, rfl, Prod.mk.eta.symm, rfl,
              by simp only [List.length_cons]; omega, hlu1, hlu2⟩
          | _ => simp [matchConstStoreChain] at h
        | [] | [_] | _ :: _ :: _ :: _ | [.const _, _] | [.var .local _, _]
        | [.var .global _, .var _ _] | [.var .global _, .rstruct _] | [.var .global _, .rfield _ _]
        | [.var .global _, .nstruct _ _] | [.var .global _, .nfield _ _] | [.var .global _, .load _ _]
        | [.var .global _, .load32 _] | [.var .global _, .loadByte _] | [.var .global _, .op _ _]
        | [.var .global _, .panop _ _] | [.var .global _, .cmp _ _ _] | [.var .global _, .shift _ _ _]
        | [.var .global _, .baseAddr] | [.var .global _, .topAddr] | [.var .global _, .bytesInWord]
        | [.rstruct _, _] | [.rfield _ _, _] | [.nstruct _ _, _] | [.nfield _ _, _]
        | [.load _ _, _] | [.load32 _, _] | [.loadByte _, _] | [.op _ _, _] | [.panop _ _, _]
        | [.cmp _ _ _, _] | [.shift _ _ _, _] | [.baseAddr, _] | [.topAddr, _] | [.bytesInWord, _] =>
          simp [matchConstStoreChain] at h
      | _ => simp [matchConstStoreChain] at h
    | _ => simp [matchConstStoreChain] at h
  | _ => simp [matchConstStoreChain] at h

theorem matchConstStoreChain_sizeOf_lt {L : ProgLayout} {p1 p2 tail : ProgHOL 64}
    {gi poolOff : Nat} {ws : List (BitVec 64)}
    (h : matchConstStoreChain L (.seq p1 p2) = some (gi, poolOff, ws, tail)) :
    sizeOf tail < sizeOf (ProgHOL.seq p1 p2) := by
  obtain ⟨g, _, _, _, hpeel, _, _, _, _⟩ := matchConstStoreChain_eq_some h
  have hle := peelConstStores_sizeOf_le g 8 p2
  rw [hpeel] at hle
  dsimp only at hle
  simp only [ProgHOL.seq.sizeOf_spec]
  omega

def emitConstCopyChunk (count : Nat) : List (HolAsm 64) :=
  (List.range count).flatMap fun j =>
    [ .inst (.mem .load R_T0 (.addr R_T2 (BitVec.ofNat 64 (8 * j)))),
      .inst (.mem .store R_T0 (.addr R_T1 (BitVec.ofNat 64 (8 * j)))) ]

def emitConstCopyLoop (n : Nat) : List (HolAsm 64) :=
  if n ≤ 255 then
    emitConstCopyChunk n
  else
    emitConstCopyChunk 255 ++
    [ .inst (.arith (.binop .add R_T2 R_T2 (.imm 2040))),
      .inst (.arith (.binop .add R_T1 R_T1 (.imm 2040))) ] ++
    emitConstCopyLoop (n - 255)
termination_by n

def constCopyLoopSteps (n : Nat) : Nat :=
  if n ≤ 255 then 2 * n
  else 512 + constCopyLoopSteps (n - 255)
termination_by n

def compileConstStoreChain (gi poolOff n : Nat) : List (HolAsm 64) :=
  [ .inst (.mem .load R_T1 (.addr R_GP (BitVec.ofNat 64 (8 * gi)))),
    .inst (.const R_T2 (BitVec.ofNat 64 (constPoolPc + poolOff))) ] ++
  emitConstCopyLoop n

def constStoreChainSteps (poolOff n : Nat) : Nat :=
  1 + instSteps (.inst (.const R_T2 (BitVec.ofNat 64 (constPoolPc + poolOff)))) + constCopyLoopSteps n

def constStoreChainBytes (poolOff n : Nat) : Nat :=
  4 * constStoreChainSteps poolOff n

def extractStmtConstChains (p : ProgHOL 64) : List (MlS × List (BitVec 64)) :=
  match p with
  | .seq (.store (.op .add [.var .global g, .const cOff]) (.const w)) rest =>
      if cOff == 0#64 then
        let res := peelConstStores g 8 rest
        if 64 ≤ 1 + res.1.length then
          (g, w :: res.1) :: extractStmtConstChains res.2
        else extractStmtConstChains rest
      else extractStmtConstChains rest
  | .seq p1 p2 => extractStmtConstChains p1 ++ extractStmtConstChains p2
  | .dec _ _ _ b => extractStmtConstChains b
  | .while _ b => extractStmtConstChains b
  | .ite _ p1 p2 => extractStmtConstChains p1 ++ extractStmtConstChains p2
  | .call (some (_, some (_, _, hbody))) _ _ => extractStmtConstChains hbody
  | .decCall _ _ _ _ cont => extractStmtConstChains cont
  | _ => []
termination_by sizeOf p
decreasing_by
  all_goals simp_wf
  all_goals try (have h := peelConstStores_sizeOf_le g 8 rest; omega)
  all_goals try omega

def packConstChains (seen : List MlS) (off : Nat) :
    List (MlS × List (BitVec 64)) → List (MlS × Nat × List (BitVec 64))
  | [] => []
  | (g, ws) :: rest =>
      if seen.contains g then packConstChains seen off rest
      else (g, off, ws) :: packConstChains (g :: seen) (off + 8 * ws.length) rest

def extractConstChains (decls : List (DeclHOL 64)) : List (MlS × Nat × List (BitVec 64)) :=
  let rec go : List (DeclHOL 64) → List (MlS × List (BitVec 64))
    | [] => []
    | .function fi :: rest => extractStmtConstChains fi.body ++ go rest
    | _ :: rest => go rest
  packConstChains [] 0 (go decls)

/-! ## Exact statement byte length (independent of PCs and jump targets!) -/

/-- Structurally-recursive core of `stmtBytes`. When `skip > 0`, skips the leading `skip`
`.seq` heads that were already accounted for by a `ConstStoreChain` emitter. -/
def stmtBytesAux (L : ProgLayout) (env : LocalEnv) (nextSlot : Nat) (skip : Nat) : ProgHOL 64 → Nat
  | .skip => 0
  | .seq p1 p2 =>
      match skip with
      | k + 1 => stmtBytesAux L env nextSlot k p2
      | 0 =>
          match matchConstStoreChain L (.seq p1 p2) with
          | some (_, poolOff, ws, _) =>
              constStoreChainBytes poolOff ws.length +
              stmtBytesAux L env nextSlot (ws.length - 1) p2
          | none =>
              stmtBytesAux L env nextSlot 0 p1 + stmtBytesAux L env nextSlot 0 p2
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
      initBytes + stmtBytesAux L env' (nextSlot + w) 0 body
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
      let len1 := stmtBytesAux L env nextSlot 0 p1
      let len2 := stmtBytesAux L env nextSlot 0 p2
      lenCond + jumpCmpImmBytes (len1 + 4) + len1 + 4 + len2
  | .while cond body =>
      let lenCond := progBytesLen (compileCond L env cond)
      let lenBody := stmtBytesAux L env nextSlot 0 body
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
                  prefixLen + jumpCmpImmBytes 4 + 4 + storeRetLen
              | some (hid, hvar, hbody) =>
                  match L.exnId hid, env.lookup hvar with
                  | some _id, some hslot =>
                      let hMatchLen :=
                        instBytes (.inst (.mem .store R_RET0 (.addr R_FP (BitVec.ofInt 64 hslot.fpOffset)))) +
                        instBytes (.inst (.const R_EXN 0)) +
                        stmtBytesAux L env nextSlot 0 hbody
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
          stmtBytesAux L env' (nextSlot + w) 0 cont
  | _ => 0

/-- Exact byte length of `compileStmt`, computed without knowing `curPc`, `epiPc`, or `breakPc`. -/
def stmtBytes (L : ProgLayout) (env : LocalEnv) (nextSlot : Nat) : ProgHOL 64 → Nat
  | .skip => 0
  | .seq p1 p2 =>
      match matchConstStoreChain L (.seq p1 p2) with
      | some (_, poolOff, ws, _) =>
          constStoreChainBytes poolOff ws.length +
          stmtBytesAux L env nextSlot (ws.length - 1) p2
      | none =>
          stmtBytes L env nextSlot p1 + stmtBytes L env nextSlot p2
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
                  prefixLen + jumpCmpImmBytes 4 + 4 + storeRetLen
              | some (hid, hvar, hbody) =>
                  match L.exnId hid, env.lookup hvar with
                  | some _id, some hslot =>
                      let hMatchLen :=
                        instBytes (.inst (.mem .store R_RET0 (.addr R_FP (BitVec.ofInt 64 hslot.fpOffset)))) +
                        instBytes (.inst (.const R_EXN 0)) +
                        stmtBytes L env nextSlot hbody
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


theorem stmtBytesAux_zero (L : ProgLayout) (env : LocalEnv) (nextSlot : Nat) (p : ProgHOL 64) :
    stmtBytesAux L env nextSlot 0 p = stmtBytes L env nextSlot p := by
  match p with
  | .skip | .store _ _ | .store32 _ _ | .storeByte _ _ | .break | .continue
  | .return _ | .raise _ _ | .tick | .annot _ _ | .shMemStore _ _ _
  | .extCall _ _ _ _ _ => rfl
  | .assign vk _ _ => cases vk <;> rfl
  | .shMemLoad sz vk _ _ => cases sz <;> cases vk <;> rfl
  | .primitive _ op args =>
    cases op
    rcases args with _ | ⟨_, _ | ⟨_, _ | ⟨_, _ | _⟩⟩⟩ <;> rfl
  | .seq p1 p2 =>
    simp only [stmtBytesAux, stmtBytes]
    cases matchConstStoreChain L (.seq p1 p2) with
    | some _ => rfl
    | none => rw [stmtBytesAux_zero L env nextSlot p1, stmtBytesAux_zero L env nextSlot p2]
  | .dec x sh e body =>
    simp only [stmtBytesAux, stmtBytes, stmtBytesAux_zero L _ _ body]
  | .ite c p1 p2 =>
    simp only [stmtBytesAux, stmtBytes, stmtBytesAux_zero L env nextSlot p1, stmtBytesAux_zero L env nextSlot p2]
  | .while c body =>
    simp only [stmtBytesAux, stmtBytes, stmtBytesAux_zero L env nextSlot body]
  | .call info fname args =>
    simp only [stmtBytesAux, stmtBytes]
    cases L.lookupFn fname with
    | none => rfl
    | some fm =>
      dsimp only
      cases info with
      | none => rfl
      | some pr =>
        rcases pr with ⟨rt, hand⟩
        dsimp only
        cases hand with
        | none => rfl
        | some ht =>
          rcases ht with ⟨hid, hvar, hbody⟩
          dsimp only
          cases L.exnId hid <;> cases env.lookup hvar <;> simp only [stmtBytesAux_zero]
  | .decCall x sh fname args cont =>
    simp only [stmtBytesAux, stmtBytes]
    cases L.lookupFn fname with
    | none => rfl
    | some fm => simp only [stmtBytesAux_zero L _ _ cont]

theorem stmtBytesAux_peelConstStores (L : ProgLayout) (env : LocalEnv) (nextSlot : Nat)
    (g : MlS) (off : Nat) (p : ProgHOL 64) :
    stmtBytesAux L env nextSlot (peelConstStores g off p).1.length p =
      stmtBytes L env nextSlot (peelConstStores g off p).2 := by
  unfold peelConstStores
  split
  · rename_i g' cOff w rest
    split_ifs
    · simpa only [List.length_cons, stmtBytesAux] using
        stmtBytesAux_peelConstStores L env nextSlot g (off + 8) rest
    · exact stmtBytesAux_zero L env nextSlot _
  · exact stmtBytesAux_zero L env nextSlot _

theorem stmtBytes_seq_some {L : ProgLayout} {env : LocalEnv} {nextSlot : Nat}
    {p1 p2 tail : ProgHOL 64} {gi poolOff : Nat} {ws : List (BitVec 64)}
    (h : matchConstStoreChain L (.seq p1 p2) = some (gi, poolOff, ws, tail)) :
    stmtBytes L env nextSlot (.seq p1 p2) =
      constStoreChainBytes poolOff ws.length + stmtBytes L env nextSlot tail := by
  simp only [stmtBytes, h]
  obtain ⟨g, w, ws', _, hpeel, rfl, _, _, _⟩ := matchConstStoreChain_eq_some h
  have haux := stmtBytesAux_peelConstStores L env nextSlot g 8 p2
  rw [hpeel] at haux
  simpa only [List.length_cons, Nat.add_sub_cancel] using congrArg (constStoreChainBytes poolOff _ + ·) haux

theorem stmtBytes_seq_none {L : ProgLayout} {env : LocalEnv} {nextSlot : Nat}
    {p1 p2 : ProgHOL 64} (h : matchConstStoreChain L (.seq p1 p2) = none) :
    stmtBytes L env nextSlot (.seq p1 p2) =
      stmtBytes L env nextSlot p1 + stmtBytes L env nextSlot p2 := by
  simp only [stmtBytes, h]

/-! ## Statement compiler (`ProgHOL 64 → List (HolAsm 64)`) -/

def compileStmtAux (L : ProgLayout) (env : LocalEnv) (nextSlot : Nat) (skip : Nat)
    (curPc epiPc : Nat) (breakPc : Option Nat) : ProgHOL 64 → List (HolAsm 64)
  | .skip => []
  | .seq p1 p2 =>
      match skip with
      | k + 1 => compileStmtAux L env nextSlot k curPc epiPc breakPc p2
      | 0 =>
          match matchConstStoreChain L (.seq p1 p2) with
          | some (gi, poolOff, ws, _) =>
              compileConstStoreChain gi poolOff ws.length ++
              compileStmtAux L env nextSlot (ws.length - 1)
                (curPc + constStoreChainBytes poolOff ws.length) epiPc breakPc p2
          | none =>
              let c1 := compileStmtAux L env nextSlot 0 curPc epiPc breakPc p1
              let c2 := compileStmtAux L env nextSlot 0 (curPc + stmtBytes L env nextSlot p1) epiPc breakPc p2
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
      cInit ++ compileStmtAux L env' (nextSlot + w) 0 pcBody epiPc breakPc body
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
      let c1 := compileStmtAux L env nextSlot 0 pc1 epiPc breakPc p1
      let pcJmpEnd := pc1 + len1
      let jEnd := emitJump pcJmpEnd (pcJmpEnd + 4 + len2)
      let pc2 := pcJmpEnd + 4
      let c2 := compileStmtAux L env nextSlot 0 pc2 epiPc breakPc p2
      cCond ++ jZero ++ c1 ++ jEnd ++ c2
  | .while cond body =>
      let cCond := compileCond L env cond
      let lenBody := stmtBytes L env nextSlot body
      let jZero := emitJumpCmpImm .equal R_T0 0 (lenBody + 4)
      let pcBody := curPc + progBytesLen cCond + jumpCmpImmBytes (lenBody + 4)
      let pcBack := pcBody + lenBody
      let pcEnd := pcBack + 4
      let cBody := compileStmtAux L env nextSlot 0 pcBody epiPc (some pcEnd) body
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
                      let cHBody := compileStmtAux L env nextSlot 0 pcHBody epiPc breakPc hbody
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
          let cCont := compileStmtAux L env' (nextSlot + w) 0 pcCont epiPc breakPc cont
          cArgs ++ cCall ++ cPopArgs ++ jOk ++ jEpi ++ cStore ++ cCont
  | _ => []

def compileStmt (L : ProgLayout) (env : LocalEnv) (nextSlot : Nat)
    (curPc epiPc : Nat) (breakPc : Option Nat) : ProgHOL 64 → List (HolAsm 64)
  | .skip => []
  | .seq p1 p2 =>
      match matchConstStoreChain L (.seq p1 p2) with
      | some (gi, poolOff, ws, _) =>
          compileConstStoreChain gi poolOff ws.length ++
          compileStmtAux L env nextSlot (ws.length - 1)
            (curPc + constStoreChainBytes poolOff ws.length) epiPc breakPc p2
      | none =>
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


theorem compileStmtAux_zero (L : ProgLayout) (env : LocalEnv) (nextSlot : Nat)
    (curPc epiPc : Nat) (breakPc : Option Nat) (p : ProgHOL 64) :
    compileStmtAux L env nextSlot 0 curPc epiPc breakPc p =
      compileStmt L env nextSlot curPc epiPc breakPc p := by
  match p with
  | .skip | .store _ _ | .store32 _ _ | .storeByte _ _ | .break | .continue
  | .return _ | .raise _ _ | .tick | .annot _ _ | .shMemStore _ _ _
  | .extCall _ _ _ _ _ => rfl
  | .assign vk _ _ => cases vk <;> rfl
  | .shMemLoad sz vk _ _ => cases sz <;> cases vk <;> rfl
  | .primitive _ op args =>
    cases op
    rcases args with _ | ⟨_, _ | ⟨_, _ | ⟨_, _ | _⟩⟩⟩ <;> rfl
  | .seq p1 p2 =>
    simp only [compileStmtAux, compileStmt]
    cases matchConstStoreChain L (.seq p1 p2) with
    | some _ => rfl
    | none => rw [compileStmtAux_zero L env nextSlot _ _ _ p1, compileStmtAux_zero L env nextSlot _ _ _ p2]
  | .dec x sh e body =>
    simp only [compileStmtAux, compileStmt, compileStmtAux_zero L _ _ _ _ _ body]
  | .ite c p1 p2 =>
    simp only [compileStmtAux, compileStmt, compileStmtAux_zero L env nextSlot _ _ _ p1, compileStmtAux_zero L env nextSlot _ _ _ p2]
  | .while c body =>
    simp only [compileStmtAux, compileStmt, compileStmtAux_zero L env nextSlot _ _ _ body]
  | .call info fname args =>
    simp only [compileStmtAux, compileStmt]
    cases L.lookupFn fname with
    | none => rfl
    | some fm =>
      dsimp only
      cases info with
      | none => rfl
      | some pr =>
        rcases pr with ⟨rt, hand⟩
        dsimp only
        cases hand with
        | none => rfl
        | some ht =>
          rcases ht with ⟨hid, hvar, hbody⟩
          dsimp only
          cases L.exnId hid <;> cases env.lookup hvar <;> simp only [compileStmtAux_zero]
  | .decCall x sh fname args cont =>
    simp only [compileStmtAux, compileStmt]
    cases L.lookupFn fname with
    | none => rfl
    | some fm => simp only [compileStmtAux_zero L _ _ _ _ _ cont]

theorem compileStmtAux_peelConstStores (L : ProgLayout) (env : LocalEnv) (nextSlot : Nat)
    (curPc epiPc : Nat) (breakPc : Option Nat) (g : MlS) (off : Nat) (p : ProgHOL 64) :
    compileStmtAux L env nextSlot (peelConstStores g off p).1.length curPc epiPc breakPc p =
      compileStmt L env nextSlot curPc epiPc breakPc (peelConstStores g off p).2 := by
  unfold peelConstStores
  split
  · rename_i g' cOff w rest
    split_ifs
    · simpa only [List.length_cons, compileStmtAux] using
        compileStmtAux_peelConstStores L env nextSlot curPc epiPc breakPc g (off + 8) rest
    · exact compileStmtAux_zero L env nextSlot curPc epiPc breakPc _
  · exact compileStmtAux_zero L env nextSlot curPc epiPc breakPc _

theorem compileStmt_seq_some {L : ProgLayout} {env : LocalEnv} {nextSlot curPc epiPc : Nat}
    {breakPc : Option Nat} {p1 p2 tail : ProgHOL 64} {gi poolOff : Nat} {ws : List (BitVec 64)}
    (h : matchConstStoreChain L (.seq p1 p2) = some (gi, poolOff, ws, tail)) :
    compileStmt L env nextSlot curPc epiPc breakPc (.seq p1 p2) =
      compileConstStoreChain gi poolOff ws.length ++
      compileStmt L env nextSlot (curPc + constStoreChainBytes poolOff ws.length) epiPc breakPc tail := by
  simp only [compileStmt, h]
  obtain ⟨g, w, ws', _, hpeel, rfl, _, _, _⟩ := matchConstStoreChain_eq_some h
  have haux := compileStmtAux_peelConstStores L env nextSlot (curPc + constStoreChainBytes poolOff (w :: ws').length)
    epiPc breakPc g 8 p2
  rw [hpeel] at haux
  simpa only [List.length_cons, Nat.add_sub_cancel] using
    congrArg (compileConstStoreChain gi poolOff (w :: ws').length ++ ·) haux

theorem compileStmt_seq_none {L : ProgLayout} {env : LocalEnv} {nextSlot curPc epiPc : Nat}
    {breakPc : Option Nat} {p1 p2 : ProgHOL 64}
    (h : matchConstStoreChain L (.seq p1 p2) = none) :
    compileStmt L env nextSlot curPc epiPc breakPc (.seq p1 p2) =
      compileStmt L env nextSlot curPc epiPc breakPc p1 ++
      compileStmt L env nextSlot (curPc + stmtBytes L env nextSlot p1) epiPc breakPc p2 := by
  simp only [compileStmt, h]

/-! ## Register-Allocating Straight-Line Leaf Function Compiler (`FastLeaf`)

Targets large straight-line leaf functions (specifically `sha256_pair` and `sha256_block`),
allocating 19 hot local variables into valid RISC-V registers `{1, 9..23, 28, 29, 30}` with
4 scratch registers `{5, 6, 7, 8}`, 3-address reg-reg/commuted arithmetic, direct destination
writes, and single-load `sigma0`/`sigma1` CSE for spilled locals. -/

structure FastSlot where
  name : MlS
  fpOffset : Int
  reg : Option Nat
  deriving Repr

abbrev FastEnv := List FastSlot

def FastEnv.lookup (env : FastEnv) (x : MlS) : Option FastSlot :=
  env.find? (fun s => s.name == x)

def fastScratchReg (sidx : Nat) : Nat := 5 + sidx

/-- Register allocation for local slots `0..24` in straight-line leaf functions:
19 registers `{9..23, 28, 29, 30, 1}` (all valid `riscvConfig` regs, disjoint from
scratch `{5..8}` and fixed `{R_SP=24, R_FP=25, R_GP=26, R_BASE=27}`).
Slots `0..9` (`w0..w9`) and `16..24` (`a..h, t1`) are register-resident; `10..15` spill to stack. -/
def fastSlotReg : Nat → Option Nat
  | 0  => some 9  | 1  => some 10 | 2  => some 11 | 3  => some 12
  | 4  => some 13 | 5  => some 14 | 6  => some 15 | 7  => some 16
  | 8  => some 17 | 9  => some 18
  | 16 => some 19 | 17 => some 20 | 18 => some 21 | 19 => some 22
  | 20 => some 23 | 21 => some 28 | 22 => some 29 | 23 => some 30
  | 24 => some 1
  | _  => none

def fastDstOk (dst sidx : Nat) : Bool :=
  regValid dst && dst != R_SP && dst != R_FP && dst != R_GP && dst != R_BASE &&
  (decide (dst < 5 + sidx) || decide (9 ≤ dst))

def isCommutativeBinOp : BinOp → Bool
  | .add | .and | .or | .xor => true
  | .sub => false

def fastExpReg? (env : FastEnv) : ExpHOL 64 → Option Nat
  | .var .local x => (env.lookup x).bind FastSlot.reg
  | _ => none

mutual
def fastRegMentioned (env : FastEnv) (r : Nat) : ExpHOL 64 → Bool
  | .var .local x =>
      match env.lookup x with
      | some s => s.reg == some r
      | none => false
  | .load _ a | .loadByte a => fastRegMentioned env r a
  | .op _ es => fastRegMentionedList env r es
  | .shift _ a b => fastRegMentioned env r a || fastRegMentioned env r b
  | _ => false

def fastRegMentionedList (env : FastEnv) (r : Nat) : List (ExpHOL 64) → Bool
  | [] => false
  | e :: es => fastRegMentioned env r e || fastRegMentionedList env r es
end

/-- Recognize SHA-256 message-schedule `sigma0`/`sigma1` on a spilled local `x`:
`((x >>> k1) | (x << k2)) ^ ((x >>> k3) | (x << k4)) ^ (x >>> k5)`. -/
def matchSigmaSpilled (env : FastEnv) (sidx : Nat) (bop : BinOp) (es : List (ExpHOL 64)) :
    Option (MlS × Int × BitVec 64 × BitVec 64 × BitVec 64 × BitVec 64 × BitVec 64) :=
  if sidx + 2 < 4 then
    match bop, es with
    | .xor, [ .op .or [.shift .lsr (.var .local x1) (.const k1), .shift .lsl (.var .local x2) (.const k2)],
              .op .or [.shift .lsr (.var .local x3) (.const k3), .shift .lsl (.var .local x4) (.const k4)],
              .shift .lsr (.var .local x5) (.const k5) ] =>
        if x1 == x2 && x1 == x3 && x1 == x4 && x1 == x5 &&
           decide (0 < k1.toNat && k1.toNat < 64) &&
           decide (k2.toNat < 64) &&
           decide (0 < k3.toNat && k3.toNat < 64) &&
           decide (k4.toNat < 64) &&
           decide (0 < k5.toNat && k5.toNat < 64) then
          match env.lookup x1 with
          | some s => if s.reg.isNone then some (x1, s.fpOffset, k1, k2, k3, k4, k5) else none
          | none => none
        else none
    | _, _ => none
  else none

mutual
def fastExpOk (env : FastEnv) (dst sidx : Nat) : ExpHOL 64 → Bool
  | .const _ => fastDstOk dst sidx
  | .var .local x =>
      fastDstOk dst sidx && (env.lookup x).isSome
  | .load .one (.op .add [b, .const c]) =>
      fastDstOk dst sidx &&
      if isImm12 c then
        match fastExpReg? env b with
        | some _ => true
        | none => fastExpOk env dst sidx b
      else
        fastExpOk env dst sidx (.op .add [b, .const c])
  | .load .one (.op .add [b, .const c1, .const c2]) =>
      fastDstOk dst sidx &&
      if isImm12 (c1 + c2) then
        match fastExpReg? env b with
        | some _ => true
        | none => fastExpOk env dst sidx b
      else
        fastExpOk env dst sidx (.op .add [b, .const c1, .const c2])
  | .load .one addr =>
      fastDstOk dst sidx &&
      match fastExpReg? env addr with
      | some _ => true
      | none => fastExpOk env dst sidx addr
  | .loadByte (.op .add [b, .const c]) =>
      fastDstOk dst sidx &&
      if isImm12 c then
        match fastExpReg? env b with
        | some _ => true
        | none => fastExpOk env dst sidx b
      else
        fastExpOk env dst sidx (.op .add [b, .const c])
  | .loadByte (.op .add [b, .const c1, .const c2]) =>
      fastDstOk dst sidx &&
      if isImm12 (c1 + c2) then
        match fastExpReg? env b with
        | some _ => true
        | none => fastExpOk env dst sidx b
      else
        fastExpOk env dst sidx (.op .add [b, .const c1, .const c2])
  | .loadByte addr =>
      fastDstOk dst sidx &&
      match fastExpReg? env addr with
      | some _ => true
      | none => fastExpOk env dst sidx addr
  | .shift sh e1 (.const k) =>
      fastDstOk dst sidx &&
      decide (k.toNat < 64) && (sh == .lsl || decide (0 < k.toNat)) &&
      match fastExpReg? env e1 with
      | some _ => true
      | none => fastExpOk env dst sidx e1
  | .op bop es =>
      fastDstOk dst sidx &&
      match matchSigmaSpilled env sidx bop es with
      | some _ => decide (sidx + 2 < 4)
      | none =>
          match es with
          | [] => false
          | e0 :: rest =>
              (isCommutativeBinOp bop || decide (rest.length == 1)) &&
              let needScratch := fastRegMentionedList env dst rest
              let okAcc := !needScratch || decide (sidx < 4)
              let acc := if !needScratch then dst else fastScratchReg sidx
              let nextS := if !needScratch then sidx else sidx + 1
              okAcc &&
              match rest with
              | [] => fastExpOk env acc nextS e0
              | [a] =>
                  match fastExpReg? env e0, fastExpReg? env a with
                  | some _, some _ => true
                  | some r0, none =>
                      match a with
                      | .const w =>
                          if isBinopImmOk bop w then true
                          else decide (nextS < 4)
                      | _ =>
                          if isCommutativeBinOp bop && acc != r0 && !fastRegMentioned env acc a then
                            fastExpOk env acc nextS a
                          else
                            decide (nextS < 4) && fastExpOk env (fastScratchReg nextS) (nextS + 1) a
                  | none, some ra =>
                      if acc != ra && !fastRegMentioned env acc e0 then
                        fastExpOk env acc nextS e0
                      else
                        decide (nextS < 4) && fastExpOk env (fastScratchReg nextS) (nextS + 1) e0
                  | none, none =>
                      fastExpOk env acc nextS e0 && fastExpOpRestOk env bop nextS [a]
              | a1 :: rest2 =>
                  match fastExpReg? env e0 with
                  | some r0 =>
                      if isCommutativeBinOp bop && acc != r0 &&
                         !fastRegMentioned env acc a1 && (fastExpReg? env a1).isNone then
                        fastExpOk env acc nextS a1 && fastExpOpRestOk env bop nextS rest2
                      else
                        fastExpOk env acc nextS e0 && fastExpOpRestOk env bop nextS (a1 :: rest2)
                  | none =>
                      fastExpOk env acc nextS e0 && fastExpOpRestOk env bop nextS (a1 :: rest2)
  | _ => false

def fastExpOpRestOk (env : FastEnv) (bop : BinOp) (nextS : Nat) : List (ExpHOL 64) → Bool
  | [] => true
  | a :: rest =>
      let okA :=
        match fastExpReg? env a with
        | some _ => true
        | none =>
            match a with
            | .const w =>
                if isBinopImmOk bop w then true
                else decide (nextS < 4)
            | _ =>
                decide (nextS < 4) && fastExpOk env (fastScratchReg nextS) (nextS + 1) a
      okA && fastExpOpRestOk env bop nextS rest
end

mutual
def fastCompileExp (env : FastEnv) (dst sidx : Nat) : ExpHOL 64 → List (HolAsm 64)
  | .const w => [.inst (.const dst w)]
  | .var .local x =>
      match env.lookup x with
      | some s =>
          match s.reg with
          | some r => if r == dst then [] else [.inst (.arith (.binop .or dst r (.reg r)))]
          | none => [.inst (.mem .load dst (.addr R_FP (BitVec.ofInt 64 s.fpOffset)))]
      | none => []
  | .load .one (.op .add [b, .const c]) =>
      if isImm12 c then
        match fastExpReg? env b with
        | some rb => [.inst (.mem .load dst (.addr rb c))]
        | none => fastCompileExp env dst sidx b ++ [.inst (.mem .load dst (.addr dst c))]
      else
        fastCompileExp env dst sidx (.op .add [b, .const c]) ++ [.inst (.mem .load dst (.addr dst 0))]
  | .load .one (.op .add [b, .const c1, .const c2]) =>
      let c := c1 + c2
      if isImm12 c then
        match fastExpReg? env b with
        | some rb => [.inst (.mem .load dst (.addr rb c))]
        | none => fastCompileExp env dst sidx b ++ [.inst (.mem .load dst (.addr dst c))]
      else
        fastCompileExp env dst sidx (.op .add [b, .const c1, .const c2]) ++ [.inst (.mem .load dst (.addr dst 0))]
  | .load .one addr =>
      match fastExpReg? env addr with
      | some rb => [.inst (.mem .load dst (.addr rb 0))]
      | none => fastCompileExp env dst sidx addr ++ [.inst (.mem .load dst (.addr dst 0))]
  | .loadByte (.op .add [b, .const c]) =>
      if isImm12 c then
        match fastExpReg? env b with
        | some rb => [.inst (.mem .load8 dst (.addr rb c))]
        | none => fastCompileExp env dst sidx b ++ [.inst (.mem .load8 dst (.addr dst c))]
      else
        fastCompileExp env dst sidx (.op .add [b, .const c]) ++ [.inst (.mem .load8 dst (.addr dst 0))]
  | .loadByte (.op .add [b, .const c1, .const c2]) =>
      let c := c1 + c2
      if isImm12 c then
        match fastExpReg? env b with
        | some rb => [.inst (.mem .load8 dst (.addr rb c))]
        | none => fastCompileExp env dst sidx b ++ [.inst (.mem .load8 dst (.addr dst c))]
      else
        fastCompileExp env dst sidx (.op .add [b, .const c1, .const c2]) ++ [.inst (.mem .load8 dst (.addr dst 0))]
  | .loadByte addr =>
      match fastExpReg? env addr with
      | some rb => [.inst (.mem .load8 dst (.addr rb 0))]
      | none => fastCompileExp env dst sidx addr ++ [.inst (.mem .load8 dst (.addr dst 0))]
  | .shift sh e1 (.const k) =>
      match fastExpReg? env e1 with
      | some r1 => [.inst (.arith (.shift sh dst r1 (.imm k)))]
      | none => fastCompileExp env dst sidx e1 ++ [.inst (.arith (.shift sh dst dst (.imm k)))]
  | .op bop es =>
      match matchSigmaSpilled env sidx bop es with
      | some (_, off, k1, k2, k3, k4, k5) =>
          let vr := fastScratchReg sidx
          let t1 := fastScratchReg (sidx + 1)
          let t2 := fastScratchReg (sidx + 2)
          [ .inst (.mem .load vr (.addr R_FP (BitVec.ofInt 64 off))),
            .inst (.arith (.shift .lsr dst vr (.imm k1))),
            .inst (.arith (.shift .lsl t1 vr (.imm k2))),
            .inst (.arith (.binop .or dst dst (.reg t1))),
            .inst (.arith (.shift .lsr t1 vr (.imm k3))),
            .inst (.arith (.shift .lsl t2 vr (.imm k4))),
            .inst (.arith (.binop .or t1 t1 (.reg t2))),
            .inst (.arith (.binop .xor dst dst (.reg t1))),
            .inst (.arith (.shift .lsr t1 vr (.imm k5))),
            .inst (.arith (.binop .xor dst dst (.reg t1))) ]
      | none =>
          match es with
          | [] => []
          | e0 :: rest =>
              let needScratch := fastRegMentionedList env dst rest
              let acc := if !needScratch then dst else fastScratchReg sidx
              let nextS := if !needScratch then sidx else sidx + 1
              let body :=
                match rest with
                | [] => fastCompileExp env acc nextS e0
                | [a] =>
                    match fastExpReg? env e0, fastExpReg? env a with
                    | some r0, some ra =>
                        [.inst (.arith (.binop bop acc r0 (.reg ra)))]
                    | some r0, none =>
                        match a with
                        | .const w =>
                            if isBinopImmOk bop w then
                              [.inst (.arith (.binop bop acc r0 (.imm w)))]
                            else
                              let sr := fastScratchReg nextS
                              [ .inst (.const sr w),
                                .inst (.arith (.binop bop acc r0 (.reg sr))) ]
                        | _ =>
                            if isCommutativeBinOp bop && acc != r0 && !fastRegMentioned env acc a then
                              fastCompileExp env acc nextS a ++
                              [.inst (.arith (.binop bop acc acc (.reg r0)))]
                            else
                              let sr := fastScratchReg nextS
                              fastCompileExp env sr (nextS + 1) a ++
                              [.inst (.arith (.binop bop acc r0 (.reg sr)))]
                    | none, some ra =>
                        if acc != ra && !fastRegMentioned env acc e0 then
                          fastCompileExp env acc nextS e0 ++
                          [.inst (.arith (.binop bop acc acc (.reg ra)))]
                        else
                          let sr := fastScratchReg nextS
                          fastCompileExp env sr (nextS + 1) e0 ++
                          [.inst (.arith (.binop bop acc sr (.reg ra)))]
                    | none, none =>
                        fastCompileExp env acc nextS e0 ++ fastCompileOpRest env bop acc nextS [a]
                | a1 :: rest2 =>
                    match fastExpReg? env e0 with
                    | some r0 =>
                        if isCommutativeBinOp bop && acc != r0 &&
                           !fastRegMentioned env acc a1 && (fastExpReg? env a1).isNone then
                          fastCompileExp env acc nextS a1 ++
                          [.inst (.arith (.binop bop acc acc (.reg r0)))] ++
                          fastCompileOpRest env bop acc nextS rest2
                        else
                          fastCompileExp env acc nextS e0 ++
                          fastCompileOpRest env bop acc nextS (a1 :: rest2)
                    | none =>
                        fastCompileExp env acc nextS e0 ++
                        fastCompileOpRest env bop acc nextS (a1 :: rest2)
              if needScratch then
                body ++ [.inst (.arith (.binop .or dst acc (.reg acc)))]
              else body
  | _ => []

def fastCompileOpRest (env : FastEnv) (bop : BinOp) (acc nextS : Nat) :
    List (ExpHOL 64) → List (HolAsm 64)
  | [] => []
  | a :: rest =>
      let stepCode :=
        match fastExpReg? env a with
        | some ra => [.inst (.arith (.binop bop acc acc (.reg ra)))]
        | none =>
            match a with
            | .const w =>
                if isBinopImmOk bop w then
                  [.inst (.arith (.binop bop acc acc (.imm w)))]
                else
                  let sr := fastScratchReg nextS
                  [ .inst (.const sr w),
                    .inst (.arith (.binop bop acc acc (.reg sr))) ]
            | _ =>
                let sr := fastScratchReg nextS
                fastCompileExp env sr (nextS + 1) a ++
                [.inst (.arith (.binop bop acc acc (.reg sr)))]
      stepCode ++ fastCompileOpRest env bop acc nextS rest
end

def fastConstSteps (w : BitVec 64) : Nat :=
  instSteps (.inst (.const R_T0 w))

mutual
def fastExpSteps (env : FastEnv) (dst sidx : Nat) : ExpHOL 64 → Nat
  | .const w => fastConstSteps w
  | .var .local x =>
      match env.lookup x with
      | some s =>
          match s.reg with
          | some r => if r == dst then 0 else 1
          | none => 1
      | none => 0
  | .load .one (.op .add [b, .const c]) =>
      if isImm12 c then
        match fastExpReg? env b with
        | some _ => 1
        | none => fastExpSteps env dst sidx b + 1
      else
        fastExpSteps env dst sidx (.op .add [b, .const c]) + 1
  | .load .one (.op .add [b, .const c1, .const c2]) =>
      if isImm12 (c1 + c2) then
        match fastExpReg? env b with
        | some _ => 1
        | none => fastExpSteps env dst sidx b + 1
      else
        fastExpSteps env dst sidx (.op .add [b, .const c1, .const c2]) + 1
  | .load .one addr =>
      match fastExpReg? env addr with
      | some _ => 1
      | none => fastExpSteps env dst sidx addr + 1
  | .loadByte (.op .add [b, .const c]) =>
      if isImm12 c then
        match fastExpReg? env b with
        | some _ => 1
        | none => fastExpSteps env dst sidx b + 1
      else
        fastExpSteps env dst sidx (.op .add [b, .const c]) + 1
  | .loadByte (.op .add [b, .const c1, .const c2]) =>
      if isImm12 (c1 + c2) then
        match fastExpReg? env b with
        | some _ => 1
        | none => fastExpSteps env dst sidx b + 1
      else
        fastExpSteps env dst sidx (.op .add [b, .const c1, .const c2]) + 1
  | .loadByte addr =>
      match fastExpReg? env addr with
      | some _ => 1
      | none => fastExpSteps env dst sidx addr + 1
  | .shift sh e1 (.const _) =>
      let shS := match sh with | .ror => 3 | _ => 1
      match fastExpReg? env e1 with
      | some _ => shS
      | none => fastExpSteps env dst sidx e1 + shS
  | .op bop es =>
      match matchSigmaSpilled env sidx bop es with
      | some _ => 10
      | none =>
          match es with
          | [] => 0
          | e0 :: rest =>
              let needScratch := fastRegMentionedList env dst rest
              let acc := if !needScratch then dst else fastScratchReg sidx
              let nextS := if !needScratch then sidx else sidx + 1
              let bodyS :=
                match rest with
                | [] => fastExpSteps env acc nextS e0
                | [a] =>
                    match fastExpReg? env e0, fastExpReg? env a with
                    | some _, some _ => 1
                    | some r0, none =>
                        match a with
                        | .const w =>
                            if isBinopImmOk bop w then 1 else fastConstSteps w + 1
                        | _ =>
                            if isCommutativeBinOp bop && acc != r0 && !fastRegMentioned env acc a then
                              fastExpSteps env acc nextS a + 1
                            else
                              fastExpSteps env (fastScratchReg nextS) (nextS + 1) a + 1
                    | none, some ra =>
                        if acc != ra && !fastRegMentioned env acc e0 then
                          fastExpSteps env acc nextS e0 + 1
                        else
                          fastExpSteps env (fastScratchReg nextS) (nextS + 1) e0 + 1
                    | none, none =>
                        fastExpSteps env acc nextS e0 + fastExpOpRestSteps env bop nextS [a]
                | a1 :: rest2 =>
                    match fastExpReg? env e0 with
                    | some r0 =>
                        if isCommutativeBinOp bop && acc != r0 &&
                           !fastRegMentioned env acc a1 && (fastExpReg? env a1).isNone then
                          fastExpSteps env acc nextS a1 + 1 + fastExpOpRestSteps env bop nextS rest2
                        else
                          fastExpSteps env acc nextS e0 + fastExpOpRestSteps env bop nextS (a1 :: rest2)
                    | none =>
                        fastExpSteps env acc nextS e0 + fastExpOpRestSteps env bop nextS (a1 :: rest2)
              bodyS + if needScratch then 1 else 0
  | _ => 0

def fastExpOpRestSteps (env : FastEnv) (bop : BinOp) (nextS : Nat) : List (ExpHOL 64) → Nat
  | [] => 0
  | a :: rest =>
      let stepS :=
        match fastExpReg? env a with
        | some _ => 1
        | none =>
            match a with
            | .const w =>
                if isBinopImmOk bop w then 1 else fastConstSteps w + 1
            | _ =>
                fastExpSteps env (fastScratchReg nextS) (nextS + 1) a + 1
      stepS + fastExpOpRestSteps env bop nextS rest
end

def fastStmtOk (env : FastEnv) (nextSlot : Nat) : ProgHOL 64 → Bool
  | .seq p1 p2 => fastStmtOk env nextSlot p1 && fastStmtOk env nextSlot p2
  | .dec x .one e body =>
      !(env.any (fun s => s.name == x)) &&
      let off : Int := -8 * ((nextSlot + 1 : Nat) : Int)
      let r? := fastSlotReg nextSlot
      let okInit :=
        match r? with
        | some r => fastExpOk env r 0 e
        | none => fastExpOk env (fastScratchReg 0) 1 e
      let env' : FastEnv := { name := x, fpOffset := off, reg := r? } :: env
      okInit && fastStmtOk env' (nextSlot + 1) body
  | .assign .local x e =>
      match env.lookup x with
      | some s =>
          match s.reg with
          | some r => fastExpOk env r 0 e
          | none => fastExpOk env (fastScratchReg 0) 1 e
      | none => false
  | .store addr e =>
      let (base, _) := splitAddrImm addr
      let okBase := match fastExpReg? env base with | some _ => true | none => fastExpOk env (fastScratchReg 0) 1 base
      let sNext := match fastExpReg? env base with | some _ => 0 | none => 1
      let okVal := match fastExpReg? env e with | some _ => true | none => fastExpOk env (fastScratchReg sNext) (sNext + 1) e
      okBase && okVal
  | .storeByte addr e =>
      let (base, _) := splitAddrImm addr
      let okBase := match fastExpReg? env base with | some _ => true | none => fastExpOk env (fastScratchReg 0) 1 base
      let sNext := match fastExpReg? env base with | some _ => 0 | none => 1
      let okVal := match fastExpReg? env e with | some _ => true | none => fastExpOk env (fastScratchReg sNext) (sNext + 1) e
      okBase && okVal
  | .return (.const 0) => true
  | _ => false

def fastStmtSteps (env : FastEnv) (nextSlot : Nat) : ProgHOL 64 → Nat
  | .seq p1 p2 => fastStmtSteps env nextSlot p1 + fastStmtSteps env nextSlot p2
  | .dec x .one e body =>
      let off : Int := -8 * ((nextSlot + 1 : Nat) : Int)
      let r? := fastSlotReg nextSlot
      let initS :=
        match r? with
        | some r => fastExpSteps env r 0 e
        | none => fastExpSteps env (fastScratchReg 0) 1 e + 1
      let env' : FastEnv := { name := x, fpOffset := off, reg := r? } :: env
      initS + fastStmtSteps env' (nextSlot + 1) body
  | .assign .local x e =>
      match env.lookup x with
      | some s =>
          match s.reg with
          | some r => fastExpSteps env r 0 e
          | none => fastExpSteps env (fastScratchReg 0) 1 e + 1
      | none => 0
  | .store addr e =>
      let (base, _) := splitAddrImm addr
      let baseS := match fastExpReg? env base with | some _ => 0 | none => fastExpSteps env (fastScratchReg 0) 1 base
      let sNext := match fastExpReg? env base with | some _ => 0 | none => 1
      let valS := match fastExpReg? env e with | some _ => 0 | none => fastExpSteps env (fastScratchReg sNext) (sNext + 1) e
      baseS + valS + 1
  | .storeByte addr e =>
      let (base, _) := splitAddrImm addr
      let baseS := match fastExpReg? env base with | some _ => 0 | none => fastExpSteps env (fastScratchReg 0) 1 base
      let sNext := match fastExpReg? env base with | some _ => 0 | none => 1
      let valS := match fastExpReg? env e with | some _ => 0 | none => fastExpSteps env (fastScratchReg sNext) (sNext + 1) e
      baseS + valS + 1
  | .return (.const 0) => 3
  | _ => 0

def fastStmtBytes (env : FastEnv) (nextSlot : Nat) (p : ProgHOL 64) : Nat :=
  4 * fastStmtSteps env nextSlot p

def fastCompileStmt (env : FastEnv) (nextSlot curPc epiPc : Nat) : ProgHOL 64 → List (HolAsm 64)
  | .seq p1 p2 =>
      let b1 := fastStmtBytes env nextSlot p1
      fastCompileStmt env nextSlot curPc epiPc p1 ++
      fastCompileStmt env nextSlot (curPc + b1) epiPc p2
  | .dec x .one e body =>
      let off : Int := -8 * ((nextSlot + 1 : Nat) : Int)
      let r? := fastSlotReg nextSlot
      let initCode :=
        match r? with
        | some r => fastCompileExp env r 0 e
        | none =>
            fastCompileExp env (fastScratchReg 0) 1 e ++
            [.inst (.mem .store (fastScratchReg 0) (.addr R_FP (BitVec.ofInt 64 off)))]
      let initB := 4 * (match r? with
        | some r => fastExpSteps env r 0 e
        | none => fastExpSteps env (fastScratchReg 0) 1 e + 1)
      let env' : FastEnv := { name := x, fpOffset := off, reg := r? } :: env
      initCode ++ fastCompileStmt env' (nextSlot + 1) (curPc + initB) epiPc body
  | .assign .local x e =>
      match env.lookup x with
      | some s =>
          match s.reg with
          | some r => fastCompileExp env r 0 e
          | none =>
              fastCompileExp env (fastScratchReg 0) 1 e ++
              [.inst (.mem .store (fastScratchReg 0) (.addr R_FP (BitVec.ofInt 64 s.fpOffset)))]
      | none => []
  | .store addr e =>
      let (base, imm) := splitAddrImm addr
      let (rb, baseCode, sNext) :=
        match fastExpReg? env base with
        | some r => (r, [], 0)
        | none => (fastScratchReg 0, fastCompileExp env (fastScratchReg 0) 1 base, 1)
      let (rv, valCode) :=
        match fastExpReg? env e with
        | some r => (r, [])
        | none => (fastScratchReg sNext, fastCompileExp env (fastScratchReg sNext) (sNext + 1) e)
      baseCode ++ valCode ++ [.inst (.mem .store rv (.addr rb imm))]
  | .storeByte addr e =>
      let (base, imm) := splitAddrImm addr
      let (rb, baseCode, sNext) :=
        match fastExpReg? env base with
        | some r => (r, [], 0)
        | none => (fastScratchReg 0, fastCompileExp env (fastScratchReg 0) 1 base, 1)
      let (rv, valCode) :=
        match fastExpReg? env e with
        | some r => (r, [])
        | none => (fastScratchReg sNext, fastCompileExp env (fastScratchReg sNext) (sNext + 1) e)
      baseCode ++ valCode ++ [.inst (.mem .store8 rv (.addr rb imm))]
  | .return (.const 0) =>
      [ .inst (.const R_RET0 0),
        .inst (.const R_EXN 0) ] ++
      emitJump (curPc + 8) epiPc
  | _ => []

def initFastEnv (params : List (MlS × ShapeHOL)) : FastEnv :=
  (initParamEnv params).map fun s => { name := s.name, fpOffset := s.fpOffset, reg := none }

def canFastLeaf (params : List (MlS × ShapeHOL)) (body : ProgHOL 64) : Bool :=
  decide (24 ≤ countFrameWords 0 body) &&
  params.all (fun p => isOneShape p.2) &&
  fastStmtOk (initFastEnv params) 0 body

def fastBodySteps (params : List (MlS × ShapeHOL)) (body : ProgHOL 64) : Nat :=
  fastStmtSteps (initFastEnv params) 0 body

def fastBodyBytes (params : List (MlS × ShapeHOL)) (body : ProgHOL 64) : Nat :=
  fastStmtBytes (initFastEnv params) 0 body

def fastCompileBody (params : List (MlS × ShapeHOL)) (bodyPc epiPc : Nat) (body : ProgHOL 64) :
    List (HolAsm 64) :=
  fastCompileStmt (initFastEnv params) 0 bodyPc epiPc body

def fnBodyBytes (L : ProgLayout) (params : List (MlS × ShapeHOL)) (body : ProgHOL 64) : Nat :=
  if canFastLeaf params body then fastBodyBytes params body
  else stmtBytes L (initParamEnv params) 0 body

def compileFnBody (L : ProgLayout) (params : List (MlS × ShapeHOL)) (bodyPc epiPc : Nat)
    (body : ProgHOL 64) : List (HolAsm 64) :=
  if canFastLeaf params body then fastCompileBody params bodyPc epiPc body
  else compileStmt L (initParamEnv params) 0 bodyPc epiPc none body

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
  let pBytes := prologueBytes frameW
  let bBytes := fnBodyBytes L params body
  let bodyPc := entryPc + pBytes
  let epiPc := bodyPc + bBytes
  emitPrologue frameW ++ compileFnBody L params bodyPc epiPc body ++ emitEpilogue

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
  let cchains := extractConstChains decls
  let fns := extractFunctions decls
  let dummyMetas := fns.map fun (name, params, body, retSh) =>
    { name := name, entryPc := 0, params := params, returnShape := retSh,
      frameWords := countFrameWords 0 body, bodyBytes := 0, bodySteps := 0 }
  let L0 : ProgLayout :=
    { anchorPc := bootstrapAnchorPc, globals := globs, exns := exns,
      constChains := cchains, fns := dummyMetas }
  let rec assignPcs (pc : Nat) :
      List (MlS × List (MlS × ShapeHOL) × ProgHOL 64 × ShapeHOL) → List FnMeta
    | [] => []
    | (name, params, body, retSh) :: rest =>
        let fw := countFrameWords 0 body
        let bBytes := fnBodyBytes L0 params body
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

/-- Full compiled RISC-V byte image: bootstrap ++ `mmioStubs` ++ ROM constant chains ++ all functions. -/
def compileProgramBytes (decls : List (DeclHOL 64)) : List (BitVec 8) :=
  let L := buildLayout decls
  let mainPc := (L.lookupFn (ofString "main")).map FnMeta.entryPc |>.getD L.codeStartPc
  (compileBootstrap mainPc ++ mmioStubs).flatMap riscvEnc ++
  constChainsBytes L.constChains ++
  (compileAllFunctions L decls).flatMap riscvEnc

/-- Assemble a `InitE.Submission` for `decls` at claimed step bound `K`. -/
def mkSubmission (decls : List (DeclHOL 64)) (K : NatE) : Submission where
  code := compileProgramBytes decls
  K := K
  anchorPc := bootstrapAnchorPc
  names := directFfiNames
  first := 2
  extra := directMmioExtra

end InitECandidate.Solver.PanDirect
