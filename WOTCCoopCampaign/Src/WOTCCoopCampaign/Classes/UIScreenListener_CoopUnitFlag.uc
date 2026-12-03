//---------------------------------------------------------------------------------------
//  FILE:    UIScreenListener_CoopUnitFlag.uc
//  PURPOSE: The owner tags on the unit flags of a mission (CoopUnitFlag). The flag manager (UIUnitFlagManager) is a
//           screen of the mission's HUD; this listener hears it once, when it opens, and checks its flags once a
//           second from then on: the manager makes its flags later, one for each unit that enters the mission, and
//           no listener hears of a new flag or of a flag's update. The timer belongs to the manager screen and ends
//           with it at the map change.
//---------------------------------------------------------------------------------------
class UIScreenListener_CoopUnitFlag extends UIScreenListener;

event OnInit(UIScreen Screen)
{
	Screen.SetTimer(1.0f, true, nameof(TagFlags), self);
	TagFlags();
}

function TagFlags()
{
	local XComPresentationLayer Pres;

	Pres = `PRES;
	if (Pres != none)
	{
		class'CoopUnitFlag'.static.TagAll(Pres.m_kUnitFlagManager);
	}
}

defaultproperties
{
	ScreenClass = class'UIUnitFlagManager';
}
