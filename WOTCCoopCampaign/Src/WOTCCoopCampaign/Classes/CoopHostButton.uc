//---------------------------------------------------------------------------------------
//  FILE:    CoopHostButton.uc
//  PURPOSE: The Avenger HUD's host button (UIScreenListener_CoopMenu, not for a guest). "Host co-op" hosts for
//           direct IP and opens the hosting dialog (CoopHostScreen). It shows only while this game does not host: once it
//           hosts, the co-op panel's "Host address" row opens the dialog again (CoopPlayersPanel). It checks the server
//           each second, since a load or a mission's return opens the server without a click. It stands where the co-op
//           tag stands, or under it (CoopBatonPanel.BottomY), and hides over every screen the tag hides over.
//           A campaign started with the new campaign screen's co-op box hosts in its first mission (CoopLink.HostFirstMission);
//           when that did not happen, this button clicks itself, once, on the first Avenger the HUD shows (CoopNewCampaign).
//---------------------------------------------------------------------------------------
class CoopHostButton extends UIButton;

const GAP = 8;    // under the co-op widget (CoopBatonPanel.BottomY)

simulated function CoopHostButton InitHostButton()
{
	InitButton('CoopHostButton', "Host co-op", OnHostClicked);
	AnchorTopRight();
	OnSizeRealized = PlaceButton;
	SetY(ButtonY(self));
	SetTimer(1.0, true, nameof(Refresh));
	return self;
}

// The button's right end lines up with the tag's, left of the comm link's portrait.
simulated function PlaceButton()
{
	SetX(-Width - class'CoopBatonPanel'.const.EdgeGap);
}

// The UI y of the button's top: the tag's while none shows, else under the widget.
static function int ButtonY(Actor AnyActor)
{
	local int Bottom;

	Bottom = class'CoopBatonPanel'.static.BottomY(AnyActor);
	return Bottom < 0 ? class'CoopBatonPanel'.const.PanelY : Bottom + GAP;
}

// A server is open, starting, or reopening after a mission.
static function bool Hosting()
{
	return class'CoopMenu'.static.IsHosting() || class'CoopSteamJoin'.default.bStarting
		|| class'CoopLink'.default.bReopenAfterReturn;
}

simulated function Refresh()
{
	local bool bShowing;

	bShowing = class'CoopHUDScreen'.static.PanelScreen(Movie.Pres.ScreenStack) != none;
	SetVisible(!Hosting() && bShowing);
	if (Y != ButtonY(self))
	{
		SetY(ButtonY(self));
	}
	// a campaign started with the new campaign screen's co-op box that skipped the first mission hosts here, as a click does
	if (class'CoopNewCampaign'.static.TakeHostRequest(bShowing))
	{
		`log("new campaign: the co-op box was ticked, hosting by itself",, 'CoopNewCampaign');
		OnHostClicked(self);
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
