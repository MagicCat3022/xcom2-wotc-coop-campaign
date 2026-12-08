// The guest's loot screen lists the mission's loot from the newest XComHQ since the return that still holds it
// (CoopLootRecoveredView.LootHQ): the host's game opens the caches in one version and empties them into the inventory
// in a later one, so the newest version holds none.
// Break: LootHQ returns the newest XComHQ, or walks past the version that holds the loot.
class CoopTest_LootHQWalksToLoot extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_HeadquartersXCom Loot;
	local StateObjectReference Item;
	local int WithLoot;

	Frame = NewFrame();
	XComHQ = XComGameState_HeadquartersXCom(Frame.CreateNewStateObject(class'XComGameState_HeadquartersXCom'));
	Submit(Frame);
	Frame = NewFrame();
	Item.ObjectID = 5;
	XComGameState_HeadquartersXCom(Frame.ModifyStateObject(class'XComGameState_HeadquartersXCom', XComHQ.ObjectID)).LootRecovered.AddItem(Item);
	Submit(Frame);
	WithLoot = LastFrame();
	Frame = NewFrame();
	XComGameState_HeadquartersXCom(Frame.ModifyStateObject(class'XComGameState_HeadquartersXCom', XComHQ.ObjectID)).LootRecovered.Length = 0;
	Submit(Frame);
	Frame = NewFrame();
	XComGameState_HeadquartersXCom(Frame.ModifyStateObject(class'XComGameState_HeadquartersXCom', XComHQ.ObjectID)).MissionRef.ObjectID = 9;
	Submit(Frame);

	Loot = class'CoopLootRecoveredView'.static.LootHQ();
	Expect(Loot != none, "a version of XComHQ is found");
	ExpectInt("the version that holds the loot", Loot.GetParentGameState().HistoryIndex, WithLoot);
	ExpectInt("its loot", Loot.LootRecovered.Length, 1);
}
