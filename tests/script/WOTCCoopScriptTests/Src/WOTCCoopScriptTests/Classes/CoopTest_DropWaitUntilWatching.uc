// A guest who had loaded the mission and drops keeps its soldiers, and its group's turn waits for it, until it watches the
// mission again: reconnected, the mission history acknowledged, its map loaded ("CoopLoaded") and its ruleset watching the
// turns ("CoopWatching"). A turn handed to it before then arrives before its ruleset can take it. The host's status line
// says why it waits, first the reconnect and then the mission load, and gives one time: when the host takes over.
// Break: CoopDropWait.IsReady counts a connected guest as ready (the reconnect or the ack ends the wait), IsReady does not
// need "CoopWatching" (the map load alone ends it), CoopRole.ControllerOf gives an awaited guest's soldiers to the host,
// CoopDropWait.Phase calls a connected guest reconnecting, or CoopDropWait.Line adds the time the guest is away.
class CoopTest_DropWaitUntilWatching extends CoopScriptTest;

function Run()
{
	local CoopDropWait Listener;
	local CoopRoster Roster;
	local CoopTacticalNet Net;

	Listener = new class'CoopDropWait';
	Roster = new class'CoopRoster';
	Net = new class'CoopTacticalNet';
	DropGuestInMission(1);
	Expect(class'CoopDropWait'.static.IsAwaited(1), "the host does not wait for the guest that dropped");
	ExpectInt("who gives orders to the away guest's soldiers", class'CoopRole'.static.ControllerOf(1), 1);
	ExpectText("status line while the guest is away", class'CoopStatusLine'.static.Text(), "Waiting for Player 2 to reconnect. You take over in");

	class'CoopRole'.static.SlotConnected(1, 0);
	class'CoopTacticalNet'.default.MissionAckSlots = Ints(1);
	Net.OnRemoteCommand("CoopMissionHistoryAck", IntParam(1));
	class'CoopDropWait'.static.Tick();
	Expect(class'CoopDropWait'.static.IsAwaited(1), "the wait ended when the guest reconnected and acknowledged the mission");
	ExpectText("status line after the reconnect", class'CoopStatusLine'.static.Text(), "Player 2 is loading the mission. You take over in");

	Roster.OnRemoteCommand("CoopLoading", IntParam(1));
	class'CoopDropWait'.static.Tick();
	Expect(class'CoopDropWait'.static.IsAwaited(1), "the wait ended while the guest loads the map");

	Roster.OnRemoteCommand("CoopLoaded", IntParam(1));
	class'CoopDropWait'.static.Tick();
	Expect(class'CoopDropWait'.static.IsAwaited(1), "the wait ended when the map was loaded, before the guest's ruleset watches");
	ExpectText("status line after the map load", class'CoopStatusLine'.static.Text(), "Player 2 is loading the mission. You take over in");
	ExpectInt("who gives orders to the loading guest's soldiers", class'CoopRole'.static.ControllerOf(1), 1);

	Listener.OnRemoteCommand("CoopWatching", IntParam(1));
	class'CoopDropWait'.static.Tick();
	Expect(!class'CoopDropWait'.static.IsAwaited(1), "the wait goes on after the guest watches the mission");
	ExpectInt("who gives orders to the guest's soldiers once it is back", class'CoopRole'.static.ControllerOf(1), 1);
	Expect(class'CoopStatusLine'.static.Text() == "", "status line after the wait: \"" $ class'CoopStatusLine'.static.Text() $ "\"");
}
