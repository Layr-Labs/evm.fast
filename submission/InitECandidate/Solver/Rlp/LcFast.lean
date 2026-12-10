import InitECandidate.Solver.Rlp.HdrFast

/-!
# Weighted amortized RLP validation and zero-slack `rlp_list_count` (`LcFast`)

1. **Weighted potential on `_rlp_validate_items_body`**:
   - Pop / finish iterations (`pos == end`) cost `0` ticks (`+1` loop tick = `1`) and drop `depth + [go ≠ 0]` by `1` while keeping `cnt` unchanged.
   - Item iterations (`pos != end`) cost at most `Bh + Ba + 2 = 19` ticks (`+1` loop tick = `20`) and drop `cnt` by `≥ 1` while increasing `depth` by `≤ 1`.
   - With weighted potential `Φ_w = 21 * cnt + depth + [go ≠ 0]`, every continuing iteration satisfies `Φ_w' + (B_step + 1) ≤ Φ_w`.
   - On a returning run (`r = some (.returned v)`), no early-exit exception occurs, so `_rlp_validate_items_body` costs at most `21 * cnt + 1`; on a non-returning run, at most `21 * cnt + 21`.

2. **Result-split `rlp_validate_items`, `rlp_item_total`, and `rlp_list_count`**:
   - On a returning run of `rlp_item_total(P, L)` with `g = cnt P (min T L)`: cost `≤ 21 * g` (exact at `g = 1`).
   - On a non-returning run of `rlp_item_total(P, L)`: cost `≤ 21 * g + 20`.
   - Therefore every continuing iteration of `rlp_list_count` costs `≤ 21 * g + 2 ≤ 23 * g` (zero constant `B0`!), while the single final exiting iteration costs `≤ 23 * g + 22`.
   - Total `rlp_list_count(P, L)` under `L ≤ Hspan`: **`23 * Hspan + 22 = 5,788,139,542`** (down from `63 * Hspan + 24 = 15,854,469,144`, a **`2.74×` drop**!).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Rlp.LcFast
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Rlp

variable {σ : Type}

/-! ## 1. No-break lemmas and split-result weighted loop rule -/

def isNoneRes : Option (PanSemResultExact 64) → Bool
  | none => true
  | _ => false

def isContRes : Option (PanSemResultExact 64) → Bool
  | none => true
  | some .continue => true
  | _ => false

def isRet : Option (PanSemResultExact 64) → Bool
  | some (.returned _) => true
  | _ => false

private theorem nb_dec {x : MlS} {sh : ShapeHOL} {e : ExpHOL 64} {b : ProgHOL 64}
    (hb : InitECandidate.Solver.Copy.NoBrk (σ := σ) b) :
    InitECandidate.Solver.Copy.NoBrk (σ := σ) (.dec x sh e b) := by
  intro s; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
  split
  · simp
  · split
    · exact hb _
    · simp

private theorem nb_decCall {rn : MlS} {sh : ShapeHOL} {f : MlS} {args : List (ExpHOL 64)} {b : ProgHOL 64}
    (hb : InitECandidate.Solver.Copy.NoBrk (σ := σ) b) :
    InitECandidate.Solver.Copy.NoBrk (σ := σ) (.decCall rn sh f args b) := by
  intro s; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
  split
  · simp
  · split
    · simp
    · split
      · simp
      · cases (evaluateHOLFiniteState (callEntryStateHOLFinite s _) _).1 with
        | none => simp
        | some r =>
          cases r with
          | returned _ =>
            dsimp only
            split
            · exact hb _
            · simp
          | _ => simp

private theorem nb_ite {c : ExpHOL 64} {a b : ProgHOL 64}
    (ha : InitECandidate.Solver.Copy.NoBrk (σ := σ) a)
    (hb : InitECandidate.Solver.Copy.NoBrk (σ := σ) b) :
    InitECandidate.Solver.Copy.NoBrk (σ := σ) (.ite c a b) := by
  intro s; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
  split
  · split
    · exact hb _
    · exact ha _
  · simp

private theorem nb_store {a e : ExpHOL 64} :
    InitECandidate.Solver.Copy.NoBrk (σ := σ) (.store a e) := by
  intro s; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
  split <;> (try split) <;> (try split) <;> simp

theorem rvLoopBody_noBrk :
    ∀ s : PanSemStateFiniteExact 64 σ, (evaluateHOLFiniteState s rvLoopBody).1 ≠ some .break := by
  open InitECandidate.Solver.Copy in
  unfold rvLoopBody rvPop rvItem rvPush
  exact nb_ite
    (nb_ite (nb_assign _ _) (nb_seq (nb_assign _ _) (nb_seq (nb_assign _ _) (nb_assign _ _))))
    (nb_decCall (nb_dec (nb_dec (nb_ite
      (nb_decCall (nb_seq nb_store (nb_seq nb_store (nb_seq nb_store
        (nb_seq (nb_assign _ _) (nb_seq (nb_assign _ _) (nb_assign _ _)))))))
      (nb_assign _ _)))))

theorem countLoopBody_noBrk :
    ∀ s : PanSemStateFiniteExact 64 σ, (evaluateHOLFiniteState s countLoopBody).1 ≠ some .break := by
  open InitECandidate.Solver.Copy in
  unfold countLoopBody
  exact nb_decCall (nb_seq (nb_assign _ _) (nb_assign _ _))

/-- Split-result weighted while-loop rule: normal loop exit (`isNoneRes = true`) costs `≤ Φ s`,
while early exit (`isNoneRes = false`, e.g. exception) costs `≤ Φ s + E + 1`. -/
theorem costP_while_weighted_aux {X : Ctx 64} {I : PanSemStateFiniteExact 64 σ → Prop}
    {c : ExpHOL 64} {body : ProgHOL 64}
    (Φ : PanSemStateFiniteExact 64 σ → Nat) (E : Nat)
    (hnb : ∀ s : PanSemStateFiniteExact 64 σ, (evaluateHOLFiniteState s body).1 ≠ some .break)
    (hclk : ∀ s, I s → I (decClockHOLFinite s)) (hΦclk : ∀ s, Φ (decClockHOLFinite s) = Φ s)
    (hstep : ∀ s, InCtx s X → I s → CondTrue s c → ∃ B_step, B_step ≤ E ∧
      Inv.CostP σ X (fun t => t = s) body B_step ∧
      Hoare σ X (fun t => t = s) body (fun r t => r = none ∨ r = some .continue →
        I t ∧ Φ t + (B_step + 1) ≤ Φ s)) :
    ∀ n (s : PanSemStateFiniteExact 64 σ), InCtx s X → I s → Φ s < n →
      Good (evaluateHOLFiniteState s (.while c body)).1 →
      s.clock ≤ (evaluateHOLFiniteState s (.while c body)).2.clock +
        (if isNoneRes (evaluateHOLFiniteState s (.while c body)).1 then Φ s else Φ s + E + 1) := by
  suffices hmain : ∀ n (s : PanSemStateFiniteExact 64 σ) r t,
      evaluateHOLFiniteState s (.while c body) = (r, t) →
      InCtx s X → I s → Φ s < n → Good r →
      s.clock ≤ t.clock + (if isNoneRes r then Φ s else Φ s + E + 1) by
    intro n s hs hi hΦ hg
    exact hmain n s _ _ rfl hs hi hΦ hg
  intro n
  induction n with
  | zero => intro s _ _ _ _ _ h; omega
  | succ n ih =>
    intro s r t hev hs hi hΦ hto
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.while c body)] at hev
    dsimp only at hev
    split at hev
    · rename_i w hw
      split at hev
      · rename_i hne
        have hcond : CondTrue s c := ⟨w, hw, hne⟩
        split at hev
        · simp only [Prod.mk.injEq] at hev; obtain ⟨rfl, rfl⟩ := hev; exact absurd rfl hto.1
        · rename_i hclock
          have hdecs : InCtx (decClockHOLFinite s) X := hs
          have hcl : (decClockHOLFinite s).clock + 1 = s.clock := by
            simp [decClockHOLFinite]; omega
          obtain ⟨B_step, hBE, hcost, hhoare⟩ := hstep (decClockHOLFinite s) hdecs (hclk s hi)
            (Inv.condTrue_decClock.mpr hcond)
          rw [hΦclk] at hhoare
          have hctx := inCtx_eval hdecs body
          cases ho : (evaluateHOLFiniteState (decClockHOLFinite s) body).1 with
          | none =>
            change (match (evaluateHOLFiniteState (decClockHOLFinite s) body).1 with | _ => _) = (r, t) at hev
            rw [ho] at hev; dsimp only at hev
            have b1 := hcost _ hdecs rfl (by rw [ho]; simp [Good])
            have hp := hhoare _ hdecs rfl (by rw [ho]; trivial)
            rw [ho] at hp
            obtain ⟨hI', hle⟩ := hp (Or.inl rfl)
            have r1 := ih _ r t hev hctx hI' (by omega) hto
            cases hr : isNoneRes r <;> simp only [hr, Bool.false_eq_true, ↓reduceIte] at r1 ⊢ <;> omega
          | some r' =>
            change (match (evaluateHOLFiniteState (decClockHOLFinite s) body).1 with | _ => _) = (r, t) at hev
            rw [ho] at hev
            cases r' with
            | «continue» =>
              dsimp only at hev
              have b1 := hcost _ hdecs rfl (by rw [ho]; simp [Good])
              have hp := hhoare _ hdecs rfl (by rw [ho]; trivial)
              rw [ho] at hp
              obtain ⟨hI', hle⟩ := hp (Or.inr rfl)
              have r1 := ih _ r t hev hctx hI' (by omega) hto
              cases hr : isNoneRes r <;> simp only [hr, Bool.false_eq_true, ↓reduceIte] at r1 ⊢ <;> omega
            | «break» =>
              exact absurd ho (hnb _)
            | _ =>
              dsimp only at hev
              simp only [Prod.mk.injEq] at hev; obtain ⟨rfl, rfl⟩ := hev
              have b1 := hcost _ hdecs rfl (by rw [ho]; exact hto)
              dsimp only [isNoneRes]; simp only [Bool.false_eq_true, ↓reduceIte]
              omega
      · simp only [Prod.mk.injEq] at hev; obtain ⟨rfl, rfl⟩ := hev
        dsimp only [isNoneRes]; simp only [↓reduceIte]; omega
    · simp only [Prod.mk.injEq] at hev; obtain ⟨rfl, rfl⟩ := hev
      dsimp only [isNoneRes]; simp only [Bool.false_eq_true, ↓reduceIte]; omega

/-! ## 2. Weighted potential on `_rlp_validate_items_body` -/

def rvW (Bh Ba : Nat) : Nat := Bh + Ba + 4

noncomputable def gmuW (W : Nat) (D : BitVec 64 → Prop) (P : BitVec 64) (Ln : Nat)
    (Pos Go : BitVec 64) (es : List (BitVec 64)) : Nat :=
  (if Go = 0 then 0 else 1) + W * cnt D Pos (Ln - off P Pos) + es.length

noncomputable def rvMuW (W : Nat) (D : BitVec 64 → Prop) (P : BitVec 64) (Ln : Nat)
    (s : PanSemStateFiniteExact 64 σ) : Nat :=
  (if wl s (nm "go") = 0 then 0 else 1) +
    W * cnt D (wl s (nm "pos")) (Ln - off P (wl s (nm "pos"))) +
    chainLen s.memory (wl s (nm "top")) (2 ^ 64)

theorem rvMuW_eq {W : Nat} {D : BitVec 64 → Prop} {P : BitVec 64} {Ln : Nat} (hLn : Ln ≤ 2 ^ 64)
    {s : PanSemStateFiniteExact 64 σ} {Pos End Top Go : BitVec 64} {es : List (BitVec 64)}
    (h : RvSt D P Ln s Pos End Top Go es) : rvMuW W D P Ln s = gmuW W D P Ln Pos Go es := by
  obtain ⟨⟨h1, _, h3, h4⟩, ⟨SP, F, hch, _⟩, _, hcnt⟩ := h
  have hle : es.length ≤ 2 ^ 64 := by
    have := cnt_le_n D P Ln; omega
  unfold rvMuW gmuW
  rw [wl_of h1, wl_of h3, wl_of h4, rchain_len es Top End _ hch hle]

/-- When `pos == end`, `rvLoopBody` costs `0` ticks. -/
private theorem rvLoopBody_cost_eq {X : Ctx 64} {Pos End : BitVec 64} (hPE : Pos = End) :
    Inv.CostP σ X (fun s => s.locals.lookup (nm "pos") = some (.val (.word Pos)) ∧
        s.locals.lookup (nm "end") = some (.val (.word End))) rvLoopBody 0 := by
  subst hPE
  intro s hs ⟨hp, he⟩ hg
  revert hg
  unfold rvLoopBody
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.ite _ _ _)]
  dsimp only
  have hcmp : ev s (.cmp .equal (lv (nm "pos")) (lv (nm "end"))) = some (.val (.word 1)) := by
    rw [ev_cmp (ev_lw hp) (ev_lw he)]
    simp [wordCmpHOL]
  rw [show @evalHOLExact 64 σ _ s.toExact (fun a => Classical.propDecidable (s.memaddrs a))
      (.cmp .equal (lv (nm "pos")) (lv (nm "end"))) = some (.val (.word 1)) from hcmp]
  simp only [show (1 : BitVec 64) ≠ 0 by decide, ↓reduceIte]
  intro hg
  have hc : Cost σ X (.ite (.cmp .equal (lv (nm "top")) (cw 0))
      (.assign .local (nm "go") (cw 0)) rvPop) 0 := by
    unfold rvPop
    exact (cost_ite (cost_assign _ _ _) (cost_seq (cost_assign _ _ _)
      (cost_seq (cost_assign _ _ _) (cost_assign _ _ _)))).mono (by omega)
  exact (hc s hs hg).1

/-- When `pos == end`, the `then` branch preserves `pos = Pos` (for both `go = 0` and `rvPop`). -/
private theorem rv_eq_keeps_pos {X : Ctx 64} {D : BitVec 64 → Prop} {P : BitVec 64} {Ln : Nat}
    {Pos End Top Go : BitVec 64} {es : List (BitVec 64)} :
    Hoare σ X (fun s => RvSt D P Ln s Pos End Top Go es ∧ Pos = End) rvLoopBody
      (fun r t => r = none ∨ r = some .continue → t.locals.lookup (nm "pos") = some (.val (.word Pos))) := by
  unfold rvLoopBody
  refine hoare_ite ?_ ?_
  · refine hoare_ite ?_ ?_
    · refine hoare_assign fun s _ ⟨⟨⟨⟨⟨l1, _⟩, _⟩, _⟩, _⟩, _⟩ _ _ _ _ => ?_
      rw [lk_set_ne _ _ (by decide)]; exact l1
    · intro s hs ⟨⟨⟨⟨⟨l1, l2, l3, l4⟩, ⟨SP, F, hch, hg⟩, hoff, hcnt⟩, hPE⟩, _⟩, hT0⟩ ht hr
      have hTop : Top ≠ 0 := by
        obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false hT0
        rw [ev_lw l3] at hx; rw [ev_cw] at hy; cases hx; cases hy
        exact equal_false hxy
      cases es with
      | nil => exact absurd hch.1 hTop
      | cons e' es' =>
        have hpop : Hoare σ X (fun u => u = s) rvPop
            (fun r t => r = none → t.locals.lookup (nm "pos") = some (.val (.word Pos))) := by
          unfold rvPop
          refine hoare_seq (R := fun r u => r = none ∧ u.locals.lookup (nm "pos") = some (.val (.word Pos))) ?_
            (fun _ _ _ hr _ h => absurd h.1 hr) ?_
          · refine hoare_assign fun u _ hu v hv _ => ⟨rfl, ?_⟩
            subst hu
            rw [ev_ld_inv l3 hv, BitVec.add_zero, hch.2.1, ← hPE]
            exact lk_set_self _ _ _
          · refine hoare_seq (R := fun r u => r = none ∧ u.locals.lookup (nm "pos") = some (.val (.word Pos))) ?_
              (fun _ _ _ hr _ h => absurd h.1 hr) ?_
            · refine hoare_assign fun u _ ⟨_, hp⟩ _ _ _ => ⟨rfl, ?_⟩
              rw [lk_set_ne _ _ (by decide)]; exact hp
            · refine hoare_assign fun u _ ⟨_, hp⟩ _ _ _ _ => ?_
              rw [lk_set_ne _ _ (by decide)]; exact hp
        have hres := hpop s hs rfl ht
        rcases hr with h | h
        · exact hres h
        · exfalso
          have : (evaluateHOLFiniteState s rvPop).1 ≠ some .continue := by
            unfold rvPop
            exact noContB_sound _ (by decide_cbv) s
          exact this h
  · intro s _ ⟨⟨⟨⟨l1, l2, _⟩, _⟩, hPE⟩, hne⟩ _ _
    exfalso
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false hne
    rw [ev_lw l1] at hx; rw [ev_lw l2] at hy; cases hx; cases hy
    exact equal_false hxy hPE

/-- When `pos ≠ end`, `rvItem` keeps `go`, lowers `cnt` by at least 1, and raises `chainLen` by at most 1. -/
private theorem rv_item_delta {X : Ctx 64} (hC : X.code.lookup = guestCode) {P : BitVec 64} {Ln : Nat}
    (hLn : Ln ≤ 2 ^ 64) {Pos End Top Go : BitVec 64} {es : List (BitVec 64)} :
    Hoare σ X (fun s => RvSt X.memaddrs P Ln s Pos End Top Go es ∧ Pos ≠ End) rvItem
      (fun r t => r = none ∨ r = some .continue →
        t.locals.lookup (nm "go") = some (.val (.word Go)) ∧
        cnt X.memaddrs (wl t (nm "pos")) (Ln - off P (wl t (nm "pos"))) + 1 ≤
          cnt X.memaddrs Pos (Ln - off P Pos) ∧
        chainLen t.memory (wl t (nm "top")) (2 ^ 64) ≤ es.length + 1) := by
  refine hoare_decCallS (funSpec_hdr hC) ?_
  intro s _ ⟨⟨hl, hc⟩, hne⟩ vs hvs callee v st hR _ _
  have hvs' : vs = [.val (.word Pos), .val (.word (End - Pos))] := by
    rw [evs_cons (ev_lw hl.1) (evs_cons (ev_sub2 (ev_lw hl.2.1) (ev_lw hl.1)) evs_nil)] at hvs
    exact (Option.some.inj hvs).symm
  subst hvs'
  obtain ⟨hret, hmem, hsp, hfp⟩ := hR
  obtain ⟨P', L', heq, ⟨a, b, c, rfl, hab1, hab2, hca⟩, hhit⟩ := hret _ rfl
  simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at heq
  obtain ⟨rfl, rfl⟩ := heq
  have hoff := hc.2.1
  rw [sub_toNat_off hoff] at hab2
  have hle : off P Pos + (a.toNat + b.toNat) ≤ off P End := by omega
  have hResRest : ∀ (n : MlS) (o : Option (ValueHOL 64)), n ≠ nm "pos" → n ≠ nm "top" → n ≠ nm "go" →
      ∀ (r : Option (PanSemResultExact 64)) (t : PanSemStateFiniteExact 64 σ),
      (r = none ∨ r = some .continue →
        t.locals.lookup (nm "go") = some (.val (.word Go)) ∧
        cnt X.memaddrs (wl t (nm "pos")) (Ln - off P (wl t (nm "pos"))) + 1 ≤
          cnt X.memaddrs Pos (Ln - off P Pos) ∧
        chainLen t.memory (wl t (nm "top")) (2 ^ 64) ≤ es.length + 1) →
      (r = none ∨ r = some .continue →
        ({ t with locals := t.locals.resVarEq (n, o) }).locals.lookup (nm "go") = some (.val (.word Go)) ∧
        cnt X.memaddrs (wl { t with locals := t.locals.resVarEq (n, o) } (nm "pos"))
            (Ln - off P (wl { t with locals := t.locals.resVarEq (n, o) } (nm "pos"))) + 1 ≤
          cnt X.memaddrs Pos (Ln - off P Pos) ∧
        chainLen ({ t with locals := t.locals.resVarEq (n, o) }).memory
            (wl { t with locals := t.locals.resVarEq (n, o) } (nm "top")) (2 ^ 64) ≤ es.length + 1) := by
    intro n o h1 h2 h3 r t h hr
    obtain ⟨g1, g2, g3⟩ := h hr
    have ep : wl { t with locals := t.locals.resVarEq (n, o) } (nm "pos") = wl t (nm "pos") := by
      unfold wl; simp only [lookup_resVarEq_ne _ _ h1]
    have et : wl { t with locals := t.locals.resVarEq (n, o) } (nm "top") = wl t (nm "top") := by
      unfold wl; simp only [lookup_resVarEq_ne _ _ h2]
    refine ⟨?_, by rw [ep]; exact g2, by rw [et]; exact g3⟩
    show (t.locals.resVarEq _).lookup _ = _; rw [lookup_resVarEq_ne _ _ h3]; exact g1
  refine hoare_post ?_ (fun r t _ _ h => hResRest (nm "h") _ (by decide) (by decide) (by decide) r t h)
  have hfi : ∀ (u : PanSemStateFiniteExact 64 σ) (i : Nat),
      u.locals.lookup (nm "h") = some (.rStruct [.val (.word a), .val (.word b), .val (.word c)]) →
      ev u (.rfield i (lv (nm "h"))) =
        ([.val (.word a), .val (.word b), .val (.word c)] : List (ValueHOL 64))[i]? :=
    fun u i hh => ev_rfield (by rw [ev_lv]; exact hh) i
  refine hoare_pre (P := fun u => Locs u Pos End Top Go ∧
      u.locals.lookup (nm "h") = some (.rStruct [.val (.word a), .val (.word b), .val (.word c)]) ∧
      u.memory = s.memory ∧ u.globals.lookup spN = s.globals.lookup spN ∧
      u.globals.lookup fpN = s.globals.lookup fpN) ?_ ?_
  · refine hoare_dec fun u _ ⟨hl', hh', hm', hsp', hfp'⟩ v' hv' _ => ?_
    rw [ev_add2 (ev_lw hl'.1) (hfi u 0 hh')] at hv'; cases hv'
    refine hoare_post ?_ (fun r t _ _ h => hResRest (nm "payload") _ (by decide) (by decide) (by decide) r t h)
    refine hoare_pre (P := fun u => Locs u Pos End Top Go ∧
        u.locals.lookup (nm "h") = some (.rStruct [.val (.word a), .val (.word b), .val (.word c)]) ∧
        u.locals.lookup (nm "payload") = some (.val (.word (Pos + a))) ∧
        u.memory = s.memory ∧ u.globals.lookup spN = s.globals.lookup spN ∧
        u.globals.lookup fpN = s.globals.lookup fpN) ?_ ?_
    · refine hoare_dec fun u _ ⟨hl', hh', hpl', hm', hsp', hfp'⟩ v' hv' _ => ?_
      rw [ev_add2 (ev_lw hpl') (hfi u 1 hh')] at hv'; cases hv'
      refine hoare_post ?_ (fun r t _ _ h => hResRest (nm "after") _ (by decide) (by decide) (by decide) r t h)
      have hcv : ∀ (u : PanSemStateFiniteExact 64 σ),
          u.locals.lookup (nm "h") = some (.rStruct [.val (.word a), .val (.word b), .val (.word c)]) →
          ev u (.cmp .notEqual (.rfield 2 (lv (nm "h"))) (cw 0)) =
            some (.val (.word (if wordCmpHOL .notEqual c (BitVec.ofNat 64 0) then 1 else 0))) :=
        fun u hh => ev_cmp (hfi u 2 hh) (ev_cw _ 0)
      refine hoare_pre (P := fun u => Locs u Pos End Top Go ∧
          u.locals.lookup (nm "h") = some (.rStruct [.val (.word a), .val (.word b), .val (.word c)]) ∧
          u.locals.lookup (nm "payload") = some (.val (.word (Pos + a))) ∧
          u.locals.lookup (nm "after") = some (.val (.word (Pos + a + b))) ∧
          u.memory = s.memory ∧ u.globals.lookup spN = s.globals.lookup spN ∧
          u.globals.lookup fpN = s.globals.lookup fpN) ?_ ?_
      · by_cases hc0 : c = 0
        · subst hc0
          refine hoare_ite ?_ ?_
          · intro w _ ⟨⟨_, hh', _⟩, x, hx, hx0⟩ _
            rw [hcv w hh'] at hx; simp [wordCmpHOL] at hx; exact absurd hx.symm hx0
          · refine hoare_assign fun w _ ⟨⟨⟨l1, l2, l3, l4⟩, _, _, haf, hm', _, _⟩, _⟩ v' hv' _ _ => ?_
            rw [ev_lw haf] at hv'; cases hv'
            have hstep := core_adv hc hhit hab1 hle
            have hPos' : Pos + a + b = Pos + BitVec.ofNat 64 (a.toNat + b.toNat) := by
              rw [ofNat_toNat_add, BitVec.add_assoc]
            have hoff' : off P (Pos + a + b) = off P Pos + (a.toNat + b.toNat) := by
              rw [hPos', off_add _ (by have := off_lt P End; rw [BitVec.toNat_ofNat,
                Nat.mod_eq_of_lt (by have := a.isLt; have := b.isLt; omega)]; omega)]
              rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by have := off_lt P End; omega)]
            obtain ⟨⟨SP, F, hch, _⟩, _, hcnt⟩ := hc
            have hlen : es.length ≤ 2 ^ 64 := by have := cnt_le_n X.memaddrs P Ln; omega
            have htop' : (setVarHOLFinite (nm "pos") (.val (.word (Pos + a + b))) w).locals.lookup (nm "top") =
                some (.val (.word Top)) := by rw [lk_set_ne _ _ (by decide)]; exact l3
            refine ⟨by rw [lk_set_ne _ _ (by decide)]; exact l4, ?_, ?_⟩
            · rw [wl_of (lk_set_self _ _ _), hoff', hPos']; exact hstep
            · rw [wl_of htop']; show chainLen w.memory Top (2 ^ 64) ≤ _
              rw [hm', rchain_len es Top End _ hch hlen]; omega
        · refine hoare_ite ?_ ?_
          · refine hoare_pre (P := fun u => Locs u Pos End Top Go ∧
                u.locals.lookup (nm "payload") = some (.val (.word (Pos + a))) ∧
                u.locals.lookup (nm "after") = some (.val (.word (Pos + a + b))) ∧
                u.memory = s.memory ∧ u.globals.lookup spN = s.globals.lookup spN ∧
                u.globals.lookup fpN = s.globals.lookup fpN) ?_
              (fun w _ ⟨⟨hl', _, hpl', haf', hm', hsp', hfp'⟩, _⟩ => ⟨hl', hpl', haf', hm', hsp', hfp'⟩)
            refine hoare_decCallS (funSpec_scratch_alloc hC) ?_
            intro u _ ⟨hl', hpl', haf', hm', hsp', hfp'⟩ vs1 hvs1 callee1 v1 st1 hR1 _ _
            have hvs1' : vs1 = [.val (.word (BitVec.ofNat 64 24))] := by
              rw [evs_cons (ev_cw _ 24) evs_nil] at hvs1; exact (Option.some.inj hvs1).symm
            subst hvs1'
            obtain ⟨N, P0, F0, Q, hN, hP0, hF0, rfl, hsp1, hfp1, hmem1, h1, h2, h3⟩ := hR1 _ rfl
            simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hN
            subst hN
            have hP0' : s.globals.lookup spN = some (.val (.word P0)) := by rw [← hsp']; exact hP0
            have hF0' : s.globals.lookup fpN = some (.val (.word F0)) := by rw [← hfp']; exact hF0
            have ha1 := hca hc0
            have hstep := core_adv hc hhit ha1 (by omega)
            rw [ofNat_toNat'] at hstep
            have hoffa : off P (Pos + a) = off P Pos + a.toNat :=
              off_add _ (by have := off_lt P End; omega)
            obtain ⟨es', hcore', _⟩ := core_push hc hhit ha1 hle hP0' hF0' h1 h2 h3
            have hcl_push : chainLen (pushMem s.memory Q (Pos + a + b) End Top) Q (2 ^ 64) ≤ es.length + 1 := by
              obtain ⟨⟨SP, F, hch, hg⟩, _, hcnt⟩ := hc
              by_cases hQ0 : Q = 0
              · subst hQ0; unfold chainLen; simp
              · have hne : (2 ^ 64 : Nat) = (2 ^ 64 - 1) + 1 := by decide
                rw [hne, chainLen, if_neg hQ0]
                have hM16 : pushMem s.memory Q (Pos + a + b) End Top (Q + BitVec.ofNat 64 16) = .word Top := by
                  simp [pushMem]
                rw [hM16]
                have hold : RChain (pushMem s.memory Q (Pos + a + b) End Top) Q.toNat F0.toNat P Ln Top End es := by
                  by_cases hT : Top = 0
                  · subst hT; have := rchain_nil_of_zero hch; subst this; exact hch
                  · obtain ⟨hsp0, hfp0, hFS⟩ := hg hT
                    rw [hP0'] at hsp0; rw [hF0'] at hfp0; cases hsp0; cases hfp0
                    have hb := alloc_below h1 h2 hFS
                    refine rchain_mono (by omega) es Top End
                      (rchain_congr (fun w hw => ?_) es Top End hch)
                    have n0 := alloc_fresh hb h3 hw 0 (by omega)
                    have n8 := alloc_fresh hb h3 hw 8 (by omega)
                    have n16 := alloc_fresh hb h3 hw 16 (by omega)
                    rw [show Q + BitVec.ofNat 64 0 = Q by simp] at n0
                    simp only [pushMem, if_neg n16, if_neg n8, if_neg n0]
                have hle1 : es.length ≤ 2 ^ 64 - 1 := by
                  have hcnt2 := cnt_le_n X.memaddrs P Ln
                  omega
                have hcl_top := rchain_len es Top End (2 ^ 64 - 1) hold hle1
                change chainLen (pushMem s.memory Q (Pos + a + b) End Top) Top (2 ^ 64 - 1) + 1 ≤ es.length + 1
                omega
            refine hoare_post ?_ (fun r t _ _ h => hResRest (nm "rec") _ (by decide) (by decide) (by decide) r t h)
            let F : PanSemStateFiniteExact 64 σ → Prop := fun w => Locs w Pos End Top Go ∧
              w.locals.lookup (nm "rec") = some (.val (.word Q)) ∧
              w.locals.lookup (nm "payload") = some (.val (.word (Pos + a))) ∧
              w.locals.lookup (nm "after") = some (.val (.word (Pos + a + b)))
            have hF : ∀ w (mem : BitVec 64 → HolWordLab 64), F w → F { w with memory := mem } := fun _ _ h => h
            refine hoare_pre (P := fun w => F w ∧ w.memory = s.memory) ?_ ?_
            · unfold rvPush
              refine hoare_seq (hoare_store_lv hF (A := Q) (V := Pos + a + b)
                  (fun w h => ev_lw h.2.1) (fun w h => h.2.2.2))
                (fun _ _ _ hr _ h => absurd h.1 hr) ?_
              refine hoare_pre (P := fun w => F w ∧ w.memory = _) ?_ (fun w _ h => ⟨h.2.1, h.2.2⟩)
              refine hoare_seq (hoare_store_lv hF (A := Q + BitVec.ofNat 64 8) (V := End)
                  (fun w h => ev_add_cw h.2.1 8) (fun w h => h.1.2.1))
                (fun _ _ _ hr _ h => absurd h.1 hr) ?_
              refine hoare_pre (P := fun w => F w ∧ w.memory = _) ?_ (fun w _ h => ⟨h.2.1, h.2.2⟩)
              refine hoare_seq (hoare_store_lv hF (A := Q + BitVec.ofNat 64 16) (V := Top)
                  (fun w h => ev_add_cw h.2.1 16) (fun w h => h.1.2.2.1))
                (fun _ _ _ hr _ h => absurd h.1 hr) ?_
              refine hoare_seq (R := fun r w => r = none ∧ Locs w Pos End Q Go ∧
                  w.locals.lookup (nm "payload") = some (.val (.word (Pos + a))) ∧
                  w.locals.lookup (nm "after") = some (.val (.word (Pos + a + b))) ∧
                  w.memory = pushMem s.memory Q (Pos + a + b) End Top) ?_
                (fun _ _ _ hr _ h => absurd h.1 hr) ?_
              · refine hoare_assign fun w _ ⟨_, ⟨⟨l1, l2, _, l4⟩, hr, hpl'', haf''⟩, hm''⟩ x hx _ => ?_
                rw [ev_lw hr] at hx; cases hx
                refine ⟨rfl, ⟨?_, ?_, lk_set_self _ _ _, ?_⟩, ?_, ?_, hm''⟩
                · rw [lk_set_ne _ _ (by decide)]; exact l1
                · rw [lk_set_ne _ _ (by decide)]; exact l2
                · rw [lk_set_ne _ _ (by decide)]; exact l4
                · rw [lk_set_ne _ _ (by decide)]; exact hpl''
                · rw [lk_set_ne _ _ (by decide)]; exact haf''
              refine hoare_seq (R := fun r w => r = none ∧ Locs w (Pos + a) End Q Go ∧
                  w.locals.lookup (nm "after") = some (.val (.word (Pos + a + b))) ∧
                  w.memory = pushMem s.memory Q (Pos + a + b) End Top) ?_
                (fun _ _ _ hr _ h => absurd h.1 hr) ?_
              · refine hoare_assign fun w _ ⟨_, ⟨_, l2, l3, l4⟩, hpl'', haf'', hm''⟩ x hx _ => ?_
                rw [ev_lw hpl''] at hx; cases hx
                refine ⟨rfl, ⟨lk_set_self _ _ _, ?_, ?_, ?_⟩, ?_, hm''⟩
                · rw [lk_set_ne _ _ (by decide)]; exact l2
                · rw [lk_set_ne _ _ (by decide)]; exact l3
                · rw [lk_set_ne _ _ (by decide)]; exact l4
                · rw [lk_set_ne _ _ (by decide)]; exact haf''
              · refine hoare_assign fun w _ ⟨_, ⟨l1, _, l3, l4⟩, haf'', hm''⟩ x hx _ _ => ?_
                rw [ev_lw haf''] at hx; cases hx
                have hpos' : (setVarHOLFinite (nm "end") (.val (.word (Pos + a + b))) w).locals.lookup (nm "pos") =
                    some (.val (.word (Pos + a))) := by rw [lk_set_ne _ _ (by decide)]; exact l1
                have htop' : (setVarHOLFinite (nm "end") (.val (.word (Pos + a + b))) w).locals.lookup (nm "top") =
                    some (.val (.word Q)) := by rw [lk_set_ne _ _ (by decide)]; exact l3
                refine ⟨by rw [lk_set_ne _ _ (by decide)]; exact l4, ?_, ?_⟩
                · rw [wl_of hpos', hoffa]; exact hstep
                · rw [wl_of htop']; show chainLen w.memory Q (2 ^ 64) ≤ _
                  rw [hm'']; exact hcl_push
            · intro w _ hw; subst hw
              refine ⟨⟨⟨?_, ?_, ?_, ?_⟩, lk_set_self _ _ _, ?_, ?_⟩, hmem1.trans hm'⟩
              · rw [lk_set_ne _ _ (by decide)]; exact hl'.1
              · rw [lk_set_ne _ _ (by decide)]; exact hl'.2.1
              · rw [lk_set_ne _ _ (by decide)]; exact hl'.2.2.1
              · rw [lk_set_ne _ _ (by decide)]; exact hl'.2.2.2
              · rw [lk_set_ne _ _ (by decide)]; exact hpl'
              · rw [lk_set_ne _ _ (by decide)]; exact haf'
          · intro w _ ⟨⟨_, hh', _⟩, hx⟩ _
            rw [hcv w hh'] at hx; simp [wordCmpHOL] at hx; exact absurd hx hc0
      · intro w _ hw; subst hw
        refine ⟨⟨?_, ?_, ?_, ?_⟩, ?_, ?_, lk_set_self _ _ _, hm', hsp', hfp'⟩
        · rw [lk_set_ne _ _ (by decide)]; exact hl'.1
        · rw [lk_set_ne _ _ (by decide)]; exact hl'.2.1
        · rw [lk_set_ne _ _ (by decide)]; exact hl'.2.2.1
        · rw [lk_set_ne _ _ (by decide)]; exact hl'.2.2.2
        · rw [lk_set_ne _ _ (by decide)]; exact hh'
        · rw [lk_set_ne _ _ (by decide)]; exact hpl'
    · intro w _ hw; subst hw
      refine ⟨⟨?_, ?_, ?_, ?_⟩, ?_, lk_set_self _ _ _, hm', hsp', hfp'⟩
      · rw [lk_set_ne _ _ (by decide)]; exact hl'.1
      · rw [lk_set_ne _ _ (by decide)]; exact hl'.2.1
      · rw [lk_set_ne _ _ (by decide)]; exact hl'.2.2.1
      · rw [lk_set_ne _ _ (by decide)]; exact hl'.2.2.2
      · rw [lk_set_ne _ _ (by decide)]; exact hh'
  · intro u _ hu; subst hu
    refine ⟨⟨?_, ?_, ?_, ?_⟩, lk_set_self _ _ _, hmem, hsp, hfp⟩
    · rw [lk_set_ne _ _ (by decide)]; exact hl.1
    · rw [lk_set_ne _ _ (by decide)]; exact hl.2.1
    · rw [lk_set_ne _ _ (by decide)]; exact hl.2.2.1
    · rw [lk_set_ne _ _ (by decide)]; exact hl.2.2.2

/-- Weighted loop bound for `_rlp_validate_items_body`. -/
theorem rv_loop_costW {X : Ctx 64} (hC : X.code.lookup = guestCode)
    {Bh Ba : Nat} (hh : CalleeCost σ X (nm "rlp_item_header") Bh)
    (ha : CalleeCost σ X (nm "scratch_alloc") Ba) (P : BitVec 64) (Ln : Nat) (hLn : Ln ≤ 2 ^ 64) :
    ∀ s : PanSemStateFiniteExact 64 σ, InCtx s X → RvInv X.memaddrs P Ln s →
      Good (evaluateHOLFiniteState s (.while rvCond rvLoopBody)).1 →
      s.clock ≤ (evaluateHOLFiniteState s (.while rvCond rvLoopBody)).2.clock +
        (if isNoneRes (evaluateHOLFiniteState s (.while rvCond rvLoopBody)).1
         then rvMuW (rvW Bh Ba) X.memaddrs P Ln s
         else rvMuW (rvW Bh Ba) X.memaddrs P Ln s + (Bh + Ba + 2) + 1) := by
  intro s hs hi hg
  refine costP_while_weighted_aux (X := X) (I := RvInv X.memaddrs P Ln)
    (rvMuW (rvW Bh Ba) X.memaddrs P Ln) (Bh + Ba + 2) rvLoopBody_noBrk (fun _ h => h) (fun _ => rfl)
    ?_ (rvMuW (rvW Bh Ba) X.memaddrs P Ln s + 1) s hs hi (Nat.lt_succ_self _) hg
  intro u hu ⟨Pos, End, Top, Go, es, hst⟩ hc
  have hGo : Go ≠ 0 := by
    obtain ⟨w, hw, hw0⟩ := hc
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
    rw [ev_lw hst.1.2.2.2] at hx; rw [ev_cw] at hy; cases hx; cases hy
    exact notEqual_true hxy
  by_cases hPE : Pos = End
  · refine ⟨0, Nat.zero_le _, ?_, ?_⟩
    · exact Inv.CostP.pre (rvLoopBody_cost_eq hPE) (fun t _ ht => by subst ht; exact ⟨hst.1.1, hst.1.2.1⟩)
    · intro t ht htu htr hr
      subst htu
      obtain ⟨Pos', End', Top', Go', es', hst', hμ⟩ := rv_body_step hC Pos End Top Go es t ht ⟨hst, hGo⟩ htr hr
      have hpos' := rv_eq_keeps_pos t ht ⟨hst, hPE⟩ htr hr
      rw [hst'.1.1] at hpos'
      simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hpos'
      subst hpos'
      refine ⟨⟨_, _, _, _, _, hst'⟩, ?_⟩
      rw [rvMuW_eq hLn hst', rvMuW_eq hLn hst]
      unfold gmu at hμ; unfold gmuW
      omega
  · refine ⟨Bh + Ba + 2, le_rfl, Inv.costP_of_cost (rvLoopBody_cost hh ha), ?_⟩
    intro t ht htu htr hr
    subst htu
    obtain ⟨Pos', End', Top', Go', es', hst', hμ⟩ := rv_body_step hC Pos End Top Go es t ht ⟨hst, hGo⟩ htr hr
    have hcmp : ev t (.cmp .equal (lv (nm "pos")) (lv (nm "end"))) = some (.val (.word 0)) := by
      rw [ev_cmp (ev_lw hst.1.1) (ev_lw hst.1.2.1)]
      have hf : wordCmpHOL .equal Pos End = false := by simp [wordCmpHOL, beq_false_of_ne hPE]
      rw [hf]; rfl
    have heval : evaluateHOLFiniteState t rvLoopBody = evaluateHOLFiniteState t rvItem := by
      unfold rvLoopBody
      rw [evaluateHOLFiniteState_eq_evaluate_def t (.ite _ _ _)]
      dsimp only
      have hcmp' : @evalHOLExact 64 σ _ t.toExact (fun a => Classical.propDecidable (t.memaddrs a))
          (.cmp .equal (lv (nm "pos")) (lv (nm "end"))) = some (.val (.word 0)) := hcmp
      rw [hcmp']; simp only [↓reduceIte]
    have htr' : Tracked (evaluateHOLFiniteState t rvItem).1 := by rw [← heval]; exact htr
    have hr' : (evaluateHOLFiniteState t rvItem).1 = none ∨ (evaluateHOLFiniteState t rvItem).1 = some .continue := by
      rw [← heval]; exact hr
    obtain ⟨hgo', hcnt', hlen'⟩ := rv_item_delta hC hLn t ht ⟨hst, hPE⟩ htr' hr'
    rw [← heval] at hgo' hcnt' hlen'
    rw [hst'.1.2.2.2] at hgo'
    simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hgo'
    subst hgo'
    rw [wl_of hst'.1.1] at hcnt'
    have hcl : chainLen (evaluateHOLFiniteState t rvLoopBody).2.memory (wl (evaluateHOLFiniteState t rvLoopBody).2 (nm "top")) (2 ^ 64) = es'.length := by
      obtain ⟨⟨_, _, h3, _⟩, ⟨SP', F', hch', _⟩, _, hcnts'⟩ := hst'
      rw [wl_of h3, rchain_len es' Top' End' _ hch' (by have := cnt_le_n X.memaddrs P Ln; omega)]
    rw [hcl] at hlen'
    refine ⟨⟨_, _, _, _, _, hst'⟩, ?_⟩
    rw [rvMuW_eq hLn hst', rvMuW_eq hLn hst]
    unfold gmuW rvW
    have hmul := Nat.mul_le_mul_left (Bh + Ba + 4) hcnt'
    rw [Nat.mul_add, Nat.mul_one] at hmul
    omega

private def NoRet (σ : Type) (p : ProgHOL 64) : Prop :=
  ∀ (s : PanSemStateFiniteExact 64 σ) v, (evaluateHOLFiniteState s p).1 ≠ some (.returned v)

private theorem nr_skip : NoRet σ .skip := fun _ _ h => by simp [evaluateHOLFiniteState_skip] at h

private theorem nr_assign (k x e) : NoRet σ (.assign k x e) := by
  intro s v h; rw [evaluateHOLFiniteState_eq_evaluate_def] at h; dsimp only at h
  split at h
  · cases h
  · split at h <;> cases h

private theorem nr_store (a e) : NoRet σ (.store a e) := by
  intro s v h; rw [evaluateHOLFiniteState_eq_evaluate_def] at h; dsimp only at h
  split at h
  · split at h
    · split at h <;> cases h
    · cases h
  · cases h

private theorem nr_seq {a b} (ha : NoRet σ a) (hb : NoRet σ b) : NoRet σ (.seq a b) := by
  intro s v h; rw [evaluateHOLFiniteState_eq_evaluate_def] at h; dsimp only at h
  cases h1 : (evaluateHOLFiniteState s a).1 with
  | none => rw [h1] at h; exact hb _ v h
  | some r => rw [h1] at h; dsimp only at h; exact ha s v h

private theorem nr_ite {c a b} (ha : NoRet σ a) (hb : NoRet σ b) : NoRet σ (.ite c a b) := by
  intro s v h; rw [evaluateHOLFiniteState_eq_evaluate_def] at h; dsimp only at h
  split at h
  · split at h
    · exact hb s v h
    · exact ha s v h
  · cases h

private theorem nr_dec {x sh e b} (hb : NoRet σ b) : NoRet σ (.dec x sh e b) := by
  intro s v h; rw [evaluateHOLFiniteState_eq_evaluate_def] at h; dsimp only at h
  split at h
  · cases h
  · split at h
    · exact hb _ v h
    · cases h

private theorem nr_decCall {x sh f es b} (hb : NoRet σ b) : NoRet σ (.decCall x sh f es b) := by
  intro s v h; rw [evaluateHOLFiniteState_eq_evaluate_def] at h; dsimp only at h
  split at h
  · cases h
  · split at h
    · cases h
    · rename_i bdy cl rs _
      split at h
      · cases h
      · cases hr : (evaluateHOLFiniteState (callEntryStateHOLFinite s cl) bdy).1 with
        | none => rw [hr] at h; cases h
        | some r =>
          rw [hr] at h
          cases r with
          | returned _ =>
            dsimp only at h; split at h
            · exact hb _ v h
            · cases h
          | _ => cases h

private theorem nr_while {c b} (hb : NoRet σ b) : NoRet σ (.while c b) := by
  intro s v
  suffices ∀ k (t : PanSemStateFiniteExact 64 σ), t.clock = k → (evaluateHOLFiniteState t (.while c b)).1 ≠ some (.returned v) from
    this s.clock s rfl
  intro k
  induction k using Nat.strongRecOn with
  | _ k ih =>
  intro t hk h
  rw [evaluateHOLFiniteState_eq_evaluate_def] at h; dsimp only at h
  split at h
  · split at h
    · split at h
      · cases h
      · rename_i hclk0
        cases h1 : (evaluateHOLFiniteState (decClockHOLFinite t) b).1 with
        | none =>
          rw [h1] at h
          have hlt : (evaluateHOLFiniteState (decClockHOLFinite t) b).2.clock < k := by
            have := evaluateHOLFiniteState_clock_le (decClockHOLFinite t) b
            have hdec : (decClockHOLFinite t).clock = t.clock - 1 := rfl
            omega
          exact ih _ hlt _ rfl h
        | some r =>
          rw [h1] at h
          cases r with
          | «continue» =>
            have hlt : (evaluateHOLFiniteState (decClockHOLFinite t) b).2.clock < k := by
              have := evaluateHOLFiniteState_clock_le (decClockHOLFinite t) b
              have hdec : (decClockHOLFinite t).clock = t.clock - 1 := rfl
              omega
            exact ih _ hlt _ rfl h
          | «break» => cases h
          | returned v' => exact hb (decClockHOLFinite t) v' h1
          | _ => cases h
    · cases h
  · cases h

private theorem rvLoopBody_noRet : NoRet σ rvLoopBody := by
  unfold rvLoopBody rvPop rvItem rvPush
  exact nr_ite
    (nr_ite (nr_assign _ _ _) (nr_seq (nr_assign _ _ _) (nr_seq (nr_assign _ _ _) (nr_assign _ _ _))))
    (nr_decCall (nr_dec (nr_dec (nr_ite
      (nr_decCall (nr_seq (nr_store _ _) (nr_seq (nr_store _ _) (nr_seq (nr_store _ _)
        (nr_seq (nr_assign _ _ _) (nr_seq (nr_assign _ _ _) (nr_assign _ _ _)))))))
      (nr_assign _ _ _)))))

/-- Result-split callee bound for `_rlp_validate_items_body(P, Lw)`. -/
theorem vbody_callee_split {X : Ctx 64} (hC : X.code.lookup = guestCode)
    {Bh Ba : Nat} (hh : CalleeCost σ X (nm "rlp_item_header") Bh)
    (ha : CalleeCost σ X (nm "scratch_alloc") Ba) (P Lw : BitVec 64) :
    ∀ vs body callee rs, lookupCodeHOLFinite X.code.lookup (nm "_rlp_validate_items_body") vs = some (body, callee, rs) →
      ∀ s : PanSemStateFiniteExact 64 σ, InCtx s X → s.locals = callee →
        vs = [.val (.word P), .val (.word Lw)] →
        Good (evaluateHOLFiniteState s body).1 →
        s.clock ≤ (evaluateHOLFiniteState s body).2.clock +
          (if isRet (evaluateHOLFiniteState s body).1
           then rvW Bh Ba * cnt X.memaddrs P Lw.toNat + 1
           else rvW Bh Ba * cnt X.memaddrs P Lw.toNat + rvW Bh Ba) := by
  intro vs body callee rs hl s hs hloc hvs hg
  subst hvs
  rw [hC] at hl
  obtain ⟨rfl, -, A, B, hAB, -, -, hA, hB⟩ := lookupCode_two code_rlp_validate_items_body (by decide) hl
  simp only [List.cons.injEq, and_true] at hAB
  obtain ⟨rfl, rfl⟩ := hAB
  have hp : s.locals.lookup (nm "p") = some (.val (.word P)) := by rw [hloc]; exact hA
  have hlen : s.locals.lookup (nm "len") = some (.val (.word Lw)) := by rw [hloc]; exact hB
  let s1 := setVarHOLFinite (nm "top") (.val (.word (BitVec.ofNat 64 0))) s
  let s2 := setVarHOLFinite (nm "pos") (.val (.word P)) s1
  let s3 := setVarHOLFinite (nm "end") (.val (.word (P + Lw))) s2
  let s4 := setVarHOLFinite (nm "go") (.val (.word (BitVec.ofNat 64 1))) s3
  have hs4_inv : RvInv X.memaddrs P Lw.toNat s4 := by
    refine ⟨P, P + Lw, 0, BitVec.ofNat 64 1, [], ⟨⟨?_, ?_, ?_, lk_set_self _ _ _⟩, ?_⟩⟩
    · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
    · rw [lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
    · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
    · refine ⟨⟨0, 0, ⟨rfl, by rw [off_add_self]⟩, fun h => absurd rfl h⟩, ?_, ?_⟩
      · rw [off_self]; exact Nat.zero_le _
      · rw [off_self]; simp
  have hs4_mu : rvMuW (rvW Bh Ba) X.memaddrs P Lw.toNat s4 = rvW Bh Ba * cnt X.memaddrs P Lw.toNat + 1 := by
    unfold rvMuW
    have hgo4 : wl s4 (nm "go") = BitVec.ofNat 64 1 := wl_of (lk_set_self _ _ _)
    have hpos4 : wl s4 (nm "pos") = P := wl_of (by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _)
    have htop4 : wl s4 (nm "top") = BitVec.ofNat 64 0 := wl_of (by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _)
    rw [hgo4, hpos4, htop4, off_self]
    have h0 : chainLen s4.memory (BitVec.ofNat 64 0) (2 ^ 64) = 0 := by unfold chainLen; simp
    rw [h0]
    simp only [show BitVec.ofNat 64 1 ≠ 0 by decide, ↓reduceIte, Nat.sub_zero, Nat.add_zero]
    omega
  have hev_dec : ∀ (t : PanSemStateFiniteExact 64 σ) (x : MlS) (e : ExpHOL 64) (w : BitVec 64) (p : ProgHOL 64),
      ev t e = some (.val (.word w)) →
      (evaluateHOLFiniteState t (.dec x .one e p)).1 = (evaluateHOLFiniteState (setVarHOLFinite x (.val (.word w)) t) p).1 ∧
      (evaluateHOLFiniteState t (.dec x .one e p)).2.clock = (evaluateHOLFiniteState (setVarHOLFinite x (.val (.word w)) t) p).2.clock := by
    intro t x e w p he
    rw [evaluateHOLFiniteState_eq_evaluate_def t (.dec x .one e p)]
    dsimp only [evalHOLFinite]
    have he' : @evalHOLExact 64 σ _ t.toExact (fun a => Classical.propDecidable (t.memaddrs a)) e = some (.val (.word w)) := he
    rw [he']; simp only [shapeOfHOLExact, shapeEqHOL, ↓reduceIte, and_self]
  have h1 := hev_dec s (nm "top") (cw 0) (BitVec.ofNat 64 0)
    (.dec (nm "pos") .one (lv (nm "p")) (.dec (nm "end") .one (.op .add [lv (nm "p"), lv (nm "len")])
      (.dec (nm "go") .one (cw 1) (.seq (.while rvCond rvLoopBody) (.return (cw 0)))))) (ev_cw s 0)
  have h2 := hev_dec s1 (nm "pos") (lv (nm "p")) P
    (.dec (nm "end") .one (.op .add [lv (nm "p"), lv (nm "len")])
      (.dec (nm "go") .one (cw 1) (.seq (.while rvCond rvLoopBody) (.return (cw 0)))))
    (by rw [ev_lv, lk_set_ne _ _ (by decide)]; exact hp)
  have h3 := hev_dec s2 (nm "end") (.op .add [lv (nm "p"), lv (nm "len")]) (P + Lw)
    (.dec (nm "go") .one (cw 1) (.seq (.while rvCond rvLoopBody) (.return (cw 0))))
    (ev_add2 (by rw [ev_lv, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hp)
      (by rw [ev_lv, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hlen))
  have h4 := hev_dec s3 (nm "go") (cw 1) (BitVec.ofNat 64 1)
    (.seq (.while rvCond rvLoopBody) (.return (cw 0))) (ev_cw s3 1)
  have hres_eq : (evaluateHOLFiniteState s rvBody).1 =
      (evaluateHOLFiniteState s4 (.seq (.while rvCond rvLoopBody) (.return (cw 0)))).1 := by
    unfold rvBody; exact h1.1.trans (h2.1.trans (h3.1.trans h4.1))
  have hclk_eq : (evaluateHOLFiniteState s rvBody).2.clock =
      (evaluateHOLFiniteState s4 (.seq (.while rvCond rvLoopBody) (.return (cw 0)))).2.clock := by
    unfold rvBody; exact h1.2.trans (h2.2.trans (h3.2.trans h4.2))
  rw [hres_eq] at hg ⊢
  rw [hclk_eq]
  have hs4_clk : s4.clock = s.clock := rfl
  rw [← hs4_clk]
  cases hev_seq : evaluateHOLFiniteState s4 (.seq (.while rvCond rvLoopBody) (.return (cw 0))) with
  | mk r_seq t_seq =>
    rw [hev_seq] at hg; dsimp only at hg ⊢
    rw [evaluateHOLFiniteState_eq_evaluate_def s4 (.seq (.while rvCond rvLoopBody) (.return (cw 0)))] at hev_seq
    dsimp only at hev_seq
    cases hw : evaluateHOLFiniteState s4 (.while rvCond rvLoopBody) with
    | mk rw' tw' =>
      rw [hw] at hev_seq; dsimp only at hev_seq
      cases rw' with
      | none =>
        rw [evaluateHOLFiniteState_eq_evaluate_def tw' (.return (cw 0))] at hev_seq
        dsimp only [evalHOLFinite] at hev_seq
        have hcw0 : @evalHOLExact 64 σ _ tw'.toExact (fun a => Classical.propDecidable (tw'.memaddrs a)) (cw 0) = some (.val (.word (BitVec.ofNat 64 0))) := ev_cw tw' 0
        rw [hcw0] at hev_seq
        simp only [shapeOfHOLExact, Flapjack.Pancake.PanLang.sizeOfShapeWithContextHOL, show (1 : Nat) ≤ 32 by decide, ↓reduceIte, Prod.mk.injEq] at hev_seq
        obtain ⟨rfl, rfl⟩ := hev_seq
        dsimp only [isRet, emptyLocalsHOLFinite]; simp only [↓reduceIte]
        have hloop := rv_loop_costW hC hh ha P Lw.toNat (Nat.le_of_lt Lw.isLt) s4 hs hs4_inv (by rw [hw]; simp [Good])
        rw [hw, hs4_mu] at hloop; dsimp only [isNoneRes] at hloop; simp only [↓reduceIte] at hloop
        exact hloop
      | some r =>
        simp only [Prod.mk.injEq] at hev_seq
        obtain ⟨rfl, rfl⟩ := hev_seq
        have hnr : isRet (some r) = false := by
          cases r with
          | returned v => exact absurd (congrArg Prod.fst hw) (nr_while rvLoopBody_noRet s4 v)
          | _ => rfl
        rw [hnr]; simp only [Bool.false_eq_true, ↓reduceIte]
        have hloop := rv_loop_costW hC hh ha P Lw.toNat (Nat.le_of_lt Lw.isLt) s4 hs hs4_inv (by rw [hw]; exact hg)
        rw [hw, hs4_mu] at hloop; dsimp only [isNoneRes] at hloop; simp only [Bool.false_eq_true, ↓reduceIte] at hloop
        have hle : rvW Bh Ba * cnt X.memaddrs P Lw.toNat + 1 + (Bh + Ba + 2) + 1 =
            rvW Bh Ba * cnt X.memaddrs P Lw.toNat + rvW Bh Ba := by unfold rvW; omega
        omega

/-! ## 3. Result-split `rlp_validate_items` and `rlp_item_total` -/

private theorem cScrMark0 : CalleeCost σ guestCtx (nm "scratch_mark") 0 :=
  InitECandidate.Solver.MemSafe.Wire.calleeCost_guest rfl
private theorem cScrRel0 : CalleeCost σ guestCtx (nm "scratch_release") 0 :=
  InitECandidate.Solver.MemSafe.Wire.calleeCost_guest rfl
private theorem cScrAlloc2 : CalleeCost σ guestCtx (nm "scratch_alloc") 2 :=
  InitECandidate.Solver.MemSafe.Wire.calleeCost_guest rfl

abbrev rviW : Nat := rvW Rlp.HdrFast.hdrPFast 2

/-- Result-split `rlp_validate_items(P, Lw)`:
- returning (`isRet = true`): `21 * c + 4`
- non-returning (`isRet = false`): `21 * c + 24`. -/
theorem rvi_callee_split (P Lw : BitVec 64) :
    ∀ vs body callee rs, lookupCodeHOLFinite guestCtx.code.lookup (nm "rlp_validate_items") vs = some (body, callee, rs) →
      ∀ s : PanSemStateFiniteExact 64 σ, InCtx s guestCtx → s.locals = callee →
        vs = [.val (.word P), .val (.word Lw)] →
        Good (evaluateHOLFiniteState s body).1 →
        s.clock ≤ (evaluateHOLFiniteState s body).2.clock +
          (if isRet (evaluateHOLFiniteState s body).1
           then rviW * cnt guestCtx.memaddrs P Lw.toNat + 4
           else rviW * cnt guestCtx.memaddrs P Lw.toNat + 24) := by
  intro vs body callee rs hl s hs hloc hvs hg
  subst hvs
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, hAB, -, -, hA, hB⟩ := lookupCode_two code_rlp_validate_items (by decide) hl
  simp only [List.cons.injEq, and_true] at hAB
  obtain ⟨rfl, rfl⟩ := hAB
  have hp : s.locals.lookup (nm "p") = some (.val (.word P)) := by rw [hloc]; exact hA
  have hlen : s.locals.lookup (nm "len") = some (.val (.word Lw)) := by rw [hloc]; exact hB
  cases hev_all : evaluateHOLFiniteState s rviBody with
  | mk r_all t_all =>
    rw [hev_all] at hg
    dsimp only at hg ⊢
    unfold rviBody at hev_all
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.decCall (nm "mark") _ _ _ _)] at hev_all
    dsimp only at hev_all
    split at hev_all
    · simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; omega
    · rename_i vs0 hvs0
      rw [hs.1] at hev_all
      split at hev_all
      · simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; omega
      · rename_i bdy0 cl0 rs0 hlk0
        split at hev_all
        · simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; exact absurd rfl hg.1
        · rename_i hclk0
          set st0 := callEntryStateHOLFinite s cl0
          have hst0_ctx : InCtx st0 guestCtx := hs
          have hst0_clk : st0.clock + 1 = s.clock := by simp [st0, callEntryStateHOLFinite]; omega
          cases h0 : evaluateHOLFiniteState st0 bdy0 with
          | mk r0 t0 =>
            rw [h0] at hev_all; dsimp only at hev_all
            cases r0 with
            | none => simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; exact absurd rfl hg.2
            | some r0' =>
              cases r0' with
              | returned vm =>
                dsimp only at hev_all
                split at hev_all
                · have hc0 := (cScrMark0 vs0 bdy0 cl0 rs0 hlk0 st0 hst0_ctx (by rw [h0]; simp [Good])).1
                  rw [h0] at hc0
                  have ht0_ctx : InCtx t0 guestCtx := by have := inCtx_eval hst0_ctx bdy0; rw [h0] at this; exact this
                  set s1 := setVarHOLFinite (nm "mark") vm { t0 with locals := s.locals }
                  rw [evaluateHOLFiniteState_eq_evaluate_def s1 (.dec (nm "e") _ _ _)] at hev_all
                  dsimp only [evalHOLFinite] at hev_all
                  have he0 : @evalHOLExact 64 σ _ s1.toExact (fun a => Classical.propDecidable (s1.memaddrs a)) (cw 0) = some (.val (.word (BitVec.ofNat 64 0))) := ev_cw s1 0
                  rw [he0] at hev_all; simp only [shapeOfHOLExact, shapeEqHOL, ↓reduceIte] at hev_all
                  set s2 := setVarHOLFinite (nm "e") (.val (.word (BitVec.ofNat 64 0))) s1
                  rw [evaluateHOLFiniteState_eq_evaluate_def s2 (.seq (.call _ _ _) _)] at hev_all
                  dsimp only at hev_all
                  have hcall_evs : @evalListHOLExact 64 σ _ s2.toExact (fun a => Classical.propDecidable (s2.memaddrs a)) [lv (nm "p"), lv (nm "len")] = some [.val (.word P), .val (.word Lw)] :=
                    evs_cons (by rw [ev_lv, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hp)
                      (evs_cons (by rw [ev_lv, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hlen) evs_nil)
                  cases hcall : evaluateHOLFiniteState s2 (.call (some (none, some (nm "RlpErr", nm "e", rviHandler)))
                      (nm "_rlp_validate_items_body") [lv (nm "p"), lv (nm "len")]) with
                  | mk rc tc =>
                    rw [hcall] at hev_all; dsimp only at hev_all
                    rw [evaluateHOLFiniteState_eq_evaluate_def s2 (.call _ _ _)] at hcall
                    dsimp only [evalListHOLFinite] at hcall
                    rw [hcall_evs, show s2.code = guestCtx.code from ht0_ctx.1] at hcall
                    dsimp only at hcall
                    split at hcall
                    · simp only [Prod.mk.injEq] at hcall; obtain ⟨rfl, rfl⟩ := hcall
                      simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; exact absurd rfl hg.2
                    · rename_i bdy1 cl1 rs1 hlk1
                      split at hcall
                      · simp only [Prod.mk.injEq] at hcall; obtain ⟨rfl, rfl⟩ := hcall
                        simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; exact absurd rfl hg.1
                      · rename_i hclk1
                        set st1 := callEntryStateHOLFinite s2 cl1
                        have hst1_ctx : InCtx st1 guestCtx := ht0_ctx
                        have hst1_clk : st1.clock + 1 = s2.clock := by simp [st1, callEntryStateHOLFinite]; omega
                        have hs2_clk : s2.clock = t0.clock := rfl
                        cases h1 : evaluateHOLFiniteState st1 bdy1 with
                        | mk r1 t1 =>
                          rw [h1] at hcall
                          cases r1 with
                          | none =>
                            simp only [Prod.mk.injEq] at hcall; obtain ⟨rfl, rfl⟩ := hcall
                            simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; exact absurd rfl hg.2
                          | some r1' =>
                            cases r1' with
                            | returned v1 =>
                              dsimp only at hcall
                              split at hcall
                              · simp only [Prod.mk.injEq] at hcall; obtain ⟨rfl, rfl⟩ := hcall
                                dsimp only at hev_all
                                have hc1 := vbody_callee_split guestCtx_code Rlp.HdrFast.hdr_callee_fast cScrAlloc2 P Lw
                                  _ bdy1 cl1 rs1 hlk1 st1 hst1_ctx rfl rfl (by rw [h1]; simp [Good])
                                rw [h1] at hc1; simp only [isRet, ↓reduceIte] at hc1
                                have hrviW_eq : rvW Rlp.HdrFast.hdrPFast 2 = rviW := rfl
                                rw [hrviW_eq] at hc1
                                have ht1_ctx : InCtx t1 guestCtx := by have := inCtx_eval hst1_ctx bdy1; rw [h1] at this; exact this
                                have htail : Cost σ guestCtx (.seq (callD (nm "scratch_release") [lv (nm "mark")]) (.return (cw 0))) 1 :=
                                  (cost_seq (cost_call (Bh := 0) cScrRel0 (by intro _ _ _ _ h; cases h)) (cost_return _)).mono (by omega)
                                have htail_res : (evaluateHOLFiniteState { t1 with locals := s2.locals }
                                    (.seq (callD (nm "scratch_release") [lv (nm "mark")]) (.return (cw 0)))).1 = r_all := by
                                  exact (congrArg Prod.fst hev_all)
                                have htail_clk : (evaluateHOLFiniteState { t1 with locals := s2.locals }
                                    (.seq (callD (nm "scratch_release") [lv (nm "mark")]) (.return (cw 0)))).2.clock = t_all.clock := by
                                  exact congrArg (fun p => p.2.clock) hev_all
                                have hc2 := (htail { t1 with locals := s2.locals } ht1_ctx (by rw [htail_res]; exact hg)).1
                                rw [htail_clk] at hc2
                                dsimp only at hc0 hc1 hc2 ⊢
                                cases isRet r_all <;> simp only [Bool.false_eq_true, ↓reduceIte] <;> omega
                              · simp only [Prod.mk.injEq] at hcall; obtain ⟨rfl, rfl⟩ := hcall
                                simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; exact absurd rfl hg.2
                            | exception eid ev' =>
                              dsimp only at hcall
                              have hc1 := vbody_callee_split guestCtx_code Rlp.HdrFast.hdr_callee_fast cScrAlloc2 P Lw
                                _ bdy1 cl1 rs1 hlk1 st1 hst1_ctx rfl rfl (by rw [h1]; simp [Good])
                              rw [h1] at hc1; simp only [isRet, Bool.false_eq_true, ↓reduceIte] at hc1
                              have hrviW_eq : rvW Rlp.HdrFast.hdrPFast 2 = rviW := rfl
                              rw [hrviW_eq] at hc1
                              have ht1_ctx : InCtx t1 guestCtx := by have := inCtx_eval hst1_ctx bdy1; rw [h1] at this; exact this
                              split at hcall
                              · split at hcall
                                · split at hcall
                                  · set u1 := setVarHOLFinite (nm "e") ev' { t1 with locals := s2.locals }
                                    have hhd_cost : Cost σ guestCtx rviHandler 1 := by
                                      unfold rviHandler
                                      exact (cost_seq (cost_call (Bh := 0) cScrRel0 (by intro _ _ _ _ h; cases h)) (cost_raise _ _)).mono (by omega)
                                    have hhd_spec : (evaluateHOLFiniteState u1 rviHandler).1 ≠ none ∧
                                        isRet (evaluateHOLFiniteState u1 rviHandler).1 = false := by
                                      unfold rviHandler
                                      rw [evaluateHOLFiniteState_eq_evaluate_def u1 (.seq _ _)]
                                      dsimp only
                                      cases hsr : evaluateHOLFiniteState u1 (callD (nm "scratch_release") [lv (nm "mark")]) with
                                      | mk rsr tsr =>
                                        dsimp only
                                        cases rsr with
                                        | none =>
                                          rw [evaluateHOLFiniteState_eq_evaluate_def tsr (.raise _ _)]
                                          dsimp only [evalHOLFinite]
                                          cases @evalHOLExact 64 σ _ tsr.toExact (fun a => Classical.propDecidable (tsr.memaddrs a)) (lv (nm "e")) with
                                          | none => simp [isRet]
                                          | some v_e =>
                                            cases tsr.eshapes.lookup (nm "RlpErr") with
                                            | none => simp [isRet]
                                            | some sh_e =>
                                              dsimp only
                                              by_cases hcond_e : shapeOfHOLExact v_e = sh_e ∧
                                                  Flapjack.Pancake.PanLang.sizeOfShapeWithContextHOL tsr.structs (shapeOfHOLExact v_e) ≤ 32
                                              · rw [if_pos hcond_e]; simp [isRet]
                                              · rw [if_neg hcond_e]; simp [isRet]
                                        | some rsr' =>
                                          unfold callD at hsr
                                          rw [evaluateHOLFiniteState_eq_evaluate_def u1 (.call _ _ _)] at hsr
                                          dsimp only [evalListHOLFinite] at hsr
                                          cases hev' : @evalListHOLExact 64 σ _ u1.toExact (fun a => Classical.propDecidable (u1.memaddrs a)) [lv (nm "mark")] with
                                          | none => rw [hev'] at hsr; simp only [Prod.mk.injEq] at hsr; rw [← hsr.1]; simp [isRet]
                                          | some vs' =>
                                            rw [hev'] at hsr; dsimp only at hsr
                                            cases hlk' : lookupCodeHOLFinite u1.code.lookup (nm "scratch_release") vs' with
                                            | none => rw [hlk'] at hsr; simp only [Prod.mk.injEq] at hsr; rw [← hsr.1]; simp [isRet]
                                            | some triple =>
                                              obtain ⟨bdy', cl', rs'⟩ := triple
                                              rw [hlk'] at hsr; dsimp only at hsr
                                              by_cases hcl' : u1.clock = 0
                                              · rw [if_pos hcl'] at hsr; simp only [Prod.mk.injEq] at hsr; rw [← hsr.1]; simp [isRet]
                                              · rw [if_neg hcl'] at hsr
                                                cases hr2 : evaluateHOLFiniteState (callEntryStateHOLFinite u1 cl') bdy' with
                                                | mk r2 st2 =>
                                                  rw [hr2] at hsr
                                                  cases r2 with
                                                  | none => simp only [Prod.mk.injEq] at hsr; rw [← hsr.1]; simp [isRet]
                                                  | some r2' =>
                                                    cases r2' with
                                                    | returned v2 =>
                                                      dsimp only at hsr
                                                      by_cases hsh' : shapeEqHOL (shapeOfHOLExact v2) rs' = true
                                                      · rw [if_pos hsh'] at hsr; simp only [Prod.mk.injEq] at hsr; cases hsr.1
                                                      · rw [if_neg hsh'] at hsr; simp only [Prod.mk.injEq] at hsr; rw [← hsr.1]; simp [isRet]
                                                    | _ => simp only [Prod.mk.injEq] at hsr; rw [← hsr.1]; simp [isRet]
                                    cases hh2 : evaluateHOLFiniteState u1 rviHandler with
                                    | mk rh th =>
                                      rw [hh2] at hcall; simp only [Prod.mk.injEq] at hcall
                                      obtain ⟨rfl, rfl⟩ := hcall
                                      cases rh with
                                      | none => exact absurd (congrArg Prod.fst hh2) hhd_spec.1
                                      | some rh' =>
                                        simp only [Prod.mk.injEq] at hev_all
                                        obtain ⟨rfl, rfl⟩ := hev_all
                                        have hc2 := (hhd_cost u1 ht1_ctx (by rw [hh2]; exact hg)).1
                                        rw [hh2] at hc2
                                        have hnr : isRet (some rh') = false := by
                                          have := hhd_spec.2; rwa [hh2] at this
                                        rw [hnr]; simp only [Bool.false_eq_true, ↓reduceIte]
                                        have hrviW : rviW = 21 := by decide
                                        dsimp only [u1, setVarHOLFinite] at hc0 hc1 hc2 ⊢
                                        omega
                                  · simp only [Prod.mk.injEq] at hcall; obtain ⟨rfl, rfl⟩ := hcall
                                    simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; exact absurd rfl hg.2
                                · simp only [Prod.mk.injEq] at hcall; obtain ⟨rfl, rfl⟩ := hcall
                                  simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; exact absurd rfl hg.2
                              · simp only [Prod.mk.injEq] at hcall; obtain ⟨rfl, rfl⟩ := hcall
                                simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all
                                dsimp only [isRet]; simp only [Bool.false_eq_true, ↓reduceIte]
                                have hrviW : rviW = 21 := by decide
                                dsimp only [emptyLocalsHOLFinite] at hc0 hc1 ⊢; omega
                            | «break» | «continue» | error =>
                              simp only [Prod.mk.injEq] at hcall; obtain ⟨rfl, rfl⟩ := hcall
                              simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; exact absurd rfl hg.2
                            | timeOut =>
                              simp only [Prod.mk.injEq] at hcall; obtain ⟨rfl, rfl⟩ := hcall
                              simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; exact absurd rfl hg.1
                            | finalFfi ef =>
                              simp only [Prod.mk.injEq] at hcall; obtain ⟨rfl, rfl⟩ := hcall
                              simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all
                              have hc1 := vbody_callee_split guestCtx_code Rlp.HdrFast.hdr_callee_fast cScrAlloc2 P Lw
                                _ bdy1 cl1 rs1 hlk1 st1 ht0_ctx rfl rfl (by rw [h1]; exact hg)
                              rw [h1] at hc1; simp only [isRet, Bool.false_eq_true, ↓reduceIte] at hc1
                              have hrviW_eq : rvW Rlp.HdrFast.hdrPFast 2 = rviW := rfl
                              rw [hrviW_eq] at hc1
                              dsimp only [isRet]; simp only [Bool.false_eq_true, ↓reduceIte]
                              have hrviW : rviW = 21 := by decide
                              dsimp only [emptyLocalsHOLFinite] at hc0 hc1 ⊢; omega
                · simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; exact absurd rfl hg.2
              | «break» | «continue» | error => simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; exact absurd rfl hg.2
              | timeOut => simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; exact absurd rfl hg.1
              | exception _ _ | finalFfi _ =>
                simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all
                have hc0 := (cScrMark0 vs0 bdy0 cl0 rs0 hlk0 st0 hst0_ctx (by rw [h0]; exact hg)).1
                rw [h0] at hc0; dsimp only [emptyLocalsHOLFinite, isRet] at hc0 ⊢
                simp only [Bool.false_eq_true, ↓reduceIte]; omega

/-- Result-split `rlp_item_total(P, L)` with `g = cnt P (min T L)`:
- returning (`isRet = true`): `21 * g`
- non-returning (`isRet = false`): `21 * g + 20`. -/
theorem total_callee_split (P L : BitVec 64) (T : Nat) :
    ∀ vs body callee rs, lookupCodeHOLFinite guestCtx.code.lookup (nm "rlp_item_total") vs = some (body, callee, rs) →
      ∀ s : PanSemStateFiniteExact 64 σ, InCtx s guestCtx → s.locals = callee →
        vs = [.val (.word P), .val (.word L)] →
        (Mpt.Leaves.itot s.memory s.be P).toNat = T →
        Good (evaluateHOLFiniteState s body).1 →
        s.clock ≤ (evaluateHOLFiniteState s body).2.clock +
          (if isRet (evaluateHOLFiniteState s body).1
           then rviW * cnt guestCtx.memaddrs P (min T L.toNat)
           else rviW * cnt guestCtx.memaddrs P (min T L.toNat) + 20) := by
  intro vs body callee rs hl s hs hloc hvs hT hg
  subst hvs
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, hAB, -, -, hA, hB⟩ := lookupCode_two code_rlp_item_total (by decide) hl
  simp only [List.cons.injEq, and_true] at hAB
  obtain ⟨rfl, rfl⟩ := hAB
  have hp : ev s (lv (nm "p")) = some (.val (.word P)) := by rw [ev_lv, hloc]; exact hA
  have hlen : ev s (lv (nm "len")) = some (.val (.word L)) := by rw [ev_lv, hloc]; exact hB
  cases hev_all : evaluateHOLFiniteState s totalBody with
  | mk r_all t_all =>
    rw [hev_all] at hg; dsimp only at hg ⊢
    unfold totalBody at hev_all
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.decCall (nm "h") _ _ _ _)] at hev_all
    dsimp only [evalListHOLFinite] at hev_all
    have hevs0 : @evalListHOLExact 64 σ _ s.toExact (fun a => Classical.propDecidable (s.memaddrs a)) [lv (nm "p"), lv (nm "len")] = some [.val (.word P), .val (.word L)] :=
      evs_cons hp (evs_cons hlen evs_nil)
    rw [hevs0, hs.1] at hev_all
    dsimp only at hev_all
    split at hev_all
    · simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; omega
    · rename_i bdy0 cl0 rs0 hlk0
      split at hev_all
      · simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; exact absurd rfl hg.1
      · rename_i hclk0
        set st0 := callEntryStateHOLFinite s cl0
        have hst0_ctx : InCtx st0 guestCtx := hs
        have hst0_clk : st0.clock + 1 = s.clock := by simp [st0, callEntryStateHOLFinite]; omega
        cases h0 : evaluateHOLFiniteState st0 bdy0 with
        | mk r0 t0 =>
          rw [h0] at hev_all; dsimp only at hev_all
          cases r0 with
          | none => simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; exact absurd rfl hg.2
          | some r0' =>
            cases r0' with
            | returned v =>
              dsimp only at hev_all
              split at hev_all
              · have hc0 := (Rlp.HdrFast.hdr_callee_fast _ bdy0 cl0 rs0 hlk0 st0 hst0_ctx (by rw [h0]; simp [Good])).1
                rw [h0] at hc0
                have ht0_ctx : InCtx t0 guestCtx := by have := inCtx_eval hst0_ctx bdy0; rw [h0] at this; exact this
                have hspec := (FunSpec.and (Mpt.Leaves.funSpec_rlp_item_header_tot guestCtx_code)
                  (FunSpec.and (hdr_hit guestCtx_code) (Rlp.HdrFast.hdr_list_hdrLen guestCtx_code)))
                  _ bdy0 cl0 rs0 hlk0 st0 hst0_ctx rfl (.returned v) (by rw [h0])
                rw [h0] at hspec
                obtain ⟨a, b, c, rfl, hab, hlo, hle⟩ := hspec.1 v rfl P L rfl
                have hhit : Hit guestCtx.memaddrs P := hspec.2.1 _ rfl P L rfl
                have hpos : c ≠ 0 → 1 ≤ a.toNat := hspec.2.2 _ rfl a b c rfl
                have hT' : a.toNat + b.toNat = T := by
                  rw [← hT]
                  have hm : st0.memory = s.memory := rfl
                  have hbe : st0.be = s.be := rfl
                  rw [hm, hbe] at hab
                  rw [← hab, BitVec.toNat_add, Nat.mod_eq_of_lt (by have := L.isLt; omega)]
                have hmin : min T L.toNat = T := Nat.min_eq_left (by omega)
                have hg1 : 1 ≤ cnt guestCtx.memaddrs P (min T L.toNat) := by
                  rw [hmin]
                  have eT : T = 1 + (T - 1) := by omega
                  rw [eT, cnt_add, cnt_one _ _ hhit]; omega
                set s1 := setVarHOLFinite (nm "h") (.rStruct [.val (.word a), .val (.word b), .val (.word c)]) { t0 with locals := s.locals }
                have hh1 : ev s1 (lv (nm "h")) = some (.rStruct [.val (.word a), .val (.word b), .val (.word c)]) := by
                  rw [ev_lv]; exact lk_set_self _ _ _
                have hp1 : ev s1 (lv (nm "p")) = some (.val (.word P)) := by
                  rw [ev_lv, lk_set_ne _ _ (by decide)]; exact hp
                rw [evaluateHOLFiniteState_eq_evaluate_def s1 (.seq (.ite _ _ .skip) (.return _))] at hev_all
                dsimp only at hev_all
                rw [evaluateHOLFiniteState_eq_evaluate_def s1 (.ite _ _ .skip)] at hev_all
                dsimp only [evalHOLFinite] at hev_all
                have hcmp : @evalHOLExact 64 σ _ s1.toExact (fun a => Classical.propDecidable (s1.memaddrs a)) (.cmp .notEqual (.rfield 2 (lv (nm "h"))) (cw 0)) =
                    some (.val (.word (if wordCmpHOL .notEqual c (BitVec.ofNat 64 0) then 1 else 0))) :=
                  ev_cmp (ev_rfield hh1 2) (ev_cw s1 0)
                rw [hcmp] at hev_all
                by_cases hc0' : c = 0
                · subst hc0'
                  have hf : wordCmpHOL .notEqual (0 : BitVec 64) (BitVec.ofNat 64 0) = false := by decide
                  rw [hf] at hev_all
                  simp only [Bool.false_eq_true, ↓reduceIte, evaluateHOLFiniteState_skip] at hev_all
                  rw [evaluateHOLFiniteState_eq_evaluate_def s1 (.return _)] at hev_all
                  dsimp only [evalHOLFinite] at hev_all
                  have hret_ev : @evalHOLExact 64 σ _ s1.toExact (fun a => Classical.propDecidable (s1.memaddrs a)) (.op .add [.rfield 0 (lv (nm "h")), .rfield 1 (lv (nm "h"))]) =
                      some (.val (.word (a + b))) := ev_add2 (ev_rfield hh1 0) (ev_rfield hh1 1)
                  rw [hret_ev] at hev_all
                  simp only [shapeOfHOLExact, Flapjack.Pancake.PanLang.sizeOfShapeWithContextHOL, show (1 : Nat) ≤ 32 by decide, ↓reduceIte, Prod.mk.injEq] at hev_all
                  obtain ⟨rfl, rfl⟩ := hev_all
                  dsimp only [isRet]; simp only [↓reduceIte]
                  have hrviW : rviW = 21 := by decide
                  have hhdr : Rlp.HdrFast.hdrPFast = 15 := by decide
                  have := Nat.mul_le_mul_left rviW hg1
                  dsimp only [s1, setVarHOLFinite, emptyLocalsHOLFinite] at hc0 ⊢; omega
                · have hc0'' : c ≠ BitVec.ofNat 64 0 := hc0'
                  have ht : wordCmpHOL .notEqual c (BitVec.ofNat 64 0) = true := by
                    simp [wordCmpHOL, beq_false_of_ne hc0'']
                  rw [ht] at hev_all
                  simp only [↓reduceIte, show (1 : BitVec 64) ≠ 0 by decide] at hev_all
                  have ha1 : 1 ≤ a.toNat := hpos hc0'
                  have hcnt1 : cnt guestCtx.memaddrs (P + a) b.toNat + 1 ≤ cnt guestCtx.memaddrs P (min T L.toNat) := by
                    rw [hmin, ← hT', cnt_add,
                      show P + BitVec.ofNat 64 a.toNat = P + a by rw [BitVec.ofNat_toNat, BitVec.setWidth_eq]]
                    have ea : a.toNat = 1 + (a.toNat - 1) := by omega
                    rw [ea, cnt_add, cnt_one _ _ hhit]; omega
                  have hevs1 : @evalListHOLExact 64 σ _ s1.toExact (fun a => Classical.propDecidable (s1.memaddrs a)) [.op .add [lv (nm "p"), .rfield 0 (lv (nm "h"))], .rfield 1 (lv (nm "h"))] =
                      some [.val (.word (P + a)), .val (.word b)] :=
                    evs_cons (ev_add2 hp1 (ev_rfield hh1 0)) (evs_cons (ev_rfield hh1 1) evs_nil)
                  cases hcall : evaluateHOLFiniteState s1 (callD (nm "rlp_validate_items")
                      [.op .add [lv (nm "p"), .rfield 0 (lv (nm "h"))], .rfield 1 (lv (nm "h"))]) with
                  | mk rc tc =>
                    rw [hcall] at hev_all; dsimp only at hev_all
                    unfold callD at hcall
                    rw [evaluateHOLFiniteState_eq_evaluate_def s1 (.call _ _ _)] at hcall
                    dsimp only [evalListHOLFinite] at hcall
                    rw [hevs1, show s1.code = guestCtx.code from ht0_ctx.1] at hcall
                    dsimp only at hcall
                    split at hcall
                    · simp only [Prod.mk.injEq] at hcall; obtain ⟨rfl, rfl⟩ := hcall
                      simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; exact absurd rfl hg.2
                    · rename_i bdy1 cl1 rs1 hlk1
                      split at hcall
                      · simp only [Prod.mk.injEq] at hcall; obtain ⟨rfl, rfl⟩ := hcall
                        simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; exact absurd rfl hg.1
                      · rename_i hclk1
                        set st1 := callEntryStateHOLFinite s1 cl1
                        have hst1_ctx : InCtx st1 guestCtx := ht0_ctx
                        have hst1_clk : st1.clock + 1 = s1.clock := by simp [st1, callEntryStateHOLFinite]; omega
                        have hs1_clk : s1.clock = t0.clock := rfl
                        cases h1 : evaluateHOLFiniteState st1 bdy1 with
                        | mk r1 t1 =>
                          rw [h1] at hcall
                          cases r1 with
                          | none =>
                            simp only [Prod.mk.injEq] at hcall; obtain ⟨rfl, rfl⟩ := hcall
                            simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; exact absurd rfl hg.2
                          | some r1' =>
                            cases r1' with
                            | returned v1 =>
                              dsimp only at hcall
                              split at hcall
                              · simp only [Prod.mk.injEq] at hcall; obtain ⟨rfl, rfl⟩ := hcall
                                dsimp only at hev_all
                                have hc1 := rvi_callee_split (P + a) b _ bdy1 cl1 rs1 hlk1 st1 hst1_ctx rfl rfl (by rw [h1]; simp [Good])
                                rw [h1] at hc1; simp only [isRet, ↓reduceIte] at hc1
                                rw [evaluateHOLFiniteState_eq_evaluate_def { t1 with locals := s1.locals } (.return _)] at hev_all
                                dsimp only [evalHOLFinite] at hev_all
                                have hret_ev : @evalHOLExact 64 σ _ ({ t1 with locals := s1.locals }).toExact (fun a => Classical.propDecidable (({ t1 with locals := s1.locals }).memaddrs a))
                                    (.op .add [.rfield 0 (lv (nm "h")), .rfield 1 (lv (nm "h"))]) =
                                    some (.val (.word (a + b))) := ev_add2 (ev_rfield hh1 0) (ev_rfield hh1 1)
                                rw [hret_ev] at hev_all
                                simp only [shapeOfHOLExact, Flapjack.Pancake.PanLang.sizeOfShapeWithContextHOL, show (1 : Nat) ≤ 32 by decide, ↓reduceIte, Prod.mk.injEq] at hev_all
                                obtain ⟨rfl, rfl⟩ := hev_all
                                dsimp only [isRet, emptyLocalsHOLFinite]; simp only [↓reduceIte]
                                have hrviW : rviW = 21 := by decide
                                have hhdr : Rlp.HdrFast.hdrPFast = 15 := by decide
                                have hmul := Nat.mul_le_mul_left rviW hcnt1
                                rw [Nat.mul_add, Nat.mul_one] at hmul
                                dsimp only at hc0 hc1 ⊢; omega
                              · simp only [Prod.mk.injEq] at hcall; obtain ⟨rfl, rfl⟩ := hcall
                                simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; exact absurd rfl hg.2
                            | «break» | «continue» | error =>
                              simp only [Prod.mk.injEq] at hcall; obtain ⟨rfl, rfl⟩ := hcall
                              simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; exact absurd rfl hg.2
                            | timeOut =>
                              simp only [Prod.mk.injEq] at hcall; obtain ⟨rfl, rfl⟩ := hcall
                              simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; exact absurd rfl hg.1
                            | exception eid ev' =>
                              simp only [Prod.mk.injEq] at hcall; obtain ⟨rfl, rfl⟩ := hcall
                              simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all
                              have hc1 := rvi_callee_split (P + a) b _ bdy1 cl1 rs1 hlk1 st1 hst1_ctx rfl rfl (by rw [h1]; exact hg)
                              rw [h1] at hc1; simp only [isRet, Bool.false_eq_true, ↓reduceIte] at hc1
                              dsimp only [isRet]; simp only [Bool.false_eq_true, ↓reduceIte]
                              have hrviW : rviW = 21 := by decide
                              have hhdr : Rlp.HdrFast.hdrPFast = 15 := by decide
                              have hmul := Nat.mul_le_mul_left rviW hcnt1
                              rw [Nat.mul_add, Nat.mul_one] at hmul
                              dsimp only [emptyLocalsHOLFinite] at hc0 hc1 ⊢; omega
                            | finalFfi ef =>
                              simp only [Prod.mk.injEq] at hcall; obtain ⟨rfl, rfl⟩ := hcall
                              simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all
                              have hc1 := rvi_callee_split (P + a) b _ bdy1 cl1 rs1 hlk1 st1 hst1_ctx rfl rfl (by rw [h1]; exact hg)
                              rw [h1] at hc1; simp only [isRet, Bool.false_eq_true, ↓reduceIte] at hc1
                              dsimp only [isRet]; simp only [Bool.false_eq_true, ↓reduceIte]
                              have hrviW : rviW = 21 := by decide
                              have hhdr : Rlp.HdrFast.hdrPFast = 15 := by decide
                              have hmul := Nat.mul_le_mul_left rviW hcnt1
                              rw [Nat.mul_add, Nat.mul_one] at hmul
                              dsimp only [emptyLocalsHOLFinite] at hc0 hc1 ⊢; omega
              · simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; exact absurd rfl hg.2
            | «break» | «continue» | error => simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; exact absurd rfl hg.2
            | timeOut => simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; exact absurd rfl hg.1
            | exception _ _ | finalFfi _ =>
              simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all
              have hc0 := (Rlp.HdrFast.hdr_callee_fast _ bdy0 cl0 rs0 hlk0 st0 hst0_ctx (by rw [h0]; exact hg)).1
              rw [h0] at hc0; dsimp only [emptyLocalsHOLFinite, isRet] at hc0 ⊢
              simp only [Bool.false_eq_true, ↓reduceIte]
              have hhdr : Rlp.HdrFast.hdrPFast = 15 := by decide
              omega

/-! ## 4. Zero-slack `rlp_list_count` under `L ≤ Hspan`: `23 * Hspan + 22` -/

theorem costP_while_pot_split_aux {X : Ctx 64} {I : PanSemStateFiniteExact 64 σ → Prop}
    {c : ExpHOL 64} {body : ProgHOL 64}
    (Φ : PanSemStateFiniteExact 64 σ → Nat) (A C_cont C_exit : Nat)
    (hnb : ∀ s : PanSemStateFiniteExact 64 σ, (evaluateHOLFiniteState s body).1 ≠ some .break)
    (hclk : ∀ s, I s → I (decClockHOLFinite s)) (hΦclk : ∀ s, Φ (decClockHOLFinite s) = Φ s)
    (hstep : ∀ s, InCtx s X → I s → CondTrue s c → ∃ g, g ≤ Φ s ∧
      (Good (evaluateHOLFiniteState s body).1 →
        s.clock ≤ (evaluateHOLFiniteState s body).2.clock +
          (if isContRes (evaluateHOLFiniteState s body).1
           then A * g + C_cont else A * g + C_exit)) ∧
      Hoare σ X (fun t => t = s) body (fun r t => r = none ∨ r = some .continue →
        I t ∧ 1 ≤ g ∧ Φ t + g ≤ Φ s)) :
    ∀ n (s : PanSemStateFiniteExact 64 σ), InCtx s X → I s → Φ s < n →
      Good (evaluateHOLFiniteState s (.while c body)).1 →
      s.clock ≤ (evaluateHOLFiniteState s (.while c body)).2.clock +
        ((A + C_cont + 1) * Φ s + C_exit + 1) := by
  intro n
  induction n with
  | zero => intro s _ _ h; omega
  | succ n ih =>
    intro s hs hi hΦ hto
    revert hto
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.while c body)]
    dsimp only
    split
    · rename_i w hw
      split
      · rename_i hne
        have hcond : CondTrue s c := ⟨w, hw, hne⟩
        split
        · intro hto; exact absurd rfl hto.1
        · rename_i hclock
          have hdecs : InCtx (decClockHOLFinite s) X := hs
          have hcl : (decClockHOLFinite s).clock + 1 = s.clock := by
            simp [decClockHOLFinite]; omega
          obtain ⟨g, hgΦ, hcost, hhoare⟩ := hstep (decClockHOLFinite s) hdecs (hclk s hi)
            (Inv.condTrue_decClock.mpr hcond)
          rw [hΦclk] at hgΦ hhoare
          have hctx := inCtx_eval hdecs body
          cases ho : (evaluateHOLFiniteState (decClockHOLFinite s) body).1 with
          | none =>
            simp only []
            intro hto
            have b1 := hcost (by rw [ho]; simp [Good])
            rw [ho] at b1; dsimp only [isContRes] at b1; simp only [↓reduceIte] at b1
            have hp := hhoare _ hdecs rfl (by rw [ho]; trivial)
            rw [ho] at hp
            obtain ⟨hI', hg1, hle⟩ := hp (Or.inl rfl)
            have r1 := ih _ hctx hI' (by omega) hto
            have hstep_le : A * g + C_cont + (A + C_cont + 1) * Φ (evaluateHOLFiniteState (decClockHOLFinite s) body).2 + 1 ≤
                (A + C_cont + 1) * Φ s := by
              have h1 := Nat.mul_le_mul_left (A + C_cont + 1) hle
              rw [Nat.mul_add] at h1
              have h2 : (A + C_cont + 1) * g = A * g + (C_cont + 1) * g := by ring
              have h3 := Nat.mul_le_mul_left (C_cont + 1) hg1
              omega
            omega
          | some r =>
            cases r with
            | «continue» =>
              simp only []
              intro hto
              have b1 := hcost (by rw [ho]; simp [Good])
              rw [ho] at b1; dsimp only [isContRes] at b1; simp only [↓reduceIte] at b1
              have hp := hhoare _ hdecs rfl (by rw [ho]; trivial)
              rw [ho] at hp
              obtain ⟨hI', hg1, hle⟩ := hp (Or.inr rfl)
              have r1 := ih _ hctx hI' (by omega) hto
              have hstep_le : A * g + C_cont + (A + C_cont + 1) * Φ (evaluateHOLFiniteState (decClockHOLFinite s) body).2 + 1 ≤
                  (A + C_cont + 1) * Φ s := by
                have h1 := Nat.mul_le_mul_left (A + C_cont + 1) hle
                rw [Nat.mul_add] at h1
                have h2 : (A + C_cont + 1) * g = A * g + (C_cont + 1) * g := by ring
                have h3 := Nat.mul_le_mul_left (C_cont + 1) hg1
                omega
              omega
            | «break» => exact absurd ho (hnb _)
            | _ =>
              simp only []
              intro hto
              have b1 := hcost (by rw [ho]; exact hto)
              rw [ho] at b1; dsimp only [isContRes] at b1; simp only [Bool.false_eq_true, ↓reduceIte] at b1
              have h0 := Nat.mul_le_mul_left A hgΦ
              have e : (A + C_cont + 1) * Φ s = A * Φ s + (C_cont + 1) * Φ s := by ring
              omega
      · intro _; dsimp only; omega
    · intro _; dsimp only; omega

theorem lc_step_split :
    ∀ s : PanSemStateFiniteExact 64 σ, InCtx s guestCtx → LcI s → CondTrue s countCond →
      ∃ g, g ≤ lcPhi guestCtx.memaddrs s ∧
        (Good (evaluateHOLFiniteState s countLoopBody).1 →
          s.clock ≤ (evaluateHOLFiniteState s countLoopBody).2.clock +
            (if isContRes (evaluateHOLFiniteState s countLoopBody).1
             then rviW * g + 1 else rviW * g + 21)) ∧
        Hoare σ guestCtx (fun t => t = s) countLoopBody (fun r t => r = none ∨ r = some .continue →
          LcI t ∧ 1 ≤ g ∧ lcPhi guestCtx.memaddrs t + g ≤ lcPhi guestCtx.memaddrs s) := by
  intro s hs ⟨⟨O, ho, hOL⟩, C, hc⟩ hcond
  obtain ⟨w, hw, hw0⟩ := hcond
  obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
  rw [ev_lw ho] at hx; cases hx
  have hly : s.locals.lookup (nm "len") = some (.val (.word y)) := hy
  have hwl : wl s (nm "len") = y := wl_of hly
  have hOy : O.toNat < y.toNat := by
    simp only [wordCmpHOL, decide_eq_true_eq, BitVec.lt_def] at hxy; exact hxy
  set P := wl s (nm "p") with hP
  set L' := y - O with hL'
  have hL'n : L'.toNat = y.toNat - O.toNat := by
    rw [hL', BitVec.toNat_sub_of_le (by rw [BitVec.le_def]; omega)]
  set T := (Mpt.Leaves.itot s.memory s.be (P + O)).toNat with hT
  have hΦs : lcPhi guestCtx.memaddrs s = cnt guestCtx.memaddrs (P + O) L'.toNat := by
    unfold lcPhi; rw [wl_of ho, hwl, hL'n]
  refine ⟨cnt guestCtx.memaddrs (P + O) (min T L'.toNat), ?_, ?_, ?_⟩
  · rw [hΦs]; exact cnt_mono_n _ _ (Nat.min_le_right _ _)
  · intro hg
    cases hev_all : evaluateHOLFiniteState s countLoopBody with
    | mk r_all t_all =>
      rw [hev_all] at hg; dsimp only at hg ⊢
      unfold countLoopBody at hev_all
      rw [evaluateHOLFiniteState_eq_evaluate_def s (.decCall (nm "total") _ _ _ _)] at hev_all
      dsimp only at hev_all
      split at hev_all
      · simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; omega
      · rename_i vs hvs
        have hvs' : vs = [.val (.word (P + O)), .val (.word L')] := by
          change evs s _ = _ at hvs
          obtain ⟨x1, r1, rfl, e1, h1'⟩ := evs_cons_inv hvs
          obtain ⟨x2, r2, rfl, e2, h2'⟩ := evs_cons_inv h1'
          rw [evs_nil] at h2'; cases h2'
          obtain ⟨a1, b1, ha1, hb1, rfl⟩ := Inv.ev_add2_inv e1
          rw [ev_lw ho] at hb1; cases hb1
          have hp : s.locals.lookup (nm "p") = some (.val (.word a1)) := ha1
          have hPa : P = a1 := by rw [hP, wl_of hp]
          subst hPa
          rw [ev_sub2 (ev_lw hly) (ev_lw ho)] at e2; cases e2; rfl
        subst hvs'
        rw [hs.1] at hev_all
        split at hev_all
        · simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; omega
        · rename_i bdy cl rs hlk
          split at hev_all
          · simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; exact absurd rfl hg.1
          · rename_i hclk0
            set st0 := callEntryStateHOLFinite s cl
            have hst0_ctx : InCtx st0 guestCtx := hs
            have hst0_clk : st0.clock + 1 = s.clock := by simp [st0, callEntryStateHOLFinite]; omega
            have hT0 : (Mpt.Leaves.itot st0.memory st0.be (P + O)).toNat = T := hT.symm
            cases h0 : evaluateHOLFiniteState st0 bdy with
            | mk r0 t0 =>
              rw [h0] at hev_all; dsimp only at hev_all
              cases r0 with
              | none => simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; exact absurd rfl hg.2
              | some r0' =>
                cases r0' with
                | returned v =>
                  dsimp only at hev_all
                  split at hev_all
                  · have hc0 := total_callee_split (P + O) L' T _ bdy cl rs hlk st0 hst0_ctx rfl rfl hT0 (by rw [h0]; simp [Good])
                    rw [h0] at hc0; simp only [isRet, ↓reduceIte] at hc0
                    have ht0_ctx : InCtx t0 guestCtx := by have := inCtx_eval hst0_ctx bdy; rw [h0] at this; exact this
                    have htail : Cost σ guestCtx (.seq (.assign .local (nm "off") (.op .add [lv (nm "off"), lv (nm "total")])) (.assign .local (nm "count") (.op .add [lv (nm "count"), cw 1]))) 0 :=
                      (cost_seq (cost_assign _ _ _) (cost_assign _ _ _)).mono (by omega)
                    have htail_res : (evaluateHOLFiniteState (setVarHOLFinite (nm "total") v { t0 with locals := s.locals })
                        (.seq (.assign .local (nm "off") (.op .add [lv (nm "off"), lv (nm "total")]))
                          (.assign .local (nm "count") (.op .add [lv (nm "count"), cw 1])))).1 = r_all :=
                      congrArg Prod.fst hev_all
                    have htail_clk : (evaluateHOLFiniteState (setVarHOLFinite (nm "total") v { t0 with locals := s.locals })
                        (.seq (.assign .local (nm "off") (.op .add [lv (nm "off"), lv (nm "total")]))
                          (.assign .local (nm "count") (.op .add [lv (nm "count"), cw 1])))).2.clock = t_all.clock :=
                      congrArg (fun p => p.2.clock) hev_all
                    have hc2 := (htail (setVarHOLFinite (nm "total") v { t0 with locals := s.locals }) ht0_ctx (by rw [htail_res]; exact hg)).1
                    rw [htail_clk] at hc2
                    dsimp only [setVarHOLFinite] at hc0 hc2 ⊢
                    cases isContRes r_all <;> simp only [Bool.false_eq_true, ↓reduceIte] <;> omega
                  · simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; exact absurd rfl hg.2
                | «break» | «continue» | error => simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; exact absurd rfl hg.2
                | timeOut => simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all; exact absurd rfl hg.1
                | exception _ _ | finalFfi _ =>
                  simp only [Prod.mk.injEq] at hev_all; obtain ⟨rfl, rfl⟩ := hev_all
                  have hc0 := total_callee_split (P + O) L' T _ bdy cl rs hlk st0 hst0_ctx rfl rfl hT0 (by rw [h0]; exact hg)
                  rw [h0] at hc0; simp only [isRet, Bool.false_eq_true, ↓reduceIte] at hc0
                  dsimp only [isContRes, emptyLocalsHOLFinite] at hc0 ⊢
                  simp only [Bool.false_eq_true, ↓reduceIte]; omega
  · refine hoare_decCallS (total_ret guestCtx_code) ?_
    intro t _ ht vs hvs callee v st hR _ _
    cases ht
    obtain ⟨x1, r1, rfl, e1, h1'⟩ := evs_cons_inv hvs
    obtain ⟨x2, r2, rfl, e2, h2'⟩ := evs_cons_inv h1'
    rw [evs_nil] at h2'; cases h2'
    obtain ⟨a1, b1, ha1, hb1, rfl⟩ := Inv.ev_add2_inv e1
    rw [ev_lw ho] at hb1; cases hb1
    have hp : s.locals.lookup (nm "p") = some (.val (.word a1)) := ha1
    have hPa : P = a1 := by rw [hP, wl_of hp]
    subst hPa
    rw [ev_sub2 (ev_lw hly) (ev_lw ho)] at e2; cases e2
    obtain ⟨T', rfl, hT', hT1, hTL, hhit⟩ := hR _ rfl (P + O) L' rfl
    have hTT : T'.toNat = T := by rw [hT, hT']; rfl
    have hmin : min T L'.toNat = T := Nat.min_eq_left (by omega)
    let s1 := setVarHOLFinite (nm "total") (.val (.word T')) { st with locals := s.locals }
    have k1 : ∀ x, x ≠ nm "total" → s1.locals.lookup x = s.locals.lookup x := fun x hx =>
      (lk_set_ne _ _ (Ne.symm hx)).trans rfl
    refine hoare_seq (R := fun r u => r = none ∧ u = setVarHOLFinite (nm "off") (.val (.word (O + T'))) s1) ?_
      (fun _ _ _ hr _ h => absurd h.1 hr) ?_
    · refine hoare_assign fun u _ hu v' hv' _ => ⟨rfl, ?_⟩
      subst hu
      have ho1 : s1.locals.lookup (nm "off") = some (.val (.word O)) := (k1 _ (by decide)).trans ho
      have ht1 : s1.locals.lookup (nm "total") = some (.val (.word T')) := lk_set_self _ _ _
      rw [ev_add2 (ev_lw ho1) (ev_lw ht1)] at hv'; cases hv'; rfl
    · refine hoare_assign fun u _ ⟨_, hu⟩ v' hv' _ => ?_
      subst hu
      intro _
      set u := setVarHOLFinite (nm "off") (.val (.word (O + T'))) s1 with hu
      have hcu : u.locals.lookup (nm "count") = some (.val (.word C)) := by
        rw [hu, lk_set_ne _ _ (by decide)]; exact (k1 _ (by decide)).trans hc
      rw [ev_add2 (ev_lw hcu) (ev_cw _ 1)] at hv'; cases hv'
      set w := setVarHOLFinite (nm "count") (.val (.word (C + BitVec.ofNat 64 1))) u with hw'
      have hOT : (O + T').toNat = O.toNat + T := by
        rw [BitVec.toNat_add, hTT, Nat.mod_eq_of_lt (by have := y.isLt; omega)]
      have lw : ∀ x, x ≠ nm "count" → x ≠ nm "off" → x ≠ nm "total" →
          (w.locals.resVarEq (nm "total", s.locals.lookup (nm "total"))).lookup x = s.locals.lookup x := by
        intro x h1 h2 h3
        rw [lookup_resVarEq_ne _ _ (Ne.symm h3), hw', lk_set_ne _ _ (Ne.symm h1), hu, lk_set_ne _ _ (Ne.symm h2)]
        exact k1 x h3
      have woff : (w.locals.resVarEq (nm "total", s.locals.lookup (nm "total"))).lookup (nm "off") =
          some (.val (.word (O + T'))) := by
        rw [lookup_resVarEq_ne _ _ (by decide), hw', lk_set_ne _ _ (by decide), hu]; exact lk_set_self _ _ _
      have wcnt : (w.locals.resVarEq (nm "total", s.locals.lookup (nm "total"))).lookup (nm "count") =
          some (.val (.word (C + BitVec.ofNat 64 1))) := by
        rw [lookup_resVarEq_ne _ _ (by decide), hw']; exact lk_set_self _ _ _
      have wlen := lw (nm "len") (by decide) (by decide) (by decide)
      have wp := lw (nm "p") (by decide) (by decide) (by decide)
      refine ⟨⟨⟨O + T', woff, ?_⟩, _, wcnt⟩, ?_, ?_⟩
      · unfold wl; rw [wlen, hly]; simp only; omega
      · rw [hmin]
        have e : T = 1 + (T - 1) := by omega
        rw [e, cnt_add, cnt_one _ _ hhit]; omega
      · have hΦt : lcPhi guestCtx.memaddrs { w with locals := w.locals.resVarEq (nm "total", s.locals.lookup (nm "total")) } =
            cnt guestCtx.memaddrs (P + (O + T')) (y.toNat - (O + T').toNat) := by
          unfold lcPhi
          rw [wl_of (wp.trans hp), wl_of woff, wl_of (wlen.trans hly)]
        rw [hΦt, hΦs, hmin]
        have e : L'.toNat = T + (L'.toNat - T) := by omega
        conv => rhs; rw [e, cnt_add]
        have e2 : P + (O + T') = P + O + BitVec.ofNat 64 T := by
          rw [← hTT, BitVec.ofNat_toNat, BitVec.setWidth_eq, BitVec.add_assoc]
        rw [e2, hOT, show y.toNat - (O.toNat + T) = L'.toNat - T by omega]
        omega

def Hspan : Nat := InitECandidate.Solver.MemSafe.heapEnd - InitECandidate.Solver.MemSafe.heapBase

def bLcFast : Nat := (rviW + 1 + 1) * Hspan + 21 + 1

def LenHspan (vs : List (ValueHOL 64)) (_ : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ P L : BitVec 64, vs = [.val (.word P), .val (.word L)] ∧ L.toNat ≤ Hspan

/-- **Zero-slack `rlp_list_count(P, L)` under `L ≤ Hspan`**: `23 * Hspan + 22 = 5,788,139,542`! -/
theorem lc_callee_hspan_fast : Inv.CalleeCostP σ guestCtx (nm "rlp_list_count") LenHspan bLcFast := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, rfl, -, -, hA, hB⟩ := lookupCode_two code_rlp_list_count (by decide) hl
  unfold countBody bLcFast
  refine Inv.costP_dec fun s _ ⟨hloc, P, L, hvs, hL⟩ v hv _ => ?_
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl⟩ := hvs
  rw [ev_cw] at hv; cases hv
  refine Inv.costP_dec fun s' _ hs' v hv _ => ?_
  subst hs'
  rw [ev_cw] at hv; cases hv
  refine Inv.costP_seq (Bb := 0) (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_return _))
  intro t ht hteq hgood
  subst hteq
  set s0 := setVarHOLFinite (nm "off") (.val (.word (BitVec.ofNat 64 0)))
    (setVarHOLFinite (nm "count") (.val (.word (BitVec.ofNat 64 0))) s)
  have hI : LcI s0 := by
    refine ⟨⟨BitVec.ofNat 64 0, lk_set_self _ _ _, by simp⟩, BitVec.ofNat 64 0, ?_⟩
    rw [lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
  have hPhi : lcPhi guestCtx.memaddrs s0 ≤ Hspan := by
    unfold lcPhi
    have hlen : s0.locals.lookup (nm "len") = some (.val (.word L)) := by
      rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), hloc]; exact hB
    rw [wl_of hlen, wl_of (lk_set_self _ _ _)]
    have := cnt_le_n guestCtx.memaddrs (wl s0 (nm "p") + BitVec.ofNat 64 0)
      (L.toNat - (BitVec.ofNat 64 0).toNat)
    have h0 : (BitVec.ofNat 64 0).toNat = 0 := rfl
    omega
  have haux := costP_while_pot_split_aux (X := guestCtx) (I := LcI) (c := countCond) (body := countLoopBody)
    (lcPhi guestCtx.memaddrs) rviW 1 21 countLoopBody_noBrk (fun _ h => h) (fun _ => rfl)
    lc_step_split (lcPhi guestCtx.memaddrs s0 + 1) s0 ht hI (Nat.lt_succ_self _) hgood
  have hmul := Nat.mul_le_mul_left (rviW + 1 + 1) hPhi
  omega

#eval ("rviW", rviW)
#eval ("bLcFast", bLcFast)

end InitECandidate.Solver.Rlp.LcFast

#print axioms InitECandidate.Solver.Rlp.LcFast.lc_callee_hspan_fast
