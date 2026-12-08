//---------------------------------------------------------------------------------------
//  FILE:    CoopBriefingStart.uc
//  PURPOSE: The game's drop-ship briefing on a guest's trip to a mission (CoopMissionLoading.ShowBriefing), read-only.
//           It shows the host's mission from the host's launch command (CoopMissionLoading.ReadBriefing): the game's
//           screen reads the battle data, which a guest's history holds only on the mission map (spike Q1). Its tips
//           never touch the history: the game's GetNextTip writes the tips seen into the history's start state
//           (UIDropShipBriefingBase.AddSeenTip), which exists only while a start state is built. It never offers the
//           launch key: the host's load, not this player, ends the trip. Loaded into the modal movie above
//           CoopLoadingScreen's black backdrop, not on the screen stack.
//---------------------------------------------------------------------------------------
class CoopBriefingStart extends UIDropShipBriefing_MissionStart;

// UIDropShipBriefing_MissionStart.InitScreen without its read of the battle data
simulated function InitScreen(XComPlayerController InitController, UIMovie InitMovie, optional name InitName)
{
	super(UIDropShipBriefingBase).InitScreen(InitController, InitMovie, InitName);

	LaunchButton = Spawn(class'UIButton', self).InitButton('launchButtonMC');
	LaunchButton.bIsVisible = false;
	LaunchButton.DisableNavigation();

	m_strCurrentTip = GetTip(eTip_Tactical);
	UpdateBriefingScreen();

	// the game's scale and place for its drop-ship monitor: the screen fills the window
	MC.SetNum("_xscale", 172);
	MC.SetNum("_yscale", 172);
	SetX(44);

	Show();
	SetTimer(1.0, true, nameof(OnCheckLoading));
}

// The game's briefing (UIDropShipBriefing_MissionStart.UpdateBriefingScreen) with the host's mission
function UpdateBriefingScreen()
{
	local X2MissionTemplate MissionTemplate;
	local name QuestItem;
	local int numObjectives;

	if (class'CoopMissionLoading'.default.BriefMission != '')
	{
		MissionTemplate = class'X2MissionTemplateManager'.static.GetMissionTemplateManager().FindMissionTemplate(class'CoopMissionLoading'.default.BriefMission);
	}
	numObjectives = MissionTemplate != none ? MissionTemplate.GetNumObjectives() : 0;
	QuestItem = class'CoopMissionLoading'.default.BriefQuestItem;

	MC.BeginFunctionOp("updatePreBriefing");
	MC.QueueString(m_strOpLabel);
	MC.QueueString(class'CoopMissionLoading'.default.BriefOp);
	MC.QueueString(m_strLocationLabel);
	MC.QueueString(class'CoopMissionLoading'.default.BriefLocation);
	MC.QueueString(m_strBriefingLabel);
	MC.QueueString(MissionTemplate != none ? MissionTemplate.Briefing : "");
	MC.QueueString(m_strObjectiveLabel);
	MC.QueueString(numObjectives > 0 ? MissionTemplate.GetObjectiveText(0, QuestItem) : "");
	MC.QueueString(numObjectives > 1 ? MissionTemplate.GetObjectiveText(1, QuestItem) : "");
	MC.QueueString(numObjectives > 2 ? MissionTemplate.GetObjectiveText(2, QuestItem) : "");
	MC.QueueString(m_strCurrentTip);
	MC.QueueString(m_strLoadingText);
	MC.QueueString(m_strSplashTitle);
	MC.QueueString(m_strSplashLabel);
	MC.EndOp();
	`log("drop-ship briefing: start shows operation=" $ class'CoopMissionLoading'.default.BriefOp
		@ "place=" $ class'CoopMissionLoading'.default.BriefLocation @ "mission=" $ class'CoopMissionLoading'.default.BriefMission
		@ "objectives=" $ numObjectives,, 'CoopLoading');
}

// The tips in their order, with no write to the history
simulated function int GetNextTip(ETipTypes eTip)
{
	local int iTipIndex;

	iTipIndex = GetNextTipInternal(eTip);
	if (iTipIndex == -1)
	{
		ResetTipCounter(eTip);
		iTipIndex = GetNextTipInternal(eTip);
	}
	return iTipIndex;
}

// A new tip every 10 s, as the game's; no launch key
simulated function OnCheckLoading()
{
	TipCycle = (TipCycle + 1) % 10;
	if (TipCycle == 0)
	{
		m_strCurrentTip = GetTip(eTip_Tactical);
		MC.FunctionString("updateTip", m_strCurrentTip);
	}
}
