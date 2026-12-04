// An armor with an equip narrative counts as seen once a soldier wears it, and an item's narrative once it is equipped: the
// edit's frame sets the flag on its XComHQ (CoopSquadEdit.MarkMoment, UIArmory_Loadout.EquipItem's rules). A Resistance
// hero's armor intro does not count.
// Break: MarkMoment sets no flag, sets the item's flag for an armor, or counts a hero's armor.
class CoopTest_SquadEditIntroFlags extends CoopSquadEditFixture;

function Run()
{
	local XComNarrativeMoment Armor, Hero, Item;
	local XComGameState Frame;
	local XComGameState_HeadquartersXCom XComHQ;

	Build();
	Armor = new class'XComNarrativeMoment';
	Hero = new class'XComNarrativeMoment';
	Item = new class'XComNarrativeMoment';
	Frame = NewFrame();
	XComHQ = XComGameState_HeadquartersXCom(Frame.ModifyStateObject(class'XComGameState_HeadquartersXCom',
		class'UIUtilities_Strategy'.static.GetXComHQ().ObjectID));
	class'CoopSquadEdit'.static.MarkMoment(XComHQ, Armor, true, false);
	class'CoopSquadEdit'.static.MarkMoment(XComHQ, Hero, true, true);
	class'CoopSquadEdit'.static.MarkMoment(XComHQ, Item, false, false);
	Submit(Frame);
	XComHQ = class'UIUtilities_Strategy'.static.GetXComHQ();
	Expect(!XComHQ.CanPlayArmorIntroNarrativeMoment(Armor), "the armor's intro still plays");
	Expect(XComHQ.CanPlayArmorIntroNarrativeMoment(Hero), "a Resistance hero's armor counts as seen");
	Expect(XComHQ.CanPlayArmorIntroNarrativeMoment(Item), "the item's moment counts as an armor intro");
	Expect(!XComHQ.CanPlayEquipItemNarrativeMoment(Item), "the item's narrative still plays");
	Expect(XComHQ.CanPlayEquipItemNarrativeMoment(Armor), "the armor's moment counts as an item narrative");
}
