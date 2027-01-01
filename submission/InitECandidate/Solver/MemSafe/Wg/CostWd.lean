import InitECandidate.Solver.Improvements.AcceptedExactWhileCost
import InitECandidate.Solver.Dst.Ce
import InitECandidate.Solver.Tight2.Band6Tight
import InitECandidate.Solver.MemSafe.Wg.Cost1

/-!
# Wg: the cost of `process_withdrawals` (`HypWdCost`)
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.MemSafe.Wg
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Frames InitECandidate.Solver.MemSafe.Entry
open InitECandidate.Solver.MemSafe.Eb

variable {σ : Type}

/-- The cost of one iteration of the withdrawal loop (`wdS6`) under `G` (`Dst.ce_cost`). -/
def bWdBody : Nat := 1 + 7 + ((1 + InitECandidate.Solver.Dst.bCE + 0) + (0 + 0))

/-- The cost of the withdrawal loop (`wdS5`, at most `5719505` iterations). -/
def bWdLoop : Nat := 5719505 * (bWdBody + 1)

/-- Syntactic check that a program always exits abnormally or returns (never returns `none`). -/
def endsRetB : ProgHOL 64 → Bool
  | .return _ => true
  | .seq _ b => endsRetB b
  | .dec _ _ _ k => endsRetB k
  | .decCall _ _ _ _ k => endsRetB k
  | _ => false

theorem endsRetB_hoare : ∀ (p : ProgHOL 64), endsRetB p = true →
    Hoare σ guestCtx (fun _ => True) p (fun r _ => r ≠ none)
  | .return _, _ => Band6.WgsAmort.ne_none_return
  | .seq _ b, h => Band6.WgsAmort.ne_none_seq (endsRetB_hoare b h)
  | .dec _ _ _ k, h => Spec.hoare_dec (fun _ _ _ _ _ _ => hoare_pre (endsRetB_hoare k h) (fun _ _ _ => trivial))
  | .decCall _ _ _ _ k, h => Band6.WgsAmort.ne_none_decCall (endsRetB_hoare k h)
  | .skip, h | .assign _ _ _, h | .store _ _, h | .storeByte _ _, h
  | .store32 _ _, h | .ite _ _ _, h | .while _ _, h | .break, h
  | .continue, h | .call _ _ _, h | .shMemLoad _ _ _ _, h
  | .shMemStore _ _ _, h | .raise _ _, h | .tick, h
  | .annot _ _, h | .extCall _ _ _ _ _, h => by
    simp [endsRetB] at h

theorem endsRetB_ne_none_good (p : ProgHOL 64) (h : endsRetB p = true) {s : State σ}
    (hs : InCtx s guestCtx) (_hg : Good (evaluateHOLFiniteState s p).1) :
    (evaluateHOLFiniteState s p).1 ≠ none := by
  cases hr : (evaluateHOLFiniteState s p).1 with
  | some _ => simp
  | none => exact absurd hr (endsRetB_hoare p h s hs trivial (by rw [hr]; trivial))

/-- The conditional bound of `incorporate_tx_into_block` via `Tight2.incorp_amhp_eq`. -/
def bInc : Nat :=
  InitECandidate.Solver.Tight2.hpPotMaxPure + InitECandidate.Solver.Tight2.bIncTight

theorem incCost : CondCost σ guestCtx guestC (HR σ) (nm "incorporate_tx_into_block") Bal.biSig Bal.UbPre bInc := by
  intro vs body callee rs hl
  have hcode : body = Bal.icBody := by
    rw [guestCtx_code] at hl
    obtain ⟨rfl, -, -⟩ := Struct.lookupCode_zero Bal.code_incorporate_tx_into_block hl
    rfl
  have hAm := InitECandidate.Solver.Tight2.incorp_amhp_symm (σ := σ) vs body callee rs hl
  have h1 := InitECandidate.Solver.Tight2.amhp_to_costP_tight hAm
    (fun s hP => by
      obtain ⟨_, ⟨Γ, p, hG, hp, _, _⟩, _⟩ := hP
      rw [InitECandidate.Solver.HpAm.hpOf_of hp]
      obtain ⟨q, hq, hord, -⟩ := id hG
      rw [hp] at hq; cases hq; exact hord.1)
  intro s hs ⟨hloc, hpre⟩ hg
  have hne : (evaluateHOLFiniteState s body).1 ≠ none := by
    subst hcode; exact endsRetB_ne_none_good _ (by decide) hs hg
  have hle : InitECandidate.Solver.Tight2.hpPotMaxPure +
      max InitECandidate.Solver.Tight2.bIncTight InitECandidate.Solver.Tight2.bIncTight ≤ bInc := by
    unfold bInc; exact Nat.add_le_add_left (Nat.max_le.mpr ⟨le_rfl, le_rfl⟩) _
  exact le_trans (h1 s hs ⟨hloc, hpre, hne⟩ hg) (Nat.add_le_add_left hle _)

section cwd
variable {E : EbE σ} {En : Env} {Z : List MlS}

/-- The cost of `incorporate_tx_into_block();` from a walk state with the block-state globals and `ts`. -/
theorem cp_inc {Sk : FS} {w : BitVec 64} (hbal : BalS Sk) :
    Inv.CostP σ guestCtx (PA E En (WdS1 Sk w)) (callD (nm "incorporate_tx_into_block") []) (1 + bInc + 0) := by
  refine Inv.costP_callD (incCost (σ := σ)) ?_
  intro s hs hpa vs hvs callee
  obtain ⟨⟨Γ, p, hr, hL⟩, hlk⟩ := hpa
  rw [evs_nil] at hvs
  obtain rfl : vs = [] := (Option.some.inj hvs).symm
  have hre := ebRun_loc hr callee (s.clock - 1)
  have hLe := holdsAll_loc hL callee (s.clock - 1)
  obtain ⟨⟨w1, h1⟩, ⟨w2, h2⟩, ⟨w3, h3⟩, ⟨w4, h4⟩, ⟨w5, h5⟩, ⟨w6, h6⟩⟩ := hbal
  have g1 := hLe _ (Or.inl h1)
  have g2 := hLe _ (Or.inl h2)
  have g3 := hLe _ (Or.inl h3)
  have g4 := hLe _ (Or.inl h4)
  have g5 := hLe _ (Or.inl h5)
  have g6 := hLe _ (Or.inl h6)
  have gt := hLe _ (Or.inr (rfl : Fct.gobj (nm "ts") w tTS = Fct.gobj (nm "ts") w tTS))
  exact ⟨Γ, p, ebRun_G hre, ebRun_ptrs hre, ⟨rfl, fun i pt v hpt => by simp [Bal.biSig] at hpt⟩, rfl,
    ⟨w1, g1.1, g1.2⟩, ⟨w, gt.1, gt.2⟩, ⟨w2, g2.1, g2.2⟩, ⟨w3, g3.1, g3.2⟩, ⟨w4, g4.1, g4.2⟩, ⟨w5, g5.1, g5.2⟩,
    ⟨w6, g6.1, g6.2⟩⟩

private theorem wd_body_cost {Sk : FS} {nwd wd iv : BitVec 64} (hlt : iv.toNat < nwd.toNat)
    (hin : Sk (Fct.inval wd (44 * nwd.toNat))) (hT : Tidy Z Sk)
    (hzt : ∀ g ∈ Z, ¬ (tabW.contains g = true))
    (hEnw : En (nm "wd") = some (.val (.word wd)))
    (hn1 : En (nm "w") = none) (hn2 : En (nm "amt") = none) (hn3 : En (nm "wei") = none) :
    Inv.CostP σ guestCtx (PA E (EnI En iv) Sk) wdS6 bWdBody := by
  have hEnw' : (EnI En iv) (nm "wd") = some (.val (.word wd)) := by
    simp (config := { decide := true }) [EnI, Env.set, hEnw]
  have hi : (EnI En iv) (nm "i") = some (.val (.word iv)) := by
    simp (config := { decide := true }) [EnI, Env.set]
  have hwe : ((EnI En iv).set (nm "w") (.val (.word (wd + iv * BitVec.ofNat 64 44)))) (nm "w") =
      some (.val (.word (wd + iv * BitVec.ofNat 64 44))) := env_set_self _ _ _
  unfold wdS6 bWdBody
  refine Inv.costP_dec fun s hs hpa vw hvw _ => ?_
  have hwv := evI_add (evI_lv_pa hpa hEnw') (evI_mul (evI_lv_pa hpa hi) (evI_cw s 44)) vw hvw
  subst hwv
  refine Inv.CostP.pre (P := PA E ((EnI En iv).set (nm "w") (.val (.word (wd + iv * BitVec.ofNat 64 44)))) Sk)
    ?_ (fun t _ ht => by subst ht; exact pa_set hpa _ _)
  unfold wdS7
  refine Inv.costP_dec fun s1 _ hpa1 vamt _ _ => ?_
  refine Inv.CostP.pre (P := PA E ((EnI En iv).set (nm "w") (.val (.word (wd + iv * BitVec.ofNat 64 44)))) Sk)
    ?_ (fun t _ ht => by
      subst ht
      refine pa_mono (pa_set hpa1 (nm "amt") vamt) ?_ (fun _ h => h)
      intro x v hx
      have hne : x ≠ nm "amt" := by
        intro h; subst h; simp (config := { decide := true }) [EnI, Env.set, hn2] at hx
      rw [env_set_ne _ _ hne]; exact hx)
  unfold wdS8
  refine Band.costP_decCall (Pre := fun _ _ => True)
    (Inv.calleeCostP_of_calleeCost (CompactCostReplay.accepted (f := nm "u256_mul") (B := 7) (by decide_cbv)))
    (fun _ _ _ _ _ _ => trivial) (FunSpec.and cr_u256_mul gwk_mul) ?_
  intro s2 _ hpa2 vs2 hvs2 callee2 v2 st2 ⟨hR2, hgl2⟩ _ hsh2
  obtain ⟨⟨Γ, p, hr, hL⟩, hlk⟩ := hpa2
  have hobl := callObl_plain (E := E) (En := (EnI En iv).set (nm "w") (.val (.word (wd + iv * BitVec.ofNat 64 44))))
    (S := Sk) (args := [lv (nm "amt"), .rstruct [cw 1000000000, cw 0, cw 0, cw 0]])
    (ps := [PT.any, PT.any]) (fun _ _ vs hvs _ _ _ _ => argsOK_any_eval (by simp) (by simp) hvs)
    hT (fun g _ h => h)
  obtain ⟨Γ', p', _, hrun', hL', _⟩ := call_step (s := s2) (callee := callee2) (v := v2)
    (Pre := fun vs _ Γ p => ArgsOK guestC Γ p [PT.any, PT.any] vs) (D := fun _ _ _ _ => False)
    (Q := fun vs _ Γ p v _ Γ' p' => RetOK Γ' p p' vs [] v ∧ (false = false → NewFresh Γ Γ' p p))
    hR2 (fun g hgW => hgl2 v2 rfl g hgW) hr hL
    (hobl.pre s2 ⟨⟨Γ, p, hr, hL⟩, hlk⟩ vs2 hvs2 callee2 Γ p hr hL)
    (hobl.dmiss s2 ⟨⟨Γ, p, hr, hL⟩, hlk⟩ vs2 hvs2 callee2 Γ p hr hL) hobl.gmiss hobl.gvmiss
  have hpa3 : PA E ((EnI En iv).set (nm "w") (.val (.word (wd + iv * BitVec.ofNat 64 44)))) Sk
      (setVarHOLFinite (nm "wei") v2 { st2 with locals := s2.locals }) := by
    refine ⟨⟨Γ', p', ebRun_set hrun' _ _, ?_⟩, ?_⟩
    · intro g hg
      have := (holdsAll_loc hL' s2.locals st2.clock) g hg
      cases g <;> first | exact this | simpa [Fct.holds, gword, rd] using this
    · intro x v' hx
      have hne : x ≠ nm "wei" := by
        intro heq; subst heq; simp (config := { decide := true }) [EnI, Env.set, hn3] at hx
      exact (lookup_update_ne s2.locals v2 hne.symm).trans (hlk x v' hx)
  refine Inv.CostP.pre (P := PA E ((EnI En iv).set (nm "w") (.val (.word (wd + iv * BitVec.ofNat 64 44)))) Sk)
    ?_ (fun t _ ht => by subst ht; exact hpa3)
  unfold wdS9 wdS10
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_seq (cost_assign _ _ _) (cost_assign _ _ _)))
  refine Inv.costP_callD (InitECandidate.Solver.Dst.ce_cost (σ := σ)) ?_
  intro s3 hs3 hpa4 vs3 hvs3 callee3
  obtain ⟨⟨Γ3, p3, hr3, hL3⟩, hlk3⟩ := hpa4
  obtain ⟨v1, vs1, rfl, h1, hr1⟩ := evs_cons_inv hvs3
  obtain ⟨v2', vs2', rfl, _, hr2⟩ := evs_cons_inv hr1
  rw [evs_nil] at hr2; cases hr2
  have e1 := evI_add (evI_lv_pa ⟨⟨Γ3, p3, hr3, hL3⟩, hlk3⟩ hwe) (evI_cw s3 16) v1 h1
  subst e1
  obtain ⟨x, hx, htx, hx1, hx2⟩ := hL3 _ hin
  have hre3 := ebRun_loc hr3 callee3 (s3.clock - 1)
  have hG3 := ebRun_G hre3
  have hp3 := ebRun_ptrs hre3
  obtain ⟨q, hq, hord, hLay, -⟩ := id hG3
  obtain rfl : q = p3 := Option.some.inj (hq.symm.trans hp3)
  have hhi := tval_hi hord hLay hx htx
  have hn : (wd + iv * BitVec.ofNat 64 44 + BitVec.ofNat 64 16).toNat = wd.toNat + 44 * iv.toNat + 16 :=
    wv16_toNat (by omega) hlt
  refine ⟨Γ3, q, hG3, hp3, ?_, reqOK_jrs csok_ce.gl hG3 (ebRun_jr hre3)⟩
  refine argsOK_buf20_any ?_
  rw [hn]
  exact Rec.bufOK_of_tval hord hLay hx htx (b := wd.toNat + 44 * iv.toNat + 16) (by omega) (by omega)

private theorem wd_loop_cost {Sk : FS} {nwd wd : BitVec 64}
    (hnw : nwd.toNat < 2 ^ 32) (hnwK : nwd.toNat ≤ 5719505)
    (hin : Sk (Fct.inval wd (44 * nwd.toNat))) (hT : Tidy Z Sk)
    (hzt : ∀ g ∈ Z, ¬ (tabW.contains g = true)) (hzj : nm "journal_n" ∉ Z)
    (hEnn : En (nm "nwd") = some (.val (.word nwd)))
    (hEnw : En (nm "wd") = some (.val (.word wd)))
    (hn1 : En (nm "w") = none) (hn2 : En (nm "amt") = none) (hn3 : En (nm "wei") = none) :
    Inv.CostP σ guestCtx (PA E (EnI En 0) Sk) wdS5 bWdLoop := by
  let I : State σ → Prop := fun s => ∃ iv : BitVec 64, iv.toNat ≤ nwd.toNat ∧ PA E (EnI En iv) Sk s
  let mu : State σ → Nat := fun s => 5719505 -
    match s.locals.lookup (nm "i") with
    | some (.val (.word w)) => w.toNat
    | _ => 0
  have hclk : ∀ s, I s → I (decClockHOLFinite s) := fun _ ⟨iv, hle, hpa⟩ => ⟨iv, hle, pa_decClock hpa⟩
  have e_nwd : ∀ iv, (EnI En iv) (nm "nwd") = some (.val (.word nwd)) := fun iv => by
    simp (config := { decide := true }) [EnI, Env.set, hEnn]
  have e_i : ∀ iv, (EnI En iv) (nm "i") = some (.val (.word iv)) := fun iv => by
    simp (config := { decide := true }) [EnI, Env.set]
  have hlt_of : ∀ s iv, iv.toNat ≤ nwd.toNat → PA E (EnI En iv) Sk s →
      CondTrue s (.cmp .less (lv (nm "i")) (lv (nm "nwd"))) → iv.toNat < nwd.toNat := by
    intro s iv hle hpa hc
    exact Ptx.cond_lt_true (hpa.2 _ _ (e_i iv)) (hpa.2 _ _ (e_nwd iv)) (by omega) (by omega) hc
  have hstep : Steps σ (nm "i") (· + 1) wdS6 := by
    have h := stepsB_sound (σ := σ) (nm "i") true wdS6 (by decide +kernel)
    simpa [stepFun] using h
  unfold wdS5 bWdLoop
  refine Inv.CostP.pre (AcceptedExactWhileCost.costP_while_exact (I := I) mu 5719505 hclk (fun _ => rfl) ?_ ?_ ?_ ?_ ?_) ?_
  · intro s hs ⟨⟨iv, hle, hpa⟩, hc⟩ hgood
    have hlt := hlt_of s iv hle hpa hc
    exact wd_body_cost hlt hin hT hzt hEnw hn1 hn2 hn3 s hs hpa hgood
  · intro s hs ⟨⟨iv, hle, hpa⟩, hc⟩ hgood _
    have hlt := hlt_of s iv hle hpa hc
    have hnext := (wd_body hlt hin hT hzt hzj hEnw hn1 hn2 hn3 s hs hpa hgood).2
    have hip1 : (iv + BitVec.ofNat 64 1).toNat = iv.toNat + 1 := by rw [BitVec.toNat_add]; simp; omega
    exact ⟨iv + BitVec.ofNat 64 1, by omega, hnext⟩
  · intro _ _ _ _
    exact Nat.sub_le _ _
  · intro s _ ⟨iv, hle, hpa⟩ hc
    have hlt := hlt_of s iv hle hpa hc
    have hi0 : s.locals.lookup (nm "i") = some (.val (.word iv)) := hpa.2 _ _ (e_i iv)
    simp only [mu, hi0]
    omega
  · intro k s _ ⟨⟨iv, hle, hpa⟩, hc, hmu⟩ _ htr
    have hlt := hlt_of s iv hle hpa hc
    have hi0 : s.locals.lookup (nm "i") = some (.val (.word iv)) := hpa.2 _ _ (e_i iv)
    have hi1 : (evaluateHOLFiniteState s wdS6).2.locals.lookup (nm "i") = some (.val (.word (iv + 1))) :=
      hstep s iv hi0 htr
    have hip1 : (iv + 1).toNat = iv.toNat + 1 := by rw [BitVec.toNat_add]; simp; omega
    have hmu' : 5719505 - iv.toNat = k := by simpa only [mu, hi0] using hmu
    show 5719505 - (match (evaluateHOLFiniteState s wdS6).2.locals.lookup (nm "i") with
      | some (.val (.word w)) => w.toNat
      | _ => 0) < k
    rw [hi1]; dsimp only; rw [hip1]; omega
  · intro s _ hpa
    exact ⟨0, by simp, hpa⟩

/-- The cost bound of the walk of `process_withdrawals`. -/
def bWd : Nat := (1 + cSft + 0) + (bWdLoop + ((1 + bInc + 0) + 0))

theorem cw_wd_walk (hSft : HypSft σ) (hK : HypKeepG σ) (hgs : Bal.HGS σ) {pl nwd wd bs ba bk bi bs2 sk : BitVec 64}
    (hE0 : ∀ o ∈ E.Γ0, KeepTy o.ty) (hnw : nwd.toNat < 2 ^ 32) (hnwK : nwd.toNat ≤ 5719505)
    (hEnpl : En (nm "pl") = some (.val (.word pl))) (hn1 : En (nm "nwd") = none) (hn2 : En (nm "wd") = none)
    (hn3 : En (nm "i") = none) (hn4 : En (nm "w") = none) (hn5 : En (nm "amt") = none) (hn6 : En (nm "wei") = none) :
    CW (PA E En (WdS E.Γ0 E.s0 pl nwd wd bs ba bk bi bs2 sk)) wdBody bWd (RetW E (fun _ => False)) := by
  have hLI := retW_locIns E (fun _ => False)
  unfold wdBody
  refine cw_seq (cw_hn (hn_sftW hSft hK hE0 wdS_safe wdS_tidy (by decide))
    (Inv.costP_call (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost cc_cSft) (fun _ _ _ _ _ _ => trivial)
      (by intro _ _ _ _ h; cases h))) ?_
  refine cw_exists fun w => ?_
  have hm56 : WdS1 (WdS E.Γ0 E.s0 pl nwd wd bs ba bk bi bs2 sk) w (Fct.pcv (pl + BitVec.ofNat 64 56) nwd) := by
    simp [WdS1, WdS]
  have hm48 : WdS1 (WdS E.Γ0 E.s0 pl nwd wd bs ba bk bi bs2 sk) w (Fct.pcv (pl + BitVec.ofNat 64 48) wd) := by
    simp [WdS1, WdS]
  have hmin : WdS1 (WdS E.Γ0 E.s0 pl nwd wd bs ba bk bi bs2 sk) w (Fct.inval wd (44 * nwd.toNat)) := by
    simp [WdS1, WdS]
  unfold wdS1
  refine cw_decT (locIns_resIns hLI _) (w := nwd) (fun s hs v hv =>
    evI_ld_pcv hs (evI_lvoff hs hEnpl 56) hm56 v hv) ?_
  unfold wdS2
  refine cw_decT (locIns_resIns hLI _) (w := wd) (fun s hs v hv =>
    evI_ld_pcv hs (evI_lvoff hs (by simp (config := { decide := true }) [Env.set, hEnpl]) 48) hm48 v hv) ?_
  unfold wdS3
  refine cw_decT (locIns_resIns hLI _) (w := BitVec.ofNat 64 0) (fun s hs v hv => evI_cw s 0 v hv) ?_
  unfold wdS4
  refine cw_seq (P := PA E (EnI ((En.set (nm "nwd") (.val (.word nwd))).set (nm "wd") (.val (.word wd))) (BitVec.ofNat 64 0))
      (WdS1 (WdS E.Γ0 E.s0 pl nwd wd bs ba bk bi bs2 sk) w))
    (R := PA E (EnI ((En.set (nm "nwd") (.val (.word nwd))).set (nm "wd") (.val (.word wd))) nwd)
      (WdS1 (WdS E.Γ0 E.s0 pl nwd wd bs ba bk bi bs2 sk) w))
    ⟨by
        exact wd_loop_cost (Z := nm "ts" :: zBal) hnw hnwK hmin wdS1_tidy (by decide) (by decide)
          (by simp (config := { decide := true }) [Env.set]) (by simp (config := { decide := true }) [Env.set])
          (by simp (config := { decide := true }) [Env.set, hn4]) (by simp (config := { decide := true }) [Env.set, hn5])
          (by simp (config := { decide := true }) [Env.set, hn6]),
      wd_loop (Z := nm "ts" :: zBal) hnw hmin wdS1_tidy (by decide) (by decide)
        (by simp (config := { decide := true }) [Env.set]) (by simp (config := { decide := true }) [Env.set])
        (by simp (config := { decide := true }) [Env.set, hn4]) (by simp (config := { decide := true }) [Env.set, hn5])
        (by simp (config := { decide := true }) [Env.set, hn6])⟩ ?_
  unfold wdS11
  refine cw_seq (P := PA E (EnI ((En.set (nm "nwd") (.val (.word nwd))).set (nm "wd") (.val (.word wd))) nwd)
      (WdS1 (WdS E.Γ0 E.s0 pl nwd wd bs ba bk bi bs2 sk) w))
    (R := PA E (EnI ((En.set (nm "nwd") (.val (.word nwd))).set (nm "wd") (.val (.word wd))) nwd)
      (WdS E.Γ0 E.s0 pl nwd wd bs ba bk bi bs2 sk))
    (cw_hn (hn_incorpW hgs wdS_tidy (by decide) wdS_bal) (cp_inc wdS_bal)) ?_
  exact cw_leaf (cost_return _) (hn_ret0W (fun f hf => Or.inl hf))

end cwd

theorem hypWdCost (hSft : HypSft σ) (hK : HypKeepG σ) (hgs : Bal.HGS σ) : HypWdCost σ bWd := by
  have hX := (Rec.foldOK_guestR (σ := σ)).hX
  intro vs body callee rs hl s hs hpre0 hgood
  obtain ⟨hloc, Γ, p, hG, hp, -, hJ, hE, p', hp', hC, hbal, pl, hvs, o, ho, hob, hot⟩ := hpre0
  obtain rfl : p = p' := (Option.some.inj (hp'.symm.trans hp)).symm
  rw [hX] at hl
  obtain ⟨rfl, -, hlen, hbind⟩ := lookupCode_gen code_wd hl
  have hb0 := hbind 0 (by simp) (by rw [hvs]; simp)
  subst hvs
  simp only [List.getElem_cons_zero] at hb0
  obtain ⟨hsz, hnw, x, hx, hxt, h1, h2⟩ := plFacts hG ho hot
  obtain ⟨bs, hbs1, hbs2⟩ := hbal.gbs
  obtain ⟨ba, hba1, hba2⟩ := hbal.gba
  obtain ⟨bk, hbk1, hbk2⟩ := hbal.gbk
  obtain ⟨bi, hbi1, hbi2⟩ := hbal.gbi
  obtain ⟨bs2, hbs21, hbs22⟩ := hbal.gbs2
  obtain ⟨sk, hsk1, hsk2⟩ := hbal.gsk
  let E : EbE σ := ⟨Γ, s, p⟩
  let En : Env := Env.set (fun _ => none) (nm "pl") (.val (.word pl))
  have hEnpl : En (nm "pl") = some (.val (.word pl)) := by simp [En, Env.set]
  have hnone : ∀ n : MlS, n ≠ nm "pl" → En n = none := fun n hn => by simp [En, Env.set, hn]
  have hE0 : ∀ o ∈ E.Γ0, KeepTy o.ty := fun o ho => keepTy_of_cpre hC ho
  rw [hob] at hnw h1 h2
  have hnwK : (rd s.memory (pl + BitVec.ofNat 64 56)).toNat ≤ 5719505 := by
    obtain ⟨q, -, hord, hL, -⟩ := hG
    have hlive := (hL.1 x hx).2.2.2.2
    have hsz : x.size ≤ 251658240 := by
      obtain ⟨h1', h2', h3', h4', h5', -⟩ := hord
      have e1 : heapBase = 2701131776 := rfl
      have e2 : heapEnd = 2952790016 := rfl
      have e3 : scratchEnd = 2965299200 := rfl
      revert hlive
      cases (guestC.ty x.ty).region <;> simp only [Region.Live] <;> intro hlive <;> omega
    unfold Obj.hi at h2
    unfold Obj.lo at h1
    omega
  have hpa : PA E En (WdS Γ s pl (rd s.memory (pl + BitVec.ofNat 64 56)) (rd s.memory (pl + BitVec.ofNat 64 48))
      bs ba bk bi bs2 sk) s := by
    refine ⟨⟨Γ, p, ebRun_refl hG hp hJ hE.1 hE.2, ?_⟩, ?_⟩
    · intro f hf
      rcases hf with hf | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl
      · exact frS_entry hp f hf
      · exact ⟨o, ho, hob, hot, hsz⟩
      · refine ⟨rfl, o, ho, by rw [hot]; decide, 7, by unfold Obj.HasSlot; omega, by rw [hot]; exact tPL_prot7, ?_⟩
        unfold Obj.cell; rw [hob]
      · refine ⟨rfl, o, ho, by rw [hot]; decide, 6, by unfold Obj.HasSlot; omega, by rw [hot]; exact tPL_prot6, ?_⟩
        unfold Obj.cell; rw [hob]
      · exact ⟨x, hx, hxt, h1, h2⟩
      · exact ⟨hbs1, hbs2⟩
      · exact ⟨hba1, hba2⟩
      · exact ⟨hbk1, hbk2⟩
      · exact ⟨hbi1, hbi2⟩
      · exact ⟨hbs21, hbs22⟩
      · exact ⟨hsk1, hsk2⟩
    · intro y w hy
      by_cases hyp : y = nm "pl"
      · subst hyp
        rw [hEnpl] at hy; cases hy
        rw [hloc]; exact hb0.1
      · rw [hnone y hyp] at hy; cases hy
  have hw := cw_wd_walk (E := E) (En := En) hSft hK hgs (wd := rd s.memory (pl + BitVec.ofNat 64 48)) (bs := bs) (ba := ba)
    (bk := bk) (bi := bi) (bs2 := bs2) (sk := sk) hE0 hnw hnwK hEnpl (hnone _ (by decide)) (hnone _ (by decide))
    (hnone _ (by decide)) (hnone _ (by decide)) (hnone _ (by decide)) (hnone _ (by decide))
  exact hw.1 s hs hpa hgood

end InitECandidate.Solver.MemSafe.Wg

#print axioms InitECandidate.Solver.MemSafe.Wg.hypWdCost
