//---------------------------------------------------------------------------------------
//  FILE:    CoopNarrativeMgr.uc
//  PURPOSE: The game's narrative manager (UINarrativeMgr, replaced in XComEngine.ini) with a co-op announcement. A
//           story movie that blocks the game (a Bink moment not played over gameplay: UIPlayMovie waits for its end,
//           up to 204 s for CIN_XP_ChosenCallToAction) goes to the partners as a heartbeat phase first
//           (CoopHeartbeat), so they do not take this game's silence for a crash, and their status line names it.
//           The movie starts ANNOUNCE_LEAD later, once the network manager has sent the announcement: a call of
//           the engine in that time starts nothing (StartAnnounced).
//           The host back on the Avenger after a mission holds such a movie up to HoldCutsceneSeconds for the
//           mission's guests to rejoin, so that they get the announcement too: the server reopens in the second the
//           movie after the first mission starts (run 20261129-162821-test_missionend-u1ad2iit), and the guests'
//           connections came in only after it.
//---------------------------------------------------------------------------------------
class CoopNarrativeMgr extends UINarrativeMgr;

var XComNarrativeMoment Announced;    // the moment whose announcement went out; cleared as its movie starts (a movie the end of a conversation starts shows it set)
var int HeldSince;                    // clock seconds when the hold for the mission's guests began; 0 = none, -1 = over
var bool bAnnounceDue;                // StartAnnounced is calling BeginConversation: the movie starts now

simulated function BeginConversation(optional bool bMuffleVOOnly = true)
{
	local XComNarrativeMoment Moment;

	if (m_arrConversations.Length == 0 || m_arrConversations[0].NarrativeMoment.eType != eNarrMoment_Bink
		|| m_arrConversations[0].NarrativeMoment.PlayBinkOverGameplay)
	{
		super.BeginConversation(bMuffleVOOnly);
		return;
	}
	Moment = m_arrConversations[0].NarrativeMoment;
	// the engine calls this again while the announcement is under way (CheckForNextConversation, BeginNarrative): only
	// the announcement's own timer starts the movie
	if (!bAnnounceDue && IsTimerActive('StartAnnounced', self))
	{
		return;
	}
	if (HoldForGuests(Moment))
	{
		SetTimer(1.0, false, 'BeginConversation', self);
		return;
	}
	// a history announced a moment ago goes out first, and the movie's announcement leaves once the history had its lead
	class'CoopTacticalNet'.static.SendAnnounced(true);
	if (class'CoopTacticalNet'.static.WroteAgo() < class'CoopHeartbeat'.const.ANNOUNCE_LEAD)
	{
		SetTimer(class'CoopHeartbeat'.const.ANNOUNCE_LEAD, false, 'BeginConversation', self);
		return;
	}
	// a history send announced during the lead replaced the movie's phase: the movie is announced again
	if (class'CoopHeartbeat'.default.MyPhase != class'CoopHeartbeat'.const.PHASE_CUTSCENE
		&& class'CoopHeartbeat'.static.Begin(class'CoopHeartbeat'.const.PHASE_CUTSCENE))
	{
		Announced = Moment;
		// the movie blocks the game, and the link timer with it: the player list hears of the movie from this send
		class'CoopActivity'.static.Tick();
		`log("narrative: movie" @ Moment.strBink @ "starts in" @ class'CoopHeartbeat'.const.ANNOUNCE_LEAD @ "s",, 'CoopHeartbeat');
		SetTimer(class'CoopHeartbeat'.const.ANNOUNCE_LEAD, false, 'StartAnnounced', self);
		return;
	}
	Announced = none;
	ClearTimer('BeginConversation', self);    // a timer of ours must not look like the engine's retry below
	super.BeginConversation(bMuffleVOOnly);
	if (IsTimerActive('BeginConversation', self))
	{
		// the engine tries again in a moment (the movie's audio is loading): the retry is this movie, announced already
		return;
	}
	// the movie is over; a next movie the conversation's end started has its own announcement under way
	if (Announced == none)
	{
		class'CoopHeartbeat'.static.End(class'CoopHeartbeat'.const.PHASE_CUTSCENE);
	}
}

// The announced movie's timer: the announcement had ANNOUNCE_LEAD to leave
function StartAnnounced()
{
	bAnnounceDue = true;
	BeginConversation();
	bAnnounceDue = false;
}

// Host on the Avenger, back from a mission whose guests have not all rejoined yet.
function bool HoldForGuests(XComNarrativeMoment Moment)
{
	local int Held;

	if (class'CoopRole'.static.IsGuest() || class'CoopLink'.default.MissionSlots.Length == 0
		|| XComHeadquartersGame(class'WorldInfo'.static.GetWorldInfo().Game) == none
		|| !(class'CoopLink'.default.bReopenAfterReturn
			|| (class'CoopLink'.default.bCampaignWait && !class'CoopLink'.static.AllMissionSlotsBack())))
	{
		if (HeldSince > 0)
		{
			`log("narrative: movie" @ Moment.strBink @ "starts: the mission's guests are back after"
				@ class'CoopDropWait'.static.Since(HeldSince) @ "s",, 'CoopHeartbeat');
		}
		HeldSince = 0;
		return false;
	}
	if (HeldSince < 0)
	{
		return false;
	}
	if (HeldSince == 0)
	{
		HeldSince = class'CoopDropWait'.static.Clock();
		`log("narrative: movie" @ Moment.strBink @ "waits up to" @ class'CoopHeartbeat'.default.HoldCutsceneSeconds
			@ "s for the mission's guests",, 'CoopHeartbeat');
	}
	Held = class'CoopDropWait'.static.Since(HeldSince);
	if (Held < class'CoopHeartbeat'.default.HoldCutsceneSeconds)
	{
		return true;
	}
	`log("narrative: movie" @ Moment.strBink @ "starts without the mission's guests after" @ Held @ "s",, 'CoopHeartbeat');
	HeldSince = -1;
	return false;
}
