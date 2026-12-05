// A new campaign whose "Co-op campaign" box was ticked when the player confirmed the screen hosts once, at the first
// moment it is playable (the first mission's first unit actions, or the first Avenger HUD of a campaign that skips
// the mission): not before, and not a second time on the Avenger once the mission took the request.
// Break: CoopNewCampaign.Confirmed ignores the box, TakeHostRequest answers before the campaign is playable, or it
// leaves the request armed after it answered true.
class CoopTest_NewCampaignCoopCarried extends CoopScriptTest;

function Run()
{
	class'CoopNewCampaign'.static.Reset();
	class'CoopNewCampaign'.default.bTicked = true;
	class'CoopNewCampaign'.static.Confirmed();
	Expect(!class'CoopNewCampaign'.static.TakeHostRequest(false), "hosted before the campaign was playable");
	Expect(class'CoopNewCampaign'.static.TakeHostRequest(true), "did not host at the first playable moment");
	Expect(!class'CoopNewCampaign'.static.TakeHostRequest(true), "hosted a second time, on the Avenger after the first mission");
	class'CoopNewCampaign'.static.Reset();
}
