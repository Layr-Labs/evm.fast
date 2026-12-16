import InitECandidate.Solver.PayloadDecoder.CappedSliceLoop
import InitECandidate.Solver.PayloadDecoder.FastRlpOrd
import InitECandidate.Solver.MemSafe.Rec.TxItem
import InitECandidate.Solver.Copy.Small
import InitECandidate.Solver.Copy.Tiny
import InitECandidate.Solver.Rlp.Rrl
import InitECandidate.Solver.Rlp.Hdr
import InitECandidate.Solver.Walk.HP22
import InitECandidate.Solver.Divm.Addmod

/-!
# Early-exit loop rule, string-fast `tx_fixed_bytes`, and bounded `tx_scalar_word`

Crushes `decode_access_list`, `decode_authorizations`, and `decode_blob_hashes` (and hence
`Att.cIvvh`, `1.103 × 10^{35} → ~10^{29}`):

1. `costP_while_early_exit`: if a `while` loop has measure `≤ M`, each continuing iteration costs
   `≤ B_cont`, and any exiting iteration (e.g. `throw TxErr`) costs `≤ B_exit`, then the loop costs
   at most `M * (B_cont + 1) + B_exit + 1`.
2. `ri_callee_strR_uncond`: unconditional result-dependent cost for `rlp_item` — any string return
   (`it.0 == 0`) took branches 1–3 only and cost `≤ 15`; any other outcome cost `≤ 25,838,523,259,146`.
3. `tx_fixed_bytes_costR`: any normal return of `tx_fixed_bytes` verified `it.0 == 0` so it cost
   `≤ 16`; any exception cost `≤ 25,838,523,259,147`.
4. `fixedBytesLoop_cost`: applies (1), (3), and `Copy.Tiny.memcpy_split` at literal `32` (`32 ≤ 4096`, cost `15`)
   to both `acInner` (`decode_access_list` slots) and `dbhLoop` (`decode_blob_hashes`), dropping
   each from `4.086 × 10^{20}` to `~2.61 × 10^{13}` (**`15.6 million×` drop**).
5. `tx_scalar_word_cost`: `tx_scalar_word` checks `if 8 < f.1 { throw TxErr }` before looping
   `while j < f.1`, so the loop runs `≤ 8` times (`9` ticks) instead of `2^64` (`1.845 × 10^{19}`),
   dropping `tx_scalar_word` by **`713,000×`** and `decode_authorizations` by **`200,000×`**.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace PayloadDecoder
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe.Rec InitECandidate.Solver.Spec.Mpt.Leaves
open InitECandidate.Solver.Spec.Mpt.Dec

variable {σ : Type}

/-! ## 1. Early-exit `while` loop rule -/

private theorem costP_while_early_exit_aux {X : Ctx 64} {I : PanSemStateFiniteExact 64 σ → Prop}
    {c : ExpHOL 64} {body : ProgHOL 64} (mu : PanSemStateFiniteExact 64 σ → Nat)
    (B_cont B_exit : Nat)
    (hclk : ∀ s, I s → I (decClockHOLFinite s))
    (hmuclk : ∀ s, mu (decClockHOLFinite s) = mu s)
    (hstep : ∀ s, InCtx s X → I s → CondTrue s c →
      Good (evaluateHOLFiniteState s body).1 →
      ((evaluateHOLFiniteState s body).1 = none ∨ (evaluateHOLFiniteState s body).1 = some .continue →
        s.clock ≤ (evaluateHOLFiniteState s body).2.clock + B_cont ∧
        I (evaluateHOLFiniteState s body).2 ∧
        mu (evaluateHOLFiniteState s body).2 < mu s) ∧
      ((evaluateHOLFiniteState s body).1 ≠ none ∧ (evaluateHOLFiniteState s body).1 ≠ some .continue →
        s.clock ≤ (evaluateHOLFiniteState s body).2.clock + B_exit)) :
    ∀ M (s : PanSemStateFiniteExact 64 σ), InCtx s X → I s → mu s ≤ M →
      Good (evaluateHOLFiniteState s (.while c body)).1 →
      s.clock ≤ (evaluateHOLFiniteState s (.while c body)).2.clock + (M * (B_cont + 1) + B_exit + 1) := by
  intro M
  induction M with
  | zero =>
    intro s hs hI hmu hgood
    revert hgood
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
          have hcl : (decClockHOLFinite s).clock + 1 = s.clock := by simp [decClockHOLFinite]; omega
          have hstep' := hstep (decClockHOLFinite s) hdecs (hclk s hI) (Inv.condTrue_decClock.mpr hcond)
          cases ho : (evaluateHOLFiniteState (decClockHOLFinite s) body).1 with
          | none =>
            simp only []; intro _
            have h1 := (hstep' (by rw [ho]; simp [Good])).1 (Or.inl ho)
            rw [hmuclk] at h1; omega
          | some r =>
            cases r with
            | «continue» =>
              simp only []; intro _
              have h1 := (hstep' (by rw [ho]; simp [Good])).1 (Or.inr ho)
              rw [hmuclk] at h1; omega
            | «break» =>
              simp only []; intro _
              have h2 := (hstep' (by rw [ho]; simp [Good])).2 ⟨by simp [ho], by simp [ho]⟩
              omega
            | _ =>
              simp only []; intro hto
              have h2 := (hstep' (by rw [ho]; exact hto)).2 ⟨by simp [ho], by simp [ho]⟩
              omega
      · intro _; dsimp only; omega
    · intro _; dsimp only; omega
  | succ M ih =>
    intro s hs hI hmu hgood
    revert hgood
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
          have hcl : (decClockHOLFinite s).clock + 1 = s.clock := by simp [decClockHOLFinite]; omega
          have hctx := inCtx_eval hdecs body
          have hstep' := hstep (decClockHOLFinite s) hdecs (hclk s hI) (Inv.condTrue_decClock.mpr hcond)
          cases ho : (evaluateHOLFiniteState (decClockHOLFinite s) body).1 with
          | none =>
            simp only []; intro hto
            obtain ⟨hc1, hI', hlt⟩ := (hstep' (by rw [ho]; simp [Good])).1 (Or.inl ho)
            rw [hmuclk] at hlt
            have r1 := ih _ hctx hI' (by omega) hto
            have e : (M + 1) * (B_cont + 1) = M * (B_cont + 1) + (B_cont + 1) := by ring
            omega
          | some r =>
            cases r with
            | «continue» =>
              simp only []; intro hto
              obtain ⟨hc1, hI', hlt⟩ := (hstep' (by rw [ho]; simp [Good])).1 (Or.inr ho)
              rw [hmuclk] at hlt
              have r1 := ih _ hctx hI' (by omega) hto
              have e : (M + 1) * (B_cont + 1) = M * (B_cont + 1) + (B_cont + 1) := by ring
              omega
            | «break» =>
              simp only []; intro _
              have h2 := (hstep' (by rw [ho]; simp [Good])).2 ⟨by simp [ho], by simp [ho]⟩
              omega
            | _ =>
              simp only []; intro hto
              have h2 := (hstep' (by rw [ho]; exact hto)).2 ⟨by simp [ho], by simp [ho]⟩
              omega
      · intro _; dsimp only; omega
    · intro _; dsimp only; omega

theorem costP_while_early_exit {X : Ctx 64} {I : PanSemStateFiniteExact 64 σ → Prop}
    {c : ExpHOL 64} {body : ProgHOL 64} (mu : PanSemStateFiniteExact 64 σ → Nat)
    (M B_cont B_exit : Nat)
    (hclk : ∀ s, I s → I (decClockHOLFinite s))
    (hmuclk : ∀ s, mu (decClockHOLFinite s) = mu s)
    (hmuM : ∀ s, I s → CondTrue s c → mu s ≤ M)
    (hstep : ∀ s, InCtx s X → I s → CondTrue s c →
      Good (evaluateHOLFiniteState s body).1 →
      ((evaluateHOLFiniteState s body).1 = none ∨ (evaluateHOLFiniteState s body).1 = some .continue →
        s.clock ≤ (evaluateHOLFiniteState s body).2.clock + B_cont ∧
        I (evaluateHOLFiniteState s body).2 ∧
        mu (evaluateHOLFiniteState s body).2 < mu s) ∧
      ((evaluateHOLFiniteState s body).1 ≠ none ∧ (evaluateHOLFiniteState s body).1 ≠ some .continue →
        s.clock ≤ (evaluateHOLFiniteState s body).2.clock + B_exit)) :
    Inv.CostP σ X I (.while c body) (M * (B_cont + 1) + B_exit + 1) := by
  intro s hs hI hg
  by_cases hc : CondTrue s c
  · exact costP_while_early_exit_aux mu B_cont B_exit hclk hmuclk hstep M s hs hI (hmuM s hI hc) hg
  · revert hg
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.while c body)]
    dsimp only
    split
    · rename_i w hw
      split
      · rename_i hne; exact absurd ⟨w, hw, hne⟩ hc
      · intro _; dsimp only; omega
    · intro _; dsimp only; omega

/-! ## 2. Unconditional result-dependent cost for `rlp_item` (`15` on string `it.0 == 0`) -/

def bRiStrU : Nat := 15
def bRiUncond : Nat := 715414032566

def isStrRet : Option (PanSemResultExact 64) → Bool
  | some (.returned (.rStruct (.val (.word w) :: _))) => w == 0
  | _ => false

def bRiUOfRes (r : Option (PanSemResultExact 64)) : Nat :=
  if isStrRet r then bRiStrU else bRiUncond

private theorem cRlpFail0 : CalleeCost σ guestCtx (nm "rlp_fail") 0 :=
  InitECandidate.Solver.MemSafe.Wire.calleeCost_guest rfl

private theorem cRiUncond : CalleeCost σ guestCtx (nm "rlp_item") bRiUncond :=
  (show InitECandidate.Solver.Rlp.TwFast16.bRiOrd = bRiUncond by decide) ▸
    InitECandidate.Solver.Rlp.TwFast16.ri_callee_ord

private theorem riLongTail_str_costU {k : Nat} {B : BitVec 64} (hB : (B - BitVec.ofNat 64 k).toNat ≤ 8) :
    Inv.CostP σ guestCtx (fun t => t.locals.lookup (nm "b") = some (.val (.word B)))
      (.dec (nm "ll") .one (.op .sub [lv (nm "b"), cw k]) (riLongTail riLongStrRet)) 14 := by
  refine Inv.costP_dec fun s _ hb v hv _ => ?_
  rw [ev_sub2 (ev_lw hb) (ev_cw s k)] at hv; cases hv
  unfold riLongTail
  have hf1 : Cost σ guestCtx (failIf (lenM1Lt (lv (nm "ll"))) 3) 1 := by
    unfold failIf
    exact (cost_ite (cost_call (Bh := 0) cRlpFail0 (by intro _ _ _ _ h; cases h)) cost_skip).mono (by omega)
  refine (Inv.costP_seq (Bb := 1 + InitECandidate.Solver.Rlp.rrlP + 2)
    (R := fun t => t.locals.lookup (nm "ll") = some (.val (.word (B - BitVec.ofNat 64 k))))
    (Inv.costP_of_cost hf1) ?_ ?_).mono (by unfold InitECandidate.Solver.Rlp.rrlP InitECandidate.Solver.Rlp.headP InitECandidate.Solver.Rlp.lbP; omega)
  · refine hoare_post (hoare_guard (funRet_rlp_fail guestCtx_code)) fun _ t _ _ ⟨_, ht, _⟩ _ => ?_
    rw [ht]; exact lk_set_self _ _ _
  · refine InitECandidate.Solver.Band.costP_decCall (Pre := InitECandidate.Solver.Rlp.RrlPre)
      InitECandidate.Solver.Rlp.rrl_callee ?_ (funSpec_true _) ?_
    · intro t _ hll vs hvs _
      obtain ⟨a1, r1, rfl, -, h1⟩ := evs_cons_inv hvs
      obtain ⟨a2, r2, rfl, h2, -⟩ := evs_cons_inv h1
      rw [ev_lw hll] at h2; cases h2
      exact ⟨_, rfl, hB⟩
    · intro _ _ _ _ _ _ _ _ _ _ _
      have hfail : ∀ c m, Cost σ guestCtx (failIf c m) 1 := fun c m =>
        (cost_ite (cost_call (Bh := 0) cRlpFail0 (by intro _ _ _ _ h; cases h)) cost_skip).mono (by omega)
      exact (Inv.costP_of_cost (cost_seq (hfail _ _) (cost_seq (hfail _ _) (cost_return _)))).mono (by omega)

private theorem hoare_failIf_noRetU {P : State σ → Prop} {c : ExpHOL 64} {n : Nat} :
    Hoare σ guestCtx P (failIf c n) (fun r _ => ∀ v, r ≠ some (.returned v)) := by
  unfold failIf
  exact hoare_ite (hoare_callD (funSpec_of_funRet (funRet_rlp_fail guestCtx_code))
      fun _ _ _ _ _ _ w _ hR _ => (hR w rfl).elim)
    (hoare_skip fun _ _ _ _ hw => by cases hw)

private theorem hoare_listRet_notStrU (e1 e2 e3 : ExpHOL 64) {P : State σ → Prop} :
    Hoare σ guestCtx P (.return (.rstruct [cw 1, e1, e2, e3]))
      (fun r _ => ∀ v, r = some (.returned v) → isStrRet (some (.returned v)) = false) := by
  refine hoare_return fun _ _ _ v' hv' v hv => ?_
  simp only [Option.some.injEq, PanSemResultExact.returned.injEq] at hv; subst hv
  obtain ⟨vs, rfl, hvs⟩ := ev_rstruct_inv hv'
  obtain ⟨v0, r0, rfl, hv0, -⟩ := evs_cons_inv hvs
  rw [ev_cw] at hv0; cases hv0; rfl

private theorem hoare_riListTail_notStrU {P : State σ → Prop} :
    Hoare σ guestCtx P
      (.seq (.ite (.cmp .notLower (cw 247) (lv (nm "b"))) riShortList .skip)
        (.dec (nm "ll") .one (.op .sub [lv (nm "b"), cw 247]) (riLongTail riLongListRet)))
      (fun r _ => ∀ v, r = some (.returned v) → isStrRet (some (.returned v)) = false) := by
  refine hoare_seq (R := fun r _ => ∀ v, r = some (.returned v) → isStrRet (some (.returned v)) = false)
    ?_ (fun _ _ _ _ _ h => h) ?_
  · refine hoare_ite ?_ (hoare_skip fun _ _ _ _ hv => by cases hv)
    unfold riShortList
    refine hoare_dec fun _ _ _ _ _ _ => hoare_seq hoare_failIf_noRetU
      (fun _ _ _ _ _ h v hv => absurd hv (h v))
      (hoare_seq (R := fun r _ => ∀ v, r ≠ some (.returned v))
        (hoare_callD (funSpec_true _) fun _ _ _ _ _ _ _ _ _ _ _ hw => by cases hw)
        (fun _ _ _ _ _ h v hv => absurd hv (h v)) (hoare_listRet_notStrU _ _ _))
  · refine hoare_dec fun _ _ _ _ _ _ => ?_
    unfold riLongTail riLongListRet
    refine hoare_seq hoare_failIf_noRetU (fun _ _ _ _ _ h v hv => absurd hv (h v)) ?_
    refine hoare_decCall (funRet_true _) fun _ _ _ _ _ _ _ _ => ?_
    refine hoare_seq hoare_failIf_noRetU (fun _ _ _ _ _ h v hv => absurd hv (h v)) ?_
    refine hoare_seq hoare_failIf_noRetU (fun _ _ _ _ _ h v hv => absurd hv (h v)) ?_
    refine hoare_seq (R := fun r _ => ∀ v, r ≠ some (.returned v))
      (hoare_callD (funSpec_true _) fun _ _ _ _ _ _ _ _ _ _ _ hw => by cases hw)
      (fun _ _ _ _ _ h v hv => absurd hv (h v)) (hoare_listRet_notStrU _ _ _)

private theorem riU_brSeq {P R : State σ → Prop} {c : ExpHOL 64} {a k : ProgHOL 64} {Ba : Nat}
    (hret : Hoare σ guestCtx (fun s => P s ∧ CondTrue s c) a (fun r _ => r ≠ none))
    (ha : Inv.CostP σ guestCtx (fun s => P s ∧ CondTrue s c) a Ba)
    (haLe : Ba ≤ 14)
    (hR : ∀ s, P s → ev s c = some (.val (.word 0)) → R s)
    (hk : ∀ s, InCtx s guestCtx → R s → Good (evaluateHOLFiniteState s k).1 →
      isStrRet (evaluateHOLFiniteState s k).1 = true →
      s.clock ≤ (evaluateHOLFiniteState s k).2.clock + 14) :
    ∀ s, InCtx s guestCtx → P s → Good (evaluateHOLFiniteState s (.seq (.ite c a .skip) k)).1 →
      isStrRet (evaluateHOLFiniteState s (.seq (.ite c a .skip) k)).1 = true →
      s.clock ≤ (evaluateHOLFiniteState s (.seq (.ite c a .skip) k)).2.clock + 14 := by
  intro s hs hP hgood his
  revert hgood his
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq (.ite c a .skip) k)]
  dsimp only
  cases hi : evaluateHOLFiniteState s (.ite c a .skip) with
  | mk r1 t1 =>
    dsimp only
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.ite c a .skip)] at hi
    dsimp only at hi
    split at hi
    · rename_i w hce
      by_cases hw : w = 0
      · subst hw
        rw [if_pos rfl, evaluateHOLFiniteState_skip] at hi
        simp only [Prod.mk.injEq] at hi; obtain ⟨rfl, rfl⟩ := hi
        dsimp only; exact hk s hs (hR s hP hce)
      · rw [if_neg hw] at hi
        have hcond : CondTrue s c := ⟨w, hce, hw⟩
        cases r1 with
        | none =>
          intro _ _
          have hne := hret s hs ⟨hP, hcond⟩ (by rw [hi]; trivial)
          rw [hi] at hne; exact absurd rfl hne
        | some r =>
          intro hg _
          have h1 := ha s hs ⟨hP, hcond⟩ (by rw [hi]; exact hg)
          rw [hi] at h1; dsimp only at h1 ⊢; omega
    · simp only [Prod.mk.injEq] at hi; obtain ⟨rfl, rfl⟩ := hi; intro _ _; dsimp only; omega

/-- Unconditional `rlp_item` cost: `≤ 15` whenever it returns a string (`it.0 == 0`), else `≤ bRiUncond`. -/
theorem ri_callee_strR_uncond :
    ∀ vs body callee rs, lookupCodeHOLFinite guestCtx.code.lookup (nm "rlp_item") vs = some (body, callee, rs) →
      ∀ s : State σ, InCtx s guestCtx → s.locals = callee →
        Good (evaluateHOLFiniteState s body).1 →
        s.clock ≤ (evaluateHOLFiniteState s body).2.clock + bRiUOfRes (evaluateHOLFiniteState s body).1 := by
  intro vs body callee rs hl s0 hs0 hloc hgood
  by_cases his : isStrRet (evaluateHOLFiniteState s0 body).1 = true
  · have hbo : bRiUOfRes (evaluateHOLFiniteState s0 body).1 = 15 := by unfold bRiUOfRes bRiStrU; rw [if_pos his]
    rw [hbo]
    rw [guestCtx_code] at hl
    obtain ⟨rfl, -⟩ := lookupCode_two code_rlp_item (by decide) hl
    unfold riBody at hgood his ⊢
    revert hgood his
    rw [evaluateHOLFiniteState_eq_evaluate_def s0 (.seq (failIf _ 1) _)]
    dsimp only
    have hf1 : Cost σ guestCtx (failIf (.cmp .equal (lv (nm "len")) (cw 0)) 1) 1 := by
      unfold failIf
      exact (cost_ite (cost_call (Bh := 0) cRlpFail0 (by intro _ _ _ _ h; cases h)) cost_skip).mono (by omega)
    cases h1 : evaluateHOLFiniteState s0 (failIf (.cmp .equal (lv (nm "len")) (cw 0)) 1) with
    | mk r1 t1 =>
      dsimp only
      cases r1 with
      | some r =>
        intro hg _
        have hc1 := (hf1 s0 hs0 (by rw [h1]; exact hg)).1; rw [h1] at hc1; dsimp only at hc1 ⊢; omega
      | none =>
        intro hg his'
        have hc1 := (hf1 s0 hs0 (by rw [h1]; simp [Good])).1; rw [h1] at hc1; dsimp only at hc1
        have ht1 : InCtx t1 guestCtx := by
          have := inCtx_eval hs0 (failIf (.cmp .equal (lv (nm "len")) (cw 0)) 1); rw [h1] at this; exact this
        apply Nat.le_trans hc1
        have h15 : ∀ x, x + 14 + 1 = x + 15 := fun _ => by omega
        dsimp only; rw [← h15]; apply Nat.add_le_add_right
        revert hg his'
        rw [evaluateHOLFiniteState_eq_evaluate_def t1 (.dec (nm "b") .one (.loadByte (lv (nm "p"))) _)]
        dsimp only
        split
        · intro _ _; dsimp only; omega
        · rename_i v hv
          split
          · intro hg his''
            obtain ⟨_, -, byte, -, rfl⟩ := Inv.ev_loadByte_inv (show ev t1 (.loadByte (lv (nm "p"))) = some v from hv)
            have h256 : (BitVec.ofNat 64 byte.toNat).toNat < 256 := by
              have := byte.toNat_lt; simp only [BitVec.toNat_ofNat]; omega
            generalize BitVec.ofNat 64 byte.toNat = Bb at h256 hg his''
            let S0 : State σ → Prop := fun t => t.locals.lookup (nm "b") = some (.val (.word Bb))
            have hShort : Cost σ guestCtx riShort 2 := by
              unfold riShort failIf
              have hf : ∀ c m, Cost σ guestCtx (.ite c (callD (nm "rlp_fail") [cw m]) .skip) 1 := fun c m =>
                (cost_ite (cost_call (Bh := 0) cRlpFail0 (by intro _ _ _ _ h; cases h)) cost_skip).mono (by omega)
              exact (cost_dec (cost_seq (hf _ _) (cost_seq (cost_ite (hf _ _) cost_skip) (cost_return _)))).mono (by omega)
            refine riU_brSeq (P := S0) (R := S0)
              (InitECandidate.Solver.Rlp.endsRet_sound _ _ (by decide_cbv))
              (Inv.costP_of_cost (cost_return _)) (by omega) (fun _ ht _ => ht) ?_
              (setVarHOLFinite (nm "b") (.val (.word Bb)) t1) ht1 (lk_set_self _ _ _) hg his''
            refine riU_brSeq (R := fun t => S0 t ∧ 183 < Bb.toNat)
              (InitECandidate.Solver.Rlp.endsRet_sound _ _ (by decide_cbv))
              (Inv.costP_of_cost hShort) (by omega) ?_ ?_
            · intro t ht hc0
              obtain ⟨a, b, ha, hb, hab⟩ := cmp_false hc0
              rw [ev_cw] at ha; rw [ev_lw ht] at hb; cases ha; cases hb
              exact ⟨ht, by simp only [wordCmpHOL, Bool.not_eq_false', decide_eq_true_eq, BitVec.lt_def] at hab; simpa using hab⟩
            refine riU_brSeq (R := fun t => S0 t ∧ 191 < Bb.toNat) (Ba := 14)
              (InitECandidate.Solver.Rlp.endsRet_sound _ _ (by decide_cbv)) ?_ (by omega) ?_ ?_
            · intro t ht ⟨⟨hS, h183⟩, w, hw, hw0⟩
              obtain ⟨a, b, ha, hb, hab⟩ := cmp_true hw hw0
              rw [ev_cw] at ha; rw [ev_lw hS] at hb; cases ha; cases hb
              have h191 : Bb.toNat ≤ 191 := by
                simp only [wordCmpHOL, Bool.not_eq_true', decide_eq_false_iff_not, BitVec.lt_def] at hab; simp at hab; omega
              exact riLongTail_str_costU (k := 183) (B := Bb)
                (by rw [BitVec.toNat_sub_of_le (by rw [BitVec.le_def]; simp; omega)]; simp; omega) t ht hS
            · intro t ⟨hS, _⟩ hc0
              obtain ⟨a, b, ha, hb, hab⟩ := cmp_false hc0
              rw [ev_cw] at ha; rw [ev_lw hS] at hb; cases ha; cases hb
              exact ⟨hS, by simp only [wordCmpHOL, Bool.not_eq_false', decide_eq_true_eq, BitVec.lt_def] at hab; simpa using hab⟩
            · intro t ht _ _ his45
              have hns : isStrRet (evaluateHOLFiniteState t (.seq (.ite (.cmp .notLower (cw 247) (lv (nm "b"))) riShortList .skip)
                  (.dec (nm "ll") .one (.op .sub [lv (nm "b"), cw 247]) (riLongTail riLongListRet)))).1 = false := by
                cases hr : (evaluateHOLFiniteState t (.seq (.ite (.cmp .notLower (cw 247) (lv (nm "b"))) riShortList .skip)
                    (.dec (nm "ll") .one (.op .sub [lv (nm "b"), cw 247]) (riLongTail riLongListRet)))).1 with
                | none => rfl
                | some r =>
                  cases r with
                  | returned v =>
                    exact hoare_riListTail_notStrU (P := fun _ => True) t ht trivial (by rw [hr]; trivial) v hr
                  | _ => rfl
              rw [hns] at his45; cases his45
          · intro _ _; dsimp only; omega
  · have hbo : bRiUOfRes (evaluateHOLFiniteState s0 body).1 = bRiUncond := by unfold bRiUOfRes; rw [if_neg his]
    rw [hbo]
    exact (cRiUncond vs body callee rs hl s0 hs0 hgood).1

/-! ## 3. Result-dependent cost for `tx_fixed_bytes` (`16` on normal return, `25.84T` on exit) -/

def bTxfNorm : Nat := 1 + bRiStrU
def bTxfExit : Nat := 1 + bRiUncond

theorem tx_fixed_bytes_costR :
    ∀ vs body callee rs, lookupCodeHOLFinite guestCtx.code.lookup (nm "tx_fixed_bytes") vs = some (body, callee, rs) →
      ∀ s : State σ, InCtx s guestCtx → s.locals = callee →
        Good (evaluateHOLFiniteState s body).1 →
        s.clock ≤ (evaluateHOLFiniteState s body).2.clock +
          match (evaluateHOLFiniteState s body).1 with
          | some (.returned _) => bTxfNorm
          | _ => bTxfExit := by
  intro vs body callee rs hl s0 hs0 hloc hgood
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -⟩ := lookupCode_three code_tx_fixed_bytes (by decide) (by decide) (by decide) hl
  unfold txfBody slotCall at hgood ⊢
  revert hgood
  rw [evaluateHOLFiniteState_eq_evaluate_def s0 (.decCall (nm "it") _ (nm "rlp_item") _ _)]
  dsimp only
  split
  · intro _; dsimp only; omega
  · rename_i vs' hevs
    rw [hs0.1]
    split
    · intro _; dsimp only; omega
    · rename_i bdy cl rs' hlkX
      split
      · intro hg; exact absurd rfl hg.1
      · rename_i hclk0
        set st0 := callEntryStateHOLFinite s0 cl with hst0
        have hst0_ctx : InCtx st0 guestCtx := hs0
        have hst0_clk : st0.clock + 1 = s0.clock := by
          simp only [hst0, callEntryStateHOLFinite]; omega
        cases hb : evaluateHOLFiniteState st0 bdy with
        | mk rb st1 =>
          dsimp only
          cases rb with
          | none =>
            dsimp only; intro hg; exact absurd rfl hg.2
          | some r =>
            cases r with
            | returned v =>
              dsimp only; split
              · rename_i hsh
                intro hg
                have hc1 := ri_callee_strR_uncond _ _ _ _ hlkX st0 hst0_ctx rfl (by rw [hb]; simp [Good])
                rw [hb] at hc1
                set u1 := setVarHOLFinite (nm "it") v { st1 with locals := s0.locals }
                have hu1_ctx : InCtx u1 guestCtx := by
                  have := inCtx_eval hst0_ctx bdy; rw [hb] at this; exact this
                have htail0 : Cost σ guestCtx (.seq (txErrGuard (.cmp .notEqual (.rfield 0 (lv (nm "it"))) (cw 0)) 15)
                    (.seq (txErrGuard (.cmp .notEqual (.rfield 2 (lv (nm "it"))) (lv (nm "width"))) 16)
                      (.return (.rfield 1 (lv (nm "it")))))) 0 := by
                  unfold txErrGuard
                  exact (cost_seq (cost_ite (cost_raise _ _) cost_skip)
                    (cost_seq (cost_ite (cost_raise _ _) cost_skip) (cost_return _))).mono (by omega)
                have hc2 := (htail0 u1 hu1_ctx hg).1
                -- If the continuation returned normally, `it.0 == 0` MUST hold, so `isStrRet (some (.returned v)) = true`!
                cases hr2 : (evaluateHOLFiniteState u1 _).1 with
                | none =>
                  simp only [u1, setVarHOLFinite] at hc2 ⊢
                  dsimp only at hc1 hc2 ⊢
                  have hle : bRiUOfRes (some (.returned v)) ≤ bRiUncond := by
                    unfold bRiUOfRes bRiStrU bRiUncond; split <;> omega
                  unfold bTxfExit; omega
                | some r2 =>
                  cases r2 with
                  | returned v2 =>
                    simp only [u1, setVarHOLFinite] at hc2 ⊢
                    dsimp only at hc1 hc2 ⊢
                    -- Show `isStrRet (some (.returned v)) = true` from the first guard not raising!
                    have his : isStrRet (some (.returned v)) = true := by
                      have hseq := hr2
                      rw [evaluateHOLFiniteState_eq_evaluate_def u1 (.seq _ _)] at hseq
                      dsimp only at hseq
                      cases hg1 : evaluateHOLFiniteState u1 (txErrGuard (.cmp .notEqual (.rfield 0 (lv (nm "it"))) (cw 0)) 15) with
                      | mk rg1 tg1 =>
                        rw [hg1] at hseq; dsimp only at hseq
                        cases rg1 with
                        | some r' =>
                          simp only [Option.some.injEq] at hseq; subst hseq
                          rw [evaluateHOLFiniteState_eq_evaluate_def u1 (txErrGuard _ 15)] at hg1
                          unfold txErrGuard at hg1; dsimp only at hg1
                          split at hg1
                          · rename_i w _
                            by_cases hw : w = 0
                            · rw [if_pos hw, evaluateHOLFiniteState_skip] at hg1; simp at hg1
                            · rw [if_neg hw, evaluateHOLFiniteState_eq_evaluate_def u1 (.raise _ _)] at hg1
                              dsimp only at hg1; split at hg1 <;> (try split at hg1) <;> simp at hg1
                          · simp at hg1
                        | none =>
                          rw [evaluateHOLFiniteState_eq_evaluate_def u1 (txErrGuard _ 15)] at hg1
                          unfold txErrGuard at hg1; dsimp only at hg1
                          split at hg1
                          · rename_i w hcv
                            by_cases hw : w = 0
                            · subst hw
                              obtain ⟨a, b, ha, hb', hab⟩ := cmp_false hcv
                              rw [ev_cw] at hb'; cases hb'
                              have ha0 : a = 0 := by
                                simp only [wordCmpHOL, Bool.not_eq_false', beq_iff_eq] at hab; exact hab
                              subst ha0
                              have hit1 : u1.locals.lookup (nm "it") = some v := lk_set_self _ _ _
                              simp only [ev, evalHOLExact, lv] at ha
                              rw [hit1] at ha
                              cases v with
                              | val _ | nStruct _ _ => cases ha
                              | rStruct ws =>
                                cases ws with
                                | nil => cases ha
                                | cons v0 rest =>
                                  simp only [List.getElem?_cons_zero, Option.some.injEq] at ha
                                  subst ha; rfl
                            · rw [if_neg hw, evaluateHOLFiniteState_eq_evaluate_def u1 (.raise _ _)] at hg1
                              dsimp only at hg1; split at hg1 <;> (try split at hg1) <;> simp at hg1
                          · simp at hg1
                    have hbo : bRiUOfRes (some (.returned v)) = bRiStrU := by unfold bRiUOfRes; rw [if_pos his]
                    rw [hbo] at hc1; unfold bTxfNorm; omega
                  | _ =>
                    simp only [u1, setVarHOLFinite] at hc2 ⊢
                    dsimp only at hc1 hc2 ⊢
                    have hle : bRiUOfRes (some (.returned v)) ≤ bRiUncond := by
                      unfold bRiUOfRes bRiStrU bRiUncond; split <;> omega
                    unfold bTxfExit; omega
              · dsimp only; intro hg; exact absurd rfl hg.2
            | «break» | «continue» | error =>
              dsimp only; intro hg; exact absurd rfl hg.2
            | timeOut =>
              dsimp only; intro hg; exact absurd rfl hg.1
            | exception e ev' =>
              dsimp only; intro hg
              have hc1 := ri_callee_strR_uncond _ _ _ _ hlkX st0 hst0_ctx rfl (by rw [hb]; exact hg)
              rw [hb] at hc1; dsimp only at hc1 ⊢
              have hle : bRiUOfRes (some (.exception e ev')) ≤ bRiUncond := by
                unfold bRiUOfRes bRiStrU bRiUncond; split <;> omega
              change s0.clock ≤ st1.clock + (1 + bRiUncond); omega
            | finalFfi e =>
              dsimp only; intro hg
              have hc1 := ri_callee_strR_uncond _ _ _ _ hlkX st0 hst0_ctx rfl (by rw [hb]; exact hg)
              rw [hb] at hc1; dsimp only at hc1 ⊢
              have hle : bRiUOfRes (some (.finalFfi e)) ≤ bRiUncond := by
                unfold bRiUOfRes bRiStrU bRiUncond; split <;> omega
              change s0.clock ≤ st1.clock + (1 + bRiUncond); omega

/-! ## 4. Fast `acInner` and `dbhLoop` via early-exit loop + `tx_fixed_bytes_costR` + `Copy.Tiny.memcpy_split` -/

def bFixedIterCont : Nat := 1 + bTxfNorm + (1 + InitECandidate.Solver.Copy.Tiny.splitCopy 32 + 0)
def bFixedIterExit : Nat := 1 + bTxfExit

theorem fixedBytesLoop_cost {lst buf i v : MlS} {cap T : Nat} {tail : ProgHOL 64}
    (hi_lst : i ≠ lst) (hv_lst : v ≠ lst) (hv_i : v ≠ i) (hcap64 : cap < 2 ^ 64)
    (ht : Cost σ guestCtx tail T) :
    Inv.CostP σ guestCtx (CountAtMost lst cap)
      (.seq (.while (.cmp .lower (lv i) (.rfield 1 (lv lst)))
        (.decCall v .one (nm "tx_fixed_bytes") [.rfield 0 (lv lst), lv i, cw 32]
          (.seq (callD (nm "memcpy") [.op .add [lv buf, .panop .mul [lv i, cw 32]], lv v, cw 32])
            (.assign .local i (.op .add [lv i, cw 1]))))) tail)
      (cap * (bFixedIterCont + 1) + bFixedIterExit + 1 + T) := by
  let body : ProgHOL 64 :=
    .decCall v .one (nm "tx_fixed_bytes") [.rfield 0 (lv lst), lv i, cw 32]
      (.seq (callD (nm "memcpy") [.op .add [lv buf, .panop .mul [lv i, cw 32]], lv v, cw 32])
        (.assign .local i (.op .add [lv i, cw 1])))
  let InvI : State σ → Prop := fun s => CountAtMost lst cap s ∧
    ∃ iv : BitVec 64, s.locals.lookup i = some (.val (.word iv))
  let mu : State σ → Nat := fun s =>
    match s.locals.lookup lst, s.locals.lookup i with
    | some (.rStruct [_, .val (.word n)]), some (.val (.word iv)) => n.toNat - iv.toNat
    | _, _ => 0
  have hmc : Inv.CostP σ guestCtx (fun _ => True)
      (.seq (callD (nm "memcpy") [.op .add [lv buf, .panop .mul [lv i, cw 32]], lv v, cw 32])
        (.assign .local i (.op .add [lv i, cw 1])))
      (1 + InitECandidate.Solver.Copy.Tiny.splitCopy 32 + 0) := by
    refine Inv.costP_seq (R := fun _ => True)
      (Inv.costP_callD (InitECandidate.Solver.Copy.Tiny.memcpy_split (σ := σ) (X := guestCtx) (M := 32) (by decide) guestCtx_code) ?_)
      (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_assign _ _ _))
    intro s _ _ vs' hvs' _
    obtain ⟨a0, r0, rfl, -, h1⟩ := evs_cons_inv hvs'
    obtain ⟨a1, r1, rfl, -, h2⟩ := evs_cons_inv h1
    obtain ⟨a2, r2, rfl, e2, -⟩ := evs_cons_inv h2
    rw [ev_cw] at e2; cases e2
    exact ⟨BitVec.ofNat 64 32, rfl, by decide⟩
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost ht)
  -- `i` may not be in `CountAtMost` alone, wait: if `i` isn't bound then `CondTrue` is false!
  refine Inv.CostP.pre (P := CountAtMost lst cap) ?_ (fun _ _ h => h)
  refine costP_while_early_exit mu cap bFixedIterCont bFixedIterExit
    (fun _ h => h) (fun _ => rfl) ?_ ?_
  · intro s ⟨arr, n, hlst, hle⟩ hc
    obtain ⟨w, hw, hw0⟩ := hc
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
    have hi' : s.locals.lookup i = some (.val (.word x)) := hx
    simp only [mu, hlst, hi']; omega
  · intro s hs ⟨arr, n, hlst, hle⟩ hc hgood
    obtain ⟨w, hw, hw0⟩ := hc
    obtain ⟨iv, n', hiv, hn', hlt⟩ := cmp_true hw hw0
    have hi_lk : s.locals.lookup i = some (.val (.word iv)) := hiv
    have hrf : ev s (.rfield 1 (lv lst)) = some (.val (.word n)) :=
      ev_rfield (show ev s (lv lst) = some (.rStruct [arr, .val (.word n)]) from hlst) 1
    rw [hrf] at hn'; cases hn'
    have hiv_lt : iv.toNat < n.toNat := by
      simp only [wordCmpHOL, decide_eq_true_eq, BitVec.lt_def] at hlt; exact hlt
    -- Unfold `body` (`decCall tx_fixed_bytes`)
    revert hgood
    show Good (evaluateHOLFiniteState s (.decCall v .one (nm "tx_fixed_bytes") _ _)).1 → _
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.decCall v .one (nm "tx_fixed_bytes") _ _)]
    dsimp only
    split
    · intro _; exact ⟨(fun h => by rcases h with h | h <;> cases h), (fun _ => by dsimp only; omega)⟩
    · rename_i vs' hevs
      rw [hs.1]
      split
      · intro _; exact ⟨(fun h => by rcases h with h | h <;> cases h), (fun _ => by dsimp only; omega)⟩
      · rename_i bdy cl rs' hlkX
        split
        · intro hg; exact absurd rfl hg.1
        · rename_i hclk0
          set st0 := callEntryStateHOLFinite s cl with hst0
          have hst0_ctx : InCtx st0 guestCtx := hs
          have hst0_clk : st0.clock + 1 = s.clock := by
            simp only [hst0, callEntryStateHOLFinite]; omega
          cases hb : evaluateHOLFiniteState st0 bdy with
          | mk rb st1 =>
            dsimp only
            cases rb with
            | none =>
              intro hg
              have hc1 := tx_fixed_bytes_costR _ _ _ _ hlkX st0 hst0_ctx rfl (by rw [hb]; simp [Good])
              rw [hb] at hc1; dsimp only at hc1
              exact ⟨(fun h => by rcases h with h | h <;> cases h), (fun _ => by unfold bFixedIterExit; dsimp only; omega)⟩
            | some r =>
              cases r with
              | returned rv =>
                dsimp only; split
                · rename_i hsh
                  intro hg
                  have hc1 := tx_fixed_bytes_costR _ _ _ _ hlkX st0 hst0_ctx rfl (by rw [hb]; simp [Good])
                  rw [hb] at hc1; dsimp only at hc1
                  set u1 := setVarHOLFinite v rv { st1 with locals := s.locals }
                  have hu1_ctx : InCtx u1 guestCtx := by
                    have := inCtx_eval hst0_ctx bdy; rw [hb] at this; exact this
                  have hc2 := hmc u1 hu1_ctx trivial hg
                  have hcont_le : bFixedIterCont ≤ bFixedIterExit := by decide
                  let pCont : ProgHOL 64 := .seq (callD (nm "memcpy") [.op .add [lv buf, .panop .mul [lv i, cw 32]], lv v, cw 32])
                    (.assign .local i (.op .add [lv i, cw 1]))
                  have hc_exit : s.clock ≤ (evaluateHOLFiniteState u1 pCont).2.clock + bFixedIterCont := by
                    change u1.clock ≤ (evaluateHOLFiniteState u1 pCont).2.clock + _ at hc2
                    simp only [u1, setVarHOLFinite] at hc2 ⊢
                    unfold bFixedIterCont; omega
                  refine ⟨fun hex => ?_, fun _ => by simp only [u1, setVarHOLFinite, pCont] at hc_exit ⊢; omega⟩
                  refine ⟨by simp only [u1, setVarHOLFinite, pCont] at hc_exit ⊢; exact hc_exit, ?_, ?_⟩
                  · -- `CountAtMost lst cap` preserved!
                    have hlst1 : u1.locals.lookup lst = some (.rStruct [arr, .val (.word n)]) := by
                      rw [lk_set_ne _ _ hv_lst]; exact hlst
                    have hkeeps : Keeps σ lst pCont :=
                      keepsB_sound lst pCont (by simp [pCont, keepsB, callD, hi_lst])
                    have hlex : LoopExit (evaluateHOLFiniteState u1 pCont).1 := by
                      rcases hex with h | h
                      · exact Or.inl h
                      · exact Or.inr (Or.inl h)
                    have hlst2 : (evaluateHOLFiniteState u1 pCont).2.locals.lookup lst = some (.rStruct [arr, .val (.word n)]) :=
                      (hkeeps u1 hlex).trans hlst1
                    refine ⟨arr, n, ?_, hle⟩
                    dsimp only; rw [lookup_resVarEq_ne _ _ hv_lst]; exact hlst2
                  · -- `mu` decreases because `i` stepped by `+ 1`!
                    have hlst1 : u1.locals.lookup lst = some (.rStruct [arr, .val (.word n)]) := by
                      rw [lk_set_ne _ _ hv_lst]; exact hlst
                    have hi1 : u1.locals.lookup i = some (.val (.word iv)) := by
                      rw [lk_set_ne _ _ hv_i]; exact hi_lk
                    have hkeeps : Keeps σ lst pCont :=
                      keepsB_sound lst pCont (by simp [pCont, keepsB, callD, hi_lst])
                    have hlex : LoopExit (evaluateHOLFiniteState u1 pCont).1 := by
                      rcases hex with h | h
                      · exact Or.inl h
                      · exact Or.inr (Or.inl h)
                    have hlst2 : (evaluateHOLFiniteState u1 pCont).2.locals.lookup lst = some (.rStruct [arr, .val (.word n)]) :=
                      (hkeeps u1 hlex).trans hlst1
                    have hsteps : Steps σ i (fun w => w + 1) pCont :=
                      stepsB_sound i true pCont (by simp [pCont, stepsB, keepsB, noContB, callD, isStepExp, lv, cw])
                    have hi2 : (evaluateHOLFiniteState u1 pCont).2.locals.lookup i = some (.val (.word (iv + 1))) :=
                      hsteps u1 iv hi1 hex
                    have hlst3 : ((evaluateHOLFiniteState u1 pCont).2.locals.resVarEq (v, s.locals.lookup v)).lookup lst =
                        some (.rStruct [arr, .val (.word n)]) := by
                      rw [lookup_resVarEq_ne _ _ hv_lst]; exact hlst2
                    have hi3 : ((evaluateHOLFiniteState u1 pCont).2.locals.resVarEq (v, s.locals.lookup v)).lookup i =
                        some (.val (.word (iv + 1))) := by
                      rw [lookup_resVarEq_ne _ _ hv_i]; exact hi2
                    have hiv1 : (iv + 1).toNat = iv.toNat + 1 := by
                      have h1 : (1 : BitVec 64).toNat = 1 := rfl
                      rw [BitVec.toNat_add, h1]; omega
                    have hmu_eq : ∀ u : State σ, mu u =
                        match u.locals.lookup lst, u.locals.lookup i with
                        | some (.rStruct [_, .val (.word n)]), some (.val (.word iv)) => n.toNat - iv.toNat
                        | _, _ => 0 := fun _ => rfl
                    rw [hmu_eq, hmu_eq]
                    change (match ((u1.evaluateHOLFiniteState pCont).2.locals.resVarEq (v, s.locals.lookup v)).lookup lst,
                        ((u1.evaluateHOLFiniteState pCont).2.locals.resVarEq (v, s.locals.lookup v)).lookup i with
                      | some (.rStruct [_, .val (.word n)]), some (.val (.word iv)) => n.toNat - iv.toNat
                      | _, _ => 0) < _
                    rw [hlst3, hi3, hlst, hi_lk]; dsimp only; rw [hiv1]
                    exact Nat.sub_lt_sub_left hiv_lt (Nat.lt_succ_self _)
                · intro hg
                  have hc1 := tx_fixed_bytes_costR _ _ _ _ hlkX st0 hst0_ctx rfl (by rw [hb]; simp [Good])
                  rw [hb] at hc1; dsimp only at hc1
                  have hle : bTxfNorm ≤ bTxfExit := by unfold bTxfNorm bTxfExit bRiStrU bRiUncond; omega
                  exact ⟨(fun h => by rcases h with h | h <;> cases h), (fun _ => by unfold bFixedIterExit; dsimp only; omega)⟩
              | «break» | «continue» | error =>
                dsimp only; intro hg; exact absurd rfl hg.2
              | timeOut =>
                dsimp only; intro hg; exact absurd rfl hg.1
              | exception e ev' =>
                dsimp only; intro hg
                have hc1 := tx_fixed_bytes_costR _ _ _ _ hlkX st0 hst0_ctx rfl (by rw [hb]; exact hg)
                rw [hb] at hc1; dsimp only at hc1
                exact ⟨(fun h => by rcases h with h | h <;> cases h), (fun _ => by simp only [emptyLocalsHOLFinite]; unfold bFixedIterExit; omega)⟩
              | finalFfi e =>
                dsimp only; intro hg
                have hc1 := tx_fixed_bytes_costR _ _ _ _ hlkX st0 hst0_ctx rfl (by rw [hb]; exact hg)
                rw [hb] at hc1; dsimp only at hc1
                exact ⟨(fun h => by rcases h with h | h <;> cases h), (fun _ => by simp only [emptyLocalsHOLFinite]; unfold bFixedIterExit; omega)⟩

/-! ## 5. Bounded `tx_scalar_word` (`≤ 8` loop iterations instead of `2^64`) -/

private def tswLoopBody : ProgHOL 64 :=
  .seq (.assign .local (nm "v") (.op .or [.shift .lsl (lv (nm "v")) (cw 8),
      .loadByte (.op .add [.rfield 0 (lv (nm "f")), lv (nm "j")])]))
    (.assign .local (nm "j") (.op .add [lv (nm "j"), cw 1]))

private def tswBody : ProgHOL 64 :=
  .decCall (nm "f") (.comb [.one, .one]) (nm "tx_scalar_item") [lv (nm "arr"), lv (nm "i"), lv (nm "maxb")]
    (.seq (.ite (.cmp .lower (cw 8) (.rfield 1 (lv (nm "f")))) (.raise (nm "TxErr") (lv (nm "envcode"))) .skip)
      (.dec (nm "v") .one (cw 0)
        (.dec (nm "j") .one (cw 0)
          (.seq (.while (.cmp .lower (lv (nm "j")) (.rfield 1 (lv (nm "f")))) tswLoopBody)
            (.return (lv (nm "v")))))))

private def tswParams : List (MlS × ShapeHOL) :=
  [(nm "arr", .one), (nm "i", .one), (nm "maxb", .one), (nm "envcode", .one)]

private theorem code_tx_scalar_word :
    guestCode (nm "tx_scalar_word") = some (tswParams, tswBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_tx_scalar_word = (nm "tx_scalar_word", tswParams, tswBody, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 298) (by decide)) ⟨_, rfl⟩ h

def bTxScalarItem : Nat := 715414032567
def bTxScalarWordFast : Nat := 1 + bTxScalarItem + (0 + ((8 + 1) * (0 + 1) + 0))

theorem tx_scalar_word_cost_fast : CalleeCost σ guestCtx (nm "tx_scalar_word") bTxScalarWordFast := by
  have hsi : CalleeCost σ guestCtx (nm "tx_scalar_item") bTxScalarItem :=
    (show FastRlpOrd.bTxScalarItemOrd = bTxScalarItem by decide) ▸
      FastRlpOrd.tx_scalar_item_ord
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -⟩ := InitECandidate.Solver.MemSafe.lookupCode_gen code_tx_scalar_word hl
  apply Inv.cost_of_costP_true
  unfold tswBody bTxScalarWordFast
  refine InitECandidate.Solver.Band.costP_decCall (Pre := fun _ _ => True)
    (Inv.calleeCostP_of_calleeCost hsi) (fun _ _ _ _ _ _ => trivial) (funSpec_true _) ?_
  intro s _ _ _ _ _ vf st _ _ hsh
  obtain ⟨ws, hws, rfl⟩ := eq_wv_of_shapeEq' (k := 2) hsh
  match ws, hws with
  | [f0, f1], _ =>
  let s1 := setVarHOLFinite (nm "f") (wv [f0, f1]) { st with locals := s.locals }
  have hf1 : s1.locals.lookup (nm "f") = some (wv [f0, f1]) := lk_set_self _ _ _
  refine Inv.costP_seq (R := fun t => t = s1 ∧ f1.toNat ≤ 8)
    (Inv.costP_of_cost ((cost_ite (cost_raise _ _) cost_skip).mono (by omega))) ?_ ?_
  · refine hoare_ite hoare_raise
      (hoare_skip fun t _ ⟨ht, hc0⟩ _ => ?_)
    subst ht
    obtain ⟨a, b, ha, hb, hab⟩ := cmp_false hc0
    rw [ev_cw] at ha; rw [ev_rfield (show ev s1 (lv (nm "f")) = some (wv [f0, f1]) from hf1) 1] at hb
    cases ha; cases hb
    simp only [wordCmpHOL, decide_eq_false_iff_not, BitVec.lt_def, BitVec.toNat_ofNat] at hab
    exact ⟨rfl, by omega⟩
  · refine Inv.costP_dec fun t _ ⟨ht, hf8⟩ _ _ _ => ?_
    subst ht
    refine Inv.costP_dec fun t1 _ ht1 _ _ _ => ?_
    subst ht1
    refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))
    have hbody : Cost σ guestCtx tswLoopBody 0 := by
      unfold tswLoopBody; exact (cost_seq (cost_assign _ _ _) (cost_assign _ _ _)).mono (by omega)
    refine Inv.CostP.pre
      (BmiUnsignedCap.costP_while_inc_bounded (i := nm "j") (C := 8)
        (I := fun u => u.locals.lookup (nm "f") = some (wv [f0, f1]))
        (fun u hu => ⟨f1, ev_rfield (show ev u (lv (nm "f")) = some (wv [f0, f1]) from hu) 1, hf8⟩)
        (fun _ h => h) (Inv.costP_of_cost hbody)
        (fun u _ ⟨hu, _⟩ _ hr => (keepsB_sound _ _ (by decide) u (Or.inl hr)).trans hu)
        (noContB_sound _ (by decide)) (stepsB_sound _ true _ (by decide))) ?_
    rintro u _ rfl
    rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hf1

#eval ("bFixedIterCont", bFixedIterCont)
#eval ("bFixedIterExit", bFixedIterExit)
#eval ("bTxScalarWordFast", bTxScalarWordFast)
#print axioms fixedBytesLoop_cost
#print axioms tx_scalar_word_cost_fast

end PayloadDecoder
