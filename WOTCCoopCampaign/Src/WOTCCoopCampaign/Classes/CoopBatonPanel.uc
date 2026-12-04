//---------------------------------------------------------------------------------------
//  FILE:    CoopBatonPanel.uc
//  PURPOSE: The co-op bar on the Avenger HUD (top right, under the resource bar): the baton's holder (control of the
//           Avenger), then the buttons, from the left: the one that asks for control ("Take control" on the host,
//           whose request is forced), "Follow <name>" while another player holds control and this player looks around
//           the Avenger, "Players (n)" for the player panel, which docks flush under the bar (CoopPlayersPanel), and Chat.
//           The bar is at least as wide as that panel and keeps the buttons at its right end. It hides while this
//           player follows another one: the follow bar (CoopFollowBar) has its own control and Chat buttons then.
//           Added to UIAvengerHUD by CoopEditGate; polls CoopSession twice a second, refreshes at once when the baton
//           changes hands, a request is answered or a screen opens (RefreshAll, CoopHUDScreen.ScreensChanged), and
//           stays hidden while no partner is connected.
//---------------------------------------------------------------------------------------
class CoopBatonPanel extends UIPanel;

var UIBGBox BG;
var UIText Label;
var UIButton AskButton, FollowButton, PlayersButton, ChatButton;
var int FollowSlotShown;       // the player the Follow button names

var localized string m_strYou;
var localized string m_strYouAsked;
var localized string m_strPartner;
var localized string m_strArriving;
var localized string m_strPartnerBusy;
var localized string m_strAsk;
var localized string m_strAsked;
var localized string m_strTake;
var localized string m_strTaking;
var localized string m_strChat;
var localized string m_strAnother;

const PanelHeight = 40;
const PanelY = 62;
// from the screen's right edge: left of the comm link's portrait (Central, UI x 1777-1908 at 1920 wide, y 22-262);
// the Host address button and the player panel keep the same edge
const EdgeGap = 165;
const MinWidth = 500;    // the player panel's width (CoopPlayersPanel.PANEL_W): the bar is never narrower
const Pad = 10;
const Gap = 8;
const ButtonY = 7;

simulated function CoopBatonPanel InitBatonPanel()
{
	InitPanel('CoopBatonPanel');
	AnchorTopRight();

	BG = Spawn(class'UIBGBox', self);
	BG.InitBG('CoopBatonBG', 0, 0, 200, PanelHeight);
	Label = Spawn(class'UIText', self);
	Label.InitText('CoopBatonLabel');
	Label.OnTextSizeRealized = Layout;    // InitText keeps a delegate only with a first text
	Label.SetPosition(Pad, 6);
	AskButton = Spawn(class'UIButton', self);
	AskButton.InitButton('CoopBatonAsk', m_strAsk, OnAskClicked);
	AskButton.OnSizeRealized = Layout;
	FollowButton = Spawn(class'UIButton', self);
	FollowButton.InitButton('CoopFollowButton', "", OnFollowClicked);
	FollowButton.OnSizeRealized = Layout;
	FollowButton.Hide();
	FollowSlotShown = -1;
	PlayersButton = Spawn(class'UIButton', self);
	PlayersButton.InitButton('CoopPlayersButton', "", OnPlayersClicked);
	PlayersButton.OnSizeRealized = Layout;
	PlayersButton.Hide();
	ChatButton = Spawn(class'UIButton', self);
	ChatButton.InitButton('CoopChatButton', m_strChat, OnChatClicked);
	ChatButton.OnSizeRealized = Layout;

	Refresh();
	SetTimer(0.5f, true, nameof(Refresh));
	return self;
}

// The name of the player who holds control, for the texts that name them.
static function string HolderName()
{
	local int Slot;

	Slot = class'CoopActivity'.static.ControlSlot();
	return Slot >= 0 ? class'CoopRoster'.static.DisplayName(Slot) : default.m_strAnother;
}

// The box's text for this machine's baton state.
static function string ControlText()
{
	local int Asker;

	if (class'CoopSession'.default.bHasBaton)
	{
		if (!class'CoopSession'.default.bGrantRequested)
		{
			return default.m_strYou;
		}
		Asker = class'CoopSession'.default.RequestFromSlot;
		return Repl(default.m_strYouAsked, "%NAME", Asker >= 0 ? class'CoopRoster'.static.DisplayName(Asker) : default.m_strAnother);
	}
	if (class'CoopSession'.default.bGrantPending)
	{
		return Repl(default.m_strArriving, "%NAME", HolderName());
	}
	if (class'CoopSession'.default.bRequestQueued)
	{
		return Repl(default.m_strPartnerBusy, "%NAME", HolderName());
	}
	return Repl(default.m_strPartner, "%NAME", HolderName());
}

// Another player holds control and has not answered a request yet: a request can go out.
static function bool CanAsk()
{
	return !class'CoopSession'.default.bHasBaton && !class'CoopSession'.default.bGrantPending
		&& !class'CoopSession'.default.bRequestQueued;
}

// The ask button shows while a request can go out and this player follows nobody: a follower's game screens take no
// clicks (CoopFollow.Lock), so the follow bar has the button then.
static function bool AskShown()
{
	return CanAsk() && !class'CoopFollow'.static.IsFollowing();
}

// The ask button's label: the host takes control, a guest asks for it.
static function string AskText()
{
	if (class'CoopRole'.static.IsHost())
	{
		return class'CoopSession'.default.bRequestSent ? default.m_strTaking : default.m_strTake;
	}
	return class'CoopSession'.default.bRequestSent ? default.m_strAsked : default.m_strAsk;
}

// The Follow button shows while another player holds control and this player looks around the Avenger: the top
// screen is the room grid or the Avenger HUD, no screen of its own.
static function bool FollowShown(UIScreenStack Stack)
{
	local UIScreen Top;

	Top = class'CoopHUDScreen'.static.PanelScreen(Stack);
	return Top != none && (Top.IsA('UIFacilityGrid') || Top.IsA('UIAvengerHUD')) && class'CoopFollow'.static.FollowableSlot() >= 0
		&& !class'CoopFollow'.static.IsFollowing();
}

simulated function Refresh()
{
	local string Text, PlayersText;
	local bool bAsk, bFollow, bPlayers, bChanged;
	local int Holder;

	if (!class'CoopSession'.static.IsConnected())
	{
		Hide();
		return;
	}
	class'CoopChat'.static.Init();
	// before the visibility check: a request lost while the box is hidden still times out
	class'CoopSession'.static.CheckRequestTimeout();
	if (HiddenOver(Movie.Pres.ScreenStack) || class'CoopFollow'.static.IsFollowing())
	{
		Hide();
		return;
	}
	Show();
	Text = ControlText();
	bAsk = AskShown();
	bFollow = FollowShown(Movie.Pres.ScreenStack);
	PlayersText = class'CoopPlayersPanel'.static.BarPlayersText(self);
	bPlayers = PlayersText != "";
	if (bAsk)
	{
		AskButton.SetText(AskText());
		AskButton.SetDisabled(class'CoopSession'.default.bRequestSent);
	}
	Holder = class'CoopFollow'.static.FollowableSlot();
	if (bFollow && Holder != FollowSlotShown)
	{
		FollowSlotShown = Holder;
		FollowButton.SetText("Follow" @ class'CoopRoster'.static.ShortName(Holder));
	}
	if (bPlayers && PlayersText != PlayersButton.Text)
	{
		PlayersButton.SetText(PlayersText);
	}
	bChanged = bAsk != AskButton.bIsVisible || bFollow != FollowButton.bIsVisible || bPlayers != PlayersButton.bIsVisible
		|| !ChatButton.bIsVisible;
	if (bChanged)
	{
		AskButton.SetVisible(bAsk);
		FollowButton.SetVisible(bFollow);
		PlayersButton.SetVisible(bPlayers);
		ChatButton.Show();
		Layout();
	}
	if (Text != Label.Text)
	{
		Label.SetText(Text);
		`log("control box:" @ Text $ (bAsk ? " [" $ AskButton.Text $ "]" : ""),, 'CoopCampaign');
	}
}

// Over the pause menu and under the loading overlay the box hides, so its buttons cannot be clicked there.
static function bool HiddenOver(UIScreenStack Stack)
{
	return class'CoopMissionLoading'.default.bActive || UIPauseMenu(class'CoopMissionLoading'.static.TopScreen(Stack)) != none;
}

// Every Control box shows the baton's state at once, and every player panel's rows who has control. CoopSession calls
// this when the state changes; the poll alone changes them up to half a second after the toast "You have control" and
// after the holder's prompt closes.
static function RefreshAll()
{
	local CoopBatonPanel Panel;

	foreach class'WorldInfo'.static.GetWorldInfo().AllActors(class'CoopBatonPanel', Panel)
	{
		Panel.Refresh();
	}
	class'CoopPlayersPanel'.static.ControlChanged();
}

// The UI y under the co-op widget on the Avenger: the bar, and under it the player panel while that docks there. The
// Host address button stands under it (CoopHostButton).
static function int BottomY(Actor AnyActor)
{
	return class'CoopPlayersPanel'.static.DockY() + class'CoopPlayersPanel'.static.DockedHeight(AnyActor);
}

// The text at the left end, the buttons that show at the right end: control, Follow, Players, Chat.
simulated function Layout()
{
	local float X, Width;

	Width = Pad + (Label.TextSizeRealized ? Label.Width : 0.0) + Pad;
	Width += ButtonWidth(AskButton) + ButtonWidth(FollowButton) + ButtonWidth(PlayersButton) + ButtonWidth(ChatButton);
	Width = BarWidth(Width);
	X = Width - Pad;
	PlaceFromRight(ChatButton, X);
	PlaceFromRight(PlayersButton, X);
	PlaceFromRight(FollowButton, X);
	PlaceFromRight(AskButton, X);
	BG.SetSize(Width, PanelHeight);
	SetPosition(-Width - EdgeGap, PanelY);
}

// The bar is as wide as its text and buttons need, and at least as wide as the player panel under it.
static function float BarWidth(float Content)
{
	return Max(Content, MinWidth);
}

simulated function float ButtonWidth(UIButton Button)
{
	return Button.bIsVisible ? Gap + Button.Width : 0.0;
}

// A visible button's right end stands at X; X moves to where the next button's right end goes.
simulated function PlaceFromRight(UIButton Button, out float X)
{
	if (Button.bIsVisible)
	{
		X -= Button.Width;
		Button.SetPosition(X, ButtonY);
		X -= Gap;
	}
}

simulated function OnAskClicked(UIButton Button)
{
	class'CoopSession'.static.RequestBaton();
	Refresh();
}

simulated function OnFollowClicked(UIButton Button)
{
	class'CoopFollow'.static.Start(FollowSlotShown);
}

simulated function OnPlayersClicked(UIButton Button)
{
	class'CoopPlayersPanel'.static.TogglePlayers(self);
}

simulated function OnChatClicked(UIButton Button)
{
	class'CoopChat'.static.Open();
}

// The panel of the current HUD, for the test harness.
static function CoopBatonPanel Find(Actor AnyActor)
{
	local CoopBatonPanel Panel;

	foreach AnyActor.AllActors(class'CoopBatonPanel', Panel)
	{
		return Panel;
	}
	return none;
}
