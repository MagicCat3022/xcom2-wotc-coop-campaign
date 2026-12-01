// Bob left player slot 1. Carol's game, a new player with other mods, gets that slot; the host refuses it, and the
// refusal's toast names Carol once her name comes, not Bob.
// Break: CoopJoin.AnswerHello keeps the slot's last player's name when it gives the slot to a new player.
class CoopTest_NewPlayerSlotForgetsName extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_CoopCampaign Coop;
	local CoopRoster Roster;
	local array<byte> Params;

	HostRuleset();
	HostBeforeHellos();
	class'CoopJoin'.default.bGateJoinOnMods = true;
	Frame = NewFrame();
	Coop = XComGameState_CoopCampaign(Frame.CreateNewStateObject(class'XComGameState_CoopCampaign'));
	Coop.PlayerCount = 2;
	Submit(Frame);
	class'CoopRoster'.default.PlayerNames.Length = 0;
	class'CoopRoster'.default.PlayerNames.Length = class'CoopRoster'.const.MAX_PLAYERS;
	class'CoopRoster'.default.PlayerNames[0] = "Ann";
	class'CoopRoster'.default.PlayerNames[1] = "Bob";
	class'CoopRoster'.default.Toasts.Length = 0;
	class'CoopRoster'.default.RefusedSlot = 0;

	Hello(21, 0);
	class'CoopJoin'.static.OnModsResult(false, "-CoopDummyA", 21);
	ExpectStr("the toasts before Carol's name", Toasts(), "");
	Params = IntParam(1);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String("Carol", Params);
	Roster = new class'CoopRoster';
	Roster.OnRemoteCommand("CoopName", Params);
	ExpectStr("the toasts", Toasts(), "Carol's mods differ: join refused");
	class'CoopRoster'.default.Toasts.Length = 0;
	class'CoopRoster'.default.PlayerNames.Length = 0;
}
