import InitECandidate.Solver.MemSafe.Ptx.PtGrow
import InitECandidate.Solver.MemSafe.Shrink

/-!
# Stable logs consume another 32 bytes on every successful receipt

The new list header and backing array lie above the receipt. The two
objects are disjoint. The header needs 24 bytes and even an empty log
list has room for one eight-byte entry. Specialize Ptx.PtT22 to retain
the larger endpoint as a persistent object.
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

variable {σ : Type}

open InitECandidate.Solver.MemSafe.Hooks

/-- Persistent heap objects stay below the current frontier. -/
theorem persistentHigh {A : TlA σ} {ref : BitVec 64 → BitVec 64} {Z : BitVec 64 → Prop}
    {O : List Obj} {s : State σ} {Γ : Gam} {p : Ptrs} {k : Nat}
    (hr : TlS A ref Z O s Γ p) (bound : ∃ o ∈ O, k ≤ o.hi) : k ≤ p.hp := by
  obtain ⟨o, ho, h⟩ := bound
  obtain ⟨u, hu, hb, ht, hs⟩ := hr.hO o ho
  have he := ((live_of (tl_layout hr) hu).1 (ht ▸ hr.hOh o ho)).2
  unfold Obj.hi at he h
  rw [hb] at he
  omega

private theorem newHigh {p p' : Ptrs} {Γ Γ' : Gam} {u : Obj}
    (h0 : p.Ordered) (h1 : p'.Ordered) (hl : Layout guestC p' Γ')
    (hn : NewFresh Γ Γ' p p') (hu : u ∈ Γ') (hheap : (guestC.ty u.ty).region = .heap)
    (hne : ∀ o ∈ Γ, u.base ≠ o.base) : p.hp ≤ u.base.toNat := by
  have hpos := (hl.1 u hu).2.2.1
  rcases hn u hu u.base le_rfl (by unfold Obj.hi; omega) with ⟨o,ho,hb,-⟩ | h
  · exact absurd hb.symm (hne _ ho)
  · have hi := ((live_of hl hu).1 hheap).2
    unfold Obj.hi at hi
    unfold Ptrs.Ordered at h0 h1
    unfold Fresh at h
    omega

section tb3b
variable {K : TlCtx σ} {ref : BitVec 64 → BitVec 64} {Z : BitVec 64 → Prop} {O : List Obj} {En : Env}
  {QT : Option (PanSemResultExact 64) → State σ → Prop}

/-- `ptS159` to `ptS164`: `stable_logs = lst_new(8, cap); st stable_logs + 8, nl; stable_lp = ..; i = 0`. -/
theorem tb3Rise {nlw : BitVec 64} (hP : TlPre K) (hQT : LocIns QT)
    (hBC : ∀ a, Z a → ∃ o ∈ K.E.Γ0, o.ty ∈ bkTys ∧ ∃ k, o.HasSlot k ∧ a = o.cell k)
    (hnl : En (nm "nl") = some (.val (.word nlw))) (hnlb : nlw.toNat ≤ 2 ^ 25)
    (hcap : En (nm "stable_log_cap") = some (.val (.word (capOf nlw))))
    (hsl : En (nm "stable_logs") = none) (hlp : En (nm "stable_lp") = none) (hi : En (nm "i") = none)
    (hold : ∃ o ∈ O, K.q0.hp + 672 ≤ o.hi)
    (hk : ∀ l q : BitVec 64,
      (∃ o ∈ O ++ [⟨q, tLSTAh, 8 * (capOf nlw).toNat⟩] ++ [⟨l, tLSTh, 24⟩], K.q0.hp + 704 ≤ o.hi) →
      Hoare σ guestCtx (PAg (fun u => ∃ Γ p,
          TlS K.A ref Z (O ++ [⟨q, tLSTAh, 8 * (capOf nlw).toNat⟩] ++ [⟨l, tLSTh, 24⟩]) u Γ p ∧
          BoLogsImp K Γ u p ∧
          (BoLogsOK K.E.Γ0 K.E.s0.memory K.q0.hp K.E.bo → q ≠ rd u.memory (rd u.memory (K.E.bo + BitVec.ofNat 64 40))))
        (((En.set (nm "stable_logs") (.val (.word l))).set (nm "stable_lp") (.val (.word q))).set (nm "i")
          (.val (.word 0)))) ptS164 QT) :
    Hoare σ guestCtx (PAg (TLB K ref Z O) En) ptS159 QT := by
  have hc0 : 0 < (capOf nlw).toNat := capOf_pos
  have hc25 : (capOf nlw).toNat ≤ 2 ^ 25 := capOf_le hnlb
  have hEC : 8 * (capOf nlw).toNat < 2 ^ 64 := by
    have : (2 : Nat) ^ 25 < 2 ^ 60 := by norm_num
    have : (2 : Nat) ^ 60 * 8 ≤ 2 ^ 64 := by norm_num
    omega
  have hf := sumSpec_lstNewV (σ := σ) (t := tLSTh) (c := (capOf nlw).toNat) lstTLSTh_ok (by decide) hc0
    (by rw [lstE_tLSTh]; exact hEC)
  have hcn : (BitVec.ofNat 64 (capOf nlw).toNat) = capOf nlw := by simp
  unfold ptS159
  refine hdecCallK (locIns_resIns hQT _)
    ((sumSpecA_relX hf).and (funSpec_pt_gw_all guestCtx_code lstnew_fin)) ?_
  intro s hs hpa vs hvs callee v st ⟨hR, hgl⟩ hst hsh
  obtain ⟨⟨Γ, p, hr, hbl⟩, hlk⟩ := hpa
  obtain ⟨x1, x2, rfl, hx1, hx2⟩ := evs2 hvs
  have hx1' : x1 = .val (.word (BitVec.ofNat 64 (lstE tLSTh))) := by
    rw [lstE_tLSTh]; exact (evI_cw s 8) x1 hx1
  have hx2' : x2 = .val (.word (BitVec.ofNat 64 (capOf nlw).toNat)) := by
    rw [hcn]; exact (evI_lv (hlk _ _ hcap)) x2 hx2
  subst hx1' hx2'
  obtain ⟨Γ', p', l, q, hc, hrun, hv, hΓ, hm0, hm8, hm16⟩ := lstnew_core hc0 hEC hr (callee := callee) (v := v) hR hgl
  subst hv
  set c := (capOf nlw).toNat with hcdef
  have harr_l : (⟨q, tLSTAh, lstE tLSTh * c⟩ : Obj) ∈ Γ' := by rw [hΓ]; simp
  have harr : (⟨q, tLSTAh, 8 * c⟩ : Obj) ∈ Γ' := by rw [lstE_tLSTh] at harr_l; exact harr_l
  have hdhr : (⟨l, tLSTh, 24⟩ : Obj) ∈ Γ' := by rw [hΓ]; simp
  have hLay' := tl_layout hrun
  -- Disjointness of freshly appended `arr` and `hdr` from every pre-existing object `o ∈ Γ`.
  have hne_prev : ∀ o ∈ Γ, l ≠ o.base ∧ q ≠ o.base := by
    intro o ho
    let Γ1 : Gam := Γ ++ [⟨q, tLSTAh, lstE tLSTh * c⟩] ++ [⟨l, tLSTh, 24⟩]
    have hLay'' : Layout guestC p' Γ1 := by dsimp only [Γ1]; rwa [← hΓ]
    obtain ⟨i, hi, rfl⟩ := List.getElem_of_mem ho
    have hi1 : i < Γ1.length := by simp [Γ1]; omega
    have hjq : Γ.length < Γ1.length := by simp [Γ1]
    have hjl : Γ.length + 1 < Γ1.length := by simp [Γ1]
    have hget_i : Γ1[i]'hi1 = Γ[i]'hi := by simp [Γ1, List.getElem_append_left hi]
    have hget_q : Γ1[Γ.length]'hjq = ⟨q, tLSTAh, lstE tLSTh * c⟩ := by simp [Γ1]
    have hget_l : Γ1[Γ.length + 1]'hjl = ⟨l, tLSTh, 24⟩ := by simp [Γ1]
    have hpos_i : 0 < (Γ[i]'hi).size := (hLay''.1 _ (hget_i ▸ List.getElem_mem hi1)).2.2.1
    have hpos_q : 0 < lstE tLSTh * c := (hLay''.1 _ (hget_q ▸ List.getElem_mem hjq)).2.2.1
    have hpos_l : 0 < (24 : Nat) := by omega
    constructor
    · intro heq
      have hdis := hLay''.2 i (Γ.length + 1) hi1 hjl (by omega)
      rw [hget_i, hget_l] at hdis
      simp only [Obj.hi, Obj.lo] at hdis
      rw [heq] at hdis; rcases hdis with hdis | hdis <;> omega
    · intro heq
      have hdis := hLay''.2 i Γ.length hi1 hjq (by omega)
      rw [hget_i, hget_q] at hdis
      simp only [Obj.hi, Obj.lo] at hdis
      rw [heq] at hdis; rcases hdis with hdis | hdis <;> omega
  have hnew : ∃ o ∈ O ++ [⟨q, tLSTAh, 8 * c⟩] ++ [⟨l, tLSTh, 24⟩], K.q0.hp + 704 ≤ o.hi := by
    have hg : K.q0.hp + 672 ≤ p.hp := persistentHigh hr hold
    have hl : p.hp ≤ l.toNat := newHigh (tl_ord hr) (tl_ord hrun) hLay' hc.2.2.2.2.1 hdhr
      (by show (guestC.ty tLSTh).region = .heap; decide) (fun o ho => (hne_prev o ho).1)
    have hq : p.hp ≤ q.toNat := newHigh (tl_ord hr) (tl_ord hrun) hLay' hc.2.2.2.2.1 harr
      (by show (guestC.ty tLSTAh).region = .heap; decide) (fun o ho => (hne_prev o ho).2)
    have hd := MemSafe.layout_disj hLay' hdhr harr (fun h => by
      have ht : tLSTh = tLSTAh := congrArg Obj.ty h
      exact absurd ht (by decide))
    change l.toNat + 24 ≤ q.toNat ∨ q.toNat + 8 * c ≤ l.toNat at hd
    have hc1 : 0 < c := hc0
    rcases hd with hd | hd
    · exact ⟨⟨q, tLSTAh, 8 * c⟩, by simp, by change _ ≤ q.toNat + 8 * c; omega⟩
    · exact ⟨⟨l, tLSTh, 24⟩, by simp, by change _ ≤ l.toNat + 24; omega⟩
  have hnoAC : ∀ a, ArgCells (HtabEntries.lnSigL tLSTh c).params
      [.val (.word (BitVec.ofNat 64 (lstE tLSTh))), .val (.word (BitVec.ofNat 64 c))] a →
      ¬ ProtCell guestC Γ a := by
    rintro a ⟨i, w, -, ⟨n, hn, -⟩ | ⟨j, c', d, x, hn, -, -⟩⟩ <;>
      (have := List.mem_of_getElem? hn; simp [HtabEntries.lnSigL] at this)
  have hbl_st : BoLogsImp K Γ' st p' := by
    intro hBL0
    have hGe : G guestC (HR σ) Γ (callEntryStateHOLFinite s callee) :=
      (G_locFree Hooks.guestHooksR_lawful s _ _).mpr hr.hG
    exact boLogs_of_sumCore hGe hc hnoAC (hbl hBL0) (fun _ _ h => h.2.elim)
  have hbl_ne : BoLogsOK K.E.Γ0 K.E.s0.memory K.q0.hp K.E.bo →
      l ≠ K.E.bo ∧ l ≠ rd st.memory (K.E.bo + BitVec.ofNat 64 40) ∧
      l ≠ rd st.memory (K.E.bo + BitVec.ofNat 64 72) ∧
      l ≠ rd st.memory (rd st.memory (K.E.bo + BitVec.ofNat 64 40)) ∧
      q ≠ rd st.memory (rd st.memory (K.E.bo + BitVec.ofNat 64 40)) := by
    intro hBL0
    have hBLs := hbl hBL0
    have hBLt := hbl_st hBL0
    obtain ⟨⟨ob, hob, hobb, hobt⟩, ⟨lg, hlg, hlgb, hlgt⟩, ⟨rl, hrl, hrlb, hrlt⟩, -, -, -⟩ := hBLs
    have hGe : G guestC (HR σ) Γ (callEntryStateHOLFinite s callee) :=
      (G_locFree Hooks.guestHooksR_lawful s _ _).mpr hr.hG
    have hLay0 := tl_layout hr
    have hord0 := tl_ord hr
    have keep0 : ∀ o ∈ Γ, (o.ty = tBO ∨ o.ty = tLSTh) → ∀ j, o.HasSlot j →
        rd st.memory (o.cell j) = rd s.memory (o.cell j) := by
      intro o ho hty j hj
      have hpr : (guestC.ty o.ty).slot j = .prot := by
        rcases hty with h | h
        · rw [h]; exact slot_block (by simp [blockTys]) j
        · rw [h]; exact lst_prot tLSTh (by decide) j
      have hm := sumCore_protW (PW := fun _ => False) hc hGe hnoAC
        (fun _ _ h => h.2.elim) (o.cell j) ⟨o, ho, j, hj, hpr, rfl⟩ id
      unfold rd; rw [hm]; rfl
    have hobSz : 88 ≤ ob.size := by have := (hLay0.1 ob hob).2.2.2.1; rw [hobt] at this; exact this
    have hlgSz : 24 ≤ lg.size := lst_size (gamOK_of_layout hLay0) hlg (by rw [hlgt]; decide)
    have h40 : rd st.memory (K.E.bo + BitVec.ofNat 64 40) = rd s.memory (K.E.bo + BitVec.ofNat 64 40) := by
      have := keep0 ob hob (Or.inl hobt) 5 (by unfold Obj.HasSlot; omega)
      unfold Obj.cell at this; rwa [hobb] at this
    have h72 : rd st.memory (K.E.bo + BitVec.ofNat 64 72) = rd s.memory (K.E.bo + BitVec.ofNat 64 72) := by
      have := keep0 ob hob (Or.inl hobt) 9 (by unfold Obj.HasSlot; omega)
      unfold Obj.cell at this; rwa [hobb] at this
    have hlg0 : rd st.memory (rd s.memory (K.E.bo + BitVec.ofNat 64 40)) =
        rd s.memory (rd s.memory (K.E.bo + BitVec.ofNat 64 40)) := by
      have := keep0 lg hlg (Or.inr hlgt) 0 (by unfold Obj.HasSlot; omega)
      unfold Obj.cell at this; simpa [hlgb] using this
    obtain ⟨-, -, -, -, -, -, hwf⟩ := id hr.hG
    obtain ⟨-, -, -, -, -, xlg, hxlg, hxlgb, -, -⟩ := lstHooks_guestR.get Γ s lg (by rw [hlgt]; decide) (hwf.2 lg hlg)
    have hlgP : lP s.memory lg = rd s.memory (rd s.memory (K.E.bo + BitVec.ofNat 64 40)) := by
      unfold lP Obj.cell; rw [hlgb]; simp
    rw [h40, h72, hlg0]
    exact ⟨(hobb ▸ (hne_prev ob hob).1), (hlgb ▸ (hne_prev lg hlg).1), (hrlb ▸ (hne_prev rl hrl).1),
      (hlgP ▸ hxlgb ▸ (hne_prev xlg hxlg).1), (hlgP ▸ hxlgb ▸ (hne_prev xlg hxlg).2)⟩
  have hrA := tl_addO hrun harr (show (guestC.ty tLSTAh).region = Region.heap by decide)
  have hr1 := tl_addO hrA hdhr (show (guestC.ty tLSTh).region = Region.heap by decide)
  have hr1' := tl_set hr1 (nm "stable_logs") (.val (.word l))
  have hlk1 : LKE (En.set (nm "stable_logs") (.val (.word l)))
      (setVarHOLFinite (nm "stable_logs") (.val (.word l)) { st with locals := s.locals }) :=
    lke_set (lke_restore hlk) _ _
  have hk0 : (⟨l, tLSTh, 24⟩ : Obj).HasSlot 0 := by simp [Obj.HasSlot]
  have hk1 : (⟨l, tLSTh, 24⟩ : Obj).HasSlot 1 := by simp [Obj.HasSlot]
  have hreg : (guestC.ty tLSTh).region = Region.heap := by decide
  have hst : guestSt tLSTh = false := by decide
  have hBCΓ := bc_ext hr1 hrun.ext hBC
  have hZl : ¬ Z l := by
    have := z_ne_cell hr1 hBCΓ hdhr (x := ⟨l, tLSTh, 24⟩) (lst_not_bk lstTLSTh_ok) hk0
    simpa [Obj.cell] using this
  have hZl8 : ¬ Z (l + BitVec.ofNat 64 8) := by
    have := z_ne_cell hr1 hBCΓ hdhr (x := ⟨l, tLSTh, 24⟩) (lst_not_bk lstTLSTh_ok) hk1
    simpa [Obj.cell] using this
  have hcn' : (BitVec.ofNat 64 c).toNat = c := by
    rw [BitVec.toNat_ofNat]; exact Nat.mod_eq_of_lt (by omega)
  have hG' : G guestC (HR σ) Γ' { st with memory := Frames.upd st.memory (l + BitVec.ofNat 64 8) nlw } :=
    G_st_newhdr hrun.hG hdhr harr_l hm0 hm16 hcn' (by have := capOf_ge (nlw := nlw); omega) hc0
  have hnlk : (En.set (nm "stable_logs") (.val (.word l))) (nm "nl") = some (.val (.word nlw)) := by
    rw [env_set_ne _ _ (by decide)]; exact hnl
  have hlk_sl : (setVarHOLFinite (nm "stable_logs") (.val (.word l)) { st with locals := s.locals }).locals.lookup
      (nm "stable_logs") = some (.val (.word l)) := lk_set_self _ _ _
  have hl0 : l + BitVec.ofNat 64 0 = l := by simp
  have hne8 : l ≠ l + BitVec.ofNat 64 8 := by
    intro he
    have := congrArg BitVec.toNat he
    have h8 : (BitVec.ofNat 64 8).toNat = 8 := rfl
    rw [BitVec.toNat_add, h8] at this
    have hb := (tl_ord hr1').2.1
    have hl := (tl_layout hr1').1 _ hdhr
    have hlive' := hl.2.2.2.2
    rw [show (guestC.ty (⟨l, tLSTh, 24⟩ : Obj).ty).region = Region.heap from hreg] at hlive'
    have : heapEnd < 2 ^ 64 := by unfold heapEnd; norm_num
    obtain ⟨hh1, hh2⟩ := hlive'
    simp only [Obj.lo] at hh2
    omega
  let B1 : State σ → Prop := fun u => ∃ Γ1 p1,
    TlS K.A (fun a => if a = l then q else ref a) (fun a => Z a ∨ a = l)
      (O ++ [⟨q, tLSTAh, 8 * c⟩] ++ [⟨l, tLSTh, 24⟩]) u Γ1 p1 ∧
    BoLogsImp K Γ1 u p1 ∧
    (BoLogsOK K.E.Γ0 K.E.s0.memory K.q0.hp K.E.bo → q ≠ rd u.memory (rd u.memory (K.E.bo + BitVec.ofNat 64 40)))
  have hB1 : BLoc B1 := fun u' loc' clk' ⟨Γ1, p1, hr1'', hbl1, hqne⟩ =>
    ⟨Γ1, p1, tl_loc hr1'' loc' clk', hbl1, hqne⟩
  unfold ptS161
  refine hseqN (P1 := PAg B1 (En.set (nm "stable_logs") (.val (.word l)))) ?_ ?_
  · refine hoare_store fun s' hs' h1 w' v' mem hw' hv' hmem => ?_
    subst h1
    have hw'' := (evI_add (evI_lv hlk_sl) (evI_cw _ 8)) _ hw'
    simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hw''
    subst hw''
    have hv'' := (evI_lv (hlk1 _ _ hnlk)) _ hv'
    subst hv''
    simp only [flattenHOL] at hmem
    obtain ⟨hd, rfl⟩ := stores_one hmem
    refine ⟨rfl, ?_⟩
    have h2 := tl_store_gen hr1' hZl8 (by simpa [Obj.cell] using cell_in (tl_ord hr1') (tl_layout hr1') hdhr (o := ⟨l, tLSTh, 24⟩) hk1) hG'
    have h3 := tl_extend h2 (c := l) (x := q)
      ⟨⟨l, tLSTh, 24⟩, hdhr, hreg, hst, 0, hk0, lstH_prot 0, by unfold Obj.cell; simp⟩
      (by
        show rd (Frames.upd st.memory (l + BitVec.ofNat 64 8) nlw) l = q
        rw [rd_upd_ne _ _ hne8]
        simpa [hl0] using hm0)
    refine ⟨⟨Γ', p', h3, ?_, ?_⟩, hlk1⟩
    · intro hBL0
      obtain ⟨h1, h2', h3', h4', -⟩ := hbl_ne hBL0
      have hc1 : (⟨l, tLSTh, 24⟩ : Obj).cell 1 = l + BitVec.ofNat 64 8 := rfl
      rw [← hc1]
      exact boLogs_upd_obj hrun.hG hrun.hp (hbl_st hBL0) hdhr hk1 h1 h2' h3' h4' (by show tLSTh ≠ tLOG; decide) nlw
    · intro hBL0
      obtain ⟨h1, h2', -, -, hqne⟩ := hbl_ne hBL0
      obtain ⟨⟨ob', hob', hobb', hobt'⟩, ⟨lg', hlg', hlgb', hlgt'⟩, -⟩ := hbl_st hBL0
      have hobSz' : 88 ≤ ob'.size := by have := (hLay'.1 ob' hob').2.2.2.1; rw [hobt'] at this; exact this
      have hlgSz' : 24 ≤ lg'.size := lst_size (gamOK_of_layout hLay') hlg' (by rw [hlgt']; decide)
      have h40' : rd (Frames.upd st.memory (l + BitVec.ofNat 64 8) nlw) (K.E.bo + BitVec.ofNat 64 40) =
          rd st.memory (K.E.bo + BitVec.ofNat 64 40) := by
        have hco : ob'.cell 5 = K.E.bo + BitVec.ofNat 64 40 := by unfold Obj.cell; rw [hobb']
        rw [← hco, rd_upd_ne _ _ (fun he => h1 (by
          have hc1 : l + BitVec.ofNat 64 8 = (⟨l, tLSTh, 24⟩ : Obj).cell 1 := rfl
          obtain ⟨rfl, -⟩ := cell_inj (tl_ord hrun) hLay' hob' hdhr (by unfold Obj.HasSlot; omega) hk1 (he.trans hc1)
          exact hobb'))]
      have hlg0' : rd (Frames.upd st.memory (l + BitVec.ofNat 64 8) nlw) (rd st.memory (K.E.bo + BitVec.ofNat 64 40)) =
          rd st.memory (rd st.memory (K.E.bo + BitVec.ofNat 64 40)) := by
        have hcl : lg'.cell 0 = rd st.memory (K.E.bo + BitVec.ofNat 64 40) := by unfold Obj.cell; rw [hlgb']; simp
        rw [← hcl, rd_upd_ne _ _ (fun he => h2' (by
          have hc1 : l + BitVec.ofNat 64 8 = (⟨l, tLSTh, 24⟩ : Obj).cell 1 := rfl
          obtain ⟨rfl, -⟩ := cell_inj (tl_ord hrun) hLay' hlg' hdhr (by unfold Obj.HasSlot; omega) hk1 (he.trans hc1)
          exact hlgb'))]
      show q ≠ rd (Frames.upd st.memory (l + BitVec.ofNat 64 8) nlw)
        (rd (Frames.upd st.memory (l + BitVec.ofNat 64 8) nlw) (K.E.bo + BitVec.ofNat 64 40))
      rw [h40', hlg0']; exact hqne
  · unfold ptS162
    refine hdecT_g hB1 (locIns_resIns hQT _) (w := q) ?_ ?_
    · intro s'' hpa v'' hv''
      obtain ⟨⟨Γ1, p1, hr1'', -, -⟩, hlk''⟩ := hpa
      have hsl'' : s''.locals.lookup (nm "stable_logs") = some (.val (.word l)) := hlk'' _ _ (env_set_self _ _ _)
      have h := evI_ld (evI_add (evI_lv hsl'') (evI_cw s'' 0))
      have h2 := h v'' hv''
      have hkl := hr1''.keep (l + BitVec.ofNat 64 0) (by rw [hl0]; exact Or.inr rfl)
      rw [h2]
      show ValueHOL.val (HolWordLab.word (rd s''.memory (l + BitVec.ofNat 64 0))) = _
      rw [hkl]
      simp [hl0]
    · unfold ptS163
      refine hseqN (hassignT_g hB1 (w' := 0) (fun s hpa v hv => (evI_cw s 0) v hv)) ?_
      refine hoare_pre (hk l q hnew) ?_
      intro t _ ⟨⟨Γ1, p1, ht, hbl1, hqne⟩, hlk'⟩
      refine ⟨⟨Γ1, p1, tl_ref_congr (tl_restrict ht (fun a ha => Or.inl ha)) (fun a ha => by
        have hne : a ≠ l := fun he => hZl (he ▸ ha)
        show ref a = if a = l then q else ref a
        rw [if_neg hne]), hbl1, hqne⟩, hlk'⟩

end tb3b
#print axioms tb3Rise
end InitECandidate.Solver.MemSafe.Ptx
