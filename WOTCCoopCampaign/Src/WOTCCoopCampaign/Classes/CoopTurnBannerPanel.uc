//---------------------------------------------------------------------------------------
//  FILE:    CoopTurnBannerPanel.uc
//  PURPOSE: The turn banner of a mission, on CoopHUDScreen ("YOUR TURN" / "ANN'S TURN", CoopTurnBanner), which is the
//           game's own turn overlay bar (UITurnOverlay: its XCom turn bar, with its sound, for this player's turn, its
//           other-player bar for another's) shown for BANNER_SECONDS. The column starts below the base game's SQUAD
//           CONCEALED label (UITacticalHUD, UI y 125-153). CoopHUDScreen loads after the tactical screens, so the
//           column draws over the world's objective markers. The turn stays on the game's second turn counter
//           (CoopTurnCounter) while it lasts, and the wait box docks under that counter, not here. What the player
//           whose turn it is does shows on the map and in the game's notices (CoopPresenceView), not in this column.
//---------------------------------------------------------------------------------------
class CoopTurnBannerPanel extends UIPanel;

const BANNER_Y = 160;
const BANNER_SECONDS = 3.0;

var string BannerShown;
var int BannerSlot;          // the player whose turn the banner shows
var bool bBannerOwn;         // the banner is on the game's XCom turn bar (this player's turn), else on its other-player bar

simulated function CoopTurnBannerPanel InitBanner()
{
	InitPanel('CoopTurnBanner');
	AnchorTopCenter();
	SetPosition(0, BANNER_Y);
	class'CoopTurnBanner'.static.ShowPending(self);
	return self;
}

// Shows Text on the game's turn overlay for a few seconds: its XCom turn bar for bOwn, else its other-player bar.
simulated function ShowText(string Text, bool bOwn)
{
	if (BannerShown != "")
	{
		class'CoopTurnBanner'.static.OverlayOut(bBannerOwn);
	}
	if (!class'CoopTurnBanner'.static.OverlayIn(Text, bOwn))
	{
		`log("turn banner: the game's turn overlay is not up",, 'CoopBanner');
		return;
	}
	BannerShown = Text;
	bBannerOwn = bOwn;
	ClearTimer(nameof(HideBanner));
	SetTimer(BANNER_SECONDS, false, nameof(HideBanner));
}

simulated function HideBanner()
{
	if (BannerShown != "")
	{
		`log("turn banner hidden",, 'CoopBanner');
		class'CoopTurnBanner'.static.OverlayOut(bBannerOwn);
	}
	BannerShown = "";
}

// What the column shows now, "<banner> (player <slot>)" ("" while none shows), for the test harness (@waitbanner).
// While another player's turn lasts, its banner part stays, as it stays on the turn counter.
static function string Shown(Actor AnyActor)
{
	local CoopTurnBannerPanel Panel;

	foreach AnyActor.AllActors(class'CoopTurnBannerPanel', Panel)
	{
		return Panel.BannerShown != "" ? Panel.BannerShown $ " (player " $ Panel.BannerSlot $ ")" : class'CoopTurnCounter'.static.OtherTurn();
	}
	return "";
}
