import InitECandidate.Solver.PanDirect.GuestLayout

/-!
# Fast CBV helpers for `PanDirect/GuestCheck0..34` (`PanDirect/GuestCheckFast.lean`)

Rewrites `assignPcsPublic` and `fnCheck` to `assignPcsFast` and `fnCheckFast` using the
`CbvFast` equation lemmas (`cbv_stmtBytes`, `cbv_stmtStraightSteps`, `cbv_stmtMaxWhileTickSteps`)
so each guest verification shard produces a ~3–5× smaller proof term and uses drastically less
RAM during parallel compilation and comparator replay.
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.Basis.Pure.MlString Flapjack.Pancake.PanLang
open scoped InitE.NameComputation InitECandidate.Solver.PanDirect.HoldGuestLayout

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0

def assignPcsFast (L0 : ProgLayout) (pc : Nat) :
    List (MlS × List (MlS × ShapeHOL) × ProgHOL 64 × ShapeHOL) → List FnMeta
  | [] => []
  | (name, params, body, retSh) :: rest =>
      let fw := countFrameWords 0 body
      let bBytes := stmtBytesFast L0 (initParamEnv params) 0 body
      let fnTotal := prologueBytes fw + bBytes + epilogueBytes
      let m : FnMeta :=
        { name := name, entryPc := pc, params := params, returnShape := retSh,
          frameWords := fw, bodyBytes := bBytes, bodySteps := 0 }
      m :: assignPcsFast L0 (pc + fnTotal) rest

theorem assignPcsPublic_eq_fast (L0 : ProgLayout) (pc : Nat)
    (fns : List (MlS × List (MlS × ShapeHOL) × ProgHOL 64 × ShapeHOL)) :
    assignPcsPublic L0 pc fns = assignPcsFast L0 pc fns := by
  induction fns generalizing pc with
  | nil => rfl
  | cons f rest ih =>
    rcases f with ⟨name, params, body, retSh⟩
    simp only [assignPcsPublic, assignPcsFast, cbv_stmtBytes, ih]

def fnCheckFast (L : ProgLayout) (budget : MlS → Nat) (M : Nat) (fi : FunDeclHOL 64) : Bool :=
  let env := initParamEnv fi.params
  let fw := countFrameWords 0 fi.body
  let pw := paramsWords fi.params
  let rw := shapeWords fi.returnShape
  let bb := stmtBytesFast L env 0 fi.body
  (fi.params.all (fun p => isFlatShape p.2)) &&
  isFlatShape fi.returnShape &&
  stmtWf L env 0 false fi.body &&
  decide (fw ≤ 256) &&
  decide (pw ≤ 254) &&
  decide (rw ≤ 8) &&
  decide (bb ≤ 1000000) &&
  decide (10 + stmtStraightStepsFast L env 0 fi.body ≤ M) &&
  decide (stmtMaxWhileTickStepsFast L env 0 fi.body ≤ M) &&
  decide (2 + fw ≤ budget fi.name) &&
  stmtStackOk L budget env (budget fi.name - (2 + fw)) fi.body

theorem fnCheck_eq_fast (L : ProgLayout) (budget : MlS → Nat) (M : Nat) (fi : FunDeclHOL 64) :
    fnCheck L budget M fi = fnCheckFast L budget M fi := by
  simp only [fnCheck, fnCheckFast, cbv_stmtBytes, cbv_stmtStraightSteps, cbv_stmtMaxWhileTickSteps]

end InitECandidate.Solver.PanDirect
