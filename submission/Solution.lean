import InitE
import InitECandidate.Solver.PanDirect.GuestInstance

-- Dependency on Layr-Labs/evm.fast#120 (FillAmort): 02a3a196-295f-4741-8883-4fefc76a25ef
namespace InitE.Challenge
open Flapjack

/-- The direct-ROM submission compiled from `Guest.Software.guestAst` via `PanDirect`,
claimed at a finite step bound (`bootSteps + 7058 * bMain`). -/
def submission : InitE.Submission :=
  InitECandidate.Solver.PanDirect.guestSubmission

/-- The certified step bound. -/
def claimedScore : InitE.NatE := .finite 158686855480767266830371194

theorem certificate : InitE.Certificate submission claimedScore :=
  InitECandidate.Solver.PanDirect.guest_certificate

end InitE.Challenge
