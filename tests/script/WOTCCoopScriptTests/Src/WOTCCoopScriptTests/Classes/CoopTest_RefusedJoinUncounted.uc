// With the mod check on, a new player whose mods differ joins a campaign of two players while player 1 is there. Its
// hello gets it player slot 2; the host then refuses the join, and the campaign still has two players.
// Break: the host counts the new player at its hello, before its mods answer (CoopHostActions.CountPlayer from
// CoopJoin.HostOnHello).
class CoopTest_RefusedJoinUncounted extends CoopScriptTest;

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
	Submit(Frame);
	Hello(11, 1);

	Hello(21, 0);
	class'CoopJoin'.static.OnModsResult(false, "-CoopDummyA", 21);
	ExpectInt("players", class'XComGameState_CoopCampaign'.static.Get().PlayerCount, 2);
}
