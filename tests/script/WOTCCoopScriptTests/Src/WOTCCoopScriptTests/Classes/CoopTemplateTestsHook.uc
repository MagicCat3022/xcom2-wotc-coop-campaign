//---------------------------------------------------------------------------------------
//  FILE:    CoopTemplateTestsHook.uc
//  PURPOSE: The template whose validation runs the template tests (CoopTemplateTests).
//---------------------------------------------------------------------------------------
class CoopTemplateTestsHook extends X2StrategyElementTemplate;

function bool ValidateTemplate(out string strError)
{
	class'CoopScriptTest'.static.RunTests(class'CoopTemplateTests'.default.Tests, class'CoopTemplateTests'.default.Names);
	return true;
}
