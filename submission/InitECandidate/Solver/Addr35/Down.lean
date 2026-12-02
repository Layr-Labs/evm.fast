import InitECandidate.Solver.SourceCost.LoopExtra.AddrLoop

/-!
# Strided-address loops walking downwards

`cost_while_addrDown`: every completed iteration accessed a mapped address `w` (offset `< L` from `lo`) and the next
iteration's address is `w - 1`. Measure `min ((addr - lo + 1).toNat) (L + 1)`: at offset `o < L` it is `o + 1`, and
the next address has measure `o` (also at `o = 0`, where `w - 1 - lo + 1 = 0`).
-/

set_option autoImplicit false

namespace InitECandidate.Solver.SourceCost
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)

variable {width : Nat} [NeZero width] {σ : Type} {X : Ctx width}

theorem cost_while_addrDown {c : ExpHOL width} {body : ProgHOL width} {B : Nat}
    (addr : PanSemStateFiniteExact width σ → Option (BitVec width)) (lo : BitVec width)
    (L : Nat) (hL : L + 1 < 2 ^ width) (hb : Cost σ X body B)
    (hdecA : ∀ s, addr (decClockHOLFinite s) = addr s)
    (hacc : ∀ t, InCtx t X → Completes t body →
      ∃ w, addr t = some w ∧ (w - lo).toNat < L ∧
        addr (evaluateHOLFiniteState t body).2 = some (w - 1)) :
    Cost σ X (.while c body) ((L + 1 + 1) * (B + 1)) := by
  refine cost_while (fun s => match addr s with | some w => min ((w - lo + 1).toNat) (L + 1) | none => 0) (L + 1) hb
    (fun s _ _ => by (try dsimp only); split <;> omega) ?_
  intro s hs _ _ hexit
  obtain ⟨w, hw, hwL, hw'⟩ := hacc (decClockHOLFinite s) hs hexit
  rw [hdecA] at hw
  (try dsimp only)
  rw [hw, hw']
  have h1 : (1 : BitVec width).toNat = 1 := by
    have : 1 < 2 ^ width := Nat.one_lt_two_pow (NeZero.ne width)
    simp [Nat.mod_eq_of_lt this]
  have hcur : (w - lo + 1).toNat = (w - lo).toNat + 1 := by
    rw [BitVec.toNat_add, h1, Nat.mod_eq_of_lt (by omega)]
  have hnext : w - 1 - lo + 1 = w - lo := by
    have e1 : w - 1 - lo = w - lo - 1 := by
      rw [BitVec.sub_eq_add_neg, BitVec.sub_eq_add_neg, BitVec.sub_eq_add_neg, BitVec.sub_eq_add_neg,
        BitVec.add_assoc, BitVec.add_assoc, BitVec.add_comm (-1)]
    rw [e1, BitVec.sub_add_cancel]
  simp only [hcur, hnext]
  omega

end InitECandidate.Solver.SourceCost

namespace InitECandidate.Solver.SourceCost
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
variable {width : Nat} [NeZero width] {σ : Type}
theorem storeByte_hit {a v : ExpHOL width} {t : PanSemStateFiniteExact width σ}
    (h : (evaluateHOLFiniteState t (.storeByte a v)).1 = none) :
    ∃ (inst : DecidablePred t.toExact.memaddrs) (w : BitVec width),
      @evalHOLExact width σ _ t.toExact inst a = some (.val (.word w)) ∧ Hit t.memaddrs w := by
  revert h
  rw [evaluateHOLFiniteState_eq_evaluate_def t (.storeByte _ _)]
  dsimp only
  split
  · rename_i w hw
    split
    · rename_i x hx
      split
      · rename_i m hm
        intro _
        refine ⟨_, w, hw, Or.inr ?_⟩
        unfold panMemStoreByteWord8HOL at hm
        dsimp only at hm
        repeat' (first | assumption | (split at hm) | simp at hm)
      · intro h; simp at h
    · intro h; simp at h
  · intro h; simp at h
end InitECandidate.Solver.SourceCost
namespace InitECandidate.Solver.SourceCost
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
variable {width : Nat} [NeZero width] {σ : Type}
theorem dec_word {i : MlS} {t : PanSemStateFiniteExact width σ}
    (h : (evaluateHOLFiniteState t (.assign .local i (.op .sub [.var .local i, .const 1]))).1 = none) :
    ∃ v, t.locals.lookup i = some (.val (.word v)) := by
  cases hi : t.locals.lookup i with
  | none =>
    rw [evaluateHOLFiniteState_eq_evaluate_def] at h
    simp [evalHOLExact, evalListHOLExact, hi] at h
  | some x =>
    rcases x with ⟨⟨v⟩⟩ | _ | _
    · exact ⟨_, rfl⟩
    all_goals
      rw [evaluateHOLFiniteState_eq_evaluate_def] at h
      simp [evalHOLExact, evalListHOLExact, hi, valueIsWord, valueWord, wordOpHOL, wordOp] at h
end InitECandidate.Solver.SourceCost
namespace InitECandidate.Solver.SourceCost
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
variable {width : Nat} [NeZero width] {σ : Type} {X : Ctx width}

def addrFD (width : Nat) : Nat := 2 ^ 35 + alignSlack width + 2

/-- `i = i - 1; storeByte (B + i) v; rest` with `rest` keeping `i` and the body keeping a base `B ≠ i`. -/
def loopOkDown : ProgHOL width → Bool
  | b@(.seq (.assign .local i (.op .sub [.var .local j, .const c])) r@(.seq (.storeByte (.op .add [B, .var .local k]) _) _)) =>
      decide (j = i) && decide (k = i) && decide (c = 1) && isBase i B && baseKeptB B b && keepsB i r
  | _ => false

def addrDn (B : ExpHOL width) (i : MlS) (s : PanSemStateFiniteExact width σ) : Option (BitVec width) :=
  (addrOf B i s).map (· - 1)

theorem baseVal_setVar {B : ExpHOL width} {i : MlS} (hB : isBase i B = true) (s : PanSemStateFiniteExact width σ)
    (v : ValueHOL width) : baseVal (setVarHOLFinite i v s) B = baseVal s B := by
  unfold isBase at hB
  split at hB
  · rfl
  · rename_i b
    simp only [decide_eq_true_eq] at hB
    simp only [baseVal, wordLocal, setVar_lookup_ne hB]
  · cases hB

theorem loopOkDown_sound (hX : DomBounded X) {c : ExpHOL width} {b : ProgHOL width} {B : Nat}
    (h : loopOkDown b = true) (hb : Cost σ X b B) :
    Cost σ X (.while c b) (addrFD width * (B + 1)) := by
  unfold loopOkDown at h
  split at h
  · rename_i _ i j c1 Bs k v rest
    simp only [Bool.and_eq_true, decide_eq_true_eq] at h
    obtain ⟨⟨⟨⟨⟨hj, hk'⟩, hc1⟩, hB⟩, hkb⟩, hki⟩ := h
    subst j k c1
    obtain ⟨L, hL, ⟨lo1, hD1⟩, -, hL35⟩ := hX
    have hLs : L + alignSlack width ≤ 2 ^ width := by unfold addrStepMax at hL; omega
    refine Cost.mono (cost_while_addrDown (addrDn Bs i) lo1 (L + alignSlack width)
      (by unfold addrStepMax at hL; omega) hb (fun _ => rfl) ?_)
      (Nat.mul_le_mul_right _ (by unfold addrFD; omega))
    intro t ht hc
    have h1 := seq_completes (noCont_assign _ _ _) hc
    obtain ⟨v0, hv0⟩ := dec_word h1
    have he := eval_decrement (σ := σ) hv0
    have hev : evaluateHOLFiniteState t (.seq (.assign .local i (.op .sub [.var .local i, .const 1]))
        (.seq (.storeByte (.op .add [Bs, .var .local i]) v) rest)) = evaluateHOLFiniteState (setVarHOLFinite i (.val (.word (v0 - 1))) t)
        (.seq (.storeByte (.op .add [Bs, .var .local i]) v) rest) := by
      rw [evaluateHOLFiniteState_eq_evaluate_def t (.seq _ _)]
      dsimp only
      rw [h1, he]
    have hc' : Completes (setVarHOLFinite i (.val (.word (v0 - 1))) t)
        (.seq (.storeByte (.op .add [Bs, .var .local i]) v) rest) := by
      unfold Completes at hc ⊢; rw [← hev]; exact hc
    have h2 := seq_completes (noCont_storeByte _ _) hc'
    obtain ⟨inst, w, hw, hhit⟩ := storeByte_hit h2
    have ha1 := eval_addr inst hB hw
    have hbt := baseVal_setVar (σ := σ) hB t (.val (.word (v0 - 1)))
    have hi1 : wordLocal (setVarHOLFinite i (.val (.word (v0 - 1))) t) i = some (v0 - 1) := by
      simp [wordLocal, setVarHOLFinite, FUPDATE]
    have hi0 : wordLocal t i = some v0 := by simp [wordLocal, hv0]
    unfold addrOf at ha1
    rw [hbt, hi1] at ha1
    cases hb0 : baseVal t Bs with
    | none => rw [hb0] at ha1; cases ha1
    | some b0 =>
      rw [hb0] at ha1
      simp only [Option.some.injEq] at ha1
      refine ⟨w, ?_, ?_, ?_⟩
      · simp only [addrDn, addrOf, hb0, hi0, Option.map_some, ← ha1]
        congr 1
        rw [BitVec.sub_eq_add_neg, BitVec.sub_eq_add_neg, BitVec.add_assoc]
      · exact hit_offset hD1 hLs (ht.2.1 ▸ hhit)
      · have hcomp : LoopExit (evaluateHOLFiniteState t
            (.seq (.assign .local i (.op .sub [.var .local i, .const 1])) (.seq (.storeByte (.op .add [Bs, .var .local i]) v) rest))).1 := by
          unfold LoopExit
          rcases hc with hc | hc
          · exact Or.inl hc
          · exact Or.inr (Or.inl hc)
        have hfin_b := baseKept hkb hc
        have hk := keepsB_sound (σ := σ) i _ hki (setVarHOLFinite i (.val (.word (v0 - 1))) t)
          (by rw [← hev]; exact hcomp)
        rw [← hev] at hk
        have hwf : wordLocal (evaluateHOLFiniteState t
            (.seq (.assign .local i (.op .sub [.var .local i, .const 1]))
              (.seq (.storeByte (.op .add [Bs, .var .local i]) v) rest))).2 i = some (v0 - 1) := by
          unfold wordLocal at hi1 ⊢; rw [hk]; exact hi1
        simp only [addrDn, addrOf, hfin_b, hb0, hwf, Option.map_some, ← ha1]
  · cases h
end InitECandidate.Solver.SourceCost
