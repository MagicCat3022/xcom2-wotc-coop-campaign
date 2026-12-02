// A guest's mission summary survives a reload of its Avenger while the guest has not closed it: another player's join,
// rejoin or resync sends every guest the campaign again (CoopEnterAvenger has no slot filter). The reload reads the
// summary again while the summary is unread and the history's BattleData is still its mission. A closed summary, or
// one of an earlier mission, stays gone. A return from a mission always reads, and marks its summary unread at once:
// a reload before the Avenger is up reads it too.
// Break: CoopDebrief.Arm reads only after a return (an unread summary is lost at the reload), or ignores the mission
// (a closed or an old summary comes back), or CoopDebrief.Closed leaves the summary unread, or Arm(true) does not mark
// the return's summary unread (a reload before the Avenger is up loses it).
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
