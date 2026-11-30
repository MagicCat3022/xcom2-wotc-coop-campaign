// While a follower pushes the Engineering room, CoopStrategyRuleset drops its greeting frame: UIFacility_Storage.InitScreen
// writes "Trigger Event: Shen Greeting" on each visit once T0_M5_WelcomeToEngineering is complete
// (CoopFollowRooms.DropsFrame).
// Break: IsOpenFrame does not list "Trigger Event: Shen Greeting".
class CoopTest_RoomGreetingDropped extends CoopScriptTest;

function Run()
{
	local array<XComGameState> Pending;

	Pending.AddItem(class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Trigger Event: Shen Greeting"));
	class'CoopFollowRooms'.default.bPushing = true;
	Expect(class'CoopFollowRooms'.static.DropsFrame(Pending), "the greeting frame was kept during a room push");
	class'CoopFollowRooms'.default.bPushing = false;
}
