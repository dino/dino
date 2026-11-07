using Gee;

namespace Xmpp.Xep.BitsOfBinary {

    public const string NS_URI = "urn:xmpp:bob";

    public class Module : XmppStreamModule {
        public static ModuleIdentity<Module> IDENTITY = new ModuleIdentity<Module>(NS_URI, "bits_of_binary");

        private ReceivedPipelineListener received_pipeline_listener = new ReceivedPipelineListener();

        public override void attach(XmppStream stream) {
            var message_module = stream.get_module(MessageModule.IDENTITY);
            if (message_module != null) {
                message_module.received_pipeline.connect(received_pipeline_listener);
            }
        }

        public override void detach(XmppStream stream) {
            var message_module = stream.get_module(MessageModule.IDENTITY);
            if (message_module != null) {
                message_module.received_pipeline.disconnect(received_pipeline_listener);
            }
        }

        public override string get_ns() { return NS_URI; }
        public override string get_id() { return IDENTITY.id; }
    }

    public class ReceivedPipelineListener : StanzaListener<MessageStanza> {

        private const string[] after_actions_const = {};

        public override string action_group { get { return ""; } }
        public override string[] after_actions { get { return after_actions_const; } }

        public override async bool run(XmppStream stream, MessageStanza message) {
            Gee.List<StanzaNode> data_nodes = message.stanza.get_subnodes("data", NS_URI);
            foreach (var data_node in data_nodes) {
                string cid = data_node.get_attribute("cid", NS_URI);
                if (cid == null) continue;
                Bytes bytes = new Bytes.take(Base64.decode(data_node.get_string_content()));
                if (is_cid_valid(cid, bytes)) {
                    put_data(message, cid, (owned) bytes);
                }
            }

            return false;
        }
    }

    public static Map<string, Bytes>? extract_from_iq(Iq.Stanza iq_stanza) {
        StanzaNode node = iq_stanza.stanza;
        if (node.sub_nodes == null || node.sub_nodes.size == 0) return null;
        var known_bobs = new HashMap<string, Bytes>();
        Gee.List<StanzaNode> data_nodes = node.sub_nodes[0].get_subnodes("data", NS_URI);
        foreach (var data_node in data_nodes) {
            string cid = data_node.get_attribute("cid", NS_URI);
            if (cid == null) continue;

            Bytes bytes = new Bytes.take(Base64.decode(data_node.get_string_content()));
            if (is_cid_valid(cid, bytes)) {
                known_bobs.set(cid, bytes);
            }
        }
        return known_bobs;
    }

    private static bool is_cid_valid(string cid, Bytes bytes) {
        if (!cid.has_suffix("@bob.xmpp.org")) return false;
        string[] split = cid.split("+", 2);
        if (split.length != 2) return false;
        string algo = split[0];
        string hash = split[1].substring(0, split[1].length - 13 /* @bob.xmpp.org */);
        if (algo == "sha1") algo = "sha-1";
        ChecksumType? checksum_type = CryptographicHashes.hash_string_to_type(algo);
        if (checksum_type == null) return false;
        return hash.down() == Checksum.compute_for_bytes(checksum_type, bytes);
    }

    public string? cid_from_uri(string uri) {
        if (uri.has_prefix("cid:")) {
            try {
                var parsed = Uri.parse(uri, UriFlags.NON_DNS);
                return parsed.get_path();
            } catch (UriError e) {
                warning("Failed parsing cid uri: %s", e.message);
            }
        }
        return null;
    }

    public delegate Bytes? CidLookup(string cid);
    public string inline_cid_uri(string uri, string? media_type, CidLookup lookup) {
        string? cid = cid_from_uri(uri);
        if (cid != null) {
            var bytes = lookup(cid);
            if (bytes != null) {
                return "data:" + (media_type == null ? "" : media_type) + ";base64," + Base64.encode(bytes.get_data());
            }
        }
        return uri;
    }

    public static CidLookup message_stanza_lookup(MessageStanza? stanza) {
        return (cid) => get_bytes(stanza, cid);
    }

    public static Bytes? get_bytes(MessageStanza? stanza, string cid) {
        if (stanza == null) return null;
        MessageFlag? flag = stanza.get_flag(NS_URI, "data") as MessageFlag;
        if (flag == null) return null;
        return flag.get_bytes(cid);
    }

    internal static void put_data(MessageStanza stanza, string cid, Bytes bytes) {
        MessageFlag? flag = stanza.get_flag(NS_URI, "data") as MessageFlag;
        if (flag == null) {
            flag = new MessageFlag();
            stanza.add_flag(flag);
        }
        flag.set_bytes(cid, bytes);
    }

    public class MessageFlag : Xmpp.MessageFlag {
        private Map<string, Bytes> known_bobs = new HashMap<string, Bytes>();

        public override string get_ns() {
            return NS_URI;
        }

        public override string get_id() {
            return "data";
        }

        public Bytes? get_bytes(string cid) {
            return known_bobs.get(cid);
        }

        internal void set_bytes(string cid, Bytes data) {
            this.known_bobs.set(cid, data);
        }
    }
}
