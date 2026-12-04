//---------------------------------------------------------------------------------------
//  FILE:    UIScreenListener_CoopOwnerButton.uc
//  PURPOSE: Armory soldier screen (UIArmory_MainMenu): the owner row, "Owner: Ann", the last row of the menu list
//           (CoopOwnerRow). The host changes the owner with Left and Right or a click, and each change gives the soldier
//           to the next or previous player slot of the campaign, then to nobody, then to the host again
//           (CoopHostActions.GiveSoldier, one ordinary frame). Guests see who owns the soldier but cannot change it.
//           Only once the campaign has a co-op object.
//           The screen's PopulateData clears the list on every focus and soldier change and then signals the focus again
//           (UIArmory.CycleToSoldier, UIArmory_MainMenu.OnReceiveFocus), so the row is added at the start and at each
//           focus. CoopOwnerHook stands between the list and the screen once per list, for the row's click and
//           description.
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

// The player in Slot for an HTML label (Squad Select's Player button, the Barracks tag): the slot's tag and short name,
// "HOST Sam" or "P2 Sam" (players may share a name), or "nobody". The Armory's row says the name alone
// (CoopOwnerRow.OwnerText).
static function string SlotName(int Slot)
{
	if (Slot == class'CoopOwnership'.const.NO_OWNER)
	{
		return "nobody";
	}
	return class'CoopChat'.static.Escape(class'CoopUnitFlag'.static.OwnerLabel(Slot) @ class'CoopRoster'.static.ShortName(Slot));
}

defaultproperties
{
	ScreenClass = class'UIArmory_MainMenu';
}
