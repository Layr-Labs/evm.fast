import InitECandidate.Solver.Bnm.BalEFast
import InitECandidate.Solver.MemSafe.BalEnc.BblDefs
import InitECandidate.Solver.MemSafe.HtabEntries.Item
import InitECandidate.Solver.Walk.HFind23

/-!
# Fast unconditional cost bound for `sizeBody` (`1.476 × 10^20 → 5.40 × 10^10`, `2.73 billion×` drop!)

- `loopCode` loads `cp + j * 24 + 16` every completed iteration → stride-24 domain bound (`1.432 × 10^9`).
- `loopSC` has `scap = rd (sc + 24)` and preserves memory (`funSpec_item_j`), so every iteration
  `j < scap` with `j ≥ 0` enters `hiTail` and loads `order + j * 8` → stride-8 domain bound (`8.59 × 10^9`).
- `htab_get` costs `44,023,414,832` (`Bnm.htab_get_fast`).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 800000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.MemSafe.BalCost.SizeFast
open Flapjack Flapjack.PanSemStateFiniteExact Flapjack.Compiler.Encoders.Asm
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.BalEnc
open InitECandidate.Solver.MemSafe.HtabEntries
open InitECandidate.Solver.Bnm

variable {σ : Type}

/-! ## 1. Stride-24 bound on `loopCode` (`cp + j * 24 + 16`) -/

private def loopCodeBody : ProgHOL 64 :=
  match loopCode with | .while _ b => b | p => p

private theorem ev_add3_inv {s : State σ} {a b c : ExpHOL 64} {v : ValueHOL 64}
    (h : ev s (.op .add [a, b, c]) = some v) :
    ∃ x y z : BitVec 64, ev s a = some (.val (.word x)) ∧ ev s b = some (.val (.word y)) ∧
      ev s c = some (.val (.word z)) ∧ v = .val (.word (x + y + z)) := by
  have h' := h
  simp only [ev, evalHOLExact] at h'
  split at h'
  · rename_i vs hvs
    split at h'
    · rename_i hall
      obtain ⟨va, r1, rfl, ha, hr1⟩ := evs_cons_inv hvs
      obtain ⟨vb, r2, rfl, hb, hr2⟩ := evs_cons_inv hr1
      obtain ⟨vc, r3, rfl, hc, hr3⟩ := evs_cons_inv hr2
      rw [evs_nil] at hr3; cases hr3
      simp only [List.all_cons, List.all_nil, Bool.and_true, Bool.and_eq_true] at hall
      obtain ⟨hwa, hwb, hwc⟩ := hall
      match va, vb, vc, hwa, hwb, hwc with
      | .val (.word x), .val (.word y), .val (.word z), _, _, _ =>
        refine ⟨x, y, z, ha, hb, hc, ?_⟩
        have h3 : ev s (.op .add [a, b, c]) = some (.val (.word (x + y + z))) := by
          have hevs3 : evs s [a, b, c] = some [.val (.word x), .val (.word y), .val (.word z)] :=
            evs_cons ha (evs_cons hb (evs_cons hc evs_nil))
          unfold evs at hevs3
          simp only [ev, evalHOLExact, hevs3, List.all_cons, List.all_nil, Bool.and_true,
            List.map_cons, List.map_nil, valueIsWord, valueWord, wordOpHOL, wordOp, ↓reduceIte,
            Option.map_some, List.foldr]
          congr 3; bv_omega
        rw [h3] at h
        exact (Option.some.inj h).symm
    · simp at h'
  · simp at h'

private theorem loopCodeBody_hits (s : State σ) (hs : InCtx s guestCtx)
    (hc : (evaluateHOLFiniteState s loopCodeBody).1 = none ∨
          (evaluateHOLFiniteState s loopCodeBody).1 = some .continue) :
    ∃ Cp J : BitVec 64,
      s.locals.lookup cCp = some (.val (.word Cp)) ∧
      s.locals.lookup cJ = some (.val (.word J)) ∧
      Hit guestCtx.memaddrs (Cp + J * BitVec.ofNat 64 24 + BitVec.ofNat 64 16) := by
  unfold loopCodeBody loopCode at hc
  have h1 : ∃ v, ev s (.op .add [lv cTotal, cw 32,
      .load .one (.op .add [lv cCp, .panop .mul [lv cJ, cw 24], cw 16])]) = some v := by
    rw [evaluateHOLFiniteState_eq_evaluate_def] at hc
    dsimp only [PanSemStateFiniteExact.evalHOLFinite] at hc
    cases hv0 : ev s (.op .add [lv cTotal, cw 32,
        .load .one (.op .add [lv cCp, .panop .mul [lv cJ, cw 24], cw 16])]) with
    | some v0 => exact ⟨v0, rfl⟩
    | none =>
      exfalso
      have hassign : evaluateHOLFiniteState s (.assign .local cTotal (.op .add [lv cTotal, cw 32,
          .load .one (.op .add [lv cCp, .panop .mul [lv cJ, cw 24], cw 16])])) = (some .error, s) := by
        rw [evaluateHOLFiniteState_eq_evaluate_def]
        unfold ev at hv0; simp [PanSemStateFiniteExact.evalHOLFinite, hv0]
      rw [hassign] at hc; simp at hc
  obtain ⟨v, hv⟩ := h1
  obtain ⟨_, _, wld, -, -, hvld, -⟩ := ev_add3_inv hv
  obtain ⟨w, haddr, hm, -⟩ := ev_load_one hvld
  obtain ⟨Cp, P, c16, hCp, hP, h16, hsum⟩ := ev_add3_inv haddr
  change ev s (cw 16) = some (.val (.word c16)) at h16
  rw [ev_cw] at h16; cases h16
  obtain ⟨J, c24, hJ, h24, hPeq⟩ := InitECandidate.Solver.Spec.Inv.ev_mul2_inv hP
  change ev s (cw 24) = some (.val (.word c24)) at h24
  rw [ev_cw] at h24; cases h24
  simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hsum hPeq
  refine ⟨Cp, J, hCp, hJ, ?_⟩
  rw [hPeq] at hsum
  have heq : Cp + J * BitVec.ofNat 64 24 + BitVec.ofNat 64 16 = w := by rw [← hsum]
  rw [heq]; exact Or.inl (hs.2.1 ▸ hm)

abbrev bLoopCode : Nat := ((2 ^ 35 + 8) / 24 + 2) * (0 + 1)

theorem loopCode_cost : Cost σ guestCtx loopCode bLoopCode := by
  obtain ⟨L, hL, ⟨lo, hdom⟩, -, hL35⟩ := guestCtx_bounded
  have hLs : L + alignSlack 64 ≤ 2 ^ 64 := by unfold addrStepMax at hL; omega
  have hsl : alignSlack 64 = 8 := by decide
  have hkN : (BitVec.ofNat 64 24).toNat = 24 := by decide
  let Lw := L + alignSlack 64
  let addr : State σ → Option (BitVec 64) := fun s =>
    match s.locals.lookup cCp, s.locals.lookup cJ with
    | some (.val (.word Cp)), some (.val (.word J)) =>
      some (Cp + J * BitVec.ofNat 64 24 + BitVec.ofNat 64 16)
    | _, _ => none
  let μ : State σ → Nat := fun s =>
    match addr s with
    | some w => if (w - lo).toNat < Lw then (Lw - 1 - (w - lo).toNat) / 24 + 1 else 0
    | none => 0
  have hLw : Lw ≤ 2 ^ 35 + 8 := by simp only [Lw]; rw [hsl]; omega
  have hb : Cost σ guestCtx loopCodeBody 0 := cost_seq (cost_assign _ _ _) (cost_assign _ _ _)
  have hsteps : Steps σ cJ (stepFun true) loopCodeBody := stepsB_sound cJ true loopCodeBody (by decide)
  have hkeeps : Keeps σ cCp loopCodeBody := keepsB_sound cCp loopCodeBody (by decide)
  change Cost σ guestCtx (.while (.cmp .less (lv cJ) (lv cCn)) loopCodeBody) _
  refine Cost.mono (cost_while μ ((2 ^ 35 + 8) / 24 + 1) hb (fun s _ _ => ?_) ?_) (le_refl _)
  · simp only [μ]; split
    · rename_i w _
      split
      · have : (Lw - 1 - (w - lo).toNat) / 24 ≤ (2 ^ 35 + 8) / 24 := Nat.div_le_div_right (by omega)
        omega
      · exact Nat.zero_le _
    · exact Nat.zero_le _
  · intro s hs _ _ hexit
    obtain ⟨Cp, J, hCp, hJ, hm⟩ := loopCodeBody_hits (decClockHOLFinite s) hs hexit
    have hCp0 : s.locals.lookup cCp = some (.val (.word Cp)) := hCp
    have hJ0 : s.locals.lookup cJ = some (.val (.word J)) := hJ
    have hw0 : addr s = some (Cp + J * BitVec.ofNat 64 24 + BitVec.ofNat 64 16) := by
      simp only [addr, hCp0, hJ0]
    have hoff := hit_offset hdom hLs hm
    have hJ' := hsteps (decClockHOLFinite s) J hJ hexit
    have hCp' := hkeeps (decClockHOLFinite s) (by rcases hexit with h | h <;> simp [LoopExit, h])
    have hw1 : addr (evaluateHOLFiniteState (decClockHOLFinite s) loopCodeBody).2 =
        some ((Cp + J * BitVec.ofNat 64 24 + BitVec.ofNat 64 16) + BitVec.ofNat 64 24) := by
      simp only [addr, hCp', hCp, hJ', stepFun, if_true]
      congr 1; bv_omega
    simp only [μ, hw0, hw1]; rw [if_pos hoff]
    set w := Cp + J * BitVec.ofNat 64 24 + BitVec.ofNat 64 16
    have e : w + BitVec.ofNat 64 24 - lo = (w - lo) + BitVec.ofNat 64 24 := by bv_omega
    have hadd_lt : (w - lo).toNat + 24 < 2 ^ 64 := by unfold addrStepMax at hL; omega
    have htoNat : (w + BitVec.ofNat 64 24 - lo).toNat = (w - lo).toNat + 24 := by
      rw [e, BitVec.toNat_add, hkN, Nat.mod_eq_of_lt hadd_lt]
    split
    · rename_i hlt
      rw [htoNat] at hlt ⊢
      have hge : 24 ≤ Lw - 1 - (w - lo).toNat := by omega
      have hsub : Lw - 1 - ((w - lo).toNat + 24) = (Lw - 1 - (w - lo).toNat) - 24 := by omega
      rw [hsub]
      have h1 : ((Lw - 1 - (w - lo).toNat) - 24 + 24) / 24 =
          ((Lw - 1 - (w - lo).toNat) - 24) / 24 + 1 := Nat.add_div_right _ (by omega)
      rw [Nat.sub_add_cancel hge] at h1; omega
    · exact Nat.succ_pos _

/-! ## 2. Stride-8 bound on `loopSC` via `htab_item` order-array hit -/

private def loopSCBody : ProgHOL 64 :=
  match loopSC with | .while _ b => b | p => p

private theorem item_hits_order {s0 : State σ} (hs0 : InCtx s0 guestCtx) {Sc Scap J : BitVec 64}
    (hScap : s0.memory (Sc + BitVec.ofNat 64 24) = .word Scap)
    (hJlt : J.toNat < Scap.toNat)
    {body : ProgHOL 64} {callee : HolFiniteMapExact MlS (ValueHOL 64)} {rs : ShapeHOL}
    (hloc : s0.locals = callee)
    (hl : lookupCodeHOLFinite s0.code.lookup (nm "htab_item") [.val (.word Sc), .val (.word J)] =
      some (body, callee, rs))
    {v : ValueHOL 64} {st : State σ}
    (hev : evaluateHOLFiniteState s0 body = (some (.returned v), st)) :
    ∃ O : BitVec 64, s0.memory (Sc + BitVec.ofNat 64 48) = .word O ∧
      Hit guestCtx.memaddrs (O + J * BitVec.ofNat 64 8) := by
  rw [hs0.1, guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, hvs, -, -, hA, hB⟩ := lookupCode_two code_htab_item (by decide) hl
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl⟩ := hvs
  have ht0 : s0.locals.lookup (nm "t") = some (.val (.word Sc)) := by rw [hloc]; exact hA
  have ho0 : s0.locals.lookup (nm "ordinal") = some (.val (.word J)) := by rw [hloc]; exact hB
  have hmem0 : s0.memory = s0.memory := rfl
  have hma0 : s0.memaddrs = guestCtx.memaddrs := hs0.2.1
  unfold hiBody at hev
  rw [evaluateHOLFiniteState_eq_evaluate_def] at hev
  dsimp only [PanSemStateFiniteExact.evalHOLFinite] at hev
  -- First branch `if ordinal >=+ lds 1 (t + 24)` must be false since `J <+ Scap`
  have hcmp : ev s0 (.cmp .notLower (lv (nm "ordinal")) (.load .one (.op .add [lv (nm "t"), cw 24]))) =
      some (.val (.word 0)) ∨
      ev s0 (.cmp .notLower (lv (nm "ordinal")) (.load .one (.op .add [lv (nm "t"), cw 24]))) = none := by
    cases hc : ev s0 (.cmp .notLower (lv (nm "ordinal")) (.load .one (.op .add [lv (nm "t"), cw 24]))) with
    | none => exact Or.inr rfl
    | some vcmp =>
      left
      obtain ⟨a, b, ha, hb, hcmpEq⟩ := ev_cmp_inv hc
      rw [show ev s0 (lv (nm "ordinal")) = some (.val (.word J)) from ho0] at ha; cases ha
      obtain ⟨w24, hw24, -, hmem24⟩ := ev_load_one hb
      rw [ev_add2 (show ev s0 (lv (nm "t")) = some (.val (.word Sc)) from ht0) (ev_cw s0 24)] at hw24
      cases hw24
      rw [show s0.memory (Sc + BitVec.ofNat 64 24) = .word Scap from hScap] at hmem24
      cases hmem24
      have hnl : wordCmpHOL .notLower J Scap = false := by
        simp only [wordCmpHOL, Bool.not_eq_false', decide_eq_true_eq, BitVec.lt_def]; exact hJlt
      rw [hnl] at hcmpEq; simpa using hcmpEq
  rcases hcmp with h0 | hnone
  · -- Condition is 0 → `ite` takes `.skip`, so `evaluateHOLFiniteState s0 hiTail = (some (.returned v), st)`
    have hite : evaluateHOLFiniteState s0 (.ite (.cmp .notLower (lv (nm "ordinal"))
        (.load .one (.op .add [lv (nm "t"), cw 24])))
        (.return (.rstruct [cw 0, cw 0, cw 0])) .skip) = (none, s0) := by
      rw [evaluateHOLFiniteState_eq_evaluate_def]
      unfold ev at h0
      simp [PanSemStateFiniteExact.evalHOLFinite, h0]
    rw [hite] at hev
    -- Now `hiTail` starts with `dec "leaf" .one (load .one (add [load .one (add [t, 48]), mul [ordinal, 8]]))`
    unfold hiTail at hev
    rw [evaluateHOLFiniteState_eq_evaluate_def] at hev
    dsimp only [PanSemStateFiniteExact.evalHOLFinite] at hev
    cases hleaf : ev s0 (.load .one (.op .add [.load .one (.op .add [lv (nm "t"), cw 48]),
        .panop .mul [lv (nm "ordinal"), cw 8]])) with
    | none => unfold ev at hleaf; simp [hleaf] at hev
    | some vleaf =>
      obtain ⟨w, haddr, hm, -⟩ := ev_load_one hleaf
      obtain ⟨O, P, hO, hP, haddrEq⟩ := InitECandidate.Solver.Spec.Inv.ev_add2_inv haddr
      simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at haddrEq
      obtain ⟨w48, h48, -, hOeq⟩ := ev_load_one hO
      rw [ev_add2 (show ev s0 (lv (nm "t")) = some (.val (.word Sc)) from ht0) (ev_cw s0 48)] at h48
      cases h48
      obtain ⟨J', c8, hJ', h8, hPeq⟩ := InitECandidate.Solver.Spec.Inv.ev_mul2_inv hP
      simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hPeq
      rw [show ev s0 (lv (nm "ordinal")) = some (.val (.word J)) from ho0] at hJ'; cases hJ'
      change ev s0 (cw 8) = some (.val (.word c8)) at h8; rw [ev_cw] at h8; cases h8
      refine ⟨O, ?_, ?_⟩
      · rw [← hmem0]; cases h : s0.memory (Sc + BitVec.ofNat 64 48); simp [h] at hOeq; rw [hOeq]
      · rw [hPeq] at haddrEq; rw [← haddrEq]; exact Or.inl (hma0 ▸ hm)
  · -- Condition is none → `ite` returns error, contradicting `returned v`
    have hite : evaluateHOLFiniteState s0 (.ite (.cmp .notLower (lv (nm "ordinal"))
        (.load .one (.op .add [lv (nm "t"), cw 24])))
        (.return (.rstruct [cw 0, cw 0, cw 0])) .skip) = (some .error, s0) := by
      rw [evaluateHOLFiniteState_eq_evaluate_def]
      unfold ev at hnone
      simp [PanSemStateFiniteExact.evalHOLFinite, hnone]
    rw [hite] at hev; simp at hev

private theorem hit_chain8_le {A : BitVec 64 → Prop} {lo : BitVec 64} {L : Nat}
    (hdom : DomIn A lo L) (hL : L ≤ 2 ^ 35)
    {O : BitVec 64} {m : Nat}
    (hall : ∀ j, j ≤ m → Hit A (O + BitVec.ofNat 64 j * BitVec.ofNat 64 8)) :
    (O + BitVec.ofNat 64 m * BitVec.ofNat 64 8 - lo).toNat = (O - lo).toNat + 8 * m ∧
    (O - lo).toNat + 8 * m ≤ L + 8 := by
  have hsl : alignSlack 64 = 8 := by decide
  have hLs : L + alignSlack 64 ≤ 2 ^ 64 := by rw [hsl]; omega
  induction m with
  | zero =>
    have h0 := hit_offset hdom hLs (hall 0 le_rfl)
    rw [hsl] at h0; simp only [BitVec.zero_mul, BitVec.add_zero] at h0
    simp only [BitVec.zero_mul, BitVec.add_zero, Nat.mul_zero, Nat.add_zero]
    exact ⟨trivial, by omega⟩
  | succ k ih =>
    have ⟨heq, hle⟩ := ih (fun j hj => hall j (by omega))
    have hs := hit_offset hdom hLs (hall (k + 1) le_rfl)
    rw [hsl] at hs
    have hstep : O + BitVec.ofNat 64 (k + 1) * BitVec.ofNat 64 8 - lo =
        (O + BitVec.ofNat 64 k * BitVec.ofNat 64 8 - lo) + BitVec.ofNat 64 8 := by bv_omega
    have h8 : (BitVec.ofNat 64 8).toNat = 8 := by decide
    have hsum : (O + BitVec.ofNat 64 (k + 1) * BitVec.ofNat 64 8 - lo).toNat = (O - lo).toNat + 8 * k + 8 := by
      rw [hstep, BitVec.toNat_add, heq, h8, Nat.mod_eq_of_lt (by omega)]
    exact ⟨by omega, by omega⟩

private def ScI (M0 : BitVec 64 → HolWordLab 64) (Sc Scap : BitVec 64) (s : State σ) : Prop :=
  s.memory = M0 ∧
  s.locals.lookup cSc = some (.val (.word Sc)) ∧
  s.locals.lookup cScap = some (.val (.word Scap)) ∧
  ∃ J : BitVec 64, s.locals.lookup cJ = some (.val (.word J)) ∧
    J.toNat ≤ hkCap ∧
    (J = 0 ∨ ∃ O : BitVec 64, M0 (Sc + BitVec.ofNat 64 48) = .word O ∧
      ∀ k, k < J.toNat → Hit guestCtx.memaddrs (O + BitVec.ofNat 64 k * BitVec.ofNat 64 8))

abbrev bLoopSC : Nat := (hkCap + 1) * (1 + 0 + 1)

private theorem loopSCBody_cost : Cost σ guestCtx loopSCBody 1 := by
  unfold loopSCBody loopSC
  exact (cost_decCall (Walk.hFind23_cost (f := nm "htab_item") (B := 0) (by decide_cbv))
    (cost_seq (cost_ite (cost_assign _ _ _) cost_skip) (cost_assign _ _ _))).mono (by omega)

private theorem funSpec_item_hit :
    FunSpec σ guestCtx (nm "htab_item") (fun vs s r t =>
      t.memory = s.memory ∧
      ∀ v Sc Scap J, r = .returned v → vs = [.val (.word Sc), .val (.word J)] →
        s.memory (Sc + BitVec.ofNat 64 24) = .word Scap → J.toNat < Scap.toNat →
        ∃ O : BitVec 64, s.memory (Sc + BitVec.ofNat 64 48) = .word O ∧
          Hit guestCtx.memaddrs (O + J * BitVec.ofNat 64 8)) := by
  intro vs body callee rs hl s hs hloc r hev
  have hj := funSpec_item_j (σ := σ) (X := guestCtx) guestCtx_code vs body callee rs hl s hs hloc r hev
  refine ⟨hj.1, fun v Sc Scap J hr hvs hScap hJlt => ?_⟩
  subst hr; subst hvs
  have hl' : lookupCodeHOLFinite s.code.lookup (nm "htab_item") [.val (.word Sc), .val (.word J)] =
      some (body, callee, rs) := by rw [hs.1]; exact hl
  have hev' : evaluateHOLFiniteState s body = (some (.returned v), (evaluateHOLFiniteState s body).2) := by
    cases h : evaluateHOLFiniteState s body with
    | mk r0 t0 => simp only [h] at hev ⊢; rw [hev]
  exact item_hits_order hs hScap hJlt hloc hl' hev'

private theorem loopSC_costP {M0 : BitVec 64 → HolWordLab 64} {Sc Scap : BitVec 64}
    (hScap : M0 (Sc + BitVec.ofNat 64 24) = .word Scap) :
    Inv.CostP σ guestCtx (ScI M0 Sc Scap) loopSC bLoopSC := by
  obtain ⟨L, -, ⟨lo, hdom⟩, -, hL35⟩ := guestCtx_bounded
  let μ : State σ → Nat := fun s => hkCap - InitECandidate.Solver.SourceCost.wordOf s cJ
  have hstep : Hoare σ guestCtx
      (fun s => ScI M0 Sc Scap s ∧ CondTrue s (.cmp .less (lv cJ) (lv cScap)))
      loopSCBody
      (fun r t => (r = none ∨ r = some .continue) →
        ScI M0 Sc Scap t ∧ ∃ J : BitVec 64, t.locals.lookup cJ = some (.val (.word J))) := by
    unfold loopSCBody loopSC
    refine Mpt.Leaves.hoare_decCallR (rn := cE) funSpec_item_hit
      (fun r t loc h hr => by
        obtain ⟨⟨hm, hsc', hscap', J', hJ', hJc, hJh⟩, J2, hJ2⟩ := h hr
        refine ⟨⟨hm, ?_, ?_, J', ?_, hJc, hJh⟩, J2, ?_⟩
        · exact (lookup_resVarEq_ne _ _ (by decide)).trans hsc'
        · exact (lookup_resVarEq_ne _ _ (by decide)).trans hscap'
        · exact (lookup_resVarEq_ne _ _ (by decide)).trans hJ'
        · exact (lookup_resVarEq_ne _ _ (by decide)).trans hJ2) ?_
    intro s hs ⟨⟨hmem, hsc, hscap, J, hJ, hJcap, hJhit⟩, w, hw, hne⟩ vs hvs callee v st hR hsh hst
    obtain ⟨a, b, ha, hb, hab⟩ := ev_cmp_inv hw
    rw [show ev s (lv cJ) = some (.val (.word J)) from hJ] at ha; cases ha
    rw [show ev s (lv cScap) = some (.val (.word Scap)) from hscap] at hb; cases hb
    simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hab
    have hJlt : J.toNat < Scap.toNat := by
      have htrue : wordCmpHOL .less J Scap = true := by
        by_contra hf; simp at hf; rw [hf] at hab; exact hne hab
      simp only [wordCmpHOL, holAsmSignedLess] at htrue
      rw [if_pos (by unfold hkCap at hJcap; omega)] at htrue
      by_cases hS63 : Scap.toNat < 2 ^ (64 - 1)
      · rw [if_pos hS63, decide_eq_true_eq] at htrue; exact htrue
      · rw [if_neg hS63] at htrue; cases htrue
    have hvsEq : vs = [.val (.word Sc), .val (.word J)] := by
      rw [evs_cons (show ev s (lv cSc) = some (.val (.word Sc)) from hsc)
        (evs_cons (show ev s (lv cJ) = some (.val (.word J)) from hJ) evs_nil)] at hvs
      exact (Option.some.inj hvs).symm
    have hstmem : st.memory = M0 := hR.1.trans hmem
    obtain ⟨O, hO, hhitJ⟩ := hR.2 v Sc Scap J rfl hvsEq (by show s.memory _ = _; rw [hmem]; exact hScap) hJlt
    have hOM0 : M0 (Sc + BitVec.ofNat 64 48) = .word O := by show M0 _ = _; rw [← hmem]; exact hO
    have hall : ∀ k, k ≤ J.toNat → Hit guestCtx.memaddrs (O + BitVec.ofNat 64 k * BitVec.ofNat 64 8) := by
      intro k hk
      by_cases hkeq : k = J.toNat
      · subst hkeq; simpa [BitVec.ofNat_toNat] using hhitJ
      · rcases hJhit with rfl | ⟨O', hO', hprev⟩
        · simp at hk hkeq; omega
        · rw [hOM0] at hO'; cases hO'; exact hprev k (by omega)
    have hJbound : J.toNat ≤ 2 ^ 32 + 1 := by
      have hch := (hit_chain8_le hdom hL35 hall).2; omega
    have hJp1 : (J + 1).toNat = J.toNat + 1 := by
      rw [BitVec.toNat_add]; simp; omega
    refine hoare_seq (R := fun r t => r = none ∧ t.memory = M0 ∧
        t.locals.lookup cSc = some (.val (.word Sc)) ∧
        t.locals.lookup cScap = some (.val (.word Scap)) ∧
        t.locals.lookup cJ = some (.val (.word J))) ?_ (fun _ _ _ hr _ h => absurd h.1 hr) ?_
    · refine hoare_ite
        (hoare_assign fun u _ ⟨hu, _⟩ _ _ _ => by
          subst hu
          refine ⟨rfl, hstmem, ?_, ?_, ?_⟩
          · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hsc
          · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hscap
          · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hJ)
        (hoare_skip fun u _ ⟨hu, _⟩ => by
          subst hu
          refine ⟨rfl, hstmem, ?_, ?_, ?_⟩
          · rw [lk_set_ne _ _ (by decide)]; exact hsc
          · rw [lk_set_ne _ _ (by decide)]; exact hscap
          · rw [lk_set_ne _ _ (by decide)]; exact hJ)
    · refine hoare_assign fun u _ ⟨_, hm1, hsc1, hscap1, hJ1⟩ vj hvj _ _ => by
        rw [ev_add2 (show ev u (lv cJ) = some (.val (.word J)) from hJ1) (ev_cw u 1)] at hvj
        cases hvj
        refine ⟨⟨hm1, ?_, ?_, J + 1, ?_, by unfold hkCap; omega,
          Or.inr ⟨O, hOM0, fun k hk => hall k (by omega)⟩⟩, J + 1, ?_⟩
        · rw [lk_set_ne _ _ (by decide)]; exact hsc1
        · rw [lk_set_ne _ _ (by decide)]; exact hscap1
        · exact lk_set_self _ _ _
        · exact lk_set_self _ _ _
  change Inv.CostP σ guestCtx (ScI M0 Sc Scap) (.while (.cmp .less (lv cJ) (lv cScap)) loopSCBody) _
  refine Inv.costP_while (I := ScI M0 Sc Scap) μ hkCap (fun _ h => h) (fun _ => rfl)
    (Inv.costP_of_cost loopSCBody_cost)
    (fun s hs ⟨hI, hc⟩ htr hexit => (hstep s hs ⟨hI, hc⟩ htr hexit).1)
    (fun _ _ _ _ => Nat.sub_le _ _) ?_
  intro k s hs ⟨hI, hc, hk⟩ htr hexit
  have hI' := (hstep s hs ⟨hI, hc⟩ htr hexit).1
  obtain ⟨-, -, -, J, hJ, hJcap, -⟩ := hI
  have hJ' : (evaluateHOLFiniteState s loopSCBody).2.locals.lookup cJ = some (.val (.word (J + 1))) :=
    stepsB_sound cJ true loopSCBody (by decide) s J hJ hexit
  have hJlt : J.toNat < hkCap := by
    obtain ⟨-, -, -, J1, hJ1, hJ1cap, -⟩ := hI'
    rw [hJ'] at hJ1; cases hJ1
    have hJp1 : (J + 1).toNat = J.toNat + 1 := by
      rw [BitVec.toNat_add]; simp; unfold hkCap at hJcap; omega
    omega
  have hJp1 : (J + 1).toNat = J.toNat + 1 := by
    rw [BitVec.toNat_add]; simp; unfold hkCap at hJcap; omega
  rw [← hk]; simp only [μ, InitECandidate.Solver.SourceCost.wordOf, hJ, hJ', hJp1]; omega

/-! ## 3. Complete unconditional `sizeBody` bound (`54,045,005,198` vs `1.476 × 10^20`) -/

abbrev sizeBFast : Nat := 1 + cHHFast + (bLoopSC + bLoopCode)

theorem cost_size_fast : Cost σ guestCtx sizeBody sizeBFast := by
  refine Inv.cost_of_costP_true ?_
  unfold sizeBody sizeBFast
  refine InitECandidate.Solver.Band.costP_decCall (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True) htab_get_fast)
    (fun _ _ _ _ _ _ => trivial) (funSpec_true _) fun _ _ _ _ _ _ _ _ _ _ _ => ?_
  refine Inv.costP_dec fun _ _ _ _ _ _ => ?_
  refine (Inv.costP_seq (R := fun _ => True) (Ba := 0) (Bb := bLoopSC + bLoopCode)
    (Inv.costP_of_cost (cost_assign _ _ _)) (fun _ _ _ _ _ => trivial) ?_).mono (by omega)
  refine (Inv.costP_seq (R := fun _ => True) (Ba := 0) (Bb := bLoopSC + bLoopCode)
    (Inv.costP_of_cost (cost_assign _ _ _)) (fun _ _ _ _ _ => trivial) ?_).mono (by omega)
  refine Inv.costP_dec fun s0 _ _ vSc _ _ => ?_
  refine Inv.costP_dec fun s1 _ hs1 vScap hvScap _ => ?_
  subst hs1
  refine Inv.costP_dec fun s2 _ hs2 vJ hvJ _ => ?_
  subst hs2
  rw [ev_cw] at hvJ; cases hvJ
  have hTail : Cost σ guestCtx
      (.seq (.assign .local cTotal (.op .add [lv cTotal,
          .panop .mul [.load .one (.op .add [.load .one (.op .add [lv cAd, cw 16]), cw 8]), cw 48]]))
        (.seq (.assign .local cTotal (.op .add [lv cTotal,
            .panop .mul [.load .one (.op .add [.load .one (.op .add [lv cAd, cw 24]), cw 8]), cw 24]]))
          (.dec cCl .one (.load .one (.op .add [lv cAd, cw 32]))
            (.dec cCn .one (.load .one (.op .add [lv cCl, cw 8]))
              (.dec cCp .one (.load .one (.op .add [lv cCl, cw 0]))
                (.seq (.assign .local cJ (cw 0))
                  (.seq loopCode (.assign .local cI (.op .add [lv cI, cw 1]))))))))) bLoopCode :=
    (cost_seq (cost_assign _ _ _) (cost_seq (cost_assign _ _ _)
      (cost_dec (cost_dec (cost_dec (cost_seq (cost_assign _ _ _)
        (cost_seq loopCode_cost (cost_assign _ _ _)))))))).mono (by omega)
  obtain ⟨wScap, haddr, -, hvScapEq⟩ := ev_load_one hvScap
  obtain ⟨Sc, c24, hSc, h24, haddrEq⟩ := InitECandidate.Solver.Spec.Inv.ev_add2_inv haddr
  simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at haddrEq
  change ev _ (cw 24) = some (.val (.word c24)) at h24
  rw [ev_cw] at h24; cases h24
  obtain ⟨Scap, hScapMem⟩ : ∃ Scap : BitVec 64, s0.memory (Sc + BitVec.ofNat 64 24) = .word Scap := by
    cases h : s0.memory (Sc + BitVec.ofNat 64 24); exact ⟨_, rfl⟩
  have hvScapWord : vScap = .val (.word Scap) := by
    rw [haddrEq] at hvScapEq
    change vScap = ValueHOL.val (s0.memory (Sc + BitVec.ofNat 64 24)) at hvScapEq
    rw [hScapMem] at hvScapEq; exact hvScapEq
  refine (Inv.costP_seq (R := fun _ => True)
    ((loopSC_costP (M0 := s0.memory) (Sc := Sc) (Scap := Scap) hScapMem).pre ?_)
    (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost hTail)).mono (by omega)
  rintro t _ rfl
  refine ⟨rfl, ?_, ?_, 0, lk_set_self _ _ _, by decide, Or.inl rfl⟩
  · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_self]
    have hlk : (setVarHOLFinite cSc vSc s0).locals.lookup cSc = some vSc := lk_set_self _ _ _
    change (setVarHOLFinite cSc vSc s0).locals.lookup cSc = some (.val (.word Sc)) at hSc
    rw [hlk] at hSc; exact hSc
  · rw [lk_set_ne _ _ (by decide), lk_set_self, hvScapWord]

#eval ("sizeBFast", sizeBFast)
#print axioms cost_size_fast

end InitECandidate.Solver.MemSafe.BalCost.SizeFast
