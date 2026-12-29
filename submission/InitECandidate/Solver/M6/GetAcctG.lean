import InitECandidate.Solver.Tight2.WsGetCodeFast
import InitECandidate.Solver.M6.CostChk
import InitECandidate.Solver.Walk.HFind23
import InitECandidate.Solver.Improvements.CompactCostReplay

/-!
# G-aware account, code, and warming costs (`M6/GetAcctG.lean`)

Uses `M6.CostChk` (`chk`-guided cost checker with `Htab.FastG` + `Band3.WsShortFastG`) to prove
sharp `CondCost` bounds under `G`:
- `record_pre_state_read`: `23.59M` (vs `180.39B`, **7,645×** drop)
- `get_pre_state_account_optional`: `64.95B` (vs `5.21T`, **80×** drop)
- `get_account_optional` / `get_account`: `64.97B` (vs `5.21T`, **80×** drop)
- `ws_account_has_storage` / `account_has_storage`: `74.59B` (vs `5.22T`, **70×** drop)
- `account_deployable`: `149.2B` (vs `10.4T`, **70×** drop)
- `is_account_alive`: `74.63B` (vs `5.22T`, **70×** drop)
- `get_code`: `63.38B` (vs `240B`, **3.8×** drop)
- `ext_code_of`: `128.4B` (vs `5.27T`, **41×** drop)
- `warm_address` / `warm_after_charge`: `23.59M` (vs `180.39B`, **7,645×** drop)
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false
set_option linter.unusedVariables false
set_option linter.unusedSectionVars false

namespace InitECandidate.Solver.M6.GetAcctG
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.M6
open InitECandidate.Solver.Band3.WsShortFastG

variable {σ : Type}

/-! ## Shared signatures and capabilities matching `ShardsJL.tab26` -/

def gaSig : Sig := ⟨[(.buf 20)], [], [], true⟩
def gaCaps : List Cap :=
  [⟨nm "*", 10, [], true⟩, ⟨nm "*", 14, [], true⟩, ⟨nm "*", 11, [], true⟩, ⟨nm "*", 12, [], true⟩,
   ⟨nm "*", 42, [], true⟩, ⟨nm "*", 43, [], true⟩, ⟨nm "*", 44, [], true⟩, ⟨nm "*", 45, [], true⟩,
   ⟨nm "*", 55, [], true⟩, ⟨nm "*", 65, [], true⟩, ⟨nm "*", 66, [], true⟩, ⟨nm "*", 67, [], true⟩,
   ⟨nm "*", 68, [], true⟩, ⟨nm "*", 69, [], true⟩, ⟨nm "*", 70, [], true⟩, ⟨nm "*", 71, [], true⟩]

def any1Sig : Sig := ⟨[.any], [], [], false⟩
def gcSig : Sig := ⟨[.any, .any], [], [], true⟩
def gcCaps : List Cap := ⟨nm "sk_buf", 24, [], false⟩ :: gaCaps
def ecoCaps : List Cap := gaCaps ++ [⟨nm "sk_buf", 24, [], false⟩]
def wamSig : Sig := ⟨[(.buf 20), .any], [], [], true⟩

theorem gaCaps_ok : capsOK guestC gaSig gaCaps = true := by decide_cbv
theorem any1Caps_ok : capsOK guestC any1Sig [] = true := by decide_cbv
theorem gcCaps_ok : capsOK guestC gcSig gcCaps = true := by decide_cbv
theorem ecoCaps_ok : capsOK guestC gaSig ecoCaps = true := by decide_cbv
theorem wamCaps_ok : capsOK guestC wamSig gaCaps = true := by decide_cbv

theorem guestAst_len_gt : 600 < Guest.Software.guestAst.length := by decide

/-- Compact 25-entry subset of `ShardsJL.tab26` for all callees in `GetAcctG` / `GetAcctG2`. -/
def miniExtra : CTab :=
  [(nm "ws_account_has_storage", ⟨[.any], [], [], false⟩, []),
   (nm "ws_storage_root_of", ⟨[.any], [], [], false⟩, []),
   (nm "ws_get_account_optional", ⟨[.any], [], [], false⟩, []),
   (nm "record_pre_state_read", gaSig, gaCaps),
   (nm "access_gas_cost", ⟨[.any], [], [], false⟩, []),
   (nm "is_warm_address", ⟨[.any], [], [], false⟩, []),
   (nm "htab_has", ⟨[.any, .any], [], [], false⟩, []),
   (nm "htab_get", ⟨[.any, .any], [], [], false⟩, []),
   (nm "memeq", ⟨[.any, .any, .any], [], [], false⟩, []),
   (nm "acct_is_empty", ⟨[.any], [], [], false⟩, []),
   (nm "account_deployable", gaSig, gaCaps),
   (nm "get_account", gaSig, gaCaps),
   (nm "get_account_optional", gaSig, gaCaps),
   (nm "get_pre_state_account_optional", gaSig, gaCaps),
   (nm "acct_empty", ⟨[], [], [], false⟩, []),
   (nm "account_has_storage", gaSig, gaCaps),
   (nm "is_valid_delegation", ⟨[.any, .any], [], [], false⟩, []),
   (nm "get_pre_tx_account", gaSig, gaCaps),
   (nm "ext_code_of", gaSig, ecoCaps),
   (nm "get_code", gcSig, gcCaps),
   (nm "ws_get_code", ⟨[.any], [], [], false⟩, []),
   (nm "sk_make", ⟨[.any, .any], [(.fits (.ptr 24))], [], false⟩, [⟨nm "sk_buf", 24, [], false⟩]),
   (nm "warm_address", gaSig, gaCaps),
   (nm "is_account_alive", gaSig, gaCaps),
   (nm "calculate_delegation_cost", gaSig, ecoCaps),
   (nm "warm_after_charge", wamSig, gaCaps)]

private theorem miniExtra_sub :
    miniExtra.all (fun e => ShardsJL.tab26.any (fun e' => decide (e = e'))) = true := by
  decide +kernel

private theorem miniExtra_sound : CTabSound σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) miniExtra := by
  intro f sg cs hmem
  have h1 := List.all_eq_true.mp miniExtra_sub (f, sg, cs) hmem
  obtain ⟨e', he', heq⟩ := List.any_eq_true.mp h1
  have h2 : (f, sg, cs) = e' := of_decide_eq_true heq
  exact Frames.tab26_guestR f sg cs (h2 ▸ he')

def miniTab : CTab := miniExtra ++ HtabEntries.delTab ++ Shards.baseWTab

theorem miniTab_sound : CTabSound σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) miniTab :=
  ctabSound_append
    (ctabSound_append miniExtra_sound
      (HtabEntries.delTab_sound Rec.foldOK_guestR Hooks.htabHooks_guestR))
    (Shards.baseWTab_sound Rec.foldOK_guestR Hooks.guestHooksR_guest Hooks.htabHooks_guestR
      WaveHelpers.domLow_guestCtx)

/-- Base unconditional + `WsGPre` table. -/
private def baseU : List (MlS × Nat) :=
  [(nm "memeq", 9663676429),
   (nm "acct_empty", 4),
   (nm "acct_is_empty", 9663676431)]

private theorem baseU_all :
    baseU.all (fun p => InitECandidate.Solver.Walk.hFind23 p.1 == some p.2) = true := by
  decide_cbv

private theorem baseU_sound {f : MlS} {B : Nat} (h : (f, B) ∈ baseU) : CalleeCost σ guestCtx f B :=
  InitECandidate.Solver.Walk.hFind23_cost (beq_iff_eq.mp (List.all_eq_true.mp baseU_all _ h))

private def tblU0 : List (MlS × Nat) := (nm "sk_make", Htab.bSkMakeFast) :: baseU

private theorem tblU0_sound {f : MlS} {B : Nat} (h : (f, B) ∈ tblU0) : CalleeCost σ guestCtx f B := by
  rcases List.mem_cons.mp h with heq | hm
  · cases heq; exact Htab.sk_make_cost_fast
  · exact baseU_sound hm

private def tblW0 : List (MlS × Nat) :=
  [(nm "ws_get_account_optional", gaoPFastG),
   (nm "ws_storage_root_of", rootPFastG),
   (nm "ws_get_code", Tight2.WsGetCodeFast.bWsGetCodeFast)]

private theorem tblW0_sound {f : MlS} {B : Nat} (h : (f, B) ∈ tblW0) :
    Inv.CalleeCostP σ guestCtx f WsGPre B := by
  simp only [tblW0, List.mem_cons, List.not_mem_nil, or_false] at h
  rcases h with heq | heq | heq
  · cases heq; exact gao_cost_G
  · cases heq; exact root_cost_G
  · cases heq; exact Tight2.WsGetCodeFast.ws_get_code_cost_G

private def tbl0 : CPriceTbl := ⟨tblU0, tblW0, []⟩

private theorem tbl0_sound : CPriceTblSound σ tbl0 where
  hu _ _ h := tblU0_sound h
  hw _ _ h := tblW0_sound h
  hc _ _ _ _ h := by simp [tbl0] at h

private theorem addC_sound {T : CPriceTbl} (hT : CPriceTblSound σ T)
    {f : MlS} {sg : Sig} {cs : List Cap} {B : Nat}
    (hc : CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) f sg (fun _ s Γ => ReqOK cs s Γ) B) :
    CPriceTblSound σ ⟨T.u, T.w, (f, sg, cs, B) :: T.c⟩ where
  hu := hT.hu
  hw := hT.hw
  hc f' sg' cs' B' h := by
    rcases List.mem_cons.mp h with heq | hm
    · cases heq; exact hc
    · exact hT.hc f' sg' cs' B' hm

private def envOf (sg : Sig) (caps : List Cap) : CEnv :=
  ⟨upg guestC caps, miniTab, sg, caps⟩

private def chkPrice (T : CPriceTbl) (p : ShardPair) (sg : Sig) (caps : List Cap) : Nat :=
  (costChk (envOf sg caps) T (initEnv p.2.1 sg.params 0 ⟨[], []⟩) p.2.2).getD 0

/-! ## Step-by-step G-aware `CondCost` bounds -/

local macro "chk_cost" : tactic =>
  `(tactic| (
    conv => lhs; arg 4; cbv
    conv => lhs; arg 3; cbv
    decide +kernel))

-- 1. `record_pre_state_read`
def pRpsr : ShardPair := declPair Guest.Software.guestFn_record_pre_state_read
def bRpsrG : Nat := 1 + Htab.bSetFast + 0

theorem rpsr_cost_G :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "record_pre_state_read")
      gaSig (fun _ s Γ => ReqOK gaCaps s Γ) bRpsrG :=
  condCost_of_costChk
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 364) (by have := guestAst_len_gt; omega)) ⟨_, rfl⟩)
    miniTab_sound gaCaps_ok rfl tbl0_sound (by chk_cost)

-- 2. `ws_account_has_storage`
def pWahs : ShardPair := declPair Guest.Software.guestFn_ws_account_has_storage
def bWahsG : Nat := 1 + rootPFastG + (1 + 9663676429 + 0)

theorem wahs_cost_G :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "ws_account_has_storage")
      any1Sig (fun _ s Γ => ReqOK [] s Γ) bWahsG :=
  condCost_of_costChk
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 371) (by have := guestAst_len_gt; omega)) ⟨_, rfl⟩)
    miniTab_sound any1Caps_ok rfl tbl0_sound (by chk_cost)

-- 3. `get_pre_state_account_optional`
private def tbl1 : CPriceTbl :=
  ⟨tblU0, tblW0,
   [(nm "record_pre_state_read", gaSig, gaCaps, bRpsrG),
    (nm "ws_account_has_storage", any1Sig, [], bWahsG)]⟩

private theorem tbl1_sound : CPriceTblSound σ tbl1 :=
  addC_sound (addC_sound tbl0_sound wahs_cost_G) rpsr_cost_G

def pGpsao : ShardPair := declPair Guest.Software.guestFn_get_pre_state_account_optional
def bGpsaoG : Nat := (1 + Htab.bSetFast + 0) + (1 + Htab.bGetFast + (0 + ((1 + bRpsrG + 0) + (1 + gaoPFastG + 0))))

theorem gpsao_cost_G :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "get_pre_state_account_optional")
      gaSig (fun _ s Γ => ReqOK gaCaps s Γ) bGpsaoG :=
  condCost_of_costChk
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 372) (by have := guestAst_len_gt; omega)) ⟨_, rfl⟩)
    miniTab_sound gaCaps_ok rfl tbl1_sound (by chk_cost)

-- 4. `get_account_optional`
private def tbl2 : CPriceTbl :=
  ⟨tbl1.u, tbl1.w, (nm "get_pre_state_account_optional", gaSig, gaCaps, bGpsaoG) :: tbl1.c⟩
private theorem tbl2_sound : CPriceTblSound σ tbl2 := addC_sound tbl1_sound gpsao_cost_G

def pGao : ShardPair := declPair Guest.Software.guestFn_get_account_optional
def bGaoG : Nat := (1 + Htab.bSetFast + 0) + (1 + Htab.bGetFast + (0 + (1 + bGpsaoG + 0)))

theorem gao_acct_cost_G :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "get_account_optional")
      gaSig (fun _ s Γ => ReqOK gaCaps s Γ) bGaoG :=
  condCost_of_costChk
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 374) (by have := guestAst_len_gt; omega)) ⟨_, rfl⟩)
    miniTab_sound gaCaps_ok rfl tbl2_sound (by chk_cost)

-- 5. `get_account`
private def tbl3 : CPriceTbl :=
  ⟨tbl2.u, tbl2.w, (nm "get_account_optional", gaSig, gaCaps, bGaoG) :: tbl2.c⟩
private theorem tbl3_sound : CPriceTblSound σ tbl3 := addC_sound tbl2_sound gao_acct_cost_G

def pGa : ShardPair := declPair Guest.Software.guestFn_get_account
def bGaG : Nat := 1 + bGaoG + (max (1 + 4 + 0) 0 + 0)

theorem get_account_cost_G :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "get_account")
      gaSig (fun _ s Γ => ReqOK gaCaps s Γ) bGaG :=
  condCost_of_costChk
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 375) (by have := guestAst_len_gt; omega)) ⟨_, rfl⟩)
    miniTab_sound gaCaps_ok rfl tbl3_sound (by chk_cost)

-- 6. `account_has_storage`
def pAhs : ShardPair := declPair Guest.Software.guestFn_account_has_storage
def bAhsG : Nat :=
  1 + Htab.bGetFast + (0 + ((1 + Htab.bGetFast + 0) + (0 + ((1 + bRpsrG + 0) + (1 + bWahsG + 0)))))

theorem account_has_storage_cost_G :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "account_has_storage")
      gaSig (fun _ s Γ => ReqOK gaCaps s Γ) bAhsG :=
  condCost_of_costChk
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 382) (by have := guestAst_len_gt; omega)) ⟨_, rfl⟩)
    miniTab_sound gaCaps_ok rfl tbl3_sound (by chk_cost)

-- 7. `is_account_alive`
def pIaa : ShardPair := declPair Guest.Software.guestFn_is_account_alive
def bIaaG : Nat := 1 + bGaoG + (0 + (1 + 9663676431 + 0))

theorem is_account_alive_cost_G :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "is_account_alive")
      gaSig (fun _ s Γ => ReqOK gaCaps s Γ) bIaaG :=
  condCost_of_costChk
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 386) (by have := guestAst_len_gt; omega)) ⟨_, rfl⟩)
    miniTab_sound gaCaps_ok rfl tbl3_sound (by chk_cost)

-- 8. `get_code`
def pGc : ShardPair := declPair Guest.Software.guestFn_get_code
def bGcG : Nat :=
  1 + 9663676429 + (0 + (1 + Htab.bGetFast + (0 + ((1 + Htab.bGetFast + 0) +
    (0 + (1 + Htab.bSkMakeFast + ((1 + Htab.bSetFast + 0) + (1 + Tight2.WsGetCodeFast.bWsGetCodeFast + 0))))))))

theorem get_code_cost_G :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "get_code")
      gcSig (fun _ s Γ => ReqOK gcCaps s Γ) bGcG :=
  condCost_of_costChk
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 376) (by have := guestAst_len_gt; omega)) ⟨_, rfl⟩)
    miniTab_sound gcCaps_ok rfl tbl3_sound (by chk_cost)

-- 9. `account_deployable` and `ext_code_of`
private def tbl4 : CPriceTbl :=
  ⟨tbl3.u, tbl3.w,
   (nm "get_account", gaSig, gaCaps, bGaG) ::
   (nm "account_has_storage", gaSig, gaCaps, bAhsG) ::
   (nm "get_code", gcSig, gcCaps, bGcG) :: tbl3.c⟩

private theorem tbl4_sound : CPriceTblSound σ tbl4 :=
  addC_sound (addC_sound (addC_sound tbl3_sound get_code_cost_G) account_has_storage_cost_G) get_account_cost_G

def pAd : ShardPair := declPair Guest.Software.guestFn_account_deployable
def bAdG : Nat := 1 + bGaG + (0 + (1 + 9663676429 + (0 + (1 + bAhsG + 0))))

theorem account_deployable_cost_G :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "account_deployable")
      gaSig (fun _ s Γ => ReqOK gaCaps s Γ) bAdG :=
  condCost_of_costChk
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 383) (by have := guestAst_len_gt; omega)) ⟨_, rfl⟩)
    miniTab_sound gaCaps_ok rfl tbl4_sound (by chk_cost)

def pEco : ShardPair := declPair Guest.Software.guestFn_ext_code_of
def bEcoG : Nat := 1 + bGaG + (1 + bGcG + 0)

theorem ext_code_of_cost_G :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "ext_code_of")
      gaSig (fun _ s Γ => ReqOK ecoCaps s Γ) bEcoG :=
  condCost_of_costChk
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 543) (by have := guestAst_len_gt; omega)) ⟨_, rfl⟩)
    miniTab_sound ecoCaps_ok rfl tbl4_sound (by chk_cost)

-- 10. `warm_address` and `warm_after_charge`
def pWa : ShardPair := declPair Guest.Software.guestFn_warm_address
def bWaG : Nat := (1 + Htab.bSetFast + 0) + 0

theorem warm_address_cost_G :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "warm_address")
      gaSig (fun _ s Γ => ReqOK gaCaps s Γ) bWaG :=
  condCost_of_costChk
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 472) (by have := guestAst_len_gt; omega)) ⟨_, rfl⟩)
    miniTab_sound gaCaps_ok rfl tbl4_sound (by chk_cost)

private def tbl5 : CPriceTbl :=
  ⟨tbl4.u, tbl4.w, (nm "warm_address", gaSig, gaCaps, bWaG) :: tbl4.c⟩
private theorem tbl5_sound : CPriceTblSound σ tbl5 := addC_sound tbl4_sound warm_address_cost_G

def pWam : ShardPair := declPair Guest.Software.guestFn_warm_after_charge
def bWamG : Nat := max (1 + bWaG + 0) 0 + 0

theorem warm_after_charge_cost_G :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "warm_after_charge")
      wamSig (fun _ s Γ => ReqOK gaCaps s Γ) bWamG :=
  condCost_of_costChk
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 474) (by have := guestAst_len_gt; omega)) ⟨_, rfl⟩)
    miniTab_sound wamCaps_ok rfl tbl5_sound (by chk_cost)

end InitECandidate.Solver.M6.GetAcctG
