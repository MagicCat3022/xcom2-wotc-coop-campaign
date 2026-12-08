//---------------------------------------------------------------------------------------
//  FILE:    CoopNarrativeMgr.uc
//  PURPOSE: The game's narrative manager (UINarrativeMgr, replaced in XComEngine.ini) with the story movies of a co-op
//           campaign. A story movie that blocks the game (a Bink moment not played over gameplay: UIPlayMovie waits for
//           its end, up to 204 s for CIN_XP_ChosenCallToAction) plays on every machine at one moment
//           (CoopSharedMovie): its conversation waits for the start (Shared), plays the movie as the game does
//           (PlaySharedMovie), and goes on once the movie is over on every machine (EndShared).
//           The host back on the Avenger after a mission holds such a movie up to HoldCutsceneSeconds for the
//           mission's guests to rejoin, so that they see it too: the server reopens in the second the movie after
//           the first mission starts (run 20261129-162821-test_missionend-u1ad2iit), and the guests' connections came
//           in only after it. Then it holds the movie up to SendingSeconds more, until those guests have acknowledged
//           the campaign (HoldKind): the movie blocks the host's paced transfer.
//---------------------------------------------------------------------------------------
class CoopNarrativeMgr extends UINarrativeMgr;

const HOLD_NONE = 0;
const HOLD_REJOIN = 1;      // the mission's guests have not all rejoined
const HOLD_CAMPAIGN = 2;    // they are back, and the campaign goes out to them or waits for their acknowledgement

var XComNarrativeMoment Shared;       // the moment whose movie plays on every machine (CoopSharedMovie); its conversation waits for it
var bool bSharedMuffle;               // BeginConversation's bMuffleVOOnly for it
var int HeldSince;                    // clock seconds when the hold for the mission's guests began; 0 = none, -1 = over
var int HeldKind;                     // HOLD_* of the hold under way
var int KindSince;                    // clock seconds when it began; each kind has its own bound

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
	// the engine calls this again while the movie waits for the other machines (CheckForNextConversation, BeginNarrative)
	if (Shared == Moment)
	{
		return;
	}
	if (HoldForGuests(Moment))
	{
		SetTimer(1.0, false, 'BeginConversation', self);
		return;
	}
	if (!class'CoopSharedMovie'.static.Shares())
	{
		super.BeginConversation(bMuffleVOOnly);
		return;
	}
	Shared = Moment;
	bSharedMuffle = bMuffleVOOnly;
	class'CoopSharedMovie'.static.Request(Moment.strBink, AudioEventName(Moment), MovieFlags(Moment));
}

static function string AudioEventName(XComNarrativeMoment Moment)
{
	return Moment.BinkAudioEvent == none ? "" : string(Moment.BinkAudioEvent.Name);
}

static function int MovieFlags(XComNarrativeMoment Moment)
{
	return (Moment.DontStopAudioEventOnCompletion ? 0 : class'CoopSharedMovie'.const.FLAG_STOP_SOUND)
		| (Moment.bUseCinematicSoundClass ? class'CoopSharedMovie'.const.FLAG_CINEMATIC_SOUND : 0);
}

// The shared movie's moment has come on this machine (CoopSharedMovie.Play): the conversation's movie plays as
// UINarrativeMgr.BeginConversation plays a Bink that blocks the game, and its conversation stays until the movie is over
// on every machine (EndShared). False when the conversation is gone: the movie plays without it.
function bool PlaySharedMovie()
{
	local int SoundID;

	if (Shared == none || m_arrConversations.Length == 0 || m_arrConversations[0].NarrativeMoment != Shared)
	{
		return false;
	}
	if (Shared.bUseCinematicSoundClass)
	{
		StartCinematicSound();
	}
	NotifyConversationStarted(Shared);
	if (m_arrConversations[0].ConversationNode != none)
	{
		m_arrConversations[0].ConversationNode.Reset(m_arrConversations[0].ConversationNode.bModal);
	}
	if (bSharedMuffle)
	{
		MuffleVOOnly();
	}
	if (Shared.arrConversations.Length > 0)    // a mod's own sound for the movie
	{
		class'WorldInfo'.static.GetWorldInfo().PlaySound(SoundCue(DynamicLoadObject(string(Shared.arrConversations[0]), class'SoundCue')), true);
	}
	SoundID = XComPresentationLayerBase(Outer).UIPlayMovie(Shared.strBink, true, false, AudioEventName(Shared));
	if (!Shared.DontStopAudioEventOnCompletion)
	{
		class'WorldInfo'.static.GetWorldInfo().StopAkSound(SoundID);
	}
	return true;
}

// The shared movie is over on every machine, or it does not play (CoopSharedMovie): its conversation ends as after the
// game's own movie.
static function EndShared()
{
	local CoopNarrativeMgr Mgr;
	local XComNarrativeMoment Moment;

	Mgr = class'CoopSharedMovie'.static.Manager();
	if (Mgr == none || Mgr.Shared == none)
	{
		return;
	}
	Moment = Mgr.Shared;
	Mgr.Shared = none;
	if (Mgr.m_arrConversations.Length > 0 && Mgr.m_arrConversations[0].NarrativeMoment == Moment)
	{
		Mgr.EndCurrentConversation();
	}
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
