// With the mod check on, a new player joins a campaign of two players while player 1 is there, and its mods match. It
// gets player slot 2, and the host raises the campaign's player count to 3 in a frame (CoopHostActions.CountPlayer), so
// the Owner and squad slot buttons offer player 2. The squad slot owners stay as the host set them.
// Break: the host does not count the new player once its mods match (CoopJoin.AdmitGuest), CountPlayer leaves the count
// at 2, or it sets the count as @players does (CoopHostActions.SetPlayerCount, which gives the squad slots out again in
// the default split).
class CoopTest_JoinCountsPlayer extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_CoopCampaign Coop;

	HostRuleset();
	HostBeforeHellos();
	class'CoopJoin'.default.bGateJoinOnMods = true;
	Frame = NewFrame();
	Coop = XComGameState_CoopCampaign(Frame.CreateNewStateObject(class'XComGameState_CoopCampaign'));
	Coop.PlayerCount = 2;
	Coop.SquadSlotOwner = Ints(0, 1, 1);
	Submit(Frame);
	Hello(11, 1);

	Hello(21, 0);
	class'CoopJoin'.static.OnModsResult(true, "", 21);
	Coop = class'XComGameState_CoopCampaign'.static.Get();
	ExpectInt("players", Coop.PlayerCount, 3);
	ExpectInts("squad slot owners", Coop.SquadSlotOwner, Ints(0, 1, 1));
}
