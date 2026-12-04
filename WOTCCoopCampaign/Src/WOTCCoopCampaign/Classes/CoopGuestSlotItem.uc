//---------------------------------------------------------------------------------------
//  FILE:    CoopGuestSlotItem.uc
//  PURPOSE: One soldier's slot in a guest's own Squad Select (CoopGuestSquadSelect). The game's slot with the buttons the
//           guest cannot use turned off the way the game turns them off (the tutorial's Edit and Remove): Edit, Remove and
//           Promote of every soldier, and the weapon and utility buttons of every soldier that is not the guest's own,
//           which read in the disabled colour. A click on one plays the game's refusal sound. The Promote button is
//           missing: the game draws it for a soldier that can promote and takes no notice of the disabled flags.
//           The guest's soldier whose loadout change waits for the host (CoopSquadEdit) shows "CHANGE PENDING" in the
//           card's status line, where the game shows a tired or shaken soldier's state, until the host's batch with the
//           change arrives. An empty slot reads "Select unit" in the disabled colour: only the host picks the squad.
//---------------------------------------------------------------------------------------
class CoopGuestSlotItem extends UISquadSelect_ListItem;

const PENDING_LABEL = "CHANGE PENDING";

var bool bOwn;        // the soldier is this player's
var bool bPending;    // this soldier's loadout change is on its way to the host

// The soldier of the slot decides what the card allows: the game's own arguments for Edit, Remove and the loadout are
// replaced.
simulated function UpdateData(optional int Index = -1, optional bool bDisableEdit, optional bool bDisableDismiss, optional bool bDisableLoadout, optional array<EInventorySlot> CannotEditSlotsList)
{
	local XComGameState_Unit Unit;

	SlotIndex = Index != -1 ? Index : SlotIndex;
	Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(GetUnitRef().ObjectID));
	bOwn = Unit != none && class'CoopOwnership'.static.OwnerOf(Unit) == class'CoopRole'.static.LocalSlot();
	bPending = bOwn && class'CoopGuestSquadSelect'.static.PendingSoldier() == Unit.ObjectID;
	super.UpdateData(Index, true, true, bDisableLoadout || !bOwn, CannotEditSlotsList);
}

// The card without a Promote label: the game's button is missing then
simulated function AS_SetFilled(string firstName, string lastName, string nickName,
								string classIcon, string rankIcon, string editLabel, string dismissLabel,
								string primaryWeaponLabel, string primaryWeaponDescription,
								string heavyWeaponLabel, string heavyWeaponDescription,
								string promoteLabel, bool isPsiPromote, string className)
{
	super.AS_SetFilled(firstName, lastName, nickName, classIcon, rankIcon, editLabel, dismissLabel, primaryWeaponLabel,
		primaryWeaponDescription, heavyWeaponLabel, heavyWeaponDescription, "", isPsiPromote, className);
}

simulated function AS_SetEmpty(string label)
{
	super.AS_SetEmpty(class'UIUtilities_Text'.static.GetColoredText(label, eUIState_Disabled));
}

// The card's status line: the pending change over the soldier's own state
simulated function AS_SetUnitStatus(string strStatusLabel, string strColor)
{
	if (bPending)
	{
		strStatusLabel = PENDING_LABEL;
		strColor = class'UIUtilities_Colors'.const.WARNING_HTML_COLOR;
	}
	super.AS_SetUnitStatus(strStatusLabel, strColor);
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
