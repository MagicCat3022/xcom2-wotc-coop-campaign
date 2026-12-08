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
//           connections came in only after it. Then it holds the movie up to SendingSeconds more, until those guests
//           have acknowledged the campaign (HoldKind): the movie blocks the host's paced transfer.
//---------------------------------------------------------------------------------------
class CoopNarrativeMgr extends UINarrativeMgr;

const HOLD_NONE = 0;
const HOLD_REJOIN = 1;      // the mission's guests have not all rejoined
const HOLD_CAMPAIGN = 2;    // they are back, and the campaign goes out to them or waits for their acknowledgement

var XComNarrativeMoment Announced;    // the moment whose announcement went out; cleared as its movie starts (a movie the end of a conversation starts shows it set)
var int HeldSince;                    // clock seconds when the hold for the mission's guests began; 0 = none, -1 = over
var int HeldKind;                     // HOLD_* of the hold under way
var int KindSince;                    // clock seconds when it began; each kind has its own bound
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

// Host on the Avenger, back from a mission: the movie waits until the mission's guests have rejoined and acknowledged
// the campaign (HoldKind). The movie blocks the game, and the paced campaign transfer with it: when the movie started as
// soon as the guests were back, the guest's campaign came 99 s later (run 20261207-084332-test_missionend-r27vqpg4,
// B:1347 to B:1395).
function bool HoldForGuests(XComNarrativeMoment Moment)
{
	local int Kind, Held, Bound;

	Kind = HoldKind(!class'CoopRole'.static.IsGuest() && class'CoopLink'.default.MissionSlots.Length > 0
			&& XComHeadquartersGame(class'WorldInfo'.static.GetWorldInfo().Game) != none,
		class'CoopLink'.default.bReopenAfterReturn
			|| (class'CoopLink'.default.bCampaignWait && !class'CoopLink'.static.AllMissionSlotsBack()),
		class'CoopLink'.static.CampaignOnItsWay());
	if (Kind == HOLD_NONE)
	{
		if (HeldSince > 0)
		{
			`log("narrative: movie" @ Moment.strBink @ "starts: the mission's guests have the campaign after"
				@ class'CoopDropWait'.static.Since(HeldSince) @ "s",, 'CoopHeartbeat');
		}
		HeldSince = 0;
		HeldKind = HOLD_NONE;
		return false;
	}
	if (HeldSince < 0)
	{
		return false;
	}
	if (HeldSince == 0)
	{
		HeldSince = class'CoopDropWait'.static.Clock();
	}
	Bound = Kind == HOLD_REJOIN ? class'CoopHeartbeat'.default.HoldCutsceneSeconds : class'CoopHeartbeat'.default.SendingSeconds;
	if (Kind != HeldKind)
	{
		HeldKind = Kind;
		KindSince = class'CoopDropWait'.static.Clock();
		`log("narrative: movie" @ Moment.strBink @ "waits up to" @ Bound @ "s for the mission's guests"
			$ (Kind == HOLD_REJOIN ? "" : " to get the campaign"),, 'CoopHeartbeat');
	}
	Held = class'CoopDropWait'.static.Since(KindSince);
	if (Held < Bound)
	{
		return true;
	}
	`log("narrative: movie" @ Moment.strBink @ "starts without the mission's guests after"
		@ class'CoopDropWait'.static.Since(HeldSince) @ "s",, 'CoopHeartbeat');
	HeldSince = -1;
	return false;
}

// What the movie of a host back on the Avenger waits for (HOLD_*). bAfterMission: the host is on the Avenger with the
// guests of the mission it came back from; bGuestsAway: some of them have not rejoined; bCampaignOnItsWay: the campaign
// goes out to them or waits for their acknowledgement (CoopLink.CampaignOnItsWay).
static function int HoldKind(bool bAfterMission, bool bGuestsAway, bool bCampaignOnItsWay)
{
	if (!bAfterMission)
	{
		return HOLD_NONE;
	}
	if (bGuestsAway)
	{
		return HOLD_REJOIN;
	}
	return bCampaignOnItsWay ? HOLD_CAMPAIGN : HOLD_NONE;
}
