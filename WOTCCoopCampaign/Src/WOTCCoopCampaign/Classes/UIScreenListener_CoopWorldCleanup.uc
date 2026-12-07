//---------------------------------------------------------------------------------------
//  FILE:    UIScreenListener_CoopWorldCleanup.uc
//  PURPOSE: Every map gets its CoopWorldCleanup at its first screen: a map change destroys the old one with its map.
//---------------------------------------------------------------------------------------
class UIScreenListener_CoopWorldCleanup extends UIScreenListener;

event OnInit(UIScreen Screen)
{
	class'CoopWorldCleanup'.static.Ensure();
}

defaultproperties
{
	ScreenClass = none;
}
