import InitECandidate.Solver.Bnm.Reb
import InitECandidate.Solver.Copy.Tiny
import InitECandidate.Solver.Copy.Tail
import InitECandidate.Solver.Spec.Mpt.Fill.Cost

/-!
# Tight RLP header & short-byte encoding bounds (`RlpSmall`)

* `rlp_be_len(v)`: shifts `v` right by 8 bits per iteration (`≤ 8` iterations), returns `ll ≤ 8`, cost `≤ 9`.
* `rlp_put_be(dst, v, n)`: decrements `i` from `n` to `0`, so when `n ≤ 8` it runs `≤ 8` iterations, cost `≤ 9`.
* `rlp_write_header(dst, base, n)`: unconditional cost `≤ 20` (was `3.44 × 10^10`).
* `rlp_encode_list_header(dst, payload_len)`: unconditional cost `≤ 21` (was `3.44 × 10^10`).
* `rlp_encode_bytes(dst, src, n)` for `n ≤ 4096`: cost `≤ 16410` (was `1.72 × 10^11`).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Bnm.RlpSmall
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe.Helpers

variable {σ : Type}

/-! ## AST code lemmas -/

def beLenLoopBody : ProgHOL 64 :=
  .seq (.assign .local (nm "v") (.shift .lsr (.var .local (nm "v")) (cw 8)))
       (.assign .local (nm "n") (.op .add [.var .local (nm "n"), cw 1]))

def beLenBody : ProgHOL 64 :=
  .dec (nm "n") .one (cw 0)
    (.seq (.while (.cmp .notEqual (.var .local (nm "v")) (cw 0)) beLenLoopBody)
          (.return (.var .local (nm "n"))))

theorem code_beLen : guestCode (nm "rlp_be_len") = some ([(nm "v", .one)], beLenBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_rlp_be_len = (nm "rlp_be_len", [(nm "v", .one)], beLenBody, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 118) (by decide)) ⟨_, rfl⟩ h

def putBeLoopBody : ProgHOL 64 :=
  .seq (.assign .local (nm "i") (.op .sub [.var .local (nm "i"), cw 1]))
    (.seq (.storeByte (.op .add [.var .local (nm "dst"), .var .local (nm "i")]) (.var .local (nm "v")))
          (.assign .local (nm "v") (.shift .lsr (.var .local (nm "v")) (cw 8))))

def putBeBody : ProgHOL 64 :=
  .dec (nm "i") .one (.var .local (nm "n"))
    (.seq (.while (.cmp .lower (cw 0) (.var .local (nm "i"))) putBeLoopBody)
          (.return (cw 0)))

theorem code_putBe : guestCode (nm "rlp_put_be") =
    some ([(nm "dst", .one), (nm "v", .one), (nm "n", .one)], putBeBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_rlp_put_be =
      (nm "rlp_put_be", [(nm "dst", .one), (nm "v", .one), (nm "n", .one)], putBeBody, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 119) (by decide)) ⟨_, rfl⟩ h

def whBody : ProgHOL 64 :=
  .seq (.ite (.cmp .notLower (cw 55) (.var .local (nm "n")))
          (.seq (.storeByte (.var .local (nm "dst"))
                  (.op .add [.var .local (nm "base"), .var .local (nm "n")]))
                (.return (cw 1)))
          .skip)
    (.decCall (nm "ll") .one (nm "rlp_be_len") [.var .local (nm "n")]
      (.seq (.storeByte (.var .local (nm "dst"))
              (.op .add [.var .local (nm "base"), cw 55, .var .local (nm "ll")]))
        (.seq (.call (some (none, none)) (nm "rlp_put_be")
                [.op .add [.var .local (nm "dst"), cw 1], .var .local (nm "n"), .var .local (nm "ll")])
              (.return (.op .add [cw 1, .var .local (nm "ll")])))))

theorem code_wh : guestCode (nm "rlp_write_header") =
    some ([(nm "dst", .one), (nm "base", .one), (nm "n", .one)], whBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_rlp_write_header =
      (nm "rlp_write_header", [(nm "dst", .one), (nm "base", .one), (nm "n", .one)], whBody, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 120) (by decide)) ⟨_, rfl⟩ h

def listHdrBody : ProgHOL 64 :=
  .call none (nm "rlp_write_header")
    [.var .local (nm "dst"), cw 192, .var .local (nm "payload_len")]

theorem code_listHdr : guestCode (nm "rlp_encode_list_header") =
    some ([(nm "dst", .one), (nm "payload_len", .one)], listHdrBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_rlp_encode_list_header =
      (nm "rlp_encode_list_header", [(nm "dst", .one), (nm "payload_len", .one)], listHdrBody, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 124) (by decide)) ⟨_, rfl⟩ h

/-! ## `rlp_be_len`: cost `≤ 9` and return value `≤ 8` -/

def byteLen (w : BitVec 64) : Nat :=
  if w.toNat == 0 then 0
  else if w.toNat < 2 ^ 8 then 1
  else if w.toNat < 2 ^ 16 then 2
  else if w.toNat < 2 ^ 24 then 3
  else if w.toNat < 2 ^ 32 then 4
  else if w.toNat < 2 ^ 40 then 5
  else if w.toNat < 2 ^ 48 then 6
  else if w.toNat < 2 ^ 56 then 7
  else 8

theorem byteLen_le (w : BitVec 64) : byteLen w ≤ 8 := by
  unfold byteLen; split_ifs <;> omega

theorem byteLen_zero : byteLen (BitVec.ofNat 64 0) = 0 := by decide

theorem byteLen_shr8 {w : BitVec 64} (hw : w ≠ BitVec.ofNat 64 0) :
    byteLen (w >>> (8 : Nat)) + 1 = byteLen w := by
  have hne : w.toNat ≠ 0 := by
    intro h0
    apply hw
    apply BitVec.eq_of_toNat_eq
    simpa using h0
  have hlt : w.toNat < 2 ^ 64 := w.isLt
  have hsh : (w >>> (8 : Nat)).toNat = w.toNat / 256 := by
    rw [BitVec.toNat_ushiftRight, Nat.shiftRight_eq_div_pow]
  unfold byteLen
  rw [hsh]
  simp only [beq_iff_eq]
  split_ifs <;> omega

private def beLenInv (s : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ V N : BitVec 64,
    s.locals.lookup (nm "v") = some (.val (.word V)) ∧
    s.locals.lookup (nm "n") = some (.val (.word N)) ∧
    N.toNat + byteLen V ≤ 8

private def beLenMu (s : PanSemStateFiniteExact 64 σ) : Nat :=
  match s.locals.lookup (nm "v") with
  | some (.val (.word V)) => byteLen V
  | _ => 0

private theorem assign_lsr8 (s : PanSemStateFiniteExact 64 σ) {V : BitVec 64}
    (hv : s.locals.lookup (nm "v") = some (.val (.word V))) :
    evaluateHOLFiniteState s (.assign .local (nm "v") (.shift .lsr (.var .local (nm "v")) (cw 8))) =
      (none, setVarHOLFinite (nm "v") (.val (.word (V >>> (8 : Nat)))) s) := by
  rw [evaluateHOLFiniteState_eq_evaluate_def]
  simp [cw, evalHOLExact, hv, wordShiftHOL, isValidValueHOLFinite, lookupKvarHOLFinite,
    setKvarHOLFinite, shapeOfHOLExact, shapeEqHOL, setVarHOLFinite]

private theorem beLenLoopBody_eval (s : PanSemStateFiniteExact 64 σ) {V N : BitVec 64}
    (hv : s.locals.lookup (nm "v") = some (.val (.word V)))
    (hn : s.locals.lookup (nm "n") = some (.val (.word N))) :
    evaluateHOLFiniteState s beLenLoopBody =
      (none, setVarHOLFinite (nm "n") (.val (.word (N + BitVec.ofNat 64 1)))
               (setVarHOLFinite (nm "v") (.val (.word (V >>> (8 : Nat)))) s)) := by
  unfold beLenLoopBody
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq _ _)]
  dsimp only
  rw [assign_lsr8 s hv]
  dsimp only
  set s1 := setVarHOLFinite (nm "v") (.val (.word (V >>> (8 : Nat)))) s
  have hn1 : s1.locals.lookup (nm "n") = some (.val (.word N)) := by
    show (setVarHOLFinite (nm "v") _ s).locals.lookup (nm "n") = _
    rw [lk_set_ne _ _ (by decide)]; exact hn
  rw [evaluateHOLFiniteState_eq_evaluate_def]
  simp [cw, evalHOLExact, evalListHOLExact, hn1, wordOpHOL, wordOp, valueIsWord, valueWord,
    isValidValueHOLFinite, lookupKvarHOLFinite, setKvarHOLFinite, shapeOfHOLExact, shapeEqHOL]

private theorem beLen_cond_true {s : PanSemStateFiniteExact 64 σ} {V : BitVec 64}
    (hv : s.locals.lookup (nm "v") = some (.val (.word V)))
    (hc : CondTrue s (.cmp .notEqual (.var .local (nm "v")) (cw 0))) :
    V ≠ BitVec.ofNat 64 0 := by
  obtain ⟨w, hw, hne⟩ := hc
  obtain ⟨x, y, hx, hy, hxy⟩ := ev_cmp_inv hw
  rw [show ev s (.var .local (nm "v")) = some (.val (.word V)) from hv] at hx
  rw [ev_cw] at hy
  simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hx hy hxy
  subst hx hy
  intro h0
  subst h0
  apply hne
  rw [hxy]
  decide

private theorem beLen_cond_false {s : PanSemStateFiniteExact 64 σ} {V : BitVec 64}
    (hv : s.locals.lookup (nm "v") = some (.val (.word V)))
    (hc : ev s (.cmp .notEqual (.var .local (nm "v")) (cw 0)) = some (.val (.word 0))) :
    V = BitVec.ofNat 64 0 := by
  obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false hc
  rw [show ev s (.var .local (nm "v")) = some (.val (.word V)) from hv] at hx
  rw [ev_cw] at hy
  simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hx hy
  subst hx hy
  by_contra hne
  have : wordCmpHOL .notEqual V (BitVec.ofNat 64 0) = true := by
    simp [wordCmpHOL, hne]
  rw [this] at hxy
  exact absurd hxy (by decide)

theorem rlp_be_len_cost : CalleeCost σ guestCtx (nm "rlp_be_len") 9 := by
  intro vs actual callee rs hl
  obtain ⟨ps, hc⟩ := lookupCode_some hl
  rw [guestCtx_code, code_beLen] at hc
  have hact : actual = beLenBody := (congrArg (fun e => e.2.1) (Option.some.inj hc)).symm
  rw [hact]
  unfold beLenBody
  refine cost_dec (cost_seq ?_ (cost_return _))
  refine Cost.mono (cost_while beLenMu 8 (cost_seq (cost_assign _ _ _) (cost_assign _ _ _))
    (fun s _ _ => by
      unfold beLenMu
      split
      · rename_i V _; exact byteLen_le V
      · exact Nat.zero_le _)
    ?_) (by decide)
  intro s _ hc _ hexit
  obtain ⟨w, hw, hne⟩ := hc
  obtain ⟨x, y, hx, hy, hxy⟩ := ev_cmp_inv hw
  rw [ev_cw] at hy
  simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hy hxy
  subst hy
  have hv : s.locals.lookup (nm "v") = some (.val (.word x)) := hx
  have hVne : x ≠ BitVec.ofNat 64 0 := by
    intro h0; subst h0; apply hne; rw [hxy]; decide
  have hv' : (decClockHOLFinite s).locals.lookup (nm "v") = some (.val (.word x)) := hv
  have hvstep : (evaluateHOLFiniteState (decClockHOLFinite s) beLenLoopBody).2.locals.lookup (nm "v") =
      some (.val (.word (x >>> (8 : Nat)))) := by
    unfold beLenLoopBody at hexit ⊢
    rw [evaluateHOLFiniteState_eq_evaluate_def (decClockHOLFinite s) (.seq _ _)] at hexit ⊢
    dsimp only at hexit ⊢
    rw [assign_lsr8 (decClockHOLFinite s) hv'] at hexit ⊢
    dsimp only at hexit ⊢
    rw [evaluateHOLFiniteState_eq_evaluate_def] at hexit ⊢
    dsimp only at hexit ⊢
    split at hexit
    · rcases hexit with h | h <;> simp at h
    · rename_i v2 hv2
      split at hexit
      · rename_i hsh
        simp only [hv2, hsh, ↓reduceIte, setKvarHOLFinite]
        rw [lk_set_ne _ _ (by decide)]
        exact lk_set_self _ _ _
      · rcases hexit with h | h <;> simp at h
  simp only [beLenMu, hv, hvstep]
  have := byteLen_shr8 hVne
  omega

theorem rlp_be_len_spec :
    FunSpec σ guestCtx (nm "rlp_be_len")
      (fun _ _ r _ => ∀ v, r = .returned v → ∃ w : BitVec 64, v = .val (.word w) ∧ w.toNat ≤ 8) := by
  intro vs body callee rs hl s hs hloc r hr v hrv
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, rfl, hshA, hA⟩ := lookupCode_one code_beLen hl
  have hA' : s.locals.lookup (nm "v") = some A := by rw [hloc]; exact hA
  cases A with
  | rStruct _ => simp [shapeOfHOLExact, shapeEqHOL] at hshA
  | nStruct _ => simp [shapeOfHOLExact, shapeEqHOL] at hshA
  | val vl =>
    cases vl with
    | word V =>
      have hv0 : s.locals.lookup (nm "v") = some (.val (.word V)) := hA'
      have hbody : Hoare σ guestCtx (fun t => t.locals.lookup (nm "v") = some (.val (.word V))) beLenBody
          (fun r _ => ∀ v, r = some (.returned v) → ∃ w : BitVec 64, v = .val (.word w) ∧ w.toNat ≤ 8) := by
        unfold beLenBody
        refine hoare_dec fun t _ hv v0 hv0' _ => ?_
        rw [ev_cw] at hv0'
        cases hv0'
        refine hoare_seq (R := fun r u => r = none ∧ ∃ N : BitVec 64,
            u.locals.lookup (nm "n") = some (.val (.word N)) ∧ N.toNat ≤ 8) ?_
          (fun r _ _ hr _ h => absurd h.1 hr) ?_
        · refine hoare_pre (hoare_while (I := beLenInv) (fun _ h => h) ?_ ?_) ?_
          · intro u _ ⟨⟨Vu, Nu, hVu, hNu, hle⟩, hc⟩ _
            have hVne := beLen_cond_true hVu hc
            have hev := beLenLoopBody_eval u hVu hNu
            have hshr := byteLen_shr8 hVne
            have hNadd : (Nu + BitVec.ofNat 64 1).toNat = Nu.toNat + 1 := by
              rw [BitVec.toNat_add, BitVec.toNat_ofNat]
              have : Nu.toNat < 8 := by omega
              omega
            refine ⟨?_, ?_, ?_, ?_⟩
            · intro _
              rw [hev]
              refine ⟨Vu >>> (8 : Nat), Nu + BitVec.ofNat 64 1, ?_, lk_set_self _ _ _, by omega⟩
              rw [lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
            · intro h; rw [hev] at h; cases h
            · intro h; rw [hev] at h; cases h
            · intro _ h; rw [hev] at h; cases h
          · intro u _ ⟨Vu, Nu, hVu, hNu, hle⟩ hc
            have h0 := beLen_cond_false hVu hc
            subst h0
            rw [byteLen_zero] at hle
            exact ⟨rfl, Nu, hNu, by omega⟩
          · rintro u _ rfl
            refine ⟨V, BitVec.ofNat 64 0, ?_, lk_set_self _ _ _, by simp [byteLen_le V]⟩
            rw [lk_set_ne _ _ (by decide)]; exact hv
        · refine hoare_return fun u _ ⟨_, Nu, hNu, hle⟩ w hw v' hv' => ?_
          rw [show ev u (.var .local (nm "n")) = some (.val (.word Nu)) from hNu] at hw
          cases hw
          cases hv'
          exact ⟨Nu, rfl, hle⟩
      exact hbody s hs hv0 (by rw [hr, hrv]; trivial) v (by rw [hr, hrv])

/-! ## `rlp_put_be`: cost `≤ 9` when `n ≤ 8` -/

private def putBeInv (s : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ I : BitVec 64, s.locals.lookup (nm "i") = some (.val (.word I)) ∧ I.toNat ≤ 8

private def putBeMu (s : PanSemStateFiniteExact 64 σ) : Nat :=
  match s.locals.lookup (nm "i") with
  | some (.val (.word I)) => I.toNat
  | _ => 0

private theorem putBe_cond_true {s : PanSemStateFiniteExact 64 σ} {I : BitVec 64}
    (hi : s.locals.lookup (nm "i") = some (.val (.word I)))
    (hc : CondTrue s (.cmp .lower (cw 0) (.var .local (nm "i")))) :
    0 < I.toNat := by
  obtain ⟨w, hw, hne⟩ := hc
  obtain ⟨x, y, hx, hy, hxy⟩ := ev_cmp_inv hw
  rw [ev_cw] at hx
  rw [show ev s (.var .local (nm "i")) = some (.val (.word I)) from hi] at hy
  simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hx hy hxy
  subst hx hy
  by_contra h0
  have hI0 : I = BitVec.ofNat 64 0 := BitVec.eq_of_toNat_eq (by simp; omega)
  subst hI0
  apply hne
  rw [hxy]
  decide

private theorem putBeLoopBody_step (s : PanSemStateFiniteExact 64 σ) {I : BitVec 64}
    (hi : s.locals.lookup (nm "i") = some (.val (.word I)))
    (hres : (evaluateHOLFiniteState s putBeLoopBody).1 = none ∨
            (evaluateHOLFiniteState s putBeLoopBody).1 = some .continue) :
    (evaluateHOLFiniteState s putBeLoopBody).2.locals.lookup (nm "i") =
      some (.val (.word (I - BitVec.ofNat 64 1))) := by
  unfold putBeLoopBody at hres ⊢
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq _ _)] at hres ⊢
  dsimp only at hres ⊢
  have h1 : evaluateHOLFiniteState s
      (.assign .local (nm "i") (.op .sub [.var .local (nm "i"), cw 1])) =
      (none, setVarHOLFinite (nm "i") (.val (.word (I - BitVec.ofNat 64 1))) s) := by
    rw [evaluateHOLFiniteState_eq_evaluate_def]
    simp [cw, evalHOLExact, evalListHOLExact, hi, wordOpHOL, wordOp, valueIsWord, valueWord,
      isValidValueHOLFinite, lookupKvarHOLFinite, setKvarHOLFinite, shapeOfHOLExact, shapeEqHOL,
      setVarHOLFinite]
  rw [h1] at hres ⊢
  dsimp only at hres ⊢
  set s1 := setVarHOLFinite (nm "i") (.val (.word (I - BitVec.ofNat 64 1))) s
  have hi1 : s1.locals.lookup (nm "i") = some (.val (.word (I - BitVec.ofNat 64 1))) :=
    lk_set_self _ _ _
  rw [evaluateHOLFiniteState_eq_evaluate_def s1 (.seq _ _)] at hres ⊢
  dsimp only at hres ⊢
  cases hst : evaluateHOLFiniteState s1
      (.storeByte (.op .add [.var .local (nm "dst"), .var .local (nm "i")]) (.var .local (nm "v"))) with
  | mk r2 s2 =>
    rw [hst] at hres
    dsimp only at hres ⊢
    cases r2 with
    | some r2v =>
      have hnb : (evaluateHOLFiniteState s1
          (.storeByte (.op .add [.var .local (nm "dst"), .var .local (nm "i")]) (.var .local (nm "v")))).1 ≠
          some .continue := by
        rw [evaluateHOLFiniteState_eq_evaluate_def]
        dsimp only
        split <;> (try split) <;> (try split) <;> simp
      rw [hst] at hnb
      rcases hres with h | h
      · cases h
      · exact absurd h hnb
    | none =>
      simp only at hres ⊢
      have hi2 : s2.locals.lookup (nm "i") = some (.val (.word (I - BitVec.ofNat 64 1))) := by
        have hk := keepsB_sound (σ := σ) (nm "i")
          (.storeByte (.op .add [.var .local (nm "dst"), .var .local (nm "i")]) (.var .local (nm "v")))
          (by decide) s1 (Or.inl (by rw [hst]))
        rw [hst] at hk
        exact hk.trans hi1
      have hk3 := keepsB_sound (σ := σ) (nm "i")
        (.assign .local (nm "v") (.shift .lsr (.var .local (nm "v")) (cw 8)))
        (by decide) s2 (by rcases hres with h | h; exact Or.inl h; exact Or.inr (Or.inl h))
      exact hk3.trans hi2

def PutBePre (vs : List (ValueHOL 64)) (_ : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ N : BitVec 64, vs[2]? = some (.val (.word N)) ∧ N.toNat ≤ 8

theorem rlp_put_be_small : Inv.CalleeCostP σ guestCtx (nm "rlp_put_be") PutBePre 9 := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, C, rfl, -, -, -, -, -, hC⟩ :=
    lookupCode_three code_putBe (by decide) (by decide) (by decide) hl
  intro s hs ⟨hloc, N, hN, hle⟩ hg
  simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hN
  subst hN
  have hn : s.locals.lookup (nm "n") = some (.val (.word N)) := by rw [hloc]; exact hC
  have hbody : Inv.CostP σ guestCtx (fun t => t.locals.lookup (nm "n") = some (.val (.word N))) putBeBody 9 := by
    unfold putBeBody
    refine Inv.costP_dec fun t _ htn v hv _ => ?_
    rw [show ev t (.var .local (nm "n")) = some (.val (.word N)) from htn] at hv
    cases hv
    refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))
    refine Inv.CostP.pre (Inv.costP_while (I := putBeInv) putBeMu 8 (fun _ ⟨I, hI, hle⟩ => ⟨I, hI, hle⟩) (fun _ => rfl)
      (Inv.costP_of_cost (cost_seq (cost_assign _ _ _) (cost_seq (cost_storeByte _ _) (cost_assign _ _ _))))
      ?_ ?_ ?_) ?_
    · intro u _ ⟨⟨I, hI, hIle⟩, hc⟩ _ hr
      have hpos := putBe_cond_true hI hc
      have hstep := putBeLoopBody_step u hI hr
      refine ⟨I - BitVec.ofNat 64 1, hstep, ?_⟩
      have hsub : (I - BitVec.ofNat 64 1).toNat = I.toNat - 1 := by
        rw [BitVec.toNat_sub_of_le (by simp [BitVec.le_def]; omega)]; simp
      omega
    · intro u _ ⟨I, hI, hIle⟩ _
      simp only [putBeMu, hI]; exact hIle
    · intro k u _ ⟨⟨I, hI, hIle⟩, hc, hk⟩ _ hr
      have hpos := putBe_cond_true hI hc
      have hstep := putBeLoopBody_step u hI hr
      unfold putBeLoopBody at hstep
      simp only [putBeMu, hI, hstep] at hk ⊢
      have hsub : (I - BitVec.ofNat 64 1).toNat = I.toNat - 1 := by
        rw [BitVec.toNat_sub_of_le (by simp [BitVec.le_def]; omega)]; simp
      omega
    · rintro u _ rfl
      exact ⟨N, lk_set_self _ _ _, hle⟩
  exact hbody s hs hn hg

/-! ## `rlp_write_header` (`≤ 20`), `rlp_encode_list_header` (`≤ 21`), `rlp_encode_bytes` (`≤ 16410`) -/

theorem rlp_write_header_cost : CalleeCost σ guestCtx (nm "rlp_write_header") 20 := by
  intro vs actual callee rs hl
  obtain ⟨ps, hc⟩ := lookupCode_some hl
  rw [guestCtx_code, code_wh] at hc
  have hact : actual = whBody := (congrArg (fun e => e.2.1) (Option.some.inj hc)).symm
  rw [hact]
  apply Inv.cost_of_costP_true
  unfold whBody
  have hcp : Inv.CostP σ guestCtx (fun _ => True)
      (.seq (.ite (.cmp .notLower (cw 55) (.var .local (nm "n")))
              (.seq (.storeByte (.var .local (nm "dst"))
                      (.op .add [.var .local (nm "base"), .var .local (nm "n")]))
                    (.return (cw 1)))
              .skip)
        (.decCall (nm "ll") .one (nm "rlp_be_len") [.var .local (nm "n")]
          (.seq (.storeByte (.var .local (nm "dst"))
                  (.op .add [.var .local (nm "base"), cw 55, .var .local (nm "ll")]))
            (.seq (.call (some (none, none)) (nm "rlp_put_be")
                    [.op .add [.var .local (nm "dst"), cw 1], .var .local (nm "n"), .var .local (nm "ll")])
                  (.return (.op .add [cw 1, .var .local (nm "ll")]))))))
      (max (0 + 0) 0 + (1 + 9 + (0 + (1 + 9 + 0)))) := by
    refine Inv.costP_seq (R := fun _ => True)
      (Inv.costP_of_cost (cost_ite (cost_seq (cost_storeByte _ _) (cost_return _)) cost_skip))
      (fun _ _ _ _ _ => trivial) ?_
    refine Spec.Mpt.costP_decCall rlp_be_len_cost rlp_be_len_spec ?_
    intro s _ _ vs1 _ callee1 v1 st1 hR _
    have ⟨ll, hll, hle⟩ := hR v1 rfl
    subst hll
    refine Inv.costP_seq (R := fun t => t.locals.lookup (nm "ll") = some (.val (.word ll)))
      (Inv.costP_of_cost (cost_storeByte _ _)) ?_ ?_
    · intro t _ ht _ hr
      have hk := keepsB_sound (σ := σ) (nm "ll")
        (.storeByte (.var .local (nm "dst"))
          (.op .add [.var .local (nm "base"), cw 55, .var .local (nm "ll")])) (by decide) t (Or.inl hr)
      subst ht
      exact hk.trans (lk_set_self _ _ _)
    · refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))
      refine Inv.costP_callD rlp_put_be_small ?_
      intro t _ hll' vs2 hvs2 _
      obtain ⟨a, r1, rfl, -, h2⟩ := evs_cons_inv hvs2
      obtain ⟨b, r2, rfl, -, h3⟩ := evs_cons_inv h2
      obtain ⟨c, r3, rfl, hc3, h4⟩ := evs_cons_inv h3
      rw [evs_nil] at h4; cases h4
      rw [show ev t (.var .local (nm "ll")) = some (.val (.word ll)) from hll'] at hc3
      cases hc3
      exact ⟨ll, rfl, hle⟩
  exact hcp.mono (by decide)

theorem rlp_encode_list_header_cost : CalleeCost σ guestCtx (nm "rlp_encode_list_header") 21 := by
  intro vs actual callee rs hl
  obtain ⟨ps, hc⟩ := lookupCode_some hl
  rw [guestCtx_code, code_listHdr] at hc
  have hact : actual = listHdrBody := (congrArg (fun e => e.2.1) (Option.some.inj hc)).symm
  rw [hact]
  unfold listHdrBody
  exact Cost.mono (cost_call (info := none) (Bh := 0) rlp_write_header_cost (by intro _ _ _ _ h; cases h)) (by decide)

abbrev rebSmallPrice : Nat := 16410

theorem rlp_encode_bytes_small_cost :
    Inv.CalleeCostP σ guestCtx (nm "rlp_encode_bytes") Copy.CopyPre rebSmallPrice := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, C, rfl, -, -, -, -, -, hC⟩ :=
    lookupCode_three code_reb (by decide) (by decide) (by decide) hl
  intro s hs ⟨hloc, N, hN, hle⟩ hg
  simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hN
  subst hN
  have hn : s.locals.lookup (nm "n") = some (.val (.word N)) := by rw [hloc]; exact hC
  have hbody : Inv.CostP σ guestCtx (fun t => t.locals.lookup (nm "n") = some (.val (.word N)))
      rebBody rebSmallPrice := by
    unfold rebBody
    have hcp : Inv.CostP σ guestCtx (fun t => t.locals.lookup (nm "n") = some (.val (.word N)))
        (ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .equal (ExpHOL.var .local (nm "n")) ((cw 1))) (ProgHOL.dec (nm "b") .one (ExpHOL.loadByte (ExpHOL.var .local (nm "src"))) (ProgHOL.ite (ExpHOL.cmp .lower (ExpHOL.var .local (nm "b")) ((cw 128))) (ProgHOL.seq (ProgHOL.storeByte (ExpHOL.var .local (nm "dst")) (ExpHOL.var .local (nm "b"))) (ProgHOL.return ((cw 1)))) (ProgHOL.skip))) (ProgHOL.skip)) (ProgHOL.decCall (nm "h") .one (nm "rlp_write_header") [ExpHOL.var .local (nm "dst"), (cw 128), ExpHOL.var .local (nm "n")] (ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "memcpy") [ExpHOL.op .add [ExpHOL.var .local (nm "dst"), ExpHOL.var .local (nm "h")], ExpHOL.var .local (nm "src"), ExpHOL.var .local (nm "n")]) (ProgHOL.return (ExpHOL.op .add [ExpHOL.var .local (nm "h"), ExpHOL.var .local (nm "n")])))))
        (max (max (0 + 0) 0) 0 + (1 + 20 + (1 + Copy.smallCopy + 0))) := by
      refine Inv.costP_seq (R := fun t => t.locals.lookup (nm "n") = some (.val (.word N)))
        (Inv.costP_of_cost (cost_ite (cost_dec (cost_ite (cost_seq (cost_storeByte _ _) (cost_return _)) cost_skip)) cost_skip))
        ?_ ?_
      · intro t _ htn _ hr
        have hk := keepsB_sound (σ := σ) (nm "n")
          (.ite (.cmp .equal (.var .local (nm "n")) (cw 1))
            (.dec (nm "b") .one (.loadByte (.var .local (nm "src")))
              (.ite (.cmp .lower (.var .local (nm "b")) (cw 128))
                (.seq (.storeByte (.var .local (nm "dst")) (.var .local (nm "b"))) (.return (cw 1)))
                .skip))
            .skip) (by decide) t (Or.inl hr)
        exact hk.trans htn
      · refine Spec.Mpt.costP_decCall rlp_write_header_cost (funSpec_true _) ?_
        intro t _ htn _ _ _ v1 st1 _ _
        refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))
        refine Inv.costP_callD (Copy.memcpy_small guestCtx_code) ?_
        intro u _ hu vs2 hvs2 _
        subst hu
        obtain ⟨a, r1, rfl, -, h2⟩ := evs_cons_inv hvs2
        obtain ⟨b, r2, rfl, -, h3⟩ := evs_cons_inv h2
        obtain ⟨c, r3, rfl, hc3, h4⟩ := evs_cons_inv h3
        rw [evs_nil] at h4; cases h4
        have hun : (setVarHOLFinite (nm "h") v1 { st1 with locals := t.locals }).locals.lookup (nm "n") =
            some (.val (.word N)) := by
          rw [lk_set_ne _ _ (by decide)]; exact htn
        rw [show ev (setVarHOLFinite (nm "h") v1 { st1 with locals := t.locals }) (.var .local (nm "n")) =
            some (.val (.word N)) from hun] at hc3
        cases hc3
        exact ⟨N, rfl, hle⟩
    exact hcp.mono (by decide)
  exact hbody s hs hn hg

abbrev rebTinyPrice : Nat := 41
abbrev rebTiny4096Price : Nat := 676

private theorem rlp_encode_bytes_tiny_aux {M : Nat} (hM : M ≤ 4096) :
    Inv.CalleeCostP σ guestCtx (nm "rlp_encode_bytes") (Copy.Tiny.CopyPreM M)
      (22 + Copy.Tiny.tinyCopy M) := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, C, rfl, -, -, -, -, -, hC⟩ :=
    lookupCode_three code_reb (by decide) (by decide) (by decide) hl
  intro s hs ⟨hloc, N, hN, hle⟩ hg
  simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hN
  subst hN
  have hn : s.locals.lookup (nm "n") = some (.val (.word N)) := by rw [hloc]; exact hC
  have hbody : Inv.CostP σ guestCtx (fun t => t.locals.lookup (nm "n") = some (.val (.word N)))
      rebBody (22 + Copy.Tiny.tinyCopy M) := by
    unfold rebBody
    have hcp : Inv.CostP σ guestCtx (fun t => t.locals.lookup (nm "n") = some (.val (.word N)))
        (ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .equal (ExpHOL.var .local (nm "n")) ((cw 1))) (ProgHOL.dec (nm "b") .one (ExpHOL.loadByte (ExpHOL.var .local (nm "src"))) (ProgHOL.ite (ExpHOL.cmp .lower (ExpHOL.var .local (nm "b")) ((cw 128))) (ProgHOL.seq (ProgHOL.storeByte (ExpHOL.var .local (nm "dst")) (ExpHOL.var .local (nm "b"))) (ProgHOL.return ((cw 1)))) (ProgHOL.skip))) (ProgHOL.skip)) (ProgHOL.decCall (nm "h") .one (nm "rlp_write_header") [ExpHOL.var .local (nm "dst"), (cw 128), ExpHOL.var .local (nm "n")] (ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "memcpy") [ExpHOL.op .add [ExpHOL.var .local (nm "dst"), ExpHOL.var .local (nm "h")], ExpHOL.var .local (nm "src"), ExpHOL.var .local (nm "n")]) (ProgHOL.return (ExpHOL.op .add [ExpHOL.var .local (nm "h"), ExpHOL.var .local (nm "n")])))))
        (max (max (0 + 0) 0) 0 + (1 + 20 + (1 + Copy.Tiny.tinyCopy M + 0))) := by
      refine Inv.costP_seq (R := fun t => t.locals.lookup (nm "n") = some (.val (.word N)))
        (Inv.costP_of_cost (cost_ite (cost_dec (cost_ite (cost_seq (cost_storeByte _ _) (cost_return _)) cost_skip)) cost_skip))
        ?_ ?_
      · intro t _ htn _ hr
        have hk := keepsB_sound (σ := σ) (nm "n")
          (.ite (.cmp .equal (.var .local (nm "n")) (cw 1))
            (.dec (nm "b") .one (.loadByte (.var .local (nm "src")))
              (.ite (.cmp .lower (.var .local (nm "b")) (cw 128))
                (.seq (.storeByte (.var .local (nm "dst")) (.var .local (nm "b"))) (.return (cw 1)))
                .skip))
            .skip) (by decide) t (Or.inl hr)
        exact hk.trans htn
      · refine Spec.Mpt.costP_decCall rlp_write_header_cost (funSpec_true _) ?_
        intro t _ htn _ _ _ v1 st1 _ _
        refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))
        refine Inv.costP_callD (Copy.Tiny.memcpy_tiny (M := M) hM guestCtx_code) ?_
        intro u _ hu vs2 hvs2 _
        subst hu
        obtain ⟨a, r1, rfl, -, h2⟩ := evs_cons_inv hvs2
        obtain ⟨b, r2, rfl, -, h3⟩ := evs_cons_inv h2
        obtain ⟨c, r3, rfl, hc3, h4⟩ := evs_cons_inv h3
        rw [evs_nil] at h4; cases h4
        have hun : (setVarHOLFinite (nm "h") v1 { st1 with locals := t.locals }).locals.lookup (nm "n") =
            some (.val (.word N)) := by
          rw [lk_set_ne _ _ (by decide)]; exact htn
        rw [show ev (setVarHOLFinite (nm "h") v1 { st1 with locals := t.locals }) (.var .local (nm "n")) =
            some (.val (.word N)) from hun] at hc3
        cases hc3
        exact ⟨N, rfl, hle⟩
    exact hcp.mono (by omega)
  exact hbody s hs hn hg

theorem rlp_encode_bytes_tiny_cost :
    Inv.CalleeCostP σ guestCtx (nm "rlp_encode_bytes") (Copy.Tiny.CopyPreM 32) rebTinyPrice := by
  simpa [rebTinyPrice, Copy.Tiny.tinyCopy] using
    (rlp_encode_bytes_tiny_aux (σ := σ) (M := 32) (by decide))

theorem rlp_encode_bytes_tiny4096_cost :
    Inv.CalleeCostP σ guestCtx (nm "rlp_encode_bytes") Copy.CopyPre rebTiny4096Price := by
  change Inv.CalleeCostP σ guestCtx (nm "rlp_encode_bytes") (Copy.Tiny.CopyPreM 4096) rebTiny4096Price
  simpa [rebTiny4096Price, Copy.Tiny.tinyCopy] using
    (rlp_encode_bytes_tiny_aux (σ := σ) (M := 4096) (by decide))


/-- Unconditional `rlp_encode_bytes`: header plus the generic tight `memcpy` bound. -/
abbrev rebFastPrice : Nat := 1 + 20 + (1 + CopyS.copyPriceT)

theorem rebFastPrice_eq : rebFastPrice = 9663676451 := by decide

theorem rlp_encode_bytes_fast_cost : CalleeCost σ guestCtx (nm "rlp_encode_bytes") rebFastPrice := by
  intro vs actual callee rs hl
  obtain ⟨ps, hc⟩ := lookupCode_some hl
  rw [guestCtx_code, code_reb] at hc
  have hact : actual = rebBody := (congrArg (fun e => e.2.1) (Option.some.inj hc)).symm
  rw [hact]
  apply Inv.cost_of_costP_true
  unfold rebBody
  have hcp : Inv.CostP σ guestCtx (fun _ => True)
      (ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .equal (ExpHOL.var .local (nm "n")) ((cw 1))) (ProgHOL.dec (nm "b") .one (ExpHOL.loadByte (ExpHOL.var .local (nm "src"))) (ProgHOL.ite (ExpHOL.cmp .lower (ExpHOL.var .local (nm "b")) ((cw 128))) (ProgHOL.seq (ProgHOL.storeByte (ExpHOL.var .local (nm "dst")) (ExpHOL.var .local (nm "b"))) (ProgHOL.return ((cw 1)))) (ProgHOL.skip))) (ProgHOL.skip)) (ProgHOL.decCall (nm "h") .one (nm "rlp_write_header") [ExpHOL.var .local (nm "dst"), (cw 128), ExpHOL.var .local (nm "n")] (ProgHOL.seq (ProgHOL.call (some (none, none)) (nm "memcpy") [ExpHOL.op .add [ExpHOL.var .local (nm "dst"), ExpHOL.var .local (nm "h")], ExpHOL.var .local (nm "src"), ExpHOL.var .local (nm "n")]) (ProgHOL.return (ExpHOL.op .add [ExpHOL.var .local (nm "h"), ExpHOL.var .local (nm "n")])))))
      (max (max (0 + 0) 0) 0 + (1 + 20 + (1 + CopyS.copyPriceT + 0))) := by
    refine Inv.costP_seq (R := fun _ => True)
      (Inv.costP_of_cost (cost_ite (cost_dec (cost_ite (cost_seq (cost_storeByte _ _) (cost_return _)) cost_skip)) cost_skip))
      (fun _ _ _ _ _ => trivial) ?_
    refine Spec.Mpt.costP_decCall rlp_write_header_cost (funSpec_true _) ?_
    intro t _ _ _ _ _ v1 st1 _ _
    refine Inv.costP_seq (R := fun _ => True)
      (Inv.costP_of_cost (cost_call (Bh := 0) CopyS.memcpy_costT (by intro _ _ _ _ h; cases h)))
      (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))
  exact hcp.mono (by decide)

#print axioms rlp_encode_bytes_fast_cost
#print axioms rlp_be_len_cost
#print axioms rlp_be_len_spec
#print axioms rlp_put_be_small
#print axioms rlp_write_header_cost
#print axioms rlp_encode_list_header_cost
#print axioms rlp_encode_bytes_small_cost
#print axioms rlp_encode_bytes_tiny_cost
#print axioms rlp_encode_bytes_tiny4096_cost

end InitECandidate.Solver.Bnm.RlpSmall
