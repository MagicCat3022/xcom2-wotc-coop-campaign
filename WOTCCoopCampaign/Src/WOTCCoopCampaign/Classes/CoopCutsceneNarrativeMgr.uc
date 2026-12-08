//---------------------------------------------------------------------------------------
//  FILE:    CoopCutsceneNarrativeMgr.uc
//  PURPOSE: Test runs only: the narrative manager CoopCutsceneSkip puts in place of the game's. A narrative
//           moment's movie (eNarrMoment_Bink) starts without UIPlayMovie's wait for its end, which blocks the
//           game for the movie's whole length, so CoopCutsceneSkip can stop it at its next poll. The
//           conversation then ends as after the movie (EndCurrentConversation runs its completion callback). Such a
//           movie blocks nothing, so it plays on this machine only (CoopNarrativeMgr shares the blocking ones).
//---------------------------------------------------------------------------------------
class CoopCutsceneNarrativeMgr extends CoopNarrativeMgr;

simulated function BeginConversation(optional bool bMuffleVOOnly = true)
{
	local XComNarrativeMoment Moment;
	local bool bOverGameplay;

	if (m_arrConversations.Length == 0 || m_arrConversations[0].NarrativeMoment.eType != eNarrMoment_Bink)
	{
		super.BeginConversation(bMuffleVOOnly);
		return;
	}
	// UIPlayMovie waits for the end of a movie unless its moment plays over gameplay
	Moment = m_arrConversations[0].NarrativeMoment;
	bOverGameplay = Moment.PlayBinkOverGameplay;
	Moment.PlayBinkOverGameplay = true;
	super.BeginConversation(bMuffleVOOnly);
	Moment.PlayBinkOverGameplay = bOverGameplay;
}
