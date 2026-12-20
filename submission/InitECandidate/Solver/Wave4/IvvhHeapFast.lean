import InitECandidate.Solver.Improvements.HeapCharge.FreshTxHeap
import InitECandidate.Solver.Improvements.AcceptedExactWhileCost
import InitECandidate.Solver.PayloadDecoder.VersionedHashFast
import InitECandidate.Solver.MemSafe.Rec.TxDec
import InitECandidate.Solver.MemSafe.Exb.IvvhCode

/-!
# Wave 4: Heap-ranked `is_valid_versioned_hashes` (`Att.cIvvh`: `529.4e24 → 21.18e24`, **`25×` drop**, saves `508.2e24`!)

1. **`hpOkProg`**: decidable syntactic checker verifying that a program never assigns to global
   `heap_ptr` directly and only calls functions in a closed set `S` (plus `alloc` and `trap_with`),
   including exception handlers (needed for `rlp_validate_items`).
   By well-founded induction on `(k, sizeOf p)`, any `Good` execution of such a program advances
   the heap frontier monotonically (`Frontier x s → ∃ y ≥ x, Frontier y t`).
2. **`decode_transaction_hp400`**: `decode_transaction_rlp` starts with `alloc(400)`, and its
   remaining body + all 30 transitive non-`alloc`/`trap_with` callees satisfy `hpOkProg`. Hence
   every returning call to `decode_transaction` satisfies `Frontier x s → ∃ y ≥ x + 400, Frontier y t`.
3. **`ivvh_cost_heap`**: ranking `ivLoop` by `μ s = (heapEnd - frontier s) / 400 + 1` bounds
   `is_valid_versioned_hashes` by `629,146 * (outerPriceFast + 1) = 21.18 × 10^24` (vs `529.38 × 10^24`).
-/

set_option autoImplicit false
set_option maxRecDepth 400000
set_option maxHeartbeats 8000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Wave4.IvvhHeapFast
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Spec.Inv
open InitECandidate.Solver.MemSafe (heapBase)
open InitECandidate.Solver.MemSafe.Exb (ivBody ivLoop ivOuter ivBlob ivTail code_ivvh)
open InitECandidate.Solver.MemSafe.Rec (txdBody txdTry code_decode_transaction txrBody code_decode_transaction_rlp)
open FreshTxHeap.A (Frontier)

variable {σ : Type}

/-! ## 1. Syntactic heap-monotonicity checker (`hpOkProg`) -/

def hpOkTarget : Option (VarKind × MlS) → Bool
  | none => true
  | some (.local, _) => true
  | some (.global, g) => g != hpN

def hpOkCall (S : List MlS) (f : MlS) : Bool :=
  f == nm "alloc" || f == nm "trap_with" || S.contains f

def hpOkProg (S : List MlS) : ProgHOL 64 → Bool
  | .assign .global g _ => g != hpN
  | .call none f _ => hpOkCall S f
  | .call (some (tg, none)) f _ => hpOkTarget tg && hpOkCall S f
  | .call (some (tg, some (_, _, h))) f _ => hpOkTarget tg && hpOkCall S f && hpOkProg S h
  | .decCall _ _ f _ k => hpOkCall S f && hpOkProg S k
  | .seq a b => hpOkProg S a && hpOkProg S b
  | .ite _ a b => hpOkProg S a && hpOkProg S b
  | .while _ b => hpOkProg S b
  | .dec _ _ _ b => hpOkProg S b
  | .extCall _ _ _ _ _ => false
  | .shMemLoad _ _ _ _ => false
  | .shMemStore _ _ _ => false
  | _ => true

/-- `trap_with` never modifies `heap_ptr` (it only raises `TrapErr` or `finalFfi`). -/
private theorem trap_with_hp_mono :
    FunSpec σ guestCtx (nm "trap_with")
      (fun _ s r t => Good (some r) → ∀ x, Frontier x s → ∃ y, x ≤ y ∧ Frontier y t) := by
  refine FunSpec.mono (MemSafe.funSpec_trap_with guestCtx_code) fun vs s r t hT hg x ⟨w, hw, hwx, hb, h8⟩ => ?_
  have hgl : t.globals = s.globals := (hT hg).2.2
  exact ⟨x, le_rfl, w, by rw [hgl]; exact hw, hwx, hb, h8⟩

/-- `alloc` preserves/advances `Frontier x` on EVERY `Good` execution (both returning and abnormal). -/
private theorem alloc_hp_mono_all :
    FunSpec σ guestCtx (nm "alloc")
      (fun _ s r t => Good (some r) → ∀ x, Frontier x s → ∃ y, x ≤ y ∧ Frontier y t) := by
  intro vs body callee rs hl s hs hloc r hr hg x hFx
  cases r with
  | returned v =>
    obtain ⟨w, hw, hwx, hb, h8⟩ := hFx
    have hR := funSpec_alloc (σ := σ) guestCtx_code vs body callee rs hl s hs hloc (.returned v) hr v rfl
    obtain ⟨N, P, Q, _, hw', _, hQ, _, _, hNle, hq, hend⟩ := hR
    rw [hw] at hw'; cases hw'
    have hsub : (BitVec.ofNat 64 Inv.heapEnd - w).toNat = Inv.heapEnd - w.toNat := by
      rw [BitVec.toNat_sub_of_le (by
        show w.toNat ≤ (BitVec.ofNat 64 Inv.heapEnd).toNat
        simp [Inv.heapEnd] at hb ⊢; omega)]
      simp [Inv.heapEnd]
    rw [hsub] at hNle
    have hhe : Inv.heapEnd = 2952790016 := rfl
    have hwb' : w.toNat ≤ 2952790016 := by rw [hwx, ← hhe]; exact hb
    have hNle' : N.toNat ≤ 2952790016 - w.toNat := by rwa [hhe] at hNle
    have hsum : (w + (N + BitVec.ofNat 64 7)).toNat = w.toNat + N.toNat + 7 := by
      have hN7 : (N + BitVec.ofNat 64 7).toNat = N.toNat + 7 := by
        rw [BitVec.toNat_add, show (BitVec.ofNat 64 7).toNat = 7 from rfl, Nat.mod_eq_of_lt (by omega)]
      rw [BitVec.toNat_add, hN7, Nat.mod_eq_of_lt (by omega)]; omega
    rw [hsum] at hq
    exact ⟨Q.toNat, by omega, Q, hQ, rfl, hend, by omega⟩
  | _ =>
    obtain ⟨w, hw, hwx, hb, h8⟩ := hFx
    rw [guestCtx_code] at hl
    obtain ⟨rfl, -, -⟩ := lookupCode_one MemSafe.AllocImpl.code_alloc hl
    have hSk : HoareG σ guestCtx (fun u => u = s) MemSafe.AllocImpl.heapAllocBody
        (fun ro t => ∀ r', ro = some r' → (∀ v, r' ≠ .returned v) → t.globals = s.globals) :=
      MemSafe.AllocImpl.hoareG_allocSkel (σ := σ) guestCtx_code (P0 := w) hw
        (fun r' t' _ _ hgl r'' hr'' _ => by cases hr''; exact hgl)
        (fun _ _ _ _ _ _ _ _ _ _ r'' hr'' hnr => by cases hr''; exact absurd rfl (hnr _))
    have hgl := hSk s hs rfl (by rw [hr]; exact hg) _ hr (by intro v hv; cases hv)
    exact ⟨x, le_rfl, w, by rw [hgl]; exact hw, hwx, hb, h8⟩

/-- Well-founded induction on `(k, sizeOf p)`: if every function in `S` satisfies `hpOkProg S`,
then any `p` with `hpOkProg S p = true` advances `Frontier` monotonically on every `Good` run. -/
theorem hpOkProg_sound {S : List MlS}
    (hS : ∀ f ∈ S, ∃ ps body rs, guestCode f = some (ps, body, rs) ∧ hpOkProg S body = true)
    (k : Nat) (p : ProgHOL 64) (hp : hpOkProg S p = true)
    (s : MemSafe.State σ) (hclk : s.clock ≤ k) (hs : InCtx s guestCtx)
    (x : Nat) (hFx : Frontier x s)
    (hgood : Good (evaluateHOLFiniteState s p).1) :
    ∃ y, x ≤ y ∧ Frontier y (evaluateHOLFiniteState s p).2 := by
  have hCallF : ∀ (f : MlS) (vs : List (ValueHOL 64)) (body : ProgHOL 64)
      (callee : HolFiniteMapExact MlS (ValueHOL 64)) (rs : ShapeHOL),
      hpOkCall S f = true → s.clock ≠ 0 →
      lookupCodeHOLFinite guestCtx.code.lookup f vs = some (body, callee, rs) →
      ∀ rb st, evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body = (some rb, st) →
      Good (some rb) → ∃ y, x ≤ y ∧ Frontier y st := by
    intro f vs body callee rs hf hclk0 hlk rb st hbe hgb
    unfold hpOkCall at hf
    simp only [Bool.or_eq_true, beq_iff_eq, List.contains_eq_mem] at hf
    rcases hf with (rfl | rfl) | hfS
    · have hres1 : (evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body).1 = some rb := by rw [hbe]
      have hm := alloc_hp_mono_all vs body callee rs hlk (callEntryStateHOLFinite s callee) hs rfl
        rb hres1 hgb x hFx
      simpa [hbe] using hm
    · have hres1 : (evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body).1 = some rb := by rw [hbe]
      have hm := trap_with_hp_mono vs body callee rs hlk (callEntryStateHOLFinite s callee) hs rfl
        rb hres1 hgb x hFx
      simpa [hbe] using hm
    · obtain ⟨ps, b0, rs0, hgf, hokb⟩ := hS f (of_decide_eq_true hfS)
      obtain ⟨_, hc⟩ := lookupCode_some hlk
      rw [guestCtx_code, hgf] at hc
      have hbeq : body = b0 := (congrArg (fun e => e.2.1) (Option.some.inj hc)).symm
      subst hbeq
      have hlt : (callEntryStateHOLFinite s callee).clock < k := by
        simp only [callEntryStateHOLFinite]; omega
      have h1 := hpOkProg_sound hS (callEntryStateHOLFinite s callee).clock body hokb
        (callEntryStateHOLFinite s callee) le_rfl hs x hFx (by rw [hbe]; exact hgb)
      simpa [hbe] using h1
  match p with
  | .skip =>
    rw [evaluateHOLFiniteState_skip]; exact ⟨x, le_rfl, hFx⟩
  | .break =>
    rw [evaluateHOLFiniteState_eq_evaluate_def]; exact ⟨x, le_rfl, hFx⟩
  | .continue =>
    rw [evaluateHOLFiniteState_eq_evaluate_def]; exact ⟨x, le_rfl, hFx⟩
  | .tick =>
    rw [evaluateHOLFiniteState_eq_evaluate_def] at hgood ⊢; dsimp only at hgood ⊢
    split at hgood
    · exact absurd rfl hgood.1
    · rw [if_neg (by assumption)]; exact ⟨x, le_rfl, hFx⟩
  | .annot _ _ =>
    rw [evaluateHOLFiniteState_eq_evaluate_def]; exact ⟨x, le_rfl, hFx⟩
  | .return e =>
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    repeat' (first | split | exact ⟨x, le_rfl, hFx⟩)
  | .raise _ _ =>
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    repeat' (first | split | exact ⟨x, le_rfl, hFx⟩)
  | .store _ _ =>
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    repeat' (first | split | exact ⟨x, le_rfl, hFx⟩)
  | .store32 _ _ =>
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    repeat' (first | split | exact ⟨x, le_rfl, hFx⟩)
  | .storeByte _ _ =>
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    repeat' (first | split | exact ⟨x, le_rfl, hFx⟩)
  | .primitive _ _ _ =>
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    repeat' split
    all_goals exact ⟨x, le_rfl, hFx⟩
  | .extCall _ _ _ _ _ => simp [hpOkProg] at hp
  | .shMemLoad _ _ _ _ => simp [hpOkProg] at hp
  | .shMemStore _ _ _ => simp [hpOkProg] at hp
  | .assign kv g e =>
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    split
    · exact ⟨x, le_rfl, hFx⟩
    · rename_i v hv
      cases kv with
      | «local» => split <;> exact ⟨x, le_rfl, hFx⟩
      | global =>
        simp only [hpOkProg, bne_iff_ne] at hp
        split
        · obtain ⟨w, hw, hwx, hwb, hw8⟩ := hFx
          refine ⟨x, le_rfl, w, ?_, hwx, hwb, hw8⟩
          simp only [setKvarHOLFinite, setGlobalHOLFinite]
          rw [lookup_update_ne _ _ hp]; exact hw
        · exact ⟨x, le_rfl, hFx⟩
  | .dec n sh e b =>
    simp only [hpOkProg] at hp
    revert hgood
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    split
    · intro _; exact ⟨x, le_rfl, hFx⟩
    · rename_i v hv
      split
      · intro hg
        have h1 := hpOkProg_sound hS k b hp (setVarHOLFinite n v s) hclk hs x hFx hg
        simpa [setVarHOLFinite, Frontier] using h1
      · intro _; exact ⟨x, le_rfl, hFx⟩
  | .ite c a b =>
    simp only [hpOkProg, Bool.and_eq_true] at hp
    revert hgood
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    split
    · split
      · intro hg; exact hpOkProg_sound hS k b hp.2 s hclk hs x hFx hg
      · intro hg; exact hpOkProg_sound hS k a hp.1 s hclk hs x hFx hg
    · intro _; exact ⟨x, le_rfl, hFx⟩
  | .seq a b =>
    simp only [hpOkProg, Bool.and_eq_true] at hp
    revert hgood
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    cases h1 : evaluateHOLFiniteState s a with
    | mk r1 t1 =>
      dsimp only
      cases r1 with
      | none =>
        intro hg2
        have ht1 : InCtx t1 guestCtx := by have := inCtx_eval hs a; rwa [h1] at this
        have hclk1 : t1.clock ≤ k := by
          have := evaluateHOLFiniteState_clock_le s a; rw [h1] at this; dsimp only at this; omega
        obtain ⟨y, hxy, hFy⟩ := hpOkProg_sound hS k a hp.1 s hclk hs x hFx (by rw [h1]; simp [Good])
        rw [h1] at hFy; dsimp only at hFy
        obtain ⟨z, hyz, hFz⟩ := hpOkProg_sound hS k b hp.2 t1 hclk1 ht1 y hFy hg2
        exact ⟨z, le_trans hxy hyz, hFz⟩
      | some r =>
        intro hg1
        have h := hpOkProg_sound hS k a hp.1 s hclk hs x hFx (by rw [h1]; exact hg1)
        simpa [h1] using h
  | .while c b =>
    simp only [hpOkProg] at hp
    revert hgood
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    split
    · rename_i v hv
      split
      · split
        · intro hg; exact absurd rfl hg.1
        · rename_i hclk0
          cases h1 : evaluateHOLFiniteState (decClockHOLFinite s) b with
          | mk r1 t1 =>
            dsimp only
            have ht1 : InCtx t1 guestCtx := by have := inCtx_eval (s := decClockHOLFinite s) hs b; rwa [h1] at this
            have hlt1 : t1.clock < k := by
              have := evaluateHOLFiniteState_clock_le (decClockHOLFinite s) b
              rw [h1] at this; simp only [decClockHOLFinite] at this; omega
            cases r1 with
            | none =>
              intro hg2
              obtain ⟨y, hxy, hFy⟩ := hpOkProg_sound hS (decClockHOLFinite s).clock b hp
                (decClockHOLFinite s) le_rfl hs x hFx (by rw [h1]; simp [Good])
              rw [h1] at hFy; dsimp only at hFy
              obtain ⟨z, hyz, hFz⟩ := hpOkProg_sound hS t1.clock (.while c b) (by simpa [hpOkProg] using hp)
                t1 le_rfl ht1 y hFy hg2
              exact ⟨z, le_trans hxy hyz, hFz⟩
            | some r =>
              cases r with
              | «continue» =>
                intro hg2
                obtain ⟨y, hxy, hFy⟩ := hpOkProg_sound hS (decClockHOLFinite s).clock b hp
                  (decClockHOLFinite s) le_rfl hs x hFx (by rw [h1]; simp [Good])
                rw [h1] at hFy; dsimp only at hFy
                obtain ⟨z, hyz, hFz⟩ := hpOkProg_sound hS t1.clock (.while c b) (by simpa [hpOkProg] using hp)
                  t1 le_rfl ht1 y hFy hg2
                exact ⟨z, le_trans hxy hyz, hFz⟩
              | «break» =>
                intro _
                obtain ⟨y, hxy, hFy⟩ := hpOkProg_sound hS (decClockHOLFinite s).clock b hp
                  (decClockHOLFinite s) le_rfl hs x hFx (by rw [h1]; simp [Good])
                rw [h1] at hFy; dsimp only at hFy
                exact ⟨y, hxy, hFy⟩
              | returned v' =>
                intro _
                obtain ⟨y, hxy, hFy⟩ := hpOkProg_sound hS (decClockHOLFinite s).clock b hp
                  (decClockHOLFinite s) le_rfl hs x hFx (by rw [h1]; simp [Good])
                rw [h1] at hFy; dsimp only at hFy
                exact ⟨y, hxy, hFy⟩
              | exception eid ev =>
                intro hg
                obtain ⟨y, hxy, hFy⟩ := hpOkProg_sound hS (decClockHOLFinite s).clock b hp
                  (decClockHOLFinite s) le_rfl hs x hFx (by rw [h1]; exact hg)
                rw [h1] at hFy; dsimp only at hFy
                exact ⟨y, hxy, hFy⟩
              | finalFfi ev =>
                intro hg
                obtain ⟨y, hxy, hFy⟩ := hpOkProg_sound hS (decClockHOLFinite s).clock b hp
                  (decClockHOLFinite s) le_rfl hs x hFx (by rw [h1]; exact hg)
                rw [h1] at hFy; dsimp only at hFy
                exact ⟨y, hxy, hFy⟩
              | timeOut => intro hg; exact absurd rfl hg.1
              | error => intro hg; exact absurd rfl hg.2
      · intro _; exact ⟨x, le_rfl, hFx⟩
    · intro _; exact ⟨x, le_rfl, hFx⟩
  | .decCall rn sh f args k' =>
    simp only [hpOkProg, Bool.and_eq_true] at hp
    revert hgood
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    split
    · intro _; exact ⟨x, le_rfl, hFx⟩
    · rename_i vs hvs
      rw [hs.1]
      split
      · intro _; exact ⟨x, le_rfl, hFx⟩
      · rename_i body callee rs hlk
        split
        · intro hg; exact absurd rfl hg.1
        · rename_i hclk0
          cases hbe : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
          | mk rb st =>
            dsimp only
            cases rb with
            | none => intro hg; exact absurd rfl hg.2
            | some r =>
              cases r with
              | returned v =>
                dsimp only; split
                · intro hg2
                  obtain ⟨y, hxy, hFy⟩ := hCallF f vs body callee rs hp.1 hclk0 hlk (.returned v) st hbe (by simp [Good])
                  have hst : InCtx st guestCtx := by have := inCtx_eval (s := callEntryStateHOLFinite s callee) hs body; rwa [hbe] at this
                  have hclk1 : st.clock ≤ k := by
                    have := evaluateHOLFiniteState_clock_le (callEntryStateHOLFinite s callee) body
                    rw [hbe] at this; simp only [callEntryStateHOLFinite] at this; omega
                  obtain ⟨z, hyz, hFz⟩ := hpOkProg_sound hS k k' hp.2
                    (setVarHOLFinite rn v { st with locals := s.locals }) hclk1 hst y hFy hg2
                  exact ⟨z, le_trans hxy hyz, hFz⟩
                · intro hg; exact absurd rfl hg.2
              | exception eid ev =>
                intro hg
                exact hCallF f vs body callee rs hp.1 hclk0 hlk (.exception eid ev) st hbe hg
              | finalFfi ev =>
                intro hg
                exact hCallF f vs body callee rs hp.1 hclk0 hlk (.finalFfi ev) st hbe hg
              | timeOut => intro hg; exact absurd rfl hg.1
              | error => intro hg; exact absurd rfl hg.2
              | «break» => intro hg; exact absurd rfl hg.2
              | «continue» => intro hg; exact absurd rfl hg.2
  | .call ret f args =>
    revert hgood
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    split
    · intro _; exact ⟨x, le_rfl, hFx⟩
    · rename_i vs hvs
      rw [hs.1]
      split
      · intro _; exact ⟨x, le_rfl, hFx⟩
      · rename_i body callee rs hlk
        split
        · intro hg; exact absurd rfl hg.1
        · rename_i hclk0
          cases hbe : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
          | mk rb st =>
            cases ret with
            | none =>
              simp only [hpOkProg] at hp
              cases rb with
              | none => intro hg; exact absurd rfl hg.2
              | some r =>
                cases r with
                | returned v =>
                  dsimp only; split
                  · intro _
                    exact hCallF f vs body callee rs hp hclk0 hlk (.returned v) st hbe (by simp [Good])
                  · intro hg; exact absurd rfl hg.2
                | exception eid ev =>
                  intro hg; exact hCallF f vs body callee rs hp hclk0 hlk (.exception eid ev) st hbe hg
                | finalFfi ev =>
                  intro hg; exact hCallF f vs body callee rs hp hclk0 hlk (.finalFfi ev) st hbe hg
                | timeOut => intro hg; exact absurd rfl hg.1
                | error => intro hg; exact absurd rfl hg.2
                | «break» => intro hg; exact absurd rfl hg.2
                | «continue» => intro hg; exact absurd rfl hg.2
            | some pair =>
              cases pair with
              | mk target handler =>
                have hfOk : hpOkTarget target = true ∧ hpOkCall S f = true ∧
                    (∀ eid v h, handler = some (eid, v, h) → hpOkProg S h = true) := by
                  cases handler with
                  | none =>
                    simp only [hpOkProg, Bool.and_eq_true] at hp
                    exact ⟨hp.1, hp.2, fun _ _ _ heq => by cases heq⟩
                  | some tr =>
                    rcases tr with ⟨eid, evn, h⟩
                    simp only [hpOkProg, Bool.and_eq_true] at hp
                    exact ⟨hp.1.1, hp.1.2, fun _ _ _ heq => by cases heq; exact hp.2⟩
                cases rb with
                | none => intro hg; exact absurd rfl hg.2
                | some r =>
                  cases r with
                  | returned v =>
                    dsimp only; split
                    · cases target with
                      | none =>
                        intro _
                        exact hCallF f vs body callee rs hfOk.2.1 hclk0 hlk (.returned v) st hbe (by simp [Good])
                      | some tg =>
                        rcases tg with ⟨kv, g⟩
                        dsimp only; split
                        · intro _
                          obtain ⟨y, hxy, hFy⟩ := hCallF f vs body callee rs hfOk.2.1 hclk0 hlk (.returned v) st hbe (by simp [Good])
                          cases kv with
                          | «local» => exact ⟨y, hxy, hFy⟩
                          | global =>
                            have hgn : g ≠ hpN := by simpa [hpOkTarget] using hfOk.1
                            obtain ⟨w, hw, hwx, hwb, hw8⟩ := hFy
                            refine ⟨y, hxy, w, ?_, hwx, hwb, hw8⟩
                            simp only [setKvarHOLFinite, setGlobalHOLFinite]
                            rw [lookup_update_ne _ _ hgn]; exact hw
                        · intro hg; exact absurd rfl hg.2
                    · intro hg; exact absurd rfl hg.2
                  | exception eid ev =>
                    cases handler with
                    | none =>
                      intro hg; exact hCallF f vs body callee rs hfOk.2.1 hclk0 hlk (.exception eid ev) st hbe hg
                    | some tr =>
                      rcases tr with ⟨eid', evn, h⟩
                      dsimp only; split
                      · split
                        · split
                          · intro hg2
                            obtain ⟨y, hxy, hFy⟩ := hCallF f vs body callee rs hfOk.2.1 hclk0 hlk (.exception eid ev) st hbe (by simp [Good])
                            have hst : InCtx st guestCtx := by have := inCtx_eval (s := callEntryStateHOLFinite s callee) hs body; rwa [hbe] at this
                            have hclk1 : st.clock < k := by
                              have := evaluateHOLFiniteState_clock_le (callEntryStateHOLFinite s callee) body
                              rw [hbe] at this; simp only [callEntryStateHOLFinite] at this; omega
                            have hokh := hfOk.2.2 eid' evn h rfl
                            obtain ⟨z, hyz, hFz⟩ := hpOkProg_sound hS st.clock h hokh
                              (setVarHOLFinite evn ev { st with locals := s.locals }) le_rfl hst y hFy hg2
                            exact ⟨z, le_trans hxy hyz, hFz⟩
                          · intro hg; exact absurd rfl hg.2
                        · intro hg; exact absurd rfl hg.2
                      · intro hg
                        exact hCallF f vs body callee rs hfOk.2.1 hclk0 hlk (.exception eid ev) st hbe hg
                  | finalFfi ev =>
                    intro hg; exact hCallF f vs body callee rs hfOk.2.1 hclk0 hlk (.finalFfi ev) st hbe hg
                  | timeOut => intro hg; exact absurd rfl hg.1
                  | error => intro hg; exact absurd rfl hg.2
                  | «break» => intro hg; exact absurd rfl hg.2
                  | «continue» => intro hg; exact absurd rfl hg.2
termination_by (k, sizeOf p)
decreasing_by
  all_goals simp_wf
  all_goals first
    | exact Prod.Lex.left _ _ (by simp only [callEntryStateHOLFinite, decClockHOLFinite] at *; omega)
    | exact Prod.Lex.right _ (by omega)

/-! ## 2. `decode_transaction` advances heap frontier by `≥ 400` bytes -/

def decodeTxFns : List MlS :=
  [nm "_rlp_validate_items_body", nm "bswap64", nm "decode_access_list",
   nm "decode_authorizations", nm "decode_blob_hashes", nm "memcpy", nm "memzero",
   nm "rlp_decode_fully", nm "rlp_fail", nm "rlp_item", nm "rlp_item_header",
   nm "rlp_item_total", nm "rlp_item_total_unchecked", nm "rlp_list_count",
   nm "rlp_list_to_slices", nm "rlp_read_length", nm "rlp_validate_items",
   nm "scratch_alloc", nm "scratch_mark", nm "scratch_release",
   nm "tx_bytes_item", nm "tx_fixed_bytes", nm "tx_list_item",
   nm "tx_scalar_item", nm "tx_scalar_u256", nm "tx_scalar_word",
   nm "tx_to_item", nm "u256_from_be", nm "tx_is_blob", nm "memeq"]

private theorem decodeTxFns_ok :
    decodeTxFns.all (fun f =>
      match guestCode f with
      | some (_, b, _) => hpOkProg decodeTxFns b
      | none => false) = true := by
  decide_cbv

private theorem decodeTxFns_all :
    ∀ f ∈ decodeTxFns, ∃ ps body rs, guestCode f = some (ps, body, rs) ∧ hpOkProg decodeTxFns body = true := by
  intro f hf
  have h := List.all_eq_true.mp decodeTxFns_ok f hf
  cases hg : guestCode f with
  | none => simp [hg] at h
  | some row => rcases row with ⟨ps, b, rs⟩; exact ⟨ps, b, rs, rfl, by simpa [hg] using h⟩

private theorem good_of_tracked {r : Option (PanSemResultExact 64)} (h : Tracked r) : Good r := by
  rcases r with _ | r
  · simp [Good]
  · cases r <;> simp [Tracked, Good] at h ⊢

private theorem decode_transaction_rlp_hp400 :
    FunSpec σ guestCtx (nm "decode_transaction_rlp")
      (fun _ s r t => ∀ x, Frontier x s → ∀ v, r = .returned v → ∃ y, x + 400 ≤ y ∧ Frontier y t) := by
  intro vs body callee rs hl s0 hs0 hloc r hr x hFx v hv
  subst hv
  obtain ⟨ps, hc⟩ := lookupCode_some hl
  rw [guestCtx_code, code_decode_transaction_rlp] at hc
  have hbody : body = txrBody := (congrArg (fun e => e.2.1) (Option.some.inj hc)).symm
  subst hbody
  have hH : Hoare σ guestCtx (Frontier x) txrBody
      (fun r' t => ∀ v', r' = some (.returned v') → ∃ y, x + 400 ≤ y ∧ Frontier y t) := by
    unfold txrBody
    refine hoare_seq (R := fun r' t => r' = none ∧ Frontier x t)
      (hoare_ite (fun s _ _ hg => by
        unfold MemSafe.Rec.txrErr at hg ⊢
        rw [evaluateHOLFiniteState_eq_evaluate_def] at hg ⊢; dsimp only at hg ⊢
        repeat' (split at hg <;> try exact hg.elim)) (hoare_skip fun _ _ h => ⟨rfl, h.1⟩))
      (fun _ _ _ hne _ h => absurd h.1 hne) ?_
    refine hoare_dec fun s1 _ h1 _ _ _ => ?_
    refine Mpt.Leaves.hoare_decCallL (funSpec_alloc guestCtx_code)
      (fun r' t L h => fun v' hv' => h v' hv') fun s2 _ hs2 avs havs cal vA st2 hR _ _ => ?_
    subst hs2
    rw [evs_cons (ev_cw _ 400) evs_nil] at havs; cases havs
    obtain ⟨w, hw, hwx, hb, h8⟩ := h1.2
    obtain ⟨N, P, Q, hvs', hw', _, hQ, _, _, _, hq, hend⟩ := hR vA rfl
    simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvs'
    subst N
    change s1.globals.lookup hpN = some (.val (.word P)) at hw'
    rw [hw] at hw'; cases hw'
    have hhe : Inv.heapEnd = 2952790016 := rfl
    have hnum : (w + ((BitVec.ofNat 64 400) + BitVec.ofNat 64 7)).toNat = w.toNat + 407 := by
      have hn : ((BitVec.ofNat 64 400) + BitVec.ofNat 64 7).toNat = 407 := rfl
      rw [BitVec.toNat_add, hn, Nat.mod_eq_of_lt (by omega)]
    rw [hnum] at hq
    have hF400 : Frontier (x + 400) (setVarHOLFinite (nm "tx") vA { st2 with locals := s1.locals }) :=
      ⟨Q, hQ, by omega, by omega, by omega⟩
    have hRestOk : hpOkProg decodeTxFns (match txrBody with
        | .seq _ (.dec _ _ _ (.decCall _ _ _ _ rest)) => rest
        | _ => .skip) = true := by decide_cbv
    intro u hu hu_eq hgood v' hv'
    rcases hu_eq.symm with rfl
    exact hpOkProg_sound decodeTxFns_all _ _ hRestOk _ le_rfl hu (x + 400) hF400 (good_of_tracked hgood)
  exact hH s0 hs0 hFx (by rw [hr]; simp [Good]) v hr

theorem decode_transaction_hp400 :
    FunSpec σ guestCtx (nm "decode_transaction")
      (fun _ s r t => ∀ x, Frontier x s → ∀ v, r = .returned v → ∃ y, x + 400 ≤ y ∧ Frontier y t) := by
  intro vs body callee rs hl s0 hs0 hloc r hr x hFx v hv
  subst hv
  obtain ⟨ps, hc⟩ := lookupCode_some hl
  rw [guestCtx_code, code_decode_transaction] at hc
  have hbody : body = txdBody := (congrArg (fun e => e.2.1) (Option.some.inj hc)).symm
  subst hbody
  have hH : Hoare σ guestCtx (Frontier x) txdBody
      (fun r' t => ∀ v', r' = some (.returned v') → ∃ y, x + 400 ≤ y ∧ Frontier y t) := by
    unfold txdBody txdTry
    refine hoare_dec fun _ _ h1 _ _ _ => ?_
    refine hoare_dec fun _ _ h2 _ _ _ => ?_
    refine hoare_seq (R := fun r' t => (r' = none → ∃ y, x + 400 ≤ y ∧ Frontier y t) ∧
        ∀ v', r' ≠ some (.returned v')) ?_
      (fun _ _ _ _ _ h v' hv' => absurd hv' (h.2 v'))
      (hoare_return fun _ _ h _ _ _ _ => h.1 rfl)
    intro s hs hs_eq hgood
    have hFs : Frontier x s := by subst hs_eq; subst h2; exact h1
    revert hgood
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    split
    · intro h; exact h.elim
    · rename_i vs' hvs'
      rw [hs.1]
      split
      · intro h; exact h.elim
      · rename_i bdy cl rs' hlk
        split
        · intro h; exact h.elim
        · cases hbe : evaluateHOLFiniteState (callEntryStateHOLFinite s cl) bdy with
          | mk rb st =>
            cases rb with
            | none => intro h; exact h.elim
            | some r' =>
              cases r' with
              | returned w =>
                dsimp only; split
                · split
                  · intro _
                    have hres1 : (evaluateHOLFiniteState (callEntryStateHOLFinite s cl) bdy).1 = some (.returned w) := by rw [hbe]
                    have hm := decode_transaction_rlp_hp400 vs' bdy cl rs' hlk (callEntryStateHOLFinite s cl)
                      ⟨hs.1, hs.2.1, hs.2.2⟩ rfl (.returned w) hres1 x hFs w rfl
                    simp only [hbe] at hm
                    exact ⟨fun _ => hm, fun _ h => by cases h⟩
                  · intro h; exact h.elim
                · intro h; exact h.elim
              | exception eid ev' =>
                dsimp only; split
                · intro h
                  rw [evaluateHOLFiniteState_eq_evaluate_def] at h ⊢
                  dsimp only at h ⊢
                  repeat' (split at h <;> try exact h.elim)
                · intro _; exact ⟨(fun h0 => by cases h0), (fun _ h0 => by cases h0)⟩
              | _ => intro h; exact h.elim
  exact hH s0 hs0 hFx (by rw [hr]; simp [Good]) v hr

/-! ## 3. Heap-ranked `is_valid_versioned_hashes` (`629,146` iterations vs `15,728,640`) -/

def IvvhPreH (vs : List (ValueHOL 64)) (s : MemSafe.State σ) : Prop :=
  ∃ x : Nat, heapBase ≤ x ∧ Frontier x s

abbrev ivvhBoundHeap : Nat := 629146 * (PayloadDecoder.outerPriceFast + 1)

private def hpOfF (s : MemSafe.State σ) : Nat :=
  match s.globals.lookup hpN with
  | some (.val (.word w)) => w.toNat
  | _ => Inv.heapEnd

private theorem hpOfF_of {x : Nat} {s : MemSafe.State σ} (h : Frontier x s) : hpOfF s = x := by
  obtain ⟨w, hw, hwx, _, _⟩ := h
  simp only [hpOfF, hw, hwx]

private theorem ivOuter_hp400 {x : Nat} :
    Hoare σ guestCtx (Frontier x) ivOuter
      (fun r t => r = none ∨ r = some .continue → ∃ y, x + 400 ≤ y ∧ Frontier y t) := by
  have hTailOk : hpOkProg decodeTxFns
      (.decCall (nm "isb") .one (nm "tx_is_blob") [lv (nm "tx")]
        (.seq (.ite (.cmp .notEqual (lv (nm "isb")) (cw 0)) ivBlob .skip)
          (.assign .local (nm "i") (.op .add [lv (nm "i"), cw 1])))) = true := by decide_cbv
  unfold ivOuter
  refine Mpt.Leaves.hoare_decCallL decode_transaction_hp400
    (fun _ _ _ h hr => h hr) fun s _ hFx _ _ _ vTx st hR _ _ => ?_
  obtain ⟨y, hxy, hFy⟩ := hR x hFx vTx rfl
  intro u hu hu_eq hgood _
  rcases hu_eq.symm with rfl
  obtain ⟨z, hyz, hFz⟩ := hpOkProg_sound decodeTxFns_all _ _ hTailOk _ le_rfl hu y hFy (good_of_tracked hgood)
  exact ⟨z, by omega, hFz⟩

theorem ivvh_cost_heap :
    Inv.CalleeCostP σ guestCtx (nm "is_valid_versioned_hashes") IvvhPreH ivvhBoundHeap := by
  have hTailCost : Cost σ guestCtx ivTail 0 := by
    unfold ivTail
    exact (cost_seq (cost_ite (cost_return _) cost_skip) (cost_return _)).mono (by omega)
  intro vs body callee rs hl s0 hs0 ⟨_, x0, hx0base, hFx0⟩ hg0
  obtain ⟨ps, hc⟩ := lookupCode_some hl
  rw [guestCtx_code, code_ivvh] at hc
  have hbody : body = ivBody := (congrArg (fun e => e.2.1) (Option.some.inj hc)).symm
  subst hbody
  let I : MemSafe.State σ → Prop := fun s => ∃ x : Nat, heapBase ≤ x ∧ Frontier x s
  let μ : MemSafe.State σ → Nat := fun s => (Inv.heapEnd - hpOfF s) / 400 + 1
  have hLoop : Inv.CostP σ guestCtx I ivLoop ivvhBoundHeap := by
    unfold ivLoop ivvhBoundHeap
    refine AcceptedExactWhileCost.costP_while_exact (I := I) μ 629146 (fun _ h => h) (fun _ => rfl)
      (Inv.costP_of_cost PayloadDecoder.outerCostFast) ?_ ?_ ?_ ?_
    · intro s hs ⟨⟨x, hxb, hFx⟩, _⟩ hgood hr
      obtain ⟨y, hxy, hFy⟩ := ivOuter_hp400 s hs hFx hgood hr
      exact ⟨y, by omega, hFy⟩
    · intro s _ ⟨x, hxb, hFx⟩ _
      have heq := hpOfF_of hFx
      obtain ⟨w, _, hwx, hwb, _⟩ := hFx
      change 2701131776 ≤ x at hxb
      change (2952790016 - hpOfF s) / 400 + 1 ≤ 629146
      rw [heq]; omega
    · intro _ _ _ _; exact Nat.zero_lt_succ _
    · intro k s hs ⟨⟨x, hxb, hFx⟩, _, hk⟩ hgood hr
      obtain ⟨y, hxy, hFy⟩ := ivOuter_hp400 s hs hFx hgood hr
      have hxEq := hpOfF_of hFx
      have hyEq := hpOfF_of hFy
      have hye : y ≤ 2952790016 := by
        obtain ⟨w, _, hwy, hwb, _⟩ := hFy; omega
      change (2952790016 - hpOfF s) / 400 + 1 = k at hk
      change (2952790016 - hpOfF (evaluateHOLFiniteState s ivOuter).2) / 400 + 1 < k
      rw [hxEq] at hk; rw [hyEq]; omega
  suffices H : Inv.CostP σ guestCtx I ivBody ivvhBoundHeap from H s0 hs0 ⟨x0, hx0base, hFx0⟩ hg0
  unfold ivBody
  refine Inv.costP_dec fun _ _ h _ _ _ => Inv.CostP.pre (P := I) ?_ (fun t _ ht => by subst ht; exact h)
  refine Inv.costP_dec fun _ _ h _ _ _ => Inv.CostP.pre (P := I) ?_ (fun t _ ht => by subst ht; exact h)
  refine Inv.costP_dec fun _ _ h _ _ _ => Inv.CostP.pre (P := I) ?_ (fun t _ ht => by subst ht; exact h)
  refine Inv.costP_dec fun _ _ h _ _ _ => Inv.CostP.pre (P := I) ?_ (fun t _ ht => by subst ht; exact h)
  refine Inv.costP_dec fun _ _ h _ _ _ => Inv.CostP.pre (P := I) ?_ (fun t _ ht => by subst ht; exact h)
  refine Inv.costP_dec fun _ _ h _ _ _ => Inv.CostP.pre (P := I) ?_ (fun t _ ht => by subst ht; exact h)
  refine Inv.costP_dec fun _ _ h _ _ _ => Inv.CostP.pre (P := I) ?_ (fun t _ ht => by subst ht; exact h)
  refine Inv.CostP.mono (B := ivvhBoundHeap + 0) ?_ (Nat.le_of_eq (Nat.add_zero _))
  exact Inv.costP_seq (R := fun _ => True) hLoop (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost hTailCost)

#eval ("ivvhBoundHeap", ivvhBoundHeap)
#print axioms decode_transaction_hp400
#print axioms ivvh_cost_heap

end InitECandidate.Solver.Wave4.IvvhHeapFast
