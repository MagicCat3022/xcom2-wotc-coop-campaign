// With the mod check on, a guest claims slot 1, which player 1's game holds, and waits for a roll call. Its answer to
// the host's mod list comes during the wait and matches. When the roll call ends, the guest gets its slot and its join
// goes on: no join waits for a mods answer.
// Break: the host drops a mods answer of a hello that waits for a roll call (CoopJoin.OnModsResult), so the join waits
// for an answer that does not come again.
class CoopTest_ModsAnswerDuringRollCall extends CoopScriptTest;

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
	class'CoopJoin'.static.OnModsResult(true, "", 11);

	Hello(12, 1);
	class'CoopJoin'.static.OnModsResult(true, "", 12);
	class'CoopRole'.static.RollCallDone();
	ExpectInt("joins waiting for a mods answer", class'CoopJoin'.default.ApprovalNonces.Length, 0);
}
