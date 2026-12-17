import InitECandidate.Solver.MemSafe.Ptx.PtT23

/-!
# F3g: `rl = lst_push(bo.RECEIPT_LOGS, 8); st rl, stable_logs`
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.MemSafe.Ptx
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Frames InitECandidate.Solver.MemSafe.Entry
open InitECandidate.Solver.MemSafe.Hooks

variable {σ : Type}

section tb5
variable {K : TlCtx σ} {ref : BitVec 64 → BitVec 64} {Z : BitVec 64 → Prop} {O : List Obj} {En : Env}
  {QT : Option (PanSemResultExact 64) → State σ → Prop}

/-- `ptS165`: `var rl = lst_push(bo[72], 8); st rl, stable_logs`, then the continuation `ptS168`. -/
theorem tb5 {RLv l : BitVec 64} (hP : TlPre K) (hQT : LocIns QT)
    (hz : Z (K.E.bo + BitVec.ofNat 64 72) ∧ ref (K.E.bo + BitVec.ofNat 64 72) = RLv)
    (hRL : ∃ o ∈ K.E.Γ0, o.base = RLv ∧ o.ty = tLSTh)
    (hBC : ∀ a, Z a → ∃ o ∈ K.E.Γ0, o.ty ∈ bkTys ∧ ∃ k, o.HasSlot k ∧ a = o.cell k)
    (hrl : En (nm "rl") = none) (hsl : En (nm "stable_logs") = some (.val (.word l)))
    (hk : Hoare σ guestCtx (PAg (TLB K ref Z O) En) ptS168 QT) :
    Hoare σ guestCtx (PAg (TLB K ref Z O) En) ptS165 QT := by
  unfold ptS165
  refine hdecCallK (locIns_resIns hQT _)
    ((sumSpecA_relX lstPushSpec).and (funSpec_pt_gw_all guestCtx_code push_fin)) ?_
  intro s hs hpa vs hvs callee v st ⟨hR, hgl⟩ hst hsh
  obtain ⟨⟨Γ, p, hr, hbl⟩, hlk⟩ := hpa
  obtain ⟨x1, x2, rfl, hx1, hx2⟩ := evs2 hvs
  have h72s : rd s.memory (K.E.bo + BitVec.ofNat 64 72) = RLv := by
    rw [hr.keep _ hz.1, hz.2]
  have hx1' : x1 = .val (.word RLv) := by
    have h := evI_ld (evI_add (evI_gv (tl_glob_bo hr hP.B.hbo)) (evI_cw s 72))
    have h2 := h x1 hx1
    rw [h2]
    show ValueHOL.val (HolWordLab.word (rd s.memory (K.E.bo + BitVec.ofNat 64 72))) = _
    rw [h72s]
  have hx2' : x2 = .val (.word (BitVec.ofNat 64 8)) := (evI_cw s 8) x2 hx2
  subst hx1' hx2'
  obtain ⟨Γ', p', L, w, x, k, hL, hLb, hLt, hc, hLpR, hLpV, hrun, hv, hx, hxAh, hk', hw, hkeq⟩ :=
    push_core hRL (fun a ha => by obtain ⟨o, ho, ht, j, hj, he⟩ := hBC a ha; exact ⟨o, ho, Or.inl ht, j, hj, he⟩) hr hR hgl
  subst hv
  subst hw
  subst hkeq
  have hr1 : TlS K.A ref Z O (setVarHOLFinite (nm "rl") (.val (.word (x.cell (lN s.memory L).toNat))) { st with locals := s.locals }) Γ' p' :=
    tl_set hrun _ _
  have hlk1 : LKE (En.set (nm "rl") (.val (.word (x.cell (lN s.memory L).toNat))))
      (setVarHOLFinite (nm "rl") (.val (.word (x.cell (lN s.memory L).toNat))) { st with locals := s.locals }) :=
    lke_set (lke_restore hlk) _ _
  have hslotlk : (setVarHOLFinite (nm "rl") (.val (.word (x.cell (lN s.memory L).toNat))) { st with locals := s.locals }).locals.lookup
      (nm "rl") = some (.val (.word (x.cell (lN s.memory L).toNat))) := lk_set_self _ _ _
  have hsll : (En.set (nm "rl") (.val (.word (x.cell (lN s.memory L).toNat)))) (nm "stable_logs") = some (.val (.word l)) := by
    rw [env_set_ne _ _ (by decide)]; exact hsl
  -- Preserve BoLogsOK across `lst_push(bo[72], 8)` and prove `x.base ≠ arr40`
  have hbl_st : BoLogsImp K Γ' st p' ∧
      (BoLogsOK K.E.Γ0 K.E.s0.memory K.q0.hp K.E.bo → x.base ≠ rd st.memory (rd st.memory (K.E.bo + BitVec.ofNat 64 40))) := by
    have hGe : G guestC (HR σ) Γ (callEntryStateHOLFinite s callee) :=
      (G_locFree Hooks.guestHooksR_lawful s _ _).mpr hr.hG
    have hord := tl_ord hr
    have hLay := tl_layout hr
    have hord' := tl_ord hrun
    have hLay' := tl_layout hrun
    have hac : ∀ a, ArgCells HtabEntries.lpSigA.params [.val (.word RLv), .val (.word (BitVec.ofNat 64 8))] a →
        ¬ ProtCell guestC Γ a := by
      rintro a ⟨i, w, -, ⟨n, hn, -⟩ | ⟨j, c', d, x, hn, -, -⟩⟩ <;>
        (have := List.mem_of_getElem? hn; simp [HtabEntries.lpSigA] at this)
    have hkeep : ∀ o ∈ Γ, o.base ≠ RLv → ∀ j, o.HasSlot j → (guestC.ty o.ty).slot j = .prot →
        rd st.memory (o.cell j) = rd s.memory (o.cell j) := by
      intro o ho hne j hj hpr
      have hpc : ProtCell guestC Γ (o.cell j) := ⟨o, ho, j, hj, hpr, rfl⟩
      have hm := sumCore_protW (PW := fun a => ¬ InO o a) hc hGe hac
        (fun a _ ⟨_, L', hL', hL't, hL'b, hlc⟩ hin => by
          simp only [List.getElem?_cons_zero, Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hL'b
          have hEq : L' = L := base_eq (gamOK_of_layout hLay) hL hL' (hL'b.symm.trans hLb.symm)
          subst L'
          have key : ∀ m, m < 3 → a = L.cell m → False := fun m hm ha => by
            have hcm := HtabEntries.lst_slot hLay hL (by rw [hLt]; decide) hm
            have hrange : InO L a := ha ▸ inO_cell hord hLay hL (k := 8 * m) (by unfold Obj.HasSlot at hcm; omega)
            have := gam_eq (gamOK_of_layout hLay) ho hL (n := a.toNat) hin.1 hin.2 hrange.1 hrange.2
            subst this; exact hne hLb
          rcases hlc with ha | ha | ha
          · exact key 0 (by omega) ha
          · exact key 1 (by omega) ha
          · exact key 2 (by omega) ha)
        _ hpc (fun hn => hn (inO_cell hord hLay ho (k := 8 * j) (by unfold Obj.HasSlot at hj; omega)))
      unfold rd; rw [hm]; rfl
    have hkey : ∀ hBL0 : BoLogsOK K.E.Γ0 K.E.s0.memory K.q0.hp K.E.bo,
        BoLogsOK Γ' st.memory p'.hp K.E.bo ∧ x.base ≠ rd st.memory (rd st.memory (K.E.bo + BitVec.ofNat 64 40)) := by
      intro hBL0
      have hBL := hbl hBL0
      obtain ⟨⟨ob, hob, hobb, hobt⟩, ⟨lg, hlg, hlgb, hlgt⟩, ⟨rl, hrl, hrlb, hrlt⟩, hrb, hne1, hne2⟩ := hBL
      have hLrl : L = rl := base_eq (gamOK_of_layout hLay) hrl hL (hLb.trans (h72s.symm.trans hrlb.symm))
      subst hLrl
      have hboNe : ob.base ≠ RLv := fun he => by
        have := base_eq (gamOK_of_layout hLay) hL hob (he.trans hLb.symm)
        subst this; rw [hobt] at hLt; exact absurd hLt (by decide)
      have hlgNe : lg.base ≠ RLv := fun he => hne1 ((hlgb.symm.trans he).trans h72s.symm)
      have hobSz : 88 ≤ ob.size := by have := (hLay.1 ob hob).2.2.2.1; rw [hobt] at this; exact this
      have hlgSz : 24 ≤ lg.size := lst_size (gamOK_of_layout hLay) hlg (by rw [hlgt]; decide)
      have h40s : rd st.memory (K.E.bo + BitVec.ofNat 64 40) = rd s.memory (K.E.bo + BitVec.ofNat 64 40) := by
        have hc5 : ob.cell 5 = K.E.bo + BitVec.ofNat 64 40 := by unfold Obj.cell; rw [hobb]
        rw [← hc5, hkeep ob hob hboNe 5 (by unfold Obj.HasSlot; omega) (by rw [hobt]; exact slot_block (by simp [blockTys]) 5), hc5]
      have h72st : rd st.memory (K.E.bo + BitVec.ofNat 64 72) = RLv := by
        have hc9 : ob.cell 9 = K.E.bo + BitVec.ofNat 64 72 := by unfold Obj.cell; rw [hobb]
        rw [← hc9, hkeep ob hob hboNe 9 (by unfold Obj.HasSlot; omega) (by rw [hobt]; exact slot_block (by simp [blockTys]) 9), hc9, h72s]
      have hlg0s : rd st.memory (rd s.memory (K.E.bo + BitVec.ofNat 64 40)) =
          rd s.memory (rd s.memory (K.E.bo + BitVec.ofNat 64 40)) := by
        have hc0 : lg.cell 0 = rd s.memory (K.E.bo + BitVec.ofNat 64 40) := by unfold Obj.cell; rw [hlgb]; simp
        rw [← hc0, hkeep lg hlg hlgNe 0 (by unfold Obj.HasSlot; omega) (by rw [hlgt]; exact lst_prot tLSTh (by decide) 0), hc0]
      have hlg1s : rd st.memory (rd s.memory (K.E.bo + BitVec.ofNat 64 40) + 8) =
          rd s.memory (rd s.memory (K.E.bo + BitVec.ofNat 64 40) + 8) := by
        have hc1 : lg.cell 1 = rd s.memory (K.E.bo + BitVec.ofNat 64 40) + 8 := by unfold Obj.cell; rw [hlgb]; rfl
        rw [← hc1, hkeep lg hlg hlgNe 1 (by unfold Obj.HasSlot; omega) (by rw [hlgt]; exact lst_prot tLSTh (by decide) 1), hc1]
      obtain ⟨ob', hob', hobb', hobt', -⟩ := hc.2.2.2.1 ob hob
      obtain ⟨lg', hlg', hlgb', hlgt', -⟩ := hc.2.2.2.1 lg hlg
      obtain ⟨rl', hrl', hrlb', hrlt', -⟩ := hc.2.2.2.1 L hL
      -- x.base = rd st.memory RLv
      obtain ⟨L2, hL2, hL2b, hL2t, hv2, -, x2, hx2, hx2b, -, hx2s⟩ := hLpR
      have hL2eq : L2 = rl' := base_eq (gamOK_of_layout hLay') hrl' hL2 (hL2b.trans hrlb'.symm)
      subst L2
      have hE8 : lstE L.ty = 8 := by rw [hLt]; exact lstE_tLSTh
      have hxbase : x.base = rd st.memory RLv := by
        have hlP : lP st.memory rl' = rd st.memory RLv := by unfold lP Obj.cell; rw [hrlb', hLb]; simp
        have hhi2 := (Struct.obj_bounds hord' hLay' hx2).2.1
        obtain ⟨h1, -, h3⟩ := Bal.lst_elem (x := x2) (E := 8) (by decide) (by decide) (by decide)
          (by rw [hE8] at hx2s; exact hx2s) hhi2 (I := lN s.memory L) (cap := (lN s.memory L).toNat + 1) (by omega)
        have hcell : x.cell (lN s.memory L).toNat = x2.cell (lN s.memory L).toNat := by
          simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hv2
          rw [hv2, hE8, ← hx2b]; simpa using h3
        obtain ⟨rfl, -⟩ := cell_inj hord' hLay' hx hx2 hk' (by simpa using h1) hcell
        exact hx2b.trans hlP
      -- rd st.memory RLv ≠ rd s.memory (rd s.memory (bo + 40))
      obtain ⟨L3, hL3, hL3b, hL3t, hV⟩ := hLpV
      have hL3eq : L3 = rl' := base_eq (gamOK_of_layout hLay') hrl' hL3 (hL3b.trans hrlb'.symm)
      subst L3
      have hL3c0 : rl'.cell 0 = RLv := by unfold Obj.cell; rw [hrlb', hLb]; simp
      have hLc0 : L.cell 0 = RLv := by unfold Obj.cell; rw [hLb]; simp
      have hArrNe : rd st.memory RLv ≠ rd s.memory (rd s.memory (K.E.bo + BitVec.ofNat 64 40)) := by
        rcases hV with ⟨hEq, -⟩ | ⟨-, hpos, ⟨hlt64, hunal⟩, -⟩
        · rw [hL3c0, hLc0] at hEq; rw [hEq, ← h72s]; exact hne2.symm
        · rw [hL3c0] at hlt64 hunal
          intro heq
          obtain ⟨-, -, -, -, -, -, hwf⟩ := id hr.hG
          obtain ⟨-, -, -, -, -, xlg, hxlg, hxlgb, -, -⟩ := lstHooks_guestR.get Γ s lg (by rw [hlgt]; decide) (hwf.2 lg hlg)
          have hlgP : lP s.memory lg = rd s.memory (rd s.memory (K.E.bo + BitVec.ofNat 64 40)) := by
            unfold lP Obj.cell; rw [hlgb]; simp
          have hposlg := (hLay.1 xlg hxlg).2.2.1
          have hal : p.Allocated xlg.lo := live_alloc hord hLay hxlg (c := xlg.lo) le_rfl (by unfold Obj.hi Obj.lo; omega)
          have heq' : (rd st.memory RLv).toNat = xlg.lo := by unfold Obj.lo; rw [hxlgb, hlgP, heq]
          dsimp only [callEntryStateHOLFinite] at hpos hunal
          have hEpos : 0 < lstE L.ty * (lN s.memory L).toNat := by rw [hE8]; omega
          exact hunal (rd st.memory RLv).toNat le_rfl (by omega) (heq' ▸ hal)
      have hLogS : ∀ o ∈ Γ, o.ty = tLOG → ∀ j, o.HasSlot j → rd st.memory (o.cell j) = rd s.memory (o.cell j) := by
        intro o ho hot j hj
        have hne : o.base ≠ RLv := fun he => by
          have := base_eq (gamOK_of_layout hLay) hL ho (he.trans hLb.symm)
          subst this; rw [hot] at hLt; exact absurd hLt (by decide)
        exact hkeep o ho hne j hj (by rw [hot]; rfl)
      refine ⟨⟨⟨ob', hob', hobb'.trans hobb, hobt'.trans hobt⟩,
        ⟨lg', hlg', hlgb'.trans (hlgb.trans h40s.symm), hlgt'.trans hlgt⟩,
        ⟨rl', hrl', hrlb'.trans (hLb.trans h72st.symm), hrlt'.trans hLt⟩, ?_,
        by rw [h40s, h72st, ← h72s]; exact hne1,
        by rw [h40s, h72st, hlg0s]; exact hArrNe.symm⟩, by rw [h40s, hlg0s, hxbase]; exact hArrNe⟩
      intro i hi
      rw [h40s, hlg1s] at hi
      rw [h40s, hlg0s]
      obtain ⟨-, -, -, -, -, -, hwf⟩ := id hr.hG
      obtain ⟨-, -, -, hNC, -, xlg, hxlg, hxlgb, hxlgT, hxlgS⟩ := lstHooks_guestR.get Γ s lg (by rw [hlgt]; decide) (hwf.2 lg hlg)
      have hxlgAh : xlg.ty = tLSTAh := by
        rcases hxlgT with h | ⟨hs', -⟩
        · rw [h, hlgt]; rfl
        · rw [hlgt] at hs'; exact absurd hs' (by decide)
      have hlgP : lP s.memory lg = rd s.memory (rd s.memory (K.E.bo + BitVec.ofNat 64 40)) := by
        unfold lP Obj.cell; rw [hlgb]; simp
      have hlgN : lN s.memory lg = rd s.memory (rd s.memory (K.E.bo + BitVec.ofNat 64 40) + 8) := by
        unfold lN Obj.cell; rw [hlgb]; rfl
      rw [hlgP] at hxlgb; rw [hlgN] at hNC
      have hE8' : lstE lg.ty = 8 := by rw [hlgt]; decide
      rw [hE8'] at hxlgS
      have hslot : xlg.HasSlot i := by unfold Obj.HasSlot; omega
      have hxe : xlg.cell i = rd s.memory (rd s.memory (K.E.bo + BitVec.ofNat 64 40)) + BitVec.ofNat 64 (8 * i) := by
        unfold Obj.cell; rw [hxlgb]
      have hxlgNe : xlg.base ≠ RLv := fun he => by
        have := base_eq (gamOK_of_layout hLay) hL hxlg (he.trans hLb.symm)
        subst this; rw [hxlgAh] at hLt; exact absurd hLt (by decide)
      have hel := hkeep xlg hxlg hxlgNe i hslot (lstA_prot (Or.inl hxlgAh) i)
      rw [hxe] at hel; rw [hel]
      exact recOK_keep hc.2.2.2.1 hc.2.2.1.1 hLogS (hrb i hi)
    exact ⟨fun h => (hkey h).1, fun h => (hkey h).2⟩
  unfold ptS167
  refine hseqN (P1 := PAg (TLB K ref Z O) (En.set (nm "rl") (.val (.word (x.cell (lN s.memory L).toNat))))) ?_ ?_
  · refine hoare_store fun s' hs' h1 w' v' mem hw' hv' hmem => ?_
    subst h1
    have hww := (evI_lv hslotlk) _ hw'
    simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hww
    subst hww
    have hv'' := (evI_lv (hlk1 _ _ hsll)) _ hv'
    subst hv''
    simp only [flattenHOL] at hmem
    obtain ⟨hd, rfl⟩ := stores_one hmem
    have hnz : ¬ Z (x.cell (lN s.memory L).toNat) :=
      z_ne_cell hr1 (bc_ext hr1 hrun.ext hBC) hx (lstA_not_block (Or.inl hxAh)) hk'
    refine ⟨rfl, ⟨Γ', p', tl_store_gen hr1 hnz (cell_in (tl_ord hr1) (tl_layout hr1) hx hk')
        (G_st_astore hr1.hG hx (Or.inl hxAh) hk' l), ?_⟩, hlk1⟩
    intro hBL0
    have hBL' := hbl_st.1 hBL0
    obtain ⟨⟨ob', hob', hobb', hobt'⟩, ⟨lg', hlg', hlgb', hlgt'⟩, ⟨rl', hrl', hrlb', hrlt'⟩, -⟩ := id hBL'
    have hne_ty : ∀ o ∈ Γ', o.ty ≠ tLSTAh → x.base ≠ o.base := fun o ho hne he => by
      have := base_eq (gamOK_of_layout (tl_layout hrun)) ho hx he
      subst this; exact hne hxAh
    exact boLogs_upd_obj hrun.hG hrun.hp hBL' hx hk'
      (hobb' ▸ hne_ty ob' hob' (by rw [hobt']; decide))
      (hlgb' ▸ hne_ty lg' hlg' (by rw [hlgt']; decide))
      (hrlb' ▸ hne_ty rl' hrl' (by rw [hrlt']; decide))
      (hbl_st.2 hBL0) (by rw [hxAh]; decide) l
  · refine hoare_pre hk ?_
    intro t _ ht
    exact pag_mono ht (env_mono_set hrl _) (fun s h => h)

end tb5

end InitECandidate.Solver.MemSafe.Ptx
