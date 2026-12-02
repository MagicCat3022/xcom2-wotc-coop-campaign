// The host refuses a new guest for its mods before the guest's name comes; the name then comes and goes into the
// refusal's toast only: the host keeps no name for the slot, so its player panel lists no player who left there.
// Break: the "CoopName" that follows the refusal stores the name (CoopRoster.SetName), before or after the toast.
class CoopTest_RefusedGuestNotListed extends CoopScriptTest;

function Run()
{
	local CoopRoster Roster;
	local array<byte> Params;

	HostBeforeHellos();
	class'CoopRoster'.default.PlayerNames.Length = 0;
	class'CoopRoster'.default.PlayerNames.Length = class'CoopRoster'.const.MAX_PLAYERS;
	class'CoopRoster'.default.Toasts.Length = 0;
	class'CoopRoster'.default.RefusedSlot = 0;
	class'CoopRoster'.static.JoinRefused(1, " +CoopDummyMod");
	Params = IntParam(1);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String("Bob", Params);
	Roster = new class'CoopRoster';
	Roster.OnRemoteCommand("CoopName", Params);
	ExpectStr("the toasts", Toasts(), "Bob's mods differ: join refused");
	ExpectStr("the name the host keeps for player 1", class'CoopRoster'.default.PlayerNames[1], "");
	class'CoopRoster'.default.Toasts.Length = 0;
	class'CoopRoster'.default.PlayerNames.Length = 0;
}
