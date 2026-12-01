// The host refuses a new guest for its mods before the guest's name comes; the name then comes, and one toast names
// the guest.
// Break: CoopRoster.JoinRefused toasts at once without the name, or the "CoopName" that follows the refusal shows no
// toast.
class CoopTest_ModRefusalToastNamed extends CoopScriptTest;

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
	class'XComGameStateNetworkManager'.static.AddCommandParam_String("Ann", Params);
	Roster = new class'CoopRoster';
	Roster.OnRemoteCommand("CoopName", Params);
	ExpectStr("the toasts", Toasts(), "Ann's mods differ: join refused");
	class'CoopRoster'.default.Toasts.Length = 0;
	class'CoopRoster'.default.PlayerNames.Length = 0;
}
