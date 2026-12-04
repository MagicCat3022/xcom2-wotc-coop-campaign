// A Squad Select slot goes to the next or the previous player and goes round at the ends: a click, Page Up or Page Down
// and the right stick all step the same way. A squad slot always has a player (the Armory's owner row may leave a
// soldier to nobody).
// Break: CoopSlotOwner.Step leaves the range of the campaign's players, skips a player, or goes to nobody.
class CoopTest_SquadOwnerStep extends CoopScriptTest;

function Run()
{
	ExpectInt("next from the host", class'CoopSlotOwner'.static.Step(0, 1, 3), 1);
	ExpectInt("next from the last player", class'CoopSlotOwner'.static.Step(2, 1, 3), 0);
	ExpectInt("previous from the host", class'CoopSlotOwner'.static.Step(0, -1, 3), 2);
	ExpectInt("previous from player 2", class'CoopSlotOwner'.static.Step(1, -1, 3), 0);
	ExpectInt("one player", class'CoopSlotOwner'.static.Step(0, 1, 1), 0);
	ExpectInt("no player count yet", class'CoopSlotOwner'.static.Step(0, -1, 0), 0);
	ExpectInt("Page Up", class'CoopHeadquartersInput'.static.SlotOwnerKey(class'UIUtilities_Input'.const.FXS_KEY_PAGEUP), -1);
	ExpectInt("Page Down", class'CoopHeadquartersInput'.static.SlotOwnerKey(class'UIUtilities_Input'.const.FXS_KEY_PAGEDN), 1);
	ExpectInt("the stick's left", class'CoopHeadquartersInput'.static.SlotOwnerKey(class'UIUtilities_Input'.const.FXS_VIRTUAL_RSTICK_LEFT), -1);
	ExpectInt("the stick's right", class'CoopHeadquartersInput'.static.SlotOwnerKey(class'UIUtilities_Input'.const.FXS_VIRTUAL_RSTICK_RIGHT), 1);
	ExpectInt("the arrow keys are the slot list's", class'CoopHeadquartersInput'.static.SlotOwnerKey(class'UIUtilities_Input'.const.FXS_ARROW_LEFT), 0);
}
