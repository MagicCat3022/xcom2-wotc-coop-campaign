//---------------------------------------------------------------------------------------
//  FILE:    UIScreenListener_CoopLineupOwner.uc
//  PURPOSE: The game's after-action line-up (UIAfterAction, the host's): each soldier's player on a tab over its card
//           (CoopLineupOwner). The screen fills its cards in InitScreen and again at each focus (UpdateData), so the
//           tabs follow at the screen's init and at each focus. Only once the campaign has a co-op object. A guest's
//           line-up (CoopAfterActionView) draws its own tabs: a listener does not fire for a subclass.
//---------------------------------------------------------------------------------------
class UIScreenListener_CoopLineupOwner extends UIScreenListener;

event OnInit(UIScreen Screen)
{
	class'CoopLineupOwner'.static.ShowAll(UIAfterAction(Screen));
}

event OnReceiveFocus(UIScreen Screen)
{
	class'CoopLineupOwner'.static.ShowAll(UIAfterAction(Screen));
}

defaultproperties
{
	ScreenClass = class'UIAfterAction';
}
