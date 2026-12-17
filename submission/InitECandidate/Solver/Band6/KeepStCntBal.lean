import InitECandidate.Solver.Band6.KeepStCntBase
import InitECandidate.Solver.MemSafe.Bal.StorageWrite
import InitECandidate.Solver.MemSafe.Bal.RsMain

/-!
# `stCnt` preservation for BAL storage-write functions (`Band6/KeepStCntBal.lean`)

Proves `KeepStCnt` (via exact `ModifiesOnly` footprints paired with `G` preservation) for:
- `htab_new` and `lst_new` (`heapFresh_htab_new`, `heapFresh_lst_new`)
- `bal_ensure_account` (`ea_keep_stCnt`)
- `lst_push` (`lp_keep_stCnt`)
- `lst_upsert_idx` (`lu_keep_stCnt`)
- `add_storage_write` (`asw_keep_stCnt`)
- `bal_list_remove_idx` (`blr_keep_stCnt`)
- `remove_storage_write` (`rsw_keep_stCnt`)
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Band6.KeepStCnt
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

variable {σ : Type}

/-! ## 1. `HeapFresh` transitions (`alloc`, `htab_new`, `lst_new`) -/

/-- A state `u` reached from `(s0, p0)` using only fresh heap allocations and writes outside `p0.Allocated`. -/
def HeapFresh (s0 : State σ) (p0 : Ptrs) (u : State σ) : Prop :=
  ∃ p, ptrsOf u = some p ∧ p.Ordered ∧ p0.Mono p ∧
    (∀ g, g ≠ gHeap → u.globals.lookup g = s0.globals.lookup g) ∧
    u.memaddrs = s0.memaddrs ∧ u.be = s0.be ∧
    MemSafe.ModifiesOnly (fun a => ¬ p0.Allocated a.toNat) s0.memory u.memory

theorem heapFresh_refl {s0 : State σ} {p0 : Ptrs} (hp : ptrsOf s0 = some p0) (hord : p0.Ordered) :
    HeapFresh s0 p0 s0 :=
  ⟨p0, hp, hord, ⟨le_rfl, le_rfl, le_rfl⟩, fun _ _ => rfl, rfl, rfl, fun _ _ => rfl⟩

theorem heapFresh_congr {s0 u u' : State σ} {p0 : Ptrs}
    (h1 : u'.memory = u.memory) (h2 : u'.globals = u.globals)
    (h3 : u'.memaddrs = u.memaddrs) (h4 : u'.be = u.be)
    (h : HeapFresh s0 p0 u) : HeapFresh s0 p0 u' := by
  obtain ⟨p, hp, hord, hm, hgl, hd, hbe, hmod⟩ := h
  exact ⟨p, (Frames.ptrsOf_congr h2).trans hp, hord, hm, fun g hg => by rw [h2]; exact hgl g hg,
    h3.trans hd, h4.trans hbe, fun a ha => by rw [h1]; exact hmod a ha⟩

theorem allocated_mono {p0 p1 : Ptrs} (hm : p0.Mono p1) {a : Nat} (ha : p0.Allocated a) :
    p1.Allocated a := by
  unfold Ptrs.Allocated at ha ⊢
  obtain ⟨m1, m2, m3⟩ := hm
  omega

theorem heapFresh_trans {s0 u t : State σ} {p0 p1 : Ptrs}
    (h1 : HeapFresh s0 p0 u) (hp1 : ptrsOf u = some p1) (h2 : HeapFresh u p1 t) :
    HeapFresh s0 p0 t := by
  obtain ⟨q1, hq1, _, hm1, hgl1, hd1, hbe1, hmod1⟩ := h1
  rw [hp1] at hq1; cases hq1
  obtain ⟨p2, hp2, hord2, hm2, hgl2, hd2, hbe2, hmod2⟩ := h2
  refine ⟨p2, hp2, hord2, ⟨le_trans hm1.1 hm2.1, le_trans hm1.2.1 hm2.2.1, le_trans hm2.2.2 hm1.2.2⟩,
    fun g hg => (hgl2 g hg).trans (hgl1 g hg), hd2.trans hd1, hbe2.trans hbe1, fun a ha => ?_⟩
  have hpa : p0.Allocated a.toNat := Classical.not_not.mp ha
  have hpa1 : p1.Allocated a.toNat := allocated_mono hm1 hpa
  exact (hmod2 a (fun h => h hpa1)).trans (hmod1 a ha)

theorem heapFresh_store {s0 u : State σ} {p0 : Ptrs}
    (h : HeapFresh s0 p0 u) {a w : BitVec 64} (hna : ¬ p0.Allocated a.toNat) :
    HeapFresh s0 p0 { u with memory := Spec.Inv.upd u.memory a w } := by
  obtain ⟨p, hp, hord, hm, hgl, hd, hbe, hmod⟩ := h
  refine ⟨p, (Frames.ptrsOf_congr rfl).trans hp, hord, hm, hgl, hd, hbe, fun b hb => ?_⟩
  have hne : b ≠ a := fun e => hb (e ▸ hna)
  show Spec.Inv.upd u.memory a w b = s0.memory b
  rw [Spec.Inv.upd_ne hne]
  exact hmod b hb

theorem heapFresh_G {Γ0 : Gam} {s0 u : State σ} {p0 : Ptrs}
    (hG0 : G guestC (guestHooksR (σ := σ)) Γ0 s0) (hp0 : ptrsOf s0 = some p0)
    (hf : HeapFresh s0 p0 u) : G guestC (guestHooksR (σ := σ)) Γ0 u := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hAG : MemSafe.Helpers.AllocGlobs guestC := fun g hg =>
    (hF.hAC g (by simp only [allocG, List.mem_cons, List.not_mem_nil, or_false]; exact hg)).symm
  obtain ⟨p, hp, hord, hm, hgl, hd, hbe, hmod⟩ := hf
  exact MemSafe.Helpers.G_alloc hF.hH hAG hG0 hp0 hp hord hm
    (fun g hg _ _ => hgl g hg) hd hbe hmod

theorem heapFresh_keepStCnt {Γ0 : Gam} {s0 u : State σ} {p0 : Ptrs}
    (hG0 : G guestC (guestHooksR (σ := σ)) Γ0 s0) (hp0 : ptrsOf s0 = some p0)
    (hf : HeapFresh s0 p0 u) : KeepStCnt s0 u := by
  obtain ⟨-, -, -, -, hgl, -, -, hmod⟩ := hf
  refine keepStCnt_of_below hG0 hp0 (hgl (nm "ws") (by decide)) fun a h1 h2 => ?_
  exact hmod a (fun h => h (Or.inl ⟨h1, h2⟩))

/-- `htab_new(kl, cap)` with `kl ≤ 2^16 ∧ cap ≤ 2^20` is `HeapFresh`. -/
theorem heapFresh_htab_new :
    FunSpec σ guestCtx (nm "htab_new") (fun vs s r t =>
      ∀ KL CP : BitVec 64, vs = [.val (.word KL), .val (.word CP)] →
        KL.toNat ≤ 2 ^ 16 → CP.toNat ≤ 2 ^ 20 →
        ∀ p, ptrsOf s = some p → p.Ordered →
        ∀ v, r = .returned v → HeapFresh s p t) := by
  refine FunSpec.mono ((Spec.Inv.funSpec_htab_new guestCtx_code).and (Frames.funSpec_dom _))
    fun vs s r t ⟨hN, hd, hbe⟩ => ?_
  intro KL CP hvs hKL hCP p hp hord v hv
  obtain ⟨H0, F0, S0, hH0, hF0, hS0, hpe⟩ := AllocImpl.ptrsOf_some hp
  have hph : p.hp = H0.toNat := by rw [hpe]
  have hpf : p.fp = F0.toNat := by rw [hpe]
  have hps : p.sp = S0.toNat := by rw [hpe]
  have hHle : H0.toNat ≤ MemSafe.heapEnd := by rw [← hph]; exact hord.2.1
  have hH8 : H0.toNat % 8 = 0 := by rw [← hph]; exact hord.2.2.2.2.2.1
  obtain ⟨-, -, -, -, H1, hH1, hle1, hEnd1, h81, -, hmod, hgl⟩ :=
    hN KL CP H0 hvs (AllocImpl.lookup_of_gword hH0) hHle hH8 hKL hCP v hv
  have hhpN : gHeap = hpN := rfl
  have hp1 : ptrsOf t = some ⟨H1.toNat, F0.toNat, S0.toNat⟩ := by
    unfold ptrsOf gword
    rw [hhpN, hH1, hgl _ (by decide), AllocImpl.lookup_of_gword hF0,
        hgl _ (by decide), AllocImpl.lookup_of_gword hS0]
  have hord' := hord
  simp only [Ptrs.Ordered, hpe] at hord'
  obtain ⟨o1, o2, o3, o4, o5, o6, o7, o8⟩ := hord'
  have hEnd1' : H1.toNat ≤ MemSafe.heapEnd := hEnd1
  have hord1 : (⟨H1.toNat, F0.toNat, S0.toNat⟩ : Ptrs).Ordered := by
    dsimp only [Ptrs.Ordered]
    exact ⟨by omega, hEnd1', o3, o4, o5, h81, o7, o8⟩
  have hm1 : p.Mono ⟨H1.toNat, F0.toNat, S0.toNat⟩ := by
    simp only [Ptrs.Mono, hpe]; exact ⟨hle1, le_rfl, le_rfl⟩
  refine ⟨⟨H1.toNat, F0.toNat, S0.toNat⟩, hp1, hord1, hm1, hgl, hd, hbe, fun a ha => ?_⟩
  refine hmod a fun hir => ha ?_
  unfold Spec.Inv.InR at hir
  simp only [Ptrs.Allocated, hpe]
  rintro (⟨_, hlt⟩ | ⟨h1, _⟩ | ⟨h1, _⟩) <;> omega

/-- `lst_new(esz, cap)` is `HeapFresh`. -/
theorem heapFresh_lst_new :
    FunSpec σ guestCtx (nm "lst_new") (fun vs s r t =>
      ∀ ESZ CAP : BitVec 64, vs = [.val (.word ESZ), .val (.word CAP)] →
        ∀ p, ptrsOf s = some p → p.Ordered →
        ∀ v, r = .returned v → HeapFresh s p t) := by
  intro vs body callee rs hl s0 hs0 hloc r hr ESZ CAP hvs p0 hp0 hord0 v hv
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, hAB, -, -, hA, hB⟩ := lookupCode_two code_lst_new (by decide) hl
  rw [hvs] at hAB
  simp only [List.cons.injEq, and_true] at hAB
  obtain ⟨rfl, rfl⟩ := hAB
  have hesz0 : s0.locals.lookup (nm "esz") = some (.val (.word ESZ)) := by rw [hloc]; exact hA
  have hcap0 : s0.locals.lookup (nm "cap") = some (.val (.word CAP)) := by rw [hloc]; exact hB
  have hQ_loc : ∀ (r : Option (PanSemResultExact 64)) t L,
      (∀ v, r = some (.returned v) → HeapFresh s0 p0 t) →
      (∀ v, r = some (.returned v) → HeapFresh s0 p0 { t with locals := L }) :=
    fun r t L h v' hv' => heapFresh_congr rfl rfl rfl rfl (h v' hv')
  have hH : Hoare σ guestCtx (fun u => u = s0) lnBody
      (fun r t => ∀ v, r = some (.returned v) → HeapFresh s0 p0 t) := by
    unfold lnBody
    refine Mpt.Leaves.hoare_decCallL
      ((allocSpec_alloc guestCtx_code).and (Frames.funSpec_dom _)) hQ_loc
      fun u _ hu vs' hvs' cal1 v1 st1 ⟨hAl1, hd1, hbe1⟩ _ _ => ?_
    rcases hu.symm with rfl
    rw [evs_cons (ev_cw _ 24) evs_nil] at hvs'
    cases hvs'
    have hpe0 : ptrsOf (callEntryStateHOLFinite s0 cal1) = some p0 :=
      (Frames.ptrsOf_congr rfl).trans hp0
    obtain ⟨hm1, hgl1, p1, hp1, hord1, hmo1, hret1⟩ :=
      hAl1 (by simp [Good]) (BitVec.ofNat 64 24) p0 rfl hpe0 hord0
    obtain ⟨L, rfl, _, hliveL, hnaL⟩ := hret1 _ rfl
    have h24 : (BitVec.ofNat 64 24).toNat = 24 := by decide
    rw [h24] at hliveL hnaL
    have hhe : MemSafe.heapEnd < 2 ^ 32 := by decide
    have hLhi : L.toNat + 24 ≤ MemSafe.heapEnd := le_trans hliveL.2 hord1.2.1
    set u1 := setVarHOLFinite (nm "l") (.val (.word L)) { st1 with locals := s0.locals } with hu1
    have hpu1 : ptrsOf u1 = some p1 := (Frames.ptrsOf_congr rfl).trans hp1
    have hhf1 : HeapFresh s0 p0 u1 :=
      ⟨p1, hpu1, hord1, hmo1, hgl1, hd1, hbe1, fun _ _ => hm1 ▸ rfl⟩
    refine Mpt.Leaves.hoare_decCallL
      ((allocSpec_alloc guestCtx_code).and (Frames.funSpec_dom _)) hQ_loc
      fun u _ hu vs' hvs' cal2 v2 st2 ⟨hAl2, hd2, hbe2⟩ _ _ => ?_
    rcases hu.symm with rfl
    have hesz1 : u1.locals.lookup (nm "esz") = some (.val (.word ESZ)) :=
      (lk_set_ne _ _ (by decide)).trans hesz0
    have hcap1 : u1.locals.lookup (nm "cap") = some (.val (.word CAP)) :=
      (lk_set_ne _ _ (by decide)).trans hcap0
    have hl1 : u1.locals.lookup (nm "l") = some (.val (.word L)) := lk_set_self _ _ _
    rw [evs_cons (ev_mul2 (lp_ev_lv hesz1) (lp_ev_lv hcap1)) evs_nil] at hvs'
    cases hvs'
    have hpe1 : ptrsOf (callEntryStateHOLFinite u1 cal2) = some p1 :=
      (Frames.ptrsOf_congr rfl).trans hpu1
    obtain ⟨hm2, hgl2, p2, hp2, hord2, hmo2, hret2⟩ :=
      hAl2 (by simp [Good]) (ESZ * CAP) p1 rfl hpe1 hord1
    obtain ⟨P, rfl, -, -, -⟩ := hret2 _ rfl
    set u2 := setVarHOLFinite (nm "p") (.val (.word P)) { st2 with locals := u1.locals } with hu2
    have hhf2 : HeapFresh s0 p0 u2 :=
      heapFresh_trans hhf1 hpu1 ⟨p2, (Frames.ptrsOf_congr rfl).trans hp2, hord2, hmo2, hgl2, hd2, hbe2,
        fun _ _ => hm2 ▸ rfl⟩
    have hl2 : u2.locals.lookup (nm "l") = some (.val (.word L)) :=
      (lk_set_ne _ _ (by decide)).trans hl1
    have hcap2 : u2.locals.lookup (nm "cap") = some (.val (.word CAP)) :=
      (lk_set_ne _ _ (by decide)).trans hcap1
    have hp2l : u2.locals.lookup (nm "p") = some (.val (.word P)) := lk_set_self _ _ _
    have hLk : ∀ k, k < 3 → ¬ p0.Allocated (L + BitVec.ofNat 64 (8 * k)).toNat := fun k hk => by
      have htn : (L + BitVec.ofNat 64 (8 * k)).toNat = L.toNat + 8 * k := by
        rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega), Nat.mod_eq_of_lt (by omega)]
      rw [htn]; exact hnaL _ (by omega) (by omega)
    -- 3 stores + return
    refine hoare_seq (R := fun r t => r = none ∧ HeapFresh s0 p0 t ∧
        t.locals.lookup (nm "l") = some (.val (.word L)) ∧
        t.locals.lookup (nm "cap") = some (.val (.word CAP))) ?_
      (fun _ _ _ hr _ h => absurd h.1 hr) ?_
    · refine Spec.Inv.hoare_store_w (fun _ => L + BitVec.ofNat 64 0) (fun _ => P) ?_ ?_ ?_
      · intro t _ ht w hw; rcases ht.symm with rfl
        rw [ev_add2 (lp_ev_lv hl2) (ev_cw _ 0)] at hw; cases hw; rfl
      · intro t _ ht w hw; rcases ht.symm with rfl
        rw [lp_ev_lv hp2l] at hw; cases hw; rfl
      · intro t _ ht; rcases ht.symm with rfl
        exact ⟨rfl, heapFresh_store hhf2 (hLk 0 (by omega)), hl2, hcap2⟩
    · refine hoare_seq (R := fun r t => r = none ∧ HeapFresh s0 p0 t ∧
          t.locals.lookup (nm "l") = some (.val (.word L)) ∧
          t.locals.lookup (nm "cap") = some (.val (.word CAP))) ?_
        (fun _ _ _ hr _ h => absurd h.1 hr) ?_
      · refine Spec.Inv.hoare_store_w (fun _ => L + BitVec.ofNat 64 8) (fun _ => BitVec.ofNat 64 0) ?_ ?_ ?_
        · rintro t _ ⟨_, _, hlt, _⟩ w hw
          rw [ev_add2 (lp_ev_lv hlt) (ev_cw _ 8)] at hw; cases hw; rfl
        · intro t _ _ w hw; rw [ev_cw] at hw; cases hw; rfl
        · rintro t _ ⟨_, hhf, hlt, hct⟩
          exact ⟨rfl, heapFresh_store hhf (hLk 1 (by omega)), hlt, hct⟩
      · refine hoare_seq (R := fun r t => r = none ∧ HeapFresh s0 p0 t) ?_
          (fun _ _ _ hr _ h => absurd h.1 hr) ?_
        · refine Spec.Inv.hoare_store_w (fun _ => L + BitVec.ofNat 64 16) (fun _ => CAP) ?_ ?_ ?_
          · rintro t _ ⟨_, _, hlt, _⟩ w hw
            rw [ev_add2 (lp_ev_lv hlt) (ev_cw _ 16)] at hw; cases hw; rfl
          · rintro t _ ⟨_, _, _, hct⟩ w hw
            rw [lp_ev_lv hct] at hw; cases hw; rfl
          · rintro t _ ⟨_, hhf, _, _⟩
            exact ⟨rfl, heapFresh_store hhf (hLk 2 (by omega))⟩
        · refine hoare_return fun t _ ⟨_, hhf⟩ _ _ _ _ =>
            heapFresh_congr rfl rfl rfl rfl hhf
  have hres := hH s0 hs0 rfl (by rw [hr, hv]; trivial)
  rw [hr, hv] at hres
  exact hres v rfl

/-! ## 2. `bal_ensure_account` -/

theorem ea_fresh_store {s0 : State σ} {p0 : Ptrs} {ADDR AD : BitVec 64}
    (hAD : ∀ c, AD.toNat ≤ c → c < AD.toNat + 40 → ¬ p0.Allocated c)
    (hADhi : AD.toNat + 40 ≤ MemSafe.heapEnd)
    (k : Nat) (hk : k < 5) (x : MlS) :
    Hoare σ guestCtx
      (fun u => HeapFresh s0 p0 u ∧
        u.locals.lookup (nm "addr") = some (.val (.word ADDR)) ∧
        u.locals.lookup (nm "ad") = some (.val (.word AD)) ∧
        ∃ w, u.locals.lookup x = some (.val (.word w)))
      (.store (.op .add [lv (nm "ad"), cw (8 * k)]) (lv x))
      (fun r t => r = none ∧ HeapFresh s0 p0 t ∧
        t.locals.lookup (nm "addr") = some (.val (.word ADDR)) ∧
        t.locals.lookup (nm "ad") = some (.val (.word AD)) ∧
        ∃ w, t.locals.lookup x = some (.val (.word w))) := by
  refine hoare_store fun u _ ⟨hhf, hla, hlad, w, hwx⟩ wa val mem hwa hval hmem => ?_
  rw [ev_add2 (lp_ev_lv hlad) (ev_cw _ (8 * k))] at hwa
  cases hwa
  rw [lp_ev_lv hwx] at hval
  cases hval
  have hfl : flattenHOL (ValueHOL.val (HolWordLab.word w)) = [HolWordLab.word w] := by simp [flattenHOL]
  rw [hfl] at hmem
  have hmod := (Helpers.stores_mod hmem).1
  have hhe : MemSafe.heapEnd < 2 ^ 32 := by decide
  have htn : (AD + BitVec.ofNat 64 (8 * k)).toNat = AD.toNat + 8 * k := by
    rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega), Nat.mod_eq_of_lt (by omega)]
  have hna : ¬ p0.Allocated (AD + BitVec.ofNat 64 (8 * k)).toNat := by
    rw [htn]; exact hAD _ (by omega) (by omega)
  obtain ⟨p, hp, hord, hm, hgl, hd, hbe, hmod0⟩ := hhf
  refine ⟨rfl, ⟨p, (Frames.ptrsOf_congr rfl).trans hp, hord, hm, hgl, hd, hbe, fun a ha => ?_⟩,
    hla, hlad, w, hwx⟩
  have hne : ∀ j < 1, a ≠ AD + BitVec.ofNat 64 (8 * k) + BitVec.ofNat 64 (8 * j) := by
    intro j hj heq
    have hj0 : j = 0 := by omega
    subst hj0
    simp at heq
    exact ha (heq ▸ hna)
  exact (hmod a (fun ⟨j, hj, h⟩ => hne j hj h)).trans (hmod0 a ha)

/-- `bal_ensure_account(addr)` preserves `stCnt`! -/
theorem ea_keep_stCnt :
    FunSpec σ guestCtx (nm "bal_ensure_account") (fun vs s r t =>
      ∀ Γ p, G guestC (guestHooksR (σ := σ)) Γ s → ptrsOf s = some p →
        EaPre vs s Γ → ∀ v, r = .returned v → KeepStCnt s t) := by
  intro vs body callee rs hl s0 hs0 hloc r hr Γ0 p0 hG0 hp0 hpre v hv
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, rfl, -, hA⟩ := lookupCode_one code_bal_ensure_account hl
  obtain ⟨ADDR, hvs, ⟨T0, hT0, hT0t, hbal⟩, hkey⟩ := hpre
  simp only [List.cons.injEq, and_true] at hvs
  subst hvs
  have hla0 : s0.locals.lookup (nm "addr") = some (.val (.word ADDR)) := by rw [hloc]; exact hA
  obtain ⟨q0, hq0, hord0, hL0, -⟩ := id hG0
  rw [hp0] at hq0; cases hq0
  have hQ_loc : ∀ (r : Option (PanSemResultExact 64)) t L,
      (∀ v, r = some (.returned v) → KeepStCnt s0 t) →
      (∀ v, r = some (.returned v) → KeepStCnt s0 { t with locals := L }) :=
    fun r t L h v' hv' => keepStCnt_congr rfl rfl rfl rfl (h v' hv')
  have hH : Hoare σ guestCtx (fun u => u = s0) eaBody
      (fun r t => ∀ v, r = some (.returned v) → KeepStCnt s0 t) := by
    unfold eaBody
    refine Mpt.Leaves.hoare_decCallL (funSpec_get_j (σ := σ) guestCtx_code) hQ_loc
      fun u _ hu vs' hvs' cal1 v1 st1 ⟨hm1, hgl1, hd1, hbe1, _⟩ _ _ => ?_
    rcases hu.symm with rfl
    have hgs1 : st1.globals = s0.globals := AllocImpl.hfm_ext (funext hgl1)
    set u1 := setVarHOLFinite (nm "m") v1 { st1 with locals := s0.locals } with hu1
    have hk1 : KeepStCnt s0 u1 := keepStCnt_of_mem_gw hm1 (by show st1.globals.lookup _ = _; rw [hgs1])
    refine hoare_seq (R := fun r t => (r = none ∧ t = u1) ∨
        ((∃ v', r = some (.returned v')) ∧ ∀ v', r = some (.returned v') → KeepStCnt s0 t)) ?_
      (fun r t _ hr _ h => by
        rcases h with ⟨h, -⟩ | ⟨-, hq⟩
        · exact absurd h hr
        · exact hq) ?_
    · refine hoare_ite ?_ ?_
      · refine hoare_return fun t _ ⟨ht, _⟩ _ _ => ?_
        rcases ht.symm with rfl
        exact Or.inr ⟨⟨_, rfl⟩, fun _ _ => keepStCnt_congr rfl rfl rfl rfl hk1⟩
      · refine hoare_skip fun t _ ⟨ht, _⟩ => Or.inl ⟨rfl, ht⟩
    · refine Mpt.Leaves.hoare_decCallL
        ((allocSpec_alloc guestCtx_code).and (Frames.funSpec_dom _)) hQ_loc
        fun u _ hu vs' hvs' cal2 v2 st2 ⟨hAl, hd2, hbe2⟩ _ _ => ?_
      rcases hu with ⟨-, hu⟩ | ⟨⟨_, hv'⟩, -⟩
      swap; · cases hv'
      rcases hu.symm with rfl
      rw [evs_cons (ev_cw _ 40) evs_nil] at hvs'
      cases hvs'
      have hpu1 : ptrsOf u1 = some p0 := (Frames.ptrsOf_congr hgs1).trans hp0
      have hpe1 : ptrsOf (callEntryStateHOLFinite u1 cal2) = some p0 :=
        (Frames.ptrsOf_congr rfl).trans hpu1
      obtain ⟨hm2, hgl2, p1, hp1, hord1, hmo1, hret2⟩ :=
        hAl (by simp [Good]) (BitVec.ofNat 64 40) p0 rfl hpe1 hord0
      obtain ⟨AD, rfl, _, hliveAD, hnaAD⟩ := hret2 _ rfl
      have h40 : (BitVec.ofNat 64 40).toNat = 40 := by decide
      rw [h40] at hliveAD hnaAD
      have hADhi : AD.toNat + 40 ≤ MemSafe.heapEnd := le_trans hliveAD.2 hord1.2.1
      set u2 := setVarHOLFinite (nm "ad") (.val (.word AD)) { st2 with locals := u1.locals } with hu2
      have hhf2 : HeapFresh s0 p0 u2 :=
        ⟨p1, (Frames.ptrsOf_congr rfl).trans hp1, hord1, hmo1,
         fun g hg => (hgl2 g hg).trans (by change st1.globals.lookup g = _; rw [hgs1]),
         hd2.trans hd1, hbe2.trans hbe1,
         fun _ _ => (hm2.trans hm1) ▸ rfl⟩
      have hla2 : u2.locals.lookup (nm "addr") = some (.val (.word ADDR)) :=
        (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans hla0)
      have hlad2 : u2.locals.lookup (nm "ad") = some (.val (.word AD)) := lk_set_self _ _ _
      -- Walk `eaTail`: 2 `htab_new`s + 3 `lst_new`s + 5 stores all preserve `HeapFresh s0 p0`!
      unfold eaTail
      -- 1. decCall t = htab_new(32, 8)
      refine Mpt.Leaves.hoare_decCallL heapFresh_htab_new hQ_loc
        fun s _ hs vs' hvs' cal v' st hSpec _ hsh => ?_
      rcases hs.symm with rfl
      obtain ⟨wt1, rfl⟩ := val_of_shape1 hsh
      rw [evs_cons (ev_cw _ 32) (evs_cons (ev_cw _ 8) evs_nil)] at hvs'
      cases hvs'
      obtain ⟨pu, hpu, hordu, _⟩ := id hhf2
      have hhf3 : HeapFresh s0 p0 (setVarHOLFinite (nm "t") (.val (.word wt1)) { st with locals := u2.locals }) :=
        heapFresh_congr rfl rfl rfl rfl
          (heapFresh_trans hhf2 hpu (hSpec _ _ rfl (by decide) (by decide) pu
            ((Frames.ptrsOf_congr rfl).trans hpu) hordu _ rfl))
      -- 2. store ad + 0, t
      refine hoare_seq (R := fun r t => r = none ∧ HeapFresh s0 p0 t ∧
          t.locals.lookup (nm "addr") = some (.val (.word ADDR)) ∧
          t.locals.lookup (nm "ad") = some (.val (.word AD)) ∧
          ∃ w, t.locals.lookup (nm "t") = some (.val (.word w))) ?_
        (fun _ _ _ hr _ h => absurd h.1 hr) ?_
      · refine hoare_pre (ea_fresh_store hnaAD hADhi 0 (by omega) (nm "t")) fun t _ ht => ?_
        rcases ht.symm with rfl
        exact ⟨hhf3, (lk_set_ne _ _ (by decide)).trans hla2, (lk_set_ne _ _ (by decide)).trans hlad2,
          wt1, lk_set_self _ _ _⟩
      -- 3. callA t = htab_new(32, 8)
      refine hoare_seq (R := fun r t => r = none ∧ HeapFresh s0 p0 t ∧
          t.locals.lookup (nm "addr") = some (.val (.word ADDR)) ∧
          t.locals.lookup (nm "ad") = some (.val (.word AD)) ∧
          ∃ w, t.locals.lookup (nm "t") = some (.val (.word w))) ?_
        (fun _ _ _ hr _ h => absurd h.1 hr) ?_
      · refine hoare_callA heapFresh_htab_new fun s _ ⟨_, hhf, hla, hlad, w0, hwt⟩ vs' hvs' cal v' st hSpec _ hval => ?_
        obtain ⟨wt2, rfl⟩ := valid_word hwt hval
        rw [evs_cons (ev_cw _ 32) (evs_cons (ev_cw _ 8) evs_nil)] at hvs'
        cases hvs'
        obtain ⟨pu, hpu, hordu, _⟩ := id hhf
        have hhf' := heapFresh_congr (u' := setKvarHOLFinite .local (nm "t") (.val (.word wt2)) { st with locals := s.locals })
          rfl rfl rfl rfl (heapFresh_trans hhf hpu (hSpec _ _ rfl (by decide) (by decide) pu
            ((Frames.ptrsOf_congr rfl).trans hpu) hordu _ rfl))
        exact ⟨rfl, hhf', (lk_set_ne _ _ (by decide)).trans hla, (lk_set_ne _ _ (by decide)).trans hlad,
          wt2, lk_set_self _ _ _⟩
      -- 4. store ad + 8, t
      refine hoare_seq (R := fun r t => r = none ∧ HeapFresh s0 p0 t ∧
          t.locals.lookup (nm "addr") = some (.val (.word ADDR)) ∧
          t.locals.lookup (nm "ad") = some (.val (.word AD)) ∧
          ∃ w, t.locals.lookup (nm "t") = some (.val (.word w))) ?_
        (fun _ _ _ hr _ h => absurd h.1 hr) ?_
      · exact hoare_pre (ea_fresh_store hnaAD hADhi 1 (by omega) (nm "t")) fun _ _ h => h.2
      -- 5. decCall l = lst_new(40, 4)
      refine Mpt.Leaves.hoare_decCallL heapFresh_lst_new hQ_loc
        fun s _ ⟨_, hhf, hla, hlad, _⟩ vs' hvs' cal v' st hSpec _ hsh => ?_
      obtain ⟨wl1, rfl⟩ := val_of_shape1 hsh
      rw [evs_cons (ev_cw _ 40) (evs_cons (ev_cw _ 4) evs_nil)] at hvs'
      cases hvs'
      obtain ⟨pu, hpu, hordu, _⟩ := id hhf
      have hhf4 : HeapFresh s0 p0 (setVarHOLFinite (nm "l") (.val (.word wl1)) { st with locals := s.locals }) :=
        heapFresh_congr rfl rfl rfl rfl
          (heapFresh_trans hhf hpu (hSpec _ _ rfl pu ((Frames.ptrsOf_congr rfl).trans hpu) hordu _ rfl))
      -- 6. store ad + 16, l
      refine hoare_seq (R := fun r t => r = none ∧ HeapFresh s0 p0 t ∧
          t.locals.lookup (nm "addr") = some (.val (.word ADDR)) ∧
          t.locals.lookup (nm "ad") = some (.val (.word AD)) ∧
          ∃ w, t.locals.lookup (nm "l") = some (.val (.word w))) ?_
        (fun _ _ _ hr _ h => absurd h.1 hr) ?_
      · refine hoare_pre (ea_fresh_store hnaAD hADhi 2 (by omega) (nm "l")) fun t _ ht => ?_
        rcases ht.symm with rfl
        exact ⟨hhf4, (lk_set_ne _ _ (by decide)).trans hla, (lk_set_ne _ _ (by decide)).trans hlad,
          wl1, lk_set_self _ _ _⟩
      -- 7. callA l = lst_new(16, 4)
      refine hoare_seq (R := fun r t => r = none ∧ HeapFresh s0 p0 t ∧
          t.locals.lookup (nm "addr") = some (.val (.word ADDR)) ∧
          t.locals.lookup (nm "ad") = some (.val (.word AD)) ∧
          ∃ w, t.locals.lookup (nm "l") = some (.val (.word w))) ?_
        (fun _ _ _ hr _ h => absurd h.1 hr) ?_
      · refine hoare_callA heapFresh_lst_new fun s _ ⟨_, hhf, hla, hlad, w0, hwl⟩ vs' hvs' cal v' st hSpec _ hval => ?_
        obtain ⟨wl2, rfl⟩ := valid_word hwl hval
        rw [evs_cons (ev_cw _ 16) (evs_cons (ev_cw _ 4) evs_nil)] at hvs'
        cases hvs'
        obtain ⟨pu, hpu, hordu, _⟩ := id hhf
        have hhf' := heapFresh_congr (u' := setKvarHOLFinite .local (nm "l") (.val (.word wl2)) { st with locals := s.locals })
          rfl rfl rfl rfl (heapFresh_trans hhf hpu (hSpec _ _ rfl pu ((Frames.ptrsOf_congr rfl).trans hpu) hordu _ rfl))
        exact ⟨rfl, hhf', (lk_set_ne _ _ (by decide)).trans hla, (lk_set_ne _ _ (by decide)).trans hlad,
          wl2, lk_set_self _ _ _⟩
      -- 8. store ad + 24, l
      refine hoare_seq (R := fun r t => r = none ∧ HeapFresh s0 p0 t ∧
          t.locals.lookup (nm "addr") = some (.val (.word ADDR)) ∧
          t.locals.lookup (nm "ad") = some (.val (.word AD)) ∧
          ∃ w, t.locals.lookup (nm "l") = some (.val (.word w))) ?_
        (fun _ _ _ hr _ h => absurd h.1 hr) ?_
      · exact hoare_pre (ea_fresh_store hnaAD hADhi 3 (by omega) (nm "l")) fun _ _ h => h.2
      -- 9. callA l = lst_new(24, 2)
      refine hoare_seq (R := fun r t => r = none ∧ HeapFresh s0 p0 t ∧
          t.locals.lookup (nm "addr") = some (.val (.word ADDR)) ∧
          t.locals.lookup (nm "ad") = some (.val (.word AD)) ∧
          ∃ w, t.locals.lookup (nm "l") = some (.val (.word w))) ?_
        (fun _ _ _ hr _ h => absurd h.1 hr) ?_
      · refine hoare_callA heapFresh_lst_new fun s _ ⟨_, hhf, hla, hlad, w0, hwl⟩ vs' hvs' cal v' st hSpec _ hval => ?_
        obtain ⟨wl3, rfl⟩ := valid_word hwl hval
        rw [evs_cons (ev_cw _ 24) (evs_cons (ev_cw _ 2) evs_nil)] at hvs'
        cases hvs'
        obtain ⟨pu, hpu, hordu, _⟩ := id hhf
        have hhf' := heapFresh_congr (u' := setKvarHOLFinite .local (nm "l") (.val (.word wl3)) { st with locals := s.locals })
          rfl rfl rfl rfl (heapFresh_trans hhf hpu (hSpec _ _ rfl pu ((Frames.ptrsOf_congr rfl).trans hpu) hordu _ rfl))
        exact ⟨rfl, hhf', (lk_set_ne _ _ (by decide)).trans hla, (lk_set_ne _ _ (by decide)).trans hlad,
          wl3, lk_set_self _ _ _⟩
      -- 10. store ad + 32, l
      refine hoare_seq (R := fun r t => r = none ∧ HeapFresh s0 p0 t ∧
          t.locals.lookup (nm "addr") = some (.val (.word ADDR)) ∧
          t.locals.lookup (nm "ad") = some (.val (.word AD)) ∧
          ∃ w, t.locals.lookup (nm "l") = some (.val (.word w))) ?_
        (fun _ _ _ hr _ h => absurd h.1 hr) ?_
      · exact hoare_pre (ea_fresh_store hnaAD hADhi 4 (by omega) (nm "l")) fun _ _ h => h.2
      -- 11. htab_set(bal_accounts, addr, ad); return ad
      refine hoare_seq (R := fun r t => r = none ∧ KeepStCnt s0 t) ?_
        (fun _ _ _ hr _ h => absurd h.1 hr) ?_
      · refine hoare_callD htab_set_keep_stCnt_keyOut ?_
        intro s _ ⟨_, hhf, hla, hlad, _⟩ vs' hvs' cal v' st hSpec _
        obtain ⟨pu, hpu, hordu, _, hgl, -, -, -⟩ := id hhf
        have hbal_s : s.globals.lookup (nm "bal_accounts") = some (.val (.word T0.base)) := by
          rw [hgl _ (by decide)]; exact AllocImpl.lookup_of_gword hbal
        obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs'
        obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
        obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
        rw [evs_nil] at hr3; cases hr3
        rw [show ev s gBal = some (.val (.word T0.base)) from ev_gv hbal_s] at ha1
        rw [lp_ev_lv hla] at ha2
        rw [lp_ev_lv hlad] at ha3
        cases ha1; cases ha2; cases ha3
        have hGs : G guestC (guestHooksR (σ := σ)) Γ0 s := heapFresh_G hG0 hp0 hhf
        have hGe : G guestC (guestHooksR (σ := σ)) Γ0 (callEntryStateHOLFinite s cal) :=
          Struct.G_congr (s := s) (Rec.foldOK_guestR (σ := σ)).hH rfl rfl rfl rfl hGs
        have hpe : ptrsOf (callEntryStateHOLFinite s cal) = some pu :=
          (Frames.ptrsOf_congr rfl).trans hpu
        obtain ⟨q', hq', hord', hLay', -, -, -, hW'⟩ := id hGe
        rw [hpe] at hq'; cases hq'
        have hko : hkOf T0.ty = .tab := by rw [hT0t]; exact hkOf_of_tab (by decide)
        have htw : tabW Γ0 (callEntryStateHOLFinite s cal) T0 :=
          htabHooks_guestR.get _ _ T0 hko (hW' T0 hT0)
        have hkout : MemSafe.HtabEntries.KeyOut (callEntryStateHOLFinite s cal) T0.base ADDR 20 pu.hp :=
          keyOut_of_srcKey hord' hLay' htw hko hT0t hkey
        have hkl20 : (hdr (callEntryStateHOLFinite s cal).memory T0.base 0).toNat = 20 := by
          rw [htw.2.2.2.2.2, hT0t]; decide
        rw [← hkl20] at hkout
        have hk_set : KeepStCnt s st :=
          keepStCnt_congr rfl rfl rfl rfl
            (hSpec Γ0 pu T0 ADDR AD rfl hGe hpe hT0 hko (by rw [hT0t]; decide) hkout v' rfl)
        exact ⟨rfl, keepStCnt_trans (heapFresh_keepStCnt hG0 hp0 hhf)
          (keepStCnt_congr rfl rfl rfl rfl hk_set)⟩
      · refine hoare_return fun t _ ⟨_, hk⟩ _ _ _ _ => keepStCnt_congr rfl rfl rfl rfl hk
  have hres := hH s0 hs0 rfl (by rw [hr, hv]; trivial)
  rw [hr, hv] at hres
  exact hres v rfl

/-! ## 3. `lst_push` -/

private theorem lstTy_ne_ws_ht {t : Nat} (ht : t ∈ lstTys) : t ≠ tWSR ∧ t ≠ tHTh32 := by
  simp only [lstTys, List.mem_cons, List.not_mem_nil, or_false] at ht
  rcases ht with rfl | rfl | rfl | rfl | rfl | rfl | rfl <;> exact ⟨by decide, by decide⟩

private theorem lstA_ne_ws_ht {t : Nat} (ht : IsLstA t) : t ≠ tWSR ∧ t ≠ tHTh32 := by
  rcases ht with rfl | rfl | rfl | rfl <;> exact ⟨by decide, by decide⟩

private theorem lst_cell_keep {Γ0 : Gam} {p0 : Ptrs} {s0 u : State σ} {L0 : Obj}
    (hG0 : G guestC (guestHooksR (σ := σ)) Γ0 s0) (hp0 : ptrsOf s0 = some p0)
    (hL0 : L0 ∈ Γ0) (hLt : L0.ty ∈ lstTys)
    (hk : KeepStCnt s0 u) {k : Nat} (hk3 : k < 3) (w : BitVec 64) :
    KeepStCnt s0 { u with memory := Spec.Inv.upd u.memory (L0.base + BitVec.ofNat 64 (8 * k)) w } := by
  obtain ⟨q0, hq0, hord0, hLay0, -⟩ := id hG0
  rw [hp0] at hq0; cases hq0
  have ⟨hW, hT⟩ := lstTy_ne_ws_ht hLt
  refine keepStCnt_step_mod hG0 hp0 hk hk.1
    (R := fun a => a = L0.base + BitVec.ofNat 64 (8 * k))
    (fun a ha => Spec.Inv.upd_ne ha) fun a _ _ _ ho heq => ?_
  have hsl : L0.HasSlot k := lst_slot hLay0 hL0 hLt hk3
  obtain ⟨-, hlo, hhi⟩ := cell_lay hord0 hLay0 hL0 hsl
  have hcel : L0.cell k = L0.base + BitVec.ofNat 64 (8 * k) := rfl
  rw [hcel] at hlo hhi
  exact not_in_other_obj hLay0 hL0 hW hT ho (heq ▸ ⟨hlo, hhi⟩)

/-- `lst_push(L0.base, lstE L0.ty)` preserves `stCnt`! -/
theorem lp_keep_stCnt :
    FunSpec σ guestCtx (nm "lst_push") (fun vs s r t =>
      ∀ Γ p L0, G guestC (guestHooksR (σ := σ)) Γ s → ptrsOf s = some p →
        L0 ∈ Γ → L0.ty ∈ lstTys →
        vs = [.val (.word L0.base), .val (.word (BitVec.ofNat 64 (lstE L0.ty)))] →
        ∀ v, r = .returned v → KeepStCnt s t) := by
  intro vs body callee rs hl s0 hs0 hloc r hr Γ0 p0 L0 hG0 hp0 hL0 hLt hvs v hv
  have hF := Rec.foldOK_guestR (σ := σ)
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, hAB, -, -, hA, hB⟩ := lookupCode_two code_lst_push (by decide) hl
  rw [hvs] at hAB
  simp only [List.cons.injEq, and_true] at hAB
  obtain ⟨rfl, rfl⟩ := hAB
  obtain ⟨q0, hq0, hord0, hLay0, -⟩ := id hG0
  rw [hp0] at hq0; cases hq0
  obtain ⟨hlo0, hnc0, hc00, harr0⟩ := lst_hook lstHooks_guestR hG0 hL0 hLt
  have hcap0 := lst_ecap lstHooks_guestR hG0 hL0 hLt
  obtain ⟨hE0, hE8, hE64⟩ := lstE_pos _ hLt
  have hse := hse32
  set E := lstE L0.ty with hEdef
  set N0 := lN s0.memory L0 with hN0
  set C0 := lC s0.memory L0 with hC0
  have hEn : (BitVec.ofNat 64 E).toNat = E := toNat_ofNat_small (by omega)
  have hEC : (BitVec.ofNat 64 E * C0).toNat = E * C0.toNat := by
    rw [toNat_mul_small (by rw [hEn]; omega), hEn]
  have hZ : (BitVec.ofNat 64 E * C0 * BitVec.ofNat 64 2).toNat = E * C0.toNat * 2 := by
    rw [toNat_mul_small (by rw [hEC, toNat_ofNat_small (by decide)]; omega), hEC,
      toNat_ofNat_small (by decide)]
  have hEN : (BitVec.ofNat 64 E * N0).toNat = E * N0.toNat := by
    have hENle : E * N0.toNat ≤ E * C0.toNat := Nat.mul_le_mul_left _ hnc0
    rw [toNat_mul_small (by rw [hEn]; omega), hEn]
  have hENle : E * N0.toNat ≤ E * C0.toNat * 2 := by
    have : E * N0.toNat ≤ E * C0.toNat := Nat.mul_le_mul_left _ hnc0
    omega
  have hl0 : s0.locals.lookup (nm "l") = some (.val (.word L0.base)) := by rw [hloc]; exact hA
  have he0 : s0.locals.lookup (nm "esz") = some (.val (.word (BitVec.ofNat 64 E))) := by rw [hloc]; exact hB
  have hQ_loc : ∀ (r : Option (PanSemResultExact 64)) t L,
      (∀ v, r = some (.returned v) → KeepStCnt s0 t) →
      (∀ v, r = some (.returned v) → KeepStCnt s0 { t with locals := L }) :=
    fun r t L h v' hv' => keepStCnt_congr rfl rfl rfl rfl (h v' hv')
  have hH : Hoare σ guestCtx (fun u => u = s0) lpBody
      (fun r t => ∀ v, r = some (.returned v) → KeepStCnt s0 t) := by
    unfold lpBody
    refine Mpt.Leaves.hoare_decL hQ_loc fun u _ hu v1 hv1 _ => ?_
    rcases hu.symm with rfl
    have hv1' := lp_ev_ld (ev_add2 (lp_ev_lv hl0) (ev_cw _ 8)) hv1
    subst hv1'
    refine Mpt.Leaves.hoare_decL hQ_loc fun u _ hu v2 hv2 _ => ?_
    rcases hu.symm with rfl
    have hl1 : (setVarHOLFinite (nm "n") (.val (.word N0)) s0).locals.lookup (nm "l") =
        some (.val (.word L0.base)) := (lk_set_ne _ _ (by decide)).trans hl0
    have hv2' := lp_ev_ld (ev_add2 (lp_ev_lv hl1) (ev_cw _ 16)) hv2
    subst hv2'
    set u0 := setVarHOLFinite (nm "cap") (.val (.word C0))
      (setVarHOLFinite (nm "n") (.val (.word N0)) s0) with hu0
    have hl_u0 : u0.locals.lookup (nm "l") = some (.val (.word L0.base)) :=
      (lk_set_ne _ _ (by decide)).trans hl1
    have he_u0 : u0.locals.lookup (nm "esz") = some (.val (.word (BitVec.ofNat 64 E))) :=
      (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans he0)
    have hn_u0 : u0.locals.lookup (nm "n") = some (.val (.word N0)) :=
      (lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _)
    have hc_u0 : u0.locals.lookup (nm "cap") = some (.val (.word C0)) := lk_set_self _ _ _
    refine hoare_seq (R := fun r t => r = none ∧ KeepStCnt s0 t ∧
        t.locals.lookup (nm "l") = some (.val (.word L0.base)) ∧
        t.locals.lookup (nm "n") = some (.val (.word N0))) ?_
      (fun _ _ _ hr _ h => absurd h.1 hr) ?_
    · refine hoare_ite ?_ ?_
      · -- `lpGrow`
        unfold lpGrow
        refine hoare_decCallS ((allocSpec_alloc guestCtx_code).and (Frames.funSpec_dom _))
          fun u _ ⟨hu, _⟩ vs' hvs' cal1 v' st1 ⟨hAl, hd1, hbe1⟩ _ _ => ?_
        rcases hu.symm with rfl
        change evs u0 _ = some vs' at hvs'
        rw [evs_cons (ev_mul2 (ev_mul2 (lp_ev_lv he_u0) (lp_ev_lv hc_u0)) (ev_cw _ 2)) evs_nil] at hvs'
        cases hvs'
        have hpe0 : ptrsOf (callEntryStateHOLFinite u0 cal1) = some p0 :=
          (Frames.ptrsOf_congr rfl).trans hp0
        obtain ⟨hm1, hgl1, p1, hp1, hord1, hmo1, hret1⟩ :=
          hAl (by simp [Good]) _ p0 rfl hpe0 hord0
        obtain ⟨np, rfl, hnp8, hlive_np, hna_np⟩ := hret1 _ rfl
        rw [hZ] at hlive_np hna_np
        have hnp_hi : np.toNat + E * C0.toNat * 2 ≤ MemSafe.heapEnd := le_trans hlive_np.2 hord1.2.1
        have hhe32 : MemSafe.heapEnd < 2 ^ 32 := by decide
        set w1 := setVarHOLFinite (nm "np") (.val (.word np)) { st1 with locals := u0.locals } with hw1
        have hk_w1 : KeepStCnt s0 w1 :=
          keepStCnt_of_mem_gw hm1 (hgl1 (nm "ws") (by decide))
        have hl_w1 : w1.locals.lookup (nm "l") = some (.val (.word L0.base)) :=
          (lk_set_ne _ _ (by decide)).trans hl_u0
        have he_w1 : w1.locals.lookup (nm "esz") = some (.val (.word (BitVec.ofNat 64 E))) :=
          (lk_set_ne _ _ (by decide)).trans he_u0
        have hn_w1 : w1.locals.lookup (nm "n") = some (.val (.word N0)) :=
          (lk_set_ne _ _ (by decide)).trans hn_u0
        have hc_w1 : w1.locals.lookup (nm "cap") = some (.val (.word C0)) :=
          (lk_set_ne _ _ (by decide)).trans hc_u0
        have hnp_w1 : w1.locals.lookup (nm "np") = some (.val (.word np)) := lk_set_self _ _ _
        refine hoare_post (Q := fun r t => r = none ∧ KeepStCnt s0 t ∧
            t.locals.lookup (nm "l") = some (.val (.word L0.base)) ∧
            t.locals.lookup (nm "n") = some (.val (.word N0))) ?_
          (fun r t _ _ ⟨hr, hk, hlt, hnt⟩ => ⟨hr, keepStCnt_congr rfl rfl rfl rfl hk,
            (lookup_resVarEq_ne _ _ (by decide)).trans hlt,
            (lookup_resVarEq_ne _ _ (by decide)).trans hnt⟩)
        -- `memcpy(np, lds(l+0), esz * n)`
        refine hoare_seq (R := fun r t => r = none ∧ KeepStCnt s0 t ∧
            t.locals.lookup (nm "l") = some (.val (.word L0.base)) ∧
            t.locals.lookup (nm "n") = some (.val (.word N0)) ∧
            t.locals.lookup (nm "cap") = some (.val (.word C0)) ∧
            t.locals.lookup (nm "np") = some (.val (.word np))) ?_
          (fun _ _ _ hr _ h => absurd h.1 hr) ?_
        · refine hoare_callD (Helpers.foot_memcpy guestCtx_code hF.hal) ?_
          intro s _ hs vs' hvs' cal2 v2 st2 hfm _
          rcases hs.symm with rfl
          obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs'
          obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
          obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
          rw [evs_nil] at hr3; cases hr3
          change ev w1 (lv (nm "np")) = some a1 at ha1
          change ev w1 (.panop .mul [lv (nm "esz"), lv (nm "n")]) = some a3 at ha3
          rw [lp_ev_lv hnp_w1] at ha1; cases ha1
          rw [ev_mul2 (lp_ev_lv he_w1) (lp_ev_lv hn_w1)] at ha3; cases ha3
          have hhe_se : MemSafe.heapEnd ≤ MemSafe.scratchEnd := by decide
          have hpre : Helpers.BufPre 0 2 [.val (.word np), a2, .val (.word (BitVec.ofNat 64 E * N0))] :=
            ⟨np, BitVec.ofNat 64 E * N0, rfl, rfl, Or.inr (by rw [hEN]; omega)⟩
          obtain ⟨hgl2, hmod2⟩ := hfm (by simp [Good]) hpre
          have hgw2 : st2.globals.lookup (nm "ws") = s0.globals.lookup (nm "ws") := by
            rw [hgl2]; exact hk_w1.1
          have hk2 : KeepStCnt s0 { st2 with locals := w1.locals } := by
            refine keepStCnt_step_mod hG0 hp0 hk_w1 hgw2 hmod2 fun a h1 h2 _ _ hbr => ?_
            obtain ⟨D', N', hD', hN', hov⟩ := hbr
            simp only [argW, MemSafe.wordOf, List.getElem?_cons_zero, List.getElem?_cons_succ,
              Option.some.injEq] at hD' hN'
            subst hD'; subst hN'
            rw [hEN] at hov
            obtain ⟨ha8, ha1, ha2⟩ := hov
            exact hna_np a.toNat (by omega) (by omega) (Or.inl ⟨h1, h2⟩)
          exact ⟨rfl, hk2, hl_w1, hn_w1, hc_w1, hnp_w1⟩
        · -- `st l + 0, np; st l + 16, cap * 2`
          refine hoare_seq (R := fun r t => r = none ∧ KeepStCnt s0 t ∧
              t.locals.lookup (nm "l") = some (.val (.word L0.base)) ∧
              t.locals.lookup (nm "n") = some (.val (.word N0)) ∧
              t.locals.lookup (nm "cap") = some (.val (.word C0))) ?_
            (fun _ _ _ hr _ h => absurd h.1 hr) ?_
          · refine Spec.Inv.hoare_store_w (fun _ => L0.base + BitVec.ofNat 64 0) (fun _ => np) ?_ ?_ ?_
            · rintro t _ ⟨_, _, hlt, _⟩ w hw
              rw [ev_add2 (lp_ev_lv hlt) (ev_cw _ 0)] at hw; cases hw; rfl
            · rintro t _ ⟨_, _, _, _, _, hnpt⟩ w hw
              rw [lp_ev_lv hnpt] at hw; cases hw; rfl
            · rintro t _ ⟨_, hk, hlt, hnt, hct, _⟩
              exact ⟨rfl, lst_cell_keep hG0 hp0 hL0 hLt hk (k := 0) (by omega) np, hlt, hnt, hct⟩
          · refine Spec.Inv.hoare_store_w (fun _ => L0.base + BitVec.ofNat 64 16)
              (fun _ => C0 * BitVec.ofNat 64 2) ?_ ?_ ?_
            · rintro t _ ⟨_, _, hlt, _⟩ w hw
              rw [ev_add2 (lp_ev_lv hlt) (ev_cw _ 16)] at hw; cases hw; rfl
            · rintro t _ ⟨_, _, _, _, hct⟩ w hw
              rw [ev_mul2 (lp_ev_lv hct) (ev_cw _ 2)] at hw; cases hw; rfl
            · rintro t _ ⟨_, hk, hlt, hnt, _⟩
              exact ⟨rfl, lst_cell_keep hG0 hp0 hL0 hLt hk (k := 2) (by omega) _, hlt, hnt⟩
      · refine hoare_skip fun t _ ⟨ht, _⟩ => ?_
        rcases ht.symm with rfl
        exact ⟨rfl, keepStCnt_refl s0, hl_u0, hn_u0⟩
    · -- `lpTail`: `st l + 8, n + 1; return ...`
      unfold lpTail
      refine hoare_seq (R := fun r t => r = none ∧ KeepStCnt s0 t) ?_
        (fun _ _ _ hr _ h => absurd h.1 hr) ?_
      · refine Spec.Inv.hoare_store_w (fun _ => L0.base + BitVec.ofNat 64 8)
          (fun _ => N0 + BitVec.ofNat 64 1) ?_ ?_ ?_
        · rintro t _ ⟨_, _, hlt, _⟩ w hw
          rw [ev_add2 (lp_ev_lv hlt) (ev_cw _ 8)] at hw; cases hw; rfl
        · rintro t _ ⟨_, _, _, hnt⟩ w hw
          rw [ev_add2 (lp_ev_lv hnt) (ev_cw _ 1)] at hw; cases hw; rfl
        · rintro t _ ⟨_, hk, _, _⟩
          exact ⟨rfl, lst_cell_keep hG0 hp0 hL0 hLt hk (k := 1) (by omega) _⟩
      · refine hoare_return fun t _ ⟨_, hk⟩ _ _ _ _ => keepStCnt_congr rfl rfl rfl rfl hk
  have hres := hH s0 hs0 rfl (by rw [hr, hv]; trivial)
  rw [hr, hv] at hres
  exact hres v rfl

/-! ## 4. `lst_upsert_idx` -/

/-- `lst_upsert_idx(L0.base, lstE L0.ty, idx)` preserves `stCnt`! -/
theorem lu_keep_stCnt :
    FunSpec σ guestCtx (nm "lst_upsert_idx") (fun vs s r t =>
      ∀ Γ p L0 IDX, G guestC (guestHooksR (σ := σ)) Γ s → ptrsOf s = some p →
        L0 ∈ Γ → L0.ty ∈ lstTys →
        vs = [.val (.word L0.base), .val (.word (BitVec.ofNat 64 (lstE L0.ty))), .val (.word IDX)] →
        ∀ v, r = .returned v → KeepStCnt s t) := by
  intro vs body callee rs hl s0 hs0 hloc r hr Γ0 p0 L0 IDX hG0 hp0 hL0 hLt hvs v hv
  have hF := Rec.foldOK_guestR (σ := σ)
  have hH_law := hF.hH
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, C, rfl, -, -, -, hA, hB, hC⟩ :=
    Spec.Inv.lookupCode_three_full code_lst_upsert_idx (by decide) (by decide) (by decide) hl
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl, rfl⟩ := hvs
  obtain ⟨q0, hq0, hord0, hLay0, -⟩ := id hG0
  rw [hp0] at hq0; cases hq0
  have hl0 : s0.locals.lookup (nm "l") = some (.val (.word L0.base)) := by rw [hloc]; exact hA
  have he0 : s0.locals.lookup (nm "esz") = some (.val (.word (BitVec.ofNat 64 (lstE L0.ty)))) := by
    rw [hloc]; exact hB
  have hx0 : s0.locals.lookup (nm "idx") = some (.val (.word IDX)) := by rw [hloc]; exact hC
  have hQ_loc : ∀ (r : Option (PanSemResultExact 64)) t L,
      (∀ v, r = some (.returned v) → KeepStCnt s0 t) →
      (∀ v, r = some (.returned v) → KeepStCnt s0 { t with locals := L }) :=
    fun r t L h v' hv' => keepStCnt_congr rfl rfl rfl rfl (h v' hv')
  have hH : Hoare σ guestCtx (fun u => u = s0) luBody
      (fun r t => ∀ v, r = some (.returned v) → KeepStCnt s0 t) := by
    unfold luBody
    refine Mpt.Leaves.hoare_decL hQ_loc fun u _ hu v1 hv1 _ => ?_
    rcases hu.symm with rfl
    refine Mpt.Leaves.hoare_decL hQ_loc fun u _ hu v2 hv2 _ => ?_
    rcases hu.symm with rfl
    refine Mpt.Leaves.hoare_decL hQ_loc fun u _ hu v3 hv3 _ => ?_
    rcases hu.symm with rfl
    set u0 := setVarHOLFinite (nm "i") v3
      (setVarHOLFinite (nm "p") v2 (setVarHOLFinite (nm "n") v1 s0)) with hu0
    have hl_u0 : u0.locals.lookup (nm "l") = some (.val (.word L0.base)) := by
      simp only [hu0, lk_set_ne _ _ (show nm "i" ≠ nm "l" by decide),
        lk_set_ne _ _ (show nm "p" ≠ nm "l" by decide), lk_set_ne _ _ (show nm "n" ≠ nm "l" by decide)]
      exact hl0
    have he_u0 : u0.locals.lookup (nm "esz") = some (.val (.word (BitVec.ofNat 64 (lstE L0.ty)))) := by
      simp only [hu0, lk_set_ne _ _ (show nm "i" ≠ nm "esz" by decide),
        lk_set_ne _ _ (show nm "p" ≠ nm "esz" by decide), lk_set_ne _ _ (show nm "n" ≠ nm "esz" by decide)]
      exact he0
    have hx_u0 : u0.locals.lookup (nm "idx") = some (.val (.word IDX)) := by
      simp only [hu0, lk_set_ne _ _ (show nm "i" ≠ nm "idx" by decide),
        lk_set_ne _ _ (show nm "p" ≠ nm "idx" by decide), lk_set_ne _ _ (show nm "n" ≠ nm "idx" by decide)]
      exact hx0
    let Inv : State σ → Prop := fun t =>
      t.memory = s0.memory ∧ t.globals = s0.globals ∧ t.memaddrs = s0.memaddrs ∧ t.be = s0.be ∧
      t.locals.lookup (nm "l") = some (.val (.word L0.base)) ∧
      t.locals.lookup (nm "esz") = some (.val (.word (BitVec.ofNat 64 (lstE L0.ty)))) ∧
      t.locals.lookup (nm "idx") = some (.val (.word IDX))
    refine hoare_seq (R := fun r t => (r = none ∧ Inv t) ∨
        ((∃ v', r = some (.returned v')) ∧ ∀ v', r = some (.returned v') → KeepStCnt s0 t)) ?_
      (fun r t _ hr _ h => by
        rcases h with ⟨h, -⟩ | ⟨-, hq⟩
        · exact absurd h hr
        · exact hq) ?_
    · -- `luLoop`: pure loop, zero stores!
      unfold luLoop
      refine hoare_pre (P := Inv) ?_ (fun t _ ht => by
        rcases ht.symm with rfl; exact ⟨rfl, rfl, rfl, rfl, hl_u0, he_u0, hx_u0⟩)
      refine hoare_while (I := Inv) (fun _ h => h) ?_ (fun t _ h _ => Or.inl ⟨rfl, h⟩)
      refine hoare_seq (R := fun r t => (r = none ∧ Inv t) ∨
          ((∃ v', r = some (.returned v')) ∧ ∀ v', r = some (.returned v') → KeepStCnt s0 t)) ?_
        (fun r t _ hr _ h => by
          rcases h with ⟨h, -⟩ | ⟨⟨v', hv'⟩, hq⟩
          · exact absurd h hr
          · subst hv'
            exact ⟨fun h' => (by cases h'), fun h' => (by cases h'), fun h' => (by cases h'),
              fun _ h' => by cases h'; exact Or.inr ⟨⟨v', rfl⟩, hq⟩⟩) ?_
      · refine hoare_ite ?_ ?_
        · refine hoare_return fun t _ ⟨⟨hI, _⟩, _⟩ _ _ =>
            Or.inr ⟨⟨_, rfl⟩, fun _ _ => keepStCnt_of_mem_gw hI.1
              (show t.globals.lookup (nm "ws") = s0.globals.lookup (nm "ws") by rw [hI.2.1])⟩
        · refine hoare_skip fun t _ ⟨⟨hI, _⟩, _⟩ => Or.inl ⟨rfl, hI⟩
      · refine hoare_assign fun t _ hR w _ _ => ?_
        rcases hR with ⟨-, hm, hg, hma, hbe, hlt, het, hxt⟩ | ⟨⟨_, hv'⟩, -⟩
        · refine ⟨fun _ => ⟨hm, hg, hma, hbe,
              (lk_set_ne _ _ (by decide)).trans hlt,
              (lk_set_ne _ _ (by decide)).trans het,
              (lk_set_ne _ _ (by decide)).trans hxt⟩,
            fun h' => (by cases h'), fun h' => (by cases h'), fun _ h' => (by cases h')⟩
        · cases hv'
    · -- `luTail`: `e := lst_push(l, esz); st e, idx; return e`
      unfold luTail
      refine Mpt.Leaves.hoare_decCallL
        ((sumSpec_lst_push hF guestHooksR_mono lstHooks_guestR).and lp_keep_stCnt) hQ_loc
        fun s _ hR vs' hvs' cal v' st ⟨hSum, hKp⟩ _ _ => ?_
      rcases hR with ⟨-, hm, hg, hma, hbe, hlt, het, hxt⟩ | ⟨⟨_, hv'⟩, -⟩
      swap; · cases hv'
      obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs'
      obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
      rw [evs_nil] at hr2; cases hr2
      rw [lp_ev_lv hlt] at ha1; rw [lp_ev_lv het] at ha2
      cases ha1; cases ha2
      have hGe : G guestC (guestHooksR (σ := σ)) Γ0 (callEntryStateHOLFinite s cal) :=
        Struct.G_congr (s := s0) hH_law hm hg hma hbe hG0
      have hpe : ptrsOf (callEntryStateHOLFinite s cal) = some p0 :=
        (Frames.ptrsOf_congr hg).trans hp0
      have hk1 : KeepStCnt s0 st :=
        keepStCnt_congr hm.symm hg.symm rfl rfl (hKp Γ0 p0 L0 hGe hpe hL0 hLt rfl v' rfl)
      obtain ⟨Γ1, q1, q2, hc, hpost⟩ := hSum (by simp [Good]) (by simp [Abortive]) Γ0 hGe
        ⟨p0, hpe, Inc.argsOK_any2⟩ ⟨L0, hL0, hLt, rfl⟩
      have hG1 := hc.2.2.2.2.2.1
      have hp1 := hc.2.1
      obtain ⟨L', hL', hL't, hL'b, hR1⟩ := hpost v' rfl
      have hLL : L' = L0 := by
        simp only [List.getElem?_cons_zero, Option.some.injEq, ValueHOL.val.injEq,
          HolWordLab.word.injEq] at hL'b
        exact base_eq (gamOK_of_layout hLay0) hL0 hL' hL'b.symm
      subst hLL
      obtain ⟨w, rfl, x, hx, hxtA, k, hxk, rfl, _⟩ := lpR_slotE hR1.1 hG1 hLt
      set u1 := setVarHOLFinite (nm "e") (.val (.word (x.cell k))) { st with locals := s.locals } with hu1
      have hG_u1 : G guestC (guestHooksR (σ := σ)) Γ1 u1 :=
        Struct.G_congr (s := st) hH_law rfl rfl rfl rfl hG1
      have hp_u1 : ptrsOf u1 = some q2 := (Frames.ptrsOf_congr rfl).trans hp1
      have hku1 : KeepStCnt s0 u1 := keepStCnt_congr rfl rfl rfl rfl hk1
      refine hoare_seq (R := fun r t => r = none ∧ KeepStCnt s0 t) ?_
        (fun _ _ _ hr _ h => absurd h.1 hr) ?_
      · refine Spec.Inv.hoare_store_w (fun _ => x.cell k) (fun _ => IDX) ?_ ?_ ?_
        · intro t _ ht w' hw'; rcases ht.symm with rfl
          rw [lp_ev_lv (lk_set_self _ _ _)] at hw'; cases hw'; rfl
        · intro t _ ht w' hw'; rcases ht.symm with rfl
          have hix_u1 : u1.locals.lookup (nm "idx") = some (.val (.word IDX)) :=
            (lk_set_ne _ _ (by decide)).trans hxt
          rw [lp_ev_lv hix_u1] at hw'; cases hw'; rfl
        · intro t _ ht; rcases ht.symm with rfl
          obtain ⟨q', hq', hord1, hLay1, -⟩ := id hG_u1
          rw [hp_u1] at hq'; cases hq'
          obtain ⟨-, hlo, hhi⟩ := cell_lay hord1 hLay1 hx hxk
          have ⟨hW, hT⟩ := lstA_ne_ws_ht hxtA
          have hk2 : KeepStCnt u1 { u1 with memory := Spec.Inv.upd u1.memory (x.cell k) IDX } :=
            keepStCnt_of_mod hG_u1 hp_u1 rfl (R := fun a => a = x.cell k)
              (fun a ha => Spec.Inv.upd_ne ha) fun a _ _ _ ho heq =>
              not_in_other_obj hLay1 hx hW hT ho (heq ▸ ⟨hlo, hhi⟩)
          exact ⟨rfl, keepStCnt_trans hku1 hk2⟩
      · refine hoare_return fun t _ ⟨_, hk⟩ _ _ _ _ => keepStCnt_congr rfl rfl rfl rfl hk
  have hres := hH s0 hs0 rfl (by rw [hr, hv]; trivial)
  rw [hr, hv] at hres
  exact hres v rfl

/-! ## 5. `add_storage_write` -/

/-- `add_storage_write(addr, slot, idx, new_value)` preserves `stCnt`! -/
theorem asw_keep_stCnt :
    FunSpec σ guestCtx (nm "add_storage_write") (fun vs s r t =>
      ∀ Γ p, G guestC (guestHooksR (σ := σ)) Γ s → ptrsOf s = some p →
        SwPre vs s Γ → ∀ v, r = .returned v → KeepStCnt s t) := by
  intro vs body callee rs hl s0 hs0 hloc r hr Γ0 p0 hG0 hp0 hpre v hv
  have hF := Rec.foldOK_guestR (σ := σ)
  have hH_law := hF.hH
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A', B', C', D', rfl, -, -, -, -, hA, hB, hC, hD⟩ :=
    Bn.lookupCode_four code_add_storage_write (by decide) hl
  obtain ⟨ADDR, SLOT, IDX, A, B, C, D, hvs, ⟨T0, hT0, hT0t, hbal⟩, hkey, hkey2⟩ := hpre
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl, rfl, rfl⟩ := hvs
  have hla0 : s0.locals.lookup (nm "addr") = some (.val (.word ADDR)) := by rw [hloc]; exact hA
  have hsl0 : s0.locals.lookup (nm "slot") = some (.val (.word SLOT)) := by rw [hloc]; exact hB
  have hix0 : s0.locals.lookup (nm "idx") = some (.val (.word IDX)) := by rw [hloc]; exact hC
  have hnv0 : s0.locals.lookup (nm "new_value") = some (wv [A, B, C, D]) := by rw [hloc]; exact hD
  have hQ_loc : ∀ (r : Option (PanSemResultExact 64)) t L,
      (∀ v, r = some (.returned v) → KeepStCnt s0 t) →
      (∀ v, r = some (.returned v) → KeepStCnt s0 { t with locals := L }) :=
    fun r t L h v' hv' => keepStCnt_congr rfl rfl rfl rfl (h v' hv')
  have hH : Hoare σ guestCtx (fun u => u = s0) swBody
      (fun r t => ∀ v, r = some (.returned v) → KeepStCnt s0 t) := by
    unfold swBody
    -- 1. `ad := bal_ensure_account(addr)`
    refine Mpt.Leaves.hoare_decCallL (sumSpec_bal_ensure_account.and ea_keep_stCnt) hQ_loc
      fun u _ hu vs' hvs' cal1 v1 st1 ⟨hSum1, hKp1⟩ _ _ => ?_
    rcases hu.symm with rfl
    rw [evs_cons (lp_ev_lv hla0) evs_nil] at hvs'; cases hvs'
    have hGe0 : G guestC (guestHooksR (σ := σ)) Γ0 (callEntryStateHOLFinite s0 cal1) :=
      Struct.G_congr (s := s0) hH_law rfl rfl rfl rfl hG0
    have hpe0 : ptrsOf (callEntryStateHOLFinite s0 cal1) = some p0 :=
      (Frames.ptrsOf_congr rfl).trans hp0
    have heaPre : EaPre [.val (.word ADDR)] (callEntryStateHOLFinite s0 cal1) Γ0 :=
      ⟨ADDR, rfl, ⟨T0, hT0, hT0t, hbal⟩, hkey⟩
    have hk1 : KeepStCnt s0 st1 :=
      keepStCnt_congr rfl rfl rfl rfl (hKp1 Γ0 p0 hGe0 hpe0 heaPre v1 rfl)
    obtain ⟨Γ1, q0, p1, hc1, hpost1⟩ := hSum1 (by simp [Good]) (by simp [Abortive]) Γ0 hGe0
      ⟨p0, hpe0, ⟨rfl, fun i pt _ hpt _ => by rcases i with _ | i <;> simp [eaSig] at hpt; subst hpt; trivial⟩⟩ heaPre
    obtain ⟨_, AD, rfl, oAD, hoAD, hoADb, hoADt⟩ := hpost1 v1 rfl
    have hG1 := hc1.2.2.2.2.2.1
    have hp1 := hc1.2.1
    have hkey2_1 : SrcKey Γ1 SLOT 32 tHTl32 := srcKey_ext hc1.2.2.2.1 hkey2
    set u1 := setVarHOLFinite (nm "ad") (.val (.word AD)) { st1 with locals := s0.locals } with hu1
    have hG_u1 : G guestC (guestHooksR (σ := σ)) Γ1 u1 := Struct.G_congr (s := st1) hH_law rfl rfl rfl rfl hG1
    have hp_u1 : ptrsOf u1 = some p1 := (Frames.ptrsOf_congr rfl).trans hp1
    have hk_u1 : KeepStCnt s0 u1 := keepStCnt_congr rfl rfl rfl rfl hk1
    have hsl1 : u1.locals.lookup (nm "slot") = some (.val (.word SLOT)) := (lk_set_ne _ _ (by decide)).trans hsl0
    have hix1 : u1.locals.lookup (nm "idx") = some (.val (.word IDX)) := (lk_set_ne _ _ (by decide)).trans hix0
    have hnv1 : u1.locals.lookup (nm "new_value") = some (wv [A, B, C, D]) := (lk_set_ne _ _ (by decide)).trans hnv0
    have hlad1 : u1.locals.lookup (nm "ad") = some (.val (.word AD)) := lk_set_self _ _ _
    -- 2. `t := lds(ad + 0)`
    unfold swRest
    refine Mpt.Leaves.hoare_decL hQ_loc fun u _ hu vt hvt _ => ?_
    rcases hu.symm with rfl
    have hvt' := lp_ev_ld (ev_add2 (lp_ev_lv hlad1) (ev_cw _ 0)) hvt
    subst hvt'
    obtain ⟨q1, hq1, hord1, hLay1, hFl1, -⟩ := id hG_u1
    rw [hp_u1] at hq1; cases hq1
    have hszAD : 8 * 0 + 8 ≤ oAD.size := by
      have := (hLay1.1 oAD hoAD).2.2.2.1; rw [hoADt] at this
      exact le_trans (by decide : 8 ≤ (guestC.ty tAD).minSz) this
    have hfitT := hFl1 oAD hoAD 0 hszAD
    rw [hoADt, show guestC.ty tAD = adTy from rfl, show adTy.slot 0 = .ptr tHTl32 by decide] at hfitT
    obtain ⟨T1, hT1, hT1b, hT1t⟩ := hfitT
    have hcel0 : oAD.cell 0 = AD + BitVec.ofNat 64 0 := by unfold Obj.cell; rw [hoADb]
    rw [hcel0] at hT1b
    rw [← hT1b]
    set u2 := setVarHOLFinite (nm "t") (.val (.word T1.base)) u1 with hu2
    -- 3. `m := htab_get(t, slot)`
    refine Mpt.Leaves.hoare_decCallL
      ((funSpec_get_j (σ := σ) guestCtx_code).and (funSpec_get_fits (σ := σ) (th := tHTl32) (by decide)))
      hQ_loc fun s _ hs vs' hvs' cal2 v2 st2 ⟨⟨hm2, hgl2, hd2, hbe2, _⟩, hFit2⟩ _ hsh2 => ?_
    rcases hs.symm with rfl
    obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs'
    obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
    rw [evs_nil] at hr2; cases hr2
    rw [lp_ev_lv (lk_set_self _ _ _)] at ha1
    rw [lp_ev_lv ((lk_set_ne _ _ (by decide)).trans hsl1)] at ha2
    cases ha1; cases ha2
    obtain ⟨ws, hws, rfl⟩ := eq_wv_of_shapeEq' (k := 2) (by
      have := (shapeEqHOL_eq_true _ _).mp hsh2; exact (shapeEqHOL_eq_true _ _).mpr this)
    match ws, hws with
    | [a2, b2], _ =>
    have hgs2 : st2.globals = u1.globals := AllocImpl.hfm_ext (funext hgl2)
    have hGe2 : G guestC (guestHooksR (σ := σ)) Γ1 (callEntryStateHOLFinite u2 cal2) :=
      Struct.G_congr (s := u1) hH_law rfl rfl rfl rfl hG_u1
    set u3 := setVarHOLFinite (nm "m") (wv [a2, b2]) { st2 with locals := u2.locals } with hu3
    have hG_u3 : G guestC (guestHooksR (σ := σ)) Γ1 u3 :=
      Struct.G_congr (s := u1) hH_law hm2 hgs2 hd2 hbe2 hG_u1
    have hp_u3 : ptrsOf u3 = some p1 := (Frames.ptrsOf_congr hgs2).trans hp_u1
    have hk_u3 : KeepStCnt s0 u3 :=
      keepStCnt_trans hk_u1 (keepStCnt_of_mem_gw hm2 (by show st2.globals.lookup _ = _; rw [hgs2]))
    -- 4. `l := 0`
    refine Mpt.Leaves.hoare_decL hQ_loc fun s _ hs v3 hv3 _ => ?_
    rcases hs.symm with rfl
    rw [ev_cw] at hv3; cases hv3
    set u4 := setVarHOLFinite (nm "l") (.val (.word (BitVec.ofNat 64 0))) u3 with hu4
    -- 5. `swIte; swUp`
    refine hoare_seq (R := fun r t => r = none ∧ KeepStCnt s0 t ∧
        t.locals.lookup (nm "idx") = some (.val (.word IDX)) ∧
        t.locals.lookup (nm "new_value") = some (wv [A, B, C, D]) ∧
        ∃ Γ p LB L, G guestC (guestHooksR (σ := σ)) Γ t ∧ ptrsOf t = some p ∧
          t.locals.lookup (nm "l") = some (.val (.word LB)) ∧
          L ∈ Γ ∧ L.base = LB ∧ L.ty = tLSTc) ?_
      (fun _ _ _ hr _ h => absurd h.1 hr) ?_
    · unfold swIte
      refine hoare_ite ?_ ?_
      · -- `swNew`: `l := lst_new(40, 2); htab_set(t, slot, l)`
        unfold swNew
        refine hoare_seq (R := fun r t => r = none ∧ KeepStCnt s0 t ∧
            t.locals.lookup (nm "slot") = some (.val (.word SLOT)) ∧
            t.locals.lookup (nm "idx") = some (.val (.word IDX)) ∧
            t.locals.lookup (nm "new_value") = some (wv [A, B, C, D]) ∧
            t.locals.lookup (nm "t") = some (.val (.word T1.base)) ∧
            ∃ Γ p LB L T1', G guestC (guestHooksR (σ := σ)) Γ t ∧ ptrsOf t = some p ∧
              t.locals.lookup (nm "l") = some (.val (.word LB)) ∧
              SrcKey Γ SLOT 32 tHTl32 ∧
              L ∈ Γ ∧ L.base = LB ∧ L.ty = tLSTc ∧
              T1' ∈ Γ ∧ T1'.base = T1.base ∧ T1'.ty = tHTl32) ?_
          (fun _ _ _ hr _ h => absurd h.1 hr) ?_
        · refine hoare_callA ((sa_of_csumm (lstNew_c2' (σ := σ))).and heapFresh_lst_new) ?_
          intro s _ ⟨hs, _⟩ vs' hvs' cal3 v3 st3 ⟨hSum3, hFr3⟩ _ hval3
          rcases hs.symm with rfl
          obtain ⟨LB, rfl⟩ := valid_word (lk_set_self _ _ _) hval3
          rw [evs_cons (ev_cw _ 40) (evs_cons (ev_cw _ 2) evs_nil)] at hvs'; cases hvs'
          have hGe3 : G guestC (guestHooksR (σ := σ)) Γ1 (callEntryStateHOLFinite u4 cal3) :=
            Struct.G_congr (s := u3) hH_law rfl rfl rfl rfl hG_u3
          have hpe3 : ptrsOf (callEntryStateHOLFinite u4 cal3) = some p1 :=
            (Frames.ptrsOf_congr rfl).trans hp_u3
          have hfr3 := hFr3 _ _ rfl p1 hpe3 hord1 _ rfl
          have hk3 : KeepStCnt u3 st3 :=
            keepStCnt_congr rfl rfl rfl rfl (heapFresh_keepStCnt hGe3 hpe3 hfr3)
          obtain ⟨Γ2, q2, p2, hc2, -⟩ := hSum3 (by simp [Good]) (by simp [Abortive]) Γ1 hGe3
            ⟨p1, hpe3, argsOK_eq2⟩ (fun c hc => by cases hc)
          have hret := hc2.2.2.2.2.2.2.2.2.2
          obtain ⟨L1, hL1, hL1b, hL1t⟩ := hret (.val (.word LB)) rfl 0 (.fits (.ptr tLSTc)) LB (by simp) (by simp [flattenHOL])
          obtain ⟨T1', hT1', hT1'b, hT1't, -⟩ := hc2.2.2.2.1 T1 hT1
          set u5 := setKvarHOLFinite .local (nm "l") (.val (.word LB)) { st3 with locals := u4.locals } with hu5
          have hK_u4 : ∀ x, nm "l" ≠ x → u5.locals.lookup x = u4.locals.lookup x :=
            fun x hx => lk_set_ne _ _ hx
          refine ⟨rfl, keepStCnt_trans hk_u3 (keepStCnt_congr rfl rfl rfl rfl hk3), ?_, ?_, ?_, ?_,
            Γ2, p2, LB, L1, T1', Struct.G_congr (s := st3) hH_law rfl rfl rfl rfl hc2.2.2.2.2.2.1,
            (Frames.ptrsOf_congr rfl).trans hc2.2.1, lk_set_self _ _ _,
            srcKey_ext hc2.2.2.2.1 hkey2_1, hL1, hL1b, hL1t, hT1', hT1'b, hT1't.trans hT1t⟩
          all_goals first
            | (rw [hK_u4 _ (by decide), hu4, lk_set_ne _ _ (by decide), hu3, lk_set_ne _ _ (by decide),
                hu2, lk_set_ne _ _ (by decide)]; assumption)
            | (rw [hK_u4 _ (by decide), hu4, lk_set_ne _ _ (by decide), hu3, lk_set_ne _ _ (by decide),
                hu2]; exact lk_set_self _ _ _)
        · -- `htab_set(t, slot, l)`
          refine hoare_callD
            ((sumSpec_htab_set_k hF guestHooksR_mono htabHooks_guestR (th := tHTl32) (by decide)).and
              htab_set_keep_stCnt_keyOut) ?_
          intro s _ ⟨_, hk, hsl, hix, hnv, ht, Γ2, p2, LB, L1, T1', hG2, hp2, hl, hkey2',
            hL1, hL1b, hL1t, hT1', hT1'b, hT1't⟩ vs' hvs' cal4 v4 st4 ⟨hSum4, hKp4⟩ _
          obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs'
          obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
          obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
          rw [evs_nil] at hr3; cases hr3
          rw [lp_ev_lv ht] at ha1; rw [lp_ev_lv hsl] at ha2; rw [lp_ev_lv hl] at ha3
          cases ha1; cases ha2; cases ha3
          have hGe4 : G guestC (guestHooksR (σ := σ)) Γ2 (callEntryStateHOLFinite s cal4) :=
            Struct.G_congr (s := s) hH_law rfl rfl rfl rfl hG2
          have hpe4 : ptrsOf (callEntryStateHOLFinite s cal4) = some p2 :=
            (Frames.ptrsOf_congr rfl).trans hp2
          obtain ⟨q4, hq4, hord4, hLay4, -, -, -, hW4⟩ := id hGe4
          rw [hpe4] at hq4; cases hq4
          have hko : hkOf T1'.ty = .tab := by rw [hT1't]; exact hkOf_of_tab (by decide)
          have htw : tabW Γ2 (callEntryStateHOLFinite s cal4) T1' :=
            htabHooks_guestR.get _ _ T1' hko (hW4 T1' hT1')
          have hkout : MemSafe.HtabEntries.KeyOut (callEntryStateHOLFinite s cal4) T1'.base SLOT 32 p2.hp :=
            keyOut_of_srcKey hord4 hLay4 htw hko hT1't hkey2'
          have hkl32 : (hdr (callEntryStateHOLFinite s cal4).memory T1'.base 0).toNat = 32 := by
            rw [htw.2.2.2.2.2, hT1't]; decide
          have hk4 : KeepStCnt s st4 :=
            keepStCnt_congr rfl rfl rfl rfl
              (hKp4 Γ2 p2 T1' SLOT LB (by rw [hT1'b]) hGe4 hpe4 hT1' hko
                (by rw [hT1't]; decide) (by rw [hkl32]; exact hkout) v4 rfl)
          have hargs4 : ArgsOK guestC Γ2 p2 (setSigK tHTl32).params
              [.val (.word T1.base), .val (.word SLOT), .val (.word LB)] :=
            argsOK3 ⟨_, rfl, T1', hT1', hT1'b, hT1't⟩ trivial (by
              rw [show valPT tHTl32 = .fits (.ptr tLSTc) by decide]; exact ⟨_, rfl, L1, hL1, hL1b, hL1t⟩)
          have hpre4 : SetPreK tHTl32 [.val (.word T1.base), .val (.word SLOT), .val (.word LB)]
              (callEntryStateHOLFinite s cal4) Γ2 :=
            ⟨_, SLOT, LB, rfl, p2, hpe4, by rw [← hT1'b]; exact hkout⟩
          obtain ⟨Γ3, q3, p3, hc3, -⟩ := hSum4 (by simp [Good]) (by simp [Abortive]) Γ2 hGe4
            ⟨p2, hpe4, hargs4⟩ hpre4
          obtain ⟨L2, hL2, hL2b, hL2t, -⟩ := hc3.2.2.2.1 L1 hL1
          exact ⟨rfl, keepStCnt_trans hk (keepStCnt_congr rfl rfl rfl rfl hk4), hix, hnv,
            Γ3, p3, LB, L2, Struct.G_congr (s := st4) hH_law rfl rfl rfl rfl hc3.2.2.2.2.2.1,
            (Frames.ptrsOf_congr rfl).trans hc3.2.1, hl, hL2, hL2b.trans hL1b, hL2t.trans hL1t⟩
      · -- `else`: `l := m.1`
        refine hoare_assign fun t _ ⟨ht, hfalse⟩ w hw _ => ?_
        rcases ht.symm with rfl
        have hm4 : u4.locals.lookup (nm "m") = some (wv [a2, b2]) :=
          (lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _)
        obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false hfalse
        rw [ev_rfield_wv (ws := [a2, b2]) (by rw [ev_lv]; exact hm4) (i := 0) (by simp)] at hx
        cases hx; rw [ev_cw] at hy; cases hy
        have ha2 : a2 ≠ 0 := fun h0 => by
          subst h0; simp [Flapjack.Compiler.Encoders.Asm.wordCmpHOL] at hxy
        rw [ev_rfield_wv (ws := [a2, b2]) (by rw [ev_lv]; exact hm4) (i := 1) (by simp)] at hw
        cases hw
        have hfit := hFit2 Γ1 hGe2 T1.base SLOT rfl ⟨T1, hT1, rfl, hT1t⟩ _ rfl a2 b2 rfl ha2
        rw [show valK tHTl32 = .ptr tLSTc by decide] at hfit
        obtain ⟨L, hL, hLb, hLt⟩ := hfit
        refine ⟨rfl, keepStCnt_congr rfl rfl rfl rfl hk_u3, ?_, ?_,
          Γ1, p1, b2, L, Struct.G_congr (s := u3) hH_law rfl rfl rfl rfl hG_u3,
          (Frames.ptrsOf_congr rfl).trans hp_u3, lk_set_self _ _ _, hL, hLb, hLt⟩
        · rw [lk_set_ne _ _ (by decide), hu4, lk_set_ne _ _ (by decide), hu3,
              lk_set_ne _ _ (by decide), hu2, lk_set_ne _ _ (by decide)]; exact hix1
        · rw [lk_set_ne _ _ (by decide), hu4, lk_set_ne _ _ (by decide), hu3,
              lk_set_ne _ _ (by decide), hu2, lk_set_ne _ _ (by decide)]; exact hnv1
    · -- `swUp`: `e := lst_upsert_idx(l, 40, idx); st (e + 8), new_value; return 0`
      unfold swUp
      refine Mpt.Leaves.hoare_decCallL
        ((sumSpec_lst_upsert_idx hF guestHooksR_mono lstHooks_guestR).and lu_keep_stCnt) hQ_loc
        fun s _ ⟨_, hk, hix, hnv, Γ, p, LB, L, hGs, hps, hl, hL, hLb, hLt⟩ vs' hvs' cal v' st
          ⟨hSum, hKp⟩ _ _ => ?_
      obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs'
      obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
      obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
      rw [evs_nil] at hr3; cases hr3
      rw [lp_ev_lv hl] at ha1; rw [ev_cw] at ha2; rw [lp_ev_lv hix] at ha3
      cases ha1; cases ha2; cases ha3
      have hE : lstE L.ty = 40 := by rw [hLt]; decide
      have hLl : L.ty ∈ lstTys := by rw [hLt]; decide
      have hGe : G guestC (guestHooksR (σ := σ)) Γ (callEntryStateHOLFinite s cal) :=
        Struct.G_congr (s := s) hH_law rfl rfl rfl rfl hGs
      have hpe : ptrsOf (callEntryStateHOLFinite s cal) = some p :=
        (Frames.ptrsOf_congr rfl).trans hps
      have hk_lu : KeepStCnt s st :=
        keepStCnt_congr rfl rfl rfl rfl
          (hKp Γ p L IDX hGe hpe hL hLl (by rw [hLb, hE]) v' rfl)
      obtain ⟨Γ', q1, p', hc, hpost⟩ := hSum (by simp [Good]) (by simp [Abortive]) Γ hGe
        ⟨p, hpe, argsOK_any3⟩ ⟨L, hL, by rw [hLt]; decide, IDX, by rw [hLb, hE]⟩
      obtain ⟨L', hL', -, hL'b, w, rfl, x, hx, hxt, k, hxk, rfl, hxe⟩ := hpost v' rfl
      obtain ⟨q', hq', -, hLay, -⟩ := id hGs
      rw [hps] at hq'; cases hq'
      have hLL : L = L' := by
        simp only [List.getElem?_cons_zero, Option.some.injEq, ValueHOL.val.injEq,
          HolWordLab.word.injEq] at hL'b
        exact base_eq (gamOK_of_layout hLay) hL' hL (hLb.trans hL'b)
      subst hLL
      rw [hE] at hxe
      set u6 := setVarHOLFinite (nm "e") (.val (.word (x.cell k))) { st with locals := s.locals } with hu6
      have hG6 : G guestC (guestHooksR (σ := σ)) Γ' u6 :=
        Struct.G_congr (s := st) hH_law rfl rfl rfl rfl hc.2.2.2.2.2.1
      have hp6 : ptrsOf u6 = some p' := (Frames.ptrsOf_congr rfl).trans hc.2.1
      have hk6 : KeepStCnt s0 u6 := keepStCnt_trans hk (keepStCnt_congr rfl rfl rfl rfl hk_lu)
      -- `.store (e + 8) new_value; return 0`
      refine hoare_seq (R := fun r t => r = none ∧ KeepStCnt s0 t) ?_
        (fun _ _ _ hr _ h => absurd h.1 hr) ?_
      · refine hoare_store fun t _ ht wa val mem hwa hval hmem => ?_
        rcases ht.symm with rfl
        rw [ev_add2 (lp_ev_lv (lk_set_self _ _ _)) (ev_cw _ 8)] at hwa; cases hwa
        rw [ev_lv, lk_set_ne _ _ (by decide)] at hval
        have hnv' : s.locals.lookup (nm "new_value") = some val := hval
        rw [hnv] at hnv'; cases hnv'
        have hcell : x.cell k + BitVec.ofNat 64 8 = x.cell (k + 1) := by
          simpa using cell_add x k 1
        rw [hcell] at hmem
        have hfl : flattenHOL (wv [A, B, C, D]) = [.word A, .word B, .word C, .word D] := by
          simp [wv, flattenHOL]
        rw [hfl] at hmem
        have hmod : MemSafe.ModifiesOnly (fun a => ∃ j < 4, a = x.cell (k + 1) + BitVec.ofNat 64 (8 * j))
            u6.memory mem := (Helpers.stores_mod hmem).1
        obtain ⟨q6, hq6, hord6, hLay6, -⟩ := id hG6
        rw [hp6] at hq6; cases hq6
        have ⟨hW, hT⟩ := lstA_ne_ws_ht (Or.inr (Or.inr (Or.inl hxt)))
        have hk7 : KeepStCnt u6 { u6 with memory := mem } := by
          refine keepStCnt_of_mod hG6 hp6 rfl hmod fun a _ _ _ ho ⟨j, hj, ha⟩ => ?_
          have hsl : x.HasSlot (k + 1 + j) := by unfold Obj.HasSlot; omega
          obtain ⟨-, hlo, hhi⟩ := cell_lay hord6 hLay6 hx hsl
          have hcj : x.cell (k + 1 + j) = x.cell (k + 1) + BitVec.ofNat 64 (8 * j) :=
            (Bal.cell_add x (k + 1) j).symm
          rw [hcj] at hlo hhi
          exact not_in_other_obj hLay6 hx hW hT ho (ha ▸ ⟨hlo, hhi⟩)
        exact ⟨rfl, keepStCnt_trans hk6 hk7⟩
      · refine hoare_return fun t _ ⟨_, hk'⟩ _ _ _ _ => keepStCnt_congr rfl rfl rfl rfl hk'
  have hres := hH s0 hs0 rfl (by rw [hr, hv]; trivial)
  rw [hr, hv] at hres
  exact hres v rfl

/-! ## 6. `bal_list_remove_idx` -/

/-- `bal_list_remove_idx(L0.base, lstE L0.ty, idx)` preserves `stCnt`! -/
theorem blr_keep_stCnt :
    FunSpec σ guestCtx (nm "bal_list_remove_idx") (fun vs s r t =>
      ∀ Γ p L0 IDX, G guestC (guestHooksR (σ := σ)) Γ s → ptrsOf s = some p →
        L0 ∈ Γ → L0.ty ∈ lstTys →
        vs = [.val (.word L0.base), .val (.word (BitVec.ofNat 64 (lstE L0.ty))), .val (.word IDX)] →
        ∀ v, r = .returned v → KeepStCnt s t) := by
  intro vs body callee rs hl s0 hs0 hloc r hr Γ0 p0 L0 IDX hG0 hp0 hL0 hLt hvs v hv
  have hF := Rec.foldOK_guestR (σ := σ)
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, C, rfl, -, -, -, hA, hB, hC⟩ :=
    Spec.Inv.lookupCode_three_full code_bal_list_remove_idx (by decide) (by decide) (by decide) hl
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl, rfl⟩ := hvs
  obtain ⟨q0, hq0, hord0, hLay0, -⟩ := id hG0
  rw [hp0] at hq0; cases hq0
  obtain ⟨hE0, hE8, hE64⟩ := lstE_pos _ hLt
  obtain ⟨x, hx, hxt, hxb, hxs, hnc, hhi⟩ := lst_arr lstHooks_guestR hG0 hL0 hLt
  have hN32 := lu_small lstHooks_guestR hG0 hL0 hLt
  have ⟨hxW, hxT⟩ := lstA_ne_ws_ht hxt
  have hl0 : s0.locals.lookup (nm "l") = some (.val (.word L0.base)) := by rw [hloc]; exact hA
  have he0 : s0.locals.lookup (nm "esz") = some (.val (.word (BitVec.ofNat 64 (lstE L0.ty)))) := by
    rw [hloc]; exact hB
  have hx0 : s0.locals.lookup (nm "idx") = some (.val (.word IDX)) := by rw [hloc]; exact hC
  have hQ_loc : ∀ (r : Option (PanSemResultExact 64)) t L,
      (∀ v, r = some (.returned v) → KeepStCnt s0 t) →
      (∀ v, r = some (.returned v) → KeepStCnt s0 { t with locals := L }) :=
    fun r t L h v' hv' => keepStCnt_congr rfl rfl rfl rfl (h v' hv')
  have hH : Hoare σ guestCtx (fun u => u = s0) rmBody
      (fun r t => ∀ v, r = some (.returned v) → KeepStCnt s0 t) := by
    unfold rmBody
    refine Mpt.Leaves.hoare_decL hQ_loc fun u _ hu v1 hv1 _ => ?_
    rcases hu.symm with rfl
    have hv1' := lp_ev_ld (ev_add2 (lp_ev_lv hl0) (ev_cw _ 8)) hv1
    subst hv1'
    refine Mpt.Leaves.hoare_decL hQ_loc fun u _ hu v2 hv2 _ => ?_
    rcases hu.symm with rfl
    have hl1 : (setVarHOLFinite (nm "n") (.val (.word (lN s0.memory L0))) s0).locals.lookup (nm "l") =
        some (.val (.word L0.base)) := (lk_set_ne _ _ (by decide)).trans hl0
    have hv2' := lp_ev_ld (ev_add2 (lp_ev_lv hl1) (ev_cw _ 0)) hv2
    subst hv2'
    refine Mpt.Leaves.hoare_decL hQ_loc fun u _ hu v3 hv3 _ => ?_
    rcases hu.symm with rfl
    rw [ev_cw] at hv3; cases hv3
    set u0 := setVarHOLFinite (nm "i") (.val (.word (BitVec.ofNat 64 0)))
      (setVarHOLFinite (nm "p") (.val (.word (lP s0.memory L0)))
        (setVarHOLFinite (nm "n") (.val (.word (lN s0.memory L0))) s0)) with hu0
    have hI0 : LuI s0 L0 IDX u0 := by
      refine ⟨rfl, rfl, rfl, rfl, ?_, ?_, ?_, ?_, ?_, _, lk_set_self _ _ _, by simp⟩
      · simp only [hu0, lk_set_ne _ _ (show nm "i" ≠ nm "l" by decide),
          lk_set_ne _ _ (show nm "p" ≠ nm "l" by decide), lk_set_ne _ _ (show nm "n" ≠ nm "l" by decide)]
        exact hl0
      · simp only [hu0, lk_set_ne _ _ (show nm "i" ≠ nm "esz" by decide),
          lk_set_ne _ _ (show nm "p" ≠ nm "esz" by decide), lk_set_ne _ _ (show nm "n" ≠ nm "esz" by decide)]
        exact he0
      · simp only [hu0, lk_set_ne _ _ (show nm "i" ≠ nm "idx" by decide),
          lk_set_ne _ _ (show nm "p" ≠ nm "idx" by decide), lk_set_ne _ _ (show nm "n" ≠ nm "idx" by decide)]
        exact hx0
      · simp only [hu0, lk_set_ne _ _ (show nm "i" ≠ nm "n" by decide),
          lk_set_ne _ _ (show nm "p" ≠ nm "n" by decide)]
        exact lk_set_self _ _ _
      · simp only [hu0, lk_set_ne _ _ (show nm "i" ≠ nm "p" by decide)]
        exact lk_set_self _ _ _
    refine hoare_seq (R := fun r t => (r = none ∧ LuI s0 L0 IDX t) ∨
        ((∃ v', r = some (.returned v')) ∧ ∀ v', r = some (.returned v') → KeepStCnt s0 t)) ?_
      (fun r t _ hr _ h => by
        rcases h with ⟨h, -⟩ | ⟨-, hq⟩
        · exact absurd h hr
        · exact hq) ?_
    · -- `rmLoop`
      unfold rmLoop
      refine hoare_pre ?_ (fun t _ ht => by rcases ht.symm with rfl; exact hI0)
      refine hoare_while (I := LuI s0 L0 IDX) (fun _ h => h) ?_ (fun t _ h _ => Or.inl ⟨rfl, h⟩)
      refine hoare_seq (R := fun r t => (r = none ∧ LuI s0 L0 IDX t ∧ ∃ I : BitVec 64,
            t.locals.lookup (nm "i") = some (.val (.word I)) ∧ I.toNat < (lN s0.memory L0).toNat) ∨
          ((∃ v', r = some (.returned v')) ∧ ∀ v', r = some (.returned v') → KeepStCnt s0 t)) ?_
        (fun r t _ hr _ h => by
          rcases h with ⟨h, -⟩ | ⟨⟨v', hv'⟩, hq⟩
          · exact absurd h hr
          · subst hv'
            exact ⟨fun h' => (by cases h'), fun h' => (by cases h'), fun h' => (by cases h'),
              fun _ h' => by cases h'; exact Or.inr ⟨⟨v', rfl⟩, hq⟩⟩) ?_
      · refine hoare_ite ?_ ?_
        · -- match branch: `rmCopy; rmStore` (returns immediately!)
          refine hoare_post (Q := fun r t => (∃ v', r = some (.returned v')) ∧
              ∀ v', r = some (.returned v') → KeepStCnt s0 t) ?_ (fun _ _ _ _ h => Or.inr h)
          refine hoare_seq (R := fun r t => r = none ∧ KeepStCnt s0 t ∧
              t.locals.lookup (nm "l") = some (.val (.word L0.base)) ∧
              t.locals.lookup (nm "n") = some (.val (.word (lN s0.memory L0)))) ?_
            (fun _ _ _ hr _ h => absurd h.1 hr) ?_
          · -- `rmCopy`
            unfold rmCopy
            refine hoare_ite ?_ ?_
            · refine hoare_callD (Helpers.foot_memcpy guestCtx_code hF.hal) ?_
              intro s _ ⟨⟨⟨⟨hm, hg, _, _, hl, hesz, _, hn, hpp, I, hi, hIN⟩, ⟨w', hw', hne'⟩⟩, _⟩, _⟩
                vs' hvs' cal v' st hfm _
              obtain ⟨a1', b1', ha1', hb1', hlt⟩ := cmp_true hw' hne'
              rw [lp_ev_lv hi] at ha1'; rw [lp_ev_lv hn] at hb1'
              cases ha1'; cases hb1'
              have hlt' : I.toNat < (lN s0.memory L0).toNat := (lt_signed (by omega) (by omega)).1 hlt
              obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs'
              obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
              obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
              rw [evs_nil] at hr3; cases hr3
              unfold luAddr at ha1
              rw [ev_add2 (lp_ev_lv hpp) (ev_mul2 (lp_ev_lv hi) (lp_ev_lv hesz))] at ha1; cases ha1
              rw [lp_ev_lv hesz] at ha3; cases ha3
              obtain ⟨h1, h2, h3⟩ := lst_elem hE8 hE0 hE64 hxs hhi (I := I)
                (cap := (lC s0.memory L0).toNat) (by omega)
              have hse := hse32
              have hcellN : (x.cell (I.toNat * (lstE L0.ty / 8))).toNat =
                  x.lo + 8 * (I.toNat * (lstE L0.ty / 8)) :=
                cellN (by unfold Obj.HasSlot at h1; unfold Obj.hi at hhi; simp only [Obj.lo]; omega)
              have hDlo : x.lo ≤ (lP s0.memory L0 + I * BitVec.ofNat 64 (lstE L0.ty)).toNat := by
                rw [← hxb, h3, hcellN]; omega
              have hDn : (lP s0.memory L0 + I * BitVec.ofNat 64 (lstE L0.ty)).toNat + lstE L0.ty ≤ x.hi := by
                rw [← hxb, h3, hcellN]; unfold Obj.hi Obj.lo; omega
              have hpre : Helpers.BufPre 0 2
                  [.val (.word (lP s0.memory L0 + I * BitVec.ofNat 64 (lstE L0.ty))), a2,
                   .val (.word (BitVec.ofNat 64 (lstE L0.ty)))] :=
                ⟨_, _, rfl, rfl, Or.inr (by rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]; omega)⟩
              obtain ⟨hgl, hmod⟩ := hfm (by simp [Good]) hpre
              have hgw : st.globals.lookup (nm "ws") = s0.globals.lookup (nm "ws") := by
                rw [hgl]; change s.globals.lookup (nm "ws") = _; rw [hg]
              have hk : KeepStCnt s0 { st with locals := s.locals } := by
                refine keepStCnt_step_mod hG0 hp0 (keepStCnt_of_mem_gw hm (by rw [hg])) hgw hmod
                  fun a _ _ _ ho hbr => ?_
                obtain ⟨D', N', hD', hN', hov⟩ := hbr
                simp only [argW, MemSafe.wordOf, List.getElem?_cons_zero, List.getElem?_cons_succ,
                  Option.some.injEq] at hD' hN'
                subst hD'; subst hN'
                rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)] at hov
                exact not_overlap_other_obj hLay0 hx hxW hxT hDlo hDn ho hov
              exact ⟨rfl, hk, hl, hn⟩
            · refine hoare_skip fun u _ ⟨⟨⟨⟨hm, hg, _, _, hl, _, _, hn, _⟩, _⟩, _⟩, _⟩ =>
                ⟨rfl, keepStCnt_of_mem_gw hm (by rw [hg]), hl, hn⟩
          · -- `rmStore`: `st (l + 8), n - 1; return 0`
            unfold rmStore
            refine hoare_seq (R := fun r t => r = none ∧ KeepStCnt s0 t) ?_
              (fun _ _ _ hr _ h => absurd h.1 hr) ?_
            · refine Spec.Inv.hoare_store_w (fun _ => L0.base + BitVec.ofNat 64 8)
                (fun _ => lN s0.memory L0 - BitVec.ofNat 64 1) ?_ ?_ ?_
              · rintro t _ ⟨_, _, hlt, _⟩ w hw
                rw [ev_add2 (lp_ev_lv hlt) (ev_cw _ 8)] at hw; cases hw; rfl
              · rintro t _ ⟨_, _, _, hnt⟩ w hw
                rw [ev_sub2 (lp_ev_lv hnt) (ev_cw _ 1)] at hw; cases hw; rfl
              · rintro t _ ⟨_, hk, _, _⟩
                exact ⟨rfl, lst_cell_keep hG0 hp0 hL0 hLt hk (k := 1) (by omega) _⟩
            · refine hoare_return fun t _ ⟨_, hk⟩ _ _ =>
                ⟨⟨_, rfl⟩, fun _ _ => keepStCnt_congr rfl rfl rfl rfl hk⟩
        · -- no match: skip
          refine hoare_skip fun t _ ⟨⟨hI, ⟨w', hw', hne'⟩⟩, _⟩ => ?_
          obtain ⟨hm, hg, hma, hbe, hl, hesz, hidx, hn, hpp, I, hi, hIN⟩ := hI
          obtain ⟨a1', b1', ha1', hb1', hlt⟩ := cmp_true hw' hne'
          rw [lp_ev_lv hi] at ha1'; rw [lp_ev_lv hn] at hb1'
          cases ha1'; cases hb1'
          exact Or.inl ⟨rfl, ⟨hm, hg, hma, hbe, hl, hesz, hidx, hn, hpp, I, hi, hIN⟩,
            I, hi, (lt_signed (by omega) (by omega)).1 hlt⟩
      · -- `i := i + 1`
        refine hoare_assign fun t _ hR w hw _ => ?_
        rcases hR with ⟨-, hI, I, hi, hlt⟩ | ⟨⟨_, hv'⟩, -⟩
        · obtain ⟨hm, hg, hma, hbe, hl, hesz, hidx, hn, hpp, I', hi', hIN⟩ := hI
          have hII : I = I' := by simpa using hi.symm.trans hi'
          subst hII
          rw [ev_add2 (lp_ev_lv hi') (ev_cw _ 1)] at hw; cases hw
          have h1 : (I + BitVec.ofNat 64 1).toNat = I.toNat + 1 := toNat_add1 (by omega)
          refine ⟨fun _ => ⟨hm, hg, hma, hbe,
              (lk_set_ne _ _ (by decide)).trans hl,
              (lk_set_ne _ _ (by decide)).trans hesz,
              (lk_set_ne _ _ (by decide)).trans hidx,
              (lk_set_ne _ _ (by decide)).trans hn,
              (lk_set_ne _ _ (by decide)).trans hpp,
              _, lk_set_self _ _ _, by rw [h1]; omega⟩,
            fun h' => (by cases h'), fun h' => (by cases h'), fun _ h' => (by cases h')⟩
        · cases hv'
    · refine hoare_return fun t _ h _ _ _ _ => ?_
      rcases h with ⟨-, hI⟩ | ⟨⟨_, hv'⟩, -⟩
      · exact keepStCnt_of_mem_gw hI.1 (show t.globals.lookup (nm "ws") = s0.globals.lookup (nm "ws") by rw [hI.2.1])
      · cases hv'
  have hres := hH s0 hs0 rfl (by rw [hr, hv]; trivial)
  rw [hr, hv] at hres
  exact hres v rfl

/-! ## 7. `remove_storage_write` -/

/-- `remove_storage_write(addr, slot, idx)` preserves `stCnt`! -/
theorem rsw_keep_stCnt :
    FunSpec σ guestCtx (nm "remove_storage_write") (fun vs s r t =>
      ∀ Γ p, G guestC (guestHooksR (σ := σ)) Γ s → ptrsOf s = some p →
        RsPre vs s Γ → ∀ v, r = .returned v → KeepStCnt s t) := by
  intro vs body callee rs hl s0 hs0 hloc r hr Γ0 p0 hG0 hp0 hpre v hv
  have hF := Rec.foldOK_guestR (σ := σ)
  have hH_law := hF.hH
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, C', rfl, -, -, -, hA, hB, hC⟩ :=
    Spec.lookupCode_three code_remove_storage_write (by decide) (by decide) (by decide) hl
  obtain ⟨ADDR, SLOT, IDX, hvs, ⟨T0, hT0, hT0t, hbal⟩⟩ := hpre
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl, rfl⟩ := hvs
  have hla0 : s0.locals.lookup (nm "addr") = some (.val (.word ADDR)) := by rw [hloc]; exact hA
  have hls0 : s0.locals.lookup (nm "slot") = some (.val (.word SLOT)) := by rw [hloc]; exact hB
  have hli0 : s0.locals.lookup (nm "idx") = some (.val (.word IDX)) := by rw [hloc]; exact hC
  have hbal' : s0.globals.lookup (nm "bal_accounts") = some (.val (.word T0.base)) :=
    AllocImpl.lookup_of_gword hbal
  have hQ_loc : ∀ (r : Option (PanSemResultExact 64)) t L,
      (∀ v, r = some (.returned v) → KeepStCnt s0 t) →
      (∀ v, r = some (.returned v) → KeepStCnt s0 { t with locals := L }) :=
    fun r t L h v' hv' => keepStCnt_congr rfl rfl rfl rfl (h v' hv')
  have hH : Hoare σ guestCtx (fun u => u = s0) rsBody
      (fun r t => ∀ v, r = some (.returned v) → KeepStCnt s0 t) := by
    unfold rsBody
    -- 1. `m := htab_get(bal_accounts, addr)`
    refine Mpt.Leaves.hoare_decCallL
      ((funSpec_get_j (σ := σ) guestCtx_code).and (funSpec_get_fits (σ := σ) (th := tHTd20) (by decide)))
      hQ_loc fun u _ hu vs' hvs' cal1 v1 st1 ⟨⟨hm1, hgl1, hd1, hbe1, _⟩, hFit1⟩ _ hsh1 => ?_
    rcases hu.symm with rfl
    obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs'
    obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
    rw [evs_nil] at hr2; cases hr2
    rw [show ev s0 gBal = some (.val (.word T0.base)) from ev_gv hbal'] at ha1
    rw [lp_ev_lv hla0] at ha2
    cases ha1; cases ha2
    obtain ⟨ws1, hws1, rfl⟩ := eq_wv_of_shapeEq' (k := 2) (by
      have := (shapeEqHOL_eq_true _ _).mp hsh1; exact (shapeEqHOL_eq_true _ _).mpr this)
    match ws1, hws1 with
    | [a, b], _ =>
    have hgs1 : st1.globals = s0.globals := AllocImpl.hfm_ext (funext hgl1)
    have hGe1 : G guestC (guestHooksR (σ := σ)) Γ0 (callEntryStateHOLFinite s0 cal1) :=
      Struct.G_congr (s := s0) hH_law rfl rfl rfl rfl hG0
    set u1 := setVarHOLFinite (nm "m") (wv [a, b]) { st1 with locals := s0.locals } with hu1
    have hG_u1 : G guestC (guestHooksR (σ := σ)) Γ0 u1 :=
      Struct.G_congr (s := s0) hH_law hm1 hgs1 hd1 hbe1 hG0
    have hp_u1 : ptrsOf u1 = some p0 := (Frames.ptrsOf_congr hgs1).trans hp0
    have hk_u1 : KeepStCnt s0 u1 := keepStCnt_of_mem_gw hm1 (by show st1.globals.lookup _ = _; rw [hgs1])
    have hm_u1 : u1.locals.lookup (nm "m") = some (wv [a, b]) := lk_set_self _ _ _
    refine hoare_seq (R := fun r t => (r = none ∧ t = u1 ∧ a ≠ 0) ∨
        ((∃ v', r = some (.returned v')) ∧ ∀ v', r = some (.returned v') → KeepStCnt s0 t)) ?_
      (fun r t _ hr _ h => by
        rcases h with ⟨h, -⟩ | ⟨-, hq⟩
        · exact absurd h hr
        · exact hq) ?_
    · refine hoare_ite ?_ ?_
      · refine hoare_return fun t _ ⟨ht, _⟩ _ _ => ?_
        rcases ht.symm with rfl
        exact Or.inr ⟨⟨_, rfl⟩, fun _ _ => keepStCnt_congr rfl rfl rfl rfl hk_u1⟩
      · refine hoare_skip fun t _ ⟨ht, hfalse⟩ => ?_
        rcases ht.symm with rfl
        obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false hfalse
        rw [ev_rfield_wv (ws := [a, b]) (by rw [ev_lv]; exact hm_u1) (i := 0) (by simp)] at hx
        cases hx; rw [ev_cw] at hy; cases hy
        exact Or.inl ⟨rfl, rfl, fun h0 => by subst h0; simp [Flapjack.Compiler.Encoders.Asm.wordCmpHOL] at hxy⟩
    · -- 2. `t := lds(m.1 + 0)`
      refine Mpt.Leaves.hoare_decL hQ_loc fun u _ hu vt hvt _ => ?_
      rcases hu with ⟨-, hu, ha0⟩ | ⟨⟨_, hv'⟩, -⟩
      swap; · cases hv'
      rcases hu.symm with rfl
      have hrf1 : ev u1 (.rfield 1 (lv (nm "m"))) = some (.val (.word b)) :=
        ev_rfield_wv (ws := [a, b]) (by rw [ev_lv]; exact hm_u1) (i := 1) (by simp)
      have hvt' := lp_ev_ld (ev_add2 hrf1 (ev_cw _ 0)) hvt
      subst hvt'
      have hfit1 := hFit1 Γ0 hGe1 T0.base ADDR rfl ⟨T0, hT0, rfl, hT0t⟩ _ rfl a b rfl ha0
      rw [show valK tHTd20 = .ptr tAD by decide] at hfit1
      obtain ⟨oAD, hoAD, hoADb, hoADt⟩ := hfit1
      obtain ⟨q1, hq1, _, hLay1, hFl1, -⟩ := id hG_u1
      rw [hp_u1] at hq1; cases hq1
      have hszAD : 8 * 0 + 8 ≤ oAD.size := by
        have := (hLay1.1 oAD hoAD).2.2.2.1; rw [hoADt] at this
        exact le_trans (by decide : 8 ≤ (guestC.ty tAD).minSz) this
      have hfitT := hFl1 oAD hoAD 0 hszAD
      rw [hoADt, show guestC.ty tAD = adTy from rfl, show adTy.slot 0 = .ptr tHTl32 by decide] at hfitT
      obtain ⟨T1, hT1, hT1b, hT1t⟩ := hfitT
      have hcel0 : oAD.cell 0 = b + BitVec.ofNat 64 0 := by unfold Obj.cell; rw [hoADb]
      rw [hcel0] at hT1b
      rw [← hT1b]
      set u2 := setVarHOLFinite (nm "t") (.val (.word T1.base)) u1 with hu2
      have hls2 : u2.locals.lookup (nm "slot") = some (.val (.word SLOT)) :=
        (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans hls0)
      have hli2 : u2.locals.lookup (nm "idx") = some (.val (.word IDX)) :=
        (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans hli0)
      have ht2 : u2.locals.lookup (nm "t") = some (.val (.word T1.base)) := lk_set_self _ _ _
      -- 3. `rsMid`: `sl := htab_get(t, slot)`
      unfold rsMid
      refine Mpt.Leaves.hoare_decCallL
        ((funSpec_get_j (σ := σ) guestCtx_code).and (funSpec_get_fits (σ := σ) (th := tHTl32) (by decide)))
        hQ_loc fun s _ hs vs' hvs' cal2 v2 st2 ⟨⟨hm2, hgl2, hd2, hbe2, _⟩, hFit2⟩ _ hsh2 => ?_
      rcases hs.symm with rfl
      obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs'
      obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
      rw [evs_nil] at hr2; cases hr2
      rw [lp_ev_lv ht2] at ha1; rw [lp_ev_lv hls2] at ha2
      cases ha1; cases ha2
      obtain ⟨ws2, hws2, rfl⟩ := eq_wv_of_shapeEq' (k := 2) (by
        have := (shapeEqHOL_eq_true _ _).mp hsh2; exact (shapeEqHOL_eq_true _ _).mpr this)
      match ws2, hws2 with
      | [a2, b2], _ =>
      have hgs2 : st2.globals = u1.globals := AllocImpl.hfm_ext (funext hgl2)
      have hGe2 : G guestC (guestHooksR (σ := σ)) Γ0 (callEntryStateHOLFinite u2 cal2) :=
        Struct.G_congr (s := u1) hH_law rfl rfl rfl rfl hG_u1
      set u3 := setVarHOLFinite (nm "sl") (wv [a2, b2]) { st2 with locals := u2.locals } with hu3
      have hG_u3 : G guestC (guestHooksR (σ := σ)) Γ0 u3 :=
        Struct.G_congr (s := u1) hH_law hm2 hgs2 hd2 hbe2 hG_u1
      have hp_u3 : ptrsOf u3 = some p0 := (Frames.ptrsOf_congr hgs2).trans hp_u1
      have hk_u3 : KeepStCnt s0 u3 :=
        keepStCnt_trans hk_u1 (keepStCnt_of_mem_gw hm2 (by show st2.globals.lookup _ = _; rw [hgs2]))
      have hsl_u3 : u3.locals.lookup (nm "sl") = some (wv [a2, b2]) := lk_set_self _ _ _
      refine hoare_seq (R := fun r t => (r = none ∧ t = u3 ∧ a2 ≠ 0) ∨
          ((∃ v', r = some (.returned v')) ∧ ∀ v', r = some (.returned v') → KeepStCnt s0 t)) ?_
        (fun r t _ hr _ h => by
          rcases h with ⟨h, -⟩ | ⟨-, hq⟩
          · exact absurd h hr
          · exact hq) ?_
      · refine hoare_ite ?_ ?_
        · refine hoare_return fun t _ ⟨ht, _⟩ _ _ => ?_
          rcases ht.symm with rfl
          exact Or.inr ⟨⟨_, rfl⟩, fun _ _ => keepStCnt_congr rfl rfl rfl rfl hk_u3⟩
        · refine hoare_skip fun t _ ⟨ht, hfalse⟩ => ?_
          rcases ht.symm with rfl
          obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false hfalse
          rw [ev_rfield_wv (ws := [a2, b2]) (by rw [ev_lv]; exact hsl_u3) (i := 0) (by simp)] at hx
          cases hx; rw [ev_cw] at hy; cases hy
          exact Or.inl ⟨rfl, rfl, fun h0 => by subst h0; simp [Flapjack.Compiler.Encoders.Asm.wordCmpHOL] at hxy⟩
      · -- 4. `rsTail`: `bal_list_remove_idx(sl.1, 40, idx); if lds(sl.1+8)==0 { htab_del(t, slot) }; return 0`
        unfold rsTail
        refine hoare_seq (R := fun r t => r = none ∧ KeepStCnt s0 t ∧
            t.locals.lookup (nm "t") = some (.val (.word T1.base)) ∧
            t.locals.lookup (nm "slot") = some (.val (.word SLOT)) ∧
            ∃ Γ1 p1 T1', G guestC (guestHooksR (σ := σ)) Γ1 t ∧ ptrsOf t = some p1 ∧
              T1' ∈ Γ1 ∧ T1'.base = T1.base ∧ T1'.ty = tHTl32) ?_
          (fun _ _ _ hr _ h => absurd h.1 hr) ?_
        · refine hoare_callD
            ((sumSpec_bal_list_remove_idx hF lstHooks_guestR).and blr_keep_stCnt) ?_
          intro s _ hR vs' hvs' cal3 v3 st3 ⟨hSum3, hKp3⟩ _
          rcases hR with ⟨-, hs, ha20⟩ | ⟨⟨_, hv'⟩, -⟩
          swap; · cases hv'
          rcases hs.symm with rfl
          have hfit2 := hFit2 Γ0 hGe2 T1.base SLOT rfl ⟨T1, hT1, rfl, hT1t⟩ _ rfl a2 b2 rfl ha20
          rw [show valK tHTl32 = .ptr tLSTc by decide] at hfit2
          obtain ⟨L, hL, hLb, hLt⟩ := hfit2
          obtain ⟨a1', r1', rfl, ha1', hr1'⟩ := evs_cons_inv hvs'
          obtain ⟨a2', r2', rfl, ha2', hr2'⟩ := evs_cons_inv hr1'
          obtain ⟨a3', r3', rfl, ha3', hr3'⟩ := evs_cons_inv hr2'
          rw [evs_nil] at hr3'; cases hr3'
          rw [ev_rfield_wv (ws := [a2, b2]) (by rw [ev_lv]; exact hsl_u3) (i := 1) (by simp)] at ha1'
          dsimp only [List.getElem_cons_succ, List.getElem_cons_zero] at ha1'
          rw [ev_cw] at ha2'
          have hli3 : u3.locals.lookup (nm "idx") = some (.val (.word IDX)) :=
            (lk_set_ne _ _ (by decide)).trans hli2
          rw [lp_ev_lv hli3] at ha3'
          cases ha1'; cases ha2'; cases ha3'
          have hE : lstE L.ty = 40 := by rw [hLt]; decide
          have hLl : L.ty ∈ lstTys := by rw [hLt]; decide
          have hGe3 : G guestC (guestHooksR (σ := σ)) Γ0 (callEntryStateHOLFinite u3 cal3) :=
            Struct.G_congr (s := u3) hH_law rfl rfl rfl rfl hG_u3
          have hpe3 : ptrsOf (callEntryStateHOLFinite u3 cal3) = some p0 :=
            (Frames.ptrsOf_congr rfl).trans hp_u3
          have hk3 : KeepStCnt u3 st3 :=
            keepStCnt_congr rfl rfl rfl rfl
              (hKp3 Γ0 p0 L IDX hGe3 hpe3 hL hLl (by rw [hLb, hE]) v3 rfl)
          obtain ⟨Γ1, q1, p1, hc1, -⟩ := hSum3 (by simp [Good]) (by simp [Abortive]) Γ0 hGe3
            ⟨p0, hpe3, argsOK_any3⟩ ⟨L, hL, by rw [hLt]; decide, IDX, by rw [hLb, hE]⟩
          obtain ⟨T1', hT1', hT1'b, hT1't, -⟩ := hc1.2.2.2.1 T1 hT1
          exact ⟨rfl, keepStCnt_trans hk_u3 (keepStCnt_congr rfl rfl rfl rfl hk3),
            (lk_set_ne _ _ (by decide)).trans ht2,
            (lk_set_ne _ _ (by decide)).trans hls2,
            Γ1, p1, T1', Struct.G_congr (s := st3) hH_law rfl rfl rfl rfl hc1.2.2.2.2.2.1,
            (Frames.ptrsOf_congr rfl).trans hc1.2.1, hT1', hT1'b, hT1't.trans hT1t⟩
        · refine hoare_seq (R := fun r t => r = none ∧ KeepStCnt s0 t) ?_
            (fun _ _ _ hr _ h => absurd h.1 hr) ?_
          · refine hoare_ite ?_ ?_
            · refine hoare_callD htab_del_keep_stCnt ?_
              intro s _ ⟨⟨_, hk, ht, hsl, Γ1, p1, T1', hG1, hp1, hT1', hT1'b, hT1't⟩, _⟩
                vs' hvs' cal4 v4 st4 hKp4 _
              obtain ⟨a1', r1', rfl, ha1', hr1'⟩ := evs_cons_inv hvs'
              obtain ⟨a2', r2', rfl, ha2', hr2'⟩ := evs_cons_inv hr1'
              rw [evs_nil] at hr2'; cases hr2'
              rw [lp_ev_lv ht] at ha1'; rw [lp_ev_lv hsl] at ha2'
              cases ha1'; cases ha2'
              have hGe4 : G guestC (guestHooksR (σ := σ)) Γ1 (callEntryStateHOLFinite s cal4) :=
                Struct.G_congr (s := s) hH_law rfl rfl rfl rfl hG1
              have hpe4 : ptrsOf (callEntryStateHOLFinite s cal4) = some p1 :=
                (Frames.ptrsOf_congr rfl).trans hp1
              have hko : hkOf T1'.ty = .tab := by rw [hT1't]; exact hkOf_of_tab (by decide)
              have hk4 : KeepStCnt s st4 :=
                keepStCnt_congr rfl rfl rfl rfl
                  (hKp4 Γ1 p1 T1' SLOT (by rw [hT1'b]) hGe4 hpe4 hT1' hko
                    (by rw [hT1't]; decide) v4 rfl)
              exact ⟨rfl, keepStCnt_trans hk (keepStCnt_congr rfl rfl rfl rfl hk4)⟩
            · refine hoare_skip fun t _ ⟨⟨_, hk, _⟩, _⟩ => ⟨rfl, hk⟩
          · refine hoare_return fun t _ ⟨_, hk⟩ _ _ _ _ => keepStCnt_congr rfl rfl rfl rfl hk
  have hres := hH s0 hs0 rfl (by rw [hr, hv]; trivial)
  rw [hr, hv] at hres
  exact hres v rfl

end InitECandidate.Solver.Band6.KeepStCnt
