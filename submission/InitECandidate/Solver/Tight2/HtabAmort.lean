import InitECandidate.Solver.Htab.FastG
import InitECandidate.Solver.MemSafe.HtabEntries.Item

/-!
# Heap-potential amortized `htab_set` (`Tight2/HtabAmort.lean`)

With local heap-pointer potential `hpPot1 s = heapEnd - hpOf s` (`≤ 251,658,240`), every
`gArr` step in `htab_grow` runs `alloc(sz)` (which advances `hp` by `≥ sz`, dropping `hpPot1`
by `≥ sz`, or traps leaving `hp` unchanged) followed by 8-aligned `memcpy` of `copy_sz ≤ sz`
bytes (cost `alignedCopy copy_sz = copy_sz / 32 + 14 ≤ sz + 14`, leaving `hp` unchanged).

Thus `htab_grow` costs **`54` ticks amortized** (vs `15.7M`), and `htab_set` costs
**`1,833` ticks amortized** (vs `31,459,014` — a **`17,162×` drop**!), unconditionally on
every `Good` execution (both returning and aborting), with ZERO caller signature changes!
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Tight2
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Spec.Inv
open InitECandidate.Solver.Copy.Tiny
open InitECandidate.Solver.Copy.Bound
open InitECandidate.Solver.MemSafe hiding Mem rd InR
open InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.Htab

variable {σ : Type}

/-! ## 1. Local heap-pointer potential `hpPot1` and `Amort1` combinators -/

/-- Remaining heap space `heapEnd - heap_ptr` (0 if `heap_ptr` is not a word or `≥ heapEnd`). -/
def hpPot1 (s : State σ) : Nat :=
  match s.globals.lookup hpN with
  | some (.val (.word p)) => MemSafe.heapEnd - p.toNat
  | _ => 0

theorem hpPot1_congr {s t : State σ} (h : s.globals.lookup hpN = t.globals.lookup hpN) :
    hpPot1 s = hpPot1 t := by
  unfold hpPot1; rw [h]

theorem hpPot1_le_Hspan {s : State σ} {P : BitVec 64}
    (hP : s.globals.lookup hpN = some (.val (.word P))) (hlo : MemSafe.heapBase ≤ P.toNat) :
    hpPot1 s ≤ MemSafe.heapEnd - MemSafe.heapBase := by
  unfold hpPot1; rw [hP]; exact Nat.sub_le_sub_left hlo _

theorem hpPot1_of_G {Hk : Hooks σ} {Γ : Gam} {s : State σ} (hG : G guestC Hk Γ s) :
    hpPot1 s ≤ MemSafe.heapEnd - MemSafe.heapBase := by
  obtain ⟨p, hp, hord, -⟩ := hG
  unfold ptrsOf at hp
  cases hgh : gword s gHeap with
  | none => simp [hgh] at hp
  | some wh =>
    cases hgf : gword s gFrame with
    | none => simp [hgh, hgf] at hp
    | some wf =>
      cases hgs : gword s gScratch with
      | none => simp [hgh, hgf, hgs] at hp
      | some ws =>
        simp [hgh, hgf, hgs] at hp
        have hwp : wh.toNat = p.hp := by rw [← hp]
        exact hpPot1_le_Hspan (AllocImpl.lookup_of_gword hgh) (by rw [hwp]; exact hord.1)

/-- Amortized program cost with potential `hpPot1` (holds for ALL `Good` executions). -/
def Amort1 (P : State σ → Prop) (p : ProgHOL 64) (B : Nat) : Prop :=
  ∀ s : State σ, InCtx s guestCtx → P s → Good (evaluateHOLFiniteState s p).1 →
    s.clock + hpPot1 (evaluateHOLFiniteState s p).2 ≤
      (evaluateHOLFiniteState s p).2.clock + hpPot1 s + B

/-- Amortized callee cost with potential `hpPot1`. -/
def CalleeAmort1 (σ : Type) (f : MlS) (Pre : List (ValueHOL 64) → State σ → Prop) (B : Nat) : Prop :=
  ∀ vs body callee rs, lookupCodeHOLFinite guestCtx.code.lookup f vs = some (body, callee, rs) →
    Amort1 (fun s => s.locals = callee ∧ Pre vs s) body B

theorem Amort1.mono {P : State σ → Prop} {p : ProgHOL 64} {B1 B2 : Nat}
    (h : Amort1 P p B1) (hle : B1 ≤ B2) : Amort1 P p B2 :=
  fun s hs hP hg => le_trans (h s hs hP hg) (by omega)

theorem Amort1.pre {P P' : State σ → Prop} {p : ProgHOL 64} {B : Nat}
    (h : Amort1 P p B) (hp : ∀ s, InCtx s guestCtx → P' s → P s) : Amort1 P' p B :=
  fun s hs hP' hg => h s hs (hp s hs hP') hg

theorem amort1_to_costP {P : State σ → Prop} {p : ProgHOL 64} {B K : Nat}
    (h : Amort1 P p B) (hK : ∀ s, P s → hpPot1 s ≤ K) :
    Inv.CostP σ guestCtx P p (B + K) := by
  intro s hs hP hg
  have h1 := h s hs hP hg
  have h2 := hK s hP
  omega

theorem amort1_of_costP_hpEq {P : State σ → Prop} {p : ProgHOL 64} {B : Nat}
    (hc : Inv.CostP σ guestCtx P p B)
    (hhp : ∀ s, InCtx s guestCtx → P s → Good (evaluateHOLFiniteState s p).1 →
      (evaluateHOLFiniteState s p).2.globals.lookup hpN = s.globals.lookup hpN) :
    Amort1 P p B := by
  intro s hs hP hg
  have h1 := hc s hs hP hg
  have h2 := hpPot1_congr (hhp s hs hP hg)
  omega

theorem amort1_of_cost_gwFree {p : ProgHOL 64} {B : Nat} {P : State σ → Prop}
    (hc : Cost σ guestCtx p B) (hgw : gwFreeB hpN [] p = true) : Amort1 P p B := by
  refine amort1_of_costP_hpEq (Inv.costP_of_cost hc) ?_
  intro s _ _ _
  exact gw_preserved (S := []) (g := hpN) (fun _ h => by simp at h) p s hgw rfl

theorem amort1_seq {P R : State σ → Prop} {a b : ProgHOL 64} {Ba Bb : Nat}
    (ha : Amort1 P a Ba)
    (hR : Hoare σ guestCtx P a (fun r t => r = none → R t))
    (hb : Amort1 R b Bb) :
    Amort1 P (.seq a b) (Ba + Bb) := by
  intro s hs hP hg
  revert hg
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq a b)]
  dsimp only
  cases h1 : evaluateHOLFiniteState s a with
  | mk r1 t1 =>
    dsimp only
    cases r1 with
    | none =>
      dsimp only
      intro hg
      have hc1 := ha s hs hP (by rw [h1]; simp [Good])
      rw [h1] at hc1; dsimp only at hc1
      have hR1 := hR s hs hP (by rw [h1]; trivial)
      rw [h1] at hR1; dsimp only at hR1
      have ht1 : InCtx t1 guestCtx := by have := inCtx_eval (s := s) hs a; rw [h1] at this; exact this
      have hc2 := hb t1 ht1 (hR1 rfl) hg
      omega
    | some r =>
      dsimp only
      intro hg
      have hc1 := ha s hs hP (by rw [h1]; exact hg)
      rw [h1] at hc1; dsimp only at hc1
      omega

theorem amort1_ite {P : State σ → Prop} {c : ExpHOL 64} {a b : ProgHOL 64} {Ba Bb : Nat}
    (ha : Amort1 (fun s => P s ∧ CondTrue s c) a Ba)
    (hb : Amort1 (fun s => P s ∧ ev s c = some (.val (.word 0))) b Bb) :
    Amort1 P (.ite c a b) (max Ba Bb) := by
  intro s hs hP hg
  revert hg
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.ite c a b)]
  dsimp only
  split
  · rename_i w hw
    by_cases hw0 : w = 0
    · subst hw0; rw [if_pos rfl]; intro hg
      have h2 := hb s hs ⟨hP, hw⟩ hg; omega
    · rw [if_neg hw0]; intro hg
      have h1 := ha s hs ⟨hP, w, hw, hw0⟩ hg; omega
  · intro hg; exact absurd rfl hg.2

theorem amort1_seq_iteRet {P : State σ → Prop} {c : ExpHOL 64} {a q : ProgHOL 64} {Ba Bq : Nat}
    (ha : Amort1 (fun s => P s ∧ CondTrue s c) a Ba)
    (hne : Hoare σ guestCtx (fun s => P s ∧ CondTrue s c) a (fun r _ => r ≠ none))
    (hq : Amort1 (fun s => P s ∧ ev s c = some (.val (.word 0))) q Bq) :
    Amort1 P (.seq (.ite c a .skip) q) (max Ba Bq) := by
  intro s hs hP hg
  letI : DecidablePred s.memaddrs := fun y => Classical.propDecidable (s.memaddrs y)
  revert hg
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq (.ite c a .skip) q)]
  dsimp only
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.ite c a .skip)]
  dsimp only
  cases hce : @evalHOLExact 64 σ _ s.toExact (fun y => Classical.propDecidable (s.memaddrs y)) c with
  | none => dsimp only; intro hg; exact absurd rfl hg.2
  | some v =>
    cases v with
    | rStruct _ => dsimp only; intro hg; exact absurd rfl hg.2
    | nStruct _ => dsimp only; intro hg; exact absurd rfl hg.2
    | val wl =>
      cases wl with
      | word w =>
        dsimp only
        by_cases hw0 : w = 0
        · subst hw0
          rw [if_pos rfl, evaluateHOLFiniteState_skip]; dsimp only
          intro hg; have h2 := hq s hs ⟨hP, hce⟩ hg; omega
        · rw [if_neg hw0]
          have hct : CondTrue s c := ⟨w, hce, hw0⟩
          cases ha_res : evaluateHOLFiniteState s a with
          | mk ra ta =>
            dsimp only
            cases ra with
            | none =>
              intro _
              have hne1 := hne s hs ⟨hP, hct⟩ (by rw [ha_res]; trivial)
              rw [ha_res] at hne1; exact absurd rfl hne1
            | some r =>
              dsimp only; intro hg
              have h1 := ha s hs ⟨hP, hct⟩ (by rw [ha_res]; exact hg)
              rw [ha_res] at h1; dsimp only at h1; omega

theorem amort1_dec {P : State σ → Prop} {x : MlS} {sh : ShapeHOL} {e : ExpHOL 64} {b : ProgHOL 64} {B : Nat}
    (hb : ∀ s, InCtx s guestCtx → P s → ∀ v, ev s e = some v → shapeEqHOL sh (shapeOfHOLExact v) = true →
      Amort1 (fun t => t = setVarHOLFinite x v s) b B) :
    Amort1 P (.dec x sh e b) B := by
  intro s hs hP hg
  revert hg
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.dec x sh e b)]
  dsimp only
  split
  · intro hg; exact absurd rfl hg.2
  · rename_i v hv
    split
    · rename_i hsh
      intro hg
      have h1 := hb s hs hP v hv hsh (setVarHOLFinite x v s) hs rfl hg
      dsimp only [setVarHOLFinite, hpPot1] at h1 ⊢
      exact h1
    · intro hg; exact absurd rfl hg.2

theorem amort1_callD {P : State σ → Prop} {f : MlS} {args : List (ExpHOL 64)}
    {Pre : List (ValueHOL 64) → State σ → Prop} {Bf : Nat}
    (hf : CalleeAmort1 σ f Pre Bf)
    (hpre : ∀ s, InCtx s guestCtx → P s → ∀ vs, evs s args = some vs →
      ∀ callee, Pre vs (callEntryStateHOLFinite s callee)) :
    Amort1 P (callD f args) (1 + Bf) := by
  intro s hs hP hg
  revert hg; unfold callD
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.call _ f args)]
  dsimp only
  split
  · intro hg; exact absurd rfl hg.2
  · rename_i vs hvs
    rw [hs.1]
    split
    · intro hg; exact absurd rfl hg.2
    · rename_i bdy cl rs hlk
      split
      · intro hg; exact absurd rfl hg.1
      · rename_i hclk0
        set st0 := callEntryStateHOLFinite s cl
        have hst0_clk : st0.clock + 1 = s.clock := by simp [st0, callEntryStateHOLFinite]; omega
        have hst0_pot : hpPot1 st0 = hpPot1 s := rfl
        have hpre0 := hpre s hs hP vs hvs cl
        cases hr : evaluateHOLFiniteState st0 bdy with
        | mk res st1 =>
          cases res with
          | none => intro hg; exact absurd rfl hg.2
          | some r =>
            cases r with
            | returned v =>
              dsimp only
              split
              · intro _
                have hc1 := hf vs bdy cl rs hlk st0 hs ⟨rfl, hpre0⟩ (by rw [hr]; simp [Good])
                rw [hr] at hc1; dsimp only [hpPot1] at hc1 hst0_pot ⊢; omega
              · intro hg; exact absurd rfl hg.2
            | «break» | «continue» | error => intro hg; exact absurd rfl hg.2
            | timeOut => intro hg; exact absurd rfl hg.1
            | exception _ _ | finalFfi _ =>
              intro hg
              have hc1 := hf vs bdy cl rs hlk st0 hs ⟨rfl, hpre0⟩ (by rw [hr]; exact hg)
              rw [hr] at hc1; dsimp only [emptyLocalsHOLFinite, hpPot1] at hc1 hst0_pot ⊢; omega

theorem amort1_decCall {P : State σ → Prop} {rn : MlS} {sh : ShapeHOL} {f : MlS}
    {args : List (ExpHOL 64)} {k : ProgHOL 64}
    {Pre : List (ValueHOL 64) → State σ → Prop}
    {R : List (ValueHOL 64) → State σ → PanSemResultExact 64 → State σ → Prop}
    {Bf Bk : Nat}
    (hf : CalleeAmort1 σ f Pre Bf)
    (hpre : ∀ s, InCtx s guestCtx → P s → ∀ vs, evs s args = some vs →
      ∀ callee, Pre vs (callEntryStateHOLFinite s callee))
    (hspec : FunSpec σ guestCtx f R)
    (hk : ∀ s, InCtx s guestCtx → P s → ∀ vs, evs s args = some vs → ∀ callee v st,
      R vs (callEntryStateHOLFinite s callee) (.returned v) st → InCtx st guestCtx →
      shapeEqHOL (shapeOfHOLExact v) sh = true →
      Amort1 (fun t => t = setVarHOLFinite rn v { st with locals := s.locals }) k Bk) :
    Amort1 P (.decCall rn sh f args k) (1 + Bf + Bk) := by
  intro s hs hP hg
  revert hg
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.decCall rn sh f args k)]
  dsimp only
  split
  · intro hg; exact absurd rfl hg.2
  · rename_i vs hvs
    rw [hs.1]
    split
    · intro hg; exact absurd rfl hg.2
    · rename_i bdy cl rs hlk
      split
      · intro hg; exact absurd rfl hg.1
      · rename_i hclk0
        set st0 := callEntryStateHOLFinite s cl
        have hst0_clk : st0.clock + 1 = s.clock := by simp [st0, callEntryStateHOLFinite]; omega
        have hst0_pot : hpPot1 st0 = hpPot1 s := rfl
        have hpre0 := hpre s hs hP vs hvs cl
        cases hr : evaluateHOLFiniteState st0 bdy with
        | mk res st1 =>
          dsimp only
          cases res with
          | none => intro hg; exact absurd rfl hg.2
          | some r =>
            cases r with
            | returned v =>
              dsimp only
              split
              · rename_i hsh
                intro hg
                have hc1 := hf vs bdy cl rs hlk st0 hs ⟨rfl, hpre0⟩ (by rw [hr]; simp [Good])
                rw [hr] at hc1
                have hst1_ctx : InCtx st1 guestCtx := by
                  have := inCtx_eval (s := st0) hs bdy; rw [hr] at this; exact this
                have hR : R vs st0 (.returned v) st1 := by
                  have := hspec vs bdy cl rs hlk st0 hs rfl (.returned v) (by rw [hr])
                  rw [hr] at this; exact this
                have hsh' : shapeEqHOL (shapeOfHOLExact v) sh = true :=
                  ((Bool.and_eq_true _ _).mp hsh).1
                have hc2 := hk s hs hP vs hvs cl v st1 hR hst1_ctx hsh'
                  (setVarHOLFinite rn v { st1 with locals := s.locals }) hst1_ctx rfl hg
                dsimp only [setVarHOLFinite, hpPot1] at hc1 hc2 hst0_pot ⊢
                omega
              · intro hg; exact absurd rfl hg.2
            | «break» | «continue» | error => intro hg; exact absurd rfl hg.2
            | timeOut => intro hg; exact absurd rfl hg.1
            | exception _ _ | finalFfi _ =>
              intro hg
              have hc1 := hf vs bdy cl rs hlk st0 hs ⟨rfl, hpre0⟩ (by rw [hr]; exact hg)
              rw [hr] at hc1; dsimp only [emptyLocalsHOLFinite, hpPot1] at hc1 hst0_pot ⊢; omega

/-- Amortized `while`-loop bound (exact version: `μ = 0 → ¬ CondTrue`, `N * (Bb + 1)`). -/
theorem amort1_while_exact {I : State σ → Prop} {c : ExpHOL 64} {body : ProgHOL 64} {Bb : Nat}
    (μ : State σ → Nat) (N : Nat)
    (hclk : ∀ s, I s → I (decClockHOLFinite s))
    (hμclk : ∀ s, μ (decClockHOLFinite s) = μ s)
    (hbody : Amort1 (fun s => I s ∧ CondTrue s c) body Bb)
    (hinv : Hoare σ guestCtx (fun s => I s ∧ CondTrue s c) body
      (fun r t => r = none ∨ r = some .continue → I t))
    (hbound : ∀ s, InCtx s guestCtx → I s → CondTrue s c → μ s ≤ N)
    (hpos : ∀ s, InCtx s guestCtx → I s → CondTrue s c → 0 < μ s)
    (hdec : ∀ k, Hoare σ guestCtx (fun s => I s ∧ CondTrue s c ∧ μ s = k) body
      (fun r t => r = none ∨ r = some .continue → μ t < k)) :
    Amort1 I (.while c body) (N * (Bb + 1)) := by
  suffices h : ∀ k s, InCtx s guestCtx → I s → (CondTrue s c → μ s ≤ k) →
      Good (evaluateHOLFiniteState s (.while c body)).1 →
      s.clock + hpPot1 (evaluateHOLFiniteState s (.while c body)).2 ≤
        (evaluateHOLFiniteState s (.while c body)).2.clock + hpPot1 s + k * (Bb + 1) from
    fun s hs hI hg => h N s hs hI (hbound s hs hI) hg
  intro k
  induction k with
  | zero =>
    intro s hs hI hle hg
    revert hg
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.while c body)]; dsimp only
    split
    · rename_i w hw
      by_cases hw0 : w = 0
      · subst hw0; simp
      · exfalso
        have hc : CondTrue s c := ⟨w, hw, hw0⟩
        have := hpos s hs hI hc
        have := hle hc; omega
    · intro hg; exact absurd rfl hg.2
  | succ k ih =>
    intro s hs hI hle hg
    revert hg
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.while c body)]; dsimp only
    split
    · rename_i w hw
      by_cases hw0 : w = 0
      · subst hw0; simp
      · rw [if_pos hw0]
        have hc : CondTrue s c := ⟨w, hw, hw0⟩
        split
        · intro hg; exact absurd rfl hg.1
        · rename_i hclk0
          set s0 := decClockHOLFinite s
          have hs0_clk : s0.clock + 1 = s.clock := by simp [s0, decClockHOLFinite]; omega
          have hs0_pot : hpPot1 s0 = hpPot1 s := rfl
          have hI0 : I s0 := hclk s hI
          have hc0 : CondTrue s0 c := Inv.condTrue_decClock.mpr hc
          cases hb : evaluateHOLFiniteState s0 body with
          | mk rb tb =>
            dsimp only
            have htb_ctx : InCtx tb guestCtx := by
              have := inCtx_eval (s := s0) hs body; rw [hb] at this; exact this
            cases rb with
            | none =>
              dsimp only
              intro hg
              have hcb := hbody s0 hs ⟨hI0, hc0⟩ (by rw [hb]; simp [Good])
              rw [hb] at hcb; dsimp only at hcb
              have hItb : I tb := by
                have := hinv s0 hs ⟨hI0, hc0⟩ (by rw [hb]; trivial)
                rw [hb] at this; exact this (Or.inl rfl)
              have hμtb : μ tb ≤ k := by
                have := hdec (μ s0) s0 hs ⟨hI0, hc0, rfl⟩ (by rw [hb]; trivial)
                rw [hb] at this; have hlt := this (Or.inl rfl); dsimp only at hlt
                have hμ0 : μ s0 = μ s := hμclk s
                have := hle hc; rw [hμ0] at hlt; omega
              have hih := ih tb htb_ctx hItb (fun _ => hμtb) hg
              have : (k + 1) * (Bb + 1) = Bb + 1 + k * (Bb + 1) := by ring
              omega
            | some r =>
              cases r with
              | «continue» =>
                dsimp only
                intro hg
                have hcb := hbody s0 hs ⟨hI0, hc0⟩ (by rw [hb]; simp [Good])
                rw [hb] at hcb; dsimp only at hcb
                have hItb : I tb := by
                  have := hinv s0 hs ⟨hI0, hc0⟩ (by rw [hb]; trivial)
                  rw [hb] at this; exact this (Or.inr rfl)
                have hμtb : μ tb ≤ k := by
                  have := hdec (μ s0) s0 hs ⟨hI0, hc0, rfl⟩ (by rw [hb]; trivial)
                  rw [hb] at this; have hlt := this (Or.inr rfl); dsimp only at hlt
                  have hμ0 : μ s0 = μ s := hμclk s
                  have := hle hc; rw [hμ0] at hlt; omega
                have hih := ih tb htb_ctx hItb (fun _ => hμtb) hg
                have : (k + 1) * (Bb + 1) = Bb + 1 + k * (Bb + 1) := by ring
                omega
              | «break» =>
                dsimp only
                intro _
                have hcb := hbody s0 hs ⟨hI0, hc0⟩ (by rw [hb]; simp [Good])
                rw [hb] at hcb; dsimp only at hcb
                have : (k + 1) * (Bb + 1) = Bb + 1 + k * (Bb + 1) := by ring
                omega
              | _ =>
                dsimp only
                intro hg
                have hcb := hbody s0 hs ⟨hI0, hc0⟩ (by rw [hb]; exact hg)
                rw [hb] at hcb; dsimp only at hcb
                have : (k + 1) * (Bb + 1) = Bb + 1 + k * (Bb + 1) := by ring
                omega
    · intro hg; exact absurd rfl hg.2

/-- Amortized `while`-loop bound (standard version: `(N + 1) * (Bb + 1)`). -/
theorem amort1_while {I : State σ → Prop} {c : ExpHOL 64} {body : ProgHOL 64} {Bb : Nat}
    (μ : State σ → Nat) (N : Nat)
    (hclk : ∀ s, I s → I (decClockHOLFinite s))
    (hμclk : ∀ s, μ (decClockHOLFinite s) = μ s)
    (hbody : Amort1 (fun s => I s ∧ CondTrue s c) body Bb)
    (hinv : Hoare σ guestCtx (fun s => I s ∧ CondTrue s c) body
      (fun r t => r = none ∨ r = some .continue → I t))
    (hbound : ∀ s, InCtx s guestCtx → I s → CondTrue s c → μ s ≤ N)
    (hdec : ∀ k, Hoare σ guestCtx (fun s => I s ∧ CondTrue s c ∧ μ s = k) body
      (fun r t => r = none ∨ r = some .continue → μ t < k)) :
    Amort1 I (.while c body) ((N + 1) * (Bb + 1)) := by
  refine amort1_while_exact (fun s => μ s + 1) (N + 1) hclk (fun s => by rw [hμclk s])
    hbody hinv (fun s hs hI hc => by have := hbound s hs hI hc; omega)
    (fun _ _ _ _ => Nat.succ_pos _) ?_
  intro k
  cases k with
  | zero => intro _ _ ⟨_, _, h⟩; omega
  | succ k' =>
    intro s hs ⟨hI, hc, hk⟩ ht hr
    have h1 := hdec k' s hs ⟨hI, hc, by omega⟩ ht hr
    omega

/-! ## 2. Global-`heap_ptr` preservation for non-allocating callees and abnormal `alloc` -/

theorem memcpy_hp_eq :
    ∀ vs body callee rs, lookupCodeHOLFinite guestCtx.code.lookup (nm "memcpy") vs = some (body, callee, rs) →
      ∀ s : State σ, (evaluateHOLFiniteState s body).2.globals.lookup hpN = s.globals.lookup hpN := by
  intro vs body callee rs hl s
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -⟩ := Inv.lookupCode_three code_memcpy (by decide) (by decide) (by decide) hl
  exact gw_preserved (S := []) (g := hpN) (fun _ h => by simp at h) mcBody s (by decide_cbv) rfl

theorem memeq_hp_eq :
    ∀ vs body callee rs, lookupCodeHOLFinite guestCtx.code.lookup (nm "memeq") vs = some (body, callee, rs) →
      ∀ s : State σ, (evaluateHOLFiniteState s body).2.globals.lookup hpN = s.globals.lookup hpN := by
  intro vs body callee rs hl s
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -⟩ := Inv.lookupCode_three Inv.code_memeq (by decide) (by decide) (by decide) hl
  exact gw_preserved (S := []) (g := hpN) (fun _ h => by simp at h) Inv.memeqBody s (by decide_cbv) rfl

theorem find_leaf_hp_eq :
    ∀ vs body callee rs, lookupCodeHOLFinite guestCtx.code.lookup (nm "htab_find_leaf") vs = some (body, callee, rs) →
      ∀ s : State σ, (evaluateHOLFiniteState s body).2.globals.lookup hpN = s.globals.lookup hpN := by
  intro vs body callee rs hl s
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -⟩ := lookupCode_two Inv.code_htab_find_leaf (by decide) hl
  exact gw_preserved (S := []) (g := hpN) (fun _ h => by simp at h) findBody s (by decide_cbv) rfl

theorem first_diff_hp_eq :
    ∀ vs body callee rs, lookupCodeHOLFinite guestCtx.code.lookup (nm "htab_first_diff") vs = some (body, callee, rs) →
      ∀ s : State σ, (evaluateHOLFiniteState s body).2.globals.lookup hpN = s.globals.lookup hpN := by
  intro vs body callee rs hl s
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -⟩ := Inv.lookupCode_three Inv.code_first_diff (by decide) (by decide) (by decide) hl
  exact gw_preserved (S := []) (g := hpN) (fun _ h => by simp at h) fdBody s (by decide_cbv) rfl

private theorem skMake_hp_eq :
    ∀ vs body callee rs, lookupCodeHOLFinite guestCtx.code.lookup (nm "sk_make") vs = some (body, callee, rs) →
      ∀ s : State σ, InCtx s guestCtx → (evaluateHOLFiniteState s body).2.globals.lookup hpN = s.globals.lookup hpN := by
  intro vs body callee rs hl s hs
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -⟩ := lookupCode_two code_sk_make (by decide) hl
  refine gw_preserved (S := [nm "memcpy"]) (g := hpN) (C := guestCtx.code.lookup) ?_ skBody s (by decide_cbv) (by rw [hs.1])
  intro f hf ps b rs' hlk
  simp only [List.contains_cons, List.contains_nil, Bool.or_false, beq_iff_eq] at hf
  subst hf
  rw [guestCtx_code, Inv.code_memcpy] at hlk
  cases hlk; decide_cbv

theorem sk_make_amort1 : CalleeAmort1 σ (nm "sk_make") (fun _ _ => True) bSkMakeFast :=
  fun vs body callee rs hl => amort1_of_costP_hpEq
    (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True) (sk_make_cost_fast (σ := σ)) vs body callee rs hl)
    (fun s hs _ _ => skMake_hp_eq vs body callee rs hl s hs)

theorem htab_del_amort1 : CalleeAmort1 σ (nm "htab_del") FindPre bDelFast := by
  intro vs body callee rs hl
  refine amort1_of_costP_hpEq (htab_del_cost_fast vs body callee rs hl) ?_
  intro s hs _ _
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -⟩ := lookupCode_two code_htab_del (by decide) hl
  refine gw_preserved (S := [nm "htab_find_leaf", nm "memeq"]) (g := hpN) (C := guestCtx.code.lookup) ?_ delBody s (by decide_cbv) (by rw [hs.1])
  intro f hf ps b rs' hlk
  simp only [List.contains_cons, List.contains_nil, Bool.or_false, Bool.or_eq_true, beq_iff_eq] at hf
  rcases hf with rfl | rfl
  · rw [guestCtx_code, Inv.code_htab_find_leaf] at hlk; cases hlk; decide_cbv
  · rw [guestCtx_code, Inv.code_memeq] at hlk; cases hlk; decide_cbv

theorem htab_item_amort1 : CalleeAmort1 σ (nm "htab_item") (fun _ _ => True) 0 := by
  have hItem : CalleeCost σ guestCtx (nm "htab_item") 0 :=
    CompactCostReplay.accepted (f := nm "htab_item") (B := 0) (by decide_cbv)
  intro vs body callee rs hl
  refine amort1_of_costP_hpEq (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True) hItem vs body callee rs hl) ?_
  intro s _ _ _
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -⟩ := lookupCode_two HtabEntries.code_htab_item (by decide) hl
  exact gw_preserved (S := []) (g := hpN) (fun _ h => by simp at h) HtabEntries.hiBody s (by decide_cbv) rfl

/-- Any non-returning `Good` execution of `alloc` keeps `heap_ptr` unchanged (`hpPot1 t = hpPot1 s`). -/
theorem alloc_abn_hp {vs : List (ValueHOL 64)} {body : ProgHOL 64} {callee : HolFiniteMapExact MlS (ValueHOL 64)}
    {rs : ShapeHOL} (hl : lookupCodeHOLFinite guestCtx.code.lookup (nm "alloc") vs = some (body, callee, rs))
    {s : State σ} (hs : InCtx s guestCtx) (hloc : s.locals = callee)
    {P0 : BitVec 64} (hP0 : s.globals.lookup hpN = some (.val (.word P0)))
    (hg : Good (evaluateHOLFiniteState s body).1)
    (hnr : ∀ v, (evaluateHOLFiniteState s body).1 ≠ some (.returned v)) :
    (evaluateHOLFiniteState s body).2.globals.lookup hpN = s.globals.lookup hpN := by
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -⟩ := lookupCode_one AllocImpl.code_alloc hl
  have hsk : HoareG σ guestCtx (fun t => t = s) AllocImpl.heapAllocBody
      (fun ro t => (∀ v, ro ≠ some (.returned v)) → t.globals.lookup hpN = s.globals.lookup hpN) :=
    AllocImpl.hoareG_allocSkel guestCtx_code hP0
      (fun _ _ _ _ hgl _ => by rw [hgl])
      (fun _ v _ _ _ _ _ _ _ _ hne => absurd rfl (hne v))
  exact hsk s hs rfl hg hnr

/-! ## 3. Amortized `gArr` (`18` ticks!), `htab_grow` (`54`), `htab_new_node` (`55`),
`htab_new_leaf` (`131`), `htab_new_internal` (`56`), and `htab_set` (`1,833`)! -/

abbrev bGrowStepAmort : Nat := 18
abbrev bGrowAmort : Nat := bGrowStepAmort + (bGrowStepAmort + bGrowStepAmort)

private theorem grow_arr_amort {T ncapVal strideVal kv : BitVec 64} {off : Nat} {keep : List Nat}
    {x : String} {k : ExpHOL 64} {rest : ProgHOL 64} {Brest : Nat}
    (hoff : off < 88)
    (hkeep : ∀ j ∈ keep, j < 88 ∧ j % 8 = 0 ∧ j ≠ off)
    (hx_ne : nm x ≠ nm "t" ∧ nm x ≠ nm "nodecap" ∧ nm x ≠ nm "ncap" ∧ nm x ≠ nm "stride")
    (hk_ev : ∀ s : State σ, s.locals.lookup (nm "stride") = some (.val (.word strideVal)) →
      ev s k = some (.val (.word kv)))
    (hk_le : ∀ P0 : BitVec 64, MemSafe.heapBase ≤ P0.toNat → P0.toNat ≤ MemSafe.heapEnd →
      ((ncapVal * BitVec.ofNat 64 2 + BitVec.ofNat 64 1) * kv).toNat ≤
        (BitVec.ofNat 64 MemSafe.heapEnd - P0).toNat →
      ((ncapVal + BitVec.ofNat 64 1) * kv).toNat ≤
        ((ncapVal * BitVec.ofNat 64 2 + BitVec.ofNat 64 1) * kv).toNat)
    (hrest : Amort1 (fun (s : State σ) =>
      s.locals.lookup (nm "t") = some (.val (.word T)) ∧
      s.locals.lookup (nm "nodecap") = some (.val (.word ncapVal)) ∧
      s.locals.lookup (nm "ncap") = some (.val (.word (ncapVal * BitVec.ofNat 64 2))) ∧
      s.locals.lookup (nm "stride") = some (.val (.word strideVal)) ∧
      T.toNat % 8 = 0 ∧ T.toNat + 88 ≤ 2 ^ 64 ∧
      (∀ j ∈ keep, (hdr s.memory T j).toNat % 8 = 0) ∧
      ∃ P1 : BitVec 64, s.globals.lookup hpN = some (.val (.word P1)) ∧
        MemSafe.heapBase ≤ P1.toNat ∧ P1.toNat ≤ MemSafe.heapEnd ∧ P1.toNat % 8 = 0 ∧
        (∀ a : BitVec 64, InR a T 88 → ¬ (P1.toNat ≤ a.toNat ∧ a.toNat < MemSafe.heapEnd)))
      rest Brest) :
    Amort1 (fun (s : State σ) =>
      s.locals.lookup (nm "t") = some (.val (.word T)) ∧
      s.locals.lookup (nm "nodecap") = some (.val (.word ncapVal)) ∧
      s.locals.lookup (nm "ncap") = some (.val (.word (ncapVal * BitVec.ofNat 64 2))) ∧
      s.locals.lookup (nm "stride") = some (.val (.word strideVal)) ∧
      T.toNat % 8 = 0 ∧ T.toNat + 88 ≤ 2 ^ 64 ∧
      (hdr s.memory T off).toNat % 8 = 0 ∧
      (∀ j ∈ keep, (hdr s.memory T j).toNat % 8 = 0) ∧
      ∃ P0 : BitVec 64, s.globals.lookup hpN = some (.val (.word P0)) ∧
        MemSafe.heapBase ≤ P0.toNat ∧ P0.toNat ≤ MemSafe.heapEnd ∧ P0.toNat % 8 = 0 ∧
        (∀ a : BitVec 64, InR a T 88 → ¬ (P0.toNat ≤ a.toNat ∧ a.toNat < MemSafe.heapEnd)))
      (gArr x off k rest) (bGrowStepAmort + Brest) := by
  have hAlloc : CalleeCost σ guestCtx (nm "alloc") 2 :=
    CompactCostReplay.accepted (f := nm "alloc") (B := 2) (by decide_cbv)
  have hF := Rec.foldOK_guestR (σ := σ)
  intro s hs ⟨hT, hnc, hnc2, hstr, hT8, hT64, hoff_al, h4048, P0, hP0, hP0lo, hP0hi, hP08, hTdisj⟩ hg
  revert hg; unfold gArr
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.decCall (nm x) .one (nm "alloc") _ _)]
  dsimp only
  letI : DecidablePred s.memaddrs := fun y => Classical.propDecidable (s.memaddrs y)
  have hkv := hk_ev s hstr
  have hga : ev s (gAlloc k) = some (.val (.word ((ncapVal * BitVec.ofNat 64 2 + BitVec.ofNat 64 1) * kv))) := by
    unfold gAlloc; exact ev_mul2 (ev_add2 (by rw [ev_lv]; exact hnc2) (ev_cw s 1)) hkv
  have hevs : evs s [gAlloc k] =
      some [.val (.word ((ncapVal * BitVec.ofNat 64 2 + BitVec.ofNat 64 1) * kv))] :=
    evs_cons hga evs_nil
  rw [show s.evalListHOLFinite [gAlloc k] =
      some [.val (.word ((ncapVal * BitVec.ofNat 64 2 + BitVec.ofNat 64 1) * kv))] from hevs, hs.1]
  dsimp only
  split
  · intro hg; exact absurd rfl hg.2
  · rename_i bdy cl rs hlk
    split
    · intro hg; exact absurd rfl hg.1
    · rename_i hclk0
      set st0 := callEntryStateHOLFinite s cl
      have hst0_clk : st0.clock + 1 = s.clock := by simp [st0, callEntryStateHOLFinite]; omega
      cases hres1 : evaluateHOLFiniteState st0 bdy with
      | mk r1 st1 =>
        dsimp only
        cases r1 with
        | none => intro hg; exact absurd rfl hg.2
        | some r1' =>
          cases r1' with
          | returned v1 =>
            dsimp only
            split
            · rename_i hsh1
              intro hg
              have hc1 := (hAlloc _ bdy cl rs hlk st0 hs (by rw [hres1]; simp [Good])).1
              rw [hres1] at hc1; dsimp only at hc1
              have hst1_ctx : InCtx st1 guestCtx := by
                have := inCtx_eval (s := st0) hs bdy; rw [hres1] at this; exact this
              have hRet1 := funSpec_alloc guestCtx_code _ bdy cl rs hlk st0 hs rfl (.returned v1) (by rw [hres1])
              rw [hres1] at hRet1
              obtain ⟨N1, P0', Q1, hvs1', hP0', hv1, hQ1, _, hm1, hN1le, hQ1eq, hQ1hi⟩ := hRet1 v1 rfl
              simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvs1'
              subst hvs1' hv1
              change s.globals.lookup hpN = _ at hP0'
              rw [hP0] at hP0'; cases hP0'
              set sz := (ncapVal * BitVec.ofNat 64 2 + BitVec.ofNat 64 1) * kv
              set copySz := (ncapVal + BitVec.ofNat 64 1) * kv
              have hhe : (BitVec.ofNat 64 MemSafe.heapEnd - P0).toNat = MemSafe.heapEnd - P0.toNat := by
                rw [BitVec.toNat_sub_of_le (by rw [BitVec.le_def, BitVec.toNat_ofNat]; simp [MemSafe.heapEnd] at *; omega)]
                simp [MemSafe.heapEnd]
              have hsz_le : sz.toNat ≤ MemSafe.heapEnd - P0.toNat := by rw [← hhe]; exact hN1le
              have hQ1hi' : Q1.toNat ≤ MemSafe.heapEnd := hQ1hi
              have hQ1_ge : P0.toNat + sz.toNat ≤ Q1.toNat := by
                have hsum : (P0 + (sz + BitVec.ofNat 64 7)).toNat = P0.toNat + sz.toNat + 7 := by
                  have : MemSafe.heapEnd < 2 ^ 32 := by decide
                  rw [BitVec.toNat_add, BitVec.toNat_add, BitVec.toNat_ofNat]
                  simp only [Nat.reducePow]
                  rw [Nat.mod_eq_of_lt (a := 7) (by decide), Nat.mod_eq_of_lt (by omega), Nat.mod_eq_of_lt (by omega)]
                  omega
                rw [hQ1eq, hsum]; omega
              have hQ1lo : P0.toNat ≤ Q1.toNat := by omega
              have hQ18 : Q1.toNat % 8 = 0 := by rw [hQ1eq]; omega
              have hCopyLeN1 : copySz.toNat ≤ sz.toNat := hk_le P0 hP0lo hP0hi hN1le
              have hCopyLe60 : copySz.toNat ≤ 2 ^ 60 := by
                have : MemSafe.heapEnd < 2 ^ 32 := by decide
                omega
              -- Potential drop from `alloc`: `hpPot1 st1 + sz.toNat ≤ hpPot1 s`!
              have hpot_drop : hpPot1 st1 + sz.toNat ≤ hpPot1 s := by
                unfold hpPot1; rw [hQ1, hP0]; dsimp only; omega
              set u1 := setVarHOLFinite (nm x) (.val (.word P0)) { st1 with locals := s.locals } with hu1
              have hu1_T : u1.locals.lookup (nm "t") = some (.val (.word T)) := (lk_set_ne _ _ hx_ne.1).trans hT
              have hu1_nc : u1.locals.lookup (nm "nodecap") = some (.val (.word ncapVal)) := (lk_set_ne _ _ hx_ne.2.1).trans hnc
              have hu1_nc2 : u1.locals.lookup (nm "ncap") = some (.val (.word (ncapVal * BitVec.ofNat 64 2))) :=
                (lk_set_ne _ _ hx_ne.2.2.1).trans hnc2
              have hu1_str : u1.locals.lookup (nm "stride") = some (.val (.word strideVal)) :=
                (lk_set_ne _ _ hx_ne.2.2.2).trans hstr
              have hu1_x : u1.locals.lookup (nm x) = some (.val (.word P0)) := lk_set_self _ _ _
              have hkv_u1 : ev u1 k = some (.val (.word kv)) := hk_ev u1 hu1_str
              -- Now run `gCopy; store; rest` with `Amort1` bound `(1 + alignedCopy copySz.toNat) + Brest`!
              have hcont : Amort1 (fun t => t = u1) (.seq (gCopy x off k) (.seq (.store (tAddr off) (lv (nm x))) rest))
                  ((1 + alignedCopy copySz.toNat) + (0 + Brest)) := by
                refine amort1_seq (R := fun t =>
                    t.locals = u1.locals ∧ t.globals.lookup hpN = some (.val (.word Q1)) ∧
                    (∀ j ∈ keep, (hdr t.memory T j).toNat % 8 = 0)) ?_ ?_ ?_
                · unfold gCopy
                  refine amort1_callD (Pre := fun vs _ => ∃ D S N : BitVec 64,
                      vs = [.val (.word D), .val (.word S), .val (.word N)] ∧
                      D.toNat % 8 = 0 ∧ S.toNat % 8 = 0 ∧ N.toNat ≤ copySz.toNat) ?_ ?_
                  · intro vs2 bdy2 cl2 rs2 hlk2
                    exact amort1_of_costP_hpEq
                      (memcpy_aligned (M := copySz.toNat) hCopyLe60 guestCtx_code vs2 bdy2 cl2 rs2 hlk2)
                      (fun w _ _ _ => memcpy_hp_eq vs2 bdy2 cl2 rs2 hlk2 w)
                  · rintro t _ rfl vs2 hvs2 _
                    obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs2
                    obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
                    obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
                    rw [evs_nil] at hr3; cases hr3
                    rw [ev_lv, hu1_x] at ha1; cases ha1
                    obtain ⟨wsrc, hwsrc, _, rfl⟩ := ev_load_one ha2
                    rw [ev_add2 (by rw [ev_lv]; exact hu1_T) (ev_cw u1 off)] at hwsrc; cases hwsrc
                    have hmsrc : u1.memory (T + BitVec.ofNat 64 off) = .word (hdr s.memory T off) := by
                      change st1.memory _ = _; rw [hm1]; exact mem_word s.memory _
                    rw [hmsrc]
                    have hsz : ev u1 (gCopySz k) = some (.val (.word copySz)) := by
                      unfold gCopySz; exact ev_mul2 (ev_add2 (by rw [ev_lv]; exact hu1_nc) (ev_cw u1 1)) hkv_u1
                    rw [hsz] at ha3; cases ha3
                    exact ⟨P0, hdr s.memory T off, copySz, rfl, hP08, hoff_al, le_rfl⟩
                · unfold gCopy
                  refine hoare_callD (MemSafe.Helpers.foot_memcpy guestCtx_code hF.hal) ?_
                  rintro t _ rfl vs2 hvs2 cal2 v2 st2 hfoot _ _
                  obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs2
                  obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
                  obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
                  rw [evs_nil] at hr3; cases hr3
                  rw [ev_lv, hu1_x] at ha1; cases ha1
                  have hsz : ev u1 (gCopySz k) = some (.val (.word copySz)) := by
                    unfold gCopySz; exact ev_mul2 (ev_add2 (by rw [ev_lv]; exact hu1_nc) (ev_cw u1 1)) hkv_u1
                  rw [hsz] at ha3; cases ha3
                  have hno_ovf : P0.toNat + copySz.toNat ≤ scratchEnd := by
                    have : MemSafe.heapEnd ≤ scratchEnd := by decide
                    omega
                  obtain ⟨hg2, hmod2⟩ := hfoot (by simp [Good]) ⟨P0, copySz, rfl, rfl, Or.inr hno_ovf⟩
                  refine ⟨rfl, by rw [hg2]; exact hQ1, fun j hj => ?_⟩
                  obtain ⟨hj88, hj8, _⟩ := hkeep j hj
                  have hj_tn : (T + BitVec.ofNat 64 j).toNat = T.toNat + j := by
                    rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (a := j) (by omega), Nat.mod_eq_of_lt (by omega)]
                  have hj_in : InR (T + BitVec.ofNat 64 j) T 88 := by unfold InR; omega
                  have hmem_eq : st2.memory (T + BitVec.ofNat 64 j) = u1.memory (T + BitVec.ofNat 64 j) := by
                    apply hmod2
                    rintro ⟨D', N', hD', hN', h8, hlo, hhi⟩
                    simp only [argW, MemSafe.wordOf, List.getElem?_cons_zero, List.getElem?_cons_succ,
                      Option.some.injEq] at hD' hN'
                    subst hD' hN'
                    exact hTdisj (T + BitVec.ofNat 64 j) hj_in ⟨by omega, by omega⟩
                  have hrd_eq : hdr st2.memory T j = hdr s.memory T j := by
                    unfold hdr rd; rw [hmem_eq]; change (match st1.memory _ with | .word v => v) = _; rw [hm1]; rfl
                  rw [hrd_eq]; exact h4048 j hj
                · refine amort1_seq (R := fun t =>
                      t.locals.lookup (nm "t") = some (.val (.word T)) ∧
                      t.locals.lookup (nm "nodecap") = some (.val (.word ncapVal)) ∧
                      t.locals.lookup (nm "ncap") = some (.val (.word (ncapVal * BitVec.ofNat 64 2))) ∧
                      t.locals.lookup (nm "stride") = some (.val (.word strideVal)) ∧
                      T.toNat % 8 = 0 ∧ T.toNat + 88 ≤ 2 ^ 64 ∧
                      (∀ j ∈ keep, (hdr t.memory T j).toNat % 8 = 0) ∧
                      ∃ P1 : BitVec 64, t.globals.lookup hpN = some (.val (.word P1)) ∧
                        MemSafe.heapBase ≤ P1.toNat ∧ P1.toNat ≤ MemSafe.heapEnd ∧ P1.toNat % 8 = 0 ∧
                        (∀ a : BitVec 64, InR a T 88 → ¬ (P1.toNat ≤ a.toNat ∧ a.toNat < MemSafe.heapEnd)))
                    (amort1_of_cost_gwFree (cost_store _ _) rfl) ?_ hrest
                  refine hoare_store_w (fun _ => T + BitVec.ofNat 64 off) (fun _ => P0) ?_ ?_ ?_
                  · rintro t _ ⟨hloc, _, _⟩ w hw
                    have hT_t : t.locals.lookup (nm "t") = some (.val (.word T)) := by rw [hloc]; exact hu1_T
                    have hta : ev t (tAddr off) = some (.val (.word (T + BitVec.ofNat 64 off))) :=
                      ev_add2 (by rw [ev_lv]; exact hT_t) (ev_cw t off)
                    rw [hta] at hw; exact (word_inj hw).symm
                  · rintro t _ ⟨hloc, _, _⟩ v hv
                    have hx_t : t.locals.lookup (nm x) = some (.val (.word P0)) := by rw [hloc]; exact hu1_x
                    rw [ev_lv, hx_t] at hv; exact (Option.some.injEq _ _ ▸ hv).symm
                  · rintro t _ ⟨hloc, hg, h40⟩ _
                    refine ⟨by rw [hloc]; exact hu1_T, by rw [hloc]; exact hu1_nc,
                      by rw [hloc]; exact hu1_nc2, by rw [hloc]; exact hu1_str, hT8, hT64, fun j hj => ?_,
                      Q1, hg, le_trans hP0lo hQ1lo, hQ1hi', hQ18, fun a ha hQ1a => hTdisj a ha ⟨le_trans hQ1lo hQ1a.1, hQ1a.2⟩⟩
                    obtain ⟨hj88, _, hne⟩ := hkeep j hj
                    have hne_addr : T + BitVec.ofNat 64 j ≠ T + BitVec.ofNat 64 off := by
                      intro heq
                      have := congrArg BitVec.toNat heq
                      rw [BitVec.toNat_add, BitVec.toNat_add, BitVec.toNat_ofNat, BitVec.toNat_ofNat,
                        Nat.mod_eq_of_lt (a := j) (by omega), Nat.mod_eq_of_lt (a := off) (by omega),
                        Nat.mod_eq_of_lt (by omega), Nat.mod_eq_of_lt (by omega)] at this
                      omega
                    have hrd : hdr (upd t.memory (T + BitVec.ofNat 64 off) P0) T j = hdr t.memory T j := by
                      unfold hdr; rw [rd_upd_ne hne_addr]
                    rw [hrd]; exact h40 j hj
              have hc2 := hcont u1 hst1_ctx rfl hg
              have hal_le : alignedCopy copySz.toNat ≤ copySz.toNat + 14 := by
                unfold alignedCopy; omega
              dsimp only [u1, setVarHOLFinite, hpPot1, bGrowStepAmort] at hc1 hc2 hpot_drop ⊢
              omega
            · intro hg; exact absurd rfl hg.2
          | «break» | «continue» | error => intro hg; exact absurd rfl hg.2
          | timeOut => intro hg; exact absurd rfl hg.1
          | exception _ _ | finalFfi _ =>
            intro hg
            have hc1 := (hAlloc _ bdy cl rs hlk st0 hs (by rw [hres1]; exact hg)).1
            have hhp1 := alloc_abn_hp (s := st0) hlk hs rfl hP0 (by rw [hres1]; exact hg) (by rw [hres1]; intro v hv; cases hv)
            rw [hres1] at hc1 hhp1
            have hpot_eq : hpPot1 st1 = hpPot1 s := hpPot1_congr hhp1
            dsimp only [emptyLocalsHOLFinite, hpPot1, bGrowStepAmort] at hc1 hpot_eq ⊢
            omega

theorem htab_grow_amort : CalleeAmort1 σ (nm "htab_grow") GrowPre bGrowAmort := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, T', rfl, -, hT'⟩ := lookupCode_one code_htab_grow hl
  intro s0 hs0 ⟨hloc, T, P0, hvs, hsep, hstr20, hcap1, hcap32, hP0, hP0lo, hP0hi, hP08, hdisj⟩ hg0
  simp only [List.head?_cons, Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hvs
  subst hvs
  have hT0 : s0.locals.lookup (nm "t") = some (.val (.word T)) := by rw [hloc]; exact hT'
  have hT8 := hsep.1; have hN8 := hsep.2.1; have hO8 := hsep.2.2.1
  have hK8 := hsep.2.2.2.1; have hT64 := hsep.2.2.2.2.2.2.1
  let ncV := hdr s0.memory T 80; let stV := hdr s0.memory T 8
  have hnc1 : 1 ≤ ncV.toNat := hcap1; have hnc32 : ncV.toNat ≤ 2 ^ 32 := hcap32
  suffices H : Amort1 (fun s => s0 = s) growBody bGrowAmort from H s0 hs0 rfl hg0
  unfold growBody bGrowAmort
  refine amort1_dec fun s1 _ hs1 v1 hv1 _ => ?_
  subst s1
  have hv1e : v1 = .val (.word ncV) := by
    obtain ⟨w, hw, _, rfl⟩ := ev_load_one hv1
    rw [ev_add2 (by rw [ev_lv]; exact hT0) (ev_cw s0 80)] at hw; cases hw
    rw [mem_word s0.memory]; rfl
  subst hv1e
  refine amort1_dec fun s2 _ hs2 v2 hv2 _ => ?_
  subst s2
  have hv2e : v2 = .val (.word (ncV * BitVec.ofNat 64 2)) := by
    rw [ev_mul2 (by rw [ev_lv]; exact lk_set_self _ _ _) (ev_cw _ 2)] at hv2; cases hv2; rfl
  subst hv2e
  refine amort1_dec fun s3 _ hs3 v3 hv3 _ => ?_
  subst s3
  have hT3 : (setVarHOLFinite (nm "ncap") (.val (.word (ncV * BitVec.ofNat 64 2)))
      (setVarHOLFinite (nm "nodecap") (.val (.word ncV)) s0)).locals.lookup (nm "t") = some (.val (.word T)) :=
    (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans hT0)
  have hv3e : v3 = .val (.word stV) := by
    obtain ⟨w, hw, _, rfl⟩ := ev_load_one hv3
    rw [ev_add2 (by rw [ev_lv]; exact hT3) (ev_cw _ 8)] at hw; cases hw
    change ValueHOL.val (s0.memory _) = _; rw [mem_word s0.memory]; rfl
  subst hv3e
  have hle_gen : ∀ (kv : BitVec 64), kv.toNat ≤ 2 ^ 20 →
      ∀ P : BitVec 64, MemSafe.heapBase ≤ P.toNat → P.toNat ≤ MemSafe.heapEnd →
        ((ncV * BitVec.ofNat 64 2 + BitVec.ofNat 64 1) * kv).toNat ≤ (BitVec.ofNat 64 MemSafe.heapEnd - P).toNat →
        ((ncV + BitVec.ofNat 64 1) * kv).toNat ≤ ((ncV * BitVec.ofNat 64 2 + BitVec.ofNat 64 1) * kv).toNat := by
    intro kv hkv P _ _ _
    have hmul2 : (ncV * BitVec.ofNat 64 2).toNat = 2 * ncV.toNat := by
      rw [BitVec.toNat_mul, BitVec.toNat_ofNat]; simp; omega
    have hadd2 : (ncV * BitVec.ofNat 64 2 + BitVec.ofNat 64 1).toNat = 2 * ncV.toNat + 1 := by
      rw [BitVec.toNat_add, hmul2, BitVec.toNat_ofNat]; simp; omega
    have hadd1 : (ncV + BitVec.ofNat 64 1).toNat = ncV.toNat + 1 := by
      rw [BitVec.toNat_add, BitVec.toNat_ofNat]; simp; omega
    have hp1 : ((ncV + BitVec.ofNat 64 1) * kv).toNat = (ncV.toNat + 1) * kv.toNat := by
      rw [BitVec.toNat_mul, hadd1]
      exact Nat.mod_eq_of_lt (lt_of_le_of_lt (Nat.mul_le_mul (by omega : ncV.toNat + 1 ≤ 2 ^ 33) hkv) (by decide))
    have hp2 : ((ncV * BitVec.ofNat 64 2 + BitVec.ofNat 64 1) * kv).toNat = (2 * ncV.toNat + 1) * kv.toNat := by
      rw [BitVec.toNat_mul, hadd2]
      exact Nat.mod_eq_of_lt (lt_of_le_of_lt (Nat.mul_le_mul (by omega : 2 * ncV.toNat + 1 ≤ 2 ^ 34) hkv) (by decide))
    rw [hp1, hp2]; exact Nat.mul_le_mul_right _ (by omega)
  have hgt_cost : Cost σ guestCtx growTail 0 :=
    cost_seq (cost_store _ _) (cost_seq (cost_store _ _) (cost_return _))
  refine (grow_arr_amort (T := T) (ncapVal := ncV) (strideVal := stV) (kv := stV)
      (off := 32) (keep := [40, 48]) (x := "keys") (k := lv (nm "stride"))
      (by decide) (by decide) (by decide)
      (fun s hs => by rw [ev_lv]; exact hs) (hle_gen stV hstr20) ?_).pre ?_
  · refine (grow_arr_amort (T := T) (ncapVal := ncV) (strideVal := stV) (kv := BitVec.ofNat 64 32)
        (off := 40) (keep := [48]) (x := "nodes") (k := cw 32)
        (by decide) (by decide) (by decide)
        (fun s _ => ev_cw s 32) (hle_gen (BitVec.ofNat 64 32) (by decide)) ?_).pre ?_
    · refine (Amort1.mono (B1 := bGrowStepAmort + 0)
        (grow_arr_amort (T := T) (ncapVal := ncV) (strideVal := stV) (kv := BitVec.ofNat 64 8)
          (off := 48) (keep := []) (x := "order") (k := cw 8)
          (by decide) (by decide) (by decide)
          (fun s _ => ev_cw s 8) (hle_gen (BitVec.ofNat 64 8) (by decide))
          (amort1_of_cost_gwFree hgt_cost (by decide_cbv))) (by omega)).pre ?_
      rintro t _ ⟨hT, hnc, hnc2, hstr, hT8', hT64', h48, P1, hP1, hP1lo, hP1hi, hP18, hdisj1⟩
      exact ⟨hT, hnc, hnc2, hstr, hT8', hT64', h48 48 (by simp), (fun _ h => by cases h),
        P1, hP1, hP1lo, hP1hi, hP18, hdisj1⟩
    · rintro t _ ⟨hT, hnc, hnc2, hstr, hT8', hT64', h4048, P1, hP1, hP1lo, hP1hi, hP18, hdisj1⟩
      exact ⟨hT, hnc, hnc2, hstr, hT8', hT64', h4048 40 (by simp),
        fun j hj => h4048 j (by simp only [List.mem_cons, List.not_mem_nil, or_false] at hj ⊢; exact Or.inr hj),
        P1, hP1, hP1lo, hP1hi, hP18, hdisj1⟩
  · rintro t _ rfl
    refine ⟨(lk_set_ne _ _ (by decide)).trans hT3,
      (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _)),
      (lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _),
      lk_set_self _ _ _, hT8, hT64, hK8, fun j hj => ?_,
      P0, hP0, hP0lo, hP0hi, hP08, fun a ha => hdisj a (Or.inl ha)⟩
    simp only [List.mem_cons, List.not_mem_nil, or_false] at hj
    rcases hj with rfl | rfl
    · exact hN8
    · exact hO8

abbrev bNewNodeAmort : Nat := max 0 (max (1 + bGrowAmort) 0 + 0)

private theorem hoare_ret_ne' {P : State σ → Prop} {e : ExpHOL 64} :
    Hoare σ guestCtx P (.return e) (fun r _ => r ≠ none) :=
  hoare_return (fun _ _ _ _ _ => by simp)

private theorem hoare_seq_ret' {P : State σ → Prop} {a b : ProgHOL 64}
    (hb : Hoare σ guestCtx (fun _ => True) b (fun r _ => r ≠ none)) :
    Hoare σ guestCtx P (.seq a b) (fun r _ => r ≠ none) :=
  hoare_seq (R := fun r _ => r = none ∨ r ≠ none) (fun _ _ _ _ => Classical.em _)
    (fun _ _ _ hr _ _ => hr) (hoare_pre hb (fun _ _ _ => trivial))

private theorem hoare_decCall_ret' {P : State σ → Prop} {x : MlS} {sh : ShapeHOL} {f : MlS}
    {args : List (ExpHOL 64)} {k : ProgHOL 64}
    (hk : Hoare σ guestCtx (fun _ => True) k (fun r _ => r ≠ none)) :
    Hoare σ guestCtx P (.decCall x sh f args k) (fun r _ => r ≠ none) :=
  Mpt.Leaves.hoare_decCallL (funSpec_true _) (fun _ _ _ h => h)
    (fun _ _ _ _ _ _ _ _ _ _ _ => hoare_pre hk (fun _ _ _ => trivial))

theorem htab_new_node_amort : CalleeAmort1 σ (nm "htab_new_node") GrowPre bNewNodeAmort := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, T', rfl, -, hT'⟩ := lookupCode_one code_new_node hl
  intro s0 hs0 ⟨hloc, T, P0, hvs, hsep, hstr20, hcap1, hcap32, hP0, hP0lo, hP0hi, hP08, hdisj⟩ hg0
  simp only [List.head?_cons, Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hvs
  subst hvs
  have hT0 : s0.locals.lookup (nm "t") = some (.val (.word T)) := by rw [hloc]; exact hT'
  suffices H : Amort1 (fun s => s0 = s) nnBody bNewNodeAmort from H s0 hs0 rfl hg0
  unfold nnBody bNewNodeAmort
  refine amort1_dec fun s1 _ hs1 vf _ _ => ?_
  subst s1
  refine amort1_seq_iteRet ?_ ?_ ?_
  · refine amort1_of_cost_gwFree
      (by unfold nnPop; exact cost_dec (X := guestCtx) (cost_dec (X := guestCtx) (cost_seq (Bp := 0) (Bq := 0) (cost_store _ _) (cost_return _))))
      (by unfold nnPop; decide_cbv)
  · unfold nnPop
    exact hoare_dec (fun _ _ _ _ _ _ => hoare_dec (fun _ _ _ _ _ _ => hoare_seq_ret' hoare_ret_ne'))
  · unfold nnNext
    refine amort1_dec fun s2 _ ⟨hs2, _⟩ vnext _ _ => ?_
    subst s2
    refine amort1_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
      (amort1_of_cost_gwFree
        (cost_dec (X := guestCtx) (cost_seq (Bp := 0) (Bq := 0) (cost_store _ _) (cost_return _)))
        (by decide_cbv))
    refine amort1_ite ?_ (amort1_of_cost_gwFree cost_skip (by decide_cbv))
    refine amort1_callD (htab_grow_amort (σ := σ)) ?_
    intro t _ ⟨ht, _⟩ vs1 hvs1 _
    subst t
    have hT2 : (setVarHOLFinite (nm "next") vnext (setVarHOLFinite (nm "f") vf s0)).locals.lookup (nm "t") =
        some (.val (.word T)) :=
      (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans hT0)
    rw [evs_cons (by rw [ev_lv]; exact hT2) evs_nil] at hvs1; cases hvs1
    exact ⟨T, P0, rfl, hsep, hstr20, hcap1, hcap32, hP0, hP0lo, hP0hi, hP08, hdisj⟩

private theorem nnPre_of_newLeaf' {s : State σ} {T P0 : BitVec 64} (hwf : TableWF s T)
    (hP0hi : P0.toNat ≤ MemSafe.heapEnd) (hP08 : P0.toNat % 8 = 0)
    (hdisj : ∀ a, TableRegion s.memory T a → ¬ (P0.toNat ≤ a.toNat ∧ a.toNat < MemSafe.heapEnd)) :
    ∃ fl, NNPre s.memory T fl P0 := by
  obtain ⟨hsep, L, hsh, hex⟩ := hwf
  obtain ⟨fl, hch, _, hflr, _⟩ := hex.free
  exact ⟨fl, ⟨hsep, hex.bnd.1, hex.bnd.2.1, hex.bnd.2.2, hex.nx_pos, hex.nx_le, hch,
    fun x hx => ⟨(hflr x hx).1, (hflr x hx).2.1⟩, hP0hi, hP08, hdisj⟩⟩

private theorem nlTail_cost' : Cost σ guestCtx nlTail 0 := by
  unfold nlTail
  exact cost_dec (cost_seq (Bp := 0) (Bq := 0) (cost_store _ _) (cost_seq (Bp := 0) (Bq := 0) (cost_store _ _)
    (cost_dec (cost_seq (Bp := 0) (Bq := 0) (cost_store _ _) (cost_seq (Bp := 0) (Bq := 0) (cost_store _ _)
      (cost_seq (Bp := 0) (Bq := 0) (cost_store _ _) (cost_seq (Bp := 0) (Bq := 0) (cost_store _ _) (cost_return _))))))))

abbrev bNewLeafAmort : Nat := 1 + bNewNodeAmort + ((1 + tinyCopy 60) + 0)

theorem htab_new_leaf_amort : CalleeAmort1 σ (nm "htab_new_leaf") NewLeafPre bNewLeafAmort := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, T', K', V', rfl, -, -, -, hT', -, -⟩ :=
    Spec.lookupCode_three code_new_leaf (by decide) (by decide) (by decide) hl
  intro s0 hs0 ⟨hloc, T, K, V, P0, hvs, hwf, hkl, hP0, hP0lo, hP0hi, hP08, hdisj, _⟩ hg0
  simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvs
  obtain ⟨rfl, rfl, rfl⟩ := hvs
  have hT0 : s0.locals.lookup (nm "t") = some (.val (.word T)) := by rw [hloc]; exact hT'
  obtain ⟨fl, hnnPre⟩ := nnPre_of_newLeaf' hwf hP0hi hP08 hdisj
  suffices H : Amort1 (fun s => s0 = s) nlBody bNewLeafAmort from H s0 hs0 rfl hg0
  unfold nlBody bNewLeafAmort
  refine amort1_decCall (htab_new_node_amort (σ := σ)) ?_ (funSpec_new_node guestCtx_code) ?_
  · intro t _ ht vs1 hvs1 _
    subst t
    rw [evs_cons (by rw [ev_lv]; exact hT0) evs_nil] at hvs1; cases hvs1
    exact ⟨T, P0, rfl, hnnPre.sep, hnnPre.s20, hnnPre.c1, hnnPre.c32, hP0, hP0lo, hP0hi, hP08, hdisj⟩
  · intro t _ ht vs1 hvs1 cal1 v1 st1 hRet1 _ _
    subst t
    rw [evs_cons (by rw [ev_lv]; exact hT0) evs_nil] at hvs1; cases hvs1
    obtain ⟨n1, H1, rfl, _, hpost1, _⟩ := hRet1 T P0 fl rfl hnnPre hP0 v1 rfl
    have hkl1 : hdr st1.memory T 0 = hdr s0.memory T 0 := hpost1.keep.h0
    set u1 := setVarHOLFinite (nm "n") (.val (.word n1)) { st1 with locals := s0.locals }
    have hu1_T : u1.locals.lookup (nm "t") = some (.val (.word T)) := (lk_set_ne _ _ (by decide)).trans hT0
    refine amort1_dec fun s2 _ hs2 vkl hvkl _ => ?_
    subst s2
    have hvkl_e : vkl = .val (.word (hdr s0.memory T 0)) := by
      obtain ⟨w, hw, _, rfl⟩ := ev_load_one hvkl
      rw [ev_add2 (by rw [ev_lv]; exact hu1_T) (ev_cw _ 0)] at hw; cases hw
      change ValueHOL.val (st1.memory _) = _; rw [mem_word st1.memory]
      show ValueHOL.val (HolWordLab.word (hdr st1.memory T 0)) = ValueHOL.val (HolWordLab.word (hdr s0.memory T 0))
      rw [← hkl1]
    subst hvkl_e
    refine amort1_dec fun s3 _ hs3 vstr _ _ => ?_
    subst s3
    refine amort1_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
      (amort1_of_cost_gwFree nlTail_cost' (by unfold nlTail; decide_cbv))
    refine amort1_callD (Pre := fun vs _ => ∃ N : BitVec 64, vs[2]? = some (.val (.word N)) ∧ N.toNat ≤ 60) ?_ ?_
    · intro vs2 bdy2 cl2 rs2 hlk2
      exact amort1_of_costP_hpEq (memcpy_tiny (M := 60) (by decide) guestCtx_code vs2 bdy2 cl2 rs2 hlk2)
        (fun w _ _ _ => memcpy_hp_eq vs2 bdy2 cl2 rs2 hlk2 w)
    · rintro u _ rfl vs2 hvs2 _
      obtain ⟨_, r1, rfl, -, hr1⟩ := evs_cons_inv hvs2
      obtain ⟨_, r2, rfl, -, hr2⟩ := evs_cons_inv hr1
      obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
      rw [evs_nil] at hr3; cases hr3
      have hkl_lk : (setVarHOLFinite (nm "stride") vstr (setVarHOLFinite (nm "klen")
          (.val (.word (hdr s0.memory T 0))) u1)).locals.lookup (nm "klen") = some (.val (.word (hdr s0.memory T 0))) :=
        (lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _)
      rw [ev_lv, hkl_lk] at ha3; cases ha3
      exact ⟨hdr s0.memory T 0, rfl, hkl⟩

abbrev bNewInternalAmort : Nat := 1 + bNewNodeAmort + 0

theorem htab_new_internal_amort : CalleeAmort1 σ (nm "htab_new_internal") GrowPre bNewInternalAmort := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, T', B', rfl, -, -, hT', -⟩ := lookupCode_two code_new_internal (by decide) hl
  intro s0 hs0 ⟨hloc, T, P0, hvs, hsep, hstr20, hcap1, hcap32, hP0, hP0lo, hP0hi, hP08, hdisj⟩ hg0
  simp only [List.head?_cons, Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hvs
  subst hvs
  have hT0 : s0.locals.lookup (nm "t") = some (.val (.word T)) := by rw [hloc]; exact hT'
  suffices H : Amort1 (fun s => s = s0) niBody bNewInternalAmort from H s0 hs0 rfl hg0
  unfold niBody bNewInternalAmort
  refine amort1_decCall (htab_new_node_amort (σ := σ)) ?_ (funSpec_true _) ?_
  · rintro _ _ rfl vs1 hvs1 _
    rw [evs_cons (by rw [ev_lv]; exact hT0) evs_nil] at hvs1; cases hvs1
    exact ⟨T, P0, rfl, hsep, hstr20, hcap1, hcap32, hP0, hP0lo, hP0hi, hP08, hdisj⟩
  · intro _ _ _ _ _ _ _ _ _ _ _
    exact amort1_of_cost_gwFree
      (cost_dec (X := guestCtx) (cost_seq (Bp := 0) (Bq := 0) (cost_store _ _)
        (cost_seq (Bp := 0) (Bq := 0) (cost_store _ _)
          (cost_seq (Bp := 0) (Bq := 0) (cost_store _ _)
            (cost_seq (Bp := 0) (Bq := 0) (cost_store _ _) (cost_return _))))))
      (by decide_cbv)

private theorem funSpec_new_leaf_grow' :
    FunSpec σ guestCtx (nm "htab_new_leaf") (fun vs s r u =>
      NewLeafPre vs s → ∀ v, r = .returned v →
      ∃ T : BitVec 64, vs.head? = some (.val (.word T)) ∧ GrowPre [.val (.word T)] u) := by
  have hF := Rec.foldOK_guestR (σ := σ)
  intro vs body callee rs hl s0 hs0 hloc r hr ⟨T, K, V, P0, hvs, hwf, hkl, hP0, hP0lo, hP0hi, hP08, hdisj, hltScr⟩ v hv
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, T', K', V', rfl, -, -, -, hT', hK', hV'⟩ :=
    Spec.lookupCode_three code_new_leaf (by decide) (by decide) (by decide) hl
  simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvs
  obtain ⟨rfl, rfl, rfl⟩ := hvs
  have hT0 : s0.locals.lookup (nm "t") = some (.val (.word T)) := by rw [hloc]; exact hT'
  have hV0 : s0.locals.lookup (nm "value") = some (.val (.word V)) := by rw [hloc]; exact hV'
  obtain ⟨fl, hnnPre⟩ := nnPre_of_newLeaf' hwf hP0hi hP08 hdisj
  have H : Hoare σ guestCtx (fun s => s0 = s) nlBody (fun r u =>
      ∀ v', r = some (.returned v') → GrowPre [.val (.word T)] u) := by
    unfold nlBody
    refine Mpt.Leaves.hoare_decCallL (funSpec_new_node guestCtx_code) (fun _ _ _ h v' hv' => h v' hv') ?_
    intro t _ ht vs1 hvs1 cal1 v1 st1 hRet1 _ _
    subst t
    rw [evs_cons (by rw [ev_lv]; exact hT0) evs_nil] at hvs1; cases hvs1
    obtain ⟨n1, H1, rfl, hH1g, hpost1, _⟩ := hRet1 T P0 fl rfl hnnPre hP0 v1 rfl
    have hdisj1 : ∀ a, TableRegion st1.memory T a → ¬ (H1.toNat ≤ a.toNat ∧ a.toNat < MemSafe.heapEnd) := by
      intro a ha ⟨h1, h2⟩
      rcases hpost1.region a ha with hr | ⟨_, hlt⟩
      · exact hdisj a hr ⟨le_trans hpost1.hle h1, h2⟩
      · omega
    have hkl1 : hdr st1.memory T 0 = hdr s0.memory T 0 := hpost1.keep.h0
    have hstr1 : hdr st1.memory T 8 = hdr s0.memory T 8 := hpost1.keep.h8
    set u1 := setVarHOLFinite (nm "n") (.val (.word n1)) { st1 with locals := s0.locals }
    have hu1_T : u1.locals.lookup (nm "t") = some (.val (.word T)) := (lk_set_ne _ _ (by decide)).trans hT0
    have hu1_n : u1.locals.lookup (nm "n") = some (.val (.word n1)) := lk_set_self _ _ _
    have hu1_V : u1.locals.lookup (nm "value") = some (.val (.word V)) := (lk_set_ne _ _ (by decide)).trans hV0
    refine hoare_dec fun s2 _ hs2 vkl hvkl _ => ?_
    subst s2
    have hvkl_e : vkl = .val (.word (hdr st1.memory T 0)) := by
      obtain ⟨w, hw, _, rfl⟩ := ev_load_one hvkl
      rw [ev_add2 (by rw [ev_lv]; exact hu1_T) (ev_cw _ 0)] at hw; cases hw
      change ValueHOL.val (st1.memory _) = _; rw [mem_word st1.memory]; rfl
    subst hvkl_e
    refine hoare_dec fun s3 _ hs3 vstr hvstr _ => ?_
    subst s3
    have hT3 : (setVarHOLFinite (nm "klen") (.val (.word (hdr st1.memory T 0))) u1).locals.lookup (nm "t") =
        some (.val (.word T)) := (lk_set_ne _ _ (by decide)).trans hu1_T
    have hvstr_e : vstr = .val (.word (hdr st1.memory T 8)) := by
      obtain ⟨w, hw, _, rfl⟩ := ev_load_one hvstr
      rw [ev_add2 (by rw [ev_lv]; exact hT3) (ev_cw _ 8)] at hw; cases hw
      change ValueHOL.val (st1.memory _) = _; rw [mem_word st1.memory]; rfl
    subst hvstr_e
    set u3 := setVarHOLFinite (nm "stride") (.val (.word (hdr st1.memory T 8)))
      (setVarHOLFinite (nm "klen") (.val (.word (hdr st1.memory T 0))) u1)
    refine hoare_seq (R := fun r t => r = none ∧
        t.locals = u3.locals ∧ t.globals.lookup hpN = some (.val (.word H1)) ∧
        (∀ j < 88, j % 8 = 0 → hdr t.memory T j = hdr st1.memory T j)) ?_ (fun _ _ _ hr _ h => absurd h.1 hr) ?_
    · refine hoare_callD (MemSafe.Helpers.foot_memcpy guestCtx_code hF.hal) ?_
      rintro u _ rfl vs2 hvs2 cal2 v2 st2 hfoot _
      obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs2
      obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
      obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
      rw [evs_nil] at hr3; cases hr3
      have hu3_T : u3.locals.lookup (nm "t") = some (.val (.word T)) := (lk_set_ne _ _ (by decide)).trans hT3
      have hu3_n : u3.locals.lookup (nm "n") = some (.val (.word n1)) :=
        (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans hu1_n)
      have hu3_kl : u3.locals.lookup (nm "klen") = some (.val (.word (hdr st1.memory T 0))) :=
        (lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _)
      have hu3_str : u3.locals.lookup (nm "stride") = some (.val (.word (hdr st1.memory T 8))) := lk_set_self _ _ _
      rw [ev_lv, hu3_kl] at ha3; cases ha3
      obtain ⟨x1, y1, hx1, hy1, hxy1⟩ := ev_add2_inv ha1
      obtain ⟨w32, hw32, _, hx1_eq⟩ := ev_load_one hx1
      rw [ev_add2 (by rw [ev_lv]; exact hu3_T) (ev_cw u3 32)] at hw32; cases hw32
      have hm32 : u3.memory (T + BitVec.ofNat 64 32) = .word (hdr st1.memory T 32) := by
        change st1.memory _ = _; rw [mem_word st1.memory]; rfl
      rw [hm32] at hx1_eq; cases hx1_eq
      rw [ev_mul2 (by rw [ev_lv]; exact hu3_n) (by rw [ev_lv]; exact hu3_str)] at hy1; cases hy1
      subst hxy1
      have hsep1 := hpost1.sep
      have hS8 : (hdr st1.memory T 8).toNat % 8 = 0 := hsep1.2.2.2.2.1
      have hklS : (hdr st1.memory T 0).toNat ≤ (hdr st1.memory T 8).toNat := hsep1.2.2.2.2.2.1
      have hK64 : (hdr st1.memory T 32).toNat + (hdr st1.memory T 8).toNat * (CAP st1.memory T + 1) ≤ 2 ^ 64 :=
        hsep1.2.2.2.2.2.2.2.2.2.1
      have hDisjTK : Disj T.toNat 88 (hdr st1.memory T 32).toNat ((hdr st1.memory T 8).toNat * (CAP st1.memory T + 1)) :=
        hsep1.2.2.2.2.2.2.2.2.2.2.2.2.1
      have hmul_lt : n1.toNat * (hdr st1.memory T 8).toNat + (hdr st1.memory T 0).toNat ≤
          (hdr st1.memory T 8).toNat * (CAP st1.memory T + 1) := by
        have hnc := hpost1.nc
        have : n1.toNat * (hdr st1.memory T 8).toNat + (hdr st1.memory T 8).toNat =
            (hdr st1.memory T 8).toNat * (n1.toNat + 1) := by ring
        have : (hdr st1.memory T 8).toNat * (n1.toNat + 1) ≤ (hdr st1.memory T 8).toNat * (CAP st1.memory T + 1) :=
          Nat.mul_le_mul_left _ (by omega)
        omega
      have hltScr1 : ∀ a, TableRegion st1.memory T a → a.toNat < scratchEnd := by
        intro a ha
        rcases hpost1.region a ha with hr | ⟨_, hlt⟩
        · exact hltScr a hr
        · have : H1.toNat ≤ MemSafe.heapEnd := hpost1.hend
          have : MemSafe.heapEnd ≤ scratchEnd := by decide
          omega
      have hbufPre : MemSafe.Helpers.BufPre 0 2
          [.val (.word (hdr st1.memory T 32 + n1 * hdr st1.memory T 8)), a2, .val (.word (hdr st1.memory T 0))] := by
        refine ⟨hdr st1.memory T 32 + n1 * hdr st1.memory T 8, hdr st1.memory T 0, rfl, rfl, ?_⟩
        by_cases hkl0 : (hdr st1.memory T 0).toNat = 0
        · exact Or.inl hkl0
        · right
          have hdst_tn : (hdr st1.memory T 32 + n1 * hdr st1.memory T 8).toNat =
              (hdr st1.memory T 32).toNat + n1.toNat * (hdr st1.memory T 8).toNat := by
            have hm1 : (n1 * hdr st1.memory T 8).toNat = n1.toNat * (hdr st1.memory T 8).toNat := by
              rw [BitVec.toNat_mul, Nat.mod_eq_of_lt (by omega)]
            rw [BitVec.toNat_add, hm1, Nat.mod_eq_of_lt (by omega)]
          let last : BitVec 64 := BitVec.ofNat 64
            ((hdr st1.memory T 32).toNat + n1.toNat * (hdr st1.memory T 8).toNat + (hdr st1.memory T 0).toNat - 1)
          have hlast_tn : last.toNat =
              (hdr st1.memory T 32).toNat + n1.toNat * (hdr st1.memory T 8).toNat + (hdr st1.memory T 0).toNat - 1 := by
            simp only [last, BitVec.toNat_ofNat]; exact Nat.mod_eq_of_lt (by omega)
          have hlast_reg : TableRegion st1.memory T last :=
            Or.inr (Or.inr (Or.inr (by unfold InR; omega)))
          have hlast_lt := hltScr1 last hlast_reg
          omega
      obtain ⟨hg2, hmod2⟩ := hfoot (by simp [Good]) hbufPre
      refine ⟨rfl, rfl, by rw [hg2]; exact hH1g, fun j hj hj8 => ?_⟩
      have hT64 := hsep1.2.2.2.2.2.2.1
      have hj_tn : (T + BitVec.ofNat 64 j).toNat = T.toNat + j := by
        rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (a := j) (by omega), Nat.mod_eq_of_lt (by omega)]
      have hmem_eq : st2.memory (T + BitVec.ofNat 64 j) = u3.memory (T + BitVec.ofNat 64 j) := by
        apply hmod2
        rintro ⟨D', N', hD', hN', _, hlo, hhi⟩
        simp only [argW, MemSafe.wordOf, List.getElem?_cons_zero, List.getElem?_cons_succ,
          Option.some.injEq] at hD' hN'
        subst hD' hN'
        have hT8 := hsep1.1; have hK8 := hsep1.2.2.2.1
        by_cases hkl0 : (hdr st1.memory T 0).toNat = 0
        · have hdst8 : (hdr st1.memory T 32 + n1 * hdr st1.memory T 8).toNat % 8 = 0 := by
            rw [BitVec.toNat_add, BitVec.toNat_mul]
            have h1 : (n1.toNat * (hdr st1.memory T 8).toNat) % 8 = 0 := by
              rw [Nat.mul_mod, hS8, Nat.mul_zero, Nat.zero_mod]
            have h2 : (n1.toNat * (hdr st1.memory T 8).toNat % 2 ^ 64) % 8 = 0 := by omega
            omega
          omega
        · have hdst_tn : (hdr st1.memory T 32 + n1 * hdr st1.memory T 8).toNat =
              (hdr st1.memory T 32).toNat + n1.toNat * (hdr st1.memory T 8).toNat := by
            have hm1 : (n1 * hdr st1.memory T 8).toNat = n1.toNat * (hdr st1.memory T 8).toNat := by
              rw [BitVec.toNat_mul, Nat.mod_eq_of_lt (by omega)]
            rw [BitVec.toNat_add, hm1, Nat.mod_eq_of_lt (by omega)]
          unfold Disj at hDisjTK
          omega
      unfold hdr rd; rw [hmem_eq]; rfl
    · intro u hu hpre htru v' hv'
      obtain ⟨_, hloc3, hg3, hhdr3⟩ := hpre
      have hT_u : DLk u "t" T := by
        unfold DLk; rw [hloc3]; exact (lk_set_ne _ _ (by decide)).trans hT3
      have hn_u : DLk u "n" n1 := by
        unfold DLk; rw [hloc3]; exact (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans hu1_n)
      have hV_u : DLk u "value" V := by
        unfold DLk; rw [hloc3]; exact (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans hu1_V)
      have hkl_u : DLk u "klen" (hdr st1.memory T 0) := by
        unfold DLk; rw [hloc3]; exact (lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _)
      have htail := nlTail_hoare u hT_u hn_u hV_u hkl_u u hu rfl htru v' hv'
      obtain ⟨_, hm_end, hg_end, _, _⟩ := htail
      have hsep_u : Sep u.memory T := sep_congr (hhdr3 0 (by decide) (by decide)) (hhdr3 8 (by decide) (by decide))
        (hhdr3 32 (by decide) (by decide)) (hhdr3 40 (by decide) (by decide)) (hhdr3 48 (by decide) (by decide))
        (hhdr3 80 (by decide) (by decide)) hpost1.sep
      have hl_u := lay_of_sep hsep_u
      have hnc_u : n1.toNat ≤ CAP u.memory T := by
        unfold CAP; rw [hhdr3 80 (by decide) (by decide)]; exact hpost1.nc
      have hhdr_m2 : ∀ j < 88, hdr (nlM2 u.memory T n1 V) T j = hdr u.memory T j := fun j hj => by
        unfold nlM2 hdr
        have h8 : T + BitVec.ofNat 64 j ≠ na (rd u.memory (T + 40#64)) n1 8 := hdrNaNe hl_u hnc_u (o := 8) (by decide) hj
        have h0 : T + BitVec.ofNat 64 j ≠ na (rd u.memory (T + 40#64)) n1 0 := hdrNaNe hl_u hnc_u (o := 0) (by decide) hj
        rw [rd_upd_ne h8, rd_upd_ne h0]
      have hhdr_m4 : ∀ j < 88, hdr (nlM4 u.memory T n1 V (hdr st1.memory T 0)) T j = hdr u.memory T j := fun j hj => by
        unfold nlM4 hdr
        have h24 : T + BitVec.ofNat 64 j ≠ na (rd u.memory (T + 40#64)) n1 24 := hdrNaNe hl_u hnc_u (o := 24) (by decide) hj
        have h16 : T + BitVec.ofNat 64 j ≠ na (rd u.memory (T + 40#64)) n1 16 := hdrNaNe hl_u hnc_u (o := 16) (by decide) hj
        rw [rd_upd_ne h24, rd_upd_ne h16]; exact hhdr_m2 j hj
      have hhdr_m5 : ∀ j < 88, hdr (nlM5 u.memory T n1 V (hdr st1.memory T 0)) T j = hdr u.memory T j := fun j hj => by
        unfold nlM5 hdr
        have h48 : rd (nlM4 u.memory T n1 V (rd st1.memory (T + 0#64))) (T + 48#64) = hdr u.memory T 48 := hhdr_m4 48 (by decide)
        rw [h48]
        have hcnt_le : (nlPos u.memory T n1 V).toNat ≤ CAP u.memory T := by
          unfold nlPos
          have : rd (nlM2 u.memory T n1 V) (T + 24#64) = hdr u.memory T 24 := hhdr_m2 24 (by decide)
          rw [this, hhdr3 24 (by decide) (by decide)]
          have hcnt1 : CNT st1.memory T = CNT s0.memory T := by unfold CNT; rw [hpost1.keep.h24]; rfl
          have hcnt0 : CNT s0.memory T ≤ CAP s0.memory T := hwf.2.choose_spec.1.cnt_le
          have hcap1' : CAP s0.memory T ≤ CAP st1.memory T := hpost1.cap
          unfold CAP CNT at *; rw [hhdr3 80 (by decide) (by decide)]; omega
        have hoa : T + BitVec.ofNat 64 j ≠ hdr u.memory T 48 + nlPos u.memory T n1 V * 8#64 :=
          (oaHdrNe hl_u hcnt_le hj).symm
        rw [rd_upd_ne hoa]; exact hhdr_m4 j hj
      have hhdr_end : ∀ j < 88, j % 8 = 0 → j ≠ 24 → hdr (evaluateHOLFiniteState u nlTail).2.memory T j = hdr st1.memory T j := by
        intro j hj hj8 hne24
        rw [hm_end]; unfold nlMem hdr
        rw [rd_upd_ne (hdrNe hl_u hj (by decide) hne24)]
        exact (hhdr_m5 j hj).trans (hhdr3 j hj hj8)
      have hsep_end : Sep (evaluateHOLFiniteState u nlTail).2.memory T :=
        sep_congr (hhdr_end 0 (by decide) (by decide) (by decide)) (hhdr_end 8 (by decide) (by decide) (by decide))
          (hhdr_end 32 (by decide) (by decide) (by decide)) (hhdr_end 40 (by decide) (by decide) (by decide))
          (hhdr_end 48 (by decide) (by decide) (by decide)) (hhdr_end 80 (by decide) (by decide) (by decide)) hpost1.sep
      have hreg_end : TableRegion (evaluateHOLFiniteState u nlTail).2.memory T = TableRegion st1.memory T :=
        tableRegion_congr (hhdr_end 8 (by decide) (by decide) (by decide)) (hhdr_end 32 (by decide) (by decide) (by decide))
          (hhdr_end 40 (by decide) (by decide) (by decide)) (hhdr_end 48 (by decide) (by decide) (by decide))
          (hhdr_end 80 (by decide) (by decide) (by decide))
      exact ⟨T, H1, rfl, hsep_end, by rw [hhdr_end 8 (by decide) (by decide) (by decide), hstr1]; exact hnnPre.s20,
        by unfold CAP; rw [hhdr_end 80 (by decide) (by decide) (by decide)]; exact le_trans hnnPre.c1 hpost1.cap,
        by unfold CAP; rw [hhdr_end 80 (by decide) (by decide) (by decide)]; exact hpost1.c32,
        by rw [hg_end]; exact hg3, le_trans hP0lo hpost1.hle, hpost1.hend, hpost1.h8,
        fun a ha => hdisj1 a (hreg_end ▸ ha)⟩
  have htr : Tracked (evaluateHOLFiniteState s0 nlBody).1 := by rw [hr, hv]; simp [Tracked]
  have := H s0 hs0 rfl htr v (by rw [hr, hv])
  exact ⟨T, rfl, this⟩

private theorem cmp_true'' {s : State σ} {op} {a b : ExpHOL 64} {w : BitVec 64}
    (hw : ev s (.cmp op a b) = some (.val (.word w))) (hw0 : w ≠ 0) :
    ∃ x y : BitVec 64, ev s a = some (.val (.word x)) ∧ ev s b = some (.val (.word y)) ∧
      wordCmpHOL op x y = true := by
  obtain ⟨x, y, hx, hy, hxy⟩ := ev_cmp_inv hw
  refine ⟨x, y, hx, hy, ?_⟩
  by_cases h : wordCmpHOL op x y
  · exact h
  · simp [h] at hxy; exact absurd hxy hw0

private theorem setLoopBody_cost' : Cost σ guestCtx setLoopBody 0 :=
  cost_dec (cost_seq (cost_ite cost_break cost_skip)
    (cost_seq (cost_assign _ _ _) (cost_ite (cost_assign _ _ _) (cost_assign _ _ _))))

private theorem setLoopBody_step' {m0 : Mem} {T d : BitVec 64} {s : State σ} {n : BitVec 64}
    (hm : s.memory = m0)
    (hnds : s.locals.lookup (nm "nodes") = some (.val (.word (hdr m0 T 40))))
    (hd : s.locals.lookup (nm "d") = some (.val (.word d)))
    (hn : s.locals.lookup (nm "n") = some (.val (.word n)))
    (hr : (evaluateHOLFiniteState s setLoopBody).1 = none ∨
          (evaluateHOLFiniteState s setLoopBody).1 = some .continue) :
    let u := (evaluateHOLFiniteState s setLoopBody).2
    u.memory = m0 ∧
    u.locals.lookup (nm "nodes") = some (.val (.word (hdr m0 T 40))) ∧
    u.locals.lookup (nm "d") = some (.val (.word d)) ∧
    (KIND m0 T n).toNat < d.toNat ∧
    (u.locals.lookup (nm "n") = some (.val (.word (LEFT m0 T n))) ∨
     u.locals.lookup (nm "n") = some (.val (.word (RIGHT m0 T n)))) := by
  have hmw : (evaluateHOLFiniteState s setLoopBody).2.memory = s.memory :=
    mw_preserved (S := []) (fun _ hc => by simp at hc) setLoopBody s (by decide_cbv) rfl
  have hkn : Keeps σ (nm "nodes") setLoopBody := keepsB_sound _ _ (by decide_cbv)
  have hkd : Keeps σ (nm "d") setLoopBody := keepsB_sound _ _ (by decide_cbv)
  have hu_mem : (evaluateHOLFiniteState s setLoopBody).2.memory = m0 := hmw.trans hm
  have hu_nds : (evaluateHOLFiniteState s setLoopBody).2.locals.lookup (nm "nodes") =
      some (.val (.word (hdr m0 T 40))) :=
    (hkn s (by rcases hr with h | h <;> simp [LoopExit, h])).trans hnds
  have hu_d : (evaluateHOLFiniteState s setLoopBody).2.locals.lookup (nm "d") = some (.val (.word d)) :=
    (hkd s (by rcases hr with h | h <;> simp [LoopExit, h])).trans hd
  refine ⟨hu_mem, hu_nds, hu_d, ?_⟩
  unfold setLoopBody at hr ⊢
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.dec (nm "b") _ _ _)] at hr ⊢
  dsimp only at hr ⊢
  classical
  cases hbv : evalHOLExact s.toExact (.load .one (nA "n" 24)) with
  | none => simp only [hbv] at hr; cases hr <;> simp_all
  | some vb =>
      simp only [hbv] at hr ⊢
      obtain ⟨w24, hw24, _, rfl⟩ := ev_load_one hbv
      have hna24 : ev s (nA "n" 24) = some (.val (.word (na (hdr m0 T 40) n 24))) := by
        unfold nA na
        simpa [BitVec.add_assoc] using
          ev_add3 (by rw [ev_lv]; exact hnds) (ev_mul2 (by rw [ev_lv]; exact hn) (ev_cw s 32)) (ev_cw s 24)
      rw [hna24] at hw24; cases hw24
      have hkind : s.memory (na (hdr m0 T 40) n 24) = .word (KIND m0 T n) := by
        rw [hm]; exact mem_word m0 _
      rw [hkind] at hr ⊢
      simp only [shapeEqHOL, shapeOfHOLExact, ↓reduceIte] at hr ⊢
      set s1 := setVarHOLFinite (nm "b") (.val (.word (KIND m0 T n))) s with hs1
      rw [evaluateHOLFiniteState_eq_evaluate_def s1 (.seq _ _)] at hr ⊢
      dsimp only at hr ⊢
      rw [evaluateHOLFiniteState_eq_evaluate_def s1 (.ite _ .break .skip)] at hr ⊢
      dsimp only at hr ⊢
      have hcmp_ev : evalHOLExact s1.toExact (.cmp .notLower (lv (nm "b")) (lv (nm "d"))) =
          some (.val (.word (if wordCmpHOL .notLower (KIND m0 T n) d then 1 else 0))) := by
        have hb1 : s1.locals.lookup (nm "b") = some (.val (.word (KIND m0 T n))) := lk_set_self _ _ _
        have hd1 : s1.locals.lookup (nm "d") = some (.val (.word d)) := (lk_set_ne _ _ (by decide)).trans hd
        exact ev_cmp (by rw [ev_lv]; exact hb1) (by rw [ev_lv]; exact hd1)
      rw [hcmp_ev] at hr ⊢
      by_cases hge : d.toNat ≤ (KIND m0 T n).toNat
      · have hnl : wordCmpHOL .notLower (KIND m0 T n) d = true := by
          simp only [wordCmpHOL, Bool.not_eq_true', decide_eq_false_iff_not, BitVec.lt_def]; omega
        simp only [hnl, ↓reduceIte, show (1 : BitVec 64) ≠ 0 by decide, evaluateHOLFiniteState_break] at hr
        rcases hr with h | h <;> cases h
      · have hlt : (KIND m0 T n).toNat < d.toNat := by omega
        have hnl : wordCmpHOL .notLower (KIND m0 T n) d = false := by
          simp only [wordCmpHOL, Bool.not_eq_false', decide_eq_true_eq, BitVec.lt_def]; exact hlt
        simp only [hnl, Bool.false_eq_true, ↓reduceIte, evaluateHOLFiniteState_skip] at hr ⊢
        refine ⟨hlt, ?_⟩
        rw [evaluateHOLFiniteState_eq_evaluate_def s1 (.seq (.assign .local (nm "p") (lv (nm "n"))) _)] at hr ⊢
        dsimp only at hr ⊢
        have hn1 : s1.locals.lookup (nm "n") = some (.val (.word n)) := (lk_set_ne _ _ (by decide)).trans hn
        rw [evaluateHOLFiniteState_eq_evaluate_def s1 (.assign .local (nm "p") (lv (nm "n")))] at hr ⊢
        dsimp only at hr ⊢
        have hev_n : evalHOLExact s1.toExact (lv (nm "n")) = some (.val (.word n)) := by rw [← ev]; rw [ev_lv]; exact hn1
        rw [hev_n] at hr ⊢
        cases hvp : s1.isValidValueHOLFinite .local (nm "p") (.val (.word n)) with
        | false => simp only [hvp, Bool.false_eq_true, ↓reduceIte] at hr; rcases hr with h | h <;> cases h
        | true =>
            simp only [hvp, ↓reduceIte, setKvarHOLFinite] at hr ⊢
            set s2 := setVarHOLFinite (nm "p") (.val (.word n)) s1 with hs2
            have hnds2 : s2.locals.lookup (nm "nodes") = some (.val (.word (hdr m0 T 40))) :=
              (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans hnds)
            have hn2 : s2.locals.lookup (nm "n") = some (.val (.word n)) := (lk_set_ne _ _ (by decide)).trans hn1
            have hdrop : ∀ (u : State σ) (w : BitVec 64),
                u.locals.lookup (nm "n") = some (.val (.word w)) →
                (u.locals.resVarEq (nm "b", s.locals.lookup (nm "b"))).lookup (nm "n") =
                  some (.val (.word w)) := fun _ _ hu => (lookup_restore (by decide)).trans hu
            rw [evaluateHOLFiniteState_eq_evaluate_def s2 (.ite (bitZ "b") _ _)] at hr ⊢
            dsimp only at hr ⊢
            cases hbz : evalHOLExact s2.toExact (bitZ "b") with
            | none => simp only [hbz] at hr; rcases hr with h | h <;> cases h
            | some vb0 =>
                cases vb0 with
                | val wl0 =>
                    cases wl0 with
                    | word w0 =>
                        simp only [hbz] at hr ⊢
                        by_cases hw0 : w0 = 0
                        · subst hw0
                          simp only [↓reduceIte] at hr ⊢
                          rw [evaluateHOLFiniteState_eq_evaluate_def s2 (.assign .local (nm "n") (.load .one (nA "n" 16)))] at hr ⊢
                          dsimp only at hr ⊢
                          cases hl16 : evalHOLExact s2.toExact (.load .one (nA "n" 16)) with
                          | none => simp only [hl16] at hr; rcases hr with h | h <;> cases h
                          | some v16 =>
                              simp only [hl16] at hr ⊢
                              obtain ⟨w16, hw16, _, rfl⟩ := ev_load_one hl16
                              have hna16 : ev s2 (nA "n" 16) = some (.val (.word (na (hdr m0 T 40) n 16))) := by
                                unfold nA na
                                simpa [BitVec.add_assoc] using
                                  ev_add3 (by rw [ev_lv]; exact hnds2) (ev_mul2 (by rw [ev_lv]; exact hn2) (ev_cw s2 32)) (ev_cw s2 16)
                              rw [hna16] at hw16; cases hw16
                              have hright : s2.memory (na (hdr m0 T 40) n 16) = .word (RIGHT m0 T n) := by
                                change s.memory _ = _; rw [hm]; exact mem_word m0 _
                              rw [hright] at hr ⊢
                              simp only [isValidValueHOLFinite, lookupKvarHOLFinite, hn2, shapeOfHOLExact, shapeEqHOL, ↓reduceIte,
                                setKvarHOLFinite] at hr ⊢
                              exact Or.inr (hdrop _ _ (lk_set_self _ _ _))
                        · simp only [hw0, ↓reduceIte] at hr ⊢
                          rw [evaluateHOLFiniteState_eq_evaluate_def s2 (.assign .local (nm "n") (.load .one (nA "n" 8)))] at hr ⊢
                          dsimp only at hr ⊢
                          cases hl8 : evalHOLExact s2.toExact (.load .one (nA "n" 8)) with
                          | none => simp only [hl8] at hr; rcases hr with h | h <;> cases h
                          | some v8 =>
                              simp only [hl8] at hr ⊢
                              obtain ⟨w8, hw8, _, rfl⟩ := ev_load_one hl8
                              have hna8 : ev s2 (nA "n" 8) = some (.val (.word (na (hdr m0 T 40) n 8))) := by
                                unfold nA na
                                simpa [BitVec.add_assoc] using
                                  ev_add3 (by rw [ev_lv]; exact hnds2) (ev_mul2 (by rw [ev_lv]; exact hn2) (ev_cw s2 32)) (ev_cw s2 8)
                              rw [hna8] at hw8; cases hw8
                              have hleft : s2.memory (na (hdr m0 T 40) n 8) = .word (LEFT m0 T n) := by
                                change s.memory _ = _; rw [hm]; exact mem_word m0 _
                              rw [hleft] at hr ⊢
                              simp only [isValidValueHOLFinite, lookupKvarHOLFinite, hn2, shapeOfHOLExact, shapeEqHOL, ↓reduceIte,
                                setKvarHOLFinite] at hr ⊢
                              exact Or.inl (hdrop _ _ (lk_set_self _ _ _))
                | rStruct _ => simp only [hbz] at hr; rcases hr with h | h <;> cases h
                | nStruct _ => simp only [hbz] at hr; rcases hr with h | h <;> cases h

private theorem setStores_cost' : Cost σ guestCtx setStores 0 := by
  unfold setStores
  exact cost_seq (cost_store _ _) (cost_seq (cost_store _ _) (cost_seq (cost_store _ _)
    (cost_seq (cost_ite (cost_seq (cost_store _ _) (cost_store _ _)) (cost_seq (cost_store _ _) (cost_store _ _)))
      (cost_seq (cost_ite (cost_store _ _) (cost_ite (cost_store _ _) (cost_store _ _))) (cost_return _)))))

/-- Amortized `htab_set` bound under `NewLeafPre`: **`1,833` ticks** (vs `31,459,014` — **`17,162×` drop**!). -/
abbrev bSetAmort : Nat :=
  1 + bFindFast + max (1 + bNewLeafAmort + 0)
    (1 + tinyCopy 60 + max 0 (1 + bFdFast + (bFindFast + (1 + bNewLeafAmort + (1 + bNewInternalAmort + 0)))))

theorem htab_set_amort : CalleeAmort1 σ (nm "htab_set") NewLeafPre bSetAmort := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, T', K', V', rfl, -, -, -, hT', hK', hV'⟩ :=
    Spec.lookupCode_three code_htab_set (by decide) (by decide) (by decide) hl
  intro s0 hs0 ⟨hloc, T, K, V, P0, hvs, hwf, hkl, hP0, hP0lo, hP0hi, hP08, hdisj, hltScr⟩ hg0
  simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvs
  obtain ⟨rfl, rfl, rfl⟩ := hvs
  have hT0 : s0.locals.lookup (nm "t") = some (.val (.word T)) := by rw [hloc]; exact hT'
  have hK0 : s0.locals.lookup (nm "key") = some (.val (.word K)) := by rw [hloc]; exact hK'
  have hV0 : s0.locals.lookup (nm "value") = some (.val (.word V)) := by rw [hloc]; exact hV'
  obtain ⟨hsep, L, hshape, hex⟩ := id hwf
  set m0 := s0.memory
  have hKB_le : (KB m0 T).toNat ≤ 480 := by
    unfold KB
    rw [BitVec.toNat_mul, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (a := 8) (by decide),
      Nat.mod_eq_of_lt (by omega)]
    omega
  suffices H : Amort1 (fun s => s0 = s) setBody bSetAmort from H s0 hs0 rfl hg0
  unfold setBody bSetAmort
  refine amort1_dec fun s1 _ hs1 vk hvk _ => ?_
  subst s1
  have hvk_e : vk = .val (.word (hdr m0 T 0)) := by
    obtain ⟨w, hw, _, rfl⟩ := ev_load_one hvk
    rw [ev_add2 (by rw [ev_lv]; exact hT0) (ev_cw s0 0)] at hw; cases hw
    change ValueHOL.val (m0 _) = _; rw [mem_word m0]; rfl
  subst hvk_e
  refine amort1_dec fun s2 _ hs2 vstr hvstr _ => ?_
  subst s2
  set u0 := setVarHOLFinite (nm "stride") vstr (setVarHOLFinite (nm "klen") (.val (.word (hdr m0 T 0))) s0)
  have hu0_T : u0.locals.lookup (nm "t") = some (.val (.word T)) :=
    (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans hT0)
  have hu0_K : u0.locals.lookup (nm "key") = some (.val (.word K)) :=
    (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans hK0)
  have hu0_V : u0.locals.lookup (nm "value") = some (.val (.word V)) :=
    (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans hV0)
  have hu0_kl : u0.locals.lookup (nm "klen") = some (.val (.word (hdr m0 T 0))) :=
    (lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _)
  -- Step 1: `leaf := htab_find_leaf(t, key)`
  have hFindAm : CalleeAmort1 σ (nm "htab_find_leaf") FindPre bFindFast :=
    fun vs1 bdy1 cl1 rs1 hlk1 => amort1_of_costP_hpEq (find_leaf_cost_fast vs1 bdy1 cl1 rs1 hlk1)
      (fun u _ _ _ => find_leaf_hp_eq vs1 bdy1 cl1 rs1 hlk1 u)
  refine amort1_decCall hFindAm ?_
    ((funSpec_find_leaf_mw guestCtx_code).and ((funSpec_find_gw guestCtx_code).and
      ((Frames.funSpec_dom _).and (funSpec_be _)))) ?_
  · rintro t _ rfl vs1 hvs1 cal1
    rw [evs_cons (by rw [ev_lv]; exact hu0_T) (evs_cons (by rw [ev_lv]; exact hu0_K) evs_nil)] at hvs1
    cases hvs1
    exact ⟨T, K, rfl, tableWF_memOnly s0 (callEntryStateHOLFinite u0 cal1) T rfl rfl rfl hwf, hkl⟩
  · rintro _ _ rfl vs1 _ cal1 v1 st1 ⟨hm1, hgw1, hd1, hbe1⟩ _ _
    set u1 := setVarHOLFinite (nm "leaf") v1 { st1 with locals := u0.locals }
    have hu1_T : u1.locals.lookup (nm "t") = some (.val (.word T)) := (lk_set_ne _ _ (by decide)).trans hu0_T
    have hu1_K : u1.locals.lookup (nm "key") = some (.val (.word K)) := (lk_set_ne _ _ (by decide)).trans hu0_K
    have hu1_V : u1.locals.lookup (nm "value") = some (.val (.word V)) := (lk_set_ne _ _ (by decide)).trans hu0_V
    have hu1_kl : u1.locals.lookup (nm "klen") = some (.val (.word (hdr m0 T 0))) := (lk_set_ne _ _ (by decide)).trans hu0_kl
    refine amort1_dec fun s3 _ hs3 vkeys _ _ => ?_
    subst hs3
    set u2 := setVarHOLFinite (nm "keys") vkeys u1
    have hu2_T : u2.locals.lookup (nm "t") = some (.val (.word T)) := (lk_set_ne _ _ (by decide)).trans hu1_T
    have hu2_K : u2.locals.lookup (nm "key") = some (.val (.word K)) := (lk_set_ne _ _ (by decide)).trans hu1_K
    have hu2_V : u2.locals.lookup (nm "value") = some (.val (.word V)) := (lk_set_ne _ _ (by decide)).trans hu1_V
    have hu2_kl : u2.locals.lookup (nm "klen") = some (.val (.word (hdr m0 T 0))) := (lk_set_ne _ _ (by decide)).trans hu1_kl
    have hu2_hp : u2.globals.lookup hpN = some (.val (.word P0)) := (hgw1 hpN).trans hP0
    -- Step 2: `if leaf == 0 { setA }; setB`
    refine amort1_seq_iteRet ?_ ?_ ?_
    · unfold setA
      refine amort1_decCall (htab_new_leaf_amort (σ := σ)) ?_ (funSpec_true _)
        (fun _ _ _ _ _ _ _ _ _ _ _ => amort1_of_cost_gwFree
          (cost_seq (Bp := 0) (Bq := 0) (cost_store _ _) (cost_return _)) (by decide_cbv))
      rintro u _ ⟨rfl, _⟩ vs2 hvs2 cal2
      rw [evs_cons (by rw [ev_lv]; exact hu2_T) (evs_cons (by rw [ev_lv]; exact hu2_K)
        (evs_cons (by rw [ev_lv]; exact hu2_V) evs_nil))] at hvs2; cases hvs2
      exact ⟨T, K, V, P0, rfl, tableWF_memOnly s0 (callEntryStateHOLFinite u2 cal2) T hm1 hd1.1 hbe1 hwf,
        by change (hdr st1.memory T 0).toNat ≤ _; rw [hm1]; exact hkl,
        hu2_hp, hP0lo, hP0hi, hP08,
        fun a ha => hdisj a (by change TableRegion st1.memory T a at ha; rw [hm1] at ha; exact ha),
        fun a ha => hltScr a (by change TableRegion st1.memory T a at ha; rw [hm1] at ha; exact ha)⟩
    · unfold setA; exact hoare_decCall_ret' (hoare_seq_ret' hoare_ret_ne')
    · unfold setB
      have hMemeqAm : CalleeAmort1 σ (nm "memeq")
          (fun vs _ => ∃ N : BitVec 64, vs[2]? = some (.val (.word N)) ∧ N.toNat ≤ 60) (tinyCopy 60) :=
        fun vs2 bdy2 cl2 rs2 hlk2 => amort1_of_costP_hpEq (memeq_tiny (M := 60) (by decide) vs2 bdy2 cl2 rs2 hlk2)
          (fun u _ _ _ => memeq_hp_eq vs2 bdy2 cl2 rs2 hlk2 u)
      refine amort1_decCall hMemeqAm ?_
        ((funSpec_memeq_mw guestCtx_code).and ((funSpec_memeq_gw guestCtx_code).and
          ((Frames.funSpec_dom _).and (funSpec_be _)))) ?_
      · rintro u _ ⟨rfl, _⟩ vs2 hvs2 _
        obtain ⟨_, r1, rfl, -, hr1⟩ := evs_cons_inv hvs2
        obtain ⟨_, r2, rfl, -, hr2⟩ := evs_cons_inv hr1
        obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
        rw [evs_nil] at hr3; cases hr3
        rw [ev_lv, hu2_kl] at ha3; cases ha3
        exact ⟨hdr m0 T 0, rfl, hkl⟩
      · rintro u _ ⟨rfl, _⟩ vs2 _ cal2 v2 st2 ⟨hm2, hgw2, hd2, hbe2⟩ _ _
        have hm2' : st2.memory = m0 := hm2.trans hm1
        have hhd2' : st2.memaddrs = s0.memaddrs := hd2.1.trans hd1.1
        have hbe2' : st2.be = s0.be := hbe2.trans hbe1
        have hhp2' : st2.globals.lookup hpN = some (.val (.word P0)) := (hgw2 hpN).trans hu2_hp
        set u3 := setVarHOLFinite (nm "eq") v2 { st2 with locals := u2.locals }
        have hu3_T : u3.locals.lookup (nm "t") = some (.val (.word T)) := (lk_set_ne _ _ (by decide)).trans hu2_T
        have hu3_K : u3.locals.lookup (nm "key") = some (.val (.word K)) := (lk_set_ne _ _ (by decide)).trans hu2_K
        have hu3_V : u3.locals.lookup (nm "value") = some (.val (.word V)) := (lk_set_ne _ _ (by decide)).trans hu2_V
        have hu3_kl : u3.locals.lookup (nm "klen") = some (.val (.word (hdr m0 T 0))) := (lk_set_ne _ _ (by decide)).trans hu2_kl
        refine amort1_seq_iteRet ?_ ?_ ?_
        · exact amort1_of_cost_gwFree (cost_seq (Bp := 0) (Bq := 0) (cost_store _ _) (cost_return _)) (by decide_cbv)
        · exact hoare_seq_ret' hoare_ret_ne'
        · unfold setC
          have hFdAm : CalleeAmort1 σ (nm "htab_first_diff") FdPre bFdFast :=
            fun vs3 bdy3 cl3 rs3 hlk3 => amort1_of_costP_hpEq (first_diff_cost_fast vs3 bdy3 cl3 rs3 hlk3)
              (fun u _ _ _ => first_diff_hp_eq vs3 bdy3 cl3 rs3 hlk3 u)
          refine amort1_decCall hFdAm ?_
            ((funSpec_first_diff guestCtx_code).and ((funSpec_first_diff_mw guestCtx_code).and
              ((funSpec_first_diff_gw guestCtx_code).and ((Frames.funSpec_dom _).and (funSpec_be _))))) ?_
          · rintro u' _ ⟨rfl, _⟩ vs3 hvs3 _
            obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs3
            obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
            obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
            rw [evs_nil] at hr3; cases hr3
            rw [ev_lv, hu3_K] at ha1; cases ha1
            rw [ev_lv, hu3_kl] at ha3; cases ha3
            obtain ⟨x2, y2, hx2, hy2, hxy2⟩ := ev_add2_inv ha2
            subst hxy2
            exact ⟨K, _, hdr m0 T 0, rfl, hkl⟩
          · rintro u' _ ⟨rfl, _⟩ vs3 hvs3 cal3 v3 st3 ⟨hfd3, hm3, hgw3, hd3, hbe3⟩ _ hsh3
            obtain ⟨dv, rfl⟩ : ∃ dv, v3 = .val (.word dv) := by
              cases v3 with
              | val wl => cases wl with | word dv => exact ⟨dv, rfl⟩
              | rStruct _ => simp [shapeOfHOLExact, shapeEqHOL] at hsh3
              | nStruct _ => simp [shapeOfHOLExact, shapeEqHOL] at hsh3
            obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs3
            obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
            obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
            rw [evs_nil] at hr3; cases hr3
            rw [ev_lv, hu3_K] at ha1; cases ha1
            rw [ev_lv, hu3_kl] at ha3; cases ha3
            obtain ⟨x2, y2, hx2, hy2, hxy2⟩ := ev_add2_inv ha2
            subst hxy2
            have hfd_post := hfd3 K (x2 + y2) (hdr m0 T 0) rfl (by omega) dv rfl
            have hdv_le : dv.toNat ≤ (KB m0 T).toNat := by
              have hkb_eq : (KB m0 T).toNat = 8 * (hdr m0 T 0).toNat := by
                unfold KB
                rw [BitVec.toNat_mul, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (a := 8) (by decide),
                  Nat.mod_eq_of_lt (by omega)]
                omega
              rw [hkb_eq]
              rcases hfd_post with ⟨hlt, _⟩ | ⟨heq, _⟩ <;> omega
            have hm3' : st3.memory = m0 := hm3.trans hm2'
            have hhd3' : st3.memaddrs = s0.memaddrs := hd3.1.trans hhd2'
            have hbe3' : st3.be = s0.be := hbe3.trans hbe2'
            have hhp3' : st3.globals.lookup hpN = some (.val (.word P0)) := (hgw3 hpN).trans hhp2'
            set u4 := setVarHOLFinite (nm "d") (.val (.word dv)) { st3 with locals := u3.locals }
            have hu4_T : u4.locals.lookup (nm "t") = some (.val (.word T)) := (lk_set_ne _ _ (by decide)).trans hu3_T
            have hu4_K : u4.locals.lookup (nm "key") = some (.val (.word K)) := (lk_set_ne _ _ (by decide)).trans hu3_K
            have hu4_V : u4.locals.lookup (nm "value") = some (.val (.word V)) := (lk_set_ne _ _ (by decide)).trans hu3_V
            have hu4_d : u4.locals.lookup (nm "d") = some (.val (.word dv)) := lk_set_self _ _ _
            refine amort1_dec fun s4 _ hs4 vnds hvnds _ => ?_
            subst hs4
            have hvnds_e : vnds = .val (.word (hdr m0 T 40)) := by
              obtain ⟨w, hw, _, rfl⟩ := ev_load_one hvnds
              rw [ev_add2 (by rw [ev_lv]; exact hu4_T) (ev_cw _ 40)] at hw; cases hw
              change ValueHOL.val (st3.memory _) = _; rw [hm3', mem_word m0]; rfl
            subst hvnds_e
            refine amort1_dec fun s5 _ hs5 vp hvp _ => ?_
            subst hs5
            refine amort1_dec fun s6 _ hs6 vn hvn _ => ?_
            subst hs6
            have hu6_T : (setVarHOLFinite (nm "p") vp (setVarHOLFinite (nm "nodes") (.val (.word (hdr m0 T 40))) u4)).locals.lookup (nm "t") =
                some (.val (.word T)) := (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans hu4_T)
            have hvn_e : vn = .val (.word (hdr m0 T 56)) := by
              obtain ⟨w, hw, _, rfl⟩ := ev_load_one hvn
              rw [ev_add2 (by rw [ev_lv]; exact hu6_T) (ev_cw _ 56)] at hw; cases hw
              change ValueHOL.val (st3.memory _) = _; rw [hm3', mem_word m0]; rfl
            subst hvn_e
            let Iw : State σ → Prop := fun s =>
              s.memory = m0 ∧ s.memaddrs = s0.memaddrs ∧ s.be = s0.be ∧
              s.globals.lookup hpN = some (.val (.word P0)) ∧
              s.locals.lookup (nm "t") = some (.val (.word T)) ∧
              s.locals.lookup (nm "key") = some (.val (.word K)) ∧
              s.locals.lookup (nm "value") = some (.val (.word V)) ∧
              s.locals.lookup (nm "nodes") = some (.val (.word (hdr m0 T 40))) ∧
              s.locals.lookup (nm "d") = some (.val (.word dv)) ∧
              ∃ n : BitVec 64, s.locals.lookup (nm "n") = some (.val (.word n)) ∧ (n = 0 ∨ L n)
            let μw : State σ → Nat := fun s =>
              match s.locals.lookup (nm "n") with
              | some (.val (.word n)) => (KB m0 T).toNat - (KIND m0 T n).toNat
              | _ => 0
            have hmw_sb : ∀ s : State σ, (evaluateHOLFiniteState s setLoopBody).2.memory = s.memory := fun s =>
              mw_preserved (S := []) (fun _ hc => by simp at hc) setLoopBody s (by decide_cbv) rfl
            have hgw_sb : ∀ s : State σ, (evaluateHOLFiniteState s setLoopBody).2.globals.lookup hpN = s.globals.lookup hpN := fun s =>
              gw_preserved (S := []) (g := hpN) (fun _ hc => by simp at hc) setLoopBody s (by decide_cbv) rfl
            have hkt_sb : Keeps σ (nm "t") setLoopBody := keepsB_sound _ _ (by decide_cbv)
            have hkk_sb : Keeps σ (nm "key") setLoopBody := keepsB_sound _ _ (by decide_cbv)
            have hkv_sb : Keeps σ (nm "value") setLoopBody := keepsB_sound _ _ (by decide_cbv)
            have hIw_step : ∀ s, Iw s → CondTrue s setLoopCond →
                ((evaluateHOLFiniteState s setLoopBody).1 = none ∨ (evaluateHOLFiniteState s setLoopBody).1 = some .continue) →
                Iw (evaluateHOLFiniteState s setLoopBody).2 ∧ μw (evaluateHOLFiniteState s setLoopBody).2 < μw s := by
              intro s ⟨hm, hdm, hbm, hhp, hTt, hKt, hVt, hnds, hd', n, hn, hLn⟩ hc hr
              have hn0 : n ≠ 0 := by
                obtain ⟨w, hw, hw0⟩ := hc
                obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true'' hw hw0
                rw [ev_lv, hn] at hx; cases hx; rw [ev_cw] at hy; cases hy
                intro h; subst h; simp [wordCmpHOL] at hxy
              have hL : L n := hLn.resolve_left hn0
              obtain ⟨hm', hnds', hd'', hlt_d, hch⟩ := setLoopBody_step' hm hnds hd' hn hr
              have hne_kb : KIND m0 T n ≠ KB m0 T := fun heq => by rw [heq] at hlt_d; omega
              have hint := hshape.internal n hL hne_kb
              have hkle_n := hshape.kind_le n hL
              have hexit : LoopExit (evaluateHOLFiniteState s setLoopBody).1 := by
                rcases hr with h | h <;> simp [LoopExit, h]
              have hd_pr : (evaluateHOLFiniteState s setLoopBody).2.memaddrs = s0.memaddrs :=
                (memaddrs_preserved s setLoopBody).trans hdm
              have hb_pr : (evaluateHOLFiniteState s setLoopBody).2.be = s0.be :=
                (be_preserved s setLoopBody).trans hbm
              rcases hch with hl' | hr'
              · have hkle_l := hshape.kind_le _ hint.1
                have hlt_l := hint.2.2.2.2.2.1
                exact ⟨⟨hm', hd_pr, hb_pr, (hgw_sb s).trans hhp, (hkt_sb s hexit).trans hTt,
                  (hkk_sb s hexit).trans hKt, (hkv_sb s hexit).trans hVt, hnds', hd'', LEFT m0 T n, hl', Or.inr hint.1⟩,
                  by simp only [μw, hn, hl']; omega⟩
              · have hkle_r := hshape.kind_le _ hint.2.1
                have hlt_r := hint.2.2.2.2.2.2
                exact ⟨⟨hm', hd_pr, hb_pr, (hgw_sb s).trans hhp, (hkt_sb s hexit).trans hTt,
                  (hkk_sb s hexit).trans hKt, (hkv_sb s hexit).trans hVt, hnds', hd'', RIGHT m0 T n, hr', Or.inr hint.2.1⟩,
                  by simp only [μw, hn, hr']; omega⟩
            refine Amort1.pre (P := Iw) ?_ (fun t _ ht => by
              subst ht
              refine ⟨hm3', hhd3', hbe3', hhp3',
                (lk_set_ne _ _ (by decide)).trans hu6_T,
                (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans hu4_K)),
                (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans hu4_V)),
                (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _)),
                (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans hu4_d)),
                hdr m0 T 56, lk_set_self _ _ _, ?_⟩
              by_cases hr0 : hdr m0 T 56 = 0
              · exact Or.inl hr0
              · exact Or.inr (hshape.root_live hr0).1)
            refine amort1_seq (R := fun t =>
                t.memory = m0 ∧ t.memaddrs = s0.memaddrs ∧ t.be = s0.be ∧
                t.globals.lookup hpN = some (.val (.word P0)) ∧
                t.locals.lookup (nm "t") = some (.val (.word T)) ∧
                t.locals.lookup (nm "key") = some (.val (.word K)) ∧
                t.locals.lookup (nm "value") = some (.val (.word V))) ?_ ?_ ?_
            · unfold bFindFast
              refine amort1_while (I := Iw) μw 480 (fun _ h => h) (fun _ => rfl)
                (amort1_of_cost_gwFree setLoopBody_cost' (by decide_cbv)) ?_ ?_ ?_
              · intro s _ ⟨hI, hc⟩ _ hr; exact (hIw_step s hI hc hr).1
              · intro s _ ⟨_, _, _, _, _, _, _, _, _, n, hn, _⟩ _; simp only [μw, hn]; have := hKB_le; omega
              · intro k s _ ⟨hI, hc, hk⟩ _ hr; have := (hIw_step s hI hc hr).2; omega
            · refine hoare_while (I := Iw) (fun _ h => h) ?_
                (fun s _ hI _ _ => ⟨hI.1, hI.2.1, hI.2.2.1, hI.2.2.2.1, hI.2.2.2.2.1, hI.2.2.2.2.2.1, hI.2.2.2.2.2.2.1⟩)
              intro s _ ⟨hI, hc⟩ _
              refine ⟨fun h => (hIw_step s hI hc (Or.inl h)).1, fun h => (hIw_step s hI hc (Or.inr h)).1,
                fun h _ => ?_, fun _ h hn => by rw [h] at hn; cases hn⟩
              have hI' : Iw s := hI
              refine ⟨(hmw_sb s).trans hI'.1, (memaddrs_preserved s setLoopBody).trans hI'.2.1,
                (be_preserved s setLoopBody).trans hI'.2.2.1, (hgw_sb s).trans hI'.2.2.2.1,
                (hkt_sb s (by rw [h]; simp [LoopExit])).trans hI'.2.2.2.2.1,
                (hkk_sb s (by rw [h]; simp [LoopExit])).trans hI'.2.2.2.2.2.1,
                (hkv_sb s (by rw [h]; simp [LoopExit])).trans hI'.2.2.2.2.2.2.1⟩
            · unfold setSplice
              refine amort1_decCall (htab_new_leaf_amort (σ := σ)) ?_ funSpec_new_leaf_grow' ?_
              · intro s _ ⟨hm, hdm, hbm, hhp, hTt, hKt, hVt⟩ vs4 hvs4 cal4
                rw [evs_cons (by rw [ev_lv]; exact hTt) (evs_cons (by rw [ev_lv]; exact hKt)
                  (evs_cons (by rw [ev_lv]; exact hVt) evs_nil))] at hvs4; cases hvs4
                exact ⟨T, K, V, P0, rfl, tableWF_memOnly s0 (callEntryStateHOLFinite s cal4) T hm hdm hbm hwf,
                  by change (hdr s.memory T 0).toNat ≤ _; rw [hm]; exact hkl,
                  hhp, hP0lo, hP0hi, hP08,
                  fun a ha => hdisj a (by change TableRegion s.memory T a at ha; rw [hm] at ha; exact ha),
                  fun a ha => hltScr a (by change TableRegion s.memory T a at ha; rw [hm] at ha; exact ha)⟩
              · intro s _ ⟨hm, hdm, hbm, hhp, hTt, hKt, hVt⟩ vs4 hvs4 cal4 v4 st4 hRet4 _ _
                rw [evs_cons (by rw [ev_lv]; exact hTt) (evs_cons (by rw [ev_lv]; exact hKt)
                  (evs_cons (by rw [ev_lv]; exact hVt) evs_nil))] at hvs4; cases hvs4
                have hnl_pre : NewLeafPre [.val (.word T), .val (.word K), .val (.word V)]
                    (callEntryStateHOLFinite s cal4) :=
                  ⟨T, K, V, P0, rfl, tableWF_memOnly s0 (callEntryStateHOLFinite s cal4) T hm hdm hbm hwf,
                    by change (hdr s.memory T 0).toNat ≤ _; rw [hm]; exact hkl,
                    hhp, hP0lo, hP0hi, hP08,
                    fun a ha => hdisj a (by change TableRegion s.memory T a at ha; rw [hm] at ha; exact ha),
                    fun a ha => hltScr a (by change TableRegion s.memory T a at ha; rw [hm] at ha; exact ha)⟩
                obtain ⟨T'', hT'', hGrow4⟩ := hRet4 hnl_pre v4 rfl
                simp only [List.head?_cons, Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hT''
                subst hT''
                set u5 := setVarHOLFinite (nm "nl") v4 { st4 with locals := s.locals }
                have hu5_T : u5.locals.lookup (nm "t") = some (.val (.word T)) := (lk_set_ne _ _ (by decide)).trans hTt
                refine amort1_decCall (htab_new_internal_amort (σ := σ)) ?_ (funSpec_true _)
                  (fun _ _ _ _ _ _ _ _ _ _ _ => amort1_of_cost_gwFree
                    (cost_seq (Bp := 0) (Bq := 0) (cost_assign _ _ _) setStores_cost') (by unfold setStores; decide_cbv))
                rintro u' _ rfl vs5 hvs5 _
                obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs5
                obtain ⟨a2, r2, rfl, -, hr2⟩ := evs_cons_inv hr1
                rw [evs_nil] at hr2; cases hr2
                rw [ev_lv, hu5_T] at ha1; cases ha1
                obtain ⟨T3, P3, hT3', hGrowRest⟩ := hGrow4
                simp only [List.head?_cons, Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hT3'
                subst hT3'
                exact ⟨T, P3, rfl, hGrowRest⟩

#eval ("bGrowAmort", bGrowAmort)
#eval ("bNewLeafAmort", bNewLeafAmort)
#eval ("bSetAmort", bSetAmort)

#print axioms htab_set_amort
#print axioms htab_del_amort1
#print axioms sk_make_amort1
#print axioms htab_item_amort1

end InitECandidate.Solver.Tight2
