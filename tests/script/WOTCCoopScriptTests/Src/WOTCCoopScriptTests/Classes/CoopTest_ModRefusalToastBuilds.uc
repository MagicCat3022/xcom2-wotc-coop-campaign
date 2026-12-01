// The host refuses a new guest on another build of this mod before the guest's name comes; the name then comes, and
// the toast names the guest's build, then the host's.
// Break: CoopRoster.JoinRefused keeps no comparison for the toast that waits for the name, or RefusalText leaves the
// builds out or swaps them.
class CoopTest_ModRefusalToastBuilds extends CoopScriptTest;

function Run()
{
	local CoopRoster Roster;
	local array<byte> Params;

	HostBeforeHellos();
	class'CoopRoster'.default.PlayerNames.Length = 0;
	class'CoopRoster'.default.PlayerNames.Length = class'CoopRoster'.const.MAX_PLAYERS;
	class'CoopRoster'.default.Toasts.Length = 0;
	class'CoopRoster'.default.RefusedSlot = 0;
	class'CoopRoster'.static.JoinRefused(1, " -WOTCCoopCampaign build 11111111 +WOTCCoopCampaign build 22222222");
	Params = IntParam(1);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String("Ann", Params);
	Roster = new class'CoopRoster';
	Roster.OnRemoteCommand("CoopName", Params);
	ExpectStr("the toasts", Toasts(), "Ann's mods differ: join refused (co-op mod version 22222222, yours 11111111)");
	class'CoopRoster'.default.Toasts.Length = 0;
	class'CoopRoster'.default.PlayerNames.Length = 0;
}
