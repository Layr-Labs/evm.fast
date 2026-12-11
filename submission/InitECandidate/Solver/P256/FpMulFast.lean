import InitECandidate.Solver.Spec.U256
import InitECandidate.Solver.Spec.U256AddCarry
import InitECandidate.Solver.Spec.Inv.CostI
import InitECandidate.Solver.Tight.Analyzer

/-!
# Tight clock bounds for `p256_fp_mul` and `p256_fp_sqr`

Both functions perform straight-line schoolbook multiplication and Solinas reduction ending in
`c = col >>>_s 32; var r = …; while c < 0 { … } while 0 < c { … } p256_fp_reduce(r)`.
Because `c = col >>>_s 32` is an arithmetic right shift of a 64-bit word by 32 bits,
`-2^31 ≤ c.toInt < 2^31`, and since `P256_P > 2^255` (so `2 * P256_P > 2^256`), each loop
advances `c` toward `0` at least once every two iterations. Thus each loop executes at most
`2^32 + 2` times instead of `2^64`, dropping both `p256_fp_mul` and `p256_fp_sqr` from
`9.22 × 10^19` to `2.15 × 10^10` (`4.3 × 10^9×` smaller).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.P256
open Flapjack Flapjack.PanSemStateFiniteExact Flapjack.Compiler.Encoders.Asm
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type}

private def p256PWords : List (BitVec 64) :=
  [BitVec.ofNat 64 18446744073709551615, BitVec.ofNat 64 4294967295,
   BitVec.ofNat 64 0, BitVec.ofNat 64 18446744069414584321]

private def p256PExp : ExpHOL 64 :=
  .rstruct [cw 18446744073709551615, cw 4294967295, cw 0, cw 18446744069414584321]

private abbrev p256P : Nat := wn p256PWords

private theorem p256P_gt_half : 2 ^ 255 < p256P := by decide
private theorem p256P_lt : p256P < 2 ^ 256 := by decide

private theorem ev_p256P (s : PanSemStateFiniteExact 64 σ) :
    ev s p256PExp = some (wv p256PWords) := rfl

private def fpLoop1Body : ProgHOL 64 :=
  .decCall (nm "sa") (.comb [.one, .one, .one, .one, .one]) (nm "u256_add_carry")
    [lv (nm "r"), p256PExp]
    (.seq (.assign .local (nm "r") (.rstruct [.rfield 0 (lv (nm "sa")), .rfield 1 (lv (nm "sa")),
        .rfield 2 (lv (nm "sa")), .rfield 3 (lv (nm "sa"))]))
      (.assign .local (nm "c") (.op .add [lv (nm "c"), .rfield 4 (lv (nm "sa"))])))

private def fpLoop1 : ProgHOL 64 :=
  .while (.cmp .less (lv (nm "c")) (cw 0)) fpLoop1Body

private def fpLoop2Body : ProgHOL 64 :=
  .decCall (nm "ltp") .one (nm "u256_lt") [lv (nm "r"), p256PExp]
    (.seq (.call (some (some (.local, nm "r"), none)) (nm "u256_sub") [lv (nm "r"), p256PExp])
      (.assign .local (nm "c") (.op .sub [lv (nm "c"), lv (nm "ltp")])))

private def fpLoop2 : ProgHOL 64 :=
  .while (.cmp .less (cw 0) (lv (nm "c"))) fpLoop2Body

private def fpTail : ProgHOL 64 :=
  .seq (.assign .local (nm "c") (.shift .asr (lv (nm "col")) (cw 32)))
    (.dec (nm "r") (.comb [.one, .one, .one, .one])
      (.rstruct [.op .or [lv (nm "v0"), .shift .lsl (lv (nm "v1")) (cw 32)],
                 .op .or [lv (nm "v2"), .shift .lsl (lv (nm "v3")) (cw 32)],
                 .op .or [lv (nm "v4"), .shift .lsl (lv (nm "v5")) (cw 32)],
                 .op .or [lv (nm "v6"), .shift .lsl (lv (nm "v7")) (cw 32)]])
      (.seq fpLoop1 (.seq fpLoop2 (.call none (nm "p256_fp_reduce") [lv (nm "r")]))))

/-! ## Straight-line prefix stripping -/

private def stripSL : ProgHOL 64 → ProgHOL 64
  | .dec _ _ _ k => stripSL k
  | .seq (.assign vk x e) k =>
    match k with
    | .dec y _ _ _ =>
      if x == nm "c" && y == nm "r" then .seq (.assign vk x e) k else stripSL k
    | _ => stripSL k
  | p => p

private theorem cost_of_stripSL {B : Nat} :
    ∀ p : ProgHOL 64, Cost σ guestCtx (stripSL p) B → Cost σ guestCtx p B
  | .dec n sh e k, h => cost_dec (cost_of_stripSL k h)
  | .seq (.assign vk x e) k, h => by
    unfold stripSL at h
    cases k with
    | dec y sh2 e2 k2 =>
      dsimp only at h
      split at h
      · exact h
      · simpa using cost_seq (cost_assign vk x e) (cost_of_stripSL (.dec y sh2 e2 k2) h)
    | _ =>
      dsimp only at h
      simpa using cost_seq (cost_assign vk x e) (cost_of_stripSL _ h)
  | .skip, h => h
  | .store _ _, h => h
  | .storeByte _ _, h => h
  | .store32 _ _, h => h
  | .assign _ _ _, h => h
  | .seq .skip _, h => h
  | .seq (.store _ _) _, h => h
  | .seq (.storeByte _ _) _, h => h
  | .seq (.store32 _ _) _, h => h
  | .seq (.seq _ _) _, h => h
  | .seq (.dec _ _ _ _) _, h => h
  | .seq (.ite _ _ _) _, h => h
  | .seq (.while _ _) _, h => h
  | .seq .break _, h => h
  | .seq .continue _, h => h
  | .seq (.call _ _ _) _, h => h
  | .seq (.decCall _ _ _ _ _) _, h => h
  | .seq (.extCall _ _ _ _ _) _, h => h
  | .seq (.raise _ _) _, h => h
  | .seq (.return _) _, h => h
  | .seq .tick _, h => h
  | .seq (.annot _ _) _, h => h
  | .seq (.primitive _ _ _) _, h => h
  | .seq (.shMemLoad _ _ _ _) _, h => h
  | .seq (.shMemStore _ _ _) _, h => h
  | .ite _ _ _, h => h
  | .while _ _, h => h
  | .break, h => h
  | .continue, h => h
  | .call _ _ _, h => h
  | .decCall _ _ _ _ _, h => h
  | .extCall _ _ _ _ _, h => h
  | .raise _ _, h => h
  | .return _, h => h
  | .tick, h => h
  | .annot _ _, h => h
  | .primitive _ _ _, h => h
  | .shMemLoad _ _ _ _, h => h
  | .shMemStore _ _ _, h => h

/-! ## Signed 32-bit range of `w >>>_s 32` -/

private theorem asr32_range (w : BitVec 64) :
    (w.sshiftRight 32).toNat < 2 ^ 31 ∨ 2 ^ 64 - 2 ^ 31 ≤ (w.sshiftRight 32).toNat := by
  have hi : (w.sshiftRight 32).toInt = w.toInt >>> 32 := BitVec.toInt_sshiftRight
  have h1 : -(2 ^ 63 : Int) ≤ w.toInt := by
    have := BitVec.le_toInt (x := w); omega
  have h2 : w.toInt < (2 ^ 63 : Int) := by
    have := BitVec.toInt_lt (x := w); omega
  have h3 : -(2 ^ 31 : Int) ≤ (w.sshiftRight 32).toInt ∧ (w.sshiftRight 32).toInt < (2 ^ 31 : Int) := by
    rw [hi, Int.shiftRight_eq_div_pow]
    omega
  have h4 := BitVec.toInt_eq_toNat_cond (w.sshiftRight 32)
  have hlt := (w.sshiftRight 32).isLt
  split at h4 <;> omega

private theorem slt_zero_iff (c : BitVec 64) :
    wordCmpHOL .less c (BitVec.ofNat 64 0) = true ↔ 2 ^ 63 ≤ c.toNat := by
  simp only [wordCmpHOL, holAsmSignedLess]
  have hlt := c.isLt
  have h0 : (BitVec.ofNat 64 0).toNat = 0 := rfl
  simp only [h0]
  split_ifs <;> simp <;> omega

private theorem zero_slt_iff (c : BitVec 64) :
    wordCmpHOL .less (BitVec.ofNat 64 0) c = true ↔ 0 < c.toNat ∧ c.toNat < 2 ^ 63 := by
  simp only [wordCmpHOL, holAsmSignedLess]
  have hlt := c.isLt
  have h0 : (BitVec.ofNat 64 0).toNat = 0 := rfl
  simp only [h0]
  split_ifs <;> simp <;> omega

/-! ## Loop 1: `while c < 0` -/

private def C1 (s : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ (c : BitVec 64) (rs : List (BitVec 64)), rs.length = 4 ∧
    s.locals.lookup (nm "c") = some (.val (.word c)) ∧
    s.locals.lookup (nm "r") = some (wv rs) ∧
    (c.toNat < 2 ^ 31 ∨ 2 ^ 64 - 2 ^ 31 ≤ c.toNat)

private def valToWn4 : ValueHOL 64 → Nat
  | .rStruct [.val (.word a0), .val (.word a1), .val (.word a2), .val (.word a3)] =>
      wn [a0, a1, a2, a3]
  | _ => 0

private theorem valToWn4_wv {rs : List (BitVec 64)} (h : rs.length = 4) :
    valToWn4 (wv rs) = wn rs := by
  obtain ⟨a0, a1, a2, a3, rfl⟩ := list4 h
  rfl

private def m1 (s : PanSemStateFiniteExact 64 σ) : Nat :=
  match s.locals.lookup (nm "c"), s.locals.lookup (nm "r") with
  | some (.val (.word c)), some rv =>
      if 2 ^ 63 ≤ c.toNat then
        2 * (2 ^ 64 - c.toNat) + (if valToWn4 rv + p256P < 2 ^ 256 then 1 else 0)
      else 0
  | _, _ => 0

private theorem loop1Body_step (k : Nat) :
    Hoare σ guestCtx (fun s => C1 s ∧ CondTrue s (.cmp .less (lv (nm "c")) (cw 0)) ∧ m1 s = k) fpLoop1Body
      (fun r t => r = none ∧ C1 t ∧ m1 t < k) := by
  unfold fpLoop1Body
  refine hoare_decCall (funRet_u256_add_carry guestCtx_code) fun s _ ⟨⟨c, rs, hrs, hc, hr, hcr⟩, hcond, hmk⟩ vs hvs v hR hsh => ?_
  have hargs : evs s [lv (nm "r"), p256PExp] = some [wv rs, wv p256PWords] :=
    evs_cons (by rw [ev_lv]; exact hr) (evs_cons (ev_p256P s) evs_nil)
  rw [hargs] at hvs; cases hvs
  obtain ⟨as, bs, has, hbs, hveq, ds, cy, hds, hcy, hv, hsum⟩ := hR
  simp only [List.cons.injEq, and_true] at hveq
  have has' : rs = as := wv_inj hveq.1
  have hbs' : p256PWords = bs := wv_inj hveq.2
  subst has'; subst hbs'
  obtain ⟨d0, d1, d2, d3, rfl⟩ := list4 hds
  obtain ⟨cw0, hcw0, hcwne⟩ := hcond
  change ev s _ = _ at hcw0
  have hcmp := ev_cmp (o := .less) (by rw [ev_lv]; exact hc) (ev_cw s 0)
  rw [hcmp] at hcw0
  have hslt : wordCmpHOL .less c (BitVec.ofNat 64 0) = true := by
    by_contra hf
    simp only [Bool.not_eq_true] at hf
    rw [hf] at hcw0
    simp only [Bool.false_eq_true, ↓reduceIte, Option.some.injEq, ValueHOL.val.injEq,
      HolWordLab.word.injEq] at hcw0
    exact hcwne hcw0.symm
  have hcneg : 2 ^ 63 ≤ c.toNat := (slt_zero_iff c).mp hslt
  have hclo : 2 ^ 64 - 2 ^ 31 ≤ c.toNat := by omega
  have hm1s : m1 s = 2 * (2 ^ 64 - c.toNat) + (if wn rs + p256P < 2 ^ 256 then 1 else 0) := by
    simp only [m1, hc, hr, valToWn4_wv hrs, hcneg, ↓reduceIte]
  refine hoare_seq (R := fun r t => r = none ∧
      t.locals.lookup (nm "sa") = some (wv ([d0, d1, d2, d3] ++ [cy])) ∧
      t.locals.lookup (nm "r") = some (wv [d0, d1, d2, d3]) ∧
      t.locals.lookup (nm "c") = some (.val (.word c))) ?_
    (fun _ _ _ hr' _ hR' => absurd hR'.1 hr') ?_
  · refine hoare_assign fun t _ hloc v' hv' _ => ?_
    have hsa : t.locals.lookup (nm "sa") = some (wv ([d0, d1, d2, d3] ++ [cy])) := by
      rw [hloc, ← hv]; simp [FUPDATE]
    have hc' : t.locals.lookup (nm "c") = some (.val (.word c)) := by
      rw [hloc]; simp [FUPDATE, show nm "sa" ≠ nm "c" by decide]; exact hc
    have hevr : ev t (.rstruct [.rfield 0 (lv (nm "sa")), .rfield 1 (lv (nm "sa")),
        .rfield 2 (lv (nm "sa")), .rfield 3 (lv (nm "sa"))]) = some (wv [d0, d1, d2, d3]) := by
      apply ev_rstruct
      refine evs_cons ?_ (evs_cons ?_ (evs_cons ?_ (evs_cons ?_ evs_nil)))
      · rw [ev_rfield_wv (by rw [ev_lv]; exact hsa) (by simp)]; rfl
      · rw [ev_rfield_wv (by rw [ev_lv]; exact hsa) (by simp)]; rfl
      · rw [ev_rfield_wv (by rw [ev_lv]; exact hsa) (by simp)]; rfl
      · rw [ev_rfield_wv (by rw [ev_lv]; exact hsa) (by simp)]; rfl
    rw [hevr] at hv'; cases hv'
    refine ⟨rfl, ?_, lk_set_self _ _ _, ?_⟩
    · rw [lk_set_ne _ _ (by decide)]; exact hsa
    · rw [lk_set_ne _ _ (by decide)]; exact hc'
  · refine hoare_assign fun t _ ⟨_, hsa, hr', hc'⟩ v' hv' _ => ?_
    have h4 : ev t (.rfield 4 (lv (nm "sa"))) = some (.val (.word cy)) := by
      rw [ev_rfield_wv (by rw [ev_lv]; exact hsa) (by simp)]; rfl
    have hadd : ev t (.op .add [lv (nm "c"), .rfield 4 (lv (nm "sa"))]) =
        some (.val (.word (c + cy))) :=
      ev_add2 (by rw [ev_lv]; exact hc') h4
    rw [hadd] at hv'; cases hv'
    set t' := setVarHOLFinite (nm "c") (.val (.word (c + cy))) t
    have hct' : (t'.locals.resVarEq (nm "sa", s.locals.lookup (nm "sa"))).lookup (nm "c") =
        some (.val (.word (c + cy))) := by
      rw [lookup_resVarEq_ne _ _ (by decide)]; exact lk_set_self _ _ _
    have hrt' : (t'.locals.resVarEq (nm "sa", s.locals.lookup (nm "sa"))).lookup (nm "r") =
        some (wv [d0, d1, d2, d3]) := by
      rw [lookup_resVarEq_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hr'
    have hclt := c.isLt
    have hwn_ds : wn [d0, d1, d2, d3] < 2 ^ 256 := by
      have := d0.isLt; have := d1.isLt; have := d2.isLt; have := d3.isLt
      simp only [wn_cons, wn_nil]; omega
    have hp1 := p256P_gt_half
    have hp2 := p256P_lt
    have hsum' : wn [d0, d1, d2, d3] + 2 ^ 256 * cy.toNat = wn rs + p256P := hsum
    have hcy_cases : cy.toNat = 0 ∨ cy.toNat = 1 := by omega
    refine ⟨rfl, ⟨c + cy, [d0, d1, d2, d3], rfl, hct', hrt', ?_⟩, ?_⟩
    · rcases hcy_cases with h0 | h1
      · have hcy0 : cy = 0 := BitVec.eq_of_toNat_eq h0
        have hcz : c + cy = c := by rw [hcy0]; simp
        rw [hcz]; exact Or.inr hclo
      · have haddN : (c + cy).toNat = (c.toNat + 1) % 2 ^ 64 := by
          rw [BitVec.toNat_add, h1]
        by_cases hwrap : c.toNat + 1 = 2 ^ 64
        · left; rw [haddN, hwrap]; decide
        · right; rw [haddN, Nat.mod_eq_of_lt (by omega)]; omega
    · dsimp only [m1]
      rw [hct', hrt']
      dsimp only
      rw [valToWn4_wv (show [d0, d1, d2, d3].length = 4 from rfl)]
      rcases hcy_cases with h0 | h1
      · have hcy0 : cy = 0 := BitVec.eq_of_toNat_eq h0
        have hcz : c + cy = c := by rw [hcy0]; simp
        rw [hcz, if_pos hcneg]
        have hlt1 : wn rs + p256P < 2 ^ 256 := by omega
        have hge2 : ¬ (wn [d0, d1, d2, d3] + p256P < 2 ^ 256) := by omega
        rw [if_neg hge2, ← hmk, hm1s, if_pos hlt1]; omega
      · have haddN : (c + cy).toNat = (c.toNat + 1) % 2 ^ 64 := by
          rw [BitVec.toNat_add, h1]
        by_cases hwrap : c.toNat + 1 = 2 ^ 64
        · have hz : (c + cy).toNat = 0 := by rw [haddN, hwrap]; simp
          rw [hz]; simp only [show ¬ (2 ^ 63 ≤ 0) by decide, ↓reduceIte]
          rw [← hmk, hm1s]; omega
        · have hno : (c + cy).toNat = c.toNat + 1 := by
            rw [haddN, Nat.mod_eq_of_lt (by omega)]
          rw [hno, if_pos (by omega), ← hmk, hm1s]
          split <;> split <;> omega

private theorem cU256AddCarry : CalleeCost σ guestCtx (nm "u256_add_carry") 0 :=
  InitECandidate.Solver.Tight.tblT_sound _ _ (by decide_cbv)
private theorem cU256Lt : CalleeCost σ guestCtx (nm "u256_lt") 0 :=
  InitECandidate.Solver.Tight.tblT_sound _ _ (by decide_cbv)
private theorem cU256Sub : CalleeCost σ guestCtx (nm "u256_sub") 0 :=
  InitECandidate.Solver.Tight.tblT_sound _ _ (by decide_cbv)
private theorem cFpReduce : CalleeCost σ guestCtx (nm "p256_fp_reduce") 2 :=
  InitECandidate.Solver.Tight.tblT_sound _ _ (by decide_cbv)

private theorem loop1Body_cost : Cost σ guestCtx fpLoop1Body 1 := by
  unfold fpLoop1Body
  exact Cost.mono (cost_decCall cU256AddCarry (cost_seq (cost_assign _ _ _) (cost_assign _ _ _))) (by omega)

private abbrev loop1M : Nat := 2 ^ 32 + 1

private theorem loop1_cost : Inv.CostP σ guestCtx C1 fpLoop1 ((loop1M + 1) * (1 + 1)) := by
  refine Inv.costP_while m1 loop1M (fun _ h => h) (fun _ => rfl)
    (Inv.costP_of_cost loop1Body_cost) ?_ ?_ ?_
  · intro s hs h ht
    have := loop1Body_step (m1 s) s hs ⟨h.1, h.2, rfl⟩ ht
    exact fun _ => this.2.1
  · intro s _ ⟨c, rs, hrs, hc, hr, hcr⟩ hcond
    obtain ⟨cw0, hcw0, hcwne⟩ := hcond
    change ev s _ = _ at hcw0
    have hcmp := ev_cmp (o := .less) (by rw [ev_lv]; exact hc) (ev_cw s 0)
    rw [hcmp] at hcw0
    have hslt : wordCmpHOL .less c (BitVec.ofNat 64 0) = true := by
      by_contra hf
      simp only [Bool.not_eq_true] at hf
      rw [hf] at hcw0
      simp only [Bool.false_eq_true, ↓reduceIte, Option.some.injEq, ValueHOL.val.injEq,
        HolWordLab.word.injEq] at hcw0
      exact hcwne hcw0.symm
    have hcneg : 2 ^ 63 ≤ c.toNat := (slt_zero_iff c).mp hslt
    simp only [m1, hc, hr, hcneg, ↓reduceIte, loop1M]
    split <;> omega
  · intro k s hs h ht
    have := loop1Body_step k s hs h ht
    exact fun _ => this.2.2

/-! ## Loop 2: `while 0 < c` -/

private def C2 (s : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ (c : BitVec 64) (rs : List (BitVec 64)), rs.length = 4 ∧
    s.locals.lookup (nm "c") = some (.val (.word c)) ∧
    s.locals.lookup (nm "r") = some (wv rs) ∧
    c.toNat < 2 ^ 31

private def m2 (s : PanSemStateFiniteExact 64 σ) : Nat :=
  match s.locals.lookup (nm "c"), s.locals.lookup (nm "r") with
  | some (.val (.word c)), some rv =>
      2 * c.toNat + (if p256P ≤ valToWn4 rv then 1 else 0)
  | _, _ => 0

private theorem loop1_to_C2 :
    Hoare σ guestCtx C1 fpLoop1 (fun r t => r = none → C2 t) := by
  refine hoare_while (fun _ h => h) ?_ ?_
  · intro s hs h ht
    have hst := loop1Body_step (m1 s) s hs ⟨h.1, h.2, rfl⟩ ht
    refine ⟨fun _ => hst.2.1, fun hc => absurd hst.1 (by rw [hc]; simp),
      fun hb => absurd hst.1 (by rw [hb]; simp), fun v hv => absurd hst.1 (by rw [hv]; simp)⟩
  · intro s _ ⟨c, rs, hrs, hc, hr, hcr⟩ hexit _
    have hcmp := ev_cmp (o := .less) (by rw [ev_lv]; exact hc) (ev_cw s 0)
    rw [hcmp] at hexit
    have hnot : wordCmpHOL .less c (BitVec.ofNat 64 0) = false := by
      by_contra ht
      have htr : wordCmpHOL .less c (BitVec.ofNat 64 0) = true := by
        cases h : wordCmpHOL .less c (BitVec.ofNat 64 0) <;> simp_all
      rw [htr] at hexit
      simp only [↓reduceIte, Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hexit
      exact absurd hexit (by decide)
    have hlt63 : c.toNat < 2 ^ 63 := by
      by_contra hge
      have := (slt_zero_iff c).mpr (by omega)
      rw [hnot] at this; cases this
    exact ⟨c, rs, hrs, hc, hr, by omega⟩

private theorem loop2Body_step (k : Nat) :
    Hoare σ guestCtx (fun s => C2 s ∧ CondTrue s (.cmp .less (cw 0) (lv (nm "c"))) ∧ m2 s = k) fpLoop2Body
      (fun r t => r = none ∧ C2 t ∧ m2 t < k) := by
  unfold fpLoop2Body
  refine hoare_decCall (funRet_u256_lt guestCtx_code) fun s _ ⟨⟨c, rs, hrs, hc, hr, hc31⟩, hcond, hmk⟩ vs hvs v hR hsh => ?_
  have hargs : evs s [lv (nm "r"), p256PExp] = some [wv rs, wv p256PWords] :=
    evs_cons (by rw [ev_lv]; exact hr) (evs_cons (ev_p256P s) evs_nil)
  rw [hargs] at hvs; cases hvs
  obtain ⟨as, bs, has, hbs, hveq, hv⟩ := hR
  simp only [List.cons.injEq, and_true] at hveq
  have has' : rs = as := wv_inj hveq.1
  have hbs' : p256PWords = bs := wv_inj hveq.2
  subst has'; subst hbs'
  obtain ⟨cw0, hcw0, hcwne⟩ := hcond
  change ev s _ = _ at hcw0
  have hcmp := ev_cmp (o := .less) (ev_cw s 0) (by rw [ev_lv]; exact hc)
  rw [hcmp] at hcw0
  have hslt : wordCmpHOL .less (BitVec.ofNat 64 0) c = true := by
    by_contra hf
    simp only [Bool.not_eq_true] at hf
    rw [hf] at hcw0
    simp only [Bool.false_eq_true, ↓reduceIte, Option.some.injEq, ValueHOL.val.injEq,
      HolWordLab.word.injEq] at hcw0
    exact hcwne hcw0.symm
  have hcpos : 0 < c.toNat := ((zero_slt_iff c).mp hslt).1
  have hm2s : m2 s = 2 * c.toNat + (if p256P ≤ wn rs then 1 else 0) := by
    simp only [m2, hc, hr, valToWn4_wv hrs]
  let ltpW : BitVec 64 := if wn rs < p256P then 1 else 0
  refine hoare_seq (R := fun r t => r = none ∧
      t.locals.lookup (nm "ltp") = some (.val (.word ltpW)) ∧
      t.locals.lookup (nm "c") = some (.val (.word c)) ∧
      ∃ ds : List (BitVec 64), ds.length = 4 ∧
        t.locals.lookup (nm "r") = some (wv ds) ∧
        wn ds = (wn rs + 2 ^ 256 - p256P) % 2 ^ 256) ?_
    (fun _ _ _ hr' _ hR' => absurd hR'.1 hr') ?_
  · refine hoare_call (funRet_u256_sub guestCtx_code) fun t _ hloc vs2 hvs2 v2 hR2 _ t2 _ hloc2 => ?_
    have hr' : t.locals.lookup (nm "r") = some (wv rs) := by
      rw [hloc]; simp [FUPDATE, show nm "ltp" ≠ nm "r" by decide]; exact hr
    have hc' : t.locals.lookup (nm "c") = some (.val (.word c)) := by
      rw [hloc]; simp [FUPDATE, show nm "ltp" ≠ nm "c" by decide]; exact hc
    have hltp : t.locals.lookup (nm "ltp") = some (.val (.word ltpW)) := by
      rw [hloc, hv]; simp [FUPDATE, ltpW]
    have hargs2 : evs t [lv (nm "r"), p256PExp] = some [wv rs, wv p256PWords] :=
      evs_cons (by rw [ev_lv]; exact hr') (evs_cons (ev_p256P t) evs_nil)
    rw [hargs2] at hvs2; cases hvs2
    obtain ⟨as2, bs2, _, _, hveq2, ds, es, hds, hes, hv2, hsub⟩ := hR2
    simp only [List.cons.injEq, and_true] at hveq2
    have has2 : rs = as2 := wv_inj hveq2.1
    have hbs2 : p256PWords = bs2 := wv_inj hveq2.2
    subst has2; subst hbs2
    have hes0 : es = [] := List.eq_nil_of_length_eq_zero hes
    subst hes0; simp only [List.append_nil] at hv2
    refine ⟨rfl, ?_, ?_, ds, hds, ?_, hsub⟩
    · rw [hloc2]; simp [FUPDATE, show nm "r" ≠ nm "ltp" by decide]; exact hltp
    · rw [hloc2]; simp [FUPDATE, show nm "r" ≠ nm "c" by decide]; exact hc'
    · rw [hloc2, hv2]; simp [FUPDATE]
  · refine hoare_assign fun t _ ⟨_, hltp, hc', ds, hds, hr', hsub⟩ v' hv' _ => ?_
    have hsubE : ev t (.op .sub [lv (nm "c"), lv (nm "ltp")]) =
        some (.val (.word (c - ltpW))) :=
      ev_sub2 (by rw [ev_lv]; exact hc') (by rw [ev_lv]; exact hltp)
    rw [hsubE] at hv'; cases hv'
    set t' := setVarHOLFinite (nm "c") (.val (.word (c - ltpW))) t
    have hct' : (t'.locals.resVarEq (nm "ltp", s.locals.lookup (nm "ltp"))).lookup (nm "c") =
        some (.val (.word (c - ltpW))) := by
      rw [lookup_resVarEq_ne _ _ (by decide)]; exact lk_set_self _ _ _
    have hrt' : (t'.locals.resVarEq (nm "ltp", s.locals.lookup (nm "ltp"))).lookup (nm "r") =
        some (wv ds) := by
      rw [lookup_resVarEq_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hr'
    have hwn_rs : wn rs < 2 ^ 256 := by
      obtain ⟨r0, r1, r2, r3, rfl⟩ := list4 hrs
      have := r0.isLt; have := r1.isLt; have := r2.isLt; have := r3.isLt
      simp only [wn_cons, wn_nil]; omega
    have hp1 := p256P_gt_half
    have hp2 := p256P_lt
    by_cases hlt : wn rs < p256P
    · have hltp1 : ltpW = 1 := by simp [ltpW, hlt]
      have hcsub : (c - ltpW).toNat = c.toNat - 1 := by
        rw [hltp1, BitVec.toNat_sub_of_le (by rw [BitVec.le_def]; simp; omega)]; simp
      refine ⟨rfl, ⟨c - ltpW, ds, hds, hct', hrt', by omega⟩, ?_⟩
      dsimp only [m2]
      rw [hct', hrt']
      dsimp only
      rw [valToWn4_wv hds, hcsub]
      rw [← hmk, hm2s]
      split <;> split <;> omega
    · have hltp0 : ltpW = 0 := by simp [ltpW, hlt]
      have hcsub : c - ltpW = c := by rw [hltp0]; simp
      have hds_eq : wn ds = wn rs - p256P := by
        rw [hsub]
        have h1 : wn rs + 2 ^ 256 - p256P = (wn rs - p256P) + 2 ^ 256 := by omega
        rw [h1, Nat.add_mod_right, Nat.mod_eq_of_lt (by omega)]
      refine ⟨rfl, ⟨c - ltpW, ds, hds, hct', hrt', by rw [hcsub]; exact hc31⟩, ?_⟩
      dsimp only [m2]
      rw [hct', hrt']
      dsimp only
      rw [valToWn4_wv hds, hcsub]
      have hge1 : p256P ≤ wn rs := by omega
      have hlt2 : ¬ (p256P ≤ wn ds) := by omega
      rw [if_neg hlt2, ← hmk, hm2s, if_pos hge1]; omega

private theorem loop2Body_cost : Cost σ guestCtx fpLoop2Body 2 := by
  unfold fpLoop2Body
  exact Cost.mono (cost_decCall cU256Lt (cost_seq (cost_call (Bh := 0) cU256Sub (by intro _ _ _ _ h; cases h))
    (cost_assign _ _ _))) (by omega)

private abbrev loop2M : Nat := 2 ^ 32 - 1

private theorem loop2_cost : Inv.CostP σ guestCtx C2 fpLoop2 ((loop2M + 1) * (2 + 1)) := by
  refine Inv.costP_while m2 loop2M (fun _ h => h) (fun _ => rfl)
    (Inv.costP_of_cost loop2Body_cost) ?_ ?_ ?_
  · intro s hs h ht
    have := loop2Body_step (m2 s) s hs ⟨h.1, h.2, rfl⟩ ht
    exact fun _ => this.2.1
  · intro s _ ⟨c, rs, hrs, hc, hr, hc31⟩ _
    simp only [m2, hc, hr, loop2M]
    split <;> omega
  · intro k s hs h ht
    have := loop2Body_step k s hs h ht
    exact fun _ => this.2.2

/-! ## Combining into `fpTail`, `p256_fp_mul`, and `p256_fp_sqr` -/

abbrev fpMulPrice : Nat := 0 + (((loop1M + 1) * (1 + 1)) + (((loop2M + 1) * (2 + 1)) + (1 + 2)))

private theorem fpTail_cost_any (eR : ExpHOL 64) :
    Cost σ guestCtx
      (.seq (.assign .local (nm "c") (.shift .asr (lv (nm "col")) (cw 32)))
        (.dec (nm "r") (.comb [.one, .one, .one, .one]) eR
          (.seq fpLoop1 (.seq fpLoop2 (.call none (nm "p256_fp_reduce") [lv (nm "r")])))))
      fpMulPrice := by
  apply Inv.cost_of_costP_true
  refine Inv.costP_seq (R := fun s => ∃ c : BitVec 64,
      s.locals.lookup (nm "c") = some (.val (.word c)) ∧
      (c.toNat < 2 ^ 31 ∨ 2 ^ 64 - 2 ^ 31 ≤ c.toNat))
    (Inv.costP_of_cost (cost_assign _ _ _))
    (hoare_assign fun s _ _ v hv _ _ => ?_) ?_
  · obtain ⟨x, y, hx, hy, z, hsh, rfl⟩ :=
      InitECandidate.Solver.Spec.Inv.ev_shift_inv hv
    rw [ev_cw] at hy; cases hy
    have hz : z = x.sshiftRight 32 := by
      unfold wordShiftHOL at hsh
      simp only [BitVec.toNat_ofNat, Nat.reduceMod, ne_eq, OfNat.ofNat_ne_zero,
        not_false_eq_true, Nat.not_le_of_lt (by decide : 32 < 64), and_false, ↓reduceIte,
        Option.some.injEq] at hsh
      exact hsh.symm
    subst hz
    exact ⟨x.sshiftRight 32, lk_set_self _ _ _, asr32_range x⟩
  · refine Inv.costP_dec fun s _ ⟨c, hc, hcr⟩ v hv hsh => ?_
    obtain ⟨rs, hrs, rfl⟩ := eq_wv_of_shapeEq (k := 4) hsh
    refine Inv.CostP.pre (P := C1) ?_ (fun t _ ht => by
      subst ht
      refine ⟨c, rs, hrs, ?_, lk_set_self _ _ _, hcr⟩
      rw [lk_set_ne _ _ (by decide)]; exact hc)
    refine Inv.costP_seq (R := C2) loop1_cost ?_ ?_
    · intro t ht hC1 hcomp hn
      exact loop1_to_C2 t ht hC1 (by rw [hn]; trivial) hn
    · refine Inv.costP_seq (R := fun _ => True) loop2_cost (fun _ _ _ _ _ => trivial)
        (Inv.costP_of_cost (Cost.mono (cost_call (Bh := 0) cFpReduce (by intro _ _ _ _ h; cases h)) (by omega)))

private def isVarLocal (x : MlS) : ExpHOL 64 → Bool
  | .var .local y => y == x
  | _ => false

private theorem isVarLocal_eq {x : MlS} {e : ExpHOL 64} (h : isVarLocal x e = true) : e = lv x := by
  cases e with
  | var vk y => cases vk <;> simp_all [isVarLocal, lv]
  | _ => cases h

private def isConstW (w : BitVec 64) : ExpHOL 64 → Bool
  | .const v => v == w
  | _ => false

private theorem isConstW_eq {w : BitVec 64} {e : ExpHOL 64} (h : isConstW w e = true) : e = .const w := by
  cases e with
  | const v => simp_all [isConstW]
  | _ => cases h

private def isRFieldVar (i : Nat) (x : MlS) : ExpHOL 64 → Bool
  | .rfield j e => j == i && isVarLocal x e
  | _ => false

private theorem isRFieldVar_eq {i : Nat} {x : MlS} {e : ExpHOL 64} (h : isRFieldVar i x e = true) :
    e = .rfield i (lv x) := by
  cases e with
  | rfield j e' =>
    simp only [isRFieldVar, Bool.and_eq_true, beq_iff_eq] at h
    rw [h.1, isVarLocal_eq h.2]
  | _ => cases h

private def isP256P : ExpHOL 64 → Bool
  | .rstruct [e0, e1, e2, e3] =>
      isConstW (BitVec.ofNat 64 18446744073709551615) e0 &&
      isConstW (BitVec.ofNat 64 4294967295) e1 &&
      isConstW (BitVec.ofNat 64 0) e2 &&
      isConstW (BitVec.ofNat 64 18446744069414584321) e3
  | _ => false

private theorem isP256P_eq {e : ExpHOL 64} (h : isP256P e = true) : e = p256PExp := by
  cases e with
  | rstruct es =>
    rcases es with _ | ⟨e0, _ | ⟨e1, _ | ⟨e2, _ | ⟨e3, _ | _⟩⟩⟩⟩ <;> try (simp [isP256P] at h; done)
    simp only [isP256P, Bool.and_eq_true] at h
    rw [isConstW_eq h.1.1.1, isConstW_eq h.1.1.2, isConstW_eq h.1.2, isConstW_eq h.2]; rfl
  | _ => cases h

private def isLoop1Cond : ExpHOL 64 → Bool
  | .cmp .less a b => isVarLocal (nm "c") a && isConstW (BitVec.ofNat 64 0) b
  | _ => false

private theorem isLoop1Cond_eq {e : ExpHOL 64} (h : isLoop1Cond e = true) :
    e = .cmp .less (lv (nm "c")) (cw 0) := by
  cases e with
  | cmp op a b =>
    cases op <;> try (simp [isLoop1Cond] at h; done)
    simp only [isLoop1Cond, Bool.and_eq_true] at h
    rw [isVarLocal_eq h.1, isConstW_eq h.2]; rfl
  | _ => cases h

private def isLoop1R : ExpHOL 64 → Bool
  | .rstruct [f0, f1, f2, f3] =>
      isRFieldVar 0 (nm "sa") f0 && isRFieldVar 1 (nm "sa") f1 &&
      isRFieldVar 2 (nm "sa") f2 && isRFieldVar 3 (nm "sa") f3
  | _ => false

private theorem isLoop1R_eq {e : ExpHOL 64} (h : isLoop1R e = true) :
    e = .rstruct [.rfield 0 (lv (nm "sa")), .rfield 1 (lv (nm "sa")),
                  .rfield 2 (lv (nm "sa")), .rfield 3 (lv (nm "sa"))] := by
  cases e with
  | rstruct fs =>
    rcases fs with _ | ⟨f0, _ | ⟨f1, _ | ⟨f2, _ | ⟨f3, _ | _⟩⟩⟩⟩ <;> try (simp [isLoop1R] at h; done)
    simp only [isLoop1R, Bool.and_eq_true] at h
    rw [isRFieldVar_eq h.1.1.1, isRFieldVar_eq h.1.1.2, isRFieldVar_eq h.1.2, isRFieldVar_eq h.2]
  | _ => cases h

private def isLoop1C : ExpHOL 64 → Bool
  | .op .add [a, b] => isVarLocal (nm "c") a && isRFieldVar 4 (nm "sa") b
  | _ => false

private theorem isLoop1C_eq {e : ExpHOL 64} (h : isLoop1C e = true) :
    e = .op .add [lv (nm "c"), .rfield 4 (lv (nm "sa"))] := by
  cases e with
  | op bop ops =>
    cases bop <;> try (simp [isLoop1C] at h; done)
    rcases ops with _ | ⟨a, _ | ⟨b, _ | _⟩⟩ <;> try (simp [isLoop1C] at h; done)
    simp only [isLoop1C, Bool.and_eq_true] at h
    rw [isVarLocal_eq h.1, isRFieldVar_eq h.2]
  | _ => cases h

private def isLoop1K : ProgHOL 64 → Bool
  | .seq (.assign .local r2 er) (.assign .local c2 ec) =>
      r2 == nm "r" && isLoop1R er && c2 == nm "c" && isLoop1C ec
  | _ => false

private theorem isLoop1K_eq {p : ProgHOL 64} (h : isLoop1K p = true) :
    p = .seq (.assign .local (nm "r") (.rstruct [.rfield 0 (lv (nm "sa")), .rfield 1 (lv (nm "sa")),
        .rfield 2 (lv (nm "sa")), .rfield 3 (lv (nm "sa"))]))
      (.assign .local (nm "c") (.op .add [lv (nm "c"), .rfield 4 (lv (nm "sa"))])) := by
  cases p with
  | seq s1 s2 =>
    cases s1 with
    | assign vk1 r2 er =>
      cases vk1 <;> try (simp [isLoop1K] at h; done)
      cases s2 with
      | assign vk2 c2 ec =>
        cases vk2 <;> try (simp [isLoop1K] at h; done)
        simp only [isLoop1K, Bool.and_eq_true, beq_iff_eq] at h
        rw [h.1.1.1, isLoop1R_eq h.1.1.2, h.1.2, isLoop1C_eq h.2]
      | _ => cases h
    | _ => cases h
  | _ => cases h

private def isFpLoop1 : ProgHOL 64 → Bool
  | .while cond (.decCall sa sh fn1 [a0, ep] k) =>
      isLoop1Cond cond && sa == nm "sa" &&
      shapeEqHOL sh (.comb [.one, .one, .one, .one, .one]) &&
      fn1 == nm "u256_add_carry" && isVarLocal (nm "r") a0 && isP256P ep && isLoop1K k
  | _ => false

private theorem isFpLoop1_eq {p : ProgHOL 64} (h : isFpLoop1 p = true) : p = fpLoop1 := by
  cases p with
  | «while» cond body =>
    cases body with
    | decCall sa sh fn1 args k =>
      rcases args with _ | ⟨a0, _ | ⟨ep, _ | _⟩⟩ <;> try (simp [isFpLoop1] at h; done)
      simp only [isFpLoop1, Bool.and_eq_true, beq_iff_eq] at h
      have hsh : sh = .comb [.one, .one, .one, .one, .one] :=
        (shapeEqHOL_eq_true _ _).mp h.1.1.1.1.2
      rw [isLoop1Cond_eq h.1.1.1.1.1.1, h.1.1.1.1.1.2, hsh, h.1.1.1.2,
          isVarLocal_eq h.1.1.2, isP256P_eq h.1.2, isLoop1K_eq h.2]; rfl
    | _ => cases h
  | _ => cases h

private def isLoop2Cond : ExpHOL 64 → Bool
  | .cmp .less a b => isConstW (BitVec.ofNat 64 0) a && isVarLocal (nm "c") b
  | _ => false

private theorem isLoop2Cond_eq {e : ExpHOL 64} (h : isLoop2Cond e = true) :
    e = .cmp .less (cw 0) (lv (nm "c")) := by
  cases e with
  | cmp op a b =>
    cases op <;> try (simp [isLoop2Cond] at h; done)
    simp only [isLoop2Cond, Bool.and_eq_true] at h
    rw [isConstW_eq h.1, isVarLocal_eq h.2]; rfl
  | _ => cases h

private def isLoop2C : ExpHOL 64 → Bool
  | .op .sub [a, b] => isVarLocal (nm "c") a && isVarLocal (nm "ltp") b
  | _ => false

private theorem isLoop2C_eq {e : ExpHOL 64} (h : isLoop2C e = true) :
    e = .op .sub [lv (nm "c"), lv (nm "ltp")] := by
  cases e with
  | op bop ops =>
    cases bop <;> try (simp [isLoop2C] at h; done)
    rcases ops with _ | ⟨a, _ | ⟨b, _ | _⟩⟩ <;> try (simp [isLoop2C] at h; done)
    simp only [isLoop2C, Bool.and_eq_true] at h
    rw [isVarLocal_eq h.1, isVarLocal_eq h.2]
  | _ => cases h

private def isLoop2K : ProgHOL 64 → Bool
  | .seq (.call (some (some (.local, r2), none)) fn2 [b0, ep2]) (.assign .local c2 ec) =>
      r2 == nm "r" && fn2 == nm "u256_sub" && isVarLocal (nm "r") b0 && isP256P ep2 &&
      c2 == nm "c" && isLoop2C ec
  | _ => false

private theorem isLoop2K_eq {p : ProgHOL 64} (h : isLoop2K p = true) :
    p = .seq (.call (some (some (.local, nm "r"), none)) (nm "u256_sub") [lv (nm "r"), p256PExp])
      (.assign .local (nm "c") (.op .sub [lv (nm "c"), lv (nm "ltp")])) := by
  cases p with
  | seq s1 s2 =>
    cases s1 with
    | call rt fn2 args2 =>
      rcases rt with _ | ⟨⟨_ | ⟨vk1, r2⟩, _ | _⟩⟩ <;> try (simp [isLoop2K] at h; done)
      cases vk1 <;> try (simp [isLoop2K] at h; done)
      rcases args2 with _ | ⟨b0, _ | ⟨ep2, _ | _⟩⟩ <;> try (simp [isLoop2K] at h; done)
      cases s2 with
      | assign vk2 c2 ec =>
        cases vk2 <;> try (simp [isLoop2K] at h; done)
        simp only [isLoop2K, Bool.and_eq_true, beq_iff_eq] at h
        rw [h.1.1.1.1.1, h.1.1.1.1.2, isVarLocal_eq h.1.1.1.2, isP256P_eq h.1.1.2, h.1.2, isLoop2C_eq h.2]
      | _ => cases h
    | _ => cases h
  | _ => cases h

private def isFpLoop2 : ProgHOL 64 → Bool
  | .while cond (.decCall ltp sh fn1 [a0, ep1] k) =>
      isLoop2Cond cond && ltp == nm "ltp" && shapeEqHOL sh .one &&
      fn1 == nm "u256_lt" && isVarLocal (nm "r") a0 && isP256P ep1 && isLoop2K k
  | _ => false

private theorem isFpLoop2_eq {p : ProgHOL 64} (h : isFpLoop2 p = true) : p = fpLoop2 := by
  cases p with
  | «while» cond body =>
    cases body with
    | decCall ltp sh fn1 args k =>
      rcases args with _ | ⟨a0, _ | ⟨ep1, _ | _⟩⟩ <;> try (simp [isFpLoop2] at h; done)
      simp only [isFpLoop2, Bool.and_eq_true, beq_iff_eq] at h
      have hsh : sh = .one := (shapeEqHOL_eq_true _ _).mp h.1.1.1.1.2
      rw [isLoop2Cond_eq h.1.1.1.1.1.1, h.1.1.1.1.1.2, hsh, h.1.1.1.2,
          isVarLocal_eq h.1.1.2, isP256P_eq h.1.2, isLoop2K_eq h.2]; rfl
    | _ => cases h
  | _ => cases h

private def isAsr32 : ExpHOL 64 → Bool
  | .shift .asr a b => isVarLocal (nm "col") a && isConstW (BitVec.ofNat 64 32) b
  | _ => false

private theorem isAsr32_eq {e : ExpHOL 64} (h : isAsr32 e = true) :
    e = .shift .asr (lv (nm "col")) (cw 32) := by
  cases e with
  | shift sh a b =>
    cases sh <;> try (simp [isAsr32] at h; done)
    simp only [isAsr32, Bool.and_eq_true] at h
    rw [isVarLocal_eq h.1, isConstW_eq h.2]; rfl
  | _ => cases h

private def isTailBody : ProgHOL 64 → Bool
  | .seq l1 (.seq l2 (.call none red [a0])) =>
      isFpLoop1 l1 && isFpLoop2 l2 && red == nm "p256_fp_reduce" && isVarLocal (nm "r") a0
  | _ => false

private theorem isTailBody_eq {p : ProgHOL 64} (h : isTailBody p = true) :
    p = .seq fpLoop1 (.seq fpLoop2 (.call none (nm "p256_fp_reduce") [lv (nm "r")])) := by
  cases p with
  | seq l1 k2 =>
    cases k2 with
    | seq l2 k3 =>
      cases k3 with
      | call rt red args =>
        cases rt <;> try (simp [isTailBody] at h; done)
        rcases args with _ | ⟨a0, _ | _⟩ <;> try (simp [isTailBody] at h; done)
        simp only [isTailBody, Bool.and_eq_true, beq_iff_eq] at h
        rw [isFpLoop1_eq h.1.1.1, isFpLoop2_eq h.1.1.2, h.1.2, isVarLocal_eq h.2]
      | _ => cases h
    | _ => cases h
  | _ => cases h

private def isFpTail : ProgHOL 64 → Bool
  | .seq (.assign .local c1 es) (.dec r1 sh _ k) =>
      c1 == nm "c" && isAsr32 es && r1 == nm "r" &&
      shapeEqHOL sh (.comb [.one, .one, .one, .one]) && isTailBody k
  | _ => false

private theorem cost_of_isFpTail {p : ProgHOL 64} (h : isFpTail p = true) :
    Cost σ guestCtx p fpMulPrice := by
  cases p with
  | seq s1 s2 =>
    cases s1 with
    | assign vk1 c1 es =>
      cases vk1 <;> try (simp [isFpTail] at h; done)
      cases s2 with
      | dec r1 sh eR k =>
        simp only [isFpTail, Bool.and_eq_true, beq_iff_eq] at h
        have hsh : sh = .comb [.one, .one, .one, .one] := (shapeEqHOL_eq_true _ _).mp h.1.2
        rw [h.1.1.1.1, isAsr32_eq h.1.1.1.2, h.1.1.2, hsh, isTailBody_eq h.2]
        exact fpTail_cost_any eR
      | _ => cases h
    | _ => cases h
  | _ => cases h

private theorem fp_mul_tail : isFpTail (stripSL (fnEntry Guest.Software.guestFn_p256_fp_mul).2.2.1) = true := by
  decide_cbv

private theorem fp_sqr_tail : isFpTail (stripSL (fnEntry Guest.Software.guestFn_p256_fp_sqr).2.2.1) = true := by
  decide_cbv

theorem fp_mul_cost : CalleeCost σ guestCtx (nm "p256_fp_mul") fpMulPrice := by
  intro vs body callee rs hl
  obtain ⟨ps, hc⟩ := lookupCode_some hl
  rw [guestCtx_code] at hc
  have hm : Guest.Software.guestFn_p256_fp_mul ∈ Guest.Software.guestAst :=
    List.getElem_mem (l := Guest.Software.guestAst) (n := 634) (by decide +kernel)
  have hcode : guestCode (nm "p256_fp_mul") = some (fnEntry Guest.Software.guestFn_p256_fp_mul).2 :=
    code_of_entry hm ⟨_, rfl⟩ rfl
  rw [hcode] at hc
  have hbody : body = (fnEntry Guest.Software.guestFn_p256_fp_mul).2.2.1 :=
    (congrArg (fun row => row.2.1) (Option.some.inj hc)).symm
  rw [hbody]
  exact cost_of_stripSL _ (cost_of_isFpTail fp_mul_tail)

theorem fp_sqr_cost : CalleeCost σ guestCtx (nm "p256_fp_sqr") fpMulPrice := by
  intro vs body callee rs hl
  obtain ⟨ps, hc⟩ := lookupCode_some hl
  rw [guestCtx_code] at hc
  have hm : Guest.Software.guestFn_p256_fp_sqr ∈ Guest.Software.guestAst :=
    List.getElem_mem (l := Guest.Software.guestAst) (n := 635) (by decide +kernel)
  have hcode : guestCode (nm "p256_fp_sqr") = some (fnEntry Guest.Software.guestFn_p256_fp_sqr).2 :=
    code_of_entry hm ⟨_, rfl⟩ rfl
  rw [hcode] at hc
  have hbody : body = (fnEntry Guest.Software.guestFn_p256_fp_sqr).2.2.1 :=
    (congrArg (fun row => row.2.1) (Option.some.inj hc)).symm
  rw [hbody]
  exact cost_of_stripSL _ (cost_of_isFpTail fp_sqr_tail)

#eval ("fpMulPrice", fpMulPrice)
#print axioms fp_mul_cost
#print axioms fp_sqr_cost

end InitECandidate.Solver.P256
