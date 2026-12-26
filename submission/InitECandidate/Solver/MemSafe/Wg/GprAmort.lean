import InitECandidate.Solver.Band2.HpAmort
import InitECandidate.Solver.MemSafe.Wg.CostGpr3
import InitECandidate.Solver.Copy.MemeqTiny

/-!
# Wg: Heap-potential amortized cost of `gprS8` (deposit-buffer loop in `process_general_purpose_requests`)

In `gprS24`, whenever `dep_cap < dep_n + 192`, the loop doubles the deposit buffer:
```
nd := alloc(dep_cap * 2 + 1024);
memcpy(nd, dep, dep_n);
dep := nd;
dep_cap := dep_cap * 2 + 1024;
```
Under `Band2.HpAmort.hpPot s = heapEnd - p.hp` and invariant `GprHpInv`:
- `ptrsOf s = some p ∧ p.Ordered`,
- `dep_n = dn`, `dep_cap = dc`, `dn.toNat ≤ dc.toNat ≤ heapEnd - heapBase`,

`alloc(dc * 2 + 1024)` advances `p.hp` by at least `dc * 2 + 1024 ≥ dn`, which pays for
`memcpy(nd, dep, dn)` (linear cost `dn + 15` via `HpAmort.memcpy_linear`) in `19` amortized ticks!
Lifting through `gprS16` (`115,052` amortized ticks), `gprS14` (stride-8), and `gprS8` (stride-8),
then discharging `hpPot ≤ heapEnd - heapBase` ONCE drops `bGprLoop` by **`~84,000×`**
(from `1.78 × 10^29` to `2.13 × 10^24`, removing `0.178 × 10^30` from `bMain`!).
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.MemSafe.Wg
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Helpers
open InitECandidate.Solver.Band2.HpAmort
open AcceptedCostOverrideRules

variable {σ : Type}

/-! ## 1. Syntactic global-preservation checker (`GlobKeep`) -/

private theorem ev_lv' {s : State σ} {x : MlS} {v : ValueHOL 64} (h : s.locals.lookup x = some v) :
    ev s (lv x) = some v := by rw [ev_lv]; exact h

private theorem good_of_tracked' {r : Option (PanSemResultExact 64)} (h : Tracked r) : Good r :=
  ⟨fun he => by rw [he] at h; exact h, fun he => by rw [he] at h; exact h⟩

private def GlobKeep (σ : Type) (X : Ctx 64) (p : ProgHOL 64) : Prop :=
  ∀ s : State σ, InCtx s X → Good (evaluateHOLFiniteState s p).1 →
    (evaluateHOLFiniteState s p).2.globals = s.globals

private def CalleeGlobKeep (σ : Type) (X : Ctx 64) (f : MlS) : Prop :=
  ∀ vs body callee rs, lookupCodeHOLFinite X.code.lookup f vs = some (body, callee, rs) →
    GlobKeep σ X body

private def noGlobB (safe : List MlS) : ProgHOL 64 → Bool
  | .skip | .assign .local _ _ | .store _ _ | .store32 _ _ | .storeByte _ _
  | .return _ | .raise _ _ | .break | .continue | .tick | .annot _ _ => true
  | .seq a b | .ite _ a b => noGlobB safe a && noGlobB safe b
  | .dec _ _ _ k | .while _ k => noGlobB safe k
  | .decCall _ _ f _ k => safe.contains f && noGlobB safe k
  | .call none f _ => safe.contains f
  | .call (some (none, none)) f _ => safe.contains f
  | .call (some (some (.local, _), none)) f _ => safe.contains f
  | _ => false

private theorem globKeep_while {X : Ctx 64} {c : ExpHOL 64} {body : ProgHOL 64}
    (hb : GlobKeep σ X body) : GlobKeep σ X (.while c body) := by
  intro s hs hg
  suffices ∀ k (t : State σ), t.clock ≤ k → InCtx t X → Good (evaluateHOLFiniteState t (.while c body)).1 →
      (evaluateHOLFiniteState t (.while c body)).2.globals = t.globals from
    this s.clock s (le_refl _) hs hg
  intro k
  induction k using Nat.strongRecOn with
  | ind k ih =>
    intro t hk ht hgt
    revert hgt
    rw [evaluateHOLFiniteState_eq_evaluate_def t (.while c body)]
    dsimp only
    split
    · rename_i w hw
      by_cases h0 : w = 0
      · subst h0; simp
      · rw [if_pos h0]
        split
        · intro hgt; exact absurd rfl hgt.1
        · rename_i hclk0
          have htd : InCtx (decClockHOLFinite t) X := ht
          have hclk_lt : (decClockHOLFinite t).clock < k := by
            simp only [decClockHOLFinite]; omega
          cases hbd : evaluateHOLFiniteState (decClockHOLFinite t) body with
          | mk r1 s1 =>
            dsimp only
            have hclk1 : s1.clock ≤ (decClockHOLFinite t).clock := by
              have := evaluateHOLFiniteState_clock_le (decClockHOLFinite t) body
              rwa [hbd] at this
            have hs1 : InCtx s1 X := by have := inCtx_eval htd body; rwa [hbd] at this
            cases r1 with
            | none =>
              dsimp only; intro hgt
              have hg1 : s1.globals = t.globals := by
                have := hb (decClockHOLFinite t) htd (by rw [hbd]; simp [Good])
                rw [hbd] at this; exact this
              have hg2 := ih s1.clock (by omega) s1 (le_refl _) hs1 hgt
              exact hg2.trans hg1
            | some r =>
              cases r with
              | «continue» =>
                dsimp only; intro hgt
                have hg1 : s1.globals = t.globals := by
                  have := hb (decClockHOLFinite t) htd (by rw [hbd]; simp [Good])
                  rw [hbd] at this; exact this
                have hg2 := ih s1.clock (by omega) s1 (le_refl _) hs1 hgt
                exact hg2.trans hg1
              | «break» =>
                dsimp only; intro _
                have := hb (decClockHOLFinite t) htd (by rw [hbd]; simp [Good])
                rw [hbd] at this; exact this
              | returned v =>
                dsimp only; intro _
                have := hb (decClockHOLFinite t) htd (by rw [hbd]; simp [Good])
                rw [hbd] at this; exact this
              | exception e v =>
                dsimp only; intro _
                have := hb (decClockHOLFinite t) htd (by rw [hbd]; simp [Good])
                rw [hbd] at this; exact this
              | finalFfi e =>
                dsimp only; intro _
                have := hb (decClockHOLFinite t) htd (by rw [hbd]; simp [Good])
                rw [hbd] at this; exact this
              | timeOut => intro hgt; exact absurd rfl hgt.1
              | error => intro hgt; exact absurd rfl hgt.2
    · intro hgt; exact absurd rfl hgt.2

private theorem noGlobB_sound {X : Ctx 64} {safe : List MlS}
    (hsafe : ∀ f, safe.contains f = true → CalleeGlobKeep σ X f) :
    ∀ p, noGlobB safe p = true → GlobKeep σ X p
  | .skip, _ => fun s _ _ => by rw [evaluateHOLFiniteState_eq_evaluate_def]
  | .break, _ => fun s _ _ => by rw [evaluateHOLFiniteState_eq_evaluate_def]
  | .continue, _ => fun s _ _ => by rw [evaluateHOLFiniteState_eq_evaluate_def]
  | .annot _ _, _ => fun s _ _ => by rw [evaluateHOLFiniteState_eq_evaluate_def]
  | .tick, _ => fun s _ _ => by rw [evaluateHOLFiniteState_tick]; split <;> rfl
  | .assign .local _ _, _ => fun s _ _ => by
      rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      repeat (first | rfl | split)
  | .assign .global _ _, h => by simp [noGlobB] at h
  | .store _ _, _ => fun s _ _ => by
      rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      repeat (first | rfl | split)
  | .store32 _ _, _ => fun s _ _ => by
      rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      repeat (first | rfl | split)
  | .storeByte _ _, _ => fun s _ _ => by
      rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      repeat (first | rfl | split)
  | .return _, _ => fun s _ _ => by
      rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      repeat (first | rfl | split)
  | .raise _ _, _ => fun s _ _ => by
      rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      repeat (first | rfl | split)
  | .seq a b, h => by
      simp only [noGlobB, Bool.and_eq_true] at h
      have ha := noGlobB_sound hsafe a h.1
      have hb := noGlobB_sound hsafe b h.2
      intro s hs hg
      revert hg
      rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq a b)]; dsimp only
      cases h1 : evaluateHOLFiniteState s a with
      | mk r1 s1 =>
        dsimp only
        cases r1 with
        | none =>
          intro hg
          have hg1 : s1.globals = s.globals := by
            have := ha s hs (by rw [h1]; simp [Good]); rwa [h1] at this
          have hs1 : InCtx s1 X := by have := inCtx_eval hs a; rwa [h1] at this
          exact (hb s1 hs1 hg).trans hg1
        | some r =>
          intro hg
          have := ha s hs (by rw [h1]; exact hg); rwa [h1] at this
  | .ite c a b, h => by
      simp only [noGlobB, Bool.and_eq_true] at h
      have ha := noGlobB_sound hsafe a h.1
      have hb := noGlobB_sound hsafe b h.2
      intro s hs hg
      revert hg
      rw [evaluateHOLFiniteState_eq_evaluate_def s (.ite c a b)]; dsimp only
      split
      · split
        · exact hb s hs
        · exact ha s hs
      · intro hg; exact absurd rfl hg.2
  | .dec x sh e k, h => by
      have hk := noGlobB_sound hsafe k h
      intro s hs hg
      revert hg
      rw [evaluateHOLFiniteState_eq_evaluate_def s (.dec x sh e k)]; dsimp only
      split
      · intro hg; exact absurd rfl hg.2
      · rename_i v _
        split
        · intro hg; exact hk (setVarHOLFinite x v s) hs hg
        · intro hg; exact absurd rfl hg.2
  | .while c k, h => globKeep_while (noGlobB_sound hsafe k h)
  | .decCall x sh f args k, h => by
      simp only [noGlobB, Bool.and_eq_true] at h
      have hf := hsafe f h.1
      have hk := noGlobB_sound hsafe k h.2
      intro s hs hg
      revert hg
      rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      split
      · intro hg; exact absurd rfl hg.2
      · rename_i vs _
        split
        · intro hg; exact absurd rfl hg.2
        · rename_i body callee rs hlk
          have hlkX : lookupCodeHOLFinite X.code.lookup f vs = some (body, callee, rs) := by
            rw [← hs.1]; exact hlk
          split
          · intro hg; exact absurd rfl hg.1
          · cases hbd : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
            | mk r1 st =>
              dsimp only
              cases r1 with
              | none => intro hg; exact absurd rfl hg.2
              | some r =>
                cases r with
                | returned v =>
                  dsimp only
                  split
                  · intro hg
                    have h1 : st.globals = s.globals := by
                      have := hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) hs (by rw [hbd]; simp [Good])
                      rwa [hbd] at this
                    have hst : InCtx st X := by have := inCtx_eval (s := callEntryStateHOLFinite s callee) hs body; rwa [hbd] at this
                    have h2 := hk (setVarHOLFinite x v { st with locals := s.locals }) hst hg
                    exact h2.trans h1
                  · intro hg; exact absurd rfl hg.2
                | exception e v =>
                  intro _
                  have := hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) hs (by rw [hbd]; simp [Good])
                  rw [hbd] at this; exact this
                | finalFfi e =>
                  intro _
                  have := hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) hs (by rw [hbd]; simp [Good])
                  rw [hbd] at this; exact this
                | timeOut => intro hg; exact absurd rfl hg.1
                | error => intro hg; exact absurd rfl hg.2
                | «break» => intro hg; exact absurd rfl hg.2
                | «continue» => intro hg; exact absurd rfl hg.2
  | .call none f args, h => by
      have hf := hsafe f h
      intro s hs hg
      revert hg
      rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      split
      · intro hg; exact absurd rfl hg.2
      · rename_i vs _
        split
        · intro hg; exact absurd rfl hg.2
        · rename_i body callee rs hlk
          have hlkX : lookupCodeHOLFinite X.code.lookup f vs = some (body, callee, rs) := by
            rw [← hs.1]; exact hlk
          split
          · intro hg; exact absurd rfl hg.1
          · cases hbd : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
            | mk r1 st =>
              cases r1 with
              | none => intro hg; exact absurd rfl hg.2
              | some r =>
                cases r with
                | returned v =>
                  dsimp only
                  split
                  · intro _
                    have := hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) hs (by rw [hbd]; simp [Good])
                    rw [hbd] at this; exact this
                  · intro hg; exact absurd rfl hg.2
                | exception e v =>
                  intro _
                  have := hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) hs (by rw [hbd]; simp [Good])
                  rw [hbd] at this; exact this
                | finalFfi e =>
                  intro _
                  have := hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) hs (by rw [hbd]; simp [Good])
                  rw [hbd] at this; exact this
                | timeOut => intro hg; exact absurd rfl hg.1
                | error => intro hg; exact absurd rfl hg.2
                | «break» => intro hg; exact absurd rfl hg.2
                | «continue» => intro hg; exact absurd rfl hg.2
  | .call (some (none, none)) f args, h => by
      have hf := hsafe f h
      intro s hs hg
      revert hg
      rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      split
      · intro hg; exact absurd rfl hg.2
      · rename_i vs _
        split
        · intro hg; exact absurd rfl hg.2
        · rename_i body callee rs hlk
          have hlkX : lookupCodeHOLFinite X.code.lookup f vs = some (body, callee, rs) := by
            rw [← hs.1]; exact hlk
          split
          · intro hg; exact absurd rfl hg.1
          · cases hbd : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
            | mk r1 st =>
              cases r1 with
              | none => intro hg; exact absurd rfl hg.2
              | some r =>
                cases r with
                | returned v =>
                  dsimp only
                  split
                  · intro _
                    have := hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) hs (by rw [hbd]; simp [Good])
                    rw [hbd] at this; exact this
                  · intro hg; exact absurd rfl hg.2
                | exception e v =>
                  intro _
                  have := hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) hs (by rw [hbd]; simp [Good])
                  rw [hbd] at this; exact this
                | finalFfi e =>
                  intro _
                  have := hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) hs (by rw [hbd]; simp [Good])
                  rw [hbd] at this; exact this
                | timeOut => intro hg; exact absurd rfl hg.1
                | error => intro hg; exact absurd rfl hg.2
                | «break» => intro hg; exact absurd rfl hg.2
                | «continue» => intro hg; exact absurd rfl hg.2
  | .call (some (some (.local, x), none)) f args, h => by
      have hf := hsafe f h
      intro s hs hg
      revert hg
      rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      split
      · intro hg; exact absurd rfl hg.2
      · rename_i vs _
        split
        · intro hg; exact absurd rfl hg.2
        · rename_i body callee rs hlk
          have hlkX : lookupCodeHOLFinite X.code.lookup f vs = some (body, callee, rs) := by
            rw [← hs.1]; exact hlk
          split
          · intro hg; exact absurd rfl hg.1
          · cases hbd : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
            | mk r1 st =>
              cases r1 with
              | none => intro hg; exact absurd rfl hg.2
              | some r =>
                cases r with
                | returned v =>
                  dsimp only
                  split
                  · split
                    · intro _
                      have := hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) hs (by rw [hbd]; simp [Good])
                      rw [hbd] at this; exact this
                    · intro hg; exact absurd rfl hg.2
                  · intro hg; exact absurd rfl hg.2
                | exception e v =>
                  intro _
                  have := hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) hs (by rw [hbd]; simp [Good])
                  rw [hbd] at this; exact this
                | finalFfi e =>
                  intro _
                  have := hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) hs (by rw [hbd]; simp [Good])
                  rw [hbd] at this; exact this
                | timeOut => intro hg; exact absurd rfl hg.1
                | error => intro hg; exact absurd rfl hg.2
                | «break» => intro hg; exact absurd rfl hg.2
                | «continue» => intro hg; exact absurd rfl hg.2
  | .call (some (some (.global, _), none)) _ _, h => by simp [noGlobB] at h
  | .call (some (_, some _)) _ _, h => by simp [noGlobB] at h
  | .primitive _ _ _, h => by simp [noGlobB] at h
  | .extCall _ _ _ _ _, h => by simp [noGlobB] at h
  | .shMemLoad _ _ _ _, h => by simp [noGlobB] at h
  | .shMemStore _ _ _, h => by simp [noGlobB] at h

private theorem calleeGlobKeep_of_decl {d}
    (hmem : d ∈ Guest.Software.guestAst) (hfn : ∃ fd, d = .function fd)
    {f : MlS} (hf : (declPair d).1 = f)
    {safe : List MlS} (hsafe : ∀ g, safe.contains g = true → CalleeGlobKeep σ guestCtx g)
    (hb : noGlobB safe (declPair d).2.2 = true) :
    CalleeGlobKeep σ guestCtx f := by
  intro vs body callee rs hl
  obtain ⟨ps, h⟩ := SourceCost.lookupCode_some hl
  obtain ⟨ret, hc⟩ := declPair_valid (d := d) hmem hfn
  rw [hf] at hc
  rw [guestCtx_code, hc] at h
  have hbody : body = (declPair d).2.2 := (congrArg (fun entry => entry.2.1) (Option.some.inj h)).symm
  rw [hbody]
  exact noGlobB_sound hsafe _ hb

private theorem memcpy_globKeep : CalleeGlobKeep σ guestCtx (nm "memcpy") :=
  calleeGlobKeep_of_decl (d := Guest.Software.guestFn_memcpy)
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 16) (by decide)) ⟨_, rfl⟩ rfl
    (safe := []) (fun _ h => by simp at h) (by decide_cbv)

private theorem memeq_globKeep : CalleeGlobKeep σ guestCtx (nm "memeq") :=
  calleeGlobKeep_of_decl (d := Guest.Software.guestFn_memeq)
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 18) (by decide)) ⟨_, rfl⟩ rfl
    (safe := []) (fun _ h => by simp at h) (by decide_cbv)

private theorem izb_globKeep : CalleeGlobKeep σ guestCtx (nm "is_zero_bytes") :=
  calleeGlobKeep_of_decl (d := Guest.Software.guestFn_is_zero_bytes)
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 19) (by decide)) ⟨_, rfl⟩ rfl
    (safe := []) (fun _ h => by simp at h) (by decide_cbv)

private theorem bswap64_globKeep : CalleeGlobKeep σ guestCtx (nm "bswap64") :=
  calleeGlobKeep_of_decl (d := Guest.Software.guestFn_bswap64)
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 23) (by decide)) ⟨_, rfl⟩ rfl
    (safe := []) (fun _ h => by simp at h) (by decide_cbv)

private theorem ld_be64_globKeep : CalleeGlobKeep σ guestCtx (nm "ld_be64") :=
  calleeGlobKeep_of_decl (d := Guest.Software.guestFn_ld_be64)
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 24) (by decide)) ⟨_, rfl⟩ rfl
    (safe := [nm "bswap64"])
    (fun g hg => by
      simp only [List.contains_cons, List.contains_nil, Bool.or_false, beq_iff_eq] at hg
      subst hg; exact bswap64_globKeep)
    (by decide_cbv)

/-! ## 2. `extract_deposit_data` preserves `ptrsOf` (hence `hpPot`) -/

private def GlobEq (s t : State σ) : Prop :=
  ∀ g, t.globals.lookup g = s.globals.lookup g

private theorem ptrsOf_of_globEq {s t : State σ} (h : GlobEq s t) : ptrsOf t = ptrsOf s := by
  unfold ptrsOf gword; rw [h gHeap, h gFrame, h gScratch]

/-- Straight-line checker for programs that keep `globals` lookup-equal (allowing `var m = heap_mark(); ...; heap_release(m); ...`).
`st = none`: not holding a mark; `st = some m`: local `m` holds the initial `gHeap` word. -/
private def markKeepB (safe : List MlS) : Option MlS → ProgHOL 64 → Bool
  | _, .skip | _, .store _ _ | _, .store32 _ _ | _, .storeByte _ _ | _, .return _ | _, .raise _ _ => true
  | none, .assign .local _ _ => true
  | some m, .assign .local x _ => x != m
  | st, .seq a b => markKeepB safe st a && markKeepB safe st b
  | st, .ite _ a b => markKeepB safe st a && markKeepB safe st b
  | none, .dec _ _ _ k => markKeepB safe none k
  | some m, .dec x _ _ k => (x != m) && markKeepB safe (some m) k
  | none, .decCall x .one f [] k =>
      if f == nm "heap_mark" then markKeepB safe (some x) k
      else safe.contains f && markKeepB safe none k
  | none, .decCall _ _ f _ k => safe.contains f && markKeepB safe none k
  | some m, .decCall x _ f _ k => (x != m) && safe.contains f && markKeepB safe (some m) k
  | some m, .call (some (none, none)) f [e] =>
      if f == nm "heap_release" then
        match e with
        | .var .local y => y == m
        | _ => false
      else safe.contains f
  | _, .call (some (none, none)) f _ => safe.contains f
  | none, .call (some (some (.local, _), none)) f _ => safe.contains f
  | some m, .call (some (some (.local, x), none)) f _ => (x != m) && safe.contains f
  | _, _ => false

private def MarkState (st : Option MlS) (G0 : HolFiniteMapExact MlS (ValueHOL 64)) (s : State σ) : Prop :=
  (∀ g, s.globals.lookup g = G0.lookup g) ∧
  match st with
  | none => ∃ w : BitVec 64, G0.lookup gHeap = some (.val (.word w))
  | some m => ∃ w : BitVec 64, G0.lookup gHeap = some (.val (.word w)) ∧
      s.locals.lookup m = some (.val (.word w))

private theorem markKeepB_sound {safe : List MlS}
    (hsafe : ∀ f, safe.contains f = true → CalleeGlobKeep σ guestCtx f)
    (G0 : HolFiniteMapExact MlS (ValueHOL 64)) :
    ∀ (st : Option MlS) (p : ProgHOL 64), markKeepB safe st p = true →
      HoareG σ guestCtx (MarkState st G0) p (fun r t =>
        (∀ g, t.globals.lookup g = G0.lookup g) ∧ (r = none → MarkState st G0 t))
  | st, .skip, _ => fun s _ hM _ => by rw [evaluateHOLFiniteState_eq_evaluate_def]; exact ⟨hM.1, fun _ => hM⟩
  | st, .store _ _, _ => fun s _ hM _ => by
      rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      repeat (first | exact ⟨hM.1, fun _ => hM⟩ | exact ⟨hM.1, fun h => by cases h⟩ | split)
  | st, .store32 _ _, _ => fun s _ hM _ => by
      rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      repeat (first | exact ⟨hM.1, fun _ => hM⟩ | exact ⟨hM.1, fun h => by cases h⟩ | split)
  | st, .storeByte _ _, _ => fun s _ hM _ => by
      rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      repeat (first | exact ⟨hM.1, fun _ => hM⟩ | exact ⟨hM.1, fun h => by cases h⟩ | split)
  | st, .return _, _ => fun s _ hM _ => by
      rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      repeat (first | exact ⟨hM.1, fun h => by cases h⟩ | split)
  | st, .raise _ _, _ => fun s _ hM _ => by
      rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      repeat (first | exact ⟨hM.1, fun h => by cases h⟩ | split)
  | none, .assign .local x e, _ => fun s _ hM hg => by
      revert hg; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      split
      · intro hg; exact absurd rfl hg.2
      · split
        · intro _; exact ⟨hM.1, fun _ => ⟨hM.1, hM.2⟩⟩
        · intro hg; exact absurd rfl hg.2
  | some m, .assign .local x e, h => fun s _ hM hg => by
      have hne : x ≠ m := by simp only [markKeepB, bne_iff_ne] at h; exact h
      revert hg; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      split
      · intro hg; exact absurd rfl hg.2
      · rename_i v _
        split
        · intro _
          obtain ⟨hg0, w, hw, hlm⟩ := hM
          refine ⟨hg0, fun _ => ⟨hg0, w, hw, ?_⟩⟩
          simp only [setKvarHOLFinite, setVarHOLFinite]; rw [lookup_update_ne _ _ hne]; exact hlm
        · intro hg; exact absurd rfl hg.2
  | st, .assign .global _ _, h => by cases st <;> simp [markKeepB] at h
  | st, .seq a b, h => by
      simp only [markKeepB, Bool.and_eq_true] at h
      have ha := markKeepB_sound hsafe G0 st a h.1
      have hb := markKeepB_sound hsafe G0 st b h.2
      intro s hs hM hg
      revert hg; rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq a b)]; dsimp only
      cases h1 : evaluateHOLFiniteState s a with
      | mk r1 s1 =>
        dsimp only
        cases r1 with
        | none =>
          intro hg
          have h1' := ha s hs hM (by rw [h1]; simp [Good]); rw [h1] at h1'
          have hs1 : InCtx s1 guestCtx := by have := inCtx_eval hs a; rwa [h1] at this
          exact hb s1 hs1 (h1'.2 rfl) hg
        | some r =>
          intro hg
          have h1' := ha s hs hM (by rw [h1]; exact hg); rw [h1] at h1'
          exact ⟨h1'.1, fun h => by cases h⟩
  | st, .ite c a b, h => by
      simp only [markKeepB, Bool.and_eq_true] at h
      have ha := markKeepB_sound hsafe G0 st a h.1
      have hb := markKeepB_sound hsafe G0 st b h.2
      intro s hs hM hg
      revert hg; rw [evaluateHOLFiniteState_eq_evaluate_def s (.ite c a b)]; dsimp only
      split
      · split
        · exact hb s hs hM
        · exact ha s hs hM
      · intro hg; exact absurd rfl hg.2
  | none, .dec x sh e k, h => by
      have hk := markKeepB_sound hsafe G0 none k h
      intro s hs hM hg
      revert hg; rw [evaluateHOLFiniteState_eq_evaluate_def s (.dec x sh e k)]; dsimp only
      split
      · intro hg; exact absurd rfl hg.2
      · rename_i v _
        split
        · intro hg
          have h1 := hk (setVarHOLFinite x v s) hs hM hg
          exact ⟨h1.1, fun hr => ⟨h1.1, (h1.2 hr).2⟩⟩
        · intro hg; exact absurd rfl hg.2
  | some m, .dec x sh e k, h => by
      simp only [markKeepB, Bool.and_eq_true, bne_iff_ne] at h
      have hne : x ≠ m := h.1
      have hk := markKeepB_sound hsafe G0 (some m) k h.2
      intro s hs hM hg
      revert hg; rw [evaluateHOLFiniteState_eq_evaluate_def s (.dec x sh e k)]; dsimp only
      split
      · intro hg; exact absurd rfl hg.2
      · rename_i v _
        split
        · intro hg
          obtain ⟨hg0, w, hw, hlm⟩ := hM
          have hM' : MarkState (some m) G0 (setVarHOLFinite x v s) :=
            ⟨hg0, w, hw, by simp only [setVarHOLFinite]; rw [lookup_update_ne _ _ hne]; exact hlm⟩
          have h1 := hk (setVarHOLFinite x v s) hs hM' hg
          refine ⟨h1.1, fun hr => ?_⟩
          obtain ⟨hg1, w', hw', hlm'⟩ := h1.2 hr
          refine ⟨hg1, w', hw', ?_⟩
          dsimp only; rw [lookup_resVarEq_ne _ _ hne]; exact hlm'
        · intro hg; exact absurd rfl hg.2
  | none, .decCall x sh f args k, h => by
      by_cases hhm : sh = .one ∧ args = [] ∧ f = nm "heap_mark"
      · obtain ⟨rfl, rfl, rfl⟩ := hhm
        simp only [markKeepB, beq_self_eq_true, ↓reduceIte] at h
        have hk := markKeepB_sound hsafe G0 (some x) k h
        have hMk := markSpec'_heap_mark (σ := σ) (X := guestCtx) guestCtx_code
        intro s hs hM hg
        revert hg; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
        split
        · intro hg; exact absurd rfl hg.2
        · rename_i vs hvs
          change evs s [] = some vs at hvs; rw [evs_nil] at hvs; cases hvs
          split
          · intro hg; exact absurd rfl hg.2
          · rename_i body callee rs hlk
            have hlkX : lookupCodeHOLFinite guestCtx.code.lookup (nm "heap_mark") [] = some (body, callee, rs) := by
              rw [← hs.1]; exact hlk
            split
            · intro hg; exact absurd rfl hg.1
            · cases hbd : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
              | mk r1 st =>
                dsimp only
                cases r1 with
                | none => intro hg; exact absurd rfl hg.2
                | some r =>
                  cases r with
                  | returned v =>
                    dsimp only
                    split
                    · intro hg
                      have hsp := hMk [] body callee rs hlkX (callEntryStateHOLFinite s callee) hs rfl (.returned v) (by rw [hbd]) (by simp [Good]) rfl
                      rw [hbd] at hsp; dsimp only at hsp
                      obtain ⟨-, hgl, hret⟩ := hsp
                      obtain ⟨hg0, w, hw⟩ := hM
                      have hv : v = .val (.word w) := by
                        have := hret v rfl
                        have hgh : (callEntryStateHOLFinite s callee).globals.lookup gHeap = some (.val (.word w)) := by
                          simpa [callEntryStateHOLFinite] using (hg0 gHeap).trans hw
                        exact Option.some.inj (this.symm.trans hgh)
                      subst hv
                      have hst : InCtx st guestCtx := by have := inCtx_eval (s := callEntryStateHOLFinite s callee) hs body; rwa [hbd] at this
                      have hM' : MarkState (some x) G0 (setVarHOLFinite x (.val (.word w)) { st with locals := s.locals }) :=
                        ⟨fun g => by change st.globals.lookup g = G0.lookup g; rw [hgl]; exact hg0 g,
                         w, hw, by simp only [setVarHOLFinite]; exact lookup_update_self _ _ _⟩
                      have h1 := hk (setVarHOLFinite x (.val (.word w)) { st with locals := s.locals }) hst hM' hg
                      exact ⟨h1.1, fun hr => ⟨h1.1, w, hw⟩⟩
                    · intro hg; exact absurd rfl hg.2
                  | exception e v =>
                    intro _
                    have hsp := hMk [] body callee rs hlkX (callEntryStateHOLFinite s callee) hs rfl (.exception e v) (by rw [hbd]) (by simp [Good]) rfl
                    rw [hbd] at hsp; dsimp only at hsp
                    exact ⟨fun g => by change st.globals.lookup g = G0.lookup g; rw [hsp.2.1]; exact hM.1 g,
                      fun h => by cases h⟩
                  | finalFfi e =>
                    intro _
                    have hsp := hMk [] body callee rs hlkX (callEntryStateHOLFinite s callee) hs rfl (.finalFfi e) (by rw [hbd]) (by simp [Good]) rfl
                    rw [hbd] at hsp; dsimp only at hsp
                    exact ⟨fun g => by change st.globals.lookup g = G0.lookup g; rw [hsp.2.1]; exact hM.1 g,
                      fun h => by cases h⟩
                  | timeOut => intro hg; exact absurd rfl hg.1
                  | error => intro hg; exact absurd rfl hg.2
                  | «break» => intro hg; exact absurd rfl hg.2
                  | «continue» => intro hg; exact absurd rfl hg.2
      · have h' : safe.contains f = true ∧ markKeepB safe none k = true := by
          cases sh <;> cases args <;> simp only [markKeepB, Bool.and_eq_true] at h ⊢
          · split at h
            · rename_i hfeq; simp only [beq_iff_eq] at hfeq; exact absurd ⟨rfl, rfl, hfeq⟩ hhm
            · exact Bool.and_eq_true _ _ |>.mp h
          all_goals exact h
        have hf := hsafe f h'.1
        have hk := markKeepB_sound hsafe G0 none k h'.2
        intro s hs hM hg
        revert hg; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
        split
        · intro hg; exact absurd rfl hg.2
        · rename_i vs _
          split
          · intro hg; exact absurd rfl hg.2
          · rename_i body callee rs hlk
            have hlkX : lookupCodeHOLFinite guestCtx.code.lookup f vs = some (body, callee, rs) := by
              rw [← hs.1]; exact hlk
            split
            · intro hg; exact absurd rfl hg.1
            · cases hbd : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
              | mk r1 st =>
                dsimp only
                cases r1 with
                | none => intro hg; exact absurd rfl hg.2
                | some r =>
                  cases r with
                  | returned v =>
                    dsimp only
                    split
                    · intro hg
                      have h1 : st.globals = s.globals := by
                        have := hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) hs (by rw [hbd]; simp [Good])
                        rwa [hbd] at this
                      have hst : InCtx st guestCtx := by have := inCtx_eval (s := callEntryStateHOLFinite s callee) hs body; rwa [hbd] at this
                      have hM' : MarkState none G0 (setVarHOLFinite x v { st with locals := s.locals }) :=
                        ⟨fun g => by change st.globals.lookup g = G0.lookup g; rw [h1]; exact hM.1 g, hM.2⟩
                      have h2 := hk (setVarHOLFinite x v { st with locals := s.locals }) hst hM' hg
                      exact ⟨h2.1, fun hr => ⟨h2.1, hM.2⟩⟩
                    · intro hg; exact absurd rfl hg.2
                  | exception e v =>
                    intro _
                    have h1 : st.globals = s.globals := by
                      have := hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) hs (by rw [hbd]; simp [Good]); rwa [hbd] at this
                    exact ⟨fun g => by change st.globals.lookup g = G0.lookup g; rw [h1]; exact hM.1 g,
                      fun h => by cases h⟩
                  | finalFfi e =>
                    intro _
                    have h1 : st.globals = s.globals := by
                      have := hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) hs (by rw [hbd]; simp [Good]); rwa [hbd] at this
                    exact ⟨fun g => by change st.globals.lookup g = G0.lookup g; rw [h1]; exact hM.1 g,
                      fun h => by cases h⟩
                  | timeOut => intro hg; exact absurd rfl hg.1
                  | error => intro hg; exact absurd rfl hg.2
                  | «break» => intro hg; exact absurd rfl hg.2
                  | «continue» => intro hg; exact absurd rfl hg.2
  | some m, .decCall x sh f args k, h => by
      simp only [markKeepB, Bool.and_eq_true, bne_iff_ne] at h
      have hne : x ≠ m := h.1.1
      have hf := hsafe f h.1.2
      have hk := markKeepB_sound hsafe G0 (some m) k h.2
      intro s hs hM hg
      revert hg; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      split
      · intro hg; exact absurd rfl hg.2
      · rename_i vs _
        split
        · intro hg; exact absurd rfl hg.2
        · rename_i body callee rs hlk
          have hlkX : lookupCodeHOLFinite guestCtx.code.lookup f vs = some (body, callee, rs) := by
            rw [← hs.1]; exact hlk
          split
          · intro hg; exact absurd rfl hg.1
          · cases hbd : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
            | mk r1 st =>
              dsimp only
              cases r1 with
              | none => intro hg; exact absurd rfl hg.2
              | some r =>
                cases r with
                | returned v =>
                  dsimp only
                  split
                  · intro hg
                    have h1 : st.globals = s.globals := by
                      have := hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) hs (by rw [hbd]; simp [Good]); rwa [hbd] at this
                    have hst : InCtx st guestCtx := by have := inCtx_eval (s := callEntryStateHOLFinite s callee) hs body; rwa [hbd] at this
                    obtain ⟨hg0, w, hw, hlm⟩ := hM
                    have hM' : MarkState (some m) G0 (setVarHOLFinite x v { st with locals := s.locals }) :=
                      ⟨fun g => by change st.globals.lookup g = G0.lookup g; rw [h1]; exact hg0 g,
                       w, hw, by simp only [setVarHOLFinite]; rw [lookup_update_ne _ _ hne]; exact hlm⟩
                    have h2 := hk (setVarHOLFinite x v { st with locals := s.locals }) hst hM' hg
                    refine ⟨h2.1, fun hr => ?_⟩
                    obtain ⟨hg2, w', hw', hlm'⟩ := h2.2 hr
                    exact ⟨hg2, w', hw', by dsimp only; rw [lookup_resVarEq_ne _ _ hne]; exact hlm'⟩
                  · intro hg; exact absurd rfl hg.2
                | exception e v =>
                  intro _
                  have h1 : st.globals = s.globals := by
                    have := hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) hs (by rw [hbd]; simp [Good]); rwa [hbd] at this
                  exact ⟨fun g => by change st.globals.lookup g = G0.lookup g; rw [h1]; exact hM.1 g,
                    fun h => by cases h⟩
                | finalFfi e =>
                  intro _
                  have h1 : st.globals = s.globals := by
                    have := hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) hs (by rw [hbd]; simp [Good]); rwa [hbd] at this
                  exact ⟨fun g => by change st.globals.lookup g = G0.lookup g; rw [h1]; exact hM.1 g,
                    fun h => by cases h⟩
                | timeOut => intro hg; exact absurd rfl hg.1
                | error => intro hg; exact absurd rfl hg.2
                | «break» => intro hg; exact absurd rfl hg.2
                | «continue» => intro hg; exact absurd rfl hg.2
  | some m, .call (some (none, none)) f args, h => by
      by_cases hhr : f = nm "heap_release" ∧ args = [.var .local m]
      · obtain ⟨rfl, rfl⟩ := hhr
        have hRel := releaseSpec_heap_release (σ := σ) (X := guestCtx) guestCtx_code
        intro s hs hM hg
        obtain ⟨hg0, w, hw, hlm⟩ := hM
        have hargs : evs s [.var .local m] = some [.val (.word w)] := evs_cons (ev_lv' hlm) evs_nil
        revert hg; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
        split
        · intro hg; exact absurd rfl hg.2
        · rename_i vs hvs
          have hvs' : vs = [.val (.word w)] := Option.some.inj (hvs.symm.trans hargs)
          subst hvs'
          split
          · intro hg; exact absurd rfl hg.2
          · rename_i body callee rs hlk
            have hlkX : lookupCodeHOLFinite guestCtx.code.lookup (nm "heap_release") [.val (.word w)] =
                some (body, callee, rs) := by rw [← hs.1]; exact hlk
            split
            · intro hg; exact absurd rfl hg.1
            · cases hbd : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
              | mk r1 st =>
                cases r1 with
                | none => intro hg; exact absurd rfl hg.2
                | some r =>
                  have hsp_of : Good (some r) → ∀ g, st.globals.lookup g = G0.lookup g := by
                    intro hgr g
                    have hsp := hRel _ body callee rs hlkX (callEntryStateHOLFinite s callee) hs rfl r (by rw [hbd]) hgr w rfl
                    rw [hbd] at hsp; dsimp only at hsp
                    by_cases hge : g = gHeap
                    · subst hge; rw [hsp.2.1, hw]
                    · rw [hsp.2.2 g hge]; exact hg0 g
                  cases r with
                  | returned v =>
                    dsimp only
                    split
                    · intro _
                      have hg1 := hsp_of (by simp [Good])
                      exact ⟨hg1, fun _ => ⟨hg1, w, hw, hlm⟩⟩
                    · intro hg; exact absurd rfl hg.2
                  | exception e v =>
                    intro _
                    exact ⟨hsp_of (by simp [Good]), fun h => by cases h⟩
                  | finalFfi e =>
                    intro _
                    exact ⟨hsp_of (by simp [Good]), fun h => by cases h⟩
                  | timeOut => intro hg; exact absurd rfl hg.1
                  | error => intro hg; exact absurd rfl hg.2
                  | «break» => intro hg; exact absurd rfl hg.2
                  | «continue» => intro hg; exact absurd rfl hg.2
      · have hf_mem : safe.contains f = true := by
          cases args with
          | nil => simpa [markKeepB] using h
          | cons e rest =>
            cases rest with
            | nil =>
              simp only [markKeepB] at h
              split at h
              · rename_i hfeq; simp only [beq_iff_eq] at hfeq
                cases e with
                | var k y =>
                  cases k with
                  | «local» => simp only [beq_iff_eq] at h; exact absurd ⟨hfeq, by rw [h]⟩ hhr
                  | global => simp at h
                | _ => simp at h
              · exact h
            | cons _ _ => simpa [markKeepB] using h
        have hf := hsafe f hf_mem
        intro s hs hM hg
        revert hg; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
        split
        · intro hg; exact absurd rfl hg.2
        · rename_i vs _
          split
          · intro hg; exact absurd rfl hg.2
          · rename_i body callee rs hlk
            have hlkX : lookupCodeHOLFinite guestCtx.code.lookup f vs = some (body, callee, rs) := by
              rw [← hs.1]; exact hlk
            split
            · intro hg; exact absurd rfl hg.1
            · cases hbd : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
              | mk r1 st =>
                cases r1 with
                | none => intro hg; exact absurd rfl hg.2
                | some r =>
                  cases r with
                  | returned v =>
                    dsimp only
                    split
                    · intro _
                      have h1 : st.globals = s.globals := by
                        have := hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) hs (by rw [hbd]; simp [Good]); rwa [hbd] at this
                      have hg1 : ∀ g, st.globals.lookup g = G0.lookup g := fun g => by rw [h1]; exact hM.1 g
                      exact ⟨hg1, fun _ => ⟨hg1, hM.2⟩⟩
                    · intro hg; exact absurd rfl hg.2
                  | exception e v =>
                    intro _
                    have h1 : st.globals = s.globals := by
                      have := hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) hs (by rw [hbd]; simp [Good]); rwa [hbd] at this
                    exact ⟨fun g => by change st.globals.lookup g = G0.lookup g; rw [h1]; exact hM.1 g,
                      fun h => by cases h⟩
                  | finalFfi e =>
                    intro _
                    have h1 : st.globals = s.globals := by
                      have := hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) hs (by rw [hbd]; simp [Good]); rwa [hbd] at this
                    exact ⟨fun g => by change st.globals.lookup g = G0.lookup g; rw [h1]; exact hM.1 g,
                      fun h => by cases h⟩
                  | timeOut => intro hg; exact absurd rfl hg.1
                  | error => intro hg; exact absurd rfl hg.2
                  | «break» => intro hg; exact absurd rfl hg.2
                  | «continue» => intro hg; exact absurd rfl hg.2
  | none, .call (some (none, none)) f args, h => by
      have hf_mem : safe.contains f = true := by
        cases args with
        | nil => simpa [markKeepB] using h
        | cons _ rest => cases rest <;> simpa [markKeepB] using h
      have hf := hsafe f hf_mem
      intro s hs hM hg
      revert hg; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      split
      · intro hg; exact absurd rfl hg.2
      · rename_i vs _
        split
        · intro hg; exact absurd rfl hg.2
        · rename_i body callee rs hlk
          have hlkX : lookupCodeHOLFinite guestCtx.code.lookup f vs = some (body, callee, rs) := by
            rw [← hs.1]; exact hlk
          split
          · intro hg; exact absurd rfl hg.1
          · cases hbd : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
            | mk r1 st =>
              cases r1 with
              | none => intro hg; exact absurd rfl hg.2
              | some r =>
                cases r with
                | returned v =>
                  dsimp only
                  split
                  · intro _
                    have h1 : st.globals = s.globals := by
                      have := hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) hs (by rw [hbd]; simp [Good]); rwa [hbd] at this
                    have hg1 : ∀ g, st.globals.lookup g = G0.lookup g := fun g => by rw [h1]; exact hM.1 g
                    exact ⟨hg1, fun _ => ⟨hg1, hM.2⟩⟩
                  · intro hg; exact absurd rfl hg.2
                | exception e v =>
                  intro _
                  have h1 : st.globals = s.globals := by
                    have := hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) hs (by rw [hbd]; simp [Good]); rwa [hbd] at this
                  exact ⟨fun g => by change st.globals.lookup g = G0.lookup g; rw [h1]; exact hM.1 g,
                    fun h => by cases h⟩
                | finalFfi e =>
                  intro _
                  have h1 : st.globals = s.globals := by
                    have := hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) hs (by rw [hbd]; simp [Good]); rwa [hbd] at this
                  exact ⟨fun g => by change st.globals.lookup g = G0.lookup g; rw [h1]; exact hM.1 g,
                    fun h => by cases h⟩
                | timeOut => intro hg; exact absurd rfl hg.1
                | error => intro hg; exact absurd rfl hg.2
                | «break» => intro hg; exact absurd rfl hg.2
                | «continue» => intro hg; exact absurd rfl hg.2
  | none, .call (some (some (.local, x), none)) f args, h => by
      have hf := hsafe f h
      intro s hs hM hg
      revert hg; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      split
      · intro hg; exact absurd rfl hg.2
      · rename_i vs _
        split
        · intro hg; exact absurd rfl hg.2
        · rename_i body callee rs hlk
          have hlkX : lookupCodeHOLFinite guestCtx.code.lookup f vs = some (body, callee, rs) := by
            rw [← hs.1]; exact hlk
          split
          · intro hg; exact absurd rfl hg.1
          · cases hbd : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
            | mk r1 st =>
              cases r1 with
              | none => intro hg; exact absurd rfl hg.2
              | some r =>
                cases r with
                | returned v =>
                  dsimp only
                  split
                  · split
                    · intro _
                      have h1 : st.globals = s.globals := by
                        have := hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) hs (by rw [hbd]; simp [Good]); rwa [hbd] at this
                      have hg1 : ∀ g, st.globals.lookup g = G0.lookup g := fun g => by rw [h1]; exact hM.1 g
                      exact ⟨hg1, fun _ => ⟨hg1, hM.2⟩⟩
                    · intro hg; exact absurd rfl hg.2
                  · intro hg; exact absurd rfl hg.2
                | exception e v =>
                  intro _
                  have h1 : st.globals = s.globals := by
                    have := hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) hs (by rw [hbd]; simp [Good]); rwa [hbd] at this
                  exact ⟨fun g => by change st.globals.lookup g = G0.lookup g; rw [h1]; exact hM.1 g,
                    fun h => by cases h⟩
                | finalFfi e =>
                  intro _
                  have h1 : st.globals = s.globals := by
                    have := hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) hs (by rw [hbd]; simp [Good]); rwa [hbd] at this
                  exact ⟨fun g => by change st.globals.lookup g = G0.lookup g; rw [h1]; exact hM.1 g,
                    fun h => by cases h⟩
                | timeOut => intro hg; exact absurd rfl hg.1
                | error => intro hg; exact absurd rfl hg.2
                | «break» => intro hg; exact absurd rfl hg.2
                | «continue» => intro hg; exact absurd rfl hg.2
  | some m, .call (some (some (.local, x), none)) f args, h => by
      simp only [markKeepB, Bool.and_eq_true, bne_iff_ne] at h
      have hne : x ≠ m := h.1
      have hf := hsafe f h.2
      intro s hs hM hg
      revert hg; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      split
      · intro hg; exact absurd rfl hg.2
      · rename_i vs _
        split
        · intro hg; exact absurd rfl hg.2
        · rename_i body callee rs hlk
          have hlkX : lookupCodeHOLFinite guestCtx.code.lookup f vs = some (body, callee, rs) := by
            rw [← hs.1]; exact hlk
          split
          · intro hg; exact absurd rfl hg.1
          · cases hbd : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
            | mk r1 st =>
              cases r1 with
              | none => intro hg; exact absurd rfl hg.2
              | some r =>
                cases r with
                | returned v =>
                  dsimp only
                  split
                  · split
                    · intro _
                      have h1 : st.globals = s.globals := by
                        have := hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) hs (by rw [hbd]; simp [Good]); rwa [hbd] at this
                      obtain ⟨hg0, w, hw, hlm⟩ := hM
                      have hg1 : ∀ g, st.globals.lookup g = G0.lookup g := fun g => by rw [h1]; exact hg0 g
                      refine ⟨hg1, fun _ => ⟨hg1, w, hw, ?_⟩⟩
                      simp only [setKvarHOLFinite, setVarHOLFinite]; rw [lookup_update_ne _ _ hne]; exact hlm
                    · intro hg; exact absurd rfl hg.2
                  · intro hg; exact absurd rfl hg.2
                | exception e v =>
                  intro _
                  have h1 : st.globals = s.globals := by
                    have := hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) hs (by rw [hbd]; simp [Good]); rwa [hbd] at this
                  exact ⟨fun g => by change st.globals.lookup g = G0.lookup g; rw [h1]; exact hM.1 g,
                    fun h => by cases h⟩
                | finalFfi e =>
                  intro _
                  have h1 : st.globals = s.globals := by
                    have := hf vs body callee rs hlkX (callEntryStateHOLFinite s callee) hs (by rw [hbd]; simp [Good]); rwa [hbd] at this
                  exact ⟨fun g => by change st.globals.lookup g = G0.lookup g; rw [h1]; exact hM.1 g,
                    fun h => by cases h⟩
                | timeOut => intro hg; exact absurd rfl hg.1
                | error => intro hg; exact absurd rfl hg.2
                | «break» => intro hg; exact absurd rfl hg.2
                | «continue» => intro hg; exact absurd rfl hg.2
  | st, .call none _ _, h => by cases st <;> simp [markKeepB] at h
  | st, .call (some (some (.global, _), none)) _ _, h => by cases st <;> simp [markKeepB] at h
  | st, .call (some (_, some _)) _ _, h => by cases st <;> simp [markKeepB] at h
  | st, .while _ _, h => by cases st <;> simp [markKeepB] at h
  | st, .break, h => by cases st <;> simp [markKeepB] at h
  | st, .continue, h => by cases st <;> simp [markKeepB] at h
  | st, .tick, h => by cases st <;> simp [markKeepB] at h
  | st, .annot _ _, h => by cases st <;> simp [markKeepB] at h
  | st, .primitive _ _ _, h => by cases st <;> simp [markKeepB] at h
  | st, .extCall _ _ _ _ _, h => by cases st <;> simp [markKeepB] at h
  | st, .shMemLoad _ _ _ _, h => by cases st <;> simp [markKeepB] at h
  | st, .shMemStore _ _ _, h => by cases st <;> simp [markKeepB] at h

private theorem ptrsOf_gHeap {s : State σ} {p : Ptrs} (hp : ptrsOf s = some p) :
    ∃ w : BitVec 64, s.globals.lookup gHeap = some (.val (.word w)) := by
  unfold ptrsOf gword at hp
  cases h : s.globals.lookup gHeap with
  | none => simp [h] at hp
  | some v =>
    cases v with
    | val vl =>
      cases vl with
      | word w => exact ⟨w, rfl⟩
    | rStruct _ => simp [h] at hp
    | nStruct _ => simp [h] at hp

private theorem edd_ptrsKeep :
    ∀ vs body callee rs, lookupCodeHOLFinite guestCtx.code.lookup (nm "extract_deposit_data") vs = some (body, callee, rs) →
      ∀ s : State σ, InCtx s guestCtx → PtrsOrd vs s → Good (evaluateHOLFiniteState s body).1 →
        ptrsOf (evaluateHOLFiniteState s body).2 = ptrsOf s := by
  intro vs body callee rs hl s hs ⟨p, hp, _⟩ hg
  obtain ⟨ps, h⟩ := SourceCost.lookupCode_some hl
  obtain ⟨ret, hc⟩ := declPair_valid (d := Guest.Software.guestFn_extract_deposit_data)
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 841) (by decide)) ⟨_, rfl⟩
  have hn : (declPair Guest.Software.guestFn_extract_deposit_data).1 = nm "extract_deposit_data" := rfl
  rw [hn] at hc; rw [guestCtx_code, hc] at h
  have hbody : body = (declPair Guest.Software.guestFn_extract_deposit_data).2.2 :=
    (congrArg (fun entry => entry.2.1) (Option.some.inj h)).symm
  rw [hbody] at hg ⊢
  have hsafe : ∀ f, ([nm "is_zero_bytes", nm "ld_be64", nm "memcpy"]).contains f = true → CalleeGlobKeep σ guestCtx f := by
    intro f hf
    simp only [List.contains_cons, List.contains_nil, Bool.or_false, Bool.or_eq_true, beq_iff_eq] at hf
    rcases hf with rfl | rfl | rfl
    · exact izb_globKeep
    · exact ld_be64_globKeep
    · exact memcpy_globKeep
  have hmk := markKeepB_sound hsafe s.globals none (declPair Guest.Software.guestFn_extract_deposit_data).2.2 (by decide_cbv)
  have h1 := hmk s hs ⟨fun _ => rfl, ptrsOf_gHeap hp⟩ hg
  exact ptrsOf_of_globEq h1.1

private theorem edd_hpCallee : HpCalleeP σ guestCtx (nm "extract_deposit_data") PtrsOrd eddPrice := by
  intro vs body callee rs hl s hs _ hord r hr hg
  have hclk := edd_cost vs body callee rs hl s hs (by rw [hr]; exact hg)
  have hpt := edd_ptrsKeep vs body callee rs hl s hs hord (by rw [hr]; exact hg)
  have hpot : hpPot (evaluateHOLFiniteState s body).2 = hpPot s := hpPot_congr hpt
  omega

private theorem memeq_small_hpCallee :
    HpCalleeP σ guestCtx (nm "memeq") (InitECandidate.Solver.Copy.Tiny.CopyPreM 32) 19 := by
  intro vs body callee rs hl s hs hloc hpre r hr hg
  have hclk := InitECandidate.Solver.Copy.Tiny.memeq_tiny (M := 32) (by decide) vs body callee rs hl s hs ⟨hloc, hpre⟩ (by rw [hr]; exact hg)
  have hgl := memeq_globKeep vs body callee rs hl s hs (by rw [hr]; exact hg)
  have hpot : hpPot (evaluateHOLFiniteState s body).2 = hpPot s := hpPot_globals hgl
  have heqP : InitECandidate.Solver.Copy.Tiny.tinyCopy 32 = 19 := by decide
  omega

/-! ## 3. Amortized `gprS24`, `gprS16`, `gprS14`, `gprS8` -/

/-- Loop invariant for `gprS8`/`gprS14`: ordered heap pointers and bounded deposit buffer capacity. -/
def GprHpInv (s : State σ) : Prop :=
  (∃ p : Ptrs, ptrsOf s = some p ∧ p.Ordered) ∧
  (∃ dn dc : BitVec 64,
    s.locals.lookup (nm "dep_n") = some (.val (.word dn)) ∧
    s.locals.lookup (nm "dep_cap") = some (.val (.word dc)) ∧
    dn.toNat ≤ dc.toNat ∧ dc.toNat ≤ heapEnd - heapBase)

private def GprHpReady (s : State σ) : Prop :=
  (∃ p : Ptrs, ptrsOf s = some p ∧ p.Ordered) ∧
  (∃ dn dc : BitVec 64,
    s.locals.lookup (nm "dep_n") = some (.val (.word dn)) ∧
    s.locals.lookup (nm "dep_cap") = some (.val (.word dc)) ∧
    dn.toNat + 192 ≤ dc.toNat ∧ dc.toNat ≤ heapEnd - heapBase)

private theorem alloc_hp_advance' {p p1 : Ptrs} {q n : BitVec 64}
    (hord1 : p1.Ordered) (hmono : p.Mono p1)
    (hlive : MemSafe.Region.heap.Live p1 q.toNat n.toNat)
    (hfresh : ∀ a, q.toNat ≤ a → a < q.toNat + n.toNat → ¬ p.Allocated a) :
    p.hp + n.toNat ≤ p1.hp ∧ p1.hp ≤ heapEnd := by
  have hle1 : p1.hp ≤ heapEnd := hord1.2.1
  by_cases hn : n.toNat = 0
  · have := hmono.1; omega
  · have hna := hfresh q.toNat (le_refl _) (by omega)
    unfold MemSafe.Region.Live at hlive
    unfold Ptrs.Allocated at hna
    have hlo : heapBase ≤ q.toNat := hlive.1
    have hhi : q.toNat + n.toNat ≤ p1.hp := hlive.2
    have hqge : p.hp ≤ q.toNat := by omega
    omega

private theorem gprS24_hpCost_and_hoare :
    HpCostP σ guestCtx GprHpInv gprS24 19 ∧
    HoareG σ guestCtx GprHpInv gprS24 (fun r t => r = none → GprHpReady t) := by
  have hAlloc : CalleeCost σ guestCtx (nm "alloc") 2 :=
    CompactCostReplay.accepted (f := nm "alloc") (B := 2) (by decide_cbv)
  have hSpA := MemSafe.allocSpec_alloc (σ := σ) (X := guestCtx) guestCtx_code
  have hMcLin := memcpy_linear (σ := σ) (X := guestCtx) guestCtx_code (M := heapEnd - heapBase) (by unfold heapEnd heapBase; omega)
  suffices H : ∀ s0, InCtx s0 guestCtx → GprHpInv s0 → Good (evaluateHOLFiniteState s0 gprS24).1 →
      s0.clock + hpPot (evaluateHOLFiniteState s0 gprS24).2 ≤
        (evaluateHOLFiniteState s0 gprS24).2.clock + hpPot s0 + 19 ∧
      ((evaluateHOLFiniteState s0 gprS24).1 = none → GprHpReady (evaluateHOLFiniteState s0 gprS24).2) by
    exact ⟨fun s hs hi hg => (H s hs hi hg).1, fun s hs hi hg => (H s hs hi hg).2⟩
  intro s0 hs0 ⟨⟨p0, hp0, hord0⟩, dn, dc, hdn0, hdc0, hdle, hdcap⟩ hg
  have hspan : heapEnd - heapBase = 251658240 := by unfold heapEnd heapBase; rfl
  let n' : BitVec 64 := dc * BitVec.ofNat 64 2 + BitVec.ofNat 64 1024
  have hn'_nat : n'.toNat = dc.toNat * 2 + 1024 := by
    simp only [n', BitVec.toNat_add, BitVec.toNat_mul, BitVec.toNat_ofNat]
    rw [Nat.mod_eq_of_lt (a := 2) (by decide), Nat.mod_eq_of_lt (a := 1024) (by decide),
      Nat.mod_eq_of_lt (by omega), Nat.mod_eq_of_lt (by omega)]
  have hargsA : evs s0 [.op .add [.panop .mul [lv (nm "dep_cap"), cw 2], cw 1024]] = some [.val (.word n')] := by
    have hmul : ev s0 (.panop .mul [lv (nm "dep_cap"), cw 2]) = some (.val (.word (dc * BitVec.ofNat 64 2))) := by
      rw [ev_mul2 (ev_lv' hdc0) (ev_cw s0 2)]
    exact evs_cons (ev_add2 hmul (ev_cw s0 1024)) evs_nil
  revert hg
  unfold gprS24
  rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
  split
  · intro hg; exact absurd rfl hg.2
  · rename_i vsA hvsA
    have hvsA' : vsA = [.val (.word n')] := Option.some.inj (hvsA.symm.trans hargsA)
    subst hvsA'
    split
    · intro hg; exact absurd rfl hg.2
    · rename_i bdA calA rsA hlkA
      have hcodeA : lookupCodeHOLFinite guestCtx.code.lookup (nm "alloc") [.val (.word n')] = some (bdA, calA, rsA) := by
        rw [← hs0.1]; exact hlkA
      split
      · intro hg; exact absurd rfl hg.1
      · rename_i hclk0
        have hceA : InCtx (callEntryStateHOLFinite s0 calA) guestCtx := hs0
        have hclk_ce : (callEntryStateHOLFinite s0 calA).clock + 1 = s0.clock := by
          simp only [callEntryStateHOLFinite]; omega
        cases hbdA : evaluateHOLFiniteState (callEntryStateHOLFinite s0 calA) bdA with
        | mk rA st1 =>
          dsimp only
          cases rA with
          | none => intro hg; exact absurd rfl hg.2
          | some rA =>
            cases rA with
            | returned v1 =>
              dsimp only
              split
              · rename_i hsh1
                intro hg
                have hclkA := hAlloc _ _ _ _ hcodeA _ hceA (by rw [hbdA]; simp [Good])
                rw [hbdA] at hclkA; dsimp only at hclkA
                obtain ⟨-, -, p1, hp1, hord1, hmono1, hret1⟩ :=
                  hSpA _ _ _ _ hcodeA _ hceA rfl (.returned v1) (by rw [hbdA]) (by simp [Good]) n' p0 rfl hp0 hord0
                rw [hbdA] at hp1; dsimp only at hp1
                obtain ⟨q, rfl, -, hlive1, hfresh1⟩ := hret1 v1 rfl
                have ⟨hadv, hle1⟩ := alloc_hp_advance' hord1 hmono1 hlive1 hfresh1
                have hn'_le : n'.toNat ≤ heapEnd - heapBase := by have := hord0.1; omega
                -- Now analyze `gprS25` from `s1 = setVarHOLFinite (nm "nd") (.val (.word q)) { st1 with locals := s0.locals }`
                let s1 : State σ := setVarHOLFinite (nm "nd") (.val (.word q)) { st1 with locals := s0.locals }
                have hs1 : InCtx s1 guestCtx := by have := inCtx_eval hceA bdA; rwa [hbdA] at this
                have hp_s1 : ptrsOf s1 = some p1 := hp1
                have hdn1 : s1.locals.lookup (nm "dep_n") = some (.val (.word dn)) := by
                  simp only [s1, setVarHOLFinite]; rw [lookup_update_ne _ _ (by decide)]; exact hdn0
                have hdc1 : s1.locals.lookup (nm "dep_cap") = some (.val (.word dc)) := by
                  simp only [s1, setVarHOLFinite]; rw [lookup_update_ne _ _ (by decide)]; exact hdc0
                have hnd1 : s1.locals.lookup (nm "nd") = some (.val (.word q)) := by
                  simp only [s1, setVarHOLFinite]; exact lookup_update_self _ _ _
                -- Evaluate `gprS25 = seq (callD memcpy [nd, dep, dep_n]) gprS26`
                have hmc_cost : Inv.CostP σ guestCtx (fun t => t = s1)
                    (callD (nm "memcpy") [lv (nm "nd"), lv (nm "dep"), lv (nm "dep_n")]) (1 + (dn.toNat + 15) + 0) := by
                  have hMcDn := memcpy_linear (σ := σ) (X := guestCtx) guestCtx_code (M := dn.toNat) (by omega)
                  refine Inv.costP_call hMcDn ?_ (fun _ _ _ _ h => by cases h)
                  rintro t _ rfl vsM hvsM _
                  obtain ⟨v1', vs1, rfl, -, hr1⟩ := evs_cons_inv hvsM
                  obtain ⟨v2', vs2, rfl, -, hr2⟩ := evs_cons_inv hr1
                  obtain ⟨v3', vs3, rfl, h3, hr3⟩ := evs_cons_inv hr2
                  rw [evs_nil] at hr3; cases hr3
                  rw [ev_lv' hdn1] at h3; cases h3
                  exact ⟨dn, rfl, le_refl _⟩
                have hmc_gl : GlobKeep σ guestCtx (callD (nm "memcpy") [lv (nm "nd"), lv (nm "dep"), lv (nm "dep_n")]) :=
                  noGlobB_sound (safe := [nm "memcpy"])
                    (fun f hf => by simp only [List.contains_cons, List.contains_nil, Bool.or_false, beq_iff_eq] at hf; subst hf; exact memcpy_globKeep)
                    _ (by decide_cbv)
                have hmc_loc : ∀ t : State σ, InCtx t guestCtx → Good (evaluateHOLFiniteState t (callD (nm "memcpy") [lv (nm "nd"), lv (nm "dep"), lv (nm "dep_n")])).1 →
                    (evaluateHOLFiniteState t (callD (nm "memcpy") [lv (nm "nd"), lv (nm "dep"), lv (nm "dep_n")])).1 = none →
                    (evaluateHOLFiniteState t (callD (nm "memcpy") [lv (nm "nd"), lv (nm "dep"), lv (nm "dep_n")])).2.locals = t.locals := by
                  intro t _ hgm hrn
                  revert hgm hrn
                  unfold callD; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
                  split
                  · intro hgm _; exact absurd rfl hgm.2
                  · split
                    · intro hgm _; exact absurd rfl hgm.2
                    · split
                      · intro hgm _; exact absurd rfl hgm.1
                      · cases evaluateHOLFiniteState (callEntryStateHOLFinite t _) _ with
                        | mk r1 st =>
                          cases r1 with
                          | none => intro hgm _; exact absurd rfl hgm.2
                          | some r =>
                            cases r with
                            | returned v =>
                              dsimp only; split
                              · intro _ _; rfl
                              · intro hgm _; exact absurd rfl hgm.2
                            | exception _ _ => intro _ hrn; cases hrn
                            | finalFfi _ => intro _ hrn; cases hrn
                            | timeOut => intro hgm _; exact absurd rfl hgm.1
                            | error => intro hgm _; exact absurd rfl hgm.2
                            | «break» => intro hgm _; exact absurd rfl hgm.2
                            | «continue» => intro hgm _; exact absurd rfl hgm.2
                -- Now unpack `evaluateHOLFiniteState s1 gprS25`
                change s0.clock + hpPot { (evaluateHOLFiniteState s1 gprS25).2 with
                    locals := (evaluateHOLFiniteState s1 gprS25).2.locals.resVarEq (nm "nd", s0.locals.lookup (nm "nd")) } ≤
                  (evaluateHOLFiniteState s1 gprS25).2.clock + hpPot s0 + 19 ∧
                  ((evaluateHOLFiniteState s1 gprS25).1 = none →
                    GprHpReady { (evaluateHOLFiniteState s1 gprS25).2 with
                      locals := (evaluateHOLFiniteState s1 gprS25).2.locals.resVarEq (nm "nd", s0.locals.lookup (nm "nd")) })
                revert hg
                change Good (evaluateHOLFiniteState s1 gprS25).1 → _
                unfold gprS25
                rw [evaluateHOLFiniteState_eq_evaluate_def s1 (.seq _ gprS26)]; dsimp only
                cases hmc : evaluateHOLFiniteState s1 (callD (nm "memcpy") [lv (nm "nd"), lv (nm "dep"), lv (nm "dep_n")]) with
                | mk rM st2 =>
                  dsimp only
                  cases rM with
                  | none =>
                    intro hg2
                    have hclkM := hmc_cost s1 hs1 rfl (by rw [hmc]; simp [Good])
                    rw [hmc] at hclkM; dsimp only at hclkM
                    have hglM : st2.globals = s1.globals := by
                      have := hmc_gl s1 hs1 (by rw [hmc]; simp [Good]); rwa [hmc] at this
                    have hlocM : st2.locals = s1.locals := by
                      have := hmc_loc s1 hs1 (by rw [hmc]; simp [Good]) (by rw [hmc]); rwa [hmc] at this
                    have hst2 : InCtx st2 guestCtx := by
                      have := inCtx_eval hs1 (callD (nm "memcpy") [lv (nm "nd"), lv (nm "dep"), lv (nm "dep_n")])
                      rwa [hmc] at this
                    -- Now `gprS26`: two local assignments!
                    have hclk26 : st2.clock ≤ (evaluateHOLFiniteState st2 gprS26).2.clock := by
                      have := cost_seq (cost_assign (σ := σ) (X := guestCtx) .local (nm "dep") (lv (nm "nd")))
                        (cost_assign (σ := σ) (X := guestCtx) .local (nm "dep_cap") (.op .add [.panop .mul [lv (nm "dep_cap"), cw 2], cw 1024]))
                        st2 hst2 hg2
                      unfold gprS26; omega
                    have hgl26 : (evaluateHOLFiniteState st2 gprS26).2.globals = st2.globals := by
                      have := noGlobB_sound (X := guestCtx) (safe := []) (fun _ h => by simp at h) gprS26 (by decide_cbv)
                        st2 hst2 hg2
                      exact this
                    have hpt_end : ptrsOf (evaluateHOLFiniteState st2 gprS26).2 = some p1 := by
                      rw [Spec.Mpt.ptrsOf_frame hgl26, Spec.Mpt.ptrsOf_frame hglM]; exact hp_s1
                    have hpot0 : hpPot s0 = heapEnd - p0.hp := by unfold hpPot; rw [hp0]
                    have hpot_end : hpPot { (evaluateHOLFiniteState st2 gprS26).2 with
                        locals := (evaluateHOLFiniteState st2 gprS26).2.locals.resVarEq (nm "nd", s0.locals.lookup (nm "nd")) } =
                        heapEnd - p1.hp := by
                      change hpPot (evaluateHOLFiniteState st2 gprS26).2 = _; unfold hpPot; rw [hpt_end]
                    have hclk_s1 : s1.clock = st1.clock := rfl
                    refine ⟨by dsimp only; rw [hpot0, hpot_end]; omega, fun hr26 => ?_⟩
                    -- Compute `dep_n` and `dep_cap` after `gprS26`!
                    have h26_ev : HoareG σ guestCtx (fun t => t = st2) gprS26 (fun r t => r = none →
                        t.locals.lookup (nm "dep_n") = some (.val (.word dn)) ∧
                        t.locals.lookup (nm "dep_cap") = some (.val (.word n'))) := by
                      unfold gprS26
                      refine hoareG_seq (R := fun r t => r = none ∧
                          t.locals.lookup (nm "dep_n") = some (.val (.word dn)) ∧
                          t.locals.lookup (nm "dep_cap") = some (.val (.word dc))) ?_
                        (fun _ _ _ hr _ h => absurd h.1 hr) ?_
                      · refine hoareG_assign fun t _ ht v hv _ => ?_
                        subst ht
                        refine ⟨rfl, ?_, ?_⟩
                        · simp only [setVarHOLFinite]; rw [lookup_update_ne _ _ (by decide), hlocM]; exact hdn1
                        · simp only [setVarHOLFinite]; rw [lookup_update_ne _ _ (by decide), hlocM]; exact hdc1
                      · refine hoareG_assign fun t _ ⟨_, hdnt, hdct⟩ v hv _ _ => ?_
                        have hv' : ev t (.op .add [.panop .mul [lv (nm "dep_cap"), cw 2], cw 1024]) = some (.val (.word n')) :=
                          ev_add2 (ev_mul2 (ev_lv' hdct) (ev_cw t 2)) (ev_cw t 1024)
                        have heq : v = .val (.word n') := Option.some.inj (hv.symm.trans hv')
                        subst heq
                        refine ⟨?_, ?_⟩
                        · simp only [setVarHOLFinite]; rw [lookup_update_ne _ _ (by decide)]; exact hdnt
                        · simp only [setVarHOLFinite]; exact lookup_update_self _ _ _
                    have ⟨hdn_f, hdc_f⟩ := h26_ev st2 hst2 rfl hg2 hr26
                    refine ⟨⟨p1, hpt_end, hord1⟩, dn, n', ?_, ?_, by omega, hn'_le⟩
                    · dsimp only; rw [lookup_resVarEq_ne _ _ (by decide)]; exact hdn_f
                    · dsimp only; rw [lookup_resVarEq_ne _ _ (by decide)]; exact hdc_f
                  | some rM =>
                    intro hgM
                    have hclkM := hmc_cost s1 hs1 rfl (by rw [hmc]; exact hgM)
                    rw [hmc] at hclkM; dsimp only at hclkM
                    have hglM : st2.globals = s1.globals := by
                      have := hmc_gl s1 hs1 (by rw [hmc]; exact hgM); rwa [hmc] at this
                    have hpt_end : ptrsOf st2 = some p1 := by rw [Spec.Mpt.ptrsOf_frame hglM]; exact hp_s1
                    have hpot0 : hpPot s0 = heapEnd - p0.hp := by unfold hpPot; rw [hp0]
                    have hpot_end : hpPot { st2 with locals := st2.locals.resVarEq (nm "nd", s0.locals.lookup (nm "nd")) } =
                        heapEnd - p1.hp := by
                      change hpPot st2 = _; unfold hpPot; rw [hpt_end]
                    have hclk_s1 : s1.clock = st1.clock := rfl
                    exact ⟨by dsimp only; rw [hpot0, hpot_end]; omega, fun h => by cases h⟩
              · intro hg; exact absurd rfl hg.2
            | exception e v =>
              intro _
              have hclkA := hAlloc _ _ _ _ hcodeA _ hceA (by rw [hbdA]; simp [Good])
              rw [hbdA] at hclkA; dsimp only at hclkA
              obtain ⟨-, -, p1, hp1, -, hmono1, -⟩ :=
                hSpA _ _ _ _ hcodeA _ hceA rfl (.exception e v) (by rw [hbdA]) (by simp [Good]) n' p0 rfl hp0 hord0
              rw [hbdA] at hp1; dsimp only at hp1
              have hpot : hpPot (emptyLocalsHOLFinite st1) ≤ hpPot s0 := by
                change hpPot st1 ≤ hpPot s0; unfold hpPot; rw [hp0, hp1]; dsimp only; have := hmono1.1; omega
              refine ⟨?_, fun h => by cases h⟩
              dsimp only [emptyLocalsHOLFinite] at hpot ⊢; omega
            | finalFfi e =>
              intro _
              have hclkA := hAlloc _ _ _ _ hcodeA _ hceA (by rw [hbdA]; simp [Good])
              rw [hbdA] at hclkA; dsimp only at hclkA
              obtain ⟨-, -, p1, hp1, -, hmono1, -⟩ :=
                hSpA _ _ _ _ hcodeA _ hceA rfl (.finalFfi e) (by rw [hbdA]) (by simp [Good]) n' p0 rfl hp0 hord0
              rw [hbdA] at hp1; dsimp only at hp1
              have hpot : hpPot (emptyLocalsHOLFinite st1) ≤ hpPot s0 := by
                change hpPot st1 ≤ hpPot s0; unfold hpPot; rw [hp0, hp1]; dsimp only; have := hmono1.1; omega
              refine ⟨?_, fun h => by cases h⟩
              dsimp only [emptyLocalsHOLFinite] at hpot ⊢; omega
            | timeOut => intro hg; exact absurd rfl hg.1
            | error => intro hg; exact absurd rfl hg.2
            | «break» => intro hg; exact absurd rfl hg.2
            | «continue» => intro hg; exact absurd rfl hg.2

private theorem gprS23_hpCost : HpCostP σ guestCtx GprHpInv gprS23 19 :=
  hpCostP_mono (hpCostP_ite (hpCostP_pre gprS24_hpCost_and_hoare.1 (fun _ _ h => h.1)) hpCostP_skip) (by omega)

private theorem gprS23_hoare : HoareG σ guestCtx GprHpInv gprS23 (fun r t => r = none → GprHpReady t) := by
  unfold gprS23
  refine hoareG_ite (hoareG_pre gprS24_hpCost_and_hoare.2 (fun _ _ h => h.1)) ?_
  refine hoareG_skip fun s _ ⟨⟨hpt, dn, dc, hdn, hdc, hdle, hdcap⟩, hf⟩ _ => ?_
  have hspan : heapEnd - heapBase = 251658240 := by unfold heapEnd heapBase; rfl
  have hev : ev s (.cmp .lower (lv (nm "dep_cap")) (.op .add [lv (nm "dep_n"), cw 192])) =
      some (.val (.word (if Flapjack.Compiler.Encoders.Asm.wordCmpHOL .lower dc (dn + BitVec.ofNat 64 192) then 1 else 0))) :=
    ev_cmp (ev_lv' hdc) (ev_add2 (ev_lv' hdn) (ev_cw s 192))
  rw [hev] at hf
  simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hf
  have hcmp : Flapjack.Compiler.Encoders.Asm.wordCmpHOL .lower dc (dn + BitVec.ofNat 64 192) = false := by
    cases h : Flapjack.Compiler.Encoders.Asm.wordCmpHOL .lower dc (dn + BitVec.ofNat 64 192)
    · rfl
    · rw [h] at hf; simp at hf
  simp only [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, decide_eq_false_iff_not, BitVec.lt_def,
    BitVec.toNat_add, BitVec.toNat_ofNat] at hcmp
  rw [Nat.mod_eq_of_lt (a := 192) (by decide), Nat.mod_eq_of_lt (by omega)] at hcmp
  exact ⟨hpt, dn, dc, hdn, hdc, by omega, hdcap⟩

private theorem gprS27_hpCost : HpCostP σ guestCtx GprHpReady gprS27 (1 + eddPrice) := by
  unfold gprS27
  refine hpCostP_mono (hpCostP_seq (R := fun _ => True) (hpCostP_callD edd_hpCallee fun _ _ h _ _ _ => h.1)
    (fun _ _ _ _ _ => trivial) hpCostP_assign_local) (by omega)

private theorem gprS27_hoare : HoareG σ guestCtx GprHpReady gprS27 (fun r t => r = none → GprHpInv t) := by
  unfold gprS27
  refine hoareG_seq (R := fun r t => r = none → GprHpReady t) ?_
    (fun _ _ _ hr _ _ h => absurd h hr) ?_
  · intro s hs hR hg
    revert hg; unfold callD; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    split
    · intro hg; exact absurd rfl hg.2
    · rename_i vs _
      split
      · intro hg; exact absurd rfl hg.2
      · rename_i body callee rs hlk
        have hlkX : lookupCodeHOLFinite guestCtx.code.lookup (nm "extract_deposit_data") vs = some (body, callee, rs) := by
          rw [← hs.1]; exact hlk
        split
        · intro hg; exact absurd rfl hg.1
        · cases hbd : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
          | mk r1 st =>
            cases r1 with
            | none => intro hg; exact absurd rfl hg.2
            | some r =>
              cases r with
              | returned v =>
                dsimp only; split
                · intro _ _
                  have hpt := edd_ptrsKeep vs body callee rs hlkX (callEntryStateHOLFinite s callee) hs hR.1 (by rw [hbd]; simp [Good])
                  rw [hbd] at hpt; dsimp only at hpt
                  obtain ⟨⟨p, hp, hord⟩, dn, dc, hdn, hdc, h1, h2⟩ := hR
                  exact ⟨⟨p, by change ptrsOf st = _; rw [hpt]; exact hp, hord⟩, dn, dc, hdn, hdc, h1, h2⟩
                · intro hg; exact absurd rfl hg.2
              | exception _ _ => intro _ h; cases h
              | finalFfi _ => intro _ h; cases h
              | timeOut => intro hg; exact absurd rfl hg.1
              | error => intro hg; exact absurd rfl hg.2
              | «break» => intro hg; exact absurd rfl hg.2
              | «continue» => intro hg; exact absurd rfl hg.2
  · refine hoareG_pre (P := GprHpReady) ?_ (fun _ _ h => h rfl)
    refine hoareG_assign fun s _ ⟨hpt, dn, dc, hdn, hdc, h1, h2⟩ v hv _ _ => ?_
    have hspan : heapEnd - heapBase = 251658240 := by unfold heapEnd heapBase; rfl
    have hv' : ev s (.op .add [lv (nm "dep_n"), cw 192]) = some (.val (.word (dn + BitVec.ofNat 64 192))) :=
      ev_add2 (ev_lv' hdn) (ev_cw s 192)
    have heq : v = .val (.word (dn + BitVec.ofNat 64 192)) := Option.some.inj (hv.symm.trans hv')
    subst heq
    have hadd : (dn + BitVec.ofNat 64 192).toNat = dn.toNat + 192 := by
      rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (a := 192) (by decide), Nat.mod_eq_of_lt (by omega)]
    refine ⟨hpt, dn + BitVec.ofNat 64 192, dc, ?_, ?_, by omega, h2⟩
    · simp only [setVarHOLFinite]; exact lookup_update_self _ _ _
    · simp only [setVarHOLFinite]; rw [lookup_update_ne _ _ (by decide)]; exact hdc

private theorem gprS22_hpCost : HpCostP σ guestCtx GprHpInv gprS22 (19 + (1 + eddPrice)) := by
  unfold gprS22
  exact hpCostP_seq gprS23_hpCost (fun s hs hi ht => gprS23_hoare s hs hi (good_of_tracked' ht)) gprS27_hpCost

private theorem gprS22_hoare : HoareG σ guestCtx GprHpInv gprS22 (fun r t => r = none → GprHpInv t) := by
  unfold gprS22
  exact hoareG_seq gprS23_hoare (fun _ _ _ hr _ _ h => absurd h hr)
    (hoareG_pre gprS27_hoare fun _ _ h => h rfl)

private theorem gprS21_hpCost : HpCostP σ guestCtx GprHpInv gprS21 (19 + (1 + eddPrice)) :=
  hpCostP_mono (hpCostP_ite (hpCostP_pre gprS22_hpCost (fun _ _ h => h.1)) hpCostP_skip) (by omega)

private theorem gprS21_hoare : HoareG σ guestCtx GprHpInv gprS21 (fun r t => r = none → GprHpInv t) := by
  unfold gprS21
  exact hoareG_ite (hoareG_pre gprS22_hoare (fun _ _ h => h.1)) (hoareG_skip fun _ _ h _ => h.1)

private theorem memeq_spec_gl : FunSpec σ guestCtx (nm "memeq") (fun _ s r st => Good (some r) → st.globals = s.globals) :=
  fun vs body callee rs hl s hs _ r hr hg => memeq_globKeep vs body callee rs hl s hs (by rw [hr]; exact hg)

private theorem gprS20_hpCost : HpCostP σ guestCtx GprHpInv gprS20 (1 + 19 + (19 + (1 + eddPrice))) := by
  unfold gprS20
  refine hpCostP_decCall memeq_small_hpCallee ?_ memeq_spec_gl ?_
  · intro s _ _ vs hvs _
    obtain ⟨v1, vs1, rfl, -, hr1⟩ := evs_cons_inv hvs
    obtain ⟨v2, vs2, rfl, -, hr2⟩ := evs_cons_inv hr1
    obtain ⟨v3, vs3, rfl, h3, hr3⟩ := evs_cons_inv hr2
    rw [evs_nil] at hr3; cases hr3
    rw [ev_cw] at h3; cases h3
    exact ⟨BitVec.ofNat 64 32, rfl, by decide⟩
  · intro s _ ⟨⟨p, hp, hord⟩, dn, dc, hdn, hdc, h1, h2⟩ _ _ _ v st hR _ _
    refine hpCostP_pre gprS21_hpCost ?_
    rintro t _ rfl
    have hgl : st.globals = s.globals := hR (by simp [Good])
    refine ⟨⟨p, by change ptrsOf st = _; rw [Spec.Mpt.ptrsOf_frame hgl]; exact hp, hord⟩, dn, dc, ?_, ?_, h1, h2⟩
    · simp only [setVarHOLFinite]; rw [lookup_update_ne _ _ (by decide)]; exact hdn
    · simp only [setVarHOLFinite]; rw [lookup_update_ne _ _ (by decide)]; exact hdc

private theorem gprS20_hoare : HoareG σ guestCtx GprHpInv gprS20 (fun r t => r = none → GprHpInv t) := by
  intro s hs hI hg
  revert hg; unfold gprS20; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
  split
  · intro hg; exact absurd rfl hg.2
  · rename_i vs _
    split
    · intro hg; exact absurd rfl hg.2
    · rename_i body callee rs hlk
      have hlkX : lookupCodeHOLFinite guestCtx.code.lookup (nm "memeq") vs = some (body, callee, rs) := by
        rw [← hs.1]; exact hlk
      split
      · intro hg; exact absurd rfl hg.1
      · cases hbd : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
        | mk r1 st =>
          dsimp only
          cases r1 with
          | none => intro hg; exact absurd rfl hg.2
          | some r =>
            cases r with
            | returned v =>
              dsimp only; split
              · intro hg
                have hgl : st.globals = s.globals := by
                  have := memeq_globKeep vs body callee rs hlkX (callEntryStateHOLFinite s callee) hs (by rw [hbd]; simp [Good]); rwa [hbd] at this
                have hst : InCtx st guestCtx := by have := inCtx_eval (s := callEntryStateHOLFinite s callee) hs body; rwa [hbd] at this
                obtain ⟨⟨p, hp, hord⟩, dn, dc, hdn, hdc, h1, h2⟩ := hI
                have hI' : GprHpInv (setVarHOLFinite (nm "sig") v { st with locals := s.locals }) :=
                  ⟨⟨p, by change ptrsOf st = _; rw [Spec.Mpt.ptrsOf_frame hgl]; exact hp, hord⟩, dn, dc,
                   by simp only [setVarHOLFinite]; rw [lookup_update_ne _ _ (by decide)]; exact hdn,
                   by simp only [setVarHOLFinite]; rw [lookup_update_ne _ _ (by decide)]; exact hdc, h1, h2⟩
                intro hr
                obtain ⟨hpt', dn', dc', hdn', hdc', h1', h2'⟩ :=
                  gprS21_hoare (setVarHOLFinite (nm "sig") v { st with locals := s.locals }) hst hI' hg hr
                exact ⟨hpt', dn', dc',
                  by dsimp only; rw [lookup_resVarEq_ne _ _ (by decide)]; exact hdn',
                  by dsimp only; rw [lookup_resVarEq_ne _ _ (by decide)]; exact hdc', h1', h2'⟩
              · intro hg; exact absurd rfl hg.2
            | exception _ _ => intro _ h; cases h
            | finalFfi _ => intro _ h; cases h
            | timeOut => intro hg; exact absurd rfl hg.1
            | error => intro hg; exact absurd rfl hg.2
            | «break» => intro hg; exact absurd rfl hg.2
            | «continue» => intro hg; exact absurd rfl hg.2

private theorem gprS19_hpCost : HpCostP σ guestCtx GprHpInv gprS19 (1 + 19 + (19 + (1 + eddPrice))) :=
  hpCostP_mono (hpCostP_ite (hpCostP_pre gprS20_hpCost (fun _ _ h => h.1)) hpCostP_skip) (by omega)

private theorem gprS19_hoare : HoareG σ guestCtx GprHpInv gprS19 (fun r t => r = none → GprHpInv t) := by
  unfold gprS19
  exact hoareG_ite (hoareG_pre gprS20_hoare (fun _ _ h => h.1)) (hoareG_skip fun _ _ h _ => h.1)

private theorem gprS18_hpCost : HpCostP σ guestCtx GprHpInv gprS18 (1 + 19 + (19 + (1 + eddPrice))) :=
  hpCostP_mono (hpCostP_ite (hpCostP_pre gprS19_hpCost (fun _ _ h => h.1)) hpCostP_skip) (by omega)

private theorem gprS18_hoare : HoareG σ guestCtx GprHpInv gprS18 (fun r t => r = none → GprHpInv t) := by
  unfold gprS18
  exact hoareG_ite (hoareG_pre gprS19_hoare (fun _ _ h => h.1)) (hoareG_skip fun _ _ h _ => h.1)

private theorem gprS17_hpCost : HpCostP σ guestCtx GprHpInv gprS17 (1 + 19 + (19 + (1 + eddPrice))) := by
  unfold gprS17
  exact hpCostP_mono (hpCostP_seq (R := fun _ => True) gprS18_hpCost (fun _ _ _ _ _ => trivial) hpCostP_assign_local) (by omega)

private theorem gprS17_hoare : HoareG σ guestCtx GprHpInv gprS17 (fun r t => r = none → GprHpInv t) := by
  unfold gprS17
  refine hoareG_seq gprS18_hoare (fun _ _ _ hr _ _ h => absurd h hr) ?_
  refine hoareG_pre (P := GprHpInv) ?_ (fun _ _ h => h rfl)
  refine hoareG_assign fun s _ ⟨hpt, dn, dc, hdn, hdc, h1, h2⟩ _ _ _ _ =>
    ⟨hpt, dn, dc,
      by simp only [setVarHOLFinite]; rw [lookup_update_ne _ _ (by decide)]; exact hdn,
      by simp only [setVarHOLFinite]; rw [lookup_update_ne _ _ (by decide)]; exact hdc, h1, h2⟩

/-- Amortized inner-loop body cost (`518` ticks vs `115,052` before!). -/
abbrev bG16Amort : Nat := 1 + 19 + (1 + 19 + (19 + (1 + eddPrice)))

theorem gprS16_hpCost : HpCostP σ guestCtx GprHpInv gprS16 bG16Amort := by
  unfold gprS16
  refine hpCostP_mono (B1 := 1 + 19 + (1 + 19 + (19 + (1 + eddPrice)))) (hpCostP_decCall memeq_small_hpCallee ?_ memeq_spec_gl ?_) (by decide)
  · intro s _ _ vs hvs _
    obtain ⟨v1, vs1, rfl, -, hr1⟩ := evs_cons_inv hvs
    obtain ⟨v2, vs2, rfl, -, hr2⟩ := evs_cons_inv hr1
    obtain ⟨v3, vs3, rfl, h3, hr3⟩ := evs_cons_inv hr2
    rw [evs_nil] at hr3; cases hr3
    rw [ev_cw] at h3; cases h3
    exact ⟨BitVec.ofNat 64 20, rfl, by decide⟩
  · intro s _ ⟨⟨p, hp, hord⟩, dn, dc, hdn, hdc, h1, h2⟩ _ _ _ v st hR _ _
    refine hpCostP_pre gprS17_hpCost ?_
    rintro t _ rfl
    have hgl : st.globals = s.globals := hR (by simp [Good])
    refine ⟨⟨p, by change ptrsOf st = _; rw [Spec.Mpt.ptrsOf_frame hgl]; exact hp, hord⟩, dn, dc, ?_, ?_, h1, h2⟩
    · simp only [setVarHOLFinite]; rw [lookup_update_ne _ _ (by decide)]; exact hdn
    · simp only [setVarHOLFinite]; rw [lookup_update_ne _ _ (by decide)]; exact hdc

private theorem gprS16_hoare : HoareG σ guestCtx GprHpInv gprS16 (fun r t => r = none → GprHpInv t) := by
  intro s hs hI hg
  revert hg; unfold gprS16; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
  split
  · intro hg; exact absurd rfl hg.2
  · rename_i vs _
    split
    · intro hg; exact absurd rfl hg.2
    · rename_i body callee rs hlk
      have hlkX : lookupCodeHOLFinite guestCtx.code.lookup (nm "memeq") vs = some (body, callee, rs) := by
        rw [← hs.1]; exact hlk
      split
      · intro hg; exact absurd rfl hg.1
      · cases hbd : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
        | mk r1 st =>
          dsimp only
          cases r1 with
          | none => intro hg; exact absurd rfl hg.2
          | some r =>
            cases r with
            | returned v =>
              dsimp only; split
              · intro hg
                have hgl : st.globals = s.globals := by
                  have := memeq_globKeep vs body callee rs hlkX (callEntryStateHOLFinite s callee) hs (by rw [hbd]; simp [Good]); rwa [hbd] at this
                have hst : InCtx st guestCtx := by have := inCtx_eval (s := callEntryStateHOLFinite s callee) hs body; rwa [hbd] at this
                obtain ⟨⟨p, hp, hord⟩, dn, dc, hdn, hdc, h1, h2⟩ := hI
                have hI' : GprHpInv (setVarHOLFinite (nm "isdep") v { st with locals := s.locals }) :=
                  ⟨⟨p, by change ptrsOf st = _; rw [Spec.Mpt.ptrsOf_frame hgl]; exact hp, hord⟩, dn, dc,
                   by simp only [setVarHOLFinite]; rw [lookup_update_ne _ _ (by decide)]; exact hdn,
                   by simp only [setVarHOLFinite]; rw [lookup_update_ne _ _ (by decide)]; exact hdc, h1, h2⟩
                intro hr
                obtain ⟨hpt', dn', dc', hdn', hdc', h1', h2'⟩ :=
                  gprS17_hoare (setVarHOLFinite (nm "isdep") v { st with locals := s.locals }) hst hI' hg hr
                exact ⟨hpt', dn', dc',
                  by dsimp only; rw [lookup_resVarEq_ne _ _ (by decide)]; exact hdn',
                  by dsimp only; rw [lookup_resVarEq_ne _ _ (by decide)]; exact hdc', h1', h2'⟩
              · intro hg; exact absurd rfl hg.2
            | exception _ _ => intro _ h; cases h
            | finalFfi _ => intro _ h; cases h
            | timeOut => intro hg; exact absurd rfl hg.1
            | error => intro hg; exact absurd rfl hg.2
            | «break» => intro hg; exact absurd rfl hg.2
            | «continue» => intro hg; exact absurd rfl hg.2

private theorem gprS15_hpCost : HpCostP σ guestCtx GprHpInv gprS15 bG16Amort := by
  unfold gprS15
  refine hpCostP_dec fun s _ ⟨hpt, dn, dc, hdn, hdc, h1, h2⟩ v _ _ => ?_
  refine hpCostP_pre gprS16_hpCost ?_
  rintro t _ rfl
  exact ⟨hpt, dn, dc,
    by simp only [setVarHOLFinite]; rw [lookup_update_ne _ _ (by decide)]; exact hdn,
    by simp only [setVarHOLFinite]; rw [lookup_update_ne _ _ (by decide)]; exact hdc, h1, h2⟩

private theorem gprS15_hoare : HoareG σ guestCtx GprHpInv gprS15 (fun r t => r = none → GprHpInv t) := by
  unfold gprS15
  refine hoareG_dec fun s _ ⟨hpt, dn, dc, hdn, hdc, h1, h2⟩ v _ _ => ?_
  refine hoareG_conseq gprS16_hoare ?_ ?_
  · rintro t _ rfl
    exact ⟨hpt, dn, dc,
      by simp only [setVarHOLFinite]; rw [lookup_update_ne _ _ (by decide)]; exact hdn,
      by simp only [setVarHOLFinite]; rw [lookup_update_ne _ _ (by decide)]; exact hdc, h1, h2⟩
  · intro r t _ _ h hr
    obtain ⟨hpt', dn', dc', hdn', hdc', h1', h2'⟩ := h hr
    exact ⟨hpt', dn', dc',
      by dsimp only; rw [lookup_resVarEq_ne _ _ (by decide)]; exact hdn',
      by dsimp only; rw [lookup_resVarEq_ne _ _ (by decide)]; exact hdc', h1', h2'⟩

def noLoopCtrlB : ProgHOL 64 → Bool
  | .skip | .assign _ _ _ | .store _ _ | .store32 _ _ | .storeByte _ _ | .return _ | .raise _ _ | .while _ _ | .tick | .annot _ _ => true
  | .seq a b | .ite _ a b => noLoopCtrlB a && noLoopCtrlB b
  | .dec _ _ _ k | .decCall _ _ _ _ k => noLoopCtrlB k
  | .call none _ _ => true
  | .call (some (_, none)) _ _ => true
  | .call (some (_, some _)) _ _ => false
  | .break | .continue | .primitive _ _ _ | .extCall _ _ _ _ _ | .shMemLoad _ _ _ _ | .shMemStore _ _ _ => false

private theorem noLoopCtrl_while {c : ExpHOL 64} {body : ProgHOL 64} :
    ∀ s : State σ, (evaluateHOLFiniteState s (.while c body)).1 ≠ some .break ∧
      (evaluateHOLFiniteState s (.while c body)).1 ≠ some .continue := by
  intro s
  suffices ∀ k (t : State σ), t.clock ≤ k →
      (evaluateHOLFiniteState t (.while c body)).1 ≠ some .break ∧
      (evaluateHOLFiniteState t (.while c body)).1 ≠ some .continue from
    this s.clock s (le_refl _)
  intro k
  induction k using Nat.strongRecOn with
  | ind k ih =>
    intro t hk
    rw [evaluateHOLFiniteState_eq_evaluate_def t (.while c body)]; dsimp only
    split
    · rename_i w _
      by_cases h0 : w = 0
      · subst h0; simp
      · rw [if_pos h0]
        split
        · simp
        · rename_i hclk0
          have hclk_lt : (decClockHOLFinite t).clock < k := by simp only [decClockHOLFinite]; omega
          cases hbd : evaluateHOLFiniteState (decClockHOLFinite t) body with
          | mk r1 s1 =>
            dsimp only
            have hclk1 : s1.clock ≤ (decClockHOLFinite t).clock := by
              have := evaluateHOLFiniteState_clock_le (decClockHOLFinite t) body
              rwa [hbd] at this
            cases r1 with
            | none => exact ih s1.clock (by omega) s1 (le_refl _)
            | some r =>
              cases r with
              | «continue» => exact ih s1.clock (by omega) s1 (le_refl _)
              | «break» => simp
              | returned _ => simp
              | exception _ _ => simp
              | finalFfi _ => simp
              | timeOut => simp
              | error => simp
    · simp

private theorem noLoopCtrlB_sound : ∀ p, noLoopCtrlB p = true →
    ∀ s : State σ, (evaluateHOLFiniteState s p).1 ≠ some .break ∧
      (evaluateHOLFiniteState s p).1 ≠ some .continue
  | .break, h => by simp [noLoopCtrlB] at h
  | .continue, h => by simp [noLoopCtrlB] at h
  | .while _ _, _ => noLoopCtrl_while
  | .skip, _ => fun s => by rw [evaluateHOLFiniteState_eq_evaluate_def]; simp
  | .annot _ _, _ => fun s => by rw [evaluateHOLFiniteState_eq_evaluate_def]; simp
  | .tick, _ => fun s => by rw [evaluateHOLFiniteState_tick]; split <;> simp
  | .assign _ _ _, _ => fun s => by
      rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      repeat split
      all_goals (try split_ifs) <;> simp
  | .store _ _, _ => fun s => by
      rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      repeat split
      all_goals (try split_ifs) <;> simp
  | .store32 _ _, _ => fun s => by
      rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      repeat split
      all_goals (try split_ifs) <;> simp
  | .storeByte _ _, _ => fun s => by
      rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      repeat split
      all_goals (try split_ifs) <;> simp
  | .return _, _ => fun s => by
      rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      repeat split
      all_goals (try split_ifs) <;> simp
  | .raise _ _, _ => fun s => by
      rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      repeat split
      all_goals (try split_ifs) <;> simp
  | .primitive _ _ _, h => by simp [noLoopCtrlB] at h
  | .extCall _ _ _ _ _, h => by simp [noLoopCtrlB] at h
  | .shMemLoad _ _ _ _, h => by simp [noLoopCtrlB] at h
  | .shMemStore _ _ _, h => by simp [noLoopCtrlB] at h
  | .seq a b, h => by
      simp only [noLoopCtrlB, Bool.and_eq_true] at h
      have ha := noLoopCtrlB_sound a h.1
      have hb := noLoopCtrlB_sound b h.2
      intro s
      rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq a b)]; dsimp only
      cases h1 : evaluateHOLFiniteState s a with
      | mk r1 s1 =>
        dsimp only
        cases r1 with
        | none => exact hb s1
        | some r => have := ha s; rw [h1] at this; exact this
  | .ite c a b, h => by
      simp only [noLoopCtrlB, Bool.and_eq_true] at h
      have ha := noLoopCtrlB_sound a h.1
      have hb := noLoopCtrlB_sound b h.2
      intro s
      rw [evaluateHOLFiniteState_eq_evaluate_def s (.ite c a b)]; dsimp only
      split
      · split
        · exact hb s
        · exact ha s
      · simp
  | .dec x sh e k, h => by
      have hk := noLoopCtrlB_sound k h
      intro s
      rw [evaluateHOLFiniteState_eq_evaluate_def s (.dec x sh e k)]; dsimp only
      split
      · simp
      · rename_i v _
        split
        · exact hk (setVarHOLFinite x v s)
        · simp
  | .decCall x sh f args k, h => by
      have hk := noLoopCtrlB_sound k h
      intro s
      rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      split
      · simp
      · rename_i vs _
        split
        · simp
        · rename_i body callee rs _
          split
          · simp
          · cases evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
            | mk r1 st =>
              cases r1 with
              | none => simp
              | some r =>
                cases r with
                | returned v =>
                  dsimp only; split
                  · exact hk (setVarHOLFinite x v { st with locals := s.locals })
                  · simp
                | exception _ _ => simp
                | finalFfi _ => simp
                | timeOut => simp
                | error => simp
                | «break» => simp
                | «continue» => simp
  | .call none f args, _ => fun s => by
      rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      split
      · simp
      · rename_i vs _
        split
        · simp
        · rename_i body callee rs _
          split
          · simp
          · cases evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
            | mk r1 st =>
              cases r1 with
              | none => simp
              | some r =>
                cases r with
                | returned v => dsimp only; split <;> simp
                | exception _ _ => simp
                | finalFfi _ => simp
                | timeOut => simp
                | error => simp
                | «break» => simp
                | «continue» => simp
  | .call (some (rt, none)) f args, _ => fun s => by
      rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      split
      · simp
      · rename_i vs _
        split
        · simp
        · rename_i body callee rs _
          split
          · simp
          · cases evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
            | mk r1 st =>
              cases r1 with
              | none => simp
              | some r =>
                cases r with
                | returned v =>
                  dsimp only
                  cases rt with
                  | none => dsimp only; split <;> simp
                  | some dst => dsimp only; split <;> (try split) <;> simp
                | exception _ _ => simp
                | finalFfi _ => simp
                | timeOut => simp
                | error => simp
                | «break» => simp
                | «continue» => simp
  | .call (some (_, some _)) _ _, h => by simp [noLoopCtrlB] at h

private theorem noLoopCtrl_gprS15 : ∀ s : State σ,
    (evaluateHOLFiniteState s gprS15).1 ≠ some .break ∧
    (evaluateHOLFiniteState s gprS15).1 ≠ some .continue :=
  noLoopCtrlB_sound gprS15 (by decide_cbv)

private theorem noLoopCtrl_gprS9 : ∀ s : State σ,
    (evaluateHOLFiniteState s gprS9).1 ≠ some .break ∧
    (evaluateHOLFiniteState s gprS9).1 ≠ some .continue :=
  noLoopCtrlB_sound gprS9 (by decide_cbv)

/-- Stride-divided amortized while rule under `GprHpInv`. -/
private theorem hpCostP_while_ld_div {c : ExpHOL 64} {x base i : MlS} {k : Nat} {rest : ProgHOL 64} {B : Nat}
    (hk1 : 1 ≤ k) (hk2 : k ≤ 4096)
    (hb : HpCostP σ guestCtx GprHpInv (InitECandidate.Solver.AddrDec.ldBody x base i k rest) B)
    (hkeep : ∀ s : State σ, InCtx s guestCtx → GprHpInv s →
      Good (evaluateHOLFiniteState s (InitECandidate.Solver.AddrDec.ldBody x base i k rest)).1 →
      ((evaluateHOLFiniteState s (InitECandidate.Solver.AddrDec.ldBody x base i k rest)).1 = none ∨
       (evaluateHOLFiniteState s (InitECandidate.Solver.AddrDec.ldBody x base i k rest)).1 = some .continue) →
      GprHpInv (evaluateHOLFiniteState s (InitECandidate.Solver.AddrDec.ldBody x base i k rest)).2)
    (hsteps : stepsB i true (InitECandidate.Solver.AddrDec.ldBody x base i k rest) = true)
    (hkeeps : keepsB base (InitECandidate.Solver.AddrDec.ldBody x base i k rest) = true) :
    HpCostP σ guestCtx GprHpInv (.while c (InitECandidate.Solver.AddrDec.ldBody x base i k rest))
      (((2 ^ 35 + 8) / k + 2) * (B + 1)) := by
  obtain ⟨L, hL, ⟨lo, hdom⟩, -, hL35⟩ := guestCtx_bounded
  have hLs : L + alignSlack 64 ≤ 2 ^ 64 := by unfold addrStepMax at hL; omega
  have hsl : alignSlack 64 = 8 := by decide
  have hkN : (BitVec.ofNat 64 k).toNat = k := by
    rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]
  let Lw := L + alignSlack 64
  let addr := InitECandidate.Solver.AddrDec.strideAddr (σ := σ) base i k
  let μ : State σ → Nat := fun s =>
    match addr s with
    | some w => if (w - lo).toNat < Lw then (Lw - 1 - (w - lo).toNat) / k + 1 else 0
    | none => 0
  have hkp : 0 < k := by omega
  have hLw : Lw ≤ 2 ^ 35 + 8 := by simp only [Lw]; rw [hsl]; omega
  refine hpCostP_mono (hpCostP_while (I := GprHpInv) μ ((2 ^ 35 + 8) / k + 1)
    (fun _ h => h) (fun _ => rfl) (hpCostP_pre hb (fun _ _ h => h.1))
    (fun s hs hI ht hcomp => hkeep s hs hI.1 (good_of_tracked' ht) hcomp) ?_ ?_) (le_refl _)
  · intro s _ _ _
    simp only [μ]; split
    · rename_i w _; split
      · have : (Lw - 1 - (w - lo).toNat) / k ≤ (2 ^ 35 + 8) / k := Nat.div_le_div_right (by omega)
        omega
      · exact Nat.zero_le _
    · exact Nat.zero_le _
  · intro m s hs ⟨_, _, hm⟩ _ hcomp
    obtain ⟨R, I, hR, hI, hmem⟩ := InitECandidate.Solver.AddrDec.ld_hit hcomp
    have hw0 : addr s = some (R + I * BitVec.ofNat 64 k) := by
      unfold addr InitECandidate.Solver.AddrDec.strideAddr wordLocal; rw [hR, hI]
    have hoff := hit_offset hdom hLs (Or.inl (hs.2.1 ▸ hmem))
    have hI' := stepsB_sound (σ := σ) i true _ hsteps s I hI hcomp
    have hR' := keepsB_sound (σ := σ) base _ hkeeps s
      (by rcases hcomp with h | h <;> simp [LoopExit, h])
    have hw1 : addr (evaluateHOLFiniteState s (InitECandidate.Solver.AddrDec.ldBody x base i k rest)).2 =
        some ((R + I * BitVec.ofNat 64 k) + BitVec.ofNat 64 k) := by
      unfold addr InitECandidate.Solver.AddrDec.strideAddr wordLocal
      rw [hR', hR, hI']; simp only [stepFun, if_true]
      congr 1; rw [BitVec.add_mul, BitVec.add_assoc]; congr 2; simp
    rw [← hm]; simp only [μ, hw0, hw1]; rw [if_pos hoff]
    set w := R + I * BitVec.ofNat 64 k
    have e : w + BitVec.ofNat 64 k - lo = (w - lo) + BitVec.ofNat 64 k := by bv_omega
    have hadd_lt : (w - lo).toNat + k < 2 ^ 64 := by unfold addrStepMax at hL; omega
    have htoNat : (w + BitVec.ofNat 64 k - lo).toNat = (w - lo).toNat + k := by
      rw [e, BitVec.toNat_add, hkN, Nat.mod_eq_of_lt hadd_lt]
    split
    · rename_i hlt
      rw [htoNat] at hlt ⊢
      have hge : k ≤ Lw - 1 - (w - lo).toNat := by omega
      have hsub : Lw - 1 - ((w - lo).toNat + k) = (Lw - 1 - (w - lo).toNat) - k := by omega
      rw [hsub]
      have h1 : ((Lw - 1 - (w - lo).toNat) - k + k) / k =
          ((Lw - 1 - (w - lo).toNat) - k) / k + 1 := Nat.add_div_right _ hkp
      rw [Nat.sub_add_cancel hge] at h1
      omega
    · exact Nat.succ_pos _

private theorem hoareG_while_inv {I : State σ → Prop} {c : ExpHOL 64} {body : ProgHOL 64}
    (hclk : ∀ s, I s → I (decClockHOLFinite s))
    (hb : ∀ s, InCtx s guestCtx → I s → Good (evaluateHOLFiniteState s body).1 →
      ((evaluateHOLFiniteState s body).1 = none ∨ (evaluateHOLFiniteState s body).1 = some .continue ∨
       (evaluateHOLFiniteState s body).1 = some .break) →
      I (evaluateHOLFiniteState s body).2) :
    HoareG σ guestCtx I (.while c body) (fun r t => r = none → I t) := by
  intro s hs hi hg hr
  suffices ∀ k (t : State σ), t.clock ≤ k → InCtx t guestCtx → I t →
      Good (evaluateHOLFiniteState t (.while c body)).1 →
      (evaluateHOLFiniteState t (.while c body)).1 = none →
      I (evaluateHOLFiniteState t (.while c body)).2 from
    this s.clock s (le_refl _) hs hi hg hr
  intro k
  induction k using Nat.strongRecOn with
  | ind k ih =>
    intro t hk ht hti hgt hrt
    revert hgt hrt
    rw [evaluateHOLFiniteState_eq_evaluate_def t (.while c body)]; dsimp only
    split
    · rename_i w hw
      by_cases h0 : w = 0
      · subst h0; simp [hti]
      · rw [if_pos h0]
        split
        · intro hgt _; exact absurd rfl hgt.1
        · rename_i hclk0
          have htd : InCtx (decClockHOLFinite t) guestCtx := ht
          have htid : I (decClockHOLFinite t) := hclk t hti
          have hclk_lt : (decClockHOLFinite t).clock < k := by simp only [decClockHOLFinite]; omega
          cases hbd : evaluateHOLFiniteState (decClockHOLFinite t) body with
          | mk r1 s1 =>
            dsimp only
            have hclk1 : s1.clock ≤ (decClockHOLFinite t).clock := by
              have := evaluateHOLFiniteState_clock_le (decClockHOLFinite t) body
              rwa [hbd] at this
            have hs1 : InCtx s1 guestCtx := by have := inCtx_eval htd body; rwa [hbd] at this
            cases r1 with
            | none =>
              dsimp only; intro hgt hrt
              have hi1 : I s1 := by
                have := hb _ htd htid (by rw [hbd]; simp [Good]) (Or.inl (by rw [hbd]))
                rwa [hbd] at this
              exact ih s1.clock (by omega) s1 (le_refl _) hs1 hi1 hgt hrt
            | some r =>
              cases r with
              | «continue» =>
                dsimp only; intro hgt hrt
                have hi1 : I s1 := by
                  have := hb _ htd htid (by rw [hbd]; simp [Good]) (Or.inr (Or.inl (by rw [hbd])))
                  rwa [hbd] at this
                exact ih s1.clock (by omega) s1 (le_refl _) hs1 hi1 hgt hrt
              | «break» =>
                dsimp only; intro _ _
                have := hb _ htd htid (by rw [hbd]; simp [Good]) (Or.inr (Or.inr (by rw [hbd])))
                rwa [hbd] at this
              | returned _ => intro _ hrt; cases hrt
              | exception _ _ => intro _ hrt; cases hrt
              | finalFfi _ => intro _ hrt; cases hrt
              | timeOut => intro hgt _; exact absurd rfl hgt.1
              | error => intro hgt _; exact absurd rfl hgt.2
    · intro hgt _; exact absurd rfl hgt.2

private theorem gprS14_hpCost :
    HpCostP σ guestCtx GprHpInv gprS14 (((2 ^ 35 + 8) / 8 + 2) * (bG16Amort + 1)) := by
  unfold gprS14 gprS15
  exact hpCostP_while_ld_div (x := nm "log") (base := nm "lp") (i := nm "j") (k := 8)
    (by decide) (by decide) gprS15_hpCost
    (fun s hs hi hg hcomp => by
      rcases hcomp with h | h
      · exact gprS15_hoare s hs hi hg h
      · exact absurd h (noLoopCtrl_gprS15 s).2)
    (by decide_cbv) (by decide_cbv)

private theorem gprS14_hoare : HoareG σ guestCtx GprHpInv gprS14 (fun r t => r = none → GprHpInv t) := by
  unfold gprS14
  refine hoareG_while_inv (fun _ h => h) fun s hs hi hg hcomp => ?_
  rcases hcomp with h | h | h
  · exact gprS15_hoare s hs hi hg h
  · exact absurd h (noLoopCtrl_gprS15 s).2
  · exact absurd h (noLoopCtrl_gprS15 s).1

private theorem gprS10_hpCost :
    HpCostP σ guestCtx GprHpInv gprS10 (((2 ^ 35 + 8) / 8 + 2) * (bG16Amort + 1) + 0) := by
  unfold gprS10 gprS11 gprS12 gprS13
  refine hpCostP_dec fun s _ ⟨hpt, dn, dc, hdn, hdc, h1, h2⟩ _ _ _ => ?_
  refine hpCostP_dec fun s1 _ h1s _ _ _ => ?_
  subst h1s
  refine hpCostP_dec fun s2 _ h2s _ _ _ => ?_
  subst h2s
  refine hpCostP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) hpCostP_assign_local
  refine hpCostP_pre gprS14_hpCost ?_
  rintro t _ rfl
  refine ⟨hpt, dn, dc, ?_, ?_, h1, h2⟩
  · simp only [setVarHOLFinite]; repeat (rw [lookup_update_ne _ _ (by decide)]); exact hdn
  · simp only [setVarHOLFinite]; repeat (rw [lookup_update_ne _ _ (by decide)]); exact hdc

private theorem gprS9_hpCost :
    HpCostP σ guestCtx GprHpInv gprS9 (((2 ^ 35 + 8) / 8 + 2) * (bG16Amort + 1) + 0) := by
  unfold gprS9
  refine hpCostP_dec fun s _ ⟨hpt, dn, dc, hdn, hdc, h1, h2⟩ _ _ _ => ?_
  refine hpCostP_pre gprS10_hpCost ?_
  rintro t _ rfl
  exact ⟨hpt, dn, dc,
    by simp only [setVarHOLFinite]; rw [lookup_update_ne _ _ (by decide)]; exact hdn,
    by simp only [setVarHOLFinite]; rw [lookup_update_ne _ _ (by decide)]; exact hdc, h1, h2⟩

private theorem gprS9_hoare : HoareG σ guestCtx GprHpInv gprS9 (fun r t => r = none → GprHpInv t) := by
  unfold gprS9 gprS10 gprS11 gprS12 gprS13
  refine hoareG_dec fun s _ ⟨hpt, dn, dc, hdn, hdc, h1, h2⟩ _ _ _ => ?_
  refine hoareG_dec fun s1 _ hs1 _ _ _ => ?_; subst hs1
  refine hoareG_dec fun s2 _ hs2 _ _ _ => ?_; subst hs2
  refine hoareG_dec fun s3 _ hs3 _ _ _ => ?_; subst hs3
  refine hoareG_conseq (hoareG_seq (hoareG_pre gprS14_hoare ?_)
    (fun _ _ _ hr _ _ h => absurd h hr)
    (hoareG_pre (hoareG_assign (Q := fun r t => r = none → GprHpInv t) fun t _ ⟨hpt', dn', dc', hdn', hdc', h1', h2'⟩ _ _ _ _ =>
      ⟨hpt', dn', dc',
        by simp only [setVarHOLFinite]; rw [lookup_update_ne _ _ (by decide)]; exact hdn',
        by simp only [setVarHOLFinite]; rw [lookup_update_ne _ _ (by decide)]; exact hdc', h1', h2'⟩)
      fun _ _ h => h rfl))
    (fun _ _ h => h) ?_
  · rintro t _ rfl
    refine ⟨hpt, dn, dc, ?_, ?_, h1, h2⟩
    · simp only [setVarHOLFinite]; repeat (rw [lookup_update_ne _ _ (by decide)]); exact hdn
    · simp only [setVarHOLFinite]; repeat (rw [lookup_update_ne _ _ (by decide)]); exact hdc
  · intro r t _ _ h hr
    obtain ⟨hpt', dn', dc', hdn', hdc', h1', h2'⟩ := h hr
    refine ⟨hpt', dn', dc', ?_, ?_, h1', h2'⟩
    · dsimp only
      rw [lookup_resVarEq_ne _ _ (by decide), lookup_resVarEq_ne _ _ (by decide),
        lookup_resVarEq_ne _ _ (by decide), lookup_resVarEq_ne _ _ (by decide)]
      exact hdn'
    · dsimp only
      rw [lookup_resVarEq_ne _ _ (by decide), lookup_resVarEq_ne _ _ (by decide),
        lookup_resVarEq_ne _ _ (by decide), lookup_resVarEq_ne _ _ (by decide)]
      exact hdc'

/-- Heap-size cap on the receipt count `nr` (from `tLSTh` array inside `[heapBase, scratchEnd]`). -/
abbrev gprNrCap : Nat := 33020928

private theorem g9_keeps_nr : keepsB (nm "nr") gprS9 = true := by decide_cbv

/-- Loop invariant for `gprS8` tracking `GprHpInv`, fixed `nr = wnr`, and `0 ≤ i ≤ wnr`. -/
def GprHpInvCap (wnr : BitVec 64) (s : State σ) : Prop :=
  GprHpInv s ∧
  s.locals.lookup (nm "nr") = some (.val (.word wnr)) ∧
  ∃ wi : BitVec 64, s.locals.lookup (nm "i") = some (.val (.word wi)) ∧ wi.toNat ≤ wnr.toNat

/-- Amortized bound of `gprS8` with `nr ≤ 33,020,928` (`~1.63 × 10^22` vs `2.13 × 10^24` before: **`130×` drop!**). -/
abbrev bGprLoopAmort : Nat :=
  (gprNrCap + 1) * ((((2 ^ 35 + 8) / 8 + 2) * (bG16Amort + 1) + 0) + 1) + (heapEnd - heapBase)

theorem costP_gprS8_amort_cap {wnr : BitVec 64} (hwnr : wnr.toNat ≤ gprNrCap) :
    Inv.CostP σ guestCtx (GprHpInvCap wnr) gprS8 bGprLoopAmort := by
  let μ : State σ → Nat := fun s =>
    match s.locals.lookup (nm "i") with
    | some (.val (.word wi)) => wnr.toNat - wi.toNat
    | _ => 0
  have hcond : ∀ (s : State σ) (wi : BitVec 64),
      s.locals.lookup (nm "nr") = some (.val (.word wnr)) →
      s.locals.lookup (nm "i") = some (.val (.word wi)) →
      wi.toNat ≤ wnr.toNat →
      CondTrue s (.cmp .less (lv (nm "i")) (lv (nm "nr"))) →
      wi.toNat < wnr.toNat := by
    intro s wi hnr hi hle ⟨r, hr, hr0⟩
    have hev := ev_cmp (o := .less) (s := s) (a := lv (nm "i")) (b := lv (nm "nr"))
      (by rw [ev_lv]; exact hi) (by rw [ev_lv]; exact hnr)
    change ev s _ = _ at hr
    rw [hev] at hr
    simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hr
    subst hr
    have hcmp : Flapjack.Compiler.Encoders.Asm.wordCmpHOL .less wi wnr = true := by
      cases h : Flapjack.Compiler.Encoders.Asm.wordCmpHOL .less wi wnr
      · simp [h] at hr0
      · rfl
    simp only [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, Flapjack.Compiler.Encoders.Asm.holAsmSignedLess] at hcmp
    unfold gprNrCap at hwnr
    split_ifs at hcmp <;> simp only [decide_eq_true_eq] at hcmp <;> omega
  have hhp : HpCostP σ guestCtx (GprHpInvCap wnr) gprS8
      ((gprNrCap + 1) * ((((2 ^ 35 + 8) / 8 + 2) * (bG16Amort + 1) + 0) + 1)) := by
    unfold gprS8
    refine hpCostP_mono (hpCostP_while (I := GprHpInvCap wnr) μ gprNrCap
      (fun _ h => h) (fun _ => rfl)
      (hpCostP_pre gprS9_hpCost (fun _ _ h => h.1.1))
      ?_ ?_ ?_) (le_refl _)
    · intro s hs ⟨⟨hinv, hnr, wi, hi, hle⟩, hc⟩ ht hcomp
      have hlt := hcond s wi hnr hi hle hc
      have hinv' : GprHpInv (evaluateHOLFiniteState s gprS9).2 := by
        rcases hcomp with h | h
        · exact gprS9_hoare s hs hinv (good_of_tracked' ht) h
        · exact absurd h (noLoopCtrl_gprS9 s).2
      have hnr' : (evaluateHOLFiniteState s gprS9).2.locals.lookup (nm "nr") = some (.val (.word wnr)) := by
        have hk := keepsB_sound (σ := σ) (nm "nr") gprS9 g9_keeps_nr s
          (by rcases hcomp with h | h <;> simp [LoopExit, h])
        rw [hk, hnr]
      have hi' : (evaluateHOLFiniteState s gprS9).2.locals.lookup (nm "i") =
          some (.val (.word (wi + 1))) := by
        have hst := stepsB_sound (σ := σ) (nm "i") true gprS9 g9_steps s wi hi hcomp
        simpa [stepFun] using hst
      have hadd : (wi + 1).toNat = wi.toNat + 1 := by
        rw [BitVec.toNat_add, show (1 : BitVec 64).toNat = 1 from rfl]
        unfold gprNrCap at hwnr
        omega
      exact ⟨hinv', hnr', wi + 1, hi', by omega⟩
    · intro s _ ⟨_, _, wi, hi, _⟩ _
      simp only [μ, hi]; omega
    · intro m s hs ⟨⟨_, hnr, wi, hi, hle⟩, hc, hm⟩ _ hcomp
      have hlt := hcond s wi hnr hi hle hc
      have hi' : (evaluateHOLFiniteState s gprS9).2.locals.lookup (nm "i") =
          some (.val (.word (wi + 1))) := by
        have hst := stepsB_sound (σ := σ) (nm "i") true gprS9 g9_steps s wi hi hcomp
        simpa [stepFun] using hst
      have hadd : (wi + 1).toNat = wi.toNat + 1 := by
        rw [BitVec.toNat_add, show (1 : BitVec 64).toNat = 1 from rfl]
        unfold gprNrCap at hwnr
        omega
      simp only [μ, hi] at hm
      simp only [μ, hi']
      omega
  exact hpCostP_to_costP hhp fun s ⟨⟨⟨p, hp, hord⟩, _⟩, _⟩ => hpPot_le hp hord

/-- The cost bound of `process_general_purpose_requests`, in the bound `Bcsr` of `process_checked_system_transaction`. -/
def bGpr (Bcsr : Nat) : Nat := 1 + Eb.cAlloc + (bGprLoopAmort + (bApp + bGprTail Bcsr))

end InitECandidate.Solver.MemSafe.Wg

#print axioms InitECandidate.Solver.MemSafe.Wg.costP_gprS8_amort_cap
