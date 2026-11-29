//---------------------------------------------------------------------------------------
//  FILE:    CoopMapItemAnim3D.uc
//  PURPOSE: Replaces UIStrategyMapItemAnim3D (ModClassOverrides), the animated mesh of a map item on the Geoscape.
//           A click on a scan site's mesh waits for the baton on the player without it (CoopEditGate.HoldSiteClick).
//---------------------------------------------------------------------------------------
class CoopMapItemAnim3D extends UIStrategyMapItemAnim3D;

function bool OnMouseEvent(int cmd, int Actionmask, optional Vector MouseWorldOrigin, optional Vector MouseWorldDirection, optional Vector HitLocation)
{
	if (class'CoopEditGate'.static.HoldSiteClick(MapItem, cmd))
	{
		return true;
	}
	return super.OnMouseEvent(cmd, Actionmask, MouseWorldOrigin, MouseWorldDirection, HitLocation);
}
