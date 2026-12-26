import InitECandidate.Solver.PanDirect.GuestCheck
import InitECandidate.Solver.PanDirect.GuestKProof

/-!
# End-to-End Direct-ROM Certificate for `Guest.Software.guestAst` (`PanDirect/GuestInstance.lean`)

Connects:
1. `guest_programCheck : programCheck guestDecls guestBudget guestM = true` (all 813 guest
   functions compiled and verified by `PanDirect`, with `M = 7058`, `bootSteps = 60`), and
2. `MemSafe.Init.main_costP MemSafe.Init.verify_costP_closed` (the Milestone 6A source-level
   clock bound `bMain = 326,101,517,274,168,452,215,988` on `main`, giving
   `guestK = 2,301,624,508,921,080,935,740,443,364`),
via `certificate_of_direct_rom`, bypassing Flapjack's 6-stage backend and `InitECandidate.Proofs`.
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.PanSemStateFiniteExact Flapjack.Pancake.PanLang
open Flapjack.Basis.Pure.MlString
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec InitECandidate.Solver.MemSafe.Init

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0

/-- Source clock bound of `main` (reusing `MemSafe.Init.main_costP` + `verify_costP_closed`).
Defined as a syntax macro (not a kernel constant) so the kernel never runs `isDefEq` / `reduce_nat`
comparing a closed `Nat` constant against its expansion containing `cBbl`. -/
local macro "guestBMainExpr" : term =>
  `(1 + bPre (1 + ((1 + MemSafe.Att.bRunAttempt MemSafe.Sp.bSi (MemSafe.Sp.bPh MemSafe.Plug.bBmiL)
    (MemSafe.Eb.bExecBlock MemSafe.Puc.bPucLit MemSafe.PtC.bPtLit MemSafe.Wg.bWd
      (MemSafe.Wg.bGpr (MemSafe.Wg.bCsr MemSafe.Puc.bPucLit)) MemSafe.Plug.bCsrL MemSafe.Plug.bBmiL) +
    (0 + 0) + 0) + 6) + (0 + 0) + 0) + 0)

/-- The direct-ROM submission for `Guest.Software.guestAst` at `guestK`. -/
def guestSubmission : InitE.Submission :=
  mkSubmission guestDecls (.finite guestK)

/-- End-to-end `InitE.Certificate` for `guestSubmission` at `.finite guestK`. -/
theorem guest_certificate : InitE.Certificate guestSubmission (.finite guestK) := by
  have hcert :=
    certificate_of_direct_rom guestBudget guestM guestBMainExpr guest_programCheck
      (fun input _hgas s0 hinit k hgood => by
        have hst : { InitE.sourceInitialState input with structs := [] } =
            InitE.sourceInitialState input := rfl
        have hinit' :
            @evaluateDeclsHOLFinite 64 Guest.HostMemory _
              { InitE.sourceInitialState input with structs := [] }
              (fun a => Classical.propDecidable ((InitE.sourceInitialState input).memaddrs a))
              (Guest.Software.guestAst.map declToHOL) = some s0 := hinit
        have hPk : PInit { s0 with clock := k } := pInit_of_decls input [] s0 hinit'
        have hcode : s0.code.lookup = guestCode := guestDecls_code_lookup input [] s0 hinit'
        have hdom := guestDecls_domains input [] s0 hinit'
        have hctx : InCtx { s0 with clock := k } guestCtx :=
          inCtx_guestCtx hcode hdom.1 hdom.2
        have hGood : Good (evaluateHOLFiniteState { s0 with clock := k }
            (.call none (ofString "main") [])).1 := by
          cases hr : (evaluateHOLFiniteState { s0 with clock := k }
              (.call none (ofString "main") [])).1 with
          | none => rw [hr] at hgood; cases hgood
          | some r =>
            rw [hr] at hgood
            cases r with
            | returned _ | finalFfi _ => simp [Good]
            | _ => cases hgood
        exact main_costP verify_costP_closed { s0 with clock := k } hctx hPk hGood)
  rw [guestK_eq] at hcert
  exact hcert

end InitECandidate.Solver.PanDirect
