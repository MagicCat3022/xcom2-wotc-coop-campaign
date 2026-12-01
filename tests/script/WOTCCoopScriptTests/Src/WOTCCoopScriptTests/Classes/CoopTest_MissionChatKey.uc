// The mission's chat button names the key the input settings bind to the chat command.
// Break: UIScreenListener_CoopMenu.ChatKey returns a fixed key ('H'), or the first binding's key.
class CoopTest_MissionChatKey extends CoopScriptTest;

function Run()
{
	local array<KeyBind> Bindings;

	Bindings.Add(2);
	Bindings[0].Name = 'LeftMouseButton';
	Bindings[0].Command = "CoopPing";
	Bindings[1].Name = 'J';
	Bindings[1].Command = "CoopChat";
	ExpectStr("the chat key", string(class'UIScreenListener_CoopMenu'.static.ChatKey(Bindings)), "J");
}
