import InitECandidate.Solver.MemSafe.Ptx.F3mClose
import InitECandidate.Solver.MemSafe.Wg.CostBase
import InitECandidate.Solver.Tight2.HpAmort

/-!
# PtC: the cost kit, part 1 (the exact state after a binder, extracted from a Hoare rule)
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.MemSafe.PtC
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Frames InitECandidate.Solver.MemSafe.Entry
open InitECandidate.Solver.MemSafe.Ptx

variable {σ : Type}

/-- Base heap frontier `H0` at the entry of `process_transaction`.
    Threaded via typeclass inference through `CW'` so that the single call to
    `incorporate_tx_into_block` at the tail (`PtC/S13.lean`) can amortize its
    cost against `Tight2.hpPotPure` without needing `hpOf`-monotonicity proofs
    for intermediate steps in `PtC/S1..S12`. -/
class BaseHp where
  val : Nat

/-- Heap potential evaluated at a fixed frontier `h`. -/
def hpPotVal (h : Nat) : Nat :=
  InitECandidate.Solver.Tight2.hpU_pure * (MemSafe.heapEnd - h)

/-- Amortized cost of `c` starting from any state `s` and paying against a fixed
    upper-bound potential `hpPotVal H0`: on normal termination (`IsNorm`), we
    carry forward the final state's potential `hpPotPure t`; on abnormal exit
    (`¬ IsNorm`), we drop it. -/
def AmortFrom (H0 : Nat) (P : State σ → Prop) (c : ProgHOL 64) (B : Nat) : Prop :=
  ∀ s, InCtx s guestCtx → P s → Good (evaluateHOLFiniteState s c).1 →
    (InitECandidate.Solver.Wit.WstAmort.IsNorm (evaluateHOLFiniteState s c).1 →
      s.clock + InitECandidate.Solver.Tight2.hpPotPure (evaluateHOLFiniteState s c).2 ≤
        (evaluateHOLFiniteState s c).2.clock + hpPotVal H0 + B) ∧
    (¬ InitECandidate.Solver.Wit.WstAmort.IsNorm (evaluateHOLFiniteState s c).1 →
      s.clock ≤ (evaluateHOLFiniteState s c).2.clock + hpPotVal H0 + B)

theorem AmortFrom.pre {H0 : Nat} {P P' : State σ → Prop} {c : ProgHOL 64} {B : Nat}
    (h : AmortFrom H0 P c B) (hP : ∀ s : State σ, InCtx s guestCtx → P' s → P s) :
    AmortFrom H0 P' c B :=
  fun s hs hp hg => h s hs (hP s hs hp) hg

theorem AmortFrom.mono {H0 : Nat} {P : State σ → Prop} {c : ProgHOL 64} {B B' : Nat}
    (h : AmortFrom H0 P c B) (hle : B ≤ B') : AmortFrom H0 P c B' := by
  intro s hs hp hg
  obtain ⟨hn, ha⟩ := h s hs hp hg
  exact ⟨fun hN => by have := hn hN; omega, fun hA => by have := ha hA; omega⟩

/-- Cost (amortized against `BaseHp`) and Hoare facts together. -/
abbrev CW' [H0 : BaseHp] (P : State σ → Prop) (c : ProgHOL 64) (B : Nat)
    (Q : Option (PanSemResultExact 64) → State σ → Prop) : Prop :=
  AmortFrom H0.val P c B ∧ Hoare σ guestCtx P c Q

theorem cw_pre [BaseHp] {P P' : State σ → Prop} {c : ProgHOL 64} {B : Nat}
    {Q : Option (PanSemResultExact 64) → State σ → Prop}
    (h : CW' P c B Q) (hP : ∀ s : State σ, InCtx s guestCtx → P' s → P s) :
    CW' P' c B Q :=
  ⟨h.1.pre hP, hoare_pre h.2 hP⟩

theorem cw_post [BaseHp] {P : State σ → Prop} {c : ProgHOL 64} {B : Nat}
    {Q Q' : Option (PanSemResultExact 64) → State σ → Prop}
    (h : CW' P c B Q) (hQ : ∀ r (t : State σ), InCtx t guestCtx → Q r t → Q' r t) :
    CW' P c B Q' :=
  ⟨h.1, hoare_post h.2 fun _ t hc _ hq => hQ _ t hc hq⟩

theorem amortFrom_seq_left {H0 : Nat} {P P1 : State σ → Prop} {a b : ProgHOL 64} {Ba Bb : Nat}
    (ha : Inv.CostP σ guestCtx P a Ba) (hha : HN P a P1) (hb : AmortFrom H0 P1 b Bb) :
    AmortFrom H0 P (.seq a b) (Ba + Bb) := by
  intro s hs hp hg
  revert hg
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq a b)]
  have hctx := inCtx_eval hs a
  cases ho : evaluateHOLFiniteState s a with
  | mk r1 s1 =>
    simp only [ho] at hctx ⊢
    cases r1 with
    | none =>
      dsimp only
      intro hg2
      have h1 := ha s hs hp (by rw [ho]; simp [Good])
      rw [ho] at h1; dsimp only at h1
      have hP1 := (hha s hs hp (by rw [ho]; simp)).2
      rw [ho] at hP1
      obtain ⟨hn, ha2⟩ := hb s1 hctx hP1 hg2
      exact ⟨fun hN => by have := hn hN; omega, fun hA => by have := ha2 hA; omega⟩
    | some r =>
      dsimp only
      intro hg1
      cases r with
      | «break» | «continue» | returned _ =>
        have hnone := (hha s hs hp (by rw [ho]; trivial)).1
        rw [ho] at hnone; cases hnone
      | exception _ _ | finalFfi _ =>
        have h1 := ha s hs hp (by rw [ho]; exact hg1)
        rw [ho] at h1; dsimp only at h1
        refine ⟨fun hN => ?_, fun _ => by omega⟩
        rcases hN with h | ⟨_, h⟩ <;> cases h
      | timeOut => exact absurd rfl hg1.1
      | error => exact absurd rfl hg1.2

theorem cw_seq_eb [BaseHp] {P P1 : State σ → Prop} {a b : ProgHOL 64} {Ba Bb : Nat}
    {Q : Option (PanSemResultExact 64) → State σ → Prop}
    (ha : Eb.CW P a Ba (fun r t => r = none ∧ P1 t)) (hb : CW' P1 b Bb Q) :
    CW' P (.seq a b) (Ba + Bb) Q :=
  ⟨amortFrom_seq_left ha.1 ha.2 hb.1, hoare_seqP ha.2 hb.2⟩

theorem amortFrom_dec {H0 : Nat} {P : State σ → Prop} {n : MlS} {sh : ShapeHOL} {e : ExpHOL 64} {k : ProgHOL 64} {Bk : Nat}
    (hk : ∀ s : State σ, InCtx s guestCtx → P s → ∀ v, ev s e = some v →
      shapeEqHOL sh (shapeOfHOLExact v) = true →
      AmortFrom H0 (fun t => t = setVarHOLFinite n v s) k Bk) :
    AmortFrom H0 P (.dec n sh e k) Bk := by
  intro s hs hp hg
  revert hg
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.dec n sh e k)]
  dsimp only
  split
  · intro hg; simp [Good] at hg
  · rename_i v hev
    split
    · rename_i hsh
      intro hg
      have hev' : ev s e = some v := hev
      obtain ⟨hn, ha⟩ := hk s hs hp v hev' hsh (setVarHOLFinite n v s) (by exact hs) rfl hg
      exact ⟨fun hN => by
        have h1 := hn hN
        have hpot : InitECandidate.Solver.Tight2.hpPotPure
            { (evaluateHOLFiniteState (setVarHOLFinite n v s) k).2 with
              locals := HolFiniteMapExact.resVarEq
                (evaluateHOLFiniteState (setVarHOLFinite n v s) k).2.locals (n, s.locals.lookup n) } =
            InitECandidate.Solver.Tight2.hpPotPure (evaluateHOLFiniteState (setVarHOLFinite n v s) k).2 := rfl
        rw [hpot]; exact h1,
       fun hA => ha hA⟩
    · intro hg; simp [Good] at hg

theorem amortFrom_decCall_ex {H0 : Nat} {P : State σ → Prop} {rn f : MlS} {sh : ShapeHOL} {args : List (ExpHOL 64)} {k : ProgHOL 64}
    {Pre : List (ValueHOL 64) → State σ → Prop} {Bf Bk : Nat}
    (hf : Inv.CalleeCostP σ guestCtx f Pre Bf)
    (hpre : ∀ s, InCtx s guestCtx → P s → ∀ vs, evs s args = some vs →
      ∀ callee, Pre vs (callEntryStateHOLFinite s callee))
    (hk : ∀ s : State σ, InCtx s guestCtx → P s → ∀ vs, evs s args = some vs →
      ∀ (body : ProgHOL 64) (callee : Locs) (rs : ShapeHOL) (v : ValueHOL 64) (st : State σ),
        lookupCodeHOLFinite guestCtx.code.lookup f vs = some (body, callee, rs) → s.clock ≠ 0 →
        evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body = (some (.returned v), st) →
        shapeEqHOL (shapeOfHOLExact v) sh = true → shapeEqHOL (shapeOfHOLExact v) rs = true →
        InCtx st guestCtx →
        AmortFrom H0 (fun t => t = setVarHOLFinite rn v { st with locals := s.locals }) k Bk) :
    AmortFrom H0 P (.decCall rn sh f args k) (1 + Bf + Bk) := by
  intro s hs hp hto
  revert hto
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.decCall rn sh f args k)]
  dsimp only
  split
  · intro hg; simp [Good] at hg
  · rename_i values hvals
    rw [hs.1]
    split
    · intro hg; simp [Good] at hg
    · rename_i body callee rs hlook
      split
      · intro h; exact absurd rfl h.1
      · rename_i hclock
        have hb : ∀ r st, evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body = (r, st) →
            Good r → s.clock ≤ st.clock + 1 + Bf := by
          intro r st heq hr
          have h1 := hf values body callee rs hlook (callEntryStateHOLFinite s callee)
            (by exact hs) ⟨rfl, hpre s hs hp values hvals callee⟩ (by rw [heq]; exact hr)
          rw [heq] at h1
          simp only [callEntryStateHOLFinite] at h1
          omega
        have hctx := inCtx_eval (entry_inCtx hs callee) body
        cases ho : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
        | mk r st =>
          rw [ho] at hctx
          dsimp only
          cases r with
          | none => intro hg; simp [Good] at hg
          | some r =>
            cases r with
            | returned v =>
              dsimp only
              split
              · rename_i hsh
                simp only [Bool.and_eq_true] at hsh
                intro hto
                have h1 := hb _ _ ho (by simp [Good])
                obtain ⟨hn, ha⟩ := hk s hs hp values hvals body callee rs v st hlook hclock ho hsh.1 hsh.2 hctx _
                  (by exact hctx) rfl hto
                have hpot : InitECandidate.Solver.Tight2.hpPotPure
                    { (evaluateHOLFiniteState (setVarHOLFinite rn v { st with locals := s.locals }) k).2 with
                      locals := HolFiniteMapExact.resVarEq
                        (evaluateHOLFiniteState (setVarHOLFinite rn v { st with locals := s.locals }) k).2.locals
                        (rn, s.locals.lookup rn) } =
                    InitECandidate.Solver.Tight2.hpPotPure
                      (evaluateHOLFiniteState (setVarHOLFinite rn v { st with locals := s.locals }) k).2 := rfl
                exact ⟨fun hN => by have := hn hN; rw [hpot]; simp only [setVarHOLFinite] at this ⊢; omega,
                       fun hA => by have := ha hA; simp only [setVarHOLFinite] at this ⊢; omega⟩
              · intro hg; simp [Good] at hg
            | _ =>
              dsimp only
              intro hto
              have h1 := hb _ _ ho (by simp_all [Good])
              refine ⟨fun hN => ?_, fun _ => by (try simp only [emptyLocalsHOLFinite]); omega⟩
              rcases hN with hN | ⟨_, hN⟩ <;> cases hN

theorem cw_decCallK [BaseHp] {P : State σ → Prop} {Q : Option (PanSemResultExact 64) → State σ → Prop}
    {rn f : MlS} {sh : ShapeHOL} {args : List (ExpHOL 64)} {k : ProgHOL 64}
    {R : List (ValueHOL 64) → State σ → PanSemResultExact 64 → State σ → Prop}
    {PreC : List (ValueHOL 64) → State σ → Prop} {Bf Bk : Nat}
    (hQ : ResIns rn Q) (hf : FunSpec σ guestCtx f R) (hc : Inv.CalleeCostP σ guestCtx f PreC Bf)
    (hpre : ∀ s : State σ, InCtx s guestCtx → P s → ∀ vs, evs s args = some vs →
      ∀ callee, PreC vs (callEntryStateHOLFinite s callee))
    (h : ∀ s : State σ, InCtx s guestCtx → P s → ∀ vs, evs s args = some vs →
      ∀ callee v (st : State σ), R vs (callEntryStateHOLFinite s callee) (.returned v) st →
        InCtx st guestCtx → shapeEqHOL (shapeOfHOLExact v) sh = true →
        CW' (fun t => t = setVarHOLFinite rn v { st with locals := s.locals }) k Bk Q) :
    CW' P (.decCall rn sh f args k) (1 + Bf + Bk) Q := by
  refine ⟨amortFrom_decCall_ex hc hpre ?_,
    hdecCallK hQ hf (fun s hs hp vs hvs callee v st hR hst hsh => (h s hs hp vs hvs callee v st hR hst hsh).2)⟩
  intro s hs hp vs hvs body callee rs v st hlook hclk hbody hsh hrs hctx
  have hR : R vs (callEntryStateHOLFinite s callee) (.returned v) st := by
    have h1 := hf vs body callee rs hlook (callEntryStateHOLFinite s callee) (entry_inCtx hs callee) rfl (.returned v) (by rw [hbody])
    rw [hbody] at h1; exact h1
  exact (h s hs hp vs hvs callee v st hR hctx hsh).1

/-- `var rn = f(args); k'` after a returning call: `k'` runs from the exact state. -/
theorem eval_decCall_ret {s : State σ} {rn f : MlS} {sh : ShapeHOL} {args : List (ExpHOL 64)} (k' : ProgHOL 64)
    (hs : InCtx s guestCtx)
    {vs : List (ValueHOL 64)} (hvs : evs s args = some vs) {body : ProgHOL 64} {callee : Locs} {rs : ShapeHOL}
    (hlook : lookupCodeHOLFinite guestCtx.code.lookup f vs = some (body, callee, rs)) (hclk : s.clock ≠ 0)
    {v : ValueHOL 64} {st : State σ}
    (hbody : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body = (some (.returned v), st))
    (hsh : shapeEqHOL (shapeOfHOLExact v) sh = true) (hrs : shapeEqHOL (shapeOfHOLExact v) rs = true) :
    evaluateHOLFiniteState s (.decCall rn sh f args k') =
      ((evaluateHOLFiniteState (setVarHOLFinite rn v { st with locals := s.locals }) k').1,
       { (evaluateHOLFiniteState (setVarHOLFinite rn v { st with locals := s.locals }) k').2 with
         locals := HolFiniteMapExact.resVarEq
           (evaluateHOLFiniteState (setVarHOLFinite rn v { st with locals := s.locals }) k').2.locals
           (rn, s.locals.lookup rn) }) := by
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.decCall rn sh f args k')]
  dsimp only
  rw [show evalListHOLFinite s (h := fun address => Classical.propDecidable (s.memaddrs address)) args = some vs from hvs]
  dsimp only
  rw [hs.1, hlook]
  dsimp only
  rw [if_neg hclk]
  try dsimp only
  rw [hbody]
  try dsimp only
  rw [if_pos (by simp [hsh, hrs])]


/-- `costP_decCall` with the whole run exposed to the continuation (no `FunSpec` needed). -/
theorem costP_decCall_ex {P : State σ → Prop} {rn f : MlS} {sh : ShapeHOL} {args : List (ExpHOL 64)} {k : ProgHOL 64}
    {Pre : List (ValueHOL 64) → State σ → Prop} {Bf Bk : Nat}
    (hf : Inv.CalleeCostP σ guestCtx f Pre Bf)
    (hpre : ∀ s, InCtx s guestCtx → P s → ∀ vs, evs s args = some vs →
      ∀ callee, Pre vs (callEntryStateHOLFinite s callee))
    (hk : ∀ s : State σ, InCtx s guestCtx → P s → ∀ vs, evs s args = some vs →
      ∀ (body : ProgHOL 64) (callee : Locs) (rs : ShapeHOL) (v : ValueHOL 64) (st : State σ),
        lookupCodeHOLFinite guestCtx.code.lookup f vs = some (body, callee, rs) → s.clock ≠ 0 →
        evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body = (some (.returned v), st) →
        shapeEqHOL (shapeOfHOLExact v) sh = true → shapeEqHOL (shapeOfHOLExact v) rs = true →
        InCtx st guestCtx →
        Inv.CostP σ guestCtx (fun t => t = setVarHOLFinite rn v { st with locals := s.locals }) k Bk) :
    Inv.CostP σ guestCtx P (.decCall rn sh f args k) (1 + Bf + Bk) := by
  intro s hs hp hto
  revert hto
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.decCall rn sh f args k)]
  dsimp only
  split
  · intro _; (try dsimp only); omega
  · rename_i values hvals
    rw [hs.1]
    split
    · intro _; (try dsimp only); omega
    · rename_i body callee rs hlook
      split
      · intro h; exact absurd rfl h.1
      · rename_i hclock
        have hb : ∀ r st, evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body = (r, st) →
            Good r → s.clock ≤ st.clock + 1 + Bf := by
          intro r st heq hr
          have h1 := hf values body callee rs hlook (callEntryStateHOLFinite s callee)
            (by exact hs) ⟨rfl, hpre s hs hp values hvals callee⟩ (by rw [heq]; exact hr)
          rw [heq] at h1
          simp only [callEntryStateHOLFinite] at h1
          omega
        have hctx := inCtx_eval (entry_inCtx hs callee) body
        cases ho : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
        | mk r st =>
          rw [ho] at hctx
          dsimp only
          cases r with
          | none =>
            intro _
            have h1 := hb _ _ ho (by simp [Good])
            (try dsimp only); omega
          | some r =>
            cases r with
            | returned v =>
              dsimp only
              split
              · rename_i hsh
                simp only [Bool.and_eq_true] at hsh
                intro hto
                have h1 := hb _ _ ho (by simp [Good])
                have g1 := hk s hs hp values hvals body callee rs v st hlook hclock ho hsh.1 hsh.2 hctx _
                  (by exact hctx) rfl hto
                simp only [setVarHOLFinite] at g1 ⊢
                omega
              · intro _
                have h1 := hb _ _ ho (by simp [Good])
                (try dsimp only); omega
            | _ =>
              dsimp only
              intro hto
              have h1 := hb _ _ ho (by simp_all [Good])
              (try simp only [emptyLocalsHOLFinite]); omega


/-- Locals-insensitive predicate on one binder value. -/
abbrev BLocV (Bk : ValueHOL 64 → State σ → Prop) : Prop := ∀ v, BLoc (Bk v)

theorem bloc_eta {B : State σ → Prop} (h : BLoc B) {X : State σ} {l : Locs} {c : Nat}
    (hb : B { X with locals := l, clock := c }) : B X := by
  have := h _ X.locals X.clock hb
  exact this

/-- **A binder `var rn = f(args); k` with a conditional/table callee cost.** The Hoare half is a rule instance `hrule` of
the memory walk (generic in the continuation); the cost half recovers the exact state of the continuation by running the
rule on the probe continuation `return rn`. -/
theorem cw_decCall_gen [BaseHp]
    {B : State σ → Prop} {En : Env} {Bk : ValueHOL 64 → State σ → Prop} {Ek : ValueHOL 64 → Env}
    {rn f : MlS} {sh : ShapeHOL} {args : List (ExpHOL 64)} {k : ProgHOL 64}
    {QT : Option (PanSemResultExact 64) → State σ → Prop} {Bf Bc : Nat}
    {PreC : List (ValueHOL 64) → State σ → Prop}
    (hQ : ResIns rn QT)
    (hrule : ∀ (k' : ProgHOL 64) (Q' : Option (PanSemResultExact 64) → State σ → Prop), ResIns rn Q' →
      (∀ v, shapeEqHOL (shapeOfHOLExact v) sh = true →
        Hoare σ guestCtx (fun t => Bk v t ∧ LKE (Ek v) t) k' Q') →
      Hoare σ guestCtx (fun t => B t ∧ LKE En t) (.decCall rn sh f args k') Q')
    (hBk : BLocV Bk)
    (hLK : ∀ (s st : State σ) (v : ValueHOL 64), LKE En s → LKE (Ek v) (setVarHOLFinite rn v { st with locals := s.locals }))
    (hrv : ∀ (v : ValueHOL 64) (t : State σ) (w : ValueHOL 64), LKE (Ek v) t → t.locals.lookup rn = some w → Bk v t → Bk w t)
    (hsz : ∀ (t : State σ) (v : ValueHOL 64), shapeEqHOL (shapeOfHOLExact v) sh = true →
      Flapjack.Pancake.PanLang.sizeOfShapeWithContextHOL t.structs (shapeOfHOLExact v) ≤ 32)
    (hc : Inv.CalleeCostP σ guestCtx f PreC Bf)
    (hpre : ∀ s : State σ, InCtx s guestCtx → (B s ∧ LKE En s) → ∀ vs, evs s args = some vs →
      ∀ callee, PreC vs (callEntryStateHOLFinite s callee))
    (hk : ∀ v, shapeEqHOL (shapeOfHOLExact v) sh = true →
      CW' (fun t => Bk v t ∧ LKE (Ek v) t) k Bc QT) :
    CW' (fun t => B t ∧ LKE En t) (.decCall rn sh f args k) (1 + Bf + Bc) QT := by
  refine ⟨?_, hrule k QT hQ (fun v hv => (hk v hv).2)⟩
  let Qp : Option (PanSemResultExact 64) → State σ → Prop :=
    fun r t => ∃ w, r = some (.returned w) ∧ Bk w t
  have hQp : ResIns rn Qp := by
    intro r t old ⟨w, hr, hb⟩
    exact ⟨w, hr, hBk w t _ t.clock hb⟩
  have hprobe := hrule (.return (lv rn)) Qp hQp (by
    intro v hv s hs hp ht
    rw [evaluateHOLFiniteState_return] at ht ⊢
    obtain ⟨hpb, hlk⟩ := hp
    cases hev : ev s (lv rn) with
    | none => simp only [ev] at hev; rw [hev] at ht; simp at ht
    | some w =>
      have hlw : s.locals.lookup rn = some w := hev
      have hbw := hrv v s w hlk hlw hpb
      simp only [ev] at hev
      rw [hev] at ht ⊢
      dsimp only at ht ⊢
      split at ht
      · rename_i hle
        rw [if_pos hle]
        exact ⟨w, rfl, hBk w s _ s.clock hbw⟩
      · simp at ht)
  refine amortFrom_decCall_ex hc hpre ?_
  intro s hs hp vs hvs body callee rs v st hlook hclk hbody hsh hrs hctx
  refine (hk v hsh).1.pre fun t _ ht => ?_
  subst ht
  have hev := eval_decCall_ret (rn := rn) (sh := sh) (args := args) (.return (lv rn)) hs hvs hlook hclk hbody hsh hrs
  have hX : ev (setVarHOLFinite rn v { st with locals := s.locals }) (lv rn) = some v := by
    show (setVarHOLFinite rn v { st with locals := s.locals }).locals.lookup rn = some v
    exact lk_set_self _ _ _
  have hr1 : evaluateHOLFiniteState (setVarHOLFinite rn v { st with locals := s.locals }) (.return (lv rn)) =
      (some (.returned v), emptyLocalsHOLFinite (setVarHOLFinite rn v { st with locals := s.locals })) := by
    simp only [ev] at hX
    rw [evaluateHOLFiniteState_return, hX]
    dsimp only
    rw [if_pos (hsz _ v hsh)]
  have := hprobe s hs hp (by rw [hev, hr1]; trivial)
  rw [hev, hr1] at this
  obtain ⟨w, hw, hbw⟩ := this
  have hwv : w = v := by simpa using hw.symm
  rw [hwv] at hbw
  dsimp only at hbw
  have hB' : Bk v (setVarHOLFinite rn v { st with locals := s.locals }) := by
    have := hBk v _ (setVarHOLFinite rn v { st with locals := s.locals }).locals
      (setVarHOLFinite rn v { st with locals := s.locals }).clock hbw
    exact this
  exact ⟨hB', hLK s st v hp.2⟩


/-- `var n = e; k'`: `k'` runs from the exact state. -/
theorem eval_dec_ret {s : State σ} {n : MlS} {sh : ShapeHOL} {e : ExpHOL 64} (k' : ProgHOL 64) {v : ValueHOL 64}
    (hv : ev s e = some v) (hsh : shapeEqHOL sh (shapeOfHOLExact v) = true) :
    evaluateHOLFiniteState s (.dec n sh e k') =
      ((evaluateHOLFiniteState (setVarHOLFinite n v s) k').1,
       { (evaluateHOLFiniteState (setVarHOLFinite n v s) k').2 with
         locals := HolFiniteMapExact.resVarEq
           (evaluateHOLFiniteState (setVarHOLFinite n v s) k').2.locals (n, s.locals.lookup n) }) := by
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.dec n sh e k')]
  dsimp only
  simp only [ev] at hv
  rw [hv]
  dsimp only
  rw [if_pos hsh]

/-- **A binder `var n = e; k` (no call).** -/
theorem cw_dec_gen [BaseHp]
    {B : State σ → Prop} {En : Env} {Bk : ValueHOL 64 → State σ → Prop} {Ek : ValueHOL 64 → Env}
    {n : MlS} {sh : ShapeHOL} {e : ExpHOL 64} {k : ProgHOL 64}
    {QT : Option (PanSemResultExact 64) → State σ → Prop} {Bc : Nat}
    (hQ : ResIns n QT)
    (hrule : ∀ (k' : ProgHOL 64) (Q' : Option (PanSemResultExact 64) → State σ → Prop), ResIns n Q' →
      (∀ v, Hoare σ guestCtx (fun t => Bk v t ∧ LKE (Ek v) t) k' Q') →
      Hoare σ guestCtx (fun t => B t ∧ LKE En t) (.dec n sh e k') Q')
    (hBk : BLocV Bk)
    (hLK : ∀ (s : State σ) (v : ValueHOL 64), LKE En s → LKE (Ek v) (setVarHOLFinite n v s))
    (hrv : ∀ (v : ValueHOL 64) (t : State σ) (w : ValueHOL 64), LKE (Ek v) t → t.locals.lookup n = some w →
      Bk v t → Bk w t)
    (hsz : ∀ (t : State σ) (v : ValueHOL 64), shapeEqHOL sh (shapeOfHOLExact v) = true →
      Flapjack.Pancake.PanLang.sizeOfShapeWithContextHOL t.structs (shapeOfHOLExact v) ≤ 32)
    (hk : ∀ v, CW' (fun t => Bk v t ∧ LKE (Ek v) t) k Bc QT) :
    CW' (fun t => B t ∧ LKE En t) (.dec n sh e k) Bc QT := by
  refine ⟨?_, hrule k QT hQ (fun v => (hk v).2)⟩
  let Qp : Option (PanSemResultExact 64) → State σ → Prop :=
    fun r t => ∃ w, r = some (.returned w) ∧ Bk w t
  have hQp : ResIns n Qp := by
    intro r t old ⟨w, hr, hb⟩
    exact ⟨w, hr, hBk w t _ t.clock hb⟩
  have hprobe := hrule (.return (lv n)) Qp hQp (by
    intro v s hs hp ht
    rw [evaluateHOLFiniteState_return] at ht ⊢
    obtain ⟨hpb, hlk⟩ := hp
    cases hev : ev s (lv n) with
    | none => simp only [ev] at hev; rw [hev] at ht; simp at ht
    | some w =>
      have hlw : s.locals.lookup n = some w := hev
      have hbw := hrv v s w hlk hlw hpb
      simp only [ev] at hev
      rw [hev] at ht ⊢
      dsimp only at ht ⊢
      split at ht
      · rename_i hle
        rw [if_pos hle]
        exact ⟨w, rfl, hBk w s _ s.clock hbw⟩
      · simp at ht)
  refine amortFrom_dec fun s hs hp v hv hsh => ?_
  refine (hk v).1.pre fun t _ ht => ?_
  subst ht
  have hev := eval_dec_ret (n := n) (sh := sh) (.return (lv n)) hv hsh
  have hX : ev (setVarHOLFinite n v s) (lv n) = some v := by
    show (setVarHOLFinite n v s).locals.lookup n = some v
    exact lk_set_self _ _ _
  have hr1 : evaluateHOLFiniteState (setVarHOLFinite n v s) (.return (lv n)) =
      (some (.returned v), emptyLocalsHOLFinite (setVarHOLFinite n v s)) := by
    simp only [ev] at hX
    rw [evaluateHOLFiniteState_return, hX]
    dsimp only
    rw [if_pos (hsz _ v hsh)]
  have := hprobe s hs hp (by rw [hev, hr1]; trivial)
  rw [hev, hr1] at this
  obtain ⟨w, hw, hbw⟩ := this
  have hwv : w = v := by simpa using hw.symm
  rw [hwv] at hbw
  dsimp only at hbw
  have hB' : Bk v (setVarHOLFinite n v s) := by
    have := hBk v _ (setVarHOLFinite n v s).locals (setVarHOLFinite n v s).clock hbw
    exact this
  exact ⟨hB', hLK s v hp.2⟩

end InitECandidate.Solver.MemSafe.PtC
