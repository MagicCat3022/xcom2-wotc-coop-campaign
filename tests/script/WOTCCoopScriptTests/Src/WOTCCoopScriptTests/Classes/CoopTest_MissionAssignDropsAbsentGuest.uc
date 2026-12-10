// The host gives a soldier to a guest in a mission, and the guest leaves before the next XCOM turn: the request is
// dropped, the soldier stays the host's, and the host reads why. Given anyway, the soldier went to a player nobody
// plays for.
// Break: CoopMissionAssign.Apply skips the check of the request's player.
class CoopTest_MissionAssignDropsAbsentGuest extends CoopScriptTest;

function Run()
{
	local XComGameState_Unit Soldier, Other;
	local XComGameState Frame;

	class'CoopTest_MissionAssignLatestPick'.static.AssignMission(Ints(1), Soldier, Other);
	class'CoopRoster'.default.PlayerNames.Length = 2;
	class'CoopRoster'.default.PlayerNames[0] = "Ann";
	class'CoopRoster'.default.PlayerNames[1] = "Bob";
	Expect(class'CoopMissionAssign'.static.Queue(Soldier.ObjectID, 1), "the pick of player 1 was refused");

	class'CoopRole'.default.ConnectedSlots.Length = 0;
	ExpectInt("the request once player 1 left", class'CoopMissionAssign'.static.PendingOwner(Soldier.ObjectID), class'CoopOwnership'.const.NO_OWNER);
	Frame = NewFrame();
	ExpectInt("soldiers given at the turn's begin", class'CoopMissionAssign'.static.Apply(Frame), 0);
	Expect(Frame.GetGameStateForObjectID(Soldier.ObjectID) == none, "the turn's frame changed the soldier");
	`XCOMHISTORY.CleanupPendingGameState(Frame);
	ExpectText("the host's toast", Toasts(), "stays with Ann: Bob is not in the mission.");
	class'CoopTest_MissionAssignLatestPick'.static.EndAssignMission();
}
