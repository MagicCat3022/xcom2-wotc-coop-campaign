//---------------------------------------------------------------------------------------
//  FILE:    CoopScanButton.uc
//  PURPOSE: Replaces UIScanButton (ModClassOverrides), the pin of a scan site on the Geoscape: points of interest,
//           regions, havens, the Black Market and supply drops. A click on the pin picks the site as the Avenger's
//           destination; without the baton the pick waits for it (CoopEditGate.HoldGeoAction). The pin's Scan
//           button reaches CoopStrategyRuleset, which holds the scan.
//---------------------------------------------------------------------------------------
class CoopScanButton extends UIScanButton;

simulated function ClickButtonDefault()
{
	local UIStrategyMapItem MapItem;

	MapItem = UIStrategyMapItem(Owner);
	if (MapItem != none && class'CoopEditGate'.static.HoldGeoAction('Select', MapItem.GeoscapeEntityRef.ObjectID))
	{
		return;
	}
	super.ClickButtonDefault();
}
