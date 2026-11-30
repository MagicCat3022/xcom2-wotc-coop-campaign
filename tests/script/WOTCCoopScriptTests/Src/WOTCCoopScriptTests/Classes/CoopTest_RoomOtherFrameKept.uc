// During a room push, CoopStrategyRuleset drops only the frames a room's InitScreen writes on an open; any other frame
// goes on to its other checks (CoopFollowRooms.DropsFrame). The Psi Lab's intro frame is one a room writes only on a
// first visit, which the follower does not open (OpenRefusal).
// Break: DropsFrame drops every frame of a room push.
class CoopTest_RoomOtherFrameKept extends CoopScriptTest;

function Run()
{
	local array<XComGameState> Pending;

	Pending.AddItem(class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Psi Lab Intro alert seen"));
	class'CoopFollowRooms'.default.bPushing = true;
	Expect(!class'CoopFollowRooms'.static.DropsFrame(Pending), "the intro frame was dropped during a room push");
	class'CoopFollowRooms'.default.bPushing = false;
}
