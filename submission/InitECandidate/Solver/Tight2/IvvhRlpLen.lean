import InitECandidate.Solver.Rlp.TwFast16
import InitECandidate.Solver.MemSafe.Rec.TxTile
import InitECandidate.Solver.MemSafe.Rec.TxItem
import InitECandidate.Solver.PayloadDecoder.FastRlpOrd
import InitECandidate.Solver.PayloadDecoder.AuthAccFast

/-!
# Cut #4 (Part 1) — Length-linear RLP cost bounds & weighted split-exit while rule

1. **`costP_while_weighted_split`**: weighted potential while-loop rule with split continuing vs
   exiting body cost (`CostR (fun t => t = s) body B_step E_exit`), charging `Φ s + E_exit + 1`
   so early-exit exceptions are paid at most once across the entire loop.
2. **Length-linear RLP callees** (for any `M : Nat`):
   - `lc_callee_len M`: `rlp_list_count(P, L)` with `L ≤ M` costs `23 * M + 22`.
   - `ri_callee_len M`: `rlp_item(P, L)` with `L ≤ M` costs `23 * M + 45`.
   - `ls_callee_len M`: `rlp_list_to_slices(P, L)` under `SlPre ∧ L ≤ M` costs `36 * M + 39`.
   - `tx_list_item_len M`: `tx_list_item(arr, i)` with `slotL M arr i ≤ M` costs `23 * M + 46`.
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 1000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Tight2
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Rlp InitECandidate.Solver.Rlp.LcFast InitECandidate.Solver.Rlp.HdrFast
open InitECandidate.Solver.Rlp.TwFast16
open InitECandidate.Solver.Spec.Mpt.Dec
open InitECandidate.Solver.Spec.Mpt.Leaves
open InitECandidate.Solver.MemSafe (ptrsOf Ptrs heapBase heapEnd)
open InitECandidate.Solver.MemSafe.Rec
open PayloadDecoder.AuthAccFast

variable {σ : Type}

/-! ## 1. Split-exit weighted while-loop rule -/

theorem costP_while_weighted_split_aux {I : State σ → Prop} {c : ExpHOL 64} {body : ProgHOL 64}
    (Φ : State σ → Nat) (E_exit : Nat)
    (hnb : ∀ s : State σ, (evaluateHOLFiniteState s body).1 ≠ some .break)
    (hclk : ∀ s, I s → I (decClockHOLFinite s)) (hΦclk : ∀ s, Φ (decClockHOLFinite s) = Φ s)
    (hstep : ∀ s, InCtx s guestCtx → I s → CondTrue s c → ∃ B_step,
      CostR (fun t => t = s) body B_step E_exit ∧
      Hoare σ guestCtx (fun t => t = s) body (fun r t => IsCont r →
        I t ∧ Φ t + (B_step + 1) ≤ Φ s)) :
    ∀ n (s : State σ), InCtx s guestCtx → I s → Φ s < n →
      Good (evaluateHOLFiniteState s (.while c body)).1 →
      s.clock ≤ (evaluateHOLFiniteState s (.while c body)).2.clock + (Φ s + E_exit + 1) := by
  suffices hmain : ∀ n (s : State σ) r t,
      evaluateHOLFiniteState s (.while c body) = (r, t) →
      InCtx s guestCtx → I s → Φ s < n → Good r →
      s.clock ≤ t.clock + (Φ s + E_exit + 1) by
    intro n s hs hi hΦ hg
    exact hmain n s _ _ rfl hs hi hΦ hg
  intro n
  induction n with
  | zero => intro s _ _ _ _ _ h; omega
  | succ n ih =>
    intro s r t hev hs hi hΦ hg
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.while c body)] at hev
    dsimp only at hev
    split at hev
    · rename_i v hv
      split at hev
      · rename_i hnz
        split at hev
        · rename_i hclk0
          cases hev; exact absurd rfl hg.1
        · rename_i hclk_pos
          set s1 := decClockHOLFinite s with hs1
          have hs1_ctx : InCtx s1 guestCtx := hs
          have hI1 : I s1 := hclk s hi
          have hΦ1 : Φ s1 = Φ s := hΦclk s
          have hcond : CondTrue s1 c := Inv.condTrue_decClock.mpr ⟨v, hv, hnz⟩
          obtain ⟨B_step, hCostR, hHoare⟩ := hstep s1 hs1_ctx hI1 hcond
          cases hb : evaluateHOLFiniteState s1 body with
          | mk rb u =>
            rw [hb] at hev
            have hu_ctx : InCtx u guestCtx := by have := inCtx_eval hs1_ctx body; rwa [hb] at this
            cases rb with
            | none =>
              have hgb : Good (evaluateHOLFiniteState s1 body).1 := by rw [hb]; simp [Good]
              have hcb := (hCostR s1 hs1_ctx rfl hgb).1 (Or.inl (by rw [hb]))
              rw [hb] at hcb; dsimp only at hcb
              have hpost := hHoare s1 hs1_ctx rfl (by rw [hb]; trivial) (Or.inl (by rw [hb]))
              rw [hb] at hpost; dsimp only at hpost
              have hih := ih u r t hev hu_ctx hpost.1 (by omega) hg
              have hclk1 : s1.clock + 1 = s.clock := by simp only [hs1, decClockHOLFinite]; omega
              omega
            | some res =>
              cases res with
              | «continue» =>
                have hgb : Good (evaluateHOLFiniteState s1 body).1 := by rw [hb]; simp [Good]
                have hcb := (hCostR s1 hs1_ctx rfl hgb).1 (Or.inr (by rw [hb]))
                rw [hb] at hcb; dsimp only at hcb
                have hpost := hHoare s1 hs1_ctx rfl (by rw [hb]; trivial) (Or.inr (by rw [hb]))
                rw [hb] at hpost; dsimp only at hpost
                have hih := ih u r t hev hu_ctx hpost.1 (by omega) hg
                have hclk1 : s1.clock + 1 = s.clock := by simp only [hs1, decClockHOLFinite]; omega
                omega
              | «break» =>
                exact absurd (by rw [hb]) (hnb s1)
              | returned _ | exception _ _ | finalFfi _ =>
                cases hev
                have hgb : Good (evaluateHOLFiniteState s1 body).1 := by rw [hb]; exact hg
                have hnc : ¬ IsCont (evaluateHOLFiniteState s1 body).1 := by
                  rw [hb]; rintro (h | h) <;> cases h
                have hcb := (hCostR s1 hs1_ctx rfl hgb).2 hnc
                rw [hb] at hcb; dsimp only at hcb
                have hclk1 : s1.clock + 1 = s.clock := by simp only [hs1, decClockHOLFinite]; omega
                dsimp only; omega
              | timeOut =>
                cases hev; exact absurd rfl hg.1
              | error =>
                cases hev; exact absurd rfl hg.2
      · cases hev; omega
    · cases hev; omega

theorem costP_while_weighted_split {I : State σ → Prop} {c : ExpHOL 64} {body : ProgHOL 64}
    (Φ : State σ → Nat) (Phi0 E_exit : Nat)
    (hnb : ∀ s : State σ, (evaluateHOLFiniteState s body).1 ≠ some .break)
    (hclk : ∀ s, I s → I (decClockHOLFinite s)) (hΦclk : ∀ s, Φ (decClockHOLFinite s) = Φ s)
    (hΦ0 : ∀ s, I s → Φ s ≤ Phi0)
    (hstep : ∀ s, InCtx s guestCtx → I s → CondTrue s c → ∃ B_step,
      CostR (fun t => t = s) body B_step E_exit ∧
      Hoare σ guestCtx (fun t => t = s) body (fun r t => IsCont r →
        I t ∧ Φ t + (B_step + 1) ≤ Φ s)) :
    Inv.CostP σ guestCtx I (.while c body) (Phi0 + E_exit + 1) := by
  intro s hs hi hg
  have h1 := costP_while_weighted_split_aux Φ E_exit hnb hclk hΦclk hstep (Φ s + 1) s hs hi
    (Nat.lt_succ_self _) hg
  have h2 := hΦ0 s hi
  omega

/-! ## 2. Length-linear `rlp_list_count`, `rlp_item`, `rlp_list_to_slices`, `tx_list_item` -/

def LenLe (M : Nat) (vs : List (ValueHOL 64)) (_ : State σ) : Prop :=
  ∃ P L : BitVec 64, vs = [.val (.word P), .val (.word L)] ∧ L.toNat ≤ M

def lcPriceLen (M : Nat) : Nat := (rviW + 1 + 1) * M + 21 + 1

theorem lc_callee_len (M : Nat) :
    Inv.CalleeCostP σ guestCtx (nm "rlp_list_count") (LenLe M) (lcPriceLen M) := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, rfl, -, -, hA, hB⟩ := lookupCode_two code_rlp_list_count (by decide) hl
  unfold countBody lcPriceLen
  refine Inv.costP_dec fun s _ ⟨hloc, P, L, hvs, hL⟩ v hv _ => ?_
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl⟩ := hvs
  rw [ev_cw] at hv; cases hv
  refine Inv.costP_dec fun s' _ hs' v hv _ => ?_
  subst hs'
  rw [ev_cw] at hv; cases hv
  refine Inv.costP_seq (Bb := 0) (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_return _))
  intro t ht hteq hgood
  subst hteq
  set s0 := setVarHOLFinite (nm "off") (.val (.word (BitVec.ofNat 64 0)))
    (setVarHOLFinite (nm "count") (.val (.word (BitVec.ofNat 64 0))) s)
  have hI : LcI s0 := by
    refine ⟨⟨BitVec.ofNat 64 0, lk_set_self _ _ _, by simp⟩, BitVec.ofNat 64 0, ?_⟩
    rw [lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
  have hPhi : lcPhi guestCtx.memaddrs s0 ≤ M := by
    unfold lcPhi
    have hlen : s0.locals.lookup (nm "len") = some (.val (.word L)) := by
      rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), hloc]; exact hB
    rw [wl_of hlen, wl_of (lk_set_self _ _ _)]
    have := cnt_le_n guestCtx.memaddrs (wl s0 (nm "p") + BitVec.ofNat 64 0)
      (L.toNat - (BitVec.ofNat 64 0).toNat)
    have h0 : (BitVec.ofNat 64 0).toNat = 0 := rfl
    omega
  have haux := costP_while_pot_split_aux (X := guestCtx) (I := LcI) (c := countCond) (body := countLoopBody)
    (lcPhi guestCtx.memaddrs) rviW 1 21 countLoopBody_noBrk (fun _ h => h) (fun _ => rfl)
    lc_step_split (lcPhi guestCtx.memaddrs s0 + 1) s0 ht hI (Nat.lt_succ_self _) hgood
  have hmul := Nat.mul_le_mul_left (rviW + 1 + 1) hPhi
  omega

private theorem cRlpFail0 : CalleeCost σ guestCtx (nm "rlp_fail") 0 :=
  InitECandidate.Solver.MemSafe.Wire.calleeCost_guest rfl

private theorem cost_failIf0 (c : ExpHOL 64) (m : Nat) : Cost σ guestCtx (failIf c m) 1 := by
  unfold failIf
  exact (cost_ite (cost_call (Bh := 0) cRlpFail0 (by intro _ _ _ _ h; cases h)) cost_skip).mono (by omega)

private theorem hoare_failIf_guard {P : State σ → Prop} {c : ExpHOL 64} {m : Nat} :
    Hoare σ guestCtx P (failIf c m) (fun r t => r = none → t = t ∧ P t ∧ ev t c = some (.val (.word 0))) := by
  have hnever : FunRet σ guestCtx (nm "rlp_fail") (fun _ _ => False) :=
    funRet_never_of fun vs body callee rs hl' => by
      rw [guestCtx_code] at hl'
      obtain ⟨rfl, -, -⟩ := lookupCode_one code_rlp_fail hl'
      exact hoare_seq (R := fun _ _ => False) hoare_raise (fun _ _ _ _ _ h => h.elim) (fun _ _ h => h.elim)
  refine hoare_post (hoare_guard hnever) fun r t _ _ ⟨hr, hP, hc⟩ _ => ⟨rfl, hP, hc⟩

def riPriceLen (M : Nat) : Nat :=
  1 + max 0 (max 2 (max Rlp.DecFastG.bRiLongStr
    (max (1 + ((1 + lcPriceLen M + 0) + 0))
      (1 + (1 + rrlP + (1 + (1 + ((1 + lcPriceLen M + 0) + 0))))))))

theorem ri_callee_len (M : Nat) :
    Inv.CalleeCostP σ guestCtx (nm "rlp_item") (LenLe M) (riPriceLen M) := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, rfl, -, -, hA, hB⟩ := lookupCode_two code_rlp_item (by decide) hl
  intro s0 hs0 ⟨hloc, P, L, hvs, hLM⟩ hg0
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl⟩ := hvs
  have hL0 : s0.locals.lookup (nm "len") = some (.val (.word L)) := by rw [hloc]; exact hB
  suffices H : Inv.CostP σ guestCtx (fun t => t.locals.lookup (nm "len") = some (.val (.word L)) ∧ L.toNat ≠ 0)
      (.dec (nm "b") .one (.loadByte (lv (nm "p")))
        (.seq (.ite (.cmp .lower (lv (nm "b")) (cw 128)) (.return (.rstruct [cw 0, lv (nm "p"), cw 1, cw 1])) .skip)
          (.seq (.ite (.cmp .notLower (cw 183) (lv (nm "b"))) riShort .skip)
            (.seq (.ite (.cmp .notLower (cw 191) (lv (nm "b")))
                (.dec (nm "ll") .one (.op .sub [lv (nm "b"), cw 183]) (riLongTail riLongStrRet)) .skip)
              (.seq (.ite (.cmp .notLower (cw 247) (lv (nm "b"))) riShortList .skip)
                (.dec (nm "ll") .one (.op .sub [lv (nm "b"), cw 247]) (riLongTail riLongListRet)))))))
      (max 0 (max 2 (max Rlp.DecFastG.bRiLongStr
        (max (1 + ((1 + lcPriceLen M + 0) + 0))
          (1 + (1 + rrlP + (1 + (1 + ((1 + lcPriceLen M + 0) + 0))))))))) by
    unfold riBody riPriceLen
    refine (Inv.costP_seq
      (P := fun t => t.locals.lookup (nm "len") = some (.val (.word L)))
      (R := fun t => t.locals.lookup (nm "len") = some (.val (.word L)) ∧ L.toNat ≠ 0)
      (Inv.costP_of_cost (cost_failIf0 _ _)) ?_ H) s0 hs0 hL0 hg0
    refine hoare_post (hoare_failIf_guard (P := fun t => t.locals.lookup (nm "len") = some (.val (.word L))))
      fun r t _ _ h hr => ?_
    obtain ⟨-, hLt, hc⟩ := h hr
    refine ⟨hLt, fun h0 => ?_⟩
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false hc
    rw [ev_lw hLt] at hx; rw [ev_cw] at hy; cases hx; cases hy
    have hLzero : L = 0#64 := BitVec.eq_of_toNat_eq (by simpa using h0)
    subst hLzero; simp [wordCmpHOL] at hxy
  refine Inv.costP_dec fun s _ ⟨hLs, hLnz⟩ v hv _ => ?_
  obtain ⟨B, rfl, hB256⟩ : ∃ B : BitVec 64, v = .val (.word B) ∧ B.toNat < 256 := by
    simp only [ev, evalHOLExact] at hv
    split at hv
    · simp only [Option.map_eq_some_iff] at hv
      obtain ⟨b, -, rfl⟩ := hv
      have hb : b.toNat < 256 := UInt8.toNat_lt b
      exact ⟨BitVec.ofNat 64 b.toNat, rfl, by rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]; exact hb⟩
    · simp at hv
  have hL1 : (setVarHOLFinite (nm "b") (.val (.word B)) s).locals.lookup (nm "len") = some (.val (.word L)) :=
    (lk_set_ne _ _ (by decide)).trans hLs
  refine Inv.CostP.pre
    (P := fun t => t.locals.lookup (nm "b") = some (.val (.word B)) ∧ t.locals.lookup (nm "len") = some (.val (.word L)) ∧ B.toNat < 256) ?_
    (fun t _ ht => by subst ht; exact ⟨lk_set_self _ _ _, hL1, hB256⟩)
  refine Rlp.HdrFast.ite_step_max (by decide) (Inv.costP_of_cost (cost_return _))
    (R := fun t => t.locals.lookup (nm "b") = some (.val (.word B)) ∧ t.locals.lookup (nm "len") = some (.val (.word L)) ∧ 128 ≤ B.toNat ∧ B.toNat < 256) ?_ ?_
  · intro t ⟨hBt, hLt, hBlt⟩ hc
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false hc
    rw [ev_lw hBt] at hx; rw [ev_cw] at hy; cases hx; cases hy
    simp only [wordCmpHOL, decide_eq_false_iff_not, BitVec.lt_def, BitVec.toNat_ofNat] at hxy
    exact ⟨hBt, hLt, by omega, hBlt⟩
  have hShort : Cost σ guestCtx riShort 2 := by
    unfold riShort
    exact (cost_dec (cost_seq (cost_failIf0 _ _) (cost_seq (cost_ite (cost_failIf0 _ _) cost_skip) (cost_return _)))).mono (by omega)
  refine Rlp.HdrFast.ite_step_max (by decide) (Inv.costP_of_cost hShort)
    (R := fun t => t.locals.lookup (nm "b") = some (.val (.word B)) ∧ t.locals.lookup (nm "len") = some (.val (.word L)) ∧ 184 ≤ B.toNat ∧ B.toNat < 256) ?_ ?_
  · intro t ⟨hBt, hLt, _, hBlt⟩ hc
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false hc
    rw [ev_cw] at hx; rw [ev_lw hBt] at hy; cases hx; cases hy
    simp only [wordCmpHOL, BitVec.lt_def, BitVec.toNat_ofNat] at hxy; simp at hxy
    exact ⟨hBt, hLt, by omega, hBlt⟩
  have hLong : ∀ {tail : ProgHOL 64} {Bt : Nat},
      Inv.CostP σ guestCtx (fun t => ∃ Nv : BitVec 64, t.locals.lookup (nm "n") = some (.val (.word Nv)) ∧ Nv.toNat ≤ M) tail Bt →
      Inv.CostP σ guestCtx
        (fun t => t.locals.lookup (nm "len") = some (.val (.word L)) ∧
          ∃ LL : BitVec 64, t.locals.lookup (nm "ll") = some (.val (.word LL)) ∧ LL.toNat ≤ 8)
        (riLongTail tail) (1 + (1 + rrlP + (1 + (1 + Bt)))) := by
    intro tail Bt htail
    unfold riLongTail
    refine Inv.costP_seq
      (R := fun t => t.locals.lookup (nm "len") = some (.val (.word L)) ∧
        ∃ LL : BitVec 64, t.locals.lookup (nm "ll") = some (.val (.word LL)) ∧ LL.toNat ≤ 8 ∧ LL.toNat ≤ L.toNat - 1)
      (Inv.costP_of_cost (cost_failIf0 _ _)) ?_ ?_
    · refine hoare_post hoare_failIf_guard fun r t _ _ h hr => ?_
      obtain ⟨-, ⟨hLt, LL, hLL, h8⟩, hc⟩ := h hr
      obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false hc
      rw [ev_sub2 (ev_lw hLt) (ev_cw _ 1)] at hx; rw [ev_lw hLL] at hy; cases hx; cases hy
      simp only [wordCmpHOL, BitVec.lt_def] at hxy
      have hsub : (L - BitVec.ofNat 64 1).toNat = L.toNat - 1 := by
        rw [BitVec.toNat_sub]; simp only [BitVec.toNat_ofNat]; omega
      rw [hsub] at hxy; simp at hxy
      exact ⟨hLt, LL, hLL, h8, by omega⟩
    refine Band.costP_decCall rrl_callee ?_ (funSpec_true _) ?_
    · intro t _ ⟨_, LL, hLL, h8, _⟩ vs' hvs' _
      obtain ⟨_, r1, rfl, -, hr1⟩ := evs_cons_inv hvs'
      obtain ⟨_, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
      rw [evs_nil] at hr2; cases hr2
      rw [ev_lw hLL] at ha2; cases ha2
      exact ⟨LL, rfl, h8⟩
    · intro t _ ⟨hLt, LL, hLL, h8, hLLle⟩ _ _ _ vN stN _ _ hshN
      obtain ⟨Nv, rfl⟩ : ∃ Nv : BitVec 64, vN = .val (.word Nv) := by
        have hs := (shapeEqHOL_eq_true _ _).mp hshN
        cases vN with
        | val x => cases x with | word w => exact ⟨w, rfl⟩
        | _ => simp [shapeOfHOLExact] at hs
      set u1 := setVarHOLFinite (nm "n") (.val (.word Nv)) { stN with locals := t.locals }
      have hLu1 : u1.locals.lookup (nm "len") = some (.val (.word L)) := (lk_set_ne _ _ (by decide)).trans hLt
      have hLLu1 : u1.locals.lookup (nm "ll") = some (.val (.word LL)) := (lk_set_ne _ _ (by decide)).trans hLL
      have hNu1 : u1.locals.lookup (nm "n") = some (.val (.word Nv)) := lk_set_self _ _ _
      refine Inv.costP_seq
        (R := fun u => u.locals.lookup (nm "len") = some (.val (.word L)) ∧
          u.locals.lookup (nm "ll") = some (.val (.word LL)) ∧
          u.locals.lookup (nm "n") = some (.val (.word Nv)))
        (Inv.costP_of_cost (cost_failIf0 _ _))
        (hoare_post hoare_failIf_guard fun r u _ _ h hr => (h hr).2.1) ?_ |>.pre
        (fun u _ hu => by subst hu; exact ⟨hLu1, hLLu1, hNu1⟩)
      refine Inv.costP_seq
        (R := fun u => ∃ Nv' : BitVec 64, u.locals.lookup (nm "n") = some (.val (.word Nv')) ∧ Nv'.toNat ≤ M)
        (Inv.costP_of_cost (cost_failIf0 _ _)) ?_ htail
      refine hoare_post hoare_failIf_guard fun r u _ _ h hr => ?_
      obtain ⟨-, ⟨hLu, hLLu, hNu⟩, hc⟩ := h hr
      obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false hc
      rw [ev_sub2 (ev_sub2 (ev_lw hLu) (ev_cw _ 1)) (ev_lw hLLu)] at hx
      rw [ev_lw hNu] at hy; cases hx; cases hy
      have hsub1 : (L - BitVec.ofNat 64 1).toNat = L.toNat - 1 := by
        rw [BitVec.toNat_sub]; simp only [BitVec.toNat_ofNat]; omega
      have hsub2 : (L - BitVec.ofNat 64 1 - LL).toNat = L.toNat - 1 - LL.toNat := by
        rw [BitVec.toNat_sub, hsub1]; omega
      simp only [wordCmpHOL, BitVec.lt_def, hsub2] at hxy; simp at hxy
      exact ⟨Nv, hNu, by omega⟩
  refine Rlp.HdrFast.ite_step_max (by decide) ?_
    (R := fun t => t.locals.lookup (nm "b") = some (.val (.word B)) ∧ t.locals.lookup (nm "len") = some (.val (.word L)) ∧ 192 ≤ B.toNat ∧ B.toNat < 256) ?_ ?_
  · refine Inv.costP_dec fun t _ ⟨⟨hBt, hLt, h184, _⟩, w, hw, hw0⟩ v hv _ => ?_
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
    rw [ev_cw] at hx; rw [ev_lw hBt] at hy; cases hx; cases hy
    simp only [wordCmpHOL, BitVec.lt_def, BitVec.toNat_ofNat] at hxy; simp at hxy
    rw [ev_sub2 (ev_lw hBt) (ev_cw _ 183)] at hv; cases hv
    refine Inv.CostP.pre (hLong (Inv.costP_of_cost (cost_return _))) fun u _ hu => ?_
    subst hu
    refine ⟨(lk_set_ne _ _ (by decide)).trans hLt, B - BitVec.ofNat 64 183, lk_set_self _ _ _, ?_⟩
    rw [BitVec.toNat_sub]; simp only [BitVec.toNat_ofNat]; omega
  · intro t ⟨hBt, hLt, _, hBlt⟩ hc
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false hc
    rw [ev_cw] at hx; rw [ev_lw hBt] at hy; cases hx; cases hy
    simp only [wordCmpHOL, BitVec.lt_def, BitVec.toNat_ofNat] at hxy; simp at hxy
    exact ⟨hBt, hLt, by omega, hBlt⟩
  have hSL : Inv.CostP σ guestCtx (fun t => t.locals.lookup (nm "len") = some (.val (.word L)) ∧
      t.locals.lookup (nm "b") = some (.val (.word B)) ∧ 192 ≤ B.toNat ∧ B.toNat ≤ 247)
      riShortList (1 + ((1 + lcPriceLen M + 0) + 0)) := by
    unfold riShortList
    refine Inv.costP_dec fun t _ ⟨hLt, hBt, h192, h247⟩ v hv _ => ?_
    rw [ev_sub2 (ev_lw hBt) (ev_cw _ 192)] at hv; cases hv
    set Nv := B - BitVec.ofNat 64 192
    refine Inv.CostP.pre (Inv.costP_seq
      (P := fun u => u.locals.lookup (nm "len") = some (.val (.word L)) ∧ u.locals.lookup (nm "n") = some (.val (.word Nv)))
      (R := fun u => u.locals.lookup (nm "n") = some (.val (.word Nv)) ∧ Nv.toNat ≤ M)
      (Inv.costP_of_cost (cost_failIf0 _ _)) ?_ ?_)
      (fun u _ hu => by subst hu; exact ⟨(lk_set_ne _ _ (by decide)).trans hLt, lk_set_self _ _ _⟩)
    · refine hoare_post (hoare_failIf_guard (P := fun u => u.locals.lookup (nm "len") = some (.val (.word L)) ∧
          u.locals.lookup (nm "n") = some (.val (.word Nv)))) fun r u _ _ h hr => ?_
      obtain ⟨-, ⟨hLu, hNu⟩, hc⟩ := h hr
      obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false hc
      rw [ev_sub2 (ev_lw hLu) (ev_cw _ 1)] at hx; rw [ev_lw hNu] at hy; cases hx; cases hy
      have hsub1 : (L - BitVec.ofNat 64 1).toNat = L.toNat - 1 := by
        rw [BitVec.toNat_sub]; simp only [BitVec.toNat_ofNat]; omega
      simp only [wordCmpHOL, BitVec.lt_def, hsub1] at hxy; simp at hxy
      exact ⟨hNu, by omega⟩
    refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
      (Inv.costP_of_cost (cost_return _))
    refine Inv.costP_callD (lc_callee_len M) ?_
    intro u _ ⟨hNu, hNM⟩ vs' hvs' _
    obtain ⟨v1, r1, rfl, h1, hr1⟩ := evs_cons_inv hvs'
    obtain ⟨v2, r2, rfl, h2, hr2⟩ := evs_cons_inv hr1
    rw [evs_nil] at hr2; cases hr2
    obtain ⟨P', rfl⟩ := Spec.ev_op_word h1
    rw [ev_lw hNu] at h2; cases h2
    exact ⟨P', Nv, rfl, hNM⟩
  refine Rlp.HdrFast.ite_step_max (by decide) ?_
    (R := fun t => t.locals.lookup (nm "b") = some (.val (.word B)) ∧ t.locals.lookup (nm "len") = some (.val (.word L)) ∧ 248 ≤ B.toNat ∧ B.toNat < 256) ?_ ?_
  · refine hSL.pre fun t _ ⟨⟨hBt, hLt, h192, _⟩, w, hw, hw0⟩ => ?_
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
    rw [ev_cw] at hx; rw [ev_lw hBt] at hy; cases hx; cases hy
    simp only [wordCmpHOL, BitVec.lt_def, BitVec.toNat_ofNat] at hxy; simp at hxy
    exact ⟨hLt, hBt, h192, by omega⟩
  · intro t ⟨hBt, hLt, _, hBlt⟩ hc
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false hc
    rw [ev_cw] at hx; rw [ev_lw hBt] at hy; cases hx; cases hy
    simp only [wordCmpHOL, BitVec.lt_def, BitVec.toNat_ofNat] at hxy; simp at hxy
    exact ⟨hBt, hLt, by omega, hBlt⟩
  refine Inv.costP_dec fun t _ ⟨hBt, hLt, h248, hBlt⟩ v hv _ => ?_
  rw [ev_sub2 (ev_lw hBt) (ev_cw _ 247)] at hv; cases hv
  have hTailList : Inv.CostP σ guestCtx
      (fun u => ∃ Nv : BitVec 64, u.locals.lookup (nm "n") = some (.val (.word Nv)) ∧ Nv.toNat ≤ M)
      riLongListRet ((1 + lcPriceLen M + 0) + 0) := by
    unfold riLongListRet
    refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))
    refine Inv.costP_callD (lc_callee_len M) ?_
    intro u _ ⟨Nv, hNu, hNM⟩ vs' hvs' _
    obtain ⟨v1, r1, rfl, h1, hr1⟩ := evs_cons_inv hvs'
    obtain ⟨v2, r2, rfl, h2, hr2⟩ := evs_cons_inv hr1
    rw [evs_nil] at hr2; cases hr2
    obtain ⟨P', rfl⟩ := Spec.ev_op_word h1
    rw [ev_lw hNu] at h2; cases h2
    exact ⟨P', Nv, rfl, hNM⟩
  refine Inv.CostP.pre (hLong hTailList) fun u _ hu => ?_
  subst hu
  refine ⟨(lk_set_ne _ _ (by decide)).trans hLt, B - BitVec.ofNat 64 247, lk_set_self _ _ _, ?_⟩
  rw [BitVec.toNat_sub]; simp only [BitVec.toNat_ofNat]; omega

/-! ## 3. Length-linear `rlp_list_to_slices` under `SlPre ∧ L ≤ M` -/

def SlPreLen (M : Nat) (vs : List (ValueHOL 64)) (s : State σ) : Prop :=
  ∃ P N : BitVec 64, vs = [.val (.word P), .val (.word N)] ∧
    heapBase ≤ P.toNat ∧ ∃ p : Ptrs, ptrsOf s = some p ∧ p.Ordered ∧ P.toNat + N.toNat ≤ p.hp ∧ N.toNat ≤ M

def lsPriceLen (M : Nat) : Nat :=
  1 + lcPriceLen M + (1 + 2 + ((M + 1) * (PayloadDecoder.FastRlpOrd.lsLBOrd + 1) + 0))

private def lsMu (C : BitVec 64) (u : State σ) : Nat :=
  match u.locals.lookup (nm "i") with
  | some (.val (.word I)) => C.toNat - I.toNat
  | _ => 0

theorem ls_callee_len (M : Nat) (hM : M ≤ Hspan) :
    Inv.CalleeCostP σ guestCtx (nm "rlp_list_to_slices") (SlPreLen M) (lsPriceLen M) := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, rfl, -, -, hA, hB⟩ := lookupCode_two code_rlp_list_to_slices (by decide) hl
  intro s0 hs0 ⟨hloc, P, N, hvs, hP, p0, hp0, hord0, hPN, hNM⟩ hg0
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl⟩ := hvs
  have hPs0 : s0.locals.lookup (nm "p") = some (.val (.word P)) := by rw [hloc]; exact hA
  have hNs0 : s0.locals.lookup (nm "len") = some (.val (.word N)) := by rw [hloc]; exact hB
  have hAlloc : CalleeCost σ guestCtx (nm "alloc") 2 :=
    CompactCostReplay.accepted (f := nm "alloc") (B := 2) (by decide_cbv)
  have hLB : Cost σ guestCtx slLoopBody PayloadDecoder.FastRlpOrd.lsLBOrd := by
    unfold slLoopBody PayloadDecoder.FastRlpOrd.lsLBOrd
    exact cost_decCall itu_callee_fast (cost_seq (cost_store _ _) (cost_seq (cost_store _ _)
      (cost_seq (cost_assign _ _ _) (cost_assign _ _ _))))
  have hStepI : Steps σ (nm "i") (· + 1#64) slLoopBody := by
    have h := stepsB_sound (σ := σ) (nm "i") true slLoopBody (by rfl)
    simpa [stepFun] using h
  have hKeepC : Keeps σ (nm "count") slLoopBody := keepsB_sound (nm "count") slLoopBody (by rfl)
  suffices H : Inv.CostP σ guestCtx (fun s => s = s0) slBody (lsPriceLen M) from H s0 hs0 rfl hg0
  unfold slBody lsPriceLen
  refine Band.costP_decCall (lc_callee_len M) ?_ (funSpec_rlp_list_count_parsed guestCtx_code) ?_
  · rintro _ _ rfl vs1 hvs1 _
    rw [evs_cons (ev_lw hPs0) (evs_cons (ev_lw hNs0) evs_nil)] at hvs1; cases hvs1
    exact ⟨P, N, rfl, hNM⟩
  · intro s _ hs vs1 hvs1 cal1 vC stC hRC _ hshC
    subst hs
    rw [evs_cons (ev_lw hPs0) (evs_cons (ev_lw hNs0) evs_nil)] at hvs1; cases hvs1
    obtain ⟨C, rfl, hpar⟩ := hRC _ rfl p0 (by rw [Spec.Mpt.ptrsOf_frame rfl]; exact hp0) hord0 P N rfl hP hPN
    have hCeq : C.toNat ≤ M := Nat.le_trans (parsed_le hpar) hNM
    refine Band.costP_decCall (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True) hAlloc)
      (fun _ _ _ _ _ _ => trivial) (funSpec_true _) ?_
    intro s1 _ hs1 _ _ _ vArr stArr _ _ _
    subst hs1
    refine Inv.costP_dec fun s2 _ hs2 vI hvI _ => ?_
    subst hs2; rw [ev_cw] at hvI; cases hvI
    refine Inv.costP_dec fun s3 _ hs3 vO hvO _ => ?_
    subst hs3; rw [ev_cw] at hvO; cases hvO
    refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
      (Inv.costP_of_cost (cost_return _))
    refine (Inv.costP_while
      (I := fun u => u.locals.lookup (nm "count") = some (.val (.word C)) ∧
        ∃ I : BitVec 64, u.locals.lookup (nm "i") = some (.val (.word I)) ∧ I.toNat ≤ C.toNat)
      (lsMu C) M (fun _ h => h) (fun _ => rfl) (Inv.costP_of_cost hLB) ?_ ?_ ?_).pre ?_
    · intro u _ ⟨⟨hCu, I, hIu, hIle⟩, w, hw, hw0⟩ _ hexit
      obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
      rw [ev_lw hIu] at hx; rw [ev_lw hCu] at hy; cases hx; cases hy
      simp only [wordCmpHOL, BitVec.lt_def] at hxy; simp at hxy
      have hEx : LoopExit (evaluateHOLFiniteState u slLoopBody).1 := by
        rcases hexit with h | h <;> simp [LoopExit, h]
      have hC1 := (hKeepC u hEx).trans hCu
      have hI1 := hStepI u I hIu hexit
      refine ⟨hC1, I + 1#64, hI1, ?_⟩
      rw [BitVec.toNat_add, BitVec.toNat_ofNat]; unfold Hspan heapEnd heapBase at hM; omega
    · intro u _ ⟨_, I, hIu, _⟩ _; simp only [lsMu, hIu]; omega
    · intro k u _ ⟨⟨hCu, I, hIu, hIle⟩, ⟨w, hw, hw0⟩, hk⟩ _ hexit
      obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
      rw [ev_lw hIu] at hx; rw [ev_lw hCu] at hy; cases hx; cases hy
      simp only [wordCmpHOL, BitVec.lt_def] at hxy; simp at hxy
      have hI1 := hStepI u I hIu hexit
      simp only [lsMu, hIu] at hk; simp only [lsMu, hI1]
      rw [BitVec.toNat_add, BitVec.toNat_ofNat]; unfold Hspan heapEnd heapBase at hM; omega
    · rintro t _ rfl
      refine ⟨?_, 0#64, (lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _), Nat.zero_le _⟩
      exact (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans
        ((lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _)))

/-! ## 4. Length-linear `tx_list_item` -/

def SlotLenLe (M : Nat) (vs : List (ValueHOL 64)) (s : State σ) : Prop :=
  ∃ arr i : BitVec 64, vs = [.val (.word arr), .val (.word i)] ∧ (slotL s.memory arr i).toNat ≤ M

def txListItemPriceLen (M : Nat) : Nat := 1 + riPriceLen M + (max 0 0 + 0)

theorem tx_list_item_len (M : Nat) :
    Inv.CalleeCostP σ guestCtx (nm "tx_list_item") (SlotLenLe M) (txListItemPriceLen M) := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, rfl, -, -, hA, hB⟩ := lookupCode_two code_tx_list_item (by decide) hl
  intro s0 hs0 ⟨hloc, arr, i, hvs, hM⟩ hg0
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl⟩ := hvs
  have hA0 : s0.locals.lookup (nm "arr") = some (.val (.word arr)) := by rw [hloc]; exact hA
  have hI0 : s0.locals.lookup (nm "i") = some (.val (.word i)) := by rw [hloc]; exact hB
  unfold MemSafe.Rec.tlBody slotCall txListItemPriceLen
  refine Band.costP_decCall (ri_callee_len M) ?_ (funSpec_true _) ?_ s0 hs0 rfl hg0
  · rintro _ _ rfl vs1 hvs1 _
    obtain ⟨v1, v2, rfl, h1, h2⟩ := evs_two_inv' hvs1
    rw [ev_slotP hA0 hI0 h1, ev_slotL hA0 hI0 h2]
    exact ⟨slotP s0.memory arr i, slotL s0.memory arr i, rfl, hM⟩
  · intro _ _ _ _ _ _ _ _ _ _ _
    exact Inv.costP_of_cost (cost_seq (cost_ite (cost_raise _ _) cost_skip) (cost_return _))

end InitECandidate.Solver.Tight2
