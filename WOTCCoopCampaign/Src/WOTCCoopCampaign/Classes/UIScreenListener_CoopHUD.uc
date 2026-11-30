//---------------------------------------------------------------------------------------
//  FILE:    UIScreenListener_CoopHUD.uc
//  PURPOSE: Adds the co-op HUD layer (CoopHUDScreen) on each map once a co-op session is on, and on each screen
//           event lets it hide or show its panels over the new top screen (CoopHUDScreen.ScreensChanged).
//---------------------------------------------------------------------------------------
class UIScreenListener_CoopHUD extends UIScreenListener;

event OnInit(UIScreen Screen)
{
	if (class'CoopHUDScreen'.default.bHideDebugRedScreens)
	{
		`XENGINE.TemporarilyDisableRedscreens();
	}
	if (CoopHUDScreen(Screen) == none && class'CoopRole'.static.CoopActive())
	{
		class'CoopHUDScreen'.static.Ensure();
	}
	class'CoopHUDScreen'.static.ScreensChanged(Screen);
}

event OnReceiveFocus(UIScreen Screen)
{
	class'CoopHUDScreen'.static.ScreensChanged(Screen);
}

event OnLoseFocus(UIScreen Screen)
{
	class'CoopHUDScreen'.static.ScreensChanged(Screen);
}

event OnRemoved(UIScreen Screen)
{
	class'CoopHUDScreen'.static.ScreensChanged(Screen);
}

defaultproperties
{
	ScreenClass = none;
}
