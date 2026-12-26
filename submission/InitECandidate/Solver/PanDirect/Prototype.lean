import InitECandidate.Solver.PanDirect.Soundness

/-!
# End-to-End Prototype Test (`PanDirect/Prototype.lean`)

Exercises the full direct-ROM pipeline (`programCheck` via `decide_cbv` → `mkSubmission` →
`matchingExecution_of_programCheck`) on a 3-function Pancake program with a global,
an exception (`raise` + handler), a `while` loop, `ite`, `dec`, `decCall`, and `return`.
Verifies `#print axioms` contains ONLY `[propext, Classical.choice, Quot.sound]`.
-/

namespace InitECandidate.Solver.PanDirect.Prototype

open InitE Flapjack Flapjack.PanSemStateFiniteExact Flapjack.Basis.Pure.MlString
open Flapjack.Pancake.PanLang Flapjack.Compiler.Encoders.Asm

set_option autoImplicit false

@[cbv_eval] private theorem cbv_instBytes (i : HolAsm 64) : instBytes i = 4 * instSteps i :=
  instBytes_eq_four_mul i

@[cbv_eval] private theorem cbv_progBytesLen (p : List (HolAsm 64)) : progBytesLen p = 4 * progStepsLen p :=
  progBytesLen_eq_four_mul_steps p

private def sMain : MlS := .implode [0x6d#8, 0x61#8, 0x69#8, 0x6e#8]
private def sAddLoop : MlS := .implode [0x61#8, 0x64#8, 0x64#8, 0x5f#8, 0x6c#8, 0x6f#8, 0x6f#8, 0x70#8]
private def sHandler : MlS := .implode [0x68#8, 0x61#8, 0x6e#8, 0x64#8, 0x6c#8, 0x65#8, 0x72#8]
private def sGAcc : MlS := .implode [0x67#8]
private def sExnNeg : MlS := .implode [0x65#8]
private def sN : MlS := .implode [0x6e#8]
private def sI : MlS := .implode [0x69#8]
private def sRes : MlS := .implode [0x72#8]
private def sErr : MlS := .implode [0x78#8]
private def sA : MlS := .implode [0x61#8]
private def sB : MlS := .implode [0x62#8]

@[cbv_eval] private theorem cbv_ofString_main : ofString "main" = sMain := by decide

/-- Helper function `add_loop(n)`: computes `1 + 2 + ... + n` with a `while` loop,
storing intermediate total in global `g_acc`. Raises `exn_neg` if `n == 99`. -/
def fnAddLoop : FunDeclHOL 64 :=
  { name := sAddLoop
    inline := false
    exported := false
    params := [(sN, .one)]
    returnShape := .one
    body :=
      .ite (.cmp .equal (.var .local sN) (.const 99))
        (.raise sExnNeg (.const 7))
        (.dec sI .one (.const 0)
          (.seq
            (.assign .global sGAcc (.const 0))
            (.seq
              (.while (.cmp .lower (.var .local sI) (.var .local sN))
                (.seq
                  (.assign .local sI
                    (.op .add [.var .local sI, .const 1]))
                  (.assign .global sGAcc
                    (.op .add [.var .global sGAcc, .var .local sI]))))
              (.return (.var .global sGAcc))))) }

/-- Helper function `call_with_handler()`: calls `add_loop(99)`, catches `exn_neg`, returns `42`. -/
def fnHandler : FunDeclHOL 64 :=
  { name := sHandler
    inline := false
    exported := false
    params := []
    returnShape := .one
    body :=
      .dec sRes .one (.const 0)
        (.dec sErr .one (.const 0)
          (.seq
            (.call (some (some (.local, sRes),
                some (sExnNeg, sErr,
                  .assign .local sRes (.op .add [.var .local sErr, .const 35]))))
              sAddLoop [.const 99])
            (.return (.var .local sRes)))) }

/-- Entry point `main()`: calls `add_loop(5)` via `decCall` and `call_with_handler()`, returns sum. -/
def fnMain : FunDeclHOL 64 :=
  { name := sMain
    inline := false
    exported := false
    params := []
    returnShape := .one
    body :=
      .decCall sA .one sAddLoop [.const 5]
        (.decCall sB .one sHandler []
          (.return (.op .add [.var .local sA, .var .local sB]))) }

def protoDecls : List (DeclHOL 64) :=
  [ .decl .one sGAcc (.const 0),
    .exnDecl sExnNeg .one,
    .function fnAddLoop,
    .function fnHandler,
    .function fnMain ]

def protoBudget (nm : MlS) : Nat :=
  if nm == sAddLoop then 16
  else if nm == sHandler then 32
  else if nm == sMain then 64
  else 0

def protoM : Nat := 120

set_option maxHeartbeats 4000000 in
set_option maxRecDepth 100000 in
set_option cbv.maxSteps 4000000000 in
set_option cbv.warning false in
theorem proto_check : programCheck protoDecls protoBudget protoM = true := by
  decide_cbv

theorem proto_admitted : (mkSubmission protoDecls (.finite (bootSteps + protoM * 20))).Admitted :=
  programCheck_admitted protoDecls protoBudget protoM _ proto_check

theorem proto_matchingExecution (input : Guest.InputBlob) (outcome : HolOutcome)
    (events : List HolIoEvent)
    (hsrc : semanticsDecls (sourceInitialState input) (ofString "main") protoDecls =
      .terminate outcome events)
    (hcov : coveredOutcome outcome)
    (hbound : ∀ s0,
      @evaluateDeclsHOLFinite 64 Guest.HostMemory _ (sourceInitialState input)
        (fun a => Classical.propDecidable ((sourceInitialState input).memaddrs a)) protoDecls = some s0 →
      ∀ k, (match (evaluateHOLFiniteState { s0 with clock := k } (.call none (ofString "main") [])).1 with
        | some (.returned _) | some (.finalFfi _) => True | _ => False) →
        k ≤ (evaluateHOLFiniteState { s0 with clock := k } (.call none (ofString "main") [])).2.clock + 20) :
    (NatE.finite (bootSteps + protoM * 20)).Within
      (matchingExecutionAt (mkSubmission protoDecls (.finite (bootSteps + protoM * 20))) input outcome events) :=
  matchingExecution_of_programCheck protoDecls protoBudget protoM 20 proto_check input outcome events hsrc hcov hbound

end InitECandidate.Solver.PanDirect.Prototype

#print axioms InitECandidate.Solver.PanDirect.Prototype.proto_check
#print axioms InitECandidate.Solver.PanDirect.Prototype.proto_admitted
#print axioms InitECandidate.Solver.PanDirect.Prototype.proto_matchingExecution
