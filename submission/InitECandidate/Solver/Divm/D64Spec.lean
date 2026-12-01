import InitECandidate.Solver.Divm.DBody
import InitECandidate.Solver.Spec.Inv.HtabFind

/-!
# `div64by32` returns a quotient below `2^32`

`var q = 0; …; var i = 32; while 0 < i { i = i - 1; …; if r >=+ d { …; q = q | (1 << i) } }; return <q, r>`:
`q` only ever ORs in bits `1 << i` with `i ≤ 31`, so `q < 2^32` (`d64_spec`).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Divm
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type}

def d64Body : ProgHOL 64 :=
  ProgHOL.dec (nm "q") .one ((cw 0)) (ProgHOL.dec (nm "r") .one (ExpHOL.var .local (nm "hi")) (ProgHOL.dec (nm "i") .one ((cw 32)) (ProgHOL.seq (ProgHOL.while (ExpHOL.cmp .less ((cw 0)) (ExpHOL.var .local (nm "i"))) (ProgHOL.seq (ProgHOL.assign .local (nm "i") (ExpHOL.op .sub [ExpHOL.var .local (nm "i"), (cw 1)])) (ProgHOL.seq (ProgHOL.assign .local (nm "r") (ExpHOL.op .or [ExpHOL.shift .lsl (ExpHOL.var .local (nm "r")) ((cw 1)), ExpHOL.op .and [ExpHOL.shift .lsr (ExpHOL.var .local (nm "lo")) (ExpHOL.var .local (nm "i")), (cw 1)]])) (ProgHOL.ite (ExpHOL.cmp .notLower (ExpHOL.var .local (nm "r")) (ExpHOL.var .local (nm "d"))) (ProgHOL.seq (ProgHOL.assign .local (nm "r") (ExpHOL.op .sub [ExpHOL.var .local (nm "r"), ExpHOL.var .local (nm "d")])) (ProgHOL.assign .local (nm "q") (ExpHOL.op .or [ExpHOL.var .local (nm "q"), ExpHOL.shift .lsl ((cw 1)) (ExpHOL.var .local (nm "i"))]))) (ProgHOL.skip))))) (ProgHOL.return (ExpHOL.rstruct [ExpHOL.var .local (nm "q"), ExpHOL.var .local (nm "r")])))))

theorem code_d64 : guestCode (nm "div64by32") = some ([(nm "hi", .one), (nm "lo", .one), (nm "d", .one)], d64Body, .comb [.one, .one]) := by
  have h : fnEntry Guest.Software.guestFn_div64by32 = (nm "div64by32", [(nm "hi", .one), (nm "lo", .one), (nm "d", .one)], d64Body, .comb [.one, .one]) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 63) (by decide)) ⟨_, rfl⟩ h

def Q32 (s : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ Q : BitVec 64, s.locals.lookup (nm "q") = some (.val (.word Q)) ∧ Q.toNat < 2 ^ 32
def I32 (c : Nat) (s : PanSemStateFiniteExact 64 σ) : Prop :=
  Q32 s ∧ ∃ I : BitVec 64, s.locals.lookup (nm "i") = some (.val (.word I)) ∧ I.toNat ≤ c

theorem q32_set {x : MlS} {v : ValueHOL 64} {s : PanSemStateFiniteExact 64 σ} (h : x ≠ nm "q") (hq : Q32 s) :
    Q32 (setVarHOLFinite x v s) := by
  obtain ⟨Q, hQ, hl⟩ := hq; exact ⟨Q, by rw [TxAl.lk_setVar_ne h]; exact hQ, hl⟩

theorem i32_set {c : Nat} {x : MlS} {v : ValueHOL 64} {s : PanSemStateFiniteExact 64 σ} (h : x ≠ nm "q") (h' : x ≠ nm "i")
    (hq : I32 c s) : I32 c (setVarHOLFinite x v s) := by
  obtain ⟨hq, I, hI, hl⟩ := hq; exact ⟨q32_set h hq, I, by rw [TxAl.lk_setVar_ne h']; exact hI, hl⟩

theorem or_shift_lt {Q I : BitVec 64} (hQ : Q.toNat < 2 ^ 32) (hI : I.toNat ≤ 31) :
    (Q ||| (BitVec.ofNat 64 1 <<< I.toNat)).toNat < 2 ^ 32 := by
  rw [BitVec.toNat_or]
  apply Nat.or_lt_two_pow hQ
  rw [BitVec.toNat_shiftLeft]
  have h1 : (BitVec.ofNat 64 1).toNat = 1 := rfl
  rw [h1, Nat.one_shiftLeft]
  have : 2 ^ I.toNat < 2 ^ 32 := Nat.pow_lt_pow_right (by decide) (by omega)
  have : 2 ^ I.toNat < 2 ^ 64 := by have := Nat.pow_lt_pow_right (a := 2) (by decide) (show I.toNat < 64 by omega); omega
  rw [Nat.mod_eq_of_lt this]
  omega

def d64Loop : ProgHOL 64 := match d64Body with | .dec _ _ _ (.dec _ _ _ (.dec _ _ _ (.seq w _))) => w | p => p
def d64LB : ProgHOL 64 := match d64Loop with | .while _ b => b | p => p
def d64C : ExpHOL 64 := .cmp .less (cw 0) (.var .local (nm "i"))

theorem eBody : d64Body = .dec (nm "q") .one (cw 0) (.dec (nm "r") .one (.var .local (nm "hi"))
    (.dec (nm "i") .one (cw 32) (.seq (.while d64C d64LB)
      (.return (.rstruct [.var .local (nm "q"), .var .local (nm "r")]))))) := rfl

def LBtail : ProgHOL 64 := match d64LB with | .seq _ (.seq _ t) => t | p => p
def LBr : ExpHOL 64 := match d64LB with | .seq _ (.seq (.assign _ _ e) _) => e | _ => cw 0
theorem eLB : d64LB = .seq (.assign .local (nm "i") (.op .sub [.var .local (nm "i"), cw 1]))
    (.seq (.assign .local (nm "r") LBr) LBtail) := rfl
def LBc : ExpHOL 64 := match LBtail with | .ite c _ _ => c | _ => cw 0
def LBr2 : ExpHOL 64 := match LBtail with | .ite _ (.seq (.assign _ _ e) _) _ => e | _ => cw 0
theorem eTail : LBtail = .ite LBc (.seq (.assign .local (nm "r") LBr2)
    (.assign .local (nm "q") (.op .or [.var .local (nm "q"), .shift .lsl (cw 1) (.var .local (nm "i"))]))) .skip := rfl

/-- One loop iteration keeps `q < 2^32` and `i ≤ 32`. -/
theorem lb_hoare : Hoare σ guestCtx (fun s => I32 32 s ∧ CondTrue s d64C) d64LB (fun r t => r = none ∧ I32 32 t) := by
  rw [eLB]
  refine hoare_seq (R := fun r t => r = none ∧ I32 31 t) ?_ (fun _ _ _ hr _ h => absurd h.1 hr) ?_
  · refine hoare_assign fun s _ ⟨⟨hq, I, hI, hle⟩, hc⟩ v hv _ => ⟨rfl, q32_set (by decide) hq, ?_⟩
    obtain ⟨w, hw, hne⟩ := nonzero_less_zero (σ := σ) (width := 64) (nm "i") s hc
    rw [hI] at hw
    simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hw
    subst hw
    have hIe : ev s (.var .local (nm "i")) = some (.val (.word I)) := hI
    rw [ev_sub2 hIe (ev_cw s 1)] at hv
    cases hv
    refine ⟨I - BitVec.ofNat 64 1, lk_set_self _ _ _, ?_⟩
    have h1 : 1 ≤ I.toNat := by
      rcases Nat.eq_zero_or_pos I.toNat with h | h
      · exact absurd (BitVec.eq_of_toNat_eq (by simpa using h)) hne
      · exact h
    rw [BitVec.toNat_sub_of_le (by rw [BitVec.le_def]; simpa using h1)]
    simp only [BitVec.toNat_ofNat]
    omega
  refine hoare_seq (R := fun r t => r = none ∧ I32 31 t) ?_ (fun _ _ _ hr _ h => absurd h.1 hr) ?_
  · exact hoare_assign fun s _ ⟨_, h⟩ v _ _ => ⟨rfl, i32_set (by decide) (by decide) h⟩
  rw [eTail]
  refine hoare_ite ?_ (hoare_skip fun s _ ⟨⟨_, h⟩, _⟩ => ?_)
  · refine hoare_seq (R := fun r t => r = none ∧ I32 31 t) ?_ (fun _ _ _ hr _ h => absurd h.1 hr) ?_
    · exact hoare_assign fun s _ ⟨⟨_, h⟩, _⟩ v _ _ => ⟨rfl, i32_set (by decide) (by decide) h⟩
    refine hoare_assign fun s _ ⟨_, ⟨Q, hQ, hQl⟩, I, hI, hIl⟩ v hv _ => ⟨rfl, ?_⟩
    obtain ⟨x, y, hx, hy, he⟩ := InitECandidate.Solver.Spec.Inv.ev_op2_inv hv
    have hQe : ev s (.var .local (nm "q")) = some (.val (.word Q)) := hQ
    rw [hQe] at hx
    cases hx
    obtain ⟨a, b, ha, hb, z, hz, hyz⟩ := InitECandidate.Solver.Spec.Inv.ev_shift_inv hy
    have hIe : ev s (.var .local (nm "i")) = some (.val (.word I)) := hI
    rw [ev_cw] at ha; rw [hIe] at hb
    cases ha; cases hb
    simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hyz
    subst hyz
    have hz' : y = BitVec.ofNat 64 1 <<< I.toNat := by
      simp only [wordShiftHOL] at hz
      split at hz
      · cases hz
      · simp only [Option.some.injEq] at hz; exact hz.symm
    subst hz'
    rw [he] at hv
    have hv' : wordOpHOL .or [Q, BitVec.ofNat 64 1 <<< I.toNat] = some (Q ||| (BitVec.ofNat 64 1 <<< I.toNat)) := by
      simp only [wordOpHOL, wordOp, List.foldr]
      congr 1
      show Q ||| ((BitVec.ofNat 64 1 <<< I.toNat) ||| 0#64) = Q ||| (BitVec.ofNat 64 1 <<< I.toNat)
      rw [BitVec.or_zero]
    rw [hv'] at hv
    simp only [Option.map_some, Option.some.injEq] at hv
    subst hv
    refine ⟨⟨_, lk_set_self _ _ _, or_shift_lt hQl (by omega)⟩, I, ?_, by omega⟩
    rw [TxAl.lk_setVar_ne (by decide)]; exact hI
  · exact ⟨rfl, h.1, by obtain ⟨I, hI, hl⟩ := h.2; exact ⟨I, hI, by omega⟩⟩

theorem body_hoare : Hoare σ guestCtx (fun _ => True) d64Body (fun r _ => ∀ v, r = some (.returned v) →
    ∃ q rest, v = .rStruct (.val (.word q) :: rest) ∧ q.toNat < 2 ^ 32) := by
  rw [eBody]
  refine hoare_dec fun s0 _ _ v0 hv0 _ => ?_
  rw [ev_cw] at hv0; cases hv0
  refine hoare_dec fun s1 _ hs1 v1 _ _ => ?_
  refine hoare_dec fun s2 _ hs2 v2 hv2 _ => ?_
  rw [ev_cw] at hv2; cases hv2
  refine hoare_seq (R := fun r t => r = none ∧ Q32 t) ?_ (fun _ _ _ hr _ h => absurd h.1 hr) ?_
  · refine hoare_pre (P := I32 32) (hoare_while (fun s h => h) (hoare_conseq lb_hoare (fun s _ h => h)
      (fun r t _ _ ⟨hr, hI⟩ => ⟨fun _ => hI, fun h => (by rw [hr] at h; cases h), fun h => (by rw [hr] at h; cases h),
        fun v h => (by rw [hr] at h; cases h)⟩)) (fun s _ hI _ => ⟨rfl, hI.1⟩)) ?_
    rintro t _ rfl
    subst hs2; subst hs1
    refine ⟨⟨BitVec.ofNat 64 0, ?_, by decide⟩, BitVec.ofNat 64 32, lk_set_self _ _ _, by decide⟩
    rw [TxAl.lk_setVar_ne (by decide), TxAl.lk_setVar_ne (by decide)]
    exact lk_set_self _ _ _
  · refine hoare_return fun t _ ⟨_, Q, hQ, hl⟩ v hv => ?_
    intro v' hv'
    simp only [Option.some.injEq, PanSemResultExact.returned.injEq] at hv'
    subst hv'
    obtain ⟨vs, rfl, hvs⟩ := ev_rstruct_inv hv
    obtain ⟨x, rest, rfl, hx, -⟩ := evs_cons_inv hvs
    have hQe : ev t (.var .local (nm "q")) = some (.val (.word Q)) := hQ
    rw [hQe] at hx; cases hx
    exact ⟨Q, rest, rfl, hl⟩

theorem d64_spec : FunSpec σ guestCtx (nm "div64by32") (fun _ _ r _ => ∀ v, r = .returned v →
    ∃ q rest, v = .rStruct (.val (.word q) :: rest) ∧ q.toNat < 2 ^ 32) := by
  intro vs body callee rs hl s hs _ r hr v hv
  rw [guestCtx_code] at hl
  obtain ⟨ps, h⟩ := InitECandidate.Solver.SourceCost.lookupCode_some hl
  rw [code_d64] at h
  have hb : body = d64Body := (congrArg (fun entry => entry.2.1) (Option.some.inj h)).symm
  subst hb
  subst hv
  exact body_hoare s hs trivial (by rw [hr]; trivial) _ hr

end InitECandidate.Solver.Divm

#print axioms InitECandidate.Solver.Divm.d64_spec
