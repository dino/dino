using Gee;

namespace Xmpp.Test {

private class CallInvitesTestStream : XmppStream {
    public Gee.List<StanzaNode> written_nodes = new ArrayList<StanzaNode>();

    public CallInvitesTestStream(Jid remote_name) {
        base(remote_name);
    }

    public override async void connect() throws IOError {}

    public override async void disconnect() throws IOError {}

    public override async StanzaNode read() throws IOError {
        throw new IOError.FAILED("not implemented");
    }

    public override void write(StanzaNode node, int io_priority = Priority.DEFAULT) {
        written_nodes.add(node);
    }

    public override async void write_async(StanzaNode node, int io_priority = Priority.DEFAULT, Cancellable? cancellable = null) throws IOError {
        written_nodes.add(node);
    }

    public override async void setup() throws IOError {}
}

class CallInvitesTest : Gee.TestCase {
    public CallInvitesTest() {
        base("CallInvites");

        add_async_test("chat_invite_uses_message_id", (cb) => { test_chat_invite_uses_message_id.begin(cb); });
        add_async_test("chat_invite_prefers_origin_id", (cb) => { test_chat_invite_prefers_origin_id.begin(cb); });
        add_async_test("groupchat_invite_uses_stanza_id", (cb) => { test_groupchat_invite_uses_stanza_id.begin(cb); });
        add_async_test("groupchat_invite_ignores_message_id", (cb) => { test_groupchat_invite_ignores_message_id.begin(cb); });
        add_async_test("legacy_invite_uses_invite_id_attribute", (cb) => { test_legacy_invite_uses_invite_id_attribute.begin(cb); });
        add_async_test("left_element_emits_call_left", (cb) => { test_left_element_emits_call_left.begin(cb); });
        add_async_test("send_muji_propose_sets_message_id", (cb) => { test_send_muji_propose_sets_message_id.begin(cb); });
    }

    private CallInvitesTestStream create_stream(out MessageModule message_module, out Xep.CallInvites.Module call_invites_module) throws InvalidJidError {
        var stream = new CallInvitesTestStream(Jid.from_string("tazar3.int"));
        stream.add_flag(new Bind.Flag() { my_jid = Jid.from_string("pierre@tazar3.int/dino"), finished = true });
        stream.negotiation_complete = true;

        message_module = new MessageModule();
        call_invites_module = new Xep.CallInvites.Module();
        stream.add_module(message_module);
        stream.add_module(call_invites_module);
        return stream;
    }

    private async StanzaNode parse_stanza(string stanza_xml) throws GLib.Error {
        string stream_xml = """
        <?xml version='1.0' encoding='UTF-8'?>
        <stream:stream
                to='tazar3.int'
                xmlns='jabber:client'
                xmlns:stream='http://etherx.jabber.org/streams'
                version='1.0'>
            %s
        </stream:stream>
        """.printf(stanza_xml);
        var reader = new StanzaReader.for_string(stream_xml);
        yield reader.read_root_node();
        return yield reader.read_node();
    }

    private async void test_chat_invite_uses_message_id(Gee.TestFinishedCallback cb) {
        try {
            MessageModule message_module;
            Xep.CallInvites.Module call_invites_module;
            var stream = create_stream(out message_module, out call_invites_module);

            string? received_call_id = null;
            call_invites_module.call_proposed.connect((from, to, call_id, video, join_methods, msg) => {
                received_call_id = call_id;
            });

            var node = yield parse_stanza("""
                <message from='alice@tazar3.int/phone' to='pierre@tazar3.int' type='chat' id='bf273e5b-2b0d-48e8-98ac-c13cb97aa2d8'>
                  <invite xmlns='urn:xmpp:call-invites:0'>
                    <muji xmlns='urn:xmpp:jingle:muji:0' room='_muji_684eafybkervptcvtnpo4z@conference.tazar3.int'/>
                  </invite>
                  <store xmlns='urn:xmpp:hints'/>
                </message>
            """);
            yield message_module.received_message_stanza_async(stream, node);

            fail_if_not_eq_str(received_call_id, "bf273e5b-2b0d-48e8-98ac-c13cb97aa2d8");
            cb();
        } catch (GLib.Error e) {
            cb(e);
        }
    }

    private async void test_chat_invite_prefers_origin_id(Gee.TestFinishedCallback cb) {
        try {
            MessageModule message_module;
            Xep.CallInvites.Module call_invites_module;
            var stream = create_stream(out message_module, out call_invites_module);

            string? received_call_id = null;
            call_invites_module.call_proposed.connect((from, to, call_id, video, join_methods, msg) => {
                received_call_id = call_id;
            });

            var node = yield parse_stanza("""
                <message from='alice@tazar3.int/phone' to='pierre@tazar3.int' type='chat' id='msg-id-1'>
                  <origin-id xmlns='urn:xmpp:sid:0' id='origin-id-2'/>
                  <stanza-id xmlns='urn:xmpp:sid:0' id='server-sid-3' by='pierre@tazar3.int'/>
                  <invite xmlns='urn:xmpp:call-invites:0'>
                    <muji xmlns='urn:xmpp:jingle:muji:0' room='muji@conference.tazar3.int'/>
                  </invite>
                </message>
            """);
            yield message_module.received_message_stanza_async(stream, node);

            fail_if_not_eq_str(received_call_id, "origin-id-2");
            cb();
        } catch (GLib.Error e) {
            cb(e);
        }
    }

    private async void test_groupchat_invite_uses_stanza_id(Gee.TestFinishedCallback cb) {
        try {
            MessageModule message_module;
            Xep.CallInvites.Module call_invites_module;
            var stream = create_stream(out message_module, out call_invites_module);

            string? received_call_id = null;
            call_invites_module.call_proposed.connect((from, to, call_id, video, join_methods, msg) => {
                received_call_id = call_id;
            });

            var node = yield parse_stanza("""
                <message from='room@conference.tazar3.int/alice' to='pierre@tazar3.int/dino' type='groupchat' id='local-id-1'>
                  <origin-id xmlns='urn:xmpp:sid:0' id='origin-id-2'/>
                  <stanza-id xmlns='urn:xmpp:sid:0' id='muc-stanza-id-3' by='room@conference.tazar3.int'/>
                  <invite xmlns='urn:xmpp:call-invites:0'>
                    <muji xmlns='urn:xmpp:jingle:muji:0' room='muji@conference.tazar3.int'/>
                  </invite>
                </message>
            """);
            yield message_module.received_message_stanza_async(stream, node);

            fail_if_not_eq_str(received_call_id, "muc-stanza-id-3");
            cb();
        } catch (GLib.Error e) {
            cb(e);
        }
    }

    private async void test_groupchat_invite_ignores_message_id(Gee.TestFinishedCallback cb) {
        try {
            MessageModule message_module;
            Xep.CallInvites.Module call_invites_module;
            var stream = create_stream(out message_module, out call_invites_module);

            bool proposed = false;
            call_invites_module.call_proposed.connect((from, to, call_id, video, join_methods, msg) => {
                proposed = true;
            });

            var node = yield parse_stanza("""
                <message from='room@conference.tazar3.int/alice' to='pierre@tazar3.int/dino' type='groupchat' id='local-id-1'>
                  <stanza-id xmlns='urn:xmpp:sid:0' id='other-sid' by='someone-else@tazar3.int'/>
                  <invite xmlns='urn:xmpp:call-invites:0'>
                    <muji xmlns='urn:xmpp:jingle:muji:0' room='muji@conference.tazar3.int'/>
                  </invite>
                </message>
            """);
            yield message_module.received_message_stanza_async(stream, node);

            fail_if(proposed, "groupchat invite without matching stanza-id should not fire call_proposed");
            cb();
        } catch (GLib.Error e) {
            cb(e);
        }
    }

    private async void test_legacy_invite_uses_invite_id_attribute(Gee.TestFinishedCallback cb) {
        try {
            MessageModule message_module;
            Xep.CallInvites.Module call_invites_module;
            var stream = create_stream(out message_module, out call_invites_module);

            string? received_call_id = null;
            call_invites_module.call_proposed.connect((from, to, call_id, video, join_methods, msg) => {
                received_call_id = call_id;
            });

            var node = yield parse_stanza("""
                <message from='alice@tazar3.int/dino' to='pierre@tazar3.int' type='chat' id='msg-id-1'>
                  <invite xmlns='urn:xmpp:call-invites:0' id='legacy-call-id-2'>
                    <muji xmlns='urn:xmpp:jingle:muji:0' room='muji@conference.tazar3.int'/>
                  </invite>
                  <propose xmlns='urn:xmpp:call-message:1' id='legacy-call-id-2'>
                    <muji xmlns='urn:xmpp:jingle:muji:0' room='muji@conference.tazar3.int'/>
                  </propose>
                </message>
            """);
            yield message_module.received_message_stanza_async(stream, node);

            fail_if_not_eq_str(received_call_id, "legacy-call-id-2");
            cb();
        } catch (GLib.Error e) {
            cb(e);
        }
    }

    private async void test_left_element_emits_call_left(Gee.TestFinishedCallback cb) {
        try {
            MessageModule message_module;
            Xep.CallInvites.Module call_invites_module;
            var stream = create_stream(out message_module, out call_invites_module);

            string? left_call_id = null;
            call_invites_module.call_left.connect((from, to, call_id, message_type) => {
                left_call_id = call_id;
            });

            var node = yield parse_stanza("""
                <message from='alice@tazar3.int/phone' to='pierre@tazar3.int' type='chat' id='msg-left-1'>
                  <left xmlns='urn:xmpp:call-invites:0' id='call-abc-123'/>
                </message>
            """);
            yield message_module.received_message_stanza_async(stream, node);

            fail_if_not_eq_str(left_call_id, "call-abc-123");
            cb();
        } catch (GLib.Error e) {
            cb(e);
        }
    }

    private async void test_send_muji_propose_sets_message_id(Gee.TestFinishedCallback cb) {
        try {
            MessageModule message_module;
            Xep.CallInvites.Module call_invites_module;
            var stream = create_stream(out message_module, out call_invites_module);

            call_invites_module.send_muji_propose(
                stream,
                "call-uuid-123",
                Jid.from_string("alice@tazar3.int"),
                Jid.from_string("muji@conference.tazar3.int"),
                false,
                MessageStanza.TYPE_CHAT
            );
            Idle.add(test_send_muji_propose_sets_message_id.callback);
            yield;

            if (!fail_if_not_eq_int(stream.written_nodes.size, 1)) {
                fail_if_not_eq_str(stream.written_nodes[0].get_attribute("id"), "call-uuid-123");
            }
            cb();
        } catch (GLib.Error e) {
            cb(e);
        }
    }
}

}
