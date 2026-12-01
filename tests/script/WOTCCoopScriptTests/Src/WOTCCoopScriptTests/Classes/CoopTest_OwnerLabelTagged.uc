// The Owner and Player buttons tell two players of one name apart: the slot's tag comes before the name.
// Break: UIScreenListener_CoopOwnerButton.SlotName gives the name alone.
class CoopTest_OwnerLabelTagged extends CoopScriptTest;

function Run()
{
	class'CoopRoster'.default.PlayerNames.Length = 0;
	class'CoopRoster'.default.PlayerNames.AddItem("Sam");
	class'CoopRoster'.default.PlayerNames.AddItem("Sam");
	ExpectStr("the host", class'UIScreenListener_CoopOwnerButton'.static.SlotName(0), "HOST Sam");
	ExpectStr("player 2", class'UIScreenListener_CoopOwnerButton'.static.SlotName(1), "P2 Sam");
	class'CoopRoster'.default.PlayerNames.Length = 0;
}
