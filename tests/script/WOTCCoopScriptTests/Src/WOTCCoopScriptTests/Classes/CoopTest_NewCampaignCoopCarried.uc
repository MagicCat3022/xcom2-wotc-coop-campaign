// A new campaign whose "Co-op campaign" box was ticked when the player confirmed the screen hosts once, on the first
// Avenger the HUD shows: not while an alert or a movie covers the HUD, and not a second time.
// Break: CoopNewCampaign.Confirmed ignores the box, TakeHostRequest ignores whether the HUD shows, or it leaves the
// request armed after it answered true.
class CoopTest_NewCampaignCoopCarried extends CoopScriptTest;

function Run()
{
	class'CoopNewCampaign'.static.Reset();
	class'CoopNewCampaign'.default.bTicked = true;
	class'CoopNewCampaign'.static.Confirmed();
	Expect(!class'CoopNewCampaign'.static.TakeHostRequest(false), "hosted while a screen covered the Avenger HUD");
	Expect(class'CoopNewCampaign'.static.TakeHostRequest(true), "did not host on the first Avenger HUD that shows");
	Expect(!class'CoopNewCampaign'.static.TakeHostRequest(true), "hosted a second time");
	class'CoopNewCampaign'.static.Reset();
}
