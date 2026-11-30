//---------------------------------------------------------------------------------------
//  FILE:    CoopFollowBar.uc
//  PURPOSE: While this player follows another one (CoopFollow), the bar at the top of the Avenger: "Watching <name>",
//           what that player has open when no screen here mirrors it, the "Stop following" button, the control
//           button (CoopBatonPanel's ask button, which hides while following) and the Chat button. The box is as
//           wide as its text and buttons; a name longer than MAX_NAME_CHARS ends in "...". Hidden otherwise. Its
//           timer drives both sides of follow mode (CoopFollow.HolderTick, FollowerTick).
//           A child of CoopHUDScreen on the Avenger's map (CoopAvengerFeedPanel spawns it). That screen is not on
//           the screen stack, so the follower's input lock leaves the bar alone; while following, the screen also
//           draws above every other one, so the mirrored screens cannot cover the buttons.
//---------------------------------------------------------------------------------------
class CoopFollowBar extends UIPanel;

const BAR_H = 44;
const BAR_Y = 130;           // below the Avenger's resource bar, above the HUD's toasts
const PAD = 12;
const GAP = 8;
const TEXT_Y = 10;
const BUTTON_Y = 7;
const MAX_NAME_CHARS = 24;
const TICK_SECONDS = 0.1;

var UIBGBox BG;
var UIText Label;
var UIButton StopButton;
var UIButton TakeButton;
var UIButton ChatButton;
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
	Label.SetPosition(PAD, TEXT_Y);
	StopButton = Spawn(class'UIButton', self);
	StopButton.InitButton('CoopFollowStop', "Stop following", OnStopClicked);
	StopButton.OnSizeRealized = Layout;
	TakeButton = Spawn(class'UIButton', self);
	TakeButton.InitButton('CoopFollowTake', class'CoopBatonPanel'.static.AskText(), OnTakeClicked);
	TakeButton.OnSizeRealized = Layout;
	ChatButton = Spawn(class'UIButton', self);
	ChatButton.InitButton('CoopFollowChat', class'CoopBatonPanel'.default.m_strChat, OnChatClicked);
	ChatButton.OnSizeRealized = Layout;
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
	Text = "Watching" @ ShortName(class'CoopRoster'.static.DisplayName(class'CoopFollow'.default.FollowSlot));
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

static function string ShortName(string PlayerName)
{
	return Len(PlayerName) > MAX_NAME_CHARS ? Left(PlayerName, MAX_NAME_CHARS - 3) $ "..." : PlayerName;
}

// The text, then Stop following, the control button when it shows and Chat; the box ends after the last one and
// stays centred.
simulated function Layout()
{
	local float Edge;

	Edge = PAD + (Label.TextSizeRealized ? Label.Width : 0.0) + GAP;
	StopButton.SetPosition(Edge, BUTTON_Y);
	Edge += StopButton.Width;
	if (TakeButton.bIsVisible)
	{
		Edge += GAP;
		TakeButton.SetPosition(Edge, BUTTON_Y);
		Edge += TakeButton.Width;
	}
	Edge += GAP;
	ChatButton.SetPosition(Edge, BUTTON_Y);
	Edge += ChatButton.Width + PAD;
	BG.SetSize(Edge, BAR_H);
	SetPosition(-Edge / 2, BAR_Y);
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
	if (ChatButton.X + ChatButton.Width > BG.Width)
	{
		return "Chat ends at" @ int(ChatButton.X + ChatButton.Width) $ ", the box at" @ int(BG.Width);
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

simulated function OnChatClicked(UIButton Button)
{
	class'CoopChat'.static.OpenInput();
}
