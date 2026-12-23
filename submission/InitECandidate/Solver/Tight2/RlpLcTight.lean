import InitECandidate.Solver.Rlp.LcFast

/-!
# Tight `rlp_list_count` (`Tight2/RlpLcTight.lean`): `8 * Hspan + 24`

Tightens `Rlp.LcFast` by noting that on returning executions (no `rlp_fail`/`trap_with` exception):
1. `scratch_alloc` takes `.skip` on both `trapIf` guards and costs **`0` ticks**.
2. `rlp_read_length(P, N)` takes `.skip` on `rrlHead`, runs `N.toNat` loop iterations (`N.toNat` ticks),
   and domain-checks every byte `P + j` (`j < N.toNat`), proving `Hit guestCtx.memaddrs (P + j)`.
3. `rlp_item_header(P, L)` takes `.skip` on all `rlp_fail` guards:
   - Short items (`b < 184 ∨ 192 ≤ b ≤ 247`): **`0` ticks**, `k = 1` hit (`P`).
   - Long items (`184 ≤ b ≤ 191 ∨ 248 ≤ b ≤ 255`, `ll ∈ [1, 8]`): **`1 + ll` ticks**, `k = 1 + ll` hits
     (`P, P + 1, ..., P + ll`), and header length `a = 1 + ll`.
4. With `rvMuW 4` (`rviW = 4`), every continuing iteration of `_rlp_validate_items_body` pays
   `≤ (if k = 1 then 2 else k + 2)` body ticks (`+ 1` loop tick) and drops `4 * cnt` by `≥ 4 * k`
   while raising `depth` by `≤ 1` (`3 + 1 ≤ 4 * 1` and `k + 3 + 1 ≤ 4 * k` for `k ≥ 2`).
5. Result-split `rlp_item_total(P, L)` costs `≤ 4 * g + 2` (returning) / `≤ 4 * g + 22` (non-returning),
   so `rlp_list_count(P, L)` under `L ≤ Hspan` costs **`8 * Hspan + 24 = 2,013,265,944`**
   (down from `5,788,139,542`, a **`2.875×` drop** — and sharp on consecutive `0xc0` empty lists!).
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Tight2
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Rlp
open InitECandidate.Solver.Rlp.LcFast

variable {σ : Type}

/-! ## 1. Zero-tick returning guard lemmas (`trap_with`, `rlp_fail`) -/

/-- If `f` never returns (`FunRet ... (fun _ _ => False)`), then `ite c (callD f args) .skip`
completes normally (`r = none`) ONLY via `.skip` (`0` ticks, same state, `c` evaluates to `0`). -/
private theorem eval_guard_none {f : MlS} {c : ExpHOL 64} {args : List (ExpHOL 64)}
    (hf : FunRet σ guestCtx f (fun _ _ => False))
    {s t : PanSemStateFiniteExact 64 σ} (hs : InCtx s guestCtx)
    (hev : evaluateHOLFiniteState s (.ite c (callD f args) .skip) = (none, t)) :
    t = s ∧ ev s c = some (.val (.word 0)) := by
  have h1 := hoare_guard (c := c) (args := args) (P := fun u => u = s) hf s hs rfl
    (by change Tracked (evaluateHOLFiniteState s (.ite c (callD f args) .skip)).1; rw [hev]; trivial)
  change (evaluateHOLFiniteState s (.ite c (callD f args) .skip)).1 = none ∧
    (evaluateHOLFiniteState s (.ite c (callD f args) .skip)).2 = s ∧
    ev (evaluateHOLFiniteState s (.ite c (callD f args) .skip)).2 c = some (.val (.word 0)) at h1
  rw [hev] at h1
  exact ⟨h1.2.1, h1.2.1 ▸ h1.2.2⟩

/-- Sequencing a never-returning guard before `k`: if `seq (ite c (callD f args) .skip) k`
returns `v`, then `k` started at `s` (0 ticks spent in the guard!) and returned `v`, with `c = 0`. -/
private theorem eval_guard_seq_ret {f : MlS} {c : ExpHOL 64} {args : List (ExpHOL 64)} {k : ProgHOL 64}
    (hf : FunRet σ guestCtx f (fun _ _ => False))
    {s t : PanSemStateFiniteExact 64 σ} {v : ValueHOL 64} (hs : InCtx s guestCtx)
    (hev : evaluateHOLFiniteState s (.seq (.ite c (callD f args) .skip) k) = (some (.returned v), t)) :
    ev s c = some (.val (.word 0)) ∧ evaluateHOLFiniteState s k = (some (.returned v), t) := by
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq _ k)] at hev
  dsimp only at hev
  cases hg : evaluateHOLFiniteState s (.ite c (callD f args) .skip) with
  | mk r1 t1 =>
    rw [hg] at hev; dsimp only at hev
    cases r1 with
    | none =>
      obtain ⟨rfl, hc0⟩ := eval_guard_none hf hs hg
      exact ⟨hc0, hev⟩
    | some r =>
      simp only [Prod.mk.injEq] at hev
      obtain ⟨hr, _⟩ := hev; cases hr
      exfalso
      have hne : (evaluateHOLFiniteState s (.ite c (callD f args) .skip)).1 ≠ some (.returned v) := by
        have h2 := hoare_ite (c := c) (a := callD f args) (b := .skip)
          (P := fun _ => True) (Q := fun r _ => r ≠ some (.returned v))
          (hoare_callD (funSpec_of_funRet hf) fun _ _ _ _ _ _ w _ hR _ => (hR w rfl).elim)
          (hoare_skip fun _ _ _ h => by cases h) s hs trivial (by rw [hg]; trivial)
        exact h2
      rw [hg] at hne; exact hne rfl

/-! ## 2. Returning `scratch_alloc` costs `0` ticks -/

theorem scratch_alloc_ret0 :
    ∀ vs body callee rs, lookupCodeHOLFinite guestCtx.code.lookup (nm "scratch_alloc") vs = some (body, callee, rs) →
      ∀ s : PanSemStateFiniteExact 64 σ, InCtx s guestCtx → s.locals = callee →
        ∀ v, (evaluateHOLFiniteState s body).1 = some (.returned v) →
          s.clock ≤ (evaluateHOLFiniteState s body).2.clock := by
  intro vs body callee rs hl s hs _ v hv
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -⟩ := lookupCode_one code_scratch_alloc hl
  cases hev : evaluateHOLFiniteState s allocBody with
  | mk r t =>
    rw [hev] at hv; dsimp only at hv ⊢; subst hv
    unfold allocBody at hev
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.dec _ _ _ _)] at hev
    dsimp only at hev
    split at hev
    · cases hev
    · rename_i vp hvp
      split at hev
      · rename_i hsh1
        set s1 := setVarHOLFinite (nm "p") vp s
        cases hsub : evaluateHOLFiniteState s1 (.seq (trapIf _) _) with
        | mk r1 t1 =>
          rw [hsub] at hev; simp only [Prod.mk.injEq] at hev
          obtain ⟨rfl, rfl⟩ := hev
          unfold trapIf at hsub
          have ⟨_, h2⟩ := eval_guard_seq_ret (funRet_trap_with guestCtx_code) (s := s1) hs hsub
          rw [evaluateHOLFiniteState_eq_evaluate_def s1 (.dec _ _ _ _)] at h2
          dsimp only at h2
          split at h2
          · cases h2
          · rename_i vq hvq
            split at h2
            · set s2 := setVarHOLFinite (nm "q") vq s1
              cases hsub2 : evaluateHOLFiniteState s2 (.seq (.ite _ (callD (nm "trap_with") [cw 7]) .skip) _) with
              | mk r2 t2 =>
                rw [hsub2] at h2; simp only [Prod.mk.injEq] at h2
                obtain ⟨rfl, rfl⟩ := h2
                have ⟨_, h3⟩ := eval_guard_seq_ret (funRet_trap_with guestCtx_code) (s := s2) hs hsub2
                have hc0 : Cost σ guestCtx (.seq (.assign .global (nm "scratch_ptr") (lv (nm "q"))) (.return (lv (nm "q")))) 0 :=
                  (cost_seq (cost_assign _ _ _) (cost_return _)).mono (by omega)
                have hclk := (hc0 s2 hs (by rw [h3]; simp [Good])).1
                rw [h3] at hclk; exact hclk
            · cases h2
      · cases hev

/-! ## 3. Returning `rlp_read_length(P, N)` (`N ≤ 8`): `≤ N` ticks AND `N` hits -/

private theorem rrl_while_ret_cost_hits {P N : BitVec 64} (hN8 : N.toNat ≤ 8) :
    ∀ k (s : PanSemStateFiniteExact 64 σ) (I : BitVec 64),
      InCtx s guestCtx →
      s.locals.lookup (nm "p") = some (.val (.word P)) →
      s.locals.lookup (nm "n") = some (.val (.word N)) →
      s.locals.lookup (nm "i") = some (.val (.word I)) →
      I.toNat ≤ N.toNat →
      N.toNat - I.toNat = k →
      (evaluateHOLFiniteState s (.while rrlC rrlLB)).1 = none →
      s.clock ≤ (evaluateHOLFiniteState s (.while rrlC rrlLB)).2.clock + k ∧
      (∀ j, I.toNat ≤ j → j < N.toNat → Hit guestCtx.memaddrs (P + BitVec.ofNat 64 j)) := by
  intro k
  induction k with
  | zero =>
    intro s I hs hp hn hi hIN hk hnone
    have hEq : I = N := BitVec.eq_of_toNat_eq (by omega)
    subst hEq
    refine ⟨?_, fun j h1 h2 => by omega⟩
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.while rrlC rrlLB)]
    dsimp only [evalHOLFinite]
    have hcmp : @evalHOLExact 64 σ _ s.toExact (fun a => Classical.propDecidable (s.memaddrs a)) rrlC =
        some (.val (.word 0)) := by
      change ev s (.cmp .lower (lv (nm "i")) (lv (nm "n"))) = _; rw [ev_cmp (ev_lw hi) (ev_lw hn)]; simp [wordCmpHOL]
    rw [hcmp]; simp
  | succ k ih =>
    intro s I hs hp hn hi hIN hk hnone
    have hIlt : I.toNat < N.toNat := by omega
    cases hev : evaluateHOLFiniteState s (.while rrlC rrlLB) with
    | mk r t =>
      rw [hev] at hnone; dsimp only at hnone ⊢; subst hnone
      rw [evaluateHOLFiniteState_eq_evaluate_def s (.while rrlC rrlLB)] at hev
      dsimp only [evalHOLFinite] at hev
      have hcmp : @evalHOLExact 64 σ _ s.toExact (fun a => Classical.propDecidable (s.memaddrs a)) rrlC =
          some (.val (.word 1)) := by
        change ev s (.cmp .lower (lv (nm "i")) (lv (nm "n"))) = _; rw [ev_cmp (ev_lw hi) (ev_lw hn)]
        simp [wordCmpHOL, BitVec.lt_def, hIlt]
      rw [hcmp] at hev
      dsimp only at hev
      rw [if_pos (by decide)] at hev
      by_cases hclk0 : s.clock = 0
      · rw [if_pos hclk0] at hev; cases hev
      · rw [if_neg hclk0] at hev
        set s0 := decClockHOLFinite s
        have hs0_clk : s0.clock + 1 = s.clock := by simp [s0, decClockHOLFinite]; omega
        cases hb : evaluateHOLFiniteState s0 rrlLB with
        | mk rb tb =>
          rw [hb] at hev
          -- `rrlLB` is `v = (v << 8) | ld8(p + i); i = i + 1` (0 ticks, no break/continue!)
          have hlb_cost : Cost σ guestCtx rrlLB 0 :=
            (cost_seq (cost_assign _ _ _) (cost_assign _ _ _)).mono (by omega)
          cases rb with
          | none =>
            dsimp only at hev
            have hc_b := (hlb_cost s0 hs (by rw [hb]; simp [Good])).1
            rw [hb] at hc_b; dsimp only at hc_b
            -- Extract `Hit guestCtx.memaddrs (P + I)` and updated locals from `hb`!
            unfold rrlLB rrlBody at hb
            rw [evaluateHOLFiniteState_eq_evaluate_def s0 (.seq _ _)] at hb
            dsimp only at hb
            cases ha1 : evaluateHOLFiniteState s0 (.assign .local (nm "v") _) with
            | mk ra1 ta1 =>
              rw [ha1] at hb; dsimp only at hb
              cases ra1 with
              | some _ => cases hb
              | none =>
                rw [evaluateHOLFiniteState_eq_evaluate_def s0 (.assign .local (nm "v") _)] at ha1
                dsimp only [evalHOLFinite] at ha1
                split at ha1
                · cases ha1
                · rename_i vv hvv
                  split at ha1
                  · simp only [Prod.mk.injEq] at ha1; obtain ⟨-, rfl⟩ := ha1
                    -- From `hvv`: `ev s0 (.op .or [..., .loadByte (.op .add [p, i])]) = some vv`
                    have hvv' : ev s0 (.op .or [.shift .lsl (.var .local (nm "v")) (cw 8),
                        .loadByte (.op .add [.var .local (nm "p"), .var .local (nm "i")])]) = some vv := hvv
                    obtain ⟨_, _, _, hld, _⟩ := Spec.Inv.ev_op2_inv hvv'
                    obtain ⟨waddr, hwaddr, hhitI⟩ := ev_loadByte_hit hld
                    change ev s0 (.op .add [lv (nm "p"), lv (nm "i")]) = _ at hwaddr
                    rw [ev_add2 (s := s0) (ev_lw (s := s0) hp) (ev_lw (s := s0) hi)] at hwaddr; cases hwaddr
                    have hhitI' : Hit guestCtx.memaddrs (P + BitVec.ofNat 64 I.toNat) := by
                      rw [← hs.2.1]; change Hit s.memaddrs (P + I) at hhitI; simpa [BitVec.ofNat_toNat] using hhitI
                    -- Second assign: `i = i + 1`
                    have hb' : evaluateHOLFiniteState (setVarHOLFinite (nm "v") vv s0)
                        (.assign .local (nm "i") (.op .add [.var .local (nm "i"), cw 1])) = (none, tb) := hb
                    rw [evaluateHOLFiniteState_eq_evaluate_def _ (.assign .local (nm "i") _)] at hb'
                    dsimp only [evalHOLFinite] at hb'
                    have hp1 : (setVarHOLFinite (nm "v") vv s0).locals.lookup (nm "p") = some (.val (.word P)) := by
                      rw [lk_set_ne _ _ (by decide)]; exact hp
                    have hn1 : (setVarHOLFinite (nm "v") vv s0).locals.lookup (nm "n") = some (.val (.word N)) := by
                      rw [lk_set_ne _ _ (by decide)]; exact hn
                    have hi1 : (setVarHOLFinite (nm "v") vv s0).locals.lookup (nm "i") = some (.val (.word I)) := by
                      rw [lk_set_ne _ _ (by decide)]; exact hi
                    have hadd : @evalHOLExact 64 σ _ (setVarHOLFinite (nm "v") vv s0).toExact
                        (fun a => Classical.propDecidable ((setVarHOLFinite (nm "v") vv s0).memaddrs a))
                        (.op .add [.var .local (nm "i"), cw 1]) = some (.val (.word (I + BitVec.ofNat 64 1))) :=
                      ev_add2 (ev_lw hi1) (ev_cw _ 1)
                    rw [hadd] at hb'; dsimp only at hb'
                    split at hb'
                    · simp only [Prod.mk.injEq] at hb'; obtain ⟨-, rfl⟩ := hb'
                      dsimp only [setKvarHOLFinite] at hev hc_b
                      have hI1 : (I + BitVec.ofNat 64 1).toNat = I.toNat + 1 := by
                        rw [BitVec.toNat_add, BitVec.toNat_ofNat]; simp; omega
                      have hih := ih (setVarHOLFinite (nm "i") (.val (.word (I + BitVec.ofNat 64 1)))
                          (setVarHOLFinite (nm "v") vv s0)) (I + BitVec.ofNat 64 1) hs
                        (by rw [lk_set_ne _ _ (by decide)]; exact hp1)
                        (by rw [lk_set_ne _ _ (by decide)]; exact hn1)
                        (lk_set_self _ _ _) (by omega) (by omega) (by rw [hev])
                      rw [hev] at hih; dsimp only at hih
                      refine ⟨by dsimp only [setVarHOLFinite] at hc_b hih; omega, fun j hj1 hj2 => ?_⟩
                      by_cases hjI : j = I.toNat
                      · subst hjI; exact hhitI'
                      · exact hih.2 j (by omega) hj2
                    · cases hb'
                  · cases ha1
          | some r' =>
            cases r' with
            | «continue» =>
              exfalso; exact noContB_sound rrlLB (by decide_cbv) s0 (by rw [hb])
            | «break» =>
              exfalso
              have : (evaluateHOLFiniteState s0 rrlLB).1 ≠ some .break := by
                unfold rrlLB rrlBody
                exact InitECandidate.Solver.Copy.nb_seq (InitECandidate.Solver.Copy.nb_assign _ _)
                  (InitECandidate.Solver.Copy.nb_assign _ _) s0
              exact this (by rw [hb])
            | _ => cases hev

theorem rrl_ret_cost_hits {P N : BitVec 64} (hN8 : N.toNat ≤ 8) :
    ∀ vs body callee rs, lookupCodeHOLFinite guestCtx.code.lookup (nm "rlp_read_length") vs = some (body, callee, rs) →
      ∀ s : PanSemStateFiniteExact 64 σ, InCtx s guestCtx → s.locals = callee →
        vs = [.val (.word P), .val (.word N)] →
        ∀ v, (evaluateHOLFiniteState s body).1 = some (.returned v) →
          s.clock ≤ (evaluateHOLFiniteState s body).2.clock + N.toNat ∧
          (∀ j, j < N.toNat → Hit guestCtx.memaddrs (P + BitVec.ofNat 64 j)) := by
  intro vs body callee rs hl s hs hloc hvs v hv
  subst hvs; rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, hAB, -, -, hA, hB⟩ :=
    lookupCode_two InitECandidate.Solver.Spec.Mpt.Leaves.code_rlp_read_length (by decide) hl
  simp only [List.cons.injEq, and_true] at hAB; obtain ⟨rfl, rfl⟩ := hAB
  rw [eRrl, eBody] at hv ⊢
  cases hev : evaluateHOLFiniteState s (.seq rrlHead (.dec (nm "v") .one (cw 0) (.dec (nm "i") .one (cw 0)
      (.seq (.while rrlC rrlLB) (.return (.var .local (nm "v"))))))) with
  | mk r t =>
    rw [hev] at hv; dsimp only at hv ⊢; subst hv
    have ⟨_, h1⟩ := eval_guard_seq_ret (funRet_rlp_fail guestCtx_code) hs hev
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.dec (nm "v") _ _ _)] at h1
    dsimp only [evalHOLFinite] at h1
    have hcw0 : @evalHOLExact 64 σ _ s.toExact (fun a => Classical.propDecidable (s.memaddrs a)) (cw 0) =
        some (.val (.word 0)) := ev_cw s 0
    rw [hcw0] at h1; simp only [shapeOfHOLExact, shapeEqHOL, ↓reduceIte] at h1
    set s1 := setVarHOLFinite (nm "v") (.val (.word 0)) s
    cases hd1 : evaluateHOLFiniteState s1 (.dec (nm "i") .one (cw 0) (.seq (.while rrlC rrlLB) (.return (.var .local (nm "v"))))) with
    | mk r1 t1 =>
      rw [hd1] at h1; simp only [Prod.mk.injEq] at h1; obtain ⟨rfl, rfl⟩ := h1
      rw [evaluateHOLFiniteState_eq_evaluate_def s1 (.dec (nm "i") _ _ _)] at hd1
      dsimp only [evalHOLFinite] at hd1
      have hcw0' : @evalHOLExact 64 σ _ s1.toExact (fun a => Classical.propDecidable (s1.memaddrs a)) (cw 0) =
          some (.val (.word 0)) := ev_cw s1 0
      rw [hcw0'] at hd1; simp only [shapeOfHOLExact, shapeEqHOL, ↓reduceIte] at hd1
      set s2 := setVarHOLFinite (nm "i") (.val (.word 0)) s1
      cases hd2 : evaluateHOLFiniteState s2 (.seq (.while rrlC rrlLB) (.return (.var .local (nm "v")))) with
      | mk r2 t2 =>
        rw [hd2] at hd1; simp only [Prod.mk.injEq] at hd1; obtain ⟨rfl, rfl⟩ := hd1
        rw [evaluateHOLFiniteState_eq_evaluate_def s2 (.seq _ _)] at hd2; dsimp only at hd2
        cases hw : evaluateHOLFiniteState s2 (.while rrlC rrlLB) with
        | mk rw' tw' =>
          rw [hw] at hd2; dsimp only at hd2
          cases rw' with
          | none =>
            dsimp only at hd2
            have hret0 : Cost σ guestCtx (.return (.var .local (nm "v"))) 0 := cost_return _
            have htw_ctx : InCtx tw' guestCtx := by have := inCtx_eval (s := s2) hs (.while rrlC rrlLB); rw [hw] at this; exact this
            have hcr := (hret0 tw' htw_ctx (by rw [hd2]; simp [Good])).1
            rw [hd2] at hcr; dsimp only at hcr
            have hlp := rrl_while_ret_cost_hits (P := P) (N := N) hN8 N.toNat s2 0 hs
              (by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), hloc]; exact hA)
              (by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), hloc]; exact hB)
              (lk_set_self _ _ _) (Nat.zero_le _) (by simp) (by rw [hw])
            rw [hw] at hlp; dsimp only at hlp
            exact ⟨by dsimp only [s2, s1, setVarHOLFinite] at hlp hcr ⊢; omega,
              fun j hj => hlp.2 j (Nat.zero_le _) hj⟩
          | some r' =>
            cases hd2
            exfalso
            -- `rrlLB` never returns, so `while rrlC rrlLB` cannot return!
            have hnr : ∀ (u : PanSemStateFiniteExact 64 σ) v', (evaluateHOLFiniteState u rrlLB).1 ≠ some (.returned v') := by
              intro u v' h
              unfold rrlLB rrlBody at h
              rw [evaluateHOLFiniteState_eq_evaluate_def u (.seq _ _)] at h; dsimp only at h
              cases ha : evaluateHOLFiniteState u (.assign .local (nm "v") _) with
              | mk ra ta =>
                rw [ha] at h; dsimp only at h
                cases ra with
                | none =>
                  rw [evaluateHOLFiniteState_eq_evaluate_def ta (.assign .local (nm "i") _)] at h; dsimp only at h
                  split at h; · cases h
                  · split at h <;> cases h
                | some _ =>
                  rw [evaluateHOLFiniteState_eq_evaluate_def u (.assign .local (nm "v") _)] at ha; dsimp only at ha
                  split at ha
                  · cases ha; cases h
                  · split at ha
                    · cases ha
                    · cases ha; cases h
            have hwhile_nr : ∀ n (u : PanSemStateFiniteExact 64 σ) v',
                u.clock < n → (evaluateHOLFiniteState u (.while rrlC rrlLB)).1 ≠ some (.returned v') := by
              intro n; induction n with
              | zero => intro _ _ _ h; omega
              | succ n ih =>
                intro u v' hclk h
                rw [evaluateHOLFiniteState_eq_evaluate_def u (.while rrlC rrlLB)] at h; dsimp only at h
                split at h
                · split at h
                  · split at h
                    · cases h
                    · cases hb' : (evaluateHOLFiniteState (decClockHOLFinite u) rrlLB).1 with
                      | none =>
                        rw [hb'] at h; dsimp only at h
                        have hle := evaluateHOLFiniteState_clock_le (decClockHOLFinite u) rrlLB
                        have hdc : (decClockHOLFinite u).clock < u.clock := by simp [decClockHOLFinite]; omega
                        exact ih _ v' (by omega) h
                      | some r0 =>
                        rw [hb'] at h
                        cases r0 with
                        | «continue» =>
                          dsimp only at h
                          have hle := evaluateHOLFiniteState_clock_le (decClockHOLFinite u) rrlLB
                          have hdc : (decClockHOLFinite u).clock < u.clock := by simp [decClockHOLFinite]; omega
                          exact ih _ v' (by omega) h
                        | «break» => cases h
                        | returned w => exact hnr _ w hb'
                        | _ => cases h
                  · cases h
                · cases h
            exact hwhile_nr (s2.clock + 1) s2 v (Nat.lt_succ_self _) (by rw [hw])

/-! ## 4. Returning `rlp_item_header(P, L)`: exact cost vs. hits -/

/-- On a returning `ite c a .skip; k` where `endsRet a = true`: either `c ≠ 0` and `a` returned `v`,
or `c = 0` and `k` returned `v`. -/
private theorem eval_iteRet_seq_ret {c : ExpHOL 64} {a k : ProgHOL 64} (ha : endsRet a = true)
    {s t : PanSemStateFiniteExact 64 σ} {v : ValueHOL 64} (hs : InCtx s guestCtx)
    (hev : evaluateHOLFiniteState s (.seq (.ite c a .skip) k) = (some (.returned v), t)) :
    (∃ w, ev s c = some (.val (.word w)) ∧ w ≠ 0 ∧ evaluateHOLFiniteState s a = (some (.returned v), t)) ∨
    (ev s c = some (.val (.word 0)) ∧ evaluateHOLFiniteState s k = (some (.returned v), t)) := by
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq _ k)] at hev; dsimp only at hev
  cases hi : evaluateHOLFiniteState s (.ite c a .skip) with
  | mk r1 t1 =>
    rw [hi] at hev; dsimp only at hev
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.ite c a .skip)] at hi; dsimp only [evalHOLFinite] at hi
    split at hi
    · rename_i w hw
      by_cases hw0 : w = 0
      · subst hw0
        rw [if_pos rfl, evaluateHOLFiniteState_skip] at hi
        simp only [Prod.mk.injEq] at hi; obtain ⟨rfl, rfl⟩ := hi
        exact Or.inr ⟨hw, hev⟩
      · rw [if_neg hw0] at hi
        cases r1 with
        | none =>
          exfalso
          have hne := endsRet_sound a (fun _ => True) ha s hs trivial (by rw [hi]; trivial)
          rw [hi] at hne; exact hne rfl
        | some r =>
          cases hev
          exact Or.inl ⟨w, hw, hw0, hi⟩
    · simp only [Prod.mk.injEq] at hi; obtain ⟨rfl, rfl⟩ := hi; cases hev

/-- Helper for the two long-header branches (`BR3` with `k = 183, kind = 0` and `BR5` with `k = 247, kind = 1`). -/
private theorem brOf_ret_cost_hits {base kind : Nat} {F K : ProgHOL 64}
    (hF : F = .ite (.cmp .lower (.op .sub [lv (nm "len"), cw 1]) (lv (nm "ll")))
      (.call (some (none, none)) (nm "rlp_fail") [cw 3]) .skip)
    (hK : K = .seq (.ite (.cmp .notLower (cw 55) (lv (nm "n")))
        (.call (some (none, none)) (nm "rlp_fail") [cw 5]) .skip)
      (.seq (.ite (.cmp .lower (.op .sub [.op .sub [lv (nm "len"), cw 1], lv (nm "ll")]) (lv (nm "n")))
        (.call (some (none, none)) (nm "rlp_fail") [cw 3]) .skip)
        (.return (.rstruct [.op .add [cw 1, lv (nm "ll")], lv (nm "n"), cw kind]))))
    {P B : BitVec 64} {s t : PanSemStateFiniteExact 64 σ} {v : ValueHOL 64}
    (hs : InCtx s guestCtx)
    (hp : s.locals.lookup (nm "p") = some (.val (.word P)))
    (hb : s.locals.lookup (nm "b") = some (.val (.word B)))
    (hll1 : 1 ≤ (B - BitVec.ofNat 64 base).toNat) (hll8 : (B - BitVec.ofNat 64 base).toNat ≤ 8)
    (hhit0 : Hit guestCtx.memaddrs P)
    (hev : evaluateHOLFiniteState s (brOf base F K) = (some (.returned v), t)) :
    let ll := (B - BitVec.ofNat 64 base).toNat
    s.clock ≤ t.clock + (1 + ll) ∧
    (∃ b : BitVec 64, v = .rStruct [.val (.word (BitVec.ofNat 64 (1 + ll))), .val (.word b), .val (.word (BitVec.ofNat 64 kind))]) ∧
    (∀ j, j < 1 + ll → Hit guestCtx.memaddrs (P + BitVec.ofNat 64 j)) := by
  intro ll
  unfold brOf at hev
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.dec (nm "ll") _ _ _)] at hev
  dsimp only [evalHOLFinite] at hev
  have hsub : @evalHOLExact 64 σ _ s.toExact (fun a => Classical.propDecidable (s.memaddrs a))
      (.op .sub [cb, cw base]) = some (.val (.word (B - BitVec.ofNat 64 base))) :=
    ev_sub2 (ev_lw hb) (ev_cw s base)
  rw [hsub] at hev; simp only [shapeOfHOLExact, shapeEqHOL, ↓reduceIte] at hev
  set s1 := setVarHOLFinite (nm "ll") (.val (.word (B - BitVec.ofNat 64 base))) s
  cases hseq : evaluateHOLFiniteState s1 (.seq F _) with
  | mk r1 t1 =>
    rw [hseq] at hev; simp only [Prod.mk.injEq] at hev; obtain ⟨rfl, rfl⟩ := hev
    rw [hF] at hseq
    change evaluateHOLFiniteState s1 (.seq (.ite _ (callD (nm "rlp_fail") [cw 3]) .skip) _) = _ at hseq
    have ⟨_, hdc⟩ := eval_guard_seq_ret (funRet_rlp_fail guestCtx_code) (s := s1) hs hseq
    rw [evaluateHOLFiniteState_eq_evaluate_def s1 (.decCall (nm "n") _ _ _ K)] at hdc
    dsimp only [evalListHOLFinite] at hdc
    have hp1 : s1.locals.lookup (nm "p") = some (.val (.word P)) := by rw [lk_set_ne _ _ (by decide)]; exact hp
    have hll_lk : s1.locals.lookup (nm "ll") = some (.val (.word (B - BitVec.ofNat 64 base))) := lk_set_self _ _ _
    have hevs : @evalListHOLExact 64 σ _ s1.toExact (fun a => Classical.propDecidable (s1.memaddrs a))
        [.op .add [.var .local (nm "p"), cw 1], .var .local (nm "ll")] =
        some [.val (.word (P + BitVec.ofNat 64 1)), .val (.word (B - BitVec.ofNat 64 base))] :=
      evs_cons (ev_add2 (ev_lw hp1) (ev_cw s1 1)) (evs_cons (ev_lw hll_lk) evs_nil)
    rw [hevs, show s1.code = guestCtx.code from hs.1] at hdc; dsimp only at hdc
    split at hdc
    · cases hdc
    · rename_i bdy cl rs' hlk
      split at hdc
      · cases hdc
      · rename_i hclk0
        set st0 := callEntryStateHOLFinite s1 cl
        have hst0_clk : st0.clock + 1 = s1.clock := by simp [st0, callEntryStateHOLFinite]; omega
        cases hcall : evaluateHOLFiniteState st0 bdy with
        | mk rc tc =>
          rw [hcall] at hdc
          cases rc with
          | none => cases hdc
          | some rc' =>
            cases rc' with
            | returned vn =>
              dsimp only at hdc
              split at hdc
              · rename_i hshn
                obtain ⟨N, rfl⟩ := val_of_shapeEq_one' ((Bool.and_eq_true _ _).mp hshn).1
                have hrrl := rrl_ret_cost_hits (P := P + BitVec.ofNat 64 1) (N := B - BitVec.ofNat 64 base) hll8
                  _ bdy cl rs' hlk st0 hs rfl rfl (.val (.word N)) (by rw [hcall])
                rw [hcall] at hrrl; dsimp only at hrrl
                set s2 := setVarHOLFinite (nm "n") (.val (.word N)) { tc with locals := s1.locals }
                have htc_ctx : InCtx tc guestCtx := by have := inCtx_eval (s := st0) hs bdy; rw [hcall] at this; exact this
                cases hk : evaluateHOLFiniteState s2 K with
                | mk rk tk =>
                  rw [hk] at hdc; simp only [Prod.mk.injEq] at hdc; obtain ⟨rfl, rfl⟩ := hdc
                  rw [hK] at hk
                  change evaluateHOLFiniteState s2 (.seq (.ite _ (callD (nm "rlp_fail") [cw 5]) .skip)
                    (.seq (.ite _ (callD (nm "rlp_fail") [cw 3]) .skip) _)) = _ at hk
                  have ⟨_, hk2⟩ := eval_guard_seq_ret (funRet_rlp_fail guestCtx_code) (s := s2) htc_ctx hk
                  have ⟨_, hk3⟩ := eval_guard_seq_ret (funRet_rlp_fail guestCtx_code) (s := s2) htc_ctx hk2
                  rw [evaluateHOLFiniteState_eq_evaluate_def s2 (.return _)] at hk3
                  dsimp only [evalHOLFinite] at hk3
                  have hll2 : s2.locals.lookup (nm "ll") = some (.val (.word (B - BitVec.ofNat 64 base))) := by
                    rw [lk_set_ne _ _ (by decide)]; exact hll_lk
                  have hn2 : s2.locals.lookup (nm "n") = some (.val (.word N)) := lk_set_self _ _ _
                  have hrv : @evalHOLExact 64 σ _ s2.toExact (fun a => Classical.propDecidable (s2.memaddrs a))
                      (.rstruct [.op .add [cw 1, lv (nm "ll")], lv (nm "n"), cw kind]) =
                      some (.rStruct [.val (.word (BitVec.ofNat 64 1 + (B - BitVec.ofNat 64 base))),
                        .val (.word N), .val (.word (BitVec.ofNat 64 kind))]) :=
                    ev_rstruct (evs_cons (ev_add2 (ev_cw s2 1) (ev_lw hll2))
                      (evs_cons (ev_lw hn2) (evs_cons (ev_cw s2 kind) evs_nil)))
                  rw [hrv] at hk3; dsimp only at hk3
                  split at hk3
                  · simp only [Prod.mk.injEq, Option.some.injEq, PanSemResultExact.returned.injEq] at hk3
                    obtain ⟨rfl, rfl⟩ := hk3
                    have h1ll : BitVec.ofNat 64 1 + (B - BitVec.ofNat 64 base) = BitVec.ofNat 64 (1 + ll) := by
                      apply BitVec.eq_of_toNat_eq
                      simp only [BitVec.toNat_add, BitVec.toNat_ofNat, ll]
                    refine ⟨by dsimp only [s2, s1, setVarHOLFinite, emptyLocalsHOLFinite] at hrrl hst0_clk ⊢; omega,
                      ⟨N, by rw [h1ll]⟩, fun j hj => ?_⟩
                    cases j with
                    | zero => simpa using hhit0
                    | succ j' =>
                      have h := hrrl.2 j' (by omega)
                      have heq : P + BitVec.ofNat 64 1 + BitVec.ofNat 64 j' = P + BitVec.ofNat 64 (j' + 1) := by
                        rw [BitVec.add_assoc]; congr 1; apply BitVec.eq_of_toNat_eq; simp; omega
                      rwa [heq] at h
                  · cases hk3
              · cases hdc
            | _ => cases hdc

/-- Returning `rlp_item_header(P, L)` costs `0` ticks for short items (`k = 1`) and `≤ k` ticks
for long items (`k = 1 + ll ∈ [2, 9]`), with `k` consecutive `Hit`s starting at `P`. -/
theorem hdr_ret_cost_hits :
    ∀ vs body callee rs, lookupCodeHOLFinite guestCtx.code.lookup (nm "rlp_item_header") vs = some (body, callee, rs) →
      ∀ s : PanSemStateFiniteExact 64 σ, InCtx s guestCtx → s.locals = callee →
        ∀ P L : BitVec 64, vs = [.val (.word P), .val (.word L)] →
          ∀ v, (evaluateHOLFiniteState s body).1 = some (.returned v) →
            ∃ a b c : BitVec 64, ∃ k : Nat,
              v = .rStruct [.val (.word a), .val (.word b), .val (.word c)] ∧
              1 ≤ a.toNat + b.toNat ∧ a.toNat + b.toNat ≤ L.toNat ∧
              (c ≠ 0 → 1 ≤ a.toNat) ∧
              1 ≤ k ∧ k ≤ 9 ∧ k ≤ a.toNat + b.toNat ∧ (c ≠ 0 → k ≤ a.toNat) ∧
              (∀ j, j < k → Hit guestCtx.memaddrs (P + BitVec.ofNat 64 j)) ∧
              s.clock ≤ (evaluateHOLFiniteState s body).2.clock + (if k = 1 then 0 else k) := by
  intro vs body callee rs hl s hs hloc P L hvs v hv
  subst hvs
  -- First get `HdrOk2 L v` and `Hit guestCtx.memaddrs P` from `funRet_rlp_item_header2`!
  have hret2 := funRet_rlp_item_header2 (σ := σ) (X := guestCtx) guestCtx_code
    _ body callee rs hl s hs hloc (by rw [hv]; trivial) v hv
  obtain ⟨P', L', heq, ⟨a, b, c, hv_eq, hab1, hab2, hca⟩, hhit0⟩ := hret2
  simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at heq
  obtain ⟨rfl, rfl⟩ := heq
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B', hAB, -, -, hA, hB'⟩ := lookupCode_two code_rlp_item_header (by decide) hl
  simp only [List.cons.injEq, and_true] at hAB; obtain ⟨rfl, rfl⟩ := hAB
  have hp : s.locals.lookup (nm "p") = some (.val (.word P)) := by rw [hloc]; exact hA
  rw [eHdr, eHBody] at hv ⊢
  cases hev : evaluateHOLFiniteState s (.seq ITE0 (.dec (nm "b") .one (.loadByte (.var .local (nm "p")))
      (.seq I1 (.seq I2 (.seq I3 (.seq I4 BR5)))))) with
  | mk r t =>
    rw [hev] at hv; dsimp only at hv ⊢; subst hv
    have ⟨_, h1⟩ := eval_guard_seq_ret (funRet_rlp_fail guestCtx_code) hs hev
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.dec (nm "b") _ _ _)] at h1
    dsimp only [evalHOLFinite] at h1
    split at h1
    · cases h1
    · rename_i vb hvb
      obtain ⟨_, -, byte, -, rfl⟩ := InitECandidate.Solver.Spec.Inv.ev_loadByte_inv hvb
      have h256 : (BitVec.ofNat 64 byte.toNat).toNat < 256 := by
        have := byte.toNat_lt; simp only [BitVec.toNat_ofNat]; omega
      generalize BitVec.ofNat 64 byte.toNat = B at h1 h256
      simp only [shapeOfHOLExact, shapeEqHOL, ↓reduceIte] at h1
      set s1 := setVarHOLFinite (nm "b") (.val (.word B)) s
      have hb1 : s1.locals.lookup (nm "b") = some (.val (.word B)) := lk_set_self _ _ _
      have hp1 : s1.locals.lookup (nm "p") = some (.val (.word P)) := by rw [lk_set_ne _ _ (by decide)]; exact hp
      cases hd1 : evaluateHOLFiniteState s1 (.seq I1 (.seq I2 (.seq I3 (.seq I4 BR5)))) with
      | mk r1 t1 =>
        rw [hd1] at h1; simp only [Prod.mk.injEq] at h1; obtain ⟨rfl, rfl⟩ := h1
        -- Branch 1: `I1` (`b < 128`) → `RT1` (0 ticks, `k = 1`)
        rw [eI1] at hd1
        rcases eval_iteRet_seq_ret (by decide_cbv) (s := s1) hs hd1 with ⟨_, _, _, hrt1⟩ | ⟨hc1, hd2⟩
        · have hc0 : Cost σ guestCtx RT1 0 := cost_return _
          have hclk := (hc0 s1 hs (by rw [hrt1]; simp [Good])).1
          rw [hrt1] at hclk; dsimp only [s1, setVarHOLFinite] at hclk
          exact ⟨a, b, c, 1, hv_eq, hab1, hab2, hca, le_rfl, by decide, hab1, hca,
            (fun j hj => by have hj0 : j = 0 := Nat.lt_one_iff.mp hj; subst hj0; simpa using hhit0),
            (by simp only [↓reduceIte, Nat.add_zero]; exact hclk)⟩
        -- Branch 2: `I2` (`b ≤ 183`) → `T2` (0 ticks on return, `k = 1`)
        rw [eI2] at hd2
        rcases eval_iteRet_seq_ret (by decide_cbv) (s := s1) hs hd2 with ⟨_, _, _, ht2⟩ | ⟨hc2, hd3⟩
        · unfold T2 thn I2 Rlp.hdrBody at ht2
          rw [evaluateHOLFiniteState_eq_evaluate_def s1 (.dec (nm "n") _ _ _)] at ht2; dsimp only at ht2
          split at ht2; · cases ht2
          · rename_i vn _; split at ht2
            · set s2 := setVarHOLFinite (nm "n") vn s1
              cases hs2 : evaluateHOLFiniteState s2 (.seq _ (.seq _ (.return _))) with
              | mk r2 t2 =>
                rw [hs2] at ht2; simp only [Prod.mk.injEq] at ht2; obtain ⟨rfl, rfl⟩ := ht2
                change evaluateHOLFiniteState s2 (.seq (.ite _ (callD (nm "rlp_fail") [cw 3]) .skip) _) = _ at hs2
                have ⟨_, hg2⟩ := eval_guard_seq_ret (funRet_rlp_fail guestCtx_code) (s := s2) hs hs2
                -- Second `if n == 1 { if ld8(p+1) < 128 { rlp_fail(4) } }` also takes 0 ticks on return!
                rw [evaluateHOLFiniteState_eq_evaluate_def s2 (.seq _ (.return _))] at hg2; dsimp only at hg2
                cases hi2 : evaluateHOLFiniteState s2 (.ite (.cmp .equal _ _) _ .skip) with
                | mk ri2 ti2 =>
                  rw [hi2] at hg2; dsimp only at hg2
                  cases ri2 with
                  | some _ =>
                    cases hg2
                    exfalso
                    have hne : (evaluateHOLFiniteState s2 (.ite (.cmp .equal (.var .local (nm "n")) (cw 1))
                        (.ite (.cmp .lower (.loadByte (.op .add [.var .local (nm "p"), cw 1])) (cw 128))
                          (callD (nm "rlp_fail") [cw 4]) .skip) .skip)).1 ≠ some (.returned v) :=
                      hoare_ite (P := fun _ => True) (Q := fun r _ => r ≠ some (.returned v))
                        (hoare_ite (hoare_callD (funSpec_of_funRet (funRet_rlp_fail guestCtx_code))
                          fun _ _ _ _ _ _ w _ hR _ => (hR w rfl).elim) (hoare_skip fun _ _ _ h => by cases h))
                        (hoare_skip fun _ _ _ h => by cases h) s2 hs trivial (by rw [hi2]; trivial)
                    exact hne (congrArg Prod.fst hi2)
                  | none =>
                    dsimp only at hg2
                    have hti2 : ti2.clock = s2.clock := by
                      rw [evaluateHOLFiniteState_eq_evaluate_def s2 (.ite _ _ .skip)] at hi2; dsimp only at hi2
                      split at hi2
                      · split at hi2
                        · rw [evaluateHOLFiniteState_skip] at hi2; simp only [Prod.mk.injEq] at hi2; rw [hi2.2]
                        · change evaluateHOLFiniteState s2 (.ite _ (callD (nm "rlp_fail") [cw 4]) .skip) = _ at hi2
                          obtain ⟨rfl, _⟩ := eval_guard_none (funRet_rlp_fail guestCtx_code) (s := s2) hs hi2; rfl
                      · simp only [Prod.mk.injEq] at hi2; rw [hi2.2]
                    have hc0 : Cost σ guestCtx (.return (.rstruct [cw 1, .var .local (nm "n"), cw 0])) 0 := cost_return _
                    have hti2_ctx : InCtx ti2 guestCtx := by
                      have := inCtx_eval (s := s2) hs (.ite (.cmp .equal (.var .local (nm "n")) (cw 1))
                        (.ite (.cmp .lower (.loadByte (.op .add [.var .local (nm "p"), cw 1])) (cw 128))
                          (.call (some (none, none)) (nm "rlp_fail") [cw 4]) .skip) .skip)
                      rw [hi2] at this; exact this
                    have hclk := (hc0 ti2 hti2_ctx (by rw [hg2]; simp [Good])).1
                    rw [hg2] at hclk; dsimp only [s2, s1, setVarHOLFinite] at hti2 hclk
                    exact ⟨a, b, c, 1, hv_eq, hab1, hab2, hca, le_rfl, by decide, hab1, hca,
                      (fun j hj => by have hj0 : j = 0 := Nat.lt_one_iff.mp hj; subst hj0; simpa using hhit0),
                      (by simp only [↓reduceIte, Nat.add_zero]; omega)⟩
            · cases ht2
        have h183 : 183 < B.toNat := by
          obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false hc2
          change ev s1 (lv (nm "b")) = _ at hy; rw [ev_cw] at hx; rw [ev_lw hb1] at hy; cases hx; cases hy
          simp only [wordCmpHOL, Bool.not_eq_false', decide_eq_true_eq, BitVec.lt_def, BitVec.toNat_ofNat] at hxy
          omega
        -- Branch 3: `I3` (`b ≤ 191`) → `BR3` (`ll = B - 183 ∈ [1, 8]`, `k = 1 + ll`, `c = 0`)
        rw [eI3] at hd3
        rcases eval_iteRet_seq_ret (by decide_cbv) (s := s1) hs hd3 with ⟨w3, hw3, hw30, hbr3⟩ | ⟨hc3, hd4⟩
        · have h191 : B.toNat ≤ 191 := by
            obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw3 hw30
            change ev s1 (lv (nm "b")) = _ at hy; rw [ev_cw] at hx; rw [ev_lw hb1] at hy; cases hx; cases hy
            simp only [wordCmpHOL, Bool.not_eq_true', decide_eq_false_iff_not, BitVec.lt_def, BitVec.toNat_ofNat] at hxy
            omega
          have hll1 : 1 ≤ (B - BitVec.ofNat 64 183).toNat := by
            rw [BitVec.toNat_sub_of_le (by rw [BitVec.le_def]; simp; omega)]; simp; omega
          have hll8 : (B - BitVec.ofNat 64 183).toNat ≤ 8 := by
            rw [BitVec.toNat_sub_of_le (by rw [BitVec.le_def]; simp; omega)]; simp; omega
          rw [eBR3] at hbr3
          obtain ⟨hclk, ⟨b', hv'⟩, hhits⟩ := brOf_ret_cost_hits (base := 183) (kind := 0)
            rfl rfl (s := s1) hs hp1 hb1 hll1 hll8 hhit0 hbr3
          rw [hv_eq] at hv'
          simp only [ValueHOL.rStruct.injEq, List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hv'
          obtain ⟨rfl, rfl, rfl⟩ := hv'
          set k := 1 + (B - BitVec.ofNat 64 183).toNat
          have ha_eq : (BitVec.ofNat 64 k).toNat = k := by simp [BitVec.toNat_ofNat]; omega
          refine ⟨BitVec.ofNat 64 k, b, 0, k, hv_eq, hab1, hab2, hca, by omega, by omega, by omega,
            fun h => absurd rfl h, hhits, ?_⟩
          rw [if_neg (by omega)]; exact hclk
        -- Branch 4: `I4` (`b ≤ 247`) → `T4` (0 ticks on return, `k = 1`)
        rw [eI4] at hd4
        rcases eval_iteRet_seq_ret (by decide_cbv) (s := s1) hs hd4 with ⟨_, _, _, ht4⟩ | ⟨hc4, hbr5⟩
        · unfold T4 thn I4 Rlp.hdrBody at ht4
          rw [evaluateHOLFiniteState_eq_evaluate_def s1 (.dec (nm "n") _ _ _)] at ht4; dsimp only at ht4
          split at ht4; · cases ht4
          · rename_i vn _; split at ht4
            · set s2 := setVarHOLFinite (nm "n") vn s1
              cases hs2 : evaluateHOLFiniteState s2 (.seq _ (.return _)) with
              | mk r2 t2 =>
                rw [hs2] at ht4; simp only [Prod.mk.injEq] at ht4; obtain ⟨rfl, rfl⟩ := ht4
                change evaluateHOLFiniteState s2 (.seq (.ite _ (callD (nm "rlp_fail") [cw 3]) .skip) _) = _ at hs2
                have ⟨_, hret⟩ := eval_guard_seq_ret (funRet_rlp_fail guestCtx_code) (s := s2) hs hs2
                have hc0 : Cost σ guestCtx (.return (.rstruct [cw 1, .var .local (nm "n"), cw 1])) 0 := cost_return _
                have hclk := (hc0 s2 hs (by rw [hret]; simp [Good])).1
                rw [hret] at hclk; dsimp only [s2, s1, setVarHOLFinite] at hclk
                exact ⟨a, b, c, 1, hv_eq, hab1, hab2, hca, le_rfl, by decide, hab1, hca,
                  (fun j hj => by have hj0 : j = 0 := Nat.lt_one_iff.mp hj; subst hj0; simpa using hhit0),
                  (by simp only [↓reduceIte, Nat.add_zero]; exact hclk)⟩
            · cases ht4
        -- Branch 5: `BR5` (`b > 247`) → `ll = B - 247 ∈ [1, 8]`, `k = 1 + ll`, `a = 1 + ll`
        have h247 : 247 < B.toNat := by
          obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false hc4
          change ev s1 (lv (nm "b")) = _ at hy; rw [ev_cw] at hx; rw [ev_lw hb1] at hy; cases hx; cases hy
          simp only [wordCmpHOL, Bool.not_eq_false', decide_eq_true_eq, BitVec.lt_def, BitVec.toNat_ofNat] at hxy
          omega
        have hll1 : 1 ≤ (B - BitVec.ofNat 64 247).toNat := by
          rw [BitVec.toNat_sub_of_le (by rw [BitVec.le_def]; simp; omega)]; simp; omega
        have hll8 : (B - BitVec.ofNat 64 247).toNat ≤ 8 := by
          rw [BitVec.toNat_sub_of_le (by rw [BitVec.le_def]; simp; omega)]; simp; omega
        rw [eBR5] at hbr5
        obtain ⟨hclk, ⟨b', hv'⟩, hhits⟩ := brOf_ret_cost_hits (base := 247) (kind := 1)
          rfl rfl (s := s1) hs hp1 hb1 hll1 hll8 hhit0 hbr5
        rw [hv_eq] at hv'
        simp only [ValueHOL.rStruct.injEq, List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hv'
        obtain ⟨rfl, rfl, rfl⟩ := hv'
        set k := 1 + (B - BitVec.ofNat 64 247).toNat
        have ha_eq : (BitVec.ofNat 64 k).toNat = k := by simp [BitVec.toNat_ofNat]; omega
        refine ⟨BitVec.ofNat 64 k, b, 1, k, hv_eq, hab1, hab2, hca, by omega, by omega, by omega,
          fun _ => by omega, hhits, ?_⟩
        rw [if_neg (by omega)]; exact hclk

/-! ## 5. Tight weighted loop (`rviWTight = 4`) and `rlp_list_count` (`8 * Hspan + 24`) -/

private theorem cnt_hits_ge {D : BitVec 64 → Prop} :
    ∀ k (Pos : BitVec 64), (∀ j, j < k → Hit D (Pos + BitVec.ofNat 64 j)) → k ≤ cnt D Pos k := by
  intro k
  induction k with
  | zero => intro _ _; exact Nat.zero_le _
  | succ k ih =>
    intro Pos hhits
    rw [show k + 1 = 1 + k by omega, cnt_add, cnt_one D Pos (by simpa using hhits 0 (by omega))]
    have hrest := ih (Pos + BitVec.ofNat 64 1) (fun j hj => by
      have h := hhits (j + 1) (by omega)
      have heq : Pos + BitVec.ofNat 64 1 + BitVec.ofNat 64 j = Pos + BitVec.ofNat 64 (j + 1) := by
        rw [BitVec.add_assoc]; congr 1; apply BitVec.eq_of_toNat_eq; simp; omega
      rwa [heq])
    omega

private theorem cnt_adv_k {D : BitVec 64 → Prop} {P Pos : BitVec 64} {Ln m k : Nat}
    (hkm : k ≤ m) (hle : off P Pos + m ≤ Ln)
    (hhits : ∀ j, j < k → Hit D (Pos + BitVec.ofNat 64 j)) :
    cnt D (Pos + BitVec.ofNat 64 m) (Ln - (off P Pos + m)) + k ≤ cnt D Pos (Ln - off P Pos) := by
  have he1 : Ln - off P Pos = m + (Ln - (off P Pos + m)) := by omega
  have he2 : m = k + (m - k) := by omega
  rw [he1, cnt_add]
  have hk := cnt_hits_ge k Pos hhits
  rw [he2, cnt_add]
  omega

private theorem cScrAlloc2' : CalleeCost σ guestCtx (nm "scratch_alloc") 2 :=
  InitECandidate.Solver.MemSafe.Wire.calleeCost_guest rfl
private theorem cScrMark0' : CalleeCost σ guestCtx (nm "scratch_mark") 0 :=
  InitECandidate.Solver.MemSafe.Wire.calleeCost_guest rfl
private theorem cScrRel0' : CalleeCost σ guestCtx (nm "scratch_release") 0 :=
  InitECandidate.Solver.MemSafe.Wire.calleeCost_guest rfl

/-- Continuing `rvItem` (`r = none ∨ r = some .continue`) at `Pos ≠ End` with `RvSt`:
extracts `k ∈ [1, 9]` such that `rvItem` costs `≤ (if k = 1 then 2 else k + 2)` ticks,
keeps `go`, drops `cnt` by `≥ k`, and raises `chainLen` by `≤ 1`. -/
private theorem rv_item_tight_step {P : BitVec 64} {Ln : Nat} (hLn : Ln ≤ 2 ^ 64)
    {Pos End Top Go : BitVec 64} {es : List (BitVec 64)}
    (s : PanSemStateFiniteExact 64 σ) (hs : InCtx s guestCtx)
    (hst : RvSt guestCtx.memaddrs P Ln s Pos End Top Go es) (hPE : Pos ≠ End)
    (hcont : (evaluateHOLFiniteState s rvItem).1 = none ∨ (evaluateHOLFiniteState s rvItem).1 = some .continue) :
    ∃ k : Nat, 1 ≤ k ∧ k ≤ 9 ∧
      s.clock ≤ (evaluateHOLFiniteState s rvItem).2.clock + (if k = 1 then 2 else k + 2) ∧
      (evaluateHOLFiniteState s rvItem).2.locals.lookup (nm "go") = some (.val (.word Go)) ∧
      cnt guestCtx.memaddrs (wl (evaluateHOLFiniteState s rvItem).2 (nm "pos"))
          (Ln - off P (wl (evaluateHOLFiniteState s rvItem).2 (nm "pos"))) + k ≤
        cnt guestCtx.memaddrs Pos (Ln - off P Pos) ∧
      chainLen (evaluateHOLFiniteState s rvItem).2.memory
          (wl (evaluateHOLFiniteState s rvItem).2 (nm "top")) (2 ^ 64) ≤ es.length + 1 := by
  have hhl := hst.1
  have hcore := hst.2
  cases hev_all : evaluateHOLFiniteState s rvItem with
  | mk r_all t_all =>
    rw [hev_all] at hcont; dsimp only at hcont ⊢
    have htr : Tracked r_all := by rcases hcont with rfl | rfl <;> trivial
    -- Step 1: unfold `decCall h := rlp_item_header(pos, end - pos)` in `rvItem`
    unfold rvItem at hev_all
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.decCall (nm "h") _ _ _ _)] at hev_all
    dsimp only [evalListHOLFinite] at hev_all
    have hevs0 : @evalListHOLExact 64 σ _ s.toExact (fun a => Classical.propDecidable (s.memaddrs a))
        [lv (nm "pos"), .op .sub [lv (nm "end"), lv (nm "pos")]] =
        some [.val (.word Pos), .val (.word (End - Pos))] :=
      evs_cons (ev_lw hhl.1) (evs_cons (ev_sub2 (ev_lw hhl.2.1) (ev_lw hhl.1)) evs_nil)
    rw [hevs0, hs.1] at hev_all; dsimp only at hev_all
    split at hev_all; · cases hev_all; rcases hcont with h | h <;> cases h
    rename_i bdy0 cl0 rs0 hlk0
    split at hev_all; · cases hev_all; rcases hcont with h | h <;> cases h
    rename_i hclk0
    set st0 := callEntryStateHOLFinite s cl0
    have hst0_clk : st0.clock + 1 = s.clock := by simp [st0, callEntryStateHOLFinite]; omega
    cases h0 : evaluateHOLFiniteState st0 bdy0 with
    | mk r0 t0 =>
      rw [h0] at hev_all
      cases r0 with
      | none => cases hev_all; rcases hcont with h | h <;> cases h
      | some r0' =>
        cases r0' with
        | returned v0 =>
          dsimp only at hev_all
          split at hev_all
          · rename_i hsh0
            obtain ⟨a, b, c, k, rfl, hab1, hab2, hca, hk1, hk9, hkab, hka, hhits, hhdr_clk⟩ :=
              hdr_ret_cost_hits _ bdy0 cl0 rs0 hlk0 st0 hs rfl Pos (End - Pos) rfl v0 (by rw [h0])
            rw [h0] at hhdr_clk; dsimp only at hhdr_clk
            -- Also get `hmem, hsp, hfp` from `funSpec_hdr`!
            have hsp0 := funSpec_hdr (σ := σ) (X := guestCtx) guestCtx_code _ bdy0 cl0 rs0 hlk0 st0 hs rfl (.returned _) (by rw [h0])
            rw [h0] at hsp0
            obtain ⟨_, hmem0, hsp_g, hfp_g⟩ := hsp0
            have hoff := hcore.2.1
            rw [sub_toNat_off hoff] at hab2
            have hle : off P Pos + (a.toNat + b.toNat) ≤ off P End := by omega
            have hEndLn : off P End ≤ Ln := by
              obtain ⟨⟨SP, F, hch, _⟩, _, _⟩ := id hcore
              exact rchain_off_le es Top End hch
            -- Reuse `rv_item_delta`-style proof for `go`, `chainLen`, and get `pos` advance `≥ k`!
            have ht0_ctx : InCtx t0 guestCtx := by have := inCtx_eval (s := st0) hs bdy0; rw [h0] at this; exact this
            set s1 := setVarHOLFinite (nm "h") (.rStruct [.val (.word a), .val (.word b), .val (.word c)]) { t0 with locals := s.locals }
            cases htail : evaluateHOLFiniteState s1 (.dec (nm "payload") _ _ _) with
            | mk rt tt =>
              rw [htail] at hev_all; simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all
              -- Unfold `dec payload = pos + h.0` and `dec after = payload + h.1`
              rw [evaluateHOLFiniteState_eq_evaluate_def s1 (.dec (nm "payload") _ _ _)] at htail; dsimp only [evalHOLFinite] at htail
              have hpos1 : s1.locals.lookup (nm "pos") = some (.val (.word Pos)) := by rw [lk_set_ne _ _ (by decide)]; exact hhl.1
              have hh1 : s1.locals.lookup (nm "h") = some (.rStruct [.val (.word a), .val (.word b), .val (.word c)]) := lk_set_self _ _ _
              have hpl_ev : @evalHOLExact 64 σ _ s1.toExact (fun a => Classical.propDecidable (s1.memaddrs a))
                  (.op .add [lv (nm "pos"), .rfield 0 (lv (nm "h"))]) = some (.val (.word (Pos + a))) :=
                ev_add2 (ev_lw hpos1) (ev_rfield (by rw [ev_lv]; exact hh1) 0)
              rw [hpl_ev] at htail; simp only [shapeOfHOLExact, shapeEqHOL, ↓reduceIte] at htail
              set s2 := setVarHOLFinite (nm "payload") (.val (.word (Pos + a))) s1
              cases htail2 : evaluateHOLFiniteState s2 (.dec (nm "after") _ _ _) with
              | mk rt2 tt2 =>
                rw [htail2] at htail; simp only [Prod.mk.injEq] at htail; obtain ⟨rfl, rfl⟩ := htail
                rw [evaluateHOLFiniteState_eq_evaluate_def s2 (.dec (nm "after") _ _ _)] at htail2; dsimp only [evalHOLFinite] at htail2
                have hpl2 : s2.locals.lookup (nm "payload") = some (.val (.word (Pos + a))) := lk_set_self _ _ _
                have hh2 : s2.locals.lookup (nm "h") = some (.rStruct [.val (.word a), .val (.word b), .val (.word c)]) := by
                  rw [lk_set_ne _ _ (by decide)]; exact hh1
                have haf_ev : @evalHOLExact 64 σ _ s2.toExact (fun a => Classical.propDecidable (s2.memaddrs a))
                    (.op .add [lv (nm "payload"), .rfield 1 (lv (nm "h"))]) = some (.val (.word (Pos + a + b))) :=
                  ev_add2 (ev_lw hpl2) (ev_rfield (by rw [ev_lv]; exact hh2) 1)
                rw [haf_ev] at htail2; simp only [shapeOfHOLExact, shapeEqHOL, ↓reduceIte] at htail2
                set s3 := setVarHOLFinite (nm "after") (.val (.word (Pos + a + b))) s2
                cases htail3 : evaluateHOLFiniteState s3 (.ite (.cmp .notEqual (.rfield 2 (lv (nm "h"))) (cw 0)) _ _) with
                | mk rt3 tt3 =>
                  rw [htail3] at htail2; simp only [Prod.mk.injEq] at htail2; obtain ⟨rfl, rfl⟩ := htail2
                  -- Evaluate `ite (h.2 != 0)`
                  rw [evaluateHOLFiniteState_eq_evaluate_def s3 (.ite _ _ _)] at htail3; dsimp only [evalHOLFinite] at htail3
                  have hh3 : s3.locals.lookup (nm "h") = some (.rStruct [.val (.word a), .val (.word b), .val (.word c)]) := by
                    rw [lk_set_ne _ _ (by decide)]; exact hh2
                  have hcmp : @evalHOLExact 64 σ _ s3.toExact (fun a => Classical.propDecidable (s3.memaddrs a))
                      (.cmp .notEqual (.rfield 2 (lv (nm "h"))) (cw 0)) =
                      some (.val (.word (if wordCmpHOL .notEqual c (BitVec.ofNat 64 0) then 1 else 0))) :=
                    ev_cmp (ev_rfield (by rw [ev_lv]; exact hh3) 2) (ev_cw s3 0)
                  rw [hcmp] at htail3
                  -- We can get `go` and `chainLen` directly from `rv_item_delta`? Better: compute `pos`, `go`, `chainLen`, `clock` directly!
                  have hPos' : Pos + a + b = Pos + BitVec.ofNat 64 (a.toNat + b.toNat) := by
                    rw [ofNat_toNat_add, BitVec.add_assoc]
                  by_cases hc0 : c = 0
                  · -- String (`c = 0`): `pos := after` (0 ticks!), `pos' = Pos + a + b` (`Δcnt ≥ k`)
                    subst hc0
                    have hf : wordCmpHOL .notEqual (0 : BitVec 64) (BitVec.ofNat 64 0) = false := by decide
                    rw [hf] at htail3; simp only [Bool.false_eq_true, ↓reduceIte] at htail3
                    rw [evaluateHOLFiniteState_eq_evaluate_def s3 (.assign .local (nm "pos") (lv (nm "after")))] at htail3
                    dsimp only [evalHOLFinite] at htail3
                    have haf3 : @evalHOLExact 64 σ _ s3.toExact (fun a => Classical.propDecidable (s3.memaddrs a))
                        (lv (nm "after")) = some (.val (.word (Pos + a + b))) := ev_lw (lk_set_self _ _ _)
                    rw [haf3] at htail3; dsimp only at htail3
                    split at htail3
                    · simp only [Prod.mk.injEq] at htail3; obtain ⟨rfl, rfl⟩ := htail3
                      have hoff' : off P (Pos + a + b) = off P Pos + (a.toNat + b.toNat) := by
                        rw [hPos', off_add _ (by have := off_lt P End; rw [BitVec.toNat_ofNat,
                          Nat.mod_eq_of_lt (by have := a.isLt; have := b.isLt; omega)]; omega)]
                        rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by have := off_lt P End; omega)]
                      have hcnt' : cnt guestCtx.memaddrs (Pos + a + b) (Ln - off P (Pos + a + b)) + k ≤
                          cnt guestCtx.memaddrs Pos (Ln - off P Pos) := by
                        rw [hoff', hPos']; exact cnt_adv_k hkab (by omega) hhits
                      obtain ⟨⟨SP, F, hch, _⟩, _, hcnts⟩ := hcore
                      have hlen : es.length ≤ 2 ^ 64 := by have := cnt_le_n guestCtx.memaddrs P Ln; omega
                      refine ⟨k, hk1, hk9, ?_, ?_, ?_, ?_⟩
                      · change s.clock ≤ t0.clock + (if k = 1 then 2 else k + 2)
                        by_cases hk : k = 1 <;> simp only [hk, ↓reduceIte] at hhdr_clk ⊢ <;> omega
                      · simp (disch := decide) only [s3, s2, s1, lookup_resVarEq_ne, lk_set_ne]; exact hhl.2.2.2
                      · have hpos_lk : ((((setVarHOLFinite (nm "pos") (.val (.word (Pos + a + b))) s3).locals.resVarEq (nm "after", s2.locals.lookup (nm "after"))).resVarEq (nm "payload", s1.locals.lookup (nm "payload"))).resVarEq (nm "h", s.locals.lookup (nm "h"))).lookup (nm "pos") =
                            some (.val (.word (Pos + a + b))) := by
                          simp (disch := decide) only [lookup_resVarEq_ne, lk_set_self]
                        rw [wl_of hpos_lk]; exact hcnt'
                      · have htop_lk : ((((setVarHOLFinite (nm "pos") (.val (.word (Pos + a + b))) s3).locals.resVarEq (nm "after", s2.locals.lookup (nm "after"))).resVarEq (nm "payload", s1.locals.lookup (nm "payload"))).resVarEq (nm "h", s.locals.lookup (nm "h"))).lookup (nm "top") =
                            some (.val (.word Top)) := by
                          simp (disch := decide) only [s3, s2, s1, lookup_resVarEq_ne, lk_set_ne]; exact hhl.2.2.1
                        rw [wl_of htop_lk]
                        show chainLen t0.memory Top (2 ^ 64) ≤ _
                        rw [hmem0]; change chainLen s.memory Top (2 ^ 64) ≤ _
                        rw [rchain_len es Top End _ hch hlen]; omega
                    · simp only [Prod.mk.injEq] at htail3; obtain ⟨rfl, _⟩ := htail3; rcases hcont with h | h <;> cases h
                  · -- List (`c ≠ 0`): `decCall rec := scratch_alloc(24); rvPush` (`1 + 0` ticks! `pos' = Pos + a`, `Δcnt ≥ k`)
                    have hc0' : c ≠ 0#64 := hc0
                    have ht : wordCmpHOL .notEqual c (BitVec.ofNat 64 0) = true := by
                      simp [wordCmpHOL, beq_false_of_ne hc0']
                    rw [ht] at htail3; simp only [show (1 : BitVec 64) ≠ 0 by decide, ↓reduceIte] at htail3
                    rw [evaluateHOLFiniteState_eq_evaluate_def s3 (.decCall (nm "rec") _ _ _ _)] at htail3
                    dsimp only [evalListHOLFinite] at htail3
                    have hcw24 : @evalListHOLExact 64 σ _ s3.toExact (fun a => Classical.propDecidable (s3.memaddrs a))
                        [cw 24] = some [.val (.word (BitVec.ofNat 64 24))] := evs_cons (ev_cw s3 24) evs_nil
                    rw [hcw24, show s3.code = guestCtx.code from ht0_ctx.1] at htail3; dsimp only at htail3
                    split at htail3; · cases htail3; rcases hcont with h | h <;> cases h
                    rename_i bdy1 cl1 rs1 hlk1
                    split at htail3; · cases htail3; rcases hcont with h | h <;> cases h
                    rename_i hclk1
                    set st1 := callEntryStateHOLFinite s3 cl1
                    have hst1_clk : st1.clock + 1 = s3.clock := by simp [st1, callEntryStateHOLFinite]; omega
                    cases h1 : evaluateHOLFiniteState st1 bdy1 with
                    | mk r1 t1 =>
                      rw [h1] at htail3
                      cases r1 with
                      | none => cases htail3; rcases hcont with h | h <;> cases h
                      | some r1' =>
                        cases r1' with
                        | returned v1 =>
                          dsimp only at htail3
                          split at htail3
                          · have hsa_clk := scratch_alloc_ret0 _ bdy1 cl1 rs1 hlk1 st1 ht0_ctx rfl v1 (by rw [h1])
                            rw [h1] at hsa_clk; dsimp only at hsa_clk
                            have hsp1 := funSpec_scratch_alloc (σ := σ) (X := guestCtx) guestCtx_code _ bdy1 cl1 rs1 hlk1 st1 ht0_ctx rfl (.returned v1) (by rw [h1])
                            rw [h1] at hsp1
                            obtain ⟨N1, P0, F0, Q, hN1, hP0, hF0, rfl, _, _, hmem1, h1a, h2a, h3a⟩ := hsp1 v1 rfl
                            simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hN1; subst hN1
                            have ht1_ctx : InCtx t1 guestCtx := by have := inCtx_eval (s := st1) ht0_ctx bdy1; rw [h1] at this; exact this
                            set s4 := setVarHOLFinite (nm "rec") (.val (.word Q)) { t1 with locals := s3.locals }
                            cases hpush : evaluateHOLFiniteState s4 rvPush with
                            | mk rp tp =>
                              rw [hpush] at htail3; simp only [Prod.mk.injEq] at htail3; obtain ⟨rfl, rfl⟩ := htail3
                              have hpush_cost : Cost σ guestCtx rvPush 0 := by
                                unfold rvPush
                                exact (cost_seq (cost_store _ _) (cost_seq (cost_store _ _) (cost_seq (cost_store _ _)
                                  (cost_seq (cost_assign _ _ _) (cost_seq (cost_assign _ _ _) (cost_assign _ _ _)))))).mono (by omega)
                              have hp_clk := (hpush_cost s4 ht1_ctx (by rw [hpush]; rcases hcont with h | h <;> simp [h, Good])).1
                              rw [hpush] at hp_clk; dsimp only at hp_clk
                              -- Also invoke `rv_body_step` / `rv_item_delta`? Better: run `rvPush` Hoare or use `rv_item_delta`!
                              -- Wait: we ALREADY have `rv_item_delta` on `rvItem` for `go` and `chainLen`!!
                              -- And for `pos`: `rvPush` sets `pos := payload = Pos + a`!
                              have hpos_push : tp.locals.lookup (nm "pos") = some (.val (.word (Pos + a))) := by
                                have hpl4 : s4.locals.lookup (nm "payload") = some (.val (.word (Pos + a))) := by
                                  simp (disch := decide) only [s4, s3, s2, lk_set_ne, lk_set_self]
                                have hH : Hoare σ guestCtx (fun u => u.locals.lookup (nm "payload") = some (.val (.word (Pos + a))))
                                    rvPush (fun r u => r = none ∨ r = some .continue → u.locals.lookup (nm "pos") = some (.val (.word (Pos + a)))) := by
                                  unfold rvPush
                                  refine hoare_seq (R := fun r u => r = none ∧ u.locals.lookup (nm "payload") = some (.val (.word (Pos + a))))
                                    (hoare_store fun _ _ h _ _ _ _ _ _ => ⟨rfl, h⟩) (fun _ _ _ hr _ h => absurd h.1 hr) ?_
                                  refine hoare_seq (R := fun r u => r = none ∧ u.locals.lookup (nm "payload") = some (.val (.word (Pos + a))))
                                    (hoare_store fun _ _ h _ _ _ _ _ _ => ⟨rfl, h.2⟩) (fun _ _ _ hr _ h => absurd h.1 hr) ?_
                                  refine hoare_seq (R := fun r u => r = none ∧ u.locals.lookup (nm "payload") = some (.val (.word (Pos + a))))
                                    (hoare_store fun _ _ h _ _ _ _ _ _ => ⟨rfl, h.2⟩) (fun _ _ _ hr _ h => absurd h.1 hr) ?_
                                  refine hoare_seq (R := fun r u => r = none ∧ u.locals.lookup (nm "payload") = some (.val (.word (Pos + a))))
                                    (hoare_assign fun _ _ h _ _ _ => ⟨rfl, by rw [lk_set_ne _ _ (by decide)]; exact h.2⟩)
                                    (fun _ _ _ hr _ h => absurd h.1 hr) ?_
                                  refine hoare_seq (R := fun r u => r = none ∧ u.locals.lookup (nm "pos") = some (.val (.word (Pos + a))))
                                    (hoare_assign fun _ _ h _ hv _ => by rw [ev_lw h.2] at hv; cases hv; exact ⟨rfl, lk_set_self _ _ _⟩)
                                    (fun _ _ _ hr _ h => absurd h.1 hr) ?_
                                  exact hoare_assign fun _ _ h _ _ _ _ => by rw [lk_set_ne _ _ (by decide)]; exact h.2
                                have := hH s4 ht1_ctx hpl4 (by rw [hpush]; exact htr)
                                rw [hpush] at this; exact this hcont
                              have hgo_push : tp.locals.lookup (nm "go") = some (.val (.word Go)) := by
                                have hgo4 : s4.locals.lookup (nm "go") = some (.val (.word Go)) := by
                                  simp (disch := decide) only [s4, s3, s2, s1, lk_set_ne]; exact hhl.2.2.2
                                have hnc : noContB rvPush = true := by decide_cbv
                                have hnone_p : rp = none := by
                                  rcases hcont with h | h; · exact h
                                  · exfalso; exact noContB_sound rvPush hnc s4 (by rw [hpush]; exact h)
                                have hle_p : LoopExit (evaluateHOLFiniteState s4 rvPush).1 := by rw [hpush, hnone_p]; simp [LoopExit]
                                have hkeep := keepsB_sound (σ := σ) (nm "go") rvPush (by decide_cbv) s4 hle_p
                                rw [hpush] at hkeep; exact hkeep.trans hgo4
                              set Lfin := (((tp.locals.resVarEq (nm "rec", s3.locals.lookup (nm "rec"))).resVarEq
                                (nm "after", s2.locals.lookup (nm "after"))).resVarEq
                                (nm "payload", s1.locals.lookup (nm "payload"))).resVarEq
                                (nm "h", s.locals.lookup (nm "h"))
                              have hcl_push : chainLen tp.memory (wl { tp with locals := Lfin } (nm "top")) (2 ^ 64) ≤ es.length + 1 := by
                                have hP0' : s.globals.lookup spN = some (.val (.word P0)) := by
                                  change st0.globals.lookup spN = _; rw [← hsp_g]; exact hP0
                                have hF0' : s.globals.lookup fpN = some (.val (.word F0)) := by
                                  change st0.globals.lookup fpN = _; rw [← hfp_g]; exact hF0
                                have hmem_push : tp.memory = pushMem s.memory Q (Pos + a + b) End Top ∧
                                    tp.locals.lookup (nm "top") = some (.val (.word Q)) := by
                                  have hloc4 : Locs s4 Pos End Top Go ∧ s4.locals.lookup (nm "rec") = some (.val (.word Q)) ∧
                                      s4.locals.lookup (nm "payload") = some (.val (.word (Pos + a))) ∧
                                      s4.locals.lookup (nm "after") = some (.val (.word (Pos + a + b))) ∧
                                      s4.memory = s.memory := by
                                    refine ⟨⟨?_, ?_, ?_, ?_⟩, lk_set_self _ _ _, ?_, ?_, hmem1.trans hmem0⟩
                                    all_goals simp (disch := decide) only [s4, s3, s2, s1, lk_set_ne, lk_set_self]
                                    · exact hhl.1
                                    · exact hhl.2.1
                                    · exact hhl.2.2.1
                                    · exact hhl.2.2.2
                                  let Fp : PanSemStateFiniteExact 64 σ → Prop := fun w => Locs w Pos End Top Go ∧
                                    w.locals.lookup (nm "rec") = some (.val (.word Q)) ∧
                                    w.locals.lookup (nm "payload") = some (.val (.word (Pos + a))) ∧
                                    w.locals.lookup (nm "after") = some (.val (.word (Pos + a + b)))
                                  have hFp : ∀ w (m : BitVec 64 → HolWordLab 64), Fp w → Fp { w with memory := m } := fun _ _ h => h
                                  have hHp : Hoare σ guestCtx (fun w => Fp w ∧ w.memory = s.memory) rvPush
                                      (fun r w => r = none ∨ r = some .continue → w.memory = pushMem s.memory Q (Pos + a + b) End Top ∧
                                        w.locals.lookup (nm "top") = some (.val (.word Q))) := by
                                    unfold rvPush
                                    refine hoare_seq (hoare_store_lv hFp (A := Q) (V := Pos + a + b)
                                      (fun _ h => ev_lw h.2.1) (fun _ h => h.2.2.2)) (fun _ _ _ hr _ h => absurd h.1 hr) ?_
                                    refine hoare_pre (P := fun w => Fp w ∧ w.memory = _) ?_ (fun _ _ h => ⟨h.2.1, h.2.2⟩)
                                    refine hoare_seq (hoare_store_lv hFp (A := Q + BitVec.ofNat 64 8) (V := End)
                                      (fun _ h => ev_add_cw h.2.1 8) (fun _ h => h.1.2.1)) (fun _ _ _ hr _ h => absurd h.1 hr) ?_
                                    refine hoare_pre (P := fun w => Fp w ∧ w.memory = _) ?_ (fun _ _ h => ⟨h.2.1, h.2.2⟩)
                                    refine hoare_seq (hoare_store_lv hFp (A := Q + BitVec.ofNat 64 16) (V := Top)
                                      (fun _ h => ev_add_cw h.2.1 16) (fun _ h => h.1.2.2.1)) (fun _ _ _ hr _ h => absurd h.1 hr) ?_
                                    refine hoare_seq (R := fun r w => r = none ∧ w.memory = pushMem s.memory Q (Pos + a + b) End Top ∧
                                        w.locals.lookup (nm "top") = some (.val (.word Q)))
                                      (hoare_assign fun _ _ ⟨_, hF', hm'⟩ _ hv _ => by rw [ev_lw hF'.2.1] at hv; cases hv; exact ⟨rfl, hm', lk_set_self _ _ _⟩)
                                      (fun _ _ _ hr _ h => absurd h.1 hr) ?_
                                    refine hoare_seq (R := fun r w => r = none ∧ w.memory = pushMem s.memory Q (Pos + a + b) End Top ∧
                                        w.locals.lookup (nm "top") = some (.val (.word Q)))
                                      (hoare_assign fun _ _ ⟨_, hm', ht'⟩ _ _ _ => ⟨rfl, hm', by rw [lk_set_ne _ _ (by decide)]; exact ht'⟩)
                                      (fun _ _ _ hr _ h => absurd h.1 hr) ?_
                                    exact hoare_assign fun _ _ ⟨_, hm', ht'⟩ _ _ _ _ => ⟨hm', by rw [lk_set_ne _ _ (by decide)]; exact ht'⟩
                                  have := hHp s4 ht1_ctx ⟨⟨hloc4.1, hloc4.2.1, hloc4.2.2.1, hloc4.2.2.2.1⟩, hloc4.2.2.2.2⟩ (by rw [hpush]; exact htr)
                                  rw [hpush] at this; exact this hcont
                                have htop_lk : Lfin.lookup (nm "top") = some (.val (.word Q)) := by
                                  simp (disch := decide) only [Lfin, lookup_resVarEq_ne]; exact hmem_push.2
                                rw [wl_of htop_lk, hmem_push.1]
                                obtain ⟨⟨SP, F, hch, hg⟩, _, hcnt⟩ := hcore
                                by_cases hQ0 : Q = 0
                                · subst hQ0; unfold chainLen; simp
                                · have hne : (2 ^ 64 : Nat) = (2 ^ 64 - 1) + 1 := by decide
                                  rw [hne, chainLen, if_neg hQ0]
                                  have hM16 : pushMem s.memory Q (Pos + a + b) End Top (Q + BitVec.ofNat 64 16) = .word Top := by simp [pushMem]
                                  rw [hM16]
                                  have hold : RChain (pushMem s.memory Q (Pos + a + b) End Top) Q.toNat F0.toNat P Ln Top End es := by
                                    by_cases hT : Top = 0
                                    · subst hT; have := rchain_nil_of_zero hch; subst this; exact hch
                                    · obtain ⟨hsp0, hfp0, hFS⟩ := hg hT
                                      rw [hP0'] at hsp0; rw [hF0'] at hfp0; cases hsp0; cases hfp0
                                      have hb := alloc_below h1a h2a hFS
                                      refine rchain_mono (by omega) es Top End (rchain_congr (fun w hw => ?_) es Top End hch)
                                      have n0 := alloc_fresh hb h3a hw 0 (by omega)
                                      have n8 := alloc_fresh hb h3a hw 8 (by omega)
                                      have n16 := alloc_fresh hb h3a hw 16 (by omega)
                                      rw [show Q + BitVec.ofNat 64 0 = Q by simp] at n0
                                      simp only [pushMem, if_neg n16, if_neg n8, if_neg n0]
                                  have hcnt_pos : 1 ≤ cnt guestCtx.memaddrs Pos (Ln - off P Pos) := by
                                    have h1 := cnt_hits_ge 1 Pos (fun j hj => hhits j (by omega))
                                    have h2 := cnt_mono_n guestCtx.memaddrs Pos (show 1 ≤ Ln - off P Pos by omega)
                                    omega
                                  have hle1 : es.length ≤ 2 ^ 64 - 1 := by have := cnt_le_n guestCtx.memaddrs P Ln; omega
                                  have hcl_top := rchain_len es Top End (2 ^ 64 - 1) hold hle1
                                  change chainLen (pushMem s.memory Q (Pos + a + b) End Top) Top (2 ^ 64 - 1) + 1 ≤ es.length + 1
                                  omega
                              have hoffa : off P (Pos + a) = off P Pos + a.toNat :=
                                off_add (P := P) (x := Pos) a (by have := off_lt P End; omega)
                              have hcnt' : cnt guestCtx.memaddrs (Pos + a) (Ln - off P (Pos + a)) + k ≤
                                  cnt guestCtx.memaddrs Pos (Ln - off P Pos) := by
                                rw [hoffa, show Pos + a = Pos + BitVec.ofNat 64 a.toNat by rw [BitVec.ofNat_toNat, BitVec.setWidth_eq]]
                                exact cnt_adv_k (P := P) (hka hc0) (by omega) hhits
                              have hpos_lk : Lfin.lookup (nm "pos") = some (.val (.word (Pos + a))) := by
                                simp (disch := decide) only [Lfin, lookup_resVarEq_ne]; exact hpos_push
                              have hgo_lk : Lfin.lookup (nm "go") = some (.val (.word Go)) := by
                                simp (disch := decide) only [Lfin, lookup_resVarEq_ne]; exact hgo_push
                              refine ⟨k, hk1, hk9, ?_, hgo_lk, by rw [wl_of hpos_lk]; exact hcnt', hcl_push⟩
                              change s.clock ≤ tp.clock + (if k = 1 then 2 else k + 2)
                              dsimp only [s4, s3, s2, s1, setVarHOLFinite] at hhdr_clk hsa_clk hp_clk hst0_clk hst1_clk
                              by_cases hk : k = 1 <;> simp only [hk, ↓reduceIte] at hhdr_clk ⊢ <;> omega
                          · cases htail3; rcases hcont with h | h <;> cases h
                        | _ => cases htail3; rcases hcont with h | h <;> cases h
          · cases hev_all; rcases hcont with h | h <;> cases h
        | _ => cases hev_all; rcases hcont with h | h <;> cases h

abbrev rviWTight : Nat := 4

/-- Tight weighted loop bound for `_rlp_validate_items_body` using `rvMuW 4` (`E = 19`). -/
theorem rv_loop_cost_tight (P : BitVec 64) (Ln : Nat) (hLn : Ln ≤ 2 ^ 64) :
    ∀ s : PanSemStateFiniteExact 64 σ, InCtx s guestCtx → RvInv guestCtx.memaddrs P Ln s →
      Good (evaluateHOLFiniteState s (.while rvCond rvLoopBody)).1 →
      s.clock ≤ (evaluateHOLFiniteState s (.while rvCond rvLoopBody)).2.clock +
        (if isNoneRes (evaluateHOLFiniteState s (.while rvCond rvLoopBody)).1
         then rvMuW rviWTight guestCtx.memaddrs P Ln s
         else rvMuW rviWTight guestCtx.memaddrs P Ln s + 19 + 1) := by
  intro s hs hi hg
  refine costP_while_weighted_aux (X := guestCtx) (I := RvInv guestCtx.memaddrs P Ln)
    (rvMuW rviWTight guestCtx.memaddrs P Ln) 19 rvLoopBody_noBrk (fun _ h => h) (fun _ => rfl)
    ?_ (rvMuW rviWTight guestCtx.memaddrs P Ln s + 1) s hs hi (Nat.lt_succ_self _) hg
  intro u hu ⟨Pos, End, Top, Go, es, hst⟩ hc
  have hGo : Go ≠ 0 := by
    obtain ⟨w, hw, hw0⟩ := hc
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
    rw [ev_lw hst.1.2.2.2] at hx; rw [ev_cw] at hy; cases hx; cases hy
    exact notEqual_true hxy
  by_cases hPE : Pos = End
  · refine ⟨0, Nat.zero_le _, ?_, ?_⟩
    · subst hPE
      intro t ht htu hgt; subst t
      revert hgt; unfold rvLoopBody
      rw [evaluateHOLFiniteState_eq_evaluate_def u (.ite _ _ _)]; dsimp only
      have hcmp : @evalHOLExact 64 σ _ u.toExact (fun a => Classical.propDecidable (u.memaddrs a))
          (.cmp .equal (lv (nm "pos")) (lv (nm "end"))) = some (.val (.word 1)) := by
        change ev u _ = _; rw [ev_cmp (ev_lw hst.1.1) (ev_lw hst.1.2.1)]; simp [wordCmpHOL]
      rw [hcmp]; simp only [show (1 : BitVec 64) ≠ 0 by decide, ↓reduceIte]; intro hgt
      have hc0 : Cost σ guestCtx (.ite (.cmp .equal (lv (nm "top")) (cw 0)) (.assign .local (nm "go") (cw 0)) rvPop) 0 := by
        unfold rvPop
        exact (cost_ite (cost_assign _ _ _) (cost_seq (cost_assign _ _ _) (cost_seq (cost_assign _ _ _) (cost_assign _ _ _)))).mono (by omega)
      exact (hc0 u ht hgt).1
    · intro t ht htu htr hr; subst t
      obtain ⟨Pos', End', Top', Go', es', hst', hμ⟩ := rv_body_step guestCtx_code Pos End Top Go es u ht ⟨hst, hGo⟩ htr hr
      -- `pos == end` preserves `pos`
      have hpos_eq : Pos' = Pos := by
        subst hPE
        have hpos_ev : (evaluateHOLFiniteState u rvLoopBody).2.locals.lookup (nm "pos") = some (.val (.word Pos)) := by
          unfold rvLoopBody
          have hH : Hoare σ guestCtx (fun w => w = u) (.ite (.cmp .equal (lv (nm "pos")) (lv (nm "end")))
              (.ite (.cmp .equal (lv (nm "top")) (cw 0)) (.assign .local (nm "go") (cw 0)) rvPop) rvItem)
              (fun r w => r = none ∨ r = some .continue → w.locals.lookup (nm "pos") = some (.val (.word Pos))) := by
            refine hoare_ite ?_ (fun w _ ⟨hw, hne⟩ _ _ => by
              subst hw; exfalso; obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false hne
              rw [ev_lw hst.1.1] at hx; rw [ev_lw hst.1.2.1] at hy; cases hx; cases hy; exact equal_false hxy rfl)
            refine hoare_ite (hoare_assign fun w _ ⟨⟨hw, _⟩, _⟩ _ _ _ _ => by subst hw; rw [lk_set_ne _ _ (by decide)]; exact hst.1.1) ?_
            intro w _ ⟨⟨hw, _⟩, hT0⟩ htr' hr'; subst w
            have hTop : Top ≠ 0 := by
              obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false hT0
              rw [ev_lw hst.1.2.2.1] at hx; rw [ev_cw] at hy; cases hx; cases hy; exact equal_false hxy
            obtain ⟨SP, F, hch, _⟩ := hst.2.1
            cases es with
            | nil => exact absurd hch.1 hTop
            | cons e' es' =>
              have hpop : Hoare σ guestCtx (fun w => w = u) rvPop (fun r w => r = none → w.locals.lookup (nm "pos") = some (.val (.word Pos))) := by
                unfold rvPop
                refine hoare_seq (R := fun r w => r = none ∧ w.locals.lookup (nm "pos") = some (.val (.word Pos)))
                  (hoare_assign fun w _ hw _ hv _ => by subst w; rw [ev_ld_inv hst.1.2.2.1 hv, BitVec.add_zero, hch.2.1]; exact ⟨rfl, lk_set_self _ _ _⟩)
                  (fun _ _ _ hr' _ h => absurd h.1 hr')
                  (hoare_seq (R := fun r w => r = none ∧ w.locals.lookup (nm "pos") = some (.val (.word Pos)))
                    (hoare_assign fun _ _ ⟨_, hp⟩ _ _ _ => ⟨rfl, by rw [lk_set_ne _ _ (by decide)]; exact hp⟩)
                    (fun _ _ _ hr' _ h => absurd h.1 hr')
                    (hoare_assign fun _ _ ⟨_, hp⟩ _ _ _ _ => by rw [lk_set_ne _ _ (by decide)]; exact hp))
              rcases hr' with h | h
              · exact hpop u ht rfl htr' h
              · exfalso; exact noContB_sound rvPop (by decide_cbv) u h
          exact hH u ht rfl htr hr
        rw [hst'.1.1] at hpos_ev
        simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hpos_ev; exact hpos_ev
      subst hpos_eq
      refine ⟨⟨_, _, _, _, _, hst'⟩, ?_⟩
      rw [rvMuW_eq hLn hst', rvMuW_eq hLn hst]
      unfold gmu at hμ; unfold gmuW; omega
  · -- `Pos ≠ End`: split on whether `rvLoopBody` continues!
    have hcmp : @evalHOLExact 64 σ _ u.toExact (fun a => Classical.propDecidable (u.memaddrs a))
        (.cmp .equal (lv (nm "pos")) (lv (nm "end"))) = some (.val (.word 0)) := by
      change ev u _ = _; rw [ev_cmp (ev_lw hst.1.1) (ev_lw hst.1.2.1)]
      rw [show wordCmpHOL .equal Pos End = false by simp [wordCmpHOL, beq_false_of_ne hPE]]; rfl
    have heval : evaluateHOLFiniteState u rvLoopBody = evaluateHOLFiniteState u rvItem := by
      unfold rvLoopBody; rw [evaluateHOLFiniteState_eq_evaluate_def u (.ite _ _ _)]; dsimp only [evalHOLFinite]
      rw [hcmp]; simp only [↓reduceIte]
    by_cases hcont : (evaluateHOLFiniteState u rvLoopBody).1 = none ∨ (evaluateHOLFiniteState u rvLoopBody).1 = some .continue
    · have hcont' : (evaluateHOLFiniteState u rvItem).1 = none ∨ (evaluateHOLFiniteState u rvItem).1 = some .continue := by
        rwa [← heval]
      obtain ⟨k, hk1, hk9, hclk, hgo', hcnt', hlen'⟩ := rv_item_tight_step hLn u hu hst hPE hcont'
      rw [← heval] at hclk hgo' hcnt' hlen'
      refine ⟨if k = 1 then 2 else k + 2, by split <;> omega,
        fun t _ htu _ => by subst t; exact hclk, ?_⟩
      intro t ht htu htr hr; subst t
      obtain ⟨Pos', End', Top', Go', es', hst', _⟩ := rv_body_step guestCtx_code Pos End Top Go es u ht ⟨hst, hGo⟩ htr hr
      rw [hst'.1.2.2.2] at hgo'
      simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hgo'; subst hgo'
      rw [wl_of hst'.1.1] at hcnt'
      have hcl : chainLen (evaluateHOLFiniteState u rvLoopBody).2.memory (wl (evaluateHOLFiniteState u rvLoopBody).2 (nm "top")) (2 ^ 64) = es'.length := by
        obtain ⟨⟨_, _, h3, _⟩, ⟨SP', F', hch', _⟩, _, hcnts'⟩ := hst'
        rw [wl_of h3, rchain_len es' Top' End' _ hch' (by have := cnt_le_n guestCtx.memaddrs P Ln; omega)]
      rw [hcl] at hlen'
      refine ⟨⟨_, _, _, _, _, hst'⟩, ?_⟩
      rw [rvMuW_eq hLn hst', rvMuW_eq hLn hst]
      unfold gmuW rviWTight
      have hmul := Nat.mul_le_mul_left 4 hcnt'
      rw [Nat.mul_add] at hmul
      by_cases hk : k = 1 <;> simp only [hk, ↓reduceIte] <;> omega
    · refine ⟨19, le_rfl, Inv.costP_of_cost ((rvLoopBody_cost Rlp.HdrFast.hdr_callee_fast cScrAlloc2').mono (by decide)), ?_⟩
      intro t _ htu _ hr; subst htu; exact absurd hr hcont

private def NoRet' (σ : Type) (p : ProgHOL 64) : Prop :=
  ∀ (s : PanSemStateFiniteExact 64 σ) v, (evaluateHOLFiniteState s p).1 ≠ some (.returned v)

private theorem nr'_assign (k x e) : NoRet' σ (.assign k x e) := by
  intro s v h; rw [evaluateHOLFiniteState_eq_evaluate_def] at h; dsimp only at h
  split at h; · cases h
  · split at h <;> cases h

private theorem nr'_store (a e) : NoRet' σ (.store a e) := by
  intro s v h; rw [evaluateHOLFiniteState_eq_evaluate_def] at h; dsimp only at h
  split at h
  · split at h
    · split at h <;> cases h
    · cases h
  · cases h

private theorem nr'_seq {a b : ProgHOL 64} (ha : NoRet' σ a) (hb : NoRet' σ b) : NoRet' σ (.seq a b) := by
  intro s v h; rw [evaluateHOLFiniteState_eq_evaluate_def] at h; dsimp only at h
  cases h1 : (evaluateHOLFiniteState s a).1 with
  | none => rw [h1] at h; dsimp only at h; exact hb _ v h
  | some r => rw [h1] at h; dsimp only at h; exact ha s v h

private theorem nr'_ite {c : ExpHOL 64} {a b : ProgHOL 64} (ha : NoRet' σ a) (hb : NoRet' σ b) : NoRet' σ (.ite c a b) := by
  intro s v h; rw [evaluateHOLFiniteState_eq_evaluate_def] at h; dsimp only at h
  split at h
  · split at h
    · exact hb s v h
    · exact ha s v h
  · cases h

private theorem nr'_dec {x sh e} {b : ProgHOL 64} (hb : NoRet' σ b) : NoRet' σ (.dec x sh e b) := by
  intro s v h; rw [evaluateHOLFiniteState_eq_evaluate_def] at h; dsimp only at h
  split at h
  · cases h
  · split at h
    · exact hb _ v h
    · cases h

private theorem nr'_decCall {rn sh f args} {b : ProgHOL 64} (hb : NoRet' σ b) : NoRet' σ (.decCall rn sh f args b) := by
  intro s v h; rw [evaluateHOLFiniteState_eq_evaluate_def] at h; dsimp only at h
  split at h
  · cases h
  · split at h
    · cases h
    · split at h
      · cases h
      · cases h1 : (evaluateHOLFiniteState (callEntryStateHOLFinite s _) _).1 with
        | none => rw [h1] at h; cases h
        | some r =>
          rw [h1] at h; cases r with
          | returned _ =>
            dsimp only at h
            split at h
            · exact hb _ v h
            · cases h
          | _ => cases h

private theorem nr'_while {c : ExpHOL 64} {body : ProgHOL 64} (hb : NoRet' σ body) : NoRet' σ (.while c body) := by
  suffices ∀ n (s : PanSemStateFiniteExact 64 σ) v, s.clock < n → (evaluateHOLFiniteState s (.while c body)).1 ≠ some (.returned v) from
    fun s v => this (s.clock + 1) s v (Nat.lt_succ_self _)
  intro n; induction n with
  | zero => intro _ _ _ h; omega
  | succ n ih =>
    intro s v hclk h; rw [evaluateHOLFiniteState_eq_evaluate_def] at h; dsimp only at h
    split at h
    · split at h
      · split at h
        · cases h
        · cases h1 : (evaluateHOLFiniteState (decClockHOLFinite s) body).1 with
          | none =>
            rw [h1] at h; dsimp only at h
            have hle := evaluateHOLFiniteState_clock_le (decClockHOLFinite s) body
            have hdc : (decClockHOLFinite s).clock < s.clock := by simp [decClockHOLFinite]; omega
            exact ih _ v (by omega) h
          | some r =>
            rw [h1] at h; cases r with
            | «continue» =>
              dsimp only at h
              have hle := evaluateHOLFiniteState_clock_le (decClockHOLFinite s) body
              have hdc : (decClockHOLFinite s).clock < s.clock := by simp [decClockHOLFinite]; omega
              exact ih _ v (by omega) h
            | «break» => cases h
            | returned w => exact hb _ w h1
            | error | timeOut | exception _ _ | finalFfi _ => cases h
      · cases h
    · cases h

private theorem rvLoopBody_noRet' : NoRet' σ rvLoopBody := by
  unfold rvLoopBody rvPop rvItem rvPush
  exact nr'_ite
    (nr'_ite (nr'_assign _ _ _) (nr'_seq (nr'_assign _ _ _) (nr'_seq (nr'_assign _ _ _) (nr'_assign _ _ _))))
    (nr'_decCall (nr'_dec (nr'_dec (nr'_ite
      (nr'_decCall (nr'_seq (nr'_store _ _) (nr'_seq (nr'_store _ _) (nr'_seq (nr'_store _ _)
        (nr'_seq (nr'_assign _ _ _) (nr'_seq (nr'_assign _ _ _) (nr'_assign _ _ _)))))))
      (nr'_assign _ _ _)))))

/-- Result-split `_rlp_validate_items_body(P, Lw)`: `4 * c + 1` returning, `4 * c + 21` non-returning. -/
theorem vbody_callee_tight (P Lw : BitVec 64) :
    ∀ vs body callee rs, lookupCodeHOLFinite guestCtx.code.lookup (nm "_rlp_validate_items_body") vs = some (body, callee, rs) →
      ∀ s : PanSemStateFiniteExact 64 σ, InCtx s guestCtx → s.locals = callee →
        vs = [.val (.word P), .val (.word Lw)] →
        Good (evaluateHOLFiniteState s body).1 →
        s.clock ≤ (evaluateHOLFiniteState s body).2.clock +
          (if isRet (evaluateHOLFiniteState s body).1
           then rviWTight * cnt guestCtx.memaddrs P Lw.toNat + 1
           else rviWTight * cnt guestCtx.memaddrs P Lw.toNat + 21) := by
  intro vs body callee rs hl s hs hloc hvs hg
  subst hvs; rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, hAB, -, -, hA, hB⟩ := lookupCode_two code_rlp_validate_items_body (by decide) hl
  simp only [List.cons.injEq, and_true] at hAB; obtain ⟨rfl, rfl⟩ := hAB
  have hp : s.locals.lookup (nm "p") = some (.val (.word P)) := by rw [hloc]; exact hA
  have hlen : s.locals.lookup (nm "len") = some (.val (.word Lw)) := by rw [hloc]; exact hB
  let s1 := setVarHOLFinite (nm "top") (.val (.word (BitVec.ofNat 64 0))) s
  let s2 := setVarHOLFinite (nm "pos") (.val (.word P)) s1
  let s3 := setVarHOLFinite (nm "end") (.val (.word (P + Lw))) s2
  let s4 := setVarHOLFinite (nm "go") (.val (.word (BitVec.ofNat 64 1))) s3
  have hs4_inv : RvInv guestCtx.memaddrs P Lw.toNat s4 := by
    refine ⟨P, P + Lw, 0, BitVec.ofNat 64 1, [], ⟨⟨?_, ?_, ?_, lk_set_self _ _ _⟩, ?_⟩⟩
    · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
    · rw [lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
    · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
    · refine ⟨⟨0, 0, ⟨rfl, by rw [off_add_self]⟩, fun h => absurd rfl h⟩, ?_, ?_⟩
      · rw [off_self]; exact Nat.zero_le _
      · rw [off_self]; simp
  have hs4_mu : rvMuW rviWTight guestCtx.memaddrs P Lw.toNat s4 = rviWTight * cnt guestCtx.memaddrs P Lw.toNat + 1 := by
    unfold rvMuW
    have hgo4 : wl s4 (nm "go") = BitVec.ofNat 64 1 := wl_of (lk_set_self _ _ _)
    have hpos4 : wl s4 (nm "pos") = P := wl_of (by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _)
    have htop4 : wl s4 (nm "top") = BitVec.ofNat 64 0 := wl_of (by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _)
    rw [hgo4, hpos4, htop4, off_self]
    have h0 : chainLen s4.memory (BitVec.ofNat 64 0) (2 ^ 64) = 0 := by unfold chainLen; simp
    rw [h0]; simp only [show BitVec.ofNat 64 1 ≠ 0 by decide, ↓reduceIte, Nat.sub_zero, Nat.add_zero]; omega
  have hev_dec : ∀ (t : PanSemStateFiniteExact 64 σ) (x : MlS) (e : ExpHOL 64) (w : BitVec 64) (p : ProgHOL 64),
      ev t e = some (.val (.word w)) →
      (evaluateHOLFiniteState t (.dec x .one e p)).1 = (evaluateHOLFiniteState (setVarHOLFinite x (.val (.word w)) t) p).1 ∧
      (evaluateHOLFiniteState t (.dec x .one e p)).2.clock = (evaluateHOLFiniteState (setVarHOLFinite x (.val (.word w)) t) p).2.clock := by
    intro t x e w p he
    rw [evaluateHOLFiniteState_eq_evaluate_def t (.dec x .one e p)]; dsimp only [evalHOLFinite]
    have he' : @evalHOLExact 64 σ _ t.toExact (fun a => Classical.propDecidable (t.memaddrs a)) e = some (.val (.word w)) := he
    rw [he']; simp only [shapeOfHOLExact, shapeEqHOL, ↓reduceIte, and_self]
  have h1 := hev_dec s (nm "top") (cw 0) (BitVec.ofNat 64 0)
    (.dec (nm "pos") .one (lv (nm "p")) (.dec (nm "end") .one (.op .add [lv (nm "p"), lv (nm "len")])
      (.dec (nm "go") .one (cw 1) (.seq (.while rvCond rvLoopBody) (.return (cw 0)))))) (ev_cw s 0)
  have h2 := hev_dec s1 (nm "pos") (lv (nm "p")) P
    (.dec (nm "end") .one (.op .add [lv (nm "p"), lv (nm "len")])
      (.dec (nm "go") .one (cw 1) (.seq (.while rvCond rvLoopBody) (.return (cw 0)))))
    (by rw [ev_lv, lk_set_ne _ _ (by decide)]; exact hp)
  have h3 := hev_dec s2 (nm "end") (.op .add [lv (nm "p"), lv (nm "len")]) (P + Lw)
    (.dec (nm "go") .one (cw 1) (.seq (.while rvCond rvLoopBody) (.return (cw 0))))
    (ev_add2 (by rw [ev_lv, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hp)
      (by rw [ev_lv, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hlen))
  have h4 := hev_dec s3 (nm "go") (cw 1) (BitVec.ofNat 64 1)
    (.seq (.while rvCond rvLoopBody) (.return (cw 0))) (ev_cw s3 1)
  have hres_eq : (evaluateHOLFiniteState s rvBody).1 =
      (evaluateHOLFiniteState s4 (.seq (.while rvCond rvLoopBody) (.return (cw 0)))).1 := by
    unfold rvBody; exact h1.1.trans (h2.1.trans (h3.1.trans h4.1))
  have hclk_eq : (evaluateHOLFiniteState s rvBody).2.clock =
      (evaluateHOLFiniteState s4 (.seq (.while rvCond rvLoopBody) (.return (cw 0)))).2.clock := by
    unfold rvBody; exact h1.2.trans (h2.2.trans (h3.2.trans h4.2))
  rw [hres_eq] at hg ⊢; rw [hclk_eq]
  have hs4_clk : s4.clock = s.clock := rfl; rw [← hs4_clk]
  cases hev_seq : evaluateHOLFiniteState s4 (.seq (.while rvCond rvLoopBody) (.return (cw 0))) with
  | mk r_seq t_seq =>
    rw [hev_seq] at hg; dsimp only at hg ⊢
    rw [evaluateHOLFiniteState_eq_evaluate_def s4 (.seq _ _)] at hev_seq; dsimp only at hev_seq
    cases hw : evaluateHOLFiniteState s4 (.while rvCond rvLoopBody) with
    | mk rw' tw' =>
      rw [hw] at hev_seq; dsimp only at hev_seq
      cases rw' with
      | none =>
        rw [evaluateHOLFiniteState_eq_evaluate_def tw' (.return (cw 0))] at hev_seq; dsimp only [evalHOLFinite] at hev_seq
        have hcw0 : @evalHOLExact 64 σ _ tw'.toExact (fun a => Classical.propDecidable (tw'.memaddrs a)) (cw 0) = some (.val (.word (BitVec.ofNat 64 0))) := ev_cw tw' 0
        rw [hcw0] at hev_seq
        simp only [shapeOfHOLExact, Flapjack.Pancake.PanLang.sizeOfShapeWithContextHOL, show (1 : Nat) ≤ 32 by decide, ↓reduceIte, Prod.mk.injEq] at hev_seq
        obtain ⟨rfl, rfl⟩ := hev_seq
        dsimp only [isRet, emptyLocalsHOLFinite]; simp only [↓reduceIte]
        have hloop := rv_loop_cost_tight P Lw.toNat (Nat.le_of_lt Lw.isLt) s4 hs hs4_inv (by rw [hw]; simp [Good])
        rw [hw, hs4_mu] at hloop; dsimp only [isNoneRes] at hloop; simp only [↓reduceIte] at hloop
        exact hloop
      | some r =>
        simp only [Prod.mk.injEq] at hev_seq; obtain ⟨rfl, rfl⟩ := hev_seq
        have hnr : isRet (some r) = false := by
          cases r with
          | returned v => exact absurd (congrArg Prod.fst hw) (nr'_while rvLoopBody_noRet' s4 v)
          | _ => rfl
        rw [hnr]; simp only [Bool.false_eq_true, ↓reduceIte]
        have hloop := rv_loop_cost_tight P Lw.toNat (Nat.le_of_lt Lw.isLt) s4 hs hs4_inv (by rw [hw]; exact hg)
        rw [hw, hs4_mu] at hloop; dsimp only [isNoneRes] at hloop; simp only [Bool.false_eq_true, ↓reduceIte] at hloop
        omega

/-- Result-split `rlp_validate_items(P, Lw)`: `4 * c + 4` returning, `4 * c + 24` non-returning. -/
theorem rvi_callee_tight (P Lw : BitVec 64) :
    ∀ vs body callee rs, lookupCodeHOLFinite guestCtx.code.lookup (nm "rlp_validate_items") vs = some (body, callee, rs) →
      ∀ s : PanSemStateFiniteExact 64 σ, InCtx s guestCtx → s.locals = callee →
        vs = [.val (.word P), .val (.word Lw)] →
        Good (evaluateHOLFiniteState s body).1 →
        s.clock ≤ (evaluateHOLFiniteState s body).2.clock +
          (if isRet (evaluateHOLFiniteState s body).1
           then rviWTight * cnt guestCtx.memaddrs P Lw.toNat + 4
           else rviWTight * cnt guestCtx.memaddrs P Lw.toNat + 24) := by
  intro vs body callee rs hl s hs hloc hvs hg
  subst hvs; rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, hAB, -, -, hA, hB⟩ := lookupCode_two code_rlp_validate_items (by decide) hl
  simp only [List.cons.injEq, and_true] at hAB; obtain ⟨rfl, rfl⟩ := hAB
  have hp : s.locals.lookup (nm "p") = some (.val (.word P)) := by rw [hloc]; exact hA
  have hlen : s.locals.lookup (nm "len") = some (.val (.word Lw)) := by rw [hloc]; exact hB
  cases hev_all : evaluateHOLFiniteState s rviBody with
  | mk r_all t_all =>
    rw [hev_all] at hg; dsimp only at hg ⊢
    unfold rviBody at hev_all
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.decCall (nm "mark") _ _ _ _)] at hev_all; dsimp only at hev_all
    split at hev_all; · simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; omega
    rename_i vs0 hvs0; rw [hs.1] at hev_all
    split at hev_all; · simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; omega
    rename_i bdy0 cl0 rs0 hlk0
    split at hev_all; · simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; exact absurd rfl hg.1
    rename_i hclk0
    set st0 := callEntryStateHOLFinite s cl0
    have hst0_clk : st0.clock + 1 = s.clock := by simp [st0, callEntryStateHOLFinite]; omega
    cases h0 : evaluateHOLFiniteState st0 bdy0 with
    | mk r0 t0 =>
      rw [h0] at hev_all; dsimp only at hev_all
      cases r0 with
      | none => simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; exact absurd rfl hg.2
      | some r0' =>
        cases r0' with
        | returned vm =>
          dsimp only at hev_all
          split at hev_all
          · have hc0 := (cScrMark0' vs0 bdy0 cl0 rs0 hlk0 st0 hs (by rw [h0]; simp [Good])).1
            rw [h0] at hc0
            have ht0_ctx : InCtx t0 guestCtx := by have := inCtx_eval (s := st0) hs bdy0; rw [h0] at this; exact this
            set s1 := setVarHOLFinite (nm "mark") vm { t0 with locals := s.locals }
            rw [evaluateHOLFiniteState_eq_evaluate_def s1 (.dec (nm "e") _ _ _)] at hev_all; dsimp only [evalHOLFinite] at hev_all
            have he0 : @evalHOLExact 64 σ _ s1.toExact (fun a => Classical.propDecidable (s1.memaddrs a)) (cw 0) = some (.val (.word (BitVec.ofNat 64 0))) := ev_cw s1 0
            rw [he0] at hev_all; simp only [shapeOfHOLExact, shapeEqHOL, ↓reduceIte] at hev_all
            set s2 := setVarHOLFinite (nm "e") (.val (.word (BitVec.ofNat 64 0))) s1
            rw [evaluateHOLFiniteState_eq_evaluate_def s2 (.seq (.call _ _ _) _)] at hev_all; dsimp only at hev_all
            have hcall_evs : @evalListHOLExact 64 σ _ s2.toExact (fun a => Classical.propDecidable (s2.memaddrs a)) [lv (nm "p"), lv (nm "len")] = some [.val (.word P), .val (.word Lw)] :=
              evs_cons (by rw [ev_lv, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hp)
                (evs_cons (by rw [ev_lv, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hlen) evs_nil)
            cases hcall : evaluateHOLFiniteState s2 (.call (some (none, some (nm "RlpErr", nm "e", rviHandler)))
                (nm "_rlp_validate_items_body") [lv (nm "p"), lv (nm "len")]) with
            | mk rc tc =>
              rw [hcall] at hev_all; dsimp only at hev_all
              rw [evaluateHOLFiniteState_eq_evaluate_def s2 (.call _ _ _)] at hcall; dsimp only [evalListHOLFinite] at hcall
              rw [hcall_evs, show s2.code = guestCtx.code from ht0_ctx.1] at hcall; dsimp only at hcall
              split at hcall; · simp only [Prod.mk.injEq] at hcall; obtain ⟨rfl, rfl⟩ := hcall; simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; exact absurd rfl hg.2
              rename_i bdy1 cl1 rs1 hlk1
              split at hcall; · simp only [Prod.mk.injEq] at hcall; obtain ⟨rfl, rfl⟩ := hcall; simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; exact absurd rfl hg.1
              rename_i hclk1
              set st1 := callEntryStateHOLFinite s2 cl1
              have hst1_clk : st1.clock + 1 = s2.clock := by simp [st1, callEntryStateHOLFinite]; omega
              cases h1 : evaluateHOLFiniteState st1 bdy1 with
              | mk r1 t1 =>
                rw [h1] at hcall
                cases r1 with
                | none => simp only [Prod.mk.injEq] at hcall; obtain ⟨rfl, rfl⟩ := hcall; simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; exact absurd rfl hg.2
                | some r1' =>
                  cases r1' with
                  | returned v1 =>
                    dsimp only at hcall
                    split at hcall
                    · simp only [Prod.mk.injEq] at hcall; obtain ⟨rfl, rfl⟩ := hcall; dsimp only at hev_all
                      have hc1 := vbody_callee_tight P Lw _ bdy1 cl1 rs1 hlk1 st1 ht0_ctx rfl rfl (by rw [h1]; simp [Good])
                      rw [h1] at hc1; simp only [isRet, ↓reduceIte] at hc1
                      have ht1_ctx : InCtx t1 guestCtx := by have := inCtx_eval (s := st1) ht0_ctx bdy1; rw [h1] at this; exact this
                      have htail : Cost σ guestCtx (.seq (callD (nm "scratch_release") [lv (nm "mark")]) (.return (cw 0))) 1 :=
                        (cost_seq (cost_call (Bh := 0) cScrRel0' (by intro _ _ _ _ h; cases h)) (cost_return _)).mono (by omega)
                      have htail_res : (evaluateHOLFiniteState { t1 with locals := s2.locals }
                          (.seq (callD (nm "scratch_release") [lv (nm "mark")]) (.return (cw 0)))).1 = r_all := congrArg Prod.fst hev_all
                      have htail_clk : (evaluateHOLFiniteState { t1 with locals := s2.locals }
                          (.seq (callD (nm "scratch_release") [lv (nm "mark")]) (.return (cw 0)))).2.clock = t_all.clock := congrArg (fun p => p.2.clock) hev_all
                      have hc2 := (htail { t1 with locals := s2.locals } ht1_ctx (by rw [htail_res]; exact hg)).1
                      rw [htail_clk] at hc2
                      dsimp only [s2, s1, setVarHOLFinite] at hc0 hc1 hc2 hst1_clk ⊢
                      cases isRet r_all <;> simp only [Bool.false_eq_true, ↓reduceIte] <;> omega
                    · simp only [Prod.mk.injEq] at hcall; obtain ⟨rfl, rfl⟩ := hcall; simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; exact absurd rfl hg.2
                  | exception eid ev' =>
                    dsimp only at hcall
                    have hc1 := vbody_callee_tight P Lw _ bdy1 cl1 rs1 hlk1 st1 ht0_ctx rfl rfl (by rw [h1]; simp [Good])
                    rw [h1] at hc1; simp only [isRet, Bool.false_eq_true, ↓reduceIte] at hc1
                    have ht1_ctx : InCtx t1 guestCtx := by have := inCtx_eval (s := st1) ht0_ctx bdy1; rw [h1] at this; exact this
                    split at hcall
                    · split at hcall
                      · split at hcall
                        · set u1 := setVarHOLFinite (nm "e") ev' { t1 with locals := s2.locals }
                          have hhd_cost : Cost σ guestCtx rviHandler 1 := by
                            unfold rviHandler
                            exact (cost_seq (cost_call (Bh := 0) cScrRel0' (by intro _ _ _ _ h; cases h)) (cost_raise _ _)).mono (by omega)
                          have hhd_spec : (evaluateHOLFiniteState u1 rviHandler).1 ≠ none ∧ isRet (evaluateHOLFiniteState u1 rviHandler).1 = false := by
                            unfold rviHandler; rw [evaluateHOLFiniteState_eq_evaluate_def u1 (.seq _ _)]; dsimp only
                            cases hr' : evaluateHOLFiniteState u1 (callD (nm "scratch_release") [lv (nm "mark")]) with
                            | mk r' t' =>
                              dsimp only
                              cases r' with
                              | none => rw [evaluateHOLFiniteState_eq_evaluate_def t' (.raise _ _)]; dsimp only; split <;> (try split) <;> simp [isRet]
                              | some r'' =>
                                cases r'' with
                                | returned w =>
                                  exfalso
                                  have hca : (evaluateHOLFiniteState u1 (callD (nm "scratch_release") [lv (nm "mark")])).1 ≠ some (.returned w) := by
                                    unfold callD; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
                                    split; · simp
                                    · split; · simp
                                      · split; · simp
                                        · cases evaluateHOLFiniteState (callEntryStateHOLFinite u1 _) _ with
                                          | mk r''' st''' =>
                                            cases r''' with
                                            | none => simp
                                            | some r4 =>
                                              cases r4 with
                                              | returned _ => dsimp only; split <;> simp
                                              | _ => simp
                                  rw [hr'] at hca; exact hca rfl
                                | _ => simp [isRet]
                          have hres_hd : (evaluateHOLFiniteState u1 rviHandler).1 = rc := congrArg Prod.fst hcall
                          have hclk_hd : (evaluateHOLFiniteState u1 rviHandler).2.clock = tc.clock := congrArg (fun p => p.2.clock) hcall
                          cases hrc : rc with
                          | none => exact absurd (hres_hd.trans hrc) hhd_spec.1
                          | some rc' =>
                            rw [hrc] at hev_all; simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all
                            have hnr : isRet (some rc') = false := by rw [← hrc, ← hres_hd]; exact hhd_spec.2
                            rw [hnr]; simp only [Bool.false_eq_true, ↓reduceIte]
                            have hc2 := (hhd_cost u1 ht1_ctx (by rw [hres_hd, hrc]; exact hg)).1
                            rw [hclk_hd] at hc2
                            dsimp only [u1, s2, s1, setVarHOLFinite] at hc0 hc1 hc2 hst1_clk ⊢; omega
                        · simp only [Prod.mk.injEq] at hcall; obtain ⟨rfl, rfl⟩ := hcall; simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; exact absurd rfl hg.2
                      · simp only [Prod.mk.injEq] at hcall; obtain ⟨rfl, rfl⟩ := hcall; simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; exact absurd rfl hg.2
                    · simp only [Prod.mk.injEq] at hcall; obtain ⟨rfl, rfl⟩ := hcall; simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all
                      dsimp only [isRet, emptyLocalsHOLFinite, s2, s1, setVarHOLFinite] at hc0 hc1 hst1_clk ⊢
                      simp only [Bool.false_eq_true, ↓reduceIte]; omega
                  | «break» | «continue» | error =>
                    simp only [Prod.mk.injEq] at hcall; obtain ⟨rfl, rfl⟩ := hcall; simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; exact absurd rfl hg.2
                  | timeOut =>
                    simp only [Prod.mk.injEq] at hcall; obtain ⟨rfl, rfl⟩ := hcall; simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; exact absurd rfl hg.1
                  | finalFfi ef =>
                    simp only [Prod.mk.injEq] at hcall; obtain ⟨rfl, rfl⟩ := hcall; simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all
                    have hc1 := vbody_callee_tight P Lw _ bdy1 cl1 rs1 hlk1 st1 ht0_ctx rfl rfl (by rw [h1]; exact hg)
                    rw [h1] at hc1; simp only [isRet, Bool.false_eq_true, ↓reduceIte] at hc1
                    dsimp only [isRet, emptyLocalsHOLFinite, s2, s1, setVarHOLFinite] at hc0 hc1 hst1_clk ⊢
                    simp only [Bool.false_eq_true, ↓reduceIte]; omega
          · simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; exact absurd rfl hg.2
        | «break» | «continue» | error => simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; exact absurd rfl hg.2
        | timeOut => simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; exact absurd rfl hg.1
        | exception _ _ | finalFfi _ =>
          simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all
          have hc0 := (cScrMark0' vs0 bdy0 cl0 rs0 hlk0 st0 hs (by rw [h0]; exact hg)).1
          rw [h0] at hc0; dsimp only [emptyLocalsHOLFinite, isRet] at hc0 ⊢
          simp only [Bool.false_eq_true, ↓reduceIte]; omega

/-- Result-split `rlp_item_total(P, L)`: `4 * g + 2` returning, `4 * g + 22` non-returning. -/
theorem total_callee_tight (P L : BitVec 64) (T : Nat) :
    ∀ vs body callee rs, lookupCodeHOLFinite guestCtx.code.lookup (nm "rlp_item_total") vs = some (body, callee, rs) →
      ∀ s : PanSemStateFiniteExact 64 σ, InCtx s guestCtx → s.locals = callee →
        vs = [.val (.word P), .val (.word L)] →
        (Mpt.Leaves.itot s.memory s.be P).toNat = T →
        Good (evaluateHOLFiniteState s body).1 →
        s.clock ≤ (evaluateHOLFiniteState s body).2.clock +
          (if isRet (evaluateHOLFiniteState s body).1
           then rviWTight * cnt guestCtx.memaddrs P (min T L.toNat) + 2
           else rviWTight * cnt guestCtx.memaddrs P (min T L.toNat) + 22) := by
  intro vs body callee rs hl s hs hloc hvs hT hg
  subst hvs; rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, hAB, -, -, hA, hB⟩ := lookupCode_two code_rlp_item_total (by decide) hl
  simp only [List.cons.injEq, and_true] at hAB; obtain ⟨rfl, rfl⟩ := hAB
  have hp : ev s (lv (nm "p")) = some (.val (.word P)) := by rw [ev_lv, hloc]; exact hA
  have hlen : ev s (lv (nm "len")) = some (.val (.word L)) := by rw [ev_lv, hloc]; exact hB
  cases hev_all : evaluateHOLFiniteState s totalBody with
  | mk r_all t_all =>
    rw [hev_all] at hg; dsimp only at hg ⊢
    unfold totalBody at hev_all
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.decCall (nm "h") _ _ _ _)] at hev_all; dsimp only [evalListHOLFinite] at hev_all
    have hevs0 : @evalListHOLExact 64 σ _ s.toExact (fun a => Classical.propDecidable (s.memaddrs a)) [lv (nm "p"), lv (nm "len")] = some [.val (.word P), .val (.word L)] :=
      evs_cons hp (evs_cons hlen evs_nil)
    rw [hevs0, hs.1] at hev_all; dsimp only at hev_all
    split at hev_all; · simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; omega
    rename_i bdy0 cl0 rs0 hlk0
    split at hev_all; · simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; exact absurd rfl hg.1
    rename_i hclk0
    set st0 := callEntryStateHOLFinite s cl0
    have hst0_clk : st0.clock + 1 = s.clock := by simp [st0, callEntryStateHOLFinite]; omega
    cases h0 : evaluateHOLFiniteState st0 bdy0 with
    | mk r0 t0 =>
      rw [h0] at hev_all; dsimp only at hev_all
      cases r0 with
      | none => simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; exact absurd rfl hg.2
      | some r0' =>
        cases r0' with
        | returned v =>
          dsimp only at hev_all
          split at hev_all
          · obtain ⟨a, b, c, k, rfl, hab1, hab2, hca, hk1, hk9, hkab, hka, hhits, hhdr_clk⟩ :=
              hdr_ret_cost_hits _ bdy0 cl0 rs0 hlk0 st0 hs rfl P L rfl v (by rw [h0])
            rw [h0] at hhdr_clk; dsimp only at hhdr_clk
            have hspec := Mpt.Leaves.funSpec_rlp_item_header_tot (σ := σ) guestCtx_code _ bdy0 cl0 rs0 hlk0 st0 hs rfl (.returned _) (by rw [h0])
            rw [h0] at hspec
            obtain ⟨a', b', c', heqv, hab, _, _⟩ := hspec _ rfl P L rfl
            simp only [ValueHOL.rStruct.injEq, List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at heqv
            obtain ⟨rfl, rfl, rfl⟩ := heqv
            have hT' : a.toNat + b.toNat = T := by
              rw [← hT]; have hm : st0.memory = s.memory := rfl; have hbe : st0.be = s.be := rfl
              rw [hm, hbe] at hab
              rw [← hab, BitVec.toNat_add, Nat.mod_eq_of_lt (by have := L.isLt; omega)]
            have hmin : min T L.toNat = T := Nat.min_eq_left (by omega)
            have hgk : k ≤ cnt guestCtx.memaddrs P (min T L.toNat) := by
              rw [hmin, show T = k + (T - k) by omega, cnt_add]
              have := cnt_hits_ge k P hhits; omega
            have ht0_ctx : InCtx t0 guestCtx := by have := inCtx_eval (s := st0) hs bdy0; rw [h0] at this; exact this
            set s1 := setVarHOLFinite (nm "h") (.rStruct [.val (.word a), .val (.word b), .val (.word c)]) { t0 with locals := s.locals }
            have hh1 : ev s1 (lv (nm "h")) = some (.rStruct [.val (.word a), .val (.word b), .val (.word c)]) := by
              rw [ev_lv]; exact lk_set_self _ _ _
            have hp1 : ev s1 (lv (nm "p")) = some (.val (.word P)) := by
              rw [ev_lv, lk_set_ne _ _ (by decide)]; exact hp
            rw [evaluateHOLFiniteState_eq_evaluate_def s1 (.seq (.ite _ _ .skip) (.return _))] at hev_all; dsimp only at hev_all
            rw [evaluateHOLFiniteState_eq_evaluate_def s1 (.ite _ _ .skip)] at hev_all; dsimp only [evalHOLFinite] at hev_all
            have hcmp : @evalHOLExact 64 σ _ s1.toExact (fun a => Classical.propDecidable (s1.memaddrs a)) (.cmp .notEqual (.rfield 2 (lv (nm "h"))) (cw 0)) =
                some (.val (.word (if wordCmpHOL .notEqual c (BitVec.ofNat 64 0) then 1 else 0))) :=
              ev_cmp (ev_rfield hh1 2) (ev_cw s1 0)
            rw [hcmp] at hev_all
            by_cases hc0' : c = 0
            · subst hc0'
              rw [show wordCmpHOL .notEqual (0 : BitVec 64) (BitVec.ofNat 64 0) = false by decide] at hev_all
              simp only [Bool.false_eq_true, ↓reduceIte, evaluateHOLFiniteState_skip] at hev_all
              rw [evaluateHOLFiniteState_eq_evaluate_def s1 (.return _)] at hev_all; dsimp only [evalHOLFinite] at hev_all
              have hret_ev : @evalHOLExact 64 σ _ s1.toExact (fun a => Classical.propDecidable (s1.memaddrs a)) (.op .add [.rfield 0 (lv (nm "h")), .rfield 1 (lv (nm "h"))]) =
                  some (.val (.word (a + b))) := ev_add2 (ev_rfield hh1 0) (ev_rfield hh1 1)
              rw [hret_ev] at hev_all
              simp only [shapeOfHOLExact, Flapjack.Pancake.PanLang.sizeOfShapeWithContextHOL, show (1 : Nat) ≤ 32 by decide, ↓reduceIte, Prod.mk.injEq] at hev_all
              obtain ⟨rfl, rfl⟩ := hev_all
              dsimp only [isRet, s1, setVarHOLFinite, emptyLocalsHOLFinite] at hhdr_clk ⊢; simp only [↓reduceIte]
              unfold rviWTight; split at hhdr_clk <;> omega
            · have hc0'' : c ≠ 0#64 := hc0'
              have ht : wordCmpHOL .notEqual c (BitVec.ofNat 64 0) = true := by simp [wordCmpHOL, beq_false_of_ne hc0'']
              rw [ht] at hev_all; simp only [↓reduceIte, show (1 : BitVec 64) ≠ 0 by decide] at hev_all
              have hcntk : cnt guestCtx.memaddrs (P + a) b.toNat + k ≤ cnt guestCtx.memaddrs P (min T L.toNat) := by
                rw [hmin, ← hT', cnt_add, show P + BitVec.ofNat 64 a.toNat = P + a by rw [BitVec.ofNat_toNat, BitVec.setWidth_eq]]
                have hka' := hka hc0'
                rw [show a.toNat = k + (a.toNat - k) by omega, cnt_add]
                have := cnt_hits_ge k P hhits; omega
              have hevs1 : @evalListHOLExact 64 σ _ s1.toExact (fun a => Classical.propDecidable (s1.memaddrs a)) [.op .add [lv (nm "p"), .rfield 0 (lv (nm "h"))], .rfield 1 (lv (nm "h"))] =
                  some [.val (.word (P + a)), .val (.word b)] :=
                evs_cons (ev_add2 hp1 (ev_rfield hh1 0)) (evs_cons (ev_rfield hh1 1) evs_nil)
              cases hcall : evaluateHOLFiniteState s1 (callD (nm "rlp_validate_items")
                  [.op .add [lv (nm "p"), .rfield 0 (lv (nm "h"))], .rfield 1 (lv (nm "h"))]) with
              | mk rc tc =>
                rw [hcall] at hev_all; dsimp only at hev_all
                unfold callD at hcall; rw [evaluateHOLFiniteState_eq_evaluate_def s1 (.call _ _ _)] at hcall; dsimp only [evalListHOLFinite] at hcall
                rw [hevs1, show s1.code = guestCtx.code from ht0_ctx.1] at hcall; dsimp only at hcall
                split at hcall; · simp only [Prod.mk.injEq] at hcall; obtain ⟨rfl, rfl⟩ := hcall; simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; exact absurd rfl hg.2
                rename_i bdy1 cl1 rs1 hlk1
                split at hcall; · simp only [Prod.mk.injEq] at hcall; obtain ⟨rfl, rfl⟩ := hcall; simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; exact absurd rfl hg.1
                rename_i hclk1
                set st1 := callEntryStateHOLFinite s1 cl1
                have hst1_clk : st1.clock + 1 = s1.clock := by simp [st1, callEntryStateHOLFinite]; omega
                cases h1 : evaluateHOLFiniteState st1 bdy1 with
                | mk r1 t1 =>
                  rw [h1] at hcall
                  cases r1 with
                  | none => simp only [Prod.mk.injEq] at hcall; obtain ⟨rfl, rfl⟩ := hcall; simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; exact absurd rfl hg.2
                  | some r1' =>
                    cases r1' with
                    | returned v1 =>
                      dsimp only at hcall
                      split at hcall
                      · simp only [Prod.mk.injEq] at hcall; obtain ⟨rfl, rfl⟩ := hcall; dsimp only at hev_all
                        have hc1 := rvi_callee_tight (P + a) b _ bdy1 cl1 rs1 hlk1 st1 ht0_ctx rfl rfl (by rw [h1]; simp [Good])
                        rw [h1] at hc1; simp only [isRet, ↓reduceIte] at hc1
                        rw [evaluateHOLFiniteState_eq_evaluate_def { t1 with locals := s1.locals } (.return _)] at hev_all; dsimp only [evalHOLFinite] at hev_all
                        have hret_ev : @evalHOLExact 64 σ _ ({ t1 with locals := s1.locals }).toExact (fun a => Classical.propDecidable (({ t1 with locals := s1.locals }).memaddrs a))
                            (.op .add [.rfield 0 (lv (nm "h")), .rfield 1 (lv (nm "h"))]) = some (.val (.word (a + b))) :=
                          ev_add2 (ev_rfield hh1 0) (ev_rfield hh1 1)
                        rw [hret_ev] at hev_all
                        simp only [shapeOfHOLExact, Flapjack.Pancake.PanLang.sizeOfShapeWithContextHOL, show (1 : Nat) ≤ 32 by decide, ↓reduceIte, Prod.mk.injEq] at hev_all
                        obtain ⟨rfl, rfl⟩ := hev_all
                        dsimp only [isRet, emptyLocalsHOLFinite, s1, setVarHOLFinite] at hhdr_clk hc1 hst1_clk ⊢; simp only [↓reduceIte]
                        unfold rviWTight at hc1 ⊢; split at hhdr_clk <;> omega
                      · simp only [Prod.mk.injEq] at hcall; obtain ⟨rfl, rfl⟩ := hcall; simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; exact absurd rfl hg.2
                    | «break» | «continue» | error => simp only [Prod.mk.injEq] at hcall; obtain ⟨rfl, rfl⟩ := hcall; simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; exact absurd rfl hg.2
                    | timeOut => simp only [Prod.mk.injEq] at hcall; obtain ⟨rfl, rfl⟩ := hcall; simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; exact absurd rfl hg.1
                    | exception _ _ | finalFfi _ =>
                      simp only [Prod.mk.injEq] at hcall; obtain ⟨rfl, rfl⟩ := hcall; simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all
                      have hc1 := rvi_callee_tight (P + a) b _ bdy1 cl1 rs1 hlk1 st1 ht0_ctx rfl rfl (by rw [h1]; exact hg)
                      rw [h1] at hc1; simp only [isRet, Bool.false_eq_true, ↓reduceIte] at hc1
                      dsimp only [isRet, emptyLocalsHOLFinite, s1, setVarHOLFinite] at hhdr_clk hc1 hst1_clk ⊢
                      simp only [Bool.false_eq_true, ↓reduceIte]
                      unfold rviWTight at hc1 ⊢; split at hhdr_clk <;> omega
          · simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; exact absurd rfl hg.2
        | «break» | «continue» | error => simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; exact absurd rfl hg.2
        | timeOut => simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; exact absurd rfl hg.1
        | exception _ _ | finalFfi _ =>
          simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all
          have hc0 := (Rlp.HdrFast.hdr_callee_fast _ bdy0 cl0 rs0 hlk0 st0 hs (by rw [h0]; exact hg)).1
          rw [h0] at hc0; dsimp only [emptyLocalsHOLFinite, isRet] at hc0 ⊢
          simp only [Bool.false_eq_true, ↓reduceIte]
          have hhdr : Rlp.HdrFast.hdrPFast = 15 := by decide
          omega

theorem lc_step_tight :
    ∀ s : PanSemStateFiniteExact 64 σ, InCtx s guestCtx → LcI s → CondTrue s countCond →
      ∃ g, g ≤ lcPhi guestCtx.memaddrs s ∧
        (Good (evaluateHOLFiniteState s countLoopBody).1 →
          s.clock ≤ (evaluateHOLFiniteState s countLoopBody).2.clock +
            (if isContRes (evaluateHOLFiniteState s countLoopBody).1
             then rviWTight * g + 3 else rviWTight * g + 23)) ∧
        Hoare σ guestCtx (fun t => t = s) countLoopBody (fun r t => r = none ∨ r = some .continue →
          LcI t ∧ 1 ≤ g ∧ lcPhi guestCtx.memaddrs t + g ≤ lcPhi guestCtx.memaddrs s) := by
  intro s hs hI hcond
  obtain ⟨g, hgΦ, _, hhoare⟩ := lc_step_split s hs hI hcond
  obtain ⟨⟨O, ho, hOL⟩, C, hc⟩ := hI
  obtain ⟨w, hw, hw0⟩ := hcond
  obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
  rw [ev_lw ho] at hx; cases hx
  have hly : s.locals.lookup (nm "len") = some (.val (.word y)) := hy
  have hwl : wl s (nm "len") = y := wl_of hly
  have hOy : O.toNat < y.toNat := by simp only [wordCmpHOL, decide_eq_true_eq, BitVec.lt_def] at hxy; exact hxy
  set P := wl s (nm "p") with hP
  set L' := y - O with hL'
  have hL'n : L'.toNat = y.toNat - O.toNat := by rw [hL', BitVec.toNat_sub_of_le (by rw [BitVec.le_def]; omega)]
  set T := (Mpt.Leaves.itot s.memory s.be (P + O)).toNat with hT
  clear hgΦ hhoare
  have hΦs : lcPhi guestCtx.memaddrs s = cnt guestCtx.memaddrs (P + O) L'.toNat := by
    unfold lcPhi; rw [wl_of ho, hwl, hL'n]
  refine ⟨cnt guestCtx.memaddrs (P + O) (min T L'.toNat),
    by rw [hΦs]; exact cnt_mono_n _ _ (Nat.min_le_right _ _), ?_, ?_⟩
  · intro hg
    cases hev_all : evaluateHOLFiniteState s countLoopBody with
    | mk r_all t_all =>
      rw [hev_all] at hg; dsimp only at hg ⊢
      unfold countLoopBody at hev_all
      rw [evaluateHOLFiniteState_eq_evaluate_def s (.decCall (nm "total") _ _ _ _)] at hev_all; dsimp only at hev_all
      split at hev_all; · simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; omega
      rename_i vs hvs
      have hvs' : vs = [.val (.word (P + O)), .val (.word L')] := by
        change evs s _ = _ at hvs
        obtain ⟨x1, r1, rfl, e1, h1'⟩ := evs_cons_inv hvs
        obtain ⟨x2, r2, rfl, e2, h2'⟩ := evs_cons_inv h1'
        rw [evs_nil] at h2'; cases h2'
        obtain ⟨a1, b1, ha1, hb1, rfl⟩ := Inv.ev_add2_inv e1
        rw [ev_lw ho] at hb1; cases hb1
        have hp : s.locals.lookup (nm "p") = some (.val (.word a1)) := ha1
        have hPa : P = a1 := by rw [hP, wl_of hp]
        subst hPa; rw [ev_sub2 (ev_lw hly) (ev_lw ho)] at e2; cases e2; rfl
      subst hvs'; rw [hs.1] at hev_all
      split at hev_all; · simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; omega
      rename_i bdy cl rs hlk
      split at hev_all; · simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; exact absurd rfl hg.1
      rename_i hclk0
      set st0 := callEntryStateHOLFinite s cl
      have hst0_clk : st0.clock + 1 = s.clock := by simp [st0, callEntryStateHOLFinite]; omega
      have hT0 : (Mpt.Leaves.itot st0.memory st0.be (P + O)).toNat = T := hT.symm
      cases h0 : evaluateHOLFiniteState st0 bdy with
      | mk r0 t0 =>
        rw [h0] at hev_all; dsimp only at hev_all
        cases r0 with
        | none => simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; exact absurd rfl hg.2
        | some r0' =>
          cases r0' with
          | returned v =>
            dsimp only at hev_all
            split at hev_all
            · have hc0 := total_callee_tight (P + O) L' T _ bdy cl rs hlk st0 hs rfl rfl hT0 (by rw [h0]; simp [Good])
              rw [h0] at hc0; simp only [isRet, ↓reduceIte] at hc0
              have ht0_ctx : InCtx t0 guestCtx := by have := inCtx_eval (s := st0) hs bdy; rw [h0] at this; exact this
              have htail : Cost σ guestCtx (.seq (.assign .local (nm "off") (.op .add [lv (nm "off"), lv (nm "total")])) (.assign .local (nm "count") (.op .add [lv (nm "count"), cw 1]))) 0 :=
                (cost_seq (cost_assign _ _ _) (cost_assign _ _ _)).mono (by omega)
              have htail_res : (evaluateHOLFiniteState (setVarHOLFinite (nm "total") v { t0 with locals := s.locals })
                  (.seq (.assign .local (nm "off") (.op .add [lv (nm "off"), lv (nm "total")]))
                    (.assign .local (nm "count") (.op .add [lv (nm "count"), cw 1])))).1 = r_all := congrArg Prod.fst hev_all
              have htail_clk : (evaluateHOLFiniteState (setVarHOLFinite (nm "total") v { t0 with locals := s.locals })
                  (.seq (.assign .local (nm "off") (.op .add [lv (nm "off"), lv (nm "total")]))
                    (.assign .local (nm "count") (.op .add [lv (nm "count"), cw 1])))).2.clock = t_all.clock := congrArg (fun p => p.2.clock) hev_all
              have hc2 := (htail (setVarHOLFinite (nm "total") v { t0 with locals := s.locals }) ht0_ctx (by rw [htail_res]; exact hg)).1
              rw [htail_clk] at hc2
              dsimp only [setVarHOLFinite] at hc0 hc2 ⊢
              cases isContRes r_all <;> simp only [Bool.false_eq_true, ↓reduceIte] <;> omega
            · simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; exact absurd rfl hg.2
          | «break» | «continue» | error => simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; exact absurd rfl hg.2
          | timeOut => simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; exact absurd rfl hg.1
          | exception _ _ | finalFfi _ =>
            simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all
            have hc0 := total_callee_tight (P + O) L' T _ bdy cl rs hlk st0 hs rfl rfl hT0 (by rw [h0]; exact hg)
            rw [h0] at hc0; simp only [isRet, Bool.false_eq_true, ↓reduceIte] at hc0
            dsimp only [isContRes, emptyLocalsHOLFinite] at hc0 ⊢
            simp only [Bool.false_eq_true, ↓reduceIte]; omega
  · refine hoare_decCallS (total_ret guestCtx_code) ?_
    intro t _ ht vs hvs callee v st hR _ _
    cases ht
    obtain ⟨x1, r1, rfl, e1, h1'⟩ := evs_cons_inv hvs
    obtain ⟨x2, r2, rfl, e2, h2'⟩ := evs_cons_inv h1'
    rw [evs_nil] at h2'; cases h2'
    obtain ⟨a1, b1, ha1, hb1, rfl⟩ := Inv.ev_add2_inv e1
    rw [ev_lw ho] at hb1; cases hb1
    have hp : s.locals.lookup (nm "p") = some (.val (.word a1)) := ha1
    have hPa : P = a1 := by rw [hP, wl_of hp]
    subst hPa; rw [ev_sub2 (ev_lw hly) (ev_lw ho)] at e2; cases e2
    obtain ⟨T', rfl, hT', hT1, hTL, hhit⟩ := hR _ rfl (P + O) L' rfl
    have hTT : T'.toNat = T := by rw [hT, hT']; rfl
    have hmin : min T L'.toNat = T := Nat.min_eq_left (by omega)
    let s1 := setVarHOLFinite (nm "total") (.val (.word T')) { st with locals := s.locals }
    have k1 : ∀ x, x ≠ nm "total" → s1.locals.lookup x = s.locals.lookup x := fun x hx => (lk_set_ne _ _ (Ne.symm hx)).trans rfl
    refine hoare_seq (R := fun r u => r = none ∧ u = setVarHOLFinite (nm "off") (.val (.word (O + T'))) s1)
      (hoare_assign fun u _ hu v' hv' _ => by
        subst hu; rw [ev_add2 (ev_lw ((k1 _ (by decide)).trans ho)) (ev_lw (lk_set_self _ _ _))] at hv'; cases hv'; exact ⟨rfl, rfl⟩)
      (fun _ _ _ hr _ h => absurd h.1 hr) ?_
    refine hoare_assign fun u _ ⟨_, hu⟩ v' hv' _ _ => ?_
    subst hu
    set u := setVarHOLFinite (nm "off") (.val (.word (O + T'))) s1 with hu
    have hcu : u.locals.lookup (nm "count") = some (.val (.word C)) := by rw [hu, lk_set_ne _ _ (by decide)]; exact (k1 _ (by decide)).trans hc
    rw [ev_add2 (ev_lw hcu) (ev_cw _ 1)] at hv'; cases hv'
    set w := setVarHOLFinite (nm "count") (.val (.word (C + BitVec.ofNat 64 1))) u with hw'
    have hOT : (O + T').toNat = O.toNat + T := by rw [BitVec.toNat_add, hTT, Nat.mod_eq_of_lt (by have := y.isLt; omega)]
    have lw : ∀ x, x ≠ nm "count" → x ≠ nm "off" → x ≠ nm "total" →
        (w.locals.resVarEq (nm "total", s.locals.lookup (nm "total"))).lookup x = s.locals.lookup x := by
      intro x h1 h2 h3; rw [lookup_resVarEq_ne _ _ (Ne.symm h3), hw', lk_set_ne _ _ (Ne.symm h1), hu, lk_set_ne _ _ (Ne.symm h2)]; exact k1 x h3
    have woff : (w.locals.resVarEq (nm "total", s.locals.lookup (nm "total"))).lookup (nm "off") = some (.val (.word (O + T'))) := by
      rw [lookup_resVarEq_ne _ _ (by decide), hw', lk_set_ne _ _ (by decide), hu]; exact lk_set_self _ _ _
    have wcnt : (w.locals.resVarEq (nm "total", s.locals.lookup (nm "total"))).lookup (nm "count") = some (.val (.word (C + BitVec.ofNat 64 1))) := by
      rw [lookup_resVarEq_ne _ _ (by decide), hw']; exact lk_set_self _ _ _
    have wlen := lw (nm "len") (by decide) (by decide) (by decide)
    have wp := lw (nm "p") (by decide) (by decide) (by decide)
    refine ⟨⟨⟨O + T', woff, by unfold wl; rw [wlen, hly]; simp only; omega⟩, _, wcnt⟩, ?_, ?_⟩
    · rw [hmin, show T = 1 + (T - 1) by omega, cnt_add, cnt_one _ _ hhit]; omega
    · have hΦt : lcPhi guestCtx.memaddrs { w with locals := w.locals.resVarEq (nm "total", s.locals.lookup (nm "total")) } =
          cnt guestCtx.memaddrs (P + (O + T')) (y.toNat - (O + T').toNat) := by
        unfold lcPhi; rw [wl_of (wp.trans hp), wl_of woff, wl_of (wlen.trans hly)]
      rw [hΦt, hΦs, hmin]
      have e : L'.toNat = T + (L'.toNat - T) := by omega
      conv => rhs; rw [e, cnt_add]
      have e2 : P + (O + T') = P + O + BitVec.ofNat 64 T := by rw [← hTT, BitVec.ofNat_toNat, BitVec.setWidth_eq, BitVec.add_assoc]
      rw [e2, hOT, show y.toNat - (O.toNat + T) = L'.toNat - T by omega]; omega

/-- **`8 * Hspan + 24 = 2,013,265,944`** (down from `23 * Hspan + 22 = 5,788,139,542`, a `2.875×` drop!). -/
def bLcTight : Nat := (rviWTight + 3 + 1) * Hspan + 23 + 1

theorem lc_callee_hspan_tight : Inv.CalleeCostP σ guestCtx (nm "rlp_list_count") LenHspan bLcTight := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, rfl, -, -, hA, hB⟩ := lookupCode_two code_rlp_list_count (by decide) hl
  unfold countBody bLcTight
  refine Inv.costP_dec fun s _ ⟨hloc, P, L, hvs, hL⟩ v hv _ => ?_
  simp only [List.cons.injEq, and_true] at hvs; obtain ⟨rfl, rfl⟩ := hvs
  rw [ev_cw] at hv; cases hv
  refine Inv.costP_dec fun s' _ hs' v hv _ => ?_
  subst hs'; rw [ev_cw] at hv; cases hv
  refine Inv.costP_seq (Bb := 0) (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))
  intro t ht hteq hgood; subst hteq
  set s0 := setVarHOLFinite (nm "off") (.val (.word (BitVec.ofNat 64 0))) (setVarHOLFinite (nm "count") (.val (.word (BitVec.ofNat 64 0))) s)
  have hI : LcI s0 := ⟨⟨BitVec.ofNat 64 0, lk_set_self _ _ _, by simp⟩, BitVec.ofNat 64 0, by rw [lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _⟩
  have hPhi : lcPhi guestCtx.memaddrs s0 ≤ Hspan := by
    unfold lcPhi
    have hlen : s0.locals.lookup (nm "len") = some (.val (.word L)) := by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), hloc]; exact hB
    rw [wl_of hlen, wl_of (lk_set_self _ _ _)]
    have := cnt_le_n guestCtx.memaddrs (wl s0 (nm "p") + BitVec.ofNat 64 0) (L.toNat - (BitVec.ofNat 64 0).toNat)
    have h0 : (BitVec.ofNat 64 0).toNat = 0 := rfl; omega
  have haux := costP_while_pot_split_aux (X := guestCtx) (I := LcI) (c := countCond) (body := countLoopBody)
    (lcPhi guestCtx.memaddrs) rviWTight 3 23 countLoopBody_noBrk (fun _ h => h) (fun _ => rfl)
    lc_step_tight (lcPhi guestCtx.memaddrs s0 + 1) s0 ht hI (Nat.lt_succ_self _) hgood
  have hmul := Nat.mul_le_mul_left (rviWTight + 3 + 1) hPhi
  omega

#eval ("bLcTight", bLcTight)

end InitECandidate.Solver.Tight2

#print axioms InitECandidate.Solver.Tight2.lc_callee_hspan_tight
