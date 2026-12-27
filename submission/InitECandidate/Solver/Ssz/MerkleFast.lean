import InitECandidate.Solver.Ssz.Mk
import InitECandidate.Solver.Copy.Tiny
import InitECandidate.Solver.Copy.BoundCopy
import InitECandidate.Solver.Improvements.AcceptedExactWhileCost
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

/-! ## Tight ordinary domain span (`29 GiB < 2^35`), geometric `mkRed`, and bounded `merkleize` -/

private abbrev ordSpan : Nat := 29 * 2 ^ 30

private theorem guestCtx_ord_dom :
    DomIn guestCtx.memaddrs (BitVec.ofNat 64 InitE.sourceBase) ordSpan := by
  intro a ha
  obtain ⟨i, hi, rfl⟩ := (Compiler.Backend.StackRemove.mem_addresses _ _ _).mp ha
  rw [BitVec.add_comm, BitVec.add_sub_cancel]
  simp only [Compiler.Backend.StackRemove.bytesInWord, BitVec.toNat_mul, BitVec.toNat_ofNat]
  simp only [ordSpan, InitE.stackStart, InitE.sourceBase, InitE.ramEnd, InitE.ramStart, InitE.ramSize,
    InitE.stackSize, InitE.globalsWords] at hi ⊢
  omega

private abbrev shaCallP : Nat := 1 + 0 + 0
private abbrev mkInnerStride : Nat := (ordSpan + 8 + (64 - 1)) / 64 + 1
abbrev mkInnerP : Nat := mkInnerStride * (shaCallP + 1)
abbrev mkRedP : Nat := 4 * mkInnerStride + 32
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
  have hLs : ordSpan + alignSlack 64 ≤ 2 ^ 64 := by rw [alignSlack_64]; decide
  have hsl : alignSlack 64 = 8 := alignSlack_64
  refine Cost.mono (cost_while_addrM (strideAddr (nm "buf") (nm "j") 64)
    (BitVec.ofNat 64 InitE.sourceBase) (ordSpan + alignSlack 64) 64 64
    (by decide) (by rw [hsl]; decide) mkInner_body_cost (fun _ => rfl) ?_) ?_
  · intro t ht hc
    obtain ⟨R, I, hR, hI, hm⟩ := mkInner_hit t ht hc
    have hI' := stepsB_sound (σ := σ) (nm "j") true mkInner (by decide_cbv) t I hI hc
    have hR' := keepsB_sound (σ := σ) (nm "buf") mkInner (by decide_cbv) t
      (by rcases hc with h | h <;> simp [LoopExit, h])
    refine ⟨R + I * BitVec.ofNat 64 64, by unfold strideAddr wordLocal; rw [hR, hI],
      hit_offset guestCtx_ord_dom hLs hm, BitVec.ofNat 64 64, by decide, by decide, ?_⟩
    unfold strideAddr wordLocal
    rw [hR', hR, hI']
    simp only [stepFun, if_true]
    congr 1
    rw [BitVec.add_mul, BitVec.add_assoc]
    congr 2
  · rw [hsl]

private theorem slt_toNat_lt {x y : BitVec 64} (hx : x.toNat < 2 ^ 63) (hy : y.toNat < 2 ^ 63)
    (h : Flapjack.Compiler.Encoders.Asm.wordCmpHOL .less x y = true) : x.toNat < y.toNat := by
  simp only [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, Flapjack.Compiler.Encoders.Asm.holAsmSignedLess] at h
  have hx' : x.toNat < 2 ^ (64 - 1) := hx
  have hy' : y.toNat < 2 ^ (64 - 1) := hy
  simp only [hx', hy', if_true, decide_eq_true_eq] at h
  exact h

private theorem slt_toNat_ge {x y : BitVec 64} (hx : x.toNat < 2 ^ 63) (hy : y.toNat < 2 ^ 63)
    (h : Flapjack.Compiler.Encoders.Asm.wordCmpHOL .less x y = false) : y.toNat ≤ x.toNat := by
  simp only [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, Flapjack.Compiler.Encoders.Asm.holAsmSignedLess] at h
  have hx' : x.toNat < 2 ^ (64 - 1) := hx
  have hy' : y.toNat < 2 ^ (64 - 1) := hy
  simp only [hx', hy', if_true, decide_eq_false_iff_not] at h
  omega

private theorem mkInner_noExit (s : PanSemStateFiniteExact 64 σ) (hs : InCtx s guestCtx) :
    (evaluateHOLFiniteState s mkInner).1 ≠ some .break ∧
    ∀ v, (evaluateHOLFiniteState s mkInner).1 ≠ some (.returned v) := by
  have H : Hoare σ guestCtx (fun _ => True) mkInner
      (fun r _ => r ≠ some .break ∧ ∀ v, r ≠ some (.returned v)) := by
    unfold mkInner
    refine hoare_seq (R := fun r _ => r ≠ some .break ∧ ∀ v, r ≠ some (.returned v))
      (hoare_callD (funSpec_true _) (fun _ _ _ _ _ _ _ _ _ _ => ⟨by simp, fun _ h => by cases h⟩))
      (fun _ _ _ _ _ h => h)
      (hoare_assign fun _ _ _ _ _ _ => ⟨by simp, fun _ h => by cases h⟩)
  by_cases hg : Tracked (evaluateHOLFiniteState s mkInner).1
  · exact H s hs trivial hg
  · cases hr : (evaluateHOLFiniteState s mkInner).1 with
    | none => simp
    | some rv => cases rv <;> simp [Tracked, hr] at hg ⊢

private theorem mkInner_cost_cap {Half : BitVec 64} {H : Nat}
    (hHalf : Half.toNat ≤ H) (hH : H < 2 ^ 63) :
    Inv.CostP σ guestCtx
      (fun s => s.locals.lookup (nm "half") = some (.val (.word Half)) ∧
        s.locals.lookup (nm "j") = some (.val (.word 0)))
      (.while (.cmp .less (lv (nm "j")) (lv (nm "half"))) mkInner)
      (H * (shaCallP + 1)) := by
  let I : PanSemStateFiniteExact 64 σ → Prop := fun s =>
    s.locals.lookup (nm "half") = some (.val (.word Half)) ∧
      ∃ J : BitVec 64, s.locals.lookup (nm "j") = some (.val (.word J)) ∧ J.toNat ≤ Half.toNat
  let μ : PanSemStateFiniteExact 64 σ → Nat := fun s =>
    match s.locals.lookup (nm "j") with
    | some (.val (.word J)) => Half.toNat - J.toNat
    | _ => 0
  have hst : Steps σ (nm "j") (stepFun true) mkInner := stepsB_sound (nm "j") true mkInner (by decide_cbv)
  have hkh : Keeps σ (nm "half") mkInner := keepsB_sound (nm "half") mkInner (by decide_cbv)
  have hlt : ∀ s : PanSemStateFiniteExact 64 σ, ∀ J : BitVec 64,
      s.locals.lookup (nm "half") = some (.val (.word Half)) →
      s.locals.lookup (nm "j") = some (.val (.word J)) → J.toNat ≤ Half.toNat →
      CondTrue s (.cmp .less (lv (nm "j")) (lv (nm "half"))) → J.toNat < Half.toNat := by
    intro s J hh hj hJ ⟨w, hw, hw0⟩
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
    rw [ev_lv, hj] at hx; cases hx
    rw [ev_lv, hh] at hy; cases hy
    exact slt_toNat_lt (by omega) (by omega) hxy
  have hsucc : ∀ J : BitVec 64, J.toNat < Half.toNat → (J + 1).toNat = J.toNat + 1 := by
    intro J hJ
    rw [BitVec.toNat_add, show (1 : BitVec 64).toNat = 1 from rfl, Nat.mod_eq_of_lt (by omega)]
  refine (AcceptedExactWhileCost.costP_while_exact (I := I) μ H (fun _ h => h) (fun _ => rfl)
    (Inv.costP_of_cost mkInner_body_cost) ?_ ?_ ?_ ?_).pre ?_
  · intro s _ ⟨⟨hh, J, hj, hJ⟩, hc⟩ _ hexit
    have hlt' := hlt s J hh hj hJ hc
    have hj' := hst s J hj hexit
    simp only [stepFun, if_true] at hj'
    have hh' := hkh s (by rcases hexit with h | h <;> simp [LoopExit, h])
    exact ⟨hh'.trans hh, J + 1, hj', by rw [hsucc J hlt']; omega⟩
  · intro s _ ⟨_, J, hj, _⟩ _
    simp only [μ, hj]; omega
  · intro s _ ⟨hh, J, hj, hJ⟩ hc
    have hlt' := hlt s J hh hj hJ hc
    simp only [μ, hj]; omega
  · intro k s _ ⟨⟨hh, J, hj, hJ⟩, hc, hk⟩ _ hexit
    have hlt' := hlt s J hh hj hJ hc
    have hj' := hst s J hj hexit
    simp only [stepFun, if_true] at hj'
    subst hk
    simp only [μ, hj', hj, hsucc J hlt']; omega
  · intro s _ ⟨hh, hj⟩
    exact ⟨hh, 0, hj, Nat.zero_le _⟩

private theorem mkInner_completes_half_le {Half : BitVec 64} (hH63 : Half.toNat < 2 ^ 63) :
    Hoare σ guestCtx
      (fun s => s.locals.lookup (nm "half") = some (.val (.word Half)) ∧
        s.locals.lookup (nm "j") = some (.val (.word 0)))
      (.while (.cmp .less (lv (nm "j")) (lv (nm "half"))) mkInner)
      (fun r _ => (r = none → Half.toNat ≤ mkInnerStride) ∧ ∀ v, r ≠ some (.returned v)) := by
  let lo : BitVec 64 := BitVec.ofNat 64 InitE.sourceBase
  have hLs : ordSpan + alignSlack 64 ≤ 2 ^ 64 := by rw [alignSlack_64]; decide
  have hsl : alignSlack 64 = 8 := alignSlack_64
  let I : PanSemStateFiniteExact 64 σ → Prop := fun s =>
    s.locals.lookup (nm "half") = some (.val (.word Half)) ∧
      ∃ J : BitVec 64, s.locals.lookup (nm "j") = some (.val (.word J)) ∧ J.toNat ≤ Half.toNat ∧
        (0 < J.toNat → ∃ R : BitVec 64, s.locals.lookup (nm "buf") = some (.val (.word R)) ∧
          (R - lo).toNat < ordSpan + 8 ∧ (R - lo).toNat + (J.toNat - 1) * 64 < ordSpan + 8)
  have hst : Steps σ (nm "j") (stepFun true) mkInner := stepsB_sound (nm "j") true mkInner (by decide_cbv)
  have hkh : Keeps σ (nm "half") mkInner := keepsB_sound (nm "half") mkInner (by decide_cbv)
  have hkb : Keeps σ (nm "buf") mkInner := keepsB_sound (nm "buf") mkInner (by decide_cbv)
  have hsucc : ∀ J : BitVec 64, J.toNat < Half.toNat → (J + 1).toNat = J.toNat + 1 := by
    intro J hJ
    rw [BitVec.toNat_add, show (1 : BitVec 64).toNat = 1 from rfl, Nat.mod_eq_of_lt (by omega)]
  refine hoare_pre (P := I) (hoare_while (I := I) (fun _ h => h) ?_ ?_) ?_
  · intro s hs ⟨⟨hh, J, hj, hJ, hRprev⟩, hc⟩ _
    obtain ⟨w, hw, hw0⟩ := hc
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
    rw [ev_lv, hj] at hx; cases hx
    rw [ev_lv, hh] at hy; cases hy
    have hlt' : J.toNat < Half.toNat := slt_toNat_lt (by omega) hH63 hxy
    have hstep : ∀ hexit : Completes s mkInner, I (evaluateHOLFiniteState s mkInner).2 := by
      intro hexit
      obtain ⟨R, I', hRb, hIb, hhit⟩ := mkInner_hit s hs hexit
      rw [hj] at hIb
      simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hIb
      subst hIb
      have hj' := hst s J hj hexit
      simp only [stepFun, if_true] at hj'
      have hh' := hkh s (by rcases hexit with h | h <;> simp [LoopExit, h])
      have hbuf' := hkb s (by rcases hexit with h | h <;> simp [LoopExit, h])
      have hoff := hit_offset guestCtx_ord_dom hLs hhit
      rw [hsl] at hoff
      refine ⟨hh'.trans hh, J + 1, hj', by rw [hsucc J hlt']; omega, fun _ => ?_⟩
      by_cases hJ0 : J.toNat = 0
      · have hJbv : J = 0#64 := BitVec.eq_of_toNat_eq (by simpa using hJ0)
        subst hJbv
        simp only [BitVec.zero_mul, BitVec.add_zero] at hoff
        exact ⟨R, hbuf'.trans hRb, hoff, by simp; exact hoff⟩
      · obtain ⟨R0, hR0, hR0lt, hprev⟩ := hRprev (by omega)
        rw [hRb] at hR0
        simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hR0
        subst hR0
        have heq : (R + J * BitVec.ofNat 64 64 - lo).toNat = (R - lo).toNat + J.toNat * 64 := by
          have hsub : R + J * BitVec.ofNat 64 64 - lo = (R - lo) + J * BitVec.ofNat 64 64 := by bv_omega
          rw [hsub, BitVec.toNat_add, BitVec.toNat_mul, show (BitVec.ofNat 64 64).toNat = 64 from rfl]
          have hJsmall : J.toNat * 64 ≤ ordSpan + 8 + 64 := by
            have : (J.toNat - 1) * 64 + 64 = J.toNat * 64 := by
              have h1 : 1 ≤ J.toNat := by omega
              calc (J.toNat - 1) * 64 + 64 = (J.toNat - 1 + 1) * 64 := by ring
                _ = J.toNat * 64 := by rw [Nat.sub_add_cancel h1]
            omega
          rw [Nat.mod_eq_of_lt (by unfold ordSpan at *; omega), Nat.mod_eq_of_lt (by unfold ordSpan at *; omega)]
        rw [heq] at hoff
        exact ⟨R, hbuf'.trans hRb, hR0lt, by rw [hsucc J hlt']; simpa [Nat.add_sub_cancel] using hoff⟩
    refine ⟨fun h => hstep (Or.inl h), fun h => hstep (Or.inr h),
      fun h => absurd h (mkInner_noExit s hs).1, fun v h => absurd h ((mkInner_noExit s hs).2 v)⟩
  · intro s _ ⟨hh, J, hj, hJ, hRprev⟩ hfalse
    have hev := ev_cmp (o := .less) (s := s) (a := lv (nm "j")) (b := lv (nm "half"))
      (by rw [ev_lv]; exact hj) (by rw [ev_lv]; exact hh)
    rw [hev] at hfalse
    simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hfalse
    have hcf : Flapjack.Compiler.Encoders.Asm.wordCmpHOL .less J Half = false := by
      cases h : Flapjack.Compiler.Encoders.Asm.wordCmpHOL .less J Half
      · rfl
      · rw [h] at hfalse; simp at hfalse
    have hge := slt_toNat_ge (by omega) hH63 hcf
    have hJH : J.toNat = Half.toNat := by omega
    refine ⟨fun _ => ?_, fun _ h => by cases h⟩
    by_cases hH0 : Half.toNat = 0
    · omega
    · obtain ⟨_, _, _, hbd⟩ := hRprev (by omega)
      rw [hJH] at hbd
      unfold mkInnerStride
      omega
  · intro s _ ⟨hh, hj⟩
    exact ⟨hh, 0, hj, Nat.zero_le _, fun h => by simp at h⟩

private def bitLength (n : Nat) : Nat := if n = 0 then 0 else n.log2 + 1

private theorem half_decreases {n : Nat} (hn : n ≠ 0) : bitLength (n / 2) < bitLength n := by
  by_cases h : n / 2 = 0
  · simp [bitLength, h, hn]
  have hpow := Nat.lt_log2_self (n := n)
  rw [Nat.pow_succ] at hpow
  have hlt := (Nat.log2_lt h).2 (by omega : n / 2 < 2 ^ n.log2)
  simpa [bitLength, h, hn] using hlt

private theorem bitLength_le_of_le {a b : Nat} (hab : a ≤ b) : bitLength a ≤ bitLength b := by
  unfold bitLength
  by_cases ha : a = 0
  · simp [ha]
  · have hb : b ≠ 0 := by omega
    simp only [ha, hb, if_false]
    suffices hlog : a.log2 ≤ b.log2 by omega
    by_contra hlt
    have h1 : 2 ^ a.log2 ≤ a := Nat.log2_self_le ha
    have h2 : b < 2 ^ (b.log2 + 1) := Nat.lt_log2_self
    have h3 : 2 ^ (b.log2 + 1) ≤ 2 ^ a.log2 := Nat.pow_le_pow_right (by omega) (by omega)
    omega

private theorem mkOuter_cost_cap {Cur : BitVec 64} {H : Nat}
    (hH : (Cur >>> 1).toNat ≤ H) (hH63 : H < 2 ^ 63) :
    Inv.CostP σ guestCtx (fun s => s.locals.lookup (nm "cur") = some (.val (.word Cur)))
      mkOuter (H * (shaCallP + 1)) := by
  unfold mkOuter
  refine Inv.costP_dec fun s _ hcur v hv _ => ?_
  have hsv : ev s (.shift .lsr (lv (nm "cur")) (cw 1)) = some (.val (.word (Cur >>> 1))) := by
    rw [ev_shift (by rw [ev_lv]; exact hcur) (ev_cw _ 1)]
    simp [wordShiftHOL]
  change ev s (.shift .lsr (lv (nm "cur")) (cw 1)) = some v at hv
  rw [hsv] at hv; cases hv
  refine Inv.costP_dec fun s1 _ hs1 vj hvj _ => ?_
  subst hs1; rw [ev_cw] at hvj; cases hvj
  refine (Inv.costP_seq (R := fun _ => True) (mkInner_cost_cap (Half := Cur >>> 1) hH hH63)
    (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_assign _ _ _))).pre ?_ |>.mono (by omega)
  rintro t _ rfl
  exact ⟨(lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _), lk_set_self _ _ _⟩

private theorem mkOuter_cost_uncond : Cost σ guestCtx mkOuter mkInnerP := by
  unfold mkOuter
  exact Cost.mono (cost_dec (cost_dec (cost_seq mkInner_while_cost (cost_assign _ _ _)))) (by omega)

private theorem mkOuter_noExit (s : PanSemStateFiniteExact 64 σ) (hs : InCtx s guestCtx) :
    (evaluateHOLFiniteState s mkOuter).1 ≠ some .break ∧
    ∀ v, (evaluateHOLFiniteState s mkOuter).1 ≠ some (.returned v) := by
  have hbody : Hoare σ guestCtx (fun _ => True) mkOuter
      (fun r _ => r ≠ some .break ∧ ∀ v, r ≠ some (.returned v)) := by
    unfold mkOuter
    refine hoare_dec fun s1 _ _ _ _ _ => ?_
    refine hoare_dec fun s2 _ _ _ _ _ => ?_
    refine hoare_seq (R := fun r _ => r ≠ some .break ∧ ∀ v, r ≠ some (.returned v))
      ?_ (fun _ _ _ _ _ h => h) ?_
    · refine hoare_pre (P := fun _ => True) (hoare_while (I := fun _ => True) (fun _ _ => trivial)
        (fun t ht _ _ => ⟨fun _ => trivial, fun _ => trivial,
          fun h => absurd h (mkInner_noExit t ht).1, fun v h => absurd h ((mkInner_noExit t ht).2 v)⟩)
        (fun _ _ _ _ => ⟨by simp, fun _ h => by cases h⟩)) (fun _ _ _ => trivial)
    · exact hoare_assign fun _ _ _ _ _ _ => ⟨by simp, fun _ h => by cases h⟩
  by_cases hg : Tracked (evaluateHOLFiniteState s mkOuter).1
  · exact hbody s hs trivial hg
  · cases hr : (evaluateHOLFiniteState s mkOuter).1 with
    | none => simp
    | some rv =>
      cases rv <;> simp [Tracked, hr] at hg ⊢

private theorem mkOuter_completes_half_le {Cur : BitVec 64} :
    Hoare σ guestCtx (fun s => s.locals.lookup (nm "cur") = some (.val (.word Cur)))
      mkOuter (fun r _ => (r = none → (Cur >>> 1).toNat ≤ mkInnerStride) ∧ ∀ v, r ≠ some (.returned v)) := by
  have hH63 : (Cur >>> 1).toNat < 2 ^ 63 := by
    have h1 : (Cur >>> (1 : BitVec 64)).toNat = Cur.toNat / 2 := by
      simp only [HShiftRight.hShiftRight, BitVec.toNat_ushiftRight, BitVec.toNat_ofNat]
      change Cur.toNat >>> 1 = Cur.toNat / 2
      exact Nat.shiftRight_eq_div_pow _ 1
    have := Cur.isLt; omega
  unfold mkOuter
  refine hoare_dec fun s _ hcur v hv _ => ?_
  have hsv : ev s (.shift .lsr (lv (nm "cur")) (cw 1)) = some (.val (.word (Cur >>> 1))) := by
    rw [ev_shift (by rw [ev_lv]; exact hcur) (ev_cw _ 1)]
    simp [wordShiftHOL]
  change ev s (.shift .lsr (lv (nm "cur")) (cw 1)) = some v at hv
  rw [hsv] at hv; cases hv
  refine hoare_dec fun s1 _ hs1 vj hvj _ => ?_
  subst hs1; rw [ev_cw] at hvj; cases hvj
  refine hoare_seq (R := fun r _ => (r = none → (Cur >>> 1).toNat ≤ mkInnerStride) ∧ ∀ v, r ≠ some (.returned v))
    (hoare_pre (mkInner_completes_half_le hH63) (by
      rintro t _ rfl; exact ⟨(lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _), lk_set_self _ _ _⟩))
    (fun _ _ _ hr _ h => ⟨fun h0 => absurd h0 hr, h.2⟩)
    (hoare_assign fun _ _ h _ _ _ => ⟨fun _ => h.1 rfl, fun _ h0 => by cases h0⟩)

private theorem mkRed_cost_le_aux :
    ∀ k (s : PanSemStateFiniteExact 64 σ) (Cur : BitVec 64),
      InCtx s guestCtx →
      s.locals.lookup (nm "cur") = some (.val (.word Cur)) →
      Cur.toNat < 2 ^ 63 →
      bitLength Cur.toNat ≤ k →
      Good (evaluateHOLFiniteState s (.while (.cmp .less (cw 1) (lv (nm "cur"))) mkOuter)).1 →
      s.clock ≤ (evaluateHOLFiniteState s (.while (.cmp .less (cw 1) (lv (nm "cur"))) mkOuter)).2.clock +
        (2 * Cur.toNat + bitLength Cur.toNat) := by
  intro k
  induction k with
  | zero =>
    intro s Cur _ hcur _ hbl _
    have hCur0 : Cur.toNat = 0 := by unfold bitLength at hbl; split at hbl <;> omega
    have hCurZ : Cur = 0#64 := BitVec.eq_of_toNat_eq (by simpa using hCur0)
    subst hCurZ
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    have hc : ev s (.cmp .less (cw 1) (lv (nm "cur"))) = some (.val (.word 0)) := by
      rw [ev_cmp (ev_cw s 1) (by rw [ev_lv]; exact hcur)]; rfl
    split
    · rename_i w hw
      have hw0 : w = 0#64 := by
        have h' : ev s (.cmp .less (cw 1) (lv (nm "cur"))) = some (.val (.word w)) := hw
        rw [hc] at h'; cases h'; rfl
      subst hw0; simp
    · rename_i hnone
      exact absurd hc (hnone 0#64)
  | succ n ih =>
    intro s Cur hs hcur h63 hbl
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    have hcond : ev s (.cmp .less (cw 1) (lv (nm "cur"))) =
        some (.val (.word (if Flapjack.Compiler.Encoders.Asm.wordCmpHOL .less 1#64 Cur then 1 else 0))) :=
      ev_cmp (ev_cw s 1) (by rw [ev_lv]; exact hcur)
    split
    · rename_i w hw
      split
      · rename_i hne
        obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hne
        rw [ev_cw] at hx; cases hx
        rw [ev_lv, hcur] at hy; cases hy
        have hgt1 : 1 < Cur.toNat := slt_toNat_lt (by decide) h63 hxy
        split
        · intro hg; exact absurd rfl hg.1
        · rename_i hclk0
          intro hg
          have hdecs : InCtx (decClockHOLFinite s) guestCtx := hs
          have hcl : (decClockHOLFinite s).clock + 1 = s.clock := by simp [decClockHOLFinite]; omega
          have hcur_d : (decClockHOLFinite s).locals.lookup (nm "cur") = some (.val (.word Cur)) := hcur
          have hhalf_val : (Cur >>> 1).toNat = Cur.toNat / 2 := by
            simp only [HShiftRight.hShiftRight, BitVec.toNat_ushiftRight, BitVec.toNat_ofNat]
            exact Nat.shiftRight_eq_div_pow _ 1
          have hstep := stepsShrB_sound (σ := σ) (nm "cur") (1 : BitVec 64) mkOuter (by decide_cbv)
          cases ho : (evaluateHOLFiniteState (decClockHOLFinite s) mkOuter).1 with
          | none =>
            simp only [ho] at hg ⊢
            have h1 := mkOuter_cost_cap (Cur := Cur) (H := Cur.toNat / 2) (by rw [hhalf_val]) (by omega)
              (decClockHOLFinite s) hdecs hcur_d (by rw [ho]; simp [Good])
            have hcur' := hstep (decClockHOLFinite s) Cur hcur_d (Or.inl ho)
            have hbl' : bitLength (Cur >>> 1).toNat ≤ n := by
              rw [hhalf_val]; have := half_decreases (n := Cur.toNat) (by omega); omega
            have h2 := ih _ (Cur >>> 1) (inCtx_eval hdecs mkOuter) hcur' (by rw [hhalf_val]; omega) hbl' hg
            rw [hhalf_val] at h2
            have hbl_lt := half_decreases (n := Cur.toNat) (by omega)
            unfold shaCallP at h1
            omega
          | some r =>
            cases r with
            | «continue» =>
              simp only [ho] at hg ⊢
              have h1 := mkOuter_cost_cap (Cur := Cur) (H := Cur.toNat / 2) (by rw [hhalf_val]) (by omega)
                (decClockHOLFinite s) hdecs hcur_d (by rw [ho]; simp [Good])
              have hcur' := hstep (decClockHOLFinite s) Cur hcur_d (Or.inr ho)
              have hbl' : bitLength (Cur >>> 1).toNat ≤ n := by
                rw [hhalf_val]; have := half_decreases (n := Cur.toNat) (by omega); omega
              have h2 := ih _ (Cur >>> 1) (inCtx_eval hdecs mkOuter) hcur' (by rw [hhalf_val]; omega) hbl' hg
              rw [hhalf_val] at h2
              have hbl_lt := half_decreases (n := Cur.toNat) (by omega)
              unfold shaCallP at h1
              omega
            | «break» =>
              exact absurd ho (mkOuter_noExit (decClockHOLFinite s) hdecs).1
            | _ =>
              simp only [ho] at hg ⊢
              have h1 := mkOuter_cost_cap (Cur := Cur) (H := Cur.toNat / 2) (by rw [hhalf_val]) (by omega)
                (decClockHOLFinite s) hdecs hcur_d (by rw [ho]; exact hg)
              unfold shaCallP at h1
              omega
      · intro _; dsimp only; omega
    · intro hg; exact absurd rfl hg.2

private theorem mkRed_cost_le {C : Nat} (hC : C < 2 ^ 63) :
    Inv.CostP σ guestCtx
      (fun s => ∃ Cur : BitVec 64, s.locals.lookup (nm "cur") = some (.val (.word Cur)) ∧ Cur.toNat ≤ C)
      (.while (.cmp .less (cw 1) (lv (nm "cur"))) mkOuter)
      (2 * C + bitLength C) := by
  intro s hs ⟨Cur, hcur, hle⟩ hg
  have h1 := mkRed_cost_le_aux (bitLength Cur.toNat) s Cur hs hcur (by omega) le_rfl hg
  have hbl := bitLength_le_of_le hle
  omega

private theorem mkRed_cost :
    Cost σ guestCtx (.while (.cmp .less (cw 1) (lv (nm "cur"))) mkOuter) mkRedP := by
  apply Inv.cost_of_costP_true
  intro s hs _
  rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
  split
  · rename_i w hw
    split
    · rename_i hne
      obtain ⟨x, Cur, hx, hcur_ev, _⟩ := cmp_true hw hne
      have hcur : s.locals.lookup (nm "cur") = some (.val (.word Cur)) := by
        rw [ev_lv] at hcur_ev; exact hcur_ev
      split
      · intro hg; exact absurd rfl hg.1
      · rename_i hclk0
        intro hg
        have hdecs : InCtx (decClockHOLFinite s) guestCtx := hs
        have hcl : (decClockHOLFinite s).clock + 1 = s.clock := by simp [decClockHOLFinite]; omega
        have h1 := mkOuter_cost_uncond (decClockHOLFinite s) hdecs
        have hstep := stepsShrB_sound (σ := σ) (nm "cur") (1 : BitVec 64) mkOuter (by decide_cbv)
        have hhalf_bl : bitLength mkInnerStride ≤ 30 := by decide
        cases ho : (evaluateHOLFiniteState (decClockHOLFinite s) mkOuter).1 with
        | none =>
          simp only [ho] at hg ⊢
          have hc1 := (h1 (by rw [ho]; simp [Good])).1
          have hhalf_le := (mkOuter_completes_half_le (Cur := Cur) (decClockHOLFinite s) hdecs hcur
            (by rw [ho]; trivial)).1 ho
          have hcur' := hstep (decClockHOLFinite s) Cur hcur (Or.inl ho)
          have h2 := mkRed_cost_le (C := mkInnerStride) (by decide)
            _ (inCtx_eval hdecs mkOuter) ⟨Cur >>> 1, hcur', hhalf_le⟩ hg
          unfold mkInnerP shaCallP at hc1
          unfold mkRedP
          omega
        | some r =>
          cases r with
          | «continue» =>
            have hnc := noContB_sound mkOuter (by decide_cbv) (decClockHOLFinite s)
            exact absurd ho hnc
          | «break» =>
            exact absurd ho (mkOuter_noExit (decClockHOLFinite s) hdecs).1
          | _ =>
            simp only [ho] at hg ⊢
            have hc1 := (h1 (by rw [ho]; exact hg)).1
            unfold mkInnerP shaCallP at hc1
            unfold mkRedP
            omega
    · intro _; dsimp only; omega
  · intro hg; exact absurd rfl hg.2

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

/-! ## Large-length `memzero` bound (`M ≤ 2^60`), bounded `merkleize`, and `n = 2^30` non-return -/

private def muKZ (N : BitVec 64) (K : Nat) (s : PanSemStateFiniteExact 64 σ) : Nat :=
  match s.locals.lookup MemSafe.Helpers.iN with
  | some (.val (.word w)) => (N.toNat - w.toNat) / K
  | _ => 0

private theorem geK_condZ {N : BitVec 64} {K : Nat} (hN : N.toNat ≤ 2 ^ 60) (hK : K ≤ 32) :
    ∀ s : PanSemStateFiniteExact 64 σ, ∀ w : BitVec 64, s.locals.lookup MemSafe.Helpers.nN = some (.val (.word N)) →
      s.locals.lookup MemSafe.Helpers.iN = some (.val (.word w)) → w.toNat ≤ N.toNat →
      CondTrue s (MemSafe.Helpers.geK MemSafe.Helpers.nN MemSafe.Helpers.iN K) →
      w.toNat + K ≤ N.toNat := by
  intro s w hn hw hle ⟨v, hv, hv0⟩
  obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hv hv0
  rw [ev_lv, hn] at hx; cases hx
  rw [ev_add2 (show ev s (lv MemSafe.Helpers.iN) = some (.val (.word w)) by rw [ev_lv]; exact hw) (ev_cw s K)] at hy; cases hy
  simp only [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, Bool.not_eq_true', decide_eq_false_iff_not,
    BitVec.lt_def, BitVec.toNat_add, BitVec.toNat_ofNat] at hxy
  rw [Nat.mod_eq_of_lt (a := K) (by omega), Nat.mod_eq_of_lt (by omega)] at hxy
  omega

private theorem geK_false_ltZ {N : BitVec 64} {K : Nat} (hN : N.toNat ≤ 2 ^ 60) (hK : K ≤ 32)
    {s : PanSemStateFiniteExact 64 σ} {w : BitVec 64}
    (hn : s.locals.lookup MemSafe.Helpers.nN = some (.val (.word N)))
    (hw : s.locals.lookup MemSafe.Helpers.iN = some (.val (.word w)))
    (hle : w.toNat ≤ N.toNat)
    (hf : ev s (MemSafe.Helpers.geK MemSafe.Helpers.nN MemSafe.Helpers.iN K) = some (.val (.word 0))) :
    N.toNat - w.toNat ≤ K - 1 := by
  have hev := ev_cmp (o := .notLower) (s := s) (a := lv MemSafe.Helpers.nN) (b := .op .add [lv MemSafe.Helpers.iN, cw K])
    (by rw [ev_lv]; exact hn)
    (ev_add2 (by rw [ev_lv]; exact hw) (ev_cw s K))
  unfold MemSafe.Helpers.geK at hf
  rw [hev] at hf
  simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hf
  have hcmp : Flapjack.Compiler.Encoders.Asm.wordCmpHOL .notLower N (w + BitVec.ofNat 64 K) = false := by
    cases hc : Flapjack.Compiler.Encoders.Asm.wordCmpHOL .notLower N (w + BitVec.ofNat 64 K)
    · rfl
    · rw [hc] at hf; simp at hf
  simp only [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, Bool.not_eq_false', decide_eq_true_eq,
    BitVec.lt_def, BitVec.toNat_add, BitVec.toNat_ofNat] at hcmp
  rw [Nat.mod_eq_of_lt (a := K) (by omega), Nat.mod_eq_of_lt (by omega)] at hcmp
  omega

private theorem cnt_loopMZ {c : ExpHOL 64} {body : ProgHOL 64} {N : BitVec 64} {M R K : Nat}
    (hN : N.toNat ≤ 2 ^ 60) (hK : 1 ≤ K) (hK2 : K ≤ 32)
    (hcond : ∀ s : PanSemStateFiniteExact 64 σ, ∀ w : BitVec 64, s.locals.lookup MemSafe.Helpers.nN = some (.val (.word N)) →
      s.locals.lookup MemSafe.Helpers.iN = some (.val (.word w)) → w.toNat ≤ N.toNat → CondTrue s c → w.toNat + K ≤ N.toNat)
    (hfalse : ∀ s : PanSemStateFiniteExact 64 σ, ∀ w : BitVec 64, s.locals.lookup MemSafe.Helpers.nN = some (.val (.word N)) →
      s.locals.lookup MemSafe.Helpers.iN = some (.val (.word w)) → w.toNat ≤ N.toNat →
      ev s c = some (.val (.word 0)) → N.toNat - w.toNat ≤ R)
    (hb : Cost σ guestCtx body 0) (hs : Steps σ MemSafe.Helpers.iN (· + BitVec.ofNat 64 K) body)
    (hk : Keeps σ MemSafe.Helpers.nN body)
    (_hnc : NoCont σ body) (hnb : Copy.NoBrk (σ := σ) body) :
    Inv.CostP σ guestCtx (JRem N M) (.while c body) ((M / K + 1) * (0 + 1)) ∧
      Hoare σ guestCtx (JRem N M) (.while c body) (fun r t => r = none → JRem N (min M R) t) := by
  have hKp : 0 < K := by omega
  have hsucc : ∀ w : BitVec 64, w.toNat + K ≤ N.toNat → (w + BitVec.ofNat 64 K).toNat = w.toNat + K := by
    intro w hw
    rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (a := K) (by omega), Nat.mod_eq_of_lt (by omega)]
  have step : ∀ s : PanSemStateFiniteExact 64 σ, JRem N M s → CondTrue s c →
      ((evaluateHOLFiniteState s body).1 = none ∨ (evaluateHOLFiniteState s body).1 = some .continue) →
      JRem N M (evaluateHOLFiniteState s body).2 ∧ muKZ N K (evaluateHOLFiniteState s body).2 < muKZ N K s := by
    intro s ⟨hn, w, hw, hle, hrem⟩ hc hr
    have hle' := hcond s w hn hw hle hc
    have hi := hs s w hw hr
    have hn' := hk s (by rcases hr with h | h <;> simp [LoopExit, h])
    refine ⟨⟨hn'.trans hn, w + BitVec.ofNat 64 K, hi, by rw [hsucc w hle']; omega, by rw [hsucc w hle']; omega⟩, ?_⟩
    simp only [muKZ, hi, hw, hsucc w hle']
    have hsub : N.toNat - w.toNat = (N.toNat - (w.toNat + K)) + K := by omega
    rw [hsub, Nat.add_div_right _ hKp]
    omega
  refine ⟨?_, ?_⟩
  · refine Inv.costP_while (muKZ N K) (M / K) (fun s h => h) (fun _ => rfl) (Inv.costP_of_cost hb) ?_ ?_ ?_
    · intro s _ ⟨hj, hc⟩ _ hr; exact (step s hj hc hr).1
    · intro s _ ⟨_, w, hw, _, hrem⟩ _; simp only [muKZ, hw]; exact Nat.div_le_div_right hrem
    · intro k s _ ⟨hj, hc, hk'⟩ _ hr; have := (step s hj hc hr).2; omega
  · refine hoare_while (fun s h => h) ?_ ?_
    · intro s _ ⟨hj, hc⟩ _
      refine ⟨fun h => (step s hj hc (Or.inl h)).1, fun h => (step s hj hc (Or.inr h)).1,
        fun h => absurd h (hnb s), fun v h hn => by rw [h] at hn; cases hn⟩
    · intro s _ ⟨hn, w, hw, hle, hrem⟩ hf _
      exact ⟨hn, w, hw, hle, Nat.le_min.mpr ⟨hrem, hfalse s w hn hw hle hf⟩⟩

private theorem jrem_monoZ {N : BitVec 64} {R1 R2 : Nat} (hR : R1 ≤ R2)
    {s : PanSemStateFiniteExact 64 σ} (h : JRem N R1 s) : JRem N R2 s := by
  obtain ⟨hn, w, hw, hle, hr⟩ := h
  exact ⟨hn, w, hw, hle, by omega⟩

theorem memzero_bound_ssz {M : Nat} (hM : M ≤ 2 ^ 60) :
    Inv.CalleeCostP σ guestCtx (nm "memzero") (ZeroPreM M) (tinyCopy M) := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, rfl, -, -, -, hB⟩ := lookupCode_two MemSafe.Helpers.code_memzero (by decide) hl
  intro s hs ⟨hloc, N, hN, hle⟩ hg
  simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hN
  subst hN
  have hn0 : s.locals.lookup MemSafe.Helpers.nN = some (.val (.word N)) := by rw [hloc]; exact hB
  have hN60 : N.toNat ≤ 2 ^ 60 := by omega
  have hlt1 : ∀ s : PanSemStateFiniteExact 64 σ, ∀ w : BitVec 64, s.locals.lookup MemSafe.Helpers.nN = some (.val (.word N)) →
      s.locals.lookup MemSafe.Helpers.iN = some (.val (.word w)) → w.toNat ≤ N.toNat →
      CondTrue s (MemSafe.Helpers.ltN MemSafe.Helpers.iN MemSafe.Helpers.nN) → w.toNat + 1 ≤ N.toNat := by
    intro s w hn hw hle' ⟨v, hv, hv0⟩
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hv hv0
    rw [ev_lv, hw] at hx; cases hx
    rw [ev_lv, hn] at hy; cases hy
    simp only [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, decide_eq_true_eq, BitVec.lt_def] at hxy
    omega
  have h32 := cnt_loopMZ (σ := σ) (N := N) (M := M) (R := 31) (K := 32) hN60 (by decide) (by decide)
    (geK_condZ hN60 (by decide)) (fun _ _ hn hw hle' hf => geK_false_ltZ hN60 (by decide) hn hw hle' hf)
    (Copy.blk_zero MemSafe.Helpers.dN MemSafe.Helpers.iN 32 (MemSafe.Helpers.zL .w [0, 8, 16, 24]))
    (Copy.blk_steps MemSafe.Helpers.dN MemSafe.Helpers.iN 32 trivial _)
    (keepsB_sound _ _ (by decide_cbv))
    (Copy.blk_nc MemSafe.Helpers.dN MemSafe.Helpers.iN 32 _)
    (Copy.blk_nb MemSafe.Helpers.dN MemSafe.Helpers.iN 32 _)
  have h8 := cnt_loopMZ (σ := σ) (N := N) (M := min M 31) (R := 7) (K := 8) hN60 (by decide) (by decide)
    (geK_condZ hN60 (by decide)) (fun _ _ hn hw hle' hf => geK_false_ltZ hN60 (by decide) hn hw hle' hf)
    (Copy.blk_zero MemSafe.Helpers.dN MemSafe.Helpers.iN 8 (MemSafe.Helpers.zL .w [0]))
    (Copy.blk_steps MemSafe.Helpers.dN MemSafe.Helpers.iN 8 trivial _)
    (keepsB_sound _ _ (by decide_cbv))
    (Copy.blk_nc MemSafe.Helpers.dN MemSafe.Helpers.iN 8 _)
    (Copy.blk_nb MemSafe.Helpers.dN MemSafe.Helpers.iN 8 _)
  have h8b := cnt_loopMZ (σ := σ) (N := N) (M := M) (R := 7) (K := 8) hN60 (by decide) (by decide)
    (geK_condZ hN60 (by decide)) (fun _ _ hn hw hle' hf => geK_false_ltZ hN60 (by decide) hn hw hle' hf)
    (Copy.blk_zero MemSafe.Helpers.dN MemSafe.Helpers.iN 8 (MemSafe.Helpers.zL .b [0, 1, 2, 3, 4, 5, 6, 7]))
    (Copy.blk_steps MemSafe.Helpers.dN MemSafe.Helpers.iN 8 trivial _)
    (keepsB_sound _ _ (by decide_cbv))
    (Copy.blk_nc MemSafe.Helpers.dN MemSafe.Helpers.iN 8 _)
    (Copy.blk_nb MemSafe.Helpers.dN MemSafe.Helpers.iN 8 _)
  have h1 := cnt_loopMZ (σ := σ) (N := N) (M := min M 7) (R := 2 ^ 60) (K := 1) hN60 (by decide) (by decide)
    hlt1 (fun _ _ _ _ _ _ => by omega)
    (Copy.blk_zero MemSafe.Helpers.dN MemSafe.Helpers.iN 1 (MemSafe.Helpers.zL .b [0]))
    (Copy.blk_steps MemSafe.Helpers.dN MemSafe.Helpers.iN 1 trivial _)
    (keepsB_sound _ _ (by decide_cbv))
    (Copy.blk_nc MemSafe.Helpers.dN MemSafe.Helpers.iN 1 _)
    (Copy.blk_nb MemSafe.Helpers.dN MemSafe.Helpers.iN 1 _)
  have hbody : Inv.CostP σ guestCtx (fun s => s.locals.lookup MemSafe.Helpers.nN = some (.val (.word N)))
      MemSafe.Helpers.memzeroBody (tinyCopy M) := by
    unfold MemSafe.Helpers.memzeroBody MemSafe.Helpers.memSkel tinyCopy
    refine Inv.costP_dec fun s' _ hn' v hv _ => ?_
    rw [ev_cw] at hv; cases hv
    refine Inv.CostP.pre (P := JRem N M) ?_ ?_
    · refine Inv.costP_seq (R := JRem N M) (Inv.costP_ite ?_ (Inv.costP_of_cost cost_skip)) ?_ ?_
      · refine Inv.CostP.pre (Inv.costP_seq h32.1 h32.2 h8.1) (fun t _ h => h.1)
      · refine hoare_ite ?_ (hoare_skip fun t _ h _ => h.1)
        refine hoare_pre (hoare_seq h32.2 (fun _ _ _ hr _ _ hn'' => absurd hn'' hr)
          (hoare_pre (hoare_post h8.2 fun r t _ _ h hr => jrem_monoZ (by omega) (h hr)) fun _ _ h => h rfl))
          (fun t _ h => h.1)
      · exact Inv.costP_seq h8b.1 h8b.2 (Inv.costP_seq h1.1
          (hoare_post h1.2 fun r t _ _ h hr => jrem_monoZ (Nat.min_le_left _ _) (h hr))
          (Inv.costP_of_cost (cost_return _)))
    · rintro t _ rfl
      exact ⟨by simp only [setVarHOLFinite]; rw [lookup_update_ne _ _ (by decide)]; exact hn',
        BitVec.ofNat 64 0, lk_set_self _ _ _, by simp, by simp; omega⟩
  exact hbody s hs hn0 hg

private theorem exists_clog {n E : Nat} (hn : n ≤ 2 ^ E) (hE : E ≤ 63) :
    ∃ K ≤ E, MemSafe.Ssz.CLog n K := by
  by_cases h1 : n ≤ 1
  · refine ⟨0, Nat.zero_le _, by decide, by omega, fun i hi => by omega⟩
  · refine ⟨(n - 1).log2 + 1, ?_, ?_, ?_, ?_⟩
    · have hlt : (n - 1).log2 < E := (Nat.log2_lt (by omega)).mpr (by omega)
      omega
    · have hlt : (n - 1).log2 < E := (Nat.log2_lt (by omega)).mpr (by omega)
      omega
    · have h := Nat.lt_log2_self (n := n - 1)
      omega
    · intro i hi
      have hle : 2 ^ (n - 1).log2 ≤ n - 1 := Nat.log2_self_le (by omega)
      have hpow : 2 ^ i ≤ 2 ^ (n - 1).log2 := Nat.pow_le_pow_right (by omega) (by omega)
      omega

def mkPriceLe (E : Nat) : Nat :=
  (1 + 65) + ((1 + 65) + ((1 + 0) + (max ((1 + copy32P + 0) + 0) 0 +
    (1 + 0 + (1 + 2 + ((1 + tinyCopy (2 ^ E * 32) + 0) + ((1 + tinyCopy (2 ^ E * 32) + 0) +
      ((2 * 2 ^ E + (E + 1)) + (mkPadP + mkTailP)))))))))

theorem merkleize_cost_le {E : Nat} (hE : E ≤ 28) :
    Inv.CalleeCostP σ guestCtx (nm "merkleize")
      (fun vs _ => ∃ N : BitVec 64, vs[1]? = some (.val (.word N)) ∧ N.toNat ≤ 2 ^ E)
      (mkPriceLe E) := by
  have h2E : 2 ^ E ≤ 2 ^ 28 := Nat.pow_le_pow_right (by omega) hE
  have hM60 : 2 ^ E * 32 ≤ 2 ^ 60 := by omega
  have hblE : bitLength (2 ^ E) = E + 1 := by
    unfold bitLength
    have hpos : 2 ^ E ≠ 0 := by positivity
    simp only [hpos, if_false, Nat.log2_two_pow]
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, C, D, rfl, -, -, -, -, -, hB, -, -⟩ :=
    MemSafe.Bn.lookupCode_four code_mk (by decide) hl
  intro s0 hs0 ⟨hloc, N, hNarg, hNle⟩ hg0
  simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hNarg
  subst hNarg
  obtain ⟨K, hKE, hCK⟩ := exists_clog hNle (by omega)
  have hK28 : K ≤ 28 := by omega
  have hNK : N.toNat ≤ 2 ^ K := hCK.2.1
  have h2K : 2 ^ K ≤ 2 ^ E := Nat.pow_le_pow_right (by omega) hKE
  have hNBv : N = BitVec.ofNat 64 N.toNat := BitVec.eq_of_toNat_eq (by simp)
  have hclSpec := MemSafe.Ssz.funSpec_ceil_log2 (σ := σ) guestCtx_code
  suffices H : Inv.CostP σ guestCtx
      (fun s => s.locals.lookup (nm "n") = some (.val (.word N))) mkBody (mkPriceLe E) from
    H s0 hs0 (by dsimp only; rw [hloc]; exact hB) hg0
  unfold mkBody mkPriceLe
  refine Band.costP_decCall (Pre := fun _ _ => True)
    (Inv.calleeCostP_of_calleeCost ceil_log2_cost_fast) (fun _ _ _ _ _ _ => trivial)
    ceil_log2_ret_le64 ?_
  intro s _ hn0 _ _ _ v1 st1 hret1 _ _
  obtain ⟨Dl, rfl, hDl⟩ := hret1 v1 rfl
  refine Inv.CostP.pre (P := fun t => t.locals.lookup (nm "n") = some (.val (.word N)) ∧
      t.locals.lookup (nm "dl") = some (.val (.word Dl))) ?_ (by
    rintro t _ rfl; exact ⟨(lk_set_ne _ _ (by decide)).trans hn0, lk_set_self _ _ _⟩)
  refine Band.costP_decCall (Pre := fun _ _ => True)
    (Inv.calleeCostP_of_calleeCost ceil_log2_cost_fast) (fun _ _ _ _ _ _ => trivial)
    hclSpec ?_
  intro s1 _ ⟨hn1, hdl1⟩ vs2 hvs2 _ v2 st2 hret2 _ _
  obtain ⟨vn, vs2', rfl, hvn, hvs2'⟩ := Spec.evs_cons_inv hvs2
  rw [Spec.evs_nil] at hvs2'; cases hvs2'
  change ev s1 (lv (nm "n")) = some vn at hvn
  rw [ev_lv, hn1] at hvn; cases hvn
  have hKret : v2 = .val (.word (BitVec.ofNat 64 K)) := by
    have h := hret2 (by simp [Good]) N.toNat K (by rw [← hNBv]) N.isLt hCK
    cases h; rfl
  subst hKret
  have hKtoNat : (BitVec.ofNat 64 K).toNat = K := MemSafe.Ssz.ofNat_toNat_lt (by omega)
  refine Inv.CostP.pre (P := fun t => t.locals.lookup (nm "n") = some (.val (.word N)) ∧
      t.locals.lookup (nm "dl") = some (.val (.word Dl)) ∧
      t.locals.lookup (nm "dn") = some (.val (.word (BitVec.ofNat 64 K)))) ?_ (by
    rintro t _ rfl
    exact ⟨(lk_set_ne _ _ (by decide)).trans hn1, (lk_set_ne _ _ (by decide)).trans hdl1, lk_set_self _ _ _⟩)
  refine Band.costP_decCall (Pre := fun _ _ => True)
    (Inv.calleeCostP_of_calleeCost (tight_tbl (f := nm "max") (B := 0) (by decide_cbv)))
    (fun _ _ _ _ _ _ => trivial) max_ret_le64 ?_
  intro s2 _ ⟨hn2, hdl2, hdn2⟩ vs3 hvs3 _ v3 st3 hret3 _ _
  obtain ⟨va, vb, rfl, ha, hb⟩ := Spec.Mpt.Leaves.evs_two_inv' hvs3
  change ev s2 (lv (nm "dl")) = some va at ha
  change ev s2 (lv (nm "dn")) = some vb at hb
  rw [ev_lv, hdl2] at ha; cases ha
  rw [ev_lv, hdn2] at hb; cases hb
  obtain ⟨T, rfl, hT⟩ := hret3 Dl (BitVec.ofNat 64 K) rfl hDl (by omega) v3 rfl
  let P1 : PanSemStateFiniteExact 64 σ → Prop := fun t =>
    t.locals.lookup (nm "n") = some (.val (.word N)) ∧
    t.locals.lookup (nm "dn") = some (.val (.word (BitVec.ofNat 64 K))) ∧
    t.locals.lookup (nm "target") = some (.val (.word T))
  refine Inv.CostP.pre (P := P1) ?_ (by
    rintro t _ rfl
    exact ⟨(lk_set_ne _ _ (by decide)).trans hn2, (lk_set_ne _ _ (by decide)).trans hdn2, lk_set_self _ _ _⟩)
  have hite : Cost σ guestCtx (.ite (.cmp .equal (lv (nm "n")) (cw 0))
      (.seq (.call (some (none, none)) (nm "memcpy")
          [lv (nm "out"), .op .add [.var .global (nm "zero_hashes"), .panop .mul [lv (nm "target"), cw 32]], cw 32])
        (.return (cw 0))) .skip) (max ((1 + copy32P + 0) + 0) 0) :=
    cost_ite (cost_seq (call_memcpy32 _ _) (cost_return _)) cost_skip
  refine Inv.costP_seq (R := P1) (Inv.costP_of_cost hite) ?_ ?_
  · intro t _ ⟨h1, h2, h3⟩ _ hr
    exact ⟨(keepsB_sound (nm "n") _ (by decide_cbv) t (Or.inl hr)).trans h1,
      (keepsB_sound (nm "dn") _ (by decide_cbv) t (Or.inl hr)).trans h2,
      (keepsB_sound (nm "target") _ (by decide_cbv) t (Or.inl hr)).trans h3⟩
  -- `mkRest` with `n = N`, `dn = K ≤ E ≤ 28`, `target = T ≤ 64`
  unfold mkRest
  refine Band.costP_decCall (Pre := fun _ _ => True)
    (Inv.calleeCostP_of_calleeCost (tight_tbl (f := nm "heap_mark") (B := 0) (by decide_cbv)))
    (fun _ _ _ _ _ _ => trivial) (funSpec_true _) ?_
  intro s3 _ hp3 _ _ _ _ _ _ _ _
  refine Inv.CostP.pre (P := P1) ?_ (by
    rintro t _ rfl
    exact ⟨(lk_set_ne _ _ (by decide)).trans hp3.1,
      (lk_set_ne _ _ (by decide)).trans hp3.2.1,
      (lk_set_ne _ _ (by decide)).trans hp3.2.2⟩)
  refine Inv.costP_dec fun s4 _ hp4 vsz hvsz _ => ?_
  have hsz_ev : ev s4 (.shift .lsl (cw 1) (lv (nm "dn"))) = some (.val (.word ((1 : BitVec 64) <<< K))) := by
    rw [ev_shift (ev_cw _ 1) (by rw [ev_lv]; exact hp4.2.1), hKtoNat]
    simp [Flapjack.wordShiftHOL, show ¬ (K ≥ 64) by omega]
  change ev s4 (.shift .lsl (cw 1) (lv (nm "dn"))) = some vsz at hvsz
  rw [hsz_ev] at hvsz; cases hvsz
  set Sz : BitVec 64 := (1 : BitVec 64) <<< K
  have hSz_val : Sz.toNat = 2 ^ K := MemSafe.Ssz.shl_one_toNat (by omega)
  let P2 : PanSemStateFiniteExact 64 σ → Prop := fun t =>
    P1 t ∧ t.locals.lookup (nm "size") = some (.val (.word Sz))
  refine Inv.CostP.pre (P := P2) ?_ (by
    rintro t _ rfl
    exact ⟨⟨(lk_set_ne _ _ (by decide)).trans hp4.1, (lk_set_ne _ _ (by decide)).trans hp4.2.1,
      (lk_set_ne _ _ (by decide)).trans hp4.2.2⟩, lk_set_self _ _ _⟩)
  refine Band.costP_decCall (Pre := fun _ _ => True)
    (Inv.calleeCostP_of_calleeCost (tight_tbl (f := nm "alloc") (B := 2) (by decide_cbv)))
    (fun _ _ _ _ _ _ => trivial) (funSpec_true _) ?_
  intro s5 _ hp5 _ _ _ _ _ _ _ _
  refine Inv.CostP.pre (P := P2) ?_ (by
    rintro t _ rfl
    exact ⟨⟨(lk_set_ne _ _ (by decide)).trans hp5.1.1, (lk_set_ne _ _ (by decide)).trans hp5.1.2.1,
      (lk_set_ne _ _ (by decide)).trans hp5.1.2.2⟩, (lk_set_ne _ _ (by decide)).trans hp5.2⟩)
  have keepP2 : ∀ p : ProgHOL 64, keepsB (nm "n") p = true → keepsB (nm "dn") p = true →
      keepsB (nm "target") p = true → keepsB (nm "size") p = true →
      Hoare σ guestCtx P2 p (fun r t => r = none → P2 t) := by
    intro p h1 h2 h3 h4 t _ hpt _ hr
    exact ⟨⟨(keepsB_sound _ _ h1 t (Or.inl hr)).trans hpt.1.1,
      (keepsB_sound _ _ h2 t (Or.inl hr)).trans hpt.1.2.1,
      (keepsB_sound _ _ h3 t (Or.inl hr)).trans hpt.1.2.2⟩,
      (keepsB_sound _ _ h4 t (Or.inl hr)).trans hpt.2⟩
  -- `memcpy(buf, p, n * 32)` bounded by `tinyCopy (2^E * 32)`
  refine Inv.costP_seq (R := P2) ?_ (keepP2 _ rfl rfl rfl rfl) ?_
  · refine Inv.costP_callD (Copy.Bound.memcpy_bound (M := 2 ^ E * 32) hM60 guestCtx_code) ?_
    intro u _ hu vs' hvs' _
    obtain ⟨v0, v1, v2, rfl, -, -, h2⟩ := Spec.Mpt.Leaves.evs_three_inv' hvs'
    have hmul : ev u (.panop .mul [lv (nm "n"), cw 32]) = some (.val (.word (N * BitVec.ofNat 64 32))) := by
      rw [ev_mul2 (by rw [ev_lv]; exact hu.1.1) (ev_cw _ 32)]
    change ev u (.panop .mul [lv (nm "n"), cw 32]) = some v2 at h2
    rw [hmul] at h2; cases h2
    refine ⟨N * BitVec.ofNat 64 32, rfl, ?_⟩
    rw [BitVec.toNat_mul, show (BitVec.ofNat 64 32).toNat = 32 from rfl, Nat.mod_eq_of_lt (by omega)]
    omega
  -- `memzero(buf + n * 32, (size - n) * 32)` bounded by `tinyCopy (2^E * 32)`
  refine Inv.costP_seq (R := P2) ?_ (keepP2 _ rfl rfl rfl rfl) ?_
  · refine Inv.costP_callD (memzero_bound_ssz (M := 2 ^ E * 32) hM60) ?_
    intro u _ hu vs' hvs' _
    obtain ⟨v0, v1, rfl, -, h1⟩ := Spec.Mpt.Leaves.evs_two_inv' hvs'
    have hsub : ev u (.op .sub [lv (nm "size"), lv (nm "n")]) = some (.val (.word (Sz - N))) :=
      ev_op2 (o := .sub) (by rw [ev_lv]; exact hu.2) (by rw [ev_lv]; exact hu.1.1)
    have hmul : ev u (.panop .mul [.op .sub [lv (nm "size"), lv (nm "n")], cw 32]) =
        some (.val (.word ((Sz - N) * BitVec.ofNat 64 32))) := by
      rw [ev_mul2 hsub (ev_cw _ 32)]
    change ev u (.panop .mul [.op .sub [lv (nm "size"), lv (nm "n")], cw 32]) = some v1 at h1
    rw [hmul] at h1; cases h1
    refine ⟨(Sz - N) * BitVec.ofNat 64 32, rfl, ?_⟩
    have hsubN : (Sz - N).toNat = 2 ^ K - N.toNat := by
      rw [BitVec.toNat_sub_of_le (by show N.toNat ≤ Sz.toNat; omega), hSz_val]
    rw [BitVec.toNat_mul, hsubN, show (BitVec.ofNat 64 32).toNat = 32 from rfl, Nat.mod_eq_of_lt (by omega)]
    omega
  -- `cur = size` and `mkRed` bounded by `2 * 2^E + (E + 1)`
  refine Inv.costP_dec fun s6 _ hp6 vcur hvcur _ => ?_
  change ev s6 (lv (nm "size")) = some vcur at hvcur
  rw [ev_lv, hp6.2] at hvcur; cases hvcur
  refine Inv.CostP.pre (P := fun t => P1 t ∧ t.locals.lookup (nm "cur") = some (.val (.word Sz))) ?_ (by
    rintro t _ rfl
    exact ⟨⟨(lk_set_ne _ _ (by decide)).trans hp6.1.1, (lk_set_ne _ _ (by decide)).trans hp6.1.2.1,
      (lk_set_ne _ _ (by decide)).trans hp6.1.2.2⟩, lk_set_self _ _ _⟩)
  refine Inv.costP_seq (R := P1) ?_ ?_ ?_
  · refine (mkRed_cost_le (C := 2 ^ E) (by omega)).pre (fun t _ ht => ⟨Sz, ht.2, by omega⟩) |>.mono (by rw [hblE])
  · intro t _ hpt _ hr
    exact ⟨(keepsB_sound (nm "n") _ (by decide_cbv) t (Or.inl hr)).trans hpt.1.1,
      (keepsB_sound (nm "dn") _ (by decide_cbv) t (Or.inl hr)).trans hpt.1.2.1,
      (keepsB_sound (nm "target") _ (by decide_cbv) t (Or.inl hr)).trans hpt.1.2.2⟩
  refine Inv.costP_dec fun s7 _ hp7 wd hwd _ => ?_
  change ev s7 (lv (nm "dn")) = some wd at hwd
  rw [ev_lv, hp7.2.1] at hwd; cases hwd
  refine Inv.costP_seq (R := fun _ => True) ((mkPad_while_cost hT).pre ?_)
    (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost mkTail_cost)
  rintro t _ rfl
  exact ⟨(lk_set_ne _ _ (by decide)).trans hp7.2.2, BitVec.ofNat 64 K, lk_set_self _ _ _, by omega⟩

/-- Calling `merkleize` with `n = 2^30` can never return normally in `guestCtx`,
because its first reduction pass requires `half = 2^29 = 536,870,912 > mkInnerStride = 486,539,266`
distinct 64-byte slots inside `guestCtx.memaddrs` (`< 29 GiB`). -/
theorem merkleize_no_return_30 :
    FunSpec σ guestCtx (nm "merkleize") (fun vs _ r _ =>
      vs[1]? = some (.val (.word (BitVec.ofNat 64 (2 ^ 30)))) → ∀ v, r ≠ .returned v) := by
  intro vs body callee rs hl s0 hs0 hloc r hr hN30 v hv
  subst hv
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, C, D, rfl, -, -, -, -, -, hB, -, -⟩ :=
    MemSafe.Bn.lookupCode_four code_mk (by decide) hl
  simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hN30
  subst hN30
  have hCLog30 : MemSafe.Ssz.CLog (2 ^ 30) 30 := by decide
  have hclSpec := MemSafe.Ssz.funSpec_ceil_log2 (σ := σ) guestCtx_code
  have hbody : Hoare σ guestCtx
      (fun s => s.locals.lookup (nm "n") = some (.val (.word (BitVec.ofNat 64 (2 ^ 30)))))
      mkBody (fun r' _ => ∀ v', r' ≠ some (.returned v')) := by
    unfold mkBody
    refine Spec.Mpt.Leaves.hoare_decCallL (funSpec_true _) (fun _ _ _ h => h) fun s _ hn0 _ _ _ _ _ _ _ _ => ?_
    refine hoare_pre (P := fun t => t.locals.lookup (nm "n") = some (.val (.word (BitVec.ofNat 64 (2 ^ 30)))))
      ?_ (by rintro t _ rfl; exact (lk_set_ne _ _ (by decide)).trans hn0)
    refine Spec.Mpt.Leaves.hoare_decCallL hclSpec (fun _ _ _ h => h) fun s1 _ hn1 vs2 hvs2 _ v2 _ hret2 _ _ => ?_
    obtain ⟨vn, vs2', rfl, hvn, hvs2'⟩ := Spec.evs_cons_inv hvs2
    rw [Spec.evs_nil] at hvs2'; cases hvs2'
    change ev s1 (lv (nm "n")) = some vn at hvn
    rw [ev_lv, hn1] at hvn; cases hvn
    have hKret : v2 = .val (.word (BitVec.ofNat 64 30)) := by
      have h := hret2 (by simp [Good]) (2 ^ 30) 30 rfl (by decide) hCLog30
      cases h; rfl
    subst hKret
    refine hoare_pre (P := fun t => t.locals.lookup (nm "n") = some (.val (.word (BitVec.ofNat 64 (2 ^ 30)))) ∧
        t.locals.lookup (nm "dn") = some (.val (.word (BitVec.ofNat 64 30))))
      ?_ (by rintro t _ rfl; exact ⟨(lk_set_ne _ _ (by decide)).trans hn1, lk_set_self _ _ _⟩)
    refine Spec.Mpt.Leaves.hoare_decCallL (funSpec_true _) (fun _ _ _ h => h) fun s2 _ ⟨hn2, hdn2⟩ _ _ _ _ _ _ _ _ => ?_
    let P1 : PanSemStateFiniteExact 64 σ → Prop := fun t =>
      t.locals.lookup (nm "n") = some (.val (.word (BitVec.ofNat 64 (2 ^ 30)))) ∧
      t.locals.lookup (nm "dn") = some (.val (.word (BitVec.ofNat 64 30)))
    refine hoare_pre (P := P1) ?_ (by
      rintro t _ rfl; exact ⟨(lk_set_ne _ _ (by decide)).trans hn2, (lk_set_ne _ _ (by decide)).trans hdn2⟩)
    refine hoare_seq (R := fun r' t => r' = none ∧ P1 t) ?_
      (fun _ _ _ hr' _ h => absurd h.1 hr') (hoare_pre ?_ fun _ _ h => h.2)
    · refine hoare_ite ?_ (hoare_skip fun _ _ hp => ⟨rfl, hp.1⟩)
      intro t _ ⟨hp, w, hw, hw0⟩ _
      have hev := ev_cmp (o := .equal) (s := t) (a := lv (nm "n")) (b := cw 0)
        (by rw [ev_lv]; exact hp.1) (ev_cw t 0)
      change ev t (.cmp .equal (lv (nm "n")) (cw 0)) = some (.val (.word w)) at hw
      rw [hev] at hw; cases hw; exact absurd rfl hw0
    unfold mkRest
    refine Spec.Mpt.Leaves.hoare_decCallL (funSpec_true _) (fun _ _ _ h => h) fun s3 _ hp3 _ _ _ _ _ _ _ _ => ?_
    refine hoare_pre (P := P1) ?_ (by
      rintro t _ rfl; exact ⟨(lk_set_ne _ _ (by decide)).trans hp3.1, (lk_set_ne _ _ (by decide)).trans hp3.2⟩)
    refine hoare_dec fun s4 _ hp4 vsz hvsz _ => ?_
    have hsz_ev : ev s4 (.shift .lsl (cw 1) (lv (nm "dn"))) = some (.val (.word ((1 : BitVec 64) <<< 30))) := by
      rw [ev_shift (ev_cw _ 1) (by rw [ev_lv]; exact hp4.2)]
      simp [Flapjack.wordShiftHOL, show (BitVec.ofNat 64 30).toNat = 30 from rfl]
    change ev s4 (.shift .lsl (cw 1) (lv (nm "dn"))) = some vsz at hvsz
    rw [hsz_ev] at hvsz; cases hvsz
    have hsz30 : ((1 : BitVec 64) <<< 30) = BitVec.ofNat 64 (2 ^ 30) := by decide
    rw [hsz30]
    let P2 : PanSemStateFiniteExact 64 σ → Prop := fun t =>
      t.locals.lookup (nm "size") = some (.val (.word (BitVec.ofNat 64 (2 ^ 30))))
    refine hoare_pre (P := P2) ?_ (by rintro t _ rfl; exact lk_set_self _ _ _)
    refine Spec.Mpt.Leaves.hoare_decCallL (funSpec_true _) (fun _ _ _ h => h) fun s5 _ hp5 _ _ _ _ _ _ _ _ => ?_
    refine hoare_pre (P := P2) ?_ (by rintro t _ rfl; exact (lk_set_ne _ _ (by decide)).trans hp5)
    refine hoare_seq (R := fun r' t => (r' = none → P2 t) ∧ ∀ v', r' ≠ some (.returned v'))
      (hoare_callD (funSpec_true _) fun _ _ h _ _ _ _ _ _ _ => ⟨fun _ => h, fun _ h0 => by cases h0⟩)
      (fun _ _ _ _ _ h => h.2) (hoare_pre ?_ fun _ _ h => h.1 rfl)
    refine hoare_seq (R := fun r' t => (r' = none → P2 t) ∧ ∀ v', r' ≠ some (.returned v'))
      (hoare_callD (funSpec_true _) fun _ _ h _ _ _ _ _ _ _ => ⟨fun _ => h, fun _ h0 => by cases h0⟩)
      (fun _ _ _ _ _ h => h.2) (hoare_pre ?_ fun _ _ h => h.1 rfl)
    refine hoare_dec fun s6 _ hp6 vcur hvcur _ => ?_
    change ev s6 (lv (nm "size")) = some vcur at hvcur
    rw [ev_lv, hp6] at hvcur; cases hvcur
    refine hoare_pre (P := fun t => t.locals.lookup (nm "cur") = some (.val (.word (BitVec.ofNat 64 (2 ^ 30)))))
      ?_ (by rintro t _ rfl; exact lk_set_self _ _ _)
    refine hoare_seq (R := fun r' _ => r' ≠ none ∧ ∀ v', r' ≠ some (.returned v')) ?_
      (fun _ _ _ _ _ h => h.2) (fun _ _ h => absurd rfl h.1)
    intro t ht hcur
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    have hcond : ev t (.cmp .less (cw 1) (lv (nm "cur"))) = some (.val (.word 1)) := by
      rw [ev_cmp (ev_cw t 1) (by rw [ev_lv]; exact hcur)]; rfl
    split
    · rename_i w hw
      have hw1 : w = 1#64 := by
        have h' : ev t (.cmp .less (cw 1) (lv (nm "cur"))) = some (.val (.word w)) := hw
        rw [hcond] at h'; cases h'; rfl
      subst hw1
      split
      · split
        · intro htr; simp [Tracked] at htr
        · rename_i hclk0
          intro htr
          have hdecs : InCtx (decClockHOLFinite t) guestCtx := ht
          have hcur_d : (decClockHOLFinite t).locals.lookup (nm "cur") = some (.val (.word (BitVec.ofNat 64 (2 ^ 30)))) := hcur
          cases ho : (evaluateHOLFiniteState (decClockHOLFinite t) mkOuter).1 with
          | none =>
            have hle := (mkOuter_completes_half_le (Cur := BitVec.ofNat 64 (2 ^ 30))
              (decClockHOLFinite t) hdecs hcur_d (by rw [ho]; trivial)).1 ho
            have hbad : ¬ (((BitVec.ofNat 64 (2 ^ 30) >>> 1)).toNat ≤ mkInnerStride) := by decide
            exact absurd hle hbad
          | some rv =>
            cases rv with
            | «continue» =>
              exact absurd ho (noContB_sound mkOuter (by decide_cbv) (decClockHOLFinite t))
            | «break» =>
              exact absurd ho (mkOuter_noExit (decClockHOLFinite t) hdecs).1
            | returned v' =>
              exact absurd ho ((mkOuter_noExit (decClockHOLFinite t) hdecs).2 v')
            | «exception» _ _ => exact ⟨by simp, fun _ h => by cases h⟩
            | timeOut => exact ⟨by simp, fun _ h => by cases h⟩
            | «error» => exact ⟨by simp, fun _ h => by cases h⟩
            | finalFfi _ => exact ⟨by simp, fun _ h => by cases h⟩
      · intro _; exact absurd (by decide : (1#64 : BitVec 64) ≠ 0) (by assumption)
    · intro htr; simp [Tracked] at htr
  have hres := hbody s0 hs0 (by dsimp only; rw [hloc]; exact hB) (by rw [hr]; trivial)
  rw [hr] at hres
  exact hres v rfl

#eval ("mkInnerStride", mkInnerStride)
#eval ("mkRedP", mkRedP)
#eval ("mkPriceFast", mkPriceFast)
#eval ("mkPriceLe 28", mkPriceLe 28)
#print axioms ceil_log2_cost_fast
#print axioms sha256_pair_hit_a
#print axioms merkleize_cost_fast
#print axioms merkleize_cost_le
#print axioms merkleize_no_return_30

end InitECandidate.Solver.Ssz.MerkleFast
