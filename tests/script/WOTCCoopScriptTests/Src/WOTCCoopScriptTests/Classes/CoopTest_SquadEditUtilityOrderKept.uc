// A guest's equip into a utility slot keeps the order of the soldier's utility items, as UIArmory_Loadout.EquipItem does
// (it adds the new item in front when it replaces the first one): Dee, Bob's player's soldier in the squad, holds a medikit and a battle scanner; the nanofiber
// vest replaces the medikit and is his first utility item, the scanner his second.
// Break: BuildEquip adds the new utility item at the end (the vest comes after the scanner).
class CoopTest_SquadEditUtilityOrderKept extends CoopSquadEditFixture;

function Run()
{
	local CoopSquadEdit.SquadEdit Edit;
	local XComGameState Frame;
	local XComGameState_Item Vest;
	local XComGameState_Unit Dee;
	local array<XComGameState_Item> Held;
	local int Why, Medikit;

	Build();
	Dee = AddUtilityRookie();
	Frame = NewFrame();
	Equip(Frame, XComGameState_Unit(Frame.ModifyStateObject(class'XComGameState_Unit', Dee.ObjectID)), 'Medikit', eInvSlot_Utility);
	Equip(Frame, XComGameState_Unit(Frame.ModifyStateObject(class'XComGameState_Unit', Dee.ObjectID)), 'BattleScanner', eInvSlot_Utility);
	Vest = AddToInventory(Frame, XComGameState_HeadquartersXCom(Frame.ModifyStateObject(class'XComGameState_HeadquartersXCom',
		class'UIUtilities_Strategy'.static.GetXComHQ().ObjectID)), 'NanofiberVest');
	Submit(Frame);
	ExpectStr("Dee's utility items before", class'CoopSquadEdit'.static.HeldTemplate(Dee.ObjectID, eInvSlot_Utility), "Medikit,BattleScanner");
	Held = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Dee.ObjectID)).GetAllItemsInSlot(eInvSlot_Utility);
	Medikit = Held[0].ObjectID;
	Edit.FromSlot = 1;
	Edit.Soldier = Dee.ObjectID;
	Edit.InvSlot = eInvSlot_Utility;
	Edit.ItemRef = Vest.ObjectID;
	Edit.PrevItem = Medikit;
	Edit.Seq = 1;
	Frame = class'CoopSquadEdit'.static.BuildEquip(Edit, Why);
	Expect(Frame != none, "the edit is refused: why=" $ Why);
	if (Frame == none)
	{
		return;
	}
	Submit(Frame);
	ExpectStr("Dee's utility items after", class'CoopSquadEdit'.static.HeldTemplate(Dee.ObjectID, eInvSlot_Utility), "NanofiberVest,BattleScanner");
}
