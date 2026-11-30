//---------------------------------------------------------------------------------------
//  FILE:    CoopFollowBar.uc
//  PURPOSE: While this player follows another one (CoopFollow), the bar at the top of the Avenger: "Watching <name>",
//           what that player has open when no screen here mirrors it, and the "Stop following" and "Take control"
//           buttons. Hidden otherwise. Its timer drives both sides of follow mode (CoopFollow.HolderTick,
//           FollowerTick).
//           A child of CoopHUDScreen on the Avenger's map (CoopAvengerFeedPanel spawns it). That screen is not on
//           the screen stack, so the follower's input lock leaves the bar alone; while following, the screen also
//           draws above every other one, so the mirrored screens cannot cover the buttons.
//---------------------------------------------------------------------------------------
class CoopFollowBar extends UIPanel;

const BAR_W = 760;
const BAR_H = 44;
const BAR_Y = 130;           // below the Avenger's resource bar, above the HUD's toasts
const BUTTON_W = 180;
const TICK_SECONDS = 0.1;

var UIBGBox BG;
var UIText Label;
var UIButton StopButton;
var UIButton TakeButton;
var string LabelShown;
var bool bOnTop;             // CoopHUDScreen is among the movie's highest-depth screens

simulated function CoopFollowBar InitFollowBar()
{
	InitPanel('CoopFollowBar');
	AnchorTopCenter();
	SetPosition(-BAR_W / 2, BAR_Y);
	BG = Spawn(class'UIBGBox', self);
	BG.InitBG('CoopFollowBarBG', 0, 0, BAR_W, BAR_H, eUIState_Normal);
	Label = Spawn(class'UIText', self);
	Label.InitText('CoopFollowBarText', "");
	Label.SetPosition(12, 10);
	Label.SetWidth(BAR_W - 2 * BUTTON_W - 36);
	StopButton = Spawn(class'UIButton', self);
	StopButton.InitButton('CoopFollowStop', "Stop following", OnStopClicked);
	StopButton.SetPosition(BAR_W - 2 * BUTTON_W - 12, 7);
	TakeButton = Spawn(class'UIButton', self);
	TakeButton.InitButton('CoopFollowTake', "Take control", OnTakeClicked);
	TakeButton.SetPosition(BAR_W - BUTTON_W - 6, 7);
	Hide();
	class'CoopFollow'.static.MapLoaded();
	SetTimer(TICK_SECONDS, true, nameof(BarTick));
	return self;
}

static function CoopFollowBar Find()
{
	local CoopFollowBar Bar;

	foreach class'WorldInfo'.static.GetWorldInfo().AllActors(class'CoopFollowBar', Bar)
	{
		return Bar;
	}
	return none;
}

simulated function BarTick()
{
	class'CoopFollow'.static.HolderTick(WorldInfo.RealTimeSeconds);
	class'CoopFollow'.static.FollowerTick();
	Refresh();
}

simulated function Refresh()
{
	local string Text;

	if (!class'CoopFollow'.static.IsFollowing())
	{
		if (bOnTop)
		{
			bOnTop = false;
			Movie.RemoveHighestDepthScreen(Screen);
		}
		if (bIsVisible)
		{
			Hide();
		}
		return;
	}
	if (!bOnTop)
	{
		bOnTop = true;
		Movie.InsertHighestDepthScreen(Screen);
	}
	Text = "Watching" @ class'CoopRoster'.static.DisplayName(class'CoopFollow'.default.FollowSlot);
	if (class'CoopFollow'.default.LatestUnmirrored != "")
	{
		Text $= " - " $ class'CoopFollow'.default.LatestUnmirrored;
	}
	if (Text != LabelShown)
	{
		LabelShown = Text;
		Label.SetHTMLText("<font size='18' color='#FFFFFF'>" $ Text $ "</font>");
	}
	if (!bIsVisible)
	{
		Show();
	}
}

simulated function OnStopClicked(UIButton Button)
{
	class'CoopFollow'.static.StopFollowing("stop following");
	Refresh();
}

simulated function OnTakeClicked(UIButton Button)
{
	class'CoopFollow'.static.TakeControl();
	Refresh();
}
