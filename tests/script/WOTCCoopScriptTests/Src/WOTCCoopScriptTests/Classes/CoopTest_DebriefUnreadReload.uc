// A guest's post-mission screens (the line-up, loot and rewards recap) survive a reload of its Avenger while the guest
// has not ended them: another player's join, rejoin or resync sends every guest the campaign again (CoopEnterAvenger
// has no slot filter). The reload shows the screens again while they are unread and the history's BattleData is still
// their mission. Ended screens, or those of an earlier mission, stay gone. A return from a mission always shows them,
// and marks them unread at once: a reload before the Avenger is up shows them too.
// Break: CoopDebrief.Arm reads only after a return (unread screens are lost at the reload), or ignores the mission
// (ended or old screens come back), or CoopDebrief.Closed leaves the screens unread, or Arm(true) does not mark the
// return's screens unread (a reload before the Avenger is up loses them).
class CoopTest_DebriefUnreadReload extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_BattleData Battle;

	Frame = NewFrame();
	Battle = XComGameState_BattleData(Frame.CreateNewStateObject(class'XComGameState_BattleData'));
	Submit(Frame);

	// the summary is up, unread, for the history's mission
	class'CoopDebrief'.default.bUnread = true;
	class'CoopDebrief'.default.Mission = Battle.ObjectID;
	class'CoopDebrief'.default.bPending = false;
	class'CoopDebrief'.static.Arm(false);
	Expect(class'CoopDebrief'.default.bPending, "a reload while the summary of this mission is unread reads it again");
	Expect(!class'CoopDebrief'.default.bToShow, "the reload shows the summary only once the Avenger is up");

	class'CoopDebrief'.default.bPending = false;
	class'CoopDebrief'.static.Closed();
	class'CoopDebrief'.static.Arm(false);
	Expect(!class'CoopDebrief'.default.bPending, "a reload after the player closed the summary reads nothing");

	class'CoopDebrief'.default.bUnread = true;
	class'CoopDebrief'.default.Mission = Battle.ObjectID + 1;
	class'CoopDebrief'.static.Arm(false);
	Expect(!class'CoopDebrief'.default.bPending, "a reload reads no unread summary of another mission");

	class'CoopDebrief'.default.bUnread = false;
	class'CoopDebrief'.default.Mission = 0;
	class'CoopDebrief'.static.Arm(true);
	Expect(class'CoopDebrief'.default.bPending, "the return from a mission reads");

	// a second reload before the Avenger is up: no return anymore, and GuestOnAvenger has not run
	class'CoopDebrief'.static.Arm(false);
	Expect(class'CoopDebrief'.default.bPending, "a reload before the Avenger is up keeps the summary of the return");
}
