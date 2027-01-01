import InitECandidate.Solver.MemSafe.Ptx.PtGrow

/-! Carry the heap frontier through the sender, key array, and transaction hash.
The allocation and continuation rules specialize the Ptx walks in PtD22, PtC3,
PtD23, PtM7, PtN3 and PtP3. -/
set_option autoImplicit false
set_option maxHeartbeats 0
set_option maxRecDepth 100000

namespace InitECandidate.Solver.MemSafe.Ptx
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Frames InitECandidate.Solver.MemSafe.Entry

variable {σ : Type}

def HeapFloor (E : PtE σ) (S : FS) (low : Nat) : Prop :=
  ∀ {s D Γ p}, PtRun D E.Γ0 E.s0 E.p0 Γ s p → HoldsAll E.p0 Γ p s S → low ≤ p.hp

theorem floor_obj {E : PtE σ} {S : FS} {a : BitVec 64} {ty n : Nat} (h : S (Fct.obj a ty n))
    (ht : (guestC.ty ty).region = .heap) : HeapFloor E S (a.toNat + n) := by
  intro s D Γ p hr hL
  obtain ⟨o, ho, hb, hot, hn⟩ := hL _ h
  obtain ⟨q, hq, -, lay, -⟩ := ptRun_G hr
  obtain rfl : q = p := Option.some.inj (hq.symm.trans (ptRun_ptrs hr))
  have hi := ((live_of lay ho).1 (hot ▸ ht)).2
  unfold Obj.hi at hi
  rw [hb] at hi
  omega

theorem hdecAllocFloor {E : PtE σ} {En : Env} {S : FS} {QT : Option (PanSemResultExact 64) → State σ → Prop}
    {rn : MlS} (hQT : ResIns rn QT) {e : ExpHOL 64} {n : BitVec 64} {k : ProgHOL 64} {ty : Nat}
    (he : ∀ s : State σ, PA E En S s → EvI s e (.val (.word n)))
    (hGl : ∀ g ty', S (Fct.gobj g ty') → cW.contains g = false ∧ g ≠ gHeap)
    (hplain : Plain ty) (htag : guestC.tags.lookup ty = none) (hreg : (guestC.ty ty).region = .heap)
    (hslot : ∀ j, (guestC.ty ty).slot j = .scalar) (N : Nat) (hN : N = n.toNat + (8 - n.toNat % 8) % 8)
    (hmin : (guestC.ty ty).minSz ≤ N) (hnpos : 0 < n.toNat)
    {low : Nat} (hfloor : HeapFloor E S low)
    (hk : ∀ w : BitVec 64, low ≤ w.toNat →
      Hoare σ guestCtx (PA E (En.set rn (.val (.word w)))
        (addF S [Fct.obj w ty N, Fct.bufok0 w N,
          Fct.prop (w.toNat % 8 = 0 ∧ heapBase ≤ w.toNat ∧ w.toNat + N ≤ heapEnd)])) k QT) :
    Hoare σ guestCtx (PA E En S) (.decCall rn .one (nm "alloc") [e] k) QT := by
  have hcok : ∀ s : State σ, PA E En S s → ∀ vs, evs s [e] = some vs → (⟨[.any], [.freshArg 0 1 0], [], false⟩ : Sig).params.length = vs.length := by
    intro s hs vs hvs
    obtain ⟨v, rfl, -⟩ := evs_single hvs
    rfl
  have hok := callOK_any (E := E) (En := En) (S := S) (f := nm "alloc") (args := [e]) (cs := []) csOK_nil
    (by simp) rfl tab_alloc_ok hcok (fun g ty' h => (hGl g ty' h).1)
  refine hdecCallK hQT (((sumSpecA_relX tab_alloc).and (funSpec_pt_gw_all guestCtx_code tab_alloc_ok)).and
    (allocSpec_alloc guestCtx_code)) ?_
  intro s hs hpa vs hvs callee v st ⟨⟨hR, hgl⟩, hR2⟩ hst hsh
  obtain ⟨⟨D, Γ, p, hr, hD, hL⟩, hlk⟩ := hpa
  have hpa : PA E En S s := ⟨⟨D, Γ, p, hr, hD, hL⟩, hlk⟩
  obtain ⟨Γ', p', hc, hrun, hstep, hL', -⟩ :=
    call_core hR hgl hok.gw hok.jo hok.jn (fun _ _ Γ a hw => capPW_st hok.csok.st hw) hr hL
      (hok.argsok s hpa vs hvs D Γ p hr hL) (preC callee hok.csok hr) (hok.memok s hpa vs hvs) hok.globok
  obtain ⟨v0, rfl, hv0⟩ := evs_single hvs
  have hn := he s hpa v0 hv0
  subst hn
  obtain ⟨w, rfl⟩ := val_of_shapeEq_one' hsh
  have hret := hc.2.2.2.2.2.2.2.2.2 _ rfl 0 (RT.freshArg 0 1 0) w rfl (by simp [flattenHOL])
  obtain ⟨x0, hx, hfb⟩ := hret
  simp only [argW, wordOf, List.getElem?_cons_zero, Option.some.injEq] at hx
  subst hx
  rw [Nat.one_mul, Nat.add_zero] at hfb
  have hpe : ptrsOf (callEntryStateHOLFinite s callee) = some p := (ptrsOf_congr rfl).trans (ptRun_ptrs hr)
  obtain ⟨hmem, hgl2, p'', hp'', hord'', -, hq⟩ := hR2 (by simp [Good]) n p rfl hpe (ptRun_ord hr)
  obtain ⟨q, hqo, -, hlive, -⟩ := hq _ rfl
  have hpp : p' = p'' := (Option.some.inj (hp''.symm.trans (hc.2.1))).symm
  subst hpp
  simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hqo
  subst hqo
  simp only [Region.Live] at hlive
  obtain ⟨hl1, hl2⟩ := hlive
  have hord' := ordered_of_G hstep.hG' hstep.hp'
  have hhp := hord''.2.1
  have hhp8 := hord''.2.2.2.2.2.1
  have hw8' := hfb.1
  have hn8 : N % 8 = 0 := by omega
  have hfbN : FreshBuf Γ' p p' w N := ⟨hfb.1, fun a ha => hfb.2 a ⟨ha.1, ha.2.1, by have h1 := ha.1; have h3 := ha.2.2; omega⟩⟩
  have hl2N : w.toNat + N ≤ p'.hp := by omega
  have hnposN : 0 < N := by omega
  replace hfb := hfbN
  replace hl2 := hl2N
  have hheapE : w.toNat + N ≤ heapEnd := by omega
  obtain ⟨q0, hq0, -, hLay0, -⟩ := hstep.hG'
  have hqq : q0 = p' := Option.some.inj (hq0.symm.trans hstep.hp')
  rw [hqq] at hLay0
  have hLay := hLay0
  have hbytes := fresh_bytes hLay hfb hnposN hl1 hheapE hl2 hord'' (ptRun_ord hr)
  have hw8 := hfb.1
  let x : Obj := ⟨w, ty, N⟩
  have hxlo : x.lo = w.toNat := rfl
  have hxhi : x.hi = w.toNat + N := rfl
  have hGx : G guestC (HR σ) (Γ' ++ [x]) { st with locals := s.locals } :=
    g_adopt_plain hstep.hG' hstep.hp' (x := x) hplain htag hw8 hn8 hmin hnposN
      (by show (guestC.ty ty).region.Live p' w.toNat N
          rw [hreg]; exact ⟨hl1, hl2⟩)
      (fun a ha => by
        obtain ⟨h1, h2⟩ := ha
        rw [hxlo] at h1; rw [hxhi] at h2
        exact (hbytes a.toNat h1 h2).2.2)
      (fun j hj => by rw [hslot]; trivial)
  have hfr : ∀ a : BitVec 64, x.lo ≤ a.toNat → a.toNat < x.hi → Fresh p p' a := fun a h1 h2 => by
    rw [hxlo] at h1; rw [hxhi] at h2
    exact Or.inl ⟨(hbytes a.toNat h1 h2).1, (hbytes a.toNat h1 h2).2.1⟩
  have hfr0 : ∀ a : BitVec 64, x.lo ≤ a.toNat → a.toNat < x.hi → Fresh E.p0 p' a :=
    fun a h1 h2 => fresh_anchor (ptRun_mono hr) (hfr a h1 h2)
  have hstepx : StepD Γ p s (Γ' ++ [x]) p' { st with locals := s.locals } := by
    refine ⟨hstep.hp, hstep.hp', hstep.mono, ext_trans hstep.ext (ext_append Γ' x), ?_, hstep.hG, hGx⟩
    intro o ho a h1 h2
    rcases List.mem_append.mp ho with ho | ho
    · exact hstep.nf o ho a h1 h2
    · simp only [List.mem_singleton] at ho
      subst ho
      exact Or.inr (hfr a h1 h2)
  have hmemk : ∀ f, S f → ∀ a, f.reads a → ({ st with locals := s.locals } : State σ).memory a = s.memory a := by
    intro f hf a ha
    show st.memory a = s.memory a
    rw [hmem]; rfl
  have hglk : ∀ g ty', S (Fct.gobj g ty') → gword { st with locals := s.locals } g = gword s g := by
    intro g ty' hg
    have := hgl2 g (hGl g ty' hg).2
    unfold gword
    show (match st.globals.lookup g with | some (ValueHOL.val (HolWordLab.word w)) => some w | x => none) = (match s.globals.lookup g with | some (ValueHOL.val (HolWordLab.word w)) => some w | x => none)
    rw [this]; rfl
  have hL2 : HoldsAll E.p0 (Γ' ++ [x]) p' { st with locals := s.locals } S :=
    holds_step hstepx (ptRun_ord0 hr) hmemk hglk hL
  have hrunx := ptRun_adopt hrun hGx hfr0
  have hxmem : x ∈ Γ' ++ [x] := List.mem_append_right _ (List.mem_singleton.mpr rfl)
  have hb64 : heapEnd < 2 ^ 64 := by unfold heapEnd; norm_num
  refine hoare_pre (hk w ((hfloor hr hL).trans (hbytes w.toNat le_rfl (by omega)).1)) ?_
  intro t _ ht
  subst ht
  refine ⟨⟨D, Γ' ++ [x], p', ptRun_set hrunx rn _, hD, ?_⟩, lke_set (lke_restore hlk) rn _⟩
  intro f hf
  rcases hf with hf | hf
  · have := hL2 f hf
    cases f <;> exact this
  simp only [List.mem_cons, List.not_mem_nil, or_false] at hf
  rcases hf with rfl | rfl | rfl
  · exact ⟨x, hxmem, rfl, rfl, le_refl _⟩
  · refine ⟨?_, fun y hy => Or.inl ⟨x, hxmem, ?_, ?_⟩⟩
    · intro a ha
      refine Or.inl ⟨x, hxmem, (a.toNat - w.toNat) / 8, ?_, hslot _, ?_⟩
      · unfold Obj.HasSlot
        obtain ⟨h1, h2, h3⟩ := ha
        show 8 * ((a.toNat - w.toNat) / 8) + 8 ≤ N
        omega
      · obtain ⟨h1, h2, h3⟩ := ha
        apply BitVec.eq_of_toNat_eq
        show a.toNat = (w + BitVec.ofNat 64 (8 * ((a.toNat - w.toNat) / 8))).toNat
        simp only [BitVec.toNat_add, BitVec.toNat_ofNat]
        unfold heapEnd at hheapE
        omega
    · obtain ⟨h1, h2, h3⟩ := hy; rw [hxlo]; omega
    · obtain ⟨h1, h2, h3⟩ := hy; rw [hxhi]; omega
  · exact ⟨hw8, hl1, hheapE⟩

theorem pt_c2aRise {E : PtE σ} {En : Env} {S : FS} {QT : Option (PanSemResultExact 64) → State σ → Prop}
    {rp rl : BitVec 64} {buf n : Nat} {CV : List (BitVec 64)} (hQT : LocIns QT) (C : Cx1 E En S rp rl buf n CV)
    (henc : E.p0.hp + 656 ≤ buf + n)
    (hk : ∀ (w : BitVec 64) (En' : Env) (S' : FS), E.p0.hp + 656 ≤ w.toNat → Cx2 E En' S' rp rl buf n CV w →
      Hoare σ guestCtx (PA E En' S') ptS14 QT) :
    Hoare σ guestCtx (PA E En S) ptS7 QT := by
  unfold ptS7
  refine hdecAny (locIns_resIns hQT _) tab_tx_chain_id (by simp) rfl cid_fin rfl
    (fun g ty h => (C.gl g ty h).1) ?_
  intro v hsh
  unfold ptS8
  refine hseqN (P1 := PA E (En.set (nm "cid") v) S) ?_ ?_
  · unfold ptS10 ptS225
    exact hguard2
  unfold ptS9
  refine hdecAllocFloor (low := E.p0.hp + 656) (locIns_resIns hQT _) (e := cw 24) (n := BitVec.ofNat 64 24) (ty := tB24)
    (fun s _ => evI_cw s 24) C.gl plain_tB24 tags_tB24 rfl b24_slot 24 (by decide) (by decide) (by decide) ?_ ?_
  · intro t D Γ p hr hL
    have hi := floor_obj (E := E) C.objE (by decide) hr hL
    have hb := C.bnd.2.2.2.2.2
    rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : buf < 2 ^ 64)] at hi
    exact henc.trans hi
  intro w hw
  unfold ptS11
  have C1 : Cx1 E ((En.set (nm "cid") v).set (nm "sender") (.val (.word w)))
      (addF S [Fct.obj w tB24 24, Fct.bufok0 w 24,
        Fct.prop (w.toNat % 8 = 0 ∧ heapBase ≤ w.toNat ∧ w.toNat + 24 ≤ heapEnd)]) rp rl buf n CV :=
    cx1_ext (cx1_set C (by decide) (by decide) (by decide) (by simp [TRK])) (by decide) (by decide) (by decide) (by simp [TRK])
      (by intro X hX; simp at hX; rcases hX with rfl | rfl | rfl <;> exact ⟨fun g ty => by simp, fun a v => by simp, fun y => by simp [Fct.reads]⟩)
  have C2 : Cx2 E ((En.set (nm "cid") v).set (nm "sender") (.val (.word w)))
      (addF S [Fct.obj w tB24 24, Fct.bufok0 w 24,
        Fct.prop (w.toNat % 8 = 0 ∧ heapBase ≤ w.toNat ∧ w.toNat + 24 ≤ heapEnd)]) rp rl buf n CV w :=
    ⟨C1, env_set_self _ _ _, Or.inr (by simp), Or.inr (by simp)⟩
  refine hseqN (hn_callC tab_recover_sender (callOK_recover C2)) ?_
  unfold ptS12
  refine hseqN hn_skip ?_
  exact hk w _ _ hw C2

theorem pt_c6bRise {E : PtE σ} {En : Env} {S : FS} {QT : Option (PanSemResultExact 64) → State σ → Prop}
    {rp rl : BitVec 64} {buf n : Nat} {CV : List (BitVec 64)} {w : BitVec 64}
    {rest : List (MlS × ValueHOL 64)} {fs rdl : List Fct} {iv0 nkv : BitVec 64}
    (hQT : LocIns QT) (hnkb : nkv.toNat < 2 ^ 58)
    (C : CyB E En S rp rl buf n CV w ((nm "i", .val (.word iv0)) :: rest) fs rdl)
    (hnk : (nm "nkeys", (.val (.word nkv) : ValueHOL 64)) ∈ rest)
    (hfa : nm "al_keys" ∉ ((nm "i", (.val (.word iv0) : ValueHOL 64)) :: rest).map Prod.fst)
    (hfk : nm "k" ∉ ((nm "i", (.val (.word iv0) : ValueHOL 64)) :: rest).map Prod.fst)
    (hfi : nm "i" ∉ rest.map Prod.fst)
    {low : Nat} (hfloor : HeapFloor E S low)
    (hk : ∀ (En' : Env) (S' : FS) (ak : BitVec 64), low ≤ ak.toNat →
      CyB E En' S' rp rl buf n CV w
        ((nm "i", .val (.word 0)) :: (nm "k", .val (.word 0)) :: (nm "al_keys", .val (.word ak)) :: rest)
        (Fct.prop (ak.toNat % 8 = 0 ∧ heapBase ≤ ak.toNat ∧ ak.toNat + akN nkv.toNat ≤ heapEnd) ::
          Fct.bufok0 ak (akN nkv.toNat) :: Fct.obj ak tVAL (akN nkv.toNat) :: fs) rdl →
      Hoare σ guestCtx (PA E En' S') ptS59 QT) :
    Hoare σ guestCtx (PA E En S) ptS55 QT := by
  obtain ⟨C0, hex, hfx, hrd⟩ := C
  have hnkl : En (nm "nkeys") = some (.val (.word nkv)) :=
    ex_get hex (List.mem_cons_of_mem _ hnk)
  have hnn := nk_n hnkb
  unfold ptS55
  refine hdecAllocFloor (n := nkv * BitVec.ofNat 64 52 + BitVec.ofNat 64 8) (ty := tVAL) (locIns_resIns hQT _)
    (fun s hpa => evI_add (evI_mul (evI_lv (hpa.2 _ _ hnkl)) (evI_cw s 52)) (evI_cw s 8))
    (fun g ty h => C0.gl g ty h) plain_tVAL' tags_tVAL tval_reg tval_slot (akN nkv.toNat)
    (by rw [hnn]; unfold akN; rfl) (by rw [tval_min]; exact le_trans (by omega) (akN_ge _)) (by rw [hnn]; omega) hfloor ?_
  intro ak hak
  have C1 := cy_setF C0 (x := nm "al_keys") (by decide) (by decide) (.val (.word ak))
    [Fct.obj ak tVAL (akN nkv.toNat), Fct.bufok0 ak (akN nkv.toNat),
      Fct.prop (ak.toNat % 8 = 0 ∧ heapBase ≤ ak.toNat ∧ ak.toNat + akN nkv.toNat ≤ heapEnd)]
    (by intro X hX; simp at hX; rcases hX with rfl | rfl | rfl <;> simp)
  unfold ptS57
  refine hdecT (w := 0) (locIns_resIns hQT _) (fun s _ => evI_cw s 0) ?_
  have C2 := cy_set C1 (x := nm "k") (by decide) (by decide) (.val (.word 0))
  unfold ptS58
  have hi1 : ((En.set (nm "al_keys") (.val (.word ak))).set (nm "k") (.val (.word 0))) (nm "i") = some (.val (.word iv0)) := by
    rw [env_set_ne _ _ (by decide), env_set_ne _ _ (by decide)]
    exact ex_get hex (List.mem_cons_self ..)
  refine hseqN (hassignT (n := nm "i") (w' := 0) ⟨_, hi1⟩ (fun s _ v hv => evI_cw s 0 v hv)) ?_
  have C3 := cy_set C2 (x := nm "i") (by decide) (by decide) (.val (.word 0))
  refine hk _ _ ak hak ⟨C3, ?_, ?_, rdin_nr hrd (L := [Fct.obj ak tVAL (akN nkv.toNat), Fct.bufok0 ak (akN nkv.toNat),
      Fct.prop (ak.toNat % 8 = 0 ∧ heapBase ≤ ak.toNat ∧ ak.toNat + akN nkv.toNat ≤ heapEnd)])
      (by intro X hX; simp at hX; rcases hX with rfl | rfl | rfl <;> simp [Fct.reads])⟩
  · intro p hp
    rcases List.mem_cons.mp hp with rfl | hp
    · exact env_set_self _ _ _
    rcases List.mem_cons.mp hp with rfl | hp
    · rw [env_set_ne _ _ (show nm "k" ≠ nm "i" by decide)]; exact env_set_self _ _ _
    rcases List.mem_cons.mp hp with rfl | hp
    · rw [env_set_ne _ _ (show nm "al_keys" ≠ nm "i" by decide), env_set_ne _ _ (show nm "al_keys" ≠ nm "k" by decide)]
      exact env_set_self _ _ _
    · have h1 : p.1 ≠ nm "i" := fun e => hfi (List.mem_map.mpr ⟨p, hp, e⟩)
      have h2 : p.1 ≠ nm "k" := fun e => hfk (List.mem_map.mpr ⟨p, List.mem_cons_of_mem _ hp, e⟩)
      have h3 : p.1 ≠ nm "al_keys" := fun e => hfa (List.mem_map.mpr ⟨p, List.mem_cons_of_mem _ hp, e⟩)
      rw [env_set_ne _ _ h1, env_set_ne _ _ h2, env_set_ne _ _ h3]
      exact hex p (List.mem_cons_of_mem _ hp)
  · intro f hf
    rcases List.mem_cons.mp hf with rfl | hf
    · exact Or.inr (by simp)
    rcases List.mem_cons.mp hf with rfl | hf
    · exact Or.inr (by simp)
    rcases List.mem_cons.mp hf with rfl | hf
    · exact Or.inr (by simp)
    · exact Or.inl (hfx f hf)

theorem pt_c8cRise {E : PtE σ} {En : Env} {S : FS} {QT : Option (PanSemResultExact 64) → State σ → Prop}
    {rp rl : BitVec 64} {buf n : Nat} {CV : List (BitVec 64)} {w wt wa ak nv nkv v1 v2 : BitVec 64} {nbl : Nat}
    (hQT : LocIns QT) (K : TeK E En S rp rl buf n CV w wt wa ak nv nkv v1 v2 nbl)
    {low : Nat} (hfloor : HeapFloor E S low)
    (hk : ∀ (En' : Env) (S' : FS) (th : BitVec 64), low ≤ th.toNat → TeK E En' S' rp rl buf n CV w wt wa ak nv nkv v1 v2 nbl →
      En' (nm "txh") = some (.val (.word th)) → S' (Fct.obj th tVAL 32) →
      Hoare σ guestCtx (PA E En' S') ptS79 QT) :
    Hoare σ guestCtx (PA E En S) ptS73 QT := by
  unfold ptS73
  refine hdecAllocFloor (locIns_resIns hQT _) (e := cw 32) (n := BitVec.ofNat 64 32) (ty := tVAL)
    (fun s _ => evI_cw s 32) K.C0.gl plain_tVAL' tags_tVAL tval_reg tval_slot 32 (by decide) (by rw [tval_min]; norm_num)
    (by norm_num) hfloor ?_
  intro th hthLow
  have K1 := tek_setF K (x := nm "txh") (by decide) (by unfold TeV; decide) (.val (.word th))
    [Fct.obj th tVAL 32, Fct.bufok0 th 32, Fct.prop (th.toNat % 8 = 0 ∧ heapBase ≤ th.toNat ∧ th.toNat + 32 ≤ heapEnd)]
    (by intro X hX; simp at hX; rcases hX with rfl | rfl | rfl <;> simp [Fct.reads])
  have hth : (En.set (nm "txh") (.val (.word th))) (nm "txh") = some (.val (.word th)) := env_set_self _ _ _
  have hbf : addF S [Fct.obj th tVAL 32, Fct.bufok0 th 32,
      Fct.prop (th.toNat % 8 = 0 ∧ heapBase ≤ th.toNat ∧ th.toNat + 32 ≤ heapEnd)] (Fct.bufok0 th 32) := Or.inr (by simp)
  unfold ptS74
  refine hseqN (hn_callC tab_keccak256 (callOK_keccak hth hbf (fun g ty h => (K1.C0.gl g ty h).1))) ?_
  unfold ptS75
  refine hseqN (hn_stTeK K1 (off := 176) (k := 1) (hlen_lv_w hth) (by norm_num) (by norm_num) (by norm_num)
    (Or.inr (by norm_num))) ?_
  unfold ptS76
  refine hseqN (hn_stTeK K1 (off := 184) (k := 1) (hlen_rf 0 (by norm_num) K1.hint) (by norm_num) (by norm_num)
    (by norm_num) (Or.inr (by norm_num))) ?_
  unfold ptS77
  refine hseqN (hn_stTeK K1 (off := 192) (k := 1) (hlen_rf 1 (by norm_num) K1.hint) (by norm_num) (by norm_num)
    (by norm_num) (Or.inr (by norm_num))) ?_
  unfold ptS78
  refine hseqN hn_skip ?_
  exact hk _ _ th hthLow K1 hth (Or.inr (by simp))

theorem hdecNewPRise {E : PtE σ} {En : Env} {S : FS} {QT : Option (PanSemResultExact 64) → State σ → Prop}
    {f rn : MlS} {N : Nat} {k : ProgHOL 64} (hQT : ResIns rn QT)
    (hf : FunSpec σ guestCtx f (fun _ s r t => ∀ v, r = .returned v → NewR N s v t))
    (hfin : ptAllNames.contains f = true) (_hN8 : N % 8 = 0) (hN0 : 0 < N) (_hNb : N < 2 ^ 20)
    (ZC : List Nat) (hZ : ∀ o ∈ ZC, o % 8 = 0 ∧ o + 8 ≤ N)
    (hGl : ∀ g ty, S (Fct.gobj g ty) → cW.contains g = false)
    (PB : List (BitVec 64 × Nat))
    (hPB : ∀ b ∈ PB, S (Fct.fbuf b.1 b.2) ∧ S (Fct.prop (BlkP b.1 b.2)) ∧ b.2 % 8 = 0 ∧ 0 < b.2)
    {low : Nat} (hfloor : HeapFloor E S low)
    (hk : ∀ w : BitVec 64, low ≤ w.toNat → Hoare σ guestCtx (PA E (En.set rn (.val (.word w)))
      (addF S (Fct.fbuf w N :: Fct.prop (w.toNat % 8 = 0 ∧ heapBase ≤ w.toNat ∧ w.toNat + N ≤ heapEnd) ::
        (ZC.map (fun o => Fct.memw (w + BitVec.ofNat 64 o) 0) ++
          PB.map (fun b => Fct.prop (b.1.toNat + b.2 ≤ w.toNat)))))) k QT) :
    Hoare σ guestCtx (PA E En S) (.decCall rn .one f [] k) QT := by
  refine hdecCallK hQT (hf.and (funSpec_pt_gw_all guestCtx_code hfin)) ?_
  intro s hs hpa vs hvs callee v st ⟨hR, hgl⟩ hst hsh
  obtain ⟨⟨D, Γ, p, hr, hD, hL⟩, hlk⟩ := hpa
  have hre : PtRun D E.Γ0 E.s0 E.p0 Γ (callEntryStateHOLFinite s callee) p := ptRun_loc hr callee (s.clock - 1)
  have hLe : HoldsAll E.p0 Γ p (callEntryStateHOLFinite s callee) S := holdsAll_loc hL callee (s.clock - 1)
  have hGe := ptRun_G hre
  have hN := hR v rfl Γ p hGe (ptRun_ptrs hre)
  obtain ⟨Γ', p', w, hv, hstep, hfb, hz, hkeep, hmem, hPG, hlv1, hlv2⟩ := id hN
  subst hv
  have hgl' : ∀ g, ptW.contains g = false → st.globals.lookup g = (callEntryStateHOLFinite s callee).globals.lookup g :=
    fun g hg => hgl g (cW_of_ptW hg)
  have hrun := ptRun_stepD hre hstep hkeep hPG hgl'
  have hord0 := ptRun_ord0 hr
  have hordp := ptRun_ord hre
  have hord' := ordered_of_G hstep.hG' hstep.hp'
  have hgl2 : ∀ g ty, S (Fct.gobj g ty) → gword st g = gword (callEntryStateHOLFinite s callee) g := by
    intro g ty hg
    have := hgl g (hGl g ty hg)
    unfold gword
    rw [this]
  have hL' : HoldsAll E.p0 Γ' p' st S :=
    holds_step hstep hord0 (fun f hf a ha => newr_mem_keep hord0 hordp hN (hLe f hf) ha) hgl2 hLe
  have hL'' := holdsAll_loc hL' s.locals st.clock
  have hw8 := hfb.1
  have hbytes : ∀ a : BitVec 64, Overlap w.toNat N a → Fresh E.p0 p' a ∧ ¬ InObj Γ' a.toNat :=
    fun a ha => ⟨fresh_anchor (ptRun_mono hr) (hfb.2 a ha).1, (hfb.2 a ha).2⟩
  have hfb0 : FreshBuf Γ' E.p0 p' w N := ⟨hw8, hbytes⟩
  have hwb : heapBase ≤ w.toNat ∧ w.toNat + N ≤ heapEnd := ⟨hlv1, by have := hord'.2.1; omega⟩
  have hb64 : heapEnd < 2 ^ 64 := by unfold heapEnd; norm_num
  refine hoare_pre (hk w ((hfloor hr hL).trans (Rec.freshBuf_start hordp hord' hfb hN0))) ?_
  intro t _ ht
  subst ht
  refine ⟨⟨D, Γ', p', ptRun_set (ptRun_loc hrun s.locals st.clock) rn _, hD, ?_⟩, lke_set (lke_restore hlk) _ _⟩
  intro f hf
  rcases hf with hf | hf
  · have := hL'' f hf
    cases f <;> exact this
  · rcases List.mem_cons.mp hf with rfl | hf
    · exact hfb0
    rcases List.mem_cons.mp hf with rfl | hf
    · exact ⟨hw8, hwb.1, hwb.2⟩
    rcases List.mem_append.mp hf with hf | hf
    swap
    · obtain ⟨b, hb, rfl⟩ := List.mem_map.mp hf
      obtain ⟨hb1, hb2, hb3, hb4⟩ := hPB b hb
      have hend := fbuf_end_le hLe hord0 hordp hb1 hb2 hb3 hb4
      have hf0 := (hfb.2 w ⟨hw8, by omega, by omega⟩).1
      obtain ⟨o1, o2, o3, o4, o5, o6, o7, o8⟩ := hordp
      obtain ⟨q1, q2, q3, q4, q5, q6, q7, q8⟩ := hord'
      have hpw : p.hp ≤ w.toNat := by
        unfold Fresh at hf0
        rcases hf0 with ⟨h1, -⟩ | ⟨h1, h2⟩ | ⟨h1, h2⟩
        · exact h1
        · unfold heapEnd at *; omega
        · unfold heapEnd at *; omega
      show b.1.toNat + b.2 ≤ w.toNat
      omega
    obtain ⟨o, ho, rfl⟩ := List.mem_map.mp hf
    obtain ⟨ho8, hoN⟩ := hZ o ho
    have hn : (w + BitVec.ofNat 64 o).toNat = w.toNat + o := toNat_add_ofNat (by omega)
    have hov : Overlap w.toNat N (w + BitVec.ofNat 64 o) := ⟨by rw [hn]; omega, by rw [hn]; omega, by rw [hn]; omega⟩
    refine ⟨?_, (hbytes _ hov).2, (hbytes _ hov).1⟩
    have := hz o ho8 (by omega)
    show rd st.memory (w + BitVec.ofNat 64 o) = 0
    unfold rd; rw [this]

theorem pt_c9Rise {E : PtE σ} {En : Env} {S : FS} {QT : Option (PanSemResultExact 64) → State σ → Prop}
    {rp rl : BitVec 64} {buf n : Nat} {CV : List (BitVec 64)} {w wt wa ak nv nkv : BitVec 64} {nbl : Nat}
    (hP : PtPreX E) (hQT : LocIns QT) (K : AdK E En S rp rl buf n CV w wt wa ak nv nkv nbl)
    (hrd : RdIn S [Fct.arrbuf wa nbl (nv.toNat + 1) 20, Fct.arrbuf wa nbl 1 20])
    {low : Nat} (hfloor : HeapFloor E S low)
    (hk : ∀ (En' : Env) (S' : FS) (wm mg : BitVec 64), low ≤ wm.toNat → En' (nm "mgas") = some (.val (.word mg)) →
      S' (Fct.prop (mg.toNat ≤ 2 ^ 24)) →
      MsK E En' S' rp rl buf n CV w wt wa ak nv nkv wm nbl [(40, mg), (24, rd E.s0.memory (E.tx + BitVec.ofNat 64 152)), (16, w), (8, wt)] →
      Hoare σ guestCtx (PA E En' S') ptS87 QT) :
    Hoare σ guestCtx (PA E En S) ptS79 QT := by
  obtain ⟨mg, hmgE, hmgS⟩ := K.hmg
  obtain ⟨rs, hrsE⟩ := K.hrs
  have hPB : ∀ b ∈ [(wa, nbl)], S (Fct.fbuf b.1 b.2) ∧ S (Fct.prop (BlkP b.1 b.2)) ∧ b.2 % 8 = 0 ∧ 0 < b.2 := by
    intro b hb
    simp at hb; subst hb
    refine ⟨K.hfba, K.hppa, ?_, ?_⟩ <;> rw [K.hnbl] <;> omega
  unfold ptS79
  refine hdecNewPRise (locIns_resIns hQT _) mn_spec mn_fin (by norm_num) (by norm_num) (by norm_num) []
    (by simp) (fun g ty h => (K.C0.gl g ty h).1) [(wa, nbl)] hPB hfloor ?_
  intro wm hwm
  have M0 := msk_of_adk K hrd wm
  have e_mg : (En.set (nm "m") (.val (.word wm))) (nm "mgas") = some (.val (.word mg)) := by
    rw [env_set_ne _ _ (by decide)]; exact hmgE
  have e_rs : (En.set (nm "m") (.val (.word wm))) (nm "reservoir") = some (.val (.word rs)) := by
    rw [env_set_ne _ _ (by decide)]; exact hrsE
  have e_mgS : (addF S [Fct.fbuf wm 176, Fct.prop (BlkP wm 176), Fct.prop (wa.toNat + nbl ≤ wm.toNat)])
      (Fct.prop (mg.toNat ≤ 2 ^ 24)) := Or.inl hmgS
  unfold ptS80
  refine hseqN (hn_stMs M0 (off := 0) (k := 1) (hlen_gv_be hP.toPtPre) (by norm_num) (by norm_num) (by simp)) ?_
  unfold ptS81
  refine hseqN (hn_c9_one M0 (off := 8) (x := wt) (fun s hpa => evI_lv (hpa.2 _ _ M0.A.hte)) (by norm_num)
    (by norm_num) (by simp)) ?_
  have M1 := msk_addM M0 (off := 8) (x := wt) (by norm_num) (by norm_num)
  unfold ptS82
  refine hseqN (hn_c9_one M1 (off := 16) (x := w) (fun s hpa => evI_lv (hpa.2 _ _ M1.A.C0.sd)) (by norm_num)
    (by norm_num) (by simp)) ?_
  have M2 := msk_addM M1 (off := 16) (x := w) (by norm_num) (by norm_num)
  unfold ptS83
  refine hseqN (hn_c9_one M2 (off := 24) (x := rd E.s0.memory (E.tx + BitVec.ofNat 64 152))
    (evI_ldtx hP.toPtPre M2.A.C0.tx (by norm_num) (by norm_num)) (by norm_num) (by norm_num) (by simp)) ?_
  have M2' := msk_addM M2 (off := 24) (x := rd E.s0.memory (E.tx + BitVec.ofNat 64 152)) (by norm_num) (by norm_num)
  unfold ptS84
  refine hseqN (hn_c9_one M2' (off := 40) (x := mg) (fun s hpa => evI_lv (hpa.2 _ _ e_mg)) (by norm_num)
    (by norm_num) (by simp)) ?_
  have M3 := msk_addM M2' (off := 40) (x := mg) (by norm_num) (by norm_num) (fun _ => Or.inl (Or.inl (Or.inl e_mgS)))
  unfold ptS85
  refine hseqN (hn_stMs M3 (off := 48) (k := 1) (hlen_lv_w e_rs) (by norm_num) (by norm_num) (by simp)) ?_
  unfold ptS86
  refine hseqN (hn_stMs M3 (off := 56) (k := 4) (fun s hpa v hv => len_ld4 hv) (by norm_num) (by norm_num)
    (by simp)) ?_
  exact hk _ _ wm mg hwm e_mg (Or.inl (Or.inl (Or.inl (Or.inl e_mgS)))) M3

end InitECandidate.Solver.MemSafe.Ptx
