import InitECandidate.Solver.MemSafe.Frames.CreateFin
import InitECandidate.Solver.MemSafe.Frames.GcrC2

/-!
# `create_finish` under `G`: the cost

The memory-safety proof of `create_finish` (`cf_tail`, `cf_gas`, `cf_hoare` in `CreateFin.lean`) is
paired with its cost (`HC = HoareG ∧ CostP`). `set_code` is priced by a conditional cost at the
summary precondition the proof establishes at the call (`G`, the `buf 20` target block, `JrNZ`, the
length bound); every other callee takes its all-states price.
-/

set_option maxRecDepth 100000
set_option linter.unusedTactic false
set_option linter.unreachableTactic false
set_option linter.unusedSectionVars false
set_option linter.unusedVariables false
set_option cbv.warning false

namespace InitECandidate.Solver.MemSafe.Frames
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe.Types InitECandidate.Solver.MemSafe.Struct
open InitECandidate.Solver.MemSafe.Helpers

variable {σ : Type} {X : Ctx 64}

theorem hc_ret {P : State σ → Prop} {Q : Option (PanSemResultExact 64) → State σ → Prop} {e : ExpHOL 64}
    (h : ∀ s, InCtx s X → P s → ∀ v, ev s e = some v →
      Q (some (.returned v)) (emptyLocalsHOLFinite s)) : HC σ X P (.return e) Q 0 :=
  ⟨hoareG_return h, Inv.costP_of_cost (cost_return e)⟩

theorem hc_raise {P : State σ → Prop} {Q : Option (PanSemResultExact 64) → State σ → Prop}
    {x : MlS} {e : ExpHOL 64}
    (h : ∀ s, InCtx s X → P s → ∀ v, ev s e = some v →
      Q (some (.exception x v)) (emptyLocalsHOLFinite s)) : HC σ X P (.raise x e) Q 0 :=
  ⟨hoareG_raise h, Inv.costP_of_cost (cost_raise x e)⟩

/-- The bound of `create_finish`'s body. -/
def bCfBody (Bw Bcg Bcs Ba Bm Bsc : Nat) : Nat :=
  max (max 0 0) 0 + (max 0 0 + (1 + Bw + ((1 + Bcg + 0) + ((1 + Bcs + 0) +
    (1 + Ba + ((1 + Bm + 0) + ((1 + Bsc + 0) + 0)))))))

section cft
variable {H : Hooks σ} {gw : List MlS} {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs} {e0 : Obj}

theorem hcf_tail (hF : FoldOK σ X guestC H) (hD : DrvCfg guestC H tEV tCK)
    (hsc : SumSpecA σ X guestC H (nm "set_code") (sgSet gw) (fun vs s _ => JrNZ s ∧ CodeLen vs)
      (PWtopM tEV tCK []) (fun _ _ _ _ _ _ => True))
    {Ba Bm Bsc : Nat} (ca : CalleeCost σ X (nm "alloc") Ba) (cm : CalleeCost σ X (nm "memcpy") Bm)
    (csc : CondCost σ X guestC H (nm "set_code") (sgSet gw) (fun vs s _ => JrNZ s ∧ CodeLen vs) Bsc)
    (hord0 : p0.Ordered) (hL0 : Layout guestC p0 Γ0) (he0 : EvRun tEV Γ0 s0 e0)
    (hsz0 : 280 ≤ e0.size) {Mw : BitVec 64} (hcf : CfOK guestC Γ0 s0.memory p0 Mw)
    (hJ0 : JrNZ s0) {Nn Cc : BitVec 64} :
    HC σ X (fun u => u.locals.lookup (nm "n") = some (.val (.word Nn)) ∧
        u.locals.lookup (nm "code") = some (.val (.word Cc)) ∧ Nn.toNat ≤ 65536 ∧
        u.locals.lookup (nm "msg") = some (.val (.word Mw)) ∧
        ∃ Γ, Trk guestC H Γ0 s0 p0 (PWf e0 Γ0) Γ u ∧ GS u.memory e0.base ≤ GS s0.memory e0.base)
      cfTail (QC H gw Γ0 s0 p0 e0) (1 + Ba + ((1 + Bm + 0) + ((1 + Bsc + 0) + 0))) := by
  have hH := hD.fc.hooks
  have hA : AllocG guestC := ⟨fun g hg => (hF.hAC g hg).1, fun g hg => (hF.hAC g hg).2⟩
  have hxA : NoExc σ X (nm "alloc") := HtabEntries.noExc_htabX hF.hX _ (by decide)
  have hxM : NoExc σ X (nm "memcpy") := HtabEntries.noExc_htabX hF.hX _ (by decide)
  have habrt : ∀ {r : PanSemResultExact 64}, (Good (some r) → (∃ v, r = .returned v) ∨ Abortive r) →
      MemSafe.Abn r → Abortive r := by
    intro r h hab
    rcases h (good_of_abn hab) with ⟨v, rfl⟩ | h
    · rcases hab with ⟨_, _, h⟩ | ⟨_, h⟩ <;> cases h
    · exact h
  refine hc_decCall (Pre := fun _ _ => True) (FunSpec.and (allocSpec_alloc hF.hX) (FunSpec.and hxA (funSpec_dom _)))
    (Inv.calleeCostP_of_calleeCost ca) (fun _ _ _ _ _ _ => trivial) ?_ ?_
  · intro s _ ⟨hn, hc, hN, hml, Γ, hT, hgs⟩ vs hvs callee v st ⟨hAl, _, hd, hbe⟩ _ _
    have hev : evs s [.op .add [lv (nm "n"), cw 8]] = some [.val (.word (Nn + BitVec.ofNat 64 8))] :=
      evs_cons (ev_add2 (lv_of rfl hn) (ev_cw s 8)) evs_nil
    rw [hev] at hvs
    cases hvs
    obtain ⟨p, hps, hmo0, -, -, ⟨q0, hq0, hord, hL, -⟩, -⟩ := id hT
    rw [hps] at hq0
    cases hq0
    have hpe : ptrsOf (callEntryStateHOLFinite s callee) = some p := by
      rw [show ptrsOf (callEntryStateHOLFinite s callee) = ptrsOf s from ptrsOf_congr rfl]; exact hps
    obtain ⟨hm, hgl, p', hp', hord', hmo, hret⟩ := hAl (by simp [Good]) _ p rfl hpe hord
    obtain ⟨q, rfl, hq8, hlive, hna⟩ := hret _ rfl
    have hN8 : (Nn + BitVec.ofNat 64 8).toNat = Nn.toNat + 8 := by
      rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by decide : 8 < 2 ^ 64),
        Nat.mod_eq_of_lt (by omega)]
    rw [hN8] at hlive hna
    have hT1 := trk_alloc hH hA hT rfl rfl hpe hm hgl hp' hord' hmo hd hbe
    have hblk : ∀ a, q.toNat ≤ a → a < q.toNat + Nn.toNat →
        ¬ InObj Γ a ∧ ¬ p0.Allocated a ∧ p'.Allocated a := fun a h1 h2 =>
      ⟨fun hio => hna a h1 (by omega) (allocated_of_inObj hL hio),
        notAlloc_mono hmo0 (hna a h1 (by omega)),
        Or.inl ⟨by have := hlive.1; omega, by have := hlive.2; omega⟩⟩
    refine hc_conseq (Q := QC H gw Γ0 s0 p0 e0) ?_ (fun _ _ h => h)
      (fun r t _ _ h => qc_locals hH h _)
    set u1 := setVarHOLFinite (nm "stored_code") (.val (.word q)) { st with locals := s.locals }
      with hu1
    have hT1' : Trk guestC H Γ0 s0 p0 (PWf e0 Γ0) Γ u1 := trk_congr hH hT1 rfl rfl rfl rfl
    have hgs1 : GS u1.memory e0.base ≤ GS s0.memory e0.base := by
      rw [show u1.memory = s.memory from hm]; exact hgs
    have hsq : u1.locals.lookup (nm "stored_code") = some (.val (.word q)) := lk_set_self _ _ _
    have hcq : u1.locals.lookup (nm "code") = some (.val (.word Cc)) :=
      (lk_set_ne _ _ (by decide)).trans hc
    have hnq : u1.locals.lookup (nm "n") = some (.val (.word Nn)) :=
      (lk_set_ne _ _ (by decide)).trans hn
    have hmq : u1.locals.lookup (nm "msg") = some (.val (.word Mw)) :=
      (lk_set_ne _ _ (by decide)).trans hml
    refine hc_seq (R := fun r u => (r = none ∧ u.locals = u1.locals ∧
        ∃ Γ', Trk guestC H Γ0 s0 p0 (PWf e0 Γ0) Γ' u ∧ GS u.memory e0.base ≤ GS s0.memory e0.base) ∨
        (r ≠ none ∧ QC H gw Γ0 s0 p0 e0 r u)) ?_
      (fun r t _ hr _ h => h.elim (fun h => absurd h.1 hr) (fun h => h.2)) ?_
    · refine hc_callD (Pre := fun _ _ => True) (FunSpec.and (sumSpec_rel (summ_memcpy hH tagSlots_guestC hF.hX hF.hal))
        (FunSpec.and hxM (funSpec_dom _))) (Inv.calleeCostP_of_calleeCost cm) (fun _ _ _ _ _ _ => trivial) ?_ ?_
      · intro s' _ hs' vs hvs callee v st2 ⟨hS, _, hd2, hbe2⟩ _
        rw [hs'] at hvs hS hd2 hbe2 ⊢
        have hev : evs u1 [lv (nm "stored_code"), lv (nm "code"), lv (nm "n")] =
            some [.val (.word q), .val (.word Cc), .val (.word Nn)] :=
          evs_cons (lv_of rfl hsq) (evs_cons (lv_of rfl hcq) (evs_cons (lv_of rfl hnq) evs_nil))
        rw [hev] at hvs
        cases hvs
        have hG1 := trk_G hT1'
        have hGe : G guestC H Γ (callEntryStateHOLFinite u1 callee) := (G_locFree hH u1 _ _).mpr hG1
        have hpu : ptrsOf u1 = some p' := by
          rw [show ptrsOf u1 = ptrsOf st from ptrsOf_congr rfl]; exact hp'
        have hpe1 : ptrsOf (callEntryStateHOLFinite u1 callee) = some p' := by
          rw [show ptrsOf (callEntryStateHOLFinite u1 callee) = ptrsOf u1 from ptrsOf_congr rfl]; exact hpu
        have hov : ∀ a, Overlap q.toNat (1 * Nn.toNat + 0) a → q.toNat ≤ a.toNat ∧ a.toNat < q.toNat + Nn.toNat :=
          fun a ⟨h8, h1, h2⟩ => ⟨by omega, by omega⟩
        have hargs : ArgsOK guestC Γ p' sigMemcpy.params
            [.val (.word q), .val (.word Cc), .val (.word Nn)] := by
          refine ⟨rfl, fun i pt w hpt hw => ?_⟩
          rcases i with _ | _ | _ | i <;> simp [sigMemcpy] at hpt hw <;> subst hpt <;> subst hw
          · exact ⟨q, Nn, rfl, rfl, fun a ha => Or.inr ⟨(hblk _ (hov a ha).1 (hov a ha).2).1,
              (hblk _ (hov a ha).1 (hov a ha).2).2.2⟩⟩
          · trivial
          · trivial
        obtain ⟨Γ', q1, q2, hc', -⟩ := hS (by simp [Good]) Γ hGe ⟨p', hpe1, hargs⟩ trivial
        have hq1 : q1 = p' := by have := hc'.1; rw [hpe1] at this; exact (Option.some.inj this).symm
        subst hq1
        have hT2 := trk_call hT1' hord0 hL0 rfl rfl hc' (fun g _ => by simp [sigMemcpy])
          (fun a ha => Or.inr (Or.inl (hblk _ (hov a (argCells_memcpy (gr := false) ha)).1
            (hov a (argCells_memcpy (gr := false) ha)).2).2.1)) (fun a _ h => h.elim) hd2 hbe2
        obtain ⟨e1, he1, hb1, ht1, hs1⟩ := trk_ext hT1' e0 he0.1
        obtain ⟨pp, -, hordp, hLp, -⟩ := id hG1
        have hac : ∀ a, ArgCells sigMemcpy.params [.val (.word q), .val (.word Cc), .val (.word Nn)] a →
            ¬ ProtCell guestC Γ a := by
          rintro a ha ⟨o, ho, k, hk, -, he⟩
          have hov' := hov a (argCells_memcpy (gr := false) ha)
          exact (hblk _ hov'.1 hov'.2).1 (by rw [he]; exact cell_in hordp hLp ho hk)
        have hgs2 := gs_keep hc' hGe hac he1 (ht1.trans he0.2.1) (le_trans hsz0 hs1) (fun _ _ h => h)
        rw [hb1] at hgs2
        exact Or.inl ⟨rfl, rfl, Γ', trk_congr hH hT2 rfl rfl rfl rfl, by
          show GS st2.memory e0.base ≤ _
          rw [hgs2]; exact hgs1⟩
      · intro s' _ _ vs _ callee r st2 ⟨_, hx, _⟩ _ habn
        refine Or.inr ⟨by simp, fun rr hrr hna => ?_⟩
        simp only [Option.some.injEq] at hrr
        subst hrr
        exact absurd (habrt hx habn) hna
    · refine hc_pre (P := fun u => u.locals = u1.locals ∧ ∃ Γ', Trk guestC H Γ0 s0 p0 (PWf e0 Γ0) Γ' u ∧
          GS u.memory e0.base ≤ GS s0.memory e0.base) ?_
        (fun u _ h => h.elim (fun h => h.2) (fun h => absurd rfl h.1))
      have preSC : ∀ s', s'.locals.lookup (nm "msg") = some (.val (.word Mw)) →
          s'.locals.lookup (nm "n") = some (.val (.word Nn)) →
          (∃ Γ', Trk guestC H Γ0 s0 p0 (PWf e0 Γ0) Γ' s' ∧
          GS s'.memory e0.base ≤ GS s0.memory e0.base) → ∀ vs,
          evs s' [lLoad "msg" 32, lv (nm "stored_code"), lv (nm "n")] = some vs → ∀ callee,
          ∃ Γ p, G guestC H Γ (callEntryStateHOLFinite s' callee) ∧
            ptrsOf (callEntryStateHOLFinite s' callee) = some p ∧
            ArgsOK guestC Γ p (sgSet gw).params vs ∧
            (JrNZ (callEntryStateHOLFinite s' callee) ∧ CodeLen vs) := by
        intro s' hlm hln ⟨Γ', hT', hgs'⟩ vs hvs callee
        obtain ⟨v1, vs1, rfl, hv1, hvs1⟩ := evs_cons_inv hvs
        obtain ⟨v2, vs2, rfl, -, hvs2⟩ := evs_cons_inv hvs1
        obtain ⟨v3, vs3, rfl, hv3, hvs3⟩ := evs_cons_inv hvs2
        have hv3' : v3 = .val (.word Nn) := by
          rw [lv_of rfl hln] at hv3; exact (Option.some.inj hv3).symm
        subst hv3'
        have h3 : vs3 = [] := by
          have : evs s' ([] : List (ExpHOL 64)) = some [] := evs_nil
          rw [this] at hvs3; exact (Option.some.inj hvs3).symm
        subst h3
        have hv1' := ev_lLoad_eq hlm hv1
        subst hv1'
        have hGs := trk_G hT'
        have hGe : G guestC H Γ' (callEntryStateHOLFinite s' callee) := (G_locFree hH s' _ _).mpr hGs
        obtain ⟨pp, hpp, hordp, hLp, -⟩ := id hGs
        have hpe : ptrsOf (callEntryStateHOLFinite s' callee) = some pp := by
          rw [show ptrsOf (callEntryStateHOLFinite s' callee) = ptrsOf s' from ptrsOf_congr rfl]; exact hpp
        have hbuf : BufOK guestC Γ' pp (fld s'.memory Mw 32).toNat 20 := cf_buf hT' hord0 hL0 hcf hpp
        have hJs : JrNZ (callEntryStateHOLFinite s' callee) :=
          jrNZ_congr (s := s') rfl (trk_jrNZ hT' hJ0)
        exact ⟨Γ', pp, hGe, hpe, argsOK_set hbuf, hJs, Nn, rfl, by omega⟩
      have key : ∀ s', s'.locals.lookup (nm "msg") = some (.val (.word Mw)) →
          s'.locals.lookup (nm "n") = some (.val (.word Nn)) →
          (∃ Γ', Trk guestC H Γ0 s0 p0 (PWf e0 Γ0) Γ' s' ∧
          GS s'.memory e0.base ≤ GS s0.memory e0.base) → ∀ vs,
          evs s' [lLoad "msg" 32, lv (nm "stored_code"), lv (nm "n")] = some vs → ∀ callee r st3,
          SumRelA guestC H (sgSet gw) (fun vs s _ => JrNZ s ∧ CodeLen vs) (PWtopM tEV tCK [])
            (fun _ _ _ _ _ _ => True) vs (callEntryStateHOLFinite s' callee) r st3 →
          st3.memaddrs = s'.memaddrs → st3.be = s'.be → Good (some r) → ¬ Abortive r →
          KC H gw Γ0 s0 p0 e0 st3 := by
        intro s' hlm hln ⟨Γ', hT', hgs'⟩ vs hvs callee r st3 hR hd3 hbe3 hg hna
        obtain ⟨v1, vs1, rfl, hv1, hvs1⟩ := evs_cons_inv hvs
        obtain ⟨v2, vs2, rfl, -, hvs2⟩ := evs_cons_inv hvs1
        obtain ⟨v3, vs3, rfl, hv3, hvs3⟩ := evs_cons_inv hvs2
        have hv3' : v3 = .val (.word Nn) := by
          rw [lv_of rfl hln] at hv3; exact (Option.some.inj hv3).symm
        subst hv3'
        have h3 : vs3 = [] := by
          have : evs s' ([] : List (ExpHOL 64)) = some [] := evs_nil
          rw [this] at hvs3; exact (Option.some.inj hvs3).symm
        subst h3
        have hv1' := ev_lLoad_eq hlm hv1
        subst hv1'
        have hGs := trk_G hT'
        have hGe : G guestC H Γ' (callEntryStateHOLFinite s' callee) := (G_locFree hH s' _ _).mpr hGs
        obtain ⟨pp, hpp, hordp, hLp, -⟩ := id hGs
        have hpe : ptrsOf (callEntryStateHOLFinite s' callee) = some pp := by
          rw [show ptrsOf (callEntryStateHOLFinite s' callee) = ptrsOf s' from ptrsOf_congr rfl]; exact hpp
        -- the target block (`BufOK 20`, the `buf 20` argument)
        have hbuf : BufOK guestC Γ' pp (fld s'.memory Mw 32).toNat 20 := cf_buf hT' hord0 hL0 hcf hpp
        have hJs : JrNZ (callEntryStateHOLFinite s' callee) :=
          jrNZ_congr (s := s') rfl (trk_jrNZ hT' hJ0)
        have hac : ∀ a, ArgCells (sgSet gw).params [.val (.word (fld s'.memory Mw 32)), v2, .val (.word Nn)] a →
            ¬ ProtCell guestC Γ' a := fun a ha => bufOK_noProt hordp hLp hbuf (argCells_set ha)
        obtain ⟨Γ'', q1, q2, hc3, -⟩ := hR hg hna Γ' hGe ⟨pp, hpe, argsOK_set hbuf⟩ ⟨hJs, Nn, rfl, by omega⟩
        have hq1 : q1 = pp := by have := hc3.1; rw [hpe] at this; exact (Option.some.inj this).symm
        subst hq1
        have hT3 := trkG_call (gw := gw) hT' hord0 hL0 rfl rfl hc3 (fun g _ h => h)
          (fun a ha => cf_argW hT' hbuf (argCells_set ha)) (by
            rintro a ⟨o, ho, k, hk, hpr, he⟩ hpw
            subst he
            have hnf : NoFrameCell tEV tCK Γ' (o.cell k) := by
              rcases hpw.1 with ⟨e, -, k', hk', -⟩ | h
              · simp at hk'
              · exact h
            have hnm : NoMsgCell Γ' (o.cell k) := hpw.2
            rcases cell_back hT' hord0 hL0 ho hk with ⟨o0, ho0, hb0, ht0, hk0⟩ | hfr
            · refine Or.inr (Or.inr (Or.inl ⟨⟨o0, ho0, k, hk0, by rw [ht0]; exact hpr,
                by unfold Obj.cell; rw [hb0]⟩, Or.inr ?_, ?_⟩))
              · intro x hx hxt ⟨hin1, hin2⟩
                obtain ⟨x', hx', hxb, hxt', hxs⟩ := trk_ext hT' x hx
                refine hnf x' hx' (by rw [hxt']; exact hxt) ⟨?_, ?_⟩
                · unfold Obj.lo at hin1 ⊢; rw [hxb]; exact hin1
                · unfold Obj.hi at hin2 ⊢; rw [hxb]; omega
              · intro x hx hxt ⟨hin1, hin2⟩
                obtain ⟨x', hx', hxb, hxt', hxs⟩ := trk_ext hT' x hx
                refine hnm x' hx' (by rw [hxt']; exact hxt) ⟨?_, ?_⟩
                · unfold Obj.lo at hin1 ⊢; rw [hxb]; exact hin1
                · unfold Obj.hi at hin2 ⊢; rw [hxb]; omega
            · exact Or.inr (Or.inl hfr)) hd3 hbe3
        obtain ⟨e1, he1, hb1, ht1, hs1⟩ := trk_ext hT' e0 he0.1
        have hgs3 := gs_keep hc3 hGe hac he1
          (ht1.trans he0.2.1) (le_trans hsz0 hs1) (by
            intro k hk h
            rcases h.1 with ⟨e, -, k', hk', -⟩ | h
            · simp at hk'
            · exact h e1 he1 (Or.inl (ht1.trans he0.2.1))
                (inO_cell hordp hLp he1 (k := 8 * k) (by rcases hk with rfl | rfl <;> omega)))
        rw [hb1] at hgs3
        exact ⟨Γ'', hT3, by rw [hgs3]; exact hgs'⟩
      refine hc_seq (R := fun r u => (r = none ∧ KC H gw Γ0 s0 p0 e0 u) ∨
          (r ≠ none ∧ QC H gw Γ0 s0 p0 e0 r u)) ?_
        (fun r t _ hr _ h => h.elim (fun h => absurd h.1 hr) (fun h => h.2)) ?_
      · refine hc_callD (FunSpec.and (sumSpecA_rel hsc) (funSpec_dom _)) csc
          (fun s' _ ⟨hl', hK⟩ vs hvs callee => preSC s' (by rw [hl']; exact hmq) (by rw [hl']; exact hnq) hK vs hvs callee) ?_ ?_
        · intro s' _ ⟨hl', hK⟩ vs hvs callee v st3 ⟨hR, hd3, hbe3⟩ _
          obtain ⟨Γ'', hT3, hgs3⟩ := key s' (by rw [hl']; exact hmq) (by rw [hl']; exact hnq) hK vs hvs callee _ st3 hR
            hd3 hbe3 (by simp [Good]) (not_abortive_ret v)
          exact Or.inl ⟨rfl, Γ'', trkG_congr hH hT3 rfl rfl rfl rfl, hgs3⟩
        · intro s' _ ⟨hl', hK⟩ vs hvs callee r st3 ⟨hR, hd3, hbe3⟩ _ habn
          refine Or.inr ⟨by simp, fun rr hrr hna => ?_⟩
          simp only [Option.some.injEq] at hrr
          subst hrr
          obtain ⟨Γ'', hT3, hgs3⟩ := key s' (by rw [hl']; exact hmq) (by rw [hl']; exact hnq) hK vs hvs callee _ st3 hR
            hd3 hbe3 (good_of_abn habn) hna
          exact ⟨Γ'', trkG_congr hH hT3 rfl rfl rfl rfl, hgs3⟩
      · refine hc_ret fun u _ h v _ rr _ _ => ?_
        rcases h with ⟨_, Γ'', hT3, hgs3⟩ | ⟨h, -⟩
        · exact ⟨Γ'', trkG_congr hH hT3 rfl rfl rfl rfl, hgs3⟩
        · exact absurd rfl h
  · intro s _ _ vs _ callee r st ⟨_, hx, _⟩ _ habn rr hrr hna
    simp only [Option.some.injEq] at hrr
    subst hrr
    exact absurd (habrt hx habn) hna

end cft

section cfg
variable {H : Hooks σ} {gw : List MlS} {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs} {e0 : Obj}

theorem hcf_gas (hF : FoldOK σ X guestC H) (hD : DrvCfg guestC H tEV tCK)
    (hsc : SumSpecA σ X guestC H (nm "set_code") (sgSet gw) (fun vs s _ => JrNZ s ∧ CodeLen vs)
      (PWtopM tEV tCK []) (fun _ _ _ _ _ _ => True))
    {Bw Bcg Bcs Ba Bm Bsc : Nat} (cwo : CalleeCost σ X (nm "words_of") Bw)
    (ccg : CalleeCost σ X (nm "charge_gas") Bcg) (ccs : CalleeCost σ X (nm "charge_state_gas") Bcs)
    (ca : CalleeCost σ X (nm "alloc") Ba) (cm : CalleeCost σ X (nm "memcpy") Bm)
    (csc : CondCost σ X guestC H (nm "set_code") (sgSet gw) (fun vs s _ => JrNZ s ∧ CodeLen vs) Bsc)
    (hord0 : p0.Ordered) (hL0 : Layout guestC p0 Γ0) (he0 : EvRun tEV Γ0 s0 e0)
    (hsz0 : 280 ≤ e0.size) {Mw : BitVec 64} (hcf : CfOK guestC Γ0 s0.memory p0 Mw)
    (hJ0 : JrNZ s0) {Nn Cc : BitVec 64} :
    HC σ X (TP H Γ0 s0 p0 e0 Mw Nn Cc) cfGas (QC H gw Γ0 s0 p0 e0)
      (1 + Bw + ((1 + Bcg + 0) + ((1 + Bcs + 0) + (1 + Ba + ((1 + Bm + 0) + ((1 + Bsc + 0) + 0)))))) := by
  have hH := hD.fc.hooks
  refine hc_decCall (Pre := fun _ _ => True) (FunSpec.and (pure_words_of hF.hX) (funSpec_dom _))
    (Inv.calleeCostP_of_calleeCost cwo) (fun _ _ _ _ _ _ => trivial) ?_ ?_
  · intro s _ hs vs _ callee v st ⟨hR, hd, hbe⟩ _ _
    obtain ⟨hm, hg, v', hv', -⟩ := hR (by simp [Good])
    cases hv'
    refine hc_conseq (Q := QC H gw Γ0 s0 p0 e0) ?_ (fun _ _ h => h)
      (fun r t _ _ h => qc_locals hH h _)
    have hs3 : TP H Γ0 s0 p0 e0 Mw Nn Cc
        (setVarHOLFinite (nm "w") v { st with locals := s.locals }) := by
      obtain ⟨hn, hc, hN, hml, Γ, hT, hgs⟩ := hs
      exact ⟨(lk_set_ne _ _ (by decide)).trans hn, (lk_set_ne _ _ (by decide)).trans hc, hN,
        (lk_set_ne _ _ (by decide)).trans hml, Γ,
        trk_congr hH hT hm hg hd hbe, by rw [show (setVarHOLFinite (nm "w") v
          { st with locals := s.locals }).memory = s.memory from hm]; exact hgs⟩
    refine hc_pre (P := TP H Γ0 s0 p0 e0 Mw Nn Cc) ?_ (fun u _ hu => by rw [hu]; exact hs3)
    refine hc_seq (R := fun r u => (r = none ∧ TP H Γ0 s0 p0 e0 Mw Nn Cc u) ∨
        (r ≠ none ∧ QC H gw Γ0 s0 p0 e0 r u)) ?_
      (fun r t _ hr _ h => h.elim (fun h => absurd h.1 hr) (fun h => h.2)) ?_
    · refine hc_callD (Pre := fun _ _ => True) (FunSpec.and (charge_spec hF.hX) (funSpec_dom _))
        (Inv.calleeCostP_of_calleeCost ccg) (fun _ _ _ _ _ _ => trivial) ?_ ?_
      · intro s' _ hs' vs _ callee v st' ⟨hR, hd, hbe⟩ _
        obtain ⟨e, a, -, he, hg, hcase⟩ := hR (by simp [Good])
        obtain ⟨-, -, -, -, Γ, hT, -⟩ := id hs'
        rw [show gword (callEntryStateHOLFinite s' callee) nmEv = gword s' nmEv from rfl,
          trk_ev hT he0.2.2, Option.some.injEq] at he
        subst he
        rcases hcase with ⟨hr, -, -⟩ | ⟨-, hle, hm⟩
        · cases hr
        · have hmod : ModifiesOnly (fun a => ∃ k ∈ [8, 23], a = e0.base + BitVec.ofNat 64 (8 * k))
              s'.memory st'.memory := by
            rw [hm]
            exact modifiesOnly_upd (modifiesOnly_upd (modifiesOnly_refl _ _) ⟨8, by simp, rfl⟩ _)
              ⟨23, by simp, rfl⟩ _
          obtain ⟨Γ', hT', hgs'⟩ := tp_gas hD hord0 hL0 he0 hsz0 hs' (by simp [gasKs]) hmod hg hd hbe
            (by rw [hm]; exact gs_charge hle)
          obtain ⟨hn, hc, hN, hml, -⟩ := hs'
          exact Or.inl ⟨rfl, hn, hc, hN, hml, Γ', trk_congr hH hT' rfl rfl rfl rfl, hgs'⟩
      · intro s' _ hs' vs _ callee r st' ⟨hR, hd, hbe⟩ _ habn
        obtain ⟨e, a, -, -, hg, hcase⟩ := hR (good_of_abn habn)
        rcases hcase with ⟨-, -, hm⟩ | ⟨hr, -, -⟩
        · obtain ⟨-, -, -, -, Γ, hT, hgs⟩ := hs'
          exact Or.inr ⟨by simp, qc_of_trk (trk_congr hH hT hm hg hd hbe) (by
            show GS st'.memory e0.base ≤ _; rw [hm]; exact hgs)⟩
        · subst hr; rcases habn with ⟨_, _, h⟩ | ⟨_, h⟩ <;> cases h
    · refine hc_pre (P := TP H Γ0 s0 p0 e0 Mw Nn Cc) ?_
        (fun u _ h => h.elim (fun h => h.2) (fun h => absurd rfl h.1))
      refine hc_seq (R := fun r u => (r = none ∧ TP H Γ0 s0 p0 e0 Mw Nn Cc u) ∨
          (r ≠ none ∧ QC H gw Γ0 s0 p0 e0 r u)) ?_
        (fun r t _ hr _ h => h.elim (fun h => absurd h.1 hr) (fun h => h.2)) ?_
      · refine hc_callD (Pre := fun _ _ => True) (FunSpec.and (csg_spec hF.hX) (funSpec_dom _))
          (Inv.calleeCostP_of_calleeCost ccs) (fun _ _ _ _ _ _ => trivial) ?_ ?_
        · intro s' _ hs' vs _ callee v st' ⟨hR, hd, hbe⟩ _
          obtain ⟨e, a, -, he, hg, hcase⟩ := hR (by simp [Good])
          obtain ⟨-, -, -, -, Γ, hT, -⟩ := id hs'
          rw [show gword (callEntryStateHOLFinite s' callee) nmEv = gword s' nmEv from rfl,
            trk_ev hT he0.2.2, Option.some.injEq] at he
          subst he
          have hgs := gs_csg hcase
          have hmod : ModifiesOnly (fun a => ∃ k ∈ [9, 8, 24], a = e0.base + BitVec.ofNat 64 (8 * k))
              s'.memory st'.memory := by
            rcases hcase with ⟨-, -, hm⟩ | ⟨-, -, -, hm⟩ | ⟨-, -, hr, -⟩
            · rw [hm]; exact modifiesOnly_upd (modifiesOnly_refl _ _) ⟨9, by simp, rfl⟩ _
            · rw [hm]
              unfold csgMem
              exact modifiesOnly_upd (modifiesOnly_upd (modifiesOnly_upd (modifiesOnly_refl _ _)
                ⟨9, by simp, rfl⟩ _) ⟨8, by simp, rfl⟩ _) ⟨24, by simp, rfl⟩ _
            · cases hr
          obtain ⟨Γ', hT', hgs'⟩ := tp_gas hD hord0 hL0 he0 hsz0 hs' (by simp [gasKs]) hmod hg hd hbe hgs
          obtain ⟨hn, hc, hN, hml, -⟩ := hs'
          exact Or.inl ⟨rfl, hn, hc, hN, hml, Γ', trk_congr hH hT' rfl rfl rfl rfl, hgs'⟩
        · intro s' _ hs' vs _ callee r st' ⟨hR, hd, hbe⟩ _ habn
          obtain ⟨e, a, -, -, hg, hcase⟩ := hR (good_of_abn habn)
          rcases hcase with ⟨-, hr, -⟩ | ⟨-, -, hr, -⟩ | ⟨-, -, -, hm⟩
          · subst hr; rcases habn with ⟨_, _, h⟩ | ⟨_, h⟩ <;> cases h
          · subst hr; rcases habn with ⟨_, _, h⟩ | ⟨_, h⟩ <;> cases h
          · obtain ⟨-, -, -, -, Γ, hT, hgs⟩ := hs'
            exact Or.inr ⟨by simp, qc_of_trk (trk_congr hH hT hm hg hd hbe) (by
              show GS st'.memory e0.base ≤ _; rw [hm]; exact hgs)⟩
      · exact hc_pre (hcf_tail hF hD hsc ca cm csc hord0 hL0 he0 hsz0 hcf hJ0)
          (fun u _ h => h.elim (fun h => h.2) (fun h => absurd rfl h.1))
  · intro s _ _ vs _ callee r st ⟨hR, _⟩ _ habn
    obtain ⟨-, -, v', hv', -⟩ := hR (good_of_abn habn)
    subst hv'
    rcases habn with ⟨_, _, h⟩ | ⟨_, h⟩ <;> cases h

end cfg

section cfh
variable {H : Hooks σ} {gw : List MlS} {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs} {e0 : Obj}

/-- **The body of `create_finish`.** -/
theorem hcf_hoare (hF : FoldOK σ X guestC H) (hD : DrvCfg guestC H tEV tCK)
    (hsc : SumSpecA σ X guestC H (nm "set_code") (sgSet gw) (fun vs s _ => JrNZ s ∧ CodeLen vs)
      (PWtopM tEV tCK []) (fun _ _ _ _ _ _ => True))
    {Bw Bcg Bcs Ba Bm Bsc : Nat} (cwo : CalleeCost σ X (nm "words_of") Bw)
    (ccg : CalleeCost σ X (nm "charge_gas") Bcg) (ccs : CalleeCost σ X (nm "charge_state_gas") Bcs)
    (ca : CalleeCost σ X (nm "alloc") Ba) (cm : CalleeCost σ X (nm "memcpy") Bm)
    (csc : CondCost σ X guestC H (nm "set_code") (sgSet gw) (fun vs s _ => JrNZ s ∧ CodeLen vs) Bsc)
    (hG0 : G guestC H Γ0 s0) (hp0 : ptrsOf s0 = some p0) (hord0 : p0.Ordered)
    (hL0 : Layout guestC p0 Γ0) (he0 : EvRun tEV Γ0 s0 e0) (hsz0 : 280 ≤ e0.size)
    {Mw : BitVec 64} (hMl : s0.locals.lookup (nm "msg") = some (.val (.word Mw)))
    (hcf : CfOK guestC Γ0 s0.memory p0 Mw) (hJ0 : JrNZ s0) :
    HC σ X (fun u => u = s0) cfBody (QC H gw Γ0 s0 p0 e0) (bCfBody Bw Bcg Bcs Ba Bm Bsc) := by
  have hH := hD.fc.hooks
  have hT0 : Trk guestC H Γ0 s0 p0 (PWf e0 Γ0) Γ0 s0 := trk_refl hG0 hp0
  refine hc_dec fun s1 _ hs1 v hv _ => ?_
  rw [hs1] at hv ⊢
  obtain ⟨Cc, rfl⟩ := ev_load_word hv
  refine hc_conseq (Q := QC H gw Γ0 s0 p0 e0) ?_ (fun _ _ h => h) (fun r t _ _ h => qc_locals hH h _)
  refine hc_dec fun s2 _ hs2 v2 hv2 _ => ?_
  rw [hs2] at hv2 ⊢
  obtain ⟨Nn, rfl⟩ := ev_load_word hv2
  refine hc_conseq (Q := QC H gw Γ0 s0 p0 e0) ?_ (fun _ _ h => h) (fun r t _ _ h => qc_locals hH h _)
  set u2 := setVarHOLFinite (nm "n") (.val (.word Nn))
    (setVarHOLFinite (nm "code") (.val (.word Cc)) s0) with hu2
  have hT2 : Trk guestC H Γ0 s0 p0 (PWf e0 Γ0) Γ0 u2 := trk_congr hH hT0 rfl rfl rfl rfl
  have hn2 : u2.locals.lookup (nm "n") = some (.val (.word Nn)) := lk_set_self _ _ _
  have hc2 : u2.locals.lookup (nm "code") = some (.val (.word Cc)) :=
    (lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _)
  have hm2 : u2.locals.lookup (nm "msg") = some (.val (.word Mw)) :=
    (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans hMl)
  have hq : ∀ u : State σ, u = u2 → ∀ r, QC H gw Γ0 s0 p0 e0 r (emptyLocalsHOLFinite u) := by
    intro u hu r
    subst hu
    exact qc_of_trk (trk_congr hH hT2 rfl rfl rfl rfl) (le_refl _)
  refine hc_seq (R := fun r u => (r = none ∧ u = u2) ∨ (r ≠ none ∧ QC H gw Γ0 s0 p0 e0 r u)) ?_
    (fun r t _ hr _ h => h.elim (fun h => absurd h.1 hr) (fun h => h.2)) ?_
  · refine hc_ite ?_ (hc_skip fun u _ ⟨hu, _⟩ => Or.inl ⟨rfl, hu⟩)
    refine hc_ite ?_ (hc_skip fun u _ ⟨⟨hu, _⟩, _⟩ => Or.inl ⟨rfl, hu⟩)
    exact hc_raise fun u _ ⟨⟨hu, _⟩, _⟩ v _ => Or.inr ⟨by simp, hq u hu _⟩
  · refine hc_pre (P := fun u => u = u2) ?_
      (fun u _ h => h.elim (fun h => h.2) (fun h => absurd rfl h.1))
    refine hc_seq (R := fun r u => (r = none ∧ u = u2 ∧ Nn.toNat ≤ 65536) ∨
        (r ≠ none ∧ QC H gw Γ0 s0 p0 e0 r u)) ?_
      (fun r t _ hr _ h => h.elim (fun h => absurd h.1 hr) (fun h => h.2)) ?_
    · refine hc_ite (hc_raise fun u _ ⟨hu, _⟩ v _ => Or.inr ⟨by simp, hq u hu _⟩) ?_
      refine hc_skip fun u _ ⟨hu, hc⟩ => Or.inl ⟨rfl, hu, ?_⟩
      rw [hu] at hc
      obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false hc
      rw [ev_cw] at hx
      rw [lv_of rfl hn2] at hy
      cases hx; cases hy
      have := lower_false hxy
      simpa using this
    · refine hc_pre (hcf_gas hF hD hsc cwo ccg ccs ca cm csc hord0 hL0 he0 hsz0 hcf hJ0 (Nn := Nn) (Cc := Cc)) ?_
      intro u _ h
      rcases h with ⟨-, hu, hN⟩ | ⟨h, -⟩
      · rw [hu]; exact ⟨hn2, hc2, hN, hm2, Γ0, hT2, le_refl _⟩
      · exact absurd rfl h

end cfh

/-- **`create_finish` under its summary precondition `CfPre`**, with `set_code`'s conditional cost. -/
theorem cf_condCost {H : Hooks σ} (hF : FoldOK σ X guestC H) (hD : DrvCfg guestC H tEV tCK)
    {gw : List MlS}
    (hsc : SumSpecA σ X guestC H (nm "set_code") (sgSet gw) (fun vs s _ => JrNZ s ∧ CodeLen vs)
      (PWtopM tEV tCK []) (fun _ _ _ _ _ _ => True))
    {Bw Bcg Bcs Ba Bm Bsc : Nat} (cwo : CalleeCost σ X (nm "words_of") Bw)
    (ccg : CalleeCost σ X (nm "charge_gas") Bcg) (ccs : CalleeCost σ X (nm "charge_state_gas") Bcs)
    (ca : CalleeCost σ X (nm "alloc") Ba) (cm : CalleeCost σ X (nm "memcpy") Bm)
    (csc : CondCost σ X guestC H (nm "set_code") (sgSet gw) (fun vs s _ => JrNZ s ∧ CodeLen vs) Bsc) :
    CondCost σ X guestC H (nm "create_finish") (sgA 2 gw) (CfPre guestC tEV)
      (bCfBody Bw Bcg Bcs Ba Bm Bsc) := by
  rintro vs body callee rs hl s0 hs ⟨hloc, Γ0, p0, hG0, hp0, -, ⟨e0, he0⟩, hJ0, hcf0⟩ hg
  rw [hF.hX] at hl
  obtain ⟨rfl, -, A, B, rfl, hshA, -, hlA, -⟩ := lookupCode_two code_cf (by decide) hl
  obtain ⟨Mw, rfl⟩ := val_of_shapeEq_one hshA
  have hMl : s0.locals.lookup (nm "msg") = some (.val (.word Mw)) := by rw [hloc]; exact hlA
  have hcf := hcf0 Mw rfl p0 hp0
  obtain ⟨q0, hq0, hord0, hL0, -⟩ := id hG0
  rw [hp0] at hq0
  cases hq0
  have hsz0 : 280 ≤ e0.size := by
    have := (hL0.1 e0 he0.1).2.2.2.1; rw [he0.2.1] at this; exact this
  exact (hcf_hoare hF hD hsc cwo ccg ccs ca cm csc hG0 hp0 hord0 hL0 he0 hsz0 hMl hcf hJ0).2 s0 hs rfl hg

end InitECandidate.Solver.MemSafe.Frames

#print axioms InitECandidate.Solver.MemSafe.Frames.cf_condCost
