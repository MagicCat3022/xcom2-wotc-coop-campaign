//---------------------------------------------------------------------------------------
//  FILE:    CoopMissionIcon.uc
//  PURPOSE: Replaces UIStrategyMap_MissionIcon (ModClassOverrides), an icon in the mission bar at the bottom of the
//           Geoscape. A scan site's icon picks the site as the Avenger's destination; without the baton the pick
//           waits for it (CoopEditGate.HoldGeoAction). A mission's icon opens its mission screen, which
//           CoopEditGate gates.
//---------------------------------------------------------------------------------------
class CoopMissionIcon extends UIStrategyMap_MissionIcon;

simulated function SetScanSite(XComGameState_ScanningSite Scanner)
{
	super.SetScanSite(Scanner);
	OnClickedDelegate = SelectScanSite;
}

simulated function SelectScanSite()
{
	if (!class'CoopEditGate'.static.HoldGeoAction('Select', ScanSite.ObjectID))
	{
		ScanSite.AttemptSelectionCheckInterruption();
	}
}
