// A follower does not open or redraw the hero promotion screen of a faction hero before XComHQ flags that screen as
// seen: its PopulateData writes the flag in a frame (CoopFollowArmory.PromotionWrites).
// Break: PromotionWrites leaves out the hero screen's seen flag.
class CoopTest_FollowHeroScreenSeen extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Unit Hero;

	Frame = NewFrame();
	XComHQ = XComGameState_HeadquartersXCom(Frame.CreateNewStateObject(class'XComGameState_HeadquartersXCom'));
	Hero = AddUnit(Frame, class'CoopOwnership'.const.NO_OWNER);
	Hero.GetMyTemplate().bIsResistanceHero = true;
	Submit(Frame);
	Expect(class'CoopFollowArmory'.static.PromotionWrites('UIArmory_PromotionHero', Hero, XComHQ),
		"the hero promotion screen before it was seen writes");

	XComHQ.bHasSeenHeroPromotionScreen = true;
	Expect(!class'CoopFollowArmory'.static.PromotionWrites('UIArmory_PromotionHero', Hero, XComHQ),
		"the hero promotion screen after it was seen writes nothing");
}
