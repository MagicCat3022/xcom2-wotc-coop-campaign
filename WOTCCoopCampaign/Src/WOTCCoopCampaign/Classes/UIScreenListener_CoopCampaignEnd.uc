//---------------------------------------------------------------------------------------
//  FILE:    UIScreenListener_CoopCampaignEnd.uc
//  PURPOSE: The end of the campaign on a guest. After the final mission the host's Avenger opens the end-game
//           stats (XGGeoscape: bXComFullGameVictory -> UIYouWin), whose close opens the credits, whose Back
//           button ends the game. A guest enters the Avenger by the loaded-save path (CoopHeadquartersGame), which
//           skips that branch; a campaign lost on the Geoscape (the doom timer: PlayerLossAction) reaches a guest
//           as a merged frame, whose 'XComLoss' event runs only on the host. So the guest's Avenger checks the
//           campaign's end flags every second and opens the same screen once one is set. Campaign over also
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
	if (UIFacilityGrid(Screen) != none && class'CoopRoster'.static.GuestSide() && class'CoopRole'.static.CoopActive())
	{
		// a timer, not a call: a screen pushed from inside another screen's OnInit can end up under it
		Screen.SetTimer(1.0f, true, nameof(CheckCampaignEnd), self);
	}
}

function CheckCampaignEnd()
{
	local XComGameState_HeadquartersXCom XComHQ;
	local XComHQPresentationLayer HQPres;

	HQPres = `HQPRES;
	if (!CampaignOver() || HQPres == none)
	{
		return;
	}
	HQPres.ScreenStack.GetFirstInstanceOf(class'UIFacilityGrid').ClearTimer(nameof(CheckCampaignEnd), self);
	if (HQPres.ScreenStack.GetFirstInstanceOf(class'UIEndGameStats') != none)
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
