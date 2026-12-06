// A player who rejoins a co-op campaign without asking for a slot gets the slot of their first join: Bob joined as
// player 3 and keeps it after joining again as player 2; Ann, listed before slots were recorded, had the first guest
// slot; a player who never joined that campaign has none.
// Break: CoopSaveTags.NoteCampaign overwrites a player's slot at a later join or drops it, or SlotIn ignores the
// recorded slot, the list order, or the campaign.
class CoopTest_SaveTagSlotOfPlayer extends CoopScriptTest;

function Run()
{
	local array<CoopSaveTags.CoopCampaignPlayers> List;

	class'CoopSaveTags'.static.NoteCampaign(List, "2026.12.05-23.47.00", 8, "Ann");
	class'CoopSaveTags'.static.NoteCampaign(List, "2026.12.05-23.47.00", 8, "Bob", 3);
	class'CoopSaveTags'.static.NoteCampaign(List, "2026.12.05-23.47.00", 8, "Bob", 2);
	ExpectInt("Bob", class'CoopSaveTags'.static.SlotIn(List, "2026.12.05-23.47.00", 8, "Bob"), 3);
	ExpectInt("Ann", class'CoopSaveTags'.static.SlotIn(List, "2026.12.05-23.47.00", 8, "Ann"), 1);
	ExpectInt("Cid", class'CoopSaveTags'.static.SlotIn(List, "2026.12.05-23.47.00", 8, "Cid"), 0);
	ExpectInt("Bob in another campaign", class'CoopSaveTags'.static.SlotIn(List, "2026.12.05-23.47.00", 9, "Bob"), 0);
}
