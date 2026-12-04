// A loadout line names the player first, then the soldier and the items, in the past tense
// (CoopAvengerFeed.EquipLine): "Kim equipped a Magnetic Rifle on Rk. Anna Ilyushina".
// Break: EquipLine puts the soldier before the player, or leaves out "with".
class CoopTest_FeedEquipLine extends CoopScriptTest;

function Run()
{
	local array<string> Items;

	Items.AddItem("a Magnetic Rifle");
	ExpectStr("the line of one item", class'CoopAvengerFeed'.static.EquipLine("Kim", "Rk. Anna Ilyushina", Items),
		"Kim equipped a Magnetic Rifle on Rk. Anna Ilyushina");
}
