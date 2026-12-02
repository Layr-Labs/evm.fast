import InitECandidate.Solver.KeyF.Facts

/-!
# Counted loops over bounded facts

`loop_gen`: a `while` loop with an invariant `I`, a body priced and specified (`QF`: normal completion establishes the
body's out-facts; never `break` / `continue`) from facts `Lb` implied by `I` and the condition, and a measure that each
normal body completion decreases. The four loop shapes of `costF` (`i <+ n`, `i <+ x`, `x >=+ i`, `0 <+ i` counting down)
instantiate it.
-/

set_option autoImplicit false

namespace InitECandidate.Solver.KeyF
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.KeyL (Fact Fact.e Fact.vars matchF matchF_eq)

variable {σ : Type}

/-- The post of a priced statement: normal completion gives the out-facts; never `break` or `continue`. -/
def QF (L' : List BFact) : Option (PanSemResultExact 64) → PanSemStateFiniteExact 64 σ → Prop :=
  fun r t => (r = none → FL t L') ∧ r ≠ some .break ∧ r ≠ some .continue

theorem loop_gen {c : ExpHOL 64} {body : ProgHOL 64} {I : PanSemStateFiniteExact 64 σ → Prop}
    {Lb Lb' Lo : List BFact} {Bb M : Nat} (μ : PanSemStateFiniteExact 64 σ → Nat)
    (hclk : ∀ s, I s → I (decClockHOLFinite s)) (hμ : ∀ s, μ (decClockHOLFinite s) = μ s)
    (hb : Inv.CostP σ guestCtx (fun s => FL s Lb) body Bb)
    (hbh : Hoare σ guestCtx (fun s => FL s Lb) body (QF Lb'))
    (hpre : ∀ s, I s → CondTrue s c → FL s Lb)
    (hstep : ∀ s, I s → CondTrue s c → (evaluateHOLFiniteState s body).1 = none →
      I (evaluateHOLFiniteState s body).2 ∧ μ (evaluateHOLFiniteState s body).2 < μ s)
    (hM : ∀ s, I s → CondTrue s c → μ s ≤ M) (hout : ∀ s, I s → FL s Lo) :
    Inv.CostP σ guestCtx I (.while c body) ((M + 1) * (Bb + 1)) ∧
      Hoare σ guestCtx I (.while c body) (QF Lo) := by
  have hinv : Hoare σ guestCtx (fun s => I s ∧ CondTrue s c) body
      (fun r t => r = none ∨ r = some .continue → I t) := by
    intro s hs ⟨hI, hc⟩ ht hr
    rcases hr with hr | hr
    · exact (hstep s hI hc hr).1
    · exact absurd hr (hbh s hs (hpre s hI hc) ht).2.2
  have hdec : ∀ k, Hoare σ guestCtx (fun s => I s ∧ CondTrue s c ∧ μ s = k) body
      (fun r t => r = none ∨ r = some .continue → μ t < k) := by
    intro k s hs ⟨hI, hc, hk⟩ ht hr
    rcases hr with hr | hr
    · rw [← hk]; exact (hstep s hI hc hr).2
    · exact absurd hr (hbh s hs (hpre s hI hc) ht).2.2
  refine ⟨Inv.costP_while μ M hclk hμ (Inv.CostP.pre hb (fun s _ h => hpre s h.1 h.2)) hinv
    (fun s _ hI hc => hM s hI hc) hdec, ?_⟩
  refine hoare_while hclk ?_ ?_
  · intro s hs ⟨hI, hc⟩ ht
    have hq := hbh s hs (hpre s hI hc) ht
    refine ⟨fun hn => (hstep s hI hc hn).1, fun hcn => absurd hcn hq.2.2, fun hbr => absurd hbr hq.2.1, ?_⟩
    intro v hv
    rw [hv]
    exact And.intro (fun hn => by cases hn) (And.intro (by simp) (by simp))
  · intro s _ hI _
    exact And.intro (fun _ => hout s hI) (And.intro (by simp) (by simp))

theorem fl_keepK {s t : PanSemStateFiniteExact 64 σ} {L : List BFact} {a : ProgHOL 64}
    (h : FL s (keepF L a)) (hk : ∀ x, keepsB x a = true → t.locals.lookup x = s.locals.lookup x) :
    FL t (keepF L a) := by
  intro f hf
  have hf' := hf
  simp only [keepF, List.mem_filter] at hf'
  exact fact_congr (fun x hx => hk x (List.all_eq_true.mp hf'.2 x hx)) (h f hf)

theorem keep_of_mem {L : List BFact} {a : ProgHOL 64} {x : MlS} {b : Nat} (h : (Fact.v x, b) ∈ keepF L a) :
    keepsB x a = true := by
  simp only [keepF, List.mem_filter] at h
  have := List.all_eq_true.mp h.2 x (by simp [Fact.vars])
  exact this

theorem wl_word {s : PanSemStateFiniteExact 64 σ} {x : MlS} {w : BitVec 64}
    (h : ev s (.var .local x) = some (.val (.word w))) : wl s x = w :=
  wl_of (show s.locals.lookup x = _ from h)

theorem fok_v {s : PanSemStateFiniteExact 64 σ} {x : MlS} {b : Nat} {w : BitVec 64}
    (h : FOK s (Fact.v x, b)) (hw : ev s (.var .local x) = some (.val (.word w))) : w.toNat ≤ b := by
  obtain ⟨w', hw', hle⟩ := h _ hw
  simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hw'
  subst hw'
  exact hle

theorem fok_of_word {s : PanSemStateFiniteExact 64 σ} {x : MlS} {b : Nat} {w : BitVec 64}
    (hw : ev s (.var .local x) = some (.val (.word w))) (hle : w.toNat ≤ b) : FOK s (Fact.v x, b) := by
  intro v hv
  rw [show ev s (Fact.v x).e = ev s (.var .local x) from rfl, hw] at hv
  cases hv
  exact ⟨w, rfl, hle⟩

/-! ## The four shapes -/

theorem loop_upC {body : ProgHOL 64} {i : MlS} {n : BitVec 64} {L Lb' : List BFact} {Bb : Nat}
    (hn : n.toNat ≤ 2 ^ 20) (hst : stepsB i true body = true)
    (hb : Inv.CostP σ guestCtx (fun s => FL s ((Fact.v i, n.toNat - 1) :: keepF L body)) body Bb)
    (hbh : Hoare σ guestCtx (fun s => FL s ((Fact.v i, n.toNat - 1) :: keepF L body)) body (QF Lb')) :
    Inv.CostP σ guestCtx (fun s => FL s (keepF L body)) (.while (.cmp .lower (.var .local i) (.const n)) body)
        ((n.toNat + 1) * (Bb + 1)) ∧
      Hoare σ guestCtx (fun s => FL s (keepF L body)) (.while (.cmp .lower (.var .local i) (.const n)) body)
        (QF (keepF L body)) := by
  have hcond : ∀ s : PanSemStateFiniteExact 64 σ, CondTrue s (.cmp .lower (.var .local i) (.const n)) →
      ∃ a : BitVec 64, ev s (.var .local i) = some (.val (.word a)) ∧ a.toNat < n.toNat := by
    intro s ⟨w, hw, hw0⟩
    obtain ⟨a, b, ha, hb, hab⟩ := cmp_true hw hw0
    cases hb
    simp only [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, decide_eq_true_eq, BitVec.lt_def] at hab
    exact ⟨a, ha, hab⟩
  refine loop_gen (fun s => n.toNat - (wl s i).toNat) (fun s h => fl_congr (s := s) (t := decClockHOLFinite s) (fun _ => rfl) h) (fun _ => rfl)
    hb hbh ?_ ?_ ?_ (fun _ h => h)
  · intro s hI hc
    obtain ⟨a, ha, hlt⟩ := hcond s hc
    intro f hf
    simp only [List.mem_cons] at hf
    rcases hf with rfl | hf
    · exact fok_of_word ha (by omega)
    · exact hI f hf
  · intro s hI hc hnone
    obtain ⟨a, ha, hlt⟩ := hcond s hc
    refine ⟨fl_keepK hI (fun x hx => keepsB_sound (σ := σ) x body hx s (Or.inl hnone)), ?_⟩
    have hs := stepsB_sound (σ := σ) i true body hst s a ha (Or.inl hnone)
    simp only [stepFun, if_true] at hs
    rw [wl_of hs, wl_word ha]
    have : (a + 1).toNat = a.toNat + 1 := by
      rw [BitVec.toNat_add]; simp; omega
    omega
  · intro s _ _; omega

theorem loop_upLt {body : ProgHOL 64} {i x : MlS} {L Lb' : List BFact} {Bb bx : Nat}
    (hx : (Fact.v x, bx) ∈ keepF L body) (hbx : bx ≤ 2 ^ 20) (hst : stepsB i true body = true)
    (hb : Inv.CostP σ guestCtx (fun s => FL s ((Fact.v i, bx - 1) :: keepF L body)) body Bb)
    (hbh : Hoare σ guestCtx (fun s => FL s ((Fact.v i, bx - 1) :: keepF L body)) body (QF Lb')) :
    Inv.CostP σ guestCtx (fun s => FL s (keepF L body))
        (.while (.cmp .lower (.var .local i) (.var .local x)) body) ((bx + 1) * (Bb + 1)) ∧
      Hoare σ guestCtx (fun s => FL s (keepF L body))
        (.while (.cmp .lower (.var .local i) (.var .local x)) body) (QF (keepF L body)) := by
  have hcond : ∀ s : PanSemStateFiniteExact 64 σ, FL s (keepF L body) →
      CondTrue s (.cmp .lower (.var .local i) (.var .local x)) →
      ∃ a b : BitVec 64, ev s (.var .local i) = some (.val (.word a)) ∧
        ev s (.var .local x) = some (.val (.word b)) ∧ a.toNat < b.toNat ∧ b.toNat ≤ bx := by
    intro s hI ⟨w, hw, hw0⟩
    obtain ⟨a, b, ha, hb, hab⟩ := cmp_true hw hw0
    simp only [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, decide_eq_true_eq, BitVec.lt_def] at hab
    exact ⟨a, b, ha, hb, hab, fok_v (hI _ hx) hb⟩
  have hkx := keep_of_mem hx
  refine loop_gen (fun s => (wl s x).toNat - (wl s i).toNat) (fun s h => fl_congr (s := s) (t := decClockHOLFinite s) (fun _ => rfl) h) (fun _ => rfl)
    hb hbh ?_ ?_ ?_ (fun _ h => h)
  · intro s hI hc
    obtain ⟨a, b, ha, hb, hlt, hle⟩ := hcond s hI hc
    intro f hf
    simp only [List.mem_cons] at hf
    rcases hf with rfl | hf
    · exact fok_of_word ha (by omega)
    · exact hI f hf
  · intro s hI hc hnone
    obtain ⟨a, b, ha, hb, hlt, hle⟩ := hcond s hI hc
    refine ⟨fl_keepK hI (fun z hz => keepsB_sound (σ := σ) z body hz s (Or.inl hnone)), ?_⟩
    have hs := stepsB_sound (σ := σ) i true body hst s a ha (Or.inl hnone)
    simp only [stepFun, if_true] at hs
    have hxk : (evaluateHOLFiniteState s body).2.locals.lookup x = s.locals.lookup x :=
      keepsB_sound (σ := σ) x body hkx s (Or.inl hnone)
    have hb' : (evaluateHOLFiniteState s body).2.locals.lookup x = some (.val (.word b)) := by
      rw [hxk]; exact hb
    rw [wl_of hs, wl_word ha, wl_of hb', wl_word hb]
    have : (a + 1).toNat = a.toNat + 1 := by
      rw [BitVec.toNat_add]; simp; omega
    omega
  · intro s hI hc
    obtain ⟨a, b, ha, hb, hlt, hle⟩ := hcond s hI hc
    rw [wl_word hb]
    omega

theorem loop_upLe {body : ProgHOL 64} {i x : MlS} {L Lb' : List BFact} {Bb bx : Nat}
    (hx : (Fact.v x, bx) ∈ keepF L body) (hbx : bx ≤ 2 ^ 20) (hst : stepsB i true body = true)
    (hb : Inv.CostP σ guestCtx (fun s => FL s ((Fact.v i, bx) :: keepF L body)) body Bb)
    (hbh : Hoare σ guestCtx (fun s => FL s ((Fact.v i, bx) :: keepF L body)) body (QF Lb')) :
    Inv.CostP σ guestCtx (fun s => FL s (keepF L body))
        (.while (.cmp .notLower (.var .local x) (.var .local i)) body) ((bx + 1 + 1) * (Bb + 1)) ∧
      Hoare σ guestCtx (fun s => FL s (keepF L body))
        (.while (.cmp .notLower (.var .local x) (.var .local i)) body) (QF (keepF L body)) := by
  have hcond : ∀ s : PanSemStateFiniteExact 64 σ, FL s (keepF L body) →
      CondTrue s (.cmp .notLower (.var .local x) (.var .local i)) →
      ∃ a b : BitVec 64, ev s (.var .local i) = some (.val (.word a)) ∧
        ev s (.var .local x) = some (.val (.word b)) ∧ a.toNat ≤ b.toNat ∧ b.toNat ≤ bx := by
    intro s hI ⟨w, hw, hw0⟩
    obtain ⟨b, a, hb, ha, hab⟩ := cmp_true hw hw0
    simp only [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, Bool.not_eq_true', decide_eq_false_iff_not,
      BitVec.lt_def] at hab
    exact ⟨a, b, ha, hb, by omega, fok_v (hI _ hx) hb⟩
  have hkx := keep_of_mem hx
  refine loop_gen (fun s => (wl s x).toNat + 1 - (wl s i).toNat) (fun s h => fl_congr (s := s) (t := decClockHOLFinite s) (fun _ => rfl) h)
    (fun _ => rfl) hb hbh ?_ ?_ ?_ (fun _ h => h)
  · intro s hI hc
    obtain ⟨a, b, ha, hb, hlt, hle⟩ := hcond s hI hc
    intro f hf
    simp only [List.mem_cons] at hf
    rcases hf with rfl | hf
    · exact fok_of_word ha (by omega)
    · exact hI f hf
  · intro s hI hc hnone
    obtain ⟨a, b, ha, hb, hlt, hle⟩ := hcond s hI hc
    refine ⟨fl_keepK hI (fun z hz => keepsB_sound (σ := σ) z body hz s (Or.inl hnone)), ?_⟩
    have hs := stepsB_sound (σ := σ) i true body hst s a ha (Or.inl hnone)
    simp only [stepFun, if_true] at hs
    have hxk : (evaluateHOLFiniteState s body).2.locals.lookup x = s.locals.lookup x :=
      keepsB_sound (σ := σ) x body hkx s (Or.inl hnone)
    have hb' : (evaluateHOLFiniteState s body).2.locals.lookup x = some (.val (.word b)) := by
      rw [hxk]; exact hb
    rw [wl_of hs, wl_word ha, wl_of hb', wl_word hb]
    have : (a + 1).toNat = a.toNat + 1 := by
      rw [BitVec.toNat_add]; simp; omega
    omega
  · intro s hI hc
    obtain ⟨a, b, ha, hb, hlt, hle⟩ := hcond s hI hc
    rw [wl_word hb]
    omega

theorem loop_down {body : ProgHOL 64} {i : MlS} {L Lb' : List BFact} {Bb bi : Nat}
    (hbi : bi ≤ 2 ^ 20) (hst : stepsB i false body = true)
    (hb : Inv.CostP σ guestCtx (fun s => FL s ((Fact.v i, bi) :: keepF L body)) body Bb)
    (hbh : Hoare σ guestCtx (fun s => FL s ((Fact.v i, bi) :: keepF L body)) body (QF Lb')) :
    Inv.CostP σ guestCtx (fun s => FL s ((Fact.v i, bi) :: keepF L body))
        (.while (.cmp .lower (.const 0) (.var .local i)) body) ((bi + 1) * (Bb + 1)) ∧
      Hoare σ guestCtx (fun s => FL s ((Fact.v i, bi) :: keepF L body))
        (.while (.cmp .lower (.const 0) (.var .local i)) body) (QF ((Fact.v i, bi) :: keepF L body)) := by
  have hcond : ∀ s : PanSemStateFiniteExact 64 σ, FL s ((Fact.v i, bi) :: keepF L body) →
      CondTrue s (.cmp .lower (.const 0) (.var .local i)) →
      ∃ a : BitVec 64, ev s (.var .local i) = some (.val (.word a)) ∧ 0 < a.toNat ∧ a.toNat ≤ bi := by
    intro s hI ⟨w, hw, hw0⟩
    obtain ⟨z, a, hz, ha, hab⟩ := cmp_true hw hw0
    cases hz
    simp only [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, decide_eq_true_eq, BitVec.lt_def] at hab
    exact ⟨a, ha, by simpa using hab, fok_v (hI _ (by simp)) ha⟩
  refine loop_gen (fun s => (wl s i).toNat) (fun s h => fl_congr (s := s) (t := decClockHOLFinite s) (fun _ => rfl) h) (fun _ => rfl)
    hb hbh (fun s h _ => h) ?_ ?_ (fun _ h => h)
  · intro s hI hc hnone
    obtain ⟨a, ha, hpos, hle⟩ := hcond s hI hc
    have hs := stepsB_sound (σ := σ) i false body hst s a ha (Or.inl hnone)
    simp only [stepFun, Bool.false_eq_true, if_false] at hs
    have hsub : (a - 1).toNat = a.toNat - 1 := by
      rw [BitVec.toNat_sub]; simp; omega
    refine ⟨?_, ?_⟩
    · intro f hf
      simp only [List.mem_cons] at hf
      rcases hf with rfl | hf
      · exact fok_of_word (show ev _ (.var .local i) = _ from hs) (by omega)
      · exact fl_keepK (fun g hg => hI g (List.mem_cons_of_mem _ hg))
          (fun z hz => keepsB_sound (σ := σ) z body hz s (Or.inl hnone)) f hf
    · rw [wl_of hs, wl_word ha]
      omega
  · intro s hI hc
    obtain ⟨a, ha, hpos, hle⟩ := hcond s hI hc
    rw [wl_word ha]
    exact hle

theorem loop_upSub {body : ProgHOL 64} {i x : MlS} {L Lb' : List BFact} {Bb b : Nat}
    (hb : b ≤ 2 ^ 20) (hkx : keepsB x body = true) (hst : stepsB i true body = true)
    (hbody : Inv.CostP σ guestCtx (fun s => FL s ((Fact.d x i, b) :: keepF L body)) body Bb)
    (hbh : Hoare σ guestCtx (fun s => FL s ((Fact.d x i, b) :: keepF L body)) body (QF Lb')) :
    Inv.CostP σ guestCtx (fun s => FL s ((Fact.d x i, b) :: keepF L body))
        (.while (.cmp .lower (.var .local i) (.op .sub [.var .local x, .var .local i])) body)
        ((b + 1) * (Bb + 1)) ∧
      Hoare σ guestCtx (fun s => FL s ((Fact.d x i, b) :: keepF L body))
        (.while (.cmp .lower (.var .local i) (.op .sub [.var .local x, .var .local i])) body)
        (QF ((Fact.d x i, b) :: keepF L body)) := by
  have hcond : ∀ s : PanSemStateFiniteExact 64 σ, FL s ((Fact.d x i, b) :: keepF L body) →
      CondTrue s (.cmp .lower (.var .local i) (.op .sub [.var .local x, .var .local i])) →
      ∃ a p : BitVec 64, ev s (.var .local i) = some (.val (.word a)) ∧
        ev s (.var .local x) = some (.val (.word p)) ∧ a.toNat < (p - a).toNat ∧ (p - a).toNat ≤ b := by
    intro s hI ⟨w, hw, hw0⟩
    obtain ⟨a, d, ha, hd, hab⟩ := cmp_true hw hw0
    simp only [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, decide_eq_true_eq, BitVec.lt_def] at hab
    obtain ⟨p, q, hp, hq, hdq⟩ := InitECandidate.Solver.Spec.Inv.ev_sub2_inv (s := s) hd
    rw [ha] at hq
    simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hq
    subst hq
    simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hdq
    subst hdq
    obtain ⟨w', hw', hle⟩ := hI _ (List.mem_cons_self ..) _ hd
    simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hw'
    subst hw'
    exact ⟨a, p, ha, hp, hab, hle⟩
  refine loop_gen (fun s => (wl s x - wl s i).toNat)
    (fun s h => fl_congr (s := s) (t := decClockHOLFinite s) (fun _ => rfl) h) (fun _ => rfl)
    hbody hbh (fun s h _ => h) ?_ ?_ (fun _ h => h)
  · intro s hI hc hnone
    obtain ⟨a, p, ha, hp, hlt, hle⟩ := hcond s hI hc
    have hs := stepsB_sound (σ := σ) i true body hst s a ha (Or.inl hnone)
    simp only [stepFun, if_true] at hs
    have hxk : (evaluateHOLFiniteState s body).2.locals.lookup x = s.locals.lookup x :=
      keepsB_sound (σ := σ) x body hkx s (Or.inl hnone)
    have hp' : (evaluateHOLFiniteState s body).2.locals.lookup x = some (.val (.word p)) := by
      rw [hxk]; exact hp
    have hdec : (p - (a + 1)).toNat = (p - a).toNat - 1 := by
      have : p - (a + 1) = (p - a) - 1 := by bv_omega
      rw [this]
      generalize hd : p - a = d at hlt ⊢
      have h1 : 1 ≤ d.toNat := by omega
      rw [BitVec.toNat_sub]
      have : (1 : BitVec 64).toNat = 1 := rfl
      rw [this]
      omega
    refine ⟨?_, ?_⟩
    · intro f hf
      simp only [List.mem_cons] at hf
      rcases hf with rfl | hf
      · intro w hw
        obtain ⟨p', q', hp2, hq2, rfl⟩ := InitECandidate.Solver.Spec.Inv.ev_sub2_inv hw
        change (evaluateHOLFiniteState s body).2.locals.lookup x = _ at hp2
        change (evaluateHOLFiniteState s body).2.locals.lookup i = _ at hq2
        rw [hp'] at hp2; rw [hs] at hq2
        cases hp2; cases hq2
        refine ⟨_, rfl, ?_⟩
        show (p - (a + 1)).toNat ≤ b
        rw [hdec]; omega
      · exact fl_keepK (fun g hg => hI g (List.mem_cons_of_mem _ hg))
          (fun z hz => keepsB_sound (σ := σ) z body hz s (Or.inl hnone)) f hf
    · rw [wl_of hs, wl_of hp', wl_word ha, wl_word hp]
      omega
  · intro s hI hc
    obtain ⟨a, p, ha, hp, hlt, hle⟩ := hcond s hI hc
    rw [wl_word ha, wl_word hp]
    exact hle

end InitECandidate.Solver.KeyF
