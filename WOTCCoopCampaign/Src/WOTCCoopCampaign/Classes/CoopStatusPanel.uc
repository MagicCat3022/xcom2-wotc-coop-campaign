//---------------------------------------------------------------------------------------
//  FILE:    CoopStatusPanel.uc
//  PURPOSE: One line of co-op status (CoopMenu.StatusText) on the main menu and the Avenger,
//           refreshed every second; empty when there is nothing to say.
//---------------------------------------------------------------------------------------
class CoopStatusPanel extends UIPanel;

var UIText Line;
var string Shown;

simulated function CoopStatusPanel InitStatus()
{
	InitPanel('CoopStatusPanel');
	Line = Spawn(class'UIText', self);
	Line.InitText('CoopStatusText', "");
	Line.SetWidth(700);
	Refresh();
	SetTimer(1.0f, true, nameof(Refresh));
	return self;
}

function Refresh()
{
	local string S;

	S = ShownText(Screen);
	if (S != Shown)
	{
		Shown = S;
		Line.SetText(S);
		`log("status:" @ (S == "" ? "(none)" : S),, 'CoopMenu');
	}
}

// The line on Shown. On the Avenger the co-op player panel (CoopPlayersPanel) says it all; under the loading overlay
// (CoopLoadingScreen) the overlay does, and the line would show dimmed through it over the main menu's buttons.
static function string ShownText(UIScreen On)
{
	return (UIAvengerHUD(On) != none || class'CoopMissionLoading'.default.bActive) ? ""
		: class'CoopMenu'.static.StatusText();
}
