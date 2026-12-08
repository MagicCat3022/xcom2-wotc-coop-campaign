// The guest's drop-ship briefing (CoopBriefingStart) shows the host's mission: the operation, the place, the mission
// template and the quest item the host sends after the mission's name and turn mode in "CoopMissionBuilding"
// (CoopMissionLoading.LaunchParamsFrom) come out of ReadBriefing in their own fields, read as CoopTacticalNet reads
// the command. A launch from a host that sends none of them leaves them empty, not the last launch's.
// Break: ReadBriefing reads two fields in another order than the host writes them, or keeps the last launch's mission.
class CoopTest_LaunchBriefingMission extends CoopScriptTest;

function Run()
{
	local array<byte> Params;

	Params = class'CoopMissionLoading'.static.LaunchParamsFrom("Operation Test - Recover Item", "PerPlayer", "Operation Test",
		"Tunnels under Kansas City", 'RecoverItem', 'PrisonerItem');
	ExpectStr("the mission's name", class'XComGameStateNetworkManager'.static.GetCommandParam_String(Params), "Operation Test - Recover Item");
	ExpectStr("the turn mode", class'XComGameStateNetworkManager'.static.GetCommandParam_String(Params), "PerPlayer");
	class'CoopMissionLoading'.static.ReadBriefing(Params);
	ExpectStr("the operation", class'CoopMissionLoading'.default.BriefOp, "Operation Test");
	ExpectStr("the place", class'CoopMissionLoading'.default.BriefLocation, "Tunnels under Kansas City");
	ExpectStr("the mission template", string(class'CoopMissionLoading'.default.BriefMission), "RecoverItem");
	ExpectStr("the quest item", string(class'CoopMissionLoading'.default.BriefQuestItem), "PrisonerItem");

	// a host without the briefing's part: nothing is left after the turn mode
	Params.Length = 0;
	class'CoopMissionLoading'.static.ReadBriefing(Params);
	ExpectStr("the short launch's operation", class'CoopMissionLoading'.default.BriefOp, "");
	Expect(class'CoopMissionLoading'.default.BriefMission == '', "the short launch's mission template is empty");
}
