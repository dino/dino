namespace Xmpp.Xep.UserAvatars {
    private const string NS_URI = "urn:xmpp:avatar";
    private const string NS_URI_DATA = NS_URI + ":data";
    private const string NS_URI_METADATA = NS_URI + ":metadata";

    public async bool publish_png(XmppStream stream, uint8[] image, int width, int height) throws IOError {
        string sha1 = Checksum.compute_for_data(ChecksumType.SHA1, image);
        StanzaNode data_node = new StanzaNode.build("data", NS_URI_DATA).add_self_xmlns()
                .put_node(new StanzaNode.text(Base64.encode(image)));
        if (!yield stream.get_module(Pubsub.Module.IDENTITY).publish(stream, null, NS_URI_DATA, sha1, data_node)) {
            return false;
        }

        StanzaNode metadata_node = new StanzaNode.build("metadata", NS_URI_METADATA).add_self_xmlns();
        StanzaNode info_node = new StanzaNode.build("info", NS_URI_METADATA)
                .put_attribute("bytes", image.length.to_string())
                .put_attribute("id", sha1)
                .put_attribute("width", width.to_string())
                .put_attribute("height", height.to_string())
                .put_attribute("type", "image/png");
        metadata_node.put_node(info_node);
        return yield stream.get_module(Pubsub.Module.IDENTITY).publish(stream, null, NS_URI_METADATA, sha1, metadata_node);
    }

    public void unset_avatar(XmppStream stream, string? hash = null) {
        var pubsub_module = stream.get_module(Pubsub.Module.IDENTITY);
        pubsub_module.delete_node(stream, null, NS_URI_METADATA);
        if (hash != null) {
            pubsub_module.retract_item.begin(stream, null, NS_URI_DATA, hash, (_, res) => pubsub_module.retract_item.end(res));
        }
    }

    public async Bytes? fetch_image(XmppStream stream, Jid jid, string hash) throws IOError {
        Gee.List<StanzaNode>? items = yield stream.get_module(Pubsub.Module.IDENTITY).request_all(stream, jid, NS_URI_DATA);
        if (items == null || items.size == 0 || items[0].sub_nodes.size == 0) return null;

        StanzaNode node = items[0].sub_nodes[0];
        string? id = items[0].get_attribute("id", Pubsub.NS_URI);
        if (id == null) return null;

        Bytes image = new Bytes.take(Base64.decode(node.get_string_content()));
        string sha1 = Checksum.compute_for_bytes(ChecksumType.SHA1, image);
        if (sha1 != id) {
            warning("sha sum did not match for avatar from %s expected=%s actual=%s", jid.to_string(), id, sha1);
            return null;
        }
        return image;
    }

    public class Module : XmppStreamModule {
        public static ModuleIdentity<Module> IDENTITY = new ModuleIdentity<Module>(NS_URI, "0084_user_avatars");

        public signal void received_avatar_hash(XmppStream stream, Jid jid, string id);
        public signal void avatar_removed(XmppStream stream, Jid jid);

        public override void attach(XmppStream stream) {
            stream.get_module(Pubsub.Module.IDENTITY).add_filtered_notification(stream, NS_URI_METADATA, on_pupsub_item, null, on_pubsub_delete);
        }

        public override void detach(XmppStream stream) {
            stream.get_module(Pubsub.Module.IDENTITY).remove_filtered_notification(stream, NS_URI_METADATA);
        }

        public void on_pupsub_item(XmppStream stream, Jid jid, string hash, StanzaNode? node) {
            foreach (var info_node in node.get_subnodes("info", NS_URI_METADATA)) {
                if (info_node.get_attribute("id") == hash) {
                    string? type = info_node == null ? null : info_node.get_attribute("type");
                    if (type != "image/png" && type != "image/jpeg") return;
                    received_avatar_hash(stream, jid, hash);
                    return;
                }
            }
        }

        public void on_pubsub_delete(XmppStream stream, Jid jid) {
            avatar_removed(stream, jid);
        }

        public override string get_ns() { return NS_URI; }
        public override string get_id() { return IDENTITY.id; }
    }
}
