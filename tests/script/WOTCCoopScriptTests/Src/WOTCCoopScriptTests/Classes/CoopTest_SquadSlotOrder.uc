// The squad slots in their order on Squad Select's screen: the squad indices its soldier list shows, left to right,
// then the squad's indices it does not show. The game's screen shows four soldiers as squad indices 1, 0, 2, 3
// (UISquadSelect.SlotListOrder): a squad of four keeps that order, a squad of six adds 4 and 5, a squad of three drops
// 3. Without the list on screen (robojumper's Squad Select draws its own) the slots keep the squad's order.
// Break: UIScreenListener_CoopSquadAssign.SlotOrder ignores the screen's order, drops the indices the screen does not
// show, or keeps indices past the squad.
class CoopTest_SquadSlotOrder extends CoopScriptTest;

function Run()
{
	local array<int> Shown, NotShown;

	Shown.AddItem(1);
	Shown.AddItem(0);
	Shown.AddItem(2);
	Shown.AddItem(3);
	ExpectStr("four soldiers", IntList(class'UIScreenListener_CoopSquadAssign'.static.SlotOrder(Shown, 4)), "1,0,2,3");
	ExpectStr("a squad of six", IntList(class'UIScreenListener_CoopSquadAssign'.static.SlotOrder(Shown, 6)), "1,0,2,3,4,5");
	ExpectStr("a squad of three", IntList(class'UIScreenListener_CoopSquadAssign'.static.SlotOrder(Shown, 3)), "1,0,2");
	ExpectStr("no list on screen", IntList(class'UIScreenListener_CoopSquadAssign'.static.SlotOrder(NotShown, 4)), "0,1,2,3");
}
