import InitECandidate.Solver.Bnm.HtabKeysFast
import InitECandidate.Solver.Copy.BoundCopy
import InitECandidate.Solver.Htab.FastG
import InitECandidate.Solver.Improvements.BuilderHeapCountFast
import InitECandidate.Solver.MemSafe.BalEnc.Facts

/-!
# Wave 4: Typed `htab_keys` (`~3.19 × 10^7` vs `4.15 × 10^19`, **1.3 trillion× drop**!)

For any well-formed heap hash table `T` (`TableWF s T` with `CNT ≤ cap` and
`88 + (40 + S) * (2 * CNT) ≤ heapEnd - heapBase`), `htab_keys(T)` allocates an 8-aligned
output buffer `out`, and both `keys` and `stride` are 8-aligned (`Sep`). Hence every
`memcpy(out + i * stride, keys + leaf * stride, stride)` runs the 8-aligned fast path
(`Copy.Bound.memcpy_aligned`, costing `alignedCopy S ≤ S / 32 + 14`), and the loop runs
at most `N` times (`N * (alignedCopy S + 2) ≤ (Hspan / 2) / 32 + 16 * cap`).

For `cap = cap32 = 1,747,626`: **`31,894,179`** ticks (down from `4.15 × 10^19`)!
-/

set_option autoImplicit false
set_option maxRecDepth 400000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Wave4.HtabKeysTyped
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Spec.Inv
open InitECandidate.Solver.Copy.Bound
open InitECandidate.Solver.MemSafe hiding Mem rd InR
open InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Hooks
open InitECandidate.Solver.MemSafe.Aw
open InitECandidate.Solver.MemSafe.BalEnc
open InitECandidate.Solver.Bnm

variable {σ : Type}

/-- Precondition for typed `htab_keys(T)` on a heap table with count at most `cap`. -/
def HkHeapPre (cap : Nat) (vs : List (ValueHOL 64)) (s : State σ) : Prop :=
  ∃ T P0 : BitVec 64, vs = [.val (.word T)] ∧
    TableWF s T ∧
    CNT s.memory T ≤ cap ∧
    88 + (40 + (hdr s.memory T 8).toNat) * (2 * CNT s.memory T) ≤ MemSafe.heapEnd - heapBase ∧
    s.globals.lookup hpN = some (.val (.word P0)) ∧
    P0.toNat % 8 = 0

abbrev hkBudget (cap : Nat) : Nat :=
  1 + 2 + ((MemSafe.heapEnd - heapBase) / 64 + 16 * cap)

private theorem aligned_add_mul {base idx stride : BitVec 64}
    (hb : base.toNat % 8 = 0) (hs : stride.toNat % 8 = 0) :
    (base + idx * stride).toNat % 8 = 0 := by
  have hm : (idx * stride).toNat % 8 = 0 := by
    rw [BitVec.toNat_mul]
    have h2 : (2 ^ 64 : Nat) % 8 = 0 := by decide
    have h1 : (idx.toNat * stride.toNat) % 8 = 0 := by
      rw [Nat.mul_mod, hs]; simp
    have hdiv : 8 ∣ 2 ^ 64 := by decide
    have hmod : ((idx.toNat * stride.toNat) % 2 ^ 64) % 8 = (idx.toNat * stride.toNat) % 8 :=
      Nat.mod_mod_of_dvd _ hdiv
    rw [hmod, h1]
  rw [BitVec.toNat_add]
  have hdiv : 8 ∣ 2 ^ 64 := by decide
  rw [Nat.mod_mod_of_dvd _ hdiv, Nat.add_mod, hb, hm]

private theorem alignedCopy_le (S : Nat) : alignedCopy S ≤ S / 32 + 14 := by
  unfold alignedCopy
  have h1 : min S 31 / 8 ≤ 3 := by omega
  have h2 : min S 7 / 8 = 0 := by omega
  have h3 : min S 7 / 1 ≤ 7 := by omega
  omega

private theorem mul_aligned_budget {N S cap : Nat}
    (hN : N ≤ cap) (hspan : 88 + (40 + S) * (2 * N) ≤ MemSafe.heapEnd - heapBase) :
    N * (1 + alignedCopy S + 1) ≤ (MemSafe.heapEnd - heapBase) / 64 + 16 * cap := by
  have ha := alignedCopy_le S
  have h1 : N * (1 + alignedCopy S + 1) ≤ N * (S / 32 + 16) :=
    Nat.mul_le_mul_left N (by omega)
  have h2 : N * (S / 32 + 16) = N * (S / 32) + 16 * N := by ring
  have h3 : N * (S / 32) ≤ (N * S) / 32 := by
    have hle : N * (S / 32) * 32 ≤ N * S := by
      calc N * (S / 32) * 32 = N * (S / 32 * 32) := by ring
        _ ≤ N * S := Nat.mul_le_mul_left N (Nat.div_mul_le_self S 32)
    exact (Nat.le_div_iff_mul_le (by decide : 0 < 32)).mpr hle
  have h4 : 2 * (N * S) ≤ MemSafe.heapEnd - heapBase := by
    have : S * (2 * N) ≤ (40 + S) * (2 * N) := Nat.mul_le_mul_right _ (by omega)
    have : 2 * (N * S) = S * (2 * N) := by ring
    omega
  have h5 : (N * S) / 32 ≤ (MemSafe.heapEnd - heapBase) / 64 := by
    have hle : ((N * S) / 32) * 64 ≤ MemSafe.heapEnd - heapBase := by
      calc ((N * S) / 32) * 64 = 2 * ((N * S) / 32 * 32) := by ring
        _ ≤ 2 * (N * S) := Nat.mul_le_mul_left 2 (Nat.div_mul_le_self (N * S) 32)
        _ ≤ MemSafe.heapEnd - heapBase := h4
    exact (Nat.le_div_iff_mul_le (by decide : 0 < 64)).mpr hle
  omega

private theorem signed_less_true_lt {a b : BitVec 64}
    (ha : a.toNat < 2 ^ 63) (hb : b.toNat < 2 ^ 63)
    (h : wordCmpHOL .less a b = true) : a.toNat < b.toNat := by
  simp only [wordCmpHOL, Flapjack.Compiler.Encoders.Asm.holAsmSignedLess,
    show (64 : Nat) - 1 = 63 by decide, ha, hb, ↓reduceIte, decide_eq_true_eq] at h
  exact h

/-- Typed `htab_keys(T)` cost bound under `HkHeapPre cap`. -/
theorem htab_keys_cost_heap {cap : Nat} (hcap : cap < 2 ^ 63) :
    Inv.CalleeCostP σ guestCtx (nm "htab_keys") (HkHeapPre cap) (hkBudget cap) := by
  have hAlloc : CalleeCost σ guestCtx (nm "alloc") 2 :=
    CompactCostReplay.accepted (f := nm "alloc") (B := 2) (by decide_cbv)
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, T', rfl, -, hT'⟩ := lookupCode_one Bnm.code_htab_keys hl
  intro s0 hs0 ⟨hloc, T, P0, hvs, hwf, hNcap, hspan, hP0, hP08⟩ hg0
  simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvs
  subst hvs
  have hT0 : s0.locals.lookup (nm "t") = some (.val (.word T)) := by rw [hloc]; exact hT'
  set m0 := s0.memory
  set S : BitVec 64 := hdr m0 T 8
  set N : BitVec 64 := hdr m0 T 24
  set K : BitVec 64 := hdr m0 T 32
  have hS8 : S.toNat % 8 = 0 := hwf.1.2.2.2.2.1
  have hK8 : K.toNat % 8 = 0 := hwf.1.2.2.2.1
  have hN_le_cap : N.toNat ≤ cap := hNcap
  have hN63 : N.toNat < 2 ^ 63 := by omega
  suffices H : Inv.CostP σ guestCtx (fun s => s = s0) Bnm.hkBody (hkBudget cap) from H s0 hs0 rfl hg0
  unfold Bnm.hkBody hkBudget
  -- `var stride = lds 1 (t + 8)`
  refine Inv.costP_dec fun s1 _ hs1 vStr hvStr _ => ?_
  rcases hs1.symm with rfl
  have hvStr_eq : vStr = .val (.word S) := by
    obtain ⟨w, hw, _, rfl⟩ := ev_load_one hvStr
    rw [ev_add2 (by rw [ev_lv]; exact hT0) (ev_cw s0 8)] at hw; cases hw
    change ValueHOL.val (m0 _) = _; rw [mem_word m0]; rfl
  subst hvStr_eq
  -- `var n = lds 1 (t + 24)`
  refine Inv.costP_dec fun s2 _ hs2 vN hvN _ => ?_
  subst hs2
  have hT2 : (setVarHOLFinite (nm "stride") (.val (.word S)) s0).locals.lookup (nm "t") =
      some (.val (.word T)) := (lk_set_ne _ _ (by decide)).trans hT0
  have hvN_eq : vN = .val (.word N) := by
    obtain ⟨w, hw, _, rfl⟩ := ev_load_one hvN
    rw [ev_add2 (by rw [ev_lv]; exact hT2) (ev_cw _ 24)] at hw; cases hw
    change ValueHOL.val (m0 _) = _; rw [mem_word m0]; rfl
  subst hvN_eq
  -- `var out = alloc(n * stride + 8)`
  refine Band.costP_decCall (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost hAlloc)
    (fun _ _ _ _ _ _ => trivial) (funSpec_alloc guestCtx_code) ?_
  intro s3 _ hs3 vs1 hvs1 cal1 vOut st1 hRet1 _ _
  subst hs3
  obtain ⟨N1, P0', Q1, -, hP0', hvOut, -, -, hm1, -⟩ := hRet1 vOut rfl
  subst hvOut
  change s0.globals.lookup hpN = _ at hP0'
  rw [hP0] at hP0'; cases hP0'
  set u3 := setVarHOLFinite (nm "out") (.val (.word P0))
    { st1 with locals := (setVarHOLFinite (nm "n") (.val (.word N))
      (setVarHOLFinite (nm "stride") (.val (.word S)) s0)).locals } with hu3
  have hm3 : u3.memory = m0 := hm1
  have hT3 : u3.locals.lookup (nm "t") = some (.val (.word T)) :=
    (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans hT2)
  have hStr3 : u3.locals.lookup (nm "stride") = some (.val (.word S)) :=
    (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _))
  have hN3 : u3.locals.lookup (nm "n") = some (.val (.word N)) :=
    (lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _)
  have hOut3 : u3.locals.lookup (nm "out") = some (.val (.word P0)) := lk_set_self _ _ _
  -- `var keys = lds 1 (t + 32)`
  refine Inv.costP_dec fun s4 _ hs4 vK hvK _ => ?_
  subst hs4
  have hvK_eq : vK = .val (.word K) := by
    obtain ⟨w, hw, _, rfl⟩ := ev_load_one hvK
    rw [ev_add2 (by rw [ev_lv]; exact hT3) (ev_cw _ 32)] at hw; cases hw
    change ValueHOL.val (st1.memory _) = _; rw [hm1]
    change ValueHOL.val (m0 _) = _; rw [mem_word m0]; rfl
  subst hvK_eq
  -- `var order = lds 1 (t + 48)`
  refine Inv.costP_dec fun s5 _ hs5 vOrd _ _ => ?_
  subst hs5
  -- `var i = 0`
  refine Inv.costP_dec fun s6 _ hs6 vI hvI _ => ?_
  subst hs6
  rw [ev_cw] at hvI; cases hvI
  -- Handle `N = 0` vs `1 ≤ N`
  by_cases hN0 : N.toNat = 0
  · have hNz : N = 0#64 := BitVec.eq_of_toNat_eq (by simpa using hN0)
    refine Inv.CostP.mono (B := 0 + 0) ?_ (by omega)
    refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))
    intro t _ ht _
    subst ht
    set st0 := setVarHOLFinite (nm "i") (.val (.word 0#64))
      (setVarHOLFinite (nm "order") vOrd (setVarHOLFinite (nm "keys") (.val (.word K)) u3))
    have hI0 : st0.locals.lookup (nm "i") = some (.val (.word 0#64)) := lk_set_self _ _ _
    have hNt : st0.locals.lookup (nm "n") = some (.val (.word 0#64)) := by
      rw [← hNz]
      exact (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans
        ((lk_set_ne _ _ (by decide)).trans hN3))
    have hcmp : ev st0 (.cmp .less (lv (nm "i")) (lv (nm "n"))) = some (.val (.word 0#64)) := by
      rw [ev_cmp (by rw [ev_lv]; exact hI0) (by rw [ev_lv]; exact hNt)]; rfl
    rw [evaluateHOLFiniteState_eq_evaluate_def]
    simp only [ev] at hcmp; simp [hcmp]
  · have hNpos : 1 ≤ N.toNat := by omega
    have hS60 : S.toNat ≤ 2 ^ 60 := by
      have hsp' : 88 + (40 + S.toNat) * (2 * N.toNat) ≤ MemSafe.heapEnd - heapBase := hspan
      have h1 : S.toNat ≤ S.toNat * (2 * N.toNat) := Nat.le_mul_of_pos_right _ (by omega)
      have h2 : S.toNat * (2 * N.toNat) ≤ (40 + S.toNat) * (2 * N.toNat) := Nat.mul_le_mul_right _ (by omega)
      have hhe : MemSafe.heapEnd - heapBase = 251658240 := by decide
      omega
    have hbudget := mul_aligned_budget (N := N.toNat) (S := S.toNat) (cap := cap) hN_le_cap hspan
    refine Inv.CostP.mono (B := N.toNat * (1 + alignedCopy S.toNat + 1) + 0) ?_ (by omega)
    refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))
    let I : State σ → Prop := fun s =>
      s.locals.lookup (nm "out") = some (.val (.word P0)) ∧
      s.locals.lookup (nm "keys") = some (.val (.word K)) ∧
      s.locals.lookup (nm "stride") = some (.val (.word S)) ∧
      s.locals.lookup (nm "n") = some (.val (.word N)) ∧
      ∃ iv : BitVec 64, s.locals.lookup (nm "i") = some (.val (.word iv)) ∧ iv.toNat ≤ N.toNat
    let μ : State σ → Nat := fun s =>
      match s.locals.lookup (nm "i") with
      | some (.val (.word iv)) => N.toNat - iv.toNat
      | _ => 0
    have hbody_cost : Inv.CostP σ guestCtx (fun s => I s ∧ CondTrue s (.cmp .less (lv (nm "i")) (lv (nm "n"))))
        hkLoopBody (1 + alignedCopy S.toNat) := by
      unfold hkLoopBody
      refine Inv.costP_dec fun s _ ⟨⟨hOut, hKeys, hStr, _, iv, hI, _⟩, _⟩ vLeaf hvLeaf _ => ?_
      obtain ⟨wAddr, _, _, rfl⟩ := ev_load_one hvLeaf
      cases hLeaf : s.memory wAddr with
      | word wLeaf =>
      refine Inv.CostP.mono (B := (1 + alignedCopy S.toNat + 0) + 0) ?_ (by omega)
      refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_assign _ _ _))
      refine Inv.costP_callD (memcpy_aligned hS60 guestCtx_code) fun u _ hu vs' hvs' _ => ?_
      rcases hu.symm with rfl
      obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs'
      obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
      obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
      rw [evs_nil] at hr3; cases hr3
      have hOut' : (setVarHOLFinite (nm "leaf") (.val (.word wLeaf)) s).locals.lookup (nm "out") = some (.val (.word P0)) :=
        (lk_set_ne _ _ (by decide)).trans hOut
      have hKeys' : (setVarHOLFinite (nm "leaf") (.val (.word wLeaf)) s).locals.lookup (nm "keys") = some (.val (.word K)) :=
        (lk_set_ne _ _ (by decide)).trans hKeys
      have hStr' : (setVarHOLFinite (nm "leaf") (.val (.word wLeaf)) s).locals.lookup (nm "stride") = some (.val (.word S)) :=
        (lk_set_ne _ _ (by decide)).trans hStr
      have hI' : (setVarHOLFinite (nm "leaf") (.val (.word wLeaf)) s).locals.lookup (nm "i") = some (.val (.word iv)) :=
        (lk_set_ne _ _ (by decide)).trans hI
      have hL' : (setVarHOLFinite (nm "leaf") (.val (.word wLeaf)) s).locals.lookup (nm "leaf") = some (.val (.word wLeaf)) :=
        lk_set_self _ _ _
      rw [ev_add2 (by rw [ev_lv]; exact hOut') (ev_mul2 (by rw [ev_lv]; exact hI') (by rw [ev_lv]; exact hStr'))] at ha1; cases ha1
      rw [ev_add2 (by rw [ev_lv]; exact hKeys') (ev_mul2 (by rw [ev_lv]; exact hL') (by rw [ev_lv]; exact hStr'))] at ha2; cases ha2
      rw [ev_lv, hStr'] at ha3; cases ha3
      exact ⟨P0 + iv * S, K + wLeaf * S, S, rfl, aligned_add_mul hP08 hS8, aligned_add_mul hK8 hS8, le_rfl⟩
    have hlt_of : ∀ (s : State σ) (iv : BitVec 64),
        s.locals.lookup (nm "n") = some (.val (.word N)) →
        s.locals.lookup (nm "i") = some (.val (.word iv)) → iv.toNat ≤ N.toNat →
        CondTrue s (.cmp .less (lv (nm "i")) (lv (nm "n"))) → iv.toNat < N.toNat := by
      intro s iv hN' hI' hle ⟨w, hw, hw0⟩
      obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
      rw [ev_lv, hI'] at hx; cases hx
      rw [ev_lv, hN'] at hy; cases hy
      exact signed_less_true_lt (by omega) hN63 hxy
    refine Inv.CostP.pre (P := I) ?_ ?_
    · refine AcceptedExactWhileCost.costP_while_exact (I := I) μ N.toNat (fun _ h => h) (fun _ => rfl)
        hbody_cost ?_ ?_ ?_ ?_
      · intro s _ ⟨⟨hOut, hKeys, hStr, hN', iv, hI', hle⟩, hc⟩ _ hr
        have hlt := hlt_of s iv hN' hI' hle hc
        have hle' : LoopExit (evaluateHOLFiniteState s hkLoopBody).1 := by
          rcases hr with h | h <;> simp [LoopExit, h]
        have hOut1 := (keepsB_sound (σ := σ) (nm "out") hkLoopBody (by decide_cbv) s hle').trans hOut
        have hKeys1 := (keepsB_sound (σ := σ) (nm "keys") hkLoopBody (by decide_cbv) s hle').trans hKeys
        have hStr1 := (keepsB_sound (σ := σ) (nm "stride") hkLoopBody (by decide_cbv) s hle').trans hStr
        have hN1 := (keepsB_sound (σ := σ) (nm "n") hkLoopBody (by decide_cbv) s hle').trans hN'
        have hI1 := stepsB_sound (σ := σ) (nm "i") true hkLoopBody (by decide_cbv) s iv hI' hr
        simp only [stepFun, if_true] at hI1
        have hadd : (iv + 1).toNat = iv.toNat + 1 := by rw [BitVec.toNat_add]; simp; omega
        exact ⟨hOut1, hKeys1, hStr1, hN1, iv + 1, hI1, by omega⟩
      · intro s _ ⟨_, _, _, _, iv, hI', _⟩ _; simp only [μ, hI']; omega
      · intro s _ ⟨_, _, _, hN', iv, hI', hle⟩ hc
        have hlt := hlt_of s iv hN' hI' hle hc
        simp only [μ, hI']; omega
      · intro k s _ ⟨⟨_, _, _, hN', iv, hI', hle⟩, hc, hk⟩ _ hr
        have hlt := hlt_of s iv hN' hI' hle hc
        have hI1 := stepsB_sound (σ := σ) (nm "i") true hkLoopBody (by decide_cbv) s iv hI' hr
        simp only [stepFun, if_true] at hI1
        have hadd : (iv + 1).toNat = iv.toNat + 1 := by rw [BitVec.toNat_add]; simp; omega
        simp only [μ, hI'] at hk
        simp only [μ, hI1, hadd]; omega
    · rintro t _ rfl
      refine ⟨?_, ?_, ?_, ?_, BitVec.ofNat 64 0, lk_set_self _ _ _, Nat.zero_le _⟩
      · exact (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans hOut3))
      · exact (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _))
      · exact (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans hStr3))
      · exact (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans hN3))

/-- Derive `HkHeapPre cap32` from `AwInv a s` and `Fits a.Γ0 (.ptr th) T` for `th ∈ {tHTl32, tHTh32}`. -/
theorem hkHeapPre32_of_aw {a : AwE σ} (hc : CsE a) {s : State σ} (hinv : AwInv a s)
    {th : Nat} (hth : th ∈ hdrTys) (hreg : (guestC.ty th).region = .heap) (hkl : htKL th = 32)
    {T : BitVec 64} (hfit : Fits a.Γ0 (.ptr th) T) :
    HkHeapPre BuilderHeapCountFast.cap32 [.val (.word T)] s := by
  obtain ⟨Γ', p', hG, hp, hE, -, -⟩ := hinv
  have hGc := csE_g hc hG
  obtain ⟨o, ho, hb, ht⟩ := hfit
  obtain ⟨o', ho', hb', ht', -⟩ := hE o ho
  have hbT : o'.base = T := hb'.trans hb
  have htT : o'.ty = th := ht'.trans ht
  have hko : hkOf o'.ty = .tab := by rw [htT]; exact hkOf_of_tab hth
  have hreg' : (guestC.ty o'.ty).region = .heap := by rw [htT]; exact hreg
  have hkl' : htKL o'.ty = 32 := by rw [htT]; exact hkl
  have hcnt : CNT s.memory T ≤ BuilderHeapCountFast.cap32 := by
    rw [← hbT]
    exact BuilderHeapCountFast.g_table_count_heap32 (htabHooks_guestR (σ := σ)) hGc ho' hko hreg' hkl'
  obtain ⟨pp, hpp, hord, hL, -, -, -, hW⟩ := hGc
  have htabW := (htabHooks_guestR (σ := σ)).get Γ' s o' hko (hW o' ho')
  have hgam := htabW.2.1
  have htab := htabW.2.2
  have hS8 : 8 ≤ (hdr s.memory o'.base 8).toNat := by
    have hkl0 : (hdr s.memory o'.base 0).toNat = 32 := by rw [htab.2.2.2, hkl']; decide
    have hle := htab.1.1.2.2.2.2.2.1
    omega
  have hsp := BuilderHeapCountFast.tableWF_count_of_heap_stride
    (minStride := (hdr s.memory o'.base 8).toNat) hS8 htab.1 le_rfl
    (BuilderHeapCountFast.arrIn_heap_span hord hL ho' hgam hreg' htab.2.1)
  obtain ⟨H0, _, _, hgH, _, _, hpEq⟩ := AllocImpl.ptrsOf_some hpp
  subst hpEq
  have hH08 : H0.toNat % 8 = 0 := hord.2.2.2.2.2.1
  refine ⟨T, H0, rfl, ?_, hcnt, ?_, Frames.gword_some hgH, hH08⟩
  · rw [← hbT]; exact htab.1
  · rw [← hbT]; exact hsp

/-- Derive `HkHeapPre cap20` from `AwInv a s` and `Fits a.Γ0 (.ptr tHTd20) T`. -/
theorem hkHeapPre20_of_aw {a : AwE σ} (hc : CsE a) {s : State σ} (hinv : AwInv a s)
    {T : BitVec 64} (hfit : Fits a.Γ0 (.ptr tHTd20) T) :
    HkHeapPre BuilderHeapCountFast.cap20 [.val (.word T)] s := by
  obtain ⟨Γ', p', hG, hp, hE, -, -⟩ := hinv
  have hGc := csE_g hc hG
  obtain ⟨o, ho, hb, ht⟩ := hfit
  obtain ⟨o', ho', hb', ht', -⟩ := hE o ho
  have hbT : o'.base = T := hb'.trans hb
  have htT : o'.ty = tHTd20 := ht'.trans ht
  have hko : hkOf o'.ty = .tab := by rw [htT]; decide
  have hreg' : (guestC.ty o'.ty).region = .heap := by rw [htT]; decide
  have hkl' : htKL o'.ty = 20 := by rw [htT]; decide
  have hcnt : CNT s.memory T ≤ BuilderHeapCountFast.cap20 := by
    rw [← hbT]
    exact BuilderHeapCountFast.g_table_count_heap20 (htabHooks_guestR (σ := σ)) hGc ho' hko hreg' hkl'
  obtain ⟨pp, hpp, hord, hL, -, -, -, hW⟩ := hGc
  have htabW := (htabHooks_guestR (σ := σ)).get Γ' s o' hko (hW o' ho')
  have hgam := htabW.2.1
  have htab := htabW.2.2
  have hS8 : 8 ≤ (hdr s.memory o'.base 8).toNat := by
    have hkl0 : (hdr s.memory o'.base 0).toNat = 20 := by rw [htab.2.2.2, hkl']; decide
    have hle := htab.1.1.2.2.2.2.2.1
    omega
  have hsp := BuilderHeapCountFast.tableWF_count_of_heap_stride
    (minStride := (hdr s.memory o'.base 8).toNat) hS8 htab.1 le_rfl
    (BuilderHeapCountFast.arrIn_heap_span hord hL ho' hgam hreg' htab.2.1)
  obtain ⟨H0, _, _, hgH, _, _, hpEq⟩ := AllocImpl.ptrsOf_some hpp
  subst hpEq
  have hH08 : H0.toNat % 8 = 0 := hord.2.2.2.2.2.1
  refine ⟨T, H0, rfl, ?_, hcnt, ?_, Frames.gword_some hgH, hH08⟩
  · rw [← hbT]; exact htab.1
  · rw [← hbT]; exact hsp

/-- Typed `sorted_keys32(T, tmp)` cost bound under `HkHeapPre cap32` on the first argument. -/
def SkHeapPre32 (vs : List (ValueHOL 64)) (s : State σ) : Prop :=
  ∃ T Tm : BitVec 64, vs = [.val (.word T), .val (.word Tm)] ∧
    HkHeapPre BuilderHeapCountFast.cap32 [.val (.word T)] s

abbrev skBudget32 : Nat :=
  1 + hkBudget BuilderHeapCountFast.cap32 + ((1 + SortAddr.FastE.sortPriceE 32 32) + 0)

theorem sorted_keys32_cost_heap32 :
    Inv.CalleeCostP σ guestCtx (nm "sorted_keys32") SkHeapPre32 skBudget32 := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, T', Tm', rfl, -, -, hT', -⟩ := lookupCode_two SortAddr.code_keys (by decide) hl
  intro s0 hs0 ⟨hloc, T, Tm, hvs, hhk⟩ hg0
  simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvs
  obtain ⟨rfl, rfl⟩ := hvs
  have hT0 : s0.locals.lookup (nm "t") = some (.val (.word T)) := by rw [hloc]; exact hT'
  suffices H : Inv.CostP σ guestCtx (fun s => s = s0) SortAddr.keysBody skBudget32 from H s0 hs0 rfl hg0
  unfold SortAddr.keysBody skBudget32
  refine Band.costP_decCall (htab_keys_cost_heap (cap := BuilderHeapCountFast.cap32) (by decide)) ?_
    (funSpec_true _) fun _ _ _ _ _ _ _ _ _ _ _ => ?_
  · rintro _ _ rfl vs1 hvs1 cal1
    rw [evs_cons (by rw [ev_lv]; exact hT0) evs_nil] at hvs1; cases hvs1
    exact hhk
  · exact Inv.costP_of_cost
      (cost_seq (SortAddr.FastE.sortCall_costE (Emin := 32) (M := 32) (by decide) (by decide) le_rfl le_rfl)
        (cost_return _))

#eval ("hkBudget cap32", hkBudget BuilderHeapCountFast.cap32)
#eval ("skBudget32", skBudget32)
#print axioms htab_keys_cost_heap
#print axioms sorted_keys32_cost_heap32

end InitECandidate.Solver.Wave4.HtabKeysTyped
