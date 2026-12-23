import InitECandidate.Solver.PanDirect.GuestLayout

/-!
# Guest Verification Shard 4 (`PanDirect/GuestCheck4.lean`)
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.Basis.Pure.MlString Flapjack.Pancake.PanLang
open scoped InitE.NameComputation InitECandidate.Solver.PanDirect.HoldGuestLayout

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

theorem guestShard4_kind :
    (guestShardAst4.map declToHOL).all declKindOk = true := by
  decide_cbv

theorem guestShard4_dummyMetas :
    extractDummyMetas (guestShardAst4.map declToHOL) = guestDummyMetas4 := by
  conv => lhs; cbv
  rfl

private def assignPcsFast (L0 : ProgLayout) (pc : Nat) :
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

private theorem assignPcsPublic_eq_fast (L0 : ProgLayout) (pc : Nat)
    (fns : List (MlS × List (MlS × ShapeHOL) × ProgHOL 64 × ShapeHOL)) :
    assignPcsPublic L0 pc fns = assignPcsFast L0 pc fns := by
  induction fns generalizing pc with
  | nil => rfl
  | cons f rest ih =>
    rcases f with ⟨name, params, body, retSh⟩
    simp only [assignPcsPublic, assignPcsFast, cbv_stmtBytes, ih]

private def fnCheckFast (L : ProgLayout) (budget : MlS → Nat) (M : Nat) (fi : FunDeclHOL 64) : Bool :=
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

private theorem fnCheck_eq_fast (L : ProgLayout) (budget : MlS → Nat) (M : Nat) (fi : FunDeclHOL 64) :
    fnCheck L budget M fi = fnCheckFast L budget M fi := by
  simp only [fnCheck, fnCheckFast, cbv_stmtBytes, cbv_stmtStraightSteps, cbv_stmtMaxWhileTickSteps]

theorem guestShard4_assignPcs :
    assignPcsPublic guestLayoutL0 2147551692 (extractFunctions (guestShardAst4.map declToHOL)) = guestFinalMetas4 := by
  rw [assignPcsPublic_eq_fast]
  conv => lhs; arg 3; cbv
  rfl

theorem guestShard4_fnCheck :
    (guestShardAst4.map declToHOL).all
      (fun d => match d with | .function fi => fnCheck guestLayout guestBudget guestM fi | _ => true) = true := by
  simp only [fnCheck_eq_fast]
  conv => lhs; arg 1; cbv
  rfl

end InitECandidate.Solver.PanDirect
