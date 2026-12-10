import InitECandidate.Solver.AuthorizationWork.KeccakBlock
import InitECandidate.Solver.Spec.Mpt.Leaves.FinCode
import InitECandidate.Solver.Copy.Zero
import InitECandidate.Solver.Walk.HFind23
import InitECandidate.Solver.Pair.RuleD
import InitECandidate.Solver.MemSafe.Struct.Eval

/-!
# Fast `keccak256` bound (`Tight/KeccakFast.lean`)

`keccak_absorb_block(stp, blk)` always loads from `blk + 0` on iteration `i = 0 < 136`
(a word load if `blk & 7 == 0`, or a byte load otherwise), so every completed call hits
`Hit guestCtx.memaddrs blk`.

In `keccak256(p, n, out)`, the absorption loop `while (n >=+ i + 136)` calls
`keccak_absorb_block(stp, p + i)` and advances `i` by `136`. By the stride-136 memory-domain
loop rule (`cost_while_addr136` + `guestCtx_bounded`), the loop executes at most
`(2^35 + 8 + 135) / 136 + 1 = 252,645,137` iterations, each costing `1 + 161 = 162`
(`KeccakBlock.calleeCost`). Together with `Copy.memzero_small` (`200`, `136`),
`Copy.memcpy_small` (`32`), and `Walk.hFind23` `memcpy` (`9.66 × 10^9`), this yields an
unconditional `CalleeCost σ guestCtx (nm "keccak256") bKeccakFast` of `50,844,883,090`
(**62 billion×** below `3.154 × 10^21`).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Tight.KeccakFast
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Spec.Mpt.Leaves

variable {σ : Type}

/-! ## Expression hit helpers -/

theorem ev_load1_hit {s : PanSemStateFiniteExact 64 σ} {a : ExpHOL 64} {v : ValueHOL 64}
    (h : ev s (.load .one a) = some v) :
    ∃ w, ev s a = some (.val (.word w)) ∧ Hit s.memaddrs w := by
  obtain ⟨w, hw, hd, -⟩ := InitECandidate.Solver.MemSafe.Struct.ev_load1_inv h
  exact ⟨w, hw, Or.inl hd⟩

private theorem evs_head_some {s : PanSemStateFiniteExact 64 σ} {e : ExpHOL 64} {es : List (ExpHOL 64)}
    {vs : List (ValueHOL 64)} (h : evs s (e :: es) = some vs) : ∃ v, ev s e = some v := by
  obtain ⟨v, _, _, hv, _⟩ := evs_cons_inv h
  exact ⟨v, hv⟩

private theorem ev_op_evs_some {s : PanSemStateFiniteExact 64 σ} {o : Flapjack.BinOp} {es : List (ExpHOL 64)}
    {v : ValueHOL 64} (h : ev s (.op o es) = some v) : ∃ vs, evs s es = some vs := by
  simp only [ev, evs, evalHOLExact] at h ⊢
  split at h
  · rename_i vs hvs
    exact ⟨vs, hvs⟩
  · simp at h

private theorem ev_op_head {s : PanSemStateFiniteExact 64 σ} {o : Flapjack.BinOp} {e : ExpHOL 64}
    {es : List (ExpHOL 64)} {v : ValueHOL 64} (h : ev s (.op o (e :: es)) = some v) :
    ∃ v1, ev s e = some v1 := by
  obtain ⟨vs, hvs⟩ := ev_op_evs_some h
  exact evs_head_some hvs

private theorem ev_op_second {s : PanSemStateFiniteExact 64 σ} {o : Flapjack.BinOp} {e1 e2 : ExpHOL 64}
    {es : List (ExpHOL 64)} {v : ValueHOL 64} (h : ev s (.op o (e1 :: e2 :: es)) = some v) :
    ∃ v2, ev s e2 = some v2 := by
  obtain ⟨vs, hvs⟩ := ev_op_evs_some h
  obtain ⟨_, _, _, _, hvs2⟩ := evs_cons_inv hvs
  exact evs_head_some hvs2

/-! ## `keccak_absorb_block` hits `blk` on iteration `i = 0` -/

private theorem abE1_eq : abE1 =
    [.load .one (.op .add [lv (nm "stp"), lv (nm "i")]),
     .load .one (.op .add [lv (nm "blk"), lv (nm "i")])] := by
  conv => lhs; cbv
  conv => rhs; cbv

private theorem abE2_shape : ∃ e0 rest, abE2 =
    [e0, .op .or (.loadByte (.op .add [lv (nm "blk"), lv (nm "i")]) :: rest)] := by
  refine ⟨.load .one (.op .add [lv (nm "stp"), lv (nm "i")]),
    match abE2 with | [_, .op .or (_ :: r)] => r | _ => [], ?_⟩
  conv => lhs; cbv
  conv => rhs; cbv

private theorem abE1_hit {t : PanSemStateFiniteExact 64 σ} {B : BitVec 64} {v : ValueHOL 64}
    (hi : t.locals.lookup (nm "i") = some (.val (.word 0)))
    (hb : t.locals.lookup (nm "blk") = some (.val (.word B)))
    (he : ev t (.op .xor abE1) = some v) : Hit t.memaddrs B := by
  rw [abE1_eq] at he
  obtain ⟨v2, hv2⟩ := ev_op_second he
  obtain ⟨w, hw, hhit⟩ := ev_load1_hit hv2
  have hadd : ev t (.op .add [lv (nm "blk"), lv (nm "i")]) = some (.val (.word (B + 0))) :=
    ev_add2 (show ev t (lv (nm "blk")) = _ from hb) (show ev t (lv (nm "i")) = _ from hi)
  rw [hadd] at hw
  cases hw
  simpa using hhit

private theorem abE2_hit {t : PanSemStateFiniteExact 64 σ} {B : BitVec 64} {v : ValueHOL 64}
    (hi : t.locals.lookup (nm "i") = some (.val (.word 0)))
    (hb : t.locals.lookup (nm "blk") = some (.val (.word B)))
    (he : ev t (.op .xor abE2) = some v) : Hit t.memaddrs B := by
  obtain ⟨e0, rest, hE2⟩ := abE2_shape
  rw [hE2] at he
  obtain ⟨v2, hv2⟩ := ev_op_second he
  obtain ⟨v1, hv1⟩ := ev_op_head hv2
  obtain ⟨w, hw, hhit⟩ := ev_loadByte_hit hv1
  have hadd : ev t (.op .add [lv (nm "blk"), lv (nm "i")]) = some (.val (.word (B + 0))) :=
    ev_add2 (show ev t (lv (nm "blk")) = _ from hb) (show ev t (lv (nm "i")) = _ from hi)
  rw [hadd] at hw
  cases hw
  simpa using hhit

private theorem abLoop_hit {es : List (ExpHOL 64)} {B : BitVec 64}
    (hE : ∀ (t : PanSemStateFiniteExact 64 σ) v,
      t.locals.lookup (nm "i") = some (.val (.word 0)) →
      t.locals.lookup (nm "blk") = some (.val (.word B)) →
      ev t (.op .xor es) = some v → Hit t.memaddrs B) :
    Hoare σ guestCtx
      (fun s => s.locals.lookup (nm "i") = some (.val (.word 0)) ∧
        s.locals.lookup (nm "blk") = some (.val (.word B)))
      (abLoop es) (fun _ _ => Hit guestCtx.memaddrs B) := by
  intro s hs ⟨hi, hb⟩ htr
  have hcond : ev s (.cmp .less (lv (nm "i")) (cw 136)) = some (.val (.word 1)) := by
    have h1 : ev s (lv (nm "i")) = some (.val (.word 0)) := hi
    have h2 : ev s (cw 136) = some (.val (.word (BitVec.ofNat 64 136))) := ev_cw s 136
    simp only [ev, evalHOLExact] at h1 h2 ⊢
    rw [h1, h2]
    rfl
  unfold abLoop at htr
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.while _ _)] at htr
  dsimp only at htr
  split at htr
  · rename_i w hw
    have hw1 : w = 1 := by
      have h' : (some (ValueHOL.val (HolWordLab.word w)) : Option (ValueHOL 64)) =
          some (ValueHOL.val (HolWordLab.word 1)) := hw.symm.trans hcond
      simpa using h'
    subst hw1
    have hne1 : (1 : BitVec 64) ≠ 0 := by decide
    rw [if_pos hne1] at htr
    by_cases hclk : s.clock = 0
    · simp only [hclk, ↓reduceIte] at htr
      exact False.elim htr
    · simp only [hclk, ↓reduceIte] at htr
      set s' := decClockHOLFinite s with hs'
      have hmem : s'.memaddrs = guestCtx.memaddrs := hs.2.1
      cases hev : ev s' (.op .xor es) with
      | some v =>
        rw [← hmem]
        exact hE s' v hi hb hev
      | none =>
        exfalso
        have herr : (evaluateHOLFiniteState s'
            (.store (.op .add [lv (nm "stp"), lv (nm "i")]) (.op .xor es))).1 = some .error := by
          rw [evaluateHOLFiniteState_eq_evaluate_def s' (.store _ _)]
          dsimp only
          split
          · split
            · rename_i v2 hv2
              have : (some v2 : Option (ValueHOL 64)) = none := hv2.symm.trans hev
              cases this
            · rfl
          · rfl
        rw [evaluateHOLFiniteState_eq_evaluate_def s' (.seq _ _)] at htr
        dsimp only at htr
        rw [herr] at htr
        dsimp only at htr
        rw [herr] at htr
        exact htr
  · exact False.elim htr

theorem ab_hit_spec :
    FunSpec σ guestCtx (nm "keccak_absorb_block")
      (fun vs _ r _ => Tracked (some r) → ∀ blk : BitVec 64,
        vs[1]? = some (.val (.word blk)) → Hit guestCtx.memaddrs blk) := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, rfl, -, -, -, hB⟩ := lookupCode_two code_keccak_absorb_block (by decide) hl
  intro s hs hloc r hr htr' blk hvs
  simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hvs
  subst hvs
  have htr : Tracked (evaluateHOLFiniteState s (abBody abE1 abE2)).1 := by
    rw [hr]; exact htr'
  have hb0 : s.locals.lookup (nm "blk") = some (.val (.word blk)) := by rw [hloc]; exact hB
  have hbody : Hoare σ guestCtx (fun t => t.locals.lookup (nm "blk") = some (.val (.word blk)))
      (abBody abE1 abE2) (fun _ _ => Hit guestCtx.memaddrs blk) := by
    unfold abBody
    refine hoare_dec fun t _ hbt v hv _ => ?_
    rw [ev_cw] at hv; cases hv
    refine hoare_seq (R := fun _ _ => Hit guestCtx.memaddrs blk) ?_
      (fun _ _ _ _ _ h => h) (fun _ _ h _ => h)
    refine hoare_ite ?_ ?_
    · refine hoare_pre (abLoop_hit (B := blk) (fun u v hi hb he => abE1_hit hi hb he)) ?_
      rintro u _ ⟨rfl, -⟩
      exact ⟨lk_set_self _ _ _, by rw [lk_set_ne _ _ (by decide)]; exact hbt⟩
    · refine hoare_pre (abLoop_hit (B := blk) (fun u v hi hb he => abE2_hit hi hb he)) ?_
      rintro u _ ⟨rfl, -⟩
      exact ⟨lk_set_self _ _ _, by rw [lk_set_ne _ _ (by decide)]; exact hbt⟩
  exact hbody s hs hb0 htr

/-! ## Stride-136 memory-domain loop bound for `keccak256` -/

theorem cost_while_addr136 {X : Ctx 64} {c : ExpHOL 64} {body : ProgHOL 64} {B : Nat}
    (addr : PanSemStateFiniteExact 64 σ → Option (BitVec 64)) (lo : BitVec 64)
    (L K : Nat) (hLK : L + K ≤ 2 ^ 64) (hb : Cost σ X body B)
    (hdecA : ∀ s, addr (decClockHOLFinite s) = addr s)
    (hacc : ∀ t, InCtx t X → Completes t body →
      ∃ w, addr t = some w ∧ (w - lo).toNat < L ∧
        ∃ d : BitVec 64, 136 ≤ d.toNat ∧ d.toNat ≤ K ∧
          addr (evaluateHOLFiniteState t body).2 = some (w + d)) :
    Cost σ X (.while c body) (((L + 135) / 136 + 1) * (B + 1)) := by
  refine cost_while (fun s => match addr s with | some w => (L - (w - lo).toNat + 135) / 136 | none => 0)
    ((L + 135) / 136) hb (fun s _ _ => by split <;> omega) ?_
  intro s hs _ _ hexit
  obtain ⟨w, hw, hwL, d, hd1, hdK, hw'⟩ := hacc (decClockHOLFinite s) hs hexit
  rw [hdecA] at hw
  rw [hw, hw']
  have hsum : (w + d - lo).toNat = (w - lo).toNat + d.toNat := by
    rw [add_sub_comm', BitVec.toNat_add, Nat.mod_eq_of_lt (by omega)]
  simp only [hsum]
  omega

private def kAddr (t : PanSemStateFiniteExact 64 σ) : Option (BitVec 64) :=
  match wordLocal t (nm "p"), wordLocal t (nm "i") with
  | some P, some I => some (P + I)
  | _, _ => none

private theorem kLoopBody_hit (P I : BitVec 64) :
    Hoare σ guestCtx
      (fun t => t.locals.lookup (nm "p") = some (.val (.word P)) ∧
        t.locals.lookup (nm "i") = some (.val (.word I)))
      kLoopBody (fun _ _ => Hit guestCtx.memaddrs (P + I)) := by
  unfold kLoopBody
  refine Spec.hoare_seq (R := fun _ _ => Hit guestCtx.memaddrs (P + I)) ?_
    (fun _ _ _ _ _ h => h) (fun _ _ h _ => h)
  refine hoare_callD ab_hit_spec ?_
  rintro t _ ⟨hP, hI⟩ vs hvs _ _ _ hR _
  obtain ⟨v1, v2, rfl, -, h2⟩ := Inv.evs_two_inv hvs
  have hadd := ev_add2 (show ev t (lv (nm "p")) = _ from hP) (show ev t (lv (nm "i")) = _ from hI)
  rw [hadd] at h2; cases h2
  exact hR trivial (P + I) rfl

private theorem kLoopBody_cost : Cost σ guestCtx kLoopBody (1 + KeccakBlock.price + 0) :=
  cost_seq (cost_call (Bh := 0) KeccakBlock.calleeCost (by intro _ _ _ _ h; cases h))
    (cost_assign _ _ _)

private theorem kLoopBody_steps : Steps σ (nm "i") (· + BitVec.ofNat 64 136) kLoopBody := by
  unfold kLoopBody
  refine steps_seq_right
    (keepsB_sound (σ := σ) (nm "i") _ (by decide_cbv))
    (noContB_sound (σ := σ) _ (by decide_cbv)) ?_
  intro s v hv _
  rw [evaluateHOLFiniteState_eq_evaluate_def]
  simp [lv, cw, evalHOLExact, evalListHOLExact, hv, wordOpHOL, wordOp, valueIsWord, valueWord,
    isValidValueHOLFinite, lookupKvarHOLFinite, setKvarHOLFinite, shapeOfHOLExact, shapeEqHOL,
    setVarHOLFinite, FUPDATE]

private theorem kLoopBody_keeps_p : keepsB (nm "p") kLoopBody = true := by decide_cbv

private theorem kLoop_cost :
    Cost σ guestCtx (.while kCond kLoopBody)
      (((2 ^ 35 + 8 + 135) / 136 + 1) * (1 + KeccakBlock.price + 0 + 1)) := by
  obtain ⟨L, hL, ⟨lo, hdom⟩, -, hL35⟩ := guestCtx_bounded
  have hLs : L + alignSlack 64 ≤ 2 ^ 64 := by unfold addrStepMax at hL; omega
  have hsl : alignSlack 64 = 8 := by decide
  refine Cost.mono (cost_while_addr136 kAddr lo (L + alignSlack 64) 136
    (by unfold addrStepMax at hL; omega) kLoopBody_cost (fun _ => rfl) ?_) ?_
  · intro t ht hc
    have hPI : ∃ P I, t.locals.lookup (nm "p") = some (.val (.word P)) ∧
        t.locals.lookup (nm "i") = some (.val (.word I)) := by
      unfold kLoopBody Completes at hc
      revert hc
      rw [evaluateHOLFiniteState_eq_evaluate_def t (.seq _ _)]
      dsimp only
      cases h1 : evaluateHOLFiniteState t (callD (nm "keccak_absorb_block")
          [lv (nm "stp"), .op .add [lv (nm "p"), lv (nm "i")]]) with
      | mk r1 t1 =>
        cases r1 with
        | some res =>
          intro h
          rcases h with h | h
          · simp at h
          · simp only [Option.some.injEq] at h
            exact absurd (by rw [h1, h]) (noContB_sound (σ := σ) _ (by decide_cbv) t)
        | none =>
          intro _
          unfold callD at h1
          rw [evaluateHOLFiniteState_eq_evaluate_def t (.call _ _ _)] at h1
          dsimp only at h1
          split at h1
          · simp at h1
          · rename_i vs hvs
            obtain ⟨_, v2, _, _, h2⟩ := Inv.evs_two_inv (show evs t _ = some vs from hvs)
            cases v2 with
            | val wl =>
              cases wl with
              | word w =>
                obtain ⟨P, I, hP, hI, -⟩ := Inv.ev_add2_inv h2
                exact ⟨P, I, hP, hI⟩
            | rStruct _ =>
              exfalso
              simp only [ev, evalHOLExact] at h2
              split at h2
              · split at h2
                · obtain ⟨_, _, hc⟩ := Option.map_eq_some_iff.mp h2; cases hc
                · simp at h2
              · simp at h2
            | nStruct _ _ =>
              exfalso
              simp only [ev, evalHOLExact] at h2
              split at h2
              · split at h2
                · obtain ⟨_, _, hc⟩ := Option.map_eq_some_iff.mp h2; cases hc
                · simp at h2
              · simp at h2
    obtain ⟨P, I, hP, hI⟩ := hPI
    have htr : Tracked (evaluateHOLFiniteState t kLoopBody).1 := by
      rcases hc with h | h <;> rw [h] <;> trivial
    have hm := kLoopBody_hit (σ := σ) P I t ht ⟨hP, hI⟩ htr
    have hw : kAddr t = some (P + I) := by unfold kAddr wordLocal; rw [hP, hI]
    refine ⟨P + I, hw, hit_offset hdom hLs hm, BitVec.ofNat 64 136, by decide, by decide, ?_⟩
    have hI' := kLoopBody_steps t I hI hc
    have hP' := keepsB_sound (σ := σ) (nm "p") _ kLoopBody_keeps_p t
      (by rcases hc with h | h <;> simp [LoopExit, h])
    unfold kAddr wordLocal
    rw [hP', hP, hI']
    rw [BitVec.add_assoc]
  · rw [hsl]
    exact Nat.mul_le_mul_right _ (by omega)

/-! ## Full `keccak256` bound -/

private theorem memzero_const_cost (n : Nat) (hn : n ≤ 4096) (dst : ExpHOL 64) :
    Cost σ guestCtx (callD (nm "memzero") [dst, cw n]) (1 + Copy.smallCopy + 0) := by
  apply Inv.cost_of_costP_true
  refine Inv.costP_callD (Copy.memzero_small (σ := σ) guestCtx_code) ?_
  intro s _ _ vs hvs _
  obtain ⟨_, v2, rfl, -, h2⟩ := Inv.evs_two_inv hvs
  rw [ev_cw] at h2; cases h2
  exact ⟨BitVec.ofNat 64 n, rfl, by simp only [BitVec.toNat_ofNat]; omega⟩

private theorem memcpy32_cost (dst src : ExpHOL 64) :
    Cost σ guestCtx (callD (nm "memcpy") [dst, src, cw 32]) (1 + Copy.smallCopy + 0) := by
  apply Inv.cost_of_costP_true
  refine Inv.costP_callD (Copy.memcpy_small (σ := σ) guestCtx_code) ?_
  intro s _ _ vs hvs _
  obtain ⟨_, r1, rfl, -, h1⟩ := evs_cons_inv hvs
  obtain ⟨_, r2, rfl, -, h2⟩ := evs_cons_inv h1
  obtain ⟨v3, r3, rfl, h3, h4⟩ := evs_cons_inv h2
  rw [evs_nil] at h4; cases h4
  rw [ev_cw] at h3; cases h3
  exact ⟨BitVec.ofNat 64 32, rfl, by decide⟩

private theorem kOutIte_cost : Cost σ guestCtx kOutIte (max 0 (1 + Copy.smallCopy + 0)) := by
  unfold kOutIte
  refine cost_ite ?_ (memcpy32_cost _ _)
  exact (cost_seq (cost_store _ _) (cost_seq (cost_store _ _)
    (cost_seq (cost_store _ _) (cost_store _ _)))).mono (by omega)

private theorem memcpy_h23 : CalleeCost σ guestCtx (nm "memcpy") 9663676429 :=
  Walk.hFind23_cost (by decide_cbv)

private abbrev kTailB : Nat :=
  (1 + Copy.smallCopy + 0) + ((1 + 9663676429 + 0) + (0 + (0 +
    ((1 + KeccakBlock.price + 0) + (max 0 (1 + Copy.smallCopy + 0) + 0)))))

private theorem kTail_cost : Cost σ guestCtx kTail kTailB := by
  unfold kTail kTailB
  exact cost_seq (memzero_const_cost 136 (by decide) _)
    (cost_seq (cost_call (Bh := 0) memcpy_h23 (by intro _ _ _ _ h; cases h))
      (cost_seq (cost_storeByte _ _)
        (cost_seq (cost_storeByte _ _)
          (cost_seq (cost_call (Bh := 0) KeccakBlock.calleeCost (by intro _ _ _ _ h; cases h))
            (cost_seq kOutIte_cost (cost_return _))))))

abbrev bKeccakFast : Nat :=
  (1 + Copy.smallCopy + 0) +
    (((2 ^ 35 + 8 + 135) / 136 + 1) * (1 + KeccakBlock.price + 0 + 1) + kTailB)

theorem bKeccakFast_val : bKeccakFast = 50844883090 := by decide

theorem keccak256_cost_fast : CalleeCost σ guestCtx (nm "keccak256") bKeccakFast := by
  intro vs actual callee rs hl
  obtain ⟨_, hCode⟩ := lookupCode_some hl
  rw [guestCtx_code, code_keccak256] at hCode
  have hBody : actual = kBody := (congrArg (fun row => row.2.1) (Option.some.inj hCode)).symm
  rw [hBody]
  unfold kBody bKeccakFast
  exact cost_dec (cost_seq (memzero_const_cost 200 (by decide) _)
    (cost_dec (cost_seq kLoop_cost (cost_dec kTail_cost))))

#eval ("bKeccakFast", bKeccakFast)
#print axioms keccak256_cost_fast

end InitECandidate.Solver.Tight.KeccakFast
