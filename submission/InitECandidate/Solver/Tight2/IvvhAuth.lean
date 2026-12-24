import InitECandidate.Solver.Tight2.IvvhRlpLen
import InitECandidate.Solver.MemSafe.Rec.TxAcc
import InitECandidate.Solver.MemSafe.Rec.TxAuth

/-!
# Cut #4 (Part 2) — Linear-in-payload-length bounds for `decode_authorizations` & `decode_access_list`

Under `SlPreG vs s := (∃ Γ, G Types.guestC Hooks.guestHooksR Γ s) ∧ SlPre vs s`:
1. **`decode_authorizations_cost_tight`**: `bAuthTight ≈ 8.35 × 10^11` (down 3,700,000× from `3.06 × 10^18`).
2. **`decode_access_list_cost_tight`**: `bAccTight ≈ 8.48 × 10^11` (down 36,000,000× from `3.06 × 10^19`).

Both use `costP_while_weighted_split` with potential `c * (sumLen M1 L0 C - sumLen M1 L0 I)`,
where `M1` is the slice-array memory right after the outer `rlp_list_to_slices(p, len)` call,
preserved on `[L0, L0 + 16 * C)` across every iteration via `FzB` + `DI` (`MR`).
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 2000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Tight2
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Rlp.LcFast (Hspan)
open InitECandidate.Solver.Spec.Mpt.Dec (SlPre FreshFoot SIn ev_rfield_w)
open InitECandidate.Solver.Spec.Mpt.Leaves
open InitECandidate.Solver.MemSafe
open InitECandidate.Solver.MemSafe.WaveHelpers hiding heap_ord
open InitECandidate.Solver.MemSafe.MptH
open InitECandidate.Solver.MemSafe.Rec
open PayloadDecoder
open PayloadDecoder.AuthAccFast

variable {σ : Type}

/-! ## 1. `SlPreG`, `sumLen` helpers, and `noBrk` checker -/

def SlPreG (vs : List (ValueHOL 64)) (s : State σ) : Prop :=
  (∃ Γ, G Types.guestC (Hooks.guestHooksR (σ := σ)) Γ s) ∧ SlPre vs s

theorem sumLen_mono (M : Mem) (L0 : BitVec 64) : ∀ {a b : Nat}, a ≤ b → sumLen M L0 a ≤ sumLen M L0 b := by
  intro a b h
  induction b with
  | zero =>
    have ha : a = 0 := by omega
    subst ha; exact le_rfl
  | succ b ih =>
    rcases Nat.eq_or_lt_of_le h with rfl | hlt
    · exact le_rfl
    · have := ih (by omega)
      simp only [sumLen]; omega

def noBrkB : ProgHOL 64 → Bool
  | .skip => true
  | .assign .local _ _ => true
  | .store _ _ => true
  | .raise _ _ => true
  | .while _ _ => true
  | .call (some (_, none)) _ _ => true
  | .seq a b => noBrkB a && noBrkB b
  | .ite _ a b => noBrkB a && noBrkB b
  | .dec _ _ _ k => noBrkB k
  | .decCall _ _ _ _ k => noBrkB k
  | _ => false

theorem noBrkB_sound : ∀ p : ProgHOL 64, noBrkB p = true →
    ∀ s : State σ, (evaluateHOLFiniteState s p).1 ≠ some .break
  | .skip, _, s => by rw [evaluateHOLFiniteState_eq_evaluate_def]; simp
  | .assign .local _ _, _, s => by
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    split <;> (try split) <;> simp
  | .store _ _, _, s => by
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    split <;> (try split) <;> (try split) <;> simp
  | .raise _ _, _, s => by
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    split <;> (try split) <;> simp
  | .while c body, _, s => by
    suffices ∀ n (u : State σ), u.clock < n → (evaluateHOLFiniteState u (.while c body)).1 ≠ some .break from
      this (s.clock + 1) s (Nat.lt_succ_self _)
    intro n
    induction n with
    | zero => intro u hu; omega
    | succ n ih =>
      intro u hu
      rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      split
      · split
        · split
          · simp
          · rename_i hclk
            have hdec : (decClockHOLFinite u).clock < n := by simp [decClockHOLFinite]; omega
            cases hb : evaluateHOLFiniteState (decClockHOLFinite u) body with
            | mk rb ub =>
              have hle : ub.clock ≤ (decClockHOLFinite u).clock := by
                have := evaluateHOLFiniteState_clock_le (decClockHOLFinite u) body
                rw [hb] at this; exact this
              cases rb with
              | none => exact ih ub (by omega)
              | some r =>
                cases r with
                | «continue» => exact ih ub (by omega)
                | «break» => simp
                | _ => simp
        · simp
      · simp
  | .seq a b, h, s => by
    simp only [noBrkB, Bool.and_eq_true] at h
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    cases h1 : evaluateHOLFiniteState s a with
    | mk r1 t1 =>
      dsimp only
      cases r1 with
      | none => exact noBrkB_sound b h.2 t1
      | some rv => intro hbr; exact noBrkB_sound a h.1 s (by rw [h1]; exact hbr)
  | .ite _ a b, h, s => by
    simp only [noBrkB, Bool.and_eq_true] at h
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    split
    · split
      · exact noBrkB_sound b h.2 s
      · exact noBrkB_sound a h.1 s
    · simp
  | .dec _ _ _ k, h, s => by
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    split
    · simp
    · split
      · exact noBrkB_sound k h _
      · simp
  | .decCall _ _ _ _ k, h, s => by
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    split
    · simp
    · split
      · simp
      · split
        · simp
        · cases h1 : evaluateHOLFiniteState (_ : State σ) _ with
          | mk r1 t1 =>
            cases r1 with
            | none => simp
            | some rv =>
              cases rv with
              | returned _ =>
                dsimp only; split
                · exact noBrkB_sound k h _
                · simp
              | _ => simp
  | .call (some (ret, none)) _ _, _, s => by
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    split
    · simp
    · split
      · simp
      · split
        · simp
        · cases h1 : evaluateHOLFiniteState (_ : State σ) _ with
          | mk r1 t1 =>
            cases r1 with
            | none => simp
            | some rv =>
              cases rv with
              | returned _ =>
                dsimp only; split
                · cases ret with
                  | none => simp
                  | some kv => dsimp only; split <;> simp
                · simp
              | _ => simp
  | .assign .global _ _, h, _ => by cases h
  | .storeByte _ _, h, _ => by cases h
  | .store32 _ _, h, _ => by cases h
  | .shMemLoad .., h, _ => by cases h
  | .shMemStore .., h, _ => by cases h
  | .return _, h, _ => by cases h
  | .tick, h, _ => by cases h
  | .annot _ _, h, _ => by cases h
  | .extCall _ _ _ _ _, h, _ => by cases h
  | .break, h, _ => by cases h
  | .continue, h, _ => by cases h
  | .call none _ _, h, _ => by cases h
  | .call (some (_, some _)) _ _, h, _ => by cases h

/-! ## 2. `CostR` combinators with preconditions & `FunSpec` -/

theorem costR_pre {P Q : State σ → Prop} {p : ProgHOL 64} {Bc Be : Nat}
    (h : CostR Q p Bc Be) (hPQ : ∀ s, InCtx s guestCtx → P s → Q s) : CostR P p Bc Be :=
  fun s hs hP hg => h s hs (hPQ s hs hP) hg

theorem costR_decP {P : State σ → Prop} {x : MlS} {sh : ShapeHOL} {e : ExpHOL 64} {k : ProgHOL 64}
    {Bc Be : Nat}
    (hk : ∀ s v, InCtx s guestCtx → P s → ev s e = some v →
      shapeEqHOL sh (shapeOfHOLExact v) = true →
      CostR (fun t => t = setVarHOLFinite x v s) k Bc Be) :
    CostR P (.dec x sh e k) Bc Be := by
  intro s hs hP hg
  revert hg
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.dec x sh e k)]
  dsimp only
  split
  · intro _; exact ⟨(fun h => by rcases h with h | h <;> cases h), (fun _ => by dsimp only; omega)⟩
  · rename_i v hv
    split
    · rename_i hsh
      intro hg
      have hc := hk s v hs hP hv hsh (setVarHOLFinite x v s) hs rfl hg
      simp only [setVarHOLFinite] at hc ⊢
      exact hc
    · intro _; exact ⟨(fun h => by rcases h with h | h <;> cases h), (fun _ => by dsimp only; omega)⟩

theorem costR_seq_guard {P : State σ → Prop} {c : ExpHOL 64} {x : MlS} {e : ExpHOL 64} {k : ProgHOL 64}
    {Bc Be : Nat}
    (hk : CostR (fun s => P s ∧ ev s c = some (.val (.word 0))) k Bc Be) :
    CostR P (.seq (.ite c (.raise x e) .skip) k) Bc Be := by
  intro s hs hP hg
  revert hg
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq (.ite c (.raise x e) .skip) k)]
  dsimp only
  cases hite : evaluateHOLFiniteState s (.ite c (.raise x e) .skip) with
  | mk r1 t1 =>
    dsimp only
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.ite c (.raise x e) .skip)] at hite
    dsimp only at hite
    split at hite
    · rename_i w hw
      split at hite
      · rename_i hw0
        rw [evaluateHOLFiniteState_eq_evaluate_def s .skip] at hite
        simp only [Prod.mk.injEq] at hite
        obtain ⟨rfl, rfl⟩ := hite
        dsimp only; intro hg
        exact hk s hs ⟨hP, by rw [hw0] at hw; exact hw⟩ hg
      · rw [evaluateHOLFiniteState_eq_evaluate_def s (.raise x e)] at hite
        dsimp only at hite
        split at hite
        · split_ifs at hite
          · obtain ⟨rfl, rfl⟩ := Prod.mk.inj hite.symm
            simp only [emptyLocalsHOLFinite]; intro _; exact ⟨(fun h => by rcases h with h | h <;> cases h), (fun _ => by omega)⟩
          · obtain ⟨rfl, rfl⟩ := Prod.mk.inj hite.symm
            dsimp only; intro _; exact ⟨(fun h => by rcases h with h | h <;> cases h), (fun _ => by omega)⟩
        · obtain ⟨rfl, rfl⟩ := Prod.mk.inj hite.symm
          dsimp only; intro _; exact ⟨(fun h => by rcases h with h | h <;> cases h), (fun _ => by omega)⟩
    · obtain ⟨rfl, rfl⟩ := Prod.mk.inj hite.symm
      dsimp only; intro _; exact ⟨(fun h => by rcases h with h | h <;> cases h), (fun _ => by omega)⟩

theorem costR_decCallP {P : State σ → Prop} {x : MlS} {sh : ShapeHOL} {f : MlS}
    {args : List (ExpHOL 64)} {k : ProgHOL 64}
    {Pre : List (ValueHOL 64) → State σ → Prop}
    {R : List (ValueHOL 64) → State σ → PanSemResultExact 64 → State σ → Prop}
    {Bf Bkc Bke : Nat}
    (hf : Inv.CalleeCostP σ guestCtx f Pre Bf)
    (hPre : ∀ s, InCtx s guestCtx → P s → ∀ vs, evs s args = some vs →
      ∀ callee, Pre vs (callEntryStateHOLFinite s callee))
    (hSpec : FunSpec σ guestCtx f R)
    (hk : ∀ s vs callee v st, InCtx s guestCtx → P s → evs s args = some vs →
      R vs (callEntryStateHOLFinite s callee) (.returned v) st →
      shapeEqHOL (shapeOfHOLExact v) sh = true →
      CostR (fun t => t = setVarHOLFinite x v { st with locals := s.locals }) k Bkc Bke) :
    CostR P (.decCall x sh f args k) (1 + Bf + Bkc) (1 + Bf + Bke) := by
  intro s hs hP hg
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
                have hc1 := hf vs bdy cl rs hlk st0 hs ⟨rfl, hPre s hs hP vs hvs cl⟩ (by rw [hb]; simp [Good])
                rw [hb] at hc1; dsimp only at hc1
                have hR := hSpec vs bdy cl rs hlk st0 hs rfl (.returned v) (by rw [hb])
                rw [hb] at hR; dsimp only at hR
                set u1 := setVarHOLFinite x v { st1 with locals := s.locals }
                have hu1 : InCtx u1 guestCtx := by have := inCtx_eval (s := st0) hs bdy; rwa [hb] at this
                have hc2 := hk s vs cl v st1 hs hP hvs hR ((Bool.and_eq_true _ _).mp hsh).1 u1 hu1 rfl hg2
                simp only [u1, setVarHOLFinite] at hc2 ⊢
                exact ⟨fun hc => by have := hc2.1 hc; omega, fun he => by have := hc2.2 he; omega⟩
              · intro hg; exact absurd rfl hg.2
            | «break» | «continue» | error => intro hg; exact absurd rfl hg.2
            | timeOut => intro hg; exact absurd rfl hg.1
            | exception _ _ | finalFfi _ =>
              intro hg
              have hc1 := hf vs bdy cl rs hlk st0 hs ⟨rfl, hPre s hs hP vs hvs cl⟩ (by rw [hb]; exact hg)
              rw [hb] at hc1; dsimp only at hc1
              exact ⟨(fun h => by rcases h with h | h <;> cases h),
                (fun _ => by simp only [emptyLocalsHOLFinite]; omega)⟩

theorem costR_decCallRP {P : State σ → Prop} {x : MlS} {sh : ShapeHOL} {f : MlS}
    {args : List (ExpHOL 64)} {k : ProgHOL 64}
    {R : List (ValueHOL 64) → State σ → PanSemResultExact 64 → State σ → Prop}
    {Bf_ret Bf_exit Bkc Bke : Nat}
    (hf : CalleeCostR (σ := σ) f Bf_ret Bf_exit)
    (hSpec : FunSpec σ guestCtx f R)
    (hk : ∀ s vs callee v st, InCtx s guestCtx → P s → evs s args = some vs →
      R vs (callEntryStateHOLFinite s callee) (.returned v) st →
      shapeEqHOL (shapeOfHOLExact v) sh = true →
      CostR (fun t => t = setVarHOLFinite x v { st with locals := s.locals }) k Bkc Bke) :
    CostR P (.decCall x sh f args k) (1 + Bf_ret + Bkc) (max (1 + Bf_exit) (1 + Bf_ret + Bke)) := by
  intro s hs hP hg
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
                have hc1 := hf vs bdy cl rs hlk st0 hs rfl (by rw [hb]; simp [Good])
                rw [hb] at hc1; dsimp only at hc1
                have hR := hSpec vs bdy cl rs hlk st0 hs rfl (.returned v) (by rw [hb])
                rw [hb] at hR; dsimp only at hR
                set u1 := setVarHOLFinite x v { st1 with locals := s.locals }
                have hu1 : InCtx u1 guestCtx := by have := inCtx_eval (s := st0) hs bdy; rwa [hb] at this
                have hc2 := hk s vs cl v st1 hs hP hvs hR ((Bool.and_eq_true _ _).mp hsh).1 u1 hu1 rfl hg2
                simp only [u1, setVarHOLFinite] at hc2 ⊢
                exact ⟨fun hc => by have := hc2.1 hc; omega, fun he => by have := hc2.2 he; omega⟩
              · intro hg; exact absurd rfl hg.2
            | «break» | «continue» | error => intro hg; exact absurd rfl hg.2
            | timeOut => intro hg; exact absurd rfl hg.1
            | exception _ _ | finalFfi _ =>
              intro hg
              have hc1 := hf vs bdy cl rs hlk st0 hs rfl (by rw [hb]; exact hg)
              rw [hb] at hc1; dsimp only at hc1
              exact ⟨(fun h => by rcases h with h | h <;> cases h),
                (fun _ => by simp only [emptyLocalsHOLFinite]; omega)⟩

/-! ## 3. Frozen-memory invariant `MR` and generic `HoareG` preservation lemmas -/

/-- Frozen slice-array memory `[L0, L0 + len)` equal to `M1`. -/
def MR (L0 : BitVec 64) (len : Nat) (M1 : Mem) (Γ : Gam) (q : Ptrs) (mem : Mem) (_ : LocalsH) : Prop :=
  FzB L0.toNat len Γ q ∧ ∀ y : BitVec 64, L0.toNat ≤ y.toNat → y.toNat < L0.toNat + len → mem y = M1 y

theorem mr_call {a : Act σ} {sg' : Sig} {vs : List (ValueHOL 64)} {Γ Γ' : Gam} {q q' : Ptrs}
    {s st : State σ} {L0 : BitVec 64} {len : Nat} {M1 : Mem}
    (co : COutA a sg' vs Γ Γ' q q' s st)
    (hArg : ∀ x, ArgCells sg'.params vs x → ¬ (L0.toNat ≤ x.toNat ∧ x.toNat < L0.toNat + len))
    (h : MR L0 len M1 Γ q s.memory s.globals) : MR L0 len M1 Γ' q' st.memory st.globals := by
  refine ⟨fzB_after (heap_ord co.heap0) (heap_ord co.heap) co.mono co.nf h.1, fun y hy1 hy2 => ?_⟩
  rw [co.frame y (notW_of_fz co.heap0 h.1 hy1 hy2) (fun hx => hArg y hx ⟨hy1, hy2⟩) (h.1 y hy1 hy2).2]
  exact h.2 y hy1 hy2

theorem hoareG_decCall_MR {a : Act σ} (ha : ActOK a guestCtx) {rn : MlS} {sh : ShapeHOL} {f : MlS}
    {args : List (ExpHOL 64)} {sg' : Sig} (hf : CSumm σ guestCtx a.Cb a.H f sg' [])
    (hps : ∀ pt ∈ sg'.params, pt = .any) (hlen : sg'.params.length = args.length)
    (hgw : ∀ g ∈ sg'.gw, g ∈ a.sg.gw) (hgr : sg'.grows = true → a.sg.grows = true)
    {Ar L0 : BitVec 64} {n len : Nat} {M1 : Mem} {L Lf : LocalsH → Prop}
    {L' L2 : ValueHOL 64 → LocalsH → Prop} {k : ProgHOL 64}
    (hL' : ∀ (s st : State σ) (v : ValueHOL 64), L s.locals → shapeEqHOL (shapeOfHOLExact v) sh = true →
      L' v (setVarHOLFinite rn v { st with locals := s.locals }).locals)
    (hk : ∀ v, HoareG σ guestCtx (DI a Ar n (L' v) (MR L0 len M1)) k (DQ a Ar n (L2 v) (MR L0 len M1)))
    (hres : ∀ (m0 m : LocalsH) (v : ValueHOL 64), L m0 → L2 v m →
      Lf (m.resVarEq (rn, m0.lookup rn))) :
    HoareG σ guestCtx (DI a Ar n L (MR L0 len M1)) (.decCall rn sh f args k) (DQ a Ar n Lf (MR L0 len M1)) := by
  refine hoareG_decCallDQ ha hf (funSpec_true _) hgw hgr
    (L' := L') (E' := fun _ => MR L0 len M1) (L2 := L2)
    (E2 := fun _ => MR L0 len M1) (Lf := Lf) (Ef := MR L0 len M1) ?_ hL' ?_ hk hres
    (fun _ _ _ _ _ h => h)
  · intro s _ _ _ _ _ _ _ _ _ vs hvs
    exact ⟨argsOK_any hps (by rw [evs_len2 hvs]; exact hlen),
      fun x hx => absurd hx (argCells_any hps)⟩
  · intro s st vs callee v Γ Γ' q q' _ _ _ _ he hh hB _ hE co _
    exact ⟨Γ', q', ext_trans he co.ext, co.heap,
      blkF_after (heap_ord hh) (heap_ord co.heap) co.mono co.nf hB,
      mr_call co (fun x hx => absurd hx (argCells_any hps)) hE⟩

theorem hoareG_callA_MR {a : Act σ} (ha : ActOK a guestCtx) {w f : MlS} {args : List (ExpHOL 64)}
    {sg' : Sig} (hf : CSumm σ guestCtx a.Cb a.H f sg' [])
    (hps : ∀ pt ∈ sg'.params, pt = .any) (hlen : sg'.params.length = args.length)
    (hgw : ∀ g ∈ sg'.gw, g ∈ a.sg.gw) (hgr : sg'.grows = true → a.sg.grows = true)
    {Ar L0 : BitVec 64} {n len : Nat} {M1 : Mem} {L L' : LocalsH → Prop}
    (h : ∀ (s : State σ) (v : ValueHOL 64), L s.locals →
      isValidValueHOLExact s.toExact .local w v = true → L' (setVarHOLFinite w v s).locals) :
    HoareG σ guestCtx (DI a Ar n L (MR L0 len M1)) (.call (some (some (.local, w), none)) f args)
      (DQ a Ar n L' (MR L0 len M1)) := by
  refine hoareG_callA (summ_funSpec hf) ?_ ?_
  · intro s hs ⟨hL, Γ, p, he, hh, hB, hn, hEs⟩ vs hvs callee v st hR _ hval
    have hA : ArgsOK a.Cb Γ p sg'.params vs :=
      argsOK_any hps (by rw [evs_len2 hvs]; exact hlen)
    obtain ⟨Γ', q', he', hh', hmo, hnf, hnfp, hmod, -⟩ := heap_callMA ha hh hR (by simp [Good])
      (by simp [Abortive]) hA (fun x hx => absurd hx (argCells_any hps)) hgw hgr
    have co : COutA a sg' vs Γ Γ' p q' s st := ⟨hh, he', hh', hmo, hnf, hnfp, hmod⟩
    refine ⟨fun _ => ⟨h s v hL hval, Γ', q', ext_trans he he', ?_,
      blkF_after (heap_ord hh) (heap_ord hh') hmo hnf hB, hn, ?_⟩, fun r' h => absurd h (by simp)⟩
    · exact heap_congr (s := st) ha.hH (t := setKvarHOLFinite .local w v { st with locals := s.locals })
        rfl rfl rfl rfl hh'
    · show MR L0 len M1 Γ' q' st.memory st.globals
      exact mr_call co (fun x hx => absurd hx (argCells_any hps)) hEs
  · intro s hs ⟨hL, Γ, p, he, hh, hB, hn, hEs⟩ vs hvs callee r st hR _ habn
    refine ⟨fun h => absurd h (by simp), fun r' hr' => ?_⟩
    cases hr'
    refine ⟨habn, fun hna => ?_⟩
    have hA : ArgsOK a.Cb Γ p sg'.params vs :=
      argsOK_any hps (by rw [evs_len2 hvs]; exact hlen)
    obtain ⟨Γ', q', he', hh', -⟩ := heap_callMA ha hh hR (abn_good' habn) hna hA
      (fun x hx => absurd hx (argCells_any hps)) hgw hgr
    exact ⟨Γ', q', ext_trans he he', heap_congr (s := st) ha.hH rfl rfl rfl rfl hh'⟩

theorem hoareG_stDIN_MR {a : Act σ} (ha : ActOK a guestCtx) {Ar L0 : BitVec 64} {n len : Nat}
    {M1 : Mem} {L : LocalsH → Prop} {ea ev' : ExpHOL 64}
    (hrng : Ar.toNat + n < 2 ^ 64)
    (hdj : ∀ x : BitVec 64, Overlap Ar.toNat n x → ¬ (L0.toNat ≤ x.toNat ∧ x.toNat < L0.toNat + len))
    (hall : ∀ s : State σ, InCtx s guestCtx → L s.locals → ∀ (w : BitVec 64) (v : ValueHOL 64),
      ev s ea = some (.val (.word w)) → ev s ev' = some v →
      ∃ j, 8 * j + 8 * (flattenHOL v).length ≤ n ∧ w = Ar + BitVec.ofNat 64 (8 * j)) :
    HoareG σ guestCtx (DI a Ar n L (MR L0 len M1)) (.store ea ev') (DQ a Ar n L (MR L0 len M1)) := by
  refine hoareG_store fun s hs ⟨hL, Γ, p, he, hh, hB, hn, hEs⟩ w v mem hw hv hst => ?_
  obtain ⟨j, hj, hws⟩ := hall s hs hL w v hw hv
  obtain ⟨hm, hdom⟩ := Helpers.stores_mod hst
  have hcell : ∀ i, i < (flattenHOL v).length → Overlap Ar.toNat n (w + BitVec.ofNat 64 (8 * i)) := by
    intro i hi
    have e : w + BitVec.ofNat 64 (8 * i) = Ar + BitVec.ofNat 64 (8 * (j + i)) := by
      rw [hws, BitVec.add_assoc, BitVec.ofNat_add_ofNat]; congr 2; omega
    have h8 : (w + BitVec.ofNat 64 (8 * i)).toNat % 8 = 0 := ha.hal _ (hs.2.1 ▸ hdom i hi)
    have ec := Node.cell_toNat_bv hrng (i := j + i) (by omega)
    rw [e, ec] at h8
    rw [e]
    exact ⟨by rw [ec]; exact h8, by rw [ec]; omega, by rw [ec]; omega⟩
  refine ⟨fun _ => ⟨hL, Γ, p, he, ?_, hB, hn, hEs.1, fun y hy1 hy2 => ?_⟩, fun r' h => absurd h (by simp)⟩
  · refine heap_store_buf ha hh hm (fun y ⟨i, hi, hy⟩ => Or.inr ?_) (fun y ⟨i, hi, hy⟩ => ?_)
    · subst hy; exact (hB _ (hcell i hi)).1
    · subst hy; exact Or.inr (Or.inr (Or.inl (hn _ (hcell i hi))))
  · have hny : ¬ ∃ i, i < (flattenHOL v).length ∧ y = w + BitVec.ofNat 64 (8 * i) := by
      rintro ⟨i, hi, rfl⟩
      exact hdj _ (hcell i hi) ⟨hy1, hy2⟩
    dsimp only
    rw [hm y hny]
    exact hEs.2 y hy1 hy2

theorem mr_rd {L0 : BitVec 64} {len : Nat} {M1 : Mem} {Γ : Gam} {q : Ptrs} {mem : Mem} {g : LocalsH}
    (h : MR L0 len M1 Γ q mem g) {y : BitVec 64} (hy1 : L0.toNat ≤ y.toNat) (hy2 : y.toNat < L0.toNat + len) :
    rd mem y = rd M1 y :=
  rd_congr (h.2 y hy1 hy2)

/-! ## 4. `decode_authorizations` tight bound (`bAuthTight ≈ 8.35 × 10^11`) -/

private theorem au_stage_MR {a : Act σ} (ha : ActOK a guestCtx) {rn : MlS} {sh : ShapeHOL} {f : MlS}
    {args : List (ExpHOL 64)} {sg' : Sig} (hf : CSumm σ guestCtx a.Cb a.H f sg' [])
    (hps : ∀ pt ∈ sg'.params, pt = .any) (hlen : sg'.params.length = args.length)
    (hgw : ∀ g ∈ sg'.gw, g ∈ a.sg.gw) (hgr : sg'.grows = true → a.sg.grows = true)
    {Ar L0 cnt : BitVec 64} {M1 : Mem}
    (hbig : Ar.toNat + 120 * cnt.toNat ≤ heapEnd)
    (hdj : ∀ x : BitVec 64, Overlap Ar.toNat (120 * cnt.toNat) x →
      ¬ (L0.toNat ≤ x.toNat ∧ x.toNat < L0.toNat + 16 * cnt.toNat))
    {Lb Lfin : LocalsH → Prop} (k nw : Nat) (hk8 : k % 8 = 0) (hkn : k + 8 * nw ≤ 120)
    (P : ValueHOL 64 → Prop) (hP : ∀ v, shapeEqHOL (shapeOfHOLExact v) sh = true → P v)
    (hlenP : ∀ v, P v → (flattenHOL v).length = nw)
    (haddr : ∀ m, Lb m → ∃ I : BitVec 64, I.toNat < cnt.toNat ∧
      m.lookup (nm "a") = some (Wd (Ar + I * BitVec.ofNat 64 120)))
    (hLbs : ∀ (s st : State σ) (v : ValueHOL 64), Lb s.locals →
      Lb (setVarHOLFinite rn v { st with locals := s.locals }).locals)
    (hres : ∀ m0 m : LocalsH, Lb m0 → Lfin m → Lfin (m.resVarEq (rn, m0.lookup rn)))
    {rest : ProgHOL 64}
    (hrest : ∀ v, P v → HoareG σ guestCtx (DI a Ar (120 * cnt.toNat)
      (fun m => Lb m ∧ m.lookup rn = some v) (MR L0 (16 * cnt.toNat) M1)) rest
      (DQ a Ar (120 * cnt.toNat) Lfin (MR L0 (16 * cnt.toNat) M1))) :
    HoareG σ guestCtx (DI a Ar (120 * cnt.toNat) Lb (MR L0 (16 * cnt.toNat) M1))
      (.decCall rn sh f args (.seq (auSt k (lv rn)) rest))
      (DQ a Ar (120 * cnt.toNat) Lfin (MR L0 (16 * cnt.toNat) M1)) := by
  have hse := heapEnd_lt64
  refine hoareG_decCall_MR ha hf hps hlen hgw hgr
    (L' := fun v m => (Lb m ∧ m.lookup rn = some v) ∧ P v) (L2 := fun _ => Lfin) ?_ ?_
    (fun m0 m _ hl h => hres m0 m hl h)
  · intro s st v hL hsh
    exact ⟨⟨hLbs s st v hL, lk_set_self _ _ _⟩, hP v hsh⟩
  · intro v
    refine hoareG_seqDQ (E := MR L0 (16 * cnt.toNat) M1)
      (L := fun m => (Lb m ∧ m.lookup rn = some v) ∧ P v) ?_ ?_
    · unfold auSt
      refine hoareG_stDIN_MR ha (by omega) hdj ?_
      intro s hs ⟨⟨hL, hrv⟩, hPv⟩ w v' hw hv'
      obtain ⟨I, hI, haI⟩ := haddr _ hL
      rw [ev_au_addr haI] at hw; cases hw
      rw [ev_lv, hrv] at hv'; cases hv'
      have hl := hlenP v hPv
      exact ⟨15 * I.toNat + k / 8, by omega, au_off Ar I k hk8 (by omega)⟩
    · intro s hs hD hg
      exact hrest v hD.1.2 s hs (di_mono (fun m h => ⟨h.1.1, h.1.2⟩) (fun _ _ _ _ h => h) hD) hg

private theorem au_inc_MR {a : Act σ} (ha : ActOK a guestCtx) {L0 cnt Ar I : BitVec 64} {M1 : Mem}
    {L0p : LocalsH → Prop} (_hI : I.toNat < cnt.toNat)
    (hL0 : ∀ m, L0p m → LV ((nm "a", Wd (Ar + I * BitVec.ofNat 64 120)) :: auKvB L0 cnt Ar I) m) :
    HoareG σ guestCtx (DI a Ar (120 * cnt.toNat) L0p (MR L0 (16 * cnt.toNat) M1))
      (.assign .local (nm "i") (.op .add [lv (nm "i"), cw 1]))
      (DQ a Ar (120 * cnt.toNat) (LV (auKvB L0 cnt Ar (I + 1#64))) (MR L0 (16 * cnt.toNat) M1)) := by
  refine hoareG_assignDI ha.hH ?_
  intro s _ hL v hv
  have hl := hL0 _ hL
  have hi : s.locals.lookup (nm "i") = some (Wd I) := hl (nm "i", Wd I) (by simp [auKvB])
  rw [ev_add2 (ev_lw hi) (ev_cw _ 1)] at hv; cases hv
  intro q hq
  simp only [auKvB, List.mem_cons, List.not_mem_nil, or_false] at hq
  rcases hq with rfl | rfl | rfl
  · rw [lk_set_ne _ _ (show nm "i" ≠ nm "lst" by decide)]
    exact hl (nm "lst", .rStruct [Wd L0, Wd cnt]) (by simp [auKvB])
  · rw [lk_set_ne _ _ (show nm "i" ≠ nm "recs" by decide)]
    exact hl (nm "recs", Wd Ar) (by simp [auKvB])
  · exact lk_set_self _ _ _

private theorem au_loop_MR {a : Act σ} (ha : ActOK a guestCtx) (hcs : AuCS guestCtx a)
    {L0 cnt Ar I : BitVec 64} {M1 : Mem} (hI : I.toNat < cnt.toNat)
    (hbig : Ar.toNat + 120 * cnt.toNat ≤ heapEnd)
    (hdj : ∀ x : BitVec 64, Overlap Ar.toNat (120 * cnt.toNat) x →
      ¬ (L0.toNat ≤ x.toNat ∧ x.toNat < L0.toNat + 16 * cnt.toNat)) :
    HoareG σ guestCtx (DI a Ar (120 * cnt.toNat) (LV (auKvB L0 cnt Ar I)) (MR L0 (16 * cnt.toNat) M1))
      auLoop (DQ a Ar (120 * cnt.toNat) (LV (auKvB L0 cnt Ar (I + 1#64))) (MR L0 (16 * cnt.toNat) M1)) := by
  have hse := heapEnd_lt64
  let LA : LocalsH → Prop := LV ((nm "a", Wd (Ar + I * BitVec.ofNat 64 120)) :: auKvB L0 cnt Ar I)
  let LW : LocalsH → Prop := fun m => LA m ∧ ∃ y, m.lookup (nm "w") = some (Wd y)
  let LF : LocalsH → Prop := LV (auKvB L0 cnt Ar (I + 1#64))
  have haddrA : ∀ m, LA m → ∃ J : BitVec 64, J.toNat < cnt.toNat ∧
      m.lookup (nm "a") = some (Wd (Ar + J * BitVec.ofNat 64 120)) :=
    fun m hm => ⟨I, hI, hm (nm "a", Wd (Ar + I * BitVec.ofNat 64 120)) (by simp)⟩
  have hLA_set : ∀ {x : MlS}, AuN x → ∀ (s st : State σ) (v : ValueHOL 64), LA s.locals →
      LA (setVarHOLFinite x v { st with locals := s.locals }).locals :=
    fun hx s st v hL => lv_set (s := { st with locals := s.locals }) hL (kvA_ne hx L0 cnt Ar I) v
  have hLF_res : ∀ {x : MlS}, AuN3 x → ∀ (m0 m : LocalsH), LF m → LF (m.resVarEq (x, m0.lookup x)) :=
    fun hx m0 m hm => lv_res hm (kvB_ne hx L0 cnt Ar (I + 1#64)) _
  have hs5 : HoareG σ guestCtx (DI a Ar (120 * cnt.toNat) LA (MR L0 (16 * cnt.toNat) M1)) auS5
      (DQ a Ar (120 * cnt.toNat) LF (MR L0 (16 * cnt.toNat) M1)) := by
    unfold auS5
    refine au_stage_MR ha hcs.u256 (by simp [txfSig]) (by simp [txfSig, auU256]) (by simp [txfSig])
      (by simp [txfSig]) hbig hdj 88 4 (by norm_num) (by norm_num) (fun v => (flattenHOL v).length = 4)
      (fun v h => flat4 h) (fun _ h => h) haddrA (hLA_set (by simp only [AuN, AuN3]; decide))
      (fun m0 m _ hm => hLF_res (by simp only [AuN3]; decide) m0 m hm) ?_
    intro _ _; exact au_inc_MR ha hI (fun m h => h.1)
  have hs4 : HoareG σ guestCtx (DI a Ar (120 * cnt.toNat) LA (MR L0 (16 * cnt.toNat) M1)) auS4
      (DQ a Ar (120 * cnt.toNat) LF (MR L0 (16 * cnt.toNat) M1)) := by
    unfold auS4
    refine au_stage_MR ha hcs.u256 (by simp [txfSig]) (by simp [txfSig, auU256]) (by simp [txfSig])
      (by simp [txfSig]) hbig hdj 56 4 (by norm_num) (by norm_num) (fun v => (flattenHOL v).length = 4)
      (fun v h => flat4 h) (fun _ h => h) haddrA (hLA_set (by simp only [AuN, AuN3]; decide))
      (fun m0 m _ hm => hLF_res (by simp only [AuN3]; decide) m0 m hm) ?_
    intro _ _; exact hoareG_preL (fun m h => h.1) hs5
  have hstw : HoareG σ guestCtx (DI a Ar (120 * cnt.toNat) LW (MR L0 (16 * cnt.toNat) M1))
      (auSt 48 (lv (nm "w"))) (DQ a Ar (120 * cnt.toNat) LW (MR L0 (16 * cnt.toNat) M1)) := by
    unfold auSt
    refine hoareG_stDIN_MR ha (by omega) hdj ?_
    intro s _ ⟨hA, y, hy⟩ w v' hw hv'
    obtain ⟨J, hJ, haJ⟩ := haddrA _ hA
    rw [ev_au_addr haJ] at hw; cases hw
    rw [ev_lv, hy] at hv'; cases hv'
    exact ⟨15 * J.toNat + 48 / 8, by simp [Wd, flattenHOL]; omega, au_off Ar J 48 (by norm_num) (by omega)⟩
  have hs3 : HoareG σ guestCtx (DI a Ar (120 * cnt.toNat) LW (MR L0 (16 * cnt.toNat) M1)) auS3
      (DQ a Ar (120 * cnt.toNat) LF (MR L0 (16 * cnt.toNat) M1)) := by
    unfold auS3
    refine hoareG_seqDQ (L := LW) (E := MR L0 (16 * cnt.toNat) M1)
      (hoareG_callA_MR ha hcs.word (by simp [txwSig]) (by simp [txwSig]) (by simp [txwSig])
        (by simp [txwSig]) ?_) ?_
    · intro s v ⟨hA, y, hy⟩ hval
      obtain ⟨y', rfl⟩ := valid_wordL hy hval
      exact ⟨lv_set hA (kvA_ne (by simp only [AuN, AuN3]; decide) L0 cnt Ar I) _, y', lk_set_self _ _ _⟩
    · exact hoareG_seqDQ (L := LW) (E := MR L0 (16 * cnt.toNat) M1) hstw (hoareG_preL (fun m h => h.1) hs4)
  have hs2 : HoareG σ guestCtx (DI a Ar (120 * cnt.toNat) LA (MR L0 (16 * cnt.toNat) M1)) auS2
      (DQ a Ar (120 * cnt.toNat) LF (MR L0 (16 * cnt.toNat) M1)) := by
    unfold auS2
    refine au_stage_MR ha hcs.word (by simp [txwSig]) (by simp [txwSig]) (by simp [txwSig])
      (by simp [txwSig]) hbig hdj 40 1 (by norm_num) (by norm_num) (fun v => ∃ y, v = Wd y)
      (fun v h => by obtain ⟨y, rfl⟩ := val_of_shapeEq_one' h; exact ⟨y, rfl⟩)
      (fun v ⟨y, hy⟩ => by subst hy; simp [Wd, flattenHOL]) haddrA (hLA_set (by simp only [AuN, AuN3]; decide))
      (fun m0 m _ hm => hLF_res (by simp only [AuN3]; decide) m0 m hm) ?_
    rintro v ⟨y, rfl⟩; exact hoareG_preL (fun m h => ⟨h.1, y, h.2⟩) hs3
  have hs1 : HoareG σ guestCtx (DI a Ar (120 * cnt.toNat) LA (MR L0 (16 * cnt.toNat) M1)) auS1
      (DQ a Ar (120 * cnt.toNat) LF (MR L0 (16 * cnt.toNat) M1)) := by
    unfold auS1
    refine au_stage_MR ha hcs.fixed (by simp [txfSig]) (by simp [txfSig]) (by simp [txfSig])
      (by simp [txfSig]) hbig hdj 32 1 (by norm_num) (by norm_num) (fun v => ∃ y, v = Wd y)
      (fun v h => by obtain ⟨y, rfl⟩ := val_of_shapeEq_one' h; exact ⟨y, rfl⟩)
      (fun v ⟨y, hy⟩ => by subst hy; simp [Wd, flattenHOL]) haddrA (hLA_set (by simp only [AuN, AuN3]; decide))
      (fun m0 m _ hm => hLF_res (by simp only [AuN3]; decide) m0 m hm) ?_
    intro _ _; exact hoareG_preL (fun m h => h.1) hs2
  have hs0 : HoareG σ guestCtx (DI a Ar (120 * cnt.toNat) LA (MR L0 (16 * cnt.toNat) M1)) auS0
      (DQ a Ar (120 * cnt.toNat) LF (MR L0 (16 * cnt.toNat) M1)) := by
    unfold auS0
    refine au_stage_MR ha hcs.u256 (by simp [txfSig]) (by simp [txfSig, auU256]) (by simp [txfSig])
      (by simp [txfSig]) hbig hdj 0 4 (by norm_num) (by norm_num) (fun v => (flattenHOL v).length = 4)
      (fun v h => flat4 h) (fun _ h => h) haddrA (hLA_set (by simp only [AuN, AuN3]; decide))
      (fun m0 m _ hm => hLF_res (by simp only [AuN3]; decide) m0 m hm) ?_
    intro _ _; exact hoareG_preL (fun m h => h.1) hs1
  have hsa : HoareG σ guestCtx (DI a Ar (120 * cnt.toNat) (LV (auKvB L0 cnt Ar I)) (MR L0 (16 * cnt.toNat) M1))
      auSa (DQ a Ar (120 * cnt.toNat) LF (MR L0 (16 * cnt.toNat) M1)) := by
    unfold auSa
    refine hoareG_decDQ ha.hH (L' := LA) (L2 := LF) ?_ hs0
      (fun m0 m _ hm => hLF_res (by simp only [AuN3]; decide) m0 m hm)
    intro s _ hl v hv
    rw [ev_add2 (ev_lw (hl (nm "recs", Wd Ar) (by simp [auKvB])))
      (ev_mul2 (ev_lw (hl (nm "i", Wd I) (by simp [auKvB]))) (ev_cw _ 120))] at hv
    cases hv
    intro q hq
    rcases List.mem_cons.mp hq with rfl | hq
    · exact lk_set_self _ _ _
    · exact lv_set hl (kvB_ne_a L0 cnt Ar I) _ q hq
  have hent : HoareG σ guestCtx (DI a Ar (120 * cnt.toNat) (LV (auKvB L0 cnt Ar I)) (MR L0 (16 * cnt.toNat) M1))
      auEnt (DQ a Ar (120 * cnt.toNat) LF (MR L0 (16 * cnt.toNat) M1)) := by
    unfold auEnt
    refine hoareG_decCall_MR ha hcs.rls (by simp [rlsSig]) (by simp [rlsSig]) (by simp [rlsSig])
      (by simp [rlsSig]) (L' := fun _ => LV (auKvB L0 cnt Ar I)) (L2 := fun _ => LF) ?_ ?_
      (fun m0 m _ _ hm => hLF_res (by simp only [AuN3]; decide) m0 m hm)
    · intro s st v hL _
      exact lv_set (s := { st with locals := s.locals }) hL (kvB_ne (by simp only [AuN3]; decide) L0 cnt Ar I) v
    · intro _; exact hoareG_seqDQ (L := LV (auKvB L0 cnt Ar I)) (hoareG_guardDI ha.hH) hsa
  unfold auLoop
  refine hoareG_decCall_MR ha hcs.item (by simp [rlsSig]) (by simp [rlsSig]) (by simp [rlsSig])
    (by simp [rlsSig]) (L' := fun _ => LV (auKvB L0 cnt Ar I)) (L2 := fun _ => LF) ?_ ?_
    (fun m0 m _ _ hm => hLF_res (by simp only [AuN3]; decide) m0 m hm)
  · intro s st v hL _
    exact lv_set (s := { st with locals := s.locals }) hL (kvB_ne (by simp only [AuN3]; decide) L0 cnt Ar I) v
  · intro _; exact hoareG_seqDQ (L := LV (auKvB L0 cnt Ar I)) (hoareG_guardDI ha.hH) hent

def bAuSaCont : Nat :=
  1 + bTsuNorm + (0 + (1 + bTxfNorm + (0 + (1 + bTswNorm + (0 +
    ((1 + bTswNorm) + (0 + (1 + bTsuNorm + (0 + (1 + bTsuNorm + (0 + 0)))))))))))

def bAuSaExit : Nat :=
  max (1 + bTsuExit) (1 + bTsuNorm + max 0 (0 +
    max (1 + bTxfExit) (1 + bTxfNorm + max 0 (0 +
      max (1 + bTswExit) (1 + bTswNorm + max 0 (0 +
        max (1 + bTswExit) ((1 + bTswNorm) + max 0 (0 +
          max (1 + bTsuExit) (1 + bTsuNorm + max 0 (0 +
            max (1 + bTsuExit) (1 + bTsuNorm + max 0 (0 + 0))))))))))))

private theorem auSa_costR : CostR (fun _ : State σ => True) auSa bAuSaCont bAuSaExit := by
  have hst : ∀ k v, CostR (fun _ : State σ => True) (auSt k v) 0 0 :=
    fun k v => costR_of_cost (cost_store _ _)
  unfold auSa auS0 auS1 auS2 auS3 auS4 auS5 bAuSaCont bAuSaExit
  exact costR_dec (costR_decCallR tx_scalar_u256_costR (costR_seq (hst _ _)
    (costR_decCallR tx_fixed_bytes_costR (costR_seq (hst _ _)
      (costR_decCallR tx_scalar_word_costR (costR_seq (hst _ _)
        (costR_seq (costR_callLocalR tx_scalar_word_costR) (costR_seq (hst _ _)
          (costR_decCallR tx_scalar_u256_costR (costR_seq (hst _ _)
            (costR_decCallR tx_scalar_u256_costR (costR_seq (hst _ _)
              (costR_of_cost (cost_assign _ _ _))))))))))))))

def auPerByte : Nat := 380

def bAuLoopExitTight : Nat :=
  1 + riPriceLen Hspan + (1 + lsPriceLen Hspan + bAuSaExit)

def bAuthTight : Nat :=
  1 + lsPriceLen Hspan + (1 + 2 + (auPerByte * Hspan + bAuLoopExitTight + 1 + 0))

private def auPhi (M1 : Mem) (L0 C : BitVec 64) (s : State σ) : Nat :=
  match s.locals.lookup (nm "i") with
  | some (.val (.word I)) => auPerByte * (sumLen M1 L0 C.toNat - sumLen M1 L0 I.toNat)
  | _ => 0

private theorem auLoop_costR_len {a : Act σ} {P N L0 C Ar I : BitVec 64} {M1 : Mem}
    (hI : I.toNat < C.toNat) (hP : heapBase ≤ P.toNat) (hPN : P.toNat + N.toNat ≤ a.p0.hp)
    (hL0 : L0.toNat + 16 * C.toNat ≤ heapEnd)
    (hsin : SIn M1 L0 C.toNat P.toNat (P.toNat + N.toNat))
    (hsumN : sumLen M1 L0 C.toNat ≤ N.toNat)
    (hNspan : N.toNat ≤ Hspan)
    {s : State σ} (hD : DI a Ar (120 * C.toNat) (LV (auKvB L0 C Ar I)) (MR L0 (16 * C.toNat) M1) s) :
    let lI := (rd M1 (L0 + BitVec.ofNat 64 (16 * I.toNat + 8))).toNat
    CostR (fun t => t = s) auLoop (1 + riPriceLen lI + (1 + lsPriceLen lI + bAuSaCont)) bAuLoopExitTight := by
  intro lI
  have hse := heapEnd_lt64
  have hI64 : I.toNat < 2 ^ 64 := I.isLt
  have hlI_le_sum : lI ≤ sumLen M1 L0 C.toNat := by
    have h1 : sumLen M1 L0 (I.toNat + 1) ≤ sumLen M1 L0 C.toNat := sumLen_mono M1 L0 (by omega)
    simp only [sumLen] at h1; omega
  have hlI_le_span : lI ≤ Hspan := by omega
  obtain ⟨hL, Γ, q, he, hh, hB, hn, hMR⟩ := hD
  have hlst : s.locals.lookup (nm "lst") = some (.rStruct [Wd L0, Wd C]) :=
    hL (nm "lst", .rStruct [Wd L0, Wd C]) (by simp [auKvB])
  have hi : s.locals.lookup (nm "i") = some (Wd I) := hL (nm "i", Wd I) (by simp [auKvB])
  have hord := heap_ord hh
  have hqhp := hord.2.1
  have hmo0 : a.p0.hp ≤ q.hp := hh.2.2.1.1
  have eI16 : I * BitVec.ofNat 64 16 = BitVec.ofNat 64 (16 * I.toNat) := by
    rw [mulN _ _ (by norm_num)]
  have eAddrP : L0 + I * BitVec.ofNat 64 16 = L0 + BitVec.ofNat 64 (16 * I.toNat) := by rw [eI16]
  have eAddrL : L0 + (I * BitVec.ofNat 64 16 + BitVec.ofNat 64 8) = L0 + BitVec.ofNat 64 (16 * I.toNat + 8) := by
    rw [eI16, BitVec.ofNat_add_ofNat]
  have hP_toNat : (L0 + BitVec.ofNat 64 (16 * I.toNat)).toNat = L0.toNat + 16 * I.toNat :=
    tnl _ _ (by omega)
  have hL_toNat : (L0 + BitVec.ofNat 64 (16 * I.toNat + 8)).toNat = L0.toNat + (16 * I.toNat + 8) :=
    tnl _ _ (by omega)
  have hrdP : rd s.memory (L0 + I * BitVec.ofNat 64 16) = rd M1 (L0 + BitVec.ofNat 64 (16 * I.toNat)) := by
    rw [eAddrP]; exact mr_rd hMR (by omega) (by omega)
  have hrdL : rd s.memory (L0 + (I * BitVec.ofNat 64 16 + BitVec.ofNat 64 8)) =
      rd M1 (L0 + BitVec.ofNat 64 (16 * I.toNat + 8)) := by
    rw [eAddrL]; exact mr_rd hMR (by omega) (by omega)
  have hsinI := hsin I.toNat hI
  have hlc_le : lcPriceLen lI ≤ lcPriceLen Hspan := by
    unfold lcPriceLen
    have := Nat.mul_le_mul_left (Rlp.LcFast.rviW + 1 + 1) hlI_le_span
    omega
  have hri_le : riPriceLen lI ≤ riPriceLen Hspan := by unfold riPriceLen; omega
  have hls_le : lsPriceLen lI ≤ lsPriceLen Hspan := by
    unfold lsPriceLen
    have := Nat.mul_le_mul_right (FastRlpOrd.lsLBOrd + 1) (show lI + 1 ≤ Hspan + 1 by omega)
    omega
  refine costR_mono (Be := 1 + riPriceLen lI + (1 + lsPriceLen lI + bAuSaExit)) ?_ le_rfl (by unfold bAuLoopExitTight; omega)
  unfold auLoop auEnt auGuard
  refine costR_decCallP (ri_callee_len lI) ?_ (freshFoot_rlp_item' guestCtx_code) ?_
  · rintro _ _ rfl vs1 hvs1 _
    obtain ⟨va, vb, rfl, hva, hvb⟩ := evs_two_inv' hvs1
    rw [ev_accP hlst hi hva, ev_accL hlst hi hvb, hrdP, hrdL]
    exact ⟨_, _, rfl, le_rfl⟩
  · intro s_in vs1 cal1 v st1 _ hs_in hvs1 hR1 hsh1
    subst s_in
    obtain ⟨va, vb, rfl, hva, hvb⟩ := evs_two_inv' hvs1
    have hva' := ev_accP hlst hi hva
    have hvb' := ev_accL hlst hi hvb
    subst hva'; subst hvb'
    rw [hrdP, hrdL] at hR1
    obtain ⟨a0, b0, c0, d0, rfl⟩ := rstruct4_of_shape hsh1
    have hpe : ptrsOf (callEntryStateHOLFinite s cal1) = some q := hh.2.1
    obtain ⟨q1, hq1, hord1, hmo1, -, hQ1⟩ := hR1 _ rfl q hpe hord trivial
    obtain ⟨P', L', hvs', hRi⟩ := hQ1
    simp only [List.cons.injEq, Wd, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvs'
    obtain ⟨rfl, rfl⟩ := hvs'
    obtain ⟨hc_le, hbc_in⟩ := hRi a0 b0 c0 d0 rfl
    obtain ⟨hb_ge, hbc_le⟩ := hbc_in (by omega)
    refine costR_seq_guard ?_
    refine costR_decCallP (ls_callee_len lI hlI_le_span) ?_ (funSpec_true _) ?_
    · rintro _ _ ⟨rfl, _⟩ vs2 hvs2 cal2
      have hit := lk_set_self ({ st1 with locals := s.locals } : State σ) (nm "it")
        (.rStruct [Wd a0, Wd b0, Wd c0, Wd d0])
      obtain ⟨-, h1, h2⟩ := ev_it_field hit
      rw [evs_cons h1 (evs_cons h2 evs_nil)] at hvs2; cases hvs2
      have hq1_le : q.hp ≤ q1.hp := hmo1.1
      exact ⟨b0, c0, rfl, by omega, q1, hq1, hord1, by omega, hc_le⟩
    · intro _ _ _ _ _ _ _ _ _ _
      exact costR_seq_guard (costR_pre auSa_costR (fun _ _ _ => trivial))

theorem ri_lin (b : Nat) :
    riPriceLen (1 + b) ≤ riPriceLen 1 + (Rlp.LcFast.rviW + 1 + 1) * b := by
  unfold riPriceLen lcPriceLen
  rw [Nat.mul_add]; omega

theorem ls_lin (b : Nat) :
    lsPriceLen (1 + b) ≤ lsPriceLen 1 + (Rlp.LcFast.rviW + 1 + 1) * b +
      (PayloadDecoder.FastRlpOrd.lsLBOrd + 1) * b := by
  unfold lsPriceLen lcPriceLen
  have hm1 : (Rlp.LcFast.rviW + 1 + 1) * (1 + b) = (Rlp.LcFast.rviW + 1 + 1) * 1 + (Rlp.LcFast.rviW + 1 + 1) * b :=
    Nat.mul_add _ _ _
  have hm2 : (1 + b + 1) * (PayloadDecoder.FastRlpOrd.lsLBOrd + 1) =
      (1 + 1) * (PayloadDecoder.FastRlpOrd.lsLBOrd + 1) + (PayloadDecoder.FastRlpOrd.lsLBOrd + 1) * b := by
    rw [Nat.add_right_comm, Nat.add_mul, Nat.mul_comm b]
  rw [hm1, hm2]; omega

private theorem au_step_le (lI : Nat) (hl : 1 ≤ lI) :
    1 + riPriceLen lI + (1 + lsPriceLen lI + bAuSaCont) + 1 ≤ auPerByte * lI := by
  have hbase : 1 + riPriceLen 1 + (1 + lsPriceLen 1 + bAuSaCont) + 1 ≤ auPerByte * 1 := by decide
  have hslope : (Rlp.LcFast.rviW + 1 + 1) + (Rlp.LcFast.rviW + 1 + 1) +
      (PayloadDecoder.FastRlpOrd.lsLBOrd + 1) ≤ auPerByte := by decide
  have hri := ri_lin (lI - 1)
  have hls := ls_lin (lI - 1)
  rw [Nat.add_sub_of_le hl] at hri hls
  have h2 := Nat.mul_le_mul_right (lI - 1) hslope
  rw [Nat.add_mul, Nat.add_mul] at h2
  have h3 : auPerByte * 1 + auPerByte * (lI - 1) = auPerByte * lI := by
    rw [← Nat.mul_add, Nat.add_sub_of_le hl]
  omega

theorem cAlloc2 : CalleeCost σ guestCtx (nm "alloc") 2 :=
  CompactCostReplay.accepted (f := nm "alloc") (B := 2) (by decide_cbv)

theorem decode_authorizations_cost_tight :
    Inv.CalleeCostP σ guestCtx (nm "decode_authorizations") SlPreG bAuthTight := by
  have hF := foldOK_guestR (σ := σ)
  have hX := hF.hX
  have htab := tab26_guestR (σ := σ)
  have hrls : CSumm σ guestCtx Types.guestC Hooks.guestHooksR (nm "rlp_list_to_slices") rlsSig [] := ctab% htab
  have hitem : CSumm σ guestCtx Types.guestC Hooks.guestHooksR (nm "rlp_item") rlsSig [] := ctab% htab
  have hu256 : CSumm σ guestCtx Types.guestC Hooks.guestHooksR (nm "tx_scalar_u256") txfSig [] := ctab% htab
  have hfix : CSumm σ guestCtx Types.guestC Hooks.guestHooksR (nm "tx_fixed_bytes") txfSig [] := ctab% htab
  have hword : CSumm σ guestCtx Types.guestC Hooks.guestHooksR (nm "tx_scalar_word") txwSig [] := ctab% htab
  have halloc : CSumm σ guestCtx Types.guestC Hooks.guestHooksR (nm "alloc") allocSig [] :=
    csumm_of_summ (builtinTab_sound hX hF.hH hF.hAC _ _ (by simp [builtinTab]))
  have hAS : AllocSpec σ guestCtx (nm "alloc") .heap := allocSpec_alloc hX
  have hAllocCost : CalleeCost σ guestCtx (nm "alloc") 2 := cAlloc2
  have hse := heapEnd_lt64
  intro vs body callee rs hl s0 hs0 ⟨hloc, ⟨Γ0, hG0⟩, hSl⟩ hg0
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, Av, Bv, rfl, hsA, hsB, hlA, hlB⟩ := lookupCode_two code_decode_authorizations (by decide) hl
  obtain ⟨P, rfl⟩ := val_of_shapeEq_one hsA
  obtain ⟨N, rfl⟩ := val_of_shapeEq_one hsB
  obtain ⟨P', N', hvs, hP, p0, hp0, hPN⟩ := hSl
  simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvs
  obtain ⟨rfl, rfl⟩ := hvs
  have hArgs0 : ArgsOK Types.guestC Γ0 p0 auSig.params [Wd P, Wd N] :=
    argsOK_any (by simp [auSig]) rfl
  obtain ⟨ha, hh0⟩ := act_entry hF.hH hF.hC hF.hal hF.hAC hF.hNS (WaveHelpers.capsOK_nil Types.guestC auSig)
    hG0 hp0 hArgs0 (fun c hc => by cases hc)
  set a := actOf Types.guestC Hooks.guestHooksR auSig [] [Wd P, Wd N] s0 Γ0 p0 with hadef
  have hcs : AuCS guestCtx a := ⟨hrls, hitem, hu256, hfix, hword⟩
  have hord0 := heap_ord hh0
  have hNspan : N.toNat ≤ Hspan := by have := hord0.2.1; unfold Hspan; omega
  have hPs0 : s0.locals.lookup (nm "p") = some (Wd P) := by rw [hloc]; exact hlA
  have hNs0 : s0.locals.lookup (nm "len") = some (Wd N) := by rw [hloc]; exact hlB
  suffices H : Inv.CostP σ guestCtx (fun s => s = s0) auBody bAuthTight from H s0 hs0 rfl hg0
  unfold auBody bAuthTight
  -- Step 1: `lst = rlp_list_to_slices(p, len)`
  refine Band.costP_decCall (ls_callee_len Hspan le_rfl) ?_
    ((summ_funSpec hrls).and (freshFoot_rlp_list_to_slices_tile guestCtx_code)) ?_
  · intro s _ hs vs1 hvs1 _
    subst s
    rw [evs_cons (ev_lw hPs0) (evs_cons (ev_lw hNs0) evs_nil)] at hvs1; cases hvs1
    exact ⟨P, N, rfl, hP, p0, hp0, hord0, hPN, hNspan⟩
  · intro s _ hs vs1 hvs1 cal1 v1 st1 ⟨hR1, hFF1⟩ _ hsh1
    subst s
    rw [evs_cons (ev_lw hPs0) (evs_cons (ev_lw hNs0) evs_nil)] at hvs1; cases hvs1
    obtain ⟨L0, C, rfl⟩ := rstruct_of_shape hsh1
    obtain ⟨Γ1, q1, he1, hh1, hmo1, hnf1, hnfp1, hmod1, -⟩ := heap_callM ha hh0 hR1
      (by simp [Good]) (by simp [Abortive]) (argsOK_any (by simp [rlsSig]) rfl)
      (by simp [rlsSig]) (by simp [rlsSig]) (by simp [rlsSig])
    have hpe0 : ptrsOf (callEntryStateHOLFinite s0 cal1) = some p0 := hh0.2.1
    obtain ⟨p1, hp1, _, _, -, hQ1⟩ := hFF1 _ rfl p0 hpe0 hord0 ⟨P, N, rfl, hP, p0, hpe0, hPN⟩
    have hp1q1 : p1 = q1 := Option.some.inj (hp1.symm.trans hh1.2.1)
    subst p1
    obtain ⟨hL0_ge, hL0_hi, hrest1⟩ := hQ1 L0 C rfl
    obtain ⟨hsin1, hCN, hsumN, hge1⟩ := hrest1 P N rfl
    have hFz1 : FzB L0.toNat (16 * C.toNat) Γ1 q1 :=
      fzB_arr hh0 hh1 (hnfp1 rfl) (fun hn => hL0_ge (by omega)) hL0_hi
    have hL0_end : L0.toNat + 16 * C.toNat ≤ heapEnd := by have := (heap_ord hh1).2.1; omega
    have hC120 : (C * BitVec.ofNat 64 120).toNat = 120 * C.toNat := by
      rw [mulN _ _ (by norm_num), ofNat_toNat_lt _ (by unfold Hspan heapEnd heapBase at hNspan; omega)]
    -- Step 2: `recs = alloc(lst.1 * 120)`
    unfold auAlloc
    refine Band.costP_decCall (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True) hAllocCost)
      (fun _ _ _ _ _ _ => trivial) ((summ_funSpec halloc).and hAS) ?_
    intro s1 _ hs1 vs2 hvs2 cal2 v2 st2 ⟨hR2, hAS2⟩ _ hsh2
    subst hs1
    have hlst1 : (setVarHOLFinite (nm "lst") (.rStruct [Wd L0, Wd C]) { st1 with locals := s0.locals }).locals.lookup
        (nm "lst") = some (.rStruct [Wd L0, Wd C]) := lk_set_self _ _ _
    change evs (setVarHOLFinite (nm "lst") (.rStruct [Wd L0, Wd C]) { st1 with locals := s0.locals }) _ = some vs2 at hvs2
    rw [evs_cons (ev_mul2 (ev_bhCnt hlst1) (ev_cw _ 120)) evs_nil] at hvs2; cases hvs2
    set M1 := st1.memory
    obtain ⟨Ar, rfl⟩ := val_of_shapeEq_one' hsh2
    have hh1' : Heap a Γ1 q1 (setVarHOLFinite (nm "lst") (.rStruct [Wd L0, Wd C]) { st1 with locals := s0.locals }) :=
      heap_congr (s := st1) ha.hH rfl rfl rfl rfl hh1
    obtain ⟨Γ2, q2, he2, hh2, ho2⟩ := alloc_out ha hh1' hR2 hAS2
    have hBlk2 : BlkF Ar (120 * C.toNat) Γ2 q2 := by have := ho2.blk; rwa [hC120] at this
    have hFr0 : ∀ z : BitVec 64, Overlap Ar.toNat (120 * C.toNat) z → ¬ a.p0.Allocated z.toNat := by
      have := ho2.fresh0; simp only [hC120] at this; exact this
    have hAr_end : Ar.toNat + 120 * C.toNat ≤ heapEnd := by have := ho2.stat.2.1; rwa [hC120] at this
    have hdj : ∀ x : BitVec 64, Overlap Ar.toNat (120 * C.toNat) x →
        ¬ (L0.toNat ≤ x.toNat ∧ x.toNat < L0.toNat + 16 * C.toNat) :=
      fun x hx ⟨h1, h2⟩ => ho2.fresh x (by rw [hC120]; exact hx) (hFz1 x h1 h2).2
    have hMR2 : MR L0 (16 * C.toNat) M1 Γ2 q2 st2.memory st2.globals :=
      ⟨fzB_after (heap_ord hh1') (heap_ord hh2) ho2.co.mono ho2.co.nf hFz1,
        fun y _ _ => congrFun ho2.mem y⟩
    -- Step 3: `i = 0; while i <+ lst.1 { auLoop }; return <recs, lst.1>`
    unfold auRest
    refine Inv.costP_dec fun s2 _ hs2 vi hvi _ => ?_
    subst hs2; rw [ev_cw] at hvi; cases hvi
    refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
      (Inv.costP_of_cost (cost_return _))
    unfold auWhile
    let InvW : State σ → Prop := fun u =>
      ∃ I : BitVec 64, I.toNat ≤ C.toNat ∧
        DI a Ar (120 * C.toNat) (LV (auKvB L0 C Ar I)) (MR L0 (16 * C.toNat) M1) u
    refine (costP_while_weighted_split (I := InvW) (auPhi M1 L0 C) (auPerByte * Hspan) bAuLoopExitTight
      (noBrkB_sound auLoop (by decide)) ?_ ?_ ?_ ?_).pre ?_
    · intro u ⟨I, hIC, hL, Γ, q, he, hh, hB, hn, hMR⟩
      exact ⟨I, hIC, hL, Γ, q, he, heap_congr (s := u) ha.hH rfl rfl rfl rfl hh, hB, hn, hMR⟩
    · intro u; rfl
    · intro u ⟨I, hIC, hL, _⟩
      have hi := hL (nm "i", Wd I) (by simp [auKvB])
      simp only [auPhi, hi]
      exact Nat.mul_le_mul_left auPerByte (by omega)
    · intro u hu ⟨I, hIC, hD⟩ hc
      have hL := hD.1
      have hlt : I.toNat < C.toNat :=
        lower_true (cmp_true (ev_lw (hL (nm "i", Wd I) (by simp [auKvB])))
          (ev_bhCnt (hL (nm "lst", .rStruct [Wd L0, Wd C]) (by simp [auKvB]))) hc)
      let lI := (rd M1 (L0 + BitVec.ofNat 64 (16 * I.toNat + 8))).toNat
      refine ⟨1 + riPriceLen lI + (1 + lsPriceLen lI + bAuSaCont),
        auLoop_costR_len hlt hP hPN hL0_end hsin1 hsumN hNspan hD, ?_⟩
      intro t ht ht_eq hg_t hcont
      subst t
      have hq := au_loop_MR ha hcs hlt hAr_end hdj u hu hD (by rcases hcont with h | h <;> rw [h] <;> simp [Good])
      have hrn : (evaluateHOLFiniteState u auLoop).1 = none := by
        rcases hcont with h | h
        · exact h
        · exfalso
          have hab := (hq.2 .continue h).1
          rcases hab with ⟨_, _, heq⟩ | ⟨_, heq⟩ <;> cases heq
      have hD' := hq.1 hrn
      have hI1_toNat : (I + 1#64).toNat = I.toNat + 1 := by
        rw [BitVec.toNat_add, BitVec.toNat_ofNat]; have := C.isLt; omega
      refine ⟨⟨I + 1#64, by omega, hD'⟩, ?_⟩
      have hiu : u.locals.lookup (nm "i") = some (Wd I) := hL (nm "i", Wd I) (by simp [auKvB])
      have hit : (evaluateHOLFiniteState u auLoop).2.locals.lookup (nm "i") = some (Wd (I + 1#64)) :=
        hD'.1 (nm "i", Wd (I + 1#64)) (by simp [auKvB])
      simp only [auPhi, hiu, hit, Wd, hI1_toNat]
      have hsum_step : sumLen M1 L0 (I.toNat + 1) = sumLen M1 L0 I.toNat + lI := rfl
      have hsum_le : sumLen M1 L0 (I.toNat + 1) ≤ sumLen M1 L0 C.toNat := sumLen_mono M1 L0 (by omega)
      have hlI_pos : 1 ≤ lI := hge1 I.toNat hlt
      have hstep := au_step_le lI hlI_pos
      have hmul : auPerByte * (sumLen M1 L0 C.toNat - (sumLen M1 L0 I.toNat + lI)) + auPerByte * lI =
          auPerByte * (sumLen M1 L0 C.toNat - sumLen M1 L0 I.toNat) := by
        rw [← Nat.mul_add]; congr 1; omega
      rw [hsum_step] at hsum_le ⊢
      omega
    · rintro t _ rfl
      refine ⟨0#64, Nat.zero_le _, ?_, Γ2, q2, ext_trans he1 he2,
        heap_congr (s := st2) ha.hH rfl rfl rfl rfl hh2, hBlk2, hFr0, hMR2⟩
      intro q hq
      simp only [auKvB, List.mem_cons, List.not_mem_nil, or_false] at hq
      rcases hq with rfl | rfl | rfl
      · dsimp only; rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
      · dsimp only; rw [lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
      · exact lk_set_self _ _ _


end InitECandidate.Solver.Tight2
