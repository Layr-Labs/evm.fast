import InitECandidate.Solver.M6.CfFast65536
import InitECandidate.Solver.MemSafe.Sc.GcEnv

/-!
# Account costs in the first builder loop

Reprice the two stages of the checked account-index walk of M6.GetAcctG2
using the short trie path bound already available in M6.CfFast65536.
The caller supplies Bal.RprPre, which admits arbitrary keys.
Retain the get and set proofs under G.
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Tight2.BuilderAccounts
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.M6
open InitECandidate.Solver.M6.GetAcctG
open InitECandidate.Solver.Band3.WsShortFastG

variable {σ : Type}

def bGptaG : Nat :=
  1 + Htab.bGetFast + (0 + ((1 + bRpsrG + 0) + (1 + M6.CfFast65536.gaoPM6 + 0)))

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
      (Inv.costP_callD M6.GetAcctG2.rpsr_cost_any fun t _ ht vs2 hvs2 cal2 => by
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
    refine Band.costP_decCall M6.CfFast65536.gao_cost_m6 ?_ (funSpec_true _)
      (fun _ _ _ _ _ _ _ _ _ _ _ => Inv.costP_of_cost (cost_return _))
    rintro t _ ⟨Γ', hGt⟩ vs2 hvs2 cal2
    obtain ⟨pt, hpt, -⟩ := id hGt
    exact ⟨Γ', pt, Struct.G_congr (s := t) hH rfl rfl rfl rfl hGt, (Frames.ptrsOf_congr rfl).trans hpt⟩

/-! ## 5. `idx_start_account` under `G` and `Bal.IaPre` -/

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
  have hStle : CalleeCost σ guestCtx (nm "st_le64") 2 := Wire.calleeCost_guest (f := nm "st_le64") (B := 2) rfl
  have hAlloc : CalleeCost σ guestCtx (nm "alloc") 2 := CompactCostReplay.accepted (f := nm "alloc") (B := 2) (by decide_cbv)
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


/-! The initial equality in get_code compares two 32-byte hashes.
The signature and postcondition of memeq stay unchanged. -/

private def gcTbl : CPriceTbl :=
  ⟨[(nm "sk_make", Htab.bSkMakeFast)],
   [(nm "ws_get_code", Tight2.WsGetCodeFast.bWsGetCodeFast)], []⟩

private theorem gcTbl_sound : CPriceTblSound σ gcTbl where
  hu f B h := by
    simp only [gcTbl, List.mem_singleton] at h
    cases h; exact Htab.sk_make_cost_fast
  hw f B h := by
    simp only [gcTbl, List.mem_singleton] at h
    cases h; exact Tight2.WsGetCodeFast.ws_get_code_cost_G
  hc _ _ _ _ h := by simp [gcTbl] at h

private def gcCheck : CEnv := ⟨upg guestC gcCaps, miniTab, gcSig, gcCaps⟩

private def gcTail : Nat :=
  0 + (1 + Htab.bGetFast + (0 + ((1 + Htab.bGetFast + 0) +
    (0 + (1 + Htab.bSkMakeFast + ((1 + Htab.bSetFast + 0) + (1 + Tight2.WsGetCodeFast.bWsGetCodeFast + 0)))))))

def bGcG32 : Nat := 1 + Copy.Tiny.tinyCopy 32 + gcTail

private theorem gcTail_price :
    costChk gcCheck gcTbl Sc.Bm (.seq Sc.gcIte1 Sc.gcB2) = some gcTail := by
  decide +kernel

private theorem gcBody_cost {a : Act σ} (ha : ActOK a guestCtx)
    (hE : gcCheck.C = a.C) (hT : CTabSound σ guestCtx a.Cb a.H gcCheck.tab)
    (hsg : gcCheck.sg = a.sg) (hcE : gcCheck.caps = a.caps)
    (hCb : a.Cb = guestC) (hHa : a.H = Hooks.guestHooksR (σ := σ))
    (Γ : Gam) (Θ : List (BitVec 64 × Nat)) :
    Inv.CostP σ guestCtx (IG a Sc.Bi Γ Θ) Sc.gcBody bGcG32 := by
  have hfs : findSig gcCheck Sc.Bi (nm "memeq")
      (Sc.argsGMe.map (aev gcCheck.C Sc.Bi chkFuel)) = some Sc.sgGMe := by decide +kernel
  obtain ⟨cs, hmem, -, -, -, hcs⟩ := findSig_spec hfs
  have hfS := summ_funSpec (hT _ _ cs hmem)
  unfold Sc.gcBody bGcG32
  refine Band.costP_decCall (Copy.Tiny.memeq_tiny (M := 32) (by decide)) ?_ hfS ?_
  · intro s _ _ vs hvs _
    obtain ⟨_, r1, rfl, -, hr1⟩ := evs_cons_inv hvs
    obtain ⟨_, r2, rfl, -, hr2⟩ := evs_cons_inv hr1
    obtain ⟨_, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
    rw [evs_nil] at hr3; cases hr3
    rw [ev_cw] at ha3; cases ha3
    exact ⟨BitVec.ofNat 64 32, rfl, by decide⟩
  intro s hs hig vs hvs callee v st hR hst hsh
  obtain ⟨p, hh, ht, hl⟩ := hig
  obtain ⟨Γ', q', hext, hh', ht', hm, hret⟩ :=
    call_core ha hE hsg hh ht hl hs hfs hvs hcs hcE hR (by simp [Good]) (by simp [Abortive])
  obtain ⟨hlen, hvok⟩ := evs_aev hh.1 hl (ns_of ha hs) _ vs hvs
  have hav := avs_vok (C := a.C) hlen hvok
  rw [← hE] at hav
  have hh2 := heap_congr (s := st) (t := { st with locals := s.locals }) ha.hH rfl rfl rfl rfl hh'
  obtain ⟨Θ1, -, hig1⟩ := bindRes_sound ha.hH hh2 ht' (locals_ext hext hl)
    (heap_ord hh) hh.2.2.1 hm (hret v rfl) hav hsh (nm "eq")
  refine (costChk_sound ha hE hT hsg hcE (winSpecs_guest guestCtx_code)
    hCb hHa gcTbl_sound _ _ _ gcTail_price Γ' Θ1).pre ?_
  rintro t - rfl
  exact hig1

theorem get_code_cost_G32 :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "get_code")
      gcSig (fun _ s Γ => ReqOK gcCaps s Γ) bGcG32 := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hcode : guestCtx.code.lookup (nm "get_code") =
      some (Sc.gcParams, Sc.gcBody, .comb [.one, .one]) := by
    rw [guestCtx_code]; exact Sc.code_gc
  intro vs body callee rs hl
  obtain ⟨rfl, -, hvl, hbind⟩ := lookupCode_gen hcode hl
  rintro s hs ⟨hloc, Γ, p, hG, hps, hargs, hreq⟩ hgood
  obtain ⟨ha, hh⟩ := act_entry hF.hH hF.hC hF.hal hF.hAC hF.hNS gcCaps_ok hG hps hargs hreq
  obtain ⟨Θ, hig⟩ := init_ig (a := actOf guestC (Hooks.guestHooksR (σ := σ)) gcSig gcCaps vs s Γ p)
    hF.hH hh Sc.gcParams rfl hvl hargs
    (fun i hi hv => by rw [hloc]; exact hbind i hi hv) 0 ⟨[], []⟩ []
    (Nat.zero_le _) ⟨rfl, fun k td hk => by simp at hk⟩ (fun x av hx => by simp at hx)
  simp only [List.drop_zero] at hig
  exact gcBody_cost ha rfl miniTab_sound rfl rfl rfl rfl Γ Θ s hs hig hgood

end InitECandidate.Solver.Tight2.BuilderAccounts
