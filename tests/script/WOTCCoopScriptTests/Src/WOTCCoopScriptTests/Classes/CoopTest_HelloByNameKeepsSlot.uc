// A player who rejoins a running mission through a Steam invite asks for no slot: the Steam id of the host's server
// changed, so the guest remembers none (live game 2026-12-06). The host gives them the slot its list of the campaign's
// players has for their name, player 1, whose soldiers wait for them, not the lowest free slot past it.
// Break: CoopJoin.HostOnHello ignores the player's name (the live game gave player slot 2), or CoopSaveTags.SlotOfPlayer
// looks the name up in another campaign.
class CoopTest_HelloByNameKeepsSlot extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_CoopCampaign Coop;
	local XComGameState_CampaignSettings Settings;
	local array<CoopSaveTags.CoopCampaignPlayers> Saved, List;

	Saved = class'CoopSaveTags'.default.Campaigns;
	HostBeforeHellos();
	Frame = NewFrame();
	Coop = XComGameState_CoopCampaign(Frame.CreateNewStateObject(class'XComGameState_CoopCampaign'));
	Coop.PlayerCount = 3;
	Settings = XComGameState_CampaignSettings(Frame.CreateNewStateObject(class'XComGameState_CampaignSettings'));
	Settings.SetStartTime("2026.12.06-01.10.00");
	Submit(Frame);
	class'CoopSaveTags'.static.NoteCampaign(List, "2026.12.06-01.10.00", Settings.GameIndex + 1, "Kitten", 2);
	class'CoopSaveTags'.static.NoteCampaign(List, "2026.12.06-01.10.00", Settings.GameIndex, "Kitten", 1);
	class'CoopSaveTags'.default.Campaigns = List;
	class'CoopLink'.default.bMissionRunning = true;
	class'CoopDropWait'.static.Reset();
	class'CoopDropWait'.static.AwaitMissionGuests(Ints(1), 120);

	Hello(41, 0, "Kitten");
	class'CoopSaveTags'.default.Campaigns = Saved;
	ExpectInts("guest slots connected", class'CoopRole'.default.ConnectedSlots, Ints(1));
}
