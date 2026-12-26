import InitECandidate.Solver.Walk.HFind23
import InitECandidate.Solver.Band3.GetAcctFast
import InitECandidate.Solver.MemSafe.Puc.Final
import InitECandidate.Solver.MemSafe.PtC.K3

/-!
# Puc cost kit: copies of PtC's cost combinators (`PtC/K3.lean`, `T0.lean`, `W1.lean`) for the Puc bound
(`pmcB (30000002) bOp` for `process_message_call`, `Wg.bInc` for `incorporate_tx_into_block`).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.MemSafe.Puc
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Frames InitECandidate.Solver.MemSafe.Entry
open InitECandidate.Solver.MemSafe.Ptx
open InitECandidate.Solver.MemSafe.PtC (BLocV costP_decCall_ex eval_decCall_ret)

variable {σ : Type}

theorem shEq_wv (ws : List (BitVec 64)) (sh : ShapeHOL) (h : shK ws.length = sh) :
    shapeEqHOL (shapeOfHOLExact (wv ws)) sh = true :=
  (shapeEqHOL_eq_true _ _).mpr (by rw [shapeOf_wv, h])

theorem sz_comb (k : Nat) (hk : k ≤ 32) : ∀ c : Flapjack.Pancake.PanLang.StructContextExact,
    Flapjack.Pancake.PanLang.sizeOfShapeWithContextHOL c (shK k) ≤ 32 := by
  intro c
  have : ∀ j : Nat, Flapjack.Pancake.PanLang.sizeOfShapesWithContextHOL c (List.replicate j ShapeHOL.one) = j := by
    intro j
    induction j with
    | zero => rfl
    | succ j ih => simp [List.replicate_succ, Flapjack.Pancake.PanLang.sizeOfShapeWithContextHOL, ih]; omega
  simp only [shK, Flapjack.Pancake.PanLang.sizeOfShapeWithContextHOL, this]
  exact hk

theorem sz_one : ∀ c : Flapjack.Pancake.PanLang.StructContextExact,
    Flapjack.Pancake.PanLang.sizeOfShapeWithContextHOL c .one ≤ 32 := by
  intro c; simp [Flapjack.Pancake.PanLang.sizeOfShapeWithContextHOL]

theorem hszW (sh : ShapeHOL) (h : ∀ c : Flapjack.Pancake.PanLang.StructContextExact,
      Flapjack.Pancake.PanLang.sizeOfShapeWithContextHOL c sh ≤ 32) :
    ∀ (t : State σ) (v : ValueHOL 64), shapeEqHOL (shapeOfHOLExact v) sh = true →
      Flapjack.Pancake.PanLang.sizeOfShapeWithContextHOL t.structs (shapeOfHOLExact v) ≤ 32 := by
  intro t v hv; rw [(shapeEqHOL_eq_true _ _).mp hv]; exact h _

theorem hszW' (sh : ShapeHOL) (h : ∀ c : Flapjack.Pancake.PanLang.StructContextExact,
      Flapjack.Pancake.PanLang.sizeOfShapeWithContextHOL c sh ≤ 32) :
    ∀ (t : State σ) (v : ValueHOL 64), shapeEqHOL sh (shapeOfHOLExact v) = true →
      Flapjack.Pancake.PanLang.sizeOfShapeWithContextHOL t.structs (shapeOfHOLExact v) ≤ 32 := by
  intro t v hv; rw [← (shapeEqHOL_eq_true _ _).mp hv]; exact h _

/-- Plain cost-and-Hoare package for `Puc` (`Eb.CW`, without `PtC.BaseHp`). -/
abbrev CW' (P : State σ → Prop) (c : ProgHOL 64) (B : Nat)
    (Q : Option (PanSemResultExact 64) → State σ → Prop) : Prop :=
  Eb.CW P c B Q

theorem cw_pre_ex {P' : State σ → Prop} {c : ProgHOL 64} {B : Nat} {Q : Option (PanSemResultExact 64) → State σ → Prop}
    (h : ∀ s : State σ, InCtx s guestCtx → P' s → ∃ P : State σ → Prop, P s ∧ CW' P c B Q) : CW' P' c B Q :=
  ⟨fun s hs hp hg => by obtain ⟨P, hP, hc⟩ := h s hs hp; exact hc.1 s hs hP hg,
   fun s hs hp ht => by obtain ⟨P, hP, hc⟩ := h s hs hp; exact hc.2 s hs hP ht⟩

theorem cw_decCall_gen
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
  refine costP_decCall_ex hc hpre ?_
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

/-- The bound of `process_message_call` at `M = 30000002` (`hpPotMaxPure + Stage4.pmcBaFast 30000002`). -/
def bPmcP : Nat := 515856897426257037287

/-- Walk-table overrides of table entries. -/
def ovP : List (MlS × Nat) := [(nm "ext_code_of", InitECandidate.Solver.Band3.GetAcctFast.pExtCodeOf)]

/-- The bound of a callee: the table (with `ovP` and `Walk.hFind23` overrides), else the two conditional callees of `process_unchecked_system_transaction`. -/
def tblP (f : MlS) : Nat :=
  match Shards.finalState.1.lookup f with
  | some B => match ovP.lookup f with
    | some C => C
    | none => match InitECandidate.Solver.Walk.hFind23 f with
      | some B' => B'
      | none => B
  | none => if f = nm "process_message_call" then bPmcP else if f = nm "incorporate_tx_into_block" then InitECandidate.Solver.Tight2.bIncTight else 0

/-- The structural bound of a program of the spine. -/
def cbdP : ProgHOL 64 → Nat
  | .seq a b => cbdP a + cbdP b
  | .ite _ a b => max (cbdP a) (cbdP b)
  | .dec _ _ _ b => cbdP b
  | .decCall _ _ f _ k => 1 + tblP f + cbdP k
  | .call none f _ => 1 + tblP f + 0
  | .call (some (_, none)) f _ => 1 + tblP f + 0
  | p => (Wg.costFin p).getD 0

/-! ## Leaves -/

/-- A leaf priced by the accepted analyzer or by the analyzer over the improved table (`H23`). -/
def CostLeaf (c : ProgHOL 64) : Prop :=
  Wg.costFin c = some (cbdP c) ∨ InitECandidate.Solver.Walk.costFinH23 c = some (cbdP c)

theorem cost_cbd {c : ProgHOL 64} (h : CostLeaf c) : Cost σ guestCtx c (cbdP c) := by
  rcases h with h | h
  · exact Wg.cost_guest_costA h
  · exact InitECandidate.Solver.Walk.cost_guest_costAH23 h

theorem cw_hnN {P P1 : State σ → Prop} {c : ProgHOL 64} (hn : HN P c P1)
    (hc : CostLeaf c := by first | exact Or.inl (by decide_cbv) | exact Or.inr (by decide_cbv)) :
    CW' P c (cbdP c) (fun r t => r = none ∧ P1 t) :=
  ⟨Inv.costP_of_cost (cost_cbd hc), hn⟩

theorem cw_leafN {P : State σ → Prop} {c : ProgHOL 64} {Q : Option (PanSemResultExact 64) → State σ → Prop}
    (hh : Hoare σ guestCtx P c Q)
    (hc : CostLeaf c := by first | exact Or.inl (by decide_cbv) | exact Or.inr (by decide_cbv)) :
    CW' P c (cbdP c) Q :=
  ⟨Inv.costP_of_cost (cost_cbd hc), hh⟩

theorem cw_seqN {P P1 : State σ → Prop} {Q : Option (PanSemResultExact 64) → State σ → Prop} {a b : ProgHOL 64}
    (ha : HN P a P1) (hb : CW' P1 b (cbdP b) Q)
    (hc : CostLeaf a := by first | exact Or.inl (by decide_cbv) | exact Or.inr (by decide_cbv)) :
    CW' P (.seq a b) (cbdP (.seq a b)) Q :=
  Eb.cw_seq (cw_hnN ha hc) hb

theorem cw_seqC {P P1 : State σ → Prop} {Q : Option (PanSemResultExact 64) → State σ → Prop} {a b : ProgHOL 64}
    (ha : CW' P a (cbdP a) (fun r t => r = none ∧ P1 t)) (hb : CW' P1 b (cbdP b) Q) :
    CW' P (.seq a b) (cbdP (.seq a b)) Q :=
  Eb.cw_seq ha hb

/-- A table callee. -/
theorem calleeCostP_tbl {f : MlS} {PreC : List (ValueHOL 64) → State σ → Prop}
    (hf : (Shards.finalState.1.lookup f).isSome = true := by decide_cbv) :
    Inv.CalleeCostP σ guestCtx f PreC (tblP f) := by
  obtain ⟨B, hB⟩ := Option.isSome_iff_exists.mp hf
  cases ho : ovP.lookup f with
  | some C =>
    have : tblP f = C := by simp [tblP, hB, ho]
    rw [this]
    have hf' : f = nm "ext_code_of" ∧ C = InitECandidate.Solver.Band3.GetAcctFast.pExtCodeOf := by
      unfold ovP at ho
      simp only [List.lookup_cons, List.lookup_nil] at ho
      split at ho
      · rename_i h; exact ⟨beq_iff_eq.mp h, (Option.some.inj ho).symm⟩
      · cases ho
    obtain ⟨rfl, rfl⟩ := hf'
    exact Inv.calleeCostP_of_calleeCost InitECandidate.Solver.Band3.GetAcctFast.ext_code_of_cost
  | none =>
    cases hh : InitECandidate.Solver.Walk.hFind23 f with
    | some B' =>
      have : tblP f = B' := by simp [tblP, hB, ho, hh]
      rw [this]
      exact Inv.calleeCostP_of_calleeCost (InitECandidate.Solver.Walk.hFind23_cost hh)
    | none =>
      have : tblP f = B := by simp [tblP, hB, ho, hh]
      rw [this]
      exact Inv.calleeCostP_of_calleeCost (Wire.calleeCost_guest (Wire.tbLe_of_eq hB))


/-! ## Binders of the walk `PA` -/

section pa
variable {E : PtE σ} {En : Env} {S : FS} {QT : Option (PanSemResultExact 64) → State σ → Prop}

theorem cw_decT {n : MlS} (hQT : ResIns n QT) {sh : ShapeHOL} {e : ExpHOL 64} {body : ProgHOL 64} {w : BitVec 64}
    (he : ∀ s : State σ, PA E En S s → ∀ v, ev s e = some v → v = .val (.word w))
    (hk : CW' (PA E (En.set n (.val (.word w))) S) body (cbdP body) QT) :
    CW' (PA E En S) (.dec n sh e body) (cbdP (.dec n sh e body)) QT :=
  ⟨Inv.costP_dec fun s hs hP v hv hsh => hk.1.pre fun t _ ht => by
      subst ht
      have := he s hP v hv
      subst this
      exact pa_set hP n _,
   hdecT hQT he hk.2⟩

theorem cw_decF {n : MlS} (hQT : ResIns n QT) {sh : ShapeHOL} {e : ExpHOL 64} {body : ProgHOL 64} (hn : En n = none)
    (hk : CW' (PA E En S) body (cbdP body) QT) :
    CW' (PA E En S) (.dec n sh e body) (cbdP (.dec n sh e body)) QT :=
  ⟨Inv.costP_dec fun s hs hP v hv hsh => hk.1.pre fun t _ ht => by
      subst ht
      exact pa_set_other hP hn v,
   hdecF hQT hn hk.2⟩

theorem cw_decW {n : MlS} (hQT : ResIns n QT) {e : ExpHOL 64} {body : ProgHOL 64}
    (hk : ∀ w : BitVec 64, CW' (PA E (En.set n (.val (.word w))) S) body (cbdP body) QT) :
    CW' (PA E En S) (.dec n .one e body) (cbdP (.dec n .one e body)) QT :=
  ⟨Inv.costP_dec fun s hs hP v hv hsh => by
      obtain ⟨w, rfl⟩ := val_of_shapeEq_one hsh
      exact (hk w).1.pre fun t _ ht => by subst ht; exact pa_set hP n _,
   hdecW hQT fun w => (hk w).2⟩

/-- A binder `var rn = f(args); k` of a table callee: the result is a word `w`, the continuation sees `SW w`. -/
theorem cw_decCallW {rn f : MlS} {args : List (ExpHOL 64)} {k : ProgHOL 64} {SW : BitVec 64 → FS}
    (hQ : ResIns rn QT)
    (hrule : ∀ (k' : ProgHOL 64) (Q' : Option (PanSemResultExact 64) → State σ → Prop), ResIns rn Q' →
      (∀ w : BitVec 64, Hoare σ guestCtx (PA E (En.set rn (.val (.word w))) (SW w)) k' Q') →
      Hoare σ guestCtx (PA E En S) (.decCall rn .one f args k') Q')
    (hf : (Shards.finalState.1.lookup f).isSome = true := by decide_cbv)
    (hk : ∀ w : BitVec 64, CW' (PA E (En.set rn (.val (.word w))) (SW w)) k (cbdP k) QT) :
    CW' (PA E En S) (.decCall rn .one f args k) (cbdP (.decCall rn .one f args k)) QT := by
  refine cw_decCall_gen (B := PB E S) (En := En)
    (Bk := fun v t => ∃ w, v = .val (.word w) ∧ PB E (SW w) t) (Ek := fun v => En.set rn v)
    (PreC := fun _ _ => True) hQ ?_ ?_ ?_ ?_ (hszW _ sz_one) (calleeCostP_tbl hf) (fun _ _ _ _ _ _ => trivial) ?_
  · intro k' Q' hQ' hk'
    exact hrule k' Q' hQ' fun w => hoare_pre (hk' (.val (.word w)) ((shapeEqHOL_eq_true _ _).mpr (shapeOf_val _))) fun t _ ht => ⟨⟨w, rfl, ht.1⟩, ht.2⟩
  · intro v t l c ⟨w, hv, hb⟩
    exact ⟨w, hv, pb_loc hb l c⟩
  · intro s st v hlk
    exact lke_set (lke_restore hlk) rn v
  · intro v t w hl hlw ⟨w', hv, hb⟩
    have h1 := hl rn v (env_set_self _ _ _)
    rw [h1] at hlw
    obtain rfl : v = w := Option.some.inj hlw
    exact ⟨w', hv, hb⟩
  · intro v hv
    obtain ⟨w, rfl⟩ := val_of_shapeEq_one' hv
    refine Eb.cw_pre (hk w) fun t _ ht => ?_
    obtain ⟨⟨w', hw', hb⟩, hl⟩ := ht
    simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hw'
    subst hw'
    exact ⟨hb, hl⟩

/-- The same for a result of any shape and a continuation indexed by the value. -/
theorem cw_decCallV {rn f : MlS} {sh : ShapeHOL} {args : List (ExpHOL 64)} {k : ProgHOL 64} {SV : ValueHOL 64 → FS}
    (hQ : ResIns rn QT)
    (hsz : ∀ c : Flapjack.Pancake.PanLang.StructContextExact, Flapjack.Pancake.PanLang.sizeOfShapeWithContextHOL c sh ≤ 32 := by first | exact sz_one | exact sz_comb 2 (by norm_num) | exact sz_comb 3 (by norm_num) | exact sz_comb 4 (by norm_num) | exact sz_comb 5 (by norm_num))
    (hrule : ∀ (k' : ProgHOL 64) (Q' : Option (PanSemResultExact 64) → State σ → Prop), ResIns rn Q' →
      (∀ v, shapeEqHOL (shapeOfHOLExact v) sh = true →
        Hoare σ guestCtx (PA E (En.set rn v) (SV v)) k' Q') →
      Hoare σ guestCtx (PA E En S) (.decCall rn sh f args k') Q')
    (hf : (Shards.finalState.1.lookup f).isSome = true := by decide_cbv)
    (hk : ∀ v, shapeEqHOL (shapeOfHOLExact v) sh = true → CW' (PA E (En.set rn v) (SV v)) k (cbdP k) QT) :
    CW' (PA E En S) (.decCall rn sh f args k) (cbdP (.decCall rn sh f args k)) QT := by
  refine cw_decCall_gen (B := PB E S) (En := En)
    (Bk := fun v t => PB E (SV v) t) (Ek := fun v => En.set rn v)
    (PreC := fun _ _ => True) hQ ?_ ?_ ?_ ?_ (hszW _ hsz) (calleeCostP_tbl hf) (fun _ _ _ _ _ _ => trivial) hk
  · intro k' Q' hQ' hk'
    exact hrule k' Q' hQ' fun v hv => hk' v hv
  · intro v t l c hb
    exact pb_loc hb l c
  · intro s st v hlk
    exact lke_set (lke_restore hlk) rn v
  · intro v t w hl hlw hb
    have h1 := hl rn v (env_set_self _ _ _)
    rw [h1] at hlw
    obtain rfl : v = w := Option.some.inj hlw
    exact hb

/-- An untracked result. -/
theorem cw_decCallU {rn f : MlS} {sh : ShapeHOL} {args : List (ExpHOL 64)} {k : ProgHOL 64} {S' : FS}
    (hQ : ResIns rn QT) (hrn : En rn = none)
    (hsz : ∀ c : Flapjack.Pancake.PanLang.StructContextExact, Flapjack.Pancake.PanLang.sizeOfShapeWithContextHOL c sh ≤ 32 := by first | exact sz_one | exact sz_comb 2 (by norm_num) | exact sz_comb 3 (by norm_num) | exact sz_comb 4 (by norm_num) | exact sz_comb 5 (by norm_num))
    (hrule : ∀ (k' : ProgHOL 64) (Q' : Option (PanSemResultExact 64) → State σ → Prop), ResIns rn Q' →
      Hoare σ guestCtx (PA E En S') k' Q' → Hoare σ guestCtx (PA E En S) (.decCall rn sh f args k') Q')
    (hex : ∃ v0 : ValueHOL 64, shapeEqHOL (shapeOfHOLExact v0) sh = true := by
      first
        | exact ⟨.val (.word 0), (shapeEqHOL_eq_true _ _).mpr (shapeOf_val _)⟩
        | exact ⟨wv [0, 0], shEq_wv _ _ rfl⟩ | exact ⟨wv [0, 0, 0], shEq_wv _ _ rfl⟩
        | exact ⟨wv [0, 0, 0, 0], shEq_wv _ _ rfl⟩ | exact ⟨wv [0, 0, 0, 0, 0], shEq_wv _ _ rfl⟩)
    (hf : (Shards.finalState.1.lookup f).isSome = true := by decide_cbv)
    (hk : CW' (PA E En S') k (cbdP k) QT) :
    CW' (PA E En S) (.decCall rn sh f args k) (cbdP (.decCall rn sh f args k)) QT := by
  refine cw_decCall_gen (B := PB E S) (En := En)
    (Bk := fun _ t => PB E S' t) (Ek := fun _ => En)
    (PreC := fun _ _ => True) hQ ?_ ?_ ?_ ?_ (hszW _ hsz) (calleeCostP_tbl hf) (fun _ _ _ _ _ _ => trivial) (fun _ _ => hk)
  · intro k' Q' hQ' hk'
    obtain ⟨v0, hv0⟩ := hex
    exact hrule k' Q' hQ' (fun t hs ht => hk' v0 hv0 t hs ⟨ht.1, ht.2⟩)
  · intro v t l c hb
    exact pb_loc hb l c
  · intro s st v hlk
    exact lke_set_other (lke_restore hlk) hrn v
  · intro v t w hl hlw hb
    exact hb

end pa


section pag
variable {B : State σ → Prop} {En : Env} {QT : Option (PanSemResultExact 64) → State σ → Prop}

theorem cw_decT_g (hB : BLoc B) {n : MlS} (hQT : ResIns n QT) {sh : ShapeHOL} {e : ExpHOL 64} {body : ProgHOL 64}
    {w : BitVec 64} (he : ∀ s : State σ, PAg B En s → ∀ v, ev s e = some v → v = .val (.word w))
    (hk : CW' (PAg B (En.set n (.val (.word w)))) body (cbdP body) QT) :
    CW' (PAg B En) (.dec n sh e body) (cbdP (.dec n sh e body)) QT :=
  ⟨Inv.costP_dec fun s hs hP v hv hsh => hk.1.pre fun t _ ht => by
      subst ht
      have := he s hP v hv
      subst this
      exact pag_set hB hP n _,
   hdecT_g hB hQT he hk.2⟩

theorem cw_decF_g (hB : BLoc B) {n : MlS} (hQT : ResIns n QT) {sh : ShapeHOL} {e : ExpHOL 64} {body : ProgHOL 64}
    (hn : En n = none) (hk : CW' (PAg B En) body (cbdP body) QT) :
    CW' (PAg B En) (.dec n sh e body) (cbdP (.dec n sh e body)) QT :=
  ⟨Inv.costP_dec fun s hs hP v hv hsh => hk.1.pre fun t _ ht => by
      subst ht
      exact pag_set_other hB hP hn v,
   hdecF_g hB hQT hn hk.2⟩

end pag


theorem cw_decNewP {E : PtE σ}
    {En : Env}
    {S : FS}
    {QT : Option (PanSemResultExact 64) → State σ → Prop}
    {f rn : MlS}
    {N : Nat}
    {k : ProgHOL 64}
    (hQT : ResIns rn QT)
    (hf : FunSpec σ guestCtx f (fun vs s r t => ∀ v, r = .returned v → NewR N s v t))
    (hfin : ptAllNames.contains f = true)
    (hN8 : N % 8 = 0)
    (hN0 : 0 < N)
    (hNb : N < 2 ^ 20)
    (ZC : List Nat)
    (hZ : ∀ o ∈ ZC, o % 8 = 0 ∧ o + 8 ≤ N)
    (hGl : ∀ g ty, S (Fct.gobj g ty) → cW.contains g = false)
    (PB : List (BitVec 64 × Nat))
    (hPB : ∀ b ∈ PB, S (Fct.fbuf b.1 b.2) ∧ S (Fct.prop (BlkP b.1 b.2)) ∧ b.2 % 8 = 0 ∧ 0 < b.2)
    (hk : ∀ w : BitVec 64, CW' (PA E (En.set rn (.val (.word w)))
      (addF S (Fct.fbuf w N :: Fct.prop (w.toNat % 8 = 0 ∧ heapBase ≤ w.toNat ∧ w.toNat + N ≤ heapEnd) ::
        (ZC.map (fun o => Fct.memw (w + BitVec.ofNat 64 o) 0) ++
          PB.map (fun b => Fct.prop (b.1.toNat + b.2 ≤ w.toNat)))))) k (cbdP k) QT)
    (hfc : (Shards.finalState.1.lookup f).isSome = true := by decide_cbv) :
    CW' (PA E En S) (.decCall rn .one f [] k) (cbdP (.decCall rn .one f [] k)) QT :=
  cw_decCallW (E := E) hQT (hrule := fun _ _ hq hk' => hdecNewP hq hf hfin hN8 hN0 hNb ZC hZ hGl PB hPB hk') (hf := hfc) (hk := hk)

theorem cw_decHtabNew {E : PtE σ}
    {En : Env}
    {S : FS}
    {QT : Option (PanSemResultExact 64) → State σ → Prop}
    {rn : MlS}
    {KL CP th : Nat}
    {k : ProgHOL 64}
    (hQT : ResIns rn QT)
    (hf : CSumm σ guestCtx guestC (HR σ) (nm "htab_new") ⟨[.eq KL, .eq CP], [.fits (.ptr th)], [], true⟩ [])
    (hGl : ∀ g ty, S (Fct.gobj g ty) → cW.contains g = false)
    (hk : ∀ w : BitVec 64, CW' (PA E (En.set rn (.val (.word w))) (addF S [Fct.obj w th 0])) k (cbdP k) QT) :
    CW' (PA E En S) (.decCall rn .one (nm "htab_new") [cw KL, cw CP] k) (cbdP (.decCall rn .one (nm "htab_new") [cw KL, cw CP] k)) QT :=
  cw_decCallW (E := E) hQT (hrule := fun _ _ hq hk' => hdecHtabNew hq hf hGl hk') (hk := hk)


end InitECandidate.Solver.MemSafe.Puc
