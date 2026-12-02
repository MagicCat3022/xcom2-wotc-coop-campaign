// A "CoopWatching" from a slot that is not connected does not mark the guest as watching the mission. One from a
// connected slot does.
// Break: CoopDropWait marks a slot that is not live as watching.
class CoopTest_StaleWatchingIgnored extends CoopScriptTest;

function Run()
{
	local CoopDropWait Listener;

	HostInMission();
	class'CoopRole'.default.ConnectedSlots = Ints(2);
	Listener = new class'CoopDropWait';
	Listener.OnRemoteCommand("CoopWatching", IntParam(1));
	Expect(class'CoopDropWait'.default.Watching.Length < 2 || class'CoopDropWait'.default.Watching[1] == 0,
		"player 1 watches the mission on a connection that is not live");

	Listener.OnRemoteCommand("CoopWatching", IntParam(2));
	Expect(class'CoopDropWait'.default.Watching.Length > 2 && class'CoopDropWait'.default.Watching[2] == 1,
		"player 2 does not watch the mission");
}
