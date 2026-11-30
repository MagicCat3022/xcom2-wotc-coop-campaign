// While follow mode opens a screen, the frame UIChooseResearch submits as it opens is dropped
// (CoopFollowLists.DropsFrame, which CoopStrategyRuleset.SubmitGameStates asks).
// Break: CoopFollowLists.DroppedChanges does not name "Open Choose Research Event".
class CoopTest_FollowDropsOpenFrame extends CoopScriptTest;

function Run()
{
	local array<XComGameState> Pending;

	Pending.AddItem(class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Open Choose Research Event"));
	class'CoopFollowLists'.default.bDropFrames = true;
	Expect(class'CoopFollowLists'.static.DropsFrame(Pending), "DropsFrame kept the frame UIChooseResearch submits as it opens");
	class'CoopFollowLists'.default.bDropFrames = false;
}
