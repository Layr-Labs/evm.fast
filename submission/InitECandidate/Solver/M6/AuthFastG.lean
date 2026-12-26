import InitECandidate.Solver.M6.GetAcctG

/-!
# G-aware costs for EIP-7702 authorization helpers (`M6/AuthFastG.lean`)

Uses `M6.CostChk` + `M6.GetAcctG` to prove sharp `CondCost` bounds under `G`:
- `get_pre_state_account`: `~64.95B` (vs `5.21T`, **80×** drop)
- `account_exists`: `~64.97B` (vs `5.21T`, **80×** drop)
- `validate_authorization_checks`: `~128.4B` (vs `5.57T`, **43×** drop)
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false
set_option linter.unusedVariables false
set_option linter.unusedSectionVars false

namespace InitECandidate.Solver.M6.AuthFastG
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.M6 InitECandidate.Solver.M6.GetAcctG

variable {σ : Type}

def vacSig : Sig := ⟨[.any, .buf 20], [], [], true⟩

theorem vacCaps_ok : capsOK guestC vacSig ecoCaps = true := by decide_cbv

private def authU : List (MlS × Nat) :=
  [(nm "acct_empty", 4),
   (nm "is_valid_delegation", 0)]

private theorem authU_all :
    authU.all (fun p => InitECandidate.Solver.Walk.hFind23 p.1 == some p.2) = true := by
  decide_cbv

private theorem authU_sound {f : MlS} {B : Nat} (h : (f, B) ∈ authU) : CalleeCost σ guestCtx f B :=
  InitECandidate.Solver.Walk.hFind23_cost (beq_iff_eq.mp (List.all_eq_true.mp authU_all _ h))

private def authTbl : CPriceTbl :=
  ⟨authU, [],
   [(nm "get_pre_state_account_optional", gaSig, gaCaps, bGpsaoG),
    (nm "get_account_optional", gaSig, gaCaps, bGaoG),
    (nm "get_account", gaSig, gaCaps, bGaG),
    (nm "get_code", gcSig, gcCaps, bGcG)]⟩

private theorem authTbl_sound : CPriceTblSound σ authTbl where
  hu _ _ h := authU_sound h
  hw _ _ h := by simp [authTbl] at h
  hc f sg cs B h := by
    simp only [authTbl, List.mem_cons, List.not_mem_nil, or_false] at h
    rcases h with heq | heq | heq | heq
    · cases heq; exact gpsao_cost_G
    · cases heq; exact gao_acct_cost_G
    · cases heq; exact get_account_cost_G
    · cases heq; exact get_code_cost_G

private def envOf (sg : Sig) (caps : List Cap) : CEnv :=
  ⟨upg guestC caps, miniTab, sg, caps⟩

local macro "chk_cost" : tactic =>
  `(tactic| (
    conv => lhs; arg 4; cbv
    conv => lhs; arg 3; cbv
    decide +kernel))

-- 1. `get_pre_state_account` (index 373)
def bGpsaG : Nat := 1 + bGpsaoG + (max (1 + 4 + 0) 0 + 0)

theorem get_pre_state_account_cost_G :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "get_pre_state_account")
      gaSig (fun _ s Γ => ReqOK gaCaps s Γ) bGpsaG :=
  condCost_of_costChk
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 373) (by have := guestAst_len_gt; omega)) ⟨_, rfl⟩)
    miniTab_sound gaCaps_ok rfl authTbl_sound (by chk_cost)

-- 2. `account_exists` (index 381)
def bAeG : Nat := 1 + bGaoG + 0

theorem account_exists_cost_G :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "account_exists")
      gaSig (fun _ s Γ => ReqOK gaCaps s Γ) bAeG :=
  condCost_of_costChk
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 381) (by have := guestAst_len_gt; omega)) ⟨_, rfl⟩)
    miniTab_sound gaCaps_ok rfl authTbl_sound (by chk_cost)

-- 3. `validate_authorization_checks` (index 574)
def bVacG : Nat := 1 + bGaG + (1 + bGcG + (max (1 + 0 + max 0 0) 0 + (max 0 0 + 0)))

theorem validate_authorization_checks_cost_G :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "validate_authorization_checks")
      vacSig (fun _ s Γ => ReqOK ecoCaps s Γ) bVacG :=
  condCost_of_costChk
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 574) (by have := guestAst_len_gt; omega)) ⟨_, rfl⟩)
    miniTab_sound vacCaps_ok rfl authTbl_sound (by chk_cost)

end InitECandidate.Solver.M6.AuthFastG
