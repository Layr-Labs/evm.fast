import InitECandidate.Solver.MemSafe.Inc.Spec
import InitECandidate.Solver.Dst.Union
import InitECandidate.Solver.MemSafe.CsrCost.Span
import InitECandidate.Solver.Walk.H23A
import InitECandidate.Solver.MemSafe.Inc.IcsLoopK
import InitECandidate.Solver.Copy.BoundCopy
import InitECandidate.Solver.Tight2.HtabAmort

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

/-- **The table merge**, paired: the source table `c[136]` and destination table `e[136]` are
distinct live tables of `Γ`, so `Dst.un_cost_G` prices the union at `129.85T` (`5,734×` drop!). -/
theorem hch_un (hF : FoldOK σ guestCtx guestC H) (hM : HooksMono guestC H) (hLH : LstHooks H)
    (hT : HtabHooks H) (hc : ICtx H Γ0 s0 p0 e0 c0) :
    HCh (fun u => IT H Γ0 s0 p0 e0 c0 u) (callD (nm "htab_union_into") [evLd 136, chLd 136])
      (fun r t => r = none ∧ IT H Γ0 s0 p0 e0 c0 t) (1 + Dst.bUnFast + 0) := by
  have hH := hF.hH
  refine ⟨fun t ht hI htr => un_step hF hM hLH hT hc hI t ht rfl htr,
    Inv.costP_callD (Dst.un_cost_G hF hM hT) fun s _ hI vs hvs callee => ?_⟩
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
  obtain ⟨D1, hD1, hD1b, hD1t, -⟩ := Struct.trk_ext hTk D0 hD0
  obtain ⟨S1, hS1, hS1b, hS1t, -⟩ := Struct.trk_ext hTk S0 hS0
  have eD : rd s.memory (e0.base + BitVec.ofNat 64 136) = D1.base := by
    rw [hD1b, hD0b]; exact h17
  have eS : rd s.memory (c0.base + BitVec.ofNat 64 136) = S1.base := by
    rw [hS1b, hS0b]; exact hc17
  refine ⟨D1.base, S1.base, Γ, p, th, th, D1, S1, by rw [eD, eS],
    Struct.G_congr (s := s) hH rfl rfl rfl rfl hG, (Frames.ptrsOf_congr rfl).trans hp,
    hth, hth, rfl, rfl, hD1, hS1, hD1t.trans hD0t, hS1t.trans hS0t, rfl, rfl,
    by rw [hD1b, hS1b, hD0b, hS0b]; exact hDS⟩

/-- Maximum live heap span in bytes (`251,658,240`). -/
abbrev heapSpanBytes : Nat := heapEnd - heapBase

/-- Amortized cost of `lst_push` under `G` with `hpPot1` (`18` ticks vs `7.86M`). -/
abbrev bLpAmort : Nat := 18

/-- Amortized cost of `log_append` under `G` with `hpPot1` (`19` ticks). -/
abbrev bLaAmort : Nat := 1 + bLpAmort + 0

/-- Amortized cost of one `icsLoop` iteration under `G` with `hpPot1` (`20` ticks). -/
abbrev icsBodyBAmort : Nat := (1 + bLaAmort) + 0

/-- Maximum child log count in a live `IsLstA` heap array: `251,658,240 / 8 = 31,457,280`. -/
abbrev icsLoopMaxN : Nat := (heapEnd - heapBase) / 8

/-- Conditional cost of `icsLoop` under `G` (`912.3M` vs `247.4T` — **`271,200×` drop**!). -/
abbrev icsLoopBG : Nat := (icsLoopMaxN + 1) * (icsBodyBAmort + 1) + heapSpanBytes

private theorem lst_obj_size_le {p : Ptrs} {Γ : Gam} {x : Obj}
    (hord : p.Ordered) (hL : Layout guestC p Γ) (hx : x ∈ Γ) : x.size ≤ heapSpanBytes := by
  have hlive := (hL.1 x hx).2.2.2.2
  rcases hord with ⟨h1, h2, h3, h4, h5, -⟩
  cases hreg : (guestC.ty x.ty).region <;> rw [hreg] at hlive <;>
    simp only [Region.Live, heapSpanBytes, heapBase, heapEnd, scratchEnd] at hlive h1 h2 h3 h4 h5 ⊢ <;> omega

private theorem hp_lookup_of_ptrs {s : State σ} {p : Ptrs} (hp : ptrsOf s = some p) :
    ∃ P0 : BitVec 64, s.globals.lookup Inv.hpN = some (.val (.word P0)) ∧ P0.toNat = p.hp := by
  unfold ptrsOf at hp
  cases hgh : gword s gHeap with
  | none => simp [hgh] at hp
  | some wh =>
    cases hgf : gword s gFrame with
    | none => simp [hgh, hgf] at hp
    | some wf =>
      cases hgs : gword s gScratch with
      | none => simp [hgh, hgf, hgs] at hp
      | some ws =>
        simp [hgh, hgf, hgs] at hp
        exact ⟨wh, AllocImpl.lookup_of_gword hgh, by rw [← hp]⟩

private def LpPreG (H : Hooks σ) (vs : List (ValueHOL 64)) (s : State σ) : Prop :=
  ∃ (Γ : Gam) (L : Obj), G guestC H Γ s ∧ L ∈ Γ ∧ L.ty ∈ lstTys ∧
    vs = [.val (.word L.base), .val (.word (BitVec.ofNat 64 (lstE L.ty)))]

private theorem lst_push_amort1 {H : Hooks σ} (hLH : LstHooks H) :
    Tight2.CalleeAmort1 σ (nm "lst_push") (LpPreG H) bLpAmort := by
  have hAlloc : CalleeCost σ guestCtx (nm "alloc") 2 :=
    CompactCostReplay.accepted (f := nm "alloc") (B := 2) (by decide_cbv)
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, rfl, -, -, hA, hB⟩ := lookupCode_two code_lst_push (by decide) hl
  unfold lpBody
  refine Tight2.amort1_dec ?_
  rintro s hctx ⟨hloc, Γ, L, hG, hLΓ, hLt, hvs⟩ v1 hv1 -
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl⟩ := hvs
  obtain ⟨p, hp, hord, hLay, -, -, -, hW⟩ := id hG
  obtain ⟨P0, hP0, hP0eq⟩ := hp_lookup_of_ptrs hp
  have hP0hi : P0.toNat ≤ heapEnd := by rw [hP0eq]; exact hord.2.1
  have hlw : lstW Γ s L := hLH.get Γ s L hLt (hW L hLΓ)
  obtain ⟨-, -, -, hNleC, _, x, hx, hxb, _, hsz⟩ := hlw
  have hxspan : x.size ≤ heapSpanBytes := lst_obj_size_le hord hLay hx
  have hxal : x.base.toNat % 8 = 0 := (hLay.1 x hx).1
  have hl_lk : s.locals.lookup (nm "l") = some (.val (.word L.base)) := by rw [hloc]; exact hA
  have hesz_lk : s.locals.lookup (nm "esz") = some (.val (.word (BitVec.ofNat 64 (lstE L.ty)))) := by
    rw [hloc]; exact hB
  have hv1' : v1 = .val (.word (lN s.memory L)) :=
    lp_ev_ld (ev_add2 (lp_ev_lv hl_lk) (ev_cw s 8)) hv1
  subst hv1'
  refine Tight2.amort1_dec fun s1 _ hs1 v2 hv2 _ => ?_
  subst hs1
  have hv2' : v2 = .val (.word (lC s.memory L)) := by
    have hl_s1 : (setVarHOLFinite (nm "n") (.val (.word (lN s.memory L))) s).locals.lookup (nm "l") =
        some (.val (.word L.base)) := by rw [lk_set_ne _ _ (by decide)]; exact hl_lk
    exact lp_ev_ld (ev_add2 (lp_ev_lv hl_s1) (ev_cw _ 16)) hv2
  subst hv2'
  have hPost : Tight2.Amort1 (fun _ : State σ => True) lpTail 0 := by
    unfold lpTail
    exact Tight2.amort1_of_cost_gwFree (cost_seq (cost_store _ _) (cost_return _)) (by decide_cbv)
  have hSkip : Tight2.Amort1 (fun _ : State σ => True) .skip 0 :=
    Tight2.amort1_of_cost_gwFree cost_skip (by decide_cbv)
  have hle1 : bLpAmort + 0 ≤ bLpAmort := by decide
  have hle2 : max bLpAmort 0 ≤ bLpAmort := by decide
  refine (Tight2.amort1_seq (Ba := bLpAmort) (Bb := 0) (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) hPost).mono hle1
  refine (Tight2.amort1_ite (Ba := bLpAmort) (Bb := 0) ?_ (hSkip.pre fun _ _ _ => trivial)).mono hle2
  -- Now prove `lpGrow` has `Amort1` bound `bLpAmort = 18`!
  intro s2 hs2 ⟨hs2eq, _⟩ hg
  subst hs2eq
  revert hg; unfold lpGrow
  rw [evaluateHOLFiniteState_eq_evaluate_def _ (.decCall (nm "np") .one (nm "alloc") _ _)]
  dsimp only
  set s2 := setVarHOLFinite (nm "cap") (.val (.word (lC s.memory L)))
    (setVarHOLFinite (nm "n") (.val (.word (lN s.memory L))) s)
  letI : DecidablePred s2.memaddrs := fun y => Classical.propDecidable (s2.memaddrs y)
  have hl_esz : s2.locals.lookup (nm "esz") = some (.val (.word (BitVec.ofNat 64 (lstE L.ty)))) := by
    rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hesz_lk
  have hl_cap : s2.locals.lookup (nm "cap") = some (.val (.word (lC s.memory L))) := lk_set_self _ _ _
  have hwa_ev : ev s2 (.panop .mul [.panop .mul [lv (nm "esz"), lv (nm "cap")], cw 2]) =
      some (.val (.word (BitVec.ofNat 64 (lstE L.ty) * lC s.memory L * BitVec.ofNat 64 2))) :=
    ev_mul2 (ev_mul2 (lp_ev_lv hl_esz) (lp_ev_lv hl_cap)) (ev_cw s2 2)
  set wa := BitVec.ofNat 64 (lstE L.ty) * lC s.memory L * BitVec.ofNat 64 2
  have hevs : evs s2 [.panop .mul [.panop .mul [lv (nm "esz"), lv (nm "cap")], cw 2]] =
      some [.val (.word wa)] := evs_cons hwa_ev evs_nil
  rw [show s2.evalListHOLFinite [.panop .mul [.panop .mul [lv (nm "esz"), lv (nm "cap")], cw 2]] =
      some [.val (.word wa)] from hevs, hs2.1]
  dsimp only
  split
  · intro hg; exact absurd rfl hg.2
  · rename_i bdy cl rs' hlk
    split
    · intro hg; exact absurd rfl hg.1
    · rename_i hclk0
      set st0 := callEntryStateHOLFinite s2 cl
      have hst0_clk : st0.clock + 1 = s2.clock := by simp [st0, callEntryStateHOLFinite]; omega
      cases hres1 : evaluateHOLFiniteState st0 bdy with
      | mk r1 st1 =>
        dsimp only
        cases r1 with
        | none => intro hg; exact absurd rfl hg.2
        | some r1' =>
          cases r1' with
          | returned v1 =>
            dsimp only
            split
            · rename_i hsh1
              intro hg
              have hc1 := (hAlloc _ bdy cl rs' hlk st0 hs2 (by rw [hres1]; simp [Good])).1
              rw [hres1] at hc1; dsimp only at hc1
              have hst1_ctx : InCtx st1 guestCtx := by
                have := inCtx_eval (s := st0) hs2 bdy; rw [hres1] at this; exact this
              have hRet1 := Inv.funSpec_alloc guestCtx_code _ bdy cl rs' hlk st0 hs2 rfl (.returned v1) (by rw [hres1])
              rw [hres1] at hRet1
              obtain ⟨N1, P0', Q1, hvs1', hP0', hv1eq, hQ1, _, hm1, hN1le, hQ1eq, hQ1hi⟩ := hRet1 v1 rfl
              simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvs1'
              subst hvs1' hv1eq
              change s.globals.lookup Inv.hpN = _ at hP0'
              rw [hP0] at hP0'; cases hP0'
              have hAs := allocSpec_alloc guestCtx_code _ bdy cl rs' hlk st0 hs2 rfl (.returned (.val (.word P0))) (by rw [hres1])
              rw [hres1] at hAs
              have hpe : ptrsOf st0 = some p := (Frames.ptrsOf_congr rfl).trans hp
              obtain ⟨-, -, _, -, -, -, hretA⟩ := hAs (by simp [Good]) wa p rfl hpe hord
              obtain ⟨np, hnpEq, hnpal, -⟩ := hretA (.val (.word P0)) rfl
              simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hnpEq
              subst hnpEq
              have hhe : (BitVec.ofNat 64 heapEnd - P0).toNat = heapEnd - P0.toNat := by
                rw [BitVec.toNat_sub_of_le (by rw [BitVec.le_def, BitVec.toNat_ofNat]; simp [heapEnd] at *; omega)]
                simp [heapEnd]
              have hwa_le : wa.toNat ≤ heapEnd - P0.toNat := by rw [← hhe]; exact hN1le
              have hQ1_ge : P0.toNat + wa.toNat ≤ Q1.toNat := by
                have hsum : (P0 + (wa + BitVec.ofNat 64 7)).toNat = P0.toNat + wa.toNat + 7 := by
                  have : heapEnd < 2 ^ 32 := by decide
                  rw [BitVec.toNat_add, BitVec.toNat_add, BitVec.toNat_ofNat]
                  simp only [Nat.reducePow]
                  rw [Nat.mod_eq_of_lt (a := 7) (by decide), Nat.mod_eq_of_lt (by omega), Nat.mod_eq_of_lt (by omega)]
                  omega
                rw [hQ1eq, hsum]; omega
              have hpot_drop : Tight2.hpPot1 st1 + wa.toNat ≤ Tight2.hpPot1 s2 := by
                change Tight2.hpPot1 st1 + wa.toNat ≤ Tight2.hpPot1 s
                unfold Tight2.hpPot1; rw [hQ1, hP0]; dsimp only; omega
              set copySz := BitVec.ofNat 64 (lstE L.ty) * lN s.memory L
              have hE64 : lstE L.ty < 2 ^ 64 := by have := lstE_pos L.ty hLt; omega
              have hcapLe : lstE L.ty * (lC s.memory L).toNat ≤ heapSpanBytes := by omega
              have hmulLe : lstE L.ty * (lN s.memory L).toNat ≤ lstE L.ty * (lC s.memory L).toNat :=
                Nat.mul_le_mul_left _ hNleC
              have hcopyEq : copySz.toNat = lstE L.ty * (lN s.memory L).toNat := by
                rw [BitVec.toNat_mul, BitVec.toNat_ofNat, Nat.mod_eq_of_lt hE64,
                  Nat.mod_eq_of_lt (by unfold heapSpanBytes heapEnd heapBase at hcapLe; omega)]
              have hwaEq : wa.toNat = lstE L.ty * (lC s.memory L).toNat * 2 := by
                have h1 : (BitVec.ofNat 64 (lstE L.ty) * lC s.memory L).toNat = lstE L.ty * (lC s.memory L).toNat := by
                  rw [BitVec.toNat_mul, BitVec.toNat_ofNat, Nat.mod_eq_of_lt hE64,
                    Nat.mod_eq_of_lt (by unfold heapSpanBytes heapEnd heapBase at hcapLe; omega)]
                rw [BitVec.toNat_mul, h1, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (a := 2) (by decide),
                  Nat.mod_eq_of_lt (by unfold heapSpanBytes heapEnd heapBase at hcapLe; omega)]
              have hCopyLeWa : copySz.toNat ≤ wa.toNat := by omega
              have hCopyLe60 : copySz.toNat ≤ 2 ^ 60 := by
                unfold heapSpanBytes heapEnd heapBase at hcapLe; omega
              set u1 := setVarHOLFinite (nm "np") (.val (.word P0)) { st1 with locals := s2.locals } with hu1
              have hmem_st1 : st1.memory = s.memory := hm1
              have hStores : Tight2.Amort1 (fun _ : State σ => True)
                  (.seq (.store (.op .add [lv (nm "l"), cw 0]) (lv (nm "np")))
                    (.store (.op .add [lv (nm "l"), cw 16]) (.panop .mul [lv (nm "cap"), cw 2]))) 0 :=
                Tight2.amort1_of_cost_gwFree (cost_seq (cost_store _ _) (cost_store _ _)) (by decide_cbv)
              have hcont : Tight2.Amort1 (fun t => t = u1)
                  (.seq (callD (nm "memcpy") [lv (nm "np"), .load .one (.op .add [lv (nm "l"), cw 0]),
                    .panop .mul [lv (nm "esz"), lv (nm "n")]])
                    (.seq (.store (.op .add [lv (nm "l"), cw 0]) (lv (nm "np")))
                      (.store (.op .add [lv (nm "l"), cw 16]) (.panop .mul [lv (nm "cap"), cw 2]))))
                  ((1 + Copy.Bound.alignedCopy copySz.toNat) + 0) := by
                refine Tight2.amort1_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) hStores
                refine Tight2.amort1_callD (Pre := fun vs _ => ∃ D S N : BitVec 64,
                    vs = [.val (.word D), .val (.word S), .val (.word N)] ∧
                    D.toNat % 8 = 0 ∧ S.toNat % 8 = 0 ∧ N.toNat ≤ copySz.toNat) ?_ ?_
                · intro vs2 bdy2 cl2 rs2 hlk2
                  exact Tight2.amort1_of_costP_hpEq
                    (Copy.Bound.memcpy_aligned (M := copySz.toNat) hCopyLe60 guestCtx_code vs2 bdy2 cl2 rs2 hlk2)
                    (fun w _ _ _ => Tight2.memcpy_hp_eq vs2 bdy2 cl2 rs2 hlk2 w)
                · rintro t _ rfl vsm hvsm _
                  obtain ⟨m1, rm1, rfl, hm1e, hrm1⟩ := evs_cons_inv hvsm
                  obtain ⟨m2, rm2, rfl, hm2e, hrm2⟩ := evs_cons_inv hrm1
                  obtain ⟨m3, rm3, rfl, hm3e, hrm3⟩ := evs_cons_inv hrm2
                  rw [evs_nil] at hrm3; cases hrm3
                  rw [ev_lv, lk_set_self] at hm1e; cases hm1e
                  have hu_l : u1.locals.lookup (nm "l") = some (.val (.word L.base)) := by
                    rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hl_lk
                  have hm2' : m2 = .val (.word (lP s.memory L)) := by
                    have h := lp_ev_ld (ev_add2 (lp_ev_lv hu_l) (ev_cw _ 0)) hm2e
                    simpa [lP, Obj.cell, hmem_st1, u1, setVarHOLFinite] using h
                  subst hm2'
                  have hu_esz : u1.locals.lookup (nm "esz") = some (.val (.word (BitVec.ofNat 64 (lstE L.ty)))) := by
                    rw [lk_set_ne _ _ (by decide)]; exact hl_esz
                  have hu_n : u1.locals.lookup (nm "n") = some (.val (.word (lN s.memory L))) := by
                    rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
                  have hm3' := ev_mul2 (lp_ev_lv hu_esz) (lp_ev_lv hu_n)
                  rw [hm3'] at hm3e; cases hm3e
                  exact ⟨P0, lP s.memory L, copySz, rfl, hnpal, by rw [← hxb]; exact hxal, le_rfl⟩
              have hc2 := hcont u1 hst1_ctx rfl hg
              have hal_le : Copy.Bound.alignedCopy copySz.toNat ≤ copySz.toNat + 14 := by
                unfold Copy.Bound.alignedCopy; omega
              have hpot_u1 : Tight2.hpPot1 u1 = Tight2.hpPot1 st1 := rfl
              have hclk_u1 : u1.clock = st1.clock := rfl
              rw [hpot_u1, hclk_u1] at hc2
              change s2.clock + Tight2.hpPot1 (evaluateHOLFiniteState u1
                  (.seq (callD (nm "memcpy") [lv (nm "np"), .load .one (.op .add [lv (nm "l"), cw 0]),
                    .panop .mul [lv (nm "esz"), lv (nm "n")]])
                    (.seq (.store (.op .add [lv (nm "l"), cw 0]) (lv (nm "np")))
                      (.store (.op .add [lv (nm "l"), cw 16]) (.panop .mul [lv (nm "cap"), cw 2]))))).2 ≤
                (evaluateHOLFiniteState u1
                  (.seq (callD (nm "memcpy") [lv (nm "np"), .load .one (.op .add [lv (nm "l"), cw 0]),
                    .panop .mul [lv (nm "esz"), lv (nm "n")]])
                    (.seq (.store (.op .add [lv (nm "l"), cw 0]) (lv (nm "np")))
                      (.store (.op .add [lv (nm "l"), cw 16]) (.panop .mul [lv (nm "cap"), cw 2]))))).2.clock +
                Tight2.hpPot1 s2 + 18
              omega
            · intro hg; exact absurd rfl hg.2
          | «break» | «continue» | error => intro hg; exact absurd rfl hg.2
          | timeOut => intro hg; exact absurd rfl hg.1
          | exception _ _ | finalFfi _ =>
            intro hg
            have hc1 := (hAlloc _ bdy cl rs' hlk st0 hs2 (by rw [hres1]; exact hg)).1
            have hhp1 := Tight2.alloc_abn_hp (s := st0) hlk hs2 rfl hP0 (by rw [hres1]; exact hg)
              (by rw [hres1]; intro v hv; cases hv)
            rw [hres1] at hc1 hhp1
            have hpot_eq : Tight2.hpPot1 st1 = Tight2.hpPot1 s2 := Tight2.hpPot1_congr hhp1
            dsimp only [emptyLocalsHOLFinite, Tight2.hpPot1, bLpAmort] at hc1 hpot_eq ⊢
            omega

private def LaPreG (H : Hooks σ) (vs : List (ValueHOL 64)) (s : State σ) : Prop :=
  ∃ (Γ : Gam), G guestC H Γ s ∧ LaPre vs s Γ

private theorem log_append_amort1 {H : Hooks σ} (hH : HooksLawful guestC H) (hLH : LstHooks H) :
    Tight2.CalleeAmort1 σ (nm "log_append") (LaPreG H) bLaAmort := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, rfl, -, -, hA, hB⟩ := lookupCode_two code_log_append (by decide) hl
  intro s hs ⟨hloc, Γ, hG, E, L, hLΓ, hhead, hLb, hLt, hLE⟩ hg
  simp only [List.head?, Option.some.injEq] at hhead
  subst hhead
  unfold laBody bLaAmort
  refine Tight2.amort1_decCall (P := fun t => t = s) (lst_push_amort1 hLH) ?_ (funSpec_true _)
    (fun _ _ _ _ _ _ _ _ _ _ _ => Tight2.amort1_of_cost_gwFree (cost_seq (cost_store _ _) (cost_return _)) (by decide_cbv))
    s hs rfl hg
  rintro t _ rfl vs' hvs' cal'
  obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs'
  obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
  rw [evs_nil] at hr2; cases hr2
  have he_lk : t.locals.lookup (nm "e") = some (.val (.word E)) := by rw [hloc]; exact hA
  have ha1' := lp_ev_ld (ev_add2 (lp_ev_lv he_lk) (ev_cw t 88)) ha1
  subst ha1'
  rw [ev_cw] at ha2; cases ha2
  exact ⟨Γ, L, Struct.G_congr (s := t) (t := callEntryStateHOLFinite t cal') hH rfl rfl rfl rfl hG,
    hLΓ, by rw [hLt]; decide, by rw [← hLb, hLE]⟩

private def icsMu (N : BitVec 64) (u : State σ) : Nat :=
  match u.locals.lookup (nm "i") with
  | some (.val (.word I)) => N.toNat - I.toNat
  | _ => 0

private theorem icsLoopBody_amort1 (hF : FoldOK σ guestCtx guestC H) (hLH : LstHooks H)
    (hc : ICtx H Γ0 s0 p0 e0 c0) :
    Tight2.Amort1 (IL H Γ0 s0 p0 e0 c0)
      (.seq (callD (nm "log_append") [gev, .load .one (.op .add [lv (nm "p"), .panop .mul [lv (nm "i"), cw 8]])])
        (.assign .local (nm "i") (.op .add [lv (nm "i"), cw 1]))) icsBodyBAmort := by
  have hH := hF.hH
  unfold icsBodyBAmort
  refine Tight2.amort1_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Tight2.amort1_of_cost_gwFree (cost_assign _ _ _) (by decide_cbv))
  refine Tight2.amort1_callD (log_append_amort1 hH hLH) ?_
  rintro s _ ⟨hIT, -⟩ vs hvs cal
  obtain ⟨x9, hlc, ⟨Γ, hTk, hLs⟩, h8, h9, h24, hc24, h11, h17, hc17⟩ := hIT
  obtain ⟨⟨L0, hL0Γ, hL0b, hL0t, hL0E⟩, -, -⟩ := hc.hX
  obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs
  obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
  rw [evs_nil] at hr2; cases hr2
  have hg := gev_trk hTk hc.hev
  rw [ev_gev hg] at ha1; cases ha1
  obtain ⟨L1, hL1, hL1b, hL1t, -⟩ := Struct.trk_ext hTk L0 hL0Γ
  exact ⟨Γ, Struct.G_congr (s := s) hH rfl rfl rfl rfl (Struct.trk_G hTk),
    e0.base, L1, hL1, rfl, by rw [hL1b, hL0b]; exact h11.symm,
    by rw [hL1t]; exact hL0t, by rw [hL1t]; exact hL0E⟩

private theorem icsLoop_costP_G (hF : FoldOK σ guestCtx guestC H) (hM : HooksMono guestC H)
    (hLH : LstHooks H) (hc : ICtx H Γ0 s0 p0 e0 c0) :
    Inv.CostP σ guestCtx (IL H Γ0 s0 p0 e0 c0) icsLoop icsLoopBG := by
  have hH := hF.hH
  have hNlt := cN0_lt hc
  have hNle : (cN0 s0.memory c0.base).toNat ≤ icsLoopMaxN := by
    obtain ⟨-, ⟨x, hx, -, -, hxs⟩, -⟩ := hc.hC
    have hsz : x.size ≤ heapSpanBytes := lst_obj_size_le hc.hord0 hc.hL0 hx
    unfold icsLoopMaxN cN0; unfold heapSpanBytes at hsz; omega
  have hMaxLt : icsLoopMaxN < 2 ^ 63 := by decide
  have hBodyPres : Hoare σ guestCtx
      (fun u => IL H Γ0 s0 p0 e0 c0 u ∧ CondTrue u (.cmp .less (lv (nm "i")) (lv (nm "n"))))
      (.seq (callD (nm "log_append") [gev, .load .one (.op .add [lv (nm "p"), .panop .mul [lv (nm "i"), cw 8]])])
        (.assign .local (nm "i") (.op .add [lv (nm "i"), cw 1])))
      (fun r t => r = none ∧ IL H Γ0 s0 p0 e0 c0 t) := by
    let Rl : Option (PanSemResultExact 64) → State σ → Prop := fun r t => r = none ∧
      IT H Γ0 s0 p0 e0 c0 t ∧ ∃ i : Nat, i < (cN0 s0.memory c0.base).toNat ∧
        t.locals.lookup (nm "i") = some (.val (.word (BitVec.ofNat 64 i))) ∧
        t.locals.lookup (nm "n") = some (.val (.word (cN0 s0.memory c0.base))) ∧
        t.locals.lookup (nm "p") = some (.val (.word (cP0 s0.memory c0.base)))
    refine hoare_seq (R := Rl) ?_ (fun _ _ _ hr _ h => absurd h.1 hr) ?_
    · intro t ht ⟨⟨hIT, i, hi, hli, hln, hlp⟩, hcond⟩ htr
      have hiN : i < (cN0 s0.memory c0.base).toNat := loop_cond hNlt hi hli hln hcond
      have hld : ∀ Γ, Struct.Trk guestC H Γ0 s0 p0 (PWI Γ0 s0 p0 c0.base) Γ t → LsI Γ0 s0 c0 Γ t →
          ∀ p', ptrsOf t = some p' → ∀ w,
            ev t (.load .one (.op .add [lv (nm "p"), .panop .mul [lv (nm "i"), cw 8]])) = some w →
            ∃ lg, w = .val (.word lg) ∧ LogRecF Γ p'.hp t.memory lg := by
        intro Γ hT hLs p' hp' w hw
        have e := ev_ldElem hlp hli w hw
        refine ⟨_, e, ?_⟩
        have := (hLs p' hp').2.2 i hiN
        rwa [ofNat_mul8]
      have hstep := la_step hF hM hLH hc hIT
        (ld := .load .one (.op .add [lv (nm "p"), .panop .mul [lv (nm "i"), cw 8]])) hld
      exact (hoare_conseq (Q' := Rl) hstep (fun s _ hs => hs) (fun r t' _ _ h =>
        ⟨h.1, h.2.1, i, hiN, by rw [h.2.2]; exact hli, by rw [h.2.2]; exact hln,
          by rw [h.2.2]; exact hlp⟩)) t ht rfl htr
    · refine hoare_assignK fun u _ ⟨_, hIT, i, hi, hli, hln, hlp⟩ v hv _ => ?_
      obtain ⟨x, y, hx, hy, rfl⟩ := Mpt.Leaves.ev_add2_inv' hv
      rw [lp_ev_lv hli] at hx
      rw [ev_cw] at hy
      cases hx; cases hy
      refine ⟨rfl, it_locals hH hIT (lk_set_ne _ _ (by decide)) rfl rfl rfl rfl, i + 1, by omega, ?_,
        (lk_set_ne _ _ (by decide)).trans hln, (lk_set_ne _ _ (by decide)).trans hlp⟩
      show (setVarHOLFinite (nm "i") _ u).locals.lookup _ = _
      rw [lk_set_self, ofNat_succ]
  have hStep : Steps σ (nm "i") (· + BitVec.ofNat 64 1)
      (.seq (callD (nm "log_append") [gev, .load .one (.op .add [lv (nm "p"), .panop .mul [lv (nm "i"), cw 8]])])
        (.assign .local (nm "i") (.op .add [lv (nm "i"), cw 1]))) :=
    stepsB_sound (nm "i") true _ (by decide_cbv)
  unfold icsLoop icsLoopBG
  refine Tight2.amort1_to_costP ?_ (fun u hu => by
    obtain ⟨⟨_, _, ⟨Γ, hTk, _⟩, _⟩, _⟩ := hu
    exact Tight2.hpPot1_of_G (Struct.trk_G hTk))
  refine Tight2.amort1_while (I := IL H Γ0 s0 p0 e0 c0) (icsMu (cN0 s0.memory c0.base)) icsLoopMaxN
    (fun u h => ⟨it_locals hH h.1 rfl rfl rfl rfl rfl, h.2⟩) (fun _ => rfl)
    ((icsLoopBody_amort1 hF hLH hc).pre fun _ _ h => h.1) ?_ ?_ ?_
  · intro u hu ⟨hIL, hcond⟩ _ hexit
    exact (hBodyPres u hu ⟨hIL, hcond⟩ (by rcases hexit with h | h <;> simp [Tracked, h])).2
  · intro u _ ⟨_, i, hi, hli, _⟩ _
    simp only [icsMu, hli]
    have : (BitVec.ofNat 64 i).toNat = i := by
      rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by have := (cN0 s0.memory c0.base).isLt; omega)]
    rw [this]; omega
  · intro k u _ ⟨⟨_, i, hi, hli, hln, _⟩, hcond, hk⟩ _ hexit
    have hiN : i < (cN0 s0.memory c0.base).toNat := loop_cond hNlt hi hli hln hcond
    have hi1 := hStep u (BitVec.ofNat 64 i) hli (by rcases hexit with h | h <;> simp [h])
    simp only [icsMu, hli] at hk
    simp only [icsMu, hi1]
    have h1 : (BitVec.ofNat 64 i).toNat = i := by
      rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by have := (cN0 s0.memory c0.base).isLt; omega)]
    have h2 : (BitVec.ofNat 64 i + BitVec.ofNat 64 1).toNat = i + 1 := by
      rw [BitVec.toNat_add, h1, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega),
        Nat.mod_eq_of_lt (by have := (cN0 s0.memory c0.base).isLt; omega)]
    rw [h1] at hk; rw [h2]; omega

theorem ics_tail_hch (hF : FoldOK σ guestCtx guestC H) (hM : HooksMono guestC H) (hLH : LstHooks H)
    (hT : HtabHooks H) (hc : ICtx H Γ0 s0 p0 e0 c0) :
    HCh (fun u => IT H Γ0 s0 p0 e0 c0 u ∧ EF s0 c0 u) icsTail (ICQ H Γ0 s0 p0 e0 c0)
      (icsLoopBG + (0 + ((1 + Dst.bUnFast + 0) + 0))) := by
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
  refine hch_pre (hch_seq ⟨ics_loop hF hM hLH hc, icsLoop_costP_G hF hM hLH hc⟩
    (R := fun r t => r = none ∧ IL H Γ0 s0 p0 e0 c0 t)
    (fun _ _ _ hr _ h => absurd h.1 hr) ?_) (fun u _ hu => ?_)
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
      (0 + (0 + (0 + (0 + (0 + (icsLoopBG + (0 + ((1 + Dst.bUnFast + 0) + 0)))))))) := by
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
      (1 + (0 + (0 + (0 + (0 + (0 + (icsLoopBG + (0 + ((1 + Dst.bUnFast + 0) + 0))))))))) := by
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
def bIos : Nat := 1 + (0 + (0 + (0 + (0 + (0 + (icsLoopBG +
  (0 + ((1 + Dst.bUnFast + 0) + 0))))))))

#eval ("icsLoopBG", icsLoopBG)
#eval ("bIos", bIos)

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
