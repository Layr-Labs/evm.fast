import InitECandidate.Solver.PanDirect.GuestCheck0
import InitECandidate.Solver.PanDirect.GuestCheck1
import InitECandidate.Solver.PanDirect.GuestCheck2
import InitECandidate.Solver.PanDirect.GuestCheck3
import InitECandidate.Solver.PanDirect.GuestCheck4
import InitECandidate.Solver.PanDirect.GuestCheck5
import InitECandidate.Solver.PanDirect.GuestCheck6
import InitECandidate.Solver.PanDirect.GuestCheck7
import InitECandidate.Solver.PanDirect.GuestCheck8
import InitECandidate.Solver.PanDirect.GuestCheck9
import InitECandidate.Solver.PanDirect.GuestCheck10
import InitECandidate.Solver.PanDirect.GuestCheck11
import InitECandidate.Solver.PanDirect.GuestCheck12
import InitECandidate.Solver.PanDirect.GuestCheck13
import InitECandidate.Solver.PanDirect.GuestCheck14
import InitECandidate.Solver.PanDirect.GuestCheck15
import InitECandidate.Solver.PanDirect.GuestCheck16
import InitECandidate.Solver.PanDirect.GuestCheck17
import InitECandidate.Solver.PanDirect.GuestCheck18
import InitECandidate.Solver.PanDirect.GuestCheck19
import InitECandidate.Solver.PanDirect.GuestCheck20
import InitECandidate.Solver.PanDirect.GuestCheck21
import InitECandidate.Solver.PanDirect.GuestCheck22
import InitECandidate.Solver.PanDirect.GuestCheck23
import InitECandidate.Solver.PanDirect.GuestCheck24
import InitECandidate.Solver.PanDirect.GuestCheck25
import InitECandidate.Solver.PanDirect.GuestCheck26
import InitECandidate.Solver.PanDirect.GuestCheck27
import InitECandidate.Solver.PanDirect.GuestCheck28
import InitECandidate.Solver.PanDirect.GuestCheck29
import InitECandidate.Solver.PanDirect.GuestCheck30
import InitECandidate.Solver.PanDirect.GuestCheck31
import InitECandidate.Solver.PanDirect.GuestCheck32

/-!
# Full Guest `programCheck` Proof (`PanDirect/GuestCheck.lean`)
Stitches all weight-balanced shards to prove `programCheck guestDecls guestBudget guestM = true`.
-/

namespace InitECandidate.Solver.PanDirect

open InitE Flapjack Flapjack.Basis.Pure.MlString Flapjack.Pancake.PanLang
open scoped InitE.MetadataComputation InitE.NameComputation

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

theorem guestGlobals_eq : extractGlobals guestDecls = guestGlobalsLit := by
  decide_cbv

theorem guestExns_eq : extractExns guestDecls = guestExnsLit := by
  decide_cbv

theorem guestConstChains_eq : extractConstChains guestDecls = guestConstChainsLit := by
  rw [extractConstChains_eq_pack]
  simp only [guestDecls, guestAst_eq_shards, List.map_append, extractRawConstChains_append,
    guestShard0_constChains, guestShard1_constChains, guestShard2_constChains, guestShard3_constChains,
    guestShard4_constChains, guestShard5_constChains, guestShard6_constChains, guestShard7_constChains,
    guestShard8_constChains, guestShard9_constChains, guestShard10_constChains, guestShard11_constChains,
    guestShard12_constChains, guestShard13_constChains, guestShard14_constChains, guestShard15_constChains,
    guestShard16_constChains, guestShard17_constChains, guestShard18_constChains, guestShard19_constChains,
    guestShard20_constChains, guestShard21_constChains, guestShard22_constChains, guestShard23_constChains,
    guestShard24_constChains, guestShard25_constChains, guestShard26_constChains, guestShard27_constChains,
    guestShard28_constChains, guestShard29_constChains, guestShard30_constChains, guestShard31_constChains,
    guestShard32_constChains,
    guestRawConstChains0, guestRawConstChains1, guestRawConstChains2, guestRawConstChains3,
    guestRawConstChains4, guestRawConstChains5, guestRawConstChains6,
    guestRawConstChains8, guestRawConstChains9, guestRawConstChains10, guestRawConstChains11,
    guestRawConstChains12, guestRawConstChains13, guestRawConstChains14, guestRawConstChains15,
    guestRawConstChains16, guestRawConstChains17, guestRawConstChains18, guestRawConstChains19,
    guestRawConstChains20, guestRawConstChains21, guestRawConstChains22, guestRawConstChains23,
    guestRawConstChains25, guestRawConstChains26, guestRawConstChains27, guestRawConstChains28,
    guestRawConstChains30, guestRawConstChains31, guestRawConstChains32,
    List.append_nil, List.nil_append]
  change packConstChains [] 0 (guestRawConstChains7 ++ guestRawConstChains24 ++ guestRawConstChains29) =
    guestConstChainsLit
  rfl

theorem guestLayoutL0_eq : buildLayoutL0Public guestDecls = guestLayoutL0 := by
  unfold buildLayoutL0Public guestLayoutL0
  change ProgLayout.mk bootstrapAnchorPc (extractGlobals guestDecls)
    (extractExns guestDecls) (extractConstChains guestDecls) (extractDummyMetas guestDecls) = _
  rw [guestGlobals_eq, guestExns_eq, guestConstChains_eq]
  apply congrArg (ProgLayout.mk bootstrapAnchorPc guestGlobalsLit guestExnsLit guestConstChainsLit)
  simp only [guestDecls, guestAst_eq_shards, List.map_append, extractDummyMetas_append,
    guestShard0_dummyMetas, guestShard1_dummyMetas, guestShard2_dummyMetas, guestShard3_dummyMetas, guestShard4_dummyMetas, guestShard5_dummyMetas, guestShard6_dummyMetas, guestShard7_dummyMetas, guestShard8_dummyMetas, guestShard9_dummyMetas, guestShard10_dummyMetas, guestShard11_dummyMetas, guestShard12_dummyMetas, guestShard13_dummyMetas, guestShard14_dummyMetas, guestShard15_dummyMetas, guestShard16_dummyMetas, guestShard17_dummyMetas, guestShard18_dummyMetas, guestShard19_dummyMetas, guestShard20_dummyMetas, guestShard21_dummyMetas, guestShard22_dummyMetas, guestShard23_dummyMetas, guestShard24_dummyMetas, guestShard25_dummyMetas, guestShard26_dummyMetas, guestShard27_dummyMetas, guestShard28_dummyMetas, guestShard29_dummyMetas, guestShard30_dummyMetas, guestShard31_dummyMetas, guestShard32_dummyMetas, List.append_assoc]

theorem guestLayout_eq : buildLayout guestDecls = guestLayout := by
  rw [buildLayout_eq_assignPcsPublic, guestLayoutL0_eq]
  change ProgLayout.mk bootstrapAnchorPc guestGlobalsLit guestExnsLit guestConstChainsLit
    (assignPcsPublic guestLayoutL0 guestLayoutL0.codeStartPc (extractFunctions guestDecls)) =
    ProgLayout.mk bootstrapAnchorPc guestGlobalsLit guestExnsLit guestConstChainsLit _
  apply congrArg (ProgLayout.mk bootstrapAnchorPc guestGlobalsLit guestExnsLit guestConstChainsLit)
  have hstart : guestLayoutL0.codeStartPc = 2147495416 := by
    change bootstrapAnchorPc + 24 + constChainsByteLen guestConstChainsLit = 2147495416
    decide
  rw [hstart]
  have hnext0 : nextPcAfter guestLayoutL0 2147495416 (extractFunctions (guestShardAst0.map declToHOL)) = 2147505240 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard0_assignPcs).trans (by decide)
  have hnext1 : nextPcAfter guestLayoutL0 2147505240 (extractFunctions (guestShardAst1.map declToHOL)) = 2147522500 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard1_assignPcs).trans (by decide)
  have hnext2 : nextPcAfter guestLayoutL0 2147522500 (extractFunctions (guestShardAst2.map declToHOL)) = 2147535576 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard2_assignPcs).trans (by decide)
  have hnext3 : nextPcAfter guestLayoutL0 2147535576 (extractFunctions (guestShardAst3.map declToHOL)) = 2147585632 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard3_assignPcs).trans (by decide)
  have hnext4 : nextPcAfter guestLayoutL0 2147585632 (extractFunctions (guestShardAst4.map declToHOL)) = 2147598104 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard4_assignPcs).trans (by decide)
  have hnext5 : nextPcAfter guestLayoutL0 2147598104 (extractFunctions (guestShardAst5.map declToHOL)) = 2147623348 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard5_assignPcs).trans (by decide)
  have hnext6 : nextPcAfter guestLayoutL0 2147623348 (extractFunctions (guestShardAst6.map declToHOL)) = 2147649896 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard6_assignPcs).trans (by decide)
  have hnext7 : nextPcAfter guestLayoutL0 2147649896 (extractFunctions (guestShardAst7.map declToHOL)) = 2147669456 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard7_assignPcs).trans (by decide)
  have hnext8 : nextPcAfter guestLayoutL0 2147669456 (extractFunctions (guestShardAst8.map declToHOL)) = 2147688776 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard8_assignPcs).trans (by decide)
  have hnext9 : nextPcAfter guestLayoutL0 2147688776 (extractFunctions (guestShardAst9.map declToHOL)) = 2147704308 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard9_assignPcs).trans (by decide)
  have hnext10 : nextPcAfter guestLayoutL0 2147704308 (extractFunctions (guestShardAst10.map declToHOL)) = 2147720116 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard10_assignPcs).trans (by decide)
  have hnext11 : nextPcAfter guestLayoutL0 2147720116 (extractFunctions (guestShardAst11.map declToHOL)) = 2147733260 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard11_assignPcs).trans (by decide)
  have hnext12 : nextPcAfter guestLayoutL0 2147733260 (extractFunctions (guestShardAst12.map declToHOL)) = 2147747816 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard12_assignPcs).trans (by decide)
  have hnext13 : nextPcAfter guestLayoutL0 2147747816 (extractFunctions (guestShardAst13.map declToHOL)) = 2147760024 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard13_assignPcs).trans (by decide)
  have hnext14 : nextPcAfter guestLayoutL0 2147760024 (extractFunctions (guestShardAst14.map declToHOL)) = 2147779728 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard14_assignPcs).trans (by decide)
  have hnext15 : nextPcAfter guestLayoutL0 2147779728 (extractFunctions (guestShardAst15.map declToHOL)) = 2147789816 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard15_assignPcs).trans (by decide)
  have hnext16 : nextPcAfter guestLayoutL0 2147789816 (extractFunctions (guestShardAst16.map declToHOL)) = 2147802160 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard16_assignPcs).trans (by decide)
  have hnext17 : nextPcAfter guestLayoutL0 2147802160 (extractFunctions (guestShardAst17.map declToHOL)) = 2147817096 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard17_assignPcs).trans (by decide)
  have hnext18 : nextPcAfter guestLayoutL0 2147817096 (extractFunctions (guestShardAst18.map declToHOL)) = 2147832052 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard18_assignPcs).trans (by decide)
  have hnext19 : nextPcAfter guestLayoutL0 2147832052 (extractFunctions (guestShardAst19.map declToHOL)) = 2147853656 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard19_assignPcs).trans (by decide)
  have hnext20 : nextPcAfter guestLayoutL0 2147853656 (extractFunctions (guestShardAst20.map declToHOL)) = 2147878724 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard20_assignPcs).trans (by decide)
  have hnext21 : nextPcAfter guestLayoutL0 2147878724 (extractFunctions (guestShardAst21.map declToHOL)) = 2147911968 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard21_assignPcs).trans (by decide)
  have hnext22 : nextPcAfter guestLayoutL0 2147911968 (extractFunctions (guestShardAst22.map declToHOL)) = 2147944244 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard22_assignPcs).trans (by decide)
  have hnext23 : nextPcAfter guestLayoutL0 2147944244 (extractFunctions (guestShardAst23.map declToHOL)) = 2147968540 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard23_assignPcs).trans (by decide)
  have hnext24 : nextPcAfter guestLayoutL0 2147968540 (extractFunctions (guestShardAst24.map declToHOL)) = 2147994632 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard24_assignPcs).trans (by decide)
  have hnext25 : nextPcAfter guestLayoutL0 2147994632 (extractFunctions (guestShardAst25.map declToHOL)) = 2148026324 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard25_assignPcs).trans (by decide)
  have hnext26 : nextPcAfter guestLayoutL0 2148026324 (extractFunctions (guestShardAst26.map declToHOL)) = 2148047604 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard26_assignPcs).trans (by decide)
  have hnext27 : nextPcAfter guestLayoutL0 2148047604 (extractFunctions (guestShardAst27.map declToHOL)) = 2148072184 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard27_assignPcs).trans (by decide)
  have hnext28 : nextPcAfter guestLayoutL0 2148072184 (extractFunctions (guestShardAst28.map declToHOL)) = 2148102440 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard28_assignPcs).trans (by decide)
  have hnext29 : nextPcAfter guestLayoutL0 2148102440 (extractFunctions (guestShardAst29.map declToHOL)) = 2148125700 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard29_assignPcs).trans (by decide)
  have hnext30 : nextPcAfter guestLayoutL0 2148125700 (extractFunctions (guestShardAst30.map declToHOL)) = 2148147520 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard30_assignPcs).trans (by decide)
  have hnext31 : nextPcAfter guestLayoutL0 2148147520 (extractFunctions (guestShardAst31.map declToHOL)) = 2148175632 :=
    (nextPcAfter_eq_of_assignPcsPublic _ _ _ _ guestShard31_assignPcs).trans (by decide)
  rw [guestDecls, guestAst_eq_shards]
  simp only [List.map_append, extractFunctions_append, List.append_assoc]
  rw [assignPcsPublic_append, guestShard0_assignPcs, hnext0]
  rw [assignPcsPublic_append, guestShard1_assignPcs, hnext1]
  rw [assignPcsPublic_append, guestShard2_assignPcs, hnext2]
  rw [assignPcsPublic_append, guestShard3_assignPcs, hnext3]
  rw [assignPcsPublic_append, guestShard4_assignPcs, hnext4]
  rw [assignPcsPublic_append, guestShard5_assignPcs, hnext5]
  rw [assignPcsPublic_append, guestShard6_assignPcs, hnext6]
  rw [assignPcsPublic_append, guestShard7_assignPcs, hnext7]
  rw [assignPcsPublic_append, guestShard8_assignPcs, hnext8]
  rw [assignPcsPublic_append, guestShard9_assignPcs, hnext9]
  rw [assignPcsPublic_append, guestShard10_assignPcs, hnext10]
  rw [assignPcsPublic_append, guestShard11_assignPcs, hnext11]
  rw [assignPcsPublic_append, guestShard12_assignPcs, hnext12]
  rw [assignPcsPublic_append, guestShard13_assignPcs, hnext13]
  rw [assignPcsPublic_append, guestShard14_assignPcs, hnext14]
  rw [assignPcsPublic_append, guestShard15_assignPcs, hnext15]
  rw [assignPcsPublic_append, guestShard16_assignPcs, hnext16]
  rw [assignPcsPublic_append, guestShard17_assignPcs, hnext17]
  rw [assignPcsPublic_append, guestShard18_assignPcs, hnext18]
  rw [assignPcsPublic_append, guestShard19_assignPcs, hnext19]
  rw [assignPcsPublic_append, guestShard20_assignPcs, hnext20]
  rw [assignPcsPublic_append, guestShard21_assignPcs, hnext21]
  rw [assignPcsPublic_append, guestShard22_assignPcs, hnext22]
  rw [assignPcsPublic_append, guestShard23_assignPcs, hnext23]
  rw [assignPcsPublic_append, guestShard24_assignPcs, hnext24]
  rw [assignPcsPublic_append, guestShard25_assignPcs, hnext25]
  rw [assignPcsPublic_append, guestShard26_assignPcs, hnext26]
  rw [assignPcsPublic_append, guestShard27_assignPcs, hnext27]
  rw [assignPcsPublic_append, guestShard28_assignPcs, hnext28]
  rw [assignPcsPublic_append, guestShard29_assignPcs, hnext29]
  rw [assignPcsPublic_append, guestShard30_assignPcs, hnext30]
  rw [assignPcsPublic_append, guestShard31_assignPcs, hnext31, guestShard32_assignPcs]

theorem guest_all_kind : guestDecls.all declKindOk = true := by
  simp only [guestDecls, guestAst_eq_shards, List.map_append, List.all_append, guestShard0_kind, guestShard1_kind, guestShard2_kind, guestShard3_kind, guestShard4_kind, guestShard5_kind, guestShard6_kind, guestShard7_kind, guestShard8_kind, guestShard9_kind, guestShard10_kind, guestShard11_kind, guestShard12_kind, guestShard13_kind, guestShard14_kind, guestShard15_kind, guestShard16_kind, guestShard17_kind, guestShard18_kind, guestShard19_kind, guestShard20_kind, guestShard21_kind, guestShard22_kind, guestShard23_kind, guestShard24_kind, guestShard25_kind, guestShard26_kind, guestShard27_kind, guestShard28_kind, guestShard29_kind, guestShard30_kind, guestShard31_kind, guestShard32_kind, Bool.and_self]

private theorem all_congr_eq {α : Type} {xs : List α} {f g : α → Bool}
    (hfg : ∀ x, f x = g x) (h : xs.all f = true) : xs.all g = true := by
  rw [List.all_eq_true] at h ⊢
  intro x hx; rw [← hfg x]; exact h x hx

theorem guest_all_fnCheck :
    guestDecls.all (fun d => match d with | .function fi => fnCheck guestLayout guestBudget guestM fi | _ => true) = true := by
  simp only [guestDecls, guestAst_eq_shards, List.map_append, List.all_append, Bool.and_eq_true]
  exact ⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨⟨all_congr_eq (fun d => by cases d <;> rfl) guestShard0_fnCheck, all_congr_eq (fun d => by cases d <;> rfl) guestShard1_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard2_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard3_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard4_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard5_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard6_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard7_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard8_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard9_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard10_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard11_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard12_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard13_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard14_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard15_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard16_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard17_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard18_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard19_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard20_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard21_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard22_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard23_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard24_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard25_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard26_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard27_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard28_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard29_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard30_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard31_fnCheck⟩, all_congr_eq (fun d => by cases d <;> rfl) guestShard32_fnCheck⟩

theorem guest_globs_nodup : noDupBool guestLayout.globals = true := by decide
theorem guest_globs_len : decide (guestLayout.globals.length ≤ globalsWords) = true := by decide
theorem guest_exns_nodup : noDupBool guestLayout.exns = true := by decide
theorem guest_exns_len : decide (guestLayout.exns.length ≤ 2047) = true := by decide
theorem guest_fns_nodup : noDupBool (guestLayout.fns.map FnMeta.name) = true := by
  rw [noDupBool_iff_nodup]
  apply InitE.MetadataComputation.nodup_of_sorted_fingerprints
  decide_cbv
theorem guest_main_ok :
    (match guestLayout.lookupFn (ofString "main") with
     | some m => m.params.isEmpty && decide (guestBudget (ofString "main") ≤ stackSize / 8)
     | none => false) = true := by
  rw [cbv_guestLayout_lookupFn]; decide_cbv
theorem guest_totalFn_pos : decide (0 < totalFnBytes guestLayout) = true := by decide
private theorem totalCodeBytes_eq (decls : List (DeclHOL 64)) :
    totalCodeBytes decls = (bootstrapAnchorPc - initialPc) + 24 + (buildLayout decls).constPoolLen + totalFnBytes (buildLayout decls) := rfl
theorem guest_totalCode_le : decide (totalCodeBytes guestDecls ≤ codeSizeLimit) = true := by
  rw [totalCodeBytes_eq, guestLayout_eq]
  change decide ((bootstrapAnchorPc - initialPc) + 24 + constChainsByteLen guestConstChainsLit + totalFnBytes guestLayout ≤ codeSizeLimit) = true
  decide

private theorem programCheck_of_parts {decls : List (DeclHOL 64)} {budget : MlS → Nat} {M : Nat}
    {L : ProgLayout} (hL : buildLayout decls = L)
    (h1 : decls.all declKindOk = true)
    (h2 : noDupBool L.globals = true)
    (h3 : decide (L.globals.length ≤ globalsWords) = true)
    (h4 : noDupBool L.exns = true)
    (h5 : decide (L.exns.length ≤ 2047) = true)
    (h6 : noDupBool (L.fns.map FnMeta.name) = true)
    (h7 : (match L.lookupFn (ofString "main") with
      | some m => m.params.isEmpty && decide (budget (ofString "main") ≤ stackSize / 8)
      | none => false) = true)
    (h8 : decls.all (fun d => match d with | .function fi => fnCheck L budget M fi | _ => true) = true)
    (h9 : decide (0 < totalFnBytes L) = true)
    (h10 : decide (totalCodeBytes decls ≤ codeSizeLimit) = true) :
    programCheck decls budget M = true := by
  unfold programCheck; dsimp only; rw [hL]
  simp only [Bool.and_eq_true]
  refine ⟨⟨⟨⟨⟨⟨⟨⟨⟨h1, h2⟩, h3⟩, h4⟩, h5⟩, h6⟩, ?_⟩, ?_⟩, h9⟩, h10⟩
  · cases hlu : L.lookupFn (ofString "main") with
    | none => rw [hlu] at h7; exact h7
    | some m => rw [hlu] at h7; exact h7
  · exact all_congr_eq (fun d => by cases d <;> rfl) h8

theorem guest_programCheck : programCheck guestDecls guestBudget guestM = true :=
  programCheck_of_parts guestLayout_eq guest_all_kind guest_globs_nodup guest_globs_len
    guest_exns_nodup guest_exns_len guest_fns_nodup guest_main_ok
    guest_all_fnCheck guest_totalFn_pos guest_totalCode_le

end InitECandidate.Solver.PanDirect
