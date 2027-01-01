import InitECandidate.Solver.Tight2.BuilderAccounts
import InitECandidate.Solver.Tight2.ChangeLists
import InitECandidate.Solver.Tight2.Band6AmGm
import InitECandidate.Solver.Improvements.BoundedInitializedLoop

/-!
# Account changes with list bounds from the heap

Use the selected field of a typed account descriptor to identify the
backing array for every removal. A scan visits at most the number of
allocated records. Only its exit can move an element. The nonce scan
also retains the loaded length until it finishes.
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Tight2.BuilderPruned
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Spec.Inv
open InitECandidate.Solver.MemSafe hiding Mem rd InR ModifiesOnly
open InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Hooks
open InitECandidate.Solver.MemSafe.HtabEntries
open InitECandidate.Solver.MemSafe.Bal hiding gcCaps gcSig
open InitECandidate.Solver.Band6.KeepStCnt
open InitECandidate.Solver.Band6
open InitECandidate.Solver.HpAm

variable {σ : Type}

section
open InitECandidate.Solver.Htab

abbrev bSkSplit : Nat := (1 + Copy.Tiny.splitCopy 20 + 0) + ((1 + Copy.Tiny.splitCopy 32 + 0) + 0)

theorem sk_make_split : CalleeCost σ guestCtx (nm "sk_make") bSkSplit := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -, -, rfl, -⟩ := lookupCode_two code_sk_make (by decide) hl
  refine Inv.cost_of_costP_true ?_
  unfold skBody bSkSplit
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) ?_
  · refine Inv.costP_callD (Copy.Tiny.memcpy_split (M := 20) (by decide) guestCtx_code) fun s _ _ vs' hvs' _ => ?_
    obtain ⟨_, r1, rfl, -, h1⟩ := evs_cons_inv hvs'
    obtain ⟨_, r2, rfl, -, h2⟩ := evs_cons_inv h1
    obtain ⟨_, r3, rfl, h3, -⟩ := evs_cons_inv h2
    rw [ev_cw] at h3; cases h3
    exact ⟨BitVec.ofNat 64 20, rfl, by decide⟩
  · refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))
    refine Inv.costP_callD (Copy.Tiny.memcpy_split (M := 32) (by decide) guestCtx_code) fun s _ _ vs' hvs' _ => ?_
    obtain ⟨_, r1, rfl, -, h1⟩ := evs_cons_inv hvs'
    obtain ⟨_, r2, rfl, -, h2⟩ := evs_cons_inv h1
    obtain ⟨_, r3, rfl, h3, -⟩ := evs_cons_inv h2
    rw [ev_cw] at h3; cases h3
    exact ⟨BitVec.ofNat 64 32, rfl, by decide⟩

end

section
open InitECandidate.Solver.M6
open InitECandidate.Solver.M6.GetAcctG
open InitECandidate.Solver.Band3.WsShortFastG

private def gcTbl : CPriceTbl :=
  ⟨[(nm "sk_make", bSkSplit)],
   [(nm "ws_get_code", Tight2.WsGetCodeFast.bWsGetCodeFast)], []⟩

private theorem gcTbl_sound : CPriceTblSound σ gcTbl where
  hu f B h := by
    simp only [gcTbl, List.mem_singleton] at h
    cases h; exact sk_make_split
  hw f B h := by
    simp only [gcTbl, List.mem_singleton] at h
    cases h; exact Tight2.WsGetCodeFast.ws_get_code_cost_G
  hc _ _ _ _ h := by simp [gcTbl] at h

private def gcCheck : CEnv := ⟨upg guestC gcCaps, miniTab, gcSig, gcCaps⟩

private def gcTail : Nat :=
  0 + (1 + Htab.bGetFast + (0 + ((1 + Htab.bGetFast + 0) +
    (0 + (1 + bSkSplit + ((1 + Htab.bSetFast + 0) + (1 + Tight2.WsGetCodeFast.bWsGetCodeFast + 0)))))))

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

end

private theorem lst_obj_size_le {p : Ptrs} {Γ : Gam} {x : Obj}
    (hord : p.Ordered) (hL : Layout guestC p Γ) (hx : x ∈ Γ) : x.size ≤ heapSpanBytes := by
  have hlive := (hL.1 x hx).2.2.2.2
  rcases hord with ⟨h1, h2, h3, h4, h5, -⟩
  cases hreg : (guestC.ty x.ty).region <;> rw [hreg] at hlive <;>
    simp only [Region.Live, heapSpanBytes, MemSafe.heapBase, MemSafe.heapEnd, MemSafe.scratchEnd] at hlive h1 h2 h3 h4 h5 ⊢ <;> omega

private theorem typedLength {m : Nat} {Γ : Gam} {L : Obj} {s : State σ}
    (hG : G guestC (guestHooksR (σ := σ)) Γ s) (hLΓ : L ∈ Γ) (hLt : L.ty ∈ balLstTys)
    (hE : lstE L.ty = m) (hm : 16 ≤ m) :
    (lN s.memory L).toNat ≤ heapSpanBytes / m := by
  obtain ⟨p, -, hord, hLay, -, -, -, hW⟩ := id hG
  have hLt' : L.ty ∈ lstTys := (show ∀ t ∈ balLstTys, t ∈ lstTys by decide) L.ty hLt
  have hlw : lstW Γ s L := lstHooks_guestR.get Γ s L hLt' (hW L hLΓ)
  obtain ⟨-, -, -, hNleC, _, x, hx, -, -, hsz⟩ := hlw
  have hxspan : x.size ≤ heapSpanBytes := lst_obj_size_le hord hLay hx
  rw [hE] at hsz
  apply (Nat.le_div_iff_mul_le (by omega : 0 < m)).mpr
  have hmul := Nat.mul_le_mul_left m hNleC
  rw [Nat.mul_comm]
  exact le_trans hmul (le_trans hsz hxspan)

open InitECandidate.Solver.Tight2.ChangeLists (EnsArg0)

private theorem cost_ad {P : State σ → Prop} {body : ProgHOL 64} {B j ty : Nat}
    (hj : j < 5) (ht : adTy.slot j = .ptr ty)
    (hpre : ∀ s, P s → ∃ ADDR IDX : BitVec 64,
      s.locals.lookup (nm "addr") = some (.val (.word ADDR)) ∧
      s.locals.lookup (nm "idx") = some (.val (.word IDX)) ∧ EnsPreT [.val (.word ADDR)] s)
    (hk : ∀ (u : State σ) (Γ : Gam) (L : Obj) (IDX : BitVec 64),
      G guestC (guestHooksR (σ := σ)) Γ u → L ∈ Γ → L.ty = ty →
      u.locals.lookup (nm "idx") = some (.val (.word IDX)) →
      (∀ w, ev u (adLd (8*j)) = some w → w = .val (.word L.base)) →
      Inv.CostP σ guestCtx (fun t => t = u) body B) :
    Inv.CostP σ guestCtx P (.decCall (nm "ad") .one (nm "bal_ensure_account")
      [lv (nm "addr")] body) (1 + bEnsT + B) := by
  have hH := guestHooksR_lawful (σ := σ)
  have hcall : ∀ s, P s → ∀ vs, evs s [lv (nm "addr")] = some vs →
      ∀ cal, EnsPreT vs (callEntryStateHOLFinite s cal) := by
    intro s hs vs hvs cal
    obtain ⟨ADDR, -, ha, -, Γ, p, hG, hp, hEa⟩ := hpre s hs
    rw [evs_cons (lp_ev_lv ha) evs_nil] at hvs; cases hvs
    exact ⟨Γ, p, Struct.G_congr (s := s) hH rfl rfl rfl rfl hG, (Frames.ptrsOf_congr rfl).trans hp,
      hEa⟩
  refine Band.costP_decCall (ens_cost_typed (σ := σ)) (fun s _ => hcall s)
    (sumRel_fun (sumSpec_bal_ensure_account (σ := σ))) ?_
  intro s _ hs vs hvs cal v st hrel _ hsh
  obtain ⟨ADDR, IDX, ha, hi, -⟩ := hpre s hs
  obtain ⟨Γ, p, hG, hp, hEa⟩ := hcall s hs vs hvs cal
  rw [evs_cons (lp_ev_lv ha) evs_nil] at hvs; cases hvs
  obtain ⟨Γ', _, _, hc, hpost⟩ := hrel (by simp [Good]) (by simp [Abortive]) Γ hG
    ⟨p, hp, argsOK_any1⟩ hEa
  obtain ⟨-, AD, rfl, o, ho, hob, hot⟩ := hpost v rfl
  let u := setVarHOLFinite (nm "ad") (.val (.word AD)) { st with locals := s.locals }
  have hGu : G guestC (guestHooksR (σ := σ)) Γ' u :=
    Struct.G_congr (s := st) hH rfl rfl rfl rfl hc.2.2.2.2.2.1
  obtain ⟨_, _, _, hLay, hFl, -⟩ := id hGu
  have hsz : 8 * j + 8 ≤ o.size := by
    have := (hLay.1 o ho).2.2.2.1; rw [hot] at this
    have h40 : (guestC.ty tAD).minSz = 40 := by decide
    omega
  have hfit := hFl o ho j hsz
  rw [hot, show (guestC.ty tAD) = adTy from rfl, ht] at hfit
  obtain ⟨L, hL, hLb, hLt⟩ := hfit
  have hcell : o.cell j = AD + BitVec.ofNat 64 (8*j) := by unfold Obj.cell; rw [hob]
  rw [hcell] at hLb
  refine hk u Γ' L IDX hGu hL hLt ((lk_set_ne _ _ (by decide)).trans hi) ?_
  intro w hw
  have hlad : u.locals.lookup (nm "ad") = some (.val (.word AD)) := lk_set_self _ _ _
  have hv := lp_ev_ld (ev_add2 (lp_ev_lv hlad) (ev_cw _ (8*j))) hw
  rw [← hLb] at hv
  exact hv

private def ncLoopBodyT : ProgHOL 64 :=
  .seq (.ite (.cmp .equal (.load .one ncEl) (lv (nm "idx")))
    (.seq (.ite (.cmp .lower (.load .one ncEl8) (lv (nm "new_nonce")))
      (.store ncEl8 (lv (nm "new_nonce"))) .skip) (.return (cw 0))) .skip)
    (.assign .local (nm "i") (.op .add [lv (nm "i"), cw 1]))

/-! A nonce scan writes only on a hit, which returns immediately.
The miss path preserves the typed list for the following push. -/

private def NSafe (Γ : Gam) (L : Obj) (s : State σ) : Prop :=
  G guestC (guestHooksR (σ := σ)) Γ s ∧ s.locals.lookup (nm "l") = some (.val (.word L.base))

private theorem nonce_scan {Γ : Gam} {L : Obj} :
    Hoare σ guestCtx (NSafe Γ L) ncLoop (fun r t => r = none → NSafe Γ L t) := by
  unfold ncLoop
  refine hoare_while (I := NSafe Γ L) (fun s h => h) ?_ (fun _ _ h _ _ => h)
  refine hoare_seq (R := fun r t => (r = none ∧ NSafe Γ L t) ∨ ∃ v, r = some (.returned v)) ?_ ?_ ?_
  · refine hoare_ite ?_ (hoare_skip fun t _ h => Or.inl ⟨rfl, h.1.1⟩)
    refine hoare_seq (R := fun r _ => r = none) ?_ (fun _ _ _ hr _ h => absurd h hr) ?_
    · exact hoare_ite (hoare_store fun _ _ _ _ _ _ _ _ _ => rfl) (hoare_skip fun _ _ _ => rfl)
    · exact hoare_return fun _ _ _ v _ => Or.inr ⟨v, rfl⟩
  · intro r t _ hr _ h
    rcases h with ⟨h, -⟩ | ⟨v, rfl⟩
    · exact absurd h hr
    · exact ⟨by simp, by simp, by simp, by simp⟩
  · refine hoare_assign fun t _ h w hw _ => ?_
    rcases h with ⟨-, hG, hl⟩ | ⟨_, hv⟩
    · exact ⟨fun _ => ⟨Struct.G_congr (s := t) guestHooksR_lawful rfl rfl rfl rfl hG,
          (lk_set_ne _ _ (by decide)).trans hl⟩, by simp, by simp, by simp⟩
    · cases hv

def nonceCost : Nat :=
  1 + bEnsT + ((heapSpanBytes / 16) * (0 + 1) + (1 + bLpFast + 0))

theorem anc_cost :
    Inv.CalleeCostP σ guestCtx (nm "add_nonce_change") EnsArg0 nonceCost := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, C, rfl, -, sb, -, hA, hB, -⟩ :=
    Spec.lookupCode_three code_add_nonce_change (by decide) (by decide) (by decide) hl
  obtain ⟨I, rfl⟩ := val_of_shapeEq_one sb
  unfold ncBody nonceCost
  refine cost_ad (j := 3) (ty := tLSTn) (by decide) (by decide) ?_ ?_
  · rintro s ⟨hloc, ADDR, h0, hEa⟩
    simp only [List.getElem?_cons_zero, Option.some.injEq] at h0; subst h0
    exact ⟨ADDR, I, by rw [hloc]; exact hA, by rw [hloc]; exact hB, hEa⟩
  intro u Γ L IDX hG hL hLt hi hld
  unfold ncRest ncTail
  refine Inv.costP_dec fun t _ ht v hv _ => ?_
  subst t
  have hv' := hld v hv; subst hv'
  refine Inv.costP_dec fun s1 _ hs1 vn hvn _ => ?_
  subst hs1
  have hn := lp_ev_ld (ev_add2 (lp_ev_lv (lk_set_self u (nm "l") (.val (.word L.base)))) (ev_cw _ 8)) hvn
  change vn = .val (.word (lN u.memory L)) at hn
  subst vn
  refine Inv.costP_dec fun s2 _ hs2 vp _ _ => ?_
  subst hs2
  refine Inv.costP_dec fun s3 _ hs3 vi hvi _ => ?_
  subst hs3
  rw [ev_cw] at hvi
  cases hvi
  have hBody : Cost σ guestCtx ncLoopBodyT 0 := by
    unfold ncLoopBodyT
    exact (cost_seq (cost_ite (cost_seq (cost_ite (cost_store _ _) cost_skip) (cost_return _)) cost_skip)
      (cost_assign _ _ _)).mono (by omega)
  have hloop := BoundedInitializedLoop.costP_while_local_cap (I := fun _ => True)
    (i := nm "i") (cap := nm "n") (C := heapSpanBytes / 16) (fun _ _ => trivial)
    (Inv.costP_of_cost hBody) (fun _ _ _ _ _ => trivial)
    (noContB_sound _ (by decide_cbv)) (stepsB_sound (nm "i") true _ (by decide_cbv))
    (keepsB_sound (nm "n") _ (by decide_cbv))
  refine Inv.costP_seq (R := NSafe Γ L) (Inv.CostP.pre hloop ?_) (hoare_pre nonce_scan ?_) ?_
  · rintro t _ ht
    subst ht
    refine ⟨trivial, ⟨0#64, lk_set_self _ _ _, by decide⟩, ⟨lN u.memory L, ?_, ?_⟩⟩
    · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_self]
    · exact typedLength hG hL (by rw [hLt]; decide) (by rw [hLt]; decide) (by decide)
  · rintro t _ ht
    subst ht
    refine ⟨Struct.G_congr (s := u) guestHooksR_lawful rfl rfl rfl rfl hG, ?_⟩
    rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_self]
  · refine Band.costP_decCall (lst_push_cost_G (σ := σ)) ?_ (funSpec_true _)
      (fun _ _ _ _ _ _ _ _ _ _ _ => Inv.costP_of_cost
        (cost_seq (cost_store _ _) (cost_seq (cost_store _ _) (cost_return _))))
    rintro t _ ⟨hGt, hlt⟩ vs' hvs' cal
    rw [evs_cons (lp_ev_lv hlt) (evs_cons (ev_cw _ 16) evs_nil)] at hvs'; cases hvs'
    exact ⟨Γ, L, Struct.G_congr (s := t) guestHooksR_lawful rfl rfl rfl rfl hGt, hL,
      by rw [hLt]; decide, by rw [hLt]; rfl⟩

section
open InitECandidate.Solver.BalR

private theorem blr_lb_cost40 {E P : BitVec 64} (hE : E.toNat ≤ 40) :
    Inv.CostP σ guestCtx (fun s => BI E P s ∧ CondTrue s (.cmp .less (.var .local (nm "i")) (.var .local (nm "n"))))
      blrLB bBlrExit40 := by
  rw [e_lb]
  refine Inv.costP_seq (R := fun _ => True) (Inv.costP_ite ?_ (Inv.costP_of_cost cost_skip))
    (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_assign _ _ _))
  rw [e_then]
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_seq (cost_store _ _) (cost_return _)))
  rw [e_copy]
  refine Inv.costP_ite (Inv.costP_callD (Copy.Tiny.memcpy_split (M := 40) (by decide) guestCtx_code) ?_) (Inv.costP_of_cost cost_skip)
  rintro t _ ⟨⟨⟨hE', -⟩, -⟩, -⟩ vs hvs _
  obtain ⟨x1, r1, rfl, -, h1⟩ := evs_cons_inv hvs
  obtain ⟨x2, r2, rfl, -, h2⟩ := evs_cons_inv h1
  obtain ⟨x3, r3, rfl, e3, -⟩ := evs_cons_inv h2
  have : ev t (.var .local (nm "esz")) = some (.val (.word E)) := hE'.1
  rw [this] at e3; cases e3
  exact ⟨E, rfl, hE⟩

end

private def PreB (m : Nat) (vs : List (ValueHOL 64)) (s : State σ) : Prop :=
  ∃ (Γ : Gam) (L : Obj) (idx : BitVec 64),
    G guestC (guestHooksR (σ := σ)) Γ s ∧ L ∈ Γ ∧ L.ty ∈ balLstTys ∧ lstE L.ty = m ∧
    vs = [.val (.word L.base), .val (.word (BitVec.ofNat 64 m)), .val (.word idx)]

private theorem blr_cost_G {m : Nat} (h40 : m ≤ 40) (h16 : 16 ≤ m) :
    Inv.CalleeCostP σ guestCtx (nm "bal_list_remove_idx") (PreB m) (bBlr40GN (heapSpanBytes / m)) := by
  let Nmax := heapSpanBytes / m
  have hNmax : Nmax ≤ heapSpanBytes / 16 := Nat.div_le_div_left h16 (by decide)
  have hKeepEsz : keepsB (nm "esz") BalR.blrLB = true := by unfold BalR.blrLB; decide
  have hKeepN : keepsB (nm "n") BalR.blrLB = true := by unfold BalR.blrLB; decide
  have hKeepP : keepsB (nm "p") BalR.blrLB = true := by unfold BalR.blrLB; decide
  have hStepI : stepsB (nm "i") true BalR.blrLB = true := by unfold BalR.blrLB; decide
  have hSlt : ∀ a b : BitVec 64, a.toNat < 2 ^ 63 → b.toNat < 2 ^ 63 →
      Flapjack.Compiler.Encoders.Asm.wordCmpHOL .less a b = true → a.toNat < b.toNat := by
    intro a b ha hb h
    have h1 : a.toNat < 9223372036854775808 := by omega
    have h2 : b.toNat < 9223372036854775808 := by omega
    simpa [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, Flapjack.Compiler.Encoders.Asm.holAsmSignedLess, h1, h2] using h
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, C, rfl, -, -, -, hA, hB, -⟩ :=
    Spec.lookupCode_three BalR.code_blr (by decide) (by decide) (by decide) hl
  intro s0 hs0 ⟨hloc, Γ, L, idx, hG0, hLΓ, hLt, hE, hvs⟩ hg0
  have hNle : (lN s0.memory L).toNat ≤ Nmax := typedLength hG0 hLΓ hLt hE h16
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl, rfl⟩ := hvs
  have hl0 : s0.locals.lookup (nm "l") = some (.val (.word L.base)) := by rw [hloc]; exact hA
  have hesz0 : s0.locals.lookup (nm "esz") = some (.val (.word (BitVec.ofNat 64 m))) := by rw [hloc]; exact hB
  have hNle_max : (lN s0.memory L).toNat ≤ heapSpanBytes / 16 := le_trans hNle hNmax
  suffices H : Inv.CostP σ guestCtx (fun s => s = s0) BalR.blrBody (bBlr40GN Nmax) from H s0 hs0 rfl hg0
  rw [BalR.e_blr]
  unfold bBlr40GN
  refine Inv.costP_dec fun s1 _ hs1 v1 hv1 _ => ?_
  subst s1
  have hv1' : v1 = .val (.word (lN s0.memory L)) := lp_ev_ld (ev_add2 (lp_ev_lv hl0) (ev_cw s0 8)) hv1
  subst hv1'
  refine Inv.costP_dec fun s2 _ hs2 v2 hv2 _ => ?_
  subst s2
  have hv2' : v2 = .val (.word (lP s0.memory L)) := by
    have hl2 : (setVarHOLFinite (nm "n") (.val (.word (lN s0.memory L))) s0).locals.lookup (nm "l") =
        some (.val (.word L.base)) := (lk_set_ne _ _ (by decide)).trans hl0
    exact lp_ev_ld (ev_add2 (lp_ev_lv hl2) (ev_cw _ 0)) hv2
  subst hv2'
  refine Inv.costP_dec fun s3 _ hs3 v3 hv3 _ => ?_
  subst s3
  rw [ev_cw] at hv3; cases hv3
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))
  let InvB : State σ → Prop := fun u =>
    u.locals.lookup (nm "esz") = some (.val (.word (BitVec.ofNat 64 m))) ∧
    u.locals.lookup (nm "p") = some (.val (.word (lP s0.memory L))) ∧
    u.locals.lookup (nm "n") = some (.val (.word (lN s0.memory L))) ∧
    ∃ iv : BitVec 64, iv.toNat ≤ (lN s0.memory L).toNat ∧ u.locals.lookup (nm "i") = some (.val (.word iv))
  let μB : State σ → Nat := fun u =>
    match u.locals.lookup (nm "i") with
    | some (.val (.word iv)) => (lN s0.memory L).toNat - iv.toNat
    | _ => 0
  refine (BalR.costP_while_split (I := InvB) (Bc := 0) (Be := bBlrExit40) μB Nmax
    (fun _ h => h) (fun _ => rfl)
    (fun s hs _ _ hcomp => by simpa using BalR.blr_lb_cont_zero hs hcomp)
    ((blr_lb_cost40 (E := BitVec.ofNat 64 m) (P := lP s0.memory L) (by rw [BitVec.toNat_ofNat]; exact le_trans (Nat.mod_le _ _) h40)).pre
      fun u _ ⟨⟨hesz, hp, _, iv, _, hi⟩, hc⟩ => ⟨⟨hesz, hp, iv, hi⟩, hc⟩)
    ?_ ?_ ?_).pre ?_
  · intro u _ ⟨⟨hesz, hp, hn, iv, hiv, hi⟩, hc⟩ _ hcomp
    obtain ⟨w, hw, hw0⟩ := hc
    obtain ⟨a, b, ha, hb, hab⟩ := cmp_true hw hw0
    change ev u (lv (nm "i")) = _ at ha; change ev u (lv (nm "n")) = _ at hb
    rw [ev_lv, hi] at ha; rw [ev_lv, hn] at hb; cases ha; cases hb
    have hlt : iv.toNat < (lN s0.memory L).toNat :=
      hSlt iv (lN s0.memory L) (by unfold heapSpanBytes MemSafe.heapEnd MemSafe.heapBase at hNle_max; omega)
        (by unfold heapSpanBytes MemSafe.heapEnd MemSafe.heapBase at hNle_max; omega) hab
    have hex : LoopExit (evaluateHOLFiniteState (decClockHOLFinite u) BalR.blrLB).1 := by
      rcases hcomp with h | h <;> simp [LoopExit, h]
    have hi' := stepsB_sound (nm "i") true BalR.blrLB hStepI (decClockHOLFinite u) iv hi hcomp
    have hadd : (iv + 1).toNat = iv.toNat + 1 := by
      have h1 : (1 : BitVec 64).toNat = 1 := rfl
      rw [BitVec.toNat_add, h1]; unfold heapSpanBytes MemSafe.heapEnd MemSafe.heapBase at hNle_max; omega
    exact ⟨(keepsB_sound (nm "esz") BalR.blrLB hKeepEsz _ hex).trans hesz,
      (keepsB_sound (nm "p") BalR.blrLB hKeepP _ hex).trans hp,
      (keepsB_sound (nm "n") BalR.blrLB hKeepN _ hex).trans hn,
      iv + 1, by omega, by simpa [stepFun] using hi'⟩
  · intro u _ ⟨_, _, _, iv, _, hi⟩ _
    simp only [μB, hi]; omega
  · intro k u _ ⟨⟨_, _, hn, iv, hiv, hi⟩, hc, hk⟩ _ hcomp
    obtain ⟨w, hw, hw0⟩ := hc
    obtain ⟨a, b, ha, hb, hab⟩ := cmp_true hw hw0
    change ev u (lv (nm "i")) = _ at ha; change ev u (lv (nm "n")) = _ at hb
    rw [ev_lv, hi] at ha; rw [ev_lv, hn] at hb; cases ha; cases hb
    have hlt : iv.toNat < (lN s0.memory L).toNat :=
      hSlt iv (lN s0.memory L) (by unfold heapSpanBytes MemSafe.heapEnd MemSafe.heapBase at hNle_max; omega)
        (by unfold heapSpanBytes MemSafe.heapEnd MemSafe.heapBase at hNle_max; omega) hab
    have hi' := stepsB_sound (nm "i") true BalR.blrLB hStepI (decClockHOLFinite u) iv hi hcomp
    have hadd : (iv + 1).toNat = iv.toNat + 1 := by
      have h1 : (1 : BitVec 64).toNat = 1 := rfl
      rw [BitVec.toNat_add, h1]; unfold heapSpanBytes MemSafe.heapEnd MemSafe.heapBase at hNle_max; omega
    simp only [μB, hi] at hk
    simp only [μB, hi', stepFun, if_true, hadd]; omega
  · rintro t _ rfl
    refine ⟨?_, ?_, ?_, 0#64, Nat.zero_le _, lk_set_self _ _ _⟩
    · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hesz0
    · rw [lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
    · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _

section
variable {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs}

private theorem rc_tail_cost
    {a b IDX : BitVec 64} {k0 ty E : Nat} (hk0 : k0 < 5) (hty : adTy.slot k0 = .ptr ty) (hlt : ty ∈ balLstTys)
    (hE : lstE ty = E) (h40 : E ≤ 40) (h16 : 16 ≤ E) :
    Inv.CostP σ guestCtx (RcT s0 Γ0 p0 a b k0 E IDX)
      (.seq (callD (nm "bal_list_remove_idx")
        [.load .one (.op .add [.rfield 1 (lv (nm "m")), lv (nm "which")]), lv (nm "esz"), lv (nm "idx")])
        (.return (cw 0))) ((1 + bBlr40GN (heapSpanBytes / E) + 0) + 0) := by
  refine Inv.costP_seq (R := fun _ => True) (Inv.costP_callD (blr_cost_G h40 h16) ?_)
    (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))
  rintro s _ ⟨hm, hwh, hes, hix, Γ, hT, _, o, ho, hob, hot⟩ vs hvs callee
  obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs
  obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
  obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
  rw [evs_nil] at hr3
  cases hr3
  have hrf : ev s (.rfield 1 (lv (nm "m"))) = some (.val (.word b)) :=
    ev_rfield_wv (ws := [a, b]) (by rw [ev_lv]; exact hm) (i := 1) (by simp)
  have ha1' := lp_ev_ld (ev_add2 hrf (Mpt.Leaves.ev_lv' hwh)) ha1
  subst ha1'
  rw [Mpt.Leaves.ev_lv' hes] at ha2
  cases ha2
  rw [Mpt.Leaves.ev_lv' hix] at ha3
  cases ha3
  have hGT := Struct.trk_G hT
  obtain ⟨_, _, _, hLayT, hFlT, _⟩ := id hGT
  have hsz : 8 * k0 + 8 ≤ o.size := by
    have := (hLayT.1 o ho).2.2.2.1
    rw [hot] at this
    have h40 : (guestC.ty tAD).minSz = 40 := by decide
    omega
  have hfit := hFlT o ho k0 hsz
  rw [hot, show (guestC.ty tAD) = adTy from rfl, hty] at hfit
  obtain ⟨L, hL, hLb, hLt⟩ := hfit
  have hcell : o.cell k0 = b + BitVec.ofNat 64 (8 * k0) := by unfold Obj.cell; rw [hob]
  rw [hcell] at hLb
  exact ⟨Γ, L, IDX, Struct.G_congr (s := s) guestHooksR_lawful rfl rfl rfl rfl hGT, hL,
    by rw [hLt]; exact hlt, by rw [hLt]; exact hE, by rw [hLb]⟩

end

def removeCost (m : Nat) : Nat :=
  1 + Htab.bGetFast + (0 + ((1 + bBlr40GN (heapSpanBytes / m) + 0) + 0))

def BrcPreG (m : Nat) (vs : List (ValueHOL 64)) (s : State σ) : Prop :=
  ∃ (Γ : Gam) (ADDR IDX : BitVec 64) (k0 ty : Nat),
    G guestC (guestHooksR (σ := σ)) Γ s ∧ BalNN s Γ ∧ k0 < 5 ∧ adTy.slot k0 = .ptr ty ∧
    ty ∈ balLstTys ∧ lstE ty = m ∧ m ≤ 40 ∧ 16 ≤ m ∧
    vs = [.val (.word ADDR), .val (.word (BitVec.ofNat 64 (8*k0))),
      .val (.word (BitVec.ofNat 64 m)), .val (.word IDX)]

theorem brc_cost (m : Nat) :
    Inv.CalleeCostP σ guestCtx (nm "bal_remove_change") (BrcPreG m) (removeCost m) := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hH := hF.hH
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, C, D, rfl, -, -, -, -, hA, hB, hC, hD⟩ :=
    Bn.lookupCode_four code_bal_remove_change (by decide) hl
  intro s0 hs0 ⟨hloc, Γ0, ADDR, IDX, k0, ty, hG0, ⟨T0, hT0, hT0t, hbal⟩,
      hk0, hty, hlt, hE, h40, h16, hvs⟩ hg0
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl, rfl, rfl⟩ := hvs
  obtain ⟨p0, hp0, -⟩ := id hG0
  have hla : s0.locals.lookup (nm "addr") = some (.val (.word ADDR)) := by rw [hloc]; exact hA
  have hlw : s0.locals.lookup (nm "which") = some (.val (.word (BitVec.ofNat 64 (8*k0)))) := by rw [hloc]; exact hB
  have hle : s0.locals.lookup (nm "esz") = some (.val (.word (BitVec.ofNat 64 m))) := by rw [hloc]; exact hC
  have hli : s0.locals.lookup (nm "idx") = some (.val (.word IDX)) := by rw [hloc]; exact hD
  have hbal' : s0.globals.lookup (nm "bal_accounts") = some (.val (.word T0.base)) :=
    AllocImpl.lookup_of_gword hbal
  suffices H : Inv.CostP σ guestCtx (fun t => t = s0) rcBody (removeCost m) from H s0 hs0 rfl hg0
  unfold rcBody removeCost
  refine Band.costP_decCall (Htab.htab_get_cost_fast (σ := σ)) ?_
    (FunSpec.and (funSpec_get_j (σ := σ) hF.hX) (funSpec_get_fits (σ := σ) (th := tHTd20) (by decide))) ?_
  · intro s _ hs vs hvs cal
    subst s
    rw [evs_cons (show ev s0 gBal = some (.val (.word T0.base)) from ev_gv hbal')
      (evs_cons (lp_ev_lv hla) evs_nil)] at hvs
    cases hvs
    exact Htab.findPre_of_G (htabHooks_guestR (σ := σ))
      (Struct.G_congr (s := s0) hH rfl rfl rfl rfl hG0) hT0 rfl
      (by rw [hT0t]; exact hkOf_of_tab (by decide))
  intro s _ hs vs hvs callee v st ⟨⟨hm, hgl, hd, hbe, hRet⟩, hFit⟩ _ hsh
  subst s
  obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs
  obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
  rw [evs_nil] at hr2
  cases hr2
  rw [show ev s0 gBal = some (.val (.word T0.base)) from ev_gv hbal'] at ha1
  rw [Mpt.Leaves.ev_lv' hla] at ha2
  cases ha1; cases ha2
  obtain ⟨ws, hws, rfl⟩ := eq_wv_of_shapeEq' (k := 2) (by
    have := (shapeEqHOL_eq_true _ _).mp hsh
    exact (shapeEqHOL_eq_true _ _).mpr this)
  match ws, hws with
  | [a, b], _ =>
  have hgs : st.globals = s0.globals := AllocImpl.hfm_ext (funext hgl)
  have hGe : G guestC (guestHooksR (σ := σ)) Γ0 (callEntryStateHOLFinite s0 callee) :=
    Struct.G_congr (s := s0) hH rfl rfl rfl rfl hG0
  set u1 := setVarHOLFinite (nm "m") (wv [a, b]) { st with locals := s0.locals } with hu1
  have hT1 : Struct.Trk guestC (guestHooksR (σ := σ)) Γ0 s0 p0 (balPW Γ0 s0 p0) Γ0 u1 :=
    Struct.trk_congr hH (Struct.trk_refl hG0 hp0) hm hgs hd hbe
  have hm1 : u1.locals.lookup (nm "m") = some (wv [a, b]) := lk_set_self _ _ _
  refine Inv.costP_seq (R := fun t => t = u1 ∧ a ≠ 0)
    (Inv.costP_of_cost (cost_ite (cost_return _) cost_skip)) ?_ ?_
  · refine Spec.hoare_ite (Spec.hoare_return fun t _ _ v' _ h => by cases h) ?_
    refine Spec.hoare_skip fun t _ ⟨ht, h0⟩ _ => ?_
    subst ht
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false h0
    rw [ev_rfield_wv (ws := [a, b]) (by rw [ev_lv]; exact hm1) (i := 0) (by simp)] at hx; cases hx
    rw [ev_cw] at hy; cases hy
    refine ⟨rfl, fun h0' => ?_⟩
    subst h0'; simp [Flapjack.Compiler.Encoders.Asm.wordCmpHOL] at hxy
  refine Inv.CostP.pre (rc_tail_cost (a := a) (b := b) (IDX := IDX) (Γ0 := Γ0) (s0 := s0)
    (p0 := p0) hk0 hty hlt hE h40 h16) ?_
  rintro t _ ⟨ht, ha0⟩
  subst t
  have hfit := hFit Γ0 hGe T0.base ADDR rfl ⟨T0, hT0, rfl, hT0t⟩ _ rfl a b rfl ha0
  have hvk : valK tHTd20 = .ptr tAD := by decide
  rw [hvk] at hfit
  obtain ⟨o, ho, hob, hot⟩ := hfit
  refine ⟨hm1, ?_, ?_, ?_, Γ0, hT1, ?_, o, ho, hob, hot⟩
  · exact (lk_set_ne _ _ (by decide)).trans hlw
  · exact (lk_set_ne _ _ (by decide)).trans hle
  · exact (lk_set_ne _ _ (by decide)).trans hli
  · show st.globals.lookup (nm "bal_accounts") = s0.globals.lookup (nm "bal_accounts")
    rw [hgs]


/-- No extra iteration is necessary when the counter starts at zero and
the length is preserved on every continuing path. -/
private def upsertCost (m : Nat) : Nat :=
  (heapSpanBytes / m) * (0 + 1) + (1 + bLpFast + 0)

private theorem upsert_cost (m : Nat) (h16 : 16 ≤ m) :
    Inv.CalleeCostP σ guestCtx (nm "lst_upsert_idx") (PreB m) (upsertCost m) := by
  have hBody : Cost σ guestCtx upsertLoopBody 0 := by
    unfold upsertLoopBody
    exact (cost_seq (cost_ite (cost_return _) cost_skip) (cost_assign _ _ _)).mono (by omega)
  have hloop := BoundedInitializedLoop.costP_while_local_cap (I := fun _ => True)
    (i := nm "i") (cap := nm "n") (C := heapSpanBytes / m) (fun _ _ => trivial)
    (Inv.costP_of_cost hBody) (fun _ _ _ _ _ => trivial)
    (noContB_sound _ (by decide_cbv)) (stepsB_sound (nm "i") true _ (by decide_cbv))
    (keepsB_sound (nm "n") _ (by decide_cbv))
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, C, rfl, -, -, -, hA, hB, -⟩ :=
    Spec.lookupCode_three code_upsert (by decide) (by decide) (by decide) hl
  intro s0 hs0 ⟨hloc, Γ, L, idx, hG0, hLΓ, hLt, hE, hvs⟩ hg0
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl, rfl⟩ := hvs
  have hl0 : s0.locals.lookup (nm "l") = some (.val (.word L.base)) := by rw [hloc]; exact hA
  have hesz0 : s0.locals.lookup (nm "esz") = some (.val (.word (BitVec.ofNat 64 m))) := by rw [hloc]; exact hB
  have hNle : (lN s0.memory L).toNat ≤ heapSpanBytes / m := typedLength hG0 hLΓ hLt hE h16
  suffices H : Inv.CostP σ guestCtx (fun s => s = s0) upsertBody (upsertCost m) from H s0 hs0 rfl hg0
  unfold upsertBody upsertCost
  refine Inv.costP_dec fun s1 _ hs1 v1 hv1 _ => ?_
  subst s1
  have hv1' : v1 = .val (.word (lN s0.memory L)) := lp_ev_ld (ev_add2 (lp_ev_lv hl0) (ev_cw s0 8)) hv1
  subst hv1'
  refine Inv.costP_dec fun s2 _ hs2 vp _ _ => ?_
  subst s2
  refine Inv.costP_dec fun s3 _ hs3 v3 hv3 _ => ?_
  subst s3
  rw [ev_cw] at hv3; cases hv3
  let Q : State σ → Prop := fun u =>
    G guestC (guestHooksR (σ := σ)) Γ u ∧
    u.locals.lookup (nm "l") = some (.val (.word L.base)) ∧
    u.locals.lookup (nm "esz") = some (.val (.word (BitVec.ofNat 64 m)))
  refine Inv.costP_seq (R := Q) (Inv.CostP.pre hloop ?_) ?_ ?_
  · rintro t _ ht
    subst ht
    refine ⟨trivial, ⟨0#64, lk_set_self _ _ _, by decide⟩, ⟨lN s0.memory L, ?_, hNle⟩⟩
    rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_self]
  · refine hoare_pre (hoare_while (I := Q) (fun _ h => h) ?_ (fun _ _ h _ _ => h)) ?_
    · unfold upsertLoopBody
      refine hoare_seq (R := fun r t => (r = none ∧ Q t) ∨ ∃ v, r = some (.returned v)) ?_ ?_ ?_
      · exact hoare_ite (hoare_return fun _ _ _ v _ => Or.inr ⟨v, rfl⟩)
          (hoare_skip fun t _ h => Or.inl ⟨rfl, h.1.1⟩)
      · intro r t _ hr _ h
        rcases h with ⟨h, -⟩ | ⟨v, rfl⟩
        · exact absurd h hr
        · exact ⟨by simp, by simp, by simp, by simp⟩
      · refine hoare_assign fun t _ h w hw _ => ?_
        rcases h with ⟨-, hG, hl, he⟩ | ⟨_, hv⟩
        · exact ⟨fun _ => ⟨Struct.G_congr (s := t) guestHooksR_lawful rfl rfl rfl rfl hG,
              (lk_set_ne _ _ (by decide)).trans hl, (lk_set_ne _ _ (by decide)).trans he⟩,
              by simp, by simp, by simp⟩
        · cases hv
    · rintro t _ ht
      subst ht
      refine ⟨Struct.G_congr (s := s0) guestHooksR_lawful rfl rfl rfl rfl hG0, ?_, ?_⟩
      · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hl0
      · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hesz0
  · refine Band.costP_decCall (lst_push_cost_G (σ := σ)) ?_ (funSpec_true _)
      (fun _ _ _ _ _ _ _ _ _ _ _ => Inv.costP_of_cost (cost_seq (cost_store _ _) (cost_return _)))
    intro u _ ⟨hGu, hl, hesz⟩ vs' hvs' cal'
    rw [evs_cons (lp_ev_lv hl) (evs_cons (lp_ev_lv hesz) evs_nil)] at hvs'; cases hvs'
    exact ⟨Γ, L, Struct.G_congr (s := u) guestHooksR_lawful rfl rfl rfl rfl hGu, hLΓ,
      (show ∀ t ∈ balLstTys, t ∈ lstTys by decide) L.ty hLt, by rw [hE]⟩

def balanceCost : Nat := 1 + bEnsT + (1 + upsertCost 40 + 0)
def codeCost : Nat := 1 + bEnsT + (1 + upsertCost 24 + 0)

theorem abc_cost : Inv.CalleeCostP σ guestCtx (nm "add_balance_change") EnsArg0 balanceCost := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, C, rfl, -, sb, -, hA, hB, -⟩ :=
    Spec.lookupCode_three code_add_balance_change (by decide) (by decide) (by decide) hl
  obtain ⟨I, rfl⟩ := val_of_shapeEq_one sb
  unfold bcBody balanceCost
  refine cost_ad (j := 2) (ty := tLSTc) (by decide) (by decide) ?_ ?_
  · rintro s ⟨hloc, ADDR, h0, hEa⟩
    simp only [List.getElem?_cons_zero, Option.some.injEq] at h0; subst h0
    exact ⟨ADDR, I, by rw [hloc]; exact hA, by rw [hloc]; exact hB, hEa⟩
  intro u Γ L IDX hG hL hLt hi hld
  refine Band.costP_decCall (upsert_cost (σ := σ) 40 (by decide)) ?_ (funSpec_true _)
    (fun _ _ _ _ _ _ _ _ _ _ _ => Inv.costP_of_cost (cost_seq (cost_store _ _) (cost_return _)))
  rintro t _ rfl vs' hvs' cal
  obtain ⟨a, r, rfl, ha, hr⟩ := evs_cons_inv hvs'
  rw [evs_cons (ev_cw _ 40) (evs_cons (lp_ev_lv hi) evs_nil)] at hr; cases hr
  exact ⟨Γ, L, IDX, Struct.G_congr (s := t) guestHooksR_lawful rfl rfl rfl rfl hG, hL,
    by rw [hLt]; decide, by rw [hLt]; decide, by rw [hld a ha]⟩

theorem acc_cost : Inv.CalleeCostP σ guestCtx (nm "add_code_change") EnsArg0 codeCost := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, C, D, rfl, -, sb, -, -, hA, hB, -, -⟩ :=
    Bn.lookupCode_four code_add_code_change (by decide) hl
  obtain ⟨I, rfl⟩ := val_of_shapeEq_one sb
  unfold ccBody codeCost
  refine cost_ad (j := 4) (ty := tLSTk) (by decide) (by decide) ?_ ?_
  · rintro s ⟨hloc, ADDR, h0, hEa⟩
    simp only [List.getElem?_cons_zero, Option.some.injEq] at h0; subst h0
    exact ⟨ADDR, I, by rw [hloc]; exact hA, by rw [hloc]; exact hB, hEa⟩
  intro u Γ L IDX hG hL hLt hi hld
  refine Band.costP_decCall (upsert_cost (σ := σ) 24 (by decide)) ?_ (funSpec_true _)
    (fun _ _ _ _ _ _ _ _ _ _ _ => Inv.costP_of_cost (cost_seq (cost_store _ _) (cost_seq (cost_store _ _) (cost_return _))))
  rintro t _ rfl vs' hvs' cal
  obtain ⟨a, r, rfl, ha, hr⟩ := evs_cons_inv hvs'
  rw [evs_cons (ev_cw _ 24) (evs_cons (lp_ev_lv hi) evs_nil)] at hr; cases hr
  exact ⟨Γ, L, IDX, Struct.G_congr (s := t) guestHooksR_lawful rfl rfl rfl rfl hG, hL,
    by rw [hLt]; decide, by rw [hLt]; decide, by rw [hld a ha]⟩

end InitECandidate.Solver.Tight2.BuilderPruned
