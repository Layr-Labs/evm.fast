import InitECandidate.Solver.MemSafe.Ptx.PtT18

/-!
# F3g: loop 1's body `var slot = lst_push(bo.LOGS, 8); st slot, lp[i]; i = i + 1`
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

theorem ev_load_word {s : State σ} {a : ExpHOL 64} {v : ValueHOL 64} (h : ev s (.load .one a) = some v) :
    ∃ x, v = .val (.word x) := by
  obtain ⟨w', hw', -, -⟩ := ev_load_one h
  exact ⟨_, HtabEntries.ev_ld hw' h⟩

section push
variable {K : TlCtx σ} {ref : BitVec 64 → BitVec 64} {Z : BitVec 64 → Prop} {O : List Obj}

/-- **The core of `lst_push(L, 8)` on a heap list of the entry typing** from a state with kept block/log-array cells only. -/
theorem push_core {LLv : BitVec 64} (hLL : ∃ o ∈ K.E.Γ0, o.base = LLv ∧ o.ty = tLSTh)
    (hBC : ∀ a, Z a → ∃ o ∈ K.E.Γ0, (o.ty ∈ bkTys ∨ o.ty = Hooks.tLSTAf) ∧ ∃ k, o.HasSlot k ∧ a = o.cell k)
    {s st : State σ} {Γ : Gam} {p : Ptrs} (hr : TlS K.A ref Z O s Γ p) {callee : Locs} {v : ValueHOL 64}
    (hR : SumRelX guestC (HR σ) HtabEntries.lpSigA HtabEntries.LpPre
      (fun vs s Γ a => ProtCell guestC Γ a ∧ HtabEntries.LpPW vs s Γ a) HtabEntries.LpPost
      [.val (.word LLv), .val (.word (BitVec.ofNat 64 8))] (callEntryStateHOLFinite s callee) (.returned v) st)
    (hgl : ∀ g, cW.contains g = false → st.globals.lookup g = s.globals.lookup g) :
    ∃ (Γ' : Gam) (p' : Ptrs) (L : Obj) (w : BitVec 64) (x : Obj) (k : Nat),
      L ∈ Γ ∧ L.base = LLv ∧ L.ty = tLSTh ∧
      SumCore guestC (HR σ) HtabEntries.lpSigA
        (fun a => ProtCell guestC Γ a ∧ HtabEntries.LpPW [.val (.word LLv), .val (.word (BitVec.ofNat 64 8))]
          (callEntryStateHOLFinite s callee) Γ a)
        Γ (callEntryStateHOLFinite s callee) [.val (.word LLv), .val (.word (BitVec.ofNat 64 8))] (.returned v) st Γ' p p' ∧
      HtabEntries.LpR L (lN s.memory L) v st Γ' ∧
      HtabEntries.LpVx Γ (callEntryStateHOLFinite s callee) st.memory p Γ' L ∧
      TlS K.A ref Z O { st with locals := s.locals } Γ' p' ∧
      v = .val (.word w) ∧ x ∈ Γ' ∧ x.ty = tLSTAh ∧ x.HasSlot k ∧ w = x.cell k ∧ k = (lN s.memory L).toNat := by
  obtain ⟨L0, hL0, hL0b, hL0t⟩ := hLL
  obtain ⟨L, hL, hLb, hLt, -⟩ := hr.ext L0 hL0
  have hLty : L.ty = tLSTh := hLt.trans hL0t
  have hLb' : L.base = LLv := hLb.trans hL0b
  have hLlst : L.ty ∈ lstTys := by rw [hLty]; exact lstTLSTh_ok
  have hpre : HtabEntries.LpPre [.val (.word LLv), .val (.word (BitVec.ofNat 64 8))]
      (callEntryStateHOLFinite s callee) Γ :=
    ⟨L, hL, hLlst, by rw [hLb', hLty, lstE_tLSTh]⟩
  obtain ⟨Γ', p', hc, hrun, hq⟩ := tl_call_core2 (Pre := HtabEntries.LpPre) (PWx := HtabEntries.LpPW) hR hgl
    (by simp [HtabEntries.lpSigA]) (by simp [JrOut, HtabEntries.lpSigA])
    (fun a ha hw => by
      obtain ⟨L', hL', hLt', -, hlc⟩ := hw
      obtain ⟨o0, ho0, hot0, k0, hk0, rfl⟩ := hBC a ha
      obtain ⟨o1, ho1, hb1, ht1, hs1⟩ := hr.ext o0 ho0
      have hLay := tl_layout hr
      have hord := tl_ord hr
      have hk1 : o1.HasSlot k0 := by unfold Obj.HasSlot at hk0 ⊢; omega
      have hc1 : o1.cell k0 = o0.cell k0 := by unfold Obj.cell; rw [hb1]
      have key : ∀ j, j < 3 → o1.cell k0 = L'.cell j → False := fun j hj he => by
        obtain ⟨rfl, -⟩ := cell_inj hord hLay ho1 hL' hk1 (HtabEntries.lst_slot hLay hL' hLt' hj) he
        rcases hot0 with hot0 | hot0
        · exact lst_not_bk hLt' (ht1 ▸ hot0)
        · have hne : o1.ty ≠ Hooks.tLSTAf := by
            simp only [Hooks.lstTys, List.mem_cons, List.not_mem_nil, or_false] at hLt'
            rcases hLt' with h | h | h | h | h <;> rw [h] <;> decide
          exact hne (ht1.trans hot0)
      rw [← hc1] at hlc
      rcases hlc with he | he | he
      · exact key 0 (by omega) he
      · exact key 1 (by omega) he
      · exact key 2 (by omega) he) hr
    (argsOK_anys (by simp [HtabEntries.lpSigA]) rfl) (argCells_any _ (by simp [HtabEntries.lpSigA])) hpre
  obtain ⟨L1, hL1, hL1t, hL1b, hLpR, hLpV⟩ := hq v rfl
  have hL1eq : L1 = L := by
    simp only [List.getElem?_cons_zero, Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hL1b
    exact base_eq (gamOK_of_layout (tl_layout hr)) hL hL1 (hL1b.symm.trans hLb'.symm)
  subst L1
  obtain ⟨L2, hL2, hL2b, hL2t, hv, hN2, x, hx, hxb, hxt, hxs⟩ := hLpR
  have hxAh : x.ty = tLSTAh := by
    rcases hxt with h | ⟨hs, -⟩
    · rw [h, hL2t, hLty]; rfl
    · rw [hL2t, hLty] at hs; exact absurd hs (by decide)
  have hE8 : lstE L.ty = 8 := by rw [hLty]; exact lstE_tLSTh
  have hG' := hc.2.2.2.2.2.1
  obtain ⟨q', -, hord', hLay', -⟩ := hG'
  have hhi := (Struct.obj_bounds hord' hLay' hx).2.1
  obtain ⟨h1, h2, h3⟩ := Bal.lst_elem (x := x) (E := 8) (by decide) (by decide) (by decide)
    (by rw [hE8] at hxs; exact hxs) hhi (I := lN s.memory L) (cap := (lN s.memory L).toNat + 1) (by omega)
  have hk0 : x.HasSlot (lN s.memory L).toNat := by simpa using h1
  have hw0 : lP st.memory L2 + lN s.memory L * BitVec.ofNat 64 (lstE L.ty) = x.cell (lN s.memory L).toNat := by
    rw [hE8, ← hxb]; simpa using h3
  exact ⟨Γ', p', L, x.cell (lN s.memory L).toNat, x, (lN s.memory L).toNat, hL, hLb', hLty, hc,
    ⟨L2, hL2, hL2b, hL2t, hv, hN2, x, hx, hxb, hxt, hxs⟩, hLpV p hc.1, hrun,
    by rw [hv]; exact congrArg (fun z => ValueHOL.val (.word z)) hw0, hx, hxAh, hk0, rfl, rfl⟩

/-- Pushing a `RecOK` record `xx` onto `bo[40]` via `lst_push(bo[40], 8); st slot, xx` preserves `BoLogsOK`. -/
theorem boLogs_push40 {s st : State σ} {Γ Γ' : Gam} {p p' : Ptrs} {bo LLv xx : BitVec 64} {L x : Obj}
    (hG : G guestC (HR σ) Γ s) (hp : ptrsOf s = some p) (hBL : BoLogsOK Γ s.memory p.hp bo)
    (hLLv : LLv = rd s.memory (bo + BitVec.ofNat 64 40))
    (hL : L ∈ Γ) (hLb : L.base = LLv) (hLt : L.ty = tLSTh)
    {callee : Locs} {v : ValueHOL 64}
    (hc : SumCore guestC (HR σ) HtabEntries.lpSigA
      (fun a => ProtCell guestC Γ a ∧ HtabEntries.LpPW [.val (.word LLv), .val (.word (BitVec.ofNat 64 8))]
        (callEntryStateHOLFinite s callee) Γ a)
      Γ (callEntryStateHOLFinite s callee) [.val (.word LLv), .val (.word (BitVec.ofNat 64 8))] (.returned v) st Γ' p p')
    (hLpR : HtabEntries.LpR L (lN s.memory L) v st Γ')
    (hLpV : HtabEntries.LpVx Γ (callEntryStateHOLFinite s callee) st.memory p Γ' L)
    (hx : x ∈ Γ') (hxAh : x.ty = tLSTAh) (hk : x.HasSlot (lN s.memory L).toNat)
    (hv : v = .val (.word (x.cell (lN s.memory L).toNat)))
    (hRec : RecOK Γ' st.memory p'.hp xx) :
    BoLogsOK Γ' (Frames.upd st.memory (x.cell (lN s.memory L).toNat) xx) p'.hp bo := by
  obtain ⟨q, hq, hord, hLay, -⟩ := id hG
  obtain rfl : q = p := Option.some.inj (hq.symm.trans hp)
  have hG' := hc.2.2.2.2.2.1
  obtain ⟨q', hq', hord', hLay', -⟩ := id hG'
  obtain rfl : q' = p' := Option.some.inj (hq'.symm.trans hc.2.1)
  have hGe : G guestC (HR σ) Γ (callEntryStateHOLFinite s callee) :=
    (G_locFree Hooks.guestHooksR_lawful s _ _).mpr hG
  have hac : ∀ a, ArgCells HtabEntries.lpSigA.params [.val (.word LLv), .val (.word (BitVec.ofNat 64 8))] a →
      ¬ ProtCell guestC Γ a := argCells_any _ (by decide)
  -- Every object in Γ other than L has all its prot cells preserved by `lst_push(L, 8)`.
  have hkeep : ∀ o ∈ Γ, o.base ≠ LLv → ∀ j, o.HasSlot j → (guestC.ty o.ty).slot j = .prot →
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
          have hloL : InO L (L.cell m) := inO_cell hord hLay hL (k := 8 * m) (by unfold Obj.HasSlot at hcm; omega)
          have hneObj : o ≠ L := fun h => hne (h ▸ hLb)
          rcases layout_disj hLay ho hL hneObj with hd | hd <;> (unfold InO at hin hloL; rw [ha] at hin; omega)
        rcases hlc with ha | ha | ha
        · exact key 0 (by omega) ha
        · exact key 1 (by omega) ha
        · exact key 2 (by omega) ha)
      _ hpc (fun hn => hn (inO_cell hord hLay ho (k := 8 * j) (by unfold Obj.HasSlot at hj; omega)))
    unfold rd; rw [hm]; rfl
  obtain ⟨⟨ob, hob, hobb, hobt⟩, ⟨lg, hlg, hlgb, hlgt⟩, ⟨rl, hrl, hrlb, hrlt⟩, hrb, hne1, hne2⟩ := hBL
  have hLlg : L = lg := base_eq (gamOK_of_layout hLay) hlg hL (hLb.trans (hLLv.trans hlgb.symm))
  subst lg
  have hboNe : ob.base ≠ LLv := fun he => by
    have := base_eq (gamOK_of_layout hLay) hL hob (he.trans hLb.symm)
    subst this; rw [hobt] at hLt; exact absurd hLt (by decide)
  have hrlNe : rl.base ≠ LLv := fun he => hne1 (hLLv.symm.trans (he.symm.trans hrlb))
  have hobSz : 88 ≤ ob.size := by have := (hLay.1 ob hob).2.2.2.1; rw [hobt] at this; exact this
  have hrlSz : 24 ≤ rl.size := lst_size (gamOK_of_layout hLay) hrl (by rw [hrlt]; decide)
  have h40s : rd st.memory (bo + BitVec.ofNat 64 40) = LLv := by
    have hc5 : ob.cell 5 = bo + BitVec.ofNat 64 40 := by unfold Obj.cell; rw [hobb]
    rw [← hc5, hkeep ob hob hboNe 5 (by unfold Obj.HasSlot; omega) (by rw [hobt]; exact slot_block (by simp [blockTys]) 5),
      hc5, ← hLLv]
  have h72s : rd st.memory (bo + BitVec.ofNat 64 72) = rd s.memory (bo + BitVec.ofNat 64 72) := by
    have hc9 : ob.cell 9 = bo + BitVec.ofNat 64 72 := by unfold Obj.cell; rw [hobb]
    rw [← hc9, hkeep ob hob hboNe 9 (by unfold Obj.HasSlot; omega) (by rw [hobt]; exact slot_block (by simp [blockTys]) 9),
      hc9]
  have hrl0s : rd st.memory (rd s.memory (bo + BitVec.ofNat 64 72)) = rd s.memory (rd s.memory (bo + BitVec.ofNat 64 72)) := by
    have hc0 : rl.cell 0 = rd s.memory (bo + BitVec.ofNat 64 72) := by unfold Obj.cell; rw [hrlb]; simp
    rw [← hc0, hkeep rl hrl hrlNe 0 (by unfold Obj.HasSlot; omega) (by rw [hrlt]; exact lst_prot tLSTh (by decide) 0), hc0]
  -- Non-aliasing between x.cell N0 and any non-tLSTAh object of Γ' (bo, L, rl, tLOG)
  have hne_x : ∀ o ∈ Γ', o.ty ≠ tLSTAh → ∀ j, o.HasSlot j → o.cell j ≠ x.cell (lN s.memory L).toNat := by
    intro o ho hne j hj he
    obtain ⟨rfl, -⟩ := cell_inj hord' hLay' ho hx hj hk he
    exact hne hxAh
  obtain ⟨ob', hob', hobb', hobt', hobSz'⟩ := hc.2.2.2.1 ob hob
  obtain ⟨lg', hlg', hlgb', hlgt', hlgSz'⟩ := hc.2.2.2.1 L hL
  obtain ⟨rl', hrl', hrlb', hrlt', hrlSz'⟩ := hc.2.2.2.1 rl hrl
  have h40u : rd (Frames.upd st.memory (x.cell (lN s.memory L).toNat) xx) (bo + BitVec.ofNat 64 40) = LLv := by
    have hc5 : ob'.cell 5 = bo + BitVec.ofNat 64 40 := by unfold Obj.cell; rw [hobb', hobb]
    rw [← hc5, rd_upd_ne _ _ (hne_x ob' hob' (by rw [hobt', hobt]; decide) 5 (by unfold Obj.HasSlot; omega)), hc5, h40s]
  have h72u : rd (Frames.upd st.memory (x.cell (lN s.memory L).toNat) xx) (bo + BitVec.ofNat 64 72) =
      rd s.memory (bo + BitVec.ofNat 64 72) := by
    have hc9 : ob'.cell 9 = bo + BitVec.ofNat 64 72 := by unfold Obj.cell; rw [hobb', hobb]
    rw [← hc9, rd_upd_ne _ _ (hne_x ob' hob' (by rw [hobt', hobt]; decide) 9 (by unfold Obj.HasSlot; omega)), hc9, h72s]
  have hrl0u : rd (Frames.upd st.memory (x.cell (lN s.memory L).toNat) xx) (rd s.memory (bo + BitVec.ofNat 64 72)) =
      rd s.memory (rd s.memory (bo + BitVec.ofNat 64 72)) := by
    have hc0 : rl'.cell 0 = rd s.memory (bo + BitVec.ofNat 64 72) := by unfold Obj.cell; rw [hrlb', hrlb]; simp
    rw [← hc0, rd_upd_ne _ _ (hne_x rl' hrl' (by rw [hrlt', hrlt]; decide) 0 (by unfold Obj.HasSlot; omega)), hc0, hrl0s]
  have hLsz' : 24 ≤ lg'.size := lst_size (gamOK_of_layout hLay') hlg' (by rw [hlgt', hLt]; decide)
  have hlg0u : rd (Frames.upd st.memory (x.cell (lN s.memory L).toNat) xx) LLv = rd st.memory LLv := by
    have hc0 : lg'.cell 0 = LLv := by unfold Obj.cell; rw [hlgb', hLb]; simp
    rw [← hc0, rd_upd_ne _ _ (hne_x lg' hlg' (by rw [hlgt', hLt]; decide) 0 (by unfold Obj.HasSlot; omega)), hc0]
  have hlg1u : rd (Frames.upd st.memory (x.cell (lN s.memory L).toNat) xx) (LLv + 8) = rd st.memory (LLv + 8) := by
    have hc1 : lg'.cell 1 = LLv + 8 := by unfold Obj.cell; rw [hlgb', hLb]; rfl
    rw [← hc1, rd_upd_ne _ _ (hne_x lg' hlg' (by rw [hlgt', hLt]; decide) 1 (by unfold Obj.HasSlot; omega)), hc1]
  -- Unpack LpR and LpVx
  obtain ⟨L2, hL2, hL2b, hL2t, hv2, hN2, x2, hx2, hx2b, hx2t, hx2s⟩ := hLpR
  have hL2eq : L2 = lg' := base_eq (gamOK_of_layout hLay') hlg' hL2 (hL2b.trans hlgb'.symm)
  subst L2
  have hE8 : lstE L.ty = 8 := by rw [hLt]; exact lstE_tLSTh
  have hxbase : x.base = rd st.memory LLv := by
    have hlP : lP st.memory lg' = rd st.memory LLv := by unfold lP Obj.cell; rw [hlgb', hLb]; simp
    have hhi2 := (Struct.obj_bounds hord' hLay' hx2).2.1
    obtain ⟨h1, -, h3⟩ := Bal.lst_elem (x := x2) (E := 8) (by decide) (by decide) (by decide)
      (by rw [hE8] at hx2s; exact hx2s) hhi2 (I := lN s.memory L) (cap := (lN s.memory L).toNat + 1) (by omega)
    have hcell : x.cell (lN s.memory L).toNat = x2.cell (lN s.memory L).toNat := by
      have hvEq := hv.symm.trans hv2
      simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hvEq
      rw [hvEq, hE8, ← hx2b]; simpa using h3
    obtain ⟨rfl, -⟩ := cell_inj hord' hLay' hx hx2 hk (by simpa using h1) hcell
    exact hx2b.trans hlP
  obtain ⟨L3, hL3, hL3b, hL3t, hV⟩ := hLpV
  have hL3eq : L3 = lg' := base_eq (gamOK_of_layout hLay') hlg' hL3 (hL3b.trans hlgb'.symm)
  subst L3
  have hL3c0 : lg'.cell 0 = LLv := by unfold Obj.cell; rw [hlgb', hLb]; simp
  have hLc0 : L.cell 0 = LLv := by unfold Obj.cell; rw [hLb]; simp
  have hL3c1 : lg'.cell 1 = LLv + 8 := by unfold Obj.cell; rw [hlgb', hLb]; rfl
  have hLc1 : L.cell 1 = LLv + 8 := by unfold Obj.cell; rw [hLb]; rfl
  -- Prove rd st.memory LLv ≠ rd s.memory (bo + 72) array
  have hArrNe : rd st.memory LLv ≠ rd s.memory (rd s.memory (bo + BitVec.ofNat 64 72)) := by
    rcases hV with ⟨hEq, -⟩ | ⟨-, hpos, ⟨hlt64, hunal⟩, -⟩
    · rw [hL3c0, hLc0] at hEq; rw [hEq, hLLv]; exact hne2
    · rw [hL3c0] at hlt64 hunal
      intro heq
      obtain ⟨-, -, -, -, -, -, hwf⟩ := id hG
      obtain ⟨-, -, -, -, -, xrl, hxrl, hxrlb, -, -⟩ := lstHooks_guestR.get Γ s rl (by rw [hrlt]; decide) (hwf.2 rl hrl)
      have hrlP : lP s.memory rl = rd s.memory (rd s.memory (bo + BitVec.ofNat 64 72)) := by
        unfold lP Obj.cell; rw [hrlb]; simp
      have hposrl := (hLay.1 xrl hxrl).2.2.1
      have hal : q.Allocated xrl.lo := live_alloc hord hLay hxrl le_rfl (by unfold Obj.hi Obj.lo; omega)
      have heq' : (rd st.memory LLv).toNat = xrl.lo := by unfold Obj.lo; rw [hxrlb, hrlP, heq]
      have hEpos : 0 < lstE L.ty * (lN s.memory L).toNat := by rw [hE8]; exact Nat.mul_pos (by omega) hpos
      have hlt2 : (rd st.memory LLv).toNat < (rd st.memory LLv).toNat + 2 * (lstE L.ty * (lN (callEntryStateHOLFinite s callee).memory L).toNat) := by
        have hEqN : (lN (callEntryStateHOLFinite s callee).memory L).toNat = (lN s.memory L).toNat := rfl
        rw [hEqN]; omega
      exact hunal (rd st.memory LLv).toNat le_rfl hlt2 (heq' ▸ hal)
  -- Helper: tLOG cells preserved from s -> st -> upd
  have hLogUpd : ∀ o ∈ Γ', o.ty = tLOG → ∀ j, o.HasSlot j →
      rd (Frames.upd st.memory (x.cell (lN s.memory L).toNat) xx) (o.cell j) = rd st.memory (o.cell j) := by
    intro o ho hot j hj
    exact rd_upd_ne _ _ (hne_x o ho (by rw [hot]; decide) j hj)
  have hLogS : ∀ o ∈ Γ, o.ty = tLOG → ∀ j, o.HasSlot j →
      rd (Frames.upd st.memory (x.cell (lN s.memory L).toNat) xx) (o.cell j) = rd s.memory (o.cell j) := by
    intro o ho hot j hj
    obtain ⟨o', ho', hb', ht', hs'⟩ := hc.2.2.2.1 o ho
    have hce : o'.cell j = o.cell j := by unfold Obj.cell; rw [hb']
    rw [← hce, hLogUpd o' ho' (ht'.trans hot) j (by unfold Obj.HasSlot at hj ⊢; omega), hce]
    have hne : o.base ≠ LLv := fun he => by
      have := base_eq (gamOK_of_layout hLay) hL ho (he.trans hLb.symm)
      subst this; rw [hot] at hLt; exact absurd hLt (by decide)
    exact hkeep o ho hne j hj (by rw [hot]; rfl)
  refine ⟨⟨ob', hob', hobb'.trans hobb, hobt'.trans hobt⟩,
    ⟨lg', hlg', hlgb'.trans (hLb.trans h40u.symm), hlgt'.trans hLt⟩,
    ⟨rl', hrl', hrlb'.trans (hrlb.trans h72u.symm), hrlt'.trans hrlt⟩, ?_,
    by rw [h40u, h72u, hLLv]; exact hne1,
    by rw [h40u, h72u, hlg0u, hrl0u]; exact hArrNe⟩
  -- Prove RecsBelow on LLv
  intro i hi
  rw [h40u, hlg1u] at hi
  rw [h40u, hlg0u]
  have hNst : (rd st.memory (LLv + 8)).toNat = (lN s.memory L).toNat + 1 := by
    have : lN st.memory lg' = rd st.memory (LLv + 8) := by unfold lN; rw [hL3c1]
    rw [← this]; exact hN2
  rw [hNst] at hi
  have hci : rd st.memory LLv + BitVec.ofNat 64 (8 * i) = x.cell i := by
    unfold Obj.cell; rw [hxbase]
  rw [hci]
  by_cases hieq : i = (lN s.memory L).toNat
  · subst hieq
    rw [rd_upd_self]
    exact recOK_keep (fun o ho => ⟨o, ho, rfl, rfl, le_refl _⟩) le_rfl hLogUpd hRec
  · have hilt : i < (lN s.memory L).toNat := by omega
    have hki : x.HasSlot i := by unfold Obj.HasSlot at hk ⊢; omega
    rw [rd_upd_ne _ _ (cell_ne_k hord' hLay' hx hki hk hieq)]
    have hold : rd st.memory (x.cell i) = rd s.memory (rd s.memory LLv + BitVec.ofNat 64 (8 * i)) := by
      rcases hV with ⟨hEq, z, hz, hzb, hzA, hzsz⟩ | ⟨hcp, -⟩
      · rw [hL3c0, hLc0] at hEq
        rw [hLc0] at hzb
        have hxz : x.base = z.base := hxbase.trans (hEq.trans hzb.symm)
        have hzNe : z.base ≠ LLv := fun he => by
          have := base_eq (gamOK_of_layout hLay) hL hz (he.trans hLb.symm)
          subst this; rw [hLt] at hzA; rcases hzA with h | h | h | h <;> exact absurd h (by decide)
        -- z has HasSlot i
        have hzSlot : z.HasSlot i := by
          unfold Obj.HasSlot
          rw [hE8] at hzsz
          show 8 * i + 8 ≤ z.size
          have : (lN (callEntryStateHOLFinite s callee).memory L).toNat = (lN s.memory L).toNat := rfl
          omega
        have hzc : z.cell i = x.cell i := by unfold Obj.cell; rw [hxz]
        rw [← hzc, hkeep z hz hzNe i hzSlot (lstA_prot hzA i)]
        unfold Obj.cell; rw [hzb]; rfl
      · rw [hL3c0, hLc0] at hcp
        rw [← hci]
        exact hcp i (by
          have hEqN : (lN (callEntryStateHOLFinite s callee).memory L).toNat = (lN s.memory L).toNat := rfl
          rw [hEqN, hE8]; omega)
    rw [hold, hLLv]
    have hi' : i < (rd s.memory (rd s.memory (bo + BitVec.ofNat 64 40) + 8)).toNat := by
      have hN0 : (lN s.memory L).toNat = (rd s.memory (LLv + 8)).toNat := by unfold lN; rw [hLc1]
      rw [← hLLv]; omega
    exact recOK_keep hc.2.2.2.1 hc.2.2.1.1 hLogS (hrb i hi')

/-- **Loop 1's body** (`ptS184`) with counter `i = x < nlw` and `TLB`. -/
theorem hn_body1 {En : Env} {LLv lpw nlw : BitVec 64} (hP : TlPre K)
    (hz : Z (K.E.bo + BitVec.ofNat 64 40) ∧ ref (K.E.bo + BitVec.ofNat 64 40) = LLv)
    (hLL : ∃ o ∈ K.E.Γ0, o.base = LLv ∧ o.ty = tLSTh)
    (hBC : ∀ a, Z a → ∃ o ∈ K.E.Γ0, (o.ty ∈ bkTys ∨ o.ty = Hooks.tLSTAf) ∧ ∃ k, o.HasSlot k ∧ a = o.cell k)
    (hZlog : ∀ o ∈ K.E.Γ0, o.ty = tLOG → ∀ k, o.HasSlot k → Z (o.cell k) ∧ ref (o.cell k) = K.ref0 (o.cell k))
    (hZaf : ∀ a, Za K a → (∃ o ∈ K.E.Γ0, o.ty = Hooks.tLSTAf ∧ ∃ k, o.HasSlot k ∧ a = o.cell k) →
      Z a ∧ ref a = K.ref0 a)
    (hEl : ∀ i : Nat, i < nlw.toNat →
      ((Za K (lpw + BitVec.ofNat 64 (8 * i)) ∧
        ∃ o ∈ K.E.Γ0, o.ty = Hooks.tLSTAf ∧ ∃ k, o.HasSlot k ∧ lpw + BitVec.ofNat 64 (8 * i) = o.cell k) ∨
        K.Y (lpw + BitVec.ofNat 64 (8 * i))) ∧
      RecOK K.E.Γ0 K.E.s0.memory K.q0.hp (K.ref0 (lpw + BitVec.ofNat 64 (8 * i))))
    (hnlb : nlw.toNat ≤ 2 ^ 25)
    (hslot : En (nm "slot") = none) (hlp : En (nm "lp") = some (.val (.word lpw)))
    (x : BitVec 64) (hxlt : x.toNat < nlw.toNat) :
    HN (PAg (TLB K ref Z O) (En.set (nm "i") (.val (.word x)))) ptS184
      (PAg (TLB K ref Z O) (En.set (nm "i") (.val (.word (x + BitVec.ofNat 64 1))))) := by
  have hB := bloc_tlB K ref Z (O := O)
  have hslot1 : (En.set (nm "i") (.val (.word (x + BitVec.ofNat 64 1)))) (nm "slot") = none := by
    rw [env_set_ne _ _ (by decide)]; exact hslot
  unfold ptS184
  refine hdecCallK (resIns_PAg hB hslot1)
    ((sumSpecA_relX lstPushSpec).and (funSpec_pt_gw_all guestCtx_code push_fin)) ?_
  intro s hs hpa vs hvs callee v st ⟨hR, hgl⟩ hst hsh
  obtain ⟨⟨Γ, p, hr, hbl⟩, hlk⟩ := hpa
  obtain ⟨x1, x2, rfl, hx1, hx2⟩ := evs2 hvs
  have h40s : rd s.memory (K.E.bo + BitVec.ofNat 64 40) = LLv := by
    rw [hr.keep _ hz.1, hz.2]
  have hx1' : x1 = .val (.word LLv) := by
    have h := evI_ld (evI_add (evI_gv (tl_glob_bo hr hP.B.hbo)) (evI_cw s 40))
    have h2 := h x1 hx1
    rw [h2]; show ValueHOL.val (HolWordLab.word (rd s.memory (K.E.bo + BitVec.ofNat 64 40))) = _
    rw [h40s]
  have hx2' : x2 = .val (.word (BitVec.ofNat 64 8)) := (evI_cw s 8) x2 hx2
  subst hx1' hx2'
  obtain ⟨Γ', p', L, w, arr, k, hL, hLb, hLt, hc, hLpR, hLpV, hrun, hv, harr, harrAh, hk, hw, hkeq⟩ :=
    push_core hLL hBC hr hR hgl
  subst hv
  subst hw
  subst hkeq
  have hr1 : TlS K.A ref Z O (setVarHOLFinite (nm "slot") (.val (.word (arr.cell (lN s.memory L).toNat)))
      { st with locals := s.locals }) Γ' p' := tl_set hrun _ _
  have hlk1 : LKE ((En.set (nm "i") (.val (.word x))).set (nm "slot") (.val (.word (arr.cell (lN s.memory L).toNat))))
      (setVarHOLFinite (nm "slot") (.val (.word (arr.cell (lN s.memory L).toNat))) { st with locals := s.locals }) :=
    lke_set (lke_restore hlk) _ _
  have hslotlk : (setVarHOLFinite (nm "slot") (.val (.word (arr.cell (lN s.memory L).toNat)))
      { st with locals := s.locals }).locals.lookup (nm "slot") =
      some (.val (.word (arr.cell (lN s.memory L).toNat))) := lk_set_self _ _ _
  have hlplk : (setVarHOLFinite (nm "slot") (.val (.word (arr.cell (lN s.memory L).toNat)))
      { st with locals := s.locals }).locals.lookup (nm "lp") = some (.val (.word lpw)) :=
    hlk1 _ _ (by rw [env_set_ne _ _ (by decide), env_set_ne _ _ (by decide)]; exact hlp)
  have hilk : (setVarHOLFinite (nm "slot") (.val (.word (arr.cell (lN s.memory L).toNat)))
      { st with locals := s.locals }).locals.lookup (nm "i") = some (.val (.word x)) :=
    hlk1 _ _ (by rw [env_set_ne _ _ (by decide)]; exact env_set_self _ _ _)
  have h58 : (2 : Nat) ^ 25 < 2 ^ 58 := by norm_num
  have hxb : x.toNat < 2 ^ 58 := by omega
  have hbv8 : x * BitVec.ofNat 64 8 = BitVec.ofNat 64 (8 * x.toNat) := by
    apply BitVec.eq_of_toNat_eq
    rw [BitVec.toNat_mul, BitVec.toNat_ofNat, BitVec.toNat_ofNat]
    have h8 : (8 : Nat) % 2 ^ 64 = 8 := by norm_num
    rw [h8, Nat.mod_eq_of_lt (by omega : x.toNat * 8 < 2 ^ 64), Nat.mod_eq_of_lt (by omega : 8 * x.toNat < 2 ^ 64)]
    omega
  unfold ptS185
  refine hseqN (P1 := PAg (TLB K ref Z O) ((En.set (nm "i") (.val (.word x))).set (nm "slot")
      (.val (.word (arr.cell (lN s.memory L).toNat))))) ?_ ?_
  · refine hoare_store fun s' hs' h1 w' v' mem hw' hv' hmem => ?_
    subst h1
    have hww := (evI_lv hslotlk) _ hw'
    simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hww
    subst hww
    have hvld := evI_ld (evI_add (evI_lv hlplk) (evI_mul (evI_lv hilk) (evI_cw _ 8))) v' hv'
    subst hvld
    simp only [flattenHOL] at hmem
    obtain ⟨hd, rfl⟩ := stores_one hmem
    have hnz : ¬ Z (arr.cell (lN s.memory L).toNat) := by
      intro hz'
      obtain ⟨o0, ho0, hot0, k0, hk0, he0⟩ := hBC _ hz'
      obtain ⟨o1, ho1, hb1, ht1, hs1⟩ := hrun.ext o0 ho0
      have hc1 : o1.cell k0 = o0.cell k0 := by unfold Obj.cell; rw [hb1]
      obtain ⟨rfl, -⟩ := cell_inj (tl_ord hr1) (tl_layout hr1) harr ho1 hk
        (by unfold Obj.HasSlot at hk0 ⊢; omega) (he0.trans hc1.symm)
      rcases hot0 with hot0 | hot0
      · exact lstA_not_block (Or.inl harrAh) (ht1 ▸ hot0)
      · rw [harrAh] at ht1; exact absurd (ht1.trans hot0) (by decide)
    have hxx_eq : rd st.memory (lpw + x * BitVec.ofNat 64 8) = K.ref0 (lpw + BitVec.ofNat 64 (8 * x.toNat)) := by
      rw [hbv8]
      rcases (hEl x.toNat hxlt).1 with ⟨hza, haf⟩ | hy
      · obtain ⟨hzA, hrA⟩ := hZaf _ hza haf
        have := hrun.keep _ hzA
        rw [hrA] at this; exact this
      · exact hrun.kY _ hy
    have hRecSt : RecOK Γ' st.memory p'.hp (rd st.memory (lpw + x * BitVec.ofNat 64 8)) := by
      rw [hxx_eq]
      refine recOK_keep hrun.ext hrun.mono.1 (fun o ho hot j hj => ?_) (hEl x.toNat hxlt).2
      obtain ⟨hZ0, hr0⟩ := hZlog o ho hot j hj
      have := hrun.keep _ hZ0
      rw [hr0] at this; exact this
    refine ⟨rfl, ⟨Γ', p', tl_store_gen hr1 hnz (cell_in (tl_ord hr1) (tl_layout hr1) harr hk)
        (G_st_astore hr1.hG harr (Or.inl harrAh) hk _), ?_⟩, hlk1⟩
    intro hBL0
    exact boLogs_push40 hr.hG hr.hp (hbl hBL0) h40s.symm hL hLb hLt hc hLpR hLpV harr harrAh hk rfl hRecSt
  · refine hoare_post (hassignT_g hB (w' := x + BitVec.ofNat 64 1) (fun s' hpa' v' hv' => ?_))
      (fun r t _ _ h => ⟨h.1, pag_mono h.2 ?_ (fun s' h' => h')⟩)
    · have hi' : s'.locals.lookup (nm "i") = some (.val (.word x)) :=
        hpa'.2 _ _ (by rw [env_set_ne _ _ (by decide)]; exact env_set_self _ _ _)
      exact (evI_add (evI_lv hi') (evI_cw s' 1)) v' hv'
    · intro y vy hy
      by_cases hyi : y = nm "i"
      · subst hyi; rw [env_set_self] at hy ⊢; exact hy
      · rw [env_set_ne _ _ hyi] at hy ⊢
        by_cases hys : y = nm "slot"
        · subst hys; rw [hslot] at hy; cases hy
        · rw [env_set_ne _ _ hys, env_set_ne _ _ hyi]; exact hy

end push

end InitECandidate.Solver.MemSafe.Ptx
