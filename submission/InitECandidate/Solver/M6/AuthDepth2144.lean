import InitECandidate.Solver.AuthorizationWork.AuthorizationBothDepth
import InitECandidate.Solver.Spec.Fq12.MwFq

/-!
# Tightened `set_delegation` / `depth0_prepare` under `te[152] ≤ 2144` (`M6/AuthDepth2144.lean`)

Cuts the authorization loop cap from `2^21` (`2,097,152`) down to **`2,144`** (**`978×` drop**!),
dropping `depth0_prepare` from **`2.002 × 10^18`** down to **`~0.00205 × 10^18`**
(**`-17.88 × 10^21`** saved on `bMain`!).

Precondition: `Entry.PI M s ∧ ∀ e, gword s nmEv = some e → (fld s.memory (fld s.memory (fld s.memory e 112) 8) 152).toNat ≤ 2144`.
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false
set_option linter.unusedVariables false
set_option linter.unusedSectionVars false

namespace InitECandidate.Solver.M6.AuthDepth2144
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Frames InitECandidate.Solver.MemSafe.D0
open AuthorizationBothLoop AuthorizationBothProof

variable {σ : Type}
local notation "HJ" => (Hooks.guestHooksR (σ := σ))
local notation "gwJ" => [Hooks.gJn]

def authorizationLoopPrice2144 : Nat := 2144 * (AuthorizationBothLoop.authorizationIterPrice + 1)

private abbrev tableSetPrice : Nat := 4191888082559

def authorizationDelegationPrice2144 : Nat :=
  1 + 12 + (tableSetPrice +
    (1 + 0 + (tableSetPrice + (1 + 12 + authorizationLoopPrice2144))))

private abbrev restPrice : Nat := 1 + InitECandidate.Solver.Band3.GetAcctFast2.pPrepareDispatch

def authorizationDepthPrice2144 : Nat :=
  (1 + authorizationDelegationPrice2144 + 1) + restPrice

#eval ("authorizationDepthPrice2144", authorizationDepthPrice2144)

/-! ## 1. Tightened authorization loop (`N.toNat ≤ 2144`) -/

theorem authorizationLoop_cost_2144 {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs} {fs : List Frame}
    {e c : BitVec 64} {rest : List Frame} {mg : BitVec 64}
    (hRA : RaH σ) (hSC : SetCodeH σ) (hfs : fs = (e, c) :: rest)
    {W S A N : BitVec 64} {xs : List (MlS × ValueHOL 64)}
    (hN2144 : N.toNat ≤ 2144)
    (hxW : xs.lookup (nm "written") = some (.val (.word W)))
    (hxS : xs.lookup (nm "set_for") = some (.val (.word S)))
    (hxA : xs.lookup (nm "auths") = some (.val (.word A)))
    (hxN : xs.lookup (nm "n") = some (.val (.word N))) (hfr : IterFresh xs) :
    Inv.CostP σ guestCtx
      (fun t => KPd HJ gwJ Γ0 s0 p0 fs e mg t (LBp W S A N) ∧
        ∃ i : BitVec 64, i.toNat ≤ N.toNat ∧ LA t.locals ((nm "i", .val (.word i)) :: xs))
      (.while (.cmp .less (lv (nm "i")) (lv (nm "n"))) sdIter) authorizationLoopPrice2144 := by
  let K (t : State σ) := KPd HJ gwJ Γ0 s0 p0 fs e mg t (LBp W S A N)
  let L (t : State σ) (i : BitVec 64) := LA t.locals ((nm "i", .val (.word i)) :: xs)
  let I (t : State σ) := K t ∧ ∃ i : BitVec 64, i.toNat ≤ N.toNat ∧ L t i
  let guard : ExpHOL 64 := .cmp .less (lv (nm "i")) (lv (nm "n"))
  let μ (t : State σ) := match t.locals.lookup (nm "i") with
    | some (.val (.word i)) => N.toNat - i.toNat
    | _ => 0
  have hH := (Hooks.frameCfg_guestHooksR (σ := σ)).hooks
  have hi (u : State σ) (i : BitVec 64) (hl : L u i) :
      u.locals.lookup (nm "i") = some (.val (.word i)) :=
    la_lookup hl (by simp [List.lookup])
  have hμ (u : State σ) (i : BitVec 64) (hl : L u i) :
      μ u = N.toNat - i.toNat := by
    simp only [μ, hi u i hl]
  have hguard (u : State σ) (i : BitVec 64) (hle : i.toNat ≤ N.toNat)
      (hl : L u i) (hc : CondTrue u guard) : i.toNat < N.toNat := by
    obtain ⟨w, hw, hne⟩ := hc
    change ev u (.cmp .less (lv (nm "i")) (lv (nm "n"))) = _ at hw
    obtain ⟨a, b, ha, hb, hcmp⟩ := cmp_true hw hne
    have hn : u.locals.lookup (nm "n") = some (.val (.word N)) :=
      la_lookup hl (by rw [lk_cons_ne (by decide)]; exact hxN)
    rw [ev_lv_eq (hi u i hl)] at ha
    rw [ev_lv_eq hn] at hb
    simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at ha hb
    subst ha hb
    exact slt_lt hle (by omega) hcmp
  have hnext (i : BitVec 64) (hlt : i.toNat < N.toNat) :
      (i + BitVec.ofNat 64 1).toNat = i.toNat + 1 := by
    rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by decide : 1 < 2 ^ 64)]
    exact Nat.mod_eq_of_lt (by omega)
  have hstep (u : State σ) (i : BitVec 64) (hK : K u) (hl : L u i) (hlt : i.toNat < N.toNat) :
      HoareG σ guestCtx (fun t => t = u) sdIter
        (PLQ K (fun l => LA l ((nm "i", .val (.word (i + BitVec.ofNat 64 1))) :: xs))) := by
    refine hoareG_rebaseQ lbp_mono hK ?_
    intro Γ q hrun hB hp hG hself
    exact sd_iter hRA hSC hfs hself hG hxW hxS hxA hfr hl hB.1 hB.2.1 hB.2.2 hlt
  have hnormal (u : State σ) (i : BitVec 64) (hK : K u) (hl : L u i) (hlt : i.toNat < N.toNat)
      (hctx : InCtx u guestCtx) (ht : Tracked (evaluateHOLFiniteState u sdIter).1)
      (hexit : (evaluateHOLFiniteState u sdIter).1 = none ∨
        (evaluateHOLFiniteState u sdIter).1 = some .continue) :
      K (evaluateHOLFiniteState u sdIter).2 ∧ L (evaluateHOLFiniteState u sdIter).2 (i + BitVec.ofNat 64 1) := by
    have hpost := hstep u i hK hl hlt u hctx rfl (good_of_tracked ht)
    rcases hpost with ⟨_, hk, hl'⟩ | ⟨r, hr, habn, _⟩
    · exact ⟨hk, hl'⟩
    · rw [hr] at hexit
      rcases hexit with h | h
      · cases h
      · obtain rfl := Option.some.inj h
        simp [Abn] at habn
  have hbody : Inv.CostP σ guestCtx (fun s => I s ∧ CondTrue s guard) sdIter AuthorizationBothLoop.authorizationIterPrice := by
    intro u hctx ⟨⟨hk, i, hle, hl⟩, hc⟩ hg
    have hlt := hguard u i hle hl hc
    obtain ⟨hJ, Γ1, p1, hrun, hch, hE, hΦ, h112, hB1⟩ := hk
    have hG1 := hrun.2.2.2.2.2.1
    have hp1 := hrun.2.1
    have hself : KP HJ gwJ Γ1 u p1 fs e mg u :=
      ⟨hJ, Γ1, p1, runT_refl hG1 hp1, hch, hE, le_refl _, h112⟩
    rw [← authorizationIterPrice_eq]
    exact sdIter_cost hRA hSC hfs hself hG1 hxW hxS hxA hfr hl hB1.1 hB1.2.1 hB1.2.2 hlt u hctx rfl hg
  exact AcceptedExactWhileCost.costP_while_exact (I := I) (c := guard) μ 2144
    (fun u ⟨hk, i, hle, hl⟩ => ⟨kpd_same hH hk rfl rfl rfl rfl, i, hle, hl⟩)
    (fun _ => rfl) hbody
    (by
      intro u hctx ⟨⟨hk, i, hle, hl⟩, hc⟩ ht hexit
      have hlt := hguard u i hle hl hc
      obtain ⟨hk', hl'⟩ := hnormal u i hk hl hlt hctx ht hexit
      exact ⟨hk', i + BitVec.ofNat 64 1, by rw [hnext i hlt]; omega, hl'⟩)
    (by
      intro u _ ⟨_, i, _, hl⟩ _
      rw [hμ u i hl]
      omega)
    (by
      intro u _ ⟨_, i, hle, hl⟩ hc
      have hlt := hguard u i hle hl hc
      rw [hμ u i hl]
      omega)
    (by
      intro k u hctx ⟨⟨hk, i, hle, hl⟩, hc, hr⟩ ht hexit
      have hlt := hguard u i hle hl hc
      obtain ⟨_, hl'⟩ := hnormal u i hk hl hlt hctx ht hexit
      rw [hμ u i hl] at hr
      rw [hμ _ _ hl', hnext i hlt]
      omega)

/-! ## 2. `te[152]` (`tTE` slot 19, `.prot`) preservation across `htab_new`, `htab_set`, `u256_is_zero` -/

private theorem te152_prot {Γ : Gam} {s : State σ} (hG : G guestC HJ Γ s)
    {x : Obj} (hx : x ∈ Γ) (ht : x.ty = tTE) :
    x.HasSlot 19 ∧ (guestC.ty x.ty).slot 19 = .prot ∧ x.cell 19 = x.base + BitVec.ofNat 64 152 := by
  obtain ⟨p, -, hord, hL, -⟩ := hG
  have hmin := (hL.1 x hx).2.2.2.1
  rw [ht] at hmin
  have h200 : (guestC.ty tTE).minSz = 200 := rfl
  rw [h200] at hmin
  refine ⟨by unfold Obj.HasSlot; omega, ?_, ?_⟩
  · rw [ht]; decide
  · unfold Obj.cell; rfl

private theorem te152_of_sumCore {sg : Sig} {cs : List Cap} {Γ Γ' : Gam}
    {s t : State σ} {vs : List (ValueHOL 64)} {r : PanSemResultExact 64} {p p' : Ptrs}
    (hG : G guestC HJ Γ s) (hp : ptrsOf s = some p)
    (hargs : ArgsOK guestC Γ p sg.params vs)
    (core : SumCore guestC HJ sg (fun a => ProtCell guestC Γ a ∧ CapPW cs s Γ a) Γ s vs r t Γ' p p')
    (hcs : ∀ c ∈ cs, c.ks = [] ∧ c.t ≠ tTE)
    {x : Obj} (hx : x ∈ Γ) (ht : x.ty = tTE) :
    fld t.memory x.base 152 = fld s.memory x.base 152 := by
  obtain ⟨p0, hp0, hord, hL, -⟩ := id hG
  obtain rfl : p0 = p := Option.some.inj (hp0.symm.trans hp)
  obtain ⟨hslot, hprot, hcell⟩ := te152_prot hG hx ht
  have hpc : ProtCell guestC Γ (x.cell 19) := ⟨x, hx, 19, hslot, hprot, rfl⟩
  have hnpw : ¬ CapPW cs s Γ (x.cell 19) := by
    rintro ⟨c, hc, ⟨_, -, k, hk, -⟩ | ⟨-, e, he, hty, k, hk, hce⟩⟩
    · rw [(hcs c hc).1] at hk; cases hk
    · obtain ⟨rfl, -⟩ := cell_inj hord hL hx he hslot hk hce
      rcases hty with hty | hown
      · exact (hcs c hc).2 (hty.symm.trans ht)
      · rw [ht] at hown; exact absurd hown (by decide)
  have hmem := sumCore_prot core hG (fun a ha => argCells_not_prot hord hL hargs ha) (x.cell 19) hpc hnpw
  unfold fld rd
  rw [← hcell, hmem]

private theorem hn_kp_te (T : BitVec 64) :
    SumSpecA σ guestCtx guestC HJ (nm "htab_new") (Shards.newSig (20, 8))
      (fun _ s Γ => JrNZ s ∧ ∃ x ∈ Γ, x.base = T ∧ x.ty = tTE) (PWtopM tEV tCK [])
      (fun _ s _ r t Γ' =>
        (∀ w, r = .returned (.val (.word w)) → Fits Γ' (.ptr tHTh20) w) ∧
        fld t.memory T 152 = fld s.memory T 152) := by
  have hc : CSumm σ guestCtx guestC HJ (nm "htab_new") (Shards.newSig (20, 8)) [] :=
    tableSummaryAt (i := 600) (by rfl)
  intro vs body callee rs hl s hs hloc r hr hg hna Γ hG ⟨p0, hp0, hargs⟩ ⟨hJ, x, hx, hxb, hxt⟩
  obtain ⟨Γ', p, p', core, -⟩ := hc vs body callee rs hl s hs hloc r hr hg hna Γ hG ⟨p0, hp0, hargs⟩
    (fun c hc' => absurd hc' (by simp))
  obtain rfl : p0 = p := Option.some.inj (hp0.symm.trans core.1)
  refine ⟨Γ', _, p', sumCore_pw core fun a ⟨hpc, hw⟩ =>
    ⟨hpc, caps_pw (cs := []) (by decide) hG hw⟩,
    fun w hw => core.2.2.2.2.2.2.2.2.2 (.val (.word w)) hw 0 (.fits (.ptr (Shards.hdrOfKL 20))) w rfl (by simp [flattenHOL]),
    hxb ▸ te152_of_sumCore hG hp0 hargs core (fun c hc' => by cases hc') hx hxt⟩

private theorem hs_kp_te (T : BitVec 64) :
    SumSpecA σ guestCtx guestC HJ (nm "htab_set") (HtabEntries.setSig tHTh20)
      (fun _ _ Γ => ∃ x ∈ Γ, x.base = T ∧ x.ty = tTE) (PWtopM tEV tCK [])
      (fun _ s _ _ t _ => fld t.memory T 152 = fld s.memory T 152) := by
  have hc : CSumm σ guestCtx guestC HJ (nm "htab_set") (HtabEntries.setSig tHTh20)
      (HtabEntries.capsHT tHTh20) := ctab% tabJL_guestR
  intro vs body callee rs hl s hs hloc r hr hg hna Γ hG ⟨p0, hp0, hargs⟩ ⟨x, hx, hxb, hxt⟩
  obtain ⟨Γ', p, p', core, -⟩ := hc vs body callee rs hl s hs hloc r hr hg hna Γ hG ⟨p0, hp0, hargs⟩
    (fun c hc' h => by
      simp only [HtabEntries.capsHT, List.mem_cons, List.mem_nil_iff, or_false] at hc'
      rcases hc' with rfl | rfl <;> exact absurd rfl h)
  obtain rfl : p0 = p := Option.some.inj (hp0.symm.trans core.1)
  refine ⟨Γ', _, p', sumCore_pw core fun a ⟨hpc, hw⟩ => ⟨hpc, ht_pw hG hw⟩,
    hxb ▸ te152_of_sumCore hG hp0 hargs core ?_ hx hxt⟩
  intro c hc'
  simp only [HtabEntries.capsHT, List.mem_cons, List.mem_nil_iff, or_false] at hc'
  rcases hc' with rfl | rfl <;> decide

private theorem uz_kp_te (T : BitVec 64) :
    SumSpecA σ guestCtx guestC HJ (nm "u256_is_zero") ⟨[.any], [], [], false⟩
      (fun _ s _ => JrNZ s) (PWtopM tEV tCK [])
      (fun _ s _ _ t _ => fld t.memory T 152 = fld s.memory T 152) := by
  have hmw : FunSpec σ guestCtx (nm "u256_is_zero") (fun _ s _ t => t.memory = s.memory) :=
    Spec.Fq12.funSpec_fq_mw guestCtx_code (by decide_cbv)
  intro vs body callee rs hl s hs hloc r hr hg hna Γ hG hargs hpre
  obtain ⟨Γ', p, p', core, -⟩ := uz_kp vs body callee rs hl s hs hloc r hr hg hna Γ hG hargs hpre
  have hmeq := hmw vs body callee rs hl s hs hloc r hr
  exact ⟨Γ', p, p', core, by dsimp only at hmeq ⊢; unfold fld rd; rw [hmeq]⟩

private theorem hoareG_kp_call_te {gw : List MlS} {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs}
    {fs : List Frame} {e c : BitVec 64} {rest : List Frame} {mg T : BitVec 64}
    (hfs : fs = (e, c) :: rest) {f : MlS} {args : List (ExpHOL 64)} {sg : Sig}
    {Pre : List (ValueHOL 64) → State σ → Gam → Prop}
    {PW : List (ValueHOL 64) → State σ → Gam → BitVec 64 → Prop}
    (hspec : SumSpecA σ guestCtx guestC HJ f sg Pre PW
      (fun _ s _ _ t _ => fld t.memory T 152 = fld s.memory T 152))
    (hfp : KeepsFp σ guestCtx f) (hgw : sg.gw = []) {u0 : State σ}
    (hu : KP HJ gw Γ0 s0 p0 fs e mg u0)
    (hargs : ∀ vs, evs u0 args = some vs → ∀ Γ1 p1, RunT guestC HJ gw Γ0 s0 Γ1 u0 p0 p1 →
      ptrsOf u0 = some p1 → G guestC HJ Γ1 u0 →
      ChainL guestC tEV tCK Γ1 u0 fs → ChainE GP GR Γ1 u0 fs →
      ArgsOK guestC Γ1 p1 sg.params vs ∧ ∀ callee, Pre vs (callEntryStateHOLFinite u0 callee) Γ1)
    (hpw : ∀ vs callee Γ1 a, G guestC HJ Γ1 u0 → ProtCell guestC Γ1 a →
      PW vs (callEntryStateHOLFinite u0 callee) Γ1 a →
      PWtopM tEV tCK [] vs (callEntryStateHOLFinite u0 callee) Γ1 a) :
    HoareG σ guestCtx (fun t => t = u0) (callD f args)
      (PS (fun t => KP HJ gw Γ0 s0 p0 fs e mg t ∧ fld t.memory T 152 = fld u0.memory T 152) u0.locals) := by
  have hF := Hooks.frameCfg_guestHooksR (σ := σ)
  have hH := hF.hooks
  have hsub : ∀ g, g ∈ sg.gw → g ∈ gw := fun g h => by rw [hgw] at h; cases h
  have hgwE : nmEv ∉ sg.gw ∧ nmCC ∉ sg.gw := ⟨by rw [hgw]; simp, by rw [hgw]; simp⟩
  have hgJ : JrOut sg.gw := by rw [hgw]; simp [jrOut_iff]
  have key : ∀ vs, evs u0 args = some vs → ∀ callee r st,
      SumRelX guestC HJ sg Pre (fun vs s Γ a => ProtCell guestC Γ a ∧ PW vs s Γ a)
        (fun _ s _ _ t _ => fld t.memory T 152 = fld s.memory T 152) vs
        (callEntryStateHOLFinite u0 callee) r st →
      (Good (some r) → ¬ Abortive r →
        st.globals.lookup gFrame = (callEntryStateHOLFinite u0 callee).globals.lookup gFrame) →
      Good (some r) → ¬ Abortive r →
      KP HJ gw Γ0 s0 p0 fs e mg st ∧ fld st.memory T 152 = fld u0.memory T 152 := by
    intro vs hvs callee r st hR hfk hg hna
    have hstep := kp_stepQ hF hfs hsub hgwE hgJ (ks := []) (by simp) hu hR (hfk hg hna) hg hna
      (fun Γ1 p1 hr hp hG hL hE =>
        ⟨(hargs vs hvs Γ1 p1 hr hp hG hL hE).1, (hargs vs hvs Γ1 p1 hr hp hG hL hE).2 callee⟩)
      (fun Γ1 a hG hp hw => hpw vs callee Γ1 a hG hp hw) (Or.inl rfl)
    obtain ⟨hkp, _, _, hteq⟩ := hstep
    exact ⟨hkp, hteq⟩
  refine hoareG_callD (FunSpec.and (sumSpecA_relX hspec) hfp) ?_ ?_
  · intro s _ hs vs hvs callee v st ⟨hR, hfk⟩ _
    subst hs
    obtain ⟨hkp, hteq⟩ := key vs hvs callee _ st hR hfk (by simp [Good]) (not_abortive_ret v)
    exact Or.inl ⟨rfl, ⟨kp_locals hH hkp _, hteq⟩, rfl⟩
  · intro s _ hs vs hvs callee r st ⟨hR, hfk⟩ _ habn
    subst hs
    refine Or.inr ⟨by simp, fun r' hr' hna => ?_⟩
    simp only [Option.some.injEq] at hr'
    cases hr'
    obtain ⟨hkp, hteq⟩ := key vs hvs callee r st hR hfk (good_of_abn habn) hna
    exact ⟨kp_locals hH hkp _, hteq⟩

private theorem costP_seq_of_plp {u0 : State σ} {K : State σ → Prop} {L : Locs → Prop}
    {a b : ProgHOL 64} {Ba Bb : Nat}
    (ha : Cost σ guestCtx a Ba)
    (hPost : HoareG σ guestCtx (fun t => t = u0) a (PLP K L))
    (hb : ∀ t, K t → L t.locals → Inv.CostP σ guestCtx (fun s => s = t) b Bb) :
    Inv.CostP σ guestCtx (fun t => t = u0) (.seq a b) (Ba + Bb) := by
  refine Inv.costP_seq (R := fun t => K t ∧ L t.locals) (Inv.costP_of_cost ha) ?_ ?_
  · intro s hctx hp ht hn
    have post := hoare_of_hoareG hPost s hctx hp ht
    rw [hn] at post
    rcases post with ⟨_, hk, hl⟩ | ⟨hn', _⟩
    · exact ⟨hk, hl⟩
    · exact (hn' rfl).elim
  · intro s hctx ⟨hk, hl⟩ hgood
    exact hb s hk hl s hctx rfl hgood

/-! ## 3. Staging `set_delegation` and `depth0_prepare` under `te[152] ≤ 2144` -/

private theorem tableSet_cost (args : List (ExpHOL 64)) : Cost σ guestCtx
    (callD (nm "htab_set") args) tableSetPrice := by
  have hprice : CalleeCost σ guestCtx (nm "htab_set") (tableSetPrice - 1) :=
    calleeCost_of_tbl InitECandidate.Solver.Walk.HChunk.hd22_sound.1 (by decide_cbv)
  exact cost_call (Bh := 0) hprice (by intro _ _ _ _ h; cases h)

private theorem authorizationLoopReturn_cost_2144 {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs}
    {fs : List Frame} {e c : BitVec 64} {rest : List Frame} {mg : BitVec 64}
    (hRA : RaH σ) (hSC : SetCodeH σ) (hfs : fs = (e, c) :: rest) {u0 : State σ}
    (hu : KP HJ gwJ Γ0 s0 p0 fs e mg u0) (hG0 : G guestC HJ Γ0 s0)
    {W S A N : BitVec 64} {xs0 : List (MlS × ValueHOL 64)}
    (hN2144 : N.toNat ≤ 2144)
    (hxW : xs0.lookup (nm "written") = some (.val (.word W)))
    (hxS : xs0.lookup (nm "set_for") = some (.val (.word S)))
    (hxA : xs0.lookup (nm "auths") = some (.val (.word A)))
    (hxN : xs0.lookup (nm "n") = some (.val (.word N))) (hfr : IterFresh xs0)
    (hl : LA u0.locals ((nm "i", .val (.word (BitVec.ofNat 64 0))) :: xs0))
    (hB : LBp W S A N Γ0 p0) :
    Inv.CostP σ guestCtx (fun t => t = u0) sdLoop authorizationLoopPrice2144 := by
  unfold sdLoop
  have hloop := (authorizationLoop_cost_2144 (Γ0 := Γ0) (s0 := s0) (p0 := p0) (mg := mg)
    hRA hSC hfs hN2144 hxW hxS hxA hxN hfr).pre (P' := fun t => t = u0) (fun t _ ht => by
      subst t
      exact ⟨kpd_base lbp_mono hu hG0 hB, 0, Nat.zero_le _, hl⟩)
  simpa only [Nat.add_zero] using Inv.costP_seq (R := fun _ => True) hloop
    (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return (cw 0)))

private theorem authorizationLoad_cost_2144 {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs}
    {fs : List Frame} {e c : BitVec 64} {rest : List Frame} {mg : BitVec 64}
    (hTE : TeHook σ tTE) (hRA : RaH σ) (hSC : SetCodeH σ) (hfs : fs = (e, c) :: rest) {u0 : State σ}
    (hu : KP HJ gwJ Γ0 s0 p0 fs e mg u0) {W S T Bv : BitVec 64}
    (hl : LA u0.locals [(nm "set_for", .val (.word S)), (nm "written", .val (.word W)),
      (nm "benv", .val (.word Bv)), (nm "te", .val (.word T)), (nm "msg", .val (.word mg))])
    (hW : Fits Γ0 (.ptr tHTh20) W) (hS : Fits Γ0 (.ptr tHTh20) S)
    (hT : ∃ x ∈ Γ0, x.base = T ∧ x.ty = tTE)
    (hN2144 : (fld u0.memory T 152).toNat ≤ 2144) :
    Inv.CostP σ guestCtx (fun t => t = u0)
      (.dec (nm "auths") .one (lLoad "te" 144)
        (.dec (nm "n") .one (lLoad "te" 152) (.dec (nm "i") .one (cw 0) sdLoop)))
      authorizationLoopPrice2144 := by
  have hH := (Hooks.frameCfg_guestHooksR (σ := σ)).hooks
  obtain ⟨hJ, Γ1, p1, hrun, hch, hE, hΦ, h112⟩ := hu
  have hG1 := hrun.2.2.2.2.2.1
  have hp1 := hrun.2.1
  obtain ⟨x, hx, hxb, hxt⟩ := hT
  obtain ⟨x', hx', hb', ht', -⟩ := hrun.2.2.2.1 x hx
  obtain ⟨-, hsub⟩ := hTE.wf Γ1 u0 p1 hG1 hp1 x' hx' (ht'.trans hxt)
  have hxT : x'.base = T := hb'.trans hxb
  rw [hxT] at hsub
  have hu1 : KP HJ gwJ Γ1 u0 p1 fs e mg u0 := ⟨hJ, Γ1, p1, runT_refl hG1 hp1, hch, hE, le_refl _, h112⟩
  have hte : u0.locals.lookup (nm "te") = some (.val (.word T)) := la_lookup hl rfl
  refine Inv.costP_dec fun s _ hs v hv _ => ?_
  subst s
  have hvA := ev_lLoad_eq hte hv
  subst hvA
  set A := fld u0.memory T 144
  have hu2 := kp_locals hH hu1 (setVarHOLFinite (nm "auths") (.val (.word A)) u0).locals
  have hl2 := la_set (s := u0) hl (nm "auths") (.val (.word A))
  set u2 := setVarHOLFinite (nm "auths") (.val (.word A)) u0
  have hte2 : u2.locals.lookup (nm "te") = some (.val (.word T)) := la_lookup hl2 rfl
  refine Inv.costP_dec fun s _ hs v hv _ => ?_
  subst s
  have hvN := ev_lLoad_eq hte2 hv
  subst hvN
  set N := fld u2.memory T 152
  have hu3 := kp_locals hH hu2 (setVarHOLFinite (nm "n") (.val (.word N)) u2).locals
  have hl3 := la_set (s := u2) hl2 (nm "n") (.val (.word N))
  set u3 := setVarHOLFinite (nm "n") (.val (.word N)) u2
  refine Inv.costP_dec fun s _ hs v hv _ => ?_
  subst s
  rw [ev_cw] at hv; obtain rfl := (Option.some.inj hv).symm
  have hu4 := kp_locals hH hu3 (setVarHOLFinite (nm "i") (.val (.word (BitVec.ofNat 64 0))) u3).locals
  have hl4 := la_set (s := u3) hl3 (nm "i") (.val (.word (BitVec.ofNat 64 0)))
  let xs0 : List (MlS × ValueHOL 64) := (nm "n", .val (.word N)) :: (nm "auths", .val (.word A)) ::
    [(nm "set_for", .val (.word S)), (nm "written", .val (.word W)),
      (nm "benv", .val (.word Bv)), (nm "te", .val (.word T)), (nm "msg", .val (.word mg))]
  have hfr : IterFresh xs0 := by
    intro n hn
    simp only [iterNames, List.mem_cons, List.mem_nil_iff, or_false] at hn
    rcases hn with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl <;> rfl
  have hsubA : Hooks.SubArr Γ1 A N.toNat tAUTH 120 := hsub
  exact authorizationLoopReturn_cost_2144 hRA hSC hfs hu4 hG1 hN2144 (xs0 := xs0) rfl rfl rfl rfl hfr hl4
    ⟨fits_ext hrun.2.2.2.1 hW, fits_ext hrun.2.2.2.1 hS, hsubA⟩

private theorem authorizationSetFor_cost_2144 {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs}
    {fs : List Frame} {e c : BitVec 64} {rest : List Frame} {mg : BitVec 64}
    (hTE : TeHook σ tTE) (hRA : RaH σ) (hSC : SetCodeH σ) (hfs : fs = (e, c) :: rest) {u0 : State σ}
    (hu : KP HJ gwJ Γ0 s0 p0 fs e mg u0) {W T Bv : BitVec 64}
    (hl : LA u0.locals [(nm "written", .val (.word W)),
      (nm "benv", .val (.word Bv)), (nm "te", .val (.word T)), (nm "msg", .val (.word mg))])
    (hW : Fits Γ0 (.ptr tHTh20) W) (hT : ∃ x ∈ Γ0, x.base = T ∧ x.ty = tTE)
    (hN2144 : (fld u0.memory T 152).toNat ≤ 2144) :
    Inv.CostP σ guestCtx (fun t => t = u0)
      (.decCall (nm "set_for") .one (nm "htab_new") [cw 20, cw 8]
        (.dec (nm "auths") .one (lLoad "te" 144)
          (.dec (nm "n") .one (lLoad "te" 152) (.dec (nm "i") .one (cw 0) sdLoop))))
      (1 + 12 + authorizationLoopPrice2144) := by
  have hH := (Hooks.frameCfg_guestHooksR (σ := σ)).hooks
  have g := sgOK0 (sg := Shards.newSig (20, 8)) (gw := gwJ) rfl
  have hprice : CalleeCost σ guestCtx (nm "htab_new") 12 :=
    calleeCost_of_tbl (Shards.finalState_sound_guest (σ := σ)).1 (by rfl)
  refine costP_kpDecCallT (Hooks.frameCfg_guestHooksR (σ := σ)) hfs (hn_kp_te T) hn_fp
    g.1 g.2.1 g.2.2 (ks := []) (by simp) hu ?_ (fun _ _ _ _ _ _ h => h) (Or.inl rfl) hprice ?_
  · intro vs hvs Γ1 p1 hr hp hG hL hE
    rw [evs_cw2 hvs]
    obtain ⟨x, hx, hxb, hxt⟩ := hT
    obtain ⟨x1, hx1, hb1, ht1, -⟩ := hr.2.2.2.1 x hx
    exact ⟨argsOK_new, fun _ => ⟨jrNZ_congr rfl hu.1, x1, hx1, hb1.trans hxb, ht1.trans hxt⟩⟩
  · intro vs callee hvs v st hst hsh
    obtain ⟨S, rfl⟩ := val_of_shapeEq_one' hsh
    obtain ⟨hJ, Γ2, p2, hrun, hch, hE, hΦ, h112, Γ1', ⟨hQ1, hQ2⟩, hp2⟩ := hst
    have hG2 := hrun.2.2.2.2.2.1
    have hFS : Fits Γ2 (.ptr tHTh20) S := hQ1 S rfl
    have hu2 : KP HJ gwJ Γ2 st p2 fs e mg st :=
      ⟨hJ, Γ2, p2, runT_refl hG2 hrun.2.1, hch, hE, le_refl _, h112⟩
    have hu2s := kp_locals hH hu2 (setVarHOLFinite (nm "set_for") (.val (.word S))
      { st with locals := u0.locals }).locals
    have hl2 := la_set (s := st) hl (nm "set_for") (.val (.word S))
    obtain ⟨x, hx, hxb, hxt⟩ := hT
    obtain ⟨x', hx', hb', ht', -⟩ := hrun.2.2.2.1 x hx
    exact authorizationLoad_cost_2144 hTE hRA hSC hfs hu2s hl2
      (fits_ext hrun.2.2.2.1 hW) hFS ⟨x', hx', hb'.trans hxb, ht'.trans hxt⟩ (by
        change (fld st.memory T 152).toNat ≤ 2144
        rw [hQ2]; exact hN2144)

private theorem authorizationS3_cost_2144 {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs}
    {fs : List Frame} {e c : BitVec 64} {rest : List Frame} {mg : BitVec 64}
    (hTE : TeHook σ tTE) (hRA : RaH σ) (hSC : SetCodeH σ) (hfs : fs = (e, c) :: rest) {u0 : State σ}
    (hu : KP HJ gwJ Γ0 s0 p0 fs e mg u0) {W T Bv vzv : BitVec 64}
    (hl : LA u0.locals [(nm "vz", .val (.word vzv)), (nm "written", .val (.word W)),
      (nm "benv", .val (.word Bv)), (nm "te", .val (.word T)), (nm "msg", .val (.word mg))])
    (hW : Fits Γ0 (.ptr tHTh20) W) (hT : ∃ x ∈ Γ0, x.base = T ∧ x.ty = tTE)
    (hN2144 : (fld u0.memory T 152).toNat ≤ 2144) :
    Inv.CostP σ guestCtx (fun t => t = u0)
      (.seq (.ite (.cmp .equal (lv (nm "vz")) (cw 0))
          (callD (nm "htab_set") [lv (nm "written"), lLoad "msg" 32, cw 1]) .skip)
        (.decCall (nm "set_for") .one (nm "htab_new") [cw 20, cw 8]
          (.dec (nm "auths") .one (lLoad "te" 144)
            (.dec (nm "n") .one (lLoad "te" 152) (.dec (nm "i") .one (cw 0) sdLoop)))))
      (tableSetPrice + (1 + 12 + authorizationLoopPrice2144)) := by
  have hmsg : u0.locals.lookup (nm "msg") = some (.val (.word mg)) := la_lookup hl rfl
  have hwr : u0.locals.lookup (nm "written") = some (.val (.word W)) := la_lookup hl rfl
  have branchCost : Cost σ guestCtx
      (.ite (.cmp .equal (lv (nm "vz")) (cw 0))
        (callD (nm "htab_set") [lv (nm "written"), lLoad "msg" 32, cw 1]) .skip) tableSetPrice := by
    simpa only [Nat.max_zero] using cost_ite (tableSet_cost (σ := σ) _) (cost_skip (σ := σ) (X := guestCtx))
  refine costP_seq_of_plp branchCost
    (K := fun t => KP HJ gwJ Γ0 s0 p0 fs e mg t ∧ fld t.memory T 152 = fld u0.memory T 152)
    (L := fun L => LA L [(nm "vz", .val (.word vzv)), (nm "written", .val (.word W)),
      (nm "benv", .val (.word Bv)), (nm "te", .val (.word T)), (nm "msg", .val (.word mg))])
    (hoareG_ite
      (hoareG_pre (fun s hs h hg => plp_of_ps hl (hoareG_kp_call_te hfs (hs_kp_te T) hs_fp rfl hu ?_ (fun _ _ _ _ _ _ h => h) s hs h hg)) fun _ _ h => h.1)
      (hoareG_pre (hoareG_skip fun _ _ h => by rw [h]; exact Or.inl ⟨rfl, ⟨hu, rfl⟩, hl⟩) fun _ _ h => h.1))
    fun u2 ⟨hk2, hteq⟩ hl2 => ?_
  · intro vs hvs Γ1 p1 hr hp hG hL hE
    rw [evs_lv_ll_cw hwr hmsg hvs]
    obtain ⟨x, hx, hxb, hxt⟩ := hT
    obtain ⟨x1, hx1, hb1, ht1, -⟩ := hr.2.2.2.1 x hx
    exact ⟨argsOK_set (fits_ext hr.2.2.2.1 hW) (msgbuf hfs hu hp hE (off := 32) (by simp [msgXOffs])),
      fun _ => ⟨x1, hx1, hb1.trans hxb, ht1.trans hxt⟩⟩
  · exact authorizationSetFor_cost_2144 hTE hRA hSC hfs hk2 (la_drop hl2 rfl) hW hT
      (hteq ▸ hN2144)

private theorem authorizationS2_cost_2144 {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs}
    {fs : List Frame} {e c : BitVec 64} {rest : List Frame} {mg : BitVec 64}
    (hTE : TeHook σ tTE) (hRA : RaH σ) (hSC : SetCodeH σ) (hfs : fs = (e, c) :: rest) {u0 : State σ}
    (hu : KP HJ gwJ Γ0 s0 p0 fs e mg u0) {W T Bv : BitVec 64}
    (hl : LA u0.locals [(nm "written", .val (.word W)),
      (nm "benv", .val (.word Bv)), (nm "te", .val (.word T)), (nm "msg", .val (.word mg))])
    (hW : Fits Γ0 (.ptr tHTh20) W) (hT : ∃ x ∈ Γ0, x.base = T ∧ x.ty = tTE)
    (hN2144 : (fld u0.memory T 152).toNat ≤ 2144) :
    Inv.CostP σ guestCtx (fun t => t = u0)
      (.decCall (nm "vz") .one (nm "u256_is_zero")
        [.load (.comb [.one, .one, .one, .one]) (.op .add [lv (nm "te"), cw 16])]
        (.seq (.ite (.cmp .equal (lv (nm "vz")) (cw 0))
            (callD (nm "htab_set") [lv (nm "written"), lLoad "msg" 32, cw 1]) .skip)
          (.decCall (nm "set_for") .one (nm "htab_new") [cw 20, cw 8]
            (.dec (nm "auths") .one (lLoad "te" 144)
              (.dec (nm "n") .one (lLoad "te" 152) (.dec (nm "i") .one (cw 0) sdLoop))))))
      (1 + 0 + (tableSetPrice + (1 + 12 + authorizationLoopPrice2144))) := by
  have hH := (Hooks.frameCfg_guestHooksR (σ := σ)).hooks
  have g := sgOK0 (sg := (⟨[.any], [], [], false⟩ : Sig)) (gw := gwJ) rfl
  have hprice : CalleeCost σ guestCtx (nm "u256_is_zero") 0 :=
    calleeCost_of_tbl (Shards.finalState_sound_guest (σ := σ)).1 (by rfl)
  refine costP_kpDecCallT (Hooks.frameCfg_guestHooksR (σ := σ)) hfs (uz_kp_te T) uz_fp
    g.1 g.2.1 g.2.2 (ks := []) (by simp) hu
    (fun vs hvs _ _ _ _ _ _ _ => ⟨argsOK_any (by simp) (by simpa using evs_len hvs), fun _ => jrNZ_congr rfl hu.1⟩)
    (fun _ _ _ _ _ _ h => h) (Or.inl rfl) hprice ?_
  intro vs callee hvs v st hst hsh
  have hteq : fld st.memory T 152 = fld u0.memory T 152 := by
    obtain ⟨_, _, _, _, _, _, _, _, _, hq, _⟩ := hst
    exact hq
  have hst' := kp_of_kpd hst
  have hu1 := kp_locals hH hst' (setVarHOLFinite (nm "vz") v { st with locals := u0.locals }).locals
  have hl1 := la_set (s := st) hl (nm "vz") v
  obtain ⟨vzv, rfl⟩ := val_of_shapeEq_one' hsh
  exact authorizationS3_cost_2144 hTE hRA hSC hfs hu1 hl1 hW hT (by
    change (fld st.memory T 152).toNat ≤ 2144
    rw [hteq]; exact hN2144)

private theorem authorizationS1_cost_2144 {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs}
    {fs : List Frame} {e c : BitVec 64} {rest : List Frame} {mg : BitVec 64}
    (hTE : TeHook σ tTE) (hRA : RaH σ) (hSC : SetCodeH σ) (hfs : fs = (e, c) :: rest) {u0 : State σ}
    (hu : KP HJ gwJ Γ0 s0 p0 fs e mg u0) {W T Bv : BitVec 64}
    (hl : LA u0.locals [(nm "written", .val (.word W)),
      (nm "benv", .val (.word Bv)), (nm "te", .val (.word T)), (nm "msg", .val (.word mg))])
    (hW : Fits Γ0 (.ptr tHTh20) W) (hT : ∃ x ∈ Γ0, x.base = T ∧ x.ty = tTE)
    (hN2144 : (fld u0.memory T 152).toNat ≤ 2144) :
    Inv.CostP σ guestCtx (fun t => t = u0)
      (.seq (callD (nm "htab_set") [lv (nm "written"), lLoad "te" 0, cw 1])
        (.decCall (nm "vz") .one (nm "u256_is_zero")
          [.load (.comb [.one, .one, .one, .one]) (.op .add [lv (nm "te"), cw 16])]
          (.seq (.ite (.cmp .equal (lv (nm "vz")) (cw 0))
              (callD (nm "htab_set") [lv (nm "written"), lLoad "msg" 32, cw 1]) .skip)
            (.decCall (nm "set_for") .one (nm "htab_new") [cw 20, cw 8]
              (.dec (nm "auths") .one (lLoad "te" 144)
                (.dec (nm "n") .one (lLoad "te" 152) (.dec (nm "i") .one (cw 0) sdLoop)))))))
      (tableSetPrice + (1 + 0 + (tableSetPrice + (1 + 12 + authorizationLoopPrice2144)))) := by
  have hte : u0.locals.lookup (nm "te") = some (.val (.word T)) := la_lookup hl rfl
  have hwr : u0.locals.lookup (nm "written") = some (.val (.word W)) := la_lookup hl rfl
  have hCall : HoareG σ guestCtx (fun t => t = u0)
      (callD (nm "htab_set") [lv (nm "written"), lLoad "te" 0, cw 1])
      (PS (fun t => KP HJ gwJ Γ0 s0 p0 fs e mg t ∧ fld t.memory T 152 = fld u0.memory T 152)
        u0.locals) := by
    refine hoareG_kp_call_te hfs (hs_kp_te T) hs_fp rfl hu ?_ (fun _ _ _ _ _ _ h => h)
    intro vs hvs Γ1 p1 hr hp hG hL hE
    rw [evs_lv_ll_cw hwr hte hvs]
    obtain ⟨x, hx, hxb, hxt⟩ := hT
    obtain ⟨x', hx', hb', ht', -⟩ := hrun_ext hr hx
    obtain ⟨hbuf, -⟩ := hTE.wf Γ1 u0 p1 hG hp x' hx' (ht'.trans hxt)
    refine ⟨argsOK_set (fits_ext hr.2.2.2.1 hW) ?_, fun _ => ⟨x', hx', hb'.trans hxb, ht'.trans hxt⟩⟩
    rw [fld_zero_eq, ← hxb, ← hb']; exact hbuf
  refine costP_seq_of_plp (tableSet_cost _)
    (K := fun t => KP HJ gwJ Γ0 s0 p0 fs e mg t ∧ fld t.memory T 152 = fld u0.memory T 152)
    (L := Eq u0.locals)
    (fun s hctx hp hgood => plp_of_ps rfl (hCall s hctx hp hgood)) ?_
  intro u1 ⟨hk1, hteq⟩ hl1
  have hl1' : LA u1.locals [(nm "written", .val (.word W)),
      (nm "benv", .val (.word Bv)), (nm "te", .val (.word T)), (nm "msg", .val (.word mg))] := by
    rw [← hl1]; exact hl
  exact authorizationS2_cost_2144 hTE hRA hSC hfs hk1 hl1' hW hT (hteq ▸ hN2144)

private theorem authorizationS0_cost_2144 {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs}
    {fs : List Frame} {e c : BitVec 64} {rest : List Frame} {mg : BitVec 64}
    (hTE : TeHook σ tTE) (hRA : RaH σ) (hSC : SetCodeH σ) (hfs : fs = (e, c) :: rest) {u0 : State σ}
    (hu : KP HJ gwJ Γ0 s0 p0 fs e mg u0) {T Bv : BitVec 64}
    (hl : LA u0.locals [(nm "benv", .val (.word Bv)), (nm "te", .val (.word T)),
      (nm "msg", .val (.word mg))])
    (hT : ∃ x ∈ Γ0, x.base = T ∧ x.ty = tTE)
    (hN2144 : (fld u0.memory T 152).toNat ≤ 2144) :
    Inv.CostP σ guestCtx (fun t => t = u0)
      (.decCall (nm "written") .one (nm "htab_new") [cw 20, cw 8]
        (.seq (callD (nm "htab_set") [lv (nm "written"), lLoad "te" 0, cw 1])
          (.decCall (nm "vz") .one (nm "u256_is_zero")
            [.load (.comb [.one, .one, .one, .one]) (.op .add [lv (nm "te"), cw 16])]
            (.seq (.ite (.cmp .equal (lv (nm "vz")) (cw 0))
                (callD (nm "htab_set") [lv (nm "written"), lLoad "msg" 32, cw 1]) .skip)
              (.decCall (nm "set_for") .one (nm "htab_new") [cw 20, cw 8]
                (.dec (nm "auths") .one (lLoad "te" 144)
                  (.dec (nm "n") .one (lLoad "te" 152) (.dec (nm "i") .one (cw 0) sdLoop))))))))
      authorizationDelegationPrice2144 := by
  have hH := (Hooks.frameCfg_guestHooksR (σ := σ)).hooks
  have g := sgOK0 (sg := Shards.newSig (20, 8)) (gw := gwJ) rfl
  have hprice : CalleeCost σ guestCtx (nm "htab_new") 12 :=
    calleeCost_of_tbl (Shards.finalState_sound_guest (σ := σ)).1 (by rfl)
  refine costP_kpDecCallT (Hooks.frameCfg_guestHooksR (σ := σ)) hfs (hn_kp_te T) hn_fp
    g.1 g.2.1 g.2.2 (ks := []) (by simp) hu ?_ (fun _ _ _ _ _ _ h => h) (Or.inl rfl) hprice ?_
  · intro vs hvs Γ1 p1 hr hp hG hL hE
    rw [evs_cw2 hvs]
    obtain ⟨x, hx, hxb, hxt⟩ := hT
    obtain ⟨x1, hx1, hb1, ht1, -⟩ := hr.2.2.2.1 x hx
    exact ⟨argsOK_new, fun _ => ⟨jrNZ_congr rfl hu.1, x1, hx1, hb1.trans hxb, ht1.trans hxt⟩⟩
  · intro vs callee hvs v st hst hsh
    obtain ⟨W, rfl⟩ := val_of_shapeEq_one' hsh
    obtain ⟨hJ, Γ2, p2, hrun, hch, hE, hΦ, h112, Γ1', ⟨hQ1, hQ2⟩, hp2⟩ := hst
    have hG2 := hrun.2.2.2.2.2.1
    have hFW : Fits Γ2 (.ptr tHTh20) W := hQ1 W rfl
    have hu2 : KP HJ gwJ Γ2 st p2 fs e mg st :=
      ⟨hJ, Γ2, p2, runT_refl hG2 hrun.2.1, hch, hE, le_refl _, h112⟩
    have hu2s := kp_locals hH hu2 (setVarHOLFinite (nm "written") (.val (.word W))
      { st with locals := u0.locals }).locals
    have hl2 := la_set (s := st) hl (nm "written") (.val (.word W))
    obtain ⟨x, hx, hxb, hxt⟩ := hT
    obtain ⟨x', hx', hb', ht', -⟩ := hrun.2.2.2.1 x hx
    exact authorizationS1_cost_2144 hTE hRA hSC hfs hu2s hl2 hFW
      ⟨x', hx', hb'.trans hxb, ht'.trans hxt⟩ (by
        change (fld st.memory T 152).toNat ≤ 2144
        rw [hQ2]; exact hN2144)

private theorem authorizationS00_cost_2144 {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs}
    {fs : List Frame} {e c : BitVec 64} {rest : List Frame} {mg : BitVec 64}
    (hTE : TeHook σ tTE) (hRA : RaH σ) (hSC : SetCodeH σ) (hfs : fs = (e, c) :: rest) {u0 : State σ}
    (hu : KP HJ gwJ Γ0 s0 p0 fs e mg u0)
    (hl : LA u0.locals [(nm "msg", .val (.word mg))])
    (hN2144 : (fld u0.memory (fld u0.memory mg 8) 152).toNat ≤ 2144) :
    Inv.CostP σ guestCtx (fun t => t = u0)
      (.dec (nm "te") .one (lLoad "msg" 8)
        (.dec (nm "benv") .one (lLoad "msg" 0)
          (.decCall (nm "written") .one (nm "htab_new") [cw 20, cw 8]
            (.seq (callD (nm "htab_set") [lv (nm "written"), lLoad "te" 0, cw 1])
              (.decCall (nm "vz") .one (nm "u256_is_zero")
                [.load (.comb [.one, .one, .one, .one]) (.op .add [lv (nm "te"), cw 16])]
                (.seq (.ite (.cmp .equal (lv (nm "vz")) (cw 0))
                    (callD (nm "htab_set") [lv (nm "written"), lLoad "msg" 32, cw 1]) .skip)
                  (.decCall (nm "set_for") .one (nm "htab_new") [cw 20, cw 8]
                    (.dec (nm "auths") .one (lLoad "te" 144)
                      (.dec (nm "n") .one (lLoad "te" 152)
                        (.dec (nm "i") .one (cw 0) sdLoop))))))))))
      authorizationDelegationPrice2144 := by
  have hH := (Hooks.frameCfg_guestHooksR (σ := σ)).hooks
  obtain ⟨hJ, Γ1, p1, hrun, hch, hE, hΦ, h112⟩ := hu
  have hG1 := hrun.2.2.2.2.2.1
  have hp1 := hrun.2.1
  have hu1 : KP HJ gwJ Γ1 u0 p1 fs e mg u0 :=
    ⟨hJ, Γ1, p1, runT_refl hG1 hp1, hch, hE, le_refl _, h112⟩
  have hTo := te_obj hTE hfs hu1 hG1 hp1 hE
  have hmsg : u0.locals.lookup (nm "msg") = some (.val (.word mg)) := la_lookup hl rfl
  refine Inv.costP_dec fun s _ hs v hv _ => ?_
  subst s
  have hvT := ev_lLoad_eq hmsg hv
  subst hvT
  set T := fld u0.memory mg 8 with hTd
  have hu2 := kp_locals hH hu1 (setVarHOLFinite (nm "te") (.val (.word T)) u0).locals
  have hl2 := la_set (s := u0) hl (nm "te") (.val (.word T))
  set u2 := setVarHOLFinite (nm "te") (.val (.word T)) u0 with hu2d
  have hmsg2 : u2.locals.lookup (nm "msg") = some (.val (.word mg)) := la_lookup hl2 rfl
  refine Inv.costP_dec fun s _ hs v hv _ => ?_
  subst s
  have hvB := ev_lLoad_eq hmsg2 hv
  subst hvB
  set Bv := fld u2.memory mg 0 with hBd
  have hu3 := kp_locals hH hu2 (setVarHOLFinite (nm "benv") (.val (.word Bv)) u2).locals
  have hl3 := la_set (s := u2) hl2 (nm "benv") (.val (.word Bv))
  exact authorizationS0_cost_2144 hTE hRA hSC hfs hu3 hl3 hTo hN2144

private theorem authorizationBody_cost_2144 {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs}
    {fs : List Frame} {e c : BitVec 64} {rest : List Frame}
    (hTE : TeHook σ tTE) (hRA : RaH σ) (hSC : SetCodeH σ)
    (hfs : fs = (e, c) :: rest) (hs0 : KP HJ gwJ Γ0 s0 p0 fs e (fld s0.memory e 112) s0)
    (hN2144 : (fld s0.memory (fld s0.memory (fld s0.memory e 112) 8) 152).toNat ≤ 2144) :
    Inv.CostP σ guestCtx (fun u => u = s0) sdBody authorizationDelegationPrice2144 := by
  have hH := (Hooks.frameCfg_guestHooksR (σ := σ)).hooks
  set mg := fld s0.memory e 112 with hmg
  have he0 : gword s0 nmEv = some e := by
    obtain ⟨-, Γ1, p1, -, hch, -⟩ := hs0
    exact ev_head (hfs ▸ hch)
  rw [sdBody_eq]
  unfold sdBodyX
  refine Inv.costP_dec fun s _ hs vm hvm _ => ?_
  subst s
  obtain ⟨rfl, -⟩ := ev_gLoad_eq he0 hvm
  have hu1 := kp_locals hH hs0 (setVarHOLFinite (nm "msg") (.val (.word mg)) s0).locals
  have hl1 : LA (setVarHOLFinite (nm "msg") (.val (.word mg)) s0).locals
      [(nm "msg", .val (.word mg))] := fun x v hx => by
    simp only [List.lookup] at hx
    by_cases hxn : x == nm "msg"
    · simp only [hxn] at hx
      have : x = nm "msg" := by simpa using hxn
      subst this; rw [← Option.some.inj hx]; exact lk_set_self _ _ _
    · simp [hxn] at hx
  exact authorizationS00_cost_2144 hTE hRA hSC hfs hu1 hl1 hN2144

def AuthorizationPre2144 {σ : Type} (fs : List Frame) (vs : List (ValueHOL 64)) (s : State σ) : Prop :=
  AuthorizationBothProof.AuthorizationPre fs vs s ∧
    ∀ e, gword s nmEv = some e →
      (fld s.memory (fld s.memory (fld s.memory e 112) 8) 152).toNat ≤ 2144

theorem authorizationCallee_cost_2144 (hTE : TeHook σ tTE) (hRA : RaH σ) (hSC : SetCodeH σ)
    (fs : List Frame) :
    Inv.CalleeCostP σ guestCtx (nm "set_delegation") (AuthorizationPre2144 fs)
      authorizationDelegationPrice2144 := by
  intro vs body callee rs hl s hctx ⟨_, hpre, hN⟩ hgood
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -⟩ := lookupCode_zero code_sd hl
  obtain ⟨Γ, hG, _, hch, hE, hJ⟩ := hpre
  have ⟨p, hps, _⟩ := hG
  obtain ⟨e, c, rest, hfs, _, _, _⟩ := hch.chain
  have he0 : gword s nmEv = some e := ev_head (hfs ▸ hch)
  have hk : KP (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ s p fs e (fld s.memory e 112) s :=
    ⟨hJ, Γ, p, runT_refl hG hps, hch, hE, le_refl _, rfl⟩
  exact authorizationBody_cost_2144 hTE hRA hSC hfs hk (hN e he0) s hctx rfl hgood

private theorem authorizationBranch_cost_2144 (hTE : TeHook σ tTE) (hRA : RaH σ) (hSC : SetCodeH σ)
    {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs} {fs : List Frame} {e mg : BitVec 64} {u0 : State σ}
    (hu : KP HJ gwJ Γ0 s0 p0 fs e mg u0)
    (hN : ∀ e', gword u0 nmEv = some e' →
      (fld u0.memory (fld u0.memory (fld u0.memory e' 112) 8) 152).toNat ≤ 2144) :
    Inv.CostP σ guestCtx (fun t => t = u0) d0A (1 + authorizationDelegationPrice2144 + 1) := by
  unfold d0A
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) ?_
  · refine Inv.costP_callD (authorizationCallee_cost_2144 hTE hRA hSC fs) ?_
    intro s _ hs vs hvs callee
    subst s
    obtain rfl := evs_zero hvs
    obtain ⟨hJ, Γ, p, hrun, hch, hE, _, _⟩ := hu
    have hG := hrun.2.2.2.2.2.1
    refine ⟨⟨Γ, (G_locFree Hooks.guestHooksR_lawful u0 callee (u0.clock - 1)).mpr hG, rfl,
      chainL_congr (s := u0) (s' := callEntryStateHOLFinite u0 callee) rfl rfl hch,
      chainE_congr (s := u0) (s' := callEntryStateHOLFinite u0 callee) rfl rfl hE,
      jrNZ_congr rfl hJ⟩, hN⟩
  · exact Inv.costP_of_cost (ThirdSourceAnalyzer.cost_guest_costA (by decide_cbv))

theorem authorizationDepthBody_cost_2144 (hTE : TeHook σ tTE) (hRA : RaH σ) (hSC : SetCodeH σ)
    {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs} {fs : List Frame} {e c : BitVec 64} {rest : List Frame}
    (hfs : fs = (e, c) :: rest) (hs0 : KP HJ gwJ Γ0 s0 p0 fs e (fld s0.memory e 112) s0)
    (hN : ∀ e', gword s0 nmEv = some e' →
      (fld s0.memory (fld s0.memory (fld s0.memory e' 112) 8) 152).toNat ≤ 2144) :
    Inv.CostP σ guestCtx (fun u => u = s0) d0Body authorizationDepthPrice2144 := by
  have hH := (Hooks.frameCfg_guestHooksR (σ := σ)).hooks
  set mg := fld s0.memory e 112
  have he0 : gword s0 nmEv = some e := by
    obtain ⟨_, Γ1, p1, _, hch, _⟩ := hs0
    exact ev_head (hfs ▸ hch)
  rw [d0Body_eq]
  unfold d0BodyX
  have tail :
      Inv.CostP σ guestCtx (fun u => u = s0)
        (.dec (nm "msg") .one (gLoad "ev" 112)
          (.dec (nm "te") .one (lLoad "msg" 8)
            (.seq (.ite (.cmp .notEqual (lLoad "te" 152) (cw 0)) d0A .skip) d0Rest)))
        authorizationDepthPrice2144 := by
    refine Inv.costP_dec fun s _ hs vm hvm _ => ?_
    subst s
    obtain ⟨rfl, _⟩ := ev_gLoad_eq he0 hvm
    have hu1 := kp_locals hH hs0 (setVarHOLFinite (nm "msg") (.val (.word mg)) s0).locals
    set u1 := setVarHOLFinite (nm "msg") (.val (.word mg)) s0
    have hmsg1 : u1.locals.lookup (nm "msg") = some (.val (.word mg)) := lk_set_self _ _ _
    refine Inv.costP_dec fun s _ hs vt hvt _ => ?_
    subst s
    have hvT := ev_lLoad_eq hmsg1 hvt
    subst hvT
    set T := fld u1.memory mg 8
    have hu2 := kp_locals hH hu1 (setVarHOLFinite (nm "te") (.val (.word T)) u1).locals
    unfold authorizationDepthPrice2144
    refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
      (Inv.costP_of_cost (by
        unfold d0Rest restPrice
        exact (cost_seq cost_skip (cost_seq (cost_call (Bh := 0)
          InitECandidate.Solver.Band3.GetAcctFast2.prepare_dispatch_cost
          (by intro _ _ _ _ h; cases h)) (cost_seq cost_skip (cost_return _)))).mono (by omega)))
    have hbranch : Inv.CostP σ guestCtx
        (fun t => t = setVarHOLFinite (nm "te") (.val (.word T)) u1)
        d0A (1 + authorizationDelegationPrice2144 + 1) :=
      authorizationBranch_cost_2144 hTE hRA hSC hu2 hN
    refine (Inv.costP_ite (hbranch.pre (fun _ _ h => h.1))
      (Inv.costP_of_cost (cost_skip (σ := σ) (X := guestCtx)))).mono ?_
    simp only [Nat.max_zero, Nat.le_refl]
  simpa only [Nat.zero_add] using Inv.costP_seq
    (Inv.costP_of_cost (cost_skip (σ := σ) (X := guestCtx)))
    (fun s hctx h _ _ => by simpa only [evaluateHOLFiniteState_skip] using h)
    tail

/-- **`depth0_prepare` conditional cost under `te[152] ≤ 2144`** (`~0.00205 × 10^18`, down from `2.002 × 10^18`). -/
theorem authorizationDepth_cost_2144 (M : Nat) :
    Inv.CalleeCostP σ guestCtx (nm "depth0_prepare")
      (fun _ s => Entry.PI M s ∧
        ∀ e, gword s nmEv = some e →
          (fld s.memory (fld s.memory (fld s.memory e 112) 8) 152).toNat ≤ 2144)
      authorizationDepthPrice2144 := by
  intro vs body callee rs hl s hs ⟨_, hP, hN⟩ hgood
  rw [guestCtx_code] at hl
  obtain ⟨rfl, _, _⟩ := lookupCode_zero code_d0 hl
  obtain ⟨Γ, p, hG, hp, ⟨⟨fs, hch, hE⟩, _⟩, hJ⟩ := hP
  obtain ⟨e, c, rest, hfs, _, _, _⟩ := hch.chain
  have hk : KP HJ gwJ Γ s p fs e (fld s.memory e 112) s :=
    ⟨hJ, Γ, p, runT_refl hG hp, hch, hE, le_refl _, rfl⟩
  exact authorizationDepthBody_cost_2144 teHook_proved raH_proved setCodeH_proved hfs hk hN s hs rfl hgood

#print axioms authorizationDepth_cost_2144

end InitECandidate.Solver.M6.AuthDepth2144
