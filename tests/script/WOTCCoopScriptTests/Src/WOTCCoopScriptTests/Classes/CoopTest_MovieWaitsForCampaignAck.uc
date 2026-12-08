// The host is back on the Avenger after a mission, and its guest has rejoined. A story movie blocks the host's game, and
// the paced campaign transfer with it, so the movie waits until the guest has acknowledged the campaign: the hold ends
// with the last ack (CoopNarrativeMgr.HoldKind, CoopLink.CampaignOnItsWay). Run
// 20261207-084332-test_missionend-r27vqpg4: the movie started as the guest came back, and its campaign came 99 s later.
// Break: the movie's hold ends when the mission's guests are back, before the campaign reached them.
class CoopTest_MovieWaitsForCampaignAck extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;
	local array<int> Acks;

	Net = TestNet();
	HostBeforeHellos();
	BatonPlayers(0, Ints(1));
	class'CoopTacticalNet'.default.CampaignAckSlots.Length = 0;
	class'CoopTacticalNet'.default.HeldSend = "";
	class'CoopTacticalNet'.static.HostSendCampaign();
	ExpectInt("hold while the campaign is announced", class'CoopNarrativeMgr'.static.HoldKind(true, false,
		class'CoopLink'.static.CampaignOnItsWay()), class'CoopNarrativeMgr'.const.HOLD_CAMPAIGN);
	class'CoopTacticalNet'.static.SendAnnounced(true);
	ExpectInt("whole histories sent", Net.HistorySends, 1);
	ExpectInt("hold while the guest's ack is missing", class'CoopNarrativeMgr'.static.HoldKind(true, false,
		class'CoopLink'.static.CampaignOnItsWay()), class'CoopNarrativeMgr'.const.HOLD_CAMPAIGN);
	Acks = class'CoopTacticalNet'.default.CampaignAckSlots;
	class'CoopTacticalNet'.static.TakeAck(Acks, 1);
	class'CoopTacticalNet'.default.CampaignAckSlots = Acks;
	ExpectInt("hold after the guest's ack", class'CoopNarrativeMgr'.static.HoldKind(true, false,
		class'CoopLink'.static.CampaignOnItsWay()), class'CoopNarrativeMgr'.const.HOLD_NONE);
	BatonPlayers(0);
}
