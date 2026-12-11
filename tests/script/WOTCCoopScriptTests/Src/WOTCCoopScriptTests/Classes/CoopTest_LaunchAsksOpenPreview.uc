// Launch in Squad Select first asks the question of each strip whose preview waits for the host's answer
// (CoopSlotOwner.PreviewOpen, PressLaunch): the strip shows its soldier with a player who is not the soldier's owner. A
// strip that previews nothing, previews for a soldier that left its slot or for an empty slot, or previews the player
// who owns the soldier (after the answer Give, or a give from the Armory) waits for nothing, so the launch goes on.
// Break: PreviewOpen holds for no preview, for a soldier that left the slot, for an empty slot or for the soldier's own
// owner, or misses a preview of another player.
class CoopTest_LaunchAsksOpenPreview extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Unit Kept, Given;
	local StateObjectReference Empty;
	local int Guest;

	Guest = class'XComGameState_CoopCampaign'.const.SLOT_GUEST;
	HostRuleset();
	Frame = NewFrame();
	XComHQ = AddSquadCampaign(Frame);
	Kept = AddUnit(Frame, class'XComGameState_CoopCampaign'.const.SLOT_HOST);
	Given = AddUnit(Frame, Guest);
	XComHQ.Squad[0] = Kept.GetReference();
	XComHQ.Squad[1] = Given.GetReference();
	XComHQ.Squad.AddItem(Empty);
	Submit(Frame);

	Expect(class'CoopSlotOwner'.static.PreviewOpen(0, Guest, Kept.ObjectID), "the host's soldier previewed for player 1 waits for nothing");
	Expect(!class'CoopSlotOwner'.static.PreviewOpen(0, -1, Kept.ObjectID), "a strip with no preview waits for an answer");
	Expect(!class'CoopSlotOwner'.static.PreviewOpen(0, Guest, Given.ObjectID), "a preview for a soldier that left the slot waits for an answer");
	Expect(!class'CoopSlotOwner'.static.PreviewOpen(2, Guest, Kept.ObjectID), "a preview of an empty slot waits for an answer");
	Expect(!class'CoopSlotOwner'.static.PreviewOpen(1, Guest, Given.ObjectID), "a preview of the player who owns the soldier waits for an answer");
}
