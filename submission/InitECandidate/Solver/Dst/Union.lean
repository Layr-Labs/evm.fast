import InitECandidate.Solver.Dst.Ds
import InitECandidate.Solver.MemSafe.HtabEntries.Union2

/-!
# `htab_union_into` with a small source table

```
fun 1 htab_union_into(1 dst, 1 src) {
  var cap = lds 1 (src + 24);  var i = 0;
  while i < cap { var {1,1,1} s = htab_item(src, i); if s.0 != 0 { htab_set(dst, s.1, s.2); } i = i + 1; }
  return 0; }
```
The loop runs `cap = M(src + 24)` times (the local is kept), so a source count `≤ 4127616` (a live table under
`G`, `CsrCost.Span.g_table_count_live_span`) bounds it: `un_cost`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Dst
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe

def unLoopBody : ProgHOL 64 :=
  .decCall (nm "s") (.comb [.one, .one, .one]) (nm "htab_item") [lv (nm "src"), lv (nm "i")]
    (.seq (.ite (.cmp .notEqual (.rfield 0 (lv (nm "s"))) (cw 0))
        (.call (some (none, none)) (nm "htab_set")
          [lv (nm "dst"), .rfield 1 (lv (nm "s")), .rfield 2 (lv (nm "s"))])
        .skip)
      (.assign .local (nm "i") (.op .add [lv (nm "i"), cw 1])))

def unWhile : ProgHOL 64 := .while (.cmp .less (lv (nm "i")) (lv (nm "cap"))) unLoopBody

def unBody : ProgHOL 64 :=
  .dec (nm "cap") .one (.load .one (.op .add [lv (nm "src"), cw 24]))
    (.dec (nm "i") .one (cw 0) (.seq unWhile (.return (cw 0))))

def unParams : List (MlS × ShapeHOL) := [(nm "dst", .one), (nm "src", .one)]

theorem code_un : guestCode (nm "htab_union_into") = some (unParams, unBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_htab_union_into = (nm "htab_union_into", unParams, unBody, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 400) (by decide)) ⟨_, rfl⟩ h


def bUBody : Nat := 180388626656

theorem un_body_cost {σ : Type} : Cost σ guestCtx unLoopBody bUBody :=
  CompactCostReplay.program_cost costs_sound (by decide_cbv)

variable {σ : Type}

theorem un_keeps_cap : Keeps σ (nm "cap") unLoopBody := keepsB_sound _ _ (by decide)
theorem un_steps_i : Steps σ (nm "i") (stepFun true) unLoopBody := stepsB_sound _ true _ (by decide)

theorem un_body_step {C : Nat} (hC : C < 2 ^ 63) (s : PanSemStateFiniteExact 64 σ)
    (hI : LI C s) (hc : CondTrue s (.cmp .less (lv (nm "i")) (lv (nm "cap"))))
    (hr : (evaluateHOLFiniteState s unLoopBody).1 = none ∨
      (evaluateHOLFiniteState s unLoopBody).1 = some .continue) :
    LI C (evaluateHOLFiniteState s unLoopBody).2 ∧
      mu (evaluateHOLFiniteState s unLoopBody).2 < mu s := by
  obtain ⟨w, x, hw, hx, hwC, hxw⟩ := hI
  have hlt := guard_lt hx hw (by omega) hxw hc
  have hk := un_keeps_cap (σ := σ) s (by rcases hr with h | h <;> simp [LoopExit, h])
  have hs := un_steps_i (σ := σ) s x hx hr
  rw [hw] at hk
  have hsucc : (x + 1).toNat = x.toNat + 1 := by
    rw [BitVec.toNat_add]
    have : (1 : BitVec 64).toNat = 1 := rfl
    rw [this, Nat.mod_eq_of_lt (by omega)]
  change _ = some (ValueHOL.val (HolWordLab.word (x + 1))) at hs
  refine ⟨⟨w, x + 1, hk, hs, hwC, by omega⟩, ?_⟩
  rw [mu_eq hk hs, mu_eq hw hx]; omega

theorem un_while_costP {C : Nat} (hC : C < 2 ^ 63) :
    Inv.CostP σ guestCtx (LI C) unWhile (C * (bUBody + 1)) := by
  unfold unWhile
  refine AcceptedExactWhileCost.costP_while_exact (I := LI C) mu C (fun s h => h) (fun _ => rfl)
    (Inv.costP_of_cost un_body_cost) ?_ ?_ ?_ ?_
  · intro s _ ⟨hI, hc⟩ _ hr
    exact (un_body_step hC s hI hc hr).1
  · intro s _ ⟨w, x, hw, hx, hwC, hxw⟩ _
    rw [mu_eq hw hx]; omega
  · intro s _ ⟨w, x, hw, hx, hwC, hxw⟩ hc
    have := guard_lt hx hw (by omega) hxw hc
    rw [mu_eq hw hx]; omega
  · intro k s _ ⟨hI, hc, hk⟩ _ hr
    have := (un_body_step hC s hI hc hr).2
    omega

def bUn : Nat := CC * (bUBody + 1) + 0

/-- The precondition: the source table's count word is at most `CC`. -/
def UnPre (vs : List (ValueHOL 64)) (s : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ d c : BitVec 64, vs = [.val (.word d), .val (.word c)] ∧ Inv.CNT s.memory c ≤ CC

theorem un_cost : Inv.CalleeCostP σ guestCtx (nm "htab_union_into") UnPre bUn := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -, hb⟩ := lookupCode_gen code_un hl
  unfold unBody bUn
  refine Inv.costP_dec ?_
  rintro s hctx ⟨hloc, d, c, rfl, hc⟩ v hv -
  have hsrc : s.locals.lookup (nm "src") = some (.val (.word c)) := by
    rw [hloc]; exact (hb 1 (by simp [unParams]) (by simp)).1
  obtain ⟨w, hw, hmem, rfl⟩ := ev_load_one hv
  obtain ⟨x, y, hx1, hy, hxy⟩ := Inv.ev_add2_inv hw
  rw [ev_cw] at hy
  have hx1' : ev s (lv (nm "src")) = some (.val (.word c)) := by rw [ev_lv]; exact hsrc
  rw [hx1'] at hx1
  simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hy hxy hx1
  subst hy hxy hx1
  refine Inv.costP_dec ?_
  rintro s2 hctx2 rfl v2 hv2 -
  rw [ev_cw] at hv2
  cases hv2
  refine Inv.costP_seq (R := fun _ => True) ((un_while_costP (C := CC) (by unfold CC; norm_num)).pre ?_)
    (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return (cw 0)))
  rintro t - rfl
  refine ⟨rd s.memory (c + BitVec.ofNat 64 24), BitVec.ofNat 64 0, ?_, lk_set_self _ _ _, ?_, by simp⟩
  · rw [lk_set_ne _ _ (by decide), lk_set_self]
    show some (ValueHOL.val (s.memory (c + BitVec.ofNat 64 24))) = _
    unfold rd; cases s.memory (c + BitVec.ofNat 64 24); rfl
  · exact hc

end InitECandidate.Solver.Dst

namespace InitECandidate.Solver.Dst
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Hooks InitECandidate.Solver.MemSafe.HtabEntries
open InitECandidate.Solver.Htab

variable {σ : Type}

/-- Amortized per-iteration cost of `htab_union_into` under `G`: `1,736` ticks (`18,122×` drop from `31.46M`!). -/
abbrev bUBodyFast : Nat := 1 + 0 + (max (1 + Tight2.bSetAmort + 0) 0 + 0)

/-- Amortized cost of `htab_union_into` under `G`: `7,417,199,616` (`17,507×` drop from `129.85T`!). -/
def bUnFast : Nat := CC * (bUBodyFast + 1) + (MemSafe.heapEnd - MemSafe.heapBase) + 0

/-- Precondition for fast `htab_union_into(D, S)` under `G`: two distinct live tables of compatible types. -/
def UnPreG (H : Hooks σ) (vs : List (ValueHOL 64)) (s : State σ) : Prop :=
  ∃ (D S : BitVec 64) (Γ0 : Gam) (p0 : Ptrs) (th ts : Nat) (od0 os0 : Obj),
    vs = [.val (.word D), .val (.word S)] ∧
    G guestC H Γ0 s ∧ ptrsOf s = some p0 ∧
    th ∈ hdrTys ∧ ts ∈ hdrTys ∧
    htKL ts = htKL th ∧ valK ts = valK th ∧
    od0 ∈ Γ0 ∧ os0 ∈ Γ0 ∧ od0.ty = th ∧ os0.ty = ts ∧
    od0.base = D ∧ os0.base = S ∧ D ≠ S

private theorem un_body_amort_G {H : Hooks σ} (hH : HooksLawful guestC H) (hT : HtabHooks H)
    {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs} {th : Nat} (hth : th ∈ hdrTys)
    {od0 : Obj} (hod0 : od0 ∈ Γ0) (hodt : od0.ty = th) {D S : BitVec 64} (hodb : od0.base = D) :
    Tight2.Amort1 (HtabEntries.UI H Γ0 s0 p0 th D S) unLoopBody bUBodyFast := by
  unfold unLoopBody bUBodyFast
  refine Tight2.amort1_decCall (Pre := fun _ _ => True) (Tight2.htab_item_amort1 (σ := σ))
    (fun _ _ _ _ _ _ => trivial) (HtabEntries.funSpec_item_j guestCtx_code) ?_
  intro s _ ⟨hlD, _, _, Γ, hTs⟩ _ _ cal v st ⟨hm, hg, hma, hbe, _⟩ _ hsh
  obtain ⟨ws, hws, rfl⟩ := eq_wv_of_shapeEq' (k := 3) hsh
  match ws, hws with
  | [va, vb, vc], _ =>
  have hgs : st.globals = s.globals := AllocImpl.hfm_ext (funext hg)
  set u1 := setVarHOLFinite (nm "s") (wv [va, vb, vc]) { st with locals := s.locals }
  have hT1 : Struct.Trk guestC H Γ0 s0 p0 (HtabEntries.unPW Γ0 s0 th) Γ u1 :=
    Struct.trk_congr hH hTs hm hgs hma hbe
  refine Tight2.amort1_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Tight2.amort1_of_cost_gwFree (cost_assign _ _ _) (by decide_cbv))
  refine Tight2.amort1_ite ?_ (Tight2.amort1_of_cost_gwFree cost_skip (by decide_cbv))
  refine Tight2.amort1_callD (Tight2.htab_set_amort (σ := σ)) ?_
  rintro _ _ ⟨rfl, _⟩ vs' hvs' cal'
  obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs'
  obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
  obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
  rw [evs_nil] at hr3; cases hr3
  have hd1 : u1.locals.lookup (nm "dst") = some (.val (.word D)) := (lk_set_ne _ _ (by decide)).trans hlD
  have hs1 : ev u1 (lv (nm "s")) = some (wv [va, vb, vc]) := by rw [ev_lv]; exact lk_set_self _ _ _
  rw [ev_lv, hd1] at ha1; cases ha1
  rw [ev_rfield_wv (ws := [va, vb, vc]) hs1 (i := 1) (by simp)] at ha2; cases ha2
  rw [ev_rfield_wv (ws := [va, vb, vc]) hs1 (i := 2) (by simp)] at ha3; cases ha3
  obtain ⟨od, hod, hodb', hodt', -⟩ := Struct.trk_ext hT1 od0 hod0
  exact newLeafPre_of_G hT (Struct.G_congr (s := u1) (t := callEntryStateHOLFinite u1 cal') hH rfl rfl rfl rfl (Struct.trk_G hT1)) hod
    (hodb'.trans hodb) (by rw [hodt', hodt]; exact Hooks.hkOf_of_tab hth)

private theorem un_while_costP_G {H : Hooks σ} (hF : FoldOK σ guestCtx guestC H)
    (hM : HooksMono guestC H) (hT : HtabHooks H)
    {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs} {th ts : Nat}
    (hth : th ∈ hdrTys) (hts : ts ∈ hdrTys)
    (hKLe : htKL ts = htKL th) (hVe : valK ts = valK th)
    (hord0 : p0.Ordered) (hL0 : Layout guestC p0 Γ0)
    {od0 os0 : Obj} (hod0 : od0 ∈ Γ0) (hos0 : os0 ∈ Γ0)
    (hodt : od0.ty = th) (host : os0.ty = ts)
    {D S : BitVec 64} (hodb : od0.base = D) (hosb : os0.base = S) (hDS : D ≠ S) :
    Inv.CostP σ guestCtx (fun t => LI CC t ∧ HtabEntries.UI H Γ0 s0 p0 th D S t)
      unWhile (CC * (bUBodyFast + 1) + (MemSafe.heapEnd - MemSafe.heapBase)) := by
  have hH := hF.hH
  have hC : CC < 2 ^ 63 := by unfold CC; norm_num
  have hpres := HtabEntries.un_body2 (s0 := s0) hF hM hT hth hts hKLe hVe hord0 hL0 hod0 hos0 hodt host hodb hosb hDS
  unfold unWhile
  refine Tight2.amort1_to_costP
    (Tight2.amort1_while_exact
      (I := fun t => LI CC t ∧ HtabEntries.UI H Γ0 s0 p0 th D S t) mu CC
      (fun s ⟨h1, h2⟩ => ⟨h1, HtabEntries.ui_congr hH h2 rfl rfl rfl rfl rfl⟩) (fun _ => rfl)
      ((un_body_amort_G hH hT hth hod0 hodt hodb).pre fun _ _ ⟨⟨_, hU⟩, _⟩ => hU) ?_ ?_ ?_ ?_)
    (fun _ ⟨_, _, _, _, _, hTs⟩ => Tight2.hpPot1_of_G (Struct.trk_G hTs))
  · intro s hs ⟨⟨hI, hU⟩, hc⟩ _ hr
    refine ⟨(un_body_step hC s hI hc hr).1, ?_⟩
    have htr : Tracked (evaluateHOLFiniteState s HtabEntries.unLoop).1 := by
      rcases hr with h | h <;> simp [Tracked, show HtabEntries.unLoop = unLoopBody from rfl, h]
    exact (hpres s hs ⟨hU, hc⟩ htr).2
  · intro s _ ⟨⟨w, x, hw, hx, hwC, hxw⟩, _⟩ _
    rw [mu_eq hw hx]; omega
  · intro s _ ⟨⟨w, x, hw, hx, hwC, hxw⟩, _⟩ hc
    have := guard_lt hx hw (by omega) hxw hc
    rw [mu_eq hw hx]; omega
  · intro k s _ ⟨⟨hI, _⟩, hc, hk⟩ _ hr
    have := (un_body_step hC s hI hc hr).2
    omega

theorem un_cost_G {H : Hooks σ} (hF : FoldOK σ guestCtx guestC H)
    (hM : HooksMono guestC H) (hT : HtabHooks H) :
    Inv.CalleeCostP σ guestCtx (nm "htab_union_into") (UnPreG H) bUnFast := by
  have hH := hF.hH
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -, hb⟩ := lookupCode_gen code_un hl
  unfold unBody bUnFast
  refine Inv.costP_dec ?_
  rintro s hctx ⟨hloc, D, S, Γ0, p0, th, ts, od0, os0, rfl, hG0, hp0, hth, hts, hKLe, hVe,
    hod0, hos0, hodt, host, hodb, hosb, hDS⟩ v hv -
  have hdst : s.locals.lookup (nm "dst") = some (.val (.word D)) := by
    rw [hloc]; exact (hb 0 (by simp [unParams]) (by simp)).1
  have hsrc : s.locals.lookup (nm "src") = some (.val (.word S)) := by
    rw [hloc]; exact (hb 1 (by simp [unParams]) (by simp)).1
  obtain ⟨w, hw, hmem, rfl⟩ := ev_load_one hv
  obtain ⟨x, y, hx1, hy, hxy⟩ := Inv.ev_add2_inv hw
  rw [ev_cw] at hy
  have hx1' : ev s (lv (nm "src")) = some (.val (.word S)) := by rw [ev_lv]; exact hsrc
  rw [hx1'] at hx1
  simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hy hxy hx1
  subst hy hxy hx1
  have hc : Inv.CNT s.memory S ≤ CC := by
    have h1 := CsrCost.Span.g_table_count_live_span hT hG0 hos0 (by rw [host]; exact Hooks.hkOf_of_tab hts)
    rw [hosb] at h1; exact h1
  obtain ⟨q0, hq0, hord0, hL0, -⟩ := id hG0
  rw [hp0] at hq0; cases hq0
  refine Inv.costP_dec ?_
  rintro s2 hctx2 rfl v2 hv2 -
  rw [ev_cw] at hv2
  cases hv2
  refine Inv.costP_seq (R := fun _ => True)
    ((un_while_costP_G (s0 := s) hF hM hT hth hts hKLe hVe hord0 hL0 hod0 hos0 hodt host hodb hosb hDS).pre ?_)
    (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return (cw 0)))
  rintro t - rfl
  refine ⟨⟨rd s.memory (S + BitVec.ofNat 64 24), BitVec.ofNat 64 0, ?_, lk_set_self _ _ _, ?_, by simp⟩,
    ?_, ?_, ⟨_, lk_set_self _ _ _⟩, Γ0, Struct.trk_congr hH (Struct.trk_refl hG0 hp0) rfl rfl rfl rfl⟩
  · rw [lk_set_ne _ _ (by decide), lk_set_self]
    show some (ValueHOL.val (s.memory (S + BitVec.ofNat 64 24))) = _
    unfold rd; cases s.memory (S + BitVec.ofNat 64 24); rfl
  · exact hc
  · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hdst
  · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hsrc

/-- Parameterized amortized cost of `htab_union_into` when `CNT(src) ≤ C`. -/
def bUnFastC (C : Nat) : Nat := C * (bUBodyFast + 1) + (MemSafe.heapEnd - MemSafe.heapBase) + 0

/-- Parameterized precondition for fast `htab_union_into(D, S)` under `G` with `CNT(S) ≤ C`. -/
def UnPreGC (H : Hooks σ) (C : Nat) (vs : List (ValueHOL 64)) (s : State σ) : Prop :=
  ∃ (D S : BitVec 64) (Γ0 : Gam) (p0 : Ptrs) (th ts : Nat) (od0 os0 : Obj),
    vs = [.val (.word D), .val (.word S)] ∧
    G guestC H Γ0 s ∧ ptrsOf s = some p0 ∧
    th ∈ hdrTys ∧ ts ∈ hdrTys ∧
    htKL ts = htKL th ∧ valK ts = valK th ∧
    od0 ∈ Γ0 ∧ os0 ∈ Γ0 ∧ od0.ty = th ∧ os0.ty = ts ∧
    od0.base = D ∧ os0.base = S ∧ D ≠ S ∧ Inv.CNT s.memory S ≤ C

private theorem un_while_costP_G_cap {H : Hooks σ} (hF : FoldOK σ guestCtx guestC H)
    (hM : HooksMono guestC H) (hT : HtabHooks H)
    {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs} {th ts : Nat}
    (hth : th ∈ hdrTys) (hts : ts ∈ hdrTys)
    (hKLe : htKL ts = htKL th) (hVe : valK ts = valK th)
    (hord0 : p0.Ordered) (hL0 : Layout guestC p0 Γ0)
    {od0 os0 : Obj} (hod0 : od0 ∈ Γ0) (hos0 : os0 ∈ Γ0)
    (hodt : od0.ty = th) (host : os0.ty = ts)
    {D S : BitVec 64} (hodb : od0.base = D) (hosb : os0.base = S) (hDS : D ≠ S)
    {C : Nat} (hC : C < 2 ^ 63) :
    Inv.CostP σ guestCtx (fun t => LI C t ∧ HtabEntries.UI H Γ0 s0 p0 th D S t)
      unWhile (C * (bUBodyFast + 1) + (MemSafe.heapEnd - MemSafe.heapBase)) := by
  have hH := hF.hH
  have hpres := HtabEntries.un_body2 (s0 := s0) hF hM hT hth hts hKLe hVe hord0 hL0 hod0 hos0 hodt host hodb hosb hDS
  unfold unWhile
  refine Tight2.amort1_to_costP
    (Tight2.amort1_while_exact
      (I := fun t => LI C t ∧ HtabEntries.UI H Γ0 s0 p0 th D S t) mu C
      (fun s ⟨h1, h2⟩ => ⟨h1, HtabEntries.ui_congr hH h2 rfl rfl rfl rfl rfl⟩) (fun _ => rfl)
      ((un_body_amort_G hH hT hth hod0 hodt hodb).pre fun _ _ ⟨⟨_, hU⟩, _⟩ => hU) ?_ ?_ ?_ ?_)
    (fun _ ⟨_, _, _, _, _, hTs⟩ => Tight2.hpPot1_of_G (Struct.trk_G hTs))
  · intro s hs ⟨⟨hI, hU⟩, hc⟩ _ hr
    refine ⟨(un_body_step hC s hI hc hr).1, ?_⟩
    have htr : Tracked (evaluateHOLFiniteState s HtabEntries.unLoop).1 := by
      rcases hr with h | h <;> simp [Tracked, show HtabEntries.unLoop = unLoopBody from rfl, h]
    exact (hpres s hs ⟨hU, hc⟩ htr).2
  · intro s _ ⟨⟨w, x, hw, hx, hwC, hxw⟩, _⟩ _
    rw [mu_eq hw hx]; omega
  · intro s _ ⟨⟨w, x, hw, hx, hwC, hxw⟩, _⟩ hc
    have := guard_lt hx hw (by omega) hxw hc
    rw [mu_eq hw hx]; omega
  · intro k s _ ⟨⟨hI, _⟩, hc, hk⟩ _ hr
    have := (un_body_step hC s hI hc hr).2
    omega

theorem un_cost_G_cap {H : Hooks σ} (hF : FoldOK σ guestCtx guestC H)
    (hM : HooksMono guestC H) (hT : HtabHooks H) {C : Nat} (hC : C < 2 ^ 63) :
    Inv.CalleeCostP σ guestCtx (nm "htab_union_into") (UnPreGC H C) (bUnFastC C) := by
  have hH := hF.hH
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -, hb⟩ := lookupCode_gen code_un hl
  unfold unBody bUnFastC
  refine Inv.costP_dec ?_
  rintro s hctx ⟨hloc, D, S, Γ0, p0, th, ts, od0, os0, rfl, hG0, hp0, hth, hts, hKLe, hVe,
    hod0, hos0, hodt, host, hodb, hosb, hDS, hc⟩ v hv -
  have hdst : s.locals.lookup (nm "dst") = some (.val (.word D)) := by
    rw [hloc]; exact (hb 0 (by simp [unParams]) (by simp)).1
  have hsrc : s.locals.lookup (nm "src") = some (.val (.word S)) := by
    rw [hloc]; exact (hb 1 (by simp [unParams]) (by simp)).1
  obtain ⟨w, hw, hmem, rfl⟩ := ev_load_one hv
  obtain ⟨x, y, hx1, hy, hxy⟩ := Inv.ev_add2_inv hw
  rw [ev_cw] at hy
  have hx1' : ev s (lv (nm "src")) = some (.val (.word S)) := by rw [ev_lv]; exact hsrc
  rw [hx1'] at hx1
  simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hy hxy hx1
  subst hy hxy hx1
  obtain ⟨q0, hq0, hord0, hL0, -⟩ := id hG0
  rw [hp0] at hq0; cases hq0
  refine Inv.costP_dec ?_
  rintro s2 hctx2 rfl v2 hv2 -
  rw [ev_cw] at hv2
  cases hv2
  refine Inv.costP_seq (R := fun _ => True)
    ((un_while_costP_G_cap (s0 := s) hF hM hT hth hts hKLe hVe hord0 hL0 hod0 hos0 hodt host hodb hosb hDS hC).pre ?_)
    (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return (cw 0)))
  rintro t - rfl
  refine ⟨⟨rd s.memory (S + BitVec.ofNat 64 24), BitVec.ofNat 64 0, ?_, lk_set_self _ _ _, ?_, by simp⟩,
    ?_, ?_, ⟨_, lk_set_self _ _ _⟩, Γ0, Struct.trk_congr hH (Struct.trk_refl hG0 hp0) rfl rfl rfl rfl⟩
  · rw [lk_set_ne _ _ (by decide), lk_set_self]
    show some (ValueHOL.val (s.memory (S + BitVec.ofNat 64 24))) = _
    unfold rd; cases s.memory (S + BitVec.ofNat 64 24); rfl
  · exact hc
  · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hdst
  · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hsrc

#eval ("bUnFast", bUnFast)

end InitECandidate.Solver.Dst

#print axioms InitECandidate.Solver.Dst.un_cost
#print axioms InitECandidate.Solver.Dst.un_cost_G
