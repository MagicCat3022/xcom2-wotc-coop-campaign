//---------------------------------------------------------------------------------------
//  FILE:    CoopHostButton.uc
//  PURPOSE: The Avenger HUD's host button (UIScreenListener_CoopMenu, not for a guest). "Host co-op" hosts for
//           direct IP and opens the hosting dialog (CoopHostScreen). Once this game hosts, the button reads
//           "Host address" and opens the dialog again. It checks the server each second, since a load or a
//           mission's return opens the server without a click.
//---------------------------------------------------------------------------------------
class CoopHostButton extends UIButton;

const BUTTON_Y = 110;    // under the Control box (CoopBatonPanel, UI y 62-102)

simulated function CoopHostButton InitHostButton()
{
	InitButton('CoopHostButton', Label(), OnHostClicked);
	AnchorTopRight();
	OnSizeRealized = PlaceButton;
	SetY(BUTTON_Y);
	SetTimer(1.0, true, nameof(Refresh));
	return self;
}

// The button's right end lines up with the Control box's, left of the comm link's portrait.
simulated function PlaceButton()
{
	SetX(-Width - class'CoopBatonPanel'.const.EdgeGap);
}

// A server is open, starting, or reopening after a mission.
static function bool Hosting()
{
	return class'CoopMenu'.static.IsHosting() || class'CoopSteamJoin'.default.bStarting
		|| class'CoopLink'.default.bReopenAfterReturn;
}

static function string Label()
{
	return Hosting() ? "Host address" : "Host co-op";
}

simulated function Refresh()
{
	if (Text != Label())
	{
		SetText(Label());
	}
}

simulated function OnHostClicked(UIButton Button)
{
	if (!Hosting())
	{
		class'CoopMenu'.static.HostFromAvenger();
	}
	Refresh();
	if (Hosting())
	{
		class'CoopMenu'.static.OpenHostScreen();
	}
}
