import InitECandidate.Solver.MemSafe.Ptx.PtV5

/-!
# F3h: linking the tail's context to the transaction's entry (`PtLink`, `PtEnd`)
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.MemSafe.Ptx
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Hooks InitECandidate.Solver.MemSafe.Frames InitECandidate.Solver.MemSafe.Entry

variable {σ : Type}

/-- **`KeepH` of the walk.** -/
theorem keepH_ptRun {E : PtE σ} {D : BitVec 64 → Option (BitVec 64)} {Γe : Gam} {u : State σ} {p : Ptrs}
    (h : PtRun D E.Γ0 E.s0 E.p0 Γe u p) : KeepH guestC E.Γ0 Γe E.s0 u := by
  intro q0 p' hq0 hp' hord0
  obtain ⟨⟨q, hq, hcase⟩, hpu, hmono, hext, hnf, hG, -⟩ := h
  obtain rfl : q = q0 := Option.some.inj (hq.symm.trans hq0)
  obtain rfl : p = p' := Option.some.inj (hpu.symm.trans hp')
  have hp0hp : E.p0.hp = q.hp := by rcases hcase with h | h <;> rw [h] <;> rfl
  obtain ⟨q', hq', hord, hL, -⟩ := id hG
  obtain rfl : q' = p := Option.some.inj (hq'.symm.trans hpu)
  refine ⟨by have := hmono.1; omega, fun x hx _ => hext x hx, fun o ho hr a h1 h2 => ?_⟩
  rcases hnf o ho a h1 h2 with h | h
  · exact Or.inl h
  · right
    have hb := (Struct.obj_bounds hord hL ho).2.2.1 hr
    have ho8 := hord
    unfold Ptrs.Ordered at ho8
    unfold Fresh at h
    have hp0 : E.p0.fp ≥ heapEnd ∧ E.p0.hp = q.hp := by
      rcases hcase with h | h
      · rw [h]; exact ⟨hord0.2.2.1, rfl⟩
      · rw [h]; exact ⟨le_rfl, rfl⟩
    simp only [Obj.hi] at h2
    simp only [Obj.hi, Obj.lo] at hb
    omega

theorem keepH_sub {C : Cfg} {Γ Γ' Γ'' : Gam} {s t : State σ} (h : KeepH C Γ Γ' s t) (hsub : ∀ o ∈ Γ'', o ∈ Γ')
    (hsurv : ∀ p p', ptrsOf s = some p → ptrsOf t = some p' → p.Ordered →
      ∀ x ∈ Γ, (C.ty x.ty).region = .heap → ∃ x' ∈ Γ'', x'.base = x.base ∧ x'.ty = x.ty ∧ x.size ≤ x'.size) :
    KeepH C Γ Γ'' s t := by
  intro p p' hp hp' hord
  obtain ⟨h1, -, h3⟩ := h p p' hp hp' hord
  exact ⟨h1, fun x hx hr => hsurv p p' hp hp' hord x hx hr, fun o ho hr a l1 l2 => h3 o (hsub o ho) hr a l1 l2⟩

/-- **The link between the tail's context and the transaction's entry.** -/
structure PtLink (E : PtE σ) (K : TlCtx σ) : Prop where
  keep : KeepH guestC E.Γ0 K.E.Γ0 E.s0 K.E.s0
  blk : ∀ o ∈ E.Γ0, o.ty ∈ blockTys → ∀ k, o.HasSlot k → ¬ E.WSet (o.cell k) →
    ∃ o' ∈ K.E.Γ0, o'.base = o.base ∧ o'.ty = o.ty ∧ o'.HasSlot k ∧
      rd K.E.s0.memory (o.cell k) = rd E.s0.memory (o.cell k)
  plk : ∀ o ∈ E.Γ0, o.ty ∈ recKTys → ∀ k, o.HasSlot k → (guestC.ty o.ty).slot k = .prot →
    ∃ o' ∈ K.E.Γ0, o'.base = o.base ∧ o'.ty = o.ty ∧ o'.HasSlot k ∧
      rd K.E.s0.memory (o.cell k) = rd E.s0.memory (o.cell k)
  boLogs : ∀ p0, ptrsOf E.s0 = some p0 → BoLogsOK E.Γ0 E.s0.memory p0.hp E.bo →
    BoLogsOK K.E.Γ0 K.E.s0.memory K.q0.hp K.E.bo
  idx : K.E.idx = E.idx
  txs : K.E.txs = E.txs
  rcs : K.E.rcs = E.rcs
  bo : K.E.bo = E.bo

def PtEnd (E : PtE σ) (t : State σ) : Prop := ∃ K : TlCtx σ, PtLink E K ∧ TailPost K t

theorem ptEnd_loc {E : PtE σ} {t : State σ} (h : PtEnd E t) (l : Locs) (c : Nat) :
    PtEnd E { t with locals := l, clock := c } := by
  obtain ⟨K, hK, hT⟩ := h
  exact ⟨K, hK, tailPost_loc hT l c⟩

section link
variable {E : PtE σ} {D : BitVec 64 → Option (BitVec 64)} {Γe Γ' : Gam} {u t : State σ} {p q : Ptrs}

/-- `BoLogsOK` survives any step that keeps heap objects, grows `hp`, and preserves `bo[40]`, `bo[72]`, `L40[0,1]`,
`L72[0]`, `arr40`, and all `tLOG` cells. -/
private theorem boLogs_step_heap {Γ1 Γ2 : Gam} {s1 s2 : State σ} {hp1 hp2 : Nat} {bo : BitVec 64}
    (hG : G guestC (HR σ) Γ1 s1)
    (hext : ∀ o ∈ Γ1, (guestC.ty o.ty).region = .heap → ∃ o' ∈ Γ2, o'.base = o.base ∧ o'.ty = o.ty ∧ o.size ≤ o'.size)
    (hh : hp1 ≤ hp2) (hBL : BoLogsOK Γ1 s1.memory hp1 bo)
    (h40 : rd s2.memory (bo + BitVec.ofNat 64 40) = rd s1.memory (bo + BitVec.ofNat 64 40))
    (h72 : rd s2.memory (bo + BitVec.ofNat 64 72) = rd s1.memory (bo + BitVec.ofNat 64 72))
    (hL40 : ∀ L ∈ Γ1, L.base = rd s1.memory (bo + BitVec.ofNat 64 40) → L.ty = tLSTh →
      ∀ k, k < 2 → rd s2.memory (L.cell k) = rd s1.memory (L.cell k))
    (hL72 : ∀ R ∈ Γ1, R.base = rd s1.memory (bo + BitVec.ofNat 64 72) → R.ty = tLSTh →
      rd s2.memory (R.cell 0) = rd s1.memory (R.cell 0))
    (hArr : ∀ x ∈ Γ1, x.ty = tLSTAh → x.base = rd s1.memory (rd s1.memory (bo + BitVec.ofNat 64 40)) →
      ∀ k, x.HasSlot k → rd s2.memory (x.cell k) = rd s1.memory (x.cell k))
    (hLog : ∀ o ∈ Γ1, o.ty = tLOG → ∀ k, o.HasSlot k → rd s2.memory (o.cell k) = rd s1.memory (o.cell k)) :
    BoLogsOK Γ2 s2.memory hp2 bo := by
  obtain ⟨⟨ob, hob, hobb, hobt⟩, ⟨lg, hlg, hlgb, hlgt⟩, ⟨rl, hrl, hrlb, hrlt⟩, hrb, hne1, hne2⟩ := hBL
  obtain ⟨ob', hob', hobb', hobt', -⟩ := hext ob hob (by rw [hobt]; decide)
  obtain ⟨lg', hlg', hlgb', hlgt', -⟩ := hext lg hlg (by rw [hlgt]; decide)
  obtain ⟨rl', hrl', hrlb', hrlt', -⟩ := hext rl hrl (by rw [hrlt]; decide)
  have hL0 : rd s2.memory (rd s1.memory (bo + BitVec.ofNat 64 40)) =
      rd s1.memory (rd s1.memory (bo + BitVec.ofNat 64 40)) := by
    have := hL40 lg hlg hlgb hlgt 0 (by omega)
    unfold Obj.cell at this; simpa [hlgb] using this
  have hL1 : rd s2.memory (rd s1.memory (bo + BitVec.ofNat 64 40) + 8) =
      rd s1.memory (rd s1.memory (bo + BitVec.ofNat 64 40) + 8) := by
    have := hL40 lg hlg hlgb hlgt 1 (by omega)
    unfold Obj.cell at this; simpa [hlgb] using this
  have hR0 : rd s2.memory (rd s1.memory (bo + BitVec.ofNat 64 72)) =
      rd s1.memory (rd s1.memory (bo + BitVec.ofNat 64 72)) := by
    have := hL72 rl hrl hrlb hrlt
    unfold Obj.cell at this; simpa [hrlb] using this
  refine ⟨⟨ob', hob', hobb'.trans hobb, hobt'.trans hobt⟩,
    ⟨lg', hlg', hlgb'.trans (hlgb.trans h40.symm), hlgt'.trans hlgt⟩,
    ⟨rl', hrl', hrlb'.trans (hrlb.trans h72.symm), hrlt'.trans hrlt⟩, ?_, by rw [h40, h72]; exact hne1,
    by rw [h40, h72, hL0, hR0]; exact hne2⟩
  intro i hi
  rw [h40, hL1] at hi
  rw [h40, hL0]
  have hlt : lg.ty ∈ lstTys := by rw [hlgt]; decide
  obtain ⟨-, -, -, -, -, -, hwf⟩ := id hG
  obtain ⟨-, -, -, hNC, -, x, hx, hxb, hxt, hxs⟩ := lstHooks_guestR.get _ _ lg hlt (hwf.2 lg hlg)
  have hxAh : x.ty = tLSTAh := by
    rcases hxt with h | ⟨hs, -⟩
    · rw [h, hlgt]; rfl
    · rw [hlgt] at hs; exact absurd hs (by decide)
  have hlP : lP s1.memory lg = rd s1.memory (rd s1.memory (bo + BitVec.ofNat 64 40)) := by
    unfold lP Obj.cell; rw [hlgb]; simp
  have hlN : lN s1.memory lg = rd s1.memory (rd s1.memory (bo + BitVec.ofNat 64 40) + 8) := by
    unfold lN Obj.cell; rw [hlgb]; rfl
  rw [hlP] at hxb
  rw [hlN] at hNC
  have hE8 : lstE lg.ty = 8 := by rw [hlgt]; decide
  rw [hE8] at hxs
  have hslot : x.HasSlot i := by unfold Obj.HasSlot; omega
  have hxe : x.cell i = rd s1.memory (rd s1.memory (bo + BitVec.ofNat 64 40)) + BitVec.ofNat 64 (8 * i) := by
    unfold Obj.cell; rw [hxb]
  have hel := hArr x hx hxAh hxb i hslot
  rw [hxe] at hel
  rw [hel]
  obtain ⟨⟨h1, h2, o, ho, hb, ht, hsz⟩, h3, h4⟩ := hrb i hi
  obtain ⟨o', ho', hb', ht', hsz'⟩ := hext o ho (by rw [ht]; decide)
  have hk2 : rd s2.memory (rd s1.memory (rd s1.memory (rd s1.memory (bo + BitVec.ofNat 64 40)) + BitVec.ofNat 64 (8 * i)) + BitVec.ofNat 64 16) =
      rd s1.memory (rd s1.memory (rd s1.memory (rd s1.memory (bo + BitVec.ofNat 64 40)) + BitVec.ofNat 64 (8 * i)) + BitVec.ofNat 64 16) := by
    have := hLog o ho ht 2 (by unfold Obj.HasSlot; omega)
    unfold Obj.cell at this; rwa [hb] at this
  have hk4 : rd s2.memory (rd s1.memory (rd s1.memory (rd s1.memory (bo + BitVec.ofNat 64 40)) + BitVec.ofNat 64 (8 * i)) + BitVec.ofNat 64 32) =
      rd s1.memory (rd s1.memory (rd s1.memory (rd s1.memory (bo + BitVec.ofNat 64 40)) + BitVec.ofNat 64 (8 * i)) + BitVec.ofNat 64 32) := by
    have := hLog o ho ht 4 (by unfold Obj.HasSlot; omega)
    unfold Obj.cell at this; rwa [hb] at this
  exact ⟨⟨h1, le_trans h2 hh, o', ho', hb'.trans hb, ht'.trans ht, le_trans hsz hsz'⟩,
    by rw [hk2]; exact h3, by rw [hk4]; exact h4⟩

/-- **`PtLink` of the re-anchored context.** -/
theorem mk_link (hP : PtPreB E) (hOH : OwnerHeap E.Γ0) (hrun : PtRun D E.Γ0 E.s0 E.p0 Γe u p) (hD : ∀ a, D a ≠ none → E.WSet a)
    (hq : ptrsOf t = some q) (hkeep : KeepH guestC Γe Γ' u t) (hbk : BKeep guestC Γe u t)
    (hG' : G guestC (HR σ) Γ' t) (hord : q.Ordered) (hL : Layout guestC q Γ') (outw sender d : BitVec 64) :
    PtLink E (mkCtx E Γ' t q hq hord hL outw sender d) := by
  have hext := ptRun_ext hrun
  have hp := ptRun_ptrs hrun
  have hordp := ptRun_ord hrun
  have h1 := keepH_ptRun hrun
  have h2 := KeepH.trans h1 hkeep hp hordp
  refine ⟨keepH_sub h2 (fun o ho => (mem_keepG.mp ho).1) ?_, ?_, ?_, ?_, rfl, rfl, rfl, rfl⟩
  · intro p0 p1 hp0 hp1 hord0 x hx hr
    exact kchain hext hOH hp hq hordp hkeep hx hr
  · intro o ho hot k hk hnw
    obtain ⟨o', ho', hb, ht, hs⟩ := kchain hext hOH hp hq hordp hkeep ho (block_heap hot)
    refine ⟨o', ho', hb, ht, by unfold Obj.HasSlot at *; omega, ?_⟩
    show rd t.memory (o.cell k) = rd E.s0.memory (o.cell k)
    rw [rd_blk_t hext hbk ho hot hk]
    exact ptRun_rd_keep hrun hD ⟨o, mem_nst.mpr ⟨ho, guestSt_block hot⟩, k, hk, slot_block hot k, rfl⟩ hnw
  · intro o ho hot k hk hpr
    have hbkt : o.ty ∈ bkTys := List.mem_append_right _ hot
    obtain ⟨o', ho', hb, ht, hs⟩ := kchain hext hOH hp hq hordp hkeep ho (bk_heap hbkt)
    refine ⟨o', ho', hb, ht, by unfold Obj.HasSlot at *; omega, ?_⟩
    show rd t.memory (o.cell k) = rd E.s0.memory (o.cell k)
    obtain ⟨o1, ho1, hb1, ht1, hs1⟩ := hext o ho
    have e1 : o1.cell k = o.cell k := by unfold Obj.cell; rw [hb1]
    have h1 := hbk.1 o1 ho1 (by rw [ht1]; exact hbkt) k (by unfold Obj.HasSlot at *; omega) (by rw [ht1]; exact hpr)
    rw [e1] at h1
    refine h1.trans ?_
    exact ptRun_rd_keep hrun hD ⟨o, mem_nst.mpr ⟨ho, guestSt_bk hbkt⟩, k, hk, hpr, rfl⟩
      (not_wset_ty hP ho (recK_ne hot).1 (recK_ne hot).2 hk)
  · intro p0 hp0 hBL0
    obtain ⟨⟨q0, hq0, hcase⟩, -, hmono, -, -, hGu, -⟩ := id hrun
    have hq0eq : q0 = p0 := Option.some.inj (hq0.symm.trans hp0)
    subst q0
    have hp0hp : E.p0.hp = p0.hp := by rcases hcase with h | h <;> rw [h] <;> rfl
    obtain ⟨q0', -, -, hLay0⟩ := pre_layoutB hP
    obtain ⟨ob, hob, hobb, hobt⟩ := hP.boObj
    have hobSz : 88 ≤ ob.size := by have := (hLay0.1 ob hob).2.2.2.1; rw [hobt] at this; exact this
    have hBL_u : BoLogsOK Γe u.memory p.hp E.bo := by
      refine boLogs_step hP.hG hext (hp0hp ▸ And.left hmono) hBL0 ?_ ?_ ?_ ?_ ?_ ?_
      · have hk5 : ob.HasSlot 5 := by unfold Obj.HasSlot; omega
        have hc : E.bo + BitVec.ofNat 64 40 = ob.cell 5 := by unfold Obj.cell; rw [hobb]
        rw [hc]
        exact ptRun_rd_keep hrun hD ⟨ob, mem_nst.mpr ⟨hob, guestSt_block (by rw [hobt]; simp [blockTys])⟩, 5, hk5,
          slot_block (by rw [hobt]; simp [blockTys]) 5, rfl⟩
          (not_wset_boB hP (j := 5) (by omega) (by omega) (by omega) (by omega) (by omega) hob hobb hobt hk5)
      · have hk9 : ob.HasSlot 9 := by unfold Obj.HasSlot; omega
        have hc : E.bo + BitVec.ofNat 64 72 = ob.cell 9 := by unfold Obj.cell; rw [hobb]
        rw [hc]
        exact ptRun_rd_keep hrun hD ⟨ob, mem_nst.mpr ⟨hob, guestSt_block (by rw [hobt]; simp [blockTys])⟩, 9, hk9,
          slot_block (by rw [hobt]; simp [blockTys]) 9, rfl⟩
          (not_wset_boB hP (j := 9) (by omega) (by omega) (by omega) (by omega) (by omega) hob hobb hobt hk9)
      · intro L hL _ hLt k hk
        have hLsz : 24 ≤ L.size := lst_size (gamOK_of_layout hLay0) hL (by rw [hLt]; decide)
        have hLk : L.HasSlot k := by unfold Obj.HasSlot; omega
        exact ptRun_rd_keep hrun hD ⟨L, mem_nst.mpr ⟨hL, by rw [hLt]; decide⟩, k, hLk,
          by rw [hLt]; exact lst_prot tLSTh (by decide) k, rfl⟩
          (not_wset_ty hP hL (by rw [hLt]; decide) (by rw [hLt]; decide) hLk)
      · intro R hR _ hRt
        have hRsz : 24 ≤ R.size := lst_size (gamOK_of_layout hLay0) hR (by rw [hRt]; decide)
        have hRk : R.HasSlot 0 := by unfold Obj.HasSlot; omega
        exact ptRun_rd_keep hrun hD ⟨R, mem_nst.mpr ⟨hR, by rw [hRt]; decide⟩, 0, hRk,
          by rw [hRt]; exact lst_prot tLSTh (by decide) 0, rfl⟩
          (not_wset_ty hP hR (by rw [hRt]; decide) (by rw [hRt]; decide) hRk)
      · intro x hx hxAh _ k hk
        exact ptRun_rd_keep hrun hD ⟨x, mem_nst.mpr ⟨hx, by rw [hxAh]; decide⟩, k, hk,
          by rw [hxAh]; exact lstA_prot (Or.inl rfl) k, rfl⟩
          (not_wset_ty hP hx (by rw [hxAh]; decide) (by rw [hxAh]; decide) hk)
      · intro o ho hot k hk
        exact ptRun_rd_keep hrun hD ⟨o, mem_nst.mpr ⟨ho, by rw [hot]; decide⟩, k, hk,
          by rw [hot]; rfl, rfl⟩
          (not_wset_ty hP ho (by rw [hot]; decide) (by rw [hot]; decide) hk)
    obtain ⟨hhpq, hsurv, -⟩ := hkeep p q hp hq hordp
    obtain ⟨pu, -, -, hLayu, -⟩ := id hGu
    obtain ⟨obe, hobe, hobeb, hobet, hobes⟩ := hext ob hob
    have hBL_t : BoLogsOK Γ' t.memory q.hp E.bo := by
      refine boLogs_step_heap hGu hsurv hhpq hBL_u ?_ ?_ ?_ ?_ ?_ ?_
      · have hc : E.bo + BitVec.ofNat 64 40 = obe.cell 5 := by unfold Obj.cell; rw [hobeb, hobb]
        rw [hc]
        exact hbk.1 obe hobe (by rw [hobet, hobt]; exact bk_blk (by simp [blockTys])) 5
          (by unfold Obj.HasSlot; omega) (by rw [hobet, hobt]; exact slot_block (by simp [blockTys]) 5)
      · have hc : E.bo + BitVec.ofNat 64 72 = obe.cell 9 := by unfold Obj.cell; rw [hobeb, hobb]
        rw [hc]
        exact hbk.1 obe hobe (by rw [hobet, hobt]; exact bk_blk (by simp [blockTys])) 9
          (by unfold Obj.HasSlot; omega) (by rw [hobet, hobt]; exact slot_block (by simp [blockTys]) 9)
      · intro L hL _ hLt k hk
        have hLsz : 24 ≤ L.size := lst_size (gamOK_of_layout hLayu) hL (by rw [hLt]; decide)
        exact hbk.2.2 L hL (Or.inl hLt) k (by unfold Obj.HasSlot; omega) (by rw [hLt]; exact lst_prot tLSTh (by decide) k)
      · intro R hR _ hRt
        have hRsz : 24 ≤ R.size := lst_size (gamOK_of_layout hLayu) hR (by rw [hRt]; decide)
        exact hbk.2.2 R hR (Or.inl hRt) 0 (by unfold Obj.HasSlot; omega) (by rw [hRt]; exact lst_prot tLSTh (by decide) 0)
      · intro x hx hxAh _ k hk
        exact hbk.2.2 x hx (Or.inr hxAh) k hk (by rw [hxAh]; exact lstA_prot (Or.inl rfl) k)
      · intro o ho hot k hk
        exact hbk.1 o ho (by rw [hot]; decide) k hk (by rw [hot]; rfl)
    exact boLogs_keepG hBL_t

end link

end InitECandidate.Solver.MemSafe.Ptx
