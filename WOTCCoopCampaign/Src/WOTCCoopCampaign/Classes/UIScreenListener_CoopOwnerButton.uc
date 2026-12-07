//---------------------------------------------------------------------------------------
//  FILE:    UIScreenListener_CoopOwnerButton.uc
//  PURPOSE: Armory soldier screen (UIArmory_MainMenu): the owner row, OWNER "< ANN >", the last row of the menu list
//           (CoopOwnerRow). The host changes the owner with Left and Right or a click on an arrow, and each change gives the soldier
//           to the next or previous player slot of the campaign, then to nobody, then to the host again
//           (CoopHostActions.GiveSoldier, one ordinary frame). Guests see who owns the soldier but cannot change it.
//           Only once the campaign has a co-op object.
//           The screen's PopulateData clears the list on every focus and soldier change and then signals the focus again
//           (UIArmory.CycleToSoldier, UIArmory_MainMenu.OnReceiveFocus), so the row is added at the start and at each
//           focus. CoopOwnerHook stands between the list and the screen once per list, for the row's description.
//           A listener is its class's default object, which outlives every map: a hook holds an Armory list and the
//           screen's delegates, so the hooks are dropped when the map unloads (ForgetWorld), or the map is never
//           collected (for example when a guest's Avenger opens again from the host's campaign with its Armory up).
//---------------------------------------------------------------------------------------
class UIScreenListener_CoopOwnerButton extends UIScreenListener;

var array<CoopOwnerHook> Hooks;    // one per Armory list; the lists of closed screens read as none

event OnInit(UIScreen Screen)
{
	AddRow(Screen);
}

event OnReceiveFocus(UIScreen Screen)
{
	AddRow(Screen);
}

function AddRow(UIScreen Screen)
{
	local UIArmory_MainMenu Armory;
	local int i;
	local bool bHooked;

	Armory = UIArmory_MainMenu(Screen);
	if (!class'CoopRole'.static.CoopActive() || Armory == none || Armory.List == none)
	{
		return;
	}
	for (i = Hooks.Length - 1; i >= 0; i--)
	{
		if (Hooks[i] == none || Hooks[i].List == none)
		{
			Hooks.Remove(i, 1);
		}
		else if (Hooks[i].List == Armory.List)
		{
			bHooked = true;
		}
	}
	if (!bHooked)
	{
		Hooks.AddItem(class'CoopOwnerHook'.static.Install(Armory));
	}
	class'CoopOwnerRow'.static.Ensure(Armory);
}

// CoopWorldCleanup: the map unloads. Returns how many hooks of its lists this listener held.
function int ForgetWorld()
{
	local int Held;

	Held = Hooks.Length;
	Hooks.Length = 0;
	return Held;
}

defaultproperties
{
	ScreenClass = class'UIArmory_MainMenu';
}
