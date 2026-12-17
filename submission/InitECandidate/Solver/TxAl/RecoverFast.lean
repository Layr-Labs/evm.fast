import InitECandidate.Solver.TxAl.Replay
import InitECandidate.Solver.Walk.HFind23
import InitECandidate.Solver.Improvements.CompactCostReplay
import InitECandidate.Solver.Spec.Inv.CostI

/-!
# Tighter `signature_recovery_parameters` and `recover_sender_with_chain_id`

`signature_recovery_parameters` checks the transaction type `t`:
1. If `t == 0`, it runs either `signing_hash_pre155; return` or `signing_hash_155; return`
   and always terminates before reaching the `t != 0` tail.
2. Otherwise, it runs at most one of the four mutually exclusive guards
   `if t == 1`, `if t == 2`, `if t == 3`, `if t == 4` (each a `call` that preserves `t`).

Exploiting early-return exclusivity and mutual exclusion on local `t` reduces
`signature_recovery_parameters` by `6×` (`2.513 × 10^23 → 4.188 × 10^22`) and
`recover_sender_with_chain_id` by `4.75×` (`2.653 × 10^23 → 5.588 × 10^22`).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.TxAl.RecoverFast
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open AcceptedCostOverrideRules

variable {σ : Type}

/-! ## 1. General early-termination and mutually-exclusive-guard cost rules -/

/-- Sound syntactic check that a program never falls through with result `none`. -/
def alwaysStops : ProgHOL 64 → Bool
  | .return _ => true
  | .raise _ _ => true
  | .seq a b => alwaysStops a || alwaysStops b
  | .dec _ _ _ b => alwaysStops b
  | .decCall _ _ _ _ k => alwaysStops k
  | .ite _ a b => alwaysStops a && alwaysStops b
  | _ => false

theorem alwaysStops_sound {p : ProgHOL 64} (h : alwaysStops p = true) :
    ∀ s : PanSemStateFiniteExact 64 σ, (evaluateHOLFiniteState s p).1 ≠ none :=
  match p with
  | .return e => by
    intro s
    rw [evaluateHOLFiniteState_eq_evaluate_def]
    dsimp only
    repeat' split <;> simp
  | .raise eid e => by
    intro s
    rw [evaluateHOLFiniteState_eq_evaluate_def]
    dsimp only
    repeat' split <;> simp
  | .seq a b => by
    intro s
    simp only [alwaysStops, Bool.or_eq_true] at h
    rw [evaluateHOLFiniteState_eq_evaluate_def]
    dsimp only
    cases h1 : (evaluateHOLFiniteState s a).1 with
    | none =>
      rcases h with ha | hb
      · exact absurd h1 (alwaysStops_sound ha s)
      · exact alwaysStops_sound hb _
    | some r =>
      simp [h1]
  | .dec n sh e b => by
    intro s
    simp only [alwaysStops] at h
    rw [evaluateHOLFiniteState_eq_evaluate_def]
    dsimp only
    split
    · simp
    · split
      · exact alwaysStops_sound h _
      · simp
  | .decCall rn sh f args k => by
    intro s
    simp only [alwaysStops] at h
    rw [evaluateHOLFiniteState_eq_evaluate_def]
    dsimp only
    repeat' split
    all_goals first | exact alwaysStops_sound h _ | simp
  | .ite c a b => by
    intro s
    simp only [alwaysStops, Bool.and_eq_true] at h
    rw [evaluateHOLFiniteState_eq_evaluate_def]
    dsimp only
    split
    · split
      · exact alwaysStops_sound h.2 s
      · exact alwaysStops_sound h.1 s
    · simp
  | .skip | .assign _ _ _ | .primitive _ _ _ | .store _ _ | .store32 _ _ | .storeByte _ _
  | .annot _ _ | .shMemLoad _ _ _ _ | .shMemStore _ _ _ | .while _ _ | .break | .continue
  | .call _ _ _ | .extCall _ _ _ _ _ | .tick => by
    simp [alwaysStops] at h

/-- If `a` never falls through, `if c { a } ; b` executes at most one of `a` or `b`. -/
theorem cost_seq_ite_stops {X : Ctx 64} {c : ExpHOL 64} {a b : ProgHOL 64} {Ba Bb : Nat}
    (hs : alwaysStops a = true) (ha : Cost σ X a Ba) (hb : Cost σ X b Bb) :
    Cost σ X (.seq (.ite c a .skip) b) (max Ba Bb) := by
  intro s hX hg
  refine ⟨?_, inCtx_eval hX _⟩
  revert hg
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq _ _)]
  dsimp only
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.ite _ _ _)]
  dsimp only
  cases he : ev s c with
  | none => simp only [ev] at he; rw [he]; intro _; dsimp only; omega
  | some v =>
    simp only [ev] at he; rw [he]
    cases v with
    | rStruct _ => intro _; dsimp only; omega
    | nStruct _ => intro _; dsimp only; omega
    | val wl =>
      cases wl with
      | word w =>
        dsimp only
        by_cases h0 : w = 0
        · simp only [h0, ↓reduceIte]
          rw [evaluateHOLFiniteState_eq_evaluate_def s .skip]
          dsimp only
          intro hg
          have hb' := (hb s hX hg).1
          omega
        · simp only [h0, ↓reduceIte]
          cases h1 : (evaluateHOLFiniteState s a).1 with
          | none => exact absurd h1 (alwaysStops_sound hs s)
          | some r =>
            dsimp only
            intro hg
            have ha' := (ha s hX hg).1
            omega

/-- Nested variant: `if c1 { if c2 { a } } ; b` where `a` never falls through. -/
theorem cost_seq_ite2_stops {X : Ctx 64} {c1 c2 : ExpHOL 64} {a b : ProgHOL 64} {Ba Bb : Nat}
    (hs : alwaysStops a = true) (ha : Cost σ X a Ba) (hb : Cost σ X b Bb) :
    Cost σ X (.seq (.ite c1 (.ite c2 a .skip) .skip) b) (max Ba Bb) := by
  intro s hX hg
  refine ⟨?_, inCtx_eval hX _⟩
  revert hg
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq _ _)]
  dsimp only
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.ite c1 _ _)]
  dsimp only
  cases he1 : ev s c1 with
  | none => simp only [ev] at he1; rw [he1]; intro _; dsimp only; omega
  | some v1 =>
    simp only [ev] at he1; rw [he1]
    cases v1 with
    | rStruct _ => intro _; dsimp only; omega
    | nStruct _ => intro _; dsimp only; omega
    | val wl1 =>
      cases wl1 with
      | word w1 =>
        dsimp only
        by_cases h10 : w1 = 0
        · simp only [h10, ↓reduceIte]
          rw [evaluateHOLFiniteState_eq_evaluate_def s .skip]
          dsimp only
          intro hg
          have hb' := (hb s hX hg).1
          omega
        · simp only [h10, ↓reduceIte]
          rw [evaluateHOLFiniteState_eq_evaluate_def s (.ite c2 _ _)]
          dsimp only
          cases he2 : ev s c2 with
          | none => simp only [ev] at he2; rw [he2]; intro _; dsimp only; omega
          | some v2 =>
            simp only [ev] at he2; rw [he2]
            cases v2 with
            | rStruct _ => intro _; dsimp only; omega
            | nStruct _ => intro _; dsimp only; omega
            | val wl2 =>
              cases wl2 with
              | word w2 =>
                dsimp only
                by_cases h20 : w2 = 0
                · simp only [h20, ↓reduceIte]
                  rw [evaluateHOLFiniteState_eq_evaluate_def s .skip]
                  dsimp only
                  intro hg
                  have hb' := (hb s hX hg).1
                  omega
                · simp only [h20, ↓reduceIte]
                  cases h1 : (evaluateHOLFiniteState s a).1 with
                  | none => exact absurd h1 (alwaysStops_sound hs s)
                  | some r =>
                    dsimp only
                    intro hg
                    have ha' := (ha s hX hg).1
                    omega

/-- A void call `.call (some (none, none)) f args` preserves caller locals when it completes normally. -/
theorem callD_keeps_locals {f : MlS} {args : List (ExpHOL 64)} {s : PanSemStateFiniteExact 64 σ}
    (h : (evaluateHOLFiniteState s (.call (some (none, none)) f args)).1 = none) :
    (evaluateHOLFiniteState s (.call (some (none, none)) f args)).2.locals = s.locals := by
  revert h
  rw [evaluateHOLFiniteState_eq_evaluate_def]
  dsimp only
  repeat' split
  all_goals intro h; simp at h ⊢

/-- Evaluating `x == k` when local `x` holds word `w`. -/
theorem ev_var_eq_const {s : PanSemStateFiniteExact 64 σ} {x : MlS} {w k : BitVec 64}
    (hx : s.locals.lookup x = some (.val (.word w))) :
    ev s (.cmp .equal (.var .local x) (.const k)) =
      some (.val (.word (if w = k then 1#64 else 0#64))) := by
  simp only [ev, evalHOLExact, hx, Flapjack.Compiler.Encoders.Asm.wordCmpHOL]
  by_cases hwk : w = k <;> simp [hwk]

/-- One step of a mutually exclusive `if x == k { call f(args) }; rest` chain under `x = w`. -/
theorem costP_ite_eq_callD {X : Ctx 64} {x f : MlS} {w k : BitVec 64}
    {args : List (ExpHOL 64)} {rest : ProgHOL 64} {Bc Br : Nat}
    (hc : Cost σ X (.call (some (none, none)) f args) Bc)
    (hr : Inv.CostP σ X (fun s => s.locals.lookup x = some (.val (.word w))) rest Br) :
    Inv.CostP σ X (fun s => s.locals.lookup x = some (.val (.word w)))
      (.seq (.ite (.cmp .equal (.var .local x) (.const k)) (.call (some (none, none)) f args) .skip) rest)
      ((if w = k then Bc else 0) + Br) := by
  intro s hX hw
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq _ _)]
  dsimp only
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.ite _ _ _)]
  dsimp only
  have hev := ev_var_eq_const (k := k) hw
  simp only [ev] at hev
  rw [hev]
  dsimp only
  by_cases hwk : w = k
  · simp only [hwk, ↓reduceIte]
    have h10 : (1#64 : BitVec 64) ≠ 0 := by decide
    simp only [h10, ↓reduceIte]
    cases hcall : (evaluateHOLFiniteState s (.call (some (none, none)) f args)).1 with
    | none =>
      dsimp only
      intro hg
      have hloc := callD_keeps_locals hcall
      have hc' := (hc s hX (by rw [hcall]; exact good_none)).1
      have hr' := hr _ (inCtx_eval hX _) (by dsimp only; rw [hloc]; exact hw) hg
      omega
    | some r =>
      dsimp only
      intro hg
      have hc' := (hc s hX hg).1
      omega
  · simp only [hwk, ↓reduceIte]
    have h00 : (0#64 : BitVec 64) = 0 := rfl
    simp only [h00, ↓reduceIte]
    rw [evaluateHOLFiniteState_eq_evaluate_def s .skip]
    dsimp only
    intro hg
    have hr' := hr s hX hw hg
    omega

/-- Evaluating `x == k` fails (returns `none`) when local `x` is not a word value. -/
theorem ev_var_eq_const_none {s : PanSemStateFiniteExact 64 σ} {x : MlS} {k : BitVec 64}
    (hx : ∀ w, s.locals.lookup x ≠ some (.val (.word w))) :
    ev s (.cmp .equal (.var .local x) (.const k)) = none := by
  simp only [ev, evalHOLExact]
  cases hlk : s.locals.lookup x with
  | none => rfl
  | some v =>
    cases v with
    | val wl =>
      cases wl with
      | word w => exact absurd hlk (hx w)
    | rStruct _ => rfl
    | nStruct _ => rfl

/-- Four mutually exclusive `if x == 1/2/3/4 { call_i }; ret` guards charge at most the max of the 4 calls. -/
theorem cost_chain4 {X : Ctx 64} {x f1 f2 f3 f4 : MlS}
    {a1 a2 a3 a4 : List (ExpHOL 64)} {tail : ProgHOL 64} {B Bt : Nat}
    (h1 : Cost σ X (.call (some (none, none)) f1 a1) B)
    (h2 : Cost σ X (.call (some (none, none)) f2 a2) B)
    (h3 : Cost σ X (.call (some (none, none)) f3 a3) B)
    (h4 : Cost σ X (.call (some (none, none)) f4 a4) B)
    (ht : Cost σ X tail Bt) :
    Cost σ X
      (.seq (.ite (.cmp .equal (.var .local x) (.const 1#64)) (.call (some (none, none)) f1 a1) .skip)
        (.seq (.ite (.cmp .equal (.var .local x) (.const 2#64)) (.call (some (none, none)) f2 a2) .skip)
          (.seq (.ite (.cmp .equal (.var .local x) (.const 3#64)) (.call (some (none, none)) f3 a3) .skip)
            (.seq (.ite (.cmp .equal (.var .local x) (.const 4#64)) (.call (some (none, none)) f4 a4) .skip)
              tail)))) (B + Bt) := by
  intro s hX hg
  refine ⟨?_, inCtx_eval hX _⟩
  by_cases hx : ∃ w, s.locals.lookup x = some (.val (.word w))
  · obtain ⟨w, hw⟩ := hx
    have hp :=
      costP_ite_eq_callD (x := x) (w := w) (k := 1#64) h1
        (costP_ite_eq_callD (x := x) (w := w) (k := 2#64) h2
          (costP_ite_eq_callD (x := x) (w := w) (k := 3#64) h3
            (costP_ite_eq_callD (x := x) (w := w) (k := 4#64) h4
              (Inv.costP_of_cost ht))))
    have hrun := hp s hX hw hg
    have hsum : (if w = 1#64 then B else 0) +
        ((if w = 2#64 then B else 0) +
          ((if w = 3#64 then B else 0) +
            ((if w = 4#64 then B else 0) + Bt))) ≤ B + Bt := by
      by_cases e1 : w = 1#64
      · subst e1; simp
      by_cases e2 : w = 2#64
      · subst e2; simp
      by_cases e3 : w = 3#64
      · subst e3; simp
      by_cases e4 : w = 4#64
      · subst e4; simp
      simp [e1, e2, e3, e4]
    omega
  · have hx' : ∀ w, s.locals.lookup x ≠ some (.val (.word w)) := fun w hw => hx ⟨w, hw⟩
    have hev := ev_var_eq_const_none (k := 1#64) hx'
    simp only [ev] at hev
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq _ _)]
    dsimp only
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.ite _ _ _)]
    simp [hev]

/-! ## 2. Compact literal callee table (built from `Walk.hFind23` + already-proved fast overrides) -/

private def seedH23 : List (MlS × Nat) :=
  [(nm "tx_encode_bound", 6677721354682857685356),
   (nm "alloc", 2),
   (nm "rlp_encode_word", 34359738445),
   (nm "tx_put_u256", 112742891643),
   (nm "tx_put_to", 44023414877),
   (nm "rlp_encode_bytes", 44023414876),
   (nm "rlp_list_header_len", 67),
   (nm "rlp_encode_list_header", 34359738446),
   (nm "heap_mark", 0),
   (nm "keccak256", 3154393236879211233689),
   (nm "heap_release", 0),
   (nm "u256_is_zero", 0),
   (nm "u256_lt", 0),
   (nm "u256_gt", 1),
   (nm "u256_fits_word", 0),
   (nm "u256_add", 0),
   (nm "u256_eq", 0),
   (nm "sender_address_from_public_key", 3154393236888874910125)]

private theorem seedH23_all :
    seedH23.all (fun p => InitECandidate.Solver.Walk.hFind23 p.1 == some p.2) = true := by
  decide_cbv

private theorem seedH23_sound_aux {ps : List (MlS × Nat)}
    (h : ps.all (fun p => InitECandidate.Solver.Walk.hFind23 p.1 == some p.2) = true) :
    StateSound σ guestCtx (ps, [], []) := by
  induction ps with
  | nil => exact stateSound_empty
  | cons p rest ih =>
    simp only [List.all_cons, Bool.and_eq_true, beq_iff_eq] at h
    exact overrideCost_sound (ih h.2) (InitECandidate.Solver.Walk.hFind23_cost h.1)

private def seedBase : TblState :=
  overrideCost (overrideCost (overrideCost (overrideCost (seedH23, [], [])
    (nm "secp256k1_recover") TxAl.recP)
    (nm "tx_put_access_list") (InitECandidate.Solver.Bnm.apPriceW InitECandidate.Solver.Bnm.outerPrice3))
    (nm "tx_put_blob_hashes") InitECandidate.Solver.Bnm.TxPutFast.tbhPrice)
    (nm "tx_put_authorizations") InitECandidate.Solver.Bnm.TxPutFast.authPrice

private theorem seedBase_sound : StateSound σ guestCtx seedBase :=
  overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound
    (seedH23_sound_aux seedH23_all) TxAl.rec_cost)
    InitECandidate.Solver.Bnm.ap_cost3)
    InitECandidate.Solver.Bnm.TxPutFast.tx_put_blob_hashes_cost)
    InitECandidate.Solver.Bnm.TxPutFast.tx_put_authorizations_cost

private def hashNames : List String :=
  ["tx_encode_generic", "tx_signing_hash_mode",
   "signing_hash_pre155", "signing_hash_155", "signing_hash_2930",
   "signing_hash_1559", "signing_hash_4844", "signing_hash_7702"]

private def srpTbl : TblState :=
  ThirdNamedCostReplay.replayNamed hashNames seedBase

private theorem srpTbl_sound : StateSound σ guestCtx srpTbl :=
  ThirdNamedCostReplay.replayNamed_sound hashNames seedBase_sound

/-! ## 3. Certified branch-tightening cost evaluator `costSrp` -/

/-- Recognize a 4-way mutually exclusive `if x == 1/2/3/4 { call_i }; tail` chain. -/
def priceChain4 (st : TblState) (a b : ProgHOL 64) : Option Nat :=
  match a, b with
  | .ite (.cmp .equal (.var .local x1) (.const 1#64)) (.call (some (none, none)) f1 a1) .skip,
    .seq (.ite (.cmp .equal (.var .local x2) (.const 2#64)) (.call (some (none, none)) f2 a2) .skip)
      (.seq (.ite (.cmp .equal (.var .local x3) (.const 3#64)) (.call (some (none, none)) f3 a3) .skip)
        (.seq (.ite (.cmp .equal (.var .local x4) (.const 4#64)) (.call (some (none, none)) f4 a4) .skip)
          tail)) =>
    if x1 == x2 && x2 == x3 && x3 == x4 then
      match CompactCostReplay.price st (.call (some (none, none)) f1 a1),
            CompactCostReplay.price st (.call (some (none, none)) f2 a2),
            CompactCostReplay.price st (.call (some (none, none)) f3 a3),
            CompactCostReplay.price st (.call (some (none, none)) f4 a4),
            CompactCostReplay.price st tail with
      | some b1, some b2, some b3, some b4, some bt =>
        some (max (max b1 b2) (max b3 b4) + bt)
      | _, _, _, _, _ => none
    else none
  | _, _ => none

theorem priceChain4_sound {st : TblState} (hs : StateSound σ guestCtx st)
    {a b : ProgHOL 64} {B : Nat} (h : priceChain4 st a b = some B) :
    Cost σ guestCtx (.seq a b) B := by
  unfold priceChain4 at h
  split at h
  · rename_i x1 f1 a1 x2 f2 a2 x3 f3 a3 x4 f4 a4 tail
    split at h
    · rename_i hxs
      simp only [Bool.and_eq_true, beq_iff_eq] at hxs
      obtain ⟨⟨rfl, rfl⟩, rfl⟩ := hxs
      split at h
      · rename_i b1 b2 b3 b4 bt p1 p2 p3 p4 pt
        cases h
        let M := max (max b1 b2) (max b3 b4)
        exact cost_chain4
          ((CompactCostReplay.program_cost hs p1).mono (show b1 ≤ M by omega))
          ((CompactCostReplay.program_cost hs p2).mono (show b2 ≤ M by omega))
          ((CompactCostReplay.program_cost hs p3).mono (show b3 ≤ M by omega))
          ((CompactCostReplay.program_cost hs p4).mono (show b4 ≤ M by omega))
          (CompactCostReplay.program_cost hs pt)
      · cases h
    · cases h
  · cases h

/-- Dedicated branch-tightening evaluator exploiting early-return exclusivity and
four-way mutually exclusive `if x == 1/2/3/4` guards. -/
def costSrp (fuel : Nat) (st : TblState) (p : ProgHOL 64) : Option Nat :=
  match fuel with
  | 0 => CompactCostReplay.price st p
  | fuel + 1 =>
    match p with
    | .dec _ _ _ b => costSrp fuel st b
    | .decCall _ _ f _ k =>
      match st.1.lookup f, costSrp fuel st k with
      | some bf, some bk => some (1 + bf + bk)
      | _, _ => none
    | .seq a b =>
      match priceChain4 st a b with
      | some B => some B
      | none =>
        match a with
        | .ite _ (.ite _ a0 .skip) .skip =>
          if alwaysStops a0 then
            match costSrp fuel st a0, costSrp fuel st b with
            | some ba, some bb => some (max ba bb)
            | _, _ => none
          else
            match CompactCostReplay.price st a, costSrp fuel st b with
            | some ba, some bb => some (ba + bb)
            | _, _ => none
        | .ite _ a0 .skip =>
          if alwaysStops a0 then
            match costSrp fuel st a0, costSrp fuel st b with
            | some ba, some bb => some (max ba bb)
            | _, _ => none
          else
            match CompactCostReplay.price st a, costSrp fuel st b with
            | some ba, some bb => some (ba + bb)
            | _, _ => none
        | _ =>
          match CompactCostReplay.price st a, costSrp fuel st b with
          | some ba, some bb => some (ba + bb)
          | _, _ => none
    | _ => CompactCostReplay.price st p

theorem costSrp_sound {st : TblState} (hs : StateSound σ guestCtx st) :
    ∀ (fuel : Nat) (p : ProgHOL 64) (B : Nat), costSrp fuel st p = some B → Cost σ guestCtx p B
  | 0, p, B, h => CompactCostReplay.program_cost hs h
  | fuel + 1, p, B, h => by
    have fallback {x y : ProgHOL 64}
        (hxy : (match CompactCostReplay.price st x, costSrp fuel st y with
          | some ba, some bb => some (ba + bb) | _, _ => none) = some B) :
        Cost σ guestCtx (.seq x y) B := by
      cases hx : CompactCostReplay.price st x with
      | none => simp [hx] at hxy
      | some ba =>
        cases hy : costSrp fuel st y with
        | none => simp [hx, hy] at hxy
        | some bb =>
          simp only [hx, hy, Option.some.injEq] at hxy
          subst hxy
          exact cost_seq (CompactCostReplay.program_cost hs hx) (costSrp_sound hs fuel y bb hy)
    cases p with
    | dec _ _ _ b =>
      simp only [costSrp] at h
      exact cost_dec (costSrp_sound hs fuel b B h)
    | decCall _ _ f _ k =>
      simp only [costSrp] at h
      cases hf : st.1.lookup f with
      | none => simp [hf] at h
      | some bf =>
        cases hk : costSrp fuel st k with
        | none => simp [hf, hk] at h
        | some bk =>
          simp only [hf, hk, Option.some.injEq] at h
          subst h
          exact cost_decCall (calleeCost_of_tbl hs.1 hf) (costSrp_sound hs fuel k bk hk)
    | seq a b =>
      unfold costSrp at h
      dsimp only at h
      cases hc4 : priceChain4 st a b with
      | some B4 =>
        rw [hc4] at h; cases h
        exact priceChain4_sound hs hc4
      | none =>
        rw [hc4] at h
        dsimp only at h
        split at h
        · rename_i c1 c2 a0
          by_cases hst : alwaysStops a0 = true
          · rw [if_pos hst] at h
            cases ha : costSrp fuel st a0 with
            | none => simp [ha] at h
            | some ba =>
              cases hb : costSrp fuel st b with
              | none => simp [ha, hb] at h
              | some bb =>
                simp only [ha, hb, Option.some.injEq] at h; subst h
                exact cost_seq_ite2_stops hst (costSrp_sound hs fuel a0 ba ha) (costSrp_sound hs fuel b bb hb)
          · rw [if_neg hst] at h
            exact fallback h
        · rename_i c0 a0 _
          by_cases hst : alwaysStops a0 = true
          · rw [if_pos hst] at h
            cases ha : costSrp fuel st a0 with
            | none => simp [ha] at h
            | some ba =>
              cases hb : costSrp fuel st b with
              | none => simp [ha, hb] at h
              | some bb =>
                simp only [ha, hb, Option.some.injEq] at h; subst h
                exact cost_seq_ite_stops hst (costSrp_sound hs fuel a0 ba ha) (costSrp_sound hs fuel b bb hb)
          · rw [if_neg hst] at h
            exact fallback h
        · exact fallback h
    | _ => exact CompactCostReplay.program_cost hs h

/-! ## 4. Certified bounds for `signature_recovery_parameters` and `recover_sender_with_chain_id` -/

def srpBody : ProgHOL 64 :=
  (fnEntry Guest.Software.guestFn_signature_recovery_parameters).2.2.1

abbrev srpPriceFast : Nat := 41877798516363441556050

theorem srpBody_cost : Cost σ guestCtx srpBody srpPriceFast :=
  costSrp_sound (srpTbl_sound (σ := σ)) 100 srpBody srpPriceFast (by decide_cbv)

theorem code_srp :
    guestCode (nm "signature_recovery_parameters") =
      some ([(nm "tx", .one), (nm "chain_id", .one), (nm "out_hash", .one)], srpBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_signature_recovery_parameters =
      (nm "signature_recovery_parameters",
       [(nm "tx", .one), (nm "chain_id", .one), (nm "out_hash", .one)], srpBody, .one) := by
    unfold srpBody
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 339) (by decide)) ⟨_, rfl⟩ h

theorem signature_recovery_parameters_cost_fast :
    CalleeCost σ guestCtx (nm "signature_recovery_parameters") srpPriceFast := by
  intro vs body callee rs hLookup
  obtain ⟨params, hCode⟩ := lookupCode_some hLookup
  rw [guestCtx_code, code_srp] at hCode
  have he : body = srpBody := (congrArg (fun row => row.2.1) (Option.some.inj hCode)).symm
  rw [he]
  exact srpBody_cost

private def recBaseH23 : List (MlS × Nat) :=
  [(nm "sender_address_from_public_key", 3154393236888874910125),
   (nm "heap_mark", 0), (nm "alloc", 2), (nm "heap_release", 0)]

private theorem recBaseH23_all :
    recBaseH23.all (fun p => InitECandidate.Solver.Walk.hFind23 p.1 == some p.2) = true := by
  decide_cbv

private def recSeed : TblState :=
  overrideCost (overrideCost (recBaseH23, [], [])
    (nm "secp256k1_recover") TxAl.recP)
    (nm "signature_recovery_parameters") srpPriceFast

private theorem recSeed_sound : StateSound σ guestCtx recSeed :=
  overrideCost_sound (overrideCost_sound (seedH23_sound_aux recBaseH23_all) TxAl.rec_cost)
    signature_recovery_parameters_cost_fast

def stateFast : TblState :=
  ThirdNamedCostReplay.replayNamed
    ["recover_transaction_public_key", "recover_sender_with_chain_id"] recSeed

theorem stateFast_sound : StateSound σ guestCtx stateFast :=
  ThirdNamedCostReplay.replayNamed_sound _ recSeed_sound

abbrev recoverPriceFast : Nat := 55878877269418171312096

theorem recover_cost_fast :
    CalleeCost σ guestCtx (nm "recover_sender_with_chain_id") recoverPriceFast :=
  calleeCost_of_tbl (stateFast_sound (σ := σ)).1 (by decide_cbv)

#print axioms recover_cost_fast

end InitECandidate.Solver.TxAl.RecoverFast
