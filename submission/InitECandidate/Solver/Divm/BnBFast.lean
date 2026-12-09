import InitECandidate.Solver.Divm.BnB
import InitECandidate.Solver.Band.Rules

/-!
# Fast `bn_divmnu` under `n ≤ m ≤ 512`

Tightens `dBody` inside `bn_divmnu` under `SmallB` (`n ≤ m ≤ 512`):
1. `div64by32_q32`: `div64by32` returns a 32-bit quotient (`q.toNat < 2 ^ 32`), because `q` starts at `0`
   and only sets bit `i < 32` in its 32-step countdown loop.
2. Inside `dBody`, `qhat` therefore starts `< 2 ^ 32` in both branches (`4294967295` or `qr.0`).
   Every iteration of `while again == 1` that keeps `again == 1` satisfies `(rhat<<32|ujn2) <+ qhat * vsec`
   (which forces `qhat ≠ 0`) and decrements `qhat` by `1`, so that loop runs at most `2 ^ 32 + 1` times.
3. The two inner `while i <+ n` loops start at `i = 0` with `n ≤ 512` and increment `i`, so each runs at
   most `513` times (`Inv.costP_while`).

This drops `dBody` from `5.53 × 10^19` to `4.295 × 10^9` (`1.29 × 10^10×` smaller) and `bn_divmnu` (for
`n ≤ m ≤ 512`) from `2.84 × 10^22` to `2.34 × 10^12` (`1.2 × 10^10×` smaller!).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Divm
open Flapjack Flapjack.PanSemStateFiniteExact Flapjack.Compiler.Encoders.Asm
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type}

/-! ## 1. `div64by32` returns `qr.0 < 2 ^ 32` -/

private def div64Iter : ProgHOL 64 :=
  .seq (.assign .local (nm "i") (.op .sub [lv (nm "i"), cw 1]))
    (.seq (.assign .local (nm "r") (.op .or [.shift .lsl (lv (nm "r")) (cw 1),
        .op .and [.shift .lsr (lv (nm "lo")) (lv (nm "i")), cw 1]]))
      (.ite (.cmp .notLower (lv (nm "r")) (lv (nm "d")))
        (.seq (.assign .local (nm "r") (.op .sub [lv (nm "r"), lv (nm "d")]))
          (.assign .local (nm "q") (.op .or [lv (nm "q"), .shift .lsl (cw 1) (lv (nm "i"))])))
        .skip))

private def div64Body : ProgHOL 64 :=
  .dec (nm "q") .one (cw 0)
    (.dec (nm "r") .one (lv (nm "hi"))
      (.dec (nm "i") .one (cw 32)
        (.seq (.while (.cmp .less (cw 0) (lv (nm "i"))) div64Iter)
          (.return (.rstruct [lv (nm "q"), lv (nm "r")])))))

private def div64Params : List (MlS × ShapeHOL) :=
  [(nm "hi", .one), (nm "lo", .one), (nm "d", .one)]

private theorem code_div64 : guestCode (nm "div64by32") =
    some (div64Params, div64Body, .comb [.one, .one]) := by
  have h : fnEntry Guest.Software.guestFn_div64by32 =
      (nm "div64by32", div64Params, div64Body, .comb [.one, .one]) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 63) (by decide)) ⟨_, rfl⟩ h

private def Div64I (s : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ Q I : BitVec 64,
    s.locals.lookup (nm "q") = some (.val (.word Q)) ∧
    s.locals.lookup (nm "i") = some (.val (.word I)) ∧
    Q.toNat < 2 ^ 32 ∧ I.toNat ≤ 32

private theorem or_shl_lt32 {Q I : BitVec 64} (hQ : Q.toNat < 2 ^ 32) (hI : I.toNat < 32) :
    (Q ||| (BitVec.ofNat 64 1 <<< I)).toNat < 2 ^ 32 := by
  rw [BitVec.toNat_or]
  have hsh : (BitVec.ofNat 64 1 <<< I).toNat < 2 ^ 32 := by
    change (BitVec.ofNat 64 1 <<< I.toNat).toNat < 2 ^ 32
    rw [BitVec.toNat_shiftLeft]
    simp only [BitVec.toNat_ofNat, Nat.shiftLeft_eq]
    rw [Nat.mod_eq_of_lt (by omega : 1 < 2 ^ 64), Nat.one_mul,
      Nat.mod_eq_of_lt (Nat.pow_lt_pow_right (by omega) (by omega : I.toNat < 64))]
    exact Nat.pow_lt_pow_right (by omega) hI
  exact Nat.or_lt_two_pow hQ hsh

private theorem div64Iter_pres :
    Hoare σ guestCtx
      (fun s => Div64I s ∧ ∃ w, ev s (.cmp .less (cw 0) (lv (nm "i"))) = some (.val (.word w)) ∧ w ≠ 0)
      div64Iter (fun r t => r = none ∧ Div64I t) := by
  unfold div64Iter
  refine hoare_seq (R := fun r t => r = none ∧ ∃ Q I : BitVec 64,
      t.locals.lookup (nm "q") = some (.val (.word Q)) ∧
      t.locals.lookup (nm "i") = some (.val (.word I)) ∧
      Q.toNat < 2 ^ 32 ∧ I.toNat < 32) ?_
    (fun _ _ _ hr _ hR => absurd hR.1 hr) ?_
  · refine hoare_assign fun s _ ⟨⟨Q, I, hq, hi, hQ, hI⟩, w, hw, hne⟩ v hv _ => ?_
    obtain ⟨a, b, ha, hb, hab⟩ := ev_cmp_inv hw
    rw [ev_cw] at ha; cases ha
    have hi' : ev s (lv (nm "i")) = some (.val (.word I)) := hi
    rw [hi'] at hb; cases hb
    simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hab
    have hIpos : 0 < I.toNat := by
      by_contra h0
      have hI0 : I = 0 := BitVec.eq_of_toNat_eq (by simp; omega)
      subst hI0; simp [wordCmpHOL] at hab; exact hne hab
    rw [ev_sub2 hi' (ev_cw s 1)] at hv; cases hv
    refine ⟨rfl, Q, I - BitVec.ofNat 64 1, ?_, lk_set_self _ _ _, hQ, ?_⟩
    · rw [TxAl.lk_setVar_ne (by decide)]; exact hq
    · rw [BitVec.toNat_sub_of_le (by rw [BitVec.le_def]; simp; omega)]; simp; omega
  · refine hoare_seq (R := fun r t => r = none ∧ ∃ Q I : BitVec 64,
        t.locals.lookup (nm "q") = some (.val (.word Q)) ∧
        t.locals.lookup (nm "i") = some (.val (.word I)) ∧
        Q.toNat < 2 ^ 32 ∧ I.toNat < 32) ?_
      (fun _ _ _ hr _ hR => absurd hR.1 hr) ?_
    · refine hoare_assign fun s _ h _ _ _ => ?_
      obtain ⟨-, Q, I, hq, hi, hQ, hI⟩ := h
      refine ⟨rfl, Q, I, ?_, ?_, hQ, hI⟩
      · rw [TxAl.lk_setVar_ne (by decide)]; exact hq
      · rw [TxAl.lk_setVar_ne (by decide)]; exact hi
    · refine hoare_ite ?_ ?_
      · refine hoare_seq (R := fun r t => r = none ∧ ∃ Q I : BitVec 64,
            t.locals.lookup (nm "q") = some (.val (.word Q)) ∧
            t.locals.lookup (nm "i") = some (.val (.word I)) ∧
            Q.toNat < 2 ^ 32 ∧ I.toNat < 32) ?_
          (fun _ _ _ hr _ hR => absurd hR.1 hr) ?_
        · refine hoare_assign fun s _ h _ _ _ => ?_
          obtain ⟨⟨-, Q, I, hq, hi, hQ, hI⟩, -⟩ := h
          refine ⟨rfl, Q, I, ?_, ?_, hQ, hI⟩
          · rw [TxAl.lk_setVar_ne (by decide)]; exact hq
          · rw [TxAl.lk_setVar_ne (by decide)]; exact hi
        · refine hoare_assign fun s _ h v hv _ => ?_
          obtain ⟨-, Q, I, hq, hi, hQ, hI⟩ := h
          have hq' : ev s (lv (nm "q")) = some (.val (.word Q)) := hq
          have hi' : ev s (lv (nm "i")) = some (.val (.word I)) := hi
          have hsh : ev s (.shift .lsl (cw 1) (lv (nm "i"))) = some (.val (.word (BitVec.ofNat 64 1 <<< I))) := by
            rw [ev_shift (ev_cw s 1) hi']
            simp only [wordShiftHOL]
            have hlt : ¬ (I.toNat ≠ 0 ∧ 64 ≤ I.toNat) := by omega
            rw [if_neg hlt]; rfl
          have hor : ev s (.op .or [lv (nm "q"), .shift .lsl (cw 1) (lv (nm "i"))]) =
              some (.val (.word (Q ||| (BitVec.ofNat 64 1 <<< I)))) := by
            simp only [ev, evalHOLExact, evalListHOLExact] at hq' hsh ⊢
            rw [hq', hsh]
            simp [valueIsWord, valueWord, wordOpHOL, wordOp]
            exact congrArg (Q ||| ·) BitVec.or_zero
          rw [hor] at hv; cases hv
          refine ⟨rfl, Q ||| (BitVec.ofNat 64 1 <<< I), I, lk_set_self _ _ _, ?_, or_shl_lt32 hQ hI, by omega⟩
          rw [TxAl.lk_setVar_ne (by decide)]; exact hi
      · refine hoare_skip fun s _ h => ?_
        obtain ⟨⟨-, Q, I, hq, hi, hQ, hI⟩, -⟩ := h
        exact ⟨rfl, Q, I, hq, hi, hQ, by omega⟩

theorem div64by32_q32 :
    FunRet σ guestCtx (nm "div64by32")
      (fun _ v => ∃ q : BitVec 64, ∃ rv : ValueHOL 64, v = .rStruct [.val (.word q), rv] ∧ q.toNat < 2 ^ 32) := by
  intro vs body callee shape hl s hs hloc htr v hrv
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -, -⟩ := InitECandidate.Solver.MemSafe.lookupCode_gen code_div64 hl
  have H : Hoare σ guestCtx (fun _ => True) div64Body
      (fun r' _ => ∀ v', r' = some (.returned v') →
        ∃ q : BitVec 64, ∃ rv : ValueHOL 64, v' = .rStruct [.val (.word q), rv] ∧ q.toNat < 2 ^ 32) := by
    unfold div64Body
    refine hoare_dec fun s0 _ _ v0 hv0 _ => ?_
    rw [ev_cw] at hv0; cases hv0
    refine hoare_dec fun s1 _ hs1 v1 _ _ => ?_
    subst hs1
    refine hoare_dec fun s2 _ hs2 v2 hv2 _ => ?_
    subst hs2
    rw [ev_cw] at hv2; cases hv2
    refine hoare_pre (hoare_seq (R := fun r' t => r' = none ∧ Div64I t)
      (hoare_while (I := Div64I) (fun _ h => h)
        (fun s hs hP htr =>
          let ⟨h0, hI⟩ := div64Iter_pres s hs hP htr
          ⟨fun _ => hI, (fun h => by rw [h0] at h; cases h),
           (fun h => by rw [h0] at h; cases h), (fun _ h => by rw [h0] at h; cases h)⟩)
        (fun _ _ hI _ => ⟨rfl, hI⟩))
      (fun _ _ _ hr' _ hR => absurd hR.1 hr') ?_) ?_
    · refine hoare_return fun t _ hI v' hv' _ hret => ?_
      cases hret
      obtain ⟨-, Q, -, hq, -, hQ, -⟩ := hI
      obtain ⟨vs', hvs', rfl⟩ : ∃ vs', evs t [lv (nm "q"), lv (nm "r")] = some vs' ∧ v' = .rStruct vs' := by
        simp only [ev, evalHOLExact] at hv'
        obtain ⟨vs', hvs', hvEq⟩ := Option.map_eq_some_iff.mp hv'
        exact ⟨vs', hvs', hvEq.symm⟩
      obtain ⟨vq, r1, rfl, hvq, hr1⟩ := evs_cons_inv hvs'
      obtain ⟨vr, r2, rfl, -, hr2⟩ := evs_cons_inv hr1
      rw [evs_nil] at hr2; cases hr2
      rw [show ev t (lv (nm "q")) = some (.val (.word Q)) from hq] at hvq; cases hvq
      exact ⟨Q, vr, rfl, hQ⟩
    · intro t _ ht
      subst ht
      refine ⟨0, 32, ?_, lk_set_self _ _ _, by decide, by decide⟩
      rw [TxAl.lk_setVar_ne (by decide), TxAl.lk_setVar_ne (by decide)]; exact lk_set_self _ _ _
  exact H s hs trivial htr v hrv

/-! ## 2. Subprograms of `dBody` and fast `dBody` cost under `n ≤ 512` -/

private def HasN512 (s : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ N : BitVec 64, s.locals.lookup (nm "n") = some (.val (.word N)) ∧ N.toNat ≤ 512

private def HasNQ (s : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ N Q : BitVec 64, s.locals.lookup (nm "n") = some (.val (.word N)) ∧ N.toNat ≤ 512 ∧
    s.locals.lookup (nm "qhat") = some (.val (.word Q)) ∧ Q.toNat < 2 ^ 32

private def AgI (s : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ N Q A : BitVec 64, s.locals.lookup (nm "n") = some (.val (.word N)) ∧ N.toNat ≤ 512 ∧
    s.locals.lookup (nm "qhat") = some (.val (.word Q)) ∧ Q.toNat < 2 ^ 32 ∧
    s.locals.lookup (nm "again") = some (.val (.word A))

private def agMu (s : PanSemStateFiniteExact 64 σ) : Nat :=
  match wordLocal s (nm "again"), wordLocal s (nm "qhat") with
  | some A, some Q => if A = 1 then Q.toNat + 1 else 0
  | _, _ => 0

private def dIteQhat : ProgHOL 64 :=
  ProgHOL.ite (ExpHOL.cmp .notLower (ExpHOL.var .local (nm "ujn")) (ExpHOL.var .local (nm "vtop")))
    (ProgHOL.seq (ProgHOL.assign .local (nm "qhat") ((cw 4294967295)))
      (ProgHOL.assign .local (nm "rhat") (ExpHOL.op .sub
        [ExpHOL.op .or [ExpHOL.shift .lsl (ExpHOL.var .local (nm "ujn")) ((cw 32)), ExpHOL.var .local (nm "ujn1")],
         ExpHOL.panop .mul [ExpHOL.var .local (nm "qhat"), ExpHOL.var .local (nm "vtop")]])))
    (ProgHOL.decCall (nm "qr") (ShapeHOL.comb [ShapeHOL.one, ShapeHOL.one]) (nm "div64by32")
      [ExpHOL.var .local (nm "ujn"), ExpHOL.var .local (nm "ujn1"), ExpHOL.var .local (nm "vtop")]
      (ProgHOL.seq (ProgHOL.assign .local (nm "qhat") (ExpHOL.rfield 0 (ExpHOL.var .local (nm "qr"))))
        (ProgHOL.assign .local (nm "rhat") (ExpHOL.rfield 1 (ExpHOL.var .local (nm "qr"))))))

private def dAgainBody : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.assign .local (nm "again") ((cw 0)))
    (ProgHOL.ite (ExpHOL.cmp .lower (ExpHOL.var .local (nm "rhat")) ((cw 4294967296)))
      (ProgHOL.ite (ExpHOL.cmp .lower
          (ExpHOL.op .or [ExpHOL.shift .lsl (ExpHOL.var .local (nm "rhat")) ((cw 32)), ExpHOL.var .local (nm "ujn2")])
          (ExpHOL.panop .mul [ExpHOL.var .local (nm "qhat"), ExpHOL.var .local (nm "vsec")]))
        (ProgHOL.seq (ProgHOL.assign .local (nm "qhat") (ExpHOL.op .sub [ExpHOL.var .local (nm "qhat"), (cw 1)]))
          (ProgHOL.seq (ProgHOL.assign .local (nm "rhat") (ExpHOL.op .add [ExpHOL.var .local (nm "rhat"), ExpHOL.var .local (nm "vtop")]))
            (ProgHOL.assign .local (nm "again") ((cw 1)))))
        (ProgHOL.skip))
      (ProgHOL.skip))

private def dWhileAgain : ProgHOL 64 :=
  ProgHOL.while (ExpHOL.cmp .equal (ExpHOL.var .local (nm "again")) ((cw 1))) dAgainBody

private def dSubBody : ProgHOL 64 :=
  ProgHOL.dec (nm "p") .one (ExpHOL.panop .mul [ExpHOL.var .local (nm "qhat"),
      ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "vn"), ExpHOL.panop .mul [ExpHOL.var .local (nm "i"), (cw 8)]])])
    (ProgHOL.dec (nm "t") .one (ExpHOL.op .sub [ExpHOL.op .sub [ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "un"),
        ExpHOL.panop .mul [ExpHOL.op .add [ExpHOL.var .local (nm "i"), ExpHOL.var .local (nm "j")], (cw 8)]]),
      ExpHOL.var .local (nm "k")], ExpHOL.op .and [ExpHOL.var .local (nm "p"), (cw 4294967295)]])
      (ProgHOL.seq (ProgHOL.store (ExpHOL.op .add [ExpHOL.var .local (nm "un"),
          ExpHOL.panop .mul [ExpHOL.op .add [ExpHOL.var .local (nm "i"), ExpHOL.var .local (nm "j")], (cw 8)]])
          (ExpHOL.op .and [ExpHOL.var .local (nm "t"), (cw 4294967295)]))
        (ProgHOL.seq (ProgHOL.assign .local (nm "k") (ExpHOL.op .sub [ExpHOL.shift .lsr (ExpHOL.var .local (nm "p")) ((cw 32)),
            ExpHOL.shift .asr (ExpHOL.var .local (nm "t")) ((cw 32))]))
          (ProgHOL.assign .local (nm "i") (ExpHOL.op .add [ExpHOL.var .local (nm "i"), (cw 1)])))))

private def dAddBody : ProgHOL 64 :=
  ProgHOL.dec (nm "t2") .one (ExpHOL.op .add [
      ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "un"),
        ExpHOL.panop .mul [ExpHOL.op .add [ExpHOL.var .local (nm "i"), ExpHOL.var .local (nm "j")], (cw 8)]]),
      ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "vn"), ExpHOL.panop .mul [ExpHOL.var .local (nm "i"), (cw 8)]]),
      ExpHOL.var .local (nm "k")])
    (ProgHOL.seq (ProgHOL.store (ExpHOL.op .add [ExpHOL.var .local (nm "un"),
        ExpHOL.panop .mul [ExpHOL.op .add [ExpHOL.var .local (nm "i"), ExpHOL.var .local (nm "j")], (cw 8)]])
        (ExpHOL.op .and [ExpHOL.var .local (nm "t2"), (cw 4294967295)]))
      (ProgHOL.seq (ProgHOL.assign .local (nm "k") (ExpHOL.shift .lsr (ExpHOL.var .local (nm "t2")) ((cw 32))))
        (ProgHOL.assign .local (nm "i") (ExpHOL.op .add [ExpHOL.var .local (nm "i"), (cw 1)]))))

private def dIteAdd : ProgHOL 64 :=
  ProgHOL.ite (ExpHOL.cmp .less (ExpHOL.var .local (nm "tt")) ((cw 0)))
    (ProgHOL.seq (ProgHOL.store (ExpHOL.op .add [ExpHOL.var .local (nm "q"), ExpHOL.panop .mul [ExpHOL.var .local (nm "j"), (cw 8)]])
        (ExpHOL.op .sub [ExpHOL.var .local (nm "qhat"), (cw 1)]))
      (ProgHOL.seq (ProgHOL.assign .local (nm "k") ((cw 0)))
        (ProgHOL.seq (ProgHOL.assign .local (nm "i") ((cw 0)))
          (ProgHOL.seq (ProgHOL.while (ExpHOL.cmp .lower (ExpHOL.var .local (nm "i")) (ExpHOL.var .local (nm "n"))) dAddBody)
            (ProgHOL.store (ExpHOL.op .add [ExpHOL.var .local (nm "un"),
                ExpHOL.panop .mul [ExpHOL.op .add [ExpHOL.var .local (nm "j"), ExpHOL.var .local (nm "n")], (cw 8)]])
              (ExpHOL.op .and [ExpHOL.op .add [ExpHOL.var .local (nm "tt"), ExpHOL.var .local (nm "k")], (cw 4294967295)]))))))
    (ProgHOL.seq (ProgHOL.store (ExpHOL.op .add [ExpHOL.var .local (nm "q"), ExpHOL.panop .mul [ExpHOL.var .local (nm "j"), (cw 8)]])
        (ExpHOL.var .local (nm "qhat")))
      (ProgHOL.store (ExpHOL.op .add [ExpHOL.var .local (nm "un"),
          ExpHOL.panop .mul [ExpHOL.op .add [ExpHOL.var .local (nm "j"), ExpHOL.var .local (nm "n")], (cw 8)]])
        (ExpHOL.var .local (nm "tt"))))

private theorem dRest_eq : dRest =
    .dec (nm "ujn1") .one (ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "un"),
        ExpHOL.panop .mul [ExpHOL.op .sub [ExpHOL.op .add [ExpHOL.var .local (nm "j"), ExpHOL.var .local (nm "n")], (cw 1)], (cw 8)]]))
      (.dec (nm "ujn2") .one (ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "un"),
          ExpHOL.panop .mul [ExpHOL.op .sub [ExpHOL.op .add [ExpHOL.var .local (nm "j"), ExpHOL.var .local (nm "n")], (cw 2)], (cw 8)]]))
        (.dec (nm "qhat") .one (cw 0)
          (.dec (nm "rhat") .one (cw 0)
            (.seq dIteQhat
              (.dec (nm "again") .one (cw 1)
                (.seq dWhileAgain
                  (.dec (nm "k") .one (cw 0)
                    (.seq (.assign .local (nm "i") (cw 0))
                      (.seq (.while (.cmp .lower (lv (nm "i")) (lv (nm "n"))) dSubBody)
                        (.dec (nm "tt") .one (.op .sub [lv (nm "ujn"), lv (nm "k")]) dIteAdd)))))))))) := rfl

private theorem dIteQhat_cost : Cost σ guestCtx dIteQhat 33 := by
  unfold dIteQhat
  refine (cost_ite (cost_seq (cost_assign _ _ _) (cost_assign _ _ _))
    (cost_decCall Div64Bound.callee (cost_seq (cost_assign _ _ _) (cost_assign _ _ _)))).mono (by omega)

private theorem dIteQhat_hoare :
    Hoare σ guestCtx HasN512 dIteQhat (fun r t => r = none → HasNQ t) := by
  unfold dIteQhat
  refine hoare_ite ?_ ?_
  · refine hoare_seq (R := fun r t => r = none → HasNQ t) ?_
      (fun _ _ _ hr _ _ h => absurd h hr) ?_
    · refine hoare_assign fun s _ ⟨⟨N, hn, hN⟩, _⟩ v hv _ => fun _ => ?_
      rw [ev_cw] at hv; cases hv
      refine ⟨N, BitVec.ofNat 64 4294967295, ?_, hN, lk_set_self _ _ _, by decide⟩
      rw [TxAl.lk_setVar_ne (by decide)]; exact hn
    · refine hoare_assign fun s _ h _ _ _ => fun _ => ?_
      obtain ⟨N, Q, hn, hN, hq, hQ⟩ := h rfl
      refine ⟨N, Q, ?_, hN, ?_, hQ⟩
      · rw [TxAl.lk_setVar_ne (by decide)]; exact hn
      · rw [TxAl.lk_setVar_ne (by decide)]; exact hq
  · refine hoare_decCall div64by32_q32 ?_
    intro s _ ⟨⟨N, hn, hN⟩, _⟩ _ _ v hRet _ t ht hloc
    obtain ⟨Q, rv, rfl, hQ⟩ := hRet
    have hqr : t.locals.lookup (nm "qr") = some (.rStruct [.val (.word Q), rv]) := by
      rw [hloc]; exact lookup_update_self _ _ _
    have hn_t : t.locals.lookup (nm "n") = some (.val (.word N)) := by
      rw [hloc]; exact (lookup_update_ne _ _ (by decide)).trans hn
    have hseq : Hoare σ guestCtx (fun u => u = t)
        (.seq (.assign .local (nm "qhat") (.rfield 0 (.var .local (nm "qr"))))
          (.assign .local (nm "rhat") (.rfield 1 (.var .local (nm "qr")))))
        (fun r u => r = none → HasNQ { u with locals := u.locals.resVarEq (nm "qr", s.locals.lookup (nm "qr")) }) :=
      hoare_seq (R := fun r u => r = none → HasNQ u)
        (hoare_assign fun u _ hu w hw _ => fun _ => by
          subst hu
          have hrf := ev_rfield (show ev u (lv (nm "qr")) = some (.rStruct [.val (.word Q), rv]) from hqr) 0
          rw [show ExpHOL.rfield 0 (ExpHOL.var VarKind.local (nm "qr")) = ExpHOL.rfield 0 (lv (nm "qr")) from rfl, hrf] at hw
          cases hw
          refine ⟨N, Q, ?_, hN, lk_set_self _ _ _, hQ⟩
          rw [TxAl.lk_setVar_ne (by decide)]; exact hn_t)
        (fun _ _ _ hr _ _ h => absurd h hr)
        (hoare_assign fun u _ h v' _ _ => fun _ => by
          obtain ⟨N', Q', hn', hN', hq', hQ'⟩ := h rfl
          have hn1 : (setVarHOLFinite (nm "rhat") v' u).locals.lookup (nm "n") = some (.val (.word N')) := by
            rw [TxAl.lk_setVar_ne (by decide)]; exact hn'
          have hq1 : (setVarHOLFinite (nm "rhat") v' u).locals.lookup (nm "qhat") = some (.val (.word Q')) := by
            rw [TxAl.lk_setVar_ne (by decide)]; exact hq'
          refine ⟨N', Q', ?_, hN', ?_, hQ'⟩
          · exact (lookup_resVarEq_ne _ _ (by decide)).trans hn1
          · exact (lookup_resVarEq_ne _ _ (by decide)).trans hq1)
    exact hseq t ht rfl

private theorem dAgainBody_cost : Cost σ guestCtx dAgainBody 0 :=
  InitECandidate.Solver.Tight.cost_guest_costAP (by decide_cbv)

private theorem dAgainBody_step (k : Nat) :
    Hoare σ guestCtx
      (fun s => AgI s ∧ (∃ w, ev s (.cmp .equal (lv (nm "again")) (cw 1)) = some (.val (.word w)) ∧ w ≠ 0) ∧ agMu s = k)
      dAgainBody (fun r t => r = none ∧ AgI t ∧ agMu t < k) := by
  unfold dAgainBody
  refine hoare_seq (R := fun r t => r = none ∧ ∃ N Q : BitVec 64,
      t.locals.lookup (nm "n") = some (.val (.word N)) ∧ N.toNat ≤ 512 ∧
      t.locals.lookup (nm "qhat") = some (.val (.word Q)) ∧ Q.toNat < 2 ^ 32 ∧
      t.locals.lookup (nm "again") = some (.val (.word 0)) ∧ Q.toNat + 1 = k) ?_
    (fun _ _ _ hr _ hR => absurd hR.1 hr) ?_
  · refine hoare_assign fun s _ ⟨⟨N, Q, A, hn, hN, hq, hQ, ha⟩, ⟨w, hw, hne⟩, hmu⟩ v hv _ => ?_
    obtain ⟨a, b, ha', hb', hab⟩ := ev_cmp_inv hw
    have ha1 : ev s (lv (nm "again")) = some (.val (.word A)) := ha
    rw [ha1] at ha'; cases ha'
    rw [ev_cw] at hb'; cases hb'
    simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hab
    have hA1 : A = 1 := by
      by_contra hne1
      have hcmp : wordCmpHOL .equal A (BitVec.ofNat 64 1) = false := by
        simp [wordCmpHOL]; exact hne1
      rw [hcmp] at hab; exact hne hab
    have hk : Q.toNat + 1 = k := by
      rw [← hmu]; unfold agMu wordLocal; rw [ha, hq]; simp [hA1]
    rw [ev_cw] at hv; cases hv
    refine ⟨rfl, N, Q, ?_, hN, ?_, hQ, lk_set_self _ _ _, hk⟩
    · rw [TxAl.lk_setVar_ne (by decide)]; exact hn
    · rw [TxAl.lk_setVar_ne (by decide)]; exact hq
  · refine hoare_ite ?_ ?_
    · refine hoare_ite ?_ ?_
      · refine hoare_seq (R := fun r t => r = none ∧ ∃ N Q' : BitVec 64,
            t.locals.lookup (nm "n") = some (.val (.word N)) ∧ N.toNat ≤ 512 ∧
            t.locals.lookup (nm "qhat") = some (.val (.word Q')) ∧ Q'.toNat < 2 ^ 32 ∧
            Q'.toNat + 1 < k) ?_
          (fun _ _ _ hr _ hR => absurd hR.1 hr) ?_
        · refine hoare_assign fun s _ ⟨⟨hpre, _⟩, w, hw, hne⟩ v hv _ => ?_
          obtain ⟨-, N, Q, hn, hN, hq, hQ, -, hk⟩ := hpre
          obtain ⟨a, b, -, hb, hab⟩ := ev_cmp_inv hw
          obtain ⟨q0, vs0, hq0, -, hmul⟩ := Spec.Inv.ev_mul2_inv hb
          have hq' : ev s (ExpHOL.var VarKind.local (nm "qhat")) = some (.val (.word Q)) := hq
          rw [hq'] at hq0; cases hq0
          simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hab hmul
          subst hmul
          have hQpos : 0 < Q.toNat := by
            by_contra h0
            have hQ0 : Q = 0 := BitVec.eq_of_toNat_eq (by simp; omega)
            subst hQ0
            have : wordCmpHOL .lower a ((0 : BitVec 64) * vs0) = false := by
              simp [wordCmpHOL, BitVec.lt_def]
            rw [this] at hab; exact hne hab
          rw [ev_sub2 hq' (ev_cw s 1)] at hv; cases hv
          have hQm1 : (Q - BitVec.ofNat 64 1).toNat = Q.toNat - 1 := by
            rw [BitVec.toNat_sub_of_le (by rw [BitVec.le_def]; simp; omega)]; simp
          refine ⟨rfl, N, Q - BitVec.ofNat 64 1, ?_, hN, lk_set_self _ _ _, by omega, by omega⟩
          rw [TxAl.lk_setVar_ne (by decide)]; exact hn
        · refine hoare_seq (R := fun r t => r = none ∧ ∃ N Q' : BitVec 64,
              t.locals.lookup (nm "n") = some (.val (.word N)) ∧ N.toNat ≤ 512 ∧
              t.locals.lookup (nm "qhat") = some (.val (.word Q')) ∧ Q'.toNat < 2 ^ 32 ∧
              Q'.toNat + 1 < k) ?_
            (fun _ _ _ hr _ hR => absurd hR.1 hr) ?_
          · refine hoare_assign fun s _ h _ _ _ => ?_
            obtain ⟨-, N, Q', hn, hN, hq, hQ, hk⟩ := h
            refine ⟨rfl, N, Q', ?_, hN, ?_, hQ, hk⟩
            · rw [TxAl.lk_setVar_ne (by decide)]; exact hn
            · rw [TxAl.lk_setVar_ne (by decide)]; exact hq
          · refine hoare_assign fun s _ h v hv _ => ?_
            obtain ⟨-, N, Q', hn, hN, hq, hQ, hk⟩ := h
            rw [ev_cw] at hv; cases hv
            have hn' : (setVarHOLFinite (nm "again") (.val (.word (BitVec.ofNat 64 1))) s).locals.lookup (nm "n") = some (.val (.word N)) := by
              rw [TxAl.lk_setVar_ne (by decide)]; exact hn
            have hq' : (setVarHOLFinite (nm "again") (.val (.word (BitVec.ofNat 64 1))) s).locals.lookup (nm "qhat") = some (.val (.word Q')) := by
              rw [TxAl.lk_setVar_ne (by decide)]; exact hq
            refine ⟨rfl, ⟨N, Q', 1, hn', hN, hq', hQ, lk_set_self _ _ _⟩, ?_⟩
            unfold agMu wordLocal; rw [lk_set_self, hq']; simp; omega
      · refine hoare_skip fun s _ ⟨⟨hpre, _⟩, _⟩ => ?_
        obtain ⟨-, N, Q, hn, hN, hq, hQ, ha, hk⟩ := hpre
        refine ⟨rfl, ⟨N, Q, 0, hn, hN, hq, hQ, ha⟩, ?_⟩
        unfold agMu wordLocal; rw [ha, hq]; simp; omega
    · refine hoare_skip fun s _ ⟨hpre, _⟩ => ?_
      obtain ⟨-, N, Q, hn, hN, hq, hQ, ha, hk⟩ := hpre
      refine ⟨rfl, ⟨N, Q, 0, hn, hN, hq, hQ, ha⟩, ?_⟩
      unfold agMu wordLocal; rw [ha, hq]; simp; omega

private theorem dWhileAgain_costP :
    Inv.CostP σ guestCtx AgI dWhileAgain ((2 ^ 32 + 1) * (0 + 1)) := by
  unfold dWhileAgain
  refine Inv.costP_while (I := AgI) agMu (2 ^ 32) (fun _ h => h) (fun _ => rfl)
    (Inv.costP_of_cost dAgainBody_cost) ?_ ?_ ?_
  · intro s hs ⟨hI, hc⟩ hgood _
    exact (dAgainBody_step (agMu s) s hs ⟨hI, hc, rfl⟩ hgood).2.1
  · rintro s _ ⟨_, Q, A, -, -, hq, hQ, ha⟩ _
    unfold agMu wordLocal; rw [ha, hq]; dsimp only; split <;> omega
  · intro k s hs ⟨hI, hc, hmu⟩ hgood _
    exact (dAgainBody_step k s hs ⟨hI, hc, hmu⟩ hgood).2.2

private theorem dWhileAgain_hoare :
    Hoare σ guestCtx AgI dWhileAgain (fun r t => r = none → HasN512 t) := by
  unfold dWhileAgain
  refine hoare_while (I := AgI) (fun _ h => h) ?_
    (fun _ _ ⟨N, _, _, hn, hN, _, _, _⟩ _ _ => ⟨N, hn, hN⟩)
  intro s hs ⟨hI, hc⟩ htr
  obtain ⟨h0, hI', -⟩ := dAgainBody_step (agMu s) s hs ⟨hI, hc, rfl⟩ htr
  exact ⟨fun _ => hI', (fun h => by rw [h0] at h; cases h),
    (fun h => by rw [h0] at h; cases h), (fun _ h => by rw [h0] at h; cases h)⟩

private theorem while_lt_n_costP {body : ProgHOL 64}
    (hb : Cost σ guestCtx body 0)
    (hsteps : Steps σ (nm "i") (· + 1) body)
    (hkeeps : Keeps σ (nm "n") body) :
    Inv.CostP σ guestCtx (fun s => HasN512 s ∧ s.locals.lookup (nm "i") = some (.val (.word 0)))
      (.while (.cmp .lower (lv (nm "i")) (lv (nm "n"))) body) ((512 + 1) * (0 + 1)) := by
  let I : PanSemStateFiniteExact 64 σ → Prop := fun s =>
    ∃ N I0 : BitVec 64, s.locals.lookup (nm "n") = some (.val (.word N)) ∧ N.toNat ≤ 512 ∧
      s.locals.lookup (nm "i") = some (.val (.word I0)) ∧ I0.toNat ≤ 512
  let mu : PanSemStateFiniteExact 64 σ → Nat := fun s => 512 - wordOf s (nm "i")
  have hstep : ∀ s, InCtx s guestCtx →
      I s → (∃ w, ev s (.cmp .lower (lv (nm "i")) (lv (nm "n"))) = some (.val (.word w)) ∧ w ≠ 0) →
      (evaluateHOLFiniteState s body).1 = none ∨ (evaluateHOLFiniteState s body).1 = some .continue →
      I (evaluateHOLFiniteState s body).2 ∧ mu (evaluateHOLFiniteState s body).2 < mu s := by
    intro s _ ⟨N, I0, hn, hN, hi, hI0⟩ ⟨w, hw, hne⟩ htr
    obtain ⟨a, b, ha, hb', hab⟩ := ev_cmp_inv hw
    have hi' : ev s (lv (nm "i")) = some (.val (.word I0)) := hi
    have hn' : ev s (lv (nm "n")) = some (.val (.word N)) := hn
    rw [hi'] at ha; cases ha; rw [hn'] at hb'; cases hb'
    simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hab
    have hlt : I0.toNat < N.toNat := by
      by_contra hge
      have : wordCmpHOL .lower I0 N = false := by simp [wordCmpHOL, BitVec.lt_def]; omega
      rw [this] at hab; exact hne hab
    have hi1 : (evaluateHOLFiniteState s body).2.locals.lookup (nm "i") = some (.val (.word (I0 + 1))) :=
      hsteps s I0 hi htr
    have hn1 : (evaluateHOLFiniteState s body).2.locals.lookup (nm "n") = some (.val (.word N)) :=
      (hkeeps s (by rcases htr with h | h <;> simp [LoopExit, h])).trans hn
    have hIp1 : (I0 + 1).toNat = I0.toNat + 1 := by
      rw [BitVec.toNat_add]; simp; omega
    refine ⟨⟨N, I0 + 1, hn1, hN, hi1, by omega⟩, ?_⟩
    simp only [mu, wordOf, hi, hi1, hIp1]; omega
  refine Inv.CostP.pre (Inv.costP_while (I := I) mu 512 (fun _ h => h) (fun _ => rfl)
    (Inv.costP_of_cost hb)
    (fun s hs ⟨hI, hc⟩ _ hr => (hstep s hs hI hc hr).1)
    (fun s _ _ _ => Nat.sub_le _ _)
    (fun k s hs ⟨hI, hc, hmu⟩ _ hr => by rw [← hmu]; exact (hstep s hs hI hc hr).2)) ?_
  rintro s _ ⟨⟨N, hn, hN⟩, hi⟩
  exact ⟨N, 0, hn, hN, hi, by decide⟩

private theorem dSubBody_cost : Cost σ guestCtx dSubBody 0 :=
  InitECandidate.Solver.Tight.cost_guest_costAP (by decide_cbv)

private theorem dAddBody_cost : Cost σ guestCtx dAddBody 0 :=
  InitECandidate.Solver.Tight.cost_guest_costAP (by decide_cbv)

def dPriceFast : Nat := 0 + (33 + ((2 ^ 32 + 1) * (0 + 1) + (0 + ((512 + 1) * (0 + 1) + max (0 + (0 + (0 + ((512 + 1) * (0 + 1) + 0)))) (0 + 0)))))

theorem dBody_costP_fast : Inv.CostP σ guestCtx HasN512 dBody dPriceFast := by
  have hdecN : ∀ {x : MlS} {sh : ShapeHOL} {e : ExpHOL 64} {q : ProgHOL 64} {B : Nat},
      x ≠ nm "n" → Inv.CostP σ guestCtx HasN512 q B → Inv.CostP σ guestCtx HasN512 (.dec x sh e q) B := by
    intro x sh e q B hne hq
    refine Inv.costP_dec fun s _ ⟨N, hn, hN⟩ _ _ _ => Inv.CostP.pre hq fun t _ ht => ?_
    subst ht; exact ⟨N, by rw [TxAl.lk_setVar_ne hne]; exact hn, hN⟩
  unfold dBody dPriceFast
  refine Inv.costP_seq (Ba := 0) (R := HasN512) (Inv.costP_of_cost (cost_assign _ _ _))
    (hoare_assign fun s _ ⟨N, hn, hN⟩ _ _ _ => fun _ => ⟨N, by rw [TxAl.lk_setVar_ne (by decide)]; exact hn, hN⟩) ?_
  refine hdecN (by decide) ?_
  rw [dRest_eq]
  refine hdecN (by decide) (hdecN (by decide) (hdecN (by decide) (hdecN (by decide) ?_)))
  refine Inv.costP_seq (R := HasNQ) (Inv.costP_of_cost dIteQhat_cost) dIteQhat_hoare ?_
  refine Inv.costP_dec fun s _ ⟨N, Q, hn, hN, hq, hQ⟩ v hv _ => ?_
  rw [ev_cw] at hv; cases hv
  refine Inv.CostP.pre (P := AgI) ?_ (fun t _ ht => by
    subst ht
    exact ⟨N, Q, 1, by rw [TxAl.lk_setVar_ne (by decide)]; exact hn, hN,
      by rw [TxAl.lk_setVar_ne (by decide)]; exact hq, hQ, lk_set_self _ _ _⟩)
  refine Inv.costP_seq (R := HasN512) dWhileAgain_costP dWhileAgain_hoare ?_
  refine hdecN (by decide) ?_
  refine Inv.costP_seq (R := fun s => HasN512 s ∧ s.locals.lookup (nm "i") = some (.val (.word 0)))
    (Inv.costP_of_cost (cost_assign _ _ _))
    (hoare_assign fun s _ ⟨N, hn, hN⟩ v hv _ => fun _ => by
      rw [ev_cw] at hv; cases hv
      exact ⟨⟨N, by rw [TxAl.lk_setVar_ne (by decide)]; exact hn, hN⟩, lk_set_self _ _ _⟩) ?_
  refine Inv.costP_seq (R := HasN512)
    (while_lt_n_costP dSubBody_cost
      (by have h := stepsB_sound (σ := σ) (nm "i") true dSubBody (by decide_cbv); simpa [stepFun] using h)
      (keepsB_sound (σ := σ) (nm "n") dSubBody (by decide_cbv))) ?_ ?_
  · intro s _ ⟨⟨N, hn, hN⟩, _⟩ _ hr
    exact ⟨N, (keepsB_sound (σ := σ) (nm "n") _ (by decide_cbv) s (Or.inl hr)).trans hn, hN⟩
  · refine hdecN (by decide) ?_
    unfold dIteAdd
    refine Inv.costP_ite ?_ (Inv.costP_of_cost (cost_seq (cost_store _ _) (cost_store _ _)))
    refine Inv.CostP.pre (P := HasN512) ?_ (fun _ _ h => h.1)
    refine Inv.costP_seq (R := HasN512) (Inv.costP_of_cost (cost_store _ _))
      (hoare_store fun _ _ ⟨N, hn, hN⟩ _ _ _ _ _ _ _ => ⟨N, hn, hN⟩) ?_
    refine Inv.costP_seq (R := HasN512) (Inv.costP_of_cost (cost_assign _ _ _))
      (hoare_assign fun s _ ⟨N, hn, hN⟩ _ _ _ => fun _ => ⟨N, by rw [TxAl.lk_setVar_ne (by decide)]; exact hn, hN⟩) ?_
    refine Inv.costP_seq (R := fun s => HasN512 s ∧ s.locals.lookup (nm "i") = some (.val (.word 0)))
      (Inv.costP_of_cost (cost_assign _ _ _))
      (hoare_assign fun s _ ⟨N, hn, hN⟩ v hv _ => fun _ => by
        rw [ev_cw] at hv; cases hv
        exact ⟨⟨N, by rw [TxAl.lk_setVar_ne (by decide)]; exact hn, hN⟩, lk_set_self _ _ _⟩) ?_
    refine Inv.costP_seq (R := fun _ => True)
      (while_lt_n_costP dAddBody_cost
        (by have h := stepsB_sound (σ := σ) (nm "i") true dAddBody (by decide_cbv); simpa [stepFun] using h)
        (keepsB_sound (σ := σ) (nm "n") dAddBody (by decide_cbv)))
      (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_store _ _))

/-! ## 3. `bn_divmnu` under `PreBn` (`n ≤ m ≤ 512`) -/

def bnbExactFast : Nat :=
  (max (0 + ((512 * (aPrice2 + 1)) + 0)) 0 +
    (1 + 0 + (0 + ((2 ^ 35 + 9) * (0 + 1) +
      (0 + (0 + (0 + ((2 ^ 35 + 9) * (0 + 1) +
        (0 + (0 + (((513 + 1) * (dPriceFast + 1)) + dmc9B)))))))))))

theorem bnb_costP_fast : Inv.CostP σ guestCtx SmallB bnBody bnbExactFast := by
  unfold bnBody dmBody bnbExactFast
  refine dec_keepB (by decide) (by decide) (dec_keepB (by decide) (by decide) ?_)
  refine Inv.costP_seq (R := SmallB) chunk0_costPB ?_ ?_
  · intro s _ h _ hn
    have h1 := keepsB_sound (σ := σ) (nm "m") dmc0 (by decide_cbv) s (Or.inl hn)
    have h2 := keepsB_sound (σ := σ) (nm "n") dmc0 (by decide_cbv) s (Or.inl hn)
    obtain ⟨M, N, e1, e2, e3, e4⟩ := h
    exact ⟨M, N, h1.trans e1, h2.trans e2, e3, e4⟩
  refine decCall_keepB (by decide) (by decide)
    (calleeCost_of_tbl (B := 0) (Shards.finalState_sound_guest (σ := σ)).1 (by rfl)) ?_
  refine seq_keepB (InitECandidate.Solver.Tight.cost_guest_costAP (p := dmc1) (B := 0) (by decide_cbv)) (by decide_cbv) (by decide_cbv) ?_
  refine seq_keepB dmc2_cost (by decide_cbv) (by decide_cbv) ?_
  refine seq_keepB (InitECandidate.Solver.Tight.cost_guest_costAP (p := dmc3) (B := 0) (by decide_cbv)) (by decide_cbv) (by decide_cbv) ?_
  refine seq_keepB (InitECandidate.Solver.Tight.cost_guest_costAP (p := dmc4) (B := 0) (by decide_cbv)) (by decide_cbv) (by decide_cbv) ?_
  refine seq_keepB (InitECandidate.Solver.Tight.cost_guest_costAP (p := dmc5) (B := 0) (by decide_cbv)) (by decide_cbv) (by decide_cbv) ?_
  refine seq_keepB dmc6_cost (by decide_cbv) (by decide_cbv) ?_
  refine seq_keepB (InitECandidate.Solver.Tight.cost_guest_costAP (p := dmc7) (B := 0) (by decide_cbv)) (by decide_cbv) (by decide_cbv) ?_
  refine dec_keepB (by decide) (by decide) (dec_keepB (by decide) (by decide) ?_)
  refine Inv.costP_seq (R := fun s => HasN512 s ∧ wordOf s (nm "j") ≤ 513)
    (Inv.costP_of_cost (InitECandidate.Solver.Tight.cost_guest_costAP (p := dmc8) (B := 0) (by decide_cbv))) ?_ ?_
  · refine hoare_assign fun s _ h v hv _ => fun _ => ?_
    obtain ⟨w, rfl, hw⟩ := e_mnB s h v hv
    obtain ⟨M, N, -, e2, hNM, hM5⟩ := h
    refine ⟨⟨N, ?_, by omega⟩, ?_⟩
    · rw [TxAl.lk_setVar_ne (by decide)]; exact e2
    · simpa [wordOf, setVarHOLFinite, FUPDATE, HolFiniteMapExact.lookup_update] using hw
  · refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
      (Inv.costP_of_cost dmc9_cost)
    have hstepJ : Steps σ (nm "j") (fun w => w - 1) dBody := by
      have h := stepsB_sound (σ := σ) (nm "j") false dBody steps_j
      simpa [stepFun] using h
    have hkeepN : Keeps σ (nm "n") dBody := keepsB_sound (σ := σ) (nm "n") dBody keeps_n
    have hDstep : ∀ s : PanSemStateFiniteExact 64 σ, InCtx s guestCtx →
        (HasN512 s ∧ wordOf s (nm "j") ≤ 513) →
        (∃ w, ev s dCond = some (.val (.word w)) ∧ w ≠ 0) →
        (evaluateHOLFiniteState s dBody).1 = none ∨ (evaluateHOLFiniteState s dBody).1 = some .continue →
        (HasN512 (evaluateHOLFiniteState s dBody).2 ∧ wordOf (evaluateHOLFiniteState s dBody).2 (nm "j") ≤ 513) ∧
          wordOf (evaluateHOLFiniteState s dBody).2 (nm "j") < wordOf s (nm "j") := by
      intro s _ ⟨⟨N, hn, hN⟩, hj⟩ ⟨w, hw, hne⟩ htr
      obtain ⟨J, hJ, hJpos⟩ := nonzero_lower_zero (nm "j") s ⟨w, hw, hne⟩
      have hJ1 := hstepJ s J hJ htr
      have hN1 := (hkeepN s (by rcases htr with h | h <;> simp [LoopExit, h])).trans hn
      have hJgt : 0 < J.toNat := by
        by_contra h0
        exact hJpos (BitVec.eq_of_toNat_eq (by simp; omega))
      have hJm1 : (J - 1).toNat = J.toNat - 1 := by
        rw [BitVec.toNat_sub_of_le (by rw [BitVec.le_def]; simp; omega)]; simp
      have hjv : wordOf s (nm "j") = J.toNat := by simp [wordOf, hJ]
      have hjv1 : wordOf (evaluateHOLFiniteState s dBody).2 (nm "j") = J.toNat - 1 := by
        unfold wordOf; rw [hJ1]; exact hJm1
      exact ⟨⟨⟨N, hN1, hN⟩, by omega⟩, by omega⟩
    exact Inv.costP_while (I := fun s => HasN512 s ∧ wordOf s (nm "j") ≤ 513)
      (fun s => wordOf s (nm "j")) 513 (fun _ h => h) (fun _ => rfl)
      (Inv.CostP.pre dBody_costP_fast (fun _ _ h => h.1.1))
      (fun s hs ⟨hI, hc⟩ _ hr => (hDstep s hs hI hc hr).1)
      (fun _ _ hI _ => hI.2)
      (fun k s hs ⟨hI, hc, hmu⟩ _ hr => by rw [← hmu]; exact (hDstep s hs hI hc hr).2)

theorem bnb_callee_fast : Inv.CalleeCostP σ guestCtx (nm "bn_divmnu") PreBn bnbExactFast := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, hlen, hbind⟩ := InitECandidate.Solver.MemSafe.lookupCode_gen code_bn hl
  refine Inv.CostP.pre bnb_costP_fast ?_
  rintro s _ ⟨hloc, M, N, hM, hN, hNM, hM5⟩
  have h8 : vs.length = 8 := by rw [← hlen]; rfl
  have hm := (hbind 3 (by decide) (by omega)).1
  have hn := (hbind 5 (by decide) (by omega)).1
  rw [List.getElem?_eq_getElem (by omega)] at hM hN
  simp only [Option.some.injEq] at hM hN
  refine ⟨M, N, ?_, ?_, hNM, hM5⟩
  · rw [hloc]; rw [← hM]; exact hm
  · rw [hloc]; rw [← hN]; exact hn

#eval ("dPriceFast", dPriceFast)
#eval ("bnbExactFast", bnbExactFast)
#print axioms bnb_callee_fast

end InitECandidate.Solver.Divm
