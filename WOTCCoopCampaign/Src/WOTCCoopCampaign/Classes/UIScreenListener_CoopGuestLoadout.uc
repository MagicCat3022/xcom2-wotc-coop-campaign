//---------------------------------------------------------------------------------------
//  FILE:    UIScreenListener_CoopGuestLoadout.uc
//  PURPOSE: The loadout screen above a guest's own Squad Select (CoopGuestSquadSelect) has no strip button: the game's
//           three "make available" buttons (items, weapons, gear) strip the soldiers of the whole squad, other players' too, and
//           the guest's game submits no frame there (CoopSquadEdit). The screen's help buttons are made again with the
//           Back button alone, and its three triggers do nothing (the screen's own flags for a strip already done). The screen
//           makes its help buttons itself at each focus and selection, so it is told to leave them (bUseNavHelp).
//           Only while the guest's Squad Select is open: a loadout the guest opens with control lent (CoopSquadLend) is
//           the game's own.
//---------------------------------------------------------------------------------------
class UIScreenListener_CoopGuestLoadout extends UIScreenListener;

event OnInit(UIScreen Screen)
{
	Trim(UIArmory_Loadout(Screen));
}

static function Trim(UIArmory_Loadout Loadout)
{
	if (Loadout == none || Loadout.NavHelp == none || !class'CoopSquadEdit'.static.Relaying())
	{
		return;
	}
	Loadout.bItemsStripped = true;
	Loadout.bWeaponsStripped = true;
	Loadout.bGearStripped = true;
	Loadout.bUseNavHelp = false;
	Loadout.NavHelp.ClearButtonHelp();
	Loadout.NavHelp.AddBackButton(Loadout.OnCancel);
	Loadout.NavHelp.AddSelectNavHelp();
	Loadout.NavHelp.Show();
	`log("guest loadout: strip buttons hidden",, 'CoopSquad');
}

defaultproperties
{
	ScreenClass = class'UIArmory_Loadout';
}
