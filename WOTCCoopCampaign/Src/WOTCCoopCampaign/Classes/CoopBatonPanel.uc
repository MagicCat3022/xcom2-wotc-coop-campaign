//---------------------------------------------------------------------------------------
//  FILE:    CoopBatonPanel.uc
//  PURPOSE: The Control box on the Avenger HUD (top right, under the resource bar): who holds the co-op baton
//           (control of the Avenger), the button that asks for it ("Take control" on the host, whose request is
//           forced) and the Chat button. While this player follows another one, both buttons hide: the follow bar
//           (CoopFollowBar) has its own. The box is as wide as its text and buttons.
//           Added to UIAvengerHUD by CoopEditGate; polls CoopSession twice a second, refreshes at once when the baton
//           changes hands or a request is answered (RefreshAll), and stays hidden while no partner is connected.
//---------------------------------------------------------------------------------------
class CoopBatonPanel extends UIPanel;

var UIBGBox BG;
var UIText Label;
var UIButton AskButton, ChatButton;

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

simulated function Refresh()
{
	local string Text;
	local bool bButton, bChat;

	if (!class'CoopSession'.static.IsConnected())
	{
		Hide();
		return;
	}
	class'CoopChat'.static.Init();
	// before the visibility check: a request lost while the box is hidden still times out
	class'CoopSession'.static.CheckRequestTimeout();
	if (HiddenOver(Movie.Pres.ScreenStack))
	{
		Hide();
		return;
	}
	Show();
	Text = ControlText();
	bButton = AskShown();
	// a follower's Chat button sits on the follow bar
	bChat = !class'CoopFollow'.static.IsFollowing();
	if (bButton)
	{
		AskButton.SetText(AskText());
		AskButton.SetDisabled(class'CoopSession'.default.bRequestSent);
	}
	if (bButton != AskButton.bIsVisible || bChat != ChatButton.bIsVisible)
	{
		AskButton.SetVisible(bButton);
		ChatButton.SetVisible(bChat);
		Layout();
	}
	if (Text != Label.Text)
	{
		Label.SetText(Text);
		`log("control box:" @ Text $ (bButton ? " [" $ AskButton.Text $ "]" : ""),, 'CoopCampaign');
	}
}

// Over the pause menu and under the loading overlay the box hides, so its buttons cannot be clicked there.
static function bool HiddenOver(UIScreenStack Stack)
{
	return class'CoopMissionLoading'.default.bActive || UIPauseMenu(class'CoopMissionLoading'.static.TopScreen(Stack)) != none;
}

// Every Control box shows the baton's state at once. CoopSession calls this when the state changes: the poll alone
// changed the box up to half a second after the toast "You have control" and after the holder's prompt had closed
// (run 20261201-112735-test_clips_control: "baton=mine" at 61.59, "control box: Control: you" at 62.05).
static function RefreshAll()
{
	local CoopBatonPanel Panel;

	foreach class'WorldInfo'.static.GetWorldInfo().AllActors(class'CoopBatonPanel', Panel)
	{
		Panel.Refresh();
	}
}

// Text, then the ask button and Chat when they show; the box ends after the last one.
simulated function Layout()
{
	local float X;

	X = Pad + (Label.TextSizeRealized ? Label.Width : 0.0);
	if (AskButton.bIsVisible)
	{
		X += Gap;
		AskButton.SetPosition(X, ButtonY);
		X += AskButton.Width;
	}
	if (ChatButton.bIsVisible)
	{
		X += Gap;
		ChatButton.SetPosition(X, ButtonY);
		X += ChatButton.Width;
	}
	X += Pad;
	BG.SetSize(X, PanelHeight);
	SetPosition(-X - EdgeGap, PanelY);
}

simulated function OnAskClicked(UIButton Button)
{
	class'CoopSession'.static.RequestBaton();
	Refresh();
}

simulated function OnChatClicked(UIButton Button)
{
	class'CoopChat'.static.OpenInput();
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
