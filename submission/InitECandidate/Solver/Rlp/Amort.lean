import InitECandidate.Solver.Spec.RlpValidate
import InitECandidate.Solver.Spec.Mpt.Leaves.SliceFns
import InitECandidate.Solver.Spec.Inv.HtabFind
import InitECandidate.Solver.Improvements.FourthConditionalCallCost

/-!
# Amortized RLP validation

`_rlp_validate_items_body(P, Ln)` runs at most `2 · cnt(P, Ln) + 2` iterations, where `cnt(P, Ln)` counts the
domain hits among `P, …, P + Ln - 1` (the measure of `Spec.RlpValidate`, bounded by the hit count of this call's
own range instead of the whole domain): `rv_body_costC`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.Spec
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost

variable {σ : Type} {X : Ctx 64}

/-- The validation loop with the hit count of its own range. -/
theorem rv_loop_costC (hC : X.code.lookup = guestCode)
    {Bh Ba : Nat} (hh : CalleeCost σ X (nm "rlp_item_header") Bh)
    (ha : CalleeCost σ X (nm "scratch_alloc") Ba) (P : BitVec 64) (Ln : Nat) (hLn : Ln ≤ 2 ^ 64) :
    CostP σ X (RvInv X.memaddrs P Ln) (.while rvCond rvLoopBody)
      ((2 * cnt X.memaddrs P Ln + 2) * (Bh + Ba + 3)) := by
  refine (costP_while_inv (RvInv X.memaddrs P Ln) (rvMu X.memaddrs P Ln) (2 * cnt X.memaddrs P Ln + 1)
    (rvLoopBody_cost hh ha) (fun s h => ⟨h, rfl⟩) ?_ (rv_step hC hLn)).mono (le_of_eq (by
    rw [show 2 * cnt X.memaddrs P Ln + 1 + 1 = 2 * cnt X.memaddrs P Ln + 2 by omega,
      show Bh + Ba + 2 + 1 = Bh + Ba + 3 by omega]))
  intro s _ ⟨Pos, End, Top, Go, es, hst⟩ _
  rw [rvMu_eq hLn hst]
  have h1 := hst.2.2.2
  unfold gmu
  split <;> omega

/-- The function body from arguments `P`, `Lw`. -/
theorem rv_body_costC (hC : X.code.lookup = guestCode)
    {Bh Ba : Nat} (hh : CalleeCost σ X (nm "rlp_item_header") Bh)
    (ha : CalleeCost σ X (nm "scratch_alloc") Ba) (P Lw : BitVec 64) :
    CostP σ X (fun s => s.locals.lookup (nm "p") = some (.val (.word P)) ∧
        s.locals.lookup (nm "len") = some (.val (.word Lw))) rvBody
      ((2 * cnt X.memaddrs P Lw.toNat + 2) * (Bh + Ba + 3)) := by
  unfold rvBody
  refine costP_dec (P' := fun s => s.locals.lookup (nm "top") = some (.val (.word 0)) ∧
      s.locals.lookup (nm "p") = some (.val (.word P)) ∧
      s.locals.lookup (nm "len") = some (.val (.word Lw))) ?_ ?_
  rotate_left
  · intro s _ ⟨hp, hl⟩ v hv _
    rw [ev_cw] at hv; cases hv
    refine ⟨lk_set_self _ _ _, ?_, ?_⟩
    · rw [lk_set_ne _ _ (by decide)]; exact hp
    · rw [lk_set_ne _ _ (by decide)]; exact hl
  refine costP_dec (P' := fun s => s.locals.lookup (nm "top") = some (.val (.word 0)) ∧
      s.locals.lookup (nm "pos") = some (.val (.word P)) ∧
      s.locals.lookup (nm "p") = some (.val (.word P)) ∧
      s.locals.lookup (nm "len") = some (.val (.word Lw))) ?_ ?_
  rotate_left
  · intro s _ ⟨htop, hp, hl⟩ v hv _
    rw [ev_lw hp] at hv; cases hv
    refine ⟨?_, lk_set_self _ _ _, ?_, ?_⟩
    · rw [lk_set_ne _ _ (by decide)]; exact htop
    · rw [lk_set_ne _ _ (by decide)]; exact hp
    · rw [lk_set_ne _ _ (by decide)]; exact hl
  refine costP_dec (P' := fun s => s.locals.lookup (nm "top") = some (.val (.word 0)) ∧
      s.locals.lookup (nm "pos") = some (.val (.word P)) ∧
      s.locals.lookup (nm "end") = some (.val (.word (P + Lw)))) ?_ ?_
  rotate_left
  · intro s _ ⟨htop, hpos, hp, hl⟩ v hv _
    rw [ev_add2 (ev_lw hp) (ev_lw hl)] at hv; cases hv
    refine ⟨?_, ?_, lk_set_self _ _ _⟩
    · rw [lk_set_ne _ _ (by decide)]; exact htop
    · rw [lk_set_ne _ _ (by decide)]; exact hpos
  refine costP_dec (P' := RvInv X.memaddrs P Lw.toNat) ?_ ?_
  · refine (costP_seq_cost (rv_loop_costC hC hh ha P Lw.toNat (Nat.le_of_lt Lw.isLt)) (cost_return _)).mono ?_
    omega
  · intro s _ ⟨htop, hpos, hend⟩ v hv _
    rw [ev_cw] at hv
    cases hv
    refine ⟨P, P + Lw, 0, BitVec.ofNat 64 1, [], ⟨⟨?_, ?_, ?_, lk_set_self _ _ _⟩, ?_⟩⟩
    · rw [lk_set_ne _ _ (by decide)]; exact hpos
    · rw [lk_set_ne _ _ (by decide)]; exact hend
    · rw [lk_set_ne _ _ (by decide)]; exact htop
    · refine ⟨⟨0, 0, ⟨rfl, by rw [off_add_self]⟩, fun h => absurd rfl h⟩, ?_, ?_⟩
      · rw [off_self]; exact Nat.zero_le _
      · rw [off_self]; simp

/-! ## The header byte is a domain hit -/

theorem kbyte_hit {m : MemSafe.Mem} {d : BitVec 64 → Prop} {be : Bool} {a : BitVec 64} {b : UInt8}
    (h : Inv.kbyte m d be a = some b) : Hit d a := by
  unfold Inv.kbyte panMemLoadByteHOL at h
  dsimp only at h
  split at h <;> (try split at h) <;> first | exact Or.inr ‹_› | simp at h

/-- A returning `rlp_item_header(P, L)` read the mapped byte at `P`. -/
theorem hdr_hit (hC : X.code.lookup = guestCode) :
    FunSpec σ X (nm "rlp_item_header") (fun vs _ r _ => ∀ v, r = .returned v →
      ∀ P L : BitVec 64, vs = [.val (.word P), .val (.word L)] → Hit X.memaddrs P) := by
  refine funSpec_of_hoare (R := fun vs _ _ _ => ∀ P L : BitVec 64, vs = [.val (.word P), .val (.word L)] →
    Hit X.memaddrs P) ?_
  intro vs body callee rs hl s0 hs0 hloc
  rw [hC] at hl
  obtain ⟨rfl, -, A0, B0, rfl, -, -, hA, -⟩ := lookupCode_two code_rlp_item_header (by decide) hl
  unfold hdrBody
  refine hoare_guard_seq (funRet_rlp_fail hC) ?_
  refine hoare_dec fun s hs ⟨hss, _⟩ v hv _ => ?_
  subst hss
  obtain ⟨w, hw, byte, hb, -⟩ := Inv.ev_loadByte_inv hv
  have hhit : Hit X.memaddrs w := by
    have := kbyte_hit hb
    rwa [hs.2.1] at this
  intro t _ _ _ v' _ P L hvs
  simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvs
  obtain ⟨rfl, rfl⟩ := hvs
  have : ev s (lv (nm "p")) = some (.val (.word P)) := by rw [ev_lv, hloc]; exact hA
  rw [this] at hw; cases hw
  exact hhit

/-! ## A potential loop rule -/

/-- Each iteration from `s` costs at most `k · (g + 1)` (with `g ≤ Φ s`), and a completed one has `1 ≤ g` and
lowers the potential `Φ` by at least `g`: the loop costs at most `(2k + 1) · Φ s + k + 1`. -/
theorem costP_while_pot_aux {I : PanSemStateFiniteExact 64 σ → Prop} {c : ExpHOL 64} {body : ProgHOL 64}
    (Φ : PanSemStateFiniteExact 64 σ → Nat) (k : Nat)
    (hclk : ∀ s, I s → I (decClockHOLFinite s)) (hΦclk : ∀ s, Φ (decClockHOLFinite s) = Φ s)
    (hstep : ∀ s, InCtx s X → I s → CondTrue s c → ∃ g, g ≤ Φ s ∧
      Inv.CostP σ X (fun t => t = s) body (k * (g + 1)) ∧
      Hoare σ X (fun t => t = s) body (fun r t => r = none ∨ r = some .continue →
        I t ∧ 1 ≤ g ∧ Φ t + g ≤ Φ s)) :
    ∀ n (s : PanSemStateFiniteExact 64 σ), InCtx s X → I s → Φ s < n →
      Good (evaluateHOLFiniteState s (.while c body)).1 →
      s.clock ≤ (evaluateHOLFiniteState s (.while c body)).2.clock + ((2 * k + 1) * Φ s + k + 1) := by
  intro n
  induction n with
  | zero => intro s _ _ h; omega
  | succ n ih =>
      intro s hs hi hΦ hto
      revert hto
      rw [evaluateHOLFiniteState_eq_evaluate_def s (.while c body)]
      dsimp only
      split
      · rename_i w hw
        split
        · rename_i hne
          have hcond : CondTrue s c := ⟨w, hw, hne⟩
          split
          · intro hto; exact absurd rfl hto.1
          · rename_i hclock
            have hdecs : InCtx (decClockHOLFinite s) X := hs
            have hcl : (decClockHOLFinite s).clock + 1 = s.clock := by
              simp [decClockHOLFinite]; omega
            obtain ⟨g, hgΦ, hcost, hhoare⟩ := hstep (decClockHOLFinite s) hdecs (hclk s hi)
              (Inv.condTrue_decClock.mpr hcond)
            rw [hΦclk] at hgΦ hhoare
            have hctx := inCtx_eval hdecs body
            have hab : k * (g + 1) ≤ (2 * k + 1) * Φ s + k := by
              have h0 := Nat.mul_le_mul_left k hgΦ
              have e1 : k * (g + 1) = k * g + k := by ring
              have e : (2 * k + 1) * Φ s = k * Φ s + k * Φ s + Φ s := by ring
              omega
            cases ho : (evaluateHOLFiniteState (decClockHOLFinite s) body).1 with
            | none =>
              simp only []
              intro hto
              have b1 := hcost _ hdecs rfl (by rw [ho]; simp [Good])
              have hp := hhoare _ hdecs rfl (by rw [ho]; trivial)
              rw [ho] at hp
              obtain ⟨hI', hg1, hle⟩ := hp (Or.inl rfl)
              have r1 := ih _ hctx hI' (by omega) hto
              have : k * (g + 1) + (2 * k + 1) * Φ (evaluateHOLFiniteState (decClockHOLFinite s) body).2 + 1 ≤
                  (2 * k + 1) * Φ s := by
                have h1 := Nat.mul_le_mul_left (2 * k + 1) hle
                rw [Nat.mul_add] at h1
                have h2 : k * (g + 1) = k * g + k := by ring
                have h3 : (2 * k + 1) * g = k * g + k * g + g := by ring
                have h4 := Nat.mul_le_mul_left k hg1
                omega
              omega
            | some r =>
              cases r with
              | «continue» =>
                simp only []
                intro hto
                have b1 := hcost _ hdecs rfl (by rw [ho]; simp [Good])
                have hp := hhoare _ hdecs rfl (by rw [ho]; trivial)
                rw [ho] at hp
                obtain ⟨hI', hg1, hle⟩ := hp (Or.inr rfl)
                have r1 := ih _ hctx hI' (by omega) hto
                have : k * (g + 1) + (2 * k + 1) * Φ (evaluateHOLFiniteState (decClockHOLFinite s) body).2 + 1 ≤
                    (2 * k + 1) * Φ s := by
                  have h1 := Nat.mul_le_mul_left (2 * k + 1) hle
                  rw [Nat.mul_add] at h1
                  have h2 : k * (g + 1) = k * g + k := by ring
                  have h3 : (2 * k + 1) * g = k * g + k * g + g := by ring
                  have h4 := Nat.mul_le_mul_left k hg1
                  omega
                omega
              | «break» =>
                simp only []
                intro _
                have b1 := hcost _ hdecs rfl (by rw [ho]; simp [Good])
                (try dsimp only); omega
              | _ =>
                simp only []
                intro hto
                have b1 := hcost _ hdecs rfl (by rw [ho]; exact hto)
                (try dsimp only); omega
        · intro _; (try dsimp only); omega
      · intro _; (try dsimp only); omega

theorem costP_while_pot {I : PanSemStateFiniteExact 64 σ → Prop} {c : ExpHOL 64} {body : ProgHOL 64}
    (Φ : PanSemStateFiniteExact 64 σ → Nat) (k M : Nat)
    (hclk : ∀ s, I s → I (decClockHOLFinite s)) (hΦclk : ∀ s, Φ (decClockHOLFinite s) = Φ s)
    (hM : ∀ s, InCtx s X → I s → Φ s ≤ M)
    (hstep : ∀ s, InCtx s X → I s → CondTrue s c → ∃ g, g ≤ Φ s ∧
      Inv.CostP σ X (fun t => t = s) body (k * (g + 1)) ∧
      Hoare σ X (fun t => t = s) body (fun r t => r = none ∨ r = some .continue →
        I t ∧ 1 ≤ g ∧ Φ t + g ≤ Φ s)) :
    Inv.CostP σ X I (.while c body) ((2 * k + 1) * M + k + 1) := by
  intro s hs hi hg
  have := costP_while_pot_aux Φ k hclk hΦclk hstep (Φ s + 1) s hs hi (by omega) hg
  have := Nat.mul_le_mul_left (2 * k + 1) (hM s hs hi)
  omega

/-! ## Per-range callee bounds -/

abbrev vbB (Bh Ba c : Nat) : Nat := (2 * c + 2) * (Bh + Ba + 3)

theorem vbody_callee (hC : X.code.lookup = guestCode)
    {Bh Ba : Nat} (hh : CalleeCost σ X (nm "rlp_item_header") Bh)
    (ha : CalleeCost σ X (nm "scratch_alloc") Ba) (P Lw : BitVec 64) :
    Inv.CalleeCostP σ X (nm "_rlp_validate_items_body") (fun vs _ => vs = [.val (.word P), .val (.word Lw)])
      (vbB Bh Ba (cnt X.memaddrs P Lw.toNat)) := by
  intro vs body callee rs hl s hs ⟨hloc, hvs⟩ hg
  subst hvs
  rw [hC] at hl
  obtain ⟨rfl, -, A, B, hAB, -, -, hA, hB⟩ := lookupCode_two code_rlp_validate_items_body (by decide) hl
  simp only [List.cons.injEq, and_true] at hAB
  obtain ⟨rfl, rfl⟩ := hAB
  exact (rv_body_costC hC hh ha P Lw s hs ⟨by rw [hloc]; exact hA, by rw [hloc]; exact hB⟩ hg).1

abbrev rviB (Bh Ba Bm Br c : Nat) : Nat := 1 + Bm + ((1 + vbB Bh Ba c + (1 + Br + 0 + 0)) + ((1 + Br + 0) + 0))

theorem rvi_callee (hC : X.code.lookup = guestCode)
    {Bh Ba Bm Br : Nat} (hh : CalleeCost σ X (nm "rlp_item_header") Bh)
    (ha : CalleeCost σ X (nm "scratch_alloc") Ba) (hm : CalleeCost σ X (nm "scratch_mark") Bm)
    (hr : CalleeCost σ X (nm "scratch_release") Br) (P Lw : BitVec 64) :
    Inv.CalleeCostP σ X (nm "rlp_validate_items") (fun vs _ => vs = [.val (.word P), .val (.word Lw)])
      (rviB Bh Ba Bm Br (cnt X.memaddrs P Lw.toNat)) := by
  intro vs body callee rs hl
  rw [hC] at hl
  obtain ⟨rfl, -, A, B, rfl, -, -, hA, hB⟩ := lookupCode_two code_rlp_validate_items (by decide) hl
  refine Inv.CostP.pre (P := fun s => s.locals.lookup (nm "p") = some A ∧ s.locals.lookup (nm "len") = some B ∧
      [A, B] = [.val (.word P), .val (.word Lw)]) ?_ (fun s _ ⟨hloc, hvs⟩ => ⟨by rw [hloc]; exact hA,
      by rw [hloc]; exact hB, hvs⟩)
  unfold rviBody
  refine FourthConditionalCallCost.costP_decCall (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost hm)
    (fun _ _ _ _ _ _ => trivial) (funSpec_true _) ?_
  intro s _ ⟨hpA, hlB, hvs⟩ _ _ _ v st _ _ _
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl⟩ := hvs
  refine Inv.costP_dec fun t _ ht v' hv' _ => ?_
  subst ht
  have hp : ∀ u : PanSemStateFiniteExact 64 σ, u = setVarHOLFinite (nm "e") v'
      (setVarHOLFinite (nm "mark") v { st with locals := s.locals }) →
      u.locals.lookup (nm "p") = some (.val (.word P)) ∧ u.locals.lookup (nm "len") = some (.val (.word Lw)) := by
    rintro u rfl
    refine ⟨?_, ?_⟩
    · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hpA
    · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hlB
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_seq (cost_call (Bh := 0) hr (fun _ _ _ _ h => by simp at h)) (cost_return _)))
  refine Inv.costP_call (vbody_callee hC hh ha P Lw) ?_ ?_
  · intro u _ hu vs hvs _
    obtain ⟨h1, h2⟩ := hp u hu
    obtain ⟨x1, r1, rfl, e1, h1'⟩ := evs_cons_inv hvs
    obtain ⟨x2, r2, rfl, e2, h2'⟩ := evs_cons_inv h1'
    rw [evs_nil] at h2'; cases h2'
    rw [ev_lw h1] at e1; rw [ev_lw h2] at e2
    cases e1; cases e2; rfl
  · intro r hid hv hpr h
    simp only [Option.some.injEq, Prod.mk.injEq] at h
    obtain ⟨-, -, -, rfl⟩ := h
    exact cost_seq (cost_call (Bh := 0) hr (fun _ _ _ _ h => by simp at h)) (cost_raise _ _)

abbrev totB (Bh Ba Bm Br c : Nat) : Nat := 1 + Bh + (max (1 + rviB Bh Ba Bm Br c + 0) 0 + 0)

theorem rviB_mono {Bh Ba Bm Br c c' : Nat} (h : c ≤ c') : rviB Bh Ba Bm Br c ≤ rviB Bh Ba Bm Br c' := by
  unfold rviB vbB
  have := Nat.mul_le_mul_right (Bh + Ba + 3) (show 2 * c + 2 ≤ 2 * c' + 2 by omega)
  omega

/-- `rlp_item_total(P, L)` with `T = itot(P)`: priced by the hits of its own item `[P, P + T)`. -/
theorem total_callee (hC : X.code.lookup = guestCode)
    {Bh Ba Bm Br : Nat} (hh : CalleeCost σ X (nm "rlp_item_header") Bh)
    (ha : CalleeCost σ X (nm "scratch_alloc") Ba) (hm : CalleeCost σ X (nm "scratch_mark") Bm)
    (hr : CalleeCost σ X (nm "scratch_release") Br) (P L : BitVec 64) (T : Nat) :
    Inv.CalleeCostP σ X (nm "rlp_item_total")
      (fun vs s => vs = [.val (.word P), .val (.word L)] ∧
        (Mpt.Leaves.itot s.memory s.be P).toNat = T)
      (totB Bh Ba Bm Br (cnt X.memaddrs P (min T L.toNat))) := by
  intro vs body callee rs hl
  rw [hC] at hl
  obtain ⟨rfl, -, A, B, rfl, -, -, hA, hB⟩ := lookupCode_two code_rlp_item_total (by decide) hl
  unfold totalBody totB
  refine FourthConditionalCallCost.costP_decCall (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost hh)
    (fun _ _ _ _ _ _ => trivial) (FunSpec.and (Mpt.Leaves.funSpec_rlp_item_header_tot hC) (hdr_hit hC)) ?_
  intro s _ ⟨hloc, hvs, hT⟩ vs' hvs' callee v st hR _ _
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl⟩ := hvs
  have hp : ev s (lv (nm "p")) = some (.val (.word P)) := by rw [ev_lv, hloc]; exact hA
  have hl' : ev s (lv (nm "len")) = some (.val (.word L)) := by rw [ev_lv, hloc]; exact hB
  have hvs'' : vs' = [.val (.word P), .val (.word L)] := by
    obtain ⟨x1, r1, rfl, e1, h1'⟩ := evs_cons_inv hvs'
    obtain ⟨x2, r2, rfl, e2, h2'⟩ := evs_cons_inv h1'
    rw [evs_nil] at h2'; cases h2'
    rw [hp] at e1; rw [hl'] at e2; cases e1; cases e2; rfl
  obtain ⟨a, b, c, rfl, hab, -, hle⟩ := hR.1 v rfl P L hvs''
  have hT' : a.toNat + b.toNat = T := by
    rw [← hT]
    have : (callEntryStateHOLFinite s callee).memory = s.memory := rfl
    have hbe : (callEntryStateHOLFinite s callee).be = s.be := rfl
    rw [this, hbe] at hab
    rw [← hab, BitVec.toNat_add, Nat.mod_eq_of_lt (by have := L.isLt; omega)]
  refine Inv.costP_seq (R := fun _ => True) (Inv.costP_ite ?_ (Inv.costP_of_cost cost_skip))
    (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))
  have hmin : min T L.toNat = T := Nat.min_eq_left (by omega)
  have hcnt : cnt X.memaddrs (P + a) b.toNat ≤ cnt X.memaddrs P (min T L.toNat) := by
    rw [hmin, ← hT', cnt_add, show P + BitVec.ofNat 64 a.toNat = P + a by rw [BitVec.ofNat_toNat, BitVec.setWidth_eq]]
    omega
  refine (Inv.costP_callD (rvi_callee hC hh ha hm hr (P + a) b) ?_).mono (by
    have := rviB_mono (Bh := Bh) (Ba := Ba) (Bm := Bm) (Br := Br) hcnt
    omega)
  intro u _ ⟨hu, _⟩ vs hvs _
  subst hu
  have hh' : ev (setVarHOLFinite (nm "h") (.rStruct [.val (.word a), .val (.word b), .val (.word c)])
      { st with locals := s.locals }) (lv (nm "h")) =
      some (.rStruct [.val (.word a), .val (.word b), .val (.word c)]) := by rw [ev_lv]; exact lk_set_self _ _ _
  have hp2 : ev (setVarHOLFinite (nm "h") (.rStruct [.val (.word a), .val (.word b), .val (.word c)])
      { st with locals := s.locals }) (lv (nm "p")) = some (.val (.word P)) := by
    rw [ev_lv, lk_set_ne _ _ (by decide)]; show s.locals.lookup _ = _; rw [hloc]; exact hA
  obtain ⟨x1, r1, rfl, e1, h1'⟩ := evs_cons_inv hvs
  obtain ⟨x2, r2, rfl, e2, h2'⟩ := evs_cons_inv h1'
  rw [evs_nil] at h2'; cases h2'
  rw [ev_add2 hp2 (by rw [ev_rfield hh']; rfl)] at e1
  rw [ev_rfield hh'] at e2
  cases e1; cases e2; rfl

/-- `rlp_item_total(P, L)` returns `itot(P)`, which is in `[1, L]`, and `P` is a hit. -/
theorem total_ret (hC : X.code.lookup = guestCode) :
    FunSpec σ X (nm "rlp_item_total") (fun vs s r _ => ∀ v, r = .returned v →
      ∀ P L : BitVec 64, vs = [.val (.word P), .val (.word L)] → ∃ T : BitVec 64, v = .val (.word T) ∧
        T = Mpt.Leaves.itot s.memory s.be P ∧ 1 ≤ T.toNat ∧ T.toNat ≤ L.toNat ∧ Hit X.memaddrs P) := by
  refine funSpec_of_hoare (R := fun vs s v _ => ∀ P L : BitVec 64, vs = [.val (.word P), .val (.word L)] →
    ∃ T : BitVec 64, v = .val (.word T) ∧ T = Mpt.Leaves.itot s.memory s.be P ∧ 1 ≤ T.toNat ∧
      T.toNat ≤ L.toNat ∧ Hit X.memaddrs P) ?_
  intro vs body callee rs hl s0 _ hloc
  rw [hC] at hl
  obtain ⟨rfl, -, A, B, rfl, -, -, hA, hB⟩ := lookupCode_two code_rlp_item_total (by decide) hl
  unfold totalBody
  refine hoare_decCallS (FunSpec.and (Mpt.Leaves.funSpec_rlp_item_header_tot hC) (hdr_hit hC)) ?_
  intro s _ hst vs' hvs' callee v st hR _ _
  subst hst
  have hvs'' : vs' = [A, B] := by
    obtain ⟨x1, r1, rfl, e1, h1'⟩ := evs_cons_inv hvs'
    obtain ⟨x2, r2, rfl, e2, h2'⟩ := evs_cons_inv h1'
    rw [evs_nil] at h2'; cases h2'
    rw [ev_lv, hloc, hA] at e1; rw [ev_lv, hloc, hB] at e2
    cases e1; cases e2; rfl
  subst hvs''
  refine hoare_seq (R := fun r t => r = none ∧ t.locals.lookup (nm "h") = some v) ?_
    (fun _ _ _ hr _ h => absurd h.1 hr) ?_
  · refine hoare_ite ?_ (hoare_skip fun u _ ⟨hu, _⟩ => ⟨rfl, by rw [hu]; exact lk_set_self _ _ _⟩)
    refine hoare_callD (funSpec_true _) fun u _ ⟨hu, _⟩ _ _ _ _ st' _ _ => ⟨rfl, ?_⟩
    show u.locals.lookup _ = _
    rw [hu]; exact lk_set_self _ _ _
  · refine hoare_return fun u _ ⟨_, hh⟩ v'' hv'' => ?_
    intro v3 hv3 P L hAB
    simp only [Option.some.injEq, PanSemResultExact.returned.injEq] at hv3
    subst hv3
    obtain ⟨a, b, c, rfl, hab, hlo, hle⟩ := hR.1 _ rfl P L hAB
    have hhit := hR.2 _ rfl P L hAB
    have hhv : ev u (lv (nm "h")) = some (.rStruct [.val (.word a), .val (.word b), .val (.word c)]) := by
      rw [ev_lv]; exact hh
    rw [ev_add2 (by rw [ev_rfield hhv]; rfl) (by rw [ev_rfield hhv]; rfl)] at hv''
    cases hv''
    have htn : (a + b).toNat = a.toNat + b.toNat := by
      rw [BitVec.toNat_add, Nat.mod_eq_of_lt (by have := L.isLt; omega)]
    exact ⟨a + b, rfl, hab, by rw [htn]; omega, by rw [htn]; exact hle, hhit⟩

/-! ## `rlp_list_count` -/

theorem cnt_mono_n (D : BitVec 64 → Prop) (b : BitVec 64) {m n : Nat} (h : m ≤ n) : cnt D b m ≤ cnt D b n := by
  have e : n = m + (n - m) := by omega
  rw [e, cnt_add]; omega

def LcI (s : PanSemStateFiniteExact 64 σ) : Prop :=
  (∃ O : BitVec 64, s.locals.lookup (nm "off") = some (.val (.word O)) ∧ O.toNat ≤ (wl s (nm "len")).toNat) ∧
    ∃ C : BitVec 64, s.locals.lookup (nm "count") = some (.val (.word C))

noncomputable def lcPhi (D : BitVec 64 → Prop) (s : PanSemStateFiniteExact 64 σ) : Nat :=
  cnt D (wl s (nm "p") + wl s (nm "off")) ((wl s (nm "len")).toNat - (wl s (nm "off")).toNat)

theorem totB_lin (Bh Ba Bm Br c : Nat) :
    totB Bh Ba Bm Br c = totB Bh Ba Bm Br 0 + 2 * (Bh + Ba + 3) * c := by
  unfold totB rviB vbB
  simp only [Nat.max_zero, Nat.add_zero]
  ring

abbrev lcK (Bh Ba Bm Br : Nat) : Nat := totB Bh Ba Bm Br 0 + 2 * (Bh + Ba + 3) + 1

theorem lc_step (hC : X.code.lookup = guestCode)
    {Bh Ba Bm Br : Nat} (hh : CalleeCost σ X (nm "rlp_item_header") Bh)
    (ha : CalleeCost σ X (nm "scratch_alloc") Ba) (hm : CalleeCost σ X (nm "scratch_mark") Bm)
    (hr : CalleeCost σ X (nm "scratch_release") Br) :
    ∀ s, InCtx s X → LcI s → CondTrue s countCond → ∃ g, g ≤ lcPhi X.memaddrs s ∧
      Inv.CostP σ X (fun t => t = s) countLoopBody (lcK Bh Ba Bm Br * (g + 1)) ∧
      Hoare σ X (fun t => t = s) countLoopBody (fun r t => r = none ∨ r = some .continue →
        LcI t ∧ 1 ≤ g ∧ lcPhi X.memaddrs t + g ≤ lcPhi X.memaddrs s) := by
  intro s _ ⟨⟨O, ho, hOL⟩, C, hc⟩ hcond
  obtain ⟨w, hw, hw0⟩ := hcond
  obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
  rw [ev_lw ho] at hx; cases hx
  have hly : s.locals.lookup (nm "len") = some (.val (.word y)) := hy
  have hwl : wl s (nm "len") = y := wl_of hly
  have hOy : O.toNat < y.toNat := by
    simp only [wordCmpHOL, decide_eq_true_eq, BitVec.lt_def] at hxy; exact hxy
  set P := wl s (nm "p") with hP
  set L' := y - O with hL'
  have hL'n : L'.toNat = y.toNat - O.toNat := by
    rw [hL', BitVec.toNat_sub_of_le (by rw [BitVec.le_def]; omega)]
  set T := (Mpt.Leaves.itot s.memory s.be (P + O)).toNat with hT
  have hΦs : lcPhi X.memaddrs s = cnt X.memaddrs (P + O) L'.toNat := by
    unfold lcPhi; rw [wl_of ho, hwl, hL'n]
  refine ⟨cnt X.memaddrs (P + O) (min T L'.toNat), ?_, ?_, ?_⟩
  · rw [hΦs]; exact cnt_mono_n _ _ (Nat.min_le_right _ _)
  · -- the cost of one iteration
    refine Inv.CostP.mono (FourthConditionalCallCost.costP_decCall
      (Bk := 0 + 0) (total_callee hC hh ha hm hr (P + O) L' T) ?_ (funSpec_true _) ?_) ?_
    · intro t _ ht vs hvs _
      cases ht
      obtain ⟨x1, r1, rfl, e1, h1'⟩ := evs_cons_inv hvs
      obtain ⟨x2, r2, rfl, e2, h2'⟩ := evs_cons_inv h1'
      rw [evs_nil] at h2'; cases h2'
      obtain ⟨a1, b1, ha1, hb1, rfl⟩ := Inv.ev_add2_inv e1
      rw [ev_lw ho] at hb1; cases hb1
      have hp : s.locals.lookup (nm "p") = some (.val (.word a1)) := ha1
      have : P = a1 := by rw [hP, wl_of hp]
      subst this
      rw [ev_sub2 (ev_lw hly) (ev_lw ho)] at e2; cases e2
      exact ⟨rfl, rfl⟩
    · intro _ _ _ _ _ _ _ _ _ _ _
      exact Inv.costP_of_cost (cost_seq (cost_assign _ _ _) (cost_assign _ _ _))
    · rw [totB_lin]
      unfold lcK
      have := Nat.le_mul_of_pos_right (totB Bh Ba Bm Br 0 + 2 * (Bh + Ba + 3) + 1)
        (show 0 < cnt X.memaddrs (P + O) (min T L'.toNat) + 1 by omega)
      have e : (totB Bh Ba Bm Br 0 + 2 * (Bh + Ba + 3) + 1) * (cnt X.memaddrs (P + O) (min T L'.toNat) + 1) =
        (totB Bh Ba Bm Br 0 + 1) * (cnt X.memaddrs (P + O) (min T L'.toNat) + 1) +
          2 * (Bh + Ba + 3) * cnt X.memaddrs (P + O) (min T L'.toNat) + 2 * (Bh + Ba + 3) := by ring
      have h2 := Nat.le_mul_of_pos_right (totB Bh Ba Bm Br 0 + 1)
        (show 0 < cnt X.memaddrs (P + O) (min T L'.toNat) + 1 by omega)
      omega
  · -- the effect of a completed iteration
    refine hoare_decCallS (total_ret hC) ?_
    intro t _ ht vs hvs callee v st hR _ _
    cases ht
    obtain ⟨x1, r1, rfl, e1, h1'⟩ := evs_cons_inv hvs
    obtain ⟨x2, r2, rfl, e2, h2'⟩ := evs_cons_inv h1'
    rw [evs_nil] at h2'; cases h2'
    obtain ⟨a1, b1, ha1, hb1, rfl⟩ := Inv.ev_add2_inv e1
    rw [ev_lw ho] at hb1; cases hb1
    have hp : s.locals.lookup (nm "p") = some (.val (.word a1)) := ha1
    have hPa : P = a1 := by rw [hP, wl_of hp]
    subst hPa
    rw [ev_sub2 (ev_lw hly) (ev_lw ho)] at e2; cases e2
    obtain ⟨T', rfl, hT', hT1, hTL, hhit⟩ := hR _ rfl (P + O) L' rfl
    have hTT : T'.toNat = T := by rw [hT, hT']; rfl
    have hmin : min T L'.toNat = T := Nat.min_eq_left (by omega)
    let s1 := setVarHOLFinite (nm "total") (.val (.word T')) { st with locals := s.locals }
    have k1 : ∀ x, x ≠ nm "total" → s1.locals.lookup x = s.locals.lookup x := fun x hx =>
      (lk_set_ne _ _ (Ne.symm hx)).trans rfl
    refine hoare_seq (R := fun r u => r = none ∧ u = setVarHOLFinite (nm "off") (.val (.word (O + T'))) s1) ?_
      (fun _ _ _ hr _ h => absurd h.1 hr) ?_
    · refine hoare_assign fun u _ hu v' hv' _ => ⟨rfl, ?_⟩
      subst hu
      have ho1 : s1.locals.lookup (nm "off") = some (.val (.word O)) := (k1 _ (by decide)).trans ho
      have ht1 : s1.locals.lookup (nm "total") = some (.val (.word T')) := lk_set_self _ _ _
      rw [ev_add2 (ev_lw ho1) (ev_lw ht1)] at hv'; cases hv'; rfl
    · refine hoare_assign fun u _ ⟨_, hu⟩ v' hv' _ => ?_
      subst hu
      intro _
      set u := setVarHOLFinite (nm "off") (.val (.word (O + T'))) s1 with hu
      have hcu : u.locals.lookup (nm "count") = some (.val (.word C)) := by
        rw [hu, lk_set_ne _ _ (by decide)]; exact (k1 _ (by decide)).trans hc
      rw [ev_add2 (ev_lw hcu) (ev_cw _ 1)] at hv'; cases hv'
      set w := setVarHOLFinite (nm "count") (.val (.word (C + BitVec.ofNat 64 1))) u with hw'
      have hOT : (O + T').toNat = O.toNat + T := by
        rw [BitVec.toNat_add, hTT, Nat.mod_eq_of_lt (by have := y.isLt; omega)]
      have lw : ∀ x, x ≠ nm "count" → x ≠ nm "off" → x ≠ nm "total" →
          (w.locals.resVarEq (nm "total", s.locals.lookup (nm "total"))).lookup x = s.locals.lookup x := by
        intro x h1 h2 h3
        rw [lookup_resVarEq_ne _ _ (Ne.symm h3), hw', lk_set_ne _ _ (Ne.symm h1), hu, lk_set_ne _ _ (Ne.symm h2)]
        exact k1 x h3
      have woff : (w.locals.resVarEq (nm "total", s.locals.lookup (nm "total"))).lookup (nm "off") =
          some (.val (.word (O + T'))) := by
        rw [lookup_resVarEq_ne _ _ (by decide), hw', lk_set_ne _ _ (by decide), hu]; exact lk_set_self _ _ _
      have wcnt : (w.locals.resVarEq (nm "total", s.locals.lookup (nm "total"))).lookup (nm "count") =
          some (.val (.word (C + BitVec.ofNat 64 1))) := by
        rw [lookup_resVarEq_ne _ _ (by decide), hw']; exact lk_set_self _ _ _
      have wlen := lw (nm "len") (by decide) (by decide) (by decide)
      have wp := lw (nm "p") (by decide) (by decide) (by decide)
      refine ⟨⟨⟨O + T', woff, ?_⟩, _, wcnt⟩, ?_, ?_⟩
      · unfold wl; rw [wlen, hly]; simp only; omega
      · rw [hmin]
        have e : T = 1 + (T - 1) := by omega
        rw [e, cnt_add, cnt_one _ _ hhit]; omega
      · have hΦt : lcPhi X.memaddrs { w with locals := w.locals.resVarEq (nm "total", s.locals.lookup (nm "total")) } =
            cnt X.memaddrs (P + (O + T')) (y.toNat - (O + T').toNat) := by
          unfold lcPhi
          rw [wl_of (wp.trans hp), wl_of woff, wl_of (wlen.trans hly)]
        rw [hΦt, hΦs, hmin]
        have e : L'.toNat = T + (L'.toNat - T) := by omega
        conv => rhs; rw [e, cnt_add]
        have e2 : P + (O + T') = P + O + BitVec.ofNat 64 T := by
          rw [← hTT, BitVec.ofNat_toNat, BitVec.setWidth_eq, BitVec.add_assoc]
        rw [e2, hOT, show y.toNat - (O.toNat + T) = L'.toNat - T by omega]
        omega

/-- **`rlp_list_count`** with the domain in a cyclic interval of length `Ld`: amortized over the hits of the list. -/
theorem lc_callee (hC : X.code.lookup = guestCode) {lo : BitVec 64} {Ld : Nat} (hD : DomIn X.memaddrs lo Ld)
    (hLd : Ld + 8 ≤ 2 ^ 64)
    {Bh Ba Bm Br : Nat} (hh : CalleeCost σ X (nm "rlp_item_header") Bh)
    (ha : CalleeCost σ X (nm "scratch_alloc") Ba) (hm : CalleeCost σ X (nm "scratch_mark") Bm)
    (hr : CalleeCost σ X (nm "scratch_release") Br) :
    CalleeCost σ X (nm "rlp_list_count") ((2 * lcK Bh Ba Bm Br + 1) * (Ld + 8) + lcK Bh Ba Bm Br + 1 + 0) := by
  refine Inv.calleeCost_of_costP_true fun vs body callee rs hl => ?_
  rw [hC] at hl
  obtain ⟨rfl, -, -⟩ := lookupCode_two code_rlp_list_count (by decide) hl
  unfold countBody
  refine Inv.costP_dec fun s _ _ v hv _ => ?_
  rw [ev_cw] at hv; cases hv
  refine Inv.costP_dec fun s' _ hs' v hv _ => ?_
  rw [ev_cw] at hv; cases hv
  subst hs'
  refine Inv.CostP.pre (P := LcI) (Inv.costP_seq (R := fun _ => True)
    (costP_while_pot (lcPhi X.memaddrs) (lcK Bh Ba Bm Br) (Ld + 8) (fun s h => h) (fun s => rfl)
      (fun s _ _ => cnt_le hD hLd _ (by omega)) (lc_step hC hh ha hm hr))
    (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))) ?_
  rintro t _ rfl
  refine ⟨⟨BitVec.ofNat 64 0, lk_set_self _ _ _, by simp⟩, BitVec.ofNat 64 0, ?_⟩
  rw [lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _

end InitECandidate.Solver.Spec
