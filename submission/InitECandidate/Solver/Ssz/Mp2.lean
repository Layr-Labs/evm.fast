import InitECandidate.Solver.Ssz.Mp
import InitECandidate.Solver.Ssz.Two
import InitECandidate.Solver.Band.Rules
import InitECandidate.Solver.Fe.Nf
import InitECandidate.Solver.MemSafe.Ssz.Clog

/-!
# `merkleize_progressive`: the dear levels are few

The level loop `while off <+ n { cnt = n - off; if size <+ cnt { cnt = size }; merkleize(…, cnt, size, …); off += size;
size <<= 2; k += 1 }` is bounded by the memory domain (`Ssz.mp_hits`), but `size` is a power of two that leaves the
word after at most 32 levels; from then on `size = 0`, so `cnt = 0` (the loop runs only while `off <+ n`) and
`merkleize` takes its `n == 0` exit at once (`mk0_cost`). `Two.costP_while_two` charges the full `merkleize` price to
at most 65 iterations and the `n == 0` price to the rest.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Ssz.Mp2
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)

variable {σ : Type}

def vv (s : String) : ExpHOL 64 := lv (nm s)
def cl2 (f : String) (args : List (ExpHOL 64)) : ProgHOL 64 := .call (some (none, none)) (nm f) args

/-! ## `merkleize` with `n = 0` -/

def nZ (s : PanSemStateFiniteExact 64 σ) : Prop := s.locals.lookup (nm "n") = some (.val (.word 0))

def mkRet : ProgHOL 64 :=
  .seq (cl2 "memcpy" [vv "out", .op .add [.var .global (nm "zero_hashes"), .panop .mul [vv "target", cw 32]], cw 32])
    (.return (cw 0))

def mkK3 : ProgHOL 64 := .seq (.ite (.cmp .equal (vv "n") (cw 0)) mkRet .skip) mkRest

theorem eMk : mkBody = .decCall (nm "dl") .one (nm "ceil_log2") [vv "limit"]
    (.decCall (nm "dn") .one (nm "ceil_log2") [vv "n"]
      (.decCall (nm "target") .one (nm "max") [vv "dl", vv "dn"] mkK3)) := rfl

def bRet : Nat := 137438953509

theorem costP_false {P : PanSemStateFiniteExact 64 σ → Prop} {p : ProgHOL 64} (h : ∀ s, P s → False) :
    Inv.CostP σ guestCtx P p 0 := fun s _ hp _ => (h s hp).elim

theorem hoare_false {P : PanSemStateFiniteExact 64 σ → Prop} {p : ProgHOL 64}
    {Q : Option (PanSemResultExact 64) → PanSemStateFiniteExact 64 σ → Prop} (h : ∀ s, P s → False) :
    Hoare σ guestCtx P p Q := fun s _ hp _ => (h s hp).elim

theorem k3_cost : Inv.CostP σ guestCtx nZ mkK3 (max bRet 0 + 0) := by
  unfold mkK3
  refine Inv.costP_seq (R := fun _ => False) ?_ ?_ (costP_false (fun _ h => h))
  · refine Inv.costP_ite (Inv.costP_of_cost (InitECandidate.Solver.Tight.cost_guest_costAT (by decide_cbv)))
      (fun s _ hp _ => ?_)
    exfalso
    have h := ev_cmp (o := .equal) (s := s) (a := vv "n") (b := cw 0) (by exact hp.1) (ev_cw s 0)
    rw [hp.2] at h
    simp [wordCmpHOL] at h
  · refine hoare_ite (fun s _ _ _ h => absurd h (InitECandidate.Solver.Fe.nf_sound _ (by decide_cbv) s)) ?_
    intro s _ hp _ _
    have h := ev_cmp (o := .equal) (s := s) (a := vv "n") (b := cw 0) (by exact hp.1) (ev_cw s 0)
    rw [hp.2] at h
    simp [wordCmpHOL] at h

/-! ## `ceil_log2(0)` -/

theorem cl_false {s : PanSemStateFiniteExact 64 σ}
    (hn : s.locals.lookup (nm "n") = some (.val (.word 0))) (hc : CondTrue s MemSafe.Ssz.clCond) : False := by
  obtain ⟨w, hw, hw0⟩ := condTrue_iff.mp hc
  simp only [MemSafe.Ssz.clCond, ev, evalHOLExact] at hw
  split at hw
  · rename_i x y hx hy
    have hy' : s.locals.lookup (nm "n") = some (.val (.word y)) := hy
    rw [hn] at hy'
    simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hy'
    subst hy'
    simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hw
    apply hw0
    rw [← hw]
    simp [wordCmpHOL]
  · simp at hw

theorem cl0 : Inv.CalleeCostP σ guestCtx (nm "ceil_log2") (fun vs _ => vs = [.val (.word 0)]) 1 := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, rfl, -, hA⟩ := lookupCode_one MemSafe.Ssz.code_ceil_log2 hl
  unfold MemSafe.Ssz.clBody
  refine Inv.costP_dec fun s _ ⟨hloc, hv⟩ v _ _ => ?_
  simp only [List.cons.injEq, and_true] at hv
  subst hv
  have hn : (setVarHOLFinite (nm "d") v s).locals.lookup (nm "n") = some (.val (.word 0)) := by
    rw [lk_set_ne _ _ (by decide), hloc]; exact hA
  refine (Inv.costP_seq (R := fun _ => True)
    (Inv.costP_while (I := fun t => t.locals.lookup (nm "n") = some (.val (.word 0))) (fun _ => 0) 0
      (fun _ h => h) (fun _ => rfl) (Inv.costP_of_cost (cost_assign _ _ _))
      (hoare_false fun t h => cl_false h.1 h.2) (fun _ _ _ _ => le_refl _)
      (fun _ => hoare_false fun t h => cl_false h.1 h.2.1))
    (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))).pre ?_ |>.mono (by omega)
  intro t _ ht
  subst ht
  exact hn

/-! ## `merkleize` with `n = limit = 0` -/

def mk0Pre (vs : List (ValueHOL 64)) (_ : PanSemStateFiniteExact 64 σ) : Prop :=
  vs[1]? = some (.val (.word 0)) ∧ vs[2]? = some (.val (.word 0))

def bMk0 : Nat := 1 + 1 + (1 + 1 + (1 + 0 + (max bRet 0 + 0)))

theorem evs_single {s : PanSemStateFiniteExact 64 σ} {e : ExpHOL 64} {vs : List (ValueHOL 64)}
    (h : evs s [e] = some vs) : ∃ v, vs = [v] ∧ ev s e = some v := by
  obtain ⟨v, vs', rfl, hv, h'⟩ := Spec.evs_cons_inv h
  have h0 : evs s ([] : List (ExpHOL 64)) = some [] := Spec.evs_nil
  rw [h0] at h'
  cases h'
  exact ⟨v, rfl, hv⟩

theorem mk0_cost : Inv.CalleeCostP σ guestCtx (nm "merkleize") mk0Pre bMk0 := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, C, D, rfl, -, -, -, -, -, hB, hC, -⟩ :=
    MemSafe.Bn.lookupCode_four code_mk (by decide) hl
  refine Inv.CostP.pre (P := fun s => s.locals.lookup (nm "n") = some (.val (.word 0)) ∧
      s.locals.lookup (nm "limit") = some (.val (.word 0))) ?_ ?_
  rotate_left
  · intro s _ ⟨hloc, h1, h2⟩
    simp only [List.getElem?_cons_succ, List.getElem?_cons_zero] at h1 h2
    rw [hloc]
    exact ⟨hB.trans h1, hC.trans h2⟩
  rw [eMk]
  unfold bMk0
  refine Band.costP_decCall cl0 ?_ (funSpec_true _) ?_
  · intro s _ hp vs hvs _
    obtain ⟨v, rfl, hv⟩ := evs_single hvs
    have : ev s (vv "limit") = some (.val (.word 0)) := hp.2
    rw [this] at hv; cases hv; rfl
  intro s _ hp _ _ _ v st _ _ _
  refine Inv.CostP.pre (P := fun t => t.locals.lookup (nm "n") = some (.val (.word 0))) ?_ ?_
  rotate_left
  · intro t _ ht; subst ht
    rw [lk_set_ne _ _ (by decide)]; exact hp.1
  refine Band.costP_decCall cl0 ?_ (funSpec_true _) ?_
  · intro s _ hp vs hvs _
    obtain ⟨v, rfl, hv⟩ := evs_single hvs
    have : ev s (vv "n") = some (.val (.word 0)) := hp
    rw [this] at hv; cases hv; rfl
  intro s _ hp _ _ _ v st _ _ _
  refine Inv.CostP.pre (P := nZ) ?_ ?_
  rotate_left
  · intro t _ ht; subst ht
    unfold nZ; rw [lk_set_ne _ _ (by decide)]; exact hp
  refine Band.costP_decCall (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True)
    (InitECandidate.Solver.Tight.tblT_sound _ _ (by decide_cbv))) (fun _ _ _ _ _ _ => trivial)
    (funSpec_true _) ?_
  intro s _ hp _ _ _ v st _ _ _
  refine k3_cost.pre ?_
  intro t _ ht; subst ht
  unfold nZ; rw [lk_set_ne _ _ (by decide)]; exact hp

/-! ## The level loop -/

def mpC : ExpHOL 64 := .cmp .lower (vv "off") (vv "n")

def mpIte : ProgHOL 64 := .ite (.cmp .lower (vv "size") (vv "cnt")) (.assign .local (nm "cnt") (vv "size")) .skip

theorem eMpIt : mpIt = .dec (nm "cnt") .one (.op .sub [vv "n", vv "off"]) (.seq mpIte (.seq mpCall mpRestIt)) := rfl

theorem eMpCall : mpCall = .call (some (none, none)) (nm "merkleize")
    [.op .add [vv "p", .panop .mul [vv "off", cw 32]], vv "cnt", vv "size",
      .op .add [vv "roots", .panop .mul [vv "k", cw 32]]] := rfl

/-- `size` is a power of two (`0` once it has left the word). -/
def SzI (s : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ e : Nat, s.locals.lookup (nm "size") = some (.val (.word (BitVec.ofNat 64 (2 ^ e))))

def Big (s : PanSemStateFiniteExact 64 σ) : Prop :=
  ¬ s.locals.lookup (nm "size") = some (.val (.word 0))

def μw (w : BitVec 64) : Nat := if w = 0 then 0 else 64 - Nat.log2 w.toNat

def μ1 (s : PanSemStateFiniteExact 64 σ) : Nat :=
  match s.locals.lookup (nm "size") with
  | some (.val (.word w)) => μw w
  | _ => 0

theorem μ1_le (s : PanSemStateFiniteExact 64 σ) : μ1 s ≤ 64 := by
  unfold μ1; split
  · unfold μw; split <;> omega
  · omega

theorem pow_zero_of {e : Nat} (he : ¬ e < 64) : BitVec.ofNat 64 (2 ^ e) = 0 := by
  apply BitVec.eq_of_toNat_eq
  rw [BitVec.toNat_ofNat]
  show 2 ^ e % 2 ^ 64 = 0
  exact Nat.mod_eq_zero_of_dvd (Nat.pow_dvd_pow 2 (by omega))

theorem pow_toNat {e : Nat} (he : e < 64) : (BitVec.ofNat 64 (2 ^ e)).toNat = 2 ^ e := by
  rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (Nat.pow_lt_pow_right (by decide) he)]

theorem μw_pow (e : Nat) : μw (BitVec.ofNat 64 (2 ^ e)) = if e < 64 then 64 - e else 0 := by
  unfold μw
  by_cases he : e < 64
  · have hne : BitVec.ofNat 64 (2 ^ e) ≠ 0 := by
      intro h
      have := congrArg BitVec.toNat h
      rw [pow_toNat he] at this
      simp at this
    rw [if_neg hne, if_pos he, pow_toNat he, Nat.log2_two_pow]
  · rw [if_pos (pow_zero_of he), if_neg he]

theorem shl_pow (e : Nat) : (BitVec.ofNat 64 (2 ^ e)) <<< (2 : Nat) = BitVec.ofNat 64 (2 ^ (e + 2)) := by
  apply BitVec.eq_of_toNat_eq
  rw [BitVec.toNat_shiftLeft, BitVec.toNat_ofNat, BitVec.toNat_ofNat, Nat.shiftLeft_eq, Nat.mod_mul_mod, pow_add]

theorem steps_shl_const (i : MlS) :
    Steps σ i (fun v => v <<< (BitVec.ofNat 64 2).toNat)
      (.assign .local i (.shift .lsl (.var .local i) (.const (BitVec.ofNat 64 2))) : ProgHOL 64) := by
  intro s v hv hexit
  revert hexit
  rw [evaluateHOLFiniteState_eq_evaluate_def]
  have hk : ¬ ((BitVec.ofNat 64 2).toNat ≠ 0 ∧ 64 ≤ (BitVec.ofNat 64 2).toNat) := by decide
  simp [evalHOLExact, hv, wordShiftHOL, isValidValueHOLFinite, lookupKvarHOLFinite,
      setKvarHOLFinite, shapeOfHOLExact, shapeEqHOL, setVarHOLFinite, FUPDATE]

theorem size_steps : Steps σ (nm "size") (fun v => v <<< (BitVec.ofNat 64 2).toNat) mpIt := by
  rw [eMpIt]
  refine steps_dec (by decide) (steps_seq_right (keepsB_sound _ _ (by decide)) (noContB_sound _ (by decide))
    (steps_seq_right (keepsB_sound _ _ (by decide)) (noContB_sound _ (by decide)) ?_))
  unfold mpRestIt
  exact steps_seq_right (keepsB_sound _ _ (by decide)) (noContB_sound _ (by decide))
    (steps_seq_left (steps_shl_const _) (keepsB_sound _ _ (by decide)))

theorem cond_lt {s : PanSemStateFiniteExact 64 σ} (hc : CondTrue s mpC) :
    ∃ x y : BitVec 64, s.locals.lookup (nm "off") = some (.val (.word x)) ∧
      s.locals.lookup (nm "n") = some (.val (.word y)) ∧ x.toNat < y.toNat := by
  obtain ⟨w, hw, hw0⟩ := condTrue_iff.mp hc
  simp only [mpC, ev, evalHOLExact] at hw
  split at hw
  · rename_i x y hx hy
    refine ⟨x, y, hx, hy, ?_⟩
    simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hw
    by_cases hcmp : wordCmpHOL .lower x y = true
    · simp [wordCmpHOL] at hcmp
      exact hcmp
    · exfalso; apply hw0; rw [← hw, if_neg hcmp]
  · simp at hw

def bSmall : Nat := max 0 0 + ((1 + bMk0 + 0) + 0)

theorem small_cost :
    Inv.CostP σ guestCtx (fun s => SzI s ∧ CondTrue s mpC ∧ ¬ Big s) mpIt bSmall := by
  rw [eMpIt]
  refine Inv.costP_dec fun s _ ⟨_, hc, hb⟩ v hv _ => ?_
  have hsz : s.locals.lookup (nm "size") = some (.val (.word 0)) := Classical.not_not.mp hb
  obtain ⟨x, y, hx, hy, hxy⟩ := cond_lt hc
  rw [ev_op2 (o := .sub) (a := vv "n") (b := vv "off") (by exact hy) (by exact hx)] at hv
  simp only [wordOpHOL, wordOp, Option.map_some, Option.some.injEq] at hv
  subst hv
  have hne : y - x ≠ 0 := by
    intro h
    have := congrArg BitVec.toNat h
    rw [BitVec.toNat_sub] at this
    simp at this
    omega
  -- after `var cnt = n - off`: `size = 0`, `cnt ≠ 0`
  have hcond : ∀ t : PanSemStateFiniteExact 64 σ, t = setVarHOLFinite (nm "cnt") (.val (.word (y - x))) s →
      ev t (.cmp .lower (vv "size") (vv "cnt")) = some (.val (.word 1)) := by
    intro t ht; subst ht
    rw [ev_cmp (x := 0) (y := y - x) (by unfold vv; rw [ev_lv, lk_set_ne _ _ (by decide)]; exact hsz)
      (by unfold vv; rw [ev_lv, lk_set_self])]
    have : wordCmpHOL .lower 0 (y - x) = true := by simp [wordCmpHOL]; bv_omega
    rw [if_pos this]
  refine Inv.costP_seq (R := fun t => t.locals.lookup (nm "cnt") = some (.val (.word 0)) ∧
      t.locals.lookup (nm "size") = some (.val (.word 0))) ?_ ?_ ?_
  · unfold mpIte
    refine Inv.costP_ite (Inv.costP_of_cost (cost_assign _ _ _)) (fun t _ ⟨ht, h0⟩ _ => ?_)
    rw [hcond t ht] at h0; simp at h0
  · unfold mpIte
    refine hoare_ite ?_ (fun t _ ⟨ht, h0⟩ _ => ?_)
    · refine hoare_assign fun t _ ⟨ht, _⟩ w hw _ _ => ?_
      subst ht
      have hs0 : ev (setVarHOLFinite (nm "cnt") (.val (.word (y - x))) s) (vv "size") = some (.val (.word 0)) := by
        unfold vv; rw [ev_lv, lk_set_ne _ _ (by decide)]; exact hsz
      rw [hs0] at hw; cases hw
      refine ⟨lk_set_self _ _ _, ?_⟩
      rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hsz
    · rw [hcond t ht] at h0; simp at h0
  · refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
      (Inv.costP_of_cost (InitECandidate.Solver.Tight.cost_guest_costAT (by decide_cbv)))
    rw [eMpCall]
    refine Inv.costP_callD mk0_cost fun t _ ⟨hcnt, hsz'⟩ vs hvs _ => ?_
    obtain ⟨v1, vs1, rfl, -, h1⟩ := Spec.evs_cons_inv hvs
    obtain ⟨v2, vs2, rfl, h2, h1⟩ := Spec.evs_cons_inv h1
    obtain ⟨v3, vs3, rfl, h3, -⟩ := Spec.evs_cons_inv h1
    have e2 : ev t (vv "cnt") = some (.val (.word 0)) := hcnt
    have e3 : ev t (vv "size") = some (.val (.word 0)) := hsz'
    rw [e2] at h2; rw [e3] at h3
    cases h2; cases h3
    exact ⟨rfl, rfl⟩

def μ2 (L : Nat) (lo : BitVec 64) (s : PanSemStateFiniteExact 64 σ) : Nat :=
  match InitECandidate.Solver.AddrDec.strideAddr (nm "roots") (nm "k") 32 s with
  | some w => (L + 8) - (w - lo).toNat
  | none => 0

theorem μ2_le (L : Nat) (lo : BitVec 64) (s : PanSemStateFiniteExact 64 σ) : μ2 L lo s ≤ L + 8 := by
  unfold μ2; split <;> omega

theorem step_post (L : Nat) (lo : BitVec 64) (hLs : L + 8 + 4096 ≤ 2 ^ 64)
    (hdom : DomIn guestCtx.memaddrs lo L) (s0 : PanSemStateFiniteExact 64 σ) :
    Hoare σ guestCtx (fun t => t = s0 ∧ SzI s0 ∧ CondTrue s0 mpC) mpIt
      (fun r t => r = none ∨ r = some .continue →
        SzI t ∧ μ2 L lo t < μ2 L lo s0 ∧ μ1 t ≤ μ1 s0 ∧ (Big s0 → μ1 t < μ1 s0)) := by
  intro s hs ⟨hs0, ⟨e, he⟩, _⟩ _ hexit
  subst hs0
  have hsz := size_steps s _ he hexit
  dsimp only at hsz
  rw [show (BitVec.ofNat 64 2).toNat = 2 from rfl, shl_pow] at hsz
  refine ⟨⟨e + 2, hsz⟩, ?_, ?_, ?_⟩
  · obtain ⟨R, I, hR, hI, hm⟩ := mp_hits (σ := σ) s hs hexit
    have hI' := stepsB_sound (σ := σ) (nm "k") true mpIt (by decide) s I hI hexit
    have hR' := keepsB_sound (σ := σ) (nm "roots") mpIt (by decide) s
      (by rcases hexit with h | h <;> simp [LoopExit, h])
    have hsl : alignSlack 64 = 8 := by decide
    have hoff := hit_offset hdom (by rw [hsl]; omega) hm
    rw [hsl] at hoff
    unfold μ2 InitECandidate.Solver.AddrDec.strideAddr wordLocal
    rw [hR', hR, hI', hI]
    simp only [stepFun, if_true]
    have e1 : R + (I + 1) * BitVec.ofNat 64 32 = (R + I * BitVec.ofNat 64 32) + BitVec.ofNat 64 32 := by
      rw [BitVec.add_mul, ← BitVec.add_assoc]; simp
    have e2 : (R + (I + 1) * BitVec.ofNat 64 32 - lo).toNat = (R + I * BitVec.ofNat 64 32 - lo).toNat + 32 := by
      rw [e1, add_sub_comm', BitVec.toNat_add, show (BitVec.ofNat 64 32).toNat = 32 from rfl, Nat.mod_eq_of_lt (by omega)]
    rw [e2]; omega
  · unfold μ1; rw [hsz, he]; simp only; rw [μw_pow, μw_pow]; split_ifs <;> omega
  · intro hB
    unfold Big at hB
    rw [he] at hB
    have he64 : e < 64 := by
      by_contra h; exact hB (by rw [pow_zero_of h])
    unfold μ1; rw [hsz, he]; simp only; rw [μw_pow, μw_pow]; split_ifs <;> omega

theorem loop_cost : Inv.CostP σ guestCtx SzI (.while mpC mpIt) ((64 + 1) * (mpItB + 1) + (2 ^ 35 + 9) * (bSmall + 1)) := by
  obtain ⟨L, hL, ⟨lo, hdom⟩, -, hL35⟩ := guestCtx_bounded
  have h8 : alignSlack 64 = 8 := by decide
  have hLs : L + 8 + 4096 ≤ 2 ^ 64 := by unfold addrStepMax at hL; omega
  refine (Two.costP_while_two (Big := Big) μ1 (μ2 L lo) 64 (L + 8) mpItB bSmall
    (by unfold bSmall bMk0 bRet mpItB; simp only [Nat.max_self]; unfold MerkleShiftBound.price; decide)
    μ1_le (μ2_le L lo) (fun _ h => h) (fun _ => rfl) (fun _ => rfl)
    (Inv.costP_of_cost mpIt_cost) small_cost (step_post L lo hLs hdom)).mono ?_
  have := Nat.mul_le_mul_right (bSmall + 1) (show L + 8 + 1 ≤ 2 ^ 35 + 9 by omega)
  omega

def bTail : Nat := 36893488422297010253

def mp2Price : Nat := 1 + 0 + (1 + 2 + (1 + 2 + (((64 + 1) * (mpItB + 1) + (2 ^ 35 + 9) * (bSmall + 1)) + bTail)))

theorem eMpBody : mpBody = .decCall (nm "mark") .one (nm "heap_mark") []
    (.decCall (nm "roots") .one (nm "alloc") [.panop .mul [cw 24, cw 32]]
      (.decCall (nm "acc") .one (nm "alloc") [cw 32]
        (.dec (nm "k") .one (cw 0) (.dec (nm "off") .one (cw 0) (.dec (nm "size") .one (cw 1)
          (.seq (.while mpC mpIt) mpTail)))))) := rfl

theorem mp2_body_cost : Cost σ guestCtx mpBody mp2Price := by
  rw [eMpBody]
  unfold mp2Price
  refine cost_decCall (InitECandidate.Solver.Tight.tblT_sound _ _ (by decide_cbv))
    (cost_decCall (InitECandidate.Solver.Tight.tblT_sound _ _ (by decide_cbv))
    (cost_decCall (InitECandidate.Solver.Tight.tblT_sound _ _ (by decide_cbv))
    (cost_dec (cost_dec ?_))))
  refine Inv.cost_of_costP_true (Inv.costP_dec fun s _ _ v hv _ => ?_)
  rw [ev_cw] at hv; cases hv
  refine (Inv.costP_seq (R := fun _ => True) (loop_cost.pre ?_) (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (InitECandidate.Solver.Tight.cost_guest_costAT (p := mpTail) (by decide_cbv))))
  intro t _ ht; subst ht
  exact ⟨0, lk_set_self _ _ _⟩

theorem mp2_cost : CalleeCost σ guestCtx (nm "merkleize_progressive") mp2Price := by
  intro vs actual callee rs lookup
  obtain ⟨ps, hc⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_mp] at hc
  have : actual = mpBody := (congrArg (fun entry => entry.2.1) (Option.some.inj hc)).symm
  rw [this]
  exact mp2_body_cost

end InitECandidate.Solver.Ssz.Mp2

#print axioms InitECandidate.Solver.Ssz.Mp2.mp2_cost
