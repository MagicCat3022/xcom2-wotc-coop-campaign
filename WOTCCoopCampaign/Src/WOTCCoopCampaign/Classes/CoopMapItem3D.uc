//---------------------------------------------------------------------------------------
//  FILE:    CoopMapItem3D.uc
//  PURPOSE: Replaces UIStrategyMapItem3D (ModClassOverrides), the mesh of a map item on the Geoscape (points of
//           interest, regions...). A click on a scan site's mesh waits for the baton on the player without it
//           (CoopEditGate.HoldSiteClick).
//---------------------------------------------------------------------------------------
class CoopMapItem3D extends UIStrategyMapItem3D;

function bool OnMouseEvent(int cmd, int Actionmask, optional Vector MouseWorldOrigin, optional Vector MouseWorldDirection, optional Vector HitLocation)
{
	if (class'CoopEditGate'.static.HoldSiteClick(MapItem, cmd))
	{
		return true;
	}
	return super.OnMouseEvent(cmd, Actionmask, MouseWorldOrigin, MouseWorldDirection, HitLocation);
}
