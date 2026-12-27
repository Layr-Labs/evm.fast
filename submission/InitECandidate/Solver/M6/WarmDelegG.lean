import InitECandidate.Solver.M6.GetAcctG
import InitECandidate.Solver.MemSafe.Stor4.Body

/-!
# M6: G-aware costs for warm checks, delegation cost, and `set_storage` (`M6/WarmDelegG.lean`)

Extends `M6/GetAcctG.lean` with sharp `CondCost` bounds under `G`:
- `is_warm_address`: **`510`** ticks (vs `44.02B`, **86M× drop**)
- `access_gas_cost`: **`511`** ticks (vs `44.02B`, **86M× drop**)
- `is_warm_storage_key`: **`548`** ticks (vs `63.35B`, **115M× drop**)
- `warm_storage_key`: **`23.59M`** ticks (vs `199.7B`, **8,465× drop**)
- `calculate_delegation_cost`: **`138.1B`** ticks (vs `5.61T`, **41× drop**)
- `set_storage`: **`577.1B`** ticks (vs `5.72T`, **10× drop**)
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false
set_option linter.unusedVariables false
set_option linter.unusedSectionVars false

namespace InitECandidate.Solver.M6.WarmDelegG
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.M6
open InitECandidate.Solver.M6.GetAcctG

variable {σ : Type}

/-! ## 1. Base table for `M6.CostChk` -/

private def baseU2 : List (MlS × Nat) :=
  [(nm "is_valid_delegation", 0),
   (nm "alloc", 2),
   (nm "memcpy", 9663676429),
   (nm "htab_get", 44023414832),
   (nm "htab_new", 12),
   (nm "jset", 234075717922)]

private theorem baseU2_all :
    baseU2.all (fun p => InitECandidate.Solver.Walk.hFind23 p.1 == some p.2) = true := by
  decide_cbv

private theorem baseU2_sound {f : MlS} {B : Nat} (h : (f, B) ∈ baseU2) : CalleeCost σ guestCtx f B :=
  InitECandidate.Solver.Walk.hFind23_cost (beq_iff_eq.mp (List.all_eq_true.mp baseU2_all _ h))

private def tblU2 : List (MlS × Nat) := (nm "sk_make", Htab.bSkMakeFast) :: baseU2

private theorem tblU2_sound {f : MlS} {B : Nat} (h : (f, B) ∈ tblU2) : CalleeCost σ guestCtx f B := by
  rcases List.mem_cons.mp h with heq | hm
  · cases heq; exact Htab.sk_make_cost_fast
  · exact baseU2_sound hm

private def tbl2_0 : CPriceTbl :=
  ⟨tblU2, [], [(nm "ext_code_of", gaSig, ecoCaps, bEcoG)]⟩

private theorem tbl2_0_sound : CPriceTblSound σ tbl2_0 where
  hu _ _ h := tblU2_sound h
  hw _ _ h := by simp [tbl2_0] at h
  hc f' sg' cs' B' h := by
    simp only [tbl2_0, List.mem_singleton] at h
    cases h
    exact ext_code_of_cost_G

private theorem addC2_sound {T : CPriceTbl} (hT : CPriceTblSound σ T)
    {f : MlS} {sg : Sig} {cs : List Cap} {B : Nat}
    (hc : CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) f sg (fun _ s Γ => ReqOK cs s Γ) B) :
    CPriceTblSound σ ⟨T.u, T.w, (f, sg, cs, B) :: T.c⟩ where
  hu := hT.hu
  hw := hT.hw
  hc f' sg' cs' B' h := by
    rcases List.mem_cons.mp h with heq | hm
    · cases heq; exact hc
    · exact hT.hc f' sg' cs' B' hm

local macro "chk_cost" : tactic =>
  `(tactic| (
    conv => lhs; arg 4; cbv
    conv => lhs; arg 3; cbv
    decide +kernel))

/-! ## 2. `is_warm_address` (`510`) and `access_gas_cost` (`511`) -/

def bIwaG : Nat := 1 + Htab.bGetFast + 0

theorem is_warm_address_cost_G :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "is_warm_address")
      any1Sig (fun _ s Γ => ReqOK [] s Γ) bIwaG :=
  condCost_of_costChk
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 471)
      (by have := guestAst_len_gt; omega)) ⟨_, rfl⟩)
    miniTab_sound any1Caps_ok rfl tbl2_0_sound (by chk_cost)

private def tbl2_1 : CPriceTbl :=
  ⟨tbl2_0.u, tbl2_0.w, (nm "is_warm_address", any1Sig, [], bIwaG) :: tbl2_0.c⟩
private theorem tbl2_1_sound : CPriceTblSound σ tbl2_1 := addC2_sound tbl2_0_sound is_warm_address_cost_G

def bAgcG : Nat := 1 + bIwaG + (max 0 0 + 0)

theorem access_gas_cost_G :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "access_gas_cost")
      any1Sig (fun _ s Γ => ReqOK [] s Γ) bAgcG :=
  condCost_of_costChk
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 473)
      (by have := guestAst_len_gt; omega)) ⟨_, rfl⟩)
    miniTab_sound any1Caps_ok rfl tbl2_1_sound (by chk_cost)

/-! ## 3. `is_warm_storage_key` (`548`) and `warm_storage_key` (`23.59M`) -/

def iwskSig : Sig := ⟨[.any, .any], [], [], false⟩
def skCaps : List Cap := [⟨nm "sk_buf", 24, [], false⟩]

theorem iwskCaps_ok : capsOK guestC iwskSig skCaps = true := by decide_cbv

def bIwskG : Nat := 1 + Htab.bSkMakeFast + (1 + Htab.bGetFast + 0)

theorem is_warm_storage_key_cost_G :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "is_warm_storage_key")
      iwskSig (fun _ s Γ => ReqOK skCaps s Γ) bIwskG :=
  condCost_of_costChk
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 525)
      (by have := guestAst_len_gt; omega)) ⟨_, rfl⟩)
    miniTab_sound iwskCaps_ok rfl tbl2_1_sound (by chk_cost)

def bWskG : Nat := 1 + Htab.bSkMakeFast + ((1 + Htab.bSetFast + 0) + 0)

theorem warm_storage_key_cost_G :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "warm_storage_key")
      gcSig (fun _ s Γ => ReqOK gcCaps s Γ) bWskG :=
  condCost_of_costChk
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 526)
      (by have := guestAst_len_gt; omega)) ⟨_, rfl⟩)
    miniTab_sound gcCaps_ok rfl tbl2_1_sound (by chk_cost)

/-! ## 4. `calculate_delegation_cost` (`138.1B` vs `5.61T`) -/

def bCdcG : Nat :=
  1 + bEcoG + (1 + 0 + (max 0 0 + (1 + 2 + ((1 + 9663676429 + 0) + (1 + bIwaG + (max 0 0 + 0))))))

theorem calculate_delegation_cost_G :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "calculate_delegation_cost")
      gaSig (fun _ s Γ => ReqOK ecoCaps s Γ) bCdcG :=
  condCost_of_costChk
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 573)
      (by have := guestAst_len_gt; omega)) ⟨_, rfl⟩)
    miniTab_sound ecoCaps_ok rfl tbl2_1_sound (by chk_cost)

/-! ## 5. `set_storage` (`577.1B` vs `5.72T`) -/

private def ssTailTbl : TblState := (baseU2, [], [])

private theorem ssTailTbl_sound : StateSound σ guestCtx ssTailTbl :=
  ⟨fun _ _ h => baseU2_sound (by
    have hmem : ∀ {l : List (MlS × Nat)} {a : MlS} {b : Nat}, l.lookup a = some b → (a, b) ∈ l := by
      intro l a b hl
      induction l with
      | nil => simp [List.lookup] at hl
      | cons hd tl ih =>
        simp only [List.lookup] at hl
        by_cases hk : a == hd.1
        · simp only [hk, Option.some.injEq] at hl
          have := eq_of_beq hk
          cases hd; subst this; subst hl; exact List.mem_cons_self
        · simp only [hk] at hl
          exact List.mem_cons_of_mem _ (ih hl)
    exact hmem h),
   fun _ h => by simp [ssTailTbl] at h,
   fun _ h => by simp [ssTailTbl] at h⟩

def bSsTail : Nat := 512174850695

private theorem ssTail_cost :
    Cost σ guestCtx (.seq Stor4.ssThrow Stor4.ssOuter) bSsTail :=
  CompactCostReplay.program_cost ssTailTbl_sound (by decide_cbv)

def bSetStorG : Nat := 1 + bGaoG + bSsTail

def ssCostSig : Sig := ⟨[.buf 20, .any, .any], [], [], true⟩

theorem set_storage_cost_G :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "set_storage")
      ssCostSig (fun _ s Γ => ReqOK gaCaps s Γ) bSetStorG := by
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  intro vs body callee rs hl s0 hs0 ⟨hloc, Γ, p, hG, hp, hargs, hreq⟩ hg
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, hlen, hbind⟩ := lookupCode_gen Stor4.code_ss hl
  unfold Stor4.ssBody bSetStorG
  refine Band.costP_decCall gao_acct_cost_G ?_ (funSpec_true _)
    (fun _ _ _ _ _ _ _ _ _ _ _ => Inv.costP_of_cost ssTail_cost) s0 hs0 rfl hg
  intro s _ hs vs' hvs' cal
  subst hs
  have hvs0 : 0 < vs.length := by simp [Stor4.ssParams] at hlen; omega
  have h0 := (hbind 0 (by simp [Stor4.ssParams]) hvs0).1
  have hv0 : ev s0 (lv (nm "addr")) = some vs[0] := by rw [ev_lv, hloc]; exact h0
  rw [evs_cons hv0 evs_nil] at hvs'; cases hvs'
  have harg0 := hargs.2 0 (.buf 20) vs[0] (by simp [ssCostSig]) (List.getElem?_eq_getElem hvs0)
  refine ⟨Γ, p, (Frames.G_locFree hH s0 _ _).mpr hG, (Frames.ptrsOf_congr rfl).trans hp, ?_, hreq⟩
  refine ⟨rfl, fun i pt w hpt hw => ?_⟩
  cases i with
  | zero =>
    simp only [gaSig, List.getElem?_cons_zero, Option.some.injEq] at hpt hw
    subst hpt; subst hw; exact harg0
  | succ _ => simp [gaSig] at hpt

/-! ## 6. `stor_lookup` (`44.02B` vs `88.05B`, pricing outer `htab_get` at `505`) -/

def slSig : Sig := ⟨[.fits (.ptr tHTt20), .any, .any], [], [], false⟩

theorem slCaps_ok : capsOK guestC slSig [] = true := by decide_cbv

def bStorLookupG : Nat := 1 + Htab.bGetFast + (0 + (1 + 44023414832 + 0))

theorem stor_lookup_cost_G :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "stor_lookup")
      slSig (fun _ s Γ => ReqOK [] s Γ) bStorLookupG :=
  condCost_of_costChk
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 377)
      (by have := guestAst_len_gt; omega)) ⟨_, rfl⟩)
    miniTab_sound slCaps_ok rfl tbl2_0_sound (by chk_cost)

def slBsSig : Sig := ⟨[.fits (.ptr tHTbt20), .any, .any], [], [], false⟩

theorem slBsCaps_ok : capsOK guestC slBsSig [] = true := by decide_cbv

theorem stor_lookup_bs_cost_G :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "stor_lookup")
      slBsSig (fun _ s Γ => ReqOK [] s Γ) bStorLookupG :=
  condCost_of_costChk
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 377)
      (by have := guestAst_len_gt; omega)) ⟨_, rfl⟩)
    miniTab_sound slBsCaps_ok rfl tbl2_0_sound (by chk_cost)

#eval ("bIwaG", bIwaG)
#eval ("bAgcG", bAgcG)
#eval ("bIwskG", bIwskG)
#eval ("bWskG", bWskG)
#eval ("bCdcG", bCdcG)
#eval ("bSetStorG", bSetStorG)
#eval ("bStorLookupG", bStorLookupG)

end InitECandidate.Solver.M6.WarmDelegG

#print axioms InitECandidate.Solver.M6.WarmDelegG.is_warm_address_cost_G
#print axioms InitECandidate.Solver.M6.WarmDelegG.access_gas_cost_G
#print axioms InitECandidate.Solver.M6.WarmDelegG.is_warm_storage_key_cost_G
#print axioms InitECandidate.Solver.M6.WarmDelegG.warm_storage_key_cost_G
#print axioms InitECandidate.Solver.M6.WarmDelegG.calculate_delegation_cost_G
#print axioms InitECandidate.Solver.M6.WarmDelegG.set_storage_cost_G
#print axioms InitECandidate.Solver.M6.WarmDelegG.stor_lookup_cost_G
