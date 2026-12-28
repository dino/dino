using Gee;
using Xmpp.Xep;

namespace Xmpp.Test {

class MessageStylingTest : Gee.TestCase {

    public MessageStylingTest() {
        base("message_styling");

        add_positions_test("ascii span", "*bold*", "strong 1-5");
        add_positions_test("multi-byte character inside span", "_é_", "emphasis 1-2");
        add_positions_test("three-byte characters inside span", "*日本語*", "strong 1-4");
        add_positions_test("multi-byte character before span", "ä *bold*", "strong 3-7");
        add_positions_test("multi-byte characters around spans", "~ö~ `ü`", "code 5-6, deleted 1-2");
        add_positions_test("multi-byte character before block quote", "ä\n> ö\n*b*", "quote 2-6, strong 7-8");
    }

    private void add_positions_test(string name, string text, string expected) {
        add_test(name, () => {
            var descriptions = new ArrayList<string>();
            foreach (MessageMarkup.Markup markup in MessageStyling.parse(text)) {
                string kind = "quote";
                if (markup is MessageMarkup.Span) {
                    kind = MessageMarkup.span_type_to_str(((MessageMarkup.Span) markup).types[0]);
                }
                descriptions.add(@"$kind $(markup.start_char)-$(markup.end_char)");
            }
            fail_if_not_eq_str(string.joinv(", ", descriptions.to_array()), expected, text);
        });
    }
}

}
