//---------------------------------------------------------------------------------------
//  FILE:    CoopGuestSlotItem.uc
//  PURPOSE: One soldier's slot in a guest's own Squad Select (CoopGuestSquadSelect). The game's slot with the buttons the
//           guest cannot use turned off the way the game turns them off (the tutorial's Edit and Remove): Edit, Remove and
//           Promote of every soldier, and the weapon and utility buttons of every soldier that is not the guest's own,
//           which read in the disabled colour. A click on one plays the game's refusal sound. The Promote button is
//           missing: the game draws it for a soldier that can promote and takes no notice of the disabled flags.
//           The guest's soldier whose loadout change waits for the host (CoopSquadEdit) shows "CHANGE PENDING" in warning
//           yellow in the line under the primary weapon's name, in place of "PRIMARY WEAPON", until the host's batch with
//           the change arrives; one the host refuses reads "REFUSED" there for a few seconds. The card's status line is left to the soldier's own state: it sits over the Edit and
//           Remove bars. An empty slot reads "Select unit" in the disabled colour: only the host picks the squad.
//---------------------------------------------------------------------------------------
class CoopGuestSlotItem extends UISquadSelect_ListItem;

const PENDING_LABEL = "CHANGE PENDING";
const REFUSED_LABEL = "REFUSED";

var bool bOwn;        // the soldier is this player's
var bool bPending;    // this soldier's loadout change is on its way to the host
var bool bRefused;    // the host refused this soldier's last change: the mark stays a few seconds (CoopGuestSquadSelect.PollPending)

// The soldier of the slot decides what the card allows: the game's own arguments for Edit, Remove and the loadout are
// replaced.
simulated function UpdateData(optional int Index = -1, optional bool bDisableEdit, optional bool bDisableDismiss, optional bool bDisableLoadout, optional array<EInventorySlot> CannotEditSlotsList)
{
	local XComGameState_Unit Unit;

	SlotIndex = Index != -1 ? Index : SlotIndex;
	Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(GetUnitRef().ObjectID));
	bOwn = Unit != none && class'CoopOwnership'.static.OwnerOf(Unit) == class'CoopRole'.static.LocalSlot();
	bPending = bOwn && class'CoopGuestSquadSelect'.static.PendingSoldier() == Unit.ObjectID;
	bRefused = bOwn && CoopGuestSquadSelect(Screen) != none && CoopGuestSquadSelect(Screen).RefusedShown == Unit.ObjectID;
	super.UpdateData(Index, true, true, bDisableLoadout || !bOwn, CannotEditSlotsList);
}

// The card without a Promote label: the game's button is missing then; with the pending mark in the weapon's line
simulated function AS_SetFilled(string firstName, string lastName, string nickName,
								string classIcon, string rankIcon, string editLabel, string dismissLabel,
								string primaryWeaponLabel, string primaryWeaponDescription,
								string heavyWeaponLabel, string heavyWeaponDescription,
								string promoteLabel, bool isPsiPromote, string className)
{
	if (bPending)
	{
		primaryWeaponDescription = class'UIUtilities_Text'.static.GetColoredText(PENDING_LABEL, eUIState_Warning);
	}
	else if (bRefused)
	{
		primaryWeaponDescription = class'UIUtilities_Text'.static.GetColoredText(REFUSED_LABEL, eUIState_Warning);
	}
	super.AS_SetFilled(firstName, lastName, nickName, classIcon, rankIcon, editLabel, dismissLabel, primaryWeaponLabel,
		primaryWeaponDescription, heavyWeaponLabel, heavyWeaponDescription, "", isPsiPromote, className);
}

simulated function AS_SetEmpty(string label)
{
	super.AS_SetEmpty(class'UIUtilities_Text'.static.GetColoredText(label, eUIState_Disabled));
}

simulated function OnClickedPromote()
{
	class'UIUtilities_Sound'.static.PlayNegativeSound();
}

simulated function OnClickedSelectUnitButton()
{
	class'UIUtilities_Sound'.static.PlayNegativeSound();
}

simulated function bool IsActiveButtonDisabled()
{
	return m_eActiveButton == eSSB_Promote || super.IsActiveButtonDisabled();
}
