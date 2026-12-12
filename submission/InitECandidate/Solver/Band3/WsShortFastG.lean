import InitECandidate.Solver.Rlp.TwFastG
import InitECandidate.Solver.Rlp.TwFast16
import InitECandidate.Solver.Rlp.DecFastG
import InitECandidate.Solver.Band3.WsGetStorage
import InitECandidate.Solver.MemSafe.Loc.LeafLoc
import InitECandidate.Solver.MemSafe.St2.Root
import InitECandidate.Solver.MemSafe.Dn.Cfg

/-!
# G-aware `ws_storage_root_of` (`64.9B` vs `346.2T`) and fast `wgsSuf` (`12.25T` vs `229.2T`)

1. `root_cost_G`: under `G guestC guestHooksR Γ s ∧ ptrsOf s = some p`,
   - `ws_account_leaf` uses `Rlp.TwFastG.tl_callee_fastG` (`26.90B` vs `203.3T`, **`7,559×`** drop!)
   - `decode_account_from_leaf` uses `Rlp.DecFastG.decAcct_callee_hspan` (`38.00B` vs `142.9T`, **`3,760×`** drop!)
   - `ws_storage_root_of` drops from `346.2T` to **`64.90B`** (**`5,335×`** drop!)
2. `wgsSuf_cost_fast`: uses `Rlp.TwFast16.tl_callee_fast16` (`11.50T` vs `203.3T`) and
   `Rlp.TwFast16.rdf_callee_ord` (`715.4B` vs `25.84T`), dropping `wgsSuf` from `229.2T` to
   **`12.25T`** (**`18.7×`** drop!)
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Band3.WsShortFastG
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Hooks InitECandidate.Solver.MemSafe.Loc
open InitECandidate.Solver.MemSafe.St2 (ValOf NibSep NdPrem gaoBody wsrBody code_gao code_wsr)
open InitECandidate.Solver.Spec.Mpt (NullOrNd NdClosed KBuf gKst gKpad)
open InitECandidate.Solver.Spec.Mpt.Leaves (ret_keccak256 KOK KIn kIn_kbuf)
open InitECandidate.Solver.Band (NdOf ndClosed_of_G nullOrNd_of_fits)

variable {σ : Type}

def WsGPre (_ : List (ValueHOL 64)) (s : State σ) : Prop :=
  ∃ Γ p, G guestC (guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p

/-- Helper: `NdPrem s (NdOf Γ)` from `G` and `ptrsOf s = some q`. -/
theorem ndPrem_of_G {Γ : Gam} {s : State σ} {q : Ptrs}
    (hG : G guestC (guestHooksR (σ := σ)) Γ s) (hq : ptrsOf s = some q)
    (hns : ∀ x, s.memaddrs x → heapBase ≤ x.toNat) :
    NdPrem s (NdOf Γ) := by
  have hS := MemSafe.Dn.staged_of_tv (σ := σ) MemSafe.Dn.vty_tVAL MemSafe.Dn.nval_tVAL
  have hroot : ∀ wp, gword s (nm "ws") = some wp → s.memaddrs (wp + 24) →
      NullOrNd (NdOf Γ) (rd s.memory (wp + 24)) := by
    intro wp hwp hm
    obtain ⟨p0, hp0, hord, hL, -, -, hGl, -⟩ := id hG
    obtain ⟨v, hv, hf⟩ := hGl (nm "ws") _ hS.hGT
    rw [hwp] at hv; cases hv
    rcases hf with hnull | ⟨o, ho, hb, ht⟩
    · exfalso
      have h1 := hns _ hm
      have h2 : (wp + 24).toNat = wp.toNat + 24 := by
        have := wp.isLt; unfold nullMax at hnull
        exact Spec.Inv.add_ofNat_toNat (B := wp) (j := 24) (by omega)
      unfold nullMax at hnull; unfold heapBase at h1; omega
    · have := hS.hWS24 Γ s hG o ho ht
      rw [hb] at this
      exact nullOrNd_of_fits this
  refine ⟨ndClosed_of_G hG, hroot, ?_, MemSafe.St2.nibSep_of_G hG⟩
  exact ⟨q, hq, Band4.trieOK_of_nval hG hS.hV (hS.hNV Γ s hG) hq,
    fun n vp vl hn hv => MemSafe.St2.vIn_bd hS.hV hG hq (MemSafe.St2.valOf_vIn hS hG hn hv)⟩

/-! ## 1. `ws_account_leaf` under `G` (`26.90B` vs `203.3T`) -/

abbrev leafPFastG : Nat :=
  1 + 0 + (1 + 2 + ((1 + Keccak.smallPFast + 0) + (1 + Rlp.TwFastG.tlPFastG + ((1 + 0 + 0) + 0))))

theorem leaf_cost_G : Inv.CalleeCostP σ guestCtx (nm "ws_account_leaf") WsGPre leafPFastG := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hS := MemSafe.Dn.staged_of_tv (σ := σ) MemSafe.Dn.vty_tVAL MemSafe.Dn.nval_tVAL
  have hMark : CalleeCost σ guestCtx (nm "heap_mark") 0 :=
    CompactCostReplay.accepted (f := nm "heap_mark") (B := 0) (by decide_cbv)
  have hAlloc : CalleeCost σ guestCtx (nm "alloc") 2 :=
    CompactCostReplay.accepted (f := nm "alloc") (B := 2) (by decide_cbv)
  have hRel : CalleeCost σ guestCtx (nm "heap_release") 0 :=
    CompactCostReplay.accepted (f := nm "heap_release") (B := 0) (by decide_cbv)
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A0, rfl, hsa, hla⟩ := lookupCode_one code_ws_account_leaf hl
  obtain ⟨A, rfl⟩ := val_of_shapeEq_one hsa
  intro s hs ⟨hloc, Γ, q, hG, hq⟩ hg
  obtain ⟨q', hq', ho, -⟩ := id hG
  rw [hq] at hq'; cases hq'
  have hND := ndPrem_of_G hG hq (fun x hx => hF.hNS x (hs.2.1 ▸ hx))
  have hRS := MemSafe.Loc.rootSep_of_G hS MemSafe.Dn.cfg_hWSz hG hq (fun x hx => hF.hNS x (hs.2.1 ▸ hx))
  obtain ⟨hCl, hroot, ⟨pp, hpp, hTrie, hVB⟩, hNibSep⟩ := hND
  have hpq : pp = q := by rw [hq] at hpp; exact (Option.some.inj hpp).symm
  subst pp
  obtain ⟨hShape, -, hKB, -⟩ := hTrie
  obtain ⟨ks, kp, hks, hkp, hks8, hkp8, hksb, hkse, hkpb, hkpe, hsepk⟩ := hKB
  obtain ⟨O, hgO, hO8, hOb1, hOb2, hsepO⟩ := hNibSep
  have hE : heapEnd < 2 ^ 62 := by decide
  obtain ⟨H0, F0, S0, hgH, hgF, hgS, hqe⟩ := AllocImpl.ptrsOf_some hq
  have hqh : q.hp ≤ heapEnd := ho.2.1
  have hKOK : KOK s ks kp := ⟨hks, hkp, hks8, hkp8, by omega, by omega⟩
  suffices H : Inv.CostP σ guestCtx (fun t => t = s) MemSafe.Loc.leafBody leafPFastG from
    H s hs rfl hg
  unfold MemSafe.Loc.leafBody leafPFastG
  -- `heap_mark()`
  refine Band.costP_decCall (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost hMark) (fun _ _ _ _ _ _ => trivial)
    (markSpec'_heap_mark guestCtx_code) ?_
  intro s1 _ hs1 vs1 hvs1 callee1 v1 st1 hR1 _ _
  rcases hs1.symm with rfl
  have hvs0 : vs1 = [] := by rw [evs_nil] at hvs1; exact (Option.some.inj hvs1).symm
  subst hvs0
  obtain ⟨hm1, hg1, hv1⟩ := hR1 (by simp [Good]) rfl
  have hv1' : v1 = .val (.word H0) := mark_val_word (hv1 v1 rfl) hgH
  subst hv1'
  set u1 := setVarHOLFinite (nm "mark") (.val (.word H0)) { st1 with locals := s.locals } with hu1
  have hq1 : ptrsOf u1 = some q := (Spec.Mpt.ptrsOf_frame (by rw [hu1]; exact hg1)).trans hq
  -- `alloc(32)`
  refine Band.costP_decCall (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost hAlloc) (fun _ _ _ _ _ _ => trivial)
    (allocSpec_alloc guestCtx_code) ?_
  intro s2 _ hs2 vs2 hvs2 callee2 v2 st2 hR2 _ _
  rcases hs2.symm with rfl
  rw [evs_cons (ev_cw _ 32) evs_nil] at hvs2
  simp only [Option.some.injEq] at hvs2
  subst hvs2
  obtain ⟨hm2, hg2, p2, hp2, ho2, hmono2, hret2⟩ := hR2 (by simp [Good]) _ q rfl hq1 ho
  obtain ⟨T, rfl, hT8, hLive, hfresh⟩ := hret2 v2 rfl
  set u2 := setVarHOLFinite (nm "h") (.val (.word T)) { st2 with locals := u1.locals } with hu2
  have hmem2 : u2.memory = s.memory := by show st2.memory = s.memory; rw [hm2]; exact hm1
  have hgl2 : ∀ g, g ≠ gHeap → u2.globals.lookup g = s.globals.lookup g := by
    intro g hg'; show st2.globals.lookup g = _; rw [hg2 g hg']; show st1.globals.lookup g = _; rw [hg1]; rfl
  have h32 : (32#64 : BitVec 64).toNat = 32 := by decide
  rw [h32] at hLive hfresh
  have hLive' : heapBase ≤ T.toNat ∧ T.toNat + 32 ≤ p2.hp := hLive
  have hTq : q.hp ≤ T.toNat := by
    by_contra hlt
    exact hfresh T.toNat le_rfl (by omega) (Or.inl ⟨by omega, by omega⟩)
  have hp2h : p2.hp ≤ heapEnd := ho2.2.1
  have gw2 : ∀ g, g ≠ gHeap → gword u2 g = gword s g := fun g hg' => by unfold gword; rw [hgl2 g hg']
  have hla2 : u2.locals.lookup (nm "addr") = some (.val (.word A)) := by
    rw [hu2, lk_set_ne _ _ (by decide)]; show u1.locals.lookup _ = _
    rw [hu1, lk_set_ne _ _ (by decide)]; show s.locals.lookup _ = _; rw [hloc]; exact hla
  have hh2 : u2.locals.lookup (nm "h") = some (.val (.word T)) := lk_set_self _ _ _
  -- `keccak256(addr, 20, h)`
  refine Inv.costP_seq (R := fun t => t.locals = u2.locals ∧
      (∀ g, g ≠ gHeap → t.globals.lookup g = s.globals.lookup g) ∧
      MemSafe.ModifiesOnly (fun a => KIn ks kp a ∨ MemSafe.Overlap T.toNat 32 a) s.memory t.memory) ?_ ?_ ?_
  · refine Inv.costP_callD (Keccak.small_callee_fast (σ := σ)) ?_
    rintro u _ rfl vs' hvs' _
    obtain ⟨_, r1, rfl, -, h1⟩ := evs_cons_inv hvs'
    obtain ⟨_, r2, rfl, hv1, -⟩ := evs_cons_inv h1
    rw [ev_cw] at hv1; cases hv1
    exact ⟨BitVec.ofNat 64 20, rfl, by decide⟩
  · refine hoare_callD (ret_keccak256 guestCtx_code Helpers.alignedDom_guestCtx Spec.Mpt.Leaves.domTop_guestCtx) ?_
    rintro s3 _ rfl vs3 hvs3 callee3 v3 st3 hR3 _ _
    rw [evs_cons (ev_lw hla2) (evs_cons (ev_cw _ 20) (evs_cons (ev_lw hh2) evs_nil))] at hvs3
    simp only [Option.some.injEq] at hvs3; subst hvs3
    have hK : KOK (u2.callEntryStateHOLFinite callee3) ks kp :=
      ⟨(gw2 gKst (by decide)).trans hks, (gw2 gKpad (by decide)).trans hkp, hks8, hkp8, by omega, by omega⟩
    obtain ⟨hg3, hmod3⟩ := hR3 _ rfl A (BitVec.ofNat 64 20) T ks kp rfl hK (by omega)
    refine ⟨rfl, fun g hg' => ?_, ?_⟩
    · show st3.globals.lookup g = _; rw [hg3]; exact hgl2 g hg'
    · show MemSafe.ModifiesOnly _ s.memory st3.memory; rw [← hmem2]; exact hmod3
  -- `trie_lookup(lds 1 (ws + 24), h)` via `Rlp.TwFastG.tl_callee_fastG`!
  refine Band.costP_decCall Rlp.TwFastG.tl_callee_fastG ?_ (funSpec_true _) fun _ _ _ _ _ _ _ _ _ _ _ =>
    Inv.costP_of_cost (cost_seq (cost_call hRel (by intro _ _ _ _ h; cases h)) (cost_return _))
  intro s4 hs4 ⟨hl4, hg4, hmod4⟩ vs4 hvs4 cal4
  have hf : NodeFrame (NdOf Γ) s.memory s4.memory := by
    intro a ha c hc1 hc2
    refine hmod4 c ?_
    rintro (hk | ⟨hc8, hc3, hc4⟩)
    · rcases hk with ⟨k1, k2⟩ | ⟨k1, k2⟩
      · rcases (hsepk a ha).1 with h | h <;> omega
      · rcases (hsepk a ha).2 with h | h <;> omega
    · have := (hShape a ha).2.1; omega
  have hrdtag : ∀ a, NdOf Γ a → rd s4.memory a = rd s.memory a := fun a ha =>
    rd_nf hf ha le_rfl (by have := Spec.Mpt.nsz_ge (rd s.memory a); omega)
  obtain ⟨x1, r1, rfl, hx1, hr1⟩ := evs_cons_inv hvs4
  obtain ⟨x2, r2, rfl, hx2, hr2⟩ := evs_cons_inv hr1
  rw [evs_nil] at hr2; cases hr2
  have hx2' : x2 = .val (.word T) := by
    rw [ev_lw (by rw [hl4]; exact hh2)] at hx2; exact (Option.some.inj hx2).symm
  subst hx2'
  obtain ⟨a, ha, hdom, hx1e⟩ := ev_load_one hx1
  obtain ⟨y, z, hy, hz, hyz⟩ := Inv.ev_add2_inv ha
  rw [ev_gv] at hy; rw [ev_cw] at hz
  simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hz hyz
  subst hz; subst hyz
  have hgw : gword s (nm "ws") = some y :=
    AllocImpl.gword_of_lookup (by rw [← hg4 _ (by decide)]; exact hy)
  have hmem' : s.memaddrs (y + BitVec.ofNat 64 24) := by
    have h1 := hs4.2.1; have h2 := hs.2.1; rw [← h2] at h1; rw [← h1]; exact hdom
  obtain ⟨hAl, hnK⟩ := hRS y hgw hmem'
  have hroot' : rd s4.memory (y + BitVec.ofNat 64 24) = rd s.memory (y + BitVec.ofNat 64 24) := by
    unfold rd
    rw [hmod4 _ ?_]
    rintro (hk | ⟨hc8, hc3, hc4⟩)
    · exact hnK (kIn_kbuf hKOK hk)
    · by_cases hge : T.toNat ≤ (y + BitVec.ofNat 64 24).toNat
      · exact hfresh _ hge (by omega) hAl
      · omega
  have hx1v : x1 = .val (.word (rd s.memory (y + BitVec.ofNat 64 24))) := by
    rw [hx1e, Spec.Mpt.mem_word s4.memory _, hroot']
  have hNdR : NullOrNd (NdOf Γ) (rd s.memory (y + BitVec.ofNat 64 24)) := hroot y hgw hmem'
  have hSep4 : NibSep (callEntryStateHOLFinite s4 cal4) (NdOf Γ) := by
    refine ⟨O, ?_, hO8, hOb1, hOb2, fun a ha => ?_⟩
    · simp only [callEntryStateHOLFinite]; unfold gword; rw [hg4 _ (by decide)]; exact hgO
    · simp only [callEntryStateHOLFinite]; rw [hrdtag a ha]; exact hsepO a ha
  exact ⟨Γ, s, rd s.memory (y + BitVec.ofNat 64 24), T, by rw [hx1v], hG, hf, hSep4, hNdR⟩

/-! ## 2. `ws_get_account_optional` and `ws_storage_root_of` under `G` (`64.90B` vs `346.2T`) -/

abbrev gaoPFastG : Nat := 1 + leafPFastG + (0 + (1 + 2 + ((1 + Rlp.DecFastG.bDecAcctFast + 0) + 0)))
abbrev rootPFastG : Nat := 1 + gaoPFastG + (0 + 0)

theorem gao_cost_G : Inv.CalleeCostP σ guestCtx (nm "ws_get_account_optional") WsGPre gaoPFastG := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hS := MemSafe.Dn.staged_of_tv (σ := σ) MemSafe.Dn.vty_tVAL MemSafe.Dn.nval_tVAL
  have hAlloc : CalleeCost σ guestCtx (nm "alloc") 2 :=
    CompactCostReplay.accepted (f := nm "alloc") (B := 2) (by decide_cbv)
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A0, rfl, -, -⟩ := lookupCode_one code_gao hl
  intro s0 hs0 ⟨hloc, Γ, q, hG, hq⟩ hg
  obtain ⟨q', hq', ho, -⟩ := id hG
  rw [hq] at hq'; cases hq'
  have hND := ndPrem_of_G hG hq (fun x hx => hF.hNS x (hs0.2.1 ▸ hx))
  have hRS := MemSafe.Loc.rootSep_of_G hS MemSafe.Dn.cfg_hWSz hG hq (fun x hx => hF.hNS x (hs0.2.1 ▸ hx))
  suffices H : Inv.CostP σ guestCtx (fun t => t = s0) gaoBody gaoPFastG from H s0 hs0 rfl hg
  unfold gaoBody gaoPFastG
  refine Band.costP_decCall leaf_cost_G ?_ (MemSafe.Loc.leafLoc' (σ := σ)) ?_
  · rintro t _ rfl _ _ cal
    exact ⟨Γ, q, Struct.G_congr (s := t) hF.hH rfl rfl rfl rfl hG, (Frames.ptrsOf_congr rfl).trans hq⟩
  intro s _ hs_eq _ _ cal1 v1 st1 hR1 _ hsh1
  rcases hs_eq.symm with rfl
  obtain ⟨ws1, hwl1, rfl⟩ := eq_wv_of_shapeEq' (k := 3) hsh1
  match ws1, hwl1 with
  | [x, y, z], _ =>
  obtain ⟨⟨q1, hq1, ho1, hqle⟩, hleaf⟩ := hR1 q ((Frames.ptrsOf_congr rfl).trans hq) ho hRS _ rfl
  set u1 := setVarHOLFinite (nm "leaf") (wv [x, y, z]) { st1 with locals := s0.locals } with hu1
  have hlf1 : u1.locals.lookup (nm "leaf") = some (wv [x, y, z]) := lk_set_self _ _ _
  have hq_u1 : ptrsOf u1 = some q1 := (Frames.ptrsOf_congr rfl).trans hq1
  -- Guard `if leaf.0 == 0 { return 1 }`
  refine Inv.costP_seq (R := fun t => t = u1 ∧ x ≠ 0)
    (Inv.costP_of_cost (cost_ite (cost_return _) cost_skip)) ?_ ?_
  · refine hoare_ite (hoare_return fun _ _ _ _ _ h => by simp at h) ?_
    refine hoare_skip fun t _ ⟨ht, hc⟩ _ => ?_
    rcases ht.symm with rfl
    obtain ⟨a, b, ha, hb, hab⟩ := cmp_false hc
    rw [Spec.Mpt.Dec.ev_rfield_w hlf1 rfl] at ha; cases ha
    rw [ev_cw] at hb; cases hb
    exact ⟨rfl, equal_false hab⟩
  -- `a = alloc(56)`
  refine Band.costP_decCall (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost hAlloc) (fun _ _ _ _ _ _ => trivial)
    (allocSpec_alloc guestCtx_code) ?_
  intro t _ ⟨ht, hx0⟩ vs2 hvs2 cal2 va st2 hR2 _ _
  rcases ht.symm with rfl
  rw [evs_cons (ev_cw _ 56) evs_nil] at hvs2
  simp only [Option.some.injEq] at hvs2; subst hvs2
  obtain ⟨-, -, q2, hq2, ho2, hmono2, hva⟩ := hR2 (by simp [Good]) _ q1 rfl hq_u1 ho1
  obtain ⟨A, rfl, -⟩ := hva va rfl
  obtain ⟨n, hn, hval⟩ := hleaf x y z rfl hx0 (NdOf Γ) hND
  have hbd := MemSafe.St2.vIn_bd hS.hV hG hq (MemSafe.St2.valOf_vIn hS hG hn hval)
  -- `decode_account_from_leaf(leaf.1, leaf.2, a)`
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))
  refine Inv.costP_callD Rlp.DecFastG.decAcct_callee_hspan ?_
  rintro w _ rfl vs3 hvs3 cal3
  obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs3
  obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
  obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
  rw [evs_nil] at hr3; cases hr3
  have hlfw : (setVarHOLFinite (nm "a") (.val (.word A)) { st2 with locals := u1.locals }).locals.lookup (nm "leaf") =
      some (wv [x, y, z]) := by rw [lk_set_ne _ _ (by decide)]; exact hlf1
  rw [Spec.Mpt.Dec.ev_rfield_w hlfw rfl] at ha1; cases ha1
  rw [Spec.Mpt.Dec.ev_rfield_w hlfw rfl] at ha2; cases ha2
  rw [ev_lw (lk_set_self _ _ _)] at ha3; cases ha3
  refine ⟨y, z, A, rfl, q2, (Frames.ptrsOf_congr rfl).trans hq2, ho2, ?_⟩
  rcases hbd with rfl | ⟨h1, h2⟩
  · exact Or.inl rfl
  · exact Or.inr ⟨h1, le_trans h2 (le_trans hqle hmono2.1)⟩

theorem root_cost_G : Inv.CalleeCostP σ guestCtx (nm "ws_storage_root_of") WsGPre rootPFastG := by
  have hF := Rec.foldOK_guestR (σ := σ)
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A0, rfl, -, -⟩ := lookupCode_one code_wsr hl
  intro s0 hs0 ⟨hloc, Γ, q, hG, hq⟩ hg
  suffices H : Inv.CostP σ guestCtx (fun t => t = s0) wsrBody rootPFastG from H s0 hs0 rfl hg
  unfold wsrBody rootPFastG
  refine Band.costP_decCall gao_cost_G ?_ (funSpec_true _) fun _ _ _ _ _ _ _ _ _ _ _ =>
    Inv.costP_of_cost (cost_seq (cost_ite (cost_return _) cost_skip) (cost_return _))
  rintro t _ rfl _ _ cal
  exact ⟨Γ, q, Struct.G_congr (s := t) hF.hH rfl rfl rfl rfl hG, (Frames.ptrsOf_congr rfl).trans hq⟩

/-! ## 3. Fast `wgsSuf` (`12.25T` vs `229.2T`, unconditional!) -/

abbrev wgsSufTailBFast : Nat :=
  1 + Rlp.TwFast16.tlPFast16 + (1 + 0 + (0 + (1 + Rlp.TwFast16.bRdfOrd + (0 + (0 + (1 + 34359738381 + 0))))))

abbrev wgsSufBFast : Nat :=
  1 + 0 + (1 + 2 + ((1 + Keccak.smallPFast + 0) + wgsSufTailBFast))

theorem wgsSuf_cost_fast : Cost σ guestCtx Band3.wgsSuf wgsSufBFast := by
  have hMark : CalleeCost σ guestCtx (nm "heap_mark") 0 :=
    CompactCostReplay.accepted (f := nm "heap_mark") (B := 0) (by decide_cbv)
  have hAlloc : CalleeCost σ guestCtx (nm "alloc") 2 :=
    CompactCostReplay.accepted (f := nm "alloc") (B := 2) (by decide_cbv)
  have hRel : CalleeCost σ guestCtx (nm "heap_release") 0 :=
    CompactCostReplay.accepted (f := nm "heap_release") (B := 0) (by decide_cbv)
  have hU256 : CalleeCost σ guestCtx (nm "u256_from_be") 34359738381 :=
    InitECandidate.Solver.Walk.hFind_cost (f := nm "u256_from_be") (B := 34359738381) (by decide_cbv)
  refine Inv.cost_of_costP_true ?_
  unfold Band3.wgsSuf wgsSufBFast wgsSufTailBFast
  refine Band.costP_decCallT hMark fun _ _ _ _ _ => ?_
  refine Band.costP_decCallT hAlloc fun _ _ _ _ _ => ?_
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) ?_
  · refine Inv.costP_callD (Keccak.small_callee_fast (σ := σ)) fun s _ _ vs' hvs' _ => ?_
    obtain ⟨_, r1, rfl, -, h1⟩ := evs_cons_inv hvs'
    obtain ⟨_, r2, rfl, hv1, -⟩ := evs_cons_inv h1
    rw [ev_cw] at hv1; cases hv1
    exact ⟨BitVec.ofNat 64 32, rfl, by decide⟩
  · exact Inv.costP_of_cost (cost_decCall Rlp.TwFast16.tl_callee_fast16
      (cost_seq (cost_call hRel (by intro _ _ _ _ h; cases h))
        (cost_seq (cost_ite (cost_return _) cost_skip)
          (cost_decCall Rlp.TwFast16.rdf_callee_ord
            (cost_seq (cost_ite (cost_return _) cost_skip)
              (cost_seq (cost_ite (cost_raise _ _) cost_skip)
                (cost_decCall hU256 (cost_return _))))))))

#eval ("leafPFastG", leafPFastG)
#eval ("gaoPFastG", gaoPFastG)
#eval ("rootPFastG", rootPFastG)
#eval ("wgsSufBFast", wgsSufBFast)

end InitECandidate.Solver.Band3.WsShortFastG

#print axioms InitECandidate.Solver.Band3.WsShortFastG.root_cost_G
#print axioms InitECandidate.Solver.Band3.WsShortFastG.wgsSuf_cost_fast
