//---------------------------------------------------------------------------------------
//  FILE:    CoopOwnerRow.uc
//  PURPOSE: The owner row of the Armory's menu (UIArmory_MainMenu.List), the last row under Dismiss: "Owner: Ann".
//           The host changes who plays the soldier in a mission with Left and Right (the arrow keys, the pad's D-pad
//           and left stick: UIList hands a key the list does not use to the selected row, so the row reads them
//           itself) or with a click (CoopOwnerHook.OnClicked). Left goes back and Right goes on through the host, each
//           player, nobody and the host again (CoopHostActions.GiveSoldier, one ordinary frame). A guest sees the owner
//           and cannot change it: the row is dimmed.
//           Enter and the pad's A never reach the row: UIArmory.OnUnrealCommand calls OnAccept first, which acts only
//           on the game's own rows. The row's description says which keys change the owner.
//           The screen's PopulateData clears the list on every focus and soldier change, so the row is added again each
//           time (UIScreenListener_CoopOwnerButton); it is found by class, since other mods add rows too.
//---------------------------------------------------------------------------------------
class CoopOwnerRow extends UIListItemString;

const ROW_NAME = 'CoopOwnerRow';

// The row's text for the owner Slot: "Owner: Ann", "Owner: nobody". The name is the short one, in Flash HTML.
static function string OwnerText(int Slot)
{
	if (Slot == class'CoopOwnership'.const.NO_OWNER)
	{
		return "Owner: nobody";
	}
	return "Owner:" @ class'CoopChat'.static.Escape(class'CoopRoster'.static.ShortName(Slot));
}

// The description box's text while the row is selected.
static function string Describe(bool bHost)
{
	if (bHost)
	{
		return "Who plays this soldier in a mission. Press Left or Right, or click, to give the soldier to another player.";
	}
	return "Who plays this soldier in a mission. Only the host can change it.";
}

// Host -> Player 2 -> ... -> last player -> nobody -> Host.
static function int NextOwner(int Current, int PlayerCount)
{
	if (Current == class'CoopOwnership'.const.NO_OWNER)
	{
		return class'XComGameState_CoopCampaign'.const.SLOT_HOST;
	}
	return (Current + 1 < PlayerCount) ? Current + 1 : class'CoopOwnership'.const.NO_OWNER;
}

// The way back: Host -> nobody -> last player -> ... -> Player 2 -> Host.
static function int PrevOwner(int Current, int PlayerCount)
{
	if (Current == class'CoopOwnership'.const.NO_OWNER)
	{
		return Max(PlayerCount, 1) - 1;
	}
	return (Current > class'XComGameState_CoopCampaign'.const.SLOT_HOST) ? Current - 1 : class'CoopOwnership'.const.NO_OWNER;
}

// The row of the Armory's list, or none.
static function CoopOwnerRow Find(UIList List)
{
	local CoopOwnerRow Row;
	local int i;

	for (i = 0; List != none && i < List.GetItemCount(); i++)
	{
		Row = CoopOwnerRow(List.GetItem(i));
		if (Row != none)
		{
			return Row;
		}
	}
	return none;
}

// Makes sure the Armory's list ends with the row: adds it when the list was rebuilt, then writes the soldier's owner.
static function CoopOwnerRow Ensure(UIArmory_MainMenu Armory)
{
	local CoopOwnerRow Row;

	if (Armory == none || Armory.List == none)
	{
		return none;
	}
	Row = Find(Armory.List);
	if (Row == none)
	{
		Row = Armory.Spawn(class'CoopOwnerRow', Armory.List.ItemContainer);
		Row.InitPanel(ROW_NAME);
	}
	Row.Refresh();
	return Row;
}

// The owner of the Armory's soldier, in the row's text; dimmed for a guest.
simulated function Refresh()
{
	local UIArmory Armory;

	Armory = UIArmory(Screen);
	if (Armory == none || Armory.GetUnit() == none)
	{
		return;
	}
	SetText(OwnerText(class'CoopOwnership'.static.OwnerOf(Armory.GetUnit())));
	SetDisabled(!class'CoopRole'.static.IsHost());
}

// Gives the soldier to the next (Dir 1) or the previous (Dir -1) owner. True: the row took the key, also when a guest's
// press changed nothing.
simulated function bool Change(int Dir)
{
	local UIArmory Armory;
	local XComGameState_CoopCampaign Coop;
	local XComGameState_Unit Unit;
	local int From, To;

	Armory = UIArmory(Screen);
	Coop = class'XComGameState_CoopCampaign'.static.Get();
	Unit = (Armory != none) ? Armory.GetUnit() : none;
	if (Unit == none || Coop == none)
	{
		return false;
	}
	if (!class'CoopRole'.static.IsHost())
	{
		Movie.Pres.PlayUISound(eSUISound_MenuClickNegative);
		return true;
	}
	From = class'CoopOwnership'.static.OwnerOf(Unit);
	To = Dir > 0 ? NextOwner(From, Coop.PlayerCount) : PrevOwner(From, Coop.PlayerCount);
	if (class'CoopHostActions'.static.GiveSoldier(Unit.ObjectID, To))
	{
		`log("armory owner row: soldier" @ Unit.ObjectID @ "from player" @ From @ "to player" @ To,, 'CoopHost');
		Refresh();
	}
	return true;
}

simulated function bool OnUnrealCommand(int cmd, int arg)
{
	if (!CheckInputIsReleaseOrDirectionRepeat(cmd, arg))
	{
		return false;
	}
	switch (cmd)
	{
	case class'UIUtilities_Input'.const.FXS_ARROW_LEFT:
	case class'UIUtilities_Input'.const.FXS_DPAD_LEFT:
	case class'UIUtilities_Input'.const.FXS_VIRTUAL_LSTICK_LEFT:
		return Change(-1);
	case class'UIUtilities_Input'.const.FXS_ARROW_RIGHT:
	case class'UIUtilities_Input'.const.FXS_DPAD_RIGHT:
	case class'UIUtilities_Input'.const.FXS_VIRTUAL_LSTICK_RIGHT:
		return Change(1);
	}
	return super.OnUnrealCommand(cmd, arg);
}
