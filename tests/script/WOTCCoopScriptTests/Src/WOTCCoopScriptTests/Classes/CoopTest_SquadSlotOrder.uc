// The slots Squad Select's screen shows, in their order on it: the squad indices of the soldier slots its list shows, left
// to right, then the squad's other indices. The game's screen stands six soldiers as squad indices 4, 1, 0, 2, 3, 5
// and four as 1, 0, 2, 3 (UISquadSelect.SlotListOrder, skipping indices past the squad). A squad with more slot owners
// than the screen shows soldiers adds its other indices after them; a squad of three drops index 3. An extra slot the
// player has not unlocked is a disabled list item, and one that only keeps the list aligned a hidden item; neither
// holds a soldier's squad index (an unused item keeps the default 0, or the index of an earlier layout) and no item
// shows an index twice. Without the list on screen (robojumper's Squad Select draws its own) the slots keep the squad's
// order.
// Break: UIScreenListener_CoopSquadAssign.SlotOrder ignores the screen's order or drops the indices the screen does
// not show; IsSlot keeps a disabled or a hidden item, an index past the squad or an index twice.
class CoopTest_SquadSlotOrder extends CoopScriptTest;

var int Size;      // the squad size the items are listed for

function Run()
{
	local array<int> Shown, NotShown;

	Shown.AddItem(1);
	Shown.AddItem(0);
	Shown.AddItem(2);
	Shown.AddItem(3);
	ExpectStr("four soldiers", IntList(class'UIScreenListener_CoopSquadAssign'.static.SlotOrder(Shown, 4)), "1,0,2,3");
	ExpectStr("four soldiers shown of six slot owners",
		IntList(class'UIScreenListener_CoopSquadAssign'.static.SlotOrder(Shown, 6)), "1,0,2,3,4,5");
	ExpectStr("no list on screen", IntList(class'UIScreenListener_CoopSquadAssign'.static.SlotOrder(NotShown, 4)), "0,1,2,3");

	Shown.Length = 0;
	Size = 6;
	Listed(Shown, 4, true, false);
	Listed(Shown, 1, true, false);
	Listed(Shown, 0, true, false);
	Listed(Shown, 2, true, false);
	Listed(Shown, 3, true, false);
	Listed(Shown, 5, true, false);
	ExpectStr("six soldiers", IntList(class'UIScreenListener_CoopSquadAssign'.static.SlotOrder(Shown, 6)), "4,1,0,2,3,5");

	// both extra slots shown and locked, four soldiers: the outer items are disabled and keep the default index 0
	Shown.Length = 0;
	Size = 4;
	Listed(Shown, 0, true, true);
	Listed(Shown, 1, true, false);
	Listed(Shown, 0, true, false);
	Listed(Shown, 2, true, false);
	Listed(Shown, 3, true, false);
	Listed(Shown, 0, true, true);
	ExpectStr("locked extra slots", IntList(class'UIScreenListener_CoopSquadAssign'.static.SlotOrder(Shown, 4)), "1,0,2,3");

	// a hidden item that still holds squad index 5 from an earlier layout, among four soldiers of six slot owners
	Shown.Length = 0;
	Size = 6;
	Listed(Shown, 1, true, false);
	Listed(Shown, 5, false, false);
	Listed(Shown, 0, true, false);
	Listed(Shown, 2, true, false);
	Listed(Shown, 3, true, false);
	ExpectStr("a hidden item", IntList(class'UIScreenListener_CoopSquadAssign'.static.SlotOrder(Shown, 6)), "1,0,2,3,4,5");

	// a squad of three: an item with squad index 3 shows no soldier; a spare item keeps index 0 after the soldier of 0
	Shown.Length = 0;
	Size = 3;
	Listed(Shown, 1, true, false);
	Listed(Shown, 0, true, false);
	Listed(Shown, 2, true, false);
	Listed(Shown, 3, true, false);
	Listed(Shown, 0, true, false);
	ExpectStr("a squad of three", IntList(class'UIScreenListener_CoopSquadAssign'.static.SlotOrder(Shown, 3)), "1,0,2");
}

// One item of Squad Select's list, in the list's order: its squad index, whether it is visible and whether disabled.
function Listed(out array<int> Shown, int SlotIndex, bool bVisible, bool bDisabled)
{
	if (class'UIScreenListener_CoopSquadAssign'.static.IsSlot(SlotIndex, bVisible, bDisabled, Size, Shown))
	{
		Shown.AddItem(SlotIndex);
	}
}
