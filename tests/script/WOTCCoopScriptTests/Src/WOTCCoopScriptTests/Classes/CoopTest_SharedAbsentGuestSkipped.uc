// A guest that no longer watches the mission (it loads it again) loses its place in the queue, and the next player
// gets the token.
// Break: CoopSharedTurn.PopNext gives the token to a guest that does not watch the mission.
class CoopTest_SharedAbsentGuestSkipped extends CoopScriptTest;

function Run()
{
	local CoopRoster Roster;

	SharedTurnHost(Ints(1, 2));
	class'CoopSharedTurn'.static.TakeRequest(1);
	class'CoopSharedTurn'.static.TakeRequest(2);
	Roster = new class'CoopRoster';
	Roster.OnRemoteCommand("CoopLoading", IntParam(1));
	ExpectInt("the player who gets the token while player 1 loads the mission", class'CoopSharedTurn'.static.PopNext(), 2);
	ExpectInt("the next player once player 2 had the token", class'CoopSharedTurn'.static.PopNext(), class'CoopSharedTurn'.const.NOBODY);
}
