import InitECandidate.Solver.Bnm.RlpPutFast
import InitECandidate.Solver.Walk.HFind23
import InitECandidate.Solver.Band.Rules

/-!
# Tight unconditional bound for `encode_account`

`encode_account(nonce, balance, storage_root, code_hash, out)` calls `rlp_encode_word` (cost `20`),
four `st_be64` calls (cost `3` each), scans `while z <+ 32` (at most `33` ticks), and calls
`rlp_encode_bytes` three times (`44,023,414,876` each via `Walk.hFind23`).
Total cost: `132,070,244,701` (down `140 million×` from `18,446,744,240,139,534,710`).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 400000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Band7.EncodeAccountFast
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe

variable {σ : Type}

private def gv (s : String) : ExpHOL 64 := .var .global (nm s)
private def callV (f : String) (args : List (ExpHOL 64)) : ProgHOL 64 :=
  .call (some (none, none)) (nm f) args

def eaParams : List (MlS × ShapeHOL) :=
  [(nm "nonce", .one), (nm "balance", .comb [.one, .one, .one, .one]),
   (nm "storage_root", .one), (nm "code_hash", .one), (nm "out", .one)]

def eaLoopCond : ExpHOL 64 :=
  .cmp .lower (lv (nm "z")) (cw 32)

def eaLoopBody : ProgHOL 64 :=
  .seq
    (.ite (.cmp .notEqual (.loadByte (.op .add [gv "mpt_hash_scratch", lv (nm "z")])) (cw 0))
      .break .skip)
    (.assign .local (nm "z") (.op .add [lv (nm "z"), cw 1]))

def eaTail : ProgHOL 64 :=
  .decCall (nm "wb") .one (nm "rlp_encode_bytes")
    [.op .add [lv (nm "out"), lv (nm "off")],
     .op .add [gv "mpt_hash_scratch", lv (nm "z")],
     .op .sub [cw 32, lv (nm "z")]]
    (.seq (.assign .local (nm "off") (.op .add [lv (nm "off"), lv (nm "wb")]))
      (.decCall (nm "wsl") .one (nm "rlp_encode_bytes")
        [.op .add [lv (nm "out"), lv (nm "off")], lv (nm "storage_root"), cw 32]
        (.seq (.assign .local (nm "off") (.op .add [lv (nm "off"), lv (nm "wsl")]))
          (.decCall (nm "wc") .one (nm "rlp_encode_bytes")
            [.op .add [lv (nm "out"), lv (nm "off")], lv (nm "code_hash"), cw 32]
            (.seq (.assign .local (nm "off") (.op .add [lv (nm "off"), lv (nm "wc")]))
              (.seq (.storeByte (lv (nm "out")) (cw 248))
                (.seq (.storeByte (.op .add [lv (nm "out"), cw 1]) (.op .sub [lv (nm "off"), cw 2]))
                  (.return (lv (nm "off"))))))))))

def eaBody : ProgHOL 64 :=
  .dec (nm "off") .one (cw 2)
    (.decCall (nm "w") .one (nm "rlp_encode_word")
      [.op .add [lv (nm "out"), lv (nm "off")], lv (nm "nonce")]
      (.seq (.assign .local (nm "off") (.op .add [lv (nm "off"), lv (nm "w")]))
        (.seq (callV "st_be64" [gv "mpt_hash_scratch", .rfield 3 (lv (nm "balance"))])
          (.seq (callV "st_be64" [.op .add [gv "mpt_hash_scratch", cw 8], .rfield 2 (lv (nm "balance"))])
            (.seq (callV "st_be64" [.op .add [gv "mpt_hash_scratch", cw 16], .rfield 1 (lv (nm "balance"))])
              (.seq (callV "st_be64" [.op .add [gv "mpt_hash_scratch", cw 24], .rfield 0 (lv (nm "balance"))])
                (.dec (nm "z") .one (cw 0)
                  (.seq (.while eaLoopCond eaLoopBody) eaTail))))))))

set_option maxHeartbeats 0 in
theorem entry_encode_account :
    fnEntry Guest.Software.guestFn_encode_account = (nm "encode_account", eaParams, eaBody, .one) := by
  conv => lhs; cbv
  conv => rhs; cbv

theorem code_encode_account :
    guestCode (nm "encode_account") = some (eaParams, eaBody, .one) :=
  code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 294) (by decide)) ⟨_, rfl⟩
    entry_encode_account

private theorem eaLoop_cost : Cost σ guestCtx eaLoopBody 0 := by
  unfold eaLoopBody
  exact cost_seq (cost_ite cost_break cost_skip) (cost_assign _ _ _)

private theorem eaLoop_steps : Steps σ (nm "z") (stepFun true) eaLoopBody :=
  stepsB_sound (nm "z") true eaLoopBody (by decide_cbv)

private def IZ (s : State σ) : Prop :=
  ∃ Z : BitVec 64, s.locals.lookup (nm "z") = some (.val (.word Z)) ∧ Z.toNat ≤ 32

private def muZ (s : State σ) : Nat :=
  match s.locals.lookup (nm "z") with
  | some (.val (.word Z)) => 32 - Z.toNat
  | _ => 0

private theorem eaLoop_cond_lt {Z : BitVec 64} {s : State σ}
    (hz : s.locals.lookup (nm "z") = some (.val (.word Z)))
    (hc : CondTrue s eaLoopCond) : Z.toNat < 32 := by
  obtain ⟨v, hv, hv0⟩ := hc
  obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hv hv0
  rw [ev_lv, hz] at hx; cases hx
  rw [ev_cw] at hy; cases hy
  simp only [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, decide_eq_true_eq, BitVec.lt_def] at hxy
  exact hxy

private theorem eaWhile_cost :
    Inv.CostP σ guestCtx IZ (.while eaLoopCond eaLoopBody) ((32 + 1) * (0 + 1)) := by
  have hsucc : ∀ Z : BitVec 64, Z.toNat < 32 → (Z + 1).toNat = Z.toNat + 1 := by
    intro Z hZ
    rw [BitVec.toNat_add, show (1 : BitVec 64).toNat = 1 from rfl, Nat.mod_eq_of_lt (by omega)]
  refine Inv.costP_while muZ 32 (fun _ h => h) (fun _ => rfl) (Inv.costP_of_cost eaLoop_cost) ?_ ?_ ?_
  · intro s _ ⟨⟨Z, hz, _⟩, hc⟩ _ hexit
    have hlt := eaLoop_cond_lt hz hc
    have hz' := eaLoop_steps s Z hz hexit
    simp only [stepFun, if_true] at hz'
    exact ⟨Z + 1, hz', by rw [hsucc Z hlt]; omega⟩
  · intro s _ ⟨Z, hz, _⟩ _
    simp only [muZ, hz]; omega
  · intro k s _ ⟨⟨Z, hz, _⟩, hc, hk⟩ _ hexit
    have hlt := eaLoop_cond_lt hz hc
    have hz' := eaLoop_steps s Z hz hexit
    simp only [stepFun, if_true] at hz'
    subst hk
    simp only [muZ, hz', hz, hsucc Z hlt]; omega

abbrev bEncodeAccountFast : Nat := 1 + 20 + 4 * (1 + 3) + 33 + 3 * (1 + 44023414876)

theorem encode_account_cost_fast : CalleeCost σ guestCtx (nm "encode_account") bEncodeAccountFast := by
  intro vs actual callee rs lookup
  obtain ⟨ps, hc⟩ := SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_encode_account] at hc
  have hb : actual = eaBody := (congrArg (fun e => e.2.1) (Option.some.inj hc)).symm
  rw [hb]
  have hst : CalleeCost σ guestCtx (nm "st_be64") 3 :=
    calleeCost_of_tbl (Shards.finalState_sound_guest (σ := σ)).1 (by decide_cbv)
  have hstCall : ∀ args, Cost σ guestCtx (callV "st_be64" args) (1 + 3 + 0) := fun args =>
    cost_call (Bh := 0) hst (by intro _ _ _ _ h; cases h)
  have hrew : CalleeCost σ guestCtx (nm "rlp_encode_word") 20 :=
    InitECandidate.Solver.Bnm.RlpPutFast.rlp_encode_word_cost
  have hreb : CalleeCost σ guestCtx (nm "rlp_encode_bytes") 44023414876 :=
    InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv)
  have hTail : Cost σ guestCtx eaTail (3 * (1 + 44023414876)) := by
    unfold eaTail
    refine (cost_decCall hreb (cost_seq (cost_assign _ _ _)
      (cost_decCall hreb (cost_seq (cost_assign _ _ _)
        (cost_decCall hreb (cost_seq (cost_assign _ _ _)
          (cost_seq (cost_storeByte _ _) (cost_seq (cost_storeByte _ _) (cost_return _))))))))).mono ?_
    omega
  have hZ : Cost σ guestCtx (.dec (nm "z") .one (cw 0) (.seq (.while eaLoopCond eaLoopBody) eaTail))
      (33 + 3 * (1 + 44023414876)) := by
    apply Inv.cost_of_costP_true
    refine Inv.costP_dec fun s _ _ v hv _ => ?_
    rw [ev_cw] at hv; cases hv
    refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost hTail)
    refine eaWhile_cost.pre ?_
    rintro t _ rfl
    exact ⟨0, lk_set_self _ _ _, by decide⟩
  unfold eaBody
  exact (cost_dec (cost_decCall hrew (cost_seq (cost_assign _ _ _)
    (cost_seq (hstCall _) (cost_seq (hstCall _) (cost_seq (hstCall _) (cost_seq (hstCall _) hZ))))))).mono
    (by unfold bEncodeAccountFast; omega)

#eval ("bEncodeAccountFast", bEncodeAccountFast)
#print axioms encode_account_cost_fast

end InitECandidate.Solver.Band7.EncodeAccountFast
