import InitECandidate.Solver.PanDirect.Soundness
import InitECandidate.Solver.PanDirect.GuestLayout
import InitECandidate.Solver.PanDirect.KifLit
import InitECandidate.Solver.MemSafe.Init.Main14
import InitECandidate.Solver.MemSafe.Init.FoldV

/-!
# Closed-Form `guestK` Arithmetic Equality (`PanDirect/GuestKProof.lean`)

Isolated from `PanDirect.GuestCheck` so `decide_cbv` and `decide +kernel` run without the
33-shard `GuestCheck` environment overhead (and do not rebuild when `GuestCheck` shards change).
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.PanSemStateFiniteExact Flapjack.Pancake.PanLang
open Flapjack.Basis.Pure.MlString
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec InitECandidate.Solver.MemSafe.Init

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

/-- Exact Milestone 6A certified RISC-V step bound: `bootSteps + guestM * guestBMain`. -/
abbrev guestK : Nat := 2301624508921080935740443364

section GuestKProof
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Eb

private theorem log2_val (n k : Nat) (h1 : 2 ^ k ≤ n) (h2 : n < 2 ^ (k + 1)) : Nat.log2 n = k := by
  rw [Nat.log2_eq_iff (by omega)]; exact ⟨h1, h2⟩

private theorem wcap_7864319 : InitECandidate.Solver.Tight2.WCapN 7864319 = 24 := by
  unfold InitECandidate.Solver.Tight2.WCapN; rw [log2_val 7864319 22 (by decide) (by decide)]
private theorem wcap_6291456 : InitECandidate.Solver.Tight2.WCapN 6291456 = 24 := by
  unfold InitECandidate.Solver.Tight2.WCapN; rw [log2_val 6291456 22 (by decide) (by decide)]
private theorem wcap_10485760 : InitECandidate.Solver.Tight2.WCapN 10485760 = 25 := by
  unfold InitECandidate.Solver.Tight2.WCapN; rw [log2_val 10485760 23 (by decide) (by decide)]
private theorem wcap_15728640 : InitECandidate.Solver.Tight2.WCapN 15728640 = 25 := by
  unfold InitECandidate.Solver.Tight2.WCapN; rw [log2_val 15728640 23 (by decide) (by decide)]
private theorem wcap_8255232 : InitECandidate.Solver.Tight2.WCapN 8255232 = 24 := by
  unfold InitECandidate.Solver.Tight2.WCapN; rw [log2_val 8255232 22 (by decide) (by decide)]
private theorem wcapE_24 : InitECandidate.Solver.SortAddr.FastE.WCap 24 = 32 := by
  unfold InitECandidate.Solver.SortAddr.FastE.WCap
  rw [log2_val (InitECandidate.Solver.SortAddr.FastE.QSE 24) 30 (by decide) (by decide)]

private theorem t_be : InitECandidate.Solver.Tight2.balEncodePriceG = 2863370820433731 := by
  unfold InitECandidate.Solver.Tight2.balEncodePriceG InitECandidate.Solver.Tight2.sortedKeys32PriceG
    InitECandidate.Solver.Tight2.storSecPriceG InitECandidate.Solver.Tight2.slotLoopPriceG
    InitECandidate.Solver.Tight2.slotBodyPriceG
    InitECandidate.Solver.Tight2.keysSecPriceG InitECandidate.Solver.Tight2.balTailPriceG
    InitECandidate.Solver.Tight2.codeSecPriceG
    InitECandidate.Solver.Tight2.listSecPriceG InitECandidate.Solver.Tight2.sortPriceN
    InitECandidate.Solver.Tight2.BSortN InitECandidate.Solver.Tight2.BWidthN
  rw [wcap_7864319, wcap_6291456, wcap_10485760, wcap_15728640, wcap_8255232]
  decide +kernel

private theorem t_hp : InitECandidate.Solver.Tight2.hpPotMaxPure = 503316480000000000000 := by
  unfold InitECandidate.Solver.Tight2.hpPotMaxPure InitECandidate.Solver.Tight2.hpU_pure
  decide_cbv

private theorem t_bbl : cBbl = 5731596870983579152088 := by
  unfold cBbl InitECandidate.Solver.MemSafe.BalCost.Main.mainBound InitECandidate.Solver.Tight2.phase2BoundFast
    FourthEncoderTypedPhase2.phase2Bound FourthEncoderTypedSuffix.afterKeysBound FourthEncoderTypedSuffix.cBound
    InitECandidate.Solver.SortAddr.FastE.sortPriceE InitECandidate.Solver.SortAddr.FastE.BSortE
    InitECandidate.Solver.SortAddr.FastE.BWidthE
  rw [t_be, wcapE_24, FourthEncoderPhase2Prices.sizePrice, FourthEncoderPhase2Prices.allocPrice,
    FourthEncoderPhase2Prices.tailPrice]
  decide_cbv

private def checkAllShards (tL tS : List (MlS × Nat))
    (psX psN : List (MlS × Nat)) : Bool :=
  psX.all (fun p => (match tL.lookup p.1 with | some B => some B | none => tS.lookup p.1) == some p.2) &&
  psN.all (fun p => (tS.lookup p.1).getD 0 == p.2)

private theorem all_shards :
    checkAllShards InitECandidate.Solver.Band7.tbL Shards.finalState.1
      [(nm "htab_copy", 38654705732), (nm "htab_new", 12), (nm "alloc", 2),
       (nm "htab_set", 180388626654), (nm "ws_storage_root_of", 4580463078302),
       (nm "htab_has", 44023414832), (nm "htab_item", 0),
       (nm "u256_is_zero", 0), (nm "u256_to_be_min", 72)]
      [(nm "mem_init", 0), (nm "sha256_init", 6), (nm "keccak_init", 9), (nm "ssz_init", 9),
       (nm "u256_ws_init", 3), (nm "secp256k1_init", 0), (nm "bn254_init", 6),
       (nm "bls_precompiles_init", 8), (nm "ripemd160_init", 12), (nm "blake2_init", 9),
       (nm "header_init", 73786976294838206472), (nm "fork_init", 166020696663385964671),
       (nm "serialize_result", 73786976294838206472), (nm "output_write", 18446744073709551617),
       (nm "alloc", 2), (nm "decode_host_input", 885443715538058477776),
       (nm "memzero", 73786976294838206468)] = true := by
  decide_cbv

private theorem all_tbX :
    [(nm "htab_copy", 38654705732), (nm "htab_new", 12), (nm "alloc", 2),
     (nm "htab_set", 180388626654), (nm "ws_storage_root_of", 4580463078302),
     (nm "htab_has", 44023414832), (nm "htab_item", 0),
     (nm "u256_is_zero", 0), (nm "u256_to_be_min", 72)].all
      (fun p => (match InitECandidate.Solver.Band7.tbL.lookup p.1 with
        | some B => some B | none => Shards.finalState.1.lookup p.1) == some p.2) = true :=
  (Bool.and_eq_true _ _ |>.mp all_shards).1

private theorem all_tbN :
    [(nm "mem_init", 0), (nm "sha256_init", 6), (nm "keccak_init", 9), (nm "ssz_init", 9),
     (nm "u256_ws_init", 3), (nm "secp256k1_init", 0), (nm "bn254_init", 6),
     (nm "bls_precompiles_init", 8), (nm "ripemd160_init", 12), (nm "blake2_init", 9),
     (nm "header_init", 73786976294838206472), (nm "fork_init", 166020696663385964671),
     (nm "serialize_result", 73786976294838206472), (nm "output_write", 18446744073709551617),
     (nm "alloc", 2), (nm "decode_host_input", 885443715538058477776),
     (nm "memzero", 73786976294838206468)].all
      (fun p => (Shards.finalState.1.lookup p.1).getD 0 == p.2) = true :=
  (Bool.and_eq_true _ _ |>.mp all_shards).2

private theorem tb_of_tbX {f : MlS} {v : Nat}
    (h1 : f ≠ nm "mpt_set") (h2 : f ≠ nm "mpt_root") (h3 : f ≠ nm "mpt_from_witness")
    (hl : InitECandidate.Solver.Band7.tbX f = some v) :
    InitECandidate.Solver.Band7.tb f = v := by
  simp only [InitECandidate.Solver.Band7.tb, if_neg h1, if_neg h2, if_neg h3, hl, Option.getD]

private theorem t_csr : Plug.bCsrL = 8096571212674929807532 := by
  have hc : InitECandidate.Solver.Band7.tb (nm "htab_copy") = 38654705732 :=
    tb_of_tbX (by decide) (by decide) (by decide) (beq_iff_eq.mp (List.all_eq_true.mp all_tbX (nm "htab_copy", 38654705732) (by decide)))
  have hn : InitECandidate.Solver.Band7.tb (nm "htab_new") = 12 :=
    tb_of_tbX (by decide) (by decide) (by decide) (beq_iff_eq.mp (List.all_eq_true.mp all_tbX (nm "htab_new", 12) (by decide)))
  have ha : InitECandidate.Solver.Band7.tb (nm "alloc") = 2 :=
    tb_of_tbX (by decide) (by decide) (by decide) (beq_iff_eq.mp (List.all_eq_true.mp all_tbX (nm "alloc", 2) (by decide)))
  have hs : InitECandidate.Solver.Band7.tb (nm "htab_set") = 180388626654 :=
    tb_of_tbX (by decide) (by decide) (by decide) (beq_iff_eq.mp (List.all_eq_true.mp all_tbX (nm "htab_set", 180388626654) (by decide)))
  have hw : InitECandidate.Solver.Band7.tb (nm "ws_storage_root_of") = 4580463078302 :=
    tb_of_tbX (by decide) (by decide) (by decide) (beq_iff_eq.mp (List.all_eq_true.mp all_tbX (nm "ws_storage_root_of", 4580463078302) (by decide)))
  have hh : InitECandidate.Solver.Band7.tb (nm "htab_has") = 44023414832 :=
    tb_of_tbX (by decide) (by decide) (by decide) (beq_iff_eq.mp (List.all_eq_true.mp all_tbX (nm "htab_has", 44023414832) (by decide)))
  have hi : InitECandidate.Solver.Band7.tb (nm "htab_item") = 0 :=
    tb_of_tbX (by decide) (by decide) (by decide) (beq_iff_eq.mp (List.all_eq_true.mp all_tbX (nm "htab_item", 0) (by decide)))
  have hiz : InitECandidate.Solver.Band7.tb (nm "u256_is_zero") = 0 :=
    tb_of_tbX (by decide) (by decide) (by decide) (beq_iff_eq.mp (List.all_eq_true.mp all_tbX (nm "u256_is_zero", 0) (by decide)))
  have hbe : InitECandidate.Solver.Band7.tb (nm "u256_to_be_min") = 72 :=
    tb_of_tbX (by decide) (by decide) (by decide) (beq_iff_eq.mp (List.all_eq_true.mp all_tbX (nm "u256_to_be_min", 72) (by decide)))
  have hmpt : InitECandidate.Solver.Band7.tb (nm "mpt_set") = 550291891 := by
    have hms : InitECandidate.Solver.InsW.msPriceW = 550291891 := by decide_cbv
    simp only [InitECandidate.Solver.Band7.tb, eq_self, ite_true, hms]
  have hmsd : InitECandidate.Solver.Band7.msDeleteB = 550291891 := by decide_cbv
  have hreb : InitECandidate.Solver.Bnm.RlpSmall.rebSmallPrice = 16410 := by decide_cbv
  have htc : InitECandidate.Solver.Copy.Tiny.tinyCopy 33 = 19 := by decide +kernel
  have hcap4 : FourthCsrCaller.capMax = 1747626 := by decide +kernel
  have hcbj : FourthCsrCaller.cb InitECandidate.Solver.MemSafe.Trie.csr_j_1 = 1923437689402044 := by
    unfold InitECandidate.Solver.MemSafe.Trie.csr_j_1 InitECandidate.Solver.MemSafe.Trie.csr_icount_1
      InitECandidate.Solver.MemSafe.Trie.csr_e_1 InitECandidate.Solver.MemSafe.Trie.csr_v_1
      InitECandidate.Solver.MemSafe.Trie.csr_z_1 InitECandidate.Solver.MemSafe.Trie.csr_n_1
      InitECandidate.Solver.MemSafe.Trie.csr_w_1 InitECandidate.Solver.MemSafe.Trie.csr_enc_1
    simp only [FourthCsrCaller.cb, InitECandidate.Solver.MemSafe.Trie.debitDecCall,
      InitECandidate.Solver.MemSafe.Trie.debitCall, lv, cw,
      eq_self, true_and, and_self, ite_true,
      ha, hi, hiz, hbe, hmpt, hmsd, hreb, htc, hcap4]
    decide +kernel
  have hmrN : InitECandidate.Solver.M6.FillAmort.bMrAmN = 20327475 := by decide_cbv
  have hmrA : InitECandidate.Solver.M6.FillAmort.bMrAmA = 1355778079324 := by decide_cbv
  have hmfwN : InitECandidate.Solver.M6.CsrAmort.bMfwAmN = 69909610753 := by decide_cbv
  have hmfwA : InitECandidate.Solver.M6.CsrAmort.bMfwAmA = 19902516287990167 := by decide_cbv
  have hcap : InitECandidate.Solver.MemSafe.CsrCost.capMax = 1966079 := by decide +kernel
  unfold Plug.bCsrL InitECandidate.Solver.MemSafe.CsrCost.bound InitECandidate.Solver.MemSafe.CsrCost.bCache
    InitECandidate.Solver.MemSafe.CsrCost.bNR InitECandidate.Solver.M6.CsrAmort.bI_m6
    InitECandidate.Solver.M6.CsrAmort.bLoopAmN InitECandidate.Solver.M6.CsrAmort.bLoopAmA
    InitECandidate.Solver.M6.CsrAmort.bBodyAmN InitECandidate.Solver.M6.CsrAmort.bBodyAmA
    InitECandidate.Solver.M6.CsrAmort.bHasAmN InitECandidate.Solver.M6.CsrAmort.bHasAmA
    InitECandidate.Solver.M6.CsrAmort.bHasSet InitECandidate.Solver.M6.CsrAmort.bOldRootAmN
    InitECandidate.Solver.M6.CsrAmort.bOldRootAmA InitECandidate.Solver.M6.CsrAmort.bMptAmN
    InitECandidate.Solver.M6.CsrAmort.bMptAmA InitECandidate.Solver.M6.CsrAmort.bVbufAmN
    InitECandidate.Solver.M6.CsrAmort.bVbufAmA InitECandidate.Solver.M6.CsrAmort.bPassAmN
    InitECandidate.Solver.M6.CsrAmort.bPassAmA InitECandidate.Solver.M6.CsrAmort.bPassLoop
    InitECandidate.Solver.M6.CsrAmort.bRootAmN InitECandidate.Solver.M6.CsrAmort.bRootAmA
    InitECandidate.Solver.MemSafe.CsrCost.bState
  rw [hc, hn, ha, hs, hw, hh, hi, hmrN, hmrA, hmfwN, hmfwA, hcbj, hcap, t_hp]
  decide +kernel

private theorem t_eb_def (a b c d e f : Nat) :
    bExecBlock a b c d e f =
    bHeadAll (1 + cBalInit + 0 +
      bMid a (InitECandidate.Solver.Tight2.hpPotMaxPure + (8940 * (bLB b + 1) + bLB b) +
        (0 + (0 + (1 + c + 0 + (0 + (1 + d + 0 + (0 + (1 + cBbl + bTM e f))))))))) := rfl

private theorem t_eb_arith :
    bHeadAll
      (1 + cBalInit + 0 +
        bMid Puc.bPucLit
          (503316480000000000000 + (8940 * (bLB PtC.bPtLit + 1) + bLB PtC.bPtLit) +
            (0 +
              (0 +
                (1 + 526762002204491724494 + 0 +
                  (0 +
                    (1 + (73606580443951706622 + 4 * Puc.bPucLit) + 0 +
                      (0 + (1 + 5731596870983579152088 + bTM 8096571212674929807532 Plug.bBmiL))))))))) =
    301509682381505823735524 := by
  have h1 : cAlloc = 2 := rfl
  have h1b : cLstNew = 6 := rfl
  have h2 : cMemzero = 137438953508 := rfl
  have h3 : cSft = 107 := rfl
  have h4 : cTrack = 0 := rfl
  have h5 : cDecTx = 380306752295695 := by decide +kernel
  have h8 : cCrh = 442721857884993356032 := by unfold cCrh; exact InitECandidate.Solver.MemSafe.CrhSmall.crhSmallB_eq
  have h9 : cKeccak = 50844883090 := by unfold cKeccak; exact InitECandidate.Solver.Tight.KeccakFast.bKeccakFast_val
  have h10 : bTE = 962072674564 := by decide +kernel
  have hHead : ∀ x : Nat, bHead x = 23 + x := fun x => by unfold bHead; rw [h1, h1b]; omega
  unfold bHeadAll cBalInit bMid bLB bTM Puc.bPucLit PtC.bPtLit Plug.bBmiL
  rw [hHead, h1, h2, h3, h4, h5, h8, h9, h10]
  decide +kernel

private theorem t_eb :
    bExecBlock Puc.bPucLit PtC.bPtLit Wg.bWd (Wg.bGpr (Wg.bCsr Puc.bPucLit)) Plug.bCsrL Plug.bBmiL =
    301509682381505823735524 := by
  rw [t_eb_def, Wg.bWd_eq, Wg.bGpr_bCsr_eq, t_hp, t_bbl, t_csr]
  exact t_eb_arith

private theorem t_si : Sp.bSi = 19902516287990283 := by decide +kernel
private theorem t_ph : Sp.bPh Plug.bBmiL = 445246465749028312832 := by
  rw [Sp.bPh_eq]; unfold Plug.bBmiL; decide +kernel

private theorem t_vh : Att.cVh = 5351462980677894 := by
  have h1 : InitECandidate.Solver.M6.VhFast.bDecodeHeaderFast = 20843643708749 := by decide +kernel
  have h2 : InitECandidate.Solver.Tight.KeccakFast.bKeccakFast = 50844883090 :=
    InitECandidate.Solver.Tight.KeccakFast.bKeccakFast_val
  unfold Att.cVh InitECandidate.Solver.Vh.vhPrice InitECandidate.Solver.Vh.B1 InitECandidate.Solver.Vh.B2
  rw [h1, h2]

private theorem t_vhd : Att.cVhd = 36893489394791793223 := by
  have h1 : InitECandidate.Solver.Tight2.bCalcBlobTight = 391517 := by decide +kernel
  have h2 : InitECandidate.Solver.Tight.KeccakFast.bKeccakFast = 50844883090 :=
    InitECandidate.Solver.Tight.KeccakFast.bKeccakFast_val
  unfold Att.cVhd InitECandidate.Solver.Divm.Vhd.vhdPrice InitECandidate.Solver.Divm.Vhd.bCalcExcessBlobGasFast
  rw [h1, h2, headerHashPrice_eq]

private theorem t_ndb : Att.cNdb = 496570181513798136628 := by
  have h2 : InitECandidate.Solver.Tight.KeccakFast.bKeccakFast = 50844883090 :=
    InitECandidate.Solver.Tight.KeccakFast.bKeccakFast_val
  unfold Att.cNdb InitECandidate.Solver.MemSafe.Ini.ndbPrice InitECandidate.Solver.MemSafe.Ini.ndbBodyB
  rw [h2, InitECandidate.Solver.Walk.hsP3_eq]
  decide +kernel

private theorem t_iv : Att.cIvvh = 6258510886946432144158 := by decide +kernel

private theorem t_ra :
    Att.bRunAttempt 19902516287990283 445246465749028312832 301509682381505823735524 =
    309261945586119081545341 := by
  have hHh : Att.cHh = 1167536382300 := headerHashPrice_eq
  rw [Att.bRunAttempt.eq_def, Att.bHead.eq_def, Att.bNdb.eq_def, Att.bTail.eq_def,
      Att.bFront.eq_def, Att.bBe.eq_def, Att.cCgl.eq_def, cAlloc.eq_def, cMemzero.eq_def, cMemeq.eq_def,
      t_vh, hHh, t_vhd, t_ndb, t_iv]
  rfl

private theorem t_boot : bootSteps = 60 := by decide +kernel

private theorem t_final_arith :
    bootSteps + guestM * (1 + bPre (1 + ((1 + 309261945586119081545341 + (0 + 0) + 0) + 6) +
      (0 + 0) + 0) + 0) = guestK := by
  have h01 : tbN "mem_init" = 0 := beq_iff_eq.mp (List.all_eq_true.mp all_tbN (nm "mem_init", 0) (by decide))
  have h02 : tbN "sha256_init" = 6 := beq_iff_eq.mp (List.all_eq_true.mp all_tbN (nm "sha256_init", 6) (by decide))
  have h03 : tbN "keccak_init" = 9 := beq_iff_eq.mp (List.all_eq_true.mp all_tbN (nm "keccak_init", 9) (by decide))
  have h04 : tbN "ssz_init" = 9 := beq_iff_eq.mp (List.all_eq_true.mp all_tbN (nm "ssz_init", 9) (by decide))
  have h05 : tbN "u256_ws_init" = 3 := beq_iff_eq.mp (List.all_eq_true.mp all_tbN (nm "u256_ws_init", 3) (by decide))
  have h06 : tbN "secp256k1_init" = 0 := beq_iff_eq.mp (List.all_eq_true.mp all_tbN (nm "secp256k1_init", 0) (by decide))
  have h07 : tbN "bn254_init" = 6 := beq_iff_eq.mp (List.all_eq_true.mp all_tbN (nm "bn254_init", 6) (by decide))
  have h08 : tbN "bls_precompiles_init" = 8 := beq_iff_eq.mp (List.all_eq_true.mp all_tbN (nm "bls_precompiles_init", 8) (by decide))
  have h09 : tbN "ripemd160_init" = 12 := beq_iff_eq.mp (List.all_eq_true.mp all_tbN (nm "ripemd160_init", 12) (by decide))
  have h10 : tbN "blake2_init" = 9 := beq_iff_eq.mp (List.all_eq_true.mp all_tbN (nm "blake2_init", 9) (by decide))
  have h11 : tbN "header_init" = 73786976294838206472 := beq_iff_eq.mp (List.all_eq_true.mp all_tbN (nm "header_init", 73786976294838206472) (by decide))
  have h12 : tbN "fork_init" = 166020696663385964671 := beq_iff_eq.mp (List.all_eq_true.mp all_tbN (nm "fork_init", 166020696663385964671) (by decide))
  have h13 : tbN "serialize_result" = 73786976294838206472 := beq_iff_eq.mp (List.all_eq_true.mp all_tbN (nm "serialize_result", 73786976294838206472) (by decide))
  have h14 : tbN "output_write" = 18446744073709551617 := beq_iff_eq.mp (List.all_eq_true.mp all_tbN (nm "output_write", 18446744073709551617) (by decide))
  have h15 : tbN "alloc" = 2 := beq_iff_eq.mp (List.all_eq_true.mp all_tbN (nm "alloc", 2) (by decide))
  have h16 : tbN "decode_host_input" = 885443715538058477776 := beq_iff_eq.mp (List.all_eq_true.mp all_tbN (nm "decode_host_input", 885443715538058477776) (by decide))
  have h17 : tbN "memzero" = 73786976294838206468 := beq_iff_eq.mp (List.all_eq_true.mp all_tbN (nm "memzero", 73786976294838206468) (by decide))
  rw [guestM.eq_def, bPre.eq_def, bRest.eq_def, bMz.eq_def, bDec.eq_def, bRoot.eq_def, bHtrV.eq_def,
      bVerify.eq_def, bTail.eq_def, t_boot, mptInitPrice_eq, evmInitPrice_eq,
      h01, h02, h03, h04, h05, h06, h07, h08, h09, h10, h11, h12, h13, h14, h15, h16, h17]
  rfl

theorem guestK_eq :
    bootSteps + guestM * (1 + bPre (1 + ((1 + MemSafe.Att.bRunAttempt MemSafe.Sp.bSi (MemSafe.Sp.bPh MemSafe.Plug.bBmiL)
      (MemSafe.Eb.bExecBlock MemSafe.Puc.bPucLit MemSafe.PtC.bPtLit MemSafe.Wg.bWd
        (MemSafe.Wg.bGpr (MemSafe.Wg.bCsr MemSafe.Puc.bPucLit)) MemSafe.Plug.bCsrL MemSafe.Plug.bBmiL) +
      (0 + 0) + 0) + 6) + (0 + 0) + 0) + 0) = guestK := by
  rw [t_eb, t_si, t_ph, t_ra]
  exact t_final_arith

end GuestKProof

end InitECandidate.Solver.PanDirect
