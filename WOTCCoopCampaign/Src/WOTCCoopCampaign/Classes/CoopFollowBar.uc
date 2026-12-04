//---------------------------------------------------------------------------------------
//  FILE:    CoopFollowBar.uc
//  PURPOSE: While this player follows another one (CoopFollow), the thin bar on the top edge of the Avenger: "Watching
//           <name>", what that player has open when no screen here mirrors it, the "Stop following" button and the
//           control button (the one CoopPlayersPanel's ask row has). H opens the chat, as everywhere. The co-op tag and
//           panel hide while this bar shows. The bar is as wide as its text and buttons, between the Avenger's
//           objectives on the left and its resource bar on the right; the name is the short one (CoopRoster.ShortName).
//           Hidden otherwise. Its timer drives both sides of follow mode (CoopFollow.HolderTick, FollowerTick).
//           A child of CoopHUDScreen on the Avenger's map. That screen is not on the screen stack, so the follower's
//           input lock leaves the bar alone; while following, the screen also draws above every other one, so the
//           mirrored screens cannot cover the buttons.
//---------------------------------------------------------------------------------------
class CoopFollowBar extends UIPanel;

const BAR_H = 32;
const BAR_Y = 0;             // on the top edge
const PAD = 12;
const GAP = 8;
const BUTTON_H = 26;         // UIButton's height
const CENTER_SHIFT = 50;     // the free stretch of the top edge is between the objectives (to x 450) and the resource bar (from x 1365)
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
	BG = Spawn(class'UIBGBox', self);
	BG.InitBG('CoopFollowBarBG', 0, 0, 2 * PAD, BAR_H, eUIState_Normal);
	Label = Spawn(class'UIText', self);
	Label.InitText('CoopFollowBarText');
	Label.OnTextSizeRealized = Layout;    // InitText keeps a delegate only with a first text
	Label.SetPosition(PAD, 4);
	StopButton = Spawn(class'UIButton', self);
	StopButton.InitButton('CoopFollowStop', "Stop following", OnStopClicked);
	StopButton.OnSizeRealized = Layout;
	TakeButton = Spawn(class'UIButton', self);
	TakeButton.InitButton('CoopFollowTake', class'CoopBatonPanel'.static.AskText(), OnTakeClicked);
	TakeButton.OnSizeRealized = Layout;
	Layout();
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
	local bool bTake;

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
	Text = "Watching" @ class'CoopRoster'.static.ShortName(class'CoopFollow'.default.FollowSlot);
	if (class'CoopFollow'.default.LatestUnmirrored != "")
	{
		Text $= " - " $ class'CoopFollow'.default.LatestUnmirrored;
	}
	if (Text != LabelShown)
	{
		// the text's new size lays the bar out again (Layout)
		LabelShown = Text;
		Label.SetHTMLText("<font size='18' color='#FFFFFF'>" $ Text $ "</font>");
	}
	bTake = class'CoopBatonPanel'.static.CanAsk();
	if (bTake)
	{
		TakeButton.SetText(class'CoopBatonPanel'.static.AskText());
		TakeButton.SetDisabled(class'CoopSession'.default.bRequestSent);
	}
	if (bTake != TakeButton.bIsVisible)
	{
		TakeButton.SetVisible(bTake);
		Layout();
	}
	if (!bIsVisible)
	{
		Show();
	}
}

// The text, then Stop following and the control button when it shows; the bar ends after the last one and stays
// centred (a little left of the screen's middle, CENTER_SHIFT), text and buttons in the middle of its height.
simulated function Layout()
{
	local float Edge, ButtonY;

	ButtonY = (BAR_H - BUTTON_H) / 2;
	if (Label.TextSizeRealized)
	{
		Label.SetPosition(PAD, (BAR_H - Label.Height) / 2);
	}
	Edge = PAD + (Label.TextSizeRealized ? Label.Width : 0.0) + GAP;
	StopButton.SetPosition(Edge, ButtonY);
	Edge += StopButton.Width;
	if (TakeButton.bIsVisible)
	{
		Edge += GAP;
		TakeButton.SetPosition(Edge, ButtonY);
		Edge += TakeButton.Width;
	}
	Edge += PAD;
	BG.SetSize(Edge, BAR_H);
	SetPosition(-Edge / 2 - CENTER_SHIFT, BAR_Y);
}

// "fits" while the text and the buttons sit inside the box, one after another; else what sticks out. For the shots
// (CoopContentTests.LogDrawnControls).
simulated function string FitText()
{
	if (!Label.TextSizeRealized)
	{
		return "the text has no size yet";
	}
	if (Label.Y + Label.Height > BG.Height)
	{
		return "the text is" @ int(Label.Height) @ "high and ends below the box (" $ int(BG.Height) $ ")";
	}
	if (Label.X + Label.Width > StopButton.X)
	{
		return "the text ends at" @ int(Label.X + Label.Width) $ ", Stop following starts at" @ int(StopButton.X);
	}
	if (StopButton.X + StopButton.Width > BG.Width)
	{
		return "Stop following ends at" @ int(StopButton.X + StopButton.Width) $ ", the box at" @ int(BG.Width);
	}
	if (TakeButton.bIsVisible && TakeButton.X + TakeButton.Width > BG.Width)
	{
		return "the control button ends at" @ int(TakeButton.X + TakeButton.Width) $ ", the box at" @ int(BG.Width);
	}
	return "fits";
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
