//---------------------------------------------------------------------------------------
//  FILE:    CoopMapItemRegion.uc
//  PURPOSE: Replaces UIStrategyMapItem_Region (ModClassOverrides), a region on the Geoscape. A click on the region's
//           label picks the region as the Avenger's destination when the region has a contact or relay scan to run
//           and the Avenger is in another region (XComGameState_WorldRegion.CanInteract, DisplaySelectionPrompt);
//           without the baton that click waits for it (CoopEditGate.HoldSiteClick). So do the controller's A button
//           on the region (CoopEditGate.HoldPress) and a click on its Make Contact button: the button makes a
//           'MakingContact' frame before the contact alert opens (XComHQPresentationLayer.UIMakeContact), and the
//           alert's confirm pays and flies the Avenger there.
//---------------------------------------------------------------------------------------
class CoopMapItemRegion extends UIStrategyMapItem_Region;

simulated function OnBGMouseEvent(UIPanel Control, int Cmd)
{
	local XComGameState_WorldRegion Region;

	Region = GetRegion();
	if (Region != none && Region.CanBeScanned() && `XCOMHQ.Region.ObjectID != Region.ObjectID
		&& class'CoopEditGate'.static.HoldSiteClick(self, Cmd))
	{
		return;
	}
	super.OnBGMouseEvent(Control, Cmd);
}

simulated function bool OnUnrealCommand(int cmd, int arg)
{
	return class'CoopEditGate'.static.HoldPress(self, cmd, arg) || super.OnUnrealCommand(cmd, arg);
}

function OnContactClicked(UIButton Button)
{
	if (class'CoopEditGate'.static.HoldGeoAction('Contact', GeoscapeEntityRef.ObjectID))
	{
		return;
	}
	super.OnContactClicked(Button);
}
