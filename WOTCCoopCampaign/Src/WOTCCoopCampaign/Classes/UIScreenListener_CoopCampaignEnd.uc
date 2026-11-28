//---------------------------------------------------------------------------------------
//  FILE:    UIScreenListener_CoopCampaignEnd.uc
//  PURPOSE: The end of the campaign on a guest. After the final mission the host's Avenger opens the end-game
//           stats (XGGeoscape: bXComFullGameVictory -> UIYouWin), whose close opens the credits, whose Back
//           button ends the game. A guest enters the Avenger by the loaded-save path (CoopHeadquartersGame), which
//           skips that branch, so it opens the same screen here once the Avenger is up. Campaign over also
//           means the host's departure after its credits is expected: CoopLink then neither reconnects nor
//           leaves the guest's end screens (CampaignOver).
//---------------------------------------------------------------------------------------
class UIScreenListener_CoopCampaignEnd extends UIScreenListener;

// True once either side has won the campaign in this copy's history.
static function bool CampaignOver()
{
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_HeadquartersAlien AlienHQ;

	XComHQ = XComGameState_HeadquartersXCom(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersXCom', true));
	AlienHQ = XComGameState_HeadquartersAlien(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersAlien', true));
	return (XComHQ != none && XComHQ.bXComFullGameVictory) || (AlienHQ != none && AlienHQ.bAlienFullGameVictory);
}

event OnInit(UIScreen Screen)
{
	if (UIFacilityGrid(Screen) != none && class'CoopRoster'.static.GuestSide() && class'CoopRole'.static.CoopActive()
		&& CampaignOver())
	{
		// a screen pushed from inside another screen's OnInit can end up under it
		Screen.SetTimer(0.5f, false, nameof(OpenEndScreens), self);
	}
}

function OpenEndScreens()
{
	local XComGameState_HeadquartersXCom XComHQ;
	local XComHQPresentationLayer HQPres;

	HQPres = `HQPRES;
	if (HQPres == none || HQPres.ScreenStack.GetFirstInstanceOf(class'UIEndGameStats') != none)
	{
		return;
	}
	XComHQ = XComGameState_HeadquartersXCom(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersXCom'));
	`log("guest: the campaign is over (xcomVictory=" $ class'CoopHarness'.static.BoolStr(XComHQ.bXComFullGameVictory)
		$ "): opening the end-game stats as the host's Avenger does",, 'CoopCampaign');
	// The host also enters the Geoscape and submits the XComVictory frame; both reached this copy with the
	// campaign, and a mirror submits no frames of its own.
	if (XComHQ.bXComFullGameVictory)
	{
		HQPres.UIYouWin();
	}
	else
	{
		HQPres.UIYouLose();
	}
}

defaultproperties
{
	ScreenClass = none;
}
