import InitECandidate.Solver.Improvements.CompactEntryCosts
import InitECandidate.Solver.AuthorizationWork.AuthorizationBothEntry
import InitECandidate.Solver.Dst.Ds
import InitECandidate.Solver.Dst.Inc
import InitECandidate.Solver.MemSafe.Ptx.Tgt
import InitECandidate.Solver.MemSafe.Ptx.PcmEv
import InitECandidate.Solver.MemSafe.Wire.FinCostsR
import InitECandidate.Solver.MemSafe.Entry2.Final

/-!
# Entry2: the conditional cost of `process_create_message` (band item #25)

**`pcm_condCost hF hD0 hM hop`**: `CondCost … "process_create_message" (sg1 []) (PmPreT M) (pcmB M Bop)`.

Carries `Ptx.TgtB` (heap message + `tB24` create target) across `state_snapshot`,
`destroy_storage`, `mark_account_created`, `increment_nonce`, and `process_message`
(using `Entry2.pm_post_closed`), then prices `create_finish(msg, child)` conditionally
via `Wire.finCosts_guestR.cf` instead of its all-states table cost.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0

namespace AuthorizationBothEntry2
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver InitECandidate.Solver.MemSafe.Entry2
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Frames InitECandidate.Solver.MemSafe.Entry

variable {σ : Type}

/-- `PmPre M` strengthened with `Ptx.TgtB` (the create target `msg[32]` is a `tB24` object). -/
def PmPreT (M : Nat) (vs : List (ValueHOL 64)) (s : State σ) (Γ : Gam) : Prop :=
  ∃ msg, vs = [.val (.word msg)] ∧ FoPre M msg Γ s ∧ Ptx.TgtB Γ s.memory msg

/-- Single-step preservation of `Ptx.TgtB` from `KeepH` and `BKeep`. -/
theorem tgtB_step {Γ Γ' : Gam} {s t : State σ} {p p' : Ptrs} {msg : BitVec 64}
    (hG : G guestC (Hooks.guestHooksR (σ := σ)) Γ s) (hp : ptrsOf s = some p)
    (ht : Ptx.TgtB Γ s.memory msg) (hk : KeepH guestC Γ Γ' s t) (hb : BKeep guestC Γ s t)
    (hp' : ptrsOf t = some p') : Ptx.TgtB Γ' t.memory msg :=
  Ptx.tgtB_kb ht (kb_step hG (kb_refl hp (Ptx.ordered_of_G hG hp) rfl rfl) hk hb) hp'

/-- `FL` with `Ptx.TgtB`. -/
def FLT (M : Nat) (msg : BitVec 64) (s : State σ) : Prop :=
  (∃ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
    FoPre M msg Γ s ∧ Ptx.TgtB Γ s.memory msg) ∧
  s.locals.lookup (nm "msg") = some (.val (.word msg))

/-- `J3` with `Ptx.TgtB`. -/
def J3T (M : Nat) (msg tgt : BitVec 64) (s : State σ) : Prop :=
  (∃ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
    FoPre M msg Γ s ∧ Ptx.TgtB Γ s.memory msg ∧ BufOK guestC Γ p tgt.toNat 20) ∧
  s.locals.lookup (nm "msg") = some (.val (.word msg)) ∧
  s.locals.lookup (nm "target") = some (.val (.word tgt))

/-- Post-`process_message` invariant for `pcmK6`: `child` is a live `tEV` object, `JrNZ`, `TgtB`. -/
def P6 (msg child : BitVec 64) (s : State σ) : Prop :=
  (∃ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
    (∃ o ∈ Γ, o.base = child ∧ o.ty = tEV) ∧ JrNZ s ∧ Ptx.TgtB Γ s.memory msg) ∧
  s.locals.lookup (nm "msg") = some (.val (.word msg)) ∧
  s.locals.lookup (nm "child") = some (.val (.word child))

/-- Post-`ev = child` invariant inside `pcmThen`. -/
def P6Ev (msg child : BitVec 64) (s : State σ) : Prop :=
  (∃ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
    (∃ o, EvRun tEV Γ s o) ∧ JrNZ s ∧ Ptx.TgtB Γ s.memory msg) ∧
  s.locals.lookup (nm "msg") = some (.val (.word msg)) ∧
  s.locals.lookup (nm "child") = some (.val (.word child))

/-- `state_restore` under the `G ∧ JrNZ` facts carried by `P6` and `P6Ev`. -/
def bSRFast : Nat := Frames.srBG

def bHdlFast : Nat := bSRFast + 3

def bThnFast : Nat := 1 + Wire.finBsGuest.cf + bHdlFast

/-- `pcmK6` bound using `Wire.finCosts_guestR.cf` and the conditional `state_restore` price. -/
def bK6Fast : Nat := 1 + Wire.finBsGuest.cf + bHdlFast + 1 + bSRFast

/-- `process_create_message`'s bound. -/
def pcmB (M Bop : Nat) : Nat :=
  1 + (1 + Dst.bDS) + (1 + CompactEntryCosts.bMA) + (1 + Dst.bIN) + 1 + bK6Fast +
    AuthorizationBothEntry.pmB M Bop

def bk5 (M Bop : Nat) : Nat := 1 + AuthorizationBothEntry.pmB M Bop + bK6Fast
def bk4 (M Bop : Nat) : Nat := (1 + Dst.bIN + 0) + bk5 M Bop
def bk3 (M Bop : Nat) : Nat := (1 + CompactEntryCosts.bMA + 0) + bk4 M Bop
def bk2 (M Bop : Nat) : Nat := (1 + Dst.bDS + 0) + bk3 M Bop
def bk0 (M Bop : Nat) : Nat := 1 + 0 + bk2 M Bop

section main
variable (M : Nat) (msg tgt : BitVec 64)

theorem j3T_call {f : MlS}
    (hf : StSum σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) guestSt f (sgB [Hooks.gJn])) :
    Hoare σ guestCtx (J3T M msg tgt) (callD f [lv (nm "target")])
      (fun r t => r = none → J3T M msg tgt t) := by
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  refine hoare_callD (sumSpecA_relX hf) ?_
  intro s hs hP vs hvs callee v st hR hst _
  obtain ⟨⟨Γ, p, hG, hp, hfo, htg, hb⟩, hl1, hl2⟩ := hP
  rw [evs_cons (ev_lv_eq hl2) evs_nil] at hvs
  cases hvs
  have hGe : G guestC (Hooks.guestHooksR (σ := σ)) Γ (callEntryStateHOLFinite s callee) :=
    (G_locFree hH s _ _).mpr hG
  have hpe : ptrsOf (callEntryStateHOLFinite s callee) = some p := (ptrsOf_congr rfl).trans hp
  have hJ : JrNZ (callEntryStateHOLFinite s callee) := jrNZ_congr (s := s) rfl hfo.2.2.2.2.1
  obtain ⟨Γ', p', hc, hG', hp', hfo', hrun⟩ := fi_rel (M := M) (msg := msg) hR hGe hpe hfo
    (argsOK_sgB hb) (by simp; decide) (by decide) hJ (fun a h => h)
  have htg' : Ptx.TgtB Γ' st.memory msg :=
    tgtB_step hGe hpe htg (keepH_of_runT hrun) (bkeep_of_runT hrun) hp'
  exact ⟨⟨Γ', p', (G_locFree hH st s.locals st.clock).mpr hG', (ptrsOf_congr rfl).trans hp',
    hfo', htg', bufOK_runT hGe hrun hb⟩, hl1, hl2⟩

/-- `state_restore(snapshot)` under the journal invariant. -/
theorem sr_snapshot_costP :
    Inv.CostP σ guestCtx (fun s => ∃ Γ, G guestC (Hooks.guestHooksR (σ := σ)) Γ s ∧ JrNZ s)
      (callD (nm "state_restore") [lv (nm "snapshot")]) (1 + bSRFast + 0) := by
  refine Inv.costP_callD (Wire.finCosts_guestR (σ := σ)).sr fun s _ ⟨Γ, hG, hJ⟩ vs hvs callee => ?_
  obtain ⟨v, vs', rfl, -, hvs'⟩ := evs_cons_inv hvs
  rw [evs_nil] at hvs'; cases hvs'
  have hG0 := hG
  obtain ⟨p, hp, -⟩ := hG0
  exact ⟨Γ, p, (G_locFree Hooks.guestHooksR_lawful s _ _).mpr hG, (ptrsOf_congr rfl).trans hp,
    argsOK_any (sgA_any 1 [Hooks.gJn]) (by simp [sgA]), jrNZ_congr rfl hJ⟩

/-- The `create_finish` exception handler under the journal invariant. -/
theorem cost_pcmHandler :
    Inv.CostP σ guestCtx (fun s => ∃ Γ, G guestC (Hooks.guestHooksR (σ := σ)) Γ s ∧ JrNZ s)
      pcmHandler bHdlFast := by
  unfold pcmHandler
  refine Inv.CostP.mono (Inv.costP_seq (R := fun _ => True) sr_snapshot_costP
    (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_seq (CompactEntryCosts.cost_callD' CompactEntryCosts.cc_refill _)
      (cost_seq (CompactEntryCosts.cost_callD' CompactEntryCosts.cc_halt _)
        (cost_seq (cost_store _ _) (cost_store _ _)))))) ?_
  unfold bHdlFast
  omega

/-- Every tracked result of the then-branch is a return, never normal completion. -/
theorem pcmThen_nn {P : State σ → Prop} :
    Hoare σ guestCtx P pcmThen (fun r _ => r ≠ none) := by
  have ht : ∀ (P : State σ → Prop) (p : ProgHOL 64),
      Hoare σ guestCtx P p (fun _ _ => True) := fun _ _ _ _ _ _ => trivial
  unfold pcmThen
  refine hoare_dec fun _ _ _ _ _ _ => ?_
  refine hoare_seq (R := fun _ _ => True) (ht _ _)
    (fun _ _ _ hr _ _ => hr) ?_
  refine hoare_dec fun _ _ _ _ _ _ => ?_
  refine hoare_seq (R := fun _ _ => True) (ht _ _)
    (fun _ _ _ hr _ _ => hr) ?_
  refine hoare_seq (R := fun _ _ => True) (ht _ _)
    (fun _ _ _ hr _ _ => hr) ?_
  exact hoare_return fun _ _ _ _ _ => by simp

theorem cost_pcmThen {child : BitVec 64} :
    Inv.CostP σ guestCtx (P6 msg child) pcmThen bThnFast := by
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  unfold pcmThen
  refine Inv.costP_dec fun s hs hP v hv hsh => ?_
  obtain ⟨⟨Γ, p, hG, hp, ⟨o, ho, hob, hot⟩, hJ, htg⟩, hlm, hlc⟩ := hP
  refine Inv.CostP.mono (Inv.costP_seq (R := P6Ev msg child) (Bb := bThnFast)
    (Inv.costP_of_cost (cost_assign _ _ _)) ?_ ?_) (by unfold bThnFast; omega)
  · refine hoare_of_hoareG (hoareG_assignK fun t _ ht v' hv' _ => ?_)
    subst ht
    have hlc1 : (setVarHOLFinite (nm "parent") v s).locals.lookup (nm "child") =
        some (.val (.word child)) := (lk_set_ne _ _ (by decide)).trans hlc
    have hlm1 : (setVarHOLFinite (nm "parent") v s).locals.lookup (nm "msg") =
        some (.val (.word msg)) := (lk_set_ne _ _ (by decide)).trans hlm
    rw [ev_lv, hlc1] at hv'
    cases hv'
    intro _
    let u := setGlobalHOLFinite nmEv (.val (.word child)) (setVarHOLFinite (nm "parent") v s)
    change P6Ev msg child u
    have hG1 : G guestC (Hooks.guestHooksR (σ := σ)) Γ (setVarHOLFinite (nm "parent") v s) :=
      (G_locFree hH s _ _).mpr hG
    have hgo : ∀ g, g ≠ nmEv → u.globals.lookup g = (setVarHOLFinite (nm "parent") v s).globals.lookup g := by
      intro g hg
      show (s.globals.update (nmEv, _)).lookup g = _
      rw [lookup_update_ne _ _ (Ne.symm hg)]
      rfl
    have hge : gword u nmEv = some child := by
      refine gword_of ?_
      show (s.globals.update (nmEv, _)).lookup nmEv = _
      rw [lookup_update_self]
    have hp1 : ptrsOf u = some p := by
      have : ptrsOf u = ptrsOf (setVarHOLFinite (nm "parent") v s) := by
        unfold ptrsOf gword
        rw [hgo gHeap (by decide), hgo gFrame (by decide), hgo gScratch (by decide)]
      exact this.trans ((ptrsOf_congr rfl).trans hp)
    have hGu : G guestC (Hooks.guestHooksR (σ := σ)) Γ u :=
      Ptx.G_ev_set hG1 rfl rfl rfl hgo ⟨child, hge, Or.inr ⟨o, ho, hob, hot⟩⟩
    have hJu : JrNZ u := jrNZ_of_lookup
      (fun g hg => hgo g (by simp [jrGs] at hg; rcases hg with rfl | rfl <;> decide))
      (jrNZ_congr rfl hJ)
    exact ⟨⟨Γ, p, hGu, hp1, ⟨o, ho, hot, by rw [hob]; exact hge⟩, hJu, htg⟩, hlm1, hlc1⟩
  · refine Inv.costP_dec fun s2 hs2 hP2 v2 hv2 hsh2 => ?_
    have hcall : Inv.CostP σ guestCtx
        (fun t => t = setVarHOLFinite (nm "err") v2 s2)
        (.call (some (none, some (nm "EvmErr", nm "err", pcmHandler))) (nm "create_finish")
          [lv (nm "msg"), lv (nm "child")]) (1 + Wire.finBsGuest.cf + bHdlFast) := by
      refine Frames.costP_call_handlerP (Wire.finCosts_guestR (σ := σ)).cf
        (sumSpecO_rel Frames.cf_guestR) ?_ ?_ cost_pcmHandler
      · intro t _ ht vs hvs callee
        subst ht
        obtain ⟨⟨Γ2, p2, hG2, hp2, ⟨o2, ho2⟩, hJ2, htg2⟩, hlm2, hlc2⟩ := hP2
        have hlm3 : (setVarHOLFinite (nm "err") v2 s2).locals.lookup (nm "msg") =
            some (.val (.word msg)) := (lk_set_ne _ _ (by decide)).trans hlm2
        have hlc3 : (setVarHOLFinite (nm "err") v2 s2).locals.lookup (nm "child") =
            some (.val (.word child)) := (lk_set_ne _ _ (by decide)).trans hlc2
        rw [evs_cons (ev_lv_eq hlm3) (evs_cons (ev_lv_eq hlc3) evs_nil)] at hvs
        cases hvs
        have hGe : G guestC (Hooks.guestHooksR (σ := σ)) Γ2
            (callEntryStateHOLFinite (setVarHOLFinite (nm "err") v2 s2) callee) :=
          (G_locFree hH s2 _ _).mpr hG2
        have hpe : ptrsOf (callEntryStateHOLFinite (setVarHOLFinite (nm "err") v2 s2) callee) = some p2 :=
          (ptrsOf_congr rfl).trans hp2
        refine ⟨Γ2, p2, hGe, hpe, argsOK_any (by simp [sgA]) rfl, ⟨o2, ho2⟩, jrNZ_congr rfl hJ2, ?_⟩
        intro m hm p' hp'
        simp only [List.head?_cons, Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hm
        subst hm
        have hpp' : p' = p2 := Option.some.inj (hp'.symm.trans hpe)
        subst hpp'
        exact Ptx.cfOK_of_tgtB (Ptx.ordered_of_G hGe hpe) (Ptx.layout_of_G hGe hpe) htg2
      · intro t _ ht vs hvs callee v st hR
        subst ht
        obtain ⟨⟨Γ2, p2, hG2, hp2, ⟨o2, ho2⟩, hJ2, htg2⟩, hlm2, hlc2⟩ := hP2
        have hlm3 : (setVarHOLFinite (nm "err") v2 s2).locals.lookup (nm "msg") =
            some (.val (.word msg)) := (lk_set_ne _ _ (by decide)).trans hlm2
        have hlc3 : (setVarHOLFinite (nm "err") v2 s2).locals.lookup (nm "child") =
            some (.val (.word child)) := (lk_set_ne _ _ (by decide)).trans hlc2
        rw [evs_cons (ev_lv_eq hlm3) (evs_cons (ev_lv_eq hlc3) evs_nil)] at hvs
        have hGe : G guestC (Hooks.guestHooksR (σ := σ)) Γ2
            (callEntryStateHOLFinite (setVarHOLFinite (nm "err") v2 s2) callee) :=
          (G_locFree hH s2 _ _).mpr hG2
        have hpe : ptrsOf (callEntryStateHOLFinite (setVarHOLFinite (nm "err") v2 s2) callee) = some p2 :=
          (ptrsOf_congr rfl).trans hp2
        have hcf : ∀ m, ([.val (.word msg), .val (.word child)] : List (ValueHOL 64)).head? = some (.val (.word m)) →
            ∀ q, ptrsOf (callEntryStateHOLFinite (setVarHOLFinite (nm "err") v2 s2) callee) = some q →
              CfOK guestC Γ2 (callEntryStateHOLFinite (setVarHOLFinite (nm "err") v2 s2) callee).memory q m := by
          intro m hm p' hp'
          simp only [List.head?_cons, Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hm
          subst hm
          have hpp' : p' = p2 := Option.some.inj (hp'.symm.trans hpe)
          subst hpp'
          exact Ptx.cfOK_of_tgtB (Ptx.ordered_of_G hGe hpe) (Ptx.layout_of_G hGe hpe) htg2
        cases hvs
        obtain ⟨Γ', p1, p2', hc, -, -⟩ := hR (by simp [Good]) (not_abortive_evm v) Γ2 hGe
          ⟨p2, hpe, argsOK_any (by simp [sgA]) rfl⟩
          ⟨⟨o2, ho2⟩, jrNZ_congr rfl hJ2, hcf⟩
        exact ⟨Γ', (G_locFree hH st _ _).mpr (sumCore_G hc),
            jrNZ_locals (jrNZ_sumCore (by decide) (by decide) hc
              (jrNZ_congr rfl hJ2)) _⟩
    exact Inv.CostP.mono (Inv.costP_seq (R := fun _ => True) hcall
      (fun _ _ _ _ _ => trivial)
      (Inv.costP_of_cost (cost_seq (cost_assign _ _ _) (cost_return _)))) (by unfold bThnFast; omega)

theorem cost_pcmK6 {child : BitVec 64} :
    Inv.CostP σ guestCtx (P6 msg child) pcmK6 bK6Fast := by
  have hnormal : Hoare σ guestCtx (P6 msg child)
      (.ite (.cmp .equal (ldW (nm "child") 160) (cw 0)) pcmThen .skip)
      (fun r t => r = none → ∃ Γ, G guestC (Hooks.guestHooksR (σ := σ)) Γ t ∧ JrNZ t) := by
    refine hoare_ite (hoare_post (hoare_pre (pcmThen_nn (P := P6 msg child))
      (fun _ _ h => h.1)) ?_) (hoare_skip ?_)
    · intro r t _ _ h hr
      exact absurd hr h
    · intro s _ h hr
      obtain ⟨⟨Γ, p, hG, hp, ho, hJ, htg⟩, hlm, hlc⟩ := h.1
      exact ⟨Γ, hG, hJ⟩
  unfold pcmK6 pcmK7
  refine Inv.CostP.mono (Inv.costP_seq
    (R := fun s => ∃ Γ, G guestC (Hooks.guestHooksR (σ := σ)) Γ s ∧ JrNZ s)
    (Inv.costP_ite ((cost_pcmThen msg (child := child)).pre fun s _ h => h.1)
      (Inv.costP_of_cost cost_skip)) hnormal
    (Inv.costP_seq (R := fun _ => True) sr_snapshot_costP
      (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _)))) ?_
  unfold bK6Fast bThnFast
  omega

theorem pcm_k5 (hF : FHypsB σ) (hD0 : D0Spec σ) {Bop : Nat} (hM : M < 2 ^ 64)
    (hop : CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "op_dispatch") (sg1 [])
      (PreOpX guestC tEV tCK GP GR M) Bop) :
    Inv.CostP σ guestCtx (J3T M msg tgt) pcmK5 (bk5 M Bop) := by
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  refine Band.costP_decCall (P := J3T M msg tgt) (rn := nm "child") (f := nm "process_message")
    (sh := .one) (args := [lv (nm "msg")]) (k := pcmK6)
    (Pre := fun vs s => ∃ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
      ArgsOK guestC Γ p (sg1 []).params vs ∧ PmPre M vs s Γ)
    (AuthorizationBothEntry.pm_condCost hF hD0 hM hop) ?_ (Entry2.pm_post_closed hM) ?_
  · intro s hs hP vs hvs callee
    obtain ⟨⟨Γ, p, hG, hp, hfo, htg, hb⟩, hl1, hl2⟩ := hP
    rw [evs_cons (ev_lv_eq hl1) evs_nil] at hvs
    cases hvs
    exact ⟨Γ, p, (G_locFree hH s _ _).mpr hG,
      (ptrsOf_congr rfl).trans hp, argsOK_any (by simp [sg1]) rfl, msg, rfl, hfo⟩
  · intro s hs hP vs hvs callee v st hR _ hsh
    obtain ⟨⟨Γ, p, hG, hp, hfo, htg, hb⟩, hl1, hl2⟩ := hP
    rw [evs_cons (ev_lv_eq hl1) evs_nil] at hvs
    cases hvs
    have hGe : G guestC (Hooks.guestHooksR (σ := σ)) Γ (callEntryStateHOLFinite s callee) :=
      (G_locFree hH s _ _).mpr hG
    have hpe : ptrsOf (callEntryStateHOLFinite s callee) = some p := (ptrsOf_congr rfl).trans hp
    obtain ⟨child, rfl, -, ⟨Γ', hG', hob, hk, hb', -, -⟩, -, -, hJ⟩ :=
      hR Γ hGe ⟨msg, rfl, hfo⟩ v rfl
    obtain ⟨p', hp', -⟩ := id hG'
    have htg' : Ptx.TgtB Γ' st.memory msg := tgtB_step hGe hpe htg hk hb' hp'
    refine (cost_pcmK6 msg (child := child)).pre fun t _ ht => ?_
    subst ht
    exact ⟨⟨Γ', p', (G_locFree hH st _ _).mpr hG', (ptrsOf_congr rfl).trans hp',
      hob, jrNZ_congr rfl hJ, htg'⟩, (lk_set_ne _ _ (by decide)).trans hl1, lk_set_self _ _ _⟩

theorem pcm_k4 (hF : FHypsB σ) (hD0 : D0Spec σ) {Bop : Nat} (hM : M < 2 ^ 64)
    (hop : CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "op_dispatch") (sg1 [])
      (PreOpX guestC tEV tCK GP GR M) Bop) :
    Inv.CostP σ guestCtx (J3T M msg tgt) pcmK4 (bk4 M Bop) :=
  Inv.costP_seq (R := J3T M msg tgt)
    (Inv.costP_callD (Dst.in_cost (σ := σ)) fun s _ hP vs hvs callee => by
      obtain ⟨⟨Γ, p, hG, hp, hfo, htg, hb⟩, -, hl2⟩ := hP
      rw [evs_cons (ev_lv_eq hl2) evs_nil] at hvs
      cases hvs
      have hGe : G guestC (Hooks.guestHooksR (σ := σ)) Γ (callEntryStateHOLFinite s callee) :=
        (G_locFree Hooks.guestHooksR_lawful s _ _).mpr hG
      exact ⟨Γ, p, hGe, (ptrsOf_congr rfl).trans hp, argsOK_sgB hb,
        reqOK_jrs incCaps_g hGe (jrNZ_congr rfl hfo.2.2.2.2.1)⟩)
    (j3T_call M msg tgt stSum_inc) (pcm_k5 M msg tgt hF hD0 hM hop)

theorem pcm_k3 (hF : FHypsB σ) (hD0 : D0Spec σ) {Bop : Nat} (hM : M < 2 ^ 64)
    (hop : CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "op_dispatch") (sg1 [])
      (PreOpX guestC tEV tCK GP GR M) Bop) :
    Inv.CostP σ guestCtx (J3T M msg tgt) pcmK3 (bk3 M Bop) :=
  Inv.costP_seq (R := J3T M msg tgt)
    (Inv.costP_callD (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost CompactEntryCosts.cc_ma)
      (fun _ _ _ _ _ _ => trivial))
    (j3T_call M msg tgt (stSum_mac guestCtx_code tabJL_guestR)) (pcm_k4 M msg tgt hF hD0 hM hop)

theorem pcm_k2 (hF : FHypsB σ) (hD0 : D0Spec σ) {Bop : Nat} (hM : M < 2 ^ 64)
    (hop : CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "op_dispatch") (sg1 [])
      (PreOpX guestC tEV tCK GP GR M) Bop) :
    Inv.CostP σ guestCtx (J3T M msg tgt) pcmK2 (bk2 M Bop) :=
  Inv.costP_seq (R := J3T M msg tgt)
    (Inv.costP_callD (Dst.ds_cost (sg := sgB [Hooks.gJn]) (Pre := fun _ _ _ => True)) fun s _ hP vs hvs callee => by
      obtain ⟨⟨Γ, p, hG, hp, hfo, htg, hb⟩, -, hl2⟩ := hP
      rw [evs_cons (ev_lv_eq hl2) evs_nil] at hvs
      cases hvs
      exact ⟨Γ, p, (G_locFree Hooks.guestHooksR_lawful s _ _).mpr hG,
        (ptrsOf_congr rfl).trans hp, argsOK_sgB hb, trivial⟩)
    (j3T_call M msg tgt stSum_ds) (pcm_k3 M msg tgt hF hD0 hM hop)

theorem pcm_k1 (hF : FHypsB σ) (hD0 : D0Spec σ) {Bop : Nat} (hM : M < 2 ^ 64)
    (hop : CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "op_dispatch") (sg1 [])
      (PreOpX guestC tEV tCK GP GR M) Bop) :
    Inv.CostP σ guestCtx (FLT M msg) pcmK1 (bk2 M Bop) := by
  refine Inv.costP_dec (P := FLT M msg) (n := nm "target") (sh := .one)
    (e := ldW (nm "msg") 32) (body := pcmK2) fun s hs hP v hv hsh => ?_
  obtain ⟨⟨Γ, p, hG, hp, hfo, htg⟩, hl⟩ := hP
  have hv' := ev_lLoad_eq (x := "msg") (k := 32) hl hv
  subst hv'
  refine (pcm_k2 M msg (fld s.memory msg 32) hF hD0 hM hop).pre fun t _ ht => ?_
  subst ht
  exact ⟨⟨Γ, p, (G_locFree Hooks.guestHooksR_lawful s _ s.clock).mpr hG,
    (ptrsOf_congr rfl).trans hp, hfo, htg, hfo.1.2 p hp 32 (by simp [msgXOffs])⟩,
    by rw [lk_set_ne _ _ (by decide)]; exact hl, lk_set_self _ _ _⟩

theorem pcm_body (hF : FHypsB σ) (hD0 : D0Spec σ) {Bop : Nat} (hM : M < 2 ^ 64)
    (hop : CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "op_dispatch") (sg1 [])
      (PreOpX guestC tEV tCK GP GR M) Bop) :
    Inv.CostP σ guestCtx (FLT M msg) pcmBody (bk0 M Bop) := by
  refine costP_decCall0 (P := FLT M msg) (P' := FLT M msg) snapCallee (fun _ _ _ _ => trivial)
    snap_spec ?_ (pcm_k1 M msg hF hD0 hM hop)
  intro s callee v st hs hR hsh
  obtain ⟨⟨Γ, p, hG, hp, hfo, htg⟩, hl⟩ := hs
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  have hGe : G guestC (Hooks.guestHooksR (σ := σ)) Γ (callEntryStateHOLFinite s callee) :=
    (G_locFree hH s _ _).mpr hG
  have hpe : ptrsOf (callEntryStateHOLFinite s callee) = some p := (ptrsOf_congr rfl).trans hp
  obtain ⟨Γ', p', hc, hG', hp', hfo', hrun⟩ := fi_rel (M := M) (msg := msg) hR.1 hGe hpe hfo
    (argsOK_any (by simp [sgSn]) rfl) (by simp [sgSn]) (by simp [sgSn])
    (fun c hc => absurd hc (by simp))
    (fun a h => absurd h.2 (by rintro ⟨c, hc, -⟩; exact absurd hc (by simp)))
  have htg' : Ptx.TgtB Γ' st.memory msg :=
    tgtB_step hGe hpe htg (keepH_of_runT hrun) (bkeep_of_runT hrun) hp'
  exact ⟨⟨Γ', p', (G_locFree hH st s.locals st.clock).mpr hG', (ptrsOf_congr rfl).trans hp', hfo', htg'⟩,
    by rw [lk_set_ne _ _ (by decide)]; exact hl⟩

end main

/-- **`process_create_message`'s conditional cost** (band item #25), with `create_finish` priced
conditionally under `Ptx.TgtB`. -/
theorem pcm_condCost (hF : FHypsB σ) (hD0 : D0Spec σ) {M Bop : Nat} (hM : M < 2 ^ 64)
    (hop : CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "op_dispatch") (sg1 [])
      (PreOpX guestC tEV tCK GP GR M) Bop) :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "process_create_message")
      (sg1 []) (PmPreT M) (pcmB M Bop) := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, rfl, -, hlk⟩ := lookupCode_one code_pcm hl
  rintro s hs ⟨hloc, Γ, p, hG, hp, hargs, msg, hvs, hfo, htg⟩ hg
  obtain rfl : A = .val (.word msg) := List.head_eq_of_cons_eq hvs
  refine (Inv.CostP.mono (pcm_body M msg hF hD0 hM hop) ?_) s hs
    ⟨⟨Γ, p, hG, hp, hfo, htg⟩, by rw [hloc]; exact hlk⟩ hg
  unfold bk0 bk2 bk3 bk4 bk5 pcmB
  omega

end AuthorizationBothEntry2

#print axioms AuthorizationBothEntry2.pcm_condCost
