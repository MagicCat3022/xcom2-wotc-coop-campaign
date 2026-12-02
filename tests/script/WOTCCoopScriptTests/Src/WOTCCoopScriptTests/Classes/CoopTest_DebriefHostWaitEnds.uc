// A guest's mission summary, and the status line once the guest closes it, say that the guest waits for the host
// while the host's XComHQ has a mission (its post-mission screens: ExitPostMissionSequence clears MissionRef). Once the
// mission is cleared the wait ends for good: the host's next launch, which sets a mission again, brings no wait back.
// Break: CoopDebrief.HostWait keeps waiting after the host's mission is cleared.
class CoopTest_DebriefHostWaitEnds extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_HeadquartersXCom XComHQ;

	class'CoopRoster'.default.PlayerNames.Length = 0;
	class'CoopRoster'.default.PlayerNames.AddItem("Ann");
	class'CoopDebrief'.default.bWaiting = true;
	Frame = NewFrame();
	XComHQ = XComGameState_HeadquartersXCom(Frame.CreateNewStateObject(class'XComGameState_HeadquartersXCom'));
	XComHQ.MissionRef.ObjectID = 7;
	Submit(Frame);
	ExpectStr("the wait while the host has its mission", class'CoopDebrief'.static.HostWait(),
		"Waiting for Ann to finish reviewing the mission.");

	SetMission(XComHQ, 0);
	ExpectStr("the wait once the host's mission is cleared", class'CoopDebrief'.static.HostWait(), "");
	SetMission(XComHQ, 9);
	ExpectStr("the wait at the host's next launch", class'CoopDebrief'.static.HostWait(), "");
}

static function SetMission(XComGameState_HeadquartersXCom XComHQ, int MissionID)
{
	local XComGameState Frame;

	Frame = NewFrame();
	XComGameState_HeadquartersXCom(Frame.ModifyStateObject(class'XComGameState_HeadquartersXCom', XComHQ.ObjectID)).MissionRef.ObjectID = MissionID;
	Submit(Frame);
}
