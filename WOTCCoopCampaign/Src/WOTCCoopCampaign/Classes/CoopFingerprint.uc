//---------------------------------------------------------------------------------------
//  FILE:    CoopFingerprint.uc
//  PURPOSE: The wide part of the campaign fingerprint (CoopSession.Fingerprint): one hash per part of the
//           campaign outside the XComHQ summary. Alien HQ with its Dark Events (doom, force level, Chosen
//           activation), the Chosen (knowledge, met, monthly action), Resistance HQ with its factions (month,
//           orders, influence), covert actions, mission sites, story objectives, the black market, and the
//           soldiers (class, rank, HP, will, status, abilities, bonds).
//           Only values the baton holder's frames set are read. A machine also changes the campaign for its own
//           screens (seen flags, narrative moments played, queued popups): on a watcher those frames stay local
//           (CoopStrategyRuleset), so such values differ between two machines with the same campaign.
//           Objects are hashed one by one and their hashes added, so the order of the history's object lists
//           does not matter. With bDetail each object's values are kept as text too (@deepfp, CoopFingerprintSteps).
//---------------------------------------------------------------------------------------
class CoopFingerprint extends Object;

// Raise when CoopSession.Fingerprint changes what it covers. coopkit.fixtures stores it with a fixture's fingerprint,
// and test_fixture_join stops on a fixture stored with another format (it needs a refresh).
const FORMAT = 2;

const HASH_START = -2128831035;     // FNV-1a offset basis
const HASH_PRIME = 16777619;

var bool bDetail;
var int ObjectHash;
var int PartHash;
var string Entry;
var array<string> Lines;            // with bDetail: the last part's objects as text, one entry each

// ".ahq:<hash>.ch:<hash>...", 8 hex digits per part
static function string Wide()
{
	local CoopFingerprint Fp;

	Fp = new class'CoopFingerprint';
	return ".ahq:" $ ToHex(Fp.AlienPart()) $ ".ch:" $ ToHex(Fp.ChosenPart()) $ ".res:" $ ToHex(Fp.ResistancePart())
		$ ".ca:" $ ToHex(Fp.CovertPart()) $ ".ms:" $ ToHex(Fp.MissionPart()) $ ".obj:" $ ToHex(Fp.ObjectivePart())
		$ ".bm:" $ ToHex(Fp.BlackMarketPart()) $ ".sol:" $ ToHex(Fp.SoldierPart());
}

function BeginPart()
{
	PartHash = 0;
	Lines.Length = 0;
}

// Label: text for @deepfp only; the values added after it make the object's hash
function BeginObject(string Label)
{
	ObjectHash = HASH_START;
	Entry = Label;
}

function EndObject()
{
	PartHash += ObjectHash;
	if (bDetail)
	{
		Lines.AddItem(Entry);
	}
}

function Mix(int Value)
{
	ObjectHash = (ObjectHash ^ Value) * HASH_PRIME;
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
		BeginObject("alienhq");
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
		BeginObject(DarkEvent.ObjectID @ DarkEvent.GetMyTemplateName());
		Mix(DarkEvent.ObjectID);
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
		BeginObject(Chosen.ObjectID @ Chosen.GetMyTemplateName());
		Mix(Chosen.ObjectID);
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
		BeginObject("reshq");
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
		BeginObject("supplydrop");
		AddBool("needsscan", Cache.bNeedsScan);
		AddInt("remaining", Cache.ResourcesRemainingInCache);
		AddInt("nextscan", Cache.ResourcesToGiveNextScan);
		AddInt("scans", Cache.NumScansCompleted);
		EndObject();
	}
	foreach History.IterateByClassType(class'XComGameState_ResistanceFaction', Faction)
	{
		BeginObject(Faction.ObjectID @ Faction.GetMyTemplateName());
		Mix(Faction.ObjectID);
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
		BeginObject(Action.ObjectID @ Action.GetMyTemplateName());
		Mix(Action.ObjectID);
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
		BeginObject(Mission.ObjectID @ Mission.Source);
		Mix(Mission.ObjectID);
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
		BeginObject(Objective.ObjectID @ Objective.GetMyTemplateName());
		Mix(Objective.ObjectID);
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
		BeginObject("blackmarket");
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
		BeginObject(Unit.ObjectID @ Repl(Unit.GetFullName(), " ", "_"));
		Mix(Unit.ObjectID);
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
		EndObject();
	}
	return PartHash;
}
