// The chat window shows over the Avenger's rooms, the Geoscape and a mission's HUD, and hides over every other screen
// the stack's top shows; overlays (notices, the mouse guard, a mission's turn banner, the game's own chat window) do not
// count. The top of the stack comes first.
// Break: CoopChat.ShowsOver shows over an Armory, or lets an overlay hide the window, or ignores what is under an overlay.
class CoopTest_ChatWindowOverScreens extends CoopScriptTest;

function Run()
{
	local array<class<UIScreen> > Stack;

	Stack.AddItem(class'UIFacilityGrid');
	Stack.AddItem(class'UIAvengerHUD');
	Expect(class'CoopChat'.static.ShowsOver(Stack), "the window hid over the Avenger's rooms");
	Stack.Length = 0;
	Stack.AddItem(class'UIArmory_MainMenu');
	Stack.AddItem(class'UIFacilityGrid');
	Stack.AddItem(class'UIAvengerHUD');
	Expect(!class'CoopChat'.static.ShowsOver(Stack), "the window showed over the Armory");
	Stack.Length = 0;
	Stack.AddItem(class'UIMouseGuard');
	Stack.AddItem(class'UIEventNotices');
	Stack.AddItem(class'UITacticalHUD');
	Expect(class'CoopChat'.static.ShowsOver(Stack), "overlays hid the window over a mission's HUD");
	Stack.Length = 0;
	Stack.AddItem(class'UIMultiplayerChatManager');
	Stack.AddItem(class'UITurnOverlay');
	Stack.AddItem(class'UITacticalHUD');
	Expect(class'CoopChat'.static.ShowsOver(Stack), "the game's own chat window hid the window");
	Stack.Length = 0;
	Stack.AddItem(class'UIDialogueBox');
	Stack.AddItem(class'UIAvengerHUD');
	Expect(!class'CoopChat'.static.ShowsOver(Stack), "the window showed over a dialog");
	Stack.Length = 0;
	Stack.AddItem(class'UIStrategyMap');
	Stack.AddItem(class'UIAvengerHUD');
	Expect(class'CoopChat'.static.ShowsOver(Stack), "the window hid over the Geoscape");
	Stack.Length = 0;
	Expect(!class'CoopChat'.static.ShowsOver(Stack), "the window showed over an empty stack");
}
