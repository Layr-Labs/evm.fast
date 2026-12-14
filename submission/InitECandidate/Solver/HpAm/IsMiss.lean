import InitECandidate.Solver.HpAm.Core

/-!
# The `idx_start_storage` miss path grows the heap (`HpAm/IsMiss.lean`)

`is_miss_x` strengthens `MemSafe.Bal.is_miss`: from a tracked base `(s0, p0)`, every return of
`isMiss` (`get_pre_tx_storage`, `alloc(32)`, `isRecBody`) ends with the heap pointer at least `32`
above `p0.hp` (and inside the heap). The 32 bytes are the record `rec`, which `LSR` keeps as a
`Blk p0 rec 32` block up to the final `return`; the record local itself is pinned by a plain
locals-preservation triple.
-/

set_option maxRecDepth 100000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option linter.unusedSectionVars false
set_option linter.unusedVariables false

namespace InitECandidate.Solver.MemSafe.Bal
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.HtabEntries InitECandidate.Solver.MemSafe.Hooks
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe.Frames InitECandidate.Solver.MemSafe.Stor
open InitECandidate.Solver.HpAm (hpOf hpOf_of)

variable {σ : Type}

/-- `gdecCall` with the abnormal-result case knowing `Abn r`. -/
theorem gdecCallX {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs} {f : MlS} {sg : Sig} {rn : MlS} {sh : ShapeHOL}
    {k : ProgHOL 64}
    {Pre : List (ValueHOL 64) → State σ → Gam → Prop}
    {PW' : List (ValueHOL 64) → State σ → Gam → BitVec 64 → Prop}
    {Q : List (ValueHOL 64) → State σ → Gam → PanSemResultExact 64 → State σ → Gam → Prop}
    (hsum : SumSpecA σ guestCtx guestC (guestHooksR (σ := σ)) f sg Pre PW' Q)
    (hf : (balFns.map Prod.fst).contains f = true) (hsg : ∀ g ∈ guestC.PG, g ∉ sg.gw)
    {cs : List Cap} (hord0 : p0.Ordered) (hL0 : Layout guestC p0 Γ0)
    {args : List (ExpHOL 64)} {P : Gam → State σ → Prop}
    (hTP : ∀ Γ s, P Γ s → TrkC cs Γ0 s0 p0 Γ s)
    (hdata : ∀ Γ s, P Γ s → ∀ vs, evs s args = some vs → ∀ callee,
      (∃ p, ptrsOf s = some p ∧ ArgsOK guestC Γ p sg.params vs) ∧
      Pre vs (callEntryStateHOLFinite s callee) Γ ∧
      (∀ a, ArgCells sg.params vs a → WCell guestC Γ a ∨ ¬ p0.Allocated a.toNat ∨ cpw cs Γ0 s0 p0 a) ∧
      (∀ y, ProtCell guestC Γ y → PW' vs (callEntryStateHOLFinite s callee) Γ y → cpw cs Γ0 s0 p0 y))
    {X : Option (PanSemResultExact 64) → State σ → Prop}
    (hXl : ∀ r t L, X r t → X r { t with locals := L })
    (hXab : ∀ r t, Abortive r → X (some r) t)
    (hk : ∀ Γ s vs callee v Γ1 (st : State σ), P Γ s → evs s args = some vs → TrkC cs Γ0 s0 p0 Γ1 st →
      (∀ g ∈ bal4, st.globals.lookup g = s.globals.lookup g) →
      (∃ p p', ptrsOf s = some p ∧ ptrsOf st = some p' ∧ p.Mono p' ∧ Ext Γ Γ1 ∧ NewFresh Γ Γ1 p p') →
      Q vs (callEntryStateHOLFinite s callee) Γ (.returned v) st Γ1 →
      shapeEqHOL (shapeOfHOLExact v) sh = true →
      HoareG σ guestCtx (fun t => t = setVarHOLFinite rn v { st with locals := s.locals }) k X)
    (habn : ∀ Γ s r (st : State σ) Γ1, P Γ s → TrkC cs Γ0 s0 p0 Γ1 st →
      (∀ g ∈ bal4, st.globals.lookup g = s.globals.lookup g) → Abn r →
      X (some r) (emptyLocalsHOLFinite st)) :
    HoareG σ guestCtx (fun s => ∃ Γ, P Γ s) (.decCall rn sh f args k) X := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hH := hF.hH
  refine hoareG_decCall (FunSpec.and (sumRel_fun hsum) (FunSpec.and (Frames.funSpec_dom _)
    (funSpec_bal_gw4 hF.hX hf))) ?_ ?_
  · intro s hs ⟨Γ, hP⟩ vs hvs callee v st ⟨hS, ⟨hd, hbe⟩, hgw⟩ hst hsh
    obtain ⟨hargs, hpre, hArg, hPW⟩ := hdata Γ s hP vs hvs callee
    obtain ⟨Γ1, pp, pp', hc, hq, hT2⟩ := call_cs hH (hTP Γ s hP) hord0 hL0 (sg := sg) (Pre := Pre)
      (PW' := PW') (Q := Q) (vs := vs) (r := .returned v) (callee := callee) (st := st) hS
      (by simp [Good]) (by simp [Abortive]) hargs hpre hsg hArg hPW hd hbe
    exact hoareG_conseq (hk Γ s vs callee v Γ1 st hP hvs hT2 hgw ⟨pp, pp', (Frames.ptrsOf_congr rfl).symm.trans hc.1, hc.2.1, hc.2.2.1, hc.2.2.2.1, hc.2.2.2.2.1⟩ hq hsh) (fun s _ h => h)
      (fun r t _ _ hq' => hXl r t _ hq')
  · intro s hs ⟨Γ, hP⟩ vs hvs callee r st ⟨hS, ⟨hd, hbe⟩, hgw⟩ hst habn'
    by_cases hab : Abortive r
    · exact hXab r _ hab
    · obtain ⟨hargs, hpre, hArg, hPW⟩ := hdata Γ s hP vs hvs callee
      obtain ⟨Γ1, pp, pp', hc, hq, hT2⟩ := call_cs hH (hTP Γ s hP) hord0 hL0 (sg := sg) (Pre := Pre)
        (PW' := PW') (Q := Q) (vs := vs) (r := r) (callee := callee) (st := st) hS
        (abn_good habn') hab hargs hpre hsg hArg hPW hd hbe
      exact habn Γ s r st Γ1 hP hT2 hgw habn'

section hpx
variable {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs} {ADDR KEY KB TB : BitVec 64}

/-- `GQ4`, and every return grew the heap pointer by `32` from the base. -/
def RX (Γ0 : Gam) (s0 : State σ) (p0 : Ptrs) (r : Option (PanSemResultExact 64)) (t : State σ) : Prop :=
  GQ4 isc Γ0 s0 p0 r t ∧ ∀ v, r = some (.returned v) → p0.hp + 32 ≤ hpOf t ∧ hpOf t ≤ MemSafe.heapEnd

theorem rx_locals (r : Option (PanSemResultExact 64)) (t : State σ) (L : HolFiniteMapExact MlS (ValueHOL 64))
    (h : RX Γ0 s0 p0 r t) : RX Γ0 s0 p0 r { t with locals := L } :=
  ⟨gq4_locals (Rec.foldOK_guestR (σ := σ)).hH r t L h.1, h.2⟩

theorem rx_ab (r : PanSemResultExact 64) (t : State σ) (h : Abortive r) : RX Γ0 s0 p0 (some r) t :=
  ⟨gq4_ab isc (some r) t rfl h, fun v hv => by cases hv; simp [Abortive] at h⟩

theorem loc_callD {f : MlS} {args : List (ExpHOL 64)} {L0 : HolFiniteMapExact MlS (ValueHOL 64)} :
    Hoare σ guestCtx (fun s => s.locals = L0) (callD f args) (fun r t => r = none ∧ t.locals = L0) :=
  hoare_callD (funSpec_true _) fun s _ hs _ _ _ _ _ _ _ => ⟨rfl, hs⟩

theorem loc_store {a e : ExpHOL 64} {L0 : HolFiniteMapExact MlS (ValueHOL 64)} :
    Hoare σ guestCtx (fun s => s.locals = L0) (.store a e) (fun r t => r = none ∧ t.locals = L0) :=
  hoare_store fun s _ hs _ _ _ _ _ _ => ⟨rfl, hs⟩

theorem hseqX {L : Gam → State σ → Prop} {L0 : HolFiniteMapExact MlS (ValueHOL 64)} {a b : ProgHOL 64}
    (ha : HoareG σ guestCtx (fun s => ∃ Γ, PI isc Γ0 s0 p0 L Γ s) a (RR isc Γ0 s0 p0 L))
    (hl : Hoare σ guestCtx (fun s => s.locals = L0) a (fun r t => r = none ∧ t.locals = L0))
    (hb : HoareG σ guestCtx (fun s => (∃ Γ, PI isc Γ0 s0 p0 L Γ s) ∧ s.locals = L0) b (RX Γ0 s0 p0)) :
    HoareG σ guestCtx (fun s => (∃ Γ, PI isc Γ0 s0 p0 L Γ s) ∧ s.locals = L0) (.seq a b)
      (RX Γ0 s0 p0) := by
  refine hoareG_seq (R := fun r t => RR isc Γ0 s0 p0 L r t ∧ (Tracked r → r = none ∧ t.locals = L0))
    (fun s hs hp hg => ⟨ha s hs hp.1 hg, fun ht => hl s hs hp.2 ht⟩) ?_ ?_
  · intro r t _ hr _ ⟨hR, hT⟩
    refine ⟨?_, fun v hv => absurd (hT (by rw [hv]; trivial)).1 (by rw [hv]; simp)⟩
    rcases hR with ⟨h, -⟩ | ⟨-, hq⟩
    · exact absurd h hr
    · exact hq
  · refine hoareG_pre hb fun t _ ⟨hR, hT⟩ => ?_
    rcases hR with ⟨-, h⟩ | ⟨hr, -⟩
    · exact ⟨h, (hT trivial).2⟩
    · exact absurd rfl hr

theorem is_recbody_x (E : IsEnt Γ0 s0 p0 ADDR KB TB) {L0 : HolFiniteMapExact MlS (ValueHOL 64)}
    {Q : BitVec 64} (hL0 : L0.lookup (nm "rec") = some (.val (.word Q)))
    (hQ1 : heapBase ≤ Q.toNat) (hQ2 : Q.toNat + 32 ≤ MemSafe.heapEnd) :
    HoareG σ guestCtx (fun s => (∃ Γ, PI isc Γ0 s0 p0 (LSR ADDR KEY KB p0) Γ s) ∧ s.locals = L0)
      isRecBody (RX Γ0 s0 p0) := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  unfold isRecBody
  refine hseqX (is_store E) loc_store ?_
  refine hseqX (is_st E (L := LSR ADDR KEY KB p0) (fun _ _ h => h.1.1) isStable_LSR) loc_callD ?_
  refine hseqX (is_mcK E (L := LSR ADDR KEY KB p0) (fun _ _ h => h.1.1) isStable_LSR (o := 8) (n := 20)
    (lv (nm "addr")) (by omega) (by decide)) loc_callD ?_
  refine hseqX (is_mcK E (L := LSR ADDR KEY KB p0) (fun _ _ h => h.1.1) isStable_LSR (o := 28) (n := 32)
    (lv (nm "key")) (by omega) (by decide)) loc_callD ?_
  refine hseqX (is_set E) loc_callD ?_
  refine hoareG_return fun t _ ⟨⟨Γ, hIV, hL⟩, hloc⟩ v hv =>
    ⟨gq4_of_iv _ ⟨Struct.trk_congr hH hIV.1 rfl rfl rfl rfl, hIV.2⟩, fun v' _ => ?_⟩
  obtain ⟨-, REC, hrec, q, hq, -, -, hc⟩ := hL
  rw [hloc, hL0] at hrec
  cases hrec
  have hpe : hpOf (emptyLocalsHOLFinite t) = q.hp :=
    hpOf_of ((Frames.ptrsOf_congr rfl).trans hq)
  obtain ⟨-, -, hal⟩ := hc (Q.toNat + 31) (by omega) (by omega)
  obtain ⟨-, hna0, -⟩ := hc Q.toNat le_rfl (by omega)
  obtain ⟨q', hq', hord', -⟩ := Struct.trk_G hIV.1
  rw [hq] at hq'
  cases hq'
  obtain ⟨-, h2, h3, h4, -⟩ := hord'
  unfold Ptrs.Allocated at hna0 hal
  rw [hpe]
  refine ⟨?_, h2⟩
  omega

theorem is_alloc_x (E : IsEnt Γ0 s0 p0 ADDR KB TB) :
    HoareG σ guestCtx (fun s => ∃ Γ, PI isc Γ0 s0 p0 (LSV ADDR KEY KB) Γ s)
      (.decCall (nm "rec") .one (nm "alloc") [cw 32] isRecBody) (RX Γ0 s0 p0) := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hH := hF.hH
  have hA : Struct.AllocG guestC := ⟨fun g hg => (hF.hAC g hg).1, fun g hg => (hF.hAC g hg).2⟩
  have hne : NoExc σ guestCtx (nm "alloc") := noExc_htabX hF.hX _ (by decide)
  refine hoareG_decCall (FunSpec.and (FunSpec.and (allocSpec_alloc hF.hX) hne) (FunSpec.and (Frames.funSpec_dom _)
    (funSpec_bal_gw4 hF.hX (f := nm "alloc") (by decide_cbv)))) ?_ ?_
  · intro s hs ⟨Γ, hIV, hLV⟩ vs hvs callee v st ⟨⟨hAl, hne'⟩, ⟨hd, hbe⟩, hgw⟩ hst hsh
    rw [evs_cons (ev_cw _ 32) evs_nil] at hvs
    cases hvs
    obtain ⟨pT, hpT, hmT, hxT, hnfT, hGT, -⟩ := id hIV.1
    obtain ⟨qT, hqT, hordT, hLayT, -⟩ := hGT
    rw [hpT] at hqT
    cases hqT
    have hpe : ptrsOf (callEntryStateHOLFinite s callee) = some pT := (Frames.ptrsOf_congr rfl).trans hpT
    obtain ⟨hm', hgl', p1, hp1, hord1, hmo1, hret⟩ := hAl (by simp [Good]) _ pT rfl hpe hordT
    obtain ⟨q, rfl, hq8, hlive, hna⟩ := hret _ rfl
    have h32 : (BitVec.ofNat 64 32).toNat = 32 := by decide
    rw [h32] at hlive hna
    have hT2 := Struct.trk_alloc hH hA hIV.1 rfl rfl hpe hm' hgl' hp1 hord1 hmo1 hd hbe
    refine hoareG_conseq (P := fun t => t = setVarHOLFinite (nm "rec") (.val (.word q)) { st with locals := s.locals })
      ?_ (fun s _ h => h) (fun r t _ _ hq => rx_locals r t _ hq)
    have hQ2 : q.toNat + 32 ≤ MemSafe.heapEnd := le_trans hlive.2 hord1.2.1
    refine hoareG_pre (is_recbody_x E (KEY := KEY)
      (L0 := (setVarHOLFinite (nm "rec") (.val (.word q)) { st with locals := s.locals }).locals)
      (lk_set_self _ _ _) hlive.1 hQ2) (fun t _ ht => ?_)
    subst ht
    have hnw : q.toNat + 32 < 2 ^ 64 := by
      have h1 := hlive.1
      have h2 := hlive.2
      have := alloc_lt hord1 (show p1.Allocated (q.toNat + 31) by unfold Ptrs.Allocated; left; omega)
      have : scratchEnd < 2 ^ 64 := by decide
      omega
    obtain ⟨⟨hla, hlk, hkb⟩, a, b, c, d, hv0⟩ := hLV
    refine ⟨⟨Γ, ⟨Struct.trk_congr hH hT2 rfl rfl rfl rfl, fun g hg => by
        show st.globals.lookup g = _
        rw [hgw g hg]; exact hIV.2 g hg⟩, ⟨⟨?_, ?_, ?_⟩, a, b, c, d, ?_⟩, q, lk_set_self _ _ _, p1, ?_, hq8, hnw, ?_⟩, rfl⟩
    · exact (lk_set_ne _ _ (by decide)).trans hla
    · exact (lk_set_ne _ _ (by decide)).trans hlk
    · exact (lk_set_ne _ _ (by decide)).trans hkb
    · exact (lk_set_ne _ _ (by decide)).trans hv0
    · exact (Frames.ptrsOf_congr rfl).trans hp1
    · intro c h1 h2
      refine ⟨fun hio => hna c h1 h2 (Helpers.allocated_of_inObj hLayT hio), fun h0 => hna c h1 h2 (alloc_mono hmT h0), ?_⟩
      have h1' := hlive.1
      have h2' := hlive.2
      unfold Ptrs.Allocated
      left
      omega
  · intro s hs ⟨Γ, hIV, hLV⟩ vs hvs callee r st ⟨⟨hAl, hne'⟩, ⟨hd, hbe⟩, hgw⟩ hst habn
    refine ⟨?_, fun v hv => by cases hv; simp [Abn] at habn⟩
    rcases hne' (abn_good habn) with ⟨v, hv⟩ | hab
    · exact absurd hv (Struct.abn_ne_ret habn v)
    · intro rr hrr hna
      cases hrr
      exact absurd hab hna

theorem is_miss_x (E : IsEnt Γ0 s0 p0 ADDR KB TB)
    (hgs : CSumm σ guestCtx guestC (guestHooksR (σ := σ)) (nm "ws_get_storage") storWgsSig storWstCaps) :
    HoareG σ guestCtx (fun s => ∃ Γ, PI isc Γ0 s0 p0 (LS ADDR KEY KB) Γ s) isMiss (RX Γ0 s0 p0) := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  unfold isMiss
  refine gdecCallX (sumSpec_get_pre_tx_storage_k hgs) (by decide_cbv) (fun g _ => by simp [storWgsSig])
    E.hord E.hL (P := PI isc Γ0 s0 p0 (LS ADDR KEY KB)) (fun Γ s h => h.1.1) ?_ rx_locals rx_ab ?_ ?_
  · intro Γ s ⟨hIV, hla, hlk, hkb⟩ vs hvs callee
    obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs
    obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
    rw [evs_nil] at hr2
    cases hr2
    rw [Mpt.Leaves.ev_lv' hla] at ha1
    cases ha1
    rw [Mpt.Leaves.ev_lv' hlk] at ha2
    cases ha2
    have F := is_facts E hIV
    obtain ⟨pT, hpT, -⟩ := id hIV.1
    exact ⟨⟨pT, hpT, argsOK_allAny (by simp [storWgsSig]) rfl⟩, ⟨ADDR, KEY, rfl, F.B, F.key⟩,
      fun a h => absurd h (argCells_allAny (by simp [storWgsSig])),
      cpw_step isc_sub_gsc hIV.1 E.hord E.hL⟩
  · intro Γ s vs callee v Γ1 st hP hvs hT2 hgw hinfo hq hsh
    refine hoareG_pre (is_alloc_x E (KEY := KEY)) (fun t _ ht => ?_)
    subst ht
    obtain ⟨ws, hws, rfl⟩ := eq_wv_of_shapeEq' (k := 4) (by
      have := (shapeEqHOL_eq_true _ _).mp hsh
      exact (shapeEqHOL_eq_true _ _).mpr this)
    match ws, hws with
    | [a, b, c, d], _ =>
    exact ⟨Γ1, ⟨Struct.trk_congr hH hT2 rfl rfl rfl rfl, fun g hg => (hgw g hg).trans (hP.1.2 g hg)⟩,
      ⟨(lk_set_ne _ _ (by decide)).trans hP.2.1, (lk_set_ne _ _ (by decide)).trans hP.2.2.1,
      (lk_set_ne _ _ (by decide)).trans hP.2.2.2⟩, a, b, c, d, lk_set_self _ _ _⟩
  · intro Γ s r st Γ1 hP hT2 hgw habn
    exact ⟨gq4_of_iv _ ⟨Struct.trk_congr hH hT2 rfl rfl rfl rfl, fun g hg => (hgw g hg).trans (hP.1.2 g hg)⟩,
      fun v hv => by cases hv; simp [Abn] at habn⟩

end hpx

end InitECandidate.Solver.MemSafe.Bal
