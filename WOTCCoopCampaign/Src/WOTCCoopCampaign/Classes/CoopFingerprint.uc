//---------------------------------------------------------------------------------------
//  FILE:    CoopFingerprint.uc
//  PURPOSE: The wide part of the campaign fingerprint (CoopSession.Fingerprint): one hash per part of the
//           campaign outside the XComHQ summary. Alien HQ with its Dark Events (doom, force level, Chosen
//           activation), the Chosen (knowledge, met, monthly action), Resistance HQ with its factions (month,
//           orders, influence), covert actions, mission sites, story objectives, the black market, the
//           soldiers (class, rank, HP, will, status, abilities, bonds, items carried), the breakthrough tech and
//           the campaign's difficulty level.
//           Only values the baton holder's frames set are read. A machine also changes the campaign for its own
//           screens (seen flags, narrative moments played, queued popups): on a watcher those frames stay local
//           (CoopStrategyRuleset), so such values differ between two machines with the same campaign.
//           Each object is hashed by itself: FNV-1a over its ObjectID and values, then the MurmurHash3 finalizer
//           (Finish). A part's hash is the sum of its objects' hashes, so the order of the history's object lists
//           does not matter, and a change of one object moves the sum by a value that a change of another object
//           cancels only by a 1 in 2^32 chance. FNV-1a alone moves an object's hash by a small multiple of the
//           prime when a small value changes, so two objectives changing state can cancel out.
//           Every object's hash stays in ObjectIDs/ObjectHashes (CoopSession.SweepInPlace compares them between
//           batches). With bDetail each object's values are kept as text too (@deepfp, CoopFingerprintSteps).
//---------------------------------------------------------------------------------------
class CoopFingerprint extends Object;

// Raise when CoopSession.Fingerprint changes what it covers. coopkit.fixtures stores it with a fixture's fingerprint,
// and test_fixture_join stops on a fixture stored with another format (it needs a refresh).
const FORMAT = 5;

const HASH_START = -2128831035;     // FNV-1a offset basis
const HASH_PRIME = 16777619;

var bool bDetail;
var int ObjectID;                   // the object BeginObject started
var int ObjectHash;
var int PartHash;
var string Entry;
var array<string> Lines;            // with bDetail: the last part's objects as text, one entry each
var array<int> ObjectIDs;           // every object hashed by this instance, and its hash
var array<int> ObjectHashes;

// ".ahq:<hash>.ch:<hash>...", 8 hex digits per part
static function string Wide()
{
	local CoopFingerprint Fp;

	Fp = new class'CoopFingerprint';
	return Fp.Parts();
}

function string Parts()
{
	return ".ahq:" $ ToHex(AlienPart()) $ ".ch:" $ ToHex(ChosenPart()) $ ".res:" $ ToHex(ResistancePart())
		$ ".ca:" $ ToHex(CovertPart()) $ ".ms:" $ ToHex(MissionPart()) $ ".obj:" $ ToHex(ObjectivePart())
		$ ".bm:" $ ToHex(BlackMarketPart()) $ ".sol:" $ ToHex(SoldierPart()) $ ".bt:" $ ToHex(BreakthroughPart())
		$ ".set:" $ ToHex(SettingsPart());
}

function BeginPart()
{
	PartHash = 0;
	Lines.Length = 0;
}

// Label: text for @deepfp only; the ObjectID and the values added after it make the object's hash
function BeginObject(int ID, string Label)
{
	ObjectID = ID;
	ObjectHash = HASH_START;
	Mix(ID);
	if (bDetail)
	{
		Entry = ID @ Label;
	}
}

function EndObject()
{
	local int Hash;

	Hash = Finish(ObjectHash);
	PartHash += Hash;
	ObjectIDs.AddItem(ObjectID);
	ObjectHashes.AddItem(Hash);
	if (bDetail)
	{
		Lines.AddItem(Entry @ "hash=" $ ToHex(Hash));
	}
}

function Mix(int Value)
{
	ObjectHash = (ObjectHash ^ Value) * HASH_PRIME;
}

// MurmurHash3's 32-bit finalizer (fmix32): each input bit changes about half of the output bits
static function int Finish(int Hash)
{
	Hash = (Hash ^ (Hash >>> 16)) * -2048144789;    // 0x85EBCA6B
	Hash = (Hash ^ (Hash >>> 13)) * -1028477387;    // 0xC2B2AE35
	return Hash ^ (Hash >>> 16);
}

function AddInt(string Key, int Value)
{
	Mix(Value);
	if (bDetail)
	{
		Entry @= Key $ "=" $ Value;
	}
}

function AddBool(string Key, bool Value)
{
	AddInt(Key, Value ? 1 : 0);
}

function AddText(string Key, string Value)
{
	local int i;

	Mix(Len(Value));
	for (i = 0; i < Len(Value); i++)
	{
		Mix(Asc(Mid(Value, i, 1)));
	}
	if (bDetail)
	{
		Entry @= Key $ "=" $ Value;
	}
}

function AddRefs(string Key, const out array<StateObjectReference> Values)
{
	local StateObjectReference Ref;
	local string Shown;

	Mix(Values.Length);
	foreach Values(Ref)
	{
		Mix(Ref.ObjectID);
		Shown $= (Shown == "" ? "" : ",") $ Ref.ObjectID;
	}
	if (bDetail)
	{
		Entry @= Key $ "=[" $ Shown $ "]";
	}
}

// to the hour, as the clock in the XComHQ summary
function AddDate(string Key, TDateTime Value)
{
	Mix(Value.m_iYear);
	Mix(Value.m_iMonth);
	Mix(Value.m_iDay);
	Mix(int(Value.m_fTime / 3600));
	if (bDetail)
	{
		Entry @= Key $ "=" $ Value.m_iYear $ "-" $ Value.m_iMonth $ "-" $ Value.m_iDay $ "h" $ int(Value.m_fTime / 3600);
	}
}

// Alien HQ and every Dark Event
function int AlienPart()
{
	local XComGameStateHistory History;
	local XComGameState_HeadquartersAlien AlienHQ;
	local XComGameState_DarkEvent DarkEvent;

	BeginPart();
	History = `XCOMHISTORY;
	AlienHQ = XComGameState_HeadquartersAlien(History.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersAlien', true));
	if (AlienHQ != none)
	{
		BeginObject(AlienHQ.ObjectID, "alienhq");
		AddInt("doom", AlienHQ.GetCurrentDoom(true));    // pending doom is the doom meter's animation
		AddInt("hqdoom", AlienHQ.Doom);
		AddInt("forcelevel", AlienHQ.ForceLevel);
		AddText("mode", AlienHQ.AIMode);
		AddBool("chosenactive", AlienHQ.bChosenActive);
		AddBool("alienvictory", AlienHQ.bAlienFullGameVictory);
		AddRefs("darkevents", AlienHQ.ChosenDarkEvents);
		AddRefs("activedarkevents", AlienHQ.ActiveDarkEvents);
		EndObject();
	}
	foreach History.IterateByClassType(class'XComGameState_DarkEvent', DarkEvent)
	{
		BeginObject(DarkEvent.ObjectID, string(DarkEvent.GetMyTemplateName()));
		AddInt("played", DarkEvent.TimesPlayed);
		AddInt("succeeded", DarkEvent.TimesSucceeded);
		AddInt("weight", DarkEvent.Weight);
		AddBool("secret", DarkEvent.bSecretEvent);
		EndObject();
	}
	return PartHash;
}

function int ChosenPart()
{
	local XComGameState_AdventChosen Chosen;

	BeginPart();
	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_AdventChosen', Chosen)
	{
		BeginObject(Chosen.ObjectID, string(Chosen.GetMyTemplateName()));
		AddBool("met", Chosen.bMetXCom);
		AddBool("defeated", Chosen.bDefeated);
		AddInt("knowledge", int(Chosen.CurrentKnowledgeLevel));
		AddInt("score", Chosen.KnowledgeScore);
		AddInt("level", Chosen.Level);
		AddInt("encounters", Chosen.NumEncounters);
		AddInt("action", Chosen.CurrentMonthAction.ObjectID);
		AddBool("acted", Chosen.bPerformedMonthlyAction);
		AddRefs("captured", Chosen.CapturedSoldiers);
		EndObject();
	}
	return PartHash;
}

// Resistance HQ, the supply drop (the month's supplies, before the scan collects them) and every faction; the orders
// in play are ResHQ's wild card slots and the factions' card slots
function int ResistancePart()
{
	local XComGameStateHistory History;
	local XComGameState_HeadquartersResistance ResHQ;
	local XComGameState_ResourceCache Cache;
	local XComGameState_ResistanceFaction Faction;

	BeginPart();
	History = `XCOMHISTORY;
	ResHQ = XComGameState_HeadquartersResistance(History.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersResistance', true));
	if (ResHQ != none)
	{
		BeginObject(ResHQ.ObjectID, "reshq");
		AddInt("months", ResHQ.NumMonths);
		AddDate("monthend", ResHQ.MonthIntervalEndTime);
		AddRefs("orders", ResHQ.WildCardSlots);
		AddRefs("recruits", ResHQ.Recruits);
		AddRefs("pois", ResHQ.ActivePOIs);
		EndObject();
	}
	Cache = XComGameState_ResourceCache(History.GetSingleGameStateObjectForClass(class'XComGameState_ResourceCache', true));
	if (Cache != none)
	{
		BeginObject(Cache.ObjectID, "supplydrop");
		AddBool("needsscan", Cache.bNeedsScan);
		AddInt("remaining", Cache.ResourcesRemainingInCache);
		AddInt("nextscan", Cache.ResourcesToGiveNextScan);
		AddInt("scans", Cache.NumScansCompleted);
		EndObject();
	}
	foreach History.IterateByClassType(class'XComGameState_ResistanceFaction', Faction)
	{
		BeginObject(Faction.ObjectID, string(Faction.GetMyTemplateName()));
		AddBool("met", Faction.bMetXCom);
		AddInt("influence", int(Faction.Influence));
		AddInt("score", Faction.InfluenceScore);
		AddRefs("orders", Faction.CardSlots);
		AddRefs("cards", Faction.PlayableCards);
		EndObject();
	}
	return PartHash;
}

function int CovertPart()
{
	local XComGameState_CovertAction Action;

	BeginPart();
	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_CovertAction', Action)
	{
		BeginObject(Action.ObjectID, string(Action.GetMyTemplateName()));
		AddBool("available", Action.bAvailable);
		AddBool("started", Action.bStarted);
		AddBool("completed", Action.bCompleted);
		AddBool("ambushed", Action.bAmbushed);
		EndObject();
	}
	return PartHash;
}

function int MissionPart()
{
	local XComGameState_MissionSite Mission;

	BeginPart();
	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_MissionSite', Mission)
	{
		BeginObject(Mission.ObjectID, string(Mission.Source));
		AddBool("available", Mission.Available);
		AddBool("expiring", Mission.Expiring);
		AddInt("doom", Mission.Doom);
		EndObject();
	}
	return PartHash;
}

function int ObjectivePart()
{
	local XComGameState_Objective Objective;

	BeginPart();
	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Objective', Objective)
	{
		BeginObject(Objective.ObjectID, string(Objective.GetMyTemplateName()));
		AddInt("state", int(Objective.ObjState));
		EndObject();
	}
	return PartHash;
}

function int BlackMarketPart()
{
	local XComGameState_BlackMarket Market;
	local Commodity Goods;
	local array<StateObjectReference> Rewards;

	BeginPart();
	Market = XComGameState_BlackMarket(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_BlackMarket', true));
	if (Market != none)
	{
		BeginObject(Market.ObjectID, "blackmarket");
		AddBool("open", Market.bIsOpen);
		AddInt("appeared", Market.NumTimesAppeared);
		AddInt("reserve", Market.SupplyReserve);
		foreach Market.ForSaleItems(Goods)
		{
			Rewards.AddItem(Goods.RewardRef);
		}
		AddRefs("goods", Rewards);
		EndObject();
	}
	return PartHash;
}

// XComHQ's soldiers; a bond counts from level 1 (every pair of soldiers has an entry with its compatibility)
function int SoldierPart()
{
	local XComGameStateHistory History;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Unit Unit;
	local StateObjectReference Ref;
	local SCATProgression Ability;
	local SoldierBond Bond;
	local array<StateObjectReference> Items;

	BeginPart();
	History = `XCOMHISTORY;
	XComHQ = XComGameState_HeadquartersXCom(History.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersXCom', true));
	if (XComHQ == none)
	{
		return PartHash;
	}
	foreach XComHQ.Crew(Ref)
	{
		Unit = XComGameState_Unit(History.GetGameStateForObjectID(Ref.ObjectID));
		if (Unit == none || !Unit.IsSoldier())
		{
			continue;
		}
		BeginObject(Unit.ObjectID, Repl(Unit.GetFullName(), " ", "_"));
		AddText("class", string(Unit.GetSoldierClassTemplateName()));
		AddInt("rank", Unit.GetSoldierRank());
		AddInt("hp", int(Unit.GetCurrentStat(eStat_HP)));
		AddInt("will", int(Unit.GetCurrentStat(eStat_Will)));
		AddInt("status", int(Unit.GetStatus()));
		AddInt("ap", Unit.AbilityPoints);
		AddInt("abilities", Unit.m_SoldierProgressionAbilties.Length);
		foreach Unit.m_SoldierProgressionAbilties(Ability)
		{
			AddInt("r" $ Ability.iRank, Ability.iBranch);
		}
		foreach Unit.AllSoldierBonds(Bond)
		{
			if (Bond.BondLevel > 0)
			{
				AddInt("bond" $ Bond.Bondmate.ObjectID, Bond.BondLevel);
				AddInt("cohesion", Bond.Cohesion);
			}
		}
		Items = Unit.InventoryItems;
		AddRefs("items", Items);
		EndObject();
	}
	return PartHash;
}

// XComHQ's breakthrough tech and the techs flagged as breakthroughs. With no tech left to research, the baton holder
// picks one with SYNC_RAND (XComGameState_HeadquartersXCom.GetAvailableTechsForResearch,
// CoopStrategyRuleset.DropsBreakthroughRoll).
function int BreakthroughPart()
{
	local XComGameStateHistory History;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Tech Tech;

	BeginPart();
	History = `XCOMHISTORY;
	XComHQ = XComGameState_HeadquartersXCom(History.GetSingleGameStateObjectForClass(class'XComGameState_HeadquartersXCom', true));
	if (XComHQ != none)
	{
		BeginObject(XComHQ.ObjectID, "xcomhq");
		AddInt("breakthrough", XComHQ.CurrentBreakthroughTech.ObjectID);
		EndObject();
	}
	foreach History.IterateByClassType(class'XComGameState_Tech', Tech)
	{
		if (Tech.bBreakthrough)
		{
			BeginObject(Tech.ObjectID, string(Tech.GetMyTemplateName()));
			EndObject();
		}
	}
	return PartHash;
}

// The campaign settings: the difficulty level, which the pause menu's Change Difficulty sets (the tactical and
// strategy values it sets with it follow from the level)
function int SettingsPart()
{
	local XComGameState_CampaignSettings Settings;

	BeginPart();
	Settings = XComGameState_CampaignSettings(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_CampaignSettings', true));
	if (Settings != none)
	{
		BeginObject(Settings.ObjectID, "settings");
		AddInt("difficulty", Settings.DifficultySetting);
		EndObject();
	}
	return PartHash;
}
