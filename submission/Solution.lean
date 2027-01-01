import InitE
import InitECandidate.Solver.PanDirect.GuestInstance

-- Dependency on Layr-Labs/evm.fast#120 (FillAmort): 02a3a196-295f-4741-8883-4fefc76a25ef
-- V2 builds on the heap-charge certificate 7a3babd8-af9f-4df6-88f9-cb373e46aa79.
-- V3 extends V2, Git tree 955a0427533f8ede83b069db5acf2f9b4165f73d.
-- V4 extends V3, Git tree 4063fbaed0a705b9846178bfd8341f5f1c0354c7.
-- V5 extends V4, Git tree 4604f4851e4acef8f4cff147f07382502d2ad30d.
namespace InitE.Challenge
open Flapjack

/-- The direct-ROM submission compiled from `Guest.Software.guestAst` via `PanDirect`,
claimed at a finite step bound (`bootSteps + 7058 * bMain`). -/
def submission : InitE.Submission :=
  InitECandidate.Solver.PanDirect.guestSubmission

/-- The certified step bound. -/
def claimedScore : InitE.NatE := .finite 83580843550762775025915966

theorem certificate : InitE.Certificate submission claimedScore :=
  InitECandidate.Solver.PanDirect.guest_certificate

end InitE.Challenge
