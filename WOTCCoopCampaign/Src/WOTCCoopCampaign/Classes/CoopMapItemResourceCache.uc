//---------------------------------------------------------------------------------------
//  FILE:    CoopMapItemResourceCache.uc
//  PURPOSE: Replaces UIStrategyMapItem_ResourceCache (ModClassOverrides), the supply drop on the Geoscape. Without
//           the baton the controller's A button on it waits for the baton (CoopEditGate.HoldPress).
//---------------------------------------------------------------------------------------
class CoopMapItemResourceCache extends UIStrategyMapItem_ResourceCache;

simulated function bool OnUnrealCommand(int cmd, int arg)
{
	return class'CoopEditGate'.static.HoldPress(self, cmd, arg) || super.OnUnrealCommand(cmd, arg);
}
