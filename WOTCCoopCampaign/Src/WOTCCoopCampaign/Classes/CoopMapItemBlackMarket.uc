//---------------------------------------------------------------------------------------
//  FILE:    CoopMapItemBlackMarket.uc
//  PURPOSE: Replaces UIStrategyMapItem_BlackMarket (ModClassOverrides), the Black Market on the Geoscape. Without
//           the baton the controller's A button on it waits for the baton (CoopEditGate.HoldPress).
//---------------------------------------------------------------------------------------
class CoopMapItemBlackMarket extends UIStrategyMapItem_BlackMarket;

simulated function bool OnUnrealCommand(int cmd, int arg)
{
	return class'CoopEditGate'.static.HoldPress(self, cmd, arg) || super.OnUnrealCommand(cmd, arg);
}
