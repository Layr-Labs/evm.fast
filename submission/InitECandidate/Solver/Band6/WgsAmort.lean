import InitECandidate.Solver.Band6.KeepStCntBal
import InitECandidate.Solver.Band6.UbC3
import InitECandidate.Solver.Band3.WsShortFastG
import InitECandidate.Solver.Walk.HFind23
import InitECandidate.Solver.Walk.HtabSet3
import InitECandidate.Solver.Copy.Tiny
import InitECandidate.Solver.Copy.MemeqTiny
import InitECandidate.Solver.Htab.FastG
import InitECandidate.Solver.BalR.RemoveG
import InitECandidate.Solver.Band6.AswG
import InitECandidate.Solver.Band6.IsRecG
import InitECandidate.Solver.Band6.RprG
import InitECandidate.Solver.Band6.StorG
import InitECandidate.Solver.MemSafe.Dn.Final
import InitECandidate.Solver.MemSafe.Bal.GetPreStor
import InitECandidate.Solver.MemSafe.Bal.IdxStor

/-!
# Amortized `ws_get_storage` → `get_pre_tx_storage` → `idx_start_storage` → `ubInnerRest` (`Band6/WgsAmort.lean`)

Lifts `Wit.WstAmort.wst_amort` (`bWstAmort = 224,412,041,489` vs `Wit.wstB = 6.208e16`) up through:
- `ws_get_storage` (`wgs_amort`, `bWgsAmort ≈ 5.76e14` vs `wgsB = 6.266e16`)
- `get_pre_tx_storage` (`gpts_amort`, `bGptsAmort ≈ 5.77e14` vs `gptsB = 6.266e16`)
- `idx_start_storage` (`isk_amort`, `bIskAmort ≈ 5.83e14` vs `isB = 6.267e16`)
- `ubInnerRest` (`ir_amort`, `bIR = 1.779e13`)
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Band6.WgsAmort
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Spec.Inv
open InitECandidate.Solver.MemSafe hiding Mem rd InR ModifiesOnly
open InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Hooks
open InitECandidate.Solver.MemSafe.HtabEntries
open InitECandidate.Solver.MemSafe.Bal
open InitECandidate.Solver.Wit.WstAmort
open InitECandidate.Solver.Band6.KeepStCnt

variable {σ : Type}

/-! ## 1. General `KeepStCnt` → `AmortCostP` / `AmortCalleeCostP` adapters -/

theorem amort_of_cost_keepStCnt {P : State σ → Prop} {p : ProgHOL 64} {B : Nat}
    (hc : Inv.CostP σ guestCtx P p B)
    (hk : ∀ s, InCtx s guestCtx → P s → Good (evaluateHOLFiniteState s p).1 →
      IsNorm (evaluateHOLFiniteState s p).1 → KeepStCnt s (evaluateHOLFiniteState s p).2) :
    AmortCostP σ guestCtx P p B B :=
  amort_of_cost_keep hc (fun s hs hP hg hN => by rw [keepStCnt_stCnt (hk s hs hP hg hN)])

theorem amortCallee_of_cost_keepStCnt {f : MlS}
    {Pre PreC : List (ValueHOL 64) → State σ → Prop} {B : Nat}
    (hc : Inv.CalleeCostP σ guestCtx f PreC B)
    (hsub : ∀ vs s, Pre vs s → PreC vs s)
    (hk : FunSpec σ guestCtx f (fun vs s r t =>
      Pre vs s → ∀ v, r = .returned v → KeepStCnt s t)) :
    AmortCalleeCostP σ guestCtx f Pre B B := by
  intro vs body callee rs hlk s hs ⟨hloc, hpre, hne⟩ hg
  have hc1 := hc vs body callee rs hlk s hs ⟨hloc, hsub vs s hpre⟩ hg
  refine ⟨fun hN => ?_, fun _ => by omega⟩
  rcases hN with hnone | ⟨v, hv⟩
  · exact absurd hnone hne
  · have hkv := hk vs body callee rs hlk s hs hloc (.returned v) hv hpre v rfl
    unfold wstPot; rw [keepStCnt_stCnt hkv]; omega

theorem amort_guard_return {P : State σ → Prop} {c e : ExpHOL 64} {k : ProgHOL 64} {Bn Ba : Nat}
    (hk : AmortCostP σ guestCtx P k Bn Ba) :
    AmortCostP σ guestCtx P (.seq (.ite c (.return e) .skip) k) Bn Ba := by
  have h0 : AmortCostP σ guestCtx P (.ite c (.return e) .skip) 0 0 :=
    (amort_ite amort_return amort_skip).mono (by decide) (by decide)
  have hR : Hoare σ guestCtx P (.ite c (.return e) .skip) (fun r t => r = none → P t) := by
    refine hoare_ite ?_ ?_
    · refine hoare_return fun _ _ _ _ _ h => by cases h
    · refine hoare_skip fun _ _ h _ => h.1
  exact (amort_seq h0 hR hk).mono (by omega) (by omega)

/-- Structural non-`none` completion helper for suffixes ending in `.return`. -/
private theorem ne_none_return {e : ExpHOL 64} :
    Hoare σ guestCtx (fun _ => True) (.return e) (fun r _ => r ≠ none) :=
  hoare_return fun _ _ _ _ _ => by simp

private theorem ne_none_seq {a b : ProgHOL 64}
    (hb : Hoare σ guestCtx (fun _ => True) b (fun r _ => r ≠ none)) :
    Hoare σ guestCtx (fun _ => True) (.seq a b) (fun r _ => r ≠ none) :=
  hoare_seq (R := fun r _ => r = none ∨ r ≠ none)
    (fun _ _ _ _ => Classical.em _)
    (fun _ _ _ hr _ _ => hr)
    (hoare_pre hb (fun _ _ _ => trivial))

private theorem ne_none_decCall {x : MlS} {sh : ShapeHOL} {f : MlS} {args : List (ExpHOL 64)}
    {k : ProgHOL 64} (hk : Hoare σ guestCtx (fun _ => True) k (fun r _ => r ≠ none)) :
    Hoare σ guestCtx (fun _ => True) (.decCall x sh f args k) (fun r _ => r ≠ none) :=
  Mpt.Leaves.hoare_decCallL (funSpec_true _) (fun _ _ _ h => h)
    (fun _ _ _ _ _ _ _ _ _ _ _ => hoare_pre hk (fun _ _ _ => trivial))

private theorem wgsSuf_ne_none :
    Hoare σ guestCtx (fun _ => True) Band3.wgsSuf (fun r _ => r ≠ none) := by
  unfold Band3.wgsSuf
  exact ne_none_decCall (ne_none_decCall (ne_none_seq (ne_none_decCall
    (ne_none_seq (ne_none_seq (ne_none_decCall (ne_none_seq (ne_none_seq
      (ne_none_decCall ne_none_return)))))))))

private theorem isSuf_ne_none :
    Hoare σ guestCtx (fun _ => True) Band5.isSuf (fun r _ => r ≠ none) := by
  unfold Band5.isSuf
  exact ne_none_decCall (ne_none_seq (ne_none_seq (ne_none_seq (ne_none_seq
    (ne_none_seq ne_none_return)))))

/-! ## 2. `RootObj` and `WstAmortPre` from `LocW` -/

/-- A 32-byte key lying inside a `tB32` or `tVAL` object of `Γ`. -/
def RootObj (Γ : Gam) (R : BitVec 64) : Prop :=
  ∃ o ∈ Γ, o.lo ≤ R.toNat ∧ R.toNat + 32 ≤ o.hi ∧ (o.ty = tB32 ∨ o.ty = tVAL)

theorem rootObj_ext {Γ Γ' : Gam} (hext : Ext Γ Γ') {R : BitVec 64} (h : RootObj Γ R) :
    RootObj Γ' R := by
  obtain ⟨o, ho, h1, h2, hty⟩ := h
  obtain ⟨o', ho', hb, ht, hsz⟩ := hext o ho
  refine ⟨o', ho', ?_, ?_, ?_⟩
  · unfold Obj.lo at h1 ⊢; rw [hb]; exact h1
  · unfold Obj.hi at h2 ⊢; rw [hb]; omega
  · rw [ht]; exact hty

theorem rootObj_of_locW {Γ Γ' : Gam} {s t : State σ} {q : Ptrs}
    (hGs : G guestC (guestHooksR (σ := σ)) Γ s) (hext : Ext Γ Γ')
    (hGt : G guestC (guestHooksR (σ := σ)) Γ' t) (hq : ptrsOf t = some q)
    (hns : ∀ x, s.memaddrs x → heapBase ≤ x.toNat) {w : BitVec 64}
    (hl : MemSafe.St2.LocW s t w) : RootObj Γ' w := by
  have hS := MemSafe.Dn.staged_of_tv (σ := σ) MemSafe.Dn.vty_tVAL MemSafe.Dn.nval_tVAL
  have hroot : ∀ wp, gword s (nm "ws") = some wp → s.memaddrs (wp + 24) →
      Spec.Mpt.NullOrNd (Band.NdOf Γ) (MemSafe.rd s.memory (wp + 24)) := by
    intro wp hwp hm
    obtain ⟨p0, hp0, hord, hL, -, -, hGl, -⟩ := id hGs
    obtain ⟨v, hv, hf⟩ := hGl (nm "ws") _ hS.hGT
    rw [hwp] at hv; cases hv
    rcases hf with hnull | ⟨o, ho, hb, ht⟩
    · exfalso
      have h1 := hns _ hm
      have h2 : (wp + 24).toNat = wp.toNat + 24 := by
        have := wp.isLt; unfold nullMax at hnull
        exact Spec.Inv.add_ofNat_toNat (B := wp) (j := 24) (by omega)
      unfold nullMax at hnull; unfold heapBase at h1; omega
    · have := hS.hWS24 Γ s hGs o ho ht
      rw [hb] at this
      exact Band.nullOrNd_of_fits this
  have hPrem : MemSafe.St2.NdPrem s (Band.NdOf Γ) := by
    refine ⟨Band.ndClosed_of_G hGs, hroot, ?_, MemSafe.St2.nibSep_of_G hGs⟩
    obtain ⟨p, hp, -⟩ := id hGs
    exact ⟨p, hp, Band4.trieOK_of_nval hGs hS.hV (hS.hNV Γ s hGs) hp,
      fun n vp vl hn hv => MemSafe.St2.vIn_bd hS.hV hGs hp (MemSafe.St2.valOf_vIn hS hGs hn hv)⟩
  rcases hl (Band.NdOf Γ) hPrem with h | ⟨n, vp, vl, hn, hv, h1, h2⟩
  · obtain ⟨q', hq', -, hLt, -, -, hGlt, -⟩ := id hGt
    rw [hq] at hq'; cases hq'
    obtain ⟨v, hv', x, hx, hxb, hxt⟩ := hGlt (nm "empty_trie_root") _ Types.gt_empty_trie_root
    rw [h] at hv'; cases hv'
    have hmin := (hLt.1 x hx).2.2.2.1
    rw [hxt] at hmin
    have h32 : 32 ≤ (guestC.ty tB32).minSz := by decide
    refine ⟨x, hx, ?_, ?_, Or.inl hxt⟩
    · unfold Obj.lo; rw [hxb]
    · unfold Obj.hi; rw [hxb]; omega
  · have hvIn := Band4.vIn_ext hext (MemSafe.St2.valOf_vIn hS hGs hn hv)
    rcases hvIn with hvl0 | ⟨x, hx, hxt, hx1, hx2⟩
    · exfalso; rw [hvl0] at h2; simp at h2; omega
    · exact ⟨x, hx, le_trans hx1 h1, le_trans h2 hx2, Or.inr hxt⟩

theorem wstAmortPre_of_rootObj {Γ : Gam} {p : Ptrs} {s : State σ} {R : BitVec 64}
    (hG : G guestC (guestHooksR (σ := σ)) Γ s) (hp : ptrsOf s = some p)
    (hR : RootObj Γ R) : WstAmortPre [.val (.word R)] s := by
  obtain ⟨p', hp', hord, hL, -⟩ := id hG
  rw [hp] at hp'; cases hp'
  obtain ⟨o, ho, h1, h2, hty⟩ := hR
  have hsc : ∀ k, (guestC.ty o.ty).slot k = .scalar := fun k => by
    rcases hty with h | h
    · rw [h]; show Types.b32Ty.slot k = .scalar; unfold TyD.slot; simp [Types.b32Ty]
    · rw [h]; exact MemSafe.Dn.vty_tVAL.scalar k
  have hbuf : BufOK guestC Γ p R.toNat 32 := Struct.bufOK_obj hord hL ho hsc h1 h2
  refine ⟨Γ, p, R, rfl, hG, hp, hbuf, fun a hov => ?_⟩
  obtain ⟨ha8, ha1, ha2⟩ := hov
  have ho8 := (hL.1 o ho).1
  have hsz8 := (hL.1 o ho).2.1
  have hreg : (guestC.ty o.ty).region = .heap := by
    rcases hty with h | h <;> [rw [h]; rw [h]] <;> decide
  have hnn : o.ty ∉ [tNHASHED, tNLEAF, tNEXT, tNBRANCH] := by
    rcases hty with h | h <;> [rw [h]; rw [h]] <;> decide
  exact ⟨o, ho, by unfold Obj.lo at *; omega, by unfold Obj.hi at *; omega, hreg, hnn⟩

/-! ## 3. Amortized `ws_get_storage` (`wgs_amort`) -/

def WgsAmortPre (vs : List (ValueHOL 64)) (s : State σ) : Prop :=
  ∃ Γ p A K, vs = [.val (.word A), .val (.word K)] ∧
    G guestC (guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p

def bWgsAmort : Nat :=
  1 + Band3.WsShortFastG.rootPFastG + (1 + Copy.Tiny.tinyCopy 32 + (1 + bWstAmort + Band3.WsShortFastG.wgsSufBFast))

private theorem bWgsAmort_le : bWgsAmort ≤ Band3.wgsB := by decide +kernel

theorem wgs_amort :
    AmortCalleeCostP σ guestCtx (nm "ws_get_storage") WgsAmortPre bWgsAmort Band3.wgsB := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hH := hF.hH
  have hS := MemSafe.Dn.staged_of_tv (σ := σ) MemSafe.Dn.vty_tVAL MemSafe.Dn.nval_tVAL
  have hRootAm : AmortCalleeCostP σ guestCtx (nm "ws_storage_root_of")
      (fun _ s => ∃ Γ p, G guestC (guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p)
      Band3.WsShortFastG.rootPFastG Band3.WsShortFastG.rootPFastG :=
    amortCallee_of_cost_keepStCnt
      (Band3.WsShortFastG.root_cost_G (σ := σ))
      (fun _ _ h => h)
      (FunSpec.mono wsr_keep_stCnt fun _ _ _ _ h ⟨Γ, p, hG, hp⟩ v hv => h Γ p hG hp v hv)
  have hMemeqAm : AmortCalleeCostP σ guestCtx (nm "memeq") (Copy.Tiny.CopyPreM 32)
      (Copy.Tiny.tinyCopy 32) (Copy.Tiny.tinyCopy 32) :=
    amortCallee_of_cost_keepStCnt
      (Copy.Tiny.memeq_tiny (M := 32) (by decide))
      (fun _ _ h => h)
      (FunSpec.mono (pure_keep_stCnt (by decide_cbv)) fun _ _ _ _ h _ _ _ => h)
  have hWstSum : CSumm σ guestCtx guestC (guestHooksR (σ := σ)) (nm "ws_storage_trie")
      MemSafe.Stor.storWstBufSig MemSafe.Stor.storWstCaps :=
    MemSafe.Dn.csumm_wst_buf_G MemSafe.Types.gt_ws MemSafe.Dn.cfg_hWS4
  intro vs body callee rs hlk
  rw [guestCtx_code] at hlk
  obtain ⟨rfl, -, A, K, rfl, -, -, hA, hK⟩ := lookupCode_two Band3.code_wgs (by decide) hlk
  intro s0 hs0 ⟨hloc, ⟨Γ0, p0, A', K', hvs, hG0, hp0⟩, _⟩ hg0
  simp only [List.cons.injEq, and_true] at hvs
  rcases hvs with ⟨hAeq, hKeq⟩; subst hAeq; subst hKeq
  have hkey0 : s0.locals.lookup (nm "key") = some (.val (.word K')) := by rw [hloc]; exact hK
  have main : AmortCostP σ guestCtx
      (fun s => s.locals.lookup (nm "key") = some (.val (.word K')) ∧
        ∃ Γ p, G guestC (guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p)
      Band3.wgsBody bWgsAmort Band3.wgsB := by
    unfold Band3.wgsBody
    refine AmortCostP.mono (Bn := 1 + Band3.WsShortFastG.rootPFastG + (1 + Copy.Tiny.tinyCopy 32 + (1 + bWstAmort + Band3.WsShortFastG.wgsSufBFast)))
      (Ba := max (1 + Band3.WsShortFastG.rootPFastG) (1 + Band3.WsShortFastG.rootPFastG + max (1 + Copy.Tiny.tinyCopy 32)
        (1 + Copy.Tiny.tinyCopy 32 + max (1 + Wit.wstB) (1 + bWstAmort + Band3.WsShortFastG.wgsSufBFast)))) ?_
      (by decide +kernel) (by decide +kernel)
    refine amort_decCall hRootAm
      (fun s _ ⟨_, Γ, p, hG, hp⟩ _ _ cal =>
        ⟨Γ, p, Struct.G_congr (s := s) hH rfl rfl rfl rfl hG, (Frames.ptrsOf_congr rfl).trans hp⟩)
      ((MemSafe.summ_funSpec Band3.cs_root).and MemSafe.Loc.rootLoc'_of_leaf_dec)
      ?_
    intro s hs ⟨hkey, Γ, p, hG, hp⟩ vs1 hvs1 cal1 v1 st1 ⟨hSum1, hLoc1⟩ hsh1
    obtain ⟨R, rfl⟩ := val_of_shape1 hsh1
    have hGe1 : G guestC (guestHooksR (σ := σ)) Γ (callEntryStateHOLFinite s cal1) :=
      Struct.G_congr (s := s) hH rfl rfl rfl rfl hG
    have hpe1 : ptrsOf (callEntryStateHOLFinite s cal1) = some p := (Frames.ptrsOf_congr rfl).trans hp
    obtain ⟨q1, hq1, hord1, -⟩ := id hGe1
    rw [hpe1] at hq1; cases hq1
    have hargs1 : ArgsOK guestC Γ p (⟨[.any], [], [], false⟩ : Sig).params vs1 :=
      Band3.hargs_any (by simp) rfl hvs1
    obtain ⟨Γ1, q1', p1, hc1, -⟩ := hSum1 (by simp [Good]) (by simp [Abortive]) Γ hGe1 ⟨p, hpe1, hargs1⟩
      (fun c hc => by cases hc)
    have hG1 := hc1.2.2.2.2.2.1
    have hp1 := hc1.2.1
    have hRSe : MemSafe.Loc.RootSep (callEntryStateHOLFinite s cal1) p :=
      MemSafe.Loc.rootSep_of_G hS MemSafe.Dn.cfg_hWSz hGe1 hpe1 (fun x hx => hF.hNS x (hs.2.1 ▸ hx))
    have hLW := hLoc1 p hpe1 hord1 hRSe R rfl (MemSafe.Loc.gwg_of_G hG1)
    have hRO1 : RootObj Γ1 R :=
      rootObj_of_locW hGe1 hc1.2.2.2.1 hG1 hp1 (fun x hx => hF.hNS x (hs.2.1 ▸ hx)) hLW
    set u1 := setVarHOLFinite (nm "root") (.val (.word R)) { st1 with locals := s.locals } with hu1
    have hG_u1 : G guestC (guestHooksR (σ := σ)) Γ1 u1 := Struct.G_congr (s := st1) hH rfl rfl rfl rfl hG1
    have hp_u1 : ptrsOf u1 = some p1 := (Frames.ptrsOf_congr rfl).trans hp1
    have hkey1 : u1.locals.lookup (nm "key") = some (.val (.word K')) :=
      (lk_set_ne _ _ (by decide)).trans hkey
    have hroot1 : u1.locals.lookup (nm "root") = some (.val (.word R)) := lk_set_self _ _ _
    -- Step 2: `eq := memeq(root, empty_trie_root, 32)`
    refine amort_decCall hMemeqAm (fun u _ hu_eq vs2 hvs2 _ => by
        rcases hu_eq.symm with rfl
        obtain ⟨a1, r1, rfl, -, h1⟩ := evs_cons_inv hvs2
        obtain ⟨a2, r2, rfl, -, h2⟩ := evs_cons_inv h1
        obtain ⟨a3, r3, rfl, h3, h4⟩ := evs_cons_inv h2
        rw [evs_nil] at h4; cases h4
        rw [ev_cw] at h3; cases h3
        exact ⟨BitVec.ofNat 64 32, rfl, by decide⟩)
      (MemSafe.summ_funSpec Band3.cs_memeq) ?_
    intro u hu hu_eq vs2 hvs2 cal2 v2 st2 hSum2 _
    rcases hu_eq.symm with rfl
    have hGe2 : G guestC (guestHooksR (σ := σ)) Γ1 (callEntryStateHOLFinite u1 cal2) :=
      Struct.G_congr (s := u1) hH rfl rfl rfl rfl hG_u1
    have hpe2 : ptrsOf (callEntryStateHOLFinite u1 cal2) = some p1 := (Frames.ptrsOf_congr rfl).trans hp_u1
    have hargs2 : ArgsOK guestC Γ1 p1 (⟨[.any, .any, .any], [], [], false⟩ : Sig).params vs2 :=
      Band3.hargs_any (by simp) rfl hvs2
    obtain ⟨Γ2, q2', p2, hc2, -⟩ := hSum2 (by simp [Good]) (by simp [Abortive]) Γ1 hGe2 ⟨p1, hpe2, hargs2⟩
      (fun c hc => by cases hc)
    have hG2 := hc2.2.2.2.2.2.1
    have hp2 := hc2.2.1
    have hRO2 : RootObj Γ2 R := rootObj_ext hc2.2.2.2.1 hRO1
    set u2 := setVarHOLFinite (nm "eq") v2 { st2 with locals := u1.locals } with hu2
    have hG_u2 : G guestC (guestHooksR (σ := σ)) Γ2 u2 := Struct.G_congr (s := st2) hH rfl rfl rfl rfl hG2
    have hp_u2 : ptrsOf u2 = some p2 := (Frames.ptrsOf_congr rfl).trans hp2
    have hkey2 : u2.locals.lookup (nm "key") = some (.val (.word K')) :=
      (lk_set_ne _ _ (by decide)).trans hkey1
    have hroot2 : u2.locals.lookup (nm "root") = some (.val (.word R)) :=
      (lk_set_ne _ _ (by decide)).trans hroot1
    -- Step 3: guard `if eq != 0 { return zero4 }` + `node := ws_storage_trie(root); wgsSuf`
    refine amort_guard_return ?_
    refine amort_decCall (Wit.WstAmort.wst_amort (σ := σ)) ?_ (MemSafe.summ_funSpec hWstSum) ?_
    · intro u _ hu_eq vs3 hvs3 cal3
      rcases hu_eq.symm with rfl
      rw [evs_cons (lp_ev_lv hroot2) evs_nil] at hvs3; cases hvs3
      exact wstAmortPre_of_rootObj (Struct.G_congr (s := u2) hH rfl rfl rfl rfl hG_u2)
        ((Frames.ptrsOf_congr rfl).trans hp_u2) hRO2
    · intro u _ hu_eq vs3 hvs3 cal3 v3 st3 hSum3 _
      rcases hu_eq.symm with rfl
      rw [evs_cons (lp_ev_lv hroot2) evs_nil] at hvs3; cases hvs3
      have hGe3 : G guestC (guestHooksR (σ := σ)) Γ2 (callEntryStateHOLFinite u2 cal3) :=
        Struct.G_congr (s := u2) hH rfl rfl rfl rfl hG_u2
      have hpe3 : ptrsOf (callEntryStateHOLFinite u2 cal3) = some p2 := (Frames.ptrsOf_congr rfl).trans hp_u2
      have hWstPre3 := wstAmortPre_of_rootObj hGe3 hpe3 hRO2
      obtain ⟨Γ2', p2', R', hvsR, hG2', hp2', hbuf3, -⟩ := hWstPre3
      simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvsR
      subst hvsR
      have hargs3 : ArgsOK guestC Γ2' p2' MemSafe.Stor.storWstBufSig.params [.val (.word R)] := by
        refine ⟨rfl, fun i pt v hpt hv => ?_⟩
        rcases i with _ | i
        · simp [MemSafe.Stor.storWstBufSig] at hpt hv; subst hpt hv; exact ⟨R, rfl, hbuf3⟩
        · simp [MemSafe.Stor.storWstBufSig] at hpt
      have hreq3 : ReqOK MemSafe.Stor.storWstCaps (callEntryStateHOLFinite u2 cal3) Γ2' := by
        intro c hc hne
        simp only [MemSafe.Stor.storWstCaps, List.mem_cons, List.not_mem_nil, or_false] at hc
        rcases hc with rfl | rfl <;> exact absurd rfl hne
      obtain ⟨Γ3, q3', p3, hc3, -⟩ := hSum3 (by simp [Good]) (by simp [Abortive]) Γ2' hG2'
        ⟨p2', hp2', hargs3⟩ hreq3
      set u3 := setVarHOLFinite (nm "node") v3 { st3 with locals := u2.locals } with hu3
      have hG_u3 : G guestC (guestHooksR (σ := σ)) Γ3 u3 :=
        Struct.G_congr (s := st3) hH rfl rfl rfl rfl hc3.2.2.2.2.2.1
      have hp_u3 : ptrsOf u3 = some p3 := (Frames.ptrsOf_congr rfl).trans hc3.2.1
      have hkey3 : u3.locals.lookup (nm "key") = some (.val (.word K')) :=
        (lk_set_ne _ _ (by decide)).trans hkey2
      refine amort_of_cost_keepStCnt (Inv.costP_of_cost Band3.WsShortFastG.wgsSuf_cost_fast) fun t ht ht_eq hgt hNt => ?_
      rcases ht_eq.symm with rfl
      rcases hNt with hnone | ⟨v, hv⟩
      · exact absurd hnone (wgsSuf_ne_none u3 ht trivial (by rw [hnone]; trivial))
      · exact wgsSuf_keep_stCnt hG_u3 hp_u3 hkey3 u3 ht rfl (by rw [hv]; trivial) v hv
  exact main s0 hs0 ⟨hkey0, Γ0, p0, hG0, hp0⟩ hg0

/-! ## 4. Amortized `get_pre_tx_storage` (`gpts_amort`) -/

def GptsAmortPre (vs : List (ValueHOL 64)) (s : State σ) : Prop :=
  ∃ Γ p, G guestC (guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧ Bal.GsPre vs s Γ

abbrev bStorFast : Nat := 88046829666
abbrev bRpsrFast : Nat := 180388626655
abbrev bGetFast : Nat := 44023414832
abbrev bMc32Fast : Nat := Copy.Tiny.tinyCopy 32

private def wgsH23List : List (MlS × Nat) :=
  [(nm "stor_lookup", bStorFast), (nm "record_pre_state_read", bRpsrFast), (nm "htab_get", bGetFast)]

private theorem wgsH23List_all :
    wgsH23List.all (fun p => InitECandidate.Solver.Walk.hFind23 p.1 == some p.2) = true := by
  decide_cbv

private theorem wgsH23_cost {f : MlS} {B : Nat} (h : (f, B) ∈ wgsH23List) :
    CalleeCost σ guestCtx f B :=
  InitECandidate.Solver.Walk.hFind23_cost (beq_iff_eq.mp (List.all_eq_true.mp wgsH23List_all (f, B) h))

abbrev bIsSufFast : Nat :=
  1 + 2 + (0 + ((1 + 2 + 0) + ((1 + Copy.Tiny.tinyCopy 20 + 0) + ((1 + Copy.Tiny.tinyCopy 32 + 0) + ((1 + Walk.hsP3 + 0) + 0)))))

private theorem isSuf_cost_fast : Cost σ guestCtx Band5.isSuf bIsSufFast := by
  have hAlloc : CalleeCost σ guestCtx (nm "alloc") 2 :=
    CompactCostReplay.accepted (f := nm "alloc") (B := 2) (by decide_cbv)
  have hStle : CalleeCost σ guestCtx (nm "st_le64") 2 :=
    Wire.calleeCost_guest (f := nm "st_le64") (B := 2) rfl
  refine Inv.cost_of_costP_true ?_
  unfold Band5.isSuf Band5.isStLe Band5.isCpAddr Band5.isCpKey bIsSufFast
  refine Band.costP_decCallT hAlloc fun _ _ _ _ _ => ?_
  refine Inv.costP_seq (R := fun _ => True) (Inv.costP_of_cost (cost_store _ _)) (fun _ _ _ _ _ => trivial) ?_
  refine Inv.costP_seq (R := fun _ => True) (Inv.costP_of_cost (cost_call (Bh := 0) hStle (by intro _ _ _ _ h; cases h)))
    (fun _ _ _ _ _ => trivial) ?_
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) ?_
  · refine Inv.costP_callD (Copy.Tiny.memcpy_tiny (M := 20) (by decide) guestCtx_code) fun s _ _ vs' hvs' _ => ?_
    obtain ⟨_, r1, rfl, -, h1⟩ := evs_cons_inv hvs'
    obtain ⟨_, r2, rfl, -, h2⟩ := evs_cons_inv h1
    obtain ⟨_, r3, rfl, h3, -⟩ := evs_cons_inv h2
    rw [ev_cw] at h3; cases h3
    exact ⟨BitVec.ofNat 64 20, rfl, by decide⟩
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) ?_
  · refine Inv.costP_callD (Copy.Tiny.memcpy_tiny (M := 32) (by decide) guestCtx_code) fun s _ _ vs' hvs' _ => ?_
    obtain ⟨_, r1, rfl, -, h1⟩ := evs_cons_inv hvs'
    obtain ⟨_, r2, rfl, -, h2⟩ := evs_cons_inv h1
    obtain ⟨_, r3, rfl, h3, -⟩ := evs_cons_inv h2
    rw [ev_cw] at h3; cases h3
    exact ⟨BitVec.ofNat 64 32, rfl, by decide⟩
  exact Inv.costP_of_cost (cost_seq (cost_call (Bh := 0) Walk.hs_cost3 (by intro _ _ _ _ h; cases h)) (cost_return _))

def bGptsAmort : Nat :=
  1 + Bal.bStlG + (1 + Bal.bRprG + (1 + bWgsAmort))

private theorem bGptsAmort_le : bGptsAmort ≤ Band5.gptsB := by decide +kernel

theorem gpts_amort :
    AmortCalleeCostP σ guestCtx (nm "get_pre_tx_storage") GptsAmortPre bGptsAmort Band5.gptsB := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hH := hF.hH
  have hStorAm : AmortCalleeCostP σ guestCtx (nm "stor_lookup") Bal.StlPreG
      Bal.bStlG Bal.bStlG :=
    amortCallee_of_cost_keepStCnt
      (Bal.stl_calleeG (σ := σ))
      (fun _ _ h => h)
      (FunSpec.mono (pure_keep_stCnt (by decide_cbv)) fun _ _ _ _ h _ _ _ => h)
  have hRpsrAm : AmortCalleeCostP σ guestCtx (nm "record_pre_state_read")
      (fun vs s => ∃ Γ p ADDR, vs = [.val (.word ADDR)] ∧
        G guestC (guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
        Bal.BsNN s Γ ∧ Bal.SrcKey Γ ADDR 20 tHTb20)
      Bal.bRprG Bal.bRprG :=
    amortCallee_of_cost_keepStCnt
      (Bal.rpr_calleeG (σ := σ))
      (fun _ _ h => h)
      (FunSpec.mono rpsr_keep_stCnt fun _ _ _ _ h ⟨Γ, p, ADDR, hvs, hG, hp, hBs, hkey⟩ v hv =>
        h Γ p ADDR hvs hG hp hBs hkey v hv)
  intro vs body callee rs hlk
  rw [guestCtx_code] at hlk
  obtain ⟨rfl, -, A, K, rfl, -, -, hA, hK⟩ := lookupCode_two Band5.code_gpts (by decide) hlk
  intro s0 hs0 ⟨hloc, ⟨Γ0, p0, hG0, hp0, ADDR, KEY, hvs, hBs0, hkey0⟩, _⟩ hg0
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl⟩ := hvs
  have ha0 : s0.locals.lookup (nm "addr") = some (.val (.word ADDR)) := by rw [hloc]; exact hA
  have hk0 : s0.locals.lookup (nm "key") = some (.val (.word KEY)) := by rw [hloc]; exact hK
  have main : AmortCostP σ guestCtx
      (fun s => s.locals.lookup (nm "addr") = some (.val (.word ADDR)) ∧
        s.locals.lookup (nm "key") = some (.val (.word KEY)) ∧
        ∃ Γ p, G guestC (guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
          Bal.BsNN s Γ ∧ Bal.SrcKey Γ ADDR 20 tHTb20)
      Band5.gptsBody bGptsAmort Band5.gptsB := by
    unfold Band5.gptsBody
    refine AmortCostP.mono
      (Bn := 1 + Bal.bStlG + ((1 + Bal.bRprG) + (1 + bWgsAmort + 0)))
      (Ba := max (1 + Bal.bStlG) (1 + Bal.bStlG + max (1 + Bal.bRprG)
        ((1 + Bal.bRprG) + max (1 + Band3.wgsB) (1 + bWgsAmort + 0)))) ?_
      (by decide +kernel) (by decide +kernel)
    refine amort_decCall hStorAm (fun s _ ⟨ha, hk, Γ, p, hG, hp, ⟨B, hB, hBt, hbs⟩, hkey⟩ vs1 hvs1 cal1 => by
        obtain ⟨T, hT, hTb, hTt⟩ := Bal.bs4_tab hG hB hBt
        obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs1
        obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
        obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
        rw [evs_nil] at hr3; cases hr3
        have hbs' := AllocImpl.lookup_of_gword hbs
        have ha1' := lp_ev_ld (ev_add2 (ev_gv hbs') (ev_cw _ 32)) ha1
        subst ha1'
        rw [lp_ev_lv ha] at ha2; cases ha2
        rw [lp_ev_lv hk] at ha3; cases ha3
        exact ⟨Γ, p, Struct.G_congr (s := s) hH rfl rfl rfl rfl hG, (Frames.ptrsOf_congr rfl).trans hp,
          T, hT, hTt, ADDR, KEY, by rw [hTb]⟩)
      ((Bal.sa_of_cs Bal.sl_cs).and (Bal.funSpec_bal_gw4 hF.hX (f := nm "stor_lookup") (by decide_cbv)))
      ?_
    intro s _ ⟨ha, hk, Γ, p, hG, hp, hBs, hkey⟩ vs1 hvs1 cal1 v1 st1 ⟨hSum1, hgw1⟩ _
    have hGe1 : G guestC (guestHooksR (σ := σ)) Γ (callEntryStateHOLFinite s cal1) :=
      Struct.G_congr (s := s) hH rfl rfl rfl rfl hG
    have hpe1 : ptrsOf (callEntryStateHOLFinite s cal1) = some p := (Frames.ptrsOf_congr rfl).trans hp
    obtain ⟨Γ1, q1, p1, hc1, -⟩ := hSum1 (by simp [Good]) (by simp [Abortive]) Γ hGe1
      ⟨p, hpe1, Band3.hargs_any (by simp [Bal.slSg]) rfl hvs1⟩ (fun c hc => by cases hc)
    have hG1 := hc1.2.2.2.2.2.1
    have hp1 := hc1.2.1
    have hBs1 : Bal.BsNN st1 Γ1 := Band6.bsNN_step hBs hc1.2.2.2.1 hgw1
    have hkey1 : Bal.SrcKey Γ1 ADDR 20 tHTb20 := Bal.srcKey_ext hc1.2.2.2.1 hkey
    set u1 := setVarHOLFinite (nm "v") v1 { st1 with locals := s.locals } with hu1
    have ha1 : u1.locals.lookup (nm "addr") = some (.val (.word ADDR)) := (lk_set_ne _ _ (by decide)).trans ha
    have hk1 : u1.locals.lookup (nm "key") = some (.val (.word KEY)) := (lk_set_ne _ _ (by decide)).trans hk
    -- Guard `if v.0 != 0 { return lds(v.1) }`
    refine amort_guard_return ?_
    -- `record_pre_state_read(addr)`
    refine amort_seq (R := fun t => t.locals.lookup (nm "addr") = some (.val (.word ADDR)) ∧
        t.locals.lookup (nm "key") = some (.val (.word KEY)) ∧
        ∃ Γ' p', G guestC (guestHooksR (σ := σ)) Γ' t ∧ ptrsOf t = some p') ?_ ?_ ?_
    · refine amort_callD hRpsrAm fun u _ hu_eq vs2 hvs2 cal2 => ?_
      rcases hu_eq.symm with rfl
      rw [evs_cons (lp_ev_lv ha1) evs_nil] at hvs2; cases hvs2
      exact ⟨Γ1, p1, ADDR, rfl, Struct.G_congr (s := st1) hH rfl rfl rfl rfl hG1,
        (Frames.ptrsOf_congr rfl).trans hp1, hBs1, hkey1⟩
    · refine hoare_callD (Bal.sumSpec_record_pre_state_read_k (σ := σ)) fun u _ hu_eq vs2 hvs2 cal2 v2 st2 hSum2 _ => ?_
      rcases hu_eq.symm with rfl
      rw [evs_cons (lp_ev_lv ha1) evs_nil] at hvs2; cases hvs2
      have hGe2 : G guestC (guestHooksR (σ := σ)) Γ1 (callEntryStateHOLFinite u1 cal2) :=
        Struct.G_congr (s := st1) hH rfl rfl rfl rfl hG1
      have hpe2 : ptrsOf (callEntryStateHOLFinite u1 cal2) = some p1 := (Frames.ptrsOf_congr rfl).trans hp1
      obtain ⟨Γ2, q2, p2, hc2, -⟩ := hSum2 (by simp [Good]) (by simp [Abortive]) Γ1 hGe2
        ⟨p1, hpe2, argsOK_allAny (by simp [Bal.rprSig]) rfl⟩ ⟨ADDR, rfl, hBs1, hkey1⟩
      exact fun _ => ⟨ha1, hk1, Γ2, p2, Struct.G_congr (s := st2) hH rfl rfl rfl rfl hc2.2.2.2.2.2.1,
        (Frames.ptrsOf_congr rfl).trans hc2.2.1⟩
    · -- `r := ws_get_storage(addr, key); return r`
      refine amort_decCall (wgs_amort (σ := σ)) ?_ (funSpec_true _)
        (fun _ _ _ _ _ _ _ _ _ _ => amort_return)
      intro u _ ⟨hau, hku, Γ2, p2, hG2, hp2⟩ vs3 hvs3 cal3
      rw [evs_cons (lp_ev_lv hau) (evs_cons (lp_ev_lv hku) evs_nil)] at hvs3; cases hvs3
      exact ⟨Γ2, p2, ADDR, KEY, rfl, Struct.G_congr (s := u) hH rfl rfl rfl rfl hG2,
        (Frames.ptrsOf_congr rfl).trans hp2⟩
  exact main s0 hs0 ⟨ha0, hk0, Γ0, p0, hG0, hp0, hBs0, hkey0⟩ hg0

/-! ## 5. Amortized `idx_start_storage` (`isk_amort`) -/

def IskAmortPre (vs : List (ValueHOL 64)) (s : State σ) : Prop :=
  ∃ Γ p, G guestC (guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧ Bal.IsPre vs s Γ

abbrev bIsSufG : Nat := 1 + 2 + KeepStCnt.bIsRecG

def bIskAmort : Nat :=
  1 + 2 + (1 + bMc32Fast + (1 + bMc32Fast + (1 + Htab.bGetFast + (1 + bGptsAmort + bIsSufG))))

private theorem bIskAmort_le : bIskAmort ≤ Band5.isB := by decide +kernel

private theorem tB64_ne_ws_ht : tB64 ≠ tWSR ∧ tB64 ≠ tHTh32 := ⟨by decide, by decide⟩

/-- `st_le64(kb, _)` where `oK ∈ Γ, oK.ty = tB64` keeps `stCnt` and costs ≤ 2. -/
private theorem stle_amort_call {KB : BitVec 64} {P : State σ → Prop}
    (hP : ∀ s, P s → s.locals.lookup (nm "kb") = some (.val (.word KB)) ∧
      ∃ Γ p oK, G guestC (guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
        oK ∈ Γ ∧ oK.base = KB ∧ oK.ty = tB64) :
    AmortCostP σ guestCtx P Band5.isStLe (1 + 2) (1 + 2) := by
  have hF := Rec.foldOK_guestR (σ := σ)
  refine amort_callD (PreC := fun vs s => ∃ v2 Γ p oK, vs = [.val (.word KB), v2] ∧
      G guestC (guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧ oK ∈ Γ ∧ oK.base = KB ∧ oK.ty = tB64)
    (amortCallee_of_cost_keepStCnt
      (Inv.calleeCostP_of_calleeCost (Wire.calleeCost_guest (f := nm "st_le64") (B := 2) rfl))
      (fun _ _ _ => trivial)
      (FunSpec.mono (MemSafe.Helpers.foot_st_le64 guestCtx_code Helpers.alignedDom_guestCtx)
        fun vs s r t hfoot ⟨v2, Γ, p, oK, hvs, hG, hp, hoK, hKb, hKt⟩ v hv => by
          obtain ⟨p', hp', hord, hL, -⟩ := id hG
          rw [hp] at hp'; cases hp'
          have hsz : 64 ≤ oK.size := by
            have := (hL.1 oK hoK).2.2.2.1; rw [hKt] at this; exact le_trans (by decide) this
          have hhi : oK.hi ≤ scratchEnd := (Struct.obj_bounds hord hL hoK).2.1
          have hse : scratchEnd < 2 ^ 32 := by decide
          obtain ⟨hg, hmod⟩ := hfoot (by rw [hv]; simp [Good]) ⟨KB, by rw [hvs]; rfl, by
            unfold Obj.hi at hhi; rw [← hKb]; omega⟩
          refine keepStCnt_of_mod hG hp (by rw [hg]) hmod fun a _ _ _ ho hbr => ?_
          obtain ⟨D, hD, hov⟩ := hbr
          rw [hvs] at hD; simp [argW, MemSafe.wordOf] at hD; subst hD
          exact not_overlap_other_obj hL hoK (hKt ▸ tB64_ne_ws_ht.1) (hKt ▸ tB64_ne_ws_ht.2)
            (by unfold Obj.lo; rw [hKb]) (by unfold Obj.hi; rw [hKb]; omega) ho hov)) ?_
  intro s _ hs vs hvs cal
  obtain ⟨hkb, Γ, p, oK, hG, hp, hoK, hKb, hKt⟩ := hP s hs
  obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs
  obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
  rw [evs_nil] at hr2; cases hr2
  rw [lp_ev_lv hkb] at ha1; cases ha1
  exact ⟨a2, Γ, p, oK, rfl, Struct.G_congr (s := s) hF.hH rfl rfl rfl rfl hG,
    (Frames.ptrsOf_congr rfl).trans hp, hoK, hKb, hKt⟩

/-- `memcpy(kb + off, src, n)` with `off + n ≤ 64` where `oK ∈ Γ, oK.ty = tB64` keeps `stCnt` and costs ≤ `bMc`. -/
private theorem mc_kb_amort_call {KB : BitVec 64} {off n : Nat} (hon : off + n ≤ 64) (hn32 : n ≤ 32)
    {src : ExpHOL 64} {P : State σ → Prop}
    (hP : ∀ s, P s → s.locals.lookup (nm "kb") = some (.val (.word KB)) ∧
      ∃ Γ p oK, G guestC (guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
        oK ∈ Γ ∧ oK.base = KB ∧ oK.ty = tB64) :
    AmortCostP σ guestCtx P (callD (nm "memcpy") [Band5.kbAdd off, src, cw n]) (1 + bMc32Fast) (1 + bMc32Fast) := by
  have hF := Rec.foldOK_guestR (σ := σ)
  refine amort_callD (PreC := fun vs s => ∃ v2 Γ p oK,
      vs = [.val (.word (KB + BitVec.ofNat 64 off)), v2, .val (.word (BitVec.ofNat 64 n))] ∧
      G guestC (guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧ oK ∈ Γ ∧ oK.base = KB ∧ oK.ty = tB64)
    (amortCallee_of_cost_keepStCnt
      (Copy.Tiny.memcpy_tiny (M := 32) (by decide) guestCtx_code)
      (fun vs _ ⟨v2, _, _, _, hvs, _⟩ => ⟨BitVec.ofNat 64 n, by rw [hvs]; rfl, by
        rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]; exact hn32⟩)
      (FunSpec.mono (MemSafe.Helpers.foot_memcpy guestCtx_code hF.hal)
        fun vs s r t hfoot ⟨v2, Γ, p, oK, hvs, hG, hp, hoK, hKb, hKt⟩ v hv => by
          obtain ⟨p', hp', hord, hL, -⟩ := id hG
          rw [hp] at hp'; cases hp'
          have hsz : 64 ≤ oK.size := by
            have := (hL.1 oK hoK).2.2.2.1; rw [hKt] at this; exact le_trans (by decide) this
          have hhi : oK.hi ≤ scratchEnd := (Struct.obj_bounds hord hL hoK).2.1
          have hse : scratchEnd < 2 ^ 32 := by decide
          have htn_off : (KB + BitVec.ofNat 64 off).toNat = KB.toNat + off := by
            unfold Obj.hi at hhi; rw [hKb] at hhi
            rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega), Nat.mod_eq_of_lt (by omega)]
          have htn_n : (BitVec.ofNat 64 n).toNat = n := by
            rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]
          obtain ⟨hg, hmod⟩ := hfoot (by rw [hv]; simp [Good]) ⟨_, _, by rw [hvs]; rfl, by rw [hvs]; rfl,
            Or.inr (by rw [htn_off, htn_n]; unfold Obj.hi at hhi; rw [hKb] at hhi; omega)⟩
          refine keepStCnt_of_mod hG hp (by rw [hg]) hmod fun a _ _ _ ho hbr => ?_
          obtain ⟨D, N, hD, hN, hov⟩ := hbr
          rw [hvs] at hD hN
          simp only [argW, MemSafe.wordOf, List.getElem?_cons_zero, List.getElem?_cons_succ,
            Option.some.injEq] at hD hN
          subst hD; subst hN
          rw [htn_off, htn_n] at hov
          exact not_overlap_other_obj hL hoK (hKt ▸ tB64_ne_ws_ht.1) (hKt ▸ tB64_ne_ws_ht.2)
            (by unfold Obj.lo; rw [hKb]; omega) (by unfold Obj.hi; rw [hKb]; omega) ho hov)) ?_
  intro s _ hs vs hvs cal
  obtain ⟨hkb, Γ, p, oK, hG, hp, hoK, hKb, hKt⟩ := hP s hs
  obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs
  obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
  obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
  rw [evs_nil] at hr3; cases hr3
  unfold Band5.kbAdd at ha1
  rw [ev_add2 (lp_ev_lv hkb) (ev_cw _ off)] at ha1; cases ha1
  rw [ev_cw] at ha3; cases ha3
  exact ⟨a2, Γ, p, oK, rfl, Struct.G_congr (s := s) hF.hH rfl rfl rfl rfl hG,
    (Frames.ptrsOf_congr rfl).trans hp, hoK, hKb, hKt⟩

/-- Full amortized theorem for `idx_start_storage` (`bIskAmort ≈ 5.83e14` vs `isB = 6.267e16`)! -/
theorem isk_amort :
    AmortCalleeCostP σ guestCtx (nm "idx_start_storage") IskAmortPre bIskAmort Band5.isB := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hH := hF.hH
  have hgs : CSumm σ guestCtx guestC (guestHooksR (σ := σ)) (nm "ws_get_storage")
      MemSafe.Stor.storWgsSig MemSafe.Stor.storWstCaps :=
    MemSafe.Dn.csumm_wgs_Fin (MemSafe.Dn.staged_of_tv MemSafe.Dn.vty_tVAL MemSafe.Dn.nval_tVAL)
      MemSafe.Dn.cfg_hWSz MemSafe.Dn.cfg_hWS4
  have hGetAm : AmortCalleeCostP σ guestCtx (nm "htab_get") Htab.FindPre
      Htab.bGetFast Htab.bGetFast :=
    amortCallee_of_cost_keepStCnt
      (Htab.htab_get_cost_fast (σ := σ))
      (fun _ _ h => h)
      (FunSpec.mono (pure_keep_stCnt (by decide_cbv)) fun _ _ _ _ h _ _ _ => h)
  intro vs body callee rs hlk
  rw [guestCtx_code] at hlk
  obtain ⟨rfl, -, A, K, rfl, -, -, hA, hK⟩ := lookupCode_two Band5.code_is (by decide) hlk
  intro s0 hs0 ⟨hloc, ⟨Γ0, p0, hG0, hp0, ADDR, KEY, hvs, hBs0, hkey0, ⟨KB, hKBg0, oK0, hoK0, hKb0, hKt0⟩,
    ⟨IS, hISg0, oI0, hoI0, hIb0, hIt0⟩⟩, _⟩ hg0
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl⟩ := hvs
  have ha0 : s0.locals.lookup (nm "addr") = some (.val (.word ADDR)) := by rw [hloc]; exact hA
  have hk0 : s0.locals.lookup (nm "key") = some (.val (.word KEY)) := by rw [hloc]; exact hK
  let Inv : State σ → Prop := fun s =>
    s.locals.lookup (nm "addr") = some (.val (.word ADDR)) ∧
    s.locals.lookup (nm "key") = some (.val (.word KEY)) ∧
    s.locals.lookup (nm "kb") = some (.val (.word KB)) ∧
    ∃ Γ p oK oI, G guestC (guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
      Bal.BsNN s Γ ∧ Bal.SrcKey Γ ADDR 20 tHTb20 ∧
      oK ∈ Γ ∧ oK.base = KB ∧ oK.ty = tB64 ∧
      oI ∈ Γ ∧ gword s (nm "bal_idx_stor") = some oI.base ∧ oI.ty = tHTh60
  have hStepInv : ∀ {f : MlS} {sg : Sig} {args : List (ExpHOL 64)}
      (hcs : CSumm σ guestCtx guestC (guestHooksR (σ := σ)) f sg [])
      (hf_bal : (Bal.balFns.map Prod.fst).contains f = true)
      (harg : ∀ s Γ p oK, s.locals.lookup (nm "kb") = some (.val (.word KB)) →
        G guestC (guestHooksR (σ := σ)) Γ s → ptrsOf s = some p →
        oK ∈ Γ → oK.base = KB → oK.ty = tB64 →
        ∀ vs, evs s args = some vs → ArgsOK guestC Γ p sg.params vs),
      Hoare σ guestCtx Inv (callD f args) (fun r t => r = none → Inv t) := by
    intro f sg args hcs hf_bal harg
    refine hoare_callD ((MemSafe.summ_funSpec hcs).and (Bal.funSpec_bal_gw4 hF.hX hf_bal))
      fun s _ ⟨ha, hk, hkb, Γ, p, oK, oI, hG, hp, hBs, hkey, hoK, hKb, hKt, hoI, hIg, hIt⟩
        vs' hvs' cal' v' st' ⟨hSum, hgw⟩ _ _ => ?_
    have hGe : G guestC (guestHooksR (σ := σ)) Γ (callEntryStateHOLFinite s cal') :=
      Struct.G_congr (s := s) hH rfl rfl rfl rfl hG
    have hpe : ptrsOf (callEntryStateHOLFinite s cal') = some p := (Frames.ptrsOf_congr rfl).trans hp
    obtain ⟨Γ', q', p', hc, -⟩ := hSum (by simp [Good]) (by simp [Abortive]) Γ hGe
      ⟨p, hpe, harg s Γ p oK hkb hG hp hoK hKb hKt vs' hvs'⟩ (fun c hc => by cases hc)
    obtain ⟨oK', hoK', hKb', hKt', -⟩ := hc.2.2.2.1 oK hoK
    obtain ⟨oI', hoI', hIb', hIt', -⟩ := hc.2.2.2.1 oI hoI
    refine ⟨ha, hk, hkb, Γ', p', oK', oI', Struct.G_congr (s := st') hH rfl rfl rfl rfl hc.2.2.2.2.2.1,
      (Frames.ptrsOf_congr rfl).trans hc.2.1, Band6.bsNN_step hBs hc.2.2.2.1 hgw,
      Bal.srcKey_ext hc.2.2.2.1 hkey, hoK', hKb'.trans hKb, hKt'.trans hKt, hoI', ?_, hIt'.trans hIt⟩
    unfold gword at hIg ⊢; rw [hgw (nm "bal_idx_stor") (by decide), hIb']; exact hIg
  have hP_kb : ∀ s, Inv s → s.locals.lookup (nm "kb") = some (.val (.word KB)) ∧
      ∃ Γ p oK, G guestC (guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
        oK ∈ Γ ∧ oK.base = KB ∧ oK.ty = tB64 :=
    fun s ⟨_, _, hkb, Γ, p, oK, _, hG, hp, _, _, hoK, hKb, hKt, _⟩ => ⟨hkb, Γ, p, oK, hG, hp, hoK, hKb, hKt⟩
  have main : AmortCostP σ guestCtx (fun s => s = s0) Band5.isBody bIskAmort Band5.isB := by
    unfold Band5.isBody
    refine AmortCostP.mono
      (Bn := (1 + 2) + ((1 + bMc32Fast) + ((1 + bMc32Fast) + (1 + Htab.bGetFast + (1 + bGptsAmort + bIsSufG)))))
      (Ba := max (1 + 2) ((1 + 2) + max (1 + bMc32Fast) ((1 + bMc32Fast) + max (1 + bMc32Fast)
        ((1 + bMc32Fast) + max (1 + Htab.bGetFast) (1 + Htab.bGetFast + max (1 + Band5.gptsB) (1 + bGptsAmort + bIsSufG)))))) ?_
      (by decide +kernel) (by decide +kernel)
    refine amort_dec fun s _ hs v hv _ => ?_
    rcases hs.symm with rfl
    have hkb_ev : ev s0 (.var .global (nm "bal_key_buf")) = some (.val (.word KB)) :=
      ev_gv (AllocImpl.lookup_of_gword hKBg0)
    rw [hkb_ev] at hv; cases hv
    refine AmortCostP.pre (P := Inv) ?_ (fun u _ hu => by
      rcases hu.symm with rfl
      exact ⟨(lk_set_ne _ _ (by decide)).trans ha0, (lk_set_ne _ _ (by decide)).trans hk0,
        lk_set_self _ _ _, Γ0, p0, oK0, oI0, Struct.G_congr (s := s0) hH rfl rfl rfl rfl hG0,
        (Frames.ptrsOf_congr rfl).trans hp0, hBs0, hkey0, hoK0, hKb0, hKt0,
        hoI0, by rw [hIb0]; exact hISg0, hIt0⟩)
    -- Step 1: `st_le64(kb, bal_index)`
    refine amort_seq (R := Inv) (stle_amort_call hP_kb)
      (hStepInv Band5.cs_stle (by decide_cbv) fun s Γ p oK hkb hG hp hoK hKb hKt vs' hvs' =>
        Band5.argsOK_st (Band5.b64_buf64 hG hp ⟨oK, hoK, hKb, hKt⟩) hkb hvs') ?_
    -- Step 2: `memcpy(kb + 8, addr, 20)`
    refine amort_seq (R := Inv) (mc_kb_amort_call (off := 8) (n := 20) (by omega) (by omega) hP_kb)
      (hStepInv Band5.cs_mc (by decide_cbv) fun s Γ p oK hkb hG hp hoK hKb hKt vs' hvs' =>
        Band5.argsOK_mc (Band5.b64_buf64 hG hp ⟨oK, hoK, hKb, hKt⟩)
          (Band5.buf64_noOvf hG hp (Band5.b64_buf64 hG hp ⟨oK, hoK, hKb, hKt⟩)) (by omega) hkb hvs') ?_
    -- Step 3: `memcpy(kb + 28, key, 32)`
    refine amort_seq (R := Inv) (mc_kb_amort_call (off := 28) (n := 32) (by omega) (by omega) hP_kb)
      (hStepInv Band5.cs_mc (by decide_cbv) fun s Γ p oK hkb hG hp hoK hKb hKt vs' hvs' =>
        Band5.argsOK_mc (Band5.b64_buf64 hG hp ⟨oK, hoK, hKb, hKt⟩)
          (Band5.buf64_noOvf hG hp (Band5.b64_buf64 hG hp ⟨oK, hoK, hKb, hKt⟩)) (by omega) hkb hvs') ?_
    -- Step 4: `m := htab_get(bal_idx_stor, kb)`
    refine amort_decCall hGetAm (fun s _ hs vs1 hvs1 cal1 => by
        obtain ⟨-, -, hkb, Γ, p, oK, oI, hG, hp, -, -, -, -, -, hoI, hIg, hIt⟩ := hs
        have e1 : ev s Band5.gBalStor = some (.val (.word oI.base)) := ev_gv (AllocImpl.lookup_of_gword hIg)
        rw [evs_cons e1 (evs_cons (lp_ev_lv hkb) evs_nil)] at hvs1
        cases hvs1
        exact Htab.findPre_of_G htabHooks_guestR (Struct.G_congr (s := s) hH rfl rfl rfl rfl hG) hoI rfl
          (by rw [hIt]; exact hkOf_of_tab (by decide)))
      ((MemSafe.summ_funSpec Band5.cs_get).and (Bal.funSpec_bal_gw4 hF.hX (f := nm "htab_get") (by decide_cbv))) ?_
    intro s _ ⟨ha, hk, hkb, Γ, p, oK, oI, hG, hp, hBs, hkey, hoK, hKb, hKt, hoI, hIg, hIt⟩
      vs1 hvs1 cal1 v1 st1 ⟨hSum1, hgw1⟩ _
    have hGe1 : G guestC (guestHooksR (σ := σ)) Γ (callEntryStateHOLFinite s cal1) :=
      Struct.G_congr (s := s) hH rfl rfl rfl rfl hG
    have hpe1 : ptrsOf (callEntryStateHOLFinite s cal1) = some p := (Frames.ptrsOf_congr rfl).trans hp
    obtain ⟨Γ1, q1, p1, hc1, -⟩ := hSum1 (by simp [Good]) (by simp [Abortive]) Γ hGe1
      ⟨p, hpe1, Band3.hargs_any (by simp) rfl hvs1⟩ (fun c hc => by cases hc)
    obtain ⟨oK1, hoK1, hKb1, hKt1, -⟩ := hc1.2.2.2.1 oK hoK
    obtain ⟨oI1, hoI1, hIb1, hIt1, -⟩ := hc1.2.2.2.1 oI hoI
    set u1 := setVarHOLFinite (nm "m") v1 { st1 with locals := s.locals } with hu1
    have hInv1 : Inv u1 := by
      refine ⟨(lk_set_ne _ _ (by decide)).trans ha, (lk_set_ne _ _ (by decide)).trans hk,
        (lk_set_ne _ _ (by decide)).trans hkb, Γ1, p1, oK1, oI1,
        Struct.G_congr (s := st1) hH rfl rfl rfl rfl hc1.2.2.2.2.2.1,
        (Frames.ptrsOf_congr rfl).trans hc1.2.1, Band6.bsNN_step hBs hc1.2.2.2.1 hgw1,
        Bal.srcKey_ext hc1.2.2.2.1 hkey, hoK1, hKb1.trans hKb, hKt1.trans hKt, hoI1, ?_, hIt1.trans hIt⟩
      unfold gword at hIg ⊢
      change (match st1.globals.lookup (nm "bal_idx_stor") with | some (.val (.word w)) => some w | _ => none) = _
      rw [hgw1 _ (by decide), hIb1]; exact hIg
    -- Step 5: guard `if m.0 != 0 { return lds(m.1) }`
    refine amort_guard_return ?_
    -- Step 6: `v := get_pre_tx_storage(addr, key); isSuf`
    refine amort_decCall (gpts_amort (σ := σ)) ?_ (Bal.sumSpec_get_pre_tx_storage_k hgs) ?_
    · intro u _ hu_eq vs2 hvs2 cal2
      rcases hu_eq.symm with rfl
      obtain ⟨ha1, hk1, _, Γ1', p1', _, _, hG1', hp1', hBs1', hkey1', _⟩ := hInv1
      rw [evs_cons (lp_ev_lv ha1) (evs_cons (lp_ev_lv hk1) evs_nil)] at hvs2; cases hvs2
      exact ⟨Γ1', p1', Struct.G_congr (s := u1) hH rfl rfl rfl rfl hG1',
        (Frames.ptrsOf_congr rfl).trans hp1', ADDR, KEY, rfl, hBs1', hkey1'⟩
    · intro u _ hu_eq vs2 hvs2 cal2 v2 st2 hSum2 hsh2
      rcases hu_eq.symm with rfl
      obtain ⟨ha1, hk1, hkb1, Γ1', p1', oK1', oI1', hG1', hp1', hBs1', hkey1',
        hoK1', hKb1', hKt1', hoI1', hIg1', hIt1'⟩ := hInv1
      rw [evs_cons (lp_ev_lv ha1) (evs_cons (lp_ev_lv hk1) evs_nil)] at hvs2; cases hvs2
      have hGe2 : G guestC (guestHooksR (σ := σ)) Γ1' (callEntryStateHOLFinite u1 cal2) :=
        Struct.G_congr (s := u1) hH rfl rfl rfl rfl hG1'
      have hpe2 : ptrsOf (callEntryStateHOLFinite u1 cal2) = some p1' := (Frames.ptrsOf_congr rfl).trans hp1'
      obtain ⟨Γ2, q2, p2, hc2, hpost2⟩ := hSum2 (by simp [Good]) (by simp [Abortive]) Γ1' hGe2
        ⟨p1', hpe2, argsOK_allAny (by simp [MemSafe.Stor.storWgsSig]) rfl⟩ ⟨ADDR, KEY, rfl, hBs1', hkey1'⟩
      have hgw2 := hpost2 v2 rfl
      obtain ⟨oK2, hoK2, hKb2, hKt2, -⟩ := hc2.2.2.2.1 oK1' hoK1'
      obtain ⟨oI2, hoI2, hIb2, hIt2, -⟩ := hc2.2.2.2.1 oI1' hoI1'
      obtain ⟨ws, hws, rfl⟩ := eq_wv_of_shapeEq' (k := 4) (by
        have := (shapeEqHOL_eq_true _ _).mp hsh2; exact (shapeEqHOL_eq_true _ _).mpr this)
      match ws, hws with
      | [va, vb, vc, vd], _ =>
      set u2 := setVarHOLFinite (nm "v") (wv [va, vb, vc, vd]) { st2 with locals := u1.locals } with hu2
      have hG2 : G guestC (guestHooksR (σ := σ)) Γ2 u2 :=
        Struct.G_congr (s := st2) hH rfl rfl rfl rfl hc2.2.2.2.2.2.1
      have hp2 : ptrsOf u2 = some p2 := (Frames.ptrsOf_congr rfl).trans hc2.2.1
      have hkb2 : u2.locals.lookup (nm "kb") = some (.val (.word KB)) :=
        (lk_set_ne _ _ (by decide)).trans hkb1
      have hv2 : u2.locals.lookup (nm "v") = some (wv [va, vb, vc, vd]) := lk_set_self _ _ _
      have hIg2 : gword u2 (nm "bal_idx_stor") = some oI2.base := by
        unfold gword at hIg1' ⊢
        change (match st2.globals.lookup (nm "bal_idx_stor") with | some (.val (.word w)) => some w | _ => none) = _
        rw [hgw2 _ (by decide), hIb2]; exact hIg1'
      -- Step 7: `isSuf` (`rec := alloc(32); isRecBody`)
      have hSufC : Spec.Inv.CostP σ guestCtx (fun u => u = u2) Band5.isSuf bIsSufG := by
        have hAlloc2 : CalleeCost σ guestCtx (nm "alloc") 2 :=
          CompactCostReplay.accepted (f := nm "alloc") (B := 2) (by decide_cbv)
        unfold Band5.isSuf bIsSufG
        refine Band.costP_decCall (Spec.Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True) hAlloc2) (fun _ _ _ _ _ _ => trivial)
          ((allocSpec_alloc guestCtx_code).and (Frames.funSpec_dom _)) ?_
        rintro s _ hs vs' hvs' cal3 v3 st3 ⟨hAl, hd3, hbe3⟩ _ _
        rcases hs.symm with rfl
        rw [evs_cons (ev_cw _ 32) evs_nil] at hvs'; cases hvs'
        obtain ⟨q2', hq2', hord2, hL2, -⟩ := id hG2
        rw [hp2] at hq2'; cases hq2'
        have hpe3 : ptrsOf (callEntryStateHOLFinite u2 cal3) = some p2 :=
          (Frames.ptrsOf_congr rfl).trans hp2
        obtain ⟨hm3, hgl3, p3, hp3, hord3, hmo3, hret3⟩ :=
          hAl (by simp [Good]) (BitVec.ofNat 64 32) p2 rfl hpe3 hord2
        obtain ⟨REC, rfl, hREC8, hlive3, hna3⟩ := hret3 _ rfl
        have h32 : (BitVec.ofNat 64 32).toNat = 32 := by decide
        rw [h32] at hlive3 hna3
        have hhf3 : HeapFresh u2 p2 (setVarHOLFinite (nm "rec") (.val (.word REC)) { st3 with locals := u2.locals }) :=
          ⟨p3, (Frames.ptrsOf_congr rfl).trans hp3, hord3, hmo3, hgl3, hd3, hbe3, fun _ _ => hm3 ▸ rfl⟩
        have hG3 := heapFresh_G hG2 hp2 hhf3
        have hp3' : ptrsOf (setVarHOLFinite (nm "rec") (.val (.word REC)) { st3 with locals := u2.locals }) = some p3 :=
          (Frames.ptrsOf_congr rfl).trans hp3
        have hBlk : Bal.Blk p2 REC 32 Γ2 (setVarHOLFinite (nm "rec") (.val (.word REC)) { st3 with locals := u2.locals }) := by
          refine ⟨p3, hp3', hREC8, ?_, fun c hc1 hc2 => ?_⟩
          · have hhe : MemSafe.heapEnd < 2 ^ 32 := by decide
            have := le_trans hlive3.2 hord3.2.1; omega
          · exact ⟨fun hin => hna3 c hc1 hc2 (Helpers.allocated_of_inObj hL2 hin),
              hna3 c hc1 hc2, Or.inl ⟨le_trans hlive3.1 hc1, lt_of_lt_of_le hc2 hlive3.2⟩⟩
        exact KeepStCnt.isRec_costG (p0 := p2) (p1 := p3) (REC := REC) (KB := KB)
          hG3 hp3' (lk_set_self _ _ _) ((lk_set_ne _ _ (by decide)).trans hkb2)
          ⟨va, vb, vc, vd, (lk_set_ne _ _ (by decide)).trans hv2⟩
          hBlk ⟨oK2, hoK2, hKb2.trans hKb1', hKt2.trans hKt1'⟩
          ⟨oI2, hoI2, by
            unfold gword at hIg2 ⊢
            change (match st3.globals.lookup (nm "bal_idx_stor") with | some (.val (.word w)) => some w | _ => none) = _
            rw [hgl3 _ (by decide)]; exact hIg2,
            hIt2.trans hIt1'⟩
      refine amort_of_cost_keepStCnt hSufC fun t ht ht_eq hgt hNt => ?_
      rcases ht_eq.symm with rfl
      rcases hNt with hnone | ⟨vret, hvret⟩
      · exact absurd hnone (isSuf_ne_none u2 ht trivial (by rw [hnone]; trivial))
      · -- `Hoare` for `isSuf` keeping `stCnt` via `allocSpec_alloc` + `isRec_keep_stCnt`!
        have hQ_loc : ∀ (r : Option (PanSemResultExact 64)) t' L,
            (∀ v, r = some (.returned v) → KeepStCnt u2 t') →
            (∀ v, r = some (.returned v) → KeepStCnt u2 { t' with locals := L }) :=
          fun r t' L h v' hv' => keepStCnt_congr rfl rfl rfl rfl (h v' hv')
        have hH_suf : Hoare σ guestCtx (fun u => u = u2) Band5.isSuf
            (fun r t' => ∀ v, r = some (.returned v) → KeepStCnt u2 t') := by
          unfold Band5.isSuf
          refine Mpt.Leaves.hoare_decCallL
            ((allocSpec_alloc guestCtx_code).and (Frames.funSpec_dom _)) hQ_loc
            fun s _ hs vs' hvs' cal3 v3 st3 ⟨hAl, hd3, hbe3⟩ _ _ => ?_
          rcases hs.symm with rfl
          rw [evs_cons (ev_cw _ 32) evs_nil] at hvs'; cases hvs'
          obtain ⟨q2', hq2', hord2, hL2, -⟩ := id hG2
          rw [hp2] at hq2'; cases hq2'
          have hpe3 : ptrsOf (callEntryStateHOLFinite u2 cal3) = some p2 :=
            (Frames.ptrsOf_congr rfl).trans hp2
          obtain ⟨hm3, hgl3, p3, hp3, hord3, hmo3, hret3⟩ :=
            hAl (by simp [Good]) (BitVec.ofNat 64 32) p2 rfl hpe3 hord2
          obtain ⟨REC, rfl, hREC8, hlive3, hna3⟩ := hret3 _ rfl
          have h32 : (BitVec.ofNat 64 32).toNat = 32 := by decide
          rw [h32] at hlive3 hna3
          set u3 := setVarHOLFinite (nm "rec") (.val (.word REC)) { st3 with locals := u2.locals } with hu3
          have hhf3 : HeapFresh u2 p2 u3 :=
            ⟨p3, (Frames.ptrsOf_congr rfl).trans hp3, hord3, hmo3, hgl3, hd3, hbe3, fun _ _ => hm3 ▸ rfl⟩
          have hG3 : G guestC (guestHooksR (σ := σ)) Γ2 u3 := heapFresh_G hG2 hp2 hhf3
          have hp3' : ptrsOf u3 = some p3 := (Frames.ptrsOf_congr rfl).trans hp3
          have hhk3 : KeepStCnt u2 u3 := heapFresh_keepStCnt hG2 hp2 hhf3
          have hBlk : Bal.Blk p2 REC 32 Γ2 u3 := by
            refine ⟨p3, hp3', hREC8, ?_, fun c hc1 hc2 => ?_⟩
            · have hhe : MemSafe.heapEnd < 2 ^ 32 := by decide
              have := le_trans hlive3.2 hord3.2.1; omega
            · exact ⟨fun hin => hna3 c hc1 hc2 (Helpers.allocated_of_inObj hL2 hin),
                hna3 c hc1 hc2, Or.inl ⟨le_trans hlive3.1 hc1, lt_of_lt_of_le hc2 hlive3.2⟩⟩
          have hWS_bel : ∀ w : BitVec 64, gword u3 (nm "ws") = some w → nullMax ≤ w.toNat →
              (w + BitVec.ofNat 64 32).toNat < p2.hp ∧
              (MemSafe.rd u3.memory (w + BitVec.ofNat 64 32) + BitVec.ofNat 64 24).toNat < p2.hp := by
            intro w hw hnn
            have hwu2 : gword u2 (nm "ws") = some w := by
              unfold gword at hw ⊢
              change (match st3.globals.lookup (nm "ws") with | some (.val (.word w)) => some w | _ => none) = _ at hw
              rw [hgl3 (nm "ws") (by decide)] at hw
              exact hw
            obtain ⟨⟨_, h1, _⟩, ⟨_, h2, _⟩⟩ := ws_st_cells hG2 hp2 hwu2 hnn
            refine ⟨h1, ?_⟩
            have hrd : MemSafe.rd u3.memory (w + BitVec.ofNat 64 32) = MemSafe.rd u2.memory (w + BitVec.ofNat 64 32) := by
              unfold MemSafe.rd; change (match st3.memory _ with | .word v => v) = _; rw [hm3]; rfl
            rw [hrd]; exact h2
          have hrec_keep := isRec_keep_stCnt (p0 := p2) (p1 := p3) (REC := REC) (KB := KB)
            hG3 hp3' (lk_set_self _ _ _) ((lk_set_ne _ _ (by decide)).trans hkb2)
            ⟨va, vb, vc, vd, (lk_set_ne _ _ (by decide)).trans hv2⟩
            hBlk ⟨oK2, hoK2, hKb2.trans hKb1', hKt2.trans hKt1'⟩
            ⟨oI2, hoI2, by
              unfold gword at hIg2 ⊢
              change (match st3.globals.lookup (nm "bal_idx_stor") with | some (.val (.word w)) => some w | _ => none) = _
              rw [hgl3 _ (by decide)]; exact hIg2,
              hIt2.trans hIt1'⟩ hWS_bel
          exact hoare_post hrec_keep fun r t' _ _ h v' hv' =>
            keepStCnt_trans hhk3 (h v' hv')
        exact hH_suf u2 ht rfl (by rw [hvret]; trivial) vret hvret
  exact main s0 hs0 rfl hg0

/-! ## 6. Amortized `ubInnerRest` (`ir_amort`) -/

/-- `ubInnerRest` with the typed (`G`) prices of `add_storage_write` / `remove_storage_write`. -/
def bIRG : Nat := 1 + 0 + max (1 + Bal.bAswG + 0) (1 + Bal.rswPG + 0)

theorem ir_amort {a2 b2 c2 a3 b3 c3 IDX : BitVec 64} :
    AmortCostP σ guestCtx
      (fun s => s.locals.lookup (nm "s2") = some (wv [a2, b2, c2]) ∧
        s.locals.lookup (nm "e") = some (wv [a3, b3, c3]) ∧
        s.locals.lookup (nm "idx") = some (.val (.word IDX)) ∧
        ∃ Γ p, G guestC (guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
          Bal.BalNN s Γ ∧ Bal.SrcKey Γ b2 20 tHTd20 ∧ Bal.SrcKey Γ b3 32 tHTl32)
      ubInnerRest bIRG bIRG := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hH := hF.hH
  have hEqAm : AmortCalleeCostP σ guestCtx (nm "u256_eq") (fun _ _ => True) 0 0 :=
    amortCallee_of_cost_keepStCnt
      (Inv.calleeCostP_of_calleeCost
        (calleeCost_of_tbl (InitECandidate.Solver.Walk.tblH_sound (σ := σ)) (by decide_cbv)))
      (fun _ _ _ => trivial)
      (FunSpec.mono (pure_keep_stCnt (by decide_cbv)) fun _ _ _ _ h _ _ _ => h)
  have hAswAm : AmortCalleeCostP σ guestCtx (nm "add_storage_write")
      (fun vs s => ∃ Γ p, G guestC (guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧ Bal.SwPre vs s Γ)
      Bal.bAswG Bal.bAswG :=
    amortCallee_of_cost_keepStCnt
      (Bal.asw_calleeG (σ := σ))
      (fun _ _ h => h)
      (FunSpec.mono asw_keep_stCnt fun _ _ _ _ h ⟨Γ, p, hG, hp, hpre⟩ v hv => h Γ p hG hp hpre v hv)
  have hRswAm : AmortCalleeCostP σ guestCtx (nm "remove_storage_write")
      (fun vs s => ∃ Γ p, G guestC (guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧ Bal.RsPre vs s Γ)
      Bal.rswPG Bal.rswPG :=
    amortCallee_of_cost_keepStCnt
      (Bal.rsw_calleeG (σ := σ))
      (fun _ _ h => h)
      (FunSpec.mono rsw_keep_stCnt fun _ _ _ _ h ⟨Γ, p, hG, hp, hpre⟩ v hv => h Γ p hG hp hpre v hv)
  unfold ubInnerRest bIRG
  refine AmortCostP.mono
    (Bn := 1 + 0 + max (1 + Bal.bAswG) (1 + Bal.rswPG))
    (Ba := max (1 + 0) (1 + 0 + max (1 + Bal.bAswG) (1 + Bal.rswPG))) ?_
    (by decide +kernel) (by decide +kernel)
  refine amort_dec fun s _ ⟨hs2, he, hidx, Γ, p, hG, hp, hBal, hk2, hk3⟩ vpost hvpost hsh => ?_
  obtain ⟨ws, hws, rfl⟩ := eq_wv_of_shapeEq' (k := 4) (by
    have := (shapeEqHOL_eq_true _ _).mp hsh; exact (shapeEqHOL_eq_true _ _).mpr this.symm)
  match ws, hws with
  | [A, B, C, D], _ =>
  set u1 := setVarHOLFinite (nm "post_v") (wv [A, B, C, D]) s with hu1
  refine amort_decCall hEqAm (fun _ _ _ _ _ _ => trivial)
    ((MemSafe.summ_funSpec Bal.u256_cs).and (Bal.funSpec_bal_gw4 hF.hX (f := nm "u256_eq") (by decide_cbv))) ?_
  intro u _ hu vs1 hvs1 cal1 v1 st1 ⟨hSum1, hgw1⟩ _
  rcases hu.symm with rfl
  have hGe1 : G guestC (guestHooksR (σ := σ)) Γ (callEntryStateHOLFinite u1 cal1) :=
    Struct.G_congr (s := s) hH rfl rfl rfl rfl hG
  have hpe1 : ptrsOf (callEntryStateHOLFinite u1 cal1) = some p := (Frames.ptrsOf_congr rfl).trans hp
  obtain ⟨Γ1, q1, p1, hc1, -⟩ := hSum1 (by simp [Good]) (by simp [Abortive]) Γ hGe1
    ⟨p, hpe1, Band3.hargs_any (by simp [Bal.u256Sg]) rfl hvs1⟩ (fun c hc => by cases hc)
  have hG1 := hc1.2.2.2.2.2.1
  have hp1 := hc1.2.1
  have hBal1 : Bal.BalNN st1 Γ1 := by
    obtain ⟨T0, hT0, hT0t, hbal⟩ := hBal
    obtain ⟨T1, hT1, hT1b, hT1t, -⟩ := hc1.2.2.2.1 T0 hT0
    exact ⟨T1, hT1, hT1t.trans hT0t, by unfold gword at hbal ⊢; rw [hgw1 _ (by decide), hT1b]; exact hbal⟩
  have hk2' : Bal.SrcKey Γ1 b2 20 tHTd20 := Bal.srcKey_ext hc1.2.2.2.1 hk2
  have hk3' : Bal.SrcKey Γ1 b3 32 tHTl32 := Bal.srcKey_ext hc1.2.2.2.1 hk3
  set u2 := setVarHOLFinite (nm "eq2") v1 { st1 with locals := u1.locals } with hu2
  have hs2_2 : u2.locals.lookup (nm "s2") = some (wv [a2, b2, c2]) :=
    (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans hs2)
  have he_2 : u2.locals.lookup (nm "e") = some (wv [a3, b3, c3]) :=
    (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans he)
  have hidx_2 : u2.locals.lookup (nm "idx") = some (.val (.word IDX)) :=
    (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans hidx)
  have hpost_2 : u2.locals.lookup (nm "post_v") = some (wv [A, B, C, D]) :=
    (lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _)
  refine amort_ite ?_ ?_
  · refine amort_callD hAswAm fun t _ ⟨ht, _⟩ vs2 hvs2 cal2 => ?_
    rcases ht.symm with rfl
    obtain ⟨x1, r1, rfl, hx1, hr1⟩ := evs_cons_inv hvs2
    obtain ⟨x2, r2, rfl, hx2, hr2⟩ := evs_cons_inv hr1
    obtain ⟨x3, r3, rfl, hx3, hr3⟩ := evs_cons_inv hr2
    obtain ⟨x4, r4, rfl, hx4, hr4⟩ := evs_cons_inv hr3
    rw [evs_nil] at hr4; cases hr4
    unfold Bal.lvv at hx1 hx2 hx3 hx4
    rw [ev_rfield_wv (ws := [a2, b2, c2]) (by rw [ev_lv]; exact hs2_2) (i := 1) (by simp)] at hx1
    dsimp only [List.getElem_cons_succ, List.getElem_cons_zero] at hx1; cases hx1
    rw [ev_rfield_wv (ws := [a3, b3, c3]) (by rw [ev_lv]; exact he_2) (i := 1) (by simp)] at hx2
    dsimp only [List.getElem_cons_succ, List.getElem_cons_zero] at hx2; cases hx2
    rw [lp_ev_lv hidx_2] at hx3; cases hx3
    rw [ev_lv, hpost_2] at hx4; cases hx4
    exact ⟨Γ1, p1, Struct.G_congr (s := st1) hH rfl rfl rfl rfl hG1,
      (Frames.ptrsOf_congr rfl).trans hp1, b2, b3, IDX, A, B, C, D, rfl, hBal1, hk2', hk3'⟩
  · refine amort_callD hRswAm fun t _ ⟨ht, _⟩ vs2 hvs2 cal2 => ?_
    rcases ht.symm with rfl
    obtain ⟨x1, r1, rfl, hx1, hr1⟩ := evs_cons_inv hvs2
    obtain ⟨x2, r2, rfl, hx2, hr2⟩ := evs_cons_inv hr1
    obtain ⟨x3, r3, rfl, hx3, hr3⟩ := evs_cons_inv hr2
    rw [evs_nil] at hr3; cases hr3
    unfold Bal.lvv at hx1 hx2 hx3
    rw [ev_rfield_wv (ws := [a2, b2, c2]) (by rw [ev_lv]; exact hs2_2) (i := 1) (by simp)] at hx1
    dsimp only [List.getElem_cons_succ, List.getElem_cons_zero] at hx1; cases hx1
    rw [ev_rfield_wv (ws := [a3, b3, c3]) (by rw [ev_lv]; exact he_2) (i := 1) (by simp)] at hx2
    dsimp only [List.getElem_cons_succ, List.getElem_cons_zero] at hx2; cases hx2
    rw [lp_ev_lv hidx_2] at hx3; cases hx3
    exact ⟨Γ1, p1, Struct.G_congr (s := st1) hH rfl rfl rfl rfl hG1,
      (Frames.ptrsOf_congr rfl).trans hp1, b2, b3, IDX, rfl, hBal1⟩

end InitECandidate.Solver.Band6.WgsAmort
