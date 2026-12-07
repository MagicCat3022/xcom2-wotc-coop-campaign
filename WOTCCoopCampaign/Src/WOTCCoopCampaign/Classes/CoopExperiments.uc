//---------------------------------------------------------------------------------------
//  FILE:    CoopExperiments.uc
//  PURPOSE: Harness commands for the full-campaign experiments (single instance):
//           1. owner tag on soldiers survives a mission round trip;
//           2. splitting the XCom initiative group by owner gives one turn per player.
//           Every result line is logged with the 'CoopExp' tag.
//---------------------------------------------------------------------------------------
class CoopExperiments extends Actor;

// @watchturns: last initiative entry seen, and how long to keep watching
var int LastInitiativeID;
var float WatchLeft;
var float MissionStartLeft;   // @missionstart: seconds left to wait for the mission map
var float RulesLocLeft;       // @rulesloc: seconds left to keep logging
var Vector CamTestStart;      // @camtest: view point before panning
var int CamTestTicks;         // @camtest: key presses left
var int PendingLaunchID;      // @launch: the mission it launches (in a single-player campaign after the one-second pause)
var name LastAfterActionScreen;   // AfterAction: the screen it logged last

static function CoopExperiments EnsureSpawned(Actor Spawner)
{
	local CoopExperiments Exp;

	foreach Spawner.AllActors(class'CoopExperiments', Exp)
	{
		return Exp;
	}
	return Spawner.Spawn(class'CoopExperiments');
}

// Returns false for commands this class does not know.
function bool Run(string Cmd)
{
	local array<string> Args;
	local array<XComGameState_Unit> Soldiers;
	local CoopHostScreen HostScreen;

	if (Left(Cmd, 6) ~= "squad ")
	{
		FillSquad(int(Mid(Cmd, 6)));
	}
	else if (Cmd ~= "tagsquad")
	{
		TagSquad();
	}
	else if (Left(Cmd, 10) ~= "tagowners ")
	{
		TagOwners(Mid(Cmd, 10));
	}
	else if (Cmd ~= "tags")
	{
		LogTags();
	}
	else if (Left(Cmd, 10) ~= "pastkills ")
	{
		// "@pastkills SPEC N" (strategy): SPEC's soldier gets N kills on its record from before the mission, as the
		// game's sim combat gives them (XComGameState_Unit.SimGetKill), of units no history holds, and one earlier
		// mission to have got them in; the kill score for promotions (KillCount) stays
		Args = SplitString(Mid(Cmd, 10), " ", true);
		AddPastKills(Args[0], Args.Length > 1 ? int(Args[1]) : 1);
	}
	else if (Cmd ~= "missions")
	{
		LogMissions();
	}
	else if (Cmd ~= "spawnmission")
	{
		SpawnTestMission();
	}
	else if (Left(Cmd, 13) ~= "spawnmission ")
	{
		// "@spawnmission SOURCE [REWARD] [expires]": one mission of that source (HQ cheat SpawnMission); "expires": the
		// mission expires a day later
		Args = SplitString(Mid(Cmd, 13), " ", true);
		SpawnMissionOf(name(Args[0]), (Args.Length > 1) ? name(Args[1]) : 'Reward_Supplies', Args.Length > 2 && Args[2] ~= "expires");
	}
	else if (Left(Cmd, 12) ~= "tagbarracks ")
	{
		// "@tagbarracks P": every soldier not in the squad belongs to player P (reinforcement tests)
		TagBarracks(int(Mid(Cmd, 12)));
	}
	else if (Cmd ~= "avengerdefense")
	{
		// "@avengerdefense": a UFO and its Avenger defense mission, as XComGameState_UFO does when it catches the Avenger
		SpawnAvengerDefense();
	}
	else if (Cmd ~= "stronghold" || Left(Cmd, 11) ~= "stronghold ")
	{
		// "@stronghold [CHOSEN]": that Chosen's stronghold mission (HQ cheat SpawnChosenStrongholdMission); default: the first Chosen
		ChosenCheat(Mid(Cmd, 11), false);
	}
	else if (Cmd ~= "chosenassault" || Left(Cmd, 14) ~= "chosenassault ")
	{
		// "@chosenassault [CHOSEN]": that Chosen attacks the Avenger (HQ cheat TriggerChosenAvengerAssault)
		ChosenCheat(Mid(Cmd, 14), true);
	}
	else if (Left(Cmd, 7) ~= "launch ")
	{
		// "@launch SOURCE": launch the first available mission of that source
		LaunchFirstMission(name(Mid(Cmd, 7)));
	}
	else if (Cmd ~= "launch")
	{
		LaunchFirstMission();
	}
	else if (Cmd ~= "groups")
	{
		LogGroups();
	}
	else if (Cmd ~= "mprules")
	{
		LogMPRules();
	}
	else if (Cmd ~= "tacpause")
	{
		// open the tactical pause menu, check the world is paused a second later, close it
		XComPresentationLayer(XComPlayerController(GetALocalPlayerController()).Pres).UIPauseMenu();
		// a paused world stops this actor's timers too: the check runs on an actor that ticks while paused
		Spawn(class'CoopPauseProbe').SetTimer(1.0f, false, nameof(CheckPauseAndClose), self);
	}
	else if (Cmd ~= "netmode")
	{
		LogNetMode();
	}
	else if (Cmd ~= "netclose")
	{
		`XCOMNETMANAGER.Disconnect();
		`XCOMNETMANAGER.ResetConnectionData();
		`log("netclose done",, 'CoopExp');
		LogNetMode();
	}
	else if (Cmd ~= "split")
	{
		SplitXComGroup();
	}
	else if (Cmd ~= "actors")
	{
		LogActors();
	}
	else if (Cmd ~= "endturn")
	{
		`log("endturn result=" $ class'CoopHarness'.static.BoolStr(XComTacticalController(GetALocalPlayerController()).PerformEndTurn(ePlayerEndTurnType_PlayerInput)),, 'CoopExp');
	}
	else if (Left(Cmd, 11) ~= "watchturns ")
	{
		WatchLeft = float(Mid(Cmd, 11));
		LastInitiativeID = -1;
		SetTimer(0.25f, true, nameof(WatchTurns));
	}
	else if (Cmd ~= "afteraction")
	{
		AfterAction();
	}
	else if (Left(Cmd, 9) ~= "rulesloc ")
	{
		// "@rulesloc S": log where the tactical ruleset is, now and every 5 s for S seconds
		RulesLocLeft = float(Mid(Cmd, 9));
		LogRulesLoc();
		SetTimer(5.0f, true, nameof(LogRulesLocTick));
	}
	else if (Cmd ~= "movies")
	{
		`log("movies any=" $ class'CoopHarness'.static.BoolStr(class'XComEngine'.static.IsAnyMoviePlaying())
			@ "loading=" $ class'CoopHarness'.static.BoolStr(class'XComEngine'.static.IsLoadingMoviePlaying())
			@ "waiting=" $ class'CoopHarness'.static.BoolStr(class'XComEngine'.static.IsWaitingForMovie())
			@ "LogoSpin=" $ class'CoopHarness'.static.BoolStr(class'XComEngine'.static.IsMoviePlaying("CIN_XP_UI_LogoSpin.bk2"))
			@ "LogoSpinNoExt=" $ class'CoopHarness'.static.BoolStr(class'XComEngine'.static.IsMoviePlaying("CIN_XP_UI_LogoSpin"))
			@ "Black=" $ class'CoopHarness'.static.BoolStr(class'XComEngine'.static.IsMoviePlaying("1080_Black"))
			@ "Reaper=" $ class'CoopHarness'.static.BoolStr(class'XComEngine'.static.IsMoviePlaying("1080_XP_LoadingScreen_Reaper")),, 'CoopExp');
	}
	else if (Cmd ~= "stopmovie")
	{
		`log("stopmovie",, 'CoopExp');
		class'XComEngine'.static.StopCurrentMovie();
	}
	else if (Cmd ~= "missionstart")
	{
		// the drop-ship briefing waits for a key once the mission map has loaded; poll, then press it
		MissionStartLeft = 120.0f;
		SetTimer(0.5f, true, nameof(PollMissionStart));
	}
	else if (Cmd ~= "modinit")
	{
		class'CoopModCheck'.static.Init();
	}
	else if (Cmd ~= "mods")
	{
		class'CoopModCheck'.static.LogLocal();
	}
	else if (Cmd ~= "modsend")
	{
		class'CoopModCheck'.static.SendList();
	}
	else if (Cmd ~= "audit")
	{
		class'CoopModCheck'.static.AuditContent();
	}
	else if (Cmd ~= "roster")
	{
		MakeRoster();
	}
	else if (Left(Cmd, 9) ~= "putsquad ")
	{
		PutSquad(Mid(Cmd, 9));
	}
	else if (Cmd ~= "squadinfo")
	{
		LogSquad();
	}
	else if (Cmd ~= "squadshown")
	{
		LogSquadShown();
	}
	else if (Left(Cmd, 5) ~= "gate ")
	{
		class'CoopTacticalController'.default.bGateSelection = int(Mid(Cmd, 5)) != 0;
		`log("gate" @ class'CoopHarness'.static.BoolStr(class'CoopTacticalController'.default.bGateSelection)
			@ "controller=" $ GetALocalPlayerController().Class.Name,, 'CoopExp');
	}
	else if (Left(Cmd, 11) ~= "assignslot ")
	{
		Args = SplitString(Mid(Cmd, 11), " ", true);
		class'CoopHostActions'.static.AssignSquadSlot(int(Args[0]), int(Args[1]));
	}
	else if (Left(Cmd, 5) ~= "give ")
	{
		// "@give N P": the N-th soldier (GetSoldiers order) to player P (-1 = take back)
		Args = SplitString(Mid(Cmd, 5), " ", true);
		Soldiers = `XCOMHQ.GetSoldiers();
		if (int(Args[0]) < Soldiers.Length)
		{
			class'CoopHostActions'.static.GiveSoldier(Soldiers[int(Args[0])].ObjectID, int(Args[1]));
		}
	}
	else if (Left(Cmd, 8) ~= "players ")
	{
		class'CoopHostActions'.static.SetPlayerCount(int(Mid(Cmd, 8)));
	}
	else if (Left(Cmd, 10) ~= "connected ")
	{
		// host-side test aid: pretend the guest in this slot is connected
		class'CoopRole'.static.SlotConnected(int(Mid(Cmd, 10)), -1);
		`log("connected slots=" $ class'CoopRole'.default.ConnectedSlots.Length,, 'CoopExp');
	}
	else if (Left(Cmd, 10) ~= "hostrules ")
	{
		class'CoopGuestRights'.default.bHostDecidesCampaign = int(Mid(Cmd, 10)) != 0;
		`log("hostrules" @ class'CoopHarness'.static.BoolStr(class'CoopGuestRights'.default.bHostDecidesCampaign),, 'CoopExp');
	}
	else if (Left(Cmd, 7) ~= "armory ")
	{
		// "@armory N": open the Armory for the N-th soldier (GetSoldiers order), as clicking it does
		Soldiers = `XCOMHQ.GetSoldiers();
		if (int(Mid(Cmd, 7)) < Soldiers.Length)
		{
			`HQPRES.UIArmory_MainMenu(Soldiers[int(Mid(Cmd, 7))].GetReference());
		}
	}
	else if (Left(Cmd, 8) ~= "loadout ")
	{
		// "@loadout N": the N-th soldier's loadout screen (an edit screen: needs the baton)
		Soldiers = `XCOMHQ.GetSoldiers();
		if (int(Mid(Cmd, 8)) < Soldiers.Length)
		{
			`HQPRES.UIArmory_Loadout(Soldiers[int(Mid(Cmd, 8))].GetReference());
		}
	}
	else if (Cmd ~= "barracks")
	{
		// "@barracks": the Armory's soldier list, as the Armory room opens it
		`HQPRES.UIPersonnel_Armory();
	}
	else if (Left(Cmd, 10) ~= "hoststeam ")
	{
		// "@hoststeam 7779": the hosting dialog's "Invite a Steam friend", Steam sockets on that port
		class'CoopSteamJoin'.default.SteamPort = int(Mid(Cmd, 10));
		class'CoopMenu'.static.SteamFromAvenger();
	}
	else if (Cmd ~= "hostcopied")
	{
		// "@hostcopied": the open hosting dialog's copy button as after a click, without the copy: a lab run leaves the
		// clipboard of the PC's user alone
		HostScreen = CoopHostScreen(`SCREENSTACK.GetFirstInstanceOf(class'CoopHostScreen'));
		if (HostScreen != none)
		{
			HostScreen.ShowCopied();
		}
		`log("hostcopied dialog=" $ class'CoopHarness'.static.BoolStr(HostScreen != none),, 'CoopExp');
	}
	else if (Left(Cmd, 13) ~= "localaddress ")
	{
		// "@localaddress 192.168.1.20": the address the hosting dialog takes for this PC's (CoopMenu.LocalAddress); the
		// engine gives the lab PC's first address, which belongs to WSL's virtual adapter
		class'CoopMenu'.default.TestLocalAddress = Mid(Cmd, 13);
		`log("localaddress" @ class'CoopMenu'.default.TestLocalAddress,, 'CoopExp');
	}
	else if (Left(Cmd, 10) ~= "steamport ")
	{
		// "@steamport 7779": the port a later Steam server opens on (a lab pair's own port)
		class'CoopSteamJoin'.default.SteamPort = int(Mid(Cmd, 10));
		`log("steamport" @ class'CoopSteamJoin'.default.SteamPort,, 'CoopExp');
	}
	else if (Cmd ~= "steaminfo")
	{
		class'CoopSteamJoin'.static.LogState("probe");
	}
	else if (Left(Cmd, 13) ~= "connectsteam ")
	{
		// "@connectsteam steam.<server id> 7778": connect over Steam sockets, unless an accepted invite already
		// started a connection
		Args = SplitString(Mid(Cmd, 13), " ", true);
		if (class'CoopLink'.default.GuestHost != "")
		{
			`log("connectsteam: already connecting to" @ class'CoopLink'.default.GuestHost,, 'CoopExp');
		}
		else
		{
			`log("connectsteam host=" $ Args[0] @ "port=" $ Args[1],, 'CoopExp');
			class'CoopLink'.static.GuestConnect(Args[0], int(Args[1]), true);
		}
	}
	else if (Left(Cmd, 13) ~= "steamkickoff ")
	{
		SteamKickOff(Mid(Cmd, 13));
	}
	else if (Left(Cmd, 4) ~= "say ")
	{
		class'CoopChat'.static.Say(Mid(Cmd, 4));
	}
	else if (Left(Cmd, 9) ~= "joingate ")
	{
		class'CoopJoin'.default.bGateJoinOnMods = int(Mid(Cmd, 9)) != 0;
		`log("joingate" @ class'CoopHarness'.static.BoolStr(class'CoopJoin'.default.bGateJoinOnMods),, 'CoopExp');
	}
	else if (Cmd ~= "trysel")
	{
		TrySelectAll();
	}
	else if (Left(Cmd, 8) ~= "ownerof ")
	{
		// "@ownerof N": owner tag of the N-th soldier (GetSoldiers order), as this copy sees it
		Soldiers = `XCOMHQ.GetSoldiers();
		if (int(Mid(Cmd, 8)) < Soldiers.Length)
		{
			`log("ownerof" @ int(Mid(Cmd, 8)) @ "id=" $ Soldiers[int(Mid(Cmd, 8))].ObjectID @ "owner=" $ OwnerOf(Soldiers[int(Mid(Cmd, 8))]),, 'CoopExp');
		}
	}
	else if (Cmd ~= "squadselect")
	{
		OpenSquadSelect();
	}
	else if (Cmd ~= "camtest")
	{
		CamTest();
	}
	else if (Cmd ~= "ironman")
	{
		SetIronman();
	}
	else if (Cmd ~= "difficulty")
	{
		`log("difficulty now=" $ class'XComGameState_CampaignSettings'.static.GetCampaignDifficultyFromSettings(),, 'CoopExp');
	}
	else if (Left(Cmd, 11) ~= "difficulty ")
	{
		SetDifficulty(int(Mid(Cmd, 11)));
	}
	else if (Left(Cmd, 7) ~= "asslot ")
	{
		// play as this player slot from now on (single-instance tests)
		class'CoopRole'.default.LocalSlotOverride = int(Mid(Cmd, 7));
		`log("asslot" @ class'CoopRole'.static.LocalSlot(),, 'CoopExp');
	}
	else
	{
		return false;
	}
	return true;
}

// "@steamkickoff <game server id, hex>": set the lobby's game server, as the host's lobby does when a second member
// joins it ("Kicking off game"). One Steam account in two games never fires that join, and script cannot read the
// host's game server id (the log's "Steam game server UID" line has it). Any game of the lobby owner's account may
// call it, so the guest copy does.
function SteamKickOff(string ServerIdHex)
{
	local OnlineSubsystem OSS;
	local OnlineGameInterfaceXCom LobbyGame;
	local UniqueNetId ServerId;
	local bool bParsed, bSet;

	OSS = class'GameEngine'.static.GetOnlineSubsystem();
	LobbyGame = OnlineGameInterfaceXCom(OSS.GameInterface);
	bParsed = class'OnlineSubsystem'.static.StringToUniqueNetId(ServerIdHex, ServerId);
	// returns false even when Steam takes it (run 20261129-234139: the lobby's members got OnSteamLobbyGameCreated)
	bSet = bParsed && LobbyGame.SetLobbyServer(LobbyGame.CurrentLobbyId, ServerId, "");
	`log("steamkickoff gameserver=" $ OnlineSubsystemSteamworks(OSS).UniqueNetIdToInt64(ServerId)
		@ "parsed=" $ class'CoopHarness'.static.BoolStr(bParsed) @ "set=" $ class'CoopHarness'.static.BoolStr(bSet),, 'CoopExp');
}

//---------------------------------------------------------------------------------------
// Strategy

static function int OwnerOf(XComGameState_Unit Unit)
{
	return class'CoopOwnership'.static.OwnerOf(Unit);
}

// "@putsquad <slot> <n>": put the n-th soldier (GetSoldiers order) into squad slot <slot> with an
// ordinary frame, as the squad screen's ChangeSlot does. CoopSquadRules may undo it.
function PutSquad(string Args)
{
	local array<string> Parts;
	local XComGameState NewGameState;
	local XComGameState_HeadquartersXCom XComHQ;
	local array<XComGameState_Unit> Soldiers;
	local int Slot, N;

	ParseStringIntoArray(Args, Parts, " ", true);
	Slot = int(Parts[0]);
	N = int(Parts[1]);
	Soldiers = `XCOMHQ.GetSoldiers();
	if (N < 0 || N >= Soldiers.Length)
	{
		`log("putsquad: no soldier" @ N,, 'CoopExp');
		return;
	}
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Coop experiment: put soldier in squad slot");
	XComHQ = XComGameState_HeadquartersXCom(NewGameState.ModifyStateObject(class'XComGameState_HeadquartersXCom', `XCOMHQ.ObjectID));
	if (XComHQ.Squad.Length <= Slot)
	{
		XComHQ.Squad.Length = Slot + 1;
	}
	XComHQ.Squad[Slot] = Soldiers[N].GetReference();
	`log("putsquad slot=" $ Slot @ "unit=" $ Soldiers[N].ObjectID @ "localSlot=" $ class'CoopRole'.static.LocalSlot(),, 'CoopExp');
	`GAMERULES.SubmitGameState(NewGameState);
	LogSquad();
}

function LogSquad()
{
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_CoopCampaign Coop;
	local string Line;
	local int i;

	XComHQ = `XCOMHQ;
	Coop = class'XComGameState_CoopCampaign'.static.Get();
	for (i = 0; i < XComHQ.Squad.Length; i++)
	{
		Line @= i $ ":" $ XComHQ.Squad[i].ObjectID $ "/slotOwner=" $ ((Coop != none) ? string(Coop.OwnerOfSquadSlot(i)) : "-")
			$ "/unitOwner=" $ OwnerOf(XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(XComHQ.Squad[i].ObjectID)));
	}
	`log("squad" @ Line,, 'CoopExp');
}

// "@squadshown": for each soldier on the open Squad Select, the utility items its slot shows (each item image, "-" for
// an empty slot) and the ones the soldier holds in the history
function LogSquadShown()
{
	local UISquadSelect Squad;
	local UISquadSelect_ListItem Item;
	local UISquadSelect_UtilityItem Utility;
	local XComGameState_Unit Unit;
	local XComGameState_Item Held;
	local array<XComGameState_Item> Items;
	local string Shown, Holds;
	local int i, j;

	Squad = UISquadSelect(`SCREENSTACK.GetFirstInstanceOf(class'UISquadSelect'));
	if (Squad == none || Squad.m_kSlotList == none)
	{
		`log("squad select shows: no Squad Select",, 'CoopExp');
		return;
	}
	for (i = 0; i < Squad.m_kSlotList.ItemCount; i++)
	{
		Item = UISquadSelect_ListItem(Squad.m_kSlotList.GetItem(i));
		Unit = Item != none ? XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Item.GetUnitRef().ObjectID)) : none;
		if (Unit == none)
		{
			continue;
		}
		Shown = "";
		for (j = 0; Item.UtilitySlots != none && j < Item.UtilitySlots.ItemCount; j++)
		{
			Utility = UISquadSelect_UtilityItem(Item.UtilitySlots.GetItem(j));
			if (Utility != none && Utility.SlotType == eInvSlot_Utility)
			{
				Shown $= (Shown != "" ? "," : "") $ (Utility.Image.bIsVisible ? Utility.Image.ImagePath : "-");
			}
		}
		Holds = "";
		Items = class'UIUtilities_Strategy'.static.GetEquippedItemsInSlot(Unit, eInvSlot_Utility);
		foreach Items(Held)
		{
			Holds $= (Holds != "" ? "," : "") $ Held.GetMyTemplate().strImage;
		}
		`log("squad select shows unit" @ Unit.ObjectID $ ": utility=[" $ Shown $ "] holds=[" $ Holds $ "]",, 'CoopExp');
	}
}

// Create (or update) the campaign's co-op object with the default split for the current max squad size.
function MakeRoster()
{
	local XComGameState NewGameState;
	local XComGameState_CoopCampaign Coop;
	local int Size;

	Size = 4;   // fixed for tests: the debug campaign's max squad size is not known in advance
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Coop: roster");
	Coop = class'XComGameState_CoopCampaign'.static.GetForChange(NewGameState);
	Coop.SetDefaultSquadSplit(Size);
	`GAMERULES.SubmitGameState(NewGameState);
	`log("roster maxSquad=" $ Size @ Coop.Describe(),, 'CoopExp');
}

// Gives the campaign one of the Guerrilla Tactics School's squad size unlocks, at no cost.
function UnlockSquadSize(XComGameState_HeadquartersXCom XComHQ, XComGameState NewGameState, name UnlockName)
{
	local X2SoldierUnlockTemplate Unlock;

	Unlock = X2SoldierUnlockTemplate(class'X2StrategyElementTemplateManager'.static.GetStrategyElementTemplateManager().FindStrategyElementTemplate(UnlockName));
	if (Unlock != none)
	{
		XComHQ.AddSoldierUnlockTemplate(NewGameState, Unlock, true);
	}
}

// "@squad N": the first N soldiers that can go on a mission make the squad (the unlocks of a squad over 4 included).
function FillSquad(int Count)
{
	local XComGameState NewGameState;
	local XComGameState_HeadquartersXCom XComHQ;
	local array<XComGameState_Unit> Soldiers;
	local XComGameState_Unit Unit;

	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Coop experiment: fill squad");
	XComHQ = XComGameState_HeadquartersXCom(NewGameState.ModifyStateObject(class'XComGameState_HeadquartersXCom', `XCOMHQ.ObjectID));
	// a squad over the usual size needs the Guerrilla Tactics School's squad size unlocks, or Squad Select cuts it back
	if (Count > class'X2StrategyGameRulesetDataStructures'.default.m_iMaxSoldiersOnMission)
	{
		UnlockSquadSize(XComHQ, NewGameState, 'SquadSizeIUnlock');
	}
	if (Count > class'X2StrategyGameRulesetDataStructures'.default.m_iMaxSoldiersOnMission + 1)
	{
		UnlockSquadSize(XComHQ, NewGameState, 'SquadSizeIIUnlock');
	}
	XComHQ.Squad.Length = 0;
	Soldiers = XComHQ.GetSoldiers();
	foreach Soldiers(Unit)
	{
		if (XComHQ.Squad.Length < Count && Unit.CanGoOnMission())
		{
			XComHQ.Squad.AddItem(Unit.GetReference());
		}
	}
	`GAMERULES.SubmitGameState(NewGameState);
	`log("squad size=" $ XComHQ.Squad.Length @ "asked=" $ Count,, 'CoopExp');
}

// First half of the squad -> slot 0 (host), the rest -> slot 1 (guest).
function TagSquad()
{
	local XComGameState NewGameState;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Unit Unit;
	local int i, Half;

	XComHQ = `XCOMHQ;
	Half = (XComHQ.Squad.Length + 1) / 2;
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Coop experiment: tag squad owners");
	for (i = 0; i < XComHQ.Squad.Length; i++)
	{
		Unit = XComGameState_Unit(NewGameState.ModifyStateObject(class'XComGameState_Unit', XComHQ.Squad[i].ObjectID));
		class'CoopOwnership'.static.SetOwner(Unit, (i < Half) ? 0 : 1);
	}
	`GAMERULES.SubmitGameState(NewGameState);
	`log("tagged" @ XComHQ.Squad.Length @ "half=" $ Half,, 'CoopExp');
	LogTags();
}

function TagBarracks(int Slot)
{
	local XComGameState NewGameState;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Unit Unit;
	local StateObjectReference Ref;
	local int Count;

	XComHQ = `XCOMHQ;
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Coop experiment: tag barracks owners");
	foreach XComHQ.Crew(Ref)
	{
		Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Ref.ObjectID));
		if (Unit == none || !Unit.IsSoldier() || XComHQ.Squad.Find('ObjectID', Ref.ObjectID) != INDEX_NONE)
		{
			continue;
		}
		Unit = XComGameState_Unit(NewGameState.ModifyStateObject(class'XComGameState_Unit', Ref.ObjectID));
		class'CoopOwnership'.static.SetOwner(Unit, Slot);
		Count++;
	}
	`GAMERULES.SubmitGameState(NewGameState);
	`log("tagbarracks owner=" $ Slot @ "count=" $ Count,, 'CoopExp');
}

function AddPastKills(string Spec, int Kills)
{
	local XComGameState NewGameState;
	local XComGameState_Unit Unit;
	local StateObjectReference Gone;
	local int i;

	Unit = class'CoopContentTests'.static.FindUnit(Spec);
	if (Unit == none)
	{
		`log("pastkills: no unit" @ Spec,, 'CoopExp');
		return;
	}
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Coop experiment: past kills");
	Unit = XComGameState_Unit(NewGameState.ModifyStateObject(class'XComGameState_Unit', Unit.ObjectID));
	for (i = 0; i < Kills; i++)
	{
		Unit.SimGetKill(Gone);
	}
	Unit.iNumMissions++;
	`GAMERULES.SubmitGameState(NewGameState);
	`log("pastkills unit=" $ Unit.ObjectID @ "owner=" $ class'CoopOwnership'.static.OwnerOf(Unit) @ "kills=" $ Unit.GetNumKills()
		@ "missions=" $ Unit.GetNumMissions(),, 'CoopExp');
}

// "@tagowners 0 0 1 2": owner of each squad soldier in order (3-4 player tests).
function TagOwners(string Args)
{
	local XComGameState NewGameState;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Unit Unit;
	local array<string> Owners;
	local int i;

	XComHQ = `XCOMHQ;
	Owners = SplitString(Args, " ", true);
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Coop experiment: tag squad owners");
	for (i = 0; i < XComHQ.Squad.Length && i < Owners.Length; i++)
	{
		Unit = XComGameState_Unit(NewGameState.ModifyStateObject(class'XComGameState_Unit', XComHQ.Squad[i].ObjectID));
		class'CoopOwnership'.static.SetOwner(Unit, int(Owners[i]));
	}
	`GAMERULES.SubmitGameState(NewGameState);
	`log("tagowners" @ Args,, 'CoopExp');
	LogTags();
}

// Strategy: every soldier with a tag or in the squad. Tactical: every XCom unit.
function LogTags()
{
	local XComGameStateHistory History;
	local XComGameState_Unit Unit;
	local XComGameState_HeadquartersXCom XComHQ;
	local string Line;
	local int Count;

	History = `XCOMHISTORY;
	XComHQ = XComGameState_HeadquartersXCom(History.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersXCom', true));
	foreach History.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		if (!Unit.IsSoldier())
		{
			continue;
		}
		if (OwnerOf(Unit) < 0 && (XComHQ == none || XComHQ.Squad.Find('ObjectID', Unit.ObjectID) == INDEX_NONE))
		{
			continue;
		}
		Line @= Unit.ObjectID $ "=" $ OwnerOf(Unit);
		Count++;
	}
	`log("tags count=" $ Count @ "map=" $ WorldInfo.GetMapName() @ "units=" $ Line,, 'CoopExp');
}

function LogMissions()
{
	local XComGameState_MissionSite Mission;

	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_MissionSite', Mission)
	{
		`log("mission id=" $ Mission.ObjectID @ "source=" $ Mission.Source @ "available=" $ class'CoopHarness'.static.BoolStr(Mission.Available)
			@ "type=" $ Mission.GeneratedMission.Mission.sType,, 'CoopExp');
	}
}

static function int CountLaunchableMissions()
{
	local XComGameState_MissionSite Mission;
	local int Count;

	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_MissionSite', Mission)
	{
		if (Mission.Available && Mission.GetMissionSource().bRequiresSkyrangerTravel && Mission.Source != 'MissionSource_Final')
		{
			Count++;
		}
	}
	return Count;
}

// The HQ cheat SpawnMission, called directly, with a check and a second mission source if nothing appeared
// (the console line "SpawnMission ..." silently added nothing in one run).
function SpawnTestMission()
{
	local XComHeadquartersCheatManager Cheats;
	local int Before;

	Cheats = XComHeadquartersCheatManager(GetALocalPlayerController().CheatManager);
	Before = CountLaunchableMissions();
	if (Cheats == none)
	{
		`log("spawnmission: no HQ cheat manager (" $ GetALocalPlayerController().CheatManager $ ")",, 'CoopExp');
		return;
	}
	Cheats.SpawnMission('MissionSource_GuerillaOp', 'Reward_Supplies');
	if (CountLaunchableMissions() <= Before)
	{
		Cheats.SpawnMission('MissionSource_Council', 'Reward_Supplies');
	}
	`log("spawnmission launchable before=" $ Before @ "after=" $ CountLaunchableMissions(),, 'CoopExp');
}

function SpawnMissionOf(name Source, name Reward, optional bool bExpires)
{
	local XComHeadquartersCheatManager Cheats;
	local XComGameState_MissionSite Mission;
	local int Before, After;

	Cheats = XComHeadquartersCheatManager(GetALocalPlayerController().CheatManager);
	if (Cheats == none)
	{
		`log("spawnmission: no HQ cheat manager",, 'CoopExp');
		return;
	}
	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_MissionSite', Mission)
	{
		if (Mission.Source == Source && Mission.Available)
		{
			Before++;
		}
	}
	Cheats.SpawnMission(Source, Reward, bExpires);
	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_MissionSite', Mission)
	{
		if (Mission.Source == Source && Mission.Available)
		{
			After++;
			`log("spawnmission source=" $ Source @ "id=" $ Mission.ObjectID @ "type=" $ Mission.GeneratedMission.Mission.sType
				@ "skyranger=" $ class'CoopHarness'.static.BoolStr(Mission.GetMissionSource().bRequiresSkyrangerTravel)
				@ "expires=" $ class'CoopHarness'.static.BoolStr(Mission.Expiring),, 'CoopExp');
		}
	}
	`log("spawnmission" @ Source @ "reward=" $ Reward @ "before=" $ Before @ "after=" $ After,, 'CoopExp');
}

// The path a player takes: PrepareTacticalBattle (as MissionSite.SelectSquad does), then
// ConfirmMission (as reaching the mission with the Skyranger does). Squad must be filled first.
function LaunchFirstMission(optional name Source)
{
	local XComGameState_MissionSite Mission, Pick;

	if (Source == 'MissionSource_Final')
	{
		RevealFortress();
	}
	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_MissionSite', Mission)
	{
		if (Source != '' && Mission.Source != Source)
		{
			continue;
		}
		// missions without a Skyranger flight (an Avenger attack, the final mission: the Avenger flies there) and
		// the final mission (it ends the campaign) are only picked when asked for by source
		if (Mission.Available && (Source != '' || Mission.Source != 'MissionSource_Final')
			&& (Mission.GetMissionSource().bRequiresSkyrangerTravel || Source != ''))
		{
			Pick = Mission;
			break;
		}
	}
	if (Pick == none)
	{
		`log("launch: no available mission",, 'CoopExp');
		return;
	}
	`log("launch id=" $ Pick.ObjectID @ "source=" $ Pick.Source @ "squad=" $ `XCOMHQ.Squad.Length,, 'CoopExp');
	PendingLaunchID = Pick.ObjectID;
	// A co-op campaign's launch waits for the world's pause itself (CoopStrategy), as a player's does. In a
	// single-player campaign the bot launches from the Avenger while its matinees play; a player launches after the
	// Skyranger flight from the Geoscape. One host crashed in that unload (mission3-20261115: XCom2.exe+0x6d0695, the
	// Wwise race of CoopDeparture's header). There the bot pauses the world as CoopDeparture does: no new sounds
	// posted, the launch one second later (bAlwaysTick).
	if (class'CoopStrategy'.static.HoldsLaunch())
	{
		FinishLaunch();
		return;
	}
	if (WorldInfo.Pauser == none && GetALocalPlayerController() != none && GetALocalPlayerController().PlayerReplicationInfo != none)
	{
		WorldInfo.Pauser = GetALocalPlayerController().PlayerReplicationInfo;
	}
	SetTimer(1.0, false, nameof(FinishLaunch));
}

// The fortress mission exists from the campaign's first objective on (CreatePreplacedGoldenPathMissions), not
// available. The Avatar project's reveal makes it available (X2StrategyElement_DefaultObjectives
// CameraLookAtFortressOpenUI: AlienHQ.MakeFortressAvailable); the same here, without the camera and the mission
// screen.
function RevealFortress()
{
	local XComGameState NewGameState;
	local XComGameState_HeadquartersAlien AlienHQ;
	local XComGameState_MissionSite Fortress;

	AlienHQ = XComGameState_HeadquartersAlien(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersAlien'));
	Fortress = AlienHQ.GetFortressMission();
	if (Fortress == none || Fortress.Available)
	{
		`log("launch: fortress" @ (Fortress == none ? "missing" : "already available id=" $ Fortress.ObjectID),, 'CoopExp');
		return;
	}
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Coop test: reveal the fortress");
	AlienHQ = XComGameState_HeadquartersAlien(NewGameState.ModifyStateObject(class'XComGameState_HeadquartersAlien', AlienHQ.ObjectID));
	AlienHQ.MakeFortressAvailable(NewGameState);
	`GAMERULES.SubmitGameState(NewGameState);
	`log("launch: fortress made available id=" $ Fortress.ObjectID,, 'CoopExp');
}

function FinishLaunch()
{
	local XComGameState_MissionSite Pick;

	Pick = XComGameState_MissionSite(`XCOMHISTORY.GetGameStateForObjectID(PendingLaunchID));
	`log("launch now id=" $ PendingLaunchID @ "paused=" $ class'CoopHarness'.static.BoolStr(WorldInfo.Pauser != none),, 'CoopExp');
	if (Pick == none)
	{
		return;
	}
	`GAME.PrepareTacticalBattle(Pick.ObjectID);
	if (XComGameState_MissionSiteAvengerAttack(Pick) != none)
	{
		// what the defense's squad screen does when it closes: squad on board, then ConfirmMission
		XComGameState_MissionSiteAvengerAttack(Pick).SquadSelectionCompleted();
	}
	else
	{
		Pick.ConfirmMission();
	}
}

// "@stronghold [CHOSEN]" / "@chosenassault [CHOSEN]": the HQ cheats for a Chosen's stronghold mission and for a
// Chosen's attack on the Avenger. CHOSEN is a Chosen template name; empty picks the first Chosen of the campaign.
function ChosenCheat(string ChosenArg, bool bAssault)
{
	local XComHeadquartersCheatManager Cheats;
	local XComGameState_AdventChosen Chosen;
	local XComGameState_MissionSite Mission;
	local name ChosenName, Source;
	local string All;

	Cheats = XComHeadquartersCheatManager(GetALocalPlayerController().CheatManager);
	if (Cheats == none)
	{
		`log("chosen cheat: no HQ cheat manager",, 'CoopExp');
		return;
	}
	ChosenName = name(ChosenArg);
	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_AdventChosen', Chosen)
	{
		All @= string(Chosen.GetMyTemplateName());
		if (ChosenArg == "" && ChosenName == '')
		{
			ChosenName = Chosen.GetMyTemplateName();
		}
	}
	`log("chosen cheat: chosen in campaign:" $ All $ "; using" @ ChosenName,, 'CoopExp');
	if (bAssault)
	{
		Source = 'MissionSource_ChosenAvengerAssault';
		Cheats.TriggerChosenAvengerAssault(ChosenName);
	}
	else
	{
		Source = 'MissionSource_ChosenStronghold';
		Cheats.SpawnChosenStrongholdMission(ChosenName);
	}
	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_MissionSite', Mission)
	{
		if (Mission.Source == Source)
		{
			`log("chosen cheat: mission id=" $ Mission.ObjectID @ "source=" $ Source @ "available=" $ class'CoopHarness'.static.BoolStr(Mission.Available)
				@ "type=" $ Mission.GeneratedMission.Mission.sType,, 'CoopExp');
		}
	}
}

// "@avengerdefense": the SpawnUFO cheat's UFO, then its CreateAvengerDefenseMission in the Avenger's region
// (what XComGameState_UFO.Update does when the interception succeeds, without the chase on the map).
function SpawnAvengerDefense()
{
	local XComGameState NewGameState;
	local XComGameState_UFO UFOState;
	local XComGameState_MissionSiteAvengerDefense Mission;

	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Coop test: spawn UFO");
	UFOState = XComGameState_UFO(NewGameState.CreateNewStateObject(class'XComGameState_UFO'));
	UFOState.PostCreateInit(NewGameState, false);
	`GAMERULES.SubmitGameState(NewGameState);
	Mission = UFOState.CreateAvengerDefenseMission(`XCOMHQ.Region);
	if (Mission == none)
	{
		`log("avengerdefense: no mission created",, 'CoopExp');
		return;
	}
	Mission = XComGameState_MissionSiteAvengerDefense(`XCOMHISTORY.GetGameStateForObjectID(Mission.ObjectID));
	`log("avengerdefense ufo=" $ UFOState.ObjectID @ "mission=" $ Mission.ObjectID @ "source=" $ Mission.Source
		@ "type=" $ Mission.GeneratedMission.Mission.sType @ "available=" $ class'CoopHarness'.static.BoolStr(Mission.Available),, 'CoopExp');
}

// "@ironman": turn Ironman on for this campaign (as the new-campaign screen's toggle does), one ordinary frame.
function SetIronman()
{
	local XComGameState NewGameState;
	local XComGameState_CampaignSettings Settings;

	Settings = XComGameState_CampaignSettings(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_CampaignSettings'));
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Coop test: ironman");
	Settings = XComGameState_CampaignSettings(NewGameState.ModifyStateObject(class'XComGameState_CampaignSettings', Settings.ObjectID));
	Settings.SetIronmanEnabled(true);
	`GAMERULES.SubmitGameState(NewGameState);
	`log("ironman on=" $ class'CoopHarness'.static.BoolStr(Settings.bIronmanEnabled),, 'CoopExp');
}

// "@difficulty N": the campaign's difficulty set to N (0 Easy to 3 Impossible) by the frame the pause menu's Change
// Difficulty submits in a running game (UIShellDifficulty.OnDifficultyConfirm), then the DLCs' OnDifficultyChanged.
function SetDifficulty(int Level)
{
	local XComGameState NewGameState;
	local XComGameState_CampaignSettings Settings;
	local array<X2DownloadableContentInfo> DLCInfos;
	local int i;

	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Changing User-Selected Difficulty to " $ Level);
	Settings = XComGameState_CampaignSettings(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_CampaignSettings'));
	Settings = XComGameState_CampaignSettings(NewGameState.ModifyStateObject(class'XComGameState_CampaignSettings', Settings.ObjectID));
	Settings.SetDifficulty(Level, class'UIShellDifficulty'.default.DifficultyConfigurations[Level].TacticalDifficulty,
		class'UIShellDifficulty'.default.DifficultyConfigurations[Level].StrategyDifficulty,
		class'UIShellDifficulty'.default.DifficultyConfigurations[Level].GameLength, true);
	`GAMERULES.SubmitGameState(NewGameState);
	DLCInfos = `ONLINEEVENTMGR.GetDLCInfos(false);
	for (i = 0; i < DLCInfos.Length; i++)
	{
		DLCInfos[i].OnDifficultyChanged();
	}
	`log("difficulty set=" $ Level @ "now=" $ class'XComGameState_CampaignSettings'.static.GetCampaignDifficultyFromSettings(),, 'CoopExp');
}

// "@squadselect": the squad screen for the first available mission, as MissionSite.SelectSquad opens it.
function OpenSquadSelect()
{
	local XComGameState_MissionSite Mission, Pick;

	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_MissionSite', Mission)
	{
		if (Mission.Available && Mission.GetMissionSource().bRequiresSkyrangerTravel && Mission.Source != 'MissionSource_Final')
		{
			Pick = Mission;
			break;
		}
	}
	if (Pick == none)
	{
		`log("squadselect: no available mission",, 'CoopExp');
		return;
	}
	`GAME.PrepareTacticalBattle(Pick.ObjectID);
	`HQPRES.UISquadSelect();
	`log("squadselect mission=" $ Pick.ObjectID,, 'CoopExp');
}

//---------------------------------------------------------------------------------------
// "@camtest": pan the camera with the keyboard (D held for 2 s, through the input object's current state, as a
// key press would arrive) and log how far the view moved. While watching another player's turn the input is in
// the multiplayer "inactive" state, which still lets the camera move.

function Vector ViewLocation()
{
	local Vector Loc;
	local Rotator Rot;

	GetALocalPlayerController().GetPlayerViewPoint(Loc, Rot);
	return Loc;
}

function string InputStateName()
{
	local PlayerController PC;

	PC = GetALocalPlayerController();
	return (PC.PlayerInput != none) ? string(PC.PlayerInput.GetStateName()) : "none";
}

function CamTest()
{
	CamTestStart = ViewLocation();
	CamTestTicks = 20;
	`log("camtest start input=" $ InputStateName() @ "watching=" $ class'CoopHarness'.static.BoolStr(`REPLAY != none && `REPLAY.bInReplay)
		@ "at=" $ CamTestStart,, 'CoopExp');
	SetTimer(0.1f, true, nameof(CamTestTick));
}

function CamTestTick()
{
	local XComTacticalInput TacInput;

	TacInput = XComTacticalInput(GetALocalPlayerController().PlayerInput);
	if (TacInput != none)
	{
		TacInput.Key_D(class'UIUtilities_Input'.const.FXS_ACTION_PRESS);
	}
	if (--CamTestTicks > 0)
	{
		return;
	}
	ClearTimer(nameof(CamTestTick));
	`log("camtest done input=" $ InputStateName() @ "watching=" $ class'CoopHarness'.static.BoolStr(`REPLAY != none && `REPLAY.bInReplay)
		@ "moved=" $ int(VSize(ViewLocation() - CamTestStart)),, 'CoopExp');
}

function LogRulesLocTick()
{
	RulesLocLeft -= 5.0f;
	LogRulesLoc();
	if (RulesLocLeft <= 0)
	{
		ClearTimer(nameof(LogRulesLocTick));
	}
}

// Ruleset class and state, where its state code waits (CoopTacticalRuleset only), visualizer and movies.
function LogRulesLoc()
{
	local X2GameRuleset Rules;
	local XComPlayerController PC;
	local string Where;

	Rules = `XCOMGAME.GameRuleset;
	PC = XComPlayerController(GetALocalPlayerController());
	if (CoopTacticalRuleset(Rules) != none)
	{
		Where = CoopTacticalRuleset(Rules).WhereWaiting();
	}
	`log("rulesloc class=" $ ((Rules != none) ? string(Rules.Class.Name) : "none") @ "state=" $ ((Rules != none) ? string(Rules.GetStateName()) : "-")
		@ "where=" $ Where
		@ "visBusy=" $ class'CoopHarness'.static.BoolStr(class'XComGameStateVisualizationMgr'.static.VisualizerBusy())
		@ "visTree=" $ class'CoopHarness'.static.BoolStr(`XCOMVISUALIZATIONMGR != none && `XCOMVISUALIZATIONMGR.VisualizationTree != none)
		@ "movie=" $ class'CoopHarness'.static.BoolStr(class'XComEngine'.static.IsAnyMoviePlaying())
		@ "loadingMovie=" $ class'CoopHarness'.static.BoolStr(class'XComEngine'.static.IsLoadingMoviePlaying())
		@ "travelProcessed=" $ class'CoopHarness'.static.BoolStr(PC != none && PC.bProcessedTravelDestinationLoaded)
		@ "screen=" $ ((`SCREENSTACK != none && `SCREENSTACK.GetCurrentScreen() != none) ? string(`SCREENSTACK.GetCurrentScreen().Class.Name) : "none"),, 'CoopExp');
}

// What any key does on the loaded drop-ship briefing (XComInputBase): CleanupDropshipStart.
function PollMissionStart()
{
	local XComPlayerController PC;

	PC = XComPlayerController(GetALocalPlayerController());
	MissionStartLeft -= 0.5f;
	if (PC != none && PC.bSeamlessTravelDestinationLoaded && !PC.bProcessedTravelDestinationLoaded)
	{
		ClearTimer(nameof(PollMissionStart));
		`log("missionstart: map loaded, leaving the drop-ship briefing",, 'CoopExp');
		PC.CleanupDropshipStart();
	}
	else if (MissionStartLeft <= 0)
	{
		ClearTimer(nameof(PollMissionStart));
		`log("missionstart: TIMEOUT (loaded=" $ class'CoopHarness'.static.BoolStr(PC != none && PC.bSeamlessTravelDestinationLoaded)
			@ "processed=" $ class'CoopHarness'.static.BoolStr(PC != none && PC.bProcessedTravelDestinationLoaded) $ ")",, 'CoopExp');
	}
}

// Mission summary -> drop-ship -> after action -> loot -> research unlocked / rewards recap, and alerts on the
// way, one stage per call. bStopThere: returns true once the after-action report takes input, which it leaves open
// after it logs the report's soldiers (LogAfterAction).
function bool AfterAction(optional bool bStopThere)
{
	local UIScreen Screen;

	// script warnings (UIRedScreen, the game is started without -noRedScreens) cover the screens below
	Screen = `SCREENSTACK.GetCurrentScreen();
	while (UIRedScreen(Screen) != none)
	{
		Screen.CloseScreen();
		Screen = `SCREENSTACK.GetCurrentScreen();
	}
	if (Screen == none)
	{
		return false;
	}
	if (Screen.Class.Name != LastAfterActionScreen)
	{
		LastAfterActionScreen = Screen.Class.Name;
		`log("afteraction screen=" $ Screen.Class.Name,, 'CoopExp');
	}
	if (UIChosenMissionSummary(Screen) != none)
	{
		// after a mission with a Chosen; closing it opens the regular UIMissionSummary
		UIChosenMissionSummary(Screen).CloseScreen();
	}
	else if (UIMissionSummary(Screen) != none)
	{
		UIMissionSummary(Screen).CloseScreen();
	}
	else if (UIAfterAction(Screen) != none)
	{
		// once a player can press Continue: when the walk-up cinematic shows the squad (PostM_ShowSoldierHUD), or
		// after the screen's 10 s fallback (ForceNavHelpOn); until then the screen takes no input. Pressed earlier,
		// the cinematic plays on and leaves the Avenger's cap (the roof the cinematic shows over the rooms,
		// XGBase.SetAvengerCapVisibility) visible, so the Avenger shows no room interiors.
		if (UIAfterAction(Screen).bRecievedShowHUDRemoteEvent || UIAfterAction(Screen).bForceHelpActivate)
		{
			if (bStopThere)
			{
				LogAfterAction(UIAfterAction(Screen));
				return true;
			}
			UIAfterAction(Screen).OnContinue();
		}
	}
	else if (UIInventory_LootRecovered(Screen) != none)
	{
		UIInventory_LootRecovered(Screen).CloseScreen();
	}
	else if (UIResearchUnlocked(Screen) != none)
	{
		// closing it opens the rewards recap or ends the post-mission sequence
		UIResearchUnlocked(Screen).CloseScreen();
	}
	else if (UIRewardsRecap(Screen) != none)
	{
		UIRewardsRecap(Screen).OnContinue();    // its Continue button: ends the post-mission sequence
	}
	else if (UIAlert(Screen) != none)
	{
		// as a player clicks it away: its "not now" button where it has one
		if (UIAlert(Screen).CanBackOut())
		{
			UIAlert(Screen).OnCancelClicked(none);
		}
		else
		{
			UIAlert(Screen).OnConfirmClicked(none);
		}
	}
	else if (UIDropShipBriefing_MissionEnd(Screen) != none && XComPlayerController(GetALocalPlayerController()).bSeamlessTravelDestinationLoaded)
	{
		// "press a key to continue" (what UIDropShipHUD does on a key press)
		WorldInfo.bContinueToSeamlessTravelDestination = true;
		`log("afteraction: continue from the mission-end drop-ship",, 'CoopExp');
	}
	return false;
}

// One line per soldier of the after-action report, with what its list item shows (UIAfterAction_ListItem.UpdateData):
// the status, the days to heal, the promote mark, career kills and missions. tests/test_debrief.py compares the
// guests' mission summaries (CoopDebrief) with them.
static function LogAfterAction(UIAfterAction Screen)
{
	local UIAfterAction_ListItem Item;
	local XComGameState_Unit Unit;
	local string Status;
	local int i, Hours, Days;

	for (i = 0; i < Screen.m_kSlotList.ItemCount; i++)
	{
		Item = UIAfterAction_ListItem(Screen.m_kSlotList.GetItem(i));
		Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Item.UnitReference.ObjectID));
		Hours = 0;
		Days = 0;
		if (Unit.bCaptured)
		{
			Status = Item.m_strMIA;
		}
		else if (!Unit.IsAlive())
		{
			Status = Item.m_strKIA;
		}
		else if (Unit.IsInjured() || Unit.GetStatus() == eStatus_Healing)
		{
			Status = Caps(Unit.GetWoundStatus(Hours, true));
			Days = Hours <= 0 ? 0 : Hours / 24 + (Hours % 24 > 0 ? 1 : 0);
		}
		else
		{
			Status = Item.m_strActive;
		}
		`log("afteraction soldier: unit=" $ Unit.ObjectID $ "; name=" $ Unit.GetName(eNameType_RankFull) $ "; status=" $ Status
			$ "; days=" $ Days $ "; promote=" $ class'CoopHarness'.static.BoolStr(Item.m_bCanPromote) $ "; kills="
			$ Unit.GetNumKills() $ "; missions=" $ Unit.GetNumMissions(),, 'CoopExp');
	}
}

//---------------------------------------------------------------------------------------
// Tactical

function LogGroups()
{
	local XComGameStateHistory History;
	local XComGameState_BattleData BattleData;
	local X2TacticalGameRuleset Rules;
	local XComGameState_Player PlayerState;
	local XComGameState_AIGroup Group;
	local XComGameState_Unit Unit;
	local StateObjectReference Ref;
	local string Line, Members;
	local int i;
	local int NXCom, NAlien, NLost, NResistance, NOther;

	History = `XCOMHISTORY;
	Rules = `TACTICALRULES;
	BattleData = XComGameState_BattleData(History.GetSingleGameStateObjectForClass(class'XComGameState_BattleData'));
	for (i = 0; i < BattleData.PlayerTurnOrder.Length; i++)
	{
		PlayerState = XComGameState_Player(History.GetGameStateForObjectID(BattleData.PlayerTurnOrder[i].ObjectID));
		Group = XComGameState_AIGroup(History.GetGameStateForObjectID(BattleData.PlayerTurnOrder[i].ObjectID));
		if (PlayerState != none)
		{
			Line = "player team=" $ PlayerState.GetTeam() @ "turns=" $ PlayerState.PlayerTurnCount;
		}
		else if (Group != none)
		{
			Members = "";
			foreach Group.m_arrMembers(Ref)
			{
				Unit = XComGameState_Unit(History.GetGameStateForObjectID(Ref.ObjectID));
				Members @= Ref.ObjectID $ "/" $ ((Unit != none) ? string(OwnerOf(Unit)) : "?");
				// an XCom unit nobody owns (not a soldier given to a player): say what it is
				if (Unit != none && Group.TeamName == eTeam_XCom && OwnerOf(Unit) < 0)
				{
					Members $= "(" $ Unit.GetMyTemplateName() $ ")";
				}
			}
			Line = "group team=" $ Group.TeamName @ "prio=" $ Group.InitiativePriority @ "members=" $ Members
				@ "runBy=" $ class'CoopTactical'.static.ControllerOfInitiative(Group) @ "remote=" $ class'CoopHarness'.static.BoolStr(class'CoopTactical'.static.IsInitiativeRemote(Group));
		}
		else
		{
			Line = "other";
		}
		`log("order" @ i @ "id=" $ BattleData.PlayerTurnOrder[i].ObjectID @ Line
			@ ((Rules != none && Rules.CachedUnitActionInitiativeRef.ObjectID == BattleData.PlayerTurnOrder[i].ObjectID) ? "<- ACTIVE" : ""),, 'CoopExp');
	}
	// living units per team (a mission whose kismet finds no aliens ends at the first alien turn)
	foreach History.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		if (Unit.IsAlive() && !Unit.bRemovedFromPlay && Unit.GetMyTemplate() != none && !Unit.GetMyTemplate().bIsCosmetic)
		{
			switch (Unit.GetTeam())
			{
				case eTeam_XCom: NXCom++; break;
				case eTeam_Alien: NAlien++; break;
				case eTeam_TheLost: NLost++; break;
				case eTeam_Resistance: NResistance++; break;
				default: NOther++; break;
			}
		}
	}
	`log("units xcom=" $ NXCom @ "alien=" $ NAlien @ "lost=" $ NLost @ "resistance=" $ NResistance @ "other=" $ NOther,, 'CoopExp');
}

function CheckPauseAndClose()
{
	local UIScreen Screen;

	Screen = `SCREENSTACK.GetScreen(class'UIPauseMenu');
	// save= : the menu offers "Save" (the host saves the shared campaign, also inside a mission)
	`log("tacpause paused=" $ class'CoopHarness'.static.BoolStr(WorldInfo.Pauser != none)
		@ "save=" $ class'CoopHarness'.static.BoolStr(UIPauseMenu(Screen) != none && UIPauseMenu(Screen).m_optSave >= 0),, 'CoopExp');
	if (Screen != none)
	{
		Screen.CloseScreen();
	}
	SetTimer(1.0f, false, nameof(CheckUnpaused));
}

function CheckUnpaused()
{
	`log("tacpause closed paused=" $ class'CoopHarness'.static.BoolStr(WorldInfo.Pauser != none),, 'CoopExp');
}

// Which classes the co-op rule overrides put in place (CoopRules), and whether they apply now.
function LogMPRules()
{
	local X2AbilityTemplateManager Mgr;
	local X2AbilityTemplate Template;
	local X2AbilityToHitCalc NewCalc;
	local X2Effect Effect;
	local string Suppress, ShotCalc;
	local int i;

	Mgr = class'X2AbilityTemplateManager'.static.GetAbilityTemplateManager();
	NewCalc = new class'X2AbilityToHitCalc_StandardAim';
	ShotCalc = "none";
	Template = Mgr.FindAbilityTemplate('StandardShot');
	if (Template != none && Template.AbilityToHitCalc != none)
	{
		ShotCalc = string(Template.AbilityToHitCalc.Class.Name);
	}
	Template = Mgr.FindAbilityTemplate('Suppression');
	if (Template != none)
	{
		for (i = 0; i < Template.AbilityTargetEffects.Length; i++)
		{
			Effect = Template.AbilityTargetEffects[i];
			Suppress = Suppress @ string(Effect.Class.Name);
		}
	}
	`log("mprules coopMP=" $ class'CoopHarness'.static.BoolStr(class'CoopRules'.static.CoopMP())
		@ "newAim=" $ string(NewCalc.Class.Name)
		@ "StandardShot=" $ ShotCalc
		@ "SuppressionEffects=" $ Suppress
		@ "MP_FLANKING_CRIT_BONUS=" $ class'X2AbilityToHitCalc_StandardAim'.default.MP_FLANKING_CRIT_BONUS
		@ "LOW_COVER_BONUS base=" $ class'X2AbilityToHitCalc_StandardAim'.default.LOW_COVER_BONUS @ "coop=" $ class'CoopToHitCalc_StandardAim'.default.LOW_COVER_BONUS,, 'CoopExp');
}

// What the engine's single/multiplayer checks say right now (alien spawning, mission objectives, drop-ship,
// autosave and flank crits all branch on them).
function LogNetMode()
{
	local WorldInfo WI;

	WI = class'WorldInfo'.static.GetWorldInfo();
	`log("netmode NetMode=" $ WI.NetMode @ "single=" $ class'CoopHarness'.static.BoolStr(class'Engine'.static.GetEngine().IsSinglePlayerGame())
		@ "multi=" $ class'CoopHarness'.static.BoolStr(class'Engine'.static.GetEngine().IsMultiPlayerGame())
		@ "griMulti=" $ class'CoopHarness'.static.BoolStr(WI.GRI != none && WI.GRI.IsMultiPlayerGame())
		@ "server=" $ class'CoopHarness'.static.BoolStr(`XCOMNETMANAGER.HasServerConnection())
		@ "client=" $ class'CoopHarness'.static.BoolStr(`XCOMNETMANAGER.HasClientConnection())
		@ "conns=" $ class'CoopHarness'.static.BoolStr(`XCOMNETMANAGER.HasConnections())
		@ "game=" $ WI.Game,, 'CoopExp');
}

// Experiment 2: move slot-1 soldiers into a second XCom group that acts after the first.
function SplitXComGroup()
{
	local XComGameState NewGameState;
	local int Moved;

	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Coop experiment: split XCom group");
	Moved = class'CoopTactical'.static.SplitXComGroup(NewGameState);
	if (Moved == 0)
	{
		`XCOMHISTORY.CleanupPendingGameState(NewGameState);
		`log("split: no slot-1 units in a group",, 'CoopExp');
		return;
	}
	`TACTICALRULES.SubmitGameState(NewGameState);
	`log("split moved=" $ Moved,, 'CoopExp');
	LogGroups();
}

// Which XCom units the rules let act now, and whether the controller lets them be selected.
function LogActors()
{
	local X2TacticalGameRuleset Rules;
	local XComGameState_Unit Unit;
	local XComGameState_AIGroup Group;

	Rules = `TACTICALRULES;
	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		if (Unit.GetTeam() != eTeam_XCom || !Unit.IsSoldier())
		{
			continue;
		}
		Group = Unit.GetGroupMembership();
		`log("actor unit=" $ Unit.ObjectID @ "owner=" $ OwnerOf(Unit) @ "group=" $ ((Group != none) ? Group.ObjectID : 0)
			@ "groupActive=" $ class'CoopHarness'.static.BoolStr(Group != none && Group.ObjectID == Rules.CachedUnitActionInitiativeRef.ObjectID)
			@ "hasActions=" $ class'CoopHarness'.static.BoolStr(Rules.UnitHasActionsAvailable(Unit)),, 'CoopExp');
	}
}

// Try to select every XCom soldier; logs which selections the controller allowed.
function TrySelectAll()
{
	local XComTacticalController TC;
	local XComGameState_Unit Unit;

	TC = XComTacticalController(GetALocalPlayerController());
	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		if (Unit.GetTeam() == eTeam_XCom && Unit.IsSoldier())
		{
			`log("trysel unit=" $ Unit.ObjectID @ "owner=" $ OwnerOf(Unit) @ "local=" $ class'CoopRole'.static.LocalSlot()
				@ "selected=" $ class'CoopHarness'.static.BoolStr(TC.Visualizer_SelectUnit(Unit)),, 'CoopExp');
		}
	}
}

// Log every change of the entry that has initiative (player or group), with the turn number.
function WatchTurns()
{
	local X2TacticalGameRuleset Rules;
	local XComGameState_BattleData BattleData;

	Rules = `TACTICALRULES;
	WatchLeft -= 0.25f;
	if (Rules != none && Rules.CachedUnitActionInitiativeRef.ObjectID != LastInitiativeID)
	{
		LastInitiativeID = Rules.CachedUnitActionInitiativeRef.ObjectID;
		BattleData = XComGameState_BattleData(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_BattleData'));
		`log("turn initiative=" $ LastInitiativeID @ "player=" $ Rules.GetCachedUnitActionPlayerRef().ObjectID
			@ "turn=" $ BattleData.TacticalTurnCount,, 'CoopExp');
	}
	if (WatchLeft <= 0)
	{
		ClearTimer(nameof(WatchTurns));
		`log("watchturns done",, 'CoopExp');
	}
}

defaultproperties
{
	bAlwaysTick=true    // @launch's timer fires while the world is paused
}
