// A guest that gets player slot 2 in a campaign of two players raises its player count to 3 in a frame of the host's
// (CoopHostActions.CountPlayer, from the host's hello), so the Owner and squad slot buttons offer player 2. The squad
// slot owners and the soldiers' owners stay as the host set them.
// Break: CountPlayer leaves the count at 2, or sets it as @players does (CoopHostActions.SetPlayerCount, which gives
// the squad slots out again in the default split).
class CoopTest_JoinCountsPlayer extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_CoopCampaign Coop;
	local XComGameState_Unit HostSoldier, GuestSoldier;

	Frame = NewFrame();
	Coop = XComGameState_CoopCampaign(Frame.CreateNewStateObject(class'XComGameState_CoopCampaign'));
	Coop.PlayerCount = 2;
	Coop.SquadSlotOwner = Ints(0, 1, 1);
	HostSoldier = AddUnit(Frame, 0);
	GuestSoldier = AddUnit(Frame, 1);
	Submit(Frame);

	Frame = class'CoopHostActions'.static.CountPlayer(2);
	Expect(Frame != none, "no frame counts player 2");
	if (Frame == none)
	{
		return;
	}
	Submit(Frame);    // a commandlet has no ruleset that submits it
	Coop = class'XComGameState_CoopCampaign'.static.Get();
	ExpectInt("players", Coop.PlayerCount, 3);
	ExpectInts("squad slot owners", Coop.SquadSlotOwner, Ints(0, 1, 1));
	ExpectInt("owner of the host's soldier", class'CoopOwnership'.static.OwnerOf(
		XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(HostSoldier.ObjectID))), 0);
	ExpectInt("owner of player 1's soldier", class'CoopOwnership'.static.OwnerOf(
		XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(GuestSoldier.ObjectID))), 1);
}
