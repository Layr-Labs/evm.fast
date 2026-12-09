import InitECandidate.Solver.Bnm.Al3
import InitECandidate.Solver.Walk.H23A

/-!
# Tight bounds for `tx_put_blob_hashes` and `tx_put_authorizations`

* `tx_put_blob_hashes`: single loop `while i <+ n { w = rlp_encode_bytes(p, buf + i * 32, 32); p += w; i += 1 }`,
  priced via `call_reb_small` (`16411`) and `cost_while_hit_div (k := 32)` (`~1.76 × 10^13`, was `3.17 × 10^30`).
* `tx_put_authorizations`: single loop `while i <+ n { var a = recs + i * 120; var pl = auth_payload_len(a); ... }`,
  where `auth_payload_len(a)` loads `a + 0`, so every completed iteration hits `recs + i * 120` (stride `120`),
  priced via `Walk.cost_guest_costAH23` (`4.85 × 10^11`) and `cost_while_hit_div (k := 120)`
  (`~4.29 × 10^21`, was `1.84 × 10^31`).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Bnm.TxPutFast
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type}

/-! ## `tx_put_blob_hashes` -/

def tbhLoopBody : ProgHOL 64 :=
  .seq (.call (some (some (.local, nm "w"), none)) (nm "rlp_encode_bytes")
          [.var .local (nm "p"),
           .op .add [.var .local (nm "buf"), .panop .mul [.var .local (nm "i"), cw 32]],
           cw 32])
    (.seq (.assign .local (nm "p") (.op .add [.var .local (nm "p"), .var .local (nm "w")]))
          (.assign .local (nm "i") (.op .add [.var .local (nm "i"), cw 1])))

def tbhBody : ProgHOL 64 :=
  .decCall (nm "w") .one (nm "rlp_encode_list_header")
    [.var .local (nm "dst"), .panop .mul [cw 33, .var .local (nm "n")]]
    (.dec (nm "p") .one (.op .add [.var .local (nm "dst"), .var .local (nm "w")])
      (.dec (nm "i") .one (cw 0)
        (.seq (.while (.cmp .lower (.var .local (nm "i")) (.var .local (nm "n"))) tbhLoopBody)
              (.return (.op .sub [.var .local (nm "p"), .var .local (nm "dst")])))))

theorem code_tbh : guestCode (nm "tx_put_blob_hashes") =
    some ([(nm "dst", .one), (nm "buf", .one), (nm "n", .one)], tbhBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_tx_put_blob_hashes =
      (nm "tx_put_blob_hashes", [(nm "dst", .one), (nm "buf", .one), (nm "n", .one)], tbhBody, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 323) (by decide)) ⟨_, rfl⟩ h

theorem tbh_body_cost : Cost σ guestCtx tbhLoopBody 16411 := by
  unfold tbhLoopBody
  exact Cost.mono (cost_seq (call_reb_small (by decide) _ (by intro _ _ h; cases h))
    (cost_seq (cost_assign _ _ _) (cost_assign _ _ _))) (by decide)

theorem tbh_hits : HitsAt (σ := σ) (nm "buf") (nm "i") 32 tbhLoopBody := by
  intro t ht hc
  unfold tbhLoopBody at hc
  have h1 := seq_completes (noCont_call (fun _ _ _ _ h => by cases h)) hc
  have H : Hoare σ guestCtx (fun s => s = t)
      (.call (some (some (.local, nm "w"), none)) (nm "rlp_encode_bytes")
        [.var .local (nm "p"),
         .op .add [.var .local (nm "buf"), .panop .mul [.var .local (nm "i"), cw 32]],
         cw 32])
      (fun r _ => r = none → ∃ R I : BitVec 64, t.locals.lookup (nm "buf") = some (.val (.word R)) ∧
        t.locals.lookup (nm "i") = some (.val (.word I)) ∧
        Hit guestCtx.memaddrs (R + I * BitVec.ofNat 64 32)) := by
    refine hoare_callA (reb_spec guestCtx_code) ?_
    intro s _ hst vs hvs callee v st hR _ _ _
    subst hst
    obtain ⟨a, r1, rfl, -, h2⟩ := evs_cons_inv hvs
    obtain ⟨b, r2, rfl, hb, h3⟩ := evs_cons_inv h2
    obtain ⟨c, r3, rfl, hc', h4⟩ := evs_cons_inv h3
    rw [evs_nil] at h4; cases h4
    rw [ev_cw] at hc'; cases hc'
    obtain ⟨x, y, -, -, rfl⟩ := InitECandidate.Solver.Spec.Inv.ev_add2_inv hb
    obtain ⟨R, I, hR', hI', hW⟩ := stride_inv hb
    refine ⟨R, I, hR', hI', ?_⟩
    rw [← hW]
    exact hR v rfl (x + y) (BitVec.ofNat 64 32) rfl rfl (by decide)
  exact H t ht rfl (by rw [h1]; trivial) h1

abbrev tbhPrice : Nat := 1 + 21 + (W32 * (16411 + 1) + 0)

theorem tx_put_blob_hashes_cost : CalleeCost σ guestCtx (nm "tx_put_blob_hashes") tbhPrice := by
  intro vs actual callee rs hl
  obtain ⟨ps, hc⟩ := lookupCode_some hl
  rw [guestCtx_code, code_tbh] at hc
  have hact : actual = tbhBody := (congrArg (fun e => e.2.1) (Option.some.inj hc)).symm
  rw [hact]
  unfold tbhBody
  exact cost_decCall RlpSmall.rlp_encode_list_header_cost
    (cost_dec (cost_dec (cost_seq
      (cost_while_hit_div (base := nm "buf") (i := nm "i") (k := 32) (by decide) (by decide)
        tbh_body_cost tbh_hits (by decide_cbv) (by decide_cbv))
      (cost_return _))))

/-! ## `tx_put_authorizations` -/

private theorem load_comb4_hit {s : PanSemStateFiniteExact 64 σ} {x : MlS} {X : BitVec 64} {v : ValueHOL 64}
    (hx : s.locals.lookup x = some (.val (.word X)))
    (h : ev s (.load (.comb [.one, .one, .one, .one]) (.op .add [lv x, cw 0])) = some v) :
    s.memaddrs X := by
  have ha := ev_add2 (s := s) (ev_lw hx) (ev_cw s 0)
  simp only [ev, evalHOLExact] at h ha
  split at h
  · split at h
    · rename_i w hw
      rw [ha] at hw
      simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hw
      subst hw
      rw [BitVec.add_zero] at h
      by_contra hnot
      simp [memLoadHOLExact, memLoadsHOLExact, hnot] at h
    · simp at h
  · simp at h

theorem auth_payload_len_spec :
    FunSpec σ guestCtx (nm "auth_payload_len")
      (fun vs _ r _ => ∀ v, r = .returned v → ∀ A : BitVec 64, vs = [.val (.word A)] → Hit guestCtx.memaddrs A) := by
  intro vs body callee rs hl s hs hloc r hr v hrv A hvs
  subst hvs
  obtain ⟨rsh, hcode⟩ := declPair_valid (d := Guest.Software.guestFn_auth_payload_len)
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 324) (by decide)) ⟨_, rfl⟩
  rw [guestCtx_code] at hl
  have hcode' : guestCode (nm "auth_payload_len") =
      some ([(nm "a", .one)], (declPair Guest.Software.guestFn_auth_payload_len).2.2, rsh) := by
    have hps : (declPair Guest.Software.guestFn_auth_payload_len).2.1 = [(nm "a", .one)] := by
      conv => lhs; cbv
      conv => rhs; cbv
    have hnm : (declPair Guest.Software.guestFn_auth_payload_len).1 = nm "auth_payload_len" := by decide_cbv
    rw [← hnm, ← hps]; exact hcode
  obtain ⟨rfl, -, A', hAeq, -, hA⟩ := lookupCode_one hcode' hl
  simp only [List.cons.injEq, and_true] at hAeq
  subst hAeq
  have ha : s.locals.lookup (nm "a") = some (.val (.word A)) := by rw [hloc]; exact hA
  have hhead : ∃ rest, (declPair Guest.Software.guestFn_auth_payload_len).2.2 =
      .decCall (nm "lc") .one (nm "tx_u256_encoded_len")
        [.load (.comb [.one, .one, .one, .one]) (.op .add [lv (nm "a"), cw 0])] rest := by
    refine ⟨match (declPair Guest.Software.guestFn_auth_payload_len).2.2 with
            | .decCall _ _ _ _ r => r | _ => .skip, ?_⟩
    conv => lhs; cbv
    conv => rhs; cbv
  obtain ⟨rest, hbd⟩ := hhead
  rw [hbd] at hr
  rw [evaluateHOLFiniteState_eq_evaluate_def] at hr
  dsimp only at hr
  split at hr
  · rw [hrv] at hr; cases hr
  · rename_i vs1 hvs1
    obtain ⟨v1, r1, rfl, hv1, -⟩ := evs_cons_inv hvs1
    have hmem : s.memaddrs A := load_comb4_hit ha hv1
    exact Or.inl (hs.2.1 ▸ hmem)

def authLoopBody : ProgHOL 64 :=
  match (declPair Guest.Software.guestFn_tx_put_authorizations).2.2 with
  | .decCall _ _ _ _ (.decCall _ _ _ _ (.dec _ _ _ (.dec _ _ _ (.seq (.while _ b) _)))) => b
  | _ => .skip

theorem auth_body_cost : Cost σ guestCtx authLoopBody 485331305304 :=
  InitECandidate.Solver.Walk.cost_guest_costAH23 (by decide_cbv)

theorem auth_hits : HitsAt (σ := σ) (nm "recs") (nm "i") 120 authLoopBody := by
  have hstruct : ∃ rest, authLoopBody =
      .dec (nm "a") .one (.op .add [lv (nm "recs"), .panop .mul [lv (nm "i"), cw 120]])
        (.decCall (nm "pl") .one (nm "auth_payload_len") [lv (nm "a")] rest) := by
    refine ⟨match authLoopBody with | .dec _ _ _ (.decCall _ _ _ _ r) => r | _ => .skip, ?_⟩
    conv => lhs; cbv
    conv => rhs; cbv
  obtain ⟨rest, hbd⟩ := hstruct
  intro t ht hc
  rw [hbd] at hc
  obtain ⟨va, hva, hc1⟩ := TxAl.dec_completes hc
  obtain ⟨x, y, -, -, rfl⟩ := InitECandidate.Solver.Spec.Inv.ev_add2_inv hva
  obtain ⟨R, I, hR, hI, hW⟩ := stride_inv hva
  refine ⟨R, I, hR, hI, ?_⟩
  rw [← hW]
  -- Now decCall "auth_payload_len" [lv "a"] rest completed on setVar "a" (x+y) t
  set t1 := setVarHOLFinite (nm "a") (.val (.word (x + y))) t
  have ht1 : InCtx t1 guestCtx := ht
  have ha1 : t1.locals.lookup (nm "a") = some (.val (.word (x + y))) := lk_set_self _ _ _
  unfold Completes at hc1
  rw [evaluateHOLFiniteState_eq_evaluate_def] at hc1
  dsimp only at hc1
  have hevs : evs t1 [lv (nm "a")] = some [.val (.word (x + y))] := evs_cons (ev_lw ha1) evs_nil
  rw [show evalListHOLFinite t1 (h := fun a => Classical.propDecidable (t1.memaddrs a)) [lv (nm "a")] =
      some [.val (.word (x + y))] from hevs] at hc1
  dsimp only at hc1
  rw [ht1.1] at hc1
  split at hc1
  · rcases hc1 with h | h <;> simp at h
  · rename_i bd callee rs hl
    split at hc1
    · rcases hc1 with h | h <;> simp at h
    · cases ho : evaluateHOLFiniteState (callEntryStateHOLFinite t1 callee) bd with
      | mk r st =>
        rw [ho] at hc1
        dsimp only at hc1
        cases r with
        | none => rcases hc1 with h | h <;> simp at h
        | some rv =>
          cases rv with
          | returned v =>
            exact auth_payload_len_spec (σ := σ) [.val (.word (x + y))] bd callee rs hl
              (callEntryStateHOLFinite t1 callee) ht1 rfl (.returned v) (by rw [ho]) v rfl (x + y) rfl
          | _ => rcases hc1 with h | h <;> simp at h

abbrev W120 : Nat := (2 ^ 35 + 8) / 120 + 2

abbrev authPrice : Nat :=
  1 + 4150517416584649113825 + (1 + 21 + (W120 * (485331305304 + 1) + 0))

theorem tx_put_authorizations_cost : CalleeCost σ guestCtx (nm "tx_put_authorizations") authPrice := by
  intro vs actual callee rs hl
  obtain ⟨rsh, hcode⟩ := declPair_valid (d := Guest.Software.guestFn_tx_put_authorizations)
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 326) (by decide)) ⟨_, rfl⟩
  obtain ⟨ps, hc⟩ := lookupCode_some hl
  rw [guestCtx_code] at hc
  have hnm : (declPair Guest.Software.guestFn_tx_put_authorizations).1 = nm "tx_put_authorizations" := by decide_cbv
  rw [hnm] at hcode
  rw [hcode] at hc
  have hact : actual = (declPair Guest.Software.guestFn_tx_put_authorizations).2.2 :=
    (congrArg (fun e => e.2.1) (Option.some.inj hc)).symm
  rw [hact]
  have hbd : (declPair Guest.Software.guestFn_tx_put_authorizations).2.2 =
      .decCall (nm "total") .one (nm "auth_list_payload_len") [lv (nm "recs"), lv (nm "n")]
        (.decCall (nm "w") .one (nm "rlp_encode_list_header") [lv (nm "dst"), lv (nm "total")]
          (.dec (nm "p") .one (.op .add [lv (nm "dst"), lv (nm "w")])
            (.dec (nm "i") .one (cw 0)
              (.seq (.while (.cmp .lower (lv (nm "i")) (lv (nm "n"))) authLoopBody)
                    (.return (.op .sub [lv (nm "p"), lv (nm "dst")])))))) := by
    conv => lhs; cbv
    conv => rhs; cbv
  rw [hbd]
  exact cost_decCall (InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv))
    (cost_decCall RlpSmall.rlp_encode_list_header_cost
      (cost_dec (cost_dec (cost_seq
        (cost_while_hit_div (base := nm "recs") (i := nm "i") (k := 120) (by decide) (by decide)
          auth_body_cost auth_hits (by decide_cbv) (by decide_cbv))
        (cost_return _)))))

#print axioms tx_put_blob_hashes_cost
#print axioms tx_put_authorizations_cost

end InitECandidate.Solver.Bnm.TxPutFast
