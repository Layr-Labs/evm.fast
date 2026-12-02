import InitECandidate.Solver.Rlp.Hdr

/-!
# `rlp_item_total_unchecked` with the length-of-length `≤ 8`

The same branch structure as `rlp_item_header` (without the length checks): the two long forms call
`rlp_read_length(p + 1, ll)` with `ll = b - 183 ≤ 8` or `ll = b - 247 ≤ 8`, so `Rlp.rrl_callee` applies;
the short forms return at once. `itu_callee : CalleeCost … "rlp_item_total_unchecked" ituP` (`ituP = 22`).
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

def ituB : ProgHOL 64 :=
  ProgHOL.dec (nm "b") .one (ExpHOL.loadByte (ExpHOL.var .local (nm "p"))) (ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .lower (ExpHOL.var .local (nm "b")) ((cw 128))) (ProgHOL.return ((cw 1))) (ProgHOL.skip)) (ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .notLower ((cw 183)) (ExpHOL.var .local (nm "b"))) (ProgHOL.return (ExpHOL.op .sub [ExpHOL.op .add [(cw 1), ExpHOL.var .local (nm "b")], (cw 128)])) (ProgHOL.skip)) (ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .notLower ((cw 191)) (ExpHOL.var .local (nm "b"))) (ProgHOL.dec (nm "ll") .one (ExpHOL.op .sub [ExpHOL.var .local (nm "b"), (cw 183)]) (ProgHOL.decCall (nm "n") .one (nm "rlp_read_length") [ExpHOL.op .add [ExpHOL.var .local (nm "p"), (cw 1)], ExpHOL.var .local (nm "ll")] (ProgHOL.return (ExpHOL.op .add [(cw 1), ExpHOL.var .local (nm "ll"), ExpHOL.var .local (nm "n")])))) (ProgHOL.skip)) (ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .notLower ((cw 247)) (ExpHOL.var .local (nm "b"))) (ProgHOL.return (ExpHOL.op .sub [ExpHOL.op .add [(cw 1), ExpHOL.var .local (nm "b")], (cw 192)])) (ProgHOL.skip)) (ProgHOL.dec (nm "ll2") .one (ExpHOL.op .sub [ExpHOL.var .local (nm "b"), (cw 247)]) (ProgHOL.decCall (nm "n2") .one (nm "rlp_read_length") [ExpHOL.op .add [ExpHOL.var .local (nm "p"), (cw 1)], ExpHOL.var .local (nm "ll2")] (ProgHOL.return (ExpHOL.op .add [(cw 1), ExpHOL.var .local (nm "ll2"), ExpHOL.var .local (nm "n2")]))))))))

theorem eItu : InitECandidate.Solver.Spec.Mpt.Leaves.ituBody = ituB := rfl

def brI (k : Nat) (x n : MlS) : ProgHOL 64 :=
  .dec x .one (.op .sub [cb, cw k]) (.decCall n .one (nm "rlp_read_length")
    [.op .add [.var .local (nm "p"), cw 1], .var .local x]
    (.return (.op .add [cw 1, .var .local x, .var .local n])))

def iI1 : ProgHOL 64 := .ite (.cmp .lower cb (cw 128)) (.return (cw 1)) .skip
def iI2 : ProgHOL 64 := .ite (.cmp .notLower (cw 183) cb) (.return (.op .sub [.op .add [cw 1, cb], cw 128])) .skip
def iI3 : ProgHOL 64 := .ite (.cmp .notLower (cw 191) cb) (brI 183 (nm "ll") (nm "n")) .skip
def iI4 : ProgHOL 64 := .ite (.cmp .notLower (cw 247) cb) (.return (.op .sub [.op .add [cw 1, cb], cw 192])) .skip

theorem eIB : ituB = .dec (nm "b") .one (.loadByte (.var .local (nm "p")))
    (.seq iI1 (.seq iI2 (.seq iI3 (.seq iI4 (brI 247 (nm "ll2") (nm "n2")))))) := rfl

abbrev brIP : Nat := 1 + rrlP + 0

theorem brI_cost {k : Nat} {x n : MlS} (hxb : x ≠ nm "b") (hxp : x ≠ nm "p") {B : BitVec 64}
    (hB : (B - BitVec.ofNat 64 k).toNat ≤ 8) :
    Inv.CostP σ guestCtx (HB B) (brI k x n) brIP := by
  refine Inv.costP_dec fun s _ hb v hv _ => ?_
  have hbe : ev s cb = some (.val (.word B)) := hb
  rw [ev_sub2 hbe (ev_cw s k)] at hv; cases hv
  refine FourthConditionalCallCost.costP_decCall (Pre := RrlPre) rrl_callee ?_ (funSpec_true _) ?_
  · rintro t _ rfl vs hvs _
    obtain ⟨a1, r1, rfl, -, h1⟩ := evs_cons_inv hvs
    obtain ⟨a2, r2, rfl, h2, -⟩ := evs_cons_inv h1
    have he : ev (setVarHOLFinite x (.val (.word (B - BitVec.ofNat 64 k))) s) (.var .local x) =
        some (.val (.word (B - BitVec.ofNat 64 k))) := lk_set_self _ _ _
    rw [he] at h2; cases h2
    exact ⟨_, rfl, hB⟩
  · intro _ _ _ _ _ _ _ _ _ _ _
    exact Inv.costP_of_cost (cost_return _)

abbrev ituP : Nat := max 0 0 + (max 0 0 + (max brIP 0 + (max 0 0 + brIP)))

theorem cmp_le_of {B : BitVec 64} {c : Nat} (hc : c < 256) {t : PanSemStateFiniteExact 64 σ} (hb : HB B t)
    {w : BitVec 64} (hw : ev t (.cmp .notLower (cw c) cb) = some (.val (.word w))) (hw0 : w ≠ 0) :
    B.toNat ≤ c := by
  have hcv := cmp_val (ev_cw t c) (show ev t cb = some (.val (.word B)) from hb) hw
  by_contra hcc
  have hf : Flapjack.Compiler.Encoders.Asm.wordCmpHOL .notLower (BitVec.ofNat 64 c) B = false := by
    simp only [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, Bool.not_eq_false', decide_eq_true_eq, BitVec.lt_def,
      BitVec.toNat_ofNat]
    omega
  rw [hf] at hcv; exact hw0 (by simpa using hcv)

theorem cmp_gt_of {B : BitVec 64} {c : Nat} (hc : c < 256) {t : PanSemStateFiniteExact 64 σ} (hb : HB B t)
    (hw : ev t (.cmp .notLower (cw c) cb) = some (.val (.word 0))) : c < B.toNat := by
  have hcv := cmp_val (ev_cw t c) (show ev t cb = some (.val (.word B)) from hb) hw
  by_contra hcc
  have ht : Flapjack.Compiler.Encoders.Asm.wordCmpHOL .notLower (BitVec.ofNat 64 c) B = true := by
    simp only [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, Bool.not_eq_true', decide_eq_false_iff_not, BitVec.lt_def,
      BitVec.toNat_ofNat]
    omega
  simp [ht] at hcv

theorem itu_body : Inv.CostP σ guestCtx (fun _ => True) ituB ituP := by
  rw [eIB]
  refine Inv.costP_dec fun s _ _ v hv _ => ?_
  obtain ⟨w, -, byte, -, rfl⟩ := InitECandidate.Solver.Spec.Inv.ev_loadByte_inv hv
  have h256 : (BitVec.ofNat 64 byte.toNat).toNat < 256 := by
    have := byte.toNat_lt; simp only [BitVec.toNat_ofNat]; omega
  generalize BitVec.ofNat 64 byte.toNat = B at h256
  refine Inv.CostP.pre (P := HB B) ?_ (fun t _ ht => ht ▸ lk_set_self _ _ _)
  refine Inv.costP_seq (R := HB B) (Inv.costP_of_cost (cost_ite (cost_return _) cost_skip))
    (hoare_post (ite_ret_skip (by decide_cbv)) fun _ t _ _ h hn => (h hn).1) ?_
  refine ite_step (R := fun t => HB B t ∧ 183 < B.toNat) (by decide_cbv) (Inv.costP_of_cost (cost_return _))
    (fun t hb h0 => ⟨hb, cmp_gt_of (by decide) hb h0⟩) ?_
  refine ite_step (R := fun t => HB B t ∧ 191 < B.toNat) (by decide_cbv) ?_
    (fun t ⟨hb, _⟩ h0 => ⟨hb, cmp_gt_of (by decide) hb h0⟩) ?_
  · intro t ht ⟨⟨hb, h183⟩, w, hw, hw0⟩
    have h191 := cmp_le_of (by decide) hb hw hw0
    exact brI_cost (k := 183) (x := nm "ll") (n := nm "n") (by decide) (by decide) (B := B)
      (by rw [BitVec.toNat_sub_of_le (by rw [BitVec.le_def]; simp; omega)]; simp; omega) t ht hb
  refine ite_step (R := fun t => HB B t ∧ 247 < B.toNat) (by decide_cbv) (Inv.costP_of_cost (cost_return _))
    (fun t ⟨hb, _⟩ h0 => ⟨hb, cmp_gt_of (by decide) hb h0⟩) ?_
  intro t ht ⟨hb, h247⟩
  exact brI_cost (k := 247) (x := nm "ll2") (n := nm "n2") (by decide) (by decide) (B := B)
    (by rw [BitVec.toNat_sub_of_le (by rw [BitVec.le_def]; simp; omega)]; simp; omega) t ht hb

theorem itu_callee : CalleeCost σ guestCtx (nm "rlp_item_total_unchecked") ituP := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨ps, h⟩ := InitECandidate.Solver.SourceCost.lookupCode_some hl
  rw [InitECandidate.Solver.Spec.Mpt.Leaves.code_rlp_item_total_unchecked] at h
  have : body = InitECandidate.Solver.Spec.Mpt.Leaves.ituBody :=
    (congrArg (fun entry => entry.2.1) (Option.some.inj h)).symm
  rw [this, eItu]
  exact Inv.cost_of_costP_true itu_body

theorem ituP_eq : ituP = 22 := rfl

end InitECandidate.Solver.Rlp
