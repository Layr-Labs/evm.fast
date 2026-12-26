import InitECandidate.Solver.Ssz.Mk
import InitECandidate.Solver.Copy.Tiny
import InitECandidate.Solver.AddrDec.RuleK
import InitECandidate.Solver.Band.Rules
import InitECandidate.Solver.MemSafe.Aw.Sha
import InitECandidate.Solver.MemSafe.Ssz.Clog
import InitECandidate.Solver.Tight.Analyzer
import InitECandidate.Solver.Walk.HFind23

/-!
# Tight unconditional bounds for `ceil_log2`, `sha256_pair` hit, and `merkleize`

* `ceil_log2_cost_fast`: `ceil_log2(n)` runs at most `65` iterations (down from `2^64 + 1`) because
  `wordShiftHOL .lsl 1 d` fails once `d ≥ 64`, and any returning call yields a word `≤ 64`
  (`ceil_log2_ret_le64`).
* `sha256_pair_hit_a`: any returning call `sha256_pair(A, B, O)` reads `A + 0` in its very first
  statement (`w0`), so `Hit guestCtx.memaddrs A`.
* `mkInner` strides `buf + j * 64` by `64` bytes per iteration, bounding `mkInner` by
  `(2^35 + 8 + 63) / 64 + 1 = 2^29 + 2` iterations (`1.074 × 10^9` instead of `3.69 × 10^{19}`).
* `mkPad` loops `d < target ≤ 64`, so at most `65` iterations (`130` instead of `3.69 × 10^{19}`).
* Together with `Tight.state`'s `memcpy`/`memzero` (`1.374 × 10^{11}`) and `Copy.Tiny.memcpy_tiny 32`
  (`19`), `merkleize` drops from `2.767 × 10^{21}` to `3.447 × 10^{11}` (`8.03 billion×` reduction).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Ssz.MerkleFast
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Ssz
open InitECandidate.Solver.Copy.Tiny
open InitECandidate.Solver.AddrDec

variable {σ : Type}

/-! ## `ceil_log2`: cost `65` and return value `≤ 64` -/

private theorem clCond_d_lt64 {s : PanSemStateFiniteExact 64 σ} {D : BitVec 64}
    (hd : s.locals.lookup (nm "d") = some (.val (.word D)))
    (hc : CondTrue s MemSafe.Ssz.clCond) : D.toNat < 64 := by
  obtain ⟨w, hw, -⟩ := hc
  simp only [MemSafe.Ssz.clCond, evalHOLFinite, evalHOLExact] at hw
  split at hw
  · rename_i x y hx hy
    simp only [evalHOLExact, cw] at hx
    split at hx
    · rename_i lw rw' hlw hrw'
      simp only [evalHOLExact, lv] at hrw'
      change s.locals.lookup (nm "d") = some (.val (.word rw')) at hrw'
      rw [hd] at hrw'
      simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hrw'
      subst hrw'
      unfold wordShiftHOL at hx
      split at hx
      · simp at hx
      · rename_i hlt
        by_cases h0 : D.toNat = 0 <;> omega
    · simp at hx
  · simp at hw

private theorem cl_while_cost :
    Inv.CostP σ guestCtx
      (fun s => ∃ D : BitVec 64, s.locals.lookup (nm "d") = some (.val (.word D)) ∧ D.toNat ≤ 64)
      (.while MemSafe.Ssz.clCond (.assign .local (nm "d") (.op .add [lv (nm "d"), cw 1])))
      ((64 + 1) * (0 + 1)) := by
  let μ : PanSemStateFiniteExact 64 σ → Nat := fun s =>
    match s.locals.lookup (nm "d") with
    | some (.val (.word D)) => 64 - D.toNat
    | _ => 0
  have hst : Steps σ (nm "d") (stepFun true) (.assign .local (nm "d") (.op .add [lv (nm "d"), cw 1])) :=
    stepsB_sound (nm "d") true _ rfl
  have hsucc : ∀ D : BitVec 64, D.toNat < 64 → (D + 1).toNat = D.toNat + 1 := by
    intro D hD
    rw [BitVec.toNat_add, show (1 : BitVec 64).toNat = 1 from rfl, Nat.mod_eq_of_lt (by omega)]
  refine Inv.costP_while μ 64 (fun _ h => h) (fun _ => rfl) (Inv.costP_of_cost (cost_assign _ _ _)) ?_ ?_ ?_
  · intro s _ ⟨⟨D, hd, _⟩, hc⟩ _ hexit
    have hlt := clCond_d_lt64 hd hc
    have hd' := hst s D hd hexit
    simp only [stepFun, if_true] at hd'
    exact ⟨D + 1, hd', by rw [hsucc D hlt]; omega⟩
  · intro s _ ⟨D, hd, _⟩ _
    simp only [μ, hd]; omega
  · intro k s _ ⟨⟨D, hd, _⟩, hc, hk⟩ _ hexit
    have hlt := clCond_d_lt64 hd hc
    have hd' := hst s D hd hexit
    simp only [stepFun, if_true] at hd'
    subst hk
    simp only [μ, hd', hd, hsucc D hlt]
    omega

theorem ceil_log2_cost_fast : CalleeCost σ guestCtx (nm "ceil_log2") 65 := by
  intro vs actual callee rs lookup
  obtain ⟨ps, hc⟩ := SourceCost.lookupCode_some lookup
  rw [guestCtx_code, MemSafe.Ssz.code_ceil_log2] at hc
  have hb : actual = MemSafe.Ssz.clBody := (congrArg (fun e => e.2.1) (Option.some.inj hc)).symm
  rw [hb]
  apply Inv.cost_of_costP_true
  unfold MemSafe.Ssz.clBody
  refine Inv.costP_dec fun s _ _ v hv _ => ?_
  rw [ev_cw] at hv; cases hv
  refine (Inv.costP_seq (R := fun _ => True) (cl_while_cost.pre ?_) (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_return _))).mono (by decide)
  rintro t _ rfl
  exact ⟨BitVec.ofNat 64 0, lk_set_self _ _ _, by decide⟩

theorem ceil_log2_ret_le64 :
    FunSpec σ guestCtx (nm "ceil_log2") (fun _ _ r _ => ∀ v, r = .returned v →
      ∃ D : BitVec 64, v = .val (.word D) ∧ D.toNat ≤ 64) := by
  intro vs body callee rs hl s0 hs0 hloc r hr v hv
  subst hv
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -⟩ := lookupCode_one MemSafe.Ssz.code_ceil_log2 hl
  let I : PanSemStateFiniteExact 64 σ → Prop := fun s =>
    ∃ D : BitVec 64, s.locals.lookup (nm "d") = some (.val (.word D)) ∧ D.toNat ≤ 64
  have hst : Steps σ (nm "d") (stepFun true) (.assign .local (nm "d") (.op .add [lv (nm "d"), cw 1])) :=
    stepsB_sound (nm "d") true _ rfl
  have hsucc : ∀ D : BitVec 64, D.toNat < 64 → (D + 1).toNat = D.toNat + 1 := by
    intro D hD
    rw [BitVec.toNat_add, show (1 : BitVec 64).toNat = 1 from rfl, Nat.mod_eq_of_lt (by omega)]
  have hnb : ∀ t : PanSemStateFiniteExact 64 σ,
      (evaluateHOLFiniteState t (.assign .local (nm "d") (.op .add [lv (nm "d"), cw 1]))).1 ≠ some .break :=
    Copy.nb_assign _ _
  have hnr : ∀ t : PanSemStateFiniteExact 64 σ, ∀ w,
      (evaluateHOLFiniteState t (.assign .local (nm "d") (.op .add [lv (nm "d"), cw 1]))).1 ≠ some (.returned w) := by
    intro t w
    rw [evaluateHOLFiniteState_eq_evaluate_def]
    dsimp only
    split <;> (try split) <;> (try split) <;> simp
  have hbody : Hoare σ guestCtx (fun _ => True) MemSafe.Ssz.clBody
      (fun r' _ => ∀ v', r' = some (.returned v') → ∃ D : BitVec 64, v' = .val (.word D) ∧ D.toNat ≤ 64) := by
    unfold MemSafe.Ssz.clBody
    refine hoare_dec fun s _ _ w hw _ => ?_
    rw [ev_cw] at hw; cases hw
    refine hoare_seq (R := fun r' t => r' = none ∧ I t) ?_
      (fun _ _ _ hr' _ h => absurd h.1 hr') (hoare_pre ?_ fun _ _ h => h.2)
    · refine hoare_pre (P := I) ?_ (by rintro t _ rfl; exact ⟨BitVec.ofNat 64 0, lk_set_self _ _ _, by decide⟩)
      refine hoare_while (fun _ h => h) ?_ (fun _ _ hi _ => ⟨rfl, hi⟩)
      intro t _ ⟨⟨D, hd, _⟩, hc⟩ _
      have hlt := clCond_d_lt64 hd hc
      refine ⟨fun h => ⟨D + 1, by simpa [stepFun] using hst t D hd (Or.inl h), by rw [hsucc D hlt]; omega⟩,
        fun h => ⟨D + 1, by simpa [stepFun] using hst t D hd (Or.inr h), by rw [hsucc D hlt]; omega⟩,
        fun h => absurd h (hnb t),
        fun w h => absurd h (hnr t w)⟩
    · refine hoare_return fun t _ ⟨D, hd, hD⟩ w hw _ hret => ?_
      rw [ev_lv, hd] at hw; cases hw
      cases hret
      exact ⟨D, rfl, hD⟩
  have hres := hbody s0 hs0 trivial (by rw [hr]; trivial)
  rw [hr] at hres
  exact hres v rfl

/-! ## `max`: return value `≤ 64` when both arguments `≤ 64` -/

private def maxBody : ProgHOL 64 :=
  .seq (.ite (.cmp .lower (lv (nm "b")) (lv (nm "a"))) (.return (lv (nm "a"))) .skip) (.return (lv (nm "b")))

private theorem code_max : guestCode (nm "max") =
    some ([(nm "a", .one), (nm "b", .one)], maxBody, .one) := by
  have hm : Guest.Software.guestFn_max ∈ Guest.Software.guestAst :=
    List.getElem_mem (l := Guest.Software.guestAst) (n := 32) (by decide +kernel)
  apply code_of_entry hm ⟨_, rfl⟩
  conv => lhs; cbv
  conv => rhs; cbv

theorem max_ret_le64 :
    FunSpec σ guestCtx (nm "max") (fun vs _ r _ => ∀ A B : BitVec 64,
      vs = [.val (.word A), .val (.word B)] → A.toNat ≤ 64 → B.toNat ≤ 64 →
      ∀ v, r = .returned v → ∃ D : BitVec 64, v = .val (.word D) ∧ D.toNat ≤ 64) := by
  intro vs body callee rs hl s0 hs0 hloc r hr A B hvs hA hB v hv
  subst hvs hv
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A', B', hlist, -, -, hA', hB'⟩ := lookupCode_two code_max (by decide) hl
  simp only [List.cons.injEq, and_true] at hlist
  obtain ⟨rfl, rfl⟩ := hlist
  have ha : s0.locals.lookup (nm "a") = some (.val (.word A)) := by rw [hloc]; exact hA'
  have hb : s0.locals.lookup (nm "b") = some (.val (.word B)) := by rw [hloc]; exact hB'
  have hbody : Hoare σ guestCtx (fun t => t.locals.lookup (nm "a") = some (.val (.word A)) ∧
        t.locals.lookup (nm "b") = some (.val (.word B))) maxBody
      (fun r' _ => ∀ v', r' = some (.returned v') → ∃ D : BitVec 64, v' = .val (.word D) ∧ D.toNat ≤ 64) := by
    unfold maxBody
    refine hoare_seq (R := fun r' t => (r' = none → t.locals.lookup (nm "b") = some (.val (.word B))) ∧
        ∀ v', r' = some (.returned v') → ∃ D : BitVec 64, v' = .val (.word D) ∧ D.toNat ≤ 64)
      ?_ (fun _ _ _ _ _ h => h.2) (hoare_pre ?_ fun _ _ h => h.1 rfl)
    · refine hoare_ite ?_ (hoare_skip fun _ _ hp => ⟨fun _ => hp.1.2, fun _ h => by cases h⟩)
      refine hoare_return fun t _ ⟨⟨ha', _⟩, _⟩ w hw => ⟨fun h => (by cases h), fun v' hv' => ?_⟩
      rw [ev_lv, ha'] at hw; cases hw
      simp only [Option.some.injEq, PanSemResultExact.returned.injEq] at hv'
      subst hv'
      exact ⟨A, rfl, hA⟩
    · refine hoare_return fun t _ hb' w hw v' hv' => ?_
      rw [ev_lv, hb'] at hw; cases hw
      simp only [Option.some.injEq, PanSemResultExact.returned.injEq] at hv'
      subst hv'
      exact ⟨B, rfl, hB⟩
  have hres := hbody s0 hs0 ⟨ha, hb⟩ (by rw [hr]; trivial)
  rw [hr] at hres
  exact hres v rfl

/-! ## `sha256_pair`: returning call hits `input_a` (`vs[0]?`) -/

private theorem shaBody_shape :
    ∃ e1 e2 e3 rest, MemSafe.Aw.shaBody =
      ProgHOL.dec (nm "w0") .one
        (ExpHOL.op .or [ExpHOL.shift .lsl (ExpHOL.loadByte (ExpHOL.op .add [lv MemSafe.Aw.shaInA, cw 0])) (cw 24), e1, e2, e3])
        rest := by
  have h : (match MemSafe.Aw.shaBody with
      | .dec x .one (.op .or [.shift .lsl (.loadByte (.op .add [.var .local y, .const c0])) (.const c24), _, _, _]) _ =>
          x == nm "w0" && y == MemSafe.Aw.shaInA && c0 == 0 && c24 == 24
      | _ => false) = true := by
    unfold MemSafe.Aw.shaBody
    decide_cbv
  cases hsb : MemSafe.Aw.shaBody with
  | dec x sh e rest =>
    rw [hsb] at h
    cases sh <;> try simp at h
    cases e with
    | op o es =>
      cases o <;> try simp at h
      rcases es with _ | ⟨a, _ | ⟨e1, _ | ⟨e2, _ | ⟨e3, _ | _⟩⟩⟩⟩ <;> try simp at h
      cases a with
      | shift sh' e' c24 =>
        cases sh' <;> try simp at h
        cases e' with
        | loadByte ea =>
          cases ea with
          | op o2 es2 =>
            cases o2 <;> try simp at h
            rcases es2 with _ | ⟨va, _ | ⟨vc0, _ | _⟩⟩ <;> try simp at h
            cases va with
            | var k y =>
              cases k <;> try simp at h
              cases vc0 with
              | const c0 =>
                cases c24 with
                | const c24v =>
                  simp only [Bool.and_eq_true, beq_iff_eq] at h
                  obtain ⟨⟨⟨rfl, rfl⟩, rfl⟩, rfl⟩ := h
                  exact ⟨e1, e2, e3, rest, rfl⟩
                | _ => simp at h
              | _ => simp at h
            | _ => simp at h
          | _ => simp at h
        | _ => simp at h
      | _ => simp at h
    | _ => simp at h
  | _ => rw [hsb] at h; simp at h

theorem sha256_pair_hit_a :
    FunSpec σ guestCtx (nm "sha256_pair") (fun vs _ r _ => ∀ w, r = .returned w →
      ∀ A : BitVec 64, vs[0]? = some (.val (.word A)) → Hit guestCtx.memaddrs A) := by
  classical
  intro vs body callee rs hl s0 hs0 hloc r hr w hw A hA
  subst hw
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A', B', C', rfl, -, -, -, ha', -, -⟩ :=
    lookupCode_three MemSafe.Aw.code_sha256_pair (by decide) (by decide) (by decide) hl
  simp only [List.getElem?_cons_zero, Option.some.injEq] at hA
  subst hA
  obtain ⟨e1, e2, e3, rest, hsb⟩ := shaBody_shape
  have ha0 : s0.locals.lookup MemSafe.Aw.shaInA = some (.val (.word A)) := by rw [hloc]; exact ha'
  have hbody : Hoare σ guestCtx (fun s => s = s0) MemSafe.Aw.shaBody (fun _ _ => Hit guestCtx.memaddrs A) := by
    rw [hsb]
    refine hoare_dec fun s _ hs v hev _ => ?_
    subst s
    have hhit : Hit guestCtx.memaddrs A := by
      -- Peel `.op .or [a, e1, e2, e3]`
      have h0 : ∃ v0, ev s0 (ExpHOL.shift .lsl (ExpHOL.loadByte (ExpHOL.op .add [lv MemSafe.Aw.shaInA, cw 0])) (cw 24)) = some v0 := by
        unfold ev at hev
        rw [evalHOLExact.eq_def] at hev
        dsimp only at hev
        cases hl0 : evalListHOLExact s0.toExact
            [ExpHOL.shift .lsl (ExpHOL.loadByte (ExpHOL.op .add [lv MemSafe.Aw.shaInA, cw 0])) (cw 24), e1, e2, e3] with
        | none => rw [hl0] at hev; simp at hev
        | some vs' =>
          rw [evalListHOLExact.eq_def] at hl0
          dsimp only at hl0
          cases he0 : evalHOLExact s0.toExact
              (ExpHOL.shift .lsl (ExpHOL.loadByte (ExpHOL.op .add [lv MemSafe.Aw.shaInA, cw 0])) (cw 24)) with
          | none => rw [he0] at hl0; simp at hl0
          | some v0 => exact ⟨v0, he0⟩
      obtain ⟨v0, hv0⟩ := h0
      -- Peel `.shift .lsl b (cw 24)`
      have hlb : ∃ vlb, ev s0 (ExpHOL.loadByte (ExpHOL.op .add [lv MemSafe.Aw.shaInA, cw 0])) = some vlb := by
        unfold ev at hv0
        rw [evalHOLExact.eq_def] at hv0
        dsimp only at hv0
        cases hb0 : evalHOLExact s0.toExact (ExpHOL.loadByte (ExpHOL.op .add [lv MemSafe.Aw.shaInA, cw 0])) with
        | none => rw [hb0] at hv0; simp at hv0
        | some vlb => exact ⟨vlb, hb0⟩
      obtain ⟨vlb, hvlb⟩ := hlb
      -- Peel `.loadByte (.op .add [lv shaInA, cw 0])`
      have hadd : ev s0 (ExpHOL.op .add [lv MemSafe.Aw.shaInA, cw 0]) = some (.val (.word A)) := by
        have := ev_add2 (s := s0) (ev_lw ha0) (ev_cw s0 0)
        simpa [BitVec.add_zero] using this
      unfold ev at hvlb hadd
      rw [evalHOLExact.eq_def] at hvlb
      dsimp only at hvlb
      rw [hadd] at hvlb
      dsimp only at hvlb
      unfold panMemLoadByteHOL at hvlb
      dsimp only at hvlb
      split at hvlb
      · rename_i hmem
        exact Or.inr (hs0.2.1 ▸ hmem)
      · simp at hvlb
    exact fun _ _ _ _ => hhit
  exact hbody s0 hs0 rfl (by rw [hr]; trivial)

/-! ## `merkleize` with stride-64 `mkInner`, `≤ 64` `mkPad`, `ceil_log2 = 65`, and `Tight` / `Copy.Tiny` -/

private abbrev shaCallP : Nat := 1 + 0 + 0
private abbrev mkInnerStride : Nat := (2 ^ 35 + 8 + (64 - 1)) / 64 + 1
abbrev mkInnerP : Nat := mkInnerStride * (shaCallP + 1)
abbrev mkRedP : Nat := (64 + 1) * (mkInnerP + 1)
abbrev mkPadP : Nat := (64 + 1) * (shaCallP + 1)
private abbrev copyTightP : Nat := 9663676429
private abbrev copy32P : Nat := tinyCopy 32

private theorem mkInner_hit :
    ∀ t : PanSemStateFiniteExact 64 σ, InCtx t guestCtx → Completes t mkInner →
      ∃ R I : BitVec 64, t.locals.lookup (nm "buf") = some (.val (.word R)) ∧
        t.locals.lookup (nm "j") = some (.val (.word I)) ∧
        Hit guestCtx.memaddrs (R + I * BitVec.ofNat 64 64) := by
  intro t ht hc
  let G : Prop := ∃ R I : BitVec 64, t.locals.lookup (nm "buf") = some (.val (.word R)) ∧
    t.locals.lookup (nm "j") = some (.val (.word I)) ∧
    Hit guestCtx.memaddrs (R + I * BitVec.ofNat 64 64)
  have H : Hoare σ guestCtx (fun s => s = t) mkInner (fun r _ => r = none ∨ r = some .continue → G) := by
    unfold mkInner
    refine hoare_seq (R := fun r _ => r = none ∧ G) ?_ (fun _ _ _ hr _ h => absurd h.1 hr)
      (fun _ _ hp _ _ => hp.2)
    refine hoare_callD sha256_pair_hit_a ?_
    intro s _ hs vs hvs _ v _ hR _
    subst hs
    refine ⟨rfl, ?_⟩
    obtain ⟨v0, vs1, rfl, h0, -⟩ := Spec.evs_cons_inv hvs
    obtain ⟨R, Y, hR', hY, rfl⟩ := Spec.Inv.ev_add2_inv h0
    obtain ⟨I, C, hI, hC, hY'⟩ := Spec.Inv.ev_mul2_inv hY
    rw [ev_cw] at hC
    simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hC hY'
    subst hC hY'
    exact ⟨R, I, hR', hI, hR v rfl _ rfl⟩
  exact H t ht rfl (by rcases hc with h | h <;> rw [h] <;> trivial) hc

private theorem sha256_pair_cost : CalleeCost σ guestCtx (nm "sha256_pair") 0 :=
  calleeCost_of_tbl (Shards.finalState_sound_guest (σ := σ)).1 (by decide_cbv)

private theorem mkInner_body_cost : Cost σ guestCtx mkInner shaCallP := by
  unfold mkInner shaCallP
  exact cost_seq (cost_call (Bh := 0) sha256_pair_cost (by intro _ _ _ _ h; cases h)) (cost_assign _ _ _)

private theorem mkInner_while_cost :
    Cost σ guestCtx (.while (.cmp .less (lv (nm "j")) (lv (nm "half"))) mkInner) mkInnerP := by
  obtain ⟨L, hL, ⟨lo, hdom⟩, -, hL35⟩ := guestCtx_bounded
  have hLs : L + alignSlack 64 ≤ 2 ^ 64 := by unfold addrStepMax at hL; omega
  have hsl : alignSlack 64 = 8 := by decide
  refine Cost.mono (cost_while_addrM (strideAddr (nm "buf") (nm "j") 64) lo (L + alignSlack 64) 64 64
    (by decide) (by unfold addrStepMax at hL; omega) mkInner_body_cost (fun _ => rfl) ?_) ?_
  · intro t ht hc
    obtain ⟨R, I, hR, hI, hm⟩ := mkInner_hit t ht hc
    have hI' := stepsB_sound (σ := σ) (nm "j") true mkInner (by decide_cbv) t I hI hc
    have hR' := keepsB_sound (σ := σ) (nm "buf") mkInner (by decide_cbv) t
      (by rcases hc with h | h <;> simp [LoopExit, h])
    refine ⟨R + I * BitVec.ofNat 64 64, by unfold strideAddr wordLocal; rw [hR, hI],
      hit_offset hdom hLs hm, BitVec.ofNat 64 64, by decide, by decide, ?_⟩
    unfold strideAddr wordLocal
    rw [hR', hR, hI']
    simp only [stepFun, if_true]
    congr 1
    rw [BitVec.add_mul, BitVec.add_assoc]
    congr 2
  · rw [hsl]; unfold mkInnerP mkInnerStride
    exact Nat.mul_le_mul_right _ (Nat.succ_le_succ (Nat.div_le_div_right (by omega)))

private def bitLength (n : Nat) : Nat := if n = 0 then 0 else n.log2 + 1

private theorem half_decreases {n : Nat} (hn : n ≠ 0) : bitLength (n / 2) < bitLength n := by
  by_cases h : n / 2 = 0
  · simp [bitLength, h, hn]
  have hpow := Nat.lt_log2_self (n := n)
  rw [Nat.pow_succ] at hpow
  have hlt := (Nat.log2_lt h).2 (by omega : n / 2 < 2 ^ n.log2)
  simpa [bitLength, h, hn] using hlt

private theorem mkOuter_cost : Cost σ guestCtx mkOuter mkInnerP := by
  unfold mkOuter
  exact Cost.mono (cost_dec (cost_dec (cost_seq mkInner_while_cost (cost_assign _ _ _)))) (by omega)

private theorem mkRed_cost :
    Cost σ guestCtx (.while (.cmp .less (cw 1) (lv (nm "cur"))) mkOuter) mkRedP := by
  have hc : NonzeroCond σ (nm "cur") (.cmp .less (cw 1) (lv (nm "cur"))) := nonzeroVar_sound (by decide)
  have hstep : Steps σ (nm "cur") (fun n => n >>> (1 : Nat)) mkOuter :=
    stepsShrB_sound (nm "cur") (1 : BitVec 64) _ (by decide_cbv)
  refine cost_while (fun s => bitLength (wordOf s (nm "cur"))) 64 mkOuter_cost ?_ ?_
  · intro s _ hg
    obtain ⟨v, hv, hv0⟩ := hc s hg
    have hn : v.toNat ≠ 0 := fun h => hv0 (BitVec.eq_of_toNat_eq (by simpa using h))
    have hb : v.toNat.log2 < 64 := (Nat.log2_lt hn).2 v.isLt
    simp only [wordOf, hv, bitLength, if_neg hn]; omega
  · intro s _ hg _ hdone
    obtain ⟨v, hv, hv0⟩ := hc s hg
    have hn : v.toNat ≠ 0 := fun h => hv0 (BitVec.eq_of_toNat_eq (by simpa using h))
    have hnext := hstep (decClockHOLFinite s) v hv hdone
    simp only [wordOf, hv, hnext, BitVec.toNat_ushiftRight, Nat.shiftRight_eq_div_pow]
    exact half_decreases hn

private theorem mkPad_while_cost {T : BitVec 64} (hT : T.toNat ≤ 64) :
    Inv.CostP σ guestCtx
      (fun s => s.locals.lookup (nm "target") = some (.val (.word T)) ∧
        ∃ D : BitVec 64, s.locals.lookup (nm "d") = some (.val (.word D)) ∧ D.toNat ≤ 64)
      (.while (.cmp .less (lv (nm "d")) (lv (nm "target"))) mkPad) mkPadP := by
  let μ : PanSemStateFiniteExact 64 σ → Nat := fun s =>
    match s.locals.lookup (nm "d") with
    | some (.val (.word D)) => T.toNat - D.toNat
    | _ => 0
  have hb : Cost σ guestCtx mkPad shaCallP := by
    unfold mkPad shaCallP
    exact cost_seq (cost_call (Bh := 0) sha256_pair_cost (by intro _ _ _ _ h; cases h)) (cost_assign _ _ _)
  have hst : Steps σ (nm "d") (stepFun true) mkPad := stepsB_sound (nm "d") true mkPad (by decide_cbv)
  have hkt : Keeps σ (nm "target") mkPad := keepsB_sound (nm "target") mkPad (by decide_cbv)
  have hlt : ∀ s : PanSemStateFiniteExact 64 σ, ∀ D : BitVec 64,
      s.locals.lookup (nm "target") = some (.val (.word T)) →
      s.locals.lookup (nm "d") = some (.val (.word D)) → D.toNat ≤ 64 →
      CondTrue s (.cmp .less (lv (nm "d")) (lv (nm "target"))) → D.toNat < T.toNat := by
    intro s D ht hd hD ⟨w, hw, hw0⟩
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
    rw [ev_lv, hd] at hx; cases hx
    rw [ev_lv, ht] at hy; cases hy
    simp only [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, Flapjack.Compiler.Encoders.Asm.holAsmSignedLess] at hxy
    have h1 : D.toNat < 2 ^ (64 - 1) := by show D.toNat < 2 ^ 63; omega
    have h2 : T.toNat < 2 ^ (64 - 1) := by show T.toNat < 2 ^ 63; omega
    simp only [h1, h2, if_true, decide_eq_true_eq] at hxy
    exact hxy
  have hsucc : ∀ D : BitVec 64, D.toNat < T.toNat → (D + 1).toNat = D.toNat + 1 := by
    intro D hD
    rw [BitVec.toNat_add, show (1 : BitVec 64).toNat = 1 from rfl, Nat.mod_eq_of_lt (by omega)]
  refine Inv.costP_while μ 64 (fun _ h => h) (fun _ => rfl) (Inv.costP_of_cost hb) ?_ ?_ ?_
  · intro s _ ⟨⟨ht, D, hd, hD⟩, hc⟩ _ hexit
    have hlt' := hlt s D ht hd hD hc
    have hd' := hst s D hd hexit
    simp only [stepFun, if_true] at hd'
    have ht' := hkt s (by rcases hexit with h | h <;> simp [LoopExit, h])
    exact ⟨ht'.trans ht, D + 1, hd', by rw [hsucc D hlt']; omega⟩
  · intro s _ ⟨_, D, hd, _⟩ _
    simp only [μ, hd]; omega
  · intro k s _ ⟨⟨ht, D, hd, hD⟩, hc, hk⟩ _ hexit
    have hlt' := hlt s D ht hd hD hc
    have hd' := hst s D hd hexit
    simp only [stepFun, if_true] at hd'
    subst hk
    simp only [μ, hd', hd, hsucc D hlt']
    omega

private theorem call_memcpy32 (a b : ExpHOL 64) :
    Cost σ guestCtx (.call (some (none, none)) (nm "memcpy") [a, b, cw 32]) (1 + copy32P + 0) := by
  apply Inv.cost_of_costP_true
  refine Inv.costP_callD (memcpy_tiny (X := guestCtx) (M := 32) (by decide) guestCtx_code) ?_
  intro s _ _ vs hvs _
  obtain ⟨v0, v1, v2, rfl, _, _, h2⟩ := Spec.Mpt.Leaves.evs_three_inv' hvs
  rw [ev_cw] at h2; cases h2
  exact ⟨BitVec.ofNat 64 32, rfl, by decide⟩

private theorem tight_tbl {f : MlS} {B : Nat}
    (h : InitECandidate.Solver.Tight.tblT f = some B) : CalleeCost σ guestCtx f B :=
  InitECandidate.Solver.Tight.tblT_sound f B h

abbrev mkTailP : Nat := (1 + copy32P + 0) + ((1 + 0 + 0) + 0)
abbrev mkRestP : Nat :=
  1 + 0 + (1 + 2 + ((1 + copyTightP + 0) + ((1 + copyTightP + 0) + (mkRedP + (mkPadP + mkTailP)))))
abbrev mkPriceFast : Nat :=
  (1 + 65) + ((1 + 65) + ((1 + 0) + (max ((1 + copy32P + 0) + 0) 0 + mkRestP)))

private theorem mkTail_cost : Cost σ guestCtx mkTail mkTailP := by
  unfold mkTail mkTailP
  exact cost_seq (call_memcpy32 _ _) (cost_seq
    (cost_call (Bh := 0) (tight_tbl (f := nm "heap_release") (B := 0) (by decide_cbv)) (by intro _ _ _ _ h; cases h)) (cost_return _))

private theorem mkRest_cost {Dn T : BitVec 64} (hDn : Dn.toNat ≤ 64) (hT : T.toNat ≤ 64) :
    Inv.CostP σ guestCtx
      (fun s => s.locals.lookup (nm "dn") = some (.val (.word Dn)) ∧
        s.locals.lookup (nm "target") = some (.val (.word T)))
      mkRest mkRestP := by
  let P0 : PanSemStateFiniteExact 64 σ → Prop := fun s =>
    s.locals.lookup (nm "dn") = some (.val (.word Dn)) ∧
      s.locals.lookup (nm "target") = some (.val (.word T))
  unfold mkRest mkRestP
  refine Band.costP_decCall (Pre := fun _ _ => True)
    (Inv.calleeCostP_of_calleeCost (tight_tbl (f := nm "heap_mark") (B := 0) (by decide_cbv)))
    (fun _ _ _ _ _ _ => trivial) (funSpec_true _) ?_
  intro s _ hp _ _ _ v st _ _ _
  refine Inv.CostP.pre (P := P0) ?_ (by
    rintro t _ rfl
    exact ⟨by rw [lk_set_ne _ _ (by decide)]; exact hp.1,
      by rw [lk_set_ne _ _ (by decide)]; exact hp.2⟩)
  refine Inv.costP_dec fun s1 _ hp1 w1 _ _ => ?_
  refine Inv.CostP.pre (P := P0) ?_ (by
    rintro t _ rfl
    exact ⟨by rw [lk_set_ne _ _ (by decide)]; exact hp1.1,
      by rw [lk_set_ne _ _ (by decide)]; exact hp1.2⟩)
  refine Band.costP_decCall (Pre := fun _ _ => True)
    (Inv.calleeCostP_of_calleeCost (tight_tbl (f := nm "alloc") (B := 2) (by decide_cbv)))
    (fun _ _ _ _ _ _ => trivial) (funSpec_true _) ?_
  intro s2 _ hp2 _ _ _ v2 st2 _ _ _
  refine Inv.CostP.pre (P := P0) ?_ (by
    rintro t _ rfl
    exact ⟨by rw [lk_set_ne _ _ (by decide)]; exact hp2.1,
      by rw [lk_set_ne _ _ (by decide)]; exact hp2.2⟩)
  have hmc : Cost σ guestCtx (.call (some (none, none)) (nm "memcpy")
      [lv (nm "buf"), lv (nm "p"), .panop .mul [lv (nm "n"), cw 32]]) (1 + copyTightP + 0) :=
    cost_call (Bh := 0) (InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv)) (by intro _ _ _ _ h; cases h)
  have hmz : Cost σ guestCtx (.call (some (none, none)) (nm "memzero")
      [.op .add [lv (nm "buf"), .panop .mul [lv (nm "n"), cw 32]],
       .panop .mul [.op .sub [lv (nm "size"), lv (nm "n")], cw 32]]) (1 + copyTightP + 0) :=
    cost_call (Bh := 0) (InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv)) (by intro _ _ _ _ h; cases h)
  have keepP : ∀ p : ProgHOL 64, keepsB (nm "dn") p = true → keepsB (nm "target") p = true →
      Hoare σ guestCtx P0 p (fun r t => r = none → P0 t) := by
    intro p h1 h2 t _ hpt _ hr
    exact ⟨(keepsB_sound _ _ h1 t (Or.inl hr)).trans hpt.1, (keepsB_sound _ _ h2 t (Or.inl hr)).trans hpt.2⟩
  refine Inv.costP_seq (R := P0) (Inv.costP_of_cost hmc) (keepP _ rfl rfl) ?_
  refine Inv.costP_seq (R := P0) (Inv.costP_of_cost hmz) (keepP _ rfl rfl) ?_
  refine Inv.costP_dec fun s3 _ hp3 w3 _ _ => ?_
  refine Inv.CostP.pre (P := P0) ?_ (by
    rintro t _ rfl
    exact ⟨by rw [lk_set_ne _ _ (by decide)]; exact hp3.1,
      by rw [lk_set_ne _ _ (by decide)]; exact hp3.2⟩)
  refine Inv.costP_seq (R := P0) (Inv.costP_of_cost mkRed_cost) (keepP _ (by decide_cbv) (by decide_cbv)) ?_
  refine Inv.costP_dec fun s4 _ hp4 wd hwd _ => ?_
  change ev s4 (lv (nm "dn")) = some wd at hwd
  rw [ev_lv, hp4.1] at hwd; cases hwd
  refine Inv.costP_seq (R := fun _ => True) ((mkPad_while_cost hT).pre ?_)
    (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost mkTail_cost)
  rintro t _ rfl
  exact ⟨by rw [lk_set_ne _ _ (by decide)]; exact hp4.2, Dn, lk_set_self _ _ _, hDn⟩

theorem merkleize_cost_fast : CalleeCost σ guestCtx (nm "merkleize") mkPriceFast := by
  intro vs actual callee rs lookup
  obtain ⟨ps, hc⟩ := SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_mk] at hc
  have hb : actual = mkBody := (congrArg (fun e => e.2.1) (Option.some.inj hc)).symm
  rw [hb]
  apply Inv.cost_of_costP_true
  unfold mkBody mkPriceFast
  refine Band.costP_decCall (Pre := fun _ _ => True)
    (Inv.calleeCostP_of_calleeCost ceil_log2_cost_fast) (fun _ _ _ _ _ _ => trivial)
    ceil_log2_ret_le64 ?_
  intro s _ _ _ _ _ v1 st1 hret1 _ _
  obtain ⟨Dl, rfl, hDl⟩ := hret1 v1 rfl
  refine Inv.CostP.pre (P := fun t => t.locals.lookup (nm "dl") = some (.val (.word Dl))) ?_ (by
    rintro t _ rfl; exact lk_set_self _ _ _)
  refine Band.costP_decCall (Pre := fun _ _ => True)
    (Inv.calleeCostP_of_calleeCost ceil_log2_cost_fast) (fun _ _ _ _ _ _ => trivial)
    ceil_log2_ret_le64 ?_
  intro s1 _ hdl1 _ _ _ v2 st2 hret2 _ _
  obtain ⟨Dn, rfl, hDn⟩ := hret2 v2 rfl
  refine Inv.CostP.pre (P := fun t => t.locals.lookup (nm "dl") = some (.val (.word Dl)) ∧
      t.locals.lookup (nm "dn") = some (.val (.word Dn))) ?_ (by
    rintro t _ rfl
    exact ⟨by rw [lk_set_ne _ _ (by decide)]; exact hdl1, lk_set_self _ _ _⟩)
  refine Band.costP_decCall (Pre := fun _ _ => True)
    (Inv.calleeCostP_of_calleeCost (tight_tbl (f := nm "max") (B := 0) (by decide_cbv)))
    (fun _ _ _ _ _ _ => trivial) max_ret_le64 ?_
  intro s2 _ ⟨hdl2, hdn2⟩ vs2 hvs2 _ v3 st3 hret3 _ _
  obtain ⟨va, vb, rfl, ha, hb⟩ := Spec.Mpt.Leaves.evs_two_inv' hvs2
  change ev s2 (lv (nm "dl")) = some va at ha
  change ev s2 (lv (nm "dn")) = some vb at hb
  rw [ev_lv, hdl2] at ha; cases ha
  rw [ev_lv, hdn2] at hb; cases hb
  obtain ⟨T, rfl, hT⟩ := hret3 Dl Dn rfl hDl hDn v3 rfl
  refine Inv.CostP.pre (P := fun t => t.locals.lookup (nm "dn") = some (.val (.word Dn)) ∧
      t.locals.lookup (nm "target") = some (.val (.word T))) ?_ (by
    rintro t _ rfl
    exact ⟨by rw [lk_set_ne _ _ (by decide)]; exact hdn2, lk_set_self _ _ _⟩)
  have hite : Cost σ guestCtx (.ite (.cmp .equal (lv (nm "n")) (cw 0))
      (.seq (.call (some (none, none)) (nm "memcpy")
          [lv (nm "out"), .op .add [.var .global (nm "zero_hashes"), .panop .mul [lv (nm "target"), cw 32]], cw 32])
        (.return (cw 0))) .skip) (max ((1 + copy32P + 0) + 0) 0) :=
    cost_ite (cost_seq (call_memcpy32 _ _) (cost_return _)) cost_skip
  refine Inv.costP_seq (R := fun t => t.locals.lookup (nm "dn") = some (.val (.word Dn)) ∧
      t.locals.lookup (nm "target") = some (.val (.word T)))
    (Inv.costP_of_cost hite) ?_ (mkRest_cost hDn hT)
  intro t _ hpt _ hr
  exact ⟨(keepsB_sound (nm "dn") _ (by decide_cbv) t (Or.inl hr)).trans hpt.1,
    (keepsB_sound (nm "target") _ (by decide_cbv) t (Or.inl hr)).trans hpt.2⟩

#eval ("mkPriceFast", mkPriceFast)
#print axioms ceil_log2_cost_fast
#print axioms sha256_pair_hit_a
#print axioms merkleize_cost_fast

end InitECandidate.Solver.Ssz.MerkleFast
