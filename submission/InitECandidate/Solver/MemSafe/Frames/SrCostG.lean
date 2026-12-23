import InitECandidate.Solver.MemSafe.Frames.BundleXG
import InitECandidate.Solver.MemSafe.Frames.FinHyps
import InitECandidate.Solver.MemSafe.HtabEntries.JHooksG
import InitECandidate.Solver.MemSafe.HtabEntries.StateRestoreG
import InitECandidate.Solver.Htab.FastG
import InitECandidate.Solver.Tight2.HtabAmort

/-!
# Conditional cost of `state_restore` under `G ∧ JrNZ` (`SrCostG`)

Under `G` and `JrNZ`:
1. `journal` names a live `tJOURNAL` object `oj ∈ Γ` whose hook (`hJH.jr`) bounds
   `32 * journal_n ≤ 32 * journal_cap ≤ oj.size ≤ heapEnd - heapBase = 251,658,240`, so
   `journal_n ≤ 7,864,320` (`srMaxN`).
2. `HtabEntries.SrIG` / `sr_assignG` / `sr_restG` maintain `G` across every iteration and show that
   every popped journal record names a live typed hash table `x ∈ Γ` (`hkOf x.ty = .tab`), so
   `Htab.htab_set_cost_fast` (`31,459,014`) and `Htab.htab_del_cost_fast` (`505`) apply directly!

Since `Spec.restoreLoop_dec` already proves that every completed iteration strictly lowers
`gwv s jn`, `Inv.costP_while` gives:
  `srBG = (7,864,320 + 1) * (31,459,015 + 1) = 247,403,799,984,790` (`2.474 × 10^{14}`,
  **`5,734×` smaller** than `1.419 × 10^{18}`!).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.MemSafe.Frames
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Hooks InitECandidate.Solver.MemSafe.HtabEntries
open InitECandidate.Solver.Htab

variable {σ : Type}

/-- Every laid-out object in any region fits within `heapEnd - heapBase` (240 MiB). -/
theorem obj_size_le_heap {C : Cfg} {p : Ptrs} {Γ : Gam} (hord : p.Ordered) (hL : Layout C p Γ)
    {o : Obj} (ho : o ∈ Γ) : o.size ≤ heapEnd - heapBase := by
  have hlive := (hL.1 o ho).2.2.2.2
  rcases hord with ⟨h1, h2, h3, h4, h5, -⟩
  cases hreg : (C.ty o.ty).region <;> rw [hreg] at hlive <;>
    simp only [Region.Live, heapBase, heapEnd, scratchEnd] at hlive h1 h2 h3 h4 h5 ⊢ <;> omega

/-- Maximum journal entry count in a live `tJOURNAL` object: `251,658,240 / 32 = 7,864,320`. -/
abbrev srMaxN : Nat := (heapEnd - heapBase) / 32

/-- One `state_restore` loop iteration amortized cost (`Tight2.HtabAmort`: `1,735` ticks). -/
abbrev srBodyB : Nat := 0 + max (1 + Tight2.bSetAmort + 0) (1 + bDelFast + 0)

/-- Conditional cost of `state_restore` under `G ∧ JrNZ`: `13,904,119,496` (`17,794×` drop!). -/
abbrev srBG : Nat := (srMaxN + 1) * (srBodyB + 1) + (heapEnd - heapBase) + 0

/-- Under `G ∧ JrNZ` and `hJH : JHooks Hk`, `journal_n ≤ srMaxN`. -/
theorem journal_n_le_srMaxN {Hk : Hooks σ} (hJH : JHooks Hk) {Γ : Gam} {s : State σ}
    (hG : G guestC Hk Γ s) (hJ : JrNZ s) : gwv s jn ≤ srMaxN := by
  obtain ⟨oj, hoj, hojt, hgj⟩ := jr_obj hG hJ
  obtain ⟨p, -, hord, hL, -, -, -, hW⟩ := hG
  have hsz := obj_size_le_heap hord hL hoj
  obtain ⟨-, -, n, c, hn, -, hnc, hcs, -, -⟩ := hJH.jr Γ s oj (hW oj hoj) hojt hgj
  have hlu : s.globals.lookup jn = some (.val (.word n)) := gword_some hn
  rw [gwv_of hlu]
  unfold srMaxN heapEnd heapBase at hsz ⊢
  omega

/-- Amortized cost of one `state_restore` loop body under `SrIG Hk Γ0 s0 p0 sv ∧ CondTrue restoreCond`. -/
private theorem srBody_amort {Hk : Hooks σ} (hJH : JHooks Hk) {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs}
    {e0 : Obj} (he0 : e0 ∈ Γ0) (het : e0.ty = tJOURNAL) (hej : gword s0 gJ = some e0.base)
    (sv : BitVec 64) :
    Tight2.Amort1 (fun u => SrIG Hk Γ0 s0 p0 sv u ∧ CondTrue u restoreCond)
      restoreLoopBody srBodyB := by
  unfold restoreLoopBody srBodyB
  refine Tight2.amort1_seq (R := SrAG Hk Γ0 s0 p0 sv)
    (Tight2.amort1_of_cost_gwFree (cost_assign _ _ _) (by decide_cbv))
    (hoare_post (sr_assignG (X := guestCtx) hJH he0 het hej sv) (fun _ _ _ _ h _ => h.2)) ?_
  refine Tight2.amort1_dec fun u _ ⟨hsnap, Γ, oj, n, htrk, hoj, hojt, hgj, hjn, hent, hb⟩ vr hvr _ => ?_
  have hgj' : u.globals.lookup (nm "journal") = some (.val (.word oj.base)) := hgj
  have hjn' : u.globals.lookup (nm "journal_n") = some (.val (.word n)) := hjn
  rw [ev_add2 (ev_gv hgj') (ev_mul2 (ev_gv hjn') (ev_cw _ 32)), jc_rec hb] at hvr
  cases hvr
  obtain ⟨x, hxΓ, hxb, hxk, hxs, ⟨y, hyΓ, hyb, hyt, hys⟩, hv⟩ := hent
  have hG := trkJ_G htrk
  refine Tight2.amort1_dec fun u1 _ hu1 vt hvt _ => ?_
  subst u1
  have hr1 : (setVarHOLFinite (nm "r") (.val (.word (jc oj.base (4 * n.toNat)))) u).locals.lookup (nm "r") =
      some (.val (.word (jc oj.base (4 * n.toNat)))) := lk_set_self _ _ _
  have evt : vt = .val (.word (rd u.memory (jc oj.base (4 * n.toNat)))) :=
    ev_ld (u := setVarHOLFinite (nm "r") (.val (.word (jc oj.base (4 * n.toNat)))) u)
      (Spec.Inv.ev_lv_w hr1) hvt
  subst evt
  refine Tight2.amort1_dec fun u2 _ hu2 vk hvk _ => ?_
  subst u2
  have hr2 : (setVarHOLFinite (nm "t") (.val (.word (rd u.memory (jc oj.base (4 * n.toNat)))))
      (setVarHOLFinite (nm "r") (.val (.word (jc oj.base (4 * n.toNat)))) u)).locals.lookup (nm "r") =
      some (.val (.word (jc oj.base (4 * n.toNat)))) := by rw [lk_set_ne _ _ (by decide)]; exact hr1
  have evk : vk = .val (.word (rd u.memory (jc oj.base (4 * n.toNat + 1)))) :=
    ev_ld (u := setVarHOLFinite (nm "t") (.val (.word (rd u.memory (jc oj.base (4 * n.toNat)))))
        (setVarHOLFinite (nm "r") (.val (.word (jc oj.base (4 * n.toNat)))) u))
      (w := jc oj.base (4 * n.toNat + 1))
      (by rw [ev_add2 (Spec.Inv.ev_lv_w hr2) (ev_cw _ 8), jc_add1]) hvk
  subst evk
  set U3 := setVarHOLFinite (nm "key") (.val (.word (rd u.memory (jc oj.base (4 * n.toNat + 1)))))
    (setVarHOLFinite (nm "t") (.val (.word (rd u.memory (jc oj.base (4 * n.toNat)))))
      (setVarHOLFinite (nm "r") (.val (.word (jc oj.base (4 * n.toNat)))) u))
  have hr3 : U3.locals.lookup (nm "r") = some (.val (.word (jc oj.base (4 * n.toNat)))) := by
    simp (config := {decide := true}) only [U3, Spec.Inv.lk_set, if_true, if_false]
  have ht3 : U3.locals.lookup (nm "t") = some (.val (.word x.base)) := by
    simp (config := {decide := true}) only [U3, Spec.Inv.lk_set, if_true, if_false]; rw [hxb]
  have hk3 : U3.locals.lookup (nm "key") = some (.val (.word y.base)) := by
    simp (config := {decide := true}) only [U3, Spec.Inv.lk_set, if_true, if_false]; rw [hyb]
  refine Tight2.amort1_ite ?_ ?_
  · refine Tight2.amort1_callD (Tight2.htab_set_amort (σ := σ)) ?_
    rintro _ _ ⟨rfl, _⟩ vs' hvs' cal'
    obtain ⟨z1, r1, rfl, h1, hr1'⟩ := evs_cons_inv hvs'
    obtain ⟨z2, r2, rfl, h2, hr2'⟩ := evs_cons_inv hr1'
    obtain ⟨z3, r3, rfl, h3, hr3'⟩ := evs_cons_inv hr2'
    rw [evs_nil] at hr3'; cases hr3'
    rw [Spec.Inv.ev_lv_w ht3] at h1; cases h1
    rw [Spec.Inv.ev_lv_w hk3] at h2; cases h2
    have e3 := ev_ld (w := jc oj.base (4 * n.toNat + 3))
      (by rw [ev_add2 (Spec.Inv.ev_lv_w hr3) (ev_cw _ 24), jc_add3]) h3
    subst e3
    exact newLeafPre_of_G hJH.htab
      (Struct.G_congr (s := u) hJH.lawful rfl rfl rfl rfl hG) hxΓ rfl hxk
  · refine Tight2.amort1_callD (Tight2.htab_del_amort1 (σ := σ)) ?_
    rintro _ _ ⟨rfl, _⟩ vs' hvs' cal'
    obtain ⟨z1, r1, rfl, h1, hr1'⟩ := evs_cons_inv hvs'
    obtain ⟨z2, r2, rfl, h2, hr2'⟩ := evs_cons_inv hr1'
    rw [evs_nil] at hr2'; cases hr2'
    rw [Spec.Inv.ev_lv_w ht3] at h1; cases h1
    rw [Spec.Inv.ev_lv_w hk3] at h2; cases h2
    exact findPre_of_G hJH.htab
      (Struct.G_congr (s := u) hJH.lawful rfl rfl rfl rfl hG) hxΓ rfl hxk

/-- **Conditional cost of `state_restore` under `G ∧ JrNZ`** (`5,734×` below old `srBG`!). -/
theorem state_restore_condCostG {Hk : Hooks σ} (hJH : JHooks Hk) (hF : FoldOK σ guestCtx guestC Hk) :
    CondCost σ guestCtx guestC Hk (nm "state_restore") (sgA 1 [gJn]) (fun _ s _ => JrNZ s) srBG := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, rfl, hsA, hA⟩ := lookupCode_one code_state_restore hl
  obtain ⟨sv, rfl⟩ := val_of_shapeEq_one hsA
  intro s0 hs0 ⟨hloc, Γ0, p0, hG0, hp0, _, hJ0⟩ hg0
  obtain ⟨e0, he0, het, hej⟩ := jr_obj hG0 hJ0
  obtain ⟨p', hp', hord0, hL0, -⟩ := id hG0
  rw [hp0] at hp'; cases hp'
  have hsnap : s0.locals.lookup (nm "snap") = some (.val (.word sv)) := by rw [hloc]; exact hA
  let I : State σ → Prop := fun t => SrIG Hk Γ0 s0 p0 sv t ∧ gwv t jn ≤ srMaxN
  have hstep : Hoare σ guestCtx (fun t => SrIG Hk Γ0 s0 p0 sv t ∧ CondTrue t restoreCond)
      restoreLoopBody (fun r t => r = none ∧ SrIG Hk Γ0 s0 p0 sv t) :=
    hoare_seq (sr_assignG (X := guestCtx) hJH he0 het hej sv) (fun _ _ _ hr _ h => absurd h.1 hr)
      (hoare_pre (sr_restG hJH hF hord0 hL0 sv) (fun _ _ h => h.2))
  have hwhile : Inv.CostP σ guestCtx I (.while restoreCond restoreLoopBody)
      ((srMaxN + 1) * (srBodyB + 1) + (heapEnd - heapBase)) := by
    refine Tight2.amort1_to_costP
      (Tight2.amort1_while (I := I) (fun t => gwv t jn) srMaxN
        (fun _ ⟨⟨hs', Γ, htr⟩, hle⟩ => ⟨⟨hs', Γ, trkJ_congr hJH.lawful htr rfl rfl rfl rfl⟩, hle⟩)
        (fun _ => rfl)
        ((srBody_amort hJH he0 het hej sv).pre fun _ _ ⟨⟨hS, _⟩, hc⟩ => ⟨hS, hc⟩)
        ?_ (fun _ _ hI _ => hI.2) ?_)
      (fun _ h => Tight2.hpPot1_of_G (trkJ_G h.1.2.choose_spec))
    · intro t ht ⟨⟨hS, hle⟩, hc⟩ htr hexit
      have hlt := restoreLoop_dec guestCtx_code (gwv t jn) t ht ⟨trivial, hc, rfl⟩ htr hexit
      have hSr := hstep t ht ⟨hS, hc⟩ (by rcases hexit with h | h <;> simp [Tracked, h])
      exact ⟨hSr.2, by omega⟩
    · intro k
      exact hoare_pre (restoreLoop_dec guestCtx_code k) fun _ _ ⟨_, hc, hk⟩ => ⟨trivial, hc, hk⟩
  have hbody : Inv.CostP σ guestCtx I restoreBody srBG :=
    Inv.costP_seq (R := fun _ => True) hwhile (fun _ _ _ _ _ => trivial)
      (Inv.costP_of_cost (cost_return _))
  exact hbody s0 hs0 ⟨⟨hsnap, Γ0, trkJ_refl hG0 hp0⟩, journal_n_le_srMaxN hJH hG0 hJ0⟩ hg0

/-- **`frame_epilogue`'s conditional cost under `PreInvJ`** from `state_restore`'s conditional cost. -/
theorem epi_condCostG {H : Hooks σ} {M Bsr : Nat} (hX : guestCtx.code.lookup = guestCode)
    (hFr : FrameCfg guestC H tEV tCK)
    (srCost : CondCost σ guestCtx guestC H (nm "state_restore") (sgA 1 [gJn]) (fun _ s _ => JrNZ s) Bsr) :
    CondCost σ guestCtx guestC H (nm "frame_epilogue") (sg0 []) (PreInvJ guestC tEV tCK M)
      (max (1 + Bsr + 0) 0 + 0) := by
  intro vs body callee rs hl
  rw [hX] at hl
  obtain ⟨rfl, -, -⟩ := lookupCode_zero code_epi hl
  unfold epiBody
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_return _))
  refine Inv.costP_ite ?_ (Inv.costP_of_cost cost_skip)
  refine Inv.costP_callD srCost fun s _ ⟨⟨_, Γ, p, hG, hp, _, _, hJ⟩, _⟩ vs' hvs' callee' => ?_
  obtain ⟨v0, r1, rfl, -, hr1⟩ := evs_cons_inv hvs'
  rw [evs_nil] at hr1; cases hr1
  exact ⟨Γ, p, (G_locFree hFr.hooks s _ _).mpr hG, (ptrsOf_congr rfl).trans hp,
    argsOK_any (sgA_any 1 [gJn]) (by simp [sgA]), jrNZ_congr rfl hJ⟩

/-- **`frame_epilogue`'s conditional cost under `PreInvX`** from `state_restore`'s conditional cost. -/
theorem epi_condCostXG {H : Hooks σ} {M Bsr : Nat} (hX : guestCtx.code.lookup = guestCode)
    (hFr : FrameCfg guestC H tEV tCK)
    (srCost : CondCost σ guestCtx guestC H (nm "state_restore") (sgA 1 [gJn]) (fun _ s _ => JrNZ s) Bsr) :
    CondCost σ guestCtx guestC H (nm "frame_epilogue") (sg0 []) (PreInvX guestC tEV tCK GP GR M)
      (max (1 + Bsr + 0) 0 + 0) := by
  intro vs body callee rs hl
  refine (epi_condCostG hX hFr srCost vs body callee rs hl).pre fun s _ ⟨hloc, Γ, p, hG, hp, ha, ⟨⟨fs, hch, _⟩, hΦ⟩, hJ⟩ =>
    ⟨hloc, Γ, p, hG, hp, ha, ⟨⟨fs, hch⟩, hΦ⟩, hJ⟩

/-- **The journal bundle** using `state_restore`'s conditional cost under `G ∧ JrNZ`. -/
theorem bundle_ofAG {H : Hooks σ} {M Bop Bfin Bsr : Nat}
    (hFr : FrameCfg guestC H tEV tCK) (hsrC : CSumm σ guestCtx guestC H (nm "state_restore") srSig srCaps)
    (opSum : JSpec σ guestCtx guestC H (nm "op_dispatch")
      (fun vs s Γ => vs.length = 1 ∧ PreOpJ guestC tEV tCK M vs s Γ) (QStepJ guestC tEV tCK))
    (opCost : CondCost σ guestCtx guestC H (nm "op_dispatch") (sg1 []) (PreOpJ guestC tEV tCK M) Bop)
    (finSum : JSpec σ guestCtx guestC H (nm "finish_child")
      (fun vs s Γ => vs = [] ∧ PreFinJ guestC tEV tCK M vs s Γ) (QStepJ guestC tEV tCK))
    (finCost : CondCost σ guestCtx guestC H (nm "finish_child") (sg0 []) (PreFinJ guestC tEV tCK M) Bfin)
    (srFp : KeepsFp σ guestCtx (nm "state_restore"))
    (srCost : CondCost σ guestCtx guestC H (nm "state_restore") (sgA 1 [gJn]) (fun _ s _ => JrNZ s) Bsr) :
    BundleJ σ guestCtx guestC H tEV tCK M Bop 2 (max (1 + Bsr + 0) 0 + 0) Bfin :=
  ⟨guestCtx_code, hFr.hooks, opSum, opCost, exc_jSpecJ guestCtx_code hFr M, exc_cost guestCtx_code,
    epi_jSpecA guestCtx_code hFr hsrC srFp M, epi_condCostG guestCtx_code hFr srCost,
    finSum, finCost⟩

/-- **The extended guest bundle** using `state_restore`'s conditional cost under `G ∧ JrNZ`. -/
theorem bundle_ofXG {H : Hooks σ} {M Bop Bfin Bsr : Nat}
    (hFr : FrameCfg guestC H tEV tCK) (hsrC : CSumm σ guestCtx guestC H (nm "state_restore") srSig srCaps)
    (opSum : JSpec σ guestCtx guestC H (nm "op_dispatch")
      (fun vs s Γ => vs.length = 1 ∧ PreOpX guestC tEV tCK GP GR M vs s Γ)
      (QStepX guestC tEV tCK GP GR))
    (opCost : CondCost σ guestCtx guestC H (nm "op_dispatch") (sg1 []) (PreOpX guestC tEV tCK GP GR M) Bop)
    (finSum : JSpec σ guestCtx guestC H (nm "finish_child")
      (fun vs s Γ => vs = [] ∧ PreFinX guestC tEV tCK GP GR M vs s Γ) (QStepX guestC tEV tCK GP GR))
    (finCost : CondCost σ guestCtx guestC H (nm "finish_child") (sg0 [])
      (PreFinX guestC tEV tCK GP GR M) Bfin)
    (srFp : KeepsFp σ guestCtx (nm "state_restore"))
    (srCost : CondCost σ guestCtx guestC H (nm "state_restore") (sgA 1 [gJn]) (fun _ s _ => JrNZ s) Bsr) :
    BundleX σ guestCtx guestC H tEV tCK M GP GR Bop 2 (max (1 + Bsr + 0) 0 + 0) Bfin :=
  ⟨guestCtx_code, hFr.hooks, opSum, opCost, exc_jSpecX guestCtx_code hFr M, exc_cost guestCtx_code,
    epi_jSpecX guestCtx_code hFr hsrC srFp M, epi_condCostXG guestCtx_code hFr srCost,
    finSum, finCost⟩

#eval ("srMaxN", srMaxN)
#eval ("srBG", srBG)

end InitECandidate.Solver.MemSafe.Frames

#print axioms InitECandidate.Solver.MemSafe.Frames.state_restore_condCostG
#print axioms InitECandidate.Solver.MemSafe.Frames.bundle_ofAG
#print axioms InitECandidate.Solver.MemSafe.Frames.bundle_ofXG
