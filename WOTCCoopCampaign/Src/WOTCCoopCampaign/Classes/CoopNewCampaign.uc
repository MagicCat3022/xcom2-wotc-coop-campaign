//---------------------------------------------------------------------------------------
//  FILE:    CoopNewCampaign.uc
//  PURPOSE: A campaign that starts as a co-op one: the "Co-op campaign" box on the game's new campaign screen
//           (UIShellDifficulty; CoopNewCampaignRow adds it, UIScreenListener_CoopNewCampaign places it) and what
//           the choice does afterwards.
//             bTicked: the box is ticked on the screen that is open now.
//             bHostOnArrival: the player confirmed the screen with the box ticked. The Avenger's host button takes
//               this once, on the first Avenger the HUD shows (CoopHostButton.Refresh), and hosts as a click on
//               "Host co-op" does. That is after the Gatecrasher mission, or after the tutorial. The class default
//               carries it over the map loads in between.
//           A new campaign screen and the main menu clear both, so a ticked box that was never confirmed, or a
//           tutorial left for the main menu, cannot turn a later campaign into a co-op one.
//---------------------------------------------------------------------------------------
class CoopNewCampaign extends Object config(CoopCampaign);

var config bool bTicked;           // config only so the default may be written
var config bool bHostOnArrival;

static function Reset()
{
	default.bTicked = false;
	default.bHostOnArrival = false;
}

// The player confirmed the new campaign screen: a ticked box makes this campaign a co-op one.
static function Confirmed()
{
	if (default.bTicked)
	{
		default.bHostOnArrival = true;
		`log("new campaign: started with the co-op box ticked, it hosts on the first Avenger",, 'CoopNewCampaign');
	}
}

// The host button asks each second. bShowing: the Avenger HUD shows (no alert or movie over it). True once.
static function bool TakeHostRequest(bool bShowing)
{
	if (!default.bHostOnArrival || !bShowing)
	{
		return false;
	}
	default.bHostOnArrival = false;
	return true;
}
