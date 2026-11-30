// The edit gate's exemption belongs to the screens the follower opened, by instance: another screen of the same class
// is not mirrored, and once following stops, neither is the one it opened.
// Break: CoopFollow.StopFollowing keeps the mirrored names, or IsMirroredName matches the class.
class CoopTest_FollowMirroredByInstance extends CoopScriptTest;

function Run()
{
	local array<name> Before, After;

	class'CoopFollow'.default.bFollowing = false;
	class'CoopFollow'.static.Start(1);
	Before.AddItem('UIAvengerHUD_0');
	After.AddItem('UIArmory_MainMenu_0');
	After.AddItem('UIAvengerHUD_0');
	class'CoopFollow'.static.RecordPushed(Before, After);
	Expect(class'CoopFollow'.static.IsMirroredName('UIArmory_MainMenu_0'), "the screen pushed during the open is not mirrored");
	Expect(!class'CoopFollow'.static.IsMirroredName('UIArmory_MainMenu_1'), "another screen of the same class is mirrored");
	Expect(!class'CoopFollow'.static.IsMirroredName('UIAvengerHUD_0'), "a screen on the stack before the open is mirrored");

	class'CoopFollow'.static.StopFollowing("test");
	Expect(!class'CoopFollow'.static.IsMirroredName('UIArmory_MainMenu_0'), "the opened screen is still mirrored after following stopped");
}
