import InitECandidate.Solver.ModB.Hold
import InitECandidate.Solver.Divm.BnModB
import InitECandidate.Solver.Bnm.Mul256
import InitECandidate.Solver.Spec.Rlp
import InitECandidate.Solver.Improvements.FastPrimitives

/-!
# `modexp` with at most 1024-byte operands

Under `blen, elen, mlen ≤ 1024` the digit counts are `nmd = (mlen + 3) >>> 2 ≤ 256`, `n = digits_len(md, nmd) ≤ 256`,
`nbd = (blen + 3) >>> 2 ≤ 256`, so both `bn_mod` calls have `m ≤ 512` (`Divm.bm_callee`); the square-and-multiply loop
runs at most `8247` times (`t ≤ 8247`, from `be_top_bit`). Every statement is priced by the walk table, `bn_mul` by
`Bnm.mul_cost`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.ModB
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe.Mod ModexpLocalRules ModexpGuardedCost

variable {σ : Type}

theorem tc {f : MlS} {B : Nat} (h : InitECandidate.Solver.Walk.tblH f = some B) : CalleeCost σ guestCtx f B :=
  calleeCost_of_tbl (InitECandidate.Solver.Walk.tblH_sound (σ := σ)) h

theorem callC {f : MlS} {B : Nat} (h : CalleeCost σ guestCtx f B) (args : List (ExpHOL 64)) :
    Cost σ guestCtx (callD f args) (1 + B + 0) := cost_call (Bh := 0) h (by intro _ _ _ _ h; cases h)

theorem quarter {s : PanSemStateFiniteExact 64 σ} {x : MlS} {M : BitVec 64}
    (hx : s.locals.lookup x = some (.val (.word M))) (hM : M.toNat ≤ 1024) {v : ValueHOL 64}
    (hv : ev s (.shift .lsr (.op .add [lv x, cw 3]) (cw 2)) = some v) : smallNat 256 (some v) := by
  rw [ev_shift (ev_add2 (by rw [ev_lv]; exact hx) (ev_cw s 3)) (ev_cw s 2)] at hv
  simp only [wordShiftHOL] at hv
  have h2 : ¬ ((2#64).toNat ≠ 0 ∧ 64 ≤ (2#64).toNat) := by decide
  rw [if_neg h2] at hv
  simp only [Option.map_some, Option.some.injEq] at hv
  subst hv
  refine ⟨_, rfl, ?_⟩
  have h3 : (M + 3#64).toNat = M.toNat + 3 := by
    rw [BitVec.toNat_add]; simp; omega
  rw [BitVec.toNat_ushiftRight, h3, Nat.shiftRight_eq_div_pow]
  simp
  omega


abbrev s256 := smallNat 256

/-- `bn_mod(u, m, md, n, …)` with a word `u` and `m ≤ 512`. -/
theorem mod_pre {L : LF} {u : MlS} {m : ExpHOL 64} {r : String} (hu : (u, isW) ∈ L)
    (hm : ∀ s : PanSemStateFiniteExact 64 σ, Hold L s → ∀ v, ev s m = some v → smallNat 512 (some v)) :
    ∀ s : PanSemStateFiniteExact 64 σ, InCtx s guestCtx → Hold L s → ∀ vs,
      evs s [lv u, m, lv (nm "md"), lv (nm "n"), lv (nm r), lv (nm "q"), lv (nm "un"), lv (nm "vn")] = some vs →
      ∀ callee, InitECandidate.Solver.Divm.PreBm vs (callEntryStateHOLFinite s callee) := by
  intro s _ h vs hvs _
  obtain ⟨a0, r0, rfl, e0, h1⟩ := evs_cons_inv hvs
  obtain ⟨a1, r1, rfl, e1, -⟩ := evs_cons_inv h1
  obtain ⟨U, hU⟩ := lk_of_hold hu h
  rw [ev_lv, hU] at e0
  cases e0
  obtain ⟨M, hM, hM5⟩ := hm s h a1 e1
  cases hM
  exact ⟨U, M, rfl, rfl, by omega⟩

theorem two_n {L : LF} (hn : (nm "n", s256) ∈ L) :
    ∀ s : PanSemStateFiniteExact 64 σ, Hold L s → ∀ v, ev s mx2n = some v → smallNat 512 (some v) := by
  intro s h v hv
  obtain ⟨N, hN, hN2⟩ := lk_of_hold hn h
  rw [mx2n, ev_mul2 (ev_cw s 2) (by rw [ev_lv]; exact hN)] at hv
  cases hv
  refine ⟨_, rfl, ?_⟩
  rw [BitVec.toNat_mul]; simp; omega

theorem lv_s256 {L : LF} {x : MlS} (hx : (x, s256) ∈ L) :
    ∀ s : PanSemStateFiniteExact 64 σ, Hold L s → ∀ v, ev s (lv x) = some v → smallNat 512 (some v) := by
  intro s h v hv
  obtain ⟨N, hN, hN2⟩ := lk_of_hold hx h
  rw [ev_lv, hN] at hv
  cases hv
  exact ⟨N, rfl, by omega⟩

abbrev mulP : Nat := InitECandidate.Solver.Bnm.mulPrice256
abbrev modP : Nat := InitECandidate.Solver.Divm.bmPrice

theorem mulCall {L : LF} (hn : (nm "n", s256) ∈ L) (b : String) :
    Inv.CostP σ guestCtx (Hold L)
      (callD (nm "bn_mul") [lv (nm "r"), lv (nm "n"), lv (nm b), lv (nm "n"), lv (nm "prod")])
      (1 + mulP + 0) := by
  refine Inv.costP_callD InitECandidate.Solver.Bnm.mul_callee_256 ?_
  intro s _ h vs hvs _
  obtain ⟨N, hN, hN2⟩ := lk_of_hold hn h
  obtain ⟨a0, r0, rfl, -, h1⟩ := evs_cons_inv hvs
  obtain ⟨a1, r1, rfl, e1, h2⟩ := evs_cons_inv h1
  obtain ⟨a2, r2, rfl, -, h3⟩ := evs_cons_inv h2
  obtain ⟨a3, r3, rfl, e3, -⟩ := evs_cons_inv h3
  rw [ev_lv, hN] at e1 e3
  cases e1; cases e3
  exact ⟨N, N, rfl, rfl, hN2, hN2⟩

theorem modCall {L : LF} {u : MlS} {m : ExpHOL 64} {r : String} (hu : (u, isW) ∈ L)
    (hm : ∀ s : PanSemStateFiniteExact 64 σ, Hold L s → ∀ v, ev s m = some v → smallNat 512 (some v)) :
    Inv.CostP σ guestCtx (Hold L) (mxMod (lv u) m r) (1 + modP + 0) :=
  Inv.costP_callD InitECandidate.Solver.Divm.bm_callee (mod_pre hu hm)


def L0 : LF := [(nm "elen", smallNat 1024), (nm "mlen", smallNat 1024), (nm "blen", smallNat 1024)]
def Lr : LF := (nm "prod", isW) :: (nm "bd", isW) :: (nm "nbd", s256) :: (nm "n", s256) :: (nm "md", isW) ::
  (nm "nmd", s256) :: L0
def Lt : LF := (nm "t", smallIndex) :: Lr

theorem hold_tail {x : MlS} {F : Option (ValueHOL 64) → Prop} {L : LF} {s : PanSemStateFiniteExact 64 σ}
    (h : Hold ((x, F) :: L) s) : Hold L s := fun p hp => h p (List.mem_cons_of_mem _ hp)

abbrev iterP : Nat :=
  0 + ((1 + mulP + 0) + ((1 + modP + 0) + max ((1 + mulP + 0) + (1 + modP + 0)) 0))

theorem iter_costLr : Inv.CostP σ guestCtx (Hold Lr) mxIter iterP := by
  unfold mxIter
  refine seqK (L := Lr) (cost_assign _ _ _) (by decide_cbv) ?_
  refine seqKP (L := Lr) (mulCall (by simp [Lr]) "r") (by decide_cbv) ?_
  refine seqKP (L := Lr) (modCall (u := nm "prod") (m := mx2n) (r := "r") (by simp [Lr]) (two_n (by simp [Lr]))) (by decide_cbv) ?_
  refine Inv.costP_ite (Inv.CostP.pre ?_ (fun s _ h => h.1)) (Inv.costP_of_cost cost_skip)
  exact seqKP (L := Lr) (mulCall (by simp [Lr]) "base") (by decide_cbv)
    (modCall (u := nm "prod") (m := mx2n) (r := "r") (by simp [Lr]) (two_n (by simp [Lr])))

theorem keep_gen {L : LF} {p : ProgHOL 64} (hk : keptBy L p = true) {s : PanSemStateFiniteExact 64 σ}
    (hn : LoopExit (evaluateHOLFiniteState s p).1) (h : Hold L s) : Hold L (evaluateHOLFiniteState s p).2 := by
  intro q hq
  have hkq : keepsB q.1 p = true := List.all_eq_true.mp hk q.1 (List.mem_map.mpr ⟨q, hq, rfl⟩)
  rw [keepsB_sound (σ := σ) q.1 p hkq s hn]
  exact h q hq

abbrev mxC : ExpHOL 64 := .cmp .less (cw 0) (lv (nm "t"))

theorem t_pos {s : PanSemStateFiniteExact 64 σ} (h : Hold Lt s) (hc : CondTrue s mxC) :
    ∃ w : BitVec 64, s.locals.lookup (nm "t") = some (.val (.word w)) ∧ 1 ≤ w.toNat ∧ w.toNat ≤ 8247 := by
  obtain ⟨w, hw, hw2⟩ := lk_of_hold (L := Lt) (x := nm "t") (F := smallIndex) (by simp [Lt]) h
  obtain ⟨cv, hcv, hcv0⟩ := hc
  change ev s mxC = _ at hcv
  rw [ev_cmp (ev_cw s 0) (by rw [ev_lv]; exact hw)] at hcv
  simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hcv
  have hcmp : Flapjack.Compiler.Encoders.Asm.wordCmpHOL .less (BitVec.ofNat 64 0) w = true := by
    by_contra hf
    simp only [Bool.not_eq_true] at hf
    rw [hf] at hcv
    exact hcv0 (by rw [← hcv]; rfl)
  refine ⟨w, hw, ?_, ?_⟩
  · by_contra h0
    have : w = 0 := BitVec.eq_of_toNat_eq (by simp; omega)
    subst this
    exact absurd hcmp (by decide)
  · rcases hw2 with rfl | hle
    · exact absurd hcmp (by decide)
    · exact hle

theorem iter_post {s : PanSemStateFiniteExact 64 σ} (h : Hold Lt s) (hc : CondTrue s mxC)
    (hcomp : (evaluateHOLFiniteState s mxIter).1 = none ∨ (evaluateHOLFiniteState s mxIter).1 = some .continue) :
    Hold Lt (evaluateHOLFiniteState s mxIter).2 ∧
      wordOf (evaluateHOLFiniteState s mxIter).2 (nm "t") < wordOf s (nm "t") := by
  obtain ⟨w, hw, h1, h2⟩ := t_pos h hc
  have hst := stepsB_sound (σ := σ) (nm "t") false mxIter (by decide_cbv) s w hw hcomp
  have hst' : (evaluateHOLFiniteState s mxIter).2.locals.lookup (nm "t") = some (.val (.word (w - 1))) := by
    simpa [stepFun] using hst
  have hw1 : (w - 1).toNat = w.toNat - 1 := by
    rw [BitVec.toNat_sub]; simp; omega
  have hLr : Hold Lr (evaluateHOLFiniteState s mxIter).2 :=
    keep_gen (by decide_cbv) (by rcases hcomp with h | h <;> simp [LoopExit, h]) (hold_tail h)
  refine ⟨hold_cons ⟨w - 1, hst', Or.inr (by omega)⟩ hLr, ?_⟩
  simp only [wordOf, hst', hw]
  omega

theorem loop_cost : Inv.CostP σ guestCtx (Hold Lt) mxLoop ((8247 + 1) * (iterP + 1)) := by
  unfold mxLoop
  refine Inv.costP_while (fun s => wordOf s (nm "t")) 8247 (fun s h => h) (fun s => rfl)
    (Inv.CostP.pre iter_costLr (fun s _ h => hold_tail h.1)) ?_ ?_ ?_
  · intro s _ ⟨h, hc⟩ _ hcomp
    exact (iter_post h hc hcomp).1
  · intro s _ h hc
    obtain ⟨w, hw, -, h2⟩ := t_pos h hc
    simp only [wordOf, hw]; exact h2
  · intro k s _ ⟨h, hc, hk⟩ _ hcomp
    rw [← hk]; exact (iter_post h hc hcomp).2


theorem case_cost : Inv.CostP σ guestCtx (Hold Lt) mxCase
    (max ((1 + 9663676429 + 0) + max 0 0) ((1 + 9663676429 + 0) + (8247 + 1) * (iterP + 1))) := by
  unfold mxCase
  refine Inv.costP_ite (Inv.costP_of_cost (cost_seq (callC (InitECandidate.Solver.Walk.hFind23_cost (f := nm "memzero") (B := 9663676429) (by decide_cbv)) _)
      (cost_ite cost_skip (cost_store _ _))))
    (Inv.CostP.pre (seqK (L := Lt) (callC (InitECandidate.Solver.Walk.hFind23_cost (f := nm "memcpy") (B := 9663676429) (by decide_cbv)) _) (by decide_cbv) loop_cost)
      (fun s _ h => h.1))

theorem dl_v {s : PanSemStateFiniteExact 64 σ} {L : LF} (hmd : (nm "md", isW) ∈ L) (hnmd : (nm "nmd", s256) ∈ L)
    (h : Hold L s) {vs : List (ValueHOL 64)}
    (hvs : evs s [lv (nm "md"), lv (nm "nmd")] = some vs) {callee : HolFiniteMapExact MlS (ValueHOL 64)}
    {v : ValueHOL 64} {st : PanSemStateFiniteExact 64 σ}
    (hR : (fun vs s r t => Good (some r) →
      t.globals = s.globals ∧ t.memory = s.memory ∧ ∀ v, r = .returned v →
        InitECandidate.Solver.MemSafe.Helpers.DLRet vs s.memory v) vs (callEntryStateHOLFinite s callee)
        (.returned v) st) : s256 (some v) := by
  obtain ⟨P, hP⟩ := lk_of_hold hmd h
  obtain ⟨K, hK, hK2⟩ := lk_of_hold hnmd h
  obtain ⟨w, rfl, hw⟩ := InitECandidate.Solver.Divm.B16.dl_ret hvs (by rw [ev_lv]; exact hP)
    (by rw [ev_lv]; exact hK) hR
  exact ⟨w, rfl, by omega⟩

theorem tb_v {s : PanSemStateFiniteExact 64 σ} {L : LF} (hel : (nm "elen", smallNat 1024) ∈ L)
    (h : Hold L s) {vs : List (ValueHOL 64)}
    (hvs : evs s [lv (nm "ep"), lv (nm "elen")] = some vs) {callee : HolFiniteMapExact MlS (ValueHOL 64)}
    {v : ValueHOL 64} {st : PanSemStateFiniteExact 64 σ}
    (hR : bitReturn vs (callEntryStateHOLFinite s callee) (.returned v) st) : smallIndex (some v) := by
  obtain ⟨E, hE, hE1⟩ := lk_of_hold hel h
  obtain ⟨a0, r0, rfl, -, h1⟩ := evs_cons_inv hvs
  obtain ⟨a1, r1, rfl, e1, h2⟩ := evs_cons_inv h1
  rw [ev_lv, hE] at e1
  cases e1
  rw [evs_nil] at h2
  cases h2
  exact hR a0 E rfl hE1 v rfl

private theorem bfbCall {L : LF} {x : MlS} {p d : MlS} (hx : (x, smallNat 1024) ∈ L) :
    Inv.CostP σ guestCtx (Hold L)
      (callD (nm "bn_from_be") [lv p, lv x, lv d]) (1 + 1282 + 0) := by
  refine Inv.costP_callD InitECandidate.Solver.Improvements.FastPrimitives.bn_from_be_cost_small ?_
  intro s _ h vs hvs _
  obtain ⟨a0, r0, rfl, -, h1⟩ := evs_cons_inv hvs
  obtain ⟨a1, r1, rfl, e1, -⟩ := evs_cons_inv h1
  rw [ev_lv] at e1
  simp only [List.getElem?_cons_succ, List.getElem?_cons_zero]
  rw [← e1]; exact lk_of_hold hx h

private theorem decCallAP {L : LF} {F : Option (ValueHOL 64) → Prop} {x f : MlS} {sh : ShapeHOL}
    {args : List (ExpHOL 64)} {k : ProgHOL 64} {Bf Bk : Nat}
    {Pre : List (ValueHOL 64) → PanSemStateFiniteExact 64 σ → Prop}
    {R : List (ValueHOL 64) → PanSemStateFiniteExact 64 σ → PanSemResultExact 64 → PanSemStateFiniteExact 64 σ → Prop}
    (hx : freshIn L x = true)
    (hf : Inv.CalleeCostP σ guestCtx f Pre Bf)
    (hpre : ∀ s, InCtx s guestCtx → Hold L s → ∀ vs, evs s args = some vs → ∀ callee,
      Pre vs (callEntryStateHOLFinite s callee))
    (hsp : FunSpec σ guestCtx f R)
    (hpost : ∀ s, Hold L s → ∀ vs, evs s args = some vs → ∀ callee v st,
      R vs (callEntryStateHOLFinite s callee) (.returned v) st → F (some v))
    (hk : Inv.CostP σ guestCtx (Hold ((x, F) :: L)) k Bk) :
    Inv.CostP σ guestCtx (Hold L) (.decCall x sh f args k) (1 + Bf + Bk) := by
  refine Band.costP_decCall hf hpre hsp ?_
  intro s _ hL vs hvs callee v st hR _ _
  refine hk.pre ?_
  intro t _ ht; subst ht
  exact hold_cons (by rw [lk_set_self]; exact hpost s hL vs hvs callee v st hR) (hold_set hx v hL)

theorem body_cost (hbit : FunSpec σ guestCtx (nm "be_top_bit") bitReturn) :
    Inv.CostP σ guestCtx (Hold L0) mxBody 39006054732778395 := by
  unfold mxBody mxN mxAllocs mxW mxT
  exact Inv.CostP.mono
    (decCallK (by decide_cbv) (tc (f := nm "heap_mark") (B := 0) (by decide_cbv))
    (decA (F := s256) (by decide_cbv) (fun s h v hv => by
        obtain ⟨M, hM, hM1⟩ := lk_of_hold (L := L0) (x := nm "mlen") (F := smallNat 1024) (by simp [L0]) h
        exact quarter hM hM1 hv)
    (decCallW (by decide_cbv) (tc (f := nm "alloc") (B := 2) (by decide_cbv))
    (seqKP (bfbCall (by simp [L0])) (by decide_cbv)
    (decCallAP (F := s256) (by decide_cbv)
      InitECandidate.Solver.Improvements.FastPrimitives.digits_len_cost_small
      (fun s _ h vs hvs _ => by
        obtain ⟨a0, r0, rfl, -, h1⟩ := evs_cons_inv hvs
        obtain ⟨a1, r1, rfl, e1, -⟩ := evs_cons_inv h1
        rw [ev_lv] at e1
        simp only [List.getElem?_cons_succ, List.getElem?_cons_zero]
        rw [← e1]; exact lk_of_hold (by simp) h)
      (InitECandidate.Solver.MemSafe.Helpers.funSpec_digits_len guestCtx_code)
      (fun s h vs hvs callee v st hR => dl_v (by simp) (by simp) h hvs hR)
    (seqK (cost_ite (cost_seq (callC (InitECandidate.Solver.Walk.hFind23_cost (f := nm "memzero") (B := 9663676429) (by decide_cbv)) _)
      (cost_seq (callC (tc (f := nm "heap_release") (B := 0) (by decide_cbv)) _) (cost_return _))) cost_skip) (by decide_cbv)
    (decA (F := s256) (by decide_cbv) (fun s h v hv => by
        obtain ⟨M, hM, hM1⟩ := lk_of_hold (x := nm "blen") (F := smallNat 1024) (by simp [L0]) h
        exact quarter hM hM1 hv)
    (decCallK (by decide_cbv) (tc (f := nm "max") (B := 0) (by decide_cbv))
    (decCallW (by decide_cbv) (tc (f := nm "alloc") (B := 2) (by decide_cbv))
    (decCallK (by decide_cbv) (tc (f := nm "alloc") (B := 2) (by decide_cbv))
    (decCallK (by decide_cbv) (tc (f := nm "alloc") (B := 2) (by decide_cbv))
    (decCallW (by decide_cbv) (tc (f := nm "alloc") (B := 2) (by decide_cbv))
    (decCallK (by decide_cbv) (tc (f := nm "alloc") (B := 2) (by decide_cbv))
    (decCallK (by decide_cbv) (tc (f := nm "alloc") (B := 2) (by decide_cbv))
    (decCallK (by decide_cbv) (tc (f := nm "alloc") (B := 2) (by decide_cbv))
    (seqKP (bfbCall (by simp [L0])) (by decide_cbv)
    (seqKP (modCall (u := nm "bd") (m := lv (nm "nbd")) (r := "base") (by simp) (lv_s256 (by simp))) (by decide_cbv)
    (decCallA (F := smallIndex) (by decide_cbv) (tc (f := nm "be_top_bit") (B := 68719476754) (by decide_cbv)) hbit
      (fun s h vs hvs callee v st hR => tb_v (by simp [L0]) h hvs hR)
    (Inv.costP_seq (R := fun _ => True) case_cost (fun _ _ _ _ _ => trivial)
      (Inv.costP_of_cost (cost_seq (callC (tc (f := nm "bn_to_be") (B := 34359738377) (by decide_cbv)) _)
        (cost_seq (callC (tc (f := nm "heap_release") (B := 0) (by decide_cbv)) _) (cost_return _)))))))))))))))))))))))
    (by decide)

def MxPre (vs : List (ValueHOL 64)) (_ : PanSemStateFiniteExact 64 σ) : Prop :=
  smallNat 1024 vs[1]? ∧ smallNat 1024 vs[3]? ∧ smallNat 1024 vs[5]?

theorem mx_callee (hbit : FunSpec σ guestCtx (nm "be_top_bit") bitReturn) :
    Inv.CalleeCostP σ guestCtx (nm "modexp") MxPre 39006054732778395 := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, hlen, hall⟩ := InitECandidate.Solver.MemSafe.lookupCode_gen code_modexp hl
  refine Inv.CostP.pre (body_cost hbit) ?_
  rintro s _ ⟨hloc, hb, he, hm⟩
  have h7 : vs.length = 7 := by rw [← hlen]; rfl
  have l1 := (hall 1 (by decide) (by omega)).1
  have l3 := (hall 3 (by decide) (by omega)).1
  have l5 := (hall 5 (by decide) (by omega)).1
  rw [List.getElem?_eq_getElem (by omega)] at hb he hm
  intro p hp
  simp only [L0, List.mem_cons, List.not_mem_nil, or_false] at hp
  rcases hp with rfl | rfl | rfl
  · show smallNat 1024 (s.locals.lookup (nm "elen")); rw [hloc]; exact l3 ▸ he
  · show smallNat 1024 (s.locals.lookup (nm "mlen")); rw [hloc]; exact l5 ▸ hm
  · show smallNat 1024 (s.locals.lookup (nm "blen")); rw [hloc]; exact l1 ▸ hb

#print axioms mx_callee

end InitECandidate.Solver.ModB
