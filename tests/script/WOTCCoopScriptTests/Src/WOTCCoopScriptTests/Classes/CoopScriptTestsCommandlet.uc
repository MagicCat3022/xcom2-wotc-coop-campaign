//---------------------------------------------------------------------------------------
//  FILE:    CoopScriptTestsCommandlet.uc
//  PURPOSE: Runs the script tests that need no game template (coopkit.scriptunit):
//             XComGame.com run WOTCCoopScriptTests.CoopScriptTestsCommandlet [test=<name> ...]
//           Without test= it runs every test of Tests, in order (CoopScriptTest.RunTests logs the outcomes).
//           A commandlet's editor engine creates no history and none of the managers the game creates at its start
//           (XComEditorEngine.Init does not run): each test gets a new history, event manager, card manager and
//           network manager. Template managers have no script constructor (Engine.TemplateManagerMap): code that
//           looks a template up through one ends the process with an assert (an object created without its
//           template, as a loaded history's objects are; X2SitRepTemplateManager.IterateEffects). Those tests run
//           in the editor instead (CoopTemplateTests).
//---------------------------------------------------------------------------------------
class CoopScriptTestsCommandlet extends Commandlet;

var array< class<CoopScriptTest> > Tests;

event int Main(string Params)
{
	local array<string> Args, Names;
	local string Arg;

	ParseStringIntoArray(Params, Args, " ", true);
	foreach Args(Arg)
	{
		if (Left(Arg, 5) == "test=")
		{
			Names.AddItem(Mid(Arg, 5));
		}
	}
	return class'CoopScriptTest'.static.RunTests(Tests, Names) > 0 ? 1 : 0;
}

defaultproperties
{
	Tests.Add(class'CoopTest_ObjectivesNoCancel')
	Tests.Add(class'CoopTest_SweepInPlaceChange')
	Tests.Add(class'CoopTest_SweepShiftedObjects')
	Tests.Add(class'CoopTest_BreakthroughInFingerprint')
	Tests.Add(class'CoopTest_SquadGuestIntoHostSlot')
	Tests.Add(class'CoopTest_SquadOtherOwnerUndone')
	Tests.Add(class'CoopTest_SquadClaimUnowned')
	Tests.Add(class'CoopTest_BreakthroughDroppedWithoutBaton')
	Tests.Add(class'CoopTest_BreakthroughKeptByHolder')
	Tests.Add(class'CoopTest_BreakthroughOtherFrameKept')
	Tests.Add(class'CoopTest_AckLastCompletes')
	Tests.Add(class'CoopTest_AckStrayIgnored')
	Tests.Add(class'CoopTest_AckUnknownGuest')
	Tests.Add(class'CoopTest_RelayAckOutsideMission')
	Tests.Add(class'CoopTest_RelayAckAfterMissionAck')
	Tests.Add(class'CoopTest_LateMissionSendWaitsForLoader')
	Tests.Add(class'CoopTest_RelayAckBeforeMissionSend')
	Tests.Add(class'CoopTest_PacerBatches')
	Tests.Add(class'CoopTest_PacerStaleMark')
	Tests.Add(class'CoopTest_PacerConnectionClosed')
	Tests.Add(class'CoopTest_StrangerDropped')
	Tests.Add(class'CoopTest_StrangerCloseIgnored')
	Tests.Add(class'CoopTest_HelloKeepsGivenSlot')
	Tests.Add(class'CoopTest_HelloSkipsAwaitedSlot')
	Tests.Add(class'CoopTest_HelloTakenSlotNotReused')
	Tests.Add(class'CoopTest_JoinCountsPlayer')
	Tests.Add(class'CoopTest_HelloClaimantOfLiveSlotCounted')
	Tests.Add(class'CoopTest_HelloForgetsOtherCampaign')
	Tests.Add(class'CoopTest_RefusedJoinUncounted')
	Tests.Add(class'CoopTest_HelloClaimSilentHolder')
	Tests.Add(class'CoopTest_HelloClaimLiveHolder')
	Tests.Add(class'CoopTest_HungHolderConnectionClosed')
	Tests.Add(class'CoopTest_ModsAnswerDuringRollCall')
	Tests.Add(class'CoopTest_ClaimantLeftDuringRollCall')
	Tests.Add(class'CoopTest_HolderAnsweredThenLeft')
	Tests.Add(class'CoopTest_PacerSlotHandedOver')
	Tests.Add(class'CoopTest_RollCallAcrossMapChange')
	Tests.Add(class'CoopTest_ClaimOfLoadingHolder')
	Tests.Add(class'CoopTest_ClaimOfCrashedLoader')
	Tests.Add(class'CoopTest_RollCallWaitsForLoader')
	Tests.Add(class'CoopTest_RollCallCrashedLoader')
	Tests.Add(class'CoopTest_LoadFlagNotCarriedOver')
	Tests.Add(class'CoopTest_LoadFlagNotCarriedOverDay')
	Tests.Add(class'CoopTest_LoadWaitFoldedAge')
	Tests.Add(class'CoopTest_ClosedLoaderNotAwaited')
	Tests.Add(class'CoopTest_HeldHistoryNotToClaimant')
	Tests.Add(class'CoopTest_ResyncAttemptsBounded')
	Tests.Add(class'CoopTest_ResyncNoResultUncounted')
	Tests.Add(class'CoopTest_BatonTakenVoidsGrant')
	Tests.Add(class'CoopTest_GrantWaitsForHeldBatch')
	Tests.Add(class'CoopTest_ControlHolderFromActivity')
	Tests.Add(class'CoopTest_ResyncToastNamesGuests')
	Tests.Add(class'CoopTest_PlayerPanelScreens')
	Tests.Add(class'CoopTest_OwnGroupTurn')
	Tests.Add(class'CoopTest_MissionEnded')
	Tests.Add(class'CoopTest_KismetParcelCopies')
	Tests.Add(class'CoopTest_KismetOneSidedLevels')
	Tests.Add(class'CoopTest_KismetUnmatchedObject')
	Tests.Add(class'CoopTest_KismetCodeCollision')
	Tests.Add(class'CoopTest_DropWaitUntilWatching')
	Tests.Add(class'CoopTest_DropWaitTimeout')
	Tests.Add(class'CoopTest_DropWaitTakeOver')
	Tests.Add(class'CoopTest_LaunchWaitOnly')
	Tests.Add(class'CoopTest_LaunchWaitStartWithout')
	Tests.Add(class'CoopTest_PresenceSelected')
	Tests.Add(class'CoopTest_ChatEscapesHtml')
	Tests.Add(class'CoopTest_ReconnectPastMidnight')
	Tests.Add(class'CoopTest_DropAgainKeepsDeadline')
	Tests.Add(class'CoopTest_RecentHostsNewestFirst')
	Tests.Add(class'CoopTest_RecentHostsCapped')
	Tests.Add(class'CoopTest_RecentHostUnreached')
	Tests.Add(class'CoopTest_RecentHostSlotPerHost')
	Tests.Add(class'CoopTest_SaveTagCoopCampaign')
	Tests.Add(class'CoopTest_SaveTagOtherCampaign')
	Tests.Add(class'CoopTest_SaveTagPlayerOnce')
	Tests.Add(class'CoopTest_SaveTagWrittenInCoop')
	Tests.Add(class'CoopTest_HostAddressTailscale')
	Tests.Add(class'CoopTest_HostAddressVirtual')
	Tests.Add(class'CoopTest_RefusedSaveKeepsMerges')
	Tests.Add(class'CoopTest_MergeDuringSaveKept')
	Tests.Add(class'CoopTest_AddressAccepted')
	Tests.Add(class'CoopTest_AddressRefused')
	Tests.Add(class'CoopTest_ModDiffLists')
	Tests.Add(class'CoopTest_NoAnswerAfter20s')
	Tests.Add(class'CoopTest_LoadingStopLabel')
	Tests.Add(class'CoopTest_SquadSlotLine')
	Tests.Add(class'CoopTest_DifficultyInFingerprint')
	Tests.Add(class'CoopTest_SteamButtonSwitchOrInvite')
	Tests.Add(class'CoopTest_SteamButtonOneServer')
	Tests.Add(class'CoopTest_SteamButtonStarting')
	Tests.Add(class'CoopTest_SteamDropClosesConnection')
	Tests.Add(class'CoopTest_FeedEquipLine')
	Tests.Add(class'CoopTest_FeedItemArticles')
	Tests.Add(class'CoopTest_FeedListJoin')
	Tests.Add(class'CoopTest_FeedLoadoutWindow')
	Tests.Add(class'CoopTest_FeedLoadoutReplace')
	Tests.Add(class'CoopTest_FeedLoadoutPerSoldier')
	Tests.Add(class'CoopTest_FeedLoadoutClockReset')
	Tests.Add(class'CoopTest_FollowDropsOpenFrame')
	Tests.Add(class'CoopTest_FollowArmoryShownChanges')
	Tests.Add(class'CoopTest_FollowPromotionPopups')
	Tests.Add(class'CoopTest_FollowHeroScreenSeen')
	Tests.Add(class'CoopTest_RoomGreetingDropped')
	Tests.Add(class'CoopTest_RoomOwnVisitKept')
	Tests.Add(class'CoopTest_RoomOtherFrameKept')
	Tests.Add(class'CoopTest_RoomPsiLabAfterIntro')
	Tests.Add(class'CoopTest_RoomTrainingCenterAfterIntro')
	Tests.Add(class'CoopTest_RoomInfirmaryAfterIntro')
	Tests.Add(class'CoopTest_FollowMessageRoundTrip')
	Tests.Add(class'CoopTest_FollowWaitsForMerge')
	Tests.Add(class'CoopTest_FollowWantPendingFrames')
	Tests.Add(class'CoopTest_FollowPlanReopensAbove')
	Tests.Add(class'CoopTest_FollowPlanSelectsInPlace')
	Tests.Add(class'CoopTest_FollowTakeControl')
	Tests.Add(class'CoopTest_FollowHidesAsk')
	Tests.Add(class'CoopTest_FollowBatonStops')
	Tests.Add(class'CoopTest_FollowMirroredByInstance')
	Tests.Add(class'CoopTest_SquadControlsBelowSitreps')
	Tests.Add(class'CoopTest_ShortNameLimit')
	Tests.Add(class'CoopTest_TurnBannerName')
	Tests.Add(class'CoopTest_SoldierClickToastOnce')
	Tests.Add(class'CoopTest_ModListCapped')
	Tests.Add(class'CoopTest_ModRefusalToastNamed')
	Tests.Add(class'CoopTest_MissionChatKey')
	Tests.Add(class'CoopTest_LeavingGuestTakenOver')
	Tests.Add(class'CoopTest_HostMenuKeepsReconnect')
	Tests.Add(class'CoopTest_HostQuitEndsSession')
}
