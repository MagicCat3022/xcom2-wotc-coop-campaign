//---------------------------------------------------------------------------------------
//  FILE:    CoopMapItemResistanceHQ.uc
//  PURPOSE: Replaces UIStrategyMapItem_ResistanceHQ (ModClassOverrides), a faction's haven on the Geoscape. Without
//           the baton the controller's A button on it waits for the baton (CoopEditGate.HoldPress).
//---------------------------------------------------------------------------------------
class CoopMapItemResistanceHQ extends UIStrategyMapItem_ResistanceHQ;

simulated function bool OnUnrealCommand(int cmd, int arg)
{
	return class'CoopEditGate'.static.HoldPress(self, cmd, arg) || super.OnUnrealCommand(cmd, arg);
}
