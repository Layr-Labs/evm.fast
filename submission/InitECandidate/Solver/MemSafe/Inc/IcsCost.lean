import InitECandidate.Solver.MemSafe.Inc.Spec
import InitECandidate.Solver.Dst.Union
import InitECandidate.Solver.MemSafe.CsrCost.Span
import InitECandidate.Solver.Walk.H23A

/-!
# `incorporate_child_on_success` under its summary precondition: the cost

The memory-safety proof of the body (`Inc/Ics.lean`) is paired with a cost proof (`HCh` =
`Hoare ∧ CostP`) along the path to `htab_union_into`. Everything else is priced by the all-states
analyzer. At the union the source table (the child's deletion table `c[136]`) is a live `Γ` table
header (`IcsX0`), so its count word is at most `CC` (`g_table_count_live_span`) and the union is
priced by `Dst.un_cost` instead of its 2^64-iteration table price.
-/

set_option maxRecDepth 100000
set_option maxHeartbeats 3200000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false
set_option linter.unusedSectionVars false
set_option linter.unusedVariables false
set_option linter.unusedTactic false
set_option linter.unreachableTactic false

namespace InitECandidate.Solver.MemSafe.Inc
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Hooks InitECandidate.Solver.MemSafe.HtabEntries
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver

variable {σ : Type}

/-- A `Hoare` triple paired with a conditional cost at the same precondition. -/
def HCh (P : State σ → Prop) (p : ProgHOL 64) (Q : Option (PanSemResultExact 64) → State σ → Prop)
    (B : Nat) : Prop :=
  Hoare σ guestCtx P p Q ∧ Inv.CostP σ guestCtx P p B

theorem hch_of {P : State σ → Prop} {p : ProgHOL 64} {Q : Option (PanSemResultExact 64) → State σ → Prop}
    {B : Nat} (c : Cost σ guestCtx p B) (h : Hoare σ guestCtx P p Q) : HCh P p Q B :=
  ⟨h, Inv.costP_of_cost c⟩

theorem hch_pre {P P' : State σ → Prop} {p : ProgHOL 64}
    {Q : Option (PanSemResultExact 64) → State σ → Prop} {B : Nat} (h : HCh P p Q B)
    (hP : ∀ s, InCtx s guestCtx → P' s → P s) : HCh P' p Q B :=
  ⟨hoare_pre h.1 hP, h.2.pre hP⟩

theorem hch_seq {P : State σ → Prop} {R Q : Option (PanSemResultExact 64) → State σ → Prop}
    {a b : ProgHOL 64} {Ba Bb : Nat} (ha : HCh P a R Ba)
    (hab : ∀ r t, InCtx t guestCtx → r ≠ none → Tracked r → R r t → Q r t)
    (hb : HCh (R none) b Q Bb) : HCh P (.seq a b) Q (Ba + Bb) :=
  ⟨hoare_seq ha.1 hab hb.1, Inv.costP_seq ha.2
    (hoare_conseq ha.1 (fun _ _ h => h) (fun r t _ _ h hr => by subst hr; exact h)) hb.2⟩

theorem hch_seqL {P : State σ → Prop} {R Q : Option (PanSemResultExact 64) → State σ → Prop}
    {a b : ProgHOL 64} {Ba Bb : Nat} (ca : Cost σ guestCtx a Ba) (ha : Hoare σ guestCtx P a R)
    (hab : ∀ r t, InCtx t guestCtx → r ≠ none → Tracked r → R r t → Q r t)
    (hb : HCh (R none) b Q Bb) : HCh P (.seq a b) Q (Ba + Bb) :=
  hch_seq (hch_of ca ha) hab hb

theorem hch_decL {P : State σ → Prop} {Q : Option (PanSemResultExact 64) → State σ → Prop}
    {n : MlS} {sh : ShapeHOL} {e : ExpHOL 64} {body : ProgHOL 64} {B : Nat}
    (hQ : ∀ r (t : State σ) L, Q r t → Q r { t with locals := L })
    (h : ∀ s, InCtx s guestCtx → P s → ∀ v, ev s e = some v → shapeEqHOL sh (shapeOfHOLExact v) = true →
      HCh (fun t => t = setVarHOLFinite n v s) body Q B) :
    HCh P (.dec n sh e body) Q B :=
  ⟨Mpt.Leaves.hoare_decL hQ fun s hs hp v hv hsh => (h s hs hp v hv hsh).1,
    Inv.costP_dec fun s hs hp v hv hsh => (h s hs hp v hv hsh).2⟩

theorem hkOf_hdr {th : Nat} (hth : th ∈ hdrTys) : hkOf th = .tab := by
  unfold hkOf
  rw [if_neg (fun h => by subst h; revert hth; decide), if_pos hth]

section ics
variable {H : Hooks σ} {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs} {e0 c0 : Obj}

/-- **The table merge**, paired: the source table `c[136]` is a live table of `Γ`. -/
theorem hch_un (hF : FoldOK σ guestCtx guestC H) (hM : HooksMono guestC H) (hLH : LstHooks H)
    (hT : HtabHooks H) (hc : ICtx H Γ0 s0 p0 e0 c0) :
    HCh (fun u => IT H Γ0 s0 p0 e0 c0 u) (callD (nm "htab_union_into") [evLd 136, chLd 136])
      (fun r t => r = none ∧ IT H Γ0 s0 p0 e0 c0 t) (1 + Dst.bUn + 0) := by
  refine ⟨fun t ht hI htr => un_step hF hM hLH hT hc hI t ht rfl htr,
    Inv.costP_callD Dst.un_cost fun s _ hI vs hvs callee => ?_⟩
  obtain ⟨x9, hlc, ⟨Γ, hTk, hLs⟩, h8, h9, h24, hc24, h11, h17, hc17⟩ := hI
  obtain ⟨-, ⟨th, hth, ⟨D0, hD0, hD0b, hD0t⟩, ⟨S0, hS0, hS0b, hS0t⟩⟩, hDS⟩ := hc.hX
  have hg := gev_trk hTk hc.hev
  obtain ⟨z1, r1, rfl, hz1, hr1⟩ := evs_cons_inv hvs
  have hz1' := ev_evLd hg hz1
  subst hz1'
  obtain ⟨z2, r2, rfl, hz2, hr2⟩ := evs_cons_inv hr1
  have hz2' := ev_chLd hlc hz2
  subst hz2'
  have hr2' : r2 = [] := by
    have h0 : evs s ([] : List (ExpHOL 64)) = some [] := evs_nil
    rw [h0] at hr2; exact (Option.some.inj hr2).symm
  subst hr2'
  obtain ⟨p, hp, hmT, hx0, hnf0, hG, -⟩ := id hTk
  obtain ⟨S1, hS1, hS1b, hS1t, -⟩ := Struct.trk_ext hTk S0 hS0
  have eS : rd s.memory (c0.base + BitVec.ofNat 64 136) = S1.base := by
    rw [hS1b, hS0b]; exact hc17
  refine ⟨_, _, rfl, ?_⟩
  show Inv.CNT s.memory (rd s.memory (c0.base + BitVec.ofNat 64 136)) ≤ _
  rw [eS]
  exact CsrCost.Span.g_table_count_live_span hT hG hS1 (by rw [hS1t, hS0t]; exact hkOf_hdr hth)

theorem ics_tail_hch (hF : FoldOK σ guestCtx guestC H) (hM : HooksMono guestC H) (hLH : LstHooks H)
    (hT : HtabHooks H) (hc : ICtx H Γ0 s0 p0 e0 c0) :
    HCh (fun u => IT H Γ0 s0 p0 e0 c0 u ∧ EF s0 c0 u) icsTail (ICQ H Γ0 s0 p0 e0 c0)
      (178263366026029641069328597012 + (0 + ((1 + Dst.bUn + 0) + 0))) := by
  have hH := hF.hH
  unfold icsTail
  -- `var cl = child[88]`
  refine hch_decL (icq_locals hH) fun u0 _ ⟨hIT0, hEF⟩ v1 hv1 _ => ?_
  obtain ⟨x9, hlc, -⟩ := id hIT0
  have e1 := ev_chLd hlc hv1
  subst e1
  -- `var n = cl[8]`
  refine hch_decL (icq_locals hH) fun u1 _ hu1 v2 hv2 _ => ?_
  subst hu1
  have e2 := lp_ev_ld (ev_add2 (lp_ev_lv (lk_set_self _ _ _)) (ev_cw _ 8)) hv2
  subst e2
  -- `var p = cl[0]`
  refine hch_decL (icq_locals hH) fun u2 _ hu2 v3 hv3 _ => ?_
  subst hu2
  have e3 := lp_ev_ld (ev_add2 (lp_ev_lv (by rw [lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _))
    (ev_cw _ 0)) hv3
  subst e3
  -- `var i = 0`
  refine hch_decL (icq_locals hH) fun u3 _ hu3 v4 hv4 _ => ?_
  subst hu3
  have e4 : v4 = .val (.word (BitVec.ofNat 64 0)) := (Option.some.inj ((ev_cw _ 0).symm.trans hv4)).symm
  subst e4
  refine hch_pre (hch_seqL (Walk.cost_guest_costAH23 (B := 178263366026029641069328597012) (by decide_cbv))
    (R := fun r t => r = none ∧ IL H Γ0 s0 p0 e0 c0 t)
    (ics_loop hF hM hLH hc) (fun _ _ _ hr _ h => absurd h.1 hr) ?_) (fun u _ hu => ?_)
  · -- the end: slot 12, the table merge, the return
    refine hch_pre (P := fun u => (none : Option (PanSemResultExact 64)) = none ∧ IT H Γ0 s0 p0 e0 c0 u) ?_
      (fun u _ h => ⟨rfl, h.2.1⟩)
    unfold icsEnd
    refine hch_seqL (cost_store _ _) (R := fun r t => r = none ∧ IT H Γ0 s0 p0 e0 c0 t) ?_
      (fun _ _ _ hr _ h => absurd h.1 hr) ?_
    · refine Spec.Inv.hoare_store_w (fun _ => e0.cell 12)
        (fun u => rd u.memory (e0.cell 12) + rd u.memory (c0.cell 12)) ?_ ?_ ?_
      · rintro u _ ⟨_, x9, hlc, ⟨Γ, hTk, hLs⟩, -⟩ w hw
        rw [ev_add2 (ev_gev (gev_trk hTk hc.hev)) (ev_cw _ 96)] at hw
        cases hw; rfl
      · rintro u _ ⟨_, x9, hlc, ⟨Γ, hTk, hLs⟩, -⟩ w hw
        exact ev_add_ld2 (fun w h => ev_evLd (gev_trk hTk hc.hev) h) (fun w h => ev_chLd hlc h) hw
      · intro u _ ⟨_, x9, hlc, ⟨Γ, hTk, hLs⟩, h8, h9, h24, hc24, h11, h17, hc17⟩
        have hsz : 280 ≤ e0.size := by
          have := (hc.hL0.1 e0 hc.he0).2.2.2.1; rw [hc.het] at this; exact this
        have hT' := trk_evstS hH hTk hc.he0 hc.het hsz (k := 12) (by decide)
          (rd u.memory (e0.cell 12) + rd u.memory (c0.cell 12))
        have nE : ∀ j, j < 35 → j ≠ 12 → e0.cell j ≠ e0.cell 12 := fun j hj hne =>
          adr_ne e0.base (by omega) (by omega) (by omega)
        have nC : ∀ j, j < 35 → c0.cell j ≠ e0.cell 12 := fun j hj =>
          cne hc.hord0 hc.hL0 hc.hc0 hc.he0 (ictx_slot hc (Or.inr rfl) hj)
            (ictx_slot hc (Or.inl rfl) (by omega)) fun ⟨h, _⟩ => hc.hne h
        refine ⟨rfl, rd (Spec.Inv.upd u.memory (e0.cell 12) _) (e0.cell 9), hlc,
          ⟨Γ, hT', lsI_store_e0 hLH hc hTk hLs (k := 12) (by omega) _⟩, ?_, rfl,
          ?_, ?_, ?_, ?_, ?_⟩
        · show rd (Spec.Inv.upd u.memory _ _) _ = _
          rw [rd_iupd_ne (nE 8 (by omega) (by omega))]; exact h8
        · show rd (Spec.Inv.upd u.memory _ _) _ = _
          rw [rd_iupd_ne (nE 24 (by omega) (by omega))]; exact h24
        · show rd (Spec.Inv.upd u.memory _ _) _ = _
          rw [rd_iupd_ne (nC 24 (by omega))]; exact hc24
        · show rd (Spec.Inv.upd u.memory _ _) _ = _
          rw [rd_iupd_ne (nE 11 (by omega) (by omega))]; exact h11
        · show rd (Spec.Inv.upd u.memory _ _) _ = _
          rw [rd_iupd_ne (nE 17 (by omega) (by omega))]; exact h17
        · show rd (Spec.Inv.upd u.memory _ _) _ = _
          rw [rd_iupd_ne (nC 17 (by omega))]; exact hc17
    · refine hch_seq (R := fun r t => r = none ∧ IT H Γ0 s0 p0 e0 c0 t)
        (hch_pre (hch_un hF hM hLH hT hc) fun _ _ h => h.2)
        (fun _ _ _ hr _ h => absurd h.1 hr) ?_
      refine hch_of (cost_return _) (hoare_return fun t _ hP w _ => fun v' _ => ?_)
      obtain ⟨_, x9, -, ⟨Γ, hTk, hLs⟩, h8, -, h24, -⟩ := hP
      exact ⟨Γ, Struct.trk_congr hH hTk rfl rfl rfl rfl, h8, h24,
        fun p' hp' => (hLs p' ((Frames.ptrsOf_congr rfl).symm.trans hp')).1⟩
  · -- the entry of the loop
    subst hu
    have hz : ∀ b : BitVec 64, b + BitVec.ofNat 64 0 = b := by intro b; simp
    refine ⟨it_locals hH hIT0 ?_ rfl rfl rfl rfl, 0, Nat.zero_le _, ?_, ?_, ?_⟩
    · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide),
        lk_set_ne _ _ (by decide)]
    · rw [lk_set_self]
    · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_self]
      exact congrArg (fun w => some (ValueHOL.val (HolWordLab.word w))) hEF.2.2
    · rw [lk_set_ne _ _ (by decide), lk_set_self, hz]
      exact congrArg (fun w => some (ValueHOL.val (HolWordLab.word w))) hEF.2.1

theorem ics_gas_hch (hF : FoldOK σ guestCtx guestC H) (hM : HooksMono guestC H) (hLH : LstHooks H)
    (hT : HtabHooks H) (hEVh : ∀ (Γ : Gam) (s : State σ) (o o' : Obj), o' ∈ Γ → o'.ty = tEV →
      ∀ j ∈ Frames.evDriverSlots16, ¬ H.fp Γ s o (o'.cell j)) (hc : ICtx H Γ0 s0 p0 e0 c0)
    (hG0 : G guestC H Γ0 s0) :
    HCh (SP H Γ0 s0 p0 e0 c0 (PMx e0 s0) (rd s0.memory (e0.cell 8) + rd s0.memory (c0.cell 8))
      (gA72 s0.memory e0 c0) (rd s0.memory (e0.cell 24))) icsGas (ICQ H Γ0 s0 p0 e0 c0)
      (0 + (0 + (0 + (0 + (0 + (178263366026029641069328597012 + (0 + ((1 + Dst.bUn + 0) + 0)))))))) := by
  have hH := hF.hH
  have hsz : 280 ≤ e0.size := by
    have := (hc.hL0.1 e0 hc.he0).2.2.2.1; rw [hc.het] at this; exact this
  unfold icsGas
  -- `st ev + 192, ev[192] + child[192]`
  refine hch_seqL (Walk.cost_guest_costAH23 (by decide_cbv)) (R := fun r u => r = none ∧ SP H Γ0 s0 p0 e0 c0 (PMx e0 s0)
      (rd s0.memory (e0.cell 8) + rd s0.memory (c0.cell 8)) (gA72 s0.memory e0 c0)
      (gA192 s0.memory e0 c0) u) ?_ (fun _ _ _ hr _ h => absurd h.1 hr) ?_
  · refine Spec.Inv.hoare_store_w (fun _ => e0.cell 24)
      (fun u => rd u.memory (e0.cell 24) + rd u.memory (c0.cell 24)) ?_ ?_ ?_
    · rintro u _ ⟨hlc, ⟨Γ, hTk, hPM⟩, -⟩ w hw
      rw [ev_add2 (ev_gev (gev_trk hTk hc.hev)) (ev_cw _ 192)] at hw
      cases hw; rfl
    · rintro u _ ⟨hlc, ⟨Γ, hTk, hPM⟩, -⟩ w hw
      exact ev_add_ld2 (fun w h => ev_evLd (gev_trk hTk hc.hev) h) (fun w h => ev_chLd hlc h) hw
    · rintro u _ ⟨hlc, ⟨Γ, hTk, hPM⟩, h8, h9, h24, hc24, h11, h17, hc17⟩
      refine ⟨rfl, hlc, ⟨Γ, trk_evstP hH hEVh hTk hc.he0 hc.het (Or.inr rfl) (pwi_ev hc (Or.inr rfl)) _,
        pmx_upd hPM (k := 24) (by omega) _⟩,
        ?_, ?_, ?_, ?_, ?_, ?_, ?_⟩ <;> show rd (Spec.Inv.upd u.memory _ _) _ = _
      · rw [rd_iupd_ne (nE e0 (i := 8) (j := 24) (by omega) (by omega) (by omega))]; exact h8
      · rw [rd_iupd_ne (nE e0 (i := 9) (j := 24) (by omega) (by omega) (by omega))]; exact h9
      · rw [rd_iupd_self, h24, hc24]; rfl
      · rw [rd_iupd_ne (nCE hc (by omega) (by omega))]; exact hc24
      · rw [rd_iupd_ne (nE e0 (i := 11) (j := 24) (by omega) (by omega) (by omega))]; exact h11
      · rw [rd_iupd_ne (nE e0 (i := 17) (j := 24) (by omega) (by omega) (by omega))]; exact h17
      · rw [rd_iupd_ne (nCE hc (by omega) (by omega))]; exact hc17
  -- `var rep = ev[72]; if ev[192] <+ rep { rep = ev[192]; }`
  refine hch_decL (icq_locals hH) fun u0 _ ⟨_, hSP⟩ v hv _ => ?_
  obtain ⟨hlc, ⟨Γ, hTk, hPM⟩, h8, h9, h24, hc24, h11, h17, hc17⟩ := hSP
  have hg := gev_trk hTk hc.hev
  have hv' := ev_evLd hg hv
  rw [show rd u0.memory (e0.base + BitVec.ofNat 64 72) = gA72 s0.memory e0 c0 from h9] at hv'
  subst hv'
  have hSP0 : SP H Γ0 s0 p0 e0 c0 (PMx e0 s0) (rd s0.memory (e0.cell 8) + rd s0.memory (c0.cell 8))
      (gA72 s0.memory e0 c0) (gA192 s0.memory e0 c0)
      (setVarHOLFinite (nm "rep") (.val (.word (gA72 s0.memory e0 c0))) u0) :=
    sp_locals hH ⟨hlc, ⟨Γ, hTk, hPM⟩, h8, h9, h24, hc24, h11, h17, hc17⟩ (lk_set_ne _ _ (by decide))
      rfl rfl rfl rfl (fun Γ hL => hL)
  refine hch_seqL (Walk.cost_guest_costAH23 (by decide_cbv)) (R := fun r u => r = none ∧
      u.locals.lookup (nm "rep") = some (.val (.word (gRep s0.memory e0 c0))) ∧
      SP H Γ0 s0 p0 e0 c0 (PMx e0 s0) (rd s0.memory (e0.cell 8) + rd s0.memory (c0.cell 8))
        (gA72 s0.memory e0 c0) (gA192 s0.memory e0 c0) u) ?_ (fun _ _ _ hr _ h => absurd h.1 hr) ?_
  · refine hoare_ite ?_ ?_
    · refine hoare_assignK fun u _ ⟨hu, w, hw, hw0⟩ v hv _ => ?_
      subst hu
      obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
      obtain ⟨-, ⟨Γ', hT', -⟩, -, -, h24', -⟩ := id hSP0
      have hx' := ev_evLd (gev_trk hT' hc.hev) hx
      rw [show rd (setVarHOLFinite (nm "rep") (.val (.word (gA72 s0.memory e0 c0))) u0).memory
        (e0.base + BitVec.ofNat 64 192) = gA192 s0.memory e0 c0 from h24'] at hx'
      cases hx'
      rw [lp_ev_lv (lk_set_self _ _ _)] at hy
      cases hy
      have hv' := ev_evLd (gev_trk hT' hc.hev) hv
      rw [show rd (setVarHOLFinite (nm "rep") (.val (.word (gA72 s0.memory e0 c0))) u0).memory
        (e0.base + BitVec.ofNat 64 192) = gA192 s0.memory e0 c0 from h24'] at hv'
      subst hv'
      refine ⟨rfl, ?_, sp_locals hH hSP0 (lk_set_ne _ _ (by decide)) rfl rfl rfl rfl (fun Γ hL => hL)⟩
      show (setVarHOLFinite (nm "rep") _ _).locals.lookup _ = _
      rw [lk_set_self]
      unfold gRep
      rw [if_pos hxy]
    · refine hoare_skip fun u _ ⟨hu, hc'⟩ => ?_
      subst hu
      obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false hc'
      obtain ⟨-, ⟨Γ', hT', -⟩, -, -, h24', -⟩ := id hSP0
      have hx' := ev_evLd (gev_trk hT' hc.hev) hx
      rw [show rd (setVarHOLFinite (nm "rep") (.val (.word (gA72 s0.memory e0 c0))) u0).memory
        (e0.base + BitVec.ofNat 64 192) = gA192 s0.memory e0 c0 from h24'] at hx'
      cases hx'
      rw [lp_ev_lv (lk_set_self _ _ _)] at hy
      cases hy
      refine ⟨rfl, ?_, hSP0⟩
      rw [lk_set_self]
      unfold gRep
      rw [if_neg (by rw [hxy]; decide)]
  -- the three stores
  have hrep : ∀ u : State σ, u.locals.lookup (nm "rep") = some (.val (.word (gRep s0.memory e0 c0))) →
      ∀ w, ev u (lv (nm "rep")) = some w → w = .val (.word (gRep s0.memory e0 c0)) :=
    fun u h w hw => by rw [lp_ev_lv h] at hw; cases hw; rfl
  -- `st ev + 64, ev[64] + rep`
  refine hch_seqL (Walk.cost_guest_costAH23 (by decide_cbv)) (R := fun r u => r = none ∧
      u.locals.lookup (nm "rep") = some (.val (.word (gRep s0.memory e0 c0))) ∧
      SP H Γ0 s0 p0 e0 c0 (PMx e0 s0) (gF8 s0.memory e0 c0) (gA72 s0.memory e0 c0) (gA192 s0.memory e0 c0) u) ?_
    (fun _ _ _ hr _ h => absurd h.1 hr) ?_
  · refine Spec.Inv.hoare_store_w (fun _ => e0.cell 8)
      (fun u => rd u.memory (e0.cell 8) + gRep s0.memory e0 c0) ?_ ?_ ?_
    · rintro u _ ⟨_, -, hlc, ⟨Γ, hTk, hPM⟩, -⟩ w hw
      rw [ev_add2 (ev_gev (gev_trk hTk hc.hev)) (ev_cw _ 64)] at hw
      cases hw; rfl
    · rintro u _ ⟨_, hr, hlc, ⟨Γ, hTk, hPM⟩, -⟩ w hw
      exact ev_add_ld2 (fun w h => ev_evLd (gev_trk hTk hc.hev) h) (hrep u hr) hw
    · rintro u _ ⟨_, hr, hlc, ⟨Γ, hTk, hPM⟩, h8, h9, h24, hc24, h11, h17, hc17⟩
      refine ⟨rfl, hr, hlc, ⟨Γ, trk_evstP hH hEVh hTk hc.he0 hc.het (Or.inl rfl) (pwi_ev hc (Or.inl rfl)) _,
        pmx_upd hPM (k := 8) (by omega) _⟩,
        ?_, ?_, ?_, ?_, ?_, ?_, ?_⟩ <;> show rd (Spec.Inv.upd u.memory _ _) _ = _
      · rw [rd_iupd_self, h8]; rfl
      · rw [rd_iupd_ne (nE e0 (i := 9) (j := 8) (by omega) (by omega) (by omega))]; exact h9
      · rw [rd_iupd_ne (nE e0 (i := 24) (j := 8) (by omega) (by omega) (by omega))]; exact h24
      · rw [rd_iupd_ne (nCE hc (by omega) (by omega))]; exact hc24
      · rw [rd_iupd_ne (nE e0 (i := 11) (j := 8) (by omega) (by omega) (by omega))]; exact h11
      · rw [rd_iupd_ne (nE e0 (i := 17) (j := 8) (by omega) (by omega) (by omega))]; exact h17
      · rw [rd_iupd_ne (nCE hc (by omega) (by omega))]; exact hc17
  -- `st ev + 72, ev[72] - rep`
  refine hch_seqL (Walk.cost_guest_costAH23 (by decide_cbv)) (R := fun r u => r = none ∧
      u.locals.lookup (nm "rep") = some (.val (.word (gRep s0.memory e0 c0))) ∧
      SP H Γ0 s0 p0 e0 c0 (PMx e0 s0) (gF8 s0.memory e0 c0) (gA72 s0.memory e0 c0 - gRep s0.memory e0 c0)
        (gA192 s0.memory e0 c0) u) ?_ (fun _ _ _ hr _ h => absurd h.1 hr) ?_
  · refine Spec.Inv.hoare_store_w (fun _ => e0.cell 9)
      (fun u => rd u.memory (e0.cell 9) - gRep s0.memory e0 c0) ?_ ?_ ?_
    · rintro u _ ⟨_, -, hlc, ⟨Γ, hTk, hPM⟩, -⟩ w hw
      rw [ev_add2 (ev_gev (gev_trk hTk hc.hev)) (ev_cw _ 72)] at hw
      cases hw; rfl
    · rintro u _ ⟨_, hr, hlc, ⟨Γ, hTk, hPM⟩, -⟩ w hw
      exact ev_sub_ld2 (fun w h => ev_evLd (gev_trk hTk hc.hev) h) (hrep u hr) hw
    · rintro u _ ⟨_, hr, hlc, ⟨Γ, hTk, hPM⟩, h8, h9, h24, hc24, h11, h17, hc17⟩
      refine ⟨rfl, hr, hlc, ⟨Γ, trk_evstS hH hTk hc.he0 hc.het hsz (Or.inl rfl) _,
        pmx_upd hPM (k := 9) (by omega) _⟩,
        ?_, ?_, ?_, ?_, ?_, ?_, ?_⟩ <;> show rd (Spec.Inv.upd u.memory _ _) _ = _
      · rw [rd_iupd_ne (nE e0 (i := 8) (j := 9) (by omega) (by omega) (by omega))]; exact h8
      · rw [rd_iupd_self, h9]
      · rw [rd_iupd_ne (nE e0 (i := 24) (j := 9) (by omega) (by omega) (by omega))]; exact h24
      · rw [rd_iupd_ne (nCE hc (by omega) (by omega))]; exact hc24
      · rw [rd_iupd_ne (nE e0 (i := 11) (j := 9) (by omega) (by omega) (by omega))]; exact h11
      · rw [rd_iupd_ne (nE e0 (i := 17) (j := 9) (by omega) (by omega) (by omega))]; exact h17
      · rw [rd_iupd_ne (nCE hc (by omega) (by omega))]; exact hc17
  -- `st ev + 192, ev[192] - rep`, then the tail
  refine hch_seqL (Walk.cost_guest_costAH23 (by decide_cbv)) (R := fun r u => r = none ∧ IT H Γ0 s0 p0 e0 c0 u ∧ EF s0 c0 u) ?_
    (fun _ _ _ hr _ h => absurd h.1 hr) (hch_pre (ics_tail_hch hF hM hLH hT hc) fun _ _ h => h.2)
  refine Spec.Inv.hoare_store_w (fun _ => e0.cell 24)
    (fun u => rd u.memory (e0.cell 24) - gRep s0.memory e0 c0) ?_ ?_ ?_
  · rintro u _ ⟨_, -, hlc, ⟨Γ, hTk, hPM⟩, -⟩ w hw
    rw [ev_add2 (ev_gev (gev_trk hTk hc.hev)) (ev_cw _ 192)] at hw
    cases hw; rfl
  · rintro u _ ⟨_, hr, hlc, ⟨Γ, hTk, hPM⟩, -⟩ w hw
    exact ev_sub_ld2 (fun w h => ev_evLd (gev_trk hTk hc.hev) h) (hrep u hr) hw
  · rintro u _ ⟨_, hr, hlc, ⟨Γ, hTk, hPM⟩, h8, h9, h24, hc24, h11, h17, hc17⟩
    have hT1 := trk_evstP hH hEVh hTk hc.he0 hc.het (Or.inr rfl) (pwi_ev hc (Or.inr rfl))
      (rd u.memory (e0.cell 24) - gRep s0.memory e0 c0)
    have hP1 := pmx_upd hPM (k := 24) (by omega) (rd u.memory (e0.cell 24) - gRep s0.memory e0 c0)
    obtain ⟨hLs, hEF⟩ := lsI_of_pm hLH hG0 hc hT1 hP1
    refine ⟨rfl, ⟨_, hlc, ⟨Γ, hT1, hLs⟩, ?_, rfl, ?_, ?_, ?_, ?_, ?_⟩, hEF⟩ <;>
      try show rd (Spec.Inv.upd u.memory _ _) _ = _
    · rw [rd_iupd_ne (nE e0 (i := 8) (j := 24) (by omega) (by omega) (by omega))]; exact h8
    · rw [rd_iupd_self, h24]; rfl
    · rw [rd_iupd_ne (nCE hc (by omega) (by omega))]; exact hc24
    · rw [rd_iupd_ne (nE e0 (i := 11) (j := 24) (by omega) (by omega) (by omega))]; exact h11
    · rw [rd_iupd_ne (nE e0 (i := 17) (j := 24) (by omega) (by omega) (by omega))]; exact h17
    · rw [rd_iupd_ne (nCE hc (by omega) (by omega))]; exact hc17

theorem ics_hoare_hch (hF : FoldOK σ guestCtx guestC H) (hM : HooksMono guestC H) (hLH : LstHooks H)
    (hT : HtabHooks H) (hEVh : ∀ (Γ : Gam) (s : State σ) (o o' : Obj), o' ∈ Γ → o'.ty = tEV →
      ∀ j ∈ Frames.evDriverSlots16, ¬ H.fp Γ s o (o'.cell j)) (hc : ICtx H Γ0 s0 p0 e0 c0)
    (hG0 : G guestC H Γ0 s0) (hp0 : ptrsOf s0 = some p0)
    (hlc : s0.locals.lookup (nm "child") = some (.val (.word c0.base))) :
    HCh (fun u => u = s0) icsBody (ICQ H Γ0 s0 p0 e0 c0)
      (1 + (0 + (0 + (0 + (0 + (0 + (178263366026029641069328597012 + (0 + ((1 + Dst.bUn + 0) + 0))))))))) := by
  have hH := hF.hH
  have hsz : 280 ≤ e0.size := by
    have := (hc.hL0.1 e0 hc.he0).2.2.2.1; rw [hc.het] at this; exact this
  unfold icsBody
  refine hch_seqL (Walk.cost_guest_costAH23 (by decide_cbv)) (R := fun r u => r = none ∧ SP H Γ0 s0 p0 e0 c0 (PMx e0 s0)
      (rd s0.memory (e0.cell 8) + rd s0.memory (c0.cell 8)) (gA72 s0.memory e0 c0)
      (rd s0.memory (e0.cell 24)) u) ?_ (fun _ _ _ hr _ h => absurd h.1 hr)
    (hch_pre (ics_gas_hch hF hM hLH hT hEVh hc hG0) fun _ _ h => h.2)
  refine hoare_callD (funSpec_ice hF.hX) fun s _ hs vs hvs callee v st hR _ => ?_
  subst s
  rw [evs_cons (lp_ev_lv hlc) evs_nil] at hvs
  cases hvs
  obtain ⟨hm, hg, hd, hbe⟩ := hR c0.base e0.base rfl hc.hev v rfl
  let m0 := s0.memory
  let x1 := rd m0 (e0.cell 8) + rd m0 (c0.cell 8)
  let m1 := Spec.Inv.upd m0 (e0.cell 8) x1
  let x2 := rd m1 (e0.cell 9) + rd m1 (c0.cell 9)
  let m2 := Spec.Inv.upd m1 (e0.cell 9) x2
  let x3 := rd m2 (e0.cell 23) + rd m2 (c0.cell 23)
  have T1 := trk_evstP hH hEVh (Struct.trk_refl (PW := PWI Γ0 s0 p0 c0.base) hG0 hp0) hc.he0 hc.het
    (Or.inl rfl) (pwi_ev hc (Or.inl rfl)) x1
  have T2 := trk_evstS hH T1 hc.he0 hc.het hsz (k := 9) (Or.inl rfl) x2
  have T3 := trk_evstS hH T2 hc.he0 hc.het hsz (k := 23) (Or.inr (Or.inr rfl)) x3
  have hm' : st.memory = iceMem s0.memory e0.base c0.base := hm
  refine ⟨rfl, hlc, ⟨Γ0, Struct.trk_congr hH T3 (by show st.memory = _; rw [hm']; rfl) hg hd hbe,
      by show ModifiesOnly (EC e0) s0.memory st.memory; rw [hm']; exact pmx_ice e0 _ _⟩, ?_, ?_, ?_, ?_, ?_, ?_, ?_⟩ <;>
    show rd st.memory _ = _ <;> rw [hm']
  · exact iceMem_8 _ _ _
  · exact iceMem_9 _ _ _ (nCE hc (i := 9) (j := 8) (by omega) (by omega))
  · exact iceMem_o _ _ _ (nE e0 (i := 24) (j := 8) (by omega) (by omega) (by omega))
      (nE e0 (i := 24) (j := 9) (by omega) (by omega) (by omega))
      (nE e0 (i := 24) (j := 23) (by omega) (by omega) (by omega))
  · exact iceMem_o _ _ _ (nCE hc (i := 24) (j := 8) (by omega) (by omega))
      (nCE hc (i := 24) (j := 9) (by omega) (by omega)) (nCE hc (i := 24) (j := 23) (by omega) (by omega))
  · exact iceMem_o _ _ _ (nE e0 (i := 11) (j := 8) (by omega) (by omega) (by omega))
      (nE e0 (i := 11) (j := 9) (by omega) (by omega) (by omega))
      (nE e0 (i := 11) (j := 23) (by omega) (by omega) (by omega))
  · exact iceMem_o _ _ _ (nE e0 (i := 17) (j := 8) (by omega) (by omega) (by omega))
      (nE e0 (i := 17) (j := 9) (by omega) (by omega) (by omega))
      (nE e0 (i := 17) (j := 23) (by omega) (by omega) (by omega))
  · exact iceMem_o _ _ _ (nCE hc (i := 17) (j := 8) (by omega) (by omega))
      (nCE hc (i := 17) (j := 9) (by omega) (by omega)) (nCE hc (i := 17) (j := 23) (by omega) (by omega))

end ics

/-- `incorporate_child_on_success`'s bound under `IcsPre`. -/
def bIos : Nat := 1 + (0 + (0 + (0 + (0 + (0 + (178263366026029641069328597012 +
  (0 + ((1 + Dst.bUn + 0) + 0))))))))

/-- **`incorporate_child_on_success` under its summary precondition** (any signature). -/
theorem ios_condCost {H : Hooks σ} (hF : FoldOK σ guestCtx guestC H) (hM : HooksMono guestC H)
    (hLH : LstHooks H) (hT : HtabHooks H)
    (hEVh : ∀ (Γ : Gam) (s : State σ) (o o' : Obj), o' ∈ Γ → o'.ty = tEV →
      ∀ j ∈ Frames.evDriverSlots16, ¬ H.fp Γ s o (o'.cell j)) {sg : Sig} :
    CondCost σ guestCtx guestC H (nm "incorporate_child_on_success") sg IcsPre bIos := by
  intro vs body callee rs hl s0 hs ⟨hloc, Γ0, p0, hG0, hp0, hargs, hpre⟩ hg
  have hH := hF.hH
  have hl' := hl
  rw [hF.hX] at hl'
  obtain ⟨rfl, -, A, rfl, -, hA⟩ := lookupCode_one code_ics hl'
  obtain ⟨e0, C, ⟨he0, het, hev⟩, hvs, ⟨c0, hc0, hcb, hct⟩, hne, hX⟩ := hpre
  cases hvs
  subst hcb
  obtain ⟨q0, hq0, hord0, hL0, -⟩ := id hG0
  rw [hp0] at hq0
  cases hq0
  have hX' := hX p0 hp0
  have hlc : s0.locals.lookup (nm "child") = some (.val (.word c0.base)) := by rw [hloc]; exact hA
  have hc : ICtx H Γ0 s0 p0 e0 c0 :=
    ⟨hord0, hL0, he0, het, hev, hc0, hct, fun h => hne (by rw [h]), hX'.1, hX'.2⟩
  exact (ics_hoare_hch hF hM hLH hT hEVh hc hG0 hp0 hlc).2 s0 hs rfl hg

end InitECandidate.Solver.MemSafe.Inc

#print axioms InitECandidate.Solver.MemSafe.Inc.ios_condCost
