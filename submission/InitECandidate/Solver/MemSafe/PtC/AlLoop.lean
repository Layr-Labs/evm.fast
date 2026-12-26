import InitECandidate.Solver.Bnm.HitDiv
import InitECandidate.Solver.SortAddr.Hit
import InitECandidate.Solver.Improvements.AcceptedExactWhileCost
import InitECandidate.Solver.MemSafe.PtC.K2
import InitECandidate.Solver.MemSafe.Ptx.PtL15
import InitECandidate.Solver.KeyL.Ins

/-!
# `process_transaction`: the access-list key copy loop is bounded by the memory domain

The inner body is priced with short `memcpy` lengths (`KeyL.costK`, `Copy.memcpy_small`).

`while i < nal { var acc2 = …; var ns = …; var j = 0; while j < ns { memcpy(al_keys + 52 k, …, 20);
memcpy(…, 32); k = k + 1; j = j + 1 } … }`: a completed inner iteration's first `memcpy` (length `20`)
returned, so it wrote `al_keys + 52 k` (`SortAddr.memcpy_spec`), a mapped address moving by 52
(`Bnm.cost_while_hit`). The outer loop keeps the counter rule (`cost_while_inc_less`).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.MemSafe.PtC
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe.Ptx

variable {σ : Type}

theorem al_hits : InitECandidate.Solver.Bnm.HitsAt (σ := σ) (nm "al_keys") (nm "k") 52 ptS213 := by
  intro t ht hc
  unfold ptS213 at hc
  have h1 := seq_completes (noCont_call (fun _ _ _ _ h => by cases h)) hc
  have H : Hoare σ guestCtx (fun s => s = t) ptS215
      (fun r _ => r = none → ∃ R I : BitVec 64, t.locals.lookup (nm "al_keys") = some (.val (.word R)) ∧
        t.locals.lookup (nm "k") = some (.val (.word I)) ∧
        Hit guestCtx.memaddrs (R + I * BitVec.ofNat 64 52)) := by
    unfold ptS215 callD
    refine hoare_callD (InitECandidate.Solver.SortAddr.memcpy_spec guestCtx_code) ?_
    intro s _ hst vs hvs callee v st hR _
    subst hst
    intro _
    obtain ⟨a, r1, rfl, ha, h2⟩ := evs_cons_inv hvs
    obtain ⟨b, r2, rfl, -, h3⟩ := evs_cons_inv h2
    obtain ⟨c, r3, rfl, hc', h4⟩ := evs_cons_inv h3
    rw [evs_nil] at h4
    cases h4
    rw [ev_cw] at hc'
    cases hc'
    obtain ⟨x, y, -, -, rfl⟩ := InitECandidate.Solver.Spec.Inv.ev_add2_inv ha
    obtain ⟨R, I, hR', hI', hW⟩ := InitECandidate.Solver.Bnm.stride_inv ha
    refine ⟨R, I, hR', hI', ?_⟩
    rw [← hW]
    exact hR v rfl (x + y) (BitVec.ofNat 64 20) rfl rfl (by decide)
  have h1' : (evaluateHOLFiniteState t ptS215).1 = none := h1
  exact H t ht rfl (by rw [h1']; trivial) h1'

/-- The inner body (`memcpy(al_keys + 52 k, …, 20); memcpy(…, 32); k = k + 1; j = j + 1`) with the short-copy
price of `Copy.memcpy_small` for the two literal lengths (`KeyL.costK`; was `274877907018`). -/
theorem c213 : Cost σ guestCtx ptS213 32778 :=
  Inv.cost_of_costP_true (Inv.CostP.pre
    (KeyL.costK_sound KeyL.tU0 (KeyL.tCof KeyL.tcl0) Walk.HChunk.hd22_sound.1 (KeyL.tCof_sound KeyL.tcl0_ok)
      ptS213 [] 32778 (by decide_cbv))
    (fun _ _ _ f hf => by simp at hf))

theorem c212 : Cost σ guestCtx ptS212 (((2 ^ 35 + 8) / 52 + 2) * (32778 + 1)) :=
  InitECandidate.Solver.Bnm.cost_while_hit_div (base := nm "al_keys") (i := nm "k") (k := 52)
    (by decide) (by decide) c213 al_hits (by decide_cbv) (by decide_cbv)

theorem c208 : Cost σ guestCtx ptS208 alBodyPrice :=
  cost_dec (cost_dec (cost_dec (cost_seq c212 (cost_assign _ _ _))))

theorem nalOK_le_cap {E : PtE σ} (hP : PtPre E) {nv : BitVec 64} (h : NalOK E nv) :
    nv.toNat ≤ 10485760 := by
  rcases h with rfl | rfl
  · simp
  · obtain ⟨o, ho, hb, ht, hw⟩ := txw_entry hP
    have hsub := hw.2.2.2.1
    have e27 : Hooks.txF E.s0.memory o 27 = cnt0 E := by unfold Hooks.txF cnt0 Obj.cell; rw [hb]
    rw [e27] at hsub
    rcases hsub with h0 | ⟨x, hx, -, hxt, hsz, -⟩
    · omega
    · obtain ⟨p, -, hord, hL, -⟩ := hP.hG
      have hl := (hL.1 x hx).2.2.2.2
      have hreg : (Types.guestC.ty x.ty).region = .heap := by rw [hxt]; decide
      rw [hreg] at hl
      have := hord.2.1
      have hhe : heapEnd = 2952790016 := rfl
      unfold Region.Live heapBase at hl
      omega

private theorem nsS_mono (m : Mem) (base : BitVec 64) : ∀ {a b : Nat}, a ≤ b → nsS m base a ≤ nsS m base b := by
  intro a b hab
  induction b with
  | zero =>
    have ha : a = 0 := by omega
    subst ha; exact le_rfl
  | succ b ih =>
    by_cases h : a = b + 1
    · subst h; exact le_rfl
    · have := ih (by omega)
      rw [nsS_succ]; omega

private theorem nkv_le_cap {E : PtE σ} {En0 : Env} {S : FS} {ak nv nkv w rp rl : BitVec 64}
    {buf n : Nat} {CV : List (BitVec 64)}
    (K : L2C E En0 S ak nv nkv w rp rl buf n CV) {s : State σ} {En' : Env}
    (hpa : PA E En' S s) :
    nkv.toNat ≤ 5162220 := by
  obtain ⟨D, Γ, p, _, _, hHold⟩ := hpa.1
  have ⟨_, hbase, hend⟩ := hHold _ K.hpp
  unfold akN heapEnd at hend
  unfold heapBase at hbase
  omega

private theorem inner_loop_costP_exact (ns : BitVec 64) (hns : ns.toNat ≤ 5162220) :
    Inv.CostP σ guestCtx
      (fun s => s.locals.lookup (nm "ns") = some (.val (.word ns)) ∧
        s.locals.lookup (nm "j") = some (.val (.word 0)))
      ptS212 (ns.toNat * (32778 + 1)) := by
  let I : State σ → Prop := fun s =>
    s.locals.lookup (nm "ns") = some (.val (.word ns)) ∧
    ∃ j : BitVec 64, s.locals.lookup (nm "j") = some (.val (.word j)) ∧ j.toNat ≤ ns.toNat
  let μ : State σ → Nat := fun s =>
    match s.locals.lookup (nm "j") with
    | some (.val (.word j)) => ns.toNat - j.toNat
    | _ => 0
  have hkeep : Keeps σ (nm "ns") ptS213 := keepsB_sound (nm "ns") ptS213 (by decide_cbv)
  have hstep : Steps σ (nm "j") (· + 1) ptS213 := by
    have h := stepsB_sound (σ := σ) (nm "j") true ptS213 (by decide_cbv)
    simpa [stepFun] using h
  refine Inv.CostP.pre
    (AcceptedExactWhileCost.costP_while_exact (I := I) μ ns.toNat
      (fun _ h => h) (fun _ => rfl) (Inv.costP_of_cost c213) ?_ ?_ ?_ ?_)
    (fun s _ ⟨h1, h2⟩ => ⟨h1, 0, h2, Nat.zero_le _⟩)
  · intro s _ ⟨⟨hns', j, hj, hjle⟩, hc⟩ _ hexit
    have hlt := cond_lt_gen (evI_lv hj) (evI_lv hns') (by omega) (by omega) hc
    have hns1 := hkeep s (by rcases hexit with h | h <;> simp [LoopExit, h])
    have hj1 := hstep s j hj hexit
    refine ⟨hns1.trans hns', j + 1, hj1, ?_⟩
    rw [BitVec.toNat_add, show (1 : BitVec 64).toNat = 1 from rfl, Nat.mod_eq_of_lt (by omega)]; omega
  · intro s _ ⟨_, j, hj, _⟩ _
    simp only [μ, hj]; omega
  · intro s _ ⟨hns', j, hj, hjle⟩ hc
    have hlt := cond_lt_gen (evI_lv hj) (evI_lv hns') (by omega) (by omega) hc
    simp only [μ, hj]; omega
  · intro k s _ ⟨⟨hns', j, hj, hjle⟩, hc, hk⟩ _ hexit
    have hlt := cond_lt_gen (evI_lv hj) (evI_lv hns') (by omega) (by omega) hc
    have hj1 := hstep s j hj hexit
    simp only [μ, hj] at hk
    simp only [μ, hj1]
    rw [BitVec.toNat_add, show (1 : BitVec 64).toNat = 1 from rfl, Nat.mod_eq_of_lt (by omega)]; omega

private theorem outer_body_costP_exact {E : PtE σ} {En0 : Env} {S : FS} {ak nv nkv w rp rl : BitVec 64}
    {buf n : Nat} {CV : List (BitVec 64)} (hP : PtPreX E) (K : L2C E En0 S ak nv nkv w rp rl buf n CV)
    (hnkv_le : nkv.toNat ≤ 5162220)
    (iv kv : BitVec 64) (hlt : iv.toNat < nv.toNat) (hkv : kv.toNat = nsS E.s0.memory (lst0 E) iv.toNat) :
    Inv.CostP σ guestCtx (PA E (LE2 En0 iv kv) S) ptS208
      ((rd E.s0.memory (lst0 E + BitVec.ofNat 64 (24 * iv.toNat + 16))).toNat * (32778 + 1)) := by
  have hcnt : nv.toNat ≤ (cnt0 E).toNat := by rcases K.hnv with rfl | rfl <;> simp
  have hcntb := (tx_bounds0 hP.toPtPre).1
  have hivb : iv.toNat < 2 ^ 58 := by omega
  have hjc : iv.toNat < (cnt0 E).toNat := by omega
  set ns := rd E.s0.memory (lst0 E + BitVec.ofNat 64 (24 * iv.toNat + 16))
  have hns_le : ns.toNat ≤ 5162220 := by
    have h1 : nsS E.s0.memory (lst0 E) (iv.toNat + 1) ≤ nsS E.s0.memory (lst0 E) nv.toNat :=
      nsS_mono E.s0.memory (lst0 E) (by omega)
    rw [nsS_succ, ← K.hnkv] at h1
    have : ns.toNat = Hooks.accNs E.s0.memory (lst0 E) iv.toNat := rfl
    omega
  have e_tx : LE2 En0 iv kv (nm "tx") = some (.val (.word E.tx)) := by
    unfold LE2; simp (config := {decide := true}) [Env.set]; exact K.C0.tx
  have e_i : LE2 En0 iv kv (nm "i") = some (.val (.word iv)) := by
    unfold LE2; simp (config := {decide := true}) [Env.set]
  unfold ptS208
  refine Inv.costP_dec fun s _ hpa v1 hv1 _ => ?_
  have hv1' : v1 = .val (.word (lst0 E + iv * BitVec.ofNat 64 24)) := by
    obtain ⟨D, Γ, p, hr, hD, hL⟩ := hpa.1
    have h1 := evI_add (evI_ld (evI_add (evI_lv (hpa.2 _ _ e_tx)) (evI_cw s 208)))
      (evI_mul (evI_lv (hpa.2 _ _ e_i)) (evI_cw s 24)) v1 hv1
    rw [h1, rd_tx hP.toPtPre hr hD (by norm_num) (by norm_num)]; rfl
  subst hv1'
  unfold ptS209
  refine Inv.costP_dec fun s1 _ hs1 v2 hv2 _ => ?_
  subst hs1
  have hpa1 : PA E ((LE2 En0 iv kv).set (nm "acc2") (.val (.word (lst0 E + iv * BitVec.ofNat 64 24)))) S
      (setVarHOLFinite (nm "acc2") (.val (.word (lst0 E + iv * BitVec.ofNat 64 24))) s) :=
    pa_set hpa _ _
  have e_a2 : ((LE2 En0 iv kv).set (nm "acc2") (.val (.word (lst0 E + iv * BitVec.ofNat 64 24)))) (nm "acc2")
      = some (.val (.word (lst0 E + iv * BitVec.ofNat 64 24))) := env_set_self _ _ _
  have hv2' : v2 = .val (.word ns) := by
    obtain ⟨D, Γ, p, hr, hD, hL⟩ := hpa1.1
    have h1 := evI_ld (evI_add (evI_lv (hpa1.2 _ _ e_a2)) (evI_cw _ 16)) v2 hv2
    rw [h1, bv_acc_off hivb 16, rd_acc hP.toPtPre hr hD hjc (by norm_num) (by norm_num)]
  subst hv2'
  unfold ptS210
  refine Inv.costP_dec fun s2 _ hs2 v3 hv3 _ => ?_
  subst hs2
  rw [ev_cw] at hv3; cases hv3
  unfold ptS211
  have hInner : Inv.CostP σ guestCtx
      (fun t => t = setVarHOLFinite (nm "j") (ValueHOL.val (HolWordLab.word 0#64))
        (setVarHOLFinite (nm "ns") (ValueHOL.val (HolWordLab.word ns))
          (setVarHOLFinite (nm "acc2") (ValueHOL.val (HolWordLab.word (lst0 E + iv * BitVec.ofNat 64 24))) s)))
      ptS212 (ns.toNat * (32778 + 1)) :=
    (inner_loop_costP_exact ns hns_le).pre fun t _ ht => by
      subst ht
      exact ⟨by rw [lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _, lk_set_self _ _ _⟩
  exact (Inv.costP_seq (R := fun _ => True) hInner (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_assign _ _ _))).mono (by omega)

theorem alLoop_costP {E : PtE σ} {En0 : Env} {S : FS} {ak nv nkv w : BitVec 64} {rp rl : BitVec 64} {buf n : Nat}
    {CV : List (BitVec 64)} (hP : PtPreX E) (K : L2C E En0 S ak nv nkv w rp rl buf n CV) :
    Inv.CostP σ guestCtx (PA E (LE2 En0 0 0) S) ptS61 (cbd ptS61) := by
  rw [cbdAlLoop]
  unfold ptS61 alLoopPrice
  have hnv_le : nv.toNat ≤ 10485760 := nalOK_le_cap hP.toPtPre K.hnv
  intro s0_init hctx0 hpa0 hg0
  have hnkv_le : nkv.toNat ≤ 5162220 := nkv_le_cap K hpa0
  have e_nal : ∀ iv kv : BitVec 64, LE2 En0 iv kv (nm "nal") = some (.val (.word nv)) := by
    intro iv kv; unfold LE2; simp (config := {decide := true}) [Env.set]; exact K.hnal
  have e_i : ∀ iv kv : BitVec 64, LE2 En0 iv kv (nm "i") = some (.val (.word iv)) := by
    intro iv kv; unfold LE2; simp (config := {decide := true}) [Env.set]
  have hs : Steps σ (nm "i") (· + 1) ptS208 := by
    have h := stepsB_sound (σ := σ) (nm "i") true ptS208 (by decide_cbv)
    simpa [stepFun] using h
  have main : ∀ (d : Nat) (iv kv : BitVec 64) (s : State σ), InCtx s guestCtx →
      iv.toNat ≤ nv.toNat → nv.toNat - iv.toNat = d →
      kv.toNat = nsS E.s0.memory (lst0 E) iv.toNat →
      PA E (LE2 En0 iv kv) S s →
      Good (evaluateHOLFiniteState s (.while (.cmp .less (lv (nm "i")) (lv (nm "nal"))) ptS208)).1 →
      s.clock ≤ (evaluateHOLFiniteState s (.while (.cmp .less (lv (nm "i")) (lv (nm "nal"))) ptS208)).2.clock +
        (nkv.toNat - kv.toNat) * (32778 + 1) + d := by
    intro d
    induction d with
    | zero =>
      intro iv kv s _ hle hd _ hpa _
      rw [evaluateHOLFiniteState_eq_evaluate_def s (.while _ _)]
      dsimp only
      have hcmp : ev s (.cmp .less (lv (nm "i")) (lv (nm "nal"))) = some (.val (.word 0)) := by
        have hi := hpa.2 _ _ (e_i iv kv)
        have hnal := hpa.2 _ _ (e_nal iv kv)
        rw [ev_cmp (o := .less) (ev_lw hi) (ev_lw hnal)]
        have hfalse : Flapjack.Compiler.Encoders.Asm.wordCmpHOL .less iv nv = false := by
          rw [InitECandidate.Solver.SortAddr.slt_small (by omega) (by omega)]
          simp only [decide_eq_false_iff_not]; omega
        rw [hfalse]; rfl
      rw [show @evalHOLFinite 64 σ _ s (fun a => Classical.propDecidable (s.memaddrs a))
        (.cmp .less (lv (nm "i")) (lv (nm "nal"))) = some (ValueHOL.val (HolWordLab.word 0)) from hcmp]
      dsimp only
      rw [if_neg (by decide)]
      dsimp only
      omega
    | succ d ih =>
      intro iv kv s hctx hle hd hkv hpa hg
      have hlt : iv.toNat < nv.toNat := by omega
      have hkv_le : kv.toNat ≤ nkv.toNat := by
        rw [hkv, K.hnkv]; exact nsS_mono E.s0.memory (lst0 E) (by omega)
      set ns := rd E.s0.memory (lst0 E + BitVec.ofNat 64 (24 * iv.toNat + 16))
      have hkv_ns_le : kv.toNat + ns.toNat ≤ nkv.toNat := by
        have h1 : nsS E.s0.memory (lst0 E) (iv.toNat + 1) ≤ nsS E.s0.memory (lst0 E) nv.toNat :=
          nsS_mono E.s0.memory (lst0 E) (by omega)
        rw [nsS_succ, ← K.hnkv, ← hkv] at h1
        exact h1
      revert hg
      rw [evaluateHOLFiniteState_eq_evaluate_def s (.while _ _)]
      dsimp only
      have hcmp : ev s (.cmp .less (lv (nm "i")) (lv (nm "nal"))) = some (.val (.word 1)) := by
        have hi := hpa.2 _ _ (e_i iv kv)
        have hnal := hpa.2 _ _ (e_nal iv kv)
        rw [ev_cmp (o := .less) (ev_lw hi) (ev_lw hnal)]
        have htrue : Flapjack.Compiler.Encoders.Asm.wordCmpHOL .less iv nv = true := by
          rw [InitECandidate.Solver.SortAddr.slt_small (by omega) (by omega)]
          simp only [decide_eq_true_eq]; omega
        rw [htrue]; rfl
      rw [show @evalHOLFinite 64 σ _ s (fun a => Classical.propDecidable (s.memaddrs a))
        (.cmp .less (lv (nm "i")) (lv (nm "nal"))) = some (ValueHOL.val (HolWordLab.word 1)) from hcmp]
      dsimp only
      rw [if_pos (by decide)]
      by_cases hclk0 : s.clock = 0
      · rw [if_pos hclk0]; intro hg; exact absurd rfl hg.1
      · rw [if_neg hclk0]
        set s0 := decClockHOLFinite s
        have hs0_ctx : InCtx s0 guestCtx := hctx
        have hs0_pa : PA E (LE2 En0 iv kv) S s0 := pa_decClock hpa
        have hs0_clk : s0.clock = s.clock - 1 := rfl
        have hctx1 := inCtx_eval hs0_ctx ptS208
        cases hres : evaluateHOLFiniteState s0 ptS208 with
        | mk r1 t1 =>
          rw [hres] at hctx1; dsimp only at hctx1 ⊢
          cases r1 with
          | none =>
            dsimp only
            intro hg
            have hgb : Good (evaluateHOLFiniteState s0 ptS208).1 := by rw [hres]; simp [Good]
            have hbc := outer_body_costP_exact hP K hnkv_le iv kv hlt hkv s0 hs0_ctx hs0_pa hgb
            rw [hres] at hbc; dsimp only at hbc
            change s0.clock ≤ t1.clock + ns.toNat * (32778 + 1) at hbc
            have hout := l2_outer_step hP K iv kv hlt hkv s0 hs0_ctx hs0_pa (by rw [hres]; trivial)
            rw [hres] at hout; dsimp only at hout
            obtain ⟨_, iv', kv', hle', hkv', hpa'⟩ := hout
            have hi0 : s0.locals.lookup (nm "i") = some (.val (.word iv)) := hs0_pa.2 _ _ (e_i iv kv)
            have hi1 : t1.locals.lookup (nm "i") = some (.val (.word (iv + 1))) := by
              have := hs s0 iv hi0 (Or.inl (by rw [hres]))
              rw [hres] at this; exact this
            have hi1' : t1.locals.lookup (nm "i") = some (.val (.word iv')) := hpa'.2 _ _ (e_i iv' kv')
            rw [hi1] at hi1'
            simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hi1'
            subst hi1'
            have hip1 : (iv + 1).toNat = iv.toNat + 1 := by
              rw [BitVec.toNat_add, show (1 : BitVec 64).toNat = 1 from rfl, Nat.mod_eq_of_lt (by omega)]
            have hkv'_eq : kv'.toNat = kv.toNat + ns.toNat := by
              rw [hkv', hip1, nsS_succ, ← hkv]; rfl
            have hih := ih (iv + 1) kv' t1 hctx1 hle' (by omega) hkv' hpa' hg
            have hmul : ns.toNat * (32778 + 1) + (nkv.toNat - kv'.toNat) * (32778 + 1) =
                (nkv.toNat - kv.toNat) * (32778 + 1) := by
              rw [← Nat.add_mul, hkv'_eq]; congr 1; omega
            omega
          | some rv =>
            cases rv with
            | «break» =>
              dsimp only; intro _
              have hgb : Good (evaluateHOLFiniteState s0 ptS208).1 := by rw [hres]; simp [Good]
              have hbc := outer_body_costP_exact hP K hnkv_le iv kv hlt hkv s0 hs0_ctx hs0_pa hgb
              rw [hres] at hbc; dsimp only at hbc
              change s0.clock ≤ t1.clock + ns.toNat * (32778 + 1) at hbc
              have hle_mul : ns.toNat * (32778 + 1) ≤ (nkv.toNat - kv.toNat) * (32778 + 1) :=
                Nat.mul_le_mul_right _ (by omega)
              omega
            | «continue» =>
              dsimp only; intro hg
              have hout := l2_outer_step hP K iv kv hlt hkv s0 hs0_ctx hs0_pa (by rw [hres]; trivial)
              rw [hres] at hout; cases hout.1
            | timeOut => dsimp only; intro hg; exact absurd rfl hg.1
            | error => dsimp only; intro hg; exact absurd rfl hg.2
            | returned _ =>
              dsimp only; intro hg
              have hgb : Good (evaluateHOLFiniteState s0 ptS208).1 := by rw [hres]; exact hg
              have hbc := outer_body_costP_exact hP K hnkv_le iv kv hlt hkv s0 hs0_ctx hs0_pa hgb
              rw [hres] at hbc; dsimp only at hbc
              change s0.clock ≤ t1.clock + ns.toNat * (32778 + 1) at hbc
              have hle_mul : ns.toNat * (32778 + 1) ≤ (nkv.toNat - kv.toNat) * (32778 + 1) :=
                Nat.mul_le_mul_right _ (by omega)
              omega
            | exception _ _ =>
              dsimp only; intro hg
              have hgb : Good (evaluateHOLFiniteState s0 ptS208).1 := by rw [hres]; exact hg
              have hbc := outer_body_costP_exact hP K hnkv_le iv kv hlt hkv s0 hs0_ctx hs0_pa hgb
              rw [hres] at hbc; dsimp only at hbc
              change s0.clock ≤ t1.clock + ns.toNat * (32778 + 1) at hbc
              have hle_mul : ns.toNat * (32778 + 1) ≤ (nkv.toNat - kv.toNat) * (32778 + 1) :=
                Nat.mul_le_mul_right _ (by omega)
              omega
            | finalFfi _ =>
              dsimp only; intro hg
              have hgb : Good (evaluateHOLFiniteState s0 ptS208).1 := by rw [hres]; exact hg
              have hbc := outer_body_costP_exact hP K hnkv_le iv kv hlt hkv s0 hs0_ctx hs0_pa hgb
              rw [hres] at hbc; dsimp only at hbc
              change s0.clock ≤ t1.clock + ns.toNat * (32778 + 1) at hbc
              have hle_mul : ns.toNat * (32778 + 1) ≤ (nkv.toNat - kv.toNat) * (32778 + 1) :=
                Nat.mul_le_mul_right _ (by omega)
              omega
  have h := main nv.toNat 0 0 s0_init hctx0 (Nat.zero_le _) (by simp) (by simp [nsS]) hpa0 hg0
  have hmul : (nkv.toNat - (0#64 : BitVec 64).toNat) * (32778 + 1) ≤ 5162220 * (32778 + 1) :=
    Nat.mul_le_mul_right _ (by simp; omega)
  omega

#print axioms alLoop_costP

end InitECandidate.Solver.MemSafe.PtC
