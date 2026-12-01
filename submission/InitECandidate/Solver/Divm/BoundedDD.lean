import InitECandidate.Solver.Divm.Again
import InitECandidate.Solver.Divm.DL
import InitECandidate.Solver.Udiv.Cost
import InitECandidate.Solver.MemSafe.Helpers.DigitsDiv
import InitECandidate.Solver.CallLd.Walk
import InitECandidate.Solver.MemSafe.Entry

/-!
# `digits_divmod` and `u256_divmod` with the small-digit `divmnu` bound

`u256_divmod` calls `digits_divmod(u, 8, b)`; there `n = digits_len(v, 8) ≤ 8`, `mm = digits_len(u, m) ≤ m = 8`
(`funSpec_digits_len`), and `divmnu(q, r, u, mm, v, n)` is reached only when `¬ (mm <+ n)`, i.e. `n ≤ mm ≤ 8`,
the entry condition of `Divm.bdm_costP`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Divm
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type}

def PreD (vs : List (ValueHOL 64)) (_ : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ MM N : BitVec 64, vs[3]? = some (.val (.word MM)) ∧ vs[5]? = some (.val (.word N)) ∧
    N.toNat ≤ MM.toNat ∧ MM.toNat ≤ 8

theorem bdm_callee : Inv.CalleeCostP σ guestCtx (nm "divmnu") PreD bdmExact3 := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, hlen, hall⟩ := InitECandidate.Solver.MemSafe.lookupCode_gen code_dm hl
  refine Inv.CostP.pre bdm_costP3 ?_
  rintro s _ ⟨hloc, MM, N, h3, h5, hle, h8⟩
  have hl3 : 3 < vs.length := by
    rcases vs with _ | ⟨_, _ | ⟨_, _ | ⟨_, _ | ⟨_, _⟩⟩⟩⟩ <;> simp_all
  have hl5 : 5 < vs.length := by
    rcases vs with _ | ⟨_, _ | ⟨_, _ | ⟨_, _ | ⟨_, _ | ⟨_, _ | ⟨_, _⟩⟩⟩⟩⟩⟩ <;> simp_all
  have e3 := (hall 3 (by simp [dmParams]) hl3).1
  have e5 := (hall 5 (by simp [dmParams]) hl5).1
  rw [List.getElem?_eq_getElem hl3] at h3
  rw [List.getElem?_eq_getElem hl5] at h5
  simp only [Option.some.injEq] at h3 h5
  refine ⟨MM, N, ?_, ?_, hle, h8⟩
  · rw [hloc]; rw [← h3]; exact e3
  · rw [hloc]; rw [← h5]; exact e5

#print axioms bdm_callee

section DD
open InitECandidate.Solver.MemSafe.Helpers

def tbF (g : MlS) : Option Nat := Shards.finalState.1.lookup g

theorem tbF_sound : TblSound σ guestCtx tbF := (Shards.finalState_sound_guest (σ := σ)).1

def Wd (x : MlS) (s : PanSemStateFiniteExact 64 σ) : Prop := ∃ w : BitVec 64, s.locals.lookup x = some (.val (.word w))
def Le8 (x : MlS) (s : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ w : BitVec 64, s.locals.lookup x = some (.val (.word w)) ∧ w.toNat ≤ 8

def QU (s : PanSemStateFiniteExact 64 σ) : Prop := Wd (nm "u") s ∧ Le8 (nm "m") s
def QA (s : PanSemStateFiniteExact 64 σ) : Prop := Wd (nm "u") s ∧ Wd (nm "v") s ∧ Le8 (nm "m") s
def QB (s : PanSemStateFiniteExact 64 σ) : Prop := Wd (nm "u") s ∧ Le8 (nm "m") s ∧ Le8 (nm "n") s
def QC (s : PanSemStateFiniteExact 64 σ) : Prop := Le8 (nm "n") s ∧ Le8 (nm "mm") s
def QD (s : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ N MM : BitVec 64, s.locals.lookup (nm "n") = some (.val (.word N)) ∧
    s.locals.lookup (nm "mm") = some (.val (.word MM)) ∧ N.toNat ≤ MM.toNat ∧ MM.toNat ≤ 8

theorem wd_set {x y : MlS} {v : ValueHOL 64} {s : PanSemStateFiniteExact 64 σ} (h : y ≠ x) (hw : Wd x s) :
    Wd x (setVarHOLFinite y v s) := by
  obtain ⟨w, hw⟩ := hw; exact ⟨w, by rw [TxAl.lk_setVar_ne h]; exact hw⟩

theorem le8_set {x y : MlS} {v : ValueHOL 64} {s : PanSemStateFiniteExact 64 σ} (h : y ≠ x) (hw : Le8 x s) :
    Le8 x (setVarHOLFinite y v s) := by
  obtain ⟨w, hw, h8⟩ := hw; exact ⟨w, by rw [TxAl.lk_setVar_ne h]; exact hw, h8⟩

theorem wd_keep {x : MlS} {p : ProgHOL 64} (hk : keepsB x p = true) {s : PanSemStateFiniteExact 64 σ}
    (hn : (evaluateHOLFiniteState s p).1 = none) (hw : Wd x s) : Wd x (evaluateHOLFiniteState s p).2 := by
  obtain ⟨w, hw⟩ := hw
  exact ⟨w, (keepsB_sound (σ := σ) x p hk s (Or.inl hn)).trans hw⟩

theorem le8_keep {x : MlS} {p : ProgHOL 64} (hk : keepsB x p = true) {s : PanSemStateFiniteExact 64 σ}
    (hn : (evaluateHOLFiniteState s p).1 = none) (hw : Le8 x s) : Le8 x (evaluateHOLFiniteState s p).2 := by
  obtain ⟨w, hw, h8⟩ := hw
  exact ⟨w, (keepsB_sound (σ := σ) x p hk s (Or.inl hn)).trans hw, h8⟩

/-- `digits_len(p, k)` with word arguments returns a word `≤ k`. -/
theorem dl_ret {s st : PanSemStateFiniteExact 64 σ} {vs : List (ValueHOL 64)} {a b : ExpHOL 64}
    {P K : BitVec 64} {v : ValueHOL 64} (hvs : evs s [a, b] = some vs)
    (ha : ev s a = some (.val (.word P))) (hb : ev s b = some (.val (.word K)))
    {e : PanSemStateFiniteExact 64 σ}
    (hR : Good (some (PanSemResultExact.returned v)) → st.globals = e.globals ∧ st.memory = e.memory ∧
      ∀ v', PanSemResultExact.returned v = .returned v' → DLRet vs e.memory v') :
    ∃ w : BitVec 64, v = .val (.word w) ∧ w.toNat ≤ K.toNat := by
  obtain ⟨va, vb, rfl, ha', hb'⟩ := InitECandidate.Solver.Spec.Inv.evs_two_inv hvs
  rw [ha] at ha'; rw [hb] at hb'
  cases ha'; cases hb'
  have := (hR ⟨by simp, by simp⟩).2.2 v rfl P K rfl
  obtain ⟨N', rfl, hle, -⟩ := this
  exact ⟨N', rfl, hle⟩

end DD

section DD2
open InitECandidate.Solver.MemSafe.Helpers

theorem leafG {p : ProgHOL 64} {B : Nat} (h : CallLd.costG tbF p = some B) : Cost σ guestCtx p B :=
  CallLd.costG_sound tbF_sound h

abbrev TC : ProgHOL 64 := .call none (nm "digits_to_u256") [lv (nm "r")]
abbrev CD : ProgHOL 64 := .call (some (none, none)) (nm "divmnu")
  [lv (nm "q"), lv (nm "r"), lv (nm "u"), lv (nm "mm"), lv (nm "v"), lv (nm "n")]

theorem l_tail : Inv.CostP σ guestCtx QD (.seq CD TC) ((1 + bdmExact3 + 0) + 1) := by
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (leafG (by decide_cbv)))
  refine Inv.costP_callD bdm_callee ?_
  rintro s _ ⟨N, MM, hn, hmm, hle, h8⟩ vs hvs callee
  obtain ⟨a1, r1, rfl, -, h1⟩ := evs_cons_inv hvs
  obtain ⟨a2, r2, rfl, -, h2⟩ := evs_cons_inv h1
  obtain ⟨a3, r3, rfl, -, h3⟩ := evs_cons_inv h2
  obtain ⟨a4, r4, rfl, h4, h4'⟩ := evs_cons_inv h3
  obtain ⟨a5, r5, rfl, -, h5⟩ := evs_cons_inv h4'
  obtain ⟨a6, r6, rfl, h6, h6'⟩ := evs_cons_inv h5
  rw [ev_lv, hmm] at h4; rw [ev_lv, hn] at h6
  cases h4; cases h6
  exact ⟨MM, N, rfl, rfl, hle, h8⟩

theorem qd_keep {p : ProgHOL 64} (hk1 : keepsB (nm "n") p = true) (hk2 : keepsB (nm "mm") p = true) :
    Hoare σ guestCtx QD p (fun r t => r = none → QD t) := by
  intro s _ ⟨N, MM, hn, hmm, hle, h8⟩ _ hnone
  exact ⟨N, MM, (keepsB_sound (σ := σ) _ p hk1 s (Or.inl hnone)).trans hn,
    (keepsB_sound (σ := σ) _ p hk2 s (Or.inl hnone)).trans hmm, hle, h8⟩

theorem qc_keep {p : ProgHOL 64} (hk1 : keepsB (nm "n") p = true) (hk2 : keepsB (nm "mm") p = true) :
    Hoare σ guestCtx QC p (fun r t => r = none → QC t) := by
  intro s _ ⟨h1, h2⟩ _ hnone
  exact ⟨le8_keep hk1 hnone h1, le8_keep hk2 hnone h2⟩

def QCi (s : PanSemStateFiniteExact 64 σ) : Prop :=
  QC s ∧ ∃ w : BitVec 64, s.locals.lookup (nm "i") = some (.val (.word w)) ∧ w.toNat ≤ (BitVec.ofNat 64 16).toNat

def QDi (s : PanSemStateFiniteExact 64 σ) : Prop :=
  QD s ∧ ∃ w : BitVec 64, s.locals.lookup (nm "i") = some (.val (.word w)) ∧ w.toNat ≤ (BitVec.ofNat 64 8).toNat

theorem ddz_cost {I : PanSemStateFiniteExact 64 σ → Prop} {b : String} {k : Nat}
    (hclk : ∀ s, I s → I (decClockHOLFinite s))
    (hinv : Hoare σ guestCtx I (match ddZero b k with | .while _ bd => bd | p => p) (fun r t => r = none → I t))
    (hcost : InitECandidate.Solver.Tight.costFinT (match ddZero b k with | .while _ bd => bd | p => p) = some 0)
    (hnc : noContB (match ddZero b k with | .while _ bd => bd | p => p) = true)
    (hst : stepsB (nm "i") true (match ddZero b k with | .while _ bd => bd | p => p) = true) :
    Inv.CostP σ guestCtx (fun s => I s ∧ ∃ w : BitVec 64, s.locals.lookup (nm "i") = some (.val (.word w)) ∧
      w.toNat ≤ (BitVec.ofNat 64 k).toNat) (ddZero b k) (((BitVec.ofNat 64 k).toNat + 1) * (0 + 1)) :=
  costP_while_inc_lowerC (I := I) (c := BitVec.ofNat 64 k) hclk
    (Inv.costP_of_cost (InitECandidate.Solver.Tight.cost_guest_costAT hcost))
    (hoare_pre hinv (fun _ _ h => h.1)) (noContB_sound _ hnc) (stepsB_sound _ true _ hst)

abbrev tailPrice : Nat := ((BitVec.ofNat 64 16).toNat + 1) * (0 + 1) + (1 + (0 + (((BitVec.ofNat 64 8).toNat + 1) * (0 + 1) +
  ((1 + bdmExact3 + 0) + 1))))

theorem l_ddtail : Inv.CostP σ guestCtx QCi ddTail tailPrice := by
  unfold ddTail
  refine Inv.costP_seq (R := QC) (ddz_cost (I := QC) (fun s h => h) (qc_keep (by decide_cbv) (by decide_cbv)) (by decide_cbv) (by decide_cbv) (by decide_cbv))
    (fun s hs h ht hn => (qc_keep (by decide_cbv) (by decide_cbv)) s hs h.1 ht hn) ?_
  refine Inv.costP_seq (R := QD) (Inv.costP_of_cost (leafG (by decide_cbv))) ?_ ?_
  · refine hoare_ite ?_ ?_
    · exact hoare_tailCall (funSpec_true _) fun _ _ _ _ _ _ _ _ _ _ h => by cases h
    · refine hoare_skip fun s _ ⟨⟨⟨N, hn, hN⟩, ⟨MM, hmm, hMM⟩⟩, hc⟩ _ => ⟨N, MM, hn, hmm, ?_, hMM⟩
      obtain ⟨x, y, hx, hy, hxy⟩ := ev_cmp_inv hc
      rw [ev_lv, hmm] at hx; rw [ev_lv, hn] at hy
      cases hx; cases hy
      simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hxy
      by_contra hlt
      have : Flapjack.Compiler.Encoders.Asm.wordCmpHOL .lower MM N = true := by
        simp only [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, BitVec.lt_def, decide_eq_true_eq]; omega
      rw [this] at hxy
      simp at hxy
  refine Inv.costP_seq (R := QDi) (Inv.costP_of_cost (leafG (p := .assign .local (nm "i") (cw 0)) (by decide_cbv))) ?_ ?_
  · refine hoare_assign fun s _ ⟨N, MM, hn, hmm, hle, h8⟩ v hv _ => fun _ => ?_
    rw [ev_cw] at hv; cases hv
    refine ⟨⟨N, MM, by rw [TxAl.lk_setVar_ne (by decide)]; exact hn, by rw [TxAl.lk_setVar_ne (by decide)]; exact hmm, hle, h8⟩,
      BitVec.ofNat 64 0, lk_set_self _ _ _, by decide⟩
  refine Inv.costP_seq (R := QD) (ddz_cost (I := QD) (fun s h => h) (qd_keep (by decide_cbv) (by decide_cbv)) (by decide_cbv) (by decide_cbv) (by decide_cbv))
    (fun s hs h ht hn => (qd_keep (by decide_cbv) (by decide_cbv)) s hs h.1 ht hn) ?_
  exact l_tail

end DD2

section DD3
open InitECandidate.Solver.MemSafe.Helpers

theorem dlCost : CalleeCost σ guestCtx (nm "digits_len") 18446744073709551617 :=
  calleeCost_of_tbl (Shards.finalState_sound_guest (σ := σ)).1 (by decide_cbv)

theorem l_mm : Inv.CostP σ guestCtx QB
    (.decCall (nm "mm") .one (nm "digits_len") [lv (nm "u"), lv (nm "m")] (.dec (nm "i") .one (cw 0) ddTail))
    (1 + (8 * (dlIt + 1) + 0) + tailPrice) := by
  refine FourthConditionalCallCost.costP_decCall (Pre := DLPre 8) (dl_callee 8) ?_ (funSpec_digits_len guestCtx_code) ?_
  · rintro s _ ⟨_, ⟨M, hm, hM⟩, _⟩ vs hvs callee
    obtain ⟨a, r1, rfl, -, h1⟩ := evs_cons_inv hvs
    obtain ⟨b, r2, rfl, hb, h2⟩ := evs_cons_inv h1
    rw [ev_lv, hm] at hb
    cases hb
    exact ⟨M, rfl, hM⟩
  rintro s _ ⟨⟨U, hu⟩, ⟨M, hm, hM⟩, hn⟩ vs hvs callee v st hR _ _
  obtain ⟨w, rfl, hw⟩ := dl_ret hvs (by rw [ev_lv]; exact hu) (by rw [ev_lv]; exact hm) hR
  refine Inv.costP_dec fun t _ ht val hval _ => Inv.CostP.pre l_ddtail ?_
  rintro t' _ rfl
  subst ht
  rw [ev_cw] at hval; cases hval
  refine ⟨⟨le8_set (by decide) (le8_set (by decide) ?_), le8_set (by decide) ⟨w, lk_set_self _ _ _, by omega⟩⟩,
    BitVec.ofNat 64 0, lk_set_self _ _ _, by decide⟩
  exact hn

theorem l_n : Inv.CostP σ guestCtx QA
    (.decCall (nm "n") .one (nm "digits_len") [lv (nm "v"), cw 8]
      (.decCall (nm "mm") .one (nm "digits_len") [lv (nm "u"), lv (nm "m")] (.dec (nm "i") .one (cw 0) ddTail)))
    (1 + (8 * (dlIt + 1) + 0) + (1 + (8 * (dlIt + 1) + 0) + tailPrice)) := by
  refine FourthConditionalCallCost.costP_decCall (Pre := DLPre 8) (dl_callee 8) ?_ (funSpec_digits_len guestCtx_code) ?_
  · rintro s _ _ vs hvs callee
    obtain ⟨a, r1, rfl, -, h1⟩ := evs_cons_inv hvs
    obtain ⟨b, r2, rfl, hb, h2⟩ := evs_cons_inv h1
    rw [ev_cw] at hb
    cases hb
    exact ⟨_, rfl, by decide⟩
  rintro s _ ⟨hu, ⟨V, hv⟩, hm⟩ vs hvs callee v st hR _ _
  obtain ⟨w, rfl, hw⟩ := dl_ret hvs (by rw [ev_lv]; exact hv) (ev_cw s 8) hR
  refine Inv.CostP.pre l_mm ?_
  rintro t _ rfl
  refine ⟨wd_set (by decide) hu, le8_set (by decide) hm, ⟨w, lk_set_self _ _ _, ?_⟩⟩
  simpa using hw

abbrev ddPrice : Nat := 1 + (1 + (8 * (dlIt + 1) + 0) + (1 + (8 * (dlIt + 1) + 0) + tailPrice))

theorem l_dd : Inv.CostP σ guestCtx QU ddBody ddPrice := by
  unfold ddBody
  refine Inv.costP_dec fun s _ h _ _ _ => Inv.CostP.pre (P := QU) ?_
    (by rintro t _ rfl; exact ⟨wd_set (by decide) h.1, le8_set (by decide) h.2⟩)
  refine Inv.costP_dec fun s _ h _ _ _ => Inv.CostP.pre (P := QU) ?_
    (by rintro t _ rfl; exact ⟨wd_set (by decide) h.1, le8_set (by decide) h.2⟩)
  refine Inv.costP_dec fun s _ h val hval _ => Inv.CostP.pre (P := QA) ?_ ?_
  · refine Inv.costP_seq (Inv.costP_of_cost (leafG (p := .call (some (none, none)) (nm "u256_to_digits") [lv (nm "v"), lv (nm "d")]) (by decide_cbv))) ?_ l_n
    intro s _ ⟨h1, h2, h3⟩ _ hn
    exact ⟨wd_keep (by decide_cbv) hn h1, wd_keep (by decide_cbv) hn h2, le8_keep (by decide_cbv) hn h3⟩
  · rintro t _ rfl
    obtain ⟨x, y, -, -, rfl⟩ := InitECandidate.Solver.Spec.Inv.ev_add2_inv hval
    exact ⟨wd_set (by decide) h.1, ⟨_, lk_set_self _ _ _⟩, le8_set (by decide) h.2⟩

def PreDD (vs : List (ValueHOL 64)) (_ : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ U M : BitVec 64, vs[0]? = some (.val (.word U)) ∧ vs[1]? = some (.val (.word M)) ∧ M.toNat ≤ 8

theorem dd_callee : Inv.CalleeCostP σ guestCtx (nm "digits_divmod") PreDD ddPrice := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, hlen, hall⟩ := InitECandidate.Solver.MemSafe.lookupCode_gen code_digits_divmod hl
  refine Inv.CostP.pre l_dd ?_
  rintro s _ ⟨hloc, U, M, h0, h1, h8⟩
  have hl1 : 1 < vs.length := by
    rcases vs with _ | ⟨_, _ | ⟨_, _⟩⟩ <;> simp_all
  have e0 := (hall 0 (by simp) (by omega)).1
  have e1 := (hall 1 (by simp) hl1).1
  rw [List.getElem?_eq_getElem (by omega)] at h0
  rw [List.getElem?_eq_getElem hl1] at h1
  simp only [Option.some.injEq] at h0 h1
  refine ⟨⟨U, ?_⟩, ⟨M, ?_, h8⟩⟩
  · rw [hloc, ← h0]; exact e0
  · rw [hloc, ← h1]; exact e1

#print axioms dd_callee

end DD3

section UDM
open InitECandidate.Solver.MemSafe.Helpers

def udS1 : ProgHOL 64 :=
  ProgHOL.ite (ExpHOL.cmp .equal (ExpHOL.op .or [ExpHOL.rfield 0 (ExpHOL.var .local (nm "b")), ExpHOL.rfield 1 (ExpHOL.var .local (nm "b")), ExpHOL.rfield 2 (ExpHOL.var .local (nm "b")), ExpHOL.rfield 3 (ExpHOL.var .local (nm "b"))]) ((cw 0))) (ProgHOL.return (ExpHOL.rstruct [(cw 0), (cw 0), (cw 0), (cw 0), (cw 0), (cw 0), (cw 0), (cw 0)])) (ProgHOL.skip)

def udS4 : ProgHOL 64 :=
  ProgHOL.ite (ExpHOL.cmp .equal (ExpHOL.var .local (nm "lt")) ((cw 1))) (ProgHOL.return (ExpHOL.rstruct [(cw 0), (cw 0), (cw 0), (cw 0), ExpHOL.rfield 0 (ExpHOL.var .local (nm "a")), ExpHOL.rfield 1 (ExpHOL.var .local (nm "a")), ExpHOL.rfield 2 (ExpHOL.var .local (nm "a")), ExpHOL.rfield 3 (ExpHOL.var .local (nm "a"))])) (ProgHOL.skip)

def udS7 : ProgHOL 64 :=
  ProgHOL.decCall (nm "qr") (ShapeHOL.comb [ShapeHOL.one, ShapeHOL.one]) (nm "udivmod") [ExpHOL.rfield 0 (ExpHOL.var .local (nm "a")), ExpHOL.rfield 0 (ExpHOL.var .local (nm "b"))] (ProgHOL.return (ExpHOL.rstruct [ExpHOL.rfield 0 (ExpHOL.var .local (nm "qr")), (cw 0), (cw 0), (cw 0), ExpHOL.rfield 1 (ExpHOL.var .local (nm "qr")), (cw 0), (cw 0), (cw 0)]))

def udS6 : ProgHOL 64 :=
  ProgHOL.ite (ExpHOL.cmp .equal (ExpHOL.op .or [ExpHOL.rfield 1 (ExpHOL.var .local (nm "a")), ExpHOL.rfield 2 (ExpHOL.var .local (nm "a")), ExpHOL.rfield 3 (ExpHOL.var .local (nm "a")), ExpHOL.rfield 1 (ExpHOL.var .local (nm "b")), ExpHOL.rfield 2 (ExpHOL.var .local (nm "b")), ExpHOL.rfield 3 (ExpHOL.var .local (nm "b"))]) ((cw 0))) udS7 (ProgHOL.skip)

def udS11 : ProgHOL 64 :=
  ProgHOL.decCall (nm "q") (ShapeHOL.comb [ShapeHOL.one, ShapeHOL.one, ShapeHOL.one, ShapeHOL.one]) (nm "digits_to_u256") [ExpHOL.op .add [ExpHOL.var .global (nm "u256_ws"), (cw 216)]] (ProgHOL.return (ExpHOL.rstruct [ExpHOL.rfield 0 (ExpHOL.var .local (nm "q")), ExpHOL.rfield 1 (ExpHOL.var .local (nm "q")), ExpHOL.rfield 2 (ExpHOL.var .local (nm "q")), ExpHOL.rfield 3 (ExpHOL.var .local (nm "q")), ExpHOL.rfield 0 (ExpHOL.var .local (nm "r")), ExpHOL.rfield 1 (ExpHOL.var .local (nm "r")), ExpHOL.rfield 2 (ExpHOL.var .local (nm "r")), ExpHOL.rfield 3 (ExpHOL.var .local (nm "r"))]))

def udS10 : ProgHOL 64 :=
  ProgHOL.decCall (nm "r") (ShapeHOL.comb [ShapeHOL.one, ShapeHOL.one, ShapeHOL.one, ShapeHOL.one]) (nm "digits_divmod") [ExpHOL.var .local (nm "u"), (cw 8), ExpHOL.var .local (nm "b")] udS11

def udS9 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "u256_to_digits") [ExpHOL.var .local (nm "u"), ExpHOL.var .local (nm "a")]) udS10

def udS8 : ProgHOL 64 :=
  ProgHOL.dec (nm "u") .one (ExpHOL.op .add [ExpHOL.var .global (nm "u256_ws"), (cw 424)]) udS9

def udS5 : ProgHOL 64 :=
  ProgHOL.seq udS6 udS8

def udS3 : ProgHOL 64 :=
  ProgHOL.seq udS4 udS5

def udS2 : ProgHOL 64 :=
  ProgHOL.decCall (nm "lt") .one (nm "u256_lt") [ExpHOL.var .local (nm "a"), ExpHOL.var .local (nm "b")] udS3

def udS0 : ProgHOL 64 :=
  ProgHOL.seq udS1 udS2


theorem udS1_c : CallLd.costS tbF udS1 = some 0 := by decide_cbv
theorem udS4_c : CallLd.costS tbF udS4 = some 0 := by decide_cbv
theorem udS6_c : CallLd.costS tbF udS6 = some 18446744073709551619 := by decide_cbv
theorem udS11_c : CallLd.costS tbF udS11 = some 1 := by decide_cbv

theorem c10P : Inv.CostP σ guestCtx (Wd (nm "u")) udS10 (1 + ddPrice + 1) := by
  unfold udS10
  refine FourthConditionalCallCost.costP_decCall dd_callee ?_ (funSpec_true _) ?_
  · rintro s _ ⟨U, hu⟩ vs hvs callee
    obtain ⟨a, r1, rfl, ha, h1⟩ := evs_cons_inv hvs
    obtain ⟨b, r2, rfl, hb, -⟩ := evs_cons_inv h1
    have hu' : ev s (ExpHOL.var .local (nm "u")) = some (.val (.word U)) := hu
    rw [hu'] at ha; rw [ev_cw] at hb
    cases ha; cases hb
    exact ⟨U, BitVec.ofNat 64 8, rfl, rfl, by decide⟩
  · intro s _ _ vs _ callee v st _ _ _
    exact Inv.CostP.pre (Inv.costP_of_cost (CallLd.costS_sound tbF_sound udS11 _ udS11_c)) (fun _ _ _ => trivial)

theorem c8 : Cost σ guestCtx udS8 (1 + (1 + ddPrice + 1)) := by
  apply Inv.cost_of_costP_true
  unfold udS8
  refine Inv.costP_dec fun s _ _ val hval _ => Inv.CostP.pre (P := Wd (nm "u")) ?_ ?_
  · unfold udS9
    refine Inv.costP_seq (Inv.costP_of_cost (leafG (p := .call (some (none, none)) (nm "u256_to_digits")
      [ExpHOL.var .local (nm "u"), ExpHOL.var .local (nm "a")]) (by decide_cbv))) ?_ c10P
    intro t _ h _ hn
    exact wd_keep (by decide_cbv) hn h
  · rintro t _ rfl
    obtain ⟨x, y, -, -, rfl⟩ := InitECandidate.Solver.Spec.Inv.ev_add2_inv hval
    exact ⟨_, lk_set_self _ _ _⟩

abbrev udmPrice : Nat := 0 + (1 + 0 + (0 + (max (1 + Udiv.udPrice + 0) 0 + (1 + (1 + ddPrice + 1)))))

theorem udm_body : Cost σ guestCtx udS0 udmPrice :=
  cost_seq (CallLd.costS_sound tbF_sound udS1 _ udS1_c)
    (cost_decCall (calleeCost_of_tbl (B := 0) (Shards.finalState_sound_guest (σ := σ)).1 (by decide_cbv))
      (cost_seq (CallLd.costS_sound tbF_sound udS4 _ udS4_c)
        (cost_seq (cost_ite (cost_decCall Udiv.ud_cost (cost_return _)) cost_skip) c8)))

theorem code_udm : guestCode (nm "u256_divmod") = some ([(nm "a", shK 4), (nm "b", shK 4)], udS0, shK 8) := by
  have h : fnEntry Guest.Software.guestFn_u256_divmod = (nm "u256_divmod", [(nm "a", shK 4), (nm "b", shK 4)], udS0, shK 8) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 69) (by decide)) ⟨_, rfl⟩ h

theorem udm_cost : CalleeCost σ guestCtx (nm "u256_divmod") udmPrice := by
  intro vs actual callee rs lookup
  obtain ⟨ps, h⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_udm] at h
  have : actual = udS0 := (congrArg (fun entry => entry.2.1) (Option.some.inj h)).symm
  rw [this]
  exact udm_body

#print axioms udm_cost

end UDM

end InitECandidate.Solver.Divm
