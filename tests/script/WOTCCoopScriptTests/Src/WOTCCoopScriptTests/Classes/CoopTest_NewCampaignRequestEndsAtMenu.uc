// A co-op request that was never taken (the tutorial left for the main menu) is gone once the main menu opens: a
// save the player loads from there does not host by itself.
// Break: CoopNewCampaign.Reset leaves bHostOnArrival set (the main menu calls it, UIScreenListener_CoopNewCampaign).
class CoopTest_NewCampaignRequestEndsAtMenu extends CoopScriptTest;

function Run()
{
	class'CoopNewCampaign'.static.Reset();
	class'CoopNewCampaign'.default.bTicked = true;
	class'CoopNewCampaign'.static.Confirmed();
	class'CoopNewCampaign'.static.Reset();
	Expect(!class'CoopNewCampaign'.static.TakeHostRequest(true), "a request outlived the main menu");
}
