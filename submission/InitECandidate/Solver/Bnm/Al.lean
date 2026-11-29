import InitECandidate.Solver.Bnm.Reb
import InitECandidate.Solver.TxAl.Cost
import InitECandidate.Solver.Tight.Prim

/-!
# `tx_put_access_list`: the storage-key loop is bounded by the memory domain

Inside each access-list record, `while j <+ ns { w = rlp_encode_bytes(p, keys + 32 j, 32); p = p + w; … }`:
a completed iteration's `rlp_encode_bytes` call returned with length `32`, so it read `keys + 32 j`
(`Bnm.reb_spec`), a mapped address moving by 32 (`Bnm.cost_while_hit`). The record body
(`TxAl.outerBody`) is priced statement by statement over the primitive table, the key loop by the rule:
`outerPrice2 ≈ 3.8 × 10^30` (was `2.04 × 10^39`, the key loop charged `2 ^ 64 + 1` iterations).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Bnm
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type}

def otS15 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.assign .local (nm "p") (ExpHOL.op .add [ExpHOL.var .local (nm "p"), ExpHOL.var .local (nm "w")])) (ProgHOL.assign .local (nm "j") (ExpHOL.op .add [ExpHOL.var .local (nm "j"), (cw 1)]))

def otS14 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.call (some (some (.local, (nm "w")), none)) (nm "rlp_encode_bytes") [ExpHOL.var .local (nm "p"), ExpHOL.op .add [ExpHOL.var .local (nm "keys"), ExpHOL.panop .mul [ExpHOL.var .local (nm "j"), (cw 32)]], (cw 32)]) otS15

def otS13 : ProgHOL 64 :=
  ProgHOL.while (ExpHOL.cmp .lower (ExpHOL.var .local (nm "j")) (ExpHOL.var .local (nm "ns"))) otS14

def otS12 : ProgHOL 64 :=
  ProgHOL.seq otS13 (ProgHOL.assign .local (nm "i") (ExpHOL.op .add [ExpHOL.var .local (nm "i"), (cw 1)]))

def otS11 : ProgHOL 64 :=
  ProgHOL.dec (nm "j") .one ((cw 0)) otS12

def otS10 : ProgHOL 64 :=
  ProgHOL.dec (nm "keys") .one (ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "rec"), (cw 8)])) otS11

def otS9 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.assign .local (nm "p") (ExpHOL.op .add [ExpHOL.var .local (nm "p"), ExpHOL.var .local (nm "w")])) otS10

def otS8 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.call (some (some (.local, (nm "w")), none)) (nm "rlp_encode_list_header") [ExpHOL.var .local (nm "p"), ExpHOL.var .local (nm "inner")]) otS9

def otS7 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.assign .local (nm "p") (ExpHOL.op .add [ExpHOL.var .local (nm "p"), ExpHOL.var .local (nm "w")])) otS8

def otS6 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.call (some (some (.local, (nm "w")), none)) (nm "rlp_encode_bytes") [ExpHOL.var .local (nm "p"), ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "rec"), (cw 0)]), (cw 20)]) otS7

def otS5 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.assign .local (nm "p") (ExpHOL.op .add [ExpHOL.var .local (nm "p"), ExpHOL.var .local (nm "w")])) otS6

def otS4 : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.call (some (some (.local, (nm "w")), none)) (nm "rlp_encode_list_header") [ExpHOL.var .local (nm "p"), ExpHOL.op .add [(cw 21), ExpHOL.var .local (nm "ih"), ExpHOL.var .local (nm "inner")]]) otS5

def otS3 : ProgHOL 64 :=
  ProgHOL.decCall (nm "ih") .one (nm "rlp_list_header_len") [ExpHOL.var .local (nm "inner")] otS4

def otS2 : ProgHOL 64 :=
  ProgHOL.dec (nm "inner") .one (ExpHOL.panop .mul [(cw 33), ExpHOL.var .local (nm "ns")]) otS3

def otS1 : ProgHOL 64 :=
  ProgHOL.dec (nm "ns") .one (ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "rec"), (cw 16)])) otS2

def otS0 : ProgHOL 64 :=
  ProgHOL.dec (nm "rec") .one (ExpHOL.op .add [ExpHOL.var .local (nm "recs"), ExpHOL.panop .mul [ExpHOL.var .local (nm "i"), (cw 24)]]) otS1

theorem otS0_eq : TxAl.outerBody = otS0 := rfl

def fstS : ProgHOL 64 → ProgHOL 64 | .seq a _ => a | p => p

theorem inner_hits : HitsAt (σ := σ) (nm "keys") (nm "j") 32 otS14 := by
  intro t ht hc
  unfold otS14 at hc
  have h1 := seq_completes (noCont_call (fun _ _ _ _ h => by cases h)) hc
  have H : Hoare σ guestCtx (fun s => s = t)
      (ProgHOL.call (some (some (.local, (nm "w")), none)) (nm "rlp_encode_bytes")
        [ExpHOL.var .local (nm "p"), ExpHOL.op .add [ExpHOL.var .local (nm "keys"),
          ExpHOL.panop .mul [ExpHOL.var .local (nm "j"), (cw 32)]], (cw 32)])
      (fun r _ => r = none → ∃ R I : BitVec 64, t.locals.lookup (nm "keys") = some (.val (.word R)) ∧
        t.locals.lookup (nm "j") = some (.val (.word I)) ∧
        Hit guestCtx.memaddrs (R + I * BitVec.ofNat 64 32)) := by
    refine hoare_callA (reb_spec guestCtx_code) ?_
    intro s _ hst vs hvs callee v st hR _ _ _
    subst hst
    obtain ⟨a, r1, rfl, -, h2⟩ := evs_cons_inv hvs
    obtain ⟨b, r2, rfl, hb, h3⟩ := evs_cons_inv h2
    obtain ⟨c, r3, rfl, hc', h4⟩ := evs_cons_inv h3
    rw [evs_nil] at h4
    cases h4
    rw [ev_cw] at hc'
    cases hc'
    obtain ⟨x, y, -, -, rfl⟩ := InitECandidate.Solver.Spec.Inv.ev_add2_inv hb
    obtain ⟨R, I, hR', hI', hW⟩ := stride_inv hb
    refine ⟨R, I, hR', hI', ?_⟩
    rw [← hW]
    exact hR v rfl (x + y) (BitVec.ofNat 64 32) rfl rfl (by decide)
  exact H t ht rfl (by rw [h1]; trivial) h1

theorem seqP {p q : ProgHOL 64} {A B : Nat} (e : p = .seq (fstS p) q) (ha : Cost σ guestCtx (fstS p) A)
    (hq : Cost σ guestCtx q B) : Cost σ guestCtx p (A + B) := by
  rw [e]; exact cost_seq ha hq

abbrev WA : Nat := 2 ^ 35 + 9

theorem c14 : Cost σ guestCtx otS14 110680464442257309707 :=
  InitECandidate.Solver.Tight.cost_guest_costAP (by decide_cbv)

theorem alc13 : Cost σ guestCtx otS13 (WA * (110680464442257309707 + 1)) :=
  cost_while_hit (base := nm "keys") (i := nm "j") (k := 32) (by decide) (by decide) c14 inner_hits
    (by decide_cbv) (by decide_cbv)

theorem leaf8 : Cost σ guestCtx (fstS otS8) 36893488147419103238 :=
  InitECandidate.Solver.Tight.cost_guest_costAP (by decide_cbv)
theorem leaf6 : Cost σ guestCtx (fstS otS6) 110680464442257309707 :=
  InitECandidate.Solver.Tight.cost_guest_costAP (by decide_cbv)
theorem leaf4 : Cost σ guestCtx (fstS otS4) 36893488147419103238 :=
  InitECandidate.Solver.Tight.cost_guest_costAP (by decide_cbv)

theorem lhl : CalleeCost σ guestCtx (nm "rlp_list_header_len") 18446744073709551619 :=
  calleeCost_of_tbl (InitECandidate.Solver.Tight.primBase_sound (σ := σ)).1 (by decide_cbv)

abbrev outerPrice2 : Nat :=
  1 + 18446744073709551619 + (36893488147419103238 + (0 + (110680464442257309707 + (0 +
    (36893488147419103238 + (0 + (WA * (110680464442257309707 + 1) + 0)))))))

theorem outer_cost2 : Cost σ guestCtx TxAl.outerBody outerPrice2 := by
  rw [otS0_eq]
  have c12 : Cost σ guestCtx otS12 _ := cost_seq alc13 (cost_assign _ _ _)
  have c9 : Cost σ guestCtx otS9 _ := cost_seq (cost_assign _ _ _) (cost_dec (cost_dec c12))
  have c8 := seqP (σ := σ) (p := otS8) rfl leaf8 c9
  have c7 : Cost σ guestCtx otS7 _ := cost_seq (cost_assign _ _ _) c8
  have c6 := seqP (σ := σ) (p := otS6) rfl leaf6 c7
  have c5 : Cost σ guestCtx otS5 _ := cost_seq (cost_assign _ _ _) c6
  have c4 := seqP (σ := σ) (p := otS4) rfl leaf4 c5
  have c3 : Cost σ guestCtx otS3 _ := cost_decCall lhl c4
  exact cost_dec (cost_dec (cost_dec c3))

theorem ap_cost2 : CalleeCost σ guestCtx (nm "tx_put_access_list") (TxAl.apPriceB outerPrice2) :=
  TxAl.ap_costB outer_cost2

#print axioms ap_cost2

end InitECandidate.Solver.Bnm
