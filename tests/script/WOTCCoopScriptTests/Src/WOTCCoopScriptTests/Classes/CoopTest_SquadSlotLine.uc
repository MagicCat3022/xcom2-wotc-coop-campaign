// Squad Select's line names the player of each squad slot by the slot's place on the screen, left to right, between
// middle dots, each name in its player's color and the slot the host picked bold and underlined. The screen shows
// squad index 1 leftmost, then 0, 2, 3 (UISquadSelect.SlotListOrder); squad slots 0 and 3 are Ann's (the host), 1 and
// 2 Bob's.
// Break: UIScreenListener_CoopSquadAssign.SlotLine numbers the slots in the squad's order instead of the screen's,
// names a slot's player by another slot's owner, shows the player slot's label instead of the player's name, or marks
// another slot.
class CoopTest_SquadSlotLine extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_CoopCampaign Coop;
	local array<int> Order;
	local string Line;

	Frame = NewFrame();
	Coop = XComGameState_CoopCampaign(Frame.CreateNewStateObject(class'XComGameState_CoopCampaign'));
	Coop.PlayerCount = 2;
	Coop.SquadSlotOwner.AddItem(0);
	Coop.SquadSlotOwner.AddItem(1);
	Coop.SquadSlotOwner.AddItem(1);
	Coop.SquadSlotOwner.AddItem(0);
	Submit(Frame);
	class'CoopRoster'.default.PlayerNames.Length = 0;
	class'CoopRoster'.default.PlayerNames.AddItem("Ann");
	class'CoopRoster'.default.PlayerNames.AddItem("Bob");
	Order.AddItem(1);
	Order.AddItem(0);
	Order.AddItem(2);
	Order.AddItem(3);

	Line = class'UIScreenListener_CoopSquadAssign'.static.SlotLine(Order, 0);
	ExpectStr("the line as drawn", class'CoopContentTests'.static.PlainText(Line),
		"1 Bob " $ Chr(183) $ " 2 Ann " $ Chr(183) $ " 3 Bob " $ Chr(183) $ " 4 Ann");
	ExpectText("the leftmost slot, picked", Line, "<b><u>1 <font color='#53B45E'>Bob</font></u></b>");
	ExpectText("the second slot, the host's color", Line, "2 <font color='#FDCE2B'>Ann</font>");
	class'CoopRoster'.default.PlayerNames.Length = 0;
}
