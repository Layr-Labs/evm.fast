import InitECandidate.Solver.SourceCost.LoopExtra.ShiftLoops

/-!
# Shift loops at their bit-length bound

`loopOkShr` (`while v != 0 { v = v >>> k }`, `k ≠ 0`) and `loopOkShiftAmt` (`while (… (X << d) …) { d = d + 1 }`)
make at most `width` iterations: the first lowers the bit length `blen v` (`0` at `0`, else `log2 v + 1 ≤ width`),
the second raises `d < width`. `SourceCost` prices both at `(2 ^ width + 1) * (B + 1)`.
-/

set_option autoImplicit false

namespace InitECandidate.Solver.SourceCost
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)

variable {width : Nat} [NeZero width] {σ : Type} {X : Ctx width}

def blen (n : Nat) : Nat := if n = 0 then 0 else Nat.log2 n + 1

theorem blen_le {n w : Nat} (h : n < 2 ^ w) : blen n ≤ w := by
  unfold blen
  split
  · omega
  · rename_i hn
    have := (Nat.log2_lt hn).mpr h
    omega

theorem blen_div_lt {v n : Nat} (hv : v ≠ 0) (hn : n ≠ 0) : blen (v / 2 ^ n) < blen v := by
  unfold blen
  rw [if_neg hv]
  split
  · omega
  · rename_i hq
    have hL : v < 2 ^ (Nat.log2 v + 1) := Nat.lt_log2_self
    have h2 : 2 ≤ 2 ^ n := by
      have := Nat.one_lt_two_pow hn; omega
    have hq' : v / 2 ^ n < 2 ^ Nat.log2 v := by
      rw [Nat.div_lt_iff_lt_mul (by omega)]
      calc v < 2 ^ (Nat.log2 v + 1) := hL
        _ = 2 ^ Nat.log2 v * 2 := Nat.pow_succ ..
        _ ≤ 2 ^ Nat.log2 v * 2 ^ n := Nat.mul_le_mul_left _ h2
    have := (Nat.log2_lt hq).mpr hq'
    omega

def blenOf (s : PanSemStateFiniteExact width σ) (i : MlS) : Nat := blen (wordOf s i)

theorem cost_while_shrW {i : MlS} {c : ExpHOL width} {body : ProgHOL width} {B : Nat}
    {k : BitVec width} (hk : k ≠ 0)
    (hc : NonzeroCond σ i c) (hb : Cost σ X body B) (hs : Steps σ i (fun v => v >>> k.toNat) body) :
    Cost σ X (.while c body) ((width + 1) * (B + 1)) := by
  refine cost_while (fun s => blenOf s i) width hb
    (fun s _ _ => by
      unfold blenOf wordOf
      split
      · exact blen_le (BitVec.isLt _)
      · unfold blen; simp) ?_
  intro s _ hcond _ hexit
  obtain ⟨v, hv, hv0⟩ := hc s hcond
  have hv' : (decClockHOLFinite s).locals.lookup i = some (.val (.word v)) := hv
  have hafter := hs _ v hv' hexit
  show blenOf _ i < blenOf s i
  unfold blenOf wordOf
  rw [hafter, hv]
  have hkn : k.toNat ≠ 0 := fun h => hk (BitVec.eq_of_toNat_eq (by simpa using h))
  have hvn : v.toNat ≠ 0 := fun h => hv0 (BitVec.eq_of_toNat_eq (by simpa using h))
  dsimp only
  rw [BitVec.toNat_ushiftRight, Nat.shiftRight_eq_div_pow]
  exact blen_div_lt hvn hkn

theorem loopOkShr_soundW {c : ExpHOL width} {b : ProgHOL width} {B : Nat}
    (h : loopOkShr c b = true) (hb : Cost σ X b B) :
    Cost σ X (.while c b) ((width + 1) * (B + 1)) := by
  unfold loopOkShr at h
  split at h
  · rename_i i hi
    split at h
    · rename_i k _
      simp only [Bool.and_eq_true, decide_eq_true_eq] at h
      exact cost_while_shrW h.1 (nonzeroVar_sound hi) hb (stepsShrB_sound i k b h.2)
    · simp at h
  · simp at h

theorem cost_while_shiftAmt_incW {c : ExpHOL width} {d : MlS} {body : ProgHOL width} {B : Nat}
    (hc : cmpShiftAmt c = some d) (hb : Cost σ X body B) (hs : Steps σ d (· + 1) body) :
    Cost σ X (.while c body) ((width + 1) * (B + 1)) := by
  refine cost_while (fun s => width - wordOf s d) width hb
    (fun s _ _ => Nat.sub_le _ _) ?_
  intro s _ hcond _ hexit
  obtain ⟨v, hv, hlt⟩ := cmpShiftAmt_sound hc hcond
  have hv' : (decClockHOLFinite s).locals.lookup d = some (.val (.word v)) := hv
  have hafter := hs _ v hv' hexit
  show width - wordOf _ d < width - wordOf s d
  unfold wordOf
  rw [hafter, hv]
  have hwp : width < 2 ^ width := Nat.lt_two_pow_self
  have hpow : 1 < 2 ^ width := Nat.one_lt_two_pow (NeZero.ne width)
  have hv1 : (v + 1).toNat = v.toNat + 1 := by
    have h1 : (1 : BitVec width).toNat = 1 := by
      simp [Nat.mod_eq_of_lt hpow]
    rw [BitVec.toNat_add, h1, Nat.mod_eq_of_lt (by omega)]
  simp only [hv1]
  omega

theorem loopOkShiftAmt_soundW {c : ExpHOL width} {b : ProgHOL width} {B : Nat}
    (h : loopOkShiftAmt c b = true) (hb : Cost σ X b B) :
    Cost σ X (.while c b) ((width + 1) * (B + 1)) := by
  unfold loopOkShiftAmt at h
  split at h
  · rename_i d hd
    exact cost_while_shiftAmt_incW hd hb (stepsB_sound d true b h)
  · simp at h

end InitECandidate.Solver.SourceCost
