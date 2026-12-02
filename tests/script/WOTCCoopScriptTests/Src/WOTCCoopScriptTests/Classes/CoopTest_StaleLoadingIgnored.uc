// Player 1's connection closed (the roll call that follows has not ended). A "CoopLoading" it sent before the close does
// not mark it as loading: the host would wait for a load that never ends. Player 2's does.
// Break: CoopRoster marks a guest as loading for a slot that is not live.
class CoopTest_StaleLoadingIgnored extends CoopScriptTest;

function Run()
{
	local CoopRoster Roster;

	HostWithTwoGuests();
	AgeBeat(1, class'CoopHeartbeat'.default.SilenceSeconds + 1);
	class'CoopHeartbeat'.static.Watch();
	Roster = new class'CoopRoster';
	Roster.OnRemoteCommand("CoopLoading", IntParam(1));
	Expect(class'CoopRoster'.default.LoadingFlags.Length < 2 || class'CoopRoster'.default.LoadingFlags[1] == 0,
		"player 1 loads a map after its connection closed");

	Roster.OnRemoteCommand("CoopLoading", IntParam(2));
	Expect(class'CoopRoster'.default.LoadingFlags.Length > 2 && class'CoopRoster'.default.LoadingFlags[2] != 0,
		"player 2 does not load a map");
}
