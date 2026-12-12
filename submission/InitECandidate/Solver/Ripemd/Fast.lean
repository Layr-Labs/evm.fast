import InitECandidate.Solver.Ripemd.Block
import InitECandidate.Solver.Tight.KeccakFast
import InitECandidate.Solver.Copy.Zero
import InitECandidate.Solver.Improvements.FastCryptoPre

/-!
# Fast `ripemd160` and `pre_ripemd160` via stride-64 memory-domain hit bound

`ripemd160_block(hp, blk)` executes `var i = 0; while i < 16 { st (rmd_x + i*8) (ld8 (blk + i*4) | ...); i = i + 1 }`.
On iteration `i = 0`, `0 < 16` holds, so every completed call evaluates `ld8 (blk + 0 * 4)`,
establishing `Hit guestCtx.memaddrs blk`.

In `ripemd160(p, n, out)`, the block loop `while n >=+ i + 64 { ripemd160_block(rmd_h, p + i); i = i + 64 }`
therefore hits `p + i` on every completed iteration and advances `p + i` by `64`, bounding the loop to
`(2^35 + 8 + 63) / 64 + 1 = 536,870,914` iterations instead of `2^58 + 1`. Combined with `rb_callee` (`422`),
`pre_ripemd160` drops from `7.858 × 10^21` to `~3.69 × 10^19` (`213×` drop).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Ripemd.Fast
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Spec.Mpt.Leaves
open InitECandidate.Solver.Ripemd
open AcceptedCostOverrideRules

variable {σ : Type}

private theorem ev_op_first {s : PanSemStateFiniteExact 64 σ} {o : Flapjack.BinOp}
    {e : ExpHOL 64} {es : List (ExpHOL 64)} {v : ValueHOL 64}
    (h : ev s (.op o (e :: es)) = some v) : ∃ v1, ev s e = some v1 := by
  simp only [ev, evalHOLExact] at h
  split at h
  · rename_i vs hvs
    obtain ⟨v1, _, _, hv1, _⟩ := evs_cons_inv hvs
    exact ⟨v1, hv1⟩
  · simp at h

private theorem rbW1_hit {t : PanSemStateFiniteExact 64 σ} {B : BitVec 64}
    (hi : t.locals.lookup (nm "i") = some (.val (.word 0)))
    (hb : t.locals.lookup (nm "blk") = some (.val (.word B)))
    (htr : Tracked (evaluateHOLFiniteState t rbW1).1) : Hit t.memaddrs B := by
  have heq : rbW1 = .seq (.store (ExpHOL.op .add [ExpHOL.var .global (nm "rmd_x"),
      ExpHOL.panop .mul [ExpHOL.var .local (nm "i"), cw 8]])
      (ExpHOL.op .or [ExpHOL.loadByte (ExpHOL.op .add [ExpHOL.var .local (nm "blk"),
          ExpHOL.panop .mul [ExpHOL.var .local (nm "i"), cw 4]]),
        ExpHOL.shift .lsl (ExpHOL.loadByte (ExpHOL.op .add [ExpHOL.var .local (nm "blk"),
          ExpHOL.panop .mul [ExpHOL.var .local (nm "i"), cw 4], cw 1])) (cw 8),
        ExpHOL.shift .lsl (ExpHOL.loadByte (ExpHOL.op .add [ExpHOL.var .local (nm "blk"),
          ExpHOL.panop .mul [ExpHOL.var .local (nm "i"), cw 4], cw 2])) (cw 16),
        ExpHOL.shift .lsl (ExpHOL.loadByte (ExpHOL.op .add [ExpHOL.var .local (nm "blk"),
          ExpHOL.panop .mul [ExpHOL.var .local (nm "i"), cw 4], cw 3])) (cw 24)]))
      (.assign .local (nm "i") (ExpHOL.op .add [ExpHOL.var .local (nm "i"), cw 1])) := rfl
  rw [heq] at htr
  set valE := ExpHOL.op .or [ExpHOL.loadByte (ExpHOL.op .add [ExpHOL.var .local (nm "blk"),
      ExpHOL.panop .mul [ExpHOL.var .local (nm "i"), cw 4]]),
    ExpHOL.shift .lsl (ExpHOL.loadByte (ExpHOL.op .add [ExpHOL.var .local (nm "blk"),
      ExpHOL.panop .mul [ExpHOL.var .local (nm "i"), cw 4], cw 1])) (cw 8),
    ExpHOL.shift .lsl (ExpHOL.loadByte (ExpHOL.op .add [ExpHOL.var .local (nm "blk"),
      ExpHOL.panop .mul [ExpHOL.var .local (nm "i"), cw 4], cw 2])) (cw 16),
    ExpHOL.shift .lsl (ExpHOL.loadByte (ExpHOL.op .add [ExpHOL.var .local (nm "blk"),
      ExpHOL.panop .mul [ExpHOL.var .local (nm "i"), cw 4], cw 3])) (cw 24)]
  rcases hev : ev t valE with _ | v
  · exfalso
    have herr : (evaluateHOLFiniteState t (.store (ExpHOL.op .add [ExpHOL.var .global (nm "rmd_x"),
        ExpHOL.panop .mul [ExpHOL.var .local (nm "i"), cw 8]]) valE)).1 = some .error := by
      rw [evaluateHOLFiniteState_eq_evaluate_def]
      dsimp only
      split
      · split
        · rename_i v2 hv2
          have : (some v2 : Option (ValueHOL 64)) = none := hv2.symm.trans hev
          cases this
        · rfl
      · rfl
    rw [evaluateHOLFiniteState_eq_evaluate_def] at htr
    dsimp only at htr
    rw [herr] at htr
    dsimp only at htr
    rw [herr] at htr
    exact htr
  · obtain ⟨v1, hv1⟩ := ev_op_first hev
    obtain ⟨w, hw, hhit⟩ := ev_loadByte_hit hv1
    have hmul : ev t (.panop .mul [ExpHOL.var .local (nm "i"), cw 4]) = some (.val (.word 0)) := by
      simp [ev, evalHOLExact, evalListHOLExact, hi, cw, valueIsWord, valueWord, panOpHOL]
    have hadd : ev t (.op .add [ExpHOL.var .local (nm "blk"),
        .panop .mul [ExpHOL.var .local (nm "i"), cw 4]]) = some (.val (.word (B + 0))) :=
      ev_add2 hb hmul
    rw [hadd] at hw
    cases hw
    simpa using hhit

private theorem rbLoop1_hit {B : BitVec 64} :
    Hoare σ guestCtx
      (fun t => t.locals.lookup (nm "i") = some (.val (.word 0)) ∧
        t.locals.lookup (nm "blk") = some (.val (.word B)))
      (.while (.cmp .less (.var .local (nm "i")) (cw 16)) rbW1)
      (fun _ _ => Hit guestCtx.memaddrs B) := by
  intro t ht ⟨hi, hb⟩ htr
  have hcond : ev t (.cmp .less (.var .local (nm "i")) (cw 16)) = some (.val (.word 1)) := by
    have h1 : ev t (.var .local (nm "i")) = some (.val (.word 0)) := hi
    have h2 : ev t (cw 16) = some (.val (.word (BitVec.ofNat 64 16))) := ev_cw t 16
    simp only [ev, evalHOLExact] at h1 h2 ⊢
    rw [h1, h2]
    rfl
  rw [evaluateHOLFiniteState_eq_evaluate_def t (.while _ _)] at htr
  dsimp only at htr
  split at htr
  · rename_i w hw
    have hw1 : w = 1 := by
      have h' : (some (ValueHOL.val (HolWordLab.word w)) : Option (ValueHOL 64)) =
          some (ValueHOL.val (HolWordLab.word 1)) := hw.symm.trans hcond
      simpa using h'
    subst hw1
    rw [if_pos (by decide : (1 : BitVec 64) ≠ 0)] at htr
    split at htr
    · exact False.elim htr
    · have htr' : Tracked (evaluateHOLFiniteState (decClockHOLFinite t) rbW1).1 := by
        rcases h1 : (evaluateHOLFiniteState (decClockHOLFinite t) rbW1).1 with _ | res
        · simp
        · cases res <;> simp_all
      have hhit := rbW1_hit (t := decClockHOLFinite t) hi hb htr'
      rw [← ht.2.1]
      exact hhit
  · exact False.elim htr

theorem rb_hit_spec :
    FunSpec σ guestCtx (nm "ripemd160_block")
      (fun vs _ r _ => Tracked (some r) → ∀ blk : BitVec 64,
        vs[1]? = some (.val (.word blk)) → Hit guestCtx.memaddrs blk) := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, rfl, -, -, -, hB⟩ := lookupCode_two code_rb (by decide) hl
  intro s hs hloc r hr htr' blk hvs
  simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hvs
  subst hvs
  have htr : Tracked (evaluateHOLFiniteState s rbBody).1 := by rw [hr]; exact htr'
  have hb0 : s.locals.lookup (nm "blk") = some (.val (.word blk)) := by rw [hloc]; exact hB
  have hbody : Hoare σ guestCtx (fun t => t.locals.lookup (nm "blk") = some (.val (.word blk)))
      rbBody (fun _ _ => Hit guestCtx.memaddrs blk) := by
    rw [e_rb]
    refine hoare_dec fun t _ hbt v hv _ => ?_
    rw [ev_cw] at hv; cases hv
    refine hoare_seq (R := fun _ _ => Hit guestCtx.memaddrs blk) ?_
      (fun _ _ _ _ _ h => h) (fun _ _ h _ => h)
    refine hoare_pre rbLoop1_hit ?_
    rintro u _ rfl
    exact ⟨lk_set_self _ _ _, by rw [lk_set_ne _ _ (by decide)]; exact hbt⟩
  exact hbody s hs hb0 htr

/-! ## Stride-64 memory-domain loop bound for `ripemd160` -/

theorem cost_while_addr64 {X : Ctx 64} {c : ExpHOL 64} {body : ProgHOL 64} {B : Nat}
    (addr : PanSemStateFiniteExact 64 σ → Option (BitVec 64)) (lo : BitVec 64)
    (L K : Nat) (hLK : L + K ≤ 2 ^ 64) (hb : Cost σ X body B)
    (hdecA : ∀ s, addr (decClockHOLFinite s) = addr s)
    (hacc : ∀ t, InCtx t X → Completes t body →
      ∃ w, addr t = some w ∧ (w - lo).toNat < L ∧
        ∃ d : BitVec 64, 64 ≤ d.toNat ∧ d.toNat ≤ K ∧
          addr (evaluateHOLFiniteState t body).2 = some (w + d)) :
    Cost σ X (.while c body) (((L + 63) / 64 + 1) * (B + 1)) := by
  refine cost_while (fun s => match addr s with | some w => (L - (w - lo).toNat + 63) / 64 | none => 0)
    ((L + 63) / 64) hb (fun s _ _ => by split <;> omega) ?_
  intro s hs _ _ hexit
  obtain ⟨w, hw, hwL, d, hd1, hdK, hw'⟩ := hacc (decClockHOLFinite s) hs hexit
  rw [hdecA] at hw
  rw [hw, hw']
  have hsum : (w + d - lo).toNat = (w - lo).toNat + d.toNat := by
    have e : w + d - lo = (w - lo) + d := by bv_omega
    rw [e, BitVec.toNat_add, Nat.mod_eq_of_lt (by omega)]
  simp only [hsum]
  omega

private def rAddr (t : PanSemStateFiniteExact 64 σ) : Option (BitVec 64) :=
  match wordLocal t (nm "p"), wordLocal t (nm "i") with
  | some P, some I => some (P + I)
  | _, _ => none

private theorem rLB_hit (P I : BitVec 64) :
    Hoare σ guestCtx
      (fun t => t.locals.lookup (nm "p") = some (.val (.word P)) ∧
        t.locals.lookup (nm "i") = some (.val (.word I)))
      LB (fun _ _ => Hit guestCtx.memaddrs (P + I)) := by
  change Hoare σ guestCtx _
    (.seq (.call (some (none, none)) (nm "ripemd160_block")
        [.var .global (nm "rmd_h"), .op .add [.var .local (nm "p"), .var .local (nm "i")]])
      (.assign .local (nm "i") (.op .add [.var .local (nm "i"), cw 64]))) _
  refine Spec.hoare_seq (R := fun _ _ => Hit guestCtx.memaddrs (P + I)) ?_
    (fun _ _ _ _ _ h => h) (fun _ _ h _ => h)
  refine hoare_callD rb_hit_spec ?_
  rintro t _ ⟨hP, hI⟩ vs hvs _ _ _ hR _
  obtain ⟨_, r1, rfl, -, h1⟩ := evs_cons_inv hvs
  obtain ⟨v2, _, rfl, h2, -⟩ := evs_cons_inv h1
  have hadd : ev t (.op .add [.var .local (nm "p"), .var .local (nm "i")]) =
      some (.val (.word (P + I))) := ev_add2 hP hI
  rw [hadd] at h2; cases h2
  exact hR trivial (P + I) rfl

private theorem rLB_cost : Cost σ guestCtx LB (1 + rbP + 0) :=
  cost_seq (cost_call (Bh := 0) rb_callee (by intro _ _ _ _ h; cases h)) (cost_assign _ _ _)

private theorem rLB_steps : Steps σ (nm "i") (· + BitVec.ofNat 64 64) LB := by
  change Steps σ (nm "i") (· + BitVec.ofNat 64 64)
    (.seq (.call (some (none, none)) (nm "ripemd160_block")
        [.var .global (nm "rmd_h"), .op .add [.var .local (nm "p"), .var .local (nm "i")]])
      (.assign .local (nm "i") (.op .add [.var .local (nm "i"), cw 64])))
  refine steps_seq_right
    (keepsB_sound (σ := σ) (nm "i") _ (by decide_cbv))
    (noContB_sound (σ := σ) _ (by decide_cbv)) ?_
  intro s v hv _
  rw [evaluateHOLFiniteState_eq_evaluate_def]
  simp [cw, evalHOLExact, evalListHOLExact, hv, wordOpHOL, wordOp, valueIsWord, valueWord,
    isValidValueHOLFinite, lookupKvarHOLFinite, setKvarHOLFinite, shapeOfHOLExact, shapeEqHOL,
    setVarHOLFinite, FUPDATE]

private theorem rLB_keeps_p : keepsB (nm "p") LB = true := by decide_cbv

private theorem rLoop_cost :
    Cost σ guestCtx
      (.while (.cmp .notLower (.var .local (nm "n")) (.op .add [.var .local (nm "i"), .const (BitVec.ofNat 64 64)])) LB)
      (((2 ^ 35 + 8 + 63) / 64 + 1) * (1 + rbP + 0 + 1)) := by
  obtain ⟨L, hL, ⟨lo, hdom⟩, -, hL35⟩ := guestCtx_bounded
  have hLs : L + alignSlack 64 ≤ 2 ^ 64 := by unfold addrStepMax at hL; omega
  have hsl : alignSlack 64 = 8 := by decide
  refine Cost.mono (cost_while_addr64 rAddr lo (L + alignSlack 64) 64
    (by unfold addrStepMax at hL; omega) rLB_cost (fun _ => rfl) ?_) ?_
  · intro t ht hc
    have hPI : ∃ P I, t.locals.lookup (nm "p") = some (.val (.word P)) ∧
        t.locals.lookup (nm "i") = some (.val (.word I)) := by
      have hLB : LB = .seq (.call (some (none, none)) (nm "ripemd160_block")
          [.var .global (nm "rmd_h"), .op .add [.var .local (nm "p"), .var .local (nm "i")]])
        (.assign .local (nm "i") (.op .add [.var .local (nm "i"), cw 64])) := rfl
      unfold Completes at hc
      rw [hLB] at hc
      revert hc
      rw [evaluateHOLFiniteState_eq_evaluate_def t (.seq _ _)]
      dsimp only
      cases h1 : evaluateHOLFiniteState t (.call (some (none, none)) (nm "ripemd160_block")
          [.var .global (nm "rmd_h"), .op .add [.var .local (nm "p"), .var .local (nm "i")]]) with
      | mk r1 t1 =>
        cases r1 with
        | some res =>
          intro h
          rcases h with h | h
          · cases h
          · simp only [Option.some.injEq] at h
            exact absurd (by rw [h1, h]) (noContB_sound (σ := σ) _ (by decide_cbv) t)
        | none =>
          intro _
          rw [evaluateHOLFiniteState_eq_evaluate_def t (.call _ _ _)] at h1
          dsimp only at h1
          split at h1
          · cases h1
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
    have htr : Tracked (evaluateHOLFiniteState t LB).1 := by
      rcases hc with h | h <;> rw [h] <;> trivial
    have hm := rLB_hit (σ := σ) P I t ht ⟨hP, hI⟩ htr
    have hw : rAddr t = some (P + I) := by unfold rAddr wordLocal; rw [hP, hI]
    refine ⟨P + I, hw, hit_offset hdom hLs hm, BitVec.ofNat 64 64, by decide, by decide, ?_⟩
    have hI' := rLB_steps t I hI hc
    have hP' := keepsB_sound (σ := σ) (nm "p") _ rLB_keeps_p t
      (by rcases hc with h | h <;> simp [LoopExit, h])
    unfold rAddr wordLocal
    rw [hP', hP, hI', BitVec.add_assoc]
  · rw [hsl]
    exact Nat.mul_le_mul_right _ (by omega)

/-- Price `REST` using `Walk.hFind23` (`memzero`/`memcpy` = `9.66B`), `rb_callee` (`422`),
and `FastCryptoPre.cost_assign_while_inc_lessC (c := 5)` for the 5-word output loop. -/
private def restState : TblState :=
  overrideCost (overrideCost (overrideCost InitECandidate.Solver.Tight.state
    (nm "ripemd160_block") rbP)
    (nm "memcpy") 9663676429)
    (nm "memzero") 9663676429

private theorem restState_sound : StateSound σ guestCtx restState :=
  overrideCost_sound (overrideCost_sound (overrideCost_sound
    InitECandidate.Solver.Tight.state_sound rb_callee)
    (Walk.hFind23_cost (by decide_cbv)))
    (Walk.hFind23_cost (by decide_cbv))

private def rmdS1 : ProgHOL 64 := fst (decB REST)
private def rmdS2 : ProgHOL 64 := fst (snd (decB REST))
private def rmdS3 : ProgHOL 64 := fst (snd (snd (decB REST)))
private def rmdD2 : ProgHOL 64 := snd (snd (snd (decB REST)))
private def rmdS4 : ProgHOL 64 := fst (decB rmdD2)
private def rmdS5 : ProgHOL 64 := fst (snd (decB rmdD2))
private def rmdS6 : ProgHOL 64 := fst (snd (snd (decB rmdD2)))
private def rmdS7 : ProgHOL 64 := fst (snd (snd (snd (decB rmdD2))))
private def rmdTail : ProgHOL 64 := snd (snd (snd (snd (decB rmdD2))))
private def rmdOutW : ProgHOL 64 := wb (fst (snd rmdTail))

private theorem e_REST : REST = .dec (nm "rem") .one (.op .sub [.var .local (nm "n"), .var .local (nm "i")])
    (.seq rmdS1 (.seq rmdS2 (.seq rmdS3 (.dec (nm "total") .one (cw 64)
      (.seq rmdS4 (.seq rmdS5 (.seq rmdS6 (.seq rmdS7
        (.seq (.assign .local (nm "i") (cw 0))
          (.seq (.while (.cmp .less (.var .local (nm "i")) (cw 5)) rmdOutW)
            (.return (cw 0)))))))))))) := rfl

private theorem rmdTail_cost :
    Cost σ guestCtx (.seq (.assign .local (nm "i") (cw 0))
      (.seq (.while (.cmp .less (.var .local (nm "i")) (cw 5)) rmdOutW) (.return (cw 0)))) 12 := by
  have h1 : Cost σ guestCtx rmdOutW 1 :=
    CompactCostReplay.program_cost restState_sound (by decide_cbv)
  have hret : Cost σ guestCtx (.return (cw 0)) 0 := cost_return _
  have hmain := InitECandidate.Solver.Improvements.FastCryptoPre.cost_assign_while_inc_lessC
    (σ := σ) (i := nm "i") (c := 5) (by decide) h1
    (noContB_sound _ (by decide_cbv)) (stepsB_sound _ true _ (by decide_cbv)) hret
  exact Cost.mono hmain (by decide)

abbrev restFastP : Nat :=
  9663676430 + (9663676430 + (0 + (0 + (3 + (423 + (423 + 12))))))

private theorem rest_body_cost : Cost σ guestCtx REST restFastP := by
  rw [e_REST]
  exact cost_dec (cost_seq (CompactCostReplay.program_cost restState_sound (p := rmdS1) (by decide_cbv))
    (cost_seq (CompactCostReplay.program_cost restState_sound (p := rmdS2) (by decide_cbv))
      (cost_seq (CompactCostReplay.program_cost restState_sound (p := rmdS3) (by decide_cbv))
        (cost_dec (cost_seq (CompactCostReplay.program_cost restState_sound (p := rmdS4) (by decide_cbv))
          (cost_seq (CompactCostReplay.program_cost restState_sound (p := rmdS5) (by decide_cbv))
            (cost_seq (CompactCostReplay.program_cost restState_sound (p := rmdS6) (by decide_cbv))
              (cost_seq (CompactCostReplay.program_cost restState_sound (p := rmdS7) (by decide_cbv))
                rmdTail_cost))))))))

abbrev rFastP : Nat :=
  0 + (0 + (0 + (0 + (0 + (((2 ^ 35 + 8 + 63) / 64 + 1) * (1 + rbP + 0 + 1) + restFastP)))))

theorem ripemd160_cost_fast : CalleeCost σ guestCtx (nm "ripemd160") rFastP := by
  intro vs actual callee rs lookup
  obtain ⟨ps, h⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_r] at h
  have : actual = rBody := (congrArg (fun entry => entry.2.1) (Option.some.inj h)).symm
  rw [this, eBody]
  exact cost_seq (leaf (by decide_cbv)) (cost_seq (leaf (by decide_cbv)) (cost_seq (leaf (by decide_cbv))
    (cost_seq (leaf (by decide_cbv)) (cost_seq (leaf (by decide_cbv))
      (cost_dec (cost_seq rLoop_cost rest_body_cost))))))

private def preRmdState : TblState :=
  overrideCost InitECandidate.Solver.Tight.state (nm "ripemd160") rFastP

private theorem preRmdState_sound : StateSound σ guestCtx preRmdState :=
  overrideCost_sound InitECandidate.Solver.Tight.state_sound ripemd160_cost_fast

abbrev preRmdFastP : Nat := rFastP + 137438953517

theorem pre_ripemd160_cost_fast : CalleeCost σ guestCtx (nm "pre_ripemd160") preRmdFastP :=
  (CompactCostReplay.callee_cost (B := rFastP + 137438953517)
    (p := declPair Guest.Software.guestFn_pre_ripemd160) preRmdState_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 826) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv))

#print axioms ripemd160_cost_fast
#print axioms pre_ripemd160_cost_fast
#eval ("preRmdFastP", preRmdFastP)

end InitECandidate.Solver.Ripemd.Fast
