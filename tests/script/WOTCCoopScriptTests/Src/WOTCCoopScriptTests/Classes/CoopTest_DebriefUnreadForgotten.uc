// A guest's unread mission summary (CoopDebrief.bUnread) is forgotten when the guest leaves the session: the player
// stops a join or the wait for the host (GuestStop), the host does not come back (GuestGaveUp), the host quit the
// game (CoopLeaving.HostQuit), or the guest joins another host (GuestConnect). ObjectIDs are small numbers, so another
// campaign's BattleData can have the old mission's ID, and an unread summary left over would show on that campaign's
// Avenger. A reconnect to the same host keeps the summary: the reload after it shows it again.
// Break: one of those paths leaves bUnread and the mission set (the other campaign's reload reads the old summary),
// or GuestConnect forgets the summary at a reconnect to the same host.
class CoopTest_DebriefUnreadForgotten extends CoopScriptTest;

var int BattleID;

function Run()
{
	local XComGameState Frame;

	TestNet();    // a connection attempt (GuestConnect) goes nowhere
	Frame = NewFrame();
	BattleID = Frame.CreateNewStateObject(class'XComGameState_BattleData').ObjectID;
	Submit(Frame);
	class'CoopLink'.default.GuestHost = "10.0.0.9";
	class'CoopLink'.default.GuestPort = 7778;
	class'CoopLink'.default.bGuestSteam = false;

	Unread();
	class'CoopLink'.static.GuestStop("the player cancelled the join");
	ExpectForgotten("the player stops the wait for the host");

	Unread();
	class'CoopLink'.default.GuestHost = "10.0.0.9";
	class'CoopLink'.static.GuestGaveUp();
	ExpectForgotten("the host did not come back");

	Unread();
	class'CoopLeaving'.static.HostQuit();
	ExpectForgotten("the host quit the game");

	Unread();
	class'CoopLink'.default.GuestHost = "10.0.0.9";
	class'CoopLink'.static.GuestConnect("10.0.0.9", 7778);
	Expect(class'CoopDebrief'.default.bUnread, "a reconnect to the same host forgets the summary");
	Expect(class'CoopDebrief'.default.Mission == BattleID, "a reconnect to the same host forgets the summary's mission");

	class'CoopLink'.static.GuestConnect("10.0.0.10", 7778);
	ExpectForgotten("the guest joins another host");

	// leave no connection state behind for the tests that follow
	class'CoopLink'.default.GuestHost = "";
	class'CoopLink'.default.bJoinRetry = false;
	class'CoopLink'.default.bForcePending = false;
	class'CoopLeaving'.default.EndedBy = "";
}

// The summary of the history's mission is up and unread
function Unread()
{
	class'CoopDebrief'.default.bUnread = true;
	class'CoopDebrief'.default.Mission = BattleID;
	class'CoopDebrief'.default.bPending = false;
}

// Another campaign's Avenger loads with a BattleData of the same ID (the history here): it reads no summary
function ExpectForgotten(string When)
{
	class'CoopDebrief'.static.Arm(false);
	Expect(!class'CoopDebrief'.default.bPending, When $ ": a reload in a campaign with the same mission ID reads a summary");
	Expect(!class'CoopDebrief'.default.bUnread, When $ ": the summary stays unread");
	Expect(class'CoopDebrief'.default.Mission == 0, When $ ": the summary's mission stays");
}
