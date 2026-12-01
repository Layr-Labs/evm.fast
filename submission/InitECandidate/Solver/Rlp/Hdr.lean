import InitECandidate.Solver.Rlp.Rrl
import InitECandidate.Solver.Spec.Inv.HtabFind
import InitECandidate.Solver.Improvements.FourthConditionalCallCost
import InitECandidate.Solver.Divm.Addmod

/-!
# `rlp_item_header` with the length-of-length `≤ 8`

The two long forms call `rlp_read_length(p + 1, ll)` with `ll = b - 183` (when `183 < b ≤ 191`) or `ll = b - 247`
(when `247 < b`, a byte `< 256`), so `ll ≤ 8` and `Rlp.rrl_callee` applies. Every other piece is priced by the
walk-table analyzer. `rlp_item_header ≤ HDRP` instead of `≈ 2^36`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Rlp
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type}

/-! ## Branches that always return -/

def endsRet : ProgHOL 64 → Bool
  | .return _ => true
  | .seq _ b => endsRet b
  | .dec _ _ _ b => endsRet b
  | .decCall _ _ _ _ b => endsRet b
  | .ite _ a b => endsRet a && endsRet b
  | _ => false

theorem hoare_trueQ {P : PanSemStateFiniteExact 64 σ → Prop} {p : ProgHOL 64} :
    Hoare σ guestCtx P p (fun _ _ => True) := fun _ _ _ _ => trivial

theorem endsRet_sound : ∀ (p : ProgHOL 64) (P : PanSemStateFiniteExact 64 σ → Prop), endsRet p = true →
    Hoare σ guestCtx P p (fun r _ => r ≠ none)
  | .return _, P, _ => hoare_return fun _ _ _ _ _ => by simp
  | .seq a b, P, h => hoare_seq (R := fun _ _ => True) hoare_trueQ (fun _ _ _ hr _ _ => hr)
      (endsRet_sound b _ h)
  | .dec _ _ _ b, P, h => hoare_dec fun _ _ _ _ _ _ => hoare_conseq (endsRet_sound b _ h) (fun _ _ h => h)
      (fun _ _ _ _ h => h)
  | .decCall _ _ _ _ b, P, h => hoare_decCall (funRet_true _) fun _ _ _ _ _ _ _ _ =>
      hoare_conseq (endsRet_sound b _ h) (fun _ _ h => h) (fun _ _ _ _ h => h)
  | .ite _ a b, P, h => by
      simp only [endsRet, Bool.and_eq_true] at h
      exact hoare_ite (endsRet_sound a _ h.1) (endsRet_sound b _ h.2)
  | .skip, _, h | .assign _ _ _, _, h | .primitive _ _ _, _, h | .store _ _, _, h | .store32 _ _, _, h
  | .storeByte _ _, _, h | .shMemLoad _ _ _ _, _, h | .shMemStore _ _ _, _, h | .while _ _, _, h | .break, _, h
  | .continue, _, h | .call _ _ _, _, h | .raise _ _, _, h | .tick, _, h | .annot _ _, _, h
  | .extCall _ _ _ _ _, _, h => by simp [endsRet] at h

theorem ite_ret_skip {P : PanSemStateFiniteExact 64 σ → Prop} {c : ExpHOL 64} {a : ProgHOL 64}
    (ha : endsRet a = true) :
    Hoare σ guestCtx P (.ite c a .skip) (fun r t => r = none → P t ∧ ev t c = some (.val (.word 0))) :=
  hoare_ite (hoare_conseq (endsRet_sound a _ ha) (fun _ _ h => h) (fun _ _ _ _ h hn => absurd hn h))
    (hoare_skip fun _ _ h _ => h)

theorem cmp_val {s : PanSemStateFiniteExact 64 σ} {o : Cmp} {a b : ExpHOL 64} {x y : BitVec 64}
    (ha : ev s a = some (.val (.word x))) (hb : ev s b = some (.val (.word y))) {w : BitVec 64}
    (h : ev s (.cmp o a b) = some (.val (.word w))) :
    w = if Flapjack.Compiler.Encoders.Asm.wordCmpHOL o x y then 1 else 0 := by
  obtain ⟨x', y', ha', hb', hv⟩ := ev_cmp_inv h
  rw [ha] at ha'; rw [hb] at hb'; cases ha'; cases hb'
  simpa using hv

/-! ## The body -/

def hdrBody : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .equal (ExpHOL.var .local (nm "len")) ((cw 0))) (ProgHOL.call (some (none, none)) (nm "rlp_fail") [(cw 1)]) (ProgHOL.skip)) (ProgHOL.dec (nm "b") .one (ExpHOL.loadByte (ExpHOL.var .local (nm "p"))) (ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .lower (ExpHOL.var .local (nm "b")) ((cw 128))) (ProgHOL.return (ExpHOL.rstruct [(cw 0), (cw 1), (cw 0)])) (ProgHOL.skip)) (ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .notLower ((cw 183)) (ExpHOL.var .local (nm "b"))) (ProgHOL.dec (nm "n") .one (ExpHOL.op .sub [ExpHOL.var .local (nm "b"), (cw 128)]) (ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .lower (ExpHOL.op .sub [ExpHOL.var .local (nm "len"), (cw 1)]) (ExpHOL.var .local (nm "n"))) (ProgHOL.call (some (none, none)) (nm "rlp_fail") [(cw 3)]) (ProgHOL.skip)) (ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .equal (ExpHOL.var .local (nm "n")) ((cw 1))) (ProgHOL.ite (ExpHOL.cmp .lower (ExpHOL.loadByte (ExpHOL.op .add [ExpHOL.var .local (nm "p"), (cw 1)])) ((cw 128))) (ProgHOL.call (some (none, none)) (nm "rlp_fail") [(cw 4)]) (ProgHOL.skip)) (ProgHOL.skip)) (ProgHOL.return (ExpHOL.rstruct [(cw 1), ExpHOL.var .local (nm "n"), (cw 0)]))))) (ProgHOL.skip)) (ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .notLower ((cw 191)) (ExpHOL.var .local (nm "b"))) (ProgHOL.dec (nm "ll") .one (ExpHOL.op .sub [ExpHOL.var .local (nm "b"), (cw 183)]) (ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .lower (ExpHOL.op .sub [ExpHOL.var .local (nm "len"), (cw 1)]) (ExpHOL.var .local (nm "ll"))) (ProgHOL.call (some (none, none)) (nm "rlp_fail") [(cw 3)]) (ProgHOL.skip)) (ProgHOL.decCall (nm "n") .one (nm "rlp_read_length") [ExpHOL.op .add [ExpHOL.var .local (nm "p"), (cw 1)], ExpHOL.var .local (nm "ll")] (ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .notLower ((cw 55)) (ExpHOL.var .local (nm "n"))) (ProgHOL.call (some (none, none)) (nm "rlp_fail") [(cw 5)]) (ProgHOL.skip)) (ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .lower (ExpHOL.op .sub [ExpHOL.op .sub [ExpHOL.var .local (nm "len"), (cw 1)], ExpHOL.var .local (nm "ll")]) (ExpHOL.var .local (nm "n"))) (ProgHOL.call (some (none, none)) (nm "rlp_fail") [(cw 3)]) (ProgHOL.skip)) (ProgHOL.return (ExpHOL.rstruct [ExpHOL.op .add [(cw 1), ExpHOL.var .local (nm "ll")], ExpHOL.var .local (nm "n"), (cw 0)]))))))) (ProgHOL.skip)) (ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .notLower ((cw 247)) (ExpHOL.var .local (nm "b"))) (ProgHOL.dec (nm "n") .one (ExpHOL.op .sub [ExpHOL.var .local (nm "b"), (cw 192)]) (ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .lower (ExpHOL.op .sub [ExpHOL.var .local (nm "len"), (cw 1)]) (ExpHOL.var .local (nm "n"))) (ProgHOL.call (some (none, none)) (nm "rlp_fail") [(cw 3)]) (ProgHOL.skip)) (ProgHOL.return (ExpHOL.rstruct [(cw 1), ExpHOL.var .local (nm "n"), (cw 1)])))) (ProgHOL.skip)) (ProgHOL.dec (nm "ll") .one (ExpHOL.op .sub [ExpHOL.var .local (nm "b"), (cw 247)]) (ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .lower (ExpHOL.op .sub [ExpHOL.var .local (nm "len"), (cw 1)]) (ExpHOL.var .local (nm "ll"))) (ProgHOL.call (some (none, none)) (nm "rlp_fail") [(cw 3)]) (ProgHOL.skip)) (ProgHOL.decCall (nm "n") .one (nm "rlp_read_length") [ExpHOL.op .add [ExpHOL.var .local (nm "p"), (cw 1)], ExpHOL.var .local (nm "ll")] (ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .notLower ((cw 55)) (ExpHOL.var .local (nm "n"))) (ProgHOL.call (some (none, none)) (nm "rlp_fail") [(cw 5)]) (ProgHOL.skip)) (ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .lower (ExpHOL.op .sub [ExpHOL.op .sub [ExpHOL.var .local (nm "len"), (cw 1)], ExpHOL.var .local (nm "ll")]) (ExpHOL.var .local (nm "n"))) (ProgHOL.call (some (none, none)) (nm "rlp_fail") [(cw 3)]) (ProgHOL.skip)) (ProgHOL.return (ExpHOL.rstruct [ExpHOL.op .add [(cw 1), ExpHOL.var .local (nm "ll")], ExpHOL.var .local (nm "n"), (cw 1)]))))))))))))

theorem eHdr : InitECandidate.Solver.Spec.hdrBody = hdrBody := rfl

def ITE0 : ProgHOL 64 := match hdrBody with | .seq a _ => a | p => p
def I1 : ProgHOL 64 := match hdrBody with | .seq _ (.dec _ _ _ (.seq a _)) => a | p => p
def I2 : ProgHOL 64 := match hdrBody with | .seq _ (.dec _ _ _ (.seq _ (.seq a _))) => a | p => p
def I3 : ProgHOL 64 := match hdrBody with | .seq _ (.dec _ _ _ (.seq _ (.seq _ (.seq a _)))) => a | p => p
def I4 : ProgHOL 64 := match hdrBody with | .seq _ (.dec _ _ _ (.seq _ (.seq _ (.seq _ (.seq a _))))) => a | p => p
def BR5 : ProgHOL 64 := match hdrBody with | .seq _ (.dec _ _ _ (.seq _ (.seq _ (.seq _ (.seq _ a))))) => a | p => p

theorem eHBody : hdrBody = .seq ITE0 (.dec (nm "b") .one (.loadByte (.var .local (nm "p")))
    (.seq I1 (.seq I2 (.seq I3 (.seq I4 BR5))))) := rfl

def cb : ExpHOL 64 := .var .local (nm "b")
def thn : ProgHOL 64 → ProgHOL 64 | .ite _ a _ => a | p => p
def BR3 : ProgHOL 64 := thn I3
def T2 : ProgHOL 64 := thn I2
def T4 : ProgHOL 64 := thn I4
def RT1 : ProgHOL 64 := thn I1

theorem eI1 : I1 = .ite (.cmp .lower cb (cw 128)) RT1 .skip := rfl
theorem eI2 : I2 = .ite (.cmp .notLower (cw 183) cb) T2 .skip := rfl
theorem eI3 : I3 = .ite (.cmp .notLower (cw 191) cb) BR3 .skip := rfl
theorem eI4 : I4 = .ite (.cmp .notLower (cw 247) cb) T4 .skip := rfl

def bdy : ProgHOL 64 → ProgHOL 64 | .dec _ _ _ b => b | p => p
def fst : ProgHOL 64 → ProgHOL 64 | .seq a _ => a | p => p
def kk : ProgHOL 64 → ProgHOL 64 | .seq _ (.decCall _ _ _ _ k) => k | p => p
def F3 : ProgHOL 64 := fst (bdy BR3)
def K3 : ProgHOL 64 := kk (bdy BR3)
def F5 : ProgHOL 64 := fst (bdy BR5)
def K5 : ProgHOL 64 := kk (bdy BR5)

def brOf (k : Nat) (F K : ProgHOL 64) : ProgHOL 64 :=
  .dec (nm "ll") .one (.op .sub [cb, cw k]) (.seq F (.decCall (nm "n") .one (nm "rlp_read_length")
    [.op .add [.var .local (nm "p"), cw 1], .var .local (nm "ll")] K))

theorem eBR3 : BR3 = brOf 183 F3 K3 := rfl
theorem eBR5 : BR5 = brOf 247 F5 K5 := rfl

abbrev brP : Nat := 1 + (1 + rrlP + 2)

theorem br_cost {k : Nat} {F K : ProgHOL 64} (hF : Cost σ guestCtx F 1) (hK : Cost σ guestCtx K 2)
    (hFk : keepsB (nm "ll") F = true) {B : BitVec 64} (hB : (B - BitVec.ofNat 64 k).toNat ≤ 8) :
    Inv.CostP σ guestCtx (fun t => t.locals.lookup (nm "b") = some (.val (.word B))) (brOf k F K) brP := by
  refine Inv.costP_dec fun s _ hb v hv _ => ?_
  have hbe : ev s cb = some (.val (.word B)) := hb
  rw [ev_sub2 hbe (ev_cw s k)] at hv; cases hv
  refine Inv.costP_seq (R := fun t => t.locals.lookup (nm "ll") = some (.val (.word (B - BitVec.ofNat 64 k))))
    (Inv.costP_of_cost hF) ?_ ?_
  · intro t _ ht _ hn; subst ht
    exact (keepsB_sound (σ := σ) (nm "ll") F hFk _ (Or.inl hn)).trans (lk_set_self _ _ _)
  · refine FourthConditionalCallCost.costP_decCall (Pre := RrlPre) rrl_callee ?_ (funSpec_true _) ?_
    · intro t _ ht vs hvs _
      obtain ⟨a1, r1, rfl, -, h1⟩ := evs_cons_inv hvs
      obtain ⟨a2, r2, rfl, h2, -⟩ := evs_cons_inv h1
      have he : ev t (.var .local (nm "ll")) = some (.val (.word (B - BitVec.ofNat 64 k))) := ht
      rw [he] at h2; cases h2
      exact ⟨_, rfl, hB⟩
    · intro _ _ _ _ _ _ _ _ _ _ _
      exact Inv.costP_of_cost hK

/-! ## The whole body -/

abbrev hdrP : Nat := 1 + (0 + (max 2 0 + (max brP 0 + (max 1 0 + brP))))

def HB (B : BitVec 64) (t : PanSemStateFiniteExact 64 σ) : Prop :=
  t.locals.lookup (nm "b") = some (.val (.word B))

theorem ite_step {c : ExpHOL 64} {a : ProgHOL 64} {Q : PanSemStateFiniteExact 64 σ → Prop} {Ba : Nat}
    (ha : endsRet a = true) (hc : Inv.CostP σ guestCtx (fun s => Q s ∧ ∃ w, ev s c = some (.val (.word w)) ∧ w ≠ 0) a Ba)
    {R : PanSemStateFiniteExact 64 σ → Prop} (hR : ∀ t, Q t → ev t c = some (.val (.word 0)) → R t)
    {k : ProgHOL 64} {Bk : Nat} (hk : Inv.CostP σ guestCtx R k Bk) :
    Inv.CostP σ guestCtx Q (.seq (.ite c a .skip) k) (max Ba 0 + Bk) :=
  Inv.costP_seq (Inv.costP_ite hc (Inv.costP_of_cost cost_skip))
    (hoare_post (ite_ret_skip ha) fun _ t _ _ h hn => hR t (h hn).1 (h hn).2) hk

theorem hdr_body : Inv.CostP σ guestCtx (fun _ => True) hdrBody hdrP := by
  rw [eHBody]
  refine Inv.costP_seq (R := fun _ => True)
    (Inv.costP_of_cost (InitECandidate.Solver.Walk.W6.cost_guest_costAH (p := ITE0) (by decide_cbv)))
    (fun _ _ _ _ _ => trivial) ?_
  refine Inv.costP_dec fun s _ _ v hv _ => ?_
  obtain ⟨w, -, byte, -, rfl⟩ := InitECandidate.Solver.Spec.Inv.ev_loadByte_inv hv
  have h256 : (BitVec.ofNat 64 byte.toNat).toNat < 256 := by
    have := byte.toNat_lt; simp only [BitVec.toNat_ofNat]; omega
  generalize BitVec.ofNat 64 byte.toNat = B at h256
  refine Inv.CostP.pre (P := HB B) ?_ (fun t _ ht => ht ▸ lk_set_self _ _ _)
  have hbv : ∀ t : PanSemStateFiniteExact 64 σ, HB B t → ev t cb = some (.val (.word B)) := fun _ h => h
  -- I1: `b <+ 128` returns
  refine Inv.costP_seq (R := fun t => HB B t ∧ 128 ≤ B.toNat)
    (Inv.costP_of_cost (InitECandidate.Solver.Walk.W6.cost_guest_costAH (p := I1) (by decide_cbv))) ?_ ?_
  · rw [eI1]
    refine hoare_post (ite_ret_skip (by decide_cbv)) fun _ t _ _ h hn => ?_
    obtain ⟨hb, h0⟩ := h hn
    have := cmp_val (hbv t hb) (ev_cw t 128) h0
    refine ⟨hb, ?_⟩
    by_contra hc
    have : Flapjack.Compiler.Encoders.Asm.wordCmpHOL .lower B (BitVec.ofNat 64 128) = true := by
      simp only [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, decide_eq_true_eq, BitVec.lt_def, BitVec.toNat_ofNat]
      omega
    simp [this] at *
  rw [eI2]
  refine Inv.CostP.mono (ite_step (R := fun t => HB B t ∧ 183 < B.toNat) (by decide_cbv)
    (Inv.costP_of_cost (InitECandidate.Solver.Walk.W6.cost_guest_costAH (p := T2) (by decide_cbv))) ?_ ?_) (le_refl _)
  · intro t ⟨hb, _⟩ h0
    have := cmp_val (ev_cw t 183) (hbv t hb) h0
    refine ⟨hb, ?_⟩
    by_contra hc
    have : Flapjack.Compiler.Encoders.Asm.wordCmpHOL .notLower (BitVec.ofNat 64 183) B = true := by
      simp only [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, Bool.not_eq_true', decide_eq_false_iff_not, BitVec.lt_def, BitVec.toNat_ofNat]
      omega
    simp [this] at *
  rw [eI3]
  refine ite_step (R := fun t => HB B t ∧ 191 < B.toNat) (by decide_cbv) ?_ ?_ ?_
  · rw [eBR3]
    intro t ht ⟨⟨hb, h183⟩, w, hw, hw0⟩
    have hcv := cmp_val (ev_cw t 191) (hbv t hb) hw
    have h191 : B.toNat ≤ 191 := by
      by_contra hc
      have hf : Flapjack.Compiler.Encoders.Asm.wordCmpHOL .notLower (BitVec.ofNat 64 191) B = false := by
        simp only [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, Bool.not_eq_false', decide_eq_true_eq, BitVec.lt_def, BitVec.toNat_ofNat]
        omega
      rw [hf] at hcv; exact hw0 (by simpa using hcv)
    exact br_cost (InitECandidate.Solver.Walk.W6.cost_guest_costAH (by decide_cbv))
      (InitECandidate.Solver.Walk.W6.cost_guest_costAH (by decide_cbv)) (by decide_cbv) (B := B)
      (by rw [BitVec.toNat_sub_of_le (by rw [BitVec.le_def]; simp; omega)]; simp; omega) t ht hb
  · intro t ⟨hb, _⟩ h0
    have := cmp_val (ev_cw t 191) (hbv t hb) h0
    refine ⟨hb, ?_⟩
    by_contra hc
    have : Flapjack.Compiler.Encoders.Asm.wordCmpHOL .notLower (BitVec.ofNat 64 191) B = true := by
      simp only [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, Bool.not_eq_true', decide_eq_false_iff_not, BitVec.lt_def, BitVec.toNat_ofNat]
      omega
    simp [this] at *
  rw [eI4]
  refine ite_step (R := fun t => HB B t ∧ 247 < B.toNat) (by decide_cbv)
    (Inv.costP_of_cost (InitECandidate.Solver.Walk.W6.cost_guest_costAH (p := T4) (by decide_cbv))) ?_ ?_
  · intro t ⟨hb, _⟩ h0
    have := cmp_val (ev_cw t 247) (hbv t hb) h0
    refine ⟨hb, ?_⟩
    by_contra hc
    have : Flapjack.Compiler.Encoders.Asm.wordCmpHOL .notLower (BitVec.ofNat 64 247) B = true := by
      simp only [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, Bool.not_eq_true', decide_eq_false_iff_not, BitVec.lt_def, BitVec.toNat_ofNat]
      omega
    simp [this] at *
  rw [eBR5]
  intro t ht ⟨hb, h247⟩
  exact br_cost (InitECandidate.Solver.Walk.W6.cost_guest_costAH (by decide_cbv))
    (InitECandidate.Solver.Walk.W6.cost_guest_costAH (by decide_cbv)) (by decide_cbv) (B := B)
    (by rw [BitVec.toNat_sub_of_le (by rw [BitVec.le_def]; simp; omega)]; simp; omega) t ht hb

theorem hdr_callee : CalleeCost σ guestCtx (nm "rlp_item_header") hdrP := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -⟩ := lookupCode_two InitECandidate.Solver.Spec.code_rlp_item_header (by decide) hl
  rw [eHdr]
  exact Inv.cost_of_costP_true hdr_body

theorem hdrP_eq : hdrP = 32 := rfl

end InitECandidate.Solver.Rlp
