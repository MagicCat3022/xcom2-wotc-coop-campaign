// In the aliens' turn the host logs why the frames due wait (CoopSharedTurn.LogAlienHold). While the only guest is
// away, dropped and awaited, they wait for it to be back; once it connects again they wait for its acknowledgement of
// the mission history. A host with no guest connected and none awaited gives no reason.
// Break: LogAlienHold returns while no guest is connected, or gives the away reason with no guest awaited.
class CoopTest_SharedAlienHoldWhileGuestAway extends CoopScriptTest;

function Run()
{
	AlienTurnHost(Ints(1), Ints(1));
	RollCallUnanswered();
	Expect(class'CoopDropWait'.static.IsAwaited(1) && class'CoopRole'.default.ConnectedSlots.Length == 0,
		"the dropped guest is still connected or not awaited");
	class'CoopSharedTurn'.static.LogAlienHold(12, false);
	Expect(class'CoopSharedTurn'.default.AlienHold == "away",
		"why the frames wait while the guest is away: \"" $ class'CoopSharedTurn'.default.AlienHold $ "\"");

	class'CoopRole'.static.SlotConnected(1, 0);
	class'CoopTacticalNet'.default.MissionAckSlots = Ints(1);
	class'CoopSharedTurn'.static.LogAlienHold(12, false);
	Expect(class'CoopSharedTurn'.default.AlienHold == "mission[1]",
		"why the frames wait once the guest is back: \"" $ class'CoopSharedTurn'.default.AlienHold $ "\"");
	class'CoopTacticalNet'.default.MissionAckSlots.Length = 0;

	AlienTurnHost(Ints(1), Ints(1));
	class'CoopRole'.default.ConnectedSlots.Length = 0;
	class'CoopSharedTurn'.static.LogAlienHold(12, false);
	Expect(class'CoopSharedTurn'.default.AlienHold == "",
		"why the frames wait with no guest and none awaited: \"" $ class'CoopSharedTurn'.default.AlienHold $ "\"");
}
