import InitECandidate.Solver.MemSafe.PtC.AlLoop
import InitECandidate.Solver.Improvements.AcceptedExactWhileCost
import InitECandidate.Solver.Walk.H23A

/-!
# `process_transaction`: conditional costs for the three warm-up loops (`ptS95`, `ptS98`, `ptS103`)

Each warm-up loop calls `htab_set(...)` and increments `i = i + 1` without touching any other local:
- `ptS95` (`while i < 18`): at most `18` iterations (`warmPreLoopPrice`).
- `ptS98` (`while i < nal + 1`): `nal ≤ 10485760` (`nalOK_le_cap`), so at most `10485761` iterations (`warmAddrLoopPrice`).
- `ptS103` (`while i < nkeys`): `ak + akN nkeys ≤ heapEnd` and `heapBase ≤ ak`, with `52 * nkeys + 8 ≤ akN nkeys`,
  so `nkeys ≤ 51622202` (`warmKeyLoopPrice`).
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
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Ptx

variable {σ : Type}

private theorem cHtabSet : CalleeCost σ guestCtx (nm "htab_set") 180388626654 :=
  InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv)

private theorem cWarmBody (args : List (ExpHOL 64)) :
    Cost σ guestCtx (.seq (callD (nm "htab_set") args) (.assign .local (nm "i") (.op .add [lv (nm "i"), cw 1])))
      warmBodyPrice := by
  unfold callD warmBodyPrice
  exact Cost.mono (cost_seq (cost_call (Bh := 0) cHtabSet (fun _ _ _ _ h => by cases h)) (cost_assign _ _ _)) (by omega)

private theorem loopExit_of_or {r : Option (PanSemResultExact 64)}
    (h : r = none ∨ r = some .continue) : LoopExit r := by
  rcases h with rfl | rfl <;> simp [LoopExit]

/-- `ptS95`: `while i < 18 { htab_set(aa, precompile_addrs + i * 20, 1); i = i + 1 }`. -/
theorem costP_warmPre {E : PtE σ} {En : Env} {S : FS} :
    Inv.CostP σ guestCtx (PA E (En.set (nm "i") (.val (.word 0))) S) ptS95 (cbd ptS95) := by
  rw [cbdWarmPre]
  unfold ptS95 warmPreLoopPrice
  let I (s : State σ) := ∃ x : BitVec 64, x.toNat ≤ 18 ∧ s.locals.lookup (nm "i") = some (.val (.word x))
  let μ (s : State σ) := match s.locals.lookup (nm "i") with
    | some (.val (.word x)) => 18 - x.toNat
    | _ => 0
  have hstep : Steps σ (nm "i") (· + 1) ptS204 := by
    simpa [stepFun] using stepsB_sound (σ := σ) (nm "i") true ptS204 (by decide_cbv)
  have hlt_of : ∀ (s : State σ) (x : BitVec 64), x.toNat ≤ 18 →
      s.locals.lookup (nm "i") = some (.val (.word x)) →
      CondTrue s (.cmp .less (lv (nm "i")) (cw 18)) → x.toNat < 18 := by
    intro s x hx hi hc
    have h := cond_lt_gen (evI_lv hi) (evI_cw s 18) (by omega) (by decide) hc
    simpa using h
  refine Inv.CostP.pre (P := I)
    (AcceptedExactWhileCost.costP_while_exact (I := I) μ 18
      (fun _ h => h) (fun _ => rfl)
      (Inv.costP_of_cost (cWarmBody _)) ?_ ?_ ?_ ?_) ?_
  · intro s _ ⟨⟨x, hx, hi⟩, hc⟩ _ hr
    have hlt := hlt_of s x hx hi hc
    have hi' := hstep s x hi hr
    exact ⟨x + 1, by rw [BitVec.toNat_add]; simp; omega, hi'⟩
  · intro s _ ⟨x, _, hi⟩ _
    simp [μ, hi]
  · intro s _ ⟨x, hx, hi⟩ hc
    have hlt := hlt_of s x hx hi hc
    simp [μ, hi]; omega
  · intro k s _ ⟨⟨x, hx, hi⟩, hc, hk⟩ _ hr
    have hlt := hlt_of s x hx hi hc
    have hi' := hstep s x hi hr
    have hk' : 18 - x.toNat = k := by simpa [μ, hi] using hk
    have hμ' : μ (evaluateHOLFiniteState s ptS204).2 = 18 - (x + 1).toNat := by simp [μ, hi']
    rw [hμ', BitVec.toNat_add]; simp; omega
  · intro s _ hpa
    exact ⟨0, by simp, hpa.2 _ _ (env_set_self _ _ _)⟩

/-- `ptS98`: `while i < nal + 1 { htab_set(aa, al_addrs[i], 1); i = i + 1 }`. -/
theorem costP_warmAddr {E : PtE σ} {En : Env} {S : FS} {nv : BitVec 64}
    (hnal : En (nm "nal") = some (.val (.word nv))) (hnv : nv.toNat ≤ 10485760) :
    Inv.CostP σ guestCtx (PA E (En.set (nm "i") (.val (.word 0))) S) ptS98 (cbd ptS98) := by
  rw [cbdWarmAddr]
  unfold ptS98 warmAddrLoopPrice
  have hnv1 : (nv + BitVec.ofNat 64 1).toNat = nv.toNat + 1 := bv_succ (by omega)
  let I (s : State σ) := ∃ x : BitVec 64, x.toNat ≤ nv.toNat + 1 ∧
    s.locals.lookup (nm "i") = some (.val (.word x)) ∧
    s.locals.lookup (nm "nal") = some (.val (.word nv))
  let μ (s : State σ) := match s.locals.lookup (nm "i") with
    | some (.val (.word x)) => (nv.toNat + 1) - x.toNat
    | _ => 0
  have hstep : Steps σ (nm "i") (· + 1) ptS202 := by
    simpa [stepFun] using stepsB_sound (σ := σ) (nm "i") true ptS202 (by decide_cbv)
  have hkeep : Keeps σ (nm "nal") ptS202 := keepsB_sound (σ := σ) (nm "nal") ptS202 (by decide_cbv)
  have hlt_of : ∀ (s : State σ) (x : BitVec 64), x.toNat ≤ nv.toNat + 1 →
      s.locals.lookup (nm "i") = some (.val (.word x)) →
      s.locals.lookup (nm "nal") = some (.val (.word nv)) →
      CondTrue s (.cmp .less (lv (nm "i")) (.op .add [lv (nm "nal"), cw 1])) → x.toNat < nv.toNat + 1 := by
    intro s x hx hi hnl hc
    have h := cond_lt_gen (evI_lv hi) (evI_add (evI_lv hnl) (evI_cw s 1)) (by omega) (by rw [hnv1]; omega) hc
    rwa [hnv1] at h
  refine Inv.CostP.pre (P := I)
    (AcceptedExactWhileCost.costP_while_exact (I := I) μ 10485761
      (fun _ h => h) (fun _ => rfl)
      (Inv.costP_of_cost (cWarmBody _)) ?_ ?_ ?_ ?_) ?_
  · intro s _ ⟨⟨x, hx, hi, hnl⟩, hc⟩ _ hr
    have hlt := hlt_of s x hx hi hnl hc
    exact ⟨x + 1, by rw [BitVec.toNat_add]; simp; omega, hstep s x hi hr, by rw [hkeep s (loopExit_of_or hr)]; exact hnl⟩
  · intro s _ ⟨x, _, hi, _⟩ _
    simp [μ, hi]; omega
  · intro s _ ⟨x, hx, hi, hnl⟩ hc
    have hlt := hlt_of s x hx hi hnl hc
    simp [μ, hi]; omega
  · intro k s _ ⟨⟨x, hx, hi, hnl⟩, hc, hk⟩ _ hr
    have hlt := hlt_of s x hx hi hnl hc
    have hi' := hstep s x hi hr
    have hk' : (nv.toNat + 1) - x.toNat = k := by simpa [μ, hi] using hk
    have hμ' : μ (evaluateHOLFiniteState s ptS202).2 = (nv.toNat + 1) - (x + 1).toNat := by simp [μ, hi']
    rw [hμ', BitVec.toNat_add]; simp; omega
  · intro s _ hpa
    have hnl : (En.set (nm "i") (.val (.word 0))) (nm "nal") = some (.val (.word nv)) := by
      rw [env_set_ne _ _ (by decide)]; exact hnal
    exact ⟨0, by simp, hpa.2 _ _ (env_set_self _ _ _), hpa.2 _ _ hnl⟩

/-- `ptS103`: `while i < nkeys { htab_set(ak, al_keys + i * 52, 1); i = i + 1 }`. -/
theorem costP_warmKey {E : PtE σ} {En : Env} {S : FS} {ak nkv : BitVec 64}
    (hnk : En (nm "nkeys") = some (.val (.word nkv)))
    (hpp : S (Fct.prop (ak.toNat % 8 = 0 ∧ heapBase ≤ ak.toNat ∧ ak.toNat + akN nkv.toNat ≤ heapEnd))) :
    Inv.CostP σ guestCtx (PA E (En.set (nm "i") (.val (.word 0))) S) ptS103 (cbd ptS103) := by
  rw [cbdWarmKey]
  unfold ptS103 warmKeyLoopPrice
  let I (s : State σ) := nkv.toNat ≤ 51622202 ∧ ∃ x : BitVec 64, x.toNat ≤ nkv.toNat ∧
    s.locals.lookup (nm "i") = some (.val (.word x)) ∧
    s.locals.lookup (nm "nkeys") = some (.val (.word nkv))
  let μ (s : State σ) := match s.locals.lookup (nm "i") with
    | some (.val (.word x)) => nkv.toNat - x.toNat
    | _ => 0
  have hstep : Steps σ (nm "i") (· + 1) ptS200 := by
    simpa [stepFun] using stepsB_sound (σ := σ) (nm "i") true ptS200 (by decide_cbv)
  have hkeep : Keeps σ (nm "nkeys") ptS200 := keepsB_sound (σ := σ) (nm "nkeys") ptS200 (by decide_cbv)
  have hlt_of : ∀ (s : State σ) (x : BitVec 64), nkv.toNat ≤ 51622202 → x.toNat ≤ nkv.toNat →
      s.locals.lookup (nm "i") = some (.val (.word x)) →
      s.locals.lookup (nm "nkeys") = some (.val (.word nkv)) →
      CondTrue s (.cmp .less (lv (nm "i")) (lv (nm "nkeys"))) → x.toNat < nkv.toNat := by
    intro s x hcap hx hi hkn hc
    exact cond_lt_gen (evI_lv hi) (evI_lv hkn) (by omega) (by omega) hc
  refine Inv.CostP.pre (P := I)
    (AcceptedExactWhileCost.costP_while_exact (I := I) μ 51622202
      (fun _ h => h) (fun _ => rfl)
      (Inv.costP_of_cost (cWarmBody _)) ?_ ?_ ?_ ?_) ?_
  · intro s _ ⟨⟨hcap, x, hx, hi, hkn⟩, hc⟩ _ hr
    have hlt := hlt_of s x hcap hx hi hkn hc
    exact ⟨hcap, x + 1, by rw [BitVec.toNat_add]; simp; omega, hstep s x hi hr, by rw [hkeep s (loopExit_of_or hr)]; exact hkn⟩
  · intro s _ ⟨hcap, x, _, hi, _⟩ _
    simp [μ, hi]; omega
  · intro s _ ⟨hcap, x, hx, hi, hkn⟩ hc
    have hlt := hlt_of s x hcap hx hi hkn hc
    simp [μ, hi]; omega
  · intro k s _ ⟨⟨hcap, x, hx, hi, hkn⟩, hc, hk⟩ _ hr
    have hlt := hlt_of s x hcap hx hi hkn hc
    have hi' := hstep s x hi hr
    have hk' : nkv.toNat - x.toNat = k := by simpa [μ, hi] using hk
    have hμ' : μ (evaluateHOLFiniteState s ptS200).2 = nkv.toNat - (x + 1).toNat := by simp [μ, hi']
    rw [hμ', BitVec.toNat_add]; simp; omega
  · intro s _ hpa
    obtain ⟨⟨_, _, _, _, _, hL⟩, hlk⟩ := hpa
    have hbd : ak.toNat % 8 = 0 ∧ heapBase ≤ ak.toNat ∧ ak.toNat + akN nkv.toNat ≤ heapEnd := hL _ hpp
    have hak := akN_ge nkv.toNat
    have hhb : heapBase = 2701131776 := by unfold heapBase; norm_num
    have hhe : heapEnd = 2952790016 := by unfold heapEnd; norm_num
    have hkn : (En.set (nm "i") (.val (.word 0))) (nm "nkeys") = some (.val (.word nkv)) := by
      rw [env_set_ne _ _ (by decide)]; exact hnk
    exact ⟨by omega, 0, by simp, hlk _ _ (env_set_self _ _ _), hlk _ _ hkn⟩

#print axioms costP_warmPre
#print axioms costP_warmAddr
#print axioms costP_warmKey

end InitECandidate.Solver.MemSafe.PtC
