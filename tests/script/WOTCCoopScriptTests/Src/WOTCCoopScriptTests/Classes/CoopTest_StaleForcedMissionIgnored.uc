// A guest hands the host a forced mission or the campaign's loss from its clock (CoopClockHandOver). From a slot that is
// not live the host raises neither. From a live slot it does.
// Break: CoopClockHandOver acts on the command of a slot that is not live.
class CoopTest_StaleForcedMissionIgnored extends CoopScriptTest;

function Run()
{
	local CoopClockHandOver Listener;

	BatonPlayers(0, Ints(2));
	Listener = new class'CoopClockHandOver';
	class'CoopClockHandOver'.default.PendingFrom = -1;
	class'CoopClockHandOver'.default.PendingMission = 0;
	class'CoopClockHandOver'.default.bPendingLoss = false;
	Listener.OnRemoteCommand("CoopForcedMission", IntParams(Ints(77, 1)));
	ExpectInt("the player a forced mission is pending from", class'CoopClockHandOver'.default.PendingFrom, -1);
	Listener.OnRemoteCommand("CoopForcedLoss", IntParams(Ints(1)));
	Expect(!class'CoopClockHandOver'.default.bPendingLoss, "a loss is pending from a player that is not live");

	Listener.OnRemoteCommand("CoopForcedMission", IntParams(Ints(77, 2)));
	ExpectInt("the player a forced mission is pending from, live", class'CoopClockHandOver'.default.PendingFrom, 2);
	class'CoopClockHandOver'.default.PendingFrom = -1;
}
