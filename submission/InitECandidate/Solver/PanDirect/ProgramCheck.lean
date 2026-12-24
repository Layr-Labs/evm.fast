import InitECandidate.Solver.PanDirect.StmtWf
import InitECandidate.Solver.PanDirect.Bootstrap
import InitECandidate.Solver.PanDirect.StackOps

/-!
# Whole-Program Checker, Layout Extraction, and Prologue/Epilogue Execution (`ProgramCheck.lean`)

Provides:
- `stmtStackOk`, `fnCheck`, and `programCheck`: computable whole-program verification.
- `buildLayout_layoutsMatch`: Pass 1 and Pass 2 of `buildLayout` have identical metadata.
- `compileProgramBytes_length` and `programCheck_admitted`: proves `(mkSubmission decls K).Admitted`.
- `codeAt_compileFunction_of_programCheck`: extracts `CodeAt`, `PcExecRange`, and alignment for
  any compiled function from `ProgramCodeLoaded`.
- `exec_prologue` (≤ 5 steps) and `exec_epilogue` (5 steps).
- `initParamEnv_localEnvRel`: establishes `LocalEnvRel` for a callee's `initParamEnv`.
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.Basis.Pure.MlString
open Flapjack.Pancake.PanLang
open Flapjack.Compiler.Encoders.Asm
open Flapjack.Compiler.Encoders.AsmSem
open Flapjack.Compiler.Encoders.RiscV.Target
open Flapjack.Compiler.Backend.LabToTarget

set_option autoImplicit false

/-! ## Helper: computable `Nodup` check -/

def noDupBool {α : Type} [DecidableEq α] : List α → Bool
  | [] => true
  | x :: xs => !(xs.contains x) && noDupBool xs

theorem noDupBool_iff_nodup {α : Type} [DecidableEq α] (xs : List α) :
    noDupBool xs = true ↔ xs.Nodup := by
  induction xs with
  | nil => simp [noDupBool]
  | cons x xs ih =>
    simp [noDupBool, List.nodup_cons, ih]

/-! ## Static per-statement stack budget checker (`stmtStackOk`) -/

/-- Check that every expression evaluation and every nested call inside `p` fits
within `rem` free stack words below `R_FP - 8 * fw`. -/
def stmtStackOk (L : ProgLayout) (budget : MlS → Nat) (env : LocalEnv) (rem : Nat) :
    ProgHOL 64 → Bool
  | .skip | .break => true
  | .seq p1 p2 => stmtStackOk L budget env rem p1 && stmtStackOk L budget env rem p2
  | .dec x sh e body =>
      let slotOff : Int := 0 -- `expStackNeed` does not inspect `fpOffset`
      let env' : LocalEnv := { name := x, shape := sh, fpOffset := slotOff } :: env
      decide (expStackNeed env e ≤ rem) && stmtStackOk L budget env' rem body
  | .assign .local _ e => decide (expStackNeed env e ≤ rem)
  | .assign .global _ e => decide (expStackNeed env e ≤ rem)
  | .store addr e =>
      decide (expStackNeed env addr ≤ rem) &&
      decide (1 + expStackNeed env e ≤ rem)
  | .storeByte addr e =>
      decide (expStackNeed env addr ≤ rem) &&
      decide (1 + expStackNeed env e ≤ rem)
  | .ite cond p1 p2 =>
      decide (expStackNeed env cond ≤ rem) &&
      stmtStackOk L budget env rem p1 &&
      stmtStackOk L budget env rem p2
  | .while cond body =>
      decide (expStackNeed env cond ≤ rem) &&
      stmtStackOk L budget env rem body
  | .return e => decide (expStackNeed env e ≤ rem)
  | .raise _ e => decide (expStackNeed env e ≤ rem)
  | .primitive _ .addCarry [e1, e2, e3] =>
      decide (expStackNeed env e1 ≤ rem) &&
      decide (1 + expStackNeed env e2 ≤ rem) &&
      decide (2 + expStackNeed env e3 ≤ rem)
  | .shMemLoad .opW .local _ addr => decide (expStackNeed env addr ≤ rem)
  | .shMemStore _ addr val =>
      decide (expStackNeed env addr ≤ rem) &&
      decide (1 + expStackNeed env val ≤ rem)
  | .extCall _ p1 l1 p2 l2 =>
      decide (expStackNeed env p1 ≤ rem) &&
      decide (1 + expStackNeed env l1 ≤ rem) &&
      decide (2 + expStackNeed env p2 ≤ rem) &&
      decide (3 + expStackNeed env l2 ≤ rem)
  | .call info fname args =>
      match L.lookupFn fname with
      | none => false
      | some fmeta =>
          decide (expListStackNeed env args ≤ rem) &&
          decide (paramsWords fmeta.params + budget fname ≤ rem) &&
          match info with
          | some (_, some (_, _, hbody)) => stmtStackOk L budget env rem hbody
          | _ => true
  | .decCall x sh fname args cont =>
      match L.lookupFn fname with
      | none => false
      | some fmeta =>
          let env' : LocalEnv := { name := x, shape := sh, fpOffset := 0 } :: env
          decide (expListStackNeed env args ≤ rem) &&
          decide (paramsWords fmeta.params + budget fname ≤ rem) &&
          stmtStackOk L budget env' rem cont
  | _ => false

/-- `expStackNeed` and `expListStackNeed` depend only on `(name, shape)` of slots, NOT `fpOffset`! -/
def EnvSameShapes (env1 env2 : LocalEnv) : Prop :=
  ∀ x : MlS, (env1.lookup x).map LocalSlot.shape = (env2.lookup x).map LocalSlot.shape

theorem envSameShapes_cons (x : MlS) (sh : ShapeHOL) (off1 off2 : Int) {e1 e2 : LocalEnv}
    (h : EnvSameShapes e1 e2) :
    EnvSameShapes ({ name := x, shape := sh, fpOffset := off1 } :: e1)
                  ({ name := x, shape := sh, fpOffset := off2 } :: e2) := by
  intro y
  simp only [LocalEnv.lookup, List.find?_cons]
  by_cases hxy : (x == y) = true
  · simp [hxy]
  · have hf : (x == y) = false := Bool.eq_false_iff.mpr hxy
    simp [hf]
    exact h y

mutual
theorem inferExpShape_of_sameShapes {e1 e2 : LocalEnv} (h : EnvSameShapes e1 e2) (e : ExpHOL 64) :
    inferExpShape e1 e = inferExpShape e2 e := by
  match e with
  | .const _ | .baseAddr | .topAddr | .bytesInWord | .var .global _ | .loadByte _
  | .op _ _ | .panop _ _ | .shift _ _ _ | .cmp _ _ _
  | .nstruct _ _ | .nfield _ _ | .load32 _ => rfl
  | .load sh _ => rfl
  | .var .local x => exact h x
  | .rfield idx inner =>
    simp only [inferExpShape, inferExpShape_of_sameShapes h inner]
  | .rstruct es =>
    simp only [inferExpShape, inferExpShapes_of_sameShapes h es]
termination_by sizeOf e

theorem inferExpShapes_of_sameShapes {e1 e2 : LocalEnv} (h : EnvSameShapes e1 e2)
    (es : List (ExpHOL 64)) : inferExpShapes e1 es = inferExpShapes e2 es := by
  match es with
  | [] => rfl
  | a :: as =>
    simp only [inferExpShapes, inferExpShape_of_sameShapes h a, inferExpShapes_of_sameShapes h as]
termination_by sizeOf es
end

theorem expOutWords_of_sameShapes {e1 e2 : LocalEnv} (h : EnvSameShapes e1 e2) (e : ExpHOL 64) :
    expOutWords e1 e = expOutWords e2 e := by
  simp only [expOutWords, inferExpShape_of_sameShapes h e]

mutual
theorem expStackNeed_of_sameShapes {e1 e2 : LocalEnv} (h : EnvSameShapes e1 e2) (e : ExpHOL 64) :
    expStackNeed e1 e = expStackNeed e2 e := by
  match e with
  | .const _ | .baseAddr | .topAddr | .bytesInWord | .var .global _
  | .nstruct _ _ | .nfield _ _ | .load32 _ => rfl
  | .var .local x =>
    simp only [expStackNeed]
    have hx := h x
    cases h1 : e1.lookup x <;> cases h2 : e2.lookup x <;> simp [h1, h2] at hx ⊢
    rw [hx]
  | .rfield idx inner =>
    cases inner with
    | var vk x =>
      cases vk with
      | «local» =>
        simp only [expStackNeed]
        have hx := h x
        cases h1 : e1.lookup x <;> cases h2 : e2.lookup x <;> simp [h1, h2] at hx ⊢
        rw [hx]
      | global => rfl
    | _ => rfl
  | .load sh addr => simp only [expStackNeed, expStackNeed_of_sameShapes h addr]
  | .loadByte addr => simp only [expStackNeed, expStackNeed_of_sameShapes h addr]
  | .rstruct es => simp only [expStackNeed, expListStackNeed_of_sameShapes h es]
  | .op _ [] => rfl
  | .op _ (e0 :: rest) =>
    simp only [expStackNeed, expStackNeed_of_sameShapes h e0, expOpRestStackNeed_of_sameShapes h rest]
  | .panop op args =>
    cases op with
    | mul =>
      match args with
      | [a, b] => simp only [expStackNeed, expStackNeed_of_sameShapes h a, expStackNeed_of_sameShapes h b]
      | [] | [_] | _ :: _ :: _ :: _ => rfl
  | .shift _ a b =>
    simp only [expStackNeed, expStackNeed_of_sameShapes h a, expStackNeed_of_sameShapes h b]
  | .cmp _ a b =>
    simp only [expStackNeed, expStackNeed_of_sameShapes h a, expStackNeed_of_sameShapes h b]
termination_by sizeOf e

theorem expListStackNeed_of_sameShapes {e1 e2 : LocalEnv} (h : EnvSameShapes e1 e2)
    (es : List (ExpHOL 64)) : expListStackNeed e1 es = expListStackNeed e2 es := by
  match es with
  | [] => rfl
  | a :: as =>
    simp only [expListStackNeed, expStackNeed_of_sameShapes h a,
      expOutWords_of_sameShapes h a, expListStackNeed_of_sameShapes h as]
termination_by sizeOf es

theorem expOpRestStackNeed_of_sameShapes {e1 e2 : LocalEnv} (h : EnvSameShapes e1 e2)
    (es : List (ExpHOL 64)) : expOpRestStackNeed e1 es = expOpRestStackNeed e2 es := by
  match es with
  | [] => rfl
  | a :: as =>
    simp only [expOpRestStackNeed, expStackNeed_of_sameShapes h a,
      expOpRestStackNeed_of_sameShapes h as]
termination_by sizeOf es
end

theorem stmtStackOk_of_sameShapes (L : ProgLayout) (budget : MlS → Nat)
    {e1 e2 : LocalEnv} (h : EnvSameShapes e1 e2) (rem : Nat) (p : ProgHOL 64) :
    stmtStackOk L budget e1 rem p = stmtStackOk L budget e2 rem p := by
  match p with
  | .skip | .break | .continue | .tick | .annot _ _ | .store32 _ _ => rfl
  | .seq p1 p2 =>
    simp only [stmtStackOk, stmtStackOk_of_sameShapes L budget h rem p1,
      stmtStackOk_of_sameShapes L budget h rem p2]
  | .dec x sh e body =>
    simp only [stmtStackOk, expStackNeed_of_sameShapes h e,
      stmtStackOk_of_sameShapes L budget (envSameShapes_cons x sh 0 0 h) rem body]
  | .assign vk _ e => cases vk <;> simp only [stmtStackOk, expStackNeed_of_sameShapes h e]
  | .store a e =>
    simp only [stmtStackOk, expStackNeed_of_sameShapes h a, expStackNeed_of_sameShapes h e]
  | .storeByte a e =>
    simp only [stmtStackOk, expStackNeed_of_sameShapes h a, expStackNeed_of_sameShapes h e]
  | .ite c p1 p2 =>
    simp only [stmtStackOk, expStackNeed_of_sameShapes h c,
      stmtStackOk_of_sameShapes L budget h rem p1, stmtStackOk_of_sameShapes L budget h rem p2]
  | .while c b =>
    simp only [stmtStackOk, expStackNeed_of_sameShapes h c,
      stmtStackOk_of_sameShapes L budget h rem b]
  | .return e => simp only [stmtStackOk, expStackNeed_of_sameShapes h e]
  | .raise _ e => simp only [stmtStackOk, expStackNeed_of_sameShapes h e]
  | .primitive _ op args =>
    cases op with
    | addCarry =>
      match args with
      | [a, b, c] =>
        simp only [stmtStackOk, expStackNeed_of_sameShapes h a,
          expStackNeed_of_sameShapes h b, expStackNeed_of_sameShapes h c]
      | [] | [_] | [_, _] | _ :: _ :: _ :: _ :: _ => rfl
  | .shMemLoad sz vk _ a =>
    cases sz <;> cases vk <;> simp only [stmtStackOk, expStackNeed_of_sameShapes h a]
  | .shMemStore _ a v =>
    simp only [stmtStackOk, expStackNeed_of_sameShapes h a, expStackNeed_of_sameShapes h v]
  | .extCall _ p1 l1 p2 l2 =>
    simp only [stmtStackOk, expStackNeed_of_sameShapes h p1, expStackNeed_of_sameShapes h l1,
      expStackNeed_of_sameShapes h p2, expStackNeed_of_sameShapes h l2]
  | .call info fname args =>
    unfold stmtStackOk
    cases L.lookupFn fname with
    | none => rfl
    | some fmeta =>
      simp only [expListStackNeed_of_sameShapes h args]
      cases hinfo : info with
      | none => rfl
      | some pair =>
        rcases pair with ⟨_, hand⟩
        cases hhand : hand with
        | none => rfl
        | some htrip =>
          rcases htrip with ⟨_, _, hb⟩
          have hsz : sizeOf hb < sizeOf info := by rw [hinfo, hhand]; simp; omega
          simp only [stmtStackOk_of_sameShapes L budget h rem hb]
  | .decCall x sh fname args cont =>
    unfold stmtStackOk
    cases L.lookupFn fname with
    | none => rfl
    | some fmeta =>
      simp only [expListStackNeed_of_sameShapes h args,
        stmtStackOk_of_sameShapes L budget (envSameShapes_cons x sh 0 0 h) rem cont]
termination_by sizeOf p

/-! ## Whole-program checker (`fnCheck`, `programCheck`) -/

def declKindOk : DeclHOL 64 → Bool
  | .name _ _ => false
  | .decl sh _ e =>
      decide (sh = .one) &&
      match e with
      | .const w => w == 0
      | _ => false
  | .exnDecl _ sh => decide (sh = .one)
  | .function _ => true

def fnCheck (L : ProgLayout) (budget : MlS → Nat) (M : Nat) (fi : FunDeclHOL 64) : Bool :=
  let env := initParamEnv fi.params
  let fw := countFrameWords 0 fi.body
  let pw := paramsWords fi.params
  let rw := shapeWords fi.returnShape
  let bb := fnBodyBytes L fi.params fi.body
  (fi.params.all (fun p => isFlatShape p.2)) &&
  isFlatShape fi.returnShape &&
  stmtWf L env 0 false fi.body &&
  decide (fw ≤ 256) &&
  decide (pw ≤ 254) &&
  decide (rw ≤ 8) &&
  decide (bb ≤ 1000000) &&
  decide (10 + fnBodySteps L fi.params fi.body ≤ M) &&
  decide (stmtMaxWhileTickSteps L env 0 fi.body ≤ M) &&
  decide (2 + fw ≤ budget fi.name) &&
  stmtStackOk L budget env (budget fi.name - (2 + fw)) fi.body

def totalFnBytes (L : ProgLayout) : Nat :=
  (L.fns.map fun m => prologueBytes m.frameWords + m.bodyBytes + epilogueBytes).sum

def totalCodeBytes (decls : List (DeclHOL 64)) : Nat :=
  let L := buildLayout decls
  (bootstrapAnchorPc - initialPc) + 24 + L.constPoolLen + totalFnBytes L

/-- Single computable whole-program checker sufficient for soundness & admission. -/
def programCheck (decls : List (DeclHOL 64)) (budget : MlS → Nat) (M : Nat) : Bool :=
  let L := buildLayout decls
  decls.all declKindOk &&
  noDupBool L.globals &&
  decide (L.globals.length ≤ globalsWords) &&
  noDupBool L.exns &&
  decide (L.exns.length ≤ 2047) &&
  noDupBool (L.fns.map FnMeta.name) &&
  (match L.lookupFn (ofString "main") with
   | some m => m.params.isEmpty && decide (budget (ofString "main") ≤ stackSize / 8)
   | none => false) &&
  decls.all (fun d => match d with | .function fi => fnCheck L budget M fi | _ => true) &&
  decide (0 < totalFnBytes L) &&
  decide (totalCodeBytes decls ≤ codeSizeLimit)

/-! ## Pass 1 / Pass 2 layout agreement (`buildLayout_layoutsMatch`) -/

private def buildLayoutL0 (decls : List (DeclHOL 64)) : ProgLayout :=
  let globs := extractGlobals decls
  let exns := extractExns decls
  let cchains := extractConstChains decls
  let fns := extractFunctions decls
  let dummyMetas := fns.map fun (name, params, body, retSh) =>
    { name := name, entryPc := 0, params := params, returnShape := retSh,
      frameWords := countFrameWords 0 body, bodyBytes := 0, bodySteps := 0 }
  { anchorPc := bootstrapAnchorPc, globals := globs, exns := exns,
    constChains := cchains, fns := dummyMetas }

private def assignPcsFn (L0 : ProgLayout) (pc : Nat) :
    List (MlS × List (MlS × ShapeHOL) × ProgHOL 64 × ShapeHOL) → List FnMeta
  | [] => []
  | (name, params, body, retSh) :: rest =>
      let fw := countFrameWords 0 body
      let bBytes := fnBodyBytes L0 params body
      let fnTotal := prologueBytes fw + bBytes + epilogueBytes
      let m : FnMeta :=
        { name := name, entryPc := pc, params := params, returnShape := retSh,
          frameWords := fw, bodyBytes := bBytes, bodySteps := 0 }
      m :: assignPcsFn L0 (pc + fnTotal) rest

private theorem buildLayout_eq_assignPcs (decls : List (DeclHOL 64)) :
    buildLayout decls =
      { buildLayoutL0 decls with
        fns := assignPcsFn (buildLayoutL0 decls) (buildLayoutL0 decls).codeStartPc (extractFunctions decls) } := by
  dsimp only [buildLayout, buildLayoutL0]
  congr 1
  suffices h : ∀ (pc : Nat) (fs : List (MlS × List (MlS × ShapeHOL) × ProgHOL 64 × ShapeHOL)),
      buildLayout.assignPcs (buildLayoutL0 decls) pc fs = assignPcsFn (buildLayoutL0 decls) pc fs from h _ _
  intro pc fs
  induction fs generalizing pc with
  | nil => rfl
  | cons f rest ih =>
    rcases f with ⟨nm, ps, bd, rs⟩
    simp only [buildLayout.assignPcs, assignPcsFn]
    congr 1
    exact ih _

private theorem constChainsByteLen_mod8 (cs : List (MlS × Nat × List (BitVec 64))) :
    constChainsByteLen cs % 8 = 0 := by
  induction cs with
  | nil => rfl
  | cons c rest ih => rcases c with ⟨_, _, ws⟩; simp [constChainsByteLen]; omega

private theorem buildLayoutL0_codeStartPc (decls : List (DeclHOL 64)) :
    (buildLayoutL0 decls).codeStartPc = bootstrapAnchorPc + 24 + (buildLayout decls).constPoolLen := rfl

private theorem buildLayoutL0_codeStartPc_mod4 (decls : List (DeclHOL 64)) :
    (buildLayoutL0 decls).codeStartPc % 4 = 0 := by
  rw [buildLayoutL0_codeStartPc]
  have h8 := constChainsByteLen_mod8 (buildLayout decls).constChains
  have h4 : (bootstrapAnchorPc + 24) % 4 = 0 := by decide
  change (bootstrapAnchorPc + 24 + constChainsByteLen (buildLayout decls).constChains) % 4 = 0
  omega

private theorem buildLayoutL0_codeStartPc_ge (decls : List (DeclHOL 64)) :
    bootstrapAnchorPc + 24 ≤ (buildLayoutL0 decls).codeStartPc := by
  rw [buildLayoutL0_codeStartPc]; omega

private theorem find?_assignPcs_match (L0 : ProgLayout) (pc : Nat)
    (fs : List (MlS × List (MlS × ShapeHOL) × ProgHOL 64 × ShapeHOL)) (fname : MlS) :
    match (fs.map fun (name, params, body, retSh) =>
            ({ name := name, entryPc := 0, params := params, returnShape := retSh,
               frameWords := countFrameWords 0 body, bodyBytes := 0, bodySteps := 0 } : FnMeta)).find?
            (fun m => m.name == fname),
          (assignPcsFn L0 pc fs).find? (fun m => m.name == fname) with
    | none, none => True
    | some m1, some m2 => m1.params = m2.params ∧ m1.returnShape = m2.returnShape
    | _, _ => False := by
  induction fs generalizing pc with
  | nil => trivial
  | cons f rest ih =>
    rcases f with ⟨nm, ps, bd, rs⟩
    simp only [List.map_cons, assignPcsFn, List.find?_cons]
    by_cases heq : (nm == fname) = true
    · simp [heq]
    · have hf : (nm == fname) = false := Bool.eq_false_iff.mpr heq
      simp only [hf]
      exact ih _

theorem buildLayout_layoutsMatch (decls : List (DeclHOL 64)) :
    LayoutsMatchMeta (buildLayoutL0 decls) (buildLayout decls) := by
  rw [buildLayout_eq_assignPcs]
  refine ⟨rfl, rfl, rfl, ?_⟩
  intro fname
  exact find?_assignPcs_match (buildLayoutL0 decls) (buildLayoutL0 decls).codeStartPc
    (extractFunctions decls) fname

/-! ## Extracting `CodeAt`, `PcExecRange`, and byte length from `compileAllFunctions` -/

theorem assignPcsFn_names (L0 : ProgLayout) (pc : Nat)
    (fs : List (MlS × List (MlS × ShapeHOL) × ProgHOL 64 × ShapeHOL)) :
    (assignPcsFn L0 pc fs).map FnMeta.name = fs.map Prod.fst := by
  induction fs generalizing pc with
  | nil => rfl
  | cons f rest ih =>
    rcases f with ⟨nm, ps, bd, rs⟩
    simp [assignPcsFn, ih]

theorem buildLayout_fn_names (decls : List (DeclHOL 64)) :
    (buildLayout decls).fns.map FnMeta.name = (extractFunctions decls).map Prod.fst := by
  rw [buildLayout_eq_assignPcs]
  exact assignPcsFn_names _ _ _

/-- `compileAllFunctions` helper recursion over a suffix `(fs, ms)` with matching `assignPcsFn`. -/
private theorem compileAllFunctions_go_props (L0 L : ProgLayout)
    (hmatch : LayoutsMatchMeta L0 L)
    (fs : List (MlS × List (MlS × ShapeHOL) × ProgHOL 64 × ShapeHOL))
    (pc : Nat)
    (hpc4 : pc % 4 = 0)
    (hpcLo : bootstrapAnchorPc + 24 ≤ pc)
    (hhiAll : pc + ((assignPcsFn L0 pc fs).map fun m =>
        prologueBytes m.frameWords + m.bodyBytes + epilogueBytes).sum ≤ initialPc + codeSizeLimit)
    (hwfAll : ∀ f ∈ fs,
        stmtWf L (initParamEnv f.2.1) 0 false f.2.2.1 = true ∧
        fnBodyBytes L f.2.1 f.2.2.1 ≤ 1000000) :
    progBytesLen (compileAllFunctions.go L fs (assignPcsFn L0 pc fs)) =
      ((assignPcsFn L0 pc fs).map fun m => prologueBytes m.frameWords + m.bodyBytes + epilogueBytes).sum ∧
    (∀ (mem : BitVec 64 → BitVec 8) (dom : BitVec 64 → Prop),
      CodeAt mem dom pc (compileAllFunctions.go L fs (assignPcsFn L0 pc fs)) →
      ∀ f ∈ fs,
        (fs.map Prod.fst).Nodup →
        ∃ m : FnMeta,
          (assignPcsFn L0 pc fs).find? (fun x => x.name == f.1) = some m ∧
          m.params = f.2.1 ∧
          m.returnShape = f.2.2.2 ∧
          m.frameWords = countFrameWords 0 f.2.2.1 ∧
          m.bodyBytes = fnBodyBytes L f.2.1 f.2.2.1 ∧
          m.entryPc % 4 = 0 ∧
          bootstrapAnchorPc + 24 ≤ m.entryPc ∧
          m.entryPc + (prologueBytes m.frameWords + m.bodyBytes + epilogueBytes) ≤ initialPc + codeSizeLimit ∧
          CodeAt mem dom m.entryPc (compileFunction L m.entryPc f.2.1 f.2.2.1)) := by
  induction fs generalizing pc with
  | nil =>
    refine ⟨rfl, fun _ _ _ _ hf _ => by cases hf⟩
  | cons f rest ih =>
    rcases f with ⟨nm, ps, bd, rs⟩
    have hwf0 := hwfAll (nm, ps, bd, rs) (by simp)
    have hsbEq : fnBodyBytes L0 ps bd = fnBodyBytes L ps bd :=
      fnBodyBytes_eq_of_layoutsMatch hmatch ps bd
    set fw := countFrameWords 0 bd
    set bBytes := fnBodyBytes L0 ps bd
    set fnTotal := prologueBytes fw + bBytes + epilogueBytes
    have h63 : pc + prologueBytes fw + fnBodyBytes L ps bd < 2 ^ 63 := by
      simp only [assignPcsFn, List.map_cons, List.sum_cons, initialPc, codeSizeLimit] at hhiAll
      dsimp only [fw, bBytes] at hsbEq ⊢
      omega
    have hfnLen : progBytesLen (compileFunction L pc ps bd) = fnTotal := by
      rw [compileFunction_bytesLen L pc ps bd hwf0.1 hwf0.2 h63, ← hsbEq]
    have hfn4 : fnTotal % 4 = 0 := by
      have h4 := progBytesLen_eq_four_mul_steps (compileFunction L pc ps bd)
      rw [hfnLen] at h4; omega
    have hhiRest : (pc + fnTotal) + ((assignPcsFn L0 (pc + fnTotal) rest).map fun m =>
        prologueBytes m.frameWords + m.bodyBytes + epilogueBytes).sum ≤ initialPc + codeSizeLimit := by
      simp only [assignPcsFn, List.map_cons, List.sum_cons] at hhiAll
      dsimp only [fnTotal, fw, bBytes]
      simpa only [Nat.add_assoc] using hhiAll
    obtain ⟨hlenRest, hcodeRest⟩ := ih (pc + fnTotal) (by omega) (by omega) hhiRest
      (fun g hg => hwfAll g (by simp [hg]))
    refine ⟨?_, ?_⟩
    · simp only [assignPcsFn, compileAllFunctions.go, progBytesLen_append, List.map_cons, List.sum_cons]
      rw [hfnLen]
      exact congrArg (fnTotal + ·) hlenRest
    · intro mem dom hcode g hg hnodup
      simp only [assignPcsFn, compileAllFunctions.go, codeAt_append] at hcode
      obtain ⟨hcHead, hcTail⟩ := hcode
      rw [hfnLen] at hcTail
      simp only [List.map_cons, List.nodup_cons] at hnodup
      simp only [List.mem_cons] at hg
      rcases hg with rfl | hgRest
      · refine ⟨{ name := nm, entryPc := pc, params := ps, returnShape := rs,
                  frameWords := fw, bodyBytes := bBytes, bodySteps := 0 },
          by simp [assignPcsFn, fw, bBytes], rfl, rfl, rfl, hsbEq, hpc4, hpcLo, ?_, hcHead⟩
        simp only [assignPcsFn, List.map_cons, List.sum_cons] at hhiAll
        change pc + fnTotal ≤ initialPc + codeSizeLimit
        omega
      · have hne : nm ≠ g.1 := by
          intro heq; apply hnodup.1
          rw [heq]; exact List.mem_map.mpr ⟨g, hgRest, rfl⟩
        obtain ⟨m, hfind, hmp, hmr, hmf, hmb, hm4, hmlo, hmhi, hmcode⟩ :=
          hcodeRest mem dom hcTail g hgRest hnodup.2
        have hbeq : (nm == g.1) = false := beq_eq_false_iff_ne.mpr hne
        exact ⟨m, by
          simp only [assignPcsFn, List.find?_cons, hbeq]
          exact hfind, hmp, hmr, hmf, hmb, hm4, hmlo, hmhi, hmcode⟩

/-- Exact byte length of `compileProgramBytes decls` when `programCheck` passes. -/
theorem compileProgramBytes_length (decls : List (DeclHOL 64)) (budget : MlS → Nat) (M : Nat)
    (hchk : programCheck decls budget M = true) :
    (compileProgramBytes decls).length = totalCodeBytes decls := by
  unfold programCheck at hchk
  simp only [Bool.and_eq_true, decide_eq_true_eq, List.all_eq_true] at hchk
  let L := buildLayout decls
  let mainPc := (L.lookupFn (ofString "main")).map FnMeta.entryPc |>.getD L.codeStartPc
  have hlen : (compileProgramBytes decls).length =
      progBytesLen (compileBootstrap mainPc) + progBytesLen mmioStubs +
      L.constPoolLen + progBytesLen (compileAllFunctions L decls) := by
    dsimp only [L, mainPc]
    simp only [compileProgramBytes, progBytesLen,
      List.flatMap_append, List.length_append]
    rw [constChainsBytes_length]
    rfl
  rw [hlen, compileBootstrap_bytes mainPc, mmioStubs_bytes]
  have hmatch := buildLayout_layoutsMatch decls
  have htot : totalCodeBytes decls ≤ codeSizeLimit := hchk.2
  have hhiAll : (buildLayoutL0 decls).codeStartPc +
      ((assignPcsFn (buildLayoutL0 decls) (buildLayoutL0 decls).codeStartPc (extractFunctions decls)).map fun m =>
        prologueBytes m.frameWords + m.bodyBytes + epilogueBytes).sum ≤ initialPc + codeSizeLimit := by
    have h1 : totalFnBytes (buildLayout decls) =
        ((assignPcsFn (buildLayoutL0 decls) (buildLayoutL0 decls).codeStartPc (extractFunctions decls)).map fun m =>
          prologueBytes m.frameWords + m.bodyBytes + epilogueBytes).sum := by
      unfold totalFnBytes; rw [buildLayout_eq_assignPcs]
    rw [← h1, buildLayoutL0_codeStartPc]
    unfold totalCodeBytes at htot; dsimp only at htot
    simp only [bootstrapAnchorPc, initialPc, codeSizeLimit] at htot ⊢
    omega
  have hwfAll : ∀ f ∈ extractFunctions decls,
      stmtWf L (initParamEnv f.2.1) 0 false f.2.2.1 = true ∧
      fnBodyBytes L f.2.1 f.2.2.1 ≤ 1000000 := by
    intro f hf
    have hmem : ∃ fi : FunDeclHOL 64, .function fi ∈ decls ∧
        f = (fi.name, fi.params, fi.body, fi.returnShape) := by
      clear hchk hlen hmatch htot hhiAll
      induction decls with
      | nil => simp [extractFunctions] at hf
      | cons d ds ih =>
        cases d with
        | function fi =>
          simp only [extractFunctions, List.mem_cons] at hf
          rcases hf with rfl | hrest
          · exact ⟨fi, by simp, rfl⟩
          · obtain ⟨fi', hm, heq⟩ := ih hrest; exact ⟨fi', by simp [hm], heq⟩
        | name _ _ | decl _ _ _ | exnDecl _ _ =>
          obtain ⟨fi', hm, heq⟩ := ih hf; exact ⟨fi', by simp [hm], heq⟩
    obtain ⟨fi, hfiMem, rfl⟩ := hmem
    have hfc := hchk.1.1.2 (.function fi) hfiMem
    simp only [fnCheck, Bool.and_eq_true, decide_eq_true_eq] at hfc
    exact ⟨hfc.1.1.1.1.1.1.1.1.2, hfc.1.1.1.1.2⟩
  have hgo := (compileAllFunctions_go_props (buildLayoutL0 decls) L hmatch
    (extractFunctions decls) (buildLayoutL0 decls).codeStartPc
    (buildLayoutL0_codeStartPc_mod4 decls)
    (buildLayoutL0_codeStartPc_ge decls) hhiAll hwfAll).1
  have hcaf : progBytesLen (compileAllFunctions L decls) = totalFnBytes L := by
    unfold compileAllFunctions totalFnBytes
    have hLfns : L.fns = assignPcsFn (buildLayoutL0 decls) (buildLayoutL0 decls).codeStartPc (extractFunctions decls) := by
      change (buildLayout decls).fns = _
      rw [buildLayout_eq_assignPcs]
    rw [hLfns]
    exact hgo
  rw [hcaf]
  rfl

/-- `programCheck decls budget M = true` implies `(mkSubmission decls K).Admitted`! -/
theorem programCheck_admitted (decls : List (DeclHOL 64)) (budget : MlS → Nat) (M : Nat) (K : NatE)
    (hchk : programCheck decls budget M = true) :
    (mkSubmission decls K).Admitted := by
  have hlen := compileProgramBytes_length decls budget M hchk
  unfold programCheck at hchk
  simp only [Bool.and_eq_true, decide_eq_true_eq] at hchk
  apply mkSubmission_admitted decls K
  · rw [hlen]; unfold totalCodeBytes; dsimp only
    have hpos : 0 < totalFnBytes (buildLayout decls) := hchk.1.2
    have h1 : initialPc ≤ bootstrapAnchorPc := by decide
    omega
  · rw [hlen]; exact hchk.2

/-- Extract `CodeAt`, `PcExecRange`, alignment, and metadata for any function in `decls`
from `programCheck` and `ProgramCodeLoaded`. -/
theorem codeAt_compileFunction_of_programCheck (decls : List (DeclHOL 64))
    (budget : MlS → Nat) (M : Nat)
    (hchk : programCheck decls budget M = true)
    (mem : BitVec 64 → BitVec 8) (dom : BitVec 64 → Prop)
    (hpcl : ProgramCodeLoaded decls mem dom)
    (fi : FunDeclHOL 64) (hfi : .function fi ∈ decls) :
    let L := buildLayout decls
    ∃ m : FnMeta,
      L.lookupFn fi.name = some m ∧
      m.params = fi.params ∧
      m.returnShape = fi.returnShape ∧
      m.frameWords = countFrameWords 0 fi.body ∧
      m.bodyBytes = fnBodyBytes L fi.params fi.body ∧
      m.entryPc % 4 = 0 ∧
      bootstrapAnchorPc + 24 ≤ m.entryPc ∧
      m.entryPc + (prologueBytes m.frameWords + m.bodyBytes + epilogueBytes) ≤ initialPc + codeSizeLimit ∧
      PcExecRange m.entryPc (prologueBytes m.frameWords + m.bodyBytes + epilogueBytes) ∧
      CodeAt mem dom m.entryPc (compileFunction L m.entryPc fi.params fi.body) := by
  intro L
  have hchk0 := hchk
  unfold programCheck at hchk
  simp only [Bool.and_eq_true, decide_eq_true_eq, List.all_eq_true] at hchk
  have hmatch := buildLayout_layoutsMatch decls
  have htot : totalCodeBytes decls ≤ codeSizeLimit := hchk.2
  have hhiAll : (buildLayoutL0 decls).codeStartPc +
      ((assignPcsFn (buildLayoutL0 decls) (buildLayoutL0 decls).codeStartPc (extractFunctions decls)).map fun m =>
        prologueBytes m.frameWords + m.bodyBytes + epilogueBytes).sum ≤ initialPc + codeSizeLimit := by
    have h1 : totalFnBytes (buildLayout decls) =
        ((assignPcsFn (buildLayoutL0 decls) (buildLayoutL0 decls).codeStartPc (extractFunctions decls)).map fun m =>
          prologueBytes m.frameWords + m.bodyBytes + epilogueBytes).sum := by
      unfold totalFnBytes; rw [buildLayout_eq_assignPcs]
    rw [← h1, buildLayoutL0_codeStartPc]
    unfold totalCodeBytes at htot; dsimp only at htot
    simp only [bootstrapAnchorPc, initialPc, codeSizeLimit] at htot ⊢
    omega
  have hwfAll : ∀ f ∈ extractFunctions decls,
      stmtWf L (initParamEnv f.2.1) 0 false f.2.2.1 = true ∧
      fnBodyBytes L f.2.1 f.2.2.1 ≤ 1000000 := by
    intro f hf
    have hmem : ∃ fi' : FunDeclHOL 64, .function fi' ∈ decls ∧
        f = (fi'.name, fi'.params, fi'.body, fi'.returnShape) := by
      clear hchk hchk0 hmatch htot hhiAll hpcl hfi
      induction decls with
      | nil => simp [extractFunctions] at hf
      | cons d ds ih =>
        cases d with
        | function fi' =>
          simp only [extractFunctions, List.mem_cons] at hf
          rcases hf with rfl | hrest
          · exact ⟨fi', by simp, rfl⟩
          · obtain ⟨fi'', hm, heq⟩ := ih hrest; exact ⟨fi'', by simp [hm], heq⟩
        | name _ _ | decl _ _ _ | exnDecl _ _ =>
          obtain ⟨fi'', hm, heq⟩ := ih hf; exact ⟨fi'', by simp [hm], heq⟩
    obtain ⟨fi', hfiMem, rfl⟩ := hmem
    have hfc := hchk.1.1.2 (.function fi') hfiMem
    simp only [fnCheck, Bool.and_eq_true, decide_eq_true_eq] at hfc
    exact ⟨hfc.1.1.1.1.1.1.1.1.2, hfc.1.1.1.1.2⟩
  have hnodup : ((extractFunctions decls).map Prod.fst).Nodup := by
    have hnd := (noDupBool_iff_nodup _).mp hchk.1.1.1.1.2
    rwa [buildLayout_fn_names] at hnd
  have hfMem : (fi.name, fi.params, fi.body, fi.returnShape) ∈ extractFunctions decls := by
    clear hchk hchk0 hmatch htot hhiAll hpcl hwfAll hnodup
    induction decls with
    | nil => cases hfi
    | cons d ds ih =>
      simp only [List.mem_cons] at hfi
      cases d with
      | function fi' =>
        rcases hfi with heq | hrest
        · cases heq; simp [extractFunctions]
        · simp [extractFunctions, ih hrest]
      | name _ _ | decl _ _ _ | exnDecl _ _ =>
        rcases hfi with heq | hrest
        · cases heq
        · exact ih hrest
  have hcodeGo : CodeAt mem dom (buildLayoutL0 decls).codeStartPc
      (compileAllFunctions.go L (extractFunctions decls)
        (assignPcsFn (buildLayoutL0 decls) (buildLayoutL0 decls).codeStartPc (extractFunctions decls))) := by
    have h3 := hpcl.2.2.2
    unfold compileAllFunctions at h3
    conv at h3 => arg 4; arg 3; rw [buildLayout_eq_assignPcs]
    exact h3
  obtain ⟨m, hfind, hmp, hmr, hmf, hmb, hm4, hmlo, hmhi, hmcode⟩ :=
    (compileAllFunctions_go_props (buildLayoutL0 decls) L hmatch (extractFunctions decls)
      (buildLayoutL0 decls).codeStartPc
      (buildLayoutL0_codeStartPc_mod4 decls)
      (buildLayoutL0_codeStartPc_ge decls) hhiAll hwfAll).2
      mem dom hcodeGo (fi.name, fi.params, fi.body, fi.returnShape) hfMem hnodup
  have hlook : L.lookupFn fi.name = some m := by
    unfold ProgLayout.lookupFn
    change (buildLayout decls).fns.find? _ = some m
    rw [buildLayout_eq_assignPcs]
    exact hfind
  exact ⟨m, hlook, hmp, hmr, hmf, hmb, hm4, hmlo, hmhi,
    Or.inr ⟨by omega, hmhi⟩, hmcode⟩

/-! ## Prologue and Epilogue Execution (`exec_prologue`, `exec_epilogue`) -/

private theorem prologue_off_ok (fw : Nat) (hfw : fw ≤ 256) :
    riscvValidImm (.inl .add) (BitVec.ofInt 64 (-8 * (fw : Int))) = true := by
  simp only [riscvValidImm, Bool.and_eq_true, decide_eq_true_eq]
  have hlo : riscvMin12.toInt = -2048 := by decide
  have hhi : riscvMax12.toInt = 2047 := by decide
  have hto : (BitVec.ofInt 64 (-8 * (fw : Int))).toInt = -8 * (fw : Int) := by
    rw [BitVec.toInt_ofInt, Int.bmod_eq_of_le (by omega) (by omega)]
  omega

/-- Execute `emitPrologue fw` in `≤ 5` RISC-V steps.
Saves `(old_FP, old_RA)` at `[sp - 16]` and `[sp - 8]`, sets `R_FP := sp - 16`,
sets `R_SP := sp - 16 - 8 * fw`, and preserves all other registers and memory outside `[sp - 16, sp)`. -/
theorem exec_prologue {σ : Type} (decls : List (DeclHOL 64)) (K : NatE)
    (hadm : (mkSubmission decls K).Admitted)
    (st : AsmState 64) (io : HolFfiState σ) (pc : Nat) (fw : Nat)
    (hok : AsmOkBase (mkSubmission decls K) st)
    (hpc : st.pc = BitVec.ofNat 64 pc)
    (hcode : CodeAt st.mem st.memDomain pc (emitPrologue fw))
    (hrange : PcExecRange pc (prologueBytes fw))
    (hfw : fw ≤ 256)
    (hsp : StackOk (st.regs R_SP) (2 + fw)) :
    let fpNew := st.regs R_SP - 16
    let spNew := fpNew - BitVec.ofNat 64 (8 * fw)
    let mem' := memWriteWord64 (memWriteWord64 st.mem fpNew (st.regs R_FP)) (fpNew + 8) (st.regs R_RA)
    ∃ st' : AsmState 64,
      AsmRun (mkSubmission decls K) st io 5 st' io ∧
      AsmOkBase (mkSubmission decls K) st' ∧
      st'.pc = BitVec.ofNat 64 (pc + prologueBytes fw) ∧
      st'.mem = mem' ∧
      st'.regs R_FP = fpNew ∧
      st'.regs R_SP = spNew ∧
      (∀ r : Nat, r ≠ R_SP → r ≠ R_FP → st'.regs r = st.regs r) ∧
      wordStoredAt st'.mem fpNew (st.regs R_FP) ∧
      wordStoredAt st'.mem (fpNew + 8) (st.regs R_RA) ∧
      (∀ a : BitVec 64, (a.toNat < fpNew.toNat ∨ (st.regs R_SP).toNat ≤ a.toNat) → st'.mem a = st.mem a) := by
  intro fpNew spNew mem'
  unfold emitPrologue at hcode
  rw [codeAt_append] at hcode
  obtain ⟨hcHead, hcTail⟩ := hcode
  have hheadB : progBytesLen [
      .inst (.arith (.binop .add R_SP R_SP (.imm (BitVec.ofInt 64 (-16))))),
      .inst (.mem .store R_FP (.addr R_SP 0)),
      .inst (.mem .store R_RA (.addr R_SP 8)),
      .inst (.arith (.binop .or R_FP R_SP (.reg R_SP)))] = 16 := by decide
  rw [hheadB] at hcTail
  obtain ⟨hc0, hc123⟩ := codeAt_cons.mp hcHead
  obtain ⟨hc1, hc23⟩ := codeAt_cons.mp hc123
  obtain ⟨hc2, hc3⟩ := codeAt_cons.mp hc23
  have hb0 : instBytes (.inst (.arith (.binop .add R_SP R_SP (.imm (BitVec.ofInt 64 (-16)))))) = 4 := by decide
  have hb1 : instBytes (.inst (.mem .store R_FP (.addr R_SP 0))) = 4 := by decide
  have hb2 : instBytes (.inst (.mem .store R_RA (.addr R_SP 8))) = 4 := by decide
  have hb3 : instBytes (.inst (.arith (.binop .or R_FP R_SP (.reg R_SP)))) = 4 := by decide
  rw [hb0] at hc1 hc23 hc2 hc3
  rw [hb1] at hc2 hc3
  rw [hb2] at hc3
  have hpro16 : 16 ≤ prologueBytes fw := by unfold prologueBytes; split_ifs <;> omega
  -- Stack arithmetic for `fpNew`
  have hsp16 : 16 ≤ (st.regs R_SP).toNat := by
    have := hsp.2.1; simp only [stackStart, ramEnd, ramStart, ramSize, stackSize] at this; omega
  have hfp_toNat : fpNew.toNat = (st.regs R_SP).toNat - 16 := by
    dsimp only [fpNew]
    rw [BitVec.toNat_sub_of_le (by simp [BitVec.le_def]; omega)]; simp
  have hfp8_toNat : (fpNew + 8).toNat = (st.regs R_SP).toNat - 8 := by
    have hlt : fpNew.toNat + 8 < 2 ^ 64 := by
      have := hsp.2.2; simp only [ramEnd, ramStart, ramSize] at this; omega
    rw [BitVec.toNat_add, show (8 : BitVec 64).toNat = 8 from rfl, Nat.mod_eq_of_lt hlt]; omega
  -- Step 1: `sp := sp - 16`
  have hrun0 := exec_addi decls K st io pc R_SP R_SP (BitVec.ofInt 64 (-16))
    hok hpc (codeAt_cons.mpr ⟨hc0, codeAt_nil _ _ _⟩)
    (pcExecRange_sub hrange (Nat.le_refl _) (by omega)) (by decide) (by decide) (by decide)
  have hadd16 : st.regs R_SP + BitVec.ofInt 64 (-16) = fpNew := by
    dsimp only [fpNew]
    rw [show BitVec.ofInt 64 (-16) = -(16 : BitVec 64) by decide, ← BitVec.sub_eq_add_neg]
  let st1 := updPc (BitVec.ofNat 64 (pc + 4)) (updReg R_SP fpNew st)
  rw [hadd16] at hrun0
  have hok1 : AsmOkBase (mkSubmission decls K) st1 :=
    ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩
  -- Step 2: `[sp + 0] := old_FP`
  have hdom0 : ∀ b : Nat, b < 8 → st1.memDomain (fpNew + BitVec.ofNat 64 b) := by
    intro b hb
    rw [hok1.memDomain_eq]
    apply stackByte_in_programDomain _ hadm
    unfold inStackBytes
    rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64)]
    have hlt : fpNew.toNat + b < 2 ^ 64 := by
      have := hsp.2.2; simp only [ramEnd, ramStart, ramSize] at this; omega
    rw [Nat.mod_eq_of_lt hlt]
    have := hsp.2.1; have := hsp.2.2; omega
  have hrun1 := exec_store64 decls K st1 io (pc + 4) R_FP R_SP 0 hok1 rfl
    (codeAt_cons.mpr ⟨hc1, codeAt_nil _ _ _⟩)
    (pcExecRange_sub hrange (by omega) (by omega))
    (by decide) (by decide) (by decide)
    (by simp [st1, updPc, updReg, hfp_toNat]; have := hsp.1; omega)
    (by simpa [st1, updPc, updReg] using hdom0)
  have hsp1_0 : st1.regs R_SP + 0 = fpNew := by simp [st1, updPc, updReg]
  have hfp1_eq : st1.regs R_FP = st.regs R_FP := by simp [st1, updPc, updReg, R_FP, R_SP]
  let st2 := updPc (BitVec.ofNat 64 (pc + 4 + 4))
    { st1 with mem := memWriteWord64 st.mem fpNew (st.regs R_FP) }
  rw [hsp1_0, hfp1_eq] at hrun1
  have hok2 : AsmOkBase (mkSubmission decls K) st2 :=
    ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩
  -- Step 3: `[sp + 8] := old_RA`
  have hc2' : CodeAt st2.mem st2.memDomain (pc + 4 + 4)
      [.inst (.mem .store R_RA (.addr R_SP 8)),
       .inst (.arith (.binop .or R_FP R_SP (.reg R_SP)))] := by
    have hlo_c : initialPc ≤ pc + 8 := by
      have hr := pcExecRange_sub hrange (by omega : pc ≤ pc + 8) (by omega : pc + 8 + 0 ≤ pc + prologueBytes fw)
      rcases hr with ⟨a, _⟩ | ⟨a, _⟩
      · exact a
      · simp only [bootstrapAnchorPc, initialPc] at a ⊢; omega
    have hhi_c : pc + 8 + progBytesLen [.inst (.mem .store R_RA (.addr R_SP 8)),
        .inst (.arith (.binop .or R_FP R_SP (.reg R_SP)))] ≤ initialPc + codeSizeLimit := by
      have hb23 : progBytesLen [.inst (.mem .store R_RA (.addr R_SP 8)),
          .inst (.arith (.binop .or R_FP R_SP (.reg R_SP)))] = 8 := by decide
      rw [hb23]
      rcases hrange with ⟨_, b⟩ | ⟨_, b⟩
      · simp only [bootstrapAnchorPc, initialPc, codeSizeLimit, ffiOffset] at b ⊢; omega
      · omega
    rw [hok2.memDomain_eq, ← hok.memDomain_eq]
    apply codeAt_preserved_by_ram_write hlo_c hhi_c
    · exact codeAt_cons.mpr ⟨hc2, by rw [hb2]; exact hc3⟩
    · intro x hx
      apply memWriteWord64_preserves_lt (lo := fpNew.toNat) (Nat.le_refl _)
        (by have := hsp.2.2; simp only [ramEnd, ramStart, ramSize] at this; omega)
      have hd := regions_disjoint
      have := hsp.2.1; simp only [heapStart] at hd; omega
  obtain ⟨hc2_s, hc3_s⟩ := codeAt_cons.mp hc2'
  rw [hb2] at hc3_s
  have hdom8 : ∀ b : Nat, b < 8 → st2.memDomain (fpNew + 8 + BitVec.ofNat 64 b) := by
    intro b hb
    rw [hok2.memDomain_eq]
    apply stackByte_in_programDomain _ hadm
    unfold inStackBytes
    rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64)]
    have hlt : (fpNew + 8).toNat + b < 2 ^ 64 := by
      have := hsp.2.2; simp only [ramEnd, ramStart, ramSize] at this; omega
    rw [Nat.mod_eq_of_lt hlt]
    have := hsp.2.1; have := hsp.2.2; omega
  have hrun2 := exec_store64 decls K st2 io (pc + 4 + 4) R_RA R_SP 8 hok2 rfl
    (codeAt_cons.mpr ⟨hc2_s, codeAt_nil _ _ _⟩)
    (pcExecRange_sub hrange (by omega) (by omega))
    (by decide) (by decide) (by decide)
    (by simp [st2, st1, updPc, updReg]; have := hsp.1; omega)
    (by simpa [st2, st1, updPc, updReg] using hdom8)
  have hsp2_8 : st2.regs R_SP + 8 = fpNew + 8 := by simp [st2, st1, updPc, updReg]
  have hra2_eq : st2.regs R_RA = st.regs R_RA := by simp [st2, st1, updPc, updReg, R_RA, R_SP]
  let st3 := updPc (BitVec.ofNat 64 (pc + 4 + 4 + 4)) { st2 with mem := mem' }
  rw [hsp2_8, hra2_eq] at hrun2
  have hok3 : AsmOkBase (mkSubmission decls K) st3 :=
    ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩
  -- Step 4: `R_FP := R_SP`
  have hc3_s' : CodeAt st3.mem st3.memDomain (pc + 4 + 4 + 4)
      [.inst (.arith (.binop .or R_FP R_SP (.reg R_SP)))] := by
    have hlo_c : initialPc ≤ pc + 4 + 4 + 4 := by
      have hr := pcExecRange_sub hrange (by omega : pc ≤ pc + 12) (by omega : pc + 12 + 0 ≤ pc + prologueBytes fw)
      rcases hr with ⟨a, _⟩ | ⟨a, _⟩
      · exact a
      · simp only [bootstrapAnchorPc, initialPc] at a ⊢; omega
    have hhi_c : pc + 4 + 4 + 4 + progBytesLen [.inst (.arith (.binop .or R_FP R_SP (.reg R_SP)))] ≤
        initialPc + codeSizeLimit := by
      have hb : progBytesLen [.inst (.arith (.binop .or R_FP R_SP (.reg R_SP)))] = 4 := by decide
      rw [hb]
      rcases hrange with ⟨_, b⟩ | ⟨_, b⟩
      · simp only [bootstrapAnchorPc, initialPc, codeSizeLimit, ffiOffset] at b ⊢; omega
      · omega
    rw [hok3.memDomain_eq, ← hok2.memDomain_eq]
    apply codeAt_preserved_by_ram_write hlo_c hhi_c hc3_s
    intro x hx
    apply memWriteWord64_preserves_lt (lo := (fpNew + 8).toNat) (Nat.le_refl _)
      (by have := hsp.2.2; simp only [ramEnd, ramStart, ramSize] at this; omega)
    have hd := regions_disjoint
    have := hsp.2.1; simp only [heapStart] at hd; omega
  have hrun3 := exec_binop_reg decls K st3 io (pc + 4 + 4 + 4) .or R_FP R_SP R_SP
    hok3 rfl hc3_s' (pcExecRange_sub hrange (by omega) (by omega))
    (by decide) (by decide) (by decide)
  have hor_eq : binopUpd R_FP .or (st3.regs R_SP) (st3.regs R_SP) st3 = updReg R_FP fpNew st3 := by
    have hsp3 : st3.regs R_SP = fpNew := by simp [st3, st2, st1, updPc, updReg]
    simp [binopUpd, hsp3]
  let st4 := updPc (BitVec.ofNat 64 (pc + 16)) (updReg R_FP fpNew st3)
  rw [hor_eq] at hrun3
  have hrun03 : AsmRun (mkSubmission decls K) st io 4 st4 io :=
    AsmRun.trans (AsmRun.trans (AsmRun.trans hrun0 hrun1) hrun2) hrun3
  -- Properties of `mem'`
  have hwsFp : wordStoredAt mem' fpNew (st.regs R_FP) := by
    intro b hb
    dsimp only [mem']
    have hba_lt : (fpNew + BitVec.ofNat 64 b).toNat < (fpNew + 8).toNat := by
      rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64)]
      have hlt : fpNew.toNat + b < 2 ^ 64 := by
        have := hsp.2.2; simp only [ramEnd, ramStart, ramSize] at this; omega
      rw [Nat.mod_eq_of_lt hlt]; omega
    rw [memWriteWord64_preserves_lt (lo := (fpNew + 8).toNat) (Nat.le_refl _)
      (by have := hsp.2.2; simp only [ramEnd, ramStart, ramSize] at this; omega) hba_lt]
    exact wordStoredAt_memWriteWord64 st.mem fpNew (st.regs R_FP) b hb
  have hwsRa : wordStoredAt mem' (fpNew + 8) (st.regs R_RA) :=
    wordStoredAt_memWriteWord64 _ (fpNew + 8) (st.regs R_RA)
  have hpresMem : ∀ a : BitVec 64, (a.toNat < fpNew.toNat ∨ (st.regs R_SP).toNat ≤ a.toNat) →
      mem' a = st.mem a := by
    intro a ha
    dsimp only [mem']
    have hhi1 : fpNew.toNat + 8 < 2 ^ 64 := by
      have := hsp.2.2; simp only [ramEnd, ramStart, ramSize] at this; omega
    have hhi2 : (fpNew + 8).toNat + 8 < 2 ^ 64 := by
      have := hsp.2.2; simp only [ramEnd, ramStart, ramSize] at this; omega
    rcases ha with hlt | hge
    · rw [memWriteWord64_preserves_lt (lo := (fpNew + 8).toNat) (Nat.le_refl _) hhi2 (by omega),
          memWriteWord64_preserves_lt (lo := fpNew.toNat) (Nat.le_refl _) hhi1 hlt]
    · rw [memWriteWord64_preserves_ge (hi := (st.regs R_SP).toNat) (by omega) hge,
          memWriteWord64_preserves_ge (hi := (st.regs R_SP).toNat) (by omega) hge]
  -- Step 5: optional `sp := sp - 8 * fw`
  by_cases hfw0 : fw = 0
  · subst hfw0
    have hspEq : spNew = fpNew := by simp [spNew]
    have hproB : prologueBytes 0 = 16 := rfl
    refine ⟨st4, hrun03.weaken (by omega),
      ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩,
      by rw [hproB]; rfl, rfl, by simp [st4, updPc, updReg],
      by simp [st4, st3, st2, st1, updPc, updReg, R_SP, R_FP, hspEq],
      fun r hspNe hfpNe => by simp [st4, st3, st2, st1, updPc, updReg, hspNe, hfpNe],
      hwsFp, hwsRa, hpresMem⟩
  · have hproB : prologueBytes fw = 20 := by unfold prologueBytes; simp [hfw0]
    have hne : (-8 * (fw : Int) == 0) = false := by simp only [beq_eq_false_iff_ne]; omega
    simp only [emitAddSp, hne, Bool.false_eq_true, ↓reduceIte] at hcTail
    have hok4 : AsmOkBase (mkSubmission decls K) st4 :=
      ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩
    have hcTail4 : CodeAt st4.mem st4.memDomain (pc + 16)
        [.inst (.arith (.binop .add R_SP R_SP (.imm (BitVec.ofInt 64 (-8 * (fw : Int))))))] := by
      have hlo_c : initialPc ≤ pc + 16 := by
        have hr := pcExecRange_sub hrange (by omega : pc ≤ pc + 16) (by omega : pc + 16 + 0 ≤ pc + prologueBytes fw)
        rcases hr with ⟨a, _⟩ | ⟨a, _⟩
        · exact a
        · simp only [bootstrapAnchorPc, initialPc] at a ⊢; omega
      have hhi_c : pc + 16 + progBytesLen
          [.inst (.arith (.binop .add R_SP R_SP (.imm (BitVec.ofInt 64 (-8 * (fw : Int))))))] ≤
          initialPc + codeSizeLimit := by
        have hb : progBytesLen [.inst (.arith (.binop .add R_SP R_SP (.imm (BitVec.ofInt 64 (-8 * (fw : Int))))))] = 4 := by
          simp [progBytesLen, riscvEnc, riscvAst, riscvEncode]
        rw [hb]; rw [hproB] at hrange
        rcases hrange with ⟨_, b⟩ | ⟨_, b⟩
        · simp only [bootstrapAnchorPc, initialPc, codeSizeLimit, ffiOffset] at b ⊢; omega
        · omega
      rw [hok4.memDomain_eq, ← hok.memDomain_eq]
      apply codeAt_preserved_by_ram_write hlo_c hhi_c hcTail
      intro x hx
      apply hpresMem x (Or.inl ?_)
      have hd := regions_disjoint
      have := hsp.2.1; simp only [heapStart] at hd; omega
    have hrun4 := exec_addi decls K st4 io (pc + 16) R_SP R_SP (BitVec.ofInt 64 (-8 * (fw : Int)))
      hok4 rfl hcTail4 (by rw [hproB] at hrange; exact pcExecRange_sub hrange (by omega) (by omega))
      (by decide) (by decide) (prologue_off_ok fw hfw)
    have hsp4_add : st4.regs R_SP + BitVec.ofInt 64 (-8 * (fw : Int)) = spNew := by
      have hsp4 : st4.regs R_SP = fpNew := by simp [st4, st3, st2, st1, updPc, updReg, R_SP, R_FP]
      rw [hsp4]; dsimp only [spNew]
      have hneg : BitVec.ofInt 64 (-8 * (fw : Int)) = -BitVec.ofNat 64 (8 * fw) := by
        have : -8 * (fw : Int) = -((8 * fw : Nat) : Int) := by push_cast; ring
        rw [this, BitVec.ofInt_neg, BitVec.ofInt_natCast]
      rw [hneg, ← BitVec.sub_eq_add_neg]
    let st5 := updPc (BitVec.ofNat 64 (pc + 20)) (updReg R_SP spNew st4)
    rw [hsp4_add] at hrun4
    refine ⟨st5, AsmRun.trans hrun03 hrun4,
      ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩,
      by rw [hproB]; rfl, rfl,
      by simp [st5, st4, updPc, updReg, R_FP, R_SP],
      by simp [st5, updPc, updReg],
      fun r hspNe hfpNe => by simp [st5, st4, st3, st2, st1, updPc, updReg, hspNe, hfpNe],
      hwsFp, hwsRa, hpresMem⟩

/-- Execute `emitEpilogue` in 5 RISC-V steps.
Restores `R_SP := oldFp + 16`, `R_FP := savedFp`, `R_RA := savedRa`, jumps to `savedRa`,
and preserves memory and all other registers (including `R_EXN` and `R_RET0..R_RET7`). -/
theorem exec_epilogue {σ : Type} (decls : List (DeclHOL 64)) (K : NatE)
    (hadm : (mkSubmission decls K).Admitted)
    (st : AsmState 64) (io : HolFfiState σ) (pc : Nat)
    (savedFp savedRa : BitVec 64)
    (hok : AsmOkBase (mkSubmission decls K) st)
    (hpc : st.pc = BitVec.ofNat 64 pc)
    (hcode : CodeAt st.mem st.memDomain pc emitEpilogue)
    (hrange : PcExecRange pc epilogueBytes)
    (hfpA : (st.regs R_FP).toNat % 8 = 0)
    (hfpB : stackStart ≤ (st.regs R_FP).toNat ∧ (st.regs R_FP).toNat + 16 ≤ ramEnd)
    (hwsFp : wordStoredAt st.mem (st.regs R_FP) savedFp)
    (hwsRa : wordStoredAt st.mem (st.regs R_FP + 8) savedRa)
    (hra4 : savedRa.toNat % 4 = 0) :
    ∃ st' : AsmState 64,
      AsmRun (mkSubmission decls K) st io 5 st' io ∧
      AsmOkBase (mkSubmission decls K) st' ∧
      st'.pc = savedRa ∧
      st'.mem = st.mem ∧
      st'.regs R_FP = savedFp ∧
      st'.regs R_RA = savedRa ∧
      st'.regs R_SP = st.regs R_FP + 16 ∧
      (∀ r : Nat, r ≠ R_SP → r ≠ R_FP → r ≠ R_RA → st'.regs r = st.regs r) := by
  unfold emitEpilogue at hcode
  obtain ⟨hc0, hc1234⟩ := codeAt_cons.mp hcode
  obtain ⟨hc1, hc234⟩ := codeAt_cons.mp hc1234
  obtain ⟨hc2, hc34⟩ := codeAt_cons.mp hc234
  obtain ⟨hc3, hc4⟩ := codeAt_cons.mp hc34
  have hb0 : instBytes (.inst (.arith (.binop .or R_SP R_FP (.reg R_FP)))) = 4 := by decide
  have hb1 : instBytes (.inst (.mem .load R_FP (.addr R_SP 0))) = 4 := by decide
  have hb2 : instBytes (.inst (.mem .load R_RA (.addr R_SP 8))) = 4 := by decide
  have hb3 : instBytes (.inst (.arith (.binop .add R_SP R_SP (.imm 16)))) = 4 := by decide
  rw [hb0] at hc1 hc234 hc2 hc34 hc3 hc4
  rw [hb1] at hc2 hc34 hc3 hc4
  rw [hb2] at hc3 hc4
  rw [hb3] at hc4
  -- Step 1: `R_SP := R_FP`
  have hrun0 := exec_binop_reg decls K st io pc .or R_SP R_FP R_FP hok hpc
    (codeAt_cons.mpr ⟨hc0, codeAt_nil _ _ _⟩)
    (pcExecRange_sub hrange (Nat.le_refl _) (by unfold epilogueBytes; omega))
    (by decide) (by decide) (by decide)
  have hor0 : binopUpd R_SP .or (st.regs R_FP) (st.regs R_FP) st = updReg R_SP (st.regs R_FP) st := by
    simp [binopUpd]
  let st1 := updPc (BitVec.ofNat 64 (pc + 4)) (updReg R_SP (st.regs R_FP) st)
  rw [hor0] at hrun0
  have hok1 : AsmOkBase (mkSubmission decls K) st1 :=
    ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩
  -- Step 2: `R_FP := [R_SP + 0]`
  have hdom0 : ∀ b : Nat, b < 8 → st1.memDomain (st.regs R_FP + BitVec.ofNat 64 b) := by
    intro b hb
    rw [hok1.memDomain_eq]
    apply stackByte_in_programDomain _ hadm
    unfold inStackBytes
    rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64)]
    have hlt : (st.regs R_FP).toNat + b < 2 ^ 64 := by
      simp only [ramEnd, ramStart, ramSize] at hfpB; omega
    rw [Nat.mod_eq_of_lt hlt]; omega
  have hrun1 := exec_load64 decls K st1 io (pc + 4) R_FP R_SP 0 savedFp hok1 rfl
    (codeAt_cons.mpr ⟨hc1, codeAt_nil _ _ _⟩)
    (pcExecRange_sub hrange (by omega) (by unfold epilogueBytes; omega))
    (by decide) (by decide) (by decide)
    (by simp [st1, updPc, updReg, hfpA])
    (by simpa [st1, updPc, updReg] using hdom0)
    (by simpa [st1, updPc, updReg] using hwsFp)
  let st2 := updPc (BitVec.ofNat 64 (pc + 4 + 4)) (updReg R_FP savedFp st1)
  have hok2 : AsmOkBase (mkSubmission decls K) st2 :=
    ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩
  -- Step 3: `R_RA := [R_SP + 8]`
  have hfp8_toNat : (st.regs R_FP + 8).toNat = (st.regs R_FP).toNat + 8 := by
    have hlt : (st.regs R_FP).toNat + 8 < 2 ^ 64 := by
      simp only [ramEnd, ramStart, ramSize] at hfpB; omega
    rw [BitVec.toNat_add, show (8 : BitVec 64).toNat = 8 from rfl, Nat.mod_eq_of_lt hlt]
  have hdom8 : ∀ b : Nat, b < 8 → st2.memDomain (st.regs R_FP + 8 + BitVec.ofNat 64 b) := by
    intro b hb
    rw [hok2.memDomain_eq]
    apply stackByte_in_programDomain _ hadm
    unfold inStackBytes
    rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : b < 2 ^ 64), hfp8_toNat]
    have hlt : (st.regs R_FP).toNat + 8 + b < 2 ^ 64 := by
      simp only [ramEnd, ramStart, ramSize] at hfpB; omega
    rw [Nat.mod_eq_of_lt hlt]; omega
  have hsp_ne_fp : R_SP ≠ R_FP := by decide
  have hrun2 := exec_load64 decls K st2 io (pc + 4 + 4) R_RA R_SP 8 savedRa hok2 rfl
    (codeAt_cons.mpr ⟨hc2, codeAt_nil _ _ _⟩)
    (pcExecRange_sub hrange (by omega) (by unfold epilogueBytes; omega))
    (by decide) (by decide) (by decide)
    (by simp [st2, st1, updPc, updReg, hsp_ne_fp]; omega)
    (by simpa [st2, st1, updPc, updReg, hsp_ne_fp] using hdom8)
    (by simpa [st2, st1, updPc, updReg, hsp_ne_fp] using hwsRa)
  let st3 := updPc (BitVec.ofNat 64 (pc + 4 + 4 + 4)) (updReg R_RA savedRa st2)
  have hok3 : AsmOkBase (mkSubmission decls K) st3 :=
    ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩
  -- Step 4: `R_SP := R_SP + 16`
  have hrun3 := exec_addi decls K st3 io (pc + 4 + 4 + 4) R_SP R_SP 16 hok3 rfl
    (codeAt_cons.mpr ⟨hc3, codeAt_nil _ _ _⟩)
    (pcExecRange_sub hrange (by omega) (by unfold epilogueBytes; omega))
    (by decide) (by decide) (by decide)
  have hadd16 : st3.regs R_SP + 16 = st.regs R_FP + 16 := by
    simp [st3, st2, st1, updPc, updReg, R_SP, R_RA, R_FP]
  let st4 := updPc (BitVec.ofNat 64 (pc + 4 + 4 + 4 + 4)) (updReg R_SP (st.regs R_FP + 16) st3)
  rw [hadd16] at hrun3
  have hok4 : AsmOkBase (mkSubmission decls K) st4 :=
    ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩
  -- Step 5: `jumpReg R_RA`
  have hra4_eq : st4.regs R_RA = savedRa := by simp [st4, st3, updPc, updReg, R_RA, R_SP]
  let st5 := updPc savedRa st4
  have hrun4 : AsmRun (mkSubmission decls K) st4 io 1 st5 io := by
    have hsteps : instSteps (.jumpReg R_RA) = 1 := rfl
    have hbytes : (riscvEnc (.jumpReg R_RA)).length = 4 := rfl
    rw [← hsteps]
    apply AsmRun.step_eq (mkSubmission decls K) st4 st5 io (.jumpReg R_RA)
      hok4.memDomain_eq.symm
      (pcExecRange_disjoint decls K st4 (pc + 4 + 4 + 4 + 4) 4 rfl
        (pcExecRange_sub hrange (by omega) (by unfold epilogueBytes; omega)))
      (by exact (codeAt_cons.mp hc4).1)
      hok4.lr_eq hok4.be_eq hok4.align_eq
      (by
        have halignRa : holAligned 2 savedRa = true := by
          rw [Flapjack.holAligned_iff]; exact hra4
        simp only [asmUpd, readReg, hok4.align_eq, hra4_eq, halignRa,
          assertState, Bool.not_true, Bool.false_or]
        rw [← hok4.align_eq])
      (by simp [st5, updPc, hok4.not_failed])
      (by decide)
  exact ⟨st5, AsmRun.trans (AsmRun.trans (AsmRun.trans (AsmRun.trans hrun0 hrun1) hrun2) hrun3) hrun4,
    ⟨hok.memDomain_eq, hok.lr_eq, hok.be_eq, hok.align_eq, hok.not_failed⟩,
    rfl, rfl,
    by simp [st5, st4, st3, st2, updPc, updReg, R_FP, R_SP, R_RA],
    by simp [st5, st4, st3, updPc, updReg, R_RA, R_SP],
    by simp [st5, st4, updPc, updReg],
    fun r hspNe hfpNe hraNe => by simp [st5, st4, st3, st2, st1, updPc, updReg, hspNe, hfpNe, hraNe]⟩

/-! ## Parameter environment invariant (`EnvSlotsAbove`, `initParamEnv_localEnvRel`) -/

/-- All words of all slots in `env` have `fp`-relative offsets `≥ -8 * nextSlot`. -/
def EnvSlotsAbove (nextSlot : Nat) (env : LocalEnv) : Prop :=
  ∀ s ∈ env, ∀ j : Nat, j < shapeWords s.shape → -(8 * (nextSlot : Int)) ≤ s.fpOffset - 8 * (j : Int)

private theorem paramOff_ok (k : Nat) (hk : k < 254) :
    asmAddrOffsetOkExact riscvConfig (BitVec.ofInt 64 (16 + 8 * (k : Int))) = true := by
  simp only [asmAddrOffsetOkExact, asmOffsetOkExact, asmAligned, Bool.and_eq_true, decide_eq_true_eq]
  have hlo : (riscvConfig.addrOffset.1).toInt = -2048 := by decide
  have hhi : (riscvConfig.addrOffset.2).toInt = 2047 := by decide
  have hto : (BitVec.ofInt 64 (16 + 8 * (k : Int))).toInt = 16 + 8 * (k : Int) := by
    rw [BitVec.toInt_ofInt, Int.bmod_eq_of_le (by omega) (by omega)]
  exact ⟨⟨by omega, by omega⟩, by change _ % 1 = 0; exact Nat.mod_one _⟩

private theorem foldl_update_lookup_of_nodup {α : Type}
    (ps : List (MlS × α)) (hnd : (ps.map Prod.fst).Nodup)
    (init : MlS → Option α) (x : MlS) :
    (List.foldl (fun (m : MlS → Option α) (e : MlS × α) =>
      fun c => if c = e.1 then some e.2 else m c) init ps) x =
      match ps.find? (fun p => p.1 == x) with
      | some p => some p.2
      | none => init x := by
  induction ps generalizing init with
  | nil => rfl
  | cons p rest ih =>
    simp only [List.map_cons, List.nodup_cons] at hnd
    simp only [List.foldl_cons, List.find?_cons]
    rw [ih hnd.2]
    by_cases hpx : p.1 = x
    · subst hpx
      have hnone : rest.find? (fun q => q.1 == p.1) = none := by
        rw [List.find?_eq_none]
        intro q hq heq
        simp only [beq_iff_eq] at heq
        apply hnd.1; rw [← heq]; exact List.mem_map.mpr ⟨q, hq, rfl⟩
      simp [hnone]
    · have hbf : (p.1 == x) = false := beq_eq_false_iff_ne.mpr hpx
      simp only [hbf]
      cases rest.find? (fun q => q.1 == x) with
      | some q => rfl
      | none => simp [Ne.symm hpx]

mutual
theorem shapeEqHOL_eq_iff (s1 s2 : ShapeHOL) :
    shapeEqHOL s1 s2 = true ↔ s1 = s2 := by
  match s1, s2 with
  | .one, .one => simp [shapeEqHOL]
  | .named n1, .named n2 => simp [shapeEqHOL]
  | .comb l1, .comb l2 =>
    simp only [shapeEqHOL, ShapeHOL.comb.injEq]
    exact shapeEqListHOL_eq_iff l1 l2
  | .one, .comb _ | .one, .named _ | .comb _, .one | .comb _, .named _
  | .named _, .one | .named _, .comb _ => simp [shapeEqHOL]
termination_by sizeOf s1

private theorem shapeEqListHOL_eq_iff (l1 l2 : List ShapeHOL) :
    shapeEqHOL.shapeEqListHOL l1 l2 = true ↔ l1 = l2 := by
  match l1, l2 with
  | [], [] => simp [shapeEqHOL.shapeEqListHOL]
  | [], _ :: _ => simp [shapeEqHOL.shapeEqListHOL]
  | _ :: _, [] => simp [shapeEqHOL.shapeEqListHOL]
  | a :: as, b :: bs =>
    simp only [shapeEqHOL.shapeEqListHOL, Bool.and_eq_true, List.cons.injEq]
    rw [shapeEqHOL_eq_iff a b, shapeEqListHOL_eq_iff as bs]
termination_by sizeOf l1
end

private theorem bv64_add_sub_cancel (x y : BitVec 64) : x + y - y = x := by
  apply BitVec.eq_of_toNat_eq
  simp only [BitVec.toNat_sub, BitVec.toNat_add]
  have hx := x.isLt; have hy := y.isLt
  omega

private theorem flattenWordsList_length_eq_paramsWords
    (ps : List (MlS × ShapeHOL)) (vs : List (ValueHOL 64))
    (hfl : ∀ p ∈ ps, isFlatShape p.2 = true) (hl : ps.length = vs.length)
    (hs : (ps.zip vs).all (fun p => shapeEqHOL p.1.2 (shapeOfHOLExact p.2)) = true) :
    (flattenWordsList vs).length = paramsWords ps := by
  induction ps generalizing vs with
  | nil => cases vs <;> simp_all [flattenWordsList, paramsWords]
  | cons p rest ihp =>
    cases vs with
    | nil => simp at hl
    | cons u us =>
      simp only [List.length_cons, Nat.add_right_cancel_iff, List.zip_cons_cons,
        List.all_cons, Bool.and_eq_true, flattenWordsList, List.length_append,
        paramsWords, List.map_cons, List.sum_cons] at hl hs ⊢
      have hfp := hfl p (by simp)
      have hsp := (shapeEqHOL_eq_iff _ _).mp hs.1
      rw [flattenWords_length_eq_shapeWords u (by rw [← hsp]; exact hfp), ← hsp,
        ihp us (fun q hq => hfl q (by simp [hq])) hl hs.2]
      rfl

private theorem initParamEnvAux_props (argWords fw : Nat) (haw : argWords ≤ 254)
    (fp : BitVec 64) (mem : BitVec 64 → BitVec 8)
    (params : List (MlS × ShapeHOL)) (vals : List (ValueHOL 64)) (cursor : Nat)
    (hflat : ∀ p ∈ params, isFlatShape p.2 = true)
    (hnd : (params.map Prod.fst).Nodup)
    (hlen : params.length = vals.length)
    (hsh : (params.zip vals).all (fun p => shapeEqHOL p.1.2 (shapeOfHOLExact p.2)) = true)
    (hcur : cursor + paramsWords params ≤ argWords)
    (hwords : wordsStoredDown mem (fp + BitVec.ofInt 64 (16 + 8 * ((argWords - 1 - cursor : Nat) : Int)))
      (flattenWordsList vals)) :
    (∀ s ∈ initParamEnvAux argWords cursor params, SlotInRange fp fw argWords s) ∧
    (initParamEnvAux argWords cursor params).Pairwise SlotsDisjoint ∧
    EnvSlotsAbove 0 (initParamEnvAux argWords cursor params) ∧
    (∀ (x : MlS) (slot : LocalSlot), (initParamEnvAux argWords cursor params).lookup x = some slot →
      ∃ v : ValueHOL 64,
        ((params.map Prod.fst).zip vals).find? (fun p => p.1 == x) = some (x, v) ∧
        shapeOfHOLExact v = slot.shape ∧
        wordsStoredDown mem (fp + BitVec.ofInt 64 slot.fpOffset) (flattenWords v)) := by
  induction params generalizing vals cursor with
  | nil =>
    cases vals with
    | nil =>
      refine ⟨fun _ h => (by cases h), List.Pairwise.nil, fun _ h _ _ => (by cases h),
        fun _ _ h => (by simp [initParamEnvAux, LocalEnv.lookup] at h)⟩
    | cons _ _ => simp at hlen
  | cons p rest ih =>
    cases vals with
    | nil => simp at hlen
    | cons v vs =>
      rcases p with ⟨x, sh⟩
      simp only [List.map_cons, List.nodup_cons, List.length_cons, Nat.add_right_cancel_iff,
        List.zip_cons_cons, List.all_cons, Bool.and_eq_true, paramsWords, List.sum_cons] at hnd hlen hsh hcur
      have hflatSh : isFlatShape sh = true := hflat (x, sh) (by simp)
      have hshEq : sh = shapeOfHOLExact v := (shapeEqHOL_eq_iff _ _).mp hsh.1
      have hvLen : (flattenWords v).length = shapeWords sh := by
        rw [flattenWords_length_eq_shapeWords v (by rw [← hshEq]; exact hflatSh), ← hshEq]
      simp only [flattenWordsList] at hwords
      have hslot : SlotInRange fp fw argWords
          { name := x, shape := sh, fpOffset := 16 + 8 * ((argWords - 1 - cursor : Nat) : Int) } := by
        refine ⟨hflatSh, fun j hj => ?_⟩
        dsimp only at hj ⊢
        have hoff_eq : 16 + 8 * ((argWords - 1 - cursor : Nat) : Int) - 8 * (j : Int) =
            16 + 8 * ((argWords - 1 - cursor - j : Nat) : Int) := by omega
        rw [hoff_eq]
        exact ⟨paramOff_ok (argWords - 1 - cursor - j) (by omega), Or.inr ⟨by omega, by omega⟩, by omega⟩
      have hwordsV : wordsStoredDown mem (fp + BitVec.ofInt 64 (16 + 8 * ((argWords - 1 - cursor : Nat) : Int)))
          (flattenWords v) := by
        intro i hi
        have h1 := hwords i (by simp only [List.length_append]; omega)
        simpa [List.getElem_append_left hi] using h1
      have hwordsVs : wordsStoredDown mem
          (fp + BitVec.ofInt 64 (16 + 8 * ((argWords - 1 - (cursor + shapeWords sh) : Nat) : Int)))
          (flattenWordsList vs) := by
        intro i hi
        have h1 := hwords (shapeWords sh + i) (by simp only [List.length_append, hvLen]; omega)
        have hget : (flattenWords v ++ flattenWordsList vs)[shapeWords sh + i]'(by simp only [List.length_append, hvLen]; omega) =
            (flattenWordsList vs)[i]'hi := by
          rw [List.getElem_append_right (by omega)]
          congr 1; omega
        rw [hget] at h1
        have haddr : fp + BitVec.ofInt 64 (16 + 8 * ((argWords - 1 - (cursor + shapeWords sh) : Nat) : Int)) -
            BitVec.ofNat 64 (8 * i) =
            fp + BitVec.ofInt 64 (16 + 8 * ((argWords - 1 - cursor : Nat) : Int)) -
            BitVec.ofNat 64 (8 * (shapeWords sh + i)) := by
          have hle : cursor + shapeWords sh + i < argWords := by
            have hvsLen := flattenWordsList_length_eq_paramsWords rest vs
              (fun z hz => hflat z (by simp [hz])) hlen hsh.2
            unfold paramsWords at hvsLen; omega
          have hnat : 16 + 8 * (argWords - 1 - (cursor + shapeWords sh)) + 8 * (shapeWords sh + i) =
              16 + 8 * (argWords - 1 - cursor) + 8 * i := by omega
          have h1 : BitVec.ofInt 64 (16 + 8 * ((argWords - 1 - (cursor + shapeWords sh) : Nat) : Int)) =
              BitVec.ofNat 64 (16 + 8 * (argWords - 1 - (cursor + shapeWords sh))) := by
            rw [← BitVec.ofInt_natCast]; push_cast; rfl
          have h2 : BitVec.ofInt 64 (16 + 8 * ((argWords - 1 - cursor : Nat) : Int)) =
              BitVec.ofNat 64 (16 + 8 * (argWords - 1 - cursor)) := by
            rw [← BitVec.ofInt_natCast]; push_cast; rfl
          have h3 : BitVec.ofNat 64 (16 + 8 * (argWords - 1 - (cursor + shapeWords sh))) +
              BitVec.ofNat 64 (8 * (shapeWords sh + i)) =
              BitVec.ofNat 64 (16 + 8 * (argWords - 1 - cursor)) + BitVec.ofNat 64 (8 * i) := by
            rw [← BitVec.ofNat_add, ← BitVec.ofNat_add, hnat]
          rw [h1, h2]
          set a := BitVec.ofNat 64 (16 + 8 * (argWords - 1 - (cursor + shapeWords sh)))
          set b := BitVec.ofNat 64 (8 * i)
          set c := BitVec.ofNat 64 (16 + 8 * (argWords - 1 - cursor))
          set d := BitVec.ofNat 64 (8 * (shapeWords sh + i))
          calc fp + a - b = fp + a + d - d - b := by rw [bv64_add_sub_cancel]
            _ = fp + (a + d) - d - b := by rw [BitVec.add_assoc]
            _ = fp + (c + b) - d - b := by rw [h3]
            _ = fp + c + b - b - d := by rw [← BitVec.add_assoc, BitVec.sub_sub, BitVec.add_comm d b, ← BitVec.sub_sub]
            _ = fp + c - d := by rw [bv64_add_sub_cancel]
        rwa [haddr]
      obtain ⟨hR1, hR2, hR3, hR4⟩ := ih vs (cursor + shapeWords sh)
        (fun q hq => hflat q (by simp [hq])) hnd.2 hlen hsh.2 (by unfold paramsWords; omega) hwordsVs
      have hAboveRest : ∀ s ∈ initParamEnvAux argWords (cursor + shapeWords sh) rest,
          ∀ j < shapeWords s.shape,
            s.fpOffset - 8 * (j : Int) ≤ 16 + 8 * ((argWords - 1 - (cursor + shapeWords sh) : Nat) : Int) ∧
            shapeWords s.shape ≤ paramsWords rest := by
        clear hwords hwordsV hwordsVs hR1 hR2 hR3 hR4
        have haux : ∀ (c : Nat) (rs : List (MlS × ShapeHOL)),
            ∀ s ∈ initParamEnvAux argWords c rs, ∀ j < shapeWords s.shape,
              s.fpOffset - 8 * (j : Int) ≤ 16 + 8 * ((argWords - 1 - c : Nat) : Int) ∧
              shapeWords s.shape ≤ paramsWords rs := by
          intro c rs
          induction rs generalizing c with
          | nil => intro _ h; cases h
          | cons q qs ihq =>
            intro s hs j hj
            simp only [initParamEnvAux, List.mem_cons] at hs
            rcases hs with rfl | hs'
            · simp only [paramsWords, List.map_cons, List.sum_cons]; dsimp only at hj ⊢; omega
            · have ⟨h1, h2⟩ := ihq (c + shapeWords q.2) s hs' j hj
              simp only [paramsWords, List.map_cons, List.sum_cons] at h2 ⊢
              exact ⟨by omega, by omega⟩
        exact haux (cursor + shapeWords sh) rest
      refine ⟨?_, ?_, ?_, ?_⟩
      · intro s hs
        simp only [initParamEnvAux, List.mem_cons] at hs
        rcases hs with rfl | hs'; exact hslot; exact hR1 s hs'
      · simp only [initParamEnvAux, List.pairwise_cons]
        refine ⟨fun s hs j1 j2 hj1 hj2 => ?_, hR2⟩
        have ⟨hle, hsw⟩ := hAboveRest s hs j2 hj2
        unfold paramsWords at hsw
        dsimp only at hj1 ⊢; omega
      · intro s hs j hj
        simp only [initParamEnvAux, List.mem_cons] at hs
        rcases hs with rfl | hs'
        · dsimp only at hj ⊢; omega
        · exact hR3 s hs' j hj
      · intro y slot hlu
        simp only [initParamEnvAux, LocalEnv.lookup, List.find?_cons, List.map_cons, List.zip_cons_cons] at hlu ⊢
        by_cases hxy : (x == y) = true
        · simp only [hxy, Option.some.injEq] at hlu ⊢
          subst hlu
          have heq : x = y := beq_iff_eq.mp hxy
          subst heq
          exact ⟨v, rfl, hshEq.symm, hwordsV⟩
        · have hf : (x == y) = false := Bool.eq_false_iff.mpr hxy
          simp only [hf] at hlu ⊢
          exact hR4 y slot hlu

/-- Main parameter-binding lemma for function calls:
given caller-pushed flattened `argVals` at `[fp + 16, fp + 16 + 8 * paramsWords params)`
and `lookupCodeHOLExact` succeeding, `LocalEnvRel` and `EnvSlotsAbove 0` hold for the callee! -/
theorem initParamEnv_localEnvRel (fw : Nat) (fp : BitVec 64) (mem : BitVec 64 → BitVec 8)
    (params : List (MlS × ShapeHOL)) (vals : List (ValueHOL 64))
    (hflat : ∀ p ∈ params, isFlatShape p.2 = true)
    (haw : paramsWords params ≤ 254)
    (hnd : (params.map Prod.fst).Nodup)
    (hlen : params.length = vals.length)
    (hsh : (params.zip vals).all (fun p => shapeEqHOL p.1.2 (shapeOfHOLExact p.2)) = true)
    (hwords : wordsStoredDown mem (fp + 16 + BitVec.ofNat 64 (8 * paramsWords params) - 8)
      (flattenWordsList vals)) :
    let calleeMap : MlS → Option (ValueHOL 64) :=
      List.foldl (fun (m : MlS → Option (ValueHOL 64)) (e : MlS × ValueHOL 64) =>
        fun c => if c = e.1 then some e.2 else m c) (fun _ => none)
        ((params.map Prod.fst).zip vals)
    ∀ (calleeLocals : HolFiniteMapExact MlS (ValueHOL 64)),
      calleeLocals.lookup = calleeMap →
      LocalEnvRel (initParamEnv params) fp fw (paramsWords params) calleeLocals mem ∧
      EnvSlotsAbove 0 (initParamEnv params) := by
  intro calleeMap calleeLocals hlook
  have hwords' : wordsStoredDown mem
      (fp + BitVec.ofInt 64 (16 + 8 * ((paramsWords params - 1 - 0 : Nat) : Int)))
      (flattenWordsList vals) := by
    by_cases hpw : paramsWords params = 0
    · intro i hi
      have hlen0 : (flattenWordsList vals).length = 0 := by
        rw [flattenWordsList_length_eq_paramsWords params vals hflat hlen hsh, hpw]
      omega
    · have haddr : fp + BitVec.ofInt 64 (16 + 8 * ((paramsWords params - 1 - 0 : Nat) : Int)) =
          fp + 16 + BitVec.ofNat 64 (8 * paramsWords params) - 8 := by
        have hpos : 1 ≤ paramsWords params := by omega
        have heq : 16 + 8 * ((paramsWords params - 1 - 0 : Nat) : Int) =
            ((8 + 8 * paramsWords params : Nat) : Int) := by omega
        rw [heq, BitVec.ofInt_natCast, BitVec.ofNat_add]
        have h16 : (16 : BitVec 64) = BitVec.ofNat 64 8 + 8 := by decide
        set b := BitVec.ofNat 64 (8 * paramsWords params)
        calc fp + (BitVec.ofNat 64 8 + b) = fp + BitVec.ofNat 64 8 + b := by rw [BitVec.add_assoc]
          _ = fp + BitVec.ofNat 64 8 + b + 8 - 8 := by rw [bv64_add_sub_cancel]
          _ = fp + (BitVec.ofNat 64 8 + 8) + b - 8 := by
                rw [BitVec.add_assoc (fp + BitVec.ofNat 64 8) b 8, BitVec.add_comm b 8,
                    ← BitVec.add_assoc, BitVec.add_assoc fp (BitVec.ofNat 64 8) 8]
          _ = fp + 16 + b - 8 := by rw [← h16]
      rwa [haddr]
  obtain ⟨h1, h2, h3, h4⟩ := initParamEnvAux_props (paramsWords params) fw haw fp mem params vals 0
    hflat hnd hlen hsh (by omega) hwords'
  refine ⟨⟨h1, h2, ?_⟩, h3⟩
  intro x slot hlu
  obtain ⟨v, hfind, hshv, hws⟩ := h4 x slot hlu
  refine ⟨v, ?_, hshv, hws⟩
  rw [hlook]
  dsimp only [calleeMap]
  have hndZip : (((params.map Prod.fst).zip vals).map Prod.fst).Nodup := by
    have : ((params.map Prod.fst).zip vals).map Prod.fst = params.map Prod.fst := by
      rw [List.map_fst_zip (by simp [hlen])]
    rw [this]; exact hnd
  rw [foldl_update_lookup_of_nodup _ hndZip _ x, hfind]

end InitECandidate.Solver.PanDirect
