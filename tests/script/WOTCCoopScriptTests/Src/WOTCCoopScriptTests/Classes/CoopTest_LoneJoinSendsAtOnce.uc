// With the mod check on, a guest joins the host on the Avenger with no other join under way, and its mods match: the
// campaign goes out at once (CoopLink.ScheduleJoinSend), not JoinCoalesceSeconds (3 s, XComCoopCampaign.ini) later.
// Two guests join together: the first one's match waits the 3 s while the second one's mod check is out, so that both
// share one send. The fixed 3 s took 4.2 s from slot to send (median of 986 lab joins of 2026-12-06 and 07).
// Break: every join waits JoinCoalesceSeconds, or a join sends at once while another join's mod check is out.
class CoopTest_LoneJoinSendsAtOnce extends CoopScriptTest;

function Run()
{
	local float Now;

	TestNet();
	HostBeforeHellos();
	class'CoopJoin'.default.bGateJoinOnMods = true;
	class'CoopLink'.default.JoinCoalesceSeconds = 3;    // XComCoopCampaign.ini
	class'CoopTacticalNet'.default.CampaignAckSlots.Length = 0;
	class'CoopTacticalNet'.default.HeldSend = "";
	class'CoopTacticalNet'.default.AnnouncedKinds.Length = 0;
	Hello(11, 0);
	Now = class'CoopLink'.static.Now();
	class'CoopJoin'.static.OnModsResult(true, "", 11);
	Expect(class'CoopLink'.default.bJoinSendPending, "no campaign send for the lone join");
	ExpectInt("seconds to the lone join's send", Round(class'CoopLink'.default.JoinSendAt - Now), 0);

	HostBeforeHellos();
	class'CoopJoin'.default.bGateJoinOnMods = true;
	Hello(21, 0);
	Hello(31, 0);
	Now = class'CoopLink'.static.Now();
	class'CoopJoin'.static.OnModsResult(true, "", 21);
	Expect(class'CoopLink'.default.bJoinSendPending, "no campaign send for the first of two joins");
	ExpectInt("seconds to the send while the second join's mod check is out", Round(class'CoopLink'.default.JoinSendAt - Now), 3);
	class'CoopLink'.default.bJoinSendPending = false;
}
