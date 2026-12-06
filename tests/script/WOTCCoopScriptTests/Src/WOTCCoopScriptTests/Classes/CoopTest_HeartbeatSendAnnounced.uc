// The host sends the campaign to its guest. The history goes out whole, and the engine blocks the host's game while it
// writes it, so the host tells its guest first: a beat with the send's phase leaves at once, and the history goes out
// once the beat had ANNOUNCE_LEAD to leave. The phase ends with the send. With no guest the history goes at once. A
// block that starts first (a story movie) sends it at once (SendAnnounced(true)), and WroteAgo tells the movie how long
// ago the history went out.
// Break: CoopTacticalNet.Announce writes the history at once.
class CoopTest_HeartbeatSendAnnounced extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;

	Net = TestNet();
	HostBeforeHellos();
	BatonPlayers(0, Ints(1));
	class'CoopLink'.default.WholeSendCount = 0;
	class'CoopLink'.default.bPartialResend = false;
	class'CoopTacticalNet'.static.HostSendCampaign();
	ExpectInt("whole histories sent at once", Net.HistorySends, 0);
	ExpectInts("the beat's slot and phase", SlotAndPhase(Net.LastInts("CoopBeat")), Ints(0, class'CoopHeartbeat'.const.PHASE_SENDING));

	class'CoopTacticalNet'.default.AnnouncedAt -= 1.0;
	class'CoopTacticalNet'.static.SendAnnounced();
	ExpectInt("whole histories sent after the beat left", Net.HistorySends, 1);
	ExpectInts("the beat's slot and phase after the send", SlotAndPhase(Net.LastInts("CoopBeat")), Ints(0, class'CoopHeartbeat'.const.PHASE_NONE));

	class'CoopTacticalNet'.static.HostSendCampaign();
	ExpectInt("whole histories sent at once, announced again", Net.HistorySends, 1);
	class'CoopTacticalNet'.static.SendAnnounced(true);
	ExpectInt("whole histories sent for a block that starts first", Net.HistorySends, 2);
	Expect(class'CoopTacticalNet'.static.WroteAgo() < 1.0, "the write is just now");
	class'CoopTacticalNet'.default.bWrote = false;
	Expect(class'CoopTacticalNet'.static.WroteAgo() > 900.0, "no write is 999 s ago");

	BatonPlayers(0);
	class'CoopTacticalNet'.static.HostSendCampaign();
	ExpectInt("whole histories sent with no guest", Net.HistorySends, 3);
	ExpectInt("phase of the host with no guest", class'CoopHeartbeat'.default.MyPhase, class'CoopHeartbeat'.const.PHASE_NONE);
}
