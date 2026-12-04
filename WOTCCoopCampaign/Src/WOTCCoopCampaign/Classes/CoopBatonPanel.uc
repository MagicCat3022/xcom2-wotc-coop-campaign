//---------------------------------------------------------------------------------------
//  FILE:    CoopBatonPanel.uc
//  PURPOSE: What the co-op tag and panel on the Avenger say of the baton (control of the Avenger), and where they stand:
//           the holder's name, the tag's control text, the labels of the action that asks for control ("Take control" on
//           the host, whose request is forced), whether that action and "Follow <name>" apply, and the UI y under the
//           widget (the host button stands there). The tag and the panel are CoopPlayersPanel's. A plain Object; the state
//           lives in CoopSession.
//---------------------------------------------------------------------------------------
class CoopBatonPanel extends Object;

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

const PanelY = 62;       // the tag's top on the Avenger, under the resource bar
// from the screen's right edge: the tag, the panel and the host button end level with the resource bar (UI x about 1910,
// under INCOME). The comm link's portrait (Central, UI x 1777-1908, y 22-262) may be under them while a voice line plays.
const EdgeGap = 10;

// The name of the player who holds control, for the texts that name them.
static function string HolderName()
{
	local int Slot;

	Slot = class'CoopActivity'.static.ControlSlot();
	return Slot >= 0 ? class'CoopRoster'.static.DisplayName(Slot) : default.m_strAnother;
}

// The tag's text for this machine's baton state.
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

// The ask action shows while a request can go out and this player follows nobody: a follower's game screens take no
// clicks (CoopFollow.Lock), so the follow bar has the button then.
static function bool AskShown()
{
	return CanAsk() && !class'CoopFollow'.static.IsFollowing();
}

// The ask action's label: the host takes control, a guest asks for it.
static function string AskText()
{
	if (class'CoopRole'.static.IsHost())
	{
		return class'CoopSession'.default.bRequestSent ? default.m_strTaking : default.m_strTake;
	}
	return class'CoopSession'.default.bRequestSent ? default.m_strAsked : default.m_strAsk;
}

// The Follow action shows while another player holds control and this player looks around the Avenger: the top
// screen is the room grid or the Avenger HUD, no screen of its own.
static function bool FollowShown(UIScreenStack Stack)
{
	local UIScreen Top;

	Top = class'CoopHUDScreen'.static.PanelScreen(Stack);
	return Top != none && (Top.IsA('UIFacilityGrid') || Top.IsA('UIAvengerHUD')) && class'CoopFollow'.static.FollowableSlot() >= 0
		&& !class'CoopFollow'.static.IsFollowing();
}

// Every tag and panel shows the baton's state at once. CoopSession calls this when the state changes; the poll alone
// changes them up to half a second after the toast "You have control" and after the holder's prompt closes.
static function RefreshAll()
{
	class'CoopPlayersPanel'.static.ControlChanged();
}

// The UI y under the co-op widget: the tag, and under it the panel while that is open. The host button stands under it
// (CoopHostButton).
static function int BottomY(Actor AnyActor)
{
	return class'CoopPlayersPanel'.static.WidgetBottomY(AnyActor);
}
