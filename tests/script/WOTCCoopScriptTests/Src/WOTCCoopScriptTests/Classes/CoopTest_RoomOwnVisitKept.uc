// A player's own visit to Engineering keeps its greeting frame: CoopStrategyRuleset drops it only while a follower
// pushes a room (CoopFollowRooms.DropsFrame).
// Break: DropsFrame drops the listed frames whether or not a room push runs.
class CoopTest_RoomOwnVisitKept extends CoopScriptTest;

function Run()
{
	local array<XComGameState> Pending;

	Pending.AddItem(class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Trigger Event: Shen Greeting"));
	class'CoopFollowRooms'.default.bPushing = false;
	Expect(!class'CoopFollowRooms'.static.DropsFrame(Pending), "the greeting frame was dropped outside a room push");
}
