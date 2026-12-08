//---------------------------------------------------------------------------------------
//  FILE:    UIScreenListener_CoopNative.uc
//  PURPOSE: Each map's first screen asks the native DLL for its status and events (CoopNative.AtMap, once per map load).
//---------------------------------------------------------------------------------------
class UIScreenListener_CoopNative extends UIScreenListener;

event OnInit(UIScreen Screen)
{
	class'CoopNative'.static.AtMap();
}

defaultproperties
{
	ScreenClass = none;
}
