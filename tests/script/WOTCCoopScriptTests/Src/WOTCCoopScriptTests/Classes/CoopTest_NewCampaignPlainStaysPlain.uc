// A new campaign confirmed with the box clear is a normal campaign, also right after a co-op one: the choice of the
// screen before does not carry over.
// Break: CoopNewCampaign.Confirmed arms the request without the box, or Reset leaves the ticked box in place for the
// next new campaign screen.
class CoopTest_NewCampaignPlainStaysPlain extends CoopScriptTest;

function Run()
{
	class'CoopNewCampaign'.static.Reset();
	class'CoopNewCampaign'.static.Confirmed();
	Expect(!class'CoopNewCampaign'.static.TakeHostRequest(true), "a campaign without the box hosted by itself");

	class'CoopNewCampaign'.default.bTicked = true;
	class'CoopNewCampaign'.static.Reset();    // the next new campaign screen opens
	class'CoopNewCampaign'.static.Confirmed();
	Expect(!class'CoopNewCampaign'.static.TakeHostRequest(true), "a box ticked on an earlier screen carried over");
	class'CoopNewCampaign'.static.Reset();
}
