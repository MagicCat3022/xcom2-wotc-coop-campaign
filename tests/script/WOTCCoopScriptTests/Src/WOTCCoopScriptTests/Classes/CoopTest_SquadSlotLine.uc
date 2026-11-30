// Squad Select's line names the player of each squad slot by number, between middle dots, each name in its
// player's color and the slot the host picked bold and underlined: slots 1-2 Ann's (the host), 3-4 Bob's.
// Break: UIScreenListener_CoopSquadAssign.SlotLine names a slot's player by the next slot's owner, shows the player
// slot's label instead of the player's name, or marks another slot.
class CoopTest_SquadSlotLine extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_CoopCampaign Coop;
	local string Line;

	Frame = NewFrame();
	Coop = XComGameState_CoopCampaign(Frame.CreateNewStateObject(class'XComGameState_CoopCampaign'));
	Coop.PlayerCount = 2;
	Coop.SquadSlotOwner.AddItem(0);
	Coop.SquadSlotOwner.AddItem(0);
	Coop.SquadSlotOwner.AddItem(1);
	Coop.SquadSlotOwner.AddItem(1);
	Submit(Frame);
	class'CoopRoster'.default.PlayerNames.Length = 0;
	class'CoopRoster'.default.PlayerNames.AddItem("Ann");
	class'CoopRoster'.default.PlayerNames.AddItem("Bob");

	Line = class'UIScreenListener_CoopSquadAssign'.static.SlotLine(4, 2);
	ExpectStr("the line as drawn", class'CoopContentTests'.static.PlainText(Line),
		"1 Ann " $ Chr(183) $ " 2 Ann " $ Chr(183) $ " 3 Bob " $ Chr(183) $ " 4 Bob");
	ExpectText("slot 3, picked", Line, "<b><u>3 <font color='#53B45E'>Bob</font></u></b>");
	ExpectText("slot 1, the host's color", Line, "1 <font color='#FDCE2B'>Ann</font>");
	class'CoopRoster'.default.PlayerNames.Length = 0;
}
