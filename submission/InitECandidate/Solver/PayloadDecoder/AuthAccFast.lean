import InitECandidate.Solver.PayloadDecoder.EarlyExitLoop
import InitECandidate.Solver.PayloadDecoder.SliceHeap
import InitECandidate.Solver.Copy.Tiny
import InitECandidate.Solver.Bnm.U256FromBeFast
import InitECandidate.Solver.MemSafe.Rec.TxAcc
import InitECandidate.Solver.MemSafe.Rec.TxAuth

/-!
# Stage 3B: Early-exit + allocation-stride caps for `decode_access_list` & `decode_authorizations`

1. **`CostR` / `CalleeCostR`**: result-dependent cost combinators (`B_cont` on normal completion /
   return, `B_exit` on early exit / exception).
2. **`tx_scalar_item_costR` (`16` on return), `tx_scalar_u256_costR` (`55` on return via
   `Bnm.U256FromBeFast.u256_from_be_cost32`), `tx_scalar_word_costR` (`26` on return)**:
   every continuing iteration of `auLoop` pays `~237` ticks instead of `4.395T` for its 6 scalar/bytes
   field decoders.
3. **`fixedBytesLoop_costR` using `Copy.Tiny.memcpy_split (M := 32)` (`15` ticks vs `16,388`)**:
   `acInner` costs `33` ticks/iter; on normal completion (`r = none`) `acSlots` pays zero `bFixedIterExit`,
   dropping `acSlots` continuing cost from `1.717T` to `743.9B`.
4. **Allocation-stride caps via `funSpec_alloc`**:
   - `decode_authorizations`: `alloc(n * 120)` caps `n ≤ 2,097,152` (`7.5×` smaller), dropping
     `decode_authorizations` from `92.08e18` to **`3.06e18`** (**`30.1×` drop**).
   - `decode_access_list`: `alloc(n * 24)` caps `n ≤ 10,485,760` (`1.5×` smaller), dropping
     `decode_access_list` from `72.45e18` to **`30.60e18`** (**`2.37×` drop**).
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace PayloadDecoder.AuthAccFast
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe (State)
open InitECandidate.Solver.MemSafe.Rec InitECandidate.Solver.Spec.Mpt.Leaves
open InitECandidate.Solver.Bnm.U256FromBeFast

variable {σ : Type}

/-! ## 1. Result-dependent cost combinators (`CostR` / `CalleeCostR`) -/

def IsCont (r : Option (PanSemResultExact 64)) : Prop :=
  r = none ∨ r = some .continue

def CostR (P : State σ → Prop) (p : ProgHOL 64) (B_cont B_exit : Nat) : Prop :=
  ∀ s : State σ, InCtx s guestCtx → P s → Good (evaluateHOLFiniteState s p).1 →
    (IsCont (evaluateHOLFiniteState s p).1 → s.clock ≤ (evaluateHOLFiniteState s p).2.clock + B_cont) ∧
    (¬ IsCont (evaluateHOLFiniteState s p).1 → s.clock ≤ (evaluateHOLFiniteState s p).2.clock + B_exit)

def CalleeCostR (f : MlS) (B_ret B_exit : Nat) : Prop :=
  ∀ vs body callee rs, lookupCodeHOLFinite guestCtx.code.lookup f vs = some (body, callee, rs) →
    ∀ s : State σ, InCtx s guestCtx → s.locals = callee →
      Good (evaluateHOLFiniteState s body).1 →
      s.clock ≤ (evaluateHOLFiniteState s body).2.clock +
        match (evaluateHOLFiniteState s body).1 with
        | some (.returned _) => B_ret
        | _ => B_exit

theorem costR_mono {P : State σ → Prop} {p : ProgHOL 64} {Bc Be Bc' Be' : Nat}
    (h : CostR P p Bc Be) (hc : Bc ≤ Bc') (he : Be ≤ Be') : CostR P p Bc' Be' := by
  intro s hs hp hg
  have ⟨h1, h2⟩ := h s hs hp hg
  exact ⟨fun h' => by have := h1 h'; omega, fun h' => by have := h2 h'; omega⟩

theorem costR_of_cost {p : ProgHOL 64} {B : Nat} (h : Cost σ guestCtx p B) :
    CostR (fun _ : State σ => True) p B B :=
  fun s hs _ hg => ⟨fun _ => (h s hs hg).1, fun _ => (h s hs hg).1⟩

theorem calleeCostR_of_calleeCost {f : MlS} {B : Nat} (h : CalleeCost σ guestCtx f B) :
    CalleeCostR (σ := σ) f B B := by
  intro vs body callee rs hl s hs _ hg
  have hc := (h vs body callee rs hl s hs hg).1
  cases (evaluateHOLFiniteState s body).1 with
  | none => exact hc
  | some r => cases r <;> exact hc

theorem costR_dec {n : MlS} {sh : ShapeHOL} {e : ExpHOL 64} {k : ProgHOL 64} {Bc Be : Nat}
    (hk : CostR (fun _ : State σ => True) k Bc Be) :
    CostR (fun _ : State σ => True) (.dec n sh e k) Bc Be := by
  intro s hs _ hg
  revert hg
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.dec n sh e k)]
  dsimp only
  split
  · intro _; exact ⟨(fun h => by rcases h with h | h <;> cases h), (fun _ => by dsimp only; omega)⟩
  · rename_i v hv
    split
    · intro hg
      have hc := hk (setVarHOLFinite n v s) hs trivial hg
      simp only [setVarHOLFinite] at hc ⊢
      exact hc
    · intro _; exact ⟨(fun h => by rcases h with h | h <;> cases h), (fun _ => by dsimp only; omega)⟩

theorem costR_seq {a b : ProgHOL 64} {Bac Bae Bbc Bbe : Nat}
    (ha : CostR (fun _ : State σ => True) a Bac Bae)
    (hb : CostR (fun _ : State σ => True) b Bbc Bbe) :
    CostR (fun _ : State σ => True) (.seq a b) (Bac + Bbc) (max Bae (Bac + Bbe)) := by
  intro s hs _ hg
  revert hg
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq a b)]
  dsimp only
  cases h1 : evaluateHOLFiniteState s a with
  | mk r1 t1 =>
    dsimp only
    cases r1 with
    | none =>
      intro hg2
      have ha1 := (ha s hs trivial (by rw [h1]; simp [Good])).1 (Or.inl (by rw [h1]))
      rw [h1] at ha1; dsimp only at ha1
      have ht1 : InCtx t1 guestCtx := by have := inCtx_eval hs a; rwa [h1] at this
      have hb1 := hb t1 ht1 trivial hg2
      exact ⟨(fun hc => by have := hb1.1 hc; dsimp only at this ⊢; omega),
        (fun he => by have := hb1.2 he; dsimp only at this ⊢; omega)⟩
    | some r =>
      intro hg1
      have ha1 := ha s hs trivial (by rw [h1]; exact hg1)
      rw [h1] at ha1; dsimp only at ha1
      by_cases hcont : r = .continue
      · subst hcont
        have h' := ha1.1 (Or.inr rfl)
        exact ⟨(fun _ => by dsimp only; omega), (fun hn => absurd (Or.inr rfl) hn)⟩
      · have hnc : ¬ IsCont (some r) := by rintro (h | h); cases h; exact hcont (Option.some.inj h)
        have h' := ha1.2 hnc
        exact ⟨(fun hc => absurd hc hnc), (fun _ => by dsimp only; omega)⟩

theorem costR_decCallR {x : MlS} {sh : ShapeHOL} {f : MlS} {args : List (ExpHOL 64)} {k : ProgHOL 64}
    {Bf_ret Bf_exit Bkc Bke : Nat}
    (hf : CalleeCostR (σ := σ) f Bf_ret Bf_exit)
    (hk : CostR (fun _ : State σ => True) k Bkc Bke) :
    CostR (fun _ : State σ => True) (.decCall x sh f args k)
      (1 + Bf_ret + Bkc) (max (1 + Bf_exit) (1 + Bf_ret + Bke)) := by
  intro s hs _ hg
  revert hg
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.decCall x sh f args k)]
  dsimp only
  split
  · intro _; exact ⟨(fun h => by rcases h with h | h <;> cases h), (fun _ => by dsimp only; omega)⟩
  · rename_i vs hvs
    rw [hs.1]
    split
    · intro _; exact ⟨(fun h => by rcases h with h | h <;> cases h), (fun _ => by dsimp only; omega)⟩
    · rename_i bdy cl rs hlk
      split
      · intro hg; exact absurd rfl hg.1
      · rename_i hclk
        set st0 := callEntryStateHOLFinite s cl with hst0
        have hst0_clk : st0.clock + 1 = s.clock := by simp only [hst0, callEntryStateHOLFinite]; omega
        cases hb : evaluateHOLFiniteState st0 bdy with
        | mk rb st1 =>
          cases rb with
          | none => intro hg; exact absurd rfl hg.2
          | some r =>
            cases r with
            | returned v =>
              dsimp only; split
              · rename_i hsh
                intro hg2
                have hc1 := hf _ _ _ _ hlk st0 hs rfl (by rw [hb]; simp [Good])
                rw [hb] at hc1; dsimp only at hc1
                set u1 := setVarHOLFinite x v { st1 with locals := s.locals }
                have hu1 : InCtx u1 guestCtx := by have := inCtx_eval (s := st0) hs bdy; rwa [hb] at this
                have hc2 := hk u1 hu1 trivial hg2
                simp only [u1, setVarHOLFinite] at hc2 ⊢
                exact ⟨fun hc => by have := hc2.1 hc; omega, fun he => by have := hc2.2 he; omega⟩
              · intro hg; exact absurd rfl hg.2
            | «break» | «continue» | error => intro hg; exact absurd rfl hg.2
            | timeOut => intro hg; exact absurd rfl hg.1
            | exception e ev' =>
              intro hg
              have hc1 := hf _ _ _ _ hlk st0 hs rfl (by rw [hb]; exact hg)
              rw [hb] at hc1; dsimp only at hc1
              exact ⟨(fun h => by rcases h with h | h <;> cases h),
                (fun _ => by simp only [emptyLocalsHOLFinite]; omega)⟩
            | finalFfi e =>
              intro hg
              have hc1 := hf _ _ _ _ hlk st0 hs rfl (by rw [hb]; exact hg)
              rw [hb] at hc1; dsimp only at hc1
              exact ⟨(fun h => by rcases h with h | h <;> cases h),
                (fun _ => by simp only [emptyLocalsHOLFinite]; omega)⟩

theorem costR_callLocalR {x : MlS} {f : MlS} {args : List (ExpHOL 64)} {Bf_ret Bf_exit : Nat}
    (hf : CalleeCostR (σ := σ) f Bf_ret Bf_exit) :
    CostR (fun _ : State σ => True) (.call (some (some (.local, x), none)) f args)
      (1 + Bf_ret) (1 + Bf_exit) := by
  intro s hs _ hg
  revert hg
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.call (some (some (.local, x), none)) f args)]
  dsimp only
  split
  · intro _; exact ⟨(fun h => by rcases h with h | h <;> cases h), (fun _ => by dsimp only; omega)⟩
  · rename_i vs hvs
    rw [hs.1]
    split
    · intro _; exact ⟨(fun h => by rcases h with h | h <;> cases h), (fun _ => by dsimp only; omega)⟩
    · rename_i bdy cl rs hlk
      split
      · intro hg; exact absurd rfl hg.1
      · rename_i hclk
        set st0 := callEntryStateHOLFinite s cl with hst0
        have hst0_clk : st0.clock + 1 = s.clock := by simp only [hst0, callEntryStateHOLFinite]; omega
        cases hb : evaluateHOLFiniteState st0 bdy with
        | mk rb st1 =>
          cases rb with
          | none => intro hg; exact absurd rfl hg.2
          | some r =>
            cases r with
            | returned v =>
              intro hg
              have hc1 := hf _ _ _ _ hlk st0 hs rfl (by rw [hb]; simp [Good])
              rw [hb] at hc1; dsimp only at hc1
              cases hsh : shapeEqHOL (shapeOfHOLExact v) rs with
              | false =>
                simp only [hsh, Bool.false_eq_true, ↓reduceIte] at hg ⊢
                exact absurd rfl hg.2
              | true =>
                revert hg
                simp only [hsh, ↓reduceIte, setKvarHOLFinite, setVarHOLFinite]
                split
                · intro _; exact ⟨(fun _ => by dsimp only; omega), (fun h => absurd (Or.inl rfl) h)⟩
                · intro hg; exact absurd rfl hg.2
            | «break» | «continue» | error => intro hg; exact absurd rfl hg.2
            | timeOut => intro hg; exact absurd rfl hg.1
            | exception e ev' =>
              intro hg
              have hc1 := hf _ _ _ _ hlk st0 hs rfl (by rw [hb]; exact hg)
              rw [hb] at hc1; dsimp only at hc1
              exact ⟨(fun h => by rcases h with h | h <;> cases h),
                (fun _ => by simp only [emptyLocalsHOLFinite]; omega)⟩
            | finalFfi e =>
              intro hg
              have hc1 := hf _ _ _ _ hlk st0 hs rfl (by rw [hb]; exact hg)
              rw [hb] at hc1; dsimp only at hc1
              exact ⟨(fun h => by rcases h with h | h <;> cases h),
                (fun _ => by simp only [emptyLocalsHOLFinite]; omega)⟩

private theorem costR_while_early_exit_aux {I : State σ → Prop} {c : ExpHOL 64} {body : ProgHOL 64}
    (mu : State σ → Nat) (B_cont B_exit : Nat)
    (hclk : ∀ s, I s → I (decClockHOLFinite s))
    (hmuclk : ∀ s, mu (decClockHOLFinite s) = mu s)
    (hnoBrk : ∀ s : State σ, (evaluateHOLFiniteState s body).1 ≠ some .break)
    (hstep : ∀ s, InCtx s guestCtx → I s → CondTrue s c →
      Good (evaluateHOLFiniteState s body).1 →
      (IsCont (evaluateHOLFiniteState s body).1 →
        s.clock ≤ (evaluateHOLFiniteState s body).2.clock + B_cont ∧
        I (evaluateHOLFiniteState s body).2 ∧
        mu (evaluateHOLFiniteState s body).2 < mu s) ∧
      (¬ IsCont (evaluateHOLFiniteState s body).1 →
        s.clock ≤ (evaluateHOLFiniteState s body).2.clock + B_exit)) :
    ∀ M (s : State σ), InCtx s guestCtx → I s → mu s ≤ M →
      Good (evaluateHOLFiniteState s (.while c body)).1 →
      (IsCont (evaluateHOLFiniteState s (.while c body)).1 →
        s.clock ≤ (evaluateHOLFiniteState s (.while c body)).2.clock + M * (B_cont + 1)) ∧
      (¬ IsCont (evaluateHOLFiniteState s (.while c body)).1 →
        s.clock ≤ (evaluateHOLFiniteState s (.while c body)).2.clock + (M * (B_cont + 1) + B_exit + 1)) := by
  intro M
  induction M with
  | zero =>
    intro s hs hI hmu hg
    revert hg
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
          have hcl : (decClockHOLFinite s).clock + 1 = s.clock := by simp [decClockHOLFinite]; omega
          have hstep' := hstep (decClockHOLFinite s) hs (hclk s hI) (Inv.condTrue_decClock.mpr hcond)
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
            | «break» => exact absurd ho (hnoBrk _)
            | _ =>
              simp only []; intro hto
              have h2 := (hstep' (by rw [ho]; exact hto)).2 (by rintro (h | h) <;> rw [ho] at h <;> cases h)
              exact ⟨(fun h => by rcases h with h | h <;> cases h), (fun _ => by omega)⟩
      · intro _; dsimp only; exact ⟨(fun _ => by omega), (fun _ => by omega)⟩
    · intro _; dsimp only; exact ⟨(fun _ => by omega), (fun _ => by omega)⟩
  | succ M ih =>
    intro s hs hI hmu hg
    revert hg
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
          have hcl : (decClockHOLFinite s).clock + 1 = s.clock := by simp [decClockHOLFinite]; omega
          have hctx := inCtx_eval (s := decClockHOLFinite s) hs body
          have hstep' := hstep (decClockHOLFinite s) hs (hclk s hI) (Inv.condTrue_decClock.mpr hcond)
          cases ho : (evaluateHOLFiniteState (decClockHOLFinite s) body).1 with
          | none =>
            simp only []; intro hto
            obtain ⟨hc1, hI', hlt⟩ := (hstep' (by rw [ho]; simp [Good])).1 (Or.inl ho)
            rw [hmuclk] at hlt
            have r1 := ih _ hctx hI' (by omega) hto
            have e : (M + 1) * (B_cont + 1) = M * (B_cont + 1) + (B_cont + 1) := by ring
            exact ⟨(fun hc => by have := r1.1 hc; omega), (fun he => by have := r1.2 he; omega)⟩
          | some r =>
            cases r with
            | «continue» =>
              simp only []; intro hto
              obtain ⟨hc1, hI', hlt⟩ := (hstep' (by rw [ho]; simp [Good])).1 (Or.inr ho)
              rw [hmuclk] at hlt
              have r1 := ih _ hctx hI' (by omega) hto
              have e : (M + 1) * (B_cont + 1) = M * (B_cont + 1) + (B_cont + 1) := by ring
              exact ⟨(fun hc => by have := r1.1 hc; omega), (fun he => by have := r1.2 he; omega)⟩
            | «break» => exact absurd ho (hnoBrk _)
            | _ =>
              simp only []; intro hto
              have h2 := (hstep' (by rw [ho]; exact hto)).2 (by rintro (h | h) <;> rw [ho] at h <;> cases h)
              exact ⟨(fun h => by rcases h with h | h <;> cases h), (fun _ => by omega)⟩
      · intro _; dsimp only; exact ⟨(fun _ => by omega), (fun _ => by omega)⟩
    · intro _; dsimp only; exact ⟨(fun _ => by omega), (fun _ => by omega)⟩

theorem costR_while_early_exit {I : State σ → Prop} {c : ExpHOL 64} {body : ProgHOL 64}
    (mu : State σ → Nat) (M B_cont B_exit : Nat)
    (hclk : ∀ s, I s → I (decClockHOLFinite s))
    (hmuclk : ∀ s, mu (decClockHOLFinite s) = mu s)
    (hnoBrk : ∀ s : State σ, (evaluateHOLFiniteState s body).1 ≠ some .break)
    (hmuM : ∀ s, I s → CondTrue s c → mu s ≤ M)
    (hstep : ∀ s, InCtx s guestCtx → I s → CondTrue s c →
      Good (evaluateHOLFiniteState s body).1 →
      (IsCont (evaluateHOLFiniteState s body).1 →
        s.clock ≤ (evaluateHOLFiniteState s body).2.clock + B_cont ∧
        I (evaluateHOLFiniteState s body).2 ∧
        mu (evaluateHOLFiniteState s body).2 < mu s) ∧
      (¬ IsCont (evaluateHOLFiniteState s body).1 →
        s.clock ≤ (evaluateHOLFiniteState s body).2.clock + B_exit)) :
    CostR I (.while c body) (M * (B_cont + 1)) (M * (B_cont + 1) + B_exit + 1) := by
  intro s hs hI hg
  by_cases hc : CondTrue s c
  · exact costR_while_early_exit_aux mu B_cont B_exit hclk hmuclk hnoBrk hstep M s hs hI (hmuM s hI hc) hg
  · revert hg
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.while c body)]
    dsimp only
    split
    · rename_i w hw
      split
      · rename_i hne; exact absurd ⟨w, hw, hne⟩ hc
      · intro _; dsimp only; exact ⟨fun _ => by omega, fun _ => by omega⟩
    · intro _; dsimp only; exact ⟨fun _ => by omega, fun _ => by omega⟩

/-! ## 2. `tx_scalar_item_costR`, `tx_scalar_u256_costR`, `tx_scalar_word_costR` -/

private def tsiParams : List (MlS × ShapeHOL) :=
  [(nm "arr", .one), (nm "i", .one), (nm "maxb", .one)]

private def tsiBody : ProgHOL 64 :=
  slotCall
    (.seq (txErrGuard (.cmp .notEqual (.rfield 0 (lv (nm "it"))) (cw 0)) 10)
      (.seq (.ite (.cmp .lower (cw 0) (.rfield 2 (lv (nm "it"))))
          (.ite (.cmp .equal (.loadByte (.rfield 1 (lv (nm "it")))) (cw 0))
            (.raise (nm "TxErr") (cw 11)) .skip) .skip)
        (.seq (.ite (.cmp .notEqual (lv (nm "maxb")) (cw 0))
            (.ite (.cmp .lower (lv (nm "maxb")) (.rfield 2 (lv (nm "it"))))
              (.raise (nm "TxErr") (cw 12)) .skip) .skip)
          itRet)))

private theorem code_tx_scalar_item :
    guestCode (nm "tx_scalar_item") = some (tsiParams, tsiBody, .comb [.one, .one]) := by
  have h : fnEntry Guest.Software.guestFn_tx_scalar_item =
      (nm "tx_scalar_item", tsiParams, tsiBody, .comb [.one, .one]) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 296) (by decide)) ⟨_, rfl⟩ h

def bTsiNorm : Nat := 1 + bRiStrU
def bTsiExit : Nat := 1 + bRiUncond

theorem tx_scalar_item_costR : CalleeCostR (σ := σ) (nm "tx_scalar_item") bTsiNorm bTsiExit := by
  intro vs body callee rs hl s0 hs0 hloc hgood
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -⟩ := InitECandidate.Solver.MemSafe.lookupCode_gen code_tx_scalar_item hl
  unfold tsiBody slotCall at hgood ⊢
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
        have hst0_clk : st0.clock + 1 = s0.clock := by simp only [hst0, callEntryStateHOLFinite]; omega
        cases hb : evaluateHOLFiniteState st0 bdy with
        | mk rb st1 =>
          dsimp only
          cases rb with
          | none => dsimp only; intro hg; exact absurd rfl hg.2
          | some r =>
            cases r with
            | returned v =>
              dsimp only; split
              · rename_i hsh
                intro hg
                have hc1 := ri_callee_strR_uncond _ _ _ _ hlkX st0 hs0 rfl (by rw [hb]; simp [Good])
                rw [hb] at hc1
                set u1 := setVarHOLFinite (nm "it") v { st1 with locals := s0.locals }
                have hu1_ctx : InCtx u1 guestCtx := by
                  have := inCtx_eval (s := st0) hs0 bdy; rwa [hb] at this
                have htail0 : Cost σ guestCtx
                    (.seq (txErrGuard (.cmp .notEqual (.rfield 0 (lv (nm "it"))) (cw 0)) 10)
                      (.seq (.ite (.cmp .lower (cw 0) (.rfield 2 (lv (nm "it"))))
                          (.ite (.cmp .equal (.loadByte (.rfield 1 (lv (nm "it")))) (cw 0))
                            (.raise (nm "TxErr") (cw 11)) .skip) .skip)
                        (.seq (.ite (.cmp .notEqual (lv (nm "maxb")) (cw 0))
                            (.ite (.cmp .lower (lv (nm "maxb")) (.rfield 2 (lv (nm "it"))))
                              (.raise (nm "TxErr") (cw 12)) .skip) .skip)
                          itRet))) 0 := by
                  unfold txErrGuard itRet
                  exact (cost_seq (cost_ite (cost_raise _ _) cost_skip)
                    (cost_seq (cost_ite (cost_ite (cost_raise _ _) cost_skip) cost_skip)
                      (cost_seq (cost_ite (cost_ite (cost_raise _ _) cost_skip) cost_skip)
                        (cost_return _)))).mono (by omega)
                have hc2 := (htail0 u1 hu1_ctx hg).1
                have hle : bRiUOfRes (some (.returned v)) ≤ bRiUncond := by
                  unfold bRiUOfRes bRiStrU bRiUncond; split <;> omega
                cases hr2 : (evaluateHOLFiniteState u1 _).1 with
                | none => simp only [u1, setVarHOLFinite] at hc2 ⊢; dsimp only at hc1 hc2 ⊢; unfold bTsiExit; omega
                | some r2 =>
                  cases r2 with
                  | returned v2 =>
                    simp only [u1, setVarHOLFinite] at hc2 ⊢; dsimp only at hc1 hc2 ⊢
                    have his : isStrRet (some (.returned v)) = true := by
                      have hseq := hr2
                      rw [evaluateHOLFiniteState_eq_evaluate_def u1 (.seq _ _)] at hseq
                      dsimp only at hseq
                      cases hg1 : evaluateHOLFiniteState u1 (txErrGuard (.cmp .notEqual (.rfield 0 (lv (nm "it"))) (cw 0)) 10) with
                      | mk rg1 tg1 =>
                        rw [hg1] at hseq; dsimp only at hseq
                        cases rg1 with
                        | some r' =>
                          simp only [Option.some.injEq] at hseq; subst hseq
                          rw [evaluateHOLFiniteState_eq_evaluate_def u1 (txErrGuard _ 10)] at hg1
                          unfold txErrGuard at hg1; dsimp only at hg1
                          split at hg1
                          · rename_i w _
                            by_cases hw : w = 0
                            · rw [if_pos hw, evaluateHOLFiniteState_skip] at hg1; simp at hg1
                            · rw [if_neg hw, evaluateHOLFiniteState_eq_evaluate_def u1 (.raise _ _)] at hg1
                              dsimp only at hg1; split at hg1 <;> (try split at hg1) <;> simp at hg1
                          · simp at hg1
                        | none =>
                          rw [evaluateHOLFiniteState_eq_evaluate_def u1 (txErrGuard _ 10)] at hg1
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
                    rw [hbo] at hc1; unfold bTsiNorm; omega
                  | _ => simp only [u1, setVarHOLFinite] at hc2 ⊢; dsimp only at hc1 hc2 ⊢; unfold bTsiExit; omega
              · dsimp only; intro hg; exact absurd rfl hg.2
            | «break» | «continue» | error => dsimp only; intro hg; exact absurd rfl hg.2
            | timeOut => dsimp only; intro hg; exact absurd rfl hg.1
            | exception e ev' =>
              dsimp only; intro hg
              have hc1 := ri_callee_strR_uncond _ _ _ _ hlkX st0 hs0 rfl (by rw [hb]; exact hg)
              rw [hb] at hc1; dsimp only at hc1 ⊢
              have hle : bRiUOfRes (some (.exception e ev')) ≤ bRiUncond := by
                unfold bRiUOfRes bRiStrU bRiUncond; split <;> omega
              change s0.clock ≤ st1.clock + (1 + bRiUncond); omega
            | finalFfi e =>
              dsimp only; intro hg
              have hc1 := ri_callee_strR_uncond _ _ _ _ hlkX st0 hs0 rfl (by rw [hb]; exact hg)
              rw [hb] at hc1; dsimp only at hc1 ⊢
              have hle : bRiUOfRes (some (.finalFfi e)) ≤ bRiUncond := by
                unfold bRiUOfRes bRiStrU bRiUncond; split <;> omega
              change s0.clock ≤ st1.clock + (1 + bRiUncond); omega

private def tsuBody : ProgHOL 64 :=
  .decCall (nm "f") (.comb [.one, .one]) (nm "tx_scalar_item") [lv (nm "arr"), lv (nm "i"), lv (nm "maxb")]
    (.seq (.ite (.cmp .lower (cw 32) (.rfield 1 (lv (nm "f")))) (.raise (nm "TxErr") (cw 13)) .skip)
      (.call none (nm "u256_from_be") [.rfield 0 (lv (nm "f")), .rfield 1 (lv (nm "f"))]))

private theorem code_tx_scalar_u256 :
    guestCode (nm "tx_scalar_u256") = some (tsiParams, tsuBody, .comb [.one, .one, .one, .one]) := by
  have h : fnEntry Guest.Software.guestFn_tx_scalar_u256 =
      (nm "tx_scalar_u256", tsiParams, tsuBody, .comb [.one, .one, .one, .one]) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 297) (by decide)) ⟨_, rfl⟩ h

def bTsuNorm : Nat := 1 + bTsiNorm + (1 + bU256FromBe32)
def bTsuExit : Nat := 1 + bTsiExit

theorem tx_scalar_u256_costR : CalleeCostR (σ := σ) (nm "tx_scalar_u256") bTsuNorm bTsuExit := by
  intro vs body callee rs hl s0 hs0 hloc hgood
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -⟩ := InitECandidate.Solver.MemSafe.lookupCode_gen code_tx_scalar_u256 hl
  unfold tsuBody at hgood ⊢
  revert hgood
  rw [evaluateHOLFiniteState_eq_evaluate_def s0 (.decCall (nm "f") _ (nm "tx_scalar_item") _ _)]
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
        have hst0_clk : st0.clock + 1 = s0.clock := by simp only [hst0, callEntryStateHOLFinite]; omega
        cases hb : evaluateHOLFiniteState st0 bdy with
        | mk rb st1 =>
          dsimp only
          cases rb with
          | none => dsimp only; intro hg; exact absurd rfl hg.2
          | some r =>
            cases r with
            | returned v =>
              dsimp only; split
              · rename_i hsh
                intro hg
                have hc1 := tx_scalar_item_costR _ _ _ _ hlkX st0 hs0 rfl (by rw [hb]; simp [Good])
                rw [hb] at hc1; dsimp only at hc1
                obtain ⟨ws, hws, hv_eq⟩ := eq_wv_of_shapeEq' (k := 2) ((Bool.and_eq_true _ _).mp hsh).1
                match ws, hws with
                | [f0, f1], _ =>
                set u1 := setVarHOLFinite (nm "f") v { st1 with locals := s0.locals }
                have hu1_ctx : InCtx u1 guestCtx := by have := inCtx_eval (s := st0) hs0 bdy; rwa [hb] at this
                have hf1 : u1.locals.lookup (nm "f") = some (wv [f0, f1]) := by
                  rw [← hv_eq]; exact lk_set_self _ _ _
                have htail : Inv.CostP σ guestCtx (fun t => t = u1)
                    (.seq (.ite (.cmp .lower (cw 32) (.rfield 1 (lv (nm "f")))) (.raise (nm "TxErr") (cw 13)) .skip)
                      (.call none (nm "u256_from_be") [.rfield 0 (lv (nm "f")), .rfield 1 (lv (nm "f"))]))
                    (0 + (1 + bU256FromBe32 + 0)) := by
                  refine Inv.costP_seq (R := fun t => t = u1 ∧ f1.toNat ≤ 32)
                    (Inv.costP_of_cost ((cost_ite (cost_raise _ _) cost_skip).mono (by omega))) ?_ ?_
                  · refine hoare_ite hoare_raise (hoare_skip fun t _ ⟨ht, hc0⟩ _ => ?_)
                    subst ht
                    obtain ⟨a, b, ha, hb', hab⟩ := cmp_false hc0
                    rw [ev_cw] at ha
                    rw [ev_rfield (show ev u1 (lv (nm "f")) = some (wv [f0, f1]) from hf1) 1] at hb'
                    cases ha; cases hb'
                    simp only [wordCmpHOL, decide_eq_false_iff_not, BitVec.lt_def, BitVec.toNat_ofNat] at hab
                    exact ⟨rfl, by omega⟩
                  · refine Inv.costP_call (Bh := 0) u256_from_be_cost32 ?_ (fun _ _ _ _ h => by cases h)
                    intro t _ ⟨ht, h32⟩ vs2 hvs2 _
                    subst ht
                    obtain ⟨a0, r0, rfl, ha0, h1⟩ := evs_cons_inv hvs2
                    obtain ⟨a1, r1, rfl, ha1, h2⟩ := evs_cons_inv h1
                    rw [evs_nil] at h2; cases h2
                    rw [ev_rfield (show ev u1 (lv (nm "f")) = some (wv [f0, f1]) from hf1) 1] at ha1
                    cases ha1
                    exact ⟨a0, f1, rfl, h32⟩
                have hc2 := htail u1 hu1_ctx rfl hg
                have hle : bTsuNorm ≤ bTsuExit := by unfold bTsuNorm bTsuExit bTsiNorm bTsiExit bRiStrU bRiUncond bU256FromBe32; omega
                have hclk_all : s0.clock ≤ (evaluateHOLFiniteState u1
                    (.seq (.ite (.cmp .lower (cw 32) (.rfield 1 (lv (nm "f")))) (.raise (nm "TxErr") (cw 13)) .skip)
                      (.call none (nm "u256_from_be") [.rfield 0 (lv (nm "f")), .rfield 1 (lv (nm "f"))]))).2.clock + bTsuNorm := by
                  simp only [u1, setVarHOLFinite] at hc2 ⊢
                  unfold bTsuNorm; omega
                cases (evaluateHOLFiniteState u1 _).1 with
                | none => exact Nat.le_trans hclk_all (Nat.add_le_add_left hle _)
                | some r2 =>
                  cases r2 with
                  | returned _ => exact hclk_all
                  | _ => exact Nat.le_trans hclk_all (Nat.add_le_add_left hle _)
              · dsimp only; intro hg; exact absurd rfl hg.2
            | «break» | «continue» | error => dsimp only; intro hg; exact absurd rfl hg.2
            | timeOut => dsimp only; intro hg; exact absurd rfl hg.1
            | exception e ev' =>
              dsimp only; intro hg
              have hc1 := tx_scalar_item_costR _ _ _ _ hlkX st0 hs0 rfl (by rw [hb]; exact hg)
              rw [hb] at hc1; dsimp only at hc1 ⊢; change s0.clock ≤ st1.clock + (1 + bTsiExit); omega
            | finalFfi e =>
              dsimp only; intro hg
              have hc1 := tx_scalar_item_costR _ _ _ _ hlkX st0 hs0 rfl (by rw [hb]; exact hg)
              rw [hb] at hc1; dsimp only at hc1 ⊢; change s0.clock ≤ st1.clock + (1 + bTsiExit); omega

private def tswLoopBody' : ProgHOL 64 :=
  .seq (.assign .local (nm "v") (.op .or [.shift .lsl (lv (nm "v")) (cw 8),
      .loadByte (.op .add [.rfield 0 (lv (nm "f")), lv (nm "j")])]))
    (.assign .local (nm "j") (.op .add [lv (nm "j"), cw 1]))

private def tswBody' : ProgHOL 64 :=
  .decCall (nm "f") (.comb [.one, .one]) (nm "tx_scalar_item") [lv (nm "arr"), lv (nm "i"), lv (nm "maxb")]
    (.seq (.ite (.cmp .lower (cw 8) (.rfield 1 (lv (nm "f")))) (.raise (nm "TxErr") (lv (nm "envcode"))) .skip)
      (.dec (nm "v") .one (cw 0)
        (.dec (nm "j") .one (cw 0)
          (.seq (.while (.cmp .lower (lv (nm "j")) (.rfield 1 (lv (nm "f")))) tswLoopBody')
            (.return (lv (nm "v")))))))

private def tswParams' : List (MlS × ShapeHOL) :=
  [(nm "arr", .one), (nm "i", .one), (nm "maxb", .one), (nm "envcode", .one)]

private theorem code_tx_scalar_word' :
    guestCode (nm "tx_scalar_word") = some (tswParams', tswBody', .one) := by
  have h : fnEntry Guest.Software.guestFn_tx_scalar_word = (nm "tx_scalar_word", tswParams', tswBody', .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 298) (by decide)) ⟨_, rfl⟩ h

def bTswNorm : Nat := 1 + bTsiNorm + 9
def bTswExit : Nat := 1 + bTsiExit

theorem tx_scalar_word_costR : CalleeCostR (σ := σ) (nm "tx_scalar_word") bTswNorm bTswExit := by
  intro vs body callee rs hl s0 hs0 hloc hgood
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -⟩ := InitECandidate.Solver.MemSafe.lookupCode_gen code_tx_scalar_word' hl
  unfold tswBody' at hgood ⊢
  revert hgood
  rw [evaluateHOLFiniteState_eq_evaluate_def s0 (.decCall (nm "f") _ (nm "tx_scalar_item") _ _)]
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
        have hst0_clk : st0.clock + 1 = s0.clock := by simp only [hst0, callEntryStateHOLFinite]; omega
        cases hb : evaluateHOLFiniteState st0 bdy with
        | mk rb st1 =>
          dsimp only
          cases rb with
          | none => dsimp only; intro hg; exact absurd rfl hg.2
          | some r =>
            cases r with
            | returned v =>
              dsimp only; split
              · rename_i hsh
                intro hg
                have hc1 := tx_scalar_item_costR _ _ _ _ hlkX st0 hs0 rfl (by rw [hb]; simp [Good])
                rw [hb] at hc1; dsimp only at hc1
                obtain ⟨ws, hws, hv_eq⟩ := eq_wv_of_shapeEq' (k := 2) ((Bool.and_eq_true _ _).mp hsh).1
                match ws, hws with
                | [f0, f1], _ =>
                set u1 := setVarHOLFinite (nm "f") v { st1 with locals := s0.locals }
                have hu1_ctx : InCtx u1 guestCtx := by have := inCtx_eval (s := st0) hs0 bdy; rwa [hb] at this
                have hf1 : u1.locals.lookup (nm "f") = some (wv [f0, f1]) := by
                  rw [← hv_eq]; exact lk_set_self _ _ _
                have htail : Inv.CostP σ guestCtx (fun t => t = u1)
                    (.seq (.ite (.cmp .lower (cw 8) (.rfield 1 (lv (nm "f")))) (.raise (nm "TxErr") (lv (nm "envcode"))) .skip)
                      (.dec (nm "v") .one (cw 0)
                        (.dec (nm "j") .one (cw 0)
                          (.seq (.while (.cmp .lower (lv (nm "j")) (.rfield 1 (lv (nm "f")))) tswLoopBody')
                            (.return (lv (nm "v")))))))
                    (0 + ((8 + 1) * (0 + 1) + 0)) := by
                  refine Inv.costP_seq (R := fun t => t = u1 ∧ f1.toNat ≤ 8)
                    (Inv.costP_of_cost ((cost_ite (cost_raise _ _) cost_skip).mono (by omega))) ?_ ?_
                  · refine hoare_ite hoare_raise (hoare_skip fun t _ ⟨ht, hc0⟩ _ => ?_)
                    subst ht
                    obtain ⟨a, b, ha, hb', hab⟩ := cmp_false hc0
                    rw [ev_cw] at ha
                    rw [ev_rfield (show ev u1 (lv (nm "f")) = some (wv [f0, f1]) from hf1) 1] at hb'
                    cases ha; cases hb'
                    simp only [wordCmpHOL, decide_eq_false_iff_not, BitVec.lt_def, BitVec.toNat_ofNat] at hab
                    exact ⟨rfl, by omega⟩
                  · refine Inv.costP_dec fun t _ ⟨ht, hf8⟩ _ _ _ => ?_
                    subst ht
                    refine Inv.costP_dec fun t1 _ ht1 _ _ _ => ?_
                    subst ht1
                    refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))
                    have hbody : Cost σ guestCtx tswLoopBody' 0 := by
                      unfold tswLoopBody'; exact (cost_seq (cost_assign _ _ _) (cost_assign _ _ _)).mono (by omega)
                    refine Inv.CostP.pre
                      (BmiUnsignedCap.costP_while_inc_bounded (i := nm "j") (C := 8)
                        (I := fun u => u.locals.lookup (nm "f") = some (wv [f0, f1]))
                        (fun u hu => ⟨f1, ev_rfield (show ev u (lv (nm "f")) = some (wv [f0, f1]) from hu) 1, hf8⟩)
                        (fun _ h => h) (Inv.costP_of_cost hbody)
                        (fun u _ ⟨hu, _⟩ _ hr => (keepsB_sound _ _ (by decide) u (Or.inl hr)).trans hu)
                        (noContB_sound _ (by decide)) (stepsB_sound _ true _ (by decide))) ?_
                    rintro u _ rfl
                    rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hf1
                have hc2 := htail u1 hu1_ctx rfl hg
                have hle : bTswNorm ≤ bTswExit := by unfold bTswNorm bTswExit bTsiNorm bTsiExit bRiStrU bRiUncond; omega
                have hclk_all : s0.clock ≤ (evaluateHOLFiniteState u1
                    (.seq (.ite (.cmp .lower (cw 8) (.rfield 1 (lv (nm "f")))) (.raise (nm "TxErr") (lv (nm "envcode"))) .skip)
                      (.dec (nm "v") .one (cw 0)
                        (.dec (nm "j") .one (cw 0)
                          (.seq (.while (.cmp .lower (lv (nm "j")) (.rfield 1 (lv (nm "f")))) tswLoopBody')
                            (.return (lv (nm "v")))))))).2.clock + bTswNorm := by
                  simp only [u1, setVarHOLFinite] at hc2 ⊢
                  unfold bTswNorm; omega
                cases (evaluateHOLFiniteState u1 _).1 with
                | none => exact Nat.le_trans hclk_all (Nat.add_le_add_left hle _)
                | some r2 =>
                  cases r2 with
                  | returned _ => exact hclk_all
                  | _ => exact Nat.le_trans hclk_all (Nat.add_le_add_left hle _)
              · dsimp only; intro hg; exact absurd rfl hg.2
            | «break» | «continue» | error => dsimp only; intro hg; exact absurd rfl hg.2
            | timeOut => dsimp only; intro hg; exact absurd rfl hg.1
            | exception e ev' =>
              dsimp only; intro hg
              have hc1 := tx_scalar_item_costR _ _ _ _ hlkX st0 hs0 rfl (by rw [hb]; exact hg)
              rw [hb] at hc1; dsimp only at hc1 ⊢; change s0.clock ≤ st1.clock + (1 + bTsiExit); omega
            | finalFfi e =>
              dsimp only; intro hg
              have hc1 := tx_scalar_item_costR _ _ _ _ hlkX st0 hs0 rfl (by rw [hb]; exact hg)
              rw [hb] at hc1; dsimp only at hc1 ⊢; change s0.clock ≤ st1.clock + (1 + bTsiExit); omega

/-! ## 3. Tight `fixedBytesLoop_costR` (`Copy.Tiny.splitCopy 32 = 15` ticks) + `acSlots_costR` -/

def bFixedIterContFast : Nat := 1 + bTxfNorm + (1 + InitECandidate.Solver.Copy.Tiny.splitCopy 32 + 0)
def bFixedIterExitFast : Nat := 1 + bTxfExit

private theorem noBrk_fixedBody (lst buf i v : MlS) (s : State σ) :
    (evaluateHOLFiniteState s
      (.decCall v .one (nm "tx_fixed_bytes") [.rfield 0 (lv lst), lv i, cw 32]
        (.seq (callD (nm "memcpy") [.op .add [lv buf, .panop .mul [lv i, cw 32]], lv v, cw 32])
          (.assign .local i (.op .add [lv i, cw 1]))))).1 ≠ some .break := by
  rw [evaluateHOLFiniteState_eq_evaluate_def s]
  dsimp only
  split
  · simp
  · rename_i vs _
    split
    · simp
    · rename_i bdy cl rs _
      split
      · simp
      · cases hb : evaluateHOLFiniteState (callEntryStateHOLFinite s cl) bdy with
        | mk rb st1 =>
          cases rb with
          | none => simp
          | some r =>
            cases r with
            | returned rv =>
              dsimp only; split
              · rw [evaluateHOLFiniteState_eq_evaluate_def (setVarHOLFinite v rv { st1 with locals := s.locals }) (.seq _ _)]
                dsimp only
                cases h1 : evaluateHOLFiniteState (setVarHOLFinite v rv { st1 with locals := s.locals }) (callD _ _) with
                | mk r1 t1 =>
                  have hnb1 : r1 ≠ some .break := by
                    intro heq; rw [heq] at h1
                    rw [evaluateHOLFiniteState_eq_evaluate_def] at h1
                    dsimp only [callD] at h1
                    split at h1
                    · simp at h1
                    · rename_i vs2 _
                      split at h1
                      · simp at h1
                      · rename_i bdy2 cl2 rs2 _
                        split at h1
                        · simp at h1
                        · cases h2 : evaluateHOLFiniteState (callEntryStateHOLFinite _ cl2) bdy2 with
                          | mk r2 t2 =>
                            rw [h2] at h1
                            cases r2 with
                            | none => simp at h1
                            | some r2' =>
                              cases r2' with
                              | returned _ => dsimp only at h1; split at h1 <;> simp at h1
                              | _ => simp at h1
                  cases r1 with
                  | none =>
                    rw [evaluateHOLFiniteState_eq_evaluate_def t1 (.assign _ _ _)]
                    dsimp only; split <;> (try split) <;> (try split) <;> simp
                  | some r1' =>
                    dsimp only; exact hnb1
              · simp
            | _ => simp

theorem fixedBytesLoop_costR {lst buf i v : MlS} {cap T : Nat} {tail : ProgHOL 64}
    (hi_lst : i ≠ lst) (hv_lst : v ≠ lst) (hv_i : v ≠ i) (hcap64 : cap < 2 ^ 64)
    (ht : Cost σ guestCtx tail T) :
    CostR (CountAtMost (σ := σ) lst cap)
      (.seq (.while (.cmp .lower (lv i) (.rfield 1 (lv lst)))
        (.decCall v .one (nm "tx_fixed_bytes") [.rfield 0 (lv lst), lv i, cw 32]
          (.seq (callD (nm "memcpy") [.op .add [lv buf, .panop .mul [lv i, cw 32]], lv v, cw 32])
            (.assign .local i (.op .add [lv i, cw 1]))))) tail)
      (cap * (bFixedIterContFast + 1) + T)
      (cap * (bFixedIterContFast + 1) + bFixedIterExitFast + 1 + T) := by
  let mu : State σ → Nat := fun s =>
    match s.locals.lookup lst, s.locals.lookup i with
    | some (.rStruct [_, .val (.word n)]), some (.val (.word iv)) => n.toNat - iv.toNat
    | _, _ => 0
  let pCont : ProgHOL 64 :=
    .seq (callD (nm "memcpy") [.op .add [lv buf, .panop .mul [lv i, cw 32]], lv v, cw 32])
      (.assign .local i (.op .add [lv i, cw 1]))
  have hmc : Inv.CostP σ guestCtx (fun _ => True) pCont
      (1 + InitECandidate.Solver.Copy.Tiny.splitCopy 32 + 0) := by
    refine Inv.costP_seq (R := fun _ => True)
      (Inv.costP_callD (InitECandidate.Solver.Copy.Tiny.memcpy_split (M := 32) (by decide) guestCtx_code) ?_)
      (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_assign _ _ _))
    intro s _ _ vs' hvs' _
    obtain ⟨a0, r0, rfl, -, h1⟩ := evs_cons_inv hvs'
    obtain ⟨a1, r1, rfl, -, h2⟩ := evs_cons_inv h1
    obtain ⟨a2, r2, rfl, e2, -⟩ := evs_cons_inv h2
    rw [ev_cw] at e2; cases e2
    exact ⟨BitVec.ofNat 64 32, rfl, by decide⟩
  have hwR : CostR (CountAtMost (σ := σ) lst cap)
      (.while (.cmp .lower (lv i) (.rfield 1 (lv lst)))
        (.decCall v .one (nm "tx_fixed_bytes") [.rfield 0 (lv lst), lv i, cw 32] pCont))
      (cap * (bFixedIterContFast + 1))
      (cap * (bFixedIterContFast + 1) + bFixedIterExitFast + 1) := by
    refine costR_while_early_exit mu cap bFixedIterContFast bFixedIterExitFast
      (fun _ h => h) (fun _ => rfl) (noBrk_fixedBody lst buf i v) ?_ ?_
    · intro s ⟨arr, n, hlst, hle⟩ hc
      obtain ⟨w, hw, hw0⟩ := hc
      obtain ⟨x, y, hx, hy, _⟩ := cmp_true hw hw0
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
            have hst0_clk : st0.clock + 1 = s.clock := by simp only [hst0, callEntryStateHOLFinite]; omega
            cases hb : evaluateHOLFiniteState st0 bdy with
            | mk rb st1 =>
              dsimp only
              cases rb with
              | none => intro hg; exact absurd rfl hg.2
              | some r =>
                cases r with
                | returned rv =>
                  dsimp only; split
                  · rename_i hsh
                    intro hg
                    have hc1 := tx_fixed_bytes_costR _ _ _ _ hlkX st0 hs rfl (by rw [hb]; simp [Good])
                    rw [hb] at hc1; dsimp only at hc1
                    set u1 := setVarHOLFinite v rv { st1 with locals := s.locals }
                    have hu1_ctx : InCtx u1 guestCtx := by have := inCtx_eval (s := st0) hs bdy; rwa [hb] at this
                    have hc2 := hmc u1 hu1_ctx trivial hg
                    have hcont_le : bFixedIterContFast ≤ bFixedIterExitFast := by decide
                    have hc_exit : s.clock ≤ (evaluateHOLFiniteState u1 pCont).2.clock + bFixedIterContFast := by
                      change u1.clock ≤ (evaluateHOLFiniteState u1 pCont).2.clock + _ at hc2
                      simp only [u1, setVarHOLFinite] at hc2 ⊢
                      unfold bFixedIterContFast; omega
                    refine ⟨fun hex => ?_, fun _ => by simp only [u1, setVarHOLFinite] at hc_exit ⊢; omega⟩
                    refine ⟨by simp only [u1, setVarHOLFinite] at hc_exit ⊢; exact hc_exit, ?_, ?_⟩
                    · have hlst1 : u1.locals.lookup lst = some (.rStruct [arr, .val (.word n)]) := by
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
                    · have hlst1 : u1.locals.lookup lst = some (.rStruct [arr, .val (.word n)]) := by
                        rw [lk_set_ne _ _ hv_lst]; exact hlst
                      have hi1 : u1.locals.lookup i = some (.val (.word iv)) := by
                        rw [lk_set_ne _ _ hv_i]; exact hi_lk
                      have hkeeps : Keeps σ lst pCont :=
                        keepsB_sound lst pCont (by simp [pCont, keepsB, callD, hi_lst])
                      have hlex : LoopExit (evaluateHOLFiniteState u1 pCont).1 := by
                        rcases hex with h | h
                        · exact Or.inl h
                        · exact Or.inr (Or.inl h)
                      have hlst2 := (hkeeps u1 hlex).trans hlst1
                      have hsteps : Steps σ i (fun w => w + 1) pCont :=
                        stepsB_sound i true pCont (by simp [pCont, stepsB, keepsB, noContB, callD, isStepExp, lv, cw])
                      have hi2 := hsteps u1 iv hi1 hex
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
                  · intro hg; exact absurd rfl hg.2
                | «break» | «continue» | error => dsimp only; intro hg; exact absurd rfl hg.2
                | timeOut => dsimp only; intro hg; exact absurd rfl hg.1
                | exception e ev' =>
                  dsimp only; intro hg
                  have hc1 := tx_fixed_bytes_costR _ _ _ _ hlkX st0 hs rfl (by rw [hb]; exact hg)
                  rw [hb] at hc1; dsimp only at hc1
                  exact ⟨(fun h => by rcases h with h | h <;> cases h),
                    (fun _ => by simp only [emptyLocalsHOLFinite]; unfold bFixedIterExitFast; omega)⟩
                | finalFfi e =>
                  dsimp only; intro hg
                  have hc1 := tx_fixed_bytes_costR _ _ _ _ hlkX st0 hs rfl (by rw [hb]; exact hg)
                  rw [hb] at hc1; dsimp only at hc1
                  exact ⟨(fun h => by rcases h with h | h <;> cases h),
                    (fun _ => by simp only [emptyLocalsHOLFinite]; unfold bFixedIterExitFast; omega)⟩
  -- Compose `while` (`hwR`) with `tail` (`ht`)
  let wProg : ProgHOL 64 := .while (.cmp .lower (lv i) (.rfield 1 (lv lst)))
    (.decCall v .one (nm "tx_fixed_bytes") [.rfield 0 (lv lst), lv i, cw 32] pCont)
  intro s hs hI hg
  revert hg
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq wProg tail)]
  dsimp only
  cases h1 : evaluateHOLFiniteState s wProg with
  | mk r1 t1 =>
    dsimp only
    cases r1 with
    | none =>
      intro hg2
      have ha1 := (hwR s hs hI (by rw [h1]; simp [Good])).1 (Or.inl (by rw [h1]))
      rw [h1] at ha1; dsimp only at ha1
      have ht1 : InCtx t1 guestCtx := by have := inCtx_eval hs wProg; rwa [h1] at this
      have hb1 := (ht t1 ht1 hg2).1
      exact ⟨(fun _ => by dsimp only; omega), (fun _ => by dsimp only; omega)⟩
    | some r =>
      intro hg1
      have ha1 := hwR s hs hI (by rw [h1]; exact hg1)
      rw [h1] at ha1; dsimp only at ha1
      by_cases hcont : r = .continue
      · subst hcont
        have h' := ha1.1 (Or.inr rfl)
        exact ⟨(fun _ => by dsimp only; omega), (fun hn => absurd (Or.inr rfl) hn)⟩
      · have hnc : ¬ IsCont (some r) := by rintro (h | h); cases h; exact hcont (Option.some.inj h)
        have h' := ha1.2 hnc
        exact ⟨(fun hc => absurd hc hnc), (fun _ => by dsimp only; omega)⟩

private theorem sliceReturns' : FunRet σ guestCtx (nm "rlp_list_to_slices")
    (fun _ v => ∃ (arr : ValueHOL 64) (n : BitVec 64),
      v = .rStruct [arr, .val (.word n)] ∧ n.toNat ≤ 15728640) := by
  intro vs body callee shape hl s hs hloc _ v hr
  exact sliceHeapCount vs body callee shape hl s hs hloc (.returned v) hr v rfl

private theorem slicesPrice' : CalleeCost σ guestCtx (nm "rlp_list_to_slices") 743331320004 :=
  (show FastRlpOrd.lsPOrd = 743331320004 by decide) ▸ FastRlpOrd.ls_callee_ord

private theorem allocPrice' : CalleeCost σ guestCtx (nm "alloc") 2 :=
  CompactCostReplay.accepted (f := nm "alloc") (B := 2) (by decide_cbv)

theorem decoder_fixed_costR {lst buf i v : MlS} {cap T S A : Nat}
    {args : List (ExpHOL 64)} {tail : ProgHOL 64}
    (hbuf : buf ≠ lst) (hi : i ≠ lst) (hv_lst : v ≠ lst) (hv_i : v ≠ i) (hcap64 : cap < 2 ^ 64)
    (hret : FunRet σ guestCtx (nm "rlp_list_to_slices") (fun _ w =>
      ∃ (arr : ValueHOL 64) (n : BitVec 64), w = .rStruct [arr, .val (.word n)] ∧ n.toNat ≤ cap))
    (hs : CalleeCost σ guestCtx (nm "rlp_list_to_slices") S)
    (ha : CalleeCost σ guestCtx (nm "alloc") A)
    (ht : Cost σ guestCtx tail T) :
    CostR (fun _ : State σ => True)
      (decoder lst buf i 32 args
        (.decCall v .one (nm "tx_fixed_bytes") [.rfield 0 (lv lst), lv i, cw 32]
          (.seq (callD (nm "memcpy") [.op .add [lv buf, .panop .mul [lv i, cw 32]], lv v, cw 32])
            (.assign .local i (.op .add [lv i, cw 1]))))
        tail)
      (1 + S + (1 + A + (cap * (bFixedIterContFast + 1) + T)))
      (1 + S + (1 + A + (cap * (bFixedIterContFast + 1) + bFixedIterExitFast + 1 + T))) := by
  unfold decoder
  intro s0 hs0 _ hg0
  revert hg0
  rw [evaluateHOLFiniteState_eq_evaluate_def s0 (.decCall lst _ (nm "rlp_list_to_slices") _ _)]
  dsimp only
  split
  · intro _; exact ⟨(fun h => by rcases h with h | h <;> cases h), (fun _ => by dsimp only; omega)⟩
  · rename_i vs1 hvs1
    rw [hs0.1]
    split
    · intro _; exact ⟨(fun h => by rcases h with h | h <;> cases h), (fun _ => by dsimp only; omega)⟩
    · rename_i b1 c1 r1 hlk1
      split
      · intro hg; exact absurd rfl hg.1
      · rename_i hclk1
        set st1a := callEntryStateHOLFinite s0 c1
        have hclk1' : st1a.clock + 1 = s0.clock := by simp only [st1a, callEntryStateHOLFinite]; omega
        cases hb1 : evaluateHOLFiniteState st1a b1 with
        | mk rb1 st1b =>
          dsimp only
          cases rb1 with
          | none => intro hg; exact absurd rfl hg.2
          | some r =>
            cases r with
            | returned w1 =>
              dsimp only; split
              · rename_i hsh1
                intro hg1
                have hc1 := (hs _ _ _ _ hlk1 st1a hs0 (by rw [hb1]; simp [Good])).1
                rw [hb1] at hc1; dsimp only at hc1
                obtain ⟨arr, n, rfl, hncap⟩ := hret _ _ _ _ hlk1 st1a hs0 rfl (by rw [hb1]; simp [Good]) w1 (by rw [hb1])
                set u1 := setVarHOLFinite lst (.rStruct [arr, .val (.word n)]) { st1b with locals := s0.locals }
                have hu1 : InCtx u1 guestCtx := by have := inCtx_eval (s := st1a) hs0 b1; rwa [hb1] at this
                revert hg1
                rw [evaluateHOLFiniteState_eq_evaluate_def u1 (.decCall buf _ (nm "alloc") _ _)]
                dsimp only
                split
                · intro _; exact ⟨(fun h => by rcases h with h | h <;> cases h),
                    (fun _ => by simp only [u1, setVarHOLFinite]; omega)⟩
                · rename_i vs2 hvs2
                  rw [hu1.1]
                  split
                  · intro _; exact ⟨(fun h => by rcases h with h | h <;> cases h),
                      (fun _ => by simp only [u1, setVarHOLFinite]; omega)⟩
                  · rename_i b2 c2 r2 hlk2
                    split
                    · intro hg; exact absurd rfl hg.1
                    · rename_i hclk2
                      set st2a := callEntryStateHOLFinite u1 c2
                      have hclk2' : st2a.clock + 1 = u1.clock := by simp only [st2a, callEntryStateHOLFinite]; omega
                      cases hb2 : evaluateHOLFiniteState st2a b2 with
                      | mk rb2 st2b =>
                        dsimp only
                        cases rb2 with
                        | none => intro hg; exact absurd rfl hg.2
                        | some r' =>
                          cases r' with
                          | returned w2 =>
                            dsimp only; split
                            · rename_i hsh2
                              intro hg2
                              have hc2 := (ha _ _ _ _ hlk2 st2a hu1 (by rw [hb2]; simp [Good])).1
                              rw [hb2] at hc2; dsimp only at hc2
                              set u2 := setVarHOLFinite buf w2 { st2b with locals := u1.locals }
                              have hu2 : InCtx u2 guestCtx := by have := inCtx_eval (s := st2a) hu1 b2; rwa [hb2] at this
                              revert hg2
                              rw [evaluateHOLFiniteState_eq_evaluate_def u2 (.dec i .one (cw 0) _)]
                              dsimp only
                              have hev0 := ev_cw u2 0
                              unfold ev at hev0
                              rw [hev0]
                              dsimp only
                              split
                              · intro hg3
                                set u3 := setVarHOLFinite i (.val (.word (BitVec.ofNat 64 0))) u2
                                have hI3 : CountAtMost lst cap u3 := by
                                  refine ⟨arr, n, ?_, hncap⟩
                                  simp only [u3, u2, u1]
                                  rw [lk_set_ne _ _ hi, lk_set_ne _ _ hbuf]
                                  exact lk_set_self _ _ _
                                have hc3 := fixedBytesLoop_costR (lst := lst) (buf := buf) (i := i) (v := v)
                                  (cap := cap) hi hv_lst hv_i hcap64 ht u3 hu2 hI3 hg3
                                simp only [u3, u2, u1, setVarHOLFinite] at hc3 hclk2' ⊢
                                exact ⟨(fun hc => by have := hc3.1 hc; omega),
                                  (fun he => by have := hc3.2 he; omega)⟩
                              · intro hg; exact absurd rfl hg.2
                            · intro hg; exact absurd rfl hg.2
                          | «break» | «continue» | error => intro hg; exact absurd rfl hg.2
                          | timeOut => intro hg; exact absurd rfl hg.1
                          | exception _ _ | finalFfi _ =>
                            intro hg
                            have hc2 := (ha _ _ _ _ hlk2 st2a hu1 (by rw [hb2]; exact hg)).1
                            rw [hb2] at hc2; dsimp only at hc2
                            simp only [u1, setVarHOLFinite] at hclk2'
                            exact ⟨(fun h => by rcases h with h | h <;> cases h),
                              (fun _ => by simp only [emptyLocalsHOLFinite]; omega)⟩
              · intro hg; exact absurd rfl hg.2
            | «break» | «continue» | error => intro hg; exact absurd rfl hg.2
            | timeOut => intro hg; exact absurd rfl hg.1
            | exception _ _ | finalFfi _ =>
              intro hg
              have hc1 := (hs _ _ _ _ hlk1 st1a hs0 (by rw [hb1]; exact hg)).1
              rw [hb1] at hc1; dsimp only at hc1
              exact ⟨(fun h => by rcases h with h | h <;> cases h),
                (fun _ => by simp only [emptyLocalsHOLFinite]; omega)⟩

def bBlobFast : Nat :=
  1 + 743331320004 + (1 + 2 + (15728640 * (bFixedIterContFast + 1) + bFixedIterExitFast + 1 + 0))

theorem blobCostFast : CalleeCost σ guestCtx (nm "decode_blob_hashes") bBlobFast := by
  intro vs body callee rs hl
  obtain ⟨ps, he⟩ := lookupCode_some hl
  rw [guestCtx_code, code_decode_blob_hashes] at he
  have same : body = dbhBody := (congrArg (fun row => row.2.1) (Option.some.inj he)).symm
  subst body
  intro s hs hg
  have h := decoder_fixed_costR (lst := nm "lst") (buf := nm "buf") (i := nm "i") (v := nm "h")
    (cap := 15728640) (tail := bhRet) (by decide) (by decide) (by decide) (by decide) (by decide)
    sliceReturns' slicesPrice' allocPrice' (cost_return _) s hs trivial hg
  refine ⟨?_, inCtx_eval hs _⟩
  by_cases hc : IsCont (evaluateHOLFiniteState s dbhBody).1
  · exact Nat.le_trans (h.1 hc) (Nat.add_le_add_left (by unfold bBlobFast; omega) _)
  · exact h.2 hc

/-! ## 4. Allocation-stride cap (`alloc(n * S)` → `n ≤ 251,658,240 / S`) + early-exit `decoder_fast` -/

theorem allocatedCountS {S : Nat} (hS : 1 ≤ S) (hS2 : S ≤ 256) {c a q : BitVec 64}
    (hc : c.toNat ≤ 15728640) (hd : guestCtx.memaddrs a)
    (hq : q.toNat = (a + (c * BitVec.ofNat 64 S + BitVec.ofNat 64 7)).toNat / 8 * 8)
    (hend : q.toNat ≤ 2952790016) : c.toNat ≤ 251658240 / S := by
  obtain ⟨ha, ha'⟩ := ordinaryBounds hd
  have hmul : (c * BitVec.ofNat 64 S).toNat = c.toNat * S := by
    rw [BitVec.toNat_mul, BitVec.toNat_ofNat]
    rw [Nat.mod_eq_of_lt (a := S) (by omega)]
    have hprod : c.toNat * S ≤ 15728640 * 256 := Nat.mul_le_mul hc hS2
    exact Nat.mod_eq_of_lt (by omega)
  rw [BitVec.toNat_add, BitVec.toNat_add, hmul] at hq
  have h7 : (BitVec.ofNat 64 7).toNat = 7 := by decide
  rw [h7] at hq
  have hprod : c.toNat * S ≤ 15728640 * 256 := Nat.mul_le_mul hc hS2
  rw [Nat.mod_eq_of_lt (a := c.toNat * S + 7) (by omega),
      Nat.mod_eq_of_lt (a := a.toNat + (c.toNat * S + 7)) (by omega)] at hq
  have hle : c.toNat * S ≤ 251658240 := by omega
  exact (Nat.le_div_iff_mul_le (by omega)).mpr hle

/-- Generic early-exit + allocation-stride-capped `decoder` rule. -/
theorem decoder_fast_cost {lst buf i : MlS} {size capS Bc Be T S A : Nat}
    {args : List (ExpHOL 64)} {body tail : ProgHOL 64}
    (hS1 : 1 ≤ size) (hS2 : size ≤ 256) (hcapS : capS = 251658240 / size)
    (hbuf_lst : buf ≠ lst) (hi_lst : i ≠ lst) (hi_buf : i ≠ buf)
    (hs : CalleeCost σ guestCtx (nm "rlp_list_to_slices") S)
    (ha : CalleeCost σ guestCtx (nm "alloc") A)
    (hkeep : Keeps σ lst body) (hstep : Steps σ i (· + 1) body)
    (hbodyR : CostR (fun _ : State σ => True) body Bc Be)
    (hnoContBad : ∀ (s : State σ) (A0 : BitVec 64), InCtx s guestCtx →
      s.locals.lookup buf = some (.val (.word A0)) →
      s.locals.lookup i = some (.val (.word 0)) →
      ¬ guestCtx.memaddrs A0 →
      Good (evaluateHOLFiniteState s body).1 →
      ¬ IsCont (evaluateHOLFiniteState s body).1)
    (ht : Cost σ guestCtx tail T) :
    Cost σ guestCtx (decoder lst buf i size args body tail)
      (1 + S + (1 + A + (capS * (Bc + 1) + Be + 1 + T))) := by
  have hcap64 : capS < 2 ^ 64 := by have := Nat.div_le_self 251658240 size; omega
  apply Inv.cost_of_costP_true
  unfold decoder
  refine AcceptedCallReturnCost.costP_decCallRet hs sliceReturns' fun s _ _ vs _ _ w st hret' _ _ => ?_
  obtain ⟨arr, n, rfl, hn15⟩ := hret'
  refine InitECandidate.Solver.Band.costP_decCall (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost ha)
    (fun _ _ _ _ _ _ => trivial) (Inv.funSpec_alloc guestCtx_code) fun t _ ht_eq avs havs _ vA st2 hr _ _ => ?_
  have hlst_lk : t.locals.lookup lst = some (.rStruct [arr, .val (.word n)]) := by
    rw [ht_eq]; exact lk_set_self _ _ _
  have harg : ev t (.panop .mul [.rfield 1 (lv lst), cw size]) = some (.val (.word (n * BitVec.ofNat 64 size))) :=
    ev_mul2 (ev_rfield (show ev t (lv lst) = some (.rStruct [arr, .val (.word n)]) from hlst_lk) 1) (ev_cw t size)
  rw [evs_cons harg evs_nil] at havs; cases havs
  subst t
  obtain ⟨N, A0, Q, hArgs, _, rfl, _, _, _, _, hq, hend⟩ := hr _ rfl
  simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hArgs
  subst N
  refine Inv.costP_dec fun u _ hu_eq vi hvi _ => ?_
  subst u; rw [ev_cw] at hvi; cases hvi
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost ht)
  let mu : State σ → Nat := fun st =>
    match st.locals.lookup lst, st.locals.lookup i with
    | some (.rStruct [_, .val (.word m)]), some (.val (.word iv)) => m.toNat - iv.toNat
    | _, _ => 0
  by_cases hcap : n.toNat ≤ capS
  · -- Case 1: `n ≤ capS`, run `costP_while_early_exit` with `M = capS`
    refine Inv.CostP.pre
      (costP_while_early_exit (I := CountAtMost lst capS) mu capS Bc Be
        (fun _ h => h) (fun _ => rfl) ?_ ?_) ?_
    · intro x ⟨arr', m, hlst', hmle⟩ hc
      obtain ⟨w, hw, hw0⟩ := hc
      obtain ⟨iv, _, hiv, _, _⟩ := cmp_true hw hw0
      have hi' : x.locals.lookup i = some (.val (.word iv)) := hiv
      simp only [mu, hlst', hi']; omega
    · intro x hx ⟨arr', m, hlst', hmle⟩ hc hg
      obtain ⟨w, hw, hw0⟩ := hc
      obtain ⟨iv, m', hiv, hm', hlt⟩ := cmp_true hw hw0
      have hi_lk : x.locals.lookup i = some (.val (.word iv)) := hiv
      have hrf : ev x (.rfield 1 (lv lst)) = some (.val (.word m)) :=
        ev_rfield (show ev x (lv lst) = some (.rStruct [arr', .val (.word m)]) from hlst') 1
      rw [hrf] at hm'; cases hm'
      have hiv_lt : iv.toNat < m.toNat := by simp only [wordCmpHOL, decide_eq_true_eq, BitVec.lt_def] at hlt; exact hlt
      have hbR := hbodyR x hx trivial hg
      refine ⟨fun hex => ?_, fun hne => hbR.2 (by rintro (h | h); exact hne.1 h; exact hne.2 h)⟩
      have hlex : LoopExit (evaluateHOLFiniteState x body).1 := by
        rcases hex with h | h
        · exact Or.inl h
        · exact Or.inr (Or.inl h)
      have hlst2 := (hkeep x hlex).trans hlst'
      have hi2 := hstep x iv hi_lk hex
      have hiv1 : (iv + 1).toNat = iv.toNat + 1 := by
        have h1 : (1 : BitVec 64).toNat = 1 := rfl
        rw [BitVec.toNat_add, h1]; omega
      refine ⟨hbR.1 hex, ⟨arr', m, hlst2, hmle⟩, ?_⟩
      simp only [mu, hlst2, hi2, hlst', hi_lk, hiv1]
      exact Nat.sub_lt_sub_left hiv_lt (Nat.lt_succ_self _)
    · rintro x _ rfl
      refine ⟨arr, n, ?_, hcap⟩
      rw [lk_set_ne _ _ hi_lst, lk_set_ne _ _ hbuf_lst]
      exact lk_set_self _ _ _
  · -- Case 2: `n > capS`, so `¬ guestCtx.memaddrs A0`; iteration 0 cannot continue (`M = 0`)!
    have hbad : ¬ guestCtx.memaddrs A0 := fun had =>
      hcap (hcapS ▸ allocatedCountS hS1 hS2 hn15 had hq hend)
    refine (Inv.CostP.pre
      (costP_while_early_exit
        (I := fun x => x.locals.lookup buf = some (.val (.word A0)) ∧ x.locals.lookup i = some (.val (.word 0)))
        (fun _ => 0) 0 Bc Be
        (fun _ h => h) (fun _ => rfl) (fun _ _ _ => le_rfl) ?_) ?_).mono (by omega)
    · intro x hx ⟨hbufx, hix⟩ _ hg
      have hnc := hnoContBad x A0 hx hbufx hix hbad hg
      exact ⟨fun hex => absurd hex hnc, fun _ => (hbodyR x hx trivial hg).2 hnc⟩
    · rintro x _ rfl
      exact ⟨by rw [lk_set_ne _ _ hi_buf]; exact lk_set_self _ _ _, lk_set_self _ _ _⟩

/-! ## 5. `auLoop` (`decode_authorizations`: `3.06e18`, `30.1×` drop!) -/

private theorem hoare_store_bad {a v : ExpHOL 64} {A0 : BitVec 64} {P : State σ → Prop}
    (hbad : ¬ guestCtx.memaddrs A0)
    (ha : ∀ s, P s → ev s a = some (.val (.word A0)))
    (hne : ∀ s val, P s → ev s v = some val → flattenHOL val ≠ []) :
    Hoare σ guestCtx P (.store a v) (fun _ _ => False) := by
  refine hoare_store fun t ht hP w val _ hw hv hst => ?_
  rw [ha t hP] at hw; cases hw
  cases hfl : flattenHOL val with
  | nil => exact absurd hfl (hne t val hP hv)
  | cons x xs =>
    have h1 : guestCtx.memaddrs A0 := by
      rw [hfl] at hst; unfold panMemStoresHOL at hst
      split at hst
      · rename_i updated hm
        unfold panMemStoreHOL at hm
        split at hm
        · rename_i ha0; exact ht.2.1 ▸ ha0
        · cases hm
      · cases hst
    exact hbad h1

private theorem auLoop_noContBad (s : State σ) (A0 : BitVec 64) (hs : InCtx s guestCtx)
    (hrecs : s.locals.lookup (nm "recs") = some (.val (.word A0)))
    (hi : s.locals.lookup (nm "i") = some (.val (.word 0)))
    (hbad : ¬ guestCtx.memaddrs A0) (hg : Good (evaluateHOLFiniteState s auLoop).1) :
    ¬ IsCont (evaluateHOLFiniteState s auLoop).1 := by
  -- Use `Hoare` on `auLoop`: if it reaches `auSt 0`, `a = A0` and `¬ guestCtx.memaddrs A0` gives `False`.
  have hQ : Hoare σ guestCtx
      (fun t => t.locals.lookup (nm "recs") = some (.val (.word A0)) ∧
        t.locals.lookup (nm "i") = some (.val (.word 0)))
      auLoop (fun r _ => ¬ IsCont r) := by
    have hns : ∀ (r : Option (PanSemResultExact 64)) (t : State σ) (L : HolFiniteMapExact MlS (ValueHOL 64)), (¬ IsCont r) → (¬ IsCont r) :=
      fun _ _ _ h => h
    unfold auLoop auEnt auSa auS0 auGuard
    refine hoare_decCallL (funSpec_true _) hns fun t _ ⟨hr1, hi1⟩ _ _ _ _ _ _ _ _ => ?_
    refine hoare_seq (R := fun r u => r = none ∧ u.locals.lookup (nm "recs") = some (.val (.word A0)) ∧
        u.locals.lookup (nm "i") = some (.val (.word 0)))
      (hoare_ite hoare_raise (hoare_skip fun u _ h => ⟨rfl, by rw [h.1, lk_set_ne _ _ (by decide)]; exact hr1,
        by rw [h.1, lk_set_ne _ _ (by decide)]; exact hi1⟩))
      (fun r _ _ hne _ h => absurd h.1 hne) ?_
    refine hoare_decCallL (funSpec_true _) hns fun t2 _ ⟨_, hr2, hi2⟩ _ _ _ _ _ _ _ _ => ?_
    refine hoare_seq (R := fun r u => r = none ∧ u.locals.lookup (nm "recs") = some (.val (.word A0)) ∧
        u.locals.lookup (nm "i") = some (.val (.word 0)))
      (hoare_ite hoare_raise (hoare_skip fun u _ h => ⟨rfl, by rw [h.1, lk_set_ne _ _ (by decide)]; exact hr2,
        by rw [h.1, lk_set_ne _ _ (by decide)]; exact hi2⟩))
      (fun r _ _ hne _ h => absurd h.1 hne) ?_
    refine hoare_decL hns fun t3 _ ⟨_, hr3, hi3⟩ va hva _ => ?_
    rw [ev_add2 (ev_lw hr3) (ev_mul2 (ev_lw hi3) (ev_cw _ 120))] at hva
    have hz : A0 + (0 : BitVec 64) * BitVec.ofNat 64 120 = A0 := by bv_omega
    rw [hz] at hva; cases hva
    refine hoare_decCallL (funSpec_true _) hns fun t4 _ ht4 _ _ _ vcid st4 _ _ hsh_cid => ?_
    refine hoare_seq (R := fun _ _ => False) ?_ (fun _ _ _ _ _ h => h.elim) (fun _ _ h => h.elim)
    unfold auSt
    refine hoare_store_bad hbad (fun u hu => ?_) (fun u val hu hval => ?_)
    · rw [hu]
      have ha : (setVarHOLFinite (nm "cid") vcid { st4 with locals := t4.locals }).locals.lookup (nm "a") = some (.val (.word A0)) := by
        rw [lk_set_ne _ _ (by decide), ht4]; exact lk_set_self _ _ _
      rw [ev_add2 (ev_lw ha) (ev_cw _ 0), BitVec.add_zero]
    · rw [hu] at hval
      have hcid : ev (setVarHOLFinite (nm "cid") vcid { st4 with locals := t4.locals }) (lv (nm "cid")) = some vcid := by
        rw [ev_lv]; exact lk_set_self _ _ _
      rw [hcid] at hval; cases hval
      obtain ⟨ws, hws, rfl⟩ := eq_wv_of_shapeEq' (k := 4) (show shapeEqHOL (shapeOfHOLExact vcid) (shK 4) = true from hsh_cid)
      match ws, hws with
      | [w0, w1, w2, w3], _ => simp [wv, flattenHOL]
  intro hcont
  exact hQ s hs ⟨hrecs, hi⟩ (by rcases hcont with h | h <;> rw [h] <;> trivial) hcont

private theorem hguard_costR {x : String} {f c : Nat} :
    CostR (fun _ : State σ => True) (auGuard x f c) 0 0 :=
  costR_of_cost (cost_ite (cost_raise _ _) cost_skip)

private theorem auLoop_costR :
    CostR (fun _ : State σ => True) auLoop
      (1 + bRiUncond + (0 + (1 + 743331320004 + (0 +
        (1 + bTsuNorm + (0 + (1 + bTxfNorm + (0 + (1 + bTswNorm + (0 +
          ((1 + bTswNorm) + (0 + (1 + bTsuNorm + (0 + (1 + bTsuNorm + (0 + 0))))))))))))))))
      (max (1 + bRiUncond) (1 + bRiUncond + max 0 (0 +
        max (1 + 743331320004) (1 + 743331320004 + max 0 (0 +
          max (1 + bTsuExit) (1 + bTsuNorm + max 0 (0 +
            max (1 + bTxfExit) (1 + bTxfNorm + max 0 (0 +
              max (1 + bTswExit) (1 + bTswNorm + max 0 (0 +
                max (1 + bTswExit) ((1 + bTswNorm) + max 0 (0 +
                  max (1 + bTsuExit) (1 + bTsuNorm + max 0 (0 +
                    max (1 + bTsuExit) (1 + bTsuNorm + max 0 (0 + 0))))))))))))))))) := by
  have hri : CalleeCostR (σ := σ) (nm "rlp_item") bRiUncond bRiUncond :=
    calleeCostR_of_calleeCost ((show InitECandidate.Solver.Rlp.TwFast16.bRiOrd = bRiUncond by decide) ▸
      InitECandidate.Solver.Rlp.TwFast16.ri_callee_ord)
  have hsl : CalleeCostR (σ := σ) (nm "rlp_list_to_slices") 743331320004 743331320004 :=
    calleeCostR_of_calleeCost slicesPrice'
  have hst : ∀ k v, CostR (fun _ : State σ => True) (auSt k v) 0 0 :=
    fun k v => costR_of_cost (cost_store _ _)
  unfold auLoop auEnt auSa auS0 auS1 auS2 auS3 auS4 auS5
  exact costR_decCallR hri (costR_seq hguard_costR (costR_decCallR hsl (costR_seq hguard_costR
    (costR_dec (costR_decCallR tx_scalar_u256_costR (costR_seq (hst _ _)
      (costR_decCallR tx_fixed_bytes_costR (costR_seq (hst _ _)
        (costR_decCallR tx_scalar_word_costR (costR_seq (hst _ _)
          (costR_seq (costR_callLocalR tx_scalar_word_costR) (costR_seq (hst _ _)
            (costR_decCallR tx_scalar_u256_costR (costR_seq (hst _ _)
              (costR_decCallR tx_scalar_u256_costR (costR_seq (hst _ _)
                (costR_of_cost (cost_assign _ _ _))))))))))))))))))

def bAuCont : Nat := 1458745352811
def bAuExit : Nat := 2174159385566
def bAuthFast : Nat := 1 + 743331320004 + (1 + 2 + (2097152 * (bAuCont + 1) + bAuExit + 1 + 0))

theorem authorizationCostFast : CalleeCost σ guestCtx (nm "decode_authorizations") bAuthFast := by
  intro vs body callee rs hl
  obtain ⟨ps, he⟩ := lookupCode_some hl
  rw [guestCtx_code, code_decode_authorizations] at he
  have same : body = auBody := (congrArg (fun row => row.2.1) (Option.some.inj he)).symm
  subst body
  exact decoder_fast_cost (lst := nm "lst") (buf := nm "recs") (i := nm "i") (size := 120)
    (capS := 2097152) (Bc := bAuCont) (Be := bAuExit) (T := 0) (body := auLoop) (tail := auRet)
    (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
    slicesPrice' allocPrice'
    (keepsB_sound _ _ (by decide)) (stepsB_sound _ true _ (by decide))
    (costR_mono auLoop_costR (by decide) (by decide))
    auLoop_noContBad (cost_return _)

/-! ## 6. `acLoop` (`decode_access_list`: `30.60e18`, `2.37×` drop!) -/

private theorem acFin_cost : Cost σ guestCtx acFin 0 := by
  unfold acFin acSt
  exact (cost_dec (cost_seq (cost_store _ _) (cost_seq (cost_store _ _)
    (cost_seq (cost_store _ _) (cost_assign _ _ _))))).mono (by omega)

def bAcSlotsCont : Nat := 1 + 743331320004 + (1 + 2 + (15728640 * (bFixedIterContFast + 1) + 0))
def bAcSlotsExit : Nat := 1 + 743331320004 + (1 + 2 + (15728640 * (bFixedIterContFast + 1) + bFixedIterExitFast + 1 + 0))

private theorem acSlots_costR : CostR (fun _ : State σ => True) acSlots bAcSlotsCont bAcSlotsExit :=
  decoder_fixed_costR (lst := nm "slots") (buf := nm "keys") (i := nm "j") (v := nm "k")
    (cap := 15728640) (tail := acFin) (by decide) (by decide) (by decide) (by decide) (by decide)
    sliceReturns' slicesPrice' allocPrice' acFin_cost

private theorem acLoop_noContBad (s : State σ) (A0 : BitVec 64) (hs : InCtx s guestCtx)
    (hrecs : s.locals.lookup (nm "recs") = some (.val (.word A0)))
    (hi : s.locals.lookup (nm "i") = some (.val (.word 0)))
    (hbad : ¬ guestCtx.memaddrs A0) (hg : Good (evaluateHOLFiniteState s acLoop).1) :
    ¬ IsCont (evaluateHOLFiniteState s acLoop).1 := by
  have hQ : Hoare σ guestCtx
      (fun t => t.locals.lookup (nm "recs") = some (.val (.word A0)) ∧
        t.locals.lookup (nm "i") = some (.val (.word 0)))
      acLoop (fun r _ => ¬ IsCont r) := by
    have hns : ∀ (r : Option (PanSemResultExact 64)) (t : State σ) (L : HolFiniteMapExact MlS (ValueHOL 64)), (¬ IsCont r) → (¬ IsCont r) :=
      fun _ _ _ h => h
    unfold acLoop acEnt acAddr acSl1 acSlots acKeys acG
    refine hoare_decCallL (funSpec_true _) hns fun t _ ⟨hr1, hi1⟩ _ _ _ _ _ _ _ _ => ?_
    refine hoare_seq (R := fun r u => r = none ∧ u.locals.lookup (nm "recs") = some (.val (.word A0)) ∧
        u.locals.lookup (nm "i") = some (.val (.word 0)))
      (hoare_ite hoare_raise (hoare_skip fun u _ h => ⟨rfl, by rw [h.1, lk_set_ne _ _ (by decide)]; exact hr1,
        by rw [h.1, lk_set_ne _ _ (by decide)]; exact hi1⟩))
      (fun r _ _ hne _ h => absurd h.1 hne) ?_
    refine hoare_decCallL (funSpec_true _) hns fun t2 _ ⟨_, hr2, hi2⟩ _ _ _ _ _ _ _ _ => ?_
    refine hoare_seq (R := fun r u => r = none ∧ u.locals.lookup (nm "recs") = some (.val (.word A0)) ∧
        u.locals.lookup (nm "i") = some (.val (.word 0)))
      (hoare_ite hoare_raise (hoare_skip fun u _ h => ⟨rfl, by rw [h.1, lk_set_ne _ _ (by decide)]; exact hr2,
        by rw [h.1, lk_set_ne _ _ (by decide)]; exact hi2⟩))
      (fun r _ _ hne _ h => absurd h.1 hne) ?_
    refine hoare_decCallL (funSpec_true _) hns fun t3 _ ⟨_, hr3, hi3⟩ _ _ _ vaddr _ _ _ hsh_addr => ?_
    refine hoare_decCallL (funSpec_true _) hns fun t4 _ ht4 _ _ _ _ _ _ _ _ => ?_
    refine hoare_decCallL (funSpec_true _) hns fun t5 _ ht5 _ _ _ _ _ _ _ _ => ?_
    refine hoare_decCallL (funSpec_true _) hns fun t6 _ ht6 _ _ _ _ _ _ _ _ => ?_
    refine hoare_decL hns fun t7 _ ht7 _ _ _ => ?_
    have hKeepRecs : Keeps σ (nm "recs") acInner := keepsB_sound _ _ (by decide)
    have hKeepI : Keeps σ (nm "i") acInner := keepsB_sound _ _ (by decide)
    have hKeepAddr : Keeps σ (nm "addr") acInner := keepsB_sound _ _ (by decide)
    have hNoContW : NoCont σ acInner := noContB_sound _ (by decide)
    refine hoare_seq (R := fun r u => (r = none ∧ u.locals.lookup (nm "recs") = some (.val (.word A0)) ∧
        u.locals.lookup (nm "i") = some (.val (.word 0)) ∧ u.locals.lookup (nm "addr") = some vaddr) ∨ ¬ IsCont r) ?_
      (fun r _ _ hne _ h => h.elim (fun h1 => absurd h1.1 hne) id) ?_
    · intro u _ hu _
      cases hres : (evaluateHOLFiniteState u acInner).1 with
      | none =>
        have hrr : u.locals.lookup (nm "recs") = some (.val (.word A0)) := by
          rw [hu, lk_set_ne _ _ (by decide), ht7, lk_set_ne _ _ (by decide), ht6, lk_set_ne _ _ (by decide),
              ht5, lk_set_ne _ _ (by decide), ht4, lk_set_ne _ _ (by decide)]
          exact hr3
        have hii : u.locals.lookup (nm "i") = some (.val (.word 0)) := by
          rw [hu, lk_set_ne _ _ (by decide), ht7, lk_set_ne _ _ (by decide), ht6, lk_set_ne _ _ (by decide),
              ht5, lk_set_ne _ _ (by decide), ht4, lk_set_ne _ _ (by decide)]
          exact hi3
        have haa : u.locals.lookup (nm "addr") = some vaddr := by
          rw [hu, lk_set_ne _ _ (by decide), ht7, lk_set_ne _ _ (by decide), ht6, lk_set_ne _ _ (by decide),
              ht5, lk_set_ne _ _ (by decide), ht4]
          exact lk_set_self _ _ _
        exact Or.inl ⟨rfl, (hKeepRecs u (Or.inl hres)).trans hrr, (hKeepI u (Or.inl hres)).trans hii,
          (hKeepAddr u (Or.inl hres)).trans haa⟩
      | some r' =>
        right
        rintro (h | h)
        · cases h
        · exact hNoContW u (hres.trans h)
    · unfold acFin acSt
      refine hoare_decL hns fun u _ hpre vrec hvrec _ => ?_
      have ⟨_, hru, hiu, haa⟩ := hpre.resolve_right (fun h => h (Or.inl rfl))
      rw [ev_add2 (ev_lw hru) (ev_mul2 (ev_lw hiu) (ev_cw _ 24))] at hvrec
      have hz : A0 + (0 : BitVec 64) * BitVec.ofNat 64 24 = A0 := by bv_omega
      rw [hz] at hvrec; cases hvrec
      refine hoare_seq (R := fun _ _ => False) ?_ (fun _ _ _ _ _ h => h.elim) (fun _ _ h => h.elim)
      refine hoare_store_bad hbad (fun u2 hu2 => ?_) (fun u2 val hu2 hval => ?_)
      · rw [hu2]
        have hrec : (setVarHOLFinite (nm "rec") (.val (.word A0)) u).locals.lookup (nm "rec") =
            some (.val (.word A0)) := lk_set_self _ _ _
        rw [ev_add2 (ev_lw hrec) (ev_cw _ 0), BitVec.add_zero]
      · rw [hu2] at hval
        have ha2 : ev (setVarHOLFinite (nm "rec") (.val (.word A0)) u) (lv (nm "addr")) = some vaddr := by
          rw [ev_lv, lk_set_ne _ _ (by decide)]; exact haa
        rw [ha2] at hval; cases hval
        obtain ⟨w, rfl⟩ := val_of_shapeEq_one' hsh_addr
        simp [flattenHOL]
  intro hcont
  exact hQ s hs ⟨hrecs, hi⟩ (by rcases hcont with h | h <;> rw [h] <;> trivial) hcont

private theorem acLoop_costR :
    CostR (fun _ : State σ => True) acLoop
      (1 + bRiUncond + (0 + (1 + 743331320004 + (0 +
        (1 + bTxfNorm + (1 + FastRlpOrd.bTxListItemOrd + bAcSlotsCont))))))
      (max (1 + bRiUncond) (1 + bRiUncond + max 0 (0 +
        max (1 + 743331320004) (1 + 743331320004 + max 0 (0 +
          max (1 + bTxfExit) (1 + bTxfNorm +
            max (1 + FastRlpOrd.bTxListItemOrd) (1 + FastRlpOrd.bTxListItemOrd + bAcSlotsExit))))))) := by
  have hri : CalleeCostR (σ := σ) (nm "rlp_item") bRiUncond bRiUncond :=
    calleeCostR_of_calleeCost ((show InitECandidate.Solver.Rlp.TwFast16.bRiOrd = bRiUncond by decide) ▸
      InitECandidate.Solver.Rlp.TwFast16.ri_callee_ord)
  have hsl : CalleeCostR (σ := σ) (nm "rlp_list_to_slices") 743331320004 743331320004 :=
    calleeCostR_of_calleeCost slicesPrice'
  have hli : CalleeCostR (σ := σ) (nm "tx_list_item") FastRlpOrd.bTxListItemOrd FastRlpOrd.bTxListItemOrd :=
    calleeCostR_of_calleeCost FastRlpOrd.tx_list_item_ord
  have hg : ∀ x f c, CostR (fun _ : State σ => True) (acG x f c) 0 0 :=
    fun x f c => costR_of_cost (cost_ite (cost_raise _ _) cost_skip)
  unfold acLoop acEnt acAddr acSl1
  exact costR_decCallR hri (costR_seq (hg _ _ _) (costR_decCallR hsl (costR_seq (hg _ _ _)
    (costR_decCallR tx_fixed_bytes_costR (costR_decCallR hli acSlots_costR)))))

def bAcCont : Nat := 2918025478925
def bAcExit : Nat := 3633439511495
def bAccFast : Nat := 1 + 743331320004 + (1 + 2 + (10485760 * (bAcCont + 1) + bAcExit + 1 + 0))

theorem accessCostFast : CalleeCost σ guestCtx (nm "decode_access_list") bAccFast := by
  intro vs body callee rs hl
  obtain ⟨ps, he⟩ := lookupCode_some hl
  rw [guestCtx_code, code_decode_access_list] at he
  have same : body = acBody := (congrArg (fun row => row.2.1) (Option.some.inj he)).symm
  subst body
  exact decoder_fast_cost (lst := nm "lst") (buf := nm "recs") (i := nm "i") (size := 24)
    (capS := 10485760) (Bc := bAcCont) (Be := bAcExit) (T := 0) (body := acLoop) (tail := acRet)
    (by decide) (by decide) (by decide) (by decide) (by decide) (by decide)
    slicesPrice' allocPrice'
    (keepsB_sound _ _ (by decide)) (stepsB_sound _ true _ (by decide))
    (costR_mono acLoop_costR (by decide) (by decide))
    acLoop_noContBad (cost_return _)

#eval ("bBlobFast", bBlobFast)
#eval ("bAuthFast", bAuthFast)
#eval ("bAccFast", bAccFast)
#print axioms blobCostFast
#print axioms authorizationCostFast
#print axioms accessCostFast

end PayloadDecoder.AuthAccFast
