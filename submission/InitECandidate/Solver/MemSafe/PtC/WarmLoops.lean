import InitECandidate.Solver.MemSafe.PtC.AlLoop
import InitECandidate.Solver.Improvements.AcceptedExactWhileCost
import InitECandidate.Solver.Htab.FastG
import InitECandidate.Solver.MemSafe.Ptx.PtP5
import InitECandidate.Solver.MemSafe.Ptx.PtP6

/-!
# `process_transaction`: conditional `G`-typed costs for the three warm-up loops (`ptS95`, `ptS98`, `ptS103`)

Each warm-up loop calls `htab_set(...)` under `PA` (which carries `G` and the typed `tHTh20` / `tHTh52`
table object) and increments `i = i + 1`:
- Body cost under `PA`: `warmBodyPrice = 1 + Htab.bSetFast + 0` (`23.59M` vs `180.39B`, **7,645×** drop).
- `ptS95` (`while i < 18`): at most `18` iterations (`warmPreLoopPrice`).
- `ptS98` (`while i < nal + 1`): `nal ≤ 10485760`, so at most `10485761` iterations (`warmAddrLoopPrice`).
- `ptS103` (`while i < nkeys`): `nkeys ≤ 51622202` (`warmKeyLoopPrice`).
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
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types InitECandidate.Solver.MemSafe.Ptx

variable {σ : Type}

private theorem pa_decClock {E : PtE σ} {En : Env} {S : FS} {s : State σ} (hpa : PA E En S s) :
    PA E En S (decClockHOLFinite s) := by
  obtain ⟨⟨D, Γ, p, hrun, hL⟩, hlk⟩ := hpa
  exact ⟨⟨D, Γ, p, ptRun_loc hrun s.locals (s.clock - 1), hL⟩, hlk⟩

private theorem costP_warmBody {E : PtE σ} {En : Env} {S : FS} {tvar : MlS} {th : Nat} {tw : BitVec 64}
    {eK : ExpHOL 64}
    (htv : En tvar = some (.val (.word tw)))
    (hoT : S (Fct.obj tw th 0))
    (hko : Hooks.hkOf th = .tab)
    (heK : ∀ s : State σ, ∀ v, ev s eK = some v → ∃ kw : BitVec 64, v = .val (.word kw)) :
    Inv.CostP σ guestCtx (PA E En S)
      (.seq (callD (nm "htab_set") [lv tvar, eK, cw 1])
        (.assign .local (nm "i") (.op .add [lv (nm "i"), cw 1])))
      warmBodyPrice := by
  unfold callD warmBodyPrice
  refine Inv.costP_seq (R := fun _ => True)
    (Inv.costP_callD (InitECandidate.Solver.Htab.htab_set_cost_fast (σ := σ)) ?_)
    (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_assign _ _ _))
  intro s _ hpa vs hvs callee
  obtain ⟨v0, v1, v2, rfl, h0, h1, h2⟩ := Spec.Mpt.Leaves.evs_three_inv' hvs
  have hv0 : v0 = .val (.word tw) := evI_lv (hpa.2 _ _ htv) v0 h0
  obtain ⟨kw, rfl⟩ := heK s v1 h1
  have hv2 : v2 = .val (.word (BitVec.ofNat 64 1)) := evI_cw s 1 v2 h2
  subst hv0; subst hv2
  obtain ⟨D, Γ, p, hrun, -, hL⟩ := hpa.1
  obtain ⟨o, ho, hob, hot, -⟩ := hL _ hoT
  exact InitECandidate.Solver.Htab.newLeafPre_of_G Hooks.htabHooks_guestR
    (ptRun_G (ptRun_loc hrun callee (s.clock - 1))) ho hob (by rw [hot]; exact hko)

private theorem ev_add_word {s : State σ} {a b : ExpHOL 64} {v : ValueHOL 64}
    (h : ev s (.op .add [a, b]) = some v) : ∃ w : BitVec 64, v = .val (.word w) := by
  obtain ⟨x, y, -, -, rfl⟩ := Spec.Inv.ev_add2_inv h
  exact ⟨x + y, rfl⟩

private theorem ev_load_word {s : State σ} {a : ExpHOL 64} {v : ValueHOL 64}
    (h : ev s (.load .one a) = some v) : ∃ w : BitVec 64, v = .val (.word w) := by
  obtain ⟨w, -, -, rfl⟩ := Spec.ev_load_one h
  cases hm : s.memory w with
  | word kw => exact ⟨kw, rfl⟩

/-- `ptS95`: `while i < 18 { htab_set(aa, precompile_addrs + i * 20, 1); i = i + 1 }`. -/
theorem costP_warmPre {E : PtE σ} {En : Env} {S : FS} {aaw pav : BitVec 64}
    (haa : En (nm "aa") = some (.val (.word aaw))) (hoa : S (Fct.obj aaw tHTh20 0))
    (hop : S (Fct.obj pav tB360 360)) (hpp : S (Fct.prop (pav.toNat + 360 ≤ heapEnd)))
    (hglob : ∀ (En' : Env) (s : State σ), PA E En' S s →
      s.globals.lookup (nm "precompile_addrs") = some (.val (.word pav)))
    (hGl : ∀ g ty, S (Fct.gobj g ty) → cW.contains g = false) :
    Inv.CostP σ guestCtx (PA E (En.set (nm "i") (.val (.word 0))) S) ptS95 (cbd ptS95) := by
  rw [cbdWarmPre]
  unfold ptS95 warmPreLoopPrice
  let P (x : BitVec 64) := PA E (En.set (nm "i") (.val (.word x))) S
  let I (s : State σ) := ∃ x : BitVec 64, x.toNat ≤ 18 ∧ P x s
  let μ (s : State σ) := match s.locals.lookup (nm "i") with
    | some (.val (.word x)) => 18 - x.toNat
    | _ => 0
  have hlt_of : ∀ (s : State σ) (x : BitVec 64), x.toNat ≤ 18 → P x s →
      CondTrue s (.cmp .less (lv (nm "i")) (cw 18)) → x.toNat < 18 := by
    intro s x hx hpa hc
    have h := cond_lt_gen (evI_lv (hpa.2 _ _ (env_set_self _ _ _))) (evI_cw s 18) (by omega) (by decide) hc
    simpa using h
  have hbody : ∀ x : BitVec 64, x.toNat < 18 → HN (P x) ptS204 (P (x + BitVec.ofNat 64 1)) := by
    intro x hx
    have e_aa : (En.set (nm "i") (.val (.word x))) (nm "aa") = some (.val (.word aaw)) := by
      rw [env_set_ne _ _ (by decide)]; exact haa
    have e_i : (En.set (nm "i") (.val (.word x))) (nm "i") = some (.val (.word x)) := env_set_self _ _ _
    unfold ptS204 ptS205
    refine hghostF (Fct.bufok0 (pav + x * BitVec.ofNat 64 20) 20) ?_ ?_
    · intro s hpa D Γ p hr hL
      obtain ⟨o, ho, hob, hot, hos⟩ := hL _ hop
      have hbd : pav.toNat + 360 ≤ heapEnd := hL _ hpp
      have hb64 : heapEnd < 2 ^ 64 := by unfold heapEnd; norm_num
      have hn := toNat_add_mul pav x 20 x.toNat (by omega) rfl (by norm_num)
      refine bufok0_obj (ptRun_G hr) (ptRun_ptrs hr) ho (fun k => by rw [hot]; exact tb360_slot k) ?_ ?_
      · simp only [Obj.lo]; rw [hob, hn]; omega
      · simp only [Obj.hi]; rw [hob, hn]; omega
    · have h1 : HN (PA E (En.set (nm "i") (.val (.word x))) (addF S [Fct.bufok0 (pav + x * BitVec.ofNat 64 20) 20]))
          (callD (nm "htab_set") [lv (nm "aa"), .op .add [gv (nm "precompile_addrs"),
            .panop .mul [lv (nm "i"), cw 20]], cw 1])
          (PA E (En.set (nm "i") (.val (.word x))) (addF S [Fct.bufok0 (pav + x * BitVec.ofNat 64 20) 20])) := by
        refine hn_hset (th := tHTh20) (n := 20) (m := 20) (kw := pav + x * BitVec.ofNat 64 20)
          (csOK_htab_set tHTh20 (by decide)) tab_htab_set_20 e_aa (Or.inl hoa) ?_ (Or.inr (by simp)) le_rfl (hgl_addF hGl (by simp))
        intro s hpa
        exact evI_add (evI_gv (hglob _ s (pa_weak hpa (fun f hf => Or.inl hf))))
          (evI_mul (evI_lv (hpa.2 _ _ e_i)) (evI_cw s 20))
      have h2 : HN (PA E (En.set (nm "i") (.val (.word x))) (addF S [Fct.bufok0 (pav + x * BitVec.ofNat 64 20) 20]))
          (.assign .local (nm "i") (.op .add [lv (nm "i"), cw 1]))
          (PA E (En.set (nm "i") (.val (.word (x + BitVec.ofNat 64 1)))) (addF S [Fct.bufok0 (pav + x * BitVec.ofNat 64 20) 20])) := by
        refine hn_post (hassignS (w' := x + BitVec.ofNat 64 1) ?_) (fun t _ h => by rwa [env_set_set] at h)
        intro s hpa v hv
        exact evI_add (evI_lv (hpa.2 _ _ e_i)) (evI_cw s 1) v hv
      refine hn_post (hn_seq h1 h2) ?_
      intro t _ h
      exact pa_mono h (fun x v h => h) (fun f hf => Or.inl hf)
  refine Inv.CostP.pre (P := I)
    (AcceptedExactWhileCost.costP_while_exact (I := I) μ 18
      (fun s ⟨x, hx, hpa⟩ => ⟨x, hx, pa_decClock hpa⟩)
      (fun _ => rfl)
      (fun s hs ⟨⟨x, _, hpa⟩, _⟩ hg => by
        have e_aa : (En.set (nm "i") (.val (.word x))) (nm "aa") = some (.val (.word aaw)) := by
          rw [env_set_ne _ _ (by decide)]; exact haa
        exact costP_warmBody e_aa hoa (by decide) (fun _ _ h => ev_add_word h) s hs hpa hg)
      ?_ ?_ ?_ ?_)
    (fun s _ hpa => ⟨0, by simp, hpa⟩)
  · intro s hs ⟨⟨x, hx, hpa⟩, hc⟩ ht _
    have hlt := hlt_of s x hx hpa hc
    obtain ⟨_, hpa'⟩ := hbody x hlt s hs hpa ht
    exact ⟨x + 1, by rw [BitVec.toNat_add]; simp; omega, hpa'⟩
  · intro s _ ⟨x, _, hpa⟩ _
    simp [μ, hpa.2 _ _ (env_set_self _ _ _)]
  · intro s _ ⟨x, hx, hpa⟩ hc
    have hlt := hlt_of s x hx hpa hc
    simp [μ, hpa.2 _ _ (env_set_self _ _ _)]; omega
  · intro k s hs ⟨⟨x, hx, hpa⟩, hc, hk⟩ ht _
    have hlt := hlt_of s x hx hpa hc
    obtain ⟨_, hpa'⟩ := hbody x hlt s hs hpa ht
    have hi : s.locals.lookup (nm "i") = some (.val (.word x)) := hpa.2 _ _ (env_set_self _ _ _)
    have hi' : (evaluateHOLFiniteState s ptS204).2.locals.lookup (nm "i") = some (.val (.word (x + BitVec.ofNat 64 1))) :=
      hpa'.2 _ _ (env_set_self _ _ _)
    have hsucc : (x + BitVec.ofNat 64 1).toNat = x.toNat + 1 := bv_succ (by omega)
    have hk' : 18 - x.toNat = k := by simpa [μ, hi] using hk
    have hμ' : μ (evaluateHOLFiniteState s ptS204).2 = 18 - (x.toNat + 1) := by simp only [μ, hi', hsucc]
    rw [hμ']; omega

/-- `ptS98`: `while i < nal + 1 { htab_set(aa, al_addrs[i], 1); i = i + 1 }`. -/
theorem costP_warmAddr {E : PtE σ} {En : Env} {S : FS} {aaw wa nv : BitVec 64} {nbl : Nat}
    (haa : En (nm "aa") = some (.val (.word aaw))) (hwa : En (nm "al_addrs") = some (.val (.word wa)))
    (hnal : En (nm "nal") = some (.val (.word nv))) (hnv : nv.toNat ≤ 10485760)
    (hoa : S (Fct.obj aaw tHTh20 0)) (harr : S (Fct.arrbuf wa nbl (nv.toNat + 1) 20))
    (hGl : ∀ g ty, S (Fct.gobj g ty) → cW.contains g = false) :
    Inv.CostP σ guestCtx (PA E (En.set (nm "i") (.val (.word 0))) S) ptS98 (cbd ptS98) := by
  rw [cbdWarmAddr]
  unfold ptS98 warmAddrLoopPrice
  have hnv1 : (nv + BitVec.ofNat 64 1).toNat = nv.toNat + 1 := bv_succ (by omega)
  have e_nal : ∀ x : BitVec 64, (En.set (nm "i") (.val (.word x))) (nm "nal") = some (.val (.word nv)) := fun x => by
    rw [env_set_ne _ _ (by decide)]; exact hnal
  let P (x : BitVec 64) := PA E (En.set (nm "i") (.val (.word x))) S
  let I (s : State σ) := ∃ x : BitVec 64, x.toNat ≤ nv.toNat + 1 ∧ P x s
  let μ (s : State σ) := match s.locals.lookup (nm "i") with
    | some (.val (.word x)) => (nv.toNat + 1) - x.toNat
    | _ => 0
  have hlt_of : ∀ (s : State σ) (x : BitVec 64), x.toNat ≤ nv.toNat + 1 → P x s →
      CondTrue s (.cmp .less (lv (nm "i")) (.op .add [lv (nm "nal"), cw 1])) → x.toNat < nv.toNat + 1 := by
    intro s x hx hpa hc
    have h := cond_lt_gen (evI_lv (hpa.2 _ _ (env_set_self _ _ _)))
      (evI_add (evI_lv (hpa.2 _ _ (e_nal x))) (evI_cw s 1)) (by omega) (by rw [hnv1]; omega) hc
    rwa [hnv1] at h
  have hbody : ∀ x : BitVec 64, x.toNat < nv.toNat + 1 → HN (P x) ptS202 (P (x + BitVec.ofNat 64 1)) := by
    intro x hx
    have e_aa : (En.set (nm "i") (.val (.word x))) (nm "aa") = some (.val (.word aaw)) := by
      rw [env_set_ne _ _ (by decide)]; exact haa
    have e_wa : (En.set (nm "i") (.val (.word x))) (nm "al_addrs") = some (.val (.word wa)) := by
      rw [env_set_ne _ _ (by decide)]; exact hwa
    have e_i : (En.set (nm "i") (.val (.word x))) (nm "i") = some (.val (.word x)) := env_set_self _ _ _
    unfold ptS202 ptS203
    refine hghostE harr hx (by omega) ?_
    intro kw
    have h1 : HN (PA E (En.set (nm "i") (.val (.word x)))
          (addF S [Fct.memw (wa + x * BitVec.ofNat 64 8) kw, Fct.bufok0 kw 20]))
        (callD (nm "htab_set") [lv (nm "aa"), .load .one (.op .add [lv (nm "al_addrs"),
          .panop .mul [lv (nm "i"), cw 8]]), cw 1])
        (PA E (En.set (nm "i") (.val (.word x)))
          (addF S [Fct.memw (wa + x * BitVec.ofNat 64 8) kw, Fct.bufok0 kw 20])) := by
      refine hn_hset (th := tHTh20) (n := 20) (m := 20) (kw := kw) (csOK_htab_set tHTh20 (by decide))
        tab_htab_set_20 e_aa (Or.inl hoa) ?_ (Or.inr (by simp)) le_rfl (hgl_addF hGl (by simp))
      intro s hpa
      have hm := pa_memw hpa (a := wa + x * BitVec.ofNat 64 8) (v := kw) (Or.inr (by simp))
      have := evI_ld (evI_add (evI_lv (hpa.2 _ _ e_wa)) (evI_mul (evI_lv (hpa.2 _ _ e_i)) (evI_cw s 8)))
      rw [hm] at this
      exact this
    have h2 : HN (PA E (En.set (nm "i") (.val (.word x)))
          (addF S [Fct.memw (wa + x * BitVec.ofNat 64 8) kw, Fct.bufok0 kw 20]))
        (.assign .local (nm "i") (.op .add [lv (nm "i"), cw 1]))
        (PA E (En.set (nm "i") (.val (.word (x + BitVec.ofNat 64 1))))
          (addF S [Fct.memw (wa + x * BitVec.ofNat 64 8) kw, Fct.bufok0 kw 20])) := by
      refine hn_post (hassignS (w' := x + BitVec.ofNat 64 1) ?_) (fun t _ h => by rwa [env_set_set] at h)
      intro s hpa v hv
      exact evI_add (evI_lv (hpa.2 _ _ e_i)) (evI_cw s 1) v hv
    refine hn_post (hn_seq h1 h2) ?_
    intro t _ h
    exact pa_mono h (fun x v h => h) (fun f hf => Or.inl hf)
  refine Inv.CostP.pre (P := I)
    (AcceptedExactWhileCost.costP_while_exact (I := I) μ 10485761
      (fun s ⟨x, hx, hpa⟩ => ⟨x, hx, pa_decClock hpa⟩)
      (fun _ => rfl)
      (fun s hs ⟨⟨x, _, hpa⟩, _⟩ hg => by
        have e_aa : (En.set (nm "i") (.val (.word x))) (nm "aa") = some (.val (.word aaw)) := by
          rw [env_set_ne _ _ (by decide)]; exact haa
        exact costP_warmBody e_aa hoa (by decide) (fun _ _ h => ev_load_word h) s hs hpa hg)
      ?_ ?_ ?_ ?_)
    (fun s _ hpa => ⟨0, by simp, hpa⟩)
  · intro s hs ⟨⟨x, hx, hpa⟩, hc⟩ ht _
    have hlt := hlt_of s x hx hpa hc
    obtain ⟨_, hpa'⟩ := hbody x hlt s hs hpa ht
    exact ⟨x + 1, by rw [BitVec.toNat_add]; simp; omega, hpa'⟩
  · intro s _ ⟨x, _, hpa⟩ _
    simp [μ, hpa.2 _ _ (env_set_self _ _ _)]; omega
  · intro s _ ⟨x, hx, hpa⟩ hc
    have hlt := hlt_of s x hx hpa hc
    simp [μ, hpa.2 _ _ (env_set_self _ _ _)]; omega
  · intro k s hs ⟨⟨x, hx, hpa⟩, hc, hk⟩ ht _
    have hlt := hlt_of s x hx hpa hc
    obtain ⟨_, hpa'⟩ := hbody x hlt s hs hpa ht
    have hi : s.locals.lookup (nm "i") = some (.val (.word x)) := hpa.2 _ _ (env_set_self _ _ _)
    have hi' : (evaluateHOLFiniteState s ptS202).2.locals.lookup (nm "i") = some (.val (.word (x + BitVec.ofNat 64 1))) :=
      hpa'.2 _ _ (env_set_self _ _ _)
    have hsucc : (x + BitVec.ofNat 64 1).toNat = x.toNat + 1 := bv_succ (by omega)
    have hk' : (nv.toNat + 1) - x.toNat = k := by simpa [μ, hi] using hk
    have hμ' : μ (evaluateHOLFiniteState s ptS202).2 = (nv.toNat + 1) - (x.toNat + 1) := by simp only [μ, hi', hsucc]
    rw [hμ']; omega

/-- `ptS103`: `while i < nkeys { htab_set(ak, al_keys + i * 52, 1); i = i + 1 }`. -/
theorem costP_warmKey {E : PtE σ} {En : Env} {S : FS} {akw ak nkv : BitVec 64}
    (hak' : En (nm "ak") = some (.val (.word akw))) (hal : En (nm "al_keys") = some (.val (.word ak)))
    (hnk : En (nm "nkeys") = some (.val (.word nkv)))
    (hoak : S (Fct.obj akw tHTh52 0)) (hobj : S (Fct.obj ak tVAL (akN nkv.toNat)))
    (hpp : S (Fct.prop (ak.toNat % 8 = 0 ∧ heapBase ≤ ak.toNat ∧ ak.toNat + akN nkv.toNat ≤ heapEnd)))
    (hGl : ∀ g ty, S (Fct.gobj g ty) → cW.contains g = false) :
    Inv.CostP σ guestCtx (PA E (En.set (nm "i") (.val (.word 0))) S) ptS103 (cbd ptS103) := by
  rw [cbdWarmKey]
  unfold ptS103 warmKeyLoopPrice
  have e_nk : ∀ x : BitVec 64, (En.set (nm "i") (.val (.word x))) (nm "nkeys") = some (.val (.word nkv)) := fun x => by
    rw [env_set_ne _ _ (by decide)]; exact hnk
  let P (x : BitVec 64) := PA E (En.set (nm "i") (.val (.word x))) S
  let I (s : State σ) := nkv.toNat ≤ 51622202 ∧ ∃ x : BitVec 64, x.toNat ≤ nkv.toNat ∧ P x s
  let μ (s : State σ) := match s.locals.lookup (nm "i") with
    | some (.val (.word x)) => nkv.toNat - x.toNat
    | _ => 0
  have hlt_of : ∀ (s : State σ) (x : BitVec 64), nkv.toNat ≤ 51622202 → x.toNat ≤ nkv.toNat → P x s →
      CondTrue s (.cmp .less (lv (nm "i")) (lv (nm "nkeys"))) → x.toNat < nkv.toNat := by
    intro s x hcap hx hpa hc
    exact cond_lt_gen (evI_lv (hpa.2 _ _ (env_set_self _ _ _))) (evI_lv (hpa.2 _ _ (e_nk x))) (by omega) (by omega) hc
  have hbody : ∀ x : BitVec 64, nkv.toNat ≤ 51622202 → x.toNat < nkv.toNat →
      HN (P x) ptS200 (P (x + BitVec.ofNat 64 1)) := by
    intro x hcap hx
    have e_ak : (En.set (nm "i") (.val (.word x))) (nm "ak") = some (.val (.word akw)) := by
      rw [env_set_ne _ _ (by decide)]; exact hak'
    have e_al : (En.set (nm "i") (.val (.word x))) (nm "al_keys") = some (.val (.word ak)) := by
      rw [env_set_ne _ _ (by decide)]; exact hal
    have e_i : (En.set (nm "i") (.val (.word x))) (nm "i") = some (.val (.word x)) := env_set_self _ _ _
    unfold ptS200 ptS201
    refine hghostF (Fct.bufok0 (ak + x * BitVec.ofNat 64 52) 52) ?_ ?_
    · intro s hpa D Γ p hr hL
      obtain ⟨o, ho, hob, hot, hos⟩ := hL _ hobj
      have hbd : ak.toNat % 8 = 0 ∧ heapBase ≤ ak.toNat ∧ ak.toNat + akN nkv.toNat ≤ heapEnd := hL _ hpp
      have hb64 : heapEnd < 2 ^ 64 := by unfold heapEnd; norm_num
      have := akN_ge nkv.toNat
      have hn := toNat_add_mul ak x 52 x.toNat (by omega) rfl (by norm_num)
      refine bufok0_obj (ptRun_G hr) (ptRun_ptrs hr) ho (fun k => by rw [hot]; exact tval_slot k) ?_ ?_
      · simp only [Obj.lo]; rw [hob, hn]; omega
      · simp only [Obj.hi]; rw [hob, hn]; omega
    · have h1 : HN (PA E (En.set (nm "i") (.val (.word x))) (addF S [Fct.bufok0 (ak + x * BitVec.ofNat 64 52) 52]))
          (callD (nm "htab_set") [lv (nm "ak"), .op .add [lv (nm "al_keys"),
            .panop .mul [lv (nm "i"), cw 52]], cw 1])
          (PA E (En.set (nm "i") (.val (.word x))) (addF S [Fct.bufok0 (ak + x * BitVec.ofNat 64 52) 52])) := by
        refine hn_hset (th := tHTh52) (n := 52) (m := 52) (kw := ak + x * BitVec.ofNat 64 52)
          (csOK_htab_set tHTh52 (by decide)) tab_htab_set_52 e_ak (Or.inl hoak) ?_ (Or.inr (by simp)) le_rfl
          (hgl_addF hGl (by simp))
        intro s hpa
        exact evI_add (evI_lv (hpa.2 _ _ e_al)) (evI_mul (evI_lv (hpa.2 _ _ e_i)) (evI_cw s 52))
      have h2 : HN (PA E (En.set (nm "i") (.val (.word x))) (addF S [Fct.bufok0 (ak + x * BitVec.ofNat 64 52) 52]))
          (.assign .local (nm "i") (.op .add [lv (nm "i"), cw 1]))
          (PA E (En.set (nm "i") (.val (.word (x + BitVec.ofNat 64 1))))
            (addF S [Fct.bufok0 (ak + x * BitVec.ofNat 64 52) 52])) := by
        refine hn_post (hassignS (w' := x + BitVec.ofNat 64 1) ?_) (fun t _ h => by rwa [env_set_set] at h)
        intro s hpa v hv
        exact evI_add (evI_lv (hpa.2 _ _ e_i)) (evI_cw s 1) v hv
      refine hn_post (hn_seq h1 h2) ?_
      intro t _ h
      exact pa_mono h (fun x v h => h) (fun f hf => Or.inl hf)
  refine Inv.CostP.pre (P := I)
    (AcceptedExactWhileCost.costP_while_exact (I := I) μ 51622202
      (fun s ⟨hcap, x, hx, hpa⟩ => ⟨hcap, x, hx, pa_decClock hpa⟩)
      (fun _ => rfl)
      (fun s hs ⟨⟨_, x, _, hpa⟩, _⟩ hg => by
        have e_ak : (En.set (nm "i") (.val (.word x))) (nm "ak") = some (.val (.word akw)) := by
          rw [env_set_ne _ _ (by decide)]; exact hak'
        exact costP_warmBody e_ak hoak (by decide) (fun _ _ h => ev_add_word h) s hs hpa hg)
      ?_ ?_ ?_ ?_) ?_
  · intro s hs ⟨⟨hcap, x, hx, hpa⟩, hc⟩ ht _
    have hlt := hlt_of s x hcap hx hpa hc
    obtain ⟨_, hpa'⟩ := hbody x hcap hlt s hs hpa ht
    exact ⟨hcap, x + 1, by rw [BitVec.toNat_add]; simp; omega, hpa'⟩
  · intro s _ ⟨hcap, x, _, hpa⟩ _
    simp [μ, hpa.2 _ _ (env_set_self _ _ _)]; omega
  · intro s _ ⟨hcap, x, hx, hpa⟩ hc
    have hlt := hlt_of s x hcap hx hpa hc
    simp [μ, hpa.2 _ _ (env_set_self _ _ _)]; omega
  · intro k s hs ⟨⟨hcap, x, hx, hpa⟩, hc, hk⟩ ht _
    have hlt := hlt_of s x hcap hx hpa hc
    obtain ⟨_, hpa'⟩ := hbody x hcap hlt s hs hpa ht
    have hi : s.locals.lookup (nm "i") = some (.val (.word x)) := hpa.2 _ _ (env_set_self _ _ _)
    have hi' : (evaluateHOLFiniteState s ptS200).2.locals.lookup (nm "i") = some (.val (.word (x + BitVec.ofNat 64 1))) :=
      hpa'.2 _ _ (env_set_self _ _ _)
    have hsucc : (x + BitVec.ofNat 64 1).toNat = x.toNat + 1 := bv_succ (by omega)
    have hk' : nkv.toNat - x.toNat = k := by simpa [μ, hi] using hk
    have hμ' : μ (evaluateHOLFiniteState s ptS200).2 = nkv.toNat - (x.toNat + 1) := by simp only [μ, hi', hsucc]
    rw [hμ']; omega
  · intro s _ hpa
    have hpaCopy := hpa
    obtain ⟨⟨_, _, _, _, _, hL⟩, -⟩ := hpaCopy
    have hbd : ak.toNat % 8 = 0 ∧ heapBase ≤ ak.toNat ∧ ak.toNat + akN nkv.toNat ≤ heapEnd := hL _ hpp
    have hak := akN_ge nkv.toNat
    have hhb : heapBase = 2701131776 := by unfold heapBase; norm_num
    have hhe : heapEnd = 2952790016 := by unfold heapEnd; norm_num
    exact ⟨by omega, 0, by simp, hpa⟩

#print axioms costP_warmPre
#print axioms costP_warmAddr
#print axioms costP_warmKey

end InitECandidate.Solver.MemSafe.PtC
