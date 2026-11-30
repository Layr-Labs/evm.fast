import InitECandidate.Solver.MemSafe.Aw.Bloom
import InitECandidate.Solver.Spec.Mpt.Leaves.FinKeccak

/-!
# `add_to_bloom`: a frame without the global invariant

A returning call `add_to_bloom(B, E, N)` keeps every global (by lookup), and changes only the keccak
sponge / pad cells, the cells overlapping `[B, B + 256)`, and cells in `[hp, heapEnd)` (its `alloc(32)`
scratch block lies at or above the entry heap pointer `hp`).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000

namespace InitECandidate.Solver.Bloom
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe (rd ptrsOf Ptrs heapEnd heapBase scratchEnd Overlap ModifiesOnly gword)
open InitECandidate.Solver.Spec.Mpt.Leaves (KOK KIn hoare_decCallL)

variable {σ : Type}

def ABFrame (vs : List (ValueHOL 64)) (s t : PanSemStateFiniteExact 64 σ) : Prop :=
  ∀ (B E N ks kp : BitVec 64) (p : Ptrs), vs = [.val (.word B), .val (.word E), .val (.word N)] →
    KOK s ks kp → ptrsOf s = some p → p.Ordered → B.toNat + 256 < 2 ^ 64 →
    (∀ g, t.globals.lookup g = s.globals.lookup g) ∧
    ModifiesOnly (fun a => KIn ks kp a ∨ Overlap B.toNat 256 a ∨ (p.hp ≤ a.toNat ∧ a.toNat < heapEnd))
      s.memory t.memory

def Rf (ks kp B : BitVec 64) (hp : Nat) (a : BitVec 64) : Prop :=
  KIn ks kp a ∨ Overlap B.toNat 256 a ∨ (hp ≤ a.toNat ∧ a.toNat < heapEnd)

/-- Globals other than `heap_ptr` kept, memory changed only in `Rf`. -/
def Fr (ks kp B : BitVec 64) (hp : Nat) (s0 t : PanSemStateFiniteExact 64 σ) : Prop :=
  (∀ g, g ≠ MemSafe.gHeap → t.globals.lookup g = s0.globals.lookup g) ∧
    ModifiesOnly (Rf ks kp B hp) s0.memory t.memory

def Lk (B H0 : BitVec 64) (m : MemSafe.Helpers.Locals) : Prop :=
  m.lookup MemSafe.Aw.bloomN = some (.val (.word B)) ∧
    m.lookup MemSafe.Aw.markN = some (.val (.word H0))

theorem lk_res {B H0 : BitVec 64} {m : MemSafe.Helpers.Locals} {x : MlS}
    {o : Option (ValueHOL 64)} (h1 : x ≠ MemSafe.Aw.bloomN) (h2 : x ≠ MemSafe.Aw.markN)
    (h : Lk B H0 m) : Lk B H0 (m.resVarEq (x, o)) :=
  ⟨by rw [lookup_resVarEq_ne _ _ h1]; exact h.1, by rw [lookup_resVarEq_ne _ _ h2]; exact h.2⟩

theorem lk_set {B H0 : BitVec 64} {s : PanSemStateFiniteExact 64 σ} {x : MlS} {v : ValueHOL 64}
    (h1 : x ≠ MemSafe.Aw.bloomN) (h2 : x ≠ MemSafe.Aw.markN) (h : Lk B H0 s.locals) :
    Lk B H0 (setVarHOLFinite x v s).locals :=
  ⟨by rw [lk_set_ne _ _ h1]; exact h.1, by rw [lk_set_ne _ _ h2]; exact h.2⟩

theorem kok_of_glob {s t : PanSemStateFiniteExact 64 σ} {ks kp : BitVec 64}
    (h : ∀ g, g ≠ MemSafe.gHeap → t.globals.lookup g = s.globals.lookup g) (hK : KOK s ks kp) :
    KOK t ks kp := by
  obtain ⟨h1, h2, h3, h4, h5, h6⟩ := hK
  refine ⟨?_, ?_, h3, h4, h5, h6⟩
  · unfold MemSafe.gword at h1 ⊢; rw [h _ (by decide)]; exact h1
  · unfold MemSafe.gword at h2 ⊢; rw [h _ (by decide)]; exact h2

/-- The loop body keeps `Lk ∧ Fr`. -/
theorem hoare_abLoop {s0 : PanSemStateFiniteExact 64 σ} {ks kp B H0 : BitVec 64} {hp : Nat}
    (hB : B.toNat + 256 < 2 ^ 64) :
    Hoare σ guestCtx (fun t => Lk B H0 t.locals ∧ Fr ks kp B hp s0 t) MemSafe.Aw.abLoop
      (fun r t => r = none ∧ Lk B H0 t.locals ∧ Fr ks kp B hp s0 t) := by
  unfold MemSafe.Aw.abLoop
  -- bit
  refine hoare_dec fun s5 _ hP5 v5 hv5 _ => ?_
  obtain ⟨w5, rfl, hw5⟩ := MemSafe.Aw.ev_and_le hv5
  refine hoare_post (Q := fun r t => r = none ∧ Lk B H0 t.locals ∧ Fr ks kp B hp s0 t) ?_
    (fun r t _ _ ⟨hr, hl, hf⟩ => ⟨hr, lk_res (by decide) (by decide) hl, hf⟩)
  -- bit_index
  refine hoare_dec fun s6 _ hP6 v6 hv6 _ => ?_
  subst hP6
  rw [ev_sub2 (ev_cw _ 2047) (ev_lw (lk_set_self _ _ _))] at hv6
  cases hv6
  have hbi := MemSafe.Aw.toNat_sub_small hw5
  refine hoare_post (Q := fun r t => r = none ∧ Lk B H0 t.locals ∧ Fr ks kp B hp s0 t) ?_
    (fun r t _ _ ⟨hr, hl, hf⟩ => ⟨hr, lk_res (by decide) (by decide) hl, hf⟩)
  -- byte_index
  refine hoare_dec fun s7 _ hP7 v7 hv7 _ => ?_
  subst hP7
  rw [MemSafe.Aw.ev_lsr3 (lk_set_self _ _ _)] at hv7
  cases hv7
  have hby : ((BitVec.ofNat 64 2047 - w5) >>> (3 : Nat)).toNat ≤ 255 := by
    rw [BitVec.toNat_ushiftRight]
    simp only [Nat.shiftRight_eq_div_pow]
    omega
  refine hoare_post (Q := fun r t => r = none ∧ Lk B H0 t.locals ∧ Fr ks kp B hp s0 t) ?_
    (fun r t _ _ ⟨hr, hl, hf⟩ => ⟨hr, lk_res (by decide) (by decide) hl, hf⟩)
  -- bv
  refine hoare_dec fun s8 _ hP8 v8 hv8 _ => ?_
  subst hP8
  refine hoare_post (Q := fun r t => r = none ∧ Lk B H0 t.locals ∧ Fr ks kp B hp s0 t) ?_
    (fun r t _ _ ⟨hr, hl, hf⟩ => ⟨hr, lk_res (by decide) (by decide) hl, hf⟩)
  set Y := (BitVec.ofNat 64 2047 - w5) >>> (3 : Nat) with hY
  have hL8 : Lk B H0 (setVarHOLFinite MemSafe.Aw.bvN v8 (setVarHOLFinite MemSafe.Aw.byiN
      (.val (.word Y)) (setVarHOLFinite MemSafe.Aw.biN (.val (.word (BitVec.ofNat 64 2047 - w5)))
        (setVarHOLFinite MemSafe.Aw.bitN (.val (.word w5)) s5)))).locals :=
    lk_set (by decide) (by decide) (lk_set (by decide) (by decide)
      (lk_set (by decide) (by decide) (lk_set (by decide) (by decide) hP5.1)))
  have hY8 : (setVarHOLFinite MemSafe.Aw.bvN v8 (setVarHOLFinite MemSafe.Aw.byiN
      (.val (.word Y)) (setVarHOLFinite MemSafe.Aw.biN (.val (.word (BitVec.ofNat 64 2047 - w5)))
        (setVarHOLFinite MemSafe.Aw.bitN (.val (.word w5)) s5)))).locals.lookup MemSafe.Aw.byiN =
      some (.val (.word Y)) := by
    rw [lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
  refine hoare_seq (R := fun r t => r = none ∧ Lk B H0 t.locals ∧ Fr ks kp B hp s0 t) ?_
    (fun _ _ _ hr _ h => absurd h.1 hr) ?_
  · refine Spec.Inv.hoare_storeByte fun t _ ht w x mem hw _ hmem => ?_
    subst ht
    obtain ⟨-, rfl⟩ := Spec.Inv.storeByte_eq hmem
    rw [ev_add2 (ev_lw hL8.1) (ev_lw hY8)] at hw
    cases hw
    have hBY : (B + Y).toNat = B.toNat + Y.toNat := by
      rw [BitVec.toNat_add, Nat.mod_eq_of_lt (by omega)]
    have hR : Rf ks kp B hp (panByteAlignHOL (B + Y)) := by
      refine Or.inr (Or.inl ⟨?_, ?_, ?_⟩) <;> rw [MemSafe.Helpers.byteAlign_toNat, hBY] <;> omega
    refine ⟨rfl, hL8, hP5.2.1, fun b hb => ?_⟩
    show Spec.Inv.upd _ _ _ b = _
    have hne : b ≠ panByteAlignHOL (B + Y) := fun e => hb (e ▸ hR)
    rw [Spec.Inv.upd_ne hne]
    exact hP5.2.2 b hb
  · refine hoare_assign fun t _ ⟨_, hl, hf⟩ v _ _ => ⟨rfl, lk_set (by decide) (by decide) hl, hf⟩

theorem ab_frame :
    FunSpec σ guestCtx (nm "add_to_bloom") (fun vs s r t => ∀ v, r = .returned v → ABFrame vs s t) := by
  have hC : guestCtx.code.lookup = guestCode := guestCtx_code
  intro vs body callee rs hl s0 hs hloc r hr v hv B E N ks kp p hvs hK hp ho hB
  rw [hC] at hl
  obtain ⟨rfl, -, A, Be, Cn, rfl, -, -, -, hla, hlb, hlc⟩ :=
    lookupCode_three MemSafe.Aw.code_add_to_bloom (by decide) (by decide) (by decide) hl
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl, rfl⟩ := hvs
  have hbl : s0.locals.lookup MemSafe.Aw.bloomN = some (.val (.word B)) := by rw [hloc]; exact hla
  have hel : s0.locals.lookup MemSafe.Aw.entryN = some (.val (.word E)) := by rw [hloc]; exact hlb
  have hnl : s0.locals.lookup MemSafe.Helpers.nN = some (.val (.word N)) := by rw [hloc]; exact hlc
  obtain ⟨H0, F0, S0, hgH, hgF, hgS, hpe⟩ := MemSafe.AllocImpl.ptrsOf_some hp
  let Q : Option (PanSemResultExact 64) → PanSemStateFiniteExact 64 σ → Prop := fun r t =>
    ∀ v, r = some (.returned v) → (∀ g, t.globals.lookup g = s0.globals.lookup g) ∧
      ModifiesOnly (Rf ks kp B p.hp) s0.memory t.memory
  suffices H : Hoare σ guestCtx (fun t => t = s0) MemSafe.Aw.abBody Q by
    have := H s0 hs rfl (by rw [hr, hv]; trivial)
    rw [hr] at this
    exact this v (by rw [hv])
  unfold MemSafe.Aw.abBody
  -- `heap_mark()`
  refine hoare_decCallL (MemSafe.markSpec'_heap_mark hC) (fun _ _ _ h => h)
    fun s1 _ hP vs hvs callee v1 st1 hR1 _ _ => ?_
  subst s1
  have hvs0 : vs = [] := by rw [evs_nil] at hvs; exact (Option.some.inj hvs).symm
  subst hvs0
  obtain ⟨hm1, hg1, hv1⟩ := hR1 (by simp [Good]) rfl
  have hv1' : v1 = .val (.word H0) := MemSafe.mark_val_word (hv1 v1 rfl) hgH
  subst hv1'
  set u1 := setVarHOLFinite MemSafe.Aw.markN (.val (.word H0)) { st1 with locals := s0.locals }
    with hu1
  have hq1 : ptrsOf u1 = some p := (Spec.Mpt.ptrsOf_frame (by rw [hu1]; exact hg1)).trans hp
  -- `alloc(32)`
  refine hoare_decCallL (MemSafe.allocSpec_alloc hC) (fun _ _ _ h => h)
    fun s2 _ hP2 vs2 hvs2 callee2 v2 st2 hR2 _ _ => ?_
  subst s2
  rw [evs_cons (ev_cw _ 32) evs_nil] at hvs2
  simp only [Option.some.injEq] at hvs2
  subst hvs2
  obtain ⟨hm2, hg2, p2, hp2, ho2, -, hret2⟩ := hR2 (by simp [Good]) _ p rfl hq1 ho
  obtain ⟨T, rfl, hT8, hTl, hTf⟩ := hret2 v2 rfl
  have h32 : (BitVec.ofNat 64 32).toNat = 32 := rfl
  rw [h32] at hTl hTf
  have hTe : T.toNat + 32 ≤ heapEnd := le_trans hTl.2 ho2.2.1
  have hTp : p.hp ≤ T.toNat := by
    have := hTf T.toNat le_rfl (by omega)
    have h1 := hTl.1
    simp only [MemSafe.Ptrs.Allocated] at this
    omega
  set u2 := setVarHOLFinite MemSafe.Helpers.hN (.val (.word T)) { st2 with locals := u1.locals }
    with hu2
  have hL2 : Lk B H0 u2.locals :=
    lk_set (by decide) (by decide) ⟨by rw [hu1, lk_set_ne _ _ (by decide)]; exact hbl,
      lk_set_self _ _ _⟩
  have hF2 : Fr ks kp B p.hp s0 u2 := by
    refine ⟨fun g hg => ?_, fun a _ => ?_⟩
    · show st2.globals.lookup g = _
      rw [hg2 g hg]
      show st1.globals.lookup g = _
      rw [hg1]; rfl
    · show st2.memory a = _
      rw [hm2]; show st1.memory a = _; rw [hm1]; rfl
  have hhN : u2.locals.lookup MemSafe.Helpers.hN = some (.val (.word T)) := lk_set_self _ _ _
  -- `keccak256(entry, n, h)`
  refine hoare_seq (R := fun r t => r = none ∧ Lk B H0 t.locals ∧ Fr ks kp B p.hp s0 t) ?_
    (fun _ _ _ hr _ h => absurd h.1 hr) ?_
  · refine hoare_callD (Spec.Mpt.Leaves.ret_keccak256 hC MemSafe.Helpers.alignedDom_guestCtx
      Spec.Mpt.Leaves.domTop_guestCtx) ?_
    intro s3 _ hP3 vs3 hvs3 callee3 v3 st3 hR3 _
    subst hP3
    obtain ⟨a1, a2, a3, rfl, e1, e2, e3⟩ := Spec.Mpt.Leaves.evs_three_inv' hvs3
    rw [ev_lw hhN] at e3
    cases e3
    rw [ev_lw (show u2.locals.lookup MemSafe.Aw.entryN = some (.val (.word E)) by
      rw [hu2, lk_set_ne _ _ (by decide), hu1, lk_set_ne _ _ (by decide)]; exact hel)] at e1
    rw [ev_lw (show u2.locals.lookup MemSafe.Helpers.nN = some (.val (.word N)) by
      rw [hu2, lk_set_ne _ _ (by decide), hu1, lk_set_ne _ _ (by decide)]; exact hnl)] at e2
    cases e1
    cases e2
    have hT64 : T.toNat + 32 < 2 ^ 64 := by
      have : heapEnd < 2 ^ 64 := by decide
      omega
    obtain ⟨hg3, hm3⟩ := hR3 v3 rfl E N T ks kp rfl (kok_of_glob hF2.1 hK) hT64
    refine ⟨rfl, hL2, fun g hg => ?_, fun a ha => ?_⟩
    · show st3.globals.lookup g = _
      rw [hg3]; exact hF2.1 g hg
    · show st3.memory a = _
      have e := hF2.2 a ha
      by_cases hk : KIn ks kp a ∨ Overlap T.toNat 32 a
      · exfalso
        apply ha
        rcases hk with hk | hk
        · exact Or.inl hk
        · obtain ⟨k1, k2, k3⟩ := hk
          exact Or.inr (Or.inr ⟨by omega, by omega⟩)
      · rw [hm3 a hk]; exact e
  -- `idx = 0`
  refine hoare_dec fun s4 _ ⟨_, hL4, hF4⟩ v4 _ _ => ?_
  refine hoare_post (Q := fun r t => Q r t) ?_ (fun r t _ _ h => h)
  -- the loop
  refine hoare_seq (R := fun r t => r = none ∧ Lk B H0 t.locals ∧ Fr ks kp B p.hp s0 t) ?_
    (fun _ _ _ hr _ h => absurd h.1 hr) ?_
  · refine hoare_pre (P := fun t => Lk B H0 t.locals ∧ Fr ks kp B p.hp s0 t)
      (hoare_while (fun s h => h) ?_ (fun t _ h _ => ⟨rfl, h⟩))
      (fun t _ ht => by subst ht; exact ⟨lk_set (by decide) (by decide) hL4, hF4⟩)
    refine hoare_pre (hoare_post (hoare_abLoop hB) ?_) (fun t _ h => h.1)
    intro r t _ _ ⟨hr, h⟩
    subst hr
    exact ⟨fun _ => h, fun h' => (by cases h'), fun h' => (by cases h'), fun _ h' => (by cases h')⟩
  -- `heap_release(mark)`
  refine hoare_seq (R := fun r t => r = none ∧ (∀ g, t.globals.lookup g = s0.globals.lookup g) ∧
      ModifiesOnly (Rf ks kp B p.hp) s0.memory t.memory) ?_ (fun _ _ _ hr _ h => absurd h.1 hr) ?_
  · refine hoare_callD (MemSafe.releaseSpec_heap_release hC) ?_
    intro s5 _ ⟨_, hL5, hF5⟩ vs5 hvs5 callee5 v5 st5 hR5 _
    rw [evs_cons (ev_lw hL5.2) evs_nil] at hvs5
    simp only [Option.some.injEq] at hvs5
    subst hvs5
    obtain ⟨hm5, hw5, ho5⟩ := hR5 (by simp [Good]) H0 rfl
    refine ⟨rfl, fun g => ?_, fun a ha => ?_⟩
    · show st5.globals.lookup g = _
      by_cases hg : g = MemSafe.gHeap
      · subst hg; rw [hw5, MemSafe.AllocImpl.lookup_of_gword hgH]
      · rw [ho5 g hg]; exact hF5.1 g hg
    · show st5.memory a = _
      rw [hm5]; exact hF5.2 a ha
  · exact hoare_return fun t _ ⟨_, hg, hm⟩ _ _ _ _ => ⟨hg, hm⟩

end InitECandidate.Solver.Bloom

#print axioms InitECandidate.Solver.Bloom.ab_frame
