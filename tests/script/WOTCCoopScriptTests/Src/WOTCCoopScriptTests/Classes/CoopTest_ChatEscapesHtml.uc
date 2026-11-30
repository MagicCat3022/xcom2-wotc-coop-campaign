// A chat line shows "<" and "&" as typed, in the name and in the text, inside the sender's colour.
// Break: CoopChat.Html adds the name or the text without CoopChat.Escape.
class CoopTest_ChatEscapesHtml extends CoopScriptTest;

function Run()
{
	ExpectStr("chat notice", class'CoopChat'.static.Html("53b45e", "A<b>", "1 < 2 & </font>x"),
		"<font color='#53b45e'>A&lt;b&gt;: 1 &lt; 2 &amp; &lt;/font&gt;x</font>");
}
