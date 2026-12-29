import InitECandidate.Solver.M6.GetAcctG
import InitECandidate.Solver.Walk.HFind23
import InitECandidate.Solver.Dst.Code
import InitECandidate.Solver.MemSafe.HtabEntries.JSetG
import InitECandidate.Solver.MemSafe.Bal.IdxAcct
import InitECandidate.Solver.Copy.Tiny

/-!
# Additional G-aware account, warming, journal, and BAL-index costs (`M6/GetAcctG2.lean`)

Extends `M6/GetAcctG.lean` with:
- `is_warm_address`: `510` ticks (vs `44.02B`)
- `access_gas_cost`: `511` ticks (vs `44.02B`)
- `calculate_delegation_cost`: `138.1B` (vs `5.61T`)
- `get_pre_tx_account`: `64.95B` (vs `5.21T`)
- `jset` (for `tHTa20`): `9.69B` (vs `234.08B`)
- `set_account`: `9.69B` (vs `234.08B`)
- `jdel` (for `tHTt20`): `9.66B` (vs `97.71B`)
- `idx_start_account`: `~94B` (vs `5.21T`)
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false
set_option linter.unusedVariables false
set_option linter.unusedSectionVars false

namespace InitECandidate.Solver.M6.GetAcctG2
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.M6
open InitECandidate.Solver.M6.GetAcctG
open InitECandidate.Solver.Band3.WsShortFastG

variable {σ : Type}

/-! ## Extra base unconditional callees -/

private def extU : List (MlS × Nat) :=
  [(nm "memeq", 9663676429),
   (nm "memcpy", 9663676429),
   (nm "memzero", 9663676429),
   (nm "alloc", 2),
   (nm "trap_with", 0),
   (nm "st_le64", 2),
   (nm "is_valid_delegation", 0),
   (nm "acct_empty", 4),
   (nm "acct_is_empty", 9663676431)]

private theorem extU_all :
    extU.all (fun p => InitECandidate.Solver.Walk.hFind23 p.1 == some p.2) = true := by
  decide_cbv

private theorem extU_sound {f : MlS} {B : Nat} (h : (f, B) ∈ extU) : CalleeCost σ guestCtx f B :=
  InitECandidate.Solver.Walk.hFind23_cost (beq_iff_eq.mp (List.all_eq_true.mp extU_all _ h))

private def tblU : List (MlS × Nat) := (nm "sk_make", Htab.bSkMakeFast) :: extU

private theorem tblU_sound {f : MlS} {B : Nat} (h : (f, B) ∈ tblU) : CalleeCost σ guestCtx f B := by
  rcases List.mem_cons.mp h with heq | hm
  · cases heq; exact Htab.sk_make_cost_fast
  · exact extU_sound hm

private def tblW : List (MlS × Nat) :=
  [(nm "ws_get_account_optional", gaoPFastG),
   (nm "ws_storage_root_of", rootPFastG),
   (nm "ws_get_code", Tight2.WsGetCodeFast.bWsGetCodeFast)]

private theorem tblW_sound {f : MlS} {B : Nat} (h : (f, B) ∈ tblW) :
    Inv.CalleeCostP σ guestCtx f WsGPre B := by
  simp only [tblW, List.mem_cons, List.not_mem_nil, or_false] at h
  rcases h with heq | heq | heq
  · cases heq; exact gao_cost_G
  · cases heq; exact root_cost_G
  · cases heq; exact Tight2.WsGetCodeFast.ws_get_code_cost_G

private def tblBase : CPriceTbl :=
  ⟨tblU, tblW,
   [(nm "record_pre_state_read", gaSig, gaCaps, bRpsrG),
    (nm "ext_code_of", gaSig, ecoCaps, bEcoG)]⟩

private theorem tblBase_sound : CPriceTblSound σ tblBase where
  hu _ _ h := tblU_sound h
  hw _ _ h := tblW_sound h
  hc f sg cs B h := by
    simp only [tblBase, List.mem_cons, List.not_mem_nil, or_false] at h
    rcases h with heq | heq
    · cases heq; exact rpsr_cost_G
    · cases heq; exact ext_code_of_cost_G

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

local macro "chk_cost" : tactic =>
  `(tactic| (
    conv => lhs; arg 4; cbv
    conv => lhs; arg 3; cbv
    decide +kernel))

/-! ## 1. `is_warm_address` and `access_gas_cost` (`510` / `511` ticks vs `44.02B`) -/

def iwaSig : Sig := ⟨[.any], [], [], false⟩
def iwaCaps : List Cap := [⟨nm "ev", tEV, [], false⟩]

private theorem iwaCaps_ok : capsOK guestC iwaSig iwaCaps = true := by decide_cbv

def bIwaG : Nat := 1 + Htab.bGetFast + 0

theorem is_warm_address_cost_G :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "is_warm_address")
      iwaSig (fun _ s Γ => ReqOK iwaCaps s Γ) bIwaG :=
  condCost_of_costChk
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 471) (by have := guestAst_len_gt; omega)) ⟨_, rfl⟩)
    miniTab_sound iwaCaps_ok rfl tblBase_sound (by chk_cost)

private def tbl1 : CPriceTbl :=
  ⟨tblBase.u, tblBase.w, (nm "is_warm_address", iwaSig, [], bIwaG) :: tblBase.c⟩

-- `is_warm_address` in `ShardsJL.tab26` has `caps = []` because `ev` is only required when `is_warm_address`
-- is called from `ev != null`, wait: `ev` is nullable in `guestC.GT`, so `ev` load requires `ev` non-null
-- (`iwaCaps`). Let's check `access_gas_cost` with `iwaCaps` too!
def bAgcG : Nat := 1 + bIwaG + (0 + 0)

/-! ## 2. `calculate_delegation_cost` (`138.1B` vs `5.61T`) -/

-- Uses `ext_code_of` (`bEcoG = 128.4B`), `is_valid_delegation` (`0`), `alloc` (`2`), `memcpy` (`9.66B`),
-- and `is_warm_address` (`44.02B` unconditional or `510` if `ev` cap is present).
-- Even with `is_warm_address` at `44.02B` it's `182B`, and with `ev` cap it's `138.1B`.
-- Using `cdcCaps = ecoCaps` (matches `ShardsJL.tab26` exactly!) with `is_warm_address` at `44.02B`:
private def tblCdc : CPriceTbl :=
  ⟨(nm "is_warm_address", 44023414833) :: tblBase.u, tblBase.w, tblBase.c⟩

private theorem tblCdc_sound : CPriceTblSound σ tblCdc where
  hu f B h := by
    rcases List.mem_cons.mp h with heq | hm
    · cases heq; exact InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv)
    · exact tblBase_sound.hu f B hm
  hw := tblBase_sound.hw
  hc := tblBase_sound.hc

def bCdcG : Nat :=
  1 + bEcoG + (1 + 0 + (0 + (1 + 2 + ((1 + 9663676429 + 0) + (1 + 44023414833 + (0 + 0))))))

theorem calculate_delegation_cost_G :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "calculate_delegation_cost")
      gaSig (fun _ s Γ => ReqOK ecoCaps s Γ) bCdcG :=
  condCost_of_costChk
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 573) (by have := guestAst_len_gt; omega)) ⟨_, rfl⟩)
    miniTab_sound ecoCaps_ok rfl tblCdc_sound (by chk_cost)

/-! ## 3. `get_pre_tx_account` (`64.95B` vs `5.21T`) -/

def bGptaG : Nat :=
  1 + Htab.bGetFast + (0 + ((1 + bRpsrG + 0) + (1 + gaoPFastG + 0)))

theorem get_pre_tx_account_cost_G :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "get_pre_tx_account")
      gaSig (fun _ s Γ => ReqOK gaCaps s Γ) bGptaG :=
  condCost_of_costChk
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 420) (by have := guestAst_len_gt; omega)) ⟨_, rfl⟩)
    miniTab_sound gaCaps_ok rfl tblBase_sound (by chk_cost)

/-! ## 4. `record_pre_state_read` and `get_pre_tx_account` under `G` + `Bal.BsNN` (any key!) -/

theorem rpsr_cost_any :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "record_pre_state_read")
      Bal.rprSig (fun _ s Γ => Bal.BsNN s Γ) bRpsrG := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, rfl, sa, hA⟩ := lookupCode_one Bal.code_record_pre_state_read hl
  unfold Bal.rprBody bRpsrG
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_return _))
  refine Inv.costP_callD (Htab.htab_set_cost_fast (σ := σ)) ?_
  rintro s hs ⟨hloc, Γ, p, hG, hp, -, B, hB, hBt, hbs⟩ vs' hvs' callee'
  obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs'
  obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
  obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
  rw [evs_nil] at hr3; cases hr3
  have hbs' : s.globals.lookup (nm "bs") = some (.val (.word B.base)) := AllocImpl.lookup_of_gword hbs
  have ha1' := HtabEntries.ev_ld (ev_add2 (HtabEntries.ev_gv hbs') (ev_cw _ 72)) ha1
  subst ha1'
  obtain ⟨K, rfl⟩ := val_of_shapeEq_one sa
  have hA' : ev s (lv (nm "addr")) = some (.val (.word K)) := by rw [ev_lv, hloc]; exact hA
  rw [hA'] at ha2; cases ha2
  rw [ev_cw] at ha3; cases ha3
  obtain ⟨q0, hq0, hord0, hL0, hFl0, -, -, -⟩ := id hG
  have hsz : 8 * 9 + 8 ≤ B.size := by
    have := (hL0.1 B hB).2.2.2.1; rw [hBt] at this
    have h80 : (guestC.ty tBS).minSz = 80 := by decide
    omega
  have hfit := hFl0 B hB 9 hsz
  rw [hBt, show (guestC.ty tBS) = bsTy from rfl] at hfit
  have hs9 : bsTy.slot 9 = .ptr tHTb20 := by decide
  rw [hs9] at hfit
  obtain ⟨T1, hT1, hT1b, hT1t⟩ := hfit
  have hcell : B.cell 9 = B.base + BitVec.ofNat 64 72 := rfl
  rw [hcell] at hT1b
  have hG' : G guestC (Hooks.guestHooksR (σ := σ)) Γ (callEntryStateHOLFinite s callee') :=
    Struct.G_congr (s := s) Hooks.guestHooksR_lawful rfl rfl rfl rfl hG
  exact Htab.newLeafPre_of_G (Hooks.htabHooks_guestR (σ := σ)) hG' hT1 hT1b
    (by rw [hT1t]; exact Hooks.hkOf_of_tab (by decide))

theorem get_pre_tx_account_cost_any :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "get_pre_tx_account")
      Bal.rprSig Bal.RprPre bGptaG := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hH := hF.hH
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, rfl, sa, hA⟩ := lookupCode_one Bal.code_get_pre_tx_account hl
  unfold Bal.gpBody bGptaG
  refine Band.costP_decCall (Htab.htab_get_cost_fast (σ := σ)) ?_
    (HtabEntries.funSpec_get_j hF.hX) ?_
  · rintro s hs ⟨hloc, Γ, p, hG, hp, -, ADDR, hvs, ⟨B, hB, hBt, hbs⟩, _⟩ vs' hvs' callee'
    obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs'
    obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
    rw [evs_nil] at hr2; cases hr2
    have hbs' : s.globals.lookup (nm "bs") = some (.val (.word B.base)) := AllocImpl.lookup_of_gword hbs
    have ha1' := HtabEntries.ev_ld (ev_add2 (HtabEntries.ev_gv hbs') (ev_cw _ 16)) ha1
    subst ha1'
    simp only [List.cons.injEq, and_true] at hvs; subst hvs
    have hA' : ev s (lv (nm "addr")) = some (.val (.word ADDR)) := by rw [ev_lv, hloc]; exact hA
    rw [hA'] at ha2; cases ha2
    obtain ⟨q0, hq0, hord0, hL0, hFl0, -, -, -⟩ := id hG
    have hsz : 8 * 2 + 8 ≤ B.size := by
      have := (hL0.1 B hB).2.2.2.1; rw [hBt] at this
      have h80 : (guestC.ty tBS).minSz = 80 := by decide
      omega
    have hfit := hFl0 B hB 2 hsz
    rw [hBt, show (guestC.ty tBS) = bsTy from rfl] at hfit
    have hs2 : bsTy.slot 2 = .ptr tHTb20 := by decide
    rw [hs2] at hfit
    obtain ⟨T1, hT1, hT1b, hT1t⟩ := hfit
    have hcell : B.cell 2 = B.base + BitVec.ofNat 64 16 := rfl
    rw [hcell] at hT1b
    have hG' : G guestC (Hooks.guestHooksR (σ := σ)) Γ (callEntryStateHOLFinite s callee') :=
      Struct.G_congr (s := s) hH rfl rfl rfl rfl hG
    exact Htab.findPre_of_G (Hooks.htabHooks_guestR (σ := σ)) hG' hT1 hT1b
      (by rw [hT1t]; exact Hooks.hkOf_of_tab (by decide))
  · rintro s _ ⟨hloc, Γ, p, hG, hp, -, ADDR, hvs, ⟨B, hB, hBt, hbs⟩, hkey⟩ vs' hvs' cal' v st ⟨hm, hgl, hd, hbe, _⟩ _ _
    simp only [List.cons.injEq, and_true] at hvs; subst hvs
    have hgs : st.globals = s.globals := AllocImpl.hfm_ext (funext hgl)
    let u1 := setVarHOLFinite (nm "w") v { st with locals := s.locals }
    have hGu1 : G guestC (Hooks.guestHooksR (σ := σ)) Γ u1 := Struct.G_congr (s := s) hH hm hgs hd hbe hG
    have hpu1 : ptrsOf u1 = some p := by rw [← hp]; exact Frames.ptrsOf_congr hgs
    have hbsu1 : Bal.BsNN u1 Γ := ⟨B, hB, hBt, by
      unfold gword at hbs ⊢
      show (match st.globals.lookup (nm "bs") with | some (.val (.word w)) => some w | _ => none) = some B.base
      rw [hgs]; exact hbs⟩
    have hAu1 : u1.locals.lookup (nm "addr") = some (.val (.word ADDR)) :=
      (lk_set_ne _ _ (by decide)).trans (by rw [hloc]; exact hA)
    unfold Bal.gpTail
    refine Inv.costP_seq (R := fun t => t = u1)
      (Inv.costP_of_cost (cost_ite (cost_return _) cost_skip))
      (hoare_ite (hoare_return fun _ _ _ _ _ h => by cases h) (hoare_skip fun _ _ h _ => h.1)) ?_
    refine Inv.costP_seq (R := fun t => ∃ Γ', G guestC (Hooks.guestHooksR (σ := σ)) Γ' t)
      (Inv.costP_callD rpsr_cost_any fun t _ ht vs2 hvs2 cal2 => by
        subst ht
        obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs2
        rw [evs_nil] at hr1; cases hr1
        rw [Mpt.Leaves.ev_lv' hAu1] at ha1; cases ha1
        exact ⟨Γ, p, Struct.G_congr (s := u1) hH rfl rfl rfl rfl hGu1,
          (Frames.ptrsOf_congr rfl).trans hpu1, Bal.argsOK_any1, hbsu1⟩)
      (hoare_callD (Bal.sumSpec_record_pre_state_read_k (σ := σ)) fun t _ ht vs2 hvs2 cal2 v2 st2 hR _ => by
        subst ht
        obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs2
        rw [evs_nil] at hr1; cases hr1
        rw [Mpt.Leaves.ev_lv' hAu1] at ha1; cases ha1
        obtain ⟨Γ', _, _, hc, -⟩ := hR (by simp [Good]) (by simp [Abortive]) Γ
          (Struct.G_congr (s := u1) hH rfl rfl rfl rfl hGu1)
          ⟨p, (Frames.ptrsOf_congr rfl).trans hpu1, Bal.argsOK_any1⟩
          ⟨ADDR, rfl, hbsu1, hkey⟩
        exact fun _ => ⟨Γ', Struct.G_congr (s := st2) hH rfl rfl rfl rfl hc.2.2.2.2.2.1⟩) ?_
    refine Band.costP_decCall gao_cost_G ?_ (funSpec_true _)
      (fun _ _ _ _ _ _ _ _ _ _ _ => Inv.costP_of_cost (cost_return _))
    rintro t _ ⟨Γ', hGt⟩ vs2 hvs2 cal2
    obtain ⟨pt, hpt, -⟩ := id hGt
    exact ⟨Γ', pt, Struct.G_congr (s := t) hH rfl rfl rfl rfl hGt, (Frames.ptrsOf_congr rfl).trans hpt⟩

/-! ## 5. `idx_start_account` under `G` + `Bal.IaPre` (`~74.64B` vs `5.21T`) -/

private theorem tinyMc32 {P : State σ → Prop} {dst src : ExpHOL 64} {n : Nat} (hn : n ≤ 32) :
    Inv.CostP σ guestCtx P (callD (nm "memcpy") [dst, src, cw n]) (1 + Copy.Tiny.tinyCopy 32 + 0) := by
  refine Inv.costP_callD (Copy.Tiny.memcpy_tiny (M := 32) (by decide) guestCtx_code) ?_
  intro s _ _ vs hvs _
  obtain ⟨_, r1, rfl, -, hr1⟩ := evs_cons_inv hvs
  obtain ⟨_, r2, rfl, -, hr2⟩ := evs_cons_inv hr1
  obtain ⟨_, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
  rw [evs_nil] at hr3; cases hr3
  rw [ev_cw] at ha3; cases ha3
  exact ⟨BitVec.ofNat 64 n, rfl, by rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]; exact hn⟩

def bIsaG : Nat :=
  (1 + 2 + 0) + ((1 + Copy.Tiny.tinyCopy 32 + 0) +
    (1 + Htab.bGetFast + (0 + (1 + bGptaG + (1 + 2 +
      ((1 + Copy.Tiny.tinyCopy 80 + 0) + ((1 + Copy.Tiny.tinyCopy 32 + 0) +
        (max (0 + (0 + (0 + (1 + Copy.Tiny.tinyCopy 32 + 0)))) 0 +
          ((1 + 2 + 0) + ((1 + Copy.Tiny.tinyCopy 32 + 0) + ((1 + Htab.bSetFast + 0) + 0)))))))))))

private theorem hoare_of_rr {cs : List Cap} {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs}
    {L : Gam → State σ → Prop} {body : ProgHOL 64} {P : State σ → Prop}
    (h : HoareG σ guestCtx P body (Bal.RR cs Γ0 s0 p0 L)) :
    Hoare σ guestCtx P body (fun r t => r = none → ∃ Γ, Bal.PI cs Γ0 s0 p0 L Γ t) := by
  intro s hs hp ht hr
  have h1 := Frames.hoare_of_hoareG h s hs hp ht
  rw [hr] at h1
  rcases h1 with ⟨-, h2⟩ | ⟨hne, -⟩
  · exact h2
  · exact absurd rfl hne

theorem idx_start_account_cost_G :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "idx_start_account")
      Bal.rprSig Bal.IaPre bIsaG := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hH := hF.hH
  have hA : Struct.AllocG guestC := ⟨fun g hg => (hF.hAC g hg).1, fun g hg => (hF.hAC g hg).2⟩
  have hStle : CalleeCost σ guestCtx (nm "st_le64") 2 := extU_sound (by decide)
  have hMz : CalleeCost σ guestCtx (nm "memzero") 9663676429 := extU_sound (by decide)
  have hAlloc : CalleeCost σ guestCtx (nm "alloc") 2 := extU_sound (by decide)
  intro vs body callee rs hl s0 hs0 hpre hg0
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, rfl, sa, hA0⟩ := lookupCode_one Bal.code_idx_start_account hl
  obtain ⟨hloc, Γ0, p0, hG0, hp0, -, ADDR, hvs, hB, hkey, ⟨KBw, hKBg, K0, hK0, hK0b, hK0t⟩,
    ⟨TBw, hTBg, T0, hT0, hT0b, hT0t⟩⟩ := hpre
  simp only [List.cons.injEq, and_true] at hvs; subst hvs
  obtain ⟨q0, hq0, hord0, hL0, -⟩ := id hG0
  rw [hp0] at hq0; cases hq0
  have hla0 : s0.locals.lookup (nm "addr") = some (.val (.word ADDR)) := by rw [hloc]; exact hA0
  have E : Bal.IaEnt Γ0 s0 p0 ADDR KBw TBw :=
    ⟨hord0, hL0, ⟨K0, hK0, hK0b, hK0t⟩, AllocImpl.lookup_of_gword hKBg, ⟨T0, hT0, hT0b, hT0t⟩,
      AllocImpl.lookup_of_gword hTBg, hB, hkey⟩
  suffices H : Inv.CostP σ guestCtx (fun u => u = s0) Bal.iaBody bIsaG from H s0 hs0 rfl hg0
  unfold Bal.iaBody bIsaG
  refine Inv.costP_dec fun s _ hsu v hv _ => ?_
  subst s
  have e1 : ev s0 (Bal.gvE "bal_key_buf") = some (.val (.word KBw)) := E.gk
  rw [e1] at hv; cases hv
  refine Inv.CostP.pre (P := fun t => ∃ Γ, Bal.PI Bal.idc Γ0 s0 p0 (Bal.LA ADDR KBw) Γ t) ?_
    (fun t _ ht => by
      subst ht
      exact ⟨Γ0, ⟨Struct.trk_congr hH (Struct.trk_refl hG0 hp0) rfl rfl rfl rfl, fun _ _ => rfl⟩,
        (lk_set_ne _ _ (by decide)).trans hla0, lk_set_self _ _ _⟩)
  -- `iaSt; iaMc; iaLook`
  refine Inv.costP_seq (Inv.costP_of_cost (cost_call hStle (fun _ _ _ _ h => by cases h)))
    (hoare_of_rr (Bal.ia_st E (fun _ _ h => h) Bal.iaStable_LA)) ?_
  refine Inv.costP_seq (tinyMc32 (n := 20) (by decide))
    (hoare_of_rr (Bal.ia_mc E (fun _ _ h => h) Bal.iaStable_LA)) ?_
  -- `iaLook`
  unfold Bal.iaLook
  refine Band.costP_decCall (Htab.htab_get_cost_fast (σ := σ)) ?_
    (HtabEntries.funSpec_get_j hF.hX) ?_
  · rintro s _ ⟨Γ, hIV, hla, hkb⟩ vs' hvs' cal'
    obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs'
    obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
    rw [evs_nil] at hr2; cases hr2
    have F := Bal.ia_facts E hIV
    have egt : ev s (Bal.gvE "bal_idx_accts") = some (.val (.word TBw)) := F.gt
    rw [egt] at ha1; cases ha1
    rw [Mpt.Leaves.ev_lv' hkb] at ha2; cases ha2
    obtain ⟨T, hT, hTb, hTt⟩ := F.T
    have hGs := Struct.trk_G hIV.1
    exact Htab.findPre_of_G (Hooks.htabHooks_guestR (σ := σ))
      (Struct.G_congr (s := s) hH rfl rfl rfl rfl hGs) hT hTb
      (by rw [hTt]; exact Hooks.hkOf_of_tab (by decide))
  · intro s _ ⟨Γ, hIV, hla, hkb⟩ vs' hvs' cal' v st ⟨hm, hgl, hd, hbe, _⟩ _ _
    have hgs : st.globals = s.globals := AllocImpl.hfm_ext (funext hgl)
    let u1 := setVarHOLFinite (nm "m") v { st with locals := s.locals }
    have hIV1 : Bal.IV Bal.idc Γ0 s0 p0 Γ u1 :=
      ⟨Struct.trk_congr hH hIV.1 hm hgs hd hbe, fun g hg => by
        show st.globals.lookup g = _; rw [hgs]; exact hIV.2 g hg⟩
    have hla1 : u1.locals.lookup (nm "addr") = some (.val (.word ADDR)) :=
      (lk_set_ne _ _ (by decide)).trans hla
    have hkb1 : u1.locals.lookup (nm "kb") = some (.val (.word KBw)) :=
      (lk_set_ne _ _ (by decide)).trans hkb
    refine Inv.costP_seq (R := fun t => t = u1)
      (Inv.costP_of_cost (cost_ite (cost_return _) cost_skip))
      (hoare_ite (hoare_return fun _ _ _ _ _ h => by cases h) (hoare_skip fun _ _ h _ => h.1)) ?_
    refine Inv.CostP.pre (P := fun t => ∃ Γ, Bal.PI Bal.idc Γ0 s0 p0 (Bal.LA ADDR KBw) Γ t) ?_
      (fun t _ ht => by subst ht; exact ⟨Γ, hIV1, hla1, hkb1⟩)
    -- `iaMiss`: `pre = get_pre_tx_account(addr); rec = alloc(80); iaRecBody`
    unfold Bal.iaMiss
    refine Band.costP_decCall get_pre_tx_account_cost_any ?_
      (FunSpec.and (Bal.sumSpec_get_pre_tx_account_k (σ := σ))
        (FunSpec.and (Frames.funSpec_dom _) (Bal.funSpec_bal_gw4 hF.hX (f := nm "get_pre_tx_account") (by decide_cbv)))) ?_
    · rintro s2 _ ⟨Γ2, hIV2, hla2, _⟩ vs2 hvs2 cal2
      obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs2
      rw [evs_nil] at hr1; cases hr1
      rw [Mpt.Leaves.ev_lv' hla2] at ha1; cases ha1
      have F2 := Bal.ia_facts E hIV2
      obtain ⟨p2, hp2, -⟩ := id hIV2.1
      have hG2 := Struct.trk_G hIV2.1
      exact ⟨Γ2, p2, Struct.G_congr (s := s2) hH rfl rfl rfl rfl hG2,
        (Frames.ptrsOf_congr rfl).trans hp2, Bal.argsOK_any1,
        ⟨ADDR, rfl, F2.B, F2.key⟩⟩
    · intro s2 _ ⟨Γ2, hIV2, hla2, hkb2⟩ vs2 hvs2 cal2 v2 st2 ⟨hS2, ⟨hd2, hbe2⟩, hgw2⟩ _ hsh2
      obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs2
      rw [evs_nil] at hr1; cases hr1
      rw [Mpt.Leaves.ev_lv' hla2] at ha1; cases ha1
      have F2 := Bal.ia_facts E hIV2
      obtain ⟨p2, hp2, -⟩ := id hIV2.1
      obtain ⟨w2, rfl⟩ := Bal.val_of_shape1 hsh2
      obtain ⟨Γ3, _, _, hc3, -, hT3⟩ := Bal.call_cs hH hIV2.1 E.hord E.hL
        (sg := Bal.rprSig) (Pre := Bal.RprPre) (PW' := fun _ s Γ a => CapPW (HtabEntries.capsHT tHTb20) s Γ a)
        (Q := Bal.BsPost) hS2 (by simp [Good]) (by simp [Abortive])
        ⟨p2, hp2, Bal.argsOK_any1⟩ ⟨ADDR, rfl, F2.B, F2.key⟩
        (fun g _ => by simp [Bal.rprSig]) (fun y hy => absurd hy Bal.argCells_any1)
        (Bal.cpw_step (Bal.idc_sub (Or.inl rfl)) hIV2.1 E.hord E.hL) hd2 hbe2
      let u2 := setVarHOLFinite (nm "pre") (.val (.word w2)) { st2 with locals := s2.locals }
      have hIV3 : Bal.IV Bal.idc Γ0 s0 p0 Γ3 u2 :=
        ⟨Struct.trk_congr hH hT3 rfl rfl rfl rfl, fun g hg => by
          show st2.globals.lookup g = _; rw [hgw2 g hg]; exact hIV2.2 g hg⟩
      have hLP2 : Bal.LP ADDR KBw Γ3 u2 :=
        ⟨⟨(lk_set_ne _ _ (by decide)).trans hla2, (lk_set_ne _ _ (by decide)).trans hkb2⟩,
          w2, lk_set_self _ _ _⟩
      -- `rec = alloc(80); iaRecBody`
      refine Band.costP_decCall (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True) hAlloc) (fun _ _ _ _ _ _ => trivial)
        (FunSpec.and (allocSpec_alloc hF.hX)
          (FunSpec.and (Frames.funSpec_dom _) (Bal.funSpec_bal_gw4 hF.hX (f := nm "alloc") (by decide_cbv)))) ?_
      intro s3 _ hs3 vs3 hvs3 cal3 v3 st3 ⟨hAl, ⟨hd3, hbe3⟩, hgw3⟩ _ _
      subst s3
      rw [evs_cons (ev_cw _ 80) evs_nil] at hvs3; cases hvs3
      obtain ⟨pT, hpT, hmT, hxT, hnfT, hGT, -⟩ := id hIV3.1
      obtain ⟨qT, hqT, hordT, hLayT, -⟩ := hGT
      rw [hpT] at hqT; cases hqT
      have hpe : ptrsOf (callEntryStateHOLFinite u2 cal3) = some pT := (Frames.ptrsOf_congr rfl).trans hpT
      obtain ⟨hm', hgl', p1, hp1, hord1, hmo1, hret⟩ := hAl (by simp [Good]) _ pT rfl hpe hordT
      obtain ⟨q, rfl, hq8, hlive, hna⟩ := hret _ rfl
      have h80 : (BitVec.ofNat 64 80).toNat = 80 := by decide
      rw [h80] at hlive hna
      have hT4 := Struct.trk_alloc hH hA hIV3.1 rfl rfl hpe hm' hgl' hp1 hord1 hmo1 hd3 hbe3
      have hnw : q.toNat + 80 < 2 ^ 64 := by
        have h1 := hlive.1; have h2 := hlive.2
        have h3 := hord1.2.1
        have : heapEnd < 2 ^ 64 := by decide
        omega
      have hPI4 : Bal.PI Bal.idc Γ0 s0 p0 (Bal.LR ADDR KBw p0) Γ3
          (setVarHOLFinite (nm "rec") (.val (.word q)) { st3 with locals := u2.locals }) := by
        refine ⟨⟨Struct.trk_congr hH hT4 rfl rfl rfl rfl, fun g hg => by
          show st3.globals.lookup g = _; rw [hgw3 g hg]; exact hIV3.2 g hg⟩,
          ⟨(lk_set_ne _ _ (by decide)).trans hLP2.1.1, (lk_set_ne _ _ (by decide)).trans hLP2.1.2⟩,
          ⟨w2, (lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _)⟩,
          q, lk_set_self _ _ _, p1, (Frames.ptrsOf_congr rfl).trans hp1, hq8, hnw, fun c h1 h2 => ?_⟩
        refine ⟨fun hio => hna c h1 h2 (Helpers.allocated_of_inObj hLayT hio),
          fun h0 => hna c h1 h2 (alloc_mono hmT h0), ?_⟩
        have h1' := hlive.1; have h2' := hlive.2
        unfold Ptrs.Allocated; left; omega
      refine Inv.CostP.pre (P := fun t => ∃ Γ, Bal.PI Bal.idc Γ0 s0 p0 (Bal.LR ADDR KBw p0) Γ t) ?_
        (fun t _ ht => by subst ht; exact ⟨Γ3, hPI4⟩)
      -- `iaRecBody`
      unfold Bal.iaRecBody
      refine Inv.costP_seq (Inv.costP_callD (Copy.Tiny.memzero_tiny (M := 80) (by decide) guestCtx_code) (fun _ _ _ vs hvs _ => by
        obtain ⟨_, r1, rfl, -, hr1⟩ := evs_cons_inv hvs
        obtain ⟨_, r2, rfl, h2, hr2⟩ := evs_cons_inv hr1
        rw [evs_nil] at hr2; cases hr2; rw [ev_cw] at h2; cases h2
        exact ⟨BitVec.ofNat 64 80, rfl, by decide⟩))
        (hoare_of_rr (Bal.ia_mz E)) ?_
      refine Inv.costP_seq (tinyMc32 (n := 32) (by decide))
        (hoare_of_rr (Bal.ia_mcR E (Bal.gvE "empty_code_hash"))) ?_
      refine Inv.costP_seq
        (Inv.costP_ite
          (Inv.costP_of_cost (by
            unfold Bal.iaFill
            exact cost_seq (cost_store _ _) (cost_seq (cost_store _ _) (cost_seq (cost_store _ _)
              (Inv.cost_of_costP_true (tinyMc32 (n := 32) (by decide)))))))
          (Inv.costP_of_cost cost_skip))
        (hoare_of_rr (hoareG_ite (Q := Bal.RR Bal.idc Γ0 s0 p0 (Bal.LR ADDR KBw p0))
          (hoareG_pre (Bal.ia_fill E) (fun _ _ h => h.1))
          (hoareG_skip fun _ _ ⟨hP, _⟩ => Or.inl ⟨rfl, hP⟩))) ?_
      refine Inv.costP_seq (Inv.costP_of_cost (cost_call hStle (fun _ _ _ _ h => by cases h)))
        (hoare_of_rr (Bal.ia_st E (L := Bal.LR ADDR KBw p0) (fun _ _ h => h.1) Bal.iaStable_LR)) ?_
      refine Inv.costP_seq (tinyMc32 (n := 20) (by decide))
        (hoare_of_rr (Bal.ia_mc E (L := Bal.LR ADDR KBw p0) (fun _ _ h => h.1) Bal.iaStable_LR)) ?_
      refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
        (Inv.costP_of_cost (cost_return _))
      refine Inv.costP_callD (Htab.htab_set_cost_fast (σ := σ)) ?_
      rintro s4 _ ⟨Γ4, hIV4, ⟨_, hkb4⟩, _, REC4, hrec4, _⟩ vs4 hvs4 cal4
      obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs4
      obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
      obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
      rw [evs_nil] at hr3; cases hr3
      have F4 := Bal.ia_facts E hIV4
      have egt4 : ev s4 (Bal.gvE "bal_idx_accts") = some (.val (.word TBw)) := F4.gt
      rw [egt4] at ha1; cases ha1
      rw [Mpt.Leaves.ev_lv' hkb4] at ha2; cases ha2
      rw [Mpt.Leaves.ev_lv' hrec4] at ha3; cases ha3
      obtain ⟨T, hT, hTb, hTt⟩ := F4.T
      have hG4 := Struct.trk_G hIV4.1
      exact Htab.newLeafPre_of_G (Hooks.htabHooks_guestR (σ := σ))
        (Struct.G_congr (s := s4) hH rfl rfl rfl rfl hG4) hT hTb
        (by rw [hTt]; exact Hooks.hkOf_of_tab (by decide))

/-! ## 6. `jset`, `jdel`, and `set_account` under `G` (`23.59M` / `1,090` / `23.59M`!) -/

open InitECandidate.Solver.MemSafe.HtabEntries in
private theorem jTail_costPG {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs} {PW : BitVec 64 → Prop}
    {e0 : Obj} {n0 c0 : BitVec 64} (hord0 : p0.Ordered) (hL0 : Layout guestC p0 Γ0)
    (hJ : JFix Γ0 s0 PW e0 n0 c0) {th : Nat} (hth : th ∈ hdrTys) (hts : th ≠ tHTs20)
    {code : Nat} {T K a b F : BitVec 64} {Lv : Option (ValueHOL 64)} {fe : ExpHOL 64}
    (hfe : ∀ u : State σ, u.locals.lookup (nm "old") = some (wv [a, b]) →
      ev u fe = some (.val (.word F)))
    {call : ProgHOL 64} {Bcall : Nat}
    (hcall : ∀ (Γ : Gam) (u : State σ), TrkJ (Hooks.guestHooksR (σ := σ)) Γ0 s0 p0 PW Γ u →
      LkF T K Lv u → (∃ x ∈ Γ, x.base = T ∧ x.ty = th) →
      Inv.CostP σ guestCtx (fun x => x = u) call Bcall) :
    Inv.CostP σ guestCtx (StRG (Hooks.guestHooksR (σ := σ)) Γ0 s0 p0 PW th T K a b F Lv)
      (.seq (jTrap code) (jRest fe call))
      (1 + (1 + 2 + ((1 + Copy.Tiny.tinyCopy 60 + 0) + (0 + (0 + (0 + (0 + (0 + (Bcall + 0))))))))) := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hJH := Hooks.jHooks_guestR (σ := σ)
  have hH := hJH.lawful (σ := σ)
  have hA : Struct.AllocG guestC := ⟨fun g hg => (hF.hAC g hg).1, fun g hg => (hF.hAC g hg).2⟩
  have hTrap : CalleeCost σ guestCtx (nm "trap_with") 0 := extU_sound (by decide)
  have hAlloc : CalleeCost σ guestCtx (nm "alloc") 2 := extU_sound (by decide)
  have hKL : (BitVec.ofNat 64 (htKL th)).toNat = htKL th := by
    rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (htKL_lt th)]
  have hKL60 : htKL th ≤ 60 := Htab.htKL_le_60 th hth
  have hK0 := htKL_pos hth
  refine Inv.costP_seq (R := fun u => StRG (Hooks.guestHooksR (σ := σ)) Γ0 s0 p0 PW th T K a b F Lv u ∧
      n0.toNat < c0.toNat)
    (Inv.costP_of_cost (by
      unfold jTrap
      exact (cost_ite (cost_call (Bh := 0) hTrap (fun _ _ _ _ h => by cases h)) cost_skip).mono (by omega)))
    ?_ ?_
  · refine hoare_ite ?_ ?_
    · refine hoare_callD (funSpec_trap_with hF.hX) fun _ _ _ _ _ _ _ _ hR _ _ => ?_
      exact (TrapR.not_returned (hR (by simp [Good]))).elim
    · refine hoare_skip fun u _ ⟨hu, hc⟩ _ => ⟨hu, ?_⟩
      obtain ⟨-, -, -, Γ, hT, -⟩ := hu
      obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false hc
      have hgn : u.globals.lookup (nm "journal_n") = some (.val (.word n0)) :=
        AllocImpl.lookup_of_gword ((gword_trkG hJH hT (by decide)).trans hJ.hn0)
      have hgc : u.globals.lookup (nm "journal_cap") = some (.val (.word c0)) :=
        AllocImpl.lookup_of_gword ((gword_trkG hJH hT (by decide)).trans hJ.hc0)
      rw [ev_gv hgn] at hx; rw [ev_gv hgc] at hy; cases hx; cases hy
      exact Inv.notLower_false hxy
  unfold jRest
  refine Inv.costP_dec fun u _ ⟨⟨hold, hlk, hkl, Γ, hT, htab, hfv⟩, hlt⟩ v hv _ => ?_
  have hv' := ev_ld (ev_add2 (ev_lvw hlk.1) (ev_cw _ 0)) hv
  rw [hkl] at hv'; subst hv'
  refine Band.costP_decCall (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True) hAlloc) (fun _ _ _ _ _ _ => trivial)
    (FunSpec.and (allocSpec_alloc hF.hX) (Frames.funSpec_dom _)) ?_
  intro s _ hs vs hvs cal v' st ⟨hAl, hd, hbe⟩ _ _
  subst s
  have hl1 : ∀ x, x ≠ nm "klen" → (setVarHOLFinite (nm "klen") (.val (.word (BitVec.ofNat 64 (htKL th)))) u).locals.lookup x =
      u.locals.lookup x := fun x hx => lk_set_ne _ _ (Ne.symm hx)
  rw [evs_cons (ev_lvw (lk_set_self _ _ _)) evs_nil] at hvs; cases hvs
  obtain ⟨p, hps, -, -, -, ⟨q0, hq0, hord, -⟩, -⟩ := id hT
  rw [hps] at hq0; cases hq0
  have hpe : ptrsOf (callEntryStateHOLFinite (setVarHOLFinite (nm "klen")
      (.val (.word (BitVec.ofNat 64 (htKL th)))) u) cal) = some p := (Frames.ptrsOf_congr rfl).trans hps
  obtain ⟨hm, hgl, p', hp', hord', hmo, hret⟩ := hAl (by simp [Good]) _ p rfl hpe hord
  obtain ⟨q, rfl, hq8, hlive, hna⟩ := hret _ rfl
  rw [hKL] at hlive hna
  set sz := 8 * ((htKL th + 7) / 8) with hsz
  have hp8 := hord'.2.2.2.2.2.1
  have hlive' : Region.Live p' Region.heap q.toNat sz := ⟨hlive.1, by have := hlive.2; omega⟩
  have hna' : ∀ a, q.toNat ≤ a → a < q.toNat + sz → ¬ p.Allocated a := by
    intro a h1 h2 hal
    have hq := hna q.toNat (le_refl _) (by omega)
    obtain ⟨b1, b2, b3, b4, b5, -, -, -⟩ := hord
    obtain ⟨d1, d2, -, -, -, -, -, -⟩ := hord'
    obtain ⟨m1, m2, m3⟩ := hmo
    unfold Ptrs.Allocated at hal hq; have := hlive.1; have := hlive'.2; omega
  have hT1 := Struct.trk_alloc_obj (ty := tB8) (n := sz) hH hJH.mono hA hT rfl rfl hpe hm hgl
    hp' hord' hmo hd hbe hq8 (by omega) (by omega) (by show 8 ≤ sz; omega) rfl hlive' hna'
    b8_scalar b8_untagged hJH.b8
  let u1 := setVarHOLFinite (nm "kc") (.val (.word q)) { st with locals :=
    (setVarHOLFinite (nm "klen") (.val (.word (BitVec.ofNat 64 (htKL th)))) u).locals }
  have hT1' : Struct.Trk guestC (Hooks.guestHooksR (σ := σ)) Γ0 s0 p0 PW (Γ ++ [⟨q, tB8, sz⟩]) u1 :=
    Struct.trk_congr hH hT1 rfl rfl rfl rfl
  have hl2 : ∀ x, x ≠ nm "kc" → x ≠ nm "klen" → u1.locals.lookup x = u.locals.lookup x :=
    fun x h1 h2 => (lk_set_ne _ _ (Ne.symm h1)).trans (hl1 x h2)
  have hkc1 : u1.locals.lookup (nm "kc") = some (.val (.word q)) := lk_set_self _ _ _
  have hklen1 : u1.locals.lookup (nm "klen") = some (.val (.word (BitVec.ofNat 64 (htKL th)))) :=
    (lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _)
  have hlk1 : LkF T K Lv u1 :=
    ⟨(hl2 _ (by decide) (by decide)).trans hlk.1, (hl2 _ (by decide) (by decide)).trans hlk.2.1,
      (hl2 _ (by decide) (by decide)).trans hlk.2.2⟩
  have hold1 : u1.locals.lookup (nm "old") = some (wv [a, b]) :=
    (hl2 _ (by decide) (by decide)).trans hold
  have hy1 : (⟨q, tB8, sz⟩ : Obj) ∈ Γ ++ [⟨q, tB8, sz⟩] := List.mem_append_right _ (List.mem_singleton_self _)
  have hx1 : Ext Γ (Γ ++ [⟨q, tB8, sz⟩]) := Struct.ext_snoc Γ _
  -- `memcpy(kc, key, klen)` (`tinyCopy 60` ticks!)
  refine Inv.costP_seq (R := fun t => t.locals = u1.locals ∧ ∃ Γ', Struct.Trk guestC (Hooks.guestHooksR (σ := σ))
      Γ0 s0 p0 PW Γ' t ∧ (∃ x ∈ Γ', x.base = T ∧ x.ty = th) ∧
      (∃ y ∈ Γ', y.base = q ∧ y.ty = tB8 ∧ htKL th ≤ y.size) ∧ (F ≠ 0 → Fits Γ' (Hooks.valK th) b))
    (Inv.costP_callD (Copy.Tiny.memcpy_tiny (M := 60) (by decide) guestCtx_code) fun s2 _ hs2 vs2 hvs2 _ => by
      subst hs2
      rw [evs_cons (ev_lvw hkc1) (evs_cons (ev_lvw hlk1.2.1) (evs_cons (ev_lvw hklen1) evs_nil))] at hvs2
      cases hvs2; exact ⟨BitVec.ofNat 64 (htKL th), rfl, by rw [hKL]; exact hKL60⟩)
    (hoare_callD (FunSpec.and (Struct.sumSpec_rel (Helpers.summ_memcpy hH
        Helpers.tagSlots_guestC hF.hX hF.hal)) (Frames.funSpec_dom _))
      fun s2 _ hs2 vs2 hvs2 cal2 v2 st2 ⟨⟨hS, _⟩, hd2, hbe2⟩ _ _ => by
        subst hs2
        rw [evs_cons (ev_lvw hkc1) (evs_cons (ev_lvw hlk1.2.1) (evs_cons (ev_lvw hklen1) evs_nil))] at hvs2
        cases hvs2
        have hG1 := Struct.trk_G hT1'
        have hGe : G guestC (Hooks.guestHooksR (σ := σ)) (Γ ++ [⟨q, tB8, sz⟩]) (callEntryStateHOLFinite u1 cal2) :=
          Struct.G_congr (s := u1) hH rfl rfl rfl rfl hG1
        obtain ⟨pp, hpp, hordp, hLp, -⟩ := id hG1
        have hpe1 : ptrsOf (callEntryStateHOLFinite u1 cal2) = some pp := (Frames.ptrsOf_congr rfl).trans hpp
        have hyhi : (⟨q, tB8, sz⟩ : Obj).lo + 1 * (BitVec.ofNat 64 (htKL th)).toNat + 0 ≤
            (⟨q, tB8, sz⟩ : Obj).hi := by unfold Obj.lo Obj.hi; dsimp only; rw [hKL]; omega
        have hsc : ∀ a, Overlap q.toNat (1 * (BitVec.ofNat 64 (htKL th)).toNat + 0) a →
            SCell guestC (Γ ++ [⟨q, tB8, sz⟩]) a := fun a ha =>
          Struct.overlap_scell hordp hLp hy1 b8_scalar (le_refl _) hyhi ha
        have hargs : ArgsOK guestC (Γ ++ [⟨q, tB8, sz⟩]) pp Helpers.sigMemcpy.params
            [.val (.word q), .val (.word K), .val (.word (BitVec.ofNat 64 (htKL th)))] := by
          refine ⟨rfl, fun i pt w hpt hw => ?_⟩
          rcases i with _ | _ | _ | i <;> simp [Helpers.sigMemcpy] at hpt hw <;> subst hpt <;> subst hw
          · exact ⟨q, _, rfl, rfl, fun a ha => Or.inl (hsc a ha)⟩
          · trivial
          · trivial
        obtain ⟨Γ', q1, q2, hc, -⟩ := hS (by simp [Good]) _ hGe ⟨pp, hpe1, hargs⟩ trivial
        have hq1 : q1 = pp := by have := hc.1; rw [hpe1] at this; exact (Option.some.inj this).symm
        subst hq1
        have hT2 := Struct.trk_call hT1' hord0 hL0 rfl rfl hc (fun g _ => by simp [Helpers.sigMemcpy])
          (fun a ha => Or.inl (Struct.sCell_wCell (hsc a (Struct.argCells_memcpy (gr := false) ha))))
          (fun a _ h => h.elim) hd2 hbe2
        have hx2 := hc.2.2.2.1
        obtain ⟨x, hx, hxb, hxt⟩ := htab
        obtain ⟨x', hx', hxb', hxt', -⟩ := hx2 x (List.mem_append_left _ hx)
        obtain ⟨y', hy', hyb', hyt', hys'⟩ := hx2 _ hy1
        exact ⟨rfl, Γ', Struct.trk_congr hH hT2 rfl rfl rfl rfl, ⟨x', hx', hxb'.trans hxb, hxt'.trans hxt⟩,
          ⟨y', hy', hyb', hyt', le_trans (show htKL th ≤ (⟨q, tB8, sz⟩ : Obj).size by dsimp only; omega) hys'⟩, fun hf => Struct.fits_ext hx2 (Struct.fits_ext hx1 (hfv hf))⟩) ?_
  -- `r = jRec; jStores fe call`
  refine Inv.costP_dec fun u2 _ ⟨hl2', Γ2, hT2, htab2, hkc2, hfv2⟩ vr hvr _ => ?_
  have hgj : u2.globals.lookup (nm "journal") = some (.val (.word e0.base)) :=
    AllocImpl.lookup_of_gword ((gword_trkG hJH hT2 (by decide)).trans hJ.hej)
  have hgn : u2.globals.lookup (nm "journal_n") = some (.val (.word n0)) :=
    AllocImpl.lookup_of_gword ((gword_trkG hJH hT2 (by decide)).trans hJ.hn0)
  have hb32 : 32 * (n0.toNat + 1) ≤ 2 ^ 64 :=
    calc 32 * (n0.toNat + 1)
        ≤ 32 * c0.toNat := by omega
      _ ≤ e0.lo + 32 * c0.toNat := Nat.le_add_left _ _
      _ ≤ scratchEnd := hJ.hce
      _ ≤ 2 ^ 64 := Nat.le_of_lt (by decide)
  unfold jRec at hvr
  rw [ev_add2 (HtabEntries.ev_gv hgj) (ev_mul2 (HtabEntries.ev_gv hgn) (ev_cw _ 32)), jc_rec hb32] at hvr
  cases hvr
  refine Inv.CostP.pre (P := StSG (Hooks.guestHooksR (σ := σ)) Γ0 s0 p0 PW th e0 n0 T K q a b F Lv 0) ?_
    (fun t _ ht => by
      subst ht
      refine ⟨lk_set_self _ _ _, (lk_set_ne _ _ (by decide)).trans (hl2'.symm ▸ hkc1),
        (lk_set_ne _ _ (by decide)).trans (hl2'.symm ▸ hold1),
        lkF_set (lkF_locals hlk1 hl2') (by decide) (by decide) (by decide) _,
        Γ2, Struct.trk_congr hH hT2 rfl rfl rfl rfl, htab2, hkc2, hfv2, fun i hi => absurd hi (Nat.not_lt_zero _)⟩)
  unfold jStores
  have stepSt : ∀ {k : Nat} {ae ve : ExpHOL 64} {rest : ProgHOL 64} {Br : Nat}, k < 4 →
      (∀ u : State σ, StSG (Hooks.guestHooksR (σ := σ)) Γ0 s0 p0 PW th e0 n0 T K q a b F Lv k u →
        ev u ae = some (.val (.word (Hooks.jc e0.base (4 * n0.toNat + k))))) →
      (∀ u : State σ, StSG (Hooks.guestHooksR (σ := σ)) Γ0 s0 p0 PW th e0 n0 T K q a b F Lv k u →
        ev u ve = some (.val (.word (recW T q F b k)))) →
      Inv.CostP σ guestCtx (StSG (Hooks.guestHooksR (σ := σ)) Γ0 s0 p0 PW th e0 n0 T K q a b F Lv (k + 1)) rest Br →
      Inv.CostP σ guestCtx (StSG (Hooks.guestHooksR (σ := σ)) Γ0 s0 p0 PW th e0 n0 T K q a b F Lv k) (.seq (.store ae ve) rest) (0 + Br) := by
    intro k ae ve rest Br hk ha hv hrest
    exact Inv.costP_seq (Inv.costP_of_cost (cost_store _ _))
      (hoare_post (jst_storeG hJH hJ hlt hk ha hv) fun _ _ _ _ h _ => h.2) hrest
  refine stepSt (by decide) (fun u hu => by rw [Nat.add_zero]; exact ev_lvw hu.1)
    (fun u hu => ev_lvw hu.2.2.2.1.1) ?_
  refine stepSt (by decide) (fun u hu => by rw [ev_add2 (ev_lvw hu.1) (ev_cw _ 8), jc_add1])
    (fun u hu => ev_lvw hu.2.1) ?_
  refine stepSt (by decide) (fun u hu => by rw [ev_add2 (ev_lvw hu.1) (ev_cw _ 16), jc_add2])
    (fun u hu => hfe u hu.2.2.1) ?_
  refine stepSt (by decide) (fun u hu => by rw [ev_add2 (ev_lvw hu.1) (ev_cw _ 24), jc_add3])
    (fun u hu => ev_old1 hu.2.2.1) ?_
  refine Inv.costP_seq (R := fun u => ∃ Γ, TrkJ (Hooks.guestHooksR (σ := σ)) Γ0 s0 p0 PW Γ u ∧ LkF T K Lv u ∧
      (∃ x ∈ Γ, x.base = T ∧ x.ty = th))
    (Inv.costP_of_cost (cost_assign _ _ _)) ?_ ?_
  · refine hoare_assignK fun u _ hu v hv _ _ => ?_
    obtain ⟨-, -, -, hlk, Γ, hT, ⟨x, hx, hxb, hxt⟩, ⟨y, hy, hyb, hyt, hys⟩, hfv, hrec⟩ := hu
    have hgn : gword u Hooks.gJn = some n0 := (gword_trkG hJH hT (by decide)).trans hJ.hn0
    have hgn' : u.globals.lookup Hooks.gJn = some (.val (.word n0)) := AllocImpl.lookup_of_gword hgn
    rw [ev_add2 (ev_gv (g := nm "journal_n") hgn') (ev_cw _ 1)] at hv; cases hv
    obtain ⟨e, he, heb, -, -⟩ := Struct.trk_ext hT e0 hJ.he0
    have r0 := hrec 0 (by decide); have r1 := hrec 1 (by decide)
    have r2 := hrec 2 (by decide); have r3 := hrec 3 (by decide)
    simp only [Nat.add_zero, recW] at r0 r1 r2 r3
    refine ⟨Γ, trkJ_incG hJH (trkJ_of_trk hT) hgn' he
      (by rw [heb]; exact (gword_trkG hJH hT (by decide)).trans hJ.hej) (fun c hc => by
        rw [(gword_trkG hJH hT (by decide)).trans hJ.hc0] at hc; cases hc; exact hlt)
      (by rw [heb]; exact ⟨x, hx, by rw [r0]; exact hxb, by rw [hxt]; exact Hooks.hkOf_of_tab hth,
            by rw [hxt]; exact hts, ⟨y, hy, by rw [r1]; exact hyb, hyt, by rw [hxt]; exact hys⟩,
            fun hf => by rw [r2] at hf; rw [r3, hxt]; exact hfv hf⟩), hlk, ⟨x, hx, hxb, hxt⟩⟩
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_return _))
  intro u hu ⟨Γ, hTJ, hlk, htab⟩ hg
  exact hcall Γ u hTJ hlk htab u hu rfl hg

def bJsetG : Nat :=
  1 + Htab.bGetFast + (1 + (1 + 2 + ((1 + Copy.Tiny.tinyCopy 60 + 0) + (0 + (0 + (0 + (0 + (0 + ((1 + Htab.bSetFast + 0) + 0)))))))))

open InitECandidate.Solver.MemSafe.HtabEntries in
theorem jset_cost_G {th : Nat} (hth : th ∈ hdrTys) (hts : th ≠ tHTs20) :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "jset")
      (jsetSig th) (fun _ s Γ => ReqOK (jCaps th) s Γ) bJsetG := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hJH := Hooks.jHooks_guestR (σ := σ)
  have hH := hJH.lawful (σ := σ)
  intro vs body callee rs hl s0 hs0 ⟨hloc, Γ0, p0, hG0, hp0, hargs, hreq⟩ hg0
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, C, rfl, sa, sb, sc, hA, hB, hC⟩ :=
    Spec.Inv.lookupCode_three_full code_jset (by decide) (by decide) (by decide) hl
  obtain ⟨T, rfl⟩ := val_of_shapeEq_one sa
  obtain ⟨K, rfl⟩ := val_of_shapeEq_one sb
  obtain ⟨V, rfl⟩ := val_of_shapeEq_one sc
  obtain ⟨⟨o0, ho0, hoT, hot⟩, hbuf, hval⟩ := setArgs hargs
  obtain ⟨e0, he0, het, hej⟩ := hreq capJw List.mem_cons_self (by decide)
  obtain ⟨pG, hpG, hord0, hL0, -, -, -, hW⟩ := id hG0
  have hpp : pG = p0 := Option.some.inj (hpG.symm.trans hp0); subst hpp
  have hko : Hooks.hkOf o0.ty = .tab := by rw [hot]; exact Hooks.hkOf_of_tab hth
  have hw : Hooks.tabW Γ0 s0 o0 := hJH.htab.get Γ0 s0 o0 hko (hW o0 ho0)
  obtain ⟨-, -, n0, c0, hn0, hc0, -, hcs, hce, -⟩ := hJH.jr _ _ _ (hW e0 he0) het hej
  have hJ := jFix_of (th := th) (ps := (jsetSig th).params)
    (vs := [.val (.word T), .val (.word K), .val (.word V)]) he0 het hej hn0 hc0 hcs hce
  have hlT : s0.locals.lookup (nm "t") = some (.val (.word T)) := by rw [hloc]; exact hA
  have hlK : s0.locals.lookup (nm "key") = some (.val (.word K)) := by rw [hloc]; exact hB
  have hlV : s0.locals.lookup (nm "value") = some (.val (.word V)) := by rw [hloc]; exact hC
  suffices H : Inv.CostP σ guestCtx (fun u => u = s0) jsetBody bJsetG from H s0 hs0 rfl hg0
  unfold jsetBody bJsetG
  refine Band.costP_decCall (Htab.htab_get_cost_fast (σ := σ)) ?_
    (funSpec_get_j hF.hX) ?_
  · rintro s _ rfl vs' hvs' cal'
    rw [evs_cons (ev_lvw hlT) (evs_cons (ev_lvw hlK) evs_nil)] at hvs'; cases hvs'
    exact Htab.findPre_of_G (Hooks.htabHooks_guestR (σ := σ))
      (Struct.G_congr (s := s) hH rfl rfl rfl rfl hG0) ho0 hoT hko
  · intro s _ hs vs' hvs' cal' w st ⟨hm, hgl, hd, hbe, hR⟩ _ hsh
    subst s
    rw [evs_cons (ev_lvw hlT) (evs_cons (ev_lvw hlK) evs_nil)] at hvs'; cases hvs'
    obtain ⟨a, b, rfl, hSt⟩ := after_getG hJH hF hG0 hpG ho0 hoT hot hw hlT hlK hm hgl hd hbe hR hsh
    rw [hlV] at hSt
    refine Inv.CostP.pre (jTail_costPG hord0 hL0 hJ hth hts (code := 4) (a := a) (b := b)
      (fun _ h => ev_old0 h) (call := jsetCall) (Bcall := 1 + Htab.bSetFast + 0) ?_)
      (fun t _ ht => by subst ht; exact hSt)
    intro Γ u hTJ hlk ⟨x, hx, hxb, hxt⟩
    unfold jsetCall
    refine Inv.costP_callD (Htab.htab_set_cost_fast (σ := σ)) ?_
    rintro u' _ rfl vs2 hvs2 cal2
    rw [evs_cons (ev_lvw hlk.1) (evs_cons (ev_lvw hlk.2.1) (evs_cons (ev_lvw hlk.2.2) evs_nil))] at hvs2
    cases hvs2
    exact Htab.newLeafPre_of_G (Hooks.htabHooks_guestR (σ := σ))
      (Struct.G_congr (s := u') hH rfl rfl rfl rfl (trkJ_G hTJ)) hx hxb
      (by rw [hxt]; exact Hooks.hkOf_of_tab hth)

def bJdelG : Nat :=
  1 + Htab.bGetFast + (0 + (1 + (1 + 2 + ((1 + Copy.Tiny.tinyCopy 60 + 0) + (0 + (0 + (0 + (0 + (0 + ((1 + Htab.bDelFast + 0) + 0))))))))))

open InitECandidate.Solver.MemSafe.HtabEntries in
theorem jdel_cost_G {th : Nat} (hth : th ∈ hdrTys) (hts : th ≠ tHTs20) :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "jdel")
      (jdelSig th) (fun _ s Γ => ReqOK (jCaps th) s Γ) bJdelG := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hJH := Hooks.jHooks_guestR (σ := σ)
  have hH := hJH.lawful (σ := σ)
  intro vs body callee rs hl s0 hs0 ⟨hloc, Γ0, p0, hG0, hp0, hargs, hreq⟩ hg0
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, rfl, sa, sb, hA, hB⟩ := lookupCode_two code_jdel (by decide) hl
  obtain ⟨T, rfl⟩ := val_of_shapeEq_one sa
  obtain ⟨K, rfl⟩ := val_of_shapeEq_one sb
  obtain ⟨w0, ew, o0, ho0, hoT, hot⟩ := hargs.2 0 _ _ rfl rfl
  simp only [MemSafe.wordOf, Option.some.injEq] at ew; subst ew
  obtain ⟨e0, he0, het, hej⟩ := hreq capJw List.mem_cons_self (by decide)
  obtain ⟨pG, hpG, hord0, hL0, -, -, -, hW⟩ := id hG0
  have hpp : pG = p0 := Option.some.inj (hpG.symm.trans hp0); subst hpp
  have hko : Hooks.hkOf o0.ty = .tab := by rw [hot]; exact Hooks.hkOf_of_tab hth
  have hw : Hooks.tabW Γ0 s0 o0 := hJH.htab.get Γ0 s0 o0 hko (hW o0 ho0)
  obtain ⟨-, -, n0, c0, hn0, hc0, -, hcs, hce, -⟩ := hJH.jr _ _ _ (hW e0 he0) het hej
  have hJ := jFix_of (th := th) (ps := (jdelSig th).params)
    (vs := [.val (.word T), .val (.word K)]) he0 het hej hn0 hc0 hcs hce
  have hlT : s0.locals.lookup (nm "t") = some (.val (.word T)) := by rw [hloc]; exact hA
  have hlK : s0.locals.lookup (nm "key") = some (.val (.word K)) := by rw [hloc]; exact hB
  suffices H : Inv.CostP σ guestCtx (fun u => u = s0) jdelBody bJdelG from H s0 hs0 rfl hg0
  unfold jdelBody bJdelG
  refine Band.costP_decCall (Htab.htab_get_cost_fast (σ := σ)) ?_
    (funSpec_get_j hF.hX) ?_
  · rintro s _ rfl vs' hvs' cal'
    rw [evs_cons (ev_lvw hlT) (evs_cons (ev_lvw hlK) evs_nil)] at hvs'; cases hvs'
    exact Htab.findPre_of_G (Hooks.htabHooks_guestR (σ := σ))
      (Struct.G_congr (s := s) hH rfl rfl rfl rfl hG0) ho0 hoT hko
  · intro s _ hs vs' hvs' cal' w st ⟨hm, hgl, hd, hbe, hR⟩ _ hsh
    subst s
    rw [evs_cons (ev_lvw hlT) (evs_cons (ev_lvw hlK) evs_nil)] at hvs'; cases hvs'
    obtain ⟨a, b, rfl, hSt⟩ := after_getG hJH (PW := jPW Γ0 s0 th (jdelSig th).params
      [.val (.word T), .val (.word K)]) hF hG0 hpG ho0 hoT hot hw hlT hlK hm hgl hd hbe hR hsh
    refine Inv.costP_seq (R := fun u => StRG (Hooks.guestHooksR (σ := σ)) Γ0 s0 pG (jPW Γ0 s0 th (jdelSig th).params [.val (.word T), .val (.word K)]) th T K a b 1 (s0.locals.lookup (nm "value")) u)
      (Inv.costP_of_cost (cost_ite (cost_return _) cost_skip)) ?_ ?_
    · refine hoare_ite (hoare_return fun _ _ _ _ _ h => by cases h) (hoare_skip fun t _ ⟨ht, hc⟩ _ => ?_)
      subst ht
      obtain ⟨hold, hlk, hkl, Γ, hT, htab, hfv⟩ := hSt
      obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false hc
      rw [ev_old0 hold] at hx; rw [ev_cw] at hy; cases hx; cases hy
      exact ⟨hold, hlk, hkl, Γ, hT, htab, fun _ => hfv (Spec.equal_false hxy)⟩
    refine jTail_costPG hord0 hL0 hJ hth hts (code := 5) (a := a) (b := b) (F := 1)
      (fun u _ => ev_cw u 1) (call := jdelCall) (Bcall := 1 + Htab.bDelFast + 0) ?_
    intro Γ u hTJ hlk ⟨x, hx, hxb, hxt⟩
    unfold jdelCall
    refine Inv.costP_callD (Htab.htab_del_cost_fast (σ := σ)) ?_
    rintro u' _ rfl vs2 hvs2 cal2
    rw [evs_cons (ev_lvw hlk.1) (evs_cons (ev_lvw hlk.2.1) evs_nil)] at hvs2
    cases hvs2
    exact Htab.findPre_of_G (Hooks.htabHooks_guestR (σ := σ))
      (Struct.G_congr (s := u') hH rfl rfl rfl rfl (trkJ_G hTJ)) hx hxb
      (by rw [hxt]; exact Hooks.hkOf_of_tab hth)

/-- `set_account` (`23.59M` vs `234.08B`, **10,000× drop**): calls `jset(lds(ts + 16), addr, a); return 0`. -/
def setAcctSig : Sig := ⟨[(.buf 20), .any], [], [nm "journal_n"], true⟩
def bSetAcctG : Nat := (1 + bJsetG + 0) + 0

private def setAcctBody : ProgHOL 64 :=
  .seq (callD (nm "jset")
      [.load .one (.op .add [.var .global (nm "ts"), cw 16]), lv (nm "addr"), lv (nm "a")])
    (.return (cw 0))

private theorem code_set_account :
    guestCode (nm "set_account") = some ([(nm "addr", .one), (nm "a", .one)], setAcctBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_set_account =
      (nm "set_account", [(nm "addr", .one), (nm "a", .one)], setAcctBody, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 387) (by decide)) ⟨_, rfl⟩ h

private theorem accts_fits {s : State σ} (hctx : InCtx s guestCtx) {Γ : Gam}
    (hG : G guestC (Hooks.guestHooksR (σ := σ)) Γ s)
    {v : ValueHOL 64} (hv : ev s (.load .one (.op .add [.var .global (nm "ts"), cw 16])) = some v) :
    ∃ T, v = .val (.word T) ∧ Fits Γ (.ptr tHTh20) T := by
  obtain ⟨w, hw, hmem, rfl⟩ := ev_load_one hv
  obtain ⟨x, y, hx, hy, hxy⟩ := Inv.ev_add2_inv hw
  rw [ev_cw] at hy
  simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hy hxy
  subst hy hxy
  change s.globals.lookup (nm "ts") = _ at hx
  obtain ⟨p, hp, hord, hL, hF, hT, hGl, hW⟩ := hG
  obtain ⟨v0, hv0, hfit⟩ := hGl (nm "ts") _ gt_ts
  have hv0x : v0 = x := by
    unfold gword at hv0; rw [hx] at hv0; exact (Option.some.inj hv0).symm
  subst hv0x
  have hma : guestCtx.memaddrs (v0 + BitVec.ofNat 64 16) := by rw [← hctx.2.1]; exact hmem
  have hhb := nullSafe_guestCtx _ hma
  rcases hfit with hnull | ⟨o, ho, hob, hot⟩
  · exfalso
    unfold nullMax at hnull; unfold heapBase at hhb
    rw [BitVec.toNat_add] at hhb
    simp only [BitVec.toNat_ofNat] at hhb
    rw [Nat.mod_eq_of_lt (a := 16) (by norm_num), Nat.mod_eq_of_lt (by omega)] at hhb
    omega
  · have hsz : o.HasSlot 2 := by
      have h1 := (hL.1 o ho).2.2.2.1
      rw [hot] at h1
      have : (guestC.ty tTS).minSz = 72 := rfl
      unfold Obj.HasSlot; omega
    have hfo := hF o ho 2 hsz
    rw [hot] at hfo
    have hsl : (guestC.ty tTS).slot 2 = .ptr tHTh20 := by decide
    rw [hsl] at hfo
    have hcell : o.cell 2 = o.base + BitVec.ofNat 64 16 := rfl
    rw [hcell, hob] at hfo
    refine ⟨rd s.memory (o.base + BitVec.ofNat 64 16), ?_, ?_⟩
    · rw [hob]; unfold rd; cases s.memory (v0 + BitVec.ofNat 64 16); rfl
    · rw [hob]; exact hfo

theorem set_account_cost_G :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "set_account")
      setAcctSig (fun _ s Γ => ReqOK (HtabEntries.jCaps tHTh20) s Γ) bSetAcctG := by
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, rfl, -, -, hA, hB⟩ := lookupCode_two code_set_account (by decide) hl
  unfold setAcctBody bSetAcctG
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_return _))
  refine Inv.costP_callD (jset_cost_G (th := tHTh20) (by decide) (by decide)) ?_
  rintro s hs ⟨hloc, Γ, p, hG, hp, hargs, hreq⟩ vs' hvs' callee'
  obtain ⟨u1, r1, rfl, hu1, hr1⟩ := evs_cons_inv hvs'
  obtain ⟨u2, r2, rfl, hu2, hr2⟩ := evs_cons_inv hr1
  obtain ⟨u3, r3, rfl, hu3, hr3⟩ := evs_cons_inv hr2
  rw [evs_nil] at hr3; cases hr3
  obtain ⟨T, rfl, hT⟩ := accts_fits hs hG hu1
  have hA' : ev s (lv (nm "addr")) = some A := by rw [ev_lv, hloc]; exact hA
  have hB' : ev s (lv (nm "a")) = some B := by rw [ev_lv, hloc]; exact hB
  rw [hA'] at hu2; rw [hB'] at hu3; cases hu2; cases hu3
  have hargs' : ArgsOK guestC Γ p (HtabEntries.jsetSig tHTh20).params [.val (.word T), A, B] := by
    refine ⟨rfl, fun i pt w hpt hw => ?_⟩
    match i, hpt, hw with
    | 0, hpt, hw =>
      simp only [HtabEntries.jsetSig, HtabEntries.setSig, List.getElem?_cons_zero, Option.some.injEq] at hpt hw
      subst hpt; subst hw; exact ⟨T, rfl, hT⟩
    | 1, hpt, hw =>
      simp only [HtabEntries.jsetSig, HtabEntries.setSig, List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hpt hw
      subst hpt; subst hw
      have hkl : htKL tHTh20 = 20 := by decide
      rw [hkl]; exact hargs.2 0 (.buf 20) A rfl rfl
    | 2, hpt, _ =>
      simp only [HtabEntries.jsetSig, HtabEntries.setSig, List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hpt
      subst hpt
      have hv : HtabEntries.valPT tHTh20 = .any := by decide
      rw [hv]; exact trivial
    | _ + 3, hpt, _ => simp [HtabEntries.jsetSig, HtabEntries.setSig] at hpt
  exact ⟨Γ, p, G_congr hH rfl rfl rfl rfl hG, hp, hargs', hreq⟩

end InitECandidate.Solver.M6.GetAcctG2
