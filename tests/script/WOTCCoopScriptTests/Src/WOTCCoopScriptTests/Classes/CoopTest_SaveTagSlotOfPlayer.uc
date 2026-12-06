// A player who rejoins a co-op campaign without asking for a slot gets the first slot recorded for them: Bob joined as
// player 3 and keeps it after joining again as player 2; Cid, listed before slots were recorded, gets the slot of his
// next join recorded; Ann, listed without a slot, had the first guest slot; a player who never joined has none.
// Break: CoopSaveTags.NoteCampaign overwrites a recorded slot, never records one for a player listed without it, or
// drops it, or SlotIn ignores the recorded slot, the list order, or the campaign.
class CoopTest_SaveTagSlotOfPlayer extends CoopScriptTest;

function Run()
{
	local array<CoopSaveTags.CoopCampaignPlayers> List;

	class'CoopSaveTags'.static.NoteCampaign(List, "2026.12.05-23.47.00", 8, "Ann");
	class'CoopSaveTags'.static.NoteCampaign(List, "2026.12.05-23.47.00", 8, "Cid");
	class'CoopSaveTags'.static.NoteCampaign(List, "2026.12.05-23.47.00", 8, "Bob", 3);
	class'CoopSaveTags'.static.NoteCampaign(List, "2026.12.05-23.47.00", 8, "Bob", 2);
	class'CoopSaveTags'.static.NoteCampaign(List, "2026.12.05-23.47.00", 8, "Cid", 3);
	ExpectInt("Bob", class'CoopSaveTags'.static.SlotIn(List, "2026.12.05-23.47.00", 8, "Bob"), 3);
	ExpectInt("Cid", class'CoopSaveTags'.static.SlotIn(List, "2026.12.05-23.47.00", 8, "Cid"), 3);
	ExpectInt("Ann", class'CoopSaveTags'.static.SlotIn(List, "2026.12.05-23.47.00", 8, "Ann"), 1);
	ExpectInt("Dee", class'CoopSaveTags'.static.SlotIn(List, "2026.12.05-23.47.00", 8, "Dee"), 0);
	ExpectInt("Bob in another campaign", class'CoopSaveTags'.static.SlotIn(List, "2026.12.05-23.47.00", 9, "Bob"), 0);
}
