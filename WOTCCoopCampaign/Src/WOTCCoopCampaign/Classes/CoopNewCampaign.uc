//---------------------------------------------------------------------------------------
//  FILE:    CoopNewCampaign.uc
//  PURPOSE: A campaign that starts as a co-op one: the "Co-op campaign" box on the game's new campaign screen
//           (UIShellDifficulty; CoopNewCampaignRow adds it, UIScreenListener_CoopNewCampaign places it) and what
//           the choice does afterwards.
//             bTicked: the box is ticked on the screen that is open now.
//             bHostPending: the player confirmed the screen with the box ticked and no co-op session started yet.
//               The campaign hosts at the first moment it is playable, once (TakeHostRequest): in the first mission,
//               Gatecrasher or the tutorial, at its first unit actions (CoopTacticalRuleset, CoopLink.HostFirstMission),
//               or, for a campaign that skips that mission, on the first Avenger the HUD shows (CoopHostButton.Refresh).
//               The class default carries it over the map loads in between. A Restart Mission of that first mission
//               drops the co-op object it made, so the restart asks again (HostAgainAfterRestart).
//           A new campaign screen and the main menu clear both, so a ticked box that was never confirmed, or a
//           tutorial left for the main menu, cannot turn a later campaign into a co-op one.
//---------------------------------------------------------------------------------------
class CoopNewCampaign extends Object config(CoopCampaign);

var config bool bTicked;           // config only so the default may be written
var config bool bHostPending;

static function Reset()
{
	default.bTicked = false;
	default.bHostPending = false;
}

// The player confirmed the new campaign screen: a ticked box makes this campaign a co-op one.
static function Confirmed()
{
	if (default.bTicked)
	{
		default.bHostPending = true;
		`log("new campaign: started with the co-op box ticked, it hosts in the first mission",, 'CoopNewCampaign');
	}
}

// CoopLink.HostCloseForRestart: the mission restarts from a start state without the campaign's co-op object (it became a
// co-op one in this mission). The rebuilt mission's first unit actions make it a co-op one again.
static function HostAgainAfterRestart()
{
	default.bHostPending = true;
	`log("new campaign: Restart Mission drops the co-op object of the first mission: it hosts again at the rebuilt mission's first unit actions",, 'CoopNewCampaign');
}

// A mission's first unit actions, and the Avenger host button each second, ask. bPlayable: the mission's turn has begun,
// or the Avenger HUD shows (no alert or movie over it). True once.
static function bool TakeHostRequest(bool bPlayable)
{
	if (!default.bHostPending || !bPlayable)
	{
		return false;
	}
	default.bHostPending = false;
	return true;
}
