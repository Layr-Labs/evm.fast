import InitECandidate.Solver.MemSafe.Ptx.PtT17

/-!
# F3g: loop 1's body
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

theorem lstA_not_block {t : Nat} (h : IsLstA t) : t ∉ bkTys := by
  unfold bkTys blockTys recKTys
  rcases h with rfl | rfl | rfl | rfl <;> decide

theorem push_fin : ptAllNames.contains (nm "lst_push") = true := by decide_cbv

theorem lstPushSpec : SumSpecA σ guestCtx guestC (HR σ) (nm "lst_push") HtabEntries.lpSigA HtabEntries.LpPre
    HtabEntries.LpPW HtabEntries.LpPost :=
  HtabEntries.sumSpec_lst_push (Rec.foldOK_guestR (σ := σ)) Hooks.drvCfg_guestHooksR.mono Hooks.lstHooks_guestR

theorem pag_res {B : State σ → Prop} {En : Env} (hB : BLoc B) {u : State σ} (h : PAg B En u) {n : MlS} (hn : En n = none)
    (old : Option (ValueHOL 64)) : PAg B En { u with locals := u.locals.resVarEq (n, old) } :=
  ⟨hB _ _ _ h.1, lke_res h.2 hn old⟩

theorem resIns_PAg {B : State σ → Prop} {En : Env} (hB : BLoc B) {n : MlS} (hn : En n = none) :
    ResIns n (fun (r : Option (PanSemResultExact 64)) (t : State σ) => r = none ∧ PAg B En t) :=
  fun r t old h => ⟨h.1, pag_res hB h.2 hn old⟩

section body
variable {A : TlA σ} {ref : BitVec 64 → BitVec 64} {Z : BitVec 64 → Prop} {O : List Obj} {u : State σ} {Γ : Gam} {p : Ptrs}

/-- Kept block cells transported to the current typing. -/
theorem bc_ext (h : TlS A ref Z O u Γ p) {Γ0 : Gam} (hext : Ext Γ0 Γ)
    (hB : ∀ a, Z a → ∃ o ∈ Γ0, o.ty ∈ bkTys ∧ ∃ k, o.HasSlot k ∧ a = o.cell k) :
    ∀ a, Z a → ∃ o ∈ Γ, o.ty ∈ bkTys ∧ ∃ k, o.HasSlot k ∧ a = o.cell k := by
  intro a ha
  obtain ⟨o, ho, hot, k, hk, rfl⟩ := hB a ha
  obtain ⟨o1, ho1, hb, ht, hs⟩ := hext o ho
  refine ⟨o1, ho1, by rw [ht]; exact hot, k, ?_, by unfold Obj.cell; rw [hb]⟩
  unfold Obj.HasSlot at hk ⊢; omega

/-- A cell of an object that is no block object is not a kept block cell. -/
theorem z_ne_cell (h : TlS A ref Z O u Γ p) (hB : ∀ a, Z a → ∃ o ∈ Γ, o.ty ∈ bkTys ∧ ∃ k, o.HasSlot k ∧ a = o.cell k)
    {x : Obj} (hx : x ∈ Γ) (hxt : x.ty ∉ bkTys) {k : Nat} (hk : x.HasSlot k) : ¬ Z (x.cell k) := by
  intro hz
  obtain ⟨o, ho, hot, k', hk', he⟩ := hB _ hz
  obtain ⟨rfl, -⟩ := cell_inj (tl_ord h) (tl_layout h) hx ho hk hk' he
  exact hxt hot

end body

/-! ## `BoLogsOK` transport lemmas for the tail -/

/-- The implication carried through the second half of the tail (`ptS155` to `return`). -/
def BoLogsImp (K : TlCtx σ) (Γ : Gam) (u : State σ) (p : Ptrs) : Prop :=
  BoLogsOK K.E.Γ0 K.E.s0.memory K.q0.hp K.E.bo → BoLogsOK Γ u.memory p.hp K.E.bo

/-- `TL` paired with `BoLogsImp`. -/
def TLB (K : TlCtx σ) (ref : BitVec 64 → BitVec 64) (Z : BitVec 64 → Prop) (O : List Obj) (u : State σ) : Prop :=
  ∃ Γ p, TlS K.A ref Z O u Γ p ∧ BoLogsImp K Γ u p

theorem bloc_tlB (K : TlCtx σ) (ref : BitVec 64 → BitVec 64) (Z : BitVec 64 → Prop) {O : List Obj} :
    BLoc (TLB K ref Z O) := fun s l c ⟨Γ, p, hr, hbl⟩ =>
  ⟨Γ, p, tl_loc hr l c, hbl⟩

theorem tlb_restrict {K : TlCtx σ} {ref : BitVec 64 → BitVec 64} {Z Z' : BitVec 64 → Prop} {O : List Obj}
    {u : State σ} (h : TLB K ref Z O u) (hs : ∀ a, Z' a → Z a) : TLB K ref Z' O u := by
  obtain ⟨Γ, p, hr, hbl⟩ := h
  obtain ⟨h1, h2, h3, h4, h5, h6, h7, h8, h9, h10, h11, h12, h13, h14⟩ := hr
  exact ⟨Γ, p, ⟨h1, h2, h3, h4, h5, h6, h7, h8, h9, fun a ha => h10 a (hs a ha), fun a ha => h11 a (hs a ha),
    h12, h13, h14⟩, hbl⟩

theorem tlb_ref_congr {K : TlCtx σ} {ref ref' : BitVec 64 → BitVec 64} {Z : BitVec 64 → Prop} {O : List Obj}
    {u : State σ} (h : TLB K ref Z O u) (hr : ∀ a, Z a → ref' a = ref a) : TLB K ref' Z O u := by
  obtain ⟨Γ, p, h1, hbl⟩ := h
  obtain ⟨a1, a2, a3, a4, a5, a6, a7, a8, a9, a10, a11, a12, a13, a14⟩ := h1
  exact ⟨Γ, p, ⟨a1, a2, a3, a4, a5, a6, a7, a8, a9, a10, fun a ha => (a11 a ha).trans (hr a ha).symm,
    a12, a13, a14⟩, hbl⟩

/-- `RecOK` survives typing extension, `hp` growth, and unchanged `tLOG` cells. -/
theorem recOK_keep {Γ Γ' : Gam} {m m' : Mem} {h0 h0' : Nat} {x : BitVec 64}
    (hext : Ext Γ Γ') (hh : h0 ≤ h0')
    (hLog : ∀ o ∈ Γ, o.ty = tLOG → ∀ k, o.HasSlot k → rd m' (o.cell k) = rd m (o.cell k))
    (h : RecOK Γ m h0 x) : RecOK Γ' m' h0' x := by
  obtain ⟨⟨h1, h2, o, ho, hb, ht, hsz⟩, h3, h4⟩ := h
  obtain ⟨o', ho', hb', ht', hsz'⟩ := hext o ho
  have hk2 : rd m' (x + BitVec.ofNat 64 16) = rd m (x + BitVec.ofNat 64 16) := by
    have := hLog o ho ht 2 (by unfold Obj.HasSlot; omega)
    unfold Obj.cell at this; rwa [hb] at this
  have hk4 : rd m' (x + BitVec.ofNat 64 32) = rd m (x + BitVec.ofNat 64 32) := by
    have := hLog o ho ht 4 (by unfold Obj.HasSlot; omega)
    unfold Obj.cell at this; rwa [hb] at this
  exact ⟨⟨h1, le_trans h2 hh, o', ho', hb'.trans hb, ht'.trans ht, le_trans hsz hsz'⟩,
    by rw [hk2]; exact h3, by rw [hk4]; exact h4⟩

/-- `BoLogsOK` survives any step that extends `Γ`, grows `hp`, and preserves `bo[40]`, `bo[72]`, `L40[0,1]`,
`L72[0]`, `arr40`, and all `tLOG` cells. -/
theorem boLogs_step {Γ Γ' : Gam} {s t : State σ} {hp hp' : Nat} {bo : BitVec 64}
    (hG : G guestC (HR σ) Γ s) (hext : Ext Γ Γ') (hh : hp ≤ hp') (hBL : BoLogsOK Γ s.memory hp bo)
    (h40 : rd t.memory (bo + BitVec.ofNat 64 40) = rd s.memory (bo + BitVec.ofNat 64 40))
    (h72 : rd t.memory (bo + BitVec.ofNat 64 72) = rd s.memory (bo + BitVec.ofNat 64 72))
    (hL40 : ∀ L ∈ Γ, L.base = rd s.memory (bo + BitVec.ofNat 64 40) → L.ty = tLSTh →
      ∀ k, k < 2 → rd t.memory (L.cell k) = rd s.memory (L.cell k))
    (hL72 : ∀ R ∈ Γ, R.base = rd s.memory (bo + BitVec.ofNat 64 72) → R.ty = tLSTh →
      rd t.memory (R.cell 0) = rd s.memory (R.cell 0))
    (hArr : ∀ x ∈ Γ, x.ty = tLSTAh → x.base = rd s.memory (rd s.memory (bo + BitVec.ofNat 64 40)) →
      ∀ k, x.HasSlot k → rd t.memory (x.cell k) = rd s.memory (x.cell k))
    (hLog : ∀ o ∈ Γ, o.ty = tLOG → ∀ k, o.HasSlot k → rd t.memory (o.cell k) = rd s.memory (o.cell k)) :
    BoLogsOK Γ' t.memory hp' bo := by
  obtain ⟨⟨ob, hob, hobb, hobt⟩, ⟨lg, hlg, hlgb, hlgt⟩, ⟨rl, hrl, hrlb, hrlt⟩, hrb, hne1, hne2⟩ := hBL
  obtain ⟨ob', hob', hobb', hobt', -⟩ := hext ob hob
  obtain ⟨lg', hlg', hlgb', hlgt', -⟩ := hext lg hlg
  obtain ⟨rl', hrl', hrlb', hrlt', -⟩ := hext rl hrl
  have hL0 : rd t.memory (rd s.memory (bo + BitVec.ofNat 64 40)) =
      rd s.memory (rd s.memory (bo + BitVec.ofNat 64 40)) := by
    have := hL40 lg hlg hlgb hlgt 0 (by omega)
    unfold Obj.cell at this; simpa [hlgb] using this
  have hL1 : rd t.memory (rd s.memory (bo + BitVec.ofNat 64 40) + 8) =
      rd s.memory (rd s.memory (bo + BitVec.ofNat 64 40) + 8) := by
    have := hL40 lg hlg hlgb hlgt 1 (by omega)
    unfold Obj.cell at this; simpa [hlgb] using this
  have hR0 : rd t.memory (rd s.memory (bo + BitVec.ofNat 64 72)) =
      rd s.memory (rd s.memory (bo + BitVec.ofNat 64 72)) := by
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
  obtain ⟨-, -, -, hNC, -, x, hx, hxb, hxt, hxs⟩ := lstHooks_guestR.get Γ s lg hlt (hwf.2 lg hlg)
  have hxAh : x.ty = tLSTAh := by
    rcases hxt with h | ⟨hs, -⟩
    · rw [h, hlgt]; rfl
    · rw [hlgt] at hs; exact absurd hs (by decide)
  have hlP : lP s.memory lg = rd s.memory (rd s.memory (bo + BitVec.ofNat 64 40)) := by
    unfold lP Obj.cell; rw [hlgb]; simp
  have hlN : lN s.memory lg = rd s.memory (rd s.memory (bo + BitVec.ofNat 64 40) + 8) := by
    unfold lN Obj.cell; rw [hlgb]; rfl
  rw [hlP] at hxb
  rw [hlN] at hNC
  have hE8 : lstE lg.ty = 8 := by rw [hlgt]; decide
  rw [hE8] at hxs
  have hslot : x.HasSlot i := by unfold Obj.HasSlot; omega
  have hxe : x.cell i = rd s.memory (rd s.memory (bo + BitVec.ofNat 64 40)) + BitVec.ofNat 64 (8 * i) := by
    unfold Obj.cell; rw [hxb]
  have hel := hArr x hx hxAh hxb i hslot
  rw [hxe] at hel
  rw [hel]
  exact recOK_keep hext hh hLog (hrb i hi)

/-- Single-word store into a cell `y.cell j` of an object `y ∈ Γ` distinct from `bo`, `lg`, `rl`, `arr40`,
and not a `tLOG` preserves `BoLogsOK`. -/
theorem boLogs_upd_obj {Γ : Gam} {s : State σ} {p : Ptrs} {bo : BitVec 64}
    (hG : G guestC (HR σ) Γ s) (hp : ptrsOf s = some p) (hBL : BoLogsOK Γ s.memory p.hp bo)
    {y : Obj} (hy : y ∈ Γ) {j : Nat} (hj : y.HasSlot j)
    (hneBo : y.base ≠ bo) (hneLg : y.base ≠ rd s.memory (bo + BitVec.ofNat 64 40))
    (hneRl : y.base ≠ rd s.memory (bo + BitVec.ofNat 64 72))
    (hneArr : y.base ≠ rd s.memory (rd s.memory (bo + BitVec.ofNat 64 40)))
    (hneLog : y.ty ≠ tLOG) (v : BitVec 64) :
    BoLogsOK Γ (Frames.upd s.memory (y.cell j) v) p.hp bo := by
  obtain ⟨q, hq, hord, hLay, -⟩ := id hG
  obtain rfl : q = p := Option.some.inj (hq.symm.trans hp)
  have ne_cell : ∀ o ∈ Γ, o.base ≠ y.base → ∀ k, o.HasSlot k → o.cell k ≠ y.cell j := fun o ho hne k hk h => by
    obtain ⟨rfl, -⟩ := cell_inj hord hLay ho hy hk hj h
    exact hne rfl
  obtain ⟨⟨ob, hob, hobb, hobt⟩, -⟩ := id hBL
  have hobSz : 88 ≤ ob.size := by
    have := (hLay.1 ob hob).2.2.2.1; rw [hobt] at this; exact this
  refine boLogs_step (t := { s with memory := Frames.upd s.memory (y.cell j) v }) hG
    (fun o ho => ⟨o, ho, rfl, rfl, le_refl _⟩) le_rfl hBL ?_ ?_ ?_ ?_ ?_ ?_
  · show rd (Frames.upd s.memory (y.cell j) v) (bo + BitVec.ofNat 64 40) = _
    have hc : ob.cell 5 = bo + BitVec.ofNat 64 40 := by unfold Obj.cell; rw [hobb]
    rw [← hc, rd_upd_ne _ _ (ne_cell ob hob (by rw [hobb]; exact hneBo.symm) 5 (by unfold Obj.HasSlot; omega))]
  · show rd (Frames.upd s.memory (y.cell j) v) (bo + BitVec.ofNat 64 72) = _
    have hc : ob.cell 9 = bo + BitVec.ofNat 64 72 := by unfold Obj.cell; rw [hobb]
    rw [← hc, rd_upd_ne _ _ (ne_cell ob hob (by rw [hobb]; exact hneBo.symm) 9 (by unfold Obj.HasSlot; omega))]
  · intro L hL hLb hLt k hk
    have hLsz : 24 ≤ L.size := lst_size (gamOK_of_layout hLay) hL (by rw [hLt]; decide)
    exact rd_upd_ne _ _ (ne_cell L hL (by rw [hLb]; exact hneLg.symm) k (by unfold Obj.HasSlot; omega))
  · intro R hR hRb hRt
    have hRsz : 24 ≤ R.size := lst_size (gamOK_of_layout hLay) hR (by rw [hRt]; decide)
    exact rd_upd_ne _ _ (ne_cell R hR (by rw [hRb]; exact hneRl.symm) 0 (by unfold Obj.HasSlot; omega))
  · intro x hx hxAh hxb k hk
    exact rd_upd_ne _ _ (ne_cell x hx (by rw [hxb]; exact hneArr.symm) k hk)
  · intro o ho hot k hk
    exact rd_upd_ne _ _ (ne_cell o ho (fun he => hneLog (by
      have := base_eq (gamOK_of_layout hLay) ho hy he.symm; subst this; exact hot)) k hk)

/-- Any `SumCore` whose `PWx` avoids `tBO`, `tLSTh`, `tLSTAh`, `tLOG` preserves `BoLogsOK`. -/
theorem boLogs_of_sumCore {sg : Sig} {PWx : BitVec 64 → Prop} {Γ Γ' : Gam} {s t : State σ}
    {vs : List (ValueHOL 64)} {r : PanSemResultExact 64} {p p' : Ptrs} {bo : BitVec 64}
    (hG : G guestC (HR σ) Γ s) (hc : SumCore guestC (HR σ) sg PWx Γ s vs r t Γ' p p')
    (hac : ∀ a, ArgCells sg.params vs a → ¬ ProtCell guestC Γ a)
    (hBL : BoLogsOK Γ s.memory p.hp bo)
    (hpw : ∀ a, ProtCell guestC Γ a → PWx a →
      ¬ (∃ o ∈ Γ, (o.ty = tBO ∨ o.ty = tLSTh ∨ o.ty = tLSTAh ∨ o.ty = tLOG) ∧ InO o a)) :
    BoLogsOK Γ' t.memory p'.hp bo := by
  obtain ⟨q, hq, hord, hLay, -⟩ := id hG
  obtain rfl : q = p := Option.some.inj (hq.symm.trans hc.1)
  have keep : ∀ o ∈ Γ, (o.ty = tBO ∨ o.ty = tLSTh ∨ o.ty = tLSTAh ∨ o.ty = tLOG) →
      ∀ k, o.HasSlot k → rd t.memory (o.cell k) = rd s.memory (o.cell k) := by
    intro o ho hty k hk
    have hpr : (guestC.ty o.ty).slot k = .prot := by
      rcases hty with h | h | h | h
      · rw [h]; exact slot_block (by simp [blockTys]) k
      · rw [h]; exact lst_prot tLSTh (by decide) k
      · rw [h]; exact lstA_prot (Or.inl rfl) k
      · rw [h]; rfl
    have hpc : ProtCell guestC Γ (o.cell k) := ⟨o, ho, k, hk, hpr, rfl⟩
    have hm := sumCore_protW (PW := fun a => ¬ ∃ o ∈ Γ, (o.ty = tBO ∨ o.ty = tLSTh ∨ o.ty = tLSTAh ∨ o.ty = tLOG) ∧ InO o a)
      hc hG hac hpw _ hpc (fun hn => hn ⟨o, ho, hty, inO_cell hord hLay ho (k := 8 * k) (by unfold Obj.HasSlot at hk; omega)⟩)
    unfold rd; rw [hm]
  obtain ⟨⟨ob, hob, hobb, hobt⟩, -⟩ := id hBL
  have hobSz : 88 ≤ ob.size := by
    have := (hLay.1 ob hob).2.2.2.1; rw [hobt] at this; exact this
  refine boLogs_step hG hc.2.2.2.1 hc.2.2.1.1 hBL ?_ ?_ ?_ ?_ ?_ ?_
  · have := keep ob hob (Or.inl hobt) 5 (by unfold Obj.HasSlot; omega)
    unfold Obj.cell at this; rwa [hobb] at this
  · have := keep ob hob (Or.inl hobt) 9 (by unfold Obj.HasSlot; omega)
    unfold Obj.cell at this; rwa [hobb] at this
  · intro L hL _ hLt k hk
    have hLsz : 24 ≤ L.size := lst_size (gamOK_of_layout hLay) hL (by rw [hLt]; decide)
    exact keep L hL (Or.inr (Or.inl hLt)) k (by unfold Obj.HasSlot; omega)
  · intro R hR _ hRt
    have hRsz : 24 ≤ R.size := lst_size (gamOK_of_layout hLay) hR (by rw [hRt]; decide)
    exact keep R hR (Or.inr (Or.inl hRt)) 0 (by unfold Obj.HasSlot; omega)
  · intro x hx hxAh _ k hk
    exact keep x hx (Or.inr (Or.inr (Or.inl hxAh))) k hk
  · intro o ho hot k hk
    exact keep o ho (Or.inr (Or.inr (Or.inr hot))) k hk

end InitECandidate.Solver.MemSafe.Ptx
